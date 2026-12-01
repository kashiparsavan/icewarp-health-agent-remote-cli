#!/bin/bash
# Firewall helper behaviour.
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

echo "=== 3. iptables backend detection ==="
mkdir -p "$TMP/bin"
printf '#!/bin/sh\necho "iptables v1.8.10 (nf_tables)"\n' > "$TMP/bin/xtables-nft-multi"; chmod +x "$TMP/bin/xtables-nft-multi"
ln -sf "$TMP/bin/xtables-nft-multi" "$TMP/bin/ipt-nft"
ck "nft backend from symlink target" "$(_fw_backend_of "$TMP/bin/ipt-nft")" "nft"
printf '#!/bin/sh\necho "iptables v1.8.10 (legacy)"\n' > "$TMP/bin/xtables-legacy-multi"; chmod +x "$TMP/bin/xtables-legacy-multi"
ln -sf "$TMP/bin/xtables-legacy-multi" "$TMP/bin/ipt-legacy"
ck "legacy backend from symlink target" "$(_fw_backend_of "$TMP/bin/ipt-legacy")" "legacy"
ck "empty binary path is unknown" "$(_fw_backend_of "")" "unknown"
printf "#!/bin/sh\necho \"iptables v1.8 (nf_tables)\"\n" > "$TMP/bin/ipt-plain"; chmod +x "$TMP/bin/ipt-plain"
ck "falls back to --version output" "$(_fw_backend_of "$TMP/bin/ipt-plain")" "nft"

echo "=== 4. port set: required IceWarp services + no 8080/8443 ==="
for want in 22 80 443 25 465 587 110 995 143 993 5060 5061 1080 32000 32001; do
    case ",${CSF_PORTS}," in
        *",${want},"*) echo "PASS: CSF_PORTS contains ${want}"; pass=$((pass+1)) ;;
        *) echo "FAIL: CSF_PORTS missing ${want}"; fail=$((fail+1)) ;;
    esac
done
for bad in 8080 8443; do
    case ",${CSF_PORTS}," in
        *",${bad},"*) echo "FAIL: CSF_PORTS EXPOSES ${bad}"; fail=$((fail+1)) ;;
        *) echo "PASS: CSF_PORTS does not expose ${bad}"; pass=$((pass+1)) ;;
    esac
done

echo "=== 5. SSH port merging ==="
_tcp_in="80,443"; _ssh_csv="2222"
for _p in ${_ssh_csv//,/ }; do
    case ",${_tcp_in}," in *",${_p},"*) : ;; *) _tcp_in="${_tcp_in},${_p}" ;; esac
done
ck "ssh port merged into TCP_IN" "$_tcp_in" "80,443,2222"
_tcp_in="22,80"; _ssh_csv="22"
for _p in ${_ssh_csv//,/ }; do
    case ",${_tcp_in}," in *",${_p},"*) : ;; *) _tcp_in="${_tcp_in},${_p}" ;; esac
done
ck "already-present port not duplicated" "$_tcp_in" "22,80"

echo "=== 6. UDP out (DNS/NTP needed for mail) ==="
for want in 53 123; do
    case ",${CSF_UDP_OUT}," in
        *",${want},"*) echo "PASS: UDP_OUT contains ${want}"; pass=$((pass+1)) ;;
        *) echo "FAIL: UDP_OUT missing ${want}"; fail=$((fail+1)) ;;
    esac
done

rm -rf "$TMP"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail
