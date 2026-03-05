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

Use `odoo_config_extra` to append arbitrary settings to `odoo.conf` without modifying the template:

```yaml
odoo_config_extra:
  list_db: "False"
  db_maxconn: "64"
  workers: "4"
```

> **Prerequisite:** Odoo requires a PostgreSQL database. Use the `postgresql_pgdg` role from this collection to set it up, or point `odoo_db_host` to an existing instance.
