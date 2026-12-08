# Security Policy

## Reporting a Vulnerability

If you discover a security vulnerability in mabda, please report it
responsibly through **GitHub Security Advisories**:

1. Go to the [Security tab](../../security/advisories) of this repository
2. Click **"Report a vulnerability"**
3. Fill in the details and submit

**Do not open a public issue for security vulnerabilities.**

## Scope

This policy covers the mabda library and its published API. Mabda owns
the wgpu-native FFI boundary — vulnerabilities in wgpu-native itself or
in the underlying GPU driver (Vulkan / Metal / DX12) should be reported
to the respective upstream projects. If a wgpu-native or driver bug
affects mabda users specifically, flag it here and we will either
harden the wrapper, document the workaround, or both.

## Deployment requirements

The native backends issue DRM ioctls straight to the kernel driver, with
no libdrm or Mesa in between. A kernel bug on an ioctl mabda issues is
therefore reachable from every consumer of that backend, and no mabda
change closes it. mabda cannot check the kernel it runs on, so these are
the deployer's to meet:

- **Native AMD: run an amdgpu kernel patched for CVE-2026-43237 and
  CVE-2026-46220.**
  - CVE-2026-43237 (CVSS 7.8): `amdgpu_gem_va_ioctl` can use a stale or
    freed `dma_fence` while it updates the last-fence timeline of a map
    or unmap. mabda issues `DRM_IOCTL_AMDGPU_GEM_VA` for every buffer
    object it maps. The bug is in the kernel's fence bookkeeping, not in
    the request, so no request mabda could send avoids it.
  - CVE-2026-46220: on GFX9, `sdma_v4_0_ring_emit_fence` panics the
    kernel (`BUG_ON(addr & 0x3)`) through `DRM_IOCTL_AMDGPU_CS`. mabda
    submits to the SDMA ring (the transfer queue). Its own submits pass
    only DWORD-aligned fence addresses, and `native_cs_submit_4chunk`
    refuses any other before the ioctl. The panic is still the kernel's
    to fix.

  Both come from the 2026-06-20 and 2026-07-01 audits' CVE sweeps
  ([`2026-07-01-audit.md`](docs/audit/2026-07-01-audit.md), "CVE
  sweep").
- **Both native backends: run Linux 7.3.8 or later (or 6.18.67 on the
  6.18 line).** From the 4.5.3 audit's sweep
  ([`2026-12-07-4.5.3-audit.md`](docs/audit/2026-12-07-4.5.3-audit.md),
  "External CVE sweep"):
  - CVE-2026-143661: `drm/sched` can re-add a stopped entity to its run
    queue, a use-after-free when a context is torn down with two or more
    runnable jobs. amdgpu CS and nouveau EXEC / VM_BIND both submit
    through it. Since 4.5.3 native AMD's `gpu_context_release` waits for
    the context's queued work first (nouveau idles a channel before it
    frees it), but a consumer that crashes with work in flight still
    reaches it.
  - nouveau's synchronous VM_BIND (no CVE; Linux b1939b201353): on a
    caught signal the ioctl returned 0 with the bind still queued.
    mabda maps every NVIDIA buffer object that way, so a consumer with a
    signal handler can see an MMU fault (`GPU_ERR_DEVICE_LOST`).
  - CVE-2026-143656, native AMD laptops only: a modeset leaves an eDP on
    another CRTC in panel self-refresh, and modesetting or turning off a
    second output then hangs the display firmware (DCN 2.1, Cezanne).
    The native surface's SETCRTC and its console restore are that
    trigger. A desktop Cezanne (no eDP) is not exposed.
  - CVE-2026-143660: a huge `count_handles` in the syncobj waits trips a
    kernel WARN (a crash under `panic_on_warn`). mabda always passes 1;
    any other render-node client on the machine can trigger it.
- **The wgpu path: Mesa 26.3.1 or later** (RADV, NVK). Mesa #16794
  (confidential; fix 1de349c3df97) can leave a deduplicated large
  constant without its data in every shader wgpu compiles; 26.1.0
  through 26.3.0 carry it.
- **The logind surface path: pin samvada 1.1.2 or later.** Through
  1.1.1, a local user could choose the descriptor samvada's `TakeDevice`
  returned (samvada 1.1.2, P1-1, HIGH; DEP-1 in
  [`2026-11-17-4.4.0-audit.md`](docs/audit/2026-11-17-4.4.0-audit.md)).
  A consumer that builds with `-D MABDA_LOGIND` resolves samvada from
  its own `cyrius.cyml`, so mabda's pin does not reach it.

## Supported Versions

| Version | Supported                                                |
|---------|----------------------------------------------------------|
| 4.5.x   | **Yes** — current release, receives security fixes       |
| 4.4.x   | Yes — receives security fixes via back-ports on request  |
| < 4.4   | No                                                       |

## Response Timeline

| Action                           | Target                     |
|----------------------------------|----------------------------|
| Acknowledgement                  | Within **48 hours**        |
| Initial assessment               | Within **5 business days** |
| Fix for CRITICAL severity        | Within **14 days**         |
| Fix for HIGH severity            | Within **30 days**         |
| Fix for MEDIUM / LOW severity    | Next scheduled release     |

Severity ladder: **CRITICAL** (exploitable immediately) / **HIGH**
(moderate effort) / **MEDIUM** (specific conditions) / **LOW**
(defense-in-depth). Same rubric the internal audits use.

## Audit History

Mabda runs a P(-1) scaffold-hardening pass before every minor / major
bump — code walk of every `src/*.cyr` module against the Security
Hardening checklist in `CLAUDE.md`, plus an external CVE sweep of
adjacent GPU / wgpu surfaces. Findings are filed as
`docs/audit/YYYY-MM-DD[-<scope>]-audit.md`, one report per pass, and each
pass gets a row below.

| Date       | Release | Findings | Report |
|------------|---------|----------|--------|
| 2026-04-19 | 2.3.0   | 0 CRITICAL / 2 HIGH / 6 MED / 6 LOW | [`2026-04-19-audit.md`](docs/audit/2026-04-19-audit.md) |
| 2026-04-30 | 3.0.0   | 0 CRITICAL / 2 HIGH | [`2026-04-30-audit.md`](docs/audit/2026-04-30-audit.md) |
| 2026-06-14 | 3.0.4   | 0 CRITICAL / 4 HIGH — full-surface post-GA re-audit | [`2026-06-14-audit.md`](docs/audit/2026-06-14-audit.md) |
| 2026-06-15 | 3.2.0   | 0 CRITICAL / 0 HIGH / 0 MED — Phase-T compressed textures | [`2026-06-15-audit.md`](docs/audit/2026-06-15-audit.md) |
| 2026-06-15 | 3.2.1   | 0 CRITICAL / 2 HIGH / 1 MED — Phase-X buffer copy | [`2026-06-15-buffer-copy-audit.md`](docs/audit/2026-06-15-buffer-copy-audit.md) |
| 2026-06-15 | 3.2.2   | 0 CRITICAL / 2 HIGH → fixed — Phase-TS sampler/image | [`2026-06-15-ts-sampling-audit.md`](docs/audit/2026-06-15-ts-sampling-audit.md) |
| 2026-06-16 | 3.2.3   | 0 CRITICAL / 2 HIGH → fixed — Phase-TS.6–8 | [`2026-06-16-ts678-audit.md`](docs/audit/2026-06-16-ts678-audit.md) |
| 2026-06-16 | 3.2.4   | 0 CRITICAL / 0 HIGH / 0 MED — Phase S SPIR-V ingestion | [`2026-06-16-phaseS-audit.md`](docs/audit/2026-06-16-phaseS-audit.md) |
| 2026-06-16 | 3.2.5   | 0 CRITICAL / 0 HIGH / 0 MED — Phase N.0/N.1 compiler foundation | [`2026-06-16-phaseN01-audit.md`](docs/audit/2026-06-16-phaseN01-audit.md) |
| 2026-06-19 | 3.3.0   | **1 CRITICAL** → fixed + regression-tested — asset-loading parsers (untrusted input) | [`2026-06-19-asset-loading-audit.md`](docs/audit/2026-06-19-asset-loading-audit.md) |
| 2026-06-20 | 3.4.3   | 0 CRITICAL — render-graph aliasing planner | [`2026-06-20-audit.md`](docs/audit/2026-06-20-audit.md) |
| 2026-07-01 | 4.0.0   | 0 CRITICAL / 0 HIGH — NVIDIA native backend | [`2026-07-01-audit.md`](docs/audit/2026-07-01-audit.md) |
| 2026-07-02 | 4.0.1   | 0 CRITICAL / 0 HIGH / 0 MED — AMD-wgpu deprecation diff | [`2026-07-02-audit.md`](docs/audit/2026-07-02-audit.md) |
| 2026-09-16 | 4.1.3   | 0 CRITICAL / 0 HIGH / 1 MED + 2 LOW → fixed in 4.1.4 — full P(-1): SPIR-V compiler, chitra/samvada moves | [`2026-09-16-audit.md`](docs/audit/2026-09-16-audit.md) |
| 2026-11-16 | 4.3.0   | 0 CRITICAL / 0 HIGH / 2 MED + 2 LOW → fixed — render tier MB1, the 81-slot launcher, the 2026-11 repairs | [`2026-11-16-audit.md`](docs/audit/2026-11-16-audit.md) |
| 2026-11-16 | 4.3.1   | 0 CRITICAL / 0 HIGH / 1 MED + 5 LOW → fixed — render tier MB2–MB5, the 83-slot launcher | [`2026-11-16-4.3.1-audit.md`](docs/audit/2026-11-16-4.3.1-audit.md) |
| 2026-11-17 | 4.4.0   | 0 CRITICAL / 1 HIGH / 2 MED / 9 LOW → fixed, plus 1 HIGH in samvada (fixed by the 1.1.2 move) — the native compilers, NVIDIA scanout | [`2026-11-17-4.4.0-audit.md`](docs/audit/2026-11-17-4.4.0-audit.md) |
| 2026-11-17 | 4.5.0   | 0 CRITICAL / 1 HIGH / 4 MED / 11 LOW → fixed (LOW-10 by documentation) — asset supercompression, the native render-graph backing, the cyrius 6.7 sweep | [`2026-11-17-4.5.0-audit.md`](docs/audit/2026-11-17-4.5.0-audit.md) |
| 2026-12-07 | 4.5.3   | 0 CRITICAL / 2 HIGH / 70 MED / 300 LOW / 149 INFO → 490 fixed, 15 partly (the rest tracked), 2 tracked, 14 INFO accepted — a deep whole-tree P(-1) | [`2026-12-07-4.5.3-audit.md`](docs/audit/2026-12-07-4.5.3-audit.md) |

2.3.0 was the last audit-gated *stdlib-candidate* release; from 2.4.0
onward the `CLAUDE.md` Security Hardening checklist is the rolling
internal gate, and a full audit pass runs at each significant arc
close rather than at every patch. Every patch that fixes a latent bug
lands with a CPU regression assertion in the matching
`tests/tcyr/<domain>.tcyr` suite so the bug can't re-enter.

**4.1.3 (2026-09-16)** ran the full P(-1) pass that the 4.1.x line needed. It covered
the 4.1.0 native SPIR-V→GFX9 compiler extensions, which parse consumer-supplied SPIR-V,
the chitra 0.3.1 → 1.0.3 and samvada 0.4.1 → 1.0.1 moves, and the 4.1.3 changes. It found one
MEDIUM (an untrusted SPIR-V `<id>` read before its bound check, crash-only) and two LOW (compute
dispatch primitives trusting their lengths; a texture handle leaked on a failed load). All three
are fixed with regression tests in 4.1.4. See
[`docs/audit/2026-09-16-audit.md`](docs/audit/2026-09-16-audit.md).

## Design Principles

