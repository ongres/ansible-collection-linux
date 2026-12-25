# k8s_tools

Installs the Kubernetes **bootstrap-host** command-line tools as single binaries into
`/usr/local/bin`:

- **kubectl** — the cluster CLI.
- **kind** — runs an ephemeral local cluster (the kind → pivot bootstrap of a Cluster API
  management cluster).
- **clusterctl** — Cluster API management CLI. Must be **≥ 1.11** for the CAPI **v1beta2** contract
  that [cluster-api-provider-incus](https://capn.linuxcontainers.org/) v0.9.x targets.
- **helm** + **helmfile** — for declarative in-cluster add-ons (installed from their release
  tarballs; helm pinned to the 3.x line for helmfile compatibility).

Tools ship either as a direct binary or a tarball (`archive: true` + `archive_member`); the role
handles both.

Each tool is idempotent: it is (re)downloaded only when the version it reports does not match the
pinned version. Pair with `ongres.linux.docker` (kind needs a container runtime).


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `k8s_tools_kubectl_version` | `v1.36.1` | kubectl version (`dl.k8s.io`) |
| `k8s_tools_kind_version` | `v0.32.0` | kind version (GitHub release) |
| `k8s_tools_clusterctl_version` | `v1.13.4` | clusterctl / Cluster API version (GitHub release) |
| `k8s_tools_helm_version` | `3.21.3` | helm version (release tarball; 3.x line) |
| `k8s_tools_helmfile_version` | `1.7.2` | helmfile version (release tarball) |
| `k8s_tools_arch` | derived (`arm64`/`amd64`) | GOARCH-style arch of this host |
| `k8s_tools` | list (kubectl/kind/clusterctl) | Tool specs — `{name, version, version_cmd, url}`; override to add/pin tools |

```yaml
- role: ongres.linux.k8s_tools
  vars:
    k8s_tools_clusterctl_version: v1.13.4
```
