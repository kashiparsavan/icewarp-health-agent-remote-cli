#!/bin/bash
# Configure CSF verification flow.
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

# The verification predicate must catch the EXACT error from the server.
bad="Can't locate lib.pm in @INC (@INC contains: /usr/local/lib64/perl5) at /sbin/csf line 30."
ck "detects Can't locate" "$(printf "%s" "$bad" | grep -qiE "Can't locate|BEGIN failed" && echo yes)" "yes"
ck "detects BEGIN failed" "$(printf "%s" "BEGIN failed--compilation aborted at /sbin/csf line 30." | grep -qiE "Can't locate|BEGIN failed" && echo yes)" "yes"

# A healthy csf -v output must NOT be rejected.
good="ConfigServer Security & Firewall 15.10"
ck "accepts a healthy version line" "$(printf "%s" "$good" | grep -qiE "Can't locate|BEGIN failed" && echo bad || echo yes)" "yes"

# The function must call csf -v and treat a non-zero exit as failure.
body="$(declare -f install_csf)"
ck "calls csf -v" "$(printf "%s" "$body" | grep -c "csf -v")" "1"
ck "checks the exit code" "$([ "$(printf '%s' "$body" | grep -c '_crc')" -ge 1 ] && echo yes)" "yes"
ck "reports the failure clearly" "$(printf "%s" "$body" | grep -c "cannot run")" "1"
ck "names the perl packages on failure" "$(printf "%s" "$body" | grep -c "SEC_CSF_PKGS")" "1"

# Dependencies must be installed BEFORE install.sh, not after.
deps_line=$(printf "%s" "$body" | grep -n "_pkg_install_csf_deps" | head -1 | cut -d: -f1)
inst_line=$(printf "%s" "$body" | grep -n "install.sh" | head -1 | cut -d: -f1)
ck "deps run before install.sh" "$([ -n "$deps_line" ] && [ -n "$inst_line" ] && [ "$deps_line" -lt "$inst_line" ] && echo yes)" "yes"
ck "aborts when deps fail" "$(printf "%s" "$body" | grep -c "installation aborted")" "1"

rm -rf "$TMP"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail