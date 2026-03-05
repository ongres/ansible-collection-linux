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

> **Important:** Each user's `password` must be set. The role asserts this and fails with a clear message if it is empty. Provide it via inventory `group_vars`, ansible-vault, or `-e`.
