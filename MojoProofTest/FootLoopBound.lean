import MojoProof.Kernels.FootLoopBound
import MojoProofTest.FootTrip

/-!
# Tests of the counted loop's bound at the head of the loop

MojoProof/Kernels/FootLoopBound.lean at the contract-off naive matrix product's newer build
(`MojoProofTest.Nightly.naiveOffNew`, the build `off` of MojoProofTest/FootTrip.lean), one kernel.

* `off_ordered`: the blocks of the path into `off`'s loop read only nodes before them
  (`Kernel.ordered`, the kernel decides it).
* `off_bound`: at every valuation of `off`'s kernel whose registers naming its integer parameters
  hold the words of an argument list, the header's bound is a word at the head of the loop after
  the path into it (`Kernel.BoundAt`, the field `bound` of `Kernel.LoopRun`), by
  `Kernel.loopOf_bound`; `off_bound_VO` is it at thread 0's valuation of
  MojoProofTest/FootTrip.lean.
* `off_inPhis`, `off_phis`: the header's `phi`s take literals from the path in, so
  `Kernel.PhisOn` (the field `phis` of `Kernel.LoopRun`) holds at every valuation, by
  `Kernel.phisOn_lit`; a mutant chain whose path in is the round takes registers and is refused.
* `off_exitTo`, `off_edge`: the path in's last exit goes to the header at its position whatever the
  values, so `EdgeWith` (the field `edge`) follows from the walk of the path in
  (`Kernel.edgeWith_of_walk`); mutants at another position and at the header's own exit.
* `off_back`: the round's back edge (`Kernel.roundEdges`); a mutant latch target.
* `off_lastOf`, `off_backPhis`, `off_back_phis`: the back edge's `phi`s from the latch's
  obligations (`Kernel.backPhis_on`); a mutant without the obligations is refused.
* `off_retEnd`, `off_exit`: the run out of the loop to `ret` from the walk of the path out and the
  property at its last block's entry (`Kernel.retWith_of_walk`); a mutant at the round.
* `off_loopDec`, `off_loopRun`: `Kernel.loopDec` at `off`'s latch's obligations, and
  `Kernel.LoopRun` from the pieces that remain (`Kernel.loopRun_of`); a mutant without the
  obligations is refused.
* Mutants: `Kernel.tripOf` reads a literal bound, and `llvm.smax` of `K` and the literal 0, at
  the comparison's width; at another width it refuses each.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootLoopEval MojoProofTest.FootTrip

namespace MojoProofTest.FootLoopBound

/-- The blocks of the path into `off`'s loop read only nodes before them (the kernel decides
it). -/
theorem off_ordered :
    ∀ b ∈ (offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E, Kernel.ordered b.2.2 = true := by
  decide +kernel

/-- **`off`'s bound is a word at the head of the loop**, at every valuation `V` of `off`'s kernel
and argument list `args` whose words the registers naming the integer parameters hold in `V`:
`Kernel.loopOf_bound` at `off_loopOf`, `off_loops`, `off_E` and `off_ordered`. -/
theorem off_bound {V : Valuation} (hF : V.fn = Nightly.naiveOffNew.fn_0) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf Nightly.naiveOffNew.fn_0 r = some q →
      (Nightly.naiveOffNew.fn_0.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x)) :
    ∃ w B, Kernel.BoundAt offL.H (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V) w B :=
  Kernel.loopOf_bound off_loopOf off_loops hF off_E off_ordered hA

/-- `off_bound` at thread 0's valuation `VO` and the arguments `NaiveThread.argsN`. -/
theorem off_bound_VO :
    ∃ w B, Kernel.BoundAt offL.H (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E VO) w B :=
  off_bound rfl off_A

/-- The register naming `off`'s parameter 5, `K` (`i32`). -/
def regK : Nat :=
  (Nightly.naiveOffNew.fn_0.params[5]?.bind (·.name)).getD 0

/-- A block whose node 0 is `llvm.smax` of `K` and the literal 0 of `w` bits. -/
def smaxAt (w : Nat) : Summary := ⟨[.minmax true true (.reg regK) (.int w 0)], [], [], [], .ret, 1⟩

#guard (Kernel.tripOf Nightly.naiveOffNew.fn_0 2 32 [smaxAt 32] (.node 0)).isSome

-- A mutant: the literal 0 of `llvm.smax` of 64 bits at a comparison of 32 bits.
#guard (Kernel.tripOf Nightly.naiveOffNew.fn_0 2 32 [smaxAt 64] (.node 0)).isNone

#guard (Kernel.tripOf Nightly.naiveOffNew.fn_0 2 64 [] (.int 64 8)).isSome

-- A mutant: a literal bound of 32 bits at a comparison of 64 bits.
#guard (Kernel.tripOf Nightly.naiveOffNew.fn_0 2 64 [] (.int 32 8)).isNone

/-- `off`'s header's `phi`s take literals from the path into its loop (`Kernel.inPhis`). -/
theorem off_inPhis : Kernel.inPhis Nightly.naiveOffNew.fn_0 offCF.1 offL.h = true := by
  decide +kernel

