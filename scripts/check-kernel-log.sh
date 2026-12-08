#!/bin/sh
# check-kernel-log.sh [REPO] — the AMD seat closeout and the soak read the kernel log to decide
# whether the GPU reset; prove that neither takes a log it cannot read for a clean one (4.5.3
# audit). Runs REPO's scripts/seat-closeout.sh and scripts/soak.sh in throwaway trees with stub
# journalctl, dmesg, make and git first on PATH: no GPU, no compiler, nothing built, nothing
# written outside the throwaway trees. `make check-kernel-log` (CI and test-all) runs it.
#
#   seat-closeout.sh amd  an empty journal (exit 0, what a user outside wheel / adm /
#                         systemd-journal gets; or exit 1) and a journal that lost the boot's
#                         first line must log "UNKNOWN" and fail with clean-boot-unknown, never
#                         log "a clean boot"; a whole clean log passes; a log with a reset fails
#                         with clean-boot.
#   soak.sh               with dmesg refused and an empty journal it refuses to start; a kernel
#                         log that goes unreadable mid-run fails the checkpoint; a readable one
#                         runs a 1 s soak to its end and passes.
# Until 4.5.3 both scripts took an unreadable log for one with no reset in it.
set -u
repo=${1:-$(cd "$(dirname "$0")/.." && pwd)}
t=$(mktemp -d "${TMPDIR:-/tmp}/mabda-kernlog-XXXXXX") || exit 2
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/fx"
for s in seat-closeout.sh soak.sh; do
    [ -f "$repo/scripts/$s" ] || { echo "check-kernel-log: no $repo/scripts/$s"; exit 2; }
done

# journalctl: prints the file $STUB_JOURNAL (if set), exits $STUB_JOURNAL_RC (default 0).
cat > "$t/bin/journalctl" <<'EOF'
#!/bin/sh
[ -n "${STUB_JOURNAL:-}" ] && cat "$STUB_JOURNAL"
exit "${STUB_JOURNAL_RC:-0}"
EOF
# dmesg: prints the file $STUB_DMESG (if set), exits $STUB_DMESG_RC (default 1: refused, as
# with dmesg_restrict=1). With $STUB_DMESG_ONCE (a path) only the first call answers.
cat > "$t/bin/dmesg" <<'EOF'
#!/bin/sh
if [ -n "${STUB_DMESG_ONCE:-}" ]; then
    [ -e "$STUB_DMESG_ONCE" ] && exit 1
    : > "$STUB_DMESG_ONCE"
fi
[ -n "${STUB_DMESG:-}" ] && cat "$STUB_DMESG"
exit "${STUB_DMESG_RC:-1}"
EOF
# make: builds nothing. A build/<x> goal becomes a stub program that sleeps 0.1 s and exits 0;
# example-link leaves the example's stub binary where seat-closeout.sh runs it.
cat > "$t/bin/make" <<'EOF'
#!/bin/sh
for a in "$@"; do
    case "$a" in
    build/*) mkdir -p "$(dirname "$a")" && printf '#!/bin/sh\nsleep 0.1\nexit 0\n' > "$a" && chmod +x "$a" ;;
    example-link) mkdir -p build/example-link && printf '#!/bin/sh\nexit 0\n' > build/example-link/hello_gpu \
                  && chmod +x build/example-link/hello_gpu ;;
    esac
done
exit 0
EOF
cat > "$t/bin/git" <<'EOF'
#!/bin/sh
[ "${1:-}" = rev-parse ] && echo stub
exit 0
EOF
chmod +x "$t/bin/journalctl" "$t/bin/dmesg" "$t/bin/make" "$t/bin/git"

head='Dec 06 09:48:01 box kernel: Linux version 7.3.7-arch1-1 (linux@archlinux) #1 SMP PREEMPT_DYNAMIC'
body='Dec 06 09:48:05 box kernel: [drm] Initialized amdgpu 3.64.0 for 0000:05:00.0 on minor 1
Dec 06 09:48:05 box kernel: amdgpu 0000:05:00.0: amdgpu: SMU is initialized successfully!'
printf '%s\n%s\n' "$head" "$body" > "$t/fx/clean"
printf '%s\n%s\n%s\n' "$head" "$body" \
    'Dec 06 11:02:44 box kernel: amdgpu 0000:05:00.0: amdgpu: GPU reset begin!' > "$t/fx/reset"
printf '%s\n' "$body" > "$t/fx/nostart"
printf '[drm] Initialized amdgpu 3.64.0 for 0000:05:00.0 on minor 1\namdgpu: SMU is initialized\n' > "$t/fx/dmesg"

bad=0
ok() { echo "  ok   $1"; }
no() { echo "  FAIL $1"; printf '%s\n' "$out" | sed 's/^/        | /'; bad=1; }

# seat NAME [VAR=value...]: seat-closeout.sh amd in a fresh tree; sets out, rc and logf.
seat() {
    d="$t/seat-$1"; shift
    mkdir -p "$d/scripts" && cp "$repo/scripts/seat-closeout.sh" "$d/scripts/"
    out=$(cd "$d" && env PATH="$t/bin:$PATH" "$@" sh scripts/seat-closeout.sh amd 2>&1); rc=$?
    logf="$d/$(printf '%s\n' "$out" | sed -n 's/^log: //p')"
    [ -f "$logf" ] && out=$(cat "$logf")
}
unknown() {   # unknown WHAT: the run must be UNKNOWN, never "a clean boot"
    if [ "$rc" -ne 0 ] && grep -q '^# GPU resets this boot: UNKNOWN' "$logf" 2>/dev/null \
       && ! grep -q 'a clean boot' "$logf" && grep -q '^RESULT: FAILED:.* clean-boot-unknown' "$logf"; then
        ok "$1: UNKNOWN, clean-boot-unknown, exit $rc"
    else no "$1 must log UNKNOWN and fail with clean-boot-unknown (exit $rc)"; fi
}
seat empty STUB_JOURNAL_RC=0
unknown "seat-closeout, an empty journal (exit 0)"
seat refused STUB_JOURNAL_RC=1
unknown "seat-closeout, journalctl refused (exit 1)"
seat nostart STUB_JOURNAL="$t/fx/nostart"
unknown "seat-closeout, a journal that lost the boot's first line"
seat clean STUB_JOURNAL="$t/fx/clean"
if [ "$rc" -eq 0 ] && grep -q '^# GPU resets this boot: none (a clean boot)' "$logf" \
   && grep -q '^RESULT: every step passed' "$logf"; then ok "seat-closeout, a whole clean log: a clean boot, exit 0"
else no "seat-closeout must pass a whole clean log (exit $rc)"; fi
seat reset STUB_JOURNAL="$t/fx/reset"
if [ "$rc" -ne 0 ] && grep -q '^# GPU resets this boot (NOT a clean boot)' "$logf" \
   && grep -qE '^RESULT: FAILED:.* clean-boot( |$)' "$logf" \
   && ! grep -q 'clean-boot-unknown' "$logf"; then ok "seat-closeout, a log with a reset: clean-boot, exit $rc"
else no "seat-closeout must fail a log with a reset as clean-boot (exit $rc)"; fi

# soak NAME [VAR=value...]: a 1 s compute soak in a fresh tree; sets out and rc.
soak() {
    d="$t/soak-$1"; shift
    mkdir -p "$d/scripts" && cp "$repo/scripts/soak.sh" "$d/scripts/"
    out=$(cd "$d" && env PATH="$t/bin:$PATH" "$@" bash scripts/soak.sh --workload=compute --stop=1s \
          --logdir="$d/logs" 2>&1); rc=$?
}
soak blind STUB_DMESG_RC=1 STUB_JOURNAL_RC=0
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'FAIL: the kernel log is unreadable' \
   && ! printf '%s\n' "$out" | grep -q 'started compute loop'; then
    ok "soak, dmesg refused and an empty journal: refuses to start, exit $rc"
else no "soak must refuse to start on an unreadable kernel log (exit $rc)"; fi
soak lost STUB_DMESG="$t/fx/dmesg" STUB_DMESG_RC=0 STUB_DMESG_ONCE="$t/dmesg-once" STUB_JOURNAL_RC=0
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'the kernel log became unreadable'; then
    ok "soak, a kernel log that goes unreadable mid-run: the checkpoint fails, exit $rc"
else no "soak must fail a checkpoint whose kernel log is unreadable (exit $rc)"; fi
soak readable STUB_DMESG="$t/fx/dmesg" STUB_DMESG_RC=0
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q 'baseline lines: 2' \
   && grep -q ',PASS$' "$t/soak-readable/logs/soak.csv" 2>/dev/null; then
    ok "soak, a readable kernel log: a 1 s soak runs to its end and passes"
else no "soak must run and pass with a readable kernel log (exit $rc)"; fi

if [ $bad -ne 0 ]; then echo "check-kernel-log: FAILED"; exit 1; fi
echo "check-kernel-log: OK — seat-closeout.sh and soak.sh refuse a kernel log they cannot read"
