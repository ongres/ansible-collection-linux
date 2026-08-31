# pipx_packages

Installs Python applications into isolated virtualenvs for a user, with [pipx](https://pipx.pypa.io/).

This is the right mechanism for vendor CLIs published only to PyPI. Several cloud vendors ship an installer script whose main job is to build a virtualenv and drop symlinks into `~/.local/bin` — which is what pipx does, without the `curl | bash`.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `pipx_packages_user` | `""` *(required)* | User pipx installs for |
| `pipx_packages` | `[]` | Applications to install, by PyPI name |

```yaml
pipx_packages_user: alice
pipx_packages:
  - azure-cli
  - oci-cli
```

pipx is installed from the distribution if absent. Installation is per-user by design; there is no system-wide option.


## When to reach for this rather than a repository

Prefer a vendor APT repository where one exists and publishes for the release in use — it self-updates and is verified by apt. Fall back to this role when:

- the vendor publishes to PyPI only, with no repository at all; or
- the vendor's repository exists but has no packages for the current release. That happens more often than it should around a new distribution version: the suite is published, the `Packages` file is empty, and apt simply resolves the name to nothing.


## No `ensurepath`

The role deliberately does **not** run `pipx ensurepath`.

Ubuntu's default `~/.profile` already adds `~/.local/bin` to `PATH` when the directory exists, which covers the common case. Beyond that, a user's `PATH` belongs to their dotfiles rather than to a package-installation role: `pipx ensurepath` edits shell startup files, and would fight whatever manages them.

Users of a shell that does not read `~/.profile` — zsh, for instance — should add the directory there instead.