/-- **`off`'s header's `phi`s on the path in**, at every flag and valuation (`Kernel.PhisOn`, the
field `phis` of `Kernel.LoopRun`): `Kernel.phisOn_lit` at `off_inPhis`. -/
theorem off_phis (c : Bool) (V : Valuation) :
    Kernel.PhisOn c Nightly.naiveOffNew.fn_0 offL.h V offCF.1.l offCF.1.S offCF.1.E :=
  Kernel.phisOn_lit off_inPhis V

-- A mutant: from the round's last block the header's `phi`s take registers, not literals.
#guard !Kernel.inPhis Nightly.naiveOffNew.fn_0
  { offCF.1 with l := offL.h, S := offL.H, E := offL.B } offL.h

/-- `off`'s path in ends with an exit to the header at its position whatever the values. -/
theorem off_exitTo : Kernel.exitTo Nightly.naiveOffNew.fn_0 offL.h offL.p
    (Kernel.lastOf offCF.1.l offCF.1.S offCF.1.E).2.exit = true := by
  decide +kernel

/-- **`off`'s edge into the header from the walk of the path in**, at every flag and valuation of
`off`'s kernel (`EdgeWith`, the field `edge` of `Kernel.LoopRun`): `Kernel.edgeWith_of_walk` at
`off_exitTo`. -/
theorem off_edge {c : Bool} {V : Valuation} (hF : V.fn = Nightly.naiveOffNew.fn_0)
    (hw : WalkWith c V ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E)) :
    EdgeWith c offL.h offL.p V offCF.1.l offCF.1.ds offCF.1.S offCF.1.E :=
  Kernel.edgeWith_of_walk hF off_exitTo hw

