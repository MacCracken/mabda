# Stdlib Integration Guide

> **Heads-up:** this guide covers the **wgpu** integration path (C launcher
> + wgpu-native), which is the cross-vendor default and remains load-bearing
> across the entire v3.x line. v3.0 (2026-06-02) added a pure-Cyrius **native
> AMD** backend *alongside* wgpu — not replacing it — so the C launcher does
> NOT disappear at v3.0; per the roadmap the wgpu+C path deprecates then
> retires per-vendor: the **AMD route is deprecated at v4.0.1** (warns but
> still works; `-D MABDA_AMD_WGPU_STRICT` enforces), NVIDIA at v5.0, and the
> launcher/binding itself only at v5.1 — each once that
> vendor's native backend is in production. Either way your `src/main.cyr`
> does not change —
> the `@public` API is identical across backends.

Mabda is a Cyrius stdlib-trusted dep starting with v2.3.0. This guide
walks a new consumer project through the one-time setup to compile
against it.

## 1. Declare the dep

In your `cyrius.cyml`:

```cyml
[package]
name = "my-app"
version = "0.1.0"
cyrius = "6.8.8"

# No [build] section: see "4. Build it". A wgpu-path consumer has no entry point
# of its own, so `cyrius build` cannot produce the program.

[deps]
stdlib = [
    "string", "fmt", "alloc", "vec", "str", "io", "args",
    "hashmap", "syscalls", "tagged", "fnptr", "mmap", "dynlib", "sakshi",
    "thread_local",
]

[deps.mabda]
git = "https://github.com/MacCracken/mabda.git"
tag = "4.6.0"
modules = ["dist/mabda.cyr"]
```

`mmap`, `dynlib`, and `sakshi` must be present before `mabda` in the
resolved `lib/` tree — mabda's include chain (`src/lib.cyr`) pulls them
in that order, so declaring the full stdlib set above is required, not
optional. `examples/stdlib-consumer/cyrius.cyml` carries the canonical
list. `cyrius deps` also brings in the stdlib leaves listed in mabda's
`dist/mabda.deps` — exactly the leaves the bundle needs to compile (`chrono` and
`result` among them) — so those need no entry here; section 2 includes `chrono`
(since 4.1.5). `thread_local` is declared above because the wgpu launcher calls
`thread_local_use_foreign_tls()` and the bundle does not, so since 4.1.7 it is no
longer in `dist/mabda.deps`; nor are chitra's `thread` / `sankoch` (see below).

### Opt-in feature deps

Three mabda features pull additional deps. Declare each **only** if you
use it: the first two are compiled out unless you build with the
matching `-D` flag, and the third needs no flag:

- **PNG / JPEG asset loading** (baseline and progressive JPEG; `gpu_texture_load_png` /
  `gpu_texture_load_jpeg` in `src/asset_load.cyr`, gated on `#ifdef MABDA_PNG` /
  `#ifdef MABDA_JPEG`) — build with `-D MABDA_PNG` and/or `-D MABDA_JPEG`, add the
  `chitra` decoder (one dep serves both formats), and add the two stdlib leaves its bundle
  excludes, `thread` and `sankoch`, to the `stdlib` list above:

  ```cyml
  [deps.chitra]
  git = "https://github.com/MacCracken/chitra.git"
  tag = "1.4.2"
  modules = ["dist/chitra.cyr"]
  ```

  chitra 1.4.2 needs sankoch 2.9.0 or later, the stdlib's leaf since cyrius 6.7.19. If your
  manifest followed mabda 4.5.4, take its `[deps.sankoch]` (tag 2.8.9) out: chitra 1.4.2 does not
  compile beside that one.

  A PNG / JPEG load is held to a decoded-bytes budget, its RGBA8 output (width x height x 4):
  256 MiB by default, which fits an 8192 x 8192 texture. A larger image is refused with
  `GPU_ERR_IMAGE_DECODE` before it is decoded, and the reason names the budget; change it with
  `gpu_image_set_max_decoded_bytes(n)` (`n` <= 0 restores the default). The decode's memory is
  returned when the load ends (4.5.3; before, every load kept its pixels and working buffers).

- **logind surface delegation** (`gpu_surface_configure_native_logind`,
  gated on `#ifdef MABDA_LOGIND`) — build with `-D MABDA_LOGIND`, add
  the `samvada` dbus client, and call `samvada_native_init()` once before
  `gpu_surface_configure_native_logind` (pure-Cyrius dbus — no C shim, no
  libsystemd; mabda never initializes samvada itself):

  ```cyml
  [deps.samvada]
  git = "https://github.com/MacCracken/samvada.git"
  tag = "1.1.2"
  modules = ["dist/samvada.cyr"]
  ```

- **KTX2 Zstandard / ZLIB supercompression** (4.5.0; `gpu_texture_load_ktx2` on a file with
  `supercompressionScheme` 2 or 3). There is no define, and mabda never names sankoch: you bring
  the decoders. Add `sankoch` to the `stdlib` list above (a stdlib leaf; a PNG / JPEG build
  already has it), `include "lib/sankoch.cyr"`, and register its decoders once before loading:

  ```cyrius
  gpu_ktx2_set_zstd_decoder(&zstd_decompress);          # scheme 2
  gpu_ktx2_set_zlib_decoder(&zlib_decompress_capped);   # scheme 3
  ```

  A scheme with no decoder registered is refused with `GPU_ERR_FORMAT_UNSUPPORTED`, and the
  reason names the call. BasisLZ (scheme 1) is refused either way. A supercompressed file whose
  levels decode past 1 GiB is refused with `GPU_ERR_OUT_OF_MEMORY` before anything is created
  (a decompression-bomb guard). Raise the limit with `gpu_ktx2_set_max_decoded_bytes(n)` if
  you load larger textures.

Then `cyrius deps` fetches the tag into the dep cache under
`~/.cyrius/deps/mabda/<tag>/` and copies the bundle into `lib/mabda.cyr`.

### Only the block compressors

A program that compresses textures on the CPU, and does nothing with a graphics card, takes the
bundle `dist/mabda-blocks.cyr` (4.6.0). It has `mabda_bc1_encode` to `mabda_bc7_decode`,
`mabda_bc_encode` / `mabda_bc_decode`, the `MABDA_TEXFMT_*` ids with the calls about sizes, and the
`GPU_ERR_*` codes. It is some 160 KB of source, where `dist/mabda.cyr` has 3 MB, and it builds for
Windows without a warning. Of the `[deps.mabda]` table above only the last line is another:

```cyml
modules = ["dist/mabda-blocks.cyr"]
```

For BC7 there are three efforts: `mabda_bc7_encode` takes the whole search, which a finished game
wants, and `mabda_bc7_encode_effort(src, src_len, width, height, src_pitch, dst, dst_len, effort)` takes
`MABDA_BC7_ALL` (the same), `MABDA_BC7_FEW` (about a tenth of the time) or `MABDA_BC7_ONE` (a
seventeenth). Any number of threads may encode at once: give each whole rows of blocks, as the comment
on `mabda_bc7_encode` says, and the blocks are those of one call.

`dist/mabda.cyr` has all of it too. So a program takes one of the two, never both. `cyrius deps`
sees to that for the libraries a program uses, because it takes a dependency named `mabda` once:

- mabda stands in `[deps] stdlib`: that one is used, and the small bundle is left out.
- One library wants `dist/mabda.cyr` and another `dist/mabda-blocks.cyr`: **write `[deps.mabda]`
  with `dist/mabda.cyr` into the program's own `cyrius.cyml`.** It comes before what the libraries
  ask for. Without it the library that the manifest names first decides, and if that is the small
  bundle, the build stops with `undefined function` for the first call it does not have.

## 2. Write your consumer code

Use only the `@public` API. Every non-FFI file in mabda's `src/` has
a `# @public` or `# @internal` marker on line 1:

- **`# @public`** — stable API, backend-agnostic across wgpu / native
  AMD / native NVIDIA. Same signatures on every backend. Safe.
- **`# @internal`** — FFI scaffolding (`wgpu_types`,
  `wgpu_descriptors`, `wgpu_ffi`). Will be replaced. Do not
  reference these from consumer code.

