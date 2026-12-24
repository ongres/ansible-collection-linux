# `linstor`

DRBD 9 and LINSTOR on a storage node: replicated block storage under the hypervisor, not inside
Kubernetes.

## What it is for

Incus's [`linstor` storage driver](https://linuxcontainers.org/incus/docs/main/reference/storage_linstor/)
(6.11+) reports `Remote: true`, so a volume on such a pool is reachable from **any** cluster member.
That is the property that lets a stateful workload survive losing the host it was running on, and
the mount happens on the **host**, in the init namespace — so none of the user-namespace
restrictions that rule out an in-cluster CSI apply to it.

On a host with one disk, LINSTOR's ZFS provider is what makes this affordable: it carves zvols out
of an **existing** zpool. A Ceph OSD wants a raw device and a zpool cannot be shrunk to produce one,
so Ceph costs a reinstall per host and this costs none.

## The DRBD version contract, which is the part that surprises people

The kernel's **in-tree DRBD is 8.4.x** and always will be — DRBD 9 was never merged upstream. Incus
reads `/sys/module/drbd/version` and refuses anything below 9.0, so DRBD 9 has to come from
LINBIT's `drbd-dkms`, which installs under `/lib/modules/<kernel>/updates/dkms/` and outranks the
in-tree module.

Both therefore exist on disk at once, and "is DRBD installed" is not the question. This role reads
the version from `/sys/module`, **not** from `modinfo`: `modinfo` reports the file that would be
loaded next, `/sys` reports what *is* loaded, and on a host where DKMS has just replaced the module
without a reload they disagree — with the running one being what Incus reads.

`drbd-dkms` is `Architecture: all`, i.e. source compiled against the running kernel at install
time. A host needs its kernel headers present, and Secure Boot either disabled or a MOK enrolled.

## Requirements

- LINBIT's PPA. Use [`apt_repo`](apt_repo.md) with `apt_repos_enable: [linbit-drbd9]`, and run it
  **before** this role — a package cannot install from a repository that does not exist yet.
- A ZFS pool (or LVM volume group) for the satellite's storage pool to carve from.
- A trusted transport between the controller and its satellites: the controller port (3370) is
  plain TCP.

## Variables

