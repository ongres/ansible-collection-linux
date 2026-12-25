# routes tests

Offline. `tailscale` and `cat` are stubs on `PATH`, so these run anywhere — no tailnet, no daemon,
no root, and nothing real to withdraw a route from.

```bash
./run.sh          # 34 assertions; exits non-zero if any fail
```

`routes.yml` enters the role at `tasks_from: routes.yml`, so the suite exercises the reconcile
without the repository, the apt install or the join.

The stubs read:

| Variable | Effect |
|---|---|
| `PREFS_JSON` | what `tailscale debug prefs` prints — the one read the reconcile makes |
| `PREFS_RC` / `PREFS_ERR` | make that read fail, with that on stderr |
| `FWD_V4` / `FWD_V6` | the two `/proc/sys` forwarding values; unset `FWD_V4` to make the read fail |
| `$CALLS` | every `tailscale set` invocation, one per line, so the suite can assert on the arguments |

`cat` is stubbed for the two procfs paths this role reads and execs the real `cat` for everything
else, so having it on `PATH` cannot change any other task's behaviour.

What is covered, and why each case is here rather than as a comfort:

- **A host that declares nothing is not touched.** The default is `null`, not `[]`, and this is the
  case that difference exists for: every host that runs this role and has never heard of the
  variable — `gateway`, `electro`, `kvm01` — must keep whatever it advertises today.
- **Adding, and adding a second route.** `tailscale set --advertise-routes` replaces the whole set,
  so sending only the new route would withdraw the old one. Asserted on the exact argument.
- **The same set in a different order is a no-op.** Order is not part of the declaration; without
  the sort the reconcile would report `changed` on every play forever.
- **An explicit empty list clears.** The other half of the `null` vs `[]` contract.
- **The exit-node trap.** `--advertise-exit-node` is stored in *this same preference*, as
  `0.0.0.0/0` plus `::/0`. A host that is an exit node and declares any subnet route would stop
  being one — silently, during an unrelated play. Refused, naming both routes and how to keep them.
- **Forwarding.** A subnet router that cannot forward advertises a route into a black hole: traffic
  arrives, the kernel drops it, and the symptom is a timeout with nothing logged. IPv6 is required
  only when an IPv6 route is declared, and *withdrawing* requires no forwarding at all — refusing
  there would trap the host this is trying to unstick.
- **The daemon does not answer.** Silence is not evidence that nothing is advertised. Without this,
  a declaration of `[]` would sail past an unreachable `tailscaled` and withdraw a live route.

Every case was checked by mutation: deleting the guard, the sort, the exit-node assert or the
forwarding assert each turns assertions red.
