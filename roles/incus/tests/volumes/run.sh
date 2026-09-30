#!/bin/bash
# Offline tests for incus_storage_volumes. `incus` is a stub on PATH fed by environment variables,
# so these run anywhere — no rack, no Incus, no cluster.
#
# WHAT THEY GUARD. The task file was written when every custom volume was member-local, and scopes
# each create and each config PUT to the running member with `--target`. On a REMOTE driver
# (linstor, ceph) a volume exists once for the whole cluster and its `location` comes back EMPTY,
# so every member-scoped filter matches nothing: all three members race to create, two fail the
# first run and all three fail afterwards, and the comparison falls through to `{}` so the PUT
# fires for ever. None of that is visible in a dry read of the task — it needs the two listings
# side by side, which is what this suite is.
#
# The JSON below is copied from a live rack, not invented. `location` is the load-bearing field.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
COLL="$(mktemp -d)"; mkdir -p "$COLL/ansible_collections/ongres"
ln -s "$(cd "$S/../../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
TMPD="$(mktemp -d)"
trap 'rm -rf "$COLL" "$TMPD"' EXIT
export ANSIBLE_COLLECTIONS_PATH="$COLL"
export PATH="$S/bin:$PATH"
pass=0; fail=0

POOLS='[{"name":"default","driver":"zfs","status":"Created"},
        {"name":"rackpv","driver":"linstor","status":"Created"}]'

# A local-driver listing: one row PER MEMBER, each naming its member.
VOLS_LOCAL='[{"name":"ci-cache","type":"custom","location":"thanatos","config":{"size":"128GiB"}},
             {"name":"ci-cache","type":"custom","location":"yang","config":{"size":"128GiB"}},
             {"name":"ci-cache","type":"custom","location":"eros","config":{"size":"128GiB","volatile.idmap.last":"[]"}}]'
# A remote-driver listing: ONE row for the cluster, location empty, plus keys Incus added itself.
VOLS_REMOTE='[{"name":"prometheus","type":"custom","location":"","config":{"size":"25GiB","block.filesystem":"ext4"}}]'
VOLS_SHIFTED='[{"name":"prometheus","type":"custom","location":"","config":{"size":"25GiB","security.shifted":"true","block.filesystem":"ext4"}}]'
VOLS_NONE='[]'

# POOLS_JSON / VOLS_JSON reach the STUB, so they must be in the environment — `-e` would set an
# Ansible variable the stub never sees, and every case would then run against an empty listing and
# quietly agree with itself. Pass them as a temporary assignment on the call:
#   POOLS_JSON="$POOLS" VOLS_JSON="$VOLS_REMOTE" run "..." ok -e ...
run() {  # run <desc> <expect ok|fail> -e ...
  local desc="$1" expect="$2"; shift 2
  export CALLS="$TMPD/calls"; : > "$CALLS"
  ansible-playbook -i localhost, "$S/volumes.yml" "$@" >"$TMPD/out.txt" 2>&1
  local rc=$?
  local got=ok; [ $rc -ne 0 ] && got=fail
  if [ "$got" != "$expect" ]; then
    fail=$((fail+1)); printf '  FAIL %s — expected %s, got %s\n' "$desc" "$expect" "$got"
    sed -n '1,20p' "$TMPD/out.txt"; return
  fi
  pass=$((pass+1)); printf '  ok   %s\n' "$desc"
}
check() {  # check <desc> <condition>
  if eval "$2"; then pass=$((pass+1)); printf '  ok   %s\n' "$1"
  else fail=$((fail+1)); printf '  FAIL %s\n' "$1"; echo "   calls were:"; sed 's/^/     /' "$TMPD/calls"; fi
}
created() { grep -q "^storage volume create $*" "$TMPD/calls"; }
put()     { grep -q "^query -X PUT $*" "$TMPD/calls"; }

VOL_LOCAL='[{"name":"ci-cache","pool":"default","project":"capn","config":{"size":"128GiB"}}]'
VOL_REMOTE='[{"name":"prometheus","pool":"rackpv","project":"capn","config":{"size":"25GiB"}}]'

echo "--- a LOCAL pool keeps its member scoping ---"
POOLS_JSON="$POOLS" VOLS_JSON="$VOLS_LOCAL" run "a local volume missing on this member is created" ok \
    -e "incus_storage_volumes=$VOL_LOCAL" -e "incus_cluster_server_name=framy"
