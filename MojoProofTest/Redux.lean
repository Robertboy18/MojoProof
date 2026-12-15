import MojoProofTest.AlignedRelease
import MojoProofTest.Atomics

/-!
# Tests of the warp reductions `redux.sync` (MojoProof/LLVM/Asm.lean, Expand.lean, Sem/Grid.lean)

The forms: each of the 34 inline-PTX forms (`ReduxAsm.all`) is recognized by its own template and
constraints and by no other, only with `sideeffect`; each of the 16 operations' NVVM intrinsic is
recognized by its LLVM name and signature (`Intrinsic.ofDecl`), and by no other signature.

The reduction (`reduxVal`): the sum wraps at 32 bits, the signed and unsigned minimums differ on
`-1` and `1`, the binary32 maximum orders `+0` above `-0`, `.abs` reads magnitudes, a NaN operand
is left out without `.NaN`; where PTX gives the canonical NaN (a NaN operand under `.NaN`, all
operands NaNs without it) the reduction is refused, unsupported, with the whole message checked,
in `reduxVal` and in a run of `max.NaN.f32`; a `poison` operand gives `poison`, an `undef` one a
fault.

Kernels run by the grid semantics (`runText`): two lanes of one warp reduce their operands
through the inline PTX the sweep's files write (`redux.sync.add.u32`, `min.u32`, `min.s32`,
`max.NaN.f32`), and each lane stores the result; a partial member mask, a lane that has
returned and two lanes at different collectives are refused with the reason. The launch's check
(`Func.targetBad`) refuses the binary32 forms at sm_80 and at sm_100 (no `a` or `f` target), at
sm_101f and at sm_120f (of the sm_11x and sm_12x families), and they run at sm_100a and, at
PTX ISA 9.4, at sm_100f, sm_103f, sm_103a, sm_107f and sm_107a; a mask in a register is refused
under constraint `i` and read under `r`.

The sweep's files (tests/sweep/483e1348): single_group_router_float32_t128_14885df3, refused
before at `redux.sync.min.u32`, is accepted; softmax_warp_float32_4_fused_True_3ba5949e, refused
before at `redux.sync.max.NaN.f32` and then at `ex2.approx.ftz.f32` (MojoProofTest/Approx.lean),
is accepted.
-/

namespace MojoProofTest.Redux

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.Atomics (b)
open MojoProofTest.AlignedRelease (one)

/-! The forms. -/

#guard ReduxAsm.all.length == 34
#guard ReduxAsm.all.all fun a => ReduxAsm.ofText? true a.text.1 a.text.2 == some a
#guard ReduxAsm.all.all fun a => ReduxAsm.ofText? false a.text.1 a.text.2 == none
#guard (ReduxAsm.all.map (·.text)).eraseDups.length == 34
#guard ReduxAsm.ofText? true "redux.sync.max.NaN.f32 $0, $1, $2;" "=f,f,i" ==
  some ⟨.fminmax true false true, "max.NaN.f32", "i"⟩
#guard ReduxAsm.ofText? true "redux.sync.add.u32 $0, $1, $2;" "=r,r,i" ==
  some ⟨.add, "add.u32", "i"⟩
#guard ReduxAsm.ofText? true "redux.sync.min.u32 $0, $1, $2;" "=r,r,i" ==
  some ⟨.minmax false false, "min.u32", "i"⟩
-- the integer form at a float register, and a template with another register order
#guard ReduxAsm.ofText? true "redux.sync.min.u32 $0, $1, $2;" "=f,f,i" == none
#guard ReduxAsm.ofText? true "redux.sync.min.u32 $0, $2, $1;" "=r,r,i" == none

#guard Redux.all.length == 16
#guard Redux.all.all fun o =>
  Intrinsic.ofDecl o.llvmName o.ty [o.ty, .int 32] == some (.redux o)
#guard Redux.all.all fun o => Intrinsic.ofDecl o.llvmName o.ty [o.ty, .int 64] == none
#guard (Redux.all.map Redux.llvmName).eraseDups.length == 16
#guard (Intrinsic.redux (.fminmax false true true)).name ==
  some "llvm.nvvm.redux.sync.fmin.abs.NaN"
#guard (Intrinsic.redux (.minmax false true)).name == some "llvm.nvvm.redux.sync.umax"

/-! The reduction. -/

/-- The word of `reduxVal o xs`, `none` for any other result. -/
def wordOf (o : Redux) (xs : List Val) : Option Nat :=
  match reduxVal o xs with
  | .ok v => v.word?
  | .error _ => none

/-- The refusal of a binary32 minimum or maximum whose result is PTX's canonical NaN. -/
def nanWhy : String :=
  "redux.sync.f32 min or max whose result is PTX's canonical NaN (PTX ISA 9.5 section 9.7.15.13 \
    gives no binary32 encoding of it)"

/-- `reduxVal o xs` is refused, unsupported, with the message `nanWhy`. -/
def isNaNWhy (o : Redux) (xs : List Val) : Bool :=
  match reduxVal o xs with
  | .error (.unsupported m) => m == nanWhy
  | _ => false

/-- `reduxVal o xs` is `poison`. -/
def isPoison (o : Redux) (xs : List Val) : Bool :=
  match reduxVal o xs with
  | .ok .poison => true
  | _ => false

#guard wordOf .add [b 0xFFFFFFFF, b 2] == some 1
#guard wordOf .and [b 0b1100, b 0b1010] == some 0b1000
#guard wordOf .or [b 0b1100, b 0b1010] == some 0b1110
#guard wordOf .xor [b 0b1100, b 0b1010] == some 0b0110
#guard wordOf (.minmax true false) [b 0xFFFFFFFF, b 1] == some 0xFFFFFFFF
#guard wordOf (.minmax false false) [b 0xFFFFFFFF, b 1] == some 1
#guard wordOf (.minmax true true) [b 0xFFFFFFFF, b 1] == some 1
#guard wordOf (.minmax false true) [b 0xFFFFFFFF, b 1] == some 0xFFFFFFFF
-- binary32: `+0` above `-0`, `-2` and `1` by magnitude, a NaN (0x7fc00000) under each rule
#guard wordOf (.fminmax true false false) [b 0x80000000, b 0] == some 0
#guard wordOf (.fminmax false false false) [b 0, b 0x80000000] == some 0x80000000
#guard wordOf (.fminmax true false false) [b 0xc0000000, b 0x3f800000] == some 0x3f800000
#guard wordOf (.fminmax true true false) [b 0xc0000000, b 0x3f800000] == some 0x40000000
#guard wordOf (.fminmax true false false) [b 0x7fc00000, b 0x3f800000] == some 0x3f800000
#guard isNaNWhy (.fminmax true false true) [b 0x7fc00000, b 0x3f800000]
#guard isNaNWhy (.fminmax true false false) [b 0x7fc00000, b 0x7fc00000]
#guard isNaNWhy (.fminmax false true false) [b 0x7fc00000, b 0x7fc00000]
#guard isPoison .add [.poison, b 1]
#guard match reduxVal .add [.undef, b 1] with | .error _ => true | .ok _ => false

/-! Kernels on two lanes of one warp. -/

/-- A kernel whose lane `%t` (its `tid`) reduces `%x` (computed from `%t` by `val`, at type `ty`)
by the inline PTX `ptx` with constraints `cs` and mask `mask`, after `first` on lane 0, and stores
the result at word `%t` of the buffer; target `cpu`. -/
def kernel (val ptx cs : String) (ty := "i32") (mask := "-1") (first := "br label %join\n")
    (cpu := "\"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx81,+sm_80\"") : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %buf) #92 {\n\
    entry:\n\
      %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      %c = icmp eq i32 %t, 0\n\
      br i1 %c, label %first, label %join\n\
    first:\n" ++ first ++ "join:\n" ++ val ++ "\
      %r = call " ++ ty ++ " asm sideeffect \"redux.sync." ++ ptx ++ " $0, $1, $2;\", \"" ++ cs ++
      "\"(" ++ ty ++ " %x, i32 " ++ mask ++ ")\n\
      %p = getelementptr inbounds " ++ ty ++ ", ptr addrspace(1) %buf, i32 %t\n\
      store " ++ ty ++ " %r, ptr addrspace(1) %p, align 4\n\
      ret void\n\
    }\n\
    declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    attributes #92 = { " ++ cpu ++ " }\n"

/-- The target attributes of sm_100a. -/
def sm100a : String := "\"target-cpu\"=\"sm_100a\" \"target-features\"=\"+ptx88,+sm_100a\""

/-- Lane `tid`'s binary32 operand: the word `a` on lane 0 and `b` on lane 1. -/
def fval (a b : Nat) : String :=
  s!"%b = select i1 %c, i32 {a}, i32 {b}\n%x = bitcast i32 %b to float\n"

/-- Lane `%t`'s operand `%t + 5`: 5 and 6. -/
def add5 : String := "%x = add i32 %t, 5\n"

/-- Lane `%t`'s operand `2 %t - 1`: -1 and 1. -/
def pm1 : String := "%d = mul i32 %t, 2\n%x = sub i32 %d, 1\n"

/-- Run `src` on two threads of one block and give the first two words of the buffer. -/
def run2 (src : String) : Except String (List Val) := runText src 2 one 2

