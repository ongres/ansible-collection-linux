# firmware_upgrade

Updates firmware through [`fwupdmgr`](https://fwupd.org/) and the Linux Vendor Firmware Service, with the option to hold individual devices at a chosen version.

> **Note:** Laptops require a charger attached for firmware updates.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `firmware_upgrade_apply` | `true` | Install what is found; `false` refreshes metadata and reports the plan without touching anything |
| `firmware_upgrade_pins` | `{}` | Devices to hold at an exact version, `device -> version` |

The role always reports what it intends to do per device before doing it, so `firmware_upgrade_apply: false` is a genuine dry run.


## Pinning a device

Not every firmware release is one you want. A BIOS with field reports of bricking is worth sitting out for a few months, while the other devices on the same machine — a fingerprint reader, a Secure Boot revocation list — should keep updating normally. A pin expresses exactly that:

```yaml
firmware_upgrade_pins:
  "9c13b7f1-d618-5d68-be61-6b17881014a7": "0.0.3.5"
```

**The key** is a device GUID or a device ID. Prefer the GUID: device IDs are per-machine hashes, whereas a GUID identifies the model, so a GUID-keyed pin protects every identical machine that shares the inventory.

**The value** is the version string exactly as fwupd reports it, which is often not the vendor's marketing number. Framework's "BIOS 3.05" is `0.0.3.5` to fwupd, because the device declares `VersionFormat: quad` and the underlying number is `0x0305`. Read both off the machine rather than guessing:

```bash
fwupdmgr get-devices --json | \
  python3 -c 'import json,sys; [print(d.get("Name"), d.get("Guid"), d.get("Version")) for d in json.load(sys.stdin)["Devices"]]'
```

A pinned device already at its version is left alone. One *below* it is moved to exactly that version with `fwupdmgr install <device> <version>` and no further — so a pin also works as "take this specific update, and nothing newer".


## How updates are applied

With no pins configured every device with a pending update is taken to its latest version, which is the role's historical behaviour. The work is done one device at a time rather than through a blanket `fwupdmgr update`, because a blanket update would carry pinned devices straight past their pin.

Every invocation passes `--assume-yes --no-reboot-check`. The second flag matters more than it looks: `--assume-yes` alone answers *yes* to the "restart now?" prompt that follows an update needing a reboot, so a routine playbook run could reboot the machine underneath you. Firmware that needs a reboot is staged and applied on the next boot you choose.
