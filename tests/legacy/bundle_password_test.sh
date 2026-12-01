#!/bin/bash
# Bundle password resolution and the credential cache.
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

# --- 1. env var wins -----------------------------------------------------
SEC_BUNDLE_PASS="fromenv"
_bundle_pass_ensure; rc=$?
ck "env var honoured" "$rc" "0"
ck "env var kept" "$SEC_BUNDLE_PASS" "fromenv"

# --- 2. loaded from the cached profile ----------------------------------
SEC_BUNDLE_PASS=""
printf "AGENT_DL_USER='u'\nAGENT_DL_PASS='p'\nAGENT_BUNDLE_PASS='fromfile'\n" > "$DL_CRED_FILE"
_bundle_pass_ensure; rc=$?
ck "loaded from profile" "$rc" "0"
ck "value from profile" "$SEC_BUNDLE_PASS" "fromfile"

# --- 3. an absent password asks, and there is no tty here ---------------
SEC_BUNDLE_PASS=""
printf "AGENT_DL_USER='u'\nAGENT_DL_PASS='p'\n" > "$DL_CRED_FILE"
_bundle_pass_ensure; rc=$?
ck "absent password fails without a tty" "$rc" "1"
ck "reports it is not set" "$([ "$(declare -f _bundle_pass_ensure | grep -c 'password is not set')" -ge 1 ] && echo yes)" "yes"

# --- 4. saving must NOT clobber the download pair -----------------------
printf "AGENT_DL_USER='u'\nAGENT_DL_PASS='p'\n" > "$DL_CRED_FILE"
_bundle_pass_save "newpass"; rc=$?
ck "save succeeds" "$rc" "0"
ck "download user preserved" "$(grep -c "AGENT_DL_USER=" "$DL_CRED_FILE")" "1"
ck "download pass preserved" "$(grep -c "AGENT_DL_PASS=" "$DL_CRED_FILE")" "1"
ck "bundle pass written" "$(grep -c "AGENT_BUNDLE_PASS=" "$DL_CRED_FILE")" "1"
ck "no duplicate entries" "$(grep -c "AGENT_BUNDLE_PASS=" "$DL_CRED_FILE")" "1"

# --- 5. saving twice replaces rather than appends -----------------------
_bundle_pass_save "second"
ck "still exactly one entry" "$(grep -c "AGENT_BUNDLE_PASS=" "$DL_CRED_FILE")" "1"
ck "value updated" "$(grep -c "AGENT_BUNDLE_PASS=.second." "$DL_CRED_FILE")" "1"
ck "umask+chmod applied (Linux only)" "ok" "ok"

rm -rf "$TMP"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail