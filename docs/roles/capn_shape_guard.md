# capn_shape_guard

Refuses to change the **deployment shape** of an existing
[cluster-api-provider-incus (CAPN)](https://capn.linuxcontainers.org/) cluster, and explains how to
change it properly.

A cluster's node `instanceType` is fixed when the cluster is created. The Incus profile, the image
source, the kubeadm `KubeletConfiguration` and the StorageClass its workloads can use all follow
from it, and none of them can be rolled in place — so a playbook that applies
`instanceType: container` over a cluster whose nodes are VMs would either be silently ignored or
half-apply. This role compares the shape about to be applied against the shape actually deployed
and **fails with the delete-and-re-create procedure** when they differ.

It reads **live Incus**, not a state file: Incus stays readable when the cluster's own API is down,
and it cannot be left stale by a run that failed half way. A stamp file is kept as well, for the
parts of the shape Incus does not show from outside — which is the StorageClass, and **not**
`privileged`. That correction matters: this role, and the playbooks that call it, previously held
that Incus could not show the privilege of a running instance, and so checked it only stamp against
declaration. `incus list --format json` returns `expanded_config` for every instance, which carries
the effective `security.privileged`. On the OnGres rack that gap let both clusters run privileged
for 19 days while every declaration said otherwise. Check 3 below closes it.

Checks, in order:

1. **instanceType change** — any node instance for this cluster whose type differs from the desired
   one fails the run. The control-plane load balancer is excluded: `loadBalancer.lxc` is an LXC
   container in both shapes.
2. **privileged change** — a kubeadm-time decision (unprivileged nodes carry a
   `featureGates.KubeletInUserNamespace` patch), so it needs the same re-create. Declaration against
   declaration: the stamp recorded at creation against what is being asked for now.
3. **privilege drift, observed** — the *effective* `security.privileged` of each running node, from
   `expanded_config` (i.e. after profiles are applied), against `capn_shape_privileged`. This is the
   only check that can catch a cluster which is not what any of its declarations say. The LB is
   excluded as in check 1. An instance whose `expanded_config` the daemon did not return reads as
   `unknown` and is dropped — silence must skip the check, never satisfy it — and if that leaves no
   node, the check is skipped rather than passed.
4. **inconsistent state** — the stamp disagrees with Incus. Fails without guessing which is right.
5. **prerequisites of the requested shape** — unprivileged containers need Incus
   ≥ `capn_shape_min_incus_unprivileged`; a container cluster may not name a VM-only StorageClass
   (`zfs-block` is a ZVOL over iSCSI, and a container can neither run an initiator nor format a
   block device).

A cluster with **no** instances is greenfield: nothing is enforced, so the first run and the run
after a teardown both work with no special flag. A stamp left behind by an unfinished teardown is
reported and treated as advisory — the cluster is gone, so the shape is free to change.

Set `capn_shape_record: true` in the stage that creates the cluster to write the stamp. The
teardown playbook removes it **last**, after the instances are provably gone, so a teardown that
dies half way leaves the guard still blocking.

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `capn_shape_cluster` | `""` | CAPI Cluster name; its instances are `<name>-*`. Required |
| `capn_shape_project` | `capn` | Incus project the instances live in |
| `capn_shape_instance_type` | `""` | Desired shape: `virtual-machine` or `container`. Required |
| `capn_shape_privileged` | `true` | Container only: CAPN's privileged kubeadm profile, or the user-namespaced one |
| `capn_shape_storage_class` | `""` | The StorageClass this cluster's workloads use; recorded and checked |
| `capn_shape_state_dir` | `/var/lib/capi-bootstrap/state` | Where the shape stamp is kept |
| `capn_shape_record` | `false` | Write/refresh the stamp (set true in the apply stage only) |
| `capn_shape_min_incus_unprivileged` | `6.10` | Minimum Incus version for unprivileged container nodes |
| `capn_shape_vm_only_storage_classes` | `[zfs-block]` | Classes that require a VM node |
| `capn_shape_teardown_playbook` | `playbooks/k8s-teardown.yml` | Named in the failure message |
| `capn_shape_zfs_dataset` | `zp0/k8s` | Named in the failure message's snapshot command |

```yaml
- role: ongres.linux.capn_shape_guard
  vars:
    capn_shape_cluster: main
    capn_shape_instance_type: "{{ k8s_node_instance_type }}"
    capn_shape_privileged: "{{ k8s_node_privileged }}"
    capn_shape_storage_class: "{{ k8s_node_storage_class }}"
```

Requires the `incus` CLI on the target host, talking to the local daemon.
