#!/bin/bash
# Offline test suite for the host OVN route checker shipped by ongres.linux.incus.
#
# `ip`, `incus`, `logger` and `sleep` are stubs on `PATH`, so the suite exercises the real script
# against a routing table and an Incus daemon it fully controls, on a machine with neither.
#
# The script under test is RENDERED by Ansible from the real template, so what runs here is what
# ships. `sleep` is stubbed because the script deliberately retries the network lookup at boot.
S="$(cd "$(dirname "$0")" && pwd)"
TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT
export PATH="$S/bin:$PATH"
pass=0; fail=0

ansible-playbook -i localhost, "$S/render.yml" -e out_dir="$TMPD" >"$TMPD/render.log" 2>&1 || {
  echo "FAILED to render the template:"; cat "$TMPD/render.log"; exit 1
}
SCRIPT="$TMPD/incus-host-route-check"
PROM="$TMPD/incus_ovn_host_routes.prom"
COUNT="$TMPD/repairs.count"
export CALLS="$TMPD/calls" LOGS="$TMPD/logs"

# One managed OVN network, as `incus network list --all-projects --format json` really returns it
# (verified against a live non-seed member, 2026-09-22; the `project` field was confirmed present).
net() {  # net <name> <ipv4.address> <uplink> [type] [managed] [project]
  printf '{"name":"%s","type":"%s","managed":%s,"project":"%s","config":{"ipv4.address":"%s","volatile.network.ipv4.address":"%s"}}' \
    "$1" "${4:-ovn}" "${5:-true}" "${6:-default}" "$2" "$3"
}

check() {  # check <description> <condition-as-string>
  if eval "$2"; then
    pass=$((pass + 1)); printf '  ok   %s\n' "$1"
  else
    fail=$((fail + 1)); printf '  FAIL %s\n' "$1"
  fi
}

reset() { rm -f "$COUNT" "$PROM" "$CALLS" "$LOGS"; : > "$CALLS"; : > "$LOGS"; }
metric() { grep -F "$1" "$PROM"; }

echo "== the route is already there =="
reset
NETS_JSON="[$(net ovn0 10.252.0.1/24 192.168.0.16)]" \
  IP_ROUTE_SHOW='10.252.0.0/24 via 192.168.0.16 dev enp1s0' "$SCRIPT"
check "present=1"                 'metric "destination=\"10.252.0.0/24\",nexthop=\"192.168.0.16\"} 1" >/dev/null'
check "success=1"                 'metric "incus_ovn_host_route_check_success 1" >/dev/null'
check "the subnet, not the gateway, is what got checked" '! grep -q "10.252.0.1/24" "$PROM"'
check "nothing was replaced"      '[ ! -s "$CALLS" ]'
check "repairs stays 0"           'metric "incus_ovn_host_route_repairs_total 0" >/dev/null'

echo "== the route is missing =="
reset
NETS_JSON="[$(net ovn0 10.252.0.1/24 192.168.0.16)]" IP_ROUTE_SHOW='' "$SCRIPT"
check "present=0 before the repair" 'metric "destination=\"10.252.0.0/24\",nexthop=\"192.168.0.16\"} 0" >/dev/null'
check "it was replaced"             'grep -qF "replace 10.252.0.0/24 via 192.168.0.16" "$CALLS"'
check "the repair was counted"      'metric "incus_ovn_host_route_repairs_total 1" >/dev/null'
check "success stays 1"             'metric "incus_ovn_host_route_check_success 1" >/dev/null'
check "the repair was logged"       'grep -q "re-added host route" "$LOGS"'

# The case an OVN rebuild produces: the prefix is there, so a check on the destination alone would
# call it correct, and every packet would go to an address that is no longer the router.
echo "== the route is there with a stale nexthop =="
reset
NETS_JSON="[$(net ovn0 10.252.0.1/24 192.168.0.20)]" \
  IP_ROUTE_SHOW='10.252.0.0/24 via 192.168.0.16 dev enp1s0' "$SCRIPT"
check "present=0"                  'metric "nexthop=\"192.168.0.20\"} 0" >/dev/null'
check "replaced with the new hop"  'grep -qF "replace 10.252.0.0/24 via 192.168.0.20" "$CALLS"'

# A daemon that will not answer is NOT evidence that a route is missing. Emitting a 0 here would
# send someone after a routing problem that may not exist.
echo "== incusd does not answer =="
reset
NETS_JSON='' IP_ROUTE_SHOW='10.252.0.0/24 via 192.168.0.16 dev enp1s0' "$SCRIPT"
check "success=0"                  'metric "incus_ovn_host_route_check_success 0" >/dev/null'
check "no present series at all"   '! grep -q "incus_ovn_host_route_present{" "$PROM"'
check "the table was not touched"  '[ ! -s "$CALLS" ]'
check "and it said why"            'grep -q "could not read the OVN networks" "$LOGS"'

