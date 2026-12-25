#!/usr/bin/env python3
"""Offline harness for placement.star.j2.

The scriptlet is Starlark, but the subset it uses — def, for, if, dict.get, string methods — is
also valid Python, so it can be exec'd here with the Incus builtins stubbed. That buys real
coverage of the selection logic without a cluster, and without a Starlark runtime.

What this CANNOT catch, and the rack smoke test still must: Starlark rejecting syntax Python
accepts (while loops, augmented assignment on globals, recursion), and the real shapes of the
objects Incus marshals. Keep the scriptlet to this subset and both stay true.
"""
import sys, json
from jinja2 import Template


class Obj:
    """Attribute access over nested dicts, the way Starlark marshals Incus API structs."""
    def __init__(self, d):
        for k, v in d.items():
            setattr(self, k, Obj(v) if isinstance(v, dict) and k not in (
                "config", "expanded_config", "expanded_devices") else v)


def run_case(scriptlet_src, case):
    placed, logs = {}, []

    members = case["members"]
    instances = case.get("instances", {})

    env = {
        "get_instance_resources": lambda: Obj(case["need"]),
        "get_cluster_member_resources": lambda n: Obj(members[n]["resources"]),
        "get_cluster_member_state": lambda n: Obj(members[n]["state"]),
        # Signature is (project, location), project first — mirroring Incus exactly. A scriptlet
        # that passes them the other way round gets [] here, just as it does on a real cluster.
        "get_instances": lambda project="", location="": (
            [] if project not in ("", "default") else
            [Obj(i) for i in (instances.get(location, []) if location else
                              [x for v in instances.values() for x in v])]),
        "get_instances_count": lambda *a, **k: 0,
        "log_info": lambda *a: logs.append("".join(str(x) for x in a)),
        "log_warn": lambda *a: logs.append("".join(str(x) for x in a)),
        "log_error": lambda *a: logs.append("".join(str(x) for x in a)),
        "set_target": lambda n: placed.update(target=n),
        "fail": lambda m: (_ for _ in ()).throw(RuntimeError(m)),
    }
    exec(compile(scriptlet_src, "placement.star", "exec"), env)

    request = Obj(case["request"])
    candidates = [Obj({"server_name": n, "architecture": m["architecture"]})
                  for n, m in members.items()]
    try:
        env["instance_placement"](request, candidates)
    except RuntimeError as e:
        return {"failed": str(e), "logs": logs}
    return {"target": placed.get("target"), "logs": logs}


def main():
    tmpl = Template(open(sys.argv[1]).read(), keep_trailing_newline=True)
    cases = json.load(open(sys.argv[2]))
    failures = 0
    for c in cases["cases"]:
        # Rendered PER CASE, so a case can override a render-time variable. The budget map is a
        # Jinja variable baked into the source, not a runtime input, so testing it any other way
        # would mean testing a different scriptlet than the one the role ships.
        src = tmpl.render(**dict(cases["vars"], **c.get("vars", {})))
        got = run_case(src, c)
        want = c["expect"]
        if "target" in want:
            ok = got.get("target") == want["target"]
        elif "target_in" in want:
            ok = got.get("target") in want["target_in"]
        else:
            ok = "failed" in got and want.get("fails_with", "") in got.get("failed", "")
        if ok:
            print("ok    %s" % c["name"])
        else:
            failures += 1
            print("FAIL  %s\n      want %s\n      got  %s" % (c["name"], want, got))
            for line in got["logs"]:
                print("      | %s" % line)
    print("\npassed: %d   failed: %d" % (len(cases["cases"]) - failures, failures))
    sys.exit(1 if failures else 0)


main()
