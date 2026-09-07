# user_bin_links

Creates symlinks in a user's `~/.local/bin`, so a command name resolves to a different program.

The usual case is a launcher whose real name nobody wants to type: `bazelisk` answering to `bazel`, `batcat` to `bat`.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `user_bin_links_user` | `""` *(required when links are set)* | User whose directory receives the links |
| `user_bin_links` | `[]` | Links, as `{name, target}` |
| `user_bin_links_dir` | `.local/bin` | Directory, relative to the user's home |

```yaml
user_bin_links_user: alice
user_bin_links:
  - { name: bazel, target: "~/.nix-profile/bin/bazelisk" }
  - { name: bat, target: /usr/bin/batcat }
```

A target beginning with `~/` is expanded against the user's home; anything else is used as written.


## Symlinks rather than shell aliases

An alias exists only inside an interactive shell. Everything else that resolves a command through `PATH` — a Makefile, a CI script, a `#!/bin/sh` wrapper, an IDE's build integration — never sees it and reports "command not found". Since the name is usually wanted precisely so that *other* software finds it, an alias solves the smaller half of the problem.

A symlink is visible to every one of those, and costs a directory entry.


## Point at a stable path, not a resolved one

For anything installed through Nix, use the profile path (`~/.nix-profile/bin/bazelisk`) rather than the `/nix/store/...` path it currently resolves to. Store paths contain a hash of the derivation and change on every upgrade, so a link to one breaks the next time the package is updated.

The same applies to any versioned installation directory.


## Missing targets are reported, not fatal

A symlink to a nonexistent file is created without complaint and fails only when someone runs it. The role checks each target and names the ones that are missing.

It does not fail on them: a target may legitimately be installed later in the same playbook, or by a role that runs afterwards. The message exists so a typo does not become a command that mysteriously does not work.

Links are created with `force`, so one pointing somewhere stale is repointed rather than left alone. That makes a moved target self-correcting on the next run, at the cost of overwriting whatever else occupies the name.
