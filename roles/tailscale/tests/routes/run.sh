#!/bin/bash
# Offline tests for the Tailscale subnet-route reconcile. `tailscale` and `cat` are stubs fed by
# environment variables, so these run anywhere — no tailnet, no daemon, no root.
#
# What they guard is a set of failures that are all silent. A withdrawn route, an exit node that
# stopped being one, a route advertised by a host that cannot forward: none of them produce an
# error anywhere, they produce a timeout somewhere else, days later. Every case below is one of
# those turned into a refusal or a no-op.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
COLL="$(mktemp -d)"; mkdir -p "$COLL/ansible_collections/ongres"
ln -s "$(cd "$S/../../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
TMPD="$(mktemp -d)"
trap 'rm -rf "$COLL" "$TMPD"' EXIT
export ANSIBLE_COLLECTIONS_PATH="$COLL"
export PATH="$S/bin:$PATH"
export CALLS="$TMPD/calls"
pass=0; fail=0

PREFS() { printf '{"Hostname":"probe","AdvertiseRoutes":%s,"WantRunning":true}' "$1"; }

# run <expect: ok|fail> <needle-in-output> -e ...
run() {
  local expect="$1" needle="$2"; shift 2
  : > "$CALLS"
  ansible-playbook -i localhost, "$S/routes.yml" "$@" >"$TMPD/out.txt" 2>&1
  # rc on its own line: `local got=ok` would overwrite $? with local's own status and every case
  # would read as a pass.
  local rc=$?
  local got=ok; [ $rc -ne 0 ] && got=fail
  local why=""
  [ "$got" != "$expect" ] && why="expected $expect, got $got"
  [ -z "$why" ] && [ -n "$needle" ] && ! grep -qF "$needle" "$TMPD/out.txt" && why="missing: $needle"
  if [ -z "$why" ]; then pass=$((pass+1)); printf '  ok   %s\n' "$DESC"
  else fail=$((fail+1)); printf '  FAIL %s — %s\n' "$DESC" "$why"; sed -n '1,30p' "$TMPD/out.txt"; fi
}

check() {  # check <description> <condition-as-string>
  if eval "$2"; then pass=$((pass+1)); printf '  ok   %s\n' "$1"
  else fail=$((fail+1)); printf '  FAIL %s\n' "$1"; fi
}


# The whole reason the default is `~` and not `[]`: a host that says nothing must be left alone,
# including every host that already advertises something this repo has never heard of.
echo "== a host that declares nothing is not touched =="
DESC="undeclared: no prefs read, no set"
PREFS_JSON="$(PREFS '["10.9.0.0/24"]')" FWD_V4=1 run ok "" -e '{}'
check "nothing was set"                   '[ ! -s "$CALLS" ]'
check "and it did not even look"          '! grep -q "Read the subnet routes" "$TMPD/out.txt" || grep -q "skipping" "$TMPD/out.txt"'

echo "== adding a route =="
DESC="a declared route is advertised"
PREFS_JSON="$(PREFS null)" FWD_V4=1 run ok "" \
  -e '{"tailscale_advertise_routes": ["192.168.0.28/32"]}'
check "set with exactly that route"       'grep -qFx -- "--advertise-routes=192.168.0.28/32" "$CALLS"'
check "and it said approval is needed"    'grep -q "APPROVE IT" "$TMPD/out.txt"'

DESC="already advertised is a no-op"
PREFS_JSON="$(PREFS '["192.168.0.28/32"]')" FWD_V4=1 run ok "" \
  -e '{"tailscale_advertise_routes": ["192.168.0.28/32"]}'
check "nothing was set"                   '[ ! -s "$CALLS" ]'
check "and reported no change"            'grep -q "changed=0" "$TMPD/out.txt"'

# Order is not part of the declaration — a list written in a different order is the same set, and
# re-running `tailscale set` on every play would report changed forever.
DESC="the same set in a different order is a no-op"
PREFS_JSON="$(PREFS '["10.9.0.0/24","192.168.0.28/32"]')" FWD_V4=1 run ok "" \
  -e '{"tailscale_advertise_routes": ["192.168.0.28/32", "10.9.0.0/24"]}'
check "nothing was set"                   '[ ! -s "$CALLS" ]'

DESC="adding a second route sends BOTH, not just the new one"
PREFS_JSON="$(PREFS '["10.9.0.0/24"]')" FWD_V4=1 run ok "" \
  -e '{"tailscale_advertise_routes": ["10.9.0.0/24", "192.168.0.28/32"]}'
check "both in one --advertise-routes"    'grep -qFx -- "--advertise-routes=10.9.0.0/24,192.168.0.28/32" "$CALLS"'

echo "== withdrawing =="
DESC="an explicit empty list clears the advertisement"
PREFS_JSON="$(PREFS '["10.9.0.0/24"]')" FWD_V4=1 run ok "" \
  -e '{"tailscale_advertise_routes": []}'
check "cleared with an empty value"       'grep -qFx -- "--advertise-routes=" "$CALLS"'

DESC="an empty list on a host advertising nothing is a no-op"
PREFS_JSON="$(PREFS null)" FWD_V4=1 run ok "" -e '{"tailscale_advertise_routes": []}'
check "nothing was set"                   '[ ! -s "$CALLS" ]'

