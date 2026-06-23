# Web Security, URL Filtering & Application Control on Linux
### Implementation Design — WebSecurityFirewallPOC

**Target platform:** Ubuntu / Debian (24.04 LTS reference)
**Approach:** Native, open-source Linux stack (no commercial agent required)
**Date:** June 2026

---

## 1. Scope and requirement mapping

This POC implements four control domains entirely with native Linux tooling, all driven by user identity and all able to run in a non-enforcing **Test Mode** that produces reports.

| # | Requirement | Implemented with | Mode switch |
|---|-------------|------------------|-------------|
| R1 | Block prohibited (Deny-List) apps from launching | `fapolicyd` deny rules + AppArmor deny profiles | `permissive=1` → `0` |
| R2 | Block all apps except Allow-Listed ones | `fapolicyd` trust DB + default-deny rule | `permissive=1` → `0` |
| R3 | User-based policies for Device, Web, App control | PAM/groups → USBGuard, e2guardian filter groups, AppArmor | n/a |
| R4 | Test Mode + report on blocked app launches | `fapolicyd permissive`, AppArmor `complain`, `90-test-suite.sh` | built-in |
| R5 | Web access by website, content type, user, time of day | Squid + e2guardian | filter group 3 = log-only |
| R6 | YouTube Access Controller | e2guardian header injection + DNS restricted mode | per filter group |
| R7 | Web Reputation | e2guardian category/reputation blocklists (+ optional ICAP) | per filter group |

---

## 2. Architecture

Two independent enforcement planes share one identity model.

**Endpoint plane (App + Device control)** runs on each Linux endpoint:

- `fapolicyd` — a userspace daemon hooked into the kernel `fanotify` interface. It decides, in real time, whether a binary or library may execute, based on a **trust database** and an ordered **rule set**. This is the engine for both the deny-list (R1) and the allow-list/default-deny model (R2).
- **AppArmor** — the kernel LSM enabled by default on Ubuntu. Used for application-specific hard denies and confinement, and as the per-user enforcement hook via `pam_apparmor`.
- **USBGuard** — device authorisation by USB descriptor, with runtime approval limited to an admin group (R3, device).

**Network plane (Web control)** runs on a gateway (or per-host):

```
   Browser ──http://gw:8080──▶  e2guardian  ──127.0.0.1:3128──▶  Squid  ──▶ Internet
                                (filtering)                      (cache+auth+time)
```

- **e2guardian** does URL/domain filtering, content-phrase scanning, MIME and file-extension filtering, reputation/category blocking, per-user filter groups, time windows, and the YouTube controller. It is the actively-maintained successor to DansGuardian.
- **Squid** sits upstream as the caching proxy, performs **PAM authentication** (so every request carries a username e2guardian can key policy on), and enforces time-of-day ACLs as a second layer.

The single identity model is POSIX users/groups (sourced from LDAP/AD in production, local accounts in the POC). Squid authenticates the user; e2guardian maps the username to a numbered filter group; USBGuard restricts device approval to `secadmins`; fapolicyd is host-wide with per-user nuance via AppArmor.

---

## 3. Application Control (R1, R2)

### 3.1 How fapolicyd decides

Rules are evaluated **top-to-bottom, first match wins**, across files in `/etc/fapolicyd/rules.d/` read in filename order. The POC ships three:

1. `40-denylist.rules` — explicit blocks (evaluated first so they beat the allow).
2. `50-allowlist.rules` — allow anything in the trust database.
3. `99-default-deny.rules` — `deny_audit perm=any all : all` closes the policy.

A binary is **trusted** when it is in the trust database, which on Debian/Ubuntu is built from the `file` backend: every file installed by `apt`, plus anything you register in `/etc/fapolicyd/fapolicyd.trust`. Because a normal user cannot write to `apt`-managed paths and `/tmp`, `/home`, `/dev/shm` are never trusted, dropping a binary there and running it is denied by default — this is what satisfies R2.

### 3.2 Deny-list (R1)

```
deny_audit perm=execute all : path=/usr/bin/nc
deny_audit perm=execute all : path=/usr/bin/nmap
deny_audit perm=execute all : path=/usr/bin/transmission-gtk
deny_audit perm=execute all : dir=/tmp/
```

`deny_audit` both blocks and writes an audit record, so every blocked launch appears in the Test Mode report.

### 3.3 Allow-list / default-deny (R2)

```
allow perm=execute trust=1 all : all      # trusted binaries may run
...
deny_audit perm=any all : all             # everything else is denied
```

In-house apps not installed via `apt` are added explicitly:

```
fapolicyd-cli --file add /opt/inhouse/bin/myapp
fapolicyd-cli --update
```

### 3.4 AppArmor as the per-application/per-user complement

fapolicyd answers "may this file execute?" globally. When you also need to confine an allowed app, or attach a rule to a specific login, AppArmor does it. The shipped profile `usr.bin.prohibited-app` hard-denies a torrent client and blocks its network and home-directory access. Per-user binding is achieved with `pam_apparmor`, switching a user into a restricted "hat" at login.

### 3.5 Ubuntu caveats (verified)

- `fapolicyd-cli --check-status` can report *"timed out waiting for report"* on Ubuntu 22.04/24.04 even when the daemon is healthy; use `systemctl status fapolicyd` and the audit log instead.
- Set `nice_val = 14` (done in the conf snippet) to avoid the known CPU-starvation behaviour on busy hosts.
- Always stage with `permissive=1` first — a bad allow-list in enforce mode can prevent legitimate programs (including parts of the desktop) from starting.

---

## 4. Device Control (R3)

USBGuard authorises devices by their USB descriptors against `/etc/usbguard/rules.conf` (allow-list model): HID and internal hubs are always allowed, one corporate USB stick is allowed by serial, all mass-storage is blocked, and anything else is rejected.

User scoping is enforced through `IPCAllowedGroups=secadmins` in `usbguard-daemon.conf`: only members of `secadmins` can approve a device at runtime with `usbguard allow-device <id>`. Generate a starting policy from currently attached hardware with `usbguard generate-policy`.

---

## 5. Web Control (R5, R6, R7)

### 5.1 Website allow/deny and reputation

e2guardian filter groups reference list files. `bannedsitelist`/`bannedurllist` deny; `exceptionsitelist` is the allow-list that bypasses filtering; `greysitelist` permits a site but forces a content scan. A strict "deny everything except the allow-list" posture is built by putting `**` in the banned list and the permitted domains in `exceptionsitelist`.

**Web Reputation (R7)** is implemented by subscribing to category feeds (URLBlacklist-/Shallalist-style: malware, phishing, adult, etc.) refreshed on a schedule into `/etc/e2guardian/lists/categories/<cat>/domains` and referenced per group. For live scoring, e2guardian can additionally be chained over **ICAP** to a reputation/AV service.

### 5.2 Content-type filtering

`bannedmimetypelist` blocks by MIME (`application/x-msdownload`, `application/x-dosexec`, …) and `bannedextensionlist` blocks by extension (`.exe`, `.msi`, `.ps1`, `.torrent`). Because SSL-bump is enabled, these apply to HTTPS downloads too.

### 5.3 User-based policy

Squid authenticates against PAM (`basic_pam_auth`); the validated username is passed through to e2guardian, whose `proxy-basic` auth plugin reads it and looks it up in `filtergroupslist` (`username=filterN`) to select group 1 (restricted), 2 (standard) or 3 (test). Each group is a separate `e2guardianfN.conf` with its own lists and thresholds.

### 5.4 Time-of-day control

Two independent layers:

- **Squid** `acl business_hours time MTWHF 09:00-18:00` plus `http_access deny timeboxed_users !business_hours` — coarse, identity-aware, applied before content fetch.
- **e2guardian** `timelist` — fine-grained per-category windows, e.g. social media permitted only at lunch (`12345 1230 1330`).

### 5.5 YouTube Access Controller (R6)

Two mechanisms, applied together for defence in depth:

1. **Header injection** — with SSL-bump on, e2guardian adds `YouTube-Restrict: Strict` (restricted group) or `Moderate` (standard group) to YouTube requests, which forces Google's Restricted Mode for that session.
2. **DNS pinning** — internal DNS CNAMEs `www.youtube.com`/`m.youtube.com` to Google's restricted front-end address, so even non-proxied paths get restricted results. A `/etc/hosts` fallback is shipped in `30-setup-web-filtering.sh`.

HTTPS inspection requires the locally generated CA (`e2guardianca.pem`) to be distributed to client trust stores.

---

## 6. Test Mode & Reporting (R4)

Every layer has a non-enforcing mode so you can measure policy impact before going live:

| Layer | Test Mode | Where it logs |
|-------|-----------|---------------|
| fapolicyd | `permissive = 1` | syslog / `journalctl -t fapolicyd`, auditd `FANOTIFY` |
| AppArmor | `aa-complain <profile>` | kernel log (`apparmor="ALLOWED"` audit lines) |
| USBGuard | `InsertedDevicePolicy=apply-policy` + audit | `journalctl -u usbguard` |
| e2guardian | pilot users → filter group 3 (log-only) | `/var/log/e2guardian/access.log` (`*DENIED*`) |

`scripts/90-test-suite.sh` aggregates all four into one timestamped report under `/var/log/websecpoc/`, including a per-layer count summary of what was (or would have been) blocked — directly satisfying "report generation on the launch of blocked applications". Run it after exercising the system, review, then flip each layer to enforce.

---

## 7. Deployment runbook

```bash
cd scripts
sudo ./00-install-prereqs.sh        # packages
sudo ./40-setup-users-groups.sh     # identity model first
sudo ./10-setup-app-control.sh      # fapolicyd + AppArmor  (TEST MODE)
sudo ./20-setup-device-control.sh   # USBGuard
sudo ./30-setup-web-filtering.sh    # Squid + e2guardian    (assign pilots to grp 3)
# ... exercise the system: launch denied apps, browse banned sites, plug USB ...
sudo ./90-test-suite.sh             # generate the Test Mode report
# Review, then promote to enforce:
#   fapolicyd:  set permissive=0 in /etc/fapolicyd/fapolicyd.conf; systemctl restart fapolicyd
#   AppArmor:   sudo aa-enforce /etc/apparmor.d/usr.bin.prohibited-app
#   USBGuard:   set InsertedDevicePolicy=block
#   e2guardian: move users from filter group 3 to 1/2
```

---

## 8. Validation checklist

- **R1:** As a standard user run `/usr/bin/nmap` → blocked in enforce, logged in test.
- **R2:** Copy `/bin/ls` to `/tmp/ls` and run it → denied (untrusted path).
- **R3:** Non-`secadmins` user runs `usbguard allow-device` → refused; web user `intern.alice` gets the restricted policy, `staff.carol` the standard one.
- **R4:** `90-test-suite.sh` lists the above attempts with counts.
- **R5:** Browse `facebook.com` outside lunch → blocked; download an `.exe` → blocked on content type; same site allowed for `staff.carol`.
- **R6:** YouTube search returns Restricted-Mode results; `YouTube-Restrict` header present.
- **R7:** A domain in the malware category feed is blocked with a reputation reason page.

---

## 9. Production hardening (beyond POC)

Move identity to LDAP/AD (Squid Kerberos/NTLM, SSSD); serve category/reputation feeds from a scheduled job with signature verification; centralise logs to an SIEM and build the report there; manage configs with Ansible; deploy the SSL-bump CA via MDM; and load-test the proxy chain. For air-gapped endpoints, fapolicyd + AppArmor + USBGuard run fully offline; only the reputation feed needs connectivity.
