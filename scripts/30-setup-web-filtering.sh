#!/usr/bin/env bash
#
# 30-setup-web-filtering.sh
# Deploys Squid + e2guardian (web filtering, reputation, content-type, user,
# time-of-day, YouTube Access Controller). Run as root.
#
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
REPO="$(cd "$(dirname "$0")/.." && pwd)"

echo "==> Deploying Squid config"
install -m 0644 "$REPO"/config/squid/squid.conf /etc/squid/squid.conf
# Population whose access is time-boxed (used by the time ACL in squid.conf):
printf 'intern.alice\nintern.bob\n' > /etc/squid/timeboxed_users.acl

echo "==> Deploying e2guardian config + lists"
install -m 0644 "$REPO"/config/e2guardian/e2guardian.conf      /etc/e2guardian/e2guardian.conf
install -m 0644 "$REPO"/config/e2guardian/e2guardianf1.conf    /etc/e2guardian/e2guardianf1.conf
install -m 0644 "$REPO"/config/e2guardian/e2guardianf2.conf    /etc/e2guardian/e2guardianf2.conf
install -m 0644 "$REPO"/config/e2guardian/e2guardianf3.conf    /etc/e2guardian/e2guardianf3.conf
install -d /etc/e2guardian/lists/categories/{malware,phishing,adult}
install -m 0644 "$REPO"/config/e2guardian/lists/* /etc/e2guardian/lists/ 2>/dev/null || true

echo "==> Generating SSL-bump CA for HTTPS inspection (YouTube + TLS content scan)"
install -d /etc/e2guardian/ssl
if [[ ! -f /etc/e2guardian/ssl/e2guardianca.pem ]]; then
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout /etc/e2guardian/ssl/e2guardianca.key \
    -out    /etc/e2guardian/ssl/e2guardianca.pem \
    -subj "/CN=Corporate Web Filter CA"
fi
echo "    -> Distribute /etc/e2guardian/ssl/e2guardianca.pem to client trust stores."

echo "==> Pulling a reputation/category feed (example: URLBlacklist-style)"
# In production, schedule this. Placeholder shows where feeds land:
#   wget -qO- <feed_url> | tar xz -C /etc/e2guardian/lists/categories/
touch /etc/e2guardian/lists/categories/malware/domains
touch /etc/e2guardian/lists/categories/phishing/domains
touch /etc/e2guardian/lists/categories/adult/domains

echo "==> YouTube Access Controller via DNS (defence in depth)"
# Force Restricted Mode network-wide by CNAME-ing youtube hosts to Google's
# restricted front-end. Add to your internal DNS; hosts-file fallback shown:
grep -q "restrict.youtube.com" /etc/hosts || cat >> /etc/hosts <<'EOF'
# --- YouTube Restricted Mode (resolve to Google restricted front-end) ---
216.239.38.120  www.youtube.com m.youtube.com youtube.googleapis.com youtubei.googleapis.com
EOF

echo "==> Validating configs"
squid -k parse && echo "squid.conf OK"
e2guardian -N -c /etc/e2guardian/e2guardian.conf >/dev/null 2>&1 && echo "e2guardian.conf OK" || \
  echo "e2guardian config check returned non-zero (review output)"

echo "==> Starting services"
systemctl enable squid e2guardian
systemctl restart squid
systemctl restart e2guardian

cat <<'NOTE'

Web filtering deployed.
  * Point browsers at  http://<host>:8080  (e2guardian).
  * TEST MODE: assign pilot users to filter group 3 (testmode) in
    /etc/e2guardian/lists/filtergroupslist - hits are LOGGED, not blocked.
  * Report: ./90-test-suite.sh
NOTE
