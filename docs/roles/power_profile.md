# power_profile

Switches the system power profile automatically when the mains adapter is plugged in or unplugged, through [power-profiles-daemon](https://gitlab.freedesktop.org/upower/power-profiles-daemon).

This is policy the desktop does not provide. `power-profiles-daemon` deliberately exposes the profiles and leaves the choice to whoever is above it, and GNOME offers only a manual selector — so a laptop stays on whichever profile it was last set to, whether or not it is still on mains.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `power_profile_ac` | `performance` | Profile selected while on mains power |
| `power_profile_battery` | `balanced` | Profile selected while on battery |
| `power_profile_packages` | `[power-profiles-daemon]` | Package providing the daemon and `powerprofilesctl` |

```yaml
power_profile_ac: performance
power_profile_battery: power-saver
```

Valid values come from `powerprofilesctl list`. Most hardware offers `performance`, `balanced` and `power-saver`, but `performance` depends on platform support and is not always present; where the requested profile is missing the script falls back to `balanced` and says so, rather than leaving the machine on whatever it happened to have.


## How it is wired

Three pieces, in the order they act:

1. **A script** at `/usr/local/sbin/power-profile-auto` reads the power source and sets the profile, doing nothing if it already matches.
2. **A `oneshot` service** runs the script. It is enabled on `multi-user.target`, so the profile is also correct after a boot that started on battery — not only after a plug event.
3. **A udev rule** on `SUBSYSTEM=="power_supply"` re-runs the service on every mains transition.

The udev rule starts the unit through `TAG+="systemd"` and `ENV{SYSTEMD_WANTS}` rather than calling the script with `RUN+=`. udev expects `RUN+=` programs to be brief and non-blocking, and kills long ones; talking to a D-Bus daemon does not qualify. Handing the work to systemd also means it is logged and can be inspected with `systemctl status power-profile-auto`.


## Detecting mains power

The script considers only `power_supply` devices whose `type` is `Mains`.

A laptop presents several of them. The battery is one; on a USB-C machine there is typically a further device per connector, since any port may or may not be delivering power. Reading the first entry under `/sys/class/power_supply`, or matching on a name like `AC` or `ADP1`, gets a different answer depending on the machine and on which port a charger is in. Filtering by `type` and treating "any mains device online" as plugged in is what holds across hardware.


## What this does not cover

Sleep, screen blanking and dimming are session settings, not power profiles; they belong in [`desktop_settings`](desktop_settings.md) under the `org.gnome.settings-daemon.plugins.power` and `org.gnome.desktop.session` schemas. GNOME splits *sleep* timeouts by power source but not blanking or locking, so those take a single value for both.
