# Consumer Integration Guide

> Written against mabda 4.6.0 / Cyrius 6.8.8. Full launcher-wiring
> walk-through in [`docs/stdlib-integration.md`](../stdlib-integration.md).
>
> mabda ships **three backends** behind one public API: wgpu-native
> (cross-vendor default), native AMD (amdgpu DRM/GFX9), and native
> NVIDIA (nouveau DRM/SM75). The context constructor a program calls
> picks the backend; no build flag does. The C-launcher wiring in
> **this** guide is the **wgpu path**; the native backends need no C
> launcher (see the note under "GPU access").

## How to Depend on Mabda

Declare mabda in your `cyrius.cyml`:

```cyml
[deps.mabda]
git = "https://github.com/MacCracken/mabda.git"
tag = "4.6.0"
modules = ["dist/mabda.cyr"]
```

`chitra` (PNG + JPEG decode, baseline and progressive, opt-in under `-D MABDA_PNG` /
`-D MABDA_JPEG`) and `samvada` (logind master delegation, opt-in under
`-D MABDA_LOGIND`) are **not** unconditional deps — add them only when
you enable the corresponding flag. KTX2 Zstandard / ZLIB levels (4.5.0) need no flag: include
the stdlib `sankoch` leaf yourself and register its decoders with `gpu_ktx2_set_zstd_decoder` /
`gpu_ktx2_set_zlib_decoder`. [`docs/stdlib-integration.md`](../stdlib-integration.md)
is the authoritative manifest for the full `cyrius.cyml` block
(stdlib modules, pinned tags, and per-flag opt-ins).

A program that only compresses textures takes the small bundle `dist/mabda-blocks.cyr` instead (4.6.0):
[how](../stdlib-integration.md#only-the-block-compressors).

If you pass your program on, it has to carry three notices of other people's code, with the license texts:
see *License* in the [`README`](../../README.md#license).

Then include the library entry point in your Cyrius source:

```cyrius
include "lib/mabda.cyr"
```

### GPU access — the wgpu path (object mode + C linking)

The C-launcher wiring below is specific to the **wgpu-native**
backend. Your project needs:

1. A C launcher (`wgpu_main.c`) that pre-initializes the GPU —
   reference implementation in `deps/wgpu_main.c` of the mabda repo
2. wgpu-native library (`libwgpu_native.a`, v29) — downloaded via
   `sh deps/fetch-wgpu.sh`
3. Compilation: `cycc` (object mode, prepend `object;`) + `gcc`
   (linking). Use the `cycc` of the version your `cyrius.cyml` pins
   (`~/.cyrius/versions/<pin>/bin/cycc`): a bare `cycc` from `PATH` is the
   `current` toolchain, which may be older than the pin.
4. `include "lib/thread_local.cyr"` before `include "lib/mabda.cyr"`, and
   `"thread_local"` in your `[deps].stdlib`. The launcher's `main()` calls
   `thread_local_use_foreign_tls()`, which only that module defines and
   nothing on the Cyrius side calls: without it the object compiles clean
   and the `gcc` link fails with an undefined reference. The bundle does
   not pull it in (it is not in `dist/mabda.deps`).

**Take the current launcher: 84 slots since 4.5.2.** If your project keeps a copy
of `deps/wgpu_main.c`, replace it with the release's and rebuild its object. The
4.3.0 copy (81 slots) added the render tier's slots (vertex / index buffers,
indexed draws, viewport, scissor, error scopes, texture-to-texture copy, the
Wayland surface and debug groups), creates the device with an error callback so a
validation error at create or finish is reported instead of aborting your process,
and releases every command buffer it submits. Two things still abort on wgpu-native
v29, out of mabda's reach: a lost device (a GPU reset) at the next submit or poll,
and a validation error wgpu raises at submit rather than finish (a buffer still
mapped, a destroyed resource). 4.3.1 (83) added the compute tier's two; 4.5.2 (84) adds
`wgpuDeviceGetLimits`, which `gpu_caps_from_device` reads. 4.6.0 changes the file and adds no slot. Take it for
two things: `MABDA_TEXFMT_DEPTH32F_STENCIL8`, whose feature it asks the device for, and
`gpu_render_pass_set_stencil_reference`. Everything else that 4.6.0 brings works with the copy of 4.5.2. The launcher reports its
slot count to mabda (`mabda_wgpu_launcher_slots`, a weak symbol, so it also links
against older mabda). An old copy keeps working for everything it already did; a
call that needs a slot it lacks returns `GPU_ERR_FFI_SYMBOL` with the reason recorded.

The two **native** backends (AMD amdgpu/GFX9, NVIDIA nouveau/SM75)
do **not** use the C launcher or wgpu-native at all — they drive DRM
ioctls directly from pure Cyrius. Enter them through
`gpu_context_new_native()` / `gpu_context_new_native_nvidia()`
instead of the wgpu `gpu_context_from_preinit(preinit_ptr)` entry: the
constructor picks the backend, and no build flag is involved
(`MABDA_BACKEND_KIND` in `src/backend.cyr` is a runtime variable that
only `gpu_context_from_preinit` reads, and a `-D` define cannot set it).
The public API surface (buffers, compute, textures, render, present)
is identical across all three; what a native backend does not have yet it refuses with a reason
([`native-migration.md`](native-migration.md#known-native-limitations)). **AMD-on-wgpu is deprecated as of
4.0.1** (warn-and-allow by default; `-D MABDA_AMD_WGPU_STRICT`
hard-rejects it) — new AMD consumers should take the native path.

## Shared GpuContext Pattern

Create the context once and pass it to all subsystems:

```cyrius
fn init_renderer(ctx) {
    var device = gpu_ctx_device(ctx);
    var queue = gpu_ctx_queue(ctx);
    # Create pipelines, buffers, textures using device/queue
    return renderer;
}

fn init_compute(ctx) {
    var device = gpu_ctx_device(ctx);
    # Create compute pipelines
    return compute_engine;
}
```

## Compute Consumer Pattern (bijli, ranga)

```cyrius
fn run_simulation(ctx, input_data, size) {
    var device = gpu_ctx_device(ctx);
    var queue = gpu_ctx_queue(ctx);

    # Upload input
    var gpu_buf = create_storage_buffer(device, queue, input_data, size, "sim-input");

    # Create compute pipeline: 0 when wgpu refuses the module or the pipeline
    var cp = compute_pipeline_new(device, wgsl_source, "main", 1);
    if (cp == 0) {
        # gpu_last_error_message() says why, and for a WGSL error
        # gpu_shader_error_name(gpu_last_shader_error()) too
        return 0;
    }

    # Dispatch — compute_dispatch takes a pointer to 12 bytes holding
    # three packed u32 workgroup counts (x@+0, y@+4, z@+8).
    var dims[12];
    store32(&dims, workgroups_1d(size / 4, 64));  # x
    store32(&dims + 4, 1);                          # y
    store32(&dims + 8, 1);                          # z
    compute_dispatch(device, queue, cp, bind_group, &dims);

    # Readback
    var result = read_buffer(device, queue, gpu_buf, size);
    return result;
}
```

## Render Consumer Pattern (soorat, aethersafta)

```cyrius
fn render_frame(ctx, scene) {
    var device = gpu_ctx_device(ctx);
    var queue = gpu_ctx_queue(ctx);

    # Begin profiling
    profiler_begin_frame(prof);

    # Create vertex data
    var verts[96];  # 3 vertices of 32 bytes, each written with vertex2d_write

    # Build render pass
    var pass = rpb_pass_new();
    rpb_pass_color(pass, target_view, COLOR_CORNFLOWER_BLUE());

    # Submit + present
    profiler_end_frame(prof);
}
```

## Error Handling

All GPU operations return a `Result`. Since cyrius **6.6.0** that is a
`: stack` enum — a (tag, payload) register pair — so bind both halves and
test the tag:

```cyrius
var res_tag, res = gpu_context_from_preinit(ptr);
if (is_err_result(res_tag) == 1) {
    var code = gpu_err_code(res);
    if (gpu_err_is_recoverable(code) == 1) {
        # Retry (surface timeout, outdated)
    } else {
        # Fatal (no adapter; GPU_ERR_DEVICE_LOST on a native backend; a lost
        # device on wgpu-native v29 aborts the process instead of returning)
    }
}
```

## Migration from Raw wgpu-native

If you're calling wgpu-native directly, mabda provides:

| Direct wgpu-native | Mabda equivalent |
|---------------------|------------------|
| `wgpuDeviceCreateBuffer(d, &desc)` | `create_storage_buffer(d, q, data, size, label)` |
| `wgpuBufferMapAsync + poll + read` | `read_buffer(d, q, buf, size)` |
| Manual bind group layout entries | `bglb_new() + bglb_storage_buffer(...)` |
| Manual compute pipeline setup | `compute_pipeline_new(d, wgsl, entry, n)` |
| Manual render pass descriptors | `rpb_pass_new() + rpb_pass_color(...)` |
