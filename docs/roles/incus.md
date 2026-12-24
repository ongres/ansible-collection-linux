# incus

Installs [Incus](https://linuxcontainers.org/incus/) and initializes it with a preseed configuration.

Two variables decide where the package comes from. `incus_package_source` says **whether** the
[Zabbly APT repository](https://github.com/zabbly/incus) is used: `auto` (default) installs the
distribution's own `incus` package when the release has one — the 6.0 LTS series on Debian 13 and
Ubuntu 24.04/26.04 — and adds Zabbly only when it does not; `distro` never adds a repository; `zabbly`
always does. `incus_zabbly_channel` says **which** Zabbly series, and naming one is an explicit request
for that series, so it selects Zabbly even where the distribution has its own package.

Zabbly publishes **one repository per series**, and their release coverage differs, so the series is
a per-host choice rather than something the role can infer:

| `incus_zabbly_channel` | Series | Publishes for |
|---|---|---|
| `""` (default) | whatever `incus_package_source` decides; `lts-6.0` when that is Zabbly | every supported release |
| `lts-6.0` | 6.0 LTS | Ubuntu `jammy`/`noble`, Debian `bookworm`/`trixie` — **not** Ubuntu 26.04 |
| `lts-7.0` | 7.0 LTS | Ubuntu `noble`/`resolute`, amd64 + arm64 |
| `stable` | rolling feature branch | current releases |

Check the suite exists before setting one, or `apt update` fails on a 404:

```bash
curl -sI https://pkgs.zabbly.com/incus/lts-7.0/dists/resolute/Release
```

The package state follows from the channel: naming one means tracking that series, so the packages
are installed `latest`; with no channel they are `present` and apt owns the version. Override with
`incus_package_state` if you need to pin.

> **Incus schema upgrades are one way.** Moving a host from 6.0 to 7.0 migrates the database on first
> start and reinstalling the older package does not undo it. Recovery is restore-or-rebuild.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `incus_package_source` | `auto` | `auto`, `distro` or `zabbly` — see above |
| `incus_zabbly_channel` | `""` | Zabbly series (`lts-6.0`, `lts-7.0`, `stable`); naming one selects Zabbly. Empty defers to `incus_package_source` |
| `incus_packages` | `["incus"]` | Packages to install |
| `incus_admin_users` | `[]` | Users to add to the `incus-admin` group (grants full daemon access) |
| `incus_storage_pool_name` | `"default"` | Name of the storage pool to create |
| `incus_storage_driver` | `"dir"` | Storage driver (`dir`, `zfs`, `btrfs`, `lvm`, etc.) |
| `incus_storage_source` | `""` | Driver-specific source (e.g. existing ZFS pool name) |
| `incus_network_mode` | `"managed"` | `"managed"` (Incus creates a bridge) or `"external"` (use existing bridge) |
| `incus_network_name` | `"incusbr0"` | Managed mode: name of the bridge Incus creates |
| `incus_network_ipv4_address` | `"auto"` | Managed mode: IPv4 address/subnet (`"auto"`, `"none"`, or CIDR) |
| `incus_network_ipv4_nat` | `"true"` | Managed mode: enable IPv4 NAT |
| `incus_network_ipv6_address` | `"none"` | Managed mode: IPv6 address/subnet |
| `incus_network_external_bridge` | `"br0"` | External mode: name of the pre-existing bridge |
| `incus_https_enabled` | `false` | Expose the remote API over HTTPS on port 8443 (ignored when clustering, which binds the API itself) |
| `incus_metrics_enabled` | `false` | Expose the Prometheus/OpenMetrics endpoint on a dedicated listener, with authentication disabled (loopback default; for a local scraping agent) |
| `incus_metrics_address` | `"127.0.0.1:8444"` | Address of the metrics listener; bind beyond loopback only with metrics certificates, which this role does not manage |

| `incus_config` | `{}` | Arbitrary [daemon config](https://linuxcontainers.org/incus/docs/main/server_config/) keys, applied idempotently as `incus config set` (e.g. `core.metrics_address: ":8444"`). Member-specific keys apply to **this** host |
| `incus_service_wait_for_dns` | `false` | Order `incus.service` after `tailscaled` and wait for the cluster/API DNS name to resolve before start (only needed when the address is a Tailscale MagicDNS name) |
| `incus_service_dns_wait_name` | host of `incus_cluster_address` | Name the startup helper waits to resolve (`:port` stripped) |
| `incus_service_dns_wait_timeout` | `60` | Upper bound (seconds) on the resolve-wait before incusd starts anyway |
| `incus_cluster_enabled` | `false` | Bootstrap this host as the **first member** of a new Incus cluster |
| `incus_cluster_server_name` | `"{{ inventory_hostname }}"` | This member's name in the cluster |
| `incus_cluster_address` | `""` | `address:port` the member listens on for cluster + API traffic (must be reachable by other members); required when clustering. Read only by the preseed, so it is **inert on an initialised daemon** — which is why the role now compares it against the live `core.https_address` and refuses to run when they disagree. Prefer stating it literally over deriving it from `ansible_host`: that makes the value depend on which inventories the run was given, and a degraded value errors nowhere while still feeding `incus_service_dns_wait_name` and the next member's join |
| `incus_cluster_join` | `false` | Join an **existing** cluster instead of bootstrapping a new one (set on every member except the seed; `incus_cluster_enabled` must also be true) |
| `incus_cluster_join_address` | `""` | `address:port` of an existing cluster member to join; required when joining |
| `incus_cluster_join_token` | `""` | One-time join token from `incus cluster add <name>`; required when joining (secret) |
| `incus_cluster_member_roles` | `[]` | This member's user-assignable roles (`database-client`, `event-hub`, `ovn-chassis`), declared exactly: missing ones added, undeclared ones removed. `database-client` keeps the member out of the database — never a voter or stand-by. |
| `incus_profiles` | `[]` | Flavor profiles applied idempotently — list of `{name, project?, description?, config?, devices?}`. `project` is part of a profile's identity; a profile can only name a network that lives in its own project |
| `incus_projects` | `[]` | Projects applied idempotently — list of `{name, description?, config?}` (config mirrors `incus project show`) |
| `incus_ovn_routes_monitor` | `true` | Install a systemd timer that re-checks the declared OVN routes between role runs, repairs a missing one, and publishes node_exporter textfile metrics (`incus_ovn_route_present`, `incus_ovn_route_repairs_total`, `incus_ovn_route_check_success`, `incus_ovn_route_check_timestamp_seconds`). Needs the textfile collector enabled |

> **A host route is declared with its prefix and listed without it.** `ovn-nbctl lr-route-list`
> prints a `/32` (or `/128`) route as a bare address, so the presence test matches both
> spellings. Before 2.22.0 it matched only the declared one, which meant a declared `/32` was
> found "missing" on every run, "repaired" by an idempotent `--may-exist` add that changed
> nothing, and counted — 322 phantom repairs on one host in a day, with
> `incus_ovn_route_present` pinned at 0 for routes that were present throughout. Alert on the
> repair counter increasing and this is exactly the shape of fault that pages forever.
> Covered by `roles/incus/tests/ovn-routes/`.

> **The route checker runs on EVERY member from 2.23.0**, while the reconciliation still runs on
> one. Those are different verbs: the routes live in the shared northbound database so exactly one
> member may write them, but a checker installed only on that member shares its fate with what it
> watches — the one failure it can never report is "that member is gone". The task file split into
> `ovn_routes.yml` (write, gated on `incus_ovn_manage_networks`) and `ovn_route_monitor.yml`
> (watch, gated on `incus_ovn_routes_monitor` and a non-empty declaration), with the shared
> read-only lookup in `ovn_lr_map.yml`.
>
> **The declaration has to reach every member**: `incus_ovn_networks` must be declared in a GROUP,
> not on the managing host, or the others are skipped here. It cannot be derived — Incus exposes no
> config key for logical-router static routes, and reading them back out of the database being
> checked would make the comparison tautological.
>
> `incus_ovn_gateway_priority_repair` defaults to `incus_ovn_manage_networks`: every member reports
> priority drift, one member fixes it. A priority is a set rather than an add, and the rule that a
> member with no entry must not have one recreated only holds while one writer owns it.
>
> Both checkers report with `logger`, so their messages are found with **`journalctl -t
> incus-ovn-route-check`** (by tag), not `journalctl -u incus-ovn-route-check.service` — the lines
> are attributed to the logger process rather than the unit, and filtering by unit can miss them
> entirely. Easy to read as "the code never ran".
>
> An **empty** routes state file now reports `incus_ovn_route_check_success 0` with a syslog line.
> It used to pass a readability test and report 1 over zero routes — green, uninformative, and
> indistinguishable from a healthy rack.
| `incus_ovn_routes_check_interval` | `10min` | How often that timer runs |
| `incus_ovn_routes_textfile_dir` | `/var/lib/prometheus/node-exporter` | Where the metrics are written; must match `--collector.textfile.directory` |
| `incus_ovn_host_routes` | `true` | Install a systemd service (at boot) and timer that give **this host** a kernel route into each OVN network's subnet. Runs on EVERY member, unlike `incus_ovn_networks[].routes`, because a kernel route is per-host. Declares nothing: the checker asks `incus network list` for the OVN networks, their subnets and their uplink addresses, so it works on a joining member (which declares no cluster-wide state) and the route follows an OVN rebuild. Metrics: `incus_ovn_host_route_present`, `..._repairs_total`, `..._check_success`, `..._check_timestamp_seconds` |
| `incus_ovn_host_routes_state_file` | `/var/lib/incus-ovn-host-routes.count` | Holds the repair counter, so it survives a reboot |
| `incus_inotify_monitor` | `true` | Install a systemd timer publishing per-uid inotify instance usage against `fs.inotify.max_user_instances`. The limit is charged per HOST uid and unprivileged instances share one idmap base, so every Kubernetes node and CI job pod on a member draws on one pool; exhausting it presents as containerd's CRI plugin failing with `too many open files` and a node that never joins. A monitor only — nothing is repaired. Metrics: `incus_inotify_instances_max`, `..._used{uid}`, `..._used_max`, `incus_inotify_uids`, `..._check_success`, `..._check_timestamp_seconds`. Needs the textfile collector enabled |
| `incus_inotify_check_interval` | `10min` | How often that timer runs |
| `incus_inotify_top_uids` | `5` | How many uids get a `..._used{uid}` series. The uid set on a container host churns as instances come and go, so it is capped; alert on `..._used_max`, which does not depend on this |
| `incus_inotify_max_file` | `/proc/sys/fs/inotify/max_user_instances` | Where the ceiling is read from; a variable so the offline tests can point it at a fixture |
| `incus_fs_check_monitor` | `true` | Install a systemd timer publishing every ext4 mount that has shut itself down or recorded an error. ext4 that cannot write its journal (a LINSTOR volume whose DRBD lost quorum, a failing disk) refuses every write while its options still say `rw` plus `emergency_ro`, so `node_filesystem_readonly` stays 0. A monitor only — recovery is an unmount and an e2fsck. Metrics: `incus_fs_unhealthy{device,mountpoint,reason}` (only for affected mounts; `reason` is `emergency_ro` or `errors`), `incus_fs_unhealthy_mounts`, `incus_fs_mounts_checked`, `..._check_success`, `..._check_timestamp_seconds`. Needs the textfile collector enabled |
| `incus_fs_check_interval` | `1min` | How often that timer runs |
| `incus_fs_check_mounts_file`, `incus_fs_check_ext4_sysfs` | `/proc/self/mounts`, `/sys/fs/ext4` | Where the mount table and the per-filesystem `errors_count` are read from; variables so the offline tests can point them at fixtures |
| `incus_fs_check_full_ratio` | `0.9` | The same timer publishes `incus_fs_full{device,mountpoint,fstype}` (the used fraction) for every filesystem at or above this: a mount of one of `incus_fs_check_full_fstypes`, measured with `df` **as root** (node_exporter runs unprivileged and is refused the Incus custom volumes), and every ZFS dataset with a quota or refquota, against it. Only those over the line get a series; `incus_fs_full_count` counts them. It also publishes `incus_zpool_used_ratio{pool}` for every ZFS pool, always — a dataset without a quota only reflects the pool's free space — and `drbd_resource_suspended{resource,reason}` for each DRBD resource whose I/O is suspended (`reason` from `drbdsetup status --json`, e.g. `quorum`), with `drbd_resources_suspended` as the count. `drbd_replica_lost{resource,state}` is a resource whose copy on this host is not up to date (a disk detached after an I/O error reads `Diskless`; a host diskless by design is not counted), with `drbd_replicas_lost` as the count |
| `incus_fs_check_full_fstypes` | `[ext2, ext3, ext4, xfs, btrfs, vfat, f2fs]` | The block filesystems judged with `df` |
| `incus_fs_check_command_timeout` | `20` | Seconds each of `df`, `zpool`, `zfs` and `drbdsetup` may take; one that fails or outlives it makes the run report `incus_fs_check_success 0` (a stuck mount or a ZFS pool that does not commit should fail the check, not silence it). A tool that is not installed is skipped |
| `incus_fs_check_df`, `incus_fs_check_zpool`, `incus_fs_check_zfs`, `incus_fs_check_drbdsetup` | `df`, `zpool`, `zfs`, `drbdsetup` | The commands, so the offline tests can substitute stubs |
| `incus_storage_pool_config` | `{}` | **Cluster-wide** configuration keys on the pool, e.g. `volume.zfs.delegate: "true"`. Declare on ONE member. `volume.*` keys are defaults for NEW volumes and do not retrofit existing ones; member-local keys (`source`, `size`) are refused |
| `incus_storage_pools` | `[]` | **Additional** pools beyond the preseed's one — list of `{name, driver, config?}`. Applied idempotently against the live daemon, because the preseed only ever runs on a storage-less one. Intended for REMOTE drivers (`linstor`, `ceph`), which have no member-local `source`; those keys are refused |
| `incus_storage_pools_manage` | `false` | Whether THIS member applies them. Cluster-wide, so exactly one should |
| `incus_remote_storage_drivers` | *(see [defaults](../../roles/incus/defaults/main.yml))* | Drivers whose volumes are CLUSTER-WIDE rather than member-local. Decides, per volume, whether `--target` is used at all |
| `incus_storage_volumes_manage` | follows `incus_storage_pools_manage` | Whether this member writes volumes on a REMOTE pool. Member-local volumes are unaffected — every member manages its own |
| `incus_storage_volumes` | `[]` | Custom storage volumes applied idempotently — list of `{name, pool?, project?, type?, description?, config?}` (see [Shared volumes](#shared-volumes)) |
| `incus_trusted_certificates` | `[]` | Client certs added to the trust store idempotently — list of `{name, certificate, projects?, restricted?, type?}` |
| `incus_ovn_enabled` | `false` | Install OVN/OVS, point Incus at the OVN northbound DB, and (optionally) create OVN networks |
| `incus_ovn_host_packages` | `["ovn-host", "openvswitch-switch"]` | OVN/OVS packages installed on every member |
| `incus_ovn_central_packages` | `["ovn-central"]` | Packages installed on OVN central nodes |
| `incus_ovn_central` | `false` | Is this host an OVN central (RAFT NB/SB DB + northd) node? OVN RAFT has no non-voting servers, so a host that must never lead the databases is not a central. Turning it off on a host that runs one makes it LEAVE both clusters (waiting for the departure to commit) before ovn-central is stopped and disabled — a plain stop would leave a dead voter behind. |
| `incus_ovn_local_address` | `""` | This host's address for OVN DB binding + Geneve encapsulation |
| `incus_ovn_central_addresses` | `[]` | Addresses of all OVN central nodes (first = RAFT bootstrap) |
| `incus_ovn_db_local_only` | `false` | **Single-central only.** Bind the OVN databases to their unix sockets only (nothing on 6641/6642) |
| `incus_ovn_encap_address` | `""` | Geneve tunnel endpoint for this host, when it should differ from `incus_ovn_local_address` (empty = same) |
| `incus_ovn_northbound_connection` | `""` | Override the derived NB connection string (default `tcp:<addr>:6641,…`) |
| `incus_ovn_southbound_connection` | `""` | Override the derived SB connection string (default `tcp:<addr>:6642,…` or local socket) |
| `incus_ovn_manage_networks` | `false` | Create the uplink + OVN networks (enable on **one** designated node) |
| `incus_ovn_uplink_name` | `""` | Name of the physical uplink network to create |
| `incus_ovn_uplink_members` | `[]` | Per-member uplink parent NICs — list of `{name, parent}` |
| `incus_ovn_uplink_config` | `{}` | Cluster-wide uplink config (`ipv4.gateway`, `ipv4.ovn.ranges`, `dns.nameservers`, …) |
| `incus_ovn_networks[].project` | `default` | Which project owns the network. Putting it outside `default` is how a restricted client certificate (scoped to projects, with no per-network grant) can manage that network's load balancer. The project's `features.networks` must be true, and Incus refuses to enable that on a non-empty project |
| `incus_ovn_networks` | `[]` | OVN overlay networks to create — list of `{name, config?, routes?, gateway_priority?}` |
| `incus_ovn_networks[].gateway_priority` | *(unset)* | Map of member name → HA chassis priority (0–32767) for the network's gateway chassis group — see [Gateway chassis priority](#gateway-chassis-priority) |
| `incus_ovn_gateway_priority_state_file` | `/var/lib/incus-ovn-gateway-priority.tsv` | The declared priorities as the route checker reads them |
| `incus_placement_enabled` | `false` | Load a Starlark instance-placement scriptlet (cluster scheduler) |
| `incus_placement_scriptlet` | `""` | Inline scriptlet override; empty = render the role's `placement.star.j2` |
| `incus_placement_min_free_ram_mb` | `1024` | Threshold used by the bundled scriptlet: skip members with less free RAM |
| `incus_placement_pool_budget_gb` | `0` | Disk-gate budget (usable pool GiB for instance root disks); `0` disables the disk gate |
| `incus_placement_spread_key` | `user.placement-group` | Anti-affinity: instances carrying this config key are spread across members by its value, ahead of free RAM |
| `incus_placement_targeted_only_members` | `[]` | Members the scriptlet never chooses for a floating instance. Incus runs it for targeted placements too, with the target as the only candidate, so these still run everything explicitly targeted at them and receive nothing that floats — e.g. a satellite that must not get a control-plane replica |
| `incus_placement_min_free_disk_mb` | `10240` | Disk headroom the bundled scriptlet keeps unreserved under the budget |

Initialization is idempotent: the preseed only runs if no storage pool exists yet. Profiles and the
placement scriptlet are reconciled on every run and report no change when already correct.

Because init is skipped once a pool exists, a daemon first initialized *before* `incus_storage_source`
was set would keep the wrong backing (e.g. an auto-created loop file instead of the intended ZFS
dataset) indefinitely. When `incus_storage_source` is set the role therefore **asserts** the existing
pool's member `source` matches it and fails loudly on mismatch, rather than silently accepting a
mis-backed pool. Fixing a mismatch requires recreating the pool (delete + the two-step
`incus storage create <pool> <driver> source=<src> --target <member>` / `incus storage create <pool>
<driver>`), since Incus cannot repoint a pool's source in place.


## Networking modes

**Managed** (default) — Incus creates and manages its own bridge with NAT:

```yaml
incus_network_mode: managed
incus_network_ipv4_address: "auto"
incus_network_ipv4_nat: "true"
```

**External bridge** — VMs attach to a pre-existing bridge (e.g. created by netplan), getting IPs directly from the LAN:

```yaml
incus_network_mode: external
incus_network_external_bridge: br0
```

The external bridge must be configured before running this role (e.g. via netplan).

**OVN** — a virtual L2/L3 overlay (Geneve) so instances on any cluster member share a network
independent of physical wiring. See the [OVN networking](#ovn-networking) section below. Managed and
external bridges give per-member connectivity; OVN gives cluster-wide flat networking.


## Storage

To use an existing ZFS pool as the Incus storage backend:

```yaml
incus_storage_driver: zfs
incus_storage_source: tank
```

For simple directory-based storage (default), no extra configuration is needed.


### Shared volumes

`incus_storage_volumes` creates **custom** volumes on a pool. A volume with content type
`filesystem` (the default) can be attached to **several instances at once**, with no opt-in flag,
which makes it the way to give every instance on a member the same directory:

```yaml
incus_storage_volumes:
  - name: shared-cache
    project: capn
    type: filesystem
    config:
      size: 64GiB          # a quota, thin on ZFS

incus_profiles:
  - name: k8s-node-large
    devices:
      shared-cache:
        type: disk
        pool: default
        source: shared-cache
        path: /var/lib/shared-cache
```

Containers get a bind mount; **VMs get it over virtiofs**, so every write goes through one
host-side `virtiofsd` against one directory. That makes the data genuinely coherent between VMs
rather than merely concurrent — unlike a block volume, which two guests cannot safely mount at
once.

Two limits are worth knowing before relying on it:

- **File locks do not cross VMs.** virtiofsd implements no remote locking (there is no such
  option in 1.13), so `flock` and POSIX `fcntl` locks are scoped to each guest kernel. Two VMs
  will both believe they hold the same lock. Data written to *separate* paths is safe; a
  lock-protected shared database (a container image store, an sqlite file) is not.
- **The device must be present at instance creation.** Hot-attaching one to a running VM wedges
  its `incus-agent`. Note also that `incus storage volume show … used_by` lists only instances with
  the volume attached *directly* — a volume reached through a profile does not show up there, so the
  profile is the only record of who consumes it.

On **non-x86_64**, Incus 6.0 does not give the guest a shareable memory backend, so virtiofsd
cannot map guest RAM and every virtiofs mount hangs. The instance needs `raw.qemu.conf` to supply
one — see the `raw.qemu.conf` note in `incus_profiles` usage and upstream commit `d416f3c62`,
which fixes this after the 6.0 LTS series.


### A volume on a remote pool is a different object

A custom volume on `zfs`/`lvm`/`dir`/`btrfs` belongs to ONE member — `ci-cache` on two members is
two volumes on two pools — so every create and every config write is scoped with `--target`. On a
remote driver the same declaration means something else entirely: the volume exists **once for the
whole cluster**, and `incus storage volume list` reports it with an **empty** `location`.

The role decides which it is **per volume**, from its pool's driver read off the daemon. It is not
something a volume declaration should have to repeat, and getting it wrong is not subtle in its
effects but is invisible in its cause: with member scoping applied to a cluster-wide volume, the
existence check matches nothing and every member races to create one — two failing the first run
and all three failing afterwards — while the comparison falls through to `{}` and the config PUT
fires for ever.

`incus_storage_volumes_manage` then designates the single writer for those, defaulting to whichever
member already writes cluster-wide pools.

**Config is merged, not replaced, and compared as a subset.** Incus puts keys into a volume's
config that no declaration mentions — `volatile.idmap.*` once an instance has attached a local
volume, `block.filesystem` and `block.mount_options` on a remote one. What this role owns is the
keys the declaration names; sending only those would strip the rest on every run, and comparing for
equality against them would report drift for ever.

### A second pool, and the startup trap that hides its driver

`incus_storage_pool_name` and friends describe the **one** pool the preseed creates at init.
Anything added to the preseed later never reaches an existing host: `install.yml` runs it only
inside `when: _incus_storage_check.stdout == ""`, a daemon with no storage pool. So additional
pools are declared separately and reconciled against the live daemon on every run:

```yaml
incus_storage_pools_manage: true          # on ONE member
incus_storage_pools:
  - name: pv
    driver: linstor
    config:
      linstor.resource_group: rackpv
```

In a cluster each pool is created **pending on every member** and then finalised cluster-wide; the
role does both steps. Member-local keys (`source`, `size`) are refused, as in
`incus_storage_pool_config` — a remote driver's backing store belongs to the external system.

**The trap, and it costs an afternoon if you meet it cold.** Incus evaluates each driver's
preconditions **once, at daemon start**, and advertises only those that pass — the `linstor` driver
looks for the `linstor` client and reads `/sys/module/drbd/version`; the `ceph` driver looks for
`ceph` and `rbd`. Install those tools while incusd is already running and `incus info` keeps
omitting the driver, so a pool create fails as though the build did not support it. It does: the
driver is compiled in (631 occurrences of `linstor` in the 7.0.1 binary) and simply has not been
re-evaluated.

The role asserts this before creating anything and says so, naming the restart. In a cluster,
restart one member at a time and keep a dqlite majority online while doing it.

## Clustering

Set `incus_cluster_enabled: true` to bootstrap the host as the **first member** (seed) of a new
Incus cluster. Cluster mode binds the HTTPS API to `incus_cluster_address`, so `incus_https_enabled`
is not needed (and is ignored) while clustering.

```yaml
# Seed (bootstrap) member:
incus_cluster_enabled: true
incus_cluster_server_name: eros
incus_cluster_address: "{{ ansible_host }}:8443"   # e.g. the Tailscale IP
incus_storage_driver: zfs
incus_storage_source: "zp0/incus"
```

In cluster mode the storage pool's `source` is member-specific, so the role emits it under the
preseed's `cluster.member_config` rather than the pool `config` (handled automatically).

**Joining more members.** Mint a one-time token on an existing member
(`incus cluster add <new-server-name>`), then run the role on the joiner with `incus_cluster_join:
true`. A joining member sends only the `cluster:` block (its `server_address`, the seed's
`cluster_address`, the token, and member-specific config); it does **not** re-declare the
cluster-wide pools/networks/profiles.

```yaml
# Joining member (e.g. yin):
incus_cluster_enabled: true
incus_cluster_join: true
incus_cluster_server_name: yin
incus_cluster_address: "{{ ansible_host }}:8443"        # this member's address
incus_cluster_join_address: "<seed-tailscale-ip>:8443"  # an existing member
incus_cluster_join_token: "{{ lookup(...) }}"           # from `incus cluster add yin`
incus_storage_driver: zfs
incus_storage_source: "zp0/incus"                        # this member's local source
```

> A single-member cluster works but has no redundancy. Scale **1 → 3 in one step** (a 2-member
> cluster has no quorum majority and is worse than one); three voting members are the minimum for
> quorum/HA.


## Service startup ordering (Tailscale MagicDNS)

When `incus_cluster_address` is a **Tailscale MagicDNS name** (e.g. `eros.tail44b5a.ts.net:8443`),
`incusd` binds `core.https_address`/`cluster.https_address` to that name. Nothing orders
`incus.service` after `tailscaled` by default (only `network-online.target`), so at boot `incusd` can
start before MagicDNS is up, fail to resolve the name, and **abort init** (`Failed to initialize
global database`). It only stays up because a long-running daemon bound the address earlier — making
any reboot/upgrade a latent brick.

Set `incus_service_wait_for_dns: true` to install a systemd drop-in
(`/etc/systemd/system/incus.service.d/10-tailscale-dns-wait.conf`) that orders `incus.service`
`After=tailscaled.service` plus a helper (`/usr/local/sbin/incus-wait-dns.sh`) run as `ExecStartPre`
that blocks — bounded by `incus_service_dns_wait_timeout` — until `incus_service_dns_wait_name`
resolves. The wait name defaults to the host portion of `incus_cluster_address`. Applying it only
`daemon-reload`s (the drop-in affects boot ordering, not the running daemon — no restart).

```yaml
incus_cluster_address: "{{ ansible_host }}:8443"   # a MagicDNS name
incus_service_wait_for_dns: true
```

> Alternatively, bind to the node's stable Tailscale **IP** to avoid DNS at boot entirely — at the
> cost of the member URL showing an IP instead of the name.


## Flavor profiles

`incus_profiles` declares profiles applied idempotently on every run (the `default` profile is
still created at init). Profiles stack at launch, e.g. `incus launch images:debian/13 c1 --profile
default --profile ct-small`. Fields mirror `incus profile show`:

```yaml
incus_profiles:
  - name: ct-small
    description: "Small container: 2 vCPU, 2 GiB RAM, 20 GiB disk"
    config:
      limits.cpu: "2"
      limits.memory: "2GiB"
    devices:
      root:
        type: disk
        path: /
        pool: "{{ incus_storage_pool_name }}"
        size: "20GiB"
```

Disk `size` is enforced strictly on ZFS/thick-LVM backends; on `dir`/thin backends it is advisory.


## Projects

`incus_projects` declares projects applied idempotently (the built-in `default` project is left
alone unless you list it). Use a dedicated project to isolate a workload class — e.g. Kubernetes
node VMs created by an external controller — from other instances on the same cluster. Fields mirror
`incus project show`:

```yaml
incus_projects:
  - name: capn
    description: "cluster-api-provider-incus (Kubernetes node VMs)"
    config:
      features.images: "true"
      features.profiles: "true"
```


## Trusted certificates

`incus_trusted_certificates` adds client certificates to the daemon trust store idempotently
(matched by name). Generate the key/cert pair out of band, keep the **private key in the secret
store**, and pass only the public certificate here. A `restricted` certificate scoped to a project
is the least-privilege way to grant an external controller API access:

```yaml
incus_trusted_certificates:
  - name: capn
    certificate: "{{ lookup(...) }}"   # PEM public cert; key stays in the secret store
    restricted: true
    projects: [capn]
```

Requires the remote API to be reachable — in cluster mode it is bound to `incus_cluster_address`
(e.g. the Tailscale IP), so the client must be able to reach that address.

A **metrics** certificate (`type: metrics`) is the read-only variant used by Prometheus: paired with
`core.metrics_address`, it grants access to `/1.0/metrics` and nothing else. Restrict it to the
projects whose instances should be visible — Incus filters the exported metrics by the certificate's
projects:

```yaml
incus_config:
  core.metrics_address: ":8444"          # core.metrics_authentication stays true (default)
incus_trusted_certificates:
  - name: metrics
    certificate: "{{ lookup(...) }}"
    type: metrics
    restricted: true
    projects: [default, capn]
```


## OVN networking

Set `incus_ovn_enabled: true` to give the cluster an OVN overlay: a virtual L2/L3 (Geneve
encapsulation) so instances on **any** member share a network independent of physical wiring — the
flat networking a multi-member Kubernetes cluster needs. The role installs OVN/Open vSwitch,
configures the `ovn-central` RAFT database (central nodes) and the `ovn-controller` encapsulation
(all members), and points Incus at the OVN northbound DB. It follows the Incus
[OVN setup guide](https://linuxcontainers.org/incus/docs/main/howto/network_ovn_setup/).

> **Validated on a three-member rack, 2026-09-11**, including the member-rejoin reboot gate on
> 2026-09-14. Central-node topology is driven by explicit vars, not inventory auto-discovery.

> **Secure the databases.** By default `ovn-central` is started with
> `--db-{nb,sb}-create-insecure-remote=yes`, which opens 6641/6642 in **plaintext** on
> `incus_ovn_local_address` — anything that can reach them can rewrite the virtual network.
>
> - **Single central:** set `incus_ovn_db_local_only: true`. The databases then bind only their
>   unix sockets and nothing listens on the network at all.
> - **Clustered central (RAFT):** local-only is *not* available, and the reason is easy to miss —
>   ovsdb clients are **leader-only** by default, so a unix-socket client on a follower fails with
>   `database connection failed ()` and has no second address to try. (Measured: OK on the leader,
>   FAIL on both followers.) Instead put `incus_ovn_local_address` on a trusted transport such as
>   Tailscale, and keep the data plane fast by setting **`incus_ovn_encap_address`** to the host's
>   LAN address: the databases and RAFT then ride the encrypted link while Geneve — which carries
>   every instance packet and wants the biggest MTU — stays on the physical LAN.

> **Two ordering rules in a cluster**, both learned the hard way:
> 1. `network.ovn.northbound_connection` is a **cluster-wide** Incus key. Setting it makes incusd
>    notify every peer, and each peer validates by connecting to its **own** OVS — so it fails until
>    every member has Open vSwitch (`failed to notify peer …: Failed to connect to OVS`). The role
>    therefore sets it only from the `incus_ovn_manage_networks` node, so **run that node last**.
> 2. For the same reason, install OVN on the other members before the designated one.

Per host (central node shown; on non-central members set `incus_ovn_central: false`):

```yaml
incus_ovn_enabled: true
incus_ovn_central: true                    # RAFT DB + northd on this node
incus_ovn_local_address: "{{ ansible_host }}"     # DB bind + RAFT (put on Tailscale)
incus_ovn_encap_address: "192.168.0.155"   # Geneve data plane (the fast LAN)
incus_ovn_central_addresses:               # all central nodes; first = RAFT bootstrap
  - "<eros-ip>"
  # - "<yin-ip>"      # add the other two for a 3-node HA central
  # - "<thanatos-ip>"
```

Uplink + overlay networks are a cluster-level, run-once operation — enable them on **one** node:

```yaml
incus_ovn_manage_networks: true
incus_ovn_uplink_name: UPLINK
incus_ovn_uplink_members:                  # member-specific parent NIC for the uplink
  - { name: eros, parent: eth0 }
  - { name: yin, parent: eth0 }
incus_ovn_uplink_config:
  ipv4.gateway: "10.0.0.1/24"
  ipv4.ovn.ranges: "10.0.0.100-10.0.0.200"
  dns.nameservers: "10.0.0.1"
incus_ovn_networks:
  - name: k8s
    config:
      ipv4.address: "10.100.0.1/24"
      ipv4.nat: "true"
```

The uplink is created pending on each member first, then finalized cluster-wide; overlay networks
attach to it. All creation steps are idempotent (skipped when the network already exists / is
`Created`).

The uplink's `parent` may be a bare NIC **or a native Linux bridge**, and the difference matters on a
host with one cable: Incus enslaves a bare NIC to an OVS bridge and refuses it outright if it has an
address (*"Cannot start network as uplink network interface … has one or more IP addresses
configured on it"*), whereas a native bridge gets a **veth pair** into Incus's OVS bridge and keeps
its own addressing. So `parent: br0` lets the uplink share the host's existing port.

### Gateway chassis priority

Each OVN network's external traffic (SNAT egress, and its uplink address) goes through **one**
member at a time: the highest-priority entry in the network's HA chassis group. Incus picks the
priorities itself, a stable-random value per member seeded by the network, and **writes it again
every time the network starts on that member**. So a priority set by hand with `ovn-nbctl` lasts
only until that member's next Incus restart or reboot.

`gateway_priority` declares them:

```yaml
incus_ovn_networks:
  - name: ovn0
    config:
      ipv4.address: 10.252.0.1/24
    gateway_priority: { eros: 20000, thanatos: 20000, yang: 20000 }
```

The role applies them on the managing member. The route checker timer (`incus_ovn_routes_monitor`)
puts them back after Incus overwrites one, logs it, and counts it in
`incus_ovn_gateway_priority_repairs_total`. `incus_ovn_gateway_priority_match` and
`incus_ovn_gateway_priority_observed` show the state before each repair. Between an Incus restart
and the next check (`incus_ovn_routes_check_interval`) the gateway can sit where Incus's draw put it.

- Members map to OVN chassis by the short hostname in the southbound `Chassis` table, resolved on
  every check, so a reinstalled host with a new OVS system-id is still found.
- Only entries Incus already made are corrected. A member whose network is stopped has no entry and
  is reported (`observed` = `-1`), not re-added.
- **Equal priorities are not a tie.** OVN then orders the chassis by name (the OVS system-id), and
  the one that sorts highest is active. Equal values are still the honest HA declaration, meaning
  no member is preferred, but which member is active follows from the system-ids.
- Same `ipv4.address` requirement as `routes`: that address is how the network's router, and so its
  chassis group (`incus-net<id>-lr` → `incus-net<id>`), is found.


## Instance placement scriptlet

Set `incus_placement_enabled: true` to install a Starlark
[placement scriptlet](https://linuxcontainers.org/incus/docs/main/explanation/clustering/#instance-placement-scriptlet)
into global config (`instances.placement.scriptlet`). It runs on the cluster leader for every new
instance, receiving the **expanded** instance request and each candidate member's live resources.

The bundled `placement.star.j2` places each instance on a member that:

1. **matches the instance architecture natively** (`request.architecture` vs `member.architecture`)
   — essential in a mixed amd64/arm64 cluster, and avoids slow cross-arch emulation;
2. **satisfies optional `user.*` hints** — e.g. `user.gpu=true` requires a member that actually
   reports a GPU (`get_cluster_member_resources(...).gpu.total > 0`);
3. **has room for the instance's memory need** (`get_instance_resources().memory_size`, derived
   from the flavor profile's `limits.memory`) **plus** `incus_placement_min_free_ram_mb` MiB of
   headroom;
4. **keeps the pool's reserved disk under budget** (opt-in). When `incus_placement_pool_budget_gb`
   is non-zero, the scriptlet sums the root-disk **size cap** of every instance already on a
   candidate member — across **all** projects (`get_instances(member, "")`, `""` = every project) —
   and skips the member unless the new instance's cap leaves `incus_placement_min_free_disk_mb` MiB
   free under the budget. It is a **reservation** model, not a live-free check: it bounds the worst
   case (all thin disks fully grown), which is what matters on a shared, thin-provisioned ZFS pool.
   Set the budget to the usable pool size **minus** non-instance consumers (OS datasets, image
   store) — not the raw pool size. `0` (default) disables the gate.

Among the survivors it picks the most-free-RAM member (lowest 1-min load as tiebreak) and `fail()`s
if none qualify — Kubernetes-style "don't oversubscribe the node" behavior. The scriptlet reads
requirements the caller passes down via the flavor profile (`limits.*`) and `user.*` keys, so
extend it by adding more hints. Replace it wholesale with `incus_placement_scriptlet`.

```yaml
incus_placement_enabled: true
incus_placement_min_free_ram_mb: 2048
incus_placement_pool_budget_gb: 600      # usable zp0/incus minus /nix, /home, image store; 0 = off
incus_placement_min_free_disk_mb: 10240
```
