# Migrating to the native AMD backend (v3.0)

> Written against mabda 3.0.0; still applicable through 4.5.8 (see the
> v4.0.1 update below for what changed). Pairs with
> [`integration.md`](integration.md) (which covers the wgpu path).
> Closes the gap from "I have a wgpu-on-mabda consumer" to "I have a
> wgpu-OR-native consumer that swaps backends without changing
> rendering code."
>
> **v4.0.1 update — AMD-on-wgpu is deprecated; this migration is recommended.**
> An AMD adapter on the wgpu path still works but gets a one-shot deprecation
> warning; `gpu_context_from_preinit` only hard-rejects
> (`GPU_ERR_AMD_WGPU_DEPRECATED`) under `-D MABDA_AMD_WGPU_STRICT`. The escape
> hatch stays open during the deprecation window (full retirement is deferred),
> but you should move to `BACKEND_KIND_AMD` native, with SPIR-V compute shaders
> through `gpu_shader_module_create_spirv` (native AMD compiles them in-tree and
> takes no pre-compiled GFX9 ISA; see "Shaders" below). NVIDIA + Intel keep
> their wgpu route. Note the native-AMD path does
> not yet cover every wgpu feature — notably instancing (`ic > 1`) and
> odd-dimension render targets are rejected — so confirm before flipping.

## Why three backends

mabda ships three GPU paths against the same public API (as of v4.0.1):

| Backend | Stack | Where it shines |
|---|---|---|
| `BACKEND_KIND_WGPU` (cross-vendor default) | wgpu-native v29 → Vulkan/Metal/DX12 | Cross-platform, every desktop GPU works, mature drivers. Per-vendor-deprecating — AMD-on-wgpu is deprecated at v4.0.1 (warn+allow; `-D MABDA_AMD_WGPU_STRICT` hard-rejects) |
| `BACKEND_KIND_AMD` (native, v3.0) | direct AMDGPU DRM ioctls (no libdrm), GFX9 | Own-the-stack, no wgpu-native runtime, AMD-only |
| `BACKEND_KIND_NVIDIA` (native, v4.0) | direct nouveau DRM ioctls (no libdrm), SM75/Turing | Own-the-stack, no wgpu-native runtime, NVIDIA-only |

The public surface — `gpu_buffer_*`, `gpu_compute_dispatch`,
`gpu_texture_*`, `gpu_render_*`, `gpu_surface_*` — is the same on all
three. The choice is the `gpu_context_*` constructor you call at init;
no build flag is involved. (`MABDA_BACKEND_KIND` in `src/backend.cyr` is
a runtime variable that only `gpu_context_from_preinit` reads, and a
`-D` define cannot set it.)

## Pick the backend

```cyrius
# one of these three:
# wgpu — exactly as v2.x. No code changes. Takes the C-built preinit ptr.
var ctx_tag, ctx = gpu_context_from_preinit(preinit_ptr);

# native AMD — requires /dev/dri/renderD128 readable
var ctx_tag, ctx = gpu_context_new_native();

# native NVIDIA (v4.0) — nouveau, requires /dev/dri/renderD128 readable
var ctx_tag, ctx = gpu_context_new_native_nvidia();
```

All three return a `Result` whose payload is a `GpuContext*` with the
same shape (`GPU_CONTEXT_SIZE`, 216 bytes since 4.5.3; see `src/context.cyr`) —
test `is_err_result(ctx_tag)` before using `ctx`. Past the four handle
words (+0..+24, read per backend) and the backend pointer, the context
holds backend-specific state (the native IB and fence BOs, the surface
stash, the VA cursors, the IB slice owners, the wgpu render tier's
scratch) and state every backend uses (the queue table and the error
scopes); `src/context.cyr`'s header lists each field. A test that builds
a context on the stack sizes it at least `GPU_CONTEXT_SIZE` and zeroes it
with `memset(&ctx, 0, GPU_CONTEXT_SIZE)`.

## Shaders

