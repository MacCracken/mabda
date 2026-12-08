#!/bin/sh
# check-build-rules.sh — prove the Makefile rebuilds what changed, regenerates every bundle and
# runs, in test-all, the gates the docs say it runs.
#
# Usage: scripts/check-build-rules.sh [MAKEFILE]   (default: ./Makefile; run from the repo root)
#        scripts/check-build-rules.sh --self-test
# The make under test is $MAKE (default: make), run with MAKEFLAGS cleared so a caller's -j / -k /
# -B never reaches it. Needs no compiler and no GPU: it reads make's own rule database
# (`make -pq`) and `make -n dist`, so nothing in the tree is built or written (the self-test's
# fixtures, its churn run included, live in a throwaway directory).
#
# 1. PROGRAM RULES. Every rule that builds from a programs/*.cyr source (each build/<program>
#    and the build/%.o pattern rule) must list, as make reads it, every src/*.cyr, every
#    lib/*.cyr but the git-dep bundles, and cyrius.cyml (the Makefile's PROG_DEPS). Until 4.5.3
#    they listed src/*.cyr alone, so after a toolchain pin bump or a `cyrius deps` refresh every
#    hardware-gate binary counted as up to date and the roll-ups, the seat closeout and the soak
#    ran binaries the old toolchain built (docs/archive/issues/2026-06-01-soak-stale-binary.md,
#    "Residual gap"). A git-dep bundle (lib/<name>.cyr or lib/<name>_*.cyr for each [deps.<name>]
#    in cyrius.cyml) must NOT be listed: every cyrius compile, `cyrius test` and `cyrius check`
#    included, unlinks and re-copies it with the same bytes, so a rule listing lib/*.cyr whole goes
#    stale at each one, and a roll-up rebuilds every binary it has already built. Its tag in
#    cyrius.cyml stands for it. The self-test runs that churn through make. With lib/ empty (a
#    fresh clone), the lib/ count is 0 and the rules must still parse.
# 2. DIST. `make dist` must regenerate the base bundle and every [lib.<name>] profile in
#    cyrius.cyml: `cyrius distlib --all`, or a bare `cyrius distlib` plus `cyrius distlib <name>`
#    per profile. Until 4.5.3 it ran the bare `cyrius distlib` only, which writes dist/mabda.cyr
#    alone, so dist/mabda-wlclient.cyr (4.5.1), which CI also diff-gates, went stale locally.
# 3. TEST-ALL. test-all must hold every target in TEST_ALL_NEEDS: README and CONTRIBUTING call it
#    the local mirror of CI's Build & Test job. Until 4.5.3 it ran no lint warning check, fmt
#    check, vet or smoke build, although both said it did.
# 4. PREREQUISITES. Every prerequisite of an explicit rule is a file, a target, or what one of the
#    Makefile's own pattern rules (build/%.o) makes from a file; and every programs/*.cyr but
#    those in PROGRAMS_BUILT_ELSEWHERE has a build/<name> rule. Until 4.5.3 gpu-baseline listed
#    build/shader/cl_probe, which nothing made (its source was never tracked), so it stopped at
#    "No rule to make target"; and build/dump_render_pm4, which
#    programs/diagnostics/radv_capture_triangle/Makefile builds through this Makefile, had no
#    rule: GNU make's built-in `%: %.o` linked it with plain cc and no C launcher.
#
# The scan must find build/%.o and build/native_compute_store, so a broken scan cannot pass by
# checking nothing. `--self-test` runs the checks on throwaway Makefiles, good and bad.
set -u

MAKE_BIN=${MAKE:-make}
TEST_ALL_NEEDS="lint fmt-check vet lint-deferrals dist build test check-build-rules"
# programs/*.cyr built under another name: `make build` makes build/mabda_smoke from smoke.cyr.
PROGRAMS_BUILT_ELSEWHERE="smoke"

