#!/bin/bash
# Offline tests for the resource-group `properties` of ongres.linux.linstor (tasks/entities.yml).
# No LINSTOR, no root: `linstor` is a stub on PATH that logs its arguments and answers
# `resource-group list` from a fixture.
#
# WHAT THEY GUARD:
#
#  * ONLY WHAT DIFFERS IS SET. A run against a group that already has the declared values must call
#    nothing: the rack applies this on every deploy, and a property set on every run re-adjusts
#    every DRBD resource in the group every time.
#
#  * ONLY WHAT IS DECLARED IS TOUCHED. Incus and LINSTOR set properties of their own; a key nobody
#    declared is left as it is.
#
#  * VALUES ARE COMPARED AS STRINGS. LINSTOR stores `30`; YAML hands the role the integer 30. A
#    typed comparison would see them as different and set the property on every run.
#
#  * THE ARGUMENTS ARE THE CLIENT'S, as separate words: the controller option first, then
#    `resource-group set-property <group> <key> <value>`.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
COLL="$(mktemp -d)"; mkdir -p "$COLL/ansible_collections/ongres"
ln -s "$(cd "$S/../../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
TMPD="$(mktemp -d)"
trap 'rm -rf "$COLL" "$TMPD"' EXIT
export ANSIBLE_COLLECTIONS_PATH="$COLL"
export PATH="$S/bin:$PATH"
export CALLS="$TMPD/calls" RG_JSON="$TMPD/rg.json"
pass=0; fail=0

KEYS='{"DrbdOptions/Resource/on-no-quorum": "suspend-io", "DrbdOptions/Net/ping-timeout": 30}'
GROUP="{\"name\": \"rackpv\", \"storage_pool\": \"rackpv\", \"place_count\": 3, \"properties\": $KEYS}"

run() {  # run <desc> <live groups JSON> <declared groups JSON> [extra ansible args...]
  local desc="$1" live="$2" declared="$3"; shift 3
  : > "$CALLS"; printf '[%s]\n' "$live" > "$RG_JSON"
  ansible-playbook -i localhost, "$S/props.yml" \
      -e '{"linstor_entities_manage": true, "linstor_nodes": [], "linstor_storage_pools": []}' \
      -e "{\"linstor_resource_groups\": $declared}" \
      -e 'linstor_client_args=--controllers=192.0.2.1 linstor_api_retries=1 linstor_api_delay=0' \
      "$@" >"$TMPD/out.txt" 2>&1
  if [ $? -ne 0 ]; then
    fail=$((fail+1)); printf '  FAIL %s — the play failed\n' "$desc"; sed -n '1,30p' "$TMPD/out.txt"; return 1
  fi
  printf '  --  %s\n' "$desc"
}
sets() { grep -c ' set-property ' "$CALLS"; }
check() {  # check <desc> <condition>
  if eval "$2"; then pass=$((pass+1)); printf '  ok   %s\n' "$1"
  else fail=$((fail+1)); printf '  FAIL %s\n' "$1"; echo "   linstor calls were:"; sed 's/^/     /' "$CALLS"; fi
}

echo "--- a group with none of the declared properties ---"
run "existing group, no props" '[{"name": "rackpv", "props": {}}]' "[$GROUP]"
check "both keys are set"  "[ \$(sets) -eq 2 ]"
check "  ... as separate words, the controller option first" \
      "grep -qx -- '--controllers=192.0.2.1 resource-group set-property rackpv DrbdOptions/Resource/on-no-quorum suspend-io' '$CALLS'"
check "  ... the integer reaches the client as 30" \
      "grep -qx -- '--controllers=192.0.2.1 resource-group set-property rackpv DrbdOptions/Net/ping-timeout 30' '$CALLS'"
check "  ... and the group is not created again" "! grep -q 'resource-group create' '$CALLS'"

echo "--- a group that already has them (strings, as LINSTOR stores them) ---"
run "existing group, same props" \
    '[{"name": "rackpv", "props": {"DrbdOptions/Resource/on-no-quorum": "suspend-io", "DrbdOptions/Net/ping-timeout": "30"}}]' "[$GROUP]"
check "nothing is set: 30 and \"30\" are the same value" "[ \$(sets) -eq 0 ]"

echo "--- one value differs, and the group carries a key nobody declared ---"
run "existing group, one differing prop, one foreign prop" \
    '[{"name": "rackpv", "props": {"DrbdOptions/Resource/on-no-quorum": "io-error", "DrbdOptions/Net/ping-timeout": "30", "DrbdOptions/Net/allow-two-primaries": "yes"}}]' "[$GROUP]"
check "only the differing key is set" "[ \$(sets) -eq 1 ] && grep -q 'on-no-quorum suspend-io' '$CALLS'"
check "  ... and the undeclared key is left alone" "! grep -q 'allow-two-primaries' '$CALLS'"

echo "--- a group that does not exist yet ---"
run "missing group" '' "[$GROUP]"
check "it is created" "grep -q 'resource-group create rackpv --storage-pool rackpv --place-count 3' '$CALLS'"
check "  ... and then given both properties" "[ \$(sets) -eq 2 ]"

echo "--- a group that declares no properties ---"
run "group without properties" '[{"name": "plain"}]' '[{"name": "plain", "storage_pool": "rackpv"}]'
check "nothing is set" "[ \$(sets) -eq 0 ]"

echo "--- check mode ---"
run "check mode, props differ" '[{"name": "rackpv", "props": {}}]' "[$GROUP]" --check
check "nothing is set in check mode" "[ \$(sets) -eq 0 ]"
check "  ... but the run names what it would set" "grep -q 'rackpv: DrbdOptions/Resource/on-no-quorum=suspend-io' '$TMPD/out.txt'"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
