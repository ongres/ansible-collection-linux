# zfs_pool

Creates a ZFS pool with sensible defaults.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `zfs_pool_name` | *(required)* | Name of the ZFS pool |
| `zfs_pool_vdev_string` | *(required)* | Raw vdev spec string passed directly to `zpool create` |
| `zfs_pool_properties` | `{ashift: 12, autotrim: "on"}` | Pool-level properties (`-o` flags) |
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
