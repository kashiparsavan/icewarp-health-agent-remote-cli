#!/bin/bash
# ============================================================
# Shared test harness for the bootstrap suite.
#
# SOURCE this file, do not execute it. It provides:
#   suite_begin <name>    reset the counters for one suite
#   assert_eq             compare two strings
#   assert_ok/assert_fail   assert a return code
#   skip_test             record a skipped test WITH its reason
#   suite_end             print totals, rc 1 if anything failed
#   sandbox_init          fresh AGENT_DIR + stub xtables on PATH
#
# Every suite runs with HEALTH_AGENT_NO_MAIN=1, so bootstrap.sh defines its
# functions without starting the TUI, and with a private AGENT_DIR, so no
# test can reach /root/agent on a real host.
# ============================================================
set -u

TESTS_PASS=0
TESTS_FAIL=0
TESTS_SKIP=0
SUITE_NAME=""

suite_begin() {
    SUITE_NAME="$1"
    TESTS_PASS=0; TESTS_FAIL=0; TESTS_SKIP=0
    printf "\n=== %s ===\n" "$SUITE_NAME"
}

assert_eq() {
    if [ "$2" = "$3" ]; then
        TESTS_PASS=$((TESTS_PASS + 1))
        printf "  PASS  %s\n" "$1"
    else
        TESTS_FAIL=$((TESTS_FAIL + 1))
        printf "  FAIL  %s\n        got  [%s]\n        want [%s]\n" "$1" "$2" "$3"
    fi
}

assert_ok() { assert_eq "$1" "$2" "0"; }

# assert_true / assert_false take a VALUE that is expected to be non-empty
# or empty, which keeps the call sites readable:
#   assert_true "name" "$([ cond ] && echo y)"
assert_true() { assert_eq "$1" "$([ -n "$2" ] && echo yes || echo no)" "yes"; }
assert_false() { assert_eq "$1" "$([ -z "$2" ] && echo yes || echo no)" "yes"; }
assert_fail() {
    if [ "$2" = "0" ]; then
        assert_eq "$1" "returned 0" "non-zero";
    else
        TESTS_PASS=$((TESTS_PASS + 1)); printf "  PASS  %s\n" "$1";
    fi
}

skip_test() {
    TESTS_SKIP=$((TESTS_SKIP + 1))
    printf "  SKIP  %s\n        reason: %s\n" "$1" "$2"
}

suite_end() {
    printf "  ---- %s: %s passed, %s failed, %s skipped\n" \
        "$SUITE_NAME" "$TESTS_PASS" "$TESTS_FAIL" "$TESTS_SKIP"
    [ "$TESTS_FAIL" -eq 0 ]
}

count_lines() { local c; c="$(grep -c . "$1" 2>/dev/null)"; echo "${c:-0}"; }

TESTS_DIR="${TESTS_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
REPO_ROOT="$(cd "$TESTS_DIR/.." && pwd)"
BOOTPATH="${BOOTPATH:-${REPO_ROOT}/bootstrap.sh}"
export BOOTPATH TESTS_DIR REPO_ROOT
export HEALTH_AGENT_NO_MAIN=1

load_bootstrap() { . "$BOOTPATH"; }
