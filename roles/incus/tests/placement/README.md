# placement scriptlet offline tests

`./run.sh` — renders `placement.star.j2` and execs it as Python against stubbed Incus builtins
(`get_cluster_member_resources`, `get_instances`, `set_target`, `fail`, …). Cases live in
`cases.json`; the fixture mirrors the real rack — `eros` and `thanatos` as arm64 twins, `yang` as
the roomier amd64 member — because the interesting bugs are about which of those wins.

**What it cannot catch, and this is not hypothetical.** The first version of this harness stubbed
`get_instances` with the arguments the scriptlet was passing rather than the ones Incus takes. All
twelve cases passed and the scriptlet did nothing on hardware. The stubs now mirror the real
signature — `(project, location)`, project first — so a wrong-order call gets `[]` here exactly as
it does on a cluster. **A stub that agrees with the code under test proves nothing.**

Starlark is also not Python. It rejects things Python accepts (`while`,
recursion, some augmented assignment), and the stubs assert the *shape* of Incus's marshalled
objects rather than verifying it. Keep the scriptlet inside the shared subset, and still apply it
to a real cluster once before trusting it.

**The cases that matter most** are the ones asserting that spread-group peers beat free RAM.
Inverting those two comparisons is the natural way to write this wrong, it looks correct, and it
reproduces exactly the failure the gate exists to prevent — a whole control-plane quorum on the
roomiest member. Three cases fail if you invert them; check that they still do before trusting a
change here.
