# capn_bootstrap_prep tests

Offline: the prerequisite asserts are disabled by the test play, so no Incus, Docker or CLIs are
needed. Covers the manifest staging and, mainly, the **prune** — including the regression that
deleted a live host's whole staging area when the source path contained `../..`.

```bash
./run.sh
```
