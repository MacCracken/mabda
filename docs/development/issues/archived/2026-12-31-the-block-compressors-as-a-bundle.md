# Request: the block compressors as a bundle of their own — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.6.0** (2027-01-01): `[lib.blocks]`, `dist/mabda-blocks.cyr`, 158 KB, an asset of the release. The
three open points: the kept memory is a module of its own (`src/kept.cyr`) and `gpu_caps_supports_format` stands elsewhere, so no name
is without a definition; `make dist` writes its `.deps`; and a program takes one of the two bundles. `docs/stdlib-integration.md`, *Only the block
compressors*, says what to write when two libraries want different ones; each of its sentences was tried. `make check-bundles` (CI) compiles it
alone, for Linux and for Windows, without a warning.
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
