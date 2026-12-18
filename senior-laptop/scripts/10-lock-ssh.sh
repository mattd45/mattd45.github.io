#!/usr/bin/env bash
# Final step: turn off the LAN SSH server used while provisioning, and close its firewall rule.
# After this, remote access is Tailscale SSH only (no inbound ports). Run last, over SSH is fine:
# an established session survives, but you cannot open a new one.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"
require_root

if [ "$DRY_RUN" != 1 ] && ! command -v tailscale >/dev/null 2>&1; then
  echo "tailscale is not installed; refusing to remove the only remote access" >&2; exit 1
fi
if [ "$DRY_RUN" != 1 ] && ! tailscale status >/dev/null 2>&1; then
  echo "tailscale is not connected; fix that (scripts/03-remote.sh) before locking SSH" >&2; exit 1
fi
run_ok ufw delete allow in proto tcp from 192.168.0.0/16 to any port 22
run systemctl disable --now ssh
run systemctl mask ssh.socket
log "SSH is off; use: tailscale ssh admin@senior-laptop"
