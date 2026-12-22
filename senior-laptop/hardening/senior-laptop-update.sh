#!/usr/bin/env bash
# senior-laptop-update: pull the kit branch and re-apply only the stages whose files changed.
# Installed as /usr/local/sbin/senior-laptop-update by 01-base; run it over SSH:  sudo senior-laptop-update
# --auto is how the root systemd service runs it after Margaret taps "Check for updates": it clears the
# request flag and reports progress in the status file the Home screen reads.
# Every update is rolled back (kit reset + previous stages re-applied) if its verify checks fail.
# Env: KIT_DIR (default /home/admin/kit), KIT_BRANCH (default laptop-bringup), STATUS_FILE, REQUEST_FILE.
set -euo pipefail

# Which stages does a list of changed repo paths need?  Stages on stdout (sorted, comma separated),
# anything we cannot map safely on stderr as MANUAL (a human should run that stage on purpose).
map_stages() {
  local path stages=() manual=()
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    case "$path" in
      */shell/*) stages+=(07) ;;
      */browser/*) stages+=(05) ;;
      */airlock/*) stages+=(06) ;;
      */docs/*|*/tests/*|*/tools/*|*.md|.github/*) ;;
      *) manual+=("$path") ;;
    esac
  done
  [ "${#manual[@]}" -eq 0 ] || echo "MANUAL: needs a human to run the right stage: ${manual[*]}" >&2
  [ "${#stages[@]}" -eq 0 ] || printf '%s\n' "${stages[@]}" | sort -u | paste -sd, -
}

if [ "${1:-}" = "--map" ]; then map_stages; exit 0; fi

AUTO=0; [ "${1:-}" = "--auto" ] && AUTO=1
STATUS_FILE="${STATUS_FILE:-/run/senior-laptop-status/update}"
REQUEST_FILE="${REQUEST_FILE:-/run/senior-laptop-update/request}"
KIT="${KIT_DIR:-/home/admin/kit}"
BRANCH="${KIT_BRANCH:-laptop-bringup}"
TESTING="${UPDATE_TEST:-}"    # the selftest runs as a normal user with fake stages

[ -n "$TESTING" ] || [ "$(id -u)" -eq 0 ] || { echo "Run with sudo: sudo senior-laptop-update" >&2; exit 1; }
status() { printf '%s %s\n' "$1" "$(date +%s)" >"$STATUS_FILE.tmp" && mv -f "$STATUS_FILE.tmp" "$STATUS_FILE" \
           && chmod 0644 "$STATUS_FILE" || true; }
restart_screen() { [ -n "$TESTING" ] || systemctl restart greetd; }
[ "$AUTO" -eq 0 ] || rm -f "$REQUEST_FILE"      # clear first so the path unit can't loop

if command -v flock >/dev/null 2>&1; then      # one update at a time (util-linux; always on the laptop)
  exec 9>"$STATUS_FILE.lock"
  flock -n 9 || { echo "An update is already running."; exit 0; }
fi

OWNER="$(stat -c %U "$KIT")"
g() { if [ -n "$TESTING" ]; then git -C "$KIT" "$@"; else sudo -u "$OWNER" git -C "$KIT" "$@"; fi; }

status running
before="$(g rev-parse HEAD)"
if ! { g fetch --quiet origin "$BRANCH" && g checkout --quiet "$BRANCH" && g merge --ff-only --quiet "origin/$BRANCH"; }; then
  echo "Could not fetch the update (offline?)." >&2; status failed; exit 1
fi
after="$(g rev-parse HEAD)"
if [ "$before" = "$after" ]; then echo "Already up to date ($after)."; status uptodate; exit 0; fi
echo "Updated $before -> $after"

stages="$(g diff --name-only "$before" "$after" | map_stages)"
if [ -z "$stages" ]; then echo "No stage needs re-running."; status done; exit 0; fi
echo "Re-running stages: $stages"
[ -n "$TESTING" ] || snapper -c root create -d "before update to ${after:0:8}" >/dev/null 2>&1 || true

apply() {
  ( cd "$KIT/senior-laptop" && bash provision.sh --only "$stages" ) || return 1
  case ",$stages," in *,05,*|*,07,*) restart_screen ;; esac
  verify_with_retries
}

# The screen takes a few seconds to come back after a restart, so a first failure may only be "not up yet".
verify_with_retries() {
  local attempt
  for attempt in 1 2 3 4; do
    ( cd "$KIT/senior-laptop" && bash verify/run.sh --only "$stages" ) && return 0
    [ "$attempt" -eq 4 ] || sleep "${VERIFY_WAIT:-6}"
  done
  return 1
}

if apply; then status done; exit 0; fi

echo "Update failed its checks: putting the previous version back." >&2
g reset --quiet --hard "$before"
( cd "$KIT/senior-laptop" && bash provision.sh --only "$stages" ) || echo "WARNING: re-applying the previous version also failed" >&2
restart_screen
status failed
exit 1
