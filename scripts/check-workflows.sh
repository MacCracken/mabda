#!/bin/sh
# check-workflows.sh [DIR] — static hygiene gate for .github/workflows/*.yml (default DIR).
# Needs no compiler and no network; `make check-workflows` (CI's security job and test-all)
# runs it. Comment lines are not checked. Each workflow must:
#   1. fetch nothing from a branch of raw.githubusercontent.com (main / master): a script taken
#      from a mutable branch runs whatever that branch holds at run time. The cyrius installer
#      comes from the pinned tag (`.../cyrius/$CYRIUS_VERSION/scripts/install.sh`).
#   2. set a top-level `permissions:` block with `contents: read`; a job that must write (the
#      release job) asks for it itself. A called workflow can only narrow its caller's token.
#   3. check out with `persist-credentials: false`: no step here pushes, and a persisted token
#      sits in .git/config for every later step, the toolchain installer included.
#   4. hardcode no cyrius version: cyrius.cyml's pin is the single source (CLAUDE.md, CI).
# Until 4.5.3 release.yml gave every job `contents: write` and both workflows ran the installer
# from cyrius's `main` with the checkout token persisted (4.5.3 audit).
set -u
dir=${1:-$(cd "$(dirname "$0")/.." && pwd)/.github/workflows}
bad=0
n=0
for f in "$dir"/*.yml; do
    [ -f "$f" ] || continue
    n=$((n + 1))
    hits=$(grep -nE 'raw\.githubusercontent\.com/[^ "]*/(main|master)/' "$f" | grep -vE '^[0-9]+:[[:space:]]*#')
    if [ -n "$hits" ]; then
        echo "check-workflows: $f fetches from a mutable branch:"; echo "$hits" | sed 's/^/    /'; bad=1
    fi
    perms=$(awk '/^permissions:/ { p = 1; next } p && /^[^ #]/ { p = 0 } p && /^  contents:/ { print $2 }' "$f")
    if [ "$perms" != "read" ]; then
        echo "check-workflows: $f needs a top-level 'permissions: contents: read' (has: ${perms:-none})"; bad=1
    fi
    unpersisted=$(awk '/uses: actions\/checkout@/ { if (open) print line; open = 1; line = FNR; next }
                       open && /persist-credentials: false/ { open = 0; next }
                       open && /^ *- / { print line; open = 0 }
                       END { if (open) print line }' "$f")
    if [ -n "$unpersisted" ]; then
        echo "check-workflows: $f checks out without persist-credentials: false (line" $unpersisted")"; bad=1
    fi
    hits=$(grep -nE 'CYRIUS_VERSION="?[0-9]|cyrius[-_ /]v?[0-9]+\.[0-9]+\.[0-9]+' "$f" | grep -vE '^[0-9]+:[[:space:]]*#')
    if [ -n "$hits" ]; then
        echo "check-workflows: $f hardcodes a cyrius version (read cyrius.cyml):"; echo "$hits" | sed 's/^/    /'; bad=1
    fi
done
[ $n -gt 0 ] || { echo "check-workflows: no workflows in $dir"; exit 2; }
if [ $bad -ne 0 ]; then echo "check-workflows: FAILED"; exit 1; fi
echo "check-workflows: OK — $n workflow(s): no branch fetches, read-only top-level token, no persisted credentials, no pinned cyrius version"
