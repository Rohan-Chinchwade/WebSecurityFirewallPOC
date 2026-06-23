#!/usr/bin/env bash
#
# 40-setup-users-groups.sh
# Establishes the user/group model that ties Device, Web and Application Control
# to identities (requirement: "user-based policies"). Run as root.
#
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }

echo "==> Creating policy groups"
for g in secadmins web_restricted web_standard app_allowlist; do
  getent group "$g" >/dev/null || groupadd "$g"
done

echo "==> Creating demo users and assigning them to policy groups"
# (POC demo accounts; in production these come from LDAP/AD.)
create_user() { id "$1" &>/dev/null || useradd -m -s /bin/bash "$1"; }

create_user intern.alice; usermod -aG web_restricted,app_allowlist intern.alice
create_user staff.carol;  usermod -aG web_standard,app_allowlist  staff.carol
create_user pilot.erin;   usermod -aG web_standard               pilot.erin
create_user admin.frank;  usermod -aG secadmins                  admin.frank

cat <<'NOTE'

How identity drives each control:
  * Web    -> Squid PAM auth provides the username; e2guardian maps it to a
              filter group via /etc/e2guardian/lists/filtergroupslist.
  * Device -> only 'secadmins' can approve USB devices (USBGuard IPCAllowedGroups).
  * App    -> fapolicyd is host-wide; per-user nuance is enforced with AppArmor
              profiles attached to a user's login session (pam_apparmor) and by
              restricting interpreters to members of 'app_allowlist'.

Set passwords for the demo users with:  passwd <username>
NOTE
