#!/bin/sh
# check-dangerous-patterns.sh [ROOT] — CI's Security Scan, runnable locally: mabda's library and
# programs never start a process. No fork, clone or exec, no shell, no spawning API: a GPU library
# has no reason to, and a consumer linking it must not inherit one. `make
# check-dangerous-patterns` (CI's security job and test-all) runs the --self-test, then the scan.
#
# Scanned: src/ and programs/ (what ships, and what a developer runs on a GPU box), code lines
# only: a line whose first non-blank character is `#` is a comment. tests/ is not scanned: a
# suite may fork to prove that something ends the process (core.tcyr does, for
# gpu_result_unwrap).
#
# Every spelling that reaches the same syscalls is a FAIL:
#   - syscall(N) with the number or the stdlib's name: clone 56 / SYS_CLONE, fork 57 / SYS_FORK,
#     vfork 58 / SYS_VFORK, execve 59 / SYS_EXECVE, execveat 322 / SYS_EXECVEAT, clone3 435 /
#     SYS_CLONE3;
#   - the stdlib's one-to-one wrappers, which src/lib.cyr puts in scope: sys_execve,
#     sys_execveat, sys_fork, sys_vfork, sys_clone, sys_clone3;
#   - lib/process.cyr's spawning API (exec_vec / exec_cmd / exec_capture* / exec_env*, spawn,
#     run_capture), should that module ever join [deps].stdlib;
#   - a libc spawner looked up by name through dlsym: "system", "execv*", "execl*", "fork",
#     "vfork", "clone", "posix_spawn*", "popen".
# Until 4.5.3 the scan matched only `syscall( *59` and `syscall( *57` (which also tripped on
# syscall(590)) and a `sys_system(` the stdlib does not define, so `sys_execve(...)`,
# `sys_fork()` and `syscall(SYS_EXECVE, ...)` passed it.
set -u

if [ "${1:-}" = "--self-test" ]; then
    st=$(mktemp -d "${TMPDIR:-/tmp}/mabda-dangerous-XXXXXX") || exit 2
    trap 'rm -rf "$st"' EXIT
    mkdir -p "$st/src" "$st/programs"
    # Lines that must NOT trip the scan: a comment, a longer name, a larger syscall number, the
    # libc name inside a longer string, an unrelated syscall.
    cat > "$st/src/benign.cyr" <<'EOF'
# sys_fork() and syscall(SYS_EXECVE, a, b, c) in a comment are fine
fn _sys_execve(a): i64 { return a; }
var n = syscall(590, 0);
var m = syscall(SYS_WRITE, 1, "fork\n", 5);
var s = "systemd";
var t = syscall( 39);
EOF
    bad=0
    run() { sh "$0" "$st" > "$st/out" 2>&1; }
    if run; then echo "  ok   benign lines pass"
    else echo "  FAIL benign lines tripped the scan:"; sed 's/^/        | /' "$st/out"; bad=1; fi
    while IFS='|' read -r label line; do
        [ -n "$label" ] || continue
        printf '%s\n' "$line" > "$st/programs/planted.cyr"
        if run; then
            echo "  FAIL not caught: $line"; bad=1
        elif ! grep -qF "FAIL: $label" "$st/out"; then
            echo "  FAIL caught, but not as \"$label\": $line"; sed 's/^/        | /' "$st/out"; bad=1
        else
            echo "  ok   caught as $label: $line"
        fi
        rm -f "$st/programs/planted.cyr"
    done <<'EOF'
exec / fork wrapper|    sys_execve(0, 0, 0);
exec / fork wrapper|    var pid = sys_fork();
exec / fork wrapper|    sys_execveat(fd, path, argv, envp, 0);
exec / fork wrapper|sys_clone3 (args, 88);
exec / fork syscall|    syscall(SYS_EXECVE, path, argv, envp);
exec / fork syscall|    syscall(SYS_FORK);
exec / fork syscall|    syscall(SYS_CLONE3, args, 88);
exec / fork syscall|    syscall( 59, path, argv, envp);
exec / fork syscall|    syscall(57);
exec / fork syscall|    syscall(56, flags, 0, 0, 0, 0);
exec / fork syscall|    syscall(322, fd, path, argv, envp, 0);
process spawning API|    exec_cmd("ls -l");
process spawning API|    spawn("/bin/sh", "-c", cmd);
process spawning API|    run_capture("uname", 0, 0, buf, 64);
libc spawner by name|    var f = dlsym(h, "system");
libc spawner by name|    var f = dlsym(h, "posix_spawnp");
libc spawner by name|    var f = dlsym(libc, "execvp");
EOF
    if [ $bad -eq 0 ]; then echo "self-test: OK"; else echo "self-test: FAILED"; fi
    exit $bad
fi

root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$root" || exit 2
[ -d src ] || { echo "check-dangerous-patterns: no src/ under $root"; exit 2; }

FAIL=0
# scan LABEL PATTERN (GNU grep basic regex): every code line of src/ and programs/ it matches.
scan() {
    hits=$(grep -rn -- "$2" src/ programs/ 2>/dev/null | awk -F: '
        { line = $3; for (i = 4; i <= NF; i++) line = line ":" $i;
          sub(/^[[:space:]]+/, "", line);
          if (substr(line, 1, 1) != "#") print $1 ":" $2 ":" line }')
    if [ -n "$hits" ]; then
        echo "FAIL: $1"
        echo "$hits" | sed 's/^/    /'
        FAIL=1
    fi
}
scan "exec / fork syscall" \
    'syscall( *\(SYS_\(EXECVE\|EXECVEAT\|FORK\|VFORK\|CLONE3\?\)\|56\|57\|58\|59\|322\|435\)\b'
scan "exec / fork wrapper" '\bsys_\(execve\|execveat\|fork\|vfork\|clone\|clone3\)\s*('
scan "process spawning API" '\b\(exec_\(vec\|cmd\|capture\|env\)[a-z_]*\|spawn\|run_capture\)\s*('
scan "libc spawner by name" '"\(system\|execv[a-z]*\|execl[a-z]*\|fork\|vfork\|clone\|posix_spawn[a-z]*\|popen\)"'
echo "security scan complete (fail: $FAIL)"
exit $FAIL
