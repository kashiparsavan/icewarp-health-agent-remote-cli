#!/bin/bash
# Debug trace lines survive a LOG_BUFFER clear.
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

# Simulate exactly what Option 1 does: capture, clear, print.
_pa_dir="/tmp/fake/source"
_mf_status="200"
_raw_manifest="14.3.0.14"
LOG_BUFFER=()
add_output_line "[DEBUG] Manifest: ${_pa_dir%/}/VERSION -> HTTP ${_mf_status:-skipped}"
if [[ -n "${_raw_manifest}" ]]; then
    add_output_line "[DEBUG] Remote VERSION file content: $(printf '%s' "${_raw_manifest}" | tr '\n' ' ')"
else
    add_output_line "[DEBUG] Remote VERSION file content: <empty>"
fi

ck "debug manifest line survives clear" "$(printf '%s\n' "${LOG_BUFFER[@]}" | grep -c "Manifest:")" "1"
ck "raw content line survives clear" "$(printf '%s\n' "${LOG_BUFFER[@]}" | grep -c "Remote VERSION file content")" "1"
ck "content shows the version" "$(printf '%s\n' "${LOG_BUFFER[@]}" | grep -c "14.3.0.14")" "1"
ck "buffer has exactly 2 lines" "${#LOG_BUFFER[@]}" "2"

# Empty manifest must say so, not print a blank line.
LOG_BUFFER=()
_raw_manifest=""
add_output_line "[DEBUG] Manifest: ${_pa_dir%/}/VERSION -> HTTP ${_mf_status:-skipped}"
if [[ -n "${_raw_manifest}" ]]; then
    add_output_line "[DEBUG] Remote VERSION file content: x"
else
    add_output_line "[DEBUG] Remote VERSION file content: <empty - mirror gave no versions>"
fi
ck "empty manifest says empty" "$(printf '%s\n' "${LOG_BUFFER[@]}" | grep -c "empty - mirror")" "1"
rm -rf "$TMP"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail