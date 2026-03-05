# postgresql_pgdg

Installs PostgreSQL from the [PGDG APT repository](https://www.postgresql.org/download/linux/ubuntu/), configures `listen_addresses` and `pg_hba.conf`, and creates database users. Repository setup is handled internally via the `apt_repo` role.


## Variables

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
