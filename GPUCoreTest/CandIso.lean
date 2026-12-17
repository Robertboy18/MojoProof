module

public import GPUCore.CandIso
public import GPUCoreTest.AMDContract
public import GPUCoreTest.PTX95

/-!
# Isomorphic candidates

Tests of GPUCore/CandIso.lean at candidates of two, three and four events, each a candidate of
another file written out again on another type of events, or on the same events numbered from the
last:

* Two events, on `Bool`: `cycB`, audit 94 F2's `cyc` (GPUCoreTest/PTX95.lean) on the events
  `false` and `true`, satisfies the clauses of no option (`cycB_not_allowed`: `Cand.Iso.allowed`
  moves `cyc_not_allowed` along `cycIso`); `twoWB`, `twoW` (GPUCoreTest/SCContract.lean) on
  `false` and `true`, is admitted by `AMD`'s clauses (`twoWB_amd`: `Cand.AMDConsistent.iso` moves
  `twoW_amd` along `twoWIso`).
* Three events: `seq3R`, the candidate of `seq3` (GPUCoreTest/PTX95.lean) with its events
  numbered from the last, so that program order and coherence run from the higher number to the
  lower, satisfies the clauses of every option (`seq3R_allowed`: `Cand.Allowed.iso` moves the
  clauses `tsc_ptx95` gives `seq3`'s candidate along `seq3Iso`, which is `Fin.revPerm`).
* Four events: `mpRR`, relaxed message passing `mpR` (GPUCoreTest/AMDContract.lean) with its
  events numbered from the last, is admitted by `AMD`'s clauses (`mpRR_amd`:
  `Cand.AMDConsistent.iso` moves `mpR_amd` along `mpRIso`).

No candidate here is `Cand.Iso`'s image of another by construction: each is written out with its
own labels and relations, and each isomorphism's fields are proved of them.
-/

@[expose] public section

namespace GPUCore.Tests.CandIso

open PTX GPUCore.Tests.PTX95 GPUCore.Tests.SCContract GPUCore.Tests.AMDContract

/-- `cyc` on the events `false` and `true`: the read-modify-writes `rmw 0` (`false`) and `rmw 1`
(`true`), the first before the second in coherence, each reading every byte from the other, with no
program order, Fence-SC order or dependency. -/
def cycB : Cand where
  E := Bool
  lab b := rmw b.toNat
  po _ _ := False
  rf w r ℓ := w ≠ r ∧ ℓ < 4
  co a b := a = false ∧ b = true
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `cyc` and `cycB` are isomorphic by `finTwoEquiv` (0 to `false`, 1 to `true`). -/
def cycIso : cyc.Iso cycB where
  e := finTwoEquiv
  lab := (fun a => by fin_cases a <;> rfl : ∀ a : Fin 2, cycB.lab (finTwoEquiv a) = cyc.lab a)
  po _ _ := Iff.rfl
  rf _ _ _ := and_congr_left' finTwoEquiv.injective.ne_iff
  co := (by decide : ∀ a b : Fin 2,
    (finTwoEquiv a = false ∧ finTwoEquiv b = true) ↔ (a = 0 ∧ b = 1))
  sc _ _ := Iff.rfl
  dep _ _ := Iff.rfl
  sdep _ _ := Iff.rfl

/-- **`cycB` satisfies the clauses of no option**, as `cyc` does not (`cyc_not_allowed`). -/
theorem cycB_not_allowed (o : PTXOptions) : ¬ cycB.Allowed o :=
  fun h => cyc_not_allowed o ((cycIso.allowed o).1 h)

/-- `twoW` on the events `false` and `true`: one-byte writes to the bytes 0 and 1 by the threads 0
(`false`) and 1 (`true`), with empty relations. -/
def twoWB : Cand where
  E := Bool
  lab b := wlab b.toNat b.toNat
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `twoW` and `twoWB` are isomorphic by `finTwoEquiv`. -/
def twoWIso : twoW.Iso twoWB where
  e := finTwoEquiv
  lab := (fun a => by fin_cases a <;> rfl : ∀ a : Fin 2, twoWB.lab (finTwoEquiv a) = twoW.lab a)
  po _ _ := Iff.rfl
  rf _ _ _ := Iff.rfl
  co _ _ := Iff.rfl
  sc _ _ := Iff.rfl
  dep _ _ := Iff.rfl
  sdep _ _ := Iff.rfl

