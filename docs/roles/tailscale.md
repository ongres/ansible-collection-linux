# tailscale

Installs [Tailscale](https://tailscale.com/) from the official apt repository and optionally joins a tailnet using an auth key for unattended setup. Repository setup is handled internally via the `apt_repo` role.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `tailscale_authkey` | `""` | Auth key for unattended join (pass via `-e` at runtime) |
| `tailscale_up_args` | `""` | Extra arguments passed to `tailscale up` (e.g. `"--advertise-routes=10.0.0.0/24"`) |
| `tailscale_require_exact_hostname` | `true` | After join, fail if the node registered under a suffixed name (name already taken by another device) |
| `tailscale_expected_hostname` | `"{{ inventory_hostname }}"` | The Tailscale machine name this host must own |

If `tailscale_authkey` is empty, the role installs and starts the daemon but does not join a tailnet — you can run `tailscale up` manually afterwards. If provided, the role joins the tailnet idempotently (skips if already connected).


## Hostname collision guardrail

When a machine is reinstalled it gets a new Tailscale node key, so it registers as a **new device**; the old device lingers (offline) and keeps the MagicDNS name, so the reinstalled host is handed a suffixed name like `eros-1`. Running under that suffixed name is almost never intended — MagicDNS names and any addresses derived from them (e.g. Incus cluster addresses) would be wrong.

With `tailscale_require_exact_hostname: true` (the default), the role re-reads `tailscale status` after joining and **fails** if the node's name does not equal `tailscale_expected_hostname`, printing exactly how to remove the stale device and reclaim the name. This is a deliberate fail-closed guardrail — it does not delete anything itself (that needs tailnet-admin credentials); it stops the run so an operator removes the stale node, then re-runs. Set it to `false` to tolerate a suffixed name.

Auth keys expire after a maximum of 90 days, so they are best passed at runtime via `-e` rather than committed to a repository:

```bash
ansible-playbook playbook.yml -e tailscale_authkey=tskey-auth-XXXXX...
```

To generate an auth key, go to the [Tailscale admin console](https://login.tailscale.com/admin/settings/keys), click **Generate auth key**, and select **one-off** + **pre-approved**. Once the device connects, you can [disable node key expiry](https://tailscale.com/kb/1028/key-expiry) from the [Machines](https://login.tailscale.com/admin/machines) page so it stays connected indefinitely.
