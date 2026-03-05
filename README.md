# Ansible Collection: ongres.linux

Ansible Galaxy collection of roles for Linux post-installation automation. Designed for Ubuntu 24.04+ but may work on other Debian-based distributions.

Each role is a self-contained unit that can be cherry-picked per device. The collection ships 1:1 playbooks for every role, so you can either `import_playbook` from your own playbooks or invoke them directly.


## Requirements

- Ansible >= 2.14
- Target OS: Ubuntu 24.04+ (some roles are distribution-agnostic)
- `community.general` >= 5.0.0 (for the `zfs` module, required by ZFS roles only)
- `community.postgresql` >= 3.0.0 (for the `postgresql_pgdg` role only)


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

| Role | Purpose |
|------|---------|
| `apt_repo` | Configure third-party APT repositories from a built-in catalog or custom entries |
| `apt_packages_server` | Install/remove apt packages for servers |
| `apt_packages_desktop` | Install/remove apt packages for desktops |
| `ubuntu_uutils_fix` | Replace buggy uutils with GNU coreutils (Ubuntu 25.10+) |
| `ubuntu_typec_displayport_fix` | Load typec_displayport module for USB-C HDMI output |
| `firmware_upgrade` | Update firmware via fwupdmgr (LVFS) |
| `sysctl` | Apply sysctl tunables with opinionated defaults |
| `privileged_user` | Create privileged user(s) with sudo and SSH access |
| `postgresql_pgdg` | Install PostgreSQL from PGDG repositories with pg_hba and user management |
| `odoo` | Install Odoo from the official Nightly repository with templated configuration |
| `tailscale` | Install Tailscale and optionally join a tailnet with an auth key |
| `zfs_pool` | Create a ZFS pool |
| `zfs_fs_plain` | Create plain (non-encrypted) ZFS filesystems |
| `zfs_fs_encrypted` | Create encrypted ZFS filesystems with systemd key loading |
| `gws` | Install [Google Workspace CLI](https://github.com/googleworkspace/cli) from GitHub Releases |
| `nix_install` | Install Nix package manager with sensible defaults |
| `home_manager` | Install Nix Home Manager for a user |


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


## Playbooks

Every role has a matching playbook under `playbooks/`. Each playbook:

- Uses `hosts: all` — scope to specific hosts with `--limit` if needed
- Sets `become: true` at the play level (individual role tasks do not escalate)
- Sets no variables — all defaults come from the role's `defaults/main.yml`

| Playbook | Role |
|----------|------|
| `apt_repo.yml` | `apt_repo` |
| `apt_packages_server.yml` | `apt_packages_server` |
| `apt_packages_desktop.yml` | `apt_packages_desktop` |
| `ubuntu_uutils_fix.yml` | `ubuntu_uutils_fix` |
| `ubuntu_typec_displayport_fix.yml` | `ubuntu_typec_displayport_fix` |
| `firmware_upgrade.yml` | `firmware_upgrade` |
| `sysctl.yml` | `sysctl` |
| `zfs_pool.yml` | `zfs_pool` |
| `zfs_fs_plain.yml` | `zfs_fs_plain` |
| `zfs_fs_encrypted.yml` | `zfs_fs_encrypted` |
| `privileged_user.yml` | `privileged_user` |
| `postgresql_pgdg.yml` | `postgresql_pgdg` |
| `odoo.yml` | `odoo` |
| `tailscale.yml` | `tailscale` |
| `gws.yml` | `gws` |
| `nix_install.yml` | `nix_install` |
| `home_manager.yml` | `home_manager` |


## Role Variables


### apt_repo

Configures third-party APT repositories. Ships a built-in catalog of well-known repositories so consumers only need to list names. Also used internally by the `postgresql_pgdg`, `odoo`, and `tailscale` roles.

| Variable | Default | Description |
|----------|---------|-------------|
| `apt_repos_enable` | `[]` | List of catalog entries to enable (e.g. `["gh-cli", "tailscale"]`) |
| `apt_repos_custom` | `[]` | Custom repo entries not in the catalog (see below) |

Available catalog entries: `gh-cli`, `tailscale`, `postgresql-pgdg`, `odoo`.

Each `apt_repos_custom` entry is a dict with `name`, `gpg_key_url`, `gpg_keyring_path`, `dearmor` (bool), and `repo`:

```yaml
apt_repos_custom:
  - name: my-repo
    gpg_key_url: "https://example.com/key.gpg"
    gpg_keyring_path: "/usr/share/keyrings/my-repo.gpg"
    dearmor: false
    repo: "deb [signed-by=/usr/share/keyrings/my-repo.gpg] https://example.com/apt stable main"
```

To install software from a catalog repo (e.g. `gh`), combine `apt_repo` with `apt_packages_server`:

```yaml
roles:
  - role: apt_repo
    vars:
      apt_repos_enable:
        - gh-cli
  - role: apt_packages_server
    vars:
      apt_packages_server_install_extra:
        - gh
```


### apt_packages_server

Manages apt packages for server devices.

| Variable | Default | Description |
|----------|---------|-------------|
| `apt_packages_server_upgrade` | `true` | Run dist-upgrade before installing packages |
| `apt_packages_server_install_default` | `[]` | Packages to install (opinionated defaults) |
| `apt_packages_server_install_extra` | `[]` | Additional packages to install (user-defined) |
| `apt_packages_server_remove_default` | `[]` | Packages to remove (opinionated defaults) |
| `apt_packages_server_remove_extra` | `[]` | Additional packages to remove (user-defined) |

To extend the default package lists without replacing them, use the `_extra` variables:

```yaml
# group_vars/all.yml
apt_packages_server_install_extra:
  - htop
  - tmux
```


### apt_packages_desktop

Manages apt packages for desktop devices.

| Variable | Default | Description |
|----------|---------|-------------|
| `apt_packages_desktop_upgrade` | `true` | Run dist-upgrade before installing packages |
| `apt_packages_desktop_install_default` | `[dconf-editor]` | Packages to install (opinionated defaults) |
| `apt_packages_desktop_install_extra` | `[]` | Additional packages to install (user-defined) |
| `apt_packages_desktop_remove_default` | `[gnome-initial-setup]` | Packages to remove (opinionated defaults) |
| `apt_packages_desktop_remove_extra` | `[]` | Additional packages to remove (user-defined) |


### ubuntu_uutils_fix

No configurable variables. Automatically detects Ubuntu 25.10+ and replaces buggy uutils with GNU coreutils.


### ubuntu_typec_displayport_fix

No configurable variables. Ensures the `typec_displayport` kernel module is loaded at boot, fixing USB-C to HDMI/DisplayPort output on systems where the module is not auto-loaded (observed on Ubuntu 25.10+ on one device). Skips gracefully if the
module is not available in the running kernel.


### firmware_upgrade

No configurable variables. Automatically detects if `fwupdmgr` is available and applies firmware updates.

> **Note:** Laptops require a charger attached for firmware updates.


### sysctl

Applies kernel tunables via `/etc/sysctl.d/` and reloads them immediately.

| Variable | Default | Description |
|----------|---------|-------------|
| `sysctl_default` | *(see below)* | Sysctl tunables to apply (opinionated defaults) |
| `sysctl_extra` | `[]` | Additional tunables to apply (user-defined) |

Each entry is a dict with `name` and `value` keys. The default includes:

```yaml
sysctl_default:
  - name: fs.inotify.max_user_instances
    value: "512"
```

This raises the inotify instance limit from the Linux default of 128, preventing "too many open files" errors with multi-node kind clusters, Docker workloads, IDEs, and file watchers.

To add extra tunables without replacing the defaults, use `sysctl_extra`:

```yaml
sysctl_extra:
  - name: fs.inotify.max_user_watches
    value: "524288"
```


### privileged_user

Creates one or more privileged users with sudo access and SSH keys. Supports two modes: a `privileged_users` list for multi-user servers, or scalar `privileged_user_*` variables for single-user devices. When `privileged_users` is empty (default), the role falls back to the scalar variables.


#### Multi-user mode (`privileged_users` list)

| Variable | Default | Description |
|----------|---------|-------------|
| `privileged_users` | `[]` | List of user entries (when populated, scalar vars are ignored) |

Each entry in the list supports:

| Field | Required | Default | Description |
|-------|----------|---------|-------------|
| `name` | yes | — | Username |
| `password` | yes | — | Hashed password (generate with `mkpasswd -m bcrypt -R 12`) |
| `ssh_keys` | no | `[]` | SSH public key(s) for remote access |
| `shell` | no | `/bin/bash` | User shell |
| `group` | no | `{{ name }}` | Primary group |
| `groups` | no | `[sudo]` | Additional groups |
| `passwordless_sudo` | no | `false` | Allow passwordless sudo |
| `home` | no | `/home/{{ name }}` | Home directory |
| `create_home` | no | `true` | Create home directory if missing |
| `uid` | no | *(system default)* | UID |

Example:

```yaml
privileged_users:
  - name: alice
    password: "$2b$12$..."
    ssh_keys:
      - "ssh-ed25519 AAAA... alice@example.com"
  - name: bob
    password: "$2b$12$..."
    ssh_keys:
      - "ssh-ed25519 AAAA... bob@example.com"
    passwordless_sudo: true
```


#### Single-user mode (scalar variables)

When `privileged_users` is empty (default), the role creates a single user from the following scalar variables:

| Variable | Default | Description |
|----------|---------|-------------|
| `privileged_user_name` | `admin` | Username |
| `privileged_user_password` | `""` | Hashed password (**required** — generate with `mkpasswd -m bcrypt -R 12`) |
| `privileged_user_ssh_keys` | `[]` | SSH public key(s) for remote access |
| `privileged_user_shell` | `/bin/bash` | User shell |
| `privileged_user_group` | `{{ privileged_user_name }}` | Primary group |
| `privileged_user_groups` | `[sudo]` | Additional groups |
| `privileged_user_passwordless_sudo` | `false` | Allow passwordless sudo |
| `privileged_user_home` | `/home/{{ privileged_user_name }}` | Home directory |
| `privileged_user_create_home` | `true` | Create home directory if missing |
| `privileged_user_uid` | `""` | UID (empty = system default) |

> **Important:** Each user's `password` must be set. The role asserts this and fails with a clear message if it is empty. Provide it via inventory `group_vars`, ansible-vault, or `-e`.


### postgresql_pgdg

Installs PostgreSQL from the [PGDG APT repository](https://www.postgresql.org/download/linux/ubuntu/), configures `listen_addresses` and `pg_hba.conf`, and creates database users. Repository setup is handled internally via the `apt_repo` role.

| Variable | Default | Description |
|----------|---------|-------------|
| `postgresql_pgdg_version` | `"18"` | PostgreSQL major version to install |
| `postgresql_pgdg_listen_addresses` | `"*"` | `listen_addresses` in postgresql.conf |
| `postgresql_pgdg_hba_entries_default` | `[]` | pg_hba.conf entries (opinionated defaults) |
| `postgresql_pgdg_hba_entries_extra` | `[]` | Additional pg_hba.conf entries (user-defined) |
| `postgresql_pgdg_users` | `[]` | PostgreSQL users to create |

Each `postgresql_pgdg_hba_entries_*` entry is a dict with `type`, `database`, `user`, `address`, and `method` keys:

```yaml
postgresql_pgdg_hba_entries_extra:
  - type: host
    database: all
    user: myapp
    address: "10.0.0.0/8"
    method: scram-sha-256
```

Each `postgresql_pgdg_users` entry has `name`, `password`, and an optional `role_attr_flags`:

```yaml
postgresql_pgdg_users:
  - name: myapp
    password: "changeme"
    role_attr_flags: CREATEDB
```


### odoo

Installs [Odoo](https://www.odoo.com/) from the official [Nightly APT repository](https://nightly.odoo.com/), deploys a templated `odoo.conf`, and manages the systemd service. Repository setup is handled internally via the `apt_repo` role.

| Variable | Default | Description |
|----------|---------|-------------|
| `odoo_version` | `"18.0"` | Odoo version to install |
| `odoo_admin_passwd` | `""` | Admin password for the database management web UI |
| `odoo_db_host` | `"localhost"` | Database host |
| `odoo_db_port` | `5432` | Database port |
| `odoo_db_user` | `"odoo"` | Database user |
| `odoo_db_password` | `""` | Database password |
| `odoo_log_path` | `"/var/log/odoo/odoo-server.log"` | Log file path |
| `odoo_default_productivity_apps` | `true` | Enable integrated productivity apps |
| `odoo_config_extra` | `{}` | Additional `odoo.conf` options as key-value pairs |
| `odoo_config_path` | `"/etc/odoo/odoo.conf"` | Path to the Odoo configuration file |

Use `odoo_config_extra` to append arbitrary settings to `odoo.conf` without modifying the template:

```yaml
odoo_config_extra:
  list_db: "False"
  db_maxconn: "64"
  workers: "4"
```

> **Prerequisite:** Odoo requires a PostgreSQL database. Use the `postgresql_pgdg` role from this collection to set it up, or point `odoo_db_host` to an existing instance.


### tailscale

Installs [Tailscale](https://tailscale.com/) from the official apt repository and optionally joins a tailnet using an auth key for unattended setup. Repository setup is handled internally via the `apt_repo` role.

| Variable | Default | Description |
|----------|---------|-------------|
| `tailscale_authkey` | `""` | Auth key for unattended join (pass via `-e` at runtime) |
| `tailscale_up_args` | `""` | Extra arguments passed to `tailscale up` (e.g. `"--advertise-routes=10.0.0.0/24"`) |

If `tailscale_authkey` is empty, the role installs and starts the daemon but does not join a tailnet — you can run `tailscale up` manually afterwards. If provided, the role joins the tailnet idempotently (skips if already connected).

Auth keys expire after a maximum of 90 days, so they are best passed at runtime via `-e` rather than committed to a repository:

```bash
ansible-playbook playbook.yml -e tailscale_authkey=tskey-auth-XXXXX...
```

To generate an auth key, go to the [Tailscale admin console](https://login.tailscale.com/admin/settings/keys), click **Generate auth key**, and select **one-off** + **pre-approved**. Once the device connects, you can [disable node key expiry](https://tailscale.com/kb/1028/key-expiry) from the [Machines](https://login.tailscale.com/admin/machines) page so it stays connected indefinitely.


### zfs_pool

Creates a ZFS pool with sensible defaults.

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


### zfs_fs_plain

Creates a plain (non-encrypted) parent ZFS filesystem and its children.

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


### zfs_fs_encrypted

Creates an encrypted parent ZFS filesystem and its children. If `zfs_fs_encrypted_password` is not provided, the role will interactively prompt for it.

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


### gws

Installs the [Google Workspace CLI](https://github.com/googleworkspace/cli) (`gws`) from GitHub Releases. Downloads a pre-built binary — no Node.js or npm required.

| Variable | Default | Description |
|----------|---------|-------------|
| `gws_version` | `"0.4.4"` | Version to install |
| `gws_install_dir` | `"/usr/local/bin"` | Installation directory |

The role is idempotent: it checks the installed version and only downloads when it differs from `gws_version`. Bump the version variable and re-run to upgrade.


### nix_install

Installs the [Nix](https://nixos.org/) package manager. Wraps the external [`nix-install`](https://github.com/danielrolls/nix-install) role with opinionated defaults (flakes, sandbox, caching). The user must include the external role in their `requirements.yml`.

| Variable | Default | Description |
|----------|---------|-------------|
| `nix_install_version` | `2.33.3` | Nix version to install ([releases](https://releases.nixos.org/?prefix=nix/)) |
| `nix_install_checksums` | `{x86_64: ..., aarch64: ...}` | SHA256 checksums per architecture (keys match `ansible_architecture`) |
| `nix_install_nixpkgs_version` | `{{ home_manager_nixpkgs_version \| default('25.11') }}` | Nixpkgs channel version (syncs with `home_manager` by default) |
| `nix_install_config` | *(see defaults)* | Contents of `/etc/nix/nix.conf` |
| `nix_install_commands` | *(channel setup)* | Post-install commands to run |


### home_manager

Installs [Nix Home Manager](https://nix-community.github.io/home-manager/) for a specific user.

| Variable | Default | Description |
|----------|---------|-------------|
| `home_manager_nixpkgs_version` | `25.11` | Nixpkgs channel version for Home Manager |
| `home_manager_user` | *(required)* | Unix user to install Home Manager for |

> **Prerequisite:** Nix must be installed before running this role. Use the `nix_install` role from this collection.


## Design Principles

1. **All variables are prefixed** with the role name to avoid collisions when composing roles.
2. **`become: true` is set at the playbook level only.** Role tasks never escalate privileges themselves, so you can compose roles freely in your own plays.
3. **Role defaults are opinionated** (Ansible precedence level 2 — easily overridable from inventory, `group_vars`, or `-e`).
4. **Playbooks set no variables.** All configuration comes from role defaults or the consumer.
5. **One playbook per role** for maximum cherry-picking flexibility.
6. **[`nix-install`](https://github.com/danielrolls/nix-install) is wrapped** in the `nix_install` role with opinionated defaults. The consumer must still install the external role via `requirements.yml`.


## License

Apache-2.0
