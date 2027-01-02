# Request: write a part of a texture — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.6.0** (<<DATE>>): `gpu_texture_write_rect(ctx, tex, layer, level, x, y, w, h, src, n)`, as proposed, on all three
backends, and `gpu_texture_write_box` for several layers, faces or slices at once. Compressed formats go by whole blocks. <<CARD>> Native AMD refuses
a part of a compressed texture that is sampled, as the filing allows; its whole layers go. CPU: `tests/tcyr/target_tier.tcyr`, `native.tcyr`,
`nvidia.tcyr`, each part against a model of all memory. <<CARD>> Hardware: `make test-target-tier-e2e`, `make test-wgpu-array-mips-e2e`,
`make test-native-texture-rect-e2e` and `make test-nvidia-texture-e2e`. How to use it: `docs/guides/usage.md`, *Writing a part of a texture*.
**Filed:** 2027-01-01, from soorat 2.6.0 (`soorat/docs/adr/0002`, row 108).
**Placement:** beside `gpu_texture_write_layer_level` (`src/texture.cyr:460`), and `_wgpu_tex_write_sub`
(`src/backend_wgpu.cyr:779`).
**Severity:** **Low.** There is a way around it on wgpu, below.
**Affects:** mabda 4.5.8 (read at `f8e6166`). The code is the same as in 4.5.4, soorat's pin.

## Summary

Some pictures change a little at a time while they are seen: the weights of a ground that somebody paints in an editor,
snow that is trodden down, an atlas of letters that gets a new one. Each of mabda's writes takes a whole level, and any
other number of bytes is `GPU_ERR_BUFFER`. So a brush of 32 x 32 texels on a picture of 1024 x 1024 sends 4 MB in place of
4 KB.

## The way around

`SrTexture_write_rect` in soorat makes a texture as large as the part, writes it, copies it to its place with
`gpu_texture_copy_rect` and releases it. That is right on wgpu, but makes a texture and submits once for every stroke. It
can't work on the native backends, which have no copies. What it costs was not measured.

## The request

`gpu_texture_write_rect(ctx, tex, layer, level, x, y, w, h, src, n)`, or the same as a small record if that is too many
arguments. `n` is the tight size of the part. Refused: a part that isn't inside of the level, another `n`, and for the
formats in blocks a corner or a size that isn't on whole blocks.

On wgpu the call below does it already: `_wgpu_tex_write_sub` fills the origin's x and y (`info` +12 and +16) with 0 and the
extent with the level's size. Native AMD stores plain formats row by row, so a part is a shorter piece of each row; its
formats in blocks could be refused at first.

## Close

Done when a part in the middle, one at each edge and a whole level are written and every other texel reads back as it was,
on each backend that takes it. soorat then drops the texture that it makes for a moment.
