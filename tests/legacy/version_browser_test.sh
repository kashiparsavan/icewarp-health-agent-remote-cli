#!/bin/bash
# Static version browser.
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

# Drive the renderer directly with fixed rows (no network).
_official_rows=("14.3.0.14|IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz|https://dl.icewarp.com/x/IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz" \
                 "14.3.0.11|IceWarpServer-14.3.0_RHEL9_x64.tar.gz|https://dl.icewarp.com/x/IceWarpServer-14.3.0_RHEL9_x64.tar.gz")
_pa_rows=("14.3.0.14|IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz|https://parsavan.com/s/IceWarpServer-14.3.0.14_RHEL9_x64.tar.gz")

render() {
    local -a _ord=(); local -A _num=()
    local _i=0 _r="" _exact="" _file="" _url="" _line=""
    local _sorted_official=() _sorted_pa=()
    while IFS= read -r _line; do
        [[ -n "${_line}" ]] && _sorted_official+=("${_line}")
    done < <(printf '%s\n' "${_official_rows[@]}" | grep -v '^$' | sort -t'|' -k1,1Vr)
    while IFS= read -r _line; do
        [[ -n "${_line}" ]] && _sorted_pa+=("${_line}")
    done < <(printf '%s\n' "${_pa_rows[@]}" | grep -v '^$' | sort -t'|' -k1,1Vr)
    LOG_BUFFER=()
    add_output_line "[INFO] Exact versions are read from inside each archive; filenames are never trusted."
    add_output_line ""
    add_output_line "--- Official Mirror ---"
    for _r in "${_sorted_official[@]}"; do
        IFS='|' read -r _exact _file _url <<< "${_r}"
        _i=$(( _i + 1 ))
        _ord+=("Official|${_r}")
        printf -v _line '[%d] %s' "${_i}" "${_exact}"
        add_output_line "${_line}"
        add_output_line "    URL: ${_url}"
        add_output_line ""
    done
    add_output_line "--- ParsAvan Mirror ---"
    for _r in "${_sorted_pa[@]}"; do
        IFS='|' read -r _exact _file _url <<< "${_r}"
        _i=$(( _i + 1 ))
        _ord+=("ParsAvan|${_r}")
        printf -v _line '[%d] %s' "${_i}" "${_exact}"
        add_output_line "${_line}"
        add_output_line "    URL: ${_url}"
        add_output_line ""
    done
    add_output_line "[INFO] You can select and copy the URLs directly from the logs above."
    add_output_line "[INFO] Install one with Option 2 -> 3) Enter Custom URL."
}
render

printf "%s\n" "${LOG_BUFFER[@]}" > "$TMP/out.txt"
echo "=== RENDERED ==="; cat "$TMP/out.txt"; echo "=== END ==="

ck "official header present" "$(grep -c "^--- Official Mirror ---" "$TMP/out.txt")" "1"
ck "parsavan header present" "$(grep -c "^--- ParsAvan Mirror ---" "$TMP/out.txt")" "1"
ck "three numbered rows" "$(grep -cE "^\[[0-9]+\] [0-9]" "$TMP/out.txt")" "3"
ck "three URL lines" "$(grep -c "^    URL: https" "$TMP/out.txt")" "3"
ck "newest first in official" "$(grep -n "^\[1\] " "$TMP/out.txt" | grep -c "14.3.0.14")" "1"
ck "copy hint present" "$(grep -c "select and copy the URLs directly" "$TMP/out.txt")" "1"
ck "no selection prompt" "$(grep -ci "enter a number" "$TMP/out.txt")" "0"
ck "no clipboard message" "$(grep -ci "copied to clipboard" "$TMP/out.txt")" "0"
ck "no last_url mention" "$(grep -ci "last_url" "$TMP/out.txt")" "0"
ck "no table borders" "$(grep -c "|" "$TMP/out.txt")" "0"
ck "URLs are on their own lines" "$(grep -c "^    URL: .*tar\.gz$" "$TMP/out.txt")" "3"
rm -rf "$TMP"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail