# Request: 2D arrays with smaller copies (mip levels) — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.6.0** (<<DATE>>) on wgpu: `gpu_texture_create_2d_array_mipped(ctx, width, height, fmt, layers,
mip_count)`, as proposed. Native AMD takes one level and refuses more with its reason. CPU: `tests/tcyr/target_tier.tcyr`, the filing's own case of
three layers of 64 x 32 in RGBA8 and BC7. <<CARD>> Hardware: `make test-wgpu-array-mips-e2e`, where a shader reads every texel of each layer and level,
on the Cezanne and on NVK. How to use them: `docs/guides/usage.md`, *Arrays with smaller copies*.
**As filed:** nothing is wrong: the comment at `gpu_texture_create_2d_array` and the roadmap
("Mipped array / cube loads") both say that it is missing. This is a consumer that needs it.
**Filed:** 2027-01-01, from soorat 2.6.0 (`soorat/docs/adr/0002`, row 108).
**Placement:** `gpu_texture_create_2d_array` (`src/texture.cyr:419`) and each backend's array create.
**Severity:** **Low.** There is a way around it on wgpu, below.
**Affects:** mabda 4.5.8 (read at `f8e6166`). The code is the same as in 4.5.4, soorat's pin.

## Summary

Every card offers a shader 16 textures, and some no more. A ground of four materials with four pictures each doesn't fit
beside the shadow maps unless the pictures of one kind share a texture. That is what a 2D array is for. But an array has
one level only, and ground seen at a distance without smaller copies shimmers.

## The way around

soorat makes a cube with all its levels (`gpu_texture_create_cube`) and reads its six faces as an array, through
`gpu_texture_view_create(ctx, cube, GPU_VIEW_2D_ARRAY, 0, 0, 0, 6)`. It works on wgpu: `src/layers.cyr` and
`tests/gpu_ground.cyr` in soorat, on a Radeon. What it costs:

- six layers at the most, and always six, also where a game has two materials;
- square pictures only;
- nothing on native AMD, whose cubes have one level.

## The request

An array with a number of levels, for instance `gpu_texture_create_2d_array_mipped(ctx, width, height, fmt, layers,
mip_count)`, where 0 is the whole chain, as for the other creates. (The one that exists is public and has no room for it.)

On wgpu most of it is there. `_wgpu_tex_create` takes levels and layers together, and
`_backend_wgpu_texture_create_2d_array` hands it a 1 for the levels. `gpu_texture_write_layer_level`,
`gpu_texture_generate_mipmaps` and the views go by the texture's own counts, which the cube shows.

Native AMD needs more: its layers are written at level 0 only, and its chains can't be sampled yet ("Native sampleable
mip chains" on the roadmap). Until then a refusal with its reason is enough there.

Loading such arrays from DDS and KTX2 files is the other half of the roadmap's item. soorat doesn't need it: its layers
come from a file each (see `2027-01-01-compressed-blocks-into-a-layer.md`).

## Close

Done when an array of, say, three layers of 64 x 32 texels with all levels is written level by level, in RGBA8 and in BC7,
and a shader reads the right texel of each layer and level. soorat then drops its cube, and with it the three limits above.
