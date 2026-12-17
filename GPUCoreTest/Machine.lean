module

public import GPUCore.Progress
public import GPUCore.MachineAdmission
public import Mathlib.Tactic.FinCases

/-!
# Thread hierarchies are forests (audit GPU-20); reads-from and the kill

GPUCore/Machine.lean's `Shape` carries `parent_wf`: the parent relation is well-founded. The
instances below are the CUDA hierarchy as one chain of five levels (thread, warp, CTA, cluster,
grid) and a forest of two roots, each with `Shape.parent_ne_self` and `Shape.exists_root`; the
regression is that the one-level self-parent of the audit is not well-founded, so it is no
`Shape`.

Audit 104 F1's counterexamples (scratch/s105/a/verify/R104-F4.lean) over `rfV`, one location of a
`Bool` and three agents: two writes of different values with `rf` edges to one read
(`twoWrites_not_readsFrom`), where one edge gives the reply (`oneEdge_reply`), and a read from its
own agent's later store, whose events follow `rfSem` (`ownLater_follows`) but not `ReadsFrom`
(`ownLater_not_readsFrom`). Audit 104 F2's (scratch/s105/a/verify/R104-F5.lean) over `natVocab`,
whose agents are `ℕ`: `{kill}` is no prefix of an exit-then-kill run (`stepKill_kill_prefix`), and
one exit of each agent followed by the kill follows `natSem` in no order (`natEv_not_follows`).
Audit 105 M3's (scratch/s106/a/verify/R105-M3.lean) over `setV`, whose agents are `Set ℕ`: one
exit of each agent with no order and no kill is an execution (`setRun`), at which no injective
time exists (`setRun_no_global_time`, the statement of `Exec.exists_time` before the fix); the
executions with a kill keep one (`Exec.exists_time_of_kill` at `stepKill`).

Audit 105 H1's (scratch/s106/a/verify/R105-H1.lean) over `byteV`, two bytes of `ℕ`: a store of
both bytes, a later store of one byte and a read of both that takes each byte from a different
store is an execution (`byteExec`), with reads-from by location.
-/

@[expose] public section

namespace GPUCore.Tests.Machine

open GPUCore

/-- The parent of a CUDA level, levels `0` to `4` being thread, warp, CTA, cluster and grid: the
next level, the grid at the root. -/
def cudaParent (i : Fin 5) : Option (Fin 5) :=
  if h : i.val < 4 then some ⟨i.val + 1, by omega⟩ else none

/-- The CUDA hierarchy as one chain of five levels: thread, warp, CTA, cluster and grid, each with
a symbolic size and independent scheduling. -/
abbrev cudaShape : Shape where
  Level := Fin 5
  parent := cudaParent
  size i := .param s!"level{i.val}"
  regime _ := .independent
  parent_wf := Subrelation.wf (r := (measure fun i : Fin 5 => 4 - i.val).rel)
    (fun {a b} h => by
      change cudaParent b = some a at h
      show 4 - a.val < 4 - b.val
      revert h; revert a; revert b; decide)
    (measure fun i : Fin 5 => 4 - i.val).wf

/-- Two roots and no parent: a forest of two trees of one level each. -/
abbrev twoRoots : Shape where
  Level := Bool
  parent _ := none
  size _ := .lit 1
  regime _ := .independent
  parent_wf := ⟨fun a => ⟨a, fun _ h => nomatch h⟩⟩

/-- `Shape.parent_ne_self` at the CUDA chain's CTA level and at a root of `twoRoots`. -/
example : cudaShape.parent (2 : Fin 5) ≠ some 2 ∧ twoRoots.parent true ≠ some true :=
  ⟨cudaShape.parent_ne_self _, twoRoots.parent_ne_self _⟩

/-- `Shape.exists_root` at the CUDA chain's thread level and at a root of `twoRoots`. -/
example : (∃ n, (fun o : Option (Fin 5) => o.bind cudaShape.parent)^[n] (some 0) = none) ∧
    ∃ n, (fun o : Option Bool => o.bind twoRoots.parent)^[n] (some false) = none :=
  ⟨cudaShape.exists_root (0 : Fin 5), twoRoots.exists_root false⟩

/-- From the thread level, five parent steps reach the root of the CUDA chain. -/
example : (fun o : Option (Fin 5) => o.bind cudaShape.parent)^[5] (some 0) = none := by decide

/-- **Audit GPU-20's regression**: the one level that is its own parent is not well-founded, so
`{ Level := Unit, parent := fun _ => some (), .. }` is no `Shape`: with a proof of `parent_wf` it
would be one, and `Shape.parent_ne_self` refutes its level's own parent. Before the fix it was a
`Shape` whose parent chain never reaches a root (scratch/s103/a/verify/GPU-20.lean). -/
example : ¬ WellFounded fun (a b : Unit) => (fun _ : Unit => some ()) b = some a := fun h =>
  Shape.parent_ne_self
    { Level := Unit
      parent := fun _ => some ()
      size := fun _ => .lit 1
      regime := fun _ => .independent
      parent_wf := h } () rfl

/-! ## Audit 104 F1: one source per read location, none later in its own thread -/

