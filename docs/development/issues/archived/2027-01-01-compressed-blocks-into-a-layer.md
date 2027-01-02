# Request: a loaded picture in blocks (BC) into one layer of a texture — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.6.0** (<<DATE>>), both ways. `gpu_texture_load_ktx2_into(ctx, tex, layer, bytes, len)`, as proposed, and
`gpu_texture_load_dds_into`, on all three backends; `gpu_ktx2_info` and `gpu_dds_info` read a file's size, format and levels. And
`gpu_texture_copy_rect` takes whole blocks on wgpu. A file that does not fit writes nothing. CPU: `tests/tcyr/texture_files.tcyr` (a BC7 file with all
levels into layer 1, and damage in the last level alone). <<CARD>> Hardware: `make test-compressed-texture-e2e` on the Cezanne and on NVK,
`make test-native-ktx2-sc-load-e2e`, `make test-native-bc-array-e2e` and `make test-nvidia-texture-e2e`. How to use it: `docs/guides/usage.md`,
*Texture files, and a file into a layer*.
**Filed:** 2027-01-01, from soorat 2.6.0 (`soorat/docs/adr/0002`, row 108).
**Placement:** `_backend_wgpu_texture_copy` (the refusal is at `src/backend_wgpu_target.cyr:511`), or the KTX2 loader
(`gpu_texture_load_ktx2_result`, `src/asset_load.cyr:909`).
**Severity:** **Low.** There is a way around it, below.
**Affects:** mabda 4.5.8 (read at `f8e6166`). The code is the same as in 4.5.4, soorat's pin.

## Summary

A material's pictures come as one KTX2 file each, and several of them are to be the layers of one texture. mabda loads
such a file, but only into a texture of its own, and blocks can't be copied from there into a layer.

Blocks that a program has in memory can be written into a layer: `gpu_texture_write_layer_level` takes them. So what is
missing is only the way from a file to a layer.

## The way around

soorat reads the KTX2 files itself (`_sr_tl_file` in its `src/layers.cyr`): the header, where each level lies and how long
it is, and the check for BC1 texels that read as holes (`_bc1_rgb_differs` here). That is a second reader of files from
outside, which has to be as careful as mabda's, and reviews found three faults in it before its release. It also refuses
files packed with Zstandard or zlib, which mabda's loader takes once it has been given a decoder.

## The request

Either of the two would do. The first fits better, as it needs no second texture:

1. **The loader with a place to go:** `gpu_texture_load_ktx2_into(ctx, tex, layer, bytes, len)`. It reads the file as today
   and writes its levels into `layer` of `tex`. Refused, with the reason: a file with another size, format or number of
   levels than `tex` has, one with layers or faces of its own, a layer outside of `tex`. To make `tex`, a program has to
   know the file's size, format and number of levels first, so a call that only reads those is part of it.
2. **Copies of blocks** in `gpu_texture_copy_rect`, for the same format or its sRGB twin. Corner and size have to lie on
   whole blocks. As with the writes since 4.5.3, a level whose sides aren't multiples of a block counts in whole blocks,
   so the checks against the texture's edge have to allow for that (a level of 2 x 2 texels is one block of 4 x 4).

## Close

Done when a BC7 file with all its levels ends up in the second layer of a texture, every level right, the other layers
untouched, and a file that doesn't fit is refused and changes nothing. soorat then drops its own reader, and takes packed
files too.
