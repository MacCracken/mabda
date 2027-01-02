#!/bin/sh
# check-doc-claims.sh [ROOT] — fail when a doc that describes the current tree repeats a claim
# the code has retired. Needs no compiler and no GPU; `make check-doc-claims` (CI's docs job and
# test-all) runs it, after its --self-test.
#
# Usage: scripts/check-doc-claims.sh [ROOT]      (default: the repo this script is in)
#        scripts/check-doc-claims.sh --self-test  (plants each case in a throwaway tree)
#
# Scanned: CLAUDE.md, README.md, SECURITY.md, CONTRIBUTING.md, docs/guides/*.md,
# docs/architecture/*.md, docs/stdlib-integration.md, the example consumer's README.md and
# cyrius.cyml; the two living docs under docs/development/, roadmap.md and the toolchain
# cheat-sheet CLAUDE.md sends agents to (2026-04-30-toolchain-issues.md); and src/*.cyr, whose
# comments ship in dist/mabda.cyr, the bundle consumers read. History keeps its words:
# CHANGELOG.md, docs/audit/, docs/archive/, docs/proposals/, docs/adr/ and the issue files under
# docs/development/ are not scanned. Neither are tests/ and programs/, whose 112-byte context
# mocks and JPEG fixtures are code that says what it does, nor dist/, which is built from src/
# and diff-gated. Until 4.5.3 src/ and docs/development/ went unscanned, so the cheat-sheet still
# taught a 112-byte test context and src/ comments still called MABDA_BACKEND_KIND compile-time.
#
# Each RETIRED row is `<extended regex> :: <why it is false now>`. A row goes in when a release
# corrects a claim that agents and consumers kept following; the 4.5.3 audit found the first
# eleven still in the docs after the code had changed. The others were true until 4.6.0.
#
# Also checked: every ```cyrius block in the markdown that defines `fn mabda_main` (a wgpu-path
# consumer, linked with the C launcher) includes lib/thread_local.cyr. The launcher's main()
# calls thread_local_use_foreign_tls() (deps/wgpu_main.c), which only that module defines and
# nothing on the Cyrius side calls, so a snippet without the include compiles clean and fails at
# the gcc link. The example consumer gained it in 4.1.3 (`make example-link` gates it);
# README.md's Quick Start and docs/guides/usage.md went without it until 4.5.3.
set -u

