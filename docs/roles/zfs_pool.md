# zfs_pool

Creates a ZFS pool with sensible defaults, and keeps the properties that *can* be changed on a
live pool matching what is declared.

**The distinction matters more than it looks.** `zfs_pool_properties` is consumed by `zpool create`
and by nothing else, so on a host whose pool already exists — which is every host, after the first
run — adding a key to it changes nothing at all: the create task is skipped and the run reports
`ok`. A property that must take effect on a pool already in service belongs in
`zfs_pool_properties_live`.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `zfs_pool_name` | *(required)* | Name of the ZFS pool |
| `zfs_pool_vdev_string` | *(required)* | Raw vdev spec string passed directly to `zpool create` |
| `zfs_pool_properties` | `{ashift: 12, autotrim: "on"}` | Pool-level properties, **create-time only** — `-o` flags on `zpool create`, never applied to a pool that already exists. `ashift` is here because it cannot be anywhere else: it is a per-vdev create-time property and `zpool get ashift <pool>` answers `0`, so reconciling it would mean correcting a permanent mismatch on every run. |
| `zfs_pool_properties_live` | `{}` | Pool-level properties **reconciled on every run** — read with `zpool get`, set with `zpool set` only when the value differs — and also merged into `zpool create -o` so a fresh pool starts out with them. Empty by default: whatever is named here is applied to every pool this role manages. |
| `zfs_pool_fs_properties` | `{mountpoint: none, acltype: posixacl, xattr: sa, compression: lz4, normalization: formD, relatime: "on"}` | Default filesystem properties (`-O` flags) |
| `zfs_pool_arc_max_bytes` | `0` (ZFS default, ~half of RAM) | Cap the ARC via the `zfs_arc_max` module parameter — written to `/etc/modprobe.d/zfs-arc.conf` **and** applied live through `/sys`, so no reboot is needed. `0` leaves ZFS alone. |

Examples:

```yaml
# Single device
zfs_pool_vdev_string: "/dev/nvme0n1p5"

# Mirror
zfs_pool_vdev_string: "mirror /dev/sda /dev/sdb"

# RAIDZ2 with cache and log
zfs_pool_vdev_string: >-
  raidz2 /dev/sda /dev/sdb /dev/sdc /dev/sdd
  cache /dev/sde
  log mirror /dev/sdf /dev/sdg
```


## Capping the ARC on a virtualisation host

ZFS sizes its ARC at roughly half of RAM by default and every byte it holds counts as **used**
memory, even though the ARC yields under pressure. Anything that admits work based on free memory
therefore sees a shrinking host. On an Incus host this is not theoretical: the placement scriptlet
(`ongres.linux.incus`) refuses an instance whose memory need does not fit, and an 11 GiB ARC was
enough to make a 32 GiB VM unplaceable on a 64 GiB machine.

Set `zfs_pool_arc_max_bytes` on any host whose job is to run instances comparable in size to its
RAM. 8 GiB is a reasonable start for a pool that backs instance storage:

```yaml
zfs_pool_arc_max_bytes: 8589934592   # 8 GiB
```

Verify with `awk '/^c_max/ {print $3/1073741824" GiB"}' /proc/spl/kstat/zfs/arcstats`. A cap below
the current ARC size takes effect as ZFS evicts down to it, which is prompt but not instant.