/-- **`twoWB` is admitted by `AMD`'s clauses**, as `twoW` is (`twoW_amd`). -/
theorem twoWB_amd : twoWB.AMDConsistent := twoW_amd.iso twoWIso

/-- `seq3`'s candidate with its events numbered from the last: the weak writes of the thread 0 to
the bytes 4-7 (0), 2-5 (1) and 0-3 (2), each before every lower-numbered one in program order and
coherence, with no reads-from, Fence-SC order or dependency. -/
def seq3R : Cand where
  E := Fin 3
  lab j := wr .weak 0 (4 - 2 * j.val) 4
  po j k := k < j
  rf _ _ _ := False
  co j k := k < j
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No event of `seq3` is a read. -/
theorem seq3_not_read : ∀ r : Fin 3, ¬ (seq3.lab r).IsRead := by unfold Label.IsRead; decide

/-- No event of `seq3` is a `fence.sc`. -/
theorem seq3_not_fenceSC : ∀ a : Fin 3, ¬ (seq3.lab a).IsFenceSC := by
  unfold Label.IsFenceSC; decide

/-- `seq3`'s candidate and `seq3R` are isomorphic by `Fin.revPerm`. -/
def seq3Iso : seq3.toCand.Iso seq3R where
  e := Fin.revPerm
  lab := (fun a => by fin_cases a <;> rfl : ∀ a : Fin 3, seq3R.lab (Fin.revPerm a) = seq3.lab a)
  po _ _ := Fin.rev_lt_rev.trans ⟨fun h => ⟨h, rfl⟩, And.left⟩
  rf _ r _ := ⟨False.elim, fun h => seq3_not_read r h.2.2.2.1⟩
  co := (by unfold Label.IsWrite; decide : ∀ a b : Fin 3,
    Fin.revPerm b < Fin.revPerm a ↔ a < b ∧ (seq3.lab a).IsWrite ∧ (seq3.lab b).IsWrite)
  sc a _ := ⟨False.elim, fun h => seq3_not_fenceSC a h.2.1⟩
  dep _ _ := Iff.rfl
  sdep _ _ := Iff.rfl

/-- **`seq3R` satisfies the clauses of every option**, as `seq3`'s candidate does (`tsc_ptx95`). -/
theorem seq3R_allowed (o : PTXOptions) : seq3R.Allowed o :=
  (tsc_ptx95 o seq3_valid (seq3_raceFree _ _)).iso seq3Iso

/-- `mpR` with its events numbered from the last: the thread 1 loads the byte 0 (0), reading the
initial value, after loading the byte 1 (1), reading 1 from the store (2) of the thread 0, which
follows its store of the byte 0 (3). -/
def mpRR : Cand where
  E := Fin 4
  lab i := match i.val with
    | 0 => alab .read .relaxed .sys 1 0 0 1
    | 1 => alab .read .relaxed .sys 1 0 1 1
    | 2 => alab .write .relaxed .sys 0 0 1 1
    | _ => alab .write .relaxed .sys 0 0 0 1
  po a b := (a = 3 ∧ b = 2) ∨ (a = 1 ∧ b = 0)
  rf w r ℓ := w = 2 ∧ r = 1 ∧ ℓ = 1
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `mpR` and `mpRR` are isomorphic by `Fin.revPerm`. -/
def mpRIso : mpR.Iso mpRR where
  e := Fin.revPerm
  lab := (by decide : ∀ a : Fin 4, mpRR.lab (Fin.revPerm a) = mpR.lab a)
  po := (by decide : ∀ a b : Fin 4,
    ((Fin.revPerm a = 3 ∧ Fin.revPerm b = 2) ∨ (Fin.revPerm a = 1 ∧ Fin.revPerm b = 0)) ↔
      ((a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)))
  rf w r _ := and_congr ((by decide : ∀ w : Fin 4, Fin.revPerm w = 2 ↔ w = 1) w)
    (and_congr ((by decide : ∀ r : Fin 4, Fin.revPerm r = 1 ↔ r = 2) r) Iff.rfl)
  co _ _ := Iff.rfl
  sc _ _ := Iff.rfl
  dep _ _ := Iff.rfl
  sdep _ _ := Iff.rfl

/-- **`mpRR` is admitted by `AMD`'s clauses**, as `mpR` is (`mpR_amd`). -/
theorem mpRR_amd : mpRR.AMDConsistent := mpR_amd.iso mpRIso

end GPUCore.Tests.CandIso
