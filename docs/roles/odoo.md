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

| `odoo_wkhtmltopdf_patched` | `true` | Replace the distribution wkhtmltopdf with the patched build |
| `odoo_wkhtmltopdf_version` | `0.12.6.1-3` | Released version of the patched build |
| `odoo_wkhtmltopdf_builds` | *(jammy, noble)* | Distribution release to published build, with checksum |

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


## PDF reports need a patched wkhtmltopdf, not the packaged one

Odoo renders PDFs with [wkhtmltopdf](https://wkhtmltopdf.org/), and needs the build linked against the Qt fork that project patches. Every distribution ships a build against the *system* Qt instead, because the fork is not something a distribution will carry.

The difference is not a crash. An unpatched build still produces a PDF — it simply cannot draw the page header and footer, and rasterises the text rather than embedding it. The output looks plausible, so the fault usually surfaces months later as "why do our invoices have no letterhead, and why is the text not selectable?"

The role therefore removes the distribution package and installs the released build through [`deb_url`](deb_url.md), then asserts on what the binary actually reports:

```
$ wkhtmltopdf --version
wkhtmltopdf 0.12.6.1 (with patched qt)
```

Checking the version string rather than the package name is deliberate: the property that matters belongs to the binary, and a correct package name proves nothing about how it was linked.

Both builds can coexist — the vendor package installs to `/usr/local/bin`, the distribution one to `/usr/bin` — which is the reason for removing the latter rather than relying on `PATH` order. Odoo does not depend on it, so nothing else is removed with it.


### The project is archived, so the build may be older than the host

wkhtmltopdf was archived in 2023 and its final release publishes nothing newer than `jammy`. That build nevertheless installs on later Ubuntu: of its dependencies renamed by the 64-bit `time_t` transition, `libssl3t64` and `libpng16-16t64` declare `Provides` for the old names, and `libjpeg-turbo8` kept its own.

`odoo_wkhtmltopdf_builds` maps a distribution release to the published build to use. A release that is not in the map **fails the run** rather than leaving the unpatched package installed — a loud stop is better than silently wrong invoices. To add one, pick the closest published build, confirm its dependencies resolve on that release, and record its `sha256`.
