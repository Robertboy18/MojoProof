import MojoProof.Kernels.FootFams
import MojoProofTest.Formats
import MojoProofTest.PreDec
import MojoProofTest.SweepSafe

/-!
# Footprint families and their callers

`mojo_foot` (MojoProof/Kernels/FootCmd.lean) at the f16 and bf16 compiles of vector_addition, and
one concrete caller of each family of MojoProof/Kernels/FootFams.lean and of these:

* `v16_safe`: tests/corpus/vadd16/ (IR b15c0625, `half`, MojoProofTest.v16, imported in
  MojoProofTest/Formats.lean); `vb16_safe`: tests/corpus/vaddbf16/ (IR de5bc266, `bfloat`,
  MojoProofTest.vb16). Each is `Kernel.Safe` at every launch of its footprint's launch test
  (`hL`), arguments and memory of its caller's side (`hP`) and admission, with no premise `hsh`.
  Next to `vadd.family` at `.half` and `.bfloat` (MojoProof/Kernels/Formats.lean: `Kernel.Sound`
  of vector_addition retyped, at `Map2.Pre`), these are at the compiled files' own programs, at
  every admission and at `Kernel.Foot.Pre`. Neither file is a Modular function (their sources
  are this repository's, tests/corpus/MANIFEST.tsv).
* The callers `vmul_at`, `vsub_at`, `v16_at` and `vb16_at`, one each at 2 blocks of 2 threads
  (`launch2 2 1 2 1`) on three buffers of 4 zero elements of the file's format, the inputs
  read-only (`Witness.mem`) and the count 4 (`MojoProofTest.PreDec.wargs`): the launch test by
  `decide +kernel` and the caller's side by `Kernel.Foot.pre?_sound` at `Witness.mem_free` and
  `Kernel.Foot.pre?` by `decide +kernel`, at every admission; so no family is vacuous.
* The witnesses `mojo_foot` adds (`n.wit`): `vmul_safe.wit`'s statement, one thread on three
  empty buffers at count 0, and the axioms of `v16_safe.wit` pinned. Two synthetic programs
  refused at their witness, each with an accepted neighbour: `retK` (MojoProofTest/PreDec.lean,
  a `ret void` kernel of one `i32`) with `"nvvm.reqntid"="1,2,1"` (`reqP`), whose witness launch
  of one block of 1 by 2 by 1 threads its footprint's launch test (one-dimensional) refuses, as it
  refuses every launch the attribute admits (the family is vacuous), next to
  `"nvvm.reqntid"="1"`, accepted (`req1Fam.wit`, one thread); and vector_addition with its count
  given `range(i32 -1, 0)` and `"nvvm.reqntid"="1"` (`fnNeg`, `vaddReq`), whose one admitted
  word, -1, is not below the count's bound `2 ^ 31`, next to `range(i32 1, 5)` (`fnPos`),
  accepted at the count 1 (its least admitted word) on buffers of 4 zero bytes (`posFam.wit`).
* A name already declared: `mojo_foot v16_safe` again is refused (`#guard_msgs`), naming
  `v16_safe.foot`; next to it, `mojo_foot v16_again` at the same program and kernel adds its four
  names as aliases of `v16_safe`'s (`v16_safe.foot`, `v16_safe.foot_eq`, `v16_safe` and
  `v16_safe.wit`), checked by `getAliases`.
