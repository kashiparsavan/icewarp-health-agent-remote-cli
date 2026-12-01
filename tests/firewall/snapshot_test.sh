#!/bin/bash
# ============================================================
# SNAPSHOT + RESTORE CONTRACT.
#
# Both restore paths - the watchdog's restore_rules() and the interactive
# _fw_restore() - answer to the same contract. These cases test the
# interactive one directly and the watchdog one through a real execution.
# ============================================================
set -u
. "$(dirname "${BASH_SOURCE[0]}")/../lib/harness.sh"
. "$TESTS_DIR/lib/sandbox.sh"

sandbox_init || { echo "sandbox_init failed" >&2; exit 1; }
load_bootstrap

suite_begin "firewall/snapshot"

# mk <name> <file>... - a snapshot with a MANIFEST built from those files.
mk() {
    local d="$SANDBOX/snap/$1"; shift
    rm -rf "$d"; mkdir -p "$d"
    : > "$d/MANIFEST"
    local f=""
    for f in "$@"; do
        printf '%s\n' "$f" >> "$d/MANIFEST"
        cp "$SANDBOX/a.rules" "$d/$f"
    done
    printf '%s' "$d"
}

# ---- the MANIFEST is the contract --------------------------------------
S="$(mk valid csf.conf rules.v4)"
_fw_manifest_read "$S" >/dev/null 2>&1
assert_ok "a valid manifest is accepted" "$?"

S="$(mk nomf rules.v4)"; rm -f "$S/MANIFEST"
_fw_manifest_read "$S" >/dev/null 2>&1
assert_fail "a missing manifest is refused" "$?"

S="$(mk empty csf.conf)"; : > "$S/MANIFEST"
_fw_manifest_read "$S" >/dev/null 2>&1
assert_fail "an empty manifest is refused" "$?"

S="$(mk bogus csf.conf csf.conf)"; printf 'csf.conf\nevil.file\n' > "$S/MANIFEST"
_fw_manifest_read "$S" >/dev/null 2>&1
assert_fail "an unknown manifest entry is refused" "$?"
assert_eq "the refusal names the entry" "$FW_MANIFEST_WHY" \
    "unrecognised MANIFEST entry [evil.file]"

S="$(mk nocsf rules.v4)"
_fw_manifest_read "$S" >/dev/null 2>&1
assert_fail "a manifest without csf.conf is refused" "$?"

S="$(mk all5 csf.conf rules.v4 rules.v6 rules.legacy.v4 rules.legacy.v6)"
_fw_manifest_read "$S" >/dev/null 2>&1
assert_ok "all five contract entries are accepted" "$?"

# ---- every backend goes through its OWN restore binary -----------------
: > "$SANDBOX/calls"
S="$(mk full csf.conf rules.v4 rules.v6 rules.legacy.v4 rules.legacy.v6)"
_fw_restore "$S" >/dev/null 2>&1
assert_ok "a mixed snapshot restores" "$?"
assert_eq "the report says 5 of 5" "$FW_RESTORE_DONE/$FW_RESTORE_EXPECT" "5/5"
assert_eq "each backend used its own binary" \
    "$(sort "$SANDBOX/calls" | uniq | tr '\n' ' ')" \
    "ip6tables-legacy-restore ip6tables-restore iptables-legacy-restore iptables-restore "

# ---- pre-flight: nothing is applied from an incomplete snapshot --------
: > "$SANDBOX/calls"
S="$(mk missing csf.conf rules.v4 rules.v6)"; rm -f "$S/rules.v6"
_fw_restore "$S" >/dev/null 2>&1
assert_fail "a snapshot missing a listed file is refused" "$?"
assert_eq "nothing was applied" "$(count_lines "$SANDBOX/calls")" "0"
assert_true "the refusal names the missing file" "$(printf '%s' "$FW_RESTORE_FAILED" | grep -c 'rules.v6')"

: > "$SANDBOX/calls"
S="$(mk emptyfile csf.conf rules.v4)"; : > "$S/rules.v4"
_fw_restore "$S" >/dev/null 2>&1
assert_fail "an empty snapshot file is refused" "$?"
assert_eq "nothing applied from an empty file" "$(count_lines "$SANDBOX/calls")" "0"

: > "$SANDBOX/calls"
mv "$SANDBOX/bin/ip6tables-legacy-restore" "$SANDBOX/bin/ip6tables-legacy-restore.off"
S="$(mk notool csf.conf rules.v4 rules.legacy.v6)"
_fw_restore "$S" >/dev/null 2>&1
assert_fail "a backend with no restore binary is refused" "$?"
assert_eq "nothing applied without the tool" "$(count_lines "$SANDBOX/calls")" "0"
mv "$SANDBOX/bin/ip6tables-legacy-restore.off" "$SANDBOX/bin/ip6tables-legacy-restore"

