#!/bin/bash
# Version normalisation and the Pars Avan probe.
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

# A VERSION that names a package must be normalised to its DIRECTORY.
cat > "$TMP/VERSION" <<EOF
AGENT_VERSION="0.8.1"
ICEWARP_TARGET="14.3.0.13"
ICEWARP_OFFICIAL_REPO="https://dl.icewarp.com/server/RedHat/RedHat9/icewarp14/"
ICEWARP_PARS_AVAN_URL="https://parsavan.com/support/iceautochecker/linux-agent/source/IceWarpServer-14.3.0_RHEL9_x64.tar.gz"
EOF
IW_INSTALLED=0; IW_VERSION="Not Installed"
read_target_version
echo "  -> ${ICEWARP_PARS_AVAN_URL}"
ck "stale package name becomes a directory" "$ICEWARP_PARS_AVAN_URL" "https://parsavan.com/support/iceautochecker/linux-agent/source/"
ck "no .tar.gz survives" "$(printf "%s" "$ICEWARP_PARS_AVAN_URL" | grep -c tar.gz)" "0"
ck "trailing slash present" "$(printf "%s" "$ICEWARP_PARS_AVAN_URL" | grep -c "/$")" "1"

# A directory VERSION is left untouched.
cat > "$TMP/VERSION" <<EOF
AGENT_VERSION="0.8.1"
ICEWARP_TARGET="14.3.0.13"
ICEWARP_PARS_AVAN_URL="https://parsavan.com/support/iceautochecker/linux-agent/source/"
EOF
read_target_version
ck "directory stays a directory" "$ICEWARP_PARS_AVAN_URL" "https://parsavan.com/support/iceautochecker/linux-agent/source/"

# And the probe still resolves the newest build from the manifest.
_dl_creds_ensure() { AUTH_USER=u; AUTH_PASS=p; return 0; }
get_exact_remote_version() { printf "14.3.0.14"; }
probe_url() { PROBE_CODE=200; }
pars_avan_list_packages() { printf "%s\n" "14.3.0.14|IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz|https://parsavan.com/support/iceautochecker/linux-agent/source/IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz"; }
IW_INSTALLED=1; IW_VERSION=14.3.0.13
_pa_trace_reset; probe_pars_avan || true
ck "end-to-end resolves .14" "$IW_PA_URL" "https://parsavan.com/support/iceautochecker/linux-agent/source/IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz"
ck "reports OK" "$IW_PA_OK" "1"
ck "version read from the archive" "$IW_PA_VERSION" "14.3.0.14"
rm -rf "$TMP"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail