#!/usr/bin/env bash
# Verify version consistency: VERSION against cyrius.cyml, CHANGELOG.md, README.md and the
# version strings consumers copy. `version = "${file:VERSION}"` in the manifest means VERSION is
# the single source of truth — the checks below enforce that everything quoting it agrees:
#   - CHANGELOG.md has a `## [X.Y.Z]` header (the dots matched literally);
#   - README.md's `Version:` line, and its file tree's `VERSION` line when it has one;
#   - the `tag = "..."` of the `[deps.mabda]` block in examples/stdlib-consumer/cyrius.cyml,
#     docs/stdlib-integration.md, docs/guides/usage.md and docs/guides/integration.md (only that
#     block: the chitra / samvada tags beside it are other packages'); a file whose block has no
#     tag fails too, so a reformatted file cannot turn the check off;
#   - every docs/guides/*.md stamp "Written against mabda X / Cyrius ..." or "still applicable
#     through X".
# Until 4.5.3 only the first two were checked, and the consumer tags lagged VERSION at several
# cuts (4.0.2-4.0.3, 4.1.1-4.1.2, 4.3.1, 4.5.1): a consumer copying them resolved the previous
# release.
#
# Usage: scripts/version-check.sh [ROOT]      (default: the repo this script is in)
#        scripts/version-check.sh --self-test (plants each drift in a throwaway tree)
# `make version-check` runs the self-test, then the check; `make test-all` and CI's
# Documentation job run that target.

set -euo pipefail

TAG_FILES="examples/stdlib-consumer/cyrius.cyml docs/stdlib-integration.md docs/guides/usage.md
docs/guides/integration.md"

# The tag of the [deps.mabda] block in $1 (a cyml file, or markdown holding a ```cyml block),
# or nothing. The block ends at the next [section] header, commented or not.
mabda_tag() {
    awk '/^[[:space:]]*\[deps\.mabda\]/ { m = 1; next }
         /^[[:space:]#]*\[/ { m = 0 }
         m && /^[[:space:]]*tag[[:space:]]*=[[:space:]]*"/ {
             sub(/^[[:space:]]*tag[[:space:]]*=[[:space:]]*"/, ""); sub(/".*$/, ""); print; exit }' "$1"
}

