# MB5's Wayland surface belongs to the context: one window per GpuContext, and an unconfigured surface can't be released — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.5.1** (2026-12-03), as requested, additively: the context's
surface calls are unchanged. `gpu_surface_wayland_new(ctx, wl_display, wl_surface)` makes a
surface record that owns its WGPUSurface, any number per context;
`gpu_surface_capabilities_of(ctx, surface, caps)` and `gpu_surface_configure_of(ctx, surface, w,
h, fmt, present_mode, alpha_mode)` take it; `gpu_surface_release` frees it configured or not and
leaves the context's surface alone (the wgpu backend now clears the context's handle only when it
releases the context's own surface). CPU: `tests/tcyr/target_tier.tcyr`'s
`test_wgpu_window_surfaces`. Hardware: the e2e's 4.5.1 section passed on the Cezanne under
Hyprland (`build/logs/surface_wayland_e2e-20261203-214105.log`): two window surfaces beside the
context's on one context, released with the context's still presenting (CHANGELOG 4.5.1,
Verified).
**Filed:** 2026-12-03, from soorat's Cyrius port, M9 part c (`soorat/src/surface.cyr`; `soorat/docs/adr/0002` #86;
ledger row L39).
**Placement:** `src/surface_v3.cyr` (`gpu_surface_create_wayland`, `gpu_surface_capabilities`,
`gpu_surface_configure`, `gpu_surface_release`) and `src/backend_wgpu_surface.cyr`. `_backend_wgpu_surface_create_wayland`
keeps the WGPUSurface in the context (`gpu_ctx_set_wgpu_surface_handle`, +96) and refuses a second one;
`_wgpu_surface_caps` and `_backend_wgpu_surface_configure_ex` read it from there.
**Severity:** **Low** for soorat: a single window works. Rust 1.2.0's multi-window use and the cleanup of a failed
configuration don't.
**Affects:** mabda 4.5.0 (`506c2cf`).

## Summary

soorat's Rust 1.2.0 `Window::new_with_gpu(gpu, window, config)` documents a multi-window setup: "The GpuContext is
shared across windows; each window owns its own surface." mabda 4.5.0 keeps a context's one Wayland surface on the
context itself:
- **One window per context.** A second `gpu_surface_create_wayland` on a context is refused ("the context already has
  one"). Two windows need two contexts, and so two devices, where wgpu shares one device across surfaces.
- **A surface that fails to configure can't be released.** `gpu_surface_release(ctx, surface)` needs a configured
  surface record, and returns early for 0. When `gpu_surface_capabilities` or `gpu_surface_configure` fails after
  `gpu_surface_create_wayland` succeeded, the WGPUSurface stays on the context: it leaks, and the context refuses the
  next `gpu_surface_create_wayland`. A caller can clear the context's handle with `gpu_ctx_set_wgpu_surface_handle(ctx,
  0)`, but the WGPUSurface then leaks with nothing to release it.

## The request

A surface object of its own, as wgpu's:
- `gpu_surface_create_wayland(ctx, wl_display, wl_surface)` returns a surface handle (or 0, the reason recorded), any
  number per context;
- `gpu_surface_capabilities(ctx, surface, caps)` and `gpu_surface_configure(ctx, surface, w, h, fmt, mode)` take it;
- `gpu_surface_release(ctx, surface)` releases it whether or not it was configured.

The present one-surface calls could stay as the context's default surface, so MB5's existing consumers don't change.

## Meanwhile

soorat's `SrWindow_new_with_gpu` is one window per context: a second window on a context is Err(SurfaceConfig), as
mabda refuses it. It checks the size before the surface is made, so only a refusal of the capabilities or the
configuration (or memory running out before the record is allocated) leaves a surface on the context.
`UPSTREAM(L39)` marks it in `src/surface.cyr`, and `tests/surface.tcyr` checks the refusal.

## Close

soorat's `SrWindow_new_with_gpu` makes its own surface on a shared context and releases it on every failure; its test
opens two windows on one context.
