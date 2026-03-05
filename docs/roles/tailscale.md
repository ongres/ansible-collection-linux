# tailscale

Installs [Tailscale](https://tailscale.com/) from the official apt repository and optionally joins a tailnet using an auth key for unattended setup. Repository setup is handled internally via the `apt_repo` role.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `tailscale_authkey` | `""` | Auth key for unattended join (pass via `-e` at runtime) |
| `tailscale_up_args` | `""` | Extra arguments passed to `tailscale up` (e.g. `"--advertise-routes=10.0.0.0/24"`) |

If `tailscale_authkey` is empty, the role installs and starts the daemon but does not join a tailnet — you can run `tailscale up` manually afterwards. If provided, the role joins the tailnet idempotently (skips if already connected).

Auth keys expire after a maximum of 90 days, so they are best passed at runtime via `-e` rather than committed to a repository:

```bash
ansible-playbook playbook.yml -e tailscale_authkey=tskey-auth-XXXXX...
```

To generate an auth key, go to the [Tailscale admin console](https://login.tailscale.com/admin/settings/keys), click **Generate auth key**, and select **one-off** + **pre-approved**. Once the device connects, you can [disable node key expiry](https://tailscale.com/kb/1028/key-expiry) from the [Machines](https://login.tailscale.com/admin/machines) page so it stays connected indefinitely.
