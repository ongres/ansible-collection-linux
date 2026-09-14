#!/bin/bash
# Offline test suite for the instance placement scriptlet. No cluster, no Incus, no Starlark
# runtime: harness.py execs the rendered scriptlet as Python with the Incus builtins stubbed.
#
# That works only while the scriptlet stays inside the subset both languages share — def, for, if,
# dict.get, string methods. It is therefore NOT a substitute for applying it once on hardware,
# which is what proves Starlark accepts it and that the marshalled objects have these shapes.
S="$(cd "$(dirname "$0")" && pwd)"
exec python3 "$S/harness.py" "$S/../../templates/placement.star.j2" "$S/cases.json"
