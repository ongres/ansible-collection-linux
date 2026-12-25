# sshd

Hardens the OpenSSH server with one drop-in, `/etc/ssh/sshd_config.d/01-ongres.conf`, and leaves the
distribution's `sshd_config` alone. The file sorts first on purpose: sshd keeps the FIRST value it
reads for a keyword, and Ubuntu's cloud-init writes `50-cloud-init.conf` with
`PasswordAuthentication yes`.

What it sets by default: no password or keyboard-interactive login, root by key only, and a key
exchange list with the post-quantum hybrids first (`mlkem768x25519-sha256`, then `sntrup761x25519`).
The role intersects that list with `ssh -Q kex`, so the same list works on OpenSSH 9.x (sntrup761
only, Ubuntu 24.04) and 10.x (ML-KEM, Ubuntu 26.04); it fails if no post-quantum algorithm is left.

The whole effective configuration is checked with `sshd -t` before sshd is reloaded; a drop-in sshd
rejects is removed again. A reload keeps open sessions.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `sshd_dropin_path` | `/etc/ssh/sshd_config.d/01-ongres.conf` | The drop-in |
| `sshd_password_authentication` | `false` | `PasswordAuthentication` |
| `sshd_kbd_interactive_authentication` | `false` | `KbdInteractiveAuthentication` |
| `sshd_permit_root_login` | `prohibit-password` | `PermitRootLogin` |
| `sshd_kex_algorithms` | *(see [defaults](../../roles/sshd/defaults/main.yml))* | `KexAlgorithms`, preferred first; unsupported names are dropped; empty leaves sshd's default |
| `sshd_extra_config` | `[]` | Extra `Keyword value` lines |
| `sshd_pikvm` | `false` | Wrap the write in PiKVM's `rw`/`ro` (read-only root filesystem) |
| `sshd_service` | `ssh`, `sshd` on Arch | The unit reloaded |


## Example

```yaml
- hosts: all
  become: true
  roles:
    - role: ongres.linux.sshd
      vars:
        sshd_pikvm: true
```


## Notes

- **Have a key-based login before applying it.** With password login off, a host whose only way in
  was a password is reachable only from its console.
- **Post-quantum.** Key exchange is what "harvest now, decrypt later" attacks, so it goes first; host
  and user keys stay Ed25519 (OpenSSH's ML-DSA composite keys are experimental).
