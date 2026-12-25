#!/bin/bash
# Offline test for the manifest staging (one reproducible archive, swapped in whole). No rack, no Incus.
#
# The prune is the part worth testing: `copy` never removes, so a file deleted or renamed in the
# source lingers in the staging area, and the stages that follow apply manifests BY PATH from there.
#
# Case 3 is the one that matters most. The source is normally playbook-relative and so contains
# `../..`, while `find` returns resolved paths; comparing them without normalising makes every
# staged file look stale, and the prune then deletes the entire staging area.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
COLL="$(mktemp -d)"; mkdir -p "$COLL/ansible_collections/ongres"
ln -s "$(cd "$S/../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
WORK="$(mktemp -d)"; SRC="$(mktemp -d)"
trap 'rm -rf "$COLL" "$WORK" "$SRC"' EXIT
export ANSIBLE_COLLECTIONS_PATH="$COLL"
pass=0; fail=0
ck(){ if [ "$2" = "$3" ]; then echo "pass  $1"; pass=$((pass+1)); else echo "FAIL  $1 — expected '$3', got '$2'"; fail=$((fail+1)); fi; }

stage(){ ansible-playbook -i localhost, "$S/test.yml" \
  -e capn_bootstrap_workdir="$WORK" -e capn_bootstrap_manifests_src="$1" >"$WORK/out.txt" 2>&1; }
staged(){ cd "$WORK/clusters" 2>/dev/null && find . -type f | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' '; }

mkdir -p "$SRC/alpha/nodes/virtual-machine"
echo a > "$SRC/alpha/cluster.yaml"
echo b > "$SRC/alpha/nodes/virtual-machine/workers.yaml"

# 1. first stage copies everything
stage "$SRC/"
ck "stages the source tree" "$(staged)" "alpha/cluster.yaml alpha/nodes/virtual-machine/workers.yaml "

# 2. a file deleted from the source is pruned from staging
rm "$SRC/alpha/nodes/virtual-machine/workers.yaml"
stage "$SRC/"
ck "prunes a file deleted from the source" "$(staged)" "alpha/cluster.yaml "

# 3. A source path containing ../.. must not make everything look stale
mkdir -p "$SRC/alpha/nodes/container"
echo c > "$SRC/alpha/nodes/container/workers.yaml"
stage "$SRC/../$(basename "$SRC")/"
ck "an unnormalised source path prunes nothing" "$(staged)" "alpha/cluster.yaml alpha/nodes/container/workers.yaml "

# 4. a rename leaves no predecessor behind
mv "$SRC/alpha/cluster.yaml" "$SRC/alpha/cluster-renamed.yaml"
stage "$SRC/"
ck "a rename leaves no stale predecessor" "$(staged)" "alpha/cluster-renamed.yaml alpha/nodes/container/workers.yaml "

# 5. idempotent: nothing changes on a repeat run
stage "$SRC/"
ck "second run reports no changes" "$(grep -c 'changed=0' "$WORK/out.txt")" "1"

# 6. the archive is reproducible: built twice from the same tree, byte for byte the same
python3 "$S/../files/reproducible_tgz.py" "$SRC" "$WORK/a.tgz"; sleep 1; touch "$SRC/alpha/cluster-renamed.yaml"
python3 "$S/../files/reproducible_tgz.py" "$SRC" "$WORK/b.tgz"
ck "the same files give the same archive, whatever their mtimes" "$(cmp -s "$WORK/a.tgz" "$WORK/b.tgz" && echo same)" "same"

# 7. an empty or missing source refuses, and the staged tree survives
before="$(staged)"
stage "$SRC/does-not-exist/"
ck "a missing source fails the play" "$(grep -c 'refusing to build an empty archive' "$WORK/out.txt")" "1"
ck "a missing source leaves the staged tree alone" "$(staged)" "$before"

# 8. a run that died between copying the archive and swapping it in is finished next time
echo d > "$SRC/alpha/new.yaml"
stage "$SRC/"
rm -rf "$WORK/clusters"; echo stale > "$WORK/clusters.sha1"
stage "$SRC/"
ck "an unfinished swap is redone, not trusted" "$(staged)" "alpha/cluster-renamed.yaml alpha/new.yaml alpha/nodes/container/workers.yaml "

# 9. --check with a changed source: passes, reports the change, and touches nothing. The copy does not
# happen in check mode, so it has no checksum, and the extract used to fail on that (rack, 2026-10-21).
echo e > "$SRC/alpha/checked.yaml"
before="$(staged)"
ansible-playbook -i localhost, "$S/test.yml" --check \
  -e capn_bootstrap_workdir="$WORK" -e capn_bootstrap_manifests_src="$SRC/" >"$WORK/out.txt" 2>&1
ck "--check passes with a changed source" "$?" "0"
ck "--check reports the copy as changed" "$(grep -c 'changed=[1-9]' "$WORK/out.txt")" "1"
ck "--check leaves the staged tree alone" "$(staged)" "$before"

echo; echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ]
