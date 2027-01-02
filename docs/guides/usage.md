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
# the second vertex goes to &buf + 32, the third to &buf + 64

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

## Textures

A texture has **levels**: level 0 is the whole picture, and each level after it is half as wide and half
as high. It has **layers** too if it is an array (a cube has six, its faces), or **slices** if it is a 3D
texture. Each create returns a texture, or 0, and then `gpu_last_error_message()` says why:

| Create | What it makes |
|---|---|
| `gpu_texture_create_2d_fmt_mipped(ctx, width, height, fmt, mip_count)` | one picture with its levels |
| `gpu_texture_create_2d_array_mipped(ctx, width, height, fmt, layers, mip_count)` (4.6.0) | an array: up to 256 pictures of one size behind one binding |
| `gpu_texture_create_cube(ctx, size, fmt, mip_count)` | a cube |
| `gpu_texture_create_3d(ctx, width, height, depth, fmt, mip_count)` (4.6.0) | a 3D texture |

`fmt` is a `MABDA_TEXFMT_*` id, and a `mip_count` of 0 makes all levels. `gpu_texture_width`, `_height`,
`_format`, `_levels`, `_layers` and `_depth`, each with `(ctx, tex)`, say what a texture has (the last three
since 4.6.0). Every write takes tight rows, and the exact size of what it writes:
`mabda_texfmt_data_size(fmt, width, height)`.

Not every backend has all of it. What one does not have it refuses with a reason:

| | wgpu | native AMD | native NVIDIA |
|---|---|---|---|
| arrays and cubes | yes | with one level (`mip_count` 1) | no |
| 3D textures | yes | no | no |
| a part of a texture | every texture but a depth one | every one but a part of a compressed layer that is sampled | RGBA8 textures and targets |
| a file into a layer | every format, level and layer that the texture has | a layer or face of one level, a target, a 2D texture with its levels | RGBA8 textures and targets |
| copies | yes | no | no |
| a stencil | yes | no | no |

### Arrays with smaller copies

An array lets one binding hold several pictures of the same size, for instance the materials of a ground.
Since 4.6.0 it can have all levels, so a picture that is far away does not shimmer:

```cyrius
# four materials of 256 x 256 texels; `pictures` holds them one after another
var one = mabda_texfmt_data_size(MABDA_TEXFMT_RGBA8, 256, 256);
var ground = gpu_texture_create_2d_array_mipped(ctx, 256, 256, MABDA_TEXFMT_RGBA8, 4, 0);
if (ground == 0) { return 1; }                   # gpu_last_error_message() says why
for (var k = 0; k < 4; k = k + 1) {
    gpu_texture_write_layer_level(ctx, ground, k, 0, pictures + k * one, one);
}
gpu_texture_generate_mipmaps(ctx, ground);       # levels 1 and on, in every layer
```

The shader declares it as `texture_2d_array<f32>`, and its layout entry is
`gpu_bgl_texture(l, binding, GPU_STAGE_FRAGMENT, GPU_SAMPLE_FLOAT, GPU_VIEW_2D_ARRAY, 0)`.

On wgpu mabda makes the levels of RGBA8, BGRA8 (both with their sRGB twins) and RGBA16F. In any other format write
each level yourself. A compressed level counts in whole blocks, and the size call knows that:

```cyrius
# one BC7 material with its levels, the largest first and without gaps, into layer `k`
var at = blocks;
for (var level = 0; level < gpu_texture_levels(ctx, tex); level = level + 1) {
    var side = mip_level_dim(256, level);
    var n = mabda_texfmt_data_size(MABDA_TEXFMT_BC7, side, side);
    if (gpu_texture_write_layer_level(ctx, tex, k, level, at, n) != 0) { return 1; }
    at = at + n;
}
```

If each material is a file, [load it into its layer](#texture-files-and-a-file-into-a-layer) instead.

### Writing a part of a texture

`gpu_texture_write_rect` (4.6.0) writes a rectangle and leaves every other texel as it is:

```cyrius
# an editor's brush: 32 x 32 texels at (480, 200) of layer 2, level 0
var n = mabda_texfmt_data_size(MABDA_TEXFMT_RGBA8, 32, 32);      # 4,096 bytes, not the 4 MB of the level
var rc = gpu_texture_write_rect(ctx, weights, 2, 0, 480, 200, 32, 32, brush, n);
if (rc != 0) { return rc; }                                      # nothing was written; the reason is recorded
```

`gpu_texture_write_box(ctx, tex, level, x, y, z, w, h, d, src, n)` writes the same rectangle into `d`
layers, faces or slices at once, from number `z` on.

- **The smaller copies are not made again.** Write the same part of each level too, or call
  `gpu_texture_generate_mipmaps` once you are done.
- **Compressed formats go by whole blocks.** `x` and `y` lie on a block. `w` and `h` are whole blocks, or end
  exactly at the edge of the level.
- **Through a view** the level and the layer count from the view's first ones.
- **On the native backends each call first waits for the GPU**, as their other writes do. Collect small parts
  that belong together and write them in one call.

`gpu_texture_copy_rect` takes compressed formats too since 4.6.0, by the same rule for blocks and with one
more: a block that the edge of a level cuts goes only to the same edge of the other level.

### 3D textures

A 3D texture (4.6.0, wgpu) is filled and read like a stack of pictures, and the sampler also mixes between the
slices:

```cyrius
# a cloud's shape: 64 x 64 x 64 texels of one channel, with all levels
var cloud = gpu_texture_create_3d(ctx, 64, 64, 64, MABDA_TEXFMT_R8, 0);
if (cloud == 0) { return 1; }
gpu_texture_write(ctx, cloud, density, 64 * 64 * 64);            # all slices of level 0, one after another
gpu_texture_generate_mipmaps(ctx, cloud);                        # in every format that a 3D texture can have

var l = gpu_bind_group_layout_new();
gpu_bgl_texture(l, 0, GPU_STAGE_FRAGMENT, GPU_SAMPLE_FLOAT, GPU_VIEW_3D, 0);
gpu_bgl_sampler(l, 1, GPU_STAGE_FRAGMENT, GPU_SAMPLER_FILTERING);
var layout = gpu_bind_group_layout_create(ctx, l);
gpu_bind_group_layout_free(l);
# GPU_ADDRESS_REPEAT repeats along all three axes
var smp = gpu_sampler_object_create(ctx, GPU_FILTER_LINEAR, GPU_ADDRESS_REPEAT, GPU_COMPARE_NONE);
var g = gpu_bind_group_new(layout);
gpu_bg_texture(g, 0, cloud);
gpu_bg_sampler(g, 1, smp);
var bound = gpu_bind_group_create(ctx, g);
gpu_bind_group_free(g);
```

```wgsl
@group(0) @binding(0) var cloud: texture_3d<f32>;
@group(0) @binding(1) var smp: sampler;
// textureSampleLevel(cloud, smp, place, level).r
```

- **The third number is the slice.** Where a call takes a layer, it is the slice of a 3D texture. But a 3D
  texture has one layer: **a loop up to `gpu_texture_layers` writes one slice and no more.** The slices of a level
  are `mip_level_dim(gpu_texture_depth(ctx, cloud), level)`, for they halve too.
- Each side is 1 to 2,048 texels, in every colour format that is not compressed.
- A copy takes all slices, and both textures must have the same number of them.
- A render pass cannot draw into one, and a compute shader cannot write to one.

### Texture files, and a file into a layer

`gpu_texture_load_ktx2(ctx, bytes, len)` and `gpu_texture_load_dds` make a texture of their own out of a file,
on wgpu also a 3D one (4.6.0). To put a file into one layer of a texture that exists, ask for its header first. That
takes no context and no graphics card:

```cyrius
# four materials in a KTX2 file each: `files` and `sizes` are their addresses and lengths
var info[72];                                    # GPU_TEXFILE_INFO_SIZE bytes, the GPU_TEXFILE_* fields
if (gpu_ktx2_info(load64(files), load64(sizes), &info) != 0) { return 1; }
var tex = gpu_texture_create_2d_array_mipped(ctx, load64(&info + GPU_TEXFILE_WIDTH),
    load64(&info + GPU_TEXFILE_HEIGHT), load64(&info + GPU_TEXFILE_FORMAT), 4, load64(&info + GPU_TEXFILE_LEVELS));
if (tex == 0) { return 1; }
for (var k = 0; k < 4; k = k + 1) {
    var rc = gpu_texture_load_ktx2_into(ctx, tex, k, load64(files + k * 8), load64(sizes + k * 8));
    if (rc != 0) { return rc; }                  # layer k is as it was; gpu_last_error_message() says why
}
```

`gpu_dds_info` and `gpu_texture_load_dds_into` do the same for DDS files.

- **The file has to fit as it is**: the width, height, format and number of levels of the texture. The sRGB
  twin of a format is another format. What does not fit is `GPU_ERR_TEXTURE`, a damaged file is
  `GPU_ERR_CONTAINER_PARSE`, and a file that mabda does not read `GPU_ERR_FORMAT_UNSUPPORTED`.
- **A file that is refused changes nothing.** All levels are checked and unpacked before the first is written.
- A file packed with Zstandard or zlib needs a decoder, as for the other load:
  [`docs/stdlib-integration.md`](../stdlib-integration.md) has the two calls. `GPU_TEXFILE_PACKED` is not 0 for such a file.
- `GPU_TEXFILE_DEPTH` is the number of slices of a 3D texture, and 0 for every other file.

### Compressing textures on the CPU

`mabda_bc_encode(fmt, src, src_len, width, height, src_pitch, dst, dst_len)` makes BC1, BC3, BC4, BC5 and BC7.
For BC7 `mabda_bc7_encode_effort` (4.6.0) takes one argument more, how much of the search to do:

| Effort | For | Time |
|---|---|---|
| `MABDA_BC7_ALL` | a finished game; the blocks of `mabda_bc7_encode` | 1 |
| `MABDA_BC7_FEW` | daily work | about a tenth |
| `MABDA_BC7_ONE` | a first look | about a seventeenth |

Any number of threads may encode at the same time (4.6.0). To share one picture, give each thread whole rows of
blocks. The blocks are those of one call:

```cyrius
# One thread's share of an RGBA8 picture: the rows of blocks first, first + step, first + 2 * step, ...
fn encode_share(src, width, height, dst, first, step): i64 {
    var row = mabda_texfmt_data_size(MABDA_TEXFMT_BC7, width, 4);    # the bytes of one row of blocks
    for (var k = first; k * 4 < height; k = k + step) {
        var h = height - k * 4;
        if (h > 4) { h = 4; }                                        # the last row may be a cut one
        var n = mabda_bc7_encode_effort(src + k * 16 * width, h * width * 4, width, h, width * 4,
            dst + k * row, row, MABDA_BC7_FEW);
        if (n < 0) { return n; }                                     # -GPU_ERR_*, the reason recorded
    }
    return 0;
}
```

A program that does nothing else with mabda can take the small bundle `dist/mabda-blocks.cyr`:
[`docs/stdlib-integration.md`](../stdlib-integration.md#only-the-block-compressors).

## Marking pixels with a stencil

A depth buffer can hold a small number beside each depth, the **stencil** (4.6.0, wgpu). One draw sets it, and a
later draw asks for it. The example: a bullet hole should show on walls and on the ground, and not on somebody who
walks past.

```cyrius
# once: a depth buffer with a stencil. Every device has the 24-bit one; 32 bits where the device can.
var fmt = MABDA_TEXFMT_DEPTH24PLUS_STENCIL8;
if (gpu_ctx_supports_depth_format(ctx, MABDA_TEXFMT_DEPTH32F_STENCIL8) == 1) {
    fmt = MABDA_TEXFMT_DEPTH32F_STENCIL8;
}
var depths = gpu_render_target_create(ctx, width, height, fmt, 1);

# three pipeline descriptors, each with its shaders and targets already set
# what takes bullet holes adds 1 wherever it is in front (it stops at 255)
gpu_pipeline_desc_depth(wall, fmt, 1, GPU_COMPARE_LESS);
gpu_pipeline_desc_stencil(wall, GPU_COMPARE_ALWAYS, GPU_STENCIL_KEEP, GPU_STENCIL_KEEP,
    GPU_STENCIL_INCREMENT_CLAMP);
# EVERYTHING ELSE in that pass sets 0 wherever it is in front
gpu_pipeline_desc_depth(walker, fmt, 1, GPU_COMPARE_LESS);
gpu_pipeline_desc_stencil(walker, GPU_COMPARE_ALWAYS, GPU_STENCIL_KEEP, GPU_STENCIL_KEEP, GPU_STENCIL_ZERO);
# the holes draw where the stencil is not 0, and change neither the depth nor the stencil
gpu_pipeline_desc_depth(hole, fmt, 0, GPU_COMPARE_ALWAYS);
gpu_pipeline_desc_stencil(hole, GPU_COMPARE_NOT_EQUAL, GPU_STENCIL_KEEP, GPU_STENCIL_KEEP, GPU_STENCIL_KEEP);
```

```cyrius
# per frame, pass 1: walls, the ground and whoever walks there, in any order
gpu_pass_desc_color(pd, picture, GPU_LOAD_CLEAR, COLOR_BLACK());
gpu_pass_desc_depth(pd, depths, GPU_LOAD_CLEAR, F64_1);
gpu_pass_desc_stencil(pd, GPU_LOAD_CLEAR, 0);                    # after gpu_pass_desc_depth
var pass = gpu_render_pass_begin_desc(ctx, pd);
# ... the draws ...
if (gpu_render_pass_end(ctx, pass) != 0) { return 1; }

# pass 2: the holes. Their shader reads the depths of the same buffer, so the pass changes nothing in it.
gpu_pass_desc_reset(pd);
gpu_pass_desc_color(pd, picture, GPU_LOAD_LOAD, 0);
gpu_pass_desc_depth(pd, depths, GPU_LOAD_LOAD, F64_1);
gpu_pass_desc_depth_read_only(pd, 1);
gpu_pass_desc_stencil_read_only(pd, 1);
pass = gpu_render_pass_begin_desc(ctx, pd);
# ... the holes, with gpu_texture_view_depth_only(ctx, depths) bound as texture_depth_2d ...
if (gpu_render_pass_end(ctx, pass) != 0) { return 1; }
```

- ⚠ **Everything in pass 1 that takes no holes needs `GPU_STENCIL_ZERO`.** A pipeline that says nothing of the
  stencil leaves it as it is. Then the wall's mark stays on whoever walks in front of the wall, and the hole
  shows on them. Nothing reports that.
- **The number that a compare asks for is 0 when a pass begins**, so one kind of mark needs no call for it. For
  several kinds set the number with `gpu_render_pass_set_stencil_reference(ctx, pass, n)` and write it with
  `GPU_STENCIL_REPLACE`. This one call needs the launcher of 4.6.0, and so does the 32-bit format. Or share the
  8 bits among them with `gpu_pipeline_desc_stencil_masks`.
- **A pass that says nothing of the stencil has it read-only.** A pipeline that would change it is then refused
  when the pass ends (`GPU_ERR_VALIDATION`).
- **To read the depths in the pass that compares with them**, depth and stencil must both be read-only. Bind
  `gpu_texture_view_depth_only(ctx, depths)`: a texture that holds both is refused as it is.
- **A pass and all its pipelines name the same depth format.** The units of a depth bias
  (`gpu_pipeline_desc_depth_bias`) are not the same with 24 bits as with 32.
- **Reading back**: the stencil through a view, `gpu_texture_view_create_aspect` with `GPU_ASPECT_STENCIL_ONLY`,
  one byte a texel. 32-bit depths can be read back, 24-bit ones can't.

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
