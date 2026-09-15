#!/bin/bash
# Offline test suite for ongres.linux.capn_shape_guard. `incus` is a stub fed by fixtures.
S="$(cd "$(dirname "$0")" && pwd)"
# Test the CHECKOUT, not whatever happens to be installed: build a throwaway collections path whose
# ongres/linux points at this working tree.
COLL="$(mktemp -d)"
mkdir -p "$COLL/ansible_collections/ongres"
ln -s "$(cd "$S/../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
# Scratch (the ansible log, the shape stamps the writer test creates) goes to a temp dir, so running
# the suite never leaves artefacts in the checkout.
TMPD="$(mktemp -d)"
trap 'rm -rf "$COLL" "$TMPD"' EXIT
export PATH="$S/bin:$PATH"
export ANSIBLE_COLLECTIONS_PATH="$COLL"
export ANSIBLE_STDOUT_CALLBACK=default
pass=0; fail=0

run() {  # run <name> <expect: ok|fail> <expect-substring> <fixture> <incus-version> <extra -e ...>
  local name="$1" expect="$2" needle="$3" fixture="$4" version="$5"; shift 5
  INCUS_FIXTURE="$S/fixtures/$fixture" INCUS_VERSION="$version" \
    ansible-playbook -i localhost, "$S/test.yml" \
      -e capn_shape_state_dir="$TMPD/state" "$@" >"$TMPD/out.txt" 2>&1
  local rc=$?
  local got=ok; [ $rc -ne 0 ] && got=fail
  if [ "$got" != "$expect" ]; then
    echo "FAIL  $name — expected $expect, got $got (rc=$rc)"; sed -n '1,40p' "$TMPD/out.txt"; fail=$((fail+1)); return
  fi
  if [ -n "$needle" ] && ! grep -qF "$needle" "$TMPD/out.txt"; then
    echo "FAIL  $name — $expect as expected, but message lacks: $needle"; fail=$((fail+1)); return
  fi
  echo "pass  $name"; pass=$((pass+1))
}

mkdir -p "$TMPD/state"

run "greenfield, container, privileged" ok "" empty.json 6.0.5 \
    -e capn_shape_cluster=mgmt -e capn_shape_instance_type=container -e capn_shape_privileged=true -e capn_shape_storage_class=none

run "greenfield, VM" ok "" empty.json 6.0.5 \
    -e capn_shape_cluster=main -e capn_shape_instance_type=virtual-machine -e capn_shape_storage_class=zfs-block

run "only the LB exists -> still greenfield" ok "" lbonly.json 6.0.5 \
    -e capn_shape_cluster=main -e capn_shape_instance_type=container -e capn_shape_storage_class=none

run "deployed VM, asks VM -> no-op" ok "" vm.json 6.0.5 \
    -e capn_shape_cluster=main -e capn_shape_instance_type=virtual-machine -e capn_shape_storage_class=zfs-block

run "deployed VM, asks container -> BLOCKED" fail "is deployed with node instanceType" vm.json 6.0.5 \
    -e capn_shape_cluster=main -e capn_shape_instance_type=container -e capn_shape_storage_class=none

run "blocked message names the live instances" fail "main-md-0-large-abc" vm.json 6.0.5 \
    -e capn_shape_cluster=main -e capn_shape_instance_type=container -e capn_shape_storage_class=none

run "blocked message excludes the LB from the node list" fail "k8s-teardown.yml" vm.json 6.0.5 \
    -e capn_shape_cluster=main -e capn_shape_instance_type=container -e capn_shape_storage_class=none

run "deployed container, asks VM -> BLOCKED" fail "is deployed with node instanceType" ct.json 6.0.5 \
    -e capn_shape_cluster=mgmt -e capn_shape_instance_type=virtual-machine -e capn_shape_storage_class=none

run "container + zfs-block -> BLOCKED on prerequisites" fail "iSCSI initiator" empty.json 6.0.5 \
    -e capn_shape_cluster=new -e capn_shape_instance_type=container -e capn_shape_storage_class=zfs-block

run "container + unprivileged on Incus 6.0.5 -> BLOCKED" fail "needs Incus >= 6.10" empty.json 6.0.5 \
    -e capn_shape_cluster=new -e capn_shape_instance_type=container -e capn_shape_privileged=false -e capn_shape_storage_class=none

run "container + unprivileged on Incus 6.14 -> allowed" ok "" empty.json 6.14 \
    -e capn_shape_cluster=new -e capn_shape_instance_type=container -e capn_shape_privileged=false -e capn_shape_storage_class=none

