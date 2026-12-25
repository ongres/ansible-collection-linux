#!/bin/bash
# The scheduled prune (tasks/prune.yml) against two throwaway containers.
#
#   bash roles/docker/tests/prune/run.sh          needs docker (--privileged) and community.docker
#
# What it guards: the commands the unit really runs delete an old unused image and keep one that is
# recent, or that a STOPPED container uses; cache is judged by last use; a changed schedule takes
# effect, a second run changes nothing, and turning the switch off leaves no timer behind.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
TMPD="$(mktemp -d)"
SYS="docker-prune-systemd-$$"; DIND="docker-prune-dind-$$"
trap 'docker rm -f -v "$SYS" "$DIND" >/dev/null 2>&1; rm -rf "$TMPD"' EXIT
export ANSIBLE_ROLES_PATH="$S/../../.."
pass=0; fail=0
ok() { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
ko() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; }
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else ko "$1"; fi; }

docker run -d --privileged --name "$DIND" -e DOCKER_TLS_CERTDIR= docker:29-dind >/dev/null || exit 1
docker run -d --name "$SYS" --privileged --tmpfs /run --tmpfs /tmp ubuntu:24.04 sh -c '
  apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq systemd systemd-sysv python3 >/dev/null 2>&1
  printf "[Service]\nType=oneshot\nRemainAfterExit=yes\nExecStart=/bin/true\n" >/etc/systemd/system/docker.service
  printf "#!/bin/sh\necho \"\$@\" >>/var/tmp/docker-calls\n" >/usr/bin/docker; chmod +x /usr/bin/docker
  exec /sbin/init' >/dev/null || exit 1
in_sys() { docker exec "$SYS" "$@"; }
d() { docker exec "$DIND" docker "$@"; }
for _ in $(seq 60); do in_sys systemctl list-units >/dev/null 2>&1 && d info >/dev/null 2>&1 && break; sleep 1; done
printf 'target ansible_connection=community.docker.docker ansible_host=%s ansible_python_interpreter=/usr/bin/python3\n' "$SYS" >"$TMPD/inv"
play() { ansible-playbook -i "$TMPD/inv" "$S/prune.yml" -e "{\"test_docker_prune\": $1, \"test_on_calendar\": \"$2\"}" "${@:3}" >"$TMPD/out" 2>&1 || { echo "FAILED: the playbook did not run"; tail -20 "$TMPD/out"; exit 1; }; }
changed() { grep -Eq 'changed=[1-9]' "$TMPD/out"; }
next() { in_sys systemctl show docker-prune.timer -p TimersCalendar; }

echo "== the timer =="
play true '*-*-* 04:00:00' --check
check "check mode on a new host passes"          'grep -q "failed=0" "$TMPD/out"'
play true '*-*-* 04:00:00'
check "enabled and active"                       'in_sys systemctl is-enabled docker-prune.timer && in_sys systemctl is-active docker-prune.timer'
check "scheduled for 04:00"                      'next | grep -q "04:00:00"'
check "the units verify"                         'in_sys systemd-analyze verify /etc/systemd/system/docker-prune.service /etc/systemd/system/docker-prune.timer'
check "installing it prunes nothing"             '! in_sys test -e /var/tmp/docker-calls'
play true '*-*-* 04:00:00'
check "a second run changes nothing"             '! changed'
play true '*-*-* 05:00:00'
check "a new schedule takes effect"              'next | grep -q "05:00:00"'
check "a stopped daemon is not started"          '! in_sys systemctl start docker-prune.service; ! in_sys systemctl is-active docker.service'
in_sys systemctl start docker.service
check "runs with the daemon up"                  'in_sys systemctl start docker-prune.service'
check "images first, then cache"                 '[ "$(in_sys cut -d" " -f1,2 /var/tmp/docker-calls | xargs)" = "image prune builder prune" ]'
mapfile -t CMDS < <(in_sys sed -n 's|^ExecStart=/usr/bin/docker ||p' /etc/systemd/system/docker-prune.service)
[ "${#CMDS[@]}" = 2 ] || { echo "FAILED: the unit has ${#CMDS[@]} commands, not 2"; exit 1; }
play false '*-*-* 05:00:00'
check "switched off: no unit left"               '! in_sys sh -c "ls /etc/systemd/system/docker-prune.* /etc/systemd/system/timers.target.wants/docker-prune.timer"'
play false '*-*-* 05:00:00'
check "switched off again: nothing to change"    '! changed'

echo "== what the commands delete =="
build() { # build <tag> <created, epoch seconds>
  docker exec "$DIND" sh -c "mkdir -p /b && echo $1 >/b/f && printf 'FROM scratch\nCOPY f /f\nCMD [\"/f\"]\n' >/b/Dockerfile &&
    docker build -q --build-arg SOURCE_DATE_EPOCH=$2 -t $1 /b"; }
NOW=$(date +%s)
build old-unused $((NOW - 30 * 86400)) >/dev/null
build old-stopped $((NOW - 30 * 86400)) >/dev/null
build new-unused $((NOW - 86400)) >/dev/null
d create --name keeper old-stopped >/dev/null
has() { d image inspect "$1"; }
cache() { d buildx du | grep -cE '^[a-z0-9]{25}'; }
check "fixtures: three images, and cache"        'has old-unused && has old-stopped && has new-unused && [ "$(cache)" -gt 0 ]'
for c in "${CMDS[@]}"; do d $c >"$TMPD/prune" 2>&1 || { ko "docker $c"; cat "$TMPD/prune"; }; done
check "old and unused: deleted"                  '! has old-unused'
check "old, used by a stopped container: kept"   'has old-stopped'
check "recent and unused: kept"                  'has new-unused'
check "the stopped container: kept"              'd inspect keeper'
check "cache used just now: kept"                '[ "$(cache)" -gt 0 ]'
sleep 2
d ${CMDS[1]/until=168h/until=1s} >/dev/null 2>&1
check "cache unused for longer than the limit: deleted" '[ "$(cache)" = 0 ]'

echo; echo "passed $pass, failed $fail"; [ "$fail" = 0 ]
