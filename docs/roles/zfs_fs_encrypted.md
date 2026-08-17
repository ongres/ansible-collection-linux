# zfs_fs_encrypted

Creates an encrypted parent ZFS filesystem and its children. If `zfs_fs_encrypted_password` is not provided, the role will interactively prompt for it. Boot unlock supports two modes: prompt for the passphrase at the console (default, strongest) or load it unattended from a keyfile (see [Boot unlock modes](#boot-unlock-modes)).


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `zfs_fs_encrypted_pool` | *(required)* | Name of the parent pool |
| `zfs_fs_encrypted_name` | *(required)* | Name of the encrypted filesystem under the pool |
| `zfs_fs_encrypted_children` | `[]` | List of `{name, mountpoint, properties}` child filesystems; `properties` is an optional dict of extra ZFS properties (quota, recordsize, …) |
| `zfs_fs_encrypted_mountpoint` | `"none"` | Mountpoint of the parent filesystem |
| `zfs_fs_encrypted_password` | *(prompted)* | Encryption passphrase (prompted if not set) |
| `zfs_fs_encrypted_keyfile` | `""` | Path to a root-only keyfile for unattended boot (empty = prompt at boot) |
| `zfs_fs_encrypted_ask_password_tries` | `1` | Number of passphrase attempts at boot before giving up |
| `zfs_fs_encrypted_fail_if_not_loaded` | `true` | Fail the boot service if the key is never loaded (`false` = continue boot without unlocking) |
| `zfs_fs_encrypted_ask_password_options` | `""` | Extra flags passed to `systemd-ask-password` (e.g. `--timeout=0 --icon=dialog-password`) |
| `zfs_fs_encrypted_extra_unit` | `""` | Extra lines appended to the `[Unit]` section of `zfs-load-key.service` |
| `zfs_fs_encrypted_extra_service` | `""` | Extra lines appended to the `[Service]` section |
| `zfs_fs_encrypted_extra_install` | `""` | Extra lines appended to the `[Install]` section |

## Boot unlock modes

Choose the unlock mode with `zfs_fs_encrypted_keyfile`:

- **Prompt at boot** (default, `zfs_fs_encrypted_keyfile: ""`): `zfs-load-key.service` asks for the passphrase on the console via `systemd-ask-password`. This is the strong option — the key never touches the disk — and the one to enforce where a human is present at boot (e.g. corporate laptops).
- **Unattended boot with a keyfile** (e.g. `zfs_fs_encrypted_keyfile: /etc/zfs/keys/zp0-crypt.key`): the role stores the passphrase in the given path (root-only, mode `0400`) and the boot service loads it without human interaction, falling back to the interactive prompt if the file is missing. This provides little defense in depth — physical access to the storage holding the keyfile reveals the key — but an encrypted filesystem with an on-disk key is still better than no encryption at all, and it protects against theft/RMA of the data disks when the keyfile lives on a different device. Use it for remote/headless servers that must survive a reboot unattended.

Datasets always keep `keylocation=prompt` (the boot wrapper feeds the keyfile to `zfs load-key` via stdin), so switching modes never requires `zfs change-key` or property changes.

To enable keyfile mode on an **existing** dataset, the role needs the passphrase to write the keyfile: pass it via `-e zfs_fs_encrypted_password=...` or let the role prompt for it. It is verified against the dataset (`zfs load-key -n`) before being stored. Switching back to prompt mode does not delete the keyfile — remove it manually (and consider rotating the passphrase with `zfs change-key`, since it lived on disk).


## Boot service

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
