# apt_packages_common

Manages apt packages that apply to all devices, servers and desktops alike (e.g. network diagnostic tools). The `apt_packages_server` and `apt_packages_desktop` roles include this role automatically, so it only needs to be run directly on hosts that are neither.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `apt_packages_common_install_default` | *(see [defaults](../../roles/apt_packages_common/defaults/main.yml))* | Packages to install (opinionated defaults) |
| `apt_packages_common_install_extra` | `[]` | Additional packages to install (user-defined) |
| `apt_packages_common_remove_default` | *(see [defaults](../../roles/apt_packages_common/defaults/main.yml))* | Packages to remove (opinionated defaults) |
| `apt_packages_common_remove_extra` | `[]` | Additional packages to remove (user-defined) |

To extend the default package lists without replacing them, use the `_extra` variables:

```yaml
# group_vars/all.yml
apt_packages_common_install_extra:
  - htop
  - tmux
```
