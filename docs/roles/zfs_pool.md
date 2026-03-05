# zfs_pool

Creates a ZFS pool with sensible defaults.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `zfs_pool_name` | *(required)* | Name of the ZFS pool |
| `zfs_pool_vdev_string` | *(required)* | Raw vdev spec string passed directly to `zpool create` |
| `zfs_pool_properties` | `{ashift: 12, autotrim: "on"}` | Pool-level properties (`-o` flags) |
| `zfs_pool_fs_properties` | `{mountpoint: none, acltype: posixacl, xattr: sa, compression: lz4, normalization: formD, relatime: "on"}` | Default filesystem properties (`-O` flags) |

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
