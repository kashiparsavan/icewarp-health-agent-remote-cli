#!/bin/bash
# Earlier CSF safety assertions.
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

echo "=== 1. SSH port detection ==="
# Non-standard port: ss output names sshd, so the port is discovered, not assumed.
out="LISTEN 0 128 0.0.0.0:2222 0.0.0.0:* users:((\"sshd\",pid=900,fd=3))"
got="$(printf "%s\n" "$out" | _ssh_ports_from_ss)"
ck "non-standard port 2222 detected" "$got" "2222"

out6="LISTEN 0 128 [::]:2222 [::]:* users:((\"sshd\",pid=900,fd=4))"
ck "IPv6 listener detected" "$(printf "%s\n" "$out6" | _ssh_ports_from_ss)" "2222"

# netstat layout
netsel="tcp 0 0 0.0.0.0:2022 0.0.0.0:* LISTEN 1234/sshd"
ck "netstat layout works" "$(printf "%s\n" "$netsel" | _ssh_ports_from_ss)" "2022"

# sshd must not be confused with other daemons
mixed="LISTEN 0 128 0.0.0.0:80 0.0.0.0:* users:((\"nginx\",pid=1,fd=1))"
ck "ignores non-sshd listeners" "$(printf "%s\n" "$mixed" | _ssh_ports_from_ss)" ""

echo "=== 2. SSH peer detection ==="
ck "SSH_CONNECTION wins" "$(SSH_CONNECTION="203.0.113.9 10.0.0.5 51000 22" _ssh_peer_ip)" "203.0.113.9"

# Empty metadata must NOT become an error or a fake value.
SSH_CONNECTION=""
ck "empty metadata yields empty, not a crash" "$(SSH_CONNECTION="" _ssh_peer_ip 2>/dev/null; echo rc=$?)" "rc=0"

# ss fallback: peer of an established session on the SSH port
est="ESTAB 0 0 10.0.0.5:22 198.51.100.7:51234"
ck "established peer parsed" "$(printf "%s\n" "$est" | _ssh_peer_candidates "22")" "198.51.100.7"
est2="ESTAB 0 0 10.0.0.5:2222 198.51.100.8:40000"
ck "non-standard port peer parsed" "$(printf "%s\n" "$est2" | _ssh_peer_candidates "2222")" "198.51.100.8"
ck "wrong port yields nothing" "$(printf "%s\n" "$est2" | _ssh_peer_candidates "22")" ""

echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail
