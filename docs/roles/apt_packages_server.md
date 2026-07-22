# apt_packages_server

Manages apt packages for server devices. Also includes the `apt_packages_common` role automatically, so common packages need no separate play.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `apt_packages_server_upgrade` | `true` | Run dist-upgrade before installing packages |
| `apt_packages_server_install_default` | *(see [defaults](../../roles/apt_packages_server/defaults/main.yml))* | Packages to install (opinionated defaults) |
| `apt_packages_server_install_extra` | `[]` | Additional packages to install (user-defined) |
| `apt_packages_server_remove_default` | *(see [defaults](../../roles/apt_packages_server/defaults/main.yml))* | Packages to remove (opinionated defaults) |
| `apt_packages_server_remove_extra` | `[]` | Additional packages to remove (user-defined) |

To extend the default package lists without replacing them, use the `_extra` variables:

```yaml
# group_vars/all.yml
apt_packages_server_install_extra:
  - htop
  - tmux
```
