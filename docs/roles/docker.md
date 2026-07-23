# docker

Installs [Docker Engine](https://docs.docker.com/engine/) from Docker's **official APT repository**
(`download.docker.com`) — the engine, CLI, containerd runtime, and the buildx/compose plugins — not
the distribution's `docker.io` package. The repository (key + source) is added via the `apt_repo`
role's `docker-ce` catalog entry, so the GPG key lands at `/etc/apt/keyrings/docker.asc` and the
source is architecture- and release-pinned (`arch=…`, the host's `distribution_release`, `stable`).


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `docker_packages` | `["docker-ce", "docker-ce-cli", "containerd.io", "docker-buildx-plugin", "docker-compose-plugin"]` | Packages installed from Docker's repo |
| `docker_users` | `[]` | Users added to the `docker` group. **Root-equivalent** access to the daemon — keep minimal; empty means manage Docker via `sudo` only |


## Notes

- The Docker repo publishes per Ubuntu codename; the `docker-ce` catalog entry uses the host's
  `distribution_release`. If Docker has not yet published your release, pin a supported codename via
  a custom `apt_repos_custom` entry (same fallback shape as the `incus-lts` codename handling).
- `containerd.io` from Docker's repo replaces the distro `containerd`; APT resolves the swap on a
  clean host.
- Installation is idempotent: the service is enabled + started, and re-runs report no change when
  packages and group membership are already correct.

```yaml
# Minimal (manage via sudo):
- role: ongres.linux.docker

# Grant a user direct (root-equivalent) daemon access:
- role: ongres.linux.docker
  vars:
    docker_users: [ci]
```