* The refusals, each under `#guard_msgs`, nothing added: `bitonic_global_step`
  (MojoProofTest/SweepSafe.lean's `bt`), of whose paths `Kernel.footOf` gives no footprint; and
  three synthetic programs written here from vector_addition's (`vaddWith`), not corpus files:
  its kernel with the first parameter's `byval` written twice (`fnByval2`) and with that
  parameter a struct, not a pointer, still `byval` (`fnByvalNp`), both refused by
  `Kernel.byvalOne`, and its module with a `constant` global in address space 1 (`vaddGlobal`),
  which `Kernel.footOf` accepts and `Kernel.progOk`'s test of the globals (`Kernel.globalsOk`)
  refuses. `mojo_kernel` refuses all three first, so each reuses an entry check proved here.
-/

namespace MojoProofTest.FootFams

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels MojoProofTest.PreDec

mojo_foot v16_safe := MojoProofTest.v16.prog MojoProofTest.v16.fn_0

mojo_foot vb16_safe := MojoProofTest.vb16.prog MojoProofTest.vb16.fn_0

/-- Three buffers of 4 zero elements of `w` bytes at layout `l`, the inputs read-only. -/
def mem4 (l : Layout) (w : Nat) : Mem :=
  Witness.mem l (List.replicate 3 (w, List.replicate 4 0)) [true, true, false]

/-- **`vmul_safe` has a caller**: at 2 blocks of 2 threads on 4 floats (`mem4`, `wargs 4`), at every
admission. -/
theorem vmul_at (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe Kernels.vmul.prog Kernels.vmul.fn_0 (launch2 2 1 2 1) (wargs 4)
      (mem4 Kernels.vmul.prog.layout 4) adm (fun m => some m.blocks) :=
  vmul_safe (by decide +kernel) (Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel))

/-- **`vsub_safe` has a caller**: at 2 blocks of 2 threads on 4 floats (`mem4`, `wargs 4`), at every
admission. -/
theorem vsub_at (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe Kernels.vsub.prog Kernels.vsub.fn_0 (launch2 2 1 2 1) (wargs 4)
      (mem4 Kernels.vsub.prog.layout 4) adm (fun m => some m.blocks) :=
  vsub_safe (by decide +kernel) (Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel))

/-- **`v16_safe` has a caller**: at 2 blocks of 2 threads on 4 halves (`mem4`, `wargs 4`), at every
admission. -/
theorem v16_at (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe MojoProofTest.v16.prog MojoProofTest.v16.fn_0 (launch2 2 1 2 1) (wargs 4)
      (mem4 MojoProofTest.v16.prog.layout 2) adm (fun m => some m.blocks) :=
  v16_safe (by decide +kernel) (Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel))

/-- **`vb16_safe` has a caller**: at 2 blocks of 2 threads on 4 bfloats (`mem4`, `wargs 4`), at
every admission. -/
theorem vb16_at (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe MojoProofTest.vb16.prog MojoProofTest.vb16.fn_0 (launch2 2 1 2 1) (wargs 4)
      (mem4 MojoProofTest.vb16.prog.layout 2) adm (fun m => some m.blocks) :=
  vb16_safe (by decide +kernel) (Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel))

/-- info: 'MojoProofTest.FootFams.v16_safe' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms v16_safe

/-- error: mojo_foot: Kernel.footOf gives no footprint of the paths
MojoProofTest.SweepSafe.bitonicT.paths of MojoProofTest.SweepSafe.bt.fn_0 -/
#guard_msgs (whitespace := lax) in
mojo_foot bitonicFam := MojoProofTest.SweepSafe.bt.prog MojoProofTest.SweepSafe.bt.fn_0

/-- vector_addition's program (tests/corpus/vadd, `Kernels.vadd`) with its kernel replaced by `f`
(the entry of the kernel's name, so `Program.entry` gives `f`) and the global `gs` appended to the
module's globals: synthetic programs for `mojo_foot`'s refusals, written here, not imported. -/
def vaddWith (f : Func) (gs : Array Global) : Program :=
  { Kernels.vadd.prog with module := { Kernels.vadd.prog.module with
      funcs := Kernels.vadd.prog.module.funcs.map fun g => if g.name == f.name then f else g
      globals := Kernels.vadd.prog.module.globals ++ gs } }

/-- vector_addition's kernel with its first parameter's attributes `byval(T)` written twice. -/
def fnByval2 : Func :=
  { Kernels.vadd.fn_0 with params := Kernels.vadd.fn_0.params.modifyHead fun p =>
      { p with attrs := p.attrs ++ p.attrs.filter (· matches .ty "byval" _) } }

/-- vector_addition's kernel with its first parameter of struct type `{ptr addrspace(1)}`, not a
pointer, still marked `byval`. -/
def fnByvalNp : Func :=
  { Kernels.vadd.fn_0 with params := Kernels.vadd.fn_0.params.modifyHead fun p =>
      { p with ty := .struct [.ptr 1] } }

/-- vector_addition's program with a `constant` global in address space 1 initialized with
`zeroinitializer` appended, which `Kernel.globalsOk` refuses (not shared, initialized, constant);
the kernel unchanged. -/
def vaddGlobal : Program :=
  vaddWith Kernels.vadd.fn_0 #[⟨"g", [], 1, true, .int 32, some .zero, none⟩]

/-! `mojo_kernel` refuses these programs (its start asks the module's globals to be empty and its
proofs ask `rfl` of the parameters), so each refusal below reuses an entry check proved here, a
theorem named `covers` (`coversFor`'s earlier theorem), and reaches `mojo_foot`'s own tests. -/

/-- The entry check of vector_addition's paths at `fnByval2`. By `decide +kernel`. -/
theorem byval2.covers : coversEntry (vaddWith fnByval2 #[]) fnByval2 Kernels.vadd.paths = true := by
  decide +kernel

/-- The entry check of vector_addition's paths at `fnByvalNp`. By `decide +kernel`. -/
theorem byvalNp.covers :
    coversEntry (vaddWith fnByvalNp #[]) fnByvalNp Kernels.vadd.paths = true := by
  decide +kernel

/-- The entry check of vector_addition's paths in `vaddGlobal`. By `decide +kernel`. -/
theorem global.covers : coversEntry vaddGlobal Kernels.vadd.fn_0 Kernels.vadd.paths = true := by
  decide +kernel

/-- error: mojo_foot: Kernel.footOf refuses fnByval2: a parameter is marked byval twice, is no
pointer marked byval, or is a byval pointer of a nonzero address space (Kernel.byvalOne) -/
#guard_msgs (whitespace := lax) in
mojo_foot byval2Fam := (vaddWith fnByval2 #[]) fnByval2

/-- error: mojo_foot: Kernel.footOf refuses fnByvalNp: a parameter is marked byval twice, is no
pointer marked byval, or is a byval pointer of a nonzero address space (Kernel.byvalOne) -/
#guard_msgs (whitespace := lax) in
mojo_foot byvalNpFam := (vaddWith fnByvalNp #[]) fnByvalNp

/-- error: mojo_foot: Kernel.progOk fails at Kernels.vadd.fn_0: a global of the module is not
shared, or is initialized other than by undef, or is constant (Kernel.globalsOk) -/
#guard_msgs (whitespace := lax) in
mojo_foot globalFam := vaddGlobal Kernels.vadd.fn_0

/-! ### Witnesses -/

/-- `vmul_safe`'s witness: one thread (`launch2 1 1 1 1`, vector_multiply has no
`"nvvm.reqntid"`), its three buffers empty (the extent at count 0, the least word below the
count's bound), the inputs read-only, and the count 0. -/
example : Kernel.Foot.launch vmul_safe.foot (launch2 1 1 1 1) = true ∧
    Kernel.Foot.Pre vmul_safe.foot Kernels.vmul.fn_0 Kernels.vmul.prog.layout
      [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
       .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
       .agg [Witness.ptr 3, .agg [.agg [.agg []], .agg [.agg []]]], Witness.int 32 0]
      (Witness.mem Kernels.vmul.prog.layout [(1, List.replicate 0 0), (1, List.replicate 0 0),
        (1, List.replicate 0 0)] [true, true, false]) :=
  vmul_safe.wit

/-- info: 'MojoProofTest.FootFams.v16_safe.wit' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms v16_safe.wit

/-- `retK` with its function attributes group 0 of its module. -/
def reqK : Func := { retK with group := some 0 }

/-- `retP` with its kernel `reqK`, whose group 0 is the one string attribute
`"nvvm.reqntid"="v"`: synthetic programs for `mojo_foot`'s witness launch, written here. -/
def reqP (v : String) : Program :=
  { retP with
    module := { retP.module with
      funcs := #[reqK]
      attrGroups := #[(0, [.str "nvvm.reqntid" v])] } }

/-- The entry check of `retK`'s path at `reqP "1,2,1"`. By `decide +kernel`. -/
theorem req121.covers : coversEntry (reqP "1,2,1") reqK retPaths = true := by decide +kernel

/-- The entry check of `retK`'s path at `reqP "1"`. By `decide +kernel`. -/
theorem req1.covers : coversEntry (reqP "1") reqK retPaths = true := by decide +kernel

/-- error: mojo_foot: the footprint's launch test refuses the witness launch of reqK, one block
of 1 by 2 by 1 threads (nvvm.reqntid) -/
#guard_msgs (whitespace := lax) in
mojo_foot req121Fam := (reqP "1,2,1") reqK

mojo_foot req1Fam := (reqP "1") reqK

/-- `req1Fam`'s witness: one thread (`"nvvm.reqntid"="1"`), the argument the word 0, no buffer. -/
example : Kernel.Foot.launch req1Fam.foot (launch2 1 1 1 1) = true ∧
    Kernel.Foot.Pre req1Fam.foot reqK (reqP "1").layout [Witness.int 32 0]
      (Witness.mem (reqP "1").layout []) :=
  req1Fam.wit

/-- vector_addition's kernel with its count (parameter 3) also given `range(i32 lo, hi)`. -/
def fnRange (lo hi : Int) : Func :=
  let p := Kernels.vadd.fn_0.params[3]!
  let q := { p with attrs := p.attrs ++ [.range (.int 32) lo hi] }
  { Kernels.vadd.fn_0 with params := Kernels.vadd.fn_0.params.set 3 q }

/-- `fnRange (-1) 0`: the count's one admitted word is -1 (`2 ^ 32 - 1`). -/
def fnNeg : Func := fnRange (-1) 0

/-- `fnRange 1 5`: the count's admitted words are 1 to 4. -/
def fnPos : Func := fnRange 1 5

/-- vector_addition's program with the kernel `f` put first in its module's functions (so
`Program.entry` gives `f`, and `rfl` proves it) and `"nvvm.reqntid"="1"` added to its module's
attribute group 0 (vector_addition's kernel's group): synthetic programs for `mojo_foot`'s
witness, written here. -/
def vaddReq (f : Func) : Program :=
  { Kernels.vadd.prog with module := { Kernels.vadd.prog.module with
      funcs := ⟨f :: Kernels.vadd.prog.module.funcs.toList⟩
      attrGroups := Kernels.vadd.prog.module.attrGroups.modify 0 fun (k, xs) =>
        (k, xs ++ [.str "nvvm.reqntid" "1"]) } }

/-- The entry check of vector_addition's paths at `fnNeg` in `vaddReq fnNeg`. By
`decide +kernel`. -/
theorem neg.covers : coversEntry (vaddReq fnNeg) fnNeg Kernels.vadd.paths = true := by
  decide +kernel

/-- The entry check of vector_addition's paths at `fnPos` in `vaddReq fnPos`. By
`decide +kernel`. -/
theorem pos.covers : coversEntry (vaddReq fnPos) fnPos Kernels.vadd.paths = true := by
  decide +kernel

/-- error: mojo_foot: no witness of the footprint of fnNeg: no 32-bit word of parameter a3 is
below its bound 2147483648 and in its range attributes (range(i32 -1, 0)) -/
#guard_msgs (whitespace := lax) in
mojo_foot negFam := (vaddReq fnNeg) fnNeg

mojo_foot posFam := (vaddReq fnPos) fnPos

/-- `posFam`'s witness: one thread (`"nvvm.reqntid"="1"`), three buffers of 4 zero bytes (the
extent at count 1), the inputs read-only, and the count 1, the least word of `range(i32 1, 5)`. -/
example : Kernel.Foot.launch posFam.foot (launch2 1 1 1 1) = true ∧
    Kernel.Foot.Pre posFam.foot fnPos (vaddReq fnPos).layout
      [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
       .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
       .agg [Witness.ptr 3, .agg [.agg [.agg []], .agg [.agg []]]], Witness.int 32 1]
      (Witness.mem (vaddReq fnPos).layout [(1, List.replicate 4 0), (1, List.replicate 4 0),
        (1, List.replicate 4 0)] [true, true, false]) :=
  posFam.wit

/-! ### Names already declared -/

/-- error: mojo_foot: v16_safe.foot is already declared -/
#guard_msgs (whitespace := lax) in
mojo_foot v16_safe := MojoProofTest.v16.prog MojoProofTest.v16.fn_0

mojo_foot v16_again := MojoProofTest.v16.prog MojoProofTest.v16.fn_0

-- `v16_again`'s names: aliases of `v16_safe`'s, no declaration
open Lean in
run_meta do
  let env ← getEnv
  let ns := `MojoProofTest.FootFams
  for (c, d) in [(`v16_again.foot, `v16_safe.foot), (`v16_again.foot_eq, `v16_safe.foot_eq),
      (`v16_again, `v16_safe), (`v16_again.wit, `v16_safe.wit)] do
    unless getAliases env (ns ++ c) false == [ns ++ d] && !env.contains (ns ++ c) do
      throwError "{ns ++ c} is not an alias of {ns ++ d}"

end MojoProofTest.FootFams
