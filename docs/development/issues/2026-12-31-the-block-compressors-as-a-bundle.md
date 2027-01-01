# Request: the block compressors as a bundle of their own

**Status:** open. For a later release (the maintainer, 2026-12-31); nothing waits for it.
**Filed:** 2026-12-31, from hada 0.7.0 (`hada/docs/development/plan.md` §5, T2).
**Placement:** a profile in `cyrius.cyml`, as `[lib.wlclient]` is one.
**Severity:** **Low.** Everything works. It is about size.
**Affects:** mabda 4.5.0 to 4.5.8. Tried at 4.5.8 (`238ebf3`) with cyrius 6.8.7, on anshan.

## Summary

BC1, BC3, BC4, BC5 and BC7 are compressed on the CPU. Who needs only that, as hada does, still takes `dist/mabda.cyr`:
2,707 KB of source, of which 163 KB are for it. A game that includes hada pays for it out of the 24 MiB of source that a
program may have. A build for Windows also warns of calls for the graphics card that don't exist there.

## The request

```toml
[lib.blocks]
modules = [
    "src/error.cyr",
    "src/resource.cyr",
    "src/wgpu_types.cyr",
    "src/texture_format.cyr",
    "src/texture_bcn.cyr",
    "src/texture_bc7.cyr",
]
```

Tried: a program with this bundle alone compresses as with the whole one, and builds for Windows without those warnings.

## What is left

- **Three names have no definition in it**: `gpu_buffer_release`, `gpu_texture_release` and
  `gpu_caps_texture_compression`. Functions of `resource.cyr` and `texture_format.cyr` call them that nobody reaches here,
  and the compiler warns.
- **`cyrius distlib blocks` writes the bundle, but no `.deps`.** Its check puts `lib/mabda.cyr` of the standard library
  beside it, which has the same functions, and says "duplicate fn" and that it doesn't compile.
- **A program with both bundles** would have these functions twice: a game with soorat, which takes the whole of mabda, and
  hada. That needs an answer before hada can change over.
