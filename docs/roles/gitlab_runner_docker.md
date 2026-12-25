# gitlab_runner_docker

Installs a **host-level** [GitLab Runner](https://docs.gitlab.com/runner/) with the **docker**
executor: a systemd service on the host that turns each CI job into a container on the host's own
Docker daemon. For the CI jobs that need a Docker *daemon* rather than a Kubernetes pod.

Deliberately independent of any Kubernetes cluster on the same host — tearing a cluster down, or
an autoscaler replacing a node, leaves this running.

The package comes from **GitLab's published `.deb`** through the `deb_url` role, not an APT
repository, so the version is pinned and checksummed in defaults rather than tracking a channel.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `gitlab_runner_docker_version` | `19.3.1` | The gitlab-runner release to install |
| `gitlab_runner_docker_deb_url` / `_helper_deb_url` | *(derived)* | The two `.deb` URLs *(see [defaults](../../roles/gitlab_runner_docker/defaults/main.yml))* |
| `gitlab_runner_docker_deb_checksums` | *(map)* | `sha256:` per architecture and for the helper images *(see defaults)* |
| `gitlab_runner_docker_arch` | *(derived)* | `arm64`/`amd64` from `ansible_architecture` |
| `gitlab_runner_docker_gitlab_url` | `https://gitlab.com/` | The GitLab instance to register with |
| `gitlab_runner_docker_token` | `""` | **Required.** A `glrt-…` runner authentication token, minted in the GitLab UI |
| `gitlab_runner_docker_name` | `<host>-docker-<arch>` | The runner's description |
| `gitlab_runner_docker_expected_id` | `""` | The runner id this token must identify. Empty skips the check — see below |
| `gitlab_runner_docker_limit` | `0` | Jobs this runner takes at once, inside `concurrent`; `0` is no cap of its own |
| `gitlab_runner_docker_extra_runners` | `[]` | More `[[runners]]` on the same service — see below |
| `gitlab_runner_docker_concurrent` | `2` | Jobs the HOST takes at once, across every runner |
| `gitlab_runner_docker_builds_dir` / `_cache_dir` | `/var/lib/gitlab-runner/{builds,cache}` | Where jobs build and cache |
| `gitlab_runner_docker_state_dirs` | `[]` | Directories created before the service starts — anything bind-mounted must exist, or the daemon creates it root-owned |
| `gitlab_runner_docker_default_image` | `docker:20.10.12` | Image for jobs that name none |
| `gitlab_runner_docker_pull_policy` | `["always"]` | Job image pull policy |
| `gitlab_runner_docker_privileged` | `true` | Privileged job containers |
| `gitlab_runner_docker_mount_host_socket` | `true` | Bind the host's `/var/run/docker.sock` into jobs |
| `gitlab_runner_docker_volumes` | `[]` | Extra bind mounts for job containers |
| `gitlab_runner_docker_environment` | `[]` | `KEY=value` pairs exported into every job |
| `gitlab_runner_docker_check_interval`, `_output_limit`, `_connection_max_age`, `_session_timeout`, `_custom_build_dir` | *(see defaults)* | Runner tuning |


## The trust boundary

`gitlab_runner_docker_privileged: true` **and** the host daemon's socket bound into every job is
what a pipeline that builds images needs, and together they are root on the host: anyone who can
run a job here can control the daemon. That is the same trust boundary as any docker-socket CI, and
it belongs on a build host and nowhere else.


## A valid token is not necessarily the right one

`gitlab-runner verify` proves a token is live. It says **nothing** about which runner it identifies
— so a token pasted from the wrong entry registers the host against another runner, and every check
in the play still passes while the host stands ready to take jobs meant for different hardware.
That is not hypothetical: it is what happened on the first deploy of this role.

`gitlab_runner_docker_expected_id` closes it. The role POSTs the token to
`/api/v4/runners/verify` — no API credential needed — and asserts the returned runner id matches:

```yaml
gitlab_runner_docker_expected_id: 56018211
```

Optional, because the id changes if a runner is deleted and re-created; empty skips the check.


## Configuration is templated, not registered

`gitlab-runner register` writes `config.toml` itself, which makes the file a mix of what the role
declared and what the binary decided. Here the whole file is a template, so the runner's
configuration is what this role says it is and a re-run reports no change.

```yaml
- role: ongres.linux.gitlab_runner_docker
  vars:
    gitlab_runner_docker_token: "{{ lookup('pipe', 'secret get gitlab_runner_token_arm64_docker') }}"
    gitlab_runner_docker_name: eros-builder-arm64
    gitlab_runner_docker_expected_id: 56018211
    gitlab_runner_docker_state_dirs: [/var/lib/stackgres]
    gitlab_runner_docker_volumes: ["/tmp:/tmp"]
```


## More than one runner on a host

A host runs **one** gitlab-runner service, but its `config.toml` can carry several `[[runners]]`:
the one the scalar variables describe, then each item of `gitlab_runner_docker_extra_runners`. The
usual reason is a second GitLab instance — a `glrt-` token is valid only where it was minted:

```yaml
gitlab_runner_docker_extra_runners:
  - name: eros-builder-arm64
    url: https://gitlab.example.com/
    token: "{{ lookup('pipe', 'secret get example/gitlab-runner-token-arm64-docker') }}"
    expected_id: 1234          # optional, checked like gitlab_runner_docker_expected_id
    limit: 1                   # optional; 0 / absent = no cap of its own
```

The docker settings (dirs, volumes, environment, image, privileged, the socket) are shared by every
runner. `gitlab_runner_docker_concurrent` stays the **host's** total, so a runner that must not
crowd out the others needs a `limit`.
