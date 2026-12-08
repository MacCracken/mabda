#!/usr/bin/env bash
# Bump VERSION. `cyrius.cyml` pulls from VERSION via ${file:VERSION}, so the manifest needs no
# edit, but other files quote the version and are edited by hand: the list below, which
# scripts/version-check.sh (`make version-check`, CI's Documentation job) checks. The script
# runs that check at the end, so its FAIL lines name every string still at the old version.
set -euo pipefail
[ $# -ne 1 ] && { echo "Usage: $0 <version>"; exit 1; }
NEW_VERSION="$1"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "$NEW_VERSION" > "$REPO_ROOT/VERSION"

echo "Bumped to ${NEW_VERSION}"
echo "  VERSION: $(cat "$REPO_ROOT/VERSION")"
echo ""
echo "Next, by hand (make version-check checks each):"
echo "  - CHANGELOG.md: a '## [${NEW_VERSION}]' header"
echo "  - README.md: the 'Version:' line and the file tree's VERSION line"
echo "  - the [deps.mabda] tag = \"${NEW_VERSION}\" in examples/stdlib-consumer/cyrius.cyml,"
echo "    docs/stdlib-integration.md, docs/guides/usage.md and docs/guides/integration.md"
echo "  - the 'Written against mabda ...' / 'still applicable through ...' stamps in docs/guides/*.md"
echo "Then tag and push."
echo ""
"$REPO_ROOT/scripts/version-check.sh" || true
