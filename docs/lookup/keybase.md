# keybase (lookup)

Fetch a secret value from [Keybase](https://keybase.io) on the Ansible **control node**, so
secrets stay out of git — the inventory references a secret *by name* and the value is retrieved
at run time via `keybase fs read`.

- **On demand:** evaluated only when the referencing variable is actually used.
- **Memoized:** each distinct secret is fetched from Keybase exactly once per `ansible-playbook`
  run, no matter how many times the lookup is referenced. Nothing is written to disk.
- **Fail-closed:** a failed or missing read raises an error and aborts the play (it never returns
  an empty value).

## Requirements

The `keybase` CLI must be installed on the control node with a running, logged-in service. It uses
the Keybase **service**, so the `/keybase` FUSE mount is *not* required (works on headless hosts).

## Options

| Option | Default | Env | Description |
|--------|---------|-----|-------------|
| `_terms` | — | — | Secret name(s), or an absolute `/keybase/...` path (read verbatim). |
| `scope` | `team` | — | `team` → `/keybase/team/<team>`; `private` → `/keybase/private/<whoami>` (Keybase user resolved automatically). |
| `team` | — (required for `scope=team`) | `KEYBASE_TEAM` | Team name when `scope=team`. No default, so the lookup is not tied to any particular team. |
| `base` | `""` | `KEYBASE_BASE` | Sub-directory under the scope root. Empty by default. |
| `ext` | `""` | — | Extension appended to relative names (e.g. `.bcrypt`). |

A relative name resolves to `<root>/<base>/<name><ext>` (the `/<base>` segment is omitted when
`base` is empty). For example:

- `scope=team`, `team=myteam`, name `matteom`, ext `.bcrypt` → `/keybase/team/myteam/matteom.bcrypt`
- `scope=team`, `team=myteam`, `base=ansible/secrets`, name `matteom`, ext `.bcrypt` → `/keybase/team/myteam/ansible/secrets/matteom.bcrypt`
- `scope=private`, name `framy`, ext `.bcrypt` → `/keybase/private/<whoami>/framy.bcrypt`

## Examples

```yaml
# Team secret (shared server credentials) — team is required for scope=team
password: "{{ lookup('ongres.linux.keybase', 'matteom', team='myteam', ext='.bcrypt') }}"

# Private secret (current operator's own Keybase folder; no username needed)
password: "{{ lookup('ongres.linux.keybase', 'framy', scope='private', ext='.bcrypt') }}"

# Nest secrets under a sub-directory per-call or via env (KEYBASE_BASE)
token: "{{ lookup('ongres.linux.keybase', 'ci', team='myteam', base='ansible/secrets') }}"

# Absolute path is read verbatim (scope/team/base/ext ignored)
awsenv: "{{ lookup('ongres.linux.keybase', '/keybase/team/myteam/AWS/.env') }}"
```

## Guardrails

- Always set `no_log: true` on tasks that consume the returned value.
- Keep secret files flat under the `base` directory, one value per file.
- Confirm the Keybase service is logged in before a run (`keybase status`); an unauthenticated
  service makes the CLI prompt interactively and hang automation.
