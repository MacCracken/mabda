# What the native SPIR-V compilers still refuse

**Status:** open. A list, not a defect: nothing here gives a wrong value. Each row is refused at
`gpu_shader_module_create_spirv`: the module is 0, and `gpu_last_shader_error()` / `gpu_shader_error_name()` say why.
**Filed:** 2027-01-01, at the end of 4.6.0, which closed the
[tracker of 2026-12-07](archived/2026-12-07-native-gfx9-compiler-open-limits.md). That one listed what the compilers lacked beside
wgpu for the shapes that they already knew. This one lists what was met while its rows were repaired.
**Placement:** `src/spirv_lower.cyr` for all rows but the nesting, which is in `src/gfx9_isel.cyr`; `src/backend_native.cyr` and
`src/sm75_compile.cyr` for the limit of 256 ids.
**Scheduling:** none. The maintainer places it, or a consumer asks for a row.
**Severity:** none on its own. wgpu runs all of it.
**Affects:** native AMD (GFX9) and native NVIDIA (SM75) alike, but for the nesting.

Every row was tried on 2027-01-01 with a small GLSL kernel, through glslang and `spirv-opt -O --compact-ids`, in both compilers,
but for the two that say so.

## A kernel that is too large

| What | Code | What it takes |
|---|---|---|
| **A module of more than 256 ids** | `CMP_ERR_TABLE` (-85) | `NATIVE_SHADER_CAP_IDS` sizes the tables of types, constants, decorations and builtins. They lie on the stack, 120 KB of it with the others. MIR's own limit of 1,024 values (`MIR_MAX_CAP_IDS`) is the next one and has to grow with it |
| A variable or a whole value of more than 64 scalars (`uint t[65]`) | `LOWER_ERR_VAR_SIZE` (-43) | Variables live in registers, one for each scalar, and an index that is a value becomes a compare and a select for each element. More needs indexed registers or scratch memory |
| More live values than the card has registers | `RA_ERR_VGPR_OVERFLOW` (-51), `SM75_ERR_REG_OVERFLOW` (-135) | Spilling, so scratch memory too |
| On AMD, divergent ifs and loops nested deeper than 8. Each arm of an `else if` chain counts as one | `GISEL_ERR_NESTED_SELECTION` (-102) | Each level holds a pair of scalar registers. SM75 has no such limit |

The first row is the one that real kernels meet. Of 120 random kernels of a few ifs and loops, 38 were past 256 ids as glslang writes
them, 54 after `spirv-opt -O`, and 5 after `spirv-opt -O --compact-ids`. So the guide asks for the last. Debug information counts too.

## An instruction that the compilers do not have

All `MIR_ERR_UNSUPPORTED_OP` (-20) unless the row says otherwise.

| SPIR-V | GLSL | What it takes |
|---|---|---|
| `OpSwitch` with cases | `switch` | A chain of compares, or for AMD one region for each case. With a default alone it compiles |
| `OpFunctionCall` | a function that `spirv-opt` did not put in place | Inlining in the lowering. `spirv-opt -O` does it, and a kernel cannot recurse |
| `OpMatrixTimesVector` and the other products with a matrix, `OpTranspose` | `m * v`, `m * s`, `transpose(m)` | Nothing new: multiplications and additions, or none at all |
| `OpArrayLength` | `.length()` of a buffer | The size of a binding. It is not passed today; robust buffer access on the roadmap needs it too |
| `OpAtomic*` | `atomicAdd` | The atomic loads and stores of both cards, with their waits |
| `OpVectorExtractDynamic`, `OpVectorInsertDynamic` | `(a + b)[i]` with an `i` that is a value. A vector that is a variable compiles | The compares and selects of an indexed variable |
| `OpFMod`, `OpFRem` | `mod` | `x - y * floor(x / y)` |
| `OpIsNan`, `OpIsInf` | `isnan`, `isinf` | A compare with itself, a compare of bits |
| `OpBitFieldInsert`, `OpBitFieldSExtract`, `OpBitFieldUExtract`, `OpBitReverse`, `OpBitCount` | `bitfieldExtract`, `bitCount` | One instruction each on both cards, or a few shifts |
| `OpUMulExtended`, `OpSMulExtended`, `OpIAddCarry`, `OpISubBorrow` | `umulExtended`, `uaddCarry` | A high half of a product, which the unsigned division already uses; a compare |
| GLSL.std.450 but for `Sqrt`, `Floor`, `FAbs`, `FMin`, `FMax`, `FClamp`, `Fma` and `Ldexp` | `min` of integers, `mix`, `fract`, `ceil`, `round`, `sign`, `step`, `length`, `normalize`, `cross`, `sin`, `exp`, `pow`, `inversesqrt`, `findMSB`, `packHalf2x16` ... | Most are a few instructions that exist. `sin`, `exp` and `log` need the cards' own, and a statement on how exact they are |
| `OpSelect` of a whole struct | `c ? a : b` in SPIR-V 1.4 | The select for each scalar, as the vectors have it. Read in the source, not tried |
| Specialization constants | `layout(constant_id = n)` as a value; as the length of an array it is `MIR_ERR_UNSUPPORTED_TYPE` (-21) | Their defaults as constants. mabda has no call that sets another value |

Other types (`MIR_ERR_UNSUPPORTED_TYPE`, -21): integers of 8, 16 and 64 bits, `f16`, an empty struct.

## What nobody can supply yet

| What | Code | Why |
|---|---|---|
| `gl_NumWorkGroups` | `MIR_ERR_BAD_ACCESS_CHAIN` (-23) | No register holds it. The dispatch would have to pass it |
| A push-constant block | `LOWER_ERR_PUSH_CONSTANT` (-41) | No mabda call sets one, on any backend |
| Any block but the first of an array of buffer blocks | `LOWER_ERR_BUFFER_ARRAY` (-42) | A binding holds one buffer, on every backend |
| More than 32,768 bytes of Workgroup memory | `LOWER_ERR_WORKGROUP_MEM` (-44) | A limit of mabda. WebGPU promises 16,384, so no kernel that is meant for every backend meets it |
| An initializer on a Workgroup variable | `MIR_ERR_UNSUPPORTED_OP` (-20) | Nothing sets the memory to 0 before a group begins. GLSL cannot write one without an extension. Read in the source, not tried |
| Textures and images in a compute shader | `MIR_ERR_UNSUPPORTED_OP` (-20) | `gpu_compute_dispatch` binds buffers alone |

## Where to begin

1. The 256 ids, for they stop whole kernels and no rewriting of the shader helps much.
2. Products with a matrix, `OpFMod`, `OpIsNan`, the integer `min` / `max` / `clamp` / `abs`, `mix`, `fract`, `ceil`, `length`, `normalize`: the lowering alone,
   with instructions that both cards already run.
3. `OpSwitch` with cases.
4. Atomics, and the sizes of the bindings for `OpArrayLength`.

Each row gets its kernels in `tests/spirv/control_flow/` and its place in the random GLSL of `make check-spirv-sim`, and the lists at the head of
`src/spirv_lower.cyr` and in `docs/guides/native-migration.md` change with it.
