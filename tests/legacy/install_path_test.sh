#!/bin/bash
# Installer path resolution.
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
probe_url() { PROBE_CODE=200; }
IW_INSTALLED=1; IW_VERSION=14.3.0.13
ICEWARP_PARS_AVAN_URL="https://pa.example/source/IceWarpServer-14.3.0_RHEL9_x64.tar.gz"
pars_avan_list_packages() { printf "%s\n" "14.3.0.14|IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz|https://pa.example/source/IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz"; }
_pa_trace_reset; probe_pars_avan || true

# The URL used to INSTALL must be the resolved one, not the stale constant.
install_url="$IW_PA_URL"
ck "install uses the resolved URL" "$install_url" "https://pa.example/source/IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz"
ck "install URL is NOT the stale constant" "$([ "$install_url" = "$ICEWARP_PARS_AVAN_URL" ] && echo bad || echo good)" "good"
ck "install URL contains .14" "$(printf "%s" "$install_url" | grep -c "14\.3\.0\.14")" "1"
# and the code agrees: choice 2 assigns IW_PA_URL
ck "choice 2 assigns IW_PA_URL" "$(grep -cF 'url="${IW_PA_URL}"' bootstrap.sh)" "1"
ck "choice 2 does NOT assign the constant" "$(grep -cF 'url="${ICEWARP_PARS_AVAN_URL}"' bootstrap.sh)" "0"
rm -rf "$TMP"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail