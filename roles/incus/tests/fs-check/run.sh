#!/bin/bash
# Offline tests for the ext4 health publisher. The REAL template is rendered by Ansible against a
# fixture mount table and a fixture /sys/fs/ext4; `logger` is a stub. No root, no kernel, no Incus.
#
# What they guard: the one reading that matters is "this filesystem refuses writes", and the mount
# table spells it `rw,...,emergency_ro` — a checker that reads the first option, or that publishes
# all-clear from a table it could not read, looks healthy and never fires.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT
export PATH="$S/bin:$PATH"
export LOGS="$TMPD/logs"
MOUNTS="$TMPD/mounts"
SYSFS="$TMPD/sys"
PROM="$TMPD/incus_fs.prom"
pass=0; fail=0

ansible-playbook -i localhost, "$S/render.yml" \
  -e out_dir="$TMPD" -e mounts="$MOUNTS" -e sysfs="$SYSFS" >"$TMPD/render.log" 2>&1 || {
    echo "FAILED to render the template:"; cat "$TMPD/render.log"; exit 1; }

reset() { rm -rf "$PROM" "$LOGS" "$SYSFS"; : > "$LOGS"; mkdir -p "$SYSFS"; : > "$MOUNTS"; }

# mount <device> <mountpoint> <fstype> <options> [errors_count]
mount() {
  printf '%s %s %s %s 0 0\n' "$1" "$2" "$3" "$4" >> "$MOUNTS"
  [ -n "${5:-}" ] || return 0
  mkdir -p "$SYSFS/$(basename "$1")"; printf '%s\n' "$5" > "$SYSFS/$(basename "$1")/errors_count"
}

check() {  # check <description> <condition-as-string>
  if eval "$2"; then pass=$((pass+1)); printf '  ok   %s\n' "$1"
  else fail=$((fail+1)); printf '  FAIL %s\n' "$1"; fi
}

metric() { grep -F "$1" "$PROM"; }
# Only the per-mount series: the HELP line names both reasons, so a bare match would find them there.
series() { grep "^incus_fs_unhealthy{" "$PROM" | grep -F "$1"; }
run() { "$TMPD/incus-fs-check"; }

echo "== a healthy host =="
reset
mount /dev/nvme0n1p2 / ext4 rw,relatime 0
mount /dev/nvme0n1p4 /var ext4 rw,relatime 0
mount /dev/drbd1003 /var/lib/incus/storage-pools/rackpv/custom/capn_garm-state ext4 rw,relatime,discard 0
mount proc /proc proc rw,nosuid
run
check "every ext4 mount is counted"      'metric "incus_fs_mounts_checked 3" >/dev/null'
check "and none is unhealthy"            'metric "incus_fs_unhealthy_mounts 0" >/dev/null'
check "so no per-mount series exists"    '! grep -q "^incus_fs_unhealthy{" "$PROM"'
check "the check reports success"        'metric "incus_fs_check_success 1" >/dev/null'
check "with a timestamp"                 'grep -qE "^incus_fs_check_timestamp_seconds [0-9]{10}$" "$PROM"'
check "and it said nothing to syslog"    '[ ! -s "$LOGS" ]'

echo "== 2026-10-28: shut down behind an rw mount =="
reset
mount /dev/nvme0n1p2 / ext4 rw,relatime 0
mount /dev/drbd1003 /var/lib/incus/storage-pools/rackpv/custom/capn_garm-state ext4 rw,relatime,discard,stripe=8192,emergency_ro 0
mount /dev/drbd1002 /var/lib/incus/storage-pools/rackpv/custom/capn_prometheus ext4 rw,relatime,discard,stripe=8192,emergency_ro 0
run
check "emergency_ro is found though the mount says rw" \
  'metric "incus_fs_unhealthy{device=\"/dev/drbd1003\",mountpoint=\"/var/lib/incus/storage-pools/rackpv/custom/capn_garm-state\",reason=\"emergency_ro\"} 1" >/dev/null'
