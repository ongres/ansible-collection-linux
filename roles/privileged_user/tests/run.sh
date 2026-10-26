#!/bin/bash
# The privileged_user role against a throwaway Ubuntu container: the accounts the identity
# descriptor renders (identity/rendered/ansible.json in the infra repository), one per tier, then
# what changes when a tier changes, a key goes, or a person leaves.
#
#   bash roles/privileged_user/tests/run.sh          needs docker and community.docker
#
# What it guards: an admin is NOPASSWD with a locked password, an operator's sudo asks for the
# password read from the secret, a developer has no sudo at all; authorized_keys holds exactly the
# listed keys; losing sudo takes it away; the prune removes only accounts the role made.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
COLL="$(mktemp -d)"; mkdir -p "$COLL/ansible_collections/ongres"
ln -s "$(cd "$S/../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
TMPD="$(mktemp -d)"
NAME="privileged-user-test-$$"
trap 'docker rm -f "$NAME" >/dev/null 2>&1; rm -rf "$COLL" "$TMPD"' EXIT
export ANSIBLE_COLLECTIONS_PATH="$COLL:${ANSIBLE_COLLECTIONS_PATH:-$HOME/.ansible/collections:/usr/share/ansible/collections}"
pass=0; fail=0

docker run -d --name "$NAME" ubuntu:24.04 sleep infinity >/dev/null || { echo "docker run failed"; exit 1; }
docker exec "$NAME" sh -c 'apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3 sudo >/dev/null' ||
	{ echo "could not install python3 in the container"; exit 1; }
# Accounts nobody's list names: one made by hand, and the bootstrap user. The prune must leave both.
docker exec "$NAME" sh -c 'useradd -m dave && useradd -m ansible'
printf 'target ansible_connection=community.docker.docker ansible_host=%s ansible_python_interpreter=/usr/bin/python3\n' "$NAME" >"$TMPD/inv"

HASH='$6$saltsalt$Xr8aV0nMxNtk2BPZhOkKLmeBqeN0b7dYpg/AlZRj.dKgKY0XaK5RtYFjfG0v2Ru3ny1Zk8E6/m6Pb8BFZD/GW1'
printf '#!/bin/sh\n[ "$1" = core/people/server-password-bob ] && echo %s\n' "'$HASH'" >"$TMPD/secret"
chmod +x "$TMPD/secret"
K1='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA k1'
K2='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB k2'

# run <expect ok|fail> <scenario json> [ansible-playbook options]
run() {
	printf '%s' "$2" >"$TMPD/vars.json"
	ansible-playbook -i "$TMPD/inv" "$S/accounts.yml" -e "@$TMPD/vars.json" \
		-e "privileged_user_secret_command=$TMPD/secret" "${@:3}" >"$TMPD/out" 2>&1
	local rc=$? got=ok
	[ $rc -ne 0 ] && got=fail
	if [ "$got" = "$1" ]; then pass=$((pass + 1)); printf '  ok   %s\n' "$DESC"
	else fail=$((fail + 1)); printf '  FAIL %s (expected %s)\n' "$DESC" "$1"; tail -25 "$TMPD/out"; fi
}
check() { # check <description> <shell condition run in the container>
	if docker exec "$NAME" sh -c "$2" >/dev/null 2>&1; then pass=$((pass + 1)); printf '  ok   %s\n' "$1"
	else fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; fi
}
in_sudo() { echo "id -nG $1 | tr ' ' '\n' | grep -qx sudo"; }
locked() { echo "passwd -S $1 | awk '{print \$2}' | grep -qx L"; }

# The identity render's accounts, one per tier (providers/host.yaml), as ansible.json gives them.
ADMIN="{\"name\": \"alice\", \"ssh_keys\": [\"$K1\", \"$K2\"], \"groups\": [\"sudo\"], \"passwordless_sudo\": true, \"tier\": \"admin\", \"via\": \"team admins\"}"
OPERATOR='{"name": "bob", "ssh_keys": ["'"$K1"'"], "groups": ["sudo"], "passwordless_sudo": false, "password_secret": "core/people/server-password-bob", "tier": "operator", "via": "override"}'
DEVELOPER='{"name": "carol", "ssh_keys": ["'"$K2"'"], "groups": [], "passwordless_sudo": false, "tier": "developer", "via": "project"}'
COMMON='"privileged_user_marker_group": "identity-managed", "privileged_user_exclusive_keys": true'

