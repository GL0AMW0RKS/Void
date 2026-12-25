# ARM64 State IR ABI

The allocated State IR selector uses fixed scalar, explicit multi-lane,
classifier-managed memory arguments, statically typed scalar variadic
operations and dynamic promoted-scalar cursors. Values are 64-bit virtual registers; F32 occupies the low
32 bits, F64 occupies all 64 bits, and vectors use two 64-bit halves or a
pointer to a 16-byte object. The compiler does not infer a C type signature
from a call target: the IR records specify it.

## Operations

All records use an opcode, dst (u32), and three u64 fields a, b, c.

| Opcode | Record fields (dst, a, b, c) |
| --- | --- |
| 8 PARAM | dst, integer register/legacy stack index, 0, 0 |
| 9 ARG | ordinal, integer virtual register, 0, 0 |
| 10 CALL | dst, indirect target virtual register, argc, 0 |
| 11 CALL_EXTERNAL | dst, numeric symbol ID, argc, 0 |
| 12 PARAM_F64 | dst, D-register index 0–7, 0, 0 |
| 13 PARAM_STACK | dst, 8-byte incoming overflow slot index 0–55, 0, 0 |
| 14 ARG_TYPED | ordinal, virtual register, bank (0 GP, 1 F64, 2 F32), 0 |
| 15 CALL_TYPED | dst, indirect target, argc, result shape |
| 16 CALL_EXTERNAL_TYPED | dst, numeric symbol ID, argc, result shape |
| 17 RETURN_F64 | 0, result virtual register, 0, 0 |
| 25 PARAM_F32 | dst, S-register index 0–7, 0, 0 |
| 26 PARAM_STACK32 | dst, incoming stack byte offset, 0, 0 |
| 27 RETURN_F32 | 0, result virtual register, 0, 0 |
| 28 ARG_LANE | ordinal, value register, bank (0 GP, 1 F64, 2 F32), register index 0–7 |
| 29 RESULT_LANE | dst, second/third/fourth result index 1–3, result bank, 0 |
| 30 RETURN_PAIR | 0, first value register, second value register, bank 0/1/2 |
| 31 PARAM_SRET | dst, 0, 0, 0 (receives hidden X8 result pointer) |
| 32 ARG_SRET | 0, caller-owned result-buffer register, 0, 0 |
| 33 RETURN_VOID | all fields zero |
| 34 STORE64 | 0, base-pointer register, value register, aligned byte offset 0–32760 |
| 35 LOAD64 | dst, base-pointer register, 0, aligned byte offset 0–32760 |
| 36 RETURN_LANE | 0, value register, FP bank 1/2, sequential lane index 0–3 |
| 37 RETURN_HFA | 0, lane count 3/4, FP bank 1/2, 0 |
| 38 ARG_MEMORY | ordinal, source-pointer register, packed size/alignment, packed shape |
| 39 PARAM_MEMORY | dst pointer, 0, packed size/alignment, packed shape |
| 40 PARAM_AUTO | dst, bank 0/1/2, 0, 0 |
| 41 RETURN_VECTOR | 0, pointer to 16-byte vector, 0, 0 |
| 42 RETURN_VECTOR_REG | 0, low64 value register, high64 value register, 0 |
| 43 ARG_VAR | ordinal, promoted GP64/F64 value register, bank 0/1, 0 |
| 44 PARAM_VAR | dst, promoted GP64/F64 bank 0/1, 0, 0 |
| 45 VA_START | dst cursor pointer, 0, 0, 0 |
| 46 VA_ARG | dst, cursor pointer register, promoted GP64/F64 bank 0/1, 0 |
| 47 VA_END | 0, cursor pointer register, 0, 0 |
| 48 RETURN_HVA_MEMORY | 0, pointer to vectors, count 1–4, 0 |
| 49 RESULT_HVA_MEMORY | 0, destination pointer, count 1–4, 0 |

Typed call result shape:

- 0 GP64; 1 F64; 2 F32.
- 3 GP pair; 4 HFA2/F64; 5 HFA2/F32.
- 6 indirect result via caller-owned X8 pointer (dst receives zero).
- 7 HFA3/F64; 8 HFA4/F64; 9 HFA3/F32; 10 HFA4/F32.
- 11 fixed Q vector/HVA1; dst receives low64 and RESULT_LANE index 1, bank 3
  receives high64. Shapes 11–14 cover 1–4 Q registers respectively;
  RESULT_HVA_MEMORY must immediately follow the matching call and writes
  every Q lane to caller-provided storage. RETURN_HVA_MEMORY loads the
  declared number of Q lanes directly from memory.

Multi-lane calls deliver the first value in dst; subsequent RESULT_LANE
records must immediately follow the call in sequential order and match
the declared shape. RETURN_PAIR constructs two-register values;
RETURN_LANE/RETURN_HFA forms contiguous 3/4-lane returns. The latter
sequence may not mix other operations between the staged return lanes.
Explicit ARG_LANE mode does not mix with ordinal typed scalar/memory
arguments or duplicate a physical lane.

## Classifier-managed aggregates and vectors

`abi_layout.inc` is called by the real ARG_MEMORY/PARAM_MEMORY lowering.
The b field packs the byte size into the low 32 bits and alignment into
the high 32. The c field packs shape into the low 32 and homogeneous
member count into the high 32:

