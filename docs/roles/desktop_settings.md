# desktop_settings

Applies GNOME settings and keybindings for a user, sets the default editor, removes unwanted snaps, and suppresses unwanted XDG directories. The place for the small post-installation tweaks that otherwise live in a shell script nobody re-runs.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `desktop_settings_user` | `""` *(required)* | User whose session the settings apply to |
| `desktop_settings_gsettings` | `[]` | List of `{schema, key, value}` |
| `desktop_settings_clear_keybindings` | `[]` | List of `{schema, key}` to clear |
| `desktop_settings_default_editor` | `""` | Path set as the `editor` alternative |
| `desktop_settings_imagemagick_pdf` | `false` | Allow the ImageMagick PDF coder |
| `desktop_settings_remove_xdg_dirs` | `[]` | XDG directories to remove, e.g. `Music` |
| `desktop_settings_remove_snaps` | `[]` | Snaps to remove |

```yaml
desktop_settings_user: alice
desktop_settings_gsettings:
  - schema: org.gnome.desktop.interface
    key: show-battery-percentage
    value: "true"
desktop_settings_clear_keybindings:
  - schema: org.gnome.desktop.wm.keybindings
    key: switch-to-workspace-left
desktop_settings_default_editor: /usr/bin/vim
desktop_settings_remove_snaps: [firefox]
desktop_settings_remove_xdg_dirs: [Music, Videos]
```

Values are passed to `gsettings` verbatim, so a GNOME enum needs its own inner quotes: `value: "'nothing'"`.


## Four things that are less obvious than they look

**gsettings needs a session bus.** It talks to dconf over D-Bus, and under Ansible there is no session. The role supplies the user's own bus address; without it the writes go nowhere and the task still reports success — a silent no-op that looks like a working run.

**Settings are read before being written.** `gsettings set` gives no indication of whether it changed anything, so a bare set reports `changed` on every run forever. The role compares first. One wrinkle: an empty keybinding reads back as `@as []` — the GVariant type annotation — but is written as `[]`, so both spellings count as already cleared.

**Snaps are removed with `--purge`.** A plain `snap remove` first saves a snapshot of the snap's user data under `/var/lib/snapd/snapshots`, which is exactly the clutter being removed. Best done before an application is ever launched, so there is no profile under `~/snap` left stranded.

**Removing an XDG directory means editing `user-dirs.dirs`.** GNOME recreates any directory still named there at the next login, so deleting it alone achieves nothing. The role rewrites the entry and then removes the directory only if it is empty.


## The ImageMagick option applies to version 6 only

ImageMagick **6** ships a policy forbidding the PDF coder outright, so `convert foo.pdf` fails with an unhelpful "not authorized" error. This option rewrites that rule.

ImageMagick **7** ships no such rule — its restrictive examples are commented out — so the option should stay off there, where it will match nothing and do nothing.
