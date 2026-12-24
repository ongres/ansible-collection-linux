#!/bin/bash
# tasks/controller_off.yml against a throwaway systemd container with a stand-in controller unit.
#
#   bash roles/linstor/tests/controller-off/run.sh     needs docker (--privileged) and community.docker
#
# It also checks the condition main.yml includes it under: a declared controller, or a candidate
# whose controller drbd-reactor started, must never be stopped.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
TMPD="$(mktemp -d)"
SYS="linstor-controller-off-$$"
trap 'docker rm -f -v "$SYS" >/dev/null 2>&1; rm -rf "$TMPD"' EXIT
export ANSIBLE_ROLES_PATH="$S/../../.."
pass=0; fail=0
check() { if eval "$2" >/dev/null 2>&1; then pass=$((pass + 1)); echo "  ok   $1"; else fail=$((fail + 1)); echo "  FAIL $1"; fi; }

docker run -d --name "$SYS" --privileged --tmpfs /run --tmpfs /tmp ubuntu:24.04 sh -c '
  apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends systemd systemd-sysv python3 >/dev/null 2>&1
  exec /sbin/init' >/dev/null || exit 1
in_sys() { docker exec "$SYS" "$@"; }
for _ in $(seq 60); do in_sys systemctl list-units >/dev/null 2>&1 && break; sleep 1; done
printf 'target ansible_connection=community.docker.docker ansible_host=%s ansible_python_interpreter=/usr/bin/python3\n' "$SYS" >"$TMPD/inv"
play() { ansible-playbook -i "$TMPD/inv" "$S/play.yml" "$@" >"$TMPD/out" 2>&1 || { echo "FAILED: the playbook did not run"; tail -20 "$TMPD/out"; exit 1; }; }
changed() { grep -Eq 'changed=[1-9]' "$TMPD/out"; }

play
check "not installed: nothing to do"      '! changed'
in_sys sh -c 'printf "[Service]\nExecStart=/bin/sleep infinity\n[Install]\nWantedBy=multi-user.target\n" >/usr/lib/systemd/system/linstor-controller.service; systemctl daemon-reload; systemctl enable --now linstor-controller' >/dev/null 2>&1
check "fixture: running and enabled"      'in_sys systemctl is-active linstor-controller && in_sys systemctl is-enabled linstor-controller'
play --check
check "check mode reports it, only"       'changed && in_sys systemctl is-active linstor-controller'
play
check "stopped"                           '! in_sys systemctl is-active linstor-controller'
check "and disabled"                      '! in_sys systemctl is-enabled linstor-controller'
play
check "a second run changes nothing"      '! changed'

# The condition, read from main.yml itself.
cond() {
  python3 - "$S/../../tasks/main.yml" >"$TMPD/cond.yml" <<'PY'
import sys, yaml
w = [t["when"] for t in yaml.safe_load(open(sys.argv[1])) if t.get("ansible.builtin.include_tasks") == "controller_off.yml"]
assert len(w) == 1
print(yaml.safe_dump([{"hosts": "localhost", "connection": "local", "gather_facts": False,
                       "tasks": [{"name": "included", "ansible.builtin.command": "true", "when": w[0]}]}]))
PY
  ansible-playbook -i localhost, "$TMPD/cond.yml" -e "{\"linstor_controller\": $1, \"linstor_controller_candidate\": $2}" 2>/dev/null | grep -q 'changed=1'
}
check "a satellite-only node: applies"    'cond false false'
check "the controller: never"             '! cond true true'
check "an HA candidate: never"            '! cond false true'

echo; echo "passed $pass, failed $fail"; [ "$fail" = 0 ]
