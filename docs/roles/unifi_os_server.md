# unifi_os_server

Installs [UniFi OS Server](https://ui.com/download/software/unifi-os-server) from Ubiquiti, the self-hosted controller platform for managing UniFi network devices.

The role installs [Podman](https://podman.io/) (required runtime), downloads the installer binary, and runs it. Installation is idempotent — it skips if the `uosserver` system user already exists.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `unifi_os_server_url` | `""` | Download URL for the installer binary (required) |

The URL is version-pinned and changes with each release. Find releases at the [UniFi OS Server downloads page](https://ui.com/download/software/unifi-os-server).


## Usage

```yaml
- hosts: unifi
  become: true
  roles:
    - role: ongres.linux.unifi_os_server
  vars:
    unifi_os_server_url: "https://fw-download.ubnt.com/data/unifi-os-server/..."
```

After installation, access the dashboard at `https://<host>:11443`.


## Ports

| Port | Protocol | Purpose |
|------|----------|---------|
| 8080 | TCP | Device inform / adoption |
| 11443 | TCP | HTTPS management dashboard |
| 3478 | UDP | STUN (NAT traversal) |
| 10003 | UDP | Device discovery |
