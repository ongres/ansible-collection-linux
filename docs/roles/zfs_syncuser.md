# zfs_syncuser

Restricted account for receiving ZFS send streams (the receive side of `sanoid_syncoid`): SSH keys, no sudo, and delegated ZFS permissions on one dataset tree.


## How it works

Creates the user, deploys `authorized_keys` (one entry per source device), and delegates ZFS permissions with `zfs allow -u` on the target dataset (applies to descendants). Delegation is stored in the pool itself, so it persists across reboots — no boot-time service needed.

Linux caveat: delegated `receive` cannot mount (mounting needs root), so received datasets stay unmounted. That is fine for backup trees — raw/encrypted streams cannot be mounted server-side anyway; senders should pass `recv_options: u`.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `zfs_syncuser_name` | `"syncuser"` | Account name |
| `zfs_syncuser_ssh_keys` | `[]` | SSH public keys allowed to log in (one per source) |
| `zfs_syncuser_dataset` | *(required)* | Dataset the user may receive into, e.g. `zp0/backups` |
| `zfs_syncuser_permissions` | `"create,mount,receive,rollback,hold,release"` | Delegated ZFS permissions |

Example:

```yaml
zfs_syncuser_dataset: zp0/backups
zfs_syncuser_ssh_keys:
  - "ssh-ed25519 AAAA... syncoid@laptop"
  - "ssh-ed25519 AAAA... syncoid@storage-ciudal"
```