# check ROOT -> 0 when every version string under ROOT agrees with ROOT/VERSION.
check() {
    cd "$1"
    local file_version
    file_version=$(tr -d '[:space:]' < VERSION)
    local fail=0
    local checked="VERSION, CHANGELOG.md"

    # Allow the manifest to either inline the version or template it from VERSION.
    # The manifest's `version = "${file:VERSION}"` form is valid — so we only
    # diff when the manifest has a literal version string.
    if grep -qE '^version = "[0-9]' cyrius.cyml; then
        local manifest_version
        manifest_version=$(grep -E '^version = "' cyrius.cyml | head -1 | sed -E 's/version = "([^"]*)"/\1/')
        if [ "$file_version" != "$manifest_version" ]; then
            echo "  FAIL: VERSION ($file_version) != cyrius.cyml ($manifest_version)"
            fail=1
        fi
        checked="$checked, cyrius.cyml"
    fi

    # The dots are literal: an unescaped `.` let "## [4x5y3]" pass for 4.5.3.
    if ! grep -q "^## \[${file_version//./\\.}\]" CHANGELOG.md; then
        echo "  FAIL: version $file_version missing from CHANGELOG.md (no '## [$file_version]' header)"
        fail=1
    fi

    if [ -f README.md ] && grep -q "^Version:" README.md; then
        local readme_version tree_version
        readme_version=$(grep '^Version:' README.md | head -1 | awk '{print $2}')
        if [ "$readme_version" != "$file_version" ]; then
            echo "  FAIL: README.md Version ($readme_version) != VERSION ($file_version)"
            fail=1
        fi
        # The file tree's `├── VERSION   X.Y.Z` line, when the README has one.
        tree_version=$(awk '$2 == "VERSION" && $1 ~ /──$/ { print $3; exit }' README.md)
        if [ -n "$tree_version" ] && [ "$tree_version" != "$file_version" ]; then
            echo "  FAIL: README.md file tree VERSION ($tree_version) != VERSION ($file_version)"
            fail=1
        fi
        checked="$checked, README.md"
    fi

    local f t
    for f in $TAG_FILES; do
        if [ ! -f "$f" ]; then
            echo "  FAIL: $f is missing (it carries the [deps.mabda] tag consumers copy)"
            fail=1
            continue
        fi
        t=$(mabda_tag "$f")
        if [ -z "$t" ]; then
            echo "  FAIL: $f has no tag = \"...\" in its [deps.mabda] block"
            fail=1
        elif [ "$t" != "$file_version" ]; then
            echo "  FAIL: $f [deps.mabda] tag ($t) != VERSION ($file_version)"
            fail=1
        fi
    done
    checked="$checked, the [deps.mabda] tags"

    local stamps line v
    for f in docs/guides/*.md; do
        [ -f "$f" ] || continue
        stamps=$(grep -nE 'Written against mabda [^ ]+ /|still applicable through [0-9]' "$f" || true)
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            v=$(printf '%s\n' "$line" | sed -nE 's/.*Written against mabda ([^ ]+) \/.*/\1/p')
            [ -n "$v" ] || v=$(printf '%s\n' "$line" \
                | sed -nE 's/.*still applicable through ([0-9][^ ;,)]*[0-9a-z]).*/\1/p')
            if [ "$v" != "$file_version" ]; then
                echo "  FAIL: $f:${line%%:*} names mabda ${v:-?}, not VERSION ($file_version)"
                fail=1
            fi
        done <<< "$stamps"
    done
    checked="$checked, the guides' stamps"

    if [ $fail -eq 0 ]; then
        # Name only what was actually compared. The manifest is checked ONLY when it
        # inlines a literal version; with the templated `version = "${file:VERSION}"`
        # form there is nothing to diff, and claiming otherwise overstates the gate.
        echo "  OK: version $file_version consistent across $checked"
    fi
    return $fail
}

