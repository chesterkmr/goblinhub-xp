#!/bin/sh
# This file is the same in all GoblinHub addons.
#
# Fails and names every file in this repo that is not on the list below, also one that is not committed yet:
#   sh tools/files.sh
# A * stands for anything but a slash. What only this addon has stands in tools/more_files.txt, one pattern in each line.
# Also fails if a file still has a name in it that only a template has, or the name of the addon that came before.
set -eu
cd "$(dirname "$0")/.."
failed=0

patterns='*.lua
*.xml
*.toc
README.md
CHANGELOG.md
CREDITS.md
LICENSE
.pkgmeta
.luacheckrc
.gitattributes
.gitignore
.github/workflows/ci.yml
.github/workflows/release.yml
Shared/*.lua
Shared/*.xml
tests/*.lua
tools/check.sh
tools/files.sh
tools/more_files.txt'
[ ! -f tools/more_files.txt ] || patterns="$patterns
$(cat tools/more_files.txt)"

files=$(git -c core.quotePath=false ls-files --cached --others --exclude-standard)
expression=$(printf '%s\n' "$patterns" | sed 's/\./\\./g; s/\*/[^\/]*/g')
if printf '%s\n' "$files" | grep -vx "$expression" | sed 's/$/: not on the list of tools\/files.sh/' | grep .; then
  failed=1
fi

found=0
git grep --no-color --untracked -nIi -e GoblinHubAddon -e Baggregate -- ':!tools/files.sh' || found=$?
case $found in
  0) echo "These lines have a name in them that does not belong here."; failed=1 ;;
  1) ;; # nothing found
  *) exit $found ;;
esac

exit $failed
