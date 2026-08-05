# node_exporter

Installs the [Prometheus node exporter](https://github.com/prometheus/node_exporter) from the
distribution's own `prometheus-node-exporter` package and serves host metrics on
`http://<host>:9100/metrics` — CPU, load, memory, filesystems, network, ZFS (ARC + per-pool I/O),
hwmon/thermal, systemd units. The package ships the systemd unit and runs the exporter as an
unprivileged system user, so the role only installs it, sets its command line, and ensures it is
enabled.

The exporter's command line is configured through a **systemd drop-in**
(`/etc/systemd/system/prometheus-node-exporter.service.d/override.conf`), not by editing
`/etc/default/prometheus-node-exporter`: that file is a dpkg conffile, and modifying it turns every
package upgrade into a conffile conflict. Drop-ins are parsed after the unit's own
`EnvironmentFile=`, so the drop-in's `ARGS` wins while the conffile stays pristine.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `node_exporter_packages` | `["prometheus-node-exporter"]` | Package(s) installed (distro build: Ubuntu 24.04 ships 1.7, 26.04 ships 1.10+) |
| `node_exporter_listen_address` | `":9100"` | `--web.listen-address`. Default binds every interface |
| `node_exporter_extra_args` | `[]` | Extra flags appended to the command line (collectors, textfile directory, …) |


## Notes

- **Bind address.** The default listens on all interfaces, which suits a host whose only reachable
  paths are already private (Tailscale + LAN, no port forwarding). Binding one address is stricter,
  but pins the exporter to a single path — and binding a *name* would make the service depend on
  name resolution at boot, the same failure mode `incus_service_wait_for_dns` exists to work around.
  Narrow it on hosts that are exposed more widely.
- **No firewalling is performed.** The exporter serves plain HTTP with no authentication; treat
  `:9100` as private-network-only.
- **ZFS.** The `zfs` collector is on by default and yields `node_zfs_*` (ARC, per-pool I/O). Pool
  *capacity* is not part of it — read that from `node_filesystem_*` on the mounted datasets, or feed
  `zpool list` output through the textfile collector.
- Re-runs are idempotent: the drop-in is templated, and only a change to it restarts the service.

```yaml
# Minimal — listen on :9100, default collectors:
- role: ongres.linux.node_exporter

# Restrict the listener and enable the textfile collector:
- role: ongres.linux.node_exporter
  vars:
    node_exporter_listen_address: "10.0.0.1:9100"
    node_exporter_extra_args:
      - --collector.textfile.directory=/var/lib/prometheus/node-exporter
```