# `--advertise-exit-node` IS this preference (0.0.0.0/0 + ::/0). Without this guard, declaring a
# subnet route on an exit node would stop it being one, silently, on an unrelated play.
echo "== the exit-node trap =="
DESC="a declaration that would drop exit-node status is refused"
PREFS_JSON="$(PREFS '["0.0.0.0/0","::/0"]')" FWD_V4=1 FWD_V6=1 run fail "it is an EXIT NODE" \
  -e '{"tailscale_advertise_routes": ["192.168.0.28/32"]}'
check "and nothing was set"               '[ ! -s "$CALLS" ]'

DESC="the refusal names both routes and how to keep them"
PREFS_JSON="$(PREFS '["0.0.0.0/0","::/0"]')" FWD_V4=1 run fail "add 0.0.0.0/0 and ::/0 to the list" \
  -e '{"tailscale_advertise_routes": ["192.168.0.28/32"]}'

DESC="keeping exit-node status while adding a route is allowed"
PREFS_JSON="$(PREFS '["0.0.0.0/0","::/0"]')" FWD_V4=1 FWD_V6=1 run ok "" \
  -e '{"tailscale_advertise_routes": ["0.0.0.0/0", "::/0", "192.168.0.28/32"]}'
check "all three advertised"              'grep -qF -- "192.168.0.28/32" "$CALLS"'

echo "== forwarding =="
DESC="a subnet route on a host that cannot forward is refused"
PREFS_JSON="$(PREFS null)" FWD_V4=0 run fail "net.ipv4.ip_forward=0" \
  -e '{"tailscale_advertise_routes": ["192.168.0.28/32"]}'
check "and nothing was set"               '[ ! -s "$CALLS" ]'

DESC="the refusal names the role that owns the sysctl"
PREFS_JSON="$(PREFS null)" FWD_V4=0 run fail "ongres.linux.sysctl" \
  -e '{"tailscale_advertise_routes": ["192.168.0.28/32"]}'

# IPv4 forwarding is enough for an IPv4 route; demanding IPv6 as well would refuse a correct host.
DESC="IPv6 forwarding is not required for an IPv4-only route"
PREFS_JSON="$(PREFS null)" FWD_V4=1 FWD_V6=0 run ok "" \
  -e '{"tailscale_advertise_routes": ["192.168.0.28/32"]}'

DESC="but it IS required once an IPv6 route is declared"
PREFS_JSON="$(PREFS null)" FWD_V4=1 FWD_V6=0 run fail "net.ipv6.conf.all.forwarding=0" \
  -e '{"tailscale_advertise_routes": ["fd00::/64"]}'

# Withdrawing needs no forwarding at all — refusing here would trap a host it is trying to fix.
DESC="clearing routes does not require forwarding"
PREFS_JSON="$(PREFS '["10.9.0.0/24"]')" FWD_V4=0 run ok "" -e '{"tailscale_advertise_routes": []}'
check "cleared anyway"                    'grep -qFx -- "--advertise-routes=" "$CALLS"'

# A daemon that will not answer is not evidence that nothing is advertised. Treating silence as an
# empty set would let a declaration of `[]` sail through and withdraw a route that is still live.
echo "== the daemon does not answer =="
DESC="an unreadable prefs read is refused, not treated as empty"
PREFS_RC=1 PREFS_ERR="failed to connect to local tailscaled" FWD_V4=1 \
  run fail "Refusing to continue" -e '{"tailscale_advertise_routes": []}'
check "and nothing was set"               '[ ! -s "$CALLS" ]'

DESC="the refusal quotes what the daemon said"
PREFS_RC=1 PREFS_ERR="failed to connect to local tailscaled" FWD_V4=1 \
  run fail "failed to connect to local tailscaled" -e '{"tailscale_advertise_routes": []}'

echo "== the reconcile can be switched off wholesale =="
DESC="tailscale_manage_routes only gates the include, not this file"
PREFS_JSON="$(PREFS null)" FWD_V4=1 run ok "" \
  -e '{"tailscale_advertise_routes": ["192.168.0.28/32"], "tailscale_manage_routes": false}'
check "so entering here still reconciles" 'grep -qF -- "192.168.0.28/32" "$CALLS"'

# The reads are what --check exists to run. Skipped, they answered nothing, and "Require the Tailscale
# preferences to be readable" stopped every check of a host that declares routes (the rack's
# --check, 2026-10-21). In check mode the reads run; only `tailscale set` does not.
echo "== check mode =="
DESC="check mode: already advertised passes"
PREFS_JSON="$(PREFS '["192.168.0.28/32"]')" FWD_V4=1 run ok "changed=0" --check \
  -e '{"tailscale_advertise_routes": ["192.168.0.28/32"]}'
check "nothing was set"                   '[ ! -s "$CALLS" ]'

# `command` has no check mode of its own, so the apply shows as skipped, not changed: the run
# passes and the route is left alone.
DESC="check mode: a new route passes and is not set"
PREFS_JSON="$(PREFS null)" FWD_V4=1 run ok "" --check \
  -e '{"tailscale_advertise_routes": ["192.168.0.28/32"]}'
check "nothing was set"                   '[ ! -s "$CALLS" ]'

echo; echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ]
