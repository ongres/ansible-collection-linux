#!/bin/bash
# Offline tests for the controller-HA half of ongres.linux.linstor. No DRBD, no systemd, no root.
#
# WHAT THEY GUARD, and why each one exists:
#
#  * THE GATE. Every HA task is skipped until the DRBD resource exists, because turning
#    linstor_controller_ha on is not the same as having run the conversion. Get this wrong in the
#    permissive direction and the first run disables the controller on a host where nothing can
#    start it again — taking the storage control plane down to configure its high availability.
#
#  * THE SERVICE HAND-OFF. linstor-controller must be DISABLED and must be given no state at all;
#    drbd-reactor owns start and stop. A `state:` here would fight the promoter on every run and
#    the winner would be whichever task ran last.
#
#  * THE PROMOTER SNIPPET AND THE MOUNT UNIT must match what linstor-controller-ha-setup writes.
#    They are reproduced by this role so a REINSTALLED host comes back promotable, which means the
#    role rewrites files the script created. If the content disagrees, every run flaps.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
COLL="$(mktemp -d)"; mkdir -p "$COLL/ansible_collections/ongres"
ln -s "$(cd "$S/../../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
TMPD="$(mktemp -d)"
trap 'rm -rf "$COLL" "$TMPD"' EXIT
export ANSIBLE_COLLECTIONS_PATH="$COLL"
export PATH="$S/bin:$PATH"
pass=0; fail=0

MOUNT="$TMPD/var-lib-linstor.mount"
REACTOR="$TMPD/reactor.d/linstor_db.toml"
CLIENT="$TMPD/linstor-client.conf"
DEVICE="$TMPD/drbd-device"

run() {  # run <desc> <expect ok|fail> -e ...
  local desc="$1" expect="$2"; shift 2
  export CALLS="$TMPD/calls"; : > "$CALLS"
  rm -rf "$TMPD/reactor.d" "$MOUNT" "$CLIENT"
  ansible-playbook -i localhost, "$S/ha.yml" \
      -e "linstor_controller_ha_mount_unit=$MOUNT" \
      -e "linstor_controller_ha_reactor_conf=$REACTOR" \
      -e "linstor_controller_ha_client_conf=$CLIENT" \
      -e "linstor_controller_ha_device=$DEVICE" \
      "$@" >"$TMPD/out.txt" 2>&1
  local rc=$?
  local got=ok; [ $rc -ne 0 ] && got=fail
  if [ "$got" != "$expect" ]; then
    fail=$((fail+1)); printf '  FAIL %s — expected %s, got %s\n' "$desc" "$expect" "$got"
    sed -n '1,25p' "$TMPD/out.txt"; return
  fi
  pass=$((pass+1)); printf '  ok   %s\n' "$desc"
}
check() {  # check <desc> <condition>
  if eval "$2"; then pass=$((pass+1)); printf '  ok   %s\n' "$1"
  else fail=$((fail+1)); printf '  FAIL %s\n' "$1"
    echo "   systemctl calls were:"; sed 's/^/     /' "$TMPD/calls" 2>/dev/null
    for f in "$MOUNT" "$REACTOR" "$CLIENT"; do
      [ -f "$f" ] && { echo "   --- $f"; sed 's/^/     /' "$f"; }
    done; fi
}

# THE START LIST ONLY, never the comments around it. The promoter snippet explains the IPaddr2
# agent at length, so a bare `grep -n IPaddr2` finds the explanation before the entry and any
# ordering assertion built on line numbers silently compares prose. Caught exactly that way.
startlist() { sed -n '/^start = \[/,/^]/p' "$REACTOR" | grep '^  "'; }

echo "--- the gate: nothing happens until the resource exists ---"
rm -f "$DEVICE"
run "a candidate without the resource still converges" ok
check "  ... no mount unit written"      "[ ! -f '$MOUNT' ]"
check "  ... no promoter snippet written" "[ ! -f '$REACTOR' ]"
check "  ... but the client config IS written: a candidate has the CLI either way" "[ -f '$CLIENT' ]"
check "  ... and systemd was never touched — the controller is left running" \
      "[ ! -s '$TMPD/calls' ]"
check "  ... but it says what to run, naming the script" \
      "grep -q 'linstor-controller-ha-setup' '$TMPD/out.txt'"

echo "--- the service hand-off ---"
touch "$DEVICE"
run "with the resource present the promoter is configured" ok
check "  ... linstor-controller is DISABLED" "grep -q '^disable linstor-controller' '$TMPD/calls'"
check "  ... and is never enabled"           "! grep -q '^enable linstor-controller' '$TMPD/calls'"
check "  ... drbd-reactor IS enabled"        "grep -q '^enable drbd-reactor' '$TMPD/calls'"
# The whole point: a state would fight the promoter. systemd_service only calls start/stop when it
# was given a state, so the absence of those calls IS the assertion.
check "  ... the controller is given no state to be in" \
      "! grep -qE '^(start|stop|restart) linstor-controller' '$TMPD/calls'"

echo "--- the mount unit ---"
check "  ... names the resource's device node" \
      "grep -q '^What=/dev/drbd/by-res/linstor_db/0\$' '$MOUNT'"
check "  ... mounts it at /var/lib/linstor" "grep -q '^Where=/var/lib/linstor\$' '$MOUNT'"

echo "--- the promoter snippet, without a VIP ---"
check "  ... starts the mount first"  "grep -q '\"var-lib-linstor.mount\",' '$REACTOR'"
check "  ... then the controller"     "grep -q '\"linstor-controller.service\",' '$REACTOR'"
check "  ... and no IPaddr2 agent"    "! grep -q IPaddr2 '$REACTOR'"
check "  ... client config lists the candidate, not a VIP" "! grep -q '192.168' '$CLIENT'"
# An EMPTY controllers= is worse than an absent one: python-linstor appends `--controllers` with no
# value and every CLI call dies in argument parsing. This happened on the rack, 2026-10-01.
check "  ... and never writes an empty controllers= key" "! grep -qE '^controllers=\\s*$' '$CLIENT'"

echo "--- the promoter snippet, with a VIP ---"
run "a VIP adds the address agent" ok -e "linstor_controller_vip=192.168.0.29/24"
check "  ... IPaddr2 carries the address and the prefix" \
      "grep -q 'ocf:heartbeat:IPaddr2 service_ip ip=192.168.0.29 cidr_netmask=24' '$REACTOR'"
# Ordering is not cosmetic: the address must be up before the daemon binds and must go down before
# the database is unmounted, so it belongs BETWEEN the two.
check "  ... and sits between the mount and the controller" \
      "[ \"\$(startlist | grep -n . | grep -c .)\" = 3 ] &&
       [ \$(startlist | grep -n 'var-lib-linstor.mount' | cut -d: -f1) -lt \$(startlist | grep -n IPaddr2 | cut -d: -f1) ] &&
       [ \$(startlist | grep -n IPaddr2 | cut -d: -f1) -lt \$(startlist | grep -n 'linstor-controller.service' | cut -d: -f1) ]"
check "  ... and the agent disables the broken link-status check" \
      "startlist | grep -q 'check_link_status=false'"
check "  ... the client is pointed at the VIP, with no prefix and no port" \
      "grep -q '^controllers=192.168.0.29\$' '$CLIENT'"

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
