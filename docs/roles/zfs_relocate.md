# `ongres.linux.zfs_relocate`

Moves an existing directory onto its own ZFS dataset **and frees the space it was using**.

## Why it is not just `zfs create -o mountpoint=…`

Mounting a dataset over a populated directory *hides* the old contents. The files stay on the
original filesystem, still consuming every byte, and now invisible to `du` — so the problem you set
out to solve looks solved and is not. Reclaiming the space means moving the data out, mounting the
dataset, copying it back, and deleting the original. Each of those steps can fail, and the
directory is usually something a service holds open, which is what this role exists to sequence.

The case it was built for: the rack's installer footprint gives `/var` its own 125 GiB partition,
and container image stores outgrow it. On `eros` `/var/lib/containerd` reached 81 GiB and filled
the partition completely — `apt-get update` failed with `No space left on device` — while the ZFS
pool sat with 629 GiB free.

## Order of operations

Each step is chosen so the failure mode is recoverable:

1. **Skip** if the dataset already exists and is mounted at the path. A re-run never stops a
   service or touches data.
2. **Check the pool has room** for the source plus 10%. A half-copied image store is worse than
   not starting.
3. **Stop the services**, outermost first.
4. **Rename** `<path>` → `<path>.zfs-migrating`. A rename within one filesystem: atomic, and it
   needs no free space — which matters, because the filesystem being reclaimed is typically full.
5. **Create the dataset** with `mountpoint=<path>`.
6. **`rsync -aHAX --numeric-ids`**. `-H` is not optional: container image stores are heavily
   hardlinked, and without it the copy can be several times the size of the original. `-AX` carries
   the ACLs and xattrs that overlayfs whiteouts and LSM labels live in.
7. **Compare file counts**, and only then **delete** the renamed original. This is the step that
   actually frees the space, and the only destructive one.
8. **Start the services** again, in reverse order.

On failure the role stops and **leaves the services down on purpose** — restarting docker onto a
freshly created, empty dataset would let it initialise a new store while the real one sits
unreferenced under `.zfs-migrating`, turning a clean failure into a confusing one. The rescue
message prints the exact recovery commands. Re-running after fixing the cause is safe: it copies
from the staging directory again and still only deletes it once the counts match.

## Variables

| Variable | Default | Meaning |
|---|---|---|
| `zfs_relocate_pool` | `zp0` | Pool to create datasets in |
| `zfs_relocate_parent` | `plain` | Parent dataset; children are `<pool>/<parent>/<name>` |
| `zfs_relocate_items` | `[]` | What to relocate (below) |
| `zfs_relocate_default_properties` | `atime=off`, `xattr=sa`, `acltype=posixacl` | Merged under each item's `properties` |
| `zfs_relocate_staging_suffix` | `.zfs-migrating` | Suffix for the renamed original |

Each item: `name` (dataset name), `path` (absolute directory), optional `services` and `properties`.

**Write `services` outermost first** — a CI runner before the container engine it drives. They are
stopped in that order and started in reverse, so the engine is up before the thing that needs it.
Units that are absent or inactive are skipped rather than failing, so the same list works on a host
where only some of them are installed.

## Example — container storage off a small `/var`

```yaml
zfs_relocate_items:
  - name: docker
    path: /var/lib/docker
    services: [gitlab-runner, docker, containerd]
  - name: containerd
    path: /var/lib/containerd
    services: [gitlab-runner, docker, containerd]
  - name: containers
    path: /var/lib/containers
    services: [podman]
```

Declaring a path that does not exist yet is useful and cheap: the dataset is created and mounted
empty, so whatever later populates it lands on the pool instead of repeating the problem.

## Notes

- **Overlayfs on ZFS** needs ZFS ≥ 2.2; the rack runs 2.4.1. The defaults set the `xattr=sa` and
  `acltype=posixacl` it expects. No change to docker's storage driver is involved — `overlay2`
  continues to be used, on a dataset instead of on the root filesystem.
- **Containers do not restart themselves** unless their restart policy says so. A container with
  `restart_policy=no` will be left stopped after the engine comes back; check `docker ps` before
  and start it again afterwards.
