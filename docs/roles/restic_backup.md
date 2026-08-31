# restic_backup

Backs a machine's files up to a [restic](https://restic.net/) repository on a systemd timer. This is the client side of [`restic_rest_server`](restic_rest_server.md), though any repository restic supports works.

restic is installed from the Ubuntu archive. Each job becomes a `restic-backup-<name>.service` and `.timer` pair.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `restic_backup_jobs` | `{}` | Jobs, `name -> job dict` (see below) |
| `restic_backup_interval` | `hourly` | Default `OnCalendar` for jobs without their own |
| `restic_backup_config_dir` | `/etc/restic` | Directory holding per-job credentials (mode `0700`) |
| `restic_backup_timeout` | `6h` | Hard limit on a single run |
| `restic_backup_excludes_default` | *(caches, Trash, node_modules, .venv)* | Excludes for jobs that define none |
| `restic_backup_init` | `true` | Initialize a repository that does not exist yet |
| `restic_backup_forget` | `false` | Apply a retention policy after each backup |
| `restic_backup_forget_args` | `--keep-hourly 24 --keep-daily 14 --keep-weekly 8 --keep-monthly 12` | Retention policy |

Job keys: `repository` and `password` and `paths` are required; `rest_username`, `rest_password`, `excludes`, `exclude_caches`, `one_file_system`, `interval`, `probe` and `extra_args` are optional.

```yaml
restic_backup_jobs:
  home:
    repository: "rest:http://10.0.0.1:8000/noor/"
    rest_username: noor
    rest_password: "{{ vault_restic_rest_password }}"
    password: "{{ vault_restic_repo_password }}"
    paths:
      - /home
    interval: hourly
```


## Two different passwords

Confusing these is the most common way to lose a restic backup, so the role keeps them apart:

- **`password`** is the repository *encryption* password. restic encrypts everything client-side with it, which is what makes the backup unreadable to whoever holds the storage. **Losing it loses the backup** — there is no recovery path. Keep it in a vault *and* somewhere you will still have if the vault is gone.
- **`rest_username` / `rest_password`** are the REST server login, an access-control credential only. Rotating it costs nothing. It is passed through the environment rather than embedded in the repository URL, so it needs no URL-encoding and never appears in `ps` output.

Both land in `{{ restic_backup_config_dir }}/<job>.env` and `<job>.password`, mode `0400`, root-owned.


## Retention needs the server's cooperation

`restic_backup_forget` is **off** by default, because the natural target is a `rest-server` in append-only mode — the property that stops a compromised laptop from destroying its own backup history. An append-only server rejects deletes, so a client-side `restic forget --prune` fails by design.

Where the target is append-only, run retention on the server instead, against the repository on disk. Turn `restic_backup_forget` on only for a target that genuinely permits deletion.


## Behaviour on a laptop

Three settings exist because the expected client is a laptop rather than a server:

- **Unreachable repository skips silently.** The service carries an `ExecCondition` that probes the repository host's TCP port, derived automatically from a `rest:` URL (override with `probe`, disable with `probe: ""`). A machine away from the network records `Result=exec-condition` and stays *inactive* rather than failed — hourly failure mail nobody reads is how real failures get missed.
- **Runs cannot wedge forever.** `Type=oneshot` units have no start timeout by default, so a run stalled on a half-open connection would sit in `activating` indefinitely and every later tick would be skipped as already-running. `restic_backup_timeout` bounds it.
- **A cache directory is provided.** systemd services have no `$HOME`, so restic would find nowhere to cache repository metadata and would re-fetch all of it every run. The unit sets `CacheDirectory=` and `RESTIC_CACHE_DIR`.

Backups run at `Nice=10` and `IOSchedulingClass=idle`: an hourly job has all hour, and should never be why the machine feels slow.


## Relationship to ZFS replication

Where a host also replicates with [`sanoid_syncoid`](sanoid_syncoid.md), the two are complementary rather than redundant:

| | ZFS raw send | restic |
|---|---|---|
| Granularity | whole dataset | individual files |
| Restore needs | the source's ZFS passphrase | the repository password |
| Readable at storage | no, ciphertext under a key storage never has | yes, with the repository password |
| Good for | fast whole-machine recovery | "what was this file last Tuesday?" |
