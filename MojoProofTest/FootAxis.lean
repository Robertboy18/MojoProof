import MojoProofTest.FootTrip

/-!
# Tests of the special registers at every dimension

`Sym.Kernel.sregOf` (MojoProof/Kernels/FootRead.lean) and the readers built on it
(`Sym.Kernel.wordWith`, `Sym.Kernel.wordW_val`) at the naive matrix product's newer build
without `fmul contract` (`Nightly.naiveOffNew`, the build `off` of
MojoProofTest/FootLoop.lean; tests/corpus/mgemm_nocontract_dev2026112705/, its file
`g_matmul_kernel_naive_float32_float32_float32_True_16_343aedc5.nvptx.ll`, whose lines are cited),
on its path into the loop (the entry block `%6`, then block `%45`) with the last block's exit
made `ret` (`pathR`), thread 0 of its launch on one thread (`VO`, the fixtures of
MojoProofTest/FootLoopEval.lean). Its block `%6` reads `tid.y`, `ctaid.y` and `ntid.y` (`%28`,
`%30`, `%32`, IR lines 29, 31, 33; declared `noundef range(i32 0, 1024)`, `range(i32 0, 65535)`
and `range(i32 1, 1025)`, lines 97, 100, 103) and builds `%37`, the 32-bit `mul` by 768 of the
`trunc` of `ctaid.y * ntid.y + tid.y` (lines 30-38). Each test is of this one program.

* `axis_sregs`: `Kernel.sregOf` reads registers 28, 30 and 32 as `tid`, `ctaid` and `ntid` at
  `y`.
* `axis_word37`: `Kernel.wordWith` reads register 37 at 32 bits at the end of the path.
* `axis_val37`: `Kernel.wordW_val` at the footprint `Kernel.footOf` gives `off` of no path,
  `Launch.one`, thread 0 and `VO`: register 37 holds a 32-bit word after the path's blocks
  (`Valuation.lastWith`).
* `axis_unknown`: at `offX`, `off` with the `y` registers' names dropped from its intrinsics
  table, the reader refuses register 37 and still reads register 26 (built from the `x`
  registers) at 32 bits.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootLoopEval MojoProofTest.FootTrip

namespace MojoProofTest.FootAxis

/-- `off`'s program (a notation, not a second definition of `Nightly.naiveOffNew.prog`). -/
local notation "offP" => Nightly.naiveOffNew.prog
/-- `off`'s kernel (a notation for `Nightly.naiveOffNew.fn_0`). -/
local notation "offFn" => Nightly.naiveOffNew.fn_0

/-- The blocks after the entry block on the path into `off`'s loop (`offCF.1.E`, block `%45`),
each with its exit made `ret`. -/
def pathR : List (Nat × List Cond × Summary) :=
  offCF.1.E.map fun b => (b.1, b.2.1, { b.2.2 with exit := .ret })

/-- The context of `pathR`'s last block, the latest first. -/
def ctxR : List Summary :=
  (((offCF.1.l, offCF.1.ds, offCF.1.S) :: pathR).map (·.2.2)).reverse

/-- **No block of the path exits by a `phi`**: the entry block's exit is no `phi` (`off_E`,
`Kernel.flat_dropLast`) and `pathR`'s blocks exit by `ret`. -/
theorem pathR_x : ∀ b ∈ (offCF.1.l, offCF.1.ds, offCF.1.S) :: pathR, ∀ x d e,
    b.2.2.exit ≠ .phi x d e := by
  intro b hb x d e
  rcases List.mem_cons.1 hb with rfl | hb
  · have hl : offCF.1.E.length = 1 := by decide +kernel
    exact Kernel.flat_dropLast off_E _ (by
      rw [List.dropLast_cons_of_ne_nil (List.ne_nil_of_length_pos (by omega))]
      exact List.mem_cons_self) x d e
  · obtain ⟨a, -, rfl⟩ := List.mem_map.1 hb
    exact fun h => by cases h

/-- **The path's blocks are ordered** (`Kernel.ordered`; the kernel decides it). -/
theorem pathR_o : ∀ b ∈ (offCF.1.l, offCF.1.ds, offCF.1.S) :: pathR,
    Kernel.ordered b.2.2 = true :=
  List.all_eq_true.1 (by decide +kernel)

/-- **`Kernel.sregOf` reads the `y` special registers**: registers 28, 30 and 32 (`%28`, `%30`,
`%32`) at the end of the path are `tid`, `ctaid` and `ntid` at `y`, their declarations' ranges
keeping every word of a valid launch (the kernel decides it). -/
theorem axis_sregs : [28, 30, 32].map (fun r => Kernel.sregOf offP offFn 40 ctxR (.reg r)) =
    [some (.tid, .y), some (.ctaid, .y), some (.ntid, .y)] := by decide +kernel

/-- **`Kernel.wordWith` reads register 37 at 32 bits** at the end of the path (`%37`, built from
`ctaid.y`, `ntid.y` and `tid.y`; the kernel decides it). -/
theorem axis_word37 : Kernel.wordWith offP offFn 40 [] false 64 ctxR (.reg 37) = some 32 := by
  decide +kernel

/-- **Register 37 holds a 32-bit word after the path's blocks** (`Valuation.lastWith` of `VO` on
`pathR`): `Kernel.wordW_val` at the footprint `Kernel.footOf` gives `off` of no path, which
admits `Launch.one`, thread 0 and `VO` (its environment is the launch's thread 0's), no scalars,
no loads asked, the path's blocks without `phi` exits (`pathR_x`) and ordered (`pathR_o`), and
`axis_word37`. A test of the reader at this one path, launch and valuation. -/
theorem axis_val37 : ∃ b : BitVec 32, (SVal.reg 37).eval
    (VO.lastWith false offCF.1.l offCF.1.S pathR).1
    (vals (VO.lastWith false offCF.1.l offCF.1.S pathR).1
      (VO.lastWith false offCF.1.l offCF.1.S pathR).2.2.nodes) = .ok (.bits 32 b) := by
  have hl : ((Kernel.footOf offP offFn []).map (·.launch Launch.one)) = some true := by
    decide +kernel
  match hF : Kernel.footOf offP offFn [] with
  | none => rw [hF] at hl; cases hl
  | some F =>
    rw [hF] at hl
    exact Kernel.wordW_val (L := Launch.one) (n := 0) (fuel := 40) (sc := []) (ld := false) hF
      (Option.some.inj hl) (by decide) (fun _ _ _ _ h => by simp at h) rfl rfl rfl 64 pathR_x
      pathR_o (fun h => absurd h Bool.false_ne_true) axis_word37

/-- `off` with the names of the `y` special registers dropped from its intrinsics table (a
mutant: its calls of `tid.y`, `ctaid.y` and `ntid.y` name no known register). -/
def offX : Program :=
  { Nightly.naiveOffNew.prog with
    intrinsics := Nightly.naiveOffNew.prog.intrinsics.filter fun gi => !(gi.2 matches .sreg _ .y) }

/-- **The reader refuses a call of an unknown register**: at `offX`, `Kernel.wordWith` reads no
word of register 37 and still reads register 26 (`%26`, built from `ctaid.x`, `ntid.x` and
`tid.x`) at 32 bits (the kernel decides both). -/
theorem axis_unknown : Kernel.wordWith offX offFn 40 [] false 64 ctxR (.reg 37) = none ∧
    Kernel.wordWith offX offFn 40 [] false 64 ctxR (.reg 26) = some 32 := by
  decide +kernel

end MojoProofTest.FootAxis
