module

public import GPUCoreTest.MachineCut
public import GPUCore.Contract

/-!
# The machine's same-block readings at a word of two bytes

Audit 114 L2: no machine fixture set `MachineObs.atomicAt` and `MachineObs.wordLoc`, so the
same-block readings of `machineSpace`, `evStores` and `evAwaits` (GPUCore/Progress.lean), which ask
an atomic access of exactly the word's locations, were tested only where they are false
(scratch/s115/a/verify/R114-L2.lean). `wordObs` observes GPUCoreTest/Machine.lean's `byteSem`,
whose locations are the two bytes `x` (`false`) and `y` (`true`), with one word `()` of both
bytes, at which every access is atomic. At `byteExec` (every launch):

* `byte_stores_full`: agent 0's store of both bytes stores the word (full width, positive);
* `byte_not_stores_partial`: agent 1's store of `y` alone does not (partial width, negative);
* `byte_awaits`: agent 2's read of both bytes awaits the word, and `byte_not_awaits_store`: a
  store awaits nothing.

Audit 115 L1: `wordObs` calls every access atomic, so the negatives above distinguish width
only. `naObs` is `wordObs` at which only reads are atomic: agent 0's full-width store, which stores
the word under `wordObs`, does not under `naObs` because it is not atomic
(`byte_not_stores_nonatomic`), and agent 2's read still awaits the word (`byte_awaits_na`).

B173 (audit 114 H1's negative at `machineSpace`, the counterpart of GPUCoreTest/PTXRace.lean's
`quiet_not_race`): `cycObs` makes the two writes of GPUCoreTest/MachineCut.lean's `cycRun`
conflict raw (`cyc_raw_conflict`), but neither lies in a cut (`cyc_not_reached`), so they do not
conflict in `machineSpace` (`cyc_not_conflict`) and no contract over it finds a race or a
mixed-size race there (`cyc_not_race`, `cyc_not_mixedSizeRace`), at every observations.
-/

@[expose] public section

namespace GPUCore.Tests.MachineWord

open GPUCore GPUCore.Tests.Machine GPUCore.Tests.MachineCut

/-- `byteSem`'s observations with one word `()` of both bytes (`wordLoc`), at which every access is
atomic (`atomicAt`); every poll awaits it. The other fields are `natObs`'s. -/
abbrev wordObs : MachineObs byteSem () where
  blocked _ _ := False
  launchable _ _ := False
  complete _ := True
  mixedSize _ := False
  frozenKept _ := True
  countedSteps _ := ⊤
  card_le_countedSteps _ := le_top
  resClosed _ := True
  prefixRunnable _ _ := False
  prefixLaunchable _ _ := False
  device _ := True
  Word := Unit
  WordClass := Unit
  awaited _ _ := True
  memKind _ _ := .device
  wordClass _ _ := ()
  coFrFinite _ _ := True
  decode := .rejectAll
  admissible _ _ := True
  Loc := Unit
  Conflict _ _ _ _ := False
  PartialOverlap _ _ _ := False
  atomicAt _ _ := True
  wordLoc _ _ := True

/-- **A store of the word's full width stores it** (audit 114 L2's positive fixture; every
launch): agent 0 of `byteExec` writes `1` at both bytes, exactly the word's locations. -/
theorem byte_stores_full (L : Launch) :
    (machineSpace byteSem () wordObs).evStores (X := byteExec L) (0 : Fin 3) () := by
  show ∃ a as r, (byteExec L).ev (0 : Fin 3) = .step a (.access as) r ∧
    ∃ acc ∈ as, wordObs.atomicAt acc () ∧ (∃ ℓ, wordObs.wordLoc () ℓ) ∧
      ∀ ℓ, wordObs.wordLoc () ℓ ↔ ∃ v, byteV.writes acc ℓ = some v
  exact ⟨0, _, none, rfl, _, List.mem_singleton_self _, trivial, ⟨false, trivial⟩,
    fun _ => iff_of_true trivial ⟨1, rfl⟩⟩

