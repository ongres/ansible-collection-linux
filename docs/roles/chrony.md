# chrony

Installs [chrony](https://chrony-project.org/) as the only time synchronization service and applies a slew-first configuration: the clock is always corrected gradually (slewed) during normal operation, and stepped only at startup when the offset is large. Competing time services ([systemd-timesyncd](https://www.freedesktop.org/software/systemd/man/latest/systemd-timesyncd.service.html), [ntpd](https://www.ntp.org/), [NTPsec](https://ntpsec.org/), [OpenNTPD](https://www.openntpd.org/)) are removed or disabled, so exactly one time service runs.


## Why this role exists

A clock that jumps (steps) while the system is running breaks timers, timeouts, TLS validation, logs, and anything that assumes monotonically well-behaved wall-clock time. chrony slews for normal offsets and steps only in tightly bounded cases you control via [`makestep`](https://chrony-project.org/doc/4.5/chrony.conf.html#makestep). It also handles intermittent networks and resume-from-suspend far better than ntpd, and is more capable than systemd-timesyncd (which is SNTP-only and tends to step on large offsets).

Running two time daemons at once causes them to fight over the clock, so the role removes the competing packages and disables any leftover service units.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `chrony_sources` | `["pool 2.pool.ntp.org iburst"]` | NTP sources, one `chrony.conf` directive per entry (`pool`/`server`/`peer` lines) |
| `chrony_makestep` | `"1.0 3"` | `makestep` threshold and limit: step only if off by >1 s, and only in the first 3 updates after start |
| `chrony_rtcsync` | `true` | Keep the hardware clock (RTC) disciplined by the system clock (`rtcsync`) |
| `chrony_rtc_in_utc` | `true` | Enforce RTC interpreted as UTC (`timedatectl set-local-rtc 0`) |
| `chrony_extra_config` | `""` | Extra `chrony.conf` lines appended verbatim |
| `chrony_remove_packages` | `[ntp, ntpsec, openntpd, systemd-timesyncd]` | Competing time synchronization packages to remove |
| `chrony_disable_services` | `[systemd-timesyncd.service, ntp.service, ntpsec.service, openntpd.service]` | Leftover service units to stop and disable when present |

The role templates the full `/etc/chrony/chrony.conf`, so only the sources in `chrony_sources` are active (Ubuntu's stock pools are replaced). The Debian drop-in directories (`/etc/chrony/conf.d`, `/etc/chrony/sources.d`) remain included for ad-hoc additions.

To use an internal NTP server instead of the public [NTP pool](https://www.ntppool.org/):

```yaml
chrony_sources:
  - server ntp.example.internal iburst
```


## How stepping is bounded

`makestep 1.0 3` allows a jump only at startup — when a large boot-time offset should be corrected fast — and never during normal running:

- Step **only** if the offset exceeds 1.0 seconds, **and**
- **only** during the first 3 clock updates after chronyd starts.

After those first updates, corrections are always slewed, regardless of offset size.


## Verification

```bash
timedatectl          # "NTP service: active", "System clock synchronized: yes"
chronyc tracking     # current offset, frequency, leap status
chronyc sources -v   # reachability and selection of each source
```
