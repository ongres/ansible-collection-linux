# restic_rest_server

[Restic](https://restic.net/) [REST server](https://github.com/restic/rest-server) for file backup of non-ZFS devices: append-only, one private repository per device.


## How it works

The binary is installed from GitHub Releases (rest-server is not packaged in Ubuntu) and runs as a dedicated system user under systemd. With `--append-only`, clients can add backups but never delete history (ransomware protection); with `--private-repos`, each htpasswd user can only access the repository matching its username — so one user per device gives per-device isolation for free. Repositories are client-side encrypted by restic; the server only ever sees ciphertext.

Client usage example:

```bash
restic -r rest:http://<user>:<password>@storage-home:8000/<user> init
restic -r rest:http://<user>:<password>@storage-home:8000/<user> backup ~/Documents
```


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `restic_rest_server_version` | `"0.14.0"` | Release to install (GitHub Releases) |
| `restic_rest_server_install_dir` | `"/usr/local/bin"` | Binary location |
| `restic_rest_server_data_dir` | *(required)* | Repository storage root, e.g. `/zp0/backups-files` |
| `restic_rest_server_listen` | `":8000"` | Listen address |
| `restic_rest_server_append_only` | `true` | Clients cannot delete history |
| `restic_rest_server_private_repos` | `true` | Users confined to the repo matching their username |
| `restic_rest_server_users` | `[]` | `{name, password}` per device — passwords from the vault. Can start empty; devices enroll by adding an entry (suggested vault naming: `vault_restic_<device>_password`) |
| `restic_rest_server_user` | `"restic"` | System account the server runs as |