echo "== incusd answers with junk =="
reset
NETS_JSON='not json at all' IP_ROUTE_SHOW='' "$SCRIPT"
check "success=0"                  'metric "incus_ovn_host_route_check_success 0" >/dev/null'
check "the table was not touched"  '[ ! -s "$CALLS" ]'

echo "== the kernel refuses the route =="
reset
NETS_JSON="[$(net ovn0 10.252.0.1/24 192.168.0.16)]" IP_ROUTE_SHOW='' IP_REPLACE_RC=2 "$SCRIPT"
check "success=0"                  'metric "incus_ovn_host_route_check_success 0" >/dev/null'
check "present is still reported 0" 'metric "incus_ovn_host_route_present{network=\"ovn0\",project=\"default\",destination=\"10.252.0.0/24\",nexthop=\"192.168.0.16\"} 0" >/dev/null'
check "a failed repair is NOT counted" 'metric "incus_ovn_host_route_repairs_total 0" >/dev/null'
check "and it said so"             'grep -q "FAILED to add host route" "$LOGS"'

echo "== two OVN networks =="
reset
NETS_JSON="[$(net ovn0 10.252.0.1/24 192.168.0.16),$(net ovn1 10.253.0.1/24 192.168.0.17)]" \
  IP_ROUTE_SHOW='' "$SCRIPT"
check "both reported"              '[ "$(grep -c "incus_ovn_host_route_present{" "$PROM")" -eq 2 ]'
check "both replaced"              '[ "$(wc -l < "$CALLS")" -eq 2 ]'
check "both repairs counted"       'metric "incus_ovn_host_route_repairs_total 2" >/dev/null'

# Bridge and unmanaged networks have no uplink to route via; they must be skipped, not guessed at.
echo "== non-OVN and unmanaged networks are skipped =="
reset
NETS_JSON="[$(net incusbr0 10.251.91.1/24 192.168.0.16 bridge),$(net ovnX 10.254.0.1/24 192.168.0.18 ovn false)]" \
  IP_ROUTE_SHOW='' "$SCRIPT"
check "neither is reported"        '! grep -q "incus_ovn_host_route_present{" "$PROM"'
check "the table was not touched"  '[ ! -s "$CALLS" ]'
check "success=0 (nothing to check)" 'metric "incus_ovn_host_route_check_success 0" >/dev/null'

echo "== ipv4.address none =="
reset
NETS_JSON="[$(net ovn0 none 192.168.0.16)]" IP_ROUTE_SHOW='' "$SCRIPT"
check "skipped, not parsed as a subnet" '! grep -q "incus_ovn_host_route_present{" "$PROM"'
check "the table was not touched"  '[ ! -s "$CALLS" ]'

# The case this suite exists for since the network moved projects: a network in `capn` must be
# routed exactly like one in `default`, and must be labelled with the project it is actually in.
echo "== a network in a non-default project =="
reset
NETS_JSON="[$(net ovn0 10.252.0.1/24 192.168.0.16 ovn true capn)]" IP_ROUTE_SHOW='' "$SCRIPT"
check "routed the same"            'grep -qF "replace 10.252.0.0/24 via 192.168.0.16" "$CALLS"'
check "labelled with its project"  'metric "project=\"capn\"" >/dev/null'
check "success=1"                  'metric "incus_ovn_host_route_check_success 1" >/dev/null'

echo "== the repair counter survives across runs =="
reset
for _ in 1 2 3; do
  NETS_JSON="[$(net ovn0 10.252.0.1/24 192.168.0.16)]" IP_ROUTE_SHOW='' "$SCRIPT"
done
check "three repairs counted"      'metric "incus_ovn_host_route_repairs_total 3" >/dev/null'
check "and it persisted to disk"   '[ "$(cat "$COUNT")" = "3" ]'

echo "== a run that checks nothing still publishes =="
reset
NETS_JSON='[]' "$SCRIPT"; rc=$?
# `rc` captured OUTSIDE check, because `$?` evaluated inside it would report the previous command
# in check's own context and pass regardless — worse than having no assertion at all.
check "exits 0 anyway"             '[ "$rc" -eq 0 ]'
check "success=0"                  'metric "incus_ovn_host_route_check_success 0" >/dev/null'
check "a timestamp is still published" 'metric "incus_ovn_host_route_check_timestamp_seconds" >/dev/null'

echo; echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ]
