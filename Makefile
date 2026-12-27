# Development helpers. Not part of the addon package.
#
#   make test            every headless suite, side by side (before a commit)
#   make test ONLY="history shots"
#                        only suites with one of these words in their name
#   make shots-install   link the LPShots probe into the game (once)
#   make get             copy the newest saved files and screenshots from the
#                        game into exchange/inbox/get-<date>-<time>/
#   make shots-report    report.txt, shots.tsv and cropped/ for the newest
#                        exchange/inbox/get-* (or DIR=<folder>)
#   make shots-file TOPIC=<what-it-shows>
#                        report, then move that folder to
#                        exchange/ui/<date>-<topic>/
#   make shots-remove    remove the link
#
# The game folder is read from WOW_DIR (see scripts/shots/shots.sh).

.PHONY: test get shots-install shots-remove shots-report shots-file

test:
	bash scripts/run_tests.sh $(ONLY)

get:
	bash scripts/shots/shots.sh get

shots-install:
	bash scripts/shots/shots.sh install

shots-remove:
	bash scripts/shots/shots.sh remove

shots-report:
	bash scripts/shots/shots.sh report

shots-file:
	bash scripts/shots/shots.sh file
