# `ongres.linux.netplan_bridge`

Declares native Linux bridges through netplan, in a file of the role's own, behind a rollback guard.

## Why it exists

Two reasons, and the second is the one that shapes the role.

**1. An Incus OVN uplink should not cost a cabled port.** Incus treats the uplink `parent` very
differently depending on what it is (`internal/server/network/driver_ovn.go`):

| parent | what Incus does |
|---|---|
| a bare NIC | enslaves it to an OVS bridge, and refuses it outright if it has an address — *"Cannot start network as uplink network interface … has one or more IP addresses configured on it"* |
| a **native Linux bridge** | `startUplinkPortBridgeNative` — hangs a **veth pair** off it into Incus's OVS bridge, never touches the bridge's addressing |

So a host with a single cable can carry its own IP *and* an OVN uplink, provided that port is in a
bridge. That is what this role builds. See the `incus` role's `incus_ovn_*` variables.

**2. Applying a bad network configuration over SSH strands the host.** No later Ansible task can
repair it — the connection the play runs over is the thing that just broke — and a rack host's
recovery path is a KVM switch and somebody walking to it. So every apply here arms a **host-side**
systemd timer that restores the previous `/etc/netplan` and re-applies it, and the role cancels that
timer only after proving, over the still-working connection, that the bridges came up and the host
can still reach the network. A run that strands the host therefore **fails and then self-heals**.

The cancel is a plain task at the end of the block, deliberately *not* in an `always:` — any failure
above aborts the block, the timer survives, and the host recovers on its own.

## Variables

| Variable | Default | Meaning |
|---|---|---|
| `netplan_bridges` | `[]` | Bridges to declare (see shape below) |
| `netplan_bridge_manage_ports` | `true` | Also emit each enslaved NIC as an `ethernets:` entry with DHCP off |
| `netplan_bridge_file` | `/etc/netplan/60-ongres-bridges.yaml` | The role's own netplan file |
| `netplan_bridge_rollback_seconds` | `180` | Rollback deadline; `0` disables the guard |
| `netplan_bridge_settle_seconds` | `10` | Wait after `netplan apply` before checking |
| `netplan_bridge_verify_host` | `""` | Address the host must still reach after the apply |
| `netplan_bridge_allow_unaddressed_primary` | `false` | Skip the default-route guard (see below) |
| `netplan_bridge_disabled_interfaces` | `[]` | NICs held down and unaddressed (`activation-mode: off`), e.g. a port whose cable was taken |

Each `netplan_bridges` entry: `name` (required), `interfaces`, `dhcp4`, `dhcp6`, `accept_ra`,
`addresses`, `routes`, `nameservers`, `link_local`, `macaddress`, `parameters`, `optional`.

**`netplan_bridge_manage_ports` matters.** Netplan merges every `/etc/netplan/*.yaml` in
lexicographic order and later files win, so emitting the port with `dhcp4: false` from a `60-` file
is what stops the installer's `00-` file — or NetworkManager's catch-all — from continuing to
address an interface that is now a bridge port.

**`netplan_bridge_disabled_interfaces` is for a port a cable was taken from.** The installer's `00-`
file still says `dhcp4: true` for it; plugging a cable back in would put the host on its LAN on two
interfaces, which with Linux's default `arp_ignore=0` is ARP flux. The role overrides it from its own
file instead of editing the installer's: no DHCP, no link-local, `activation-mode: "off"` (quoted —
bare `off` is a YAML boolean). It refuses an interface that is also a bridge port, and one that
carries the host's last default route.

## The default-route guard

Enslaving the NIC that currently carries the host's LAST default route is exactly how a single-cabled host gets
its uplink, and it only works if the **bridge** takes the addressing over. The role refuses the
combination "enslave the default-route NIC into a bridge with neither `dhcp4` nor `addresses`",
because applying that strands the host with certainty. Override with
`netplan_bridge_allow_unaddressed_primary: true` if something else provides the addressing.

## Examples

Today on the rack — the uplink rides a spare NIC, the host keeps its address on the primary:

```yaml
netplan_bridges:
  - name: br0
    interfaces: [enp49s0]
    link_local: []          # suppress the 169.254/fe80 addresses NetworkManager would add
netplan_bridge_verify_host: 192.168.0.1
```

After the rack upgrade reclaims that cable — the same bridge over the only remaining port, with the
host's addressing moved onto the bridge. The Incus side does not change:

```yaml
netplan_bridges:
  - name: br0
    interfaces: [enp1s0]
    dhcp4: true
    macaddress: "38:05:25:34:1a:35"   # enp1s0's own MAC
    link_local: []
netplan_bridge_verify_host: 192.168.0.1
```

**`macaddress` is what keeps the host's address.** Without it the bridge gets a generated MAC, the
DHCP server sees a client it has never met, and the host comes back on a new address — which on the
rack breaks every OVN Geneve tunnel, since those are addressed to the members' LAN IPs. The DHCP
client ID changes as well (systemd-networkd derives its IAID from the interface), so give the MAC a
fixed-IP reservation on the DHCP server too.

## Renderer caveat

`link_local: []` suppresses the `169.254/16` and `fe80::` addresses under **systemd-networkd**, but
not under **NetworkManager** — a host carrying a `renderer: NetworkManager` netplan file (e.g.
`01-network-manager-all.yaml`) still gets a link-local address on the bridge. Measured on this
rack: `thanatos` and `yang` come up clean, `eros` keeps a `169.254.x` on `br0`. It is cosmetic —
Incus never inspects the bridge's addresses when it uses one as an OVN uplink — but it is why two
otherwise identical hosts look different in `ip a`.

## Tests

`roles/netplan_bridge/tests/run.sh` — 22 offline cases (`ip`, `netplan` and `ping` are stubs, so
nothing touches a real network): rendering (including the bridge MAC), port management, disabled interfaces and their guards, the default-route guard and its
override, a missing `name`, a configuration that does not parse, a bridge that does not come up, and
a host that is unreachable after the apply.
