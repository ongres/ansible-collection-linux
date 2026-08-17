# nfs_server

NFS exports via `nfs-kernel-server`, declared as a list and rendered into `/etc/exports.d/ansible.exports`.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `nfs_server_exports` | `[]` | List of `{path, clients, options}` entries |
| `nfs_server_default_options` | `"rw,root_squash,sync,no_subtree_check"` | Options for entries that don't set their own |

Example:

```yaml
nfs_server_exports:
  - path: /zp0/share/common
    clients: "10.10.0.0/16"
  - path: /zp0/share/media
    clients: "10.10.0.0/16"
    options: "ro,root_squash,sync,no_subtree_check"
```

`exportfs -ra` runs automatically when the exports file changes.
