# No 3D textures

**Status:** open, a request for later. Nothing is wrong: 4.5.3's CHANGELOG entry says that mabda has none, and files with one are refused.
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
