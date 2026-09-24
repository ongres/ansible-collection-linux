#!/bin/bash
# Offline tests for the sysctl conflict check. The role runs for real against fixture sysctl.d
# trees in a temp directory; only `sysctl` is stubbed. No root, no kernel, runs anywhere.
#
# What they guard is a disagreement nobody sees. A value we lower because our filename happens to
# sort last; a value we declare that a later file has already overruled. Neither prints anything,
# on any host, ever — they print a limit that is too small weeks later, somewhere else. Every case
# below is one of those turned into a refusal or a deliberate no-op.
set -u
S="$(cd "$(dirname "$0")" && pwd)"
COLL="$(mktemp -d)"; mkdir -p "$COLL/ansible_collections/ongres"
# Four levels: conflicts -> tests -> sysctl -> roles -> the collection root.
ln -s "$(cd "$S/../../../.." && pwd)" "$COLL/ansible_collections/ongres/linux"
TMPD="$(mktemp -d)"
trap 'rm -rf "$COLL" "$TMPD"' EXIT
export ANSIBLE_COLLECTIONS_PATH="$COLL"
export PATH="$S/bin:$PATH"
export CALLS="$TMPD/calls"
pass=0; fail=0

# newcase <name>: a fresh fixture tree. etc/ outranks usr/, mirroring /etc/sysctl.d over
# /usr/lib/sysctl.d. The role's own file is written outside both, so the scan never reads it back.
newcase() {
  CASE="$1"
  FIX="$TMPD/$CASE"; rm -rf "$FIX"; mkdir -p "$FIX/etc" "$FIX/usr"
  OUT="$TMPD/$CASE-out"; rm -rf "$OUT"; mkdir -p "$OUT"
  CONF="$OUT/99-ongres-linux.conf"
  FINAL="$TMPD/$CASE-sysctl.conf"; : > "$FINAL"
}

# run <expect: ok|fail> <needle-in-output> [-e ...]
run() {
  local expect="$1" needle="$2"; shift 2
  : > "$CALLS"
  ansible-playbook -i localhost, "$S/conflicts.yml" \
    -e "sysctl_conf_path=$CONF" \
    -e "{\"sysctl_conf_dirs\":[\"$FIX/etc\",\"$FIX/usr\"]}" \
    -e "sysctl_conf_final_file=$FINAL" \
    "$@" >"$TMPD/out.txt" 2>&1
  # rc on its own line: `local got=ok` would overwrite $? with local's own status and every case
  # would read as a pass.
  local rc=$?
  local got=ok; [ $rc -ne 0 ] && got=fail
  local why=""
  [ "$got" != "$expect" ] && why="expected $expect, got $got"
  [ -z "$why" ] && [ -n "$needle" ] && ! grep -qF "$needle" "$TMPD/out.txt" && why="missing: $needle"
  if [ -z "$why" ]; then pass=$((pass+1)); printf '  ok   %s\n' "$DESC"
  else fail=$((fail+1)); printf '  FAIL %s — %s\n' "$DESC" "$why"; sed -n '1,40p' "$TMPD/out.txt"; fi
}

check() {  # check <description> <condition-as-string>
  if eval "$2"; then pass=$((pass+1)); printf '  ok   %s\n' "$1"
  else fail=$((fail+1)); printf '  FAIL %s\n' "$1"; fi
}

INOTIFY='fs.inotify.max_user_instances'

echo "== the safe direction =="
newcase raise
printf '%s = 1024\n' "$INOTIFY" > "$FIX/usr/50-incus.conf"
DESC="declaring more than another file asks for is allowed"
run ok "" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"8192\"}]}"
check "one line for the key"           '[ "$(grep -c "^fs.inotify" "$CONF")" = 1 ]'
check "holding our value"              'grep -qx "fs.inotify.max_user_instances = 8192" "$CONF"'
check "and it reloaded"                'grep -qx -- "--system" "$CALLS"'

newcase equal
printf '%s = 8192\n' "$INOTIFY" > "$FIX/usr/50-incus.conf"
DESC="declaring exactly what another file asks for is allowed"
run ok "" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"8192\"}]}"

newcase unrelated
printf 'vm.max_map_count = 262144\n' > "$FIX/usr/50-incus.conf"
DESC="a file setting other keys is not a conflict"
run ok "" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"512\"}]}"

echo "== the bug this exists for =="
newcase lower
printf '%s=1048576\n' "$INOTIFY" > "$FIX/usr/50-incus.conf"
DESC="a weaker value is refused, naming the file that asked for more"
run fail "50-incus.conf" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"512\"}]}"
check "it prints both sides"           'grep -q "declares 512" "$TMPD/out.txt" && grep -q "asks for 1048576" "$TMPD/out.txt"'
check "nothing was written"            '[ ! -f "$CONF" ]'
check "and nothing was reloaded"       '[ ! -s "$CALLS" ]'

newcase lower-many
printf '%s = 1048576\n' "$INOTIFY" > "$FIX/usr/50-incus.conf"
printf 'vm.max_map_count = 262144\n' >> "$FIX/usr/50-incus.conf"
DESC="every conflicting key is listed, not just the first"
run fail "vm.max_map_count" \
  -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"512\"},{\"name\":\"vm.max_map_count\",\"value\":\"65530\"}]}"