run "bad shape value rejected" fail "virtual-machine|container" empty.json 6.0.5 \
    -e capn_shape_cluster=new -e capn_shape_instance_type=vm

run "missing cluster rejected" fail "needs capn_shape_cluster" empty.json 6.0.5 \
    -e capn_shape_instance_type=container

# --- stamp behaviour ---
run "record writes the stamp" ok "" ct.json 6.0.5 \
    -e capn_shape_cluster=mgmt -e capn_shape_instance_type=container -e capn_shape_privileged=true \
    -e capn_shape_storage_class=none -e capn_shape_record=true
if [ -f "$TMPD/state/mgmt-shape.yaml" ]; then echo "pass  stamp file created"; pass=$((pass+1));
else echo "FAIL  stamp file created"; fail=$((fail+1)); fi

run "privileged change on a live cluster -> BLOCKED" fail "kubeadm-time decision" ct.json 6.14 \
    -e capn_shape_cluster=mgmt -e capn_shape_instance_type=container -e capn_shape_privileged=false -e capn_shape_storage_class=none

run "stamp disagrees with Incus -> BLOCKED as inconsistent" fail "Inconsistent state" vm.json 6.0.5 \
    -e capn_shape_cluster=mgmt -e capn_shape_instance_type=virtual-machine -e capn_shape_storage_class=none

run "stale stamp with no instances -> greenfield" ok "Treating this as greenfield" empty.json 6.0.5 \
    -e capn_shape_cluster=mgmt -e capn_shape_instance_type=virtual-machine -e capn_shape_storage_class=none

# --- live privilege, observed from expanded_config (not from the stamp) ---
# The regression these exist for: the rack ran privileged nodes for 19 days while both the stamp and
# cluster-vars.yaml said unprivileged. Every case below is one the old guard passed.
run "live privileged, asks privileged -> no-op" ok "" ct-priv.json 6.14 \
    -e capn_shape_cluster=ptest -e capn_shape_instance_type=container -e capn_shape_privileged=true -e capn_shape_storage_class=none

run "live PRIVILEGED, asks unprivileged -> BLOCKED" fail "the RUNNING instances disagree" ct-priv.json 6.14 \
    -e capn_shape_cluster=ptest -e capn_shape_instance_type=container -e capn_shape_privileged=false -e capn_shape_storage_class=none

run "live unprivileged, asks unprivileged -> no-op" ok "" ct-unpriv.json 6.14 \
    -e capn_shape_cluster=ptest -e capn_shape_instance_type=container -e capn_shape_privileged=false -e capn_shape_storage_class=none

run "live UNPRIVILEGED, asks privileged -> BLOCKED" fail "the RUNNING instances disagree" ct-unpriv.json 6.14 \
    -e capn_shape_cluster=ptest -e capn_shape_instance_type=container -e capn_shape_privileged=true -e capn_shape_storage_class=none

# An absent security.privileged key with expanded_config PRESENT is Incus's default, i.e.
# unprivileged — it must read as false, not as unknown.
run "absent key reads as unprivileged" ok "" ct-unpriv-implicit.json 6.14 \
    -e capn_shape_cluster=ptest -e capn_shape_instance_type=container -e capn_shape_privileged=false -e capn_shape_storage_class=none

run "absent key vs asks privileged -> BLOCKED" fail "the RUNNING instances disagree" ct-unpriv-implicit.json 6.14 \
    -e capn_shape_cluster=ptest -e capn_shape_instance_type=container -e capn_shape_privileged=true -e capn_shape_storage_class=none

# The LB carries security.privileged=true in both unpriv fixtures on purpose: if it were ever
# counted as a node, the two "live unprivileged" cases above would fail.
run "the LB is not counted as a node" ok "" ct-unpriv.json 6.14 \
    -e capn_shape_cluster=ptest -e capn_shape_instance_type=container -e capn_shape_privileged=false -e capn_shape_storage_class=none

# No expanded_config at all is NOT evidence of unprivileged. Silence must skip the check, never
# satisfy it — a guard that reads silence as agreement is the bug being fixed.
run "no expanded_config -> check skipped, not failed" ok "" ct.json 6.14 \
    -e capn_shape_cluster=mgmt -e capn_shape_instance_type=container -e capn_shape_privileged=true -e capn_shape_storage_class=none

echo; echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ]
