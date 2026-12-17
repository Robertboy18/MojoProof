import MojoProofTest.SymPure

/-!
# `llvm.ctpop`, `llvm.fabs` and `llvm.nvvm.fabs`

The importer's table (`Intrinsic.ofDecl`), the meanings (`popCount`, `floatAbs`, by evaluation),
the target rows of NVVM's `fabs` (`Intrinsic.minTarget`), the block checker on calls of them,
and the sweep's files they blocked.

* Recognized by name and signature: `llvm.ctpop` at `i32`, `i64` and `<2 x i16>`, `llvm.fabs` at
  `float`, `bfloat` and `<8 x float>`, `llvm.nvvm.fabs` at its six types; refused: `ctpop` of a
  float, `fabs` of an integer, a result of another type, `llvm.nvvm.fabs.v4f32` (no NVVM type)
  and `llvm.nvvm.fabs.ftz.f32` (not in the table).
* `popCount` counts the bits set (0, 3, 32 and 64 at `i32` and `i64`); `poison` gives `poison`,
  `undef` a fault.
* `floatAbs` with no oracle number (`llvm.fabs`) clears the sign bit and nothing else, at
  binary32 (`-1.5`, `-0`, `+inf`, a negative NaN with a payload, which keeps its payload, and a
  signaling NaN), at bfloat16 and binary16; with an oracle number (NVVM's `fabs`), the same on
  every non-NaN, and on a NaN the oracle's word when it is a NaN, else the cleared NaN
  (`deliver`): each result on a NaN is a NaN.
* The rows: NVVM's `fabs` at `<2 x bfloat>` requires sm_80 and PTX ISA 7.0, at `<2 x half>`
  sm_53 and 6.5, at `double` sm_13 and 1.0, at `float` nothing; `ctpop` and `fabs` have no row.
* The block checker: `ctpop` and `fabs` (`Intrinsic.argsOnly`) are `SNode.callAt` nodes, whose
  obligations hold at the launch and whose values are the interpreter's; a call of NVVM's `fabs`
  (`Intrinsic.chooses`, `Intrinsic.chOnly`) is one too, read at its statement's oracle numbers,
  with the interpreter's value.
* The sweep's files (tests/sweep/483e1348), refused before at the declarations of
  `llvm.ctpop.i32`, `llvm.fabs.f32` and `llvm.nvvm.fabs.v2bf16`: the importer's result now.
-/

namespace MojoProofTest.AbsPop

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.SymLifetime (kern)
open MojoProofTest.SymGriddep (entryLabel summ oblMsgs run)
open MojoProofTest.SymPure (nodeKind regsCheck)

/-! ### The table -/

#guard Intrinsic.ofDecl "llvm.ctpop.i32" (.int 32) [.int 32] == some (.ctpop (.int 32))
#guard Intrinsic.ofDecl "llvm.ctpop.i64" (.int 64) [.int 64] == some (.ctpop (.int 64))
#guard Intrinsic.ofDecl "llvm.ctpop.v2i16" (.vec 2 (.int 16)) [.vec 2 (.int 16)] ==
  some (.ctpop (.vec 2 (.int 16)))
#guard Intrinsic.ofDecl "llvm.fabs.f32" (.fp .float) [.fp .float] == some (.fabs (.fp .float))
#guard Intrinsic.ofDecl "llvm.fabs.bf16" (.fp .bfloat) [.fp .bfloat] == some (.fabs (.fp .bfloat))
#guard Intrinsic.ofDecl "llvm.fabs.v8f32" (.vec 8 (.fp .float)) [.vec 8 (.fp .float)] ==
  some (.fabs (.vec 8 (.fp .float)))
#guard [Ty.fp .float, .fp .double, .fp .half, .vec 2 (.fp .half), .fp .bfloat,
    .vec 2 (.fp .bfloat)].all fun t => match Intrinsic.mangle t with
  | some m => Intrinsic.ofDecl ("llvm.nvvm.fabs." ++ m) t [t] == some (.nvvmFabs t)
  | none => false
-- refused: the wrong kind of type, a result of another type, a type NVVM does not declare, `ftz`
#guard Intrinsic.ofDecl "llvm.ctpop.f32" (.fp .float) [.fp .float] == none
#guard Intrinsic.ofDecl "llvm.fabs.i32" (.int 32) [.int 32] == none
#guard Intrinsic.ofDecl "llvm.ctpop.i32" (.int 64) [.int 32] == none
#guard Intrinsic.ofDecl "llvm.nvvm.fabs.v4f32" (.vec 4 (.fp .float)) [.vec 4 (.fp .float)] == none
#guard Intrinsic.ofDecl "llvm.nvvm.fabs.ftz.f32" (.fp .float) [.fp .float] == none
-- what each reads: `ctpop` and `fabs` their arguments alone, NVVM's `fabs` a float choice too
#guard (Intrinsic.ctpop (.int 32)).argsOnly && (Intrinsic.fabs (.fp .float)).argsOnly &&
  !(Intrinsic.nvvmFabs (.fp .float)).argsOnly
#guard !(Intrinsic.ctpop (.int 32)).chooses && !(Intrinsic.fabs (.fp .float)).chooses &&
  (Intrinsic.nvvmFabs (.fp .float)).chooses

/-! ### The meanings -/

/-- The word of a result, `none` for any other value or a fault. -/
def wordOf : Except Fault Val → Option Nat
  | .ok (.bits _ b) => some b.toNat
  | _ => none

#guard wordOf (popCount (.bits 32 0)) == some 0
#guard wordOf (popCount (.bits 32 7)) == some 3
#guard wordOf (popCount (.bits 32 0xFFFFFFFF)) == some 32
#guard wordOf (popCount (.bits 64 (BitVec.allOnes 64))) == some 64
#guard popCount .poison matches .ok .poison
#guard popCount .undef matches .error _

/-- `floatAbs` of word `x` of type `t`, with oracle number `n`, as a word. -/
def absWord (t : FloatTy) (n : Option Nat) (x : Nat) : Option Nat :=
  wordOf (floatAbs t n (.bits t.fmt.bitWidth (BitVec.ofNat _ x)))

-- `llvm.fabs`: the sign bit cleared, and nothing else (a NaN keeps its payload)
#guard absWord .float none 0xbfc00000 == some 0x3fc00000
#guard absWord .float none 0x80000000 == some 0
#guard absWord .float none 0x7f800000 == some 0x7f800000
#guard absWord .float none 0xffc00001 == some 0x7fc00001
#guard absWord .float none 0xff800001 == some 0x7f800001
#guard absWord .bfloat none 0xbf80 == some 0x3f80
#guard absWord .half none 0xbc00 == some 0x3c00
#guard floatAbs .float none .poison matches .ok .poison
#guard floatAbs .float none .undef matches .error _
#guard floatAbs .float none (.bits 16 0) matches .error _
-- NVVM's `fabs`: the same on a non-NaN at every oracle number; on a NaN, a NaN
#guard [0, 1, 0x7fc00000].all fun n => absWord .float (some n) 0xbfc00000 == some 0x3fc00000
#guard absWord .float (some 0x7fc00000) 0xffc00001 == some 0x7fc00000
#guard absWord .float (some 0xffffffff) 0xffc00001 == some 0xffffffff
#guard absWord .float (some 1) 0xffc00001 == some 0x7fc00001

/-! ### The rows -/

#guard ((Intrinsic.nvvmFabs (.vec 2 (.fp .bfloat))).minTarget.map fun r => (r.sm, r.ptx)) ==
  some (80, 70)
#guard ((Intrinsic.nvvmFabs (.vec 2 (.fp .half))).minTarget.map fun r => (r.sm, r.ptx)) ==
  some (53, 65)
#guard ((Intrinsic.nvvmFabs (.fp .double)).minTarget.map fun r => (r.sm, r.ptx)) == some (13, 10)
#guard (Intrinsic.nvvmFabs (.fp .float)).minTarget.isNone
#guard (Intrinsic.ctpop (.int 32)).minTarget.isNone && (Intrinsic.fabs (.fp .float)).minTarget.isNone

