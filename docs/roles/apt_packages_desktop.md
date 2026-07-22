# apt_packages_desktop

Manages apt packages for desktop devices.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `apt_packages_desktop_upgrade` | `true` | Run dist-upgrade before installing packages |
| `apt_packages_desktop_install_default` | `[dconf-editor, mtr-tiny]` | Packages to install (opinionated defaults) |
| `apt_packages_desktop_install_extra` | `[]` | Additional packages to install (user-defined) |
| `apt_packages_desktop_remove_default` | `[gnome-initial-setup]` | Packages to remove (opinionated defaults) |
| `apt_packages_desktop_remove_extra` | `[]` | Additional packages to remove (user-defined) |
