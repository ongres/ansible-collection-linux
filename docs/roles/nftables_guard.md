# nftables_guard

Fences off individual ports on a host that already has other firewall owners (Docker, Incus, Tailscale
all keep their own nftables tables). It adds ONE table of its own, `inet ongres_guard`, with an
`input` chain at `filter - 5`, `policy accept`. For each guarded port, packets from the allowed
interfaces or IPv4 CIDRs are accepted and every other packet is counted and dropped, IPv6 included.
Nothing else is filtered.

It is loaded by its own oneshot unit, `nftables-guard.service`, from `/etc/nftables-guard.nft`,
never by Ubuntu's `nftables.service`: `/etc/nftables.conf` begins with `flush ruleset`, which would
wipe every other owner's rules. The file declares, deletes and re-creates the table in one
transaction, so a reload is atomic and touches only this table. It is validated with `nft -c` before
it is installed. An `accept` in this chain ends only this chain; the other tables still see the packet.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `nftables_guard_ports` | `[]` | Entries `{name, proto: tcp\|udp, port, allow_ifaces: [], allow_cidrs: []}`; empty removes the guard |
| `nftables_guard_table` | `ongres_guard` | The `inet` table name |
| `nftables_guard_file` | `/etc/nftables-guard.nft` | The ruleset file |
| `nftables_guard_service` | `nftables-guard` | The unit |


## Example

```yaml
nftables_guard_ports:
  - name: linstor-rest
    proto: tcp
    port: 3370
    allow_ifaces: [lo, tailscale0]
    allow_cidrs: [192.168.0.202/32, 192.168.0.165/32]
```


## Notes

- **Traffic to the host's own addresses arrives on `lo`.** Keep `lo` in `allow_ifaces` for a service
  the host talks to itself.
- `nft list table inet ongres_guard` shows a counter per drop rule: a non-zero one means something
  was refused.
