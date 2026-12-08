#!/bin/sh
# check-lib-wiring-guard.sh [MAKEFILE] — the regression gate for the Makefile's check-lib-wiring
# guard (CLAUDE.md "Dependency wiring": lib/ is a real directory of real copies made by `cyrius
# deps`, never a symlink and never holding one, because a write to lib/<x>.cyr through a link
# lands in the tree the link points at, such as a cyrius checkout). Runs `make check-lib-wiring`
# from MAKEFILE (default: ./Makefile) in throwaway project trees and checks each answer. The make
# under test is $MAKE (default: make). Needs no compiler and no GPU; `make check-lib-wiring-guard`
# (test-all, CI's recipe self-tests) runs it.
#
#   must pass:             a lib/ of real files (one a directory down); no lib/ at all (a fresh
#                          clone, before `cyrius deps`)
#   must fail, naming it:  lib/ itself a symlink; a symlinked file in lib/; a dangling link; a
#                          symlinked file a directory down; a symlinked subdirectory
#
# Until 4.5.3 the guard tested lib/ itself only, so it passed the last four. `cyrius deps` does
# not stop them either when a link's bytes equal the pin's snapshot: its identical-content skip
# runs before its symlink check.
set -u

mk=${1:-Makefile}
case $mk in /*) ;; *) mk="$(pwd)/$mk" ;; esac
[ -f "$mk" ] || { echo "check-lib-wiring-guard: no makefile at $mk"; exit 2; }
make_bin=${MAKE:-make}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/mabda-libwiring-XXXXXX") || exit 2
trap 'rm -rf "$tmp"' EXIT

# The real files each tree's lib/ copies, and the links point at.
src="$tmp/src"
mkdir -p "$src/sub" && echo a > "$src/a.cyr" && echo b > "$src/sub/b.cyr" || exit 2

# _tree NAME [nolib]: a throwaway project tree, with a copy of $src as its lib/ unless nolib.
# It holds an empty cyrius.cyml because the Makefile reads one when it is parsed.
_tree() {
    mkdir -p "$tmp/$1" && : > "$tmp/$1/cyrius.cyml" || exit 2
    [ "${2:-}" = nolib ] || cp -R "$src" "$tmp/$1/lib" || exit 2
}
_tree real
_tree none nolib
_tree dir nolib
ln -s "$src" "$tmp/dir/lib" || exit 2
_tree file
rm "$tmp/file/lib/a.cyr" && ln -s "$src/a.cyr" "$tmp/file/lib/a.cyr" || exit 2
_tree dangling
ln -s "$tmp/nowhere.cyr" "$tmp/dangling/lib/zz.cyr" || exit 2
_tree deep
rm "$tmp/deep/lib/sub/b.cyr" && ln -s "$src/sub/b.cyr" "$tmp/deep/lib/sub/b.cyr" || exit 2
_tree subdir
rm -r "$tmp/subdir/lib/sub" && ln -s "$src/sub" "$tmp/subdir/lib/sub" || exit 2

bad=0
n=0
# _case NAME WANT-EXIT [TEXT]: run the guard in tree NAME. WANT-EXIT 0: it must exit 0 and print
# no ERROR line. 1: it must exit non-zero and print TEXT.
_case() {
    n=$((n + 1))
    out=$("$make_bin" --no-print-directory -s -C "$tmp/$1" -f "$mk" check-lib-wiring 2>&1)
    rc=$?
    why=""
    if [ "$2" -eq 0 ]; then
        [ "$rc" -eq 0 ] || why="exit $rc, want 0"
        if printf '%s\n' "$out" | grep -q 'ERROR'; then why="${why:+$why; }printed an ERROR"; fi
    else
        [ "$rc" -ne 0 ] || why="exit 0, want a failure"
        printf '%s\n' "$out" | grep -qF "$3" || why="${why:+$why; }no \"$3\" line"
    fi
    if [ -n "$why" ]; then
        echo "  FAIL $1: $why"
        printf '%s\n' "$out" | sed 's/^/        | /'
        bad=1
    else
        echo "  ok   $1"
    fi
}
_case real     0
_case none     0
_case dir      1 'ERROR: lib/ is a symlink'
_case file     1 'ERROR: lib/a.cyr is a symlink'
_case dangling 1 'ERROR: lib/zz.cyr is a symlink'
_case deep     1 'ERROR: lib/sub/b.cyr is a symlink'
_case subdir   1 'ERROR: lib/sub is a symlink'

# The guard only reads: every link target is as it was.
if [ "$(cat "$src/a.cyr")" != a ] || [ "$(cat "$src/sub/b.cyr")" != b ]; then
    echo "  FAIL the guard changed a file a link points at"
    bad=1
fi

if [ $bad -ne 0 ]; then
    echo "check-lib-wiring-guard: FAILED"
    exit 1
fi
echo "check-lib-wiring-guard: OK, $n trees (a real lib/ and no lib/ pass; lib/ a symlink, and a" \
     "symlinked file, dangling link, nested file or subdirectory inside it, fail and are named)"
