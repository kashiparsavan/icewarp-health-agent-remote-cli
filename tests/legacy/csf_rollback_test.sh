#!/bin/bash
# Interactive rollback path.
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
export AGENT_DIR="$TMP/agent"
source ./bootstrap.sh
TMP_DIR="$TMP"; LOG_FILE=""
mkdir -p "$TMP/agent"
pass=0; fail=0
ck() { if [ "$2" = "$3" ]; then echo "PASS: $1"; pass=$((pass+1)); else echo "FAIL: $1 (got '$2' want '$3')"; fail=$((fail+1)); fi }

echo "=== 7. snapshot ==="
# Fake the save tool so no real firewall is touched.
mkdir -p "$TMP/bin"
printf '#!/bin/sh\necho "-A INPUT -p tcp --dport 22 -j ACCEPT"\n' > "$TMP/bin/iptables-save"
chmod +x "$TMP/bin/iptables-save"
PATH="$TMP/bin:$PATH"

snap="$(_fw_snapshot "test" 2>/dev/null)"
ck "snapshot dir returned" "$([ -n "$snap" ] && echo yes)" "yes"
ck "snapshot dir exists" "$([ -d "$snap" ] && echo yes)" "yes"
ck "rules.v4 written" "$([ -f "$snap/rules.v4" ] && echo yes)" "yes"
ck "rules.v4 has the 22 rule" "$(grep -c "dport 22" "$snap/rules.v4")" "1"
ck "snapshot lives under AGENT_DIR/fw" "$(printf "%s" "$snap" | grep -c "/agent/fw/")" "1"

echo "=== 8. rollback restores the previous rules ==="
printf '#!/bin/sh\n# read stdin, record it\ncat > "$SINK"\n' > "$TMP/bin/iptables-restore"
chmod +x "$TMP/bin/iptables-restore"
SINK="$TMP/restored.v4"; export SINK
_fw_restore "$snap"; rc=$?
ck "restore returns 0" "$rc" "0"
ck "restore fed the saved rules back" "$(grep -c "dport 22" "$SINK" 2>/dev/null)" "1"

echo "=== 9. rollback FAILS loudly when restore is unavailable ==="
# Point PATH at a dir with no iptables-restore and make the old one unusable.
_fw_restore_no_restore() { PATH="$TMP/empty"; _fw_restore "$1"; }
mkdir -p "$TMP/empty"
PATH_SAVE="$PATH"
PATH="$TMP/empty"
/bin/sh -c "true" 2>/dev/null || true
_fw_restore "$snap" >/dev/null 2>&1; rc=$?
PATH="$PATH_SAVE"
ck "restore with no tool -> non-zero" "$([ "$rc" -ne 0 ] && echo yes)" "yes"

echo "=== 10. verification reads INPUT only ==="
mk() { # mk <port> - write iptables AND ip6tables mocks accepting <port>
    printf '#!/bin/sh\necho "-A INPUT -p tcp --dport %s -j ACCEPT"\n' "$1" > "$TMP/bin/iptables"
    cp -f "$TMP/bin/iptables" "$TMP/bin/ip6tables"
    chmod +x "$TMP/bin/iptables" "$TMP/bin/ip6tables"
}

mk 80
PATH="$TMP/bin:$PATH"
LOG_BUFFER=()
_fw_verify_access "22" "" >/dev/null 2>&1; rc=$?
ck "port 22 absent -> verification fails" "$([ "$rc" -ne 0 ] && echo yes)" "yes"

echo "=== 11. verification passes for an INPUT accept ==="
mk 22
LOG_BUFFER=()
_fw_verify_access "22" "" >/dev/null 2>&1; rc=$?
ck "port 22 present -> verification passes" "$rc" "0"
ck "reports the allow" "$(printf "%s\n" "${LOG_BUFFER[@]}" | grep -cE "IPv4 INPUT admits NEW TCP/22")" "1"

echo "=== 12. OUTPUT alone must NOT satisfy INPUT ==="
printf '#!/bin/sh\necho "-A OUTPUT -p tcp --dport 22 -j ACCEPT"\n' > "$TMP/bin/iptables"
cp -f "$TMP/bin/iptables" "$TMP/bin/ip6tables"
chmod +x "$TMP/bin/iptables" "$TMP/bin/ip6tables"
LOG_BUFFER=()
_fw_verify_access "22" "" >/dev/null 2>&1; rc=$?
ck "OUTPUT rule does not satisfy INPUT" "$([ "$rc" -ne 0 ] && echo yes)" "yes"

echo "=== 13. non-standard port verified ==="
mk 2222
LOG_BUFFER=()
_fw_verify_access "2222" "" >/dev/null 2>&1; rc=$?
ck "2222 verified" "$rc" "0"

rm -rf "$TMP"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail
