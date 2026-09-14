# `ongres.linux.unifi_network`

Asserts that a UniFi controller's DHCP pools still leave declared address blocks alone. **Read-only
— this role never writes to the gateway.**

## Why it exists, and why it does not write

Incus hands OVN a range of uplink addresses on the physical LAN
(`incus_ovn_uplink_config.ipv4.ovn.ranges`). OVN answers ARP for those addresses but **never speaks
DHCP**, so the controller has no idea they are taken and will happily lease them to the next device
that asks. The reservation therefore lives as a hand-made DHCP boundary in the controller's UI —
outside this repo, and invisible to it.

That is the actual risk: not making the reservation, which happens once, but somebody widening the
pool back months later with nothing to notice. A collision would present as an intermittent network
fault rather than as a configuration error, which is a bad afternoon.

Writing the setting from Ansible was considered and rejected. It automates the rare half of the
problem, and a bad `PUT` to a gateway takes down the network the play is running over — a poor
trade for a setting changed once a year.

## Variables

| Variable | Default | Meaning |
|---|---|---|
| `unifi_network_url` | `https://192.168.0.1` | Controller base URL |
| `unifi_network_site` | `default` | Site id — the *id*, not the display name |
| `unifi_network_username` / `_password` | `""` | Local administrator account; use the secret store |
| `unifi_network_validate_certs` | `false` | Consoles ship a self-signed certificate |
| `unifi_network_reserved_ranges` | `[]` | Blocks that must stay outside the DHCP pool |
| `unifi_network_config_override` | `[]` | Testing / dry-run seam: evaluate against this instead of calling the API |

Each `unifi_network_reserved_ranges` entry needs `name`, `network`, `first` and `last`. `network` is
the network's **display name** (usually `Default`), not the site id.

## Authentication, and why an API key will not do

Recent UniFi OS offers `X-API-KEY` authentication, but that key belongs to the *Integration API*
(`/proxy/network/integration/v1/...`), which is device- and client-oriented and does not expose
network configuration. Reading `dhcpd_start`/`dhcpd_stop` means the classic path
(`/proxy/network/api/s/<site>/rest/networkconf`), which authenticates with a local administrator
account at `/api/auth/login`. So this needs a username and password, stored per
[`docs/secrets.md`](../../../infra/docs/secrets.md) in the consuming repo and never inlined.

No CSRF token is involved, because the role only ever issues `GET`.

## Where to run it

The API calls execute **on the target host**, so point the play at a machine on the controller's
LAN rather than at your laptop across a tunnel. On the OnGres rack that is any Incus member; it is
imported once, from `eros`.

## Example

```yaml
unifi_network_url: "https://192.168.0.1"
unifi_network_username: "{{ lookup('pipe', 'secret get unifi_gw01_username') }}"
unifi_network_password: "{{ lookup('pipe', 'secret get unifi_gw01_password') }}"
unifi_network_reserved_ranges:
  - name: OVN uplink addresses
    network: Default
    first: 192.168.0.6
    last: 192.168.0.31
```

A pool that has grown over the block fails the run with the specific overlap named, and points at
the fix — including the *Auto-Scale Network* toggle, which greys the DHCP fields out and is the
usual reason they cannot be edited.

## Tests

`roles/unifi_network/tests/run.sh` — 13 offline cases, no controller and no network: the rack's
real before/after configurations, the four boundary conditions around an overlap, networks with
DHCP disabled, an unknown network name, and input validation.
