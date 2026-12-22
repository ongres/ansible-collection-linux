# Ansible Collection: ongres.linux

Ansible Galaxy collection of roles for Linux post-installation automation. Designed for Ubuntu 24.04+ but may work on other Debian-based distributions.

Each role is a self-contained unit that can be cherry-picked per device. The collection ships 1:1 playbooks for every role, so you can either `import_playbook` from your own playbooks or invoke them directly.


## Requirements

- Ansible >= 2.14
- Target OS: Ubuntu 24.04+ (some roles are distribution-agnostic)
- `community.general` >= 5.0.0 (for the `zfs` module, required by ZFS roles only)
- `community.postgresql` >= 3.0.0 (for the `postgresql_pgdg` role, and the `odoo` role's optional database initialization)
- `keybase` CLI on the control node, logged in (for the `keybase` lookup only)


## Installation


### From Ansible Galaxy

```bash
ansible-galaxy collection install ongres.linux
```

Or add to your `requirements.yml`:

```yaml
collections:
  - name: ongres.linux
```


### From Git

Install directly from the GitHub repository (useful for testing unreleased changes):

```bash
ansible-galaxy collection install git+https://github.com/ongres/ansible-collection-linux.git
```

Or pin a specific version/branch in `requirements.yml`:

```yaml
collections:
  - name: https://github.com/ongres/ansible-collection-linux.git
    type: git
    version: main
```


### From a local build

Clone the repository, build, and install:

```bash
git clone https://github.com/ongres/ansible-collection-linux.git
cd ansible-collection-linux
ansible-galaxy collection build
ansible-galaxy collection install ongres-linux-*.tar.gz --force
```


### External role dependency

If you plan to use the `nix_install` role, you must also install the external [`nix-install`](https://github.com/danielrolls/nix-install) role it wraps (Ansible collections cannot declare dependencies on git-based roles). Add it to your `requirements.yml`:

```yaml
roles:
  - name: nix-install
    src: https://github.com/danielrolls/nix-install.git
    version: v3.44.0
    scm: git
```


## Roles

Every role has a matching playbook under `playbooks/` (using `hosts: all`, `become: true`, and no variables) and detailed documentation under `docs/roles/`.

| Role | Purpose | Playbook | Docs |
|------|---------|----------|------|
| `apt_repo` | Configure third-party APT repositories from a built-in catalog or custom entries | [apt_repo.yml](playbooks/apt_repo.yml) | [docs](docs/roles/apt_repo.md) |
| `apt_packages_common` | Install/remove apt packages for all devices (included by the server and desktop roles) | [apt_packages_common.yml](playbooks/apt_packages_common.yml) | [docs](docs/roles/apt_packages_common.md) |
| `apt_packages_server` | Install/remove apt packages for servers | [apt_packages_server.yml](playbooks/apt_packages_server.yml) | [docs](docs/roles/apt_packages_server.md) |
| `apt_packages_desktop` | Install/remove apt packages for desktops | [apt_packages_desktop.yml](playbooks/apt_packages_desktop.yml) | [docs](docs/roles/apt_packages_desktop.md) |
| `deb_url` | Install .deb packages from a vendor URL, for software with no APT repository | [deb_url.yml](playbooks/deb_url.yml) | [docs](docs/roles/deb_url.md) |
| `ubuntu_uutils_fix` | Replace buggy uutils with GNU coreutils (Ubuntu 25.10+) | [ubuntu_uutils_fix.yml](playbooks/ubuntu_uutils_fix.yml) | [docs](docs/roles/ubuntu_uutils_fix.md) |
| `ubuntu_typec_displayport_fix` | Load typec_displayport module for USB-C HDMI output | [ubuntu_typec_displayport_fix.yml](playbooks/ubuntu_typec_displayport_fix.yml) | [docs](docs/roles/ubuntu_typec_displayport_fix.md) |
| `firmware_upgrade` | Update firmware via fwupdmgr (LVFS) | [firmware_upgrade.yml](playbooks/firmware_upgrade.yml) | [docs](docs/roles/firmware_upgrade.md) |
| `bare_metal` | Install hardware tooling (SMART, sensors, NVMe, memtest) on physical hosts, auto-skipping VMs | [bare_metal.yml](playbooks/bare_metal.yml) | [docs](docs/roles/bare_metal.md) |
| `o11y` | Ship host metrics (and temperatures on physical hosts) to any Prometheus remote_write provider via Grafana Alloy | [o11y.yml](playbooks/o11y.yml) | [docs](docs/roles/o11y.md) |
| `sysctl` | Apply sysctl tunables, refusing to silently override another package | [sysctl.yml](playbooks/sysctl.yml) | [docs](docs/roles/sysctl.md) |
| `desktop_settings` | GNOME settings and shortcuts, keyboard layout, default editor, snap removal, XDG cleanup and unit disabling | [desktop_settings.yml](playbooks/desktop_settings.yml) | [docs](docs/roles/desktop_settings.md) |
| `power_profile` | Switch the power profile automatically between mains and battery | [power_profile.yml](playbooks/power_profile.yml) | [docs](docs/roles/power_profile.md) |
| `mozilla_prefs` | Manage Firefox and Thunderbird preferences through a generated user.js | [mozilla_prefs.yml](playbooks/mozilla_prefs.yml) | [docs](docs/roles/mozilla_prefs.md) |
| `dropbox` | Install the Dropbox daemon the distribution package leaves out | [dropbox.yml](playbooks/dropbox.yml) | [docs](docs/roles/dropbox.md) |
| `npm_packages` | Install Node CLI tools into a user's own prefix | [npm_packages.yml](playbooks/npm_packages.yml) | [docs](docs/roles/npm_packages.md) |
| `jetbrains_toolbox` | Install JetBrains Toolbox, which then manages the IDEs | [jetbrains_toolbox.yml](playbooks/jetbrains_toolbox.yml) | [docs](docs/roles/jetbrains_toolbox.md) |
| `user_bin_links` | Symlink command names in a user's ~/.local/bin | [user_bin_links.yml](playbooks/user_bin_links.yml) | [docs](docs/roles/user_bin_links.md) |
| `chrony` | Install chrony as the sole time service with slew-first configuration | [chrony.yml](playbooks/chrony.yml) | [docs](docs/roles/chrony.md) |
| `privileged_user` | Create privileged user(s) with sudo and SSH access | [privileged_user.yml](playbooks/privileged_user.yml) | [docs](docs/roles/privileged_user.md) |
| `postgresql_pgdg` | Install PostgreSQL from PGDG repositories with pg_hba and user management | [postgresql_pgdg.yml](playbooks/postgresql_pgdg.yml) | [docs](docs/roles/postgresql_pgdg.md) |
| `odoo` | Install Odoo from the official Nightly repository with templated configuration | [odoo.yml](playbooks/odoo.yml) | [docs](docs/roles/odoo.md) |
| `tailscale` | Install Tailscale, optionally join a tailnet with an auth key, and reconcile the subnet routes the host advertises | [tailscale.yml](playbooks/tailscale.yml) | [docs](docs/roles/tailscale.md) |
| `zfs_pool` | Create a ZFS pool, and reconcile the properties that can be set on a live one | [zfs_pool.yml](playbooks/zfs_pool.yml) | [docs](docs/roles/zfs_pool.md) |
| `zfs_fs_plain` | Create plain (non-encrypted) ZFS filesystems | [zfs_fs_plain.yml](playbooks/zfs_fs_plain.yml) | [docs](docs/roles/zfs_fs_plain.md) |
| `zfs_fs_encrypted` | Create encrypted ZFS filesystems with systemd key loading | [zfs_fs_encrypted.yml](playbooks/zfs_fs_encrypted.yml) | [docs](docs/roles/zfs_fs_encrypted.md) |
| `sanoid_syncoid` | ZFS snapshot policies (sanoid) and push replication (syncoid) | [sanoid_syncoid.yml](playbooks/sanoid_syncoid.yml) | [docs](docs/roles/sanoid_syncoid.md) |
| `zfs_syncuser` | Restricted user for receiving ZFS send streams | [zfs_syncuser.yml](playbooks/zfs_syncuser.yml) | [docs](docs/roles/zfs_syncuser.md) |
| `nfs_server` | NFS exports via nfs-kernel-server | [nfs_server.yml](playbooks/nfs_server.yml) | [docs](docs/roles/nfs_server.md) |
| `netplan_bridge` | Native Linux bridges via netplan, behind a rollback guard (an Incus OVN uplink that costs no extra port) | [netplan_bridge.yml](playbooks/netplan_bridge.yml) | [docs](docs/roles/netplan_bridge.md) |
| `unifi_network` | Assert a UniFi controller's DHCP pools still leave reserved address blocks alone (read-only) | [unifi_network.yml](playbooks/unifi_network.yml) | [docs](docs/roles/unifi_network.md) |
| `zfs_relocate` | Move an existing directory onto its own ZFS dataset and free the space it used (verified copy, then delete) | [zfs_relocate.yml](playbooks/zfs_relocate.yml) | [docs](docs/roles/zfs_relocate.md) |
| `iscsi_target` | iSCSI export of ZFS zvols via LIO (targetcli) | [iscsi_target.yml](playbooks/iscsi_target.yml) | [docs](docs/roles/iscsi_target.md) |
| `restic_rest_server` | Restic REST server, append-only, one repo per device | [restic_rest_server.yml](playbooks/restic_rest_server.yml) | [docs](docs/roles/restic_rest_server.md) |
| `restic_backup` | Back up files to a restic repository on a systemd timer (the client side) | [restic_backup.yml](playbooks/restic_backup.yml) | [docs](docs/roles/restic_backup.md) |
| `zfs_iscsi_target` | Export ZFS ZVOLs over iSCSI (LIO) so a Kubernetes CSI driver can provision PersistentVolumes from the pool | [zfs_iscsi_target.yml](playbooks/zfs_iscsi_target.yml) | [docs](docs/roles/zfs_iscsi_target.md) |
| `openbao` | Install OpenBao with Raft storage, plus sealed-snapshot backup/restore through a secret store | [openbao.yml](playbooks/openbao.yml) | [docs](docs/roles/openbao.md) |
| `docker` | Install Docker Engine, CLI, containerd and the buildx/compose plugins from Docker's official APT repo; optional QEMU emulation, a multi-platform buildx builder and a scheduled image prune | [docker.yml](playbooks/docker.yml) | [docs](docs/roles/docker.md) |
| `gitlab_runner_docker` | Install a host-level GitLab Runner with the **docker** executor, for CI jobs that need a Docker daemon rather than a Kubernetes pod | [gitlab_runner_docker.yml](playbooks/gitlab_runner_docker.yml) | [docs](docs/roles/gitlab_runner_docker.md) |
| `incus` | Install and configure the Incus container/VM manager from Zabbly repos; optional cluster bootstrap, flavor profiles, and resource-aware placement scriptlet | [incus.yml](playbooks/incus.yml) | [docs](docs/roles/incus.md) |
| `linstor` | Install DRBD 9 (LINBIT DKMS) and LINSTOR on a storage node, assert that the DRBD version actually RUNNING is the one Incus's `linstor` storage driver requires — the kernel's in-tree module is 8.4 and always will be — and optionally hand the controller to a drbd-reactor promoter so it fails over | [linstor.yml](playbooks/linstor.yml) | [docs](docs/roles/linstor.md) |
| `capn_shape_guard` | Refuse to change the node `instanceType` or privilege (deployment shape) of an existing cluster-api-provider-incus cluster, and print the delete-and-re-create procedure. Checks privilege against the RUNNING instances' `expanded_config`, not only against the recorded stamp | [capn_shape_guard.yml](playbooks/capn_shape_guard.yml) | [docs](docs/roles/capn_shape_guard.md) |
| `efi_backup` | Sync EFI System Partition to a backup mount via systemd timer | [efi_backup.yml](playbooks/efi_backup.yml) | [docs](docs/roles/efi_backup.md) |
| `unifi_os_server` | Install UniFi OS Server (Podman + Ubiquiti binary installer) | [unifi_os_server.yml](playbooks/unifi_os_server.yml) | [docs](docs/roles/unifi_os_server.md) |
| `gws` | Install [Google Workspace CLI](https://github.com/googleworkspace/cli) from GitHub Releases | [gws.yml](playbooks/gws.yml) | [docs](docs/roles/gws.md) |
| `nix_install` | Install Nix package manager with sensible defaults | [nix_install.yml](playbooks/nix_install.yml) | [docs](docs/roles/nix_install.md) |
| `nix_packages` | Install packages into a user's Nix profile | [nix_packages.yml](playbooks/nix_packages.yml) | [docs](docs/roles/nix_packages.md) |
| `home_manager` | Install Nix Home Manager for a user | [home_manager.yml](playbooks/home_manager.yml) | [docs](docs/roles/home_manager.md) |
| `pipx_packages` | Install PyPI-only applications into isolated virtualenvs with pipx | [pipx_packages.yml](playbooks/pipx_packages.yml) | [docs](docs/roles/pipx_packages.md) |
| `chezmoi` | Install [chezmoi](https://www.chezmoi.io/) and optionally initialize a user's dotfiles from git | [chezmoi.yml](playbooks/chezmoi.yml) | [docs](docs/roles/chezmoi.md) |
| `pikvm_autoinstall` | Use a PiKVM to install Ubuntu unattended onto a switched target host | [pikvm_autoinstall.yml](playbooks/pikvm_autoinstall.yml) | [docs](docs/roles/pikvm_autoinstall.md) |
| `node_exporter` | Install the Prometheus node exporter (host metrics on `:9100`), configured via a systemd drop-in | [node_exporter.yml](playbooks/node_exporter.yml) | [docs](docs/roles/node_exporter.md) |
| `sshd` | Harden the OpenSSH server with one drop-in: no password login, root by key only, post-quantum key exchange first (filtered by what the host's OpenSSH supports) | [sshd.yml](playbooks/sshd.yml) | [docs](docs/roles/sshd.md) |
| `kernel_module_blocklist` | Stop kernel modules from loading (`install <m> /bin/false`) and unload them when unused — a mitigation for kernel bugs with no fixed kernel yet | [kernel_module_blocklist.yml](playbooks/kernel_module_blocklist.yml) | [docs](docs/roles/kernel_module_blocklist.md) |
| `nftables_guard` | Fence off individual ports (allowed interfaces/CIDRs only) in an nftables table of its own, next to Docker's, Incus's and Tailscale's, never flushing them | [nftables_guard.yml](playbooks/nftables_guard.yml) | [docs](docs/roles/nftables_guard.md) |


## Lookup plugins

| Plugin | Purpose | Docs |
|--------|---------|------|
| `keybase` | Fetch a secret from Keybase on demand, memoized per run (keeps secrets out of git) | [docs](docs/lookup/keybase.md) |

Requires the `keybase` CLI on the control node. Use it as `ongres.linux.keybase`, e.g.:

```yaml
privileged_user_password: "{{ lookup('ongres.linux.keybase', privileged_user_name, scope='private', ext='.bcrypt') }}"
```


## Usage

Run a role directly via its bundled playbook:

```bash
ansible-playbook -i inventory ongres.linux.<role_name> \
  -e "ansible_host=192.168.1.10"
```

Or import into your own playbook:

```yaml
- import_playbook: ongres.linux.<role_name>
```

To target a subset of hosts, use `--limit`:

```bash
ansible-playbook -i inventory ongres.linux.<role_name> \
  --limit pcs -e "ansible_host=192.168.1.10"
```


## Design Principles

1. **All variables are prefixed** with the role name to avoid collisions when composing roles.
2. **`become: true` is set at the playbook level only.** Role tasks never escalate privileges themselves, so you can compose roles freely in your own plays.
3. **Role defaults are opinionated** (Ansible precedence level 2 — easily overridable from inventory, `group_vars`, or `-e`).
4. **Playbooks set no variables.** All configuration comes from role defaults or the consumer.
5. **One playbook per role** for maximum cherry-picking flexibility.
6. **[`nix-install`](https://github.com/danielrolls/nix-install) is wrapped** in the `nix_install` role with opinionated defaults. The consumer must still install the external role via `requirements.yml`.


## License

Apache-2.0