check "on both volumes"                  'series "device=\"/dev/drbd1002\"" >/dev/null'
check "and counted"                      'metric "incus_fs_unhealthy_mounts 2" >/dev/null'
check "the healthy root has no series"   '! series "device=\"/dev/nvme0n1p2\"" >/dev/null'
check "the check itself still succeeded" 'metric "incus_fs_check_success 1" >/dev/null'

echo "== the older kernels' shape: remounted ro on error =="
reset
mount /dev/sda1 / ext4 ro,relatime 4
mount /dev/sdb1 /srv ext4 ro,relatime 0
run
check "ro with errors is a shutdown"     'series "device=\"/dev/sda1\",mountpoint=\"/\",reason=\"emergency_ro\"" >/dev/null'
check "ro without errors is a choice"    '! series "device=\"/dev/sdb1\"" >/dev/null'
check "so only one is counted"           'metric "incus_fs_unhealthy_mounts 1" >/dev/null'

echo "== an error recorded on a filesystem still taking writes =="
reset
mount /dev/nvme0n1p4 /var ext4 rw,relatime 1
run
check "it is published as errors"        'series "device=\"/dev/nvme0n1p4\",mountpoint=\"/var\",reason=\"errors\"} 1" >/dev/null'
check "and counted"                      'metric "incus_fs_unhealthy_mounts 1" >/dev/null'
check "emergency_ro wins over errors"    'reset; mount /dev/x / ext4 rw,emergency_ro 3; run;
                                          series "reason=\"emergency_ro\"" >/dev/null && ! series "reason=\"errors\"" >/dev/null'

echo "== the sysfs name is the kernel device, not the path =="
reset
mkdir -p "$TMPD/dev/mapper"; ln -sf ../dm-3 "$TMPD/dev/mapper/vg-data"; : > "$TMPD/dev/dm-3"
mkdir -p "$SYSFS/dm-3"; echo 2 > "$SYSFS/dm-3/errors_count"
mount "$TMPD/dev/mapper/vg-data" /data ext4 rw
run
check "a mapper path is resolved to dm-N" 'series "reason=\"errors\"" >/dev/null'
check "and labelled as mounted"          'series "device=\"$TMPD/dev/mapper/vg-data\"" >/dev/null'

echo "== only ext4 is judged =="
reset
mount /dev/nvme0n1p2 / ext4 rw 0
mount zp0/incus /var/lib/incus/storage-pools/default zfs rw,emergency_ro
mount /dev/loop0 /snap/core squashfs ro
run
check "other filesystems are not counted" 'metric "incus_fs_mounts_checked 1" >/dev/null'
check "nor reported"                     'metric "incus_fs_unhealthy_mounts 0" >/dev/null'

echo "== label values are escaped =="
reset
printf '%s\n' '/dev/sdc1 /mnt/with\040space ext4 rw,emergency_ro 0 0' >> "$MOUNTS"
run
check "a backslash is doubled"           'grep -qF "mountpoint=\"/mnt/with\\\\040space\"" "$PROM"'

echo "== a table that could not be read is not an all-clear =="
reset; rm -f "$MOUNTS"
run
check "it refuses to claim success"      'metric "incus_fs_check_success 0" >/dev/null'
check "naming the file"                  'grep -q "cannot read $MOUNTS" "$LOGS"'
check "it checked nothing"               'metric "incus_fs_mounts_checked 0" >/dev/null'

reset
mount proc /proc proc rw
run
check "no ext4 at all refuses success"   'metric "incus_fs_check_success 0" >/dev/null'
check "and says so"                      'grep -q "found no ext4 mount" "$LOGS"'

echo "== the file is always complete =="
reset; rm -f "$MOUNTS"
run
check "HELP survives a failed run"       '[ "$(grep -c "^# HELP incus_fs" "$PROM")" = 5 ]'
check "so does TYPE"                     '[ "$(grep -c "^# TYPE incus_fs" "$PROM")" = 5 ]'
check "and it exits 0 regardless"        'reset; rm -f "$MOUNTS"; run; [ $? -eq 0 ]'

echo; echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ]
