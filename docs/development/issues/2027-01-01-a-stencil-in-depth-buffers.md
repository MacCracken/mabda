# Request: a stencil in depth buffers

**Status:** open, for later review. Nothing is wrong: `MABDA_TEXFMT_DEPTH32F` is the one depth format, and it has no
stencil.
**Filed:** 2027-01-01, from soorat 2.6.0 (`soorat/docs/adr/0002`, row 107).
**Placement:** the formats (`src/texture_format.cyr`), the pipeline descriptor (`gpu_pipeline_desc_depth`,
`src/gpu_pipeline.cyr:397`), the pass descriptor (`gpu_pass_desc_depth`, `src/gpu_target.cyr:271`), the views, and the wgpu
backend.
**Severity:** **Low.** soorat does without it, below.
**Affects:** mabda 4.5.8 (read at `f8e6166`).

## Summary

A stencil is a small number for each pixel that a draw can set and a later draw can ask for. soorat would use it to say
what takes decals: walls and ground do, whoever walks past doesn't, and a bullet hole in a wall must not show on them.
Outlines around a chosen thing, mirrors and portals are made with it too.

The old calls can make such a buffer: `depth_texture_new(device, width, height, DEPTH_FORMAT_DEPTH24_PLUS_STENCIL8)` in
`src/depth.cyr`. But no draw can use its stencil: pipelines and passes are described by `gpu_pipeline_desc_*` and
`gpu_pass_desc_*`, and these know neither a format with a stencil nor what to do with one.

## The way around

soorat's decals lie on what was drawn before them. So a frame draws what takes decals, then the decals, then everything
else: three passes, where two would do. And a program has to keep to that order.

## The request

1. **A format.** Depth32FloatStencil8 keeps the 32 bits that soorat's depths have today. It is an optional feature, which
   the launcher would have to ask for, as it does for BC. Depth24PlusStencil8 needs no feature.
2. **Pipelines:** how the stencil is compared, what happens to it (keep, zero, replace, invert, add, subtract) when the test
   fails, when the depth fails and when both pass, and the two masks.
3. **Passes:** load or clear it, keep or drop it, and read only, as for the depth.
4. **Views:** soorat's shaders read a frame's depths (occlusion, anti-aliasing, decals, clouds). A format with both needs a
   view of the depth alone, and `_wgpu_view_desc_fill` always asks for all aspects.
5. **The number to compare with** (`wgpuRenderPassEncoderSetStencilReference`) is not among the launcher's 84 functions, and
   a new one means that everybody rebuilds the launcher. One mark does without: by WebGPU's rules the number is 0 when a
   pass begins. So what takes decals adds 1 (up to 255 and no further), what takes none sets 0, and the decals ask for "not
   0". Not tried. Then this point can wait until somebody needs several marks.

A backend that can't do it says so by an error code, as today.

## Close

Done when one draw marks a part of a picture, and a second one in a later pass draws only there while its shader reads the
depths of the same buffer. soorat would then offer the mark beside its order of drawing, which stays.
