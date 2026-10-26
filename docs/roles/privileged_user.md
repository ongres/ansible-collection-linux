# privileged_user

Creates one or more privileged users with sudo access and SSH keys. Supports two modes: a `privileged_users` list for multi-user servers, or scalar `privileged_user_*` variables for single-user devices. When `privileged_users` is empty (default), the role falls back to the scalar variables.


## Multi-user mode (`privileged_users` list)

| Variable | Default | Description |
|----------|---------|-------------|
| `privileged_users` | `[]` | List of user entries (when populated, scalar vars are ignored) |

Each entry in the list supports:

| Field | Required | Default | Description |
|-------|----------|---------|-------------|
| `name` | yes | — | Username |
| `password` | no | — | Hashed password (generate with `mkpasswd -m bcrypt -R 12`) |
| `password_secret` | no | — | Name of a secret holding the hash, read on the controller with `privileged_user_secret_command` |
| `ssh_keys` | no | `[]` | SSH public key(s) for remote access |
| `shell` | no | `/bin/bash` | User shell |
| `group` | no | `{{ name }}` | Primary group |
| `groups` | no | `[sudo]` | Additional groups; `sudo` in it is what gives sudo (see below) |
| `passwordless_sudo` | no | `false` | Allow passwordless sudo |
| `home` | no | `/home/{{ name }}` | Home directory |
| `create_home` | no | `true` | Create home directory if missing |
| `uid` | no | *(system default)* | UID |
| `tier`, `via` | no | — | Informational: the identity tier that gave the account, and why |

The entry shape is exactly what the identity descriptor renders per device
(`identity/rendered/ansible.json` in the infra repository), so an inventory can pass
`devices[<host>].accounts` straight through.

**Password.** `password` (a hash), else `password_secret` read on the controller, else none: the
password is then **locked** (key-only login), re-asserted on every run, so an account that loses
the tier that gave it a password also loses the password. A `password_secret` that is empty or
unreadable fails the run with its name.

**Sudo.** With `sudo` in `groups` the user gets `/etc/sudoers.d/<name>` (`NOPASSWD:ALL` with
`passwordless_sudo`, `ALL` otherwise). Without it the user is taken **out** of the `sudo` group and
the file is removed. Other groups are only ever added, so groups other roles give (`incus-admin`,
`docker`) are left alone.

| Variable | Default | Description |
|----------|---------|-------------|
| `privileged_user_scalar_fallback` | `true` | An empty list means the scalar user; `false`: it means no account (a generated list) |
| `privileged_user_secret_command` | `secret get` | Command printing a secret's value, given its name |
| `privileged_user_exclusive_keys` | `false` | `authorized_keys` holds exactly the listed keys; others are removed |
| `privileged_user_marker_group` | `""` | A group every account the role manages joins (needed by the prune) |
| `privileged_user_prune` | `false` | Remove the marker group's members the list no longer names, and their sudoers files |
| `privileged_user_prune_remove_home` | `false` | Also remove a pruned account's home |
| `privileged_user_prune_protect` | `[root, ansible, ubuntu, csi]` | Never pruned, marker or not |

The prune only removes accounts this role made (members of the marker group): an account created
by hand, by another role or by cloud-init is never touched. Run `--check --diff` first; check mode
works for accounts that do not exist yet.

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


## Single-user mode (scalar variables)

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

> An empty `privileged_user_password` now means a **locked** password (key-only login) rather than a
> failed run. Set it if the user needs `sudo` with a password, which is the default here.

Tests: `bash roles/privileged_user/tests/run.sh` (a throwaway Ubuntu container; needs docker and
`community.docker`).
