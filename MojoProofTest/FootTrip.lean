import MojoProof.Kernels.FootTrip
import MojoProofTest.FootLoop
import MojoProofTest.FootLoopEval

/-!
# Tests of the trip from the reader

`Sym.Kernel.tripOf_eval` and `Sym.Kernel.loopOf_counter_args` (MojoProof/Kernels/FootTrip.lean)
at the naive matrix product's newer build without `fmul contract` (`Nightly.naiveOffNew`, the
build `off`), thread 0 of its launch on one thread at `NaiveThread.argsN` (`K = 2`, the
fixtures of MojoProofTest/FootLoopEval.lean). `argsHeld` checks the premise `hA` (each integer
parameter's register holds its argument's word) and `hA_of` proves it from the check.

* `off_trip_sTrip`: the header's bound `%16`, `llvm.smax` of `%15` and 0, where `%15` is the
  `sext` of `K` to 64 bits (`Kernel.sTrip 5 32`, the trip of 51 of the corpus's accepted loop
  files), holds the word 2 at the head, and `Kernel.tripOf_eval` proves it is the trip at `argsN`
  (`Kernel.tripWord`'s widening `sext` branch, through `llvm.smax`).
* `off_trip_const8`, `off_trip_const4`: a literal bound 8 of 64 bits and 4 of 32 bits (`const 8`,
  `const 4`, the trips of the 5 others) on the same path, by `Kernel.tripOf_eval` (`Kernel.tripOf`'s
  literal branch).
* `off_trip_param`: the bound `%5`, the parameter `K` itself compared at its own 32 bits
  (`Kernel.sTrip 5 32`), by `Kernel.tripOf_eval` (`Kernel.tripWord`'s parameter branch).
* `offW_trip`: at `offW`, `off` with `%15` a `zext` of `K` to 64 bits, `%16` reads `.word 5`, and
  `Kernel.tripOf_eval` proves 2 the trip at `argsN` (`Kernel.tripWord`'s widening `zext` branch,
  through `llvm.smax`).
* `off_one_round_args`: `off_one_round`'s launch by `Kernel.loopOf_counter_args`, no `hT` given.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootLoopEval

namespace MojoProofTest.FootTrip

/-- Whether the argument at `q` and the register `r` of `V` are one word of `w` bits. -/
def heldAt (args : List Val) (V : Valuation) (q w r : Nat) : Bool :=
  match args[q]?, V.regs r with
  | some (.bits w₁ x), some (.bits w₂ y) => w₁ == w && w₂ == w && x.toNat == y.toNat
  | _, _ => false

/-- `heldAt` gives the word. -/
theorem heldAt_sound {args : List Val} {V : Valuation} {q w r : Nat}
    (h : heldAt args V q w r = true) :
    ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x) := by
  unfold heldAt at h
  split at h
  · rename_i w₁ x w₂ y hx hy
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨⟨rfl, rfl⟩, h⟩ := h
    exact ⟨x, hx, by rw [hy, BitVec.eq_of_toNat_eq h.symm]⟩
  · cases h

/-- Whether each parameter of `fn` of type `i<w>` with a name `r` has its argument's word in
`args` held by `V`'s register `r` (`heldAt`). -/
def argsHeld (fn : Func) (args : List Val) (V : Valuation) : Bool :=
  (List.range fn.params.length).all fun q => match fn.params[q]? with
    | some ⟨.int w, _, some r⟩ => heldAt args V q w r
    | _ => true

/-- **The premise `hA` from the check `argsHeld`**, for every kernel, argument list and
valuation. -/
theorem hA_of {fn : Func} {args : List Val} {V : Valuation} (h : argsHeld fn args V = true) :
    ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x) := by
  intro r q w hq hty
  obtain ⟨hlt, hname, -⟩ := List.findIdx?_eq_some_iff_getElem.1 hq
  have hq' := List.all_eq_true.1 h q (List.mem_range.2 hlt)
  simp only [List.getElem?_eq_getElem hlt] at hty hq'
  revert hty hq' hname
  generalize fn.params[q] = p
  obtain ⟨ty, at₀, nm⟩ := p
  intro hname hty hq'
  simp only [Option.map_some, Option.some.injEq] at hty
  subst hty
  simp only [beq_iff_eq] at hname
  subst hname
  exact heldAt_sound hq'

