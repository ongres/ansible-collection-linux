#!/bin/bash
# The DRBD readahead (tasks/readahead.yml) against a throwaway systemd container.
#
#   bash roles/linstor/tests/readahead/run.sh     needs docker (--privileged) and community.docker
#
# The devices are plain files on a tmpfs over the container's /sys/block, and udevadm is a stub: no
# DRBD, and the host's devices are out of reach. It guards the timer; the udev rule is only
# checked for its text.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
TMPD="$(mktemp -d)"
SYS="linstor-readahead-$$"
trap 'docker rm -f -v "$SYS" >/dev/null 2>&1; rm -rf "$TMPD"' EXIT
export ANSIBLE_ROLES_PATH="$S/../../.."
pass=0; fail=0
ok() { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
ko() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; }
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else ko "$1"; fi; }

docker run -d --name "$SYS" --privileged --tmpfs /run --tmpfs /tmp ubuntu:24.04 sh -c '
  apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends systemd systemd-sysv python3 >/dev/null 2>&1
  mount -t tmpfs tmpfs /sys/block || exit 1
  for d in drbd1000 drbd1004 nvme0n1; do mkdir -p /sys/block/$d/queue; echo 65536 >/sys/block/$d/queue/read_ahead_kb; done
  mkdir -p /etc/udev/rules.d
  printf "#!/bin/sh\necho \"\$@\" >>/var/tmp/udevadm-calls\n" >/usr/bin/udevadm; chmod +x /usr/bin/udevadm
  exec /sbin/init' >/dev/null || exit 1
in_sys() { docker exec "$SYS" "$@"; }
for _ in $(seq 60); do in_sys systemctl list-units >/dev/null 2>&1 && break; sleep 1; done
in_sys grep -q ' /sys/block tmpfs ' /proc/mounts || { echo "FAILED: /sys/block is not the tmpfs"; exit 1; }
printf 'target ansible_connection=community.docker.docker ansible_host=%s ansible_python_interpreter=/usr/bin/python3\n' "$SYS" >"$TMPD/inv"
play() { ansible-playbook -i "$TMPD/inv" "$S/readahead.yml" -e "{\"test_kb\": $1}" "${@:2}" >"$TMPD/out" 2>&1 || { echo "FAILED: the playbook did not run"; tail -20 "$TMPD/out"; exit 1; }; }
changed() { grep -Eq 'changed=[1-9]' "$TMPD/out"; }
ra() { in_sys cat "/sys/block/$1/queue/read_ahead_kb"; }
set_ra() { in_sys sh -c "echo $2 >/sys/block/$1/queue/read_ahead_kb"; }
RULE=/etc/udev/rules.d/99-ongres-drbd-readahead.rules

play '""'
check "not declared: nothing to change"          '! changed'
play 128 --check
check "check mode on a new host passes"          'grep -q "failed=0" "$TMPD/out" && [ "$(ra drbd1004)" = 65536 ]'
play 128
check "the devices are set at once"              '[ "$(ra drbd1000) $(ra drbd1004)" = "128 128" ]'
check "a disk that is not DRBD is left alone"    '[ "$(ra nvme0n1)" = 65536 ]'
check "the rule has the value, and was loaded"   'in_sys grep -q "read_ahead_kb}=\"128\"" $RULE && in_sys grep -q -- --reload-rules /var/tmp/udevadm-calls'
check "the units verify"                         'in_sys systemd-analyze verify /etc/systemd/system/drbd-readahead.service /etc/systemd/system/drbd-readahead.timer'
check "enabled and active"                       'in_sys systemctl is-enabled drbd-readahead.timer && in_sys systemctl is-active drbd-readahead.timer'
play 128
check "a second run changes nothing"             '! changed'
set_ra drbd1004 65536
for _ in $(seq 65); do [ "$(ra drbd1004)" = 128 ] && break; sleep 1; done
check "a reset value is put back by the timer"   '[ "$(ra drbd1004)" = 128 ]'
check "... and is logged"                        'in_sys journalctl -u drbd-readahead.service --no-pager | grep -q "drbd1004.* was 65536"'
check "... without a start line every minute"    '! in_sys journalctl -u drbd-readahead.service --no-pager | grep -qE "Starting|Finished"'
play 256
check "a new value takes effect"                 '[ "$(ra drbd1000) $(ra drbd1004)" = "256 256" ]'
play '""'
check "no longer declared: nothing left"         '! in_sys sh -c "ls $RULE /etc/systemd/system/drbd-readahead.* /etc/systemd/system/timers.target.wants/drbd-readahead.timer 2>/dev/null | grep ."'
play '""'
check "no longer declared, again: no change"     '! changed'

echo; echo "passed $pass, failed $fail"; [ "$fail" = 0 ]