# read_db ROOT MAKEFILE -> make's rule database in $db; 0, or 1 (with the error) when make fails.
# The goal is a no-op of our own and -q runs no recipe, so nothing is built. Exit 1 is make's -q
# answer for a goal with no file; 2 is an error.
read_db() {
    db=$(cd "$1" && MAKEFLAGS= MAKELEVEL= "$MAKE_BIN" -pq \
         --eval '__check_build_rules__: ; @:' -f "$2" __check_build_rules__ 2>&1)
    rd_rc=$?
    [ "$rd_rc" -eq 1 ] && return 0
    echo "  FAIL make -pq exited $rd_rc reading $2:"
    printf '%s\n' "$db" | grep -E 'Error|No rule|\*\*\*' | head -4 | sed 's/^/        | /'
    return 1
}

# gitdep_names ROOT -> the [deps.<name>] names in ROOT/cyrius.cyml, space-separated (the sed the
# Makefile's GITDEP_NAMES runs).
gitdep_names() {
    sed -n 's/^[[:space:]]*\[deps\.\([A-Za-z0-9_-]*\)\].*/\1/p' "$1/cyrius.cyml" 2>/dev/null | tr '\n' ' '
}

# is_gitdep BASENAME "NAMES" -> 0 when lib/BASENAME is a git-dep bundle. cyrius copies a
# [deps.<name>] module to lib/<module> when the module's file name starts with <name> (both of
# mabda's are lib/<name>.cyr), else to lib/<name>_<module>. The Makefile's GITDEP_LIBS patterns,
# matched here too: lib/<name>.cyr and lib/<name>_*.
is_gitdep() {
    for ig_d in $2; do
        case "$1" in "$ig_d.cyr" | "$ig_d"_*) return 0 ;; esac
    done
    return 1
}