`gpu_shader_module_create(ctx, bytes_ptr, n)` tags the bytes with the
bound backend's default source kind; `gpu_shader_module_create_spirv(ctx,
words_ptr, byte_len)` tags them SPIR-V. The tags live in `src/backend.cyr`
(`SHADER_SRC_WGSL` = 0, `SHADER_SRC_SPIRV` = 1, `SHADER_SRC_GFX9` = 2,
`SHADER_SRC_SASS` = 3):

| Backend | `gpu_shader_module_create` | `gpu_shader_module_create_spirv` |
|---|---|---|
| wgpu | WGSL UTF-8 source (`SHADER_SRC_WGSL`) | SPIR-V (the launcher's instance needs the SPIR-V feature) |
| native AMD | refused: returns 0 with `gpu_last_shader_error()` = `-SHMOD_ERR_SRC_KIND` (the bytes are tagged `SHADER_SRC_GFX9`) | a compute (GLCompute) SPIR-V module, compiled in-tree to GFX9 (v3.2.7) |
| native NVIDIA | pre-compiled SM75 SASS (`SHADER_SRC_SASS`) | a compute SPIR-V module, compiled in-tree to SASS (v4.4.0) |

SPIR-V is the portable form: one compute module runs on all three
backends through `gpu_shader_module_create_spirv`. A consumer that also
wants WGSL ships it for the wgpu path. A failed create returns 0, and
`gpu_shader_error_name(gpu_last_shader_error())` says why. The compilers
are `_native_shader_compile_spirv` (`src/backend_native.cyr`, the
`src/gfx9_*.cyr` passes) and `_nv_shader_compile_spirv`
(`src/backend_nvidia.cyr`, the `src/sm75_*.cyr` passes).

A SASS module carries no register count, binding count or block shape:
set them with `gpu_shader_module_set_sass_info(ctx, m, regcount, nbind,
x, y, z)` (4.5.3) before making a render pipeline from it. The create's
defaults are 4 registers, 0 bindings and a 1 x 1 x 1 block.

Native compute kernels get no robust buffer access: the compilers emit
plain global loads and stores with the index unchecked, so size the grid
to the data (`gpu_shader_module_create_spirv` says more; wgpu bounds-checks
the same SPIR-V through naga). f32 denormals differ between the native
targets: GFX9 runs every kernel with f32 denormals flushed (f16 / f64
kept), SM75 keeps them (no `.FTZ`), and a module whose float-controls
execution mode asks for another rule is refused (`LOWER_ERR_FLOAT_CONTROLS`).

Until 4.5.3 this guide said native AMD takes pre-compiled GFX9 ISA through
`gpu_shader_module_create`. It has not since v3.2.7 (N.6r): raw ISA
carries no register-count or binding metadata, and the native dispatch
needs both, so no public create call accepts it.

### GLSL for the native compilers (4.6.0)

Both native backends compile a compute shader as glslang writes it. Two commands make the module:

```sh
glslangValidator -V sums.comp -o sums.spv
spirv-opt -O --compact-ids sums.spv -o sums.opt.spv
```

Take the second command too. It makes the machine code smaller, and it puts functions into the place where they
are called, which the compilers ask for. **A module may have at most 256 ids**, the numbers that SPIR-V gives to its
values. glslang's own output passes that soon, and `-O` without `--compact-ids` leaves the numbers as high as they
were. This kernel adds up 64 numbers in each group, with memory that the group shares:

```glsl
#version 450
layout(local_size_x = 64) in;
layout(std430, binding = 0) readonly buffer In { uint value[]; };
layout(std430, binding = 1) buffer Out { uint sum[]; };
shared uint part[64];

void main() {
    uint i = gl_LocalInvocationID.x;
    part[i] = value[gl_GlobalInvocationID.x];
    for (uint n = 32; n > 0; n /= 2) {
        barrier();
        if (i < n) { part[i] += part[i + n]; }
    }
    if (i == 0) { sum[gl_WorkGroupID.x] = part[0]; }
}
```

It goes in as every SPIR-V module does, and wgpu takes the same bytes:

```cyrius
var kernel = gpu_shader_module_create_spirv(ctx, words, byte_len);
if (kernel == 0) {
    # which construct, in words; gpu_last_shader_error() is the number
    var why = gpu_shader_error_name(gpu_last_shader_error());
    return 1;
}
```

What goes: loops and ifs of any shape with `break`, `continue` and early returns, local variables, arrays and
structs, vectors and matrices, buffers in any layout (`std430`, `std140`, `row_major`), `double`, and shared memory
with `barrier()`. What the compilers still refuse:

| What | `gpu_last_shader_error()` |
|---|---|
| A module of more than 256 ids | -85 |
| A `switch` with cases, a product with a matrix, `transpose`, an atomic, `.length()` of a buffer, a specialization constant, a texture or an image, a function that was not put in place | -20 |
| Most of GLSL's own functions. Native has `sqrt`, `floor`, `abs`, `min`, `max`, `clamp` and `fma` of floats, `ldexp`, `dot`, `any` and `all`. It lacks `min`, `max`, `clamp` and `abs` of integers, `mix`, `fract`, `mod`, `ceil`, `round`, `sign`, `length`, `normalize`, `cross`, `sin`, `exp`, `pow`, `isnan` and the functions on bits | -20 |
| Integers of 8, 16 or 64 bits | -21 |
| `gl_NumWorkGroups` | -23 |
| A push-constant block: no mabda call sets one. Take a uniform or a storage buffer | -41 |
| Any block but the first of an array of buffer blocks | -42 |
| A local variable, or a whole value, of more than 64 numbers (`uint t[65]`) | -43 |
| More than 32,768 bytes of shared memory in one kernel (WebGPU promises 16,384) | -44 |
| On AMD, ifs and loops nested deeper than 8. Each arm of an `else if` chain counts | -102 |
| More live values than the card has registers | -51 on AMD, -135 on NVIDIA |

Most of the missing functions are a line of GLSL of your own, for instance `a < b ? a : b` or
`x - y * floor(x / y)`. What is missing is tracked in
[an issue](../development/issues/2027-01-01-what-the-native-compilers-still-refuse.md).

### Pre-compiled GFX9 inside mabda

mabda's own GFX9 shaders for the native AMD path (`solid_red`,
`fullscreen_triangle_vs`, `store_deadbeef`, ..., emitted by the
`native_gfx9_shader_*` helpers in `src/backend_native_shaders.cyr`) go
through neither create call. A program writes the dwords into a GTT BO
(`native_bo_create_gtt`), maps it at a shader VA (`native_gem_va_map`),
and passes the 16-byte (BO handle, VA) pair (`native_buf_pair_write`) to
`gpu_render_pipeline_create(_desc)` or, for `store_deadbeef`,
`gpu_compute_dispatch`; see `programs/native_render_tier_e2e.cyr` and
`programs/native_compute_store.cyr`. That path serves only those fixed
shapes: the PM4 built around a pair assumes their register budget and
user-data layout, so a consumer's own ISA staged the same way would run
with the wrong ones.

## Surface API (v3.0 new)

The v3 surface API is **not** in v2.x — it's new-in-v3.0. Three
backend-specific configure entries + three backend-agnostic
per-frame ops:

```cyrius
# Configure — one of three, depending on what you're shipping
var s1 = gpu_surface_configure_wgpu(ctx, wgpu_surface, w, h);
var s2 = gpu_surface_configure_native_kiosk(ctx, card_fd, w, h);
var s3 = gpu_surface_configure_native_logind(ctx, w, h);

# Per-frame — backend-agnostic
var fb = gpu_surface_acquire(ctx, surface);   # back-buffer ptr
# ... render into fb ...
# native (4.5.3): fb is a backend record (AMD's alternates between two shapes), so write the
# frame at gpu_surface_frame_addr(ctx, surface), gpu_surface_frame_pitch(ctx, surface) bytes
# a row, XRGB8888 (B, G, R, X in memory)
gpu_surface_present(ctx, surface);             # block on vsync
gpu_surface_release(ctx, surface);             # at shutdown
```

**Choose the configure entry based on session shape:**

| Entry | When | Pre-conditions |
|---|---|---|
| `_wgpu` | wgpu backend | Caller already created a `WGPUSurface` from the windowing library |
| `_native_kiosk` | native, dev/no-compositor | Caller has opened `/dev/dri/cardN` and called `SET_MASTER` themselves |
| `_native_logind` | native, in-session (compositor running) | Built with `-D MABDA_LOGIND`; consumer called `samvada_native_init()`; logind delegates DRM master via `TakeDevice()` |

`_native_logind` is the intended production path for desktop apps. `_native_kiosk`
is the bring-up / kiosk path. `_wgpu` continues to work unchanged.

## samvada wiring (logind path only)

If you ship `_native_logind`, build with `-D MABDA_LOGIND` (off by
default; without the flag the entry returns 0) and add the `samvada`
dbus client, a sister AGNOS package, to your `cyrius.cyml`:

```cyml
[deps.samvada]
git = "https://github.com/MacCracken/samvada.git"
tag = "1.1.2"
modules = ["dist/samvada.cyr"]
```

samvada 1.1.2's native backend (`samvada_native_init()`) is pure-Cyrius
dbus — no C shim, no libsystemd. Your consumer initializes it once,
before configuring the surface; mabda never initializes samvada itself:

```cyrius
var s3 = 0;
if (samvada_native_init() == 0) {           # 0, or a negative errno
    s3 = gpu_surface_configure_native_logind(ctx, w, h);
}
if (s3 == 0) {
    # logind path unavailable — fall back to _native_kiosk
}
```

mabda then routes through samvada (`samvada_session_take_device`) to ask
logind for the master fd. If samvada was never initialized, take_device
returns `-EINVAL` and `gpu_surface_configure_native_logind` returns 0, so
the consumer can fall back to `_native_kiosk`. Don't pin samvada below
1.1.2. Earlier versions could return the wrong fd or fail `TakeDevice`. Through 1.1.1 a
local user could choose the descriptor `TakeDevice` returned (samvada 1.1.2, P1-1, HIGH).

samvada's libsystemd C shim still exists as an opt-in fallback (C entry
`samvada_shim_init()`). samvada's roadmap retires it at 1.2.0. mabda's
live-bus end-to-end run of the logind path from a seated session, which that
retirement waited on, passed on AMD and NVIDIA in mabda 4.4.0. **v4.0.1 deprecates the
AMD wgpu route** (AMD-on-wgpu still works with a one-shot warning;
`-D MABDA_AMD_WGPU_STRICT` enforces native-only). (v4.0 itself shipped
NVIDIA native.)

If you don't need the logind path (kiosk / development / no
compositor in your session), skip samvada entirely — `_native_kiosk`
takes a raw card_fd you opened yourself.

## Surface dimension constraints

The native backends set one mode: the preferred (EDID) mode of the first
connected connector. mabda selects no other mode, by `(w, h)` or
otherwise (open work, see the roadmap, "native KMS mode selection"), so
what `width` / `height` do depends on the backend:

- **wgpu** — honours `width`/`height` as wgpu does (the driver may
  refuse a size the swap chain cannot take).
- **native AMD and native NVIDIA** — `width`/`height` must equal that
  preferred mode. Any other size makes configure return 0, with
  `GPU_ERR_SURFACE_CONFIG` and both sizes recorded (`gpu_last_error()`,
  `gpu_last_error_message()`). Ask for the size first:
  `native_kms_first_connected_mode(card_fd, out)` writes the mode's
  width at `out+0` and height at `out+8` (i64 each) and needs no DRM
  master.
- **both native paths** — the frames are `DRM_FORMAT_XRGB8888`: bytes
  B, G, R, X in memory, so a pixel is the 32-bit word `0x00RRGGBB`. An
  RGBA8 render target copied in byte for byte shows red and blue
  swapped.

The rule comes from the v3.0 audit (2026-04-30, HIGH-1), which closed
a silent substitution: the native path discarded the consumer's
`width`/`height` and used the preferred mode without saying so.
Cross-backend identity (write portable code, swap backends, see the
same pixels) needs a loud failure on a mismatch. NVIDIA's surface
(v4.0) took the size as a hint until 4.5.3, which applied the same
refusal to it. Before, a consumer that filled the size it had asked for
wrote past the frame when that size was larger than the mode, and saw a
sheared frame when it was smaller.

## Render target dimension constraints (native AMD)

Native AMD render targets created via `gpu_render_target_*` must have
**even** width and height: `native_rt_create_2d_rgba8`
(`src/backend_native.cyr`) rejects odd dims with
`GPU_ERR_TEXTURE_DIMENSION`. It also caps the dimension via the shared
`validate_dimensions(w, h, MABDA_MAX_TEXTURE_DIM_2D)` guard before the
size math. The rule's original cause, an integer `rt_width / 2` in the
viewport math that lost an odd side's half pixel, is gone in 4.5.3 (the
half extents are f64). The rule itself stays until an odd target is
proven on the GPU, by a full-coverage readback of odd-sized targets
(open work, see the roadmap, "native AMD odd render targets"). The
render graph's native transients (`rg_build_ctx`) refuse odd sides too,
and lift with it.

Native NVIDIA takes odd sides: since 4.5.3 its draw programs the exact
half extent (`native_nv_push_draw`), so the last column and row are
drawn (before, the integer divide left them out, as on AMD).

Since 4.5.3 the refusal records its reason: `gpu_render_target_create`
returns 0, and `gpu_last_error_message()` says "native AMD render
target: width and height must be even" (before, it returned a bare 0).
A pass begun on an odd-sided attachment is refused the same way, with
`GPU_ERR_TEXTURE_DIMENSION` recorded.

What **did** change is RT VA allocation. v3.4.2 replaced the old
single fixed RT VA with a **per-context RT VA sub-allocator**
(`native_ctx_alloc_rt_va`, cursor at ctx +168, 256 MiB bump region at
`_NATIVE_RT_VA_BASE`), so multiple live render targets no longer
collide on one VA; v3.4.3 raised the GEM_VA span alignment to 64 KiB
to avoid an `EINVAL` on 4-KiB-but-not-64-KiB spans.

### Linear row pitch (native AMD, 4.5.3)

The GPU's texture unit and colour buffer take a linear surface's rows
256 bytes apart. Until 4.5.3 native AMD laid every surface out with
tight rows, so a render target, sampleable texture or render-graph
transient whose rows were not a multiple of 256 bytes (64 RGBA8 texels)
drew and sampled wrong: a draw into a 1366-wide target landed rows at
the wrong pitch, and a 36-wide texture sampled its first row for every
row. Since 4.5.3 those surfaces pad each row to
`native_rt_pitch_bytes(width)` bytes (`native_linear_pitch_bytes` for
any row; `native_tex_row_pitch(record)` gives a record's own), and
an array's or cube's layers sit `pitch * height` apart.

Nothing changes for code that goes through the API:
`gpu_texture_write`, `gpu_texture_read`, `gpu_texture_write_layer_level`
and `gpu_render_target_read` take and return tight rows on every backend.
Some numbers grow for a width that is not a multiple of 64: a target's
BO and VA step (1260 x 682 takes 0x360000, was 0x350000), and on a
native render graph `rg_backing_bytes`, `rg_transient_offset` and
`rg_plan_aliasing_stats` (its texture slots are pitch x height).
Code that reads `NATIVE_RT_FIELD_ADDR` / `NATIVE_TEX_FIELD_ADDR` directly
must index rows at the pitch. Storage textures and mip chains, which
shaders address by VA, keep tight rows; a storage RGBA8 texture whose
width is not a multiple of 64 is therefore refused as a render-pass
attachment (`GPU_ERR_TEXTURE`, the reason recorded): draw into a render
target instead.

## Compute / draw caveats (native)

- Single-shader-pair-per-pipeline. The native render path uses a
  fixed FS+VS pair set up at pipeline create time.
- `vc` (vertex count) on `render_pass_draw` is now **honoured** —
  `_backend_native_render_pass_draw` rejects `vc <= 0` and draws the
  caller-supplied count. A draw takes one instance: `ic != 1`
  returns `GPU_ERR_NOT_IMPLEMENTED` (see "Known native limitations").
  Through the render tier (`gpu_render_pass_draw_vertices`) both
  refusals record their reason since 4.5.3 (`gpu_last_error_message()`):
  a vertex count below 1 is `GPU_ERR_OTHER`, an instance count other
  than 1 `GPU_ERR_NOT_IMPLEMENTED`.
- **Native AMD applies the pass clear (4.5.3).** The begin checks the
  attachment and keeps the clear colour; the target is filled on the
  CPU when the pass first runs: at its first draw, or at
  `gpu_render_pass_end` when it drew nothing (in a render graph, when
  the node runs, in graph order). The fill first waits for the GPU
  work already queued on the context, which may still read or write
  the target, so a pass's first draw is a CPU sync point. A failed
  wait leaves the target untouched and the clear pending: that draw,
  or `gpu_render_pass_end`, returns the `GPU_ERR_*` with the reason
  recorded. So check `gpu_render_pass_end`'s return as well; it also
  reports an attachment that can no longer be rendered into. Until
  4.5.3 the colour was stored and never applied, so a pass that drew
  nothing, or the pixels a draw left uncovered, kept the target's old
  bytes where wgpu shows the clear colour. Native NVIDIA still stores
  the colour without applying it.
- `gpu_buffer_create` / `_write` / `_read` are **real** on the native
  backend as of v3.2 (Phase X) — see
  `_backend_native_buffer_create` / `_write` / `_read` in
  `src/backend_native.cyr`. Create allocates a 64 KiB-aligned GTT BO
  and VA-maps it; write/read are bounds-checked coherent memcpys into
  the mmap. This unblocks the public transfer-copy API
  (`gpu_buffer_copy`) and portable buffer code across backends.
- Shader modules on native: SPIR-V compute modules through
  `gpu_shader_module_create_spirv` on both AMD and NVIDIA (compiled
  in-tree), and pre-compiled SM75 SASS through `gpu_shader_module_create`
  on NVIDIA. On AMD `gpu_shader_module_create` returns 0
  (`SHMOD_ERR_SRC_KIND`): it takes no pre-compiled GFX9 ISA. See "Shaders"
  above.

## Test matrix the consumer should run

```sh
# every gate of a backend, tallied (4.5.3): make test-gpu (wgpu),
# make test-native-all (amdgpu), make test-nvidia-all (nouveau)

