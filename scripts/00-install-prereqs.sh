#!/usr/bin/env bash
#
# 00-install-prereqs.sh
# Installs the native Linux components used by the WebSecurityFirewallPOC on
# Ubuntu / Debian. Run as root.
#
#   Application Control ... fapolicyd + AppArmor
#   Device Control ........ usbguard
#   Web Filtering ......... squid + e2guardian
#   User policy ........... PAM / groups (base system)
#
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "ERROR: run as root (sudo $0)" >&2
  exit 1
fi

echo "==> Refreshing package index"
apt-get update -y

echo "==> Enabling the 'universe' component (e2guardian lives there)"
add-apt-repository -y universe || true
apt-get update -y

echo "==> Installing application-control tooling"
# fapolicyd = file/exec allow-listing daemon; apparmor-utils gives aa-complain/aa-enforce
apt-get install -y fapolicyd apparmor apparmor-utils auditd

echo "==> Installing device-control tooling"
apt-get install -y usbguard

echo "==> Installing web-filtering tooling"
# squid = caching/forward proxy + auth + ACLs
# e2guardian = content/MIME/URL/phrase filter that chains to squid
apt-get install -y squid e2guardian openssl

echo "==> Versions installed:"
fapolicyd --version 2>/dev/null || true
aa-status --version 2>/dev/null || apparmor_status --version 2>/dev/null || true
usbguard --version 2>/dev/null || true
squid -v 2>/dev/null | head -1 || true
e2guardian -v 2>/dev/null | head -1 || true

cat <<'NOTE'

------------------------------------------------------------------
Prerequisites installed.

Next, run the setup scripts in order:
  ./10-setup-app-control.sh
  ./20-setup-device-control.sh
  ./30-setup-web-filtering.sh
  ./40-setup-users-groups.sh

Start every component in TEST MODE first (default in these scripts),
review the report with ./90-test-suite.sh, then switch to enforce.
------------------------------------------------------------------
NOTE
