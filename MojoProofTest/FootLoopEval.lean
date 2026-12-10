import MojoProof.Kernels.FootLoopEval
import MojoProofTest.Nightly

/-!
# Tests of the counter at each round's head

`Sym.Kernel.loopOf_counter` (MojoProof/Kernels/FootLoopEval.lean) at the naive matrix product's
newer build without `fmul contract` (tests/corpus/mgemm_nocontract_dev2026112705/,
`Nightly.naiveOffNew`, the build `off` of MojoProofTest/FootLoop.lean). The kernel decides the
premises `hl` (`Kernel.loopOf` gives `.ok`, `off_loopOf`) and `hL` (one loop, `off_loops`) and the
loop read (header `%46`, counter `%47`, `Kernel.sTrip 5 32` rounds, `off_loop`); at every argument
list whose sixth word is `K = 768` the trip is 768 (`off_trip`), and `off_counter` is the theorem
there: for every valuation of the kernel with the premises `hB`, `hT`, `hin`, `hpin` and `hR`, at
the head after `n` rounds the counter is the word `n`, `n ≤ 768`, and the round runs exactly when
`n < 768`. Those five premises are `off_counter`'s: no concrete valuation, thread and memory is
built here.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

namespace MojoProofTest.FootLoopEval

/-- A result that `Except.isOk` accepts is `.ok` of a value. -/
theorem ok_of_isOk {α : Type} : ∀ {e : Except String α}, e.isOk = true → ∃ a, e = .ok a
  | .ok a, _ => ⟨a, rfl⟩
  | .error _, h => by simp [Except.isOk, Except.toBool] at h

/-- The value of a result known to be `.ok`. -/
def okVal {α : Type} : (e : Except String α) → (∃ a, e = .ok a) → α
  | .ok a, _ => a
  | .error _, h => False.elim (by obtain ⟨_, h⟩ := h; cases h)

/-- A result known to be `.ok` is `.ok` of its value (`okVal`). -/
theorem eq_okVal {α : Type} : ∀ (e : Except String α) (h : ∃ a, e = .ok a), e = .ok (okVal e h)
  | .ok _, _ => rfl
  | .error _, h => False.elim (by obtain ⟨_, h⟩ := h; cases h)

/-- A list of length 1 is the list of its head. -/
theorem eq_single {α : Type} : ∀ {l : List α} (h : l.length = 1),
    l = [l.head (by intro e; subst e; cases h)]
  | [_], _ => rfl

/-- `Kernel.loopOf` at `off`'s kernel without `fmul contract` gives `.ok` (the kernel decides
it). -/
theorem off_ok :
    (Kernel.loopOf Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 false).isOk = true := by
  decide +kernel

/-- `off`'s chain and counted loop (`Kernel.loopOf`). -/
def offCF : LoopChain × Kernel.FootLoop :=
  okVal (Kernel.loopOf Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 false) (ok_of_isOk off_ok)

/-- The premise `hl` of `Kernel.loopOf_counter` at `off`. -/
theorem off_loopOf : Kernel.loopOf Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 false =
    .ok (offCF.1, offCF.2) :=
  eq_okVal _ _

/-- `off`'s chain has one loop (the kernel decides it). -/
theorem off_one : offCF.1.loops.length = 1 := by decide +kernel

/-- `off`'s one loop. -/
def offL : LoopSeg := offCF.1.loops.head (by intro e; have h := off_one; rw [e] at h; cases h)

/-- The premise `hL` of `Kernel.loopOf_counter` at `off`. -/
theorem off_loops : offCF.1.loops = [offL] := eq_single off_one

/-- `off`'s counted loop: its header is `%46`, its counter `%47`, its number of rounds
`Kernel.sTrip 5 32`, of the sixth parameter `K` (the kernel decides it). -/
theorem off_loop : Nightly.naiveOffNew.fn_0.names[offCF.2.head]? = some "46" ∧
    Nightly.naiveOffNew.fn_0.names[offCF.2.ctr]? = some "47" ∧
    offCF.2.trip = Kernel.sTrip 5 32 := by
  decide +kernel

/-- `off`'s number of rounds at every argument list whose sixth word is `K = 768`. -/
theorem off_trip {args : List Val} (h : args[5]? = some (.bits 32 768)) :
    offCF.2.trip.eval args = 768 := by
  rw [off_loop.2.2]
  exact (Kernel.sTrip_eval h).trans (by decide)

/-- **`Kernel.loopOf_counter` at `off` and `K = 768`**: for every valuation `V` of `off`'s kernel,
word `B` that the header's bound has after the path into the loop (`hB`) with `B.toInt.toNat =
768` (`hT`), argument list whose sixth word is 768 (`hK`), and number `n` of rounds whose premises
hold with those of the path into the loop (`hin`, `hpin`, `hR`): at the head after `n` rounds
`n ≤ 768`, the counter `%47` holds the word `n`, and the header's exit goes into the round
exactly when `n < 768`. -/
theorem off_counter {V : Valuation} (hF : V.fn = Nightly.naiveOffNew.fn_0) {w : Nat}
    {B : BitVec w}
    (hB : Kernel.BoundAt offL.H (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V) w B)
    {args : List Val} (hK : args[5]? = some (.bits 32 768)) (hT : B.toInt.toNat = 768)
    (hin : EdgeWith false offL.h offL.p V offCF.1.l offCF.1.ds offCF.1.S offCF.1.E)
    (hpin : Kernel.PhisOn false Nightly.naiveOffNew.fn_0 offL.h V offCF.1.l offCF.1.S offCF.1.E)
    (n : Nat)
    (hR : ∀ i < n, RoundWith false offL.h offL.p offL.dh offL.H offL.B
        ((Valuation.roundWith false offL.h offL.H offL.B)^[i]
          (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V)) ∧
      Kernel.PhisOn false Nightly.naiveOffNew.fn_0 offL.h
        ((Valuation.roundWith false offL.h offL.H offL.B)^[i]
          (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V)) offL.h offL.H offL.B) :
    n ≤ 768 ∧
      ((Valuation.roundWith false offL.h offL.H offL.B)^[n]
        (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V)).regs offCF.2.ctr =
        some (.bits w (BitVec.ofNat w n)) ∧
      (offL.H.exit.dest ((Valuation.roundWith false offL.h offL.H offL.B)^[n]
          (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V))
        (vals ((Valuation.roundWith false offL.h offL.H offL.B)^[n]
          (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V)) offL.H.nodes) =
        some ((offL.B.head?.map (·.1)).getD offL.h) ↔ n < 768) := by
  have h := Kernel.loopOf_counter off_loopOf off_loops hF hB (hT.trans (off_trip hK).symm) hin
    hpin n hR
  rw [off_trip hK] at h
  exact h.2

/-- info: 'MojoProof.Sym.Kernel.loopOf_counter' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms Kernel.loopOf_counter

/-- info: 'MojoProofTest.FootLoopEval.off_counter' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms off_counter

end MojoProofTest.FootLoopEval
