# apt_repo

Configures third-party APT repositories. Ships a built-in catalog of well-known repositories so consumers only need to list names. Also used internally by the `postgresql_pgdg`, `odoo`, `tailscale`, `incus`, and `o11y` roles. Supports both traditional one-line `.list` format and [DEB822 `.sources` format](https://manpages.ubuntu.com/manpages/noble/man5/sources.list.5.html).


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `apt_repos_enable` | `[]` | List of catalog entries to enable (e.g. `["gh-cli", "tailscale"]`) |
| `apt_repos_custom` | `[]` | Custom repo entries not in the catalog (see below) |
| `apt_repo_incus_channel` | `lts-6.0` | Which Zabbly series the `incus-lts` entry points at: `lts-6.0`, `lts-7.0`, or `stable`. Zabbly publishes one repo per series and their release coverage differs — `lts-6.0` has no Ubuntu 26.04 build, `lts-7.0` does — so a wrong value makes `apt update` fail on a 404. Normally set through the `incus` role's `incus_zabbly_channel` |

Available catalog entries: `gh-cli`, `tailscale`, `postgresql-pgdg`, `odoo`, `grafana`, `incus-lts`.

Each `apt_repos_custom` entry is a dict with `name`, `gpg_key_url`, `gpg_keyring_path`, `dearmor` (bool), and either `repo` (one-line format) or `deb822: true` + `sources` (DEB822 format):

```yaml
apt_repos_custom:
  # Traditional one-line format
  - name: my-repo
    gpg_key_url: "https://example.com/key.gpg"
    gpg_keyring_path: "/usr/share/keyrings/my-repo.gpg"
    dearmor: false
    repo: "deb [signed-by=/usr/share/keyrings/my-repo.gpg] https://example.com/apt stable main"

  # DEB822 .sources format
  - name: my-deb822-repo
    gpg_key_url: "https://example.com/key.asc"
    gpg_keyring_path: "/etc/apt/keyrings/my-repo.asc"
    dearmor: false
    deb822: true
    sources: |
      Enabled: yes
      Types: deb
      URIs: https://example.com/apt
      Suites: noble
      Components: main
      Signed-By: /etc/apt/keyrings/my-repo.asc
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