# check_rules ROOT MAKEFILE -> 0 when every program rule lists the full PROG_DEPS set and no
# git-dep bundle.
check_rules() {
    cr_root=$1 cr_mf=$2
    cr_nsrc=$(cd "$cr_root" && set -- src/*.cyr && { [ -e "$1" ] && echo $# || echo 0; })
    cr_gd=$(gitdep_names "$cr_root")
    cr_nlib=0 cr_gdlist=""
    for cr_f in "$cr_root"/lib/*.cyr; do
        [ -e "$cr_f" ] || continue
        cr_b=${cr_f##*/}
        if is_gitdep "$cr_b" "$cr_gd"; then cr_gdlist="$cr_gdlist lib/$cr_b"
        else cr_nlib=$((cr_nlib + 1)); fi
    done
    read_db "$cr_root" "$cr_mf" || return 1
    cr_out=$(printf '%s\n' "$db" | awk -v nsrc="$cr_nsrc" -v nlib="$cr_nlib" -v gd="$cr_gdlist" '
        BEGIN { ng = split(gd, g, " "); for (i = 1; i <= ng; i++) isgd[g[i]] = 1 }
        /^build\/[^ :]*: programs\// {
            t = $1; sub(/:$/, "", t)
            s = 0; l = 0; c = 0; gl = ""
            for (i = 2; i <= NF; i++) {
                if ($i ~ /^src\/[^\/]*\.cyr$/) s++
                else if ($i in isgd) gl = gl " " $i
                else if ($i ~ /^lib\/[^\/]*\.cyr$/) l++
                else if ($i == "cyrius.cyml") c = 1
            }
            n++
            seen[t] = 1
            if (s != nsrc || l != nlib || c != 1) {
                printf "  FAIL %s: src %d of %d, lib %d of %d, cyrius.cyml %s\n",
                       t, s, nsrc, l, nlib, (c ? "yes" : "NO")
                bad = 1; short = 1
            }
            if (gl != "") {
                printf "  FAIL %s lists the git-dep bundle(s)%s, which every cyrius compile re-copies\n", t, gl
                print  "       (same bytes, new mtime): each one makes the rule stale. cyrius.cyml stands for them."
                bad = 1; short = 1
            }
        }
        END {
            if (short) {
                print "       Write each such rule as `build/X: programs/X.cyr $(PROG_DEPS) [fixtures...]`"
                print "       (`build/%.o: programs/%.cyr $(PROG_DEPS)`): PROG_DEPS holds the rest."
            }
            if (!("build/%.o" in seen) || !("build/native_compute_store" in seen)) {
                print "  FAIL the scan did not find build/%.o and build/native_compute_store"
                bad = 1
            }
            print "RULES " n + 0
            exit bad
        }')
    cr_bad=$?
    printf '%s\n' "$cr_out" | grep -v '^RULES '
    cr_rules=$(printf '%s\n' "$cr_out" | sed -n 's/^RULES //p')
    [ "$cr_bad" -eq 0 ] || return 1
    cr_gdlist=${cr_gdlist# }
    echo "  ok   $cr_rules program rules list src/*.cyr ($cr_nsrc), lib/*.cyr ($cr_nlib) and cyrius.cyml," \
         "and leave out the git-dep bundles (${cr_gdlist:-none in lib/})"
    return 0
}

# check_dist ROOT MAKEFILE -> 0 when `make dist` regenerates the base bundle and every profile.
check_dist() {
    cd_root=$1 cd_mf=$2
    cd_cmds=$(cd "$cd_root" && MAKEFLAGS= MAKELEVEL= "$MAKE_BIN" -n -f "$cd_mf" dist CYRIUS=cyrius 2>&1)
    cd_profiles=$(sed -n 's/^[[:space:]]*\[lib\.\([A-Za-z0-9_-]*\)\].*/\1/p' "$cd_root/cyrius.cyml")
    if printf '%s\n' "$cd_cmds" | grep -qE '(^|[[:space:]])cyrius distlib --all([[:space:]]|$)'; then
        echo "  ok   make dist runs cyrius distlib --all (the base bundle + every [lib.*] profile)"
        return 0
    fi
    cd_missing=""
    printf '%s\n' "$cd_cmds" | grep -qE '(^|[[:space:]])cyrius distlib[[:space:]]*$' || cd_missing=" (base)"
    for p in $cd_profiles; do
        printf '%s\n' "$cd_cmds" | grep -qE "(^|[[:space:]])cyrius distlib $p[[:space:]]*\$" \
            || cd_missing="$cd_missing $p"
    done
    if [ -n "$cd_missing" ]; then
        echo "  FAIL make dist does not regenerate:$cd_missing (use \$(CYRIUS) distlib --all)"
        printf '%s\n' "$cd_cmds" | head -4 | sed 's/^/        | /'
        return 1
    fi
    echo "  ok   make dist regenerates the base bundle and each profile:$cd_profiles"
    return 0
}

# check_test_all ROOT MAKEFILE -> 0 when test-all's prerequisites hold every TEST_ALL_NEEDS target.
check_test_all() {
    read_db "$1" "$2" || return 1
    ct_pre=$(printf '%s\n' "$db" | sed -n 's/^test-all:\(.*\)$/\1/p' | head -1)
    ct_missing=""
    for g in $TEST_ALL_NEEDS; do
        case " $ct_pre " in *" $g "*) ;; *) ct_missing="$ct_missing $g" ;; esac
    done
    if [ -n "$ct_missing" ]; then
        echo "  FAIL test-all does not run:$ct_missing (README and CONTRIBUTING say it does)"
        return 1
    fi
    echo "  ok   test-all runs $TEST_ALL_NEEDS"
    return 0
}

