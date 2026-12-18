# A native Windows (PE) build opens the drive-relative `/dev/dri/renderD128` read-write — a planted file is returned as the GPU render node — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.5.4** (2026-12-18): `_native_open_drm_node` (so
`native_open_render_node` and `native_probe_device`) and `native_nv_open_card_node` have a
`CYRIUS_TARGET_WIN` arm that answers -ENOENT and opens nothing, the Linux body compiled out. On cass
(Windows 11) with the plants in place, the repro below prints `render node fd: -2` (224 before).
The same class in `src/wlclient.cyr` is fixed with it: `_wlc_lib_base` opened `/proc/self/maps`,
reachable in a Windows build through `wlc_connect`, which then took its libc address from the
planted file. CPU: `tests/tcyr/windows_paths.tcyr`. CHANGELOG [4.5.4].
**Filed as:** open, measured 2026-12-13 against mabda 4.5.3 (`8d4450c`), on cass with the file planted.
**Discovered:** 2026-12-13, by cyrius 6.7.20's review of its Windows path rule (its w4lib lane, wine's file trace); the plant
measured on cass (Windows 11). Reported to this repo by the cyrius session; cyrius vendors this repo's release byte-identical
and refolds the fix once it is released here.
**Severity:** Low — `native_open_render_node()` answers a HANDLE to another local user's file, opened O_RDWR, as the
GPU's render node, where Windows has no DRM node. Nothing is read or written through it today: every DRM ioctl is
unrouted on PE (-38), so the adapter is reported not found and the fd closed. On Windows a `/`-rooted path is rooted on
the current drive, and any local user may create `C:\dev`.

## Repro

Built from the 6.7.20 w4lib lane tree (the vendored mabda 4.5.3, `lib/mabda.cyr` == mabda `4.5.3` @ `8d4450c`;
upstream `src/backend_native_amdgpu.cyr` :66 `DRM_RENDER_NODE_PATH = "/dev/dri/renderD128"`, :223):

```cyr
include "lib/mabda.cyr"
alloc_init();
var fd = native_open_render_node();
syscall(SYS_WRITE, 1, "render node fd: ", 16);
if (fd < 0) { syscall(SYS_WRITE, 1, "-", 1); fd = 0 - fd; }
var d[24];
var n = 0;
if (fd == 0) { store8(&d, 48); n = 1; }
while (fd > 0) { store8(&d + n, 48 + fd % 10); fd = fd / 10; n = n + 1; }
while (n > 0) { n = n - 1; syscall(SYS_WRITE, 1, &d + n, 1); }
syscall(SYS_WRITE, 1, "\n", 1);
syscall(SYS_EXIT, 0);
```

`CYRIUS_TARGET_WIN=1 build/cycc < mb2.cyr > mb2.exe` (probe copy:
`/home/macro/.cache/c6/s6720/w4lib/fix/fold/mb2.cyr`). On cass (real Windows 11, run from `C:\cyrius-tests\w4lib_fix`):

```
(no plant)                                         render node fd: -2
(planted C:\dev\dri\renderD128, a plain file)      render node fd: 228
```

(the plant removed and checked gone). Under `WINEDEBUG=trace+file wine mb.exe` the review's probe
(`/home/macro/.cache/c6/s6720/w4lib/review/rev/yk/mb.cyr`) makes `CreateFileW L"/dev/dri/renderD128"`.

## Where

lib/mabda.cyr (upstream `src/backend_native_amdgpu.cyr`, `src/backend_nvidia_nouveau.cyr`): `native_open_render_node()`
-> `_native_open_drm_node(DRM_RENDER_NODE_PATH)`, reached from `gpu_context_new_native`,
`gpu_context_new_native_nvidia` and `native_probe_device`; `native_nv_open_card_node` (`/dev/dri/card*`) has the same
shape. Neither has a `CYRIUS_TARGET_WIN` arm.

## Acceptance

Upstream mabda gives the DRM node opens a `CYRIUS_TARGET_WIN` arm that answers what a missing node answers on Linux
(-ENOENT, adapter not found), opening nothing, with the Linux body compiled out of PE (a12's rule); a mabda patch
release is re-vendored byte-identical into `lib/mabda.cyr`. A PE build of the repro above prints a negative answer on
cass with the plant in place, `WINEDEBUG=trace+file` shows no `/`-rooted CreateFileW, and the guide / platform-status
text drops mabda from its "except" clause.
