# Request: BC7 with less than the whole search, and in several threads — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.6.0** (<<DATE>>): `mabda_bc7_encode_effort` with `MABDA_BC7_ALL`, `_FEW` and `_ONE`, as
proposed, and `mabda_bc7_encode` writes the bytes it wrote. The state of a block is on the stack. What the filing left open: the tables
are published once, with a release, so threads that start cold are right too, and the limit of FEW is mabda's own (12 a texel, so 192 for a
whole block, as in the patch). CPU: `tests/tcyr/texture_bc7.tcyr`, `texture_bcn.tcyr`, `texture_threads.tcyr`. <<CARD>> The last one also ran fifty
times on an aarch64 and a riscv64 machine, the only ones that could show the order of two stores.
**Filed:** 2026-12-31, from hada 0.7.0 (`hada/docs/development/plan.md` §5, T1 and T1b).
**Placement:** the @public `mabda_bc7_encode` and the block search behind it (`src/texture_bc7.cyr`), and one argument of
`_bc_encode_image` (`src/texture_bcn.cyr`).
**Severity:** **Low.** Nothing is wrong: the encoder's comment says that one thread at a time may call it.
**Affects:** mabda 4.5.0 to 4.5.8. Read and run at 4.5.8 (`238ebf3`) with cyrius 6.8.7, on anshan.

## Summary

hada turns images into the textures of a game, with every mipmap. Two things are in its way:

1. **There is only the whole search.** That is right for a finished game and slow for daily work. A picture of 512 x 512
   takes 17 s on one core of a Ryzen 7 5800H (a load of 12), for a gain of 0.4 to 0.8 dB over a search of few modes
   ([hada's ADR 0004](https://github.com/MacCracken/hada/blob/main/docs/adr/0004-bc-formats-and-three-efforts.md)).
2. **Threads can't share the work.** The state of a block is in three globals (`_bc7_best`, `_bc7_best_cfg`,
   `_bc7_polishing`). When four threads take turns with the rows of one picture, some 3,000 of its 4,096 blocks are other
   ones than with one thread, and other ones each time: 3,052 in one run and 3,240 in the next
   ([the program](2026-12-31-bc7-with-an-effort-and-in-threads.cyr)).

## What hada does without it

It calls `_bc7_init`, `_bc7_cand`, `_bc7_part_errs` and `_bc7_top_parts`, which aren't public, and sets `_bc7_best`
itself. And it starts processes in the place of threads. On Windows there are none, so one core does all of it.

## The request

- **`mabda_bc7_encode_effort(src, src_len, width, height, src_pitch, dst, dst_len, effort)`**, with an effort of
  `MABDA_BC7_ALL` (every mode, and the winner fitted once more), `MABDA_BC7_FEW` (modes 6, 5 and 4, and modes 1 or 7 with
  their two best partitions where the block is still off by more than a mean square of 4) or `MABDA_BC7_ONE` (mode 6
  alone). `mabda_bc7_encode` stays as it is, and so do its bytes. The names are only a proposal.
- **The state of a block on the stack**, so that several threads can encode different rows at once.

[A patch](2026-12-31-bc7-with-an-effort-and-in-threads.patch) does both (`git apply`). `_bc7_cand` takes a pointer to the
best error and its configuration. `_bc7_fit`, `_bc7_encode_mode_v`, `_bc7_encode_block_v` and `_bc_encode_image` get one
more argument with a default, so no other caller changes.

## Tried

With the patch, at 4.5.8 with cyrius 6.8.7 on anshan (a Ryzen AI 9 HX PRO 370, a load of 10), a made-up picture of
256 x 256:

| Effort | One thread |
|---|---:|
| ALL | 0.99 to 1.3 s |
| FEW | 0.11 s |
| ONE | 0.06 s |

- **The same bytes.** ALL gives those of the encoder without the patch. 0 of 4,096 blocks differ with four threads.
- **FEW and ONE** give what hada makes with the four functions above, for an opaque picture and one with transparency.
  That was compared with cyrius 6.7.24, which hada is pinned to.
- **`texture_bc7.tcyr`, `texture_bcn.tcyr` and `asset_load.tcyr`** pass: 82, 233 and 812 checks. No other suite, and none
  of the programs for the card, was run.

## Still to look at

- **The table.** `_bc7_init` fills it when it is first needed. Here one thread had filled it before the others began. Two
  that fill it at once write the same values, but that one of them never reads it half full wasn't looked at.
- Whether the limit for FEW (`_BC7_FEW_OFF`, 192 over the 48 values of a block) belongs to mabda or to whoever calls.
