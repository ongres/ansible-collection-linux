# zfs_iscsi_target

Turns a ZFS host into an **iSCSI target a Kubernetes CSI driver can provision from**, so a cluster
gets PersistentVolumes carved out of the host's pool instead of out of a node's disk.

The host exports ZVOLs over LIO (the in-kernel iSCSI target, driven by `targetcli`) and gains an
SSH account permitted to run `zfs` and `targetcli`. A remote controller —
[democratic-csi](https://github.com/democratic-csi/democratic-csi)'s `zfs-generic-iscsi` driver —
logs in with the matching private key, creates a ZVOL per PVC and exports it as a LUN.

This role prepares **the storage host only**. The cluster side (the CSI driver and its
StorageClass) and the initiator side (`open-iscsi` on the nodes) live with the cluster.


## Why block, and why not local storage

A filesystem export (NFS) cannot back anything that needs real block-device semantics — `overlay2`
is the common example, and both dockerd and podman refuse it on NFS outright.

Node-local storage (`hostPath`, `local-path-provisioner`) fails differently on a cluster whose
nodes come and go: the PV is pinned to one node, so the pod cannot be rescheduled, the data dies
with the node, and a cluster autoscaler configured with `--skip-nodes-with-local-storage` (the
default) will never reclaim that node. A volume served over the network has none of those
properties — it detaches and re-attaches wherever the pod lands.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `zfs_iscsi_target_pool` | *(required)* | Pool holding the CSI datasets, e.g. `zp0` |
| `zfs_iscsi_target_authorized_key` | *(required)* | **Public** key of the CSI driver's keypair |
| `zfs_iscsi_target_dataset` | `k8s` | Parent dataset for the driver's ZVOLs |
| `zfs_iscsi_target_snapshots_dataset` | `k8s-snapshots` | Sibling for detached snapshots — must not be nested in the parent |
| `zfs_iscsi_target_quota` | `""` (unlimited) | `zfs set quota=` value capping everything the cluster can provision |
| `zfs_iscsi_target_user` | `csi` | Account the CSI controller logs in as |
| `zfs_iscsi_target_user_home` | `/var/lib/csi` | Its home (holds `authorized_keys`) |
| `zfs_iscsi_target_user_shell` | `/bin/sh` | Its shell |
| `zfs_iscsi_target_sudo_commands` | `[/usr/sbin/zfs, /usr/sbin/zpool, /usr/bin/targetcli]` | Commands it may run as root, NOPASSWD |
| `zfs_iscsi_target_packages` | `[targetcli-fb]` | Target userland |
| `zfs_iscsi_target_modules` | `[target_core_mod, iscsi_target_mod]` | LIO modules, loaded now and pinned in `modules-load.d` |
| `zfs_iscsi_target_restore_service` | `rtslib-fb-targetctl.service` | Unit that restores the saved LIO config at boot |

```yaml
zfs_iscsi_target_pool: zp0
zfs_iscsi_target_quota: "300G"
zfs_iscsi_target_authorized_key: "{{ lookup('pipe', 'secret get zfs_csi_ssh_pub') }}"
```


## Set the quota

Do not leave `zfs_iscsi_target_quota` empty on a shared pool. The driver creates **thin** ZVOLs, so
the cluster's real consumption is invisible until the pool is full — and if the pool also backs
something with its own admission control (Incus instance root disks, for instance), that admission
control cannot see the PVs at all. The quota is the only thing bounding one side against the other.

Check headroom with:

```sh
zfs list -o name,used,avail,quota zp0 zp0/k8s
```


## The credential is a storage-administrator credential

`zfs` and `targetcli` together are enough to read, reshape or destroy everything on the pool, so
the `sudo` allow-list narrows the account without sandboxing it. Two consequences worth deciding
deliberately:

- The private key must be stored as a secret and mounted only into the CSI controller. Anything
  with root on a node that runs that controller can read it.
- With `generate_node_acls=1` (democratic-csi's documented default, and what makes provisioning
  work without registering every initiator IQN) **any initiator that can reach the portal may
  attach any LUN**. Keep the portal on a network only the cluster nodes are on.


## Verify

```sh
# target userland and kernel side
targetcli ls
lsmod | grep -E 'target_core_mod|iscsi_target_mod'
systemctl is-enabled rtslib-fb-targetctl.service

# datasets and the cap
zfs list -o name,used,avail,quota zp0/k8s zp0/k8s-snapshots

# the account, as the CSI driver will use it
sudo -u csi sudo -n /usr/sbin/zfs list -H -o name zp0/k8s
sudo -u csi sudo -n /usr/bin/targetcli ls /
```

Once a cluster provisions its first volume, a ZVOL appears under the parent dataset and a LUN under
`targetcli ls`:

```sh
zfs list -t volume -r zp0/k8s
```
