| `zfs_fs_encrypted_gated_units` | `[]` | Units held back until the encrypted datasets are mounted (e.g. `[graphical.target]`) |
| `zfs_fs_encrypted_gate_display_manager` | `true` | Also gate the display manager whenever `graphical.target` is gated |
| `zfs_fs_encrypted_unlock_helper` | `/usr/local/sbin/zfs-unlock` | Path at which to install the unlock helper (empty = do not install) |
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


## Graceful boot and remote unlock

Prompt mode has an obvious failure case on a machine that is not always attended: nobody types the passphrase, so `/home` never mounts. Left alone, the display manager still starts and creates home directories on the *underlying* root filesystem — which the real dataset can then no longer mount over cleanly. Set `zfs_fs_encrypted_gated_units` to prevent this:

```yaml
zfs_fs_encrypted_keyfile: ""             # prompt, never store the key
zfs_fs_encrypted_ask_password_tries: 3
zfs_fs_encrypted_ask_password_options: "--timeout=60"
zfs_fs_encrypted_fail_if_not_loaded: false
zfs_fs_encrypted_gated_units:
  - graphical.target
```

Boot then takes one of two paths:

1. **Passphrase typed** — the datasets mount, `zfs-crypt-mounted.service` succeeds, the gated units start, and boot is indistinguishable from an unencrypted machine.
2. **Passphrase not typed** — after the configured attempts the key loading service gives up but does not fail the boot (`zfs_fs_encrypted_fail_if_not_loaded: false`). `zfs-crypt-mounted.service` fails, so the gated units stay down, but the system still reaches `multi-user.target`: networking and SSH come up normally. Log in remotely and run `sudo zfs-unlock`, which prompts for the passphrase, mounts the datasets, and starts the gated units. The machine proceeds as usual, without a reboot.

For path 2 to be usable, the automation account's home directory must live **outside** the encrypted `/home` (e.g. `/opt/home/ansible`, set at install time), the machine must reach a network it can join unattended, and `openssh-server` must be installed.

Gating is implemented as a drop-in per unit (`/etc/systemd/system/<unit>.d/10-zfs-<pool>-<name>.conf`) that adds `Requires=`/`After=zfs-crypt-mounted.service`. The gate verifies both that the key is loaded and that every child with a real mountpoint is actually mounted.


## Gating `graphical.target` does not hold the display manager back

Naming the target alone leaves the exact hole the gate exists to close: the greeter comes up with `/home` unmounted.

A display manager is enabled through an `[Install]` `Alias=display-manager.service` and is `WantedBy` nothing, so it is not pulled in by `graphical.target` and does not stop when that target is held. Nor can the alias be gated instead — systemd applies drop-ins by a unit's real name, so a drop-in on `display-manager.service.d/` is never read.

The role therefore resolves the alias itself (`systemctl show --property=Id display-manager.service`) and adds the resulting unit — `gdm.service`, `sddm.service`, `lightdm.service`, whatever is installed — to the gated list. Listing `graphical.target` is enough; there is no need to name the display manager, and naming it anyway is harmless.

Set `zfs_fs_encrypted_gate_display_manager: false` only to manage that unit by hand. On a host where no display manager is installed the resolution finds nothing and the list is left exactly as configured, so servers are unaffected.


## Known limitation: one invocation per host

The role writes fixed-name artifacts (`zfs-load-key.service`, `zfs-crypt-mounted.service`, `/usr/local/bin/zfs-load-key-wrapper.sh`). Invoking it twice on the same host to manage two independent encryption roots would have the second invocation overwrite the first. Model multiple encrypted filesystems as **children of a single encryption root** instead, which is also what you want operationally: one passphrase, one key-loading service.

Children may be replicated independently despite not being encryption roots: a raw send (`zfs send -w`) of a child promotes it to its own encryption root on the receiver, where its key loads with the source's passphrase.
