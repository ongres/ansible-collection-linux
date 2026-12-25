#!/bin/bash
# Offline tests for the Incus storage prerequisite asserts. `incus` is a stub fed by environment
# variables, so these run anywhere — no rack, no Incus, no cluster.
#
# What these guard is a class of failure that does not look like its cause. Without
# `volume.zfs.delegate` on the pool, an unprivileged node's kubelet dies with "failed to get
# rootfs info", naming neither ZFS delegation nor privilege; without `security.shifted` on a
# host-shared volume, Incus silently falls back to chowning millions of inodes at instance start
# and the build appears to hang. The asserts turn both into a refusal that names the role that
# owns the setting.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
COLL="$(mktemp -d)"; mkdir -p "$COLL/ansible_collections/ongres"
ln -s "$(cd "$S/../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
TMPD="$(mktemp -d)"
trap 'rm -rf "$COLL" "$TMPD"' EXIT
export ANSIBLE_COLLECTIONS_PATH="$COLL"
export PATH="$S/bin:$PATH"
pass=0; fail=0

# run <expect: ok|fail> <needle-in-output> -e ...
run() {
  local expect="$1" needle="$2"; shift 2
  # workdir into the scratch dir: the role's default is /var/lib/capi-bootstrap, which a test
  # running as a normal user cannot create — and that failure would otherwise be read as the
  # assert under test failing.
  ansible-playbook -i localhost, "$S/storage.yml" \
    -e "capn_bootstrap_workdir=$TMPD/work" "$@" >"$TMPD/out.txt" 2>&1
  # rc captured on the SAME line: `local got=ok` would reset $? to local's own status, and every
  # case would then read as a pass.
  local rc=$?
  local got=ok; [ $rc -ne 0 ] && got=fail
  local why=""
  [ "$got" != "$expect" ] && why="expected $expect, got $got"
  [ -z "$why" ] && [ -n "$needle" ] && ! grep -qF "$needle" "$TMPD/out.txt" && why="missing: $needle"
  if [ -z "$why" ]; then pass=$((pass+1)); printf '  ok   %s\n' "$DESC"
  else fail=$((fail+1)); printf '  FAIL %s — %s\n' "$DESC" "$why"; sed -n '1,25p' "$TMPD/out.txt"; fi
}

POOL_OK='name: default
config:
  volume.zfs.delegate: "true"
  source: zp0/incus'
POOL_MISSING='name: default
config:
  source: zp0/incus'
VOL_OK='name: ci-cache
config:
  size: 128GiB
  security.shifted: "true"'
VOL_MISSING='name: ci-cache
config:
  size: 128GiB'

echo "== the pool =="
DESC="configured pool passes"
POOL_YAML="$POOL_OK" run ok "" -e '{"capn_bootstrap_pool_config": {"volume.zfs.delegate": "true"}}'

DESC="missing pool key is refused, and names the owning role"
POOL_YAML="$POOL_MISSING" run fail "ongres.linux.incus" \
  -e '{"capn_bootstrap_pool_config": {"volume.zfs.delegate": "true"}}'

DESC="the refusal says what it found"
POOL_YAML="$POOL_MISSING" run fail "(unset)" \
  -e '{"capn_bootstrap_pool_config": {"volume.zfs.delegate": "true"}}'

# Incus returns the string "true"; YAML would give the boolean True. A check that reads false for a
# correctly-configured pool is worse than no check, so this must pass.
DESC="unquoted YAML true still matches the string form"
POOL_YAML='name: default
config:
  volume.zfs.delegate: true' run ok "" \
  -e '{"capn_bootstrap_pool_config": {"volume.zfs.delegate": "true"}}'

DESC="a wrong VALUE is refused, not just a missing key"
POOL_YAML='name: default
config:
  volume.zfs.delegate: "false"' run fail "needs volume.zfs.delegate=true" \
  -e '{"capn_bootstrap_pool_config": {"volume.zfs.delegate": "true"}}'

DESC="empty pool config asserts nothing, and reads no pool"
run ok "" -e '{"capn_bootstrap_pool_config": {}}'

echo "== custom volumes =="
DESC="configured volume passes"
VOL_ci_cache_YAML="$VOL_OK" run ok "" \
  -e '{"capn_bootstrap_volume_config": [{"name": "ci-cache", "project": "capn", "config": {"security.shifted": "true"}}]}'

DESC="missing security.shifted is refused, naming what it found and what it needs"
VOL_ci_cache_YAML="$VOL_MISSING" run fail "security.shifted is '(unset)', needs 'true'" \
  -e '{"capn_bootstrap_volume_config": [{"name": "ci-cache", "project": "capn", "config": {"security.shifted": "true"}}]}'

DESC="the refusal says the window is now, between teardown and build"
VOL_ci_cache_YAML="$VOL_MISSING" run fail "between the teardown and the build" \
  -e '{"capn_bootstrap_volume_config": [{"name": "ci-cache", "project": "capn", "config": {"security.shifted": "true"}}]}'

# A volume that cannot be read is NOT evidence that it is configured. This is the same mistake the
# shape guard had to be fixed for: silence must never satisfy a check.
DESC="an unreadable volume is refused, not passed"
VOL_ci_cache_RC=1 VOL_ci_cache_ERR="Error: not found" run fail "could not be read" \
  -e '{"capn_bootstrap_volume_config": [{"name": "ci-cache", "project": "capn", "config": {"security.shifted": "true"}}]}'

# The comparison is lowercased; the MESSAGE must not be. Reporting `128gib` back at someone who
# wrote `128GiB` invites them to go looking for a second problem that is not there.
DESC="the message reports values as written, not normalised"
VOL_ci_cache_YAML="$VOL_OK" run fail "size is '128GiB', needs '999GiB'" \
  -e '{"capn_bootstrap_volume_config": [{"name": "ci-cache", "project": "capn", "config": {"security.shifted": "true", "size": "999GiB"}}]}'

DESC="two volumes, the second wrong"
VOL_ci_cache_YAML="$VOL_OK" VOL_other_YAML="$VOL_MISSING" run fail "other" \
  -e '{"capn_bootstrap_volume_config": [{"name": "ci-cache", "config": {"security.shifted": "true"}}, {"name": "other", "config": {"security.shifted": "true"}}]}'

# Same normalisation trap one level down, and it did catch a real bug: the volume fixtures all
# quoted their values, so only the pool case exposed it.
DESC="unquoted YAML true matches on a volume too"
VOL_ci_cache_YAML='name: ci-cache
config:
  security.shifted: true' run ok "" \
  -e '{"capn_bootstrap_volume_config": [{"name": "ci-cache", "config": {"security.shifted": "true"}}]}'

DESC="empty volume config asserts nothing"
run ok "" -e '{"capn_bootstrap_volume_config": []}'

echo; echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ]
