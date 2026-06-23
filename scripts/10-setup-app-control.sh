#!/usr/bin/env bash
#
# 10-setup-app-control.sh
# Deploys the Application Control layer (fapolicyd allow/deny + AppArmor).
# Starts in TEST MODE (permissive). Run as root from the scripts/ directory.
#
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }

REPO="$(cd "$(dirname "$0")/.." && pwd)"

echo "==> Deploying fapolicyd rules"
install -d /etc/fapolicyd/rules.d
install -m 0644 "$REPO"/config/fapolicyd/rules.d/*.rules /etc/fapolicyd/rules.d/

echo "==> Applying fapolicyd.conf settings (TEST MODE: permissive=1)"
# Merge each key from the snippet, replacing any existing line.
while IFS= read -r line; do
  [[ "$line" =~ ^[[:space:]]*# || -z "$line" ]] && continue
  key="${line%%=*}"; key="$(echo "$key" | xargs)"
  sed -i "/^[[:space:]]*${key}[[:space:]]*=.*/d" /etc/fapolicyd/fapolicyd.conf
  echo "$line" >> /etc/fapolicyd/fapolicyd.conf
done < "$REPO"/config/fapolicyd/fapolicyd.conf.snippet

echo "==> Registering in-house (non-apt) trusted binaries, if any"
# Example: trust a locally built app so the allow-list lets it run.
# fapolicyd-cli --file add /opt/inhouse/bin/myapp
fapolicyd-cli --update || true

echo "==> Compiling fapolicyd trust DB and (re)starting daemon"
systemctl enable fapolicyd
systemctl restart fapolicyd
sleep 2
fapolicyd-cli --check-config || true

echo "==> Deploying AppArmor profile (complain/test mode)"
install -m 0644 "$REPO"/config/apparmor/usr.bin.prohibited-app /etc/apparmor.d/
apparmor_parser -r /etc/apparmor.d/usr.bin.prohibited-app || true
aa-complain /etc/apparmor.d/usr.bin.prohibited-app || true

cat <<'NOTE'

Application Control deployed in TEST MODE.
  * Try launching a denied app (e.g. /usr/bin/nmap) - it will still run but be LOGGED.
  * Review with: ./90-test-suite.sh
  * Go live:  set permissive=0 in /etc/fapolicyd/fapolicyd.conf, then
              systemctl restart fapolicyd
              aa-enforce /etc/apparmor.d/usr.bin.prohibited-app
NOTE
