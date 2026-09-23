# tailscale

Installs [Tailscale](https://tailscale.com/) from the official apt repository, optionally joins a tailnet using an auth key for unattended setup, and reconciles the subnet routes the host advertises. Repository setup is handled internally via the `apt_repo` role.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `tailscale_authkey` | `""` | Auth key for unattended join (pass via `-e` at runtime) |
| `tailscale_up_args` | `""` | Extra arguments passed to `tailscale up` — **applied only on the join**, see below |
| `tailscale_advertise_routes` | `null` | Subnet routes this host advertises. `null` = unmanaged, `[]` = clear, a list = exactly that set |
| `tailscale_manage_routes` | `true` | Set `false` to skip the route reconcile entirely |
| `tailscale_require_exact_hostname` | `true` | After join, fail if the node registered under a suffixed name (name already taken by another device) |
| `tailscale_expected_hostname` | `"{{ inventory_hostname }}"` | The Tailscale machine name this host must own |

If `tailscale_authkey` is empty, the role installs and starts the daemon but does not join a tailnet — you can run `tailscale up` manually afterwards. If provided, the role joins the tailnet idempotently (skips if already connected).


## Subnet routes

`tailscale_up_args` is applied **only on the join**. `tailscale up` runs once, on a host that is
not yet connected; on a host that joined months ago — at install time, or by hand — an
`--advertise-routes` added to those arguments is a string nobody ever passes to a command nobody
ever runs again. Routes therefore have their own reconcile, which runs on every play, compares
against what the daemon actually holds (`tailscale debug prefs`) and applies the difference with
`tailscale set`.

The default is `null` rather than `[]`, and the difference is the safety story:

| `tailscale_advertise_routes` | Effect |
|---|---|
| `null` (the default) | the role does not touch this host's advertised routes at all |
| `[]` | the role is authoritative and **clears** every advertised route |
| `["192.168.0.28/32", ...]` | the role is authoritative and makes the set exactly this |

So a host that has never declared the variable keeps whatever it advertises, and only a host that
opts in is reconciled.

Three things are refused rather than done quietly:

- **Dropping exit-node status.** `--advertise-exit-node` is stored in this same preference, as
  `0.0.0.0/0` plus `::/0`. Declaring a subnet route on an exit node would otherwise stop it being
  one, silently, during an unrelated play. The refusal names the routes and how to keep them.
- **Advertising without forwarding.** A subnet router whose `net.ipv4.ip_forward` is 0 advertises a
  route into a black hole — traffic arrives, the kernel drops it, and the symptom is a timeout with
  nothing logged. The assert names `ongres.linux.sysctl`, which owns the setting; the role does not
  set it itself. IPv6 forwarding is required only when an IPv6 route is declared.
- **Acting on an unreachable daemon.** If `tailscale debug prefs` cannot be read, the run stops
  rather than treat silence as "advertises nothing" and withdraw a live route.

A route is **inert until approved** in the [admin console](https://login.tailscale.com/admin/machines)
— advertising is the host's half of it, approval is the tailnet's — and clients need
`tailscale set --accept-routes=true` before they will use it. The role prints a reminder whenever it
changes an advertisement.

Tested offline in [`roles/tailscale/tests/routes`](../../roles/tailscale/tests/routes) against a
stubbed `tailscale`, so none of the above needs a tailnet to verify.


## Hostname collision guardrail

When a machine is reinstalled it gets a new Tailscale node key, so it registers as a **new device**; the old device lingers (offline) and keeps the MagicDNS name, so the reinstalled host is handed a suffixed name like `eros-1`. Running under that suffixed name is almost never intended — MagicDNS names and any addresses derived from them (e.g. Incus cluster addresses) would be wrong.

With `tailscale_require_exact_hostname: true` (the default), the role re-reads `tailscale status` after joining and **fails** if the node's name does not equal `tailscale_expected_hostname`, printing exactly how to remove the stale device and reclaim the name. This is a deliberate fail-closed guardrail — it does not delete anything itself (that needs tailnet-admin credentials); it stops the run so an operator removes the stale node, then re-runs. Set it to `false` to tolerate a suffixed name.

Auth keys expire after a maximum of 90 days, so they are best passed at runtime via `-e` rather than committed to a repository:

```bash
ansible-playbook playbook.yml -e tailscale_authkey=tskey-auth-XXXXX...
```

To generate an auth key, go to the [Tailscale admin console](https://login.tailscale.com/admin/settings/keys), click **Generate auth key**, and select **one-off** + **pre-approved**. Once the device connects, you can [disable node key expiry](https://tailscale.com/kb/1028/key-expiry) from the [Machines](https://login.tailscale.com/admin/machines) page so it stays connected indefinitely.
