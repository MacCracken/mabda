# Usage Guide

> Written against mabda 4.5.8 / Cyrius 6.8.8. See
> [`docs/stdlib-integration.md`](../stdlib-integration.md) for
> consumer-project setup (manifest, deps, launcher build rule), and
> [`render-graph.md`](render-graph.md) if you want to orchestrate
> multiple compute / render / copy passes through a single command
> encoder.

## Getting Started

Pull mabda in as a dep in your `cyrius.cyml`:

```cyml
[deps.mabda]
git = "https://github.com/MacCracken/mabda.git"
tag = "4.5.8"
modules = ["dist/mabda.cyr"]
```

Then include it in your Cyrius source:

```cyrius
include "lib/mabda.cyr"
```

### Backend selection

mabda has three backends behind one public API. The context constructor
your program calls picks the backend, and every later call on that
context routes through it:

- **wgpu-native** (cross-vendor default) — `gpu_context_from_preinit(preinit_ptr)`,
  on the object-mode + C launcher path (below).
- **native AMD** (amdgpu DRM / GFX9) — `gpu_context_new_native()`.
- **native NVIDIA** (nouveau DRM / SM75) — `gpu_context_new_native_nvidia()`.

No build flag picks the backend. `MABDA_BACKEND_KIND` (`src/backend.cyr`,
default `BACKEND_KIND_WGPU`) is a runtime variable, and only
`gpu_context_from_preinit` reads it: with a native value that call ignores
the preinit and returns the matching native constructor's context. A `-D` define
cannot set it, because cyrius `-D` defines an `#ifdef` flag, never a
variable's value. Until 4.5.3 this guide named a `-D` form that left the
variable at `BACKEND_KIND_WGPU`.

**AMD-on-wgpu is deprecated as of v4.0.1.** By default an AMD GPU
reaching the wgpu path warns and is allowed; build with
`-D MABDA_AMD_WGPU_STRICT` to hard-reject it (see
`gpu_context_from_preinit` in `src/context.cyr`). Prefer the native AMD
backend for amdgpu hardware.

### wgpu path (object mode + fn-table)

For wgpu GPU access, the C launcher compiles your source in object mode
(prepend `object;` — the Makefile handles this), initialises the GPU,
builds a function table, and calls `mabda_main(fn_table, preinit)`:

```cyrius
object;
include "lib/thread_local.cyr"   # the launcher calls thread_local_use_foreign_tls()
include "lib/mabda.cyr"

fn mabda_main(fn_table_ptr, preinit_ptr) {
    # _cyrius_init(), alloc_init() and thread_local_use_foreign_tls() already ran
    # inside the launcher
    wgpu_ffi_init_table(fn_table_ptr);   # wgpu path only — wires the fn-table
    # ... your GPU code ...
    return 0;
}
```

Keep the `thread_local` include (and `thread_local` in your `[deps].stdlib`): the
launcher's `main()` calls `thread_local_use_foreign_tls()`, which only that module
defines and nothing on the Cyrius side calls, so without it the object compiles and
the link fails with an undefined reference. `docs/stdlib-integration.md` has the full
include list and manifest.

## GPU Context

On the wgpu path, the C launcher pre-initializes the GPU and passes
handles to Cyrius via `gpu_context_from_preinit`:

```cyrius
var res_tag, res = gpu_context_from_preinit(preinit_ptr);
if (is_err_result(res_tag) == 1) {
    # No GPU available
    return 1;
}
var ctx = res;
var device = gpu_ctx_device(ctx);
var queue = gpu_ctx_queue(ctx);
```

Every context made from one preinit shares the launcher's instance, adapter
and device. wgpu gives them no reference of their own, so `gpu_context_release`
releases those handles only with the last such context. After that the handles
are spent: a later `gpu_context_from_preinit` on a preinit that names them fails
with `GPU_ERR_ADAPTER_NOT_FOUND`. mabda reads the preinit only during the call and
never writes to it, so it need not outlive the call. A preinit with no queue is
refused with `GPU_ERR_DEVICE_REQUEST`.

Release what a context made (buffers, textures, pipelines, surfaces) before the
context itself. Releasing a context a second time releases nothing (4.5.3, every
backend). A released wgpu context keeps no backend, so any later call on it does
nothing: it returns an error code or 0, and a release through it releases nothing.

On the native backends there is no C launcher / fn-table — construct the
context directly (`gpu_context_new_native()` for AMD,
`gpu_context_new_native_nvidia()` for NVIDIA), both returning the same
Ok/Err tagged result as `gpu_context_from_preinit`. They open
`DRM_RENDER_NODE_PATH` (`/dev/dri/renderD128`) and, since 4.5.3, check that its
driver is `amdgpu` / `nouveau` before any driver ioctl. Another driver's node
fails with `GPU_ERR_ADAPTER_NOT_FOUND`. On a machine whose renderD128 belongs to
another GPU, set `DRM_RENDER_NODE_PATH` to the right node (`/dev/dri/renderD129`,
...) before creating the context.

## Buffers

### Storage Buffer (read-write GPU memory)

```cyrius
var data[64];
store64(&data, 42);
store64(&data + 8, 99);

var buf = create_storage_buffer(device, queue, &data, 64, "my-storage");
```

### Uniform Buffer (read-only, 16-byte aligned)

```cyrius
var uniforms[16];
store32(&uniforms, f64_to_f32(F64_1));  # time = 1.0
var ubuf = create_uniform_buffer(device, queue, &uniforms, 16, "my-uniform");
```

### Buffer Readback

```cyrius
var result = read_buffer(device, queue, gpu_buf, size);
if (result != 0) {
    var value = load64(result);
}
```

The source buffer needs `COPY_SRC` usage. `create_storage_buffer` sets it;
`create_uniform_buffer`, `create_vertex_buffer`, `create_index_buffer` and
`create_dispatch_indirect_buffer` do not. When wgpu refuses the copy,
`read_buffer` returns 0 and `gpu_last_error_message()` says why. Before 4.5.3
it returned a block of zeros.

### GrowableBuffer

```cyrius
var usage = WGPU_BUFFER_USAGE_STORAGE | WGPU_BUFFER_USAGE_COPY_DST;
var gb = growable_buffer_new(device, 1024, usage);
if (gb == 0) {
    # Refused: gpu_last_error_message() says why
}
var grew = growable_buffer_update(gb, device, queue, data, new_size);
if (grew == 1) {
    # Buffer was reallocated — rebind bind groups
}
if (grew < 0) {
    # Refused: nothing was written; gpu_last_error_message() says why
}
```

`growable_buffer_new` returns 0, with the reason recorded, for a capacity <= 0, a
usage with a bit past `WGPU_BUFFER_USAGE_QUERY_RESOLVE` (0x200), or a buffer wgpu
refuses (past `maxBufferSize`). Before 4.5.3 it returned a record holding the
refused buffer's invalid handle, and an undefined usage bit aborted the process
inside wgpu-native. A 0 record is safe to pass on: `growable_buffer_update(0, ...)`
returns -1 and writes nothing, and the accessors return 0.

A grow doubles the capacity, but the doubling stops at 256 MiB (WebGPU's default
`maxBufferSize`); a larger `new_size` is asked for as it is. When wgpu refuses the
new buffer, `growable_buffer_update` returns -1, keeps the old buffer (its capacity
and generation too) and writes nothing. Before 4.5.3 it released the old buffer
first and swapped in the invalid one.

A negative `new_size`, or a null `data` with a `new_size` past 0, returns -1 with
`GPU_ERR_BUFFER` recorded before anything is created or written. Before 4.5.3 a
negative size reached `wgpuQueueWriteBuffer` as a huge u64, and a null `data` made
wgpu-native copy the write from address 0.

## Compute Pipelines

```cyrius
var wgsl = "@group(0) @binding(0) var<storage, read_write> data: array<f32>;\n@compute @workgroup_size(64)\nfn main(@builtin(global_invocation_id) id: vec3<u32>) {\n  data[id.x] = data[id.x] * 2.0;\n}";

var cp = compute_pipeline_new(device, wgsl, "main", 1);
if (cp == 0) {
    # refused: gpu_last_error_message() says why, and for a WGSL error
    # gpu_shader_error_name(gpu_last_shader_error()) too
    return 1;
}
# Create bind group, then dispatch. compute_dispatch takes a pointer to
# 12 bytes holding three packed u32 workgroup counts (x@+0, y@+4, z@+8).
var dims[12];
store32(&dims, workgroups_1d(count, 64));   # x
store32(&dims + 4, 1);                       # y
store32(&dims + 8, 1);                       # z
compute_dispatch(device, queue, cp, bind_group, &dims);
```

`compute_pipeline_new` returns 0 when wgpu refuses the shader module or the
pipeline (a WGSL error, a missing entry point, a binding its fixed layout
contradicts) and for a `storage_count` outside 1..8 (WebGPU's default
`maxStorageBuffersPerShaderStage`). Before 4.5.3 a refused pipeline came back
as a handle that did nothing on every dispatch.

## Vertex Types

```cyrius
# Vertex2D: position(2) + tex_coords(2) + color(4) = 32 bytes
var v = vertex2d_new(F64_0, F64_0, F64_0, F64_0, F64_1, F64_1, F64_1, F64_1);

# Write directly to buffer memory
var buf[96];  # 3 vertices
vertex2d_write(&buf, px, py, tx, ty, cr, cg, cb, ca);
vertex2d_write(&buf + 32, ...);
vertex2d_write(&buf + 64, ...);

# Get attribute layout for pipeline
var attrs = vertex2d_attributes();
```

## Colors

```cyrius
# F64_0 / F64_1 / F64_255 / MABDA_F64_HALF / MABDA_F64_TWO and the luminance and
# cornflower components are f64 consts (4.2.0): no init call is needed.
# color_init() still exists and does nothing.

var red = COLOR_RED();
var custom = color_new(MABDA_F64_HALF, F64_0, F64_1, F64_1);
var blended = color_lerp(COLOR_BLACK(), COLOR_WHITE(), MABDA_F64_HALF);
var lum = color_luminance(custom);

# Write as f32 for GPU buffers (16 bytes)
var cbuf[16];
color_write_f32(red, &cbuf);

# The constructors (color_new, color_rgb, color_from_rgba8, color_from_hex,
# color_lerp) bump-allocate 32 bytes that are never freed. A colour that changes
# every frame lives in one Color you keep, filled in place (4.5.3):
var clear[32];
color_lerp_write(COLOR_BLACK(), COLOR_WHITE(), t, &clear);   # t: an f64, 0.0 .. 1.0
# (or color_set_r / _g / _b / _a on it); &clear is a Color like any other
```

## Blend Modes

```cyrius
var bs = blend_state_new(BLEND_ALPHA_BLEND);   # 0 for an unknown preset (4.5.3)
# Also: BLEND_OPAQUE, BLEND_PREMULTIPLIED_ALPHA, BLEND_ADDITIVE, BLEND_MULTIPLY
```

## Profiling

```cyrius
var prof = profiler_new();

profiler_begin_frame(prof);
# ... render/compute work ...
var frame_ms = profiler_end_frame(prof);

# Explicit scope timing (replaces RAII ProfileScope)
var start = profile_begin();
# ... work ...
var duration_ms = profile_end(start);

# Query stats
var avg = profiler_avg_frame_ms(prof);
var fps = profiler_fps(prof);
var worst = profiler_worst_frame_ms(prof);
```

### Timing passes on the card

Since 4.5.8, on wgpu, a render pass and a compute pass can write the GPU's clock as they
begin and as they end. A `GpuTimestamps` record holds pairs of such stamps. Give each pass
of a frame a pair of its own:

```cyrius
# once, with a wgpu context: room for 8 passes. Err on a device without TIMESTAMP_QUERY.
var tag, ts = gpu_timestamps_new(gpu_ctx_device(ctx), gpu_ctx_queue(ctx), 8);
if (is_err_result(tag) == 1) { ts = 0; }      # the frame below then runs untimed

# per frame
gpu_pass_desc_timestamps(pd, ts, 0);           # pair 0; until gpu_pass_desc_reset(pd)
var pass = gpu_render_pass_begin_desc(ctx, pd);
# ... draws ...
gpu_render_pass_end(ctx, pass);
var cp = gpu_compute_pass_begin_timestamps(ctx, ts, 1);   # pair 1
# ... dispatches ...
gpu_compute_pass_end(ctx, cp);

if (ts != 0) {
    gpu_timestamps_resolve_ctx(ctx, ts);       # in every frame, after the passes' ends
    var ticks[128];                            # 8 pairs x 16 bytes
    if (gpu_timestamps_read(ts, 16, &ticks, 128) == 0) {   # waits for the GPU
        var period = f32_to_f64(gpu_timestamps_period_bits(ts));       # ns per tick
        var ns = f64_mul(f64_from(load64(&ticks + 8) - load64(&ticks)), period);
        profiler_record_pass(prof, "scene", 5, f64_div(ns, f64_from(1000000)));
    }
}
```

- **A pair of 0, 0 is a pass that did not run** since the last `gpu_timestamps_resolve_ctx`:
  one left out of this frame, or one whose end returned an error. With a resolve in every
  frame it is never an earlier frame's time.
- **Take the median of some frames, not one reading.** wgpu-native v29 takes both stamps at
  the end of the GPU's pipeline, so a pass that finds the GPU busy with other work can now
  and then report next to nothing.
- **The read waits for everything submitted so far**, also when the record is an older one,
  so a frame that reads its times no longer overlaps the next one. Resolve in every frame,
  and read only every so many.
- **The record must outlive the passes and descriptors that name it.** It is an `alloc()`
  block: see *Memory* below.
- **`gpu_timestamps_resolve` is for passes a program encodes through wgpu itself**, and every
  query it is asked for must have been written. `gpu_timestamps_resolve_ctx` knows only the
  passes begun with the two calls above.
- **The native AMD and NVIDIA backends have no timestamps: keep `ts` = 0 there.** Do not call
  `gpu_timestamps_new` with a native context. It wants a `WGPUDevice`, and in a program that
  has a wgpu launcher too, wgpu follows the native handle as a pointer and crashes.
  `gpu_pass_desc_timestamps` refuses the `ts` of 0 (the pass begins untimed), and
  `gpu_timestamps_resolve_ctx` is `GPU_ERR_NOT_IMPLEMENTED`.

## Debug Groups

Debug groups and markers show up in GPU profilers (RenderDoc, RGP, PIX). On a
pass from the render or compute tier, pass the context and the pass:

```cyrius
var pass = gpu_render_pass_begin_desc(ctx, pd);
gpu_render_pass_debug_push(ctx, pass, "shadow");
# ... draws ...
gpu_render_pass_debug_marker(ctx, pass, "after the casters");
gpu_render_pass_debug_pop(ctx, pass);    # pop in the pass that pushed
gpu_render_pass_end(ctx, pass);
```

`gpu_compute_pass_debug_push` / `_pop` / `_marker` do the same for a
`gpu_compute_pass_begin` pass. These calls are new in 4.5.3. A group left open
makes wgpu refuse the pass at its end (`GPU_ERR_VALIDATION`). On native AMD and
NVIDIA they do nothing and return 0.

`debug_push` / `debug_pop` / `debug_marker` and `debug_render_*` /
`debug_compute_*` take a raw wgpu encoder instead: a `WGPUCommandEncoder`, or the
`WGPURenderPassEncoder` that `rpb_pass_begin` returns. Never give them a tier
pass. A tier pass is a mabda record, and wgpu-native would read it as an encoder.

## Memory: `alloc_reset()` and `alloc_push`

What mabda keeps for itself between calls (its record pools and lists, the preset
colours, the BC tables, the error record) is not on the program's heap (4.5.6). A
program may call `alloc_reset()`, or run part of its work inside an `alloc_push`
scope, and go on calling mabda. What a call handed the program is the program's:

- **A context, a render graph, a `Color`, a cache, a `GpuTimestamps` and an Err's payload are
  `alloc()` blocks.** `alloc_reset()` takes them, so release the context and what was made on it
  first, and make a new context after.
- **A context, and a surface, made outside a scope can be used inside one.** What they
  make on the first call that needs it is theirs, not the scope's, so a frame loop may
  reset its arena after each frame.
- **What grows as you fill it takes its new memory from the open scope, as a `Vec`
  does**: a render graph (its build and its schedule too), a profiler, a shader or
  bind-group cache, frame resources, the `bglb_*` and `rpb_*` builders. Fill one that
  outlives the scope outside it, and build and schedule a graph there.
- **The records behind the object handles and the `gpu_*_new` descriptors are
  mabda's.** Release each one (`gpu_*_release`, `gpu_*_free`): `alloc_reset()` does not
  take it back, so it stays in use. On AGNOS the reset does take it: release it before.
- **Inside an `alloc_push` scope such a record can be the scope's own memory.** Release it
  before the scope's allocator is reset, and do not leave it to the scope: a scope that
  has released one record may be handed one of mabda's for the next.

## Error Handling

Mabda uses the stdlib `Result` (Ok/Err) from `result.cyr`.

Since cyrius **6.6.0** a `Result` is a `: stack` enum: it returns a
**register pair** — the tag and the payload — and allocates nothing. Bind
both halves; `payload()` no longer exists, because the payload is already a
plain variable.

```cyrius
var res_tag, res = gpu_context_from_preinit(ptr);
if (is_err_result(res_tag) == 1) {
    var err = res;                  # Err payload: the GpuErr pointer
    var code = gpu_err_code(err);
    var name = gpu_err_name(code);
    # Handle error...
    return 1;
}
var ctx = res;                      # Ok payload: the context handle
```

`gpu_result_unwrap` takes both halves too — `gpu_result_unwrap(res_tag, res)`.
On an Err it prints the error and ends the whole process with status 1. Before
4.5.3 it ended only the calling thread, so a process with other threads (every
wgpu host) hung instead of exiting.

Recoverable errors (retry or reconfigure):

```cyrius
if (gpu_err_is_recoverable(code) == 1) {
    # Surface timeout/outdated — retry
}
```

On the native backends a present that returns `GPU_ERR_SURFACE_TIMEOUT` can be
retried as it is (4.5.3). The timeout is the wait for a page flip the kernel
has accepted, and the kernel completes that flip all the same: front and back
are already swapped, and the frame goes on screen when the flip lands. A present
before the next acquire issues no second flip of that frame. It waits for the
flip and returns 0 once it has landed. `gpu_surface_acquire` waits for such a
flip too. While the flip is still in flight it returns 0 with
`GPU_ERR_SURFACE_TIMEOUT` recorded (`gpu_last_error()`), so acquire again.
NVIDIA's block-linear scanout hands out its staging buffer without waiting, and
its present waits instead.

## Workgroup Math

```cyrius
# 1D: ceil(total / workgroup_size); returns 0 on workgroup_size == 0
# (zero-guard added in 2.3.0 to avoid SIGFPE — audit MED-1)
var groups = workgroups_1d(element_count, 64);

# 2D: writes (ceil(w/wg_x), ceil(h/wg_y)) into dst; leaves dst zeroed
# when either wg_x or wg_y is 0.
var wg[16];
workgroups_2d(&wg, width, height, 8, 8);
var gx = load64(&wg);
var gy = load64(&wg + 8);

# Validate against device limits: 0, or GPU_ERR_WORKGROUP_LIMIT when a count is
# past max_per_dim. It checks the upper bound only (a 0 count passes, a no-op
# dispatch in WebGPU). The dispatchers (compute_dispatch, gpu_compute_dispatch,
# gpu_compute_pass_dispatch and the native slots) call it with
# MABDA_MAX_DISPATCH_DIM (65535) and refuse a count <= 0 themselves.
var err = validate_dispatch(gx, gy, 1, max_per_dim);
```
