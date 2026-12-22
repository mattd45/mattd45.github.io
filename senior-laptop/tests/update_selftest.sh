#!/usr/bin/env bash
# Self-test for hardening/senior-laptop-update.sh: which stages a set of changed files needs.
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
TOOL="$HERE/hardening/senior-laptop-update.sh"
fail=0
bad() { echo "FAIL: $1"; fail=1; }
[ -f "$TOOL" ] || { echo "FAIL: $TOOL missing"; exit 1; }
stages() { printf '%s\n' "$@" | bash "$TOOL" --map; }

[ "$(stages senior-laptop/shell/theme.css)" = "07" ] || bad "shell change -> 07"
[ "$(stages senior-laptop/shell/icons/gmail.png senior-laptop/shell/tiles.json)" = "07" ] || bad "many shell files -> one 07"
[ "$(stages senior-laptop/browser/allowlist.txt)" = "05" ] || bad "browser change -> 05"
[ "$(stages senior-laptop/airlock/airlock.py)" = "06" ] || bad "airlock change -> 06"
[ "$(stages senior-laptop/shell/shell.py senior-laptop/browser/allowlist.txt)" = "05,07" ] || bad "sorted, comma separated"
[ -z "$(stages senior-laptop/docs/decisions.md senior-laptop/tests/test_shell.py)" ] || bad "docs/tests need no stage"
out="$(stages senior-laptop/scripts/02-network.sh 2>&1)"
echo "$out" | grep -q "MANUAL" || bad "other changes must be flagged for manual review"
[ "$(printf 'senior-laptop/scripts/02-network.sh\n' | bash "$TOOL" --map 2>/dev/null)" = "" ] || bad "manual flag goes to stderr, not stages"

[ "$fail" = 0 ] && echo "update selftest OK"
exit "$fail"
