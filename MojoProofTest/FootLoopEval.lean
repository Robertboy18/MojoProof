import MojoProof.Kernels.FootLoopEval
import MojoProofTest.Nightly
import MojoProofTest.NaiveThread

/-!
# Tests of the counter at each round's head

`Sym.Kernel.loopOf_counter` (MojoProof/Kernels/FootLoopEval.lean) at the naive matrix product's
newer build without `fmul contract` (tests/corpus/mgemm_nocontract_dev2026112705/,
`Nightly.naiveOffNew`, the build `off` of MojoProofTest/FootLoop.lean). The kernel decides the
premises `hl` (`Kernel.loopOf` gives `.ok`, `off_loopOf`) and `hL` (one loop, `off_loops`) and the
loop read (header `%46`, counter `%47`, `Kernel.sTrip 5 32` rounds, `off_loop`); at every argument
list whose sixth word is `K = 768` the trip is 768 (`off_trip`), and `off_counter` is the theorem
there: for every valuation of the kernel with the premises `hB`, `hT`, `hin`, `hpin` and `hR`, at
the head after `n` rounds the counter is the word `n`, `n ≤ 768`, and the header selects the round
exactly when `n < 768`, which says nothing of the round's obligations.

`off_one_round` is the theorem at a launch: thread 0 of the kernel started on one thread
(`Launch.one`) at `NaiveThread.argsN` (`m = n = 1`, `K = 2`) and `NaiveThread.memN`, where the
kernel decides `hB` (the bound `%16` holds the word 2), `hT`, `hin`, `hpin` and the premises of
round 0 (`hR` at `n = 1`); after one round the counter holds the word 1 and the header selects the
round again. `K = 2` is the least `K` at which the head after one round still selects the round, and
the launch reads `A` and `B` at their elements 0 and 1 of row 0 only, the memory `memN` holds.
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
`n ≤ 768`, the counter `%47` holds the word `n`, and the header selects the round (its exit
goes to the round's block after the header) exactly when `n < 768`, which says nothing of the
round's obligations (`hR` is for the rounds before `n`). -/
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

/-! ## One launch -/

-- `Array.any` recurses by well-founded recursion, so `rfl` cannot evaluate a start without this.
unseal Array.anyM.loop

/-- The start's grid and contexts of `off`'s kernel on one thread (`Launch.one`), at
`NaiveThread.argsN` (`m = n = 1`, `K = 2`) and `NaiveThread.memN`, the address choice 0 and the
oracle 0 (the empty grid if it faults). -/
def runO : Grid × (Nat → Ctx) :=
  match Grid.start Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 Launch.one NaiveThread.argsN
      NaiveThread.memN (fun _ => 0) (fun _ _ => 0) with
  | .ok r => r
  | .error _ => (⟨#[], {}⟩, fun _ => SymRun.ctx0)

/-- **The launch starts**, with grid `runO.1` and contexts `runO.2` (evaluated). -/
theorem startO : Grid.start Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 Launch.one
    NaiveThread.argsN NaiveThread.memN (fun _ => 0) (fun _ _ => 0) = .ok runO :=
  (rfl)

/-- Thread 0's entry valuation: context `runO.2 0`, step count 0, the start's memory and thread
0's frame. -/
def VO : Valuation :=
  Valuation.entry (runO.2 0) 0 runO.1.mem (((Grid.thread runO.1 0).frames.head?).getD
    ⟨Nightly.naiveOffNew.fn_0, 0, 0, fun _ => none, fun _ => none, [], none, [], [], []⟩)

/-- Thread 0's valuation at the header after the path into the loop: the head of round 0. -/
def V₀O : Valuation := Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E VO

/-- Whether the phis of block `h` evaluate on the edge from the last block of the path
`(l, _, S) :: ps` from `V`, as `Kernel.PhisOn` asks: `phiOps` gives their operands and `evalOps`
their values. -/
def phisOk (c : Bool) (fn : Func) (h : Nat) (V : Valuation) (l : Nat) (S : Summary)
    (ps : List (Nat × List Cond × Summary)) : Bool :=
  match phiOps fn (V.lastWith c l S ps).2.1 h with
  | some ops => match evalOps ((V.lastWith c l S ps).1.ctx.scope
      ((V.lastWith c l S ps).1.afterWith c (V.lastWith c l S ps).2.2).mem
      ((V.lastWith c l S ps).1.frameAtWith c (V.lastWith c l S ps).2.1 (V.lastWith c l S ps).2.2)
      ((V.lastWith c l S ps).1.k + (V.lastWith c l S ps).2.2.len)) ops with
    | .ok _ => true
    | .error _ => false
  | none => false

/-- `Kernel.PhisOn` from the check `phisOk`, which the kernel decides on a concrete valuation: for
every flag, function, block, valuation and path. -/
theorem phisOn_of {c : Bool} {fn : Func} {h : Nat} {V : Valuation} {l : Nat} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} (hc : phisOk c fn h V l S ps = true) :
    Kernel.PhisOn c fn h V l S ps := by
  unfold phisOk at hc
  split at hc
  · rename_i ops hops
    split at hc
    · rename_i xs hxs
      exact ⟨ops, xs, hops, hxs⟩
    · cases hc
  · cases hc

/-- The premise `hB` at thread 0: the header's comparison is `%47 < %16` of 64 bits, and `%16`
holds the word 2 at the head of round 0 (the kernel decides it). -/
theorem off_B : Kernel.BoundAt offL.H V₀O 64 2 :=
  ⟨.node 0, 49, 54, 0, .slt, .reg 50, .reg 16, .inl (by decide +kernel), rfl, by decide +kernel,
    by decide +kernel⟩

/-- The premise `hT` at thread 0: the word 2 is the trip's value at `NaiveThread.argsN`. -/
theorem off_T : (2 : BitVec 64).toInt.toNat = offCF.2.trip.eval NaiveThread.argsN := by
  decide +kernel

/-- The premises `hin` and `hpin` at thread 0: those of the path into the loop and of its edge into
the header, and the header's phis on that edge (the kernel decides them). -/
theorem off_in : EdgeWith false offL.h offL.p VO offCF.1.l offCF.1.ds offCF.1.S offCF.1.E ∧
    Kernel.PhisOn false Nightly.naiveOffNew.fn_0 offL.h VO offCF.1.l offCF.1.S offCF.1.E :=
  ⟨by decide +kernel, phisOn_of (by decide +kernel)⟩

/-- The premises of round 0 at thread 0 (`hR` at `n = 1`): those of the round from its head, with
its loads of `A` and `B` at element 0, and the header's phis on its edge back (the kernel decides
them). -/
theorem off_R0 : RoundWith false offL.h offL.p offL.dh offL.H offL.B V₀O ∧
    Kernel.PhisOn false Nightly.naiveOffNew.fn_0 offL.h V₀O offL.h offL.H offL.B :=
  ⟨by decide +kernel, phisOn_of (by decide +kernel)⟩

/-- **`Kernel.loopOf_counter` at a launch, `n = 1`**: at thread 0 of `off`'s kernel started on one
thread at `NaiveThread.argsN` (`K = 2`) and `NaiveThread.memN` (`startO`), with every premise
proved by evaluation (`off_B`, `off_T`, `off_in`, `off_R0`): the trip is 2, and at the head after
one round the counter `%47` holds the word 1 of 64 bits and the header selects the round
(`1 < 2`). For this program, launch, memory, address choice and oracle only. -/
theorem off_one_round : offCF.2.trip.eval NaiveThread.argsN = 2 ∧
    ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀O).regs offCF.2.ctr =
      some (.bits 64 (BitVec.ofNat 64 1)) ∧
    offL.H.exit.dest ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀O)
        (vals ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀O) offL.H.nodes) =
      some ((offL.B.head?.map (·.1)).getD offL.h) := by
  have h := Kernel.loopOf_counter off_loopOf off_loops rfl off_B off_T off_in.1 off_in.2 1
    fun i hi => by
      obtain rfl : i = 0 := by omega
      exact off_R0
  have hT : offCF.2.trip.eval NaiveThread.argsN = 2 := off_T.symm.trans (by decide +kernel)
  exact ⟨hT, h.2.2.1, h.2.2.2.2 (by omega)⟩

/-- info: 'MojoProofTest.FootLoopEval.off_one_round' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms off_one_round

end MojoProofTest.FootLoopEval