# ---- a partial restore is NEVER reported as success --------------------
S="$(mk partial csf.conf rules.v4 rules.v6)"
printf '#!/bin/sh\nexit 1\n' > "$SANDBOX/bin/ip6tables-restore"
chmod +x "$SANDBOX/bin/ip6tables-restore"
_fw_restore "$S" >/dev/null 2>&1
assert_fail "a partial restore returns non-zero" "$?"
assert_true "it names the file that failed" "$(printf '%s' "$FW_RESTORE_FAILED" | grep -c 'rules.v6')"
assert_eq "it counts only what really worked" "$FW_RESTORE_DONE/$FW_RESTORE_EXPECT" "2/3"

printf '#!/bin/sh\nprintf "%%s\\\\n" "ip6tables-restore" >> "%s/calls"\ncat >/dev/null\nexit 0\n' \
    "$SANDBOX" > "$SANDBOX/bin/ip6tables-restore"
chmod +x "$SANDBOX/bin/ip6tables-restore"

# ---- csf.conf is byte-verified and keeps its mode ----------------------
S="$(mk conf csf.conf)"
printf 'ORIGINAL = "1"\n' > "$S/csf.conf"
printf 'CHANGED = "9"\n' > "$CSF_CONF"
MODE_BEFORE="$(stat -c %a "$CSF_CONF" 2>/dev/null)"
_fw_restore "$S" >/dev/null 2>&1
assert_ok "the csf.conf restore succeeds" "$?"
assert_true "csf.conf is byte-identical to the snapshot" \
    "$(cmp -s "$S/csf.conf" "$CSF_CONF" && echo y)"
assert_eq "its permissions are unchanged" "$(stat -c %a "$CSF_CONF" 2>/dev/null)" "$MODE_BEFORE"

# ---- the snapshot contract: csf.conf is REQUIRED -----------------------
rm -rf "$SANDBOX/agent/fw"
printf 'TESTING = "1"\n' > "$CSF_CONF"
_fw_snapshot "unit" >/dev/null 2>&1
assert_ok "a snapshot with csf.conf succeeds" "$?"
assert_true "csf.conf was captured" "$([ -s "$SANDBOX/agent/fw/unit/csf.conf" ] && echo y)"
assert_eq "the manifest lists csf.conf" \
    "$(grep -cx csf.conf "$SANDBOX/agent/fw/unit/MANIFEST")" "1"

rm -rf "$SANDBOX/agent/fw/unit"; rm -f "$CSF_CONF"
_fw_snapshot "unit" >/dev/null 2>&1
assert_fail "a MISSING csf.conf fails the snapshot" "$?"
assert_true "no partial snapshot is left behind" \
    "$([ ! -d "$SANDBOX/agent/fw/unit" ] && echo y)"

: > "$CSF_CONF"
_fw_snapshot "unit" >/dev/null 2>&1
assert_fail "an EMPTY csf.conf fails the snapshot" "$?"
assert_true "no snapshot directory for an empty conf" \
    "$([ ! -d "$SANDBOX/agent/fw/unit" ] && echo y)"

printf 'this is not a csf config at all\n' > "$CSF_CONF"
_fw_snapshot "unit" >/dev/null 2>&1
assert_fail "content that is not a CSF config fails the snapshot" "$?"

# ---- a backend that EXISTS but cannot be saved is fatal ----------------
printf 'TESTING = "1"\n' > "$CSF_CONF"
printf '#!/bin/sh\nexit 3\n' > "$SANDBOX/bin/iptables-save"
chmod +x "$SANDBOX/bin/iptables-save"
_fw_snapshot "unit" >/dev/null 2>&1
assert_fail "a failing backend save fails the snapshot" "$?"
assert_true "the failed dump leaves no snapshot" \
    "$([ ! -d "$SANDBOX/agent/fw/unit" ] && echo y)"

# ---- an EMPTY dump is skipped, not fatal -------------------------------
printf '#!/bin/sh\ncat "%s/a.rules"\n' "$SANDBOX" > "$SANDBOX/bin/iptables-save"
chmod +x "$SANDBOX/bin/iptables-save"
printf '#!/bin/sh\n:\n' > "$SANDBOX/bin/ip6tables-save"
chmod +x "$SANDBOX/bin/ip6tables-save"
printf 'TESTING = "1"\n' > "$CSF_CONF"
_fw_snapshot "unit" >/dev/null 2>&1
assert_ok "an empty backend dump is skipped, not fatal" "$?"
assert_eq "the empty backend is not in the manifest" \
    "$(grep -cx rules.v6 "$SANDBOX/agent/fw/unit/MANIFEST")" "0"

# ---- no fallback list when the manifest is unusable --------------------
: > "$SANDBOX/calls"
S="$(mk unusable csf.conf rules.v4)"; printf 'rules.v4\nevil\n' > "$S/MANIFEST"
_fw_restore "$S" >/dev/null 2>&1
assert_fail "an invalid manifest refuses rather than falling back" "$?"
assert_eq "the fallback list is never used" "$(count_lines "$SANDBOX/calls")" "0"

sandbox_destroy
suite_end
exit $?
