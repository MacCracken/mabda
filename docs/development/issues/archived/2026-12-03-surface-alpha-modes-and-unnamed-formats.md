# MB5's surface configuration: no alpha-mode accessor or choice, and surface formats without a mabda id — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.5.1** (2026-12-03). `GPU_ALPHA_AUTO` .. `_INHERIT`,
`gpu_surface_caps_alpha_mode_count` / `_alpha_mode` / `_has_alpha_mode`, and an alpha mode on
`gpu_surface_configure_of` (AUTO or one the surface lists; `gpu_surface_configure` keeps AUTO).
`MABDA_TEXFMT_RGB10A2` (id 25, RGB10A2Unorm) is a render format, so a surface listing it can be
configured in it. Any other format without an id stays -1. On the Cezanne's Hyprland surface the
only one left is RGBA16Unorm (0x24), which no first-sRGB-else-first rule reaches there, as the
surface lists BGRA8 sRGB first; chew's NVIDIA surface listed two unnamed in 4.3.1's run. CPU: `tests/tcyr/target_tier.tcyr` and
`tests/tcyr/texture.tcyr`. Hardware: the e2e's 4.5.1 section passed on the Cezanne under Hyprland
(`build/logs/surface_wayland_e2e-20261203-214105.log`): alpha modes Opaque then Premultiplied,
a window configured in RGB10A2 read back exactly (CHANGELOG 4.5.1, Verified).
**Filed:** 2026-12-03, from soorat's Cyrius port, M9 part c (`soorat/src/surface.cyr`; `soorat/docs/adr/0002` #86;
ledger row L40).
**Placement:** `src/surface_v3.cyr` (the `gpu_surface_caps_*` accessors, `gpu_surface_configure`) and
`src/backend_wgpu_surface.cyr` (`_wgpu_surface_apply` writes `alphaMode` 0, wgpu's Auto).
**Severity:** **Low** for soorat: the two choices agree with Rust's on the surfaces seen so far.
**Affects:** mabda 4.5.0 (`506c2cf`).

## Summary

soorat's Rust 1.2.0 `Window::new_with_gpu` configures what the surface lists:
- **The alpha mode:** `surface_caps.alpha_modes.first()`, and Err(SurfaceConfig("no supported alpha modes")) when there
  is none.
- **The format:** the first sRGB format the surface lists, else its first.

mabda 4.5.0 can't express either exactly:
- **Alpha modes.** The capabilities record holds them (count at +128, up to 8 at +136), but there is no accessor, and
  `gpu_surface_configure` takes no alpha mode: it always configures wgpu's Auto. Auto is Opaque when the surface offers
  it, which wgpu's Vulkan backend lists first, so the two agree there. On a surface without Opaque they can differ:
  Rust takes the first listed mode, Auto takes Inherit.
- **Formats without an id.** `gpu_surface_caps_format(c, i)` is −1 for a WGPUTextureFormat mabda has no id for, so a
  consumer can't configure it. Wayland surfaces commonly list `RGB10A2Unorm` (A2B10G10R10 on Vulkan), which mabda
  doesn't name. Rust's rule takes it when it is listed first and the surface lists no sRGB format.

## The request

- `gpu_surface_caps_alpha_mode_count(c)` and `gpu_surface_caps_alpha_mode(c, i)` (WebGPU's WGPUCompositeAlphaMode
  numbers, or GPU_ALPHA_* constants), as the format and present-mode accessors;
- an alpha mode for the configuration: an argument, or a `gpu_surface_configure_ex` taking one, with Auto (0) as
  today's default;
- ids for the formats surfaces list that mabda lacks, `RGB10A2Unorm` first.

## Meanwhile

soorat reads the alpha-mode count at +128, by `GPU_SURFACE_CAPS_SIZE`'s documented layout, to keep Rust's "no supported
alpha modes" check, and configures with mabda's Auto. It skips the formats mabda can't name when it picks one.
`UPSTREAM(L40)` marks both in `src/surface.cyr`, and `tests/surface.tcyr` checks the skip.

## Close

soorat's `_sr_surface_alpha_count` calls the accessor, its window configures the first listed alpha mode, and a
surface listing `RGB10A2Unorm` first with no sRGB format configures it.
