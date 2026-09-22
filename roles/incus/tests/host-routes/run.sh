#!/bin/bash
# Offline test suite for the host OVN route checker shipped by ongres.linux.incus.
#
# `ip`, `incus`, `logger` and `sleep` are stubs on PATH, so the suite exercises the real script
# against a routing table and an Incus daemon it fully controls, on a machine with neither.
#
# The template is RENDERED by Ansible rather than hand-substituted, so what is tested is what
# ships. `sleep` is stubbed because the script deliberately retries the nexthop lookup at boot.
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
export CALLS="$TMPD/calls" LOGS="$TMPD/logs"

check() {  # check <description> <condition-as-string>
  if eval "$2"; then
    pass=$((pass + 1)); printf '  ok   %s\n' "$1"
  else
    fail=$((fail + 1)); printf '  FAIL %s\n' "$1"
  fi
}

reset() {  # reset [state-file-lines]
  rm -f "$TMPD/routes.tsv" "$TMPD/routes.tsv.repairs" "$PROM" "$CALLS" "$LOGS"
  [ $# -gt 0 ] && printf '%b\n' "$1" > "$TMPD/routes.tsv"
  : > "$CALLS"; : > "$LOGS"
}
metric() { grep -F "$1" "$PROM"; }

echo "== the route is already there =="
reset 'ovn0\t10.252.0.1/24'
NEXTHOP=192.168.0.16 IP_ROUTE_SHOW='10.252.0.0/24 via 192.168.0.16 dev enp1s0' "$SCRIPT"
check "present=1"                 'metric "destination=\"10.252.0.0/24\",nexthop=\"192.168.0.16\"} 1" >/dev/null'
check "success=1"                 'metric "incus_ovn_host_route_check_success 1" >/dev/null'
check "the subnet, not the gateway, is what got checked" '! grep -q "10.252.0.1/24" "$PROM"'
check "nothing was replaced"      '[ ! -s "$CALLS" ]'
check "repairs stays 0"           'metric "incus_ovn_host_route_repairs_total 0" >/dev/null'

echo "== the route is missing =="
reset 'ovn0\t10.252.0.1/24'
NEXTHOP=192.168.0.16 IP_ROUTE_SHOW='' "$SCRIPT"
check "present=0 before the repair" 'metric "destination=\"10.252.0.0/24\",nexthop=\"192.168.0.16\"} 0" >/dev/null'
check "it was replaced"             'grep -qF "replace 10.252.0.0/24 via 192.168.0.16" "$CALLS"'
check "the repair was counted"      'metric "incus_ovn_host_route_repairs_total 1" >/dev/null'
check "success stays 1"             'metric "incus_ovn_host_route_check_success 1" >/dev/null'
check "the repair was logged"       'grep -q "re-added host route" "$LOGS"'

# The case an OVN rebuild produces: the prefix is there, so a check on the destination alone would
# call it correct, and every packet would go to an address that is no longer the router.
echo "== the route is there with a stale nexthop =="
reset 'ovn0\t10.252.0.1/24'
NEXTHOP=192.168.0.20 IP_ROUTE_SHOW='10.252.0.0/24 via 192.168.0.16 dev enp1s0' "$SCRIPT"
check "present=0"                  'metric "nexthop=\"192.168.0.20\"} 0" >/dev/null'
check "replaced with the new hop"  'grep -qF "replace 10.252.0.0/24 via 192.168.0.20" "$CALLS"'

# A nexthop that cannot be read is NOT evidence that the route is missing. Emitting a 0 here would
# send someone after a routing problem that may not exist.
echo "== incusd does not answer =="
reset 'ovn0\t10.252.0.1/24'
NEXTHOP= IP_ROUTE_SHOW='10.252.0.0/24 via 192.168.0.16 dev enp1s0' "$SCRIPT"
check "success=0"                  'metric "incus_ovn_host_route_check_success 0" >/dev/null'
check "no present series at all"   '! grep -q "incus_ovn_host_route_present{" "$PROM"'
check "the table was not touched"  '[ ! -s "$CALLS" ]'
check "and it said why"            'grep -q "no volatile.network.ipv4.address" "$LOGS"'

echo "== the kernel refuses the route =="
reset 'ovn0\t10.252.0.1/24'
NEXTHOP=192.168.0.16 IP_ROUTE_SHOW='' IP_REPLACE_RC=2 "$SCRIPT"
check "success=0"                  'metric "incus_ovn_host_route_check_success 0" >/dev/null'
check "present is still reported 0" 'metric "incus_ovn_host_route_present{network=\"ovn0\",destination=\"10.252.0.0/24\",nexthop=\"192.168.0.16\"} 0" >/dev/null'
check "a failed repair is NOT counted" 'metric "incus_ovn_host_route_repairs_total 0" >/dev/null'
check "and it said so"             'grep -q "FAILED to add host route" "$LOGS"'

echo "== one good network, one unreadable =="
reset 'ovn0\t10.252.0.1/24\novn1\t10.253.0.1/24'
NEXTHOP_ovn0=192.168.0.16 IP_ROUTE_SHOW='10.252.0.0/24 via 192.168.0.16 dev enp1s0' "$SCRIPT"
check "the good one is reported"   'metric "network=\"ovn0\"" >/dev/null'
check "the bad one is not"         '! grep -q "network=\"ovn1\"" "$PROM"'
check "success=0 for the run"      'metric "incus_ovn_host_route_check_success 0" >/dev/null'

echo "== the repair counter survives across runs =="
reset 'ovn0\t10.252.0.1/24'
for _ in 1 2 3; do NEXTHOP=192.168.0.16 IP_ROUTE_SHOW='' "$SCRIPT"; done
check "three repairs counted"      'metric "incus_ovn_host_route_repairs_total 3" >/dev/null'

echo "== no state file yet =="
reset
NEXTHOP=192.168.0.16 "$SCRIPT"; rc=$?
# Captured OUTSIDE check, because `$?` evaluated inside it would report the previous command in
# check's own context and pass regardless — which is worse than having no assertion at all.
check "exits 0 anyway"             '[ "$rc" -eq 0 ]'
check "success=0"                  'metric "incus_ovn_host_route_check_success 0" >/dev/null'
check "a timestamp is still published" 'metric "incus_ovn_host_route_check_timestamp_seconds" >/dev/null'

echo; echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ]