/-- **A store of part of the word does not store it** (audit 114 L2's negative fixture; every
launch): agent 1 of `byteExec` writes `y` alone, and the word's location `x` is not written. -/
theorem byte_not_stores_partial (L : Launch) :
    ¬ (machineSpace byteSem () wordObs).evStores (X := byteExec L) (1 : Fin 3) () := by
  rintro ⟨a, as, r, he, acc, hacc, -, -, h⟩
  have he : Event.step (V := byteV) 1 (.access [some fun ℓ => if ℓ then some 2 else none]) none =
      .step a (.access as) r := he
  cases he
  rw [List.mem_singleton] at hacc
  subst hacc
  obtain ⟨v, hv⟩ := (h false).1 trivial
  exact nomatch (hv : none = some v)

/-- **A read of the word's full width awaits it** (every launch): agent 2 of
`byteExec` reads both bytes. -/
theorem byte_awaits (L : Launch) :
    (machineSpace byteSem () wordObs).evAwaits (X := byteExec L) (2 : Fin 3) () := by
  show ∃ a as r, (byteExec L).ev (2 : Fin 3) = .step a (.access as) r ∧
    ∃ acc ∈ as, wordObs.atomicAt acc () ∧ (∃ ℓ, wordObs.wordLoc () ℓ) ∧
      ∀ ℓ, wordObs.wordLoc () ℓ ↔ ℓ ∈ byteV.reads acc
  exact ⟨2, _, _, rfl, none, List.mem_singleton_self _, trivial, ⟨false, trivial⟩,
    fun _ => iff_of_true trivial (show (none : byteV.Access) = none from rfl)⟩

/-- A store of the full width awaits nothing (every launch): agent 0's access reads no byte. -/
theorem byte_not_awaits_store (L : Launch) :
    ¬ (machineSpace byteSem () wordObs).evAwaits (X := byteExec L) (0 : Fin 3) () := by
  rintro ⟨a, as, r, he, acc, hacc, -, -, h⟩
  have he : Event.step (V := byteV) 0 (.access [some fun _ => some 1]) none =
      .step a (.access as) r := he
  cases he
  rw [List.mem_singleton] at hacc
  subst hacc
  exact nomatch ((h false).1 trivial : (some fun _ => some 1 : byteV.Access) = none)

/-! ## Audit 115 L1: a full-width access that is not atomic -/

/-- `wordObs` at which only reads (the access `none`) are atomic at the word `()`. -/
abbrev naObs : MachineObs byteSem () := { wordObs with atomicAt := fun acc _ => acc = none }

/-- `naObs` calls a store not atomic: `atomicAt` is not always `True` there. -/
theorem naObs_not_atomic : ¬ naObs.atomicAt (some fun _ => some 1) () :=
  fun h => nomatch (h : (some fun _ => some 1 : byteV.Access) = none)

/-- **A full-width store that is not atomic does not store the word** (audit 115 L1's negative;
every launch): agent 0 of `byteExec` writes both bytes, exactly the word's locations, and stores
the word under `wordObs` (`byte_stores_full`), but under `naObs` its access is not atomic. -/
theorem byte_not_stores_nonatomic (L : Launch) :
    ¬ (machineSpace byteSem () naObs).evStores (X := byteExec L) (0 : Fin 3) () := by
  rintro ⟨a, as, r, he, acc, hacc, hat, -, -⟩
  have he : Event.step (V := byteV) 0 (.access [some fun _ => some 1]) none =
      .step a (.access as) r := he
  cases he
  rw [List.mem_singleton] at hacc
  subst hacc
  exact naObs_not_atomic hat

