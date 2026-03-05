# sysctl

Applies kernel tunables via `/etc/sysctl.d/` and reloads them immediately.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `sysctl_default` | *(see below)* | Sysctl tunables to apply (opinionated defaults) |
| `sysctl_extra` | `[]` | Additional tunables to apply (user-defined) |

Each entry is a dict with `name` and `value` keys. The default includes:

```yaml
sysctl_default:
  - name: fs.inotify.max_user_instances
    value: "512"
```

This raises the inotify instance limit from the Linux default of 128, preventing "too many open files" errors with multi-node kind clusters, Docker workloads, IDEs, and file watchers.

To add extra tunables without replacing the defaults, use `sysctl_extra`:

```yaml
sysctl_extra:
  - name: fs.inotify.max_user_watches
    value: "524288"
```
