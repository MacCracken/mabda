#!/bin/sh
# check-bundles.sh [--self-test] — every bundle of dist/ works for somebody who has only that bundle.
# Run from the root of the repository, after `make dist`; `make check-bundles` (test-all, CI) does.
# The compiler is $CYRIUS (default: cyrius). Needs lib/ (`cyrius deps`), no GPU and no network.
#
# 1. ALONE. A program of one line, the include of the bundle, compiles without a warning, for each
#    bundle that cyrius.cyml declares ([lib] and every [lib.<name>]). It is built with --no-deps, so
#    only the bundle's own "# Requires" block brings the stdlib. Through 4.5.8 dist/mabda-wlclient.cyr
#    named no leaf at all: `cyrius distlib` checked it beside samvada, which mabda's own default
#    features resolve and which brings alloc, syscalls, string and fnptr. A consumer has no samvada
#    (it is optional), so `make dist` runs with --no-default-features since 4.6.0.
# 2. BLOCKS. tests/bundles/blocks_alone.cyr, a program on dist/mabda-blocks.cyr and nothing else,
#    compiles for Linux and for Windows without a warning (the whole of mabda warns on Windows), and
#    the Linux one compresses and reads back a picture in each of the five formats. The Windows one
#    is not run here, and the output says so.
# 3. BOTH. A program whose libraries want mabda in two sizes, one dist/mabda.cyr and one
#    dist/mabda-blocks.cyr, names the whole one itself. It then gets that one alone, and builds
#    without a duplicate definition.
# 4. NOTICES. A bundle with a table, a rule or a sequence that somebody else wrote holds that one's notice,
#    whole, above it and in the same module: who takes a bundle alone never sees the LICENSE-* files beside it.
# `--self-test` runs 1, 2 and 4 on throwaway trees, good and bad.
set -u

CYRIUS=${CYRIUS:-cyrius}

# bundles ROOT -> the names of dist/<name>.cyr that ROOT/cyrius.cyml declares.
bundles() {
    sed -n 's/^\[lib\]$/mabda/p; s/^\[lib\.\([A-Za-z0-9_-]*\)\]$/mabda-\1/p' "$1/cyrius.cyml"
}

# compile ROOT SOURCE OUTPUT [FLAG] -> 0 when it compiles and nothing is warned of.
compile() {
    c_out=$(cd "$1" && $CYRIUS build --no-deps ${4:-} "$2" "$3" 2>&1)
    c_rc=$?
    c_bad=$(printf '%s\n' "$c_out" | grep -aE 'warning|error' | head -5)
    if [ "$c_rc" -ne 0 ] || [ -n "$c_bad" ]; then
        echo "  FAIL $2 ${4:-} (exit $c_rc):"
        printf '%s\n' "${c_bad:-$(printf '%s\n' "$c_out" | tail -3)}" | cut -c1-200 | sed 's/^/        | /'
        return 1
    fi
    return 0
}

check_alone() {
    a_bad=0
    a_n=0
    mkdir -p "$1/build/bundles" || return 1
    for b in $(bundles "$1"); do
        a_n=$((a_n + 1))
        if [ ! -f "$1/dist/$b.cyr" ]; then
            echo "  FAIL dist/$b.cyr is not there: run \`make dist\`"; a_bad=1; continue
        fi
        printf 'include "dist/%s.cyr"\nvar r = 0;\n' "$b" > "$1/build/bundles/$b.cyr"
        if compile "$1" "build/bundles/$b.cyr" "build/bundles/$b"; then
            echo "  ok   dist/$b.cyr compiles alone, without a warning"
        else
            a_bad=1
        fi
    done
    [ "$a_n" -gt 0 ] || { echo "  FAIL cyrius.cyml declares no bundle"; return 1; }
    return $a_bad
}

check_blocks() {
    src=tests/bundles/blocks_alone.cyr
    mkdir -p "$1/build/bundles" || return 1
    compile "$1" $src build/bundles/blocks_alone || return 1
    (cd "$1" && ./build/bundles/blocks_alone)
    b_rc=$?
    if [ "$b_rc" -ne 0 ]; then echo "  FAIL $src ended with $b_rc (its head says what that means)"; return 1; fi
    compile "$1" $src build/bundles/blocks_alone.exe --win || return 1
    if [ "$(head -c 2 "$1/build/bundles/blocks_alone.exe")" != MZ ]; then
        echo "  FAIL build/bundles/blocks_alone.exe is no Windows program"; return 1
    fi
    echo "  ok   a program on dist/mabda-blocks.cyr alone runs here, and builds for Windows (not run)"
    return 0
}

