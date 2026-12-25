# unifi_network offline tests

`./run.sh` — no controller, no credentials, no HTTP. Every case sets
`unifi_network_config_override`, which replaces the two API calls with a literal list of network
objects shaped like what `rest/networkconf` returns (`name`, `dhcpd_start`, `dhcpd_stop`).

Coverage worth keeping if you extend this: the **boundary conditions**. A pool that starts exactly
on the block's last address, or ends exactly on its first, overlaps — those two are the cases an
off-by-one in the comparison would pass. There is also a regression case for the rack's real
pre-2026-09-14 pool (`.6-.254`), which must fail.

Addresses are compared as integers, converted arithmetically rather than with `zip`/`map`. Jinja's
`product` filter is the **Cartesian product**, not multiplication — using it here produced a
silently wrong comparison until the boundary tests caught it.
