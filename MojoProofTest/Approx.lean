import MojoProofTest.Eval
import MojoProofTest.FloatCvt
import MojoProofTest.FloatRel

/-!
# Tests of the approximate functions `ex2`, `lg2` and `sqrt` on binary32

The intrinsic table (`Intrinsic.ofDecl`) reads `llvm.nvvm.ex2.approx.ftz.f32`,
`llvm.nvvm.lg2.approx.ftz.f` and `llvm.nvvm.sqrt.approx.ftz.f` at the signature `float (float)`
and no other, and `CvtAsm.ofText?` reads the three inline-PTX templates `<f> $0, $1;` with
`=f,f`, and not another constraint string or the form without `.ftz`.

The relations (`approxOk`), evaluated on words:
* `ex2`: at `1` the five words from two below `2` to two above, and not the next on either side;
  at `1/2` the five words around `0x3fb504f3`, the nearest-even rounding of `√2`, and the fallback
  is that word; at `128`, whose `2 ^ 128` rounds to `+∞`, `+∞` and the largest finite word; at
  `-200`, whose `2 ^ -200` rounds to `+0`, both zeros; the table: `-∞` to `+0`, `±0` and a
  subnormal to `+1`, `+∞` to `+∞`, a NaN to a NaN.
* `lg2`: at `4` the word `2` and not `2 + 2 ^ -18`; at `1` the words `2 ^ -23`, `2 ^ -24`,
  `-2 ^ -23`, the least normal word and both zeros (the zero words' bound `2 ^ -22 + 2 ^ -126`
  decided by the bounded comparator `lg2Cmp`, in milliseconds), and not `2 ^ -21`; the fallback
  is `+0` at `1`, `2` at `4`, `1` at `2`, `0x3f15c01a` (the nearest-even rounding of `log₂ 1.5`)
  at `1.5`, `128` at the largest finite word and `-126` at the least normal one; FloatLib's
  enclosures of `log a` that `lg2Cmp` uses (`lg2Deg`) are narrower than `2 ^ -50` at nine
  operands from `2 ^ -149` to the largest finite word, and the one of `log 2` than `2 ^ -60`; the
  table: `±0` to `-∞`, `-1` to a NaN, `+∞` to `+∞`.
* `sqrt`: at `4` the words `2` and one above, and not two above; the table: `-0` to `-0`, `-1` to
  a NaN; the fallback at `2` is `0x3fb504f3`.

The importer, on a module with the sweep's `ex2` template, the `lg2` template and a call of
`llvm.nvvm.sqrt.approx.ftz.f`: it is accepted, its calls are of the three intrinsics, which it
declares, and the rows of the target check are PTX ISA 1.4 on every target.

The table refuses the names without `.ftz` (`llvm.nvvm.ex2.approx.f`, `llvm.nvvm.lg2.approx.f`,
`llvm.nvvm.sqrt.approx.f`) and the binary64 ones, and `CvtAsm.ofText?` the templates without
`.ftz` and the binary64 ones (`=d,d`).

Import and step (`stepTests`, through `runText` of MojoProofTest/Eval.lean): a kernel at sm_80
calling each function on a constant, as the intrinsic and as inline PTX, run on one thread with
three oracle numbers each, stores the oracle's word when it meets the relation and the fallback
otherwise; a kernel calling a name without `.ftz` or a binary64 form is refused at import.

The proofs, at concrete operands: `approx_toNatBits` at `1/2` for `ex2` and at `4` for each
function, and `approxOk_approx_ex2` at `1/2` and every oracle number.
-/

namespace MojoProofTest.Approx

open MojoProof.LLVM MojoProof.Sem
open FloatLib.Floats.Formats.BinaryInterchange
open MojoProofTest.FloatRel (f32)
open MojoProofTest.FloatCvt (funcNames)

/-! The table and the templates. -/

#guard Intrinsic.ofDecl "llvm.nvvm.ex2.approx.ftz.f32" (.fp .float) [.fp .float] ==
  some (.approx .ex2)
#guard Intrinsic.ofDecl "llvm.nvvm.lg2.approx.ftz.f" (.fp .float) [.fp .float] ==
  some (.approx .lg2)
#guard Intrinsic.ofDecl "llvm.nvvm.sqrt.approx.ftz.f" (.fp .float) [.fp .float] ==
  some (.approx .sqrt)
#guard Intrinsic.ofDecl "llvm.nvvm.sqrt.approx.ftz.f" (.fp .double) [.fp .double] == none

#guard CvtAsm.ofText? "ex2.approx.ftz.f32 $0, $1;" "=f,f" == some (.approx .ex2)
#guard CvtAsm.ofText? "lg2.approx.ftz.f32 $0, $1;" "=f,f" == some (.approx .lg2)
#guard CvtAsm.ofText? "sqrt.approx.ftz.f32 $0, $1;" "=f,f" == some (.approx .sqrt)
#guard CvtAsm.ofText? "ex2.approx.f32 $0, $1;" "=f,f" == none
#guard CvtAsm.ofText? "ex2.approx.ftz.f32 $0, $1;" "=r,r" == none

-- The names without `.ftz`, and the binary64 forms, are refused.
#guard ["llvm.nvvm.ex2.approx.f32", "llvm.nvvm.ex2.approx.f", "llvm.nvvm.lg2.approx.f",
  "llvm.nvvm.sqrt.approx.f", "llvm.nvvm.sqrt.f"].all fun n =>
  Intrinsic.ofDecl n (.fp .float) [.fp .float] == none
#guard ["llvm.nvvm.ex2.approx.d", "llvm.nvvm.lg2.approx.d", "llvm.nvvm.sqrt.approx.d",
  "llvm.nvvm.ex2.approx.ftz.f64"].all fun n =>
  Intrinsic.ofDecl n (.fp .double) [.fp .double] == none
#guard Approx.all.all fun f =>
  Intrinsic.ofDecl f.llvmName (.fp .double) [.fp .double] == none &&
  Intrinsic.ofDecl f.llvmName (.fp .double) [.fp .float] == none
#guard ["lg2.approx.f32 $0, $1;", "sqrt.approx.f32 $0, $1;"].all fun t =>
  CvtAsm.ofText? t "=f,f" == none
#guard ["ex2.approx.ftz.f64 $0, $1;", "lg2.approx.ftz.f64 $0, $1;", "sqrt.approx.f64 $0, $1;",
  "sqrt.approx.ftz.f64 $0, $1;"].all fun t => CvtAsm.ofText? t "=d,d" == none
#guard Approx.all.all fun f => CvtAsm.ofText? s!"{f.ptx} $0, $1;" "=d,d" == none

/-! `ex2`. -/

#guard [0x3ffffffe, 0x3fffffff, 0x40000000, 0x40000001, 0x40000002].all fun n =>
  approxOk .ex2 (f32 0x3f800000) (f32 n)
#guard [0x3ffffffd, 0x40000003].all fun n => !approxOk .ex2 (f32 0x3f800000) (f32 n)
#guard [0x3fb504f1, 0x3fb504f5].all fun n => approxOk .ex2 (f32 0x3f000000) (f32 n)
#guard [0x3fb504f0, 0x3fb504f6].all fun n => !approxOk .ex2 (f32 0x3f000000) (f32 n)
#guard (approx .ex2 (f32 0x3f000000) 0).toNatBits == 0x3fb504f3
#guard (approx .ex2 (f32 0x3f000000) 0x3fb504f5).toNatBits == 0x3fb504f5
#guard [0x7f800000, 0x7f7fffff].all fun n => approxOk .ex2 (f32 0x43000000) (f32 n)
#guard !approxOk .ex2 (f32 0x43000000) (f32 0x7f7ffffd)
#guard [0x00000000, 0x80000000].all fun n => approxOk .ex2 (f32 0xc3480000) (f32 n)
#guard !approxOk .ex2 (f32 0xc3480000) (f32 0x00800000)
#guard approxOk .ex2 (f32 0xff800000) (f32 0x00000000)
#guard !approxOk .ex2 (f32 0xff800000) (f32 0x80000000)
#guard [0x00000000, 0x80000000, 0x00000001].all fun n =>
  approxOk .ex2 (f32 n) (f32 0x3f800000)
#guard approxOk .ex2 (f32 0x7f800000) (f32 0x7f800000)
#guard approxOk .ex2 (f32 0x7fc00000) (f32 0x7fc00001)

/-! `lg2`. -/

#guard approxOk .lg2 (f32 0x40800000) (f32 0x40000000)
#guard !approxOk .lg2 (f32 0x40800000) (f32 0x40000010)
#guard approxOk .lg2 (f32 0x3f800000) (f32 0x34000000)
#guard !approxOk .lg2 (f32 0x3f800000) (f32 0x35000000)
#guard [0x00000000, 0x80000000, 0x33800000, 0xb4000000, 0x00800000].all fun n =>
  approxOk .lg2 (f32 0x3f800000) (f32 n)
#guard (approx .lg2 (f32 0x3f800000) 0x35000000).toNatBits == 0
#guard (approx .lg2 (f32 0x40800000) 0x40000010).toNatBits == 0x40000000
#guard (approx .lg2 (f32 0x40000000) 0x40000010).toNatBits == 0x3f800000
#guard (approx .lg2 (f32 0x3fc00000) 0x7f800000).toNatBits == 0x3f15c01a
#guard (approx .lg2 (f32 0x7f7fffff) 0x7f800000).toNatBits == 0x43000000
#guard (approx .lg2 (f32 0x00800000) 0x7f800000).toNatBits == 0xc2fc0000
#guard [(1 : ℚ), 4, 3 / 2, 2, 2 ^ 100, 1 / 2 ^ 100, 2 ^ 127 * (2 - 1 / 2 ^ 23), 1 / 2 ^ 126,
    1 / 2 ^ 149].all fun a =>
  let I := FloatLib.Numerics.Enclosure.log a lg2Deg
  I.hi - I.lo < 1 / 2 ^ 50
#guard let J := FloatLib.Numerics.Enclosure.log 2 lg2Deg; J.hi - J.lo < 1 / 2 ^ 60
#guard [0x00000000, 0x80000000].all fun n => approxOk .lg2 (f32 n) (f32 0xff800000)
#guard approxOk .lg2 (f32 0xbf800000) (f32 0x7fc00000)
#guard approxOk .lg2 (f32 0x7f800000) (f32 0x7f800000)

/-! `sqrt`. -/

#guard [0x40000000, 0x40000001].all fun n => approxOk .sqrt (f32 0x40800000) (f32 n)
#guard !approxOk .sqrt (f32 0x40800000) (f32 0x40000002)
#guard approxOk .sqrt (f32 0x80000000) (f32 0x80000000)
#guard !approxOk .sqrt (f32 0x80000000) (f32 0x00000000)
#guard approxOk .sqrt (f32 0xbf800000) (f32 0x7fc00000)
#guard (approx .sqrt (f32 0x40000000) 0).toNatBits == 0x3fb504f3

/-! The proofs at concrete operands. -/

/-- At `1/2`, every word that meets the `ex2` relation is `approx`'s value under the oracle number
of its bits. -/
example (w : Model .binary32) (h : approxOk .ex2 (f32 0x3f000000) w = true) :
    approx .ex2 (f32 0x3f000000) w.toNatBits = w :=
  approx_toNatBits h

/-- At `4`, the same for each of the three functions. -/
example (f : Approx) (w : Model .binary32) (h : approxOk f (f32 0x40800000) w = true) :
    approx f (f32 0x40800000) w.toNatBits = w :=
  approx_toNatBits h

/-- At `1/2`, `ex2`'s value under every oracle number meets the relation. -/
example (n : Nat) : approxOk .ex2 (f32 0x3f000000) (approx .ex2 (f32 0x3f000000) n) = true :=
  approxOk_approx_ex2 _ n

/-- At `4` and at `2`, `sqrt`'s value under every oracle number meets the relation: the oracle's
word when it meets it, and the fallback, which meets it at these operands (by the kernel's
evaluation). The library proves this for `ex2` at every operand (`approxOk_approx_ex2`), not yet
for `sqrt` or `lg2`; `decide +kernel` does not decide `lg2`'s at `4` (it stops at `toRat?`). -/
example (n : Nat) : approxOk .sqrt (f32 0x40800000) (approx .sqrt (f32 0x40800000) n) = true := by
  unfold approx
  dsimp only
  split_ifs with h
  · exact h
  · decide +kernel

example (n : Nat) : approxOk .sqrt (f32 0x40000000) (approx .sqrt (f32 0x40000000) n) = true := by
  unfold approx
  dsimp only
  split_ifs with h
  · exact h
  · decide +kernel

/-! The importer. -/

/-- A kernel at target sm_80 calling the three approximate functions, two as inline PTX. -/
def kernel : String :=
  "target datalayout = \"e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-\
i128:128-i256:256-v16:16-v32:32-n16:32:64\"
target triple = \"nvptx64-nvidia-cuda\"

define dso_local ptx_kernel void @k(float %0, ptr addrspace(1) %1) #0 {
  %3 = call float asm \"ex2.approx.ftz.f32 $0, $1;\", \"=f,f\"(float %0)
  %4 = call float asm \"lg2.approx.ftz.f32 $0, $1;\", \"=f,f\"(float %3)
  %5 = call float @llvm.nvvm.sqrt.approx.ftz.f(float %4)
  store float %5, ptr addrspace(1) %1, align 4
  ret void
}

declare float @llvm.nvvm.sqrt.approx.ftz.f(float) #1

attributes #0 = { \"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx81,+sm_80\" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
"

