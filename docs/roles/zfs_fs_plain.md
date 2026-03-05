# zfs_fs_plain

Creates a plain (non-encrypted) parent ZFS filesystem and its children.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `zfs_fs_plain_pool` | *(required)* | Name of the parent pool |
| `zfs_fs_plain_name` | *(required)* | Name of the plain filesystem under the pool |
| `zfs_fs_plain_children` | `[]` | List of `{name, mountpoint}` child filesystems |

Example:

```yaml
zfs_fs_plain_pool: zp0
zfs_fs_plain_name: plain
zfs_fs_plain_children:
  - name: nix
    mountpoint: /nix
```