- Shape 4: ordinary, C-compatible, naturally aligned aggregate. Member
  count 0. Small values use GP registers when they fit, otherwise stack;
  values larger than 16 bytes use a private, aligned caller-owned copy
  and pass a pointer to that copy.
- Shape 5: naturally aligned HFA with 1–4 F32 or F64 members, contiguous
  size = member width times count and natural alignment 4/8. Register
  allocation is all-or-nothing; when the FP bank cannot hold every
  member, the HFA is copied to the stack, not split across mechanisms.
- Shape 6: fixed 128-bit short vector, size/alignment 16, member count 0.
  One Q register if available; otherwise 16-byte-aligned stack storage.
- Shape 7: homogeneous fixed-vector aggregate (HVA), size = 16 times
  member count (1–4), alignment 16. Uses consecutive Q registers as a
  unit if they fit; otherwise the entire HVA goes to the aligned stack.

Copies read exactly the declared byte extent, including 1/2/4-byte tails
(and never more bytes merely to populate a GP register). PARAM_MEMORY
materializes register/stack aggregates into private, reusable local
storage and returns its pointer; indirect aggregates expose the
ABI-supplied caller copy. Incoming PARAM_AUTO uses the same classifier,
in declaration order, for GP64/F64/F32 scalar types. Auto and explicit
parameter lists cannot be mixed, except the separate PARAM_SRET hidden
pointer. Automatic source-language aggregate type discovery remains a
frontend responsibility.

The selector supports at most 64 argument records per call, an outgoing
stack argument area of 448 bytes, and a 2 KiB aggregate-copy pool shared
between incoming local copies and outgoing private indirect copies.
Incoming storage grows down from the high end of the pool; outbound
copies grow up, are reset between calls, and cannot overlap. Invalid
alignment, shapes, or capacity are rejected rather than truncated.
The pool is deliberately bounded.

## Target ABI and variadic scalars

The compile wrapper chooses `VOID_A64_DARWIN_ABI=1` for Mach-O output;
ELF and raw output select the base ABI by default. This is an output
target distinction, independent of the compiler-host machine.

- GP and FP register banks are independent. Fixed GP64/F64 overflow
  occupies aligned 8-byte stack slots on both targets; fixed F32
  overflow uses 4-byte naturally packed stack space on Darwin and
  8-byte slots in ELF. PARAM_STACK32 uses a byte offset in the matching
  target layout.
- ARG_VAR is the already-promoted scalar unnamed argument. It follows
  named typed/memory arguments and may not be followed by named
  arguments before that typed call. Darwin uses aligned 8-byte stack-only
  slots for unnamed scalars. ELF continues the normal independent
  register banks and overflow stack rules.
- PARAM_VAR receives a statically known promoted GP64/F64 variadic value
  after the named auto/memory parameter prefix. No later named parameter
  is allowed. It follows the target's same unnamed-argument placement
  and captures the value into a virtual register. Zero named IR
  arguments are accepted as a low-level ABI operation; higher-level C
  signature constraints are the frontend's responsibility.

- VA_START initializes a private dynamic cursor after named auto/memory
  parameters. Exactly one VA_START record is permitted in the entry block;
  this function must not also use explicit PARAM or static PARAM_VAR.
  The compiler reserves a 48-byte local cursor and, on ELF, saves all
  incoming GP and Q argument registers before named-parameter capture.
  Separate saved-register cursors start after the named GP/FP counts;
  each falls back to the shared stack cursor on exhaustion. Darwin walks
  only the unnamed stack area, starting at the named 8-byte boundary.
- VA_ARG performs a runtime read and cursor advance for a promoted GP64 or
  F64 value. It supports runtime loops and conditional consumption.
  VA_END marks the cursor inactive; another access traps. Cursor storage
  belongs to the function frame and cannot outlive it.

This provides dynamic promoted-scalar iteration, not an interoperable
platform C va_list object or va_copy. Arguments must already have default
promotions applied; F32 unnamed input is rejected.
Aggregate/vector varargs, va_copy, scalable SIMD/SVE/SME,
over-aligned aggregates, non-trivial C++ aggregates, arbitrary ABI-specific
calling conventions, and source-level aggregate marshaling remain outside
the verified implementation. The classifier separately reports return
locations (including X8); dynamic layout inference and extending the
bounded pools are not implemented. The full AAPCS64 specification is
therefore not claimed complete.

Reference specifications:

- Arm AAPCS64: https://github.com/ARM-software/abi-aa/blob/main/aapcs64/aapcs64.rst
- Apple ARM64 ABI variations: https://developer.apple.com/documentation/xcode/writing-arm64-code-for-apple-platforms

## Verification

Native macOS C-oracle tests under `compiler/tests/arm64`:

- `check_abi.sh`, `check_typed_abi.sh`, `check_f32_abi.sh`.
- `check_abi_layout.sh`, `check_aggregate_abi.sh`, `check_hfa_abi.sh`.
- `check_memory_abi.sh`, `check_param_memory.sh`, `check_vector_abi.sh`.
- `check_variadic_abi.sh`, `check_dynamic_va.sh`, `check_external_calls.sh`,
  `check_hva_abi.sh`.

Each verifies actual output or native call behavior and rejection cases,
not merely an opcode's existence. The HFA, aggregate, vector/HVA, variadic and
dynamic cursor tests also generate ELF objects, with cross-execution where
the AArch64 Linux compiler and QEMU are present.
