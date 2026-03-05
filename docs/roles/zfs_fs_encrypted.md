# zfs_fs_encrypted

Creates an encrypted parent ZFS filesystem and its children. If `zfs_fs_encrypted_password` is not provided, the role will interactively prompt for it.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `zfs_fs_encrypted_pool` | *(required)* | Name of the parent pool |
| `zfs_fs_encrypted_name` | *(required)* | Name of the encrypted filesystem under the pool |
| `zfs_fs_encrypted_children` | `[]` | List of `{name, mountpoint}` child filesystems |
| `zfs_fs_encrypted_password` | *(prompted)* | Encryption passphrase (prompted if not set) |
| `zfs_fs_encrypted_ask_password_tries` | `1` | Number of passphrase attempts at boot before giving up |
| `zfs_fs_encrypted_fail_if_not_loaded` | `true` | Fail the boot service if the key is never loaded (`false` = continue boot without unlocking) |
| `zfs_fs_encrypted_ask_password_options` | `""` | Extra flags passed to `systemd-ask-password` (e.g. `--timeout=0 --icon=dialog-password`) |
| `zfs_fs_encrypted_extra_unit` | `""` | Extra lines appended to the `[Unit]` section of `zfs-load-key.service` |
| `zfs_fs_encrypted_extra_service` | `""` | Extra lines appended to the `[Service]` section |
| `zfs_fs_encrypted_extra_install` | `""` | Extra lines appended to the `[Install]` section |

The role installs a systemd service (`zfs-load-key.service`) that prompts for the encryption key at boot via `systemd-ask-password`. The wrapper script supports a retry loop and configurable failure behavior. The three `_extra_*` variables let you inject arbitrary systemd directives — for example, to tie key loading to a specific mount:

```yaml
zfs_fs_encrypted_ask_password_tries: 100
zfs_fs_encrypted_ask_password_options: "--timeout=0 --icon=dialog-password"
zfs_fs_encrypted_extra_unit: |-
  Before=sysroot.mount
  OnSuccess=sysroot.mount
zfs_fs_encrypted_extra_service: |-
  Restart=on-failure
  RestartSec=2s
zfs_fs_encrypted_extra_install: |-
  RequiredBy=sysroot.mount
```