/-- **A full-width atomic read still awaits the word under `naObs`** (every
launch): agent 2's access `none` is atomic there. -/
theorem byte_awaits_na (L : Launch) :
    (machineSpace byteSem () naObs).evAwaits (X := byteExec L) (2 : Fin 3) () := by
  show ∃ a as r, (byteExec L).ev (2 : Fin 3) = .step a (.access as) r ∧
    ∃ acc ∈ as, naObs.atomicAt acc () ∧ (∃ ℓ, naObs.wordLoc () ℓ) ∧
      ∀ ℓ, naObs.wordLoc () ℓ ↔ ℓ ∈ byteV.reads acc
  exact ⟨2, _, _, rfl, none, List.mem_singleton_self _, rfl, ⟨false, trivial⟩,
    fun _ => iff_of_true trivial (show (none : byteV.Access) = none from rfl)⟩

/-! ## B173: an unreached raw conflict of the machine is no race -/

/-- Observations of `cycSem`'s program at which every two distinct events conflict at the one
location (`Conflict`), raw. The other fields are `natObs`'s. -/
abbrev cycObs : MachineObs cycSem () where
  blocked _ _ := False
  launchable _ _ := False
  complete _ := True
  mixedSize _ := False
  frozenKept _ := True
  countedSteps _ := ⊤
  card_le_countedSteps _ := le_top
  resClosed _ := True
  prefixRunnable _ _ := False
  prefixLaunchable _ _ := False
  device _ := True
  Word := Empty
  WordClass := Unit
  awaited _ _ := False
  memKind _ _ := .device
  wordClass _ _ := ()
  coFrFinite _ _ := True
  decode := .rejectAll
  admissible _ _ := True
  Loc := Unit
  Conflict _ a b _ := a ≠ b
  PartialOverlap _ a b := a ≠ b

/-- The two writes of `cycRun` conflict raw under `cycObs`, and overlap partially (every
launch). -/
theorem cyc_raw_conflict (L : Launch) :
    cycObs.Conflict (cycRun L) (0 : Fin 2) (1 : Fin 2) () ∧
      cycObs.PartialOverlap (cycRun L) (0 : Fin 2) (1 : Fin 2) :=
  ⟨show (0 : Fin 2) ≠ 1 by decide, show (0 : Fin 2) ≠ 1 by decide⟩

/-- **No two events of `cycRun` conflict in `machineSpace`** (B173; every launch and
observations): `machineSpace`'s `Conflict` asks both events in cuts, and no cut holds either
(`cyc_not_reached`). -/
theorem cyc_not_conflict (O : MachineObs cycSem ()) (L : Launch) (a b : (cycRun L).E)
    (ℓ : O.Loc) : ¬ (machineSpace cycSem () O).Conflict (X := cycRun L) a b ℓ :=
  fun h => cyc_not_reached L a h.2.1

/-- **The machine's unreached raw conflict is no race** (B173, the counterpart of
GPUCoreTest/PTXRace.lean's `quiet_not_race`; every launch, observations and contract over
`machineSpace`): at `cycObs` the two writes of `cycRun` conflict raw (`cyc_raw_conflict`), and
no contract finds a race, since they do not conflict in `machineSpace` (`cyc_not_conflict`). -/
theorem cyc_not_race {W : LawVocab} (O : MachineObs cycSem ())
    (C : Contract (machineSpace cycSem () O) W) (L : Launch) : ¬ C.Race (X := cycRun L) :=
  fun ⟨a, b, ℓ, h, _⟩ => cyc_not_conflict O L a b ℓ h

/-- The same for mixed-size races (B173; every launch, observations and contract), though the two
writes overlap partially under `cycObs` (`cyc_raw_conflict`). -/
theorem cyc_not_mixedSizeRace {W : LawVocab} (O : MachineObs cycSem ())
    (C : Contract (machineSpace cycSem () O) W) (L : Launch) :
    ¬ C.MixedSizeRace (X := cycRun L) :=
  fun h => cyc_not_race O C L h.race

end GPUCore.Tests.MachineWord
