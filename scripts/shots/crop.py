#!/usr/bin/env python3
"""Cut each screenshot of a probe walk down to the LazyProf frames.

Reads shots.tsv (written by report.lua) in the given folder, pairs every
screenshot that was taken with its image file and writes
cropped/NN-scene.png. The originals are left alone.

    python3 scripts/shots/crop.py <folder>

Pairing: by the clock time in the file name (WoWScrnShot_MMDDYY_HHMMSS),
within two seconds of the time the probe noted; when that pairs nothing, by
order (the last images of the folder, oldest first). The rectangle is scaled
when the image is not as large as the screen the probe saw.

Needs Pillow.
"""
import csv
import os
import re
import sys

MARGIN = 16          # pixels around the frames
CLOCK_SLACK = 2      # seconds between the probe's clock and the file name
IMAGE_EXT = (".jpg", ".jpeg", ".png", ".tga")
NAME_CLOCK = re.compile(r"(\d{6})_(\d{6})")


def seconds(hhmmss):
    return int(hhmmss[0:2]) * 3600 + int(hhmmss[2:4]) * 60 + int(hhmmss[4:6])


def clock_of(name):
    """(date, seconds of the day) from a clock string or file name, or None."""
    m = NAME_CLOCK.search(name or "")
    if not m:
        return None
    return m.group(1), seconds(m.group(2))


def read_shots(folder):
    with open(os.path.join(folder, "shots.tsv"), newline="") as f:
        return list(csv.DictReader(f, delimiter="\t"))


def list_images(folder):
    """Image files of the folder, oldest first."""
    names = [n for n in os.listdir(folder)
             if n.lower().endswith(IMAGE_EXT) and os.path.isfile(os.path.join(folder, n))]
    return sorted(names, key=lambda n: (os.path.getmtime(os.path.join(folder, n)), n))


def pair(shots, images):
    """{shot index: image name} for the shots that produced a file."""
    taken = [s for s in shots if s["result"] == "ok"]
    pairs, used = {}, set()
    for shot in taken:
        want = clock_of(shot["clock"])
        if not want:
            continue
        best = None
        for name in images:
            if name in used:
                continue
            have = clock_of(name)
            if not have or have[0] != want[0]:
                continue
            diff = abs(have[1] - want[1])
            if diff <= CLOCK_SLACK and (best is None or diff < best[0]):
                best = (diff, name)
        if best:
            pairs[shot["index"]] = best[1]
            used.add(best[1])
    if not pairs and taken and len(images) >= len(taken):
        for shot, name in zip(taken, images[-len(taken):]):
            pairs[shot["index"]] = name
    return pairs


def box(shot, width, height):
    """The crop box in the image's own pixels, or None for the whole image."""
    try:
        x, y, w, h = (int(shot[k]) for k in ("x", "y", "w", "h"))
        screen_w, screen_h = int(shot["screen_w"]), int(shot["screen_h"])
    except (KeyError, ValueError):
        return None
    if w <= 0 or h <= 0 or screen_w <= 0 or screen_h <= 0:
        return None
    fx, fy = width / screen_w, height / screen_h
    left = max(0, int((x - MARGIN) * fx))
    top = max(0, int((y - MARGIN) * fy))
    right = min(width, int((x + w + MARGIN) * fx + 0.5))
    bottom = min(height, int((y + h + MARGIN) * fy + 0.5))
    if right <= left or bottom <= top:
        return None
    return left, top, right, bottom


def main(folder):
    from PIL import Image

    shots = read_shots(folder)
    pairs = pair(shots, list_images(folder))
    out_dir = os.path.join(folder, "cropped")
    os.makedirs(out_dir, exist_ok=True)
    done = 0
    for shot in shots:
        name = pairs.get(shot["index"])
        label = "%02d-%s" % (int(shot["index"]), shot["scene"])
        if not name:
            print("%s: no image (%s)" % (label, shot["result"]))
            continue
        with Image.open(os.path.join(folder, name)) as image:
            image = image.convert("RGB")
            area = box(shot, image.width, image.height)
            if area:
                image = image.crop(area)
            image.save(os.path.join(out_dir, label + ".png"))
        done += 1
        print("%s: %s%s" % (label, name, "" if area else " (whole image: no rectangle)"))
    print("crop: %d of %d screenshots written to %s" % (done, len(shots), out_dir))
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.stderr.write("usage: python3 scripts/shots/crop.py <folder>\n")
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
