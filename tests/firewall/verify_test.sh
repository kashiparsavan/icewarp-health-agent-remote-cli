#!/bin/bash
# ============================================================
# Verification semantics: what _fw_input_verdict can and cannot decide.
#
# A rule LIST is not a VERDICT. Every case below is a claim that a substring
# test got wrong: the port number appears, so the old check passed.
# ============================================================
set -u
. "$(dirname "${BASH_SOURCE[0]}")/../lib/harness.sh"
. "$TESTS_DIR/lib/sandbox.sh"

sandbox_init || { echo "sandbox_init failed" >&2; exit 1; }
load_bootstrap

# rules <line>... - a filter dump with these INPUT rules and a DROP policy.
rules() {
    local l=""
    printf "%s\n" "*filter" ":INPUT DROP [0:0]"
    for l in "$@"; do printf "%s\n" "$l"; done
    printf "COMMIT\n"
}

# dump <line>... - a full save-format dump, so both formats are exercised.
dump() {
    local l=""
    printf "%s\n" "*filter" ":INPUT DROP [0:0]"
    for l in "$@"; do printf "%s\n" "$l"; done
    printf "COMMIT\n"
}

# verdict <port> [peer] <<rules - print the decision as a return code.
verdict() {
    local port="$1" peer="${2:-}" dump=""
    dump="$(cat)"
    _fw_input_verdict "$dump" "$port" "$peer" >/dev/null 2>&1
    echo "$?"
}

suite_begin "firewall/verify"

assert_eq "a TCP ACCEPT reaches the port" \
    "$(rules "-A INPUT -p tcp -m tcp --dport 22 -j ACCEPT" | verdict 22)" "0"

assert_eq "a UDP ACCEPT on the same port is not TCP access" \
    "$(rules "-A INPUT -p udp -m udp --dport 22 -j ACCEPT" | verdict 22)" "1"

assert_eq "a rule with NO protocol cannot prove TCP access" \
    "$(rules "-A INPUT -m tcp --dport 22 -j ACCEPT" | verdict 22)" "2"

assert_eq "an OUTPUT ACCEPT proves nothing about inbound" \
    "$(rules "-A OUTPUT -p tcp -m tcp --dport 22 -j ACCEPT" | verdict 22)" "1"

assert_eq "a FORWARD ACCEPT proves nothing about inbound" \
    "$(rules "-A FORWARD -p tcp -m tcp --dport 22 -j ACCEPT" | verdict 22)" "1"

assert_eq "a different port does not satisfy the check" \
    "$(rules "-A INPUT -p tcp -m tcp --dport 2222 -j ACCEPT" | verdict 22)" "1"

assert_eq "an earlier DROP makes a later ACCEPT unreachable" \
    "$(rules "-A INPUT -p tcp -m tcp --dport 22 -j DROP" \
            "-A INPUT -p tcp -m tcp --dport 22 -j ACCEPT" | verdict 22)" "1"

assert_eq "an earlier ACCEPT wins over a later DROP" \
    "$(rules "-A INPUT -p tcp -m tcp --dport 22 -j ACCEPT" \
            "-A INPUT -p tcp -m tcp --dport 22 -j DROP" | verdict 22)" "0"

assert_eq "an earlier REJECT blocks the port" \
    "$(rules "-A INPUT -p tcp -m tcp --dport 22 -j REJECT" \
            "-A INPUT -p tcp -m tcp --dport 22 -j ACCEPT" | verdict 22)" "1"

assert_eq "the chain policy decides when nothing matches" \
    "$(rules "-A INPUT -p tcp -m tcp --dport 80 -j ACCEPT" | verdict 22)" "1"

assert_eq "a jump into an ACCEPT chain admits" \
    "$(dump \
        "-A INPUT -j ALLOWIN" \
        "-N ALLOWIN" \
        "-A ALLOWIN -p tcp -m tcp --dport 22 -j ACCEPT" | verdict 22)" "0"

assert_eq "a jump into a DROP chain blocks despite a later ACCEPT" \
    "$(dump \
        "-A INPUT -j LOGDROPIN" \
        "-A INPUT -p tcp -m tcp --dport 22 -j ACCEPT" \
        "-N LOGDROPIN" \
        "-A LOGDROPIN -p tcp -m tcp --dport 22 -j DROP" | verdict 22)" "1"

