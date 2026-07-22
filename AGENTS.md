# Agent Instructions


## Adding or Removing Roles

When a role is added, removed, or renamed:

1. **`docs/roles/<role_name>.md`** must be created/updated/removed with the role's description, variables table, and usage examples

2. **`README.md`** must be updated:
   - Add/remove a row in the **Roles** table (`## Roles` section) with Purpose, Playbook link, and Docs link
   - Update the **Requirements** section if the role introduces a new external dependency

3. **Playbook** must be created/removed under `playbooks/`:
   - One playbook per role, using `hosts: all`, `become: true`, and no variables


## Documentation

- Do **not** enumerate package list defaults in `docs/roles/*.md` variable tables — they drift out of sync as lists grow. Write *(see [defaults](../../roles/<role_name>/defaults/main.yml))* linking to the source instead.
