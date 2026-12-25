# `ongres.linux.openbao`

Installs [OpenBao](https://openbao.org/) with **Raft integrated storage** and a snapshot-based backup
small enough to live in a secret store.

Raft because OpenBao 2.0 removed every production storage backend except PostgreSQL — S3, DynamoDB,
Consul and the rest are gone and are not returning.

## Variables

| Variable | Default | Notes |
|---|---|---|
| `openbao_version` | `""` | **Required.** Pin it. |
| `openbao_data_dir` | `/var/lib/openbao` | Raft lives here — put it on a durable volume. |
| `openbao_listen_addr` | `127.0.0.1:8200` | Loopback by default; the self-signed cert is honest at that scope. |
| `openbao_disable_mlock` | `false` | The unit grants `CAP_IPC_LOCK` so the keyring stays out of swap. |
| `openbao_init` | `false` | One-shot. Prints shards and root token; **stores nothing**. |
| `openbao_backup_enabled` / `openbao_backup_secret_name` | `false` / `""` | Sealed snapshot → `secret put`. |
| `openbao_token` | `""` | Needs read on `sys/storage/raft/snapshot`, nothing else. |
| `openbao_restore_enabled` | `false` | Requires an initialised, **unsealed** instance. |

## The rule this role enforces

> **Unseal shards must never live in the same store as the snapshot.**

A Raft snapshot is encrypted with the barrier key, which is what makes storing it acceptable — but
only while the unseal material is elsewhere. Put both in one folder and the seal becomes decoration.

That is why `init.yml` prints the shards and refuses to store them: their security value comes from
being split across people, in per-admin **private** folders that no automation can write to on
someone's behalf. Distributing them is the one irreducibly manual bootstrap step.

Consequence: disaster recovery is a **multi-party** operation needing a threshold of the *original*
shards. Correct, and slower than people expect mid-incident. Rehearse it.

## Example

```yaml
- hosts: gateway
  become: true
  roles:
    - role: ongres.linux.openbao
      vars:
        openbao_version: "2.6.2"
        openbao_data_dir: /data/openbao
        openbao_backup_secret_name: gateway_openbao_snapshot
```
