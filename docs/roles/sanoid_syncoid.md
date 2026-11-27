# sanoid_syncoid

ZFS snapshot policies ([sanoid](https://github.com/jimsalterjrs/sanoid)) and push replication (syncoid) for any ZFS machine: storage servers, laptops, VMs.


## How it works

Sanoid policies are rendered into `/etc/sanoid/sanoid.conf` and driven by the package's own `sanoid.timer` (every 15 minutes). Each entry in `sanoid_syncoid_push_commands` becomes a `syncoid-<name>.service`/`.timer` systemd pair that pushes incremental snapshots over SSH to a receive host (see the `zfs_syncuser` role for the receiving side). Pushes run as root and use a dedicated SSH key, generated on first run — add its `.pub` to the target's syncuser.

The service uses `ExecCondition` to probe the target over SSH first: an unreachable target (laptop away from home) skips the run silently instead of failing. Timers are `Persistent=true`, so a missed window fires after wake-up.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `sanoid_syncoid_datasets` | `{}` | Sanoid policies: dataset → options dict (`hourly`, `daily`, `weekly`, `monthly`, `autosnap`, `autoprune`, `recursive`, …); booleans render as yes/no |
| `sanoid_syncoid_push_commands` | `{}` | Push commands: name → `{source, target, recursive, send_options, recv_options, interval}` |
| `sanoid_syncoid_push_interval` | `"hourly"` | Default timer `OnCalendar` for commands without their own `interval` |
| `sanoid_syncoid_push_args` | `"--no-sync-snap"` | Arguments prepended to every syncoid run |
| `sanoid_syncoid_ssh_key` | `"/root/.ssh/id_ed25519"` | SSH private key for pushes (ed25519, generated if missing) |
| `sanoid_syncoid_ssh_options` | *(see [defaults](../../roles/sanoid_syncoid/defaults/main.yml))* | SSH options for both the reachability probe and syncoid |

Removing a command from the dict does not remove its systemd units — clean up manually.


## Typical setup

Laptop pushing its encrypted home to the storage server (raw send: the server stores ciphertext, `recv_options: u` keeps the replica unmounted):

```yaml
sanoid_syncoid_datasets:
  "rpool/home": { hourly: 24, daily: 7, weekly: 4, monthly: 3, autosnap: true, autoprune: true }
sanoid_syncoid_push_commands:
  home-backup:
    source: rpool/home
    target: syncuser@storage-home:zp0/backups/laptop/home
    send_options: "w"
    recv_options: "u"
    interval: "*:0/15"
```


## The stream compressor must exist on both ends

syncoid compresses the replication stream with an external binary, named by `--compress`. It has to be installed on the **source and the target**: if either lacks it, syncoid prints

```
WARN: lz4 not available on target ... - sync will continue without compression.
```

and transfers uncompressed. That is a warning, not an error, so a long replication quietly runs slower than intended and nobody notices.

The role therefore installs `lz4` alongside `sanoid` on every host it touches, through `sanoid_syncoid_packages`. lz4 is the cheapest useful choice: fast enough that it does not become the bottleneck on a LAN, where gzip or xz would. Override the list to use a different compressor, and remember to do it on both sides of every pair.
