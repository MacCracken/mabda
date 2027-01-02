# Mabda

**Mabda** (Arabic: مبدأ — origin, principle, starting point) is the GPU
foundation layer for the [AGNOS](https://github.com/MacCracken) ecosystem.
It provides shared GPU infrastructure — over a triple backend (wgpu-native,
a pure-Cyrius native AMD path, and a pure-Cyrius native NVIDIA path) — that
all AGNOS GPU consumers build upon.

Written in [Cyrius](https://github.com/MacCracken/cyrius), the AGNOS
systems language.

Version: 4.5.8 — **triple backend** (wgpu-native + native AMD + native NVIDIA)
behind one stable public API. GA (3.0.0, 2026-06-02) added the pure-Cyrius
**native AMD** path (amdgpu DRM / GFX9 / PM4); v3.1–v3.4 grew it — multi-queue,
block-compressed + array/cube textures, an in-tree SPIR-V→GFX9 f64 compute
compiler, asset loading, and KMS present, all HW-verified on AMD Cezanne.
**v4.0 added a pure-Cyrius native NVIDIA path** (nouveau DRM, Turing/SM75) —
compute, textures, render, and present, HW-proven on a GTX 1660 SUPER (TU116)
and burned in ~30¾h of soak (RSS-flat, dmesg Δ=0). **v4.0.1 deprecates
AMD-on-wgpu** (one-shot warning, still works; `-D MABDA_AMD_WGPU_STRICT` enforces
native-only; retirement deferred). **v4.3.0 starts the render tier** a geometry
renderer draws through (a pipeline descriptor, bind groups, vertex/index buffers,
indexed draws with dynamic offsets, viewport and scissor), and a validation error at
create or finish returns a `GPU_ERR_*` with wgpu's reason instead of aborting the process. **v4.3.1
completes it** (MB2–MB5): depth targets and shadow passes, sRGB / BGRA8 / RGBA16F textures, MSAA,
texture views, mip generation and copies on wgpu, compute passes and `gpu_compute_dispatch` on
wgpu, and a Wayland window surface. **v4.4.0 compiles SPIR-V for NVIDIA in-tree**
(SPIR-V → SM75 SASS, with control flow, f64 and ranga's kernels), fixes control-flow shapes the
GFX9 compiler ran wrong without an error, widens both compilers to one 1024-id space, adds NVIDIA
block-linear scanout, and passes the seat-only display gates on both GPUs. **v4.5.0** decodes
zstd / zlib-supercompressed KTX2, adds a BC7 CPU encoder checked against the GPU's own decode,
gives the compressed sRGB formats their own ids (decoded on sampling on wgpu and native AMD),
backs a native render graph's transients with one shared allocation, and moves to cyrius 6.7's
`const`, `bool` and if-expressions. **v4.5.1** gives a window a surface of its own (any number per
context), surface alpha modes, the RGB10A2 surface format, and ships the Wayland test client as
`dist/mabda-wlclient.cyr`. **v4.5.2** closes soorat's remaining filings: a texture's size and format
read back (`gpu_texture_width` / `_height` / `_format`), the single-channel R8 / R16F formats, the
device's own limits (`gpu_caps_from_device`, launcher slot 83), and builders and records that are
freed (`gpu_*_free`, record pools), plus BC1 / BC3 / BC4 / BC5 CPU encoders beside BC7. **v4.5.3**
is a deep P(-1) audit: 490 of its 521 confirmed findings fixed across the three backends, both
compilers, the asset loaders, the render graph and the build, each repair pinned by a test, among
them native AMD submits that could restage a queued job's command stream (each IB slice is now
owned until its job retires), a GFX9 register choice that corrupted f64 values, and native AMD
targets and textures whose rows were not a multiple of 256 bytes drawing and sampling at the wrong
pitch (a 1366-wide window, a 36-wide texture); the context record is 216 bytes. **v4.5.4** stops a Windows
build opening `/dev/dri/*` and `/proc/self/maps`, which Windows roots on the current drive. **v4.5.5**
repairs native SPIR-V kernels that computed wrong values with no error (two `continue` guards in a loop on
AMD, a nested struct or a matrix in a buffer on both), loads supercompressed KTX2 on Windows and arm64
macOS, and moves to cyrius 6.8.0. **v4.5.6** keeps what mabda holds between calls (record pools, lists, tables,
the error record) out of the program's heap, and what a context keeps out of an `alloc_push` scope, so neither an
`alloc_reset()` nor a frame's arena breaks the next call. **v4.5.7** moves to cyrius 6.8.6. **v4.5.8** times a
frame's render and compute passes on the card, and moves to cyrius 6.8.7. **v4.6.0** brings, on wgpu, arrays with smaller
copies, 3D textures and a stencil; on every backend writing a part of a texture and loading a file into one layer of one;
native compute shaders in GLSL, with variables, loops and shared memory; the block compressors as a small bundle of their own;
and the notices of the code that is from others. See [CHANGELOG.md](CHANGELOG.md) for the full release history and *Hardware support* below.

## Features

- **Three backends, one API** — wgpu-native (cross-vendor default), pure-Cyrius **native AMD** (amdgpu DRM / GFX9 / PM4), pure-Cyrius **native NVIDIA** (nouveau DRM / SM75). The context constructor picks the backend (`gpu_context_from_preinit`, `gpu_context_new_native()`, `gpu_context_new_native_nvidia()`); the `@public` API is byte-identical across all three.
- **Device lifecycle** — GpuContext creation with adapter/device/queue management
- **Buffer management** — storage, uniform, vertex, index, staging, indirect buffers; synchronous readback; buffer-to-buffer copy; GrowableBuffer with generation tracking
- **Compute pipelines** — shader compilation, bind group layout, dispatch, PingPongBuffer; on wgpu (4.3.1) `gpu_compute_desc_*` pipelines with explicit mixed layouts, compute passes with dynamic offsets, and `gpu_compute_dispatch`
- **Render pipelines** — the `gpu_pipeline_desc_*` descriptor (named entry points, optional fragment stage, vertex layouts incl. the 2D / 3D / skinned / line presets, topology, culling, blending, depth state, explicit bind group layouts); `render_pipeline_create_simple` for full-screen effects, legacy `rpb_*` builder for back-compat
- **Bind groups and draw-time calls** — `gpu_bind_group_layout_*` / `gpu_bind_group_*` (uniform, storage, texture, sampler and comparison-sampler entries), `gpu_sampler_object_create`; vertex and u16/u32 index buffers, `gpu_render_pass_draw_indexed`, dynamic offsets, viewport, scissor, blend constant (wgpu; the native backends serve the vertex-less subset)
- **An error channel** — validation errors at create and encode return a `GPU_ERR_*` with the API's reason (`gpu_last_error_message`); error scopes; on wgpu-native v29 a lost device, or an error wgpu raises at submit, still aborts the host process (the native backends return `GPU_ERR_DEVICE_LOST`)
- **Textures** — RGBA + block-compressed (BC1/3/4/5/7) + array/cubemap; creation, TextureCache, mip levels, GPU sampling, dimension validation; sRGB ids for RGBA8 / BGRA8 and the compressed formats, decoded on sampling on wgpu and native AMD (4.5.0); single-channel R8 / R16F textures and render targets on wgpu, and any texture's or target's size and format read back on every backend (4.5.2). Arrays and cubes with all their mip levels, 3D textures, and copies of compressed blocks on wgpu; a part of a texture written on every backend (`gpu_texture_write_rect`) (4.6.0)
- **Render graph** — DAG pass orchestration with multi-queue scheduling (native runs nodes on distinct HW rings); on native AMD the transients live in one allocation, and with aliasing on, disjoint-lifetime ones share bytes (4.5.0)
- **Render targets and passes** — `gpu_render_target_create` in RGBA8 / sRGB / BGRA8 / RGBA16F / RGB10A2 / R8 / R16F / Depth32F, and with a stencil Depth24Plus / Depth32F (4.6.0), with 4x MSAA, the `gpu_pass_desc_*` pass descriptor (up to 8 colour targets, depth with load / clear / store / read-only, resolve), texture views (a cube face or mip level as an attachment), texture copies, mip generation and render-target readback (wgpu; the native backends serve one RGBA8 target). A [stencil](docs/guides/usage.md#marking-pixels-with-a-stencil) to mark pixels in one pass and draw on the marks in a later one (4.6.0)
- **Pass timing** (4.5.8) — a render or compute pass writes the GPU's clock as it begins and ends (`gpu_pass_desc_timestamps`, `gpu_compute_pass_begin_timestamps`), and `gpu_timestamps_resolve_ctx` + `gpu_timestamps_read` give the ticks (wgpu)
- **Window surfaces** — a wgpu surface from a Wayland `wl_display` / `wl_surface`, its capabilities, BGRA8 formats, AUTO_VSYNC / AUTO_NO_VSYNC, frames as texture objects, resize; native KMS present on AMD and NVIDIA. Since 4.5.1 a window can have a surface of its own (`gpu_surface_wayland_new`, any number per context), configured with an alpha mode the surface lists, in RGB10A2 too
- **Wayland test client** (4.5.1) — `dist/mabda-wlclient.cyr`, a support bundle beside the core (`[lib.wlclient]`): opens xdg_toplevel windows for a consumer's tests and examples, through the loaded libc's `dlopen`
- **Texture encoding** — deterministic CPU encoders and decoders for BC7 (`mabda_bc7_encode` / `mabda_bc7_decode`, 4.5.0; `mabda_bc7_encode_effort` with less of the search for daily work, 4.6.0) and BC1 / BC3 / BC4 / BC5 (`mabda_bc1_encode` … `mabda_bc5_decode`, or `mabda_bc_encode(fmt, …)`, 4.5.2), checked against the GPU's own decode, with a quality bar per format. Threads may share the work on one picture (4.6.0). A program that needs nothing else of mabda takes `dist/mabda-blocks.cyr` (4.6.0), some 160 KB in place of 3 MB ([how](docs/stdlib-integration.md#only-the-block-compressors))
- **Asset loading** — KTX2 / DDS parsers in-tree (KTX2 Zstandard / ZLIB supercompression since 4.5.0, through decoders the consumer registers) + PNG / JPEG (baseline and progressive) via the `chitra` package (opt-in, `-D MABDA_PNG` / `-D MABDA_JPEG`). Since 4.6.0 a KTX2 or DDS file's header can be asked without loading it (`gpu_ktx2_info`), and a file goes into one layer of a texture that exists (`gpu_texture_load_ktx2_into`)
- **Native SPIR-V compilers** — in-tree compute-shader lowering to GFX9 (AMD) and, since 4.4.0, to SM75 SASS (NVIDIA): structured control flow, int div/mod, vectors, f64; HW-verified on Cezanne and TU116. Since 4.6.0 [GLSL as glslang writes it](docs/guides/native-migration.md#glsl-for-the-native-compilers-460): local variables, structs and matrices, any buffer layout, `break` / `continue` / early returns, shared memory with barriers; `make check-spirv-sim` runs both compilers' programs on simulated cards
- **KMS present** — pure-Cyrius modeset + double-buffered vsync page-flip (native path)
- **Profiling** — FrameProfiler with EMA smoothing, frame history, pass timings, JSON / CSV export, explicit scope timing
- **Caching** — ShaderCache, PipelineCache, BindGroupCache for GPU resource deduplication
- **Capabilities** — GPU feature/limit detection, WebGPU compatibility constants

## Quick Start

mabda is an **opt-in** distlib — it is *not* auto-prepended (at about 3 MB it would blow the stdlib preprocess cap). The base stdlib (`string`/`alloc`/`str`/`fmt`/
`vec`/`io`/…) is auto-prepended by `cyrius`; a minimal wgpu-path consumer includes
only these four manually, in this order, before `mabda`:

```cyrius
include "lib/mmap.cyr"          # mmap flags (MAP_SHARED, …) — GPU buffer mapping
include "lib/dynlib.cyr"        # dlopen/dlsym — wgpu-native FFI binding
include "lib/sakshi.cyr"        # structured logging
include "lib/thread_local.cyr"  # the C launcher calls thread_local_use_foreign_tls()
include "lib/mabda.cyr"         # mabda itself — MUST come last

fn mabda_main(fn_table_ptr, preinit_ptr) {
    wgpu_ffi_init_table(fn_table_ptr);

    # Create GPU context (via C launcher pre-init).
    # A Result is a (tag, payload) register pair since cyrius 6.6.0 —
    # bind BOTH halves; the payload is the context handle.
    var res_tag, res = gpu_context_from_preinit(preinit_ptr);
    var ctx = res;
    var device = gpu_ctx_device(ctx);
    var queue = gpu_ctx_queue(ctx);

    # Create a storage buffer
    var usage = WGPU_BUFFER_USAGE_STORAGE | WGPU_BUFFER_USAGE_COPY_DST;
    var desc = wgpu_buffer_descriptor("my-buf", usage, 1024, 0);
    var buf = wgpu_device_create_buffer(device, desc);

    # Write data
    var data[64];
    store64(&data, 42);
    wgpu_queue_write_buffer(queue, buf, 0, &data, 64);

    wgpu_buffer_release(buf);
    gpu_context_release(ctx);
    return 0;
}
```

`_cyrius_init()`, `alloc_init()` and `thread_local_use_foreign_tls()` are called
by the C launcher before `mabda_main` runs — see
[docs/stdlib-integration.md](docs/stdlib-integration.md) for the full wiring. Keep
the `thread_local` include: nothing on the Cyrius side calls that function, so
without it the object compiles clean and the link fails with an undefined
reference. Declare `thread_local` and `dynlib` in your `[deps].stdlib` as that
guide's section 1 does: `cyrius deps` copies only the modules you declare plus the
bundle's own leaves (`dist/mabda.deps`). (The C launcher + `wgpu_ffi_init_table` shown above are the
**wgpu path**; a program enters the native backends through
`gpu_context_new_native()` / `gpu_context_new_native_nvidia()` and needs no
launcher. The constructor picks the backend: no build flag does.)

Extra deps opt in via compile flags: **PNG / JPEG asset loading**
(`-D MABDA_PNG` / `-D MABDA_JPEG`) both pull `[deps.chitra]` (tag 1.4.2) + stdlib
`thread`/`sankoch` (include their `lib/*.cyr` before `mabda`); **logind master
delegation** (`-D MABDA_LOGIND`) pulls `[deps.samvada]` (tag 1.1.2; the consumer
calls `samvada_native_init()` first — pure-Cyrius dbus, no C shim). **KTX2 zstd / zlib
supercompression** (4.5.0) needs no flag: the consumer includes sankoch and registers its
decoders (`gpu_ktx2_set_zstd_decoder(&zstd_decompress)`, `gpu_ktx2_set_zlib_decoder(...)`).
A minimal consumer needs none of these — the dist compiles the flagged paths out.

## Modules

| Layer | Modules |
|-------|---------|
| **Core** | error, color, capabilities, context, profiler, resource, debug |
| **Buffers / compute** | buffer, typed_buffer, compute (workgroup math, dispatch, PingPongBuffer), gpu_timestamps |
| **Graphics** | vertex, blend, sampler, depth, texture, texture_format, bind_group, instancing |
| **Render** | render_target, render_pipeline, render_pass, render_graph, queue, surface, surface_v3 |
| **Render tier** (4.3.x) | gpu_types, error_scope, gpu_bind, gpu_pipeline, gpu_draw, gpu_target, gpu_compute_tier |
| **Assets** | asset_format, asset_load (KTX2 / DDS / PNG+JPEG-via-chitra) |
| **Caching** | shader_cache, pipeline_cache, bind_group_cache |
| **Backend abstraction** (`@internal`) | backend, backend_wgpu, backend_wgpu_rtier, backend_wgpu_target, backend_wgpu_ctier, backend_wgpu_surface, backend_native_rtier |
| **Native AMD** (`@internal`) | backend_native, backend_native_amdgpu, backend_native_pm4, backend_native_shaders, backend_native_kms |
| **SPIR-V → GFX9 compiler** (`@internal`) | spirv_parse, spirv_lower, mir, gfx9_encode, gfx9_isel, gfx9_regalloc, gfx9_waitcnt, gfx9_abi, gfx9_compile |
| **Native NVIDIA** (`@internal`) | backend_nvidia, backend_nvidia_nouveau, backend_nvidia_push, backend_nvidia_qmd, backend_nvidia_sass, backend_nvidia_tex |
| **SPIR-V → SM75 compiler** (`@internal`, 4.4.0) | sm75_encode, sm75_isel, sm75_regalloc, sm75_compile (front end and MIR shared with GFX9) |
| **wgpu FFI** (`@internal`) | wgpu_types, wgpu_descriptors, wgpu_ffi |

## Consumers

| Project | Use Case |
|---------|----------|
| **soorat** | Rendering engine (sprites, PBR, shadows, post-effects) |
| **rasa** | Image editor (GPU compute filters) |
| **ranga** | Image processing (GPU pixel ops) |
| **bijli** | EM simulation (FDTD compute) |
| **aethersafta** | Desktop compositor (GPU compositing) |
| **kiran** | Game engine (via soorat) |
| **puka** | Terminal emulator (GPU text rendering) |

## Architecture

Mabda owns the GPU boundary. Consumers depend on mabda, not on wgpu or the
kernel driver directly. The `@public` API is identical across all backends; the
context constructor a program calls picks the backend, and every call on that
context routes through its `@internal` `Backend` slot table.

```
Consumer (soorat, bijli, ...)
    ↓
  mabda (GPU abstraction — same @public API on every backend)
    ↓  @internal Backend slot table
  ┌──────────────────────┐ ┌──────────────────────┐ ┌──────────────────────┐
  │ wgpu (cross-vendor    │ │ native AMD (v3.0)    │ │ native NVIDIA (v4.0)  │
  │ default)              │ │ amdgpu DRM ioctls +  │ │ nouveau DRM +         │
  │ wgpu-native + C       │ │ GFX9 PM4 + SPIR-V→   │ │ clc597 push + SM75    │
  │ launcher → Vulkan /   │ │ GFX9 compiler + KMS  │ │ SASS + KMS present    │
  │ Metal / DX12          │ │ (GFX9 verified)      │ │ (Turing/SM75 verified)│
  └──────────────────────┘ └──────────────────────┘ └──────────────────────┘
```

The wgpu path is the cross-vendor default; **AMD-on-wgpu is deprecated at
v4.0.1** (native-only, warn+allow; `-D MABDA_AMD_WGPU_STRICT` enforces). NVIDIA
+ Intel keep their wgpu route until their native backends are in production
(NVIDIA native shipped v4.0; Intel is tentatively v5.0). See
[ADR 006](docs/adr/006-native-cyrius-gpu-backend.md).

## Hardware support

Mabda's wgpu and native paths have different hardware reach. The native
backend lands one vendor at a time (AMD, then NVIDIA), and **wgpu retires per-chipset**
as each vendor's native path matures — not all-at-once. The full
roadmap is in [docs/development/roadmap.md](docs/development/roadmap.md).

| Backend           | Vendors                  | Status                             |
|-------------------|--------------------------|------------------------------------|
| `wgpu`            | NVIDIA, Intel (+ AMD, **deprecated** at v4.0.1)                        | **Cross-vendor default. Shipping.** AMD-on-wgpu is deprecated at v4.0.1 (warn+allow; `-D MABDA_AMD_WGPU_STRICT` enforces native-only). Retires per-chipset as each vendor's native path matures. |
| `native` (AMD)    | AMD                      | **Shipping (v3.0 GA + the v3.1–v3.4 arcs).** Compute, textures (incl. BC-compressed + arrays/cubes), render, multi-queue, a SPIR-V→GFX9 f64 compiler, and KMS present all verified end-to-end on AMD Cezanne (gfx90c, GFX9). Other GFX families (GFX10/11/12, RDNA*) not yet exercised — same amdgpu / PM4 / DRM ioctl path, but each generation needs its own bring-up. |
| `native` (NVIDIA) | NVIDIA                   | **Shipping (v4.0).** Compute (pre-compiled SASS, and SPIR-V compiled in-tree since 4.4.0), textures (incl. GPU sampling), render, and KMS present (block-linear scanout since 4.4.0) HW-verified on Turing / SM75 (GTX 1660 SUPER / TU116); ~30¾h soak (RSS-flat, dmesg Δ=0). nouveau DRM + clc597 push + SM75 SASS, no PM4. Other SM families not yet exercised — each needs its own bring-up. |
| `native` (Intel)  | Intel                    | **Tentative for v5.0.** Different submission path (i915 / Xe, no PM4, Gen ISA). Intel consumers stay on `wgpu` until v5.0 ships. |

**Per-chipset retirement.** When a vendor's native backend has been
in production for a full release cycle on that vendor's hardware,
the wgpu path is retired *for that vendor* — the wgpu binding stays
in-tree to serve the vendors whose native backends haven't shipped
yet. The cutovers (per the roadmap):

- **v4.0.1** — AMD wgpu **deprecated** (one-shot warning; still works — escape hatch open).
  `-D MABDA_AMD_WGPU_STRICT` enforces native-only; full AMD-wgpu retirement is deferred.
  NVIDIA + Intel still on wgpu.
- **v5.0** — NVIDIA wgpu retires. NVIDIA consumers run on NVIDIA
  native only. Intel still on wgpu.
- **v5.1** — Intel wgpu retires; the wgpu+C path leaves the tree
  entirely. Mabda becomes fully native-Cyrius across every supported
  vendor.

**No consumer is forced onto the native backend before their
chipset's native path is real** — it is opt-in per build, and the
wgpu fallback exists for every vendor until that vendor's native
backend is in production. Each retirement is gated on every consumer
on that vendor having flipped voluntarily; calendar dates are not
the gate.

Linux is the only OS the native backend targets. A Windows build opens no DRM
node: its native contexts answer `GPU_ERR_ADAPTER_NOT_FOUND` (4.5.4). macOS and Windows
consumers stay on `wgpu`; cross-OS support beyond v5.1 is gated on a
non-wgpu story for those targets, which is not currently scoped.
See [ADR 006](docs/adr/006-native-cyrius-gpu-backend.md) for the
multi-backend rationale.

## Build

Requires [Cyrius](https://github.com/MacCracken/cyrius) 6.8.8+ and gcc
(for the GPU integration test only — CPU tests and benchmarks need
only `cyrius`).

```sh
# Resolve stdlib deps
cyrius deps

# The local mirror of CI's gates: lint, fmt, vet, version + doc checks, the security scan,
# static gates, fixtures, program compile check, dist regen (every bundle), smoke build, tests,
# fuzz, recipe self-tests, example link. The bench is separate (below); no GPU is touched
make test-all

# CPU-only unit suites, one per domain (count their assertions with scripts/count-test-assertions.sh)
make test            # globs tests/tcyr/*.tcyr

# CPU-only benchmark harness (GPU benches via `make bench-gpu`)
cyrius bench tests/bcyr/mabda.bcyr

# Regenerate the dist bundles
make dist                                     # cyrius distlib --all → dist/mabda.cyr, -wlclient.cyr and -blocks.cyr
make dist-check                               # name a stale bundle, change nothing (CI's gate)
make check-bundles                            # every bundle compiles on its own

# GPU integration tests (need wgpu-native in deps/wgpu-native/)
sh deps/fetch-wgpu.sh                         # one-time
make test-gpu                                 # every headless wgpu gate, tallied
# Native boxes: make test-native-all (AMD) / make test-nvidia-all (nouveau), also tallied
make bench-gpu                                # 13 GPU benches
```

## Project Structure

```
mabda/
├── src/                 Domain modules, each @public (stable API) or @internal (FFI, backends,
│                        compilers); src/lib.cyr is the single include chain
├── tests/
│   ├── tcyr/                     Functionality-named domain suites (core, buffer, texture,
│   │                            render, backend, native, nvidia, kms, the compilers, ...);
│   │                            `make test` globs them all, and
│   │                            scripts/count-test-assertions.sh counts their asserts
│   └── bcyr/mabda.bcyr           CPU-only benchmark harness
├── programs/            GPU integration programs (wgpu + native) + dev spikes + `benchmarks.cyr`;
│                        a few of them:
│   ├── smoke.cyr                Link-check — `cyrius build` entry point
│   ├── phase0.cyr               wgpu buffer/texture/pipeline smoke
│   ├── compute_e2e.cyr          wgpu compute dispatch round-trip
│   ├── render_e2e.cyr           wgpu render-pass clear + readback
│   ├── render_graph_e2e.cyr     wgpu three-node DAG (compute → render → copy)
│   ├── native_compute_store.cyr native compute, write 0xDEADBEEF + readback
│   ├── native_texture_e2e.cyr   native texture round-trip
│   ├── native_render_e2e.cyr    native clear-triangle + pixel verify
│   ├── native_kms_summary.cyr   Phase D KMS topology probe (no master)
│   ├── native_kms_modeset_smoke.cyr  native modeset visual smoke
│   ├── native_present_e2e.cyr   Phase D 120-frame animated present
│   └── benchmarks.cyr           13 GPU benchmarks, Rust-v1 parity set
├── lib/                 Real dir populated by `cyrius deps` — copied stdlib
│                        modules + dep bundles (no symlinks). Gitignored; NEVER a
│                        hand-made symlink to a cyrius checkout (corruption bug).
├── deps/                C launcher (wgpu_main.c), wgpu-native v29 binaries
├── dist/mabda.cyr       Bundled library (generated by `make dist`)
├── dist/mabda-wlclient.cyr  The Wayland test client, a support bundle (`make dist`)
├── dist/mabda-blocks.cyr    The block compressors alone (`make dist`)
├── examples/stdlib-consumer/   Minimal "hello GPU" reference project
├── docs/                Architecture, roadmap, ADRs, audit history, guides
├── scripts/             The gate scripts the Makefile runs (version-check.sh, check-*.sh, ...),
│                        the soak and seat-closeout runners, fixture generators, version-bump.sh
├── cyrius.cyml          Package manifest (toolchain pin, [lib], [deps])
├── Makefile             Thin wrapper over `cyrius` CLI + GPU path
├── VERSION              4.5.8
└── CHANGELOG.md
```

The `@public` / `@internal` markers on line 1 of every `src/*.cyr` file
are load-bearing: `@public` = stable API surface that is byte-identical across
backends (wgpu / native AMD / native NVIDIA); `@internal` = FFI/backend
scaffolding. See
[docs/adr/005-public-api-surface-marking.md](docs/adr/005-public-api-surface-marking.md)
and [docs/stdlib-integration.md](docs/stdlib-integration.md).

The frozen Rust v1.0.0 source lives under git tag `1.0.0`
(`git checkout 1.0.0`). Historical Rust benchmark numbers are preserved
at [docs/rust-v1-bench-history.csv](docs/rust-v1-bench-history.csv).

## Security

Mabda ships as a first-party trusted AGNOS package with a per-arc security
audit. The reports live in [docs/audit/](docs/audit/), one dated file per pass, and
[SECURITY.md](SECURITY.md)'s Audit History table lists each pass with its findings.
Report vulnerabilities via the repository's
[Security tab](../../security/advisories). See [SECURITY.md](SECURITY.md)
for the policy.

## License

GPL-3.0-only

Three parts of mabda are from others. The first two are under the MIT license, the third is under the Apache
License 2.0 with LLVM's exceptions:

- The partition and anchor tables of BC7 in `src/texture_bc7.cyr` are from Microsoft's DirectXTex. A
  program that is built with that file, so also one with `dist/mabda.cyr` or `dist/mabda-blocks.cyr`, has
  to have the notice in [LICENSE-DIRECTXTEX](LICENSE-DIRECTXTEX) in its documentation or beside it.
- A few tables and rules of the native backends are from Mesa. [LICENSE-MESA](LICENSE-MESA) says which, and
  holds the notice that a program with `dist/mabda.cyr` has to have in the same way.
- Three sequences of the native SPIR-V compilers, two divisions and the square root of an f64, are from
  LLVM. [LICENSE-LLVM](LICENSE-LLVM) says which, and holds LLVM's notice and license. Whoever passes
  `dist/mabda.cyr` on passes them on too; the bundle has them at the code.
