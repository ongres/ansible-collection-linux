# pikvm_autoinstall

Uses a [PiKVM](https://pikvm.org/) appliance to install Ubuntu unattended onto a
target host wired to one of its switch ports. For the chosen target it remasters
the base Ubuntu ISO with that host's `autoinstall.yaml` embedded as a
[NoCloud](https://cloudinit.readthedocs.io/en/latest/reference/datasources/nocloud.html)
seed, attaches the crafted ISO as a USB CD-ROM over the PiKVM mass-storage drive
(MSD), selects the target's switch port, and reboots it — all through the
[PiKVM REST API](https://docs.pikvm.org/api/).

The reboot is done by sending [Magic SysRq](https://docs.kernel.org/admin-guide/sysrq.html)
keys over the emulated keyboard — `Alt+SysRq+S` (sync), `Alt+SysRq+U` (remount
read-only), `Alt+SysRq+B` (reboot) — rather than cutting power. This gracefully
reboots the OS **currently running** on the target, so it assumes the target is
running Linux with Magic SysRq enabled (Ubuntu's default `kernel.sysrq=176` mask
already permits S, U and B).

The role runs **against the PiKVM appliance itself** (Arch Linux ARM). It installs
`xorriso`, toggles the read-only root with the `rw`/`ro` helpers, and — because the
MSD image store (`/var/lib/kvmd/msd`) is a **separate partition** the `rw` helper
does not cover — remounts it read-write with `kvmd-helper-otgmsd-remount` while the
crafted ISO is built there (the built ISO is ~4 GB, and that partition is the only
mount with room for it). The MSD partition is returned to read-only before the
image is attached.


## The appliance's /tmp is 865 MB of RAM

Base ISOs are 3-4 GB and `get_url` stages a download in the module's temp directory before moving
it to the destination. On a PiKVM that temp directory is under **`/tmp`**, because the root
filesystem is read-only — and `/tmp` is an **865 MB tmpfs**. A download therefore cannot fit, and
what it looks like from the outside is a play that hangs indefinitely with no output and nothing
new in the image store.

The role passes `tmp_dest: {{ pikvm_msd_dir }}` so the staging file lands on the same 23 GB
partition as the destination (which also makes the final move a rename rather than a copy). If an
ISO is already present in the store the download is skipped entirely, so seeding it by hand — for
instance with `curl` on the appliance, which is also markedly faster over IPv6 — is a supported
shortcut rather than a workaround.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `pikvm_target` | `""` | **Required.** Host to install; pass via `-e pikvm_target=<host>`. Must be a key of `pikvm_install_targets`. |
| `pikvm_install_targets` | `{}` | Map of installable hosts: `{ host: { port: N, iso: <label>, tailscale?: bool, boot_keys?: [..], boot_key_delay?: N } }`. `iso` is a key of `pikvm_isos`; `boot_keys` drives the firmware boot menu (see below). |
| `pikvm_isos` | `{}` | Base ISOs keyed by label: `{ <label>: { file, url, checksum? } }`. Downloaded into the MSD store if `file` is absent; `checksum` (e.g. `sha256:<SHA256SUMS-url>`) is optional. |
| `pikvm_autoinstall_dir` | `""` | Absolute directory on the control node holding `<host>/autoinstall.yaml`. |
| `pikvm_api_base` | `https://127.0.0.1` | PiKVM REST API endpoint (self-signed cert; TLS verification is disabled). |
| `pikvm_api_user` | `""` | **Required.** PiKVM API user. |
| `pikvm_api_password` | `""` | **Required.** PiKVM API password. |
| `pikvm_msd_dir` | `/var/lib/kvmd/msd` | MSD directory; base ISOs are downloaded here and the crafted ISO written here. |
| `pikvm_force_rebuild` | `false` | Force a full rebuild instead of the fast session append. |
| `pikvm_work_dir` | `/tmp/pikvm_autoinstall` | Scratch directory for building the ISO. |
| `pikvm_kernel_args` | `autoinstall ds=nocloud;s=/cdrom/nocloud/` | Kernel arguments injected into the ISO's GRUB config. |
| `pikvm_grub_timeout` | `0` | GRUB menu timeout (seconds) in the crafted ISO; 0 boots immediately. Applied on full build. |
| `pikvm_sysrq_keys` | `[KeyS, KeyU, KeyB]` | Magic SysRq keys sent (as `Alt+SysRq+<key>`) to reboot the target. |
| `pikvm_sysrq_pause` | `3` | Seconds to wait between SysRq chords. |
| `pikvm_tailscale` | `false` | Request a first-boot Tailscale join for the target (also settable per target as `tailscale: true`). |
| `pikvm_tailscale_authkey` | `""` | Explicit auth key (tier 1). Pass at runtime with `-e`; never commit it. Implies a join. |
| `pikvm_tailscale_oauth_client_id` / `_secret` | `""` | Tailscale OAuth client (tier 2) used to mint a key automatically. |
| `pikvm_tailscale_tags` | `[]` | ACL tags for OAuth-minted keys (Tailscale requires them), e.g. `["tag:server"]`. |
| `pikvm_tailscale_key_expiry` | `3600` | Expiry (seconds) of a minted key. |
| `pikvm_tailscale_keys_url` | `https://login.tailscale.com/admin/settings/keys` | Key-creation page shown/opened in the interactive prompt (tier 3). |
| `pikvm_tailscale_up_args` | `""` | Extra args for `tailscale up` (the hostname is always set to the target name). |
| `pikvm_disable_radios` | `true` | Disable Wi-Fi and Bluetooth on the target via a boot-time rfkill unit (headless servers). |
| `pikvm_boot_key_delay` | `0.5` | Seconds between boot-menu key taps (per target: `boot_key_delay`). |
| `pikvm_boot_settle` | `2` | Seconds to wait after the video returns before sending keys. |
| `pikvm_boot_reset_retries` / `_online_retries` | `30` / `120` | Poll counts (~seconds) waiting for the video to drop after reboot / return at POST. |


## Usage

```bash
# Install one host (ports must be set in pikvm_install_targets first):
ansible-playbook -i inventory -i tailscale-inventory.py \
  ongres.linux.pikvm_autoinstall -e pikvm_target=yang

# After the install finishes, detach and delete the crafted ISO:
ansible-playbook -i inventory -i tailscale-inventory.py \
  ongres.linux.pikvm_autoinstall -e pikvm_target=yang --tags cleanup
```

The default run performs the install (build + attach + reset); the crafted ISO is
left in place so the target can boot it. Re-run with `--tags cleanup` once the
install has completed to remove it.

### Tailscale bootstrap

When a join is requested (`pikvm_tailscale: true` on the target, `-e pikvm_tailscale=true`,
or simply passing an auth key), the crafted autoinstall gets `late-commands` that drop
a **first-boot systemd one-shot** which installs Tailscale and runs
`tailscale up --auth-key=… --hostname=<target>`, then disables itself. The target comes
up already on the tailnet, so it can immediately be reached over Tailscale to run its
own playbook (whose `ongres.linux.tailscale` step is then unnecessary).

`late-commands` are used rather than cloud-init `user-data`/`runcmd` because the desktop
installer disables cloud-init on the installed system; `late-commands` run during the
install regardless. The one-shot unit is needed because `tailscaled` is not running in
the installer chroot. The same mechanism, controlled by `pikvm_disable_radios` (on by
default), drops a boot unit that blocks Wi-Fi and Bluetooth via `rfkill`.

The auth key is resolved in three tiers, so it never has to be created by hand when
automation is set up:

1. **Explicit** — `-e pikvm_tailscale_authkey=tskey-auth-…`.
2. **Minted automatically** — if a Tailscale OAuth client is configured
   (`pikvm_tailscale_oauth_client_id`/`_secret` + `pikvm_tailscale_tags`), the role
   calls the Tailscale API to mint a one-off, pre-approved, tagged key. The OAuth
   API calls run on the control node, so the client secret never reaches the appliance.
3. **Interactive prompt** — otherwise the role opens/prints
   `pikvm_tailscale_keys_url` and waits for you to paste a key.

The key is embedded in the crafted ISO, so treat that ISO as sensitive and remove it
with `--tags cleanup` once the install finishes.

### Booting the target from the USB

Attaching the ISO doesn't change the target's boot order, so unless its firmware
already boots removable media first, set **`boot_keys`** on the target to navigate
its firmware boot menu. After the reboot the role waits for the video signal to
drop and return (POST), then sends each key (PiKVM `send_shortcut`, web
KeyboardEvent.code names) spaced by `boot_key_delay` seconds. Example for a menu
where the USB entry is reached with three downs, enter, one down, enter:

```yaml
pikvm_install_targets:
  eros:
    port: 1
    iso: arm64-desktop
    boot_keys: [ArrowDown, ArrowDown, ArrowDown, Enter, ArrowDown, Enter]
    boot_key_delay: 0.5
```

Omit `boot_keys` to skip this and rely on the firmware boot order.

### Fast re-seed

The crafted ISO (one per base ISO, named `<base-stem>-autoinstall.iso`) is built in full from the base ISO only
**once**. On later runs — including for a *different* target — the role appends a
small session that swaps just the autoinstall seed, writing a few hundred KiB
instead of rewriting the whole ~4 GB image (seconds instead of minutes). This
produces a multi-session ISO; if a fast-updated image ever fails to boot, or you
change the base ISO or `pikvm_kernel_args`, force a clean rebuild:

```bash
ansible-playbook … ongres.linux.pikvm_autoinstall -e pikvm_target=yang -e pikvm_force_rebuild=true
```


## Prerequisites & caveats

- The target host's firmware must boot from USB (or you select it from a one-time
  boot menu). Attaching the MSD and rebooting does not by itself change the
  target's boot order.
- The SysRq reboot requires the target to be **running Linux with Magic SysRq
  enabled**. If the target is powered off or not running Linux, reboot it another
  way (e.g. the PiKVM ATX/power controls) once the ISO is attached.
- The base ISO is downloaded into the MSD store on first use if missing (from the
  `url` in `pikvm_isos`); the appliance needs outbound internet and free space.
- The autoinstall config's `source: id` must match the base ISO (server vs desktop).
