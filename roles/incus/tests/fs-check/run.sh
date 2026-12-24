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

export DF_FIXTURE="$TMPD/df" DF_CALLS="$TMPD/df-calls" ZPOOL_FIXTURE="$TMPD/zpool" ZFS_FIXTURE="$TMPD/zfs" DRBD_FIXTURE="$TMPD/drbd"
# Two renders: the tools as stubs, and as names that exist nowhere (a host without DRBD or ZFS).
for r in "incus-fs-check fake-" "incus-fs-check-bare no-such-"; do
  set -- $r
  ansible-playbook -i localhost, "$S/render.yml" -e out_dir="$TMPD" -e mounts="$MOUNTS" \
    -e sysfs="$SYSFS" -e script_name="$1" -e tool_prefix="$2" >"$TMPD/render.log" 2>&1 || {
      echo "FAILED to render the template:"; cat "$TMPD/render.log"; exit 1; }
done

reset() { rm -rf "$PROM" "$LOGS" "$SYSFS"; : > "$LOGS"; mkdir -p "$SYSFS"; : > "$MOUNTS"
          : > "$DF_FIXTURE"; : > "$DF_CALLS"; : > "$ZPOOL_FIXTURE"; : > "$ZFS_FIXTURE"; : > "$DRBD_FIXTURE"; }
df_says() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$DF_FIXTURE"; }   # df_says <path> <used> <avail>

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
check "HELP survives a failed run"       '[ "$(grep -c "^# HELP incus_fs" "$PROM")" = 7 ]'
check "so does TYPE"                     '[ "$(grep -c "^# TYPE incus_fs" "$PROM")" = 7 ]'
check "and it exits 0 regardless"        'reset; rm -f "$MOUNTS"; run; [ $? -eq 0 ]'

full() { grep "^incus_fs_full{" "$PROM" | grep -F "$1"; }

echo "== how full: block filesystems, measured with df =="
reset
mount /dev/nvme0n1p2 / ext4 rw 0
mount /dev/nvme0n1p4 /var ext4 rw 0
mount /dev/nvme0n1p1 /boot/efi vfat rw
mount /dev/drbd1002 /var/lib/incus/storage-pools/rackpv/custom/capn_prometheus ext4 rw 0
mount zp0/home /home zfs rw
df_says / 95 5; df_says /var 89 11; df_says /boot/efi 92 8
df_says /var/lib/incus/storage-pools/rackpv/custom/capn_prometheus 90 10
run
check "95% is published, as the used fraction" 'full "mountpoint=\"/\",fstype=\"ext4\"} 0.9500" >/dev/null'
check "89% is not"                             '! full "mountpoint=\"/var\"" >/dev/null'
check "vfat (the EFI partition) is judged too" 'full "mountpoint=\"/boot/efi\",fstype=\"vfat\"} 0.9200" >/dev/null'
check "exactly at the line counts"             'full "capn_prometheus\",fstype=\"ext4\"} 0.9000" >/dev/null'
check "a ZFS mount is not df-ed"               '! grep -qx /home "$DF_CALLS"'
check "and counted"                            'metric "incus_fs_full_count 3" >/dev/null'
check "the check still succeeds"               'metric "incus_fs_check_success 1" >/dev/null'

echo "== df is asked about the real path =="
reset
mount /dev/nvme0n1p2 / ext4 rw 0
printf '%s\n' '/dev/sdc1 /mnt/with\040space ext4 rw 0 0' >> "$MOUNTS"
run
check "\\040 is decoded before df"            'grep -qx "/mnt/with space" "$DF_CALLS"'

echo "== a df that fails is a failed check, not an all-clear =="
reset
mount /dev/nvme0n1p2 / ext4 rw 0
df_says / FAIL 0
run
check "it refuses to claim success"            'metric "incus_fs_check_success 0" >/dev/null'
check "naming the mount"                       'grep -q "df failed on /" "$LOGS"'

echo "== ZFS: every pool, and datasets against their quota =="
reset
mount /dev/nvme0n1p2 / ext4 rw 0
printf 'zp0\t1000\t930\nbackup\t1000\t500\n' > "$ZPOOL_FIXTURE"
# name used referenced quota refquota mountpoint
printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
  zp0/incus/custom/capn_ci-images 960 100 1000 0 /var/lib/incus/storage-pools/default/custom/capn_ci-images \
  zp0/incus/containers/capn_node 100 910 0 1000 /var/lib/incus/storage-pools/default/containers/capn_node \
  zp0/home 900000 900000 0 0 /home \
  zp0/incus/custom/capn_roomy 100 100 1000 1000 none > "$ZFS_FIXTURE"
run
check "both pools are published"               'metric "incus_zpool_used_ratio{pool=\"zp0\"} 0.9300" >/dev/null && metric "incus_zpool_used_ratio{pool=\"backup\"} 0.5000" >/dev/null'
check "a dataset near its quota is full"       'full "device=\"zp0/incus/custom/capn_ci-images\"" | grep -q "fstype=\"zfs\"} 0.9600"'
check "a dataset near its refquota is full"    'full "device=\"zp0/incus/containers/capn_node\"" | grep -q "} 0.9100"'
check "a dataset with no quota is not judged"  '! full "zp0/home" >/dev/null'
check "a roomy one has no series"              '! full "capn_roomy" >/dev/null'
check "counted with the block filesystems"     'metric "incus_fs_full_count 2" >/dev/null'

echo "== DRBD: a copy that is not up to date =="
reset
mount /dev/nvme0n1p2 / ext4 rw 0
cat > "$DRBD_FIXTURE" <<'JSON'
[{"name": "detached", "suspended": false, "devices": [{"volume": 0, "disk-state": "Diskless", "client": false}]},
 {"name": "resyncing", "suspended": false, "devices": [{"volume": 0, "disk-state": "Inconsistent", "client": false}]},
 {"name": "by-design", "suspended": false, "devices": [{"volume": 0, "disk-state": "Diskless", "client": true}]},
 {"name": "healthy", "suspended": false, "devices": [{"volume": 0, "disk-state": "UpToDate", "client": false}]}]
JSON
run
check "a detached disk is published"           'metric "drbd_replica_lost{resource=\"detached\",state=\"Diskless\"} 1" >/dev/null'
check "so is one still resyncing"              'metric "drbd_replica_lost{resource=\"resyncing\",state=\"Inconsistent\"} 1" >/dev/null'
check "diskless by design is not"              '! grep -q "^drbd_replica_lost{resource=\"by-design\"" "$PROM"'
check "nor is a healthy one"                   '! grep -q "^drbd_replica_lost{resource=\"healthy\"" "$PROM"'
check "and they are counted"                   'metric "drbd_replicas_lost 2" >/dev/null'

echo "== DRBD: suspended I/O =="
reset
mount /dev/nvme0n1p2 / ext4 rw 0
cat > "$DRBD_FIXTURE" <<'JSON'
[{"name": "incus-volume-98ec", "role": "Primary", "suspended": true, "suspended-user": false,
  "suspended-no-data": false, "suspended-fencing": false, "suspended-quorum": true},
 {"name": "linstor_db", "role": "Secondary", "suspended": false, "suspended-user": false,
  "suspended-no-data": false, "suspended-fencing": false, "suspended-quorum": false}]
JSON
run
check "a suspended resource is published, with why" 'metric "drbd_resource_suspended{resource=\"incus-volume-98ec\",reason=\"quorum\"} 1" >/dev/null'
check "a running one is not"                   '! grep -q "^drbd_resource_suspended{resource=\"linstor_db\"" "$PROM"'
check "and they are counted"                   'metric "drbd_resources_suspended 1" >/dev/null'
check "nothing suspended is a 0, not silence"  'reset; mount /dev/x / ext4 rw 0; echo "[]" > "$DRBD_FIXTURE"; run;
                                                metric "drbd_resources_suspended 0" >/dev/null && ! grep -q "^drbd_resource_suspended{" "$PROM"'

echo "== a tool that fails, or hangs, is a failed check =="
reset; mount /dev/x / ext4 rw 0; echo FAIL > "$DRBD_FIXTURE"; run
check "drbdsetup failing"                      'metric "incus_fs_check_success 0" >/dev/null && grep -q "drbdsetup status failed" "$LOGS"'
reset; mount /dev/x / ext4 rw 0; echo "not json" > "$DRBD_FIXTURE"; run
check "drbdsetup output that is not JSON"      'metric "incus_fs_check_success 0" >/dev/null && grep -q "could not parse" "$LOGS"'
reset; mount /dev/x / ext4 rw 0; echo FAIL > "$ZPOOL_FIXTURE"; run
check "zpool failing"                          'metric "incus_fs_check_success 0" >/dev/null'
reset; mount /dev/x / ext4 rw 0; echo HANG > "$ZPOOL_FIXTURE"
started=$(date +%s); run; took=$(( $(date +%s) - started ))
check "a hanging zpool is cut off by the timeout" '[ "$took" -lt 10 ] && metric "incus_fs_check_success 0" >/dev/null'

echo "== a host without DRBD or ZFS =="
reset
mount /dev/nvme0n1p2 / ext4 rw 0
"$TMPD/incus-fs-check-bare"
check "absent tools are skipped, not failed"   'metric "incus_fs_check_success 1" >/dev/null'
check "and publish nothing"                    '! grep -qE "^(incus_zpool_used_ratio|drbd_resource)" "$PROM"'

echo; echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ]
