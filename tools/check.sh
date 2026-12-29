#!/bin/sh
# This file is the same in all GoblinHub addons.
#
# Everything that has to pass before a change is finished. CI runs the same: sh tools/check.sh
# The tests run three at once, or as many as JOBS says, the largest first, because those take longest. All of it runs at
# low priority, because somebody may be playing meanwhile, and goes on after a failure, so that one run names them all.
set -eu
cd "$(dirname "$0")/.."
failed=0

nice -n 19 luacheck . || failed=1
sh tools/files.sh || failed=1
tests=$(ls -S tests/*_test.lua) || failed=1
printf '%s\n' "$tests" | xargs -n 1 -P "${JOBS:-3}" nice -n 19 \
  sh -c 'luajit "$0" || { echo "FAILED: $0"; exit 1; }' || failed=1

[ $failed = 0 ] && echo "All checks passed." || echo "Not all checks passed, see above."
exit $failed
