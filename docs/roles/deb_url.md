# deb_url

Installs `.deb` packages fetched from a vendor URL, for software whose publisher offers no APT repository. Optionally unwraps an archive that contains the `.deb` rather than serving it directly — a shape several vendors, including some government software, still use.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `deb_url_packages` | `[]` | Packages to install (see below) |
| `deb_url_state_dir` | `/var/lib/ansible-deb-url` | Where installed-version markers are kept |

Each entry accepts:

| Key | Required | Description |
|-----|----------|-------------|
| `name` | yes | Package name as dpkg knows it; also the marker filename |
| `url` | yes | Where to fetch from |
| `version` | yes | Declared version; what makes the role idempotent |
| `checksum` | no | `sha256:...`, passed to `get_url` |
| `archive` | no | `zip` or `tar` when the URL serves an archive containing the `.deb` |
| `deb_glob` | no | Glob selecting the `.deb` inside the archive (default `*.deb`) |

```yaml
deb_url_packages:
  - name: someapp
    version: "1.9"
    url: "https://vendor.example/downloads/SomeApp_Linux_Debian.zip"
    archive: zip
```


## Why idempotency is driven by a declared version

The role records the version it installed under `deb_url_state_dir` and skips the package when the declared version matches.

The alternative — inspecting what is installed — does not work for the archive case. The `.deb` inside a ZIP cannot be examined without fetching the entire archive first, and these downloads run to tens of megabytes. Comparing a declared string against a marker keeps a re-run free, and makes an upgrade a change to the `version` value rather than a manual step.

The consequence is that `version` is a **declaration, not a discovery**: bump it when you change the URL, or the role will not act.


## Archives

When `archive` is set, the download is unpacked and the first file matching `deb_glob` is installed. If nothing matches, the role fails with an explicit message rather than silently doing nothing — vendors reorganise their archives without notice, and a silent skip would leave the package uninstalled and the run green.

The working directory is created with `tempfile` and removed afterwards, including on failure.
