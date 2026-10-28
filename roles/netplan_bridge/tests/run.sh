#!/bin/bash
# Offline test suite for ongres.linux.netplan_bridge. `ip`, `netplan` and `ping` are stubs, so
# nothing here touches a real network. Tests the CHECKOUT, not whatever is installed.
S="$(cd "$(dirname "$0")" && pwd)"
COLL="$(mktemp -d)"
mkdir -p "$COLL/ansible_collections/ongres"
ln -s "$(cd "$S/../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
TMPD="$(mktemp -d)"
trap 'rm -rf "$COLL" "$TMPD"' EXIT
export PATH="$S/bin:$PATH"
export ANSIBLE_COLLECTIONS_PATH="$COLL"
export ANSIBLE_STDOUT_CALLBACK=default
export ANSIBLE_NOCOLOR=1
pass=0; fail=0

run() {  # run <name> <expect: ok|fail> <needle-in-output-or-empty> <extra -e / env ...>
  local name="$1" expect="$2" needle="$3"; shift 3
  rm -f "$TMPD/out.yaml"
  NETPLAN_OUT="$TMPD/out.yaml" ansible-playbook -i localhost, "$S/test.yml" "$@" \
    >"$TMPD/log.txt" 2>&1
  local rc=$? got=ok
  [ $rc -ne 0 ] && got=fail
  if [ "$got" != "$expect" ]; then
    echo "FAIL  $name — expected $expect, got $got (rc=$rc)"; sed -n '1,40p' "$TMPD/log.txt"
    fail=$((fail+1)); return
  fi
  if [ -n "$needle" ] && ! grep -qF "$needle" "$TMPD/log.txt" "$TMPD/out.yaml" 2>/dev/null; then
    echo "FAIL  $name — $expect as expected, but nothing matched: $needle"
    sed -n '1,40p' "$TMPD/log.txt"; fail=$((fail+1)); return
  fi
  echo "ok    $name"; pass=$((pass+1))
}

# NOTE: -e key=<json> hands Ansible a STRING. Structures need the full-JSON form, -e '{"k": ...}'.
B_UPLINK='{"netplan_bridges":[{"name":"br0","interfaces":["enp49s0"]}]}'
B_PRIMARY_OK='{"netplan_bridges":[{"name":"br0","interfaces":["enp1s0"],"dhcp4":true}]}'
B_PRIMARY_BAD='{"netplan_bridges":[{"name":"br0","interfaces":["enp1s0"]}]}'
B_STATIC='{"netplan_bridges":[{"name":"br0","interfaces":["enp1s0"],"addresses":["192.168.0.155/24"]}]}'
B_TWO='{"netplan_bridges":[{"name":"br0","interfaces":["eth0"]},{"name":"br1","interfaces":["eth1","eth2"]}]}'
B_EMPTY='{"netplan_bridges":[]}'
B_LINKLOCAL='{"netplan_bridges":[{"name":"br0","interfaces":["eth0"],"link_local":[]}]}'
B_NONAME='{"netplan_bridges":[{"interfaces":["eth0"]}]}'

echo "--- rendering ---"
run "empty list renders nothing but a header" ok "version: 2"              -e "$B_EMPTY"
run "uplink bridge over a spare NIC"          ok "interfaces: [enp49s0]"   -e "$B_UPLINK"
run "enslaved port gets dhcp4 off"            ok "    enp49s0:"            -e "$B_UPLINK"
run "two bridges, three ports"                ok "interfaces: [eth1, eth2]" -e "$B_TWO"
run "link-local suppression is emitted"       ok 'link-local: []'          -e "$B_LINKLOCAL"
run "static addresses are emitted"            ok '"192.168.0.155/24"'      -e "$B_STATIC"
run "a bridge MAC is emitted, lower-cased"     ok 'macaddress: 38:05:25:34:1a:35' \
    -e '{"netplan_bridges":[{"name":"br0","interfaces":["enp1s0"],"dhcp4":true,"macaddress":"38:05:25:34:1A:35"}]}'

echo "--- disabled interfaces ---"
B_DISABLED='{"netplan_bridges":[{"name":"br0","interfaces":["enp1s0"],"dhcp4":true}],"netplan_bridge_disabled_interfaces":["enp49s0"]}'
DEFAULT_ROUTE_DEV=enp1s0 run "a disabled NIC is held down" ok 'activation-mode: "off"' -e "$B_DISABLED"
DEFAULT_ROUTE_DEV=enp1s0 run "a disabled NIC alone still renders ethernets" ok '    enp49s0:' \
    -e '{"netplan_bridges":[],"netplan_bridge_disabled_interfaces":["enp49s0"]}'
run "a disabled NIC that is a bridge port is refused" fail "names a bridge port" \
    -e '{"netplan_bridges":[{"name":"br0","interfaces":["enp49s0"]}],"netplan_bridge_disabled_interfaces":["enp49s0"]}'
DEFAULT_ROUTE_DEV=enp1s0 run "disabling the only default-route NIC is refused" fail "would strand the host" \
    -e '{"netplan_bridges":[],"netplan_bridge_disabled_interfaces":["enp1s0"]}'

echo "--- the primary-NIC guard ---"
DEFAULT_ROUTE_DEV=enp1s0 run "unaddressed bridge over the default-route NIC is refused" \
    fail "would strand the host" -e "$B_PRIMARY_BAD"
DEFAULT_ROUTE_DEV=enp1s0 run "same bridge with dhcp4 is allowed" \
    ok "" -e "$B_PRIMARY_OK"
DEFAULT_ROUTE_DEV=enp1s0 run "same bridge with static addresses is allowed" \
    ok "" -e "$B_STATIC"
DEFAULT_ROUTE_DEV=enp1s0 run "override lets an unaddressed primary through" \
    ok "" -e "$B_PRIMARY_BAD" -e netplan_bridge_allow_unaddressed_primary=true
DEFAULT_ROUTE_DEV=enp49s0 run "a bridge over a NIC that is NOT the default route is fine" \
    ok "" -e "$B_PRIMARY_BAD"

# A FRESHLY INSTALLED HOST HAS TWO. subiquity writes `dhcp4: true` for every ethernet it finds, so
# a machine with a cabled spare comes up with a default route on both NICs at equal metric.
# Enslaving the spare is safe — the other NIC keeps its address and its default — and the guard
# used to refuse it, which is what stopped eros on 2026-09-29 after its reinstall.
DEFAULT_ROUTE_DEV="enp1s0 enp49s0" run "enslaving one of two default-route NICs is allowed" \
    ok "" -e "$B_PRIMARY_BAD"
# ...but taking BOTH of them is still the stranding case, and must still be refused.
DEFAULT_ROUTE_DEV="enp1s0 enp49s0" run "enslaving every default-route NIC is still refused" \
    fail "ONLY default route" -e '{"netplan_bridges":[{"name":"br0","interfaces":["enp1s0","enp49s0"]}]}'

echo "--- validation ---"
run "a bridge with no name is refused" fail "need a \`name\`" -e "$B_NONAME"
NETPLAN_GENERATE_FAILS=1 run "a configuration that does not parse aborts before apply" \
    fail "stub: parse error" -e "$B_UPLINK"
BRIDGE_DOWN=br0 run "a bridge that does not come up fails the run" \
    fail "" -e "$B_UPLINK"
PING_FAILS=1 run "an unreachable host after apply fails the run" \
    fail "" -e "$B_UPLINK" -e netplan_bridge_verify_host=10.0.0.1

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