/-! ### The block checker -/

/-- The kernel `@k(i32 %0)` with body `body`, then `ret void`, with the declarations of `ctpop` at
`i32`, `fabs` at `float` and `<2 x float>` and NVVM's `fabs` at `float`, with the corpus's
attribute group for them. -/
def absText (body : String) : String :=
  "define ptx_kernel void @k(i32 %0) #0 {\n" ++ body ++ "  ret void\n}\n" ++
  "declare i32 @llvm.ctpop.i32(i32) #1\n" ++
  "declare float @llvm.fabs.f32(float) #1\n" ++
  "declare <2 x float> @llvm.fabs.v2f32(<2 x float>) #1\n" ++
  "declare float @llvm.nvvm.fabs.f32(float) #1\n" ++
  "attributes #0 = { \"target-cpu\"=\"sm_80\" }\n" ++
  "attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }\n"

/-- `%2` is `ctpop` of `%0` (5), `%4` the float of `-%0`, `%5` `fabs` of it, `%6` `fabs` of
`<2 x float> <-0.0, 2.5>`, `%7` `ctpop` of 0. -/
def abs5 : String := absText (
  "  %2 = call i32 @llvm.ctpop.i32(i32 %0)\n" ++
  "  %3 = sub i32 0, %0\n" ++
  "  %4 = sitofp i32 %3 to float\n" ++
  "  %5 = call float @llvm.fabs.f32(float %4)\n" ++
  "  %6 = call <2 x float> @llvm.fabs.v2f32(<2 x float> <float -0.000000e+00, float 2.500000e+00>)\n" ++
  "  %7 = call i32 @llvm.ctpop.i32(i32 0)\n")

/-- A call of NVVM's `fabs` on the float of `%0`. -/
def absNvvm : String := absText (
  "  %2 = sitofp i32 %0 to float\n" ++
  "  %3 = call float @llvm.nvvm.fabs.f32(float %2)\n")

#guard [abs5, absNvvm].all fun s => (MojoProofTest.SymLifetime.prog s) matches .ok _

#eval (summ abs5).map fun S => (S.nodes.map nodeKind, S.effs.length, S.len)

-- the checker accepts the block with its summary's own obligations (`coversAt false`)
#guard match kern abs5, entryLabel abs5, summ abs5 with
  | some (P, K), some l, some S => coversAt false P K l 0 (fun σ tm => σ.exitAt K l tm) S.obls S
  | _, _, _ => false

-- every obligation holds at the launch
#guard match oblMsgs abs5 with
  | .ok ms => ms.all (· == "ok")
  | .error _ => false

#eval regsCheck abs5

-- the summary's value of each register is the interpreter's
#guard match regsCheck abs5 with
  | .ok l => l.all fun (_, a, b) => a == b
  | .error _ => false

#eval run abs5

-- NVVM's `fabs` reads a float choice: the block checker takes it at its statement's oracle
-- numbers, with the interpreter's value
#guard (summ absNvvm).isSome
#guard match regsCheck absNvvm with
  | .ok l => l.all fun (_, a, b) => a == b
  | .error _ => false

#eval run absNvvm

/-! ### The sweep's files -/

#eval show IO Unit from do
  for f in ["test_warp_bitonic_sort_group_limited_router_float32_float32_t64_1852864e.nvptx.ll",
      "test_cublaslt_scaled_mxfp8_matmul_naive_block_scaled_matmul_3a817338.nvptx.ll",
      "test_grouped_nvfp4_quantization_pdl_grouped_quantize_nvfp4_row_amax_kernel_a645254d.nvptx.ll"] do
    let b ← IO.FS.readBinFile ("tests/sweep/483e1348/" ++ f)
    IO.println (match importBytes b with | .ok _ => "accepted" | .error e => e)

end MojoProofTest.AbsPop