check "the inotify one is there too"   'grep -q "fs.inotify.max_user_instances: this host declares 512" "$TMPD/out.txt"'

echo "== the mirror image: a declaration that could never apply =="
newcase defeated
printf '%s = 8192\n' "$INOTIFY" > "$FIX/etc/zz-docker.conf"
DESC="a key a later-sorting file also sets is refused"
run fail "zz-docker.conf" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"4096\"}]}"
check "it says who wins"               'grep -q "sets 8192 later" "$TMPD/out.txt"'

newcase finalfile
printf '%s = 8192\n' "$INOTIFY" > "$FINAL"
DESC="/etc/sysctl.conf is applied last of all, so it defeats us too"
run fail "sets 8192 later" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"4096\"}]}"

echo "== the escape hatch, which has to work in both directions =="
newcase allow-lower
printf 'kernel.apparmor_restrict_unprivileged_userns = 1\n' > "$FIX/usr/10-apparmor.conf"
DESC="a key named in sysctl_allow_conflict may be weakened"
run ok "" -e '{"sysctl_allow_conflict":["kernel.apparmor_restrict_unprivileged_userns"],
              "sysctl_extra":[{"name":"kernel.apparmor_restrict_unprivileged_userns","value":"0"}]}'
check "and it is written"              'grep -qx "kernel.apparmor_restrict_unprivileged_userns = 0" "$CONF"'

newcase allow-defeated
printf '%s = 8192\n' "$INOTIFY" > "$FIX/etc/zz-docker.conf"
DESC="a key named in sysctl_allow_conflict may also be defeated"
run ok "" -e "{\"sysctl_allow_conflict\":[\"$INOTIFY\"],
              \"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"4096\"}]}"

echo "== values that are not numbers =="
newcase text-differs
printf 'kernel.core_pattern = |/usr/lib/systemd/systemd-coredump\n' > "$FIX/usr/50-coredump.conf"
DESC="replacing a non-numeric value with a different one is refused"
run fail "50-coredump.conf" -e '{"sysctl_extra":[{"name":"kernel.core_pattern","value":"core"}]}'

newcase text-same
printf 'kernel.core_pattern = core\n' > "$FIX/usr/50-coredump.conf"
DESC="restating the same non-numeric value is not a conflict"
run ok "" -e '{"sysctl_extra":[{"name":"kernel.core_pattern","value":"core"}]}'

echo "== reading sysctl.d the way the kernel reads it =="
newcase shadow
printf '%s = 1048576\n' "$INOTIFY" > "$FIX/usr/50-incus.conf"
printf '%s = 256\n'     "$INOTIFY" > "$FIX/etc/50-incus.conf"
DESC="the same basename in /etc shadows the one in /usr/lib entirely"
run ok "" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"512\"}]}"

newcase ordering
printf '%s = 1048576\n' "$INOTIFY" > "$FIX/etc/10-incus.conf"
printf '%s = 256\n'     "$INOTIFY" > "$FIX/etc/60-later.conf"
DESC="among files before ours, the last one read is the one that counts"
run ok "" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"512\"}]}"

newcase comments
{ printf '# %s = 1048576\n' "$INOTIFY"
  printf '; %s = 1048576\n' "$INOTIFY"
  printf '\n   \n'
  printf 'not a setting at all\n'; } > "$FIX/usr/50-incus.conf"
DESC="comments, blank lines and junk are not settings"
run ok "" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"512\"}]}"

newcase spellings
printf -- '-fs/inotify/max_user_instances = 1048576\n' > "$FIX/usr/50-incus.conf"
DESC="a '-' prefix and '/' separators name the very same key"
run fail "50-incus.conf" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"512\"}]}"

newcase ownfile
printf '%s = 1048576\n' "$INOTIFY" > "$FIX/etc/99-ongres-linux.conf"
DESC="the role's own file is never a conflict with itself"
run ok "" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"512\"}]}"

newcase nodirs
rm -rf "$FIX/usr"
DESC="a directory that does not exist is not an error"
run ok "" -e "{\"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"512\"}]}"

echo "== what gets written =="
newcase dedupe
DESC="a key declared in both lists is rendered once"
run ok "" -e "{\"sysctl_default\":[{\"name\":\"$INOTIFY\",\"value\":\"512\"}],
              \"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"8192\"}]}"
check "exactly one line"               '[ "$(grep -c "^fs.inotify" "$CONF")" = 1 ]'
check "and the later value wins"       'grep -qx "fs.inotify.max_user_instances = 8192" "$CONF"'

newcase empty
printf '%s = 1048576\n' "$INOTIFY" > "$FIX/usr/50-incus.conf"
DESC="a host that declares nothing is not a conflict"
run ok ""
check "and the file carries no settings" '[ "$(grep -cv "^#" "$CONF")" = 0 ]'

newcase unmanaged
printf '%s = 1048576\n' "$INOTIFY" > "$FIX/usr/50-incus.conf"
DESC="the check can be switched off, and then it does not fire"
run ok "" -e "{\"sysctl_manage_conflicts\":false,
              \"sysctl_extra\":[{\"name\":\"$INOTIFY\",\"value\":\"512\"}]}"
check "and the weaker value is written" 'grep -qx "fs.inotify.max_user_instances = 512" "$CONF"'

echo; echo "== $pass passed, $fail failed =="
[ $fail -eq 0 ]