/-- A vocabulary of one location holding a `Bool`, over three agents: the access `some b` stores
`b`, and `none` reads the location, the reply of an access list with a read being its value. -/
abbrev rfV : Vocab where
  Agent := Fin 3
  Scope := Unit
  ScopeId := Unit
  scopeOf _ _ _ := none
  incl := .exact
  Path := Unit
  Alloc := Unit
  memKind _ := .device
  translate _ _ := ∅
  Instr := Unit
  granule _ _ _ := 1
  Access := Option Bool
  Loc := Unit
  Val := Bool
  reads x := Set.ofPred fun _ => x = none
  writes x _ := x
  FenceReq := Unit
  Domain := Unit
  SyncObj := Unit
  CollRole := Unit
  Participation := Unit
  JobReq := Unit
  JobId := Unit
  Resource := Unit
  OpKey := Unit
  Word := Unit
  LaunchEdge := Unit
  Reply := Bool
  readReply as v := if none ∈ as then some (v ()) else none
  readReply_congr as v v' h := by
    by_cases hr : (none : Option Bool) ∈ as
    · simp only [hr, ite_true, h () ⟨none, hr, rfl⟩]
    · simp only [hr, ite_false]
  SyncInst := Unit
  JobFail := Unit
  Payload := Unit

/-- A thread semantics over `rfV`: read; then store `true` when the read replied `true`, else
exit. The initial memory is `false`. -/
abbrev rfSem : ThreadSem rfV where
  Prog := Unit
  TState := ℕ
  init _ _ _ := 0
  step _ s y := if s = 0 then .ok (1, .access [none])
    else if s = 1 ∧ y = some true then .ok (2, .access [some true]) else .ok (2, .exit)
  initMem _ _ _ := false

/-- Agent `0` stores `false`, agent `1` stores `true`, and agent `2` reads with the reply `b`. -/
def twoWritesEv (b : Bool) : Fin 3 → Event rfV
  | 0 => .step 0 (.access [some false]) none
  | 1 => .step 1 (.access [some true]) none
  | 2 => .step 2 (.access [none]) (some b)

/-- **Regression (every launch and reply).** Audit 104's two writes of `false` and
`true` with `rf` edges to one read satisfy no `ReadsFrom`, whatever the read's reply: a read has one
source per location. Before, either reply satisfied it with the same edges. -/
theorem twoWrites_not_readsFrom (L : Launch) (b : Bool) :
    ¬ ReadsFrom rfSem () L (twoWritesEv b) (fun _ _ => False) (fun w e _ => w ≠ 2 ∧ e = 2) := by
  rintro ⟨-, h⟩
  obtain ⟨val, -, hv⟩ := h 2 2 [none] (some b) rfl
  rcases hv () ⟨none, List.mem_singleton_self _, rfl⟩ with ⟨w, -, -, hu⟩ | ⟨hn, -⟩
  · obtain ⟨h0, -⟩ := hu 0 false ⟨by decide, rfl⟩ ⟨some false, List.mem_singleton_self _, rfl⟩
    obtain ⟨h1, -⟩ := hu 1 true ⟨by decide, rfl⟩ ⟨some true, List.mem_singleton_self _, rfl⟩
    exact absurd (h0.trans h1.symm) (by decide)
  · exact hn 0 ⟨by decide, rfl⟩

/-- **Accepted (every launch).** With the one edge from agent `1`'s store, the read
replying `true` satisfies `ReadsFrom`. -/
theorem oneEdge_readsFrom (L : Launch) :
    ReadsFrom rfSem () L (twoWritesEv true) (fun _ _ => False) (fun w e _ => w = 1 ∧ e = 2) := by
  refine ⟨?_, ?_⟩
  · rintro w e ⟨⟩ ⟨rfl, rfl⟩
    exact ⟨⟨true, ⟨some true, List.mem_singleton_self _, rfl⟩⟩,
      ⟨none, List.mem_singleton_self _, rfl⟩, by decide, id⟩
  · intro e a as y he
    fin_cases e
    · cases he
      exact ⟨fun _ => false, rfl, fun ℓ ⟨x, hx, hr⟩ => by
        rw [List.mem_singleton] at hx
        subst hx
        exact nomatch (hr : (some false : Option Bool) = none)⟩
    · cases he
      exact ⟨fun _ => false, rfl, fun ℓ ⟨x, hx, hr⟩ => by
        rw [List.mem_singleton] at hx
        subst hx
        exact nomatch (hr : (some true : Option Bool) = none)⟩
    · cases he
      refine ⟨fun _ => true, rfl, fun ℓ _ =>
        .inl ⟨1, ⟨rfl, rfl⟩, ⟨some true, List.mem_singleton_self _, rfl⟩, ?_⟩⟩
      rintro w' v ⟨rfl, -⟩ ⟨x, hx, hv⟩
      rw [List.mem_singleton] at hx
      subst hx
      exact ⟨rfl, (Option.some_inj.mp hv).symm⟩

/-- **The one edge gives the reply** (every launch and reply),
`ReadsFrom.reply_eq` with the edge from agent `1`'s store: the read replies `true`. -/
theorem oneEdge_reply (L : Launch) (b : Bool)
    (h : ReadsFrom rfSem () L (twoWritesEv b) (fun _ _ => False) (fun w e _ => w = 1 ∧ e = 2)) :
    b = true :=
  Option.some_inj.mp (h.reply_eq (e := 2) (a := 2) (as := [none]) rfl (fun _ => true)
    fun _ _ => .inl ⟨1, ⟨rfl, rfl⟩, some true, List.mem_singleton_self _, rfl⟩)

