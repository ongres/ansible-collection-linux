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
| `linstor_controller` | `false` | Run the controller here. **Exactly one** node should. |
| `linstor_controller_address` | `""` | `host:port` satellites and clients reach the controller at. Required on a satellite-only node. |
| `linstor_drbd_packages` | *(see [defaults](../../roles/linstor/defaults/main.yml))* | The kernel half: DKMS module plus matching utils. |
| `linstor_satellite_packages` | *(see [defaults](../../roles/linstor/defaults/main.yml))* | |
| `linstor_controller_packages` | *(see [defaults](../../roles/linstor/defaults/main.yml))* | Controller, client and the Python API. |
| `linstor_drbd_module` | `drbd` | |
| `linstor_drbd_min_version` | `"9.0"` | Asserted against the **running** module. |
| `linstor_drbd_module_persist` | `true` | Write `/etc/modules-load.d/drbd.conf`, so the module survives a reboot. |
| `linstor_drbd_modules_load_file` | `/etc/modules-load.d/drbd.conf` | |
| `linstor_satellite_service` | `linstor-satellite` | |
| `linstor_controller_service` | `linstor-controller` | |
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
| `linstor_resource_groups` | `[{name, storage_pool, place_count}]` |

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

A storage pool is created **on** a satellite, so a declared node that is `OFFLINE` is **deferred
and reported** rather than attempted — attempting produces a failure that reads like a
configuration error when it is only a host being down, and silently skipping produces a member that
will never hold a replica with nothing to say so.

## What it does not do

- **It does not make the controller highly available.** A single `linstor-controller` is itself
  unreplicated; LINBIT's HA setup (drbd-reactor plus a replicated controller database) is a
  separate build. Incus errors out if the satellite it wants is not `ONLINE`, so this is a real
  dependency, not a formality.
- **It does not create the Incus storage pool** that consumes this. That is `driver: linstor` on
  the Incus side.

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
