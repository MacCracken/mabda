# Request: timestamps in a pass, so that a frame's passes can be timed on the card — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.5.8** (2026-12-30), without a new launcher slot. `gpu_pass_desc_timestamps(pd, ts,
pair)` as asked; `gpu_compute_pass_begin_timestamps(ctx, ts, pair)` for a compute pass (`ts` = 0 begins an untimed one);
`gpu_timestamps_resolve_ctx(ctx, ts)`, which takes no number of pairs: it covers the whole record, since a smaller number
left the pairs past it showing an older frame. A descriptor with timestamps begins its pass on the native backends too,
untimed. ⚠ One statement below does not hold on wgpu-native v29: "a query that no pass wrote resolves to 0". It does not
know which queries were written, Vulkan forbids resolving one that was not, and a pass skipped in a later frame would give
the earlier frame's ticks (in WebGPU too). mabda keeps track and gives 0, 0 for a pass that did not run. CPU:
`tests/tcyr/buffer.tcyr`, `tests/tcyr/target_tier.tcyr`. Hardware: `make test-timestamps-e2e` on the Cezanne (CHANGELOG
4.5.8, Verified). How to use it: `docs/guides/usage.md`, *Timing passes on the card*.
**Filed:** 2026-12-30, from soorat 2.4.0 (`soorat/docs/development/soorat-port-plan.md` §10, ledger row L42).
**Placement:** the @public pass descriptor (`gpu_pass_desc_*`, `src/gpu_target.cyr`) and its wgpu backend
(`_backend_wgpu_render_pass_begin_desc` and `_wgpu_pass_open`, `src/backend_wgpu_target.cyr`); the @public
`gpu_timestamps_*` (`src/gpu_timestamps.cyr`); `gpu_compute_pass_begin` if wanted.
**Severity:** **Low.** Nothing is wrong or missing in a picture. soorat can't say what each part of a frame costs.
**Affects:** mabda 4.5.4 (soorat's pin). The code named here was read at 4.5.7 (`9f6979f`) and is the same.

## Summary

`gpu_timestamps_new` makes the query set, and since 4.5.3 the launcher asks for the feature:
`gpu_timestamps_supported(gpu_ctx_device(ctx))` is 1 on soorat's development machine (a Radeon on RADV). But a program
that keeps to the @public API can neither write a timestamp nor get one out:

1. **No pass writes any.** The pass descriptor has no place for a query set, and `_wgpu_pass_open` leaves the launcher's
   `timestamp_writes` (`WgpuBeginPassArgs` +24) at 0. The launcher already hands that word on to
   `WGPURenderPassDescriptor.timestampWrites`, so nothing is missing below the Cyrius side. `gpu_compute_pass_begin`
   takes no descriptor at all, and its `WGPUComputePassDescriptor` is zeros.
2. **No query can be resolved.** `gpu_timestamps_resolve(ts, encoder, query_count)` wants a `WGPUCommandEncoder`. The
   @public calls hand none out: `gpu_render_pass_begin_desc` makes one for its pass, and `gpu_render_pass_end` submits
   it.

`programs/phase0.cyr` makes the query set and checks its fields, which is as far as one gets today.

## What soorat would do with it

Time each pass of a frame (each shadow map or atlas tile, the depths, the colours, the hair, the bloom) and hand the times
to `profiler_record_pass`, which has been waiting for such numbers since 4.3.0.

soorat 2.4.0 was measured without it, by wall-clock time: 60 frames, then a read of a small target that waits for them
all. That gives a mean for whole frames (3.3 ms and 57 ms, for example) and nothing about their parts. To find which part
of a shader had made a frame 0.4 to 1 ms slower, soorat's shaders were taken apart piece by piece instead, some thirty
variants.

## The request

- **`gpu_pass_desc_timestamps(pd, ts, pair)`**: the pass writes query 2·pair at its beginning and 2·pair + 1 at its end.
  `gpu_pass_desc_reset` takes it away again, as it does the label. Refused with a recorded reason: a null or released
  `ts`, a pair outside 0 .. `gpu_timestamps_max_passes(ts)` − 1. (The descriptor's header has one reserved word, +56; the
  record and the pair need two, or one packed.)
- **A resolve that takes the context**, for instance `gpu_timestamps_resolve_ctx(ctx, ts, pairs)`: an encoder of its own,
  the resolve and the copy that `gpu_timestamps_resolve` makes, and the submit. After it, `gpu_timestamps_read` works as
  it is.
- **The same for a compute pass**, if it is cheap: soorat's particles run in one. Without it the request still helps.
- **On a backend without timestamps** a descriptor that has some should begin its pass all the same, so that a program
  doesn't have to build its frames twice. How it says that there are none is yours to choose; `gpu_timestamps_new`
  refuses there already, which would be enough for soorat.

Two things from WebGPU's rules, in case they help: the two indices of a pass must differ, and a query that no pass wrote
resolves to 0, so a pass that was skipped shows as 0 ticks.

## Close

soorat gets a call that times its passes and fills mabda's profiler with them, checked against the wall clock of a long
frame. Its ledger row L42 closes; there is no stand-in to take out.
