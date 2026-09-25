#!/bin/bash
# Offline test suite for the OVN logical-router route checker shipped by ongres.linux.incus.
#
# `incus`, `ovn-nbctl` and `logger` are stubs on `PATH`, so the suite exercises the real script
# against a northbound database it fully controls, on a machine with neither OVN nor Incus.
#
# It exists because of a fault this suite would have caught and nothing else did. OVN prints a
# host route WITHOUT its prefix length — a route declared `100.87.24.48/32` is listed as plain
# `100.87.24.48` — so the presence test never matched, every run "repaired" a route that was
# already there with an idempotent `--may-exist` add, and the counter climbed forever.
# 322 phantom repairs on eros over one day, with incus_ovn_route_present pinned at 0 for three
# routes that were present throughout. Nothing was broken except the thing watching.
#
# The script under test is RENDERED by Ansible from the real template, so what runs here ships.
S="$(cd "$(dirname "$0")" && pwd)"
TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT
export PATH="$S/bin:$PATH"
pass=0; fail=0

ansible-playbook -i localhost, "$S/render.yml" -e out_dir="$TMPD" >"$TMPD/render.log" 2>&1 || {
  echo "FAILED to render the template:"; cat "$TMPD/render.log"; exit 1
}
SCRIPT="$TMPD/ovn-route-check"
PROM="$TMPD/incus_ovn_routes.prom"
ROUTES="$TMPD/routes.tsv"
RO_SCRIPT="$TMPD/ovn-route-check-readonly"
GW="$TMPD/gateways.tsv"
export CALLS="$TMPD/calls" LOGS="$TMPD/logs" LISTING="$TMPD/listing" \
       GW_LISTING="$TMPD/gw_listing" CHASSIS=""

check() {  # check <description> <condition-as-string>
  if eval "$2"; then pass=$((pass + 1)); printf '  ok   %s\n' "$1"
  else fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; fi
}

reset() {
  rm -f "$PROM" "$CALLS" "$LOGS" "$TMPD/routes.tsv.repairs" "$TMPD/gateways.tsv.repairs"
  : > "$CALLS"; : > "$LOGS"; : > "$TMPD/gateways.tsv"; : > "$GW_LISTING"
  export CHASSIS=""
}
metric() { grep -F "$1" "$PROM"; }

# How `ovn-nbctl lr-route-list` really formats its output, verified against the live rack
# 2026-09-25: leading whitespace, columns padded, and a /32 rendered WITHOUT its prefix.
listing() { printf 'IPv4 Routes\nRoute Table <main>:\n%s\n' "$1" > "$LISTING"; }

echo "== a host route, which is where this went wrong =="
reset
printf 'ovn0\tincus-net11-lr\t100.87.24.48/32\t192.168.0.155\n' > "$ROUTES"
listing '             100.87.24.48             192.168.0.155 dst-ip'
"$SCRIPT"
check "a /32 listed without its prefix counts as PRESENT" \
  'metric "incus_ovn_route_present{network=\"ovn0\",router=\"incus-net11-lr\",destination=\"100.87.24.48/32\",nexthop=\"192.168.0.155\"} 1" >/dev/null'
check "and no repair is attempted" '! grep -q "lr-route-add" "$CALLS"'
check "and the counter stays at zero" 'metric "incus_ovn_route_repairs_total 0" >/dev/null'
check "and nothing is logged" '[ ! -s "$LOGS" ]'

echo
echo "== the same route genuinely missing =="
reset
listing '             10.0.0.0/8             192.168.0.1 dst-ip'
"$SCRIPT"
check "reported absent" \
  'metric "incus_ovn_route_present{network=\"ovn0\",router=\"incus-net11-lr\",destination=\"100.87.24.48/32\",nexthop=\"192.168.0.155\"} 0" >/dev/null'
check "repaired" 'grep -q -- "--may-exist lr-route-add incus-net11-lr 100.87.24.48/32 192.168.0.155" "$CALLS"'
check "counted" 'metric "incus_ovn_route_repairs_total 1" >/dev/null'
check "logged" 'grep -q "re-added missing OVN route 100.87.24.48/32" "$LOGS"'

echo
echo "== a prefixed route is unaffected by the /32 accommodation =="
reset
printf 'ovn0\tincus-net11-lr\t100.64.0.0/10\t192.168.0.155\n' > "$ROUTES"
listing '            100.64.0.0/10             192.168.0.155 dst-ip'
"$SCRIPT"
check "present" 'metric "destination=\"100.64.0.0/10\",nexthop=\"192.168.0.155\"} 1" >/dev/null'
check "no repair" '! grep -q "lr-route-add" "$CALLS"'

echo
echo "== the accommodation must not match a DIFFERENT route =="
reset
printf 'ovn0\tincus-net11-lr\t100.87.24.48/32\t192.168.0.155\n' > "$ROUTES"
# Same address, different prefix: a /24 is not the declared /32 and must still be repaired.
listing '             100.87.24.48/24             192.168.0.155 dst-ip'
"$SCRIPT"
check "a /24 does not satisfy a declared /32" 'metric "destination=\"100.87.24.48/32\",nexthop=\"192.168.0.155\"} 0" >/dev/null'

