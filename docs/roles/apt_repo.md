# apt_repo

Configures third-party APT repositories. Ships a built-in catalog of well-known repositories so consumers only need to list names. Also used internally by the `postgresql_pgdg`, `odoo`, and `tailscale` roles.


## Variables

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


## Usage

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
