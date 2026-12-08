#!/bin/sh
# hw-rollup.sh — run a list of hardware gate targets through $MAKE and report ONE tally.
#
# Usage (the Makefile's test-native-all / test-nvidia-all / test-wgpu-all):
#   MAKE=<make> sh scripts/hw-rollup.sh LABEL MAKEFILE "TARGETS" "SKIP" "SKIP_WHY" "SKIP_HINT" "KNOWN_FAIL"
#   sh scripts/hw-rollup.sh --self-test        (needs make; no compiler, no GPU)
#
# Each target runs as `$MAKE --no-print-directory -f MAKEFILE <target>`, one after another. The
# roll-up keeps going after a failure (one red gate must not hide the state of the others) and
# exits 1 if any gate failed, naming each; a failing gate's last three output lines are shown.
# A target in SKIP prints as SKIP with SKIP_WHY, never hidden (a test you deleted is worse than
# a skip you can read), and SKIP_HINT says where it does run. A target in KNOWN_FAIL prints as
# KNOWN-FAIL; every entry there must have an issue file under docs/development/issues/. The
# tally line reads
#   <LABEL> HW gates: P passed, F failed, S skipped, K known-fail  (of T)
# and scripts/seat-closeout.sh picks it out of its log.
#
# WHY: test-native-spirv-saxpy-e2e was RED from 4.0.5 through 4.0.10 and nobody noticed,
# because it was a standalone target in no aggregate. Until 4.5.3 only the native AMD gates had
# a roll-up (this loop was test-native-all's recipe); nine wgpu gates and all 23 NVIDIA gates
# belonged to none, and the NVIDIA ones ran from a hand-kept list.
#
# GNU make runs a recipe that references $(MAKE) even under -n / -t / -q, so every recipe that
# calls this starts with $(RECURSION_GUARD) (`make check-make-dry-run` proves it does).
set -u

rollup() {
    ru_label=$1 ru_mf=$2 ru_targets=$3 ru_skip=$4 ru_skip_why=$5 ru_skip_hint=$6 ru_known=$7
    ru_make=${MAKE:-make}
    total=0 pass=0 failed="" skipped="" known=""
    log=$(mktemp -t "mabda-$ru_label-XXXXXX.log") || exit 2
    for t in $ru_targets; do
        total=$((total + 1))
        printf '%-46s ' "$t"
        case " $ru_skip " in *" $t "*)
            printf 'SKIP  (%s)\n' "$ru_skip_why"; skipped="$skipped $t"; continue;; esac
        case " $ru_known " in *" $t "*)
            printf 'KNOWN-FAIL (filed - see docs/development/issues/)\n'; known="$known $t"; continue;; esac
        if $ru_make --no-print-directory -f "$ru_mf" "$t" > "$log" 2>&1; then
            printf 'PASS\n'; pass=$((pass + 1))
        else
            printf 'FAIL\n'; failed="$failed $t"
            tail -3 "$log" | sed 's/^/      /'
        fi
    done
    rm -f "$log"
    echo
    echo "$ru_label HW gates: $pass passed, $(echo $failed | wc -w) failed, \
$(echo $skipped | wc -w) skipped, $(echo $known | wc -w) known-fail  (of $total)"
    if [ -n "$skipped" ]; then echo "SKIPPED ($ru_skip_hint):$skipped"; fi
    if [ -n "$known" ]; then echo "KNOWN-FAIL:$known"; fi
    if [ -n "$failed" ]; then echo "FAILED:$failed"; return 1; fi
    return 0
}

# --self-test: a throwaway Makefile whose targets pass, fail, or would fail if run (the skip and
# known-fail ones), run through this roll-up with the real make. No compiler, no GPU.
self_test() {
    st_work=$(mktemp -d "${TMPDIR:-/tmp}/mabda-rollup-self-XXXXXX") || exit 2
    trap 'rm -rf "$st_work"' EXIT
    tab=$(printf '\t')
    {
        printf '.PHONY: g-pass1 g-fail g-pass2 g-skip g-known\n'
        printf 'g-pass1:\n%s@echo pass1; touch %s/ran-pass1\n' "$tab" "$st_work"
        printf 'g-fail:\n%s@echo boom-1; echo boom-2; echo boom-3; exit 3\n' "$tab"
        printf 'g-pass2:\n%s@echo pass2; touch %s/ran-pass2\n' "$tab" "$st_work"
        printf 'g-skip:\n%s@touch %s/ran-skip; exit 4\n' "$tab" "$st_work"
        printf 'g-known:\n%s@touch %s/ran-known; exit 5\n' "$tab" "$st_work"
    } > "$st_work/Makefile"
    st_fail=0
    check() {   # check <ok 0|1> <what>
        if [ "$1" -eq 0 ]; then echo "  ok   $2"; else echo "  FAIL $2"; st_fail=1; fi
    }
    out=$(MAKE=${MAKE:-make} rollup demo "$st_work/Makefile" "g-pass1 g-fail g-pass2 g-skip g-known" \
          "g-skip" "needs a seat" "run it from a seat" "g-known" 2>&1)
    rc=$?
    [ "$rc" -eq 1 ]; check $? "a failing gate exits 1 (got $rc)"
    printf '%s\n' "$out" | grep -qxF "demo HW gates: 2 passed, 1 failed, 1 skipped, 1 known-fail  (of 5)"
    check $? "the tally counts every gate, the ones after a failure included"
    [ -e "$st_work/ran-pass2" ]; check $? "a gate after a failing one still runs"
    printf '%s\n' "$out" | grep -qxF "FAILED: g-fail"; check $? "FAILED names the failing gate"
    printf '%s\n' "$out" | grep -qxF "      boom-3"; check $? "the failing gate's last lines are shown"
    printf '%s\n' "$out" | grep -qE '^g-skip +SKIP  \(needs a seat\)$'; check $? "a SKIP row gives its reason"
    printf '%s\n' "$out" | grep -qxF "SKIPPED (run it from a seat): g-skip"; check $? "SKIPPED lists the skips"
    printf '%s\n' "$out" | grep -qxF "KNOWN-FAIL: g-known"; check $? "KNOWN-FAIL lists the known failures"
    [ ! -e "$st_work/ran-skip" ] && [ ! -e "$st_work/ran-known" ]
    check $? "skip and known-fail gates are never run"
    rm -f "$st_work/ran-pass1" "$st_work/ran-pass2"
    out=$(MAKE=${MAKE:-make} rollup demo "$st_work/Makefile" "g-pass1 g-pass2" "" "" "" "" 2>&1)
    rc=$?
    [ "$rc" -eq 0 ]; check $? "every gate passing exits 0 (got $rc)"
    printf '%s\n' "$out" | grep -qxF "demo HW gates: 2 passed, 0 failed, 0 skipped, 0 known-fail  (of 2)"
    check $? "the all-pass tally"
    printf '%s\n' "$out" | grep -qE '^(FAILED|SKIPPED|KNOWN-FAIL)'; [ $? -ne 0 ]
    check $? "no FAILED / SKIPPED / KNOWN-FAIL line when nothing failed or skipped"
    if [ $st_fail -ne 0 ]; then printf '%s\n' "$out" | sed 's/^/        | /'; echo "self-test: FAILED"; return 1; fi
    echo "self-test: OK"
    return 0
}

if [ "${1:-}" = "--self-test" ]; then
    self_test
    exit $?
fi
[ $# -eq 7 ] || { echo "usage: hw-rollup.sh LABEL MAKEFILE TARGETS SKIP SKIP_WHY SKIP_HINT KNOWN_FAIL"; exit 2; }
rollup "$@"
