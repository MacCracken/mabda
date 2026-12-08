#!/bin/sh
# seat-closeout.sh amd|nvidia — the seat-only hardware closeout for one box, in one log
# (4.4.0): build/logs/seat-closeout-<box>-<timestamp>.log. Every seat gate in it (the ones that
# need DRM master or the card node) also writes its own log through scripts/seat-gate.sh.
#
#   amd     (the Cezanne box): make test-native-all with NATIVE_NEEDS_MASTER emptied, so the
#           DRM-master gates (test-native-kms-modeset, test-native-present-e2e) and the
#           samvada live-bus run (test-native-logind-present-e2e) run with the rest; then the
#           linked example consumer (examples/stdlib-consumer's hello_gpu). It must be a CLEAN
#           BOOT: the log lists every GPU reset in this boot's kernel log, and any reset fails
#           the closeout (fixes proven on a GPU that has reset do not count). So does a kernel
#           log it cannot read whole, from the boot's first line (`Linux version`) on: a user
#           outside wheel / adm / systemd-journal gets nothing from `journalctl -k`, exit 0,
#           and a journal vacuumed during the boot has lost its start. Until 4.5.3 both were
#           logged as "none (a clean boot)" (`make check-kernel-log` proves they are not).
#   nvidia  (chew): make test-nvidia-all with NVIDIA_NEEDS_SEAT emptied (4.5.3; until then a
#           hand-kept list of the six card-node gates ran here). That is every test-nvidia-*
#           gate: the five card-node ones — test-nvidia-kms-summary, -kms-scanout,
#           -kms-modeset, -present-e2e and -surface-present-e2e — the logind live-bus run on
#           nouveau (test-nvidia-logind-present-e2e, 4.4.0), and the masterless ones, which
#           also run over ssh.
#
# Run from a TEXT CONSOLE login (Ctrl-Alt-F3) with the display manager stopped
# (e.g. `sudo systemctl stop sddm`): a terminal inside a desktop session cannot take DRM master.
# 4.5.3: the run refuses to start (exit 3, before any gate, the reason in the log) from a
# desktop session (XDG_SESSION_TYPE wayland / x11, or WAYLAND_DISPLAY / DISPLAY set), an ssh
# login, or while the display manager is active (`systemctl is-active display-manager`). It used
# to run every gate and fail the seat ones with EACCES. SEAT_CLOSEOUT_FORCE=1 skips the check
# (the log says so). Exit 0 only when every step passed (and, for amd, the boot was provably clean).
box=${1:-}
case "$box" in amd|nvidia) ;; *) echo "usage: seat-closeout.sh amd|nvidia"; exit 2;; esac
mkdir -p build/logs
log=build/logs/seat-closeout-$box-$(date +%Y%m%d-%H%M%S).log
dirty=""
git diff --quiet 2>/dev/null || dirty="+dirty"
{
    echo "# seat-closeout-$box $(date -Is) host=$(uname -n) kernel=$(uname -r)"
    echo "# commit=$(git rev-parse --short HEAD 2>/dev/null)$dirty"
    echo "# tty=$(tty 2>/dev/null) session=${XDG_SESSION_TYPE:-unset} booted=$(uptime -s 2>/dev/null)"
} > "$log"

# Why this shell cannot take DRM master or the card node (printed), or nothing when it can.
seat_env_problem() {
    case "${XDG_SESSION_TYPE:-}" in
    wayland|x11|mir)
        echo "this shell is in a ${XDG_SESSION_TYPE} desktop session, whose compositor holds DRM master"
        return ;;
    esac
    if [ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]; then
        echo "this shell can reach a display server (WAYLAND_DISPLAY / DISPLAY set): a terminal in a desktop session"
        return
    fi
    if [ -n "${SSH_CONNECTION:-}" ]; then
        echo "this is an ssh login, which logind never gives the card node or DRM master"
        return
    fi
    if command -v systemctl > /dev/null 2>&1 && systemctl is-active --quiet display-manager 2>/dev/null; then
        echo "the display manager ($dm) is running, and it or its session holds DRM master"
    fi
}
dm=$(systemctl show -p Id --value display-manager 2>/dev/null)
dm=${dm%.service}
[ -n "$dm" ] || dm=sddm
problem=$(seat_env_problem)
if [ -n "$problem" ]; then
    if [ "${SEAT_CLOSEOUT_FORCE:-0}" = 1 ]; then
        echo "# SEAT_CLOSEOUT_FORCE=1: the seat check skipped ($problem)" >> "$log"
    else
        {
            echo "REFUSED: $problem."
            echo "  The seat gates need DRM master, so nothing ran. From a text console:"
            echo "    Ctrl-Alt-F3, log in;  sudo systemctl stop $dm   (this ends the desktop session)"
            echo "    make seat-closeout-$box"
            echo "    sudo systemctl start $dm"
            echo "  (SEAT_CLOSEOUT_FORCE=1 runs it anyway.)"
            echo "RESULT: REFUSED"
        } >> "$log"
        sed -n '/^REFUSED/,$p' "$log"
        echo "log: $log"
        exit 3
    fi
fi
fail=""
case "$box" in
amd)
    # The whole kernel log of this boot first, then its content decides: no log, or one without
    # the boot's first line, is UNKNOWN, never clean (see the header).
    kern=$(journalctl -k -b -q --no-pager 2>/dev/null)
    if ! printf '%s\n' "$kern" | grep -q 'Linux version'; then
        { echo "# GPU resets this boot: UNKNOWN (no readable kernel log of this boot from its start;"
          echo "#   run as a member of wheel / adm / systemd-journal, or reboot if the journal lost it)"
        } >> "$log"
        fail="$fail clean-boot-unknown"
    else
        resets=$(printf '%s\n' "$kern" | grep -iE "amdgpu.*(ring .*timeout|reset)|gpu reset|mode2")
        if [ -n "$resets" ]; then
            { echo "# GPU resets this boot (NOT a clean boot):"; echo "$resets" | sed 's/^/#   /'; } >> "$log"
            fail="$fail clean-boot"
        else
            echo "# GPU resets this boot: none (a clean boot)" >> "$log"
        fi
    fi
    echo "=== test-native-all (NATIVE_NEEDS_MASTER emptied)" >> "$log"
    make --no-print-directory test-native-all NATIVE_NEEDS_MASTER= >> "$log" 2>&1
    r=$?
    echo "=== exit $r" >> "$log"
    [ $r -eq 0 ] || fail="$fail test-native-all"
    echo "=== example consumer (examples/stdlib-consumer hello_gpu)" >> "$log"
    make --no-print-directory example-link >> "$log" 2>&1 && ./build/example-link/hello_gpu >> "$log" 2>&1
    r=$?
    echo "=== exit $r" >> "$log"
    [ $r -eq 0 ] || fail="$fail example-consumer"
    ;;
nvidia)
    echo "=== test-nvidia-all (NVIDIA_NEEDS_SEAT emptied)" >> "$log"
    make --no-print-directory test-nvidia-all NVIDIA_NEEDS_SEAT= >> "$log" 2>&1
    r=$?
    echo "=== exit $r" >> "$log"
    [ $r -eq 0 ] || fail="$fail test-nvidia-all"
    ;;
esac
if [ -n "$fail" ]; then echo "RESULT: FAILED:$fail" >> "$log"; else echo "RESULT: every step passed" >> "$log"; fi
grep -E "^(# GPU resets|=== |RESULT|(native|nvidia) HW gates|SKIPPED|FAILED|KNOWN-FAIL)" "$log"
echo "log: $log"
[ -z "$fail" ]
