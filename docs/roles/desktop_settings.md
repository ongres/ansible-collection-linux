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
| `desktop_settings_custom_keybindings` | `[]` | Custom shortcuts, as `{name, command, binding}` |
| `desktop_settings_keyboard_layout` | `""` | System keyboard layout (empty = leave alone) |
| `desktop_settings_keyboard_variant` | `""` | Layout variant |
| `desktop_settings_keyboard_model` | `pc105` | Keyboard model |
| `desktop_settings_keyboard_options` | `""` | XKB options, e.g. `compose:ralt` |
| `desktop_settings_disable_units` | `[]` | Systemd units to disable |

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

The variable names do not all follow from the directory name — `Public` is `XDG_PUBLICSHARE_DIR` and `Downloads` is `XDG_DOWNLOAD_DIR`, singular — so the role maps them rather than uppercasing. Getting one wrong writes a variable nothing reads: `xdg-user-dirs-update` then appends the real one at the next login and recreates the directory, with the run reporting success.

This is one-directional: dropping a name from `desktop_settings_remove_xdg_dirs` stops the role suppressing it, but does not restore an entry it suppressed on an earlier run. On a fresh machine that never matters; on one where a directory was suppressed and then wanted back, repair `user-dirs.dirs` by hand once.

Worth keeping `Pictures`: GNOME's screenshot tool writes to `$XDG_PICTURES_DIR/Screenshots`, so suppressing it scatters screenshots into the home directory. `Desktop`, `Downloads` and `Documents` are assumed by enough applications to be worth leaving alone too.


## The ImageMagick option applies to version 6 only

ImageMagick **6** ships a policy forbidding the PDF coder outright, so `convert foo.pdf` fails with an unhelpful "not authorized" error. This option rewrites that rule.

ImageMagick **7** ships no such rule — its restrictive examples are commented out — so the option should stay off there, where it will match nothing and do nothing.


## Custom shortcuts

GNOME stores these in two halves that must agree: an array of dconf paths in `custom-keybindings`, and each shortcut's `name`, `command` and `binding` under its own path through a relocatable schema. The role writes both from the same list, so they cannot drift apart.

```yaml
desktop_settings_custom_keybindings:
  - name: Keyboard layout
    command: tecla
    binding: "<Super>k"
```

A mismatch between the array and the paths is the failure to watch for: the shortcut ends up registered at one location and defined at another, and simply never fires — with nothing in any log to say so.


## Keyboard layout

Written to `/etc/default/keyboard`, not through `localectl`. `localectl` reaches `systemd-localed` over D-Bus and the operation is polkit-protected in a way that denies a session-less root, so an Ansible run over SSH gets `Failed to set keymap: Access denied`. That file is what `localed` reads and writes on Debian and Ubuntu anyway, and `/etc/vconsole.conf` is a symlink to it.

This is system-wide, not per-user: it applies to the greeter and the console too, and a GNOME session with no explicit input source inherits it. A graphical session picks up a change at the next login rather than mid-session.

For a keyboard used for both code and accented languages the variant matters more than the layout. On a US keyboard, `intl` makes `'` and `"` dead keys, which fights constantly with writing code; `altgr-intl` moves the dead keys behind AltGr and leaves the quote characters literal, while keeping the directly-accessible accented characters.


## Disabling units

`desktop_settings_disable_units` disables and stops units a desktop does not need. The common case is boot-time work: `NetworkManager-wait-online.service` blocks boot until the network is up, which on a laptop means waiting out a timeout every time it starts somewhere with no known network.

Check what depends on a unit before disabling it — `systemctl list-dependencies --reverse network-online.target` for that one. Disabling the wait unit does not remove `network-online.target`; it removes the blocking, so anything ordered after it starts immediately and must tolerate the network not being ready. Services that retry, are timer-driven, or manage their own networking are fine; a one-shot network operation at boot with no retry is not.
