#!/bin/bash
# Consolidated CSF assertions.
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
#!/bin/bash
# Consolidated CSF safety-layer tests. Self-contained, one sandbox.
set -u
BOOT="${BOOTPATH}"
export HEALTH_AGENT_NO_MAIN=1
PASS=0; FAIL=0
ck() { if [ "$2" = "$3" ]; then PASS=$((PASS+1)); printf 'PASS %s\n' "$1"; else FAIL=$((FAIL+1)); printf 'FAIL %s (got [%s] want [%s])\n' "$1" "$2" "$3"; fi }

# ONE sandbox for the whole run: mk() is called exactly once, before any
# stub is written. Re-creating it later would orphan every stub.
T="$(mktemp -d)"; export T
export HEALTH_AGENT_DIR="$T/agent"
mkdir -p "$T/agent" "$T/bin"
source "$BOOT"
AGENT_DIR="$T/agent"
PATH="$T/bin:$PATH"
# This suite builds its OWN xtables stubs. The shared sandbox also has
# some, so drop its directory from PATH: otherwise a "missing restore
# tool" case silently finds the sandbox copy and never tests anything.
PATH="$(printf '%s' "$PATH" | tr ':' '\n' | grep -v '/fwsuite\.' | paste -sd: -)"

# Restore stubs: record the file they consumed and their own name.
for tool in iptables-restore ip6tables-restore iptables-legacy-restore ip6tables-legacy-restore; do
    printf '#!/bin/sh\ncat >> "%s/restored.log"\necho "%s" >> "%s/order.log"\n' "$T" "$tool" "$T" > "$T/bin/$tool"
    chmod +x "$T/bin/$tool"
done

gen_snap() {
    local name="$1"; shift
    S="$T/snap/$name"; rm -rf "$S"; mkdir -p "$S"
    : > "$S/MANIFEST"
    for f in "$@"; do printf '%s\n' "$f" >> "$S/MANIFEST"; printf "*filter\n-A INPUT -j ACCEPT\nCOMMIT\n" > "$S/$f"; done
    echo "$S"
}

# Build the watchdog script once via arm, then drive it directly.
S0="$(gen_snap arm rules.v4)"
_fw_watch_arm "$S0" 1 >/dev/null 2>&1; _armrc=$?
# The state directory is PER EXECUTION now, so the script is wherever that
# execution put it - never a shared path.
WD="$(_fw_watch_dir)"
[ -n "$WD" ] || WD="$T/agent/fw/watch/none"
SCRIPT="$WD/restore-watchdog.sh"
# The armed watcher is live; stand it down but KEEP restore-watchdog.sh.
_fw_watch_disarm >/dev/null 2>&1
pkill -f restore-watchdog.sh >/dev/null 2>&1 || true
sleep 0.5 2>/dev/null || true

# Every invocation gets its OWN execution directory, exactly as a real run
# does. Reusing one directory would carry a "restored" marker into the next
# case and make it a silent no-op - which is the bug this design removes.
RUN_N=0
run_wd() {
    local tok="" st=""
    RUN_N=$((RUN_N + 1))
    st="$T/state/$RUN_N"
    rm -rf "$st"; mkdir -p "$st"
    if [ ! -f "$SCRIPT" ]; then
        echo "  [diag] SCRIPT MISSING at $SCRIPT"
        return 99
    fi
    if [ ! -d "$1" ]; then
        echo "  [diag] SNAPDIR MISSING at $1"
        return 99
    fi
    cp "$SCRIPT" "$st/restore-watchdog.sh"
    LAST_ST="$st"   # the assertions below read THIS run's markers
    tok="tok$RUN_N$RANDOM"
    printf '%s\n' "$tok" > "$st/watch.token"
    : > "$T/restored.log"; : > "$T/order.log"
    CSF_CONF_DST="$T/csf.conf" bash "$st/restore-watchdog.sh" "$1" "$st" "$tok" "${2:-1}" >/dev/null 2>&1
    return $?
}

echo "=== 1. TCP protocol enforcement ==="
M() { _fw_rule_matches "$1" "$2" && echo pass || echo fail; }
ck "tcp input accept"        "$(M "-A INPUT -p tcp -m tcp --dport 22 -j ACCEPT" 22)" "pass"
ck "udp input accept FAILS"  "$(M "-A INPUT -p udp -m udp --dport 22 -j ACCEPT" 22)" "fail"
ck "tcp output accept FAILS" "$(M "-A OUTPUT -p tcp -m tcp --dport 22 -j ACCEPT" 22)" "fail"
ck "tcp forward FAILS"       "$(M "-A FORWARD -p tcp -m tcp --dport 22 -j ACCEPT" 22)" "fail"
ck "tcp input drop FAILS"    "$(M "-A INPUT -p tcp -m tcp --dport 22 -j DROP" 22)" "fail"
ck "tcp input reject FAILS"  "$(M "-A INPUT -p tcp -m tcp --dport 22 -j REJECT" 22)" "fail"
ck "wrong port FAILS"        "$(M "-A INPUT -p tcp -m tcp --dport 2222 -j ACCEPT" 22)" "fail"
ck "2222 matches 2222"       "$(M "-A INPUT -p tcp -m tcp --dport 2222 -j ACCEPT" 2222)" "pass"

echo "=== 2. peer verification ==="
S1="-A INPUT -s 198.51.100.7 -j ACCEPT"
# The source-only helper is GONE on purpose: a source ACCEPT that does not
# name the SSH port is not proof of access, so the peer is now evaluated
# together with the port. These cases carry the same intent, restated.
ck "v4 source+port matches" "$(printf '*filter\n-P INPUT DROP\n-A INPUT -s 198.51.100.7 -p tcp --dport 22 -j ACCEPT\nCOMMIT\n' | _fw_peer_reaches_port "$(cat)" 22 198.51.100.7 && echo pass || echo fail)" "pass"
ck "prefix not fooled"     "$(printf '*filter\n-P INPUT DROP\n-A INPUT -s 10.0.0.10 -p tcp --dport 22 -j ACCEPT\nCOMMIT\n' | _fw_peer_reaches_port "$(cat)" 22 10.0.0.1 && echo pass || echo fail)" "fail"
ck "source-only is not proof" "$(printf '*filter\n-P INPUT DROP\n-A INPUT -s 198.51.100.7 -j ACCEPT\nCOMMIT\n' | _fw_peer_reaches_port "$(cat)" 22 198.51.100.7 && echo pass || echo fail)" "fail"
ck "output source FAILS"   "$(printf '*filter\n-P INPUT DROP\n-A OUTPUT -s 198.51.100.7 -p tcp --dport 22 -j ACCEPT\nCOMMIT\n' | _fw_peer_reaches_port "$(cat)" 22 198.51.100.7 && echo pass || echo fail)" "fail"
ck "drop source FAILS"     "$(printf '*filter\n-P INPUT DROP\n-A INPUT -s 198.51.100.7 -p tcp --dport 22 -j DROP\nCOMMIT\n' | _fw_peer_reaches_port "$(cat)" 22 198.51.100.7 && echo pass || echo fail)" "fail"

echo "=== 3. single-backend manifests ==="
for case in "rules.v4:iptables-restore" "rules.v6:ip6tables-restore" "rules.legacy.v4:iptables-legacy-restore" "rules.legacy.v6:ip6tables-legacy-restore"; do
    f="${case%%:*}"; tool="${case##*:}"
    S="$(gen_snap "one_$f" "$f")"
    run_wd "$S" 1
    ck "restore $f via $tool" "$(grep -cx "$tool" "$T/order.log" 2>/dev/null)" "1"
done

echo "=== 4. mixed nft + legacy ==="
S="$(gen_snap mixed rules.v4 rules.v6 rules.legacy.v4 rules.legacy.v6)"
run_wd "$S" 1; rc=$?
ck "mixed restore rc 0" "$rc" "0"
ck "mixed restored 4 files" "$(grep -cx iptables-restore "$T/order.log")" "1"
ck "legacy v6 own tool" "$(grep -cx ip6tables-legacy-restore "$T/order.log")" "1"
ck "legacy v4 own tool" "$(grep -cx iptables-legacy-restore "$T/order.log")" "1"

