#!/bin/bash
# Offline tests: an item's `properties` reach a dataset that ALREADY exists. No ZFS, no root.
#
# The role skips everything on a relocated directory, so a property added to an existing item used
# to change nothing and still report `ok`. These assert on the `zfs` calls the role makes.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"' EXIT
mkdir -p "$TMPD/coll/ansible_collections/ongres"
ln -s "$(cd "$S/../../../.." && pwd)" "$TMPD/coll/ansible_collections/ongres/linux"
export ANSIBLE_COLLECTIONS_PATH="$TMPD/coll:$HOME/.ansible/collections:/usr/share/ansible/collections"
export PATH="$S/bin:$PATH" CALLS="$TMPD/calls" STATE="$TMPD/sync" ZFS_STUB_MOUNT=/var/lib/docker
pass=0; fail=0
check() { if eval "$2"; then pass=$((pass+1)); echo "  ok   $1"; else fail=$((fail+1)); echo "  FAIL $1"; sed 's/^/     /' "$CALLS"; fi; }
run() {  # run <sync now> <properties json> [args]: converge one existing dataset
  echo "$1" > "$STATE"; : > "$CALLS"; local p="$2"; shift 2
  ansible-playbook -i localhost, "$S/properties.yml" "$@" \
    -e "{\"test_item\": {\"name\": \"docker\", \"path\": \"/var/lib/docker\", \"services\": [\"docker\"]$p}}" > "$TMPD/out" 2>&1
  rc=$?; [ $rc = 0 ] || sed -n 1,30p "$TMPD/out"
}
D=', "properties": {"sync": "disabled"}'
echo "--- a property the existing dataset does not have is set ---"
run standard "$D"
check "it converges" "[ $rc = 0 ]"
check "  ... with exactly that set" "[ \"\$(grep '^zfs set' '$CALLS')\" = 'zfs set sync=disabled zp0/plain/docker' ]"
check "  ... reported as the only change" "grep -q 'changed=1 ' '$TMPD/out'"
echo "--- already set: nothing to do ---"
run disabled "$D"
check "it converges" "[ $rc = 0 ]"
check "  ... no set, no change" "! grep -q '^zfs set' '$CALLS' && grep -q 'changed=0 ' '$TMPD/out'"
echo "--- check mode says so and sets nothing ---"
run standard "$D" --check
check "it converges" "[ $rc = 0 ]"
check "  ... changed, without a set" "! grep -q '^zfs set' '$CALLS' && grep -q 'changed=1 ' '$TMPD/out'"
echo "--- an item without properties is not touched ---"
run standard ""
check "it converges" "[ $rc = 0 ]"
check "  ... only the mountpoint is read" "[ \"\$(cat '$CALLS')\" = 'zfs list -H -o mountpoint zp0/plain/docker' ]"
echo; echo "passed: $pass   failed: $fail"; [ "$fail" -eq 0 ]
