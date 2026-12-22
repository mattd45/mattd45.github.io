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

# ---- end to end with throwaway git repos: status file, stage re-run, rollback ----
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
git init -q --bare "$w/origin.git"
git init -q -b laptop-bringup "$w/src"
mkdir -p "$w/src/senior-laptop/shell" "$w/src/senior-laptop/verify"
cat >"$w/src/senior-laptop/provision.sh" <<'P'
#!/usr/bin/env bash
echo "provision $*" >>"$CALLS"
P
cat >"$w/src/senior-laptop/verify/run.sh" <<'V'
#!/usr/bin/env bash
echo "verify $*" >>"$CALLS"
if [ -e "$VERIFY_FLAKY" ]; then rm -f "$VERIFY_FLAKY"; exit 1; fi   # fails once, e.g. screen still starting
[ ! -e "$VERIFY_FAILS" ] || exit 1
V
echo one >"$w/src/senior-laptop/shell/theme.css"
git -C "$w/src" add -A; git -C "$w/src" commit -qm one
git -C "$w/src" remote add origin "$w/origin.git"; git -C "$w/src" push -q origin laptop-bringup
git clone -q -b laptop-bringup "$w/origin.git" "$w/kit"
export UPDATE_TEST=1 KIT_DIR="$w/kit" KIT_BRANCH=laptop-bringup CALLS="$w/calls" STATUS_FILE="$w/status" \
       REQUEST_FILE="$w/request" VERIFY_FAILS="$w/verify-fails" VERIFY_FLAKY="$w/verify-flaky" VERIFY_WAIT=0
run() { : >"$CALLS"; bash "$TOOL" --auto >/dev/null 2>&1; echo $?; }
state() { cut -d' ' -f1 "$STATUS_FILE"; }
push_change() { echo "$1" >"$w/src/$2"; git -C "$w/src" add -A; git -C "$w/src" commit -qm "$1"; git -C "$w/src" push -q origin laptop-bringup; }

# nothing new
touch "$REQUEST_FILE"
[ "$(run)" = 0 ] || bad "up-to-date run should exit 0"
[ "$(state)" = uptodate ] || bad "status should be uptodate, was $(state)"
[ ! -e "$REQUEST_FILE" ] || bad "request file must be removed"
[ ! -s "$CALLS" ] || bad "nothing should be provisioned when up to date"

# a shell change is applied and verified
push_change two senior-laptop/shell/theme.css
[ "$(run)" = 0 ] || bad "good update should exit 0"
[ "$(state)" = done ] || bad "status should be done, was $(state)"
grep -q "provision --only 07" "$CALLS" || bad "stage 07 not re-run"
grep -q "verify --only 07" "$CALLS" || bad "stage 07 not verified"
[ "$(tr -d "\r" <"$w/kit/senior-laptop/shell/theme.css")" = two ] || bad "kit not updated"

# a change that fails verify is rolled back and re-applied
good="$(git -C "$w/kit" rev-parse HEAD)"
push_change three senior-laptop/shell/theme.css
touch "$VERIFY_FAILS"
[ "$(run)" != 0 ] || bad "failed verify should exit non-zero"
[ "$(state)" = failed ] || bad "status should be failed, was $(state)"
[ "$(git -C "$w/kit" rev-parse HEAD)" = "$good" ] || bad "kit not rolled back to the last good commit"
[ "$(grep -c 'provision --only 07' "$CALLS")" = 2 ] || bad "previous version not re-applied"
rm -f "$VERIFY_FAILS"

# verify that fails once while the screen is still starting is retried, not rolled back
push_change flaky senior-laptop/shell/theme.css
git -C "$w/kit" pull -q origin laptop-bringup 2>/dev/null; git -C "$w/kit" reset -q --hard "$good"
touch "$VERIFY_FLAKY"
[ "$(run)" = 0 ] || bad "a verify that passes on retry should succeed"
[ "$(state)" = done ] || bad "flaky verify status should be done, was $(state)"
[ "$(grep -c 'verify --only 07' "$CALLS")" = 2 ] || bad "verify should have been retried once"

# docs-only change needs no stage
git clone -q -b laptop-bringup "$w/origin.git" "$w/kit2"
mkdir -p "$w/src/senior-laptop/docs"
git -C "$w/src" pull -q origin laptop-bringup
push_change four senior-laptop/docs/note.md
KIT_DIR="$w/kit2"
[ "$(run)" = 0 ] || bad "docs-only update should exit 0"
[ "$(state)" = done ] || bad "docs-only status should be done"
[ ! -s "$CALLS" ] || bad "docs-only update must not provision"

[ "$fail" = 0 ] && echo "update selftest OK"
exit "$fail"
