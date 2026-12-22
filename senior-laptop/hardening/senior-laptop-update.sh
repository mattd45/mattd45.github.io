#!/usr/bin/env bash
# senior-laptop-update: pull the kit branch and re-apply only the stages whose files changed.
# Installed as /usr/local/sbin/senior-laptop-update by 01-base; run it over SSH:  sudo senior-laptop-update
# Env: KIT_DIR (default /home/admin/kit), KIT_BRANCH (default laptop-bringup).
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

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo: sudo senior-laptop-update" >&2; exit 1; }
KIT="${KIT_DIR:-/home/admin/kit}"
BRANCH="${KIT_BRANCH:-laptop-bringup}"
OWNER="$(stat -c %U "$KIT")"
g() { sudo -u "$OWNER" git -C "$KIT" "$@"; }

before="$(g rev-parse HEAD)"
g fetch --quiet origin "$BRANCH"
g checkout --quiet "$BRANCH"
g merge --ff-only --quiet "origin/$BRANCH"
after="$(g rev-parse HEAD)"
if [ "$before" = "$after" ]; then echo "Already up to date ($after)."; exit 0; fi
echo "Updated $before -> $after"

stages="$(g diff --name-only "$before" "$after" | map_stages)"
if [ -z "$stages" ]; then echo "No stage needs re-running."; exit 0; fi
echo "Re-running stages: $stages"
cd "$KIT/senior-laptop"
bash provision.sh --only "$stages"
case ",$stages," in *,05,*|*,07,*) systemctl restart greetd ;; esac
bash verify/run.sh --only "$stages"
