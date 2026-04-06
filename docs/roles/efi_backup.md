# efi_backup

Keeps a backup copy of the [EFI System Partition](https://en.wikipedia.org/wiki/EFI_system_partition) (ESP) in sync with a secondary ESP using rsync and a systemd timer.


## Why this role exists

On systems with two boot drives (e.g. NVMe RAID1), the root and data filesystems are mirrored via md RAID, but the EFI System Partition **cannot be part of a RAID array**. The UEFI firmware expects a plain FAT32 partition at a known location on each drive. If the primary drive fails, the system cannot boot from the secondary drive unless its ESP contains a copy of the bootloader and kernel images.

The common solution is to maintain two separate ESPs — one per drive — and keep the secondary in sync with the primary. This role automates that sync.


## How it works

The role deploys two systemd units:

- **`sync-efi-backup.service`** — a oneshot service that runs `rsync -a --delete` from the primary ESP to the backup ESP. Can be triggered manually at any time with `systemctl start sync-efi-backup.service`.
- **`sync-efi-backup.timer`** — a timer that triggers the service automatically: once shortly after boot, and periodically thereafter (default: every 15 minutes).

A filesystem watcher (inotify / systemd `.path` unit) is **not used** because the ESP is a FAT32 partition, and [inotify does not support FAT32](https://man7.org/linux/man-pages/man7/inotify.7.html). The periodic timer is a reliable alternative.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `efi_backup_source` | `"/boot/efi/"` | Mount point of the primary ESP |
| `efi_backup_dest` | `"/boot/efibackup/"` | Mount point of the backup ESP |
| `efi_backup_on_boot_sec` | `"1min"` | Delay after boot before first sync |
| `efi_backup_on_unit_active_sec` | `"15min"` | Interval between periodic syncs |

Both mount points must already exist and be mounted (e.g. via `/etc/fstab`). The service unit uses `RequiresMountsFor=` to ensure both are available before running.


## Manual sync

To trigger an immediate sync outside the timer schedule:

```bash
sudo systemctl start sync-efi-backup.service
```

To check the timer status and next scheduled run:

```bash
systemctl list-timers sync-efi-backup.timer
```


## Typical setup

A dual-NVMe server with the autoinstall storage layout:

| Partition | Drive 1 | Drive 2 |
|-----------|---------|---------|
| ESP | `/dev/nvme0n1p1` mounted at `/boot/efi` | `/dev/nvme1n1p1` mounted at `/boot/efibackup` |
| Root | `/dev/nvme0n1p3` | `/dev/nvme1n1p3` | md RAID1 → `/` |
| Var | `/dev/nvme0n1p4` | `/dev/nvme1n1p4` | md RAID1 → `/var` |

If drive 1 fails, the UEFI firmware can boot from drive 2's ESP (select it in BIOS boot menu), and the md RAID arrays will run in degraded mode until the drive is replaced.
