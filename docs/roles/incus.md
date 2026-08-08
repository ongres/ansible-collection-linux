# incus

Installs [Incus](https://linuxcontainers.org/incus/) from the [Zabbly APT repository](https://github.com/zabbly/incus) (LTS 6.0 channel) and initializes it with a preseed configuration. Repository setup is handled internally via the `apt_repo` role.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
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
| `incus_https_enabled` | `false` | Expose the remote API over HTTPS on port 8443 |
| `incus_metrics_enabled` | `false` | Expose the Prometheus/OpenMetrics endpoint on a dedicated listener, with authentication disabled (loopback default; for a local scraping agent) |
| `incus_metrics_address` | `"127.0.0.1:8444"` | Address of the metrics listener; bind beyond loopback only with metrics certificates, which this role does not manage |

Initialization is idempotent: the preseed only runs if no storage pool exists yet.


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


## Storage

To use an existing ZFS pool as the Incus storage backend:

```yaml
incus_storage_driver: zfs
incus_storage_source: tank
```

For simple directory-based storage (default), no extra configuration is needed.
