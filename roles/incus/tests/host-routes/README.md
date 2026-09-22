# host-routes tests

Offline. `ip`, `incus`, `logger` and `sleep` are stubs on `PATH`, so these run anywhere — no rack,
no Incus, no root, no routing table worth breaking.

```bash
./run.sh          # 27 assertions; exits non-zero if any fail
```

The script under test is **rendered by Ansible from the real template** (`render.yml`), not
hand-substituted, so the suite tests what ships. `sleep` is stubbed because the script deliberately
retries the nexthop lookup five times at boot, when incusd may still be starting.

The stubs read:

| Variable | Effect |
|---|---|
| `NEXTHOP` / `NEXTHOP_<net>` | what `incus network get <net> volatile.network.ipv4.address` returns; empty means the daemon answered with nothing |
| `IP_ROUTE_SHOW` | what `ip -4 route show <dest>` prints |
| `IP_REPLACE_RC` | exit status of `ip route replace` |
| `$CALLS`, `$LOGS` | every replace attempt and every `logger` line, so the suite can assert on both |

What is covered, and why each case is here rather than as a comfort:

- **Route present** — and that the *subnet* was checked, not the declared gateway address. Getting
  `10.252.0.1/24` into the route would be a silent wrong answer.
- **Route missing** — repaired, counted, and logged.
- **Route present with a stale nexthop** — the shape an OVN rebuild produces. A check on the
  destination alone calls this correct, and every packet then goes to an address that is no longer
  the router.
- **incusd does not answer** — `check_success 0`, **no** `present` series, and the routing table
  untouched. Reporting 0 here would read as "the route is missing" and send someone after a
  problem that may not exist.
- **The kernel refuses the route** — `check_success 0`, and the repair counter does **not** move.
  A counter that advances on failed repairs cannot be alerted on.
- **One good network, one unreadable** — a per-network failure must not suppress the network that
  is fine, nor let the run report success.
- **The counter persists across runs** — it is a counter, not a gauge.
- **No state file** — exits 0 and still publishes a timestamp, so a checker that cannot check is
  distinguishable from one that is not running.

The suite has been mutation-checked: making the script always report `check_success 1` produces
four failures.
