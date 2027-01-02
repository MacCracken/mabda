# Issue: DirectXTex's notice is missing beside its BC7 tables — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.6.0** (2027-01-01), all four points: `LICENSE-DIRECTXTEX`, the same text at the tables in `src/texture_bc7.cyr`,
so that every bundle with them has it, the README, and the release's assets. *Not checked* below asks for one more look: it found a few tables and
rules from Mesa in five files (`LICENSE-MESA`) and three sequences from LLVM (`LICENSE-LLVM`), which have their notices the same way. The register
names and the numbers of the formats, which the filing names, are numbers alone and need none. `make check-bundles` refuses a bundle that lacks a
notice.
**Filed:** 2027-01-01, from zugot, while its recipe for mabda was checked.
**Placement:** the head of `src/texture_bc7.cyr`, one new file, `README.md`. No code.
**Severity:** **Low.** Nothing computes wrong. It is a condition of a license.
**Affects:** mabda 4.5.0 to 4.5.8 (read at `f8e6166`), and what carries it: `dist/mabda.cyr`, the release's source
archive, and `lib/mabda.cyr` of cyrius. `dist/mabda-wlclient.cyr` has no BC7 in it.

## Summary

`src/texture_bc7.cyr` says that its partition and anchor tables are taken as data from Microsoft's DirectXTex
(`BC6HBC7.cpp`, `g_aPartitionTable` and `g_aFixUp`), under the MIT license. That license has one condition: its copyright
line and its permission notice go along with every copy. Neither is anywhere in mabda: no file of the tree, of a bundle or
of a release has the words "Permission is hereby granted".

Checked: all 320 entries of `_bc7_init` that hold partitions and anchors (0 to 319) equal DirectXTex's, packed. Whether 320
numbers are a "substantial portion" can be argued. Carrying the notice costs 21 lines and ends the question.

## The request

1. **A file `LICENSE-DIRECTXTEX`** beside `LICENSE`, with the text below. dhvani and shabda do the same for the CMU
   dictionary, in `LICENSE-CMUDICT`.
2. **The same text as a comment in `src/texture_bc7.cyr`**, above `_bc7_init`. `cyrius distlib` keeps comments, so it is then
   in `dist/mabda.cyr`, and in `lib/mabda.cyr` of cyrius at its next fold. Who takes the bundle alone never sees a file
   beside it. The bundle of the block compressors that is asked for
   ([request](2026-12-31-the-block-compressors-as-a-bundle.md)) gets it the same way.
3. **Two sentences in `README.md`**: what is from DirectXTex, and that a program built with `src/texture_bc7.cyr` has to have
   the notice in its documentation or beside it.
4. **The release** lists the file as an asset and in `SHA256SUMS`, as dhvani's does. zugot's recipe can then install it.

## The text

From `LICENSE` in `github.com/microsoft/DirectXTex`, `main`, read on 2027-01-01:

```
MIT License

Copyright (c) Microsoft Corporation.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE
```

## Not checked

Whether mabda holds anything else that is not its own. Two places say where their numbers come from: the register names and
addresses in `src/backend_native_shaders.cyr` (Mesa's `gfx9.json`), and the numbers of the formats in `src/asset_format.cyr`
(`vulkan_core.h`). Both are numbers that the hardware and a standard fix. One look at whether more than that came along
would be good while the notice is added.
