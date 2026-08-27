# capn_bootstrap_prep tests

Offline: the prerequisite asserts are disabled by the test play, so no Incus, Docker or CLIs are
needed. Covers the manifest staging and, mainly, the **prune** — including the case that decides
whether a source path containing `../..` prunes correctly or empties the staging area.

```bash
./run.sh
```
