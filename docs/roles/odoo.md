# odoo

Installs [Odoo](https://www.odoo.com/) from the official [Nightly APT repository](https://nightly.odoo.com/), deploys a templated `odoo.conf`, and manages the systemd service. Repository setup is handled internally via the `apt_repo` role.


## Variables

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
| `odoo_pip_packages` | `[]` | Extra addon packages installed via pip (e.g. OCA `odoo-addon-*` wheels) |
| `odoo_init_db_name` | `""` | When set, create and initialize this database if it does not exist |
| `odoo_init_modules` | `[base]` | Modules installed at database initialization |
| `odoo_init_language` | `""` | Language loaded at initialization (e.g. `es_ES`) |
| `odoo_init_without_demo` | `true` | Initialize without demo data |
| `odoo_init_timeout` | `600` | Timeout in seconds for the initialization command |

Use `odoo_config_extra` to append arbitrary settings to `odoo.conf` without modifying the template:

```yaml
odoo_config_extra:
  list_db: "False"
  db_maxconn: "64"
  workers: "4"
```

## Third-party addons (OCA)

The [Odoo Community Association (OCA)](https://odoo-community.org/) publishes its modules as pip wheels named `odoo-addon-*`, which install into the addons namespace of the nightly package — no `addons_path` changes needed. List them in `odoo_pip_packages` and the role installs them and restarts Odoo when they change:

```yaml
odoo_pip_packages:
  - odoo-addon-account-financial-report
  - odoo-addon-l10n-es-aeat-mod303
```

Installing the package makes the module *available*; it still must be installed into each database (via `odoo_init_modules` at initialization time, or the Apps menu afterwards).


## Database initialization

When `odoo_init_db_name` is set and that database does not exist, the role creates and initializes it non-interactively with `odoo_init_modules`, replacing the first-boot database creation wizard:

```yaml
odoo_init_db_name: odoo
odoo_init_language: es_ES
odoo_init_modules:
  - base
  - l10n_es
  - account_financial_report
```

The role makes **no assumption about the PostgreSQL powering the database** — local or external, managed by Ansible or not. Only the `odoo_db_*` connection credentials are used, with two inherent requirements: the database user must be allowed to connect to the `postgres` maintenance database (for the existence check), and needs the `CREATEDB` privilege (Odoo itself creates the database). Initialization runs once; existing databases are never touched.

> **Prerequisite:** Odoo requires a PostgreSQL database. Any reachable instance works — the `postgresql_pgdg` role from this collection is one option, not a requirement.
