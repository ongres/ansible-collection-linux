# capn_bootstrap_prep

Prepares a host to run the [cluster-api-provider-incus (CAPN)](https://capn.linuxcontainers.org/)
**kind → pivot** management-cluster bootstrap: it **asserts the prerequisites** are in place and
**stages the cluster manifests** onto the host. It does not run the bootstrap itself — that is
imperative `clusterctl`/`kind` orchestration in the calling playbook.

Asserts (fails fast with a clear message if unmet):
- the required binaries are on `PATH` (`docker`, `kubectl`, `kind`, `clusterctl`);
- the Docker service is active (only when `capn_bootstrap_require_docker`, default true);
- the kubeadm node image (`capn_bootstrap_image_alias`) exists in the Incus project
  (`capn_bootstrap_project`) — built by [`capn_image_builder`](capn_image_builder.md);
- the CAPN trust certificate (`capn_bootstrap_trust_name`) is in the Incus trust store — added via
  the [`incus`](incus.md) role's `incus_trusted_certificates`.

Then stages `capn_bootstrap_manifests_src` → `{{ capn_bootstrap_workdir }}/clusters/`, and **prunes
staged files that no longer exist in the source**. `copy` adds and updates but never removes, so
without the prune a manifest deleted or renamed in the repo lingers in the staging area — and the
stages that follow apply manifests *by path* from there, so a stale file is one wrong path away from
being applied. The prune compares the two file lists rather than wiping the tree, so it stays
idempotent. The staging directory is derived entirely from the source, so anything absent from the
source does not belong; do not keep hand-written files there.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `capn_bootstrap_workdir` | `/var/lib/capi-bootstrap` | Working directory on the host |
| `capn_bootstrap_manifests_src` | `""` | Control-node path to the manifests to stage (empty = assert-only) |
| `capn_bootstrap_required_binaries` | `[docker, kubectl, kind, clusterctl]` | Binaries that must be on `PATH` |
| `capn_bootstrap_project` | `capn` | Incus project the image + trust cert are scoped to |
| `capn_bootstrap_image_alias` | `""` | Node image alias that must exist in the project (empty = skip) |
| `capn_bootstrap_trust_name` | `capn` | Incus trust entry that must exist (empty = skip) |
| `capn_bootstrap_require_docker` | `true` | Assert the Docker service is active. Only the kind → pivot path needs Docker; set false when preparing a host for a workload cluster |

```yaml
- role: ongres.linux.capn_bootstrap_prep
  vars:
    capn_bootstrap_manifests_src: "{{ playbook_dir }}/../../../kubernetes/clusters/"
    capn_bootstrap_image_alias: kubeadm/v1.36.1
```