- **Manual memory: bounds are mabda's job, not the language's** —
  Cyrius is not memory-safe. An address is a plain integer: mabda's own
  code builds addresses by arithmetic (`load64(ctx + 16)`,
  `store64(&buf + 8, ...)`) and dereferences them through `load*` /
  `store*`, with each struct's offsets documented in its header comment
  block (mostly as literal numbers). What keeps accesses in bounds is
  discipline and gates: the `CLAUDE.md` Security Hardening checklist
  (buffer sizes, integer overflow, divide-by-zero, pointer validation),
  `make check-stack-array-sizing` (no write past a `var buf[N]`),
  `scripts/check-compiler-buffer-sizing.py` and
  `scripts/check-program-write-lengths.py`, the record pools' tagged
  trailers (a record handed back twice or to the wrong pool is refused),
  the `fuzz/` harnesses, and a regression assertion for every audit fix.
  It matters most where mabda parses untrusted bytes: KTX2 / DDS
  containers, consumer SPIR-V, ioctl replies, and (in the Wayland test
  client below) the compositor's events. The 3.3.0 audit's CRITICAL was
  an out-of-bounds read in the KTX2 parser
- **No libc in the core** — the core library (the `src/lib.cyr` chain,
  shipped as `dist/mabda.cyr`) makes its syscalls through the Cyrius
  stdlib or directly: the native AMD/NVIDIA backends issue DRM ioctls,
  DRM event reads and `clock_gettime` with no libdrm, and diagnostics
  are written straight to stdout/stderr. libc enters only through
  consumer-linked C such as the wgpu launcher, and through the Wayland
  test client below
- **No I/O beyond the GPU device nodes in the core** — the native
  backends open `/dev/dri/renderD*` / `/dev/dri/card*`, and the image
  loaders take caller-supplied byte buffers; the core does no other
  filesystem or network I/O. One opt-in path adds some: a build with
  `-D MABDA_LOGIND` asks logind for the card node over the system D-Bus
  (`gpu_surface_configure_native_logind`), through samvada, once the
  consumer has initialized samvada
- **The Wayland test client is not the core** — `dist/mabda-wlclient.cyr`
  (`src/wlclient.cyr`, 4.5.1) is a support bundle for consumers' tests
  and examples. To reach libwayland-client without a launcher slot it
  reads `/proc/self/maps` to find the loaded `libc.so.6`, looks up
  `dlopen` / `dlsym` in that libc's ELF dynamic symbols (GNU hash),
  dlopens `libwayland-client.so.0` and talks to the compositor's socket
  through it. It needs glibc loaded (the wgpu launcher), and it handles
  what the compositor sends
- **Input validation at consumer boundaries** — every function
  accepting consumer-supplied dimensions, sizes, or descriptor
  fields validates bounds before use; `a * b` on sizes is
  overflow-guarded; `/` on divisors is zero-guarded
- **Struct-packing shims only where the ABI needs them** — wgpu-native
  callees taking a struct-by-value, a `float`/`double`, or variadic
  args go through C shims in `deps/wgpu_main.c`; scalar-arg entry
  points are called directly via `fncallN` (N ≤ 8), including the
  6-arg ones un-shimmed at 4.0.2 (the old "6+ i64 args crash" was a
  `%fs`/TLS misdiagnosis)
- **Audit-driven regressions** — every fix from an audit pass lands
  with an assertion in the matching `tests/tcyr/<domain>.tcyr` suite
  that would have caught the original bug
- **No vendored dependencies** — the Cyrius toolchain is pinned in
  `cyrius.cyml`; `cyrius deps` resolves the stdlib + git deps into a
  real (gitignored) `lib/` directory, with deps pinned by tag and
  hash-locked in `cyrius.lock`; wgpu-native is consumer-provided at
  the edge

## Disclosure

We follow coordinated disclosure. Once a fix is released, we will
publish a security advisory crediting the reporter (unless anonymity
is requested). Audit findings that surface internally are disclosed
through `docs/audit/*.md` and the corresponding CHANGELOG entry.
