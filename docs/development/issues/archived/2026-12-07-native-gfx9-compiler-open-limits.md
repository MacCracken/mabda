# Native GFX9 compiler: the open limits (SPIR-V that wgpu runs, which the in-tree compiler refuses) — RESOLVED

**Status:** ✅ **RESOLVED in mabda 4.6.0** (2027-01-01). The refused shapes below compile, on native
AMD and on native NVIDIA. Three of the five optimizations are taken. The other two are written, and off: the counted waits
(`GFX9_OPT_COUNTED_WAITS`) and the offset field (`LOWER_OPT_OFFSET`) made no difference that the bench can show. Two shapes of the access-chain row stay refused, each with a code and a
reason of its own, because no mabda call could supply them on any backend: a push-constant block (`LOWER_ERR_PUSH_CONSTANT`, 41) and any block but the
first of an array of blocks (`LOWER_ERR_BUFFER_ARRAY`, 42). What the compilers lack beyond this file is
[a new issue](../2027-01-01-what-the-native-compilers-still-refuse.md). CPU: each row is a kernel in
`tests/spirv/control_flow/`, and `make check-spirv-sim` runs them on two simulated cards. Hardware:
`make test-native-spirv-control-flow-e2e` on the Cezanne and `make test-nvidia-spirv-compute-e2e` on the TU116, which
also ran the kernels of 4.5.5 for the first time.
**As filed:** a tracker, not a defect report: every item below fails loud at
`gpu_shader_module_create_spirv` (the module handle is 0 and `gpu_last_shader_error()` /
`gpu_shader_error_name()` say why) or is an optimization not taken. Six rows closed in 4.5.5
(2026-12-22), and five were added there.
⚠ Until 4.5.5 this file also said that nothing here miscompiles. The access-chain row was wrong:
the three-index forms were refused, but a two-index chain into a nested struct, a matrix or
block 0 of an array of blocks compiled and could address the wrong bytes (CHANGELOG [4.5.5]).
**Filed:** 2026-12-07, in the 4.5.3 audit (finding #360). The compiler's source comments pointed
these limits at "roadmap.md named limits", at "N.8" and at the archived
`docs/archive/punchlists/3-2-punchlist.md`, and none of those tracks them: the roadmap never had
such a section, N.8 shipped (3.2.8) without them, and the punchlist is archived with its F.7f.8
follow-ups still open. The comments point here now.
**Placement:** `src/spirv_lower.cyr`, `src/gfx9_isel.cyr`, `src/gfx9_regalloc.cyr`,
`src/gfx9_waitcnt.cyr`, `src/gfx9_compile.cyr`, `src/gfx9_encode.cyr`; `src/sm75_isel.cyr` for the
two SM75 rows.
**Severity:** none on its own (each is loud or an optimization). **Affects:** native AMD
(gfx90c, the Cezanne); the items marked *shared* are in the lowering, so native NVIDIA (SM75)
refuses them too.
**Scheduling:** v4.6.0 (the maintainer, 2027-01-01: "all mabda filed issues"). The roadmap says what stays refused after it.

## Refused today

Each was checked on 2026-12-22 (mabda 4.5.5, cyrius 6.8.0) by compiling a kernel through
`_native_compile_spirv_isa` and `sm75_compile_spirv` (the code is what `gpu_last_shader_error()`
returns), or read from the code where noted.

| Construct | Refused with | Where / why |
| --- | --- | --- |
| `if (c) break;` with a divergent `c`, as glslang writes it: a then-block that only branches to the loop's merge | `GISEL_ERR_UNSTRUCTURED_CF` (-105); SM75 compiles it | A divergent if's then-block may end at its merge, its else's merge or the loop's latch, not at the loop's exit: that needs the lanes taken out of the loop's EXEC from inside the if. The direct form, `OpBranchConditional %c %exit %latch` with no selection, compiles (`loop_break`). |
| A divergent loop whose header is also another construct's merge block | `GISEL_ERR_UNSTRUCTURED_CF` (-105); SM75 compiles it | The label would have to restore one region's EXEC and save the loop's. glslang puts a block between two loops. |
| `OpConvertFToU` of an **f64**, and a **vector** int / float conversion (`OpConvertFToU`, `FToS`) | `MIR_ERR_UNSUPPORTED_TYPE` (-21); a vector `FToS` is `MIR_ERR_UNSUPPORTED_OP` (-20) | No op converts an f64 to a u32; the conversions are scalar. *Shared.* |
| `OpConvertUToF` to f64 (`f64(u32)`) on **SM75** | `SM75_ERR_BAD_OPERAND` (-133); GFX9 compiles it | It looks like the existing `I2F64` record without its signed bit; that encoding has not been checked against `nvdisasm`. |
| Float compares of **vectors** (`OpFOrd*`, `OpFUnord*`), and a vector `OpSelect` | `MIR_ERR_UNSUPPORTED_TYPE` (-21) | Scalar operands and results only. *Shared.* |
| A bool `OpPhi` (or a bool-vector component, or a select value) fed by an **integer compare** | `CMP_ERR_UNALLOCATED_OPERAND` (-89) | An integer compare's result lives in SCC / VCC, not a register. glslang's short-circuit `&&` / `\|\|` with a non-trivial right side emits this shape. Before 4.5.3 it compiled to a constant false (#412 / #331). Compiling it needs the compare materialized as a 0/-1 mask before the branch (an `ISELECT` over constant value ids; on a back edge, ahead of the `COND_BRANCH`). SM75 also refuses a branch on such a phi (`SM75_ERR_BAD_OPERAND`). |
| An integer compare of two constants neither of which is an inline constant (one of them folded, say) | `CMP_ERR_TWO_LITERALS` (-74); SM75 compiles it | The lowering folds the ALU ops over two constants, not the compares. |
| `OpAccessChain` other than two indices into member 0 of a bound block, the element a scalar or a vector: deeper nesting (three or more indices, an array of structs or matrices), a non-zero member, a non-pointer result; a **RowMajor** matrix column; any block but the first of an **array of blocks** (`bufs[i].b`, i not the constant 0: each block is its own binding); or a base that is not a bound buffer (a `StorageBuffer` / `Uniform` variable with a `Binding`): a push-constant block, a `Workgroup` / `Private` variable, an `Input` variable (`gl_GlobalInvocationID.x` as a chain; load the vector and extract instead) | `MIR_ERR_BAD_ACCESS_CHAIN` (-23) / `MIR_ERR_UNSUPPORTED_*` | `_spirv_lower_access_chain`. Member 0's own type decides what the index steps over since 4.5.5 (`_spirv_chain_step`); the base check is 4.5.3 (#315). *Shared.* |
| A block whose member 0 is not at byte 0: `OpMemberDecorate %S 0 Offset N`, N != 0 (GLSL `layout(offset = 16)`, an HLSL packoffset) | `LOWER_ERR_MEMBER_OFFSET` (-39) | The access chain addresses from the block's start: std430 is assumed, as for `ArrayStride` (`LOWER_ERR_ARRAY_STRIDE`). Before 4.5.3 the Offset was never read and the kernel addressed N bytes low (#316; `_spirv_check_member_offsets`). *Shared.* |
| A block with more than 64 `OpPhi`s (`LOWER_PHI_EDGE_MAX`), or more than 130 `OpLine` / `OpNoLine` among them (`LOWER_PHI_LINES_MAX`); a module with more than 8 `NonSemantic.*` imports (`LOWER_NS_SETS_MAX`) | `LOWER_ERR_CONTROL_FLOW` (-26) / `LOWER_ERR_EXT_SET` (-29) | Bounds (code read). The phi scan runs once per branch into a block and its copy tables hold 64 (#333, #328); the debug lines it steps over are capped the same way (#329); the ext-set check keeps the NonSemantic import ids in an 8-entry table (#329). *Shared.* |

## Optimizations not taken (the code is correct today)

- **Per-load `vmcnt` counts.** `gfx9_waitcnt` waits `vmcnt(0)` before the first use of any
  outstanding load, and before every branch since 4.4.0 (HIGH-1): never under-waits, sometimes
  over-waits.
- **The FLAT immediate offset.** A constant `OpAccessChain` index is copied into a VGPR
  (`v_mov_b32`); the FLAT instruction's offset field could carry it instead.
- **Integer inline constants -1..-16.** A MIR constant or immediate carries them zero-extended
  (0xFFFFFFF0..0xFFFFFFFF), so `gfx9_inline_int` returns the literal code: one dword longer in a
  VOP1 / VOP2 / SOP2, and a VOP3 copies it into a VGPR first. If mapped to 193..208, only for 32-bit
  operand slots: a 64-bit slot sign-extends an inline integer.
- **The 1/(2*pi) inline code (248, GFX8+).** `gfx9_inline_float` does not map 0x3E22F983, so that
  constant is a literal.
- **Two literals in one 2-source VOP3.** `_emit_vop3_2src` has one scratch VGPR, so it refuses
  (`CMP_ERR_VOP3_LITERAL`). Lowering never produces this (an integer op over two constants is
  const-folded, an f64 constant goes into a register pair first): a backstop.

## Closed in 4.5.5

Checked on the CPU: each kernel compiles, its ISA is checked, and its lanes come out right in a
simulation of both ISAs. ⚠ None has run on the Cezanne or on an NVIDIA card yet; the kernels are in
the control-flow corpus, so the next `make test-native-spirv-control-flow-e2e` and
`make test-nvidia-spirv-compute-e2e` run them.

- **A FLAT access with a uniform operand**: `o[WorkgroupId.x] = v`, `a[WorkgroupId.x + 3]`, and a
  uniform value stored (`o[lid.x] = WorkgroupId.x + 9`), all `CMP_ERR_FLAT_NONVGPR` (-78) on GFX9
  while SM75 compiled them. isel copies the operand into a VGPR ahead of the access
  (`_gisel_flat_srcs`; the `flat_uniform_*` kernels).
- **`OpConvertFToU` from f32** (WGSL `u32(f)`), `MIR_ERR_UNSUPPORTED_OP` (-20) on both back ends: it
  is the unsigned-division macro's `MIR_OP_CVT_U_F32`, `v_cvt_u32_f32` and `F2I.U32` toward zero
  (the `cvt_f_to_u` kernel). *Shared.*
- **Ordered compares of f32** (`OpFOrd*`), `MIR_ERR_UNSUPPORTED_TYPE` (-21) on both: the operands are
  widened to f64 (exact for every f32, a NaN stays one) and take the f64 compare (`cmp_f32`,
  `cmp_f32_nan`). A native f32 compare (`v_cmp_*_f32`, `FSETP`) would save two converts; it is an
  optimization, and SM75 has no FSETP encoder yet. *Shared.*
- **Unordered compares** (`OpFUnord*`, f32 and f64), `MIR_ERR_UNSUPPORTED_OP` on both: the opposite
  ordered compare with its mask inverted (`cmp_f32_unord`). glslang writes a plain `a != b` as
  `OpFUnordNotEqual`. *Shared.*
- **f32 GLSL `Ldexp`**, `MIR_ERR_UNSUPPORTED_TYPE` on both: widened, `Ldexp` in f64, narrowed
  (`ldexp_f32`). *Shared.*
- **`OpCompositeConstruct` with a vector operand** (`vec4(v3, 1.0)`), `MIR_ERR_UNSUPPORTED_OP` on
  both: the vector gives its own components (`construct_vec_operand`). *Shared.*

## Closed in 4.5.3 (why some old comments no longer apply)

- f32 +0.0 is the inline code 128: `clamp(x, 0.0, 1.0)` and `fma(a, b, 0.0)` compile (#352).
- f32 constants outside the inline set in the 3-source VOP3s are copied into a VGPR by the
  lowering: the f32 division macro (#354) and GLSL `Fma` / `FClamp` (#413). The VOP3 3-source
  literal limit the old comments pointed at is closed for every lowered path.
- A select reading two different SGPRs (the constant bus) gets a copy (#355).
- A uniform value that lives in a VGPR (a float or conversion result, `int(float(wgid.x))`, or a
  uniform select's `v_cndmask`) read by a SALU op or a uniform compare: isel copies it into an SGPR
  with `v_readfirstlane_b32` (`_gisel_salu_srcs`); it was `CMP_ERR_BAD_SALU_OPERAND` (#1018).
- f64 GLSL `Floor` is `v_floor_f64`, and the GFX9 lowering turns an f64 `FClamp` into
  `v_max_f64` + `v_min_f64`; both were `GISEL_ERR_UNSUPPORTED_OP` (#1019).
- GLSL `FMin` / `FMax` / `FAbs` whose operands are all constants, a reversed shift of a constant
  or SGPR value (`1u << lid`, `0x80000000u >> lid`), and a divergent compare whose second operand
  is an SGPR (`lid < wid * 64u + 32u`): a VOP2 / VOPC operand slot that must be a VGPR is filled
  through the scratch VGPR, or the compare's operands swap; they were `CMP_ERR_NO_VGPR_OPERAND` /
  `CMP_ERR_FLAT_NONVGPR` (#353, #1019).
- An f64 `OpConstant` converted by `OpConvertFToS` / `OpFConvert` goes into a VGPR pair first; it
  was `CMP_ERR_VOP3_LITERAL` (#318).
- Debug information lowers to nothing: `OpLine` / `OpNoLine` (in a body, and between a block's
  `OpLabel` and its `OpPhi`s, where the phi scan steps over them) and the `OpExtInst`s of a
  `NonSemantic.*` set (glslang `-g` / `-gV`, spirv-opt). They were `MIR_ERR_UNSUPPORTED_OP` /
  `LOWER_ERR_EXT_SET`; a kernel now compiles to the same program with or without them (#329, the
  `loop_lcg_dbg` control-flow kernel). *Shared.*

## The archived punchlist's open items

`docs/archive/punchlists/3-2-punchlist.md` (archived, left unedited) still shows two items open:

- **F.7f.8 follow-ups** (:1075): vector `OpSelect` is a row above. Its unordered `OpFUnord*` and f32
  float compares shipped in 4.5.5, and its fourth item, `OpSelect` on a non-`OpFOrd*` condition,
  earlier (an integer-compare condition in v4.1.0 / v4.4.0, `MIR_OP_ISELECT`).
- **N.8 VOP3 literal materialization** (:692): the 2-source half shipped in N.8a (the scratch
  VGPR); the 3-source half is closed by the 4.5.3 lowering copies above.
