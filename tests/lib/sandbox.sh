#!/bin/bash
# ============================================================
# Sandbox for the firewall suites: a throwaway AGENT_DIR, a fake
# csf.conf, and STUB xtables binaries on PATH.
#
# The stubs are what makes these tests safe to run on any host: not one
# real iptables, ip6tables or legacy binary is ever executed, so there is
# no way for a test run to touch a live firewall.
#
# Each stub APPENDS its own name to $SANDBOX/calls, which is how the tests
# prove WHICH binary restored WHICH file.
# ============================================================
set -u

sandbox_init() {
    SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/fwsuite.XXXXXX")" || return 1
    export SANDBOX
    mkdir -p "$SANDBOX/agent" "$SANDBOX/bin" "$SANDBOX/snap" || return 1
    export HEALTH_AGENT_DIR="$SANDBOX/agent"
    export CSF_CONF="$SANDBOX/csf.conf"
    printf 'TESTING = "1"\nTCP_IN = "22"\n' > "$CSF_CONF" || return 1

    # A tiny but structurally valid rule set, reused by every fake dump.
    printf '%s\n' \
        '*filter' \
        ':INPUT DROP [0:0]' \
        '-A INPUT -p tcp -m tcp --dport 22 -j ACCEPT' \
        '-A INPUT -p tcp -m tcp --dport 80 -j ACCEPT' \
        'COMMIT' > "$SANDBOX/a.rules" || return 1

    local t=""
    for t in iptables-restore ip6tables-restore iptables-legacy-restore ip6tables-legacy-restore; do
        printf '#!/bin/sh\nprintf "%%s\\n" "%s" >> "%s/calls"\ncat >/dev/null\nexit 0\n' \
            "$t" "$SANDBOX" > "$SANDBOX/bin/$t" || return 1
        chmod +x "$SANDBOX/bin/$t" || return 1
    done

    for t in iptables-save ip6tables-save iptables-legacy-save ip6tables-legacy-save; do
        printf '#!/bin/sh\ncat "%s/a.rules"\n' "$SANDBOX" > "$SANDBOX/bin/$t" || return 1
        chmod +x "$SANDBOX/bin/$t" || return 1
    done

    # A default, contract-valid snapshot every suite can rely on: the
    # MANIFEST names csf.conf and one backend, and csf.conf really exists.
    mkdir -p "$SANDBOX/snap" || return 1
    cp "$SANDBOX/a.rules" "$SANDBOX/snap/rules.v4" || return 1
    printf 'TESTING = "1"\n' > "$SANDBOX/snap/csf.conf" || return 1
    printf 'csf.conf\nrules.v4\n' > "$SANDBOX/snap/MANIFEST" || return 1

    : > "$SANDBOX/calls"
    PATH="$SANDBOX/bin:$PATH"
    export PATH
    return 0
}

# sandbox_make_snapshot <name> <file>... - a snapshot with a MANIFEST.
sandbox_make_snapshot() {
    local d="$SANDBOX/snap/$1"; shift
    rm -rf "$d"; mkdir -p "$d" || return 1
    : > "$d/MANIFEST"
    local f=""
    for f in "$@"; do
        printf '%s\n' "$f" >> "$d/MANIFEST"
        cp "$SANDBOX/a.rules" "$d/$f" || return 1
    done
    printf 'TESTING = "1"\n' > "$d/csf.conf" 2>/dev/null || true
    printf '%s' "$d"
    return 0
}

# sandbox_flock_shim <always-ok|always-deny>
#
# Puts a stand-in "flock" first on PATH so the flock CODE PATH runs even on a
# host without util-linux flock (Git bash on Windows has none). The shim does
# not provide real exclusion - the mutual-exclusion cases use real processes -
# it exists to exercise the file handling: append-vs-truncate open, the
# in-process re-entry registry, and owner-metadata preservation.
sandbox_flock_shim() {
    local mode="$1"
    mkdir -p "$SANDBOX/shim" || return 1
    case "$mode" in
        always-ok)
            printf '#!/bin/sh\n[ "$1" = "-u" ] && exit 0\nexit 0\n' > "$SANDBOX/shim/flock" ;;
        always-deny)
            printf '#!/bin/sh\nexit 1\n' > "$SANDBOX/shim/flock" ;;
        *) return 1 ;;
    esac
    chmod +x "$SANDBOX/shim/flock" || return 1
    PATH="$SANDBOX/shim:$PATH"
    export PATH
    return 0
}

sandbox_flock_unshim() {
    PATH="$(printf '%s' "$PATH" | tr ':' '\n' | grep -v "$SANDBOX/shim" | paste -sd: -)"
    export PATH
    return 0
}

sandbox_destroy() { [[ -n "${SANDBOX:-}" && -d "$SANDBOX" ]] && rm -rf "$SANDBOX"; return 0; }
