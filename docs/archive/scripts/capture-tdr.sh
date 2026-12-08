#!/bin/bash
# ARCHIVED (4.5.3), kept for the post-mortem record: see docs/archive/scripts/README.md.
# Do not run it. Its premise is gone (native_render_e2e has not hung since the 2026-05-13
# cache-flush fix, docs/archive/issues/2026-05-13-native-render-cezanne-tdr.md), its `cd`
# expects to sit in scripts/, and the devcoredump path names card1.
#
# Trigger a TDR by running native_render_e2e, then capture the
# kernel's at-hang register dump to /tmp/render-tdr.txt. Requires
# sudo (devcoredump is root-readable only).
set -eu
cd "$(dirname "$0")/.."
make test-native-render-e2e >/dev/null 2>&1 || true
DUMP=/sys/class/drm/card1/device/devcoredump/data
if [ ! -e "$DUMP" ]; then
    echo "no devcoredump (test may not have TDRd)" >&2
    exit 1
fi
sudo cat "$DUMP" > /tmp/render-tdr.txt
sudo chmod 644 /tmp/render-tdr.txt
echo "captured: $(wc -c < /tmp/render-tdr.txt) bytes → /tmp/render-tdr.txt"
