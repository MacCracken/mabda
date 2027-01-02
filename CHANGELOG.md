# Changelog

All notable changes to this project are documented here.

The format is based on [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning 2.0.0](https://semver.org/spec/v2.0.0.html).

Change categories in use: **Added**, **Changed**, **Deprecated**,
**Removed**, **Fixed**, **Security** (Keep a Changelog standard) plus
**Breaking** when a change is incompatible at the public-API level
(always accompanied by a migration note), **Unblocked** for
toolchain-side items that became viable mid-cycle, **Metrics** for
numeric deltas (module count, assertions, bundle size), and **Next**
for the immediate forward pointer.

## [4.6.0] — 2027-01-01

**Every issue that was filed is closed, nine of them.** On wgpu there are arrays with smaller copies, 3D textures, copies of
compressed blocks, and a stencil. On all three backends a program can write a part of a texture, and load a file into one layer
of a texture that exists. The native compilers take GLSL as glslang writes it, with shared memory and barriers. BC7 has two
quicker efforts, any number of threads may compress, and the compressors are a small bundle of their own. And the notices that
mabda owes to others are in the files.

**No program has to change.** 24 public functions are new. None is gone, and none takes other arguments. The launcher still has 84
slots: take the new `deps/wgpu_main.c` only for the two things named under *Changed*. The pin moves to cyrius 6.8.8; the bundle still
needs cyrius 6.7.19 or later. `docs/guides/usage.md` has two new chapters, *Textures* and *Marking pixels with a stencil*, and
`docs/guides/native-migration.md` one on GLSL.

### Added

**Textures**
- **Arrays with smaller copies** (soorat): `gpu_texture_create_2d_array_mipped(ctx, width, height, fmt, layers, mip_count)`, in every
  format; a `mip_count` of 0 is the full chain. On wgpu. Native AMD takes one level and refuses more, native NVIDIA has no arrays.
- **A part of a texture** (soorat): `gpu_texture_write_rect(ctx, tex, layer, level, x, y, w, h, src, n)` writes a rectangle and leaves
  every other texel as it is. `gpu_texture_write_box` does it in several layers, faces or slices at once. Compressed formats go by whole
  blocks, or blocks up to the level's edge. On wgpu every texture but a depth one; on native AMD every texture and
  target; on native NVIDIA its RGBA8 textures and targets. The smaller copies are not made again.
- **3D textures on wgpu** (kiran): `gpu_texture_create_3d(ctx, width, height, depth, fmt, mip_count)`, sides of 1 to 2,048 texels
  (`MABDA_MAX_TEXTURE_DIM_3D`), in every colour format that is not compressed. They bind as `texture_3d<f32>`, and `GPU_ADDRESS_REPEAT`
  repeats along all three axes. Writes, reads, copies, `gpu_texture_generate_mipmaps`, `gpu_texture_view_create` with `GPU_VIEW_3D`, and
  KTX2 and DDS files take them. Where a call takes a layer, it is the slice. A render pass cannot draw into one, a compute shader cannot
  write to one, and the native backends have none. `mip_level_count_3d` counts their levels.
- **A file into one layer of a texture that exists** (soorat): `gpu_texture_load_ktx2_into(ctx, tex, layer, bytes, len)` and
  `gpu_texture_load_dds_into`: a layer of an array, a face of a cube, a 2D texture or a render target, on all three backends. A file that
  does not fit or is damaged changes nothing, and says why.
- **What a file holds, without loading it**: `gpu_ktx2_info` and `gpu_dds_info` fill a `GPU_TEXFILE_*` record (size, format, levels,
  layers, faces, packing, slices). They need no context.
- **Copies of compressed blocks** (soorat): `gpu_texture_copy` and `gpu_texture_copy_rect` take compressed formats on wgpu, in whole
  blocks. A block that a level's edge cuts goes only to the same edge of the other level.
- `gpu_texture_levels`, `gpu_texture_layers` and `gpu_texture_depth` `(ctx, t)`, on every backend, for textures, targets, views and
  surface frames.

**A stencil in depth buffers, on wgpu** (soorat)
- Two formats: `MABDA_TEXFMT_DEPTH24PLUS_STENCIL8` on every device, and `MABDA_TEXFMT_DEPTH32F_STENCIL8` where the device has the
  feature. `gpu_ctx_supports_depth_format(ctx, fmt)` answers for a context, `mabda_texfmt_has_stencil(fmt)` for a format.
- Pipelines: `gpu_pipeline_desc_stencil`, `_stencil_back` and `_stencil_masks`, with the operations `GPU_STENCIL_KEEP` to
  `GPU_STENCIL_DECREMENT_WRAP`. Passes: `gpu_pass_desc_stencil`, `_stencil_store` and `_stencil_read_only`. A pass that says nothing of the
  stencil leaves it read-only.
- Views: `gpu_texture_view_depth_only(ctx, tex)` for a shader that reads the depths, and `gpu_texture_view_create_aspect` with
  `GPU_ASPECT_ALL`, `_STENCIL_ONLY` or `_DEPTH_ONLY`. A stencil reads back through its view, one byte a texel. WebGPU gives no 24-bit
  depths back.
- The number that a texel's stencil is compared with: `gpu_render_pass_set_stencil_reference(ctx, pass, reference)`. It is 0 when a pass
  begins.
- The native backends have no depth and no stencil. Native AMD refuses to store the two formats, for it would keep the depth alone.

**The native SPIR-V compilers, AMD and NVIDIA**
- **GLSL straight from glslang compiles.** Every local variable of a GLSL kernel is a `Function` variable, and both compilers refused the
  first one. Private and Function variables of up to 64 scalars live in registers now: numbers, bools, vectors, matrices, arrays, structs.
  Still run `spirv-opt -O --compact-ids`: the code gets smaller, and a module may have at most 256 ids.
- **Workgroup memory and barriers**: `shared` variables of up to 32,768 bytes in all, `barrier()`, `memoryBarrierShared()` and the others.
- **Control flow**: `break` and `continue` at any depth, early returns, loops of one turn, an `if` with an else side alone, blocks in any
  order that SPIR-V allows, and the `switch` with a default alone that glslang wraps around a function with early returns. Bools in
  `OpPhi`, `&&`, `||`, `!`, `==` and `!=`.
- **Vectors**: conversions, compares, `OpSelect`, divisions and GLSL's math part by part, `OpPhi`, `OpCompositeInsert`, `OpVectorShuffle`,
  `OpAny`, `OpAll`, `OpDot`, `OpVectorTimesScalar`. Also `OpBitcast`, `OpNot`, negations, `OpShiftRightArithmetic`, `OpConstantNull`,
  `OpUndef`, and `uint(double)` on both cards and `double(uint)` on NVIDIA.
- **Buffers of any layout**: arrays of structs, members anywhere, nested arrays, `std140`, both matrix layouts, chains on chains. Whole
  structs, arrays and matrices are loaded, stored, put together and taken apart.
- `gl_LocalInvocationIndex`, and the other builtins read component by component.
- `make check-spirv-sim`, in `make test-all` and CI, runs both compilers' programs on two simulated cards: 167 kernels, random ones, and
  random GLSL. It needs LLVM's `llvm-mc`, SPIRV-Tools and glslang, and names what it skips without one.

**The block compressors** (hada)
- **A bundle of their own**, `dist/mabda-blocks.cyr`: BC1, BC3, BC4, BC5 and BC7 on the CPU, 158 KB of source where `dist/mabda.cyr` has
  3 MB. It builds for Windows without a warning. A program takes this one or the whole, never both;
  `docs/stdlib-integration.md` says what to write when two libraries want different ones.
- **BC7 with less than the whole search**: `mabda_bc7_encode_effort(.., effort)` with `MABDA_BC7_ALL` (the blocks of `mabda_bc7_encode`),
  `MABDA_BC7_FEW` (about a tenth of the time) or `MABDA_BC7_ONE` (a seventeenth). `mabda_bc7_encode` writes the same bytes as before.
- **Any number of threads may compress at the same time**, the first call included. Whole rows of blocks can be shared out, and the
  blocks are those of one call.

### Changed
- **The new `deps/wgpu_main.c` is needed for two things**: `MABDA_TEXFMT_DEPTH32F_STENCIL8`, whose feature it asks for, and
  `gpu_render_pass_set_stencil_reference`. An older launcher refuses that call (`GPU_ERR_FFI_SYMBOL`) and takes all the others.
- **On native AMD the numbers -16 to -1 and 1/(2*pi) need no word of their own in the machine code.** A loop that multiplies by -3 and
  takes 7 away needs 13.9 % less time on the Cezanne. Kernels with such a number get other code than from 4.5.8, with the same results.
  `GFX9_OPT_INLINE` 0 takes it back.
- Every other kernel keeps the machine code of 4.5.8, but for four rare shapes: a compare of two constants, blocks in an order of their own, a
  uniform branch into the middle of a divergent region, and on NVIDIA one component of a constant `dvec2`.
- Two more changes of the code were measured, made no difference that the bench can show, and are off: on AMD a use that waits for its own load and not
  for all (`GFX9_OPT_COUNTED_WAITS`), and on both cards the constant part of an address in the load or store (`LOWER_OPT_OFFSET`).
- Compiling a kernel takes about a fifth longer, 55 µs in place of 46 for both cards together (see *Metrics*).
- **Refused shaders have clearer codes**: a push-constant block (41) and any block but the first of an array of blocks (42), which were
  "malformed access chain"; more than 64 scalars in a variable or a whole value (43); more than 32,768 bytes of Workgroup memory (44).
  `LOWER_ERR_ARRAY_STRIDE`, `LOWER_ERR_MEMBER_OFFSET` and `GISEL_ERR_RETURN_IN_SELECTION` stay as names, and nothing returns them.
- On wgpu a refused texture write, and a refused step of a mip generation, leaves its reason in `gpu_last_error_message`. The codes are
  the same. A null context or a negative number does so on every backend.
- `MABDA_TEXFMT_COUNT` is 30 (28). Inside mabda the backend table has 704 bytes (672), and a context's wgpu scratch 9,408 (9,336).
- The pin is cyrius 6.8.8 (from 6.8.7); `cyrius.lock` has the same 53 files. Nothing in `src/` had to change for it. Every suite gives the
  same counts with `CYRIUS_RELEASE=1`, so a program can take mabda into an optimized build.
- `dist/mabda.cyr` names four more leaves of the standard library (`alloc`, `string`, `fnptr`, `atomic`), which it always brought by way of
  others. `make dist` runs `cyrius distlib` with `--no-default-features`, and CI compares all of `dist/`, the `.deps` lists too.
- The memory that mabda keeps for the life of the process is a module of its own, `src/kept.cyr`, and `gpu_caps_supports_format`
  stands in `src/capabilities.cyr`. So the small bundle needs neither `resource.cyr` nor `capabilities.cyr`.
- Private names that a program may have called without being asked to: `_bc7_best`, `_bc7_best_cfg` and `_bc7_polishing` are gone, and
  `_bc7_cand`, `_bc7_fit`, `_bc7_encode_mode_v` and `_bc7_encode_block_v` take other arguments. `mabda_bc7_encode_effort` is the public way.

### Fixed
- **Three notices were missing** (the first found by zugot). Whoever passes a program with mabda on has to carry them too.
  - DirectXTex's (MIT), for the tables of BC7: at the tables in `src/texture_bc7.cyr`, and in `LICENSE-DIRECTXTEX`.
  - Mesa's (MIT), for a few tables and rules of the native backends: at each of them, in five files of `src/`, and in `LICENSE-MESA`.
  - LLVM's (Apache 2.0 with its exceptions), for three sequences of the native compilers, two divisions and the square root of an f64:
    at the code in `src/spirv_lower.cyr`, and in `LICENSE-LLVM`.

  The three files are assets of the release. Every bundle holds the notices of what it holds.
- **`dist/mabda-wlclient.cyr` did not compile on its own** (since 4.5.1): its list of stdlib leaves was empty. `make check-bundles` now
  compiles every bundle alone.
- On aarch64 and riscv64 a second thread could see that the compressors' tables are ready before it saw their values. The state of a
  BC7 block was in globals, so threads spoiled each other's blocks.
- A DDS file with a 3D texture that is cut inside of its DX10 header (128 to 147 bytes) is refused as damaged, `GPU_ERR_CONTAINER_PARSE`,
  like every other file that is cut short. It was `GPU_ERR_FORMAT_UNSUPPORTED`.
- On native AMD one component of a constant `dvec2` can be stored (it was `CMP_ERR_FLAT_NONVGPR`), and a VOP3 instruction can take two
  literals (`CMP_ERR_VOP3_LITERAL`). A kernel that is one register too large says so (`RA_ERR_VGPR_OVERFLOW`).
- An operand that no instruction has made is refused as that (`MIR_ERR_UNSUPPORTED_OP`), not with a code of the encoder. 1,024 `OpPhi` copies
  fit on one edge (64 before), and debug lines and imports have no limit of their own.

### Not in it
- **In the native compilers**: modules of more than 256 ids, function calls that `spirv-opt` did not put in place, a `switch` with cases,
  products with a matrix, atomics, `gl_NumWorkGroups`, `.length()` of a buffer, and most of GLSL's own functions.
  `docs/development/issues/2027-01-01-what-the-native-compilers-still-refuse.md` has the whole list.
- KTX2 and DDS files that hold an array or a cube with several levels, writing to a 3D texture from a compute shader, and a depth buffer,
  copies, 3D textures and levels of arrays on the native backends. All are on the roadmap.

### Tests
- `tests/tcyr/wgpu_fake.cyr` is a wgpu that stores texels and refuses what wgpu 29 refuses. The texture suites compare what a texture holds
  afterwards, not the numbers of one call. New suites: `texture_3d`, `texture_files`, `texture_threads`, `compiler_flow`, `compiler_values`.
- New programs for the cards: `make test-wgpu-array-mips-e2e`, `make test-texture-3d-e2e` and `make test-native-texture-rect-e2e`. New parts in
  `target_tier_e2e` (the stencil, parts of a texture), `compressed_texture_e2e`, `native_ktx2_sc_load_e2e`, `native_bc_array_e2e` and
  `nvidia_texture_e2e`. `make bench-native-compute` times compiled kernels on AMD (`programs/compute_bench.cyr`, which was
  `nvidia_compute_bench.cyr`), two new loops among them, without which it could not tell what `GFX9_OPT_INLINE` is worth.
  It warms the card up before it takes a time, and gives the middle one of a kernel's dispatches beside the fastest.
  `build/native_spirv_control_flow_e2e <kernel>` and `build/nvidia_spirv_compute_e2e <kernel>` run one kernel alone, so that the log of a
  card session names the one that hangs. `make build-texture-threads` builds the threads test for aarch64 and riscv64.
- `make check-spirv-sim` refuses a kernel of the corpus that stores what SPIR-V leaves open: the integer that a NaN, an infinity or a number
  that does not fit becomes. A TU116 makes 0 of a NaN in an f32 and 0x80000000 of one in an f64, for a `uint` too.

### Metrics
- The CPU benches against 4.5.8, each release on its own pin; `docs/benchmarks-rust-v-cyrius.md` has the table. Compiling a SPIR-V kernel takes a
  third longer for AMD (26 µs in place of 19, the mean of 57 kernels) and 9 % longer for NVIDIA (29 in place of 27). A level write on wgpu costs 67 ns of
  checks in place of 56. mabda's own code costs more nowhere else, and cyrius 6.8.8 takes 1 to 21 % of the instructions away. In an optimized
  build (`CYRIUS_RELEASE=1`) 4.6.0 runs 28 to 69 % fewer instructions than 4.5.8, and its block compressors take 54 to 74 % of the time.

### Verified
- **On x86_64 with cyrius 6.8.8**: 42 CPU suites, 22,346 assertions (4.5.8: 18,485), plain and with `CYRIUS_RELEASE=1`, the five fuzzers, and
  every gate of `make test-all`. In `make check-spirv-sim` 167 kernels, 600 random ones and some 900 GLSL modules gave no wrong value on either
  simulated card.
- **Against 4.5.8**: over a million random calls of the older texture, pass, pipeline and file calls give the same codes and hand the same bytes to
  wgpu. The block compressors write the same blocks, and the kernels that 4.5.8 compiled leave the same words in memory on both simulated cards.
- **The 21 wgpu gates on Mesa's Vulkan driver for the processor** (lavapipe 26.3.3): all of them, the arrays with levels, the 3D textures, the
  stencil and the copies of blocks among them.
- **`texture_threads`** passes for aarch64 and riscv64, under qemu, and fifty times each on a Raspberry Pi 4 and on a Spacemit X60.
- **`make test-gpu` on the Cezanne** (RADV) and on the TU116 (NVK): all 21 gates on each, among them arrays with levels, 3D textures, and a stencil
  that one pass marks and the next one draws on.
- **The native backend on the Cezanne**: 86 of the 89 gates of `make test-native-all`. 167 compiled kernels give the right value in every lane or are
  refused with their own code: one by one, in one run, and in one run more with the two constants at 0, as they are now. 24 parts of
  a tiled BC7 array stand where they belong, also across its 64 KB blocks.
- **The native backend on the TU116**: 17 of the 23 gates of `make test-nvidia-all`, with the same 167 kernels and eight of its own, also with
  `LOWER_OPT_OFFSET` at 0. NVIDIA's disassembler reads each new instruction as what it is.
- No gate hung, and the kernel's log stayed clean on both.
- **Not run:** the nine native gates that need the screen or the card node, and wgpu on any other GPU.

## [4.5.8] — 2026-12-30

**A frame's passes can be timed on the card.** A render pass and a compute pass can write the GPU's clock as they begin
and as they end, and a resolve that takes the context gives the ticks to `gpu_timestamps_read` (soorat's L42). On wgpu;
the launcher stays as it is, 84 slots. Three public functions are new, none is removed or renamed, and no signature
changes. The pin moves to cyrius 6.8.7; the bundle still needs cyrius 6.7.19 or later.

### Added
- **`gpu_pass_desc_timestamps(pd, ts, pair)`**: the render pass begun with the descriptor writes query 2 x pair of `ts`
  (a `gpu_timestamps_new` record) as it begins and 2 x pair + 1 as it ends. `gpu_pass_desc_reset` takes it away. Refused,
  with the reason recorded and the descriptor as it was: a null or released `ts`, a pair outside 0 .. max_passes - 1. The
  descriptor stays at 576 bytes.
- **`gpu_compute_pass_begin_timestamps(ctx, ts, pair)`**: the same for a compute pass. `ts` = 0 begins an untimed pass.
- **`gpu_timestamps_resolve_ctx(ctx, ts)`**: resolves the whole record in a command buffer of its own and submits it.
  **A pass that did not run since the last call reads 0, 0**: one left out of this frame, or one whose end returned an
  error. WebGPU would give an earlier frame's ticks again.
- On native AMD and NVIDIA a descriptor with timestamps begins its pass all the same, untimed, and the resolve is
  `GPU_ERR_NOT_IMPLEMENTED`.
- `docs/guides/usage.md` has a section, *Timing passes on the card*, and `deps/print_offsets.c` prints
  `WGPUPassTimestampWrites`.

### Changed
- The pin is cyrius 6.8.7 (from 6.8.6); `cyrius.lock` has the same 53 files.
- A context's render state on wgpu takes 72 bytes more (9,336), a `GpuTimestamps` a byte more for each pass it has room
  for.
- `gpu_timestamps_resolve`, which takes the caller's encoder, does what it did. Its comment now says what it always
  needed: every query it is asked for must have been written by a submitted pass.

### Fixed before it could be met
- **wgpu-native v29 does not know which queries were written.** It copies them with Vulkan's WAIT flag, which Vulkan
  forbids for a query that never was: RADV gives leftovers, and another driver may wait for ever. mabda notes a pair as
  written once its pass was submitted, and resolves only those.
- **A refused pass left its end stamp behind in wgpu-native v29.** The next pass that was not timed wrote it: on the
  Cezanne the end of a pair already written moved by 119,702 and 230,168 ticks. With the timestamps released by then,
  the write would go to a query set that no longer exists. mabda clears the stamp when a timed pass ends with
  `GPU_ERR_VALIDATION`.

### Tests
- `tests/tcyr/buffer.tcyr`, `target_tier.tcyr` and `launcher.tcyr` hold the resolve (each run of written pairs, the zeros
  between, every refusal), what the passes hand wgpu, and when a pair counts as written. Each of 53 defects planted in
  the new code turns a row red.
- **`make test-timestamps-e2e`** (`programs/timestamps_e2e.cyr`), in `make test-gpu`: the passes of a frame against each
  other and the wall clock, passes left out, refused passes, 2,048 pairs, passes open at once, released timestamps, and
  2,000 timed frames at 0 bytes of memory.

### Verified
- **On x86_64 with cyrius 6.8.7**: 38 CPU suites, 18,485 assertions (4.5.7: 18,304), every step of CI, with SPIRV-Tools
  for the control-flow fixtures and wgpu-native for the example's link.
- **`make test-gpu` on the Cezanne** (RADV, Mesa 26.3.3, wgpu-native v29.0.1.1; the programs built on another x86_64
  machine): all 19 gates. In `test-timestamps-e2e` a pass with a 400-step loop a pixel takes 0.49 ms by the median, a
  one-colour pass 0.015 ms and a compute pass 0.47 ms; their span is 1.0 ms of a 1.7 ms frame by the wall clock.
- **`buffer.tcyr` and `target_tier.tcyr`** pass for aarch64 and riscv64 under qemu and for Windows under wine, and a program
  with the new calls builds for macOS and AGNOS too.
- **Not run:** the native AMD and NVIDIA gates, wgpu on any other GPU, and any CPU but x86_64.

## [4.5.7] — 2026-12-29

**The cyrius pin moves to 6.8.6.** Nothing changes for a program that uses mabda: no source line did, and each of the two
bundles differs from 4.5.6's in its version line only. The bundle still needs cyrius 6.7.19 or later.

### Changed
- The pin is cyrius 6.8.6 (from 6.8.0). `cyrius.lock` has 53 files (49 before): the standard library's own files bring in
  `overflow`, `syscalls_riscv64_linux`, `thread_chan` and `utf16`. chitra 1.4.2 and samvada 1.1.2 stay.
- **A Windows build with `-D MABDA_LOGIND` no longer names a function that does not exist there.** samvada calls
  `sys_recvmsg`, which the standard library's Windows file lacked until cyrius 6.8.1. It answers -38 there, as
  `sys_sendmsg` does. `cyrius distlib` warned of it for both bundles. This was the roadmap's "Blocked upstream" M10.

### Tests
- **CI and `make fmt-check` check the formatting of the bundles too.** The formatter refused `dist/mabda.cyr` for its size
  until cyrius 6.7.19. A misformatted line planted in the bundle fails both now, and passed before.

### Verified
- **On x86_64 with cyrius 6.8.6**: 38 CPU suites, 18,304 assertions, as 4.5.6 on 6.8.0. Every step of CI passes there but
  the one that installs SPIRV-Tools, which was not run. The example's link was not run either (no wgpu-native).
- **Not run:** every GPU gate, and any machine but the x86_64 one.

## [4.5.6] — 2026-12-23

**mabda's own state survives `alloc_reset()` and an `alloc_push` scope, and a context can be used inside a
frame's arena.** mabda took memory with `alloc()` once and kept the address in a global: the record pools,
four lists, the preset colours, the BC tables, the SPIR-V label table, the error record and the Wayland
client's tables. After the program's `alloc_reset()`, or the reset of the scope the first call ran in, that
memory was the program's. The next call wrote over the program's data, or read it as mabda's: a wrong
colour, wrong texels, a crash. Filed by cyrius 6.8.1's review. No public function is added, removed or
renamed, and no signature changes. The pin stays 6.8.0.

**Upgrading.** What a consumer can see:
- **`alloc_reset()` no longer takes back a record you did not release.** The records behind the object
  handles and the `gpu_*_new` descriptors made outside a scope are mabda's own memory now. Release each
  one (`gpu_*_release`, `gpu_*_free`), or it stays in use. One made inside an `alloc_push` scope can be the
  scope's own memory: release it before that scope's allocator is reset.
- **A context, a render graph, a `Color` and an Err's payload are still ordinary `alloc()` blocks**, taken
  by a reset like any other. `docs/guides/usage.md` has the rules in a section of its own.
- **The bundle needs cyrius 6.7.19 or later** (`alloc_push`'s own helpers in `lib/alloc.cyr`).

### Fixed
- **The 26 record pools** (native AMD, NVIDIA and wgpu objects, passes and surfaces, and the `gpu_*_new`
  descriptors). A take after a reset read its record size from the program's data and could hand one
  address out twice, or crash. A pool's header is static now and its records are cut from private
  mappings, reused as before.
- **The wgpu lists**: the contexts that share a device, the layer buffers and the dispatch caches. A
  context release, a layered draw or a shader module's release after a reset walked the program's data. A
  context's layer node and dispatch cache are also given back with it; both stayed for the life of the
  process, up to 2.9 KB a context.
- **A context or a surface made before a scope and first used inside it.** A context makes its render state,
  error scope table, queues, mip blit pipelines, IB owners and VA free lists on the first call that needs
  them, and a surface its frame record at its first configuration. Inside a scope that memory was the
  scope's, so a frame loop that resets an arena after each frame read and wrote its next frame's data through
  the context, and crashed. They are the global heap's or a pool's now.
- **The native view set** (a render graph's transients), which every native object release reads.
- **The error record.** `gpu_last_error_message()` read the program's data and each new error was written
  over it. The buffers are static, so recording an error needs no memory; with none left it crashed.
- **The preset colours** (`COLOR_WHITE()` and the six others), **the BC7 table and the BC1 / BC3 / BC4 /
  BC5 table** (wrong texels with no error, or a crash) and **the SPIR-V label table** (each native compile
  wrote up to 8 KiB of offsets over the program's data).
- **The Wayland client's xdg-shell tables** (`dist/mabda-wlclient.cyr`): a second `wlc_connect` after a
  reset handed libwayland the program's data as its interfaces and callbacks.

### Changed
- A context made inside an `alloc_push` scope keeps up to 10 KB on the global heap, no longer in the scope.
- On cyrius-x (cx) and AGNOS, which have no private anonymous mapping, the kept memory is the global
  heap's and is taken again after an `alloc_reset()`.

### Tests
- **`tests/tcyr/kept_reset.tcyr` and `tests/tcyr/kept_scope.tcyr`**: 12 rows for what a global keeps, each a
  first call, a reset, the freed memory filled by the program, and the call again. The answer must be right
  and the program's block unchanged, after `alloc_reset()` in the one and after a scope's reset in the
  other. All 24 fail on 4.5.5, 14 of them by a crash. A loop of 100 resets takes no more memory and
  leaves the mapping count flat. A context and a surface first used inside a scope keep what they made there.
  Four threads making records of one pool at once get one each, as they did when `alloc()` served them.
- **The growth checks see the pools' memory.** The checks that a create, a pass or a refused call takes no
  memory read `alloc_used()`, which no longer counts a record, so a create that lost its record on every
  failure would have passed. They read `_mabda_used()`, which adds what the pools have cut.
- Two rows in `render_tier` and `target_tier` counted on records of two pools being neighbours on the
  heap. They make the neighbour themselves now, and `target_tier`'s asserts it.

### Verified
- **`make test-all` on x86_64 with cyrius 6.8.0**: 38 CPU suites, 18,304 assertions (4.5.5: 36 and 18,209), the
  static gates, five fuzz harnesses, the compile check of all 132 programs, the example consumer's object
  and `distlib --check`. The box has no SPIRV-Tools and no wgpu-native, so `make check-cf-fixtures` and the
  example's link were not run there.
- **`kept_reset`, `kept_scope` and `target_tier`** pass on aarch64 Linux (a Raspberry Pi), arm64 macOS, an Intel Mac
  and Windows 11, and the two new suites on cx (`cxvm`). An AGNOS build was not run.
- The filing's program prints `changed bytes 0` against `dist/mabda.cyr` (23 on 4.5.5).
- **Not run:** every GPU gate (`make test-gpu`, `test-native-all`, `test-nvidia-all`): the box has no supported
  GPU. The records and lists changed here are the ones those gates use, so run them on the next box that has one.

## [4.5.5] — 2026-12-22

**Native SPIR-V kernels that compiled and computed wrong values, and supercompressed KTX2 loads on
Windows and arm64 macOS.** Three defects in the in-tree SPIR-V compilers gave wrong results with no
error: one in the lowering both share (native AMD and NVIDIA) and two in the GFX9 back end. The two
compilers also take six constructs they refused. The pin moves to cyrius 6.8.0. No public function is
added, removed or renamed, and no signature changes.

⚠ **The compiler changes have not run on a GPU.** They are checked on the CPU: the control-flow
corpus and random kernels, compiled and run in a simulation of each ISA (GFX9 from llvm-mc's
disassembly). The new kernels are in the corpus, so the next `make test-native-spirv-control-flow-e2e`
(Cezanne) and `make test-nvidia-spirv-compute-e2e` (TU116) run them.

**Upgrading.** What a consumer can see:
- **A native kernel with one of the shapes under *Fixed* computes other values than before**, the right
  ones. Nothing to change; the compile happens at `gpu_shader_module_create_spirv`.
- **A column of a `row_major` matrix is refused** with `MIR_ERR_BAD_ACCESS_CHAIN` in
  `gpu_last_shader_error()`: it compiled and read the wrong bytes.
- **A lost wgpu device is `GPU_ERR_DEVICE_LOST`** from `gpu_compute_dispatch` and in
  `gpu_last_error()` after `rg_execute` / `rg_execute_mq`, where it was `GPU_ERR_VALIDATION`.
- **`-D MABDA_PNG` / `-D MABDA_JPEG`**: move `[deps.chitra]` to 1.4.2, take `[deps.sankoch]` out if you
  added it for 4.5.4, and list `sankoch` in `[deps].stdlib` again (`docs/stdlib-integration.md`).
  chitra 1.4.2 needs sankoch 2.9.0 or later, the stdlib's since cyrius 6.7.19.

### Fixed
- **Two `continue` guards in one loop (native AMD).** `for (…) { if (a) continue; … if (b) continue; … }`
  compiled, and lanes that had already left the loop could run on: a branch that skips a divergent
  region to the label where it ends also ran the region's EXEC restore, with a mask an earlier
  iteration had saved, or none had. A uniform `continue` before a divergent one, and a uniform if / else
  whose else part holds a divergent `continue`, had the same defect. SM75 keeps no such mask and was right.
- **An access chain into a nested struct or a matrix (native AMD and NVIDIA).** The second index of a
  chain was always taken for an array index of the result's own size. `s.b` in
  `buffer B { struct { vec2 a; float b; } s; }` read byte 4, not 8, and a column of a matrix whose
  `MatrixStride` is not its vector's std430 size (a std140 `mat2`) came from the wrong place. A
  member now uses its `Offset`, a member of block 0 in an array of blocks (`bufs[0].b`) too, and a
  column its `MatrixStride`; what still cannot be addressed is refused (above). Arrays and vectors in
  a block were right and do not change.
- **A phi whose merge block comes before its arms (native AMD).** SPIR-V allows the order header, merge,
  then, else. An integer operation on such a phi gave every lane lane 0's value. glslang does not
  emit that order.
- **Zstandard and ZLIB KTX2 files load on Windows and on arm64 macOS.** Every one was refused on
  Windows and most on Apple Silicon, with `GPU_ERR_OUT_OF_MEMORY` and "no memory to decode a
  supercompressed level": the guard page behind each decoded level needs an mprotect, which Windows
  has not, and was 4 KiB where those Macs' pages are 16 KiB. On Windows a level now decodes without
  the guard, its size still the decoder's limit. Broken since 4.5.0.
- **`GPU_ERR_DEVICE_LOST` and `GPU_ERR_OUT_OF_MEMORY` from two more wgpu paths**: the render graph's
  refused command buffer, on the open error scope too, and a refused bind group in
  `gpu_compute_dispatch`, which returned `GPU_ERR_VALIDATION` beside the code it had recorded. 4.5.3
  taught the other paths to read wgpu's text.
- **`read_buffer` / `read_buffer_capped` return 0 when the result cannot be allocated**, with
  `GPU_ERR_OUT_OF_MEMORY` recorded; the process died on a write to address 0.

### Changed
- **Both native compilers take SPIR-V they refused** (`docs/development/issues/`
  `2026-12-07-native-gfx9-compiler-open-limits.md`, whose table was re-checked row by row):
  `OpConvertFToU` from f32 (WGSL `u32(f)`); `OpFOrd*` on f32; `OpFUnord*` on f32 and f64 (glslang's
  plain `a != b`); GLSL `Ldexp` on f32; and `OpCompositeConstruct` with a vector among its operands
  (`vec4(v3, 1.0)`). An f32 compare and `Ldexp` go through f64, exactly.
- **Native AMD takes a uniform index and a uniform stored value**, `o[gl_WorkGroupID.x] = v` and
  `o[i] = gl_WorkGroupID.x` (`CMP_ERR_FLAT_NONVGPR` before; NVIDIA took them). A value loaded from a
  buffer is per lane to the compiler whatever its index.
- **The toolchain pin moves 6.7.21 → 6.8.0**, and `cyrius.lock` with it. mabda's sources needed no
  change for it.
- **chitra 1.4.1 → 1.4.2, and sankoch is the stdlib leaf again** (2.10.2): chitra 1.4.2 compiles beside
  it. In mabda's own manifest the leaf is test-scoped (`[test] stdlib`, with `assert` and `bench`), so
  `dist/mabda.deps` keeps its nine leaves. samvada stays at 1.1.2.
- **The texture-compression issue is closed and archived**; what it left (an ASTC encoder, a GPU
  encoder, KTX2 supercompression encode, a BC1 cluster fit) is on the roadmap. The roadmap's
  blocked list loses three entries: cyrfmt takes `dist/mabda.cyr`, chitra compiles beside the leaf, and
  cyrius has the checked `dyn` a `trait Backend` waited for.

### Tests
- **16 control-flow kernels** (47 → 63) in `tests/spirv/control_flow/`, with three new heads (a nested
  struct, a ColMajor and a RowMajor matrix); both compilers and both hardware gates run the corpus. A row over the
  whole corpus checks that no branch reaches an EXEC restore whose mask it did not save.
- Rows for each fix above that fail without it, in `compiler_lower`, `compiler_backend`,
  `compiler_compile`, `render`, `target_tier`, `buffer`, `asset_load` and `windows_paths` (which compiles the
  Windows arms into the Linux suite).
- `compiler_backend`'s two ifs closing at one label had pinned the defective order; it pins the right one.
  The SM75 schedule checker no longer carries state past an EXIT.

### Verified
- **CI's gates on x86_64 with cyrius 6.8.0**: 35 CPU suites, 18,206 assertions (4.5.4: 17,894), the raw-include
  test, lint, deferrals, fmt, vet, the static gates, the ranga and f64 fixtures, five fuzz harnesses, the compile check of
  all 132 programs, the example consumer's object and `distlib --check`. The box has no GNU make and no SPIRV-Tools, so the
  recipes were run line by line, and what needs either was not run here: the Makefile's own self-tests and
  `make check-cf-fixtures` (the fixture was assembled by a scratch assembler that reproduces 4.5.4's byte for
  byte; CI runs `spirv-as` and `spirv-val` over the kernels).
- **The compilers, in simulation**: every corpus kernel gives its lanes on both ISAs; of 14,000 random GFX9
  kernels with `break` / `continue` inside ifs all that compile run right (5 of the first 3,000 read a mask
  nobody had saved before), and so do 5,000 with their blocks in another valid order. A second generator
  made 27,000 more, with uniform loads, f32 and unordered compares, f32 `Ldexp`, FToU and escapes from
  either arm of an if: all that compile run right on both ISAs, up to the sign of an f64 min / max of +0 and
  -0 on SM75, which GLSL leaves open. 1,536 f32 compares over special values match IEEE. Every kernel that
  compiled before keeps its exact code unless it has one of the fixed shapes: 1,337 random ones and the 71
  modules embedded in `programs/` and `tests/`, ranga's among them.
- **`asset_load.tcyr` on Windows 11** 787 passed and 25 failed before the KTX2 fix, 812 and 0 with it; **on
  arm64 macOS** 792 and 20 before, 812 and 0. It passes on an Intel Mac and on aarch64 Linux too (a
  Raspberry Pi, with `compiler_lower`, `compiler_compile`, `render`, `buffer` and `windows_paths`).
- **Not run:** every GPU gate (`make test-gpu`, `test-native-all`, `test-nvidia-all`): this cut was made on a
  box with neither a Cezanne nor an NVIDIA card. The bench was run for its exit code, not its times.

## [4.5.4] — 2026-12-18

**A Windows build no longer opens `/dev/dri` or `/proc`.** Windows roots a `/`-rooted path on the
current drive, and any local user may create `C:\dev` or `C:\proc` there, so the two places where
mabda opens a Linux-only path read whatever file that user had planted. Filed by cyrius 6.7.20's
review of its Windows path rule
(`docs/development/issues/archived/2026-12-13-mabda-pe-build-opens-drive-relative-dev-dri.md`).
Nothing changes in a Linux build, and no public name or signature changes.

### Fixed
- **The DRM node opens open nothing in a Windows build and answer -ENOENT**, what a missing node
  answers on Linux, so a native context is refused with `GPU_ERR_ADAPTER_NOT_FOUND` there:
  `_native_open_drm_node` (behind `native_open_render_node`, `native_probe_device`,
  `gpu_context_new_native` and `gpu_context_new_native_nvidia`) and `native_nv_open_card_node`,
  each with a `CYRIUS_TARGET_WIN` arm and the Linux body compiled out. With a plain file planted at
  `C:\dev\dri\renderD128`, `native_open_render_node()` returned a read-write handle to it as the
  GPU's render node (224 on Windows 11), and `native_probe_device` went on to ask it for a DRM
  version (-38). Every DRM ioctl is unrouted on Windows, so the context was refused there already.
- **`wlc_connect` (`dist/mabda-wlclient.cyr`) no longer reads `/proc/self/maps` in a Windows
  build**: `_wlc_lib_base` answers 0 there, so the connect returns -1 with "libc.so.6 is not
  loaded". Its open is a raw `open` syscall, which cyrius routes to CreateFileW. A planted
  `C:\proc\self\maps` naming a libc.so.6 chose the address the client read as libc's ELF header and
  looked up the `dlopen` and `dlsym` it calls in; on Windows 11 the process died there with an
  access violation. Found while fixing the filing.

### Changed
- **The toolchain pin moves 6.7.18 → 6.7.21**, and `cyrius.lock` with it. samvada 1.1.2, chitra
  1.4.1 and sankoch 2.8.9 stay at the commits already locked; `cyrius deps` brings one more stdlib
  leaf, `lib/alloc_scope.cyr`. mabda's own sources needed no change.
- **sankoch is a git dep of mabda's tree (`[deps.sankoch]`, tag 2.8.9, optional), not the stdlib
  leaf.** 6.7.21's leaf is sankoch 2.10.2, which renamed `ERR_OOM` to `SANKOCH_ERR_OOM`; chitra 1.4.1
  reads the old name, so beside that leaf every compile of mabda's tree, and `cyrius distlib`,
  stopped at `undefined variable 'ERR_OOM'`. 2.8.9 is the tag chitra pins. It and chitra are
  `scope = "test"` now: a build that decodes no PNG / JPEG no longer has them in its compile, and
  `dist/mabda.deps` keeps its nine leaves. **A consumer building with `-D MABDA_PNG` /
  `-D MABDA_JPEG` on cyrius 6.7.21 needs the same tag**: take `sankoch` out of `[deps].stdlib` and
  declare `[deps.sankoch]` (`docs/stdlib-integration.md`). One that uses sankoch only for KTX2 keeps
  the leaf (the `asset_load` suite passes on 2.10.2 too).
- **`make build-gpu-programs` ignores cyrius's "./lib/ shadows version-pinned" warning**, which
  the 2.8.9 copy now draws from every command; it still fails on any other in `programs/`.

### Tests
- **`windows_paths.tcyr`** (new, 12 assertions) compiles the Windows arms into the Linux suite by
  defining `CYRIUS_TARGET_WIN` in a Linux build. The define reaches the stdlib too, so the compile
  prints a "duplicate fn" warning for each fn the Windows and Linux files both have; the Linux one
  runs. Each path it passes opens on the host, so without the arms it fails (the render node, the
  probe and the maps read; the card scan answers -ENOENT either way on a box with no nouveau card).
  `cyrius test --win` runs the same rows in a Windows build.

### Verified
- **On Windows 11**, with a plain file planted at `C:\dev\dri\renderD128` and `card0`, and a maps file at
  `C:\proc\self\maps`: the filing's program prints `render node fd: -2` (224 with 4.5.3),
  `native_nv_open_card_node` and `native_probe_device` answer -2, and `wlc_connect` returns -1 with its
  reason (4.5.3: an access violation). The plants are removed. Under wine's file trace neither program
  opens a `/`-rooted path.
- **`windows_paths.tcyr`**: 12 of 12 on x86_64 Linux, on aarch64 (qemu), in a Windows build under wine
  and on Windows 11. With the three sources reverted, 4 rows fail on Linux and 3 on Windows 11.
- **CI's gates on x86_64, all green on 6.7.21**: 35 CPU suites (4.5.3: 34), 17,894 assertions
  (17,882), the raw-include test, lint, deferrals, fmt, vet, the static gates, fixtures, fuzz, the
  compile check of all 132 programs, the example's link and `distlib --check`. The bench was not run.
- **Not run:** the GPU gates. No Linux code path changed, and both bundles differ from 4.5.3's by
  the fix and the version line alone.

## [4.5.3] — 2026-12-07

**A deep P(-1) pass: audit, hardening, repairs.** A whole-tree audit
([`docs/audit/2026-12-07-4.5.3-audit.md`](docs/audit/2026-12-07-4.5.3-audit.md)) confirmed
521 findings (2 HIGH, 70 MEDIUM, 300 LOW, 149 INFO), re-checked every earlier audit's findings (33 regression items)
and swept the advisories since 4.5.0 (51). 490 are fixed here; 15 are partly fixed, each with the rest tracked or left to a maintainer decision; 2 are tracked open work; 14 INFO items are accepted as they are. Every repair of a real defect landed
with a CPU assertion that fails without it; the CPU suite grows from 9,312 assertions to
17,882. The two HIGH findings: queue-targeted native AMD submits restaged their PM4 into the
IB slice a queued job had not fetched yet (each slice is now owned until its job retires), and the
GFX9 compiler's scratch VGPR landed on the high half of an f64 register pair (`ldexp(a, -1)` came
back NaN on every lane). A test-gap finding (#290) turned out to be a MEDIUM defect once its gate
ran on the Cezanne: native AMD targets and textures whose rows were not a multiple of 256 bytes
(64 RGBA8 texels) drew and sampled at the wrong pitch, a 1366-wide window or a 36-wide texture
among them. Their rows are now padded to 256 bytes.

**Upgrading.** No public function was removed or renamed. Four things a consumer can see:
- **`GPU_CONTEXT_SIZE` is 216** (208 since 4.3.0): the native IB slice owners live at +208. Code
  that sizes a stand-in context by a number (a test's `var ctx[208]`, soorat's
  `_fk_ctx: u8[208]` and its `GPU_CONTEXT_SIZE == 208` pin) must use the constant.
- **Many refusals now record their reason** (`gpu_last_error_message()`), and some calls that
  accepted bad input refuse it (see *Changed*): every one returns the error code its function
  already documented, and each is listed with its migration note.
- **Native AMD rows are 256-byte aligned** (#290): a render target's, sampleable texture's and
  render-graph view's CPU mapping steps rows by `native_tex_row_pitch(record)`. Code that goes
  through `gpu_texture_write` / `_read` / `gpu_render_target_read` is unaffected (tight rows);
  code that indexes `NATIVE_RT_FIELD_ADDR` / `NATIVE_TEX_FIELD_ADDR` directly must use the pitch.
  A storage RGBA8 texture whose width is not a multiple of 64 is refused as an attachment.
- **Deployment:** the native backends want Linux 7.3.8 or later, and the wgpu path Mesa 26.3.1 or
  later (SECURITY.md, "Deployment requirements").

### Added
- **`gpu_surface_frame_addr(ctx, surface)` and `gpu_surface_frame_pitch(ctx, surface)`**: the CPU
  address and row pitch of the XRGB8888 frame `gpu_surface_acquire` hands out on native AMD and
  NVIDIA, read from the surface's own state (0 on wgpu, the reason recorded, and 0 for a released
  surface, whose address read records why). AMD's acquired record alternates between a `NativeKmsFb`
  and the `NativeKmsScanout`, and NVIDIA's is an `NV_SFB_*` record, so the documented `NativeKmsFb`
  read gave a wild address on every other AMD frame and every NVIDIA one; the acquire doc now says
  so. `native_surface_frame_addr(surface, fb)` and `native_surface_frame_pitch(surface)` read AMD's
  two shapes (audit #202 / #250).
- **`gpu_timestamps_read(ts, query_count, dst, dst_len)`** maps the read buffer, copies the resolved
  timestamps (u64 ticks, the count clamped to the record's queries) into `dst`, which must hold
  `query_count` × 8 bytes, and unmaps before it returns, so no pointer into wgpu's mapping escapes.
  It polls the device the timestamps were created on; a refusal is a `GPU_ERR_*` with the reason
  recorded and `dst` untouched (audit #1009).
- **`GPU_TIMESTAMPS_MAX_PASSES`** (2048): the most `max_passes` `gpu_timestamps_new` takes, two
  queries a pass in a query set of at most 4096 (audit #227).
- **`make test-native-queue-burst-e2e`** (`programs/native_queue_burst_e2e.cyr`): 40 rounds of
  submits with no wait between them (24 compute-queue dispatches, so the 16 IB slices wrap; two on
  the GRAPHICS queue behind a barrier; a synchronous dispatch; an SDMA `gpu_buffer_copy`), then one
  `gpu_device_wait_idle`; every buffer must read 0xDEADBEEF and the IB slice owner table must be as
  expected (audit #156).
- **`make test-native-dds-ktx2-sample-e2e`** (`programs/native_dds_ktx2_sample_e2e.cyr`): loads a
  single-level BC1 DDS and a BC7 KTX2 through the public loaders, reads each back against the file's
  blocks and samples it texel by texel against mabda's CPU decode (audit R1-32).
- **`make test-native-bo-create-fail-e2e`**, a masterless gate on the render node: a buffer object
  whose mmap fails after GEM_CREATE (a 256 MiB BO under a lowered `RLIMIT_AS`) must close its GEM
  handle, which the next create then takes. No test reached that branch of
  `_native_bo_create_domain` (regression check RG-25); with the close removed the gate fails on the
  Cezanne.
- **`native_linear_pitch_bytes(row_bytes)`, `native_rt_pitch_bytes(width)` and
  `native_tex_row_pitch(record)`**: the native AMD linear row pitch (the twin of NVIDIA's
  `native_nv_rt_pitch_bytes`), and the pitch a given texture or target record's rows sit at (0 for a
  tiled surface) (#290).
- **Gates for the linear pitch, all on the Cezanne's render node** (#290): `make
  test-native-npot-target-e2e` (new) clears and draws render targets 36 x 20, 50 x 40, 100 x 36, 96
  x 64, 2 x 2, 1366 x 768 and 1260 x 682 (64 x 64 and 256 x 256 as controls), reads each back with
  `gpu_render_target_read`, compares every pixel and checks the row padding is never written, then
  checks a 36-wide storage texture is refused as an attachment. `make
  test-native-npot-linear-sample-e2e` samples textures 36 x 20, 100 x 36, 1 x 1, 3 x 5 and 65 x 33
  (a texel per (x, y), every pixel compared) and checks each T# PITCH and the tight write / read
  round trip. `make test-native-array-sample-e2e` adds a 36 x 20 x 4 array read back through a 36 x
  20 target, and `make test-native-cube-sample-e2e` a 36 x 36 cube. The KTX2 array / cube load gates
  and the RT allocator gate step the padded layout.
- **`native_build_cs_chunk_ib`, `native_build_cs_chunk_fence` and
  `native_build_cs_timeline_chunks`** (@internal, `src/backend_native_amdgpu.cyr`): pure builders
  for the 32-byte IB chunk and 8-byte fence chunk of a native AMD CS submit, and for the timeline
  submit's chunk list (4 chunks, or 5 with a wait). The submits now use them (see Fixed) (audit
  #279).
- **`WGPU_SURFACE_STATUS_OUTDATED` (4), `WGPU_SURFACE_STATUS_LOST` (5) and
  `WGPU_SURFACE_STATUS_ERROR` (6)** in `src/surface.cyr` (@public): webgpu.h v29's other
  WGPUSurfaceGetCurrentTextureStatus values, through which both wgpu acquire paths now map a status
  to its `GPU_ERR_*` (with audit #60, above).
- **Additive names in @internal modules**: `GFX9_EVENT_TYPE_CACHE_FLUSH_TS` (0x04; audit #234) and
  `GFX9_CB_ROP3_COPY` (0xCC; #305); for the compute topology (#294),
  `native_gfx9_compute_topo_derive`, `native_compute_topo_se_mask`, `native_compute_topo_limits`,
  `native_pm4_compute_thread_mgmt`, `native_pm4_build_compute_store_deadbeef_topo`,
  `native_pm4_build_compute_dispatch_topo`, `native_pm4_build_compute_downsample_topo` and
  `NATIVE_COMPUTE_TOPO_CEZANNE`, the topology the composers' older names pass; for a native
  surface's pending flip (#240), `NATIVE_SURFACE_FLIP_SEQ` (+92) and `NATIVE_SURFACE_FLIP_PENDING`
  (+116), and NVIDIA's `NV_SURFACE_FLIP_SEQ` (+44) and `NV_SURFACE_FLIP_PENDING` (+244), fields in
  former padding (the record sizes are unchanged).
- **`KMS_STATE_FIELD_POOL_MARK` (+72)** in the @internal `src/backend_native_kms.cyr`: a KmsState
  that `native_kms_init` made carries its pool's mark here, in bytes the header called reserved. The
  state is still 96 bytes, a caller's own state keeps 0 there, and `native_kms_release` gives back
  only a marked one (audit #244).
- **`gpu_shader_module_set_sass_info(ctx, shmod, regcount, nbind, x, y, z)`** sets what SASS bytes
  do not carry: a native NVIDIA module's register count, binding count and block. The create gives
  the proof-of-life kernel's (4 registers, no bindings, 1 x 1 x 1) and no public call could change
  them; the render tier's shaders need 24, which every gate patched into the module record by hand.
  A value out of range, a released or compiled (SPIR-V) module, and one a render pipeline already
  uses are refused (`GPU_ERR_SHADER`, reason recorded, nothing changed), and another context's
  module is `GPU_ERR_OTHER`; wgpu and native AMD answer `GPU_ERR_NOT_IMPLEMENTED` (audit #380).
- **`SHMOD_ERR_REG_BUDGET` (123)**, named by `gpu_shader_error_name`: a compiled native NVIDIA
  kernel whose register count cannot fit one block of its LocalSize on the SM (more than 64
  registers at 1024 threads, more than 128 at 512, more than 255 at any size; NAK's limit) is
  refused at module create, before anything is allocated. Since 4.4.0 such a kernel was made, and
  its dispatch failed on the GPU. Native AMD refuses its own VGPR budget with `SHMOD_ERR_LOCAL_SIZE`
  (audit #341 / #381 / #430).
- **Nine compiler error codes**, each named by `gpu_shader_error_name`: `LOWER_ERR_DESCRIPTOR_SET`
  (36), `LOWER_ERR_LOCAL_SIZE` (37), `LOWER_ERR_FLOAT_CONTROLS` (38), `LOWER_ERR_MEMBER_OFFSET` (39)
  and `LOWER_ERR_ENTRY_AMBIGUOUS` (40) from the shared lowering (its band is now 26-29 and 33-40);
  `CMP_ERR_UNALLOCATED_OPERAND` (89), `CMP_ERR_CONSTANT_BUS` (90) and `CMP_ERR_UNALLOCATED_DST` (91)
  from the GFX9 encoder; and `SM75_ERR_NO_EXIT` (140) from `sm75_emit`. The items above say when
  each is returned. (audit #313 / #314 / #1017 / #316 / #321 / #412 / #355 / #1035 / #344)
- **`@internal` entry points**: `gfx9_emit_program_ex(m, isel, n_isel, alloc, abi, buf, pos,
  buf_len, scratch_out)`, `gfx9_emit_program` with an out-parameter that receives the scratch VGPR
  an emitter wrote, or -1 (the 8-argument form calls it, and the buffer-sizing gate knows it);
  `spirv_count_entry_points(ptr, byte_len, model)`, which counts one execution model's
  `OpEntryPoint`s (a null pointer counts 0); and the SOPK encoder `gfx9_enc_sopk(op, sdst, simm16)`.
  (audit #350 / #321 / #336)
- **`gpu_pipeline_desc_strip_index_format(d, format)`** (0, `GPU_INDEX_UINT16` or
  `GPU_INDEX_UINT32`): a LINE_STRIP / TRIANGLE_STRIP pipeline's index format, which an indexed strip
  draw needs equal to its index buffer's; an all-ones index then restarts the strip. The descriptor
  field (+160) was documented and copied to wgpu but had no setter, so wgpu refused every indexed
  strip draw at `gpu_render_pass_end`. `gpu_pipeline_desc_validate` refuses any other value, and a
  strip format on a topology that is not a strip. (audit #119)
- **`gpu_render_pass_debug_push` / `_pop` / `_marker` and `gpu_compute_pass_debug_push` / `_pop` /
  `_marker`**: debug groups and markers on a render or compute tier pass (wgpu: launcher slot 80
  with the pass's encoder; native AMD and NVIDIA: a no-op returning 0). `debug_render_*` /
  `debug_compute_*` take a raw encoder, which the tiers never hand out, so a tier pass given to them
  reached wgpu-native as an encoder. `make test-launcher-slots-e2e` sends a marker and a pop through
  a pass, on the Cezanne. (audit #149)
- **`WGPU_DEPTH_STENCIL_STATE_SIZE` (72)**, the v29 sizeof of WGPUDepthStencilState and what
  `depth_stencil_state` writes, so its `dst` must hold that many bytes; src/depth.cyr's header said
  68, its last field's offset. (audit #152)
- **`DRAW_CMD_SIZE` (48), `WEBGPU_MAX_STORAGE_BUFFERS_PER_STAGE` (8) and `WLC_TITLE_MAX` (4083)**: a
  DrawCommand's size, the most storage buffers `compute_pipeline_new` takes, and the longest title
  `wlc_window_new` sends (each under Fixed). (audit #187 / #170 / #1024)
- **Hardware checks for 4.5.3's wgpu fixes**, passing on the Cezanne
  (`build/logs/wgpu-r2-checks-20261207-174921.log`): `make test-error-channel-e2e` (a buffer past
  `maxBufferSize`, `compute_pipeline_new` with invalid WGSL and an 8x `rtb_build` each return 0 with
  wgpu's reason), `make test-wgpu-transfer-copy-e2e` (10,000 copies add 0 bytes of mabda heap and
  keep the RSS within 4 MiB; a MAP_READ buffer is a copy source; a same-buffer copy returns 0),
  `make test-render-tier-e2e` part F (an indexed strip a 0xFFFF restart splits in two), `make
  test-wgpu-array-layer-select-e2e` (two layers in one pass, one per half) and `make
  test-compressed-texture-e2e` (a BC1 chain down to 1x1, its last three levels read back
  byte-exact). (audit R1-28 / R1-29 / R1-30 / R1-31)
- **`rg_node_set_bind_group(g, node, bind_group)` and `rg_node_set_copy(g, node, src, dst)`** set a
  compute node's bind group (a WGPUBindGroup on wgpu, the bindings array on native AMD) and a copy
  node's source and destination (a buffer copy's two buffers, or a texture copy's texture and
  buffer; offsets, size and extent stay as added), before or after the build, as `rg_node_set_pass`
  sets a render node's pass. Each returns 0, or 1, writing nothing, for a bad id, another node kind
  or a null graph (audit #388).
- **`gpu_image_set_max_decoded_bytes(n)`, `gpu_image_max_decoded_bytes()` and
  `GPU_IMAGE_MAX_DECODED_DEFAULT`**: a budget for a PNG / JPEG decode's RGBA8 output, 256 MiB by
  default (8192 x 8192 RGBA8; `n <= 0` restores it), as `gpu_ktx2_set_max_decoded_bytes` is for
  KTX2. It replaces chitra's fixed 16.7-megapixel cap (4096 x 4096) for these loads, so images up to
  the texture limit now load. A budget refusal comes before the decode, as `GPU_ERR_IMAGE_DECODE`
  with the setter named on the error channel. A decode's working set peaks at up to about 4x its
  output (a 16-bit interlaced PNG), all returned when the load ends (audit #132).
- **`gpu_pipeline_desc_strip_index_format(d, format)`** (`GPU_INDEX_UINT16` / `_UINT32`, or 0 for
  none; anything else is `GPU_ERR_PIPELINE`, the reason recorded). A descriptor's strip index format
  had no setter, so wgpu refused every indexed draw on a LINE_STRIP / TRIANGLE_STRIP pipeline;
  `gpu_pipeline_desc_validate` refuses one on a list topology, as wgpu does. (audit #31)
- **`frame_resources_release_textures(fr)`** releases a tracker's textures through the context's
  backend (`gpu_texture_release`), as `frame_resources_release_buffers` releases its buffers, and
  returns how many; the texture half had no release, behind a stale "Phase C" deferral. Track only
  `gpu_texture_create_*` / `_cube` textures there. A null tracker is tolerated: the counts, clear
  and releases answer 0, and `frame_resources_track_*` returns `GPU_ERR_OTHER`, recorded, where it
  faulted. (audit #25)
- **`instance_buffer_update(ctx, ib, data, count)` and `instance_buffer_release(ctx, ib)`** finish
  the InstanceBuffer, whose record promised a GPU buffer "set on first update" that nothing could
  create. The first update creates it on any backend (VERTEX | COPY_DST, at the capacity, at least
  16 instances); a count past the capacity grows it to count * 3 / 2, as Rust 1.0's did; a failed
  create, write or release of the old buffer leaves the record as it was and returns the failure (a
  refused create always with a reason). Drawing from it is wgpu-only: the native render tiers have
  no vertex buffers. (audit #211)
- **`color_lerp_write(a, b, t, dst)`**: `color_lerp` into a Color the caller keeps, with no
  allocation. It clamps `t` as `color_lerp` does, `dst` may be `a` or `b`, and it returns 0, as
  `color_write_f32` / `_f64` do. Every Color constructor (`color_new`, `color_rgb`,
  `color_from_rgba8`, `color_from_hex`, `color_lerp`) bump-allocates 32 bytes that are never freed.
  A clear colour faded every frame therefore grew the heap by 32 bytes a frame, about 7 MB an hour
  at 60 fps. A colour that changes every frame can now live in one 32-byte Color the caller keeps
  (`var c[32]`), filled with `color_lerp_write` or `color_set_*`. `color.cyr`'s header and the
  Colors section of `docs/guides/usage.md` now say so. `color_lerp` is now an `alloc(32)` followed
  by `color_lerp_write`, with the same results. It returns 0 when the heap is exhausted, where it
  stored through address 0 (audit #222).
- **`make test-wgpu-all` (what `make test-gpu` runs now) and `make test-nvidia-all`**: tallied
  roll-ups like `test-native-all`, all three through `scripts/hw-rollup.sh`. `test-gpu` ran nine of
  the eighteen headless wgpu gates and stopped at the first failure, and nothing ran the 23 NVIDIA
  gates together (`make seat-closeout-nvidia` ran six of them): the gap that once left native SAXPY
  red from 4.0.5 to 4.0.10. The seat closeout now runs all 23; `make check-gate-rollups` (CI,
  test-all) fails on a GPU gate no roll-up runs, and `make check-make-dry-run` requires the three
  roll-ups. `f64_compute_e2e` SKIPs, not fails, on an adapter without shaderFloat64 (audit #404 /
  #438 / #439).
- **Two fuzz harnesses over untrusted input**, in `make fuzz` (CI, test-all), where the three before
  fuzzed internal code only (the ioctl encoder, the PM4 builder, the aliasing planner).
  `fuzz/spirv_compile.fcyr` compiles 20,000 mutants of the in-tree kernels through both native
  compilers' production frames, each module ending at a `PROT_NONE` page and every output buffer
  guarded. `fuzz/asset_parse.fcyr` loads 20,000 mutated DDS and KTX2 files (mip chains, arrays,
  cubes, Zstandard / ZLIB levels) on a stub backend that checks what every write reads and that a
  refused load releases what it made. Each harness runs under `timeout` (`FUZZ_TIMEOUT`), so a hang
  is a FAIL row (audit #451).

### Changed
- **Native AMD waits for the context's queued GPU work before it touches memory that work may use.**
  `gpu_device_wait_idle` was a stub that returned 0, `gpu_render_target_read` waited through it, and
  the buffer and texture reads, writes and releases (targets and shader modules too) did not wait,
  so they could race a queued job. Each now waits out the context's queues and any submit whose own
  wait failed (no ioctl when nothing is outstanding), and a failed wait is the call's error:
  `GPU_ERR_SURFACE_TIMEOUT` when work still runs after 15 s, `GPU_ERR_DEVICE_LOST` once a reset has
  hit the context. A release refuses, keeping the object, only when a wait fails, so a lost
  context's objects still free (audit #156 / #188). **Migration:** Check the result of
  `gpu_device_wait_idle` (it was documented to return 0) and of the native releases: a refused
  release keeps the object, so release it again once its work retires. A native read or write now
  blocks until the context's queued work retires, and after a reset returns `GPU_ERR_DEVICE_LOST`.
- **Native AMD applies a render pass's clear colour**, which was stored and never read: a clear-only
  pass, or pixels a draw left uncovered, showed the target's old contents where wgpu shows the
  clear. The begin keeps the colour and writes nothing; the target is filled at the pass's first
  draw, or at its end if nothing drew, once the context's queued work has retired. So a render graph
  clears each target when its node runs, and under `rg_aliasing` a transient uploaded before the
  begins is read before the clear reuses its bytes (audit #42). **Migration:** `gpu_render_pass_end`
  on native AMD can now return a `GPU_ERR_*` (queued work that did not retire, or an attachment the
  clear cannot fill); check it. A pass's first draw waits on the CPU for the context's queued work,
  so each render node of `rg_execute_mq` is a CPU sync point.
- **Native AMD render passes check their colour attachment** at `gpu_render_pass_begin` /
  `gpu_render_pass_begin_desc` and again at the draw: anything but a live RGBA8 object with even
  sides up to 8192 holding width × height × 4 bytes is refused with the reason (`GPU_ERR_TEXTURE`,
  `GPU_ERR_TEXTURE_DIMENSION`, or `GPU_ERR_NOT_IMPLEMENTED` for another colour format). An R8, R16F
  or BC texture took the draw's writes past its BO; a BGRA8, sRGB or RGB10A2 one was drawn as RGBA8.
  NVIDIA's render-tier draw refuses an object smaller than its 128-byte-pitched rows (audit #199).
  **Migration:** Render natively into an RGBA8 render target (`gpu_render_target_create`) or an
  RGBA8 texture with even sides; other formats render on wgpu.
- **`gpu_render_target_read` on the native backends reads only an RGBA8 object that holds the
  read**, and records why it refuses another. On AMD an R8 or R16F texture passed as the target was
  read past its mapping, and a BGRA8, sRGB or RGB10A2 one came back as raw bytes; on NVIDIA, which
  reads 128-byte-pitched rows, an RGBA8 texture whose width is not a multiple of 32 was read past
  its mapping. The released, size and `n` refusals record their reason as well (audit #201).
  **Migration:** Read back a native texture the target read now refuses (on AMD any format but
  RGBA8; on NVIDIA an RGBA8 texture whose width is not a multiple of 32) with `gpu_texture_read`.
- **Native AMD `gpu_texture_generate_mipmaps` takes RGBA8 and BGRA8 chains only**: R8, R16F,
  RGBA16F, the sRGB, RGB10A2, depth and compressed chains are refused with
  `GPU_ERR_FORMAT_UNSUPPORTED` (wgpu's code for a format it cannot blit), even with one level, and a
  released texture with `GPU_ERR_TEXTURE`, before anything is allocated. It ran the RGBA8 kernel at
  RGBA8 level offsets, writing past the chain's BO or over its own level 0. The public doc says so
  (audit #155 / #470). **Migration:** Build another format's levels yourself and upload them with
  `gpu_texture_write_level`; a single-level texture of another format now gets
  `GPU_ERR_FORMAT_UNSUPPORTED` where it got 0.
- **Native AMD bounds a module's workgroup.** `gpu_shader_module_create_spirv` refuses, with
  `SHMOD_ERR_LOCAL_SIZE` as NVIDIA has since 4.4.0, a LocalSize GFX9 cannot launch: a side of 0 or
  past 1024, more than 1024 invocations, or more waves than one CU holds at the kernel's VGPR count.
  It went into COMPUTE_NUM_THREAD_X/Y/Z unchecked (a 0 was raised to 1). The dispatch refuses a
  module record past the limits (`GPU_ERR_WORKGROUP_LIMIT`), and
  `gpu_shader_error_name(SHMOD_ERR_LOCAL_SIZE)` no longer names NVIDIA (audit #158 / #291).
  **Migration:** Give a kernel a LocalSize of 1 .. 1024 a side and at most 1024 invocations; a
  refused create reads `SHMOD_ERR_LOCAL_SIZE` from `gpu_last_shader_error()`.
- **`gpu_render_pass_draw_vertices` on native NVIDIA refuses an instance count other than 1 with
  `GPU_ERR_NOT_IMPLEMENTED`**, as AMD does (it returned `GPU_ERR_OTHER`), and both backends record
  the reason for that and for a vertex count below 1 (`GPU_ERR_OTHER`). A missing pipeline is still
  reported first, as `GPU_ERR_PIPELINE` (audit #44). **Migration:** On NVIDIA, match
  `GPU_ERR_NOT_IMPLEMENTED` for an instanced draw.
- **The native presents refuse a released or unconfigured surface with `GPU_ERR_SURFACE_CONFIG`**
  and a reason, as wgpu does; they reported `GPU_ERR_ADAPTER_NOT_FOUND`. A failed flip, flip wait or
  NVIDIA block-linear swizzle records the code it returns, and the kiosk and logind configure
  entries record their refusals, including no card from logind and a build without `-D MABDA_LOGIND`
  (`GPU_ERR_NOT_IMPLEMENTED`) (audit #251). **Migration:** Match `GPU_ERR_SURFACE_CONFIG`, not
  `GPU_ERR_ADAPTER_NOT_FOUND`, for a present on a released surface.
- **A kernel -ENOMEM is `GPU_ERR_OUT_OF_MEMORY` on both native backends** (it was `GPU_ERR_BUFFER`,
  the code for a refused argument), as on wgpu and in the native render graph: context and BO
  creation, NVIDIA VA exhaustion, submits, SDMA copies, the KMS present. Whether a compute wait's
  timeout and a missing syncobj get codes of their own is the roadmap's "Native errno map" (audit
  #278). **Migration:** Match `GPU_ERR_OUT_OF_MEMORY` where a native out-of-memory was matched as
  `GPU_ERR_BUFFER`.
- **`gpu_queue_barrier`, `gpu_queue_wait_idle`, `gpu_queue_transfer_copy` and
  `gpu_ctx_set_current_queue` take only the context's own queues**, the ones `gpu_queue_get` handed
  out for it: another is `GPU_ERR_OTHER` (-1 from the setter, which keeps its stash), the reason
  recorded. On native AMD a queue of another context, or one kept across a release, named a syncobj
  of none of this context's queues: its wait failed the submit and was put back, so the queue failed
  every later submit (audit #224). **Migration:** Get each queue with `gpu_queue_get(ctx, kind)`
  from the context it is used with; a test registers a stand-in queue with `gpu_ctx_set_queue_slot`
  first.
- **`gpu_timestamps_new` refuses, before anything is created, a null queue, a `max_passes` outside 1
  .. `GPU_TIMESTAMPS_MAX_PASSES` (2048, new) and a timestamp period that is not a positive finite
  f32**, with `Err(GPU_ERR_OTHER)` and the reason. A `max_passes` of 0, a negative one, or one past
  2048 (more than 4096 queries) made a query set wgpu refuses, yet the call returned Ok holding it
  and every encoder that used it was dropped. The stored period is always the queue's nanoseconds
  per tick (audit #227 / #275 / R1-13). **Migration:** Pass a live queue and a `max_passes` of 1 ..
  `GPU_TIMESTAMPS_MAX_PASSES`.
- **`native_texture_create_2d_rgba8` and `native_texture_create_mipped_2d_rgba8` are the RGBA8 cases
  of their format peers** (`@internal` primitives the bundle ships), which refuse an unknown format
  or a side outside 1..8192, and for a chain a level count past the natural chain, with
  `GPU_ERR_TEXTURE` before any ioctl. The RGBA8 primitive sent `width * height * 4` straight to
  GEM_CREATE, so a side past 8192 got a BO (regression check RG-8). **Migration:** Keep the
  primitives' sides within `MABDA_MAX_TEXTURE_DIM_2D` (8192) and `mip_count` within the chain, as
  the public creates require.
- **On native AMD a render target's, sampleable texture's and render-graph view's CPU mapping has
  rows `native_tex_row_pitch(record)` bytes apart**, a multiple of 256 (#290).
  `native_rt_size_2d_rgba8(w, h)` is `native_rt_pitch_bytes(w) * h` (1 x 1 is 256 bytes; any
  64-texel-wide size is unchanged), so a target's BO and VA step grow for other widths (a 1260 x 682
  target takes 0x360000, was 0x350000), and a native-backed render graph's backing, transient
  offsets and `rg_plan_aliasing_stats` count padded rows (the backend-agnostic plan does not). A
  storage RGBA8 texture whose width is not a multiple of 64 texels has tight rows the colour buffer
  cannot take, and a render pass on it is refused (`GPU_ERR_TEXTURE`, the reason recorded); it was
  drawn at the wrong pitch. **Migration:** Read and write native textures and targets through
  `gpu_texture_write` / `gpu_texture_read` / `gpu_render_target_read` (tight rows, unchanged). Code
  that indexes `NATIVE_RT_FIELD_ADDR` / `NATIVE_TEX_FIELD_ADDR` directly must step rows by
  `native_tex_row_pitch(record)` and layers by that times the height. Draw into a render target, not
  a storage texture, when the width is not a multiple of 64.
- **The native AMD SDMA packet builders refuse a count their fields cannot hold**, returning 0 and
  writing nothing, where they encoded it. `native_sdma_build_copy_linear` refuses a count of 0 or
  less, where 0 encoded a 4 MiB copy (COUNT 0x3FFFFF), and a count over 4 MiB, which wrapped to a
  short copy. `native_sdma_build_copy_tiled` refuses four kinds of value: an extent, linear pitch or
  copy size outside 1..16384 (a 0 encoded a 16384-element copy); a copy row wider than the linear
  pitch; a linear slice pitch below pitch × copy height (a 0 encoded 0xFFFFFFFF); and a slice pitch
  above 2^28, Mesa's bound for SDMA4's 28-bit LINEAR_SLICE_PITCH (such a pitch set the field's
  reserved bits). No in-tree caller passed such values, and a valid call's packet is unchanged.
  `native_tex_build_tiled_copy_packet` returns the tiled builder's result, and its header now
  documents the 0 (audit #293). **Migration:** The builders were documented to return 28 and 56.
  Check a direct call's result for 0, and use `native_sdma_build_copy_chained` for a copy over 4
  MiB. mabda's library callers already treat 0 as a failure. None of soorat, ranga, bijli or
  aethersafta calls these builders.
- **Configuring a WGPUSurface again supersedes the record on it** (`gpu_surface_configure`,
  `gpu_surface_configure_wgpu`): its unpresented frame is dropped before wgpu configures, every call
  then refuses it, and its release frees only its record. Only the newest record's
  `gpu_surface_release` releases the context's WGPUSurface, which is mabda's (the doc said the
  caller's). A context keeps live records on at most 16 WGPUSurfaces; a 17th is refused
  (`GPU_ERR_SURFACE_CONFIG`, recorded). Before, the first record released freed the surface under
  the others, and a stale one could free a new surface at its address: a use after free in
  wgpu-native (audit #49 / #59 / #90 / #55). **Migration:** Acquire and present through the newest
  record, and still release the older ones (they free only their record); after a reconfigure,
  `gpu_surface_create_wayland` is refused until the newest is released. Don't release a WGPUSurface
  handed to `gpu_surface_configure_wgpu` while the context holds it; one it no longer holds (another
  was handed in since) is yours again once its records are presented or released. Release a record
  before configuring a 17th WGPUSurface on one context.
- **`gpu_texture_release` and `gpu_render_target_release` refuse a wgpu surface frame**
  (`GPU_ERR_TEXTURE`, recorded). They freed its view and dropped its texture reference unreleased,
  so wgpu kept the frame acquired: the surface never presented again, and its next acquire or
  configure aborted. A frame released after its present, which returned 0, is refused too (audit #53
  / #61; also filed as #100). **Migration:** Don't release a surface frame: `gpu_surface_present`,
  `gpu_surface_resize` and `gpu_surface_release` drop it. Remove a release of one after its present,
  which now returns `GPU_ERR_TEXTURE`.
- **An Outdated frame is `GPU_ERR_SURFACE_OUTDATED`** (recoverable: resize, then acquire again) on a
  `gpu_surface_configure_wgpu` surface and through `surface_state_acquire`, as on a
  `gpu_surface_configure` surface. The older path read it as `GPU_ERR_SURFACE_LOST`, which
  `gpu_err_is_recoverable` refuses (audit #60). **Migration:** A caller that resized on
  `GPU_ERR_SURFACE_LOST` from these paths checks `GPU_ERR_SURFACE_OUTDATED`, or
  `gpu_err_is_recoverable`; a Lost or Error status is still `GPU_ERR_SURFACE_LOST`.
- **`wlc_pump` reads the compositor's socket without blocking** (libwayland's prepare_read, a poll,
  then read_events or cancel_read), so a loop that pumps without presenting sees close and answers
  ping; it only dispatched what the Vulkan WSI had read. Once the connection fails it returns -1,
  with the reason in `wlc_reason()`, and `wlc_window_closed` reads 1 for every window; a failed
  dispatch was dropped (audit #66). **Migration:** A loop that ends on `wlc_window_closed` (soorat's
  does) needs no change. Take -1 from `wlc_pump` as the connection lost: `wlc_disconnect`, then
  `wlc_connect` for a new one. Where libwayland lacks the read calls, the pump only dispatches and
  flushes, as before.
- **A native present whose page-flip wait fails has queued its frame all the same**, on AMD and
  NVIDIA: front and back swap once the kernel accepts the flip, and each flip carries its own
  user_data (a flip count over the FB id). The next `gpu_surface_acquire` waits for it (AMD, NVIDIA
  linear) and returns 0, `GPU_ERR_SURFACE_TIMEOUT` recorded, while it is in flight; a retried
  `gpu_surface_present` flips nothing new and returns 0 once it lands. Before, the next acquire
  handed out the framebuffer being flipped to, and a retry flipped it again and took the first
  flip's late event for its own (audit #240 / #258). **Migration:** On a 0 from a native
  `gpu_surface_acquire`, read `gpu_last_error()`: `GPU_ERR_SURFACE_TIMEOUT` means acquire again.
  After `gpu_surface_present` returns `GPU_ERR_SURFACE_TIMEOUT` its frame is queued: present again,
  which waits for it, or acquire the next frame. NVIDIA block-linear's acquire does not wait; its
  present does. A flip still unseen after 3 s of waits is dropped from the record, and if it is in
  fact still queued the next flip is refused (`GPU_ERR_DEVICE_REQUEST`).
- **A native present reports a lost DRM master as `GPU_ERR_SURFACE_LOST`, and a released or
  never-configured surface as `GPU_ERR_SURFACE_CONFIG`** (wgpu's answer for a present on an
  unconfigured surface), on AMD and NVIDIA alike. Both read as `GPU_ERR_ADAPTER_NOT_FOUND`, the
  errno table's code for a device that cannot be opened (audit #243; the released-surface half is
  also #251). **Migration:** A consumer that took `GPU_ERR_ADAPTER_NOT_FOUND` from a native
  `gpu_surface_present` as a lost master (a VT switch, a logind PauseDevice) checks
  `GPU_ERR_SURFACE_LOST`, and configures again once it has master back.
- **`native_kms_present` leaves the scanout record alone.** A completed flip wrote the FB it flipped
  to into the record's `fb_id`, the id `native_kms_release_scanout` removes, so after an odd number
  of flips a direct caller's release removed the other FB and leaked the scanout's own (the cause of
  4.4.0's double-buffer bug). The AMD surface no longer writes FB A's id back after every flip, and
  `programs/native_present_e2e.cyr` checks the record each frame (audit #260). **Migration:** A
  direct caller that read the record's `fb_id` after `native_kms_present` to learn which FB is on
  screen tracks that itself. None of soorat, ranga, bijli or aethersafta calls it.
- **A native AMD colour attachment must be 256-byte aligned** (CB_COLOR0_BASE takes the VA >> 8; the
  docs said 8-byte). A render pass refuses a misaligned one at begin and at draw (`GPU_ERR_TEXTURE`,
  recorded), and `native_render_pass_pm4_compose` returns -1 before writing, where the draw landed
  up to 255 bytes early. Every target and render-graph view mabda makes was already aligned (audit
  #297). **Migration:** Align a hand-built attachment's VA to 256 bytes; mabda's own targets and
  render-graph views need nothing.
- **The native AMD N-binding compute composer refuses more than 8 bindings.** GFX9's 16 USER_DATA
  registers hold 8 binding pairs, but the compiled dispatch allowed 16, so a 9th pair went into SH
  registers gfx9.json does not map. `native_pm4_build_compute_dispatch` and
  `native_pm4_build_compute_dispatch_topo` return 0 for a count outside 0..8, and a compiled
  dispatch with more than `GFX9_USER_DATA_MAX / 2` bindings is `GPU_ERR_OTHER` (audit #235).
  **Migration:** A compiled kernel already had at most 8 (`gfx9_abi_assign` refuses more). A
  hand-built shader record or a direct composer call with more is refused; its bindings past the 8th
  never reached the kernel.
- **`GFX9_EVENT_TYPE_CACHE_FLUSH` is 0x06**, gfx9.json's CACHE_FLUSH. It was 0x04, the timestamp
  event CACHE_FLUSH_TS, now `GFX9_EVENT_TYPE_CACHE_FLUSH_TS` (an EOP-form event, which needs an
  address). No mabda path emits either, so no stream changes; a test pins both, with the other five
  event ids, against gfx9.json (audit #234). **Migration:** Code that emitted
  `GFX9_EVENT_TYPE_CACHE_FLUSH` for the timestamp flush uses `GFX9_EVENT_TYPE_CACHE_FLUSH_TS`,
  through RELEASE_MEM or EVENT_WRITE_EOP with `GFX9_EVENT_INDEX_TS` and an address. No checked
  consumer uses either name.
- **A native NVIDIA surface configure asked for a size other than the connector's preferred mode**
  now returns 0 with `GPU_ERR_SURFACE_CONFIG` and both sizes in the message, as AMD has since 3.0
  (2026-04-30 HIGH-1). Since 4.0 it adopted the mode silently, so a consumer that asked for a larger
  size and filled it wrote past the framebuffer's mapping, and one that asked for a smaller one saw
  a sheared frame. The refusal message, shared with AMD, no longer names AMD (audit #422 / #469).
  **Migration:** Configure with the size `native_kms_first_connected_mode(card_fd, out)` reads (no
  DRM master needed), as on AMD; `programs/nvidia_surface_present_e2e.cyr` now does.
- **Native NVIDIA `gpu_texture_write` / `gpu_texture_read` take the AMD and wgpu length contract**:
  `n` must be the image's width × height × 4. A short `n` was taken, and a null pointer, `n <= 0`, a
  released texture or an `n` past the texture's size returned `GPU_ERR_TEXTURE`; each now returns
  `GPU_ERR_BUFFER`, as on AMD. A render target written or read through them has its rows copied at
  its 128-byte pitch; they were copied raw, which sheared the image (audit #491). **Migration:**
  Pass exactly width × height × 4 bytes, for a render target too (not its padded size), and expect
  `GPU_ERR_BUFFER` for a bad pointer, a wrong length or a released texture.
- **A compiled compute kernel with no bindings takes `bp = 0` on every backend**, as it takes a
  count-0 array. Native AMD and NVIDIA refused `bp = 0`, and NVIDIA read a count-0 array as a single
  (handle, va) pair, copying the 8 bytes after it into the kernel's parameter bank. A compiled
  NVIDIA module now always takes the count-prefixed array, so a single pair given for one with no
  bindings is refused as a count mismatch, as on AMD. The native refusals of `bp = 0`, and AMD's of
  a count mismatch (NVIDIA's already did), now record their reason (audit #476). **Migration:** For
  a compiled (SPIR-V) kernel with no bindings, pass `bp = 0` or a count-0 array on any backend; on
  NVIDIA give a compiled module the count-prefixed array at every count, never the single pair.
  Pre-compiled kernels (AMD's v3.0 shader, NVIDIA SASS that declares no binding array) still take
  the pair.
- **Native NVIDIA's v2 draw (`gpu_render_pass_draw`) returned `GPU_ERR_OTHER` for an instance count
  of 0 or more than 1**; it now returns `GPU_ERR_NOT_IMPLEMENTED`, as native AMD does and as
  `gpu_render_pass_draw_vertices` now does on both native backends (on NVIDIA it reached the same
  slot and returned `GPU_ERR_OTHER` too). Both native v2 draw slots now record why they refuse a
  vertex count below 1 (still `GPU_ERR_OTHER`) or an instance count other than 1 (audit #429 /
  #474). **Migration:** A caller that read `GPU_ERR_OTHER` from an instanced native NVIDIA draw
  reads `GPU_ERR_NOT_IMPLEMENTED`, as on AMD: native draws take one instance.
- **A bool `OpPhi`, bool-vector component or select value fed by an integer compare is refused on
  both native back ends.** An integer compare's result lives in a flag (SCC / VCC on AMD, a
  predicate on NVIDIA), not a register. AMD encoded the copy as `v_mov_b32 vN, 0`, so the code
  glslang's short-circuit `a && b` guarded never ran, and SM75 read RZ, so an `OpSelect` on such a
  phi gave its false value on every lane. AMD returns the new `CMP_ERR_UNALLOCATED_OPERAND` (89);
  SM75 refuses any operand with no register (`SM75_ERR_BAD_OPERAND`), as it already refused a branch
  on such a phi. (audit #412 / #331 / #363) **Migration:** Replace a short-circuit `&&` / `||` whose
  right side is not trivial with nested `if`s, or compute the condition as an integer (an `OpSelect`
  of 1 / 0 from each compare) and test that. Compiling the bool form natively is still open.
- **The native compilers refuse a buffer in DescriptorSet 1 or above** (`LOWER_ERR_DESCRIPTOR_SET`,
  36). The native binding ABI is one flat array filled from `@group(0)`, so (set 1, binding b)
  silently aliased (set 0, binding b). `gpu_compute_dispatch`'s doc and gfx9_abi.cyr's ABI block now
  say only set 0 exists. (audit #313 / #356) **Migration:** Declare every buffer in DescriptorSet 0
  (WGSL `@group(0)`, GLSL `set = 0`), each with its own binding. `gpu_compute_dispatch` binds group
  0 on wgpu as well; another group is a wgpu-only shape, bound through the compute tier's
  `gpu_compute_pass_set_bind_group`.
- **The native compilers refuse a workgroup size stated other than by `LocalSize`**
  (`LOWER_ERR_LOCAL_SIZE`, 37): `OpExecutionModeId LocalSizeId`, and a `WorkgroupSize` built-in that
  is not a constant equal to the `LocalSize` (glslang's `local_size_x_id` form). Both compiled as 1
  x 1 x 1 and ran a fraction of the invocations. `gpu_shader_error_name(-SHMOD_ERR_LOCAL_SIZE)` no
  longer names NVIDIA's limits: native AMD refuses an unlaunchable workgroup with that code too.
  (audit #314) **Migration:** Give the size as a literal `LocalSize` (GLSL `layout(local_size_x =
  64) in;`, not `local_size_x_id`). glslang's ordinary `WorkgroupSize` constant, equal to the
  `LocalSize`, still compiles.
- **A block whose member 0 carries a non-zero `Offset` (GLSL `layout(offset = 16)`) is refused**
  (`LOWER_ERR_MEMBER_OFFSET`, 39) by both native compilers. They addressed the runtime array from
  the block's start, N bytes low, with no error. (audit #316) **Migration:** Put the runtime array
  at byte 0 of its own block: native assumes std430 with the array first, as it does for
  `ArrayStride`.
- **An `OpAccessChain` whose base is not a bound buffer variable is refused at lowering**
  (`MIR_ERR_BAD_ACCESS_CHAIN`): a push-constant block, a Workgroup or Private variable, an
  undecorated StorageBuffer. Its binding came from the decoration row, so a shared-memory kernel
  failed late with a misleading code (`CMP_ERR_BINDING_RANGE` on AMD, `SM75_ERR_BAD_OPERAND` on
  NVIDIA), and GFX9 masked a Binding of 256 to binding 0, reading and writing the kernel's first
  buffer; its encoder no longer masks the binding to 8 bits either. (audit #315 / #334)
  **Migration:** Native has no Workgroup, Private or push-constant memory: keep such data in a bound
  storage buffer, or run the module on wgpu. A module that only declares a push-constant block still
  compiles.
- **A float-controls execution mode the target cannot honour is refused at module create**
  (`LOWER_ERR_FLOAT_CONTROLS`, 38): `DenormPreserve` 32 on AMD, which flushes f32 denormals;
  `DenormFlushToZero` 32 on NVIDIA, which keeps them; `DenormFlushToZero` 16 / 64 and
  `RoundingModeRTZ` on both. They were ignored. The constant folder now flushes f32 denormals on AMD
  as the hardware does (`1e-20f * 1e-20f` over two constants folded to a denormal where the runtime
  multiply gave 0). (audit #1017) **Migration:** Drop the mode: the module then gets its target's
  rule (AMD flushes f32 denormals, NVIDIA keeps them, both round to nearest even).
  `RoundingModeRTE`, `SignedZeroInfNanPreserve` and `DenormPreserve` 16 / 64 still compile on both.
- **A module with more than one GLCompute `OpEntryPoint` is refused** (`LOWER_ERR_ENTRY_AMBIGUOUS`,
  40; the new `@internal` `spirv_count_entry_points` counts them). `gpu_compute_dispatch` names no
  entry point: native compiled the first and dropped the rest, where wgpu refuses the module when it
  builds the dispatch pipeline. One GLCompute entry beside a Vertex or Fragment entry still
  compiles. (audit #321) **Migration:** One compute kernel per module: split a multi-kernel module
  into one module per kernel.
- **SM75 register allocation stops at R252** (`SM75_GPR_CAP` 253). The QMD's REGISTER_COUNT adds the
  two program-counter registers and must not pass 255 (NAK caps allocation at `255 -
  hw_reserved_gprs`), so a kernel that reached R253 / R254 compiled with a count of 256 / 257; it is
  refused with `SM75_ERR_REG_OVERFLOW` now. (audit #338 / #364) **Migration:** A kernel has R0..R252
  (126 f64 pairs) on NVIDIA: keep fewer values live at once, or split the kernel.
- **`gpu_render_pass_begin_desc` (wgpu) refuses attachments the pass cannot take**
  (`GPU_ERR_TEXTURE`, reason recorded): attachments that differ in sample count, and a resolve
  target of another format (exactly: an sRGB twin is refused, as WebGPU does) or size, of more than
  one level or layer, or not made to be rendered into. These began, and the pass failed at
  `gpu_render_pass_end` with `GPU_ERR_VALIDATION`, its frame lost. (audit #118) **Migration:** Give
  a pass's colour and depth attachments one sample count, and resolve into a single-level,
  single-layer view (`gpu_texture_view_attachment`) of a texture made to be rendered into, in the
  attachment's exact format and size. A refused begin returns 0.
- **`gpu_texture_release` / `gpu_render_target_release` refuse a wgpu surface frame**
  (`GPU_ERR_TEXTURE`, reason recorded, the frame untouched). They released its view and lost its
  acquired texture: `gpu_surface_present` then refused, and the next acquire aborted inside
  wgpu-native, the texture still acquired. (audit #100) **Migration:** Don't release a frame
  `gpu_surface_acquire_target` returned: `gpu_surface_present`, `gpu_surface_resize` and
  `gpu_surface_release` drop it. Such a release returned 0 and now returns `GPU_ERR_TEXTURE`.
- **`gpu_context_release` forgets the context.** A wgpu context's handles and backend are zeroed, so
  a later call on it is refused at its dispatcher, where it handed wgpu-native the released device,
  and a second release does nothing, where it released the handles again. The NVIDIA release zeroes
  the fd, channel and BO fields it frees: a second release closed the same fd number again, by then
  perhaps another context's. (audit #143) **Migration:** Release what a context made (buffers,
  textures, pipelines, surfaces) before the context: a release through a released wgpu context does
  nothing, so a child released after it stays allocated.
- **`gpu_buffer_create` refuses a size <= 0 on every backend** (reason recorded): a zero-length
  buffer, which WebGPU allows, now returns 0 on wgpu, as it always did on native. The wgpu create is
  error-scoped, so a buffer its validation refuses (past `maxBufferSize`) returns 0 with wgpu's
  reason, where it returned an invalid handle whose failure surfaced later. (audit #166)
  **Migration:** Don't create a zero-size buffer. Check `gpu_buffer_create` for 0;
  `gpu_last_error_message()` says why.
- **A lost wgpu device reports `GPU_ERR_DEVICE_LOST`, and a create's out-of-memory
  `GPU_ERR_OUT_OF_MEMORY`**, where both read as `GPU_ERR_VALIDATION`. wgpu-native v29 reports both
  as Validation: once wgpu-core lost the device (an out-of-memory or driver error in a create),
  every later create and command-buffer finish read as a validation error, and recovery keyed on
  `GPU_ERR_DEVICE_LOST` never ran on wgpu. A create's scope, `gpu_error_scope_pop`, `gpu_error_take`
  and the v2 read now match wgpu-core's message, a whole line. (audit #1011) **Migration:** On wgpu,
  expect `GPU_ERR_DEVICE_LOST` / `GPU_ERR_OUT_OF_MEMORY` from a create, `gpu_render_pass_end`,
  `gpu_error_scope_pop` and `gpu_error_take` where `GPU_ERR_VALIDATION` came back; a test for
  `GPU_ERR_VALIDATION` alone misses them. A lost device does not come back: stop using its context.
- **Buffer bindings reach wgpu with an explicit size (wgpu).** A bind group buffer entry bound to
  the end (size 0) and every `gpu_compute_dispatch` binding went as `WGPU_WHOLE_SIZE`, which wgpu
  turns into a `VK_WHOLE_SIZE` range over its padding: a 256-byte VERTEX | STORAGE buffer bound to
  the end showed shaders 260 bytes, the last 4 never initialized. Sizes are resolved against the
  buffer's, and `gpu_bg_buffer` refuses an offset that is not a multiple of 256,
  `gpu_bind_group_create` an offset at or past the buffer's end or a range past it,
  `gpu_compute_dispatch` a buffer of size 0, each `GPU_ERR_BUFFER` with the reason recorded; wgpu
  refused these in its own words. (audit #1007) **Migration:** Bind a buffer at an offset that is a
  multiple of 256 (`GPU_DYNAMIC_OFFSET_ALIGN`), with a range inside it, and check `gpu_bg_buffer`'s
  return: a refused entry is not added.
- **`gpu_render_pass_set_vertex_buffer` / `_set_index_buffer` (wgpu) refuse a window past the
  buffer's end** before wgpu (`GPU_ERR_BUFFER`, reason recorded), and an index buffer bound at its
  end. Such a window failed the pass at `gpu_render_pass_end`, dropping the frame, and an index
  buffer at its end reached Vulkan at an offset `vkCmdBindIndexBuffer` does not allow. (audit #1006)
  **Migration:** Keep a vertex or index window inside its buffer (size 0 still binds to the end),
  and bind an index buffer at an offset below its size.
- **`growable_buffer_update` returns -1 for a grow wgpu refuses, and keeps the old buffer.** It
  released the old buffer first and returned 1 with an invalid one in its place: a 160 MiB buffer
  asked for 170 MiB doubled past `maxBufferSize` into an invalid 320 MiB one that every later write
  went to. The new buffer is created, error-scoped, before the old one goes, and the doubling stops
  at 256 MiB. `rtb_build` and `depth_texture_new` likewise return 0 for what wgpu refuses (an
  unsupported format, a sample count the device does not grant), where they returned a target with
  an invalid attachment. (audit #181) **Migration:** Test `growable_buffer_update` for -1: nothing
  was written, and the old buffer, its capacity and its bind groups stay valid
  (`gpu_last_error_message()` says why). A test of `!= 0` reads -1 as a grow.
- **A consumer's error scope no longer sees what the context-less v2 creates refuse**:
  `compute_pipeline_new`, `rtb_build`, `depth_texture_new`, `growable_buffer_update` and the shader
  cache's compiles. Each now error-scopes its own creates and has no context to hand the error to,
  so a `gpu_error_scope_push` / `_pop` around one pops 0 where it popped wgpu's
  `GPU_ERR_VALIDATION`; the call's own return reports the refusal, its reason in
  `gpu_last_error_message()`, as for `render_pipeline_create_simple` since 4.3.0. (audit #170 / #181
  / #151) **Migration:** Test these calls' returns (0; -1 from `growable_buffer_update`) and read
  `gpu_last_error()` / `gpu_last_error_message()`, not a scope around them.
- **`gpu_surface_configure_native_kiosk` / `_native_logind` refuse a context that is not native AMD
  or NVIDIA** (`GPU_ERR_SURFACE_CONFIG`, reason recorded). On wgpu they reconfigured the context's
  WGPUSurface and returned a wgpu record as a native surface, and the logind entry kept the device
  and fd it took from logind; it now checks the backend and its configure slot before it asks logind
  for a device. (audit #254) **Migration:** On a wgpu context, configure with
  `gpu_surface_configure_wgpu`, `gpu_surface_create_wayland` or `gpu_surface_wayland_new`.
- **Every `rg_add_*` returns -1 on a built graph**, allocating nothing, until `rg_release` unbuilds
  it; 4.5.0 refused only `rg_node_reads` / `_writes` / `_queue` there. A node added after the build
  had no lifetime, wait or schedule batch: wgpu encoded it last, outside the sort, and native AMD
  dispatched it but drained only the scheduled queues, so it could outlive `rg_execute_mq`. The
  native executor also refuses a schedule made for another node count (`GPU_ERR_OTHER`, recorded,
  before any dispatch) (audit #388 / #417). **Migration:** Add every node and transient before
  `rg_build` / `rg_build_ctx`, or after `rg_release`. A node that uses a transient is added with 0
  where the handle goes and given it after the build: `rg_node_set_pass` (render), and the new
  `rg_node_set_bind_group` (compute) and `rg_node_set_copy` (copy). A rebuild after `rg_release`
  makes new transients, so set them again: on wgpu `rg_release` zeroes a copy node's handle to a
  transient it releases, so a copy not set again is refused at execute instead of reaching
  wgpu-native.
- **`rg_build` with a wgpu device checks every transient before creating any**: a buffer size <= 0
  or a usage bit past `WGPU_BUFFER_USAGE_QUERY_RESOLVE` (0x200) is `GPU_ERR_BUFFER`, a texture side
  outside 1 .. 8192 `GPU_ERR_TEXTURE_DIMENSION` (the u32 descriptor field made a texture declared
  0x100000040 wide 64 wide). If wgpu creates nothing for a transient, the build returns
  `GPU_ERR_OUT_OF_MEMORY` and releases what it made; it used to succeed. Each leaves the graph
  unbuilt with the reason recorded; `rg_build_ctx` passes the codes through on wgpu (audit #419).
  **Migration:** `rg_build` returned only 0 or 1 (a cycle): treat any non-zero result as a failure.
  A `GPU_ERR_*` result has its reason in `gpu_last_error_message()`; a cycle's 1 records none, as
  before. A zero-size transient buffer, which wgpu created, is now refused, as `gpu_buffer_create`
  and native AMD refuse one: give it a positive size. `rg_build(g, 0)` (no device) creates and
  checks nothing, as before.
- **Render-graph copy nodes default to `QUEUE_KIND_TRANSFER`** (`rg_add_copy_buf_buf`,
  `rg_add_copy_tex_buf`), the SDMA ring native AMD copies on. They defaulted to GRAPHICS, where
  native AMD refused every copy with `GPU_ERR_TRANSFER` and stopped the graph. wgpu's command stream
  is unchanged; `rg_node_queue_get`, the `rg_schedule_*` accessors, `rg_node_batch_idx` and
  `rg_to_dot` report TRANSFER for a copy node (audit #420). **Migration:** A copy no longer needs
  `rg_node_queue(g, node, QUEUE_KIND_TRANSFER)` to run on native AMD; a graph that sets it is
  unchanged. Code that reads a copy node's queue, or the schedule's batches and fence edges, sees
  TRANSFER. To keep a copy on GRAPHICS, call `rg_node_queue(g, node, QUEUE_KIND_GRAPHICS)` before
  the build; native AMD still refuses a copy there.
- **`rg_build` / `rg_build_ctx` on wgpu error-scope each transient's creates, and refuse a transient
  texture usage bit past `RENDER_ATTACHMENT` (0x10).** A create wgpu refuses (a buffer past
  `maxBufferSize`, a texture usage of 0, a format and usage wgpu does not pair) still built with
  result 0. wgpu hands back a handle even for a create it refuses, so the error waited in the
  launcher's uncaptured record and the frame was lost at `rg_execute`'s finish. The build now fails
  with the code the scope caught (`GPU_ERR_VALIDATION`, or `GPU_ERR_DEVICE_LOST` /
  `GPU_ERR_OUT_OF_MEMORY` when wgpu's message says so), with its reason in
  `gpu_last_error_message()`. It releases what it made and leaves the graph unbuilt. Transients are
  created in the order they were added, so those after the refused one are never created.
  `rg_build_ctx` also notes the code on an error scope open on its context. With a launcher older
  than 4.3.0 (no scope slots) the creates run unscoped, as before. A texture usage bit past 0x10
  (webgpu.h's `TransientAttachment` 0x20, wgpu's native bits, or a bit nothing defines) is refused
  before anything is created: `GPU_ERR_TEXTURE`, with the reason recorded. Such a bit used to reach
  wgpu-native's texture create, which aborts the process on a usage bit it cannot convert. The
  transient descriptors are on the stack: the v2 builders bump-allocated 48 bytes for each buffer
  and 144 for each texture on every build (audit #387). **Migration:** A `gpu_error_scope_push` /
  `_pop` around a plain `rg_build` now pops 0 where it popped wgpu's `GPU_ERR_VALIDATION`: test
  `rg_build`'s result and read `gpu_last_error_message()`, or build with `rg_build_ctx`, whose
  context's scope still sees the error. Give a transient texture only the usages mabda names
  (`WGPU_TEXTURE_USAGE_COPY_SRC` to `WGPU_TEXTURE_USAGE_RENDER_ATTACHMENT`, 0x01 to 0x10).
- **On native AMD `gpu_ctx_supports_format` answers per format**, as `native_texfmt_sampleable`
  (which the native sampleable create uses) does: BC6H, which native AMD cannot sample, answers 0;
  BC1 / BC3 / BC4 / BC5 / BC7 and the BC1 / BC3 / BC7 sRGB ids still answer 1. A BC6H DDS or KTX2
  there is now refused with `GPU_ERR_FORMAT_UNSUPPORTED` before anything is created. A 2D one loaded
  as storage that could not be sampled, and an array or cube failed at create as `GPU_ERR_TEXTURE`
  (audit #127). **Migration:** Sample BC6H on wgpu; native AMD BC6H sampling is open work
  (`docs/development/roadmap.md`, "BC6H sampling"). To hold BC6H blocks as storage on native AMD,
  create the texture with `gpu_texture_create_2d_fmt_mipped` and write its levels with
  `gpu_texture_write_level`.
- **A volume (3D) DDS or KTX2 is refused** as `GPU_ERR_FORMAT_UNSUPPORTED`: a DDS with caps2 VOLUME,
  or DDSD_DEPTH and a depth past 1, or a DX10 `resourceDimension` of texture3D or buffer, and a KTX2
  with a pixelDepth past 1. A volume DDS loaded as a 2D texture of its first depth slice (a mipped
  one uploaded its next slices' bytes as its mip levels), and the load reported success; a volume
  KTX2 failed as `GPU_ERR_CONTAINER_PARSE`. A DX10 `resourceDimension` past 4 is now
  `GPU_ERR_CONTAINER_PARSE` (audit #126 / #134). **Migration:** mabda has no 3D texture. Write the
  slices as a single-level 2D array (DX10 `arraySize`, KTX2 `layerCount`), which the loaders take,
  or upload them with `gpu_texture_create_2d_array` and `gpu_texture_write_layer_level`. A DX10
  header's `resourceDimension` must be 0, 2 or 3 (3 is texture2D).
- **KTX2 and DDS containers map RGB10A2, R8 and R16F** (VkFormat 64 / 9 / 76, DXGI 24 / 61 / 54),
  and the legacy DDS FourCCs 'ATI1' / 'BC4U' load as BC4 and 'ATI2' / 'BC5U' as BC5 ('BC4S' / 'BC5S'
  stay refused). All were refused as unmapped (`GPU_ERR_FORMAT_UNSUPPORTED`). The three formats load
  on wgpu; native AMD, which has no T# for them, and NVIDIA refuse them before anything is created
  (audit #141). **Migration:** `mabda_texfmt_from_vk_format` / `mabda_texfmt_from_dxgi_format`
  return these ids for those numbers instead of -1. A consumer that mapped them itself can drop its
  mapping; one that relied on the refusal reads `gpu_texture_format` after the load.
- **On wgpu, `gpu_buffer_create` returns 0 for a buffer it does not make.** A buffer wgpu refuses
  (past the default 256 MiB `maxBufferSize`) is released and 0 returned, wgpu's reason recorded and
  reported to an error scope open on the context; it came back as an invalid buffer whose writes
  reported success. A size <= 0 and a usage bit WebGPU does not define (0x400 and up; from 0x1000
  wgpu-native aborted) are refused before wgpu, by `gpu_buffer_create` on every backend (the reason
  recorded) and again in the wgpu slot, so a 0-byte buffer, which WebGPU allows, is refused on wgpu
  as on native. (audit #77 / #92) **Migration:** Ask for at least one byte and test the handle for
  0, as on native; gpu_last_error_message() says why. An out-of-memory error, which the create's
  Validation scope does not catch, still leaves an invalid buffer for gpu_error_take.
- **`growable_buffer_new` returns 0, the reason recorded, for a capacity <= 0, a usage bit past
  `WGPU_BUFFER_USAGE_QUERY_RESOLVE`, or a buffer wgpu refuses** (its create is error-scoped, in a
  scope of its own). It returned its record whatever happened, holding the refused buffer's invalid
  handle, and an undefined usage bit aborted the process inside wgpu-native. A 0 is safe to pass on:
  the accessors answer 0 and `growable_buffer_update` returns -1. (audit R1-20) **Migration:** Test
  growable_buffer_new's result for 0; gpu_last_error_message() says why. An error scope a consumer
  has open around the call no longer sees wgpu's refusal: read gpu_last_error().
- **`texture_create_rgba8` and `texture_create_render_target_rgba8` are error-scoped** like the
  other v2 builders: a texture wgpu refuses is released and 0 returned, with wgpu's reason in
  `gpu_last_error_message()`, where the refused handle came back looking valid. The scope is mabda's
  own, so an error scope a consumer has open around them no longer sees that refusal. (audit R1-19)
  **Migration:** Test the handle for 0 and read gpu_last_error() / gpu_last_error_message(); a
  gpu_error_scope_pop around these calls returns 0 for their refusals.
- **A KTX2 or DDS load on a backend with no create or level upload for its shape fails
  `GPU_ERR_FORMAT_UNSUPPORTED`, before its levels are read**, the reason recorded. On NVIDIA, which
  has no sampleable, mipped, array or cube create, an RGBA8 container passed the format gate, had
  its levels checked, and failed at create as `GPU_ERR_TEXTURE`. (audit #1039) **Migration:** Treat
  GPU_ERR_FORMAT_UNSUPPORTED from gpu_texture_load_ktx2 / gpu_texture_load_dds as "this context
  cannot load the file", as for a format it cannot sample; on NVIDIA that is every container.
- **A KTX2 BC1_RGB file (vkFormat 131 / 132) whose three-colour block uses index 3 is refused**
  (`GPU_ERR_FORMAT_UNSUPPORTED`, reason recorded, the texture released). mabda loads BC1_RGB as BC1,
  which reads that texel as transparent black where BC1_RGB's is opaque black, so it sampled
  transparent on wgpu and native AMD. Each level is checked before it is written; every other
  BC1_RGB file loads as before, and DDS (punch-through BC1 by definition) is unchanged. (audit
  #1038) **Migration:** Re-encode such a texture without index 3 in its three-colour blocks
  (four-colour blocks only), or ship it uncompressed, until mabda has BC1_RGB format ids.
- **A KTX2 file with levelCount 0** (its base level only, the rest to be generated): with a
  block-compressed format, which KTX2 forbids, it is refused (`GPU_ERR_CONTAINER_PARSE`, reason
  recorded) where it loaded as one level; an uncompressed 2D one loads on wgpu as its full chain,
  level 0 written and the rest generated (RGBA8, BGRA8, their sRGB twins, RGBA16F). Elsewhere it
  still loads its one level. (audit #1040) **Migration:** Re-export a compressed levelCount-0 file
  with its levels. On wgpu an uncompressed one now comes back mipped; a consumer that generated its
  levels itself after the load can stop.
- **Removed the unused `mabda_wgsl_downsample_2x2` and `_wgsl_append`** (`src/backend_wgpu.cyr`,
  @internal): wgpu mip generation has been a render blit since 4.3.1, nothing ran that shader, and
  its comment claimed the wgpu generate slot did. (audit #87) **Migration:** None needed: nothing in
  mabda or the checked consumers (soorat, ranga, bijli, aethersafta) called them, and an @internal
  name is not API (ADR 005). Mips come from gpu_texture_generate_mipmaps.
- **`sampler_descriptor` and `blend_state_new` return 0, and `blend_state` returns
  `GPU_ERR_PIPELINE`, for an unknown preset.** Each records `GPU_ERR_PIPELINE` with the reason
  before anything is allocated, and `blend_state` leaves `dst` untouched. `sampler_descriptor`
  handed back an all-zero descriptor (`maxAnisotropy` 0), which wgpu refused at the sampler create,
  a later and unrelated call. `blend_state` wrote nothing and returned 0, and `blend_state_new`
  handed back 24 zero bytes, which wgpu blends as opaque; neither reported an error. With the heap
  exhausted, `sampler_descriptor`, `blend_state_new` and `wgpu_sampler_descriptor_from_intent`
  return 0, where they stored through address 0 (audit #221). **Migration:** Check
  `sampler_descriptor` and `blend_state_new` for 0 before passing the result to wgpu:
  `wgpuDeviceCreateSampler` takes a NULL descriptor as a default sampler, and a colour target with
  no blend state does not blend. Test `blend_state`'s return (0 or `GPU_ERR_PIPELINE`). The Blend
  Modes example in `docs/guides/usage.md` notes `blend_state_new`'s 0.
- **`gpu_surface_configure_wgpu` takes a wgpu context only.** Any other context (native AMD, NVIDIA,
  or a backend with no kind) is refused before anything is stashed, with `GPU_ERR_SURFACE_CONFIG`
  and the reason recorded. This mirrors the native entries' check (#254). On a native AMD or NVIDIA
  context it ran the native modeset on the card fd that a live kiosk or logind surface had left on
  the context, a second modeset on that card. It then returned that native surface as the wgpu one
  and left the WGPUSurface on the context. A kiosk configure that the backend refuses no longer
  leaves the caller's card fd stashed on the context; the logind entry already cleared it (audit
  #242). **Migration:** On a native AMD or NVIDIA context, configure with
  `gpu_surface_configure_native_kiosk` or `_native_logind`. A stand-in context handed to
  `gpu_surface_configure_wgpu` needs a backend of kind `BACKEND_KIND_WGPU` (`backend_set_kind`).
- **`gpu_buffer_write` / `gpu_buffer_read` refuse a null buffer with `GPU_ERR_BUFFER` on every
  backend**, with the reason recorded, before the backend is reached. Native AMD and NVIDIA answered
  `GPU_ERR_OTHER` and wgpu `GPU_ERR_BUFFER`, so a caller that branched on the code saw two values
  for one mistake. The calls' docs now say where the backends differ. On wgpu a write's `off` and
  `n` must be multiples of 4 and a read is at most 256 MiB; native takes any byte size and has no
  read cap. wgpu's refusal of an unaligned write now records why, since the same write passes on
  native (audit #472). **Migration:** On native AMD / NVIDIA, match `GPU_ERR_BUFFER`, not
  `GPU_ERR_OTHER`, for a null buffer. Keep a buffer write that must run on both backends 4-byte
  aligned.

### Deprecated
- **`native_cs_submit` (the BO-list-by-handle CS submit), `native_bo_create_vram` and
  `native_probe_device`**: nothing in mabda, its programs or its consumers calls them. They stay in
  4.5.3 with their 4.5.2 behaviour (a VRAM BO still asks for CPU_ACCESS_REQUIRED); removing them
  waits for v5.0 at the earliest (roadmap, "Removals 4.5.3 deprecated") (audit #280).
- **A native AMD mipped texture's whole padded chain as `gpu_texture_write` / `gpu_texture_read`'s
  `n`.** Both calls move layer 0, level 0, with `n` that level's tight size
  (`mabda_texfmt_data_size`), on every backend; native AMD refused that size for a mipped texture
  and took only the whole chain, every level padded to 256 bytes. The chain size is still taken in
  4.5.3, native AMD only (audit #473).
- **`GFX9_CB_COLOR_CONTROL_NORMAL` (0xCC)** is not a CB_COLOR_CONTROL register value, whatever its
  name says: 0xCC is the ROP3 field's COPY, now also named `GFX9_CB_ROP3_COPY`, and written to the
  register it decodes as CB_DECOMPRESS with degamma on and ROP3_CLEAR. The register value is
  `GFX9_CB_COLOR_CONTROL_NORMAL_COPY` (0xCC0010), which the pipeline composer emits and its test now
  decodes field by field. No library path, program or checked consumer reads the old name (audit
  #305 / #289).
- **`native_pm4_context_control` and `IT_CONTEXT_CONTROL`** are unused, kept only so the bundle's
  names stay put (removal: the roadmap's "Removals 4.5.3 deprecated"). The function's doc told
  callers to emit a CONTEXT_CONTROL at the start of every IB, but amdgpu writes one before every GFX
  submission, and a second one in the IB left the 2026-05-12 hang unchanged. A test pins that no
  render stream carries one (audit #237 / #300).
- **`GFX9_EXEC_SAVE_SGPR` and `gfx9_reg_lastuse`** (`@internal`) are deprecated: nothing has read
  the constant since 4.4.0 replaced the single saved-EXEC pair with a stack of them, and nothing has
  ever called the function. They stay in this patch release because the dist bundle exports them;
  removing them, a breaking change, is the maintainer's call. (audit #362)
- **19 unused wgpu FFI helpers and the `WGPUCallbackMode` / `WGPURequestStatus` enums** (all
  @internal), several of which cannot work through the launcher: a callback info goes to wgpu by
  value, and slots 26 and 29 take a label string. The builders `wgpu_instance_descriptor`,
  `wgpu_request_adapter_options`, `wgpu_callback_info`, `wgpu_queue_descriptor`,
  `wgpu_device_descriptor`, `wgpu_device_descriptor_set_lost_callback`,
  `wgpu_command_encoder_descriptor`, `wgpu_texture_descriptor_mipped`,
  `wgpu_texel_copy_texture_info_layer`, `wgpu_command_buffer_descriptor`,
  `wgpu_buffer_map_callback_info`, `wgpu_request_adapter_callback_info` and
  `wgpu_request_device_callback_info`; the wrappers `wgpu_create_instance`,
  `wgpu_instance_process_events`, `wgpu_request_adapter_sync`, `wgpu_request_device_sync`,
  `wgpu_device_get_queue` and `wgpu_buffer_destroy`. All remain in 4.5.3; the two request helpers no
  longer allocate 8 bytes a call. (audit #36)

### Fixed — native AMD: queues, sync, resources and the render path
- **Native AMD submits own their IB slice until its job is done.** The GPU fetches an IB when the
  job runs, but only the render-graph executor rotated the 16 slices: submits outside it
  (`gpu_compute_dispatch` on a current queue, `gpu_buffer_copy`, `gpu_render_pass_draw`, the tiled
  texture copies) shared one, so a queued job could run the next one's PM4. A submit now waits out
  its slice's last job or refuses, changing nothing, and a textured draw keeps its descriptor block
  in its own slice. `GPU_CONTEXT_SIZE` 208 → 216. HW gate: `make test-native-queue-burst-e2e` (audit
  #156, HIGH; #188).
- **Native AMD reuses a released GPU VA range for any create that fits**, not only one of the same
  size: a create takes the smallest listed range that holds it, a release merges with its free
  neighbours (or, when it ends at its region's cursor, moves the cursor back), and render targets
  keep their own list. Churning objects of varying sizes (images, per-operation buffers) ran the 2
  GiB texture / buffer region or the 256 MiB target region out with nothing live. A full region in
  `gpu_texture_generate_mipmaps` is now `GPU_ERR_OUT_OF_MEMORY` with the reason recorded, not a bare
  `GPU_ERR_OTHER` (audit #266).
- **A native AMD texture bound into two render passes samples in each with that pass's own sampler
  and array layer.** The bind wrote both into the texture's one descriptor block, so a render graph,
  which binds every node's pass before it runs, drew the first pass with the second bind's filter,
  wrap mode and layer. The bind now records them on the pass and the draw builds its block in its
  own IB slice; a 0 or invalid sampler samples with the texture's create-time POINT / CLAMP (wgpu
  reads a 0 sampler as POINT / CLAMP too). `NATIVE_PASS_STRUCT_SIZE` 40 → 56 (audit #303).
- **Native texture uploads and readbacks copy with `gpu_copy_bytes`**: on AMD `gpu_texture_write`,
  `gpu_texture_write_level`, `gpu_texture_write_layer_level` and `gpu_texture_read` (so every PNG /
  JPEG / DDS / KTX2 load), the tiled copies' staging and the draw's 968-byte pipeline-block splice,
  and NVIDIA's texture write and read. 4.3.0 moved only the buffer paths off the stdlib byte loop:
  these ran about 7.5x slower (a 1080p RGBA8 upload took about 13 ms on the Cezanne) (audit #265).
- **Native AMD `gpu_texture_generate_mipmaps` is correct for non-power-of-two and non-square
  chains.** The kernel addresses a source exactly twice its level's width: an odd source width
  sheared every row, a source one texel wide or tall was read past, and the call returned 0. Such a
  level is now box-filtered on the CPU through the chain's mapping with the kernel's arithmetic ((a
  + b + c + d) >> 2 a channel); square power-of-two chains dispatch as before, and the kernel's BO
  is made at the first GPU level, so a chain with none makes no BO and submits nothing (audit #159).
- **Native AMD `gpu_texture_generate_mipmaps` waits for the context's queued GPU work before its
  first level.** It waited for nothing, so a level 0 still being written by queue-targeted work
  could race the first downsample dispatch (amdgpu does not order one VM's rings). A failed wait is
  returned with its reason, and nothing is dispatched or written (audit R1-8).
- **The native AMD mipped texture creates give their texture VA range back when the BO create or map
  fails**, as the single-level creates have since the 2026-07-01 audit (M3).
  `gpu_texture_create_2d_rgba8_mipped`, `gpu_texture_create_2d_fmt_mipped` and the DDS / KTX2 /
  mipped PNG / JPEG loads behind them kept the chain's span of the context's 2 GiB texture region on
  every failure (audit #161).
- **Native AMD render passes take their record from a pool and give it back at
  `gpu_render_pass_end`.** Every begin allocated a 40-byte record that nothing gave back, so a frame
  loop grew the heap by one record a pass; 1000 begin / end pairs now allocate nothing once warm. A
  second end, or a record no begin issued, is refused by the pool (audit #41 / #471).
- **The native DRM nodes open close-on-exec and never as fd 0, 1 or 2**: the render node
  (`native_open_render_node`, so every AMD and NVIDIA context) and NVIDIA's card-node scan
  (`native_nv_open_card_node`), as libdrm and Mesa open them. A consumer that forked and exec'd
  handed the child its DRM file (GEM handles, GPU VM, contexts), and a node opened as fd 0 with
  stdin closed read as "no fd": the context refused every queue and never closed it (audit #190).
- **Native AMD object records come from record pools, as wgpu's have since 4.5.2.** Buffers,
  textures, compiled shader modules, render targets and pipelines give their record back at release,
  and a failed create gives it back too, so create / release churn no longer grows the heap (ranga
  makes a parameter buffer per operation). As on wgpu, a released handle reads zeros through the
  pool's 16-release quarantine and can name a newer object after it (audit #164).
- **`gpu_context_release` on native AMD frees the context's stub BO and zeroes what the record
  held.** The stub's CPU mapping kept the DRM file, the GPU VM and the BO alive until the process
  exited, once per context created and released, and a second release closed the same descriptor
  number again, by then perhaps another context's; it now does nothing (audit #162).
- **A native AMD render target handed to a texture slot (as wgpu allows) reads as a linear,
  unsampleable, single-layer surface**, and `gpu_texture_release` of one releases it as a target:
  its VA goes back to the target region and its record to its pool. The texture slots read and wrote
  a 48-byte target record at the texture's +48..+63, past its end: `gpu_render_pass_bind_texture`
  took a descriptor VA from there, and the release made its unmap span from it and zeroed it.
  `NATIVE_RT_STRUCT_SIZE` 48 → 64 (`NATIVE_TEX_STRUCT_SIZE`), the texture-only fields zero (audit
  #200).
- **A native AMD draw whose bound texture was released after `gpu_render_pass_bind_texture` is
  refused** with `GPU_ERR_TEXTURE`, the reason recorded, as wgpu's draw refuses a released view. It
  went out as a textured draw whose shader loaded its descriptor from GPU address 0, and reported
  success. The bind stays on the pass, so each later draw of it is refused too until a live texture
  is bound (audit #206).
- **A native AMD texture bind lasts for its pass, as on wgpu.** Each draw cleared it, so a render
  graph run a second time (it replays the passes it was given) drew its sampling nodes untextured,
  the textured shader reading a stale descriptor pointer, and `rg_execute_mq` returned 0. A pass
  begins with no bind (audit #415).
- **The native AMD render pipeline create refuses a compiled (SPIR-V) module** with
  `GPU_ERR_PIPELINE` and the reason, before any ioctl. It packed the module record as a pre-compiled
  (handle, va) pair, so the create succeeded and only the draw failed, its BO list refused and
  reported as `GPU_ERR_ADAPTER_NOT_FOUND` (audit #270).
- **A native AMD `gpu_shader_module_create_spirv` given a null pointer returns 0 with
  `SHMOD_ERR_NULL_WORDS`** (under 20 bytes, `SHMOD_ERR_TOO_SHORT`) instead of faulting: the f64
  probe read the module before those checks. Native f64 has been on since F.7, so the probe no
  longer scans the module (audit #163).
- **On native AMD, `gpu_last_shader_error()` names a module create that ran out of context VA
  `SHMOD_ERR_VA_ALLOC`** (it read `SHMOD_ERR_ISA_TOO_BIG`), and `gpu_buffer_create` no longer
  overwrites it: 4.1.0 put the module's VA stamp in the buffer create, which set it on every call,
  even a successful one (audit #160).
- **`native_tiled_geometry` and `native_tex_tiled_params` return -1 with the output zeroed for what
  addrlib's Block256_2d cannot describe.** A 32-byte element divided by a zero block side (SIGFPE),
  a 12-byte one took the 8-byte block, and a block count of 0, or one so large the size wrapped to
  0, gave a size of 0 with success. `_native_align_up` returns 0 for a non-positive alignment
  instead of dividing by it. In-tree callers are unchanged (audit #1013).
- **The native texture release unmaps `native_texture_va_span(tex)`**, the span the context's free
  list gets back; it repeated that arithmetic, which could drift and list a range other than the one
  unmapped. A test pins the span (a sampleable texture's runs past its T# and S#) and that the
  release clears the descriptor VA, so a released texture does not bind (audit #272, regression
  check RG-21).
- **Native AMD render-target and render-pipeline creates record why they return 0.** An odd side is
  `GPU_ERR_TEXTURE_DIMENSION` before any VA or record is taken (`gpu_render_target_create` took and
  rolled back a VA, then returned a bare 0); a full target VA region, a failed BO create or map, a
  failed DEV_INFO query and a failed pack record theirs. A refused target create gives its record
  back, where each left one on the heap (audit #205 / #45 / #269).
- **Native AMD texture and buffer creates record why they refuse**; no return value changed. A
  mipped cube is `GPU_ERR_NOT_IMPLEMENTED` (native cubes are single-level, and
  `gpu_texture_create_cube`'s default `mip_count` 0 asks for the full chain, as its doc now says); a
  format with no T#, or one native does not sample (BC6H, ETC2, ASTC), `GPU_ERR_FORMAT_UNSUPPORTED`;
  a full VA region `GPU_ERR_OUT_OF_MEMORY`; a failed BO create or VA map the `GPU_ERR_*` its errno
  maps to (audit #193 / #475).
- **The native AMD surface configure records why it failed** past its size guards: no card or render
  fd, KMS discovery (MODE_GETRESOURCES refused), and the second framebuffer with its stage (BO,
  PRIME or ADDFB2), each `GPU_ERR_SURFACE_CONFIG`. They returned a bare 0; the modeset has recorded
  its reason since 4.4.0 (audit #245 / #269).
- **Native AMD `gpu_render_pass_bind_texture` records why it refuses a texture with no T#** (a
  storage texture, a mip chain, or a released texture); it returned a bare `GPU_ERR_TEXTURE` (audit
  R1-6).
- **The native AMD texture writes (whole, per level, per layer), the read and the tiled copy under
  them record the reason for every refusal**, the codes unchanged, so a loader passing one through
  no longer leaves an older call's message in `gpu_last_error_message` (audit R1-7).
- **The wgpu texture readback records why it refuses.** `gpu_render_target_read` and
  `gpu_texture_read` (one slot) record a reason for each refusal, the codes unchanged: a byte count
  other than the level's size, a compressed format, a level or layer past the texture, a null or
  negative argument, a failed staging map. They left an older error's message there (audit R1-16).
- **Tests: the native format-mipped, buffer and RGBA8 create guards are pinned by what a create past
  them would leave**, a recorded refusal or a reserved VA, each beside a valid-create control; the
  old asserts passed with the guard deleted. NVIDIA's RGBA8 texture-create slot records its size
  refusal (`GPU_ERR_TEXTURE_DIMENSION`, a side outside 1..8192) where it returned a bare 0, the same
  as a failed BO; `gpu_texture_create_2d_rgba8` refuses such a size before the slot, with
  `GPU_ERR_TEXTURE` (audit #1028).
- **A native ioctl a signal interrupts is issued again** (`_mabda_ioctl` through
  `_native_ioctl_retry`), as libdrm's `drmIoctl` does. A syncobj wait that returned -EINTR (a
  consumer handler installed without `SA_RESTART`) was reported as `GPU_ERR_OTHER` while its job
  still ran, and an interrupted CS submit failed the same way; it queued nothing, so the retry
  cannot submit twice. The waits' absolute deadlines bound the retry, and -EAGAIN is not retried
  (audit #277 / #465).
- **`native_drm_version` checks the driver-name length a node reports before it sizes a buffer** (at
  most 64 bytes, else -EINVAL; a failed alloc is -ENOMEM). A reply of 2 GiB or more made `alloc`
  return 0 and the memset fault, during a device probe or the NVIDIA card-node scan. After the
  second pass the length is clamped to the buffer and the pointer restored, and a failure leaves the
  struct zeroed (audit #225).
- **The native SDMA texture copy keeps the kernel's errno when its syncobj cannot be created** (a
  clock failure is -EINVAL). Both returned -1, which the errno map read as -EPERM, so a tiled
  texture write or read reported `GPU_ERR_ADAPTER_NOT_FOUND` (audit #488).
- **Out of host memory no longer faults three paths**: `queue_new` returns 0, so both queue_get
  fillers' cleanup runs (native's destroys the syncobj it made); `gpu_timestamps_new` builds its
  descriptors on its stack (they were allocated unchecked, 128 bytes a call) and, when its 56-byte
  record cannot be allocated, releases its query set and buffers and returns
  `Err(GPU_ERR_OUT_OF_MEMORY)`; `gpu_err_new` falls back to one static record (shared, the latest
  error wins), so an Err made with the heap exhausted is still an Err. All three stored through
  address 0 (audit #231).
- **The v2 releases take a null pointer**: `uniform_buffer_release`, `storage_buffer_release`,
  `texture_release`, `surface_state_release` and `gpu_timestamps_release` return 0 for one, as every
  v3 release does. They read through it first, so the 0 that a failed `texture_from_rgba` or a
  refused `surface_state_new` returns faulted (audit R1-21).
- **`gpu_timestamps_map` records that its mapping is live.** While it is, `gpu_timestamps_resolve`
  returns `GPU_ERR_BUFFER` with the reason and encodes nothing (its copy into the mapped buffer made
  the next submit abort the process on wgpu-native v29), and a second map is refused; an unmap with
  nothing mapped does nothing (it unmapped an idle buffer, a wgpu validation error), and a release
  unmaps first (audit #1009).
- **`gpu_timestamps_map` polls the device the timestamps were created on** (0 means that one;
  another device is refused, with the reason recorded), and **`wgpu_buffer_map_sync` aborts a map
  whose callback has not run** while its status word is still live. Polling a device that did not
  own the buffer left the map pending, and its callback later wrote through a dead stack slot. No
  launcher change (audit #1012).
- **Native submits take their wait deadline from one helper (`_native_deadline_ns`)**, and the
  compute dispatch paths no longer zero the PM4 scratch before each build: the composers write every
  dword they return, and only the stream's bytes are staged into the claimed slice, with
  `gpu_copy_bytes` (audit #195).
- **The one-binding native compute drivers are the N-binding ones at n = 1**:
  `native_compute_dispatch_cached` and `native_compute_dispatch_cached_timeline` wrap
  `native_compute_dispatch_cached_n` and `native_compute_dispatch_cached_n_timeline`, the RGBA8
  texture-create slots go through the format slots, and one helper (`_native_bo_list_in`) builds the
  inline BO-list header, about 170 duplicated lines removed. The ioctl payloads and the texture
  records are unchanged (audit #196).
- **`native_ctx_check_reset`'s slow path has CPU coverage**: it takes its reset query through
  `_native_ctx_check_reset_with`, so the 1 s threshold, the 100 ms settle and the second query are
  pinned. The assertion labelled "slow path" had taken the fast path (audit #276).
- **Tests: the native create guards are pinned by what a create past them would leave.** The
  2D-array, cube and sampleable-create guard tests ran on fd 0 or 1, where GEM_CREATE fails too, so
  they passed with the guard deleted; on fd -1 they check the recorded reason, an untouched VA
  cursor and free list, and the tiled span a BC1 64x64 array (0x50000) or cube (0x70000) takes. A
  target past 8192, and a tiled copy taking no texture VA, are tested (audit #197 / #1027,
  regression checks RG-15 / RG-23).
- **Tests: the native dispatch, draw and copy guards are checked with every other argument valid**,
  on fixtures the call would run on: the compiled dispatch's binding count and LocalSize, the draw
  slot's vertex count (a refusal stages nothing), the buffer copy's source bound, the
  compute-dispatch and texture write / read null arguments, the shader-module create's reasons, and
  the queue's pending-wait refusals. Each old assert passed with its guard deleted, a later check
  returning the same code (audit #1026 / #1029 / #1030 / #1031 / #1033 / #1043).
- **Tests:** the native AMD surface release's close of a logind-owned master fd (the 2026-06-14
  HIGH-2 fix) is pinned, with a second release a no-op and a kiosk fd left open
  (`test_native_surface_release_master_fd`), and so are the arguments the render tier's descriptor
  pipeline create hands its slot (`test_native_rtier_pipeline_create_desc_args`) (audit #273).
- **Tests:** the render tier's `first_instance` refusal is pinned on both native backends, its
  reason recorded over an older error, and NVIDIA's `first_vertex` too
  (`test_native_rtier_draw_offsets`); only AMD's `first_vertex` was tested (audit #268).
- **The 2026-06-14 MED-5 and LOW-6 timestamp fixes have CPU assertions**: a null query set, resolve
  or read buffer in `gpu_timestamps_new` releases what it made and returns Err, and the resolve and
  the map clamp a negative or oversized query count (`test_timestamps_new_create_failures`,
  `test_timestamps_count_clamps`) (audit #229 / #406).
- **The phase0 timestamp gate no longer hides a missing feature**: on an adapter with
  TIMESTAMP_QUERY a device without it fails instead of printing SKIP, and the timestamps must carry
  a positive finite period, exactly 10 ns a tick on the Cezanne (PCI 1002:1638). Any other adapter
  prints its period: RADV's follows the counter clock, about 37 ns on a 27 MHz AMD part (audit
  #226).
- **The native sampling gates clear to their 0x55 sentinel**, so a texel no draw covers still shows
  as one now that the pass clear lands at the first draw: their opaque-black clear could equal an
  expected texel and hide a coverage gap (it hid undrawn texels in the sRGB gate and the bilinear
  POINT check). The ten texture-sampling gates: texture, bilinear, cube, array and compressed
  sample, BC array, BCn, BC7, PNG load, sRGB (audit R1-27).
- **Native AMD draws and samples right at any width: a linear surface's rows are 256 bytes apart**
  (audit #290). GFX9's texture unit (a T#'s PITCH) and colour buffer (`CB_MRT0_EPITCH`) take a
  SW_LINEAR surface's rows 256 bytes apart, and use a pitch that is not a 256-byte multiple as if
  rounded down. Native AMD laid every surface out with tight rows (PITCH and EPITCH = width - 1)
  since v3.0, so any render target, sampleable texture (2D, array, cube; a PNG / JPEG / DDS / KTX2
  load) or render-graph transient whose rows were not a multiple of 256 bytes (64 RGBA8 texels) drew
  and sampled wrong. On the Cezanne a solid draw filled only row 0 of a 36 x 20 target, 2340 of 3600
  pixels of a 100 x 36 one and 829356 of 859320 of a 1260 x 682 window, and a 36 x 20 texture
  sampled its first row for every row. Every native gate that could see a wrong row had used 64- or
  256-wide surfaces (the 32-wide bilinear gate's texture is the same on every row). The audit's
  test-gap finding asked for a gate at such widths (`native_npot_linear_sample_e2e`), and that gate
  failed on the hardware. Now those surfaces pad each row to `native_linear_pitch_bytes`
  (`native_rt_pitch_bytes(width)` for a target), the T# and EPITCH carry the padded pitch, an
  array's or cube's layers sit pitch x height apart, and the CPU paths (`gpu_texture_write`,
  `_read`, `_write_level`, `_write_layer_level`, `gpu_render_target_read`, the pass clear) move the
  consumer's tight rows a row at a time. A target record short of its padded span is refused as an
  attachment and by the readback, where a record holding width x height x 4 bytes was taken. Storage
  textures and mip chains, which shaders address by VA, keep tight rows. A 64-texel-wide surface's
  layout is unchanged.
- **`gpu_texture_write_layer_level` takes level 0's size for layer 0 of a native AMD mip chain**, as
  `gpu_texture_write` does since #473; it took only the whole chain's bytes (it compared `n` with
  the record's size, which for a chain is every level). The whole chain is still taken (deprecated,
  as for `gpu_texture_write`). Found while mapping #290.
- **`gpu_render_target_release` on a native AMD texture releases it as a texture.** A texture used
  as an attachment and given to the target release was unmapped by its tight size (not its BO span),
  the rest of its mapping and its VA range lost, and the target pool refused its record. The target
  release now hands a texture-region record to the texture release, the mirror of 4.5.3's routing
  the other way. The leak predates 4.5.3 (it needs a texture released through the target call);
  reviewing #290 found it.
- **The native AMD CS submits build their IB chunk, fence chunk and timeline chunk list through pure
  builders**, so those layouts are CPU-tested: the IB chunk's fields (its pad, instance and ring
  zero), the fence chunk, and the timeline submit's chunk order and lengths, a TIMELINE_WAIT taking
  4 dwords a wait. The IB chunk was written by hand in four submits and the fence chunk in two, so
  only the hardware gates checked them, and a TIMELINE_WAIT length that undercounted would not have
  failed: the kernel would read fewer waits and the submit race its producer. The submitted bytes
  are unchanged. The 24-byte CS request in each submit, and the chunk lists of
  `native_cs_submit_inline_bos` and `native_cs_submit_4chunk`, are still written in place (audit
  #279).
- **The native AMD submit drivers size their pending-wait buffers from `QUEUE_PEND_SLOTS`**: `var
  waits[QUEUE_PEND_SLOTS * 16]` in the compute, SDMA transfer and render timeline drivers, and the
  timeline CS submit's wait chunk the same, where each was a literal 64. `queue_take_pending_waits`
  writes 16 bytes for each pending wait, up to `QUEUE_PEND_SLOTS`, so raising the slot count would
  have overrun every one of these stack buffers, and the stack-array gate cannot bound writes
  indexed by a separate counter. The frames are unchanged at 4 slots. The queue tests pin the take's
  write extent, that each of these buffers is sized by the constant, and that the Queue's wait slots
  end at `QUEUE_STRUCT_SIZE` (audit #282).
- **`native_syncobj_create` and `native_syncobj_timeline_query` zero their output first**, as
  `native_syncobj_fence_status` zeroes its status. A failure left the caller's 8 bytes as they were,
  so a caller that skipped the return check would take stale bytes for a syncobj handle or a
  timeline point. The one in-tree caller that skips it, the timeline queries in
  `programs/native_queue_compute_e2e.cyr`, zeroes its buffer first. `native_syncobj_create`'s header
  said it returns the handle. It returns 0 or a negative errno and writes the handle to
  `out_handle_ptr`, which holds 0 on failure (audit #283).
- **Native AMD's textured draw reads a sampler's filter and address bytes through bit 0, as the wgpu
  draw's sampler cache does.** A tagged value whose bytes are not the 0 / 1 that
  `gpu_sampler_create` packs sampled differently on the two backends: address 2 was WRAP on native
  and CLAMP on wgpu, and filter 3 was POINT on native and LINEAR on wgpu. Every value
  `gpu_sampler_create` returns samples as before (audit #287).
- **The unused R|W|X GPU-VA permission set `_NATIVE_PERM_FULL` is gone**
  (`src/backend_native_amdgpu.cyr`). It was left over from bring-up and no mapping used it, but it
  shipped in `dist/mabda.cyr`, where a new mapping could pick it up. Every native AMD mapping is R|W
  (`_NATIVE_PERM_DATA`) or R|X (`_NATIVE_PERM_SHADER`, `_NATIVE_PERM_IB`), so no role maps W and X
  together (audit #485).

### Fixed — surfaces, the Wayland client, KMS, and native AMD PM4 and shaders
- **`gpu_surface_acquire` on a `gpu_surface_wayland_new` surface hands out its frame record's
  texture**, as on a `gpu_surface_configure` surface. Since 4.5.1 it took the older path, which
  asked wgpu for a frame of an unconfigured surface (an abort in wgpu-native) or parked a configured
  one's frame where `gpu_surface_present` never looks, so the pair never presented and the next
  resize aborted. An unconfigured window surface is refused (`GPU_ERR_SURFACE_CONFIG`, recorded)
  (audit #51).
- **The surface refusals the pinned wgpu-native makes fatal are checked for first.** wgpu-native
  v29.0.1.1 aborts on any refused `wgpuSurfaceConfigure` / `wgpuSurfaceGetCurrentTexture` rather
  than report it. Before wgpu configures a WGPUSurface, `gpu_surface_configure` / `_configure_wgpu`
  drop the unpresented frame of the record the new one supersedes, whichever record owns the
  context's surface, and resize, `gpu_surface_configure_of` and release drop an older-path texture
  (a direct `surface_state_acquire`'s) with the frame. `GPU_ALPHA_AUTO` is refused
  (`GPU_ERR_SURFACE_CONFIG`) on a surface listing neither Opaque nor Inherit (now in
  `gpu_surface_configure_of`'s doc). A lost device or a driver's refusal still aborts (roadmap,
  "wgpu-native fatal errors") (audit #50).
- **A released wgpu surface is refused before wgpu-native sees its NULL WGPUSurface.**
  `gpu_surface_resize` and `gpu_surface_acquire` on a released record, which the 4.5.2 pool zeroes
  to kind 0, took the older path and handed wgpu a NULL handle, an abort in wgpu-native (for a
  window surface's resize, a 4.5.2 regression). Both refuse it now (`GPU_ERR_SURFACE_CONFIG`,
  recorded). `surface_state_resize` and `surface_state_submit_present` return
  `GPU_ERR_SURFACE_CONFIG` for a record with no WGPUSurface, and `surface_state_acquire` an `Err` of
  it, unrecorded (audit #52).
- **`gpu_surface_configure_wgpu` refuses what the pinned wgpu-native aborted on**, with the reason
  recorded: a side past 8192 (`GPU_ERR_SURFACE_CONFIG`; a side of 2^32 or more was also cut to its
  low 32 bits), and a WGPUSurface that does not list RGBA8Unorm (`GPU_ERR_FORMAT_UNSUPPORTED`),
  Fifo, or Opaque / Inherit for AUTO alpha (`GPU_ERR_SURFACE_CONFIG`); a launcher without slot 79
  (before 4.3.0) checks only the size. A side of 0 or less, refused before, now records its reason
  too. A refusal leaves the context's WGPUSurface as it was; the refused handle used to stay there,
  with no record to release it. `surface_state_new` and `surface_state_resize` cap the size too
  (audit #54 / #63).
- **A `gpu_surface_configure_wgpu` record is never offered to the surface pool**: its release (since
  4.5.2) read the pool's mark 8 to 16 bytes past the record's 104-byte allocation, to refuse it
  (audit #62).
- **`gpu_surface_configure` records `GPU_ERR_OUT_OF_MEMORY` when it cannot have a surface record**,
  as `gpu_surface_wayland_new` does; it returned 0 with no reason (since 4.3.1). It and
  `gpu_surface_configure_wgpu` record the same when the context's render state, which holds the
  surface's owner since 4.5.3, cannot be allocated (audit #68).
- **`gpu_surface_resize` records why it refused a size**; `gpu_last_error_message()` described some
  earlier error. The surface calls share one size check and one format check, which keep the
  messages they had (audit #67).
- **`wlc_window_new` sends a null title as ""**: libwayland's refusal of a NULL one was fatal to the
  whole connection and read as "never configured". It also checks the xdg_surface and xdg_toplevel
  it makes, as it checked the wl_surface, and destroys what it made when one is 0 (audit #58).
- **`wlc_window_surface`, `wlc_window_size` and `wlc_window_closed` take a 0 window** (no
  wl_surface; 0 x 0; closed, so a loop over a window that never opened ends) instead of reading
  address 0, 32 or 48 (audit #65).
- **`wlc_connect` checks the registry, wl_compositor and xdg_wm_base proxies before it uses them**,
  and names a failed first roundtrip as the connection failing; it read as a missing wl_compositor
  global. `wlc_window_new` stops at a failed roundtrip and marks the connection dead; it read as a
  window the compositor never configured (audit #72).
- **The native AMD surface record is pooled.** Each configure took its 232 bytes from the bump heap
  for good, so every reconfigure (a resize, recovery from a lost device) grew the heap. A configure
  that fails gives its record back, one that cannot take a record records `GPU_ERR_OUT_OF_MEMORY`,
  and a second release is refused by the pool. A record built by hand and handed to the release
  needs room for the pool's 16-byte trailer: 248 bytes, zeroed (audit R1-3).
- **The native AMD surface configures a connected connector that no encoder is bound to** (its CRTC
  switched off by an earlier release, or by another DRM master): it takes an idle CRTC one of the
  connector's free encoders can drive, never one that drives another display (NVIDIA's configure
  picks an idle CRTC too since #247). Such a configure always failed ("the modeset failed, stage
  -3"). `programs/native_kms_modeset_smoke.cyr` now modesets again after a release (audit #257).
- **`native_kms_get_connector_modes` retries its fill pass when the mode list grew** between the two
  GETCONNECTOR passes (a hotplug or a reprobe). The kernel copies nothing into a short array, so the
  old clamp returned zeroed entries: a 0x0 mode, taken for success. It fills at most 4 times, each
  retry with the count the kernel reported, and every failure, a fill that reports 0 modes included,
  returns 0 with the count at 0 (audit #239).
- **The page-flip event drain refuses a malformed event** (-3, which a present reports as
  `GPU_ERR_SURFACE_LOST`): a header cut off by the read's end, a length shorter than a header, or a
  FLIP_COMPLETE shorter than a `drm_event_vblank`. It read past them, up to 31 bytes past its
  256-byte stack buffer (audit #241 / #255).
- **`native_drm_wait_event` with a 0 ms timeout checks the fd once without blocking**, as poll(2)
  does. It returned -ETIME before polling, so an event already queued was never read (audit #262).
- **`native_drm_set_master` / `native_drm_drop_master` are pinned by a test to return the ioctl's
  result unchanged**, as they have since the 2026-04-30 fix (an -EINVAL is not "already master"),
  and the comment above `DRM_IOCTL_SET_MASTER` that still called -EINVAL a success is corrected
  (2026-04-30 MED-5, regression check RG-14).
- **`native_kms_init`'s fill-pass count clamps are reachable by a CPU test**, through a fake kernel
  that adds connectors, or removes one, between the two GETRESOURCES passes; behaviour is unchanged,
  and the comment that said the kernel should never report more than the array holds now says it
  does. The clamp the same fix gave GETCONNECTOR was wrong, and #239 (above) replaces it (2026-04-30
  MED-4, regression check RG-7).
- **Viewport half extents are exact for an odd render-target side** (f64, in
  `native_pm4_build_render_pass_target` and `native_nv_push_draw`). The integer half left a native
  NVIDIA target's viewport a pixel short of an odd width or height, so the fullscreen draw never
  wrote the last column and row, and a 1-wide target drew nothing. Native AMD still refuses odd
  sides (`GPU_ERR_TEXTURE_DIMENSION`), and its viewport is bit-identical for even ones (audit #292;
  NVIDIA's half is also #374).
- **Native AMD compute dispatches program STATIC_THREAD_MGMT_SE0..3 and COMPUTE_RESOURCE_LIMITS from
  the device's CU topology** (`AMDGPU_INFO_DEV_INFO`, read once a context), as Mesa does. The
  compiled-kernel, legacy and mip-generation dispatches hardcoded the Cezanne capture (SE0 only, 320
  waves an SH), so on a multi-SE GFX9 part every dispatch ran on one shader engine. The Cezanne's
  streams are byte-identical, a failed query or an unsupported topology falls back to them, and no
  multi-SE part has run the change (audit #294).
- **The textured fragment shaders issue their T# load last.** It writes s[0:7], over s[0:1], the
  base every descriptor load reads, and GFX9 does not interlock an outstanding SMEM's destination,
  so a scale or sampler load issued after it could take the T#'s first dwords as its address. The
  image-load, 2D-array and image-sample shaders reorder their loads (sizes unchanged), and a test
  walks every textured shader's opening SMEM run for the hazard (audit #285).
- **The compute composer tests tie each value to its register** (a packet walker, the render tests'
  twin) and cover the store-DEADBEEF, FMA-f64 and 8-binding streams; they looked for each value
  anywhere in the stream, so swapped or misplaced bindings passed. `native_gfx9_shader_fma_f64`, the
  one hand-written GFX9 kernel only its hardware gate ran, is byte-pinned and decoded by
  `scripts/disasm-shaders.sh` (audit #296 / #306).
- **`programs/dump_render_pm4.cyr` dumps the stream `gpu_render_pass_draw` submits**
  (`native_render_pass_pm4_compose`'s). It dumped the standalone clear-triangle stream, which
  nothing submits, while its header called it the bytes the GFX ring receives. A test pins both
  streams' packet order, and the comments that mixed the two up are corrected (audit #301).
- **Native AMD's BC6H image descriptor matches the reference drivers**: NUM_FORMAT UNORM, BC6's
  unsigned form (it was FLOAT, which neither Mesa nor PAL programs), and DST_SEL_W = 1, since an
  RGB-only format reads alpha as 1. Latent: `native_texfmt_sampleable` still refuses BC6H, so no
  descriptor was ever built with the old values (audit #286).
- **A native AMD `gpu_buffer_copy` / `gpu_queue_transfer_copy` longer than one SDMA submission
  carries is refused with the reason recorded** (at most 584 MiB: 146 packets of 4 MiB); the bare
  `GPU_ERR_BUFFER` looked like an out-of-bounds copy. wgpu caps a buffer at 256 MiB, so a portable
  copy never reaches the limit (audit #295).
- **A native present stopped by an earlier flip that has not landed records its reason too**
  ("native present: an earlier flip has not completed"), on AMD and NVIDIA, like every other present
  failure since 4.5.3; it returned the wait's code with nothing recorded.
- **The DRM-master present gates now check the size refusal on hardware.** `test-native-present-e2e`
  and `test-native-logind-present-e2e` first ask for the connector's width + 2 and require the
  configure to return 0 with `GPU_ERR_SURFACE_CONFIG` (new exit codes 9 / 10), then configure at the
  mode; on the logind path that also proves the refused configure gave the device back (2026-04-30
  HIGH-1 / HIGH-2, regression check RG-3). They run in `make seat-closeout-amd`.
- **Native KMS discovery and mode reads stop growing the bump heap.** `native_kms_init` took its
  96-byte KmsState from the heap before its first ioctl, unchecked, and its four id arrays after it;
  `native_kms_release` only zeroed the state; and every mode read kept the connector's modes (68
  bytes each) for good. So a refused discovery kept 96 bytes, and each AMD or NVIDIA configure and
  each `native_kms_first_connected_mode` query kept its state and ids plus about 2.7 KB for a
  monitor's 40 modes (the surface records themselves are pooled since audit R1-3 / R1-2). Discovery
  now takes its state from a record pool, with room for 32 ids of each kind, and only once its count
  pass succeeds; `native_kms_release` gives it back, and so does a refused fill pass. A KmsState the
  caller built itself is only zeroed, as before. An exhausted allocator now fails the discovery;
  before, the state's memset wrote through address 0. The modeset, the NVIDIA configure and
  `native_kms_first_connected_mode` read the modes into a 64-entry stack array. More than 32 ids of
  a kind or 64 modes still take the heap, and `native_kms_get_connector_modes` still returns a heap
  array (audit #244).
- **A native surface configure force-probes its monitor once, not twice.** The connector mode
  reader's count pass sent GETCONNECTOR with `count_modes` 0. From the DRM master that makes the
  kernel force-probe the connector: an EDID re-read that blocks and, the uapi warns, may flicker. It
  did so right after the caller's own connector walk had probed the same connector. The count pass
  now asks with `count_modes` 1 and a one-entry scratch modeinfo, which is how the uapi reads the
  count without a probe (libdrm's `drmModeGetConnectorCurrent` does the same). Every connector walk
  still probes: the AMD modeset's, the NVIDIA configure's, `native_kms_first_connected_mode`'s,
  `native_kms_summary`'s and the programs'. That is the probe the uapi asks for at startup, and the
  only refresh of a connector's status. On a master fd, an AMD configure, an NVIDIA configure on a
  connector an encoder drives, and a `native_kms_first_connected_mode` query now each probe the
  chosen connector once. An NVIDIA configure on an unbound connector still probes it twice, because
  its encoder list takes a second GETCONNECTOR. `test-native-present-e2e` reads the mode and then
  configures twice (the refused width + 2, then the mode), so it probes the monitor three times
  before its first frame: once per call, where each call used to probe it twice.
  `native_kms_get_connector_modes` reads the list the caller's walk refreshed. Its doc already told
  callers to filter with `native_drm_mode_get_connector` first, and now says that call is the probe
  (audit #248 / #253).
- **The native AMD configure refuses a size other than the connector's mode before it allocates
  anything.** The modeset picked the mode, then created a full-screen GTT BO (14.7 MB at 2560x1440),
  PRIME-imported it, added it as a framebuffer and SETCRTC'd the screen to it. Only then did the
  configure compare the size, undo all of it and put the console back. The result was a flash to an
  unfilled frame and back, on the path whose message tells a consumer to retry with the mode's size.
  A failure at one of those later stages also reported its stage instead of the size. The mode pick
  now refuses another size before the BO (modeset stage -12, internal;
  `native_kms_modeset_first_connected_save` still sets whatever mode it finds), and the configure
  records the same `GPU_ERR_SURFACE_CONFIG` message with both sizes. The compare after the modeset
  stays as a backstop. A CPU test drives the refusal through a fake kernel, from the modeset's mode
  pick to the recorded message. `test-native-present-e2e` now also requires the refused width + 2
  configure's message to name the mode's size (exit 9) (audit #252).
- **The native NVIDIA configure sizes its framebuffers through `_kms_validate_fb_dims`**, the
  validator AMD's modeset has used since the 2026-04-30 audit (MED-2). The configure computed the
  pitch and BO size itself, without the validator's caps (16384 a side, 2 GiB). A mode past them is
  now refused before the surface record or a framebuffer is allocated (`GPU_ERR_SURFACE_CONFIG`,
  "native NVIDIA surface: the connector's mode is past the scanout limits (16384 a side)"). This was
  latent: the configure accepts only the mode's own size, nouveau lists no mode past 16384 a side,
  and 16384 x 16384 is 1 GiB, under the 2 GiB cap. The AMD configure now reads its pitch from its
  second framebuffer's record, which `native_kms_alloc_fb` sized through the same validator, instead
  of computing it a third time; the value is the same (audit #261).

### Fixed — native NVIDIA
- **NVIDIA submits waited 1 s** (AMD 15 s; nouveau's own job timeout is 10 s): a longer job was
  reported failed while it ran on, and the next dispatch or draw rewrote the QMD, `c[0x0]` param
  bank and pushbuffer it was still reading. The wait is now 15 s and an interrupted wait waits
  again. A job whose wait still fails stays pending: later dispatches, draws, CPU reads / writes and
  releases wait it out first and refuse while it may run, and `gpu_device_wait_idle` (it returned 0
  at once) waits for it, as its doc now says: `GPU_ERR_OTHER` while it may run,
  `GPU_ERR_DEVICE_LOST` once it ended with an error. EXEC on a channel nouveau killed is
  `GPU_ERR_DEVICE_LOST` (it was `GPU_ERR_OTHER`), and every submit failure records why (audit #373 /
  #424 / #379).
- **Releasing an NVIDIA shader module while a render pipeline used it** (the WebGPU idiom of
  releasing modules right after pipeline creation) unbound its program at once: the next draw
  faulted the GPU and nouveau killed the channel. A pipeline now holds a reference on its modules,
  as on wgpu, and the last pipeline release frees a released module; only a pipeline release that
  frees a module is held back by a pending job. Pipeline create and dispatch refuse a released or
  zeroed module (`GPU_ERR_PIPELINE`), a dispatch refuses a binding with no GPU VA
  (`GPU_ERR_BUFFER`), and a draw a pipeline whose programs are gone (`GPU_ERR_PIPELINE`), each with
  the reason and before anything is written (audit #375 / #428).
- **The NVIDIA backend never reused a released VA range**: a consumer that created and released
  buffers, textures or render targets as it ran used up the 512 GiB below nouveau's kernel split (a
  4K RGBA8 texture a frame lasted about 16,500 frames), and every create failed after. Released data
  ranges are now reused, as on AMD since 4.1.4, once their unbind succeeded, and the range of a
  failed `VM_BIND` goes back at once (it stayed taken). Shader-program ranges are not reused:
  neither the dispatch nor the draw invalidates the SM instruction cache (audit #377).
- **NVIDIA's object records were never given back**: every render pass bump-allocated a 32-byte
  record its end never returned, so a frame loop grew the heap every frame, and each buffer,
  texture, render target, shader module, pipeline and surface configure kept its record for good
  (296 bytes a configure). They now come from record pools, as on wgpu (4.5.2) and native AMD, and
  go back at release, at the pass's end, and when a create or configure fails after taking one
  (audit #376 / #423 / R1-2).
- **The NVIDIA render pass kept its clear colour as the caller's pointer and never applied it**: a
  pass that drew nothing, or pixels a draw left uncovered, kept the target's old bytes where wgpu
  shows the clear, and on the descriptor path the pointer led into a descriptor `gpu_pass_desc_free`
  may free. The colour is now kept by value and filled in on the CPU at the pass's first draw, or at
  its end when nothing was drawn; an end that cannot apply it returns why and gives the record back
  either way. The attachment is checked at begin, in the v2 draw slot and at the end: an RGBA8
  texture whose width is not a multiple of 32 took the draw's 128-byte-pitched rows past its BO
  (audit R1-1).
- **The NVIDIA draw's viewport was the integer half extent** (`width / 2`): an odd-sized render
  target's viewport ended a pixel short of its far edges (`[0, width - 1]`), so the draw missed
  texels of its last column and row (101 x 101: texel (100, 100)), and a 1-wide target drew nothing.
  It is now the exact half extent (`int_ratio_to_f32`): odd sizes are drawn whole, and even sizes
  give the same bits as before (audit #374).
- **The NVIDIA submit deadlines read the native backend's checked clock** (`_native_deadline_ns`, -1
  on a failed read), and a failed read refuses the submit, or the wait for a pending job, with the
  reason recorded. They read the profiler's `_time_now_ns`, which 4.1.5 moved to the stdlib
  `clock_now_ns`; that call neither checks the read nor zeroes its timespec, so for NVIDIA it undid
  2026-04-19 MED-6 (a failed read gave 0): a failed read gave a garbage deadline, an immediate
  timeout or a near-unbounded wait (2026-04-19 MED-6, regression check RG-4).
- **Native NVIDIA objects record the context that made them.** Every NVIDIA context's VA cursor
  starts at the same base, so a module, pipeline, pass, buffer, texture or render target used
  through another context ran, drew into or freed whatever that context had at the same VA. Such a
  call is now refused (`GPU_ERR_OTHER`, or 0 from a create, with the reason recorded); a dispatch's
  binding array, the caller's (handle, va) pairs, names no context and is not checked. The records
  grow by the owner: a buffer 32 → 40 bytes, a texture or render target 48 → 56; with #375's and
  #380's fields, a module 72 → 104 and a pipeline 32 → 56 (audit #382).
- **NVIDIA's surface configure took `crtc_ids[0]` for a connector no encoder drives**, whatever that
  CRTC drove: on two heads usually the other monitor's, which the modeset moved to this connector
  and the release then restored onto it. It now takes an idle CRTC one of the connector's encoders
  can drive, or refuses with `GPU_ERR_SURFACE_CONFIG` and the reason when none is idle. A console
  restore the kernel refuses at release now switches the CRTC off instead of being ignored (audit
  #247).
- **NVIDIA's creates did not check their record allocations**: context create, surface configure and
  the buffer, texture, render-target, SASS-module, pipeline and pass creates wrote through address 0
  when one failed, and the SPIR-V module create, which checked, left its program BO bound and mapped
  then. A SASS module whose program BO was refused returned 0 with the shader error stale, possibly
  0. Each now checks, frees what it took (the pooled records are taken before any BO) and reports
  `GPU_ERR_OUT_OF_MEMORY`, `SHMOD_ERR_OOM` or `SHMOD_ERR_BO_CREATE` (audit #383 / #425 / R1-5).
- **A refused native NVIDIA render-target create records why** (`gpu_last_error_message`) when its
  BO's create, CPU mapping or `VM_BIND` fails (the errno's `GPU_ERR_*`, mapped as AMD's creates map
  it) or the VA range below the kernel's split is full (`GPU_ERR_OUT_OF_MEMORY`). The buffer,
  texture and module creates share that BO path and record a failed BO too. Each returned a bare 0,
  leaving an older error in the record. A side outside 1..8192 is refused before the slot by the
  public creates (`GPU_ERR_TEXTURE`, reason recorded); the slot's own check, a backstop, records
  `GPU_ERR_TEXTURE_DIMENSION` (audit R1-4).
- **The draw-time calls' backend refusals record their reason.** On wgpu: a pass that is not open, a
  released pipeline, and on a pre-4.3.0 launcher the missing slots 67-72 (`GPU_ERR_FFI_SYMBOL`).
  Natively: a draw with no pipeline bound, and the v2 draw slot's pass with no target, released or
  zero-sized target and released pipeline; on AMD also a released context (no PM4 scratch), a
  current queue that takes no draw, and a failed clock read. They returned the bare code, so
  `gpu_last_error_message()` still held an earlier call's reason; the codes are unchanged (audit
  R1-17).
- **`native_nv_bl_offset` refuses (-1) what its block-linear siblings refuse**, a block height
  outside 0..5 or a pitch that is not a positive multiple of 64, and also a negative x or y and an x
  at or past the row pitch. A height of 61..63 (or -1..-3) shifted the 8-row block height to 0, and
  the division by it killed the process (SIGFPE) (audit #1014).
- **The native render-tier hardware gates check the recorded reason their PASS lines claimed**, not
  only the `GPU_ERR_NOT_IMPLEMENTED` code: the indexed draw and `gpu_texture_copy` in
  `native_render_tier_e2e`, and the indexed draw in `nvidia_render_tier_e2e` (audit R1-26).
- **The NVIDIA slots' input guards are pinned on the CPU** (`test_nv_slot_input_guards`): buffer
  write / read bounds, including an `off + n` that wraps; the v2 draw slot's refusals; the
  dispatch's grid and binding-count checks; and that a refusal copies or writes nothing (audit
  #431).
- **Guards whose deletion the tests could not see are pinned**: the NVIDIA module create's size cap
  now asserts its recorded `SHMOD_ERR_ISA_TOO_BIG` (the BO path's own cap returned 0 too), and six
  zero / negative-input refusals (`native_nv_bl_modifier`, `native_nv_bl_pitch`, three
  `native_nv_bl_size` cases, `mabda_texfmt_blocks_for_dim`) get inputs whose unguarded result
  differs from the refusal value (audit #1049 / #1048).
- **A refused native NVIDIA surface configure records why** (`GPU_ERR_SURFACE_CONFIG`), as the AMD
  configure now does: no DRM card fd or render node fd on the context, KMS discovery
  (MODE_GETRESOURCES refused), no connected connector, a failed GETENCODER, no CRTC the connector's
  encoder can use, a connector with no modes, a scanout framebuffer with its stage (-1 BO, -2 PRIME
  import, -3 ADDFB2), and a failed modeset with SETCRTC's errno (-13: the card fd is not DRM
  master). Each returned a bare 0, through `gpu_surface_configure_native_kiosk` and the logind entry
  too, so `gpu_last_error_message()` still held an older call's reason. The size, unbound-connector
  and record refusals keep the reasons they already recorded, and #261's scanout-limit refusal
  records its own, so every refusal but a null context now says why; every unwind is unchanged. The
  fd and discovery refusals are tested directly and through the kiosk entry; the stages past
  discovery need a KMS card, so on the CPU they are pinned through their two helpers,
  `_nv_surface_refuse` and `_nv_surface_fb_failed` (audit #245 / #251, NVIDIA half).
- **A native NVIDIA buffer create past 2 GiB records why** (`GPU_ERR_BUFFER`, "a buffer past 2 GiB,
  the most one BO takes"), and so does the slot's own refusal of 0 bytes or less, a backstop behind
  `gpu_buffer_create`'s. Both returned a bare 0, so a `gpu_buffer_create` past 2 GiB left an older
  call's error in `gpu_last_error_message()`. A BO that could not be made, mapped or bound already
  recorded its errno's `GPU_ERR_*` (R1-4); that is unchanged. Native AMD answers the same size with
  `GPU_ERR_OUT_OF_MEMORY` (its 2 GiB VA region is full); on NVIDIA 2 GiB is the most one BO takes,
  not a full region (audit R1-4 parity).
- **Native NVIDIA `gpu_texture_write` / `gpu_texture_read` record why they refuse**, worded as AMD's
  refusals are and with the codes unchanged: a null texture (`GPU_ERR_OTHER`); a null host buffer,
  an `n` of 0 or less, an `n` other than level 0's width × height × 4, or a released texture
  (`GPU_ERR_BUFFER`, #491's codes); a record that holds no RGBA8 image (`GPU_ERR_TEXTURE`). They
  returned the bare code, so a loader passing one on left an older call's message in
  `gpu_last_error_message()`. Another context's texture and a failed wait for a pending job already
  recorded theirs (audit #473 parity).
- **The native NVIDIA buffer, texture and render-target releases share one body**
  (`_nv_data_release`): the wait for a pending job, the unbind and BO release over the span the
  create sized (for a render target, its padded pitch × height), the VA given back once its unbind
  succeeded, the zeroing and the record's return to its pool. Each slot held its own copy, so
  4.5.3's pending-job wait, VA reuse and record pools were each written three times and could drift;
  each slot keeps its null and owner checks. `_nv_surface_try_bl` calls `_nv_align64k` instead of
  repeating the rounding. A test (`test_nv_data_release_shared`) pins the record offsets the body
  reads, and that a texture or render-target release, like a buffer's, is refused while a job is
  pending. A shader module's release stays apart (its VA is retired), as do the two scanout
  framebuffer allocators (the linear one keeps its flags-0 ADDFB2, on a path only DRM master
  reaches) and the two dispatch push builders. No behaviour change (audit #434).

### Fixed — the native compilers (SPIR-V to GFX9 and SM75)
- **The GFX9 scratch VGPR no longer lands on an f64 pair's high half.** The register that holds a
  VOP3 literal or a stored constant sits past every allocated VGPR, counting f64 pairs at full
  width. It sat one past the topmost value's first register, so with an f64 pair on top `ldexp(a,
  -1)` wrote its exponent into that pair and came back NaN on every lane (a constant exponent below
  0 or above 64 is a literal: lowering zero-extends -1 to 0xFFFFFFFF), and a constant store made
  while such a pair was live corrupted it, with no error. (audit #348)
- **The GFX9 RSRC1 VGPR grant covers the scratch VGPR whenever an emitter writes it.** It came from
  a separate check that knew only `v_mul_lo_u32` and the 32-bit store, so a literal `v_ldexp_f64`
  exponent (the case SPIR-V reaches; the check missed `v_mul_hi_u32` and the f64 ALU too), with a
  VGPR high-water at a multiple of 4, wrote one register past the wave's allocation. The emitters
  now report the register they wrote (`gfx9_emit_program_ex`, `@internal`), and a 64-bit store of a
  constant, which lowering never emits, is refused (`CMP_ERR_FLAT_NONVGPR`) rather than read the
  scratch's neighbour. (audit #350)
- **An `OpSelect` on an f64 compare whose two values are different uniform (SGPR) values no longer
  encodes a `v_bfi_b32` that reads two SGPRs**, a GFX9 constant-bus violation with undefined results
  and no error. isel copies the second value into a VGPR, and a literal value too (it failed with
  `CMP_ERR_VOP3_LITERAL`); the encoder refuses a `v_bfi_b32` that reads two SGPRs with the new
  `CMP_ERR_CONSTANT_BUS` (90). (audit #355)
- **`OpConvertUToF` is unsigned on both native back ends** (`v_cvt_f32_u32`, `I2F.U32`). It lowered
  to the signed convert, so a u32 at or above 2^31 converted negative. On native AMD an f64 result
  compiles to `v_cvt_f64_u32` (`MIR_OP_CVT_F64_U32`); it was a 32-bit convert into the pair's low
  half. SM75 still refuses an f64 result (`SM75_ERR_BAD_OPERAND`). A result that is neither f32 nor
  f64 is `MIR_ERR_UNSUPPORTED_TYPE` (for `OpConvertSToF` too), and GFX9 isel checks both sides'
  widths of every int / float conversion. (audit #349 / #312)
- **`OpSDiv` / `OpSRem` / `OpSMod` with a constant or uniform operand compile on native AMD** (i32
  `x / 3`, `x % 4`). The uniform sign mask (`s_ashr_i32`) was filed as a VGPR, so the next SALU op
  refused it (`CMP_ERR_BAD_SALU_OPERAND`). With both operands uniform, `OpSMod`'s floored fixup
  would then compare into SCC while its `v_cndmask` read VCC, so the macro compares a VGPR copy. A
  SALU op whose result is filed as a VGPR fails loud. (audit #351 / #330)
- **Native AMD f32 `OpFDiv` is no longer 1 ulp off for some numerators between about 2^-103 and
  2^-101.** There the division macro's residual is an f32 denormal, which compiled kernels flush, so
  `v_div_fmas_f32` applied no correction. The macro now keeps f32 denormals from the residual FMA
  through `v_div_fmas_f32` and restores the flush before `v_div_fixup_f32`: two `s_setreg_imm32_b32`
  (16 bytes) a division. (audit #336)
- **A SPIR-V result `<id>` of 0, or at or past `id_bound`, is refused at lowering**
  (`MIR_ERR_ID_OOR`) on both back ends. Result 0 compiled with no destination: on native AMD it
  encoded as v255, and an f64 `Sqrt` also overwrote v0, which holds LocalInvocationId.x; an `<id>`
  past `id_bound` could redefine a lowering temporary. Behind that check, GFX9 isel refuses a
  register-writing op with no result (`GISEL_ERR_UNSUPPORTED_OP`), and the encoder a destination
  with no allocated register (the new `CMP_ERR_UNALLOCATED_DST`, 91). (audit #1035)
- **SPIR-V value operand `<id>`s are bounded at lowering.** An operand `<id>` of 0 is refused with
  `MIR_ERR_UNSUPPORTED_OP` on both back ends: SM75 read it as RZ (`OpIAdd %r %x %0` compiled as x +
  0), and GFX9 refused it only at encode (`CMP_ERR_UNSUPPORTED_OPERAND`). An operand at or past
  `id_bound`, which read one of the lowering's temporaries, is `MIR_ERR_ID_OOR`, as is a constant,
  composite or `OpVariable` result `<id>` there (such a variable was skipped). (audit #335 / #317)
- **The GFX9 f64 compare encoder (`v_cmp_gt_f64` / `v_cmp_class_f64`) refuses a literal source**
  (`CMP_ERR_VOP3_LITERAL`). It encoded the literal's operand code without the literal dword, so the
  next instruction was read as the literal. A crafted module reached it by redefining a lowering
  temporary, which lowering now refuses. (audit #359)
- **f32 constants outside GFX9's inline set compile in the three-source VOP3s.** The f32 division
  macro (`x / 255.0`, `x / 3.0`, `255.0 / x`) and GLSL `Fma` / `FClamp` (`clamp(x, 0.0, 255.0)`,
  `fma(a, b, 3.0)`) failed with `CMP_ERR_VOP3_LITERAL`, since those VOP3s take no literal. The GFX9
  lowering copies such a constant into a VGPR first; kernels without one keep their code, and SM75's
  MIR is unchanged. (audit #354 / #413)
- **f32 +0.0 is GFX9's inline constant (code 128)**, not a 32-bit literal: `clamp(x, 0.0, 1.0)` and
  `fma(a, b, 0.0)` compile (they failed with `CMP_ERR_VOP3_LITERAL`), and every other instruction
  that reads 0.0 is one dword shorter; seven of ranga's kernels shrink by 16 to 28 bytes. -0.0 stays
  a literal. (audit #352)
- **A uniform integer op or uniform compare that reads a wave-uniform value held in a VGPR compiles
  on native AMD**: a float or conversion result (`int(float(WorkgroupId.x))`) or a uniform select's
  `v_cndmask`. isel copies the value into an SGPR with `v_readfirstlane_b32` first, and a compare
  stays an `s_cmp`, so its uniform branch or select still reads SCC. It failed with
  `CMP_ERR_BAD_SALU_OPERAND` while SM75 compiled it. (audit #1018)
- **f64 GLSL `Floor` and `FClamp`, and f32 `FMin` / `FMax` / `FAbs` whose operands are all
  constants, compile on native AMD.** `Floor` is `v_floor_f64`, `FClamp` becomes `v_max_f64` then
  `v_min_f64`, and the constant-only ops copy one constant into the scratch VGPR, which the grant
  covers. GFX9 refused them (`GISEL_ERR_UNSUPPORTED_OP`; `CMP_ERR_NO_VGPR_OPERAND` /
  `CMP_ERR_FLAT_NONVGPR`) while SM75 compiled them. (audit #1019)
- **A reversed shift of a constant or SGPR value (`1u << lid`, `0x80000000u >> lid`) and a divergent
  compare whose second operand is an SGPR (`lid < wid * 64u + 32u`) compile on native AMD.** They
  failed with `CMP_ERR_NO_VGPR_OPERAND` or the FLAT code `CMP_ERR_FLAT_NONVGPR`: the compare now
  swaps its operands, and the shift's value goes through the scratch VGPR. A `v_cmp` operand still
  not in a VGPR reports `CMP_ERR_NO_VGPR_OPERAND`, not the FLAT code. (audit #353)
- **`OpConvertFToS` of a double and `OpFConvert` to f32 take an f64 `OpConstant` on native AMD**:
  the constant goes into a VGPR pair first, as at every other f64 operand. They failed with
  `CMP_ERR_VOP3_LITERAL` where SM75 compiled them. (audit #318)
- **Kernels with debug information compile natively.** `OpLine` / `OpNoLine` and the `OpExtInst`s of
  a `NonSemantic.*` set (glslang `-g` / `-gV`) lower to nothing; they failed with
  `MIR_ERR_UNSUPPORTED_OP` or `LOWER_ERR_EXT_SET` while wgpu ran the module. The phi scan steps over
  the lines SPIR-V allows among a block's phis, so the new control-flow kernel `loop_lcg_dbg`
  compiles to `loop_lcg`'s program byte for byte on both back ends. Any other set but GLSL.std.450
  is still refused. (audit #329)
- **The per-branch `OpPhi` scan is bounded**: at most 64 phis (the 65th is `LOWER_ERR_CONTROL_FLOW`,
  where a valid module already failed on its 65th copy), and a phi longer than 2 x `id_bound` + 1
  words is refused (`MIR_ERR_UNSUPPORTED_OP`). A crafted block of unmatched phis cost about 10^10
  word reads inside `gpu_shader_module_create_spirv`; this closes the rest of 4.4.0's LOW-8. (audit
  #333)
- **The phi-copy limits are pinned at their boundaries** (the cap is the named `LOWER_PHI_EDGE_MAX`,
  64): 64 copied phis lower and a 65th is refused, one phi copies in at most three instructions so
  an edge fits the branch's 8-bit count, and a conditional branch with both targets backward is
  refused when either edge needs a copy. (audit #328)
- **`mir_add_ptr` and `mir_alloc_synth_id` (`@internal`) report `MIR_ERR_MOD_UNINIT` for a zeroed
  module header**, as `mir_emit` does. `mir_add_ptr` said `MIR_ERR_CAP_EXCEEDED`, and
  `mir_alloc_synth_id` returned -1, which every caller turned into `MIR_ERR_ID_OOR`. At the
  `cap_ids` ceiling it returns `MIR_ERR_ID_OOR` itself, and its 22 callers in the lowering and both
  selectors pass the code on. (audit #322)
- **Dead compiler surface is trimmed or explained**: `_spirv_lower_cond_branch` loses two tests that
  were always true; `_gisel_one` refuses LABEL and BRANCH as it refused COND_BRANCH (those arms
  selected a bare record on a path nothing reached: the isel driver selects all control flow); a
  test assertion that could not fail (`mir_block_count_total(&m) == 1`) is gone;
  `spirv_hdr_generator`, the one header accessor nothing read, is pinned; and the MIR block record
  and the ptr record's `const_off` / `dynamic` fields are documented as unused MVP leftovers. (audit
  #327 / #411 / #362)
- **SM75 scheduling applies NVIDIA's write-after-read rows**: a decoupled or f64 instruction writes
  a register at least 2 cycles after a coupled instruction read it, and a `DSETP` writes a predicate
  at least 2 cycles after a `SEL` read it or (the predicate write-after-write row) an `ISETP` wrote
  it. ranga's wipe and resize_bilinear had such a register write one cycle after the read. The CPU
  schedule checker enforces the same rows, and `docs/proposals/n9-spirv-to-sass.md` §5 lists them.
  (audit #1015)
- **The SM75 schedule checker (`_ck_sched`) carries its own copy of NVIDIA's latency table**, NAK's
  rows by NAK's categories (Mesa `ef5fe8c047f0`), not the scheduler's condensed numbers, f64 delays
  included; three new fault injections pin it. It found one gap: a branch drained 6 cycles after an
  f64 write where the table asks for 9. `sm75_schedule` now drains 9 there (`SM75_LAT_DRAIN_F64`),
  which changes no existing kernel's schedule. (audit #1016)
- **SM75's 64-bit loads and stores wait 2 cycles after the `ULDC` that loads their binding
  pointer**, as the 32-bit ones do (`SM75_LAT_UR`). Latent: compiled SPIR-V always had a longer
  dependency in between. (audit #342)
- **On SM75 a dead f64 load keeps its register pair to the end of the program**, as a dead 32-bit
  load does and as GFX9 does for both widths. The scheduler's scoreboard already ordered it, so this
  is a second guard. (audit #370)
- **`sm75_emit` refuses a program that does not end in `EXIT` or an unguarded branch**, with the new
  `SM75_ERR_NO_EXIT` (140). A module whose last block had no terminator, or that branched to an
  empty block at the end, compiled, and every thread spun in the trailing trap until nouveau killed
  the channel. GFX9 still compiles both (still open). (audit #344)
- **SM75 refuses a branch or select condition that is not an SSA value its own instruction defines**
  (`SM75_ERR_BAD_OPERAND`), as GFX9 does (`GISEL_ERR_COND_NOT_COMPARE`). An undefined `<id>`, such
  as an unseeded `OpConstantTrue`, took the integer compare at MIR index 0 and branched on that
  compare's operands. (audit #1020)
- **SM75 encoder refusals carry a named code**: `_sm75_alu_srcs` returns `SM75_ERR_BAD_OPERAND`, not
  -1, for two non-register sources, and so does `sm75_enc_iadd3` for a negated b outside the src1
  slot (which holds a register or c[] b): with an immediate b, or an immediate or c[] c, it set bit
  63, an immediate's top bit, and left b un-negated. `sm75_enc_fadd` refuses a negate on an
  immediate or c[] b, which it dropped, encoding a SUB as an ADD. Latent: no selection path produced
  either. (audit #366 / #346)
- **SM75 branches on an f64 comparison**: the 0/-1 mask an `OpFOrd*` compare leaves in a register is
  tested with `ISETP.NE`, as GFX9 tests it. Such a kernel compiled for AMD and was refused on NVIDIA
  (`SM75_ERR_BAD_OPERAND`); a bool copy of an integer compare is still refused. (audit #339)
- **SM75 accepts an f64 constant among a conditional back edge's phi copies** (the
  `MIR_OP_F64_CONST` that materializes it), as GFX9 does: a loop whose f64 phi took a constant on a
  conditional latch compiled for AMD and was refused on NVIDIA (`SM75_ERR_UNSUPPORTED_OP`). The
  NVIDIA probes now fail the CPU suite when a regenerated control-flow head renumbers an id their
  hand-assembled bodies use (`nvp_head_drift`). (audit #340)
- **SM75 takes a constant shift amount of 32 or more mod 32** (`_s75_shamt`), as GFX9, the constant
  folder and a register amount do. An immediate amount ran in SHF's clamp mode, so `x << 33` gave 0
  on NVIDIA where the others shift by 1. In-range shifts encode as before. (audit #343 / #365)
- **Tests pin the SM75 signed integer paths**: the signed compares select a signed `ISETP`, also
  when a constant swaps out of src0, and an arithmetic shift selects `SHF.R.S32.HI`. Four new NVIDIA
  probes (`tests/tcyr/spirv_nv_probes.cyr`, run by `make test-nvidia-spirv-compute-e2e`) take
  `OpSDiv`, `OpSRem`, `OpSMod` and a signed compare over negative operands. (audit #1021)
- **SM75 f32 `Sqrt` is pinned**: `SM75_MUFU_SQRT` names MUFU's SQRT function (8), and a selection
  test, encoder rows for `MUFU.SQRT` / `RCP64H` / `RSQ64H` and the NVIDIA probe `sqrt_f32` cover a
  path no SM75 test or gate reached before. (audit #367)
- **Tests pin the SM75 refusals that had none**: `sm75_emit`'s 1024-record cap, `sm75_regalloc`'s
  destination bound and register overflow (single values and f64 pairs), an ALU instruction with two
  non-register sources, `MIR_OP_CNDMASK` / `MIR_OP_F64_CNDMASK` with no compare since the last
  label, and back-edge copies on both edges or past the end. (audit #368)
- **`_s75_ldexp64` and `_s75_fdiv32` lose their unused locals** (a `var u = MIR_T_U32;` in each, and
  `_s75_ldexp64`'s dead early copies of its arguments); no behaviour change. (audit #371)
- **`spirv_lower_module` validates its stream first, and the type, constant and decoration table
  builders refuse a truncated instruction** (all `@internal`). Five of the lowering's walks advance
  by the word count alone, so a caller that skipped validation and passed an instruction of word
  count 0 after its `OpEntryPoint` hung instead of getting an error (before it, the entry-point
  search stopped and the call returned `LOWER_ERR_NO_ENTRY`), and a truncated last instruction was
  read from past `byte_len`. The builders read a last instruction's operands from past `byte_len`
  too, so a cut-off `OpDecorate` recorded a Binding the module never had. The lowering now refuses a
  malformed stream with `CMP_ERR_VALIDATE`, the code both compile drivers give it, and the builders
  return -1, as they do for a word count of 0. Latent: every production caller validates first, and
  so does ranga's test before it calls the builders. Several CPU tests drive the lowering without
  validating, and the new test fails, rather than hanging the suite, if the check is removed. (audit
  #319 / #337)
- **`mir_emit` (`@internal`) refuses a field that does not fit 32 bits**: `MIR_ERR_OVERFLOW` for an
  operand, an immediate, the type or the flags, and `MIR_ERR_ID_OOR` for a negative result. The
  instruction record packs two fields to a slot (`a | b << 32`, `c | flags << 32`) and stored
  immediates as given. A negative immediate `a` therefore set every bit of `b`, and when `b` was an
  operand the uniformity sweep read `vals[0xFFFFFFFF]` and crashed. A `c` past 2^32 set flag bits, a
  negative operand `<id>` passed the `cap_ids` bound and was read as `vals[-n]`, and a negative
  result was emitted, which the sweep read back as an `<id>` near 2^32 and wrote far past `vals[]`.
  A refused emit writes nothing. Latent: no lowering passes such a field, but until now only
  convention kept the 32-bit rule. `gpu_shader_error_name` now gives `MIR_ERR_OVERFLOW` as "MIR:
  integer overflow (index math, or an MIR field past 32 bits)", where it said "MIR: integer overflow
  in index math". (audit #320)
- **`sm75_schedule` (`@internal`) sizes its predicate tables for P0..P7.** A record's predicate
  field is 3 bits, and 7 is PT, which the encoder accepts, but the tables held only P0..P6. A branch
  guarded by PT, or a `SEL` on PT, read one entry past them, so the stall before such a branch came
  from stack residue (in the new test, 12 cycles where 2 were due, or a spurious
  `SM75_ERR_SCHEDULE`), and a compare writing PT stored one entry past three stack tables. The
  predicate write-after-read and write-after-write rows a `DSETP` keeps (audit #1015) hold when it
  writes PT too, as the CPU schedule checker requires. The fix leaves every P0..P6 schedule as it
  was. Latent: `sm75_isel` never emits PT. (audit #345)

### Fixed — the wgpu backend
- **Every wgpu shader create screens its source before wgpu sees it** (`gpu_shader_module_create` /
  `_spirv`, the shader cache, `compute_pipeline_new`). naga 29's SPIR-V writer wraps the word count
  of an instruction past 65,535 words (CVE-2026-124921), and RADV / NVK then parse the rest as
  unvalidated SPIR-V. A source that could produce one is refused, 0 with the reason recorded and
  `-SHMOD_ERR_VALIDATION`: a name past 4096 bytes, or more list elements, switch selectors,
  module-scope variables or composite types than `MABDA_SHADER_MAX_LIST` (65,531), `_SWITCH_CASES`
  (32,766), `_GLOBALS` (60,000) or `_TYPES` (65,528). A SPIR-V module's whole instruction stream is
  validated, not only its header, and a malformed one records why, with native's code in
  `gpu_last_shader_error()` (`CMP_ERR_VALIDATE`; `SHMOD_ERR_TOO_SHORT` under the 20-byte header).
  (audit #1001)
- **WGSL that is not valid UTF-8 is refused before wgpu-native**, which took it as an unchecked Rust
  str: one stray byte could abort the process or make naga read past the source. Every wgpu shader
  create refuses it (0, reason recorded), and a name cut at the 4096-byte label cap is cut at a
  character boundary. (audit #1002)
- **No wgpu-native abort from a 0 handle or an unknown buffer usage.** `gpu_buffer_release(ctx, 0)`
  and `gpu_shader_module_release(ctx, 0)`, the cleanup after a failed create, aborted the process in
  wgpu-native's NULL-handle panic, and a usage bit from 0x1000 up in its invalid-usage panic. A 0
  handle is a no-op on every backend, and `gpu_buffer_create` refuses a usage bit past the ten
  WebGPU buffer usages (`GPU_ERR_BUFFER`, reason recorded). (audit #179)
- **The shader cache identifies a source by its bytes, not its FNV-1a key.** FNV-1a can be inverted
  step by step, so a crafted SPIR-V blob or WGSL string that shared a cached source's 64-bit key was
  served that source's module, or planted its own. A key now holds a chain of entries, each with a
  copy of its source, and a hit needs the same length and bytes. A stored source costs 24 bytes plus
  its length, which `shader_cache_release` does not reclaim. (audit #150)
- **wgpu pipeline and pass records carry their kind** (+16, where a render pass record kept a
  back-reference nothing read; a pipeline record grows 16 → 24 bytes). A compute pipeline set, drawn
  with or released as a render pipeline, or a compute pass given to a render pass call (or the
  reverse), reached wgpu-native as the wrong type, and `gpu_render_pass_bind_texture` / `_layer` on
  a compute pass wrote over the context's dispatch-cache pointer. Each is refused before any wgpu
  call, `GPU_ERR_PIPELINE` for a pipeline and `GPU_ERR_OTHER` for a pass (reason recorded), as is a
  bind into a pass that is not open, which wrote into a pooled record's queue link. A record with no
  kind (pre-3.0, or a caller's own) passes as before. (audit #47 / #104 / #112)
- **Pool checks no longer read past a record (wgpu).** A context's own compute pass record, ended
  through another context, had its pool trailer read 8 bytes past the render state; when that word
  read as live, the record was queued and zeroed, the dispatch-cache pointer with it. The render
  state keeps 16 bytes free past the record (`_WGPU_RS_MODULES` 9104 → 9120). A pipeline record with
  no kind is still released but no longer offered to the pipeline pool, whose check read 8 to 16
  bytes past it. (audit #109 / R1-18)
- **`gpu_compute_dispatch` (wgpu) drops a released module's cached pipeline in every context**,
  including when `shader_cache_release` releases the module. A module released through the shader
  cache, or on one of two contexts that dispatched it, kept its cached pipeline, so the next module
  wgpu-native placed at the freed address ran the released module's kernel. (audit #103)
- **Contexts made over one preinit share the launcher's handles (wgpu).** Each holds the same
  instance, adapter and device, and each release released all three, so a sibling context, or the
  next create on that preinit, used freed handles inside wgpu-native. They are released with the
  last context over them; those handles are then spent, and a create on any preinit that names them
  is refused (`GPU_ERR_ADAPTER_NOT_FOUND`) before the released adapter is asked anything. mabda only
  reads the preinit, during the call. (audit #5)
- **`gpu_context_from_preinit` refuses a preinit with no queue** (`GPU_ERR_DEVICE_REQUEST`), as from
  a consumer's own launcher or a preinit built by hand. It returned a context whose first submit
  handed wgpu-native a NULL queue, a process abort. (audit #213)
- **`gpu_result_unwrap` ends the process on an Err with `exit_group`.** Its raw `exit` ended only
  the calling thread, so a process with any other thread (every wgpu host) hung instead of exiting
  with status 1. (audit #145)
- **A render pipeline descriptor's counts are bounded before anything is copied**, in
  `gpu_pipeline_desc_validate` and in the wgpu create (`pipeline desc: corrupt ... count`). A group,
  vertex buffer, attribute or colour target count written into the descriptor directly overran the
  render state's fixed scratch, the larger ones past its end. The wgpu bind group layout and group
  creates refuse a builder whose entry count is outside 0..16; a negative one reached wgpu as a
  ~2^64-entry slice. (audit #102)
- **`gpu_bg_sampler` refuses a `gpu_sampler_create` intent** (`GPU_ERR_PIPELINE`, reason recorded),
  as does the wgpu bind group create, and `gpu_sampler_object_release` refuses one with
  `GPU_ERR_OTHER`. An intent is a tagged integer, which wgpu dereferenced as a WGPUSampler at
  `gpu_bind_group_create` (a fault inside wgpu-native) or released as one. Bind a
  `gpu_sampler_object_create` sampler. (audit #101)
- **wgpu texture views refuse a level or layer count near INT64_MAX.** The view slot added the base
  to the count, so 0x7FFFFFFFFFFFFFFF wrapped past its check, reached wgpu as 0xFFFFFFFF (the
  rest-of-the-chain sentinel) and left a view record claiming 4,294,967,295 levels. It compares the
  count with what is left past the base, and refuses a negative base or count itself (a direct slot
  call skips the public checks). (audit #98)
- **`gpu_render_pass_draw` (3.0) refuses a vertex or instance count below 0 or past 0xFFFFFFFF**
  (`GPU_ERR_OTHER`, reason recorded) on every backend, as `gpu_render_pass_draw_vertices` /
  `_draw_indexed` do. The GPU takes them as u32: on wgpu -1 became a 4,294,967,295-vertex draw and
  2^32 + 3 drew 3, and the native slots truncated a count past 32 bits. A count of 0 still reaches
  the slot. (audit #167 / #183 / #99)
- **A label with no NUL in its first 4096 bytes goes to the launcher as no label**: a render pass's,
  a command encoder's, a finish's and a debug call's (`rpb_pass_label`, `gpu_pass_desc_label`,
  `rg_label`, `debug_*`). The launcher's shims measured these with `strlen()`, which read on to a
  zero byte or an unmapped page; mabda's 4 KiB label bound now covers them. (audit #186)
- **`compute_pipeline_new` error-scopes its creates**, as `render_pipeline_create_simple` has since
  4.3.0: a WGSL error, a missing entry point or a binding its fixed layout contradicts returns 0
  with wgpu's reason, where it returned a pipeline that silently did nothing, and a `storage_count`
  past 8 (`WEBGPU_MAX_STORAGE_BUFFERS_PER_STAGE`) returns 0 with `GPU_ERR_PIPELINE`. The shader
  cache no longer caches a module wgpu refuses, and `compute_dispatch` is a no-op for a 0 or
  released pipeline. (audit #170 / #151)
- **`gpu_buffer_copy` (wgpu) releases its command encoder** (one leaked a copy) and returns the
  error of a copy wgpu refuses, where it returned 0 with the error left pending. A buffer copied
  onto itself returns 0 as before but no longer reaches wgpu (which refused it, an error left
  pending), as on native. The finish / submit / error-take tail is one function, shared by the
  render pass end, the compute pass, the texture and buffer copies and the mip blit, and both
  pipeline creates make their layout through one helper; the compute create refuses a corrupt group
  count, with which a direct call read handles past its 64-byte descriptor. (audit #115)
- **`gpu_compute_dispatch` (wgpu) fetches a kernel's group-0 layout in an error scope.** For a
  kernel with no `@group(0)` that was given buffers, wgpu's reason went to the uncaptured record and
  the invalid layout was cached, so every later dispatch of the module failed with a secondary
  reason; it returns `GPU_ERR_PIPELINE` with wgpu's reason and caches nothing.
  `gpu_render_target_create_2d_rgba8` records why it refuses a size, as `gpu_render_target_create`
  does. (audit #117)
- **The wgpu pipeline-layout helper refuses a missing group layout** (`GPU_ERR_PIPELINE`, reason
  recorded) from a caller that skips `gpu_pipeline_desc_validate` /
  `gpu_compute_pipeline_create_desc`, such as a direct slot call; wgpu-native aborts on the NULL
  handle. (audit #1042)
- **`read_buffer` / `read_buffer_capped` release their command encoder** (one leaked a read) and no
  longer return the zeros of a staging buffer nothing was copied into: a copy wgpu refuses (a source
  without COPY_SRC, such as a `create_uniform_buffer` buffer) returns 0 with wgpu's reason. The copy
  covers whole words, as `gpu_buffer_read`'s does, so an unaligned size now reads. (audit #172)
- **The buffer, shader-module, dispatch and context dispatchers refuse a context with no backend**,
  completing 4.3.1's LOW-1: `gpu_buffer_*`, `gpu_shader_module_*`, `gpu_compute_dispatch`,
  `gpu_context_release` and `gpu_device_wait_idle` called address 0 (`gpu_shader_module_create`
  loaded from address 80), where the texture and render dispatchers already returned an error.
  (audit #168)
- **`compute_pipeline_release` and `ping_pong_release` zero what they release**: a second call
  handed wgpu-native the same handles again. `ping_pong_release(0)`, `render_pipeline_release(0)`
  and `rpb_pass_begin(enc, 0)` return 0 instead of loading through the null pointer. (audit #171)
- **`gpu_buffer_copy` returns `GPU_ERR_NOT_IMPLEMENTED` on a backend with no copy filler (NVIDIA)**,
  as documented. It resolved the transfer queue first and returned `GPU_ERR_OTHER`. (audit #184)
- **`rtb_build` gives an MSAA target's depth attachment the target's sample count.** It had one
  sample, and WebGPU requires one count across a pass's attachments, so an MSAA RenderTarget's
  render view and depth view could never be used in the same pass. (audit #180)
- **`gpu_texture_width` / `_height` / `_format` on a wgpu surface frame answer only while it is
  acquired**, native's rule. After `gpu_surface_present`, `gpu_surface_resize` or
  `gpu_surface_configure_of` they reported the last frame's size (and `configure_of`'s new format)
  for a frame no one held; now 0 / -1, as for a released handle. (audit #107)
- **Releasing a wgpu context gives the mip blit's pipeline records back to the pipeline pool**;
  4.5.2 pooled pipeline records but left the blit's live. (audit #113)
- **`gpu_texture_generate_mipmaps` (wgpu) names the formats its blit takes when it refuses a chain**
  (`GPU_ERR_FORMAT_UNSUPPORTED`): RGBA8, BGRA8, their sRGB twins and RGBA16F. An R8, R16F or RGB10A2
  chain was told an uncompressed colour format was needed, which all three are, and the blit's
  comments said it covered every colour render format. (audit #106 / #111)
- **wgpu texture creates record why they refuse a format** (`GPU_ERR_FORMAT_UNSUPPORTED`): an
  adapter without the compressed format's family, or an id with no wgpu format, as native's creates
  do. They returned a bare 0, and `gpu_last_error_message()` showed an earlier call's reason. (audit
  R1-22)
- **The textured-draw sampler cache fills its WGPUSamplerDescriptor through the mapping
  `wgpu_sampler_descriptor_from_intent` uses**, not an untested copy of its own (the bytes do not
  change), and the mip blit names its bilinear-clamp sampler by its intent. (audit #116)
- **One writer for the textured-sample bind group (wgpu).** The textured draw and the mip blit wrote
  their entries and descriptor inline, while the tests pinned `wgpu_texture_bind_group_descriptor` /
  `wgpu_texture_layer_bind_group_descriptor`, which no draw calls. All four fill through one private
  writer (the bytes are unchanged), a CPU test pins what the draw hands `wgpuDeviceCreateBindGroup`,
  and the two public helpers return 0 on an allocation failure, where they wrote to address 0.
  (audit #174)
- **`draw_cmd_draw_indexed` records its `first_instance`** at +40: DrawCommand is 48 bytes
  (`DRAW_CMD_SIZE`), +0..+32 unchanged; the 40-byte record dropped it. (audit #187)
- **The NVIDIA context release unbinds, unmaps and closes its QMD, pushbuffer and param-bank BOs**
  before it closes the fd, and so does a create that fails after its first BO. Their live mappings
  kept the DRM file, the BOs and the GPU VM open until the process exited. (audit #144)
- **The native contexts check the render node's driver** (`amdgpu` / `nouveau`, through
  `DRM_IOCTL_VERSION`) before any driver ioctl, and fail with `GPU_ERR_ADAPTER_NOT_FOUND` on another
  driver's node. With more than one GPU, a context's amdgpu or nouveau ioctls reached whichever
  driver held renderD128. To reach a GPU on another node, assign its path to `DRM_RENDER_NODE_PATH`
  before the create. (audit #148)
- **The profiler's sakshi frame span stays balanced.** `profiler_end_frame` exits only the span its
  own `profiler_begin_frame` entered (tracked in the FrameProfiler's +8 word, reserved before). An
  end with no begin, a frame begun twice, or observability switched mid-frame no longer pops the
  consumer's open span, nor fills sakshi's 16-deep stack until sakshi drops every span in the
  process. (audit #146)
- **`profiler_record_pass` checks its label length.** A `label_len` below 0 or past 1 MiB, or a null
  label with a length, is refused (`GPU_ERR_OTHER`, reason recorded) and nothing is stored:
  `profiler_export_json` reserved `2 * label_len` a pass, so a negative length shrank its buffer
  below what it wrote. The export clamps the lengths it reads back, and a pass that cannot be stored
  returns `GPU_ERR_OTHER`, where it returned 0. (audit #147)
- **`gpu_shader_error_name` names the ABI band (80-82).** A native AMD kernel with `@binding(8)` or
  higher gets `ABI_ERR_TOO_MANY_BINDINGS` from the compiler, and its reason read "unrecognized
  shader compile error"; the RSRC1 VGPR / SGPR overflows from `gfx9_rsrc1` / `_ex` are named too.
  (audit #169)
- **wlclient finds libc by streaming all of /proc/self/maps** through an 8 KiB stack buffer, and
  accepts a libc replaced on disk (" (deleted)"). `wlc_connect` reported libc missing in a process
  with thousands of mappings or after a glibc upgrade, and parsed a line cut at its 256 KiB read
  past the buffer. (audit #1023)
- **`wlc_window_new` refuses a title longer than `WLC_TITLE_MAX`** (4083 bytes, what one Wayland
  message carries) before it sends anything, with the reason recorded. libwayland treats an
  over-long `set_title` as fatal, which killed the connection every window and mabda surface shares.
  (audit #1024)
- **Tests: wgpu paths no CPU assertion reached.** target_tier.tcyr drives, through a counting mock
  launcher, the mip blit loop (views, bind groups, attachments, one submit, each failure path) and
  its pipeline cache, the textured draw's shared sampler, dispatch-cache eviction and the lazy
  group-0 layout, the context teardown, and the render pipeline record's return to its pool, with
  200 create / release cycles of render and compute pipelines bounded on the heap. (audit #120 /
  #405)
- **Tests pin checks that were unpinned or passed for another reason**: the 16-binding dispatch cap
  (and 16 taken), each of the texture copy's four single-axis rectangle refusals, the wgpu texture
  creates' 8192 cap and compression-family check, `surface_state_new` / `_resize` with a
  non-positive size, the surface capabilities' present- and alpha-mode clamps, and the `bglb_*`
  buffer builders ranga's compute layouts use. (audit #1046 / #1047 / #403 / #177; 2026-06-14 LOW-3
  and 2026-06-15 T#2 / T#3, regression checks RG-18 / RG-19)
- **A CPU suite for the logind surface path, `tests/tcyr/logind.tcyr`**: it defines `MABDA_LOGIND`,
  which no other suite did, and drives `gpu_surface_configure_native_logind` through a mock samvada.
  A refused configure gives the device back to logind and closes its fd, and a context with no
  backend or no configure slot takes nothing; the 2026-04-30 HIGH-2 fix had run on no gate.
  (2026-04-30 HIGH-2, regression check RG-2)
- **Tests: surface teardown and guards.** surface.tcyr checks that the configure, acquire, present
  and release dispatchers refuse bad input before their slots (and logind.tcyr the logind entry's
  size checks), that `gpu_surface_release` clears the context's card-fd stash, that a native surface
  release closes a master-owned card fd once and a kiosk fd never, and that a refused SETCRTC falls
  back to the plain scanout release. kms.tcyr pins `native_kms_get_crtc`'s guards, and wlclient.tcyr
  the registry listener. (audit #1032 / #259 / #1034 / #408; 2026-04-30 LOW-6, regression check
  RG-13)

### Fixed — the render graph
- **Native AMD render nodes that sample one texture** each sample with their own pass's sampler,
  layer and target scale. The bind wrote the sampler and layer into the texture's one descriptor
  block, and a graph's passes are all bound before `rg_execute_mq` runs, so every node sampled with
  the last bind's filter, wrap mode and layer; each draw wrote its scale there while an earlier
  node's draw could still be queued. Each draw now builds its own block in its IB slice from its
  pass's bind (audit #416 / #303).
- **The wgpu executor refuses a render node with no pass, and a copy node whose buffer or texture is
  0**, as native AMD's does: `rg_execute` returns 1 with `GPU_ERR_OTHER`, `GPU_ERR_BUFFER` or
  `GPU_ERR_TEXTURE` recorded, the encoder released unfinished and nothing submitted. In 4.5.2 such a
  render node crashed the process (`rpb_pass_begin` read address 8), and a 0 copy handle reached
  wgpu-native, which aborts on one. On wgpu the pass is an `rpb_pass_new` builder, never a
  `gpu_render_pass_begin` pass, as the comments and guide now say (audit #386 / #418).
- **A render node's `draw_verts` outside 0 .. 0xFFFFFFFF** is refused by both executors before the
  draw, `GPU_ERR_OTHER` with the reason recorded, as `gpu_render_pass_draw` refuses such a count:
  `rg_execute` returns 1 and submits nothing, and native AMD's `rg_execute_mq` returns the code and
  stops at that node. wgpu drew 2^32 + 3 as 3 vertices and took a negative count as a clear-only
  pass that reported success; native AMD cut the count to 32 bits (audit R1-14).
- **A compute node's workgroup count past 65535** (`MABDA_MAX_DISPATCH_DIM`) is refused by the wgpu
  executor before its pass begins, `GPU_ERR_WORKGROUP_LIMIT` with the reason recorded (`rg_execute`
  returns 1, nothing submitted), as `gpu_compute_pass_dispatch` and `gpu_compute_dispatch` refuse it
  (`compute_dispatch` dispatches nothing). wgpu's own refusal surfaced only as the graph's command
  buffer refused at the finish; native AMD refused it already, in `gpu_compute_dispatch` (audit
  R1-15).
- **A render-graph command buffer wgpu refuses at the finish** has wgpu's reason in
  `gpu_last_error_message()` (`GPU_ERR_VALIDATION` and the graph's own when the launcher recorded
  none), and `rg_execute_mq` notes it on an error scope open on the context, as every other wgpu
  finish does. The reason stayed in the launcher's record for the next unrelated `gpu_error_take`,
  and the scope popped 0. Both executors still return 1, the render graph's own code, not
  `GPU_ERR_ADAPTER_NOT_FOUND` (the same value), as the comments now say (audit #391).
- **A null graph or pointer is refused** instead of read or written through address 0: `rg_build`
  returns 1, `rg_is_scheduled` false, the `rg_schedule_*` accessors 0 or -1, `rg_label` and
  `rg_aliasing` 0, and every `rg_add_*` -1, allocating nothing. `rg_add_compute` with a null
  `dims_xyz` and `rg_add_copy_tex_buf` with a null `args` return -1, and `rg_plan_aliasing_stats`
  with a null `out` returns 1 (audit #392).
- **A rebuilt graph reports its own plan and schedule.** `rg_build` resets each transient's planner
  outputs with its lifetimes (offset 0, `rg_transient_alias_of` -1, planned size 0), so a rebuild
  with `rg_aliasing` off no longer reports the previous build's plan, and `rg_release` resets each
  node's batch, so `rg_node_batch_idx` returns -1 once the schedule is dropped.
  `rg_transient_offset` returns 0 until the planner runs, as its comment now says (it said -1)
  (audit #393).
- **`gpu_render_pass_bind_texture_layer` refuses a layer at or past `MABDA_MAX_TEXTURE_ARRAY_LAYERS`
  (256)** on every backend, before the backend's slot, `GPU_ERR_TEXTURE` with the reason recorded; a
  negative layer, refused before, now records a reason too. 4.5.2 refused only a negative layer, and
  native AMD wrote any other into the descriptor its sampling shader reads (audit R1-12).
- **`rg_execute_mq` on native AMD leaves the context's current-queue stash as the caller set it**
  (`gpu_ctx_set_current_queue`), whatever the result. It cleared it to 0, so a queue the consumer
  had stashed was lost and its later queue-targeted dispatches silently stopped going to that queue
  (audit #398).
- **`rg_to_dot` escapes the graph and node labels**: a `"` or a backslash in a label is written with
  a backslash before it, so any label gives valid DOT. A quote ended the quoted ID early, a trailing
  backslash escaped the closing quote, and `\N` in a node label became a graphviz substitution
  (audit #399).
- **`compute_dispatch` releases its command encoder and returns 0 when wgpu begins no compute
  pass**, instead of setting the pipeline, dispatching and ending on a NULL pass encoder, as the
  render graph's compute nodes refuse one. Tests now pin its 4.3.1 releases (the pass and command
  encoders, the pass descriptor on the stack) and the wgpu buffer and texture readbacks, which
  allocate nothing once warm (4.3.1 LOW-2, regression check RG-12).
- **`rg_execute`'s unbuilt-graph, null-device and null-queue refusals** are each pinned alone
  (`test_rg_execute_guards_each_refuse`, under a launcher table that would create, finish and
  submit). The tests passed device 0 and queue 0 together, so a regression in any one guard still
  passed (audit #1041).
- **Render-graph paths no test reached are pinned**: the wgpu executor's debug group per node;
  `rg_build_ctx` and `rg_execute_mq` on a wgpu context (a graph built on another one refused) and on
  Intel (`GPU_ERR_NOT_IMPLEMENTED`); `rg_add_copy_tex_buf` copying its 72-byte args; native AMD's
  buffer-copy node on its TRANSFER queue, its offset refusal and a queue that cannot be acquired;
  and `rg_to_dot` at a cap of exactly its length (audit #396).
- **`test_audit_rpb_label_fits` catches the overflow it guards**: it passed with `rpb_new`'s
  original 80-byte allocation too, since the label's high half landed in the vec allocated after the
  builder, and now checks that vec comes through the label write intact (2026-04-19 HIGH-2,
  regression check RG-9).
- **`wgpu_string_view`'s 4 KiB label cap is pinned** (`test_audit_string_view_bounded`): only the
  helper under it was tested, so `wgpu_string_view` back on an unbounded length passed every suite.
  A 4159-byte label must give length 4096 (`WGPU_LABEL_MAX_BYTES`) (2026-04-19 LOW-4, regression
  check RG-10).
- **The textured wgpu draw's sampler, group-0 layout and layer-buffer refusals are tested**
  (`test_wgpu_textured_draw_refusals`): each returns `GPU_ERR_OTHER` with nothing set, drawn or
  cached. Of its four null-handle refusals only the bind group's was tested (2026-06-15 TS LOW-2,
  regression check RG-20).
- **A wgpu render-graph transient texture with a format wgpu-native cannot convert is refused at the
  build** (`GPU_ERR_TEXTURE`, the reason recorded, nothing created): Undefined (0), anything past
  webgpu.h's last value (0x65) other than wgpu.h's NV12 / P010. wgpu-native's
  `wgpuDeviceCreateTexture` panicked on them across the C ABI, aborting the process. A format or
  usage past 32 bits, which `rg_add_transient_texture` packs into one field, is refused the same
  way; a usage bit 32 used to change the format silently (audit round 3, from the #387 repair's
  notes).
- **The render graph's sort and aliasing planner reuse scratch vecs the graph keeps**, so a repeat
  `rg_plan_aliasing_stats` query and a rebuild after `rg_release` no longer allocate them. Each
  query bump-allocated ten new vecs, about 1.5 KB that was never freed (1520 bytes on a 5-transient
  chain), so a query every frame grew the heap without bound. Each rebuild also made the sort's two
  new vecs (304 bytes), and the plan's ten as well with `rg_aliasing` on (1824 bytes in all) or on
  native AMD, where `rg_build_ctx` plans its backing on every build. The scratch block (56 bytes) is
  made at the graph's first build or plan, and each vec at its first use, so a build that does not
  plan (`rg_build`, or `rg_build_ctx` on wgpu, with aliasing off) makes only the sort's two: its
  first build makes 56 bytes more than in 4.5.2, and later builds make none. `RG_STRUCT_SIZE` grows
  from 80 to 88 bytes: +80 holds the block's pointer, and the block's layout (`RgScratch`) is in the
  struct header. On native AMD with aliasing on, `rg_build_ctx` now plans the graph once, in its
  backing; it used to plan it twice on the same inputs. `rg_schedule` still makes a new schedule
  after each build, and native AMD still makes new transient views, as `rg_release`'s comment says.
  The planner bench's comments now say that a query made ten `vec_new` calls (they said four) and
  makes none now (audit #389).

### Fixed — textures, assets and the BC codecs
- **`gpu_ctx_supports_format` answers by the backend's kind.** It asked every context that was not
  native AMD as a wgpu one: on native NVIDIA the nouveau channel id went to the wgpu adapter query,
  a SIGSEGV in a native program on any compressed DDS or KTX2 load (or on the call with a compressed
  id), and a context with no backend faulted too. wgpu answers as before; NVIDIA, Intel and a
  context with no backend answer 0 for every id but RGBA8 (NVIDIA has no create for any other
  format), so such a load is refused with `GPU_ERR_FORMAT_UNSUPPORTED` before anything is created
  (audit #122).
- **PNG and JPEG loads no longer keep their decode for the life of the process.** Through 4.5.2 each
  load decoded on the bump heap, which cannot free, and kept its pixels, working buffers and image
  record. `gpu_texture_load_png` / `_jpeg` and their mipped forms now decode through chitra's
  budgeted entry (`chitra_image_decode_budget_via`) with an allocator that maps each block on its
  own, and free the image on every path once the upload has copied the pixels: 20 loads add 0 bytes
  of heap (audit #123 / #132).
- **A single-level 2D DDS or KTX2 loads sampleable.** Every 2D file was created with
  `gpu_texture_create_2d_fmt_mipped`, LINEAR storage with no T# on native AMD, so the load succeeded
  and `gpu_render_pass_bind_texture` then refused a texture that wgpu samples. A one-level file now
  takes `gpu_texture_create_2d_sampleable` (the same texture on wgpu; one with a T# on native AMD,
  tiled for BC). A mip chain, and `gpu_texture_load_png_mipped` / `_jpeg_mipped`, stay storage-only
  on native AMD, as the loader docs and `docs/guides/native-migration.md` now say (audit #133 /
  #128).
- **A DDS file is checked for every level and image before its texture is created**, as KTX2 has
  been since 4.5.0. Both DDS paths created the texture first: a 148-byte DX10 header declaring an
  8192 RGBA8 cube made a 1.5 GiB GTT allocation on native AMD before the load failed. Such a file is
  now refused with `GPU_ERR_CONTAINER_PARSE` and nothing is created (audit #124).
- **A KTX2 or DDS cube whose faces are not square is refused** by the parse
  (`GPU_ERR_CONTAINER_PARSE`), before anything is created. The loaders made a width x width cube and
  sized each face width x height, so a file of about 400 KB (8192 x 1 RGBA16F) made a 3 GiB cube on
  wgpu before its first face write failed with `GPU_ERR_BUFFER` (audit #125).
- **The texture loaders say why they refused.** `gpu_texture_load_dds` / `_ktx2` / `_png` / `_jpeg`,
  `_png_mipped` / `_jpeg_mipped` and `gpu_texture_load` record each refusal they find on the error
  channel, and all but the KTX2 level checks return it as the Err's detail too, where most were a
  bare code the handle|0 forms dropped: a malformed or truncated header, a legacy bitmask DDS or a
  1D KTX2 (each named), a format the backend cannot sample, a level not in the file, chitra's
  reason, a build without `-D MABDA_PNG` / `-D MABDA_JPEG`. The codes are unchanged; a failure
  passed up from a create, write or generate is not recorded again (audit #135).
- **The texture create dispatchers record why they refused** (`gpu_last_error_message`), as
  `gpu_render_target_create` does, and still return 0: a side not positive or past 8192, a mip or
  layer count out of range (`GPU_ERR_TEXTURE`), an unknown format id (`GPU_ERR_FORMAT_UNSUPPORTED`),
  or no backend slot for the create (`GPU_ERR_NOT_IMPLEMENTED`; NVIDIA has only the RGBA8 one).
  `gpu_texture_write` / `_read` on a backend without the slot (every shipped backend fills both)
  return `GPU_ERR_NOT_IMPLEMENTED`, as their siblings do, not `GPU_ERR_OTHER`, which stays for a
  null context or one with no backend (audit #28).
- **`gpu_caps_supports_format` answers 0 for a null caps** and a compressed id; it read the bitset
  from address 120. Its doc now says what it answers: RGBA8 and the compressed families only, since
  a GpuCapabilities holds just that bitset, so a render id answers 0 there and is
  `gpu_ctx_supports_format`'s question (audit #136).
- **The DDS and KTX2 layered loaders share one cube-or-array create** (`_asset_create_layered`), as
  the four PNG / JPEG loaders now share one body (`_asset_img_load`). The re-checks of an invariant
  an earlier check owns stay, as defense, with a comment naming that check. No behaviour change
  (audit #142).
- **`gpu_texture_load_png_mipped` / `_jpeg_mipped` are tested**
  (`test_png_jpeg_mipped_orchestration`); nothing called them. It pins the full-chain create at the
  image's size, the whole level-0 write, then one generate; a refused write or generate releases the
  texture and returns its code, and a refused write is not followed by a generate (audit #138).
- **The DDS / KTX2 loader branches that nothing exercised are tested**: the DDS mip walk (each
  level's offset and size), a legacy DDS cube, the dwSize / zero-side / 1D refusals, and the release
  after a refused write on every loader path (2D, chain, array, cube, a zlib cube) (audit #139).
- **Every format id is checked against every per-format function** (`test_texfmt_table_invariants`):
  block geometry, data size, the wgpu value, the compressed / render partition, the compression
  family and the sRGB twins, in one loop, so a format appended later cannot miss one. It is the
  first test of BC6H's family (that it has one); all 28 ids pass (audit #140).
- **BC1's three-colour fit reaches the one-colour optimum.** A block with a transparent texel takes
  three colours, and that fit had no one-colour step, so a solid colour beside cut-outs came out up
  to 4.5 times the reachable error (grey 51 decoded (49, 52, 49) where (50, 51, 50) fits). Two
  midpoint tables (`_BCN_TAB_ENTRIES` 1040 → 1552) now give the mean colour's best pair, tried after
  the one-code search and searched again when it wins; the quality bar gains two punch-through
  images (10828 → 8870 and 7096 → 5464) (audit #0).
- **BC4 / BC5 / BC3-alpha refine their endpoints** (`_bc4_refine`). The search around the block's
  extremes had no refinement step; it now ends as the colour fit does: up to two least-squares
  solves from the winner's indices (its mode kept, each tried with its 8 neighbours), then one-step
  moves while they help. On the bar's noise image BC4 goes 264505 → 228824 (30.03 → 30.66 dB) and
  BC5 519665 → 456349; the BC4 / BC5 bars are re-pinned 1% above. The six-value fallback for a block
  of only 0s and 255s, which could never win, is gone (audit #13 / #2).
- **`_bc4_try` stops a candidate once it can no longer win** (BC4, BC5, BC3 alpha), scoring 23 to
  71% fewer texels on the bar images; the stop changes no output byte. The BC4 / BC5 / BC3 bytes of
  three bar images are now pinned by hash, so later speed work must keep them (audit #14).
- **A partial block is fitted to the image's own texels** (`_bc_encode_image`, every BC format). The
  edge texels repeated into it weighed in its fit (a 2 x 2 image's 1 : 3 : 3 : 9), though only the
  image's texels are sampled: on the test's 2 x 2 image BC1 goes 56648 → 51276 and BC4 / BC5 25 → 15
  / 42 → 30, BC7 on small images 197275 → 187784 summed; a full block is unaffected. BCn padding
  still decodes as the edge texel it repeats; BC7 padding takes the nearest colour of its own
  subset, and a subset holding only padding is fitted to that padding (audit #12).
- **The principal-axis helper no longer locks onto a lesser axis** (`_bc_axis`: the BC1 / BC3 colour
  fit and BC7). Its power iteration started from the covariance column of the largest variance,
  which is orthogonal to the principal axis when that axis has no weight on that channel (the
  comment said never). When the axis found holds under half the trace, the other columns are now
  tried and the largest v'Cv / v'v kept: a block whose R varies apart from G = B goes from 80152
  (fitted along R, BC1) to 57760; the bar images' errors move by under 0.25% (audit #11).
- **One image loop for every BC coder.** `mabda_bc7_encode` / `_decode` and the BC1 / BC3 / BC4 /
  BC5 coders all run through `_bc_encode_image` / `_bc_decode_image` (`src/texture_bcn.cyr`), so the
  image contract (guards, block order, partial blocks) exists once. The helpers BCn shares with BC7
  drop their `_bc7_` prefix (`_bc_rows_fit`, `_bc_rdiv`, `_bc_clamp8`, `_bc_stats`, `_bc_axis`), and
  `src/lib.cyr` and `texture_bcn.cyr`'s header say the two modules need each other. No API change
  (audit #17).
- **The unused `_BC1_RES` constant is gone** (`src/texture_bcn.cyr`): dead since 4.5.2, it shipped
  in `dist/mabda.cyr` (audit #18).
- **The BCn tables are pinned by hash** (`test_bcn_tables_pinned`), both tie rules included, with
  the new midpoint tables pinned apart. 4.5.2's surviving mutation, reordering ties between equally
  good one-colour pairs, now fails the suite (audit #15).
- **The by-id BC API's BC7 route and sRGB-id mapping are tested**: `mabda_bc_decode` with BC7,
  BC1_SRGB, BC3_SRGB and BC7_SRGB, and `mabda_bc_encode` with BC7_SRGB byte-compared with
  `mabda_bc7_encode`. Deleting the BC7 branch or the UNORM mapping had passed both suites (audit
  #16).
- **A first BC1 / BC3 / BC4 / BC5 decode builds only the part of the table it reads**
  (`src/texture_bcn.cyr`). The first decode built the encoders' whole table: about 2.6 million
  search steps, up from 1.3 million in 4.5.2 because this release added the midpoint tables. The
  decoders read only its 16 BC4 weight entries, and the first decode of one block measured 22 to 35
  ms. A first decode now allocates the table and writes only the weights (`_bcn_init_weights`: one
  allocation and 16 stores). The first encode writes the rest into the same table (`_bcn_init`).
  That function is now guarded by `_bcn_enc_ready` rather than by whether the table is set, so an
  encode after a decode still builds its tables. The table is set once (`_bcn_tab_publish`, a
  compare-and-swap). When a first decode races a first encode on another thread, both use the table
  published first and the encoder fills it, so no encode reads a weights-only table. The encoders'
  output bytes are unchanged. `test_bcn_decode_builds_only_the_weights` pins a decode followed by
  the first encode, and `test_bcn_table_is_set_once` replays the race in one thread (audit #466).

### Fixed — the public API and the error channel
- **`gpu_buffer_copy` / `gpu_queue_transfer_copy` on wgpu** leaked a command encoder on every call,
  and a copy wgpu refused at finish returned 0, with nothing copied and its error left for a later
  `gpu_error_take`. The encoder is released, a refused copy returns the launcher's recorded error
  (`GPU_ERR_VALIDATION` when it recorded none) with wgpu's reason, also reported to an error scope
  open on the context, and a null encoder is `GPU_ERR_OTHER`. A buffer copied onto itself returns 0
  without reaching wgpu, which refuses it, as on native. (audit #3 / #75 / #91)
- **`GPU_BUFFER_USAGE_MAP_READ` / `MAP_WRITE` have no effect on wgpu, as on native**: wgpu's
  `gpu_buffer_create` drops them and gives every buffer COPY_SRC | COPY_DST. WebGPU's pairing rules
  left a MAP_WRITE buffer without COPY_DST, so `gpu_buffer_write` into it returned 0 and wrote
  nothing; a MAP_READ buffer was no copy source; and MAP_* with any other usage was refused at
  create. Nothing maps a `gpu_buffer_create` buffer on wgpu (`gpu_buffer_map` answers 0 there).
  (audit #95)
- **`gpu_buffer_release(ctx, 0)` and `gpu_shader_module_release(ctx, 0)` on wgpu** aborted the
  process: wgpu-native panics on a NULL release. Both are no-ops now, as on native. (audit #78)
- **The wgpu `gpu_buffer_read` bounds its window without overflow**, as the write does: an offset
  near 2^63 wrapped `off + n` past both checks and sent wgpu a staging copy from that offset. It
  returns `GPU_ERR_BUFFER` before it makes a staging buffer or a copy. (audit #83)
- **`read_buffer` / `read_buffer_capped` return 0 for a null buffer**; it reached
  `wgpuBufferGetSize`, which panics on NULL, a process abort. (audit R1-10)
- **`storage_buffer_write` refuses a write past the buffer's byte capacity, and a negative count.**
  The 2.3.0 MED-5 fix clamped only `storage_buffer_wrap`'s metadata, so a clamped wrap (64 bytes,
  count 128, element size 8 stored as 1) or any `storage_buffer_wrap_raw` view let a write past the
  buffer reach wgpu (128 bytes into the clamped wrap's 64): 2.3.0's "enforces `capacity ≥ count ×
  element_size`" held for the wrap's metadata only. A negative count reached wgpu as a huge size.
  (2026-04-19 MED-5, regression check RG-1)
- **`growable_buffer_update` refuses a negative size, and null `data` with a size**, before it
  creates or writes anything (-1, `GPU_ERR_BUFFER` recorded), as `storage_buffer_write` now refuses
  a negative count: a negative size reached `wgpuQueueWriteBuffer` as a huge u64, and null data made
  wgpu-native copy from address 0. A grow whose create returns NULL with no error records a reason
  too. (round-2 audit review)
- **`gpu_caps_uniform_fits`, `gpu_caps_storage_fits` and `webgpu_uniform_fits` answer 0 for a
  negative size**, which compared below every limit and answered 1, so an underflowed size passed;
  the two caps forms also answer 0 for a null caps record, which they read at address 40 / 48.
  (audit #1004)
- **A wgpu shader-module create that returns 0 always sets `gpu_last_shader_error()`**, to native's
  code for the same input: `SHMOD_ERR_NULL_CTX` / `_NULL_WORDS` / `_TOO_SHORT` / `_SRC_KIND`,
  `CMP_ERR_VALIDATE` for a SPIR-V binary the stream check refuses, and `SHMOD_ERR_VALIDATION` when
  wgpu returns no module, scoped or not. After a create that worked, a refused SPIR-V binary read as
  0, no error. (audit #80 / #96)
- **`gpu_shader_module_create` / `_create_spirv`** set `gpu_last_shader_error()` to
  `-SHMOD_ERR_NULL_CTX` when they refuse a null context, or one with no backend or no shader-module
  slot (refusals new in 4.5.3; 4.5.2 faulted there), as every backend slot does for a null one. A
  null context left the previous call's code: 0, no error, after a create that worked. (audit R1-11)
- **A null shader source is refused, not read.** The SPIR-V header check (`_spirv_validate`) refuses
  a null pointer first, so `spirv_validate_stream` and `spirv_count_instructions` return their
  refusal, and `shader_cache_get_or_compile_spirv` returns 0 with `SHMOD_ERR_NULL_WORDS`; native
  AMD's `gpu_shader_module_create_spirv` returns 0 with `SHMOD_ERR_NULL_WORDS` (its f64 check read
  address 20 first); and the shader cache's get, set and get-or-compile, WGSL and SPIR-V, take it as
  no source (a set returns `GPU_ERR_OTHER`). (audit #9)
- **`compute_pipeline_new` returns 0 with `GPU_ERR_OUT_OF_MEMORY` recorded** when it has no memory
  for its layout entries; its entry loop wrote from address 0. A `storage_count` of 2^61 + 1, whose
  `* 120` wrapped to 120 and let the loop overrun the heap in 4.5.2, is pinned as refused by the
  8-binding cap 4.5.3 adds (`WEBGPU_MAX_STORAGE_BUFFERS_PER_STAGE`). (audit #1003)
- **`shader_cache_get_or_compile` / `_get_or_compile_spirv` build the shader source and module
  descriptor on the stack**: each cache miss took 56 bytes of heap that were never freed. (audit
  #209)
- **The shader and texture caches remap keys 0 and all-ones** through `_cache_safe_key`, as the
  pipeline and bind-group caches do: a shader whose hash was one of them, or a texture cached under
  one, was never cached. The shader cache's byte compare keeps a stand-in key from matching another
  source. (2026-07-01 L3, regression check RG-6)
- **A second `gpu_context_release` of a wgpu context releases nothing.** The release slot zeroes the
  instance, adapter and device it released, and the queue handle; a second release released the
  three again, a use after free inside wgpu-native (the launcher holds no reference of its own).
  (audit #82)
- **`backend_kind(0)` answers `BACKEND_KIND_NULL`**, as `backend_get_slot` answers 0: it read
  address 80, so `gpu_ctx_supports_format`, and with it a compressed DDS / KTX2 load, faulted on a
  context never wired with a backend. (audit #84)
- **`gpu_caps_detect_texture_compression` answers 0 when no launcher table is installed** (every
  native program) instead of reading slot 38 from a null table: `gpu_ctx_supports_format` passed it
  a native NVIDIA context's channel id, so loading a compressed DDS / KTX2 there crashed the
  process. (audit #76)
- **`backend_is_complete` walks slots 280..328 and `texture_info` (656) too**: the per-level and
  per-layer uploads, the format-mipped create, arrays, cubes and the layer-select bind, which wgpu
  and native AMD both fill. The walk stopped at 280, so a builder missing one of them read complete.
  (audit #88)
- **The wgpu backend's `ctx_create_from_preinit` slot returns 0**, as native AMD's and NVIDIA's do:
  it was an unused second context builder that skipped `gpu_context_from_preinit`'s v4.0.1 AMD
  vendor guard. Nothing dispatches the slot. (audit #86)
- **The wgpu legacy draw slot refuses a vertex or instance count below 0 or past 0xFFFFFFFF**
  (`GPU_ERR_OTHER`) before it encodes anything, as `gpu_render_pass_draw` now does: wgpu read -1 as
  0xFFFFFFFF, a draw of about 4 billion vertices that the vertex-less legacy pipeline gave it
  nothing to bound. A count of 0 stays wgpu's no-op draw. (audit #79 / #94)
- **A compute pass's record given to a wgpu render-pass slot** is pinned as refused, the reason
  recorded and the record left whole: the bind, layer bind, draw and end refuse the context's own
  compute record and a pooled one by their kind tag, and a bind refuses an ended one, which has no
  pass encoder. A bind on the context's own compute record overwrote the `gpu_compute_dispatch`
  cache pointer and wrote 8 bytes past the render state. The layer bind's slot also refuses a layer
  of 256 (`MABDA_MAX_TEXTURE_ARRAY_LAYERS`) or more (`GPU_ERR_TEXTURE`), which no texture has.
  (audit #97)
- **The textured legacy wgpu draw** fetches its pipeline's group-0 layout once and keeps it until
  the pipeline is released, where every draw fetched and released one; a layered draw binds the
  context's 16-byte uniform buffer for its layer, made and written at that layer's first draw and
  released with the context, where every layered draw created, wrote and released one. (audit #110)
- **Reading a wgpu surface frame after `gpu_surface_present`, a resize or a reconfigure** returns
  `GPU_ERR_TEXTURE` with the reason recorded; it handed the copy shim a NULL texture, which aborted
  the process inside wgpu-native. A write to such a frame is refused the same way. (audit #93)
- **wgpu compressed uploads (`gpu_texture_write_level`, `_write_layer_level`) size the copy extent
  in whole blocks.** wgpu refused a level under one block or off the block grid (a full DDS / KTX2
  chain's 2 x 2 and 1 x 1 levels, level 1 of a 100 x 100) while the write returned 0, so those
  levels stayed zero. Uncompressed formats are unchanged. (audit #74)
- **`gpu_texture_view_create` refuses a level count past 32 and a layer count past
  `MABDA_MAX_TEXTURE_ARRAY_LAYERS` (256)**, the reason recorded. A count near 2^63 from a base above
  0 wrapped the wgpu backend's range check and reached wgpu as the rest of the chain (0xFFFFFFFF),
  and the view's record claimed 2^32 - 1 levels or layers. (audit #46)
- **`gpu_render_target_read` and `gpu_texture_copy_rect` record why they refuse**, as the rest of
  the target tier does: a null ctx, target or destination, a non-positive `n`, and a backend without
  the call (`GPU_ERR_NOT_IMPLEMENTED`; "texture copy: this backend has no texture copies" on native
  AMD and NVIDIA, where the previous call's message stayed). A null ctx in
  `gpu_render_target_create`, `gpu_render_pass_begin_desc` and `gpu_texture_view_create` records its
  reason too. The codes are unchanged. (audit #23 / #48)
- **The draw-time calls and the compute pass calls record why they refuse.**
  `gpu_render_pass_set_*`, `_draw_vertices`, `_draw_indexed` and the compute tier's pass calls
  returned the bare code, so `gpu_last_error_message()` held an earlier call's reason. Each argument
  check, a null pass, and a backend without the call (named in the message; on native AMD and
  NVIDIA, every draw-time call but set_pipeline and draw_vertices) now records one. The codes are
  unchanged. (audit #24)
- **`gpu_render_pass_draw_vertices` / `_draw_indexed` refuse a count or first past 0xFFFFFFFF**
  (`GPU_ERR_OTHER`, reason recorded), as `gpu_render_pass_set_scissor` did: wgpu takes them as u32
  and the native draws store 32 bits, so 0x100000003 vertices drew 3. (audit #26 / #121)
- **A NaN viewport depth, x or y, and a NaN pass clear depth are refused at the call**
  (`GPU_ERR_OTHER`, reason recorded). `f64_lt` / `f64_gt` are false on a NaN, so the [0, 1] checks
  let one through: wgpu dropped the frame at the pass's end for a depth, and passed an x or y on to
  the driver. (audit #27)
- **`gpu_pipeline_desc_vertex_preset` is all or nothing.** Only the last attribute's result was
  returned, so a preset whose @location an earlier buffer held returned 0 with that attribute
  missing and its buffer left behind; it now takes the buffer off again and returns the refusal, its
  reason recorded. (audit #20)
- **`gpu_pipeline_desc_vertex_attribute` follows WebGPU's offset rules**: a multiple of min(4, the
  format's size), so an 8x2 attribute may sit at 2 mod 4 (wgpu takes it; mabda asked 4 of every
  format), and a stride-0 buffer's attributes must end inside 2048 (unchecked before). The stride
  test no longer wraps for an offset near 2^63, which it accepted. (audit #21)
- **A record pool no longer takes another pool's record for its own.** Every pool's trailer carried
  one LIVE tag, so a pool handed another's shorter record (`gpu_bind_group_free` on a pass
  descriptor) or a run of records whose stride lined up read past it onto a live neighbour's
  trailer, accepted it, zeroed the neighbour and queued a record over it. The tag now carries its
  pool, so the wrong `gpu_*_free` gets `GPU_ERR_OTHER` and a `surface_state_new` record is never
  queued; the builder frees' docs add that they take nothing else, since the check reads past the
  pointer. (audit #19 / #43)
- **`rg_execute` (and `rg_execute_mq` on a wgpu context)** releases its command encoder on every
  path and each compute pass encoder after its end, and fills the compute pass descriptor on the
  stack (`wgpu_compute_pass_descriptor_fill`, @internal): every execute leaked an encoder, plus a
  pass encoder and 32 bytes of heap per compute node. A compute node whose pipeline is 0 or released
  makes it return 1, `GPU_ERR_PIPELINE` recorded and nothing submitted: pipeline 0 read address 0,
  and a released one reached wgpu-native as a NULL pipeline. (audit #4 / #34)
- **Launcher slot 36 no longer leaks the adapter's strings.** It holds `wgpu_shim_adapter_get_info`,
  which copies the four strings `wgpuAdapterGetInfo` returns with ownership (up to 255 bytes each)
  into storage the launcher owns and frees wgpu's with `wgpuAdapterInfoFreeMembers`; every context
  creation leaked them (audit 2026-07-02 accepted it, believing the free needed a new slot). Same
  slot and arguments, still 84 slots; the views stay valid until the next call and must not be
  freed. (audit #38)
- **The reference launcher requests `TimestampQuery`** when the adapter has it; it never did, so
  `gpu_timestamps_new` refused on every device. Slot 43 returns the queue's own period from
  `wgpuQueueGetTimestampPeriod` (nanoseconds per tick; 0 for a null queue) instead of 1.0 for every
  adapter. (audit #7)
- **The launcher's label shims (slots 26, 29, 58 and 80) measure a label with a scan capped at 4096
  bytes** (`WGPU_LABEL_MAX_BYTES`, the cap the Cyrius side has applied since audit 2026-04-19 LOW-4)
  instead of an unbounded `strlen`; `rg_to_dot` cuts a graph or node label at the same 4 KiB instead
  of scanning to its first NUL. (audit #8)
- **A failed GPU pre-init says why on stderr**: the adapter and device request callbacks print
  wgpu's status and message, and `preinit_gpu` names the step that failed. mabda still sees any of
  these as a null preinit, which `gpu_context_from_preinit` reports as `GPU_ERR_ADAPTER_NOT_FOUND`.
  (audit #40)
- **`wgpu_device_create_shader_module_spirv_passthrough` answers 0 without calling launcher slot
  66**, as `gpu_wgpu_spirv_passthrough_supported` answers 0 for every device: no device on the
  pinned wgpu-native can serve it, and a caller that skipped the gate reached the slot. (audit #10)
- **`wgpu_adapter_get_limits`, `wgpu_device_poll` and `wgpu_surface_present` return the low 32 bits
  of their WGPUStatus / WGPUBool**, as the 4.5.0 and 4.5.2 wrappers do, and
  `wgpu_command_encoder_copy_texture_to_buffer` returns 0, not what its void shim left in rax. No
  caller read these results. (audit #39)
- **A PNG or JPEG with a side past 8192 is refused from its header** (IHDR, or the first SOFn)
  before the decode, as `GPU_ERR_TEXTURE` with the reason recorded. It was decoded in full, only for
  the create to refuse it; the PNG / JPEG decode budget 4.5.3 adds bounds only the area, which 16384
  x 1 (64 KiB) passes. (audit R1-23)
- **`profiler_end_frame` drops a full history's oldest frame with the stdlib's `vec_remove`**, a raw
  shift, in place of a private one that made two bounds-checked calls per entry every frame;
  `profiler_reset` clears the history with `vec_truncate`, where it popped one entry a call. The
  history's contents and order are unchanged. (audit #212)
- **Assertions that could not fail.** The BC quality bars passed a failed encode or decode, whose -1
  sat under every bar (BC7's noise and blurred-noise bars are also re-pinned 1% over the 4.5.3
  principal-axis fix's measurements, about 6% and 7% tighter); `buffer.tcyr` tested copies of
  `uniform_buffer_new`'s and `storage_buffer_write`'s checks, not the functions; and a later check
  returning the same code hid the KTX2 parser's 80-byte header guard, `gpu_texture_load`'s 4-byte
  minimum and `gpu_pipeline_desc_vertex_attribute`'s 16-attribute cap, now each pinned by an input
  only it refuses or by its reason. (audit R1-25 / #1045 / #1044 / #1050)
- **Suite hygiene**: `asset_load.tcyr` returns its assert summary as its exit code, as every other
  suite does (its binary exited 0 on a failed summary, which only `cyrius test`'s summary check
  caught), and `errors.tcyr`'s stack pass record has room for a pool record's trailer. (audit R1-24)
- **Guards and layouts no test reached**, now pinned: the KTX2 level-span checks (a byteOffset
  inside the header or level index, a negative one, a ZSTD or ZLIB byteLength of 0 or less); the
  pipeline, bind-group and compute builders' capacity and negative-index guards, with each record's
  pool trailer left intact; and `vertex3d_attributes`, `instance_data_attributes`, `vertex3d_new`,
  the InstanceData writers, the colour setters and `profiler_with_alpha`. (audit #400 / #401 / #220)
- **Dispatch bounds**: a workgroup count past 65535 in y or z is pinned as refused by
  `gpu_compute_dispatch`, the v2 `compute_dispatch` (no encoder made) and both native slots, and
  `validate_dispatch` is tested on its own; `docs/guides/usage.md` no longer says nothing calls it.
  (audit #402)
- **Releases and readbacks no test reached**, now pinned: `gpu_bind_group_release`,
  `gpu_sampler_object_release` and `gpu_compute_pipeline_release` each reach their own wgpu slot
  (the last giving its pooled record back); `gpu_timestamps_resolve` / `_map` / `_unmap` with the
  2026-06-14 LOW-6 query-count clamp; `profile_end_record`; the render pipeline release returning
  its record to the pool it shares with compute pipelines; and `gpu_buffer_copy` on NVIDIA's real
  backend table, `GPU_ERR_NOT_IMPLEMENTED`. `programs/compute_tier_e2e.cyr` gains check E, its
  pipeline released. (audit #33 / #482 / #477)
- **Earlier audits' fixes, now pinned**: `texture_from_color`'s [0, 1] clamp, through the texel it
  uploads (2026-04-19 LOW-6, regression check RG-11); the explicit WGSL length the wgpu
  shader-module slot passes, not a NUL scan capped at 4 KiB (2026-06-14 MED-4, regression check
  RG-16); `shader_cache_get_or_compile_spirv` validating a blob before its cache lookup, even one
  `shader_cache_set_spirv` cached (an 8-byte blob, and a 20-byte one with a bad magic number;
  2026-06-16 Phase S review, regression check RG-22, audit #220); the GpuContext size test, renamed
  `test_gpu_context_size`, with the 4.3.0 and 4.5.3 field offsets (2026-07-01 L1, regression check
  RG-33).
- **`gpu_timestamps_resolve` refuses a null record or encoder (`GPU_ERR_OTHER`) and released
  timestamps (`GPU_ERR_BUFFER`)**, with the reason recorded and nothing encoded. A null record
  faulted. A null encoder went to wgpu-native, and so did a released record's zeroed query set and
  buffers (slots 42 and 28); wgpu-native panics on a null handle, which aborts the process.
  `gpu_timestamps_map` returns 0 for a null record and records `GPU_ERR_OTHER`, and the six
  accessors answer 0 for one. `gpu_timestamps_supported` answers 0 when no launcher table is
  installed, as in every native program, where it read slot 44 off a null table and faulted
  (`gpu_timestamps_new` is then Err). Its doc now says `device` must be a WGPUDevice (audit #228).

### Fixed — build, CI, tooling and docs
- **Program rules rebuild after a toolchain or stdlib change.** Every `programs/*.cyr` binary and
  object depended on `src/*.cyr` alone, so after a pin bump or a `cyrius deps` refresh the roll-ups,
  the seat closeout and the soak ran binaries the old toolchain built. Each rule now lists
  `PROG_DEPS`: `src/*.cyr`, the resolved `lib/*.cyr` less the git-dep bundles every cyrius compile
  re-copies (`docs/development/2026-04-30-toolchain-issues.md` E6), `cyrius.cyml` and the pinned
  compiler. New `make check-build-rules` (CI, test-all) holds every program rule to it (audit #441).
- **`make dist` regenerates every bundle** (`cyrius distlib --all`). It ran the bare `cyrius
  distlib`, which writes `dist/mabda.cyr` alone, so since 4.5.1 a `src/wlclient.cyr` edit or a
  version bump left a green `make test-all` facing CI's red `dist/mabda-wlclient.cyr` gate. New
  `make dist-check` (`cyrius distlib --check`) names a stale bundle and changes nothing, and `make
  check-build-rules` keeps `make dist` covering every `[lib.*]` profile (audit #440).
- **`make test-all` runs `lint`, `fmt-check`, `vet` and the smoke build.** README and CONTRIBUTING
  called it the full sweep (lint, fmt, vet, ...), but it ran no lint warning check, fmt check, vet
  or DCE smoke build, so a green `test-all` could meet a red CI. It now runs every gate of CI's
  Build & Test job but the bench and the ELF-magic check (it regenerates the bundles CI diffs), plus
  the version, doc-claim, workflow and dangerous-pattern checks of CI's other two jobs; `make
  check-build-rules` keeps the four in it (audit #447).
- **`make build-gpu-programs` runs in CI** (a new "Program compile check" step) and in `test-all`.
  Called a CI gate since 2.4.0, it had never run there, so a missing include or a renamed API in a
  hardware-gate program surfaced only on the next HW run. It now also fails on `cyrius check`'s exit
  code, not only on a printed warning, and checks each program with the `-D` flags its build rule
  passes (`-D MABDA_LOGIND`, `-D MABDA_PNG`). Its first full run found every program clean (audit
  #437).
- **CI checks the control-flow kernel fixture.** CI never ran `make check-cf-fixtures`, which needs
  SPIRV-Tools, so an edited `tests/spirv/control_flow/*.body` with a stale
  `tests/tcyr/spirv_cf_kernels.cyr` passed CI while the compiler suites tested the old kernel. CI
  now installs `spirv-tools` and runs it. New `make check-fixtures`, in `test-all` (which checked
  none of the three generated fixtures), checks all three and reports the control-flow one SKIPPED,
  not passed, where SPIRV-Tools is missing (audit #452).
- **`scripts/check-stack-array-sizing.py` reads `const`.** It read named constants only from `var`
  declarations, so once 4.5.0 made mabda's constants `const` it skipped every write sized by one
  (`BACKEND_SIZE`, `GPU_CONTEXT_SIZE`, the DRM ioctl requests): the overrun class it was written
  for. A write inside a top-level `if (C) { ...; return ...; }` no longer counts as unreachable when
  C is known true. On the 4.5.3 tree it checks about 34,900 writes where it checked about 24,100,
  still 0 out of bounds; its self-test grows from 39 to 52 cases (audit #436).
- **`build/dump_render_pm4` has a rule.** `programs/diagnostics/radv_capture_triangle` builds it
  through the root Makefile, which had none, so GNU make's built-in `%: %.o` linked it with plain
  `cc` and no launcher. The `gpu-baseline` target, whose `build/shader/cl_probe` nothing made, is
  removed, and the four GPU-hang diagnostics of the v3.0 bring-up moved from `scripts/` to
  `docs/archive/scripts/`. `make check-build-rules` now fails on a prerequisite no rule makes and on
  a program with no build rule (audit #457).
- **The workflows' token, installer and checkouts.** `release.yml` gave every job `contents: write`,
  the CI gate and the build job included; both workflows ran the cyrius installer from `main` rather
  than the pinned tag; and each checkout left its token in `.git/config` for every later step. Both
  workflows' top-level token is now read-only (only the release job asks for write), the installer
  comes from the tag `cyrius.cyml` pins, and no checkout persists credentials. New `make
  check-workflows` (CI, test-all) refuses a fetch from a `main` / `master` branch, a top-level token
  that is not read-only, a persisted checkout token and a hardcoded cyrius version (audit #450).
- **CI's dangerous-pattern scan catches the other spellings of fork, clone and exec.** It matched
  only `syscall( *59` / `syscall( *57` (tripping on `syscall(590`) and a `sys_system(` the stdlib
  does not define, so `syscall(SYS_EXECVE, ...)`, `sys_execve(...)`, clone, vfork and execveat
  passed. It is now `scripts/check-dangerous-patterns.sh` (`make check-dangerous-patterns`, CI and
  test-all): the `SYS_*` names and numbers, the stdlib wrappers, `lib/process.cyr`'s spawning API
  and libc spawners looked up by name, with a self-test that plants each (audit #460).
- **`make check-lib-wiring` refuses any symlink in `lib/`.** It refused only `lib/` itself being
  one, so a single linked file (say `lib/dynlib.cyr` into a cyrius checkout), the same cross-repo
  write hazard, passed; `cyrius deps` also lets such a link stand while its bytes match the pin's.
  It now names every symlink under `lib/`: files, dangling links, subdirectories, at any depth. New
  `make check-lib-wiring-guard` (CI, test-all) runs the guard in throwaway trees (audit #462).
- **`scripts/version-check.sh` checks the version strings consumers copy.** It checked the CHANGELOG
  header (its dots as regex wildcards) and README's Version line, and CI ran a CHANGELOG grep
  instead, so the `[deps.mabda]` tags lagged VERSION at several cuts (4.0.2–4.0.3, 4.1.1–4.1.2,
  4.3.1, 4.5.1). It now also checks those tags in the example consumer and three guides, README's
  file tree and the guides' "Written against" stamps, with a self-test; CI runs `make
  version-check`, and `scripts/version-bump.sh` lists every string to edit (audit #442).
- **The AMD seat closeout and the soak fail on a kernel log they cannot read.**
  `scripts/seat-closeout.sh amd` logged an empty or truncated journal (a user outside wheel / adm /
  systemd-journal gets nothing, exit 0) as "none (a clean boot)", and `scripts/soak.sh` ran with its
  dmesg detector blind. The closeout now records UNKNOWN and fails with `clean-boot-unknown`; the
  soak refuses to start, and fails a checkpoint whose log became unreadable. New `make
  check-kernel-log` (CI, test-all) runs both on stub journalctl / dmesg / make (audit #448).
- **`scripts/count-test-assertions.sh` runs every suite.** The first failing suite ended the run, so
  a second stayed hidden until the first was fixed. Each failure is now named, and a run with any
  ends with a PARTIAL sum (never a TOTAL), `FAILED: <suites>` and exit 1. Its header no longer says
  the `texture.tcyr` stack overrun, fixed in 4.1.3, is still there (audit #458).

### Docs and comments
Comment, header-block and guide text that contradicted the code, corrected without a behaviour
  change (each finding's record is in the audit's Appendix A):
- **Native AMD: queues, sync, resources and the render path:** Native AMD backend comments that
  contradicted the code are corrected; More native AMD header comments made true; The context and
  queue headers are true; Comment fixes in the amdgpu layer and the shader-kind comments; Two stale
  tracking pointers fixed (#165, #198, #207, #271, R1-39, #214, #230, R1-38, #281, R1-36, RG-27,
  RG-28).
- **Surfaces, the Wayland client, KMS, and native AMD PM4 and shaders:** wgpu surface comments match
  the code; KMS and native surface comments match the code; The ACQUIRE_MEM comments decode
  coher_cntl 0x28C40000 per gfx9.json; PM4 comments match the code; The DISPATCH_DIRECT doc names
  `GFX9_DISPATCH_INITIATOR` (0x45); GFX9 shader headers match their bytes and register values; Other
  GFX9 shader-module comments; 4.5.2's surface records given back "when wgpu refuses a
  configuration" (#69, #249, #263, #236, #298, #302, #238, #299, #304, #288, #1036, #309, #289,
  #50).
- **Native NVIDIA:** `gpu_shader_module_create_spirv` and `gpu_compute_dispatch` say that native
  kernels get no robust buffer access; Stale NVIDIA comments (#1008, #384, #372).
- **The native compilers (SPIR-V to GFX9 and SM75):** The native GFX9 compiler's open limits are
  tracked; The back ends' comments match the code; spirv_lower.cyr's and spirv_parse.cyr's comments
  describe the code; mir.cyr's design notes match the code; `OpSDiv`'s comment says what native
  division by zero gives (#360, #361, #1037, #347, R1-37, #323, #325, #324, #326, #1022).
- **The wgpu backend:** `gpu_shader_module_create` on native AMD; The wgpu shader and pipeline
  creates no longer say an invalid module cannot abort; The Backend slot table and the render pass
  docs say what the slots do; Surface docs match the code; `vertex.cyr` documents SkinnedVertex3D as
  the preset builds it; render_pipeline.cyr and render_pass.cyr comments; Stale comments and struct
  headers (#173, #182, #1005, R1-35, #185, #407, R1-42, #1025, #256, #210, #178, #480, #479).
- **The render graph:** The sort's edge contract; Render-graph comments (`render_graph.cyr`,
  `lib.cyr`) and the guide match the code; The guide's "Execution semantics"; The TransientResource
  header (#390, #395, #386, #391, R1-14, R1-15, #394).
- **Textures, assets and the BC codecs:** `src/asset_load.cyr`'s comments describe the code again;
  `src/asset_format.cyr` gives the unmapped sentinel as -1; `src/texture.cyr`'s comments describe
  the backends (#137, #130, #131, #29).
- **The public API and the error channel:** Backend comments; The wgpu FFI comments match the
  launcher; Builder, caps and compute-pass docs; Texture docs; Error-channel docs; Test comments
  (#89, #114, #35, #10, #30, #219, R1-41, R1-33, R1-34, #218, R1-43, #216, #215).
- **Build, CI, tooling and docs:** What still aborts on wgpu; CLAUDE.md's shader, test-context and
  JPEG rules; The consumer wiring docs; The render-graph guide; The native migration guide;
  SECURITY.md; Stale counts and inventories; CLAUDE.md's closeout pass and the Makefile's comments;
  The roadmap names every piece of open work the audit found; `scripts/soak.sh`'s header cites the
  archived punchlists (#1010, R1-53, #445, #444, #443, R1-44, #421, R1-40, #446, R1-47, #454, #455,
  RG-29, #453, R1-46, R1-45, #459, #456, R1-49, R1-50, R1-51, R1-52, #360, #461).

### Open
- What these repairs left is listed, each with its tracking entry, in the audit's "Open work this
  audit leaves" and "Decisions left to the maintainer" sections; every source comment that defers
  work names one of those roadmap entries or issue files.

### Security
- **External CVE sweep, 2026-11-17 → 2026-12-07** (51 advisories; the audit's "External CVE
  sweep"). Five kernel bugs on ioctls the native backends issue are unfixed in Linux 7.3.7
  (CVE-2026-143661 `drm/sched`, nouveau's synchronous VM_BIND, CVE-2026-143656 on Cezanne laptops,
  CVE-2026-143660, CVE-2026-143659 on vkms): SECURITY.md's "Deployment requirements" now asks for
  Linux 7.3.8 or later and, for the wgpu path, Mesa 26.3.1 or later (Mesa #16794). On the wgpu
  path, shader sources are screened against CVE-2026-124921's word-count wrap and malformed UTF-8
  (#1001, #1002), and vertex / index / binding windows are bounded before wgpu (#1006, #1007,
  CVE-2026-124915's class); the fixes for CVE-2026-135500, the naga panics and wgpu #10593 wait for
  a wgpu-native release on wgpu 31 or later (roadmap, "Blocked upstream"). CVE-2026-53313 /
  CVE-2026-53135, which the 2026-07-01 audit left to the next sweep, are kernel-internal and covered
  by the same deployment requirement.

### Verified
- **CPU:** 34 suites, **17,882 assertions**, 0 failed (4.5.2: 33, 9,312;
  `scripts/count-test-assertions.sh`, `build/logs/count-assertions-453final-20261207-201554.log`).
  Lint (with untracked deferrals) and fmt are clean over CI's whole file set, vet is clean, and
  every CI gate passes locally on the merged tree, the new ones included (program compile check: all
  132 programs; build rules; gate roll-ups; doc claims; dangerous patterns; workflow hygiene;
  kernel-log stubs; the two new fuzz harnesses). Both bundles regenerate from `src/`, unchanged on a
  second run.
- **Cezanne, native AMD** (`build/logs/test-native-all-453final2-20261207-200713.log`): `make
  test-native-all`, **85 passed, 0 failed, 3 skipped** (the DRM-master gates) of 88, the new gates
  included: `test-native-queue-burst-e2e` (HIGH #156), `test-native-spirv-f64-ldexp-e2e` (HIGH
  #348), `test-native-spirv-f32-div-e2e`, `test-native-dds-ktx2-sample-e2e` and
  `test-native-bo-create-fail-e2e` (a failed BO create's GEM handle is closed: mutation-checked on
  the GPU), and the #290 pitch gates, `test-native-npot-target-e2e` (mutation-checked on the GPU:
  with EPITCH back at width - 1 it fails) and `test-native-npot-linear-sample-e2e`. No amdgpu reset
  in the kernel log over the run.
- **Cezanne, wgpu** (`build/logs/test-gpu-453final-20261207-201002.log`): `make test-gpu`, **18 of
  18** gates, with the four checks round 2 wrote logged in full
  (`build/logs/wgpu-r2-checks-20261207-174921.log`): a 512 MiB buffer refused with wgpu's reason,
  10,000 copies adding 0 bytes of heap and 0 pages of RSS, a strip restart, two array layers in one
  pass, and a BC1 chain's tail levels byte-exact.
- **chew, NVIDIA TU116** (`build/logs/test-nvidia-all-453final2-20261207-200724.log`): `make
  test-nvidia-all`, **17 passed, 0 failed, 6 skipped** (the card-node gates) of 23; `make
  test-nvidia-spirv-compute-e2e`: 52 exact, 3 refused as expected, the eight new probes 64 / 64
  lanes each. The six SM75 encodings round 2 derived decode exactly under `nvdisasm -b SM75` (CUDA
  13.5).
- **Consumers** (scratch clones): ranga `cca5976` 48 / 0, 52 / 1 (its own filed row), 102 / 0, 54 /
  0 on the Cezanne, as at 4.5.0; soorat `055265d`'s MB1 probe 11 of 11 pipelines and the draw,
  MB2–MB5 8 of 8, and its suite green but `surface.tcyr`'s two size pins (see *Upgrading*).
- **Benchmarks:** CPU, `cyrius bench tests/bcyr/mabda.bcyr` on the Cezanne, three runs against the
  pre-audit baseline (`docs/audit/baselines/2026-12-07-4.5.3-pre-cpu-bench-baseline.csv` / `-post-`;
  `build/logs/bench-cpu-453final-20261207-201554-*`). The stdlib's own `memcpy` rows, code 4.5.3 did
  not touch, ran 3.8-4.5 % slower than at the baseline (the machine's drift), and most rows sit
  inside that band. Faster: `rg_plan_aliasing_stats_5` -28 % and `profiler_frame_8_passes` -34 %
  (the planner reuses its scratch vecs; `profiler_reset` truncates instead of popping). Slower
  beyond the drift, the cost of 4.5.3's new argument checks:
  `draw_indexed_plus_dynamic_group_dispatch` +21 % (47 -> 57 ns: `set_bind_group` now checks the
  group, the offset count and each dynamic offset's 256-byte alignment, `draw_indexed` its u32
  ranges) and `bgl_fill_pbr_ibl_6` +8 % (486 -> 527 ns over six entries). `make bench-gpu` was not
  run.
- **Not run:** the DRM-master gates on the Cezanne and the card-node gates on chew (a seated run:
  `make seat-closeout-amd`, `make seat-closeout-nvidia`), and the Wayland gate (`make
  test-surface-wayland-e2e`).

### Metrics
- **Findings:** 521 confirmed (2 HIGH, 70 MEDIUM, 300 LOW, 149 INFO), 490 fixed; 72 round-1
  carry-overs and 33 regression-check items settled; 21 candidates refuted.
- **CPU:** 34 suites (4.5.2: 33; `logind.tcyr` is new), **17,882 assertions** (4.5.2: 9,312).
- **Hardware gates:** native AMD 88 (4.5.2: 83), wgpu 18 in `make test-gpu` (4.5.2: 9), NVIDIA 23 in
  the new `make test-nvidia-all`.
- **Bundles:** `dist/mabda.cyr` 53,505 lines (4.5.2: 42,990).

### Next
- The maintainer's decisions the audit lists ("Decisions left to the maintainer"): among them the
  next launcher revision (R1-55, #1011), the deprecated removals for v5.0, the native zero-count
  draw, `GPU_LOAD_LOAD` on the native tier, and confirming the new public names
  (`gpu_surface_frame_addr` / `_pitch`, `rg_node_set_bind_group` / `_copy`, the native pitch
  helpers `native_linear_pitch_bytes` / `native_rt_pitch_bytes` / `native_tex_row_pitch`).
- The seat runs: `make seat-closeout-amd` (Cezanne, from a text console on a clean boot),
  `make seat-closeout-nvidia` (chew) and `make test-surface-wayland-e2e` (Hyprland).
- soorat moves to 4.5.3: its `surface.tcyr` stand-in context becomes `u8[216]` (or
  `GPU_CONTEXT_SIZE`) and its two struct-size pins follow (`GPU_CONTEXT_SIZE` 216,
  `BACKEND_SIZE` 672). Then v5.0 (`docs/development/roadmap.md`).

### Changed after the audit (in the 4.5.3 tag)
- **`make seat-closeout-amd` / `-nvidia` refuse to start where the seat gates cannot pass.** From a
  terminal inside a desktop session (`XDG_SESSION_TYPE` wayland / x11, or `WAYLAND_DISPLAY` /
  `DISPLAY` set), over ssh, or while the display manager is active, `scripts/seat-closeout.sh` now
  exits 3 before any gate runs, with the reason and the commands (stop the display manager from a
  text console, run, start it again) in its log. It used to run every gate and fail the DRM-master
  ones with `EACCES`, as the first 4.5.3 seat run did from a Hyprland terminal.
  `SEAT_CLOSEOUT_FORCE=1` runs anyway and logs the skipped check. `make check-kernel-log` (CI)
  holds each refusal, that no `make` ran before it, and the override.

### Fixed after the audit (in the 4.5.3 tag)
- **`programs/nvidia_surface_present_e2e.cyr` no longer promises 3 s a phase.** Its 180 frames are
  paced by the program's own CPU fill of the test card, about 150 ms (9 vblanks) a frame at chew's
  2560x1440, so a phase runs about 27 s, the same since 4.4.0 for both layouts. The expectation
  line and the header say so.

### Verified after the audit
- The 4.5.3 seat runs, on `a70cd6b`: `make seat-closeout-amd` on the Cezanne, 88 of 88 native gates
  and the example consumer on a clean boot; `make seat-closeout-nvidia` on chew, 23 of 23 with no
  reboot; `make test-surface-wayland-e2e`, 24 of 24 on both boxes.

## [4.5.2] — 2026-12-07

**soorat's remaining filings, and BC1 / BC3 / BC4 / BC5 encoders.** Four requests from soorat's
Cyrius port and its 2.0.1 audit, its ledger rows L28, L30, L31 and L41
(`docs/development/issues/archived/2026-12-0[34]-*.md`), and the texture-encoder follow-on the
maintainer chose to take now (`docs/development/issues/2026-10-13-gpu-texture-compression-encoder.md`,
which stays open for ASTC and the rest). Every
API change is additive. The launcher grows one slot, to 84 (the maintainer's call): a consumer
keeping its 83-slot copy keeps working, and only `gpu_caps_from_device` needs the new copy.

### Added — a texture's size and format (L31)
- **`gpu_texture_width(ctx, t)`, `gpu_texture_height(ctx, t)`, `gpu_texture_format(ctx, t)`**, on
  any handle `gpu_texture_create_*`, `gpu_texture_create_cube`, `gpu_texture_view_create`,
  `gpu_render_target_create*` or (wgpu) `gpu_surface_acquire_target` returns, on every backend. A
  view's size is its base level's. A null or released handle gives 0 (width, height) or -1
  (format; 0 is RGBA8). They take the context, as every texture call does, which the filing's
  sketch did not: a handle is its backend's record, and the three lay it out differently.
- **Backend slot 656, `texture_info`**, filled by all three backends. The native render-target
  records grow 40 → 48 bytes to carry a format field at their texture record's offset (+44 on AMD,
  +40 on NVIDIA; RGBA8, which the zeroed record already says), so one reader serves textures and
  targets.

### Added — R8 and R16F (L30)
- **`MABDA_TEXFMT_R8` (26) and `MABDA_TEXFMT_R16F` (27)** (`MABDA_TEXFMT_COUNT` 28): WebGPU's
  R8Unorm (0x01) and R16Float (0x09), 1 and 2 bytes a texel. On wgpu: textures, render targets
  (MSAA too), pipeline colour targets, `texture_2d<f32>` bindings and readback.
- **Not on native AMD**, which has no T# for them (`gpu_ctx_supports_format` answers 0), as for
  BGRA8, RGBA16F and RGB10A2. The mip blit does not take them, and KTX2 / DDS containers do not map
  to them.

### Added — the device's limits (L28)
- **`gpu_caps_from_device(ctx, caps)`** fills a GpuCapabilities' limit fields with the device's:
  `gpu_caps_max_texture_2d`, the uniform / storage binding and buffer sizes, bind groups, vertex
  buffers, the compute workgroup size and workgroups per dimension. On wgpu these are what the
  device was given, WebGPU's defaults (the launcher requests no limits): 8192, where the Cezanne's
  adapter offers 16384. mabda's texture creates also refuse a side past
  `MABDA_MAX_TEXTURE_DIM_2D` (8192), so validate against the smaller. The native backends answer
  `GPU_ERR_NOT_IMPLEMENTED`, and a launcher without slot 83 `GPU_ERR_FFI_SYMBOL`, each with the
  reason recorded.
- **Launcher slot 83, `wgpuDeviceGetLimits`** (`FN_COUNT` 83 → 84), called directly (two
  pointers), and its wrapper `wgpu_device_get_limits`. The `WGPULimits` offsets
  (`WGPU_LIMITS_*`, 152 bytes) were taken with `offsetof` against v29 `webgpu.h`; `WGPUStatus` is
  named (`WGPU_STATUS_SUCCESS`).
- **Backend slot 664, `device_limits`** (wgpu). `BACKEND_SIZE` 656 → 672.

### Fixed — builders, descriptors and records that were never freed (L41, Medium)
- **Record pools** (`src/resource.cyr`). A pool hands out zeroed records of one size and takes
  them back. A record given back is zeroed and queued; it is reused only once more than 16 are
  queued, so a second release, or a read through a stale handle, still sees zeros as before. A pool
  holds at most its peak live count plus those 16. A 16-byte trailer marks a record live or free,
  so a record given twice, or one no pool issued, is refused instead of queued.
- **`gpu_bind_group_layout_free`, `gpu_bind_group_free`, `gpu_pipeline_desc_free`,
  `gpu_pass_desc_free`, `gpu_compute_desc_free`, `gpu_surface_caps_free`.** A builder may still
  be reused after its create; free it once no more are made from it. Freeing one twice, or a record
  that is not that builder, returns `GPU_ERR_OTHER` with the reason recorded; a null is ignored.
  The builders were 776, 656, 4,112, 576, 64 and 168 bytes, each kept for good.
- **Given back by the wgpu backend:** a texture's, target's or view's record (80 bytes) at
  release; the record of a render or compute pass begun while the context's own was busy (48 / 32)
  at the pass's end; a pipeline's record (16) at release; a window or configured surface's record
  and its frame record (104 + 80) at `gpu_surface_release`, and when wgpu refuses a configuration. A
  surface's frame record stays with its surface while it lives.
- **On the stack:** the WGPUBufferDescriptor (48 bytes a buffer), the shader source and module
  descriptor (56 a module), and `gpu_render_pipeline_create`'s descriptor, fragment state and
  colour target (296 a pipeline): wgpu copies or only reads them during the call.
- **Not covered:** the v2 API's descriptor builders (`wgpu_descriptors.cyr`'s allocating forms,
  behind `buffer_create`, `texture_create_rgba8`, `compute_pipeline_create` and the like) and
  `surface_state_new`'s records still allocate per call. That path leaves the tree at v5.1
  (roadmap); the v3 public API soorat calls no longer does.

### Added — BC1 / BC3 / BC4 / BC5 CPU encoders (the texture-encoder follow-on)
- **`mabda_bc1_encode` / `_bc3_` / `_bc4_` / `_bc5_` and their `_decode`s** (`src/texture_bcn.cyr`),
  with `mabda_bc7_encode`'s arguments, block order, edge-texel repeat, returns (the bytes written,
  or a negative `GPU_ERR_*`) and threading. **`mabda_bc_encode(fmt, …)` / `mabda_bc_decode(fmt, …)`**
  take BC1, BC3, BC4, BC5, BC7 and the sRGB ids (BC1_SRGB, BC3_SRGB, BC7_SRGB: the same blocks,
  fitted to the sRGB-encoded bytes); any other id is `GPU_ERR_FORMAT_UNSUPPORTED`.
- **BC1** encodes a texel with alpha below 128 as transparent black, in the three-colour mode; an
  opaque block takes whichever of the four- and three-colour modes fits better. **BC3** writes its
  colour block for four colours, as the hardware always reads it. **BC4 / BC5** decode to (R, 0, 0,
  255) and (R, G, 0, 255), as sampling does.
- **The encoders** fit each block to their own decoder: a principal-axis fit, two least-squares
  refinements, the one-colour tables, then a one-code search per endpoint channel (colour); every
  endpoint pair near the block's range in both modes (BC4). Deterministic. They reuse BC7's
  statistics helpers.
- **The decoders give what the Cezanne's texture unit gives**, rules taken from dumps of random
  blocks sampled on it: colour thirds (43a + 21b + 32) >> 6 and the midpoint (a + b + 1) >> 1;
  BC4 in 64ths, as BC7 (9 .. 55 for eight values, 13 .. 51 for six). A BC4 value exactly at a
  rounding tie (about 2 in 100 in-between texels) is rounded up here, and the hardware rounds such
  a tie either way, by a rule not found: there it can read 1 lower. The hardware gate fails on any
  other difference (as with the sRGB decode's ±1).
- **A quality bar** per format on BC7's image set (64 x 64), at 1% above the measured squared
  error, so later speed work cannot trade quality away unseen. PSNR at the measurement: BC1
  gradient 38.68 dB, noise 13.79, cells 18.87, blurred noise 32.33, `load_test_64.png` 47.16; BC3
  39.93 / 15.04 / alpha gradient 39.77 / 33.57 / 48.41; BC4 gradient exact, noise 30.03, cells
  47.34, blurred 47.16; BC5 exact / 30.11 / 45.73 / 47.12.
- **Still open** in `docs/development/issues/2026-10-13-gpu-texture-compression-encoder.md`: ASTC
  encode (the Cezanne cannot sample ASTC to check it), a GPU compute encoder, and KTX2
  supercompression encode. The BC1 encoder fits an axis, not clusters; a cluster fit would gain
  about 1 dB on photographs if that is ever wanted.

### Changed
- **`_wgpu_tex_release` gives the record back** (not a surface frame's), and a pass's end gives back
  a pooled pass record; both still zero the handles first.
- **The target-tier e2e** gains a section C (4.5.2), the launcher e2e slot 83, and the native
  render-tier e2e the accessors.
- **The wgpu readback stages at a size rounded up to 4 bytes**, mapAsync's granularity: an R8 or
  R16F image's last row can end off it.
- **`wgpu_descriptors.cyr` has `_fill` forms** of the buffer, shader-source and shader-module
  descriptors, into a caller's buffer; the allocating forms fill through them.

### Tests
- **`target_tier.tcyr`** (455 → 574): the accessors on wgpu records of every kind (a target, an
  MSAA target, a mipped texture, a level-2 view, an R8 target; released, null, no slot) and on
  native AMD / NVIDIA records (the shared offsets pinned); R8 / R16F targets' descriptor bytes and
  readback staging (259 → 260, 778 → 780); texture, target and view records pooled, a second release
  calling nothing, 200 create / release cycles bounded by the quarantine, a stack record and a
  surface frame never queued; nested render / compute pass records; window and configured surface
  records (and a configuration wgpu refuses) given back; the buffer descriptor's size reaching
  wgpu with no heap.
- **`render_tier.tcyr`** (376 → 535): each builder's free (twice refused, a foreign or another
  pool's record refused, null ignored, a reused record zeroed with its defaults, 300 descriptors
  bounded); the pool itself (FIFO reuse past the quarantine, a stale write wiped on reuse, the
  queue bounded over 100 cycles).
- **`launcher.tcyr`** (134 → 177): slot 83 (its arguments, the u32 status, refused on an 83-slot
  launcher), `gpu_caps_from_device` (every limit field from its `webgpu.h` offset, the u64 ones past
  32 bits, the other fields kept, wgpu's Error, the 83-slot launcher, no slot, null arguments), and
  which backends fill the slot.
- **`texture.tcyr`** (468 → 508): R8 / R16F in the format table. **`texture_bcn.tcyr`** (new, 168):
  the hardware gate's random blocks pinned by the hash of their decode, hand-checked blocks of each
  format and mode (the tie rule, the index bits), solid blocks, endpoint recovery and order, partial
  blocks, BC1 transparency, each block's reported error against its decode, the quality bar,
  determinism, the refusals.
- **`backend.tcyr`** (the slots at 656 / 664, `BACKEND_SIZE` 672), **`native.tcyr`** /
  **`nvidia.tcyr`** (the 48-byte render-target records), **`predicates.tcyr`**
  (`_recpool_is_live` and `_recpool_give` return `bool`). The 83-slot mock tables are 84.
- **Mutation:** 32 mutations of the L28 / L30 / L31 / L41 code: 31 fail a suite. Three first
  survived for want of a test (a dirty reused record, the u64 limit fields, the buffer
  descriptor's size) and got one; one guarded nothing reachable and was removed. The survivor skips
  the compute pass's own-record check, which only avoids reading 8 bytes past the render state
  (the pool refuses that give either way). The encoders: 26 mutations, 25 fail; the survivor
  reorders ties between equally good one-colour endpoint pairs.

### Verified
- **CPU:** 33 suites, **9312 assertions**, 0 failed (4.5.1: 8772; `scripts/count-test-assertions.sh`,
  `build/logs/m452-count.log`). Lint (with untracked deferrals) and fmt are clean over CI's whole
  file set, vet is clean, the smoke build has no warnings, and the sizing, program-write,
  count-script and make-recursion gates pass (`build/logs/m452-gates.log`). Both bundles regenerate
  from `src/`, unchanged on a second run.
- **Cezanne, wgpu** (`build/logs/m452-test-gpu-20261207-002209.log`): `make test-gpu` passes all
  nine programs, **120 checks** (4.5.1: 112), with the 84-slot launcher:
  - the handshake reports 84; slot 83 returns Success with maxTextureDimension2D 8192 and 65535
    workgroups a dimension. Through `gpu_caps_from_device`: the device 8192, its adapter 16384;
    workgroup size 256 / 64, 4 bind groups, 256 MiB buffers.
  - an R8 target clears 0.5 to 128 and reads back 16 bytes for 4 x 4; an R16F target rendered into
    reads 0.25 as f16 0x3400, 32 bytes; an R8 target rendered into stores red 0.25 as 64; both
    sample as `texture_2d<f32>` and give their texels back.
  - the accessors on a target, a mipped texture and its level-2 view (10 x 5), and -1 once released.
  - **1000 iterations** of layout and group builders made, created and freed, an R8 target and its
    view, a buffer, a module and pipeline every tenth, two passes open at once, and the pass and
    compute descriptors: **the Cyrius heap grew 0 bytes** once the pools were warm. (The first run
    warmed for 100 iterations and grew 12,480 bytes: 3 pipeline descriptors and 3 pipeline
    records, still filling their 17-record queues, since a pipeline came every tenth iteration. It
    warms for 300 now.)
- **Cezanne, native AMD** (`build/logs/m452-native-20261207-001528.log`, `…-002229.log`):
  `make test-native-render-tier-e2e` reads a native target's and a BC7 texture's size and format,
  and -1 once released (7 passed). `make test-native-bcn-e2e`: BC1 and BC3 exact on all 4096
  texels, random blocks and the encoders' output alike; BC4 4062 exact and 34 ties on random
  blocks, 4036 and 60 on the encoder's; BC5 4029 / 67 and 3981 / 115; no other difference. The
  BC7, compute-store, render and texture-sample gates pass as before.
- **Cezanne, Hyprland** (`build/logs/surface_wayland_e2e-20261207-002813.log`, commit `8b9f236`):
  `make test-surface-wayland-e2e` passes, **20 passed, 0 failed**, as at 4.5.1, with 4.5.2's pooled
  surface records. Two window surfaces beside the context's took 60 frames each, and releasing
  them left the context's surface presenting. A never-configured window surface was released,
  and a new one configured on the same wl_surface. Window c's RGB10A2 frame read back as exactly
  0xFFF00000. The older path's leak check stayed flat: 0 KiB of growth over 1,800 frames, against
  2,744 KiB for the control that releases nothing.
- **Not run:** NVIDIA's texture-info filler is CPU-tested only (no run on chew), and the consumer
  builds were not checked.

### Next
- soorat moves to 4.5.2: `sr_capture_render_target` drops its size arguments (L31), its SSAO
  target moves to R8 (L30), its texture check reads `gpu_caps_from_device` with an 84-slot
  launcher copy (L28), and it frees its builders (L41). Then v5.0 (`docs/development/roadmap.md`).

## [4.5.1] — 2026-12-03

**Window surfaces for soorat's port.** Three requests from soorat's Cyrius port, its ledger rows
L36, L39 and L40 (`docs/development/issues/archived/2026-12-03-*.md`). Every change is additive: no
existing call changes, and the launcher keeps its 83 slots, so no consumer rebuilds its launcher.

### Added — a surface of its own per window (L39)
- **`gpu_surface_wayland_new(ctx, wl_display, wl_surface)`** makes a surface record that owns its
  WGPUSurface. A context can hold any number, a window each, sharing its device; none is stashed on
  the context. `gpu_surface_create_wayland` keeps its one surface on the context, as before.
- **`gpu_surface_capabilities_of(ctx, surface, caps)`** and **`gpu_surface_configure_of(ctx,
  surface, w, h, fmt, present_mode, alpha_mode)`** read and configure that record. Acquire,
  present, resize and release are the existing calls. `configure_of` also reconfigures a
  `gpu_surface_configure` surface in place, keeping its frame record.
- **`gpu_surface_release` frees a window surface whether or not it was configured.** The
  context's surface could not be: one whose capabilities or configuration was refused stayed on
  the context.
- **Three backend slots** at 632..656 (`BACKEND_SIZE` 632 → 656), filled by wgpu. The native
  backends answer GPU_ERR_NOT_IMPLEMENTED, as for the 4.3.1 surface calls.

### Added — alpha modes (L40)
- **`GPU_ALPHA_AUTO`, `_OPAQUE`, `_PREMULTIPLIED`, `_UNPREMULTIPLIED`, `_INHERIT`** (WebGPU's
  WGPUCompositeAlphaMode numbers).
- **`gpu_surface_caps_alpha_mode_count`, `gpu_surface_caps_alpha_mode(c, i)`,
  `gpu_surface_caps_has_alpha_mode`**: the capabilities record has held the alpha modes since
  4.3.1, with no accessor.
- **`gpu_surface_configure_of` takes an alpha mode:** AUTO, or one the surface lists (anything
  else is refused before the backend is asked). `gpu_surface_configure` keeps AUTO.

### Added — `MABDA_TEXFMT_RGB10A2` (L40)
- **Id 25** (`MABDA_TEXFMT_COUNT` 26): RGB10A2Unorm (webgpu.h 0x1E), the 10-bit format Wayland
  surfaces list (A2B10G10R10 on Vulkan). `gpu_surface_caps_format` answered -1 for it, so a surface
  could not be configured in it.
- **A 4-byte render format, like BGRA8:** textures, targets, copies and readback on wgpu. Native
  AMD has no T# for it, so `gpu_ctx_supports_format` answers 0 there, and the mip blit does not
  take it. KTX2 and DDS containers do not map to it yet.

### Added — the Wayland test client as a support bundle (L36)
- **`src/wlclient.cyr` → `dist/mabda-wlclient.cyr`** (`[lib.wlclient]`, `cyrius distlib wlclient`):
  the client MB5's e2e program has carried since 4.3.1, now with window records, so one connection
  holds several windows. Calls: `wlc_connect`, `wlc_display`, `wlc_window_new`,
  `wlc_window_surface`, `wlc_window_size`, `wlc_window_closed`, `wlc_pump`, `wlc_window_destroy`,
  `wlc_disconnect`, `wlc_reason`.
- **Not in the core:** `src/lib.cyr` does not include it, since mabda's consumers own their
  windows. It needs only the stdlib, and at run time a loaded glibc (the wgpu launcher):
  libwayland-client is reached through libc's `dlopen`, found by a GNU-hash lookup.
- **`programs/surface_wayland_e2e.cyr` includes it:** the client has one copy, tested where it
  ships. CI checks the bundle is current, and the release attaches it.

### Changed
- **The context's WGPUSurface is cleared by the wgpu backend when it releases the context's own
  surface**, not by `gpu_surface_release` for every surface: that would have cleared the context's
  surface when a window surface was released. Native contexts keep the clearing (4.3.0's LOW-6).
- **The wgpu surface record is 104 bytes** (88): +88 the alpha mode, +96 configured.
- **`_texfmt_is_compressed_srgb` stops at ASTC 8x8 sRGB**, not at the count, so an id appended
  after the compressed sRGB ids is not one of them.
- **The e2e program prints each format it has no id for as its WGPUTextureFormat**, and its
  alpha-mode lines use a label short enough for its 64-character label limit.

### Tests
- **`target_tier.tcyr`** (378 → 455): `test_wgpu_window_surfaces`. Two window surfaces on one
  context beside the context's own surface, each on its own WGPUSurface. One is configured
  Premultiplied in BGRA8 and one AUTO in RGB10A2, with the configuration bytes checked (alphaMode
  at +56). Frames, presents, a resize keeping the alpha mode, and an in-place reconfigure. Releases
  configured and never-configured leave the context's surface in place until it is released
  itself. The refusals: an alpha mode not listed, one that is no GPU_ALPHA_* (before the backend
  reads the surface), an unlisted format, a kind-0 record, a backend without the slots.
- **`wlclient.tcyr`** (new, 59):
  - the xdg-shell tables against xdg-shell.xml;
  - the GNU-hash lookup on the vDSO: `__vdso_clock_gettime` found, and its clock bracketed by the
    syscall's;
  - the listeners and the requests sent, through a fake `wl_proxy_marshal_array_flags`;
  - the unconnected refusals.
- **`texture.tcyr`** (`test_texfmt_rgb10a2`), **`backend.tcyr`** (the new slots and size),
  **`predicates.tcyr`** (`gpu_surface_caps_has_alpha_mode` returns `bool`).
- **Mutation:** 18 mutations of the new code each fail a suite. The public alpha-mode check first
  survived, as the backend refuses the same mode; the test now asserts the backend is not asked.

### Verified
- **CPU:** 32 suites, **8772 assertions**, 0 failed (4.5.0: 8604; `scripts/count-test-assertions.sh`,
  `build/logs/m451-count.log`). Lint, fmt and vet are clean. The stack-array, program-write and
  compiler-buffer gates and the make recursion guards pass. Both bundles regenerate from `src/`.
- **Cezanne, wgpu** (`build/logs/m451-test-gpu.log`): `make test-gpu` passes all nine programs,
  112 checks, as at 4.5.0.
- **The e2e without a compositor** (a tty): libc's `dlopen` found, libwayland-client loaded, then
  SKIP (no compositor), exit 0.
- **Cezanne, Hyprland** (`build/logs/surface_wayland_e2e-20261203-214105.log`, commit `90f4ad3`):
  `make test-surface-wayland-e2e` passes, **20 passed, 0 failed**.
  - The surface lists 7 formats: BGRA8 sRGB, RGBA8 sRGB, RGBA16Unorm (0x24, still without an id),
    RGB10A2 (now named), BGRA8, RGBA8, RGBA16F. Its alpha modes are Opaque, then Premultiplied.
  - Two window surfaces of their own ran beside the context's on one context, each configured with
    its first listed alpha mode: 60 frames to all three. Window c ran in RGB10A2 and its frame read
    back as exactly 0xFFF00000, packed 10-bit blue.
  - Releasing the two left the context's surface presenting. A never-configured surface was
    released, and a new one configured and presented on the same wl_surface.
  - The older path's leak check is still flat: 0 KiB of growth over 1,800 frames, against 2,492 KiB
    for the control that releases nothing.

### Next
- soorat moves to 4.5.1: its window takes a surface of its own with the first alpha mode its
  surface lists (L39, L40), and its end-to-end frame and ported example open their windows with
  the client bundle (L36). Then v5.0 (`docs/development/roadmap.md`).

## [4.5.0] — 2026-11-17

**Textures + language.** Phase 4 of the 2026-11 plan. Every item the roadmap pinned to 4.5.0
shipped:
- **Texture encoding**, both halves:
  - KTX2 Zstandard / ZLIB supercompression decodes through decoders the consumer registers;
  - a BC7 CPU reference encoder and decoder, bit-exact against the Cezanne's own BC7 decode.
- **Compressed sRGB ids.** The BC1 / BC3 / BC7, ETC2 and ASTC sRGB formats have their own ids,
  and sampling decodes them to linear on wgpu and, new, on native AMD.
- **Render-graph backing reuse.** On native AMD a graph's transients live in one allocation,
  and with aliasing on, disjoint-lifetime ones share bytes. The executor waits for every queue
  that used a slot before it is reused.
- **The cyrius 6.7 language minors:**
  - S2: 2,126 constants are `const`;
  - S3: the predicates return `bool`;
  - S4: if-expressions at 66 sites;
  - M6: the GPU benchmarks use lib/bench.cyr's own resolution.

**The audit** ([`docs/audit/2026-11-17-4.5.0-audit.md`](docs/audit/2026-11-17-4.5.0-audit.md))
found 1 HIGH, 4 MEDIUM and 11 LOW, all fixed (below). The HIGH and three MEDIUMs are in the new
render-graph backing reuse. The fourth MEDIUM was a decompression bomb: a supercompressed KTX2
of a few hundred KiB loaded as a texture of any size the limits allow. Supercompressed loads
now have a decoded-bytes budget. Every pin is current (cyrius 6.7.18, samvada 1.1.2, chitra
1.4.1), so there is no dependency move.

### Security — the 4.5.0 audit
[`docs/audit/2026-11-17-4.5.0-audit.md`](docs/audit/2026-11-17-4.5.0-audit.md). Three reviewers
were split by trust boundary: asset input, native GPU memory and the kernel, and the language
sweep. A regression check of the 4.4.0 audit followed (its eleven tests still pass), then a CVE
sweep. **0 CRITICAL / 1 HIGH / 4 MEDIUM / 11 LOW, all fixed.**
- **HIGH-1, render-graph node ids after the build** (`src/render_graph.cyr`).
  - `rg_build` sorts its node list in place, and every id-taking accessor indexed it. So after
    the build an id named whichever node sat at that sorted position.
  - With A writing X, B reading X and an independent C, `rg_node_set_pass(g, B, ..)` set C's
    pass. C drew into B's target without B's waits.
  - Fixed: the graph keeps an insertion-order list (`_rg_node_by_id`). Test: that graph.
- **MED-1, a KTX2 decompression bomb** (`src/asset_load.cyr`).
  - A few hundred KiB of zstd could declare an 8192² RGBA16F array and load as an 8 GiB
    texture.
  - Fixed: a decoded-bytes budget, 1 GiB by default and checked before anything is created.
    Tests: the exact boundary, and a stored file under a 1-byte budget.
- **MED-2, reuse waited only at the first user.** A later user of the transient, with no edge to
  the first, could touch the bytes while the previous occupant's users still ran. Fixed: every
  user waits. Test: two writers, two barriers.
- **MED-3, inputs and outputs could share bytes.** An input the CPU fills before the graph runs
  could take the slot of a transient an earlier node writes. Fixed: inputs are planned from the
  first node, outputs to the last. Test.
- **MED-4, IB slices reused while pending** (since 3.2.14). Past 16 nodes, node k + 16 rewrote
  node k's command stream while it could still be pending. Fixed: the queues drain when the
  slices wrap. Tests: the CPU test, and the hardware gate's phase D (20 nodes).
- **LOW-1 to LOW-11**, in the audit:
  - the BC7 API's buffer lengths;
  - the KTX2 pre-pass, guard page and checked unmaps;
  - views zeroed and unbuilt at release, and refused by the release slots;
  - a null or foreign graph refused;
  - the executor stopping at the first failure, and edits refused after the build;
  - a refused timeline submit giving back its point and waits;
  - the view-init check;
  - the BC7 thread-safety note;
  - three stale comments, and a dead helper.

### Added — KTX2 supercompression: Zstandard and ZLIB
- **`gpu_texture_load_ktx2` loads KTX2 files whose levels are supercompressed** with
  supercompressionScheme 2 (Zstandard) or 3 (ZLIB). It covers the mipped 2D path and the
  array / cube path. BasisLZ (scheme 1) is a transcoder, not a codec, and stays refused, as
  does any undefined scheme.
- **Each level decodes through a decoder the consumer registers**, normally sankoch's:
  `gpu_ktx2_set_zstd_decoder(&zstd_decompress)` for scheme 2, and
  `gpu_ktx2_set_zlib_decoder(&zlib_decompress_capped)` for scheme 3. Both are new `@public`
  calls; 0 unregisters. mabda passes the level's size as the buffer, and as zlib's ceiling.
  - The level must decode to exactly its `uncompressedByteLength`, which must be the level's
    real size. A short, long, truncated or corrupt level is `GPU_ERR_CONTAINER_PARSE`.
  - The decoders stop at the buffer, so a decompression bomb cannot grow past the level.
  - A supercompressed file whose levels decode past a budget is refused before anything is
    created (`GPU_ERR_OUT_OF_MEMORY`; audit MED-1). The default is 1 GiB
    (`KTX2_MAX_DECODED_DEFAULT`); set it with `gpu_ktx2_set_max_decoded_bytes(n)` (`n <= 0`
    restores the default) and read it with `gpu_ktx2_max_decoded_bytes()`. A stored file is not
    limited: its levels must be in the file.
  - Every level-index entry is checked before the texture is created (audit LOW-2).
  - Each decoded level ends at a `PROT_NONE` guard page, so a decoder that writes past its
    buffer faults instead of silently corrupting memory (audit LOW-3).
  - The decoded level goes into an anonymous mapping that is unmapped after the upload, not
    the bump heap: loading 20 textures adds 0 bytes.
  - Spans are checked as for stored levels, without computing `byteOffset + byteLength`.
- **No define, and mabda never names sankoch.** A consumer that wants supercompressed KTX2
  includes sankoch and registers its decoders; one that does not compiles none of it.
  - With no decoder registered, a supercompressed file is refused with
    `GPU_ERR_FORMAT_UNSUPPORTED` before anything is created. The reason names the call, both in
    the `Err` and on the error channel.
  - A `-D` define around direct calls was built first and dropped. cyrius distlib's Requires
    block counts names inside an `#ifdef` whose define is off, so it put sankoch in every
    consumer's bundle: the example consumer's object grew from 1.40 to 2.20 MB
    (`docs/development/2026-04-30-toolchain-issues.md` E5).
  - The bundle's Requires block is unchanged from 4.4.0, and the example consumer's object grows
    by 2.5 KB.
- **The stored-level path now uses the same span checks** (`_ktx2_level_data`). The layered
  path checks `uncompressedByteLength`, which it did not before.
- **Tests:**
  - **The fixtures are independent of sankoch.** `scripts/gen-ktx2-sc-fixtures.py` builds 11
    KTX2 files with the `zstd` CLI and Python's zlib, writing `tests/tcyr/ktx2_sc_fixtures.cyr`
    and four `tests/assets/sc_*.ktx2`. Each level's bytes come from a formula the tests
    recompute, so a decoder that returned the right length with the wrong bytes fails.
  - `asset_load.tcyr` (266): every good file loads, and every level and slice written holds
    the formula's exact bytes. The short, long, truncated, wrong-length and BasisLZ files are
    refused with their codes, write nothing, and release what they created. There is no heap
    growth.
  - `test_ktx2_decoder_registration`: a registered decoder that returns a byte short or a byte
    long fails the load, writes nothing, and releases the texture. Unregistering refuses the
    scheme again before anything is created.
  - `texture.tcyr`, which has no sankoch at all: with no decoder registered, each scheme is
    refused, and the reason names its call.
- **Hardware:** the new `make test-native-ktx2-sc-load-e2e` loads the four assets on the
  Cezanne and compares every byte of every level and slice in the GPU BO with the formula
  (`build/logs/ktx2-sc-load-e2e-*.log`). It covers 21,504-byte mip chains from zstd and from
  zlib, a 4-layer array and a 6-face cube, all exact.

### Added — BC7: a CPU reference encoder, and its decoder
The format was chosen by the maintainer (2026-11-17), since no consumer had named one. The new
module is `src/texture_bc7.cyr`.
- **`mabda_bc7_encode(src, src_len, width, height, src_pitch, dst, dst_len)`** (`@public`, CPU
  only) encodes RGBA8 to BC7.
  - It writes `mabda_texfmt_data_size(MABDA_TEXFMT_BC7, w, h)` bytes, blocks in row-major
    order, and a partial edge block repeats the edge texels.
  - It returns the bytes written, or a negative error: `GPU_ERR_TEXTURE_DIMENSION` for a size
    outside 1..8192, and `GPU_ERR_BUFFER` for a null buffer, a short pitch, a `src` shorter than
    its rows, or a short `dst`.
  - It is not thread-safe: the block search keeps its state in module globals, like mabda's
    other CPU state.
- **`mabda_bc7_decode(src, src_len, width, height, dst, dst_len, dst_pitch)`** (`@public`) is the
  inverse. It writes only the image's own texels.
- Each strided buffer carries its length (audit LOW-1), checked divide-first so a huge pitch
  cannot overflow.
- **The encoder** is deterministic and integer-only.
  - Per block it keeps the lowest squared RGBA error among: mode 6 always; for opaque blocks,
    modes 5 and 4 and the best-ranked partitions of modes 1, 3, 0 and 2; for blocks with alpha,
    modes 4 and 5 under every rotation and mode 7's best partitions.
  - A subset is fitted along its principal axis, then: quantized under every p-bit choice;
    refitted twice by least squares; and, for the winning candidate, given a ±1 local search on
    each endpoint code.
  - Every candidate is packed and decoded, so it is scored on its real error.
  - Speed: about 0.8 ms a block, so 0.2 s for 64×64 and roughly 50 s a megapixel. It is a
    reference, and the issue's GPU encoder is the speed path.
- **The tables** (partitions, anchors) are the D3D11 BC7 tables, taken as data from Microsoft's
  DirectXTex (MIT). Nothing of it was run.
- **Verified against hardware** (`make test-native-bc7-e2e`, `build/logs/bc7-e2e-*.log`). BC7
  decoding is exact integer math, so the Cezanne's texture unit is an independent decoder:
  - A: 256 random blocks, 32 of each mode with every field random, sampled with point filtering
    — all 4,096 texels equal the CPU decode. Mutation-checked: one wrong 3-bit weight gives
    about 55 mismatches in each of modes 0, 1 and 4, and none elsewhere.
  - B: the encoder's output for a 64×64 image of four quadrants (gradient, noise, alpha
    gradient, colour cells) decodes on the hardware exactly as on the CPU.
- **The quality bar** (`tests/tcyr/texture_bc7.tcyr`). Each image's squared error after encode →
  decode may be at most 1% above the first measurement, so later speed work cannot trade quality
  away unnoticed:

  | 64×64 image | PSNR |
  |---|---|
  | RGB gradient | 45.49 dB |
  | RGB noise | 17.95 dB |
  | 3-pixel colour cells | exact |
  | alpha gradient (RGBA) | 45.89 dB |
  | blurred noise | 37.08 dB |
  | `tests/assets/load_test_64.png` | 54.15 dB |
- **Tests** (`texture_bc7.tcyr`, 56 assertions, a new suite):
  - the decoder is pinned to the hardware-verified output of the gate's 256 random blocks, plus
    a hand-checked mode 6 block and the reserved mode 8;
  - solid blocks encode exactly;
  - all 33 mode / partition / rotation / index-selection configurations tried pack 128 bits and
    decode in their own mode, and each fits a smooth block well;
  - the encoder is deterministic;
  - the argument checks hold, and odd image sizes round-trip without writing outside the image.
- The bundle's Requires block is unchanged, and the example consumer's object grows by 43 KB.

### Added — compressed sRGB ids
- **Eight new format ids**, appended after `MABDA_TEXFMT_DEPTH32F` (no id was renumbered):
  - `MABDA_TEXFMT_BC1_SRGB` (17), `_BC3_SRGB` (18), `_BC7_SRGB` (19);
  - `_ETC2_RGB8_SRGB` (20), `_ETC2_RGBA8_SRGB` (21);
  - `_ASTC_4X4_SRGB` (22), `_ASTC_6X6_SRGB` (23), `_ASTC_8X8_SRGB` (24).

  `MABDA_TEXFMT_COUNT` is now 25.
- **Each holds its UNORM twin's blocks.** Sampling one decodes R, G and B from sRGB to linear and
  leaves alpha alone.
  - Block geometry, data size, compression family and the native tiled layout are the twin's.
  - Each id is creatable, uploadable and sampleable wherever its twin is, and is never a colour
    target.
  - On wgpu each maps to its webgpu.h v29 value, the one after the twin's (`BC1RGBAUnormSrgb`
    0x33 … `ASTC8x8UnormSrgb` 0x59).
- **KTX2 and DDS sRGB containers load as these ids.** VkFormat 132 / 134, 138, 146, 148, 152,
  158, 166, 172 and DXGI 72, 78, 99 collapsed to the UNORM id before.
  `mabda_vk_format_is_srgb` / `mabda_dxgi_format_is_srgb` still answer for the container
  number.
- **New `@public` helpers** (`src/texture_format.cyr`):
  - `mabda_texfmt_is_srgb(fmt)`: 1 for RGBA8 / BGRA8 sRGB and the eight new ids;
  - `mabda_texfmt_unorm_of(fmt)`: the UNORM twin (an id that is not sRGB is its own twin, and an
    invalid one gives -1);
  - `mabda_texfmt_srgb_of(fmt)`: the sRGB twin, or -1 for BC4 / BC5 / BC6H, RGBA16F, Depth32F.
- **wgpu copies** (`gpu_texture_copy_rect`): a format and its sRGB twin are copy-compatible
  through `mabda_texfmt_unorm_of`. Block-compressed copies are still refused, as before.

### Changed — native AMD decodes sRGB when it samples
- **Every sRGB id native AMD samples now decodes**: RGBA8 sRGB and BC1 / BC3 / BC7 sRGB. The T#
  takes the twin's DATA_FORMAT with NUM_FORMAT_SRGB (9), the choice RADV makes for every sRGB
  VkFormat. ETC2 and ASTC stay unsampleable on the Cezanne, as their UNORM twins are.
  - Until now native sampled RGBA8 sRGB raw, as RGBA8, from 4.3.1 to 4.4.x. An sRGB id now
    samples the same on both backends.
  - This pulls the sampling half of v5.0's "native sRGB decode" forward, at the maintainer's
    call (2026-11-17). Writing sRGB render targets natively stays with v5.0's render formats.
- **`native_texfmt_sampleable(MABDA_TEXFMT_RGBA8_SRGB)` returns 1.** It returned 0, although
  native has created and sampled RGBA8 sRGB textures since 4.3.1.
- **`mabda_texfmt_is_render_format` is now bounded by `DEPTH32F`** instead of `COUNT`, so the
  new ids are not render formats.

### Breaking — sRGB assets now sample as linear
- A KTX2 or DDS texture in a compressed sRGB format now samples as linear, on wgpu and on native
  AMD. So does an RGBA8 sRGB texture on native.
- **Migration:** if a shader converted those samples from sRGB to linear itself, because
  `mabda_*_format_is_srgb` flagged the container, remove the conversion; it would now apply
  twice. To sample the raw bytes, create the texture with `mabda_texfmt_unorm_of(fmt)` and
  upload the levels yourself. The loaders always use the container's encoding.
- No consumer in the sweep calls the sRGB queries, iterates `MABDA_TEXFMT_COUNT` or loads KTX2
  / DDS. That sweep covered soorat, ranga, bijli and aethersafta; rasa and kiran are not checked
  out on the dev box. soorat's RGBA8 / BGRA8 sRGB targets and copies are wgpu and unchanged.

### Verified — compressed sRGB ids
- **Native, on the Cezanne** (`make test-native-srgb-e2e`, new; `build/logs/srgb-e2e-*.log`).
  The same 64×64 bytes are sampled with point filtering as the UNORM id and as the sRGB id.
  Every texel must satisfy sRGB.rgb = LUT[UNORM.rgb] within 1 and sRGB.a = UNORM.a, where LUT is
  the exact IEC 61966-2-1 table:
  - A, RGBA8 (each byte value 16 times per channel): 3,072 of 4,096 texels exact, 1,024 within 1.
  - B, BC1 (random blocks): 3,184 exact, the rest within 1.
  - C, BC3 (random blocks): 3,196 exact, the rest within 1.
  - D, BC7 (32 random blocks per mode, whose UNORM result equals mabda's CPU decode): 3,181
    exact, the rest within 1.

  The Cezanne's conversion is a little coarser than exact: 23 byte values round the other way,
  up to 0.35 from a tie. Mutation-checked: with the T# left at UNORM, every phase fails (exit 12;
  nothing decoded).
- **wgpu, on the same chip** (`make test-wgpu-srgb-sample-e2e`, new; WGSL
  `textureSampleLevel` at texel centres; `build/logs/wgpu-srgb-e2e-*.log`). It runs the same four
  phases on the same bytes and passes all four. Its exact-texel counts equal native's
  (3,072 / 3,184 / 3,196 / 3,181), and BC7 UNORM equals the CPU decode there too.
- **Tests:**
  - `texture.tcyr`: every new id against its twin, the helpers, their invalid ids, caps by
    family, and copy compatibility;
  - `asset_load.tcyr`: every sRGB container number maps to the id whose twin is its UNORM
    number's id, and the native context's format answers;
  - `native.tcyr`: the T# number format for every sRGB id, ETC2 RGB sRGB keeping its no-alpha
    swizzle, the tiled layout equal to the twin's, and `native_texfmt_sampleable`.

### Added — render-graph transients share one backing allocation on native AMD
- **`rg_build_ctx(g, ctx)`** (new, `src/render_graph.cyr`) builds a graph against a context.
  - On wgpu it is `rg_build(g, gpu_ctx_device(ctx))`, unchanged: one resource per transient.
    wgpu's safe API has no placed or aliased resources, so the aliasing plan stays the
    consumer's to apply there.
  - On native AMD the graph now allocates its transients itself, in ONE GTT allocation laid out
    as [buffers | textures | a 64-byte T#/S# per texture]. Before, a native graph allocated
    nothing; `rg_build` takes a wgpu device, so native callers built their own buffers and got
    only the planner's offsets.
  - With `rg_aliasing(g, 1)`, transients whose lifetimes do not overlap share bytes at the
    planner's offsets. With it off, each transient has its own bytes in the same allocation.
- **What each transient becomes** (all views into the allocation; the graph owns them, so
  release the graph, never a view):
  - `rg_transient_handle` gives a NativeBuf for a buffer, or a NativeTexture for a texture
    (write, read and bind it).
  - The new `rg_transient_target` gives a NativeRT over a texture created with
    `WGPU_TEXTURE_USAGE_RENDER_ATTACHMENT`, the same surface the NativeTexture samples. A
    native graph can render into a transient and sample it in a later node.
  - Native transient textures are RGBA8 (target and / or sampled) or RGBA8 sRGB (sampled). A
    transient that no node uses gets no backing.
- **New accessors and setter:**
  - `rg_transient_alias_of(g, id)`: the transient whose slot this one took over, or -1;
  - `rg_backing_bytes(g)`: the size of the native allocation;
  - `rg_node_set_pass(g, node, pass)`: gives a render node its pass after the build. A native
    pass is made from a target, and a transient's target exists only once the graph is built.
- **The executor waits before reuse.** Before EVERY node that uses a transient which took over
  a slot, `rg_execute_mq` waits for every queue that used the slot's previous occupant (audit
  MED-2: at first only the first user waited).
  - Without the wait, two independent nodes on different rings race for the bytes. On the
    Cezanne, with the wait disabled, the reader got the writer's values in 4,096 of 4,096
    elements, three runs out of three.
  - Past 16 nodes the executor also drains its queues before the IB slices are reused (audit
    MED-4).
- **Inputs and outputs keep their bytes** (audit MED-3):
  - a transient whose first user reads it is an input, filled before the graph runs, and is
    planned from the first node;
  - one whose last user writes it is an output, read after the graph, and is planned to the last
    node;
  - scratch, written and then read, still reuses.
- **Node ids after the build** name the node `rg_add_*` returned them for (audit HIGH-1). The
  build sorts its node list, and an id used to index the sorted order.
- **Refused before anything is built or allocated**, leaving the graph unbuilt:
  - formats other than RGBA8 / RGBA8 sRGB (`GPU_ERR_FORMAT_UNSUPPORTED`);
  - an sRGB render target (`GPU_ERR_FORMAT_UNSUPPORTED`; native renders RGBA8 UNORM);
  - a target with an odd side, a texture side outside 1..8192 (`GPU_ERR_TEXTURE_DIMENSION`);
  - a buffer of size 0 or past the VA region (`GPU_ERR_BUFFER`);
  - a failed allocation (`GPU_ERR_OUT_OF_MEMORY`).

  On native NVIDIA and Intel, which have no graph executor, `rg_build_ctx` returns
  `GPU_ERR_NOT_IMPLEMENTED`.

### Changed — the render-graph planner and native graph ordering
- **The planner sizes textures by their format** (`mabda_texfmt_data_size`). Every texture was
  planned as RGBA8 (`width × height × 4`), which undersized RGBA16F by half. A format mabda has
  no id for is planned at 16 bytes a texel, the largest uncompressed WebGPU colour format, so
  the plan never undersizes it. An out-of-range size plans as 0 bytes instead of overflowing.
- **A native graph's same-queue edges now wait too.** A node reading what an earlier node on
  the same queue wrote relied on submit order, but successive submits on one ring may overlap.
  The executor now records a same-queue barrier, which the kernel turns into a pipeline sync.
- **A queue holds up to 4 pending waits** (`src/queue.cyr`; `QUEUE_STRUCT_SIZE` 48 → 96), and a
  submit sends them as one multi-entry TIMELINE_WAIT chunk. A queue held one, so a second
  barrier into the same submit silently replaced the first: a node reading from two other
  queues waited for only one. Barriers now merge per syncobj, keeping the later point, and a
  fifth distinct source is refused. `native_cs_submit_timeline` takes `(waits, n_waits)` pairs
  in place of one `(wait_syncobj, wait_point)`.
- **`rg_plan_aliasing_stats` leaves a native-backed graph's offsets alone.** They are the layout
  the allocation was built with. It still reports the aliased plan.
- **TransientResource grew 72 → 128 bytes and RenderGraph 48 → 80** (append-only), for the
  reuse record, the planned size and interval, the target, the queues used, the label and the
  insertion-order node list.

### Fixed — render graph
- **A transient's handle is 0 until something is allocated.** The label sat in the handle slot
  until a wgpu device replaced it. So after `rg_build(g, 0)`, `rg_transient_handle` returned
  the label, and `rg_release` passed it to the wgpu release calls. The label has its own field
  now.
- **`rg_execute_mq` on a native NVIDIA or Intel context returns `GPU_ERR_NOT_IMPLEMENTED`**. It
  fell into the wgpu path and called wgpu with the native context's fields.
- **A wgpu graph's `rg_release` clears what it released**, so a second release no longer
  releases its handles again. `rg_release` also unbuilds the graph, on both backends.
- **From the audit** (`docs/audit/2026-11-17-4.5.0-audit.md`):
  - `rg_node_reads` / `rg_node_writes` / `rg_node_queue` return 1 and change nothing after the
    build or for a bad id. The first two returned 0 for both.
  - `rg_execute_mq` refuses a null graph (it read address 16), and refuses with `GPU_ERR_OTHER`
    a graph `rg_build_ctx` built on another context.
  - The native executor stops at the first failed wait or dispatch, and still drains its
    queues.
  - `rg_release` zeroes a native graph's views. A native buffer, texture or target release
    refuses a render-graph view.
  - A native timeline submit the kernel refuses gives back the point it reserved and the waits
    it took. Every later wait on that queue used to time out on a point that never signals.

### Verified — render-graph backing reuse
- **Cezanne** (`make test-native-rg-alias-e2e`, new; `build/logs/rg-alias-e2e-*.log`):
  - A: a compute chain COMPUTE → GRAPHICS → COMPUTE over four 16 KiB buffers in 32 KiB (two
    slots). Every b3[i] = b0[i] + 3, 4,096 of 4,096.
  - B: two independent nodes, a slow reader on GRAPHICS and a writer on COMPUTE, whose buffers
    share bytes. The reader read its data before the writer overwrote it in 4,096 of 4,096;
    without the reuse wait, 0 of 4,096 (`build/logs/rg-alias-mutation-*.log`).
  - C: a render-to-texture chain on GRAPHICS (t0 → t1 → t2, t2 reusing t0's bytes) in 32,960
    bytes for 49,152 of textures. t2 equals t0's uploaded pattern in 4,096 of 4,096 texels.
  - Every existing native queue and graph gate still passes with the multi-entry wait chunk:
    queue barrier, multiqueue, queue compute, render-graph MQ, SPIR-V queue dispatch and
    transfer copy.
- **Tests:**
  - `render.tcyr` covers, with a mock AMD backend that allocates in CPU memory:
    - the layout: offsets, view VAs and CPU addresses, T# bytes, the target and the
      descriptor tail;
    - release and every refusal;
    - the waits the executor records (the cross-queue reuse case, the same-queue edge, and
      none with aliasing off);
    - format-aware sizes and `rg_node_set_pass`.
  - `queue.tcyr` covers merging, the slot limit, take-and-clear and the wait-chunk bytes.

### Breaking — 2,126 integer constants are `const` (S2)
- **Every top-level `var NAME = <integer constant>;` in `src/` that nothing assigns or takes
  the address of is now `const NAME = …;`.** That is 2,126 names in 62 files: the wgpu, DRM,
  amdgpu, nouveau, GFX9, SM75, MIR, KMS and PM4 numbers, the struct offsets and sizes, the error
  codes. A `const` has no storage: every use is its value, and it has no init order.
  - The smoke binary shrank from 1,936,048 to 1,873,968 bytes.
  - With the 11 f64 colour constants of 4.2.0, `src/` holds 2,137 consts.
- **31 stay `var`:**
  - 30 hold mutable state that merely starts at a literal: the error channel, the BC7 search,
    the SPIR-V lowering scratch, the launcher slot count, the observability switch.
  - `DRM_IOCTL_VERSION`, which agnodrm also declares. A const beside its var would not compile
    in a program that includes both.
- **The survey behind the list** checked:
  - mabda's `src/`, `programs/`, `tests/`, `fuzz/` and `examples/`;
  - the consumers: ranga, rosnet, anukulana, tarka, attn11, soorat, cyrius-bb, bijli,
    aethersafta and agnodrm (rasa and kiran are not checked out here);
  - cyrius's `lib/` (105 files besides the mabda fold, 10,821 top-level declarations).

  It looked for assignments (`=`, `OP=`), address-taking (`&NAME`) and same-name top-level
  declarations. None of those consumers assigns, takes the address of, or declares any of the
  2,126.
- **Migration:** a consumer that assigns one, takes `&NAME`, or declares a top-level `var` /
  `const` / `fn` of one of these names must stop; each is now a compile error naming it. A
  local variable or parameter of the same name is fine, since it shadows the const.
- **Found by it:**
  - `WGPU_BUFFER_USAGE_QUERY_RESOLVE` was declared twice: in `wgpu_types.cyr`'s enum, and as a
    same-value `var` in `gpu_timestamps.cyr`. The `var` is gone.
  - `tests/bcyr/mabda.bcyr` declared its own top-level `BATCH_SIZE` (10000) beside the render
    graph's (24, the Batch struct's size). As two `var`s that compiled, and one value silently
    won for both. The bench's is `BENCH_BATCH` now.

### Changed — the 34 `*_is_*` / `*_has_*` predicates return `: bool` (S3)
- **Every predicate named `*_is_*` / `*_has_*` in `src/` is a `: bool` fn** (cyrius 6.7.3),
  returning `true` / `false` or a comparison. Examples: `mabda_texfmt_is_compressed`,
  `rg_is_built`, `gpu_err_is_recoverable`, `wgpu_device_has_feature`.
  - A bool reads as the integer 0 or 1, so callers comparing with 1, adding the result or
    storing it in an i64 behave as before.
  - What is new: `var b: bool = mabda_texfmt_is_srgb(f);` compiles, and a `: bool` fn may
    return one.
- **Seven returned an integer rather than a literal.** Each now compares it with 0:
  - a `memeq` result, a flag word and a load (all 0 or 1, so the same answers);
  - two internal helpers;
  - `wgpu_adapter_has_feature` / `wgpu_device_has_feature`, which now use only the low 32 bits
    of the call's result. A C `WGPUBool` is a u32, and the upper half of rax is not part of it.
- **`tests/tcyr/predicates.tcyr` (new, 15 assertions)** assigns all 34 results to `bool`
  variables in a fn that is never called. cycc checks every fn, so if a predicate goes back to
  `: i64` the suite stops compiling. Its runtime rows check the 0 / 1 reads.

### Changed — if-expressions at 66 assignment sites (S4)
- **66 sites in 24 files** use the cyrius 6.7.4 if-expression:
  - `var x = a; if (c) { x = b; }` becomes `var x = if (c) { b } else { a };`;
  - an `if (c) { x = a; } else { x = b; }` assignment becomes `x = if (c) { a } else { b };`;
  - where the two values were 1 and 0, it is the comparison itself (`var include_wait = n_waits
    != 0;`), the same value.
- **Converted only where it is the same program.** An if-expression evaluates the default only
  on the false branch, after the condition, so a default had to be a literal, a constant or a
  local. Where the condition or the new value named the variable itself, it names the default,
  which is equal there. A call in the taken branch still runs only when the condition holds.
- **12 sites stay two lines**, because as one line they would pass the 120-byte limit and read
  worse.
- Behaviour is unchanged. Among the checks that pass unchanged are the BC7 golden decode hash
  and the compilers' byte-exact ISA tests.

### Changed — the GPU benchmarks use lib/bench.cyr's own resolution (M6)
- **`programs/benchmarks.cyr` no longer sizes its windows from a measured clock jitter.** The
  removed pieces are `_clock_jitter_ns` (16,384 empty windows before every row),
  `_ops_per_window`, the pilot and the clock warm-up.
  - lib/bench.cyr (cyrius 6.6.9) reports a row's min only when its smallest window, at the
    row's mean cost, is at least 100 times the clock's worst-case error. Otherwise it reports
    the mean and says `min UNRESOLVED`.
  - It re-measures the floor at the first report and nets every row at read time, which is
    what the warm-up was for.
- **mabda's own lines contradicted the stdlib's.** In the run before the change, 11 of the 13
  rows printed the mean (UNRESOLVED), while mabda's line beside each gave a "min may under-read
  by ≤ N ns" bound for a min that was never printed. Each row now says whether its min resolved
  and which value its CSV carries.
- **`uniform_buffer_write` takes 512 writes per window.** The jitter sizing chose 44 on this run.
  At 512 its min resolves on the Cezanne's hpet clock: 665 ns, mean 805 ns, against the 1,780 ns
  mean before. 256 writes did not resolve (199 µs against a 225 µs bar).
- **Every other row times one op per window, as before**, so it reports the mean, as it did. A
  row that is entirely under one clock read (`bench_sub_floor`) now fails the run, like one that
  reads 0.
- **`make bench-gpu` on the Cezanne** (`build/logs/m6-bench-gpu-{before,after}-*.log`; ns per
  op):

  | row | before | after |
  |---|---|---|
  | create_storage_buffer_4k | 3,058 | 2,930 |
  | create_uniform_buffer_64 | 2,434 | 2,211 |
  | uniform_buffer_write | 1,780 (mean, 44 per window) | **665 (resolved min, 512)** |
  | shader_cache_hit | 178 | 185 |
  | shader_cache_miss | 13,042 | 12,061 |
  | bind_group_cache_hit | 25 | 25 |
  | texture_1x1_solid | 7,921 | 7,311 |
  | texture_256x256_rgba | 45,593 | 43,841 |
  | depth_texture_1080p | 2,760 | 2,532 |
  | render_target_1080p | 4,502 | 4,271 |
  | render_target_msaa4_1080p | 11,511 | 10,723 |
  | render_pipeline_build | 61,194 | 59,284 |
  | compute_dispatch_1024 | 62,736 | 52,851 |

  Apart from `uniform_buffer_write`, the after column is the same estimator on the same code, so
  its differences are run-to-run variation. Two after runs disagree by as much:
  `compute_dispatch_1024` measured 60,643 and then 52,851.

### Verified
- **CPU:** 31 suites, **8604 assertions**, 0 failed (4.4.0: 7932). Every CI gate passes locally,
  and `cyrius distlib` is idempotent (`build/logs/cut450-ci-gates-*.log`).
- **The CPU bench** (`docs/audit/baselines/2026-11-17-4.5.0-cpu-bench-baseline.csv`) is within a
  few percent of 4.4.0's on every row but the planner's. `rg_plan_aliasing_stats` costs 911 →
  1,205 ns for 5 transients and 7,030 → 11,380 ns for 30. That is the audit's input / output
  intervals, plus the planner keeping res ids (MED-3), run once per build.
- **Cezanne, native** (`build/logs/cut450-native-all-*.log`): `make test-native-all` gives 79
  passed, 0 failed, 3 skipped for DRM master, of 82. All four new 4.5.0 gates are included, and
  there was no GPU reset this boot. The three DRM-master gates are the seat closeout (below).
- **Cezanne, wgpu** (`build/logs/cut450-test-gpu-*.log`): `make test-gpu` passes all nine programs,
  112 checks. `make test-wgpu-srgb-sample-e2e` passes too.
- **chew, NVIDIA TU116** (`build/logs/chew-nv-gates-450-*.log`): all 17 masterless
  `test-nvidia-*` gates pass, and so does `test-gpu` on NVK, with no nouveau faults. The tree is
  `~/mabda-verify-450`, a clone whose files match the cut commit's (checked by checksum). The
  card-node gates are the seat closeout.
- **Consumers, against the final dist** (scratch copies; neither repo was touched). All give
  exactly their 4.4.0 results:
  - ranga on the Cezanne (`build/logs/consumer-ranga-amd-450final-*.log`): gpu 48/0,
    gpu_kernels 52/1, gpu_pipeline 102/0, gpu_spirv 54/0. The one failure is the "flip this
    when it can" row in ranga's filed issue.
  - ranga on chew's NVIDIA context (`build/logs/consumer-ranga-nvidia-450final-*.log`): the same
    four, plus gpu_nvidia 23/31. Those 31 are ranga's stale "NVIDIA refuses compute" rows.
  - soorat's probes (`build/logs/consumer-soorat-450final-*.log`): MB1 builds 11 of 11
    pipelines, and its error cases fail as designed; MB2–MB5 pass 8 of 8.
- **The seat closeout** (the DRM-master gates) passed on both boxes. The maintainer ran it from a
  text console on each, on the committed cut (`306c95b`):
  - Cezanne (`build/logs/seat-closeout-amd-20261117-205653.log`): `test-native-all` with nothing
    skipped gives **82 passed, 0 failed, of 82**, on a boot with no GPU reset. The example
    consumer (`examples/stdlib-consumer`'s `hello_gpu`) links and runs.
  - chew (`build/logs/chew-seat-closeout-nvidia-20261117-204347.log`): all six steps pass. They
    are the KMS probe, the scanout framebuffer, the live modeset, the 120-frame present, the
    public surface API in block-linear then linear (180 frames each, at 4.4.0's frame time), and
    logind handing over the card on the live system bus, twice.

### Next
- The tag. v5.0 (native rendering; the NVIDIA wgpu
  retirement, which now also needs a native NVIDIA render-graph executor) follows:
  `docs/development/roadmap.md`.

## [4.4.0] — 2026-11-17

**Compilers + NVIDIA.** Phase 3 of the 2026-11 plan. Every item the roadmap pinned to 4.4.0
shipped, the seat-only closeout and the consumer check included.
- **N9: SPIR-V → SASS for NVIDIA.** `gpu_shader_module_create_spirv` on an NVIDIA context now
  compiles SPIR-V in-tree to Turing (SM75) SASS. It reuses the SPIR-V front end and MIR, and has
  its own instruction selection, register allocation, scheduling, encoder and control words
  (`src/sm75_*.cyr`; design note
  [`docs/proposals/n9-spirv-to-sass.md`](docs/proposals/n9-spirv-to-sass.md)). It covers
  branches, loops and phis, then the design note's four follow-ons: latency-table scheduling,
  predicate allocation, `BSSY` / `BSYNC` reconvergence, and `OpFDiv` / f64. On the TU116:
  - 26 of 27 control-flow kernels match every lane, and the 27th is refused by name;
  - ranga's 12 kernels match independent goldens;
  - 15 f64 kernels are bit-exact against an IEEE oracle;
  - ranga's GPU suites pass with an NVIDIA context.
- **The GFX9 compiler's control flow.** The shapes next to the limits v4.1.0 left named compiled
  and ran with **wrong results and no error**: divergent if/else, divergent loops, stale
  SCC/VCC, loop phis, and a reused in-flight load register. All of these are fixed, and each is
  pinned by a kernel the hardware gate checks lane by lane. The named limits themselves landed:
  nested divergent ifs (8 deep) and int-compare `OpSelect`.
- **One 1024-id MIR space** for both back ends (was 256). It is why ranga's bilinear resize
  compiles on AMD and NVIDIA.
- **The scratch-buffer contract.** Every compiler buffer now arrives with its byte length, and
  each stage derives its capacity from it. Moving the call sites over found three real overruns,
  one of them a HIGH in the path that compiles consumer SPIR-V.
- **NVIDIA block-linear scanout.** It has ADDFB2 format modifiers, and the layout is checked
  against the copy engine. Fixed on the way: ADDFB2's request struct.
- **The seat-only closeout**, logged, on both boxes. The display gates found and fixed four
  present bugs:
  - AMD refused the monitor's mode silently;
  - the flip wait was a bare `read()` on logind's non-blocking fd;
  - AMD's double buffer showed every other frame, torn;
  - AMD's teardown left the display off instead of restoring the console, as NVIDIA's does.

  The logind path now returns the device on NVIDIA.
- **The older wgpu `gpu_surface_acquire` path no longer leaks** a texture reference per frame.
- **Dependencies:** samvada 1.0.1 → **1.1.2**, which fixes a HIGH in the `TakeDevice` path
  mabda's logind present uses, and chitra 1.0.3 → **1.4.1** (below).

**The audit** ([`docs/audit/2026-11-17-4.4.0-audit.md`](docs/audit/2026-11-17-4.4.0-audit.md))
found 1 HIGH, 2 MEDIUM and 9 LOW in mabda, all fixed (below). The HIGH: GFX9's waits ignored
branches, so valid kernels with a load in flight across a skippable block read stale data. It
was shown failing on the Cezanne, and is exact with the fix.

### Changed — dependencies
- **samvada 1.0.1 → 1.1.2.** Through 1.1.1, a descriptor on a dbus message samvada could not
  parse stayed queued and was returned by the next `TakeDevice`. So any local user could choose
  the fd that `gpu_surface_configure_native_logind` modesets onto (samvada 1.1.2 P1-1, HIGH, the
  class of CVE-2022-42012). samvada's public surface is unchanged: mabda calls
  `samvada_native_init`, `samvada_session_take_device`, `samvada_session_release_device` and
  `samvada_release`, all in 1.1.2's frozen eight. Its stricter `samvada_native_init` errors are
  all negative, and mabda branches on non-zero. 1.1.2 needs cyrius ≥ 6.6.13; mabda pins 6.7.18.
  Checked against the live system bus from this box: `samvada_native_init()` returns 0 and
  `samvada_version()` reports 1.1.2.
- **chitra 1.0.3 → 1.4.1.** Nothing frozen was renamed, and `chitra_png_decode_rgba8` /
  `chitra_jpeg_decode_rgba8` keep their signatures. chitra now also decodes progressive JPEG,
  and its subsampled-JPEG output moved toward `djpeg`. mabda documents PNG and baseline JPEG as
  before; `asset_load.tcyr` passes unchanged. chitra 1.4 no longer needs the stdlib `thread`
  leaf. It stays in mabda's `[deps].stdlib`, so consumer recipes that copy the list keep
  building.
- `cyrius.lock` is re-pinned for both: samvada c81fe21, chitra 0320010, plus chitra's
  transitive sankoch 2.8.9. mabda's stdlib `sankoch` leaf still provides it, and its bytes are
  unchanged.
- **The bundle's Requires block** (`dist/mabda.deps`, and the `include` lines that open
  `dist/mabda.cyr`) lists 9 leaves, down from 12. `alloc`, `string` and `fnptr` dropped out
  because samvada 1.1.2's bundle includes them, and distlib credits a dep's includes. They were
  redundant anyway: `vec`, `hashmap`, `chrono`, `sakshi` and `syscalls`, all still listed,
  include them. The bundle still compiles from a bare include (`make test-raw-include`), and a
  build with the old deps gives the old 12-leaf list, so it is the deps, not mabda.

### Security — the 4.4.0 audit
[`docs/audit/2026-11-17-4.4.0-audit.md`](docs/audit/2026-11-17-4.4.0-audit.md). Three reviewers
were split by trust boundary (the compilers, the kernel boundary, wgpu), followed by a
regression check of both 2026-11-16 audits (all 10 findings still fixed) and a CVE sweep.
**0 CRITICAL / 1 HIGH / 2 MEDIUM / 9 LOW in mabda, all fixed**, plus samvada's HIGH (above).
- **HIGH-1, GFX9 waits ignored branches** (`src/gfx9_waitcnt.cyr`). A wait inside a block a
  branch can skip cleared the tracker for the code after the merge. On the path that skipped
  it, a later load was read before it arrived, or a load landing late overwrote a register
  regalloc had recycled. Valid kernels silently got wrong data. Now nothing is in flight across
  a branch: every branch waits first, as SM75 already did. The new hardware kernel
  `wait_skipped_only_use` was wrong on 63 of 64 lanes on the Cezanne without the fix, and is
  exact with it.
- **MED-1, an equal-target loop latch hung GFX9.** On `OpBranchConditional %c %H %H` its
  back-edge phi copies were selected after the branch, where they never ran. It is now lowered
  as an OpBranch, byte-identical to that form.
- **MED-2, SM75 compiled exhausted ids as RZ.** An f64 divide near the 1024-id limit returned
  0.0 instead of failing. `_s75_put` now refuses any negative operand id with that operand's
  own code.
- **LOW:**
  - the flip wait takes only its own flip's event, with a real deadline (below);
  - NVIDIA's present maps a lost surface as AMD's does;
  - the modeset keeps the CRTC already driving the connector;
  - three wgpu surface edge cases (in "the older wgpu surface path leaked", below);
  - a uniform branch on a 0/-1 mask is refused;
  - branch targets come from a once-per-module label table instead of a stream scan per branch;
  - four size comments are fixed.

  Each code finding lands with a test; the HIGH and MED-1 tests are mutation-checked.
- **Four new control-flow kernels** (31 in the corpus): `wait_skipped_uniform_use`,
  `wait_skipped_only_use`, `loop_latch_same_targets` and its twin `loop_latch_branch`. They are
  lane-checked on the Cezanne and the TU116.

### Fixed — the flip wait (audit LOW-1–3)
- `native_kms_wait_flip_for(card_fd, crtc_id, user_data, seq_out)` takes only the
  FLIP_COMPLETE of the flip it waits for: its `user_data` (the FB id; NVIDIA now passes one too)
  and its CRTC. A wait that timed out on a flip the kernel went on to complete used to leave
  that event queued, and every later present returned one flip early.
- `native_drm_wait_event`'s timeout is one deadline. An EINTR no longer restarts the full second
  or counts as a retry.
- Both presents map the drain's -2 / -3 to `GPU_ERR_SURFACE_LOST`
  (`_native_present_rc_to_gpu_err`).
- `native_kms_pick_crtc` keeps the CRTC already driving the connector, so on two heads the
  console save and restore are this connector's own.

  Tests in `kms.tcyr` (383).

### Fixed — the compute-tier soak gate was flaky
`test-compute-tier-e2e` part D required one 40k-pass window after a 120k-pass warm-up to grow
RSS by at most 512 KiB.
- On Mesa 26.2.7 that window grew 0 to 2,216 KiB, in ~444 KiB steps, under both 4.3.1's build
  and 4.4.0's (`build/logs/cut-440-compute-tier-rss-ab-*.log`).
- Eight consecutive windows after it grew 0 each, and the Cyrius heap grew 0 B throughout
  (`build/logs/cut-440-compute-tier-soak-windows-*.log`). That is wgpu and the driver reaching
  their high-water mark later, not a leak.
- The gate now runs up to four windows and needs one within 512 KiB. A per-pass leak of 13 bytes
  or more grows every window, so it still fails.

### Security
- **(HIGH) Stack overrun in the native SPIR-V compile path.** `_native_shader_compile_spirv`
  (`src/backend_native.cyr`) declared `ptrs[2048]`, 64 MIR pointer records, but told
  `mir_mod_init` it held 128. The SPIR-V a consumer hands to `gpu_shader_module_create_spirv` on
  a native AMD context therefore wrote one 32-byte record past the buffer per `OpAccessChain`
  beyond 64. The 256-id budget caps a kernel at about 118 chains, so the overrun reached about
  1.7 KiB of the compile frame. `scripts/check-compiler-buffer-sizing.py` never saw it: it parsed
  only call sites whose arguments were all integer literals, and this one passed named values.
  Fixed: `ptrs[4096]`, and the gate (below) now fails a local buffer whose length is not
  checkable. Regression: `test_contract_many_access_chains` compiles 100 chains through the
  production path. Shrinking `ptrs[]` back to 2048 bytes fails it with `MIR_ERR_CAP_EXCEEDED`.

- **(HIGH) Stack write at an attacker-chosen offset in the native SPIR-V compile path.**
  `spirv_validate_stream` checks structure only (word counts), and nothing bounded a label `<id>`
  by `id_bound`. `gfx9_emit_program` indexes its 256-entry label-offset table by that id, so a
  module with `OpLabel %5000` and a small header `id_bound` stored the ISA position at
  `&laboff + 5000 * 8`, off the stack. Through `gpu_shader_module_create_spirv` this crashed the
  probe (exit 139). Fixed twice: lowering rejects any label or branch target that is 0 or
  `>= id_bound` (`_spirv_check_label`, `MIR_ERR_ID_OOR`), and the emitter bounds the id again
  before it indexes the table. Regression: the `oob_label` kernel (`tests/spirv/control_flow/`,
  generated) must be refused with `MIR_ERR_ID_OOR`, on the CPU and on hardware.

### Fixed — native compiler control flow (these compiled and ran wrong, with no error)
All found by probe kernels on the Cezanne while doing the named limits. Each is now a kernel in
`tests/spirv/control_flow/`, checked on all 64 lanes by `test-native-spirv-control-flow-e2e`.
- **Divergent if/else dropped the else block.** Isel took the false target to be the merge. The
  then-block's `s_branch MERGE` then carried the whole wave over the else block, and lanes 32–63
  of `if_else_div` kept their seed. Now the header saves the not-taken lanes
  (`s_and_saveexec` + `s_xor`). At the else label `s_or_saveexec` + `s_xor exec` flips EXEC to
  them, and the merge restores.
- **A branch read a stale condition flag.** An integer compare leaves its result in SCC (uniform)
  or VCC (divergent), and the branch read whatever the flag held when it executed. With an
  `OpUDiv` in between (it writes VCC), `if_vcc_clobbered` ran the then-block for lane 0 only.
  With an `s_add` in between (it writes SCC), `if_scc_clobbered_taken` skipped a taken branch.
  Now every branch and select checks whether the record just before it is its own compare, and
  re-emits the compare if not. Compares are pure, so this costs one instruction.
- **Divergent loops lost lanes.** The exit restored EXEC from a pair saved on the last iteration,
  so lanes that left the loop early never ran the code after it (`loop_div`: every lane with a
  zero trip count kept its seed). Now EXEC is saved once before the header and narrowed at each
  divergent exit (`s_and_b64` / `s_andn2_b64 exec, exec, vcc` + `s_cbranch_execz`). The exit
  label restores every lane that entered.
- **Phi copies were missing on conditional edges.** Only `OpBranch` emitted the copies an `OpPhi`
  needs on its edge, so a phi fed through `OpBranchConditional` kept a stale value. A do-while,
  whose latch is a conditional back-edge, never advanced its counter and **hung the GPU**
  (`loop_do_while`; the hang caused a compute-ring reset at 12:59:20 on this boot). Copies on a
  forward edge are now emitted before the branch, which is safe because every other path into
  that block copies again. Copies on a backward edge (to the loop header) are emitted after the
  exit test, so they run on the continuing path only.
- **The v4.1.0 int-compare `OpSelect` never worked.** Lowering decided it from the condition's
  uniformity, but the uniformity sweep runs after lowering, so every condition read
  `MIR_UNKNOWN`. Every int-compare select, the adjacent divergent case v4.1.0 shipped included,
  failed as `LOWER_ERR_SELECT_UNIFORM_COND`. The unit tests passed only because they ran the
  sweep by hand first.
- **Swapped loop phis lost a value.** Phi copies on an edge ran one after another, so a phi whose
  source is another phi of the same block read the value just written: a pair swapped every
  iteration came back (2, 2) instead of (2, 1). The copies are now a parallel copy: if any source
  on an edge is also written on that edge, every source goes through a temporary first
  (`loop_phi_swap`).
- **An f64 phi copied only its low dword.** The copy was one `v_mov_b32`, so an f64 loop
  accumulator kept a stale high half (`loop_phi_f64` got 0 where 12 is right). An f64 copy is now
  a `v_mov_b32` pair, and an f64 constant source is materialized into a pair first.
- **A dead load's VGPR was reused while the load was in flight.** waitcnt waits only before a use
  of a loaded value. Regalloc freed the register of a load nobody reads at its definition, gave
  it to the next value, and the load then landed on that value. Now a dead VMEM load keeps its
  register to the end of the program (`test_gfx9_regalloc_dead_load_keeps_register`). The
  phi-swap kernel loads `a[x]` without reading it, which is how this showed up.
- Regalloc and waitcnt read label ids on `LABEL` / `S_BRANCH` / `S_CBRANCH` records as value uses
  (the label field wasn't flagged as an immediate). That could extend the live range of an
  unrelated value with the same number, or put a wait before a branch for nothing. The fields
  are flagged now.

### Added — the compiler limits v4.1.0 left named
- **Nested divergent control flow.** `gfx9_isel` keeps a stack of open divergent regions, one
  saved-EXEC SGPR pair each: s[100:101] at depth 0, down to s[86:87] at depth 8
  (`GISEL_CF_MAX_DEPTH`). The regalloc ceiling drops to the deepest pair in use. If, if/else,
  loops with a divergent trip count, a divergent `break` from the loop body, do-while, loops
  inside ifs and ifs inside loops all compile. `GISEL_ERR_NESTED_SELECTION` now means "deeper
  than 8".
- **Int-compare `OpSelect`, all forms.** Lowering emits `MIR_OP_ISELECT`, and isel chooses once
  uniformity and order are known:
  - divergent condition: `v_cndmask_b32`;
  - uniform condition with a uniform integer result: `s_cselect_b32` (two different literals:
    `s_mov_b32` + `s_cselect_b32`);
  - uniform condition with per-lane values: `s_cselect_b64 vcc, -1, 0` + `v_cndmask_b32`.

  A compare that isn't adjacent is re-emitted. `v_cndmask_b32`'s `src0` may now be an inline
  constant; an SGPR or literal is copied to a VGPR first, because GFX9's constant bus forbids
  them next to VCC (llvm-mc confirmed).
- Error codes `GISEL_ERR_UNSTRUCTURED_CF` (105: a branch leaves a divergent region mid-way, or a
  layout EXEC masking can't follow) and `GISEL_ERR_COND_NOT_COMPARE` (106). Both are named by
  `gpu_shader_error_name`. `LOWER_ERR_SELECT_NOT_ADJACENT` / `_UNIFORM_COND` are no longer
  returned; the codes and names stay.
- `tests/spirv/control_flow/`: 21 SPIR-V assembly kernels (`head.spvasm`, plus `head_f64.spvasm`
  for f64), each with its expected lane values or refusal code.
  `scripts/gen-spirv-cf-fixtures.py` assembles and validates them, generates three more
  (`if_nest8`, `if_nest9`, `oob_label`), and writes `tests/tcyr/spirv_cf_kernels.cyr`.
  `make check-cf-fixtures` fails if that file is stale.
- `programs/native_spirv_control_flow_e2e.cyr` / `make test-native-spirv-control-flow-e2e` runs
  all 24 kernels through the public API on hardware and checks every lane. It is part of
  `test-native-all`.
- CPU tests: every kernel compiles or is refused with exactly its code. The ISA of each fixed
  bug is checked for the instruction that fixes it; for example, the dword before `s_and_saveexec`
  must be a `v_cmp`. Disabling the re-emission fails exactly those two assertions. There are
  also tests for the region stack (nesting, the depth limit, two ifs closing at one label, the
  inverted uniform back-edge) and the new encodings, dword-exact against llvm-mc.

### Added — N9.1: the Turing (SM75) instruction encoder (`@internal`)
- `src/sm75_encode.cyr` builds 128-bit SM75 instructions: a bit-field core, the scheduling word,
  and encoders for every instruction the design note's §3 selects. That covers `IADD3`, `IMAD`
  (and `.HI` / `.WIDE`), `LOP3`, `SHF`, `ISETP`, `SEL`, `MOV`, `FADD`, `FMUL`, `FFMA`, `FMNMX`,
  `FRND`, `F2I`, `I2F`, `MUFU`, `S2R`, `ULDC.64`, `LDG` / `STG` (`.STRONG.GPU`,
  `[R.U32 + UR]`), `BRA`, `EXIT` and `NOP`. Field positions come from Mesa's NAK encoder
  (`6aa7eaf09fc1`, MIT), used as a reference, not copied. Nothing calls it yet; the selector is
  N9.2.
- `tests/tcyr/sm75_encode.tcyr` (79 assertions) pins each encoder word for word. 27 rows are
  ptxas output: CUDA 13.4 on `chew` for a kernel doing that operation, or the captured kernels.
  The rest are forms ptxas didn't emit, which `nvdisasm -b SM75` decodes to exactly the intended
  instruction. Where NAK's encoder and ptxas disagreed, ptxas won:
  - `IMAD` carries a `!PT` carry-in at bits 87–90;
  - `F2I` sets `.NTZ`;
  - `FMUL` leaves src2 at 0;
  - `LDG`'s predicate is encoded reversed (PT = 0).
- Facts this pinned: a `BRA` offset is in 32-bit words from the next instruction; stall 15 with
  yield set is not a valid scheduling value (`nvdisasm` rejects `0x1F`); a register shift gets
  `.W` (shift mod 32), which matches GFX9's masked shifts.

### Added — N9.2: SM75 instruction selection (`@internal`)
- `src/sm75_isel.cyr`: `sm75_isel(m, out, out_len)` turns the MIR the AMD path uses (shared
  lowering and uniformity) into SM75 records, in the GISEL record shape with `SM75I_*` tags. It
  covers the straight-line part of the design note's §3:
  - integer `IADD3` / `IMAD` / `IMAD.HI` / `LOP3` / `SHF` / `ISETP`;
  - float `FADD` / `FMUL` / `FFMA` / `FMNMX` / `FRND`, plus `FABS` as an AND and `FCLAMP` as two
    `FMNMX`;
  - conversions, `MUFU` (`RCP`, `SQRT`), `MOV`, and `SEL` for both `CNDMASK` and `ISELECT`;
  - `S2R` for the builtins;
  - global `LDG` / `STG`, whose binding pointers are loaded once in a prologue
    (`ULDC.64 UR(4+2b), c[0x0][0x160+8b]`);
  - `EXIT`.
- Operand rules: a constant becomes a 32-bit immediate. src0 is always a register: a constant
  there swaps into src1 (commutative ops), flips its compare, or is copied into a temporary
  register with `MOV`. A constant subtrahend folds into a negated immediate.
- Conditions: on SM75 only `ISETP` writes P0, so `CNDMASK` (AMD's "the last compare") reads P0
  directly. An `ISELECT` re-emits its compare when P0 holds another.
- Refused by name, codes 130–134, all named in `gpu_shader_error_name`:
  - branches (`SM75_ERR_CONTROL_FLOW`; selected since N9.5);
  - f64, the GFX9-shaped `OpFDiv` macro, and the bfi select (`SM75_ERR_UNSUPPORTED_OP`);
  - a binding past 16.
- `tests/tcyr/sm75_isel.tcyr` (69 assertions) runs real kernels through the shared front end:
  SAXPY by LocalInvocationId and by GlobalInvocationId, the control-flow suite's five
  straight-line selects, and the integer-division macro. Hand-built MIR pins the operand and
  condition rules. `sm75_isel` joined the sizing gate's contract table.

### Added — N9.3: SM75 register allocation, scheduling and the compile driver (`@internal`)
- `src/sm75_regalloc.cyr`: a linear scan over one GPR file, R0–R254. It applies 4.4.0's
  dead-load rule from the start. The QMD register count follows NAK:
  `max(4, used + 2)`, because Volta and later reserve two GPRs per thread for the program
  counter. That matches ptxas's 4 for the captured `store_deadbeef`.
- `src/sm75_compile.cyr` encodes each record with physical registers and lays out the program the
  way ptxas does: `EXIT`, a branch to itself, then `NOP`s to a 128-byte boundary. Scheduling is
  the design note's deliberately conservative v1, because a wrong control word fails silently:
  - every instruction stalls 15 cycles with yield clear;
  - a variable-latency op (`S2R`, `LDG`, `MUFU`, `I2F`, `F2I`, `FRND`) writes scoreboard 0, and
    the next instruction waits on it;
  - `STG` sets read scoreboard 1, and the next instruction waits on it.
- The driver is `sm75_compile(cc, spirv, n, sass, sass_len, desc)` (shared front end →
  `sm75_isel` → `sm75_regalloc` → emit). It writes the SASS plus [length, register count,
  binding count]. `sm75_compile_spirv(words, n, sass, sass_len, desc)` is the pure-CPU compile
  frame, with all scratch on its own stack, for the CPU suite and for N9.4's backend.
- Verified on `chew`: SAXPY by LocalInvocationId and by GlobalInvocationId, and the five
  straight-line select kernels, compile to SASS that `nvdisasm -b SM75` decodes without error.
  The round trip caught `STG`'s UR and data registers swapped, which is fixed and pinned.
  `scripts/disasm-sass.sh` gained a file mode for this round trip.
- `tests/tcyr/sm75_compile.tcyr` (36 assertions) covers the register-count rule, reuse and the
  dead-load rule, the layout, every scheduling field of a whole kernel, and the
  output-buffer bound. Error codes 135–137 are named. `sm75_regalloc`, `sm75_emit`,
  `sm75_compile` and `sm75_compile_spirv` joined the sizing gate's contract table.

### Added — N9.4: SPIR-V on the native NVIDIA backend
- `gpu_shader_module_create_spirv` on an NVIDIA context now compiles the SPIR-V to SM75 SASS with
  `sm75_compile_spirv` and stages it in a program BO (`_nv_shader_compile_spirv`). Before, it
  was refused with `SHMOD_ERR_SRC_KIND`. The module carries the compiled register count,
  binding count and LocalSize. The NVIDIA shader-module struct grows from 48 to 72 bytes
  (`NV_SHMOD_LOCALX/Y/Z`; pre-captured SASS gets 1, 1, 1). The dispatch writes LocalSize into the
  QMD's `CTA_THREAD_DIMENSION0..2` (`_nv_qmd_set_block`); before, every block was 1, 1, 1.
  WGSL and GFX9 modules are still refused with `SHMOD_ERR_SRC_KIND`.
- A failed compile reports its own stage code through `gpu_last_shader_error`. A LocalSize past
  Turing's block limits (1024 threads; z at most 64) is the new `SHMOD_ERR_LOCAL_SIZE` (122).
- **On the TU116** (`chew`, nouveau): `programs/nvidia_spirv_compute_e2e.cyr` /
  `make test-nvidia-spirv-compute-e2e` runs the control-flow suite's kernels through the public
  API. The five straight-line kernels match all 64 lanes; they cover WorkgroupId, two bindings,
  int-compare selects with uniform and divergent conditions, and both two-literal forms. Every
  kernel with a branch is refused with exactly `SM75_ERR_CONTROL_FLOW`, each named in the
  program (N9.5 turned these into lane checks). The f64 kernel is refused as `SM75_ERR_UNSUPPORTED_OP`. The 13 existing masterless
  NVIDIA gates still pass (`build/logs/nvidia-gates-n9.4-20261116-140142.log`).
- `programs/nvidia_multibind_e2e.cyr` step 1 now expects the compiler's `CMP_ERR_VALIDATE` for
  its junk SPIR-V words instead of `SHMOD_ERR_SRC_KIND`. The invariant it guards is unchanged:
  SPIR-V is never run raw as SASS. CPU tests cover the compile-then-stage path on a fake
  context, the LocalSize limit, and the QMD block words.

### Added — N9.5: branches, loops and phis on NVIDIA
- `sm75_isel` selects `LABEL`, `BRANCH` and `COND_BRANCH`. A conditional branch re-emits its
  compare when P0 holds another (a label forgets P0, because the path in decides it), then
  branches with `@!P0 BRA <false>`. A loop's back-edge phi copies go on the edge that takes
  them: the guarded branch skips that edge, then the copies, then an unguarded `BRA` to their
  target. A branch to the label right after it is a fall-through and emits nothing.
  `SM75_ERR_CONTROL_FLOW` (132) now means only "copies on both edges of one branch", which the
  lowering never produces.
- There is no EXEC bookkeeping. Volta and later keep a program counter per thread, so a divergent
  branch is a predicated `BRA`. Two things GFX9 refuses therefore compile on NVIDIA: `OpReturn`
  inside a loop (`EXIT` retires only the threads that run it) and ifs nested deeper than 8.
  v1 emits no `BSSY` / `BSYNC` reconvergence hints. Threads that diverge still compute the
  right values, but they may not reconverge as early as ptxas code would. That is tracked in
  the design note's §7.
- `sm75_regalloc`: a value whose last read falls inside a loop stays live to the back-edge,
  because the next iteration reads it again. The rule iterates to a fixed point over nested
  loops. Every value is allocated once, so all of a phi's incoming copies land in one register.
- `sm75_emit` resolves labels in a first pass. A branch offset is in words from the next
  instruction. A branch to a label the program does not contain is
  `SM75_ERR_UNRESOLVED_LABEL` (138), named in `gpu_shader_error_name`.
- Fixtures: a `; nv-want:` / `; nv-refuse:` line in `tests/spirv/control_flow/*.body` gives the
  NVIDIA expectation where the hardware differs. The generator emits `cfk_nv_refuse` /
  `cfk_nv_want` alongside the AMD ones.
  - `refuse_return_in_loop` runs on NVIDIA (`i` for i ≤ 2, else untouched).
  - `if_nest9` runs.
  - `loop_phi_f64` is refused with `SM75_ERR_UNSUPPORTED_OP`, because f64 is not selected for
    NVIDIA yet.
- **On the TU116** (`chew`): `make test-nvidia-spirv-compute-e2e` now checks every kernel against
  its NVIDIA expectation. 22 of the 24 kernels compile, run, and match all 64 lanes. That covers
  every if, loop, break, continue, phi swap and nesting shape in the suite. The other two are
  refused with their codes: `loop_phi_f64` (f64) and `oob_label` (`MIR_ERR_ID_OOR`). All 22
  compiled kernels round-trip through `nvdisasm -b SM75` with no error. The 13 other masterless
  NVIDIA gates still pass (`build/logs/nvidia-gates-n9.5-20261116-141200.log`; the fall-through
  rerun is `build/logs/nvidia-spirv-n9.5-fallthrough-20261116-141300.log`). On Cezanne,
  `test-native-spirv-control-flow-e2e` is still 24 of 24 after the fixture change
  (`build/logs/test-native-spirv-control-flow-e2e-20261116-141228.log`).
- Tests: `sm75_compile.tcyr` (104 assertions) checks that every control-flow kernel compiles or
  is refused with exactly its NVIDIA code. It also checks the branch shapes: the re-emitted
  compare in `if_vcc_clobbered`, the latch's copy between its two branches, and no branch to
  the next label. A hand-built loop pins loop liveness, the phi's single register, both branch
  directions, the `@!P0` guard, and the unresolved-label refusals. In `sm75_isel.tcyr`
  (71 assertions), `if_div` now selects.

### Added — N9.6: ranga's kernels on NVIDIA (N9's done-when)
- **Fixed: a module's binding count differed between the backends.** `sm75_binding_count` counted
  only the bindings a kernel reads, while `gfx9_abi_assign` counts every binding it declares. ranga's
  one-buffer kernels declare three bindings: pixels, then the params block twice, as its u32 and
  f32 views. Invert and grayscale never read the f32 view, so their NVIDIA module wanted 2
  bindings where AMD's wants 3. ranga's 3-entry binding array was then refused by NVIDIA's
  dispatch alone (`GPU_ERR_OTHER`), and so were the flips' 4-entry arrays.
  - SM75 now counts declared bindings, like GFX9, so the same SPIR-V needs the same binding array
    on both backends.
  - The prologue still loads only the pointers the kernel reads.
  - The bug was found by running ranga's own suites on the TU116; the first, failing run is
    `build/logs/ranga-gpu-suites-nvidia-n9.6-20261116-142345.log`.
- **ranga's kernels are vendored**: `tests/spirv/ranga/*.spv`, ranga's bytes from ranga@de54123
  (`PROVENANCE`). `scripts/gen-spirv-ranga-fixtures.py` turns them into
  `tests/tcyr/spirv_ranga_kernels.cyr`, and `--from-ranga DIR` re-dumps them from a ranga
  checkout.
  - **The oracle.** The generator also *runs* each module in a small SPIR-V interpreter of its
    own, rounding every f32 operation to f32, on the gate's seeded input. It writes the output's
    FNV-1a 64 into the fixture as that kernel's golden. The interpreter shares nothing with
    mabda's compiler, so a bug in the shared front end (`spirv_lower`, MIR) cannot hide behind
    two back ends agreeing.
  - The gate's inputs are defined in the generator and emitted into the fixture, so the program
    and the oracle cannot drift: a 61 x 67 image (4087 pixels, the last workgroup partial),
    xorshift32 seeds, ranga's params blocks, and the output rasters.
  - `make check-ranga-fixtures` (python3 only) regenerates the fixture and requires an exact
    match. It runs in CI.
- **`programs/ranga_kernels_e2e.cyr`**: `make test-native-ranga-kernels-e2e` (AMD) and
  `make test-nvidia-ranga-kernels-e2e` (NVIDIA). Each kernel compiles through
  `gpu_shader_module_create_spirv` and is bound and parameterised as ranga's `gpu_pipeline.cyr`
  does it. Its output must hash to the golden, the 16 sentinel words past every buffer must stay
  untouched, and a source buffer must come back unchanged.
  - **All 11 match on both backends.** The interpreter, the Cezanne (GFX9) and the TU116 (SM75)
    agree on every output byte of every kernel.
  - The AMD gate joins `test-native-all`, which now gives 74 passed, 0 failed, 2 skipped of 76
    (`build/logs/test-native-all-20261116-143426.log`).
  - The NVIDIA gate joins the masterless set on chew, which is now 15 gates, all passing
    (`build/logs/nvidia-gates-n9.6-20261116-143258.log`). All 11 compiled kernels round-trip
    through `nvdisasm -b SM75` with no error.
- **ranga's four GPU suites** were built against this tree's `dist/mabda.cyr` in a scratch clone
  of ranga@de54123; ranga's repository is untouched. Two edits were needed in the clone: the
  4-argument table-builder call in `tests/gpu_spirv.tcyr`, and, for the NVIDIA run,
  `BACKEND_KIND_NVIDIA` in `gpu_context_supports_compute` with the suites opening
  `gpu_context_new_nvidia`.
  - On the Cezanne: `gpu` 48, `gpu_kernels` 53, `gpu_pipeline` 102 and `gpu_spirv` 54, all
    passing (`build/logs/ranga-gpu-suites-amd-n9.6-20261116-142307.log`).
  - **On the TU116, the same four suites and the same counts, all passing**, with a clean kernel
    log (`build/logs/ranga-gpu-suites-nvidia-n9.6-20261116-142509.log`).
  - ranga's `gpu_nvidia.tcyr` now fails 31 of 54 rows. That is by design: it pins ADR 005's
    refusals, and its header says to flip them when the guard lifts. ranga's side is filed in
    ranga (`docs/development/issues/2026-11-16-mabda-n9-nvidia-compute-lift-the-guard.md`).
- Tests: `sm75_compile.tcyr` (171 assertions) adds three tests. All 11 ranga kernels compile
  for SM75 and for GFX9 with equal binding counts (3 or 4) and LocalSize 256. A hand-built
  module declaring bindings 0 and 2 counts 3 on both backends. Invert loads exactly two binding
  pointers, never the unread f32 view.
- The N9 request is archived as resolved
  (`docs/development/issues/archived/2026-11-02-n9-spirv-to-sass-compiler-request.md`).

### Changed — SM75 scheduling from the Turing latency tables (the first N9 follow-on)
- **The control words.** `sm75_schedule` (`src/sm75_compile.cyr`) now sets every instruction's
  stall, scoreboards and wait mask from NVIDIA's Turing latency tables, as NAK carries them
  (`sm75_instr_latencies.rs`). It replaces v1, which stalled 15 cycles after every instruction
  and waited on every scoreboard at the next one.
  - **Fixed-latency ("coupled") results.** These are covered by stall counts. ALU → ALU waits 4,
    ALU ↔ FMA/IMAD 5, FMA → FMA 4, and a coupled result read by a decoupled op 6. A predicate
    takes 4 from ISETP to SEL and 12 from ISETP to a guarded BRA. A uniform register takes 2 from
    ULDC to LDG or STG.
  - **Variable-latency ("decoupled") results.** Each takes one of the 6 scoreboards, and the
    first instruction that reads or overwrites the result waits on it. A forward look gives an op
    a read scoreboard when one of its sources is overwritten before its result is waited on, and
    gives a STG one when a branch follows it. A scoreboard is waited on no sooner than 2 cycles
    after it is set.
  - **Branches and EXIT.** Each waits on every scoreboard, and its stall drains coupled writes
    (6 cycles), so no hazard crosses a block boundary. EXIT stalls 5, as in ptxas.
  - Yield stays clear, NAK's default.
  - The emitter takes at most 1024 records (`SM75_EMIT_MAX_RECS`). A hazard needing more than 15
    stall cycles, or a short control buffer, is the new `SM75_ERR_SCHEDULE` (139), named in
    `gpu_shader_error_name`. `sm75_schedule(isel, n, alloc, ctl, ctl_len)` follows the
    scratch-buffer contract and is in the sizing gate's table.
- **Fixed before it shipped.** The first draft gave a STG no read scoreboard when a branch
  followed it. A branch waits on scoreboards only, so it could not have waited for the STG to read
  its data register before the branch target overwrote it. Designing the independent checker
  found this, and `test_sm75_schedule_stg_before_branch` pins it.
- **Checked independently.** `_ck_sched` (`tests/tcyr/sm75_compile.tcyr`) decodes the emitted SASS
  rather than reusing the scheduler's operand table. It walks the program with the cycle counts
  the stall fields give and checks every hazard against its own copy of the latencies.
  - Every control-flow and ranga kernel passes it.
  - It is not vacuous: a shortened ISETP → BRA stall, a dropped scoreboard wait and a dropped read
    scoreboard are each caught.
  - `test_sm75_schedule_numbers` pins each table value on a hand-built program.
  - `sm75_compile.tcyr` is now 249 assertions.
- **On the TU116** (`build/logs/nvidia-sched-v2-20261116-145859.log`):
  - all 15 masterless NVIDIA gates pass;
  - 22 of the 24 control-flow kernels match every lane;
  - ranga's 11 kernels match their goldens;
  - ranga's four GPU suites pass with an NVIDIA context;
  - all 33 compiled kernels round-trip through `nvdisasm`;
  - the kernel log is clean.

  The minimum gaps are what is being tested. Across those kernels, 157 ALU → ALU, 135 ALU →
  decoupled, 86 FMA → FMA and 49 ISETP → guarded-BRA pairs sit at exactly their minimum. In the
  one captured ptxas kernel, ptxas agreed with the table except for ALU → STG data, where it used
  8 against 6. 42 such pairs sit at exactly 6 and pass.
- **New kernel `loop_lcg`** (`tests/spirv/control_flow/loop_lcg.body`): 4096 iterations of four
  dependent `acc * 5 + 7` steps, with two phis. It is checked lane by lane on both GPUs: on
  Cezanne the control-flow gate passes 25 of 25, and on the TU116 23 kernels run exactly and 2
  are refused as expected. The fixture generator gained an `lcg(x, steps)` helper for its
  expectation.
- **The win** (`make bench-nvidia-compute`, `programs/nvidia_compute_bench.cyr`). On the 33
  kernels, issue cycles per warp drop 4.5×, from 19065 to 4203.
  - On the TU116, the arithmetic-bound `loop_lcg` (4096 workgroups) takes **3731 µs against
    5527 µs, 1.48× faster**.
  - ranga's whole-image kernels at 1024 x 1024 are unchanged within ±3%. They are bound by PCIe:
    NVIDIA buffers are GART, and resident warps hide stall cycles.
  - Measured against `720eaf2` (the v1 schedule) on the same box, two alternating passes; log
    `build/logs/bench-nvidia-compute-v1-v2-20261116-150245.log`.

### Changed — SM75 predicate allocation (the second N9 follow-on)
- **Allocation.** `sm75_isel` now gives each MIR compare's `ISETP` one of P0–P6 (`_s75_palloc`)
  instead of always P0. Selection keeps a per-block table of the compare each predicate holds.
  - A `SEL` or a guarded `BRA` on a compare still held reads its predicate. Only a compare no
    longer held is re-selected, into a free predicate or else the least recently used one.
  - The last MIR compare's predicate is never evicted, because `CNDMASK` (the udiv macro's "VCC
    from the last compare") reads it.
  - A label empties the table, because predicate contents depend on the path in.
- **Record layout.** `ISETP`, `SEL` and `BRA` records carry their predicate in flags bits 12–14,
  9–11 and 10–12. The encoder writes it to `ISETP`'s destination (81–83), `SEL`'s predicate source
  (87–89) and the guard (12–14).
- **Scheduler and checker.** `sm75_schedule` and the independent checker `_ck_sched` track all
  seven predicates. A guarded branch's 12 cycles and a `SEL`'s 4 now count from that predicate's
  own `ISETP`.
- **Effect.** Across the 34 compiled kernels, no compare is re-emitted any more. Before, one was:
  in `if_vcc_clobbered` the udiv macro's compares overwrote P0, so the branch re-selected its
  compare. Now the branch reads P0 past the macro's P1–P3, which saves one `ISETP` and 8 issue
  cycles there. Real kernels rarely read a compare after another one, so the wider gain is
  small; the rule now holds for every block.
- **On the TU116** (`build/logs/nvidia-predicates-20261116-151429.log`):
  - nvdisasm decodes all 34 kernels and shows P0–P3 where expected;
  - the 15 masterless gates pass;
  - 23 of the 25 control-flow kernels match every lane, with the 2 refusals as expected;
  - ranga's 11 kernels match their goldens;
  - ranga's four GPU suites pass with an NVIDIA context;
  - the kernel log is clean.
- **Tests.**
  - `sm75_isel.tcyr` (94 assertions): `test_sm75_isel_conditions` now pins no re-emission, and
    `test_sm75_isel_predicate_eviction` covers least-recently-used eviction that spares the last
    compare and the table reset at a label.
  - `sm75_compile.tcyr` (263 assertions): `test_sm75_schedule_per_predicate`, plus the new
    `if_vcc_clobbered` branch shape.

### Changed — SM75 reconvergence: BSSY / BSYNC (the third N9 follow-on)
- **What it fixes.** Diverged threads on Turing run each path separately, and without help they
  stay apart: each group runs the code after the merge on its own. `sm75_isel` now brackets a
  closed divergent region with `BMOV.32.CLEAR RZ, Bd; BSSY Bd, <after its BSYNC>` at the head and
  `BSYNC Bd` at the merge. `BSYNC` waits for every thread the BSSY recorded to arrive or exit.
  The barrier is cleared first because BSSY accumulates into it, as both NAK
  (`nak_nir_lower_cf.c`) and ptxas do.
- **Which regions** (`_s75_ropen` / `_s75_rclose`):
  - **A divergent if.** The merge is its FALSE label, or for an if/else the label the THEN block
    jumps over the ELSE to.
  - **A loop with a divergent condition and one exit label.** The BSSY goes just before the
    header label, so the back-edges skip it.
  - **Only closed regions.** No branch inside may target a label outside except the merge, and
    no branch outside may target a label inside or the merge. A thread that left would hang the
    BSYNC. Anything else, such as a `break` out of an if inside a loop, runs unreconverged there,
    as before.
  - **No wasted syncs.** A merge followed only by labels, moves and branches up to the program's
    end or an enclosing region's merge gets no region (NAK's `parent_scope_will_sync`). ranga's
    bounds guards are the common case, so ranga's kernels are unchanged.
  - **Nesting.** The barrier is the nesting depth (B0..B15). Several regions ending at one label
    each get a BSYNC there, innermost first, and each BSSY targets the instruction after its
    own.
- **Encoding.** `sm75_enc_bclear` / `sm75_enc_bssy` / `sm75_enc_bsync` (0x355 / 0x945 / 0x941,
  barrier at bits 16–19 and 24–27, the BSSY's word offset at 34–63) are pinned against ptxas bytes
  from a divergent loop compiled on chew (`test_sm75_ptxas_golden_barriers`). The same test adds
  `ISETP … P1`, which pins predicate allocation's destination field.
- **Scheduling.** The clear and the BSSY carry no scoreboards, because barriers interlock in
  hardware (ptxas sets none). BSYNC is scheduled like a branch: it waits on every scoreboard,
  drains, and stalls at least 5, as ptxas does. A STG before a BSYNC takes a read scoreboard, as
  before a branch.
- **Checked.** `_ck_barriers` decodes the SASS and checks that every BSSY directly follows its
  barrier's clear and targets the instruction right after a later BSYNC on the same barrier. It
  runs on every control-flow and ranga kernel, and `_ck_sched` treats BSYNC like a branch.
- **New kernels.**
  - `if_then_lcg`: a divergent if/else, then the shared 4096-iteration LCG loop.
  - `if_nest_shared`: nested divergent if/elses with shared code after both merges, so B0 and B1
    are live together.

  Both are lane-checked on both GPUs. On Cezanne the control-flow gate passes 27 of 27.
- **Tests.**
  - `sm75_encode.tcyr` (91 assertions): the barrier goldens.
  - `sm75_isel.tcyr` (114): which kernels get regions, including the escaping if in
    `loop_break`, which gets none.
  - `sm75_compile.tcyr` (314): `test_sm75_bssy_shared_merge` (two regions at one label) and the
    barrier check on every kernel.
- **On the TU116** (`build/logs/nvidia-bssy-20261116-152801.log`):
  - nvdisasm decodes all 36 kernels, and every BSSY targets the instruction after its BSYNC;
  - all 15 masterless gates pass;
  - 25 of the 27 control-flow kernels match every lane, with the 2 refusals as expected;
  - ranga's goldens and four suites pass;
  - the kernel log shows no hang.
- **The win** (`make bench-nvidia-compute`). Measured against `516580c` (no BSSY) with the same
  bench, two alternating passes: `if_then_lcg` takes **3722 µs against 7144 µs, 1.92× faster**.
  Without reconvergence each half-warp ran the loop on its own; with it, the run matches
  `loop_lcg`, which has no divergence. Turing does not reconverge a split warp by itself.

### Changed — SM75 `OpFDiv` and f64 (the fourth N9 follow-on)
- **What it adds.** f64 on NVIDIA (F.a), then `OpFDiv` for f32 (F.b) and f64 (F.c). Every kernel
  in the f64 corpus now compiles for SM75, and so do 26 of the 27 control-flow kernels
  (`loop_phi_f64` loses its `nv-refuse`; `oob_label` is still refused, as on AMD).
- **f64 (F.a).**
  - f64 values live in even-aligned register pairs: `sm75_regalloc` claims a pair for every
    F64-typed id, and hazard tracking counts both halves.
  - The encoder gains DADD (b negated at bit 75), DMUL, DFMA (a negated at bit 72), DSETP,
    F2F.F64.F32 / F2F.F32.F64, I2F.F64, F2I.F64.TRUNC, FRND.F64 and LDG.E.64 / STG.E.64. All 15
    forms are pinned against ptxas bytes (`test_sm75_ptxas_golden_f64`).
  - Selection covers the MIR f64 ops the AMD corpus uses:
    - arithmetic and the FMA forms;
    - IEEE minNum / maxNum (a NaN yields the other operand) and clamp;
    - compares (DSETP), and the sqrt macro's class test (mask 0x260 only);
    - ldexp (musl's scalbn, with a fast path when the exponent is provably small);
    - conversions, selects, loads and stores.
  - Scheduling follows NAK's RedirectedFP64. On SM75 an f64 op takes a scoreboard AND the
    read-after-write delay: 9 to a reader, 8 to another f64 op. DSETP → SEL waits 9, and DSETP →
    a guarded branch waits 15. The independent checker decodes the f64 forms and tracks each
    predicate's DSETP wait.
- **f32 `OpFDiv` (F.b).**
  - The lowering is target-aware. `spirv_lower_set_target(SPIRV_TARGET_SM75)` makes `OpFDiv` one
    portable `MIR_OP_FDIV` (71) instead of GFX9's `v_div_scale` / `v_div_fmas` / `v_div_fixup`
    macro. `sm75_compile` sets the target around the lowering and restores GFX9 afterwards,
    after a refusal too.
  - Selection widens both operands and runs NVIDIA's f64 reciprocal fast path (a `MUFU.RCP64H`
    seed and DFMA refinement), then narrows. The double rounding is innocuous because
    53 ≥ 2·24 + 2. Zero, infinity and NaN operands are decided on the f32 bits.
- **f64 `OpFDiv` (F.c).** Full range and branch-free:
  - classify the operands and normalize both to [1, 2);
  - run the fast path and form the exact residual with DFMA;
  - rebuild the exponent, overflowing to infinity, with subnormal quotients rounded to
    nearest-even and the residual's sign breaking ties.
  Every IEEE special pair is in the oracle.
- **The wide id space.** One f64 division expands to about 140 MIR ids, so a kernel with two of
  them overflowed the 256-id space (`MIR_ERR_ID_OOR`).
  - SM75 got a 1024-id space first, through a separate `mir_mod_init_wide`. Its stages are sized
    from their own buffers.
  - GFX9 kept 256 at first, because its selection, waitcnt and encoder tables were sized for 256
    ids. The next section widens those and folds both inits into one 1024-id `MIR_MAX_CAP_IDS`.
  - `sm75_compile_spirv`'s frame is split in two: `_sm75_compile_back` holds the selection
    records and the register map. Each half stays under Cyrius's per-fn frame budget (about
    120 KB; past it a local array silently becomes static storage, with a warning).
  - The label tables stay keyed by SPIR-V `OpLabel` ids, which are below the id bound (≤ 256).
- **ranga's bilinear resize runs on NVIDIA.** `gk_resize_bilinear` was refused on both backends:
  its 201 ids plus temporaries pass 256. It now compiles for SM75 and is the twelfth ranga kernel
  (`tests/spirv/ranga/resize_bilinear.spv`: ranga de54123's bytes; the other eleven re-dumped
  byte-identical), with a golden from the generator's interpreter. GFX9 refused it by name
  (`rk_gfx9_refuse`: `MIR_ERR_ID_OOR`) until the next section, and the AMD gate and the CPU
  suite expected exactly that code.
- **The IEEE oracle.** `scripts/gen-f64-fixtures.py` writes `tests/tcyr/f64_cases.cyr`:
  - 15 kernels: fma, arith, cvt, subabs, vec, sqrt, i32_cvt, const, ldexp, select, f32_div,
    div, div_b, div2 (two chained divisions) and store_const;
  - for each, four sets of eight lanes, special and seeded random inputs, and expected outputs
    from Python's binary64 (an exact rational fma where Python < 3.13 lacks `math.fma`);
  - inputs kept out of what SPIR-V leaves undefined. f32 subnormals are out of f32_div, because
    Vulkan allows flushing them and GFX9 does.

  `programs/f64_kernels_e2e.cyr amd|nvidia` (`make test-{native,nvidia}-f64-kernels-e2e`) runs
  them through the public API and must match bit for bit; a NaN matches by class.
  `make check-f64-fixtures` is now a CI step.
- **Found on the way.**
  - The schedule checker refused programs longer than 256 instructions, with its message hidden
    by the print limit. It holds 1024 now, which is `SM75_EMIT_MAX_RECS`; div2 is 376.
  - The stack-array gate flagged `_s75_sb_clear`. One loop wrote both scoreboard arrays, guarded
    by `r < 256`, which the gate can't see. It is now two loops, one per array bound, with the
    same behaviour.
- **Tests.**
  - `sm75_encode.tcyr` (121 assertions): the f64 goldens.
  - `sm75_isel.tcyr` (138): `test_sm75_isel_fdiv` (one `MIR_OP_FDIV` under the SM75 target,
    none under GFX9, the expansions' shape, div2 failing in 256 ids and selecting in 1024) and
    `test_mir_mod_init_wide` (folded into `compiler_lower.tcyr`'s clamp test in the next
    section).
  - `sm75_compile.tcyr` (359): the f64 corpus and div2 under the schedule checker, bilinear's
    GFX9 refusal code, and the target restored after a lowering refusal. The backend's
    "refusals keep the selector's code" case moved to a binding past the 16-pointer bank.
- **On the TU116** (`build/logs/chew-nv-gates-fdiv-20261116-162117.log`,
  `chew-nv-ranga-bilinear-20261116-162635.log`, `nvidia-ranga-fdiv-20261116-162252.log`):
  - all 16 masterless gates pass, including the new f64 gate;
  - f64: 15 of 15 kernels, 512 lanes bit-exact, division included;
  - control flow: 26 kernels exact, `oob_label` refused as expected;
  - ranga: 12 of 12, bilinear included;
  - ranga's suites: `gpu` 48, `gpu_pipeline` 102 and `gpu_spirv` 54 pass. `gpu_kernels` passes
    52 of 53: the one failure is ranga's own "flip this when it can" assertion on bilinear, which
    now compiles. That is a ranga-side change for the consumer check.
- **On the Cezanne** (`build/logs/amd-gates-fdiv-20261116-162053.log`,
  `amd-ranga-bilinear-20261116-162635.log`): f64 15 of 15 (512 lanes), control flow 27 of 27,
  ranga 12 of 12 (bilinear refused as expected), and the f64 division, f32 division, layernorm,
  compute-store and SAXPY gates.

### Changed — one 1024-id MIR space, GFX9 included (found by the fourth follow-on)
- **What it fixes.** GFX9 refused ranga's bilinear resize with `MIR_ERR_ID_OOR`: its 201
  SPIR-V ids plus the lowering's temporaries passed the 256-id MIR space. It now compiles in
  16 VGPRs and matches its golden on the Cezanne, with the same output hash as the TU116 and the
  interpreter (`0x784d2538b784a2e0`). ranga's notes recorded the refusal as "reason -25", but
  `gfx9_regalloc`'s header (4.0.11) blamed it on register liveness. The measurement says ids,
  and the header is corrected.
- **One ceiling.**
  - `MIR_MAX_CAP_IDS` is 1024 (was 256), and `mir_mod_init` clamps to it.
  - `mir_mod_init_wide` and `MIR_MAX_CAP_IDS_WIDE`, added for SM75 in the previous section, are
    gone, because both back ends now take the same space.
  - The SPIR-V id bound stays at 256 (`NATIVE_SHADER_CAP_IDS`): the type, constant, decoration
    and builtin tables are keyed by SPIR-V ids.
  - `RA_MAX_REGS` (256) is the register file, a separate limit, and is unchanged.
- **The GFX9 tables**, now `MIR_MAX_CAP_IDS` entries each:
  - `gfx9_isel`'s four label tables;
  - `gfx9_waitcnt`'s outstanding-load map;
  - `gfx9_emit_program`'s VGPR file map and label offsets.

  Each stage refuses a module above the ceiling with its existing code. `CMP_ISEL_CAP` is 1024
  (was 256). `gfx9_waitcnt` now bounds its operand lookups by `cap_ids` (`_wc_out` /
  `_wc_mark`) instead of trusting every operand to be an id.
- **The compile frames.**
  - `_native_compile_spirv_isa` holds 1024 MIR values and 1024 MIR instructions (was 256 and
    512).
  - It splits the way SM75's frame does: `_native_compile_back` holds the two selected lists
    and the register map, so each half stays under Cyrius's per-fn frame budget.
  - `sm75_compile_spirv` gets 1024 MIR instructions too.
- **Nothing else moved.** Against `0854346`, every other kernel in the corpus compiles to
  byte-identical GFX9 ISA and RSRC words and identical SM75 SASS: ranga's 11, the 27
  control-flow kernels, the 15 f64 kernels, SAXPY and 100 access chains.
- **Tests.**
  - `test_gfx9_wide_id_space` (`compiler_compile.tcyr`): a 256-id frame refuses bilinear with
    `MIR_ERR_ID_OOR`, and the production frame compiles it in 16 VGPRs or fewer.
  - The ranga corpus test expects GFX9 to compile all twelve, and `GFX9_REFUSE` in the ranga
    generator is empty.
  - The cap tests use `MIR_MAX_CAP_IDS + 1`.
  - The clamp test uses a 1025-record buffer and takes over `test_mir_mod_init_wide`'s asserts.
- **On the Cezanne.** Same boot as the 12:59 compute-ring reset below; these runs caused no new
  reset.
  - `make test-native-all`: 75 passed, 0 failed, 2 skipped (DRM master), of 77
    (`build/logs/test-native-all-gfx9ids-20261116-173208.log`).
  - ranga: 12 of 12, bilinear at its golden (`amd-ranga-gfx9ids-20261116-173352.log`).
  - ranga's suites (`ranga-gpu-suites-amd-gfx9ids-20261116-173352.log`): `gpu` 48,
    `gpu_pipeline` 102 and `gpu_spirv` 54. `gpu_kernels` passes 52 of 53. The one failure is
    ranga's "flip this when it can" bilinear row, now due on both backends.
- **On the TU116**: all 16 masterless gates pass
  (`build/logs/chew-nv-gates-gfx9ids-20261116-173218.log`).

### Added — NVIDIA block-linear scanout
- **What it adds.** On nouveau, `gpu_surface_configure_native_kiosk` now scans out block-linear
  VRAM framebuffers:
  - ADDFB2 with `DRM_FORMAT_MOD_NVIDIA_BLOCK_LINEAR_2D(0, 1, 2, 0x06, h)`, the modifiers the
    Turing windows list (the kernel's `wndwc57e_modifiers`);
  - BOs of PTE kind 0x06 (Turing "generic memory"), set through GEM_NEW's `tile_flags`, with
    the block height in `tile_mode`;
  - the block height from NVK's heuristic: 16 GOBs (h=4) for anything 86 rows or taller.
- **The consumer contract is unchanged.** `acquire` returns a pitch-linear staging buffer (the
  same `NV_SFB_*` shape, `NV_SURFACE_PITCH` bytes per row), and `present` swizzles it into the
  back FB before the flip.
- **Linear fallback.** If anything on that path is refused, configure unwinds it and falls back
  to the linear FBs, as before. That covers the BO, the PRIME import, the kernel's modifier and
  size checks, and the staging BO. `NV_SURFACE_LAYOUT` records which layout is live, and
  `native_nv_surface_force_linear(1)` skips the attempt so a gate can compare the two.
- **The layout** (`native_nv_bl_*` in `backend_nvidia_tex.cyr`):
  - The GOB is TuringColor2D: 64 bytes × 8 rows. Its byte-address bits are x%16, then y%4,
    x/16, y/4 and x/32.
  - Blocks are one GOB wide and 2^h GOBs tall, laid out row-major.
  - Two independent references agree on every bit, and the CPU suite checks both: the kernel's
    Turing drm_panic writer (`nv50_set_pixel_swizzle`) and NVK's `CopyGOBTuring2D` line table.
  - The older Tegra / Fermi GOB formula is a different layout.
  - Sizes follow `nouveau_check_bl_size`.
- **The hardware check, masterless** (`make test-nvidia-blocklinear-e2e`). The copy engine
  (`TURING_DMA_COPY_A`, 0xC5B5, on the GR channel's subchannel 4 as NVK binds it) converts
  block-linear to pitch in hardware. For each case, two directions:
  - mabda's CPU swizzle into a kind-0x06 VRAM BO, then the copy engine back to pitch;
  - the copy engine into the BO, then mabda's CPU unswizzle.

  Results on the TU116 (`build/logs/chew-nv-blocklinear-20261116-175833.log`):
  - every pixel matches in both directions: 1920×1080 at h=4; 100×70, 52×50, 16×8 and 300×20,
    which have partial GOB columns and block rows; and 256×200 at each of h=0..5;
  - a control that swizzles at the wrong block height mismatches (3,200 of 51,200 words right);
  - the 1080p swizzle costs 5.9 ms a frame into VRAM through BAR1 (5.2 ms into host memory),
    inside a 60 Hz frame.
- **The scanout, from a seat.** The seat gate `make test-nvidia-surface-present-e2e` now runs two
  phases of 180 frames each, the default (block-linear) and then forced linear, and prints each
  phase's layout and frame time.
  - It shows a test card a wrong layout can't hide: a 32-px checkerboard, a green border, a 1-px
    diagonal and a moving bar. The old vertical gradient was constant along each row, so a
    swizzle error inside a row would not have shown.
  - It exits 7 if the kernel refuses block-linear, and it writes
    `build/logs/nvidia_surface_present_e2e-<timestamp>.log`.

  **Passed on chew, 2026-11-16, run from a text console with sddm stopped**
  (`build/logs/chew-nvidia_surface_present_e2e-20261116-183837.log`):
  - the kernel accepted the block-linear FBs at chew's 2560×1440 mode
    (`BLOCK-LINEAR scanout: h=4`, modifier `0x300000000606014`);
  - both phases presented 180 frames and the console was restored, with exit 0 and a clean
    kernel log;
  - the maintainer saw the two phases render identically.

  The first attempt ran from a terminal inside the Wayland desktop and was refused DRM master
  (exit 2, before configure). The failure message now says how to run it.
- **Cost at 1440p.** The phases took about 165 and 150 ms a frame. Most of that is the gate's
  per-pixel test-card fill in Cyrius; the roughly 15 ms difference is the swizzle into VRAM
  (5.9 ms at 1080p in the masterless gate). A copy-engine present would take that off the CPU;
  it is not in this item's scope.
- **New helpers:**
  - `native_kms_add_fb_xrgb8888_mod` and `native_kms_fb_cmd2_pack`;
  - `native_nv_gem_new_tiled` / `native_nv_gem_new_pack` and `native_nv_bo_create_kind`;
  - `native_nv_vm_bind_map_kind` / `native_nv_vm_bind_op_pack` (the kernel reads the PTE kind
    from the bind op's `flags` bits 7:0);
  - `native_nv_push_ce_copy_bl`.
- **Tests.**
  - `nvidia_blocklinear.tcyr` (new, 107 assertions): the layout against both references, every
    pixel of a 48×70 surface at h=0..5, a block's bijection, a swizzle round trip with partial
    columns and rows, the BO and bind packing, the ADDFB2 modifier packing, the copy-engine
    pushbuffer and the surface's block-linear fields.
  - `nvidia.tcyr` (386) and `kms.tcyr` (336).
- **On the TU116**, all 17 masterless gates pass with the new one
  (`build/logs/chew-nv-gates-blocklinear-20261116-180402.log`).

### Added — the seat-closeout gates
- **Every seat gate writes a log.** That covers the AMD and NVIDIA KMS, modeset and present
  gates, the NVIDIA surface present gate, and the new logind gate. Each goes through
  `scripts/seat-gate.sh`, which writes `build/logs/<gate>-<timestamp>.log`. Its header records
  the tty, the session type and the boot time, which decide whether a seat gate can pass at all.
  The person at the console often cannot copy anything back, so the log is the result.
- **One logged run per box** (`scripts/seat-closeout.sh`), from a text console with the display
  manager stopped:
  - `make seat-closeout-amd` runs `test-native-all` with `NATIVE_NEEDS_MASTER` emptied, so the
    DRM-master and logind gates run with the rest, then the linked example consumer. It lists
    the boot's GPU resets and fails on any, since a clean boot is required.
  - `make seat-closeout-nvidia` runs chew's five card-node gates.
- **The samvada live-bus gate** (`make test-native-logind-present-e2e`, built
  `-D MABDA_LOGIND`):
  - `samvada_native_init()`, then `gpu_surface_configure_native_logind` takes the card from
    systemd-logind over the system dbus, with no `SET_MASTER` and no root;
  - 120 frames are presented, then `gpu_surface_release` hands the device back;
  - a second configure and 30 frames show the device really returned.

  `test-native-all` skips it like the other master gates.
- **Found while writing it:** the logind path never returns the device on NVIDIA (`NvSurface` has
  no "mabda owns this fd" field). Fixed below.
- **chew's closeout passed** (`make seat-closeout-nvidia`, 2026-11-16,
  `build/logs/chew-seat-closeout-nvidia-20261116-191558.log`), from a text console with sddm
  stopped. All five card-node gates passed: `kms-summary`, `kms-scanout` (ADDFB2 with the corrected
  struct), `kms-modeset`, `present-e2e` (120 page-flipped frames) and `surface-present-e2e`
  (block-linear, then linear).
- **The Cezanne closeout passed, and looked right**: `make seat-closeout-amd`, 2026-11-17,
  `build/logs/seat-closeout-amd-20261117-111849.log`, the run after the double-buffer and
  console-restore fixes below. The maintainer confirmed the test card rendered correctly.
  - The red-screen gate and every surface teardown restored the console.
  - The gradient presented at 16,677 µs a frame, exactly 60 Hz. The test card ran 180 frames at
    33.7 ms each.
  - 78 of 78 native gates, the logind live-bus run and the example consumer passed again.

  The checks had already passed on the earlier run (a clean boot after package updates, from
  tty3 with sddm stopped; `build/logs/seat-closeout-amd-20261117-105059.log`):
  - 78 of 78 native gates passed, the DRM-master ones included: `test-native-kms-modeset`
    and `test-native-present-e2e` at 2560×1440.
  - The samvada live-bus run on AMD passed (`test-native-logind-present-e2e`). Logind handed
    over the card; the log confirms its fd is `O_NONBLOCK`. 120 frames were presented, the
    device returned, and the card was taken again for 30 more.
  - The example consumer ran cleanly.
  - It took three runs. The first two found the two present bugs fixed below: the size
    refusal, then the non-blocking flip wait.
- **chew's closeout, rerun after the flip-wait fix, passed** (`make seat-closeout-nvidia`,
  2026-11-17, `build/logs/chew-seat-closeout-nvidia-20261117-112453.log`, kernel 7.3.4).
  - All six gates passed: the topology probe, ADDFB2, the red modeset (console restored),
    120 page-flipped frames that now really wait for each flip, the test card block-linear then
    linear, and the logind run.
  - The logind run confirms logind's fd is `O_NONBLOCK` on nouveau too.
  - The kernel log stayed clean. **The seat-only closeout is done for 4.4.0.**

### Verified — the consumer check (2026-11-17)
Run against this tree's `dist/mabda.cyr` (6514b46 plus the uncommitted 4.4.0 work), in scratch
clones; no consumer repository was touched. **Rerun on the final cut tree** (after the samvada
and chitra moves and the audit fixes), with the same results everywhere:
- the name scan: 4,051 names, 0 shared;
- ranga on both GPUs (`build/logs/consumer-ranga-{amd,nvidia}-final-*.log`);
- soorat's probes (`build/logs/consumer-soorat-final-*.log`).

The first run:
- **Name scan:** none of the dist's 4,037 top-level names is defined by ranga's `src/`,
  soorat's dist or bijli.
- **ranga** (scratch clone of cca5976): its `lib/mabda.cyr` was replaced with this dist, and two
  of the five filed changes were applied: the 4-argument table builders in `tests/gpu_spirv.tcyr`,
  and `BACKEND_KIND_NVIDIA` in `gpu_context_supports_compute`. The suites open an NVIDIA context
  for the TU116 run. Both GPUs gave the same counts:
  - `gpu` 48/48, `gpu_pipeline` 102/102 and `gpu_spirv` 54/54 pass.
  - `gpu_kernels` passes 52 of 53. The one failure is ranga's "cannot yet lower it … flip this
    when it can" row: bilinear now compiles. That is the filed issue's item 5.
  - On the TU116, `gpu_nvidia` passes 23 of 54. The 31 failures are its pinned ADR 005 refusals,
    which now succeed (item 3). The kernel log stayed clean.
  - Logs: `build/logs/consumer-ranga-{amd,nvidia}-20261117-113114.log`.

  Every failing row is one ranga already has filed to flip
  (`ranga/docs/development/issues/2026-11-16-mabda-n9-nvidia-compute-lift-the-guard.md`).
- **soorat** (`scripts/probes/gpu/`, built with `MABDA_DIST`, on the Cezanne through wgpu): an
  A/B run, the 4.3.1 dist against this one, gave **identical results** apart from handles and
  timings.
  - **P6/MB1:** all 11 render pipelines build; the three error cases return a validation error
    and the process carries on; `sprite.wgsl` draws a frame that reads back exactly.
  - **P6/MB2–5:** 8 of 8 (shadow map, HDR bloom, IBL cube mips, sRGB copy, 4× MSAA,
    `gpu_particles` compute).
  - **P7:** upload `bytes_match=1` with 0 B of heap growth.
  - **P8:** 20,000 frames at 0 B of heap growth a frame, RSS flat (109.4 MB; 114.6 MB under
    4.3.1).
  - The legacy P6 probe (`p6_wgsl.cyr`, written against 4.2.0) builds 9 of 9 modules and 2 of 9
    pipelines under both dists. Those calls use the auto-layout, no-vertex-buffer form, matching
    soorat's own P6 record. MB1 is the probe that tests that path.
  - Logs: `build/logs/consumer-soorat-{old,new}-20261117-113114.log`, with each case's own log
    in the matching directory.
- **Not checked:**
  - **aethersafta** is still the Rust crate (0.50.0), with no Cyrius build to link.
  - **bijli** has no mabda dependency yet.
  - **rasa** and **kiran** are not checked out on the dev box.

### Fixed — the AMD native surface refused the monitor's mode silently
- **What happened.** The Cezanne seat closeout's first run (2026-11-17,
  `build/logs/seat-closeout-amd-20261117-103518.log`, a clean boot) passed 76 of 78 gates.
  `test-native-present-e2e` and `test-native-logind-present-e2e` failed at configure.
- **Why.** `_backend_native_surface_configure` refuses any size but the connector's preferred
  mode (audit HIGH-1: no silent substitution). Both gates asked for a fixed 1920×1080, and the
  box's monitor now runs 2560×1440. The refusal returned a bare 0, which the gate reported as "no
  connected connector?". NVIDIA's configure takes the size as a hint, which is why chew passed.
- **The fix.**
  - The refusal is now loud: `GPU_ERR_SURFACE_CONFIG`, with "the connector's mode is
    2560x1440, not the 1920x1080 asked for". A modeset failure records its stage code too.
  - `native_kms_first_connected_mode(fd, out)` reads the size to ask for without DRM master.
    It picks the same connector and mode as the modeset, and read 2560×1440 from this box's
    connector.
  - Both gates now configure with it and print the recorded reason if configure fails.
  - The no-substitution rule stands.
- **Tests.** In `kms.tcyr` (347): the query's bad arguments, the message's content and
  truncation, and both errors recorded with their messages.

### Fixed — AMD's native present showed every other frame, torn, and left the screen black
Found by comparing what the two seat runs showed on screen: NVIDIA's gates read as proofs and
AMD's looked broken. The AMD gates passed every check, but two bugs sat behind them.
- **The double buffer was broken since v3 Step 7.7.**
  - `native_kms_present` writes the FB it flipped to into the scanout record's `fb_id`.
    `_backend_native_surface_present` read FB A's id from that same field.
  - After the first flip it held B, so every later present targeted B. FB A's frames were
    never shown, and every other frame was drawn into B while B was on screen: half rate, torn.
  - The release then removed B twice and leaked A's FB until the fd closed.
  - The fix: NativeSurface keeps A's id at +124 (`NATIVE_SURFACE_FB_A_ID`).
    `_native_surface_back_fb_id` picks the back buffer from the two stable ids, and
    `_native_surface_after_flip` puts the scanout record back to A.
- **AMD switched the display off instead of giving it back.** Its teardown disabled the CRTC, so
  the screen stayed black until the kernel's console took it back after the program exited.
  NVIDIA's surface has restored the console since N8.3.
  - `native_kms_modeset_first_connected_save` reads the CRTC's config just before replacing it.
  - `native_kms_release_scanout_restore` sets it back, then frees without switching off. It
    falls back to switching off when nothing was saved or the restore is refused.
  - NativeSurface keeps the saved config (+120 `have_saved`, +128 the 104-byte config; 232
    bytes), and every teardown restores it: release, the size refusal, and a failed second-FB
    allocation.
  - The red-screen gate restores too, and says so.
- **AMD's present gate shows NVIDIA's test card.** `test-native-present-e2e` now runs the
  gradient (120 frames), then 180 frames of the checkerboard, border, diagonal and sweeping bar,
  with each phase's frame time. A broken flip shows there as torn edges, a bar that jumps back,
  or a frozen picture.
- **Tests.** In `surface.tcyr` (84):
  - eight frames of flips alternating B, A, B, A, with the acquired FB always the one flipped
    to and the scanout record back to A after each;
  - the restoring release's fallbacks;
  - the save variant's argument checks;
  - the new layout.

### Fixed — present on a logind fd: the flip-complete wait was a bare read()
- **What happened.** In the Cezanne closeout's rerun (2026-11-17,
  `build/logs/seat-closeout-amd-20261117-104420.log`), 77 of 78 gates passed and the kiosk
  present showed its gradient. The logind gate got its card, configured, and failed its first
  present with 99 (`GPU_ERR_OTHER`).
- **Why.** Both presents waited for the flip-complete event with a plain `read()` on the card
  fd. A kiosk fd blocks. systemd-logind opens the devices it hands out with `O_NONBLOCK`, so the
  read returned -EAGAIN before the flip completed.
  - The AMD present returned that as an error.
  - The NVIDIA present ignored the read's result, so on a logind fd it never waited for its
    flips. chew's logind run passed only because the frame fill is slower than a vblank.
- **The fix.**
  - `native_drm_wait_event` polls for the event, then reads it. It returns -ETIME after
    `NATIVE_DRM_EVENT_TIMEOUT_MS` (1 s) and retries on EINTR or a spurious wakeup.
  - `native_kms_wait_flip_complete` holds the old drain loop (VBLANK events skipped until the
    FLIP_COMPLETE), now shared.
  - `native_kms_present` and the NVIDIA present both use it, and NVIDIA's now fails when no
    flip completes.
  - The logind gate prints the fd's `O_NONBLOCK` flag, so the hardware log records the cause.
- **Tests.** In `kms.tcyr` (358), a non-blocking pipe stands in for the card fd. A bare read
  returns -EAGAIN and the wait times out, then an event is read once written. A VBLANK followed
  by a FLIP_COMPLETE is drained in one read and across two, and a malformed event fails with -3.

### Fixed — the logind present path kept the device on NVIDIA
- **What was wrong.** `gpu_surface_configure_native_logind` marked a surface as owning the fd it
  took from logind only on AMD (`NativeSurface +108`). An NVIDIA surface had no such field, so
  `gpu_surface_release` neither handed the device back to logind nor closed the fd. Both stayed
  taken until the process exited, and a second configure in the same process could not take
  the card.
- **The fix.**
  - `NvSurface` gains `master_owned` / `master_minor` at +288 / +292, making it 296 bytes.
  - `native_nv_surface_mark_master_owned` sets them, and the dispatcher now marks NVIDIA
    surfaces too.
  - The NVIDIA release calls `samvada_session_release_device` (under `-D MABDA_LOGIND`) and
    closes the fd, after the KMS teardown that still needs it. A kiosk fd stays the consumer's.
- **Tests.** In `nvidia.tcyr` (397), a release closes an owned fd on a real `/dev/null` fd,
  checked with `F_GETFD`, and leaves a kiosk fd open.
- **On hardware.** The live-bus gate now takes `amd|nvidia`; `make test-nvidia-logind-present-e2e`
  is in `seat-closeout-nvidia`. It fails with exit 9 if a surface isn't marked, and its second
  phase can only take the card again if the release returned it.
  **Passed on chew, 2026-11-16** (`build/logs/chew-nvidia_present_logind_e2e-20261116-192609.log`),
  from tty3 with sddm stopped. samvada reached the system bus and found the session. Logind
  handed over the card, and mabda owned it: 120 frames, then the device returned on release.
  The second phase took the card again and presented 30 frames. This is the first live-bus run
  of mabda's logind path, the run samvada 1.1.0's `libsystemd` shim deletion was waiting for.

### Fixed — the older wgpu surface path leaked a frame texture every frame
- **What leaked.** `gpu_surface_configure_wgpu` → `gpu_surface_acquire` → `gpu_surface_present`
  (`surface_state_*` underneath) never released the texture reference wgpu hands out per frame.
  The 4.3.1 CHANGELOG named it. Its acquire also bump-allocated 24 bytes a frame.
  - Measured on chew (NVK, Hyprland), the old behaviour grows the resident set by about 2 MiB per
    1,800 frames, about 1.15 KB a frame: roughly 250 MB an hour at 60 Hz.
- **The fix** (`src/surface.cyr`):
  - the record keeps the texture it handed out (`+80`; `WGPU_SURFACE_STATE_SIZE` is 88), and
    `surface_state_submit_present` releases it after `wgpuSurfacePresent`;
  - `surface_state_resize` and `surface_state_release` drop an unpresented one;
  - a failed acquire releases whatever texture wgpu returned with it;
  - the status struct is on the stack.
- **Behaviour change.** A second acquire before the present returns the same texture. Before,
  it asked wgpu again, which wgpu refuses. The newer path already worked this way. The texture
  `gpu_surface_acquire` returns belongs to the surface, which frees it at present, resize or
  release: don't release it yourself, and don't use it after the present. No consumer in the
  tree releases it (checked: soorat, rasa, ranga, bijli, aethersafta, kiran).
- **Hardened by the 4.4.0 audit** (LOW-1–3, `docs/audit/2026-11-17-4.4.0-audit.md`):
  - releasing an older-path record that is no longer the context's current surface now drops
    its unpresented frame too;
  - a present with no frame acquired returns `GPU_ERR_SURFACE_CONFIG` instead of calling
    `wgpuSurfacePresent`, as the newer path does;
  - a failed acquire allocates nothing: the reason goes to the error channel
    (`_surface_state_acquire_raw`), so retrying it every frame doesn't grow the heap.
- **The same leak, mixed.** `gpu_surface_acquire` on a `gpu_surface_configure` surface used to
  acquire a second reference that nothing released. It now returns the surface's own frame
  texture, which its present releases.
- **Tests** (`target_tier.tcyr`, 370, against the fake wgpu table):
  - one release per frame over 1,000 frames, with no heap growth;
  - the second acquire, a failed acquire, and resize and release with an unpresented frame;
  - `gpu_surface_acquire` on a configured surface.
- **The RSS check** (`make test-surface-wayland-e2e`, from a Wayland session). A new phase
  presents 1,800 frames through the older path after 300 warm-up frames, then 1,800 frames that
  release nothing, as a control. On chew, twice
  (`build/logs/chew-surface_wayland_e2e-20261116-185{344,458}.log`): 0 KiB of growth with the fix
  against 2,040–2,060 KiB for the control, and 14 of 14 checks passed. Those frames are never drawn
  into, so the window shows undefined contents; the gate now says so before the phase.
  `make test-gpu` passes on the Cezanne.

### Fixed — ADDFB2's request struct
- `drm_mode_fb_cmd2` is 104 bytes on x86_64, with `modifier[]` u64-aligned at +72. mabda laid it
  out as 100 bytes with `modifier` at +68, using ioctl `0xC06464B8` rather than the header's
  `0xC06864B8`.
- Linear scanout never noticed, because without `DRM_MODE_FB_MODIFIERS` the modifier is unused
  and the kernel zero-fills a short copy. Block-linear's modifier would have been read
  misaligned.
- `kms.tcyr` had pinned the wrong layout, and now pins the `sizeof` / `offsetof` the uapi header
  gives.
- The AMD and NVIDIA present paths share it. On NVIDIA it is hardware-checked by the block-linear
  seat run above, the first ADDFB2 with a modifier. On AMD it waits for the seat gates
  `test-native-kms-modeset` / `test-native-present-e2e`, which use the linear form. The
  masterless AMD suite is unchanged by it: `make test-native-all` 75 passed, 0 failed, 2 skipped
  (DRM master), of 77 (`build/logs/test-native-all-blocklinear-20261116-180401.log`).

### Changed — the scratch-buffer contract (`@internal`; no public API changes)
- `mir_mod_init(m, vals, vals_len, instrs, instrs_len, ptrs, ptrs_len, blocks, blocks_len,
  id_bound)`: the `cap_ids` / `cap_instrs` / `cap_ptrs` arguments are gone. Each is now the
  buffer's length divided by its record size. A `vals[]` longer than the id ceiling (256 then;
  `MIR_MAX_CAP_IDS` = 1024 since the GFX9 id-space change above) is clamped to it; it was
  rejected before. A length shorter than one record is rejected.
- `spirv_build_{type,const,decoration}_table(p, n, out, out_len)`: both `cap` and `id_bound`
  are gone. Each builder reads `id_bound` from the module header, as `gfx9_compile` always did,
  and returns -1 for a module shorter than a header. Dropping the argument is deliberate: with
  `(.., out, out_len)` in place of `(.., cap, out)`, a stale caller would still compile and then
  write through `cap` as a pointer. Now it fails to compile.
- `_spirv_resolve_builtins(.., out_bi, out_bi_len)`, `spirv_lower_module(.., out_bi,
  out_bi_len)`, `gfx9_isel(m, out, out_len)`, `gfx9_waitcnt(.., out, out_len)`,
  `gfx9_regalloc(.., alloc, alloc_len, hw)`, `gfx9_emit_program(.., buf, pos, buf_len)` and
  `gfx9_compile(cc, spirv, n, isa, isa_len, desc)` all take byte lengths. Each one checks its
  length before it writes anything.
- The compile context is 136 bytes (`CC_SIZE`). Each capacity-scaled buffer is bound with its
  length by `gfx9_cc_buf(cc, CC_X, buf, len)`. `CC_CAP_IDS`, the single record count that four
  buffers with three different record sizes had to honour, is removed.
- `gfx9_emit_program` checks for `CMP_RECORD_MAX_BYTES` (32) of room before encoding each
  record, and `gfx9_compile` checks for room for the prefetch pad. Before this the ISA output
  buffer had no bound at all. The production path checked `isa_len > 8192` only after emitting.
- The pure-CPU half of `_native_shader_compile_spirv` is now `_native_compile_spirv_isa`, so the
  CPU suite can drive the production compile frame. That function still screens the module the
  way `gfx9_compile` does (`CMP_ERR_VALIDATE`, then `CMP_ERR_TABLE` for an `id_bound` above 256),
  so a consumer sees the same codes as before.
- `scripts/check-compiler-buffer-sizing.py` is rewritten as a generic check. At every
  contract call, each `&buf, LEN` pair must satisfy `LEN <=` the enclosing function's
  `var buf[N]`. A local buffer passed with a non-literal length fails, unless the same function
  bounds that name first with `if (len > M)`, `M <= N`. A zero length outside an assertion fails
  as probable swapped arguments. 1000 pairs are checked; the old gate checked 124 call sites.

### Breaking — for a consumer that calls the `@internal` compiler directly
- **ranga** (`ranga/tests/gpu_spirv.tcyr:189-195`) calls the three table builders with the old
  5-argument form, `spirv_build_type_table(p, n, idb, idb, types)`. Against this bundle that
  is a compile error, *expects 4 arguments*. The fix is
  `spirv_build_type_table(p, n, types, <bytes of types>)`, likewise for the const (16-byte
  records) and decoration (16-byte records) tables. ranga's repo is not edited here.
  soorat, bijli and aethersafta do not reference the changed functions. rasa and kiran have no
  checkout on the dev box and were not checked.

### Fixed
- Four HW programs (`native_spirv_f64_{const,ldexp,select,i32_cvt}_e2e`) declared `isel[1024]`
  (21 records) while `gfx9_compile` always told `gfx9_isel` it had 256. The old gate missed it
  because it read only the first `store64(&cc + CC_*, ..)` on a line, and those programs packed
  three per line. The buffers are now 12288 bytes.
- In `tests/tcyr/compiler_backend.tcyr`, 18 `isel` / `out` buffers held fewer records than the
  call claimed (`isel[256]` passed a cap of 8). They are now sized to match.
- `spirv_lower_module` discarded `_spirv_resolve_builtins`'s return value. That was harmless
  only while the function could not fail.

### Added
- Error codes `LOWER_ERR_OUTBI_SHORT` (35), `RA_ERR_ALLOC_SHORT` (53) and
  `CMP_ERR_ISA_OVERFLOW` (88). `gpu_shader_error_name` names all three, and the
  `MIR_ERR_BAD_INIT` / `MIR_ERR_VALS_OVERRUN` / `CMP_ERR_TABLE` reasons now describe lengths.
- Tests: `test_contract_many_access_chains`, `test_contract_short_buffers_fail_before_writing`
  (each buffer shortened alone fails with its own stage's code and writes nothing past its
  length), `test_contract_short_tables`, `test_gfx9_cc_buf_layout`, and
  `test_mir_mod_init_oversized_vals_clamps`. `test_mir_mod_init_contract` is rewritten for
  derived capacities, and the `_spv_build_many_chains(buf, n)` fixture is added.

### Verified — the cut (2026-11-17, the final tree)
- **CPU:** 29 suites, **7932 assertions**, 0 failed
  (`build/logs/cut-440-final-cpu-suite-*.log`).
  - Every CI gate passes locally (`build/logs/cut-440-ci-gates-*.log`): per-file lint,
    `--strict-deferrals` and `fmt --check` over every file, `cyrius vet`, buffer sizing, the
    ranga / f64 / control-flow fixtures, stack-array sizing, program write lengths, the count
    script, fuzz logs, the make dry-run, `fuzz`, the smoke build with DCE, `example-link`,
    `test-raw-include`, version-check, and the security scan.
  - `cyrius distlib` is idempotent: 1,861,396 B. Its one warning is the tracked M10.
- **Cezanne** (Mesa 26.2.7, Linux 7.3.4, no GPU reset this boot;
  `build/logs/cut-440-final-cezanne-hw-*.log`):
  - `make test-native-all`: 75 passed, 0 failed, 3 skipped for DRM master;
  - `make test-gpu`: passed;
  - `test-native-spirv-control-flow-e2e`: 31 of 31 kernels, the audit's four new ones
    included.
- **TU116** (`chew`; `build/logs/chew-cut-440-final-nvidia-masterless-*.log`): all 17
  masterless gates, the new kernels lane-exact, and `make test-gpu` on NVK, with no nouveau
  errors.
- **Benches:** `cyrius bench` matches 4.3.1 within noise, run in the same hour on the same box
  (`build/logs/cut-440-bench-ab-*.log`). The new baseline is
  `docs/audit/baselines/2026-11-17-cpu-bench-baseline.csv`.
- **The consumer check:** rerun on this tree, the same results as above.
- **The seat closeout passed on both boxes**, on the committed tree (`7a5df78`), after the
  audit's flip-wait and CRTC-pick fixes and the samvada move. Both ran from tty3 with sddm
  stopped.
  - **Cezanne** (`build/logs/seat-closeout-amd-20261117-122835.log`, a clean boot):
    - 78 of 78 native gates, the three master gates included;
    - the modeset on CRTC 108, with the console restored;
    - the gradient at 16,678 µs a frame, and the test card at 33.5 ms;
    - the logind live-bus run on samvada 1.1.2: the card handed over, 120 frames, returned,
      and taken again for 30;
    - the example consumer.
  - **chew** (`build/logs/chew-seat-closeout-nvidia-20261117-123117.log`; the same sources as
    `7a5df78`, by digest):
    - all six gates: the topology probe, ADDFB2, the red modeset (console restored), 120
      page-flipped frames, and the test card block-linear (h=4) then linear;
    - the logind run on samvada 1.1.2: handed over, 120 frames, returned, and 30 more.

    The surface gate's 150 ms a frame is unchanged from every earlier run; it is the gate's own
    CPU fill.

### Verified — during development
- CPU: 29 suites, **7847 assertions** before the cut, 0 failed (4.3.1: 6880; 6929 after the scratch-buffer
  contract; 7033 after the compiler limits; 7112 after N9.1; 7181 after N9.2; 7217 after N9.3;
  7232 after N9.4; 7289 after N9.5; 7356 after N9.6; 7435 after the v2 scheduling; 7472 after
  predicate allocation; 7557 after BSSY / BSYNC; 7658 after `OpFDiv` / f64; 7661 after the GFX9
  1024-id space; 7770 after block-linear scanout; 7803 after the wgpu surface leak; 7814 after
  the NVIDIA logind fix). Per-file lint, `--strict-deferrals` and `fmt --check` are clean on every
  changed file. `cyrius vet`, the sizing / stack-array / write-length / count-script /
  make-dry-run / cf-fixtures / ranga-fixtures / f64-fixtures gates, `fuzz`, `example-link` and
  `test-raw-include` pass.
  `cyrius distlib` is idempotent.
- AMD Cezanne, scratch-buffer contract: `make test-native-all` gave 72 passed, 0 failed,
  2 skipped (DRM master), the same as 4.3.1 (`build/logs/test-native-all-20261116-123553.log`).
- AMD Cezanne, control flow: `test-native-spirv-control-flow-e2e` passes 24 / 24, and
  `make test-native-all` gives 73 passed, 0 failed, 2 skipped, of 75
  (`build/logs/test-native-all-20261116-131938.log`). ⚠ This boot took a compute-ring reset at
  12:59:20, when the `loop_do_while` probe hung the GPU before its fix. That was a per-queue
  reset, not MODE2, but render gates on this boot ran after it. The clean-boot rerun is already
  a 4.4.0 closeout item.
- NVIDIA TU116 (`chew`): the new `test-nvidia-spirv-compute-e2e` and the 13 existing masterless
  NVIDIA gates pass (`build/logs/nvidia-gates-n9.4-20261116-140142.log`). The 5 card-node gates
  need a seat, as at every release. ranga's suites ran later (N9.6, and the consumer check
  above).

## [4.3.1] — 2026-11-16

**The render tier's MB2–MB5: depth and shadows; render formats, MSAA, views, mip generation,
copies and readback; compute on wgpu; a Wayland window surface.** What soorat's GPU milestones
M6–M9 asked of mabda (`docs/development/issues/archived/2026-11-15-render-tier-for-geometry-consumers.md`)
is on the public tier. The launcher goes from 81 to **83 slots**: 4.3.0's revision lacked the
compute pass encoder's release and the compute pipeline's bind group layout (the user approved the
one extra rebuild). Audit: [`docs/audit/2026-11-16-4.3.1-audit.md`](docs/audit/2026-11-16-4.3.1-audit.md).

**Verified.**
- CPU: 25 suites, **6880 assertions**, 0 failed (cyrius 6.7.18; 4.3.0: 24 / 6474); per-file lint
  and `--strict-deferrals`, `fmt --check` and vet clean; `cyrius distlib` regenerated.
- AMD Cezanne (RADV, wgpu-native v29.0.1.1): `make test-gpu` — 9 programs, 112 PASS / 0 FAIL, incl.
  the new **`target_tier_e2e` 27** (MB2 + MB3) and **`compute_tier_e2e` 13** (MB4);
  `test-native-all` 72 passed, 0 failed, 2 skipped (DRM master); `native_render_tier_e2e` 6/6.
- NVIDIA TU116 (`chew`, NVK + nouveau): `make test-gpu` on NVK, the same 9 programs, 112 PASS / 0
  FAIL (f64 end to end included); the 13 masterless NVIDIA gates PASS, incl.
  `nvidia_render_tier_e2e` 6/6 (the 5 card-node gates need a seat, as at every release).
- soorat's probes against this bundle (`soorat/scripts/probes/gpu/`, `MABDA_DIST`): **P6/MB2-5**
  (`p6_mb25.cyr`, new) 8 / 8 with soorat's own shaders and layouts — `shadow.wgsl`'s depth-only
  pipeline writes a shadow map that binds as `pbr.wgsl`'s group 2; `bloom.wgsl` `fs_threshold`
  keeps 4.0 in RGBA16F; an RGBA16F cube rendered face by face through attachment views, its mips
  generated, binds as `pbr.wgsl`'s IBL group 3; an sRGB copy; `sprite.wgsl` at 4x MSAA resolves
  antialiased edges; `gpu_particles.wgsl` steps 200 particles exactly. **P6/MB1** still builds all
  11 pipelines, returns its error cases and draws its sprite. **P8**: 100,000 frames, RSS flat at
  43.0 MB, 0 B of heap per frame, 21.3 s.
- **MB5 on hardware:** `make test-surface-wayland-e2e` — **12 passed, 0 failed** in a Hyprland
  session on the Cezanne (`WAYLAND_DISPLAY=wayland-1`, kernel 7.2.14, log
  `build/logs/surface_wayland_e2e-20261116-092215.log`): an xdg_toplevel window opened from Cyrius,
  the `WGPUSurface` from it, capabilities (7 formats, 3 present modes, BGRA8 and FIFO listed), BGRA8
  configure with AUTO_NO_VSYNC (resolved to Immediate), frame 0 read back in BGRA order, 120 presented
  frames, a 4x MSAA target resolved into a frame, resize to half size, AUTO_VSYNC (resolved to Fifo:
  Hyprland lists no FifoRelaxed) for 5 frames, release. Neither box has a compositor outside a
  desktop session (a tty; an SDDM greeter), so this gate runs there by hand; every run writes
  `build/logs/surface_wayland_e2e-<timestamp>.log` (date, host, kernel, commit, session, output).

### Added — MB2: depth and shadows

- **Render targets of any render format** — `gpu_render_target_create(ctx, w, h, fmt, samples)`
  (`src/gpu_target.cyr`): RGBA8, RGBA8 sRGB, BGRA8 (+ sRGB), RGBA16F or **Depth32F**, 1 or 4
  samples; `gpu_render_target_read` (8 bytes per texel for RGBA16F, f32 depths for a depth target,
  the resolved image of a multisampled colour target).
- **The render pass descriptor** — `gpu_pass_desc_new` / `_reset` / `_color` (up to 8, numbered
  in order: `@location(n)`) / `_color_clear` / `_color_store` / `_color_resolve` / `_depth` /
  `_depth_store` / `_depth_read_only` / `_label`, and `gpu_render_pass_begin_desc`: load or clear,
  store or discard, a depth attachment with a clear depth, read-only depth, **depth-only passes**
  (no colour attachment, with MB1's fragment-less pipelines). `GPU_LOAD_*` / `GPU_STORE_*` carry
  WebGPU's numbers. The same pass record takes every MB1 draw-time call.
- A depth target binds as a `texture_depth_2d` for a comparison sampler (HW: the shadow lookup in
  `target_tier_e2e`).

### Added — MB3: formats, MSAA, views, mips, copies, readback

- **Textures in the render formats** — `gpu_texture_create_*` take RGBA8 sRGB, BGRA8 (+ sRGB),
  RGBA16F and Depth32F (`mabda_texfmt_texture_ready`); every uncompressed colour texture on wgpu is
  also a render attachment (rendered into through a view, mip-generated by a blit); a depth texture
  is never a copy destination (WebGPU has no depth32float upload: depth is rendered).
- **KTX2 / DDS** RGBA8 sRGB, BGRA8 (+ sRGB) and RGBA16F containers map to their own ids (punchlist
  AL.0 for the uncompressed formats; numbers pinned from `vulkan_core.h` / `dxgiformat.h`), so wgpu
  samples an sRGB asset with the sRGB decode. The compressed sRGB variants still collapse to the
  UNORM id (`mabda_*_format_is_srgb` reports it). Native samples RGBA8 sRGB as RGBA8, as before.
- **4x MSAA** — a multisampled colour target is a multisampled texture plus its 1-sample resolve
  texture; every pass resolves into it (or into `gpu_pass_desc_color_resolve`'s target, e.g. a
  surface frame); binding, copying and reading it use the resolved image. Multisampled depth.
- **Several colour targets** in one pass (up to 8).
- **Texture views** — `gpu_texture_view_create(ctx, tex, dim, base_mip, mip_count, base_layer,
  layer_count)`, `gpu_texture_view_attachment(ctx, tex, layer, level)`, `gpu_texture_view_release`:
  a cube face or mip level as an attachment (IBL prefiltering), bindable as a texture, readable
  (its first level and layer), copyable.
- **Mipped cubes** on wgpu (`gpu_texture_create_cube`'s `mip_count`; one level before).
- **Mip generation on wgpu** — `gpu_texture_generate_mipmaps` (it returned NOT_IMPLEMENTED there):  #skip-lint
  a render blit per level and per layer, for RGBA8, RGBA8 sRGB (filtered in linear space), BGRA8
  (+ sRGB) and RGBA16F, 2D, arrays and cubes; one blit pipeline per format, cached.
- **Texture-to-texture copies** — `gpu_texture_copy(ctx, src, dst)` and
  `gpu_texture_copy_rect(ctx, src, sx, sy, dst, dx, dy, w, h)` (launcher slot 77): textures,
  targets or views; same format or its sRGB twin.

### Added — MB4: compute on wgpu

- **Compute pipelines from a descriptor** — `gpu_compute_desc_new(module, entry)` /
  `_bind_group_layout` / `_label`, `gpu_compute_pipeline_create_desc`, `gpu_compute_pipeline_release`
  (`src/gpu_compute_tier.cyr`): explicit layouts mixing read-write / read-only storage and uniforms
  (MB1's layout builder), soorat's particle shape.
- **Compute passes** — `gpu_compute_pass_begin` / `_set_pipeline` / `_set_bind_group` (dynamic
  offsets) / `_dispatch` / `_end` (submits; an encoding error is `GPU_ERR_VALIDATION`, the pass is
  dropped, not the process).
- **`gpu_compute_dispatch` on wgpu** (it returned `GPU_ERR_OTHER`): the module's one compute entry
  point, the layout wgpu derives (launcher slot 82), group 0 bound from the native binding array
  (pair k's first word is the buffer at `@binding(k)`); the pipeline cached per module. HW: a WGSL
  kernel, the native suite's SAXPY SPIR-V, and its f64 arith SPIR-V within 1 ULP of the CPU (RADV
  contracts `a*b + c` into an FMA, which Vulkan allows).
- **f64 on wgpu runs end to end**, so `gpu_caps_wgpu_shader_f64` is now the ShaderF64 device bit
  (`MABDA_WGPU_COMPUTE` = 1; 0 on a launcher without slots 81–82).
- Storage readback of any byte window (MED-1 below).

### Added — MB5: a Wayland window surface

- `gpu_surface_create_wayland(ctx, wl_display, wl_surface)` (slot 78), `gpu_surface_capabilities`
  (slot 79) with `gpu_surface_caps_new` / `_format_count` / `_format` (MABDA_TEXFMT ids) /
  `_present_mode_count` / `_present_mode` / `_has_format` / `_has_present_mode`,
  `gpu_surface_resolve_present_mode`; `GPU_PRESENT_FIFO` / `_FIFO_RELAXED` / `_IMMEDIATE` /
  `_MAILBOX` and mabda's **`GPU_PRESENT_AUTO_VSYNC`** (FifoRelaxed, else Fifo) and
  **`GPU_PRESENT_AUTO_NO_VSYNC`** (Immediate, else Mailbox, else Fifo).
- `gpu_surface_configure(ctx, w, h, fmt, present_mode)` in any listed format (**BGRA8, BGRA8
  sRGB**; it was forced to RGBA8), `COPY_SRC` too when the surface allows it (screenshots);
  `gpu_surface_acquire_target` returns the frame as a texture object (attach it, or resolve into
  it); `gpu_surface_present` presents it and releases the frame's texture and view (the older
  `gpu_surface_acquire` path never released the texture reference); `gpu_surface_resize`.
- `programs/surface_wayland_e2e.cyr` — a Wayland client in Cyrius (libwayland-client through the
  process's own libc `dlopen`, found by a GNU-hash lookup; the xdg-shell tables built in Cyrius):
  window, surface, capabilities, 120 frames, an MSAA resolve into a frame, resize, AUTO_VSYNC.
  `make test-surface-wayland-e2e`, from a Wayland session (not in `test-gpu`); every run writes
  its output, with the date, host, kernel, commit and session, to `build/logs/`.

### Added — the native subset

- On native AMD and NVIDIA, `gpu_render_target_create` serves RGBA8 x 1, `gpu_render_pass_begin_desc`
  one cleared and stored colour attachment, and `gpu_render_target_read` the target (NVIDIA's
  128-byte row pitch un-padded); depth, MSAA, the other formats, views and copies are named
  `GPU_ERR_NOT_IMPLEMENTED` (the native render tier, roadmap / soorat L7).  #skip-lint

### Changed

- **Launcher: 81 → 83 slots** — `[81] wgpuComputePassEncoderRelease`,
  `[82] wgpuComputePipelineGetBindGroupLayout`. Consumers copy the 4.3.1 `deps/wgpu_main.c`. An
  81-slot launcher still runs everything else; the compute tier refuses there with
  `GPU_ERR_FFI_SYMBOL` rather than leak each pass's encoder.
- **One wgpu texture record** (80 bytes, `src/backend_wgpu.cyr`) for textures, render targets, views
  and surface frames, replacing three 32-byte layouts. Opaque to consumers; a program that built a
  32-byte struct by hand to read a render target back must call `gpu_render_target_read` (mabda's
  own `render_tier_e2e` / `error_channel_e2e` and soorat's P6/MB1 probe did).
- The Backend slot table grows 488 → 632 bytes (the target, compute and surface blocks); the
  per-context render state 8448 → 9112.
- `gpu_render_pass_begin` is a one-attachment descriptor pass on wgpu (same behaviour).

### Fixed

- **MED-1** — the wgpu buffer readback returned 0 with stale bytes for an unaligned window: the
  copy was refused and dropped, and the staging buffer read anyway. The window is widened to word
  bounds, a refused copy returns its error, and the encoder is released.
- `backend_get_slot` on a null backend (an unwired context) read address `off`: a segfault through
  the texture dispatchers (LOW-1).
- Leaks: every wgpu compute pass encoder (slot 81); the legacy `compute_dispatch`'s pass encoder,
  command encoder and pass descriptor; the 8-byte map status and the 48-byte staging descriptors
  of every buffer and texture readback (LOW-2).
- A readback of a mipped wgpu texture read its width as its format (LOW-3, the unified record).
- `depth_stencil_state` (the legacy builder) wrote `WGPUOptionalBool` 2 — Undefined — for "depth
  writes on" (LOW-4).
- Two `gpu_surface_configure` records sharing a `WGPUSurface` released it twice (LOW-5).

### Metrics

- 68 domain modules (+5: `gpu_target`, `gpu_compute_tier`, `backend_wgpu_target`,
  `backend_wgpu_ctier`, `backend_wgpu_surface`); 25 test suites (+`target_tier.tcyr`, 337
  assertions); 3 new HW programs.
- Benches (new): `pass_desc_fill_3_colour_depth` 117 ns (the per-frame refill; 2.6 µs before its
  reset cleared only the header), `compute_group_plus_dispatch_calls` 54 ns.

### Next

Phase 3 of the 2026-11 plan: N9, SPIR-V → SASS for the NVIDIA backend
(`docs/development/issues/2026-11-02-n9-spirv-to-sass-compiler-request.md`).

## [4.3.0] — 2026-11-16

**The render tier's first milestone (MB1), and the repairs filed against 4.2.0.** A geometry
renderer can now draw through the public `gpu_*` tier alone: a pipeline descriptor (named entry
points, an optional fragment stage, vertex layouts, topology, culling, blending, depth state,
explicit bind group layouts), bind groups of buffers, textures and sampler objects, and the
draw-time calls (vertex and index buffers, indexed draws, dynamic offsets, viewport, scissor). A
validation error no longer aborts the host process: it returns a `GPU_ERR_*` with wgpu's reason.
The C launcher grew from 67 to 81 slots in **one** revision that already carries every slot
MB2–MB5 needs, so consumers rebuild their launcher copy once for the whole render tier.
Requested by soorat's Cyrius port (`docs/development/issues/archived/2026-11-15-render-tier-for-geometry-consumers.md`,
its ledger L2–L6); the other 2026-11 filings are fixed here too (L17, L12, L24, and the three
from ranga's NVIDIA run). Audit: [`docs/audit/2026-11-16-audit.md`](docs/audit/2026-11-16-audit.md).

**Verified.**
- CPU: 24 suites, **6474 assertions**, 0 failed (cyrius 6.7.18); every CI gate run locally
  (per-file lint, `--strict-deferrals`, `fmt --check`, vet, the sizing / write-length / fuzz
  checks, distlib idempotency, `example-link`, the raw-include test, the security scan).
- AMD Cezanne (RADV, wgpu-native v29.0.1.1): `make test-gpu` 72 PASS / 0 FAIL (incl. the new
  `launcher_slots_e2e` 14, `error_channel_e2e` 11, `render_tier_e2e` 17), the eight other wgpu gates,
  `test-native-all` (71 passed, 0 failed, 2 skipped for DRM master, 0 known-fail) and
  `native_render_tier_e2e`.
- NVIDIA TU116 (`chew`, NVK + nouveau): `make test-gpu` on NVK 72 PASS / 0 FAIL, the eight other
  wgpu gates, the 11 masterless NVIDIA gates, `nvidia_multibind_e2e` 6/6, `nvidia_render_tier_e2e` 4/4.
- ranga's six GPU suites (319 assertions) pass against the 4.3.0 bundle (the consumer check; rasa,
  kiran and aethersafta are not checked out on the dev box, bijli does not use mabda).
- soorat's probes against this checkout's bundle (`soorat/scripts/probes/gpu/`, built with
  `MABDA_DIST`): **P6/MB1** builds all 11 of soorat's render pipelines from its own WGSL with its
  real layouts in one process (sprite, line, pbr, pbr_skinned, the depth-only shadow pass, ssao,
  bloom's `fs_threshold` / `fs_blur_h` / `fs_blur_v`, postprocess's `fs_main` / `fs_no_bloom`);
  its error cases return instead of aborting; and soorat's `sprite.wgsl` draws a frame that reads
  back exactly. **P8** runs 100,000 frames with RSS flat at 96.6 MB (4.2.0: 96.2 → 260.3 MB) and
  0 B of heap growth per frame, in 27.2 s (4.2.0: 46.9 s).
- Not run: the 2 KMS gates that need DRM master (as at every release); the Wayland surface shims
  (slots 78/79) are compile-checked only until MB5 brings a Wayland client.

### Added — the render tier (MB1)

- **An error channel** (`src/error_scope.cyr`, `src/error.cyr`). `gpu_error_scope_push` /
  `gpu_error_scope_pop` (nested; the pop returns the first error raised inside, including one
  mabda caught itself in a creation call), `gpu_error_take` (errors nothing scoped, with a
  count), `gpu_last_error` / `gpu_last_error_message` / `gpu_error_count` / `gpu_error_clear` (the
  message accessor is not `gpu_error_message`: ranga defines a one-argument function of that name,
  and the consumer check caught the fold collision; `fold_namespace.tcyr` pins it), and
  `GPU_ERR_VALIDATION` (24) / `GPU_ERR_OUT_OF_MEMORY` (25). Shader modules, render pipelines,
  bind group layouts, pipeline layouts, bind groups and sampler objects are created inside their
  own Validation scope: a rejected one returns 0 and records wgpu's reason (a shader also sets
  `gpu_last_shader_error()` to `SHMOD_ERR_VALIDATION`, 121). An encoding error (a draw missing
  its bind group, a bad copy) is caught at `finish`: `gpu_render_pass_end` returns
  `GPU_ERR_VALIDATION` and drops that frame, not the process. On the native backends every call
  already returns its error, so scopes balance and catch nothing.
- **Public names for the constants public calls take** (`src/gpu_types.cyr`):
  `GPU_BUFFER_USAGE_*`, `GPU_STAGE_*`, `GPU_INDEX_UINT16/32`, `GPU_VERTEX_*` (30 formats incl.
  `UINT32X4`) with `gpu_vertex_format_size`, `GPU_STEP_*`, `GPU_TOPOLOGY_*`, `GPU_CULL_*`,
  `GPU_FRONT_*`, `GPU_BLEND_FACTOR_*` / `GPU_BLEND_OP_*` / `GPU_BLEND_NONE|ALPHA|PREMULTIPLIED|ADDITIVE`,
  `GPU_WRITE_*`, `GPU_COMPARE_*`, `GPU_FILTER_*`, `GPU_ADDRESS_*`, the `GPU_SAMPLER_FILTER_*` /
  `GPU_SAMPLER_ADDR_*` names for `gpu_sampler_create`, and the binding kinds, sample types, view
  dimensions and sampler binding types. Values are webgpu.h v29's, pinned by test.
- **Render formats** (`src/texture_format.cyr`): `MABDA_TEXFMT_RGBA8_SRGB`, `BGRA8`,
  `BGRA8_SRGB`, `RGBA16F`, `DEPTH32F` (ids 12–16), for pipeline colour targets and depth state,
  with `mabda_texfmt_is_depth` / `_is_color_target` / `_is_render_format` /
  `_texture_ready`. Creating a **texture** in them is MB2 (Depth32F) and MB3 (the rest):
  `gpu_texture_create_*` refuses them until then.
- **Bind group layouts, bind groups, sampler objects** (`src/gpu_bind.cyr`):
  `gpu_bind_group_layout_new` + `gpu_bgl_uniform` (with dynamic offsets) / `gpu_bgl_storage`
  (read-only or read-write) / `gpu_bgl_texture` (float, unfilterable, depth, sint, uint x 2D,
  2D-array, cube, cube-array, 3D, multisampled) / `gpu_bgl_sampler` (filtering, non-filtering,
  comparison), `gpu_bind_group_layout_create`; `gpu_bind_group_new` + `gpu_bg_buffer` /
  `gpu_bg_texture` / `gpu_bg_sampler`, `gpu_bind_group_create`; `gpu_sampler_object_create(ctx,
  filter, address, compare)` — comparison samplers included (`GPU_COMPARE_LESS_EQUAL` for shadow
  maps).
- **The render pipeline descriptor** (`src/gpu_pipeline.cyr`): `gpu_pipeline_desc_new(vs,
  "vs_main")`, `_fragment` (optional: a depth-only pass omits it), `_vertex_buffer` +
  `_vertex_attribute`, `_vertex_preset` (`GPU_VERTEX_LAYOUT_2D` / `3D` / `SKINNED_3D` / `LINE`,
  field for field Rust mabda 1.0 and soorat's `LineVertex`), `_primitive`, `_target` (+
  `_target_blend` for a custom blend), `_bind_group_layout` (up to 4 groups; none = automatic
  layout), `_depth` + `_depth_bias`, `_multisample`, `_label`; `gpu_render_pipeline_create_desc`.
- **Draw-time calls** (`src/gpu_draw.cyr`): `gpu_render_pass_set_pipeline`,
  `_set_vertex_buffer`, `_set_index_buffer` (u16 / u32), `_set_bind_group` (dynamic offsets,
  256-aligned), `_draw_vertices`, `_draw_indexed` (incl. negative `base_vertex`),
  `_set_viewport` (f64 in, f32 at the GPU), `_set_scissor`, `_set_blend_constant`. They allocate
  nothing.
- **The native backends' share** (`src/backend_native_rtier.cyr`): on native AMD and NVIDIA the
  descriptor serves the native render path's shape (no vertex buffers or groups, one RGBA8 target
  without blending, no depth), and `set_pipeline` + `draw_vertices` map to the existing draw.
  Everything else returns `GPU_ERR_NOT_IMPLEMENTED` with the reason recorded (it needs a  #skip-lint
  render-capable native shader path: soorat's ledger L7, `docs/development/roadmap.md`).
- **The launcher revision** (`deps/wgpu_main.c`, 67 → 81 slots), wrapped in `src/wgpu_ffi.cyr`:
  `SetVertexBuffer` (67), `SetIndexBuffer` (68), `DrawIndexed` (69), `SetViewport` (70, a shim:
  six floats), `SetScissorRect` (71), `SetBlendConstant` (72), `PushErrorScope` (73),
  `PopErrorScope` (74, a shim), the launcher's uncaptured-error record (75), `CommandBufferRelease`
  (76), `CopyTextureToTexture` (77, for MB3), `InstanceCreateSurface` from a Wayland
  `wl_display` / `wl_surface` (78, a shim, for MB5), `SurfaceGetCapabilities` (79, a shim, for
  MB5), and every debug group / marker operation (80, a shim — `src/debug.cyr`'s nine functions
  were no-op stubs and now work; `rg_execute`'s per-node groups show in GPU profilers). The device
  is created with an uncaptured-error callback that records instead of aborting. The launcher
  reports its slot count through `mabda_wgpu_launcher_slots` (a weak symbol, so it links against
  older mabda); against a launcher that never reports, mabda assumes the old 67 slots and every
  newer call returns `GPU_ERR_FFI_SYMBOL` instead of jumping through memory past the table. The
  table aborts at start-up if `FN_COUNT` and its entries disagree.

### Added — repairs and the rest

- **`gpu_copy_bytes(dst, src, n)`** (`src/buffer.cyr`): 32 bytes per iteration when the pointers
  share alignment, 7.9x the stdlib byte-loop `memcpy` on 128 KB (26 µs vs 208 µs) and 7.5x on a
  1080p frame (1.72 ms vs 12.9 ms). Every mabda bulk copy uses it.
- **`gpu_buffer_map(ctx, buf)`**: the CPU address of a native AMD / NVIDIA buffer (mapped GTT
  BOs) to write or read in place, with no copy; 0 on wgpu, with the reason. Backend slot 480.
- **NVIDIA multi-binding dispatch**: `native_nv_shmod_set_bindings(shmod, n)`; a module declaring
  N bindings takes AMD's count-prefixed binding array, pointer i at `c[0x0][0x160 + 8i]`, and a
  count other than N is refused. The single-pair form is unchanged. Proven on the TU116 with
  `add_one2`, a new two-pointer SM75 kernel captured with `nvcc` (`src/backend_nvidia_sass.cyr`).
- **Profiler pass timings** (`src/profiler.cyr`, soorat's L24, parity with Rust mabda 1.0's
  `FrameProfiler`): `profiler_record_pass`, `_pass_count`, `_pass`, `_total_pass_time_ms`,
  `pass_timing_*`, cleared by `begin_frame` and `reset`; `profile_end_record` (1.0's
  `ProfileScope`); `profiler_frame_history`, `profiler_export_json`,
  `profiler_export_history_csv`. Recording reuses one buffer: steady state allocates nothing.
- **Tests and benches.** New suites `launcher.tcyr`, `errors.tcyr`, `render_tier.tcyr`; new HW
  programs `launcher_slots_e2e`, `error_channel_e2e`, `render_tier_e2e`, `native_render_tier_e2e`,
  `nvidia_render_tier_e2e`, `nvidia_multibind_e2e` (each with a `make test-*` target; the first
  three are in `test-gpu`). New CPU benches: the copies, a pipeline-descriptor fill (6.4 µs), a
  6-entry layout fill (0.5 µs), a profiled frame with 8 passes, and a public `set_bind_group` +
  `draw_indexed` dispatch (49 ns of mabda on top of the wgpu call).

### Fixed

- **The render loop leaked ~1.6 KB a frame** (L17, `docs/development/issues/archived/2026-11-15-wgpu-render-loop-leaks-command-buffers-and-pass-records.md`).
  Submitted command buffers were never released: the submit shim now releases them. And
  `gpu_render_pass_begin` bump-allocated 432 B per call and a textured draw 224 B: the pass record,
  attachment and descriptors now live in a per-context scratch block, and the textured draw's
  sampler is created once per sampler setting and cached. soorat's P8: flat RSS over 100,000 frames.
- **Submitting an invalid command buffer aborted the process** even with an error callback
  (wgpu-native treats it as fatal). The finish shim scopes its own call and returns NULL for an
  invalid buffer; the submit shim skips NULL.
- **NVIDIA ran SPIR-V as machine code** (`docs/development/issues/archived/2026-11-02-nvidia-shader-module-create-ignores-source-kind.md`,
  High): the source kind was never read, and the first dispatch faulted the GPU and killed the
  channel. Non-SASS modules are now refused with `SHMOD_ERR_SRC_KIND`, as on AMD.
- **NVIDIA read `gpu_compute_dispatch`'s binding array as a single buffer**
  (`…/archived/2026-11-02-compute-dispatch-bindings-differ-amd-nvidia.md`): see the binding array
  above.
- **The native buffer copies were byte loops**, ~30 ms of a 1080p round trip
  (`…/archived/2026-11-02-native-buffer-copies-are-byte-loops.md`): `gpu_copy_bytes` and
  `gpu_buffer_map`, above. The stdlib `memcpy` itself is cyrius's to fix (its issue stays open).
- **`profiler_end_frame` without `profiler_begin_frame` timed from clock zero** (or from a stale
  start) and **`profiler_best_frame_ms` returned 0 on an empty history** (L24): now 0.0 ms (the frame
  still counted) and `f64::MAX`, as Rust mabda 1.0.
- **Legacy descriptor builders used pre-v29 layouts** (audit MED-1, MED-2): `WGPUVertexAttribute`
  is 32 bytes in v29 with the format at +8, and `WGPU_VERTEX_FORMAT_FLOAT32X2/X3/X4` are
  0x1D–0x1F (they were 21–23, which v29 numbers as other formats); `bglb_texture_2d` /
  `bglb_sampler` / `bglb_comparison_sampler` wrote their sample and sampler types into the
  sub-structs' `nextInChain` pointers with pre-v29 values.
- **`gpu_texture_read` on wgpu** copied with a tight row pitch, which wgpu rejects for any width
  that is not a multiple of 64 texels (a 4x4 texture aborted the process); rows are now staged at
  256-byte pitch and un-padded. The read also leaked its command encoder and bump-allocated its
  copy arguments.
- **`gpu_buffer_write` on wgpu returned 0 for writes WebGPU rejects** (audit LOW-1): misaligned,
  out-of-range or null writes now return `GPU_ERR_BUFFER`.
- **`WGPU_TEXTURE_ASPECT_ALL` was 0**, which is `Undefined` in v29 (wgpu resolved it to All). It
  is now 1, beside `_UNDEFINED`, `_STENCIL_ONLY`, `_DEPTH_ONLY` (MB2's depth views).
- **The launcher-linked programs compiled with the `current` toolchain, not the pin** (toolchain
  cheat sheet E4, found on the NVIDIA test host): the Makefile now derives `CYCC` from the
  `cyrius.cyml` pin, and the object rule writes through a temp file so a failed compile leaves no
  0-byte object for the next `make` to trust.

### Changed

- **cyrius 6.7.5 → 6.7.18** (`cyrius.cyml`), the version soorat and mabda's other consumers
  pin (L12). 0 warnings on the move.
- **`[deps.chitra]` and `[deps.samvada]` are `optional = true`** (L12,
  `docs/development/issues/archived/2026-11-15-cyrius-pin-and-production-only-deps.md`). cyrius
  reads `[features]` from the root manifest only, so a consumer resolves them only when it names
  them (`cyrius deps --features chitra`); mabda's own `default = ["png", "jpeg", "logind"]` keeps
  its tree resolving both. `src/lib.cyr` includes them only under the defines that call them, so
  `cyrius deps --no-default-features` builds.
- **`GPU_CONTEXT_SIZE` 184 → 208** (+184 error-scope depth, +192 the per-depth pending table,
  +200 the render-state scratch); **`BACKEND_SIZE` 328 → 488** (the error block 328–352, the
  render-tier block 352–480, `buffer_map` 480).
- **`MABDA_TEXFMT_COUNT` 12 → 17**, and `mabda_texfmt_is_compressed` is an explicit BC1..ASTC_8X8
  range (it was "any id above RGBA8").
- **`gpu_render_pass_end` returns a `GPU_ERR_*`** when the frame's command buffer was refused (it
  returned 0 always).
- **NVIDIA:** `NV_SHMOD_STRUCT_SIZE` 40 → 48 (+40 `nbind`), `NV_PASS_STRUCT_SIZE` 24 → 32 (+24 the
  bound pipeline). Native AMD's pass record keeps the bound pipeline in its reserved +8 field.
- **The profiler struct** is 104 bytes (`PROFILER_SIZE`).

### Breaking

- **Consumers rebuild their copy of `deps/wgpu_main.c`.** The render-tier calls need the 81-slot
  launcher. **Migration:** replace the copy with this release's file and rebuild the object; a
  consumer that keeps the old one still runs, and every 4.3.0 call that needs a new slot returns
  `GPU_ERR_FFI_SYMBOL` (or 0 for a handle) instead of misbehaving. The new launcher also links
  against older mabda (the handshake is a weak symbol). This is the only launcher change the
  render tier needs: MB2–MB5's slots are already in it.
- **A validation error no longer aborts** the process. **Migration:** check return values — a
  shader module, pipeline, layout or group the API rejects is now 0, and `gpu_render_pass_end` can
  return `GPU_ERR_VALIDATION`; `gpu_last_error_message()` says why.
- **`vertex2d_attributes` / `vertex3d_attributes` / `instance_data_attributes`** return the v29
  layout (32 bytes per attribute: 96 / 128 / 160 bytes), and `WGPU_VERTEX_FORMAT_FLOAT32X2/X3/X4`
  changed value. **Migration:** read attributes at the v29 offsets, or build layouts with the
  pipeline descriptor (`gpu_pipeline_desc_vertex_preset`).
- **Stack buffers sized by literal** for a `GpuContext` or a `Backend` must grow (208 / 488). The
  in-tree tests moved to `ctx[208]` and `be[1024]`.
- **`profiler_best_frame_ms`** on an empty history is `f64::MAX`'s bits, and **`profiler_end_frame`**
  without a begun frame returns 0.0.

### Metrics

- 24 CPU suites (21 at 4.2.0), **6474** assertions (5726). 64 `src/` modules (57): `gpu_types`,
  `error_scope`, `backend_wgpu_rtier`, `gpu_bind`, `gpu_pipeline`, `gpu_draw`,
  `backend_native_rtier`. `dist/mabda.cyr` 1,511,389 B (1,370,812). Launcher: 81 slots (67).

### Next

- **MB2** (depth): Depth32F render targets and textures, depth attachments with load / clear,
  depth views (`WGPU_TEXTURE_ASPECT_DEPTH_ONLY`) — the pipeline-side depth state and comparison
  samplers are already here. Then MB3 (formats, MSAA, mips, copies, readback), MB4 (wgpu compute
  on the public tier), MB5 (Wayland surfaces), N9 (SPIR-V → SASS), and the texture encoder:
  `docs/development/roadmap.md`.

## [4.2.0] — 2026-10-08

**cyrius 6.7.5, and the eleven `F64_*` colour constants are f64 `const`s.** Until now they
were `var`s that read 0 until `color_init()` set them at run time, and nothing in `src/`
calls `color_init()`. A consumer that skipped it got zeros wherever mabda read them: an
all-zero identity instance matrix, a white of (0, 0, 0, 0), a clamped colour scaled by 0.
Constants have no init order, so that cannot happen now. The kind of eleven public names
changes, hence a minor. This is the cyrius W2 stdlib wave: cyrius 6.7.6 re-folds
`lib/mabda.cyr` from this release's `dist/mabda.cyr`.

**Verified:** 21 CPU suites, **5726 assertions**, 0 failed on x86_64 (cyrius 6.7.5).
`cyrius distlib` regenerates the bundle, and `make lint-deferrals` reports 189 files clean.
`make example-link` and the raw-include test pass. The full CI ran in an isolated clean
copy. Not run: the GPU hardware gates.

### Breaking

- **`F64_0`, `F64_1`, `F64_255`, `MABDA_F64_HALF`, `MABDA_F64_TWO`, `F64_LUM_R/G/B` and
  `F64_CB_R/G/B` are f64 `const`s** (`src/color.cyr`), not `var`s. Each value is bit-identical
  to what `color_init()` computed. A const cannot be assigned or have its address taken, and
  a `const` beside a same-name `var` is a compile error.
  **Migration:** none for a consumer that only reads them. A consumer that assigned one,
  took `&F64_x`, or declares its own `var` of one of these names must stop. A survey of
  `~/Repos` found no mabda consumer that does: shravan, phylax and tarang declare their own
  `var F64_255`, but none of them depends on mabda. Comparing an integer with one of them
  (`color_r(c) == F64_1`) now warns `comparison mixes f64 and integer operands`; use
  `f64_eq`. **`color_init()` stays and does nothing.** Calling it is optional, so existing
  callers compile.

### Fixed

- **The colour constants held 0 without `color_init()`** (S1, above). The readers were
  `texture_from_color` (`_clamp_unit`, `F64_255`), `profiler_with_alpha_and_history` (the
  alpha clamp), `profiler_end_frame` and `instance_data_identity`.
  `tests/tcyr/color_const.tcyr` never calls `color_init()`. It checks each constant against
  the bits `color_init()` used to compute, and checks those readers. Against the 4.1.7
  `color.cyr`, 19 of its 24 rows fail.
- **`_sk_info_cstr` renamed `_mabda_sk_info_cstr`** (M9). It sat in sakshi's `_sk_` prefix.
  Folded together, a sakshi helper of that name would have replaced mabda's, or mabda's
  sakshi's: "duplicate fn, last definition wins". This is the same fix 4.1.6 made for
  `_sk_emit_err`. `tests/tcyr/fold_namespace.tcyr` defines a `_sk_info_cstr` stand-in and
  checks that `gpu_context_release` still logs through mabda's helper. Against 4.1.7, cycc
  warns `duplicate fn '_sk_info_cstr'` and 2 of the 3 rows fail. Internal; no API change.

### Changed

- **Toolchain `6.6.18` → `6.7.5`.** This covers `cyrius.cyml`, the example consumer,
  `docs/stdlib-integration.md`, the README / CONTRIBUTING floors, the guide headers, and the
  example and doc `tag =` lines. `cyrius.lock` was relocked: 46 → 46 stdlib files, 21 changed,
  and two fresh resolves write the same lock. The bundle uses `const`, so it now needs
  cyrius ≥ 6.7.2.
- **`WGPU_COMPARE_LESS` is declared once**, in `src/sampler.cyr` with the rest of
  `WGPUCompareFunction` (M8). `src/depth.cyr` declared a second `var WGPU_COMPARE_LESS = 2`.
  cyrius warns only on conflicting values, so nothing reported it, but the duplicate would
  have blocked any const sweep. `graphics.tcyr`'s depth-stencil row also checks the literal
  webgpu.h value (2) now.
- **CI and `make lint-deferrals` call `cyrius lint --strict-deferrals`** (M4). They no
  longer locate the pinned `cyrlint` binary by path. The wrapper forwards the flag in either
  position since cyrius 6.6.5. On 6.7.5 it exits 2 on an untracked deferral, and the make
  target fails with a "For now" probe in `LINT_FILES`.
- **Docs:** the `usage.md` / README / `stdlib-integration.md` snippets drop the
  `color_init()` call. `usage.md`'s colour example used `F64_HALF`, a name mabda dropped in
  3.4.1; it now uses `MABDA_F64_HALF`. The toolchain cheat sheet is re-checked against 6.7.5
  (M7): A3, A4, B3, D3 and E3 are resolved upstream in 6.6.5; C4 and E2 are updated; C2
  notes that a const has no init order. The roadmap drops the 6.6.5 and 6.6.6 pin-move lists,
  every item of which is done (M2), and the "upstream cyrius issues" bullet (M3).

### Removed

- **`scripts/check-ffi-call-alignment.py` and `scripts/check-split-deferrals.py`** (M5).
  Both guarded cyrius 6.6.4 defects that 6.6.5 fixed, and neither was wired into CI or the
  Makefile. On 6.7.5 the alignment script's own self-test reported "no fixture row is
  misaligned". cyrlint now flags a deferral phrase split across two comment lines.
  `compute.tcyr`'s `test_ping_pong_new_ffi_calls_stack_aligned` stays.
- **Nine resolved issue files moved to `docs/development/issues/archived/`** (M1), each with
  a "— RESOLVED" title, a status line and an index row. Five were fixed in mabda (4.1.0,
  4.1.3). Four mirrored cyrius 6.6.4 defects, each fixed in 6.6.5 and re-checked on 6.7.5:
  the nested-call alignment, the dep-cache tamper check (the filed reproduction now passes),
  the lint wrapper, and the bench mean floor. Every path that named the old location points
  at `archived/`. The open issue directory is empty.

### Metrics

- CPU assertions: 5698 → **5726** (+24 `color_const.tcyr`, +3 `fold_namespace.tcyr`,
  +1 `graphics.tcyr`). 19 → 21 suites.
- `dist/mabda.cyr`: 28,655 → 28,643 lines, 1,370,476 → 1,370,812 bytes. `dist/mabda.deps`
  is unchanged (12 leaves).
- `distlib` still warns `sys_recvmsg (x86_64-windows)` from samvada's bundle, as at 4.1.7.

### Next

- cyrius 6.7.6 re-folds `lib/mabda.cyr` from this release's `dist/mabda.cyr`. Tag 4.2.0
  before the cyrius release that carries the fold.
- Roadmapped, each its own minor: S2 (about 1,570 integer constants as `const`), S3 (`bool`
  predicates), S4 (if-expressions) and S7 (a `trait Backend` after cyrius's checked `dyn`).
  Also roadmapped: M6 (retire `programs/benchmarks.cyr`'s clock windowing), M10 (samvada
  `sys_recvmsg`) and M11 (cyrfmt's 1028 KB cap). See the roadmap backlog.

## [4.1.7] — 2026-10-06

**cyrius 6.6.18, and `dist/` regenerated by its `distlib`.** The 6.6.18 `distlib` writes
`dist/mabda.deps` as exactly the stdlib leaves its compile-verify fixpoint proves the bundle
needs, on six targets. Before, the sidecar was the union of `[deps].stdlib` and the include scan.
`dist/mabda.cyr` now opens with a compile-verified `# Requires` include block, one
`include "lib/<leaf>.cyr"` per sidecar leaf, so `include "dist/mabda.cyr"` compiles with nothing
else in scope. No `src/` change and no public-API change.

**Verified:** 19 CPU suites, **5698 assertions**, 0 failed on x86_64 (cyrius 6.6.18).
`cyrius distlib --check` reports the bundle current. `make example-link` compiles the example
consumer and links it against wgpu-native. The new raw-include test fails to compile against
the 4.1.6 bundle (29 undefined names, the first `MAP_SHARED`) and passes against this one. Not run:
the GPU hardware gates.

### Changed

- **Toolchain `6.6.6` → `6.6.18`** (`cyrius.cyml`, the example consumer, `docs/stdlib-integration.md`,
  README/CONTRIBUTING floors, guide headers). `cyrius deps` re-resolved `cyrius.lock`: the stdlib
  hashes move to the 6.6.18 snapshot and `lib/poison.cyr` joins the vendored set.
- **`dist/mabda.deps`: 18 leaves → 12.**
  Before: `string fmt alloc vec str io args hashmap syscalls chrono tagged fnptr mmap dynlib
  sakshi thread thread_local sankoch`.
  After: `syscalls mmap alloc string fnptr sakshi result chrono vec fmt hashmap io`.
  Dropped: **`str`, `args`, `tagged`, `dynlib`, `thread`, `thread_local`, `sankoch`**. The default
  (flag-off) bundle uses none of them. `thread` and `sankoch` are chitra's leaves, needed only
  under `-D MABDA_PNG` / `-D MABDA_JPEG`. Added: **`result`**, which the bundle calls (`Ok`, `Err`,
  `is_ok`, `is_err_result`) and which the old sidecar reached only through another leaf.
  `[deps].stdlib` is unchanged and still feeds mabda's own builds.
- **`dist/mabda.cyr` carries a `# Requires` block**: 12 includes, matching the sidecar.
  `include "dist/mabda.cyr"` alone compiles. A `cyrius deps` consumer sees no difference:
  include-once is keyed on the literal path, and those are the same lines auto-prepend writes.
- **Example consumer: `"thread_local"` added to its `[deps].stdlib`.** `src/main.cyr` includes
  `lib/thread_local.cyr` because the C launcher calls `thread_local_use_foreign_tls()`. Until
  now the file reached the example's `lib/` only through `dist/mabda.deps`. With the regenerated
  sidecar, `make example-link` failed with `main.cyr includes lib/thread_local.cyr, but no
  declared dep provides it`. `docs/stdlib-integration.md`'s manifest block adds the same leaf.
  Its prose, the example's README and the manifest comments no longer claim that the sidecar
  supplies `thread` / `sankoch` / `thread_local`.
  **Migration:** a consumer that includes `lib/thread_local.cyr` (every wgpu-launcher consumer)
  declares `"thread_local"`. A PNG/JPEG consumer declares `"thread"` + `"sankoch"`, as
  `CLAUDE.md` and the integration guide already said. A consumer that leaned on the old sidecar
  for `str` / `args` / `tagged` / `dynlib` declares those too. The canonical list in
  `docs/stdlib-integration.md` already declares them.

### Added

- **`tests/tcyr/mabda_raw_include.tcyr`.** Includes only `dist/mabda.cyr` + `lib/assert.cyr` and
  round-trips `gpu_err_new` / `gpu_err_code` / `gpu_err_detail` / `gpu_err_name`. `cyrius test`
  prepends the manifest's `[deps].stdlib`, so under the suite loop the file would pass even
  against a bundle that cannot stand alone. **`make test-raw-include`** (a prerequisite of
  `make test`, and its own CI step) therefore also builds it `cyrius build --no-deps` and runs
  it.

### Metrics

- `dist/mabda.cyr`: 28,641 → 28,655 lines, 1,370,124 → 1,370,476 bytes (the 14-line requires
  block; the version line also changes).
- `distlib` warns that one name is still undefined after convergence: `sys_recvmsg` on
  x86_64-windows. It comes from samvada's bundle, a named dep that the verify compiles in, and
  the stdlib has no Windows `sys_recvmsg`. mabda calls samvada only under `-D MABDA_LOGIND`, a
  Linux logind path. The warning does not change the exit status, and mabda's code is not
  involved.

### Next

- cyrius re-folds `lib/mabda.cyr` from this release's `dist/mabda.cyr`. Tag 4.1.7 before the
  cyrius release that carries the fold.

## [4.1.6] — 2026-09-30

**Two global-namespace collisions with other cyrius folds.** Cyrius has one global namespace,
and cyrius folds mabda, vani and yukti into its stdlib, so a consumer can have all three in
scope. Two of mabda's names were also defined by those libraries, and in both cases the last
definition silently won program-wide. Both are renamed to mabda-scoped names.

**Verified:** 18 CPU suites, **5695 assertions**, 0 failed on x86_64 (cyrius 6.6.6). With cyrius
6.6.12's folds of yukti 2.3.14, this mabda and vani 1.2.8 compiled together, `cycc` reports no
duplicate-fn or conflicting-symbol warning; with 4.1.5 it reported both collisions below.
`dist/mabda.cyr` regenerates byte-identically.

### Fixed

- **`PCI_VENDOR_AMD` renamed `WGPU_VENDOR_ID_AMD` (0x1002).** yukti's `PciVendor` enum defines
  `PCI_VENDOR_AMD = 0x1022`, the PCI-SIG AMD id, while mabda's var held 0x1002, the AMD/ATI GPU
  id that `WGPUAdapterInfo.vendorID` reports. With both in scope cycc warned `duplicate symbol
  'PCI_VENDOR_AMD' redefined with conflicting value (last definition wins)` and whichever library
  was included first compared against the other's value: with yukti last, mabda's AMD-wgpu
  deprecation guard (`_wgpu_vendor_wgpu_deprecated`) no longer recognised an AMD adapter; with
  mabda last, yukti's PCI vendor match failed for AMD devices. The new name follows the
  `NV_PCI_VENDOR_NVIDIA` precedent in `src/backend_nvidia_nouveau.cyr`. yukti keeps its name and
  value.
  **Migration:** a consumer that referenced mabda's `PCI_VENDOR_AMD` by name uses
  `WGPU_VENDOR_ID_AMD`. A survey of `~/Repos` found no such consumer (ai-hwaccel defines its own
  0x1002 constant).
- **`_sk_emit_err` renamed `_mabda_sk_emit_err`.** vani defines a helper of the same name, so
  with both folds in scope `cycc` warned `duplicate fn '_sk_emit_err' (last definition wins)`
  and one library's errors went through the other's helper: mabda's GPU errors named through
  `vani_err_name` and gated on vani's observability flag, or vani's through mabda's. vani 1.2.8
  renames its side to `_vani_sk_emit_err`. The helper is internal; no public API changes.

### Changed

- `tests/tcyr/backend.tcyr`: the AMD-wgpu deprecation rows use `WGPU_VENDOR_ID_AMD`; the
  `wgpu_ffi.cyr` comment names it. Doc tag references move to 4.1.6. Toolchain pin unchanged
  (`6.6.6`).

### Next

- cyrius re-folds `lib/mabda.cyr` from this release's `dist/mabda.cyr`. Tag 4.1.6 before the
  cyrius release that carries the fold.

## [4.1.5] — 2026-09-27

**cyrius 6.6.6, and mabda builds for agnos on its own.** Through 4.1.4 the bundle issued
`syscall(SYS_IOCTL, …)` at 46 sites, and agnos defines no `SYS_IOCTL`. The agnos build compiled
only when yukti ≤ 2.3.11 was also in scope, because yukti declared a fake `SYS_IOCTL = 9001`. On
agnos, every mabda ioctl would therefore have issued agnos syscall 9001. yukti 2.3.12 drops that
constant, so cyrius 6.6.7 cannot fold it until mabda stops depending on it. The profiler's clock
also moves off a raw x86 syscall number.

**Verified:** 18 CPU suites, **5695 assertions**, 0 failed on x86_64. All 18 suites also pass on
aarch64 under qemu-aarch64 (`cyrius test --aarch64`); the first such run found the test overrun
under Fixed. CI's lint, strict-deferrals, fmt, vet, sizing gates, fuzz and `make example-link` are
clean on the 6.6.6 toolchain. `dist/mabda.cyr` regenerates byte-identically. The bundle compiles
with only its `dist/mabda.deps` leaves in scope (no yukti, no samvada) for x86_64 Linux, agnos,
aarch64 Linux, PE, x86_64 Mach-O and arm64 Mach-O. Under 4.1.4, the same agnos probe fails with
46 `undefined variable 'SYS_IOCTL'` errors. In the probe, `_mabda_ioctl(-1, …)` returns -EBADF on
x86_64 and on aarch64 (qemu), and -ENOSYS on PE (wine). `profiler_frame_cycle` benches the same as
4.1.4 on the same toolchain (2.80 µs vs 2.79 µs min). Not run: the GPU hardware gates. The
hardware paths are unchanged on Linux: `_mabda_ioctl` issues the same `syscall(SYS_IOCTL, …)`.

### Fixed

- **agnos: every ioctl goes through one private fail-closed bridge.** `_mabda_ioctl(fd, request,
  argp)` in `src/backend_native_amdgpu.cyr` returns -ENOSYS (-38) under `CYRIUS_TARGET_AGNOS`.
  On every other target it issues the peer's native `SYS_IOCTL`: x86_64 16, aarch64 29, Mach-O
  29, and PE, which declines it with -38. The 46 call sites in `backend_native_amdgpu`,
  `backend_native`, `backend_native_kms` and `backend_nvidia_nouveau` all use it, and no
  `SYS_IOCTL` reference is left in `src/` outside the bridge. Callers already treat a negative
  rc as failure, so an agnos native-backend call now fails as "no device" instead of issuing an
  unrelated syscall. This follows yukti's `_yk_ioctl`. It needs no yukti and no new cyrius
  surface, so it builds on the released 6.6.6.
- **Profiler clock: `clock_now_ns()` instead of a raw `syscall(228, 1, …)`.** The raw number is
  `clock_gettime` only on x86_64 Linux. aarch64 depends on the compiler translating it, arm64
  Mach-O wants Darwin clock id 4 and returns the value, PE has no such syscall, and agnos has no
  228. lib/chrono.cyr's monotonic clock handles each target: the agnos uptime counter, Darwin
  id 4, and QueryPerformanceCounter on Windows. `_time_now_ns` is also the NVIDIA dispatch
  deadline clock, so that deadline uses the same source. The old helper zeroed its timespec so a
  failed call read 0 (audit MED-6). The stdlib's Linux arm does not zero it, but
  `CLOCK_MONOTONIC` with a valid buffer cannot fail on Linux.
- **`tests/tcyr/native.tcyr` crashed on aarch64 (SIGSEGV, pre-existing).** Two render-pass tests
  passed a 256-byte stack buffer to `native_pm4_build_render_pass_target`. That builder writes
  264 bytes, which the same tests assert. x86 absorbed the 8-byte overrun; on aarch64 it
  clobbered the saved frame. Both buffers are now 320 bytes. The crash reproduces on the 4.1.4
  tree under both cyrius 6.6.4 and 6.6.6. The stack-array sizing gate cannot see it, because the
  write happens inside the callee.

### Changed

- **Toolchain `6.6.4` → `6.6.6`** (`cyrius.cyml`, the example consumer, `docs/stdlib-integration.md`,
  README/CONTRIBUTING floors, guide headers). `cyrius.lock` re-resolved: the stdlib hashes move
  to 6.6.6, `lib/chrono.cyr` is new, and the trailer reads `cyrius\t6.6.6`. samvada 1.0.1 and
  chitra 1.0.3 are unchanged.
- **New stdlib dependency: `chrono`.** It is in `[deps] stdlib`, in `src/lib.cyr`, and in
  `dist/mabda.deps`, which cyrius regenerates (18 leaves, was 17). A consumer that builds through
  `cyrius build` gets it automatically; this was checked against a README-quick-start consumer
  that declares no `chrono`. A consumer that compiles the bundle directly with `cycc`, like
  `examples/stdlib-consumer`'s object-mode recipe, must add `include "lib/chrono.cyr"`. The
  example, its README and `docs/stdlib-integration.md` now do. There is no public-API change.
- **CI's strict-deferrals step is green under the 6.6.6 `cyrlint`.** Since 6.6.5, `cyrlint`
  ignores case and reads a whole comment paragraph, so six existing notes were flagged: `debug.cyr`,
  `gfx9_abi.cyr`, `vertex.cyr`, `wgpu_ffi.cyr`, `programs/nvidia_compute_store.cyr` and
  `tests/tcyr/native.tcyr`. Each now has a tracking pointer on the flagged line, and no note was
  reworded to hide it. `nvidia_compute_store.cyr` also pointed at a capture-notes path that had
  moved to `docs/archive/development/`; both references are corrected.

### Next

- **Vertex attribute records vs wgpu-native v29 (unverified on HW, not changed here).**
  `_vertex_attr` writes 24-byte `WGPUVertexAttribute` records {format +0, offset +8,
  shaderLocation +16}. The pinned v29 `webgpu.h` (`deps/wgpu-native/include/webgpu/webgpu.h`)
  declares the struct with a leading `nextInChain`: {nextInChain +0, format +8, offset +16,
  shaderLocation +24}, 32 bytes. `WGPUVertexBufferLayout` also leads with `nextInChain`.
  `vertex2d_attributes`, `vertex3d_attributes` and the instancing attributes are public, so this
  needs a wgpu hardware run before any layout change. `src/vertex.cyr:121` points here.
- The native backend still reads `CLOCK_MONOTONIC` through a raw `syscall(228, 1, …)` for its
  syncobj deadlines, at 7 sites in `backend_native` and `backend_native_amdgpu`. The clock is
  not the reason they stay raw. On Linux `clock_now_ns` reads the same `CLOCK_MONOTONIC`
  (lib/chrono.cyr's Linux arm is `syscall(228, CLOCK_MONOTONIC, &ts)`), and this release already
  moved the NVIDIA dispatch deadline onto it. The reason is that each of the seven checks the
  clock read for failure and returns an error (`_native_mono_ns` returns -1; one submit path also
  destroys its syncobj first), and `clock_now_ns` cannot report a failure. All seven are in
  native-backend paths that work on a DRM context (`_native_mono_ns` and six
  dispatch/wait/submit functions). Moving them needs a stdlib clock that reports failure, or a
  decision to drop the check; that is a separate change. The raw `nanosleep` (`syscall(35)`) in
  `backend_native_amdgpu` is also still a raw x86_64 number.

## [4.1.4] — 2026-09-16

**The 4.1.3 P(-1) audit's findings, plus every item 4.1.3 left on the roadmap.** No toolchain or
dependency change (cyrius 6.6.4, samvada 1.0.1, chitra 1.0.3).

**Verified:** 18 CPU suites, **5689 assertions**, 0 failed; lint/fmt/strict-deferrals 0 on
every source file; every gate script clean; `dist/` idempotent. **AMD** (Cezanne):
`test-native-all` 71 passed / 0 failed / 0 known-fail (fresh-boot register state injected before
every draw gate), 12/12 wgpu gates, `bench-gpu` 13/13 rows, `make example-link` OK, no kernel GPU
messages. **NVIDIA** (GTX 1660 SUPER, nouveau + NVK): 11/11 native masterless gates with the new
job-status check, 12/12 wgpu gates, and `vk_memtrack/check_bench_memory.sh` 13/13 rows with zero
device-memory growth.

### Security

- **P(-1) audit, `docs/audit/2026-09-16-audit.md`** (run on the 4.1.3 tree): 0 CRITICAL / 0 HIGH /
  1 MEDIUM / 2 LOW, all fixed here. It covered the 4.1.0 SPIR-V compiler work, chitra 1.0.3,
  samvada 1.0.1, the 4.0.7 NVIDIA allocator and the 4.1.3 changes, plus a CVE sweep: no
  wgpu/naga CVEs, and the 2026 amdgpu and nouveau CVEs are kernel-side or in uAPIs mabda doesn't use.
- **MED-1:** an untrusted SPIR-V `<id>` indexed the MIR value table before its bound check, at
  three sites (a forward-branch `OpPhi` result, the f64 compare operand, `OpConvertFToS`). A
  crafted module crashed the host process. Now bounded first; a test SIGSEGVs on the old code.
- **LOW-1:** `native_compute_dispatch_cached*` (bundled, unprefixed) reject a stream larger than
  one IB slice and more bindings than their 32-entry BO list holds, before any staging.
- **LOW-2:** the image loaders (PNG/JPEG, KTX2, DDS; single, mipped and layered) released nothing
  when a load failed after its texture was created. All 25 of those returns now release it.

### Added

- **Native AMD VA reclaim.** Released texture, buffer, shader-module and render-target
  ranges go on a per-context free list, and a create of the same span in the same region reuses
  one before bumping the cursor. Before this the regions were bump-only: the 33rd 1920x1080 render
  target created in one context failed, and a churning consumer exhausted the 2 GiB texture region.
  `GpuContext` grows 176 → 184 bytes (`va_free` at +176). The error-path rollbacks know whether the
  last range came off the list, so they never rewind the cursor over a live range. A range only
  returns to the list after a successful unmap; a full list (128 entries) drops and counts.
  `native_rt_alloc_e2e` now churns 64 × 1920x1080 render targets and 300 × 1920x1080 sampleable
  textures and requires every create to succeed on the reused range: it passes on Cezanne, and
  against the 4.1.3 library it fails on the second render target.
- **NVIDIA job-error detection.** After a syncobj wait, the NVIDIA dispatch and draw paths export
  the syncobj as a sync_file and read its status. A job the driver finished with an error (nouveau
  sets `-ENODEV` on every pending fence of a killed channel) now returns `GPU_ERR_DEVICE_LOST`,
  matching the AMD reset check from 4.1.3.
- **`shader_cache_release(cache)`** releases every cached module and empties the cache.
- **`depth_texture_release(dt)`**; `depth_texture_new` now releases its texture when the view
  create fails, and rejects dimensions past 8192.
- **`programs/diagnostics/vk_memtrack/`**: the Vulkan layer that measured the 4.1.3 MSAA leak,
  with `check_bench_memory.sh`, which fails when a `bench-gpu` row grows device-local memory.

### Fixed

- **`gpu_texture_generate_mipmaps` leaked its downsample shader BO and VA on every call** (and on
  every error path). It is released now.
- **wgpu render-target create** applies the 8192 dimension cap the native paths use.
- **`gpu_texture_release`** returns 0 for a backend without a release slot instead of calling a
  null function pointer.
- **`bench-gpu`:** a create row that timed a 0-handle op now fails the run; the depth row releases
  through `depth_texture_release`; the compute row releases its pipeline and buffer when setup fails.
- **Launcher:** `deps/wgpu_main.c` is now `-Wextra` clean, and the Makefile builds it with
  `-Wall -Wextra -Werror`.
- **Tests:** every fake `GpuContext` buffer in the CPU suites moved to the new 184-byte size (the
  stack-array sizing gate flagged all 96 sites).

## [4.1.3] — 2026-09-16

**cyrius 6.6.4, a `cyrius.cyml` that is configuration again, and the defects that
re-verifying on AMD and NVIDIA hardware turned up.** The toolchain move itself needed no source
change. Running every hardware gate on both cards (the first HW run on any 6.6.x toolchain)
found a native AMD render bug that had been hidden since 4.1.0, a compute test that had never
worked, an MSAA texture leak, a hung-dispatch-reports-success gap, a cycc stack-alignment bug,
and a set of test and doc defects. All are fixed here, each with a test or gate that catches it.

**Verified:** 18 CPU suites, **5612 assertions**, 0 failed; every CI step, fuzz and the new gate
scripts clean. **NVIDIA** (GTX 1660 SUPER, nouveau + NVK): 11/11 native masterless gates,
12/12 wgpu gates (first NVK run), `bench-gpu` 13/13 rows. **AMD** (Cezanne): `test-native-all`
71 passed / 0 failed / 0 known-fail, run with fresh-boot register state injected before every
draw gate (the box had taken GPU resets that day); 12/12 wgpu gates; `bench-gpu` 13/13 rows;
no kernel GPU messages. A clean-boot rerun is the roadmap closeout item. The 5 NVIDIA and 2 AMD KMS/present gates need a console session with DRM master and
were not run.

### Changed

- **Toolchain `6.6.2` → `6.6.4`.** The move itself needed no source change, and that was measured:
  given the same `lib/`, the 6.6.2 and 6.6.4 `cycc` produce byte-identical output for all
  127 compile units (18 test suites, the bench, 3 fuzz harnesses, every program). The
  6.6.3 nested-`continue` fix cannot reach mabda: its one `continue`
  (`src/gfx9_regalloc.cyr`) sits in a single `while`. mabda uses no `#derive`, `#inline`,
  `public`/`private`, `impl` or method calls, no string literal over 269 B, and builds only
  x86_64, so the 6.6.4 visibility, 64 KB literal, cx and aarch64 fixes don't apply either.
- **`lib/` re-resolved** (`rm -rf lib && mkdir lib && cyrius deps`): 43 → 43 locked files,
  10 changed content: `dynlib`, `hashseed`, `io`, `sakshi`, `sankoch` and the five
  `syscalls_*` peers. For x86_64 Linux that is new constants only (`SYS_FLOCK`,
  `O_DIRECT` / `O_LARGEFILE` / `O_DIRECTORY` / `O_NOFOLLOW`, none clashing with mabda
  names), agnos/aarch64-only branches, version-comment refolds (sakshi 2.5.2,
  sankoch 2.7.15), and `_hm_seed_get`'s getrandom-failure fallback reading
  `clock_gettime` instead of `time` (same seed on x86_64). The lock body is now sorted
  (6.6.3) and ends with a `cyrius\t6.6.4` line (6.6.4), which lets the resolver refuse a
  stdlib snapshot that drifts under an unchanged pin. The committed 4.1.2 lock matches the
  real 6.6.2 tag for all 41 stdlib files, so it was not affected by the contaminated 6.6.2
  install slot that cyrius 6.6.4 documents.
- **Deps are all at their latest release**: samvada 1.0.1 and chitra 1.0.3 (lock commits
  match the GitHub tags; `lib/` bundles are byte-identical to each tag's `dist/`),
  wgpu-native v29.0.1.1.
- **`cyrius.cyml` is configuration, not a ledger.** The 6.6.0 migration notes, the samvada
  escape-hatch history and the re-verification notes are gone; each section keeps a
  one-line purpose comment, and the pin moved into `[package]`. The two hazards that were
  recorded only there moved to `docs/development/2026-04-30-toolchain-issues.md`:
  **C8** (a hand-rolled `load64` on a `Result` register pair fails silently) and **E2**
  (`cyrius.lock` is tracked but nothing in mabda diffs it; updated for the 6.6.4 guard).
- **samvada and chitra docs caught up with 4.1.2.** Several docs and comments still
  described samvada 0.4.1 with its libsystemd C shim, and chitra 0.3.1 as a PNG-only
  decoder. samvada 1.0 speaks dbus natively: a consumer calls `samvada_native_init()` and
  links no C and no libsystemd. Updated: `CLAUDE.md`, README, the guides,
  `docs/stdlib-integration.md`, the example consumer, SECURITY.md, and the comments in
  `src/lib.cyr`, `src/asset_load.cyr`, `src/surface_v3.cyr` and `src/backend_native.cyr`
  (the last three are bundled, so `dist/mabda.cyr` changes by comments only). The logind
  path (`-D MABDA_LOGIND`) has still never run end to end from a seated session; that is
  now the roadmap backlog item, and samvada's plan to delete its C shim at 1.1.0 waits on it.
- **Provenance refresh**, including several cuts' worth of stamps 4.1.1 and 4.1.2 skipped:
  "Written against mabda 4.1.3 / Cyrius 6.6.4" guide headers and `[deps.mabda]` snippets;
  the example consumer (cyrius 6.6.4, mabda tag 4.1.3, which it needs for the 6.6.0
  pair bind); README "Requires Cyrius 6.6.4+" and the assertion count; CONTRIBUTING's
  toolchain floor, counts and test paths; SECURITY.md's supported-versions table (4.1.x
  current, 4.0.x back-ports) and design notes (the retired `fncall6` belief, the `lib/`
  symlink, the syscall and device-node surface); the roadmap baseline, prune record and
  shipped range; `docs/architecture/overview.md` counts and its missing asset and NVIDIA
  modules; and `src/wgpu_types.cyr`'s header, restamped to webgpu.h v29.0.1.1 after all 60
  constants were checked against that header.

### Added

- **`GPU_ERR_DEVICE_LOST` (23)** and fail-closed reset detection on every native AMD completion
  path. A dispatch that hangs is finished by the kernel's ring reset and its syncobj signals
  like a clean one, so `gpu_compute_dispatch` used to return success with stale output
  (HW-checked). `native_compute_dispatch_cached`, `_cached_n`, `native_render_dispatch_simple`,
  the timeline `queue_wait_idle` and the SDMA one-shot now query `AMDGPU_CTX_OP_QUERY_STATE2`
  after the wait (`native_syncobj_wait_checked` / `native_ctx_check_reset`) and return
  `GPU_ERR_DEVICE_LOST` on RESET / VRAMLOST / GUILTY / RESET_IN_PROGRESS, as radv does. RAS
  counters don't fail a job. A completion slower than 1 s settles 100 ms and asks again,
  because the kernel can signal a timed-out job before it records the reset. 25 assertions.
- **`render_target_release(rt)` and `render_target_msaa_texture(rt)`.** `RenderTarget` is now
  72 bytes, with `msaa_texture` at +64 (existing offsets unchanged). `rtb_build` rejects
  width/height outside 1..8192 and sample counts other than 1/2/4/8/16, and on any create
  failure releases what it built and returns 0 instead of a silently 1-sample target.
- **Regression gates, wired into `make test-all` and CI:** `scripts/check-stack-array-sizing.py`,
  `check-program-write-lengths.py`, `check-ffi-call-alignment.py`, `check-split-deferrals.py`,
  `check-make-recursion-guards.sh`, `make check-fuzz-logs` / `check-make-dry-run` /
  `example-link`, `count-test-assertions.sh --self-test`, a `cyrlint --strict-deferrals` loop
  over every source file, and `-Werror` on the wgpu launcher.
- **`programs/diagnostics/state_poison/`** (poison a context register before a gate, to prove a
  draw doesn't depend on inherited GPU state) and `radv_capture_triangle`'s IB snoop + decoded
  radv preamble + `owned-state-audit.md`.

### Fixed

- ⛔ **Native AMD draws only wrote pixel (0,0) on a normal boot.** The render stream never set
  `PA_CL_VTE_CNTL` (gfx9.json 0x28818). The GPU clears it on idle and on context switch, so the
  viewport transform was off and the fullscreen triangle rasterized in raw pixel space. 7
  texture-sampling gates failed every run. It stayed hidden because a MODE2 GPU reset makes
  register state persist (which is what `native_compute_spike` kept causing), and because
  `native_render_e2e` / `native_render_graph_mq_e2e` only checked pixel (0,0). This is the real
  cause of 4.1.0's "four flaky render/sampler gates". The stream now owns that register (0x43F,
  radv's value) and the rest of the state a radv capture + kernel clear-state audit showed it
  was inheriting: VGT index clamp/offset, `SX_MRT0..7_BLEND_OPT`, `DB_ALPHA_TO_MASK`, `DB_EQAA`,
  `PA_SC_EDGERULE`, conservative raster, stream-out, `CB_COLOR1..7_INFO`, `DB_DFSM_CONTROL`,
  `IA_MULTI_VGT_PARAM`, `SPI_SHADER_PGM_RSRC3_PS`, `VGT_OUT_DEALLOC_CNTL`,
  `VGT_OUTPUT_PATH_CNTL`. `R_SPI_TMPRING_SIZE` was a wrong address (0xAAE8 → 0xA6E8). The render
  gates now scan the whole target (new exits: render 12, mq 9); a CPU test walks all three
  streams and asserts every owned register (92 of its assertions fail on the old code).
- **`native_compute_spike` never worked, and it caused GPU resets.** Its IB was mapped READABLE
  without EXECUTE ("Illegal opcode", MODE2 reset), and `COMPUTE_PGM_HI` was split with signed `/`
  (dispatch hang, ~2 s ring reset). Its WRITE_DATA marker survives a hung dispatch, so it now
  also requires a clean reset state. Removed from `NATIVE_KNOWN_FAIL`, which is empty.
  `native_compute_store` checks the reset state too (exits 17/18) and documents every exit code.
- **MSAA render targets leaked their N-sample texture** (~31.6 MiB per 4x 1080p target).
  `rtb_build` kept only the view; `bench-gpu`'s msaa4 row grew device memory by 3840 MiB on NVK
  (0 after). 6 render tests use a handle ledger to catch it.
- **cycc misaligns the stack for a call nested in an argument list** (8 bytes off 16-byte SysV
  alignment), which faults C callees using aligned SSE; `bench-gpu` crashed inside NVK. It is a
  compiler bug (written up for cyrius, Low: C interop only). mabda hoisted every FFI-reaching nested call
  (`ping_pong_new`, the render-graph queue helpers) and gates the shape.
- **Stack-array overruns in tests and programs**: `var be[256]`/`be[248]` filled with 328 bytes in
  `texture.tcyr`/`queue.tcyr` (the root cause of the old leading-NUL test summary), undersized fake
  contexts in `native.tcyr`/`render.tcyr`/`backend.tcyr`, `px/py[20]` in
  `native_array_sample_e2e`, `probes[3]`/`nb[16]` in the wgpu sample programs.
- **wgpu test programs**: 21 hand-counted write lengths (NUL bytes in output, missing newlines),
  hard-coded "N passed" summaries that didn't match what ran, "live on Cezanne" printed on any
  adapter. `bench-gpu` read 0 ns on a jittery clock; it now batches sub-floor rows and fails on an
  invalid row instead of dropping it with exit 0.
- **`gpu_wgpu_spirv_passthrough_supported` probed a retired feature id** (0x00030017). It now
  returns 0 without probing. Correction to earlier entries and docs: in wgpu-native v29.0.1.1
  0x00030017 is unassigned; ClearTexture is 0x00030016.
- **The example consumer never linked**: `main.cyr` lacked `lib/thread_local.cyr` (needed by the
  launcher since 4.0.2), and the README recipe built a standalone ELF that never ran `mabda_main`.
  Both it and `docs/stdlib-integration.md` now give the object-mode + launcher recipe.
- **Makefile**: `make -n/-t/-q test-native-all` printed PASS for gates that never ran; `make fuzz`
  kept only the last harness log and its cleanup could delete other `*.log` files.
- **Untracked deferrals** that cyrlint couldn't see (split across lines, or never gated in CI) are
  resolved or tracked in the roadmap.
- **`make test-native-all` never showed why a gate failed.** `NATIVE_ALL_LOG =
  $(shell mktemp …)` was a recursive variable, so each of its three uses in the recipe
  created a new temp file: output went to one, `tail` read an empty second, and `rm`
  deleted a third. Every FAIL row had a blank reason, and two logs leaked per run. The
  recipe now makes one log per run, and a FAIL row shows its last three lines.
- **Doc snippets that stopped compiling at cyrius 6.6.0.** 4.1.1 missed four
  single-variable `Result` binds: `gpu_context_from_preinit` in
  `docs/stdlib-integration.md`, and the three constructors in
  `docs/guides/native-migration.md`. All are pair binds now.
- **Stale statements found during the sweep**: the "`cc5` warns on the 65 wgpu slots"
  section of `docs/stdlib-integration.md` (the compiler is `cycc`, the table has 67 slots,
  and an undefined fn has been a hard error since cyrius 6.3.2), the "7-param fn into
  wgpu segfaults" notes in the guides, "Intel native is not planned" (it is tentatively
  v5.0), and the saxpy filing's "fixed in v4.0.11" (shipped as 4.1.0).
- **The [4.1.2] entry below** didn't record the dep bumps its release commit made; it does now.

## [4.1.2] — 2026-09-12

### Changed

- **Toolchain `6.6.0` → `6.6.2`.** No source change: this repo was already on the
  value form, so the flip cost it nothing.
- **Deps `samvada` 0.4.1 → 1.0.1 and `chitra` 0.3.1 → 1.0.3** (in `cyrius.cyml` and
  `cyrius.lock`). *Recorded at 4.1.3; this entry originally omitted them.*

## [4.1.1] — 2026-09-06

**Cyrius 6.6.0's `Result` value form, migrated at source.** The toolchain pin moves
6.5.29 → 6.6.0, where `Result<T, E>` / `Option` / `Either` are declared `: stack`: a
payload variant now returns a **register pair** (tag in rax, payload in rdx) and allocates
**zero bytes**. The 16-byte heap box is gone, and with it the `tag at +0 / payload at +8`
layout that mabda's guides published as a user-facing contract. **One public-API signature
changes** — `gpu_result_unwrap` — so this is a Breaking patch, not a currency sweep.

**5099 assertions across 18 CPU suites, 0 failures**, each gated on its own exit code;
3/3 fuzz harnesses pass; `cyrius lint` reports **0 warnings** across `src/` + `programs/` +
`tests/` + `fuzz/`, `fmt --check` is clean, `cyaudit vet` OK, and the buffer-sizing gate
reports 123 `mir_mod_init` call sites / 0 problems. ⚠ The assertion tally moves 5083 → 5099
**and this migration did not add an assertion**: the static `assert`/`assert_eq` call count
across `tests/tcyr/` is **4580 before and 4580 after**, byte-for-byte. The +16 arrives with
the toolchain, and is UNATTRIBUTED — isolating it would need the 6.5.29 `lib/` snapshot the
re-vendor overwrote.

### Breaking — `gpu_result_unwrap(res)` → `gpu_result_unwrap(t, v)`

`rdx` does not reach a parameter, so a `Result` can no longer be *received* in one argument.
Every helper that took a whole Result had to grow a second parameter, and mabda has exactly
one: `gpu_result_unwrap`. Callers change from

```cyrius
var ctx = gpu_result_unwrap(gpu_context_new_native_nvidia());
```

to

```cyrius
var ctx_res_tag, ctx_res = gpu_context_new_native_nvidia();
var ctx = gpu_result_unwrap(ctx_res_tag, ctx_res);
```

The **producers** are unaffected: `gpu_ok`, `gpu_err_result` and `gpu_err_result_msg` keep
their signatures and simply return the pair, exactly as the stdlib's own `ok_via`/`err_via`
do. Consumers that only ever bound and tested a Result need the bind form, not a rename.

### Changed — 113 pair-bind conversions across 94 files

The mechanical rule, applied per function scope: a variable passed to `is_ok` /
`is_err_result` / `payload` / `result_unwrap` holds a Result, so

```cyrius
var r = f();      ->  var r_tag, r = f();     # r keeps the PAYLOAD
is_err_result(r)  ->  is_err_result(r_tag)
payload(r)        ->  r
```

Keeping the original name on the payload is deliberate — every downstream use of the value
stays untouched, so the diff stays confined to the declaration and the tag-reading calls.

- **`src/` — 8 binds in 2 files, plus the one signature.** `asset_load.cyr` (7: the
  `gpu_texture_load_*` handle-or-0 wrappers) and `backend_wgpu.cyr` (1:
  `_backend_wgpu_surface_acquire`). `error.cyr` carries the `gpu_result_unwrap` change.
- **`programs/` — 92 binds in 86 files**, overwhelmingly `gpu_context_new_native()` (67) and
  `gpu_context_from_preinit()` (14), plus `uniform_buffer_new`, `storage_buffer_write` and
  `gpu_timestamps_new` in `phase0.cyr`. Six `gpu_result_unwrap` call sites in the `nvidia_*`
  programs were hand-fixed; five of them nested the producing call **inside** the unwrap, a
  shape no textual rule can rewrite.
- **`tests/` — 12 binds in 3 files** (`buffer.tcyr`, `core.tcyr`, `backend.tcyr`).
- **`examples/stdlib-consumer/` — 1 bind**, and its own pin moves to 6.6.0.

⭐ **The compiler is the migration tool, and it is loud where it can be.** `var r = f();`,
`r = f();` and `store64(&slot, f());` are now NAMED errors at the offending line —
*"a `: stack` enum returns two values — bind both: `var tag, val = f();`"*. Every stale site
in mabda failed at its own line. Nothing miscompiled, and nothing needed a design decision.

⚠ **The dangerous shape is the one the compiler CANNOT see** — a hand-rolled `load64(r)` for
the tag and `load64(r + 8)` for the payload. A register pair dereferenced as a pointer is a
plausible-looking address, so it fails silently. Grepped explicitly at this cut: **mabda has
none.** Every `load64(x + 8)` in `src/` is one of mabda's own structs — `WGPUSurfaceTexture`
+8 (`surface.cyr`), the uniform-buffer record +8 (`typed_buffer.cyr`), the render-graph
resource record +8 (`render_graph.cyr`), and peers. `mir_val_payload` is likewise mabda's own
MIR accessor and unrelated to the deleted `payload` builtin. That grep is not
compiler-enforced; re-run it on any future Result work.

⚠ **A textual migration rule is scoped to the FILE, not the function, and that overreaches.**
The upstream helper script derives its "this variable holds a Result" set per file, then
rewrites every `var X = <call>;` for those names. In `tests/tcyr/core.tcyr` the name `r` is a
Result in `test_gpu_ok_tag` and an ordinary colour value in `test_color_rgb_constants` twenty
lines later — so `var r = COLOR_RED();` was rewritten to a pair bind that `COLOR_RED` never
produces. Caught by reviewing every generated bind against its right-hand side before
compiling, not by the compiler (which would have accepted it and dropped a value). **Audit
the RHS of every machine-generated pair bind.** 113 binds, one false positive, reverted.

### Changed — `cyrius = "6.6.0"` in `cyrius.cyml` (was 6.5.29)

Blast radius measured from `cyrius.lock`, the only honest oracle here — it hashes every file
`cyrius deps` actually lays down. **18 resolved files changed content and one appeared
(`lib/hashseed.cyr`); 42 → 43 locked.** `lib/result.cyr` and `lib/tagged.cyr` are the
semantic movers — `Result` gains `: stack`, `payload()` and `tagged_new()` are deleted
outright, and `unwrap`/`unwrap_or`/`err_code_of`/`result_print` all grow the payload
parameter. The other 16 are the 6.5.30..6.6.0 span riding along.
⭐ `lib/syscalls_x86_64_linux.cyr` — the peer this repo's only build target resolves — is
**byte-identical** again, as it was across the 6.5.20 → 6.5.29 jump.
⚠ `cyrius.lock` is still tracked and gated by nothing — not CI, not the Makefile. Re-checked
by hand here; the hazard from 4.0.9/4.0.10 has not been fixed, only survived.

### Changed — `dist/mabda.cyr` regenerated (27290 lines, v4.1.1)

Verified, not assumed: **0 bare `payload(` calls and 0 one-argument `result_unwrap(` calls**
in the bundle. The 16 surviving `payload(` matches are all `mir_val_payload(`, mabda's own
MIR accessor. The bundle was additionally compiled AND RUN against the 17 stdlib leaves named
in `dist/mabda.deps`, round-tripping `gpu_ok` / `gpu_err_result` through the value form —
exit 0.

### Changed — the guides now teach the value form

`README.md`, `docs/guides/usage.md` and `docs/guides/integration.md` each showed
`var ctx = payload(res);` against an API that no longer exists. Rewritten to the two-half
bind, with the reason stated once (`payload()` has no one-argument replacement because the
payload is already a plain variable). `README.md`'s toolchain floor moves to 6.6.0+.

## [4.1.0] — 2026-08-19

**Both native SPIR-V filings closed, structured loops added, and the wgpu-native bump that
4.0.9 and 4.0.10 each deferred.** A minor rather than a patch because it adds public API —
`gpu_last_shader_error` / `gpu_shader_error_name` / `gpu_shader_error_print` and
`gfx9_rsrc1_ex` — and the repo's own precedent is explicit that new public API is a minor
(4.0.9 deferred `gfx9_rsrc1_ex` on exactly that ground).

**5083 assertions across 18 CPU suites** (4.0.10: 4958), each suite gated on its own exit
code. **70 of 73 native HW gates pass on Cezanne, 0 failures** (2 skipped for DRM master, 1
filed known-fail). The full wgpu suite passes on the new wgpu-native.

### Fixed — `native_spirv_saxpy_e2e`, red since 4.0.5, and the trap that hid it

⛔ **Root cause: a 160-byte stack overrun that erased the error it would have reported.**
`mir_mod_init` ends with `memset(vals, 0, cap_ids * MIR_VAL_REC)` — it writes the caller's
full declared capacity into a buffer whose size it receives only as a bare pointer. That
program declared `vals[1440]` while passing `cap_ids = 40`, needing 1600. The overrun landed
on the `MirMod` header declared next to it and **zeroed `cap_ids` itself**, so every
subsequent id failed `id >= cap_ids` against a cap of 0 — reported as `MIR_ERR_ID_OOR`,
"your ids are out of range", when the ids were fine and the buffer was too small.

⭐ **The misleading error is why this took four releases, not the bug.** The one-line fix is
`vals[1600]`; the kernel then compiled and ran correctly on Cezanne first try, all 8 lanes.

⚠ **My first probe "ruled out" the buffer trap and was wrong**, in a way worth recording:
it scaled the buffers **and the capacities together**, ~4× each. The requirement is
`vals >= cap_ids * MIR_VAL_REC`, so multiplying both sides preserved the violation exactly —
the deficit did not close, it grew from 160 to 640 bytes. A scaling probe cannot falsify a
proportional invariant. The filing carries the incorrect reasoning, unedited, above its
correction.

Four defences, so this cannot recur silently:

- **`MIR_ERR_MOD_UNINIT` (30)** — `cap_ids <= 0` is structurally impossible for a module
  `mir_mod_init` accepted, so reading one means the header was overwritten, not that this id
  is out of range. ⚠ In `mir_emit` the guard had to move **ahead of** the `n >= cap_instrs`
  test: a zeroed header has `cap_instrs == 0` too, so checking that first reports
  `MIR_ERR_CAP_EXCEEDED` — the same misdirection one layer over.
- **`MIR_ERR_VALS_OVERRUN` (31)** — `mir_mod_init` writes the header, memsets `vals`, then
  **reads the header back**. Two loads, and the overrun names itself at the call that caused
  it.
- **`MIR_ERR_BAD_INIT` (32)** — null buffers, non-positive capacities, `id_bound > cap_ids`,
  `cap_ids > MIR_MAX_CAP_IDS`. ⚠ `id_bound == cap_ids` is **legal** (no synth headroom,
  which every hand-built-MIR test relies on); a first cut rejected it and broke three suites.
- **`scripts/check-compiler-buffer-sizing.py`** — a static gate over all 123 `mir_mod_init`
  call sites, in `make test-all` and CI. Both numbers are compile-time literals a few lines
  apart, so this needs nothing running.

Mutation-proven both ways: restoring `vals[1440]` makes the gate exit 1 naming the exact
deficit, and makes `mir_mod_init` return `-31` with the compile returning `-30` instead of
`-25`.

⭐ **The sweep found 134 more deficits** across 17 files (`instrs`, `ptrs`, `isel`,
`isel2`), all corrected. Those are *latent* rather than active: unlike `vals` they are
written on demand, so they only overrun once a kernel emits that many records. `vals` was
the only eager case in the tree, which is why it was the only one failing.

⚠ Still true and **not** fixed here: `mir_mod_init`, `gfx9_regalloc`,
`_spirv_resolve_builtins` and the three `spirv_build_*_table` builders all still memset a
caller-supplied extent into a buffer they cannot measure. Passing explicit lengths would
make the invalid state unrepresentable — an `@internal` signature change across 123 call
sites, filed rather than smuggled in here.

### Added — a failed shader-module create now says WHY

The ranga M6 filing's item 1, and the most expensive thing in it.
`gpu_shader_module_create_spirv` returns a bare 0 on any failure — correct as a handle
contract, but it made a whole class of failure undiagnosable: consumers could not separate
"unsupported opcode" from "id bound exceeded" from "register allocation failed" from "the BO
allocation failed", and each case cost a full hardware compile-bisect.

`gpu_last_shader_error()` returns the compiler's own code, `gpu_shader_error_name()` renders
it, `gpu_shader_error_print()` writes it to stderr. The stored value is the **stage code**,
not a fold onto `GPU_ERR_SHADER` — collapsing them would erase the distinction the fix
exists to create. Cleared on every successful create, so a stale reason never reads as a
fresh failure.

⭐ **One comparison caused all of it:** `if (gfx9_compile(...) != 0) { return 0; }` computed
the specific code and threw it away. The non-compile paths (BO create, VA map, OOM, the f64
gate, source-kind mismatch) were equally silent and now carry codes 110-120.

### Fixed — the shader that compiled, dispatched, and did nothing

`GISEL_ERR_RETURN_IN_SELECTION`. An `OpReturn` inside a divergent if — which is how WGSL
writes `if idx >= count { return; }` — produced a **non-zero handle**, dispatched `rc=0`,
and wrote nothing: a divergent if runs its then-block under a masked EXEC, so `s_endpgm`
there ends the **entire wave** before the code after the merge runs. A consumer could
discover it only by noticing an unchanged output buffer.

⚠ This was the only construct in the filing that was not already a rejection. Nesting
(`GISEL_ERR_NESTED_SELECTION`) and unclosed regions (`GISEL_ERR_UNCLOSED_SELECTION`) were
rejected all along — they were merely unnamed, and the discarded reason is what made them
look like the same bug. Mutation-proven: disabling the guard makes the kernel select
successfully again.

### Added — f32 `OpFDiv`, bit-exact

⚠ **The filing's diagnosis was wrong in a useful way.** `_spirv_lower_fdiv` existed, so the
filing inferred "selection, not lowering". Neither: it was **f64-only and explicitly
rejected f32**, because wgpu/naga covered f32 and no native consumer existed. ranga is that
consumer.

f32 now lowers through the same correctly-rounded 11-instruction GFX9 sequence as f64
(`div_scale` / `rcp` / two Newton refinements / `div_fmas` / `div_fixup`). All four opcodes
were read off `llvm-mc -mcpu=gfx900 -show-encoding` and cross-checked by decoding the f64
rows in the same run against the constants already in the tree.

⚠ Deliberately **not** `mul(N, rcp(D))`: `v_rcp_f32` is a ~1-ulp approximation, so the cheap
form is not IEEE division — the same trap F.7f.5 fell into with a single-op f64 sqrt and had
to revert. `programs/native_spirv_f32_div_e2e.cyr` pins bit patterns including a 1/3 ULP
probe the cheap form fails: **8/8 lanes bit-exact on Cezanne**.

⚠ The new ops had to be added to `_mir_instr_unif`'s forced-DIVERGENT guard by hand — it is
a numeric **range** check, so a vector-only op added outside the range silently classifies
UNIFORM, gets an SGPR, and encodes an instruction that cannot take one. Asserted directly.

### Added — `OpSelect` on an integer-compare condition

A float compare leaves a 0/-1 mask that `v_bfi_b32` blends; an integer compare leaves its
result in VCC with no mask register, which is why this was rejected and why ranga hand-rolls
`d = (b1-1-v1) | (b2-1-v2); d < 0x80000000` instead.

⭐ VCC is exactly what `v_cndmask_b32` reads, so an adjacent compare makes the select a
**single instruction** — no mask materialization at all. ⚠ Adjacency is the entire
correctness argument: VCC is one physical register, so a non-adjacent compare fails loud
(`LOWER_ERR_SELECT_NOT_ADJACENT`) rather than reading a stale flag, and a uniform compare
(SCC, not VCC) fails as `LOWER_ERR_SELECT_UNIFORM_COND`.

⚠ Writing this surfaced a bug in itself: the first cut read `mir_instr_op` at a value's
`def` index **without bounding it against `n_instrs`**. `mir_mod_init` memsets only `vals`,
so that read returned stack garbage — which landed inside the ICMP opcode range and took the
adjacent-compare path on a module with zero instructions. Caught by the test, not by review.

### Added — structured loops: `OpLoopMerge` + `OpPhi`

Both were rejected outright (`LOWER_ERR_CONTROL_FLOW`) for two independent reasons, and both
are now fixed:

- **Back-edge liveness.** A forward linear scan frees a value at its textual last use, so a
  value defined before a loop and read at the top of its body could have its register reused
  later in that same body — correct on iteration 1, silently corrupt from iteration 2, and
  invisible to any forward scan because textually the last use really is at the top.
  Intervals whose last use falls inside a loop now extend to the loop's end, iterated to a
  **fixed point** so nested loops converge (one pass leaves the enclosing loop wrong).
- **Phi placement.** SPIR-V writes `OpPhi` at the top of the merge block, but the copy it
  implies must happen at the **end of each predecessor** — placed at a loop header it would
  re-run every iteration and reset the counter. Copies are emitted on the incoming edges,
  found by scanning the stream rather than by adding another caller scratch buffer to the CC
  struct and its 123 call sites. The allocator now assigns each value **one** register across
  both of its definitions, which is what makes a loop-carried value work at all.

⭐ Backward branches needed nothing: the encoder already emits a signed PC-relative simm16
and records label offsets before patching. Verified rather than assumed.

`programs/native_spirv_loop_e2e.cyr`: a 4-iteration counted loop carrying **two** phis
(counter and accumulator), `out[i] == 4 * a[i]`, **8/8 lanes correct on Cezanne**. ⚠ The
multiplier is 4 deliberately — a loop that ran once, or an accumulator that never
accumulated, would both pass against 1. Both allocator changes are mutation-proven.

### Changed — wgpu-native `v29.0.0.0` → `v29.0.1.1`

Deferred by 4.0.9 as "an untested FFI dependency" and by 4.0.10 with the measurement that
made it concrete. Taken here, with the two breakages the filing predicted:

⛔ **The version number lies.** `wgpu.h` renumbers the entire `WGPUSType_*` block
(`PipelineLayoutExtras` deleted, everything after it shifts down one) and **deletes**
`WGPUNativeFeature_SpirvShaderPassthrough` — not renamed: its slot `0x00030017` is now
`ClearTexture`, and the intended successor ships **commented out** behind a TODO.
`webgpu.h` itself is purely additive with zero removals, so no `wgpu_descriptors.cyr` offset
moves.

**Nothing of mabda's was lost.** Passthrough is the naga-*bypass* escape hatch and already
returned 0 from `wgpuAdapterHasFeature` on RADV/Cezanne. `WGPUNativeFeature_ShaderF64` — the
constant mabda's f64 path actually depends on — is **still `0x0003001D`**, verified
identical in both headers.

⭐ **The asymmetry held exactly as predicted.** Every site spelling a constant as a
**symbol** recompiled through the renumber untouched (`WGPUSType_InstanceExtras` silently
moved and the launcher did not care). The single site that hardcoded the **number** is the
one that needed attention, and it now carries the wgpu-native version it was read from.

### Added — `gfx9_rsrc1_ex(vgpr_hw, sgpr_hw, extra_sgpr, ieee_mode)`

The parameterized RSRC1 that 4.0.9 deferred as "new public API and therefore a MINOR". The
two policies `gfx9_rsrc1` hardcodes become arguments: the SGPR reservation budget (named
constants for the VCC-only, flat-scratch, and LLVM-default measurements) and IEEE_MODE.
`gfx9_rsrc1` now delegates and is asserted byte-identical at three points, since every
shader descriptor in the tree depends on it.

### Added — `make test-native-all`, and what it immediately found

⛔ **`native_spirv_saxpy_e2e` hid for four releases because nothing ran it.** It is a
standalone target in no aggregate, and there are **73** `test-native-*` targets with no
roll-up — so "the native HW suite passes" was not a claim anyone could make in one command.

The roll-up reports a tally and keeps going after a failure, with `SKIP` for the two gates
needing DRM master and a named `KNOWN-FAIL` list (entries require a filed issue). On its
first run it found **two more** problems nobody knew about:

- `test-native-load-png-e2e` was red because its recipe omits `-D MABDA_PNG`, so the loader
  compiled out and failed with a bare "FAIL: load_png" that reads like a decoder bug. Fixed;
  it passes, which incidentally confirms chitra 0.3.1's PNG path end-to-end.
- `test-native-compute-spike` is bit-rotted — a 2026-04 exploration artifact superseded by
  `test-native-compute-store`, which passes and does strictly more. Filed as a known-fail.

⚠ It also surfaced **flakiness**: four render/sampler gates failed together on the first run
and all passed on a re-run and individually. Four going red at once looks like contention
rather than four bugs, but it is unexplained and recorded in the filing rather than lost.

### Documented — the liveness budget

The filing asked for "spilling, or a documented liveness budget". `src/gfx9_regalloc.cyr`
now carries the real numbers: **no spilling** (linear scan; overflow is an error), VGPRs
~253-255 usable of 256, SGPRs ~90 of 102 for a typical 2-binding kernel — **dropping to 100
the moment a kernel contains a divergent if**, since s[100:101] holds the saved EXEC — two
SGPRs per binding consumed before any value is allocated, and f64 taking even-aligned pairs.

⭐ The filing's core insight, now written where it will be found: the id cap and the register
budget are **independent** limits, and hitting the register one first at 201 of 256 ids is
normal. The fix is to shorten live ranges, not to reduce value count — which is exactly why
the "pack the texels, extract later" restructuring it tried did not help.

### Fixed — one claim in the filing that was never a mabda defect

⚠ **`ULessThan` is not absent from the binop map.** `_spirv_cmp_to_mir` has mapped
`SPIRV_OP_ULESSTHAN -> MIR_OP_ICMP_ULT` since the map was written, so the documented
workaround (swap operands, use `UGreaterThan`) was unnecessary. Whatever was hit there was
something else — most likely the bare 0 from an unrelated failure in the same kernel, which
is precisely the confusion the diagnostic work exists to end.

### Metrics

- **Assertions: 5083** across 18 CPU suites (4.0.10: 4958), counted with
  `scripts/count-test-assertions.sh`.
- **Native HW: 70/73 pass, 0 fail** (2 skip on DRM master, 1 known-fail) via
  `make test-native-all`.
- **wgpu on v29.0.1.1:** phase0 12/12, compute 7/7, render 8/8, render-graph 5/5.
- **`dist/mabda.cyr`: 27,447 lines / 1,304,858 bytes** (`wc -l`). ⚠ `cyrius distlib`
  prints **27,278** for the same file — its own internal metric, not a line count.
- **Gates:** smoke build 0 warnings · lint 0 warnings / 0 untracked deferrals ·
  `fmt --check` clean across all sources incl. `fuzz/` · vet clean · buffer-sizing gate 0
  problems over 123 call sites · fuzz 3/3 · `cyrius distlib` idempotent ·
  `scripts/version-check.sh` passes.

### Next

The remaining native-compiler limits are named rather than silent now: nested divergent ifs
still need flattening into two sequential ifs, `OpSelect` still needs its integer compare
adjacent, and uniform-condition selects need `s_cselect_b32`. The scratch-buffer contract
(explicit lengths instead of a cap the callee cannot check) is the one structural item left
from this cut's findings.

## [4.0.10] — 2026-08-19

**A currency cut: toolchain pin 6.5.20 → 6.5.29, chitra 0.3.0 → 0.3.1, and a 73-file
`cyrfmt` reflow that the pin move made mandatory.** No behaviour change — **4958 assertions
across 18 CPU suites**, byte-for-byte the same tally as 4.0.9, every suite gated on its own
exit code rather than a grep for `failed`. `dist/mabda.cyr` moves 353 lines, of which
**349 are whitespace**: `git diff --ignore-all-space` over the bundle reduces to exactly
four — the version banner and three `[deps.chitra] tag=` comments in the bundled
`asset_load.cyr`.

### Changed — `cyrius = "6.5.29"` in `cyrius.cyml` (was 6.5.20)

⛔ **The old pin described a build nobody ran — the same failure mode 4.0.9 fixed, recurred.**
`~/.cyrius/bin` is a symlink to `versions/<current>/bin` and the `cyrius` driver does not
re-resolve `cycc` per manifest pin, so with 6.5.29 installed every `cyrius build` at pin
6.5.20 printed `toolchain drift` and was in fact **cycc 6.5.29 driving a 6.5.20-era `lib/`**.
Upstream cyrius's own 6.5.29 CHANGELOG flags mabda's 6.5.20 pin as rot and names it a
closeout sweep; this is that sweep.

- **Blast radius measured from `cyrius.lock`, not assumed.** The lock hashes every file
  `cyrius deps` lays down, so it is the only honest oracle here. Six resolved files changed
  content and three appeared; **39 → 42 locked**.
  ⚠ **Two bumps land in the same lockfile, and crediting the wrong one is easy** — an
  earlier draft of this entry did exactly that. Split by actual cause:
  - **Toolchain (6.5.21..6.5.29):** `dynlib`, `sankoch`, and three `syscalls_*` peers riding
    along with the `syscalls` dispatcher — `aarch64_linux`, `macos`, `windows`. Of the 16
    modules named in `[deps].stdlib`, only `dynlib` and `sankoch` moved.
    ⭐ `syscalls_x86_64_linux.cyr` — the peer this repo's only build target actually
    resolves — is **byte-identical**, which is why a 9-patch toolchain jump moves zero
    assertions. (And note `aarch64_linux` *is* a Linux peer; the distinction that matters
    is x86_64 vs not, not Linux vs not.)
  - **chitra (0.3.0 → 0.3.1):** `chitra.cyr`, plus all three new entries —
    `assert`, `bench`, `flags`. Those are **not** new to the toolchain; they are present in
    the 6.5.20 snapshot too. They entered the lock because **chitra 0.3.1 ships a `.deps`
    sidecar and 0.3.0 shipped none** (its `dist/` held only `chitra.cyr`), and that sidecar
    declares them as leaves.
- ⚠ **`cyrius.lock` is tracked but gated by nothing** — not CI, not the Makefile — so a bad
  resolve rewrites it silently. That warning was carried in the 4.0.9 manifest comment this
  cut rewrote; it is restored verbatim in intent, because the hazard was never fixed, only
  survived.
- ⚠ **6.5.28 made `cyrius fmt` REWRITE IN PLACE** (it was stdout-only) and redefined
  `--dry` as a *report*, not a formatted dump. The long-standing workaround of piping
  `cyrius fmt f.cyr` into the file is now actively wrong — plain `fmt` already writes it,
  and `--dry` would overwrite the file with a four-line diagnostic. mabda's Makefile and CI
  use `fmt --check` only, which is unaffected; the manifest comment says so, so nobody
  re-introduces it.
- ⚠ **6.5.24 + 6.5.29 together made the `assigning non-pointer to typed pointer` warning
  reachable for the first time** — `.24` fixed its sign (it had been testing `lt > 0` where
  the pointer case is stored negative, so it fired on width/float locals and never on a real
  typed pointer) and `.29` stopped it firing on the `&x` idiom. Build re-verified **0
  warnings** at the new pin; the drift note is likewise gone.
- ⚠ The 6.5.4→6.5.20 span's semantic changes (regalloc NOP-compactor corrupting
  switch/match jump tables; `break` gaining C semantics) still cannot reach mabda — it
  contains no Cyrius `switch`/`match` and no `#derive` in `src/`, `programs/`, `tests/` or
  `fuzz/`. Re-checked, not carried forward on faith.

### Changed — 73 files reformatted by 6.5.28's paren-aware `cyrfmt`

6.5.28 fixed a defect in cyrfmt itself — *"cyrfmt never tracked parentheses, so its own
output failed its own `--check`"* — so it now enforces a continuation indent of 2 spaces per
open paren (4 also accepted). **73 of 183 `.cyr`/`.tcyr`/`.bcyr`/`.fcyr` sources drifted**
against it: 24 in `src/`, 33 in `programs/`, 16 in `tests/`.

⚠ **This is not cosmetic bookkeeping — it is a CI gate.** The fmt gate installs the *pinned*
toolchain, so moving the pin without the reflow would have shipped a red CI on the very
commit that bumps it. The two are one change.

⭐ **Proven whitespace-only, which is the whole safety argument.** `cyrius fmt` now edits
files in place, and two of the 73 (`tests/tcyr/native.tcyr` at 216,256 B and
`src/backend_native.cyr` at 169,742 B) sit **above the 128 KiB ceiling** at which older
cyrius `lint`/`fmt` silently truncated — a trap this repo has been bitten by before.
Immediately after the sweep, `git diff --ignore-all-space` over `src/ programs/ tests/
fuzz/` was **empty** and **no file's line count changed**, so no content was dropped and the
cap is confirmed gone. An eyeballed diff could not have established either.

⚠ **That proof is scoped to the reflow, not to the release.** The final tree does show two
`--ignore-all-space` hits under `src/` — `asset_load.cyr` and `lib.cyr` — because the
chitra tag-string edits below landed *after* the reflow. Re-running the check now and
finding it non-empty is expected; the sequence, not the end state, is what establishes the
formatting change touched no content.

### Changed — `[deps.chitra]` tag `0.3.0` → `0.3.1`

Upstream cut is a documentation/language-pin pass over the same decoders — the PNG surface
`asset_load.cyr` consumes (color types 0/2/3/4/6 @ depth 8, tRNS, Adam7) and the baseline
JFIF JPEG surface behind `-D MABDA_JPEG` are unchanged, so both loaders keep their existing
assertions (`asset_load` 184, unmoved). `[deps.samvada]` stays at **0.4.1** — verified
against the GitHub tag list as still the newest, not assumed.

⚠ The tag string is duplicated in **bundled source comments** (`src/asset_load.cyr`) as well
as the manifest, so this bump does change `dist/mabda.cyr`. `src/lib.cyr` carries it too but
is the include root and is *not* bundled.

### Changed — provenance-stamp refresh

`README.md` (`Version:`, the `Requires Cyrius` floor, the file-tree `VERSION` line, the
chitra tag), `CONTRIBUTING.md`'s Cyrius floor, `docs/stdlib-integration.md`, the three
`docs/guides/{usage,integration,render-graph}.md` "Written against" headers plus their
`[deps.mabda]` snippets, `docs/guides/native-migration.md`'s applicability range,
`examples/stdlib-consumer/{cyrius.cyml,README.md,src/main.cyr}`, and the roadmap's baseline
banner + prune record.

⚠ Swept by grepping the **bare** version strings across every file type including `*.cyr`,
because dep-tag lines (`tag = "0.3.0"`) do not contain the dep's name and live refs hide in
`.cyr` header comments that feed `dist/`. Historical refs were deliberately left alone —
`src/gfx9_abi.cyr`'s "Corrected 4.0.9" credit, the roadmap's v4.0.3 prune record naming
chitra 0.3.0, and every CHANGELOG entry.

### Fixed — the toolchain cheat-sheet's formatting advice, stale in both directions

`docs/development/2026-04-30-toolchain-issues.md` **A1** told contributors to fix
formatting with `cyrius fmt $f > $f.fmt && [ line counts match ] && mv $f.fmt $f`, and
`CLAUDE.md` pointed at it as the cheat-sheet. Both are corrected, and A1 now carries a
**measured behaviour table** — every row actually run against 6.5.29 rather than reasoned
from the upstream changelog.

That distinction earned its keep, because the obvious reading of "6.5.28 made `fmt` rewrite
in place" is **wrong**:

| Command | Measured effect on 6.5.29 |
| --- | --- |
| `cyrius fmt f.cyr` | rewrites `f.cyr` in place, formatted; prints nothing; `rc=0` |
| `cyrius fmt f.cyr > f.new` | `f.cyr` correctly formatted in place, `f.new` **0 bytes** — the line-count guard can never pass, so the `mv` never runs. **Litter, not damage.** |
| `cyrius fmt f.cyr > f.cyr` | ⛔ **destroys `f.cyr`** — the shell truncates it before cyrfmt opens it, and `cyrfmt: cannot read file` becomes the file's entire contents |
| `cyrius fmt f.cyr --dry` / `--check` | diagnostic only; file untouched |

⭐ **So A1's original warning — "never run `cyrius fmt $f > $f` blindly" — was right, and is
now *more* dangerous than when written**, since the self-redirect leaves plausible-looking
text where source used to be. The `$f.fmt`-plus-guard half is merely obsolete: it cannot
damage anything, it just no longer does what it was written to do. An earlier draft of this
entry asserted the guard idiom was destructive; running it proved otherwise, and the
corrected form is above.

A1 is also marked **resolved upstream at cyrius 6.2.20** — verified by reading
`cyrius/programs/cyrfmt.cyr`, not inferred: `_MAX_FILE` is **1,052,672** bytes in both
cyrfmt and cyrlint, and a ceiling-hitting read now **fails loud** instead of format-checking
a truncated buffer. The stale "split `backend_native.cyr` to unblock the fmt gate" punchlist
item retires with it; that split is now a readability question, not a toolchain one.

⚠ CI and the Makefile were already correct (exit-code `fmt --check`, no size guard) — the
defect was documentation-only, which is exactly why nothing caught it.

### Added — the ranga M6 native-SPIR-V filing is tracked, not merely filed

`docs/development/issues/2026-08-19-native-spirv-compile-limits.md` now has a **roadmap
backlog entry scheduled to v4.0.11**, and its `Affects:` line reads `4.0.9–4.0.10` rather
than `4.0.9` — this cut does not fix it, and a stale affects-range would read as if it did.

⚠ **Explicitly NOT addressed in 4.0.10.** `gpu_shader_module_create_spirv` still returns a
bare 0 for `OpFDiv`, `OpSelect` and nested selections, and still compiles an early
`OpReturn` inside a selection into a shader that dispatches rc=0 and writes nothing; the
allocator still gives up on register pressure at ~201 ids against a 256-id cap.

### Added — a second issue filed from this cut's hardware sweep

Running the native HW gates for the closeout turned up a **red gate nobody had been
running**: `make test-native-spirv-saxpy-e2e` fails at compile with
`gfx9_compile rc=-25` (`MIR_ERR_ID_OOR`) on Cezanne. Filed as
`docs/development/issues/2026-08-19-native-saxpy-e2e-mir-id-oor.md` and scheduled to
**v4.0.11** alongside the ranga M6 filing.

⛔ **Not introduced here, and proven so rather than asserted.** Reproduced with the
identical `rc=-25` from clean detached worktrees at **4.0.5, 4.0.7, 4.0.8 and HEAD** — so
it predates the 6.5.29 pin, the 6.5.20 pin, and the `cyrfmt` reflow alike.

⛔ **Not the known undersized-test-buffer trap either.** A scratch probe with *every*
capacity raised ~4× at once (`CC_CAP_IDS` 26→100, mir `cap_ids` 40→160, `cap_instrs`
32→128, and the `vals`/`instrs`/`types`/`consts`/`deco`/`outbi`/`isel`/`alloc`/`ptrs`/`isa`
buffers scaled to match) fails byte-identically, which points at the lowering rather than
the test's stack budget.

⚠ **The reason it survived four releases is the more general finding.**
`test-native-spirv-saxpy-e2e` is a standalone Makefile target belonging to no aggregate —
not `test-all`, not `test-gpu`, and not either of the two native gates CLAUDE.md's closeout
names. The 71 `test-native-*` targets have **no roll-up**, so "the native HW suite passes"
is not a statement anyone can make in one command. A tallying roll-up target is part of the
v4.0.11 scope.

⭐ Everything else on the box is green at this commit: `test-native-compute-store`,
`test-native-spirv-compute-e2e`, `test-native-spirv-downsample-e2e` (**also two bindings**,
pixel-matching CPU), `test-native-spirv-f64-arith-e2e` (8 lanes bit-exact),
`test-native-render-e2e`, and `test-native-kms-summary` (render → PRIME → master AddFB2).
So this is narrowly scoped, and multi-binding alone is not the trigger.

### Fixed — `SECURITY.md`'s audit index listed 1 of 13 audits

Closeout item 8 is "audit index up to date"; it was not. The table carried only the
**2026-04-19 (2.3.0)** row while `docs/audit/` holds **thirteen** reports through
2026-07-02 (v4.0.1) — including the **1 CRITICAL** asset-loading parser finding at 3.3.0,
which is precisely the row a reader consulting a SECURITY file most needs to see. The
prose under it was stale in the same direction, still saying "from 2.4.0 through 2.5.x"
and "the next full audit pass will land alongside the v3.0 backend swap" — a swap that
shipped four minors ago — and still pointing at `tests/tcyr/mabda.tcyr`, a file that no
longer exists since the suites were split by domain.

All thirteen rows are now listed with date, release, and findings, each read out of the
report rather than reconstructed from memory. The prose says what is actually true: no new
full audit since 4.0.1 because the 4.0.x line has been maintenance and consumer work with
no new untrusted-input surface, and the next one is **due with v4.0.11**, which does touch
a parser consuming consumer-supplied SPIR-V.

### Not in this release — wgpu-native stays at `v29.0.0.0`, now for a measured reason

4.0.9 deferred the `v29.0.1.1` bump as "an untested FFI dependency". This cut is a currency
cut, so the deferral was re-examined rather than repeated — and the risk turns out to be
worse than untested. Filed as
`docs/development/issues/2026-08-19-wgpu-native-29011-breaking.md` and **scheduled v4.1.0**.

⛔ **The version number lies: `29.0.0.0 → 29.0.1.1` is not a patch.** Both headers were
diffed. `webgpu.h` is **purely additive with zero removals**, so no `wgpu_descriptors.cyr`
offset moves. But `wgpu.h` — the native-extensions header — **renumbers the entire
`WGPUSType_*` block** (`PipelineLayoutExtras` deleted; everything after shifts down one, so
`InstanceExtras` goes `0x00030006` → `0x00030004`), **deletes
`WGPUNativeFeature_SpirvShaderPassthrough`** at `0x00030017` with `ClearTexture` reusing the
slot, drops the `WGPUPipelineLayoutExtras` struct, reshapes `WGPUNativeLimits`, and moves
the 16-bit-norm texture formats into the core namespace.

Against mabda that is two concrete breaks: `deps/wgpu_main.c:75-76` names
`WGPUNativeFeature_SpirvShaderPassthrough` and so **would not compile**, and
`src/backend_wgpu.cyr:1166` hardcodes `0x00030017` as a **bare numeric literal** and so
would silently request `ClearTexture` instead — no error, no diagnostic.

⭐ **The transferable lesson is the asymmetry between those two.** Every site that spells
the constant as a **name** survives an upstream renumber; the single site that hardcodes the
**number** silently does the wrong thing. Cyrius cannot include `wgpu.h`, so a literal is
unavoidable there — which makes a version-pinned comment on it a v4.1.0 work item, along
with grepping `src/` for other bare `0x0003xxxx` values.

⚠ The evaluation was run entirely in a scratch directory. `deps/wgpu-native/` is
**gitignored**, so unpacking a new release over it would leave no diff to notice and nothing
to `git checkout` back — verified afterwards that the in-repo tree is byte-identical to its
backup, and `make test-phase0` still passes **12/12**.

### Fixed — three gate/doc gaps an adversarial review pass surfaced

The release diff was run through a multi-agent review before hand-off. Most filings were
refuted on verification; these survived and are fixed here.

- **`fuzz/*.fcyr` was in no lint or fmt gate.** The CI and Makefile globs covered
  `src/`, `programs/`, `tests/tcyr/` and `tests/bcyr/` but never `fuzz/`, so its three
  harnesses could drift indefinitely. ⭐ Not hypothetical: this very release reformatted
  **73** files after a cyrfmt fix, and nothing would have told us if a fuzz harness were
  among them. All three verified lint- and fmt-clean *before* being added, so the gate
  goes in green rather than red.
- **`scripts/version-check.sh` claimed a comparison it does not make.** It printed
  `consistent across VERSION, cyrius.cyml, CHANGELOG.md` unconditionally — but the
  manifest is only diffed when it inlines a literal version, and mabda's uses the
  templated `version = "${file:VERSION}"` form, so cyrius.cyml is *never* compared. It
  also silently omitted `README.md`, which it genuinely does check. The line now names
  exactly what ran: `VERSION, CHANGELOG.md, README.md`.
- **Three source comments justified a structural split by a constraint that expired.**
  `src/lib.cyr`, `src/backend_native_amdgpu.cyr` and `tests/tcyr/backend.tcyr` each
  explained a file split as "to keep each under cyrius lint/fmt's 128 KiB read-buffer
  cap" — a cap raised to 1028 KiB at cyrius 6.2.20. ⭐ The rationale had in fact stopped
  holding even earlier: `src/backend_native.cyr` is **169 KiB** today, so the split never
  achieved the stated goal. All three now say the split stands on module cohesion, and
  warn against citing the cap as a reason to split further. `backend.tcyr`'s note also
  pointed at `tests/tcyr/mabda_v3_phase_d.tcyr`, **a file that no longer exists** — those
  tests live in `kms.tcyr`.

### Metrics

- **Assertions: 4958** across 18 CPU suites (4.0.9: 4958) — unchanged, counted with
  `scripts/count-test-assertions.sh`, which strips the leading NUL on `texture.tcyr`'s
  summary that makes a naive `make test | grep` undercount by 210.
- **`dist/mabda.cyr`: 26,725 lines / 1,260,887 bytes** (`wc`), `dist/mabda.deps`: 17 stdlib
  leaf requirements. ⚠ `cyrius distlib` prints **26,556** for this same file — that is its
  own internal metric, **not** a line count, and quoting it as one is a recurring error.
  ⚠ The bundle is also past cyrfmt's 1028 KiB `_MAX_FILE`, so
  `cyrius fmt dist/mabda.cyr --check` **fails loud** with `file too large to
  format-check`. That is correct and not a gate failure: `dist/` is deliberately excluded
  from the fmt gate in both CI and the Makefile, and is gated on `cyrius distlib`
  **idempotency** instead.
- **`cyrius.lock`: 42 deps locked**, 2 commit-pinned (was 39).
- **Bench (CPU, settled box):** `color_lerp` 52 ns · `color_from_hex` 24 ns ·
  `color_luminance` 11 ns · `workgroups_1d` 3 ns · `workgroups_2d` 6 ns ·
  `profiler_frame_cycle` 2.643 µs · `capabilities_report` 35 ns ·
  `rg_plan_aliasing_stats_5` 814 ns · `rg_plan_aliasing_stats_30` 6.703 µs.
- **Gates:** smoke build 0 warnings · `cyrius lint` 0 warnings / 0 untracked deferrals
  across all 57 `src/*.cyr` · `cyrius fmt --check` clean on all 183 sources ·
  `cyrius vet` 1 dep / 0 untrusted / 0 missing · 18/18 suites `rc=0` ·
  `cyrius distlib` regenerates diff-clean · `scripts/version-check.sh` passes.

### Next

**v4.1.0 — the wgpu-native `v29.0.1.1` bump** (see the roadmap's new v4.1.0 section), which
is a minor because `deps/wgpu_main.c` is consumer-copied and any change to it forces every
consumer to rebuild their launcher. `gfx9_rsrc1_ex` rides along as the other new-public-API
item a patch could not carry.

**v4.0.11 — the two native SPIR-V→GFX9 filings, worked together.** Diagnostic first (a
reason code, so a rejected module stops costing a hardware bisect) — which also makes the
saxpy `-25` self-describing — then rejecting the early-return no-op outright, then
`OpFDiv`, then a documented liveness budget or spilling. Plus the two gaps this cut's
sweep exposed: a CPU assertion covering the saxpy kernel so the fix is defended without
hardware, and a roll-up `test-native-*` target with a tally so a red HW gate cannot hide
for four releases again.

## [4.0.9] — 2026-08-13

**A latent register-aliasing hazard in the GFX9 regalloc ceiling, plus a toolchain pin bump
that is itself a repair.** No encoder output changes and no test expectation moves: 4958
assertions across 18 CPU suites, byte-for-byte the same tally as 4.0.8. Four hardware e2e
tests re-run on real Cezanne silicon (`04:00.0 AMD Cezanne`, `/dev/dri/renderD128`).

⭐ **Also documents, for the first time, that `gfx9_rsrc1`'s SGPR reservation is a POLICY** —
a downstream project read the resulting disagreement with llvm-mc as a bug in mabda and came
close to filing a PR against correct code. See *Fixed → documentation* below.

### Fixed
- ⛔ **`GFX9_SGPR_CAP` was 104, permitting the allocator to emit `s102`/`s103` — which are
  `FLAT_SCRATCH_LO/HI`.** The cap is **exclusive** (`gfx9_regalloc.cyr:59`, `while (r < cap)`),
  and `gfx9_sgpr(n)` is `return n & 0xFF` with **no range check**, so those indices would encode
  as operand codes 102/103 and silently alias the reserved pair: wrong ISA that assembles
  cleanly, with no diagnostic and no fault. The value contradicted two comments in its own file
  (`gfx9_compile.cyr:80-81` — *"s102+ are reserved for FLAT_SCRATCH / XNACK / VCC on GFX9"* —
  and `:89`, *"SGPR 0-101"*). Now **102**, so an over-pressure kernel returns
  `-RA_ERR_SGPR_OVERFLOW` instead of aliasing. Wrong-and-silent → fail-loud.
  - Confirmed against the reference assembler: **llvm-mc 22.1.8 accepts `.amdhsa_next_free_sgpr
    102` on gfx90c and refuses 103 and 104** with `error: value out of range`.
  - ⚠ **Latent, not observable.** No shipped kernel approaches 100 SGPRs (the divergent-CF path
    measures `hw_sgpr=5`), and the divergent ceiling was already `GFX9_EXEC_SAVE_SGPR = 100`.
    This closes a hazard; it does not change any current output. Referenced by **zero** tests and
    **zero** programs.
- **`gfx9_abi.cyr` claimed "`sgpr_hw > 120` must be rejected". Measured: the first rejected value
  is 127.** `gfx9_rsrc1(4, 126)` still returns `0x2C03C0`. Off by six — and it contradicted the
  suite's own `compiler_compile.tcyr:25`, which pins 120 as *accepted*.
- **Documentation: `gfx9_rsrc1`'s `+2` is a reservation POLICY, and nothing said so.** It
  implements `xnack-` with no flat scratch. LLVM's default for a bare `gfx90c` target id is `+6`,
  so an assembler listing and this function legitimately disagree by one 8-SGPR granule. Measured
  with llvm-mc 22.1.8, solving `E` in `granted = roundup8(next_free_sgpr + E)` **uniquely** over
  `next_free_sgpr = 1..39`:

  | configuration | E |
  |---|---|
  | bare `gfx90c`, all defaults | 6 |
  | `.amdhsa_reserve_xnack_mask 0` alone | **6 — unchanged** |
  | `.amdhsa_reserve_flat_scratch 0` alone | 4 |
  | both waived — what this function emits | **2** |

  ⚠ XNACK contributes **2, not 4**, and is invisible while flat scratch is reserved (they overlap
  at the top of the register file), so the term that separates mabda from LLVM's default is
  **FLAT_SCRATCH**. mabda emits no flat-scratch instruction and sets no `COMPUTE_TMPRING_SIZE`, so
  reserving for scratch it never uses would cost occupancy for nothing. The policy is correct and
  is now written down where the next reader will find it.
- **Documentation: `GFX9_RSRC1_FLAGS` hardcodes bit 23 (`ENABLE_IEEE_MODE`) clear.** Verified by
  perturbation — `.amdhsa_ieee_mode 0` → `0x002C0040`, `1` → `0x00AC0040`; byte 48, bit 23, and
  nothing else moves. Correct for every mabda shader, but it means `gfx9_rsrc1` can never emit an
  IEEE_MODE=1 descriptor. Recorded as a named limit rather than left implicit.

### Changed
- **`cyrius = "6.5.20"` in `cyrius.cyml`** (was 6.5.3). ⛔ **This is a repair, not hygiene**, for
  two measured reasons:
  1. **This box cannot build at 6.5.3 at all.** The `cyrius` driver does not resolve `cycc`
     through `PATH`; `~/.cyrius/bin/cycc` *is* `versions/6.5.20/bin/cycc`, and
     `versions/6.5.3/bin/cycc` is unreachable through the driver. Every build at the old pin
     emitted `toolchain drift` and was in fact 6.5.20 driving a 6.5.3-era `lib/`. The declared
     floor described a build nobody was running.
  2. **The local 6.5.3 stdlib is contaminated and silently dirtied a tracked file.** Local
     `versions/6.5.3/lib/vec.cyr` hashes `e46a3592…` — byte-identical to 6.5.20's — while the real
     6.5.3 file is `19bcb006…`, which is what `cyrius.lock` records. A plain `make test` at the
     old pin therefore rewrote **tracked** `cyrius.lock` to a digest CI would never produce.
     Observed directly. ⚠ **Nothing diffs `cyrius.lock`** — not CI, not the Makefile — so that
     corruption had no gate. Post-bump the lock is stable across repeat runs (`f95fd4a0…`).
  - `lib/` re-resolved from scratch (`rm -rf lib && mkdir lib && cyrius deps`): **38 → 39 files**
    (`lib/thread_macos.cyr` is new), `cyrius.lock` 25 insertions / 24 deletions, **both
    `commit`-pinned dep lines unchanged**.
  - ⚠ The 6.5.4→6.5.20 span's two semantic changes — the regalloc NOP-compactor corrupting
    `switch`/`match` jump tables, and `break` gaining C semantics in `switch`/`match` — **cannot
    reach mabda**: it contains no Cyrius `switch`/`match` and no `#derive` anywhere in `src/`,
    `programs/`, `tests/` or `fuzz/`.
- **Dep tags unchanged — both are already current upstream**: `samvada` **0.4.1**
  (`35beb1b3…`), `chitra` **0.3.0** (`f8410258…`), each verified a real tag whose SHA is
  byte-equal to its `cyrius.lock` line. ⚠ mabda declares **no `path =` dep entries at all**, so
  the path-wins-over-tag hazard that bites sibling repos does not apply here.

### Metrics
- CPU suites **4958 passed / 0 failed / 18 suites** — identical to the 4.0.8 tally.
- Fuzz **3/3 PASS** · bench **1 passed, 0 failed** · lint **0 warnings** · fmt **0 drift**.
- Hardware, real Cezanne: `native-spirv-compute-e2e`, `native-spirv-divergent-if-e2e`,
  `native-mipmap-e2e`, `native-spirv-f64-div-e2e` — **4/4 rc=0**.
- `cyrius distlib` idempotent; `dist/mabda.deps` byte-identical (17 leaves).

### Not in this release
- ⚠ **`deps/fetch-wgpu.sh:6` pins wgpu-native `v29.0.0.0`; upstream latest is `v29.0.1.1`.** Left
  deliberately. It is outside the Cyrius manifest graph, its artifacts are gitignored, and the
  wgpu backend is **not exercised by CI at all** — bumping an untested FFI dependency inside a
  patch whose thesis is "no output changes" is the wrong trade. Track it as its own change.
- **`gfx9_rsrc1_ex(vgpr_hw, sgpr_hw, extra_sgpr, ieee_mode)`** — parameterising the reservation
  budget and IEEE_MODE is new public API and therefore a **minor (4.1.0)**, not this patch. No
  consumer needs it today.

## [4.0.8] — 2026-07-30

**Toolchain maintenance: cyrius pin 6.4.64 → 6.5.3 — a 26-release span that crosses a
minor boundary.** `src/` is byte-identical to 4.0.7 (`dist/mabda.cyr` differs only by
its `# Version:` header). The cut is not a no-op, though: **6.5.1 promoted a wrong
argument count from a warning to a hard compile error**, and that gate caught two
latent defects in mabda's own test and bench suites — both silently wrong at the
6.4.64 pin, both fixed here.

### Changed
- **`cyrius = "6.5.3"` in `cyrius.cyml`** (was 6.4.64). `lib/` re-resolved from scratch
  (`rm -rf lib && mkdir lib && cyrius deps` — 2 deps resolved, 38 locked; `cyrius.lock`
  digests move because the stdlib moved, and the re-resolve is stable across repeat
  runs). Smoke build (0 warnings), per-file `cyrius lint` (0 warnings, 0 untracked
  deferrals × 57 files, graded by **exit code** as well as stdout — the Makefile/CI gate
  greps stdout only), per-file `cyrius fmt <file> --check` (clean; the 6.4.x file-arg-
  before-flag order still holds on 6.5.3), `cyrius vet` (clean), all 18 CPU suites,
  3 fuzz harnesses, every `programs/*.cyr`, and `cyrius distlib` idempotency all pass.
- **Dep tags unchanged — both are already current upstream**: `samvada` 0.4.1,
  `chitra` 0.3.0. No newer tag exists for either.
- **Provenance-stamp refresh to the current release** — the "Written against mabda X /
  Cyrius Y" guide headers (`usage` / `integration` / `render-graph`), the
  native-migration "applicable through" line, the `[deps.mabda]` tag + `cyrius` pin in
  `docs/stdlib-integration.md`, the guides' `[deps.mabda]` snippets, the consumer
  example, and the README version line + Cyrius-minimum now read **mabda 4.0.8 /
  Cyrius 6.5.3**. Historical statements (v4.0.1 deprecation dates, the v4.0.7 NVIDIA
  multi-BO credits, audit citations, "observed on 6.4.64" quirk records) are
  deliberately left at their shipped versions.
- **Three provenance refs that had been missed by the 4.0.6 and 4.0.7 refreshes**, found
  by sweeping the bare version strings rather than filtering by dep name:
  `examples/stdlib-consumer/src/main.cyr` ("requires Cyrius 6.3.23+"),
  `CONTRIBUTING.md` ("Cyrius 5.5.20+"), and `SECURITY.md`'s supported-versions table,
  which still named **2.5.x** as the current release (now 4.0.x current / 3.4.x
  back-port / < 3.4 unsupported).
- **Toolchain cheat-sheet gains C7** (`docs/development/2026-04-30-toolchain-issues.md`)
  — the 6.5.1 arity gate as a *latent-bug detector* rather than a new restriction, with
  the warning against padding a missing argument with `0` before checking what the
  parameter means, and the measured `cyrius test` diagnostic line offset (below).
- **Roadmap** — the NVIDIA multi-BO backlog entry graduated out per its own "kept one
  cycle as the graduation record" instruction; its standing probe-before-scheduling rule
  is preserved at the head of the Backlog section.

### Fixed
- **Five `tests/tcyr/native.tcyr` call sites predating the `slice` parameter** —
  `_native_texture_tiled_copy` takes 6 args and `native_tex_build_tiled_copy_packet`
  takes 5 (the trailing `slice`, added with array-texture support); the tiled-copy
  validation and COPY_TILED-packet tests still called the pre-`slice` 5- and 4-arg
  forms. Under 6.4.64 the missing argument bound to whatever occupied the register, so
  the packet-builder assertions on epitch and tiled VA were validating a surface offset
  by an *arbitrary* slice index that happened to read 0. All five now pass an explicit
  `slice` of 0, which `backend_native.cyr:2930` documents as byte-identical to the
  single-slice path — restoring the tests' original intent rather than changing it.
- **`tests/bcyr/mabda.bcyr`'s `profiler_frame_cycle` benchmark never measured a
  begin/end round-trip** — it called `profile_begin(p)` (the fn takes **no** arguments)
  and `profile_end(p)` (which takes a *start timestamp*), passing a `profiler_new()`
  handle to both. `profile_end` was therefore computing `_ns_to_ms(now - <heap
  pointer>)`, a garbage duration, against a start value that was never captured. Now
  `var start = profile_begin(); profile_end(start);`, and the vestigial `profiler_new()`
  is gone (`profile_begin`/`profile_end` never touched the profiler struct). The work
  per iteration is unchanged — two `_time_now_ns()` calls and one `_ns_to_ms` — so the
  number stays comparable to history; it is now the number the benchmark's name claims.

### Toolchain notes (why the pin moved)
- **6.5.1 — wrong argument count is a hard error** (`_CHECK_ARITY` sets `_had_error`;
  no binary is emitted). The two fixes above are its first catch in this tree. 6.5.1
  also fixed `PARSE_RETURN`'s tail-call path skipping overload dispatch, so
  `return X(...)` and `var r = X(...)` finally resolve the same callee — mabda has no
  `_str`/`_int`/`_cstr` sibling reachable in return position, so its codegen is
  unaffected (confirmed by the byte-identical `dist/`).
- **6.4.80 — a CRITICAL const-fold miscompile**: `1 - 2 + 3` evaluated to 5, because the
  PEXPR-tier `_cfo` rewind discarded the left operand of a constant `+ - & | ^` chain.
  mabda's negative-error idiom (`0 - N`) is the left half of the trigger — 121 sites in
  `src/`, 243 across `src` + `tests` + `programs` + `fuzz`. A comment-stripped sweep of
  every Cyrius source in the tree found **zero** full-trigger shapes (`0 - N` followed by
  another constant `+ - & | ^`), so no mabda output was ever wrong — but the shape was
  one edit away at the old pin.
- **6.5.3 / 6.5.0 — compiler diagnostics now report the correct line when an `include`
  is present.** mabda is maximally exposed here: `src/lib.cyr` has 75 includes and every
  `programs/*.cyr` and `tests/tcyr/*.tcyr` opens by including it, so an error at line N
  in the chain used to be reported as N − (includes before it). Build-error line numbers
  in the include chain are trustworthy again. **Note the remaining offset in `cyrius
  test` output**: it names `<source>:N`, short of the real `.tcyr` line by the file's
  pre-`fn` preamble — measured at a constant −7 on `native.tcyr` (real 2158 → reported
  2151) and reproduced by re-breaking a call site. Grep the function name the error
  quotes; do not seek to the printed line.
- **6.4.81 — CYRIUS-2026-0005 and CYRIUS-2026-0006** (cyrius's security ledger; the release's
  three other ids were withdrawn as bugs): 23 fixed `/tmp` literals in `cbt/` moved to a
  per-invocation `/tmp/cyrius-<pid>` (mode 0700) that fails closed, and include-path /
  `READFILE` copies bounded. Concurrent-invocation collisions are gone, which retires a
  real race in mabda's per-file `cyrius test` loop and `scripts/soak.sh`.
- **6.5.0 — `public` / `private` file-scoped visibility keywords.** Inert today (mabda
  declares none; zero identifier collisions across `src/`, `programs/`, `tests/`,
  `dist/` and the resolved `lib/`), but noted because ADR-005 defines mabda's
  `@public` / `@internal` boundary as a *comment* convention and this is the first
  release where it could be compiler-enforced. **Adoption hazard if we ever do:**
  `private` is file-scoped and `cyrius distlib` collapses all 56 `[lib].modules` into
  one `dist/mabda.cyr`, so a cross-module reference would hard-error in the
  include-chain build yet be silently legal in the bundle consumers compile.
- **6.4.65 folded mabda 4.0.5 → 4.0.7 into the cyrius stdlib.** 4.0.8 is not visible to
  stdlib-sourced consumers until it is re-folded upstream.

### Metrics
- CPU assertions: **4958** across 18 suites, 0 failed (unchanged — the arity fixes
  corrected existing calls rather than adding assertions). Counted with
  `scripts/count-test-assertions.sh`; `make test | grep` undercounts by texture's 210
  because `texture.tcyr`'s summary line begins with a NUL byte.
- `dist/mabda.cyr` differs from 4.0.7 only by the `# Version:` header — a 1-line diff,
  0 code lines changed. (`cyrius distlib` prints its own "26513 lines" metric; that is
  not `wc -l`, which reads 26682. Quote the delta, not either number.)
- CPU bench, same source A/B'd on both toolchains with matching resolved stdlib
  (min ns): the pin move is **performance-neutral** — `color_lerp` 64 → 63,
  `color_from_hex` 35 → 35, `color_luminance` 12 → 12, `workgroups_1d` 3 → 3,
  `workgroups_2d` 7 → 7, `profiler_frame_cycle` 2650 → 2669, `capabilities_report`
  36 → 31, `rg_plan_aliasing_stats_5` 1326 → 1372, `rg_plan_aliasing_stats_30`
  7381 → 7415. Every delta is inside this suite's run-to-run spread. (The large gains
  against the 2026-06-20 audit baseline — `color_lerp` 100 → 63, `color_from_hex`
  70 → 35, `rg_plan_aliasing_stats_5` 2034 → 1372 — landed earlier in the 6.4.x series,
  not in this jump.)

### Next
- GPU integration gates (wgpu `make test-phase0`, AMD `make test-native-*`, NVIDIA
  `make test-nvidia-*`) have **not** been re-run on 6.5.3 — they are developer gates
  needing hardware, and this cut verified the CPU/CI surface only.

## [4.0.7] — 2026-07-16

**NVIDIA multi-size BO allocator (the "multi-BO / bigger-BO surfaces" backlog item,
graduated) + a real dispatch-path bug its HW gate caught and fixed.** The nouveau backend's
v0 single-64 KiB-BO cap (buffers/shaders ≤64 KiB, textures/render targets ≤128×128 RGBA8)
is lifted: every object now gets a BO + VM_BIND span sized to its own 64 KiB-aligned
logical size — the AMD v3.4.3 `_native_align_up` idiom. HW-proven on the TU116
(GTX 1660 SUPER, nouveau): the new `make test-nvidia-bigbo-e2e` gate plus all 8 prior
masterless NVIDIA gates green.

### Added
- **Multi-size BO allocation** (`src/backend_nvidia.cyr`) — `_nv_ctx_bo_alloc_bind` takes
  a `size` param (span = `_nv_align64k(size)`; input-guarded −EINVAL before any ioctl);
  buffer / shader-module / texture / render-target creates pass their logical size; all
  four release sites re-derive the span from the stored logical size (create/release
  symmetric by construction). The three persistent context BOs (QMD / pushbuffer / param
  bank) stay at the fixed 64 KiB `NV_BO_SIZE`.
- **`NV_BO_MAX_SIZE` (2 GiB)** — per-object ceiling (the AMD `_NATIVE_TEXTURE_VA_REGION`
  analogue) on buffer/shader creates; texture/RT sizing stays bounded by the 8192-per-axis
  dimension gate (max 256 MiB logical). `_nv_ctx_alloc_va` gains the exhaustion backstop:
  returns 0 (cursor unmoved) if a span would reach the kernel VA reservation at 1<<39,
  and `_nv_ctx_bo_alloc_bind` unwinds the BO on that path (−ENOMEM).
- **`programs/nvidia_bigbo_e2e.cyr` + `make test-nvidia-bigbo-e2e`** — the HW gate: 1 MiB
  buffer CPU roundtrip, **GPU STG 512 KiB deep into one BO** (a crafted bind struct aims
  `store_deadbeef` at buffer VA + 0x80000 — proves the VM_BIND span GPU-side, not just the
  mmap), 512×512 texture roundtrip + 512×512 render (center + all four corners, the
  (511,511) probe ~1 MiB into the surface) through the public API, and an 8× mixed-size
  create/release churn. **All green on the TU116.**
- **`tests/tcyr/nvidia.tcyr`: `test_nv_bigbo_allocator` (+22 assertions)** — span math
  (incl. the 512×512→1 MiB case and align-at-cap identity), VA-cursor advance/exhaustion
  on a stack ctx blob, before-ioctl input guards, create-slot caps, dimension-gate
  regression.

### Fixed
- **Stale SM constant cache between dispatches** (`src/backend_nvidia_push.cyr`) — the
  bigbo gate's deep-STG probe caught a **pre-existing** silent-wrong-answer bug: mabda
  rewrites the c[0x0] param bank (output pointer at +0x160) through the CPU mapping before
  every dispatch, but the dispatch pushbuffer never invalidated the SM constant cache, so
  a second dispatch with a **different** output pointer stored through the **previous**
  pointer (no fault; every earlier gate happened to reuse the same pointer, which is why
  ~30¾h of soak never saw it). Both dispatch builders now emit
  `INVALIDATE_SHADER_CACHES_NO_WFI(CONSTANT)` (method 0x1698, imm 0x1000 — the cla0c0.h
  lineage / envytools `FLUSH.UCACHE` / NVK `{ .constant = TRUE }` encoding, emitted where
  NVK emits it) before `SEND_PCAS`. Push-stream goldens updated (44→48 / 88→92 bytes; new
  dword `0x900025A6`). HW-verified: deep-STG lands correctly, all prior gates unregressed.
- **Render-target BO sized from the draw engine's pitch, not packed pixels**
  (`src/backend_nvidia.cyr` + `native_nv_rt_pitch_bytes` in `backend_nvidia_push.cyr`) —
  the adversarial review caught that RT BOs were sized `width*height*4` while
  `native_nv_push_draw` programs the color target at the **128-aligned byte pitch**: any
  `width % 32 != 0` target rastered past its VM_BIND span (unmapped-VA MMU fault or silent
  neighbor corruption). Also **pre-existing** — a 1×8192 RT (32 KiB packed, legal under
  the old 64 KiB cap) already strode ~1 MiB past its single BO. RT creates now allocate
  `pitch * height` from the shared single-source-of-truth pitch helper both sides read;
  `NV_RT_SIZE` holds the padded size (readers row-address at pitch). HW-proven by the
  gate's new 100×256 stage: unaligned-width draw lands all four corners at pitch stride
  with pad bytes untouched.
- **`programs/nvidia_bigbo_e2e.cyr` probe array OOB** (review find, empirically
  reproduced): `var probes[5]` reserves 5 **bytes** in Cyrius, not five slots — the probe
  loop read one garbage offset and passed only because the fullscreen triangle fills the
  whole surface. Now 40 bytes, plus a comment warning off the N-elements misread.
- **Stale comments contradicted by working code** — the IMMD immediate is 13-bit
  (bits 28:16, mask 0x1FFF), not "12-bit" as two `backend_nvidia_push.cyr` comments
  claimed (pre-existing: `CT_WRITE_RGBA = 0x1111` already used bit 12);
  `nvidia_render_target.cyr`'s header no longer asserts the lifted 128×128 cap; the
  `NV_VA_BASE` comment now says size-derived spans.

### Metrics
- CPU assertions: **4958** across 18 suites, 0 failed (was 4929; nvidia.tcyr 314→343).
  NVIDIA HW gates: **9** masterless, all green on the TU116 under cyrius 6.4.64 — incl.
  the new bigbo gate's six stages. `dist/mabda.cyr` +144/−63 lines vs 4.0.6.

## [4.0.6] — 2026-07-16

**Toolchain maintenance: cyrius pin 6.4.62 → 6.4.64.** No source change — `src/` is
byte-identical to 4.0.5. The full verification sweep re-ran green on the new toolchain.

### Changed
- **`cyrius = "6.4.64"` in `cyrius.cyml`** (was 6.4.62). `lib/` re-resolved from scratch
  (`rm -rf lib && mkdir lib && cyrius deps` — 2 deps resolved, 38 locked). Smoke build,
  per-file `cyrius lint` (0 warnings × 57 files), per-file `cyrius fmt --check` (clean ×
  57 — note 6.4.64's CLI takes the file *before* the flag, `cyrius fmt <file> --check`;
  the Makefile `fmt-check` target and CI already use that form), `cyrius vet` (clean),
  and the CPU bench baseline all pass on 6.4.64.
- **Provenance-stamp refresh to the current release** — the "Written against mabda X /
  Cyrius Y" guide headers (`usage` / `integration` / `render-graph`), the
  native-migration "applicable through" line, the `[deps.mabda]` tag + `cyrius` pin in
  `docs/stdlib-integration.md`, the guides' `[deps.mabda]` snippets, the consumer example
  (`examples/stdlib-consumer/`), and the README version line + Cyrius-minimum now read
  **mabda 4.0.6 / Cyrius 6.4.64**. Historical statements (v4.0.1 deprecation dates, audit
  citations) are deliberately left at their shipped versions.
- **Toolchain cheat-sheet gains A3** (`docs/development/2026-04-30-toolchain-issues.md`) —
  the 6.4.x `cyrius fmt` arg-order trap (`--check <file>` prints usage and exits 1 for
  every file, reading as universal drift; the working form is `fmt <file> --check`),
  plus a supersession note on A2 (6.x `--check` reports via exit code, no stdout).

### Metrics
- CPU assertions: 4929 across 18 suites, 0 failed (unchanged — no source change).
  `dist/mabda.cyr` differs from 4.0.5 only by the `# Version:` header.

## [4.0.5] — 2026-07-13

**Deferral hygiene: the two NVIDIA single-BO `follow-up` comments are now tracked against a
scheduled roadmap item.** No code and no public-API change — this cut clears the last
`cyrius lint` untracked-deferral state in the tree and records the multi-BO NVIDIA surface
work as real, HW-blocked forward scope (it is implemented and verified on nouveau hardware,
which the current dev box lacks — AMD Cezanne only).

### Changed
- **`src/backend_nvidia.cyr` — the two v0 single-BO `follow-up` notes** on
  `_backend_nvidia_texture_create_2d_rgba8` and `_backend_nvidia_render_target_create_2d_rgba8`
  (surfaces capped at one 64 KiB `NV_BO_SIZE` BO, ≤128×128 RGBA8) now cross-reference the
  roadmap backlog (`see docs/development/roadmap.md`), so `cyrius lint` counts them as tracked
  rather than untracked. Comment-only; the single-BO behavior is unchanged.

### Added
- **Roadmap backlog entry "NVIDIA multi-BO / bigger-BO surfaces"** — parameterize
  `_nv_ctx_bo_alloc_bind` on a surface-derived, 64 KiB-aligned size (mirroring the AMD
  `_NATIVE_*_VA_ALIGN` path) and thread a per-object size through every VM_UNBIND / BO-release
  site. Flagged **HW-blocked**: verifiable only on a nouveau/NVIDIA GPU — the AMD path's
  64 KiB GEM_VA-alignment gotcha (3.4.2/3.4.3) is the precedent that this allocator-change
  class must be proven on hardware, not implemented blind. Bring-up runs on an NVIDIA box.

### Metrics
- CPU assertions: 4929 (unchanged — a comment/roadmap-only cut). `dist/mabda.cyr` differs
  from 4.0.4 by the `# Version:` header and the two `backend_nvidia` deferral comments.

## [4.0.4] — 2026-07-13

**JPEG asset loading (chitra 0.3.0's baseline decoder, now wired) + a provenance-stamp
refresh.** The 4.0.3 dep bump made chitra's JFIF baseline JPEG decoder available; 4.0.4
wires it into mabda's asset path as a sibling to the PNG loader, behind a new `-D MABDA_JPEG`
flag (same single `[deps.chitra]` dep — one package decodes both formats). No public-API
break: the PNG / KTX2 / DDS paths are untouched; JPEG is purely additive.

### Added
- **`gpu_texture_load_jpeg` / `gpu_texture_load_jpeg_result` and the mipped pair
  `gpu_texture_load_jpeg_mipped{,_result}`** (`src/asset_load.cyr`, `# @public`) — decode a
  baseline JFIF JPEG to canonical RGBA8 via chitra 0.3.0's `chitra_jpeg_decode_rgba8`
  (grayscale + YCbCr, 4:4:4 / 4:2:2 / 4:2:0, restart markers) and upload through the same
  HW-verified sampleable RGBA8 path the PNG loader uses. Gated on `#ifdef MABDA_JPEG` (a
  sibling to `MABDA_PNG`); without the flag the chitra call is not compiled and the loader
  reports `GPU_ERR_IMAGE_DECODE`, exactly mirroring the PNG opt-in contract.
- **JPEG in the magic-byte sniffer** — `gpu_texture_load` / `gpu_texture_load_result` now
  detect the JPEG SOI+marker prefix (`0xFF 0xD8 0xFF`, matched on the low 3 bytes since the
  4th APPn/marker byte varies) and route to the JPEG loader. No collision with PNG / KTX2 /
  DDS (none start `0xFF 0xD8 0xFF`).
- **`tests/tcyr/asset_load.tcyr`: +12 assertions** — a real 293-byte 8×8 baseline JFIF JPEG
  (ImageMagick-encoded, 4:4:4 red→blue gradient) is embedded and decoded through the mock
  backend: create-sampleable-RGBA8 at 8×8, upload 256 bytes, sniffer routing on the JPEG
  magic, garbage → `GPU_ERR_IMAGE_DECODE`, and null-ctx → 0. The suite `#define`s
  `MABDA_JPEG` alongside `MABDA_PNG`.

### Changed
- **Provenance-stamp refresh to the current release.** The "Written against mabda X /
  Cyrius Y" headers on the integration / usage / render-graph / native-migration guides, the
  `[deps.mabda]` tag and `cyrius` pin in the consumer example (`examples/stdlib-consumer/`)
  and the `stdlib-integration.md` snippet, and the README VERSION-tree line + Cyrius-minimum
  now read **mabda 4.0.4 / Cyrius 6.4.62** (they had lagged at 4.0.1 / 6.3.23 since before
  4.0.2). Historical statements ("AMD-on-wgpu deprecated **at v4.0.1**", the v4.0.1 audit
  citations, roadmap prune notes) are deliberately **left** at their shipped version — those
  record when something happened, not the current baseline.
- **Sniffer error code for a JPEG buffer without `-D MABDA_JPEG`** shifts from
  `GPU_ERR_CONTAINER_PARSE` (previously: unknown magic) to `GPU_ERR_IMAGE_DECODE` (now:
  recognized container, decoder compiled out). Both are `Err`; not a breaking change.

### Metrics
- CPU assertions: 4917 → 4929 (+12, the JPEG loader + sniffer coverage). `dist/mabda.cyr`
  grows by the four JPEG loader functions; no change to any existing bundled line.

## [4.0.3] — 2026-07-13

**Maintenance cut: toolchain pin cyrius 6.3.35 → 6.4.62 and dependency refresh (chitra
0.1.0 → 0.3.0).** No functional source change and no public-API change — the whole
build / lint / fmt / vet / test / distlib gauntlet is clean under 6.4.62 with the
refreshed deps. The only source edits are comment-level `[deps.chitra]` tag
corrections (0.1.0 → 0.3.0) in `src/lib.cyr` and `src/asset_load.cyr`. CPU
assertions unchanged at 4917.

### Changed
- **Toolchain pin `cyrius = "6.3.35"` → `"6.4.62"`** in `cyrius.cyml` (latest upstream).
  Re-resolved with `cyrius deps`. The 27-patch jump is source-transparent for mabda:
  smoke build links warning-clean, all 57 `src/*.cyr` lint clean (0 warnings; the two
  pre-existing NVIDIA multi-BO follow-up notes in `backend_nvidia.cyr` are unchanged and
  do not gate CI), `cyrius fmt --check` reports no drift, `cyrius vet` clean, and the full
  `tests/tcyr/*.tcyr` suite passes.
- **Dependency bump `[deps.chitra]` tag `0.1.0` → `0.3.0`.** chitra grew across three cuts
  since 0.1.0: 0.2.0 added 16-bit-depth PNG decode + `seen_iend`/`source_color_type`
  accessors (`ChitraImage` widened 32B → 48B, **ABI-additive** — width/height/pixels/channels
  keep their 0.1.x offsets), 0.2.1 completed the bit-depth matrix (sub-byte depths 1/2/4 +
  Adam7 interlace), and 0.3.0 added a JFIF **baseline JPEG decoder** (grayscale + YCbCr,
  4:4:4 / 4:2:2 / 4:2:0, restart markers) plus a signature-sniffing `chitra_image_decode`
  router. mabda's PNG path is **unaffected and byte-identical**: `gpu_texture_load_png*`
  still calls `chitra_png_decode_rgba8` with out-params (`&w`, `&h`), so the additive struct
  growth never crosses the mabda boundary. chitra stays a **consumer-provided** dep (not
  bundled into `dist/mabda.cyr`); its `thread` + `sankoch` stdlib transitive requirement is
  unchanged and already supplied by mabda's `[deps].stdlib`.

### Unchanged (verified)
- **`[deps.samvada]` stays at `0.4.1`** — already the latest upstream tag; the pure-Cyrius
  dbus 1.0 that would retire the libsystemd C shim is still not cut, so the `MABDA_LOGIND`
  escape hatch (CLAUDE.md / roadmap) remains in force verbatim.
- **AMD-wgpu deprecation posture** (v4.0.1) and the retired `fncall6`→struct-pack shims
  (v4.0.2) carry forward untouched.

### Available (not wired this cut)
- chitra 0.3.0 can now decode baseline **JPEG** to the same canonical RGBA8 surface PNG
  produces. mabda does **not** add a `gpu_texture_load_jpeg` in 4.0.3 — the scope of this cut
  is the dependency refresh, and the PNG loader is the only asset path wired. Wiring a JPEG
  loader (dispatch on the SOI/PNG signature, upload the RGBA8 identically) is a self-contained
  follow-up now unblocked by this dep bump.

### Metrics
- CPU assertions: 4917 (unchanged — a pin/dep refresh adds no new code path).
  `dist/mabda.cyr`: no code delta from 4.0.2 — the regenerated bundle differs only in
  its `# Version:` header line and the one `[deps.chitra]` tag comment carried in from
  `src/asset_load.cyr`.

## [4.0.2] — 2026-07-02

**Toolchain bump to cyrius 6.3.35 + retirement of the wgpu `fncall6`→struct-pack workarounds
(roadmap P1).** cyrius **6.3.26** proved the long-held "`fncall6` into extern-C wgpu is unreliable"
belief was a **misdiagnosis** — the arg-passing + 16-byte stack alignment were always correct; the
real failure was a TLS/`%fs` init problem (`-fstack-protector` C callees read their canary from
`%fs:0x28`, which faults if `%fs` isn't a glibc thread block — regardless of arg count). The wgpu
C launcher (ADR-004) already supplies glibc's `%fs`, so the direct 6-arg path is sound. **No mabda
public-API signature change**; HW-verified byte-exact on Cezanne (phase0, transfer-copy,
texture-sample, compute-e2e).

### Changed
- **Toolchain pin `cyrius = "6.3.23"` → `"6.3.35"`** in `cyrius.cyml` (latest upstream). Re-resolved
  with `cyrius deps`.
- **Four wgpu wrappers now call the natural 6-arg C signatures directly via `fncall6`** instead of
  packing args into a struct and calling `fncall2` (`src/wgpu_ffi.cyr`):
  `wgpu_command_encoder_copy_buffer_to_buffer` (slot 28), `wgpu_encoder_resolve_query_set` (slot 42),
  `wgpu_queue_write_texture` (slot 48), and `wgpu_buffer_map_sync` (slot 10). All four take only
  integer/pointer-class args — no struct-by-value, no float — so `fncall6` marshals them correctly.
  The now-disproven "fncall6 hazard" rationale comments in `wgpu_ffi.cyr` / `compute.cyr` /
  `texture.cyr` / `typed_buffer.cyr` were corrected to reference the `%fs`/TLS resolution.
- **Launcher fn-table (`deps/wgpu_main.c`)** — slots 28/42/48 now point directly at
  `wgpuCommandEncoderCopyBufferToBuffer` / `wgpuCommandEncoderResolveQuerySet` / `wgpuQueueWriteTexture`;
  slot 10's `wgpu_shim_buffer_map` async→sync bridge changed from a struct-packed arg to a natural
  6-arg signature. **fn-table slot COUNT is unchanged (67).**

### Added
- **Foreign-TLS declaration in the wgpu launcher** (roadmap P1 follow-up #2, forward-looking
  robustness). `deps/wgpu_main.c` calls cyrius `thread_local_use_foreign_tls()` once at startup
  (after `_cyrius_init` / `alloc_init`, before `mabda_main`) so any linked cyrius thread-local user
  (sigil crypto banking, patra) keeps its slots in a process-global fallback array instead of
  `arch_prctl(ARCH_SET_FS)`-clobbering the launcher's glibc `%fs` — which would wipe the stack canary
  every stack-protected wgpu callee reads. `src/lib.cyr` now includes `lib/thread_local.cyr` so the
  symbol links (the Linux `thread.cyr` path does not pull it in transitively). Idempotent no-op when
  no thread-local user is linked.

### Removed
- **`deps/wgpu_main.c` struct-packing scaffolding** — the shims `wgpu_shim_copy_buffer_to_buffer`,
  `wgpu_shim_queue_write_texture`, `wgpu_shim_resolve_query_set` and the arg-structs `WgpuCopyArgs`,
  `WgpuWriteTextureArgs`, `WgpuResolveArgs`, `WgpuMapArgs`. Slots 58 (begin_render_pass) and 64
  (copy_texture_to_buffer) **keep** their shims — those genuinely marshal struct-by-value
  descriptors, which `fncallN` cannot do.

### Fixed
- **`src/texture.cyr` cube-create dispatch arity** — `gpu_texture_create_cube` dispatched to its
  4-arg backend filler via `fncall5` (which passes `fp` + 5 args). The absent 5th arg was zero-filled
  and ignored by the 4-arg callee on ≤6.3.23, but 6.3.35's new arg-count checker flags it. Corrected
  to `fncall4`. Latent and harmless before; restores a warning-clean build.

### Migration
- **Consumers who vendor `deps/wgpu_main.c` must adopt the new launcher and rebuild.** The fn-table
  binary layout (67 pointers) is unchanged, but slots 10/28/42/48 changed target/signature — an old
  launcher paired with this mabda would mismatch at those slots (and vice-versa). Launcher and lib
  move together. Copy the updated `deps/wgpu_main.c`, recompile it, relink. Non-wgpu (native AMD /
  NVIDIA) consumers are unaffected.

### Metrics
- CPU assertions: 4917 (unchanged; the FFI change is exercised through the existing mock-fnptr
  dispatch tests + HW e2e). `dist/mabda.cyr`: −32 net lines (struct-packing removed).

## [4.0.1] — 2026-07-02

**AMD wgpu DEPRECATION — AMD-on-wgpu is deprecated (not retired). It still works by default with
a one-shot warning; consumers migrate to native AMD at their own pace.** Per the per-chipset
schedule (ADR-006 / roadmap), the AMD route through wgpu is the first to deprecate; the wgpu
binding stays for NVIDIA + Intel. The escape hatch (warn + allow) stays open during the deprecation
window — actual retirement is deferred to a future release. Consumers who want to enforce the
migration now build with `-D MABDA_AMD_WGPU_STRICT`. The paired samvada/libsystemd C-shim
retirement is also **deferred under the roadmap escape hatch**. **No public-API signature change
and no default breakage** (an AMD-on-wgpu context still succeeds).

### Deprecated
- **AMD on the wgpu path is deprecated.** When the live adapter's PCI vendor is AMD (`0x1002`) and
  `MABDA_BACKEND_KIND == BACKEND_KIND_WGPU`, `gpu_context_from_preinit` prints a one-shot
  deprecation notice to stderr and **still creates the context** (the escape hatch stays open).
  Build with `-D MABDA_AMD_WGPU_STRICT` to instead hard-reject with
  `Err(GPU_ERR_AMD_WGPU_DEPRECATED)`. **Recommended migration:** select `BACKEND_KIND_AMD` (native
  amdgpu) and ship precompiled GFX9 ISA shaders instead of WGSL. NVIDIA (`0x10DE`) / Intel
  (`0x8086`) are unaffected. Note the native-AMD path does not yet cover every wgpu feature
  (instancing `ic>1`, odd-dimension render targets are rejected) — confirm before flipping. See
  `docs/guides/native-migration.md`.

### Added
- **`src/wgpu_descriptors.cyr`** — `WGPUAdapterInfo` layout (96 B, v29) with
  `WGPU_ADAPTER_INFO_SIZE` / `WGPU_ADAPTER_INFO_VENDOR_ID_OFFSET` (80) constants, the
  `wgpu_adapter_info_vendor_id` accessor, `PCI_VENDOR_AMD`, and the `_wgpu_vendor_wgpu_deprecated`
  decision predicate. Offset **offsetof-verified** against the vendored v29 `webgpu.h`.
- **`src/wgpu_ffi.cyr`** — `wgpu_adapter_vendor_id(adapter)` helper (stack scratch +
  `wgpu_adapter_get_info`), the guard's single call site.
- **`src/error.cyr`** — `GPU_ERR_AMD_WGPU_DEPRECATED = 22` + its `gpu_err_name` entry (returned
  only under `MABDA_AMD_WGPU_STRICT`).
- **`-D MABDA_AMD_WGPU_STRICT`** — opt-in compile flag that turns the AMD-on-wgpu deprecation into
  a hard error, for consumers / CI ready to enforce the eventual retirement early.
- **`tests/tcyr/backend.tcyr`** — `test_amd_wgpu_deprecation_v401` pins the constants / decode /
  predicate; `test_amd_wgpu_deprecation_e2e` drives the real `gpu_context_from_preinit` via a mock
  fn-table (AMD → Ok + one-shot notice; NVIDIA → Ok, no notice). The strict hard-reject is a
  compile-flag build (HW/flag-gated, not in the default CPU suite).

### Changed
- **`gpu_context_from_preinit`** (`src/context.cyr`) — adds the AMD-vendorID deprecation guard on
  the wgpu fallthrough (after the adapter null-check): warn + allow by default, hard-reject under
  `-D MABDA_AMD_WGPU_STRICT`.
- **Docs** — corrected version-slip stragglers (README, CLAUDE.md, `docs/stdlib-integration.md`,
  `docs/adr/004-c-launcher-ffi.md`, `docs/architecture/overview.md`, `docs/guides/native-migration.md`):
  the AMD *route* deprecates at v4.0.1 (retirement deferred), the wgpu *binding* stays to v5.1.
  `docs/architecture/overview.md` now says three backends (NVIDIA native landed at v4.0).

### Deferred
- **samvada / libsystemd C-shim retirement** — deferred under the roadmap escape hatch. Zero mabda
  source edits; `[deps.samvada]` stays `0.4.1`, `MABDA_LOGIND` stays opt-in/off (coupling dormant).
  Forward plan: evolve the samvada dbus project into a pure-Cyrius native dbus client (SASL
  EXTERNAL + SCM_RIGHTS); mabda then swaps via a one-line tag bump. See
  `docs/audit/2026-07-02-audit.md` and the roadmap v4.0.1 status.

### Security
- **v4.0.1 audit** (`docs/audit/2026-07-02-audit.md`): FFI-offset review of the new `WGPUAdapterInfo`
  decode (the only new FFI surface) — offset 80 / size 96 confirmed by an `offsetof()` probe against
  v29 `webgpu.h`, not assumed. No new CVE surface (no new external calls; `wgpu_adapter_get_info` was
  already bound). 0 CRITICAL / 0 HIGH.

## [4.0.0] — 2026-07-01

**Third backend: a pure-Cyrius native NVIDIA path (nouveau DRM, Turing/SM75) — compute,
textures, render, and present, all reachable through the backend-agnostic public API and
HW-proven on a GeForce GTX 1660 SUPER (TU116).** v4.0 closes the NVIDIA arc: the NVIDIA
backend fills every public slot the AMD/wgpu backends do (v0 compute → v1 textures → v2
render → v3 surface/present) with **no public-API change** — the load-bearing v3.0
backend-abstraction bet holds across a second native driver, no libdrm, no C shim (ioctls go
straight through `syscall(SYS_IOCTL)`; KMS reuses the generic `backend_native_kms.cyr`, only
the card-node opener is nouveau-specific). The whole compute→textures→render→present chain
ran on real silicon, then burned in **~30¾h across three `nvidia-native` soak runs** (1h + 6h
+ ~23h45m, ~8.69M dispatches on the long run) with **RSS dead-flat and dmesg Δ=0** (no GSP-RM
Xid). The wgpu path stays as a coexistence window; the AMD wgpu path + libsystemd retire at
4.0.1.

### Added
- **Native NVIDIA backend (nouveau DRM, pure Cyrius)** — six modules now shipped:
  `backend_nvidia_nouveau.cyr` (nouveau ioctl foundation, reuses the AMD render-node openers),
  `backend_nvidia_sass.cyr` (SM75 SASS VS/FS + SPH), `backend_nvidia_push.cyr` (pushbuffer /
  clc597 draw encoder from the NVK-capture decode), `backend_nvidia_qmd.cyr` (compute QMD),
  `backend_nvidia_tex.cyr` (TIC/TSC textures + GPU sampling), and `backend_nvidia.cyr` (slot
  fillers, `gpu_context_new_native_nvidia`, and the v3 surface slots 176..208 for
  configure/acquire/present/release).
- **`gpu_render_*` and `gpu_surface_*` on NVIDIA** — the public render + present APIs route to
  the nouveau path with the same signatures as AMD/wgpu (`gpu_surface_configure_native_kiosk`
  / acquire / present / release drove a real HDMI monitor: live modeset + a vsync-locked
  double-buffered `PAGE_FLIP` animation, clean console restore).
- **`--workload=nvidia-native` / `--workload=nvidia-present` soak** (`scripts/soak.sh`) — the
  NVIDIA analogue of the AMD rc.3/rc.4 gates, with a driver-aware dmesg watch
  (`nouveau|drm|Xid|GSP`) so a GSP-RM Xid fault trips the detector like an amdgpu ring TDR.

### Changed
- **`cyrius.cyml` `[lib].modules`** — the six `backend_nvidia*.cyr` modules are inserted after
  `backend_native_kms.cyr` (matching the `src/lib.cyr` include order), so `cyrius distlib` now
  bundles the NVIDIA backend into `dist/mabda.cyr` (previously source-only — consumers building
  against the dist could not reach the nouveau path).
- **`src/context.cyr` `gpu_context_from_preinit`** — adds the compile-time
  `MABDA_BACKEND_KIND == BACKEND_KIND_NVIDIA` routing branch (→ `gpu_context_new_native_nvidia()`,
  `preinit_ptr` ignored), mirroring the existing AMD branch. This branch and the dist bundling
  landed together so the bundled `gpu_context_from_preinit` resolves the nouveau constructor.
- **`dist/mabda.cyr`** regenerated at v4.0.0 (now ~26.4k lines) — includes the NVIDIA backend.

### Fixed
- **`scripts/soak.sh`** — `fmt_elapsed`'s ≥1-day branch passed both arithmetic expansions in a
  single quoted string (`printf "%dd%dh" "$((..)) $((..))"` → one arg `"1 0"`), so `printf`
  failed (`invalid number`) and, under `set -euo pipefail`, aborted the run at its final
  checkpoint. This crashed the 24h soak's close-out (the GPU workload itself was flawless for
  the full 23h45m) and would have crashed every 72h-window checkpoint. Fixed to two quoted args.
- **`src/texture.cyr`** (audit M1) — `texture_upload_rgba8` now caps `width`/`height` at
  `MABDA_MAX_TEXTURE_DIM_2D` (8192, the same ceiling the create paths use) instead of
  `0x7FFFFFFF`, so `width*height*4` can no longer overflow i64 and `width*4` can no longer
  overflow the u32 `bytes_per_row`. Restores the cross-backend dimension contract.
- **`src/backend_native.cyr`** (audit M2/M3) — the native buffer-create and all four
  texture-create slots now reclaim the just-reserved texture VA (`native_ctx_free_texture_va`,
  LIFO) on BO-create / va-map failure, mirroring `_native_shader_compile_spirv`. Without this a
  transient ioctl failure permanently advanced the forward-only 2 GiB VA cursor.
- **`src/context.cyr` + `src/backend_native.cyr`** (audit L1/L2) — corrected stale struct-size
  comments: the `GpuContext` header now says 176 bytes (matching `GPU_CONTEXT_SIZE`, was 168),
  and `native_render_handles_write` documents its 32-byte quad (was "24-byte triple" — the
  helper has written four u64 fields since the v3.2 TS.5 `tex_h` addition).

### Security
- **v4.0 audit** (`docs/audit/2026-07-01-audit.md`): **0 CRITICAL / 0 HIGH.** The newly-bundled
  NVIDIA backend surface — the release's headline new-to-dist code — audited **clean (zero
  confirmed findings)**. All 5 prior ship-blockers + 10 deferrals regression-confirmed still
  FIXED. Adversarial verification confirmed 9 / dropped 9 candidate findings; the 3 confirmed
  MEDIUM (texture upload overflow; VA leak on native buffer/texture create failure) + 2 doc-LOW
  were all **pre-existing (AMD/wgpu/core, not v4.0-introduced) and are fixed in this release**
  with CPU regression assertions (see Fixed). CVE sweep: nouveau `CVE-2026-46006` NOT_APPLICABLE
  (modern explicit-VA push); the two APPLICABLE amdgpu CVEs (`CVE-2026-46220`, `CVE-2026-43237`)
  are kernel-side and mabda is already defensive — deployment advisory: run the native AMD path
  on a patched amdgpu kernel.

### Metrics
- **CPU assertions: 4901** across 18 domain suites (0 failed), of which **314** are the NVIDIA
  suite (`tests/tcyr/nvidia.tcyr`); +9 this release are the M1/M2/M3 audit-fix regression tests.
  Full sweep + smoke build + `cyrius distlib` diff-clean.
- **src modules: 57** (6 NVIDIA). Dist bundle ~26.4k lines.

### Next
- **4.0.1** — retire the AMD wgpu path + libsystemd (samvada's C shim); NVIDIA + AMD native
  become the shipping backends.
- **N9** — in-tree SPIR-V→SASS compiler (the NVIDIA analogue of the GFX9 compiler), so
  consumers ship one shader form; deferrable to v4.1.
- **Six-consumer regression sweep** (soorat, rasa, ranga, bijli, aethersafta, kiran) against
  the new bundle — Tier 2 ship work.

## [3.4.5] — 2026-06-28

**Gate the optional external integrations (samvada/logind, chitra/PNG) behind compile
flags so a build WITHOUT those deps has no undefined-fn reference.** Cyrius v6.3.2 makes a
reachable undefined-fn call a hard error by default; a fold/consumer that includes mabda
but does not pull `[deps.samvada]` / `[deps.chitra]` previously got reachable undefs to
`samvada_session_*` / `chitra_png_decode_rgba8`. These integrations were already designed
as best-effort ("logind when the dep is present"), so they are now compiled in only under
their opt-in flag — matching the existing graceful-degradation contract.

### Changed
- **`src/surface_v3.cyr`** — `gpu_surface_configure_native_logind` body is guarded
  `#ifdef MABDA_LOGIND`; without the flag it returns 0 ("no card available" — the exact
  pre-existing `fd < 0` degrade path), so `surface.tcyr`'s `_uninit_samvada` assertions
  (expect 0) are unchanged.
- **`src/backend_native.cyr`** — the `samvada_session_release_device` cleanup is guarded
  `#ifdef MABDA_LOGIND` (the enclosing `master_owned != 0` block is only ever entered on the
  logind path, so it is dead at runtime when the flag is off).
- **`src/asset_load.cyr`** — the two `chitra_png_decode_rgba8` calls
  (`gpu_texture_load_png_result` + `_mipped`) are guarded `#ifdef MABDA_PNG`; without the
  flag the load reports a normal `GPU_ERR_IMAGE_DECODE` (the existing decode-failure path).
- **`tests/tcyr/asset_load.tcyr`** — opts in with `#define MABDA_PNG` (AL.5 decodes a real
  PNG via the resolved `[deps.chitra]`).

### Notes
- Default build behavior: logind/PNG are **opt-in** — enable with `-D MABDA_LOGIND` /
  `-D MABDA_PNG` plus the corresponding `[deps]`. Manifest deps remain required for mabda's
  own build/tests (which exercise both paths). The full suite stays green (259/226/73/17, 0
  failed). No public-API change.

## [3.4.4] — 2026-06-20

**P(-1) scaffold-hardening pass — security audit (clean), refactor/optimization review, CVE
sweep.** A pre-feature-arc hardening pass over the v3.4.x code (3.4.0 arrays/cubes, 3.4.1 BC tiled
arrays, 3.4.2 RT allocator, 3.4.3 `va_map` sweep + render-graph changes). The security audit found
**0 real defects** (every dimension-finder candidate verified false-positive against source); the
refactor/optimization review found the codebase lean (0 dead code). The one code change is a
docs-correctness fix; the one external item is a kernel-CVE deployment advisory.

### Security
- **Audit clean: 0 CRITICAL / 0 HIGH / 0 real-MEDIUM** on the v3.4.x code. Five dimension-finder
  candidates (DDS mip-offset accumulation, DDS/KTX2 `layers*faces` overflow, SPIR-V `id_bound*rec`
  memset, KTX2 per-image modulo, PNG `w*h*4`) were each **verified false-positive** — the finders
  mis-read check ordering or cap values (e.g. `arraysize ≤ 256` so `layers*faces ≤ 1536`; the
  SPIR-V `id_bound > cap` check precedes the memset; the PNG path validates dims ≤ 8192 before the
  multiply). Prior ship-blockers (the 2026-06-19 KTX2 `byteOffset` overflow CRITICAL, the
  2026-06-14 HIGH-1/2/4 + MED-1) regression-confirmed still fixed. Full writeup:
  `docs/audit/2026-06-20-audit.md`.
- **CVE sweep (2026-04-30 → window).** wgpu/WebGPU: clean (wgpu-native v29, Vulkan-forced; the
  in-window Dawn/PowerVR WebGPU CVEs are separate stacks). amdgpu/DRM: several in-window kernel CVEs
  touch ioctls mabda drives (notably **CVE-2026-43237**, GEM_VA stale-fence, CVSS 7.8) — **all
  kernel-side**; mabda submits well-formed payloads and cannot fix them in-tree. **Deployment
  advisory:** run mabda's native AMD path on a patched amdgpu kernel. The one userspace code-pattern
  flagged (`CVE-2026-46006`-class 32-bit `offset`/`pitch` overflow) was swept — mabda uses 64-bit
  VA/size arithmetic and the KMS 32-bit FB fields are bounded by the 16384 dim cap (`bo_size ≤
  1 GiB`); no wrap found.

### Fixed
- **Stale/misleading IB-staging comments** in `backend_native.cyr`. `native_compute_dispatch_cached_
  timeline` and `native_render_dispatch_timeline` carried an "MVP caveat … R.5 lifts this" comment
  describing the shared-IB single-in-flight limitation as still-future — but R.5 (per-node IB
  staging) shipped in 3.2.14 and both functions already stage into the active IB slice
  (`native_ctx_ib_active_va`). Comments corrected to describe the live slot-partitioned behavior +
  the slot-advance contract (found by the refactor review).

### Changed
- Toolchain pin **6.2.30 → 6.2.31**.

### Notes
- The refactor/optimization review found the codebase lean: 0 dead code, perf adequate for the
  documented scales (the render-graph O(n²) toposort is fine for dozens-of-nodes graphs; Cyrius has
  no hash tables). The duplication candidates (bo_list/validation/VA-lifecycle sequences across the
  native dispatch + create paths) were **deliberately not extracted** — those are HW-verified paths
  and the codebase favors explicit, auditable code over abstraction; deduping them would trade
  clarity + regression risk for modest line savings. No struct-size or API change; suite stays 4578.

## [3.4.3] — 2026-06-20

**Render-graph v2.5.x follow-ups + the tracked 3.4.2 `va_map` consistency sweep.** Clears the
four long-parked v2.5.x render-graph follow-ups (out-of-order toposort, resource-aliasing planner
activation, per-node debug scopes, DOT visualizer) and extends the 3.4.2 render-target 64 KiB
`va_map` fix across every native allocation path. Smallest-risk-first, each bite verified before
the next; the va_map sweep is HW-verified on Cezanne.

### Fixed
- **Native `va_map` EINVAL on arbitrary texture/buffer sizes (the tracked 3.4.2 follow-up).** 3.4.2
  rounded only the *render-target* BO + `GEM_VA` span to 64 KiB; every other native `gem_va_map`
  create path (buffers, 2D / fmt / mipped / sampleable / layered textures, shader ISA, tiled
  staging) still rounded to 4 KiB (or passed a raw size), so an arbitrary non-64-KiB-aligned
  texture/buffer hit the same `EINVAL (-22)` the RT bug did — latent because the in-tree tests use
  64-KiB-aligned sizes. All paths now round the BO + map + release span to 64 KiB
  (`_NATIVE_TEXTURE_VA_ALIGN`); the stored SIZE field stays **logical** (the native texture-write
  contract is `n == SIZE`, and buffers expose their size to consumers), and each release rounds the
  logical SIZE the same way to unmap the exact mapped span (`align_up` is the mapped span for
  logical SIZE and idempotent for the few paths that store a rounded size — never over-unmaps). HW-
  verified on Cezanne (`native_texture_alloc_e2e`: a 1260×682 texture + a 100000-byte buffer with a
  logical-bound write at offset 99000 + a mipped chain, all previously EINVAL).
- **Render-graph toposort silently mis-ordered cross-inserted dependencies.** The v2.5 Kahn build
  only counted an edge when the writer was *inserted before* the reader, so a programmatic consumer
  that built a graph with a reader inserted before its writer got a wrong (or falsely cyclic) order.
  `rg_build` now derives an edge for **any** (writer writes R, reader reads R) pair independent of
  insertion order — both the in-degree count and the Kahn drain scan all nodes — so any insertion
  order toposorts correctly. In-order graphs are a strict subset (identical edge set, identical
  result); true cycles are still rejected.

### Added
- **`rg_to_dot(g, out_buf, out_cap)` — graphviz DOT export** (v2.5.x follow-up). Pure-CPU dump of
  the graph's nodes (labelled with kind + queue affinity) and writer→reader dependency edges
  (cross-queue edges dashed, since they become `gpu_queue_barrier`s); bounds-checked into a
  caller-owned buffer, returns bytes written or `-1` on overflow/null. No GPU.
- **Per-node debug scopes in `rg_execute`** (v2.5.x follow-up). Each node's encoding is wrapped in
  `debug_push(node.label)` / `debug_pop` so GPU profilers (RenderDoc / RGP / PIX) show the graph
  structure. The `debug_*` fns stay no-op stubs until the encoder debug-group FFI lands in a
  coordinated launcher change (adding fn-table slots would force every consumer to rebuild
  `deps/wgpu_main.c`); the wrapping is in place and harmless until then. Tracked in the roadmap.
- **Resource-aliasing planner activation** (v2.5.x follow-up). With `rg_aliasing(g, 1)` set,
  `rg_build` now auto-runs the interval-coloring planner so each transient's reuse offset is
  computed + stored + queryable via `rg_transient_offset` immediately after build (no separate
  `rg_plan_aliasing_stats` call). The render graph does **not** own resource binding (consumers
  build their own bind groups), so it cannot transparently share a backing allocation — the offsets
  are the reuse **plan** a consumer applies to its own backing store (sub-allocating disjoint-
  lifetime transients into one allocation of `aliased_bytes`). Fully-transparent backing reuse needs
  a native transient subsystem — tracked as its own future arc.
- HW + CPU coverage: `native_texture_alloc_e2e` (HW), `test_native_va_map_64k_sweep_rounding`,
  `test_rg_to_dot_*` (4), `test_rg_build_out_of_order_*` + `test_rg_build_cycle_still_detected` (3),
  `test_rg_build_aliasing_flag_auto_plans` + `test_rg_build_no_aliasing_no_autoplan`.

### Changed
- Toolchain pin **6.2.29 → 6.2.30**.

### Metrics
- CPU suite **4540 → 4578** assertions; **17** domain test files, **51** `src/` modules (unchanged —
  the changes edit `backend_native.cyr` + `render_graph.cyr` in place; no struct-size growth, so no
  test ctx-buffer churn). One new HW program (`native_texture_alloc_e2e`).

### Next
- The render-graph v2.5.x follow-up list is cleared. Tracked future work: the encoder debug-group
  FFI (makes the per-node debug scopes visible in profilers, needs a coordinated launcher change),
  and fully-transparent aliasing backing reuse (a native transient subsystem). 3.4.4 is the P(-1)
  scaffold-hardening pass.

## [3.4.2] — 2026-06-19

**Render-target allocator fixes surfaced by the `puka` Wayland-terminal integration**
(first consumer to allocate a *window-sized* render target), both HW-verified on Cezanne,
plus the resolution of two tracked issues. The in-tree render e2e only ever allocated a
256×256 RT, so both bugs were latent until a real window size hit them.

### Fixed
- **Native render-target `va_map` EINVAL for non-64 KiB-aligned sizes.**
  `gpu_render_target_create_2d_rgba8` handed the raw `width*height*4` BO size straight to
  `DRM_IOCTL_AMDGPU_GEM_VA`, which rejects (`EINVAL -22`, squashed to `GPU_ERR_OTHER`) any
  span that is not 64 KiB-aligned — i.e. most real window sizes (e.g. **1260×682**, 3360 KiB,
  rem 29408 B). "Nice" sizes (256², 1024², 2048²) happened to be aligned and masked it.
  `native_rt_create_2d_rgba8` now rounds the BO + VA-map span up to 64 KiB (`_native_align_up(
  …, _NATIVE_RT_VA_ALIGN)`); the same rounded value threads through create, map, the
  failure-path release, AND `NATIVE_RT_FIELD_SIZE` so release unmaps the exact span. The PM4
  extent/scissor/epitch registers use logical width/height (never the BO size), so the padding
  does not change the rendered extent. Filing:
  `docs/development/issues/archived/2026-06-19-native-rt-vamap-64kib-align-einval.md`.
- **Second live render target collided on a single fixed VA.** The RT VA was hardcoded at
  `_NATIVE_RT_VA_BASE`, so creating a 2nd render target before releasing the 1st mapped the
  *same* VA → `GEM_VA EINVAL`. Added a **per-context RT VA bump cursor** at `ctx+168`
  (`GPU_CONTEXT_SIZE` 168 → 176), mirroring the texture VA allocator: `native_ctx_alloc_rt_va`
  hands out distinct 64 KiB-aligned VAs from a widened **256 MiB** RT region (was a single fixed
  VA; the next region up — the staging VA — sits ~752 MiB above, so the bump cannot reach it),
  with `native_ctx_free_rt_va` LIFO rollback on a create error. The bump never reclaims on
  steady-state release (mabda's bump-leak model, same as textures).

### Added
- **`native_rt_alloc_e2e` (HW-verified on Cezanne).** Creates a 1260×682 RT (exercises the
  64 KiB rounding) plus a 2nd live RT (exercises the per-context VA bump), asserts distinct VAs
  at the expected bump offset, the 64 KiB-rounded stored size, and a GTT sentinel write/read
  across the full span. `make test-native-rt-alloc-e2e`.
- CPU regressions in `native.tcyr` (`test_native_rt_bo_size_64k_rounding`,
  `test_native_rt_va_bump_distinct`) + a `+168 rt_va_next` offset pin in `backend.tcyr`
  (`test_gpu_context_size_extended_to_176`).

### Changed
- `GpuContext` 168 → **176 B** (`+168 rt_va_next` RT VA cursor; native-only, zero on wgpu).
  In-tree stack `var ctx[168]` test buffers grown to `[176]` across queue/render/texture/
  asset_load/backend/native suites.

### Investigated — no code change
- **`duplicate fn 'color_rgb'` build warning** (flagged in the same `puka` filing) is **not a
  mabda bug**. mabda defines `color_rgb` exactly once (no Cyrius-stdlib `color_rgb` exists); the
  warning is a *consumer-side* name collision — `puka` defines its own `fn color_rgb` (a terminal
  truecolor packer) alongside `dist/mabda.cyr`, so the v5.7.9+ parser warns "last definition
  wins". mabda's `color_rgb` is documented `@public` API, so renaming it would be a breaking
  change in the wrong direction; the squatting consumer should rename its helper (the patra
  `json_build → patra_json_build` precedent). Left as-is.
- **`cyim 1.1.4` regex-pattern issue** (`docs/development/issues/archived/2026-04-28-cyim-regex-
  pattern-error.md`) no longer reproduces — the tool advanced to **1.7.3** (the upstream repo shows
  explicit regex-engine fixes) and the original `--grep`/`--replace` repro commands now run
  clean. Marked resolved; nothing to file.

### Metrics
- CPU suite **4522 → 4540** assertions (the two RT regressions + the +168 offset pin); **17**
  domain test files (unchanged). 51 `src/` modules (unchanged — the fixes edit `context.cyr` +
  `backend_native.cyr` in place). One new HW program (`native_rt_alloc_e2e`).
- Toolchain pin **6.2.29** (unchanged from 3.4.1).

### Next
- v3.4 arc remains fully landed. The `native_*_create` texture/staging va_map paths pass today
  only because their sizes happen to be 64 KiB-aligned; a consistency sweep to round them like
  the RT path is a tracked low-priority follow-up. multi-dim grid + `id_bound`≤128 compiler
  limits still to be raised.

## [3.4.1] — 2026-06-19

**v3.4.1 backlog — the three items deferred from 3.4.0, all landed.** Native compressed
(BC) tiled arrays, wgpu draw-time layer selection, and the first-consumer (attn11)
`F64_*`↔`math` stdlib symbol collision. Two are HW-verified on Cezanne; the third unblocks
attn11's GPU integration.

### Fixed
- **`F64_HALF` / `F64_TWO` collided with the Cyrius `math` stdlib** (the **attn11** block —
  first consumer that also deps `math`). `src/color.cyr`'s two runtime-init constants shadowed
  the stdlib's compile-time `F64_HALF`/`F64_TWO`; "last definition wins" silently zeroed a
  consumer's f64 math (NaN on the non-GPU path). Renamed to **`MABDA_F64_HALF` / `MABDA_F64_TWO`**
  (defs + init + all usages); `dist/mabda.cyr` now exports zero standalone `F64_HALF`/`F64_TWO`, so
  a consumer of both `math` and `lib/mabda.cyr` no longer collides. The other `F64_*`
  (`F64_0`/`F64_1`/`F64_255`/`F64_LUM_*`/`F64_CB_*`) don't shadow `math` and are unchanged. Filing:
  `docs/development/issues/archived/2026-06-19-f64-half-two-collide-with-math-stdlib.md`.

### Added
- **AA.3c — wgpu draw-time layer selection (HW-verified on Cezanne via wgpu/Vulkan).**
  `gpu_render_pass_bind_texture_layer` now works on **both** backends. The wgpu draw stages a
  16-byte uniform buffer + builds a 3-entry bind group (texture@0, sampler@1, layer-uniform@2) via
  the new `wgpu_texture_layer_bind_group_descriptor`; the consumer's array/cube WGSL reads
  `@binding(2)` as the `textureSample` array_index. wgpu `bind_for_sample_layer` slot wired (was
  NOT_IMPLEMENTED). `wgpu_array_layer_select_e2e`.
- **AA.4 — native compressed (BC) tiled arrays (HW-verified on Cezanne).** BC1/3/4/5/7 2D array
  textures: tiled per-slice (SW_64KB_S), uploaded + sampled per slice. An AA.4a research workflow
  established that 64KB_S is a **2D** swizzle, so each slice is an independent 64KiB-aligned 2D
  tiling — slice k at `base + k*tiled_size` (no addrlib port). Extends the single-slice TS.7 tiled
  path: `_native_create_layered_sampleable` branches compressed → tiled; the SDMA tiled copy +
  packet builder take a `slice` param; `write_layer_level` routes tiled uploads to a per-slice L2T.
  BC array `.dds`/`.ktx2` flow through the 3.4.0 loaders unchanged. `native_bc_array_e2e`
  (BC1 2-slice array, both slices pixel-correct). Suite 4494 → 4522.

### Changed
- Toolchain pin 6.2.28 → **6.2.29**.

## [3.4.0] — 2026-06-19

**Array textures + cubemaps — Phase AA (AL-ARRAY), HW-verified end-to-end on Cezanne.**
The v3.3 DDS/KTX2 loaders parsed `arraySize`/`faceCount`/`layerCount` and failed loud; v3.4
makes them real. **2D array textures** and **cubemaps** now create, upload per layer/face, sample,
and load from `.dds`/`.ktx2` — on **both** backends (native AMD + wgpu) — all additively (no
existing consumer call signature changes). Native arrays sample via an `image_load DA=1` + slice
VADDR; native cubes via `image_sample DA=1` with an `(s, t, FACEID)` VADDR (the HW finding: GFX9
takes a face *index*, not a raw direction — the consumer derives it via `v_cube*`); wgpu uses
2DArray/Cube views + `texture_2d_array`/`texture_cube` WGSL. The loaders flip their array/cube
rejects to per-image uploads with the 3.3.0 overflow-safety audit carried forward (the per-image
split now has both divisor and multiplier from untrusted headers). **HW-verified on Cezanne**: native
array sample (`RT[x,y]==array[layer,x,y]`), native cube sample (`RT==face[faceid]`), wgpu array +
cube sample, and the data-ordering capstone (`native_array_cube_load_e2e`: real KTX2 array+cube
files load with file image k landing in backend slice k). Nothing silently dropped — see
`docs/archive/punchlists/3-4-punchlist.md`.

### Added — Phase AA (array textures + cubemaps)
- **AA.0 — API + slots.** `gpu_texture_create_2d_array(ctx,w,h,fmt,layers)` /
  `gpu_texture_create_cube(ctx,size,fmt,mip_count)` / `gpu_texture_write_layer_level(ctx,tex,layer,
  level,src,n)` / `gpu_render_pass_bind_texture_layer(...,layer)` + `gpu_caps_native_texture_array`
  / `_cube`. 4 new Backend slots (`BACKEND_SIZE` 296→328); `MABDA_MAX_TEXTURE_ARRAY_LAYERS = 256`;
  a `slice_count` field on the NativeTexture (`+60` pad, is-cube flag in bit 31).
- **AA.1/AA.2 — native 2D arrays.** `native_gfx9_image_descriptor_typed` (T# `TYPE` 2D→2D_ARRAY/CUBE,
  `DEPTH`=slice−1; the plain 2D builder is now a byte-identical wrapper); LINEAR per-slice create +
  upload; the array `image_load` FS (`DA`, 3rd VADDR = layer from the descriptor tail). HW-verified.
- **AA.3 — wgpu 2D arrays.** `depthOrArrayLayers` + 2DArray view + writeTexture `origin.z`; a
  `texture_2d_array` WGSL FS. HW-verified (wgpu via Vulkan, same Cezanne silicon).
- **AA.5 — cubemaps (both backends).** Native cube = a 6-slice array (TYPE=CUBE); the cube
  `image_sample` FS (`(s,t,faceid)`); a cube-aware bind auto-selects `unnorm=0`. wgpu cube
  (Cube view + `texture_cube` WGSL, direction-sampled). HW-verified.
- **AA.6 — DDS/KTX2 array+cube loaders.** `_asset_per_image_size` (overflow-safe per-image split);
  KTX2 (mip-outer/image-inner) + DDS (surface-major) flip their array/cube rejects to per-image
  `write_layer_level`; cube-array, array>MAX, mipped-multi-image, partial-cube all rejected loud.
- **AA.7a — data-ordering HW capstone.** `programs/native_array_cube_load_e2e.cyr` +
  `tests/assets/load_array4_32.ktx2` / `load_cube_32.ktx2`.
- **Tests**: array/cube create+dispatch+guards, the typed-descriptor + FS byte oracles
  (llvm-mc-verified), the per-image-size + loader-orchestration suites — asset_load 138→172,
  native + backend grown; total CPU asserts **4276 → ~4500**.

### Changed
- `gpu_caps_native_texture_array` / `_cube` → **1** (HW-verified). Toolchain pin 6.2.23 → **6.2.28**.

### Security
- The array/cube loaders extend the untrusted-input parsers; the new per-image offset math carries
  the 3.3.0 overflow-safety audit forward (div-by-zero + divisibility guards; the level span is
  bounds-checked overflow-safely, so each per-image offset is in-bounds by construction).
  Adversarially reviewed before the cut — see `docs/audit/2026-06-19-asset-loading-audit.md`.

### Deferred to 3.4.1 (tracked, not dropped)
- **AA.4** native compressed/tiled arrays (BC-only, addrlib-gated); **AA.3c** wgpu draw-time layer
  selection; and the **`F64_HALF`/`F64_TWO` ↔ `math` stdlib collision** (the attn11 block — namespace
  to `MABDA_F64_*`, filing `docs/development/issues/archived/2026-06-19-f64-half-two-collide-with-math-stdlib.md`).

## [3.3.0] — 2026-06-19

**Asset loading — Phase AL, opens the v3.3 arc; native PNG path HW-verified on Cezanne.**
mabda could create + upload textures but had no way to ingest a *container* — a `.dds`/`.ktx2`
GPU-texture file or a `.png` image. v3.3 adds a backend-agnostic asset-loading layer
(`src/asset_load.cyr`): parse the container header (bounds-checked against attacker-controlled
input), map its format to a `MABDA_TEXFMT_*` id, gate it against the active backend's capabilities,
create a texture, and upload each level. **DDS** (FourCC DXT1/3/5 + the modern DX10/DXGI path) and
**KTX2** (uncompressed subset) are parsed in-tree (no external dep — the blocks are already
GPU-ready); **PNG** is CPU-decoded by a new pure-Cyrius sibling package, **chitra** (`[deps.chitra]
tag="0.1.0"`), then uploaded as RGBA8. A magic-byte sniffer (`gpu_texture_load`) routes any of the
three by leading bytes. **HW-verified end-to-end on Cezanne** (`programs/native_load_png_e2e.cyr`): a
real 64×64 `.png` is read from disk, decoded by chitra, uploaded into a native sampleable RGBA8
texture, sampled through the public render path, and pixel-verified `RT[x,y] == decoded PNG[x,y]`.
Arrays/cubemaps are parsed-and-rejected-loud (real support is v3.4 / Phase AL-ARRAY); KTX2
supercompression (BasisLZ/Zstd/ZLIB) fails loud (no decoder); native *sampling* of compressed mips
awaits the tiled compressed-mipped path (linear storage/upload ships now). Nothing silently dropped —
see `docs/archive/punchlists/3-3-punchlist.md`.

### Added — Phase AL (asset loading)
- **AL.0 — format mapping** (`src/asset_format.cyr`): `mabda_texfmt_from_vk_format` (KTX2 VkFormat)
  and `mabda_texfmt_from_dxgi_format` (DDS DX10) → `MABDA_TEXFMT_*`, plus `mabda_{vk,dxgi}_format_is_srgb`.
  Numbers pinned against Vulkan-Headers `vulkan_core.h` + the system `dxgiformat.h` (a wrong number is
  a silent-wrong load). sRGB variants collapse to the UNORM id but the sRGB-ness stays *queryable*
  (documented, detectable — never silent); SNORM/SFLOAT/BC2/ETC2-R8G8B8A1 have no faithful id and
  return -1 (fail loud).
- **AL.1 — per-mip-level upload**: `gpu_texture_write_level(ctx, tex, level, src, n)` +
  `BACKEND_SLOT_TEXTURE_WRITE_LEVEL` (both backends); native `native_tex_level_offset` /
  `native_tex_chain_size` (format-aware, RGBA8 byte-identical to the existing mip math).
- **AL.2 — generalized mipped create**: `gpu_texture_create_2d_fmt_mipped(ctx, w, h, fmt, mip_count)`
  + `BACKEND_SLOT_TEXTURE_CREATE_2D_FMT_MIPPED` — a mip chain of any `MABDA_TEXFMT_*` (RGBA8 +
  BC/ETC2/ASTC families), caps-gated on wgpu. The wgpu mipped-texture struct gained `fmt@28` so
  `write_level` is format-aware (RGBA8 path stores 0 = RGBA8, both paths agree).
- **AL.3 — DDS loader**: `gpu_texture_load_dds` / `_result` + `_dds_parse` (magic, bounds-checked
  124-byte header; DXT1→BC1/DXT5→BC3, **DXT3/BC2 fail loud**; DX10/DXGI with sRGB capture; legacy
  + DX10 cubemap/array rejected). New `GPU_ERR_CONTAINER_PARSE = 21`. The caps-on-ctx gate
  `gpu_ctx_supports_format(ctx, fmt)` (backend-routed: native BC-only cap vs wgpu adapter-detect)
  runs before create.
- **AL.4 — KTX2 loader**: `gpu_texture_load_ktx2` / `_result` + `_ktx2_parse` (12-byte identifier as
  masked u32s, bounds-checked header, **supercompression gated**, **cube/array rejected**, level-index
  walk with the scheme-0 size invariant + overlap/truncation checks).
- **AL.5 — PNG via chitra**: `[deps.chitra] tag="0.1.0"` (+ `thread`/`sankoch` stdlib deps for
  chitra's inflate/crc32); `gpu_texture_load_png` / `_result` (decode → `create_2d_sampleable` +
  `write`) and `gpu_texture_load_png_mipped` (+ `generate_mipmaps`; wgpu's not-implemented surfaced
  via Err, native generates). Decode failure → `GPU_ERR_IMAGE_DECODE`.
- **AL.6 — sniffer + HW e2e**: `gpu_texture_load` / `_result` magic-byte dispatch (PNG/KTX2/DDS;
  unknown → `CONTAINER_PARSE`). `programs/native_load_png_e2e.cyr` + `tests/assets/load_test_64.png`
  + `make test-native-load-png-e2e` (HW-gated, Cezanne).
- **Tests**: a new `tests/tcyr/asset_load.tcyr` (the **17th** domain suite) — 138 asserts covering
  format mapping, both parsers' fixtures + reject paths, the caps gate, mock-backend load
  orchestration for all three formats, and the sniffer routing.

### Changed
- **Format-map unmapped sentinel is now -1, not 0** (`asset_format.cyr`): `MABDA_TEXFMT_RGBA8 == 0`
  collided with "0 = unmapped", which would have silently rejected RGBA8 containers (DDS DX10 dxgi 28,
  KTX2 vk 37/43). The map fns return -1 for unmapped; loaders reject on `fmt < 0`. (Caught during AL.4
  cross-format work, fixed at the source, RGBA8-via-container tests added.)
- **`BACKEND_SIZE` 280 → 296** (two new texture slots: write-level @280, fmt-mipped create @288).
- **New stdlib deps**: `thread` + `sankoch` (chitra's transitive deps — its bundle excludes its own
  stdlib deps, mabda provides them). **Consumers of mabda's dist must likewise add `[deps.chitra]` +
  `thread`/`sankoch`** (the established samvada-style transitive-dep pattern).

### Security
- The DDS/KTX2 parsers consume **untrusted input** (attacker-controlled bytes + claimed length).
  Every read off the buffer is bounds-checked against `len` before use; the KTX2 level-index walk
  validates each `byteOffset`/`byteLength` (in-bounds, past the index, exact level size) before
  `write_level`; the 12-byte KTX2 identifier is read as masked u32s (no sign-extension mis-validate).
  Adversarially reviewed before the cut — **1 CRITICAL found + fixed**: a KTX2
  level-index `byteOffset` signed-overflow (`boff + blen` wraps negative for
  `boff` near i64_max, defeating the truncation guard → OOB read in
  `write_level`); fixed to the overflow-safe `boff > len - blen` + regression
  test. See `docs/audit/2026-06-19-asset-loading-audit.md`.

## [3.2.14] — 2026-06-19

**Render-graph multi-queue scheduling — Phase R, HW-verified on Cezanne; closes the v3.2.x arc.**
The v2.5 render graph executed single-submit (one wgpu encoder, one queue submit) — correct, but it
left the native backend's independent GFX/COMPUTE/DMA rings idle. Phase R makes the render graph
**multi-queue aware on native and serialized-equivalent on wgpu**: a node declares a queue affinity,
the scheduler buckets nodes into per-queue batches and classifies each cross-queue writer→reader
dependency as a fence edge, and the native executor submits each node on its ring through the
timeline (async) path with the cross-queue edges lowered to in-CS `gpu_queue_barrier` waits — genuine
GFX/COMPUTE overlap, no CPU stall between rings. The public builder API is unchanged; one additive
call (`rg_node_queue`) declares affinity, and omitting it reproduces v2.5 ordering exactly. wgpu (one
device queue) stays on the v2.5 single-encoder path, the identical command stream. **HW-verified
end-to-end on Cezanne** (`programs/native_render_graph_mq_e2e.cyr`, 5/5 stable): a compute→render
graph runs the compute node on the COMPUTE ring and the render node on the GFX ring (distinct HW
rings), cross-queue ordered by an in-CS timeline wait, with both results CPU-verified
(`buf_a == 0xDEADBEEF` and `RT pixel(0,0)` red). **This is the last feature work in the v3.2.x arc
(3.2.0 → 3.2.14); nothing deferred to v3.3/v4.**

### Added — Phase R.5–R.7 (native MQ executor + per-node IB staging + HW e2e)
- **R.5 — per-node IB staging.** The cached IB BO grows from one 4 KiB region to `_NATIVE_IB_SLOTS`
  (16) contiguous 4 KiB slices (64 KiB, safely inside the 4 MiB IB→FENCE VA gap). A round-robin
  cursor (`GpuContext +160`, struct 160→168 append-only) selects the active slice
  (`native_ctx_ib_active_va/addr`); `native_ctx_ib_advance` / `_reset_slots` manage it. The four
  timeline dispatch fns (compute / compute-N / transfer / render) stage into the active slice;
  single-shot/synchronous paths stay on slice 0 (unchanged). The MQ executor advances the slice per
  node so concurrently-in-flight cross-ring submits never clobber a sibling's PM4 — explicit, never
  a silent serialization. +12 asserts incl. a staging-isolation test.
- **R.6 — native MQ executor `_rg_execute_native_mq`.** Walks nodes in global sort_idx order
  (producer-before-consumer by construction), acquires each used queue, inserts a `gpu_queue_barrier`
  for every incoming cross-queue fence edge before the consumer's dispatch, stashes the node's queue
  as current, dispatches each node (`_rg_native_dispatch_node` reinterprets the byte-polymorphic node
  payload as native objects — compute → `gpu_compute_dispatch`, render → the queue-aware
  `render_pass_draw` slot, copy → `gpu_queue_transfer_copy`; non-zero copy offsets + COPY_TEX_BUF
  fail loud), advances the IB slice, then `gpu_queue_wait_idle`s every used queue.
  `_backend_native_render_pass_draw` made queue-aware (routes through `native_render_dispatch_timeline`
  when a current queue is stashed). `rg_execute_mq` routes AMD → native executor, else the wgpu
  serialized path (null-backend-guarded). +14 asserts (capture-mock pins the
  compute→barrier→render→wait order + barrier endpoints).
- **R.7 — HW e2e.** `programs/native_render_graph_mq_e2e.cyr` + `test-native-render-graph-mq-e2e`;
  5/5 stable on Cezanne (2 batches + 1 cross-queue fence edge, rings compute=1 / graphics=0, both
  legs verified).

### Changed
- `GpuContext` 160 → 168 bytes (append-only IB-slot cursor at +160); the size-pin test + all test
  stack `ctx[160]` buffers bumped to 168.

## [3.2.13] — 2026-06-19

**Render-graph multi-queue — Phase R foundations (node affinity, scheduler, native render-timeline
dispatch).** The data model + pure-CPU scheduler + the missing native render dispatch primitive that
3.2.14's executor composes. No public-API break; multi-queue is opt-in.

### Added — Phase R.1–R.4
- **R.1 — per-node queue affinity.** `Node` struct 72 → 80 (append-only): `queue_kind` at +56
  (default per kind — compute→COMPUTE, render/copy→GRAPHICS), `batch_idx` at +64. Public
  `rg_node_queue(g, node_id, kind)` + `rg_node_queue_get`; `rg_execute_mq(g, ctx)` entry. `queue.cyr`
  moved ahead of `render_graph.cyr` in the include chain + manifest.
- **R.2 + R.3 — `rg_schedule`.** The pass between `rg_build` and the executor: buckets nodes into
  per-queue Batches (in ascending min-sort order) and classifies each cross-queue writer→reader
  dependency as a deduped `FenceEdge` (same-queue edges are satisfied by submit order). `RenderGraph`
  40 → 48 (schedule ptr at +40). Full accessor set + `rg_is_scheduled`. The executor submits in
  **global sort_idx order** (the toposort guarantee), not batch-by-batch min-sort (which is
  insufficient when an independent early node shares a queue with a late consumer) — the fence edges
  carry the real cross-queue ordering.
- **R.4 — `native_render_dispatch_timeline`.** The GFX-ring timeline analog of
  `native_compute_dispatch_cached_timeline`: stages the render PM4, consumes any pending
  cross-ring barrier as an in-CS `TIMELINE_WAIT`, bumps the queue's persistent timeline, submits
  without blocking. GFX-ring-only + IB-bound guards.
- +60 CPU asserts across R.1–R.4 (render 122→182, native 1354→1364).

## [3.2.12] — 2026-06-19

**General native f64 (double-precision) compute via the SPIR-V→GFX9 compiler — Phase F, HW-verified
on Cezanne.** A consumer's f64 SPIR-V compute kernel now compiles all the way to GFX9 `V_*_F64` ISA
and runs **bit-exact** on the AMD GPU through the public API (`gpu_shader_module_create_spirv` →
`gpu_compute_dispatch`). The shipped toolkit is the conformant f64 **arithmetic** set — add, sub,
mul, **div** (correctly-rounded reciprocal-Newton macro), **sqrt** (correctly-rounded, full-range
incl. subnormals), fma, f32↔f64 + i32↔f64 conversion, OpConstant, Ldexp, ordered compares, and
OpSelect. `MABDA_NATIVE_F64` is **flipped to 1** and `gpu_caps_native_shader_f64()` honestly reports
1. **Transcendentals are deliberately out of scope** as compiler intrinsics: GLSL.std.450
`Exp`/`Log`/`Pow`/`Sin` are defined for 16/32-bit floats only (`spirv-val` rejects them on `double`),
so consumers hand-roll exp/ln/tanh/pow as polynomials over this arithmetic — see
`docs/proposals/v3.2-f64-compute.md`. Every bite was adversarially reviewed (Workflow); five reviews
caught real silent-wrong bugs (forced-DIVERGENT classification, 64-bit MIR-operand truncation,
vec/store unmaterialized f64 constants, unenforced OpSelect mask), each fixed and pinned by a test.

### Changed — toolchain pin 6.2.21 → 6.2.22
- `cyrius.cyml` `cyrius = "6.2.22"` (+ CLAUDE.md pin refs); `rm -rf lib && cyrius deps` re-resolved
  (`cyrius.lock` updated — the AGNOS-target `syscalls_x86_64_agnos.cyr` differs in 6.2.22). Clean
  bump: smoke + full CPU suite (exit 0) + per-file lint (0/0) + fmt (no drift) + `cyrius distlib`
  (byte-identical, idempotent) + version-check all pass on 6.2.22; clears the pin-drift warning.

### Added — Phase F.7 (general native f64 via the SPIR-V→GFX9 compiler — COMPLETE)
The big native-f64 lift: teach the in-tree compiler to emit `V_*_F64`. The central new concept
is **64-bit register pairs** (even-aligned `v[2:3]`) threaded as `MIR_T_F64` through MIR → isel →
regalloc → encode. Milestone-first (compiled f64 FMA on Cezanne), then op breadth, then the gate
flip. Production was gated by `MABDA_NATIVE_F64 = 0` (the shader-create entry) while the back end
landed across F.7a–F.7d unreachable by any real dispatch — only the `compiler_*.tcyr` tests
exercised it — and **F.7-flip sets it to 1** once the whole conformant arithmetic set runs
end-to-end on hardware for every op attn11 uses.
- **F.7a** — front-end f64 type: `MIR_T_F64` (`src/mir.cyr`) + `_mir_lower_type` accepts
  `OpTypeFloat 64` (scalar → `MIR_T_F64`, vec2/3/4 f64 → `MIR_T_F64 | (count<<8)`); two
  `compiler_lower.tcyr` assertions flipped from UNSUPPORTED.
- **F.7b** — f64 GFX9 encoders (`src/gfx9_encode.cyr`), all llvm-mc gfx900-verified + byte-oracle'd
  (`compiler_encode.tcyr` `test_gfx9_enc_f64_alu`, +11 asserts): VOP3 `V_ADD_F64`=0x280 /
  `V_MUL_F64`=0x281 / `V_MIN_F64`=0x282 / `V_MAX_F64`=0x283, VOP1 conversions `V_CVT_F64_F32`=0x10 /
  `V_CVT_F32_F64`=0x0F / `V_CVT_{F64_I32,I32_F64,F64_U32,U32_F64}`. (`V_FMA_F64`=0x1CC + DWORDX2
  load/store already landed in F.4.) GFX9 has no `V_SUB_F64`/`V_ABS_F64` (negate/abs src-mods) and
  FDiv/FSqrt are multi-instruction macros — deferred to the F.7 breadth bites with their isel logic.
- **F.7c** — regalloc **even-aligned 64-bit pairs** (`src/gfx9_regalloc.cyr`): `_ra_claim_pair`
  (lowest even register with both halves free at the step; odd base rounds up; step by 2) + the
  driver detects f64 results (`mir_val_type` base == `MIR_T_F64`) → claims a pair and bumps the
  high-water by 2 (so the RSRC1 `ceil(hw/4)-1` formula counts pairs — the F.4 `v[8:9]`→VGPRS 2
  oracle). Tests (`compiler_backend.tcyr` +2): direct `_ra_claim_pair` (align / both-free / reuse /
  one-half-busy / exhaustion) + a divergent f64 chain → `%7`→`v[2:3]`, `%8`→`v[4:5]`, hw 6.
- **F.7d** — isel f64 routing: `_gisel_float_op(mop, tbase)` is type-aware (`MIR_T_F64` → the
  `GISEL_V_{ADD,MUL,FMA,MIN,MAX}_F64` form; f64 SUB/SQRT/FLOOR/CLAMP/ABS fail loud until breadth);
  f64 `OpLoad`/`OpStore` route to `GISEL_GLOBAL_{LOAD,STORE}_DWORDX2`; the compile dispatch
  (`gfx9_compile.cyr`) maps the f64 arith through the **existing** VOP3 emitters (regalloc gives the
  even low reg, which the encoders name as the pair) + parameterizes the FLAT emitters with the
  DWORDX2 opcode; `gfx9_waitcnt.cyr` tracks the DWORDX2 load/store. Tests (`compiler_backend.tcyr`):
  the extended `_gisel_float_op` f32-vs-f64 selection + an f64 FMUL/FMA isel check. (DWORDX2
  load/store routing is integration-tested by the F.7e fixture.)
- **F.7e** — **the milestone: the first *compiled* f64 kernel on Cezanne.** An f64 FMA SPIR-V
  (`out[lid.x]=fma(a,b,c)`, 4 f64 StorageBuffers, `OpExtInst Fma`) compiles in-tree via
  `gfx9_compile` and runs on the GPU **bit-exact** (all 8 lanes) vs the fused-FMA reference —
  decoupled proof that F.7a–d compose (MIR_T_F64 + even-aligned pairs + V_FMA_F64 + DWORDX2 +
  the f64 access-chain stride). The compiler's RSRC1 is **`0x2C0042`** — identical to the F.4
  hand-authored oracle (regalloc independently produced the 10-VGPR/VGPRS=2 budget). Fixed the
  f64 **access-chain stride** (`_spirv_lower_access_chain` / `_spirv_std430_stride_ok` now derive
  the element size: 8 for f64, 4 for i32/f32 — was hardcoded 4). `programs/native_spirv_f64_fma_e2e.cyr`
  + `_spv_build_f64_fma` (`compiler_common.cyr`) + a `gfx9_compile` CPU test
  (`compiler_compile.tcyr`: 4 bindings, 8 user-SGPRs, `v_fma_f64` in the ISA). Lanes 0/1/6
  discriminate fused-vs-unfused. **The compiled-f64 MVP is reached.**
  - Adversarial review (6 confirmed: 5 stride-fix confirmations + 1 real) also caught + fixed a
    **latent f64 vec offset bug**: `_spirv_lower_vec_load`/`_store` hardcoded the per-component
    offset as `i*4` (right for f32 vec, wrong for f64 vec — components are 8 bytes apart). Now
    `i*esize`. Latent (no kernel uses `array<vecN-f64>` yet — F.7e is scalar f64), but reachable
    since F.7a accepts vec-f64 types; the comprehensive `array<vec-f64>` HW test lands with the
    vec-f64 breadth bite (F.7f+). i32/f32 vec path byte-identical (non-regression).
- **F.7f.1** — op breadth, the already-wired f64 ops HW-verified: `out=max(min(a*b+c,b),a)` (FADD +
  FMUL + GLSL FMin + FMax) compiles via `gfx9_compile` and runs on Cezanne **all 8 lanes bit-exact**
  vs an in-process f64 reference (no offline want[] — each op rounds once, min/max exact, so
  `f64_add`/`f64_mul` + `f64_lt`/`f64_gt` reproduce it). No `src/` change (the ops were wired in
  F.7b/d) — `native_spirv_f64_arith_e2e.cyr` + `_spv_build_f64_arith` + a `gfx9_compile` CPU test
  (v_add/mul/min/max_f64 in the ISA). Lane 6 = `…5C2` (UNFUSED) vs F.7e's `…5C3` (fused) — proof the
  compiler rounds separate OpFMul+OpFAdd twice. Remaining breadth (CVT, FSub/FAbs, FDiv, FSqrt,
  compares, inline f64 consts, vec-f64 arrays) is F.7f.2+.
- **F.7f.2** — f32↔f64 conversions (`OpFConvert`). New `MIR_OP_FCONVERT` (`mir.cyr`) + the lowering
  (`spirv_lower.cyr`, `SPIRV_OP_FCONVERT=115` → `_spirv_lower_unary`); isel picks the direction from
  the RESULT type — f64 → `GISEL_V_CVT_F64_F32` (widen), f32 → `GISEL_V_CVT_F32_F64` (narrow); the
  dispatch routes both through the existing `_emit_vop1` + the F.7b VOP1 encoders (regalloc's
  per-type width gives the f32 single / f64 pair). HW-verified on Cezanne: a round-trip
  `out=double(float(a))` is **bit-exact** vs in-process `f32_to_f64(f64_to_f32(a))` — narrowed
  lanes (0.1, π) lose precision, exact-in-f32 (2.0, −3.5) pass through. `native_spirv_f64_cvt_e2e.cyr`
  + `_spv_build_f64_cvt` + a `gfx9_compile` CPU test (v_cvt_f32_f64 0x0F + v_cvt_f64_f32 0x10 in the ISA).
  - Adversarial review (6 confirmed: 5 confirmations + 1 HIGH, fixed): the result-type-only dispatch
    would silently miscompile a malformed same-width `OpFConvert` (f64→f64) — emit a CVT reading the
    wrong register size — since mabda's light `spirv_validate_stream` doesn't reject it (untrusted
    input, ADR-006). Added an **operand-width guard** in isel (widen requires an f32 src, narrow an
    f64 src, else fail loud `GISEL_ERR_UNSUPPORTED_OP`) + a `compiler_backend.tcyr` fail-loud test.
- **F.7f.3** — f64 FSub + FAbs via VOP3 **source modifiers** (GFX9 has no `V_SUB_F64`/`V_ABS_F64`).
  FSub `a−b` = `v_add_f64(a, −b)` (NEG src1 = hi bit 30 = `0x40000000`); FAbs `|x|` =
  `v_max_f64(|x|,|x|)` (ABS src0+src1 = lo bits 8,9 = `0x300`) — both llvm-mc-verified, reusing the
  F.7b `V_ADD_F64`/`V_MAX_F64` opcodes (no new encoders). `GISEL_V_SUB_F64`/`GISEL_V_ABS_F64` +
  type-aware `_gisel_float_op` + dedicated `_emit_fsub_f64`/`_emit_fabs_f64`. HW-verified:
  `out=abs(a−b)` bit-exact vs in-process `f64_abs(f64_sub(a,b))` (abs flips the sign on several
  lanes). `native_spirv_f64_subabs_e2e.cyr` + `_spv_build_f64_subabs` + a `gfx9_compile` CPU test
  (the neg/abs modifier bits in the ISA) + a modifier byte-oracle (`compiler_encode.tcyr`).
- **F.7f.4** — `array<vecN-f64>` load/store HW-verified (the verification the F.7e review tracked).
  `out=a+b` over `array<dvec2>` compiles + runs on Cezanne, all 8 lanes **both x and y bit-exact**
  vs in-process per-component `f64_add` — confirming the F.7e f64 access-chain stride (std430 dvec2
  = 16) + the vec load/store per-component offset (i*8) on hardware (varied lanes catch a wrong
  stride). No `src/` change (the path was wired via N.10 vec + F.7a–e f64) — `native_spirv_f64_vec_e2e.cyr`
  + `_spv_build_f64_vec` + a `gfx9_compile` CPU test. (Test-authoring note: the dvec2 kernel
  scalarizes to ~2× the MIR values/instrs, so the id-indexed buffers must be sized for the larger
  `cap_ids` or the memsets corrupt the stack — see the F.7e CPU test's buffer sizing.)
- **F.7f.5 (finding)** — **GFX9 `v_sqrt_f64`/`v_rcp_f64`/`v_rsq_f64` are ~f32-precision
  APPROXIMATIONS**, not the correctly-rounded result (HW-proven ~2²⁶ ULP off on Cezanne). So f64
  div/sqrt cannot be a single op — they must be the LLVM Newton-refinement macros (F.7f.6/F.7f.7).
  See `project_gfx9_f64_transcendentals_approximate`.
- **F.7f.6 (FDiv)** — correctly-rounded f64 `OpFDiv` (core op, f64-valid) via the LLVM 11-instr
  reciprocal-Newton macro: `v_div_scale_f64` (VOP3B) ×2 → `v_rcp_f64` → three refinement FMAs →
  `v_div_fmas_f64` → `v_div_fixup_f64`. New encoders `V_RCP_F64`=0x25 / `V_DIV_SCALE_F64`=0x1E1 /
  `V_DIV_FMAS_F64`=0x1E3 / `V_DIV_FIXUP_F64`=0x1DF + `gfx9_enc_vop3b_lo` (VOP3B sdst in lo[14:8]) +
  MIR ops 46–51 + the isel/emit chain. The macro ops are **forced DIVERGENT** in `_mir_instr_unif`
  (vector-only — a uniform classification would mis-route to SGPR/SALU). HW-verified bit-exact vs an
  in-process f64 div reference — `native_spirv_f64_div_e2e.cyr` + byte-oracle + compile test.
  - Adversarial review (CRITICAL, fixed): the new div ops were missing from the forced-DIVERGENT
    guard (latent until a uniform-operand kernel). Extended the guard (range 46–59) + pinned by
    `test_mir_unif_f64_div_ops_forced_divergent`.
- **F.7f.7 (FSqrt)** — correctly-rounded f64 `OpExtInst Sqrt` (general-float, f64-valid) via the
  ~22-instr LLVM gfx900 expansion: Newton-Goldschmidt iteration + **subnormal ldexp scaling** (scale
  tiny inputs up by 2⁷⁶⁸, sqrt, scale the result down by 2⁻³⁸⁴) gated by a `v_cmp_class_f64`
  passthrough for ±0/±inf/NaN. New `V_RSQ_F64`=0x26, `V_LDEXP_F64`=0x284, `V_CMP_CLASS_F64`=0x12 +
  MIR ops 52–56. HW-verified bit-exact across the full range including three subnormal lanes —
  `native_spirv_f64_sqrt_e2e.cyr` + byte-oracle + compile test.
  - Adversarial review (CRITICAL, fixed): the 64-bit subnormal threshold constant was truncated to 0
    by the 32-bit MIR operand packing → the scaling path was dead (the e2e still passed only because
    the GFX9 core handles subnormals unscaled, masking it). Fixed by carrying every f64 const as two
    32-bit halves (a = lo dword, b = hi dword) through MIR; subnormal scaling re-verified active.
    See `reference_mir_operand_32bit_packing`.
- **F.7f transcendentals — ARITHMETIC-ONLY** *(maintainer decision, 2026-06-19)* — mabda ships the
  f64 **arithmetic** toolkit; it does **not** provide exp/ln/tanh/pow as `OpExtInst` intrinsics. The
  GLSL.std.450 `Exp`/`Log`/`Exp2`/`Log2`/`Pow`/`Sin`/`Cos` set is defined for **16/32-bit floats
  only** — `spirv-val` rejects `OpExtInst Exp` on a `double`, so a conformant Vulkan consumer cannot
  invoke an f64 transcendental intrinsic. (`Sqrt`/`FAbs`/`Floor`/`FMin`/`FMax`/`Ldexp` ARE f64-valid
  general-float ops; `OpFDiv` is a core op.) A fully-implemented degree-13 exp macro (≤1 ULP,
  Python-verified) was **backed out** as uninvocable. Consumers (attn11) hand-roll exp/ln/tanh/pow as
  polynomials over the shipped arithmetic. See `project_f64_transcendentals_arithmetic_only`.
- **F.7f.8 (f64 compares + OpSelect)** — the bool-producing path for masking/argmax. An ordered
  `OpFOrd{LessThan,GreaterThan,…,Equal}` (VOPC 0x61–0x66) lowers `v_cmp_*_f64`→VCC→cndmask to a
  **0/-1 MASK** in a normal VGPR (robust, not VCC-fragile); `OpSelect` → `v_bfi_b32(mask, x, y)` per
  32-bit lane (1 bfi for i32/f32, 2 for an f64 pair), no VCC at select time (order-independent). New
  `MIR_OP_F64_CMP` + `MIR_OP_SELECT` + `V_BFI_B32`=0x1CA. `out=(a>b)?a:b` (max) bit-exact on all 8
  lanes incl. equal→false and signed-zero — `native_spirv_f64_select_e2e.cyr` + byte-oracle + compile
  test.
  - Adversarial review (6 confirmed, one root cause, fixed): OpSelect didn't ENFORCE that its
    condition is a 0/-1 mask — a non-`OpFOrd*` cond (int-compare → VCC/SCC, or a bool constant →
    inline) would silently corrupt the bfi blend. Fixed: the compare mask is typed `MIR_T_BOOL` (the
    marker), and `_spirv_lower_select` FAILS LOUD unless cond is an SSA `MIR_T_BOOL`. Unordered
    compares, f32 compares, vector OpSelect, and int-compare conds all fail loud and are tracked in
    the punchlist (not attn11-blocking).
- **F.7f.9 (f64 OpConstant)** — f64 literals flow end-to-end. The const table + `mir_set_const` keep
  the full 64-bit value (word-count ≥5 discriminator, type-gated to f64); `_spirv_f64_arg`
  pre-materializes an f64-const **operand** into a VGPR pair via `MIR_OP_F64_CONST` (VOP3 has no
  64-bit literal) at every site — scalar/vec binop, OpExtInst args, OpFDiv, OpStore, vec store.
  `out=0.5a²+1.5a+2.5` (two FMAs with f64 coeffs) bit-exact vs the fused reference —
  `native_spirv_f64_const_e2e.cyr` + the materialization unit test. The hand-rolled-polynomial
  enabler.
  - Adversarial review (7 confirmed, fixed): the vec-binop / OpStore / vec-store operand sites were
    **silent-wrong** — they truncated an f64 literal to its low dword (→ 0.0 for 0.5/1.0/1.5/…).
    Fixed with (a) a fail-loud BACKSTOP in `_cmp_resolve` (an unmaterialized f64-const operand
    reaching emit now errors, never truncates), (b) `_spirv_f64_arg` applied at all four sites, (c)
    type-gating the wc≥5 hi-word read to f64 and reverting a redundant untyped pack in
    `spirv_build_const_table` (it serves only i32 access-chain indices).
- **F.7f.10 (i32↔f64 OpConvert)** — `OpConvertFToS` (f64→i32) → `V_CVT_I32_F64`=0x03, `OpConvertSToF`
  (i32→f64) → `V_CVT_F64_I32`=0x04. `out=(double)(int)a` bit-exact vs SPIR-V's round-TOWARD-ZERO,
  confirming GFX9 `v_cvt_i32_f64` **TRUNCATES** (a design agent wrongly claimed round-to-nearest) —
  `native_spirv_f64_i32_cvt_e2e.cyr`. The conformant salvage of the backed-out exp work (a hand-rolled
  exp's `k=round(x/ln2)` must add ±0.5 before the cvt).
- **F.7f.Ldexp** — GLSL.std.450 `Ldexp` IS f64-valid (general-float, spirv-val-confirmed). Wired
  `OpExtInst Ldexp` (f64) → `MIR_OP_F64_LDEXP` (encoder/op/emit already existed from F.7f.7).
  `out=ldexp(a,3)=a·8` bit-exact on all 8 lanes — `native_spirv_f64_ldexp_e2e.cyr` + compile test.
  Gives consumers 2^k for hand-rolled exp.
- **F.7-flip** — **`MABDA_NATIVE_F64 = 1`.** The conformant op set attn11's hand-rolled f64 kernels
  need is HW-verified on Cezanne: {add, sub, mul, div, sqrt, fma, cmp, select, cvt (i32↔f64 +
  f32↔f64), const, ldexp}. The `_backend_native_shader_module_create` f64 gate opens and
  `gpu_caps_native_shader_f64()` honestly returns 1 (`core.tcyr` caps tests updated to the post-flip
  state).

### Added — Phase F.9 (attn11 consumer smoke via the public API, HW-verified on Cezanne)
- `out[i] = (x[i] − mean[i]) / sqrt(var[i] + 1e-5)` — a real layernorm-normalize step exercising
  FSub + FAdd + f64 OpConstant + OpExtInst Sqrt + OpFDiv — compiled and dispatched entirely through
  `gpu_shader_module_create_spirv` → `gpu_compute_dispatch` (the public surface, **not** internal
  `gfx9_compile`), **bit-exact** on all 8 lanes vs the step-by-step in-process f64 reference.
  `programs/native_spirv_f64_layernorm_e2e.cyr` + `make test-native-spirv-f64-layernorm-e2e`. Proves
  the f64 toolkit works end-to-end exactly as a consumer uses it.

### Changed — Phase F.10 (docs reflow + version cut)
- Corrected the stale `SHADER_F64`/"passthrough is the only f64 route" framing in
  `docs/development/roadmap.md` and `docs/proposals/v3.2-f64-compute.md` (F.8b proved wgpu f64 rides
  the standard naga path via `WGPUNativeFeature_ShaderF64`; native f64 rides the SPIR-V→GFX9
  compiler), documented the arithmetic-only transcendental story + the FP64-throughput caveat
  (Cezanne's FP64 ALU is throttled — f64 is for correctness-critical consumer math, not throughput),
  and reflowed the punchlist version annotations (Phase F → 3.2.12, Phase R → 3.2.13–3.2.14).

### Added — Phase F.8b (wgpu f64 — `WGPUNativeFeature_ShaderF64`, HW-verified on Cezanne)
- **Corrects the F.2/proposal premise that "passthrough is the only route to f64" — it is not.**
  HW investigation on Cezanne found wgpu-native exposes a real `WGPUNativeFeature_ShaderF64`
  (`0x0003001D`), and naga's SPIR-V frontend *accepts* f64 once it is enabled — so f64 SPIR-V
  rides the ordinary `gpu_shader_module_create_spirv` path (Phase S), **no passthrough**.
  (`SpirvShaderPassthrough` is in fact unsupported on this RADV adapter.)
- `deps/wgpu_main.c`: `wgpu_shim_request_device` now also requests `WGPUNativeFeature_ShaderF64`
  (gated by `wgpuAdapterHasFeature` — the device's Vulkan shaderFloat64); `feats[]` grown to `[8]`.
- `src/backend_wgpu.cyr`: `WGPU_NATIVE_FEATURE_SHADER_F64`; `gpu_wgpu_shader_f64_supported(device)`
  (the authoritative f64 device bit — the feature bit the F.2 design wrongly assumed didn't exist);
  `gpu_caps_wgpu_shader_f64(device)` = that bit gated by `MABDA_WGPU_COMPUTE`; the f64 SPIR-V probe
  module builder `_wgpu_f64_probe_spirv` (55 spirv-as words, `spirv-val`-clean).
- **Honest caps:** `gpu_caps_wgpu_shader_f64` reports **0** today — wgpu compute *dispatch* is a
  v3.0 stub (`_backend_wgpu_compute_dispatch` → `GPU_ERR_OTHER`), so f64 can't run end-to-end on
  wgpu (no silent f32 fallback; the M.6b mipmap-generate posture). `MABDA_WGPU_COMPUTE = 0` gates it;
  flip when wgpu compute lands.
- `programs/f64_compute_e2e.cyr` + `make test-f64-compute-e2e`: **HW-verified on Cezanne** —
  ShaderF64 enabled, f64 SPIR-V module creates via the standard naga path, passthrough escape
  hatch reported unsupported (skipped), caps honestly 0. `backend.tcyr` +2 tests.
- Note: F.8a's passthrough plumbing is **kept** as a general raw-SPIR-V escape hatch (naga-bypass,
  for shaders naga can't carry / adapters that support it), exercised by the e2e where available —
  it is orthogonal to f64 (the F.8a entry below is corrected accordingly).

### Added — Phase F.8a (wgpu raw-SPIR-V passthrough escape hatch — FFI plumbing)
- **A naga-bypass FFI path for raw SPIR-V** via `wgpuDeviceCreateShaderModuleSpirV`
  (doc: "shader code isn't parsed or interpreted in any way"). NOTE: F.8b found this is **not**
  the f64 route (f64 uses `ShaderF64` + the standard naga path); passthrough is a general escape
  hatch for SPIR-V naga cannot carry, and is unsupported on this RADV adapter.
- `deps/wgpu_main.c`: `wgpu_shim_request_device` now also requests `SpirvShaderPassthrough`
  (`0x00030017`) in the device `requiredFeatures`, gated by `wgpuAdapterHasFeature` (so a launcher
  on an adapter without it still creates a device); `feats[3]`→`feats[4]`. New C shim
  `wgpu_shim_create_shader_module_spirv(device, words, word_count)` packs a
  `WGPUShaderModuleDescriptorSpirV` and calls the passthrough creator → `fn_table[66]`
  (`FN_COUNT` 66→67).
- `src/wgpu_ffi.cyr`: `wgpu_device_create_shader_module_spirv_passthrough(device, words_ptr,
  word_count)` (`_fp(66)`); FFI-table layout comment updated ([65]/[66]).
- Closes the F.2 #3 review item (the launcher did not request passthrough; without it
  `gpu_wgpu_spirv_passthrough_supported` could only ever return 0). Plumbing only — the probe +
  honest `gpu_caps_shader_f64` populate that *use* this wrapper are F.8b.
- **Verified:** smoke + full CPU suite + lint/fmt/dist/version-check clean; **launcher
  regression — `spirv_e2e` all-PASS + exit 0 on Cezanne** (the added device feature + table
  entry do not break the standard SPIR-V / WGSL path).

### Added — Phase F.4–F.6 (first native f64 compute — `V_FMA_F64`, bit-exact on Cezanne)
- **The first double-precision compute on real AMD silicon, decoupled from the Phase N compiler.**
  A hand-authored GFX9 kernel computes `out[i] = a[i]*b[i] + c[i]` in IEEE-754 double and is
  **bit-exact vs a fused-FMA CPU reference** across 8 lanes on Cezanne.
- **F.4** `native_gfx9_shader_fma_f64` (`src/backend_native_shaders.cyr`): the kernel emitted
  through the existing encoders — per-lane f64 offset (`lid.x*8`), three `GLOBAL_LOAD_DWORDX2`
  (SADDR form, a→s[0:1] b→s[2:3] c→s[4:5]), `s_waitcnt vmcnt(0)`, `v_fma_f64 v[8:9],v[2:3],v[4:5],
  v[6:7]` (VOP3 0x1CC), `GLOBAL_STORE_DWORDX2` → out (s[6:7]). RSRC1 = 0x2C0042 (10 VGPRs for the
  five 64-bit pairs), RSRC2 = 0x10 (8 USER_SGPR for the four binding VA pairs). The f64 ISA is
  llvm-mc gfx900-pinned (`GFX9_VOP3_V_FMA_F64`, `GFX9_FLAT_GLOBAL_LOAD/STORE_DWORDX2`) + a
  byte-oracle (`test_gfx9_enc_f64`).
- **F.5** `native_pm4_build_compute_fma_f64` (`src/backend_native_pm4.cyr`): the PM4 dispatch
  composer loading the four binding base addresses into USER_DATA `s0..s7` + the grid.
- **F.6** `programs/native_f64_fma_e2e.cyr`: HW e2e on Cezanne. **Fused-rounding correctness** —
  `v_fma_f64` does a *single* IEEE rounding of `a*b+c`; Cyrius has no fused-FMA builtin (its
  `f64v_fmadd` lowers to unfused `mulpd`+`addpd`), so the reference is the authoritative
  single-rounding `fma()` (`math.fma`-validated over 200k inputs). Lanes 0/1/6 (e.g. `0.1*0.1+0.1`)
  differ between fused and unfused in the last ULP, and the GPU matches the **fused** value —
  proving the silicon does a true fused multiply-add. CPU suite +4 (the encode oracle); full
  suite green; the existing native e2e programs (smod, vector_const) still pass on Cezanne.

### Added — Phase F.3 (f64 shader gate — create-time fail-loud)
- **`spirv_uses_f64(ptr, byte_len)`** (`src/spirv_parse.cyr`): scans for `OpCapability Float64`
  (cap 10) — the reusable "does this module compute in f64" primitive (bounded + zero-wordcount-
  safe on untrusted bytes; usable by the native gate now and the F.8 wgpu probe later).
- **Native create-time f64 gate** (`src/backend_native.cyr`): an f64 SPIR-V module is rejected
  up front (returns 0) while `MABDA_NATIVE_F64 == 0` (pre-F.7) — an explicit feature decision,
  not a deeper `gfx9_compile` failure on the 64-bit float type. F.7 flips `MABDA_NATIVE_F64` and
  the gate opens.
- **Design adaptation:** the proposal's *dispatch-time* guard is enforced at **create** instead.
  Native rejects f64 at create (this gate / the compiler's 64-bit-type rejection in
  `_mir_lower_type`); wgpu f64 is simply **not functional until F.8** wires the passthrough path
  (the launcher must request `SpirvShaderPassthrough` in `requiredFeatures` — the reference
  `deps/wgpu_main.c` does not yet; review F.2/F.3), so no f64 wgpu module successfully creates or
  dispatches either. A dispatch guard — plus a flag threaded onto the opaque shader-module handle
  — would therefore never fire. The consumer's primary contract stays the F.2 capability check
  (`gpu_caps_shader_f64` = 0 → attn11 hard-fails before creating); this create gate is the
  secondary defense.
- **Hardening (adversarial review):** `spirv_uses_f64` — and the sibling scanners
  `spirv_find_entry_point` / `spirv_find_local_size` — now bound each instruction
  (`off + wc > total → stop`) before reading operands, closing an out-of-bounds read on a
  truncated instruction at the stream end / a non-multiple-of-4 `byte_len` (`spirv_uses_f64` runs
  on untrusted bytes *before* full validation, so this matters most there).
- CPU suite +5 (`compiler_encode.tcyr`: Float64 detected / absent / header-only-no-loop /
  truncated-OpCapability-no-OOB / odd-byte_len-bounded); `native_spirv_smod_e2e` (a non-f64
  native kernel) still runs value-exact on Cezanne (no false-reject).

### Added — Phase F.2 (per-backend f64 detection)
- **native** (`src/backend_native.cyr`): `MABDA_NATIVE_F64` (0) + `gpu_caps_native_shader_f64()`
  → 0. GFX9+ HW *runs* f64 (the throttled FP64 ALU exists on Cezanne), but mabda has no native
  shader compiler until the Phase N SPIR-V→GFX9 f64 emitter (F.7) — so it can't *emit* `V_*_F64`
  yet. Reporting 0 is the honest "HW can, mabda can't yet" (attn11 must not trust a lie); F.7
  flips it to 1.
- **wgpu** (`src/backend_wgpu.cyr`): `WGPU_NATIVE_FEATURE_SPIRV_SHADER_PASSTHROUGH` (0x00030017)
  + `gpu_wgpu_spirv_passthrough_supported(device)` → `wgpu_device_has_feature(device, passthrough)`.
  f64 reaches a wgpu device *only* through SPIR-V passthrough (there is no
  `WGPUFeatureName_ShaderF64`; WGSL has no f64) — but passthrough-available is the **necessary,
  not sufficient**, gate (it does not imply Vulkan `shaderFloat64`). Deliberately **not** named
  `*_shader_f64`: F.2 does not claim wgpu f64. The honest wgpu f64 detect (compose this gate with
  a real f64-SPIR-V-module probe, and have the launcher request passthrough in `requiredFeatures`
  — the reference `deps/wgpu_main.c` does not yet) is **F.8**; until then nothing populates the
  wgpu caps `shader_f64` field. (Adversarial review F.2 #1/#3.)
- CPU suite +5 (`core.tcyr`: native = 0, the passthrough constant, the null-device guard, the
  populate-then-read flow). The live passthrough/probe path is gated on a real wgpu device (F.8).

### Added — Phase F.1 (f64 capability field) — opens Phase F (double-precision compute)
- **`GpuCapabilities` gains a `shader_f64` field** (`src/capabilities.cyr`): a new i64 bool at
  offset +128, growing the struct 128 → 136 bytes (`gpu_caps_new` allocs/zeroes 136). Accessor
  `gpu_caps_shader_f64(c)` + setter `gpu_caps_set_shader_f64(c, v)`, mirroring the
  texture-compression field. 0 in a fresh caps; the F.2 detection will populate it (wgpu via the
  Vulkan `shaderFloat64` feature behind SPIR-V passthrough, native via the SPIR-V→GFX9 f64
  emitter), and the F.3 dispatch guard will read it. (The proposal's "+120 → 128" was stale —
  T.4's texture-compression bitset already took +120, so f64 lands at +128.)
- CPU suite +3 (`core.tcyr`: shader_f64 default-false + set/get round-trip). Phase F (f64,
  consumer **attn11**) is hard-gated on the SPIR-V path on both backends — see
  `docs/proposals/v3.2-f64-compute.md`.

### Metrics
- CPU suite **3776 → 3983** assertions (the Phase F f64 arc — compiler encode/lower/backend/compile
  oracles, the f64 caps tests, and the silent-wrong-bug regressions); **16** domain test files
  (unchanged). 49 `src/` modules (unchanged — the f64 work extended the Phase N compiler modules
  in place). Native f64 e2e programs: `native_spirv_f64_{div,sqrt,i32_cvt,const,ldexp,select}_e2e`
  + `native_spirv_f64_layernorm_e2e` (the F.9 public-API smoke), all HW-verified on Cezanne; plus
  the wgpu `f64_compute_e2e` (F.8b) and the hand-authored `native_f64_fma_e2e` (F.4–F.6).

### Next
- **Phase F is complete.** 3.2.13 opens **Phase R** (render-graph multi-queue scheduling — per-node
  queue affinity + cross-queue fence edges + per-queue submit batching over the v3.1.1 primitives).
  Multi-dim grid + `id_bound`≤128 compiler limits remain to be raised; the F.7f.8 follow-ups
  (unordered/f32 compares, vector OpSelect, int-compare select conds) are tracked, none blocking.

## [3.2.11] — 2026-06-18

The native **SPIR-V→GFX9 per-ext-set tracking** (**Phase N.11**) — and the close of the v3.2.x
**compiler-breadth arc**. The compiler now resolves the `OpExtInstImport "GLSL.std.450"` id and
requires every `OpExtInst` to reference it, dropping the MVP "the only imported ext set is
GLSL.std.450" assumption: an `OpExtInst` against any other ext set (or with no GLSL.std.450
import) fails loud rather than mis-decoding another set's instruction numbers as GLSL math. No
new HW capability (a validation/rejection bite); the existing GLSL.std.450 kernels still run
value-exact on Cezanne. Toolchain pin 6.2.21. With this, **N.7–N.11 (control flow → scalar
f32/i32 → int div/mod → vectors → ext-set tracking)** are complete; 3.2.12+ resumes the
previously-roadmapped Phase F (f64) and Phase R (render-graph multi-queue).

### Changed — compiler test suite reorganized (compiler.tcyr split 4 ways)
- The 190 KiB / 3933-line `tests/tcyr/compiler.tcyr` was split by compiler pipeline stage into
  **`compiler_encode.tcyr`** (217 — N.0 gfx9_encode oracle + N.1 parse), **`compiler_lower.tcyr`**
  (358 — N.2 MIR + SPIR-V→MIR lowering + the div/mod/vector/ext-set/control-flow breadth),
  **`compiler_backend.tcyr`** (225 — N.3 isel + N.4 regalloc/waitcnt + N.5 emit), and
  **`compiler_compile.tcyr`** (57 — ABI + the top-level `gfx9_compile` e2e + capacity/hardening
  rejects). The shared `_spv_build_*` SPIR-V fixtures + the include chain moved to
  **`compiler_common.cyr`** (a `.cyr` helper each suite includes — not globbed by `make test`).
  Assertion total unchanged (857 across the four files; full suite still **3808**); the v3.1
  test reorg's "one standalone suite per src domain" convention is preserved, just at finer grain
  for the large Phase-N compiler domain. (`tests/tcyr/` is now 16 suites.)

### Added — Phase N.11 (per-ext-set tracking — `OpExtInst` set validation)
- **Drop the "the only imported ext set is GLSL.std.450" MVP assumption** (`src/spirv_lower.cyr`):
  `spirv_lower_module` now resolves the `OpExtInstImport` whose name is exactly `"GLSL.std.450"`
  (`_spirv_find_glsl_ext_set`, matching the packed `0x4C534C47`/`0x6474732E`/`0x3035342E`/`0`
  string words) and requires every `OpExtInst` to reference that import (`_spirv_check_ext_sets`).
  An `OpExtInst` against any other ext set — or with no GLSL.std.450 import at all — fails loud
  (`LOWER_ERR_EXT_SET`) instead of mis-decoding another set's instruction numbers as GLSL math.
- No HW behavior change: the existing GLSL.std.450 kernels (`native_spirv_{glsl_max,fma,fclamp,…}_e2e`)
  still compile + run value-exact on Cezanne (the validation accepts the real GLSL.std.450 import).
- **Adversarial review hardening:** (1) reject *any* `OpExtInst` when no GLSL.std.450 import is
  present — closes a `set==0` hole where `0 != 0` would have skipped rejection; (2) the import-name
  matcher checks only the nul byte (`& 0xFF`) past `".450"`, not the full padding word, so a
  non-zero-padded (but conformant-string) producer is not false-rejected, while a longer name is
  still rejected (its 13th byte is non-nul).
- CPU suite +8 (`test_spirv_ext_set_validation`: GLSL import resolution, accept the matching set,
  reject a wrong set + a missing/renamed import + a `set==0` hole + non-zero padding). **This
  completes Phase N.11 — the v3.2.x compiler-breadth arc; 3.2.12+ resumes Phase F (f64) /
  Phase R (render-graph).**

## [3.2.10] — 2026-06-18

The native **SPIR-V→GFX9 vector support** — vec2/vec3/vec4 across construct/extract,
component-wise arithmetic, `array<vecN>` buffer load/store, and constants (**Phase N.10**),
all HW-verified on Cezanne. GFX9 has no vector registers, so the approach is **scalarize-on-
lower**: a vecN is a `MIR_VK_VECTOR` value packing its N component scalar `<id>`s, and every
vector op emits N scalar ops — the entire scalar back end (isel/regalloc/waitcnt/emit) is
reused unchanged. **N.10a** `OpCompositeConstruct`/`OpCompositeExtract`; **N.10b** component-
wise binary arithmetic + the constant-index FLAT enabler (a constant `OpAccessChain` index now
VMOV-materializes its offset into a VGPR); **N.10c** `array<vecN>` `OpLoad`/`OpStore` (std430
stride, with a fail-loud non-std430 `ArrayStride` gate); **N.10d** `OpConstantComposite` + splat
(with per-component const-fold). Four HW e2e programs value-exact on Cezanne; every bite
adversarially reviewed (Workflow). Toolchain pin 6.2.21. (per-ext-set tracking is 3.2.11.)

### Added — Phase N.10d (`OpConstantComposite` vector constants + splat, HW-verified)
- **Vector constants** (`src/spirv_lower.cyr`): `OpConstantComposite` (44) is structurally
  identical to `OpCompositeConstruct` (same `[type, result, constituents…]` layout, all
  constituents are scalar `OpConstant`s already seeded), so the seed pass reuses
  `_spirv_lower_composite_construct` to pack the constituent const `<id>`s into a
  `MIR_VK_VECTOR` (zero instructions). A const array/struct composite is non-vector → fails
  loud. **Splat** (`vecN(x)`) needs no new code — glslang emits it as a Construct /
  ConstantComposite with the operand repeated, which the packer already handles.
- **HW**: `programs/native_spirv_vector_const_e2e.cyr` — `out[i] = a[i] + vec4(10,20,30,40)`
  over `array<vec4<f32>>`, gid-indexed, **value-exact on Cezanne** (all 16 floats). The
  non-inline constants (10/20/30/40) exercise the VOP2 32-bit-literal operand path in the
  per-component `v_add_f32` (loaded VGPR + constant) — handled cleanly, no gap.
- **Per-component const-fold (adversarial review):** `_spirv_lower_vec_binop` now folds a
  component whose two operands are both constants (mirroring the scalar ALU fold), so a vecN
  op over two vector constants folds to a constant vector instead of emitting per-component
  `v_add(const, const)` — which a VOP2 can't encode (two non-VGPR operands). glslang folds
  these itself, so the HW path (loaded-VGPR + const) was unaffected.
- CPU suite +16 (`test_spirv_lower_constant_composite`: the vec4 constant via the seed pass +
  a splat check; `test_spirv_lower_vec_binop_fold`: the vec const+const fold; the runtime
  component-wise test now uses non-const operands so it still exercises the emit path).
  **This completes Phase N.10 (vectors) — the 3.2.10 arc.**

### Added — Phase N.10c (vector `OpLoad` / `OpStore` for `array<vecN>`, HW-verified)
- **Vector buffer access** (`src/spirv_lower.cyr`): `OpAccessChain` now accepts a vecN element,
  using the **std430 array stride** (vec2 → 8, vec3/vec4 → 16; vec3 padded), computed from the
  element type — std430 is the SSBO default, so no `ArrayStride` decoration lookup is needed
  (an MVP layout assumption like the existing single-member-struct / member-0 limits). A vecN
  `OpLoad` (`_spirv_lower_vec_load`) scalarizes into **N consecutive 4-byte loads** at
  `element_base + j*4` producing a packed `MIR_VK_VECTOR`; a vecN `OpStore`
  (`_spirv_lower_vec_store`) into N stores of the packed components. Count-matched, fail-loud
  on a scalar/mismatched-count store.
- **HW**: `programs/native_spirv_vector_load_store_e2e.cyr` — `out[i] = a[i] + b[i]` over
  three `array<vec4<f32>>` SSBOs, gid-indexed across 4 elements, **value-exact on Cezanne**
  (all 16 floats; distinct `a[i]` per element confirms the std430 stride + gid indexing).
- **Fail-loud `ArrayStride` validation (adversarial review):** `spirv_lower_module` scans
  `OpDecorate ArrayStride` and rejects (`LOWER_ERR_ARRAY_STRIDE`) any Array/RuntimeArray whose
  declared stride disagrees with the assumed std430 — so a non-std430 layout (e.g. a
  tightly-packed `array<vec3>` stride 12) fails loud instead of silently mis-addressing.
  std430 (or an absent decoration) is accepted. The dynamic-index `aidx*stride` is left
  unguarded by design: an out-of-bounds array index is UB in SPIR-V (a runtime value the
  consumer owns), unlike the compile-time-foldable constant index.
- CPU suite +46 (`test_spirv_lower_vec_load_store`: vec2/vec3/vec4 offset math + packing +
  store guards; `test_spirv_lower_vec_access_chain`: std430 stride for vec2/vec4 + the dynamic
  IMUL path; `test_spirv_array_stride_validation`); the former "vec-element arrays rejected"
  assertion removed (now supported). Bite adversarially reviewed (5 findings: 2 fixed via the
  stride validation, 2 closed with the added coverage, 1 documented as SPIR-V UB).

### Added — Phase N.10b (component-wise vector arithmetic + constant-index buffer access, HW-verified)
- **Component-wise vector arithmetic** (`src/spirv_lower.cyr`, `_spirv_lower_vec_binop`): a
  vecN ALU op (`OpFAdd`/`OpFMul`/`OpIAdd`/…) lowers to **N scalar ops** over the packed
  components (routed ahead of the scalar const-fold). Each operand is a vecN of matching
  count+base type (component-wise) or a scalar (broadcast to every lane); count/base
  mismatches fail loud. The scalar back end is reused unchanged.
- **Constant-index buffer access enabler** (`_spirv_lower_access_chain`): a constant
  `OpAccessChain` array index now **materializes its byte offset into a VGPR** (`v_mov_b32`)
  instead of folding to a `const_off` the FLAT load/store emitter cannot consume. Every prior
  native kernel indexed by the dynamic `gl_GlobalInvocationID`, so the constant-index → FLAT
  path was never exercised end-to-end (it returned `CMP_ERR_FLAT_CONST_OFFSET`); this is what
  lets a single-workgroup vector kernel address `a[0]`/`a[1]`/`a[2]`. The immediate-offset
  FLAT form remains a later optimization.
- **HW**: `programs/native_spirv_vector_add_e2e.cyr` — a vec3 kernel (`vec3(a0,a1,a2)` +
  `vec3(b0,b1,b2)` component-wise add → `out[0..2]`, multiply → `out[3..5]`) compiled in-tree
  and **value-exact on Cezanne** (`[5,7,9]` / `[4,10,18]`).
- CPU suite +19 (`test_spirv_lower_vec_binop`: component-wise FADD via the dispatch, scalar
  broadcast, count/base-type mismatch guards; plus a high-bit-index regression test proving a
  `0xFFFFFFFF` array index is caught by the overflow guard — `load32` zero-extends, so the
  VMOV materialization never sees a negative offset); the constant-index access-chain test
  updated for the VGPR-materialized offset. Bite adversarially reviewed (3 findings, all
  false alarms — bindings HW-confirmed, high-bit index overflow-guarded).

### Added — Phase N.10a (vector infrastructure + `OpCompositeConstruct` / `OpCompositeExtract`)
- **Scalarize-on-lower vectors** (3.2.10 groundwork): a vecN is a new `MIR_VK_VECTOR` value
  whose payload packs its N component scalar `<id>`s (16 bits each, low component first); the
  count rides in the packed MIR type. GFX9 has no vector registers, so every vector op will
  emit N scalar ops — the scalar back end (isel/regalloc/waitcnt/emit) is reused unchanged.
  Helpers `mir_set_vector` / `mir_is_vector` / `mir_vec_comp` (`src/mir.cyr`).
- **`OpCompositeConstruct` (80)** packs the operand `<id>`s into the result vector and emits
  **no instructions**; **`OpCompositeExtract` (81)** from a vector lowers to a single
  `MIR_OP_VMOV` from the packed component (the GID vec3 builtin special-case stays ahead of
  it; non-GID builtins still use the legacy `MIR_OP_EXTRACT` path).
- **Fail-loud hardening (adversarial review):** `mir_emit` now centrally rejects a
  `MIR_VK_VECTOR` operand — a vecN must be scalarized before reaching the scalar emit boundary,
  so an unimplemented vector op (e.g. vec arith, landing in N.10b) fails loud instead of
  silently reading the vector record's placeholder uniformity. `OpCompositeExtract` bounds the
  component index for **all** vec3 builtins (not just `GlobalInvocationId`), and
  `OpCompositeConstruct` requires scalar CONST/SSA operands (rejecting nested vectors, raw
  builtins, pointers, and the null id).
- CPU suite +24 (`test_spirv_lower_vec_construct_extract` + `_guards` + `_vec_robustness`).
  Design-validated via an N.10 design workflow; bite adversarially reviewed (7 confirmed
  findings fixed pre-commit).

## [3.2.9] — 2026-06-18

The native **SPIR-V→GFX9 integer division & remainder** family — the full int div/mod set
(`OpUDiv` / `OpUMod` / `OpSDiv` / `OpSRem` / `OpSMod`) compiled in-tree and HW-verified on
Cezanne (**Phase N.9**). GFX9 has no integer-divide instruction, so unsigned division expands
to LLVM's loop-free float-reciprocal **vector** macro (a Newton-refined reciprocal + two
correction steps, the `0x4F7FFFFE` magic constant biasing the estimate down so `v_rcp`'s
≤1-ULP error can't overshoot); `OpUMod` selects the corrected remainder from the shared
`_udiv_core`; the signed ops wrap that core in a sign-magnitude shell (`_signed_prep` +
sign re-application), and `OpSMod` adds a floored fixup so the result follows the divisor's
sign. Every op is value-exact vs an independent CPU reference on real silicon (8-lane edge
matrices + 32-lane HW-stress sweeps); every bite was adversarially reviewed. Toolchain pin
6.2.21. (vectors and per-ext-set tracking are 3.2.10–3.2.11.)

### Added — Phase N.9d-2 (`OpSMod` — floored modulo; **3.2.9 int div/mod complete**)
- **Floored modulo via SRem + a sign-aware fixup** (`src/spirv_lower.cyr`,
  `_spirv_lower_smod`): compute the truncated remainder (sign of the dividend), then add the
  divisor when the remainder is nonzero **and** the operand signs differ — so the result
  follows the **divisor's** sign (GLSL `mod` semantics). The conditional add is two chained
  `CNDMASK`s gated by `ICMP_NE` (signs-differ then remainder-nonzero); `adj = divisor` iff
  both hold, else `0`. No new encoders/isel ops — reuses the existing `VMOV`/`XOR`/`ASHR`/
  `ICMP_NE`/`CNDMASK`/`IADD`/`ISUB` (`OpSMod` = 139). 37 MIR instrs total.
- **HW**: `native_spirv_smod_e2e.cyr` — value-exact on Cezanne over an 8-lane signed matrix
  (all sign combos incl. `-7 smod 2 = 1`, `7 smod -2 = -1`, divisible, `INT_MIN`) vs an
  independent CPU reference. CPU suite +11 (`test_spirv_lower_smod`: 37-instr structure +
  the fixup shape). **This completes 3.2.9 (integer division & remainder).**

### Added — Phase N.9d-1 (signed `OpSDiv` / `OpSRem`)
- **Signed division + remainder via a sign-magnitude shell over `_udiv_core`**
  (`src/spirv_lower.cyr`): `_signed_prep` computes the sign masks (`ASHR 31`) and the
  branchless magnitudes (`(x^sign)-sign`); the unsigned core runs on `|a|/|b|`; then
  `OpSDiv` (135) applies the result sign `signA⊕signB` via `(q^rs)-rs`, and `OpSRem` (138)
  applies the dividend's sign `(r^signA)-signA` (C `%` semantics). One new primitive,
  arithmetic-shift-right (`MIR_OP_ASHR` → `v_ashrrev_i32` 0x11 / `s_ashr_i32` 0x20,
  llvm-mc-verified). Div-by-zero and INT_MIN/-1 are UB in SPIR-V (not asserted).
- **HW**: `native_spirv_sdiv_e2e.cyr` + `native_spirv_srem_e2e.cyr` — both value-exact on
  Cezanne over an 8-lane signed matrix (all four sign combinations, INT_MIN/2, |a|<|b|,
  zero dividend) vs an independent CPU sign-magnitude reference (unsigned ops only).

### Added — Phase N.9c (u32 `OpUMod` — integer remainder)
- **`OpUMod` (137) reuses the udiv macro core**, selecting the corrected REMAINDER instead
  of the quotient. `src/spirv_lower.cyr` factors the shared `_udiv_core` (VMOV N/D + the
  reciprocal sequence through correction-1, returning `[dc, nc, q2, m2]`); `_spirv_lower_udiv`
  applies the quotient's correction-2 + the 0xFFFFFFFF guard, `_spirv_lower_umod` applies
  the remainder's correction-2 (`m2-D when m2>=D`) + a `b=0 → r=N` guard (the standard
  remainder-of-zero convention). The udiv refactor is byte-identical (re-verified on HW).
- **HW: `programs/native_spirv_umod_e2e.cyr`** — `out[gid]=a[gid]%b[gid]` over the 8-lane
  edge matrix value-exact on Cezanne (incl. `100%0=100`, `max%0x80000000=0x7FFFFFFF`).

### Added — Phase N.9b-2 (u32 `OpUDiv` — integer division runs on Cezanne)
- **GFX9 has no integer divide, so `OpUDiv` (134) expands to LLVM's float-reciprocal
  vector macro** (`src/spirv_lower.cyr` `_spirv_lower_udiv`): N/D are VMOV'd into VGPRs
  (force-vector), then the 19-op reciprocal sequence (`cvt_f32_u32 → rcp_iflag → ×0x4F7FFFFE
  → cvt_u32_f32 → Newton → estimate → 2× cmp_ge/cndmask correction`) with synth ids; the
  cmp/cndmask pairs are contiguous so the implicit VCC survives.
- **Divide-by-zero**: SPIR-V undefined; the bare macro yields a-derived garbage, so a guard
  pins a deterministic **`0xFFFFFFFF`** (`ICMP_EQ(0,D)` + `cndmask`) — the common GPU
  all-ones convention. (The HW run revealed the natural saturate is NOT 0xFFFFFFFF, exactly
  as the design's risk #1 warned — hence the explicit guard.)
- **HW: `programs/native_spirv_udiv_e2e.cyr`** — `out[gid]=a[gid]/b[gid]` over an 8-lane
  edge matrix (0, a<b, a=b, b=1 float-trap, max/2, b=0, b=sign-bit) **value-exact vs a CPU
  reference on Cezanne**, including the float-precision traps. Integer division — the
  hardest op of the arc — works on real silicon.

### Added — Phase N.9b-1 (integer-division primitives plumbed — MIR → isel → emit)
- The six udiv-macro primitive ops are wired end-to-end: `MIR_OP_VMOV`/`CVT_F32_U`/
  `CVT_U_F32`/`RCP_IFLAG`/`MUL_HI`/`CNDMASK` (`src/mir.cyr`) → `GISEL_V_MOV`/
  `V_CVT_F32_U32`/`V_CVT_U32_F32`/`V_RCP_IFLAG_F32`/`V_MUL_HI_U32`/`V_CNDMASK`
  (`src/gfx9_isel.cyr`) → emit (`src/gfx9_compile.cyr`: unary forms reuse `_emit_vop1`,
  `MUL_HI` reuses the VOP3 2-src emit, `CNDMASK` gets a dedicated `_emit_cndmask` —
  non-commutative, a=src0 false / b=vsrc1 true, VCC implicit).
- These are GFX9 **vector-only** ops, so the uniformity sweep forces their result
  DIVERGENT (`_mir_instr_unif`: `op >= VMOV && op <= CNDMASK → DIVERGENT`) — the udiv
  macro is then fully vector even for uniform operands (each lane computes identically).
- +10 byte-exact asserts (`test_gfx9_emit_div_primitives`). No behavior change to existing
  kernels (nothing produces these ops yet — the OpUDiv macro lowering is N.9b-2).

### Added — Phase N.9a (integer-division reciprocal encoders — 3.2.9 foundation)
- The GFX9 instruction encoders for the u32 float-reciprocal division macro (3.2.9):
  `src/gfx9_encode.cyr` adds `GFX9_VOP1_V_CVT_F32_U32` (0x06), `_V_CVT_U32_F32` (0x07),
  `_V_RCP_IFLAG_F32` (0x23), `GFX9_VOP3_V_MUL_HI_U32` (0x286), `GFX9_VOP2_V_CNDMASK_B32`
  (0x00) — all llvm-mc gfx900-verified, all reusing the existing parameterized encoders
  (no new encoder functions). +7 byte-oracle asserts (`test_gfx9_enc_div_primitives`,
  incl. the magic-constant `v_mul_f32 v, 0x4F7FFFFE, v`). The expansion (LLVM's 19-op
  vector udiv, design-verified over 5M+ pairs) lands in N.9b.

## [3.2.8] — 2026-06-17

The native **SPIR-V→GFX9 scalar f32/i32 compiler** — control flow plus full op breadth,
HW-verified on Cezanne. Builds on the 3.2.5–3.2.7 compiler MVP: **Phase N.7** adds
structured control flow (uniform `if` via `s_cbranch_scc0`, divergent `if` via the EXEC
mask), and **Phase N.8** adds the op breadth that makes scalar f32/i32 kernels real —
VOP3-literal + store + float-inline + const-fold constants, signed compares, the
GLSL.std.450 math library (min/max/sqrt/floor/fma/clamp/abs), and VOP2 const operands.
Every path is verified on real silicon; every bite was adversarially reviewed. Toolchain
pin 6.2.19 → 6.2.21. (int div/mod, vectors, and per-ext-set tracking are 3.2.9–3.2.11.)

### Added — Phase N.8b-8 (const-fold two-literal ops — scalar f32 compiler complete)
- **A binary op over two compile-time constants folds at lowering time** into a single
  materialized constant (`src/spirv_lower.cyr`: `_spirv_both_const` gate + `_spirv_const_fold`),
  instead of fail-loud once both sources are non-VGPR. Integers use i64 math masked to
  32 bits (logical `>>`); floats decode→f64-op→re-encode via the f32/f64 builtins. The
  folded result flows downstream as a constant (store-const materializes it, an add takes
  it inline). HW: `native_spirv_const_fold_e2e.cyr` (`gid.x + 6*7` → `gid.x + 42`).
- +14 fold-arith asserts (`test_spirv_const_fold`, int + float + the foldability gate);
  the `_spv_build_gid_kernel` tests were updated (its `1<<2` example now folds → 4 instrs)
  and a `test_gfx9_regalloc_uniform_salu` added to preserve the uniform-SALU→SGPR coverage
  that the folded `1<<2` used to provide (via `wgid.x << 2`, which doesn't fold).
- **With this, the native SPIR-V scalar f32/i32 compiler is complete** — arithmetic
  (+const operands), shifts/bitwise, converts, signed+unsigned compares, uniform+divergent
  control flow, GLSL min/max/sqrt/floor/fma/clamp/abs, inline constants, const-fold,
  load/store + store-const, all builtins, 1-D/2-D/3-D dispatch — all HW-verified on
  Cezanne. (int div/mod, vectors, per-ext-set → 3.2.9/3.2.10/3.2.11.)

### Added — Phase N.8b-7 (GLSL `FAbs` — closes the scalar f32 math library)
- **GLSL.std.450 `FAbs`** → `v_and_b32 dst, 0x7FFFFFFF, x` (clear the f32 sign bit;
  correct for finite/±inf/nan/±0). `MIR_OP_FABS` + `GISEL_V_ABS_F32` + `_emit_fabs`
  (the mask rides src0 as a trailing literal, x is vsrc1). HW: `native_spirv_fabs_e2e.cyr`
  (`abs(float(gid.x) - 4.0)` = 4,3,2,1,0,1,2,3 exact on Cezanne). +7 asserts (byte-exact
  emit + the lowering parse).
- **Cleanup:** the GISEL error codes were rebased 40/41 → 100/101 so they no longer
  share literal values with the (now-larger) GISEL op-tag enum — the op enum reached 41
  with `GISEL_V_ABS_F32`. All references are by-name; values stay disjoint from the MIR
  (20-27) and CMP (70-87) error bands. (Resolves the cosmetic overlap the N.8b-4 review
  flagged-and-refuted.)

### Added — Phase N.8b-6 (VOP2 const-operand — verified + covered)
- **A binary VOP2 op with a constant operand compiles** (`x * 2.0`, `x + 1.0`, `x | 5`):
  the constant rides `src0` (inline-capable, or a trailing literal) and the VGPR rides
  `vsrc1`. This was already correct — `_emit_vop2`'s commutative path swaps a non-VGPR
  operand into `src0` (and the downsample's `×0.25` literal already exercised it on HW) —
  so N.8b-6 adds coverage rather than new code: a byte-exact CPU test
  (`test_gfx9_emit_vop2_const`: `v_mul_f32 v5,2.0,v3` / `v_add_f32 v6,1.0,v3`, e32, no
  literal dword) + a HW program (`native_spirv_vop2_const_e2e.cyr`, `float(gid.x)*2.0`).
  Corrects the N.8b-3 note that implied VOP2 const placement was still pending.

### Added — Phase N.8b-5 (store-constant materialization)
- **Storing a constant value to a global buffer now compiles** (`out[i] = <const>`).
  A FLAT global store's data operand must be a VGPR, so `_emit_flat_store`
  (`src/gfx9_compile.cyr`) materializes a constant value into the scratch VGPR (the
  first-free one) with `v_mov_b32` — inline or trailing-literal source — then stores it.
  SSA-value stores are byte-identical (gated by `_cmp_store_value_is_const`).
  `_cmp_needs_vop3_scratch` → `_cmp_needs_scratch` now also detects store-const so the
  rsrc1 VGPR count covers the scratch. HW: `native_spirv_store_const_e2e.cyr`
  (`out[gid.x] = 0xCAFE`) on Cezanne. +7 byte-exact asserts (`test_gfx9_emit_store_const`).
  This closes the N.8b-4 limit (the signed-if test can now store a literal directly).

### Added — Phase N.8b-4 (signed integer compares + GLSL `FClamp`)
- **Signed integer compares** (`SLessThan`/`SGreaterThan`/`SLessThanOrEqual`/
  `SGreaterThanOrEqual`) lower through the existing S_CMP/V_CMP slots with the i32
  opcodes (`s_cmp_*_i32` → SCC for uniform, `v_cmp_*_i32` → VCC for divergent, with the
  same constant-operand predicate flip). `EQ`/`NE` stay sign-agnostic (reuse the u32
  forms). `src/gfx9_encode.cyr` adds the i32 SOPC/VOPC opcodes (llvm-mc-verified);
  `mir.cyr` the `ICMP_S*` ops; `spirv_lower.cyr` the opcodes + map; `gfx9_isel.cyr` the
  `_gisel_cmp_sopc`/`_gisel_vcmp` signed cases. HW: `native_spirv_signed_if_e2e.cyr`
  (`if (int(gid.x)-4 < 0)` selects gid 0..3 — an unsigned compare would select none).
- **GLSL.std.450 `FClamp`** → a single `v_med3_f32` (median-of-3 == clamp when lo≤hi).
  `MIR_OP_FCLAMP` + `GISEL_V_MED3_F32` (reuses the 3-src emit). HW:
  `native_spirv_fclamp_e2e.cyr` (`clamp(float(gid.x), 1.0, 4.0)`, f32 exact, bounds are
  inline floats from N.8b-3).
- +33 asserts (`test_gfx9_enc_signed_cmp` byte-oracle; `test_gfx9_isel_signed_compare`
  routing+flip; the lowering test gained FClamp). **Limit, tracked:** storing a *constant*
  value (`out[i] = 100`) needs VGPR materialization (FLAT store data must be a VGPR) —
  N.8b+ (the signed-if HW test stores `gid.x` instead).

### Added — Phase N.8b-3 (f32 inline constants — `fma(x, 2.0, 1.0)` compiles)
- **f32 constants in the GFX9 inline set (`±0.5/±1.0/±2.0/±4.0`) now encode as inline
  operands** instead of failing/needing a literal. `src/gfx9_encode.cyr`:
  `gfx9_inline_float` (bit-pattern → operand code 240..247, llvm-mc-verified).
  `src/gfx9_compile.cyr`: `_cmp_resolve` routes an f32-typed `OpConstant` through it
  (integers keep the integer inline range). This closes the N.8b-2 reject —
  `programs/native_spirv_fma_const_e2e.cyr` (`fma(float(gid.x), 2.0, 1.0)` = 2·gid+1)
  compiles + runs on Cezanne with `2.0`/`1.0` packed straight into the `v_fma_f32`
  source fields (no literal dword, no scratch).
- **Non-inline f32 constants are unchanged** — `0.25` is not in the inline set, so the
  downsample `×0.25` still emits a literal: its RSRC/byte oracle and all 9 prior
  compiled-kernel HW programs are byte-identical (verified). +14 asserts
  (`test_gfx9_inline_float` oracle incl. `0.25`/π → literal; `test_gfx9_emit_fma_inline_float`
  byte-exact). VOP2 ops still need the float const in src0 (operand placement is N.8b-4).

### Added — Phase N.8b-2 (GLSL.std.450 math — `Floor` + ternary `Fma`)
- **`Floor` and `Fma` join the ext-instruction front end.** `src/spirv_lower.cyr`:
  `Floor` → `MIR_OP_FFLOOR` (unary), `Fma` → `MIR_OP_FMA` (the ext-inst handler gained a
  ternary arity, operand 2 at word 7). `Fma` reaches the long-scaffolded
  `GISEL_V_FMA_F32`, which was mapped but never emitted before.
- `src/gfx9_compile.cyr` — `_emit_vop3_3src` (the VOP3 3-source emit, the encoder
  already packed `src2`) + `v_floor_f32` (VOP1); both opcodes llvm-mc gfx900-verified.
- `programs/native_spirv_fma_e2e.cyr` — `out[gid.x] = fma(float(gid.x), float(gid.x),
  float(gid.x))` = gid²+gid runs on Cezanne, f32 bits exact. **A non-inline FLOAT
  constant operand of a VOP3 (e.g. `fma(x, 2.0, 1.0)`) fails loud** — float-inline
  encoding (1.0→242, 2.0→244) is N.8b-3 (it will also re-touch the downsample RSRC/byte
  oracle, so it is its own bite). +15 asserts (`test_gfx9_emit_glsl_fma_floor` byte-exact;
  the lowering test gained Floor + the ternary Fma parse). The stale "unsupported op"
  emit sentinel (which used `V_FMA_F32`) now points at an invalid op number.

### Added — Phase N.8b-1 (GLSL.std.450 math — `OpExtInst` min/max/sqrt)
- **The GLSL.std.450 ext-instruction front end** — `OpExtInst` now lowers (it was
  unhandled). `src/spirv_lower.cyr`: `FMin`/`FMax` → `MIR_OP_FMIN`/`FMAX` (binary),
  `Sqrt` → `MIR_OP_FSQRT` (unary); unsupported instruction numbers fail loud. The MVP
  assumes the imported set is GLSL.std.450 (per-set tracking is N.8b+).
- `src/gfx9_isel.cyr` / `src/gfx9_encode.cyr` / `src/gfx9_compile.cyr` — `v_min_f32`
  / `v_max_f32` (VOP2) + `v_sqrt_f32` (VOP1), all llvm-mc gfx900-verified; the result is
  always VALU (float), uniformity is the generic operand meet (no special-casing).
- `programs/native_spirv_glsl_max_e2e.cyr` — `out[gid.x] = max(float(gid.x), 4.0)`
  compiles + runs on Cezanne; the f32 bit patterns match exactly (`max` is exact). +17
  asserts: `test_spirv_lower_glsl_extinst` (the CI-visible parse of FMax/Sqrt + fail-loud
  on an unknown number) and `test_gfx9_emit_glsl_math` (byte-exact min/max/sqrt).

### Added — Phase N.8a (VOP3-literal materialization — `gid * 100` compiles)
- **A VALU multiply (or any VOP3a op) by a non-inline constant now compiles + runs on
  Cezanne** — `programs/native_spirv_mul_literal_e2e.cyr`: `out[gid.x] = gid.x * 100`
  yields `out[i] = i*100`. This was the documented N.6 carry (`gid*100` used to fail
  `CMP_ERR_VOP3_LITERAL`; the 2-D test worked around it with `*16`).
- `src/gfx9_compile.cyr` — VOP3a has no literal operand form, so `_emit_vop3_2src`
  materializes a non-inline constant operand into a **scratch VGPR** (`v_mov_b32 vS,
  lit`) then uses it. The scratch is the first free VGPR (`gfx9_emit_program` computes it
  from the VGPR high-water — matches `gfx9_hw_vgpr`, no new public signature); when a
  kernel actually materializes, the rsrc1 VGPR count is bumped by one to cover it.
  Non-materializing kernels are byte-identical (the downsample/saxpy oracles + all 6
  prior compiled-kernel HW programs are unchanged). Two-literal VOP3 (const-foldable)
  still fails loud (N.8+). +7 asserts (`test_gfx9_emit_vop3_literal_materialize`,
  llvm-mc byte-exact for the `v_mov`/`v_mul` pair).

### Added — Phase N.7c-2b (EXEC-mask branch + HW — the divergent `if` is complete)
- **A compiled SPIR-V kernel with a divergent `if` runs correctly on Cezanne, with
  per-lane masking.** `programs/native_spirv_divergent_if_e2e.cyr`: `if
  (gl_GlobalInvocationID.x < 4) { out[gid.x] = gid.x + 7; }` over ONE workgroup of 8 —
  lanes 0-3 write `out[0..3]`, lanes 4-7 are masked off and `out[4..7]` stays the
  sentinel. That gap *within a single wave* is the proof EXEC gated individual lanes.
- `src/gfx9_isel.cyr` — a divergent `COND_BRANCH` lowers to `s_and_saveexec_b64`
  (EXEC &= VCC, old EXEC saved) + `s_cbranch_execz` (skip the then when no lane is
  active); the merge `LABEL` precedes its `s_or_b64` EXEC restore so a skip *or* a
  fall-through both land on the restore. Nested divergent ifs fail loud (single saved
  pair — N.8). `src/gfx9_compile.cyr` — `_emit_vopc` peer emitters for the trio,
  `S_CBRANCH_EXECZ` in the two-pass branch layout, and (only when the kernel has
  divergent CF) the saved EXEC is parked in the reserved pair `s[100:101]`: the regalloc
  cap drops to 100 and the rsrc1 SGPR count is bumped to cover s101 — non-divergent
  kernels are byte-identical (the downsample RSRC oracle is unchanged).
- `src/gfx9_encode.cyr` — `GFX9_REG_VCC_LO` (106). +13 asserts
  (`test_gfx9_isel_divergent_if` asserts the full 8-instr sequence;
  `test_gfx9_isel_divergent_if_nesting_rejected`). **N.7c — the divergent `if` — is
  complete, and with it N.7 control flow (uniform + divergent `if`).**

### Added — Phase N.7c-2a (divergent compare selection — `ICMP` → `v_cmp` → VCC)
- **A divergent integer compare now selects to `v_cmp` (VCC), not `s_cmp` (SCC).**
  `src/gfx9_isel.cyr`: `_gisel_vcmp` (MIR compare op → VOPC opcode) + `GISEL_V_CMP`; a
  divergent `ICMP` lowers to `V_CMP`, a uniform one stays `S_CMP`. Because VOPC's
  `vsrc1` is VGPR-only, when the second operand is a constant the isel moves it to
  `src0` and **flips the predicate** (`gid < 8` ⇒ `v_cmp_gt_u32 vcc, 8, gid`).
- `src/gfx9_compile.cyr`: `_emit_vopc` (resolves src0 via the shared operand path,
  `vsrc1` as a VGPR, VOPC opcode from `flags`>>8, trailing literal when needed) +
  the `GISEL_V_CMP` dispatch. regalloc + waitcnt already scan operands generically, so
  a divergent VGPR feeding a `v_cmp` extends its interval and waits on an outstanding
  load with no per-op change.
- **A divergent COND_BRANCH fails loud** (the EXEC-mask sequence is N.7c-2b) — never
  mis-emits an SCC branch on a VCC predicate. +12 asserts (`test_gfx9_isel_divergent_compare`
  covers both the flip and no-flip operand orders; `test_gfx9_isel_divergent_branch_rejected`).

### Added — Phase N.7c-1 (VOPC `v_cmp` encoders — divergent-branch foundation)
- **The GFX9 vector-compare encoder, llvm-mc gfx900-verified.** `src/gfx9_encode.cyr`:
  `gfx9_enc_vopc` + the u32 `v_cmp_*` opcodes (`lt`/`eq`/`le`/`gt`/`ne`/`ge`) — a
  per-lane compare whose result is the implicit VCC mask. This is the predicate for a
  divergent `if` (EXEC masking, N.7c-2): `s_and_saveexec_b64 saved, vcc` then
  `s_cbranch_execz merge`. src0 is the 9-bit operand (VGPR/inline), vsrc1 a VGPR — a
  VGPR-vs-constant compare puts the constant in src0 and flips the predicate. +7
  byte-oracle asserts (`test_gfx9_enc_vopc`). The EXEC-masking pipeline is N.7c-2.

### Added — Phase N.7b-2b (control-flow back-end + HW — the uniform `if` is complete)
- **A compiled SPIR-V kernel with a uniform `if` runs correctly on Cezanne.**
  `programs/native_spirv_uniform_if_e2e.cyr`: `if (gl_WorkGroupID.x == 0) { out[gid.x]
  = gid.x + 7; }` over a 2-workgroup grid — workgroup 0 writes `out[0..7]`, and the
  `s_cbranch_scc0` gates workgroup 1 out entirely (`out[8..15]` stays the sentinel).
- `src/gfx9_compile.cyr` — `gfx9_emit_program` gained a **two-pass branch layout**: a
  `LABEL` emits 0 bytes but records its byte offset; `S_BRANCH`/`S_CBRANCH` emit with
  a placeholder `simm16` and are patched afterward (`simm16 = (target − (branch+4))/4`,
  so forward branches resolve). `_emit_sopc` emits `S_CMP` (the SOPC opcode from
  `flags`>>8). Straight-line kernels are byte-identical (no LABEL/branch). +3 asserts
  (`test_gfx9_compile_uniform_if`: the empty-if resolves to `s_cbranch_scc0 +1` +
  `s_branch +0`). **N.7b — the uniform `if` — is complete.** (Divergent `if` is N.7c.)

### Added — Phase N.7b-2a (control-flow instruction selection)
- **The control-flow MIR ops now select to GFX9.** `src/gfx9_isel.cyr`: `MIR_OP_LABEL`
  → `GISEL_LABEL` (0-byte marker), `MIR_OP_BRANCH` → `GISEL_S_BRANCH`,
  `MIR_OP_COND_BRANCH` → `GISEL_S_CBRANCH` (skip to the merge/false target when
  `SCC==0`), and `MIR_OP_ICMP_*` → `GISEL_S_CMP` (result is SCC, not a register; the
  SOPC compare opcode rides in `flags` bits 8+). A divergent compare fails loud
  (v_cmp/VCC + EXEC is N.7c). Register allocation + s_waitcnt already traverse the
  control-flow list unchanged — the new ops carry no SSA result (LABEL/BRANCH/CBRANCH)
  and the S_CMP's operands are ordinary SSA/const reads. +15 asserts
  (`test_gfx9_isel_uniform_if`: lower→isel→regalloc→waitcnt over `if (wgid.x==0){}`).
  Byte emission (two-pass label/branch layout) + HW is N.7b-2b.

### Added — Phase N.7b-1 (control-flow front-end — multi-block lowering)
- **The SPIR-V→GFX9 compiler now lowers structured control flow into MIR.**
  `src/spirv_lower.cyr`: `OpLabel`/`OpBranch`/`OpBranchConditional`/`OpSelectionMerge`
  + the integer comparisons (`OpIEqual`/`OpINotEqual`/`OpU{Less,Greater}Than{,Equal}`)
  now lower (they previously failed loud). New MIR ops (`src/mir.cyr`):
  `MIR_OP_LABEL`/`BRANCH`/`COND_BRANCH`/`ICMP_*` — control flow is modelled as
  instructions in the flat list (no separate block array, so no `mir_mod_init`
  signature change), and the back-end will derive block layout by scanning for
  `LABEL`. The entry label is skipped (always at offset 0, never a branch target),
  so straight-line kernels lower byte-identically. The uniformity pass classifies an
  `ICMP` result as the meet of its operands — `wgid.x == const` is **uniform** (the
  `s_cbranch_scc` path). Loops (`OpLoopMerge`) + `OpPhi` still fail loud (a back-edge
  breaks the forward linear-scan; the MVP carries no merge-consumed values).
  +17 asserts (`test_spirv_lower_uniform_if` over a 3-block `if (wgid.x==0){}`).
  Codegen (isel/layout/regalloc/encode → HW) is N.7b-2.

### Added — Phase N.7a (control-flow encoders — the foundation)
- **The GFX9 control-flow instruction encoders, all llvm-mc gfx900-verified.**
  `src/gfx9_encode.cyr`: SOPP branches (`s_branch`, `s_cbranch_scc0/scc1` — the
  uniform path; `s_cbranch_execz/execnz` — the divergent path), a new `gfx9_enc_sopc`
  scalar-compare encoder + the u32 `s_cmp_*` opcodes (set SCC), and the 64-bit
  EXEC-mask ops (`s_and_saveexec_b64`, `s_andn2_b64`, `s_or_b64`, `s_mov_b64`) for
  divergent control flow. +14 byte-oracle asserts in `compiler.tcyr`. No pipeline yet
  (the MIR/lower/isel/regalloc/layout wiring for an `if`/merge is N.7b–c) — this is the
  verified-primitives bite, mirroring how N.0 lifted the base ISA before the compiler.
- **A compiled SPIR-V kernel can now use a 2-D/3-D workgroup grid + 2-D/3-D
  LocalSize, HW-verified on Cezanne.** `programs/native_spirv_2d_dispatch_e2e.cyr`:
  `out[gid.y*4 + gid.x] = gid.x*16 + gid.y` over a 2×2 workgroup grid × 2×2 LocalSize
  (4×4 global), via `gl_GlobalInvocationId.x/.y` — all 16 texels correct.
- **A compiled kernel can be dispatched on a logical COMPUTE queue (the queue's
  persistent timeline), HW-verified on Cezanne.** `native_compute_dispatch_cached_n_
  timeline` (the N-binding analog of the deadbeef timeline submit) + the compiled
  dispatch routes to it when a queue is current; `gpu_queue_wait_idle` blocks on the
  point. `programs/native_spirv_queue_dispatch_e2e.cyr` (`out[i]=3i+7`, 8/8 correct).
- **The SPIR-V `id_bound` ceiling is raised 128 → 256** (`NATIVE_SHADER_CAP_IDS`,
  `CMP_ISEL_CAP`) — the architectural max, since the regalloc free-at scratch +
  the `gfx9_compile`/`gfx9_waitcnt` per-id file-maps are `RA_MAX_REGS=256`-sized.
- `src/gfx9_abi.cyr` — `gfx9_abi_assign` now derives the TGID_X/Y/Z and
  LocalInvocationId component enables from the **max component each builtin is
  actually extracted with** (scanning the MIR EXTRACT instructions), instead of the
  1-D-only assumption. `gfx9_rsrc2` gained `tgid_z` + `tidig_comp_cnt` (RSRC2 bits 9
  + 11-12). Fixes the bug where a 2-D kernel read uninitialized registers for
  `wgid.y`/`lid.y` (the HW never preloaded them) — `gid.y` had been aliasing `gid.x`.
- `src/backend_native_pm4.cyr` — `native_pm4_build_compute_dispatch` takes the full
  `(ntx,nty,ntz, gx,gy,gz)`; `src/backend_native.cyr` — the compiled shmod carries
  `local_y`/`local_z` and the dispatch slot passes the `y/z` grid through (the prior
  fail-loud `y!=1` reject is removed). +tests in `compiler.tcyr` / `native.tcyr`.
- **Known gap (tracked, NOT silently dropped):** a VALU multiply by a constant > 64
  (e.g. `gid.x * 100`) hits `CMP_ERR_VOP3_LITERAL` — VOP3 has no inline form for a
  32-bit literal, so it needs constant materialization (a `v_mov` of the literal
  into a register first). That is Phase N.8 op-breadth; see the v3.2 punchlist.

## [3.2.7] — 2026-06-17

**The native SPIR-V → GFX9 compute compiler reaches the public API.** Building on
3.2.6 (the compiler HW-verified end-to-end, Phases N.2–N.5), this release closes the
v3.2.x native-compiler arc to the consumer surface: a real image kernel (a 2×2
box-filter downsample) compiles in-tree and **pixel-matches** a CPU reference on
Cezanne (N.5g — the named MVP exit); a consumer compiles + dispatches SPIR-V entirely
through `gpu_shader_module_create_spirv` + `gpu_compute_dispatch`, with the native
backend doing the compile, ISA staging, and RSRC/binding/LocalSize wiring behind the
slot (N.6 + N.6r); and the SPIR-V→GFX9 table builders are hardened against an
untrusted `id_bound` OOB write **before** that public path exposes the compiler
(N-HARDEN.1). Every phase adversarially reviewed; all findings fixed pre-merge. All
3461 CPU assertions pass; pin → 6.2.19.

### Added — Phase N.6r (SPIR-V compiled through the PUBLIC gpu_* API on native)
- **A consumer can now compile a SPIR-V compute kernel and dispatch it entirely
  through the public API on the native AMD backend** — no compiler internals at the
  call site. `gpu_shader_module_create_spirv(ctx, words, len)` routes to the native
  slot, which runs `gfx9_compile`, stages the ISA in a GTT BO at a context-allocated
  VA, and records the compiler's RSRC1/RSRC2 + binding count + LocalSize in a
  magic-tagged shader-module struct; `gpu_compute_dispatch(ctx, shmod, gx,1,1, bp)`
  detects the tag and dispatches through the generic N-binding composer (binding
  k → USER_DATA `s[2k:2k+1]`, NUM_THREAD_X = the compiled LocalSize). HW-verified on
  Cezanne: `programs/native_spirv_public_api_e2e.cyr` runs the 2-binding SAXPY
  (`y[i] = 3*x[i] + y[i]`) and all 8 lanes are correct. `make test-native-spirv-public-api-e2e`.
- The legacy 16-byte `(handle, va)` "deadbeef" dispatch path is untouched — the magic
  tag (`0x4D42444153484D31`, never a u32 GEM handle) discriminates a compiled module
  from the legacy pair, so `native_compute_store` + the three queue programs still pass.
- `src/backend_native.cyr` — `_backend_native_shader_module_create` (SPIR-V → compiled
  module; WGSL / pre-compiled GFX9 fail loud), `_backend_native_shader_module_release`
  (tag-checked VA-unmap + BO-release), and `_native_dispatch_compiled` (the compiled
  dispatch path with binding-array guards). bindings ≤ 16 (the USER_DATA ceiling); the
  binding array is count-prefixed `(handle, va)` pairs and its count must match the
  kernel's. +22 asserts in `tests/tcyr/native.tcyr` (struct layout + the kind gate +
  the dispatch binding guards + the tag-checked release).
- *MVP scope:* 1-D grid (a multi-dim grid is **rejected** — `GPU_ERR_WORKGROUP_LIMIT` —
  rather than silently dropping `y`/`z` workgroups); SPIR-V `id_bound` ≤ 128 (larger
  fails loud via the N-HARDEN.1 table gate); synchronous submit (a logical-queue/timeline
  compiled path is a later bite).
- *Adversarially reviewed (4 findings fixed pre-commit):* a sub-header (`byte_len < 20`)
  SPIR-V now fails before the `id_bound` header read (was an OOB read); the shader VA is
  reclaimed (LIFO) on every on-error path so a transient BO-create / va-map failure no
  longer permanently consumes the 2 GiB region; the release path's VA-not-reclaimed
  policy is documented.

### Security — Phase N-HARDEN.1 (unchecked OOB write in the SPIR-V table builders)
- **The SPIR-V→GFX9 table builders no longer trust the header `id_bound`.**
  `spirv_build_type_table` / `_const_table` / `_decoration_table`
  (`src/spirv_parse.cyr`) index a caller-provided buffer by every result `<id>`
  using the (untrusted) `id_bound`, and previously took no buffer-capacity
  parameter — so a crafted oversized `id_bound` (the validate gate only caps it at
  a loose `0x40000000`) ran the up-front `memset` and every per-id write past the
  buffer, silently corrupting memory and surfacing much later as a spurious
  `MIR_ERR_ID_OOR`. Each builder now takes a `cap` (table capacity in records),
  rejects `id_bound > cap` with `-SPIRV_ERR_ID_CAP` **before touching `out`**, and
  guards each per-id write (`id == 0 || id >= cap`). `gfx9_compile` threads the
  capacity from a new `CC_CAP_IDS` context field and surfaces any builder
  rejection as `CMP_ERR_TABLE`. Found via the N.5g adversarial review; it had
  already bitten development as a confusing `-25` when a caller sized its tables
  for `cap_ids` instead of `id_bound`. +8 asserts in `tests/tcyr/compiler.tcyr`
  (per-builder rejection + untouched-canary + the `gfx9_compile` integration
  reject). Closes the gap **before** N.6's `gpu_shader_module_create` SPIR-V path
  exposes the compiler to consumers.

### Added — Phase N.6 (multi-binding dispatch + a novel kernel on the GPU)
- **A compiled kernel the compiler never saw as hand-authored bytes runs on
  Cezanne with two real storage buffers.** `programs/native_spirv_saxpy_e2e.cyr`:
  a SAXPY-shape `y[lid.x] = 3*x[lid.x] + y[lid.x]` (uint, LocalSize 8) →
  `gfx9_compile` → dispatch reading `x` (binding 0 → `s0:s1`) and read-modify-
  writing `y` (binding 1 → `s2:s3`) → `y[i]` becomes `3*i + 100` for all 8 lanes.
  `make test-native-spirv-saxpy-e2e`.
- `src/backend_native_pm4.cyr` — `native_pm4_build_compute_dispatch`: a generic
  N-binding compute composer that lays each binding VA into USER_DATA per the
  compiler's ABI (binding k → `s[2k:2k+1]`) and uses the compiler's RSRC1/RSRC2
  verbatim (no scratch — a compiled MVP kernel does not spill).
- `src/backend_native.cyr` — `native_compute_dispatch_cached_n`: the cached submit
  with a variable BO list (fence + stub + each binding handle + shader + IB) so
  every storage buffer is resident.
- `tests/tcyr/native.tcyr` +4 asserts: a structural CPU test that N binding VAs
  land in the right USER_DATA slots with the compiler's RSRC. (Bounded by the
  16-SGPR USER_DATA limit ⇒ ≤8 bindings.)

### Added — Phase N.5g (a compiled image kernel — the MVP-exit downsample)
- **A 2×2 box-filter downsample, compiled in-tree from SPIR-V, pixel-matches a
  CPU box-filter on Cezanne.** `programs/native_spirv_downsample_e2e.cyr`: a
  single-channel `dst[i] = (src[a]+src[b]+src[c]+src[d]) >> 2` over each 2×2
  source block (`dst` 4×4, `src` 8×8, LocalSize 16) → `gfx9_compile` → 2-binding
  dispatch (`src` binding 0 → `s0:s1`, `dst` binding 1 → `s2:s3`) → every one of
  the 16 destination texels equals the average of its 2×2 source block. The
  reference is an **independent** CPU box-filter over the same seeded source, and
  `dst` is pre-seeded with a `0xBAADF00D` sentinel, so a no-op or wrong kernel
  fails rather than passing spuriously. Power-of-2 dims keep all index math in
  shifts/masks (`x=i&3`, `y=i>>2`, `aoff=(y<<4)+(x<<1)`) — no div/mod, which the
  compiler does not lower. The compiler handled a real image kernel (5
  `OpAccessChain` loads/store, the 2×2 offset arithmetic, accumulate, shift)
  through the full N.2–N.5 pipeline with no new compiler code — it reuses the N.6
  multi-binding composer + cached submit. `make test-native-spirv-downsample-e2e`.

## [3.2.6] — 2026-06-17

**Native SPIR-V → GFX9 compute compiler — HW-verified end-to-end on Cezanne
(Phases N.2–N.5).** Building on the N.0/N.1 foundation (3.2.5), the in-tree
compiler now lowers a SPIR-V compute kernel all the way to GFX9 ISA + a dispatch
descriptor and **runs it correctly on the AMD GPU**: SPIR-V parse → SSA MIR + GFX9
uniformity → instruction selection (SALU/VALU) → linear-scan register allocation →
`s_waitcnt` insertion → ISA encode → ABI/RSRC wiring → on-GPU dispatch. A compiled
`out[gl_LocalInvocationID.x] = lid.x*3 + 7` produced the correct per-lane results
on Cezanne (`native_spirv_compute_e2e`). All-CPU compiler, pure-Cyrius, no public
API change; toolchain pin → 6.2.18 (native f32 builtins — the hand-rolled f32 asm
shims retired). Every stage adversarially reviewed; ~20 findings fixed pre-merge.

### Added — Phase N.2a (MIR data model + GFX9 uniformity pass)
- `src/mir.cyr` — the SSA IR the SPIR-V→GFX9 compiler lowers through (stage N.2
  of `docs/proposals/v3.2-spirv-gfx9-native-lowering.md`; design via a 3-lens
  panel + synthesis). A `MirMod` header (80 B) wires four caller-provided,
  `<id>`-indexed buffers — values (40 B records: kind / distilled type /
  **uniformity** / def / payload), instructions (32 B, operands stored as SPIR-V
  `<id>`s so the SSA graph maps 1:1), an `OpAccessChain` access side-table, and
  blocks (one for the MVP, pre-shaped for N.7 control flow). Builders + accessors,
  `_mir_lower_type` (i32/u32/f32 + vec2-4; non-32-bit → `MIR_T_UNSUPPORTED`), and
  the **uniformity pass** (`_mir_meet` + a seed + single forward sweep:
  UNIFORM→SGPR/SALU vs DIVERGENT→VGPR/VALU — constants/WorkgroupId/buffer-base
  uniform, LocalInvocationId/GlobalInvocationId/divergent-offset-loads divergent).
  Pure data structures; the only dependency is the read-only N.1b type-table
  accessors, so it is testable in isolation with hand-built MIR.
- `tests/tcyr/compiler.tcyr` +87 asserts: type-distillation matrix, the
  `_mir_meet` truth table, builder/accessor round-trips, a SAXPY-shape hand-built
  MIR proving every value's GFX9 uniformity + the immediate-operand skip, block /
  synth-id helpers, the cap-exceeded / id-out-of-range error paths, plus the
  adversarial-review regression set (below).

### Fixed — N.2a adversarial review (5 confirmed findings, all fixed pre-merge)
- **Synth-id headroom / value-table OOB:** `mir_alloc_synth_id` hands out ids ≥
  `id_bound`, but the value-id ceiling and the vals[] capacity were both exactly
  `id_bound` — so synth ids were unusable (rejected by `mir_emit`/`mir_add_ptr`)
  and, via the unguarded `mir_set_*` builders, caused a 40-byte out-of-bounds
  write. Split the ceiling from `id_bound`: `mir_mod_init` gains a `cap_ids`
  param (vals sized `cap_ids * 40`); all value writes bound-check `cap_ids`.
- **`_mir_set_val` / `mir_set_*` missing bounds check:** added the id-0 sentinel
  + `cap_ids` guard the sibling builders already had (was an OOB-write gap on an
  untrusted/synth id).
- **`mir_add_ptr` accepted `result_id` 0:** clobbered the id-0 "no value"
  sentinel; now rejected.
- **`_mir_lower_type` unbounded recursion:** a crafted self-/mutually-referential
  vector component `<id>` recursed forever (untrusted-input stack-overflow DoS).
- **`_mir_lower_type` vector-of-vector corruption:** a nested-vector component
  produced a bogus non-`UNSUPPORTED` type (wrong base, lane count 6). Both fixed
  by requiring the vector component kind ∈ {INT,FLOAT,BOOL} before lowering.
- Regression asserts for all five added to `compiler.tcyr` (`test_mir_review_n2a`
  + a synth-id-as-result case).

### Added — Phase N.2b-1 (SPIR-V → MIR lowering, non-memory subset)
- `src/spirv_lower.cyr` — walks a validated SPIR-V compute module (via the N.1b
  parser + tables) and builds MIR (the N.2a model). `spirv_lower_module`
  validates the entry point, runs the **builtin-resolution gap-closing pass**
  (`_spirv_resolve_builtins` — the N.1b parser records Binding/DescriptorSet but
  NOT `OpDecorate BuiltIn`), seeds globals (constants → CONST; StorageBuffer/
  Uniform/PushConstant vars → BUFVAR with binding; Input+BuiltIn vars → BUILTIN),
  walks the entry-function body dispatching the i32/u32/f32 ALU set + conversions
  + `OpCompositeExtract` + the builtin `OpLoad` alias + `OpReturn`, then runs the
  N.2a uniformity sweep. Control flow → `LOWER_ERR_CONTROL_FLOW`, unmapped op →
  `MIR_ERR_UNSUPPORTED_OP`, missing GLCompute entry → `LOWER_ERR_NO_ENTRY` (all
  fail loud). The buffer memory path (`OpAccessChain` + buffer `OpLoad`/`OpStore`)
  is N.2b-2 and currently fails loud. Returns 0 or a negative error.
- `tests/tcyr/compiler.tcyr` +38 asserts: a GlobalInvocationId-arithmetic kernel
  lowered end-to-end (builtin resolve → load-alias → extract → ALU → uniformity,
  asserting the instruction stream + every value's class), the StorageBuffer seed
  path (on the N.1b typed-module fixture), the three fail-loud negatives
  (no-entry, control-flow, unmapped op), and the review-regression set (below).

### Fixed — N.2b-1 adversarial review (9 confirmed findings, all fixed pre-merge)
- **Untrusted-id out-of-bounds class (the big one).** `spirv_validate_stream`
  checks structure but NOT that in-instruction `<id>`s are `< id_bound`, and the
  lowering used them as raw table indices. A structurally-valid (validator-
  passing) crafted module could drive: (a) a **controlled-offset OOB write** —
  an `OpDecorate BuiltIn` target id into `out_bi[]`; (b) wild OOB **reads** — an
  ALU/extract/convert operand id (via `mir_emit` → `mir_run_uniformity`'s
  `vals[]` read), an `OpLoad` source id (`mir_val_kind`), a result-type/pointee
  id (`_mir_lower_type` → type table), and the seed-path variable id (`deco`/
  `out_bi` reads). Fixes: `mir_emit` now bounds non-immediate operands against
  `cap_ids`; `_mir_lower_type` takes `id_bound` and bounds its type ids (incl.
  the vector-component recursion); `_spirv_resolve_builtins` bounds the decorate
  target before the store; `_spirv_lower_load` bounds the source; the seed bounds
  the variable id + pointer-type id. All reject with a fail-loud error code.
- **Silent empty-body success.** An entry `<id>` with no matching `OpFunction`
  (or a body with no `OpFunctionEnd`) lowered to an empty MIR and returned OK;
  `_spirv_lower_body` now fails loud (`LOWER_ERR_NO_ENTRY`).
- Regression asserts for all of these added (`test_spirv_lower_n2b1_review`,
  5 crafted-module cases proving fail-loud + no OOB).

### Added — Phase N.2b-2 (SPIR-V → MIR lowering, buffer memory path) — completes N.2
- `spirv_lower.cyr` gains the memory path. `_spirv_lower_access_chain` (MVP shape
  pointer → struct{ runtimearray<scalar> }, exactly two indices) records a
  `(binding, byte-offset)` access in the ptr side-table: a **constant** array
  index folds to a `const_off` (overflow-guarded — `civ > 0x7FFFFFFF / stride`
  → `MIR_ERR_OVERFLOW`); a **dynamic** index emits a synth `IMUL(index, stride)`
  whose result is the offset. `_spirv_lower_load` (PTR src) and
  `_spirv_lower_store` emit `MIR_OP_LOAD` / `MIR_OP_STORE` referencing the ptr
  record (`a` = off_id so the uniformity sweep classifies the load; `b` = ptr
  index). Deeper nesting / non-zero struct member / non-pointer result-type all
  fail loud (`MIR_ERR_BAD_ACCESS_CHAIN`). The dynamic-index range-vs-array-length
  check is flagged as an N.6 / audit gate (the runtime length is not static here).
  The `consts` table threads back through the lowering (the access chain needs
  the member/array-index constant values).
- `tests/tcyr/compiler.tcyr` +42 asserts: the **full SAXPY** (`y[gid.x] =
  a*x[gid.x] + y[gid.x]`, two StorageBuffer bindings) lowered end-to-end — the
  9-instruction stream, the synth offset `IMUL`s, the two ptr records + bindings,
  and every value's uniformity (GID-indexed loads + the arithmetic all divergent)
  — plus access-chain variants (constant-index fold, offset overflow, bad member,
  and the review-regression cases below).

### Fixed — N.2b-2 adversarial review (2 confirmed findings, both fixed pre-merge)
- **vec3 (non-scalar) element stride miscomputation:** `stride = mir_type_count
  (elem) * 4` gives 12 for a `vec3` runtime-array element, but the buffer array
  stride is 16 — and nothing enforced the documented scalar-element MVP. The
  access chain now requires a scalar element (`MIR_ERR_BAD_ACCESS_CHAIN`
  otherwise); vector/aggregate elements + the `ArrayStride` decoration are
  deferred. (Latent: the wrong stride would become a GPU wrong-write once N.3
  ships.)
- **Constant array index not validated as an integer:** the const-fold path
  checked "is it a constant?" but not "is it an integer?", so a float constant's
  bits could be reinterpreted as the index. It now requires an i32/u32 const
  index (`MIR_ERR_BAD_ACCESS_CHAIN` otherwise) before the overflow-guarded fold.
- Regression asserts added (vec-element → bad-access-chain, float-index →
  bad-access-chain, integer huge-index → overflow).

### Added — Phase N.3 (GFX9 instruction selection)
- `src/gfx9_isel.cyr` — selects one abstract GFX9 op (`GISEL_*`) per MIR
  instruction over VIRTUAL registers (= MIR SSA `<id>`s; N.4 assigns physical
  regs, N.5 encodes). The load-bearing **SALU-vs-VALU** choice falls out of the
  N.2 uniformity: integer ops select the `S_*` form when the result is uniform
  and the `V_*` form when divergent; float ops are always VALU (GFX9 has no
  scalar f32 ALU). Load/store carry the ptr-table index + the access binding;
  `OpReturn` → `S_ENDPGM`. No class-coercion copies — the straight-line
  uniformity guarantees compatible operand classes (a uniform result has
  all-uniform operands); constant-bus / multi-SGPR cases are N.8. Output is a
  caller-provided buffer of 48-byte selected-instruction records; `gfx9_isel`
  returns the count or a negative error.
- `tests/tcyr/compiler.tcyr` +43 asserts: the SALU/VALU op-selection table, the
  **SAXPY** and **gid** kernels selected end-to-end (uniform `1<<2` →
  `S_LSHL_B32` vs divergent `i*4` → `V_MUL_LO_U32`, the f32 ALU → VALU, the
  load/store ptr-index + binding flow), plus cap-exceeded / unsupported-op /
  review-regression negatives.

### Fixed — N.3 adversarial review (2 confirmed findings, both fixed pre-merge)
- The integer-selection path read the result's uniformity without guarding two
  sentinel cases, silently picking the SALU form instead of failing loud: (a) a
  **result-less** integer ALU op (`dst` 0) read the `vals[0]` sentinel (= UNIFORM)
  → SALU; (b) an **UNKNOWN-uniformity** result (the N.2 sweep not run / a value it
  missed) → `div=0` → SALU for a possibly-divergent value. `_gisel_one` now
  rejects both with `GISEL_ERR_UNSUPPORTED_OP` (defensive hardening — N.4/N.5 are
  not wired yet, so no live miscompile, but it converts a silent mis-selection
  into a loud error). Regression asserts added.

### Added — Phase N.4a (register allocation)
- `src/gfx9_regalloc.cyr` — linear-scan allocation of the N.3 virtual registers
  (MIR SSA `<id>`s) to physical VGPR/SGPR numbers. Two independent files keyed by
  the N.2 uniformity (UNIFORM → SGPR, DIVERGENT → VGPR — the scalar-vs-vector
  decision is already made). Reuse via a per-register "free-at" step: a freed
  VGPR is reclaimed by a later divergent value (the reuse that lets a kernel's
  many SSA values fit a small register budget). NO SPILL — fail loud over the
  file cap (`RA_ERR_VGPR_OVERFLOW` / `_SGPR_OVERFLOW`). ABI-fixed registers are
  reserved by the caller via `sgpr_base`/`vgpr_base` (USER_DATA + TGID SGPRs,
  v0 = LocalInvocationId). Emits the VGPR/SGPR high-water marks N.6 feeds into
  RSRC1. Only SSA results are allocated (constants inline, builtins/buffers
  ABI/binding-resolved). Returns 0 or a negative error.
- `tests/tcyr/compiler.tcyr` +24 asserts: the **gid** kernel allocated exactly
  (incl. `%14` reclaiming `%12`'s freed `v1` and the uniform `1<<2` → `s8`), the
  **SAXPY** (7 divergent values reuse into v1-v4, VGPR high-water 5, no SGPR
  use), the VGPR-overflow / cap-too-large fail-louds, and the review-regression
  case below.

### Fixed — N.4a adversarial review (1 confirmed HIGH, fixed pre-merge)
- **VALU-op result misfiled into an SGPR.** isel always selects a VALU (`V_*`)
  op for float / `CVT` (GFX9 has no scalar f32 ALU), but regalloc chose the
  register file from the value's *uniformity* — so a float/CVT op with a
  **uniform** result (e.g. `CVT_F32` of `WorkgroupId`) had its VGPR-writing
  instruction assigned an SGPR (invalid encoding / silent corruption). The file
  now follows the selected op's destination class (`gisel_writes_vgpr`): `S_*`
  → SGPR, everything else with a result → VGPR. Integer ops already agreed (isel
  picks `S_*`/`V_*` by the same uniformity). Regression: a uniform `CVT_F32`
  result lands in a VGPR. (A uniform value held in a VGPR later feeding a SALU op
  is the operand-class-coercion case — flagged N.8.)

### Added — Phase N.4b (s_waitcnt insertion)
- `src/gfx9_waitcnt.cyr` — splices `s_waitcnt` into the N.3 selected-instruction
  list so no instruction reads the result of a still-outstanding memory op. GFX9
  loads are asynchronous (the dst register is invalid until the hardware `vmcnt`
  counter drains); reading early reads garbage — the compiler's top-tier
  correctness risk. The pass makes a use-before-wait **impossible by
  construction**: `vmcnt(0)` (`0x0F70`) before the first instruction that
  consumes an outstanding load result, and `vmcnt(0) lgkmcnt(0)` (`0x0070`)
  before `s_endpgm` whenever any memory op ran (so the wave does not retire
  before its stores land) — exactly the hand-authored downsample pattern, for the
  N.5 byte-match oracle. MVP policy is deliberately **conservative**: a use of any
  outstanding load waits for *all* of them (over-waiting is safe; the danger is
  under-waiting; the per-load count is N.8). Outstanding loads tracked by result
  `<id>`; runs on the isel list independently of regalloc (waits carry no
  register, the reg-map is id-keyed). New `GISEL_S_WAITCNT` op (simm in `a`,
  flagged immediate). Returns the new count or a negative error.
- `tests/tcyr/compiler.tcyr` +17 asserts: the **SAXPY** kernel (two loads, one
  `vmcnt(0)` before the f32 multiply covering both loads, the drain before
  `s_endpgm`, the exact simms), a no-memory kernel (zero waits, none before
  `s_endpgm`), the cap-exceeded / cap_ids-too-large fail-louds, and a
  `_wc_check_invariant` walker that **proves** no output instruction reads an
  un-waited load. Adversarial review (workflow): clean — 1 candidate, 0 confirmed
  (no under-wait / bounds gap survived verification).

### Added — Phase N.5a (GFX9 encode driver)
- `src/gfx9_compile.cyr` — the encode driver: walks the N.4 selected-instruction
  (GISEL) list + the regalloc map and emits a GFX9 ISA dword stream through the
  `gfx9_encode.cyr` encoders. `gfx9_emit_program(m, isel, n_isel, alloc, buf,
  pos)` returns the end byte position (the caller appends the prefetch pad).
  Resolves each operand to a physical register (regalloc map + a per-value
  file-map keyed by the *defining op's* class via `gisel_writes_vgpr` — not
  uniformity, the N.4a lesson), an inline constant, or a trailing 32-bit literal
  dword. Covers the single-dword formats the current isel emits — SOP2, VOP1
  (CVT), VOP2 (incl. the rev-operand shifts: value → `vsrc1`, amount → `src0`),
  SOPP (`s_waitcnt`/`s_endpgm`). Fail-loud (`CMP_ERR_*`) on FLAT / VOP3 / EXTRACT
  / builtin / buffer operands (N.5b+), the ≤1-literal-per-instruction rule, and a
  VGPR operand handed to a SALU op.
- `src/gfx9_encode.cyr` — added the SOP2 (`S_SUB_I32`/`S_LSHR_B32`/`S_AND_B32`/
  `S_OR_B32`/`S_XOR_B32`) and VOP2 (`V_ADD_F32`/`V_SUB_F32`/`V_XOR_B32`/
  `V_SUB_U32`) opcodes the full GISEL ALU set needs, each **llvm-mc gfx900
  verified**.
- `tests/tcyr/compiler.tcyr` +14 asserts: a self-consistent 9-instruction program
  (SOP2 inline+const, VOP1 CVT bootstrapping a VGPR, VOP2 commutative + literal,
  VOP2 rev-shift, SOPP) whose emitted bytes **byte-match llvm-mc gfx900
  ground-truth**, the unsupported-op / builtin-operand / cap_ids fail-louds, and
  the subtraction operand-file matrix below. Adversarially reviewed (workflow).

### Fixed — N.5a adversarial review (1 confirmed, fixed pre-merge)
- **Non-commutative subtraction was routed through the commutative VOP2 path and
  silently negated.** GFX9 `v_sub` computes `src0 - vsrc1` and `vsrc1` must be a
  VGPR, so a `divergent_var - constant` (VGPR minuend, non-VGPR subtrahend — the
  ubiquitous `idx - 1` pattern) had its operands swapped, computing `const - var`.
  Added a dedicated `_emit_vop2_sub` that emits `v_sub` when the subtrahend is the
  VGPR and `v_subrev` (new opcodes `V_SUBREV_U32`=0x36 / `V_SUBREV_F32`=0x03,
  llvm-mc-verified) when the minuend is the VGPR — both yielding `a - b`. (`ISUB`
  was untested by the original oracle, so the path was unexercised; the fix lands
  with a 3-case operand-file matrix for `ISUB` + `FSUB`.)

### Added — Phase N.5b-1 (compute ABI + RSRC wiring)
- `src/gfx9_abi.cyr` — the canonical compute ABI the compiler always emits, plus
  the `COMPUTE_PGM_RSRC1`/`RSRC2` dword computation. `gfx9_rsrc1(vgpr_hw,
  sgpr_hw)` derives the VGPRS/SGPRS fields from the regalloc high-water marks
  (`ceil(v/4)-1`; `ceil((s+2)/8)-1` with a +2 VCC reserve, floored at SGPRS=1);
  `gfx9_rsrc2(user_sgpr, tgid_x, tgid_y, trap)` packs the dispatch enables.
  `gfx9_abi_assign` scans the MIR for buffer bindings + builtins and fills a
  descriptor: binding k → USER_DATA SGPR pair `s[2k:2k+1]`, `WorkgroupId` →
  `s[user_sgpr..]` (TGID), `LocalInvocationId` → `v0..`, and the `sgpr_base`/
  `vgpr_base` the allocator reserves above the ABI region. `GlobalInvocationId`
  resolves to `-1` (it is `wgid*size+lid`, materialized by a later lowering step,
  not a single register).
- `tests/tcyr/compiler.tcyr` +12 asserts: `rsrc1(15,20)==0x2C0083` and
  `rsrc2(6,1,1,0)==0x18C` (the HW-verified downsample values), `rsrc1(4,4)` =
  `RSRC1_MIN`, `rsrc2(2,0,0,1)==0x44` (deadbeef), and the 2-binding +
  GlobalInvocationId ABI layout (user_sgpr, bases, binding/builtin resolution).
  Adversarially reviewed (workflow).

### Fixed — N.5b-1 adversarial review (1 confirmed LOW, fixed pre-merge)
- **`gfx9_rsrc1` SGPRS 4-bit field silently wrapped past 120 SGPRs.** `(sgprs &
  0xF) << 6` masked an overflow to a too-small allocation (`sgpr_hw=128` →
  SGPRS=0 = 8 SGPRs) instead of failing. Not currently reachable (no driver feeds
  large counts yet; GFX9 HW caps near 104 SGPRs) — defense-in-depth before the
  N.6 driver. `gfx9_rsrc1` now returns `-ABI_ERR_SGPR_OVERFLOW` /
  `-ABI_ERR_VGPR_OVERFLOW` on a field overflow; regression-tested (`rsrc1(4,120)`
  ok, `rsrc1(4,128)` / `rsrc1(300,20)` fail loud). (Noted for follow-up:
  `gfx9_regalloc` validates the SGPR cap against `RA_MAX_REGS`=256, the VGPR file
  size, not the ~104 GFX9 SGPR limit.)

### Added — Phase N.5b-2 (FLAT load/store + VOP3 mul encode)
- `src/gfx9_compile.cyr` — `gfx9_emit_program` now takes the `abi` descriptor and
  encodes `GISEL_GLOBAL_LOAD`/`_STORE` (FLAT **SADDR form**: the binding's
  USER_DATA base SGPR pair as `saddr` + the per-lane byte-offset VGPR as `vaddr` —
  no SGPR→VGPR move or 64-bit add for the divergent-offset case) and
  `GISEL_V_MUL_LO_U32` (VOP3 two-source, the `idx*stride` offset multiply; VOP3
  has no literal form, so an out-of-inline-range constant fails loud).
- `src/gfx9_encode.cyr` — `GFX9_FLAT_GLOBAL_LOAD_DWORD`=0x14 +
  `GFX9_VOP3_V_MUL_LO_U32`=0x285 (llvm-mc-verified).
- `tests/tcyr/compiler.tcyr` +10 asserts: a load→mul→store program byte-matching
  llvm-mc gfx900 (binding 0→`s0`, binding 1→`s2` via the ABI). Adversarially
  reviewed (workflow). (`GISEL_EXTRACT` builtin resolution stays N.5c.)

### Fixed — N.5b-2 adversarial review (3 confirmed FLAT-path gaps, fixed pre-N.5c)
- The FLAT emitters read the offset/value operands via raw `gfx9_reg` without
  validating them, so three not-yet-handled shapes silently emitted wrong bytes
  (all latent today — the pipeline is unwired — but they go live the moment N.5c
  wires it, so hardened now). The emitters now route those operands through a
  checked resolver + a binding range-check and **fail loud**:
  - a **const-offset access chain** (`off_id`=0) used to encode `vaddr=v255` and
    drop the byte offset → `CMP_ERR_FLAT_CONST_OFFSET` (the FLAT immediate-offset
    form is a later bite);
  - a **uniform / non-VGPR offset or store value** used to emit an SGPR index into
    the VGPR `vaddr`/`data` field → `CMP_ERR_FLAT_NONVGPR` (SGPR→VGPR
    materialization is a later bite);
  - a **binding past the loaded USER_DATA region** → `CMP_ERR_BINDING_RANGE`, and
    `gfx9_abi_assign` now rejects >8 bindings (`ABI_ERR_TOO_MANY_BINDINGS`, the
    16-SGPR USER_DATA cap). +4 regression asserts.

### Added — Phase N.5c (top-level driver + EXTRACT — the first SPIR-V→GFX9 oracle)
- `src/gfx9_compile.cyr` — **`gfx9_compile(ctx, spirv, n, isa, desc)`**, the
  top-level driver that chains the whole compiler over a caller-provided scratch
  context: `spirv_validate_stream` → type/const/decoration tables →
  `spirv_lower_module` (incl. the uniformity sweep) → `gfx9_isel` →
  `gfx9_abi_assign` → `gfx9_regalloc` (ABI-reserved `sgpr_base`/`vgpr_base`;
  GFX9 file caps 104/256) → `gfx9_waitcnt` → `gfx9_emit_program` →
  `gfx9_emit_prefetch_pad`. Writes the GFX9 ISA byte stream + a
  `[isa_len, rsrc1, rsrc2, user_sgpr, num_bindings]` descriptor; any stage's
  negative error short-circuits.
- `_emit_extract` — `GISEL_EXTRACT` of `LocalInvocationId.comp` → `v_mov(result,
  v[comp])` (the HW-loaded per-lane id). `WorkgroupId`/`GlobalInvocationId` fail
  loud (`CMP_ERR_UNSUPPORTED_BUILTIN`; the `wgid*size+lid` expansion is N.5c-2).
- `tests/tcyr/compiler.tcyr` +12 asserts: the **`EXTRACT(LID)→v_mov v?,v0`**
  byte-match (+ GID fail-loud), and **the first end-to-end oracle** —
  `_spv_build_saxpy_lid` (the SAXPY fixture re-indexed by LocalInvocationId)
  compiled through `gfx9_compile` to a coherent ISA stream (first instr the LID
  `v_mov`, terminating `s_endpgm` + the 64-byte prefetch pad) + the right
  descriptor (2 bindings, `user_sgpr=4`, `rsrc2=0x48` LID-only-no-TGID, RSRC1
  FLOAT_MODE flags).

### Fixed — N.5c adversarial review (1 confirmed CRITICAL, fixed pre-merge)
- **The SPIR-V validation gate was inverted — malformed input bypassed it.**
  `gfx9_compile` checked `spirv_validate_stream(...) < 0`, but that gate returns a
  *positive* error code (0 = OK, 1–11 = errors), so `< 0` never fired: a bad-magic
  / truncated / overrun module sailed past validation into the table builders
  (which assume a validated stream) → out-of-bounds reads on untrusted input. Now
  rejects any non-zero with `CMP_ERR_VALIDATE`; regression test added (a bad-magic
  module is rejected, not crashed). (Caught by a read-only Explore-agent review —
  the no-file-write rule held: zero scratch files left behind.)

### Added — Phase N.5c-2a (EXTRACT file-class fix + SOP1 `s_mov` + `EXTRACT(WGID)`)
- `src/gfx9_isel.cyr` — `gisel_result_is_vgpr(m, out, i)`: the authoritative
  register-file of an instruction's result. For `GISEL_EXTRACT` it follows the
  result's **uniformity** (`WorkgroupId` → SGPR, `Local`/`GlobalInvocationId` →
  VGPR) — a builtin extract just reads that builtin's register; for every other op
  it stays `gisel_writes_vgpr(op)`. Replaces the bare `gisel_writes_vgpr` call in
  **both** `gfx9_regalloc` (the file decision) and `gfx9_compile`'s encode
  file-map so the two never disagree. (`gisel_writes_vgpr` alone can't decide
  EXTRACT — it lacks the operand.)
- `src/gfx9_encode.cyr` — `gfx9_enc_sop1` + `GFX9_SOP1_S_MOV_B32` (llvm-mc-verified,
  `s_mov_b32 s8,s6 = 0xBE880006`).
- `src/gfx9_compile.cyr` — `_emit_extract` resolves `WorkgroupId.comp` →
  `s_mov(result, s[user_sgpr+comp])` (the TGID SGPR); `LocalInvocationId.comp`
  stays `v_mov(result, v[comp])`. `GlobalInvocationId` still fails loud (the
  lowering expands it — N.5c-2b).
- `tests/tcyr/compiler.tcyr` +9 asserts: a uniform WGID extract is allocated an
  SGPR and emits `s_mov s3, s2`; a divergent LID extract is allocated a VGPR and
  emits `v_mov v1, v0` (the file-class fix proven through regalloc + encode); plus
  the review-regression below. All prior divergent extracts unchanged.

### Fixed — N.5c-2a adversarial review (1 confirmed, fixed pre-merge)
- **`EXTRACT` didn't fail loud on an `UNKNOWN`-uniformity result.** Its register
  file is now decided from the result's uniformity, so an unclassified result
  (the N.2 sweep not run / a value it missed) would be silently filed to an SGPR —
  a LID extract that should be a VGPR would then get a `v_mov` with an SGPR dst.
  `_gisel_one` now rejects a result-less or `MIR_UNKNOWN` EXTRACT with
  `GISEL_ERR_UNSUPPORTED_OP`, mirroring the integer-ALU guard (N.3). Not reachable
  in the normal `gfx9_compile` flow (uniformity always runs before isel) —
  defensive hardening; regression test added.

### Added — Phase N.5c-2b (GlobalInvocationId expansion — the real GID SAXPY compiles)
- `src/spirv_lower.cyr` — `OpCompositeExtract` of a `GlobalInvocationId` load now
  **expands** to `gid.comp = WorkgroupId.comp · local_size_comp +
  LocalInvocationId.comp` (it is not a hardware register). `_spirv_expand_gid`
  synthesizes the two primitive builtins + their extracts + an `IMUL` (by the
  `LocalSize` dim, via `spirv_find_local_size`, default 1) + an `IADD` keeping the
  original result `<id>`. The uniformity sweep then classifies the wgid-extract +
  mul **UNIFORM** (→ `s_mul`) and the lid-extract + add **DIVERGENT** (→ `v_add`),
  and the N.5c-2a file-class rule places wgid in an SGPR, lid in a VGPR — the
  natural compute index lowering. `local_size` is threaded
  `spirv_lower_module → _spirv_lower_body → _spirv_lower_one_instr`; the `comp`
  is bounded ≤ 2 (vec3) before the `lsz` read (untrusted-input guard).
- `tests/tcyr/compiler.tcyr` — the **real GlobalInvocationId-indexed SAXPY now
  compiles end-to-end** (`test_gfx9_compile_saxpy_gid`: `rsrc2` gains `TGID_X`,
  first two instrs the wgid `s_mov` + lid `v_mov`) and a direct lowering-shape
  test (`test_spirv_lower_gid_expansion`: instrs 0-3 = extract/extract/imul(×64)/
  iadd with the right builtins + uniformity). The two base fixtures
  (`_spv_build_saxpy`, `_spv_build_gid_kernel`) were re-indexed to
  **LocalInvocationId** so the pipeline-shape tests stay single-extract;
  `_spv_build_saxpy_gid` re-indexes by GID for the expansion tests. **Closes
  N.5c-2 — a divergent-index compute kernel compiles SPIR-V → GFX9 end-to-end.**

### Fixed — N.5c-2b adversarial review (2 confirmed, same root, fixed pre-merge)
- **Synth-id overflow could silently OOB-write `vals[]`.** `mir_alloc_synth_id`
  had no `cap_ids` ceiling check, and `_spirv_expand_gid` didn't check the
  `mir_set_builtin` returns — so with tight `cap_ids` headroom (a kernel whose
  synth ids — 5 per GID extract + the access-chain offsets — exceed `cap_ids`) an
  out-of-range id could be written past the value table (defended only
  coincidentally by downstream `mir_emit` operand bounds). `mir_alloc_synth_id`
  now returns `-1` at the ceiling; every caller (`_spirv_expand_gid`, the
  access-chain offset) checks it; `_mir_set_val` rejects `id <= 0` (was `== 0`).
  Regression test: a `cap_ids` too tight for the GID expansion fails loud
  (`MIR_ERR_ID_OOR`), not a corrupt write.

### Added — Phase N.5d-2 (a compiled SPIR-V kernel runs on the GPU — MVP reached)
- **The in-tree SPIR-V→GFX9 compiler is HW-verified end-to-end on Cezanne.**
  `programs/native_spirv_compute_e2e.cyr` hand-authors the SPIR-V for
  `out[gl_LocalInvocationID.x] = lid.x*3 + 7` (LocalSize 8), runs it through
  `gfx9_compile` to GFX9 ISA + an RSRC descriptor, publishes the ISA to a GTT BO,
  dispatches one 8-thread workgroup, and reads back **all 8 lanes correct**
  (7,10,13,16,19,22,25,28) from the GPU — per-lane arithmetic, so it cannot be a
  constant store. `make test-native-spirv-compute-e2e`.
- `src/backend_native_pm4.cyr` — `native_pm4_build_compute_generic`: a generic
  single-binding compute dispatch composer (the proven Cezanne scaffold with
  parameterized RSRC1/RSRC2, binding-0 USER_DATA VA, and NUM_THREAD_X) that
  dispatches a compiled shader rather than a hand-authored one.
- `tests/tcyr/native.tcyr` +4 asserts: a structural CPU test that the compiler
  RSRC, binding VA, and NUM_THREAD wire into the generic composer's PM4. (Scope:
  1 binding, LID index, no TGID — the multi-binding/TGID generic dispatcher is
  N.6.)

### Changed — Phase N.5d-1 (dispatch seam: parameterized compute RSRC)
- `src/backend_native_pm4.cyr` — `native_pm4_build_compute_downsample` now takes
  `rsrc1`/`rsrc2` as parameters instead of hardcoding `0x2C0083`/`0x18C`, so a
  **compiler-derived** `gfx9_rsrc1`/`gfx9_rsrc2` can flow into the compute dispatch
  packet (the N.5d seam). The internal mipmap caller passes the hand-authored
  shader's values; `tests/tcyr/native.tcyr` proves an alternate (compiler-shaped)
  RSRC flows through where the hardcode used to be. (The `_store_deadbeef` composer
  stays fixed — it dispatches the constant test shader, not a compiled one.)
- **Toolchain pin → `cyrius = "6.2.18"`** (tracking upstream; was 6.2.15).
  6.2.18 lands the native-float `f32_from` / `f32_to` builtins (the f32 conversion
  gap — `cvtsd2ss`/`cvtss2sd` on x86, `fcvt` on aarch64).
- `cyrius.cyml` `[lib].modules` + `src/lib.cyr` include the compiler modules
  `mir.cyr` / `spirv_lower.cyr` / `gfx9_isel.cyr` / `gfx9_regalloc.cyr` /
  `gfx9_waitcnt.cyr` / `gfx9_abi.cyr` / `gfx9_compile.cyr` (after
  `spirv_parse.cyr`).

### Removed — f32 inline-asm shims (the 6.2.19 toolchain fold-in)
- `src/color.cyr` — retired the three hand-rolled **x86-64 SSE2 inline-asm**
  float shims now that the toolchain provides native-float builtins:
  `f64_to_f32` → `f32_from`, `f32_to_f64` → `f32_to`, and `int_ratio_to_f32` →
  `f32_from(f64_div(f64_from(n), f64_from(d)))`. The descriptive names are kept as
  the GPU-boundary idiom (thin builtin wrappers; ~30 call sites in `color.cyr` /
  `vertex.cyr` / `backend_native.cyr` unchanged). Byte-identical f32 output
  (the pinned `int_ratio` / conversion vectors in `core.tcyr` pass unchanged) and
  **`src/` now contains zero inline asm** — fully portable Cyrius, with the
  aarch64 NEON path carried by the builtins.

### Notes
- Cyrius reserves `mod` (modulo) as a keyword — the MIR module handle parameter
  is `m`, not `mod`.

## [3.2.5] — 2026-06-16

**Native SPIR-V → GFX9 compiler — foundation (Phases N.0 + N.1).** The first two
stages of the in-tree compute compiler
(`docs/proposals/v3.2-spirv-gfx9-native-lowering.md`), both pure CPU with no
public-API change. **N.0** lifts the hand-authored GFX9 ISA into
operand-parameterized encoders proven byte-identical against ~90 known-good
dwords, then re-expresses the six HW-verified shader builders through them (zero
byte change, the proposal's round-trip regression check). **N.1** adds the SPIR-V
front end: `spirv_validate_stream`, the untrusted-input rejection gate, plus the
type / constant / decoration lookup tables the lowering (N.2) will consume.
Toolchain **6.2.14 → 6.2.15**. CPU suite 2908 → **3077** assertions.

### Added — Phase N.0 (native SPIR-V→GFX9 compiler: encoder lift + byte oracle)
- `src/gfx9_encode.cyr` — operand-parameterized GFX9 instruction encoders, the
  output stage of the in-tree SPIR-V→GFX9 compute compiler
  (`docs/proposals/v3.2-spirv-gfx9-native-lowering.md`). One pure encoder per
  compute-format the compiler emits — VOP1, VOP2, VOP3a, SOP2, SOPP, SMEM,
  FLAT(global) — plus VOP src-operand helpers (`gfx9_vgpr` / `gfx9_sgpr` /
  `gfx9_inline_int`) and per-format opcode constants. Pure byte math, no deps.
- `tests/tcyr/compiler.tcyr` — the N.0 regression ORACLE (118 asserts): every
  encoder reproduces, byte-for-byte, the hand-authored dwords in
  `backend_native_shaders.cyr` (each already llvm-mc-round-tripped on gfx90c) —
  the `store_deadbeef` shader, the full `downsample_2x2` SOP2/VOP1/VOP2/VOP3a
  stream, and the textured-FS SMEM/`v_mul_f32`/`v_cvt` dwords — plus a capstone
  that rebuilds `store_deadbeef` wholly through the encoders and `memeq`s the
  HW-verified builder's output. The safety net before any *generated* code exists.
- `scripts/disasm-shaders.sh` — a per-form llvm-mc round-trip section: one
  representative encoder output per GFX9 format, each decoded to confirm it is a
  valid gfx90c encoding of the expected mnemonic (independent of the Cyrius
  oracle).
- `gfx9_encode.cyr` emit helpers: `gfx9_emit32` (store one dword + advance — the
  stream primitive the N.5 encode stage will drive) and `gfx9_emit_prefetch_pad`
  (the AMDGPU-mandated 16 × `s_nop 0` tail, lifted from the loop that was
  duplicated in all six shader builders).

### Changed — N.0 follow-on refactor (shader builders now emit through the encoders)
- All six hand-authored builders in `backend_native_shaders.cyr`
  (`store_deadbeef`, `downsample_2x2`, `solid_red`, `fullscreen_triangle_vs`,
  the two textured FSes) re-expressed from raw `store32(0xLITERAL)` dwords to
  operand-level `gfx9_emit32(buf, p, gfx9_enc_*(...))` calls — self-documenting,
  no magic dwords, and the proposal's "each fixed shader round-trips to its
  known bytes through the new encoders" regression check. **Byte-identical:**
  guarded by the pre-existing per-dword golden / checksum tests in `native.tcyr`
  (e.g. the downsample's `179445143226` dword checksum) — the full suite is the
  proof the produced bytes did not move. The duplicated `s_nop` pad loop is now
  one `gfx9_emit_prefetch_pad` call.
- `cyrius.cyml` `[lib].modules` + `src/lib.cyr`: `src/gfx9_encode.cyr` moved to
  **before** `backend_native_shaders.cyr` (it is now the builders' dependency;
  same "no deps" tier, after `_amdgpu`).

### Unblocked
- Toolchain pin **6.2.14 → 6.2.15** (`cyrius.cyml` + CLAUDE.md): upstream 6.2.15
  repairs the macOS benchmark-timing path and a stdlib fix. `cycc` on the dev box
  is already 6.2.15; the full suite + smoke + dist are green on it.

### Added — Phase N.1 (SPIR-V parser: validate gate + lookup tables)
- `src/spirv_parse.cyr` — the compiler's front end (stage N.1 of
  `docs/proposals/v3.2-spirv-gfx9-native-lowering.md`). Word/header accessors,
  `(opcode, wordcount)` instruction decode, and `spirv_validate_stream` — the
  UNTRUSTED-INPUT REJECTION GATE: header via the Phase S `_spirv_validate`
  (bad-magic / short / unaligned / byte-swapped / id-bound / over-cap) plus a
  whole-stream instruction walk that rejects a zero word count (would not
  advance) and any instruction that runs past the end. Plus probes:
  `spirv_count_instructions`, `spirv_find_entry_point` (GLCompute), and
  `spirv_find_local_size`. Pure byte walking, no syscalls/alloc; included after
  `wgpu_descriptors.cyr` so it reuses `_spirv_validate`.
- `spirv_parse.cyr` N.1b — the type / constant / decoration LOOKUP TABLES the
  SSA model N.2 lowers from: caller-provided buffers of `id_bound` fixed-size
  records indexed directly by `<id>` (no hashmap, no alloc → callers/tests stay
  stack-based). `spirv_build_type_table` (void/bool/int/float/vector/array/
  runtime-array/struct/pointer/function, with per-op `wc` guards so operand
  reads stay inside each instruction), `spirv_build_const_table` (scalar
  OpConstant), `spirv_build_decoration_table` (Binding / DescriptorSet, -1 =
  absent) + their accessors.
- `tests/tcyr/compiler.tcyr` +51 parser asserts: a minimal GLCompute fixture for
  N.1a (every accessor/probe + **5 rejection cases** — bad magic, truncated
  header, zero id-bound, zero word count, instruction overrun) and a typed-module
  fixture for N.1b (type/const/decoration table contents + absent-id defaults).

### Notes
- EXP (graphics color/pos export) and MIMG (image load/sample) dwords stay raw
  literals in the builders — the proposal scopes the compiler compute-only, so
  those encoders land with a future graphics/texture phase. Flagged inline in
  each affected builder; the existing byte-pinned tests still cover them.

### Security
- The SPIR-V parser is a new UNTRUSTED-INPUT boundary (a consumer's toolchain
  produced the bytes). `spirv_validate_stream` is the rejection gate — header via
  `_spirv_validate` (bad-magic / short / unaligned / byte-swapped / id-bound /
  over-cap) + a per-instruction word-count walk rejecting zero-wc (would not
  advance) and stream overrun — and every table builder bounds-guards each
  operand read by the instruction's declared word count. 5 malformed-input
  rejection tests. Audit: `docs/audit/2026-06-16-phaseN01-audit.md` — 0 findings.

### Metrics
- CPU suite **2908 → 3077** assertions (N.0 encoder oracle +118, N.1 parser +51);
  **13** domain test files (new `compiler.tcyr`). Bundle 16094 → **16814** lines
  (gfx9_encode + emit helpers + spirv_parse; builder bodies trade magic dwords
  for encoder calls).

### Next
- **3.2.5 content (N.0 + N.1) is complete** — ready to cut. Then N.2 (MIR +
  uniformity lowering, `src/mir.cyr` + `src/spirv_lower.cyr`) opens 3.2.6.

## [3.2.4] — 2026-06-16

**SPIR-V shader ingestion on wgpu (Phase S).** The byte-polymorphic shader
boundary gains an explicit source-KIND tag, so a consumer can hand mabda a
pre-assembled **SPIR-V** binary (`u32` word stream, magic `0x07230203`) and the
wgpu backend creates a shader module from it — a peer frontend to WGSL, which
stays the default. HW-verified on a wgpu-native box: a SPIR-V module renders
**byte-identical** to the equivalent WGSL (`spirv_e2e` cross-source identity).
Native SPIR-V→GFX9 lowering is Phase N (fail-loud here). Toolchain
**6.2.12 → 6.2.14**. CPU suite 2882 → **2908** assertions.

### Added

- **`gpu_shader_module_create_spirv(ctx, words_ptr, byte_len)`** — create a
  shader module from a SPIR-V binary (wgpu). `byte_len = word_count * 4`.
- **`ShaderSourceKind`** enum (`SHADER_SRC_WGSL`/`SPIRV`/`GFX9`) — the explicit
  tag the shader-create slot now carries (the bytes' meaning is no longer purely
  the bound backend, since wgpu accepts both WGSL and SPIR-V).
- `wgpu_shader_source_spirv` (the `WGPUShaderSourceSPIRV` descriptor, codeSize in
  **words**) + `WGPU_STYPE_SHADER_SOURCE_SPIRV` + `_spirv_validate`
  (magic/align/bound + a 16 Mi-word cap; rejects byte-swapped binaries) — all
  pinned vs webgpu.h v29.
- Source-kind-aware shader cache: `_shader_hash_n` (length-explicit — SPIR-V has
  embedded NULs — with the kind folded into the seed; WGSL is the identity fold,
  so legacy keys are byte-stable) + `shader_cache_{get,set,get_or_compile}_spirv`.
- `deps/wgpu_main.c` requests the `ShaderSourceSPIRV` instance feature (the
  reference launcher; see Migration).
- `programs/spirv_e2e.cyr` + `make test-spirv-e2e` — the HW cross-source-identity
  e2e (a glslang+spirv-link, spirv-val-clean fullscreen-triangle module).

### Changed

- **Toolchain pin 6.2.12 → 6.2.14.**
- The shader-create backend slot widened `(ctx, bytes, n, kind)` (fncall3→4) —
  **no slot-offset / `BACKEND_SIZE` change**, the completeness walk is untouched.
  `gpu_shader_module_create` keeps its public signature and forwards the bound
  backend's default kind (WGSL on wgpu, GFX9 on native) — no consumer call-site
  churn.

### Fixed

- **Validate-before-hash** in `shader_cache_get_or_compile_spirv` — never key the
  cache on a malformed SPIR-V blob (defense-in-depth; Phase S review).

### Breaking / Migration

- **Consumers that copy `deps/wgpu_main.c` must carry the 4-line instance-feature
  edit** (`requiredFeatureCount=1` + `requiredFeatures = {ShaderSourceSPIRV}`) to
  use SPIR-V shaders. WGSL is unaffected. mabda cannot detect a feature-less
  instance before the create call, so a SPIR-V `createShaderModule` against an
  un-updated launcher returns `0` (the fail-loud null) — `gpu_shader_module_create_spirv`
  surfaces that as a clean 0, not a crash.

### Security

- One adversarial review workflow over the Phase S diff (FFI descriptor offsets +
  `_spirv_validate` completeness + the slot/kind/cache integration) — **0 CONFIRMED
  findings** (one LOW defense-in-depth note on the dead-in-tree cache path,
  dismissed; the validate-before-hash reorder lands anyway). SPIR-V binaries are
  structurally validated before crossing the FFI; the embedded test binary is
  `spirv-val`-clean. `docs/audit/2026-06-16-phaseS-audit.md`.

### Metrics

- CPU assertions 2882 → **2908**. Toolchain 6.2.12 → 6.2.14. `Backend` unchanged
  (280 B — the slot widened in signature only, no new offset).

### Next

- **Phase N (3.2.5–3.2.9)** — native SPIR-V→GFX9 ISA compiler (encoder-lift +
  byte-oracle → MIR → regalloc → kernels). Then Phase F (f64), Phase R
  (render-graph multi-queue). Plus the TS follow-ons (from_context caps, BC6H).

## [3.2.3] — 2026-06-16

**Native compressed (BC) + filtered texture sampling (Phase TS.6–8).** Completes
the v3.2.x arc's native-sampling story (`docs/development/3-2-punchlist.md`
Phase TS): the **native AMD** backend now samples **block-compressed** textures
(BC1/BC3/BC4/BC5/BC7) and does **bilinear / scaled** filtering — not just the
RGBA8/linear point sampling of 3.2.2. The whole path is HW-verified on Cezanne:
SDMA SW_64KB_S tiling (TS.6) → BC sampling pixel-exact vs a CPU decode (TS.7) →
bilinear blends vs point (TS.8). **ETC2/ASTC are resolved HW-blocked on AMD**
(`vulkaninfo`: `textureCompressionBC=true`, `ETC2`/`ASTC=false`) — the cap stays
BC-only. Toolchain **6.2.11 → 6.2.12**. CPU suite 2702 → **2882** assertions.

### Added

- **Native BC compressed sampling (BC1/BC3/BC4/BC5/BC7).** A compressed
  `gpu_texture_create_2d_sampleable` builds a SW_64KB_S-tiled surface + a BC T#;
  `gpu_texture_write`/`read` route through an SDMA `COPY_TILED_SUB_WINDOW`
  (L2T/T2L) bridge; the `image_sample` FS does the TA block-decode. HW-verified
  pixel-exact vs a CPU decode by `native_compressed_sample_e2e` (BC1 RGB565
  endpoints + checker, BC4→(R,0,0,1), BC5→(R,G,0,1), BC3 RGB+alpha, BC7 mode-6).
- **Native bilinear / scaled sampling (TS.8).** The textured FS multiplies the
  fragment position by a per-draw scale (`tex_dim/rt_dim`, f32, from the
  descriptor tail), and `gpu_render_pass_bind_texture` rebuilds the S# from the
  bound `gpu_sampler_create` (POINT/BILINEAR × CLAMP/WRAP). HW-verified by
  `native_bilinear_sample_e2e` (POINT = exact texels, BILINEAR = blends).
- **Native capability advertisement** — `gpu_caps_native_texture_compression()`
  (sibling of the wgpu adapter detector) + `native_texfmt_sampleable(fmt)` (the
  per-format source of truth, BC6H-aware), so a consumer populates a native
  context's caps the same way as wgpu (strikes the "storage-only" limitation).
- Byte-builders + helpers: `native_sdma_build_copy_tiled` (TS.6 COPY_TILED),
  `native_tex_tiled_params` / `native_tex_build_tiled_copy_packet` (awb-1 epitch),
  `native_tex_desc_cpu_addr`, `int_ratio_to_f32` (the float shim — see below).
- e2e programs `native_tiled_texture_roundtrip` (BC1+BC7 L2T→T2L identity),
  `native_compressed_sample_e2e`, `native_bilinear_sample_e2e` + `make` targets.

### Changed

- **Toolchain pin 6.2.11 → 6.2.12.**
- Both textured FS builders (`image_load`, `image_sample`) gained the per-draw
  scale `s_load_dwordx2` + `v_mul_f32` (108/112 → **124** B each; llvm-mc-verified
  + byte-pinned). No PS register/ABI change (`s[12:13]` fits `RSRC1_PS MIN|1`).
- `native_gfx9_image_descriptor` gained an explicit `epitch` param + per-format
  `DST_SEL` (BC4→X001, BC5→XY01, ETC2_RGB→XYZ1; else identity).
  `native_gfx9_sampler_descriptor` gained `unnorm` (FORCE_UNNORMALIZED).
- `NATIVE_TEXCOMP_SUPPORTED = MABDA_TEXCOMP_BC` — native BC create+sample on by
  default; the create slot gates per-format via `native_texfmt_sampleable`.

### Fixed

- Adversarial-review fixes (3 review workflows; `docs/audit/`): **BC6H gated off**
  (HDR float decoded into an RGBA8_UNORM RT = silently-wrong; HIGH); **per-format
  DST_SEL** (identity swizzle broadcast a 1-channel BC4 to (R,R,R,R); HIGH, caught
  by adding the BC4/BC5 sample probes); **staging-VA leak** (per-copy bump-VA
  exhaustion → a fixed re-used staging VA; MED); **partial-create GEM handle leak**
  (root-fixed in `_native_bo_create_domain`; LOW, codebase-wide); **clock-before-
  submit UAF window** + **errno-preserving error class** on the SDMA copy (LOW).
- Latent **probe-buffer overflow** in the sample e2es (`var X[N]` is N bytes; the
  `[8]`/`[5]` arrays held 1 i64 but stored 8/5 — passed only by stack luck).

### Resolved / HW gaps

- **ETC2/ASTC — HW-blocked on AMD** (`vulkaninfo` confirms no decode; the GFX9
  IMG_DATA_FORMAT enum has them but the silicon/driver doesn't implement it). Cap
  stays BC-only; the generic per-format groundwork (ETC2_RGB DST_SEL) is kept for
  a future arch. See `project_etc2_astc_cezanne_black` memory.
- **BC6H** sampling needs an HDR (float) render-target path — gated off until then.
- **Unnormalized bilinear** edge fidelity (half-texel/clamp convention) is a
  documented precision limitation; the edge-faithful normalized-UV path
  (UV-export VS + rcp FS) is the follow-on, not missing functionality.

### Unblocked

- Filed a Cyrius toolchain proposal for **native float arithmetic**
  (`cyrius/docs/development/proposals/2026-06-16-native-float-arithmetic.md`):
  mabda computes the blit scale via the inline-SSE2 `int_ratio_to_f32` **shim**
  because Cyrius has no float ops; the proposal replaces all three asm float
  shims with first-class floats (also unblocks non-x86-64 targets).

### Security

- Three adversarial review workflows over the diffs (TS.7c-2/-3/-4) — **0
  CRITICAL**, **2 HIGH→fixed**, several MED/LOW→fixed before the cut. Each fix
  landed with a test or is HW-covered. `docs/audit/2026-06-16-ts678-audit.md`.

### Metrics

- CPU assertions 2702 → **2882**. Both textured FS 108/112 → 124 B. Toolchain
  6.2.11 → 6.2.12. `Backend` unchanged (280 B — caps advertisement is non-slot).

### Next

- **from_context caps builder** + **BC6H** (HDR RT) finish Phase TS; then Phase S
  (SPIR-V), Phase N (native SPIR-V→GFX9), Phase F (f64), Phase R (render-graph MQ).

## [3.2.2] — 2026-06-15

**Native texture sampling (Phase TS.1–5).** Third feature of the v3.2.x arc
(`docs/development/3-2-punchlist.md` Phase TS;
`docs/proposals/v3.2-native-compressed-sampling.md`). Re-introduces the GFX9
T#/S#/`image_sample` infrastructure the v3.1 mipmap pivot deleted, so the
**native AMD** backend can now **sample** a texture in a fragment shader — not
just store/readback. A consumer creates a sampleable texture, a sampler, binds
them into a render pass, and the bound pipeline's FS samples it — the same
public API on both backends. **HW-verified on Cezanne**: `native_texture_sample_e2e`
samples a known RGBA8 texture pixel-exact (`RT[x,y]==tex[x,y]` via screen-pos
`image_load`); `wgpu_texture_sample_e2e` renders the sampled color through the
real wgpu bind-group path (which Phase T had not actually wired). This is the
work the maintainer pulled out of "v4-scale" into the arc. **Native compressed
sampling (BC/ETC2/ASTC) is Phase TS.6–8 (3.2.3)** — native sampleable is
RGBA8/linear this minor (compressed needs the tiled `SW_MODE` + swizzle). CPU
suite 2530 → **2702** assertions.

### Added

- **`gpu_texture_create_2d_sampleable(ctx, w, h, fmt)`** — a 2D texture that can
  be sampled (vs `gpu_texture_create_2d`'s storage BO). Native: a single BO
  carrying the surface + a GFX9 T#/S# descriptor in the tail; wgpu: a
  `TEXTURE_BINDING` view.
- **`gpu_sampler_create(ctx, filter, addr)`** — a backend-agnostic sampler
  intent (point/bilinear × clamp/wrap); materialized as a GFX9 S# / `WGPUSampler`
  at bind time.
- **`gpu_render_pass_bind_texture(ctx, pass, tex, sampler)`** — binds a
  sampleable texture so the bound pipeline's FS samples it.
- GFX9 descriptor builders (`native_gfx9_image_descriptor` T#,
  `native_gfx9_sampler_descriptor` S#, `native_gfx9_texfmt_to_img_format`) —
  every dword/field pinned vs the authoritative Mesa `gfx9.json`.
- `native_gfx9_shader_textured_load_fs` — the textured `image_load` FS
  (llvm-mc-assembled + byte-pinned + in `scripts/disasm-shaders.sh`).
- wgpu `wgpu_render_pipeline_get_bind_group_layout` FFI + the bind-group /
  sampler-from-intent descriptor builders.
- e2e programs `native_texture_sample_e2e` / `wgpu_texture_sample_e2e` +
  `make test-native-texture-sample-e2e` / `test-wgpu-texture-sample-e2e`.

### Changed

- `Backend` 264 → 280 B (two sample slots: `create_2d_sampleable` @264,
  `bind_for_sample` @272); `backend_is_complete` walks the 9th range.
- `NativeTexture` 48 → 64 B (`sw_mode`@48, `t_va`@52); `NativePass` 32 → 40 B
  (`bound_tex`@32); `_NATIVE_PM4_SCRATCH_BYTES` 1024 → 2048 (the textured draw
  override appends ~15 dwords past the 256-dword minimum pad).
- Toolchain pin unchanged (6.2.11).

### Fixed

- Adversarial-review fixes (`docs/audit/2026-06-15-ts-sampling-audit.md`, two
  workflows): wgpu per-draw sampler/bind-group/BGL **handle leak** (HIGH);
  native sampleable **release size mismatch** + uncleared `t_va` (MED, both
  leaked / use-after-bind); per-draw `bound_tex` clear + reject compressed-
  sampleable on native (LOW). Each landed with a test or is HW-covered.

### Limitations / Deferred (within the arc)

- **Native compressed sampling** (BC/ETC2/ASTC) — TS.6 (tile-swizzle) + TS.7
  (BC sampling) + TS.8 (bilinear/ETC2/ASTC), all **3.2.3, this arc**. Native
  sampleable is RGBA8/linear at 3.2.2; `gpu_caps_supports_format(BC)` stays 0
  on native until TS.7 flips it.
- wgpu samples compressed already (Phase T); the new slots now drive a real
  wgpu bind+sample render path.

### Security

- Two adversarial reviews of the diff — **0 CRITICAL / 2 HIGH (fixed)**, all
  findings resolved before the cut. `docs/audit/2026-06-15-ts-sampling-audit.md`.

### Metrics

- CPU assertions 2530 → **2702**. `Backend` 264 → 280 B; `NativeTexture`
  48 → 64 B; `NativePass` 32 → 40 B; PM4 scratch 1024 → 2048 B.

### Next

- **Phase TS.6–8 (3.2.3)** — tile-swizzle + BC/ETC2/ASTC native sampling +
  bilinear; then Phase S/N (SPIR-V), Phase F (f64), Phase R (render-graph MQ).

## [3.2.1] — 2026-06-15

**Buffer-to-buffer copy + real native buffers (Phase X).** Second feature of
the v3.2.x arc (`docs/development/3-2-punchlist.md` Phase X). A consumer
copies bytes between GPU buffers through one public API on both backends —
**native AMD** runs an SDMA `COPY_LINEAR` on a real DMA (TRANSFER) ring,
**wgpu** a `copy_buffer_to_buffer` on its single device queue — and the
native `gpu_buffer_*` family is now real (linear GTT BOs) rather than
diagnostic stubs. HW-verified on Cezanne (`native_transfer_copy_e2e`): a
public-API round-trip, a compute-produce → barrier → `gpu_queue_transfer_copy`
consume, and a 6 MiB chunked copy byte-exact across the 4 MiB packet
boundary. Absorbs the v3.1.2-carryover TRANSFER/buffer-copy items. CPU suite
2434 → **2530** assertions. Toolchain pin 6.2.10 → **6.2.11**.

### Added

- **`gpu_buffer_copy(ctx, src, dst, bytes)`** — synchronous buffer→buffer
  copy on an implicit TRANSFER queue; **`gpu_queue_transfer_copy(ctx, queue,
  src, dst, bytes)`** is the explicit-queue variant. Both route through the
  new `BACKEND_SLOT_BUFFER_COPY` and enforce a 4-byte-multiple size.
- **Real native `gpu_buffer_*`** — `NativeBuf` (page-aligned GTT BO + VA
  sub-allocation); `create` / `write` / `read` / `release` are bounds-checked
  memcpy over the coherent mmap (the v3.0 diagnostic stubs are retired).
- **`native_transfer_copy_timeline`** — SDMA driver on the DMA ring: chained
  `COPY_LINEAR` packets, 4-entry BO residency, in-CS `TIMELINE_WAIT` from a
  cross-ring barrier, timeline-signalling submit.
- **`native_sdma_build_copy_chained`** — splits a copy across N ≤4 MiB
  packets (per-chunk VA offsets) so one submission moves buffers larger than
  a single packet's 22-bit count field allows.
- **`GPU_ERR_TRANSFER`** (20) — a compute/render dispatch routed onto a
  DMA/TRANSFER queue, or a copy onto a non-DMA queue, is rejected with it.
- e2e programs `native_transfer_copy_e2e` (3 legs, HW-verified) +
  `wgpu_transfer_copy_e2e` (serialized verify); `make test-native-transfer-copy-e2e`
  / `test-wgpu-transfer-copy-e2e`.

### Changed

- The logical TRANSFER queue now maps to a real **`AMDGPU_HW_IP_DMA`** ring
  (was a COMPUTE-ring fallback); compute dispatch onto a DMA-ring queue is
  rejected (`GPU_ERR_TRANSFER`) before any PM4.
- `Backend` 256 → 264 B (buffer_copy slot); `backend_is_complete` walks it
  (8th range, activated once both backends fill it).
- `_backend_wgpu_buffer_create` OR's in `COPY_SRC|COPY_DST` (MAP-aware) so
  every mabda-created wgpu buffer is a valid copy operand — matching native's
  usage-agnostic linear BOs.
- **Toolchain pin 6.2.10 → 6.2.11.**

### Fixed

- P(-1)/work-loop audit (`docs/audit/2026-06-15-buffer-copy-audit.md`,
  adversarial workflow — 7 confirmed / 4 dismissed): **(HIGH)** the public
  copy now rejects non-4-byte-multiple sizes uniformly, closing a
  succeed-on-native / fault-on-wgpu split; **(HIGH)** SDMA copies >4 MiB are
  chained (were silently corrupting via the 22-bit count field); **(MED)**
  the COPY-usage asymmetry above. Each landed with a regression assertion.

### Limitations / Deferred (within the arc)

- **Producer/consumer overlap** through the single per-context cached IB is
  not supported (the consumer's packet would clobber the producer's); the
  transfer-copy e2e serializes with `wait_idle` like `native_multiqueue_e2e`.
  True overlap needs per-submission IB staging → **R.5 (3.2.13)**.
- A single SDMA submission tops out at ~146 packets (~584 MiB); larger copies
  (multi-submission) are future work, well beyond realistic buffer sizes.

### Security

- Adversarial review of the diff — **0 CRITICAL / 2 HIGH / 1 MEDIUM**, all
  fixed before the cut. `docs/audit/2026-06-15-buffer-copy-audit.md`.

### Metrics

- CPU assertions 2434 → **2530**. `Backend` 256 → 264 B. New error code
  `GPU_ERR_TRANSFER` (20).

### Next

- **Phase TS (3.2.2–3.2.3)** — native compressed-texture *sampling* (GFX9
  T#/tiling/sampler), then Phase S/N SPIR-V, Phase F f64, Phase R
  render-graph multi-queue.

## [3.2.0] — 2026-06-15

**Compressed textures (BC / ETC2 / ASTC).** First feature of the v3.2.x
"texture & shader breadth" arc (`docs/development/3-2-punchlist.md`
Phase T; `docs/proposals/v3.2-compressed-textures.md`). A consumer creates
a texture in a block-compressed format and uploads the opaque blocks; the
upload threads the block-derived layout (`bytesPerRow` in block-rows). Same
public API both backends — **wgpu** creates + uploads + samples (HW BC
decode), **native AMD** stores + reads back byte-identical (sampling lands
in **Phase TS, this arc** — not deferred). HW-verified on Cezanne:
`native_compressed_store_e2e` (BC1+BC7 round-trip) and the wgpu
`compressed_texture_e2e` (BC1 byte-exact copy-back). CPU suite 2265 →
**2434** assertions. Toolchain pin 6.2.8 → **6.2.10**.

### Added

- **`gpu_texture_create_2d(ctx, w, h, fmt)`** — format-parameterized 2D
  texture create; `gpu_texture_create_2d_rgba8` is the RGBA8 fast path.
- **`src/texture_format.cyr`** — `MABDA_TEXFMT_*` ids (RGBA8 + BC1/3/4/5/6H/7,
  ETC2 RGB8/RGBA8, ASTC 4x4/6x6/8x8); block geometry accessors;
  `mabda_texfmt_to_wgpu` (v29 `WGPUTextureFormat`, header-pinned);
  `blocks_for_dim`/`data_size` block math with an explicit overflow/dim
  bound; `MABDA_TEXCOMP_*` families + `gpu_caps_supports_format`.
- **Capability gating** — `GpuCapabilities` texture-compression bitset +
  `gpu_caps_texture_compression`; `gpu_caps_detect_texture_compression`
  (wgpu, from `wgpuAdapterHasFeature`); `GPU_ERR_FORMAT_UNSUPPORTED`.
- Backend create slot filled on both backends (block-aware wgpu upload;
  block-sized page-aligned native linear BO). e2e programs +
  `make test-compressed-texture-e2e` / `test-native-compressed-store`.

### Changed

- `Backend` 248 → 256 B (texfmt create slot); `backend_is_complete` walks it.
- `GpuCapabilities` 120 → 128 B; `NativeTexture` stashes fmt at +44.
- The reference launcher (`deps/wgpu_main.c`) now enables the adapter-
  supported compressed device features at device creation (without it,
  `wgpuDeviceCreateTexture` aborts on a compressed format).
- **Toolchain pin 6.2.8 → 6.2.10.**

### Fixed

- **The entire wgpu program suite was un-buildable** — the Makefile called
  `cc5`, which cyrius 6.1 renamed `cycc`; fixed. Their hand-maintained
  selective include lists had also rotted (the native backend's
  `compute`/`queue`/`texture_format` deps outgrew them since v3.1) — all
  switched to `src/lib.cyr`. `phase0`/`render_e2e`/`compute_e2e` etc. build
  + run + pass on Cezanne again.
- P(-1) audit fixes (`docs/audit/2026-06-15-audit.md`): wgpu compressed
  read fails loud (`NOT_IMPLEMENTED`) instead of mis-validating; wgpu
  create gained the redundant dim cap + an adapter-family pre-check
  (graceful 0 instead of a process abort on an unsupported family).

### Limitations / Deferred (within the arc)

- **Native compressed *sampling*** is Phase TS (3.2.2–3.2.3, this arc) —
  it re-introduces the GFX9 T#/tiling/sampler path. Native is storage +
  readback this minor.
- **wgpu compressed readback via `gpu_texture_read`** is fail-loud
  (`NOT_IMPLEMENTED`) — needs 256-padded block-row handling; consumers use
  a padded copy-back meanwhile. Native compressed read works.
- **ETC2/ASTC native decode** is HW-verification-gated (BC verified on
  Cezanne; ETC2/ASTC need capable AMD silicon) — see the punchlist
  Hardware-verification gaps.

### Security

- P(-1) adversarial audit of the diff — **0 HIGH / 0 MEDIUM**, 5 LOW all
  fixed. `docs/audit/2026-06-15-audit.md`.

### Next

- **Phase X (3.2.1)** — TRANSFER→DMA ring + public buffer-copy; then
  Phase TS native sampling, Phase S/N SPIR-V, Phase F f64.

## [3.1.1] — 2026-06-15

**Multi-queue coordination (native AMD).** Second feature of the v3.1.x
arc (`docs/development/3-1-punchlist.md` Phase Q;
`docs/proposals/v3.1-multiqueue.md`). A logical queue abstraction
(`GRAPHICS` / `COMPUTE` / `TRANSFER`) lets a consumer dispatch onto
distinct hardware rings and order cross-ring work with a barrier. **Native
AMD is HW-verified on Cezanne**: compute on the COMPUTE ring → barrier →
graphics on the GFX ring (in-CS timeline wait) → an SDMA copy on the DMA
ring that consumes compute's output — all three rings timeline-ordered
(`programs/native_multiqueue_e2e.cyr`). Same public API on both backends;
wgpu aliases all logical queues onto its single device queue (no real
overlap — see Limitations). No change to existing public API. CPU suite
2102 → **2265** assertions. Toolchain pin 6.2.6 → **6.2.8**.

### Added

- **Logical queue API** (`src/queue.cyr`): `gpu_queue_get(ctx, kind)`,
  `gpu_queue_barrier(ctx, src, dst)`, `gpu_queue_wait_idle(ctx, queue)`,
  and `gpu_ctx_set_current_queue` to target dispatches. `QUEUE_KIND_*`
  constants + a 48-byte `Queue` (kind / ring / persistent timeline
  syncobj / point / pending cross-ring wait) + a ctx-side queue table.
- **Native timeline syncobjs**: `native_syncobj_timeline_wait` /
  `_query` ioctls + a `native_cs_submit_timeline` driver
  (`BO_HANDLES + [TIMELINE_WAIT] + TIMELINE_SIGNAL + FENCE + IB`). Each
  native logical queue carries one persistent timeline syncobj; every
  queue-targeted submit signals the next point on GPU completion.
  ABI ground-truthed against `drm.h`/`amdgpu_drm.h` (kernel 7.0).
- **Cross-ring barrier**: `gpu_queue_barrier` records a pending wait on
  the consumer queue; its next submit carries it as an in-CS
  `SYNCOBJ_TIMELINE_WAIT` (with `WAIT_FOR_SUBMIT`), so the dependency
  resolves GPU-side with no CPU stall — genuine GFX/COMPUTE overlap.
- **Queue-targeted native dispatch**: `_backend_native_compute_dispatch`
  routes through the current-queue stash to that queue's ring + timeline
  (`programs/native_queue_compute_e2e.cyr`,
  `programs/native_queue_barrier_e2e.cyr`).
- **SDMA copy foundation** (TRANSFER): `native_sdma_build_copy_linear`
  (SDMA v4 `COPY_LINEAR`) + `AMDGPU_HW_IP_DMA`. The DMA-ring submit is
  HW-verified (`programs/native_sdma_copy_e2e.cyr`: 4 KiB copied
  byte-identical, 0 ms, no TDR).
- wgpu queue fillers: logical queues alias the single `WGPUQueue`;
  `queue_barrier` is a submit-order no-op, `queue_wait_idle` a device
  poll.

### Changed

- `Backend` struct 224 → 248 B (three queue slots, append-after-KIND);
  `backend_is_complete` walks the new range (both backends fill it).
- `GpuContext` 128 → 160 B (queue table at +128..+152, outside the
  +0..+24 dual-interpretation region).
- **Toolchain pin 6.2.6 → 6.2.8** (`cyrius.cyml`). Full gate re-run green
  on 6.2.8.

### Limitations / Deferred

- **wgpu multi-queue has no real overlap.** WebGPU exposes one device
  queue; all three logical queues alias it and run in submit order. The
  barrier degrades to an ordering pin. Consumers needing genuine
  concurrency use the native backend.
- **TRANSFER queue uses the COMPUTE-ring fallback in 3.1.1.** The SDMA
  copy path is HW-proven, but the `TRANSFER → AMDGPU_HW_IP_DMA` flip + a
  public buffer-copy op (with wgpu parity) land together in **3.1.2** —
  a DMA-ring queue with no public copy op would only be a footgun today.
- **Render-graph multi-queue scheduling** (per-node queue affinity +
  cross-queue fence edges) is scoped to **3.1.2** (Phase Q.7), not a
  3.1.1 blocker.

### Next

- 3.1.2: TRANSFER → SDMA ring + public buffer-copy API (wgpu parity) +
  render-graph multi-queue scheduling. Then six-consumer regression sweep
  (Tier 2 ship work) before the v3.1.x line settles.

## [3.1.0] — 2026-06-15

**On-device mipmap generation (native AMD).** First feature of the v3.1.x
arc (`docs/development/3-1-punchlist.md` Phase M;
`docs/proposals/v3.1-mipmap-generation.md`). A consumer creates a texture
with N mip levels, writes level 0, and asks mabda to fill levels 1..N-1
by GPU 2×2 box-filter downsample. **Native AMD is fully implemented and
HW-verified on Cezanne** (gfx90c); the public API is the same on both
backends but wgpu `generate` is deferred (see Limitations). No change to
existing public API. CPU suite 1991 → **2102** assertions, reorganized
into 11 functionality-named domain files. Verified green on 6.2.6.

### Added

- **`gpu_texture_create_2d_rgba8_mipped(ctx, w, h, mip_count)`** — create
  a 2D RGBA8 texture with a mip chain (`mip_count == 0` = full chain).
- **`gpu_texture_generate_mipmaps(ctx, tex)`** — GPU-fill levels 1..N-1
  from level 0. Native: one compute dispatch per level. wgpu: see below.
- Native mipmap stack: contiguous mip-chain BO + a per-context texture VA
  sub-allocator; a hand-authored GFX9 ISA 2×2 downsample compute shader
  (`native_gfx9_shader_downsample_2x2`, llvm-mc round-trip-verified) using
  flat `global_load`/`global_store` (native textures are linear — no image
  descriptor table needed); a PM4 compute-downsample composer
  (`native_pm4_build_compute_downsample`, RSRC1/RSRC2 for the shader's 16
  VGPR / 24 SGPR + TGID enables). `programs/native_mipmap_e2e.cyr` proves
  generated levels are byte-exact vs a CPU box-filter on real hardware.
- wgpu: `wgpu_texture_descriptor_mipped`, per-level view descriptor +
  sampled/storage bind-group-layout entry builders (v29-offset-verified).

### Changed

- `Backend` struct 208 → 224 B (two mipmap slots, append-after-KIND);
  `backend_is_complete` walks the new range.
- `GpuContext` 120 → 128 B (per-context texture VA cursor at +120).
- `NativeTexture` 32 → 48 B (width/height/mip_count); offsets 0..24
  unchanged. Native texture VA region moved to `0xFFFF800180000000`
  (2 GiB) so a mip chain fits.
- **Tests reorganized by functionality** — the version-named
  `mabda.tcyr` / `mabda_v3.tcyr` / `mabda_v3_phase_d.tcyr` trio is
  replaced by 11 domain-named suites under `tests/tcyr/` (core, buffer,
  compute, texture, graphics, render, backend, caches, surface, native,
  kms); Makefile/CI/release glob `tests/tcyr/*.tcyr`. Every file now sits
  under the 128 KiB lint/fmt cap (the old `mabda_v3.tcyr` had reached
  148 KiB, past the cap — its tail was silently unchecked).

### Fixed

- **Native `GEM_VA` map requires a 4 KiB-page-aligned size.** Sub-page
  BO/VA-map sizes failed (`rc=99`); the mip-chain BO and the downsample
  shader BO are now page-aligned. (Single-level textures were unaffected —
  all current sizes are page-aligned.)

### Limitations / Deferred

- **wgpu `gpu_texture_generate_mipmaps` returns `GPU_ERR_NOT_IMPLEMENTED`.**
  It needs a real wgpu compute pipeline, but the wgpu compute path itself
  (`_backend_wgpu_compute_dispatch`) has been a stub since v3.0. wgpu
  mipmap *generation* is therefore blocked on a wgpu-compute project
  (v3.x). wgpu `create_mipped` works, so a wgpu consumer can create a
  mipped texture and upload all levels manually meanwhile. The native
  backend is the working generation path.
- Multi-queue (the arc's second feature) remains v3.1.1+ — see the
  punchlist Phase Q.

## [3.0.4] — 2026-06-15

**P(-1) security-hardening patch.** First full-surface security audit
since 3.0.0 GA (all 38 modules, not just a delta) and since the cyrius
6.0 → 6.2 toolchain jump. The 2026-04-30 audit's findings held: all 5
prior ship-blockers and 9/11 deferred items are verified fixed in tree.
This patch lands the new findings — 4 HIGH, 5 MEDIUM, 7 LOW — each
HIGH/MED with a regression assertion. CPU suite grew 1957 → **1991**
assertions; no public API change; verified green on 6.2.6 (lint / fmt /
vet / dist all clean). Full report:
[`docs/audit/2026-06-14-audit.md`](docs/audit/2026-06-14-audit.md).

The dominant theme: the v3 backend-abstraction dispatchers were added as
thin `ctx->backend->slot` pass-throughs and dropped the input validation
their v2 siblings still enforce. Fixed uniformly.

### Fixed

- **[HIGH-1] `gpu_texture_create_2d_rgba8` now validates dimensions.**
  The v3 dispatcher forwarded consumer width/height with no positivity /
  upper-bound / overflow check (its v2 sibling `texture_create_rgba8`
  enforces `MABDA_MAX_TEXTURE_DIM_2D`). Unvalidated `width*height*4` could
  reach the native GEM_CREATE ioctl + mmap. Guard added at the dispatcher
  and at the native slot (`_backend_native_texture_create_2d_rgba8`).
- **[HIGH-2] logind-acquired DRM master fd no longer leaks on release.**
  On the `gpu_surface_configure_native_logind` success path mabda owns
  the samvada-delegated master fd, but `gpu_surface_release` only zeroed
  the ctx stash — never `samvada_session_release_device` + `sys_close`.
  Every successful configure→release cycle leaked an fd and held DRM
  master for the process lifetime. Fixed via per-surface provenance
  (`NATIVE_SURFACE_MASTER_OWNED` / `_MINOR`, in the struct's free tail):
  the release slot now returns master to logind and closes the fd; kiosk
  (consumer-owned) fds are untouched. (Distinct from the 2026-04-30
  HIGH-2, which fixed only the configure *failure* paths.)
- **[HIGH-3]/[MED-4] WGSL shader source no longer truncated at 4 KiB.**
  `wgpu_shader_source_wgsl` derived its StringView length from the 4 KiB
  `WGPU_LABEL_MAX_BYTES` label cap, silently truncating any shader ≥ 4 KiB
  (wgpu-native reads exactly `StringView.length` bytes → compile failure
  or wrong shader). The v3 slot also discarded the explicit length `n` it
  was handed. Added `wgpu_shader_source_wgsl_len` (used by the slot with
  the real `n`) and raised the cstr-path scan to a 1 MiB shader-source cap.
- **[HIGH-4] cache keys 0 / `0xFFFFFFFFFFFFFFFF` no longer corrupt the
  cache.** `pipeline_cache` and `bind_group_cache` passed caller-supplied
  u64 hash keys straight to `map_u64_*`, whose reserved EMPTY (0) / TOMB
  (MAX) sentinels silently dropped those two keys (and key=0 corrupted the
  occupied-count). Keys now route through `_cache_safe_key`, which remaps
  the two reserved values out of band.
- **[MED-1]/[MED-2] native texture/render-target size overflow guards.**
  `native_texture_size_2d_rgba8` / `native_rt_size_2d_rgba8` computed
  `width*height*4` with no upper-dimension cap before GEM_CREATE + mmap.
  The dimension cap (subsumes the prior deferred MED-2 render-path twin
  [LOW-5] — the 14-bit CB_COLOR0_ATTRIB2 extent can no longer wrap).
- **[MED-3] `gpu_compute_dispatch` now validates workgroup counts.**
  The v3 compute dispatcher dropped the `<=0` + `MABDA_MAX_DISPATCH_DIM`
  (65535) guards its v2 sibling enforces; restored at the dispatcher and
  the native slot so out-of-range counts can't reach PM4 + CS submit.
- **[MED-5] `gpu_timestamps_new` null-checks buffer creation.** The two
  `wgpu_device_create_buffer` returns were stored unchecked; on VRAM
  exhaustion the wrapper held null handles later deref'd in wgpu-native.
  Now releases acquired resources and returns `Err`.
- **[MED-6] test no longer shadows production `present_mode_to_wgpu`.**
  `mabda.tcyr` re-defined it (and the `WGPU_PRESENT_MODE_*` vars) verbatim;
  under "last definition wins" the test validated its own stale copy, and
  the duplicate-fn build warning tripped the zero-warning gate. Removed —
  the test now exercises the real `src/surface.cyr` symbol.
- **[LOW-1]/[LOW-2] struct-header comment corrections.**
  `NativeRenderPipeline` ("320 bytes" → real 644) and `RenderTarget`
  ("48 bytes" → real 64) header comments now match the load-bearing size
  constants. Runtime was already safe; the comments were the editing hazard.
- **[LOW-3] `surface_state_new` / `_resize` reject non-positive dims.**
  The v2 surface path used `== 0` guards; a negative dim truncated to a
  huge u32 extent at the wgpu boundary. Now `<= 0`, matching the v3 path.
- **[LOW-4] `clock_gettime` return checked in native dispatch.** Both
  native compute/render dispatch sites discarded the syscall return and
  read an uninitialized `t_now`, risking a garbage syncobj deadline on
  failure. Now `memset` + return-check at both sites.
- **[LOW-6] `gpu_timestamps_resolve`/`_map` guard negative counts.** A
  negative `query_count` survived the upper-bound clamp and fed `count*8`
  as a huge unsigned size into wgpu; clamped below at 0.

### Security

- Full-surface audit + amdgpu/DRM + wgpu/WebGPU CVE sweep
  (2026-04-30 → 2026-06-14). No CRITICAL findings; no remotely-reachable
  issue under the trusted-caller model. The two in-window amdgpu CVEs
  whose bug-classes touch mabda's hand-laid ioctls were code-verified as
  **non-reachable**: CVE-2026-23468 (BO-list entry count) — mabda
  hardcodes `bo_number = 5` (the fixed BO set), not a consumer-controlled
  count; CVE-2026-46220 (SDMA4 `BUG_ON(addr & 0x3)`) — mabda submits only
  to GFX/COMPUTE (never SDMA) and passes a fixed, DWORD-aligned
  `fence_offset = 32`.
- **Defense-in-depth: `native_cs_submit_4chunk` now rejects a
  non-DWORD-aligned `fence_offset`** with `-EINVAL` before the CS ioctl.
  Guards a future regression (a new caller or an SDMA submit path) from
  reaching the kernel BUG_ON the CVE-2026-46220 class describes; a no-op
  for today's fixed offset. Regression test added.

## [3.0.3] — 2026-06-14

**Toolchain + dep tracking patch.** Documents the cyrius pin already at
`6.2.6` in tree and advances the `samvada` dep `0.2.2` → `0.4.1`. No
public API change — the samvada surface mabda consumes (`samvada_main`,
`samvada_session_take_device`, `samvada_session_release_device`) is
unchanged across the jump. Verified green on 6.2.6: `cyrius deps`
resolves clean (samvada 0.4.1, 29 deps locked), smoke build links,
per-file `cyrius lint` 0 warnings, `cyrius vet` clean, full `.tcyr`
suite **1957/1957** (624 + 951 + 382), CPU benches run clean, and
`dist/mabda.cyr` regenerated via `cyrius distlib` (v3.0.3).

### Changed

- **cyrius pin `6.2.1` → `6.2.6`.** The `6.2.6` pin landed in tree with
  the "language bump to 6.2" commit; 3.0.3 documents it and re-burns the
  bundle on it. samvada 0.4.1 pins the same `6.2.6` toolchain.
- **samvada dep `0.2.2` → `0.4.1`** (`[deps.samvada] tag`). samvada's
  0.2.2 → 0.3.0 → 0.4.0 → 0.4.1 line is a chain of certified
  no-public-API-change toolchain-tracking releases; every exported
  symbol's signature and error-code contract is unchanged from 0.2.2.
  `cyrius deps` re-resolves `lib/samvada.cyr` to the 0.4.1 bundle
  (`samvada_version()` → `(0,4,1)`); `cyrius.lock` updated.

### Fixed

- **`make fmt-check` aligned to `cyrfmt --check` exit-code semantics.**
  cyrius 6.x's `cyrfmt --check` reports drift via exit code only and no
  longer echoes the formatted file to stdout, so the Makefile's old
  diff-against-stdout gate false-failed every file on 6.2.x. CI already
  carried this fix (`.github/workflows/ci.yml`); the local gate now
  matches it.

## [3.0.2] — 2026-06-12

### Changed

- **cyrius pin `6.0.43` → `6.2.1`** (ecosystem-wide stdlib pin sweep onto the
  current toolchain). No source changes — mabda's `[deps]` carries no carved-out
  modules and its deps (sakshi, samvada) are unaffected. Verified green on 6.2.1:
  `cyrius deps` resolves cleanly, full `.tcyr` suite 382/382, bench 3/3,
  `dist/mabda.cyr` regenerated via `cyrius distlib`.

## [3.0.1] — 2026-06-02

**Toolchain refresh + 6 h confirmation soak.** First 3.0.x patch:
advances the cyrius pin to the latest release and re-burns the bundle
on it. No public API change.

### Changed

- **Toolchain pin `6.0.27 → 6.0.43`.** GA shipped on the soaked 6.0.27;
  3.0.1 tracks the latest cyrius. Full gate sweep clean on 6.0.43 —
  1957 CPU asserts, lint / fmt / vet / dist all green, no fmt drift.

### Fixed

- **`scripts/soak.sh` hands its logdir back to `$SUDO_USER` at exit.**
  The runner needs sudo for dmesg capture, which left the committed
  soak artifacts root-owned — and root-owned tracked files break a
  later `git checkout` / merge on the untracked working-tree copies
  (the 3.0.0 GA-merge papercut). It now `chown`s `$LOGDIR` back to the
  invoking user. See
  [`docs/archive/issues/2026-06-01-soak-stale-binary.md`](docs/archive/issues/2026-06-01-soak-stale-binary.md).

### Soak

- **6 h confirmation soak on 6.0.43 cleared** (`--workload=all`,
  `docs/handoff/soak-20260603T012856Z/`): full 6 h end-to-end with a
  clean `exit=0`, RSS flat at 13 444 KB (0 % drift), dmesg Δ = 0, 0
  FAIL. Iters: compute 12.3 M, render 9.6 M, wgpu 583 K. Validated
  both soak.sh fixes from the GA cut — the monitor ran to completion
  (no infant-mortality hang) and handed the logdir back to the
  invoking user.

## [3.0.0] — 2026-06-02

**General availability — dual-backend GPU foundation.** mabda 3.0.0
ships the wgpu (C-launcher) and native AMD (DRM-ioctl) backends behind
one unchanged public API, routed through the `Backend` slot table —
the load-bearing architectural choice of the v3.0 cycle. The 24-hour
GA soak gate is cleared: the rc.3 bundle, rebuilt on cyrius **6.0.27**,
ran `--workload=all` (compute + wgpu + render in parallel) for
**26 h 13 m** — RSS flat at 13 092 KB (0 % drift), dmesg Δ = 0, all
three workloads green throughout, including sustained desktop video
contention and a live VT-switch / DRM-master handoff mid-run (the
render-node paths need no master and ran uninterrupted). Full result
tree in `docs/handoff/soak-20260601T222652Z/`.

**Metrics**: 38 src/ modules / ~14,500 LoC / **1957 CPU asserts**
(624 + 951 + 382 across three test files) / `dist/mabda.cyr` 12,372
lines / 8 GPU integration programs / cyrius pin **6.0.27** /
samvada `0.2.2`.

### Added

- **24-hour GA soak gate cleared.** `scripts/soak.sh --workload=all
  --stop=24h` on the 6.0.27-built bundle. Final documented state at
  26 h 13 m (`docs/handoff/soak-20260601T222652Z/`):
  `iters_compute = 53.9 M` (native AMD PM4 dispatch + 0xDEADBEEF
  readback, every iteration verified), `iters_render = 41.6 M`
  (native GFX-ring clear-triangle + pixel verify),
  `iters_wgpu = 2.49 M` (`render_graph_e2e` 3-node DAG through
  wgpu-native), `rss_kb = 13 092` (0 % drift vs t=1s),
  `dmesg_delta = 0`. The run exceeded the 24 h gate; the 3-day
  observation window is 3.0.x territory.

### Changed

- **Toolchain pin `5.11.64 → 6.0.27`.** The 6.0.0 line renamed the
  test-runner assert intrinsics; the three `.tcyr` suites were swept
  to the new form and the GA bundle was soaked on 6.0.27.
  `dist/mabda.cyr` regenerated on 6.0.27 (cosmetic module-separator
  normalization).

### Fixed

- **`scripts/soak.sh` stale-binary guard.** The runner only built a
  workload binary when it was *missing*, so a pre-existing-but-stale
  `build/` artifact (older than its `src/*.cyr` deps, or built on a
  superseded toolchain) silently soaked the wrong bundle. Now invokes
  `make` unconditionally and lets mtime deps resolve staleness. See
  [`docs/archive/issues/2026-06-01-soak-stale-binary.md`](docs/archive/issues/2026-06-01-soak-stale-binary.md).
- **`scripts/soak.sh` monitor-death robustness.** `nohup sudo soak.sh`
  shielded only the outer `sudo`; a SIGHUP on session teardown (or
  SIGPIPE on the checkpoint `tee`) could kill the monitor process
  mid-run while the orphaned workload loops ran on silently. Added
  `trap '' HUP PIPE` plus a `MONITOR_PID` liveness check so workload
  loops self-exit if the monitor dies. (Surfaced ~15 min before the
  24 h finish on the GA soak; workloads were unaffected — they ran
  clean past 24 h.)

### Notes

- **Carried to 3.0.x:** 6-consumer regression sweep (soorat / rasa /
  ranga / bijli / aethersafta / kiran-via-soorat), the master-gated
  `present` workload soak, and the 24 h → 72 h observation window.
  None gate GA. Next planned patch: **3.0.1** pinned to the latest
  cyrius release with a 6 h confirmation soak.
- rc.1 – rc.4 detail is retained in the sections below; this entry is
  the GA consolidation.

## [3.0.0-rc.3] — 2026-05-19

**6-hour soak gate cleared.** Two GFX9-ISA root causes that were
masking as PM4 issues for the entire rc.2 → rc.3 window are fixed in
tree (EXP opcode byte + SPI_SHADER_COL_FORMAT field values; see
[`docs/archive/issues/2026-05-13-native-render-cezanne-tdr.md`](docs/archive/issues/2026-05-13-native-render-cezanne-tdr.md)).
17 supporting register-correctness improvements landed alongside.
The rc.3 6 h soak (`--workload=all` = compute + wgpu + render in
parallel, per `docs/archive/punchlists/3-0-rc-3-punchlist.md`) ran clean
end-to-end: **33 / 33 checkpoints PASS, 21.6 M total iterations, RSS
12 760 KB flat, dmesg Δ = 0**. Toolchain pin advanced
`5.7.48 → 5.11.64` (samvada already on 0.2.2). Official `3.0.0` is
next: rc.4 takes this bundle into the 24 h GA gate.

**Metrics**: 38 src/ modules / ~14,500 LoC unchanged / **1957 CPU
asserts** across 3 test files (was 1871 at rc.2; +86 from the
mabda_v3 assert rebalance landed alongside the TDR fix) /
`dist/mabda.cyr` ~11,800 lines / 8 GPU integration programs.

### Fixed — 2026-05-13 (native render Cezanne TDR root-cause)

- **EXP instruction encoding (TDR cause).** The hand-encoded GFX9
  `exp` instructions in
  `native_gfx9_shader_fullscreen_triangle_vs` and
  `native_gfx9_shader_solid_red` used top byte `0xF8` (claiming the
  GFX9 EXP opcode); the correct encoding has bits 31-26 = `0x31`,
  i.e. top byte `0xC4`. `llvm-mc --disassemble --arch=amdgcn
  --mcpu=gfx90c` flags `0xF8` as `invalid instruction encoding`;
  `0xC4` decodes as `exp pos0 …` and `exp mrt0 … vm` cleanly.
  Symptom: VS waves ran every preceding instruction, then the
  malformed `exp` silently failed to publish vertex position, VGT
  waited forever for output, 2-second GFX-ring TDR. FS hit the
  same wall one stage later. Fix is in
  `src/backend_native_shaders.cyr`; regression coverage is the
  `scripts/disasm-shaders.sh` byte-check now wired into the
  pre-soak verification recipe per the
  [[feedback_verify_gfx9_shader_bytes_with_llvm_mc]] memory.
- **`SPI_SHADER_COL_FORMAT` field values (zero-pixel cause).** Past
  the EXP fix the GFX ring stopped hanging at dispatch=0 ms, but
  the RT came back `(0x00, 0x00, 0x00, 0x00)` instead of the FS's
  exported `(0xFF, 0x00, 0x00, 0xFF)` UNORM8 conversion. Root
  cause: mabda's three SPI_SHADER_COL_FORMAT constants were all
  off by a few slots, and `FP32_ABGR = 0xE` happens to be reserved
  in the GFX9 SPI 4-bit field — SX silently routes reserved values
  to `SPI_SHADER_ZERO`, so the FS export never reached the CB.
  Corrected to the GFX9 PAL spec table values
  (`FP16_ABGR = 0x4`, `UNORM16_ABGR = 0x5`, `FP32_ABGR = 0x9`) in
  `src/backend_native_shaders.cyr`.
- **17 supporting register-correctness improvements** landed in the
  same session before the EXP/COL_FORMAT discoveries surfaced.
  Highlights: `VGT_SHADER_STAGES_EN = 0x00010000` (was 0 = VS_OFF
  — a real bug, just not the TDR cause), `SPI_SHADER_PGM_RSRC3_VS
  = 0x003FFFFE` (CU enable mask), `SPI_SHADER_LATE_ALLOC_VS = 24`,
  plus the broader sweep documented in the TDR issue file. None
  caused the hang on their own; collectively they push mabda's PM4
  stream closer to the radv byte-exact target the
  `programs/native_pm4_dump` capture harness verifies against.

### Changed — 2026-05-13

- **`tests/tcyr/mabda_v3.tcyr` assert rebalance** — 124 lines removed,
  293 added in the "fixing asserts" pass; counts settle at 951 (was
  858 at rc.2). The v3 suite now exercises the corrected SPI/EXP
  values directly so the byte-encoding regressions caught above
  show up as structural test failures, not as silent runtime
  zero-pixel returns.
- **`scripts/soak.sh` hardening** for the rc.3 / rc.4 gates: the
  workload bundle keys (`all` / `native` / `both`), the dynamic
  per-workload CSV columns (`iters_<name>`), and the
  exponential-then-15-min checkpoint cadence all date from this
  pass. `--workload=all` is the new rc.3/rc.4 primary; the
  pre-rc.3 `both` alias is retained for back-compat.
- **`programs/benchmarks.cyr`** picked up the wgpu-side benches
  that complete the Rust-v1 parity grid on the wgpu path.

### Unblocked — 2026-05-19

- **rc.3 6 h soak.** Full result tree in
  `docs/handoff/soak-20260519T072831Z/` (`soak.log`, `soak.csv`,
  per-workload `iterations/`, dmesg baseline + final). Run:
  `scripts/soak.sh --workload=all --stop=6h`. Final state from
  the CSV last row (`t=21600s`):
  - `iters_compute = 12 030 710` (native AMD compute, PM4 dispatch
    + 0xDEADBEEF readback, every iteration verified)
  - `iters_wgpu = 602 971` (`render_graph_e2e` — 3-node DAG
    compute → render → copy through wgpu-native)
  - `iters_render = 9 278 402` (native AMD GFX-ring clear-triangle
    + pixel verify — the path the TDR bugs above were blocking)
  - `rss_kb = 12 760` (identical to t=1s — no bump-allocator
    monotonic growth across 6 hours, validating the rc.2
    MED-7+LOW-5 PM4-scratch leak fix in long-form)
  - `dmesg_delta = 0` (no new `amdgpu`/`drm` lines vs baseline; no
    `dmesg.diff` artifact written — that's FAIL-only)
- **rc.4 24 h GA gate** is the next soak. Same `--workload=all`,
  `--stop=24h`, same logdir shape. Reference recipe:
  `docs/archive/punchlists/3-0-rc-4-punchlist.md`.

### Next

- **rc.4 24 h GA gate** — `scripts/soak.sh --workload=all --stop=24h`.
  Clean = earliest cut for 3.0.0 GA; the full 3-day window is
  3.0.x territory per the rc.4 punchlist.
- **6-consumer regression sweep** against the rc.3 bundle (soorat /
  rasa / ranga / bijli / aethersafta / kiran-via-soorat) — still
  owed from the rc.3 punchlist exit list. Parallelizable to a
  sub-agent; file any regressions at
  `docs/issues/2026-05-MM-<project>-rc3-regression.md`.
- **`present` workload soak** (`programs/native_present_e2e`,
  120-frame animated gradient) is still gated on a tty / kiosk
  session or a samvada-wired consumer holding DRM master — see
  the [[project_phase_d_master_logind_blocker]] memory. Not a
  3.0.0 blocker (KMS Phase D is feature-complete; the soak is
  observation), but useful coverage before the 24 h cut if the
  session shape allows.
- VERSION 3.0.0-rc.3 → 3.0.0-rc.4 → 3.0.0 once the 24 h-clean gate
  passes.

## [3.0.0-rc.2] — 2026-05-01

**Audit-track closeout cut.** Every deferred item from the
[2026-04-30 audit](docs/audit/2026-04-30-audit.md) (10 findings: 4
MED, 5 LOW, plus the bundled MED-7+LOW-5 PM4-scratch leak) is fixed
in tree, plus the two toolchain-side scaffold items the rc.2
punchlist gated on (`backend_native.cyr` 4-way split + CI fmt-
truncation guard). Official `3.0.0` is the next cut, after the
6-consumer regression sweep + 3-day soak (`rc.3` if anything
regresses).

**Metrics**: 38 src/ modules (was 35; backend_native.cyr split into
`_amdgpu.cyr` / `_shaders.cyr` / `_pm4.cyr` / `.cyr` to land under
cyrius lint/fmt's 128 KiB cap) / ~14,500 LoC unchanged / **1871 CPU
asserts** across 3 test files (was 1828 at rc.1; +43 from audit
fixes) / `dist/mabda.cyr` ~11,800 lines / 8 GPU integration programs
(rc.1's 7 + new `native_pm4_dump` for the radv_capture Phase 2
byte-diff harness — CI-safe, no GPU needed).

### Fixed — 2026-05-01 (audit-track closeout)

- **MED-2 — caller-supplied dimension overflow guards** in the
  scanout path. New `_kms_validate_fb_dims` helper in
  `src/backend_native_kms.cyr` caps `(width, height)` at 16384 each
  (WebGPU `MAX_TEXTURE_DIMENSION_2D`, also the AMD single-pipe scanout
  limit), computes the 256-byte-aligned pitch, and rejects total BO
  bytes above 2 GiB. Wired into `native_kms_alloc_fb` and
  `native_kms_modeset_first_connected` — EDID-fed modes that exceed
  the caps now fail fast (`-1` from alloc_fb, `-7` from modeset)
  before any BO allocation. 18 new asserts in
  `tests/tcyr/mabda_v3_phase_d.tcyr` covering 1080p valid math, 16384²
  at the cap, just-over rejects, non-positive, null out-ptrs, plus
  the boundary-rejection asserts the audit asked for (16385 / 65537 /
  negative / overflow).
- **MED-4 — two-pass DRM discovery TOCTOU clamping.** After the
  fill-pass ioctl in `native_kms_init` and `native_kms_get_connector_modes`,
  clamp `actual = min(actual, capacity)` against the pre-fill cap so a
  hot-add race or future kernel quirk can't cause downstream code to
  read past the heap arrays sized off pass-1 counts. Defense-in-depth;
  no behavioural change on a sane kernel.
- **MED-5 — `native_drm_set_master` no longer collapses `-EINVAL` to
  success.** Previously the wrapper treated `-EINVAL` as
  "already master" — but `-EINVAL` is also returned for genuine
  argument errors, and disambiguation requires a separate
  `DRM_IOCTL_AUTH_MAGIC` probe. New behaviour: pass `-EINVAL`
  through unchanged so callers can decide based on subsequent
  ioctl results. Comment block in `src/backend_native_kms.cyr`
  documents the contract.
- **MED-7 + LOW-5 — bump-allocator leaks on per-dispatch PM4
  scratches.** Both were leaking through every compute / render
  dispatch:
  - **MED-7**: `_backend_native_compute_dispatch` leaked 256 B per
    dispatch (`alloc(256)` for the PM4 scratch);
    `_backend_native_render_pass_draw` leaked 1024 B per draw
    (`alloc(1024)` for the same purpose). At 60 fps render = ~61
    KiB/sec, ~15 GiB over a 3-day soak.
  - **LOW-5**: both `native_compute_dispatch_cached` and
    `native_render_dispatch_simple` leaked an additional 8 B per
    dispatch (`alloc(8)` for the syncobj-handle out-pointer).
  Fix: extend `GpuContext` from 112 → 120 bytes with a new
  `+112: pm4_scratch` slot, allocate the 1024-byte scratch once at
  `gpu_context_new_native`, share between compute (uses first 256 B)
  and render (uses full 1024 B) slots. Replace `alloc(8)` syncobj
  scratches with stack-local `var syncobj_buf[8]`. Lifetime contract
  documented in `src/context.cyr`: scratch is reset on each dispatch
  entry, never reclaimed; safe under Cyrius's single-threaded
  execution model. 5 new asserts in Phase D pinning the new
  GpuContext size + scratch ptr stability.
- **LOW-1 — `fd > 0` guard on `native_drm_set_master` /
  `native_drm_drop_master`** matching every other ioctl wrapper in
  `src/backend_native_kms.cyr`. Returns `-1` on invalid fd instead of
  issuing a syscall and depending on the kernel's `-EBADF`. 4
  asserts.
- **LOW-2 — `_kms_summary_print_u32` 16-byte stack buffer too small
  for a max-i64 input.** `fmt_int_buf` is i64-typed (max 19 decimal
  digits + sign + null terminator = 21 bytes); the original 16-byte
  buffer would have overflowed for max-magnitude inputs. KMS IDs are
  u32 in practice, but defense-in-depth — buffer bumped to 24 bytes.
  1 assert pinning the underlying property (`fmt_int_buf` width for
  max signed i64 = 19).
- **LOW-3 — diagnostic `GPU_ERR_NOT_IMPLEMENTED` for the native
  `gpu_buffer_*` / `gpu_shader_module_*` slot stubs.** New error
  code `GPU_ERR_NOT_IMPLEMENTED = 18` in `src/error.cyr`; native
  `_buffer_write` / `_buffer_read` slot stubs return it instead of
  `GPU_ERR_OTHER` so callers can distinguish "this backend doesn't
  support `gpu_buffer_*` yet" from generic failures. v3.0 native
  consumers should keep using `native_buf_pair_*` directly; the
  public `gpu_buffer_*` API native impl is v3.x scope. 8 asserts.
- **LOW-4 — `vc` (vertex_count) honoured in native render draw.**
  `_backend_native_render_pass_draw` previously ignored the `vc`
  parameter and always emitted the fullscreen-triangle 3-vertex count
  in DRAW_INDEX_AUTO. New behaviour: thread `vc` through
  `native_pm4_build_render_draw_tail` (signature changed from
  `(buf, pos)` to `(buf, pos, vertex_count)` — the standalone
  `native_pm4_build_render_clear_triangle` composer continues to pass
  `GFX9_FULLSCREEN_TRI_VCOUNT` so its byte-exact PM4 stream stays
  unchanged). Also reject `ic != 1` with `GPU_ERR_NOT_IMPLEMENTED`
  (instance rendering is v3.x scope; needs additional VGT_NUM_INSTANCES
  wiring). 7 new asserts: vc=6/36/0 produce distinct DRAW_INDEX_AUTO
  dword[1] values + ic=0/2 reject paths.

### Changed — 2026-05-01 (toolchain + scaffold)

- **`src/backend_native.cyr` split into 4 files** (rc.2 punchlist
  toolchain item). The 142 KiB / 3171-line monolith was over the
  cyrius lint/fmt 128 KiB read-buffer cap, producing silent
  truncation warnings and false-positive fmt drift on every CI
  run. Split along section boundaries:
  - `src/backend_native_amdgpu.cyr` (~32 KiB, 783 lines) — DRM/GEM/
    AMDGPU/syncobj/CS-submit ioctl wrappers (foundational layer).
  - `src/backend_native_shaders.cyr` (~28 KiB, 575 lines) — GFX9
    ISA shader libraries + GFX9 graphics-register addresses + value
    minimums.
  - `src/backend_native_pm4.cyr` (~34 KiB, 731 lines) — PM4 packet
    primitives + compute + render PM4 stream composers (pure byte
    builders).
  - `src/backend_native.cyr` (~52 KiB, 1158 lines) — Backend slot
    fillers + dispatch drivers + texture/RT/pipeline + ctx accessors
    + `backend_native_new()`. The integration layer.
  Include order in `src/lib.cyr` (load-bearing for forward
  references): `amdgpu → shaders → pm4 → backend_native →
  backend_native_kms`.
- **CI fmt-check now defends against future toolchain truncation.**
  `.github/workflows/ci.yml` adds a line-count guard before the
  diff: `cyrius fmt --check` output line count must equal the file's
  line count, or fail with `FAIL fmt truncation: $f — file the
  toolchain bug` instead of the old false-positive "needs fmt." The
  previous `>128 KiB skip` block is gone (no file remains over the
  cap); files growing past the cap now hard-fail with `FAIL: $f
  exceeds cyrius fmt 128 KiB cap — split required` to prevent silent
  regressions. (rc.2 punchlist toolchain item.)
- **`samvada` bumped 0.2.0 → 0.2.2** (`[deps.samvada]` in
  `cyrius.cyml`). Brings in upstream documentation + CI-quality-bar
  alignment + `cyrius fmt` drift cleanup; no API changes.
- **`GpuContext` size bumped 112 → 120** to accommodate the new
  `+112: pm4_scratch` slot (MED-7 closeout). `GPU_CONTEXT_SIZE`
  constant updated accordingly; the existing
  `test_gpu_context_size_extended_to_112` test renamed to `_to_120`.
  `+0..+24` dual interpretation, `+32` backend, `+40..+88` native
  cache, `+96/+104` surface-stash all unchanged.
- **`CLAUDE.md` architecture diagram updated** for the 38-module
  layout + the new GpuContext field offset.

### Added — 2026-05-01 (radv_capture Phase 2)

- **`programs/native_pm4_dump.cyr` + extractor + `make compare`.**
  rc.1 shipped Phase 1 of the radv_capture diagnostic harness
  (proves a libvulkan dispatch runs + RADV emits a `--dump=ibs`
  trace). Phase 2 adds the byte-diff reduction tooling the audit
  punchlist gated on:
  - `programs/native_pm4_dump.cyr` — runs
    `native_pm4_build_compute_store_deadbeef` against fixed canonical
    VAs and writes the dword stream to stdout. CI-safe — no GPU
    access, no DRM fd, no BO allocation. Pair Makefile target:
    `make dump-native-pm4`.
  - `programs/diagnostics/radv_capture/extract_dispatch.sh` — awk
    script that normalizes a PM4 dump (mabda format OR RADV
    `--dump=ibs` format) into one-packet-per-line decoded output,
    filtering down to the compute dispatch tail (SET_SH_REGs to
    `COMPUTE_*` registers, ACQUIRE_MEM, DISPATCH_DIRECT). Format-
    agnostic — same script handles both inputs.
  - `make compare` in
    `programs/diagnostics/radv_capture/Makefile` — runs both
    extractors over the RADV + mabda dumps and shows the focused
    diff.
  - README rewrite documenting the workflow + the
    "known-equivalents" table for diff lines that are not byte-clean
    but represent semantically-equivalent shapes (e.g., RADV's
    `EVENT_WRITE CACHE_FLUSH_AND_INV` vs mabda's
    `WRITE_DATA(WR_CONFIRM=1)` post-dispatch CP marker).
  This unblocks the radv-IB byte-exact verification gate that's
  been "Layer-2 work pending Hyprland" since v3 Step 6.5 — the
  capture itself still needs a HW box, but the comparison tooling
  now exists.

### Next

- **Toolchain pin bump** (in-flight 2026-05-12): `cyrius 5.7.48 →
  5.11.28` in `cyrius.cyml`, samvada dep already on 0.2.2. Closeout
  documented in the rc.3 punchlist.
- 6-consumer regression sweep against the rc.2 bundle (soorat / rasa /
  ranga / bijli / aethersafta / kiran-via-soorat). Parallelizable to
  a sub-agent. Any file regression filed at
  `docs/issues/2026-MM-DD-<project>-rc2-regression.md`.
- **Soak strategy split into rc.3 + rc.4** (2026-05-12 plan):
  - **rc.3** — ≤6h soak proof on the dev box. The dirty-fast gate:
    if anything regresses inside 6h, we cut rc.3 and iterate before
    sinking the 24h+ runs. Punchlist:
    [`docs/archive/punchlists/3-0-rc-3-punchlist.md`](docs/archive/punchlists/3-0-rc-3-punchlist.md).
  - **rc.4** — extended soak from 24h → up to 3 days. **1-day
    clean = earliest cut for 3.0.0 GA.** The 3-day window is the
    focus of the first few 3.0.x patches (anything that surfaces
    between 24h and 72h becomes a 3.0.1+ tracked item, not a GA
    blocker). Punchlist:
    [`docs/archive/punchlists/3-0-rc-4-punchlist.md`](docs/archive/punchlists/3-0-rc-4-punchlist.md).
- VERSION 3.0.0-rc.2 → 3.0.0-rc.3 → 3.0.0-rc.4 → 3.0.0 + tag once
  the rc.4 24h-clean gate passes.

## [3.0.0-rc.1] — 2026-04-30

**Release-candidate cut of the v3 native-backend work.** Dual backend
(wgpu + native AMD) ships against the same public API surface; the
`Backend` 25-slot fnptr table routes `gpu_buffer_*` /
`gpu_compute_dispatch` / `gpu_texture_*` / `gpu_render_*` /
`gpu_surface_*` to the appropriate impl. Native path is direct
AMDGPU DRM ioctls (no libdrm), with `samvada` as the sister AGNOS
package providing logind master delegation via libsystemd C-shim.

The 5 ship-blockers from the
[2026-04-30 audit](docs/audit/2026-04-30-audit.md) are fixed in
tree (HIGH-1, HIGH-2, MED-1, MED-3, MED-6 + LOW-6 bundled). Audit
disposition: 10 deferred items file as the rc.2 punchlist
(`docs/development/3-0-rc-2-punchlist.md`) — official `3.0.0` ships
once those land clean.

**Metrics**: 35 src/ modules / ~14,500 LoC / 1828 CPU asserts across
3 test files (was 1819 pre-audit; +9 from MED-3 odd-dim rejection
asserts) / `dist/mabda.cyr` ~11,500 lines / 7 GPU integration
programs (`phase0`, `compute_e2e`, `render_e2e`, `render_graph_e2e`
on wgpu; `native_compute_store`, `native_texture_e2e`,
`native_render_e2e` on native; plus `native_kms_summary`,
`native_kms_modeset_smoke`, `native_present_e2e` for Phase D).

The remaining v3.0.0-dev entries below are dev-track items that
shipped over the v3 cycle; they remain dated and per-step for
historical traceability.

### Added — 2026-04-30 (Session 26 — Steps 6.2 + 6.5 native render PM4 composer)

The native render path's CPU-testable structure is now end-to-end in
tree. Register addresses + minimums, VS+FS shader bytes, and the full
clear-triangle PM4 stream composer all land with by-construction CPU
asserts pinning every emitted byte. Layer-2 byte-exact verification
against radv-IB capture remains gated on Hyprland.

- **Step 6.2(a) — graphics-pipeline register addresses + minimums.**
  12 SH/context register addresses (VS+PS PGM_LO/HI/RSRC1/RSRC2 + SPI
  shader format outputs + CB_TARGET_MASK) and 6 spec-derived field
  minimums (RSRC1/RSRC2/format/vcount). 30 CPU value-asserts in
  `tests/tcyr/mabda_v3.tcyr`. Capture-protocol doc filed at
  `docs/proposals/v3-shader-bytes-capture.md` (298 lines).
- **Step 6.2(b) FS — `native_gfx9_shader_solid_red`.** 92-byte
  hand-encoded fragment shader emitting solid red via 4× `v_mov_b32`
  + `exp mrt0 done vm` + `s_endpgm` + 16-NOP prefetch padding. Each
  dword spec-cited from the GFX9/GCN5 ISA spec. 26 byte-asserts.
  `GFX9_FS_SOLID_RED_SIZE = 92` exposed for Step 6.5 BO sizing.
- **Step 6.2(b) VS — `native_gfx9_shader_fullscreen_triangle_vs`.**
  116-byte VS computing NDC fullscreen triangle from system VGPR v0
  via the standard radv pattern `(vid&1)*4-1, (vid>>1)*4-1`. VOP2
  arithmetic encodings cross-checked against
  `clang -target amdgcn--amdhsa -mcpu=gfx90c -O2 -nogpulib`
  disassembly (`llvm-objdump -d`) of an equivalent CL kernel — same
  Layer-1 protocol the compute shader used. 32 byte-asserts.
  `GFX9_VS_FULLSCREEN_TRIANGLE_SIZE = 116` exposed for Step 6.5.
- **Step 6.5(a) — clear-triangle PM4 register addresses + value
  constants.** 38 new register addresses (15 pipeline-static ctx +
  21 pass-target + 2 UConfig graphics) and 12 simple value constants
  (target masks, blend / cull / clip defaults, primitive type, SPI
  hang-quirk minimum, DB defaults). Every address extracted from
  authoritative Mesa
  `https://gitlab.freedesktop.org/mesa/mesa/-/raw/main/src/amd/registers/gfx9.json`
  with citation comment. 50 CPU value-asserts. Plus 3 composed
  bit-pattern values (`CB_COLOR_CONTROL_NORMAL_COPY = 0xCC0010`,
  `CB_COLOR0_INFO_RGBA8_UNORM = 0x28`,
  `CB_COLOR0_ATTRIB_2D_LINEAR_RGBA8 = 0x10000000`).
- **Step 6.5(b) — PM4 stream composer for clear-triangle dispatch.**
  Four-block split per `docs/proposals/v3-backend-interface.md` v2.1:
  `native_pm4_build_render_pipeline_sh` (VS+PS shader VAs + RSRC,
  48 B), `_pipeline_ctx` (mode-static state, 240 B),
  `_pass_target` (RT bind + viewport + scissor, 152 B),
  `_draw_tail` (DRAW_INDEX_AUTO, 12 B). Top-level
  `native_pm4_build_render_clear_triangle(buf, vs_va, fs_va, rt_va,
  rt_width, rt_height)` composes the four blocks + ACQUIRE_MEM
  preamble + UConfig graphics + NOP padding to 256-dword alignment
  (1024 B total). Helpers `native_int_to_f32_bits` +
  `native_f32_neg_bits` for viewport f32 conversion (route through
  stdlib `f64_from` and color.cyr `f64_to_f32`). 75 CPU asserts
  exercise int↔f32 helpers + each block in isolation + the top-level
  composer.

### Fixed — 2026-04-30 (catches during Steps 6.2 + 6.5)

- **`SPI_SHADER_{POS,Z,COL}_FORMAT` addresses scrambled in 6.2(a).**
  Initial 6.2(a) shipped POS=0xA710, Z=0xA708, COL=0xA70C. Authoritative
  Mesa gfx9.json: POS=0xA70C, Z=0xA710, COL=0xA714. Caught during
  6.5(a) cross-check before any HW test ran. Lesson now codified in
  `docs/proposals/v3-shader-bytes-capture.md` § "Authoritative source
  for register addresses": every `R_*` constant must cite its
  gfx9.json `map.at` value.
- **PGM_HI mask in 6.5(b) `pipeline_sh` block.** Initial composer used
  `(va >> 40) & 0xFFFFFFFF`; correct mask matches compute pattern
  (line ~809) — `& 0xFF` (8 bits, bits 40-47 of VA). Cyrius's `>>`
  on i64 is logical (no sign-extend), so the bug was producing
  garbage in high bits of a 32-bit register that hardware would
  ignore but cluttered the IB.
- **CB_COLOR_CONTROL design-doc value 0xCC was field-shorthand.**
  `docs/proposals/v3-native-render-design.md` listed 0xCC for "NORMAL
  ROP". The bare 0xCC interpreted as the encoded register would set
  DEGAMMA_ENABLE bit 3 and put MODE=4 (CB_DECOMPRESS). Authoritative
  composition: MODE=CB_NORMAL (1) << 4 = 0x10, ROP3=0xCC << 16 =
  0xCC0000, union = 0xCC0010. Now exposed as
  `GFX9_CB_COLOR_CONTROL_NORMAL_COPY`.

### Unblocked — 2026-04-30 (toolchain + tooling)

- **Cyrius distlib 64-KB-per-module truncation fixed upstream in
  v5.7.36.** `src/backend_native.cyr` grew past 64 KB during the
  6.2 work. Cyrius distlib's read buffer (`alloc(65536) /
  file_read_all(..., 65535)` in `cbt/commands.cyr:894`) silently
  truncated, producing a bundle missing every fn defined past
  byte 65535. Fixed upstream — buffer raised 64 KB → 256 KB. Mabda
  pin moved 5.5.20 → 5.7.35 → 5.7.36 across the session.
- **Cyrius lint/fmt now per-file (5.7.x CLI shape change).** Bare
  `cyrius lint` / `cyrius fmt --check` (repo-wide) is gone — both
  require an explicit file argument. Project-wide form for downstream
  consumers is now a shell loop:
  `for f in src/*.cyr; do cyrius lint "$f" || exit 1; done`. CLAUDE.md
  P(-1) Scaffold Hardening section still describes the bare form;
  flag for Tier 4 doc update.
- **clang + LLVM AMDGPU installed on the dev box.** `clang 22.1.3` +
  `llvm-objdump` + `llvm-mc`. Unblocks Layer-1 cross-check protocol
  (hand-encoded shader bytes vs `clang -target amdgcn--amdhsa
  -mcpu=gfx90c -O2 -nogpulib` disassembly). Used for the 6.2(b) VS
  arithmetic VOP2 encodings.

### Methodology note — 2026-04-30 (ground-truth-everything)

The session's bug catches (scrambled SPI addresses, PGM_HI mask,
CB_COLOR_CONTROL value, six test arithmetic errors) all share a
shape: speculation-from-design-doc that didn't survive a check
against the authoritative source. The protocol now reflected in
`docs/proposals/v3-shader-bytes-capture.md`:

- Layer 1 (shader ISA bytes) — clang `amdgcn--amdhsa` + `llvm-objdump`
  is the cross-check tool. Reference CL kernel preserved in the proposal
  doc for re-verification.
- Layer 2 (PM4 packet stream) — `RADV_DEBUG=hang` IB dump from a vkcube
  clear-triangle is the cross-check. **Currently gated on Hyprland**
  (the dev box is Arch base, no DRI3, vkcube needs a presentation
  surface). Once unblocked, run on the existing
  `native_pm4_build_render_clear_triangle` output to claim Step 6.5
  done.
- Register addresses — Mesa
  `https://gitlab.freedesktop.org/mesa/mesa/-/raw/main/src/amd/registers/gfx9.json`
  is the source of truth. Lookup script captured inline in the
  proposal doc. Every `R_*` constant in `src/backend_native.cyr`
  carries a `# Mesa 0x028XYZ` citation comment.

### Added — 2026-04-30 (Step 6.6 — render-ring dispatch)

`native_render_dispatch_simple` lands as the GFX-ring analog of
`native_compute_dispatch_cached`. Routes through the same Mesa-shape
4-chunk submit (BO_HANDLES + SYNCOBJ_OUT + FENCE + IB) on the same
per-context cached IB+fence, with a per-dispatch syncobj. Three
deltas vs the compute path:

- `ip_type = AMDGPU_HW_IP_GFX` (was `_COMPUTE`) selects the graphics
  ring.
- `ib_flags = 0` (compute uses `0x08` /
  `AMDGPU_IB_FLAG_TC_WB_NOT_INVALIDATE`). The render PM4 stream's
  ACQUIRE_MEM preamble (block 0 of
  `native_pm4_build_render_clear_triangle`) does its own cache
  invalidate; we don't need the kernel-side TC writeback hook that
  the compute flag toggles.
- BO_HANDLES list shape: `(fence / vs / fs / rt / ib)` at residency
  priorities `(1 / 4 / 4 / 3 / 10)`. Compute is
  `(fence / stub / out / shader / ib)` at `(1 / 3 / 3 / 4 / 10)` —
  shader prio (4) goes to both VS and FS, target prio (3) goes to
  the RT, the compute stub drops out.

Two CPU-testable helpers split out of the inline shape:
`native_render_handles_write` (24-byte vs/fs/rt triple, analog of
`native_buf_pair_write`) and `native_render_bo_list_pack` (5-entry
40-byte residency list builder). 15 new CPU asserts in
`tests/tcyr/mabda_v3.tcyr` pin both layouts and guard against an
accidental "same shape as compute" refactor.

The full submit + syscall path is HW-gated — the e2e gate is
6.9(b)'s `programs/native_render_e2e.cyr`. 712 v3 (was 697) +
624 mabda CPU asserts green; smoke + lint clean.

### Added — 2026-04-30 (Step 6.8(c) — native render slot wrappers)

The 4-block PM4 split from `docs/proposals/v3-backend-interface.md`
v2.1 lands in code: two new structs (`NativeRenderPipeline`,
`NativePass`) plus seven slot wrappers wire the public render API
through to the native graphics ring.

- **`NativeRenderPipeline`** (320 B): header (vs+fs handle/va, 32 B)
  + pre-built `pipeline_sh_block` (48 B, exact output of
  `native_pm4_build_render_pipeline_sh`) + pre-built
  `pipeline_ctx_block` (240 B, exact output of
  `native_pm4_build_render_pipeline_ctx`). Packed once at
  `pipeline_create` time via `native_render_pipeline_pack`. Per the
  4-block split's pipeline-static lifetime, these blocks are encoded
  once and memcpy'd into every IB that uses this pipeline.
- **`NativePass`** (32 B): ctx_ref / rt_ptr / clear_color_ptr +
  reserved. Layout matches `_backend_wgpu_render_pass_begin`'s
  pass struct shape for parity. v2-native defers all PM4 emit to
  `pass_draw` rather than splitting begin/draw — single-draw-per-
  pass means the lifetime split has no caching value yet.
- **Seven slot wrappers** in `src/backend_native.cyr`:
  - `_backend_native_render_target_create_2d_rgba8` /
    `_backend_native_render_target_release` — wrap Step 6.3's
    `native_rt_create_2d_rgba8` / `_release` primitives.
  - `_backend_native_render_pipeline_create` /
    `_backend_native_render_pipeline_release` — alloc + pack /
    zero. `color_fmt` accepted for slot ABI parity but ignored
    (only RGBA8_UNORM supported on native v2).
  - `_backend_native_render_pass_begin` — alloc 32 B, stash refs.
    No PM4 emit; defers to `pass_draw`.
  - `_backend_native_render_pass_draw` — composes the full IB
    (ACQUIRE_MEM preamble + 2 UConfig + memcpy `pipeline_sh_block`
    + memcpy `pipeline_ctx_block` + `_pass_target` from RT extents
    + `_draw_tail` + NOP padding to 256 dwords) and dispatches via
    Step 6.6's `native_render_dispatch_simple`. `vc` / `ic` accepted
    for ABI parity; the FS+VS pair is fixed-shape (3-vertex
    fullscreen triangle), so the actual draw_tail uses
    `GFX9_FULLSCREEN_TRI_VCOUNT` regardless.
  - `_backend_native_render_pass_end` — zero pass struct.
- **`NativeRenderTarget` extended 32 → 40 B**: added width / height
  fields at +32 / +36 (u32 each). Required by `pass_draw` to feed
  RT dimensions into `native_pm4_build_render_pass_target`. The RT
  is the source of truth for its own dimensions; consumers
  shouldn't reconstruct from `size = w*h*4`.
- **`backend_native_new()`** now wires all 21 slots —
  `backend_is_complete()` returns 1 (was 0 with v2 render range
  pending since 6.8(b) close).

**Load-bearing CPU test:**
`test_native_render_pipeline_pack_matches_composer` asserts that
the cached `pipeline_sh_block` and `pipeline_ctx_block` inside a
freshly-packed `NativeRenderPipeline` are dword-identical to what
the standalone composers emit into a parallel scratch buffer. Guards
against the "memcpy fast path silently diverges from the composer"
class of bug — if `native_pm4_build_render_pipeline_sh` ever
changes its emit order or count, this test fails immediately rather
than producing a corrupt IB at HW dispatch.

**v2-native limitations** (documented inline; lifted in v3.x):
single draw per pass, no pipeline state caching across draws,
`clear_color_ptr` ignored (FS shader hardcodes red — Step 6.2(b)),
`color_fmt` ignored (only RGBA8_UNORM).

819 v3 (was 712) + 624 mabda CPU asserts green; smoke + lint clean.

### Added — 2026-04-30 (Step 6.9(b) — native render e2e program)

`programs/native_render_e2e.cyr` (243 lines) lands as the
native-path mirror of `programs/render_e2e.cyr`. Drives the full
6.x chain end-to-end through the public 6.9(a) `gpu_render_*` API
in one program:

```
gpu_context_new_native()
  → vs/fs shader BOs (4 KiB GTT each, va_map'd at canonical-high)
  → vs_mod/fs_mod (handle, va) pairs
  → gpu_render_target_create_2d_rgba8(ctx, 256, 256)
  → gpu_render_pipeline_create(ctx, &vs_mod, &fs_mod, 0)
  → gpu_render_pass_begin(ctx, rt, &clear)
  → gpu_render_pass_draw(ctx, pass, pipe, 3, 1)   # GFX-ring submit
  → gpu_render_pass_end(ctx, pass)
  → load8(rt_addr + 0..3)  # native RT is GTT-mapped → CPU-direct
  → expect (0xFF, 0x00, 0x00, 0xFF)
```

Native RT is GTT-mapped linear — readback is a direct `load8` of
the mmap'd bytes. No `copy_texture_to_buffer` round-trip needed
(unlike the wgpu path). Twelve named exit codes (0–11) map to
specific failure classes for unattended runs.

Wired into the Makefile as `build/native_render_e2e` /
`test-native-render-e2e` (mirrors the `native_compute_store` /
`native_texture_e2e` pattern; no C launcher since the native path
doesn't link wgpu-native).

**Documented HW-time failure modes** (most likely first, with the
reasoning so future-you can read it cold):

- **A. Post-draw cache flush missing.** The 6.5(b) PM4 composer
  emits ACQUIRE_MEM (cache *invalidate*) at the start of the stream
  — for shader-fetch correctness — but no end-of-pass
  CACHE_FLUSH_AND_INV. radv emits one before reading the RT. If
  pixel(0,0) reads back as 0x00000000 (uninitialized GTT) while
  syncobj signaled normally, this is the suspect. Fix lands in a
  6.x follow-up (extend the composer with a CACHE_FLUSH_AND_INV at
  draw_tail end).
- **B. TDR on the GFX ring.** ~10000ms elapsed + non-zero rc =
  ring hang. `dmesg | grep amdgpu` confirms; Layer-2 byte-diff
  vs radv localizes the bad packet.
- **C. Pipeline state register mis-encoding.** Non-red pixel
  (e.g. black) means FS ran but RT bind / blend / target-mask is
  wrong. Suspect 6.5(a)'s pipeline_ctx register addresses.

Build-clean (`cyrius build programs/native_render_e2e.cyr` succeeds;
full include chain links). HW-gated to run — needs amdgpu + valid
render-node fd. CI runners without DRM skip; developer gate is
local `make test-native-render-e2e` on a Cezanne / equivalent box.

**Phase C render is now code-complete** — every 6.x sub-bullet has
either landed or is a HW-time follow-up (post-draw flush, Layer-2
verify). The structural critical path from "shader bytes" to
"pixel verified" is in tree.

### Added — 2026-04-30 (Step 6.10 prep — CACHE_FLUSH_AND_INV builder)

Stand-alone PM4 primitive for the post-draw cache flush radv emits
before any CB→CPU readback. Lands as a separate prep step (not yet
wired into the composer) so the moment HW data confirms the
hypothesis from `programs/native_render_e2e.cyr`'s "Failure A"
note, the fix is one call-site addition rather than a fresh
research session.

- **`native_pm4_event_write(buf, pos, event_type, event_index)`** —
  general-purpose 2-dword EVENT_WRITE builder. Body packs
  `event_type` in bits[5:0] and `event_index` in bits[11:8] (matches
  Mesa's `EVENT_TYPE(t) | EVENT_INDEX(i)` macro convention). Used
  for `event_index = 0` "other" events; TS-style events with a
  64-bit writeback address need RELEASE_MEM (deferred).
- **`native_pm4_event_write_cache_flush_and_inv(buf, pos)`** —
  convenience wrapper that emits the canonical
  `EVENT_TYPE = CACHE_FLUSH_AND_INV (0x16)`,
  `EVENT_INDEX = OTHER (0)` packet. The CP processes this event
  before writing the user-fence completion seqno, so by the time
  the syncobj signals the RT writes are CPU-visible.
- Four GFX9 event-type / event-index constants exposed and pinned:
  `GFX9_EVENT_TYPE_CACHE_FLUSH = 0x04`,
  `GFX9_EVENT_TYPE_CACHE_FLUSH_AND_INV = 0x16`,
  `GFX9_EVENT_INDEX_OTHER = 0`, `GFX9_EVENT_INDEX_TS = 5`. All
  cited from Mesa `gfx9.json`'s `VGT_EVENT_TYPE` enum (the same
  authoritative source 6.5(a)'s register addresses use).

**Not yet wired into the render PM4 composer.** The first
`make test-native-render-e2e` on Cezanne is the gate. Two outcomes
the prep is designed for:

- If pixel readback returns the GTT 0x55 sentinel (Failure A in
  the e2e program's docstring), append
  `native_pm4_event_write_cache_flush_and_inv(buf, pos)` after
  the draw_tail in `native_pm4_build_render_clear_triangle`. One
  call-site change; the builder + tests are already done.
- If HW reveals a different failure class, the builder is still
  needed for Phase D surface present (end-of-frame flush before
  the page-flip ioctl) — not throwaway work even in the
  non-flush-bug branch.

**5 CPU tests, 17 asserts:** GFX9 constants pinned, EVENT_WRITE
binary form (header `0xC0004600` + body `0x00000016` for
CACHE_FLUSH_AND_INV), wrapper byte-exact equivalence, position-
tracking composability with `native_pm4_nop`, event_index packing
(verified with a non-zero index = 5 case so future TS-event paths
can build on this).

### Added — 2026-04-30 (Step 7.1(a) — Phase D DRM/KMS foundation)

First Phase D bite lands: a new module `src/backend_native_kms.cyr`
(243 lines) implementing the DRM/KMS GetResources ioctl. Filed
separately from `backend_native.cyr` because the surface path is
structurally distinct from the compute / render path — `card0`
master node + `DRM_IOCTL_MODE_*` family, vs `renderD128` render
node + `DRM_IOCTL_AMDGPU_*` family.

- **`DRM_IOCTL_MODE_GETRESOURCES`** (= `0xC04064A0`) — derived from
  `_IOC(RW, 0x64, 0xA0, 64)`. Returns the kernel's count of FBs /
  CRTCs / connectors / encoders + ID arrays for each.
- **`drm_mode_card_res`** struct shape (64 bytes, every field
  pinned by CPU asserts): four `*_ptr` fields, four `count_*`
  fields (IN: capacity, OUT: actual), four extent-limit fields.
- **`native_drm_mode_get_resources(fd, req)`** — low-level
  ioctl wrapper. Caller controls `req` zeroing (count-only pass
  vs array-fill pass).
- **`native_kms_init(fd)`** — the two-pass driver. Pass 1 with
  null pointers + zero counts to discover sizes; pass 2 with
  heap-allocated arrays of the discovered sizes. Returns a
  96-byte `KmsState` (or 0 on failure / no DRM master).
- **`KmsState`** struct (96 bytes): fd + 4 counts + 4 ID array
  pointers + 4 extent-limit fields + 24 reserved bytes for
  per-connector / per-encoder summary tables landing in 7.1(b/c).
- **13 short field accessors** (`kms_state_fd`, `kms_state_count_*`,
  `kms_state_*_ids`, `kms_state_min_width` etc.) keep call sites
  readable without spreading the field-offset constants through
  consumers.
- **`MODE_GETCONNECTOR`** (= `0xC05064A7`) and **`MODE_GETENCODER`**
  (= `0xC01464A6`) ioctl-number constants exposed for sub-bites
  (b) + (c). Helper fns land in those steps.
- **`native_kms_release(state)`** — safe-zero teardown. Bump-
  allocator pattern means heap allocs aren't freed (consistent
  with `native_compute_dispatch_cached`); zeroing the struct
  surfaces stale-pointer use as null on subsequent loads.

`backend_native_kms.cyr` is wired into the include chain
(`src/lib.cyr`) and `[lib].modules` (`cyrius.cyml`) so
`cyrius distlib` bundles it for downstream consumers and the
smoke build links it.

5 CPU tests, 51 asserts in `tests/tcyr/mabda_v3.tcyr`: ioctl
numbers re-derived from first principles to catch transcription
drift, drm_mode_card_res field offsets pinned, KmsState layout
+ accessor round-trips, release safe-zero (null + populated).
The `native_kms_init` driver itself is HW-gated — needs a DRM
master fd (`/dev/dri/card0`), which CI runners typically lack.

### Fixed — 2026-04-30 (caught during Step 7.1(a))

- **`cyrius lint` 128 KiB read-buffer cap** surfaced when
  `tests/tcyr/mabda_v3.tcyr` crossed 131,072 bytes during the
  7.1(a) test additions. `cyrlint.cyr:523` allocs
  `var buf = alloc(131072)` and `file_read_all(path, buf, 131072)`
  truncates anything larger — the linter then misreports
  "unclosed braces at end of file" near the cutoff while the
  file is structurally fine. Identical class of bug to the
  `cyrius distlib` 64K truncation fixed in 5.7.36 (raised to
  256K). cyrlint never got the same treatment; as of cyrius
  5.7.42 the cap is still 128 KiB. Worked around by tightening
  the new test bodies' assertion messages so the file lands
  at 130,932 bytes (140 bytes headroom). Saved as a memory note;
  real fix is to bump cyrlint's buffer upstream and re-pin —
  noted as a tooling follow-up.

### Added — 2026-04-30 (Step 7.1(b) — DRM connector primitives)

Extends `src/backend_native_kms.cyr` with the data structures the
per-connector enumeration driver (landing in 7.1(c)) will consume:

- **`drm_mode_get_connector`** struct shape (80 bytes; 16 fields
  pinned by CPU asserts). Same two-call protocol as
  drm_mode_card_res — pass 1 with zero counts to discover sizes,
  pass 2 with caller-allocated arrays for encoder IDs, modes,
  property IDs, and property values. Caller MUST set `connector_id`
  at +48 before the ioctl (kernel keys lookup off it).
- **`drm_mode_modeinfo`** struct shape (68 bytes; 13 numeric fields
  for clock + h/v timings + flags + type + a 32-byte fixed-width
  name buffer at +36..+68). Each modes_ptr entry in a populated
  drm_mode_get_connector is one of these.
- **Connection-status enum**: `DRM_MODE_CONNECTED = 1`,
  `DRM_MODE_DISCONNECTED = 2`, `DRM_MODE_UNKNOWNCONNECTION = 3`.
- **Connector-type enum**: 12 values covering modern desktop +
  laptop hardware — `Unknown` (0), `VGA` (1), `DVII` (2), `DVID`
  (3), `DVIA` (4), `DisplayPort` (10), `HDMIA` (11), `HDMIB` (12),
  `eDP` (14), `VIRTUAL` (15), `DSI` (16), `USB` (20). Obscure
  pre-2010 types (TV / Composite / 9PinDIN) deferred until a
  consumer asks.
- **`native_drm_mode_get_connector(fd, req)`** — low-level ioctl
  wrapper. Caller manages the two-call zeroing pattern.

The higher-level "discover every connector" driver is deferred to
7.1(c), where it composes naturally with encoder discovery + the
topology summary fn.

### Changed — 2026-04-30 (Phase D test split)

`tests/tcyr/mabda_v3.tcyr` was approaching cyrlint's 128 KiB
read-buffer cap (the bug surfaced during 7.1(a) close — see
session 26 notes). Split out Phase D tests into a new file
**`tests/tcyr/mabda_v3_phase_d.tcyr`** (9.5 KB, 100 asserts across
9 tests). The boundary is clean: every test in the new file
exercises `src/backend_native_kms.cyr` exclusively. `make test`
runs it after `mabda_v3.tcyr`. As 7.x grows (per-connector
enumeration in 7.1(c), modeset in 7.2, framebuffer in 7.3,
page-flip in 7.4, etc.) new Phase D tests land in this file and
keep `mabda_v3.tcyr` under the cap.

`mabda_v3.tcyr` shrank 134 KB → 126 KB (8 KB headroom). Total
asserts unchanged: 836 v3 + 100 phase_d = 936, was 887 at 7.1(a)
close (+49 from 7.1(b)'s 4 new tests).

### Added — 2026-04-30 (Step 7.1(c) — Phase D discovery HW-verified)

Closes Phase D discovery: encoder ioctl + struct, three name-lookup
helpers, the `native_kms_summary` topology printer, and a runnable
`programs/native_kms_summary.cyr` diagnostic that **was verified
live on Cezanne** to print the real DRM/KMS topology of the
machine.

- **`drm_mode_get_encoder`** struct shape (20 bytes; 5 fields:
  encoder_id / encoder_type / crtc_id / possible_crtcs /
  possible_clones).
- **`DRM_MODE_ENCODER_*`** enum (9 values: NONE / DAC / TMDS /
  LVDS / TVDAC / Virtual / DSI / DPMST / DPI). DAC + TMDS + LVDS
  cover legacy / desktop / laptop; Virtual / DSI / DPMST / DPI
  cover modern ARM + DP-MST setups.
- **`native_drm_mode_get_encoder(fd, req)`** — low-level ioctl
  wrapper. Caller sets encoder_id at +0 before calling.
- **Three name-lookup helpers** returning cstr labels:
  `native_drm_connector_type_name(t)` → "DP" / "HDMI-A" / "eDP" / "?",
  `native_drm_encoder_type_name(t)` → "TMDS" / "DP-MST" / "DAC" / "?",
  `native_drm_connection_status_name(c)` → "connected" / "disconnected" / "unknown" / "?".
  Inline if/elif chains rather than data tables — keeps the
  module pure-Cyrius (no string-table runtime), and the fallback
  "?" surfaces any new kernel value visibly.
- **`native_kms_summary(state)`** — walks the connector + encoder
  ID arrays from a populated KmsState and prints one line per
  resource to stdout. Output shape:
  ```
    conn 110 HDMI-A-1 connected enc 109
    enc 109 TMDS crtc 87 poss 0x0000000F
  ```
  Returns 0 on full success, negative errno on the first ioctl
  that fails; partial output prints up to the failure point —
  useful when debugging which connector is misbehaving.
- **`programs/native_kms_summary.cyr`** — runnable diagnostic
  with a `card0..card9` scan so DRM node renumbering doesn't
  matter (Cezanne lands at `card1` on this box; other systems
  may use `card0`). Opens the first available card-node, calls
  `native_kms_init` for the GetResources discovery, then
  `native_kms_summary` for per-resource enumeration. 4 named
  exit codes (0–3) for unattended runs.

**HW verification (Cezanne, 2026-04-30):** ran cleanly on the dev
box. Discovered 4 connectors (1 HDMI-A-1 connected to CRTC 87 +
3 DP disconnected) and 8 encoders (4 TMDS + 4 DP-MST; all with
possible_crtcs = 0x0000000F = all 4 CRTCs usable). Framebuffer
extent: up to 16384×16384. Real-world output matches the documented
shape exactly. Phase D discovery is now end-to-end HW-validated —
no longer "structurally tested but unrun."

6 new CPU tests, 31 asserts in `tests/tcyr/mabda_v3_phase_d.tcyr`:
encoder field offsets (6), encoder-type enum (9), connector + encoder
+ connection name-lookup spot-checks via first-byte comparison (5
+ 5 + 4), summary null-safe (2). The HW path itself is exercised
via `make test-native-kms-summary`.

### Added — 2026-04-30 (Step 7.2(a) — per-connector mode enum + preferred picker)

Foundation for Phase D mode-set: walk a connector's `modes_ptr`
array, pick the EDID-preferred mode, expose dimensions + refresh.
HW-verified on Cezanne — the diagnostic now reports
`2560x1440@59Hz preferred` for the active monitor.

- **`native_kms_get_connector_modes(fd, conn_id, count_out)`** —
  two-call wrapper (count → fill) returning a heap
  `drm_mode_modeinfo[count]` array. Pass-1 reads only count_modes;
  pass-2 alloc'd to that count and refills. Returns 0 on failure
  or when count_modes==0 (typical for disconnected connectors).
  Connection-status filtering is the caller's responsibility.
- **`DRM_MODE_TYPE_*`** enum: `BUILTIN = 0x01` (deprecated),
  `PREFERRED = 0x08` (load-bearing — EDID's preferred mode hint),
  `USERDEF = 0x20`, `DRIVER = 0x40` (typical modern flag). A
  modern monitor's PREFERRED-flagged mode is typed
  `DRIVER | PREFERRED = 0x48`.
- **`native_kms_pick_preferred_mode(modes_ptr, count)`** — returns
  index of the first mode with the PREFERRED bit set, falls back
  to 0 when no mode is flagged. Matches radv's
  `radv_get_preferred_mode` shape.
- **Five mode accessors**: `native_kms_mode_hdisplay/_vdisplay/
  _vrefresh/_type/_refresh_hz`. The last is the load-bearing one —
  computes refresh as `(clock × 1000) / (htotal × vtotal)` because
  the kernel-reported `vrefresh` field is unreliable on modern
  kernels (libdrm derives it the same way; the raw `_vrefresh`
  accessor is exposed only for debugging the kernel's value).
- **Diagnostic extended.** `programs/native_kms_summary.cyr` now
  walks each CONNECTED connector, fetches its modes array, picks
  the preferred index, and prints
  `conn 110: 2560x1440@59Hz preferred (42 mode total)`. The
  hardware run on Cezanne verified the full path end-to-end.

7 new CPU tests, 22 asserts in `tests/tcyr/mabda_v3_phase_d.tcyr`:
DRM_MODE_TYPE_* constants, null-safety on the modes wrapper +
picker, picks-first-preferred (synthetic 3-mode array with two
preferred), falls-back-to-0 (no preferred), all 5 mode accessors,
refresh_hz computed against canonical 1080p60 timing
(clock=148500, htotal=2200, vtotal=1125 → exactly 60 Hz).

### Added — 2026-04-30 (Step 7.3 — KMS framebuffer primitives)

The kernel-side handle that turns a GEM BO into something a
DRM/KMS CRTC can scan out. Without this, 7.2(b)'s SETCRTC has
nothing to display.

- **`DRM_IOCTL_MODE_ADDFB2`** (= `0xC06464B8`) + **`RMFB`**
  (= `0xC00464AF`) ioctl numbers, derived from first principles
  in CPU tests so transcription drift surfaces immediately.
- **`drm_mode_fb_cmd2`** struct shape (100 bytes): fb_id (u32 OUT)
  + width/height/format/flags + 4-plane arrays for handles
  (u32×4), pitches (u32×4), offsets (u32×4), modifiers (u64×4).
  AddFB2 supports up to 4 planes for YUV; single-plane RGB scanout
  uses planes[0] only.
- **Four `DRM_FORMAT_*` fourcc constants**: `XRGB8888` (0x34325258),
  `ARGB8888` (0x34325241), `XBGR8888` (0x34324258),
  `ABGR8888` (0x34324241). The wgpu ↔ DRM byte-order mapping is
  documented inline:
  - wgpu `RGBA8_UNORM` (memory: R G B A) ↔ DRM `ABGR8888`
  - wgpu `BGRA8_UNORM` (memory: B G R A) ↔ DRM `ARGB8888`
  v3 Phase D scans out from RGBA8 BOs (matches the render path's
  RT format), so `ABGR8888` is the working format. `XRGB`/`XBGR`
  are exposed for opaque scanout where alpha is don't-care.
- **`DRM_FORMAT_MOD_LINEAR`** (0) — explicit linear-tiling
  modifier for clarity at call sites. Tiled scanout (DCC, swizzle)
  is post-v3.0 perf work.
- **Low-level wrappers**: `native_drm_mode_add_fb2(fd, req)` and
  `native_drm_mode_rm_fb(fd, fb_id_ptr)`.
- **High-level helpers**:
  `native_kms_add_fb_xrgb8888(fd, bo_handle, w, h, pitch)` returns
  the FB ID on success (always > 0), 0 on failure.
  `native_kms_rm_fb(fd, fb_id)` releases. Both null-safe.

The actual ADDFB2 ioctl is not exercised on HW yet — properly
exercising it needs the BO + master-fd + render-fd cross-namespace
plumbing (KMS lives on master / `card0`, GEM allocator typically
on render / `renderD128`) that 7.2(b)'s end-to-end modeset path
composes naturally. Structural primitives are fully CPU-tested
so when 7.2(b) lands the helpers are HW-ready.

5 new CPU tests, 34 asserts in `tests/tcyr/mabda_v3_phase_d.tcyr`:
ioctl numbers re-derived, drm_mode_fb_cmd2 field offsets +
4-plane sub-array consistency (handles[4] ends where pitches
starts, etc.), fourcc constants derived from ASCII byte values,
null-safety on both high-level fns.

### Added — 2026-04-30 (Step 7.2(b) — SETCRTC primitive)

The ioctl that actually flips a display: binds `(CRTC,
framebuffer, mode, connector list)` in one atomic kernel call.
Disabling a CRTC is the same ioctl with fb_id=0 + mode_valid=0
+ count_connectors=0 — the kernel reads that combination as
"stop scanning out from this CRTC."

- **`DRM_IOCTL_MODE_SETCRTC`** (= `0xC06864A2`) ioctl number,
  re-derived from first principles in CPU tests.
- **`drm_mode_crtc`** struct shape (104 bytes): connector ptr +
  count, CRTC ID, FB ID, scan-out (x, y), gamma_size,
  mode_valid flag, embedded `drm_mode_modeinfo` at +36. The
  embedded modeinfo end-aligns to the struct boundary exactly
  (36 + 68 = 104) — pinned in tests so any struct drift between
  modeinfo and SETCRTC layouts surfaces immediately.
- **Low-level** `native_drm_mode_set_crtc(fd, req)` wrapper —
  caller fills the 104-byte request directly.
- **High-level** `native_kms_set_crtc(fd, crtc_id, fb_id,
  conn_ids_ptr, conn_count, mode_ptr)` builds the request
  inline. Memcpy's the 68-byte modeinfo from the caller's
  pointer — typical input is the result of
  `native_kms_get_connector_modes` + `native_kms_pick_preferred_mode`
  followed by an offset into the modes array.
- **Convenience** `native_kms_disable_crtc(fd, crtc_id)` issues
  the same ioctl with all "active" fields zeroed. Useful for
  clean teardown after present, and as a CRTC-accessibility
  probe.

Documented inline:

- **Permission**: SETCRTC requires DRM master. On a running
  desktop the compositor (Hyprland / GNOME / KDE) holds master,
  so this ioctl returns EACCES from a non-master client. Need
  a vt-switch to a tty (which drops the previous master) or
  explicit `DRM_IOCTL_SET_MASTER` after the compositor releases.
- **Cross-fd**: `fb_id` only resolves on the fd where it was
  created. BO + AddFB2 + SETCRTC must all be reachable through
  one master fd. The PRIME bridge (next bite) is what lets a
  render-fd BO become a master-fd FB.

No HW exercise yet — saved for the end-to-end modeset bite
(7.2(c)) where we have BO → FB → SETCRTC composed end-to-end.

4 new CPU tests, 21 asserts in `tests/tcyr/mabda_v3_phase_d.tcyr`:
ioctl number derivation, drm_mode_crtc field offsets including
the embedded-modeinfo end-aligns-to-size sanity check,
null-safety on both helpers covering all 6 invalid-arg cases for
`set_crtc` plus 2 for `disable_crtc`.

### Added — 2026-04-30 (Step 7.2(c) — PRIME cross-fd BO bridge + AddFB2 HW-verified)

The DRM PRIME ioctl pair that bridges a GEM BO from the render
node's handle namespace into the master fd's, so a BO allocated
via the render fd can be wrapped by AddFB2 on the master fd.
**The end-to-end chain validated live on Cezanne in this bite.**

- **`DRM_IOCTL_PRIME_HANDLE_TO_FD`** (= `0xC00C642D`) — converts
  a render-fd handle to a kernel-level dmabuf fd.
- **`DRM_IOCTL_PRIME_FD_TO_HANDLE`** (= `0xC00C642E`) — converts a
  dmabuf fd to a master-fd handle (different from the render-fd
  handle; the two refcount the same underlying memory but each
  is closed independently).
- **`drm_prime_handle`** struct shape (12 B; handle / flags / fd).
  Same struct used for both directions — only which fields are
  IN vs OUT swap.
- **`DRM_CLOEXEC` (0x80000) + `DRM_RDWR` (0x2)** flag constants
  for HANDLE_TO_FD. CLOEXEC is mandatory in practice (otherwise
  fork+exec leaks the handle); RDWR is needed for KMS scanout
  BOs which the kernel writes to.
- **Low-level wrappers**: `native_drm_prime_handle_to_fd`,
  `native_drm_prime_fd_to_handle`.
- **High-level**: `native_kms_import_bo(card_fd, render_fd,
  render_handle)` — runs both ioctls + closes the transient
  dmabuf fd, returns the new card-fd handle (0 on failure).
  Caller is responsible for closing both handles when done
  (each fd has its own).

**Live HW verification on Cezanne (2026-04-30):**
`programs/native_kms_summary.cyr` was extended with an FB smoke
section that allocates a 256×256 GTT BO on `/dev/dri/renderD128`,
imports it onto the master `card1` fd via the PRIME bridge,
calls `native_kms_add_fb_xrgb8888`, prints the FB ID, then
cleans up. Real output:

```
fb smoke (render -> PRIME -> master AddFB2):
  render bo=1 card_handle=1 fb_id=145 PASS
```

This single live run validates the entire 7.3 + 7.2(c)
structural chain — AddFB2 was previously only CPU-tested.

4 new CPU tests, 13 asserts in `tests/tcyr/mabda_v3_phase_d.tcyr`:
ioctl numbers re-derived, drm_prime_handle field offsets, flag
constants, null-safety on the high-level bridge across all 3
invalid-arg cases.

### Added — 2026-04-30 (Step 7.2(d) — end-to-end modeset driver)

Composes everything from 7.1 + 7.2(a/b/c) + 7.3 into one call.
Plus a runnable smoke program that fills the resulting framebuffer
with solid red and sleeps 3 seconds — when run from a tty, the
screen visibly flips. Verified live on Cezanne up through the
SETCRTC permission gate.

- **`NativeKmsScanout`** struct (40 B): conn_id / crtc_id / fb_id
  / card_handle / render_handle / width / mapped_addr (u64) /
  height / bo_size. Every resource the caller needs to track for
  clean teardown lives in this one struct.
- **`native_kms_modeset_first_connected(card_fd, render_fd, state,
  out)`** — the load-bearing driver. Walks state's connector IDs,
  finds the first `DRM_MODE_CONNECTED` one, fetches its encoder,
  picks a CRTC from `possible_crtcs` (lowest set bit → index into
  `state.crtc_ids`), fetches the connector's modes array, picks
  the `DRM_MODE_TYPE_PREFERRED` one, allocates a render-fd BO
  sized to the mode at 256-byte pitch alignment, PRIME-imports to
  the card-fd handle namespace via `native_kms_import_bo`, AddFB2
  via `native_kms_add_fb_xrgb8888`, then SETCRTC via
  `native_kms_set_crtc`. Returns 0 on success; on failure returns
  one of 11 named negative rcs that map to specific failure
  steps — diagnostic value for unattended runs and for filing
  bug reports against specific kernels.
- **`native_kms_release_scanout(card_fd, render_fd, scanout)`** —
  teardown. Issues `disable_crtc` + `rm_fb` + 2 × `gem_close` +
  `bo_release_gtt` + zeroes the scanout struct. Idempotent on
  zero — every conditional skips its release call when the
  field is 0. Safe to call after a partial modeset failure.
- **`native_kms_lowest_set_bit(mask)`** — pure-Cyrius helper that
  returns 0..31 for the lowest set bit, -1 if no bit is set.
  Used by the modeset driver to pick a CRTC from
  `possible_crtcs`; exposed because it's tiny and callers
  building their own modeset paths will want it.
- **`programs/native_kms_modeset_smoke.cyr`** — runnable smoke.
  Opens `cardN` master fd + `renderD128`, runs discovery, calls
  the modeset driver, fills the BO with solid red (XRGB8888 LE
  pixel = `0x00FF0000`), sleeps 3 seconds via
  `clock_nanosleep(2)` (CLOCK_MONOTONIC, relative), tears down.
  Documented exit codes 0–4 + sub-rc decoding for code 4 (all 11
  modeset failure step codes).

**Verified live on Cezanne (2026-04-30, from a desktop session):**

```
mabda native modeset smoke (v3 Step 7.2(d))
opened card_fd=3
opened render_fd=4
discovered 4 connectors, 4 crtcs
FAIL: modeset rc=-11 (EACCES likely — not master; run from a tty)
```

This is the **expected** result from inside a Hyprland session —
the driver walks the entire pipeline (discovery → mode-pick →
encoder fetch → CRTC pick → BO alloc → PRIME bridge → AddFB2)
and only fails at the SETCRTC permission boundary. Running from
a tty (Ctrl-Alt-F2 drops Hyprland's master and systemd-logind
hands master to whoever's on the new vt) is the documented path
to the actual visible flip.

4 new CPU tests, 22 asserts in `tests/tcyr/mabda_v3_phase_d.tcyr`:
`lowest_set_bit` edge cases (bit 0, bit 1, mixed, high bit, zero
sentinel), NativeKmsScanout field offsets (10 fields), modeset
driver null-safety across all 4 invalid-arg cases, release
idempotent on zero scanout.

### Added — 2026-04-30 (Step 7.2(d.1) + 7.4 — master ioctls + page-flip)

Two complementary additions: explicit DRM master acquisition (so
the modeset smoke gives clean diagnostics on which step is
gated by perms) and the page-flip primitive that v3.0 surface
present is built on.

**Step 7.2(d.1) — DRM master acquisition:**

- **`DRM_IOCTL_SET_MASTER`** (`0x641E`) and **`DROP_MASTER`**
  (`0x641F`) — no-payload ioctls (dir=0, size=0).
- **`native_drm_set_master(fd)`** treats `-EINVAL` (already
  master) as success, otherwise returns the kernel errno.
- **`native_drm_drop_master(fd)`** for clean release after the
  smoke completes.
- The modeset smoke now calls SET_MASTER explicitly and prints a
  distinct diagnostic (rc + errno + actionable hint) instead of
  guessing at SETCRTC's `-EACCES`. On the dev box this surfaces
  `SET_MASTER: rc=-13 (errno=13)` immediately, with hints
  pointing at the logind / no-compositor / vkms workarounds.

**Step 7.4 — page-flip + event read:**

- **`DRM_IOCTL_MODE_PAGE_FLIP`** (`0xC01864B0`) ioctl number,
  `drm_mode_crtc_page_flip` struct (24 B; crtc_id / fb_id /
  flags / reserved / user_data).
- **`DRM_MODE_PAGE_FLIP_EVENT`** (0x01) + **`_ASYNC`** (0x02)
  flag constants. EVENT mode queues a vblank event the caller
  reads back; ASYNC mode flips immediately (tearing).
- **Low-level** `native_drm_mode_page_flip(fd, req)` +
  **high-level** `native_kms_page_flip(fd, crtc_id, fb_id,
  flags, user_data)` — null-safe on every ptr arg.
- **Event-read path**: `drm_event` header (8 B; type + length),
  `drm_event_vblank` payload (32 B total; user_data, tv_sec,
  tv_usec, sequence, crtc_id). `DRM_EVENT_VBLANK` (0x01) +
  `_FLIP_COMPLETE` (0x02) type constants. **`native_drm_read_event(fd,
  buf, n)`** wraps `read(2)` (SYS_READ=0). Five inline accessors
  (`drm_event_type`, `_length`, `drm_event_vblank_user_data`,
  `_sequence`, `_crtc_id`) keep call sites readable.

Together these unlock vsync-paced double-buffered present:
flip with EVENT flag set, fd becomes readable, draining one
`drm_event_vblank` per flip lets the present loop know when
the buffer-swap actually hit screen.

### Documented — 2026-04-30 (Phase D logind master blocker)

`programs/native_kms_modeset_smoke.cyr` was run with `sudo`
from the dev session and from a tty. Both returned
`SET_MASTER: rc=-13 (EACCES)` followed by `modeset rc=-11`.
Root cause: modern systemd-logind retains DRM master in the
running compositor's session even after vt-switch + sudo.
Confirmed pre-existing-but-undocumented constraint; saved as
project memory `project_phase_d_master_logind_blocker.md` with
three workarounds for HW testing (vkms, no-compositor session,
stop display-manager). Treated as **deferred to v3.x logind
integration design** (Step 7.7); doesn't block Phase D
primitive development. The mabda smoke walks the entire
pipeline correctly through `AddFB2` — only `SETCRTC` is
gated.

7 new CPU tests, 32 asserts in `tests/tcyr/mabda_v3_phase_d.tcyr`:
master ioctl numbers, page-flip ioctl + struct + flags +
null-safety, event-struct shapes + round-trip accessors, read
null-safety.

### Added — 2026-04-30 (Step 7.4(b) — present primitive + reusable FB alloc)

`NativeKmsFb` struct (32 B) bundles a framebuffer with its
backing BO + both fd handles. `native_kms_alloc_fb(card_fd,
render_fd, w, h, out)` extracts the BO + PRIME + AddFB2
sequence from `native_kms_modeset_first_connected` into a
reusable helper — same step-code error convention as the
modeset driver. `native_kms_release_fb` is the matching
teardown.

The load-bearing primitive: **`native_kms_present(card_fd,
scanout, new_fb_id, sequence_out)`** issues `page_flip` with
the EVENT flag, blocks on `read_event` for the matching
`drm_event_vblank`, validates the type is `FLIP_COMPLETE`,
updates `scanout.fb_id` to the new value, and writes the
kernel's vblank sequence to `*sequence_out` (if non-null).
Step codes -1 invalid args, -2 short read, -3 wrong event
type, plus propagated kernel errnos.

Designed for the simplest single-flip + blocking-read shape.
A real present loop would either (a) use a non-blocking read
with poll/epoll, or (b) batch multiple events; v3.0 keeps
this simple and consumers needing more sophisticated handling
can call `native_kms_page_flip` + `native_drm_read_event`
directly.

The double-buffered render pattern becomes:

```
alloc_fb(w, h, &fb_b)
fill fb_b.mapped_addr with frame N
present(scanout, fb_b.fb_id, &seq)
fill scanout.fb_id (now back-buffer) with frame N+1
present(scanout, scanout_old_fb_a.fb_id, &seq)
... repeat
```

No HW exercise yet — same logind master gate as 7.2(d) / 7.4.

4 new CPU tests, 19 asserts in
`tests/tcyr/mabda_v3_phase_d.tcyr`: FB struct field offsets,
alloc + release null-safety, present null-safety covering
fd / scanout / new_fb / no-crtc.

### Added — 2026-04-30 (Step 7.5 — Backend interface surface slot layout)

Code-only extension to `src/backend.cyr`, mirroring the 5.4 /
6.8(a) pattern: declare slot offsets + bump struct size +
expose range markers, defer the implementation wrappers to the
following step.

- **4 new slot offsets**: `BACKEND_SLOT_SURFACE_CONFIGURE`
  (176), `_ACQUIRE` (184), `_PRESENT` (192), `_RELEASE` (200).
- **`BACKEND_SIZE`** bumped 176 → 208.
- **`BACKEND_SURFACE_SLOTS_BEGIN/END`** = 176 / 208 range markers.
- **Slot signatures documented inline** in the source:
  - `surface_configure(ctx, w, h) → surface_ptr` — sets up the
    surface (wgpu: `wgpu_surface_configure`; native: opens
    card+render fds + runs full modeset + allocs 2 FBs).
  - `surface_acquire(ctx, surface) → fb_ptr` — returns the
    back-buffer the consumer renders into (wgpu: texture view;
    native: the `NativeKmsFb` not currently scanning).
  - `surface_present(ctx, surface) → 0|err` — submits the
    back-buffer for display + swaps front/back.
  - `surface_release(ctx, surface) → 0` — backend-owned
    cleanup. Consumer-owned window/fd lifecycle stays the
    consumer's call (master-fd release in particular needs
    7.7's design to settle).
- **`backend_is_complete` defers** the v3 surface range walk
  until 7.6 lands the real wrappers — same pattern as 6.8(a).
  Adding the range walk now would falsely report all backends
  incomplete.

10 new layout asserts in `tests/tcyr/mabda_v3.tcyr` cover every
new constant (4 slot offsets + 2 range markers + total size +
3 sanity arithmetic checks).

The proposal-doc revision (`docs/proposals/v3-backend-interface.md`)
is *intentionally* deferred — the load-bearing architectural
question (TTY-only model vs logind-aware compositor delegation)
is part of the 7.7 public-API design and writing the proposal
now would lock in choices that 7.7 will need to revisit.

### Added — 2026-04-30 (Step 7.6 — surface slot stubs, both backends)

Both `backend_wgpu_new` and `backend_native_new` now install all
25 slots — the v3 surface range (4 slots × 8 = 32 bytes) is
filled with stub fns that return 0 or `GPU_ERR_OTHER`.
`backend_is_complete` extended to walk the v3 range; both
backends pass.

- **`_backend_wgpu_surface_{configure,acquire,present,release}`**
  — stubs in `src/backend_wgpu.cyr`. Documented inline that
  wgpu consumers needing real surface support should use the
  v2 `src/surface.cyr` `surface_state_*` API directly until 7.7
  lands the consumer-side window-handle protocol.
- **`_backend_native_surface_{configure,acquire,present,release}`**
  — stubs in `src/backend_native.cyr`. Documented inline that
  the master-fd-vs-render-fd story (and the logind delegation
  question) settles in 7.7.

The stubs are intentional — both backends have an unresolved
consumer-side protocol question that 7.7 resolves alongside
the public API design. Wiring stubs now keeps the abstraction
layer "structurally complete" (every slot non-null) without
locking in either consumer protocol.

10 new layout asserts in `tests/tcyr/mabda_v3.tcyr`:
- `test_backend_is_complete_detects_missing_slot` extended to
  walk v3 (the "v0+v1+v2 alone is no longer complete" pattern,
  matching the 6.8(b) → 6.8(c) staging).
- `test_backend_wgpu_new_is_complete` + `_native_new_is_complete`
  each check all 4 v3 slots are filled.

### Added — 2026-04-30 (Step 7.7 — Phase D public API + e2e program)

Closes Phase D code-completion. The full chain from window
handle (or DRM master fd) to scanned-out frame goes through one
public API surface, with both backends fully wired.

**GpuContext extension (96 → 112 bytes)** — added two
consumer-stash fields per the v3-surface-api-design proposal:
`wgpu_surface_handle` at +96 (set by
`gpu_surface_configure_wgpu`) and `native_card_fd` at +104
(set by `gpu_surface_configure_native_kiosk`). Accessor pairs
`gpu_ctx_*_handle` / `gpu_ctx_set_*_handle` /
`gpu_ctx_native_card_fd` / `gpu_ctx_set_native_card_fd` exposed
in `src/context.cyr`. Single greppable migration: every
`alloc(96)` site bumped to `alloc(112)` (3 src + 38 test
sites).

**`src/surface_v3.cyr`** — new module. Six public dispatchers:

```
gpu_surface_configure_wgpu(ctx, wgpu_surface, w, h)        → surface_ptr
gpu_surface_configure_native_kiosk(ctx, card_fd, w, h)     → surface_ptr
gpu_surface_configure_native_logind(ctx, w, h)             → 0  (v3.0 stub)

gpu_surface_acquire(ctx, surface)  → fb_ptr
gpu_surface_present(ctx, surface)  → 0|err
gpu_surface_release(ctx, surface)  → 0
```

The three configure entries stash backend-specific resources
(`WGPUSurface` handle / DRM master `card_fd`) on `GpuContext`
via the new accessors, then dispatch through the slot table —
slot signature `(ctx, w, h)` stays stable from 7.5. The three
per-frame ops route directly through the slot table.

**Wgpu wrappers (real impls, replacing 7.6 stubs).** Thin
delegates over the existing v2 `src/surface.cyr`
`surface_state_*` lifecycle. Configure reads `wgpu_surface`
from ctx, calls `surface_state_new` with default RGBA8_UNORM
+ vsync. Acquire unwraps the `Result` returned by
`surface_state_acquire`. Present + release passthrough.

**Native wrappers (real impls).** Introduce a 120-byte
`NativeSurface` struct (`card_fd` + `render_fd` + `state` ptr
+ inline 40-byte scanout + inline 32-byte fb_b + `front_is_b`
flag + dimensions + pitch). Configure runs the full pipeline:
`native_kms_init` → `native_kms_modeset_first_connected` →
`native_kms_alloc_fb` for the second buffer. Acquire returns
the back-buffer pointer (toggle on `front_is_b`). Present
calls `native_kms_present` then toggles. Release tears down
all three (fb_b + scanout + state).

**`programs/native_present_e2e.cyr`** (~190 lines). Runs the
public API end-to-end: opens card_fd, takes DRM master,
configures the surface, then a 120-frame loop fills the
back-buffer with a vertically-scrolling blue-red gradient
(0x00RRGGBB pixels into the BO's `mapped_addr`, pitch-aware).
Verified live on the dev box up through `SET_MASTER` — returns
EACCES because Hyprland holds master, same gate as
`native_kms_modeset_smoke`. Pipeline is structurally correct;
visible flip needs a tty + stopped compositor, OR the
v3.x `samvada` package landing.

**Bump-allocator note.** Stack-local `var ctx[112]` for the
new tests (heap-allocated tests at this point in the file
exhaust the bump allocator). Pattern carries forward — any
new tests in `mabda_v3_phase_d.tcyr` that need a ctx should
use stack-local arrays.

8 new CPU tests, 38 asserts in `tests/tcyr/mabda_v3_phase_d.tcyr`:
extended ctx size pin, both consumer-stash accessor
round-trips, `NativeSurface` field offsets + inline-struct
alignment, null-safety on all 6 public dispatchers, v3.0
logind-stub pin (catches an accidental non-zero return).

### Metrics — 2026-04-30 (post Step 7.7)

- Module count: **35** (was 34; `surface_v3.cyr` is new).
- `tests/tcyr/mabda.tcyr`: 624 assertions (unchanged).
- `tests/tcyr/mabda_v3.tcyr`: 856 assertions (unchanged).
- `tests/tcyr/mabda_v3_phase_d.tcyr`: **335 assertions** (was
  297 at 7.6 close; +38 from 7.7).
- `src/context.cyr`: ~210 lines (was ~190; +20 for the
  `GPU_CONTEXT_SIZE` constant + 4 new accessors + extended
  layout docstring).
- `src/surface_v3.cyr`: 145 lines (new).
- `src/backend_wgpu.cyr`: ~615 lines (was ~590; +25 for real
  surface impls).
- `src/backend_native.cyr`: ~2,870 lines (was ~2,720;
  +150 for `NativeSurface` struct + 4 real surface impls).
- `programs/native_present_e2e.cyr`: ~190 lines (new).
- `dist/mabda.cyr`: regenerated (11417 lines).
- Toolchain pin: `cyrius = "5.7.36"` in `cyrius.cyml`.

### Next — 2026-04-30 (post Step 7.7)

**Phase D code-complete.** Mabda v3.0's Tier 1 in-mabda code
is done end-to-end except for WGSL lowering. Two paths forward,
genuinely independent:

1. **8.1 design spike — WGSL frontend choice.** The v3.0 ship-
   blocker per the punchlist's "Hard truths." Doc-only bite:
   compares WGSL parser vs SPIR-V loader vs Tint integration,
   commits to one in a `docs/proposals/v3-wgsl-frontend-choice.md`.
   Same pattern as 7.7's design spike. Implementation (8.2–8.10)
   then follows over multiple sessions.
2. **Tier 2 — `programs/diagnostics/radv_capture/`.** Headless
   Vulkan capture program (C, separate codebase area). Unblocks
   the Layer-2 byte-diff that 6.5 has been waiting on. Self-
   contained, parallel to 8.x.

Plus the long tail of Tier 4 doc updates (CLAUDE.md still
describes v2.5.0) and Tier 5 release engineering (P(-1) audit,
VERSION bump to 3.0.0, etc.). Those run in any order once
Tier 1 closes.

### Metrics — 2026-04-30 (post Step 7.6)

- Module count: 34 (unchanged).
- `tests/tcyr/mabda.tcyr`: 624 assertions (unchanged).
- `tests/tcyr/mabda_v3.tcyr`: **856 assertions** (was 846 at
  7.5 close; +10 from 7.6 stub-wiring tests).
- `tests/tcyr/mabda_v3_phase_d.tcyr`: 297 assertions (unchanged).
- `src/backend.cyr`: ~170 lines (+5 for v3 range walk in
  `is_complete`).
- `src/backend_wgpu.cyr`: ~590 lines (was ~565; +25 for surface
  stubs + builder wiring).
- `src/backend_native.cyr`: ~2,720 lines (was ~2,690; +30 for
  surface stubs + builder wiring).
- `dist/mabda.cyr`: regenerated (11099 lines).
- Toolchain pin: `cyrius = "5.7.36"` in `cyrius.cyml`.

### Metrics — 2026-04-30 (post Step 7.5)

- Module count: 34 (unchanged).
- `tests/tcyr/mabda.tcyr`: 624 assertions (unchanged).
- `tests/tcyr/mabda_v3.tcyr`: **846 assertions** (was 836 at
  7.2(b) close; +10 from 7.5 layout asserts).
- `tests/tcyr/mabda_v3_phase_d.tcyr`: 297 assertions (unchanged).
- `src/backend.cyr`: ~165 lines (was ~155; +10 lines for the
  v3 slot offsets + range markers + signature docstring).
- `dist/mabda.cyr`: regenerated (11008 lines).
- Toolchain pin: `cyrius = "5.7.36"` in `cyrius.cyml`.

### Metrics — 2026-04-30 (post Step 7.4(b))

- Module count: 34 (unchanged).
- `tests/tcyr/mabda.tcyr`: 624 assertions (unchanged).
- `tests/tcyr/mabda_v3.tcyr`: 836 assertions (unchanged).
- `tests/tcyr/mabda_v3_phase_d.tcyr`: **297 assertions** (was 278
  at 7.4 close; +19 from 7.4(b)).
- `src/backend_native_kms.cyr`: ~1,500 lines (was ~1,330 at
  7.4 close; +170 lines for FB alloc/release + present).
- `dist/mabda.cyr`: regenerated (10964 lines).
- Toolchain pin: `cyrius = "5.7.36"` in `cyrius.cyml`.

### Metrics — 2026-04-30 (post Step 7.4)

- Module count: 34 (unchanged).
- `tests/tcyr/mabda.tcyr`: 624 assertions (unchanged).
- `tests/tcyr/mabda_v3.tcyr`: 836 assertions (unchanged).
- `tests/tcyr/mabda_v3_phase_d.tcyr`: **278 assertions** (was 243
  at 7.2(d); +3 from 7.2(d.1) master ioctls + +32 from 7.4).
- `src/backend_native_kms.cyr`: ~1,330 lines (was ~1,180; +150
  lines for master + page-flip + event-read primitives).
- `programs/native_kms_modeset_smoke.cyr`: ~180 lines (was 150;
  +30 lines for SET_MASTER diagnostics).
- `dist/mabda.cyr`: regenerated (10794 lines).
- Toolchain pin: `cyrius = "5.7.36"` in `cyrius.cyml`.

### Metrics — 2026-04-30 (post Step 7.2(d))

- Module count: 34 (unchanged).
- `tests/tcyr/mabda.tcyr`: 624 assertions (unchanged).
- `tests/tcyr/mabda_v3.tcyr`: 836 assertions (unchanged).
- `tests/tcyr/mabda_v3_phase_d.tcyr`: **243 assertions** (was 221
  at 7.2(c); +22 from 7.2(d)).
- `src/backend_native_kms.cyr`: ~1,180 lines (was ~970 at 7.2(c);
  +210 lines for the e2e driver + scanout struct + helpers).
- `programs/native_kms_modeset_smoke.cyr`: ~150 lines (new).
- `dist/mabda.cyr`: regenerated (10636 lines).
- Toolchain pin: `cyrius = "5.7.36"` in `cyrius.cyml`.

### Next — 2026-04-30 (post Step 7.2(d))

**Phase D scaffolding code-complete (7.1–7.6).** Only 7.7
remains — and it's the architecture-question step. Two
sub-decisions to make:

1. **wgpu consumer protocol.** How does the consumer pass a
   `WGPUSurface` handle into the slot abstraction? Options:
   side-channel `gpu_context_register_surface_wgpu(ctx, handle)`,
   GpuContext layout extension, or a wider slot signature.
2. **native master-fd protocol.** TTY/kiosk model (caller
   opens + holds master) vs logind-aware delegation via dbus
   TakeDevice. The latter is the proper production path but is
   significant work; v3.0 might commit to TTY/kiosk and
   document logind as a v3.x extension.

Once those are decided, 7.7 ships:
- Public `gpu_surface_*` dispatchers in a new `src/surface_v3.cyr`
  (or extension to existing `src/surface.cyr`).
- Real slot wrappers replacing the stubs.
- `programs/native_present_e2e.cyr` — clear-render-present-hold
  smoke that visibly flips the screen (in a setting where
  master is acquirable).

**Phase C render HW-gated items still pending:**

- Run `make test-native-render-e2e` on Cezanne. Failure A → 6.10
  composer splice, Failure B → Layer-2 IB diff, Failure C → audit
  6.5(a) registers.
- Layer-2 byte-diff vs radv (Hyprland or headless capture program).

**WGSL → GFX9 ISA lowering (8.x)** remains the v3.0 ship-blocker.
Worth a sober design spike before the next major bite.

Full handoff (Step 6.5 close-out + 6.6 sequencing):
[`docs/archive/handoff/2026-04-30-session26-render-pm4-composer.md`](docs/archive/handoff/2026-04-30-session26-render-pm4-composer.md).

### Verified — 2026-04-27/28 (B.4 store shader live-verified on Cezanne)

- `programs/native_compute_store.cyr` lands `0xDEADBEEF` in `out[0]`
  from a pure-Cyrius compute dispatch on AMD Cezanne (gfx90c, kernel
  6.18.24-1-lts, MEC fw `0x1e2`). Submit-to-syncobj signal is **0 ms**
  (not the 10 s TDR shape). The post-dispatch `0xC0FFEE12` `WRITE_DATA`
  marker confirms the CP returned cleanly from `DISPATCH_DIRECT`. The
  cl_probe canary stays green afterward. **All three B.4 calibration
  gates from the Session 24 handoff are now met**, reversing the
  Session 9 retraction.
- The Session 25b investigation found six independent bugs that had to
  be fixed for the Cyrius native compute path to match the working
  C spike byte for byte. Full diff in
  `docs/handoff/2026-04-28-session25-b4-verified.md`. Summary:
  - `src/backend_native.cyr::native_pm4_nop` — count_minus_1 off-by-one;
    `pad_dwords` was passed directly to `native_pm4_pkt3_header` (which
    subtracts 1 internally), so the on-wire header claimed one extra
    body dword. CP read past the IB end and either hung or processed
    garbage. Fix: pass `pad_dwords - 1`. Same convention bug class as
    the `feedback_pm4_count_minus_1_naming` memory.
  - `programs/native_compute_store.cyr` — `PGM_LO/HI` encoding. GFX9
    reconstructs `addr = (PGM_HI << 40) | (PGM_LO << 8)`, so PGM_LO
    must carry bits `[39:8]` (use `(va >> 8) & 0xFFFFFFFF`), not bits
    `[31:0]` (`va & 0xFFFFFFFF`). The old encoding produced
    `addr = 0x0000800000000000` for `shader_va = 0xFFFF800100000000` —
    wrong VA, wave fails launch, queue TDRs. Same class as the
    `feedback_cyrius_signed_div_high_va` memory; converted remaining
    `va / 2^N` patterns to `>> N` shifts.
  - `programs/native_compute_store.cyr` — stub VA moved from
    `0x200000` (user-low) to `0xFFFF800100004000` (canonical-high).
    Session 25b's post-dispatch marker test showed user-low writes
    from the compute queue silently fail. USER_DATA_2/3 now encodes
    the canonical-high stub VA as a 64-bit pointer split low/high.
  - `programs/native_compute_store.cyr` — `TA_CS_BC_BASE_ADDR = 0`.
    The Session 16 hypothesis that `BC_BASE` had to point at
    `shader_va` (or Mesa's magic `0x01004400 / 0x80`) is falsified
    by Session 25b's clean A/B: the only difference between the
    failing 25 run and the passing 25b run is `BC_BASE = magic` vs
    `BC_BASE = 0`.
  - `src/backend_native.cyr` — added `native_cs_submit_4chunk` with
    explicit `AMDGPU_CHUNK_ID_FENCE` (offset 32) plus
    `IB flags = 0x08` (`AMDGPU_IB_FLAG_TC_WB_NOT_INVALIDATE`).
    Replaces the 3-chunk path that submitted cleanly but never
    queued the IB to MEC (Session 9 false-positive shape).
  - `programs/native_compute_store.cyr` — inline BO list with
    `operation = list_handle = 0xFFFFFFFF` sentinels (Mesa rusticl
    inline-residency path); replaces `BO_LIST_OP_CREATE`. All BOs
    given full `R | W | X` page perms during bring-up — flagged for
    re-tightening once a regression test catches the narrowing
    failure mode.
- Falsified hypotheses (cleared from the live tracking list):
  - `BC_BASE = shader_va` is load-bearing (Session 16).
  - `BC_BASE = 0x01004400 / 0x80` (Mesa magic VA) is load-bearing.
  - Compute queues accept both VA halves (user-low + canonical-high).
- What B.4 closing does **not** include: a `Backend.compute_dispatch`
  abstraction, multi-dispatch submits, profiler integration, or the
  other three integration shapes (`phase0`, `render_e2e`,
  `render_graph_e2e`). These are still required by the v3.0 exit
  criteria. Backend abstraction (ADR 006) is the natural next step.

### Fixed — 2026-04-22/23 (B.3.d PM4 encoder bugs)

- `src/backend_native.cyr::native_pm4_acquire_mem_full_invalidate` —
  count argument `7 → 6`. The PKT3 header's word-count formula is
  `(count - 1) & 0x3FFF`, and ACQUIRE_MEM on GFX9 has 6 data dwords
  (coher_cntl, size_lo, size_hi, base_lo, base_hi, poll_interval).
  Passing `count=7` made the header claim 7 payload dwords; the CP
  consumed the following `SET_SH_REG` header as stray data, then
  mis-parsed every subsequent packet in the IB. Resulting
  `gfx_v9_0_bad_op_irq` + MODE2 reset looked like different failures
  across Sessions 1–6 but was one-and-the-same desync. Mesa's
  `AMD_DEBUG=ib` dump shows `0xC0055802`; we now match byte-exact.
- `src/backend_native.cyr::native_pm4_dispatch_direct` — predicate
  argument `0 → 2`. The low byte of IT_DISPATCH_DIRECT's PKT3 header
  is `shader_type` (0 = graphics, 2 = compute), not a predicate bit.
  Header now emits `0xC0031502`, matching Mesa.
- `src/backend_native.cyr` — added `native_pm4_set_uconfig_reg_pair`
  helper for paired register writes (TA_CS_BC_BASE_ADDR + _HI).
- `programs/native_compute_spike.cyr` — rewrote PM4 emission to
  mirror Mesa rusticl's exact preamble order (PGM_HI →
  STATIC_THREAD_MGMT × 2 → UCONFIG preamble → PGM_LO → RSRC1/2 →
  TMPRING_SIZE → USER_DATA_2/3 → USER_DATA_0 → ACQUIRE_MEM →
  RESOURCE_LIMITS → NUM_THREAD → DISPATCH_DIRECT). Register values
  aligned: `RESOURCE_LIMITS = 0x140` (was `0` — zero waves = silent
  stall), `TMPRING_SIZE = 0x100` (was unset), `STATIC_THREAD_MGMT_SE1
  /SE2/SE3 = 0` (Cezanne has 1 SE; writing 0xFFFFFFFF to absent-SE
  mask registers is meaningless and diverges from Mesa).

### Retracted — 2026-04-23 (Session 9): Phase B.3.d was a TDR false positive

- **B.3.d is NOT closed.** The "dispatch completed (sync-obj signaled),
  RC=0, dmesg silent" signature does not prove the CP ran our IB — it
  only proves the kernel's Timeout Detection & Recovery (TDR) path
  signalled our fence. Session 9 investigation added a CP-side
  WRITE_DATA packet to the spike's PM4 stream targeting the stub BO's
  VA. Post-submit CPU readback of the stub BO's first word returned
  `0x00000000` (unchanged from creation's memset), not `0xCAFEBABE`
  (the value WRITE_DATA would have written if the IB actually ran).
- **Timing proof:** empty/NOP-only IB runs take exactly ~10 seconds —
  AMDGPU's default TDR timeout — and return "success." Mesa's
  `cl_probe` on the same hardware runs in ~77 milliseconds with
  correct readback, confirming the GPU is healthy and Mesa's
  submission path works.
- **Location of actual blocker:** somewhere between "AMDGPU_CS ioctl
  returns 0" and "CP executes our PM4." Candidates ranked (see Session
  9 handoff): ring index / ip_instance, BO_HANDLES chunk vs BO_LIST
  ioctl, CS/IB flags, context priority, accumulated TDR state.
- **What stays valid:** Session 7 PM4 encoder fixes (ACQUIRE_MEM
  count, DISPATCH_DIRECT shader_type) are real bugs that *would*
  wedge the CP if submissions ever reached it. The store shader
  bytes and byte-exact tests are correct. Only the "verified live"
  claim is retracted.
- **Full Session 9 handoff:**
  `docs/handoff/2026-04-23-session9-tdr-false-positive.md`.

### Added — testing

- `tests/tcyr/mabda.tcyr::test_native_pm4_acquire_mem_layout` — byte-
  exact header + payload assertion against the Mesa IB dump.
- Updated `test_native_pm4_dispatch_direct_layout` and the PM4
  composability test for the new `shader_type` byte.
- Test count 602 → 610 (8 new assertions). All green under 5.6.13.

### Methodology note

The actually-valuable lesson: any direct-PM4 code should diff header
bytes byte-exactly against `AMD_DEBUG=ib` output *before* being run
live. Six sessions of theorizing about VMID/scratch/VA aperture were
all downstream of a one-bit count-field bug that a five-minute diff
would have caught. Captured as `feedback_pm4_verify_against_mesa_ib`
in auto-memory and as a vidya field note.

### Prepared — 2026-04-23 (B.4 store shader — built, not live-verified)

- `src/backend_native.cyr::native_gfx9_shader_store_deadbeef` —
  Session 6 diagnostic stub replaced with the real 6-instruction
  store kernel (v_mov_b32 v0,s0; v_mov_b32 v1,s1; v_mov_b32 v2,
  literal; global_store_dword v[0:1],v2,off glc slc; s_waitcnt
  vmcnt(0) lgkmcnt(0); s_endpgm) + 16-dword NOP prefetch padding.
  Bytes are byte-exact output of `clang -target amdgcn--amdhsa
  -mcpu=gfx90c`. Function grew from 84 → 96 bytes.
- `programs/native_compute_store.cyr` — full rewrite. PM4 preamble
  is byte-identical to `programs/native_compute_spike.cyr` (the
  Session 8 verified-working baseline) except for three store-
  specific deltas: USER_DATA_0/1 carry the real output VA (spike
  used Mesa's scratch-V# stub there); USER_DATA_2/3 kept at the
  spike values (shader ignores s2/s3); BO list has 4 entries (shader
  + stub + output + IB). All VAs canonical-high.
- `tests/tcyr/mabda.tcyr::test_native_gfx9_shader_store_deadbeef_writes_bytes` —
  new byte-exact assertion covering every dword of the store shader
  + the NOP padding. Test count 610 → 621.
- `build/native_compute_store` built under released 5.6.13. **Session
  9 update: cannot be meaningfully verified until the CS-submission
  blocker documented in the Session 9 handoff is fixed.** All iteration
  attempts on the store program (tried both USER_SGPR=2 and =4;
  canonical-high and low output VA; hardcoded-VA shader variant
  bypassing USER_DATA) failed the same way because the CP never
  actually executes our IB.

### Changed — toolchain

- `cyrius.cyml` pin `5.5.20 → 5.6.13`. The active toolchain on the
  dev box was already running 5.6.x; the manifest was lagging. Pin
  now matches the released 5.6 line (5.6.14 is in-dev, not shipped).
- `dist/mabda.cyr` regenerated — picked up +274/-6 lines of latent
  drift from v3 Phase A work (`src/render_graph.cyr` transient
  aliasing planner, commit `211a47b`) that had never been re-
  bundled. Not related to the pin bump; caught as a side-effect of
  the bump-prompted regen.

### Security — 2026-04-30 (P(-1) v3 audit + ship-blocker fixes)

P(-1) security audit pass against the v3 delta — the new dual-backend
abstraction (`backend.cyr`, `backend_wgpu.cyr`, `backend_native.cyr`,
`backend_native_kms.cyr`), the public surface API (`surface_v3.cyr`),
and the `GpuContext` 96 → 112-byte growth in `context.cyr`. Audit at
`docs/audit/2026-04-30-audit.md` — 15 findings (0 CRITICAL, 2 HIGH,
7 MEDIUM, 6 LOW). The 5 ship-blockers landed this session; the 10
deferred items file as v3.x backlog with the dispositions documented
in the audit.

**Ship-blocker fixes** (all in tree, all covered by re-verify of
1828 CPU asserts across the three test files):

- **HIGH-1 — `_backend_native_surface_configure` must honour
  consumer width/height.** The native slot was reading the EDID
  preferred mode and silently substituting it for the
  consumer-supplied dims. Fixed in `src/backend_native.cyr:2680-2697`
  to reject loudly (return 0 + tear down state) when consumer dims
  don't match the picked mode. Cross-backend identity preserved.
  Migration guide (`docs/guides/native-migration.md`) documents
  the constraint + the `native_kms_summary` discovery path.
- **HIGH-2 — `gpu_surface_configure_native_logind` master fd leak.**
  Every failure path between `samvada_session_take_device` and the
  slot dispatch leaked the delegated DRM master fd (kernel held
  master until process exit; consumer's "try logind, fall back to
  kiosk" loop accumulated leaks). Fixed in `src/surface_v3.cyr` to
  call `samvada_session_release_device` + `sys_close` + scrub the
  ctx stash on every error path.
- **MED-1 — native `surface_present` return code shape.** The
  native slot was passing through negative kernel errnos where the
  slot ABI declares positive `GPU_ERR_*`. Fixed in
  `src/backend_native.cyr:2738-2746` to route through
  `_native_neg_rc_to_gpu_err` for kernel rcs and map the mabda-
  internal sentinels (`-2`, `-3`) to `GPU_ERR_SURFACE_LOST`.
  Consumer error-handling now matches the wgpu side.
- **MED-3 — `native_rt_create_2d_rgba8` must reject odd dims.**
  `native_pm4_build_render_pass_target`'s viewport math uses
  integer `rt_width / 2`; odd dims silently lost the half-pixel
  and miscalibrated the viewport. Fixed in
  `src/backend_native.cyr:2997-3008` to reject odd width / height
  + non-positive at the allocator boundary, before any ioctl.
  9 new asserts in `tests/tcyr/mabda_v3_phase_d.tcyr` pin the
  rejection contract.
- **MED-6 — `native_kms_present` event-drain loop.** The single-
  read `native_kms_read_event` returned `-3` when the kernel
  queued multiple events per flip (`DRM_EVENT_VBLANK` +
  `DRM_EVENT_FLIP_COMPLETE` is the modal case). Fixed in
  `src/backend_native_kms.cyr:1577-1612` to drain events
  iteratively (walk every event in each read using the header
  `length` field) until `FLIP_COMPLETE` lands; cap at 16 reads
  to prevent pathological event-spew from spinning the present
  loop. The 120-frame `native_present_e2e` may have run by luck
  on the dev box; this fix removes the dependence.
- **LOW-6 (bundled)** — `gpu_surface_release` now zeros the ctx
  stash (`+96` `wgpu_surface_handle`, `+104` `native_card_fd`)
  after the slot's release. Prevents stale-stash reads on a
  subsequent configure that fails before stashing.

**Deferred to v3.x** (audit-tracked, non-blocking): MED-2 (overflow
guards on caller-supplied dims), MED-4 (TOCTOU clamping on
two-pass DRM discovery), MED-5 (`set_master` `-EINVAL` ambiguity),
MED-7 / LOW-5 (bump-allocator leaks in long-running consumers),
LOW-1 / LOW-2 (defense-in-depth nits), LOW-3 (native `gpu_buffer_*`
slot stubs), LOW-4 (`vc` / `ic` ignored in native render).

### Added — 2026-04-30 (verify, audit, then docs wrap-up)

- **`programs/diagnostics/radv_capture/`** — Phase 1 minimum-viable
  Vulkan headless compute that mirrors mabda's
  `native_pm4_build_compute_store_deadbeef` shape. Builds against
  vulkan-headers + `glslangValidator`, dispatches a single-thread
  compute via Mesa RADV, verifies readback returns `0xDEADBEEF`.
  `make dump` runs with `RADV_DEBUG=ibs` to emit the IB byte stream
  for byte-diff against mabda's PM4 composer. Phase 2 (the actual
  diff reduction tooling) is a v3.x backlog bite. Verified end-to-
  end on the dev box (RADV RENOIR / Cezanne).
- **`docs/guides/native-migration.md`** — 1-pager for consumers
  flipping from `BACKEND_KIND_WGPU` to `BACKEND_KIND_AMD`. Covers
  backend selection, byte-polymorphic shader bundles, the v3
  surface API, samvada wiring for the logind path, dimension
  constraints from the audit (HIGH-1 + MED-3), known v3.0
  limitations + their v3.x dispositions, and the consumer-side
  test matrix.

### Changed — 2026-04-30 (toolchain + housekeeping)

- 6 `src/*.cyr` files re-flowed through `cyrius fmt`
  (`backend_native_kms.cyr`, `backend_wgpu.cyr`, `buffer.cyr`,
  `compute.cyr`, `context.cyr`, `texture.cyr`) — continuation-line
  indent normalization, no semantic changes. `dist/mabda.cyr`
  regenerated to pick up the re-flow.
- `src/backend_native.cyr` (137 KiB) NOT re-flowed. `cyrius fmt`
  silently truncates files >128 KiB (same buffer-cap bug as
  cyrlint). Splitting `backend_native.cyr` into smaller modules to
  unblock the fmt gate is a v3.x bite. Documented in the
  `feedback_cyrlint_128k_buffer_cap` memory note.

## [2.5.0] — 2026-04-21

**First feature release post-v1.0-parity. Adds a DAG-style render
graph on top of the now-stable compute + render-pass + copy
primitives.** Consumers describe a frame as nodes + transient
resources; the graph topo-sorts and executes every node into a
single command encoder with one queue submit. Additive only — no
existing public API changed. Designed to survive the v3.0 backend
swap unchanged.

### Added
- **`src/render_graph.cyr`** — new module. Public API:
  - `rg_new()` / `rg_release(g)` — graph lifetime.
  - `rg_label(g, cstr)` / `rg_aliasing(g, on)` — attributes.
  - `rg_add_compute(g, pipeline, bg, dims_xyz, label)` → node_id.
  - `rg_add_render(g, pass_builder, pipeline, draw_verts, label)` → node_id.
    `pipeline = 0` + `draw_verts = 0` ⇒ clear-only pass.
  - `rg_add_copy_buf_buf(g, src, src_off, dst, dst_off, size)` → node_id.
  - `rg_add_copy_tex_buf(g, args72)` → node_id. `args72` is a pointer
    to a 72-byte WgpuCopyTexToBufArgs — same layout as the v2.4.3
    render-pass FFI shim.
  - `rg_add_transient_buffer(g, size, usage, label)` → res_id.
  - `rg_add_transient_texture(g, w, h, format, usage, label)` → res_id.
  - `rg_node_reads(g, node_id, res_id)` / `rg_node_writes(...)` — drive
    the Kahn toposort and (future) aliasing analysis.
  - `rg_build(g, device)` — validate dependency graph + allocate
    transient GPU resources. Returns 0 on success, 1 on cycle.
  - `rg_execute(g, device, queue)` — one encoder, one submit. Returns
    0 on success, 1 on unbuilt-graph / null device or queue / encoder
    failure.
- **`programs/render_graph_e2e.cyr`** — 3-node integration test
  (compute doubler → render clear-to-red → copy_texture_to_buffer).
  Verifies compute output matches `[2, 4, 6, ... 16]` and readback
  pixel(0,0) = `(0xFF, 0x00, 0x00, 0xFF)` exact. All 5 assertions
  pass first try on RADV / Mesa 26.0.
- **`make test-render-graph-e2e`** Makefile target. Added to the
  aggregate `test-gpu` gate.
- **`docs/guides/render-graph.md`** — authoring guide with the three-
  node example, node-kind table, reads/writes semantics, execution
  contract, when-NOT-to-use section, and out-of-scope list.
- **44 new CPU regression assertions** (343 → 387) in
  `tests/tcyr/mabda.tcyr`. Cover graph construction, transient
  recording, reads/writes guards, build idempotence, linear-chain
  and diamond topological sort, null-handle short-circuits, and the
  aliasing flag round-trip.

### Scope

- **Linear DAG only.** Cycles return error from `rg_build`. Out-of-order
  insertion: toposort respects writer→reader edges only in insertion
  direction, which effectively validates the user supplied a correct
  linear ordering. Full multi-version read/write tracking (programmatic
  consumers that build graphs out of execution order) is v2.5.1+ work.
- **No automatic barrier insertion.** wgpu-native handles layout
  transitions and memory barriers. v3.0's native backend revisits this.
- **Aliasing pass scaffolded but OFF by default.** `rg_aliasing(g, 1)`
  flips a flag the current build path does not yet consume — every
  transient gets its own allocation. Alias-pass implementation lands
  when a consumer asks for memory-tight frames.
- **Single-queue only.** Cross-queue coordination moves to v3.1 with
  multi-queue support.

### Metrics
- **Modules**: 30 (was 29 — +`render_graph.cyr`).
- **Source lines**: ~4,500 (+~350 render_graph).
- **Tests**: 387 assertions (was 343 — +44 render graph).
- **Programs**: 5 (was 4 — +`render_graph_e2e.cyr`).
- **FFI slots**: 65 (unchanged; render_graph dispatches through
  existing slots — render pass FFI from v2.4.3, compute FFI from
  v2.0, copy from v2.0).
- **Dist bundle**: `dist/mabda.cyr` regenerated.
- **GPU integration**: phase0 10/10, compute_e2e 7/7, render_e2e 8/8,
  render_graph_e2e 5/5, bench-gpu 13/13 all pass.

### Next
- v2.5.1+ — full out-of-order toposort, aliasing pass, per-pass
  debug labels in the command encoder (nested `debug_push` wrap
  around each node).
- v3.0 — pure Cyrius GPU backend. The render graph's public surface
  does not change; only the dispatch primitives it calls get
  replaced.

---

## [2.4.5] — 2026-04-21

**Cache hot-path unblock via cyrius v5.5.20's u64-keyed hashmap.**
mabda's cache modules now call `map_u64_*` directly, retiring the
per-lookup `_hash_to_heap_key` allocation documented in the v2.4.4
benchmark report. `bind_group_cache_hit` drops **13× (210 ns → 16 ns)
and reaches Rust v1 parity**; `shader_cache_hit` drops 2.8× (553 ns →
195 ns).

### Changed
- **Toolchain pin** `cyrius = "5.5.11" → "5.5.20"` in `cyrius.cyml`.
  Picks up the `map_u64_*` API in `lib/hashmap.cyr` (see cyrius
  v5.5.20 CHANGELOG — SplitMix64-hashed, 16 B slot layout, zero alloc
  on get/has/set-of-existing-key).
- **`src/shader_cache.cyr`** — `shader_cache_new` / `_get` / `_set` /
  `_get_or_compile` now back on `map_u64_*`. The FNV-1a hash
  (`_shader_hash`) output goes straight into the map as the u64 key;
  no more decimal-string conversion.
- **`src/pipeline_cache.cyr`**, **`src/bind_group_cache.cyr`**,
  **`src/texture.cyr`** (texture_cache helpers) — same migration.
  Callers pass raw u64 hash keys.
- **`programs/benchmarks.cyr`** — `shader_cache_hit` and
  `bind_group_cache_hit` iteration caps relaxed (10 × 1000 → 100 ×
  10 000); the arena-exhaustion risk that forced the cap in v2.4.4
  is gone with the new zero-alloc hit path.

### Removed
- **`src/cache_key.cyr`** deleted. The `_hash_to_heap_key` helper
  (decimal-string conversion for cstr-keyed hashmap keys) is no
  longer needed. `src/lib.cyr` and `cyrius.cyml`'s `[lib] modules`
  list updated to drop the include. Three `programs/*.cyr` that
  selectively included `src/cache_key.cyr` also dropped the line.

### Unblocked
- Cache-hit cost is no longer a gating item for v2.5.0 render graph.
  Graph-node lookups (compute + render + copy + transient) all land
  in the cache modules touched here; the new 16-ns floor means cache
  overhead stays well below the render-pass ~5 µs setup cost.

### Metrics
- **Benchmarks**: 20 (unchanged). New v2.4.5 rows in
  `bench-history.csv` at commit `6899eac`.
- **Tests**: 343 assertions (unchanged).
- **Source lines**: ~4,150 (−26 net — cache_key.cyr deletion
  outweighed the cache modules getting slightly leaner).
- **Dist bundle**: `dist/mabda.cyr` regenerated.
- **GPU integration**: phase0 10/10, compute_e2e 7/7, render_e2e 8/8,
  bench-gpu 13/13 all pass on RADV / Mesa 26.0.

### Next
- v2.5.0 — render graph (DAG pass orchestration). Foundation now
  has a zero-alloc cache-lookup floor, so graph-node dedup is cheap.

---

## [2.4.4] — 2026-04-21

**Benchmark parity with Rust v1.0 — full 20-benchmark suite.** Ports
the 13 GPU-backed Rust benchmarks that v2.1's CPU harness deferred.
Exercising them on real hardware surfaced two more latent FFI stubs
that shipped through v2.4.3 (both carried TODO comments — neither
ever ran against wgpu-native). v2.4.4 fixes those, lands the full
benchmark harness, and records a side-by-side comparison to Rust v1
in `docs/benchmarks-rust-v-cyrius.md`.

See the doc for per-benchmark numbers; headline: **Cyrius is faster
than Rust v1 on 7 of 13 GPU benchmarks**, within 2× on 4 more, and
notably slower only on the two cache-hit benches (which route through
a per-lookup heap alloc — tracked for a u64-keyed-hashmap fix in the
cyrius stdlib for v2.5+).

### Added
- **`programs/benchmarks.cyr`** — 13 GPU-backed benchmarks matching
  the Rust v1 set: `create_storage_buffer_4k`,
  `create_uniform_buffer_64`, `uniform_buffer_write`,
  `shader_cache_hit`, `shader_cache_miss`, `bind_group_cache_hit`,
  `texture_1x1_solid`, `texture_256x256_rgba`, `depth_texture_1080p`,
  `render_target_1080p`, `render_target_msaa4_1080p`,
  `render_pipeline_build`, `compute_dispatch_1024`. Uses
  `lib/bench.cyr` for timing, caps iteration counts per-bench so the
  alloc arena isn't exhausted by cache benchmarks. Prints both
  human-readable lines and `CSV:name,ns` rows that pipe straight into
  `bench-history.csv`.
- **`make bench-gpu`** — Makefile target linking `programs/benchmarks.cyr`
  with `deps/wgpu_main.c` (same pattern as `test-phase0` / `test-compute-e2e` /
  `test-render-e2e`). Output to stdout; pipe through `grep '^CSV:'`
  for machine-readable rows.
- **`_csv_row` helper** in `tests/bcyr/mabda.bcyr` — CPU harness now
  also emits `CSV:` lines so CPU + GPU rows share one capture path.
- **Expanded `docs/benchmarks-rust-v-cyrius.md`** with the full
  Cyrius-vs-Rust comparison table for all 20 benchmarks, plus notes
  on each outlier (sub-ns Rust optimisation-out, `capabilities_report`
  workload mismatch, `texture_256x256_rgba` Rust-side wait artifact,
  cache-hit alloc pattern, `profiler_frame_cycle` vec_push cost).
- **Fresh `bench-history.csv` entries** for all 20 benchmarks at
  commit `6899eac`, timestamp `2026-04-21T04:25:00Z`.

### Fixed
- **`src/depth.cyr` — `depth_texture_new` was a latent stub.** The
  function called `wgpu_device_create_buffer` (wrong API — should be
  `create_texture`) with a hand-rolled 80-byte descriptor whose field
  offsets were off by 4 (`size` at +40 vs the correct +36). The
  returned `DepthTexture` struct stored a zero texture handle and was
  never actually usable on the GPU — the bug slept behind a `TODO`
  comment through every release up to v2.4.3. Rewritten to use the
  shared `wgpu_texture_descriptor` builder (which has correct v29
  offsets) and `wgpu_device_create_texture` (slot 45), plus a default
  2D view for use as a render-pass depth attachment.
- **`src/render_target.cyr` — `rtb_build` was a stub** that stored
  width/height/format metadata but never created any GPU textures
  (another `TODO`). Rewritten to create the main render-target
  texture (with `RENDER_ATTACHMENT | TEXTURE_BINDING | COPY_SRC`
  usage), an optional N-sample MSAA texture when `sample_count > 1`
  (patching the descriptor's `sampleCount @ +56` in place because
  `wgpu_texture_descriptor` hard-codes 1), and an optional depth
  attachment via `depth_texture_new`.
- Both functions had ADR 005 `@public` markers; consumers depending on
  `rtb_build` or `depth_texture_new` would have been relying on a
  function that silently returned a half-populated struct. Neither
  fix changes the public API signature.

### Metrics
- **Benchmarks**: 20 total (7 CPU + 13 GPU) — was 7 (CPU only).
- **Tests**: 343 assertions (unchanged from v2.4.3).
- **GPU integration**: phase0 10/10, compute_e2e 7/7, render_e2e 8/8,
  bench-gpu 13/13 all pass on RADV / Mesa 26.0.
- **Dist bundle**: `dist/mabda.cyr` regenerated.

### Next
- v2.5.0 — render graph (DAG pass orchestration). Foundation now
  covers the full v1.0 surface area on real hardware.

---

## [2.4.3] — 2026-04-20

**Render-pass FFI + render E2E — v1.0 checklist closed.** Adds the
wgpu render-pass execution surface v2.4.0 deferred and v2.4.2's
FFI validation made safe to build on. A 6-step offscreen render
pass (create RGBA8 target → build pass with CLEAR color → open pass
via the new FFI → end pass → copy texture → map + verify pixel)
runs clean on RADV / Mesa 26.0 / kernel 6.18, with pixel(0,0)
matching the clear color byte-exact.

### Added
- **7 new wgpu FFI slots (58-64)** in `deps/wgpu_main.c` and
  `src/wgpu_ffi.cyr`:
  - 58: `wgpu_shim_command_encoder_begin_render_pass` (struct-packed
    shim — descriptor contains struct-by-value fields, fits the
    `feedback_fncall6_wgpu` pattern)
  - 59: `wgpuRenderPassEncoderSetPipeline` (direct, 2 args)
  - 60: `wgpuRenderPassEncoderSetBindGroup` (direct, 5 args)
  - 61: `wgpuRenderPassEncoderDraw` (direct, 5 args)
  - 62: `wgpuRenderPassEncoderEnd` (direct, 1 arg)
  - 63: `wgpuRenderPassEncoderRelease` (direct, 1 arg)
  - 64: `wgpu_shim_command_encoder_copy_texture_to_buffer`
    (struct-packed shim — both src/dst are nested v29 structs)
- **2 new struct-packing C shims** with field-by-field unpack in C:
  - `WgpuBeginPassArgs` (40 bytes): packed render-pass descriptor
    without the struct-by-value overhead.
  - `WgpuCopyTexToBufArgs` (72 bytes): flat src/dst/copy-size
    layout, C unpacks into `WGPUTexelCopyTextureInfo` /
    `WGPUTexelCopyBufferInfo` / `WGPUExtent3D`.
- **`rpb_pass_begin(encoder, builder)`** in `src/render_pass.cyr` —
  dispatcher method that allocates a `WgpuBeginPassArgs` from the
  builder and calls slot 58. Short-circuits on null encoder or
  empty color-attachment list (wgpu validates those and wouldn't
  appreciate the round-trip).
- **`texture_create_render_target_rgba8(device, w, h, label)`** in
  `src/texture.cyr` — RGBA8_UNORM target with
  `RENDER_ATTACHMENT | COPY_SRC | COPY_DST` usage so it can be
  drawn into, read back, and initialised. Same validation envelope
  as `texture_create_rgba8` (rejects invalid dims).
- **`programs/render_e2e.cyr`** — the end-to-end integration test
  itself. 256×256 render target, clear to `(1.0, 0.0, 0.0, 1.0)`,
  copy back, verify pixel(0,0) is `0xFF, 0x00, 0x00, 0xFF` exact
  (RGBA8_UNORM round-trips integer-valued f64s losslessly).
- **16 new CPU regression assertions** (327 → 343) under a new
  `v2.4.3 — render-pass FFI regressions` section in
  `tests/tcyr/mabda.tcyr`:
  - `test_audit_color_attachment_size_72` — guards the
    `COLOR_ATTACHMENT_SIZE = 72` constant against drift.
  - `test_audit_rpb_pass_color_offsets` (8 assertions) — every
    field `rpb_pass_color` writes lands at its v29 offset, so the
    packed array can be passed to wgpu without repacking.
  - `test_audit_rpb_pass_begin_null_encoder` — null encoder
    short-circuits before calling the shim.
  - `test_audit_rpb_pass_begin_empty_short_circuits` — empty color
    attachment list short-circuits.
  - `test_audit_render_target_rgba8_rejects_invalid` (3 assertions)
    — same input-validation envelope as `texture_create_rgba8`.

### Fixed
- **`src/render_pass.cyr` — color attachment layout.** The
  ColorAttachment struct was documented as 56 bytes (with
  `COLOR_ATTACHMENT_SIZE = 64` — internally inconsistent) and laid
  out against a pre-v29 `WGPURenderPassColorAttachment` that
  didn't have `nextInChain`. v29's struct is 72 bytes with
  `nextInChain @ +0 / view @ +8 / depthSlice @ +16 + pad /
  resolveTarget @ +24 / loadOp @ +32 / storeOp @ +36 /
  clearValue @ +40`. `rpb_pass_color` / `rpb_pass_color_msaa` now
  write to the correct offsets and `COLOR_ATTACHMENT_SIZE = 72`,
  so the packed array flows straight to wgpu-native.
  Latent bug — render E2E had never run before this release.

### Metrics
- **Modules**: 29 (unchanged)
- **FFI slots**: 65 (was 58 — +7 render pass)
- **Source lines**: ~4,170 (+~70 across render_pass, texture, ffi,
  wgpu_main.c, render_e2e program)
- **Tests**: 343 assertions (was 327 — +16 v2.4.3 regressions)
- **GPU integration**: `make test-phase0` 10/10,
  `make test-compute-e2e` 7/7,
  **`make test-render-e2e` 8/8** — all pass on RADV / Mesa 26.0.
- **Dist bundle**: `dist/mabda.cyr` regenerated
- **v1.0 checklist**: ✅ closed. Every v1.0 criterion mabda can
  cover (non-consumer-side) is now runtime-validated.

### Next
- v2.5.0 — render graph (DAG pass orchestration). Builds on the
  now-stable render_pass + render_pipeline + compute primitives.
  No public API churn expected.

---

## [2.4.2] — 2026-04-20

**GPU runtime validation release.** mabda v2.4.1 shipped with latent
FFI bugs that CPU-only tests couldn't catch — `compute_e2e` and
`phase0` were compile-clean and link-clean but had never executed
against a real wgpu-native + Vulkan driver. Running them for the
first time against a RADV / Mesa 26.0 / kernel 6.18 host exposed a
cascade of latent offset / enum / ABI issues. This release closes all
of them, adds CPU regression assertions that would have caught the
originals, and earns the v1.0 compute-dispatch tick.

v2.4.2 is a **scope re-carve**: the roadmap's original v2.4.2
(render-pass FFI + render E2E) is pushed to v2.4.3. Landing render-pass
FFI on top of broken FFI infrastructure would have amplified the same
offset/enum classes across a wider surface. This release is the
provable foundation v2.4.3 can build on.

### Changed (toolchain)
- **Toolchain pin** `cyrius = "5.4.10" → "5.5.11"` in `cyrius.cyml`.
  Picks up `fncall7` / `fncall8` (scalar-only, not AAPCS64-compatible
  past arg 6 on aarch64) plus the stdlib's updated `lib/fnptr.cyr`
  header documenting the struct-by-value ABI handshake. The
  "fncall6 + wgpu" crash class is now understood as a struct-by-value
  passing mismatch, not a cyrius bug — rationale in
  `docs/archive/issues/2026-04-19-fncall6-wgpu-crash-resolution.md`.

### Fixed (FFI runtime validation)
- **`deps/wgpu_main.c` — Vulkan-only backend.** `wgpuCreateInstance(NULL)`
  used the default `InstanceBackend_All`, which tries GLES; Mesa's EGL
  init path crashes on hosts without a live DISPLAY / Wayland socket.
  `preinit_gpu` now passes a `WGPUInstanceDescriptor` with a chained
  `WGPUInstanceExtras { backends = WGPUInstanceBackend_Vulkan }`.
  Deterministic and headless-safe.
- **`Makefile` — localize `strstr`.** Cyrius stdlib exports `strstr`
  as a GLOBAL symbol. When linked with `wgpu_main.o`, cyrius's
  implementation was interposing libc's `strstr`, and Mesa's Vulkan
  init path calls `strstr` during driver-string probing. The incompatible
  implementation crashed the adapter-enumeration path. Added `strstr` to
  `LOCALIZE_SYMS` so `objcopy -L` hides it from the linker.
- **`src/wgpu_descriptors.cyr` — `wgpu_bgl_entry_buffer` offsets.**
  `WGPUBufferBindingLayout` has an 8-byte `nextInChain` pointer first;
  `type` / `hasDynamicOffset` / `minBindingSize` belong at +40 / +44 /
  +48 of the outer `WGPUBindGroupLayoutEntry`, not +32 / +36 / +40.
  Pre-fix, the buffer-type value was written into the `nextInChain`
  pointer slot, producing a non-null garbage pointer that wgpu_core
  rejected as an invalid chained struct. Header comment now lists the
  full 120-byte layout including v29's `bindingArraySize @ +24`.
- **`src/wgpu_types.cyr` — `WGPUBufferBindingType` renumbered.** v29
  inserted `BindingNotUsed = 0`, shifting every subsequent value up.
  Pre-fix mabda had `UNIFORM = 1` / `STORAGE = 2`; v29 expects
  `UNIFORM = 2` / `STORAGE = 3`. The runtime silently treated every
  storage binding as a uniform binding, which is what surfaced as
  "Storage class Uniform doesn't match the shader" on real dispatch.
- **`src/wgpu_types.cyr` — `WGPULoadOp` swap.** `LOAD` and `CLEAR`
  were swapped (`CLEAR = 1`, `LOAD = 2`). v29 has `LOAD = 1`,
  `CLEAR = 2`. Silent data-corruption bug in render passes —
  CLEAR-configured attachments would have loaded instead, and vice
  versa. Latent because no render E2E runtime test exists yet; the
  enum audit caught it before v2.4.3's render pass ever ran.
- **`src/compute.cyr` — `compute_dispatch` signature reduced to 5
  parameters.** The previous `(device, queue, cp, bg, x, y, z)`
  7-parameter form was documented in `feedback_cyrius_param_ceiling`
  as a crash class — Cyrius functions with 7+ parameters that
  internally `fncall*` into wgpu-native segfault on the wgpu call.
  At 5.5.11 the crash is still present (re-verified). Refactored
  to `(device, queue, cp, bg, dims_xyz)` where `dims_xyz` is a
  pointer to 12 bytes holding three packed u32 workgroup counts.
  **Breaking** — all callers and the `test_audit_compute_dispatch_*`
  assertions updated.
- **`programs/phase0.cyr`** and **`programs/compute_e2e.cyr`** — added
  missing `include "lib/sakshi.cyr"`. Both programs use selective
  includes; when v2.4.1 wired sakshi into `src/error.cyr` /
  `src/context.cyr` / `src/profiler.cyr`, the programs silently
  compiled with undefined `sakshi_*` references until 5.5.11's
  stricter `cyrius check` escalated them to errors.
- **`Makefile` `build-gpu-programs`** — the CI gate now ignores
  warnings whose path begins with `lib/` (stdlib-originated, tracked
  upstream) so a stdlib-side warning cannot break mabda's gate.

### Added
- **18 new CPU regression assertions** in `tests/tcyr/mabda.tcyr`
  (309 → 327), all under a new `v2.4.2 — GPU runtime validation
  regressions` section:
  - `test_audit_buffer_binding_type_values` (5) — asserts every v29
    value of `WGPUBufferBindingType` end-to-end.
  - `test_audit_load_op_values` (6) — asserts `WGPULoadOp` /
    `WGPUStoreOp` values match v29.
  - `test_audit_bgl_entry_buffer_offsets` (7) — asserts
    `wgpu_bgl_entry_buffer` writes go to the correct offsets
    (`type@+40`, `hasDynOffset@+44`, `minSize@+48`).
  - Updated `test_audit_compute_dispatch_*` to use the new
    `dims_xyz` pointer API.

### Breaking
- `compute_dispatch(device, queue, cp, bg, x, y, z)` →
  `compute_dispatch(device, queue, cp, bg, dims_xyz)`.
  **Migration:**
  ```cyr
  var dims[12];
  store32(&dims, x);
  store32(&dims + 4, y);
  store32(&dims + 8, z);
  compute_dispatch(device, queue, cp, bg, &dims);
  ```
  Consumers using the `ping_pong_*` family of compute helpers are
  unaffected — those wrap `compute_dispatch` internally and their
  public signatures haven't changed.

### Unblocked (toolchain-side)
- `_cyrius_init` GLOBAL emission in `object;` mode — fixed in
  cyrius 5.4.9, confirmed at 5.5.11.
- `fncall6 + wgpu-native` crash — reclassified: SysV / AAPCS64
  struct-by-value ABI mismatch, not a cyrius bug.
- 7-parameter Cyrius function + wgpu fncall crash — re-verified at
  5.5.11 (still real). `feedback_cyrius_param_ceiling` stays valid.

### Notes
- Stdlib at 5.5.11 emits `warning:lib/syscalls_x86_64_linux.cyr:358:
  syscall arity mismatch` on any build including `lib/syscalls.cyr`.
  Filtered out in `build-gpu-programs`; to report upstream.
- v1.0 checklist: **compute dispatch end-to-end** now ticked.
  Render pipeline end-to-end (the last open item) moves to v2.4.3.

### Metrics
- **Modules**: 29 (unchanged)
- **Source lines**: ~4,100 (+~30 across descriptor offsets,
  compute_dispatch refactor, new comments)
- **Tests**: 327 assertions (was 309 — +18 v2.4.2 regressions)
- **GPU integration**: `make test-phase0` 10/10 pass,
  `make test-compute-e2e` 7/7 pass on a RADV / Mesa 26.0 / kernel 6.18 host
- **Dist bundle**: `dist/mabda.cyr` regenerated

### Next
- v2.4.3 — render-pass FFI expansion + render E2E (closes v1.0). Full
  plan already in `docs/archive/proposals/2026-04-19-render-pass-ffi.md` — the
  foundation it builds on is now proven.
- v2.5.0 — render graph

---

## [2.4.1] — 2026-04-19

Sakshi observability wiring. Mabda's existing error / profiler /
context plumbing now emits structured sakshi events when the
consumer opts in. No public API changes; default behaviour stays
silent. Earns the sakshi include that's been part of the mabda
include chain since v2.1.1.

### Added
- **`mabda_observability_enable()` / `mabda_observability_disable()`
  / `mabda_observability_is_enabled()`** in `src/error.cyr` — opt-in
  gating for the new emission paths. Independent of sakshi's own
  level / output configuration so consumers can keep mabda silent
  even with sakshi otherwise active.
- **`_sk_emit_err(code)` + `_sk_info_cstr(msg)`** — internal helpers
  that route mabda events to sakshi. Recoverable GpuErr codes
  emit `sakshi_warn`; non-recoverable emit `sakshi_error`. Both
  use `gpu_err_name(code)` so the event message matches the
  human-readable code name.
- **`profiler_begin_frame` / `profiler_end_frame` sakshi spans** —
  wrapped with `sakshi_span_enter("frame", 5) / sakshi_span_exit()`
  when observability is enabled. Trace consumers get per-frame
  timing for free; profiler's existing CPU timing math is untouched.
- **`gpu_context_from_preinit` success path** emits
  `sakshi_info("mabda: gpu context created")`.
- **`gpu_context_release`** emits
  `sakshi_info("mabda: gpu context released")`.
- **6 new CPU assertions** in `tests/tcyr/mabda.tcyr` (303 → 309)
  covering: default-disabled state, enable/disable flag flips,
  disabled-no-emission contract, enabled-emits-on-err contract,
  frame span depth invariant.

### Notes
- Failure paths in `gpu_context_from_preinit` route through
  `gpu_err_result(...)`, which already calls `_sk_emit_err`. No
  duplicate emission.
- Tests use `sakshi_output_buffer()` + `sakshi_ring_*` to verify
  emission counts without polluting test stderr.

### Metrics
- **Modules**: 29 (unchanged)
- **Source lines**: ~4,100 (+~50 across error/profiler/context)
- **Tests**: 309 assertions (was 303 — +6 observability)
- **Dist bundle**: `dist/mabda.cyr` regenerated

### Next
- v2.4.2 — render-pass FFI expansion + render E2E (closes v1.0)
- v2.5.0 — render graph

---

## [2.4.0] — 2026-04-19

v1.0-parity (partial) closeout. Picks off the v1.0 criteria the
existing FFI surface can already reach: compute dispatch end-to-end
plus the scheduled LOW audit sweep. Render-pipeline E2E deferred to
v2.4.2 (needs render-pass FFI expansion — see roadmap and
`docs/archive/issues/2026-04-19-phase0-build-broken.md`).

### Added
- **`programs/compute_e2e.cyr`** — compute dispatch end-to-end
  GPU integration test: write → bind → dispatch → copy → map →
  verify. WGSL shader doubles every u32 element; readback asserts
  every element matches `2 * input`. Mirrors the existing
  buffer round-trip in `programs/phase0.cyr`.
- **`make build-gpu-programs`** CI gate — `cyrius check` every
  `programs/*.cyr` and fail on any warning. Closes the missing-include
  class of bug surfaced as Issue 2 in
  `docs/archive/issues/2026-04-19-phase0-build-broken.md`. Runnable on CI
  without `wgpu-native`.
- **`make test-compute-e2e`** + **`make test-render-e2e`** + **`make
  test-gpu`** Makefile targets. Pattern rule for `build/%.o`
  generalises the phase0 build to any `programs/*.cyr`.
- **`docs/archive/issues/2026-04-19-phase0-build-broken.md`** — internal
  issue doc tracking the cyrius `_cyrius_init`-LOCAL regression
  (fixed upstream in cyrius v5.4.9), the `lib/str.cyr` missing-include
  bug in `programs/phase0.cyr` (fixed mabda-side), and the queued
  `cyrius build --strict` enhancement.
- **17 new audit-regression assertions** in `tests/tcyr/mabda.tcyr`
  (286 → 303), one or more per LOW fix below.

### Fixed (LOW)
- **LOW-2 `read_buffer` size cap** (`src/buffer.cyr`). New
  `read_buffer_capped(device, queue, buffer, size, max_bytes)`
  rejects `size <= 0`, `size > max_bytes`, and `size >
  wgpu_buffer_get_size(buffer)` before allocating staging or host
  memory. The existing `read_buffer(...)` now delegates to it with a
  256 MB default cap (matches WebGPU `maxStorageBufferBindingSize`
  default). Regression: `test_audit_read_buffer_zero_size_rejected`,
  `test_audit_read_buffer_exceeds_cap_rejected`.
- **LOW-3** `validate_dispatch` / `validate_dimensions` wired into
  the internal dispatchers (`src/compute.cyr`, `src/texture.cyr`).
  `compute_dispatch` short-circuits on `<= 0` or `> 65535`
  workgroup counts; `texture_create_rgba8` short-circuits on `<= 0`
  or `> 8192` dimensions. Both match the WebGPU spec minimum.
  Regressions: `test_audit_compute_dispatch_zero_dim_rejected`,
  `test_audit_compute_dispatch_exceeds_max_rejected`,
  `test_audit_texture_create_exceeds_max_rejected`.
- **LOW-4 bounded `_wgpu_strnlen`** (`src/wgpu_descriptors.cyr`).
  `wgpu_string_view` now bounds its strlen at 4 KB
  (`WGPU_LABEL_MAX_BYTES`) so a corrupt or non-null-terminated label
  cannot walk off mapped memory. Regressions:
  `test_audit_strnlen_short_string`, `test_audit_strnlen_caps_at_max`.
- **LOW-5 `compute_pipeline_new` failure-path cleanup**
  (`src/compute.cyr`). Each early-return between BGL / pipeline
  layout / shader / pipeline creation now releases the wgpu handles
  it has accumulated so far, plus an upfront `storage_count <= 0`
  guard. Regression:
  `test_audit_compute_pipeline_zero_storage_rejected`.
- **LOW-6 `_clamp_unit` in `texture_from_color`**
  (`src/texture.cyr`). f64 RGBA components outside `[0.0, 1.0]` are
  clamped before the u8 conversion so wrapping arithmetic
  (`1.5 → 382 → 126`) cannot produce a garbage pixel. Regressions:
  `test_audit_clamp_unit_in_range`, `test_audit_clamp_unit_above_one`,
  `test_audit_clamp_unit_below_zero`.

### Fixed (other)
- **`programs/phase0.cyr`** — added missing `include "lib/str.cyr"`.
  Phase0 used `str_builder_*` / `str_cstr` for the WGSL shader source
  (added when the literal was split across lines) but the include
  block hadn't been updated. Linker failed with 8 undefined-references
  on a clean build. Mabda-side fix; root-cause Issue 2 in
  `docs/archive/issues/2026-04-19-phase0-build-broken.md`.

### Changed
- **Toolchain pin** `cyrius = "5.4.7" → "5.4.10"` in `cyrius.cyml`.
  Picks up the v5.4.9 fix for `_cyrius_init` GLOBAL emission in
  `object;` mode (Issue 1 in the `phase0-build-broken` doc), plus
  the v5.4.10 `lib/thread.cyr` post-clone child-path fix.
- **Makefile** — `build/phase0.o` rule generalised to a `build/%.o`
  pattern rule covering all `programs/*.cyr`. New per-program link
  rules + phony test targets follow the same template.

### Metrics
- **Modules**: 29 (unchanged)
- **Source lines**: ~4,050 (+50 across LOW fixes)
- **Tests**: 303 assertions (was 286 — +17 LOW-sweep regressions)
- **Programs**: 3 (was 2 — added `compute_e2e.cyr`)
- **Dist bundle**: `dist/mabda.cyr` regenerated

### Next
- v2.4.1 — sakshi observability (additive)
- v2.4.2 — render-pass FFI expansion + render E2E (closes v1.0)
- v2.5.0 — render graph

---

## [2.3.0] — 2026-04-19

P(-1) scaffold-hardening release. Last audit-gated milestone before
mabda is promoted to first-party trusted stdlib status alongside
yukti / patra / sakshi. Full findings in
[`docs/audit/2026-04-19-audit.md`](docs/audit/2026-04-19-audit.md) —
2 HIGH + 6 MED + 6 LOW across 29 modules; every HIGH and MED fixed.

### Added
- **`docs/audit/2026-04-19-audit.md`** — full security audit report
  (scope, methodology, findings with severity / file / lines / class,
  CVE sweep, remediation plan, non-findings).
- **`CLAUDE.md` P(-1) + Security Hardening sections** — the 10-point
  release checklist mabda now enforces before every minor bump.
- **13 new audit-regression assertions** in `tests/tcyr/mabda.tcyr`
  (273 → 286), one per HIGH / MED fix.
- **`storage_buffer_wrap_raw`** — unchecked byte-oriented wrapper
  for callers that previously relied on `storage_buffer_wrap`'s
  byte-oriented convenience path. The public `storage_buffer_wrap`
  now enforces `capacity ≥ count × element_size` and overflow-safety.

### Fixed (HIGH)
- **HIGH-1 `surface_state_present` name collision** (`src/surface.cyr`).
  The mutating present helper shadowed the present-mode accessor,
  so `_surface_state_configure` was (accidentally) calling the
  present function and configuring the surface with `present_mode = 0`.
  Mutating helper renamed to `surface_state_submit_present`; accessor
  unchanged. Regression: `test_audit_surface_present_accessor`.
- **HIGH-2 `rpb_label` 4-byte heap overflow** (`src/render_pipeline.cyr`).
  Builder allocation bumped `alloc(80)` → `alloc(88)` so the label
  slot at `+76` (8 bytes) fits. Regression: `test_audit_rpb_label_fits`.

### Fixed (MEDIUM)
- **MED-1** `workgroups_1d` / `workgroups_2d` return 0 on zero
  workgroup size instead of SIGFPE-ing (`src/buffer.cyr`).
- **MED-2** `growable_buffer_update` detects signed-i64 overflow on
  `cap * 2` and falls back to `size` (`src/buffer.cyr`).
- **MED-3** `texture_upload_rgba8` short-circuits on zero / negative /
  past-i32 dimensions before handing to wgpu-native (`src/texture.cyr`).
- **MED-4** `storage_buffer_write` rejects
  `write_count × element_size` that would overflow i64
  (`src/typed_buffer.cyr`).
- **MED-5** `storage_buffer_wrap` validates
  `capacity ≥ count × element_size` at wrap time and clamps
  `element_size` to 1 on inconsistency; unchecked variant preserved
  as `storage_buffer_wrap_raw` for internal byte-oriented use
  (`src/typed_buffer.cyr`).
- **MED-6** `_time_now_ns` zeroes its timespec before the
  `clock_gettime` syscall so a failure returns 0 instead of stack
  garbage (`src/profiler.cyr`).

### Fixed (LOW)
- **LOW-1** `GpuCapabilities` struct header comment corrected from
  "128 bytes" to "120 bytes" to match the actual `alloc(120)`
  (`src/capabilities.cyr`).

### Scheduled (LOW, not blocking 2.3.0)
- **LOW-2** `read_buffer` size cap
- **LOW-3** wire `validate_dispatch` / `validate_dimensions` into
  internal dispatchers
- **LOW-4** bounded `strlen` in `wgpu_string_view`
- **LOW-5** resource cleanup on `compute_pipeline_new` failure paths
- **LOW-6** clamp color components in `texture_from_color`

### Metrics
- **Modules**: 29 (unchanged)
- **Source lines**: ~4,000 (unchanged)
- **Tests**: 286 assertions (was 273 — +13 audit regressions)
- **Dist bundle**: `dist/mabda.cyr` regenerated

### Promotion note
Mabda 2.3.0 is the last stdlib-candidate release requiring an
external audit gate. Starting with 2.4.0, mabda is treated as a
first-party trusted dependency: the Security Hardening checklist in
`CLAUDE.md` is the internal gate, and the audit artefact moves to a
rolling review rather than a release-blocking pass.

## [2.2.0] — 2026-04-19

Project scaffolding brought in line with the first-party AGNOS convention
(yukti / vidya / patra). Toolchain pin jumps from Cyrius 3.4.19 to 5.4.7.
No library API changes — every call site in soorat, rasa, ranga, bijli,
and aethersafta keeps working without modification.

### Added
- **`cyrius.cyml`** replaces `cyrius.toml`. Version is pulled from
  `VERSION` via `${file:VERSION}` so a single file is the source of
  truth. `[deps] stdlib = [...]` declares the stdlib modules mabda
  needs; `cyrius deps` resolves them against the toolchain.
- **`tests/tcyr/mabda.tcyr`** — single consolidated CPU-only suite
  covering error, color, capabilities, profiler, typed_buffer, vertex,
  state (blend/sampler/depth), caches, surface. 273 assertions.
- **`tests/bcyr/mabda.bcyr`** — moved into its conventional subdirectory;
  run via `cyrius bench tests/bcyr/mabda.bcyr`.
- **`programs/smoke.cyr`** — link-check program that includes
  `src/lib.cyr` and exits 0. Gives CI an entry point for
  `cyrius build` without inventing a fake CLI.
- **`programs/phase0.cyr`** — GPU integration test (renamed from
  `tests/test_phase0.tcyr`). Still compiled via the Makefile's C-launcher
  path because it links against wgpu-native.
- Flat layout: `src/lib.cyr` (renamed from `src/mabda.cyr`) declares the
  full include chain; domain modules remain flat (zero transitive
  includes) so `cyrius distlib` can concatenate them cleanly.

### Changed
- **Toolchain pin**: `cyrius = "5.4.7"` in `cyrius.cyml` (was `3.4.19`).
- **CI** (`.github/workflows/ci.yml`) reworked to match yukti:
  lint, fmt-check, vet, dist-in-sync check (`cyrius distlib` diff-clean
  against `dist/mabda.cyr`), link-check build, `cyrius test`, `cyrius
  bench`, security scan, docs/version-consistency gate.
- **Release** (`.github/workflows/release.yml`) rewritten around
  `cyrius distlib` — regenerates `dist/mabda.cyr` and attaches it to
  the GitHub Release alongside the source tarball.
- **Makefile** shrunk to a thin wrapper over the `cyrius` CLI; the GPU
  integration path (`make test-phase0`) retained for local dev.
- **`scripts/bundle.sh`** removed — `cyrius distlib` handles bundling.
- **`scripts/version-check.sh`** targets `cyrius.cyml` and accepts the
  `${file:VERSION}` templated form.
- **`scripts/version-bump.sh`** now only touches `VERSION` (the manifest
  reads from it).

### Removed
- `cyrius.toml` — replaced by `cyrius.cyml`.
- `src/tagged_obj.cyr` — internal object-mode tagged-union scaffolding
  that hasn't been referenced since the FFI rework; the `tagged` stdlib
  covers every remaining caller.
- Ten per-module test files (`tests/test_*.tcyr`) — folded into
  `tests/tcyr/mabda.tcyr`. dynlib's tests are dropped from the mabda
  suite since dynlib is a stdlib concern.

### Not breaking
- `dist/mabda.cyr` is regenerated but the exported API surface
  (`gpu_context_from_preinit`, `wgpu_*`, `color_*`, `storage_buffer_*`,
  `render_pipeline_create_simple`, …) is byte-identical at the function
  signature level. Consumers pinning `[deps.mabda] tag = "2.2.0"` only
  need to bump the tag.

## [2.1.2] — 2026-04-12

Rust source removal release. The frozen `rust-old/` tree is gone from the
working tree; the full Rust v1.0.0 source remains accessible via
`git checkout 1.0.0`. This is a hygiene release — no library code changes,
no API changes, no test changes.

### Removed
- **`rust-old/`** — 9,261 LOC of frozen Rust source + ~5.4 GB of build
  artifacts under `target/`. The Rust source was purely reference material
  after the v2.0.0 port shipped; every one of the 25 Rust modules had a
  Cyrius counterpart. Archaeology is preserved via `git checkout 1.0.0`.

### Preserved before removal
- **`docs/rust-v1-bench-history.csv`** — `git mv` of the original Rust
  benchmark CSV (68 lines, 4 real runs across commits `4a802cd`,
  `ba81a3e`, `19d8b66`, `f113c93` on 2026-03-30). Cited as the reference
  dataset in `docs/benchmarks-rust-v-cyrius.md`.
- **Rust v1.0 line coverage snapshot** — 1,034 / 1,367 lines (75.6%),
  extracted from `rust-old/target/tarpaulin/mabda-coverage.json` and
  inlined into `docs/benchmarks-rust-v-cyrius.md` as a per-module table
  before the target/ tree was dropped. Only line-coverage data point
  available for the v1.0 reference implementation.

### Dropped without preservation
- `rust-old/target/debug/` (4.9 GB) — debug build artifacts
- `rust-old/target/release/` (503 MB) — release build artifacts
- `rust-old/target/criterion/` (5.7 MB) — detailed Criterion stats
  (point estimates already captured in `bench-history.csv`)
- `rust-old/target/doc/` (5.9 MB) — `cargo doc` HTML output, regeneratable
- `rust-old/benchmarks.md` — content already in `docs/benchmarks-rust-v-cyrius.md`
- `rust-old/Cargo.{toml,lock}`, `codecov.yml`, `deny.toml`,
  `rust-toolchain.toml`, `Makefile`, `scripts/*.sh` — Rust-specific
  tooling, no Cyrius equivalent

### Changed
- **`README.md`** — rewrote the stale Project Structure section (still
  showed the pre-flatten `cyr/` subdirectory from v1.x) with the current
  flat layout including `dist/`, `examples/`, and `scripts/`. Build
  instructions updated to use `cyrius audit` and `make test-all`.
  Added pointers to the `@public`/`@internal` marker system,
  ADR-005, the stdlib integration guide, and `git tag 1.0.0` for Rust
  archaeology. Minimum Cyrius version bumped `3.4.14` → `3.4.19` to
  match `cyrius.toml`.
- **`CLAUDE.md`** — project structure diagram updated to include `dist/`,
  `examples/`, and the version-check/bundle Make targets. `rust-old/`
  entry removed; replaced with a note about `git checkout 1.0.0`.
- **`.gitignore`** — dropped the `rust-old/target/` and
  `rust-old/Cargo.lock` lines.
- **`docs/benchmarks-rust-v-cyrius.md`** — title now reads "Rust v1.0 vs.
  Cyrius v2.1" (was "vs. Cyrius v2.0"). `rust-old/` path references
  rewritten to cite the preserved CSV and `git tag 1.0.0`. New "Rust v1.0
  line coverage" section with the 24-module table.
- **Test docstrings** — the six test files that cited "Ported from
  rust-old/src/..." now say "Ported from the Rust v1.0.0 ... — see git
  tag 1.0.0" instead. Affects `test_error.tcyr`, `test_capabilities.tcyr`,
  `test_state.tcyr`, `test_caches.tcyr`, `test_surface.tcyr`,
  `mabda.bcyr`.

### Stats
- **-9,261 LOC** of Rust source removed from the working tree
- **-5.4 GB** of build artifacts reclaimed on disk (already gitignored,
  but no longer sitting on the filesystem)
- `cyrius audit` — still 14/14 pass, 290 assertions green
- `dist/mabda.cyr` — unchanged (byte-identical regen from `src/`)

### How to reach the deleted files
```sh
git checkout 1.0.0          # the entire Rust v1.0.0 tree
git log --all -- rust-old/  # every commit that touched rust-old
```

## [2.1.1] — 2026-04-12

Stdlib inclusion release. Mabda is now consumable as a Cyrius stdlib dep
via `[deps.mabda]` in downstream `cyrius.toml` files. Cyrius 3.4.19 has
already staged the dep entry; when 3.4.19 ships it becomes active and
`cyrius deps` will resolve it automatically.

### The transitional backend callout

**Mabda's wgpu-native C launcher is transitional scaffolding, not the
long-term design.** The public API (`@public` files in `src/`) is the
stability boundary. When the pure-Cyrius GPU backend lands in v3.0,
the launcher, the `deps/wgpu-native/` binaries, the libC dependency,
and the FFI layer all go away — and every consumer that only touches
the `@public` API recompiles without edits. The `examples/stdlib-consumer/`
project is the regression test for that contract.

### Added
- **`dist/mabda.cyr`** — single-file bundled distribution (~141 KB,
  29 modules concatenated in `src/mabda.cyr` include order). Strips
  per-module `include` lines; consumer supplies stdlib via their own
  `cyrius.toml`.
- **`scripts/bundle.sh`** — reproducible bundler. Byte-identical output
  given an unmodified `src/` tree. Idempotent. Intentionally minimal
  (no banner, no per-module separators) because a larger-format bundle
  tripped cc3's token buffer limit during development.
- **`[lib]` section in `cyrius.toml`** — declares the module graph for
  `cyrius deps` consumers. Lists all 29 modules in dependency order.
- **`src/*.cyr` public/internal markers** — every file gets a line-1
  comment: `# @public — stable API surface` (26 files) or `# @internal —
  FFI / toolchain scaffolding, replaced in v3.0` (5 files: `wgpu_types`,
  `wgpu_descriptors`, `wgpu_ffi`, `tagged_obj`, `cache_key`). Consumer
  docs instruct "do not reference `@internal`."
- **`examples/stdlib-consumer/`** — minimal "hello GPU" example
  (`cyrius.toml` + `src/main.cyr` + `README.md`) that consumes mabda via
  the stdlib-dep path. Proves the stdlib-inclusion contract end-to-end
  and serves as the v3.0 regression test.
- **`docs/stdlib-integration.md`** — consumer guide. Covers declaring
  the dep, writing consumer code against the `@public` API, building
  the (transitional) C launcher, and what specifically disappears in
  v3.0. Clearly labels every transitional section.
- **`docs/adr/005-public-api-surface-marking.md`** — ADR capturing the
  `@public`/`@internal` marker decision, the v2.1.1 inventory, and the
  v3.0 migration checklist.
- **`scripts/version-check.sh`** — fails `make test-all` if `VERSION`,
  `cyrius.toml`, `CHANGELOG.md`, or `README.md` disagree on the version
  number. Prevents future drift.

### Changed
- **`cyrius-version` bumped `3.4.12` → `3.4.19`.** 3.4.19 is the release
  that activates `[deps.mabda]` as a first-class Cyrius stdlib dep.
- **Line-length and naming-convention lint warnings eliminated.** 16
  warnings in v2.1.0 (line length in `blend`, `color`, `compute`,
  `wgpu_ffi`; PascalCase `GpuOk`/`GpuErr`/`GpuErrMsg` in `error`).
  Renamed to `gpu_ok`/`gpu_err_result`/`gpu_err_result_msg` across all
  src files and tests. Lint now clean.
- **Format pass across `gpu_timestamps`, `profiler`, `render_pipeline`,
  `surface`, `texture`.** `cyrius fmt` now reports clean on all `src/`
  files.

### Stats
- `cyrius audit` — 14/14 pass (compile, 11 test suites, lint, fmt)
- `dist/mabda.cyr` — 4,025 lines, 141,912 bytes, compiles cleanly as a
  single bundle with zero errors (~29 expected `undefined function`
  warnings for the FFI slot externals, documented as benign in
  `docs/stdlib-integration.md`)
- 11 test binaries, still 290 assertions (no test churn in v2.1.1)
- 26 `@public` files + 5 `@internal` files in `src/`
- Version sync enforced by `scripts/version-check.sh`

## [2.1.0] — 2026-04-12

v2.1.0 is the Rust-parity catch-up release. All seven v2.1 roadmap items
landed along with a batch of v29 API-value fixes surfaced by the first
real GPU-backed uses.

### Added
- **`src/typed_buffer.cyr`** — `UniformBuffer` / `StorageBuffer` wrappers with
  runtime alignment validation (16-byte multiple for uniform buffers) and
  capacity-tracking metadata. API: `uniform_buffer_new`, `uniform_buffer_write`,
  `storage_buffer_create`, `storage_buffer_wrap`, `storage_buffer_new`,
  `storage_buffer_empty`, `storage_buffer_write`, accessors, release. Ports
  `rust-old/src/typed_buffer.rs` (352 LOC, 14 tests).
- **`src/gpu_timestamps.cyr`** — GPU timestamp profiling via wgpu's query set +
  resolve buffer + read buffer triple. API: `gpu_timestamps_supported` (device
  feature check), `gpu_timestamps_new`, `gpu_timestamps_resolve`,
  `gpu_timestamps_map`/`unmap`, `gpu_timestamps_release`.
- **Texture FFI** — `wgpuDeviceCreateTexture`, `wgpuTextureCreateView`,
  `wgpuDeviceCreateSampler`, `wgpuQueueWriteTexture` (struct-packed shim),
  `wgpuTextureRelease`, `wgpuTextureViewRelease`, `wgpuSamplerRelease` wired
  through slots 45–51 of the function table. `texture.cyr` rewrite exposes
  `texture_create_rgba8`, `texture_view_create_rgba8`, `texture_upload_rgba8`,
  `texture_from_rgba` convenience wrapper, and `texture_release`.
- **Render pipeline FFI** — `wgpuDeviceCreateRenderPipeline` +
  `wgpuRenderPipelineRelease` at slots 52–53. New `render_pipeline_create_simple`
  entry builds the full 168-byte `WGPURenderPipelineDescriptor` (vertex state,
  primitive state, multisample state, fragment state with a single color
  target) and auto-layouts. The legacy `rpb_*` builder API is retained and
  delegates to the simple path for backward compatibility.
- **Surface FFI** — `wgpuSurfaceConfigure`, `wgpuSurfaceGetCurrentTexture`,
  `wgpuSurfacePresent`, `wgpuSurfaceRelease` at slots 54–57. `surface.cyr`
  rewrite wraps configure/acquire/present/release. Since mabda is headless,
  consumers still provide the `WGPUSurface` handle from their windowing
  library; mabda owns the lifecycle after that.
- **`src/cache_key.cyr`** — shared `_hash_to_heap_key` helper used by
  `shader_cache`, `pipeline_cache`, `bind_group_cache`, and `texture` cache.
  Fixes a latent bug where each cache module previously stored a pointer to
  a stack-allocated key buffer that dangled as soon as the setter returned
  (hashmap.cyr::map_set stores pointers without copying). Second-insert
  test case catches the regression.
- **`tests/mabda.bcyr`** — first Cyrius benchmark harness. Batch-timed via
  `lib/bench.cyr` over 100 rounds × 10 000 iterations, covers the 7 CPU-only
  Rust benchmarks: `color_lerp`, `color_from_hex`, `color_luminance`,
  `workgroups_1d`, `workgroups_2d`, `profiler_frame_cycle`, `capabilities_report`.
  Results seeded into `bench-history.csv` (same schema as `rust-old/`).
  Comparison updated in `docs/benchmarks-rust-v-cyrius.md` — Rust's picosecond
  numbers were identified as LLVM having optimised the bodies out.
- **Pure-data test batch** — `test_typed_buffer` (26), `test_error` (31),
  `test_capabilities` (34), `test_state` (blend+sampler+depth, 50),
  `test_caches` (26), `test_surface` (24). **+191 assertions recoverable**
  over v2.0's standalone total.
- **FFI function table grew 40 → 58 slots.** New entries: query set (4),
  device feature check (1), texture (7), render pipeline (2), surface (4).

### Fixed
- **v29 enum value drift** — several constants in `wgpu_types.cyr`, `sampler.cyr`,
  `depth.cyr`, and `render_pipeline.cyr` (pre-existing stub) were set to values
  from an older wgpu version. Re-verified against the v29 header:
  - `WGPUTextureFormat::RGBA8Unorm` 18 → 0x16 (22)
  - `WGPUTextureFormat::BGRA8Unorm` 23 → 0x1B (27)
  - `WGPUTextureFormat::Depth32Float` 39 → 0x30 (48)
  - `WGPUTextureFormat::Depth24PlusStencil8` 41 → 0x2F (47)
  - `WGPUSType::ShaderSourceWGSL` 0x07 → 0x02
  - `WGPUAddressMode::ClampToEdge` 2 → 1
  - `WGPUFilterMode::{Nearest,Linear}` 0/1 → 1/2
  - `WGPUMipmapFilterMode::{Nearest,Linear}` 0/1 → 1/2
  - `WGPUPresentMode::Fifo/FifoRelaxed/Immediate/Mailbox` 2/3/0/1 → 1/2/3/4
  - `WGPUPrimitiveTopology::TriangleList` 3 → 4
  - `WGPUCullMode::None` 0 → 1
  These silently compiled against v29 but would have crashed the first time
  any real FFI call hit them. All caught when the texture + render pipeline
  FFI landed.
- **`WGPUSamplerDescriptor` default init missing `maxAnisotropy=1`** — wgpu v29
  rejects samplers with `maxAnisotropy < 1`. `_sampler_desc_init` now writes
  the default along with `lodMaxClamp=32.0f` to match `WGPU_SAMPLER_DESCRIPTOR_INIT`.
- **Cache dangling-pointer bug** — `shader_cache_set`, `pipeline_cache_set`,
  `bind_group_cache_set`, and `texture_cache_set` passed a `var ibuf[24]`
  stack buffer to `hashmap.cyr::map_set`, which stores key pointers without
  copying. Cross-call the stack slot would alias, causing subsequent lookups
  to miss. Now all four use the shared `_hash_to_heap_key` helper.

### Cyrius language feedback
- **7-parameter functions that fncall into wgpu crash.** Discovered via
  `storage_buffer_new(device, queue, data, count, element_size, label, read_only)`
  — the exact same logic in a helper with ≤4 params worked. Worked around by
  folding parameters into a capacity-based API. Rule is now documented in
  `CLAUDE.md`: any Cyrius function that makes a wgpu `fncall*` must cap at
  6 parameters. Saved as `feedback_cyrius_param_ceiling.md`.

### Stats
- 11 test binaries, **290 assertions** (was 93 at v2.0 ship)
- 27 library modules + 4 FFI modules + 1 cache helper
- 58-slot FFI function table (was 40)
- 5 new struct-packed shims in `wgpu_main.c`
- Device-side full GPU path proven: context → buffer → texture → sampler →
  shader module → render pipeline → release, on a real GPU with no panics

## [2.0.0] — 2026-04-11

### Added — Pre-release Cleanup
- **Buffer readback round-trip test** — `test_phase0.tcyr` now exercises the full
  write → copy → map → verify path on a real GPU device. Closes the v1.0
  completion criterion. 93 tests total passing (89 standalone + 4 GPU).
- **Struct-packing shim pattern** for wgpu entry points with 6+ i64 arguments.
  `wgpu_command_encoder_copy_buffer_to_buffer` and `wgpu_buffer_map_sync` now
  allocate arg structs in Cyrius and call C shims via `fncall2`, routing
  around an `fncall6` + wgpu-native ABI interaction that segfaulted reliably.
  Pattern documented in `docs/architecture/overview.md`.
- **`docs/benchmarks-rust-v-cyrius.md`** — Rust v1.0 vs Cyrius v2.0 reference
  (source size −63%, 20 benchmark numbers from commit `f113c93`, binary
  size comparison, test parity audit).

### Changed — Pre-release Cleanup
- **Flat project layout** — `cyr/{src,lib,tests,deps,Makefile,cyrius.toml}`
  moved to repo root. Matches vidya/cyrius convention. `make test-all` now
  runs from repo root. `lib/` remains a symlink to the upstream Cyrius stdlib
  (overridden in CI to `$HOME/.cyrius/lib`), so mabda never vendors stdlib —
  it always tracks the installed toolchain.
- **Makefile `test-all`** now runs all five test suites (added `test-profiler`
  and `test-vertex` which were previously orphaned in the Makefile).
- **CI workflows** updated for the flat layout. Removed all `working-directory: cyr`
  entries and `cyr/cyrius.toml` / `cyr/src/` path references.

### Fixed — Pre-release Cleanup
- **`vec_get` undefined warning** — `fmt.cyr` and `str.cyr` (from vendored
  cyrius stdlib) reference `vec_get` without declaring it. Tests that use
  those modules now include `lib/vec.cyr` explicitly.
- **Removed crashing `test_syslib`** — `syslib.cyr` and `test_syslib.tcyr`
  deleted. `dynlib.cyr` (already upstreamed to Cyrius 3.4.11) is the
  supported path for dynamic library loading.
- **`wgpu_queue_submit_one`** — replaces the old array-based `wgpu_queue_submit`
  for the single-command-buffer case. C shim allocates the 1-element array
  itself, avoiding one more Cyrius-side alloc in the hot path.

### Added — Cyrius Language Port

Complete port of mabda from Rust to Cyrius. 25 modules, 3,274 lines of Cyrius source,
701 lines of tests. GPU FFI via wgpu-native C API linked through a C shim.

#### Core Modules
- **error.cyr** — 18 GPU error codes with Result type via tagged unions, `gpu_err_is_recoverable()`
- **color.cyr** — Color struct (f64 internally), f64↔f32 conversion, hex/rgba8 parsing, lerp, luminance, 7 preset colors
- **context.cyr** — GpuContext lifecycle (instance/adapter/device/queue handles), `gpu_context_from_preinit()`
- **capabilities.cyr** — GpuCapabilities struct (13 fields), validation helpers, WebGPU compatibility constants
- **profiler.cyr** — FrameProfiler with EMA smoothing, frame history ring buffer, explicit `profile_begin()`/`profile_end()`
- **resource.cyr** — FrameResources for transient GPU buffer/texture tracking

#### Buffer & Compute
- **buffer.cyr** — 7 buffer creation helpers, synchronous readback, GrowableBuffer with generation counter, workgroup math (`workgroups_1d`, `workgroups_2d`, `validate_dispatch`)
- **compute.cyr** — ComputePipeline creation with bind group layouts, dispatch, PingPongBuffer for iterative compute
- **shader_cache.cyr** — FNV-1a hash-based shader module deduplication
- **pipeline_cache.cyr** — hash-based render/compute pipeline deduplication
- **bind_group_cache.cyr** — hash-based bind group caching with clear

#### Graphics
- **vertex.cyr** — Vertex2D (32B), Vertex3D (48B) with f32 layout, attribute descriptor builders
- **blend.cyr** — 5 blend presets (Opaque, AlphaBlend, PremultipliedAlpha, Additive, Multiply)
- **sampler.cyr** — 4 sampler presets (Nearest, Linear, Anisotropic, Comparison) with WGPUSamplerDescriptor builders
- **depth.cyr** — DepthTexture struct, format constants, depth stencil state builder
- **texture.cyr** — Texture struct (handle/view/sampler), TextureCache, mip level count, dimension validation
- **bind_group.cyr** — BindGroupLayoutBuilder with fluent API (uniform, storage, texture, sampler entries)
- **render_target.cyr** — RenderTarget struct with MSAA support, RenderTargetBuilder
- **render_pipeline.cyr** — RenderPipeline + RenderPipelineBuilder (vertex layout, color target, depth, cull, topology), DrawCommand enum
- **render_pass.cyr** — RenderPassBuilder with color/depth/MSAA attachments
- **surface.cyr** — SurfaceState for window surface lifecycle, PresentModePreference
- **instancing.cyr** — InstanceData (80B: 4x4 matrix + RGBA), attribute layout, InstanceBuffer
- **debug.cyr** — GPU debug group push/pop/marker stubs

#### FFI Layer
- **wgpu_types.cyr** — wgpu-native v29 C API enum constants (BufferUsage, MapMode, TextureFormat, ShaderStage, etc.)
- **wgpu_descriptors.cyr** — C struct builders for all wgpu descriptor types, verified via offsetof() test program (386 lines)
- **wgpu_ffi.cyr** — Function table-based FFI — C launcher populates 40 wgpu function pointers, Cyrius calls via fncall0-6
- **wgpu_main.c** — C launcher: GPU pre-init, simplified shim wrappers for by-value struct callbacks, function table export
- **tagged_obj.cyr** — Runtime-initialized tagged unions for object mode compatibility

#### Stdlib Contributions (upstreamed to Cyrius)
- **dynlib.cyr** — Pure Cyrius ELF .so loader via mmap (Cyrius 3.4.11, Module #40)
- **syslib.cyr** — System dlopen/dlsym wrapper via libc (pending stdlib merge)

#### Infrastructure
- **cyrius.toml** — Cyrius build configuration
- **Makefile** — Hybrid C/Cyrius build: `test-color`, `test-profiler`, `test-vertex`, `test-dynlib`, `test-phase0`
- **deps/fetch-wgpu.sh** — Downloads wgpu-native v29 pre-built binaries
- **deps/print_offsets.c** — C program to verify wgpu struct field offsets
- **deps/wgpu_shim.c** — C shim for by-value struct callback wrapping

#### Testing
- 89 standalone test assertions (color 48, profiler 15, vertex/blend 19, dynlib 7)
- 3 GPU integration tests (context create, buffer create+release, buffer write)
- All tests passing on Cyrius 3.4.14

### Changed
- **Project structure** — Rust source moved to `rust-old/`, Cyrius port in `cyr/`
- **Starship prompt** — Added `𝕮` icon for Cyrius language detection via `cyrius.toml`

### Breaking
- **Language** — Crate is now a Cyrius library, not a Rust crate. Consumers must port to Cyrius.

### Cyrius Compiler Contributions
- **PIC codegen** (Cyrius 3.4.12) — `object;` mode emits `LEA [rip+disp32]` with R_X86_64_PC32 for data/string/fnptr refs, eliminating DT_TEXTREL
- **Symbol clash fix** (Cyrius 3.4.12) — `mmap`/`munmap`/`mprotect` renamed to `cyr_*` in stdlib to avoid libc conflicts
- **`_cyrius_init` export** (Cyrius 3.4.14) — Top-level code wrapped as callable function in object mode with proper prologue/epilogue
- **GPU discovery** (Yukti 1.2.0) — `gpu.cyr` module for sysfs-based GPU enumeration

## [1.0.0] — 2026-04-09

Rust v1.0.0 release. Full GPU foundation library with 25 modules, 278 tests,
20 benchmarks. See `rust-old/` for complete Rust source.

### Added
- All Rust modules: context, error, capabilities, color, buffer, typed_buffer,
  compute, texture, render_target, render_pipeline, render_pass, depth, vertex,
  sampler, surface, blend, bind_group, instancing, profiler, shader, pipeline_cache,
  bind_group_cache, debug, resource
- CI/CD pipeline, coverage tracking, security audit
- ADR-001 (public fields), ADR-002 (runtime alignment), ADR-003 (fixed vertex types)

## [0.1.0] — 2026-03-29

### Added
- Initial Rust implementation: context, compute, buffer, texture, render_target,
  profiler, capabilities, color, error

---

[Unreleased]: https://github.com/MacCracken/mabda/compare/2.5.0...HEAD
[2.5.0]: https://github.com/MacCracken/mabda/compare/2.4.5...2.5.0
[2.4.5]: https://github.com/MacCracken/mabda/compare/2.4.4...2.4.5
[2.4.4]: https://github.com/MacCracken/mabda/compare/2.4.3...2.4.4
[2.4.3]: https://github.com/MacCracken/mabda/compare/2.4.2...2.4.3
[2.4.2]: https://github.com/MacCracken/mabda/compare/2.4.1...2.4.2
[2.4.1]: https://github.com/MacCracken/mabda/compare/2.4.0...2.4.1
[2.4.0]: https://github.com/MacCracken/mabda/compare/2.3.0...2.4.0
[2.3.0]: https://github.com/MacCracken/mabda/compare/2.2.0...2.3.0
[2.2.0]: https://github.com/MacCracken/mabda/compare/2.1.2...2.2.0
[2.1.2]: https://github.com/MacCracken/mabda/compare/2.1.1...2.1.2
[2.1.1]: https://github.com/MacCracken/mabda/compare/2.1.0...2.1.1
[2.1.0]: https://github.com/MacCracken/mabda/compare/2.0.0...2.1.0
[2.0.0]: https://github.com/MacCracken/mabda/compare/1.0.0...2.0.0
[1.0.0]: https://github.com/MacCracken/mabda/compare/0.1.0...1.0.0
[0.1.0]: https://github.com/MacCracken/mabda/releases/tag/0.1.0

## [Unreleased]
