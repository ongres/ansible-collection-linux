#!/bin/bash
# Offline tests for the pool-property half of ongres.linux.zfs_pool. No ZFS, no root.
#
# WHAT THEY GUARD, and why each one exists:
#
#  * THE SILENT NO-OP THAT STARTED THIS. `zfs_pool_properties` is read ONLY by `zpool create`, and
#    the create task is skipped on every pool that already exists — so declaring a property there
#    on a live host changes nothing and the run still reports `ok`. That failure is invisible by
#    construction: there is no error, no `changed`, and no drift in the playbook output. The only
#    place it can be caught is in the ARGUMENTS the role passes, which is what these assert on.
#
#  * IDEMPOTENCE, WHICH IS THE WHOLE REASON FOR THE READ. `zpool set` succeeds silently when the
#    value is already correct, so a role that set unconditionally would work perfectly and report
#    `changed` forever — and a run that is always changed is a run that can never be evidence of
#    anything. Case 1 fails if the `when:` is dropped.
#
#  * THE CREATE PATH MUST CARRY THEM TOO. A reinstalled host creates its pool in the same run that
#    would reconcile it; merging the live dict into `zpool create -o` is what keeps the two paths
#    from disagreeing about what a fresh pool looks like.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
COLL="$(mktemp -d)"; mkdir -p "$COLL/ansible_collections/ongres"
ln -s "$(cd "$S/../../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
TMPD="$(mktemp -d)"
trap 'rm -rf "$COLL" "$TMPD"' EXIT
export ANSIBLE_COLLECTIONS_PATH="$COLL"
export PATH="$S/bin:$PATH"
pass=0; fail=0

run() {  # run <playbook> <desc> <expect ok|fail> -e ...
  local play="$1" desc="$2" expect="$3"; shift 3
  export CALLS="$TMPD/calls"; : > "$CALLS"
  ansible-playbook -i localhost, "$S/$play" "$@" >"$TMPD/out.txt" 2>&1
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
    echo "   zpool calls were:"; sed 's/^/     /' "$TMPD/calls" 2>/dev/null; fi
}
sets() { grep -c '^set ' "$TMPD/calls"; }

echo "--- a property that has drifted is corrected ---"
# failmode is `wait` in the stub, which is ZFS's own default and what all three rack hosts read.
run properties.yml "a drifted property converges" ok \
    -e '{"zfs_pool_properties_live": {"failmode": "continue"}}'
check "  ... the current value is read first" \
      "grep -q '^get -H -o value failmode zp0\$' '$TMPD/calls'"
check "  ... and exactly one set is issued" "[ \"\$(sets)\" = 1 ]"
check "  ... naming the property, the value and the pool" \
      "grep -q '^set failmode=continue zp0\$' '$TMPD/calls'"

echo "--- a property already in the wanted state is left alone ---"
# THE MUTATION TEST FOR THE `when:`. Drop it from properties.yml and this one goes red while every
# other case stays green, because `zpool set` succeeds either way.
run properties.yml "a matching property converges" ok \
    -e '{"zfs_pool_properties_live": {"autotrim": "on"}}'
check "  ... it is still read" "grep -q '^get -H -o value autotrim zp0\$' '$TMPD/calls'"
check "  ... but nothing is set" "[ \"\$(sets)\" = 0 ]"

echo "--- a mixed dict sets only what drifted ---"
run properties.yml "two properties, one drifted" ok \
    -e '{"zfs_pool_properties_live": {"failmode": "continue", "autotrim": "on"}}'
check "  ... both are read"   "[ \"\$(grep -c '^get ' '$TMPD/calls')\" = 2 ]"
check "  ... one is set"      "[ \"\$(sets)\" = 1 ]"
check "  ... and it is the drifted one" "grep -q '^set failmode=continue zp0\$' '$TMPD/calls'"

echo "--- an empty dict touches nothing ---"
# The default. It must stay a true no-op, because every inventory that never asked for this gets it.
run properties.yml "an empty dict converges" ok -e '{"zfs_pool_properties_live": {}}'
check "  ... nothing is read" "[ \"\$(grep -c '^get ' '$TMPD/calls')\" = 0 ]"
check "  ... nothing is set"  "[ \"\$(sets)\" = 0 ]"

echo "--- the create path carries the live properties ---"
# THE MUTATION TEST FOR THE MERGE. Revert create.yml to iterate zfs_pool_properties alone and this
# is the only case that goes red.
ZPOOL_STUB_EXISTS=0 run create.yml "a pool that does not exist is created" ok \
    -e '{"zfs_pool_properties_live": {"failmode": "continue"}}'
check "  ... with the live property as a create flag" \
      "grep -q '^create .*-o failmode=continue' '$TMPD/calls'"
check "  ... alongside the create-only ones" \
      "grep -q '^create .*-o ashift=12' '$TMPD/calls' && grep -q '^create .*-o autotrim=on' '$TMPD/calls'"
check "  ... and the filesystem defaults are still -O" \
      "grep -q '^create .*-O mountpoint=none' '$TMPD/calls'"

echo "--- an existing pool is never created ---"
run create.yml "an existing pool converges" ok \
    -e '{"zfs_pool_properties_live": {"failmode": "continue"}}'
check "  ... no create is issued" "[ \"\$(grep -c '^create ' '$TMPD/calls')\" = 0 ]"

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
