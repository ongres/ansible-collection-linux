# capn_shape_guard tests

Offline. `incus` is a stub fed by a JSON fixture, so these run anywhere — no rack, no Incus, no
cluster — and they exercise the decisions the role exists to make.

```bash
./run.sh          # 18 cases; exits non-zero if any fail
```

The stub reads `$INCUS_FIXTURE` for `incus list` and `$INCUS_VERSION` for `incus version`. Fixtures
mirror shapes seen on the real rack, including the control-plane load balancer, which is an LXC
**container in both shapes** and must never be counted as a node — that exclusion is what
`lbonly.json` and `vm.json` check.

What is covered: both block directions (deployed VMs asked for containers and the reverse), the
greenfield pass, an LB-only project still counting as greenfield, a privileged/unprivileged change,
a stamp that disagrees with Incus, a stale stamp left by an unfinished teardown, both prerequisite
asserts (Incus version for unprivileged, VM-only StorageClass), the argument validation, and the
stamp writer.

The play runs the role against `localhost` with vars passed as `-e`, so a failure prints the same
message an operator would see.