ST=""
self_test() {
    ST=$(mktemp -d "${TMPDIR:-/tmp}/mabda-versioncheck-XXXXXX") || exit 2
    trap 'rm -rf "$ST"' EXIT
    local v=9.8.7 bad=0
    # subst FILE SED_SCRIPT: edit FILE in place (no `sed -i`, which BSD sed spells differently).
    subst() { sed "$2" "$1" > "$1.tmp" && mv "$1.tmp" "$1"; }
    # make_tree DIR: a tree where every string agrees with VERSION $v, with the chitra / samvada
    # tags (other packages) beside the mabda one, as in the real files.
    make_tree() {
        local d=$1 f
        mkdir -p "$d/examples/stdlib-consumer" "$d/docs/guides"
        echo "$v" > "$d/VERSION"
        printf '[package]\nversion = "${file:VERSION}"\n' > "$d/cyrius.cyml"
        printf '# Changelog\n\n## [%s] — unreleased\n\n## [9.8.6] — 2026-01-01\n' "$v" > "$d/CHANGELOG.md"
        printf '# M\n\nVersion: %s — x\n\n```\n├── VERSION              %s\n└── CHANGELOG.md\n```\n' \
            "$v" "$v" > "$d/README.md"
        printf '[deps.mabda]\ngit = "x"\ntag = "%s"\nmodules = ["dist/mabda.cyr"]\n\n' "$v" \
            > "$d/examples/stdlib-consumer/cyrius.cyml"
        printf '# [deps.chitra]\n# tag = "1.4.1"\n' >> "$d/examples/stdlib-consumer/cyrius.cyml"
        for f in docs/stdlib-integration.md docs/guides/usage.md docs/guides/integration.md; do
            printf '# G\n\n> Written against mabda %s / Cyrius 1.2.3.\n\n```cyml\n[deps.mabda]\ntag = "%s"\n```\n\n' \
                "$v" "$v" > "$d/$f"
            printf '  ```cyml\n  [deps.chitra]\n  tag = "1.4.1"\n  ```\n' >> "$d/$f"
        done
        printf '# R\n\n> Written against mabda %s / Cyrius 1.2.3. See\n' "$v" > "$d/docs/guides/render-graph.md"
        printf '# N\n\n> Written against mabda 3.0.0; still applicable through %s (see\n' "$v" \
            > "$d/docs/guides/native-migration.md"
    }
    # expect <0|1> <what> <dir> [text the output must hold]
    expect() {
        local want=$1 what=$2 dir=$3 needle=${4:-} out got
        if out=$(bash "$0" "$dir" 2>&1); then got=0; else got=1; fi
        if [ "$got" -ne "$want" ]; then
            echo "  FAIL $what (expected $([ "$want" -eq 0 ] && echo pass || echo failure))"
            printf '%s\n' "$out" | sed 's/^/        | /'
            bad=1
        elif [ -n "$needle" ] && ! printf '%s\n' "$out" | grep -qF -- "$needle"; then
            echo "  FAIL $what: the output does not say '$needle'"
            printf '%s\n' "$out" | sed 's/^/        | /'
            bad=1
        else
            echo "  ok   $what"
        fi
    }
    make_tree "$ST/clean"
    expect 0 "a tree where every string matches VERSION passes" "$ST/clean"
    make_tree "$ST/example"
    subst "$ST/example/examples/stdlib-consumer/cyrius.cyml" 's/^tag = "9.8.7"/tag = "9.8.6"/'
    expect 1 "a stale [deps.mabda] tag in the example is caught" "$ST/example" \
        "examples/stdlib-consumer/cyrius.cyml [deps.mabda] tag (9.8.6)"
    make_tree "$ST/guide"
    subst "$ST/guide/docs/guides/usage.md" 's/^tag = "9.8.7"/tag = "9.8.6"/'
    expect 1 "a stale [deps.mabda] tag in a guide is caught" "$ST/guide" "docs/guides/usage.md [deps.mabda] tag"
    make_tree "$ST/notag"
    subst "$ST/notag/docs/stdlib-integration.md" '/^tag = "9.8.7"/d'
    expect 1 "a [deps.mabda] block with no tag is caught" "$ST/notag" "docs/stdlib-integration.md has no tag"
    make_tree "$ST/dots"
    subst "$ST/dots/CHANGELOG.md" 's/^## \[9.8.7\]/## [9x8y7]/'
    expect 1 "a CHANGELOG header '## [9x8y7]' does not pass for 9.8.7" "$ST/dots" "missing from CHANGELOG.md"
    make_tree "$ST/readme"
    subst "$ST/readme/README.md" 's/^Version: 9.8.7/Version: 9.8.6/'
    expect 1 "a stale README Version line is caught" "$ST/readme" "README.md Version (9.8.6)"
    make_tree "$ST/tree"
    subst "$ST/tree/README.md" 's/VERSION              9.8.7/VERSION              9.8.6/'
    expect 1 "a stale README file-tree VERSION line is caught" "$ST/tree" "file tree VERSION (9.8.6)"
    make_tree "$ST/stamp"
    subst "$ST/stamp/docs/guides/render-graph.md" 's/Written against mabda 9.8.7/Written against mabda 9.8.6/'
    expect 1 "a stale 'Written against mabda' stamp is caught" "$ST/stamp" "render-graph.md:3 names mabda 9.8.6"
    make_tree "$ST/through"
    subst "$ST/through/docs/guides/native-migration.md" 's/through 9.8.7/through 9.8.6/'
    expect 1 "a stale 'still applicable through' stamp is caught" "$ST/through" \
        "native-migration.md:3 names mabda 9.8.6"
    if [ $bad -eq 0 ]; then echo "self-test: OK"; else echo "self-test: FAILED"; fi
    return $bad
}

if [ "${1:-}" = "--self-test" ]; then
    self_test
    exit $?
fi

check "${1:-$(cd "$(dirname "$0")/.." && pwd)}"