# check_prereqs ROOT MAKEFILE -> 0 when every prerequisite of an explicit rule has a rule or a
# file, and every programs/*.cyr (but PROGRAMS_BUILT_ELSEWHERE) has a build/<name> rule. The
# database's "# Files" section holds the explicit rules ("# Not a target:" marks a file make
# only heard of); its "# Implicit Rules" section holds the pattern rules, the Makefile's own
# tagged "(from '<file>'" and make's built-in ones, which do not count.
check_prereqs() {
    cp_root=$1 cp_mf=$2
    read_db "$cp_root" "$cp_mf" || return 1
    cp_list=$(printf '%s\n' "$db" | awk '
        /^# Implicit Rules/ { sect = "imp"; next }
        /^# Files/ { sect = "files"; next }
        /^# (files hash-table stats|VPATH Search Paths)/ { sect = ""; next }
        sect == "imp" && /^[^#[:space:]][^:]*:/ { cur = $0; next }
        sect == "imp" && cur != "" && /^#  recipe to execute \(from / {
            split(cur, a, /[ \t]+/); t = a[1]; sub(/:+$/, "", t)
            print "PATTERN " t " " a[2]; cur = ""; next
        }
        sect == "imp" && /^$/ { cur = ""; next }
        sect == "files" && /^# Not a target:/ { nt = 1; next }
        sect == "files" && /^[^#[:space:]][^:]*:/ && !/^[^:]*:=/ {
            if (nt) { nt = 0; next }
            t = $0; sub(/:.*$/, "", t)
            if (t ~ /^\./ || t ~ /%/) next
            print "TARGET " t
            rest = $0; sub(/^[^:]*:+/, "", rest); sub(/\|.*$/, "", rest)
            n = split(rest, a, /[ \t]+/)
            for (i = 1; i <= n; i++) if (a[i] != "" && !(a[i] in seen)) { seen[a[i]] = 1; print "PREREQ " a[i] " " t }
            next
        }
        { nt = 0 }')
    cp_targets=" $(printf '%s\n' "$cp_list" | sed -n 's/^TARGET //p' | tr '\n' ' ') "
    cp_pats=$(printf '%s\n' "$cp_list" | sed -n 's/^PATTERN //p')
    cp_ntargets=$(printf '%s\n' "$cp_list" | grep -c '^TARGET ')
    if [ "$cp_ntargets" -eq 0 ]; then
        echo "  FAIL the scan found no explicit rule in $cp_mf"
        return 1
    fi
    cp_bad=0
    cp_np=0
    while read -r cp_kind cp_p cp_t; do
        [ "$cp_kind" = PREREQ ] || continue
        cp_np=$((cp_np + 1))
        case "$cp_targets" in *" $cp_p "*) continue ;; esac
        case "$cp_p" in /*) cp_f=$cp_p ;; *) cp_f=$cp_root/$cp_p ;; esac
        [ -e "$cp_f" ] && continue
        cp_made=0
        while read -r cp_pt cp_ps; do
            [ -n "$cp_pt" ] || continue
            cp_pre=${cp_pt%%%*} cp_suf=${cp_pt#*%}
            case "$cp_p" in "$cp_pre"*"$cp_suf") ;; *) continue ;; esac
            cp_stem=${cp_p#"$cp_pre"}; cp_stem=${cp_stem%"$cp_suf"}
            cp_src=${cp_ps%%%*}$cp_stem${cp_ps#*%}
            case "$cp_targets" in *" $cp_src "*) cp_made=1; break ;; esac
            [ -e "$cp_root/$cp_src" ] && { cp_made=1; break; }
        done <<EOF
$cp_pats
EOF
        [ $cp_made -eq 1 ] && continue
        echo "  FAIL $cp_t needs $cp_p: no rule makes it and there is no such file"
        cp_bad=1
    done <<EOF
$cp_list
EOF
    cp_nprog=0
    for cp_src in "$cp_root"/programs/*.cyr; do
        [ -e "$cp_src" ] || continue
        cp_n=$(basename "$cp_src" .cyr)
        case " $PROGRAMS_BUILT_ELSEWHERE " in *" $cp_n "*) continue ;; esac
        cp_nprog=$((cp_nprog + 1))
        case "$cp_targets" in *" build/$cp_n "*) continue ;; esac
        echo "  FAIL programs/$cp_n.cyr has no build/$cp_n rule (make would fall back on its built-in %: %.o)"
        cp_bad=1
    done
    [ "$cp_bad" -eq 0 ] || return 1
    echo "  ok   $cp_np prerequisites each have a rule or a file; $cp_nprog programs each have a build rule"
    return 0
}

self_test() {
    st=$(mktemp -d "${TMPDIR:-/tmp}/mabda-buildrules-self-XXXXXX") || exit 2
    trap 'rm -rf "$st"' EXIT
    mkdir -p "$st/src" "$st/lib" "$st/programs"
    # lib/x.cyr is a stdlib leaf, lib/gd.cyr the bundle of the git dep [deps.gd].
    : > "$st/src/a.cyr"; : > "$st/src/b.cyr"; : > "$st/lib/x.cyr"; echo gd > "$st/lib/gd.cyr"
    : > "$st/programs/native_compute_store.cyr"
    printf '[package]\ncyrius = "0.0.0"\n\n[deps.gd]\ntag = "1.0.0"\nmodules = ["dist/gd.cyr"]\n\n' \
        > "$st/cyrius.cyml"
    printf '[lib.extra]\nmodules = ["src/b.cyr"]\n' >> "$st/cyrius.cyml"
    tab=$(printf '\t')
    # The Makefile's own definition, and the 4.5.3 first cut that listed lib/*.cyr whole.
    deps=$(cat <<'EOF'
GITDEP_NAMES := $(shell sed -n 's/^[[:space:]]*\[deps\.\([A-Za-z0-9_-]*\)\].*/\1/p' cyrius.cyml)
GITDEP_LIBS = $(foreach d,$(GITDEP_NAMES),lib/$(d).cyr lib/$(d)_%)
PROG_DEPS = src/*.cyr $(filter-out $(GITDEP_LIBS),$(wildcard lib/*.cyr)) cyrius.cyml
EOF
)
    alldeps='PROG_DEPS = src/*.cyr $(wildcard lib/*.cyr) cyrius.cyml'
    mk() {   # mk NAME PREREQS DIST_RECIPE TEST_ALL_PREREQS
        {
            printf '%s\n' "$deps"
            printf 'build/%%.o: programs/%%.cyr %s\n%s@true\n' "$2" "$tab"
            printf 'build/native_compute_store: programs/native_compute_store.cyr %s\n%s@true\n' "$2" "$tab"
            printf 'dist:\n%s$(CYRIUS) distlib%s\n' "$tab" "$3"
            printf '.PHONY: test-all\ntest-all: %s\n' "$4"
        } > "$st/$1"
    }
    all="lint fmt-check vet lint-deferrals dist build test check-build-rules"
    mk good.mk '$(PROG_DEPS)' ' --all' "version-check $all"
    mk srconly.mk 'src/*.cyr' ' --all' "$all"
    mk baredist.mk '$(PROG_DEPS)' '' "$all"
    mk nolint.mk '$(PROG_DEPS)' ' --all' "version-check lint-deferrals dist build test check-build-rules"
    {
        printf '%s\n' "$deps"
        printf 'build/%%.o: programs/%%.cyr $(PROG_DEPS)\n%s@true\n' "$tab"
        printf 'build/native_compute_store: programs/native_compute_store.cyr $(PROG_DEPS)\n%s@true\n' "$tab"
        printf 'dist:\n%s$(CYRIUS) distlib\n%s$(CYRIUS) distlib extra\n' "$tab" "$tab"
    } > "$st/perprofile.mk"
    {
        printf '%s\n' "$deps"
        printf 'build/other: programs/native_compute_store.cyr $(PROG_DEPS)\n%s@true\n' "$tab"
    } > "$st/norules.mk"
    {
        printf '%s\n' "$alldeps"
        printf 'build/%%.o: programs/%%.cyr $(PROG_DEPS)\n%s@true\n' "$tab"
        printf 'build/native_compute_store: programs/native_compute_store.cyr $(PROG_DEPS)\n%s@true\n' "$tab"
    } > "$st/alllib.mk"
    # The churn itself: each "compile" re-copies lib/gd.cyr (same bytes, new mtime), as cyrius does.
    churnmk() {   # churnmk NAME PROG_DEPS_DEFINITION
        {
            printf '%s\n' "$2"
            for cm_t in a b; do
                printf 'build/%s: programs/native_compute_store.cyr $(PROG_DEPS)\n' "$cm_t"
                printf '%scp lib/gd.cyr lib/gd.tmp && mv lib/gd.tmp lib/gd.cyr && touch $@\n' "$tab"
            done
        } > "$st/$1"
    }
    churnmk churn-good.mk "$deps"
    churnmk churn-all.mk "$alldeps"
    # churn MAKEFILE -> 0 when build/a, built before build/b, is still up to date once build/b's
    # recipe re-copied the bundle; 1 (and "STALE") when make wants to rebuild it; 2 on a setup error.
    # Sources date from 2001 and build/a from 2002, so no clock granularity decides it.
    churn() {
        (
            cd "$st" && rm -rf build && mkdir build || exit 2
            touch -t 200101010000 src/*.cyr lib/*.cyr programs/*.cyr cyrius.cyml || exit 2
            MAKEFLAGS= MAKELEVEL= "$MAKE_BIN" -s -f "$1" build/a || exit 2
            touch -t 200201010000 build/a || exit 2
            MAKEFLAGS= MAKELEVEL= "$MAKE_BIN" -s -f "$1" build/b || exit 2
            MAKEFLAGS= MAKELEVEL= "$MAKE_BIN" -q -f "$1" build/a
            ch_rc=$?
            rm -rf build
            [ "$ch_rc" -eq 1 ] && echo "STALE: build/a"
            exit "$ch_rc"
        )
    }
    : > "$st/programs/smoke.cyr"   # PROGRAMS_BUILT_ELSEWHERE: needs no build/smoke rule
    prq() {   # prq NAME EXTRA_RULES
        {
            printf '%s\n' "$deps"
            printf 'build/%%.o: programs/%%.cyr $(PROG_DEPS)\n%s@true\n' "$tab"
            printf 'build/native_compute_store: build/native_compute_store.o\n%s@true\n' "$tab"
            printf '.PHONY: gate\ngate: build/native_compute_store src/a.cyr | build/native_compute_store\n'
            printf '%s@true\n%s' "$tab" "$2"
        } > "$st/$1"
    }
    prq prq-good.mk ''
    prq prq-dangling.mk "$(printf 'baseline: build/native_compute_store build/shader/cl_probe\n%s@true\n' "$tab")"
    prq prq-gone.mk "$(printf 'build/gone: build/gone.o\n%s@true\n' "$tab")"
    fail=0
    expect() {   # expect <0 pass|1 fail> <what> <cmd...>
        want=$1 what=$2; shift 2
        if "$@" > "$st/out" 2>&1; then got=0; else got=1; fi
        if [ "$got" -eq "$want" ]; then echo "  ok   $what"
        else echo "  FAIL $what (expected $([ "$want" -eq 0 ] && echo pass || echo failure))"
             sed 's/^/        | /' "$st/out"; fail=1; fi
    }
    expect 0 "program rules with PROG_DEPS pass" check_rules "$st" good.mk
    expect 1 "a program rule with src/*.cyr alone is caught" check_rules "$st" srconly.mk
    if grep -q 'FAIL build/native_compute_store: src 2 of 2, lib 0 of 1, cyrius.cyml NO' "$st/out" \
       && grep -qF 'Write each such rule as `build/X: programs/X.cyr $(PROG_DEPS)' "$st/out"; then
        echo "  ok   ... and named, with what it lacks and how to write it"
    else echo "  FAIL ... not named, or no remedy given"; fail=1; fi
    expect 1 "a program rule listing a git-dep bundle (lib/*.cyr whole) is caught" check_rules "$st" alllib.mk
    if grep -q 'FAIL build/native_compute_store lists the git-dep bundle(s) lib/gd.cyr,' "$st/out"; then
        echo "  ok   ... and named"
    else echo "  FAIL ... not named"; fail=1; fi
    expect 0 "a build that re-copies a git-dep bundle leaves the binaries built before it up to date" \
        churn churn-good.mk
    expect 1 "... where listing lib/*.cyr whole made each such build turn them stale" churn churn-all.mk
    if grep -q '^STALE: build/a$' "$st/out"; then
        echo "  ok   ... (make -q answered 1: it would rebuild build/a)"
    else echo "  FAIL ... failed for another reason"; fail=1; fi
    expect 1 "a scan that finds neither known rule fails" check_rules "$st" norules.mk
    rm -f "$st/lib/x.cyr" "$st/lib/gd.cyr"
    expect 0 "an empty lib/ (a fresh clone) still parses and passes" check_rules "$st" good.mk
    : > "$st/lib/x.cyr"; echo gd > "$st/lib/gd.cyr"
    expect 0 "make dist with distlib --all passes" check_dist "$st" good.mk
    expect 0 "make dist with distlib + distlib <profile> passes" check_dist "$st" perprofile.mk
    expect 1 "make dist with a bare distlib (the base bundle only) is caught" check_dist "$st" baredist.mk
    expect 0 "a test-all holding every needed gate passes" check_test_all "$st" good.mk
    expect 1 "a test-all without lint / fmt-check / vet is caught" check_test_all "$st" nolint.mk
    expect 0 "prerequisites that are files, targets or build/%.o of a program pass" \
        check_prereqs "$st" prq-good.mk
    expect 1 "a prerequisite no rule makes (gpu-baseline's cl_probe) is caught" \
        check_prereqs "$st" prq-dangling.mk
    if grep -q 'FAIL baseline needs build/shader/cl_probe' "$st/out"; then
        echo "  ok   ... and named, with the rule that needs it"
    else echo "  FAIL ... not named"; fail=1; fi
    expect 1 "a build/X.o whose programs/X.cyr is gone is caught" check_prereqs "$st" prq-gone.mk
    : > "$st/programs/dump_render_pm4.cyr"
    expect 1 "a program with no build/<name> rule (dump_render_pm4) is caught" \
        check_prereqs "$st" prq-good.mk
    if grep -q 'FAIL programs/dump_render_pm4.cyr has no build/dump_render_pm4 rule' "$st/out"; then
        echo "  ok   ... and named"
    else echo "  FAIL ... not named"; fail=1; fi
    rm -f "$st/programs/dump_render_pm4.cyr"
    [ $fail -eq 0 ] && echo "self-test: OK" || echo "self-test: FAILED"
    return $fail
}

if [ "${1:-}" = "--self-test" ]; then
    self_test
    exit $?
fi

mf=${1:-Makefile}
[ -f "$mf" ] || { echo "check-build-rules: no makefile '$mf'"; exit 2; }
root=$(cd "$(dirname "$mf")" && pwd)
mfb=$(basename "$mf")
bad=0
check_rules "$root" "$mfb" || bad=1
check_dist "$root" "$mfb" || bad=1
check_test_all "$root" "$mfb" || bad=1
check_prereqs "$root" "$mfb" || bad=1
if [ $bad -ne 0 ]; then
    echo "check-build-rules: FAILED — see the FAIL lines above"
    exit 1
fi
echo "check-build-rules: OK"