/-- The fuel of the reads below. -/
def fuelO : Nat := 40

/-- `hA` at thread 0 of the launch (the kernel decides the check). -/
theorem off_A : ∀ r q w, Kernel.paramOf Nightly.naiveOffNew.fn_0 r = some q →
    (Nightly.naiveOffNew.fn_0.params[q]?.map (·.ty)) = some (.int w) →
    ∃ x : BitVec w, NaiveThread.argsN[q]? = some (.bits w x) ∧ VO.regs r = some (.bits w x) :=
  hA_of (by decide +kernel)

/-- The path into `off`'s loop is flat (the kernel decides it). -/
theorem off_E : Kernel.flat offCF.1.S offCF.1.E = true := by decide +kernel

/-- **The trip `Kernel.sTrip 5 32` at the launch**: `Kernel.tripOf` reads it of `%16` (the
`llvm.smax` of `%15`, the `sext` of `K`, and 0), which no `phi` sets and which holds the word 2 at the head, and
`Kernel.tripOf_eval` proves 2 the trip at `argsN`. -/
theorem off_trip_sTrip : (2 : BitVec 64).toInt.toNat = (Kernel.sTrip 5 32).eval NaiveThread.argsN :=
  Kernel.tripOf_eval (c := false) (fn := Nightly.naiveOffNew.fn_0) (V := VO) (l := offCF.1.l)
    (ds := offCF.1.ds) (S := offCF.1.S) (ps := offCF.1.E) (H := offL.H) (fuel := fuelO)
    (w := 64) (b := .reg 16) rfl
    (Kernel.flat_dropLast off_E) off_A (fun _ h => by cases h; decide +kernel) (by decide +kernel)
    (by decide +kernel)

/-- **The trip `const 8`**: a literal bound 8 of 64 bits on the same path, by
`Kernel.tripOf_eval`. -/
theorem off_trip_const8 :
    (8 : BitVec 64).toInt.toNat = (Kernel.Extent.const 8).eval NaiveThread.argsN :=
  Kernel.tripOf_eval (c := false) (fn := Nightly.naiveOffNew.fn_0) (V := VO) (l := offCF.1.l)
    (ds := offCF.1.ds) (S := offCF.1.S) (ps := offCF.1.E) (H := offL.H) (fuel := fuelO)
    (w := 64) (b := .int 64 8) rfl
    (Kernel.flat_dropLast off_E) off_A (fun _ h => by cases h) (by decide +kernel)
    (by decide +kernel)

/-- **The trip `const 4`**: a literal bound 4 of 32 bits on the same path, by
`Kernel.tripOf_eval`. -/
theorem off_trip_const4 :
    (4 : BitVec 32).toInt.toNat = (Kernel.Extent.const 4).eval NaiveThread.argsN :=
  Kernel.tripOf_eval (c := false) (fn := Nightly.naiveOffNew.fn_0) (V := VO) (l := offCF.1.l)
    (ds := offCF.1.ds) (S := offCF.1.S) (ps := offCF.1.E) (H := offL.H) (fuel := fuelO)
    (w := 32) (b := .int 32 4) rfl
    (Kernel.flat_dropLast off_E) off_A (fun _ h => by cases h) (by decide +kernel)
    (by decide +kernel)

/-- **The trip of a parameter**: the bound operand `%5`, the parameter `K` of 32 bits read at 32
bits, which `Kernel.tripWord` reads as `Kernel.sTrip 5 32` (its parameter branch), and
`Kernel.tripOf_eval` proves 2 the trip at `argsN`. -/
theorem off_trip_param :
    (2 : BitVec 32).toInt.toNat = (Kernel.sTrip 5 32).eval NaiveThread.argsN :=
  Kernel.tripOf_eval (c := false) (fn := Nightly.naiveOffNew.fn_0) (V := VO) (l := offCF.1.l)
    (ds := offCF.1.ds) (S := offCF.1.S) (ps := offCF.1.E) (H := offL.H) (fuel := fuelO)
    (w := 32) (b := .reg 5) rfl
    (Kernel.flat_dropLast off_E) off_A (fun _ h => by cases h; decide +kernel) (by decide +kernel)
    (by decide +kernel)

/-- `off` with `%15 = sext i32 %5 to i64` made `zext i32 %5 to i64` (a widening `zext`, a
mutant). -/
def offW : Func := MojoProofTest.FootLoop.zextParam Nightly.naiveOffNew.fn_0 5 32

-- the parameter keeps its type, and `Kernel.loopOf` reads the trip `.word 5`
#guard offW.params[5]?.map (·.ty) == some (.int 32)
#guard ((Kernel.loopOf Nightly.naiveOffNew.prog offW false).map (·.2.trip)) matches
  Except.ok (Kernel.Extent.word 5)

/-- `Kernel.loopOf` reads `offW`'s loop (the kernel decides it). -/
theorem offW_ok : (Kernel.loopOf Nightly.naiveOffNew.prog offW false).isOk = true := by
  decide +kernel

/-- `offW`'s chain and counted loop. -/
def offWCF : LoopChain × Kernel.FootLoop :=
  okVal (Kernel.loopOf Nightly.naiveOffNew.prog offW false) (ok_of_isOk offW_ok)

/-- The chain has one loop. -/
theorem offW_one : offWCF.1.loops.length = 1 := by decide +kernel

/-- `offW`'s loop. -/
def offWL : LoopSeg := offWCF.1.loops.head (by intro e; have h := offW_one; rw [e] at h; cases h)

/-- Thread 0's entry valuation of `off` (`VO`) with the function `offW`, which has `off`'s
parameters. -/
def VW : Valuation := { VO with fn := offW }

/-- `hA` at `VW` (the kernel decides the check). -/
theorem offW_A : ∀ r q w, Kernel.paramOf offW r = some q →
    (offW.params[q]?.map (·.ty)) = some (.int w) →
    ∃ x : BitVec w, NaiveThread.argsN[q]? = some (.bits w x) ∧ VW.regs r = some (.bits w x) :=
  hA_of (by decide +kernel)

/-- The path into `offW`'s loop is flat (the kernel decides it). -/
theorem offW_E : Kernel.flat offWCF.1.S offWCF.1.E = true := by decide +kernel

/-- **The trip `.word 5` at the launch**: `Kernel.tripOf` reads it of `offW`'s `%16`
(`llvm.smax` of `%15`, the `zext` of `K`, and 0; `Kernel.tripWord`'s widening `zext` branch),
which holds the word 2 at the head, and `Kernel.tripOf_eval` proves 2 the trip at `argsN`. -/
theorem offW_trip :
    (2 : BitVec 64).toInt.toNat = (Kernel.Extent.word 5).eval NaiveThread.argsN :=
  Kernel.tripOf_eval (c := false) (fn := offW) (V := VW) (l := offWCF.1.l)
    (ds := offWCF.1.ds) (S := offWCF.1.S) (ps := offWCF.1.E) (H := offWL.H) (fuel := fuelO)
    (w := 64) (b := .reg 16) rfl
    (Kernel.flat_dropLast offW_E) offW_A (fun _ h => by cases h; decide +kernel)
    (by decide +kernel) (by decide +kernel)

/-- **`off_one_round` with no premise `hT`**: `Kernel.loopOf_counter_args` at thread 0 of the
launch, with `hE` (`off_E`) and `hA` (`off_A`) in its place: the loop's head is the header's
block, one round is at most the trip at `argsN`, and at the head after one round the counter
`%47` holds the word 1 of 64 bits and the header selects the round. -/
theorem off_one_round_args : offCF.2.head = offL.h ∧ 1 ≤ offCF.2.trip.eval NaiveThread.argsN ∧
    ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀O).regs offCF.2.ctr =
      some (.bits 64 (BitVec.ofNat 64 1)) ∧
    offL.H.exit.dest ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀O)
        (vals ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀O) offL.H.nodes) =
      some ((offL.B.head?.map (·.1)).getD offL.h) := by
  have h := Kernel.loopOf_counter_args off_loopOf off_loops rfl off_B off_E off_A off_in.1
    off_in.2 1 fun i hi => by
      obtain rfl : i = 0 := by omega
      exact off_R0
  have hT : offCF.2.trip.eval NaiveThread.argsN = 2 := by decide +kernel
  exact ⟨h.1, h.2.1, h.2.2.1, h.2.2.2.2 (by omega)⟩

/-- info: 'MojoProof.Sym.Kernel.loopOf_counter_args' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms Kernel.loopOf_counter_args

/-- info: 'MojoProofTest.FootTrip.off_one_round_args' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms off_one_round_args

end MojoProofTest.FootTrip
