# netplan_bridge offline tests

`./run.sh` — no root, no network, no netplan. `bin/` holds stubs for `ip`, `netplan` and `ping`,
driven by environment variables:

| Variable | Effect |
|---|---|
| `DEFAULT_ROUTE_DEV` | the interface `ip -o route show default` reports (empty = no default route) |
| `BRIDGE_DOWN` | space-separated bridge names `ip -br link show` reports as `DOWN` |
| `NETPLAN_GENERATE_FAILS` | make `netplan generate` fail, as a configuration that does not parse would |
| `PING_FAILS` | make the post-apply reachability check fail |

The suite builds a throwaway collections path pointing at this working tree, so it tests the
checkout rather than whatever is installed.

Note for anyone extending it: `-e key=<json>` hands Ansible a **string**. Structured variables need
the full-JSON form, `-e '{"key": [...]}'` — the whole suite failed on this once.
