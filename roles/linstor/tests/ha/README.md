# `roles/linstor` — controller HA

Offline tests for `tasks/ha.yml`. No DRBD, no systemd, no root: `systemctl` is a stub on `PATH`
(`ansible.builtin.systemd_service` shells out to it) and every path the task file writes is a
variable pointed into a temp directory.

Run: `./run.sh`

## What the stub reports, and why it matters

| Unit | `is-enabled` | `ActiveState` |
|---|---|---|
| `linstor-controller` | `enabled` | `inactive` |
| anything else | `disabled` | `inactive` |

**These are not arbitrary.** Ansible's systemd module only calls `enable`/`disable`/`start` when
the unit is not already in the wanted state, so a stub that reports one flat answer makes
assertions pass *vacuously* — the module does nothing, and the suite sees no call either way. Both
of these were caught by mutation testing while writing the suite:

- reporting every unit as `enabled` made "drbd-reactor IS enabled" pass with the module doing
  nothing;
- reporting every unit as `active` made "the controller is given no state to be in" pass **with
  `state: started` present in the task file** — the exact bug the check exists to catch.

The states above model a **standby**: a candidate that drbd-reactor has not promoted. That is the
node where a declared `state: started` would start a second controller, so it is the right thing
to model.

## The mutations this suite is known to catch

| Mutation | Result |
|---|---|
| Remove the device gate so HA always configures | 4 failures |
| Silence the "conversion not run yet" report | 1 failure |
| `enabled: true` on the controller instead of `false` | 1 failure |
| Add `state: started` to the controller | 1 failure |

A suite that passes both before and after a change proves nothing. If you add a check here, break
the code on purpose and confirm it goes red.

## What is deliberately not tested

The conversion itself — creating the DRBD resource, `mkfs`, moving `/var/lib/linstor`. That is
`linstor-controller-ha-setup`'s job, it runs once, and it is stateful; `tasks/ha.yml` is gated on
its result rather than reproducing it.
