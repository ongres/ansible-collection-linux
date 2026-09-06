# jetbrains_toolbox

Installs [JetBrains Toolbox](https://www.jetbrains.com/toolbox-app/), which then manages the IDEs themselves.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `jetbrains_toolbox_user` | `""` *(required)* | User to install for |
| `jetbrains_toolbox_version` | *(pinned build)* | Full build number, e.g. `3.7.2.87231` |
| `jetbrains_toolbox_checksum` | *(pinned)* | `sha256:...` for that build |
| `jetbrains_toolbox_url` | *(derived)* | Download URL |
| `jetbrains_toolbox_dir` | `.local/share/JetBrains/Toolbox` | Installation directory |
| `jetbrains_toolbox_desktop_entry` | `true` | Write a `.desktop` file |

Find the current release and its checksum at:

```
https://data.services.jetbrains.com/products/releases?code=TBA&latest=true&type=release
```

Installation is per-user because Toolbox is: it signs into a JetBrains account and manages IDEs inside the user's home.


## Why Toolbox rather than a packaged IDE

JetBrains unified the IntelliJ IDEA distribution, and the packaging has not aged well on either side:

- The **Community** product line stopped at 2025.3. The unified build continues, but under the proprietary licence — nixpkgs carries them as `jetbrains.idea-oss` (Apache 2.0, frozen) and `jetbrains.idea` (unfree, current), and neither is both.
- **Any packaged IDE cannot self-update.** JetBrains ships frequent patch releases and the IDE expects to apply them; from a read-only Nix store, or an apt package, it cannot.

Toolbox sidesteps both: it installs whichever editions the account is entitled to and keeps them patched.

The trade is that the IDE version then lives outside version control. That is the point of the tool, but it does mean this role pins Toolbox and nothing beyond it.


## Idempotency is on presence, not version

The role installs only when `bin/jetbrains-toolbox` is absent.

Comparing against `jetbrains_toolbox_version` would be worse than useless: Toolbox updates *itself* after first run, so a pinned version would reinstall an older build over a newer one on every playbook run. The pin exists to make the first install reproducible and verifiable, not to hold the application at a version.

The download is fetched with `get_url` and its checksum, then unpacked separately, because `unarchive` has no checksum parameter and a 143 MB vendor tarball should not be trusted unverified.


## What is not automated

Signing in and choosing which IDEs to install is interactive. The role stops at a working launcher — on `PATH` as `jetbrains-toolbox` and in the application grid — and says what remains.
