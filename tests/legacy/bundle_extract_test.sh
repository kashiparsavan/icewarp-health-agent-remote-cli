#!/bin/bash
# ZipCrypto extraction with the resolved password.
#
# Migrated from the ad-hoc scratch suite so a fresh clone can run it.
# The body below is the original assertion set; only the header and the
# path to bootstrap.sh were changed so it works from the repository.
# ============================================================
set -u
. "$(dirname "${BASH_SOURCE[0]}")/../lib/harness.sh"
. "$TESTS_DIR/lib/sandbox.sh"
sandbox_init || { echo 'sandbox_init failed' >&2; exit 1; }
cd "$REPO_ROOT" || exit 1
export HEALTH_AGENT_NO_MAIN=1
set -u
TMP="$(mktemp -d)"
export HEALTH_AGENT_NO_MAIN=1
export AGENT_DIR="$TMP"
export DL_CRED_FILE="$TMP/.sys_profile"
source ./bootstrap.sh
TMP_DIR="$TMP"; LOG_FILE=""
pass=0; fail=0
ck() { if [ "$2" = "$3" ]; then echo "PASS: $1"; pass=$((pass+1)); else echo "FAIL: $1 (got '$2' want '$3')"; fail=$((fail+1)); fi }
ZIP="C:/Users/mrkashi/AppData/Local/Temp/enc.zip"

# THE EXACT COMMAND THE FIX PRODUCES, against a real ZipCrypto archive.
SEC_BUNDLE_PASS="s3cret"
D="$(mktemp -d)"
unzip -q -o -P "${SEC_BUNDLE_PASS}" "$ZIP" -d "$D" < /dev/null 2>&1; rc=$?
ck "correct password extracts" "$rc" "0"
ck "file 1 present" "$([ -f "$D/csf-firewall-v15.10.tgz" ] && echo yes)" "yes"
ck "file 2 present" "$([ -f "$D/nginx-1.30.6.tar.gz" ] && echo yes)" "yes"
ck "content decrypted" "$(cat "$D/csf-firewall-v15.10.tgz")" "CSFDATA"

# THE BUG: an EMPTY password is what produced exit 82 on the server.
SEC_BUNDLE_PASS=""
D2="$(mktemp -d)"
unzip -q -o -P "${SEC_BUNDLE_PASS}" "$ZIP" -d "$D2" < /dev/null >/dev/null 2>&1; rc=$?
ck "empty password is exit 82" "$rc" "82"

# A WRONG password is also 82 - the code must not claim corruption.
SEC_BUNDLE_PASS="nope"
D3="$(mktemp -d)"
unzip -q -o -P "${SEC_BUNDLE_PASS}" "$ZIP" -d "$D3" < /dev/null >/dev/null 2>&1; rc=$?
ck "wrong password is exit 82" "$rc" "82"

# The guard fires BEFORE unzip, so 82 can no longer be reached via an
# unset password: _bundle_pass_ensure refuses to hand back an empty value.
SEC_BUNDLE_PASS=""
printf "AGENT_DL_USER='u'\nAGENT_DL_PASS='p'\n" > "$DL_CRED_FILE"
_bundle_pass_ensure && r=0 || r=1
ck "no password -> guard refuses" "$r" "1"
ck "SEC_BUNDLE_PASS still empty" "$SEC_BUNDLE_PASS" ""

rm -rf "$TMP" "$D" "$D2" "$D3"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail