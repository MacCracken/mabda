# Architecture Overview

## What Mabda Is

Mabda is a GPU foundation library written in Cyrius. As of v4.0 it owns
**three GPU backends behind one public API**: the wgpu-native FFI boundary
(the cross-vendor default), a pure-Cyrius DRM/KMS **native AMD** backend
(direct `amdgpu` ioctls, GFX9 PM4, and — as of the v3.2.x arc — an in-tree
SPIR-V→GFX9 compute compiler), and a pure-Cyrius **native NVIDIA** backend
(nouveau DRM, clc597 push, SM75 SASS — added at v4.0). As of **v4.0.1** the
AMD route through wgpu is **deprecated** — an AMD adapter still works but gets a
one-shot deprecation warning (`gpu_context_from_preinit` vendorID guard), and
`-D MABDA_AMD_WGPU_STRICT` enforces native-only; the wgpu binding stays for
NVIDIA + Intel and full retirement is deferred. It provides shared GPU infrastructure so
every AGNOS consumer builds on one consistent base instead of duplicating
device management, buffer creation, and pipeline setup; the backend choice
is invisible to consumer code (the `@public` API is byte-identical across
all three, routed through an `@internal` `Backend` slot table).

## Module Map

```
┌─────────────────────────────────────────────────────────┐
│ Consumers: soorat, rasa, ranga, bijli, aethersafta, kiran│
└─────────────────┬───────────────────────────────────────┘
                  │
┌─────────────────▼───────────────────────────────────────┐
│ mabda (@public API + @internal FFI / backend modules)    │
│                                                          │
│  Core:      error, color, capabilities, context,         │
│             profiler, resource, debug                     │
│  Buffers:   buffer, typed_buffer, compute, gpu_timestamps,│
│             shader_cache, pipeline_cache, bind_group_cache│
│  Graphics:  vertex, blend, sampler, depth, texture,       │
│             texture_format, bind_group, instancing,       │
│             asset_format, asset_load                      │
│  Render:    render_target, render_pipeline, render_pass,  │
│             render_graph, surface, surface_v3, queue       │
│                                                          │
│  @internal Backend slot table → routes every @public call │
│  to ONE backend below (native = AMD or NVIDIA; same shape):│
└──────────┬──────────────────────────────────┬───────────┘
           │ wgpu fillers                      │ native AMD/NVIDIA fillers
┌──────────▼─────────────────────┐ ┌──────────▼───────────────────────┐
│ wgpu-native C API (v29) via a   │ │ direct amdgpu DRM ioctls (no      │
│ 84-slot fn table; C launcher    │ │ libdrm): GFX9 PM4 + GEM/syncobj/CS │
│ (deps/wgpu_main.c); C shims for │ │ + KMS; SPIR-V→GFX9 compute compiler│
│ by-value / float args           │ │ (gfx9_encode/spirv_parse/mir/      │
│                                 │ │ spirv_lower/gfx9_isel/regalloc/    │
│                                 │ │ waitcnt/abi/compile)               │
└──────────┬─────────────────────┘ └──────────┬───────────────────────┘
           │                                   │
┌──────────▼─────────────────────┐ ┌──────────▼───────────────────────┐
│ Vulkan / Metal / DX12 driver    │ │ Linux amdgpu kernel driver (AMD)  │
└─────────────────────────────────┘ └───────────────────────────────────┘
```

> The diagram shows the **wgpu-vs-native** split. The native column now has
> **two** backends: **AMD** (amdgpu DRM, shown) and **NVIDIA** (nouveau DRM /
> clc597 push / SM75 SASS — added at v4.0), for three backends total. As of
> **v4.0.1** an AMD adapter on the wgpu column is **deprecated** — it still works
> with a one-shot warning (`-D MABDA_AMD_WGPU_STRICT` →
> `GPU_ERR_AMD_WGPU_DEPRECATED` to enforce); wgpu still serves NVIDIA + Intel.

## Flat Layout

```
src/   (the domain modules + lib.cyr, annotated below; the filesystem is authoritative)
├── lib.cyr              — single include chain (stdlib + domain modules)
├── error.cyr, color.cyr, capabilities.cyr, profiler.cyr, resource.cyr, debug.cyr
├── @internal kept.cyr   — memory that outlives alloc_reset() and every alloc_push scope (4.5.6)
├── the render tier (v4.3.0 MB1; v4.3.1 MB2-MB5) — what a geometry renderer draws through:
│   gpu_types.cyr        — public names for the constants gpu_* calls take (WebGPU v29 values)
│   error_scope.cyr      — error scopes + uncaptured-error takes (the error channel)
│   gpu_bind.cyr         — bind group layouts, bind groups, sampler objects
│   gpu_pipeline.cyr     — the render pipeline descriptor, with its depth and stencil state
│   gpu_draw.cyr         — draw-time calls (buffers, bind groups, indexed draws, viewport, scissor)
│   gpu_target.cyr       — render targets (depth, sRGB, BGRA, RGBA16F; MSAA), the pass descriptor,
│                          texture views, texture copies, render-target readback (4.3.1); the stencil
│                          of a pass, views of the depth or the stencil alone (4.6.0)
│   gpu_compute_tier.cyr — compute pipelines from a descriptor, compute passes (4.3.1)
│   surface_v3.cyr       — + Wayland window surfaces: capabilities, configure, frames, resize (4.3.1);
│                          a surface of its own per window, alpha modes (4.5.1)
│   @internal backend_wgpu_rtier.cyr — the wgpu slots, descriptors built in a per-context scratch block
│   @internal backend_wgpu_target.cyr — wgpu targets, descriptor passes, views, copies, mip blits (4.3.1),
│                          the stencil's half of a pass (4.6.0)
│   @internal backend_wgpu_ctier.cyr — wgpu compute tier + gpu_compute_dispatch (4.3.1)
│   @internal backend_wgpu_surface.cyr — wgpu Wayland surfaces (4.3.1); window surfaces that own
│                          their WGPUSurface, configure_of with an alpha mode (4.5.1)
│   @internal backend_native_rtier.cyr — the native backends' subset (vertex-less, unbound draws;
│                          one RGBA8 target, a cleared descriptor pass, readback)
├── context.cyr          — GpuContext (wgpu instance/adapter/device/queue OR
│                          native fd/ctx_id/BO handles, dual-interpreted)
├── buffer.cyr, typed_buffer.cyr, gpu_timestamps.cyr, compute.cyr
├── shader_cache.cyr, pipeline_cache.cyr, bind_group_cache.cyr
├── vertex.cyr, blend.cyr, sampler.cyr, depth.cyr, bind_group.cyr
├── texture.cyr          — textures: 2D, arrays, cubes, 3D (4.6.0); whole writes, a region (4.6.0), reads
├── texture_format.cyr   — the MABDA_TEXFMT_* ids, their blocks and sizes; the rule for regions (4.6.0)
├── render_target.cyr, render_pipeline.cyr
├── asset_format.cyr     — container format ids (VkFormat / DXGI) → MABDA_TEXFMT_*
├── texture_bc7.cyr      — BC7 block decode + the CPU reference encoder (4.5.0); its image
│                          loops are texture_bcn.cyr's (4.5.3)
├── texture_bcn.cyr      — BC1 / BC3 / BC4 / BC5 decode + CPU reference encoders (4.5.2), and
│                          the BC image loops BC7 shares (_bc_encode_image / _bc_decode_image, 4.5.3)
├── asset_load.cyr       — DDS / KTX2 container loaders, a file's header, a file into a layer (4.6.0);
│                          PNG / JPEG via chitra
│                          (`-D MABDA_PNG` / `-D MABDA_JPEG`; untrusted input); KTX2
│                          zstd / zlib levels via decoders the consumer registers
├── render_pass.cyr, render_graph.cyr, queue.cyr, surface.cyr, surface_v3.cyr, instancing.cyr
├── @internal wgpu FFI:  wgpu_types.cyr, wgpu_descriptors.cyr, wgpu_ffi.cyr
├── @internal backend:   backend.cyr, backend_wgpu.cyr, backend_native.cyr,
│                        backend_native_amdgpu.cyr, backend_native_pm4.cyr,
│                        backend_native_shaders.cyr, backend_native_kms.cyr
├── @internal NVIDIA native (v4.0):
│                        backend_nvidia.cyr         — Backend-slot integration
│                        backend_nvidia_nouveau.cyr — nouveau DRM ioctl wrappers
│                        backend_nvidia_push.cyr    — pushbuffer / method-stream builders
│                        backend_nvidia_qmd.cyr     — Turing compute QMD builder
│                        backend_nvidia_sass.cyr    — pre-compiled SM75 SASS programs
│                        backend_nvidia_tex.cyr     — Turing TIC/TSC descriptor builders,
│                                                     block-linear scanout layout (4.4.0)
├── @internal SPIR-V→GFX9 compiler (v3.2.x): gfx9_encode.cyr, spirv_parse.cyr,
│                        mir.cyr, spirv_lower.cyr, gfx9_isel.cyr,
│                        gfx9_regalloc.cyr, gfx9_waitcnt.cyr, gfx9_abi.cyr, gfx9_compile.cyr
└── @internal SPIR-V→SM75 compiler (v4.4.0, N9): the same front end and MIR, then
                         sm75_encode.cyr (instruction encoder + control words),
                         sm75_isel.cyr (selection, predicates, BSSY/BSYNC, f64),
                         sm75_regalloc.cyr, sm75_compile.cyr (scheduling + driver)
```

Stdlib includes live **only** in `src/lib.cyr`. Domain modules are
flat (zero transitive includes), which is what makes `cyrius distlib`
concatenate them into a compile-clean `dist/mabda.cyr`.

One file is outside the core: `src/wlclient.cyr` (4.5.1), the Wayland client the MB5 e2e program
uses, shipped as the support bundle `dist/mabda-wlclient.cyr` (`[lib.wlclient]`, `cyrius distlib
wlclient`) for consumers' tests and examples. `src/lib.cyr` does not include it: consumers own
their windows.

`dist/mabda-blocks.cyr` (`[lib.blocks]`, 4.6.0) is a part of the core: `error`, `kept`, `wgpu_types`,
`texture_format`, `texture_bc7` and `texture_bcn`, for a program that compresses textures and has no
graphics card in mind. Those six may call each other and the stdlib, nothing else of `src/`. `make
check-bundles` compiles each bundle on its own, and takes no warning.

## FFI Architecture

Cyrius cannot call C functions directly (no extern declarations).
Instead:

1. **C launcher** (`deps/wgpu_main.c`) initializes libc, selects the
   Vulkan backend via `WGPUInstanceExtras { backends = Vulkan }`
   (the default `All` crashes on headless boxes — see v2.4.2), and
   creates the GPU context pre-Cyrius.
2. **Function table** — C populates an array of `FN_COUNT` function
   pointers (84 since 4.5.2: wgpu entry points plus launcher shims)
   covering buffer / shader / pipeline / texture / render pass / render
   pipeline / surface / timestamp query / copy operations, and reports the
   count through the weak `mabda_wgpu_launcher_slots` (4.3.0), so a call
   whose slot an older launcher lacks fails with `GPU_ERR_FFI_SYMBOL` (or
   its documented null result) instead of reading past the table.
3. **Cyrius code** receives the table pointer and calls functions
   via `fncall0` .. `fncall8` for scalar-arg entry points (never
   `fncallN` with a struct-by-value / float arg — see next section).
4. **Struct-packing shims** handle wgpu calls where the C callee
   takes a struct-by-value / float / variadic argument (NOT by arg
   count). Cyrius allocates a packed-args struct and calls the shim
   via `fncall2(shim_fp, subject_handle, args_ptr)`; the shim unpacks
   in C.
5. **Callback wrappers** handle wgpu functions that pass callback
   descriptors by value (request-adapter / request-device /
   buffer-map-async).
