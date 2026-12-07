# Builders, descriptors and records come from the bump heap and are never freed — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.5.2** (2026-12-07), all three requests:
1. the WGPUBufferDescriptor is on the stack (and so are the shader-module source and descriptor and
   `gpu_render_pipeline_create`'s descriptor, which leaked the same way);
2. `gpu_bind_group_layout_free`, `gpu_bind_group_free`, `gpu_pipeline_desc_free` and
   `gpu_pass_desc_free` (and `gpu_compute_desc_free`, `gpu_surface_caps_free`) give a builder back.
   Builders are not freed by their create, since the API lets one be reused after it; the comments
   say to free one once no more are made from it;
3. texture, target and view records, the extra pass records (render and compute), pipeline records
   and window-surface records come from record pools (`src/resource.cyr`) and go back on release /
   at the pass's end. A record is reused only after 16 others wait, so a second release still sees
   zeros.

Not covered: the v2 API's allocating descriptor builders and `surface_state_new`'s records, a path
that leaves the tree at v5.1. CPU: `tests/tcyr/render_tier.tcyr` (`test_builders_freed`,
`test_record_pool`), `tests/tcyr/target_tier.tcyr` (the pooled-record tests). Hardware
(`build/logs/m452-test-gpu-20261207-002209.log`): 1000 iterations of builders, targets, views,
buffers, modules, pipelines and nested passes grew the Cyrius heap 0 bytes once the pools were warm.
**Filed:** 2026-12-04, from soorat's 2.0.1 audit (`soorat/docs/audit/2026-12-04-2.0.1-audit.md`, M2 and M3; ledger
row L41).
**Placement:** `src/wgpu_descriptors.cyr`, `src/gpu_bind.cyr`, `src/gpu_pipeline.cyr`, `src/gpu_target.cyr`,
`src/backend_wgpu.cyr`, `src/backend_wgpu_target.cyr`.
**Severity:** **Medium**: memory that grows with every frame a long-running application draws, with no way for the
application to give it back.
**Affects:** mabda 4.5.1 (`90f4ad3`).

## Summary

Five allocations in the public API's wgpu path come from the stdlib's global `alloc`, which never frees, and mabda
keeps no pointer to free them later. Each is small, but each happens once per call, so an application that creates
GPU objects while it runs (a frame, a resize, a texture load) grows without bound:

| Allocation | Where | Bytes | Per |
|---|---|---|---|
| the WGPUBufferDescriptor | `wgpu_buffer_descriptor` (`src/wgpu_descriptors.cyr:168`), from `_backend_wgpu_buffer_create` | 48 | `gpu_buffer_create` |
| the bind group builder | `gpu_bind_group_new` (`src/gpu_bind.cyr:189`) | 656 | bind group |
| the bind group layout builder | `gpu_bind_group_layout_new` (`src/gpu_bind.cyr:53`) | 776 | layout |
| the pipeline descriptor | `gpu_pipeline_desc_new` (`src/gpu_pipeline.cyr:73`) | 4,112 | render pipeline |
| the pass descriptor | `gpu_pass_desc_new` (`src/gpu_target.cyr:143`) | 576 | descriptor |
| the texture record | `_wgpu_tex_new` (`src/backend_wgpu.cyr:430`); `_wgpu_tex_release` clears it and keeps it | 80 | texture, render target or view |
| a second open pass's record | `_wgpu_pass_open` (`src/backend_wgpu_target.cyr:151`), when the context's own pass slot is busy | 48 | nested pass |

The builders and descriptors are documented as builders (`gpu_bind_group_create` reads `g` and returns), so a caller
can't tell that `g` outlives the call, and there is no `gpu_*_free` to release one.

## What soorat measured

- soorat 2.0.0's sprite `draw` made a vertex and an index buffer per call: 96 bytes a draw, so a few draws a frame at
  60 frames a second leaked about 70 MB an hour. soorat 2.0.1 keeps those buffers between draws (its own
  mitigation), but `draw_into_pass` still makes one per call (its caller's pass may hold another draw before it is
  submitted), as does the line pipeline's.
- A bind group costs 656 bytes, so an application that rebuilds its post-processing input group per frame (a swapped
  HDR target) leaks 39 KB a second at 60 frames a second; a mesh pipeline about 8.4 KB (its layouts and descriptor);
  each texture load or resize 80 bytes a texture.

## The request

1. Free (or stack-allocate) the WGPUBufferDescriptor once `wgpuDeviceCreateBuffer` returns; wgpu copies it.
2. Free the bind group, layout and pipeline builders when their `_create` returns (they are read once), or add
   `gpu_bind_group_free`, `gpu_bind_group_layout_free`, `gpu_pipeline_desc_free` and `gpu_pass_desc_free` for the
   caller to call, and say which in the API's comments.
3. Allocate texture records and nested pass records from a freeing allocator (the stdlib's freelist) and free them on
   release and on pass end.

soorat has no stand-in to remove: it calls the public API as documented, and will drop its notes (ledger L41) when a
mabda release frees these.
