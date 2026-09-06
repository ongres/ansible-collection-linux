# dropbox

Completes a Dropbox installation by fetching the proprietary daemon, which the distribution package deliberately does not ship.

The `dropbox` package from [Dropbox's APT repository](https://www.dropbox.com/install-linux) is only a bootstrapper: a Python CLI plus a desktop entry. The daemon itself is closed-source, is not redistributable, and is downloaded into the user's home on first run — which is why a fresh desktop greets you with a dialog asking to install it. This role does that step from the command line instead.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `dropbox_user` | `""` *(required)* | User to install the daemon for |
| `dropbox_autostart` | `true` | Start the daemon at login |
| `dropbox_packages` | `[python3-gpg]` | Packages needed to verify the download |

```yaml
dropbox_user: alice
```

The `dropbox` package must already be installed; the role fails with an explicit message if `/usr/bin/dropbox` is absent, rather than proceeding to do nothing.


## Why python3-gpg is not optional here

The CLI checks a GPG signature on the daemon it downloads, using Python's `gpg` bindings. Without them it prints a warning, skips verification, and installs anyway:

> Note: python3-gpg is not installed, we will not be able to verify binary signatures.

That is a poor trade for a closed-source binary that runs as the user with access to everything in their home. Installing `python3-gpg` first makes the CLI verify the download and abort on a mismatch, so the role treats it as a dependency rather than a nicety.


## What is automated and what is not

`dropbox update` downloads and unpacks the daemon into `~/.dropbox-dist` and exits. It needs no session and no display, which is what makes it usable from a provisioning run. The role prefers it to `dropbox start -i`, which does the same install but then leaves a daemon running — not something a playbook should decide.

It does, however, ask before installing:

```
In order to use Dropbox, you must download the proprietary daemon. [y/n]
```

and blocks on `input()` until answered. That prompt is **unconditional** — `dropbox help update` does not mention it, and installing `python3-gpg` does not remove it; GPG only decides whether an extra sentence is appended to the same question. Left unanswered from a playbook, the task does not fail, it hangs indefinitely, which is a far worse failure than an error. The role answers it on stdin. If Dropbox ever adds a second question, stdin reaches EOF and the task errors out instead of hanging — the right way to discover that.

**Linking the account is not automated and cannot be.** It opens a browser for an interactive login, so the role stops after the install and says so. Run `dropbox start` in a desktop session and follow the link it prints; nothing syncs before that.

Idempotency is on the presence of `~/.dropbox-dist`. Dropbox updates itself in place afterwards, so the role does not attempt to manage the daemon's version.
