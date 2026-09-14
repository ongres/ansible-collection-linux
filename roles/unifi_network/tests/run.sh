#!/bin/bash
# Offline test suite for ongres.linux.unifi_network. No controller, no network: every case feeds
# unifi_network_config_override instead. Tests the CHECKOUT, not whatever is installed.
S="$(cd "$(dirname "$0")" && pwd)"
COLL="$(mktemp -d)"
mkdir -p "$COLL/ansible_collections/ongres"
ln -s "$(cd "$S/../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
TMPD="$(mktemp -d)"
trap 'rm -rf "$COLL" "$TMPD"' EXIT
export ANSIBLE_COLLECTIONS_PATH="$COLL"
export ANSIBLE_STDOUT_CALLBACK=default
export ANSIBLE_NOCOLOR=1
pass=0; fail=0

run() {  # run <name> <expect: ok|fail> <needle-or-empty> <extra -e ...>
  local name="$1" expect="$2" needle="$3"; shift 3
  ansible-playbook -i localhost, "$S/test.yml" "$@" >"$TMPD/log.txt" 2>&1
  local rc=$? got=ok
  [ $rc -ne 0 ] && got=fail
  if [ "$got" != "$expect" ]; then
    echo "FAIL  $name — expected $expect, got $got (rc=$rc)"; sed -n '1,40p' "$TMPD/log.txt"
    fail=$((fail+1)); return
  fi
  if [ -n "$needle" ] && ! grep -qF "$needle" "$TMPD/log.txt"; then
    echo "FAIL  $name — $expect as expected, but message lacks: $needle"
    sed -n '1,40p' "$TMPD/log.txt"; fail=$((fail+1)); return
  fi
  echo "ok    $name"; pass=$((pass+1))
}

# The rack's real shape: pool narrowed to .32-.254, OVN holding .16-.23 inside a reserved .6-.31.
POOL_NARROW='{"unifi_network_config_override":[{"name":"Default","dhcpd_start":"192.168.0.32","dhcpd_stop":"192.168.0.254"}]}'
POOL_WIDE='{"unifi_network_config_override":[{"name":"Default","dhcpd_start":"192.168.0.6","dhcpd_stop":"192.168.0.254"}]}'
POOL_TOUCH_TOP='{"unifi_network_config_override":[{"name":"Default","dhcpd_start":"192.168.0.23","dhcpd_stop":"192.168.0.254"}]}'
POOL_TOUCH_BOT='{"unifi_network_config_override":[{"name":"Default","dhcpd_start":"192.168.0.1","dhcpd_stop":"192.168.0.16"}]}'
POOL_ADJACENT='{"unifi_network_config_override":[{"name":"Default","dhcpd_start":"192.168.0.32","dhcpd_stop":"192.168.0.254"},{"name":"IoT","dhcpd_start":"192.168.5.10","dhcpd_stop":"192.168.5.200"}]}'
POOL_NO_DHCP='{"unifi_network_config_override":[{"name":"Default"}]}'
RESERVED='{"unifi_network_reserved_ranges":[{"name":"OVN uplink","network":"Default","first":"192.168.0.6","last":"192.168.0.31"}]}'
RESERVED_WRONGNET='{"unifi_network_reserved_ranges":[{"name":"OVN uplink","network":"LAN","first":"192.168.0.6","last":"192.168.0.31"}]}'
RESERVED_INCOMPLETE='{"unifi_network_reserved_ranges":[{"name":"OVN uplink","network":"Default","first":"192.168.0.6"}]}'

echo "--- the rack's actual configuration ---"
run "narrowed pool clears the reserved block"  ok   "" -e "$POOL_NARROW" -e "$RESERVED"
run "the pool as it was before 2026-09-14 is caught" fail \
    "OVN uplink (192.168.0.6-192.168.0.31) is inside the DHCP pool" -e "$POOL_WIDE" -e "$RESERVED"

echo "--- boundary conditions ---"
run "pool starting on the block's last address overlaps"  fail "" -e "$POOL_TOUCH_TOP" -e "$RESERVED"
run "pool ending on the block's first address overlaps"   fail "" -e "$POOL_TOUCH_BOT" -e "$RESERVED"
run "pool starting one past the block is clear" ok "" -e "$RESERVED" \
    -e '{"unifi_network_config_override":[{"name":"Default","dhcpd_start":"192.168.0.32","dhcpd_stop":"192.168.0.254"}]}'
run "pool ending one before the block is clear" ok "" -e "$RESERVED" \
    -e '{"unifi_network_config_override":[{"name":"Default","dhcpd_start":"192.168.0.1","dhcpd_stop":"192.168.0.5"}]}'
run "a third octet apart is not an overlap" ok "" -e "$RESERVED" \
    -e '{"unifi_network_config_override":[{"name":"Default","dhcpd_start":"192.168.1.6","dhcpd_stop":"192.168.1.31"}]}'

echo "--- other networks and states ---"
run "only the named network is evaluated"   ok   "" -e "$POOL_ADJACENT" -e "$RESERVED"
run "a network with DHCP off cannot overlap" ok  "" -e "$POOL_NO_DHCP" -e "$RESERVED"
run "an unknown network name is refused"    fail "was found (have: Default)" -e "$POOL_NARROW" -e "$RESERVED_WRONGNET"

echo "--- input validation ---"
run "an incomplete reserved range is refused" fail "need name, network, first and last" \
    -e "$POOL_NARROW" -e "$RESERVED_INCOMPLETE"
run "no reserved ranges means no work"        ok "" -e '{"unifi_network_reserved_ranges":[]}'
run "reserved ranges without credentials are refused" fail "unifi_network_username/password are empty" \
    -e "$RESERVED"
run "the switch turns the check off without breaking the run" ok "NOT verified against" \
    -e "$RESERVED" -e '{"unifi_network_enabled":false}'
run "the switch also accepts the string form -e takes" ok "NOT verified against" \
    -e "$RESERVED" -e unifi_network_enabled=false

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
