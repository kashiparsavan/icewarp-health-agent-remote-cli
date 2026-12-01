#!/bin/bash
# ============================================================
# Watchdog LIFECYCLE: one state directory per execution.
#
# The defects these cases exist to prevent:
#   * a "restored" left by run N made run N+1 exit without restoring
#   * a "confirmed" from a previous run could cancel a new one
#   * a new run overwrote the token of a watching unit nobody could stop
#   * watch.active described an earlier execution
# ============================================================
set -u
. "$(dirname "${BASH_SOURCE[0]}")/../lib/harness.sh"
. "$TESTS_DIR/lib/sandbox.sh"

sandbox_init || { echo "sandbox_init failed" >&2; exit 1; }
load_bootstrap

suite_begin "firewall/watch_lifecycle"

# --- a stale state directory must not disable this execution --------------
STALE="$SANDBOX/agent/fw/watch/111-222-333"
mkdir -p "$STALE"
printf 'old-token\n' > "$STALE/watch.token"
printf 'old-token\n' > "$STALE/confirmed"
: > "$STALE/restored"
: > "$STALE/watch.active"

_fw_watch_arm "$SANDBOX/snap" 2 >/dev/null 2>&1
assert_ok "arm succeeds despite a crashed execution's state" "$?"
D1="$(_fw_watch_dir)"
assert_true "the execution directory is its own" "$([ -n "$D1" ] && [ "$D1" != "$STALE" ] && echo y)"
assert_true "no stale confirmation is visible" "$([ ! -f "$D1/confirmed" ] && echo y)"
assert_true "no stale restored marker is visible" "$([ ! -f "$D1/restored" ] && echo y)"
assert_true "the token is its own" "$([ "$(cat "$D1/watch.token")" != "old-token" ] && echo y)"
assert_true "the crashed execution's state is preserved" "$([ -f "$STALE/restored" ] && echo y)"

# --- first successful confirmation ---------------------------------------
_fw_watch_confirm >/dev/null 2>&1
assert_ok "confirmation of THIS execution succeeds" "$?"
assert_true "the confirmation landed in its own directory" "$([ -s "$D1/confirmed" ] && echo y)"
assert_true "the active flag is cleared" "$([ ! -f "$D1/watch.active" ] && echo y)"
_fw_watch_disarm >/dev/null 2>&1

# --- a second execution after a successful one ----------------------------
_fw_watch_arm "$SANDBOX/snap" 2 >/dev/null 2>&1
assert_ok "a second execution arms normally" "$?"
D2="$(_fw_watch_dir)"
assert_true "it uses a different directory" "$([ "$D2" != "$D1" ] && echo y)"
assert_true "run 1's confirmation is not visible to run 2" "$([ ! -f "$D2/confirmed" ] && echo y)"
assert_true "run 2 has its own token" "$([ "$(cat "$D2/watch.token")" != "$(cat "$D1/watch.token")" ] && echo y)"

# --- an OLD confirmation presented to a NEW watchdog ----------------------
printf '%s\n' "$(cat "$D1/watch.token")" > "$D2/confirmed"
: > "$SANDBOX/calls"
CSF_CONF_DST="$CSF_CONF" bash "$D2/restore-watchdog.sh" \
    "$SANDBOX/snap" "$D2" "$(cat "$D2/watch.token")" 1 >/dev/null 2>&1
assert_eq "an OLD confirmation cannot cancel a new watchdog" \
    "$(count_lines "$SANDBOX/calls")" "1"
_fw_watch_disarm >/dev/null 2>&1

# --- an execution after _fw_watch_disarm ---------------------------------
_fw_watch_arm "$SANDBOX/snap" 2 >/dev/null 2>&1
assert_ok "an execution after disarm arms" "$?"
D3="$(_fw_watch_dir)"
assert_true "disarm left no marker that disables it" "$([ ! -f "$D3/restored" ] && echo y)"
assert_true "it is a fresh directory" "$([ "$D3" != "$D2" ] && echo y)"
_fw_watch_disarm >/dev/null 2>&1

# --- the generated script is valid bash ----------------------------------
assert_ok "the generated watchdog is syntactically valid" \
    "$(bash -n "$D3/restore-watchdog.sh" 2>/dev/null; echo $?)"
assert_true "the generated watchdog is executable" "$([ -x "$D3/restore-watchdog.sh" ] && echo y)"

# --- an old restored marker presented to a new watchdog ------------------
_fw_watch_arm "$SANDBOX/snap" 2 >/dev/null 2>&1
D4="$(_fw_watch_dir)"
: > "$D4/restored"
: > "$SANDBOX/calls"
CSF_CONF_DST="$CSF_CONF" bash "$D4/restore-watchdog.sh" \
    "$SANDBOX/snap" "$D4" "$(cat "$D4/watch.token")" 1 >/dev/null 2>&1
assert_eq "a restored marker silences only its OWN execution" \
    "$(count_lines "$SANDBOX/calls")" "0"
_fw_watch_disarm >/dev/null 2>&1

sandbox_destroy
suite_end
exit $?