check "  ... and the create names the member with --target" \
      "grep -q 'storage volume create default ci-cache .*--target framy' '$TMPD/calls'"

POOLS_JSON="$POOLS" VOLS_JSON="$VOLS_LOCAL" run "a local volume already on this member is not recreated" ok -e "incus_storage_volumes=$VOL_LOCAL"
check "  ... no create was issued" "! created default ci-cache"
# eros's row carries volatile.idmap.last, which no declaration mentions. Before the subset
# comparison this alone made the volume drift on every run.
check "  ... and nothing is written, despite volatile.idmap.last being present" \
      "! put /1.0/storage-pools/default"

POOLS_JSON="$POOLS" VOLS_JSON="$VOLS_LOCAL" run "a local volume whose declared size changed is written" ok \
    -e 'incus_storage_volumes=[{"name":"ci-cache","pool":"default","project":"capn","config":{"size":"256GiB"}}]'
check "  ... and THAT write still names the member with &target=" \
      "grep -q 'target=eros' '$TMPD/calls'"
check "  ... while keeping the volatile key Incus owns" \
      "grep -q 'volatile.idmap.last' '$TMPD/calls'"

echo "--- a REMOTE pool is cluster-wide ---"
POOLS_JSON="$POOLS" VOLS_JSON="$VOLS_REMOTE" run "a remote volume that already exists is NOT recreated" ok -e "incus_storage_volumes=$VOL_REMOTE"
check "  ... no create was issued despite an empty location" "! created rackpv prometheus"
check "  ... and NO --target anywhere, since there is no per-member row" \
      "! grep -q 'target' '$TMPD/calls'"

POOLS_JSON="$POOLS" VOLS_JSON="$VOLS_NONE" run "a remote volume that is absent is created once" ok -e "incus_storage_volumes=$VOL_REMOTE"
check "  ... the create is unscoped" \
      "grep -q 'storage volume create rackpv prometheus' '$TMPD/calls' && ! grep -q 'target' '$TMPD/calls'"
# A DRBD volume cannot be shrunk — "Shrinking volumes is not supported by layer 'DRBD'" — so a
# size given only to the PUT afterwards can never be applied if it is below the pool default. It
# has to be on the create.
check "  ... and carries the declared size, because DRBD cannot shrink later" \
      "grep -q 'storage volume create rackpv prometheus .*size=25GiB' '$TMPD/calls'"

echo "--- keys Incus adds of its own accord ---"
POOLS_JSON="$POOLS" VOLS_JSON="$VOLS_REMOTE" run "a remote volume whose config already matches is left alone" ok -e "incus_storage_volumes=$VOL_REMOTE"
check "  ... block.filesystem does not provoke a PUT" "! put /1.0/storage-pools/rackpv"

# `security.shifted: true` is a real YAML bool; Incus reports "true" as a string. Without the cast
# on both sides this is drift for ever.
POOLS_JSON="$POOLS" VOLS_JSON="$VOLS_SHIFTED" run "an unquoted YAML bool does not look like drift" ok \
    -e 'incus_storage_volumes=[{"name":"prometheus","pool":"rackpv","project":"capn","config":{"size":"25GiB","security.shifted":true}}]'
check "  ... so no PUT was issued" "! put /1.0/storage-pools/rackpv"

POOLS_JSON="$POOLS" VOLS_JSON="$VOLS_REMOTE" run "a genuinely new key does provoke a PUT" ok \
    -e 'incus_storage_volumes=[{"name":"prometheus","pool":"rackpv","project":"capn","config":{"size":"25GiB","security.shifted":"true"}}]'
check "  ... and the PUT keeps the keys Incus added" \
      "grep -q 'block.filesystem' '$TMPD/calls'"

echo "--- the single-writer gate, remote only ---"
POOLS_JSON="$POOLS" VOLS_JSON="$VOLS_NONE" run "a non-writer does not touch a remote volume" ok \
    -e "incus_storage_volumes=$VOL_REMOTE" -e "incus_storage_volumes_manage=false"
check "  ... nothing was created" "! created rackpv prometheus"

POOLS_JSON="$POOLS" VOLS_JSON="$VOLS_NONE" run "a non-writer STILL manages its own member-local volume" ok \
    -e "incus_storage_volumes=$VOL_LOCAL" -e "incus_storage_volumes_manage=false"
check "  ... which was created" "created default ci-cache"

echo
echo "passed: $pass   failed: $fail"
[ "$fail" -eq 0 ]
