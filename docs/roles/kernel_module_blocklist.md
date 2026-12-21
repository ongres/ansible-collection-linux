# kernel_module_blocklist

Stops kernel modules from ever loading, as a mitigation for a kernel bug that has no fixed kernel yet.
Each listed module gets `install <m> /bin/false` and `blacklist <m>` in
`/etc/modprobe.d/ongres-blocklist.conf`. `blacklist` alone is not enough: it only stops autoloading
by alias, and another module's dependency still loads it (bonding loads `tls`). A blocked module that
is loaded and unused is unloaded at once; one in use is reported and stays until the next reboot.

First use: `tls`, for CVE-2026-145930 ("Dirty Wrap", kTLS page-cache write, public root PoC), which
is unfixed in Ubuntu 7.0.0-48. Remove the entry once the fixed kernel is running.


## Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `kernel_module_blocklist` | `[]` | Module names to block; empty removes the file |
| `kernel_module_blocklist_path` | `/etc/modprobe.d/ongres-blocklist.conf` | The modprobe file |
| `kernel_module_blocklist_pikvm` | `false` | Wrap the write in PiKVM's `rw`/`ro` (read-only root filesystem) |


## Example

```yaml
- hosts: all
  become: true
  roles:
    - role: ongres.linux.kernel_module_blocklist
      vars:
        kernel_module_blocklist: [tls]
```


## Notes

- Kernel TLS offload (`kTLS`) stops working; userspace TLS (OpenSSL, Go, Java) does not use it unless
  configured to. DRBD's `tls` transport needs it.
