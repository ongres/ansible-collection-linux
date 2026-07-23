# capn_image_builder

Builds [cluster-api-provider-incus (CAPN)](https://capn.linuxcontainers.org/) **kubeadm node
images** using CAPN's experimental `image-builder` CLI, and publishes them into the **local Incus
image store** under an alias. A CAPN `LXCMachineTemplate` can then reference `image.name: <alias>`
(no `:` prefix, no remote `server`) and Incus resolves it from the local store.

Primary use: images CAPN's public simplestreams server does not ship — notably **arm64
`virtual-machine`** images (absent there only due to a CI gap, not a technical limit). The built
image's architecture is **this host's** architecture — `image-builder` launches a builder instance
locally and has no cross-build — so run this on a host of the target arch. For a `virtual-machine`
image the host needs working Incus **VM (KVM)** support.

The role installs Go (image-builder needs ≥ 1.23) + build deps, clones CAPN at
`capn_image_builder_ref`, `make image-builder`, then builds each requested image. It is idempotent:
an image whose alias already exists in the local Incus store is skipped, and the binary is only
rebuilt when the checkout changes.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `capn_image_builder_ref` | `v0.9.0` | CAPN git ref to build `image-builder` from (match the provider version) |
| `capn_image_builder_repo` | `https://github.com/lxc/cluster-api-provider-incus` | CAPN repo |
| `capn_image_builder_src` | `/var/lib/capn-image-builder` | Clone/build directory |
| `capn_image_builder_go_version` | `1.23.6` | Go toolchain version (installed from the official tarball) |
| `capn_image_builder_go_prefix` | `/usr/local/go` | Go install prefix |
| `capn_image_builder_build_packages` | `[git]` | apt build dependencies (git only — a pure-Go `go build` with CGO off, so no `build-essential`, which conflicts with `ubuntu_uutils_fix` on Ubuntu 26.04) |
| `capn_image_builder_arch` | derived (`arm64`/`amd64`) | GOARCH-style arch of this host |
| `capn_images` | `[]` | Images to build — list of `{kubernetes_version, instance_type, base_image, alias}` |

Each `capn_images` item:
- `kubernetes_version` — e.g. `v1.36.1` (must have upstream kubeadm binaries).
- `instance_type` — `container` or `virtual-machine`.
- `base_image` — e.g. `ubuntu:24.04`.
- `alias` — local image-store alias to publish under. **Must not contain `:`** (CAPN treats a
  `prefix:` name as a *remote* reference) — use e.g. `kubeadm/v1.36.1`.

```yaml
- role: ongres.linux.capn_image_builder
  vars:
    capn_images:
      - kubernetes_version: v1.36.1
        instance_type: virtual-machine
        base_image: ubuntu:24.04
        alias: kubeadm/v1.36.1
```

> The build launches a builder instance and downloads the kubeadm stack (containerd, runc, CNI,
> crictl, kubeadm/kubelet/kubectl) — it takes a few minutes per image and needs outbound internet.
