#!/bin/sh
# build-texture-threads.sh — build tests/tcyr/texture_threads.tcyr for aarch64 and riscv64, into build/,
# and run each under qemu where it is installed. Run from the root of the repository. The compiler is
# $CYRIUS (default: cyrius). `make build-texture-threads` says why, and what a real machine adds.
set -u
for a in aarch64 riscv64; do
    prog=build/texture_threads_$a
    out=$(${CYRIUS:-cyrius} build --$a tests/tcyr/texture_threads.tcyr "$prog" 2>&1)
    rc=$?
    if [ "$rc" -ne 0 ] || printf '%s\n' "$out" | grep -qa warning; then
        printf '%s\n' "$out" | tail -5
        echo "build-texture-threads: no clean build for $a"
        exit 1
    fi
    if ! command -v "qemu-$a" > /dev/null 2>&1; then
        echo "build-texture-threads: $prog is built; NOT RUN (no qemu-$a here)"
        continue
    fi
    if ! out=$("qemu-$a" "$prog"); then
        printf '%s\n' "$out" | grep -a FAIL
        echo "build-texture-threads: $prog FAILED under qemu-$a"
        exit 1
    fi
    echo "build-texture-threads: $prog passes under qemu-$a"
done
