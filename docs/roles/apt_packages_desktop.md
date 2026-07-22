# apt_packages_desktop

Manages apt packages for desktop devices. Also includes the `apt_packages_common` role automatically, so common packages need no separate play.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `apt_packages_desktop_upgrade` | `true` | Run dist-upgrade before installing packages |
| `apt_packages_desktop_install_default` | *(see [defaults](../../roles/apt_packages_desktop/defaults/main.yml))* | Packages to install (opinionated defaults) |
| `apt_packages_desktop_install_extra` | `[]` | Additional packages to install (user-defined) |
| `apt_packages_desktop_remove_default` | *(see [defaults](../../roles/apt_packages_desktop/defaults/main.yml))* | Packages to remove (opinionated defaults) |
| `apt_packages_desktop_remove_extra` | `[]` | Additional packages to remove (user-defined) |
