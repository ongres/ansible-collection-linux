# zfs_pool — pool properties

Offline. No ZFS, no root, no network: `bin/zpool` is a stub on `PATH` and the real task files
(`tasks/properties.yml`, `tasks/create.yml`) run against it, so what is tested is what ships.

```sh
./run.sh
```

## What is actually being guarded

`zfs_pool_properties` is read by `zpool create` and nothing else, and the create task is skipped on
every pool that already exists. So declaring a property there on a live host changes nothing — no
error, no `changed`, no drift in the output. The role reports `ok` and the pool keeps its old
value. That is the bug this suite exists for, and it is invisible in host state; the only place it
can be seen is in the arguments the role passes, which is why the stub logs every invocation to
`$CALLS` and every assertion reads that log.

`zfs_pool_properties_live` is the dict that is reconciled on a live pool. It is also merged into
`zpool create -o`, so a reinstalled host is created with the property instead of acquiring it on
the next task.

## Mutations that must turn this suite red

Verified by applying each one and re-running:

| Mutation | Cases that fail |
|---|---|
| Drop `when: item.stdout \| trim != item.item.value \| string` from the set task | 2 — a matching property is set anyway, and `zpool set` succeeds silently, so the role would report `changed` forever |
| Revert `create.yml` to iterate `zfs_pool_properties` alone | 1 — a freshly created pool no longer carries the live properties |

## A note on the stub

It models **different current values per property** — `failmode` drifted (`wait`, which is ZFS's
own default and what the rack reads today), `autotrim` already correct. Flattening it to one answer
is not a simplification, it is the removal of the test: a stub that reports a mismatch for every
property makes "a matching property is left alone" unprovable, and one that reports a match for
every property makes "a drifted property is corrected" unprovable.

This is not hypothetical. The stub's first version read the property from `$4` instead of `$5`
(`zpool get -H -o value <prop> <pool>` — `$4` is the literal `value`), so it answered `-` for
everything and reported a mismatch every time. Case 1 passed, and it passed for the wrong reason.
The mixed-dict case is what caught it.
