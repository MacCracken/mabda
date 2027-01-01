# Mabda — Development Roadmap

> GPU foundation layer for AGNOS. Written in Cyrius. **Three backends behind one
> public API**: wgpu-native (cross-vendor default), native AMD (amdgpu DRM /
> GFX9 / PM4), and native NVIDIA (nouveau DRM, Turing/SM75). Baseline:
> **v4.5.8**. Module/assertion/bundle counts live in the
> filesystem + `CHANGELOG.md`, not here — they go stale on every cut.

This document is **forward-looking**: every planned release is pinned below, in order.
[`CHANGELOG.md`](../../CHANGELOG.md) is the source of truth for shipped work, and shipped
sections are pruned from this file when their arc closes (v2.x pruned 2026-04-21; v3.0–v3.4
2026-06-19; v4.0–v4.0.2 2026-07-02; v4.0.3–v4.2.0 and the render tier MB1–MB5, v4.3.0–v4.3.1,
2026-11-16; v4.4.0, compilers + NVIDIA, 2026-11-17; v4.5.0, textures + language, 2026-11-17;
v4.5.1, window surfaces for soorat's port, 2026-12-03; v4.5.2, soorat's remaining filings and the
BC1 / BC3 / BC4 / BC5 encoders, 2026-12-07; v4.5.3, the deep P(-1) audit, 2026-12-07; v4.5.4, no drive-relative opens in
a Windows build, 2026-12-18; v4.5.5, wrong values from native SPIR-V kernels and KTX2 on Windows and
arm64 macOS, 2026-12-22; v4.5.6, mabda's own state across `alloc_reset()` and `alloc_push`, 2026-12-23;
v4.5.7, cyrius 6.8.6, 2026-12-29; v4.5.8, a frame's passes timed on the card, 2026-12-30).

Build and test commands, the release gate and the rules a change must meet are in
[`CLAUDE.md`](../../CLAUDE.md).

## Start here

One item lost its blocker in December 2026, waits for no release and needs no GPU to write: **S7, the
`trait Backend`** (under "Awaiting placement"). The maintainer decides first whether to do it, since v5.1
may take the indirection out.

Before it comes v4.6.0 (below), which writes to the same tables of backend functions. After both comes v5.0.

## v4.6.0 — cyrius 6.8.8, and every issue that is filed

Placed by the maintainer: on 2026-12-31 in the fold wave of cyrius 6.8.9, as v4.5.9, and on 2027-01-01 with "all mabda filed
issues"; the same day it became a minor, for it adds much public API. Nine issues. No new launcher slot, and what an existing
caller sees stays as it is. Private names, sizes and numbers are handed out at the start, because three lanes work side by side.

**First, alone:** the pin, and `src/resource.cyr`'s kept memory in a module of its own (the bundle below needs it).

**Textures and the stencil** (each was tried on a fake wgpu; what closes them is a run on a card):

- **[Arrays with smaller copies](issues/2027-01-01-arrays-with-smaller-copies.md)** on wgpu. Native AMD refuses more than one level
  with its reason, as the issue allows. Loading such arrays from files stays below, under "Mipped array / cube loads".
- **[Writing a part of a texture](issues/2027-01-01-write-part-of-a-texture.md)** on all three backends, with one way to name a region for
  writes and copies. A part of a tiled compressed texture on native AMD ships only if its run on the Cezanne is right.
- **[Blocks into a layer](issues/2027-01-01-compressed-blocks-into-a-layer.md)**: a KTX2 or DDS file into one layer of a texture, a call that
  reads only a file's size, format and levels, and copies of blocks on wgpu. A file that does not fit changes nothing.
- **[3D textures](issues/2026-12-31-no-3d-textures.md)** on wgpu: levels, slices, regions, reading back, files. Writing one from a compute
  shader stays below. The native backends refuse them.
- **[A stencil in depth buffers](issues/2027-01-01-a-stencil-in-depth-buffers.md)** on wgpu: two formats, the pass, the pipeline, a view of
  the depth alone, and the number to compare with through the launcher's slot 80. The 32-bit format asks for a feature, so it
  needs this release's launcher; the 24-bit one does not.

**The native compilers:** [the tracker of 2026-12-07](issues/2026-12-07-native-gfx9-compiler-open-limits.md), both tables. First a
simulator for each instruction set goes into the tree, with a make target: joining two halves of the trial gave wrong lanes with
no error, and only the simulators saw it. Then the control flow (a divergent `break`, `continue`, `return`), bools as masks, vector
operations, access chains of any depth, Private, Function and Workgroup memory with barriers, and the optimizations. Refused
after it: a push-constant block and the later blocks of an array of blocks, which no mabda call can supply, and values of more than
64 scalars. What the compilers lack beyond the tracker (the limit of 256 ids, `OpSwitch`, function calls, matrix products, atomics)
goes into one new issue.

**The compressors, and one notice:**

- **[DirectXTex's notice](issues/2027-01-01-the-notice-of-directxtex.md)**: the whole license text with its copyright line stands in
  `src/texture_bc7.cyr`, at the tables (the maintainer, 2027-01-01), so every bundle has it; also in a file, the README and the release. The
  places that name Mesa are read in the same change, and a table that was taken over gets its notice the same way.
- **[BC7 with an effort, and in several threads](issues/2026-12-31-bc7-with-an-effort-and-in-threads.md)**. Three runs of its
  program gave 3,276 to 3,359 other blocks of 4,096 with four threads, and 0 with its patch; texture_bc7 and texture_bcn pass.
  The patch is the start. What it leaves:
  - **The first use of the tables by two threads.** `_bc7_init` publishes its table with a plain store, and `_bcn_init` sets
    `_bcn_enc_ready` with one, so on aarch64 and riscv64 another thread can see the mark before the values.
    `_bcn_tab_publish` has the way (`atomic_cas`). Done when threads that start cold give one thread's blocks, for BC7 and for
    BC1, BC3, BC4 and BC5, on a machine of each kind, and when the comments say what threads may share.
  - Every effort in the tests: the whole search's bytes stay what 4.5.8 writes, the other two never fail a block and are
    decoded again; a partial block, a transparent one, an effort that does not exist. A bench row for each.
  - The limit at which the middle effort goes on to partitions stays mabda's own and is written down.
- **[The block compressors as a bundle of their own](issues/2026-12-31-the-block-compressors-as-a-bundle.md)**, `[lib.blocks]`.
  Its three open points, tried in a copy:
  - The names without a definition go when the kept memory of `src/resource.cyr` (`_mabda_keep` to `_mabda_kept_lost`) is a
    module of its own and `gpu_caps_supports_format` stands beside the other capability questions. The bundle is then
    error, kept, wgpu_types, texture_format, texture_bcn and texture_bc7, 144 KB for 2,707, and builds without a warning.
  - `cyrius distlib blocks` writes its `.deps` then. It took `lib/mabda.cyr` only to define those names.
  - A program that gets both has one: where the whole of mabda comes in as the stdlib's, cyrius does not vendor the small
    bundle and says so (since 6.7.22). Still to try: a game whose other library pins `dist/mabda.cyr` by its tag.
  - CI checks the bundle's bytes and builds a program on it alone, for Linux and for Windows.

**What only a card can prove**, in this order, each after the simulators are green on the same commit: on the Cezanne
`test-native-spirv-control-flow-e2e`, the new region test, `test-native-all`, then `test-gpu` through wgpu; on the NVIDIA card
`test-nvidia-spirv-compute-e2e`, `test-nvidia-all`, `test-gpu`. A wrong loop can hang a GPU, so somebody is near.

## The Long Arc

Mabda is the **public GPU API** for the Cyrius ecosystem. It shipped
first via a C shim over wgpu-native so real projects (soorat, rasa,
ranga, bijli, aethersafta, kiran) could depend on a stable,
sovereign-owned surface immediately. At v3.0 a **pure-Cyrius DRM/KMS
backend landed alongside** the C launcher path (AMD / amdgpu / GFX9);
at v4.0 a **second native backend** landed (NVIDIA / nouveau / SM75).
All coexist, selectable per consumer, so the same bench suite exercises
each. The public API does not change across backends; consumer code
stays byte-identical.

**Vendor scope of the native path.** AMD shipped native at **v3.0**
(verified on Cezanne / gfx90c; other AMD generations — GFX10/11/12,
RDNA\* — share the path but need per-generation bring-up). NVIDIA
shipped native at **v4.0** (Turing / SM75, HW-verified on a GTX 1660
SUPER / TU116; other SM families need bring-up). **Intel is tentatively
v5.0** (i915 / Xe — different ISA and command streamer). Intel hardware
continues on the wgpu backend, which remains the cross-vendor default;
AMD-on-wgpu is **deprecated** as of v4.0.1 (see the retirement policy
below).

```
  v2.0.0 → v4.5.8  ─▶  shipped — see CHANGELOG.md
  v4.6.0           ─▶  cyrius 6.8.8, and every filed issue: textures, a stencil, the native
                        compilers' tracker, the block compressors as a bundle
  v5.0             ─▶  native rendering beyond the vertex-less subset; Intel native
                        (tentative); NVIDIA wgpu path retires
  v5.1             ─▶  full wgpu retirement — wgpu-native + C launcher + the FFI
                        binding code leave the tree
  blocked upstream ─▶  WebGPU / WASM, wgpu-native's fatal errors and fixes — each lands in the
                        first mabda release after its blocker clears
```

Every item the roadmap carries is in one of these. Version numbers are the order of work,
not dates. A release that finds it needs a new launcher slot asks first: every slot forces
every consumer to rebuild its launcher copy (84 slots since 4.5.2).

Open but in no release: the texture-encoder follow-ons and everything else under "Awaiting
placement" below. They wait for a consumer's request or the maintainer's call.

### wgpu retirement policy

Wgpu retirement is **per-chipset, not all-at-once**. Each major
vendor gets a release window where wgpu and native coexist for that
vendor (so existing consumers can flip on their schedule). Once a
vendor's native backend has been in production for a release cycle
**on that vendor's hardware**, the wgpu path is first *deprecated* for
that vendor (a one-shot warning, but it still works — an escape hatch,
with an opt-in strict flag to enforce), then dropped in a later release
— but the wgpu binding stays in-tree to serve the vendors
whose native backends haven't shipped yet.

The concrete cutovers:
- **v4.0.1** — AMD wgpu **deprecated** (one-shot warning; still works by
  default; `-D MABDA_AMD_WGPU_STRICT` enforces native-only). Full
  AMD-wgpu retirement is deferred to a later release.
- **v5.0** — NVIDIA wgpu retires. NVIDIA consumers now on NVIDIA
  native. Intel still on wgpu.
- **v5.1** — Intel wgpu retires; wgpu+C path leaves the tree
  entirely. Mabda is fully native-Cyrius across every supported
  vendor.

Each retirement is gated by **(a)** that vendor's native backend
having been in production across a full release cycle, and **(b)**
every consumer that ships on that vendor having flipped. Retirement
is consumer- and vendor-driven; the version numbers above are the
target shape, not a commitment.

Everything in this roadmap prioritizes **API stability** over
**backend correctness**. The public surface is the load-bearing
contract. The FFI layer underneath is explicitly marked internal
(`@internal` header on line 1 of every FFI module) so no consumer
accidentally couples to it.

---

## v5.0 — Native Rendering; Intel Native Backend (Tentative); NVIDIA wgpu Retires

v5.0 tentatively adds Intel hardware to the native path **and**
retires the wgpu path for NVIDIA. Promoted from "tentative" on the
Intel side once a consumer or AGNOS hardware target with Intel
GPUs makes the work justified — Intel discrete (Arc) and Intel
integrated graphics (Gen12+, Xe) are different bring-up classes.

**Native rendering beyond the vertex-less subset — first, because the NVIDIA retirement
needs it.** On native AMD and NVIDIA the render tier serves a vertex-less, unbound draw into
one single-sample RGBA8 target, a cleared one-attachment descriptor pass, and its readback;
everything else is `GPU_ERR_NOT_IMPLEMENTED` (`src/backend_native_rtier.cyr`). A consumer that  #skip-lint
draws geometry (soorat, and kiran through it) cannot leave wgpu on NVIDIA until vertex fetch,
bind groups, depth, blending, MSAA, the render formats, views and copies run natively. That
needs a render-capable native shader path (a WGSL front end, or SPIR-V render lowering beside
the compute lowering), plus native BGRA8 / RGBA16F sampling and sRGB render targets (the
sRGB decode on sampling landed in 4.5.0).

Native sampling and render-pass work the 4.5.3 audit tracked here, because each needs the
render-capable native path above:
- **BC6H sampling** on native AMD, gated on an HDR (RGBA16F) render target since 3.2.3
  (`native_texfmt_sampleable`); BC1-5 and BC7 sample natively.
- **Edge-faithful normalized-UV sampling**: a UV-export VS plus an `image_sample` FS, in place
  of the unnormalized scaled FS (TS.8) whose bilinear weights and edges drift under arbitrary
  scaling.
- **Native sampleable mip chains**: on native AMD a mip chain (`gpu_texture_create_2d_fmt_mipped`,
  `_rgba8_mipped`) is LINEAR storage with no T#, so a 2+ level DDS / KTX2 load and
  `gpu_texture_load_png_mipped` / `_jpeg_mipped` cannot be bound for sampling; single-level
  loads can, since 4.5.3. It needs a T# over the levels and a per-level tiled upload for the
  compressed formats. A T# has one PITCH for every level, so a linear chain behind one keeps
  every level at the level-0 padded pitch (256-byte rows, #290), levels stacked: that changes
  `native_tex_level_offset` / `native_mip_level_offset`, `native_texture_level_va`, the
  downsample kernel's ABI (a pitch SGPR), `_native_mip_box_cpu`, `write_level` and
  `native_mipmap_e2e` (or the chain is tiled instead). When it lands, `_ktx2_generates_chain` (`src/asset_load.cyr`) takes native
  AMD RGBA8 / BGRA8 too, so a 2D KTX2 with levelCount 0 generates its chain there, as on wgpu
  since 4.5.3.
- **An in-IB render-pass clear** (a CP DMA_DATA fill of the target ahead of the draw): since
  4.5.3 the native AMD clear is a CPU fill at the pass's first draw, after the context's queued
  work is waited out, so each render node of `rg_execute_mq` is a CPU sync point (audit #42).
- **GPU mip levels for non-2x sources**: since 4.5.3 a native level whose source is not exactly
  twice its size is box-filtered on the CPU (an odd-width 4K level 0 costs about a second). A
  downsample kernel that takes the source size (USER_DATA), with its llvm-mc check and a Cezanne
  gate, moves them back to the GPU (audit #159).

**A native NVIDIA render-graph executor** (found in 4.5.0; placed here because a graph
consumer cannot leave wgpu on NVIDIA without it). `rg_execute_mq` runs native graphs on AMD only,
and `rg_build_ctx` backs transients on AMD only; on an NVIDIA context both return
`GPU_ERR_NOT_IMPLEMENTED` (until 4.5.0, `rg_execute_mq` fell into the wgpu path there). It  #skip-lint
needs NVIDIA's queue timelines and barriers under the same per-node waits, and the transient
views over one NVIDIA allocation.

**NVIDIA scanout follow-ons** (left out of 4.4.0's block-linear scope, "swizzle at present",
2026-11-16; scheduled here at the 4.4.0 cut because they need native render targets):
- **Block-linear render targets and textures**, so a frame rendered on the GPU scans out with no
  copy (zero-copy present).
- **A copy-engine present** (`native_nv_push_ce_copy_bl`, already HW-checked in
  `test-nvidia-blocklinear-e2e`) in place of the CPU swizzle, which costs about 15 ms a frame
  at 1440p (5.9 ms at 1080p).

**Intel — likely scope.** Same shape as v4.0 NVIDIA, retargeted:

- **`src/backend_intel.cyr`** filling the `Backend` slots.
- **Submission path.** i915 (legacy) or Xe (new). Choice is a v5.0
  design-spike question; Xe is the strategic target if it's stable
  enough by then.
- **Shader ISA.** Gen ISA. WGSL → Gen lowering separately scoped;
  pre-compiled bring-up first.
- **`MABDA_BACKEND_KIND` gains `BACKEND_KIND_INTEL`.**
- **ADR 008** — Intel native, proposed during v5.0 design.

**Exit criteria** — same shape as v4.0 NVIDIA, against Intel
hardware. **NVIDIA wgpu retirement** at v5.0 ship: every
NVIDIA-using consumer has been on the NVIDIA native backend in
production across a full v4.x release cycle (N9, in 4.4.0, is what
lets a compute consumer get there; native rendering, above, a drawing one). NVIDIA-specific wgpu wiring is removed
(the binding stays in-tree for Intel until v5.1). **If Intel native
slips past v5.0**, the NVIDIA retirement still ships at v5.0.

---

## v5.1 — Full wgpu Retirement

The last cutover: the Intel wgpu path retires, and with it the entire
wgpu+C scaffolding leaves the tree. Mabda is fully native-Cyrius
across every supported vendor.

**Scope**
- **Retire Intel wgpu wiring.** Conditional on Intel native (v5.0)
  having been in production for a full release cycle on Intel
  hardware. If v5.0 didn't actually ship Intel native, v5.1 doesn't
  ship either — the version is a placeholder for that completion.
- **Remove `src/wgpu_*.cyr`, `src/backend_wgpu*.cyr`,
  `deps/wgpu_main.c`, `deps/wgpu-native/`.** The 84-slot wgpu fn
  table and its shims go away.
- **Remove the `Backend` indirection**, optionally — a design
  decision at the time, gated on whether multi-vendor per-binary
  becomes a real requirement.
- **macOS / Windows.** v5.1 forecloses cross-OS support unless a
  non-wgpu story for them exists. AGNOS-on-Mac is not a current
  goal; a consumer needing cross-OS after v5.1 stays on the
  v3.x–v5.0 wgpu line.

**Gate.** All three must hold:

1. Every vendor mabda supports has a native backend in production
   on its target hardware (AMD ✓ at v3.0, NVIDIA ✓ at v4.0, Intel
   ✓ at v5.0 if it shipped).
2. Every consumer (soorat / rasa / ranga / bijli / aethersafta /
   kiran) is running native on every chipset they target.
3. No new consumer has joined that requires a chipset the native
   path doesn't yet cover.

---

## Blocked upstream — each lands in the first mabda release after its blocker clears

- **WebGPU / WASM target** — needs the Cyrius WASM backend in the compiler.
- **wgpu-native fatal errors** (4.5.3 audit #1010) — on the pinned v29.0.1.1 a device loss, or a
  validation error wgpu raises at submit, aborts the process: `handle_error_fatal` runs in
  `wgpuQueueSubmit`, `wgpuDevicePoll`, `wgpuBufferGetConstMappedRange`, `wgpuSurfaceConfigure`,
  `wgpuSurfaceGetCurrentTexture` and the device's drop. Blocked on wgpu-native PRs #641 / #650
  (open) and wgpu #10593 (v30 only). When the pin reaches a release with them: map a lost device
  to `GPU_ERR_DEVICE_LOST` on wgpu, retire the "a lost device still aborts" wording (CLAUDE.md,
  README, `docs/guides/integration.md`, `docs/architecture/overview.md`) and its check-doc-claims
  rows, and add a HW gate that loads a Vulkan layer answering `VK_ERROR_DEVICE_LOST` (PR #650's
  `tests/device_lost/layer`). The `mapped == 0` fallbacks after `GetConstMappedRange`
  (`backend_wgpu.cyr`, `buffer.cyr`) are dead on v29.
- **wgpu-native fixes still to come** (4.5.3 CVE sweep): wgpu-native v29.0.1.1 builds on
  wgpu-core / naga 29.0.3, which lack the fixes for CVE-2026-135500 (total `var<workgroup>`
  storage and override-sized workgroups are not validated; wgpu #9732 / #10430), the naga
  panics that abort the process on shader input (wgpu #10451, #10897, #9957), the inlined-size
  limit (wgpu #11044) and the mapped-buffer use-after-free on a lost device (wgpu #10593).
  wgpu-native #638 (an unsubmitted command buffer is never dropped; PR #649) leaks what a refused
  frame referenced. Each lands with a wgpu-native release built on wgpu 31 or later (#11044 is
  unreleased); mabda screens what it can until then (the source screens of 4.5.3, audit #1001 /
  #1002, for CVE-2026-124921). Blocked on that release; then bump the launcher's wgpu-native.
  The same bump repairs what 4.5.8 met in pass timestamps: wgpu 30 tracks which queries were
  written (wgpu #3993) and drops a refused pass's end stamp, so `_wgpu_drop_end_stamp` can go;
  wgpu 31 takes the begin stamp at the top of the pipeline, so the guide's "take the median"
  can be weighed again. The written bytes stay: they make a pass left out read 0.

New work lands in the release it belongs to, or here with its blocker named. Before calling
anything hardware-blocked, check the box (`lspci`): the dev box's GPU has been swapped between
vendors.

## Awaiting placement — open work with no blocker and no release yet (most of it found by the 4.5.3 audit)

Each is tracked here until the maintainer places it in a release (the source comments point
at these names):
- **S7: a `trait Backend`** for the hand-rolled `backend_get_slot` / `BACKEND_SLOT_*` dispatch. Its
  blocker cleared: cyrius has checked `dyn` since 6.7.8, and a `b: dyn Backend` parameter over two
  implementations builds and runs on 6.8.0. It is an internal refactor of every backend call, and
  v5.1 may take the indirection out, so whether and when to do it is the maintainer's call.
  If yes, the first step is to move one group of slots and time a call before and after.
  `backend_get_slot` answers 0 for a null backend or an unfilled slot, and callers turn that into an
  error code: keep that path. Done when a backend that lacks a method no longer compiles, the refusal
  tests still pass, and no bench row is slower than its noise.
- **Texture-encoder follow-ons** (4.5.0 shipped BC7 and 4.5.2 BC1 / BC3 / BC4 / BC5; the decision is
  in `issues/archived/2026-10-13-gpu-texture-compression-encoder.md`): an **ASTC encoder**, which the
  Cezanne's texture unit cannot check (it does not sample ASTC), so a reference decoder would be
  the only check; a **GPU compute encoder**, checked against the CPU reference, if it pays; **KTX2
  supercompression *encode***; and a **BC1 cluster fit** (about 1 dB on photographs).
- **Legacy bitmask DDS**: a legacy uncompressed (bitmask, non-FourCC) DDS such as A8R8G8B8 /
  X8R8G8B8 is refused (`GPU_ERR_CONTAINER_PARSE`, with a reason naming the layout). Loading one
  means reading its DDPF_RGB bit count, channel masks and byte order into an RGBA8 / BGRA8
  upload (`_dds_parse`).
- **Mipped array / cube loads**: a DDS or KTX2 array or cube with more than one level is refused
  (`GPU_ERR_FORMAT_UNSUPPORTED`). wgpu can hold a mipped cube (`gpu_texture_create_cube`'s
  mip_count, 4.3.1), and a mipped array from v4.6.0 on. Left are the loader's per-level span
  pre-pass (KTX2 is level-outer, DDS face-outer), and on native AMD a mipped create and layered
  writes past level 0.
- **Writing a 3D texture from a compute shader**: v4.6.0 makes 3D textures that are read. kiran's request
  leaves this "only when somebody asks".
- **wgpu block-compressed readback**: `gpu_texture_read` of a BC / ETC2 / ASTC texture on wgpu
  returns `GPU_ERR_NOT_IMPLEMENTED`; `_wgpu_tex_read_sub` needs a block-row un-pad (audit
  2026-06-15 T#1). The wgpu path leaves the tree at v5.1.
- **wgpu mip blit for RGB10A2 / R8 / R16F** (the blit cache from 5 formats to 8; audit #111):
  4.5.2 kept them out of the blit (soorat's L30), and taking them needs the wgpu hardware gate.
  A 2D KTX2 with levelCount 0 in those formats then generates its chain on wgpu too
  (`_ktx2_generates_chain` follows `_wgpu_blit_index`).
- **Native AMD odd render targets** (audit #292 / #446): the viewport half extents are f64 since
  4.5.3, exact for an odd side, but `native_rt_create_2d_rgba8`,
  `_backend_native_render_target_create_2d_rgba8`, `_native_rt_attachment_check` and
  `_rg_native_validate` (`src/render_graph.cyr`) still refuse an odd width or height
  (`GPU_ERR_TEXTURE_DIMENSION`, reason recorded) until an odd target is proven on the Cezanne: a
  full-coverage readback of 255x255 and of an odd width (e.g. 51x41), corner `(w-1, h-1)` and the
  CB's linear `CB_MRT0_EPITCH` (the padded row pitch in texels - 1 since 4.5.3, #290) included;
  `programs/native_npot_target_e2e.cyr` is the even-width pattern to extend. Then drop the checks, invert
  `test_native_rt_create_rejects_odd_dims` and the refusal tests, and remove the constraint from
  `docs/guides/native-migration.md`. Native NVIDIA takes odd sides since 4.5.3.
- **Native KMS mode selection** (audit #446): both native surfaces set the first connected
  connector's preferred (EDID) mode and, since 4.5.3, refuse any other size
  (`GPU_ERR_SURFACE_CONFIG`, both sizes recorded; `native_kms_first_connected_mode` reads the size
  without DRM master). Choosing another listed mode by `(w, h)`, or another connector, needs the
  connector's mode list carried to SETCRTC and the frame buffers sized to that mode
  (`native_kms_pick_preferred_mode` is the only selection today). Proving it needs DRM master on
  the Cezanne and on chew.
- **Native multi-GPU device selection** (audit #256): the native contexts open
  `/dev/dri/renderD128`, and `gpu_surface_configure_native_logind` takes card0, else card1,
  whichever logind grants first; when card0 is another GPU or a KMS-only device (simpledrm, ast,
  vkms) the configure fails and card1 is never tried. The fix chooses the render node and the
  card by device identity before any TakeDevice (the minor whose `/sys/dev/char/226:N/device`
  resolves to the render node's PCI device; on NVIDIA, `native_nv_open_card_node`'s
  driver-checked index), and never takes or modesets a card that is not the context's GPU. CPU
  test: the loop factored as `_logind_try_cards(ctx, slot, take_fn, release_fn)`. Its HW gate
  needs a two-GPU box (neither the Cezanne nor chew is one).
- **Native NVIDIA configure on an unbound connector** (audit #257): 4.5.3 (#247) replaced its
  `crtc_ids[0]` default with `_nv_pick_idle_crtc` (an idle CRTC the connector's encoders can drive);
  AMD's `_kms_unbound_crtc_via` takes a free encoder and a CRTC with `mode_valid` 0. Share one
  policy after re-checking on chew.
- **One connector walk for the native surfaces** (audit #261): the first-CONNECTED walk and the
  preferred-mode pick are written three times (`native_kms_first_connected_mode`, the modeset's
  `_kms_pick_output_via` + `_kms_pick_mode_via`, `_backend_nvidia_surface_configure`). A
  behaviour-preserving split: `_kms_first_connected(fd, state, meta)` and
  `_kms_preferred_mode(fd, conn_id, out)`, each backend's CRTC policy kept at its call site; CPU
  test: the query and the modeset pick agree on one fake connector list.
- **Native robust buffer access** (audit #1008): the native compilers emit plain FLAT / LDG / STG
  accesses with the index unchecked, and a binding passes only its address, so a kernel that
  indexes past a buffer reaches the context's other objects (documented at
  `gpu_shader_module_create_spirv` since 4.5.3). Closing it needs every binding's size (a
  `(handle, va, size)` entry, or sizes derived from the records) and a clamp or
  ReadZeroSkipWrite in `spirv_lower` behind a robust flag; widening the shared binding entries
  touches the wgpu slot, the programs and ranga, and the AMD USER_DATA binding cap.
- **Native SDMA buffer copies above 584 MiB** (audit #295): one copy is 146 `COPY_LINEAR` packets
  of 4 MiB in one 4096-byte IB slice; a longer one is refused (`GPU_ERR_BUFFER`, reason recorded
  since 4.5.3). A multi-submission split (a window loop in `_backend_native_buffer_copy`, with a
  queue wait per window so the slice is not rewritten in flight) lifts the limit; it needs a
  >584 MiB HW leg in `programs/native_sdma_copy_e2e.cyr`. wgpu caps a buffer at 256 MiB, so no
  portable copy reaches it.
- **Native errno map** (audit #278, `src/backend_native_amdgpu.cyr`): whether a compute wait's
  timeout (ETIME / ETIMEDOUT, today `GPU_ERR_SURFACE_TIMEOUT`) and a missing syncobj (ENOENT,
  today `GPU_ERR_ADAPTER_NOT_FOUND`) get `GPU_ERR_*` codes of their own. New codes are additive
  public API and need a minor; v4.6.0 is one, and nobody has placed it there.
- **Removals 4.5.3 deprecated** (a removal is breaking, so v5.0 at the earliest): the unused
  native primitives `native_cs_submit`, `native_bo_create_vram` and `native_probe_device` (audit
  #280), and `native_pm4_context_control` with `IT_CONTEXT_CONTROL`; and, internal, the
  vestigial MIR block record (audit #327 / #411: `mir_finalize_block0`, `mir_block_*`,
  `MIR_BLOCK_REC`, the MirMod +24 slot and `mir_mod_init`'s `blocks, blocks_len` arguments, about
  157 test and 20 program call sites) with the ptr record's unused `const_off` / `dynamic` fields,
  unless the FLAT immediate offset lands first (v4.6.0 takes it).

---

## Architectural Decisions

| ADR | Decision |
|-----|----------|
| [001](../adr/001-gpucontext-public-fields.md) | GpuContext uses accessor functions (`load64` at fixed offsets) |
| [002](../adr/002-runtime-alignment-validation.md) | Runtime alignment check for uniform buffers (bitwise AND) |
| [003](../adr/003-fixed-vertex-types.md) | Fixed vertex types, manual layout, no codegen |
| [004](../adr/004-c-launcher-ffi.md) | C launcher with function table for wgpu-native FFI — coexists with the native backends; leaves the tree at v5.1 |
| [005](../adr/005-public-api-surface-marking.md) | Public API surface marking (`# @public` / `# @internal`) — the stability boundary that holds across backends |
| [006](../adr/006-native-cyrius-gpu-backend.md) | Native Cyrius GPU backend via DRM/KMS — a second backend alongside ADR 004 (AMD v3.0, NVIDIA v4.0); wgpu deprecates/retires per-chipset (AMD **deprecated** at v4.0.1, NVIDIA retires at v5.0, Intel/full at v5.1) |
| [007](../adr/007-nvidia-native-kernel-path.md) | NVIDIA native kernel path (nouveau DRM, SM75 SASS) — the per-vendor expansion of ADR 006 (shipped in v4.0) |
