# Request: public accessors for a texture's or render target's size and format — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.5.2** (2026-12-07): `gpu_texture_width(ctx, t)`,
`gpu_texture_height(ctx, t)` and `gpu_texture_format(ctx, t)`, on every handle this filing lists
(and a wgpu surface frame), on all three backends; a view's size is its base level's. One
difference from the request: they take the context, as every texture call does, since a handle is
its backend's record and the three lay it out differently (backend slot 656, `texture_info`; the
native render-target records grew 40 → 48 bytes to carry a format at their texture's offset). A
null or released handle gives 0 / -1. CPU: `tests/tcyr/target_tier.tcyr`
(`test_texture_info_wgpu`, `test_texture_info_native`). Hardware: wgpu
(`build/logs/m452-test-gpu-20261207-002209.log`) and native AMD
(`build/logs/m452-native-20261207-002229.log`) on the Cezanne; NVIDIA CPU-tested only.
**Filed:** 2026-12-03, from soorat's Cyrius port, M8 part d (`soorat/docs/development/port-parity.md` §9.4; ledger
row L31).
**Placement:** the @public texture and render-target API (`gpu_texture_*`, `gpu_render_target_*`), over the wgpu
record's width (+24), height (+28) and format fields that `_wgpu_tex_width` and its siblings read today.
**Severity:** **Low.** soorat's caller passes the size it created the target with.
**Affects:** mabda 4.5.0 (`506c2cf`).

## Summary

`gpu_render_target_create(ctx, w, h, fmt, samples)` and `gpu_texture_create_*` return an opaque handle, and nothing in
the @public API reads its width, height or format back: the record holds them, but only the `@internal` wgpu layer
reads them (`_wgpu_tex_width`, `_wgpu_tex_height`, `_wgpu_tex_fmt`). The older `render_target_*` accessors read the
`rtb_build` record, a different layout.

soorat 1.2.0's `capture_render_target(target, device, queue, format)` reads the target's `width` and `height` to size
its readback and the encoded image. On mabda's @public API soorat can't, so its `sr_capture_render_target` takes the
size from the caller, an argument Rust's signature doesn't have, and a wrong size is caught only by the readback's
length check.

## The request

`gpu_texture_width(tex)`, `gpu_texture_height(tex)` and `gpu_texture_format(tex)` (MABDA_TEXFMT_*), valid on any
handle `gpu_texture_create_*`, `gpu_texture_create_cube`, `gpu_texture_view_create` or `gpu_render_target_create`
returns, on every backend. A view's size would be its base level's.

## Close

soorat's `sr_capture_render_target` drops its size arguments, and its stand-in note (`UPSTREAM(L31)` in
`src/screenshot.cyr`) comes out.
