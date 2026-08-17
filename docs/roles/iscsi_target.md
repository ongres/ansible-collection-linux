# iscsi_target

iSCSI block export of ZFS zvols via the Linux LIO target (`targetcli-fb`), one target per consumer.


## How it works

Each entry in `iscsi_target_targets` becomes an iSCSI target named `<iqn_base>:<name>`, with zvol-backed LUNs and initiator ACLs. One target per consumer keeps isolation clean: an ACL grants access to all LUNs of its target, never to another consumer's. Zvols are created when `volsize` is set. Authentication is by initiator IQN only (no CHAP) — intended for trusted LAN/Tailscale networks. Configuration is saved with `targetcli saveconfig` and restored at boot by `rtslib-fb-targetctl`.

Consumers find their InitiatorName in `/etc/iscsi/initiatorname.iscsi` (open-iscsi). Space hygiene: enable discard end-to-end — LIO passes unmap to the zvol; run a periodic `fstrim` in the consumer.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `iscsi_target_iqn_base` | *(required)* | IQN prefix, e.g. `iqn.2026-08.es.aht` |
| `iscsi_target_targets` | `[]` | List of `{name, initiators: [iqn…], luns: [{name, zvol, volsize, properties}]}` |

Example:

```yaml
iscsi_target_iqn_base: iqn.2026-08.es.aht
iscsi_target_targets:
  - name: postgres-data
    initiators:
      - iqn.2004-01.com.ubuntu:01:abcdef012345
    luns:
      - name: postgres-data
        zvol: zp0/volumes/postgres-data
        volsize: 50G
```

Removing targets/LUNs from the list does not delete them from LIO — clean up manually with `targetcli`.
