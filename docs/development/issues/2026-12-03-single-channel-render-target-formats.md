# Request: single-channel colour formats (R8Unorm, R16Float) for textures and render targets

**Status:** open.
**Filed:** 2026-12-03, from soorat's Cyrius port, M8 part b (`soorat/docs/development/port-parity.md` §9.2; ledger
row L30).
**Placement:** the format table (`MABDA_TEXFMT_*`, `mabda_texfmt_to_wgpu`, `mabda_texfmt_is_color_target`,
`mabda_texfmt_block_bytes`) and the wgpu backend's texture and render-target creation and readback.
**Severity:** **Low.** soorat renders into Rgba8 or Rgba16Float meanwhile, at four times the memory and bandwidth.
**Affects:** mabda 4.5.0 (`506c2cf`).

## Summary

`MABDA_TEXFMT_*` has 25 formats, every uncompressed colour one four-channel (RGBA8, RGBA8 sRGB, BGRA8, BGRA8 sRGB,
RGBA16F). soorat 1.2.0's `SsaoPipeline` renders its ambient-occlusion term, one value per pixel, into a single-channel
target: its documentation names R8Unorm or R16Float, and its GPU smoke test builds the pipeline and the target as
R8Unorm. The Cyrius port can't: `gpu_render_target_create` takes no such format, and neither does a pipeline's colour
target.

## The request

Two formats, at least, usable as a sampled texture, a render target (`gpu_render_target_create`, a pipeline's colour
target) and a readback (`gpu_render_target_read`, one or two bytes a texel):
- `MABDA_TEXFMT_R8` (wgpu `R8Unorm`, filterable, renderable, blendable);
- `MABDA_TEXFMT_R16F` (wgpu `R16Float`, filterable, renderable, blendable).

R32Float and RG variants would round the table out but aren't needed by soorat.

## Close

soorat's SSAO output and its tests move to the single-channel formats, and its stand-in note (`UPSTREAM(L30)` in
`src/ssao.cyr`) comes out.