RETIRED='Errors never abort :: wgpu-native v29 still aborts on a lost device and on an error it raises at submit
nothing aborts the host :: wgpu-native v29 still aborts on a lost device and on an error it raises at submit
(is|are) byte-polymorphic :: native AMD refuses gpu_shader_module_create bytes (SHMOD_ERR_SRC_KIND); see src/compute.cyr
native reads (as pre-compiled )?GFX9 :: native AMD takes compute SPIR-V only; see src/compute.cyr
var ctx\[112\] :: a test GpuContext needs GPU_CONTEXT_SIZE bytes (src/context.cyr)
baseline[- ]JPEG :: chitra 1.4 decodes progressive JPEG too
-D *MABDA_BACKEND_KIND :: cyrius -D defines an #ifdef flag, never a var: the context constructor picks the backend
(compile|build)[- ]time[^.]*MABDA_BACKEND_KIND :: a runtime var (src/backend.cyr) only gpu_context_from_preinit reads
MABDA_BACKEND_KIND[^.]*(compile|build)[- ]time :: a runtime var (src/backend.cyr) only gpu_context_from_preinit reads
MABDA_BACKEND_KIND[^.]*src/lib\.cyr :: it is defined in src/backend.cyr, a runtime var
epitch = w ?- ?1 for LINEAR :: native AMD pads the rows of a linear surface to 256 bytes (native_linear_pitch_bytes, 4.5.3 #290)
mabda has no (3D|texture$)|mabda does not load .a volume :: wgpu has 3D textures since 4.6.0 (gpu_texture_create_3d), and files with one load
mipped array needs a mip count|(mabda|wgpu).?s? (2D )?arrays? (has|have) (only )?one level :: gpu_texture_create_2d_array_mipped (4.6.0, wgpu); only native AMD arrays have one level
compressed copies are not taken :: gpu_texture_copy_rect takes compressed formats in whole blocks (4.6.0, wgpu)
writes? record(s)? no reason|own level, layer or size check :: every refused texture write records its reason since 4.6.0
call it from one thread at a time|block search keeps its state in module globals :: any number of threads may encode blocks since 4.6.0 (src/texture_bc7.cyr)
gfx9-compiler-open-limits|GFX9 compiler.?s open limits :: that tracker was closed in 4.6.0; what is still refused: docs/development/issues/2027-01-01-what-the-native-compilers-still-refuse.md'

if [ "${1:-}" = "--self-test" ]; then
    self=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
    st=$(mktemp -d "${TMPDIR:-/tmp}/mabda-docclaims-self-XXXXXX") || exit 2
    trap 'rm -rf "$st"' EXIT
    fail=0
    t="$st/t"
    fresh() {   # a tree whose one doc is clean
        rm -rf "$t"
        mkdir -p "$t/src" "$t/docs/guides" "$t/docs/development/issues" "$t/tests/tcyr" "$t/programs"
        printf '# mabda\n\nNothing retired here.\n' > "$t/README.md"
    }
    expect() {   # expect <0 pass|1 fail> <what> [<regex the output must hold>]
        if sh "$self" "$t" > "$st/out" 2>&1; then got=0; else got=1; fi
        if [ "$got" -ne "$1" ] || { [ -n "${3:-}" ] && ! grep -qE -- "$3" "$st/out"; }; then
            echo "  FAIL $2 (exit $got, want $1${3:+, output must hold /$3/})"
            sed 's/^/        | /' "$st/out"
            fail=1
        else
            echo "  ok   $2"
        fi
    }
    fresh
    expect 0 "a clean tree passes"
    fresh
    printf '# NVIDIA (v4.0): compile-time MABDA_BACKEND_KIND==NVIDIA routes here\n' > "$t/src/context.cyr"
    expect 1 "a retired claim in a src/*.cyr comment is caught (it ships in dist/)" '	src/context\.cyr:1:'
    fresh
    printf '# Step 4e: branches on MABDA_BACKEND_KIND (set in src/lib.cyr).\n' > "$t/src/context.cyr"
    expect 1 "... and so is MABDA_BACKEND_KIND said to live in src/lib.cyr" '	src/context\.cyr:1:'
    fresh
    printf '# uses (wgpu reads WGSL bytes, native reads GFX9 ISA).\n' > "$t/src/render_graph.cyr"
    expect 1 "... and native said to read GFX9 ISA" '	src/render_graph\.cyr:1:'
    fresh
    printf -- '- mabda'"'"'s pattern: `var ctx[112]; memset(&ctx, 0, 112);`\n' \
        > "$t/docs/development/2026-04-30-toolchain-issues.md"
    expect 1 "a retired claim in the toolchain cheat-sheet is caught" '2026-04-30-toolchain-issues\.md:1:'
    fresh
    printf 'v5.0: decode baseline JPEG only.\n' > "$t/docs/development/roadmap.md"
    expect 1 "... and in the roadmap" 'roadmap\.md:1:'
    fresh
    printf 'A cloud is a stack of pictures, for mabda has no 3D textures.\n' > "$t/docs/guides/usage.md"
    expect 1 "a claim that 4.6.0 retired is caught in a guide" '	docs/guides/usage\.md:1:'
    fresh
    printf "# More than one level is wgpu's: native AMD's arrays have one level.\n" > "$t/src/texture.cyr"
    expect 0 "... and what still holds for native AMD passes"
    fresh
    printf 'fn t() { var ctx[112]; memset(&ctx, 0, 112); }\n' > "$t/tests/tcyr/x.tcyr"
    printf 'fn t() { var ctx[112]; }\n' > "$t/programs/x.cyr"
    printf 'Found: `var ctx[112]` in a test.\n' > "$t/docs/development/issues/2026-01-01-x.md"
    printf 'Errors never abort (3.x wording).\n' > "$t/CHANGELOG.md"
    expect 0 "tests/, programs/, the issue files and CHANGELOG.md are not scanned"
    fresh
    printf '```cyrius\nfn mabda_main(fn_table, preinit) {\n    return 0;\n}\n```\n' > "$t/docs/guides/x.md"
    expect 1 "a mabda_main snippet without lib/thread_local.cyr is caught" 'docs/guides/x\.md:1'
    fresh
    printf '```cyrius\ninclude "lib/thread_local.cyr"\nfn mabda_main(fn_table, preinit) {\n}\n```\n' \
        > "$t/docs/guides/x.md"
    expect 0 "... and one with it passes"
    fresh
    printf '# ```cyrius\n# fn mabda_main(fn_table, preinit) {\n# ```\n' > "$t/src/x.cyr"
    expect 0 "the snippet check reads markdown only, not src/*.cyr"
    [ $fail -eq 0 ] && echo "self-test: OK" || echo "self-test: FAILED"
    exit $fail
fi

root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$root" || exit 2

docs=""
for f in CLAUDE.md README.md SECURITY.md CONTRIBUTING.md docs/guides/*.md docs/architecture/*.md \
         docs/stdlib-integration.md examples/stdlib-consumer/README.md examples/stdlib-consumer/cyrius.cyml \
         docs/development/roadmap.md docs/development/2026-04-30-toolchain-issues.md; do
    [ -f "$f" ] && docs="$docs $f"
done
[ -n "$docs" ] || { echo "check-doc-claims: no docs found under $root"; exit 2; }
srcs=""
nsrc=0
for f in src/*.cyr; do
    [ -f "$f" ] && { srcs="$srcs $f"; nsrc=$((nsrc + 1)); }
done
ndocs=$(printf '%s\n' $docs | grep -c .)

bad=0
rows=0
tab=$(printf '\t')
while IFS= read -r row; do
    [ -n "$row" ] || continue
    rows=$((rows + 1))
    pat=${row%% :: *}
    why=${row#* :: }
    # shellcheck disable=SC2086  # $docs and $srcs are lists of plain paths
    hits=$(grep -nE -- "$pat" $docs $srcs 2>/dev/null)
    if [ -n "$hits" ]; then
        echo "check-doc-claims: retired claim /$pat/ — $why:"
        printf '%s\n' "$hits" | sed "s/^/$tab/"
        bad=1
    fi
done <<EOF
$RETIRED
EOF

# The launcher snippets: one `ok FILE:LINE` or `bad FILE:LINE` per ```cyrius block (LINE = its
# opening fence) that defines mabda_main. Any other fenced block is skipped whole.
# shellcheck disable=SC2086  # $docs is a list of plain paths
launch=$(awk '
    FNR == 1 { st = 0 }
    /^[ \t]*```/ {
        if (st == 0) {
            if ($0 ~ /^[ \t]*```cyrius[ \t]*$/) { st = 1; at = FNR; m = 0; tl = 0 } else { st = 2 }
        } else {
            if (st == 1 && m) { print (tl ? "ok " : "bad ") FILENAME ":" at }
            st = 0
        }
        next
    }
    st == 1 && /fn[ \t]+mabda_main[ \t]*\(/ { m = 1 }
    st == 1 && /^[ \t]*include[ \t]+"lib\/thread_local\.cyr"/ { tl = 1 }
' $docs)
nolaunch=$(printf '%s\n' "$launch" | sed -n 's/^bad //p')
if [ -n "$nolaunch" ]; then
    echo "check-doc-claims: a \`fn mabda_main\` snippet without include \"lib/thread_local.cyr\" — the C"
    echo "  launcher calls thread_local_use_foreign_tls(), so it fails at the gcc link (block at):"
    printf '%s\n' "$nolaunch" | sed "s/^/$tab/"
    bad=1
fi
nblocks=$(printf '%s\n' "$launch" | grep -c '^ok ')

if [ $bad -ne 0 ]; then
    echo "check-doc-claims: FAILED — reword the lines above (history files are not scanned)"
    exit 1
fi
echo "check-doc-claims: OK — $rows retired claims, none in $ndocs docs or $nsrc src/*.cyr files;" \
     "$nblocks mabda_main snippet(s), each including lib/thread_local.cyr"
