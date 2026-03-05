# gws

Installs the [Google Workspace CLI](https://github.com/googleworkspace/cli) (`gws`) from GitHub Releases. Downloads a pre-built binary — no Node.js or npm required.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `gws_version` | `"0.4.4"` | Version to install |
| `gws_install_dir` | `"/usr/local/bin"` | Installation directory |

The role is idempotent: it checks the installed version and only downloads when it differs from `gws_version`. Bump the version variable and re-run to upgrade.
