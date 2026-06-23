# WebSecurityFirewallPOC

Native Linux (Ubuntu/Debian) proof-of-concept for **Web Security / URL Filtering /
Application Control**, covering application allow/deny-listing, user-based Device,
Web and Application control, a non-enforcing **Test Mode** with reporting, and
web access control by site, content type, user, time of day — plus a YouTube
Access Controller and web reputation blocking.

## What's inside

```
docs/
  Implementation-Design.md     Full design: architecture, requirement mapping, runbook
scripts/
  00-install-prereqs.sh        Install fapolicyd, AppArmor, USBGuard, Squid, e2guardian
  10-setup-app-control.sh      Application control (TEST MODE by default)
  20-setup-device-control.sh   USB device control
  30-setup-web-filtering.sh    Squid + e2guardian web filtering
  40-setup-users-groups.sh     User/group identity model
  90-test-suite.sh             Generate the Test Mode report
  99-uninstall.sh              Tear down
config/
  fapolicyd/                   Allow-list, deny-list, default-deny rules + conf
  apparmor/                    Per-application deny profile
  usbguard/                    Device allow-list
  squid/                       Proxy: auth + time-of-day ACLs
  e2guardian/                  Filtering: groups, lists (sites, MIME, ext, time)
```

## Component → requirement map

| Requirement | Component |
|-------------|-----------|
| Deny-list app blocking | fapolicyd `40-denylist.rules` + AppArmor |
| Allow-list (block all others) | fapolicyd trust DB + `99-default-deny.rules` |
| User-based Device/Web/App control | PAM/groups → USBGuard, e2guardian filter groups |
| Test Mode + reports | `permissive`/`complain`/log-only + `90-test-suite.sh` |
| Web by site/content/user/time | Squid + e2guardian |
| YouTube Access Controller | e2guardian header injection + DNS restricted mode |
| Web Reputation | e2guardian category/reputation blocklists |

## Quick start

```bash
cd scripts
sudo ./00-install-prereqs.sh
sudo ./40-setup-users-groups.sh
sudo ./10-setup-app-control.sh
sudo ./20-setup-device-control.sh
sudo ./30-setup-web-filtering.sh
# exercise the system, then:
sudo ./90-test-suite.sh
```

Everything starts in Test Mode. Promote to enforce only after reviewing the
report — see `docs/Implementation-Design.md` §6–8.

> **Caution:** a faulty fapolicyd allow-list in enforce mode can stop legitimate
> programs (including the desktop) from launching. Always stage with
> `permissive=1` first.
