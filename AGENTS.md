# Agent Instructions


## Adding or Removing Roles

When a role is added, removed, or renamed:

1. **README.md** must be updated:
   - Add/remove the role from the **Roles** table (`## Roles` section)
   - Add/remove matching entry from the **Playbooks** table (`## Playbooks` section)
   - Add/remove a **Role Variables** subsection (`## Role Variables` section) documenting all variables from `defaults/main.yml`
   - Update the **Requirements** section if the role introduces a new external dependency

2. **Playbook** must be created/removed under `playbooks/`:
   - One playbook per role, using `hosts: all`, `become: true`, and no variables
