# No 3D textures — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.6.0** (<<DATE>>), points 1 to 3, on wgpu: `gpu_texture_create_3d` with its smaller copies in every
colour format that is not compressed, `gpu_texture_write_box` for a region, and `GPU_VIEW_3D` with a sampler that repeats along all three
axes. Beside what was asked: reading back, copies, generated levels, and KTX2 and DDS files. The native backends refuse them with
`GPU_ERR_NOT_IMPLEMENTED`. Point 4, writing one from a compute shader, is a line of the roadmap. CPU: `tests/tcyr/texture_3d.tcyr`,
`texture_files.tcyr`. <<CARD>> Hardware: `make test-texture-3d-e2e` on the Cezanne and on NVK. How to use them: `docs/guides/usage.md`,
*3D textures*.
**Filed:** 2026-12-31, from kiran, by reading 4.5.8 (`238ebf3`). The maintainer decided the same day that volumetric clouds get no
library of their own; this is mabda's part.
**Placement:** the texture creation of each backend, and the sampled-texture entries of the bind group layouts.
**Severity:** Low. There is a way around it, below.
**Needed by:** soorat's 2.9.0 (volume rendering and clouds), and with it kiran 2.8.0.

## Summary

A cloud's shape is read from a small texture in space, 32 to 128 texels along each side, many times for each pixel and at places
between the texels. `gpu_texture_create_2d_array` and `gpu_texture_write_layer_level` can hold the same texels as slices. The
shader then reads two slices and mixes them itself, which is twice the reads, and the slices have one level only ("Mipped array /
cube loads" on the roadmap), so distant clouds shimmer or cost more.

## What would do

1. Create a 3D texture, with its smaller copies, in one channel and in four, of 8 bits each.
2. Write a region of it, as `gpu_texture_write_layer_level` does for a slice.
3. Bind it as `texture_3d<f32>`, with a sampler that repeats along all three axes.
4. Later, and only when somebody asks: write to one from a compute shader.

A backend that can't do it says so by an error code, as today.
