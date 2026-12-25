#!/bin/bash
# Offline tests for the inotify usage publisher. The REAL template is rendered by Ansible; `find`
# and `logger` are stubs fed by environment variables. No root, no kernel, no Incus.
#
# What they guard: a monitor that looks fine and reports nothing useful. Every failure mode here is
# one where the .prom file still exists and still parses — a limit that could not be read, a walk
# that returned nothing, a top-N that silently published everything. None of those raise an error;
# they produce a graph that says zero, which reads as "plenty of room".
set -u
S="$(cd "$(dirname "$0")" && pwd)"
TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT
export PATH="$S/bin:$PATH"
export LOGS="$TMPD/logs"
MAXFILE="$TMPD/max_user_instances"
PROM="$TMPD/incus_inotify.prom"
pass=0; fail=0

render() {  # render [top]
  ansible-playbook -i localhost, "$S/render.yml" \
    -e out_dir="$TMPD" -e maxfile="$MAXFILE" ${1:+-e top=$1} >"$TMPD/render.log" 2>&1 || {
      echo "FAILED to render the template:"; cat "$TMPD/render.log"; exit 1; }
}

reset() { rm -f "$PROM" "$LOGS"; : > "$LOGS"; printf '1048576\n' > "$MAXFILE"; }

check() {  # check <description> <condition-as-string>
  if eval "$2"; then pass=$((pass+1)); printf '  ok   %s\n' "$1"
  else fail=$((fail+1)); printf '  FAIL %s\n' "$1"; fi
}

metric() { grep -F "$1" "$PROM"; }

render

echo "== a normal reading =="
reset
UIDS='1000000\n1000000\n1000000\n0\n0\n1000\n' "$TMPD/incus-inotify-check"
check "the ceiling is published"        'metric "incus_inotify_instances_max 1048576" >/dev/null'
check "the busiest uid gets a series"   'metric "incus_inotify_instances_used{uid=\"1000000\"} 3" >/dev/null'
check "and so do the others"            'metric "incus_inotify_instances_used{uid=\"0\"} 2" >/dev/null &&
                                         metric "incus_inotify_instances_used{uid=\"1000\"} 1" >/dev/null'
check "the busiest count stands alone"  'metric "incus_inotify_instances_used_max 3" >/dev/null'
check "every uid is counted"            'metric "incus_inotify_uids 3" >/dev/null'
check "the check reports success"       'metric "incus_inotify_check_success 1" >/dev/null'
check "with a timestamp"                'grep -qE "^incus_inotify_check_timestamp_seconds [0-9]{10}$" "$PROM"'
check "and it said nothing to syslog"   '[ ! -s "$LOGS" ]'

echo "== the label set is bounded =="
render 2
reset
UIDS='1000000\n1000000\n1000000\n0\n0\n1000\n' "$TMPD/incus-inotify-check"
check "only the top 2 uids get series"  '[ "$(grep -c "^incus_inotify_instances_used{" "$PROM")" = 2 ]'
check "the busiest is one of them"      'metric "incus_inotify_instances_used{uid=\"1000000\"} 3" >/dev/null'
check "the smallest is not"             '! metric "incus_inotify_instances_used{uid=\"1000\"}" >/dev/null'
check "but every uid is still counted"  'metric "incus_inotify_uids 3" >/dev/null'
check "and the busiest count is intact" 'metric "incus_inotify_instances_used_max 3" >/dev/null'
render

echo "== a walk that returned nothing is not an empty host =="
reset
UIDS='' "$TMPD/incus-inotify-check"
check "it refuses to claim success"     'metric "incus_inotify_check_success 0" >/dev/null'
check "usage is published as zero"      'metric "incus_inotify_instances_used_max 0" >/dev/null &&
                                         metric "incus_inotify_uids 0" >/dev/null'
check "no per-uid series are invented"  '! grep -q "^incus_inotify_instances_used{" "$PROM"'
check "and it said so"                  'grep -q "no inotify instances at all" "$LOGS"'

echo "== no ceiling means no ratio =="
reset; rm -f "$MAXFILE"
UIDS='0\n0\n' "$TMPD/incus-inotify-check"
check "it refuses to claim success"     'metric "incus_inotify_check_success 0" >/dev/null'
check "and publishes no ceiling"        '! grep -q "^incus_inotify_instances_max " "$PROM"'
check "naming the file it could not read" 'grep -q "max_user_instances" "$LOGS"'

reset; printf 'not a number\n' > "$MAXFILE"
UIDS='0\n0\n' "$TMPD/incus-inotify-check"
check "a junk ceiling is refused too"   'metric "incus_inotify_check_success 0" >/dev/null'
check "and not published"               '! grep -q "^incus_inotify_instances_max " "$PROM"'

echo "== the file is always complete =="
reset
UIDS='' "$TMPD/incus-inotify-check"
check "HELP survives a failed run"      '[ "$(grep -c "^# HELP incus_inotify" "$PROM")" = 6 ]'
check "so does TYPE"                    '[ "$(grep -c "^# TYPE incus_inotify" "$PROM")" = 6 ]'
check "and it exits 0 regardless"       'reset; UIDS="" "$TMPD/incus-inotify-check"; [ $? -eq 0 ]'

echo "== the stub refuses a walk that is not the right walk =="
check "a checker that dropped -lname would fail loudly" \
  'printf "find stub check\n" >/dev/null; PATH="$S/bin:$PATH" find /proc -printf "%U\n" 2>&1 | grep -q "not filtering on inotify links"'
check "and so would one that dropped %U" \
  'PATH="$S/bin:$PATH" find /proc -lname "anon_inode:*inotify*" 2>&1 | grep -q "not printing the owning uid"'

echo; echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ]
