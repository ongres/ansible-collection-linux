# npm_packages

Installs Node command-line tools into a user's own prefix, for software published only to the npm registry.

The companion to [`nix_packages`](nix_packages.md) and [`pipx_packages`](pipx_packages.md): same shape, same reasoning, different ecosystem.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `npm_packages_user` | `""` *(required)* | User whose prefix receives the packages |
| `npm_packages` | `[]` | Registry names, including any scope |
| `npm_packages_prefix` | `.local` | Prefix, relative to the user's home |
| `npm_packages_upgrade` | `false` | Update packages that are already installed |
| `npm_packages_install_npm` | `true` | Install npm from the distribution |

```yaml
npm_packages_user: alice
npm_packages:
  - "@anthropic-ai/claude-code"
  - "@openai/codex"
```

Scoped names must be quoted in YAML — a bare `@` starts an alias.


## Per-user, not system-wide

`npm install -g` as root writes to `/usr/lib/node_modules` and needs root again for every change. That is the wrong shape for developer tooling, and actively wrong for anything that updates itself, which cannot then do so.

Installing under `~/.local` puts executables in `~/.local/bin`, which Ubuntu's stock `~/.profile` adds to `PATH` when the directory exists. A shell that does not read `~/.profile` — zsh, for one — needs that line in its own startup files; `PATH` belongs to dotfiles, not to this role.

Set `npm_packages_install_npm: false` where node comes from nvm, Nix or a vendor repository and the distribution's npm would only shadow it.


## Upgrading is off by default

Several tools published this way update themselves in place. A playbook that also updated them would either fight the self-updater or silently undo it, and would report `changed` on runs where nothing meaningful happened.

The role therefore installs what is missing and leaves the rest alone. Turn `npm_packages_upgrade` on for packages that do not maintain themselves.

Idempotency comes from `npm ls --json`, compared by name. A prefix that holds nothing yet reports `{"name": "lib"}` with no `dependencies` key, which counts as nothing installed.


## When to prefer this over Nix

Where a package exists in both, [`nix_packages`](nix_packages.md) gives a better-pinned result and should win.

Fast-moving tools are the exception, on two counts. nixpkgs lags the registry — often by dozens of releases for something that ships several times a week — and a package in the Nix store cannot update itself, because the store is read-only. For a tool that expects to keep itself current, a writable prefix is the honest place to put it.