Consumer entry points look like this (the include list is
`examples/stdlib-consumer/src/main.cyr`'s):

```cyrius
include "lib/string.cyr"
include "lib/fmt.cyr"
include "lib/alloc.cyr"
include "lib/vec.cyr"
include "lib/str.cyr"
include "lib/io.cyr"
include "lib/args.cyr"
include "lib/hashmap.cyr"
include "lib/syscalls.cyr"
include "lib/chrono.cyr"
include "lib/tagged.cyr"
include "lib/fnptr.cyr"
include "lib/mmap.cyr"
include "lib/sakshi.cyr"
include "lib/dynlib.cyr"
include "lib/thread_local.cyr"   # the C launcher calls thread_local_use_foreign_tls()
include "lib/mabda.cyr"

fn mabda_main(fn_table_ptr, preinit_ptr) {
    wgpu_ffi_init_table(fn_table_ptr);       # [transitional]
    var res_tag, res = gpu_context_from_preinit(preinit_ptr);
    # ... use gpu_ctx_device, texture_from_rgba, compute_dispatch, etc.
    return 0;
}
```

The `mabda_main` name is required — the C launcher calls it by symbol.
`_cyrius_init()`, `alloc_init()` and `thread_local_use_foreign_tls()` run
inside the launcher before `mabda_main` fires.

⚠ **Keep `include "lib/thread_local.cyr"`.** Nothing on the Cyrius side
calls `thread_local_use_foreign_tls`, so without the include the object
still compiles cleanly, and the link then fails with
`undefined reference to 'thread_local_use_foreign_tls'`. The launcher has
called it since mabda 4.0.2; the example and this guide gained the
include in 4.1.3.

## 3. The C launcher [transitional]

Mabda ships a reference launcher at `deps/wgpu_main.c` (copy it into
your project's `deps/` directory). Its `main()` does exactly five things:

1. **Bring up Cyrius globals.** `_cyrius_init()` then `alloc_init()`.
   Order matters — init resets globals, alloc must come after.
2. **Declare foreign TLS.** `thread_local_use_foreign_tls()` (cyrius
   6.3.26): the glibc-hosted launcher owns `%fs`, so Cyrius thread-locals
   must not `arch_prctl` over it (that would wipe the stack canary every
   stack-protected wgpu callee reads). It runs after `_cyrius_init`, which
   resets the flag. Defined in `lib/thread_local.cyr` — hence the include
   in section 2.
3. **Pre-initialize the GPU.** `wgpuCreateInstance` (Vulkan only, with the
   SPIR-V shader-source feature) → `wgpuInstanceRequestAdapter` →
   `wgpuAdapterRequestDevice` → `wgpuDeviceGetQueue`. Packages the four
   handles into a `WgpuPreinit` struct. The device request enables the
   adapter's BC / ETC2 / ASTC texture compression, ShaderF64,
   TimestampQuery (4.5.3) and Depth32FloatStencil8 (4.6.0, for
   `MABDA_TEXFMT_DEPTH32F_STENCIL8`) features, and installs an
   uncaptured-error callback that records an error instead of wgpu-native's
   default panic (4.3.0).
4. **Build the function table** (84 slots since 4.5.2), then report the slot
   count through the weak `mabda_wgpu_launcher_slots` (4.3.0), so mabda refuses
   a call whose slot an older launcher lacks instead of reading past the table.
   Populates function pointers for every wgpu entry mabda uses. Slots 28/42/48
   (`wgpuCommandEncoderCopyBufferToBuffer` / `...ResolveQuerySet` /
   `wgpuQueueWriteTexture`) are the raw all-scalar wgpu functions, called
   directly via `fncall6` (the old "`fncall6`-plus-wgpu crash" was a
   `%fs`/TLS misdiagnosis resolved in cyrius 6.3.26; struct-packing
   retired at v4.0.2). The shims that remain:
   - `wgpu_shim_buffer_map` (slot 10) — natural 6-arg async→sync bridge
     (`wgpuBufferMapAsync` + `wgpuDevicePoll`); called via `fncall6`
   - `wgpu_shim_command_encoder_begin_render_pass` /
     `..._copy_texture_to_buffer` (slots 58/64) — genuine struct-by-value
     descriptors, packed into `WgpuBeginPassArgs` / `WgpuCopyTexToBufArgs`
   - `wgpu_shim_queue_submit_one` (slot 35) — 1-command submit; since 4.3.0
     it skips a NULL command buffer and releases the one it submits
   - `wgpu_shim_create_command_encoder` / `..._finish` (slots 26/29) —
     label-taking wrappers (wgpu v29 is sensitive to descriptor padding);
     since 4.3.0 the finish runs in an error scope and returns NULL for a
     command buffer wgpu refuses, so the submit never sees an invalid one
   - `wgpu_shim_adapter_get_info` (slot 36, 4.5.3) — `wgpuAdapterGetInfo`,
     then frees wgpu's strings (`wgpuAdapterInfoFreeMembers` takes the
     struct by value). The views point at launcher-owned copies (each at
     most 255 bytes), valid until the next call; the caller never frees them
   - `wgpu_shim_get_timestamp_period_bits` (slot 43) — the queue's timestamp
     period (nanoseconds per tick) as its f32 bit pattern; 0 for a null
     queue. Until 4.5.3 it returned 1.0 for every queue
   - `wgpu_shim_request_adapter` / `wgpu_shim_request_device` (slots 1/2)
     and `wgpu_shim_device_poll` (slot 39) — callback-struct simplifiers
   - `wgpu_shim_render_pass_set_viewport` (slot 70, six floats),
     `wgpu_shim_pop_error_scope` / `wgpu_shim_take_uncaptured_error`
     (slots 74/75, the error channel), `wgpu_shim_instance_create_surface_wayland`
     (slot 78, a chained descriptor), `wgpu_shim_surface_get_capabilities`
     (slot 79, frees wgpu's arrays by value) and `wgpu_shim_debug_op`
     (slot 80, labels by value) — the render tier's shims (4.3.0). Since 4.6.0
     slot 80 also sets the number of the stencil, for
     `gpu_render_pass_set_stencil_reference`; an older copy of the launcher
     refuses that one call (`GPU_ERR_FFI_SYMBOL`)
   - `wgpu_shim_create_shader_module_spirv` (slot 66) — the raw-SPIR-V
     passthrough creator. wgpu-native v29.0.1.1 has no passthrough device
     feature, so `gpu_wgpu_spirv_passthrough_supported` always answers 0,
     and since 4.5.3 the Cyrius wrapper returns 0 without calling the slot.
5. **Call `mabda_main(fn_table_ptr, preinit_ptr)`**, passing a null
   preinit pointer when step 3 failed. Since 4.5.3 it first prints which
   step failed on stderr (see "Debugging tips").

## 4. Build it

The consumer has no entry point of its own, so it is compiled as an
**object** and linked with the launcher and wgpu-native. `cyrius build`
is not the build: `cyrius build src/main.cyr <out>` makes a standalone ELF
that never links the launcher and never calls `mabda_main`, so it exits 0
and prints nothing. `cyrius check src/main.cyr` is fine as a compile-only
check.

From the project root:

```sh
# First time only:
cyrius deps                                   # resolve [deps.mabda] into lib/
mkdir -p deps build
cp <mabda>/deps/wgpu_main.c <mabda>/deps/fetch-wgpu.sh deps/
sh deps/fetch-wgpu.sh                         # wgpu-native into deps/wgpu-native/
gcc -c deps/wgpu_main.c -Ideps/wgpu-native/include -o deps/wgpu_main.o

# Every build:
printf 'object;\n' | cat - src/main.cyr | cycc > build/my-app.o
objcopy -L memcpy -L memset -L memchr -L strlen -L strchr -L strstr \
        -L memeq -L atoi -L print_num -L println build/my-app.o
gcc deps/wgpu_main.o build/my-app.o deps/wgpu-native/lib/libwgpu_native.a \
    -lpthread -ldl -lm -o build/my-app
./build/my-app                                # needs a GPU with a Vulkan driver
```

- **`fetch-wgpu.sh` unpacks next to itself** (into `deps/wgpu-native/`),
  whatever the working directory. `wgpu_main.c` includes
  `wgpu-native/include/webgpu/*.h` relative to itself.
- **`printf 'object;\n' | … | cycc`** is the object-mode compile. Run it
  from the project root: `lib/` resolves relative to the working directory.
- **The `objcopy -L …` step is required, even though the link succeeds
  without it.** The Cyrius stdlib defines its own GLOBAL `memcpy`, `strlen`,
  `strstr`, …, and those interpose glibc's for the whole process.
  wgpu-native and the Vulkan driver then call the Cyrius versions, which
  crashed Mesa's adapter enumeration when `strstr` was missed (CHANGELOG
  2.4.2). The list is mabda's Makefile `LOCALIZE_FLAGS` plus `print_num` /
  `println`, as its `build/%.o` rule applies.

The same recipe as Makefile rules (recipe lines start with a tab):

```make
LOCALIZE = -L memcpy -L memset -L memchr -L strlen -L strchr -L strstr \
           -L memeq -L atoi -L print_num -L println

deps/wgpu_main.o: deps/wgpu_main.c
	gcc -c $< -Ideps/wgpu-native/include -o $@

build/my-app.o: src/main.cyr
	@mkdir -p build
	printf 'object;\n' | cat - $< | cycc > $@
	objcopy $(LOCALIZE) $@

build/my-app: build/my-app.o deps/wgpu_main.o
	gcc deps/wgpu_main.o build/my-app.o \
	    deps/wgpu-native/lib/libwgpu_native.a \
	    -lpthread -ldl -lm -o $@
```

**Notices.** If you pass the program on, it has to carry the notices of three parts of mabda that are
from others: [`LICENSE-DIRECTXTEX`](../LICENSE-DIRECTXTEX), [`LICENSE-MESA`](../LICENSE-MESA) and
[`LICENSE-LLVM`](../LICENSE-LLVM), in its documentation or beside it. All three are assets of each release. With
`dist/mabda-blocks.cyr` it is the first alone. *License* in the [`README`](../README.md#license) says what is
from whom.

See `examples/stdlib-consumer/` in the mabda repo for a complete
project. mabda's `make example-link` compiles and links it this way
(without running it) as part of `make test-all`.

## 5. When the wgpu path retires (and what stays)

The native Cyrius backends did **not** replace the wgpu path — v3.0
added native AMD *alongside* wgpu, v4.0 added native NVIDIA. As of the
v4.6.0 baseline the wgpu launcher (`deps/wgpu_main.c`), wgpu-native,
the `wgpu_ffi_init_table` bootstrap, and your libC link are all still
in the tree and still the cross-vendor default. Retirement happens
**per vendor**, and only once that vendor's native backend is in
production:

- **AMD-on-wgpu — deprecated at v4.0.1.** Still works: a
  `gpu_context_from_preinit` context on an AMD adapter warns once and
  continues. Build with `-D MABDA_AMD_WGPU_STRICT` to turn the
  warning into a hard reject once you've moved to the native AMD
  backend (`gpu_context_new_native`). Actual retirement is deferred.
- **NVIDIA-on-wgpu — slated to deprecate at v5.0**, in favor of the
  native NVIDIA backend (`gpu_context_new_native_nvidia`, shipped
  v4.0).
- **The C launcher / wgpu binding itself — leaves the tree at v5.1**,
  after both native paths are in production. That is when
  `deps/wgpu_main.c`, `deps/wgpu-native/`, the
  `wgpu_ffi_init_table(fn_table_ptr)` line, the launcher compile, object
  build and `gcc` link steps, and the libC dependency finally go away
  and a wgpu-free consumer becomes pure Cyrius.

To move off the wgpu launcher today (native AMD or NVIDIA), you skip
the C launcher entirely and call the native entry points directly —
`gpu_context_new_native()` (AMD, amdgpu DRM/GFX9) or
`gpu_context_new_native_nvidia()` (NVIDIA, nouveau DRM/SM75) — instead
of the launcher's `gpu_context_from_preinit(preinit_ptr)`. The
constructor you call picks the backend; no build flag does
(`MABDA_BACKEND_KIND`, in `src/backend.cyr`, is a runtime variable that
only `gpu_context_from_preinit` reads, and a `-D` define cannot set it).

**What stays, on every backend:**

- Your `src/main.cyr` source, unchanged
- The `texture_from_rgba(device, queue, rgba_ptr, width, height,
  label)`, `compute_dispatch(device, queue, cp, bind_group, dims_xyz)`,
  `render_pipeline_create_simple(device, module, color_format)` API —
  identical signatures across wgpu / native AMD / native NVIDIA
- The `mabda_main` entry point when using the wgpu launcher

The `examples/stdlib-consumer/` project is the regression test: if it
still compiles against the current mabda tag, the contract held.

## Compiler diagnostics

Compiling the bundled `dist/mabda.cyr` with `cycc` (or `cyrius build`)
emits no `undefined function` diagnostics. The wgpu function-table
slots are globals populated by the C launcher at runtime and called
through `fncallN` — they are not undefined fn references. A reachable
undefined function has been a hard compile error since cyrius 6.3.2,
so any `undefined function` diagnostic against the bundle is a bug;
please file it at
[github.com/MacCracken/mabda/issues](https://github.com/MacCracken/mabda/issues).

## Debugging tips

- If `gpu_context_from_preinit` returns an error, the launcher's GPU
  pre-init failed: `main()` still calls `mabda_main`, with a null preinit
  pointer, when instance creation, the adapter request or the device
  request fails, and mabda reports `GPU_ERR_ADAPTER_NOT_FOUND` whichever
  step it was. Since 4.5.3 the reference launcher prints the failing step
  on stderr (`wgpu_main.c: GPU pre-init failed: ...`) and, for a failed
  adapter or device request, wgpu's own reason
  (`wgpu_main.c: requestAdapter failed (status N): ...` /
  `requestDevice failed`). The reference launcher asks for the Vulkan
  backend only (`extras.backends = WGPUInstanceBackend_Vulkan` in
  `preinit_gpu`), so a host with no Vulkan driver gets no adapter.
  `WGPU_BACKENDS=...` does not change that (the pinned `libwgpu_native.a`
  has no `WGPU_BACKEND*` environment lookup); edit `extras.backends` in
  your copy of the launcher instead.
- If you get a `Shader not provided` panic from wgpu-native, check
  that `WGPU_STYPE_SHADER_SOURCE_WGSL` is `0x02` in your FFI
  constants — mabda's v2.0 tree shipped with the wrong value and was
  silently compiled. Fixed in v2.1.0.
- GPU timestamps need a device created with `TIMESTAMP_QUERY`. The
  reference launcher requests it when the adapter has it (4.5.3; before,
  it never did, so `gpu_timestamps_new` refused on every adapter). A copy
  of an older launcher needs that edit. Mabda's
  `gpu_timestamps_supported(device)` checks `wgpuDeviceHasFeature`,
  not `wgpuAdapterHasFeature` — the distinction matters — and
  `gpu_timestamps_new` refuses a device without the feature. Resolved
  timestamps are raw ticks: multiply by the queue's period
  (`gpu_timestamps_period_bits`, an f32 bit pattern of nanoseconds per tick).
  Timing a frame's passes (4.5.8) needs nothing more of the launcher; see
  *Timing passes on the card* in [`guides/usage.md`](guides/usage.md).
- If a surface configured via `surface_state_new` misbehaves on
  < 2.3.0, you're hitting the HIGH-1 shadow bug fixed in 2.3.0.
  Bump your mabda tag to 2.3.0 or later. See
  [`docs/audit/2026-04-19-audit.md`](audit/2026-04-19-audit.md).

## Security

Mabda runs a security audit each P(-1) / release pass; the dated
findings + remediation records live in
[`docs/audit/`](audit/), one `YYYY-MM-DD-*audit.md` file per pass, so the
newest date is the current record (the `2026-04-19-audit.md` pass
referenced above is the older 2.3.0 stdlib-candidate record, retained for
history). Every HIGH / MED
finding lands with a regression assertion in the relevant
`tests/tcyr/*.tcyr` domain suite. See
[`SECURITY.md`](../SECURITY.md) for the reporting policy.
