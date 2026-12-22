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
| `docker_ip_forward_no_drop` | `true` | Set `ip-forward-no-drop` and keep the live iptables/ip6tables `FORWARD` policy at `ACCEPT` — see [Forwarded traffic](#forwarded-traffic) |
| `docker_daemon_config` | `{}` | Extra `/etc/docker/daemon.json` settings, merged over the derived ones |
| `docker_multiarch` | `false` | Install QEMU user-mode emulation and a multi-platform buildx builder, so this host can build and run images for other architectures |
| `docker_multiarch_packages` | `["qemu-user", "qemu-user-binfmt"]` | The emulators and their binfmt registration *(see [defaults](../../roles/docker/defaults/main.yml))* |
| `docker_multiarch_platforms` | `["linux/amd64"]` | Platforms that must work when the role finishes. Asserted, not assumed |
| `docker_multiarch_binfmt` | *(map)* | Docker platform → binfmt registration name *(see [defaults](../../roles/docker/defaults/main.yml))* |
| `docker_native_platform` | *(derived)* | This host's own platform, dropped from the checks — it needs no emulator |
| `docker_buildx_builder` | `multiarch` | Name of the `docker-container` buildx builder created when multiarch is enabled |
| `docker_buildx_builder_default` | `false` | Make that builder the default. Off, so existing single-arch builds keep using `default` |
| `docker_prune` | `false` | Schedule a prune of unused images and build cache — see [Scheduled prune](#scheduled-prune) |
| `docker_prune_on_calendar` | `*-*-* 04:00:00` | When it runs, as a systemd `OnCalendar` |
| `docker_prune_random_delay` | `30min` | Upper bound of the fixed per-host delay added to it |
| `docker_prune_images_until` | `168h` | Delete unused images **built** longer ago than this |
| `docker_prune_build_cache_until` | `168h` | Delete build cache last used longer ago than this |


## Forwarded traffic

When dockerd starts and finds `net.ipv4.ip_forward` off, it turns forwarding on **and sets the
iptables and ip6tables `FORWARD` policy to `DROP`**. If forwarding was already on, it leaves the
policy alone. So two hosts built from the same playbook can differ: one whose Docker started at boot
before anything else enabled forwarding gets `DROP`, and one whose Docker was restarted later keeps
`ACCEPT`.

That matters on a host with a Linux bridge carrying other traffic once `br_netfilter` is loaded
(Incus loads it on the host for instances whose `linux.kernel_modules` names it, such as Kubernetes
nodes). Bridged frames then traverse `FORWARD`, and Docker's chains accept only its own bridges.
On an Incus OVN uplink bridge this drops every IP frame between the OVN router and the LAN, while
ARP, which is not IP, still gets through. The router claims its gateway port, sends its gratuitous
ARPs, and answers nothing.

With `docker_ip_forward_no_drop: true` (the default) the role:

- writes `"ip-forward-no-drop": true` to `/etc/docker/daemon.json`, so no later start sets `DROP`;
- sets the live `FORWARD` policy back to `ACCEPT` for both families, because the daemon option only
  acts at start and cannot undo a `DROP` that an earlier start already set.

It does **not** restart Docker when `daemon.json` changes: the option has nothing to do until the
next start, and a restart kills whatever containers (CI jobs) the host is running.


## Cross-architecture builds and runs

`docker_multiarch: true` gives a host two things it does not have by default, and both are needed:

1. **binfmt_misc registrations**, so the *kernel* knows to run a foreign ELF binary through a
   static QEMU emulator. Without them anything non-native is `exec format error`, in a
   `docker run` and in a `RUN` line alike.
2. **A buildx builder on the `docker-container` driver.** The default `docker` driver builds
   through the daemon and can only emit a multi-platform *manifest* when that daemon uses the
   containerd image store; a BuildKit container can do it on any daemon.

```yaml
- role: ongres.linux.docker
  vars:
    docker_multiarch: true
    docker_multiarch_platforms: [linux/amd64]
```

```bash
docker run --rm --platform linux/amd64 alpine uname -m           # x86_64, emulated
docker buildx build --builder multiarch --platform linux/amd64,linux/arm64 --push -t … .
```

### Why not `multiarch/qemu-user-static --reset -p yes`

That container (and its maintained successor, `tonistiigi/binfmt --install all`) is the recipe
every guide quotes, and it is the wrong shape for a managed host:

- The registrations are **kernel state, lost on every reboot**, and nothing brings them back — the
  host silently loses the capability until someone re-runs the container.
- The emulator it registers **lives inside that ephemeral image**. It works because the
  registration carries the `F` flag, so the kernel holds an open descriptor to the interpreter and
  the file may vanish; which means the binary backing the host's capability is not on the host.
- It needs a privileged container and a registry pull to establish what the distribution ships as
  two packages, with the emulators on disk and the registration re-applied at boot by
  `systemd-binfmt`.

It remains the right answer where there are no distribution packages — a container-optimised host,
or an ephemeral CI runner.

### The `F` flag, which is what makes it work in containers

Registrations belong to the host kernel and a container sees them, but **without `F` the kernel
resolves the interpreter path at exec time inside the container's mount namespace**, where
`/usr/libexec/qemu-binfmt/qemu-x86_64-static` does not exist. With `F` the kernel opened the
interpreter when the registration was made and holds that descriptor, so the emulator need exist
nowhere but on the host. Getting this wrong looks like `exec format error` inside containers while
the same binary runs fine on the host — so the role asserts the flag rather than trusting it.

### Package names moved

**`qemu-user-static` no longer exists on Ubuntu 26.04.** `qemu-user` now ships the *static*
emulators (`Replaces: qemu-user-static`) and `qemu-user-binfmt` carries the registration
(`Provides: qemu-user-static`), applied through `systemd-binfmt` rather than `binfmt-support`. On
Debian, and on Ubuntu before 25.10, set `docker_multiarch_packages: [qemu-user-static,
binfmt-support]`.

Note that on Ubuntu the QEMU packages are version-locked together through the `ubuntu-virt`
metapackage: installing `qemu-user` will upgrade `qemu-system-*` to the same version. On a
hypervisor host that is a pending update being taken, not a version jump — running VMs keep the
binary they were started with.


## Scheduled prune

Docker never deletes an image by itself. Its build cache has a size limit, but cache whose layers an
image still shares does not count towards it. A CI host that builds a new tag per commit therefore
grows until the disk is full. `docker_prune: true` installs `docker-prune.timer`, which runs:

```bash
docker image prune --all --force --filter until=168h
docker builder prune --all --force --filter until=168h
```

- An image used by any container, **running or stopped**, is kept. Containers and volumes are never
  deleted.
- An image's age is its **build** date, the only one Docker records. An upstream image built a month
  ago goes at the next prune even if it was pulled an hour earlier, and is pulled again when needed.
  A job that pulls such an image and starts it later can lose it in between, so schedule the prune
  for a quiet hour.
- An image that was built here and never pushed is lost. That is why the prune is off by default.
- Only the daemon's own build cache is pruned. A `docker-container` buildx builder, such as the one
  `docker_multiarch` creates, keeps its cache in a volume and applies its own limit.

The role only schedules the prune. To run it now and read what it freed:

```bash
systemctl start docker-prune.service
journalctl -u docker-prune.service
```

Setting `docker_prune` back to `false` removes the units. Test: `bash roles/docker/tests/prune/run.sh`
(a throwaway Docker daemon in a container; needs docker).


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
