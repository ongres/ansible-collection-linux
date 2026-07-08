from __future__ import annotations

DOCUMENTATION = r"""
name: keybase
author: OnGres (@ongres)
version_added: "1.1.0"
short_description: Fetch a secret from Keybase, on demand and memoized per run.
description:
  - Reads a secret value with C(keybase fs read) on the Ansible control node.
  - Intended for keeping secrets out of git - the inventory references a secret by
    name and the value is retrieved from Keybase at run time.
  - Results are cached in-process for the lifetime of the C(ansible-playbook) run, so
    each distinct secret is fetched from Keybase exactly once no matter how many times
    the lookup is referenced. Nothing is written to disk.
  - The lookup runs on the control node and needs the C(keybase) CLI on C(PATH) with a
    running, logged-in Keybase service. It does NOT require the C(/keybase) FUSE mount.
options:
  _terms:
    description:
      - Secret name(s). Resolved to C(<root>/<base>/<name><ext>) unless the term is an
        absolute path beginning with C(/keybase/), in which case it is read verbatim.
    required: true
    type: list
    elements: string
  scope:
    description:
      - Which Keybase namespace to read from.
      - C(team) reads from C(/keybase/team/<team>).
      - C(private) reads from the current user's private folder
        C(/keybase/private/<whoami>) - the Keybase username is resolved automatically
        via C(keybase whoami), so it is never passed in.
    type: string
    choices: [team, private]
    default: team
  team:
    description:
      - Keybase team name used when O(scope=team). Required for team scope; there is no
        default so the lookup stays independent of any particular team or organisation.
    type: string
    env:
      - name: KEYBASE_TEAM
  base:
    description: Sub-directory under the scope root where secrets live. Empty by default.
    type: string
    default: ""
    env:
      - name: KEYBASE_BASE
  ext:
    description: Filename extension appended to relative names (e.g. C(.bcrypt)).
    type: string
    default: ""
notes:
  - "Wrap any task consuming the returned value with C(no_log: true); the value is a secret."
  - "A failed or missing read raises an error and aborts the play (fail-closed) rather than returning an empty value."
"""

EXAMPLES = r"""
# Team secret: /keybase/team/myteam/matteom.bcrypt (team required for scope=team)
password: "{{ lookup('ongres.linux.keybase', 'matteom', team='myteam', ext='.bcrypt') }}"

# Private secret (current user's folder, username resolved automatically):
# /keybase/private/<whoami>/framy.bcrypt
password: "{{ lookup('ongres.linux.keybase', 'framy', scope='private', ext='.bcrypt') }}"

# Nest secrets under a sub-directory via base (or the KEYBASE_BASE env var):
# /keybase/team/myteam/ansible/secrets/ci.token
token: "{{ lookup('ongres.linux.keybase', 'ci', team='myteam', base='ansible/secrets', ext='.token') }}"

# Absolute path is read verbatim, ignoring scope/team/base/ext
token: "{{ lookup('ongres.linux.keybase', '/keybase/team/myteam/AWS/.env') }}"
"""

RETURN = r"""
_raw:
  description: The secret file contents with the trailing newline stripped.
  type: list
  elements: string
"""

from ansible.errors import AnsibleError
from ansible.plugins.lookup import LookupBase
from ansible.utils.display import Display
import subprocess

display = Display()

# Module-level caches persist for the whole ansible-playbook process.
_SECRETS = {}   # resolved keybase path -> secret value
_WHOAMI = {}    # 'user' -> current keybase username


def _keybase(args, what):
    try:
        proc = subprocess.run(
            ["keybase"] + args,
            check=True, capture_output=True, text=True,
        )
    except FileNotFoundError as e:
        raise AnsibleError("keybase CLI not found on the control node (is it installed and on PATH?)") from e
    except subprocess.CalledProcessError as e:
        raise AnsibleError("keybase %s failed: %s" % (what, (e.stderr or "").strip())) from e
    return proc.stdout


def _whoami():
    if "user" not in _WHOAMI:
        user = _keybase(["whoami"], "whoami").strip()
        if not user:
            raise AnsibleError("keybase whoami returned nothing - is the Keybase service running and logged in?")
        _WHOAMI["user"] = user
    return _WHOAMI["user"]


def _read(path):
    if path not in _SECRETS:
        display.vvv("keybase: fetching %s" % path)
        _SECRETS[path] = _keybase(["fs", "read", path], "fs read %s" % path).rstrip("\n")
    else:
        display.vvv("keybase: cache hit %s" % path)
    return _SECRETS[path]


class LookupModule(LookupBase):
    def run(self, terms, variables=None, **kwargs):
        self.set_options(var_options=variables, direct=kwargs)
        scope = self.get_option("scope")
        base = (self.get_option("base") or "").strip("/")
        ext = self.get_option("ext") or ""

        # Resolved lazily: absolute /keybase/ terms are read verbatim and need
        # neither a team nor a whoami lookup.
        root = None

        def scope_root():
            if scope == "team":
                team = self.get_option("team")
                if not team:
                    raise AnsibleError(
                        "keybase lookup: 'team' is required when scope=team "
                        "(pass team=... or set the KEYBASE_TEAM environment variable)"
                    )
                return "/keybase/team/%s" % team
            # 'private' - choices validation guarantees this
            return "/keybase/private/%s" % _whoami()

        results = []
        for term in terms:
            term = str(term)
            if term.startswith("/keybase/"):
                path = term
            else:
                if root is None:
                    root = scope_root()
                segments = [root] + ([base] if base else []) + ["%s%s" % (term, ext)]
                path = "/".join(segments)
            results.append(_read(path))
        return results
