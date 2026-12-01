#!/bin/bash
# Pars Avan package resolution.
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
source ./bootstrap.sh
TMP_DIR="$TMP"; LOG_FILE=""
pass=0; fail=0
ck() { if [ "$2" = "$3" ]; then echo "PASS: $1"; pass=$((pass+1)); else echo "FAIL: $1 (got '$2' want '$3')"; fail=$((fail+1)); fi }
_dl_creds_ensure() { AUTH_USER=u; AUTH_PASS=p; return 0; }
get_exact_remote_version() { printf "14.3.0.14"; }
IW_INSTALLED=1; IW_VERSION=14.3.0.13

# THE EXACT STALE VALUE THE OLD TARBALL SHIPS (no .14).
ICEWARP_PARS_AVAN_URL="https://parsavan.example/source/IceWarpServer-14.3.0_RHEL9_x64.tar.gz"
# The manifest lists the CORRECT build. A call to the stale name must never happen.
pars_avan_list_packages() {
    echo "CALLED_WITH=$1" >> "$TMP/calls.log"
    printf "%s\n" "14.3.0.14|IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz|https://parsavan.example/source/IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz"
}
probe_url() { PROBE_CODE=200; }
_pa_trace_reset
probe_pars_avan && rc=0 || rc=$?
echo "  -> rc=$rc url=$IW_PA_URL ver=$IW_PA_VERSION"
ck "stale tar.gz resolved to the .14 package" "$IW_PA_URL" "https://parsavan.example/source/IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz"
ck "the stale .0 name is NEVER probed" "$(grep -c "IceWarpServer-14.3.0_RHEL9" <<< "${IW_PA_URL}")" "0"
ck "the directory passed to the resolver drops the filename" "$(grep -c "CALLED_WITH=https://parsavan.example/source$" "$TMP/calls.log")" "1"
ck "version comes from the archive" "$IW_PA_VERSION" "14.3.0.14"
ck "reports OK" "$IW_PA_OK" "1"

# A directory value behaves the same way.
ICEWARP_PARS_AVAN_URL="https://parsavan.example/source/"
_pa_trace_reset
probe_pars_avan && rc=0 || rc=$?
ck "directory value -> .14" "$IW_PA_URL" "https://parsavan.example/source/IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz"

# An empty manifest must NOT be a silent 404 - it must name the status.
pars_avan_list_packages() { _pa_trace "manifest" "x/VERSION" "401"; return 1; }
pars_avan_resolve_package() { return 1; }
pars_avan_versions_from_manifest() { _pa_trace "manifest" "x/VERSION" "401"; return 1; }
_pa_trace_reset
probe_pars_avan || true
echo "  -> code=$IW_PA_CODE msg=$IW_PA_MSG"
ck "empty manifest + 401 -> 401" "$IW_PA_CODE" "401"
ck "the message names credentials" "$(printf "%s" "$IW_PA_MSG" | grep -ci credential)" "1"
rm -rf "$TMP"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail