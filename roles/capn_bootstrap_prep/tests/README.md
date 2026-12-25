# capn_bootstrap_prep tests

Offline: the prerequisite asserts are disabled by the test play, so no Incus, Docker or CLIs are
needed. Covers the manifest staging and, mainly, the **prune** — including the case that decides
whether a source path containing `../..` prunes correctly or empties the staging area.

```bash
./run.sh
```


## storage.sh — the Incus storage prerequisites

```bash
./storage.sh      # 14 assertions; exits non-zero if any fail
```

Offline: `incus` is a stub fed by `POOL_YAML` and `VOL_<name>_YAML` / `VOL_<name>_RC`, so no rack
and no Incus are needed.

These asserts exist because their subject fails in a way that does not look like its cause. Without
`volume.zfs.delegate` on the pool, an unprivileged node's kubelet dies with `failed to get rootfs
info`, naming neither ZFS delegation nor privilege — 833 restarts on this rack before it was
understood. Without `security.shifted` on a host-shared volume, Incus falls back to recursively
chowning the volume into the container's map at instance start, which on millions of inodes
presents as a build that *hangs*. Both settings are declared in host_vars and applied by
`ongres.linux.incus`, a different playbook from the two that build clusters — so a build can be run
against a host that never got them.

Covered: the configured case passes for both; a missing key, a wrong value and an unreadable volume
are each refused; empty config asserts nothing and reads nothing; several keys on one volume and
several volumes both report correctly.

Two cases are there because they caught real bugs rather than to round out a matrix:

- **An unquoted YAML `true`** parses to a boolean whose `| string` is `"True"`, so a naive
  comparison reads false for a *correctly configured* pool. Both sides are lowercased.
- **The message must not be normalised.** Reporting `128gib` back at someone who wrote `128GiB`
  sends them looking for a second problem that is not there, so the comparison is lowercased and
  the message quotes what they wrote.

Mutation-checked: replacing both asserts with `that: true` produces eight failures.
