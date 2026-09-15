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
| `unifi_network_site` | `default` | Site **internal reference** (`default` for the first site); resolved to the UUID the API uses |
| `unifi_network_api_key` | `""` | API key sent as `X-API-KEY`; use the secret store |
| `unifi_network_enabled` | `true` | Master switch, read through `\| bool` |
| `unifi_network_validate_certs` | `false` | Consoles ship a self-signed certificate |
| `unifi_network_reserved_ranges` | `[]` | Blocks that must stay outside the DHCP pool |
| `unifi_network_config_override` | `[]` | Testing / dry-run seam: evaluate against this instead of calling the API |

Each `unifi_network_reserved_ranges` entry needs `name`, `network`, `first` and `last`. `network` is
the network's **display name** (usually `Default`), not the site id.

## Authentication: an API key, and a version floor

The role targets the **Network Integration API** and authenticates with an `X-API-KEY` header.
Generate the key in the console under **Settings → Control Plane → Integrations**; store it through
the consuming repo's secret interface and never inline it.

```
GET /proxy/network/integration/v1/sites
GET /proxy/network/integration/v1/sites/{siteId}/networks
GET /proxy/network/integration/v1/sites/{siteId}/networks/{networkId}
    -> ipv4Configuration.dhcpConfiguration.ipAddressRange.{start,stop}
```

**Requires Network 10.0+** for the `networks` resource — it does not exist on 9.x — and **10.1.68+
in practice**, because on 10.0.x `ipAddressRange` comes back empty even when a range is configured.
Verified working against 10.6.101.

**Why not the classic API.** `/proxy/network/api/s/<site>/rest/networkconf` (where these fields used
to be called `dhcpd_start`/`dhcpd_stop`) authenticates with a session cookie from
`/api/auth/login`, which means a **local console account** — a ui.com SSO identity cannot be used
programmatically, since MFA is mandatory on those and a plain username/password POST cannot answer
a TOTP challenge. An API key avoids all of it: no password to store, scoped, and revocable in one
click. Use the classic path only on a console too old for the Integration API to model networks.

No CSRF token is involved either way, because the role only ever issues `GET`.

The list endpoint is deliberately sparse (id, name, vlanId), so the DHCP range needs a per-network
`GET`; only the networks actually named in `unifi_network_reserved_ranges` are fetched.

## Where to run it

The API calls execute **on the target host**, so point the play at a machine on the controller's
LAN rather than at your laptop across a tunnel. On the OnGres rack that is any Incus member; it is
imported once, from `eros`.

## Example

```yaml
unifi_network_url: "https://192.168.0.1"
unifi_network_api_key: "{{ lookup('pipe', 'secret get unifi_gw01_api_key') }}"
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

`roles/unifi_network/tests/run.sh` — 15 offline cases, no controller and no network: the rack's
real before/after configurations, the four boundary conditions around an overlap, networks with
DHCP disabled, an unknown network name, input validation, and the off switch in both the JSON and
the bare `-e` string form.

`unifi_network_config_override` feeds the role's **own normalised shape** (`{name, start, stop}`)
rather than the API's, so the tests keep their meaning if Ubiquiti moves the fields again — the
mapping from `ipv4Configuration.dhcpConfiguration.ipAddressRange` lives in one place, `fetch.yml`.

Also verified against the live gateway both ways: a clean pass with the real reservation, and a
deliberate overlap that produced
`OVN uplink (192.168.0.6-192.168.0.100) is inside the DHCP pool of Default (192.168.0.32-192.168.0.254)`.