reset
# Right destination, wrong nexthop: still missing.
listing '             100.87.24.48             192.168.0.199 dst-ip'
"$SCRIPT"
check "a different nexthop does not satisfy it" 'metric "destination=\"100.87.24.48/32\",nexthop=\"192.168.0.155\"} 0" >/dev/null'

reset
# A longer address that merely ENDS with the declared one must not match.
listing '             200.87.24.48             192.168.0.155 dst-ip'
"$SCRIPT"
check "an address it is a suffix of does not satisfy it" 'metric "destination=\"100.87.24.48/32\",nexthop=\"192.168.0.155\"} 0" >/dev/null'

echo
echo "== an IPv6 host route, the other spelling OVN drops =="
reset
printf 'ovn0\tincus-net11-lr\tfd42::1/128\tfd42::254\n' > "$ROUTES"
listing '             fd42::1             fd42::254 dst-ip'
"$SCRIPT"
check "a /128 listed without its prefix counts as present" 'metric "destination=\"fd42::1/128\",nexthop=\"fd42::254\"} 1" >/dev/null'

echo
echo "== it still refuses to report success when it cannot look =="
reset
printf 'ovn0\tincus-net11-lr\t100.87.24.48/32\t192.168.0.155\n' > "$ROUTES"
NB_CONN="" "$SCRIPT"
check "no northbound connection reports failure, not a reassuring 1" \
  'metric "incus_ovn_route_check_success 0" >/dev/null'
check "and publishes no present series to be read as healthy" \
  '! grep -q "incus_ovn_route_present{" "$PROM"'

echo
echo "== nothing to check is NOT success =="
reset
printf 'ovn0\tincus-net11-lr\t100.87.24.48/32\t192.168.0.155\n' > "$ROUTES"
: > "$ROUTES"                       # declared, then emptied: a zero-byte state file
"$SCRIPT"
check "an EMPTY routes file reports failure, not a reassuring 1" \
  'metric "incus_ovn_route_check_success 0" >/dev/null'
check "and publishes no present series to be read as healthy" \
  '! grep -q "incus_ovn_route_present{" "$PROM"'
check "and says why, so it is not just a silent 0" 'grep -q "nothing to check" "$LOGS"'
check "and touches no route" '! grep -q "lr-route-add" "$CALLS"'

reset
rm -f "$ROUTES"
"$SCRIPT"
check "a MISSING routes file reports failure too" \
  'metric "incus_ovn_route_check_success 0" >/dev/null'

echo
echo "== gateway priority: every member reports, one member repairs =="
# One declared priority that does NOT match what OVN holds, so there is drift to react to.
gw_drift() {
  printf 'ovn0\tincus-net11\teros\t20000\n' > "$GW"
  printf '%s\n' "sys-eros,eros.localdomain" > "$TMPD/chassis_csv"
  export CHASSIS="sys-eros,eros.localdomain"
  printf '%s\n' "abc-uuid (sys-eros)" "    priority 12345" > "$GW_LISTING"
}

reset
printf 'ovn0\tincus-net11-lr\t100.64.0.0/10\t192.168.0.155\n' > "$ROUTES"
listing '            100.64.0.0/10             192.168.0.155 dst-ip'
gw_drift
"$SCRIPT"
check "the repairing member resets the priority" \
  'grep -q "ha-chassis-group-add-chassis incus-net11 sys-eros 20000" "$CALLS"'
check "and counts it" 'metric "incus_ovn_gateway_priority_repairs_total 1" >/dev/null'
check "and reports the mismatch it found" \
  'metric "incus_ovn_gateway_priority_match{network=\"ovn0\",member=\"eros\"} 0" >/dev/null'
check "and what it observed" \
  'metric "incus_ovn_gateway_priority_observed{network=\"ovn0\",member=\"eros\"} 12345" >/dev/null'

reset
printf 'ovn0\tincus-net11-lr\t100.64.0.0/10\t192.168.0.155\n' > "$ROUTES"
listing '            100.64.0.0/10             192.168.0.155 dst-ip'
gw_drift
"$RO_SCRIPT"
check "the report-only member does NOT write the priority" \
  '! grep -q "ha-chassis-group-add-chassis" "$CALLS"'
check "and does not count a repair it did not make" \
  'metric "incus_ovn_gateway_priority_repairs_total 0" >/dev/null'
check "but still reports the mismatch — the half worth having everywhere" \
  'metric "incus_ovn_gateway_priority_match{network=\"ovn0\",member=\"eros\"} 0" >/dev/null'
check "and still observes the wrong value" \
  'metric "incus_ovn_gateway_priority_observed{network=\"ovn0\",member=\"eros\"} 12345" >/dev/null'
check "and says it saw drift it is not fixing" 'grep -q "not repairing here" "$LOGS"'
check "and the route half still works on it" \
  'metric "destination=\"100.64.0.0/10\",nexthop=\"192.168.0.155\"} 1" >/dev/null'

echo; echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ]
