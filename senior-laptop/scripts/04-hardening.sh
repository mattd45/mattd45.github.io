#!/usr/bin/env bash
# Task 4: kernel, mount and AppArmor hardening.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"
require_root
KIT="${SENIOR_LAPTOP_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"

run apt-get install -y apparmor apparmor-utils apparmor-profiles lynis

write_file /etc/sysctl.d/99-senior.conf 0644 <"$KIT/hardening/sysctl.conf"
write_file /etc/modprobe.d/senior-blacklist.conf 0644 <"$KIT/hardening/modprobe-blacklist.conf"
run_ok sysctl --system

# Mounts: replace or append each line in the template.
uuid="$(findmnt -no UUID / 2>/dev/null || echo ROOTUUID)"
guid="$(id -u grandma 2>/dev/null || echo 1000)"
run install -d -o grandma -g grandma -m 0700 /home/grandma/.cache
run install -d -m 0750 /var/lib/senior-laptop/quarantine
if [ "$DRY_RUN" = 1 ]; then
  echo "+ apply hardening/fstab-mounts.txt to /etc/fstab"
else
  python3 "$KIT/scripts/fstab_tools.py" "$KIT/hardening/fstab-mounts.txt" /etc/fstab "$uuid" "$guid" >/etc/fstab.new
  mv /etc/fstab.new /etc/fstab
fi
run systemctl daemon-reload
run_ok systemd-tmpfiles --create   # restores quarantine to airlock:grandma 0730 after a re-run (see 06)

# Boot parameters (Kicksecure-style) and AppArmor.
for p in slab_nomerge init_on_alloc=1 init_on_free=1 page_alloc.shuffle=1 randomize_kstack_offset=on vsyscall=none debugfs=off apparmor=1 security=apparmor; do
  grub_add_param /etc/default/grub "$p"
done
run update-grub
run systemctl enable --now apparmor

# Lynis hygiene: audit tools (lynis is needed by verify 99), accounting, package integrity, banners (NOT umask 027: it breaks the airlock).
run apt-get install -y lynis debsums apt-show-versions acct sysstat libpam-tmpdir
run_ok systemctl enable --now acct sysstat
for f in /etc/issue /etc/issue.net; do
  write_file "$f" 0644 <<'BANNER'
Authorised use only. This computer is monitored.
BANNER
done
login_defs_set() {  # KEY VALUE: set a space-separated /etc/login.defs setting once
  if [ "$DRY_RUN" = 1 ]; then echo "+ login.defs $1 $2"; return 0; fi
  if grep -q "^$1[[:space:]]" /etc/login.defs; then sed -i "s|^$1[[:space:]].*|$1 $2|" /etc/login.defs; else printf '%s %s\n' "$1" "$2" >>/etc/login.defs; fi
}
login_defs_set SHA_CRYPT_MIN_ROUNDS 5000
login_defs_set SHA_CRYPT_MAX_ROUNDS 5000
log "done (reboot to apply boot parameters and mounts)"
