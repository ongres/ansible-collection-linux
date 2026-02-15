# Ansible Collection: ongres.linux

Ansible Galaxy collection of roles for Linux post-installation automation. Designed for Ubuntu 24.04+ but may work on other Debian-based distributions.

Each role is a self-contained unit that can be cherry-picked per device. The collection ships 1:1 playbooks for every role, so you can either `import_playbook` from your own playbooks or invoke them directly.


## Requirements

- Ansible >= 2.14
- Target OS: Ubuntu 24.04+ (some roles are distribution-agnostic)


## Installation

```bash
ansible-galaxy collection install ongres.linux
```

Or add to your `requirements.yml`:

```yaml
collections:
  - name: ongres.linux
```


## Roles

| Role | Purpose |
|------|---------|
| `ubuntu_uutils_fix` | Replace buggy uutils with GNU coreutils (Ubuntu 25.10+) |
| `firmware_upgrade` | Update firmware via fwupdmgr (LVFS) |


## Usage

Run a role directly via its bundled playbook:

```bash
ansible-playbook -i inventory ongres.linux.<role_name> \
  -e "ansible_host=192.168.1.10"
```

Or import into your own playbook:

```yaml
- import_playbook: ongres.linux.<role_name>
```

To target a subset of hosts, pass `-e target=groupname`:

```bash
ansible-playbook -i inventory ongres.linux.<role_name> \
  -e target=pcs -e "ansible_host=192.168.1.10"
```


## Playbooks

Every role has a matching playbook under `playbooks/`. Each playbook:

- Uses `hosts: '{{ target | default("all") }}'` so consumers can narrow scope
- Sets `become: true` at the play level (individual role tasks do not escalate)
- Sets no variables — all defaults come from the role's `defaults/main.yml`


## Role Variables


### ubuntu_uutils_fix

No configurable variables. Automatically detects Ubuntu 25.10+ and replaces buggy uutils with GNU coreutils.


### firmware_upgrade

No configurable variables. Automatically detects if `fwupdmgr` is available and applies firmware updates.

> **Note:** Laptops require a charger attached for firmware updates.


## Design Principles

1. **All variables are prefixed** with the role name to avoid collisions when composing roles.
2. **`become: true` is set at the playbook level only.** Role tasks never escalate privileges themselves, so you can compose roles freely in your own plays.
3. **Role defaults are opinionated** (Ansible precedence level 2 — easily overridable from inventory, `group_vars`, or `-e`).
4. **Playbooks set no variables.** All configuration comes from role defaults or the consumer.
5. **One playbook per role** for maximum cherry-picking flexibility.
6. **`nix-install` is not wrapped** in this collection. It remains an external dependency managed by the consumer.


## License

Apache-2.0
