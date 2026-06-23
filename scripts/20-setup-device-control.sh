#!/usr/bin/env bash
#
# 20-setup-device-control.sh
# Deploys USBGuard device control with user-scoped management.
# Starts in an audit-friendly state. Run as root.
#
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
REPO="$(cd "$(dirname "$0")/.." && pwd)"

echo "==> Installing USBGuard policy"
install -d /etc/usbguard
install -m 0600 "$REPO"/config/usbguard/rules.conf /etc/usbguard/rules.conf

echo "==> Restricting who may approve devices to the 'secadmins' group (user-based)"
getent group secadmins >/dev/null || groupadd secadmins
# IPCAllowedGroups lets only secadmins approve/allow new devices at runtime.
sed -i 's/^IPCAllowedGroups=.*/IPCAllowedGroups=secadmins/' /etc/usbguard/usbguard-daemon.conf || \
  echo "IPCAllowedGroups=secadmins" >> /etc/usbguard/usbguard-daemon.conf

# TEST MODE: keep present devices working while logging new ones.
# Set to "block" for strict enforcement of new insertions.
sed -i 's/^PresentDevicePolicy=.*/PresentDevicePolicy=apply-policy/' /etc/usbguard/usbguard-daemon.conf || true
sed -i 's/^InsertedDevicePolicy=.*/InsertedDevicePolicy=apply-policy/'  /etc/usbguard/usbguard-daemon.conf || true

echo "==> Enabling daemon"
systemctl enable usbguard
systemctl restart usbguard
usbguard list-devices || true

cat <<'NOTE'

Device Control deployed.
  * Plug in an unapproved USB stick - it is blocked and logged.
  * A secadmins member approves a device at runtime with:
        usbguard allow-device <id>
  * View events:  journalctl -u usbguard
NOTE
