# `roles/linstor` — resource-group properties

Offline tests for the `properties` of a declared resource group (`tasks/entities.yml`). No LINSTOR,
no root: `linstor` is a stub on `PATH` that logs its arguments and answers `resource-group list`
from a fixture written per case, in the shape the real client returns.

Run: `./run.sh`

## What it checks

| Case | Expected |
|---|---|
| The group exists with none of the declared keys | each key set once, as separate words, the controller option first |
| The group already has them, as LINSTOR stores them (strings) | nothing set: `30` and `"30"` are the same value |
| One value differs, and a key nobody declared is present | only the differing key set; the undeclared one untouched |
| The group does not exist | created, then given its keys |
| The group declares no properties | nothing set |
| Check mode | nothing set; the run names what it would set |

## The mutations this suite is known to catch

| Mutation | Result |
|---|---|
| Compare typed values (drop `\| string`) | 2 failures |
| Set every declared key on every run | 2 failures |
| Drop the controller option from the arguments | 2 failures |

A suite that passes both before and after a change proves nothing. If you add a check here, break
the code on purpose and confirm it goes red.
