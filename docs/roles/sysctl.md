# sysctl

Applies kernel tunables via `/etc/sysctl.d/99-ongres-linux.conf` and reloads them immediately —
and refuses to write one that silently disagrees with a file the role does not own.

## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `sysctl_default` | `[]` | Tunables applied everywhere this role runs. Empty on purpose — see below |
| `sysctl_extra` | `[]` | Tunables for this host |
| `sysctl_manage_conflicts` | `true` | Check the declared tunables against the rest of `sysctl.d` before writing |
| `sysctl_allow_conflict` | `[]` | Keys exempt from that check, for a disagreement that is deliberate |
| `sysctl_conf_path` | `/etc/sysctl.d/99-ongres-linux.conf` | Where the role writes |
| `sysctl_conf_dirs` | the five `sysctl.d` directories | Scanned for other declarations, highest precedence first |
| `sysctl_conf_final_file` | `/etc/sysctl.conf` | Applied after all of `sysctl.d`, so it outranks this role |

Each entry of `sysctl_default` / `sysctl_extra` is a dict with `name` and `value`:

```yaml
sysctl_extra:
  - name: fs.inotify.max_user_watches
    value: "524288"
```

A key declared in both lists is written **once**, the last declaration winning.

## Why `sysctl_default` is empty

This role's file is `99-ongres-linux.conf`. It sorts after almost every file a package ships in
`/etc/sysctl.d` and `/usr/lib/sysctl.d`, so anything declared here does not merely *set* a value —
it overrules whatever the distribution, the kernel packaging or a daemon asked for, on every host
the role touches, with nothing printed anywhere.

`sysctl_default` used to carry `fs.inotify.max_user_instances = 512`, a desktop-shaped default
aimed at kind clusters and file watchers. On every Incus host it quietly overrode `incus-base`'s
own `/usr/lib/sysctl.d/50-incus.conf`, which asks for `1048576`. The bill arrived as a Kubernetes
node that would not join: containerd's CRI plugin failed with `too many open files`, so no socket
appeared, so `kubeadm join` died in preflight complaining about the container runtime — three
layers from the cause.

A default that ships in a role cannot know what the host it lands on has already been told. So it
no longer guesses: declare what a host needs in that host's own vars.

## The conflict check

Before writing, the role reads every other file in `sysctl_conf_dirs` (plus
`sysctl_conf_final_file`) and refuses on either kind of silent disagreement:

- **Weakening.** A file sorting *before* ours already asks for a numerically higher value, or a
  different non-numeric one. Declaring *more* than another file asks for is not a conflict — that
  is the normal, safe direction.
- **Being defeated.** A file sorting *after* ours already sets the key, so the declaration could
  never take effect and the role would report `changed` for nothing.

Both failures name the file, the key and both values. The scan follows systemd's own rules rather
than approximating them: files ordered by basename across all directories, a basename in a
higher-precedence directory shadowing the same basename lower down, `-key` and `/` treated as the
same key, and `/etc/sysctl.conf` applied last.

To keep a disagreement that is deliberate, name the key and say why:

```yaml
sysctl_extra:
  - name: kernel.apparmor_restrict_unprivileged_userns
    value: "0"

sysctl_allow_conflict:
  # /usr/lib/sysctl.d/10-apparmor.conf asks for 1; unprivileged Incus containers need 0.
  - kernel.apparmor_restrict_unprivileged_userns
```

## Tests

`roles/sysctl/tests/conflicts/run.sh` — 33 offline assertions, no root and no kernel: the real
role runs against fixture `sysctl.d` trees. See that directory's README for what is covered and
for the mutation checks.
