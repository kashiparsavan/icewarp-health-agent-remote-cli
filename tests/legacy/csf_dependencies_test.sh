#!/bin/bash
# CSF Perl dependency handling.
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

# --- the package list exists and is minimal -----------------------------
ck "package list is defined" "$([ ${#SEC_CSF_PKGS[@]} -gt 0 ] && echo yes)" "yes"
ck "includes perl-core" "$(printf "%s\n" "${SEC_CSF_PKGS[@]}" | grep -cx "perl-core")" "1"
ck "includes perl-libwww-perl" "$(printf "%s\n" "${SEC_CSF_PKGS[@]}" | grep -cx "perl-libwww-perl")" "1"
ck "includes LWP https support" "$(printf "%s\n" "${SEC_CSF_PKGS[@]}" | grep -cx "perl-LWP-Protocol-https")" "1"
ck "includes GDGraph" "$(printf "%s\n" "${SEC_CSF_PKGS[@]}" | grep -cx "perl-GDGraph")" "1"
ck "includes Net-CIDR-Lite" "$(printf "%s\n" "${SEC_CSF_PKGS[@]}" | grep -cx "perl-Net-CIDR-Lite")" "1"
ck "epel-release NOT in the base list" "$(printf "%s\n" "${SEC_CSF_PKGS[@]}" | grep -cx "epel-release")" "0"
ck "no dnf group syntax" "$(printf "%s\n" "${SEC_CSF_PKGS[@]}" | grep -c "@")" "0"

# --- the module list matches what csf.pl actually uses -------------------
ck "modules include lib" "$(printf "%s\n" "${SEC_CSF_MODULES[@]}" | grep -cx "lib")" "1"
ck "modules include Net::CIDR::Lite" "$(printf "%s\n" "${SEC_CSF_MODULES[@]}" | grep -cx "Net::CIDR::Lite")" "1"
ck "modules include Crypt::CBC" "$(printf "%s\n" "${SEC_CSF_MODULES[@]}" | grep -cx "Crypt::CBC")" "1"
ck "modules include GD::Graph" "$(printf "%s\n" "${SEC_CSF_MODULES[@]}" | grep -cx "GD::Graph")" "1"
ck "modules include LWP::UserAgent" "$(printf "%s\n" "${SEC_CSF_MODULES[@]}" | grep -cx "LWP::UserAgent")" "1"

# --- the REAL verification predicate ------------------------------------
perl -e "use lib;" >/dev/null 2>&1; ck "lib.pm loads (the line-30 failure)" "$?" "0"
perl -e "use JSON::PP;" >/dev/null 2>&1; ck "a core module loads" "$?" "0"
perl -e "use This::Module::Does::Not::Exist;" >/dev/null 2>&1; ck "a missing module fails" "$([ $? -ne 0 ] && echo ok)" "ok"

# --- a broken perl must be detected, not assumed ------------------------
body="$(declare -f _pkg_install_csf_deps)"
ck "checks perl is present" "$([ "$(printf '%s' "$body" | grep -c 'command -v perl')" -ge 1 ] && echo yes)" "yes"
ck "skips when modules already load" "$(printf "%s" "$body" | grep -c "already present")" "1"
ck "verifies with perl -e use" "$([ "$(printf '%s' "$body" | grep -c 'perl -e')" -ge 2 ] && echo yes)" "yes"
ck "imports gpg keys first" "$(printf "%s" "$body" | grep -c "_dnf_repo_keys_import")" "1"
ck "honours DNF_NOGPGCHECK" "$([ "$(printf '%s' "$body" | grep -c 'DNF_NOGPGCHECK')" -ge 1 ] && echo yes)" "yes"
ck "names the lib.pm failure" "$(printf "%s" "$body" | grep -c "lib.pm")" "1"
ck "no groupinstall" "$(printf "%s" "$body" | grep -c "groupinstall\|group install")" "0"

rm -rf "$TMP"
echo "SUBTOTAL pass=$pass fail=$fail"
exit $fail