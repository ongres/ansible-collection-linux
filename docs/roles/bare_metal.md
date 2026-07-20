# bare_metal

Installs hardware tooling that only makes sense on physical machines — [smartmontools](https://www.smartmontools.org/) (`smartctl`/`smartd`), [lm-sensors](https://hwmon.wiki.kernel.org/lm_sensors) (`sensors`), [nvme-cli](https://github.com/linux-nvme/nvme-cli) (`nvme`), [memtester](https://pyropus.ca./software/memtester/) (online RAM testing), and [Memtest86+](https://memtest.org/) (boot-time RAM testing) — and enables the `smartd` SMART monitoring daemon. On virtualized guests (VMs and containers) the role skips itself automatically, so it is safe to include in plays targeting mixed physical + virtual fleets.


## VM/container detection

The role no-ops when `ansible_facts["virtualization_role"] == "guest"`, a gathered fact derived from the same signals as [`systemd-detect-virt`](https://www.freedesktop.org/software/systemd/man/latest/systemd-detect-virt.html): DMI vendor strings, the CPU hypervisor flag, and container markers. [Incus](https://linuxcontainers.org/incus/) VMs report `kvm` and Incus containers report `lxc`, both as `guest`.

Fact gathering must be enabled (`gather_facts: true`, the Ansible default) for detection to work. To force the role to run on a guest anyway (e.g. a VM with disk passthrough where SMART is meaningful), set `bare_metal_skip_if_virtual: false`.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `bare_metal_skip_if_virtual` | `true` | Skip the role entirely on virtualized guests |
| `bare_metal_packages_default` | `[smartmontools, lm-sensors, nvme-cli, memtester, memtest86+]` | Hardware tooling packages (opinionated defaults) |
| `bare_metal_packages_extra` | `[]` | Additional packages to install (user-defined) |
| `bare_metal_smartd_enabled` | `true` | Enable and start the `smartd` SMART monitoring daemon |

To extend the default package list without replacing it, use `bare_metal_packages_extra`:

```yaml
# group_vars/physical.yml
bare_metal_packages_extra:
  - ipmitool
  - ethtool
```


## smartd

`smartd` polls disk SMART attributes and logs degradation (reallocated sectors, pending sectors, temperature excursions) to the journal, using Ubuntu's default `DEVICESCAN` configuration. Set `bare_metal_smartd_enabled: false` to install the CLI tools without the daemon — the role will then stop and disable it.

> **Note:** Ubuntu's `smartmontools.service` unit carries `ConditionVirtualization=no`, so systemd refuses to run `smartd` on virtualized guests even if the packages are installed (the unit stays inactive with an unmet start condition). The role's VM guard therefore mainly avoids installing pointless packages on guests.


## Memory testing

The two memtest packages cover complementary scenarios:

- **`memtester`** tests RAM from the *running* system (no reboot): `sudo memtester 4G 1` locks and tests 4 GiB for one pass. Coverage is partial — it can only test memory it can allocate, not what the kernel and other processes hold.
- **`memtest86+`** tests (nearly) all RAM *offline*: installing it adds a "Memory test" entry to the GRUB boot menu. Select it at boot (remote servers need out-of-band console access, e.g. BMC/IPMI) for a thorough multi-pass test. Being installed in advance means it is ready the day a machine starts misbehaving.


## Verification

```bash
sudo smartctl -a /dev/nvme0     # SMART health for a specific device
sudo nvme smart-log /dev/nvme0  # NVMe-native health log
sensors                         # temperatures/fans (run sensors-detect once first)
systemctl status smartmontools  # smartd daemon state
```