assert_eq "a jump to a chain that is missing is UNVERIFIABLE" \
    "$(rules "-A INPUT -j GHOST" | verdict 22)" "2"

assert_eq "an established-only rule cannot admit a NEW connection" \
    "$(rules "-A INPUT -p tcp -m conntrack --ctstate ESTABLISHED,RELATED --dport 22 -j ACCEPT" \
            | verdict 22)" "1"

assert_eq "a SYN-only accept admits a new connection" \
    "$(rules "-A INPUT -p tcp -m tcp --tcp-flags FIN,SYN,RST,ACK SYN --dport 22 -j ACCEPT" \
            | verdict 22)" "0"

assert_eq "a lo-only rule does not admit a remote client" \
    "$(rules "-A INPUT -i lo -p tcp -m tcp --dport 22 -j ACCEPT" | verdict 22)" "1"

assert_eq "a comment containing a DROP verdict cannot forge one" \
    "$(rules "-A INPUT -p tcp -m tcp --dport 22 -m comment --comment 'x -j DROP' -j ACCEPT" \
            | verdict 22)" "0"

assert_eq "a multiport list admits a member" \
    "$(rules "-A INPUT -p tcp -m multiport --dports 22,80 -j ACCEPT" | verdict 22)" "0"

assert_eq "a port range admits a member" \
    "$(rules "-A INPUT -p tcp -m tcp --dport 20:30 -j ACCEPT" | verdict 22)" "0"

assert_eq "a port range excludes an outsider" \
    "$(rules "-A INPUT -p tcp -m tcp --dport 30:40 -j ACCEPT" | verdict 22)" "1"

assert_eq "an ipset match is UNVERIFIABLE, never a pass" \
    "$(rules "-A INPUT -m set --match-set csf src -j DROP" \
            "-A INPUT -p tcp -m tcp --dport 22 -j ACCEPT" | verdict 22)" "2"

assert_eq "an unknown ingress interface is UNVERIFIABLE" \
    "$(rules "-A INPUT -i eth0 -p tcp -m tcp --dport 22 -j ACCEPT" | verdict 22)" "2"

assert_eq "an empty dump is UNVERIFIABLE" \
    "$(printf '' | verdict 22)" "2"

# ---- the peer is verified WITH the port, never on its own ----

assert_eq "a source ACCEPT for another port is not SSH access" \
    "$(rules "-A INPUT -s 203.0.113.9 -p tcp -m tcp --dport 80 -j ACCEPT" \
            | verdict 22 203.0.113.9)" "1"

assert_eq "a source-specific DROP beats a general ACCEPT" \
    "$(rules "-A INPUT -s 203.0.113.9 -p tcp -m tcp --dport 22 -j DROP" \
            "-A INPUT -p tcp -m tcp --dport 22 -j ACCEPT" | verdict 22 203.0.113.9)" "1"

assert_eq "an exact source ACCEPT admits that source" \
    "$(rules "-A INPUT -s 203.0.113.9 -p tcp -m tcp --dport 22 -j ACCEPT" \
            | verdict 22 203.0.113.9)" "0"

assert_eq "the same rule does NOT admit a different source" \
    "$(rules "-A INPUT -s 203.0.113.9 -p tcp -m tcp --dport 22 -j ACCEPT" \
            | verdict 22 198.51.100.1)" "1"

assert_eq "a CIDR source admits a member" \
    "$(rules "-A INPUT -s 203.0.113.0/24 -p tcp -m tcp --dport 22 -j ACCEPT" \
            | verdict 22 203.0.113.9)" "0"

assert_eq "a CIDR source excludes a non-member" \
    "$(rules "-A INPUT -s 203.0.113.0/24 -p tcp -m tcp --dport 22 -j ACCEPT" \
            | verdict 22 203.0.114.9)" "1"

assert_eq "10.0.0.1 is not matched by a rule for 10.0.0.10" \
    "$(rules "-A INPUT -s 10.0.0.10 -p tcp -m tcp --dport 22 -j ACCEPT" \
            | verdict 22 10.0.0.1)" "1"

sandbox_destroy
suite_end
exit $?
