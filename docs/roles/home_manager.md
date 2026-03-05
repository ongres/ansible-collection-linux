# home_manager

Installs [Nix Home Manager](https://nix-community.github.io/home-manager/) for a specific user.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `home_manager_nixpkgs_version` | `25.11` | Nixpkgs channel version for Home Manager |
| `home_manager_user` | *(required)* | Unix user to install Home Manager for |

> **Prerequisite:** Nix must be installed before running this role. Use the `nix_install` role from this collection.
