# mozilla_prefs

Writes a managed `user.js` into a user's Firefox and Thunderbird profiles, so the handful of settings worth reproducing on a rebuild live in version control rather than in a profile nobody backs up.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `mozilla_prefs_user` | `""` *(required)* | User whose profiles are configured |
| `mozilla_prefs_apps` | `[]` | Applications to configure (see below) |

Each entry takes:

| Key | Description |
|-----|-------------|
| `dir` | Profile directory, relative to the user's home |
| `match` | Glob selecting profiles inside it |
| `prefs` | Mapping of preference name to value |

```yaml
mozilla_prefs_user: alice
mozilla_prefs_apps:
  - dir: .mozilla/firefox
    match: "*.default-release"
    prefs:
      browser.startup.homepage: "about:blank"
      browser.newtabpage.enabled: false
      findbar.highlightAll: true
  - dir: .thunderbird
    match: "*.default*"
    prefs:
      mail.biff.show_alert: false
      mail.uidensity: 0
```

Values keep their YAML type. Booleans and numbers are written bare and strings quoted, which is what `user.js` requires — `user_pref("x", "0")` and `user_pref("x", 0)` are different preferences to Firefox, and getting it wrong is silently ignored.


## The profile must already exist

Mozilla profiles are created on first launch, with a random prefix (`gpp0mqtv.default-release`), which is why the role globs rather than taking a path.

Where the profile directory itself lives is not fixed either. Firefox 155 moved to the XDG base directories, so a current install keeps profiles under `~/.config/mozilla/firefox` while `~/.mozilla/firefox` retains only `extensions/`; older versions use the latter, and Thunderbird still uses `~/.thunderbird`. Point `dir` at whichever applies, or list both — a path with no profile costs one message.

On a machine where the application has never run there is no profile, and the role says so and moves on rather than failing — a fresh install legitimately has none. Start the application once, then re-run. This also means the ordering on a new machine is: install, launch once, add any extensions by hand, then apply this role.


## user.js makes a preference read-only in practice

`user.js` is re-read at **every** startup and re-applies its values, so anything set here cannot be changed from the application's own settings UI: the change survives until the next restart and then reverts.

That is the right behaviour for settings that express an opinion — no new-tab page, no bookmarks toolbar, never translate these languages. It is the wrong place for anything a user may reasonably want to adjust later, and for state the application maintains itself: toolbar layout, window geometry, last-used directories. Those belong in `prefs.js`, seeded once, which is deliberately outside this role's scope because it cannot be made idempotent.


## Why not enterprise policies

Firefox also reads `/etc/firefox/policies/policies.json`, which can set preferences system-wide and, unlike `user.js`, can install extensions. It suits a fleet.

It is a poor fit for a single workstation for two reasons. Policy files do **not** merge: a file in `/etc/firefox/policies/` shadows the vendor one entirely, and packages do ship them — Estonia's `web-eid-firefox`, for instance, writes `distribution/policies.json` from its postinst to install its extension, because Firefox 74 dropped sideloading. Adopting the `/etc` path silently takes over that responsibility. Second, policies apply to every user on the machine, while these preferences are one person's taste.
