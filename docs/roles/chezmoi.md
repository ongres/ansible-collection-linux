# chezmoi

Installs [chezmoi](https://www.chezmoi.io/), a dotfiles manager, from the official `.deb` packages on GitHub Releases, and optionally initializes a user's dotfiles from a git repository.

chezmoi is deliberately packaged here rather than through Nix or Home Manager: dotfiles should not depend on a package manager that may not be installed, or that a user is still learning. A single static binary keeps the dotfiles layer independent of everything else.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `chezmoi_version` | `"2.72.1"` | Version to install ([releases](https://github.com/twpayne/chezmoi/releases)) |
| `chezmoi_checksums` | *(see defaults)* | SHA256 checksums of the `.deb`, keyed by architecture |
| `chezmoi_user` | `""` | User whose dotfiles chezmoi manages (empty = install the binary only) |
| `chezmoi_repo` | `""` | Dotfiles repository to initialize from (empty = do not initialize) |
| `chezmoi_apply` | `true` | Apply the dotfiles to the home directory right after the initial clone |

Installing the binary without initializing anything is the useful default until a dotfiles repository actually exists:

```yaml
- import_playbook: ongres.linux.chezmoi
```

Once there is one, point the role at it:

```yaml
chezmoi_user: aht
chezmoi_repo: "git@github.com:aht/dotfiles.git"
```

`chezmoi_repo` accepts anything `chezmoi init` does, including a bare GitHub username, which expands to that user's `dotfiles` repository.


## The dotfiles are a git repository

chezmoi's source state *is* a git repository — this is its central model, not an add-on. `chezmoi init` clones it to `~/.local/share/chezmoi`, and every subsequent change is an ordinary commit:

```bash
chezmoi cd                 # drop into the source repository
git log                    # ordinary git history of your dotfiles
git push
exit

chezmoi add ~/.gitconfig   # start tracking a file
chezmoi edit ~/.gitconfig  # edit the source, not the target
chezmoi diff               # what would change in $HOME
chezmoi apply              # make it so
chezmoi update             # git pull, then apply
```

`chezmoi git -- <args>` runs git inside the source directory without changing shell directories, and `chezmoi.toml` can set `git.autoCommit` and `git.autoPush` to commit and push on every change.

The repository holds the *source* representation, not literal copies. A file's name encodes its attributes (`dot_gitconfig` for `~/.gitconfig`, `private_` for mode `0600`, `encrypted_` for age/GPG-encrypted content, `.tmpl` for templated files), which is what allows one repository to serve several machines.


## Machine-specific differences

Files ending in `.tmpl` are rendered per machine, which is the reason to choose chezmoi over a bare git repository once there is more than one:

```
{{ if eq .chezmoi.hostname "noor" }}
...
{{ end }}
```

Secrets stay out of the repository in plaintext: chezmoi integrates with [age](https://github.com/FiloSottile/age), GPG, and external password managers. `age` and `pass` are both packaged in Ubuntu.


## Idempotency

The role reinstalls only when the installed version differs from `chezmoi_version`. Initialization runs **only** when the source directory holds no commit: once the repository is cloned, chezmoi belongs to the user, and re-running the playbook never clobbers uncommitted local work. Pulling updates afterwards is `chezmoi update`, run by the user.

A clone that dies partway — a wrong SSH key, or no network — leaves the source directory behind as an empty git repository, and `chezmoi init` then exits 0 on it *without cloning anything*. The role checks for an actual commit rather than a directory, so it retries instead of skipping forever, and fails with an explicit instruction to remove the directory if the retry cannot succeed either.