/-- **No edge gives the initial value** (every launch and reply),
`ReadsFrom.reply_eq` with no edge: the read replies `rfSem`'s initial `false`. -/
theorem noEdge_reply (L : Launch) (b : Bool)
    (h : ReadsFrom rfSem () L (twoWritesEv b) (fun _ _ => False) (fun _ _ _ => False)) :
    b = false :=
  Option.some_inj.mp (h.reply_eq (e := 2) (a := 2) (as := [none]) rfl (fun _ => false)
    fun _ _ => .inr ⟨fun _ h => h.elim, rfl⟩)

/-- Agent `0` reads with the reply `true`, then stores `true`. -/
def ownLaterEv : Fin 2 → Event rfV
  | 0 => .step 0 (.access [none]) (some true)
  | 1 => .step 0 (.access [some true]) none

/-- **The own-later-store events follow `rfSem`** (every launch) in index order: the read's reply
`true` makes the next step the store. -/
theorem ownLater_follows (L : Launch) : Follows rfSem () L ownLaterEv (fun i j => i < j) := by
  refine ⟨Fin.val, fun a n => if a = 0 then min n 2 else 0,
    fun a n => if a = 0 ∧ n = 1 then some true else none, fun a => ?_, fun a n hn => ?_,
    ⟨.of_injective fun _ _ => Fin.ext, fun _ _ _ _ _ => Iff.rfl⟩, ?_, ?_, ?_, ?_⟩
  · by_cases ha : a = 0 <;> simp [ha, rfSem]
  · by_cases ha : a = 0
    · subst ha
      have h0 : (0 : ℕ) ≠ n := hn 0 rfl
      have h1 : (1 : ℕ) ≠ n := hn 1 rfl
      refine ⟨?_, ?_⟩
      · show (if (0 : Fin 3) = 0 then min (n + 1) 2 else 0) = if (0 : Fin 3) = 0 then min n 2 else 0
        rw [ite_eq_left rfl, ite_eq_left rfl]
        omega
      · show (if (0 : Fin 3) = 0 ∧ n + 1 = 1 then some true else none) =
          if (0 : Fin 3) = 0 ∧ n = 1 then some true else none
        rw [ite_eq_right (fun h => h0 (by have := h.2; omega))]
        rw [ite_eq_right (fun h => h1 h.2.symm)]
    · simp [ha]
  · intro e a r y he
    fin_cases e
    · cases he
      exact ⟨rfl, rfl⟩
    · cases he
      exact ⟨rfl, rfl⟩
  · intro e a f he
    fin_cases e <;> cases he
  · intro e e' _
    exact ⟨0, by fin_cases e <;> rfl, by fin_cases e' <;> rfl⟩
  · intro e _ he
    fin_cases e <;> cases he

/-- **Regression (every launch).** The read of agent `0` from its own later store
satisfies no `ReadsFrom`, so these events, which follow `rfSem` (`ownLater_follows`), are no
execution: a read is not before its source in program order. Before, it was an `Exec`. -/
theorem ownLater_not_readsFrom (L : Launch) :
    ¬ ReadsFrom rfSem () L ownLaterEv (fun i j => i < j) (fun w e _ => w = 1 ∧ e = 0) :=
  fun h => (h.1 1 0 () ⟨rfl, rfl⟩).2.2.2 (by decide)

/-- `Exec.po_of_rf` and `Exec.rf_not_po` at every execution of `rfSem` (every launch): a source of
the read's own agent comes before it in program order, and no read is before its source. -/
example (L : Launch) (X : Exec rfSem () L) {w e : X.E} (h : X.rf w e ())
    (hw : (X.ev w).agent? = some 0) (he : (X.ev e).agent? = some 0) :
    X.po w e ∧ w ≠ e ∧ ¬ X.po e w :=
  ⟨X.po_of_rf h hw he, X.rf_not_po h⟩

/-- `Exec.po_of_rf_of_exists` and `Exec.rf_not_po_of_exists` at every execution of `rfSem` (every
launch): the statements of `Exec.po_of_rf` and `Exec.rf_not_po` before audit 105
H1, over a source at some location. -/
example (L : Launch) (X : Exec rfSem () L) {w e : X.E} (h : ∃ ℓ, X.rf w e ℓ)
    (hw : (X.ev w).agent? = some 1) (he : (X.ev e).agent? = some 1) :
    X.po w e ∧ w ≠ e ∧ ¬ X.po e w :=
  ⟨X.po_of_rf_of_exists h hw he, X.rf_not_po_of_exists h⟩

/-! ## Audit 104 F2: the kill is a final cut, whatever the agents -/

/-- `unitVocab` (GPUCoreTest/Contract.lean) with the agents `ℕ`. -/
abbrev natVocab : Vocab where
  Agent := ℕ
  Scope := Unit
  ScopeId := Unit
  scopeOf _ _ _ := none
  incl := .exact
  Path := Unit
  Alloc := Unit
  memKind _ := .device
  translate _ _ := ∅
  Instr := Unit
  granule _ _ _ := 1
  Access := Unit
  Loc := Unit
  Val := Unit
  reads _ := ∅
  writes _ _ := none
  FenceReq := Unit
  Domain := Unit
  SyncObj := Unit
  CollRole := Unit
  Participation := Unit
  JobReq := Unit
  JobId := Unit
  Resource := Unit
  OpKey := Unit
  Word := Unit
  LaunchEdge := Unit
  Reply := Unit
  readReply _ _ := none
  readReply_congr _ _ _ _ := rfl
  SyncInst := Unit
  JobFail := Unit
  Payload := Unit

/-- A thread semantics over `natVocab` whose every step exits. -/
abbrev natSem : ThreadSem natVocab where
  Prog := Unit
  TState := Unit
  init _ _ _ := ()
  step _ _ _ := .ok ((), .exit)
  initMem _ _ _ := ()

/-- Observations of `natSem`'s program: no agent blocked or launchable, every agent a device
thread, steps counted `⊤`, and no float decoded (`FloatDecode.rejectAll`, which rejects every
float event; `natSem` requests none, so every execution is admitted, `natObs_admits`). -/
abbrev natObs : MachineObs natSem () where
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
  Conflict _ _ _ _ := False
  PartialOverlap _ _ _ := False

/-- The exit of agent `0` (`true`) and the kill (`false`). -/
def stepKillEv : Bool → Event natVocab := fun b => if b then .step 0 .exit none else .kill

/-- The execution of `natSem` at `L` whose events are `stepKillEv`'s: the exit at time `0`, the
kill at time `1`, no program order. -/
def stepKill (L : Launch) : Exec natSem () L where
  E := Bool
  ev := stepKillEv
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := by
    refine ⟨fun b => if b then 0 else 1, fun _ _ => (), fun _ _ => none, fun _ => ⟨rfl, rfl⟩,
      fun _ _ _ => ⟨rfl, rfl⟩, ⟨.of_injective ?_, ?_⟩, ?_, ?_, fun _ _ h => h.elim, ?_⟩
    · intro e e' h
      cases e <;> cases e'
      · rfl
      · exact absurd h (by decide)
      · exact absurd h (by decide)
      · rfl
    · intro e e' a he he'
      cases e
      · exact absurd he (by simp [stepKillEv, Event.agent?])
      · cases e'
        · exact absurd he' (by simp [stepKillEv, Event.agent?])
        · exact iff_of_false id (lt_irrefl _)
    · intro e a r y he
      cases e
      · cases he
      · cases he
        exact ⟨rfl, rfl⟩
    · intro e a f he
      cases e <;> cases he
    · intro e e' he hne
      cases e <;> cases e'
      · exact absurd rfl hne
      · decide
      · cases he
      · cases he
  readsFrom := ⟨fun _ _ _ h => h.elim, fun e _ _ _ he => by cases e <;> cases he⟩

/-- **Regression (every launch).** `{kill}` is no prefix of the exit-then-kill run
`stepKill L`: a prefix that holds the kill holds every event (`MachinePrefix.eq_univ_of_kill`).
Before, `{kill}` was a prefix, after which the executed exit was a device step. -/
theorem stepKill_kill_prefix (L : Launch) :
    ¬ ∃ p : MachinePrefix (stepKill L), p.1 = {false} := fun ⟨p, hp⟩ => by
  have hu := p.eq_univ_of_kill (e := false) rfl (by rw [hp]; exact Set.mem_singleton _)
  rw [hp] at hu
  have ht : true ∈ ({false} : Set Bool) := hu ▸ Set.mem_univ true
  exact Bool.noConfusion (Set.mem_singleton_iff.mp ht)

/-- `machineSpace_not_deviceStepAfter` and `machineSpace_killed_iff_kill` at `stepKill L` (every
launch and cut), over infinitely many agents: no device step comes after a cut that holds the
kill, and the run is killed because it has the kill and no reads-from. -/
theorem stepKill_cut (L : Launch) :
    (∀ p : MachineCut (stepKill L), false ∈ p.1.1 →
      ¬ (machineSpace natSem () natObs).deviceStepAfter (X := stepKill L) p) ∧
    (machineSpace natSem () natObs).killed (stepKill L) :=
  ⟨fun p hm => machineSpace_not_deviceStepAfter natObs p rfl hm,
    (machineSpace_killed_iff_kill natObs _
      ((stepKill L).acyclic_of_rf_po fun _ _ _ h => False.elim h)).2 ⟨false, rfl⟩⟩

/-- `MachinePrefix.not_deviceStep_of_kill` at `stepKill L` (every launch and finite prefix that
holds the kill): no device event lies outside it, the statement of
`machineSpace_not_deviceStepAfter` before audit 105 M4. -/
example (L : Launch) (p : MachinePrefix (stepKill L)) (hm : false ∈ p.1) :
    ¬ ∃ e a, e ∉ p.1 ∧ ((stepKill L).ev e).agent? = some a ∧ natObs.device a :=
  MachinePrefix.not_deviceStep_of_kill natObs p rfl hm

/-- `machineSpace_fault_iff_of_cutFinite` at `stepKill L` (every launch and fault):
it has no reads-from, and no event of it is a fault, so it shows none. -/
example (L : Launch) (f : Fault) : ¬ (machineSpace natSem () natObs).fault (stepKill L) f :=
  fun h => by
    obtain ⟨e, a, he⟩ := (machineSpace_fault_iff_of_cutFinite natObs f
      ((stepKill L).cutFinite_of_rf_po fun _ _ _ h => False.elim h)
      ((stepKill L).acyclic_of_rf_po fun _ _ _ h => False.elim h)).1 h
    cases e <;> cases he