6. **Errors** (4.3.0) — the launcher gives the device an uncaptured-error
   callback that records instead of panicking, mabda scopes its own creates
   and the finish shim drops an invalid command buffer, so a validation
   error returns a `GPU_ERR_*`. Errors wgpu-native itself hands to
   `handle_error_fatal` still abort the process: a lost device at the next
   submit or poll, and a validation error raised at submit. The native
   backends return `GPU_ERR_DEVICE_LOST` instead.

```
C main() → _cyrius_init() → alloc_init() → preinit_gpu(Vulkan) → mabda_main(fn_table, preinit)
                                                                       │
                                                                       ▼
                                                         fncall2(_fp(8), device, desc)
                                                                       │
                                                                       ▼
                                                      wgpuDeviceCreateBuffer(device, desc)
```

## Object Mode Compilation

Cyrius `.o` files are linked with gcc against wgpu-native. Every wgpu
integration program (the Makefile's `WGPU_GATES`, plus
`surface_wayland_e2e`, which needs a compositor) and the benchmark
program (`benchmarks`) use this path: each `build/<name>` rule links
`build/<name>.o` with `deps/wgpu_main.o`. The rest of the library runs
through `cyrius test` / `cyrius bench` / `cyrius build` directly.

```
programs/render_graph_e2e.cyr → printf 'object;\n' | cycc → build/render_graph_e2e.o
build/render_graph_e2e.o + deps/wgpu_main.o + libwgpu_native.a → gcc → build/render_graph_e2e
```

Key requirements (all validated in v2.4.x runtime sweep):

- `_cyrius_init()` must be called before any Cyrius functions
  (initializes enums / globals).
- `alloc_init()` must be called after `_cyrius_init()` (init resets
  global state).
- Symbol clashes (`memcpy`, `memset`, `strlen`, `strstr`, …) resolved
  via `objcopy -L <sym>` (Makefile's `LOCALIZE_SYMS`). `strstr` was
  added to the list in v2.4.2 after it was found interposing libc's
  strstr and crashing Mesa's driver-string probing.

For non-GPU modules, `cyrius build programs/smoke.cyr` or
`make test` (globs `tests/tcyr/*.tcyr`, one suite per domain) drives
everything; no object mode, no C linker.

## Struct-Packing Shim Pattern

The historical framing of this was "fncall6 + wgpu crashes"; cyrius
6.3.26 settled it. Two things were conflated:

- **Real, permanent**: wgpu entry points that accept a **struct-by-value**
  (most descriptor-taking functions), a `float`/`double`, or are variadic
  require the callee to read fields from places Cyrius's register-only
  `fncallN` doesn't set up (SysV §3.2.3 / AAPCS64 §B.4 aggregate rules;
  xmm/v regs for floats). Those need a C shim.
- **Misdiagnosis, now retired**: "6+ i64 args" / "7+ params" were never
  the problem. cyrius `fncall0..fncall8` are correct for all-scalar args;
  the apparent crashes were a TLS/`%fs` init fault (a stack-protected C
  callee reads its canary from `%fs:0x28`) the glibc C launcher already
  prevents. The all-scalar wrappers `copy_buffer_to_buffer` /
  `queue_write_texture` / `resolve_query_set` / `buffer_map_sync` were
  un-shimmed at v4.0.2 and now call the raw wgpu functions directly via
  `fncall6`.

A struct-packing shim accepts `(subject_handle, struct_ptr)` and unpacks in
C; Cyrius invokes it via `fncall2`. The **struct-packing** shims in
`deps/wgpu_main.c` (slot numbers are the function table's):

- `wgpu_shim_command_encoder_begin_render_pass(encoder, WgpuBeginPassArgs*)`
  (slot 58) — v2.4.3; packs the render-pass descriptor + color-attachment array.
- `wgpu_shim_command_encoder_copy_texture_to_buffer(encoder, WgpuCopyTexToBufArgs*)`
  (slot 64) — v2.4.3; packs src `WGPUTexelCopyTextureInfo` + dst
  `WGPUTexelCopyBufferInfo` + `WGPUExtent3D`.
- `wgpu_shim_render_pass_set_viewport(pass, const float*)` (slot 70, 4.3.0) —
  the six `float`s, written by Cyrius as f32 into a 24-byte block.

The shims that take scalar arguments and build the by-value or chained C
argument themselves:

- `wgpu_shim_pop_error_scope` (slot 74, 4.3.0) — the pop's callback info goes
  by value; with `wgpu_shim_take_uncaptured_error` (slot 75), which hands over
  what the launcher's uncaptured-error callback recorded, it is the error channel.
- `wgpu_shim_instance_create_surface_wayland` (slot 78, 4.3.0) — the chained
  Wayland surface descriptor.
- `wgpu_shim_surface_get_capabilities` (slot 79, 4.3.0) — copies the
  capabilities into a 168-byte block the caller owns, then frees wgpu's arrays
  (`wgpuSurfaceCapabilitiesFreeMembers` takes the struct by value).
- `wgpu_shim_debug_op` (slot 80, 4.3.0) — the nine debug-group / marker calls
  through one slot; each label goes as a `WGPUStringView` by value. Since 4.6.0 it
  also sets the number of the stencil on a render pass (`op` 256 + number), so that
  this call needs no slot of its own. An older launcher answers -1 to such an `op`.
- `wgpu_shim_adapter_get_info` (slot 36, 4.5.3) — copies the adapter's four
  strings into launcher-owned buffers, then frees wgpu's
  (`wgpuAdapterInfoFreeMembers` takes the struct by value).

(The launcher also carries shims that are neither: the callback bridges for
request-adapter / request-device / device-poll (slots 1 / 2 / 39), the natural
6-arg async→sync `wgpu_shim_buffer_map` (slot 10), the label-taking create /
finish command encoder (slots 26 / 29; the finish runs in an error scope since
4.3.0), the single-buffer queue-submit (slot 35), the timestamp-period
reinterpret (slot 43) and the raw-SPIR-V passthrough (slot 66, which mabda no
longer calls since 4.5.3). `docs/stdlib-integration.md` section 3 walks the
whole list.)

Any future wgpu entry that takes a struct-by-value (most descriptor
parameters), a float, or is variadic should follow the same pattern —
the ABI handshake is what matters, not the arg count.

## Data Flow: Compute

```
1. gpu_context_from_preinit(ptr)            → GpuContext (instance/adapter/device/queue)
2. wgpu_buffer_descriptor(...)              → C struct on heap
3. wgpu_device_create_buffer(d, desc)       → WGPUBuffer handle (opaque i64)
4. wgpu_queue_write_buffer(q, b, 0, data, size)  → data uploaded to GPU
5. compute_pipeline_new(d, wgsl, "main", n) → ComputePipeline (pipeline/bgl/layout),
                                              or 0 when wgpu refuses it (the reason in
                                              gpu_last_error_message)
6. compute_dispatch(d, q, cp, bg, dims_xyz) → GPU execution (dims is 12-byte u32 triple)
7. read_buffer(d, q, b, size)               → heap-allocated copy of GPU data, or 0
```

## Data Flow: Render

```
1. render_pipeline_create_simple(device, module, color_format)  → RenderPipeline
   (full-screen-triangle path; no vertex buffers, no depth, no MSAA, no blend)

Render pass construction:
2. rpb_pass_new()                           → RenderPassBuilder
3. rpb_pass_color(b, view, clear_color)     → attach color target (72-byte entry)
4. rpb_pass_depth(b, depth_view)            → attach depth (optional)

Render pass execution:
5. enc = wgpu_device_create_command_encoder(device, label)
6. pass = rpb_pass_begin(enc, b)            → opens the pass via the shim
7. wgpu_render_pass_encoder_set_pipeline(pass, rp)
8. wgpu_render_pass_encoder_draw(pass, verts, 1, 0, 0)
9. wgpu_render_pass_encoder_end(pass)
10. wgpu_render_pass_encoder_release(pass)
11. cmd = wgpu_command_encoder_finish(enc, label)
12. wgpu_queue_submit_one(queue, cmd)
```

The v29 render-pipeline descriptor layout lives in the header
comment of `src/render_pipeline.cyr` (168 bytes). The render-pass
color-attachment layout is 72 bytes (v29 — adds `nextInChain` at
offset 0; v2.4.3 fixed a pre-v29 layout bug).

## Textures: one way to name a region (4.6.0)

A write and a copy name what they touch in the same way: a level, then `x, y, w, h` in texels, then
`z` and `d`, which count layers, faces or slices. `_tex_region_check` and `_tex_copy_axis` in
`src/texture_format.cyr` are the whole rule, compressed blocks and cut edges included. They are arithmetic
alone and know no backend.

```
1. gpu_texture_write_rect / _write_box (src/texture.cyr)   the public call
2. _gpu_texture_info          size, format, levels, layers and slices from the texture (48 bytes)
3. _tex_region_check          inside of the level, on whole blocks, n is the tight size
4. slot 680, a region request the backend writes it, and refuses only what it alone cannot do
```

A file goes into a layer (`gpu_texture_load_ktx2_into`, `src/asset_load.cyr`) in this order: read the header,
compare it with the texture, check and unpack every level, and only then write. So a file that is refused
changes nothing.

## The SPIR-V compilers and their simulators

One front end (`spirv_parse`, `spirv_lower`) makes MIR from a module. Each card then has its own selection,
register allocation, waits and encoder (`gfx9_*`, `sm75_*`). `make check-spirv-sim` (4.6.0) runs the programs of both on a
simulated card without a GPU: every kernel in `tests/spirv/control_flow/`, and random ones in SPIR-V and GLSL.
`scripts/spirv_sim/gfx9.py` and `sm75.py` also stop a program for what a card now and then forgives, for instance
a load that is read before it has arrived. They know what mabda believes of the hardware. So they find wrong code
and not a wrong belief, which is what the gates on the cards are for. A wrong loop can hang a GPU, so the
simulators come first.

## Data Flow: Render Graph (v2.5.0)

For frames with multiple passes (compute + render + copy), the
render graph collapses everything into a single command encoder:

```
1. g = rg_new()
2. rg_add_compute(g, cp, bg, dims_xyz, label)            → node_id
3. rg_add_render(g, pass_builder, pipeline, verts, label) → node_id
4. rg_add_copy_tex_buf(g, packed_args_72B)               → node_id
5. rg_add_transient_buffer(g, size, usage, label)        → res_id
6. rg_node_writes(g, node_id, res_id) / rg_node_reads(...)
7. rg_build(g, device)        → toposort + allocate transient handles
8. rg_execute(g, device, queue) → ONE encoder, ONE submit
9. rg_release(g)              → release transient handles
```

On native AMD (4.5.0), step 7 is `rg_build_ctx(g, ctx)` and step 8 `rg_execute_mq(g, ctx)`:
the transients become views into one GTT allocation (shared bytes with `rg_aliasing(g, 1)`),
and each node is submitted on its queue's ring after waits for its producers and for every
queue that used a slot it reuses.

A node that uses a transient is added with 0 in its place and given the handle after the build
(`rg_node_set_pass` / `rg_node_set_bind_group` / `rg_node_set_copy`, 4.5.3): every `rg_add_*`
refuses a built graph.

See [`../guides/render-graph.md`](../guides/render-graph.md) for the
full authoring guide.

## Consumer Matrix

| Consumer     | context | buffer | compute | texture | render | render_graph | surface | profiler |
|--------------|---------|--------|---------|---------|--------|--------------|---------|----------|
| soorat       | x       | x      |         | x       | x      | (opt-in v2.5)| x       | x        |
| rasa         | x       | x      | x       | x       |        | (opt-in v2.5)|         |          |
| ranga        | x       | x      | x       |         |        |              |         |          |
| bijli        | x       | x      | x       |         |        |              |         | x        |
| aethersafta  | x       | x      |         | x       | x      |              | x       |          |
| kiran        | via soorat                                                                                  |