#guard (importBytes kernel.toUTF8).isOk
#guard ["llvm.nvvm.ex2.approx.ftz.f32", "llvm.nvvm.lg2.approx.ftz.f",
  "llvm.nvvm.sqrt.approx.ftz.f"].all (funcNames kernel).contains
#guard Approx.all.all fun f =>
  ((Intrinsic.approx f).minTarget.map fun r => (r.sm, r.ptx)) == some (0, 14)

/-! Import and step: each function, called as the intrinsic and as inline PTX. -/

/-- A kernel storing to its buffer the result, of type `ty` (`float` by default), of the
instruction `ins`, with the declarations `decl`, at sm_80 with PTX ISA 8.1. -/
def stepKernel (ins : String) (decl : String := "") (ty := "float") : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #92 {\n\
    %2 = " ++ ins ++ "\n\
    store " ++ ty ++ " %2, ptr addrspace(1) %0, align 4\n\
    ret void\n\
  }\n" ++ decl ++
  "attributes #92 = { \"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx81,+sm_80\" }\n"

/-- `stepKernel` calling the intrinsic `name` on the constant `x`. -/
def viaCall (name x : String) : String :=
  stepKernel s!"call float @{name}(float {x})" s!"declare float @{name}(float)\n"

/-- `stepKernel` running the inline PTX `ins $0, $1;` on the constant `x`. -/
def viaAsm (ins x : String) (ty := "float") (cons := "=f,f") : String :=
  stepKernel s!"call {ty} asm \"{ins} $0, $1;\", \"{cons}\"({ty} {x})" (ty := ty)

/-- The kernel `src` run on one thread with every oracle number `o`: the word it stores. -/
def stepped (src : String) (o : Nat) : Except String (List Val) :=
  runText src 1 (fun b => [b]) 1 (oracle := fun _ _ => o)

/-- Function `f` on the constant `x`, by both forms, with the oracle numbers `os`: the stored words
are `ws`, in order. -/
def bothForms (f : Approx) (x : String) (os ws : List Nat) : Array String :=
  (os.zip ws).foldl (init := #[]) fun acc (o, w) =>
    acc ++ checkWords s!"{f.llvmName} of {x}, oracle {o}" [w]
        (stepped (viaCall f.llvmName x) o) ++
      checkWords s!"{f.ptx} of {x}, oracle {o}" [w] (stepped (viaAsm f.ptx x) o)

/-- The steps: at `1/2`, `ex2` takes the oracle's word two places above `0x3fb504f3` and falls
back to that word at the oracle's `0` and at three places above; at `4`, `lg2` takes the word
one place above `2` and falls back to `2` at `0` and at `0x40000010`; `sqrt` the same at `4` with
two places above `2` refused. The names without `.ftz` and the binary64 forms are refused at
import. Returns the failures. -/
def stepTests : Array String :=
  bothForms .ex2 "5.000000e-01" [0, 0x3fb504f5, 0x3fb504f6]
    [0x3fb504f3, 0x3fb504f5, 0x3fb504f3] ++
  bothForms .lg2 "4.000000e+00" [0, 0x40000001, 0x40000010]
    [0x40000000, 0x40000001, 0x40000000] ++
  bothForms .sqrt "4.000000e+00" [0, 0x40000001, 0x40000002]
    [0x40000000, 0x40000001, 0x40000000] ++
  (["llvm.nvvm.ex2.approx.f", "llvm.nvvm.lg2.approx.f", "llvm.nvvm.sqrt.approx.f"].foldl
    (init := #[]) fun acc n => acc ++ checkFault n s!"unsupported intrinsic '@{n}'"
      (stepped (viaCall n "4.000000e+00") 0)) ++
  (["ex2.approx.f32", "lg2.approx.f32", "sqrt.approx.f32"].foldl (init := #[]) fun acc t =>
    acc ++ checkFault t "unsupported inline asm" (stepped (viaAsm t "4.000000e+00") 0)) ++
  (["ex2.approx.ftz.f64", "lg2.approx.ftz.f64", "sqrt.approx.f64"].foldl (init := #[]) fun acc t =>
    acc ++ checkFault t "unsupported inline asm"
      (stepped (viaAsm t "4.000000e+00" "double" "=d,d") 0)) ++
  checkFault "sqrt.approx.d" "unsupported intrinsic '@llvm.nvvm.sqrt.approx.d'"
    (stepped (stepKernel "call double @llvm.nvvm.sqrt.approx.d(double 4.000000e+00)"
      "declare double @llvm.nvvm.sqrt.approx.d(double)\n" "double") 0)

/-- info: step failures: #[] -/
#guard_msgs in
#eval IO.println s!"step failures: {stepTests}"

end MojoProofTest.Approx
