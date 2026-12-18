#!/usr/bin/env bash
# Run after scripts/10-lock-ssh.sh: LAN sshd is off and nothing listens on port 22.
set -eu
if systemctl is-active --quiet ssh; then echo "ssh is running"; exit 1; fi
if systemctl is-enabled --quiet ssh 2>/dev/null; then echo "ssh is enabled"; exit 1; fi
if ss -H -tln | awk '{print $4}' | grep -Eq ':22$'; then echo "port 22 is listening"; exit 1; fi
if ufw status | grep -Eq '(^|[[:space:]])22(/tcp)?[[:space:]]+ALLOW'; then echo "ufw still allows 22"; exit 1; fi
