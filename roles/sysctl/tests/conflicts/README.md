# sysctl conflict detection — offline tests

```
./run.sh
```

No root, no kernel, no network. The **real role** runs against fixture `sysctl.d` trees in a
temporary directory: `sysctl_conf_dirs` points at them, `sysctl_conf_path` writes outside them,
and `bin/sysctl` stands in for the reload so nothing reaches the running system. 33 assertions.

## Why the suite exists

`99-ongres-linux.conf` sorts after almost every file a package ships, so it wins by accident of
filename. Two things follow, and neither prints anything on any host:

- a value this repo **lowers** because it happens to be read last — which is how every Incus host
  here ended up running inotify at a fraction of what `incus-base` asked for, surfacing weeks later
  as a Kubernetes node that would not join;
- a value this repo declares that a **later-sorting file** has already overruled, so the role
  reports `changed` for a setting with no effect.

Each case below is one of those turned into a refusal, or into a deliberate no-op.

## What is covered

| Group | Cases |
|---|---|
| The safe direction | declaring more than, or exactly, what another file asks for; a file that sets other keys |
| The lowering bug | a weaker value is refused naming the file and both values; nothing written, nothing reloaded; every conflicting key listed |
| Declarations that cannot apply | a later-sorting file in the same directory; `/etc/sysctl.conf`, which is applied after all of `sysctl.d` |
| The escape hatch | `sysctl_allow_conflict` in both directions |
| Non-numeric values | a different value is refused; the same one is not |
| Reading `sysctl.d` as the kernel does | `/etc` shadowing the same basename in `/usr/lib`; last-file-wins among earlier files; comments, `;`, blank and junk lines; `-key` and `/` spellings; the role's own file; a directory that does not exist |
| What gets written | a key in both lists rendered once with the last value; a host declaring nothing; `sysctl_manage_conflicts: false` |

## Mutation-checked

A check that cannot fail is worse than no check, so each was verified by breaking the
implementation and confirming the suite goes red:

| Mutation in `tasks/conflicts.yml` | Result |
|---|---|
| before/after classification inverted (`<` → `>`) | 10 failures |
| the `-key` prefix is not stripped | 1 failure |
| basename shadowing removed (`!seen[$1]++` → `1`) | 1 failure |
| `sysctl_allow_conflict` ignored | 3 failures |
| the role's own file not skipped in the scan | 1 failure |

## Not covered

The unreadable-daemon path — the assert that fires when the scan itself cannot run. Forcing it
would mean stubbing `awk` or `sort`, which would be a stub agreeing with the code under test
rather than with the system. It is one `assert` on `rc` and non-empty output, and it is the reason
the scan task carries `failed_when: false` instead of failing on its own.