/-- `machinePrefix_fault_iff` at `stepKill L` (every launch and fault): no finite prefix shows a
fault, since no event is one. -/
example (L : Launch) (f : Fault) :
    ¬ ∃ p : MachinePrefix (stepKill L), ∃ e ∈ p.1, ∃ a, (stepKill L).ev e = .fault a f :=
  fun h => by
    obtain ⟨e, a, he⟩ := (machinePrefix_fault_iff (stepKill L) f).1 h
    cases e <;> cases he

/-- `Exec.predecessors_closed_kill` at `stepKill L` (every launch): the kill is a
predecessor of itself, so the exit is one too. -/
example (L : Launch) : true ∈ (stepKill L).predecessors false :=
  (stepKill L).predecessors_closed_kill false (e₂ := false) rfl (Or.inr (Or.inl rfl))

/-- `Exec.prefixOf` and `Exec.mem_prefixOf` at `stepKill L` (every launch), with no hypothesis
(BUGS.md B145): the kill and the exit each lie in the finite prefix of their predecessors, and
the prefix of the kill holds the exit too. -/
example (L : Launch) :
    false ∈ (Exec.prefixOf (X := stepKill L) false).1 ∧
      true ∈ (Exec.prefixOf (X := stepKill L) true).1 ∧
      true ∈ (Exec.prefixOf (X := stepKill L) false).1 :=
  ⟨Exec.mem_prefixOf _, Exec.mem_prefixOf _, Or.inl rfl⟩

/-- `Exec.admittedBy_of_noFloat` at `stepKill L` (every launch, decoding and rules; audit
GPU-05): the run has no float event, so every decoding admits it. -/
example (L : Launch) (D : FloatDecode natVocab) (N : NumRules) : (stepKill L).AdmittedBy D N :=
  Exec.admittedBy_of_noFloat D N _ fun e _ _ _ _ => by cases e <;> simp [stepKill, stepKillEv]

/-- `machineSpace_admittedBy` and `MachineObs.withAdmittedBy_admissionSound` at
`natObs.withAdmittedBy D` and `stepKill L` (every launch, decoding and rules; audit GPU-05): the
decoded machine's admission is a certificate of the float words. -/
example (L : Launch) (D : FloatDecode natVocab) (N : NumRules)
    (h : (machineSpace natSem () (natObs.withAdmittedBy D)).admissible N (stepKill L)) :
    (stepKill L).AdmittedBy D N :=
  machineSpace_admittedBy _ D (natObs.withAdmittedBy_admissionSound D) h

/-- **Regression (audit GPU-05; every decoding).** `natObs` admits every execution
(`admissible _ _ := True`), so it is sound for a decoding only if that decoding admits every
execution of `natSem` (`MachineObs.admissionSound_iff_of_true`). -/
example (D : FloatDecode natVocab) :
    natObs.AdmissionSound D ↔ ∀ {L} (N : NumRules) (X : Exec natSem () L), X.AdmittedBy D N :=
  natObs.admissionSound_iff_of_true D fun _ _ => trivial