echo "=== 5. malformed / incomplete ==="
S="$T/snap/bad1"; rm -rf "$S"; mkdir -p "$S"; printf 'rules.v4\nbogus.file\n' > "$S/MANIFEST"; printf 'x\n' > "$S/rules.v4"
run_wd "$S" 1; rc=$?
ck "unknown entry -> fail" "$([ "$rc" -ne 0 ] && echo yes)" "yes"
ck "no restored marker" "$([ -f "${LAST_ST:-/nonexistent}/restored" ] && echo bad || echo ok)" "ok"
S="$T/snap/bad2"; rm -rf "$S"; mkdir -p "$S"; printf 'rules.v4\nrules.v6\n' > "$S/MANIFEST"; printf 'x\n' > "$S/rules.v4"
run_wd "$S" 1; rc=$?
ck "missing listed file -> fail" "$([ "$rc" -ne 0 ] && echo yes)" "yes"
S="$T/snap/bad3"; rm -rf "$S"; mkdir -p "$S"; : > "$S/MANIFEST"
run_wd "$S" 1; rc=$?
ck "empty manifest -> fail" "$([ "$rc" -ne 0 ] && echo yes)" "yes"
S="$T/snap/bad4"; rm -rf "$S"; mkdir -p "$S"; printf 'rules.v4\n' > "$S/MANIFEST"; : > "$S/rules.v4"
run_wd "$S" 1; rc=$?
ck "empty snapshot file -> fail" "$([ "$rc" -ne 0 ] && echo yes)" "yes"

echo "=== 6. missing restore binary ==="
S="$(gen_snap nobin rules.v4)"
mv "$T/bin/iptables-restore" "$T/bin/iptables-restore.off"
run_wd "$S" 1; rc=$?
ck "missing tool -> fail" "$([ "$rc" -ne 0 ] && echo yes)" "yes"
ck "missing tool -> no marker" "$([ -f "${LAST_ST:-/nonexistent}/restored" ] && echo bad || echo ok)" "ok"
mv "$T/bin/iptables-restore.off" "$T/bin/iptables-restore"

echo "=== 7. restore command failure ==="
S="$(gen_snap failrun rules.v4)"
printf '#!/bin/sh\nexit 1\n' > "$T/bin/iptables-restore"; chmod +x "$T/bin/iptables-restore"
run_wd "$S" 1; rc=$?
ck "failing restore -> fail" "$([ "$rc" -ne 0 ] && echo yes)" "yes"
ck "failing restore -> no marker" "$([ -f "${LAST_ST:-/nonexistent}/restored" ] && echo bad || echo ok)" "ok"
printf '#!/bin/sh\ncat >> "%s/restored.log"\necho "iptables-restore" >> "%s/order.log"\n' "$T" "$T" > "$T/bin/iptables-restore"; chmod +x "$T/bin/iptables-restore"

echo "=== 8. confirmation prevents restore ==="
S="$(gen_snap conf rules.v4)"
tok="c$RANDOM$RANDOM"; printf '%s\n' "$tok" > "$WD/watch.token"
printf '%s\n' "$tok" > "$WD/confirmed"
rm -f "$WD/restoring" "${LAST_ST:-/nonexistent}/restored"; : > "$T/restored.log"
CSF_CONF_DST="$T/csf.conf" bash "$SCRIPT" "$S" "$WD" "$tok" 1 >/dev/null 2>&1
ck "confirmed -> nothing restored" "$([ -s "$T/restored.log" ] && echo bad || echo ok)" "ok"

echo "=== 9. csf.conf byte-exact restore ==="
export CSF_CONF="$T/csf.conf"
printf 'TESTING = "1"\nTCP_IN = "22"\n' > "$T/orig.conf"
printf 'TESTING = "0"\nTCP_IN = ""\n' > "$T/csf.conf"
LOG_BUFFER=()
_fw_conf_restore "$T/orig.conf" >/dev/null 2>&1; rc=$?
ck "restore rc 0" "$rc" "0"
ck "byte-identical" "$(cmp -s "$T/orig.conf" "$T/csf.conf" && echo yes)" "yes"
ck "two args rejected" "$(_fw_conf_restore "$T/orig.conf" "$T/orig.conf" >/dev/null 2>&1; echo $?)" "1"
ck "missing source rejected" "$(_fw_conf_restore "$T/nope" >/dev/null 2>&1; echo $?)" "1"

rm -rf "$T"
echo "---------------------------------------------------"
printf 'TOTAL   %s\n' "$((PASS+FAIL))"
printf 'PASSED  %s\n' "$PASS"
printf 'FAILED  %s\n' "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0