-- Mutants: the path in's last exit at another position, and the header's exit (a branch on the
-- round's guard), are refused.
#guard !Kernel.exitTo Nightly.naiveOffNew.fn_0 offL.h (offL.p + 1)
  (Kernel.lastOf offCF.1.l offCF.1.S offCF.1.E).2.exit
#guard !Kernel.exitTo Nightly.naiveOffNew.fn_0 offL.h offL.p offL.H.exit

/-- **`off`'s round's back edge**, at every flag and valuation of `off`'s kernel (the third part
of the field `rounds` of `Kernel.LoopRun`): `Kernel.roundEdges`, its loop path one block after the
header, its latch a branch to the header. -/
theorem off_back (c : Bool) {V' : Valuation} (hF : V'.fn = Nightly.naiveOffNew.fn_0) :
    (V'.lastWith c offL.h offL.H offL.B).2.2.exit.dest (V'.lastWith c offL.h offL.H offL.B).1
        (vals (V'.lastWith c offL.h offL.H offL.B).1
          (V'.lastWith c offL.h offL.H offL.B).2.2.nodes) = some offL.h ∧
      (V'.lastWith c offL.h offL.H offL.B).2.2.exit.pc V'.fn offL.h = offL.p :=
  (Kernel.roundEdges (by decide +kernel) (by decide +kernel) hF).2

-- A mutant: the latch's exit is refused as an exit to another block.
#guard !Kernel.exitTo Nightly.naiveOffNew.fn_0 (offL.h + 1) offL.p
  (Kernel.lastOf offL.h offL.H offL.B).2.exit

/-- `off`'s latch: the last block of its loop path. -/
def offLatch : Nat × List Cond × Summary := (offL.B.getLast?).getD (offL.h, offL.dh, offL.H)

/-- `off`'s round ends at its latch (`Kernel.lastOf`). -/
theorem off_lastOf : Kernel.lastOf offL.h offL.H offL.B = (offLatch.1, offLatch.2.2) := by
  decide +kernel

/-- `off`'s header's `phi`s take, from its latch, literals or registers its obligations evaluate
(`Kernel.backPhis`). -/
theorem off_backPhis :
    Kernel.backPhis Nightly.naiveOffNew.fn_0 offL.h offLatch.1 offLatch.2.1 offLatch.2.2 =
      true := by
  decide +kernel

/-- **`off`'s back edge's `phi`s from its latch's obligations**, at every flag and valuation at
whose latch entry the latch's obligations hold (`Kernel.PhisOn`, the fourth part of the field
`rounds` of `Kernel.LoopRun`): `Kernel.backPhis_on` at `off_lastOf` and `off_backPhis`. -/
theorem off_back_phis {c : Bool} {V' : Valuation}
    (hd : ∀ d ∈ offLatch.2.1, d.Holds (V'.lastWith c offL.h offL.H offL.B).1
      (vals (V'.lastWith c offL.h offL.H offL.B).1 offLatch.2.2.nodes)) :
    Kernel.PhisOn c Nightly.naiveOffNew.fn_0 offL.h V' offL.h offL.H offL.B :=
  Kernel.backPhis_on off_lastOf off_backPhis hd

-- A mutant: without the latch's obligations its registers are refused.
#guard !Kernel.backPhis Nightly.naiveOffNew.fn_0 offL.h offLatch.1 [] offLatch.2.2

/-- `off`'s path out ends at a block with no effects that returns (`Kernel.retEnd`). -/
theorem off_retEnd : Kernel.retEnd offL.h offL.H offL.X = true := by
  decide +kernel

/-- **`off`'s run out of the loop to `ret` from the walk of its path out**, at every flag,
valuation and property of memories that holds at the path out's last block's entry memory
(`RetWith`, the form of the field `exit` of `Kernel.LoopRun`): `Kernel.retWith_of_walk` at
`off_retEnd`. -/
theorem off_exit {c : Bool} {V' : Valuation} {Q : Mem → Prop}
    (hw : WalkWith c V' ((offL.h, offL.dh, offL.H) :: offL.X))
    (hQ : Q (V'.lastWith c offL.h offL.H offL.X).1.mem) :
    RetWith c V' Q ((offL.h, offL.dh, offL.H) :: offL.X) :=
  Kernel.retWith_of_walk off_retEnd hw hQ

-- A mutant: the round (header and loop path) does not end by `ret`.
#guard !Kernel.retEnd offL.h offL.H offL.B

/-- `off`'s decided pieces at its latch's obligations (`Kernel.loopDec`). -/
theorem off_loopDec :
    Kernel.loopDec Nightly.naiveOffNew.fn_0 offCF.1 offL offLatch.2.1 = true := by
  decide +kernel

-- A mutant: without the latch's obligations the back edge's `phi`s are refused.
#guard !Kernel.loopDec Nightly.naiveOffNew.fn_0 offCF.1 offL []

/-- **`off`'s `Kernel.LoopRun` from the pieces that remain**, at every flag-off footprint, launch,
arguments the integer parameters' registers hold, start memory, thread and valuation of `off`'s
kernel: `Kernel.loopRun_of` at `off_loopOf`, `off_loops` and `off_loopDec`. -/
theorem off_loopRun {Fo : Kernel.Foot} {La : Launch} {args : List Val} {m₀ : Mem} {k : Nat}
    {V : Valuation} (hF : V.fn = Nightly.naiveOffNew.fn_0)
    (hA : ∀ r q w, Kernel.paramOf Nightly.naiveOffNew.fn_0 r = some q →
      (Nightly.naiveOffNew.fn_0.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith false V ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E))
    (hr : ∀ n < offCF.2.trip.eval args, ∀ V',
      V' = (Valuation.roundWith false offL.h offL.H offL.B)^[n]
        (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V) →
      PathGuard false V' ((offL.h, offL.dh, offL.H) :: offL.B) ∧
      ∀ d ∈ offLatch.2.1, d.Holds (V'.lastWith false offL.h offL.H offL.B).1
        (vals (V'.lastWith false offL.h offL.H offL.B).1
          (Kernel.lastOf offL.h offL.H offL.B).2.nodes))
    (hi : ∀ b ∈ V.blocksWith false offCF.1.l offCF.1.S offCF.1.E, ∀ e ∈ b.2.2.effs,
      Kernel.Foot.EffAt Fo Nightly.naiveOffNew.fn_0 args (Kernel.loopIx La) Kernel.loopWd b.1
        (vals b.1 b.2.2.nodes) e)
    (he : ∀ n < offCF.2.trip.eval args, ∀ V',
      V' = (Valuation.roundWith false offL.h offL.H offL.B)^[n]
        (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V) →
      ∀ b ∈ V'.blocksWith false offL.h offL.H offL.B, ∀ e ∈ b.2.2.effs,
        Kernel.Foot.EffAt Fo Nightly.naiveOffNew.fn_0 args (Kernel.loopIx La) Kernel.loopWd b.1
          (vals b.1 b.2.2.nodes) e)
    (hx : ∀ V', V' = (Valuation.roundWith false offL.h offL.H offL.B)^[offCF.2.trip.eval args]
        (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V) →
      Kernel.Foot.Keeps Fo Nightly.naiveOffNew.fn_0 args m₀ (k ≤ ·) V'.mem →
      Kernel.Foot.Accs Fo Nightly.naiveOffNew.fn_0 args (Kernel.loopIx La) Kernel.loopWd (k + 1)
        V'.mem.trace →
      WalkWith false V' ((offL.h, offL.dh, offL.H) :: offL.X) ∧
        Kernel.Foot.Keeps Fo Nightly.naiveOffNew.fn_0 args m₀ (k ≤ ·)
          (V'.lastWith false offL.h offL.H offL.X).1.mem ∧
        Kernel.Foot.Accs Fo Nightly.naiveOffNew.fn_0 args (Kernel.loopIx La) Kernel.loopWd (k + 1)
          (V'.lastWith false offL.h offL.H offL.X).1.mem.trace) :
    Kernel.LoopRun false Nightly.naiveOffNew.fn_0 offCF.1 offCF.2 offL Fo La args m₀ k V :=
  Kernel.loopRun_of off_loopOf off_loops off_loopDec hF hA hw hr hi he hx

end MojoProofTest.FootLoopBound
