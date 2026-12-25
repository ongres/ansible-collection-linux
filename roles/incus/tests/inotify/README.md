# inotify usage publisher — offline tests

```
./run.sh
```

No root, no kernel, no Incus. Ansible renders the **real** `incus-inotify-check.sh.j2`;
`find` and `logger` are stubs on `PATH`, driven by environment variables. 27 assertions.

## Why the suite exists

`fs.inotify.max_user_instances` is charged per host uid, and every unprivileged Incus instance on
a member shares one idmap base — so a member's Kubernetes nodes and CI job pods all draw on a
single pool. Running out names itself nowhere: containerd's CRI plugin fails with `too many open
files`, no socket appears, and `kubeadm join` dies complaining about the container runtime.

Which makes the failure mode of the *monitor* the thing to guard. Every case here leaves a `.prom`
file that exists and parses; what differs is whether it says something true. A ceiling that could
not be read, a walk that returned nothing, a top-N that quietly published everything — none of
them raise an error, and all of them produce a graph reading zero, which looks like plenty of room.

## Stub environment

| Variable | Feeds |
|---|---|
| `UIDS` | what the `/proc` walk returns — one uid per line, `\n` escapes interpreted |
| `LOGS` | file the `logger` stub appends to |

`bin/find` **refuses** any call that is not the one the checker should make: it requires both the
`-lname anon_inode:*inotify*` filter and `-printf %U\n`. Dropping the first would count every open
file descriptor on the host; dropping the second would group by something that is not a uid. A
stub that accepted whatever the code did would prove nothing — two cases assert the refusals fire.

## What is covered

| Group | Cases |
|---|---|
| A normal reading | ceiling published; per-uid series; `_used_max` standing alone; uid count; success; a 10-digit timestamp; nothing logged |
| The label set is bounded | `incus_inotify_top_uids` truncates the series but not the uid count or `_used_max` |
| An empty walk | refuses success, publishes zero rather than nothing, invents no per-uid series, logs |
| No ceiling | a missing and a non-numeric `max_user_instances` both refuse success and publish no ceiling |
| The file is always complete | all six `HELP`/`TYPE` lines survive a failed run; the script exits 0 regardless |

## Mutation-checked

| Mutation in `incus-inotify-check.sh.j2` | Result |
|---|---|
| an empty walk reports success | 1 failure |
| top-N truncation removed | 2 failures |
| a non-numeric ceiling accepted | 2 failures |
| grouped by path instead of uid | 10 failures |

## Not covered

The `/proc` walk itself, because `find` is stubbed and creating files owned by several uids needs
root. The expression was verified against a live member instead — 185 instances held by uid
`1000000`, matching `incus list` on that host — and the role's apply step runs the checker for
real and surfaces `check_success 0`, so a broken walk shows up on the next run rather than never.
