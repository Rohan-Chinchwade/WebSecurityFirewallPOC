#!/usr/bin/env bash
#
# 90-test-suite.sh
# TEST MODE report generator (requirement: "Test Mode with report generation
# on the launch of blocked applications"). Aggregates what WOULD have been /
# WAS blocked across all four control layers into one timestamped report.
#
# Run as root after exercising the system in permissive/complain/log-only mode.
#
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }

OUT="/var/log/websecpoc"
mkdir -p "$OUT"
TS="$(date +%Y%m%d-%H%M%S)"
REPORT="$OUT/testmode-report-$TS.txt"
SINCE="${1:-today}"     # e.g. ./90-test-suite.sh "2026-06-23 00:00:00"

{
  echo "==================================================================="
  echo " WebSecurityFirewallPOC - TEST MODE REPORT"
  echo " Generated : $(date)"
  echo " Window    : since $SINCE"
  echo " Host      : $(hostname)"
  echo "==================================================================="
  echo

  echo "### 1. APPLICATION CONTROL - blocked / would-block launches (fapolicyd)"
  echo "-------------------------------------------------------------------"
  # fapolicyd writes dec=deny decisions to syslog; auditd records type=FANOTIFY.
  journalctl --since "$SINCE" -t fapolicyd 2>/dev/null | grep -i "dec=deny" || \
    grep -h "dec=deny" /var/log/syslog 2>/dev/null || echo "  (none)"
  echo
  ausearch --start "$SINCE" -m FANOTIFY 2>/dev/null | \
    grep -E "exe=|name=" | sed 's/^/  /' || true
  echo

  echo "### 2. APPLICATION CONTROL - AppArmor confinement events"
  echo "-------------------------------------------------------------------"
  journalctl --since "$SINCE" -k 2>/dev/null | grep -i "apparmor=" | \
    grep -iE "DENIED|complain" || echo "  (none)"
  echo

  echo "### 3. DEVICE CONTROL - USB events (USBGuard)"
  echo "-------------------------------------------------------------------"
  journalctl --since "$SINCE" -u usbguard 2>/dev/null | \
    grep -iE "block|reject|allow" || echo "  (none)"
  echo

  echo "### 4. WEB FILTERING - denied / logged requests (e2guardian)"
  echo "-------------------------------------------------------------------"
  if [[ -f /var/log/e2guardian/access.log ]]; then
    grep -iE "\*DENIED\*|\*EXCEPTION\*|\*SCANNED\*" /var/log/e2guardian/access.log | tail -n 200 | sed 's/^/  /'
  else
    journalctl --since "$SINCE" -t e2guardian 2>/dev/null | grep -i denied || echo "  (none)"
  fi
  echo

  echo "### 5. SUMMARY COUNTS"
  echo "-------------------------------------------------------------------"
  printf "  App launches blocked (fapolicyd) : %s\n" \
    "$(journalctl --since "$SINCE" -t fapolicyd 2>/dev/null | grep -ic 'dec=deny' || echo 0)"
  printf "  AppArmor denials                 : %s\n" \
    "$(journalctl --since "$SINCE" -k 2>/dev/null | grep -c 'apparmor=\"DENIED\"' || echo 0)"
  printf "  USB devices blocked              : %s\n" \
    "$(journalctl --since "$SINCE" -u usbguard 2>/dev/null | grep -ic block || echo 0)"
  printf "  Web requests denied              : %s\n" \
    "$(grep -ic '\*DENIED\*' /var/log/e2guardian/access.log 2>/dev/null || echo 0)"
  echo
  echo "End of report."
} | tee "$REPORT"

echo
echo "Saved: $REPORT"
echo "A CSV-friendly copy of web hits:"
echo "  awk -F' ' '/\\*DENIED\\*/{print \$1,\$2,\$3,\$8}' /var/log/e2guardian/access.log"