/-- Text `s` contains `sub`. -/
def has (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- The words of a run, or its fault. -/
def show2 (r : Except String (List Val)) : String :=
  match r with
  | .ok vs => toString (vs.map fun v => match v with
    | .poison => "poison"
    | v => (v.word?.map toString).getD "?")
  | .error e => e

/--
info: [11, 11]
[1, 1]
[4294967295, 4294967295]
[1065353216, 1065353216]
-/
#guard_msgs in
#eval show IO Unit from do
  IO.println (show2 (run2 (kernel add5 "add.u32" "=r,r,i")))
  IO.println (show2 (run2 (kernel pm1 "min.u32" "=r,r,i")))
  IO.println (show2 (run2 (kernel pm1 "min.s32" "=r,r,i")))
  IO.println (show2 (runText (kernel (fval 0xbf800000 0x3f800000) "max.NaN.f32" "=f,f,i"
    (ty := "float") (cpu := sm100a)) 2 one 2 (ty := .fp .float)))

-- `max.NaN.f32` of a NaN and 1 is refused, the whole message checked
#guard show2 (runText (kernel (fval 0x7fc00000 0x3f800000) "max.NaN.f32" "=f,f,i"
  (ty := "float") (cpu := sm100a)) 2 one 2 (ty := .fp .float)) == err (.unsupported nanWhy)

/-! Refusals: the member mask, a returned lane, different collectives, and the targets of the
binary32 forms. -/

#guard has (show2 (run2 (kernel add5 "add.u32" "=r,r,i" (mask := "3"))))
  "partial member mask"
#guard has (show2 (run2 (kernel add5 "add.u32" "=r,r,i"
  (first := "ret void\n")))) "returned lane"
#guard has (show2 (run2 (kernel add5 "add.u32" "=r,r,i"
  (first := "%e = call i32 asm sideeffect \"redux.sync.or.b32 $0, $1, $2;\", \"=r,r,i\"\
    (i32 %t, i32 -1)\nbr label %join\n")))) "different collectives"

/-- The importer's result on kernel text `src` at NVPTX's layout. -/
def importText (src : String) : String :=
  match importBytes (Target.nvptx.layoutLine ++ src).toUTF8 with
  | .ok _ => "accepted"
  | .error e => e

-- the launch's check (`Func.targetBad`) refuses the binary32 form at sm_80 and at sm_100
#guard has (show2 (run2 (kernel (fval 0 0) "max.NaN.f32" "=f,f,i" (ty := "float"))))
  "requires sm_100 or higher"
#guard has (show2 (run2 (kernel (fval 0 0) "max.NaN.f32" "=f,f,i" (ty := "float")
  (cpu := "\"target-cpu\"=\"sm_100\" \"target-features\"=\"+ptx88,+sm_100\""))))
  "requires one of the targets sm_100a from PTX ISA version 8.6, sm_100f from PTX ISA version 8.8"
#guard importText (kernel (fval 0 0) "max.NaN.f32" "=f,f,i" (ty := "float") (cpu := sm100a)) ==
  "accepted"
-- the other targets of sm_100f's family features (PTX ISA 9.5 section 11.1.2, Table 70) run it,
-- and sm_101f and sm_120f, of the sm_11x and sm_12x families, are refused
#guard ["sm_100f", "sm_103f", "sm_103a", "sm_107f", "sm_107a"].all fun t =>
  (runText (kernel (fval 0xbf800000 0x3f800000) "max.NaN.f32" "=f,f,i" (ty := "float")
    (cpu := s!"\"target-cpu\"=\"{t}\" \"target-features\"=\"+ptx94,+{t}\"")) 2 one 2
    (ty := .fp .float)).isOk
#guard has (show2 (run2 (kernel (fval 0 0) "max.NaN.f32" "=f,f,i" (ty := "float")
  (cpu := "\"target-cpu\"=\"sm_101f\" \"target-features\"=\"+ptx94,+sm_101f\"")))) "requires one of"
#guard has (show2 (run2 (kernel (fval 0 0) "max.NaN.f32" "=f,f,i" (ty := "float")
  (cpu := "\"target-cpu\"=\"sm_120f\" \"target-features\"=\"+ptx94,+sm_120f\"")))) "requires one of"
#guard importText (kernel add5 "add.u32" "=r,r,i") == "accepted"
-- a register mask under constraint `i`
#guard has (importText (kernel add5 "add.u32" "=r,r,i" (mask := "%t")))
  "no integer constant, under constraint i"
#guard importText (kernel add5 "add.u32" "=r,r,r" (mask := "%t")) == "accepted"

/-! The sweep's files. -/

/--
info: accepted
accepted
-/
#guard_msgs (whitespace := lax) in
#eval show IO Unit from do
  for f in ["fuzz_moe_router_single_group_router_float32_t128_14885df3.nvptx.ll",
      "fuzz_mla_decode_softmax_warp_float32_4_fused_True_3ba5949e.nvptx.ll"] do
    let b ← IO.FS.readBinFile ("tests/sweep/483e1348/" ++ f)
    IO.println (match importBytes b with | .ok _ => "accepted" | .error e => e)

end MojoProofTest.Redux
