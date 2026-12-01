#!/bin/bash
# Configure CSF reload path.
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
show_pane() { :; }
_dnf_repo_keys_import() { return 1; }
_dnf_repo_keys_present() { return 1; }
_dnf_log_tail() { :; }

# On THIS host dnf is absent, so the function must stop with a clear message
# instead of pretending to install. That is the real contract to prove.
SEC_CSF_MODULES=(lib This::Is::Definitely::Absent)
LOG_BUFFER=()
_pkg_install_csf_deps; rc=$?
ck "no dnf -> returns 1" "$rc" "1"
ck "no dnf -> says so" "$(printf "%s\n" "${LOG_BUFFER[@]}" | grep -c "dnf is not available")" "1"
ck "still names the missing module first" "$(printf "%s\n" "${LOG_BUFFER[@]}" | grep -c "Definitely::Absent")" "1"

# With dnf SHIMMED ONTO PATH, the install path must run and then fail on the
# module check -- proving dnf is called and the verification is real.
mkdir -p "$TMP/bin"
printf "#!/bin/sh\nexit 0\n" > "$TMP/bin/dnf"
chmod +x "$TMP/bin/dnf"
CALLS=0
_dnf_install_pkgs() { CALLS=$((CALLS+1)); return 0; }
PATH="$TMP/bin:$PATH"
LOG_BUFFER=()
_pkg_install_csf_deps; rc=$?
ck "dnf present -> dnf received a call" "$([ "$CALLS" -ge 1 ] && echo yes)" "yes"
ck "still-missing module -> returns 1" "$rc" "1"
ck "names the module" "$([ "$(printf '%s\n' "${LOG_BUFFER[@]}" | grep -c 'Definitely::Absent')" -ge 1 ] && echo yes)" "yes"
ck "explains lib.pm" "$(printf "%s\n" "${LOG_BUFFER[@]}" | grep -c "lib.pm")" "1"
ck "gives manual commands" "$(printf "%s\n" "${LOG_BUFFER[@]}" | grep -c "dnf install -y")" "2"
ck "mentions epel" "$([ "$(printf '%s\n' "${LOG_BUFFER[@]}" | grep -c 'epel-release')" -ge 1 ] && echo yes)" "yes"

# All modules present -> no dnf call at all.
SEC_CSF_MODULES=(lib JSON::PP)
CALLS=0
LOG_BUFFER=()
_pkg_install_csf_deps; rc=$?
ck "all present -> 0" "$rc" "0"
ck "all present -> dnf untouched" "$CALLS" "0"
ck "all present -> says so" "$(printf "%s\n" "${LOG_BUFFER[@]}" | grep -c "already present")" "1"

rm -rf "$TMP"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail