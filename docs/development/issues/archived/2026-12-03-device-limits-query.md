# The wgpu route has no way to read the device's limits — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.5.2** (2026-12-07), with a launcher slot (the maintainer's call):
slot 83 is `wgpuDeviceGetLimits` (`FN_COUNT` 83 → 84), wrapped by `wgpu_device_get_limits`, and
`gpu_caps_from_device(ctx, caps)` fills a GpuCapabilities' limit fields from the device, read with
the existing accessors (`gpu_caps_max_texture_2d`, `gpu_caps_max_compute_wgs_dim` for
`validate_dispatch`'s bound, the workgroup sizes, binding and buffer sizes). An 83-slot launcher
keeps working; only this call returns `GPU_ERR_FFI_SYMBOL` there. The native backends answer
`GPU_ERR_NOT_IMPLEMENTED`. mabda's own texture creates still refuse a side past
`MABDA_MAX_TEXTURE_DIM_2D` (8192), so the bound to validate against is the smaller of the two. CPU:
`tests/tcyr/launcher.tcyr` (`test_slot83_device_limits`, `test_device_limits_backend`). Hardware
(`build/logs/m452-test-gpu-20261207-002209.log`): on the Cezanne the device reports 8192 where its
adapter offers 16384, as this filing predicted (CHANGELOG 4.5.2, Verified).
**Filed:** 2026-12-03, from soorat's Cyrius port, M6 part a (`soorat/docs/development/port-parity.md` §7.2; ledger
row L28).
**Placement:** the launcher's function table (`deps/wgpu_main.c`) and its `wgpu_*` wrapper in `src/wgpu_ffi.cyr`.
**Severity:** **Low** for soorat today; it becomes a wrong answer the day a device has other limits.
**Affects:** mabda 4.5.0 (`506c2cf`).

## Summary

The function table carries `wgpuAdapterGetLimits` (slot 37, `wgpu_adapter_get_limits`) but not
`wgpuDeviceGetLimits`, so a consumer can read what the adapter could offer but not what its device was given.

soorat 1.2.0's `Texture::from_rgba*` checks a texture's size against the **device's** `max_texture_dimension_2d`
(`validate_dimensions(width, height, &device.limits())`), so an oversized image returns an error instead of
tripping wgpu's validation. In the Cyrius port, soorat checks against `MABDA_MAX_TEXTURE_DIM_2D` (8192) instead, and
that is right only because `preinit_gpu` requests the device without `requiredLimits`, so it gets WebGPU's default
limits, whose `maxTextureDimension2D` is 8192. The adapter's limit is no substitute: on the Cezanne (RADV) it is
16384, so a 16384-wide texture would pass the check and then fail validation.

If the launcher ever requests the adapter's limits (or lets the application choose), every consumer that hard-codes
8192 silently refuses textures the device accepts, and nothing tells them.

## The request

A `wgpu_device_get_limits(device, lim)` wrapper over `wgpuDeviceGetLimits`, filling the same `WGPULimits` layout the
adapter query fills, and ideally a `gpu_caps`-style accessor for the device's `max_texture_dimension_2d` (and the
compute workgroup limit `validate_dispatch` takes). soorat's stand-in (`src/texture.cyr`, marked `UPSTREAM(L28)`)
switches to it when it ships.