# A library `rend` that wants the whole of mabda, a library `comp` that wants its compressors, and a
# game with both.
check_both() {
    d="$1/build/bundles/both"
    mkdir -p "$d/game/src" "$d/rend/dist" "$d/comp/dist" || return 1
    pin=$(sed -n 's/^cyrius = .*/&/p' "$1/cyrius.cyml" | head -1)
    for p in game rend comp; do
        printf '[package]\nname = "%s"\nversion = "1.0.0"\nlanguage = "cyrius"\n%s\n' $p "$pin" > "$d/$p/cyrius.cyml"
        printf '\n[deps]\nstdlib = ["syscalls", "alloc", "string"]\n' >> "$d/$p/cyrius.cyml"
    done
    whole='\n[deps.mabda]\npath = "../../../.."\nmodules = ["dist/mabda.cyr"]\n'
    printf "$whole" >> "$d/game/cyrius.cyml"
    printf "$whole" >> "$d/rend/cyrius.cyml"
    printf '\n[deps.mabda]\npath = "../../../.."\nmodules = ["dist/mabda-blocks.cyr"]\n' >> "$d/comp/cyrius.cyml"
    for p in comp rend; do
        printf '\n[deps.%s]\npath = "../%s"\nmodules = ["dist/%s.cyr"]\n' $p $p $p >> "$d/game/cyrius.cyml"
    done
    echo 'fn rend_go(): i64 { return gpu_texture_width(0, 0); }' > "$d/rend/dist/rend.cyr"
    echo 'fn comp_go(a, b): i64 { return mabda_bc1_encode(a, 64, 4, 4, 16, b, 8); }' > "$d/comp/dist/comp.cyr"
    printf '%s\n' 'fn main(): i64 {' '    var a[64];' '    var b[8];' '    memset(&a, 200, 64);' \
        '    return comp_go(&a, &b) + rend_go();' '}' 'var r = main();' > "$d/game/src/main.cyr"
    rm -rf "$d/game/lib" "$d/game/cyrius.lock"
    o=$(cd "$d/game" && $CYRIUS build src/main.cyr game 2>&1)
    o_rc=$?
    if [ "$o_rc" -ne 0 ] || printf '%s\n' "$o" | grep -qa 'duplicate\|undefined'; then
        echo "  FAIL a program whose libraries want both bundles (exit $o_rc):"
        printf '%s\n' "$o" | grep -aE 'warning|error' | head -5 | cut -c1-200 | sed 's/^/        | /'
        return 1
    fi
    (cd "$d/game" && ./game)
    o_rc=$?
    if [ "$o_rc" -ne 8 ] || [ -e "$d/game/lib/mabda-blocks.cyr" ]; then
        echo "  FAIL that program gave $o_rc for 8, or has both bundles in its lib/"; return 1
    fi
    echo "  ok   a program whose libraries want both bundles has the whole one, once"
    return 0
}

# The function at a table, a rule or a sequence | the line that names the owner | the file with the notice, in the root.
NOTICES='_bc7_init|Copyright (c) Microsoft Corporation.|LICENSE-DIRECTXTEX
_native_block256_2d|Copyright (C) 2007-2026 Advanced Micro Devices, Inc. All rights reserved.|LICENSE-MESA
native_sdma_build_copy_tiled|Copyright 2025 Valve Corporation|LICENSE-MESA
native_gfx9_vs_late_alloc_derive|Copyright 2012 Advanced Micro Devices, Inc.|LICENSE-MESA
native_gfx9_compute_topo_derive|Copyright © 2017 Advanced Micro Devices, Inc.|LICENSE-MESA
_s75_raw|Copyright © 2025 Red Hat.|LICENSE-MESA
native_nv_bl_block_h_log2|Copyright © 2024 Collabora, Ltd.|LICENSE-MESA
native_nv_qmd_set_shared|Copyright © 2024 Collabora, Ltd.|LICENSE-MESA
_udiv_core|Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.|LICENSE-LLVM
_spirv_lower_fdiv|Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.|LICENSE-LLVM
_spirv_lower_fsqrt_f64|Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.|LICENSE-LLVM'

# notice BUNDLE FUNCTION OWNER LICENSE -> 0 the notice is there, 1 it is not, 3 no such function. The words are
# LICENSE's from "Permission is hereby granted" or the title "Apache License" to the end, each on its own line.
notice() {
    awk -v fn="fn $2(" -v who="$3" '
        FNR == NR { if (/^Permission is hereby granted/ || /^ *Apache License$/) on = 1
                    if (on) want[++k] = $0
                    next }
        /^# --- .* ---$/ { line = 0; seen = 0; got = 0 }
        index($0, fn) == 1 { found = 1; if (got) { good = 1 }; exit }
        {
            t = $0
            if (sub(/^# ?/, "", t)) {
                if (t == who) { seen = 1; line = 0 }
                if (seen && line < k) { line = (t == want[line + 1]) ? line + 1 : (t == want[1]) }
                if (seen && line == k) got = 1
            } else { seen = 0; line = 0 }
        }
        END { if (k < 15) exit 2; if (!found) exit 3; exit !good }' "$4" "$1"
}

check_notices() {
    n_bad=0
    n_n=0
    for b in $(bundles "$1"); do
        [ -f "$1/dist/$b.cyr" ] || { echo "  FAIL dist/$b.cyr is not there: run \`make dist\`"; n_bad=1; continue; }
        while IFS='|' read -r fn who lic; do
            notice "$1/dist/$b.cyr" "$fn" "$who" "$1/$lic"
            case $? in
                0) n_n=$((n_n + 1)) ;;
                3) ;;
                *) echo "  FAIL dist/$b.cyr has $fn without \"$who\" and the words of $lic above it"; n_bad=1 ;;
            esac
        done <<LIST