| Variable | Default | Purpose |
|---|---|---|
| `linstor_satellite` | `true` | Run a satellite here. Every storage node does. |
| `linstor_controller` | `false` | Run the controller here as a plain enabled service. **Exactly one** node should — and **none** under HA, where drbd-reactor starts it. |
| `linstor_controller_candidate` | `linstor_controller` | Install the controller packages here. Every HA candidate needs them; the service is left alone. |
| `linstor_entities_manage` | `linstor_controller` | Write the declared entities from here. **Exactly one** host, or members race `linstor node create`. |
| *(neither of the two)* | | A node that is neither `linstor_controller` nor a candidate gets `linstor-controller` stopped and disabled if the package is there: it enables itself on install, and a second controller has an empty database of its own. |
| `linstor_controller_ha` | `false` | Hand the controller to drbd-reactor. Gated on the DRBD resource existing — see [Controller HA](#controller-ha). |
| `linstor_controller_vip` | `""` | `ADDR/PREFIX` for `ocf:heartbeat:IPaddr2`, so clients get one address instead of a list. Cannot be a Tailscale address. |
| `linstor_controller_address` | `""` | `host:port` clients reach the controller at — the VIP under HA. Required on a node that does not run the controller itself. |
| `linstor_version` | `""` | The linstor-server version every node runs, e.g. `1.35.2`. The controller refuses a satellite of any other, so set it on a cluster that will gain nodes: `linstor-common`, `-satellite` and `-controller` are installed at it (downgrading if need be) and held. Empty = the PPA's newest at install time. |
| `linstor_drbd_packages` | *(see [defaults](../../roles/linstor/defaults/main.yml))* | The kernel half: DKMS module plus matching utils. |
| `linstor_satellite_packages` | *(see [defaults](../../roles/linstor/defaults/main.yml))* | |
| `linstor_controller_packages` | *(see [defaults](../../roles/linstor/defaults/main.yml))* | Controller, client and the Python API. |
| `linstor_drbd_module` | `drbd` | |
| `linstor_drbd_min_version` | `"9.0"` | Asserted against the **running** module. |
| `linstor_drbd_module_persist` | `true` | Write `/etc/modules-load.d/drbd.conf`, so the module survives a reboot. |
| `linstor_drbd_modules_load_file` | `/etc/modules-load.d/drbd.conf` | |
| `linstor_drbd_read_ahead_kb` | `""` | Readahead of every DRBD device, in KiB. A udev rule sets it when a disk attaches, and `drbd-readahead.timer` every minute, because DRBD recomputes it when a peer connects or drops. Empty: neither, and the kernel's value, which on a ZFS zvol is 64 MiB. A file already open keeps the old value until its program restarts. |
| `linstor_drbd_udev_rules_file` | `/etc/udev/rules.d/99-ongres-drbd-readahead.rules` | |
| `linstor_satellite_service` | `linstor-satellite` | |
| `linstor_controller_service` | `linstor-controller` | |
| `linstor_controller_ha_service` | `drbd-reactor` | |
| `linstor_controller_ha_resource` | `linstor_db` | The DRBD resource holding the controller database. |
| `linstor_controller_ha_device` | derived | Its device node. Every HA task is gated on this existing. |
| `linstor_controller_ha_packages` | `[drbd-reactor]` | Declared rather than left to the setup script, which installs what it finds missing. |
| `linstor_controller_vip_packages` | `[resource-agents-base]` | Carries `ocf:heartbeat:IPaddr2`. Installed only when a VIP is declared. |
| `linstor_controller_ha_mount_unit` / `_reactor_conf` / `_client_conf` | *(see [defaults](../../roles/linstor/defaults/main.yml))* | The three files the role owns after the conversion. |
| `linstor_client_args` | derived | `--controllers=…` for the CLI, empty on the controller itself. |
| `linstor_min_name_length` | `3` | Asserted before creating anything; see below. |
| `linstor_api_retries` / `_delay` | `30` / `2` | The satellite may still be starting when the controller is first asked. |

## Declarative controller-side state

`linstor_nodes`, `linstor_storage_pools` and `linstor_resource_groups` are applied **from the
controller only** — a satellite never writes them, because three members racing to create the same
entities is a mistake worth designing out rather than detecting.

| Variable | Shape |
|---|---|
| `linstor_nodes` | `[{name, address, type}]` — `type` is `Satellite` (default), `Combined` (controller that also holds replicas), or `Auxiliary` |
| `linstor_storage_pools` | `[{node, name, provider, source}]` — `provider` defaults to `zfsthin`; `source` is an **existing** zpool or volume group |
| `linstor_resource_groups` | `[{name, storage_pool, place_count, properties}]` — `properties` is an optional map of LINSTOR property keys to values, set on the group with `resource-group set-property` |

Two things this had to learn the hard way, both measured on a running controller rather than
inferred, and both the kind of thing a plausible guess gets wrong:

- **`linstor -m --output-version v1 <x> list` returns a list containing a list** — an outer batch
  of API replies wrapping the entities — and an empty result is `[ [] ]`, not `[]`. The field names
  are the REST ones (`name`/`type`; `storage_pool_name`/`node_name`/`provider_kind`). python-linstor
  *also* carries a legacy `data_v0` shape using `stor_pool_name`, which is what a reasonable guess
  produces and is not what `v1` emits.
- **Identifiers shorter than three characters are refused**, with an error that says only that the
  name "is invalid" (`ab` rejected, `abc` accepted). The role asserts this up front, because the
  alternative is finding out halfway through a loop with some entities created and some not.

**A group's `properties`** reach every resource in it: its resource definitions inherit them, and
LINSTOR re-adjusts the running DRBD resources when one changes. That is how a DRBD option gets onto
volumes another tool creates in the group (Incus's `linstor` driver, for one). Only the declared
keys are compared, as strings against the group's `props` (so `30` and `"30"` are the same value),
and only the ones that differ are set: a run that changes nothing sets nothing. A key that is not
declared is never touched or deleted, since LINSTOR and other tools set properties of their own.
Check mode sets nothing and names what it would set.

```yaml
linstor_resource_groups:
  - name: rackpv
    storage_pool: rackpv
    place_count: 3
    properties:
      DrbdOptions/Resource/on-no-quorum: suspend-io   # pause writes without quorum, don't fail them
      DrbdOptions/Net/ping-timeout: 30                # 1/10 s
```

A storage pool is created **on** a satellite, so a declared node that is `OFFLINE` is **deferred
and reported** rather than attempted — attempting produces a failure that reads like a
configuration error when it is only a host being down, and silently skipping produces a member that
will never hold a replica with nothing to say so.

## What it does not do

- **It does not perform the HA conversion**, and that is deliberate — see "Controller HA" below.
  Creating the DRBD resource, making a filesystem on it and moving a live `/var/lib/linstor` onto
  it is a one-time, stateful migration; `linstor-controller-ha-setup` (ships with
  `linstor-controller`, LINSTOR 1.35.0+) is LINBIT's supported way to do it. This role owns the
  state that has to be *reproducible* afterwards, so a reinstalled host comes back promotable.
- **It does not create the Incus storage pool** that consumes this. That is `driver: linstor` on
  the Incus side.

## Controller HA

LINSTOR has **no multi-active controller mode**, and the Kubernetes CRD backend does not add one —
there is no leader election inside LINSTOR at all. "HA" here is active/**passive**, which is
LINBIT's documented design: the database on a replicated DRBD resource, `linstor-controller`
installed on every candidate and enabled on none, and drbd-reactor promoting exactly one.

Set `linstor_controller_ha: true` and `linstor_controller_candidate: true` on each candidate, then
run the conversion **once**, on the node currently holding the controller:

```bash
linstor-controller-ha-setup --storage-pool <pool> --nodes <a,b,c> --vip 10.0.0.100/24
```

then run the script it generates on every other candidate.

**Every HA task in this role is gated on the DRBD resource already existing.** Before the
conversion the role installs the packages and prints what to run; after it, the role owns
`/etc/systemd/system/var-lib-linstor.mount`, `/etc/drbd-reactor.d/linstor_db.toml` and
`/etc/linstor/linstor-client.conf`, and keeps `linstor-controller` disabled. That gate is what
lets one inventory describe both sides of the migration, and it is why turning the flag on cannot
take the controller down on a host where nothing would start it again.

**The VIP is not optional in practice.** `linstor_controller_vip` gives drbd-reactor an
`ocf:heartbeat:IPaddr2` address that follows the active controller. Without one, clients need the
list of candidates — which the `linstor` CLI accepts and **Incus does not**: its
`storage.linstor.controller_connection` is a single connection string, so every failover would
need it repointed on every host. It cannot be a Tailscale address: `IPaddr2` adds an address to an
interface, and `100.64.0.0/10` is issued per node by the coordination server and cannot be floated
by ARP.

**`linstor_controller` must be false on every member under HA**, and the role asserts it. The two
settings produce opposite systemd state for the same unit, so the winner would otherwise be
whichever task ran last.

**The three meanings that used to be one.** `linstor_controller` previously meant "install it
here", "run it here" and "write the declared entities from here" at once. With candidates those
come apart, so the first is `linstor_controller_candidate` and the third is
`linstor_entities_manage` — exactly one host may write, or three members race `linstor node
create`. Both default to `linstor_controller`, so a single-controller inventory needs no edit.

## Usage

```yaml
# group_vars — every member a satellite, one of them also the controller
linstor_satellite: true
linstor_controller: "{{ inventory_hostname == rack_linstor_controller }}"
linstor_controller_address: "{{ (rack_members | selectattr('name', 'equalto', rack_linstor_controller) | first).addr }}:3370"
```

```yaml
- import_playbook: ongres.linux.apt_repo      # must come first
- import_playbook: ongres.linux.linstor
```

## See also

- [`apt_repo`](apt_repo.md) — the `linbit-drbd9` catalog entry
- [`incus`](incus.md) — the consumer: a storage pool with `driver: linstor`
- [`zfs_pool`](zfs_pool.md) — the pool the satellite carves zvols from
