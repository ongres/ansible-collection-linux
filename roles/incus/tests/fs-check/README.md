# ext4 health publisher — offline tests

```
./run.sh
```

No root, no kernel, no Incus. Ansible renders the **real** `incus-fs-check.sh.j2` against a fixture
mount table and a fixture `/sys/fs/ext4`; `logger` is a stub on `PATH`. 30 assertions.

## Why the suite exists

When ext4 cannot write its journal it refuses every write until it is unmounted and checked, and on
a current kernel the mount table then says `rw,...,emergency_ro` — still `rw`. On 2026-10-28 a DRBD
quorum loss did that to two LINSTOR volumes on a rack member; garm and Prometheus stopped writing
for 27 hours and nothing paged, because everything watching mount options read the first one.

So the cases guard the two ways this monitor can look fine and say nothing: reading the wrong
option, and publishing "0 unhealthy" from a table it never read.

## What is covered

| Group | Cases |
|---|---|
| A healthy host | ext4 counted, non-ext4 skipped, count 0, **no** per-mount series, success, timestamp, nothing logged |
| 2026-10-28 | `emergency_ro` found behind `rw`, on both volumes, counted; a healthy mount gets no series |
| Older kernels | `ro` plus a non-zero `errors_count` is a shutdown; `ro` without errors is not |
| Errors on a writable fs | published as `reason="errors"`; `emergency_ro` wins when both hold |
| Device resolution | a `/dev/mapper` symlink is read from sysfs as `dm-N`, labelled as mounted |
| Only ext4 | zfs and squashfs are neither counted nor reported, `emergency_ro` or not |
| Escaping | `/proc/mounts`' `\040` reaches the label with its backslash doubled |
| Not an all-clear | an unreadable table, and a table with no ext4, both refuse success and log |
| The file is always complete | all five `HELP`/`TYPE` lines survive a failed run; exit 0 regardless |

## Mutation-checked

| Mutation in `incus-fs-check.sh.j2` | Result |
|---|---|
| `emergency_ro` not detected | 5 failures |
| an unreadable table reports success | 1 failure |
| every fstype judged | 5 failures |
| sysfs looked up by path, not by kernel device | 2 failures |
| no backslash escaping in labels | 1 failure |

## Not covered

A real `emergency_ro` mount, which needs root and a filesystem made to fail. The role's apply step
runs the checker against the live table and prints any unhealthy mount in the recap.
