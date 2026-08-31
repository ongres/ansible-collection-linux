# nix_packages

Installs a declared list of packages into a user's [Nix](https://nixos.org/) profile. Intended as a declarative replacement for hand-unpacked tarballs and per-tool `PATH` entries, for software that is in no distribution archive and has no vendor repository.

Requires [`nix_install`](nix_install.md) to have run first.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `nix_packages_user` | `""` *(required)* | User whose profile the packages go into |
| `nix_packages` | `[]` | Package attribute names, without the channel prefix — `k9s`, not `nixpkgs.k9s` |
| `nix_packages_prune` | `false` | Remove packages from the profile that are absent from the list |

```yaml
nix_packages_user: alice
nix_packages:
  - k9s
  - opentofu
  - grpcurl
```

There is no system-wide option: Nix profiles are per-user by design.


## Why `nix-env` and not `nix profile`

`nix profile install nixpkgs#pkg` resolves `nixpkgs` through the **flake registry**, which points at `nixos-unstable` — not the channel [`nix_install`](nix_install.md) configured. A package installed that way would come from a different nixpkgs than everything else on the machine, and would drift independently of it.

`nix-env --install --attr nixpkgs.<name>` resolves against the configured channel, so packages here match the rest of the system. That is the reason for using the older interface, and the reason to keep using it while `nix_install` is channel-based.


## Idempotency and pruning

Installed packages are read with `nix-env --query --json` and compared by `pname`, so a package already present is skipped. Attribute names normally match the `pname`; where they do not — `kubernetes-helm` provides a binary called `helm` — the attribute name is what belongs in the list.

`nix_packages_prune` is **off** by default. A Nix profile is the user's own space, and a role that silently uninstalled whatever they had added by hand would be a surprise rather than a convenience. Turn it on only where the profile is meant to be wholly declarative.