# on a box with wgpu-native available
make test-phase0
make test-render-e2e

# on a box with amdgpu hardware (render-node access enough)
make test-native-compute-store
make test-native-render-e2e

# on a box with amdgpu hardware + DRM master (kiosk / vt-switch / logind)
make test-native-kms-modeset
make test-native-present-e2e
```

The first two prove the wgpu path didn't regress. The compute /
render natives prove BO + CS submission. The KMS programs prove the
present pipeline end-to-end. Consumers should add an
`integration_native_<your-thing>.cyr` smoke alongside the
existing `integration_<your-thing>.cyr` they already have on
the wgpu path.

## When to flip

- **Stay on wgpu** if cross-platform matters, or if Intel is in scope
  (Intel has no native backend yet). Native now covers both AMD (v3.0)
  and NVIDIA (v4.0); Intel native is tentatively v5.0 (see the roadmap),
  so Intel consumers stay on wgpu until then.
- **Consider native** if your consumer is AGNOS-targeted, or if the
  wgpu-native runtime cost / dependency is a problem you want to drop.
  The native path has ~2x lower CPU overhead for the smoke shapes (no
  FFI marshalling, direct ioctl) but a smaller feature surface than
  wgpu.
- **Ship all three** by writing your code against the public API and
  choosing the `gpu_context_*` constructor at startup (a program linked
  with the wgpu launcher can still call the native constructors). That's
  the architectural sell — same code, three backends, swap at startup.

## Known native limitations

What native AMD does not do today:

- **One instance per draw.** `ic != 1` returns `GPU_ERR_NOT_IMPLEMENTED`
  (the remainder of the [2026-04-30 audit](../audit/2026-04-30-audit.md)'s
  LOW-4). Instanced draws belong to the native rendering beyond the
  vertex-less subset that the roadmap schedules for v5.0.
- **Even-dimension render targets only** (see "Render target dimension
  constraints"). Lifting the rule is open work: see the roadmap,
  "native AMD odd render targets".
- **One surface size**, the connector's preferred mode, as on native
  NVIDIA (see "Surface dimension constraints"). Choosing another mode is
  open work: see the roadmap, "native KMS mode selection".
- **Mip chains are storage-only, and arrays and cubes have one level** (see
  "Textures on the native backends").
- **No depth buffer, no stencil, no 3D texture, no copy between textures.** Each
  call says so: `GPU_ERR_NOT_IMPLEMENTED` with a reason, and the two formats with a
  stencil are refused at the texture's create. The depth and the copies belong to
  v5.0 (see the roadmap).
- **Some SPIR-V that wgpu runs**: see the table in "GLSL for the native
  compilers".

The rest of what that audit left open at 3.0 (the two-pass DRM
discovery clamp, MED-4; `set_master`'s `-EINVAL`, MED-5; the per-draw
and per-dispatch PM4 allocations, MED-7 and LOW-5; LOW-1 and LOW-2) was
fixed in 3.0.0-rc.2. Until 4.5.3 this guide still listed those items as
open.

## Textures on the native backends

[`usage.md`](usage.md#textures) explains the calls. This is how far each of them goes here:

| | native AMD | native NVIDIA |
|---|---|---|
| `gpu_texture_write_rect`, `_write_box` (4.6.0) | arrays, cubes, targets and mip chains, and compressed textures that are only stored. Of a compressed texture that is sampled only whole layers, for its blocks lie in tiles | RGBA8 textures and targets |
| `gpu_texture_load_ktx2_into`, `_dds_into` (4.6.0) | a layer or a face of one level, compressed ones too; a render target; a 2D texture with its levels | RGBA8 textures and targets, a file of one level |
| `gpu_texture_create_2d_array_mipped` (4.6.0) | with `mip_count` 1 | refused: no arrays |
| `gpu_texture_create_3d` (4.6.0) | refused | refused |
| `gpu_texture_copy`, `_copy_rect` | refused | refused |

A write waits until the GPU is done with the work of the context, and then goes
through the CPU or the copy engine. So write many small parts of one layer as one
bigger part.

From the 4.5.3 audit: a texture loaded with a mip chain is
storage-only on native AMD. A DDS or KTX2 file with 2+ levels, and
`gpu_texture_load_png_mipped` / `gpu_texture_load_jpeg_mipped`, load as
LINEAR storage with no T#: write and read-back work, but
`gpu_render_pass_bind_texture` refuses the texture (`GPU_ERR_TEXTURE`,
with the reason in `gpu_last_error_message`).
`gpu_ctx_supports_format` answers for the format, not the level count, so
it passes such a file. A single-level file loads sampleable (a 2D one
since 4.5.3, an array or cube one since v3.4). A sampleable native mip
chain is open work (see the roadmap, "native sampleable mip chains").

Native AMD cubes and arrays have one level: pass `mip_count` 1 to
`gpu_texture_create_cube` and `gpu_texture_create_2d_array_mipped` there.
A `mip_count` of 0 means the full chain, which native refuses for any size
above 1 (it returns 0, the reason recorded); wgpu builds the chain. A
mipped cube or array is open work on native (see the roadmap, "mipped array /
cube loads").

## Questions / report back

If your consumer hits a wall the audit didn't predict, file under
`docs/development/issues/` with the `native-backend` tag. Phase B/C/D coverage
is bounded by the in-tree test matrix — your real workload is the
real test.
