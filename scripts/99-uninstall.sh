#!/usr/bin/env bash
#
# 99-uninstall.sh  -  tears the POC back down. Run as root.
#
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }

echo "==> Stopping services"
systemctl disable --now fapolicyd usbguard e2guardian squid 2>/dev/null || true

echo "==> Removing deployed configs"
rm -f /etc/fapolicyd/rules.d/{40-denylist,50-allowlist,99-default-deny}.rules
rm -f /etc/apparmor.d/usr.bin.prohibited-app
apparmor_parser -R /etc/apparmor.d/usr.bin.prohibited-app 2>/dev/null || true

echo "==> (Optional) purge packages"
echo "    apt-get purge -y fapolicyd usbguard e2guardian squid"
echo "Done. fapolicyd left in permissive if it was; verify before re-enabling."