/-- **What `natObs` admits (audit GPU-05's rest; every launch, rules and execution).**
`machineSpace natSem () natObs` admits every execution: `natObs` admits every one
(`machineSpace_admissible_of_true`), and `natSem`'s step exits, so it requests no float and no
event is a float event for `FloatDecode.rejectAll` to reject (`Exec.admittedBy_of_noFloatStep`). -/
theorem natObs_admits {L : Launch} (N : NumRules) (X : Exec natSem () L) :
    (machineSpace natSem () natObs).admissible N X :=
  (machineSpace_admissible_of_true natObs (fun _ _ => trivial) N X).2 <|
    Exec.admittedBy_of_noFloatStep _ N X fun _ _ _ _ _ h => by simp at h

/-- `Exec.admittedBy_rejectAll_iff` at `stepKill L` (every launch and rules; audit GPU-05's
rest): `FloatDecode.rejectAll` admits the run, which has no float event. -/
example (L : Launch) (N : NumRules) : (stepKill L).AdmittedBy FloatDecode.rejectAll N :=
  (Exec.admittedBy_rejectAll_iff N _).2 fun e _ _ _ _ => by cases e <;> simp [stepKill, stepKillEv]

/-- `machineSpace_admittedBy_decode` at `natObs` and `stepKill L` (every launch and rules; audit
GPU-05's rest): the machine's admission of the run is a certificate of its float words under
`natObs`'s decoding. -/
example (L : Launch) (N : NumRules)
    (h : (machineSpace natSem () natObs).admissible N (stepKill L)) :
    (stepKill L).AdmittedBy natObs.decode N :=
  machineSpace_admittedBy_decode natObs h

/-- One exit of each agent `n` (`some n`) and the kill (`none`). -/
def natEv : Option ℕ → Event natVocab
  | some n => .step n .exit none
  | none => .kill

/-- The execution of `natSem` at `L` whose events are `natEv`'s, with no program order, from a
proof that they follow `natSem`. -/
def natRun (L : Launch) (h : Follows natSem () L natEv fun _ _ => False) : Exec natSem () L where
  E := Option ℕ
  ev := natEv
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := h
  readsFrom := ⟨fun _ _ _ h => h.elim, fun e _ _ _ he => by cases e <;> cases he⟩

/-- **Regression (every launch).** One exit of each of infinitely many agents and
the kill follow `natSem` in no program order: an execution with the kill is finite
(`Exec.finite_of_kill`, for every agent type), and these are infinitely many events. Before, with
times distinct only within an agent, the exits at time `0` and the kill at `1` followed `natSem`,
and the execution was infinite (`infiniteRun`) and not killed. -/
theorem natEv_not_follows (L : Launch) : ¬ Follows natSem () L natEv fun _ _ => False := fun h =>
  not_finite_iff_infinite.mpr (inferInstance : Infinite (Option ℕ))
    ((natRun L h).finite_of_kill (e := none) rfl)

/-! ## Audit 105 H1: one source per location read -/

/-- Two locations (`Bool`, the bytes `x = false` and `y = true`) of `ℕ`, over three agents: the
access `some f` stores `f ℓ` at each `ℓ` where it is defined, and `none` reads both; an access
list with a read replies the pair of values. -/
abbrev byteV : Vocab where
  Agent := Fin 3
  Scope := Unit
  ScopeId := Unit
  scopeOf _ _ _ := none
  incl := .exact
  Path := Unit
  Alloc := Unit
  memKind _ := .device
  translate _ _ := ∅
  Instr := Unit
  granule _ _ _ := 1
  Access := Option (Bool → Option ℕ)
  Loc := Bool
  Val := ℕ
  reads x := {_ℓ | x = none}
  writes x ℓ := x.bind (· ℓ)
  FenceReq := Unit
  Domain := Unit
  SyncObj := Unit
  CollRole := Unit
  Participation := Unit
  JobReq := Unit
  JobId := Unit
  Resource := Unit
  OpKey := Unit
  Word := Unit
  LaunchEdge := Unit
  Reply := ℕ × ℕ
  readReply as v := if as.any Option.isNone then some (v false, v true) else none
  readReply_congr as v v' h := by
    by_cases hr : as.any Option.isNone = true
    · obtain ⟨x, hx, hn⟩ := List.any_eq_true.mp hr
      have hx' : x = none := Option.isNone_iff_eq_none.mp hn
      simp only [hr, ite_true, h false ⟨x, hx, hx'⟩, h true ⟨x, hx, hx'⟩]
    · simp [hr]
  SyncInst := Unit
  JobFail := Unit
  Payload := Unit

/-- Each agent's request, from its state (its own number): agent `0` stores `1` at both bytes,
agent `1` stores `2` at `y`, agent `2` reads both. The initial memory is `0`. -/
abbrev byteSem : ThreadSem byteV where
  Prog := Unit
  TState := Fin 3
  init _ _ a := a
  step _ s _ := .ok (s, match s with
    | 0 => .access [some fun _ => some 1]
    | 1 => .access [some fun ℓ => if ℓ then some 2 else none]
    | 2 => .access [none])
  initMem _ _ _ := 0

/-- Audit 105 H1's events: `A` (agent `0`) stores `(x, y) = (1, 1)`, `B` (agent `1`) stores
`y = 2`, and `R` (agent `2`) reads `(x, y)` with the reply `(1, 2)`. -/
def byteEv : Fin 3 → Event byteV
  | 0 => .step 0 (.access [some fun _ => some 1]) none
  | 1 => .step 1 (.access [some fun ℓ => if ℓ then some 2 else none]) none
  | 2 => .step 2 (.access [none]) (some (1, 2))

/-- The reads-from of `byteEv`: `R` takes `x` from `A` and `y` from `B`. -/
def byteRf (w e : Fin 3) (ℓ : Bool) : Prop := e = 2 ∧ (ℓ = false ∧ w = 0 ∨ ℓ = true ∧ w = 1)

/-- **Regression (every launch).** The sequential read of audit 105 H1 is an
execution: `R` takes `x` from `A` and `y` from `B`, which a reads-from by location allows though
`A` also stores at `y`. Before, `rf` related events, `A` was an `rf`-source of `R` storing `1` at
`y`, and no `rf` made `byteEv` satisfy `ReadsFrom` (scratch/s106/a/verify/R105-H1.lean). -/
def byteExec (L : Launch) : Exec byteSem () L where
  E := Fin 3
  ev := byteEv
  po _ _ := False
  rf := byteRf
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := by
    refine ⟨Fin.val, fun a _ => a, fun a n => if a = 2 ∧ 3 ≤ n then some (1, 2) else none,
      ?_, ?_, ⟨.of_injective Fin.val_injective, ?_⟩, ?_, ?_, ?_, ?_⟩
    · intro a
      exact ⟨rfl, by simp⟩
    · intro a n hn
      refine ⟨rfl, ?_⟩
      by_cases ha : a = 2
      · subst ha
        have h2 : (2 : ℕ) ≠ n := hn 2 rfl
        by_cases h3 : 3 ≤ n
        · simp [h3, show 3 ≤ n + 1 by omega]
        · simp [h3, show ¬ 3 ≤ n + 1 by omega]
      · simp [ha]
    · intro e e' a he he'
      fin_cases e <;> fin_cases e'
      all_goals first
        | exact iff_of_false id (lt_irrefl _)
        | exact absurd (he.trans he'.symm) (by decide)
    · intro e a r y he
      fin_cases e
      · cases he
        exact ⟨rfl, by decide⟩
      · cases he
        exact ⟨rfl, by decide⟩
      · cases he
        exact ⟨rfl, by decide⟩
    · intro e a f he
      fin_cases e <;> cases he
    · intro e e' h
      exact h.elim
    · intro e _ he
      fin_cases e <;> cases he
  readsFrom := by
    refine ⟨?_, ?_⟩
    · rintro w e ℓ ⟨rfl, ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩⟩
      · exact ⟨⟨1, _, List.mem_singleton_self _, rfl⟩, ⟨none, List.mem_singleton_self _, rfl⟩,
          by decide, id⟩
      · exact ⟨⟨2, _, List.mem_singleton_self _, rfl⟩, ⟨none, List.mem_singleton_self _, rfl⟩,
          by decide, id⟩
    · intro e a as y he
      fin_cases e
      · cases he
        exact ⟨fun _ => 0, rfl, fun ℓ ⟨x, hx, hr⟩ => by
          rw [List.mem_singleton] at hx
          subst hx
          exact nomatch (hr : some _ = none)⟩
      · cases he
        exact ⟨fun _ => 0, rfl, fun ℓ ⟨x, hx, hr⟩ => by
          rw [List.mem_singleton] at hx
          subst hx
          exact nomatch (hr : some _ = none)⟩
      · cases he
        refine ⟨fun ℓ => if ℓ then 2 else 1, rfl, fun ℓ _ => .inl ?_⟩
        cases ℓ
        · refine ⟨0, ⟨rfl, .inl ⟨rfl, rfl⟩⟩, ⟨_, List.mem_singleton_self _, rfl⟩, ?_⟩
          rintro w' v ⟨-, hw⟩ hwv
          rcases hw with ⟨-, rfl⟩ | ⟨h, -⟩
          · obtain ⟨x, hx, hv⟩ := hwv
            rw [List.mem_singleton] at hx
            subst hx
            exact ⟨rfl, (Option.some_inj.mp hv).symm⟩
          · exact nomatch h
        · refine ⟨1, ⟨rfl, .inr ⟨rfl, rfl⟩⟩, ⟨_, List.mem_singleton_self _, rfl⟩, ?_⟩
          rintro w' v ⟨-, hw⟩ hwv
          rcases hw with ⟨h, -⟩ | ⟨-, rfl⟩
          · exact nomatch h
          · obtain ⟨x, hx, hv⟩ := hwv
            rw [List.mem_singleton] at hx
            subst hx
            exact ⟨rfl, (Option.some_inj.mp hv).symm⟩

/-- The edges of `byteExec` (every launch): `R`, replying `(1, 2)`, takes `x` from `A` and `y` from
`B`, and `A`, which also stores at `y`, is no source of `R` at `y`. -/
example (L : Launch) :
    (byteExec L).ev (2 : Fin 3) = .step 2 (.access [none]) (some (1, 2)) ∧
      (byteExec L).rf (0 : Fin 3) (2 : Fin 3) false ∧ (byteExec L).rf (1 : Fin 3) (2 : Fin 3) true ∧
      ¬ (byteExec L).rf (0 : Fin 3) (2 : Fin 3) true :=
  ⟨rfl, ⟨rfl, .inl ⟨rfl, rfl⟩⟩, ⟨rfl, .inr ⟨rfl, rfl⟩⟩, fun ⟨_, h⟩ => by
    rcases h with ⟨h, -⟩ | ⟨-, h⟩
    · exact nomatch h
    · exact (by decide : (0 : Fin 3) ≠ 1) h⟩

/-- **Reads-from between events is reads-from by location** (`ReadsFromEvent.readsFrom` at the
one edge from agent `1`'s store of `twoWritesEv true`, every launch): its reads-from by location
meets `ReadsFrom`, and its reply is `true` (`oneEdge_reply`). -/
example (L : Launch) (h : ReadsFromEvent rfSem () L (twoWritesEv true) (fun _ _ => False)
    (fun w e => w = 1 ∧ e = 2)) :
    ReadsFrom rfSem () L (twoWritesEv true) (fun _ _ => False)
      (rfAtLoc (twoWritesEv true) fun w e => w = 1 ∧ e = 2) :=
  h.readsFrom

/-- **The one edge gives the reply, between events** (every launch and reply),
`ReadsFromEvent.reply_eq` with the edge from agent `1`'s store: the read replies `true`. -/
example (L : Launch) (b : Bool) (h : ReadsFromEvent rfSem () L (twoWritesEv b) (fun _ _ => False)
    (fun w e => w = 1 ∧ e = 2)) : b = true :=
  Option.some_inj.mp (h.reply_eq (e := 2) (a := 2) (as := [none]) rfl (fun _ => true)
    fun _ _ => .inl ⟨1, ⟨rfl, rfl⟩, some true, List.mem_singleton_self _, rfl⟩)

/-- **No edge gives the initial value, between events** (every launch and reply),
`ReadsFromEvent.reply_eq` with no edge: the read replies `rfSem`'s initial `false`. -/
example (L : Launch) (b : Bool) (h : ReadsFromEvent rfSem () L (twoWritesEv b) (fun _ _ => False)
    (fun _ _ => False)) : b = false :=
  Option.some_inj.mp (h.reply_eq (e := 2) (a := 2) (as := [none]) rfl (fun _ => false)
    fun _ _ => .inr ⟨fun _ _ h => h.elim, rfl⟩)

/-! ## Audit 105 M3: one global schedule for the killed executions only -/

/-- Uncountably many agents (`Set ℕ`), one location and one value; no access reads or writes, and
no request has a reply. -/
abbrev setV : Vocab where
  Agent := Set ℕ
  Scope := Unit
  ScopeId := Unit
  scopeOf _ _ _ := none
  incl := .exact
  Path := Unit
  Alloc := Unit
  memKind _ := .device
  translate _ _ := ∅
  Instr := Unit
  granule _ _ _ := 1
  Access := Unit
  Loc := Unit
  Val := Unit
  reads _ := ∅
  writes _ _ := none
  FenceReq := Unit
  Domain := Unit
  SyncObj := Unit
  CollRole := Unit
  Participation := Unit
  JobReq := Unit
  JobId := Unit
  Resource := Unit
  OpKey := Unit
  Word := Unit
  LaunchEdge := Unit
  Reply := Unit
  readReply _ _ := none
  readReply_congr _ _ _ _ := rfl
  SyncInst := Unit
  JobFail := Unit
  Payload := Unit

/-- The thread semantics over `setV` whose every step exits. -/
abbrev setSem : ThreadSem setV where
  Prog := Unit
  TState := Unit
  init _ _ _ := ()
  step _ _ _ := .ok ((), .exit)
  initMem _ _ _ := ()

/-- One exit of each agent `a` of `setV`, the event `a`. -/
def setEv : Set ℕ → Event setV := fun a => .step a .exit none

/-- **Audit 105 M3's regression** (every launch): one exit of each of the uncountably many agents
of `setV`, all at time `0`, with no program order and no kill, is an execution of `setSem`. Before
the fix `Follows` asked every execution for one injective schedule into `ℕ`, and these events
followed `setSem` in no program order (Cantor; scratch/s106/a/verify/R105-M3.lean,
logs/s106/a/verify-1.log). -/
def setRun (L : Launch) : Exec setSem () L where
  E := Set ℕ
  ev := setEv
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := ()
  follows := ⟨fun _ => 0, fun _ _ => (), fun _ _ => none, fun _ => ⟨rfl, rfl⟩,
    fun _ _ _ => ⟨rfl, rfl⟩,
    ⟨⟨fun _ _ _ he he' _ => (Option.some_inj.mp he).trans (Option.some_inj.mp he').symm,
      fun _ hk => by cases hk⟩, fun _ _ _ _ _ => iff_of_false id (lt_irrefl 0)⟩,
    fun _ _ _ _ he => (by cases he; exact ⟨rfl, rfl⟩), fun _ _ _ he => (by cases he),
    fun _ _ h => h.elim, fun _ _ he => by cases he⟩
  readsFrom := ⟨fun _ _ _ h => h.elim, fun _ _ _ _ he => by cases he⟩

/-- **The statement of `Exec.exists_time` between audit 104 F2 and audit 105 M3 fails at
`setRun`** (every launch): no time of its events goes forwards along program order, is injective
and puts every other event before a kill, since no map `Set ℕ → ℕ` is injective (Cantor). It holds
of the killed executions (`Exec.exists_time_of_kill`). -/
theorem setRun_no_global_time (L : Launch) : ¬ ∃ t : (setRun L).E → ℕ,
    (∀ e e', (setRun L).po e e' → t e < t e') ∧ Function.Injective t ∧
    ∀ e e', (setRun L).ev e = .kill → e' ≠ e → t e' < t e :=
  fun ⟨t, _, hinj, _⟩ => Function.cantor_injective t hinj

/-- `Exec.exists_time` at `setRun L` (every launch): its time is distinct within each agent and
asks nothing more, since it has no kill event. -/
example (L : Launch) : ∃ t : (setRun L).E → ℕ, (∀ e e', (setRun L).po e e' → t e < t e') ∧
    TimesDistinct (setRun L).ev t ∧ ∀ e e', (setRun L).ev e = .kill → e' ≠ e → t e' < t e :=
  (setRun L).exists_time

/-- `Exec.locallyFinite` at `setRun L` (every launch): its uncountably many events each have
finitely many predecessors, by the times distinct within an agent. -/
example (L : Launch) : (setRun L).LocallyFinite := (setRun L).locallyFinite

/-- `Exec.locallyFinite` at `stepKill L` (every launch), an execution with the kill event. -/
example (L : Launch) : (stepKill L).LocallyFinite := (stepKill L).locallyFinite

/-- `Exec.exists_time_of_kill` at `stepKill L` (every launch), whose kill is the event `false`:
one injective time puts the exit before the kill. -/
example (L : Launch) : ∃ t : (stepKill L).E → ℕ, (∀ e e', (stepKill L).po e e' → t e < t e') ∧
    Function.Injective t ∧ ∀ e e', (stepKill L).ev e = .kill → e' ≠ e → t e' < t e :=
  (stepKill L).exists_time_of_kill (k := false) rfl

/-- `TimesDistinct.of_injective` at the countably many exits `setEv {n}`, `n : ℕ`, with the
injective times `id`. -/
example : TimesDistinct (fun n : ℕ => setEv {n}) id := .of_injective Function.injective_id

end GPUCore.Tests.Machine