echo "== one account per tier =="
DESC="admin, operator, developer created"
run ok "{\"privileged_users\": [$ADMIN, $OPERATOR, $DEVELOPER], $COMMON}"
check "admin: NOPASSWD sudoers"                 "grep -qx 'alice ALL=(ALL) NOPASSWD:ALL' /etc/sudoers.d/alice"
check "admin: password locked"                  "$(locked alice)"
check "admin: both keys, nothing else"          "[ \$(wc -l </home/alice/.ssh/authorized_keys) -eq 2 ]"
check "operator: sudo asks for the password"    "grep -qx 'bob ALL=(ALL) ALL' /etc/sudoers.d/bob"
check "operator: the password from the secret"  "getent shadow bob | cut -d: -f2 | grep -qF '$HASH'"
check "developer: no sudoers file"              "[ ! -e /etc/sudoers.d/carol ]"
check "developer: not in sudo"                  "! $(in_sudo carol)"
check "developer: password locked"              "$(locked carol)"
check "all three carry the marker group"        "for u in alice bob carol; do id -nG \$u | grep -qw identity-managed || exit 1; done"

DESC="a second run changes nothing"
run ok "{\"privileged_users\": [$ADMIN, $OPERATOR, $DEVELOPER], $COMMON}"
if grep -qE 'changed=0 .*failed=0' "$TMPD/out"; then pass=$((pass + 1)); echo "  ok   idempotent"
else fail=$((fail + 1)); echo "  FAIL not idempotent:"; grep -E '^(changed|TASK)|changed:' "$TMPD/out" | tail -20; fi

echo "== a tier and a key change =="
docker exec "$NAME" sh -c "echo 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC hand-added' >>/home/alice/.ssh/authorized_keys"
ADMIN1="{\"name\": \"alice\", \"ssh_keys\": [\"$K1\"], \"groups\": [\"sudo\"], \"passwordless_sudo\": true}"
BOB_DEV='{"name": "bob", "ssh_keys": ["'"$K1"'"], "groups": [], "passwordless_sudo": false, "tier": "developer"}'
DESC="alice drops a key, bob drops to developer"
run ok "{\"privileged_users\": [$ADMIN1, $BOB_DEV, $DEVELOPER], $COMMON}"
check "alice: exactly the one listed key"       "grep -qF k1 /home/alice/.ssh/authorized_keys && ! grep -qE 'k2|hand-added' /home/alice/.ssh/authorized_keys"
check "bob: out of the sudo group"              "! $(in_sudo bob)"
check "bob: sudoers file gone"                  "[ ! -e /etc/sudoers.d/bob ]"
check "bob: password locked again"              "$(locked bob)"

echo "== a person leaves =="
DESC="carol is no longer listed, prune on"
run ok "{\"privileged_users\": [$ADMIN1, $BOB_DEV], $COMMON, \"privileged_user_prune\": true}"
check "carol removed"                           "! getent passwd carol"
check "a hand-made account is left alone"       "getent passwd dave"
check "the bootstrap user is left alone"        "getent passwd ansible"
check "the listed ones stay"                    "getent passwd alice && getent passwd bob"

echo "== a laptop: the scalar form, unchanged =="
DESC="scalar privileged_user_* with a password"
run ok "{\"privileged_user_name\": \"erin\", \"privileged_user_password\": \"$HASH\", \"privileged_user_ssh_keys\": \"$K1\"}"
check "erin: sudo with a password"              "$(in_sudo erin) && grep -qx 'erin ALL=(ALL) ALL' /etc/sudoers.d/erin"
check "erin: the given password"                "getent shadow erin | cut -d: -f2 | grep -qF '$HASH'"

echo "== check mode: what --check --diff reports before the first deploy =="
GINA='{"name": "gina", "ssh_keys": ["'"$K1"'"], "groups": ["sudo"], "passwordless_sudo": true}'
DESC="a new account in check mode does not fail"
run ok "{\"privileged_users\": [$ADMIN1, $BOB_DEV, $GINA], $COMMON}" --check --diff
check "and creates nothing"                     "! getent passwd gina"

echo "== a generated, empty list =="
DESC="no accounts and no fallback: nothing is created, the rest is pruned"
run ok "{\"privileged_users\": [], \"privileged_user_scalar_fallback\": false, $COMMON, \"privileged_user_prune\": true}"
check "no admin user from the scalars"          "! getent passwd admin"
check "alice and bob pruned"                    "! getent passwd alice && ! getent passwd bob"

echo "== refusals =="
DESC="a password secret that is empty"
run fail '{"privileged_users": [{"name": "frank", "groups": ["sudo"], "password_secret": "core/people/nothing-here"}]}'
grep -q 'is empty or could not be read' "$TMPD/out" && pass=$((pass + 1)) && echo "  ok   and says so" ||
	{ fail=$((fail + 1)); echo "  FAIL message missing"; grep -E "fatal|msg" "$TMPD/out" | tail -5; }
DESC="an unknown field is refused by the argument spec"
run fail '{"privileged_users": [{"name": "frank", "passwd": "x"}]}'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