$NOTICES
LIST
    done
    # the core has all eleven places and the small bundle one: a name that changed would pass unseen
    if [ "$n_bad" -eq 0 ] && [ "$n_n" -lt "${2:-12}" ]; then
        echo "  FAIL only $n_n places of others were found in the bundles, of ${2:-12}"; n_bad=1
    fi
    [ "$n_bad" -ne 0 ] || echo "  ok   the notices of others stand where their work is, $n_n in all bundles"
    return $n_bad
}

if [ "${1:-}" = --self-test ]; then
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/mabda-bundles-XXXXXX") || exit 2
    trap 'rm -rf "$tmp"' EXIT
    st_bad=0
    st_n=0
    # tree NAME: a tree with lib/ and one bundle, dist/mabda-blocks.cyr, as it is here
    tree() {
        mkdir -p "$tmp/$1/dist" "$tmp/$1/tests/bundles" || exit 2
        cp -R lib "$tmp/$1/lib" && cp dist/mabda-blocks.cyr "$tmp/$1/dist/" || exit 2
        cp tests/bundles/blocks_alone.cyr "$tmp/$1/tests/bundles/" && cp LICENSE-* "$tmp/$1/" || exit 2
        { grep '^cyrius = ' cyrius.cyml | sed '1i [package]\nname = "mabda"\nversion = "1.0.0"\nlanguage = "cyrius"'
          printf '[lib.blocks]\nmodules = []\n'; } > "$tmp/$1/cyrius.cyml"
    }
    # case NAME CHECK WANT TEXT: CHECK on tree NAME answers WANT (0 or 1) and prints TEXT
    case_of() {
        st_n=$((st_n + 1))
        st_out=$($2 "$tmp/$1" 2>&1)
        st_rc=$?
        if [ "$st_rc" -ne "$3" ] || ! printf '%s\n' "$st_out" | grep -qF "$4"; then
            echo "  FAIL self-test $1: $2 gave $st_rc, want $3 with \"$4\""; printf '%s\n' "$st_out" | sed 's/^/        | /'
            st_bad=1
        fi
    }
    tree good
    case_of good check_alone 0 "dist/mabda-blocks.cyr compiles alone"
    case_of good check_blocks 0 "runs here"
    tree missing
    rm "$tmp/missing/dist/mabda-blocks.cyr"
    case_of missing check_alone 1 "run \`make dist\`"
    tree short      # a bundle that does not name what it needs
    sed -i '/^include "lib\//d' "$tmp/short/dist/mabda-blocks.cyr"
    case_of short check_alone 1 "undefined"
    tree open       # a bundle with a call that it does not hold
    echo 'fn gpu_open_end(t): i64 { return gpu_texture_release(t); }' >> "$tmp/open/dist/mabda-blocks.cyr"
    case_of open check_alone 1 "gpu_texture_release"
    tree wrong      # a decoder that gives something else
    sed -i 's/^fn _bcn_third(a, b): i64 {.*/fn _bcn_third(a, b): i64 { return 0; }/' "$tmp/wrong/dist/mabda-blocks.cyr"
    case_of wrong check_blocks 1 "ended with"
    one_notice() { check_notices "$1" 1; }
    case_of good one_notice 0 "1 in all bundles"
    for cut in '/^# Copyright (c) Microsoft/d' '/^# copies or substantial portions/d' '/^# Permission is hereby/,/^# SOFTWARE$/d'; do
        tree quiet      # a bundle whose notice lost its first line, one in the middle, or all but the first
        sed -i "$cut" "$tmp/quiet/dist/mabda-blocks.cyr"
        case_of quiet one_notice 1 "has _bc7_init without"
    done
    tree renamed    # the table under another name: not found is not clean
    sed -i 's/_bc7_init/_bc7_start/g' "$tmp/renamed/dist/mabda-blocks.cyr"
    case_of renamed one_notice 1 "only 0 places"
    tree apache     # a license of another kind, whole and without its last part
    sed -n '/^# LLVM.s notice, for/,/^fn _udiv_core(/p' src/spirv_lower.cyr >> "$tmp/apache/dist/mabda-blocks.cyr"
    case_of apache one_notice 0 "2 in all bundles"
    sed -i '/^# ---- LLVM Exceptions/,/^# Software[.]$/d' "$tmp/apache/dist/mabda-blocks.cyr"
    case_of apache one_notice 1 "has _udiv_core without"
    [ $st_bad -eq 0 ] || { echo "check-bundles --self-test: FAILED"; exit 1; }
    echo "check-bundles --self-test: OK ($st_n cases)"
    exit 0
fi

bad=0
check_alone . || bad=1
check_blocks . || bad=1
check_both . || bad=1
check_notices . || bad=1
[ $bad -eq 0 ] || { echo "check-bundles: FAILED"; exit 1; }
echo "check-bundles: OK"
