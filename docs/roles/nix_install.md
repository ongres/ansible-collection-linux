# nix_install

Installs the [Nix](https://nixos.org/) package manager. Wraps the external [`nix-install`](https://github.com/danielrolls/nix-install) role with opinionated defaults (flakes, sandbox, caching). The user must include the external role in their `requirements.yml`.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `nix_install_version` | `2.33.3` | Nix version to install ([releases](https://releases.nixos.org/?prefix=nix/)) |
| `nix_install_checksums` | `{x86_64: ..., aarch64: ...}` | SHA256 checksums per architecture (keys match `ansible_architecture`) |
| `nix_install_nixpkgs_version` | `{{ home_manager_nixpkgs_version \| default('25.11') }}` | Nixpkgs channel version (syncs with `home_manager` by default) |
| `nix_install_config` | *(see defaults)* | Contents of `/etc/nix/nix.conf` |
| `nix_install_commands` | *(channel setup)* | Post-install commands to run |
