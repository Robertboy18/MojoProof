module

public import GPUCore.PTX95
public import GPUCore.PTXLaws
public import GPUCore.SC
import Mathlib.Data.Finset.Sort
import Mathlib.Order.Extension.Linear

/-!
# Sequential consistency as a contract over PTX candidates

`SC P O fp` is a second `Contract` over `ptxSpace P O`, the executions `PTX95` uses, with the law
vocabulary `PTXVocab`, for every program `P`, observations `O` and fence proxy reading `fp`: its
raw model is sequential consistency of candidates with dependencies in program order, so that a
theorem stated from laws holds for it as for `PTX95` (GPUCoreTest/SCContract.lean instantiates
`D1Laws.ordAcyclic` at both).

`SC` is a different contract from the trace model of GPUCore/SC.lean, and this
module relates the two in both directions (new at round 140). Forward, for every
trace: the interleaving `Trace.toInterleaving tr th ad` of a trace `tr` of SC.lean has its events in
trace order, each read as a PTX label (`Trace.ptxLabel`: a read or a write is a weak one-byte access
of the byte `ad loc` by the qualified thread `th agent`, an event of neither kind a weak fence), and
no dependency. Its candidate is SC-consistent for every trace, well formed or not, and every `th`
and `ad` (`Trace.toInterleaving_sc`), and, when `ad` is injective, `tr` is well formed (`Trace.WF`)
exactly when each read's named source is an index in range and, at every index, the read names it
exactly when it is the last write to the read's byte before it, the candidate's reads-from
(`Trace.wf_iff_lastWrite`; GPUCoreTest/SCContract.lean's `rd1`, one read that names the source
`1`, which is not an event, satisfies the second condition alone and is not well formed). The
candidate's coherence is trace order on all writes, and its program order trace order within one
thread (`PTX.Interleaving.toCand`). Conversely, every SC-consistent candidate with finitely many
events, each labelled as a trace event (`Trace.ptxLabel` at the identity maps, which every label
`Trace.ptxLabel th ad t` is, at the event with agent `th t.agent` and location `ad t.loc`, by `rfl`:
`Trace.ptxLabel_id`; reads, writes and weak fences of one byte, so no read-modify-write, no barrier
event and no `fence.sc`), and no dependency is represented by a well-formed trace
(`Trace.exists_represents`, `Trace.Represents`): a bijection of its events with the trace's keeps
labels, program order, reads-from, the Fence-SC order, dependencies and coherence between
overlapping writes, and makes every coherence edge, between overlapping writes or not, one of the
trace candidate's, so that it joins two writes and goes forward in trace order (the order
condition; going forward alone is not it, audit 141 L2: GPUCoreTest/SCContract.lean's
`fenceCo`, two weak fences with a coherence edge forward in trace order, meets the other
conclusions and goes forward, and is not well formed, since coherence relates writes). The
bijection numbers the events along a linear extension of SC order (`SCStep`), and reads-from is
the last write by `CoTotal` and the acyclicity of SC order.
Back, every candidate so represented is SC-consistent, with no other hypothesis
(`Trace.scConsistent_of_represents`), so under the hypotheses above a candidate is SC-consistent
exactly when a well-formed trace represents it (`Trace.scConsistent_iff_represents`).
The order condition is needed: round 140's converse, kept as `Trace.exists_of_scConsistent`,
compares coherence only between overlapping writes and is one way, since
GPUCoreTest/SCContract.lean's `twoWco` (`twoW` below with coherence `a ≠ b`, a cycle of SC order,
not SC-consistent) meets its conclusions at `twoW`'s trace (`twoWco_old`, `twoWco_not_sc`) and fails
the order condition at every trace (`twoWco_not_order`). From-reads need no condition of their own:
a from-read joins a read and a write of one byte, through reads-from and coherence between writes of
that byte. The converse with coherence equal to the trace candidate's on all writes is false:
GPUCoreTest/SCContract.lean's `twoW`, two one-byte writes to the bytes 0 and 1 by two threads with
empty relations, is SC-consistent (`Cand.CoTotal` relates only overlapping writes) and no
interleaving's candidate up to such a bijection (`toCand`'s coherence relates every two writes;
`twoW_not_toCand`), while `Trace.exists_of_scConsistent` gives it a trace (`twoW_trace`). Read at
PTX labels with dependencies, the trace model is the valid interleavings of GPUCore/PTXLaws.lean
(`PTX.Interleaving.Valid`: dependencies and barrier synchronization follow trace order), and `SC`
asks more of a dependency, program order: by `PTX.Interleaving.scConsistent_iff`, a valid
interleaving's candidate is SC-consistent exactly when each of its dependencies joins two events of
one thread, and GPUCoreTest/SCContract.lean's `crossDep`, a valid interleaving of two threads with
a dependency across them, has a candidate that `SC` rejects. SC.lean's traces have no dependencies,
so `Trace.toInterleaving` has none. So the owner's item (
SC.lean's model as a `Contract`) is closed at these readings: `SC` at the candidates of SC.lean's
traces is SC.lean's model, forward for every trace (`Trace.toInterleaving_sc`) and back for every
candidate with the hypotheses above, which is SC-consistent exactly when a well-formed trace
represents it (`Trace.scConsistent_iff_represents`), with coherence compared between overlapping
writes and, by the order condition, every coherence edge joining two writes and going forward in
trace order.

* Reading R-SC-CAND (`r_sc_cand`, new in the design, no vendor text): a candidate is
  sequentially consistent (`PTX.Cand.SCConsistent`) when it is well formed (`Cand.WellFormed`),
  coherence relates every two distinct overlapping writes (`Cand.CoTotal`), the Fence-SC order
  every two distinct `fence.sc` (`Cand.ScTotal`), each dependency follows program order
  (`Cand.DepsPo`), and program order, communication order (`Cand.Com`: reads-from, coherence,
  from-reads), barrier synchronization (`Cand.BarSW`) and the Fence-SC order form no cycle
  (`Cand.SCStep`). This is the axiomatic SC of Shasha and Snir per byte, with a barrier wait after
  the arrives of its phase, the `fence.sc` in one order, and dependencies within threads: the
  candidate of a valid interleaving has its steps in trace order, and it is SC-consistent exactly
  when its dependencies join events of one thread (`PTX.Interleaving.scConsistent_iff`, new at
  round 139).
* The order `ord` is base causality order `Cand.Base fp` (program order and synchronizes-with), so
  a race of `SC` is a conflicting pair of reached events that no synchronization orders, and two
  morally strong events are exempt (`Cand.MS fp`), as in `PTX95`. `SC` applies at every launch
  (an SC machine: `Hw (SC P O fp) N` is its raw model), no law needs to survive, races are
  defined behaviour, and there is no UB.
* `PTX.Cand.scOrd_of_base` and `scOrd_of_cause`: base causality and causality order lie in the
  transitive closure of `SCStep`.
* The laws `SC` provides on every SC-consistent candidate (`SC.provides_*`): `noReadFuture`,
  `noReadStale`, `coOrd`, `ordAcyclic`, `chain ep` at every endpoint rule (it holds of every
  candidate: `ord` is base causality itself), `edge barPhase`, `rmwAtomic` at every operation,
  scope pair and memory kind (`Cand.RmwSerial` follows from `CoTotal` and acyclicity),
  `coTotalStrong` (`CoTotal`, every write counted as strong), `ntaSem` at both dependency
  relations (from `DepsPo`) and `fenceSC` at every option and causality shape; `SC.lawSound`, and
  `SC.d1Laws` at every set of endpoint rules.
* The laws that never hold under `SC`, whose `Holds` is `False`, as under `PTX95`: the edge kinds
  other than `barPhase` and `ntaExit`, since a PTX candidate has no cluster barrier, local job,
  launch edge, dependent-launch trigger, proxy fence or poll exit to state them of; and `memFair`,
  a liveness law, which a predicate on one candidate cannot state. These are not "not provided"
  in general: `SC` provides such a law for a program with no SC-consistent execution, vacuously
  (GPUCoreTest/SCContract.lean's `barProg_sc_vacuous`: `ntaExit` at `barProg`), and not for
  `twoProg`, which has one (`twoProg_not_ntaExit`).
* `Trace.ptxLabel`, `Trace.toInterleaving`, `Trace.toInterleaving_sc` and `Trace.wf_iff_lastWrite`:
  the forward translation of SC.lean's traces above (new at round 140), and
  `Trace.ptxLabel_id`; `Trace.Represents`, `Trace.exists_represents`,
  `Trace.scConsistent_of_represents` and `Trace.scConsistent_iff_represents`, the characterization
  of SC-consistency by traces (new at round 141); and `Trace.exists_of_scConsistent`,
  round 140's one-way converse, a corollary of `Trace.exists_represents`.
-/

@[expose] public section

namespace GPUCore

/-- **R-SC-CAND**, the reading of sequential consistency over PTX candidates (`SC`, a reading new in
the design, with no vendor text). -/
def r_sc_cand : Entry :=
  { id := "R-SC-CAND", kind := "mem", status := .active, dir := "reading",
    ev := .reading []
      "Sequential consistency over PTX candidates: a candidate is well formed, coherence relates every two distinct overlapping writes, the Fence-SC order every two distinct fence.sc, each dependency follows program order, and program order, reads-from, coherence, from-reads, barrier synchronization and the Fence-SC order form no cycle (Shasha and Snir per byte); a model with no vendor, not a fact about GPUs" }

namespace PTX.Cand

variable (X : Cand)

/-- A step of SC order: program order, communication order (`Com`), barrier synchronization
(`BarSW`) or the Fence-SC order. -/
def SCStep (a b : X.E) : Prop := X.po a b ∨ X.Com a b ∨ X.BarSW a b ∨ X.sc a b

/-- Coherence relates every two distinct overlapping writes. -/
def CoTotal : Prop :=
  ∀ w w', w ≠ w' → (X.lab w).IsWrite → (X.lab w').IsWrite → (X.lab w).Overlap (X.lab w') →
    X.co w w' ∨ X.co w' w

/-- The Fence-SC order relates every two distinct `fence.sc`. -/
def ScTotal : Prop :=
  ∀ f₁ f₂, f₁ ≠ f₂ → (X.lab f₁).IsFenceSC → (X.lab f₂).IsFenceSC → X.sc f₁ f₂ ∨ X.sc f₂ f₁

/-- Each dependency, syntactic or semantic, follows program order. -/
def DepsPo : Prop := ∀ d a b, X.deps d a b → X.po a b

/-- **R-SC-CAND**, sequential consistency of `X`: well formed, coherence total on distinct
overlapping writes (`CoTotal`), the Fence-SC order total on distinct `fence.sc` (`ScTotal`),
dependencies in program order (`DepsPo`), and no cycle of `SCStep`. `DepsPo` is not a clause of
GPUCore/SC.lean's trace model, whose valid interleavings may have a dependency across threads
(`PTX.Interleaving.scConsistent_iff`). -/
@[clause r_sc_cand]
def SCConsistent : Prop :=
  X.WellFormed ∧ X.CoTotal ∧ X.ScTotal ∧ X.DepsPo ∧ ∀ a, ¬ Relation.TransGen X.SCStep a a

/-- What the law `l` says of `X` under `SC` at the fence proxy reading `fp`, with base causality
order as the order: a read does not read from a later write, nor a byte of a write from before it
in coherence; overlapping writes are ordered in coherence as in base causality; base causality is
acyclic; a base causality path is ordered (`chain`, at every endpoint rule); a barrier arrive
precedes its waits; serial atomics; coherence on distinct overlapping writes; the No-Thin-Air
clause of a dependency relation; and the Fence-SC clause of an option at every causality shape.
The other edge kinds, `ntaExit` and `memFair` hold of no candidate. -/
def scHolds (fp : FenceProxy) : Law PTXVocab → Prop
  | .noReadFuture => ∀ r w ℓ, X.Base fp r w → ¬ X.rf w r ℓ
  | .noReadStale => ∀ w r ℓ, X.Base fp w r → ¬ X.ReadsBefore r w ℓ
  | .coOrd => ∀ w w', (X.lab w).IsWrite → (X.lab w').IsWrite → (X.lab w).Overlap (X.lab w') →
      X.Base fp w w' → X.co w w'
  | .ordAcyclic => ∀ a, ¬ Relation.TransGen (X.Base fp) a a
  | .chain ep => ∀ a b, X.Base fp a b → X.EndpointOK fp ep a b → X.Base fp a b
  | .edge .barPhase => ∀ a b, X.BarSW a b → X.Base fp a b
  | .edge _ => False
  | .rmwAtomic _ _ k => X.RmwSerial k
  | .coTotalStrong => X.CoTotal
  | .ntaSem d => X.NTAOf d
  | .ntaExit _ => False
  | .fenceSC b => ∀ cs, X.FenceSCClause fp cs b
  | .memFair _ _ => False

variable {X} {a b : X.E}

/-- Program order is a step of SC order. -/
@[stratum U]
theorem SCStep.po (h : X.po a b) : X.SCStep a b := Or.inl h

/-- Communication order is a step of SC order. -/
@[stratum U]
theorem SCStep.com (h : X.Com a b) : X.SCStep a b := Or.inr (Or.inl h)

/-- Barrier synchronization is a step of SC order. -/
@[stratum U]
theorem SCStep.barSW (h : X.BarSW a b) : X.SCStep a b := Or.inr (Or.inr (Or.inl h))

/-- The Fence-SC order is a step of SC order. -/
@[stratum U]
theorem SCStep.sc (h : X.sc a b) : X.SCStep a b := Or.inr (Or.inr (Or.inr h))

/-- An SC-consistent candidate has no cycle of SC order. -/
@[stratum U]
theorem SCConsistent.acyclic (hX : X.SCConsistent) (a : X.E) :
    ¬ Relation.TransGen X.SCStep a a :=
  hX.2.2.2.2 a

/-- **Observation order is in SC order**, for every candidate, fence proxy reading and events:
each of its steps reads from a write. -/
@[stratum U]
theorem scOrd_of_obsOrd {fp : FenceProxy} (h : X.ObsOrd fp a b) :
    Relation.TransGen X.SCStep a b := by
  have h' : Relation.TransGen (fun w r => X.MS fp w r ∧ ∃ ℓ, X.rf w r ℓ) a b := h
  refine Relation.TransGen.mono ?_ a b h'
  intro _ _ h
  exact SCStep.com (Or.inl h.2)

/-- **Program order and synchronizes-with are in SC order**, for every candidate, fence proxy
reading and events: a release pattern, its observation order and an acquire pattern are program
order and reads-from. -/
@[stratum U]
theorem scOrd_of_poSW {fp : FenceProxy} (h : X.po a b ∨ X.SW fp a b) :
    Relation.TransGen X.SCStep a b := by
  rcases h with h | ⟨-, -, h⟩ | h | ⟨w, r, hw, hr, ho, -⟩
  · exact Relation.TransGen.single (SCStep.po h)
  · exact Relation.TransGen.single (SCStep.sc h)
  · exact Relation.TransGen.single (SCStep.barSW h)
  · have h₁ : Relation.TransGen X.SCStep a r := by
      rcases hw.2.2.2 with rfl | ⟨hp, -⟩
      · exact scOrd_of_obsOrd ho
      · exact Relation.TransGen.head (SCStep.po hp) (scOrd_of_obsOrd ho)
    rcases hr.2.2.2 with rfl | ⟨hp, -⟩
    · exact h₁
    · exact h₁.tail (SCStep.po hp)

/-- **Base causality order is in SC order**, for every candidate, fence proxy reading and
events. -/
@[stratum U]
theorem scOrd_of_base {fp : FenceProxy} (h : X.Base fp a b) : Relation.TransGen X.SCStep a b := by
  have h' : Relation.TransGen (fun a b => X.po a b ∨ X.SW fp a b) a b := h
  refine Relation.TransGen.closed ?_ a b h'
  intro _ _ h
  exact scOrd_of_poSW h

/-- **Causality order is in SC order**, for every candidate, fence proxy reading, causality shape
and events: its step before the last base path is observation order, from-reads or coherence. -/
@[stratum U]
theorem scOrd_of_cause {fp : FenceProxy} {cs : CausalityShape} (h : X.Cause fp cs a b) :
    Relation.TransGen X.SCStep a b := by
  rcases h with h | ⟨z, hz, h⟩
  · exact scOrd_of_base h.1
  · refine Relation.TransGen.trans ?_ (scOrd_of_base h.1)
    rcases hz with hz | hz | ⟨-, hz⟩
    · exact scOrd_of_obsOrd hz
    · exact Relation.TransGen.single (SCStep.com (Or.inr (Or.inr hz)))
    · exact Relation.TransGen.single (SCStep.com (Or.inr (Or.inl hz)))

/-- **The Fence-SC clause over any relation in SC order** holds of every SC-consistent candidate,
for every fence proxy reading: two `fence.sc` so related are distinct and related so in the
Fence-SC order, which is total on them. -/
@[stratum U]
theorem SCConsistent.fenceSCAx (hX : X.SCConsistent) {fp : FenceProxy} {R : X.E → X.E → Prop}
    (hR : ∀ a b, R a b → Relation.TransGen X.SCStep a b) : X.FenceSCAx fp R := by
  intro f₁ f₂ h₁ h₂ _ hr
  have h := hR _ _ hr
  by_cases e : f₁ = f₂
  · subst e
    exact absurd h (hX.acyclic _)
  · rcases hX.2.2.1 f₁ f₂ e h₁ h₂ with hs | hs
    · exact hs
    · exact absurd (h.tail (SCStep.sc hs)) (hX.acyclic f₁)

/-- **No read from a later write** in base causality, for every SC-consistent candidate and fence
proxy reading: the write, base causality and reads-from would close a cycle of SC order. -/
@[stratum U]
theorem SCConsistent.noReadFuture (hX : X.SCConsistent) {fp : FenceProxy} :
    ∀ r w ℓ, X.Base fp r w → ¬ X.rf w r ℓ := fun r _ ℓ h hrf =>
  hX.acyclic r ((scOrd_of_base h).tail (SCStep.com (Or.inl ⟨ℓ, hrf⟩)))

/-- **No read of a byte from before a write** that precedes it in base causality, for every
SC-consistent candidate and fence proxy reading: from-reads would close a cycle of SC order. -/
@[stratum U]
theorem SCConsistent.noReadStale (hX : X.SCConsistent) {fp : FenceProxy} :
    ∀ w r ℓ, X.Base fp w r → ¬ X.ReadsBefore r w ℓ := by
  intro w r ℓ h hb
  by_cases e : r = w
  · subst e
    exact hX.acyclic _ (scOrd_of_base h)
  · exact hX.acyclic w ((scOrd_of_base h).tail (SCStep.com (Or.inr (Or.inr ⟨e, ℓ, hb⟩))))

/-- **Coherence follows base causality** on overlapping writes, for every SC-consistent candidate
and fence proxy reading: coherence relates them one way (`CoTotal`), and the other way would
close a cycle of SC order. -/
@[stratum U]
theorem SCConsistent.coOrd (hX : X.SCConsistent) {fp : FenceProxy} :
    ∀ w w', (X.lab w).IsWrite → (X.lab w').IsWrite → (X.lab w).Overlap (X.lab w') →
      X.Base fp w w' → X.co w w' := by
  intro w w' hw hw' ho h
  have h' := scOrd_of_base h
  by_cases e : w = w'
  · subst e
    exact absurd h' (hX.acyclic _)
  · rcases hX.2.1 w w' e hw hw' ho with hc | hc
    · exact hc
    · exact absurd (h'.tail (SCStep.com (Or.inr (Or.inl hc)))) (hX.acyclic w)

/-- **Base causality is acyclic** on every SC-consistent candidate, at every fence proxy
reading: it lies in SC order. -/
@[stratum U]
theorem SCConsistent.baseAcyclic (hX : X.SCConsistent) {fp : FenceProxy} :
    ∀ a, ¬ Relation.TransGen (X.Base fp) a a := by
  intro a h
  refine hX.acyclic a (Relation.TransGen.closed ?_ a a h)
  intro _ _ h
  exact scOrd_of_base h

/-- **Serial atomics** (`RmwSerial`) on every SC-consistent candidate, at every memory kind: two
overlapping read-modify-writes are related in coherence (`CoTotal`), and a read of either from
before the other would close a cycle of SC order. -/
@[stratum U]
theorem SCConsistent.rmwSerial (hX : X.SCConsistent) (k : MemKind) : X.RmwSerial k := by
  intro a b hp
  obtain ⟨e, ha, hb, ho, -, -, -⟩ := hp
  refine ⟨hX.2.1 a b e (Or.inr ha) (Or.inr hb) ho,
    fun hab => ⟨fun ℓ hrb => ?_, fun ℓ w hrf => ⟨?_, fun hbw => ?_⟩⟩⟩
  · exact hX.acyclic a (Relation.TransGen.head (SCStep.com (Or.inr (Or.inl hab)))
      (Relation.TransGen.single (SCStep.com (Or.inr (Or.inr ⟨Ne.symm e, ℓ, hrb⟩)))))
  · rintro rfl
    exact hX.acyclic a (Relation.TransGen.head (SCStep.com (Or.inr (Or.inl hab)))
      (Relation.TransGen.single (SCStep.com (Or.inl ⟨ℓ, hrf⟩))))
  · exact hX.acyclic a (Relation.TransGen.head (SCStep.com (Or.inr (Or.inl hab)))
      (Relation.TransGen.head (SCStep.com (Or.inr (Or.inl hbw)))
        (Relation.TransGen.single (SCStep.com (Or.inl ⟨ℓ, hrf⟩)))))

/-- **No thin air** at both dependency relations, on every SC-consistent candidate: dependencies
follow program order (`DepsPo`), and reads-from is communication order. -/
@[stratum U]
theorem SCConsistent.ntaOf (hX : X.SCConsistent) (d : Dep) : X.NTAOf d := by
  have hn : ∀ d, X.NoThinAir d := by
    intro d a h
    refine hX.acyclic a (Relation.TransGen.mono ?_ a a h)
    intro x y h
    rcases h with h | h
    · exact SCStep.po (hX.2.2.2.1 d x y h)
    · exact SCStep.com (Or.inl h)
  cases d with
  | syn => exact hn Dep.syn
  | sem => exact hn Dep.sem

/-- **The Fence-SC clause of every option** on every SC-consistent candidate, at every fence proxy
reading and causality shape: base causality and causality order lie in SC order. -/
@[stratum U]
theorem SCConsistent.fenceSCClause (hX : X.SCConsistent) (fp : FenceProxy) (cs : CausalityShape)
    (b : FenceSCBase) : X.FenceSCClause fp cs b := by
  cases b with
  | absent => trivial
  | base =>
    refine hX.fenceSCAx ?_
    intro _ _ h
    exact scOrd_of_base h
  | full =>
    refine hX.fenceSCAx ?_
    intro _ _ h
    exact scOrd_of_cause h

end PTX.Cand

namespace PTX.Interleaving

/-- **SC-consistency of a valid interleaving's candidate**, for every valid
interleaving (`Interleaving.Valid`: its dependencies and barrier synchronization follow trace
order): its candidate (`Interleaving.toCand`) is SC-consistent exactly when each of its
dependencies, syntactic and semantic, joins two events of one thread (`Label.SameThread`). Every
step of SC order in the candidate follows trace order, and coherence and the Fence-SC order are
trace order on all writes and on all `fence.sc`, so every clause but `DepsPo` holds; `DepsPo` asks
program order, trace order within a thread, of each dependency, where validity asks trace order.
So `SC` rejects the candidate of a valid interleaving with a dependency across threads
(GPUCoreTest/SCContract.lean's `crossDep_not_sc`), which the trace model of GPUCore/SC.lean
admits: `SC` is a different contract. -/
@[stratum U]
theorem scConsistent_iff {tr : Interleaving} (hw : tr.Valid) :
    tr.toCand.SCConsistent ↔ (∀ a b, tr.dep a b → (tr.lab a).SameThread (tr.lab b)) ∧
      ∀ a b, tr.sdep a b → (tr.lab a).SameThread (tr.lab b) := by
  constructor
  · intro h
    exact ⟨fun a b hab => (h.2.2.2.1 .syn a b hab).2, fun a b hab => (h.2.2.2.1 .sem a b hab).2⟩
  · rintro ⟨hd, hs⟩
    refine ⟨tr.wellFormed, ?_, ?_, ?_, ?_⟩
    · intro w w' hne hw₁ hw₂ _
      exact (lt_or_gt_of_ne hne).imp (fun h => ⟨h, hw₁, hw₂⟩) (fun h => ⟨h, hw₂, hw₁⟩)
    · intro f₁ f₂ hne h₁ h₂
      exact (lt_or_gt_of_ne hne).imp (fun h => ⟨h, h₁, h₂⟩) (fun h => ⟨h, h₂, h₁⟩)
    · rintro (_ | _) a b hab
      · exact ⟨hw.1 a b hab, hd a b hab⟩
      · exact ⟨hw.2.1 a b hab, hs a b hab⟩
    · intro a h
      refine lt_irrefl a (tr.lt_of_transGen ?_ h)
      rintro x y (h | (⟨ℓ, h⟩ | h | h) | h | h)
      · exact h.1
      · exact h.1
      · exact h.1
      · exact tr.fr_lt h
      · exact hw.2.2 x y h
      · exact h.1

end PTX.Interleaving

/-! ## The traces of GPUCore/SC.lean as PTX interleavings -/

namespace Trace

variable {A Lc : Type}

/-- The PTX label of the event `e` of a trace of GPUCore/SC.lean, at the thread map `th` (each
agent's qualified thread: GPU, cluster, CTA and thread, so that `PTX.Label.tid` is `th e.agent`)
and the byte map `ad` (each location's byte): a read is a weak read, and a write a weak write, of
the one byte `ad e.loc` of device memory at CTA scope; an event that is neither (`Act.other`) is a
weak fence, which accesses no byte. The label names no proxy, barrier or phase, and is of view 0. -/
def ptxLabel (th : A → ℕ × ℕ × ℕ × ℕ) (ad : Lc → ℕ) (e : TEvent A Lc) : PTX.Label where
  kind := match e.act with
    | .read => .read
    | .write => .write
    | .other => .fence
  sem := .weak
  scope := .cta
  thread := (th e.agent).2.2.2
  cta := (th e.agent).2.2.1
  cluster := (th e.agent).2.1
  gpu := (th e.agent).1
  proxy := none
  addr := ad e.loc
  size := 1
  bar := 0
  phase := 0
  mem := .device

/-- The PTX interleaving of the trace `tr`, at the thread map `th` and the byte map
`ad`: `tr`'s events in trace order, each labelled by `Trace.ptxLabel th ad`, with no dependency,
syntactic or semantic. The sources that `tr` names are not part of it: its candidate's reads-from
is the last write to each read's byte before it (`PTX.Interleaving.toCand`), which is what `tr`
names exactly when `tr` is well formed, for an injective `ad` (`Trace.wf_iff_lastWrite`). -/
def toInterleaving (tr : Trace A Lc) (th : A → ℕ × ℕ × ℕ × ℕ) (ad : Lc → ℕ) :
    PTX.Interleaving where
  n := tr.n
  lab i := ptxLabel th ad (tr.ev i)
  dep _ _ := False
  sdep _ _ := False

variable {th : A → ℕ × ℕ × ℕ × ℕ} {ad : Lc → ℕ}

/-- **The qualified thread of a trace event's label** is its agent's under `th`, for every thread
map, byte map and event: two events' labels are of one thread (`PTX.Label.SameThread`) exactly
when `th` maps their agents to one value. -/
@[stratum U]
theorem ptxLabel_tid (e : TEvent A Lc) : (ptxLabel th ad e).tid = th e.agent := rfl

/-- **A trace event's label writes memory exactly when the event is a write**, for every thread
map, byte map and event. -/
@[stratum U]
theorem ptxLabel_isWrite (e : TEvent A Lc) : (ptxLabel th ad e).IsWrite ↔ e.act = .write := by
  rcases e with ⟨_, _ | _ | _, _, _⟩ <;> simp [ptxLabel, PTX.Label.IsWrite]

/-- **A trace event's label reads memory exactly when the event is a read**, for every thread map,
byte map and event. -/
@[stratum U]
theorem ptxLabel_isRead (e : TEvent A Lc) : (ptxLabel th ad e).IsRead ↔ e.act = .read := by
  rcases e with ⟨_, _ | _ | _, _, _⟩ <;> simp [ptxLabel, PTX.Label.IsRead]

/-- **A trace event's label accesses memory exactly when the event is a read or a write**, for
every thread map, byte map and event. -/
@[stratum U]
theorem ptxLabel_isMem (e : TEvent A Lc) :
    (ptxLabel th ad e).IsMem ↔ e.act = .read ∨ e.act = .write :=
  or_congr (ptxLabel_isRead e) (ptxLabel_isWrite e)

/-- **The bytes of a trace event's label**, for every thread map, byte map, event and byte `ℓ`: the
label accesses `ℓ` exactly when the event is a read or a write and `ℓ` is the byte `ad e.loc` of
its location. -/
@[stratum U]
theorem ptxLabel_byte (e : TEvent A Lc) (ℓ : ℕ) :
    (ptxLabel th ad e).Byte ℓ ↔ (e.act = .read ∨ e.act = .write) ∧ ℓ = ad e.loc := by
  show ((ptxLabel th ad e).IsMem ∧ ad e.loc ≤ ℓ ∧ ℓ < ad e.loc + 1) ↔ _
  rw [ptxLabel_isMem]
  constructor
  · rintro ⟨h, h₁, h₂⟩
    exact ⟨h, by omega⟩
  · rintro ⟨h, rfl⟩
    exact ⟨h, le_refl _, Nat.lt_succ_self _⟩

/-- **A trace event's label is no barrier arrive**, for every thread map, byte map and event. -/
@[stratum U]
theorem ptxLabel_kind_ne_barArrive (e : TEvent A Lc) : (ptxLabel th ad e).kind ≠ .barArrive := by
  rcases e with ⟨_, _ | _ | _, _, _⟩ <;> exact fun h => PTX.Kind.noConfusion h

/-- **Every trace label is a label at the identity maps**, for every thread map
`th`, byte map `ad`, injective or not, and event `t`: `Trace.ptxLabel th ad t` is, by definition,
`Trace.ptxLabel id id` of the event with agent `th t.agent`, location `ad t.loc` and `t`'s kind and
source. So the label hypothesis of `Trace.exists_represents` (and of
`Trace.exists_of_scConsistent`) holds of every candidate whose labels are `Trace.ptxLabel th ad`
labels, with no renaming of events and no condition on the maps. -/
@[stratum U]
theorem ptxLabel_id (th : A → ℕ × ℕ × ℕ × ℕ) (ad : Lc → ℕ) (t : TEvent A Lc) :
    ptxLabel th ad t = ptxLabel id id (⟨th t.agent, t.act, ad t.loc, t.src⟩ : TEvent _ ℕ) :=
  rfl

/-- **A trace's interleaving is valid** (`PTX.Interleaving.Valid`), for every trace, thread map and
byte map: it has no dependency and no barrier arrive (`ptxLabel_kind_ne_barArrive`), so no barrier
synchronization. -/
@[stratum U]
theorem toInterleaving_valid (tr : Trace A Lc) (th : A → ℕ × ℕ × ℕ × ℕ) (ad : Lc → ℕ) :
    (tr.toInterleaving th ad).Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ h => absurd h.1 (ptxLabel_kind_ne_barArrive _)⟩

/-- **The candidate of every trace's interleaving is SC-consistent** (the forward
direction), for every trace of GPUCore/SC.lean, well formed or not, every length, every thread map
`th` and every byte map `ad`: the interleaving is valid (`toInterleaving_valid`) and has no
dependency, so `PTX.Interleaving.scConsistent_iff` applies. Its reads-from is `tr`'s sources
exactly when `tr` is well formed (`wf_iff_lastWrite`, for an injective `ad`). -/
@[stratum U]
theorem toInterleaving_sc (tr : Trace A Lc) (th : A → ℕ × ℕ × ℕ × ℕ) (ad : Lc → ℕ) :
    (tr.toInterleaving th ad).toCand.SCConsistent :=
  (PTX.Interleaving.scConsistent_iff (toInterleaving_valid tr th ad)).2
    ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩

/-- **The last write before a read of a trace's interleaving** (`PTX.Interleaving.LastWrite`), for
every trace, thread map, injective byte map `ad`, read `r` and event `w`: `w` is the last write to
the byte of `r`'s location before `r` exactly when `w` is a write to `r`'s location before `r` and
no write to that location lies between them in trace order, the condition of `Trace.WF`. -/
@[stratum U]
theorem lastWrite_iff (had : Function.Injective ad) {tr : Trace A Lc} {w r : Fin tr.n}
    (hr : (tr.ev r).act = .read) :
    (tr.toInterleaving th ad).LastWrite w r (ad (tr.ev r).loc) ↔
      w.val < r.val ∧ (tr.ev w).act = .write ∧ (tr.ev w).loc = (tr.ev r).loc ∧
        ∀ k : Fin tr.n, w.val < k.val → k.val < r.val → (tr.ev k).act = .write →
          (tr.ev k).loc ≠ (tr.ev r).loc := by
  have hb : ∀ k : Fin tr.n, ((tr.toInterleaving th ad).lab k).Byte (ad (tr.ev r).loc) ↔
      ((tr.ev k).act = .read ∨ (tr.ev k).act = .write) ∧ (tr.ev k).loc = (tr.ev r).loc :=
    fun k => (ptxLabel_byte _ _).trans (and_congr Iff.rfl
      ⟨fun h => (had h).symm, fun h => by rw [h]⟩)
  constructor
  · rintro ⟨h₁, hw, hbw, -, -, hk⟩
    exact ⟨h₁, (ptxLabel_isWrite _).1 hw, ((hb w).1 hbw).2, fun k h₂ h₃ hkw hl =>
      hk k h₂ h₃ ((ptxLabel_isWrite _).2 hkw) ((hb k).2 ⟨Or.inr hkw, hl⟩)⟩
  · rintro ⟨h₁, hw, hl, hk⟩
    exact ⟨h₁, (ptxLabel_isWrite _).2 hw, (hb w).2 ⟨Or.inr hw, hl⟩, (ptxLabel_isRead _).2 hr,
      (hb r).2 ⟨Or.inl hr, rfl⟩, fun k h₂ h₃ hkw hkb =>
        hk k h₂ h₃ ((ptxLabel_isWrite _).1 hkw) ((hb k).1 hkb).2⟩

/-- **A trace is well formed exactly when its interleaving's reads-from is its sources, each in
range** (the corrected `wf_iff_lastWrite`), for every trace of GPUCore/SC.lean,
every length, every thread map and every injective byte map `ad`: `tr.WF` holds exactly when, at
each read `r`, each source `r` names (`some k`) is an index `k < tr.n`, and at each index `w`, `r`
names `w` exactly when `w` is the last write to the byte of `r`'s location before `r`
(`PTX.Interleaving.LastWrite`, the reads-from of `PTX.Interleaving.toCand`); so a read that names no
source has no such write and reads the initial value. Without the range, a read that names an
index out of range (GPUCoreTest/SCContract.lean's `rd1`, one read naming `1`) meets the second
condition and is not well formed; without injectivity, two locations of one byte are read as one
(GPUCoreTest/SCContract.lean's `dup`). -/
@[stratum U]
theorem wf_iff_lastWrite (had : Function.Injective ad) (tr : Trace A Lc) :
    tr.WF ↔ ∀ r : Fin tr.n, (tr.ev r).act = .read →
      (∀ k, (tr.ev r).src = some k → k < tr.n) ∧
        ∀ w : Fin tr.n, ((tr.ev r).src = some w.val ↔
          (tr.toInterleaving th ad).LastWrite w r (ad (tr.ev r).loc)) := by
  constructor
  · intro hwf r hr
    rcases hwf r hr with ⟨hn, hk⟩ | ⟨w, hs, hlt, hw, hl, hk⟩
    · refine ⟨fun k h => ?_, fun w => ⟨fun h => ?_, fun h => ?_⟩⟩
      · rw [hn] at h
        cases h
      · rw [hn] at h
        cases h
      · obtain ⟨h₁, hw, hl, -⟩ := (lastWrite_iff had hr).1 h
        exact absurd hl (hk w h₁ hw)
    · refine ⟨fun k h => ?_, fun w' => ⟨fun h => ?_, fun h => ?_⟩⟩
      · have he : w.val = k := Option.some.inj (hs.symm.trans h)
        exact he ▸ w.isLt
      · have he : w' = w := Fin.ext (Option.some.inj (h.symm.trans hs))
        subst he
        exact (lastWrite_iff had hr).2 ⟨hlt, hw, hl, hk⟩
      · obtain ⟨h₁, hw', hl', hk'⟩ := (lastWrite_iff had hr).1 h
        rcases lt_trichotomy w'.val w.val with h₂ | h₂ | h₂
        · exact absurd hl (hk' w h₂ hlt hw)
        · rw [show w' = w from Fin.ext h₂]
          exact hs
        · exact absurd hl' (hk w' h₂ h₁ hw')
  · intro h r hr
    obtain ⟨hrange, hag⟩ := h r hr
    cases hs : (tr.ev r).src with
    | none =>
      refine Or.inl ⟨rfl, fun k hk hkw hkl => ?_⟩
      obtain ⟨w', hw'⟩ := (tr.toInterleaving th ad).exists_lastWrite (w := k) (r := r)
        (ℓ := ad (tr.ev r).loc) hk ((ptxLabel_isWrite _).2 hkw)
        ((ptxLabel_byte _ _).2 ⟨Or.inr hkw, by rw [hkl]⟩) ((ptxLabel_isRead _).2 hr)
        ((ptxLabel_byte _ _).2 ⟨Or.inl hr, rfl⟩)
      have h' := (hag w').2 hw'
      rw [hs] at h'
      cases h'
    | some k =>
      have hk := hrange k hs
      exact Or.inr ⟨⟨k, hk⟩, rfl, (lastWrite_iff had hr).1 ((hag ⟨k, hk⟩).1 hs)⟩

/-- **The trace `tr` and the bijection `e` represent the candidate `X`**, for every
candidate `X`, trace `tr` of GPUCore/SC.lean over qualified threads and bytes, and bijection `e` of
`X`'s events with `tr`'s: first, the conclusions of `Trace.exists_of_scConsistent`: `tr` is well
formed (`Trace.WF`), and `e` keeps labels, program order, reads-from at every byte, coherence
between overlapping writes, the Fence-SC order and both dependency relations, between `X` and the
candidate of `tr.toInterleaving id id` (`PTX.Interleaving.toCand`); second, **the order condition**:
every coherence edge of `X`, between overlapping writes or not, is a coherence edge of that
candidate, so it joins two writes and goes forward in trace order (`e a < e b`). Both parts are used: `Trace.scConsistent_of_represents` takes from the order condition that coherence
goes forward (so SC order has no cycle) and that it relates writes (`Cand.WellFormed`), and going
forward alone is not the condition: GPUCoreTest/SCContract.lean's `fenceCo` (two weak fences with
a coherence edge from the first to the second, not well formed, since neither endpoint writes) meets
the first part and goes forward at its trace (`fenceCo_old`), while no trace represents it
(`fenceCo_not_represents`). The first part alone compares no coherence between writes that do not
overlap, so it holds of GPUCoreTest/SCContract.lean's `twoWco` (`twoW` with coherence `a ≠ b`, a
cycle of `PTX.Cand.SCStep`, not SC-consistent) at `twoW`'s trace (`twoWco_old`), and the order
condition fails there at every trace and bijection (`twoWco_not_order`). The other steps of SC order
need no condition of their own: a from-read (`PTX.Cand.FR`) joins a read and a write of one byte
through reads-from and coherence between two writes of that byte, which the first part compares, and
no label of a trace event is a barrier event or a `fence.sc`. -/
def Represents (X : PTX.Cand) (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : X.E ≃ Fin tr.n) : Prop :=
  (tr.WF ∧
    (∀ a, (tr.toInterleaving id id).lab (e a) = X.lab a) ∧
    (∀ a b, X.po a b ↔ (tr.toInterleaving id id).toCand.po (e a) (e b)) ∧
    (∀ w r ℓ, X.rf w r ℓ ↔ (tr.toInterleaving id id).toCand.rf (e w) (e r) ℓ) ∧
    (∀ a b, (X.lab a).Overlap (X.lab b) →
      (X.co a b ↔ (tr.toInterleaving id id).toCand.co (e a) (e b))) ∧
    (∀ a b, X.sc a b ↔ (tr.toInterleaving id id).toCand.sc (e a) (e b)) ∧
    (∀ a b, X.dep a b ↔ (tr.toInterleaving id id).toCand.dep (e a) (e b)) ∧
    ∀ a b, X.sdep a b ↔ (tr.toInterleaving id id).toCand.sdep (e a) (e b)) ∧
  ∀ a b, X.co a b → (tr.toInterleaving id id).toCand.co (e a) (e b)

/-- **Every SC-consistent candidate with trace labels and no dependency is represented by a
well-formed trace** (the order condition), for every candidate `X`
with these hypotheses, each with the candidates it excludes:
- `X` is SC-consistent (`PTX.Cand.SCConsistent`);
- `X` has finitely many events (`Finite X.E`), as a trace has `tr.n`: it excludes candidates with
  infinitely many events;
- each label of `X` is a trace event's label at the identity maps (`Trace.ptxLabel id id t`: a weak
  read or write of the one byte `t.loc`, or a weak fence, by the qualified thread `t.agent`): it
  excludes read-modify-writes, barrier events, `fence.sc`, strong accesses and accesses of more
  than one byte (no trace event is labelled so); a label `Trace.ptxLabel th ad t` at any thread map
  `th` and byte map `ad`, injective or not, is of this form, at the event with agent `th t.agent`
  and location `ad t.loc` (`Trace.ptxLabel_id`, by `rfl`);
- `X` has no dependency, syntactic or semantic: it excludes candidates such as
  GPUCoreTest/SCContract.lean's `crossDep`, since `Trace.toInterleaving` has none.
Then some well-formed trace `tr` and bijection `e` represent `X` (`Trace.Represents`): `e` keeps
labels, program order, reads-from at every byte, coherence between overlapping writes, the
Fence-SC order and both dependency relations, with `tr.toInterleaving id id`'s candidate, and every
coherence edge of `X` is one of that candidate's (the order condition). `e` numbers the events
along a linear extension of SC order (`PTX.Cand.SCStep`, acyclic by `SCConsistent`), so every step
of SC order, every coherence edge included, goes forward; each read names the reads-from source of
its byte, and reads-from is the last write before the read by `PTX.Cand.CoTotal` (a later
overlapping write in coherence would be from-read after the read). The converse, for every
candidate with no hypothesis, is `Trace.scConsistent_of_represents`, and the two are
`Trace.scConsistent_iff_represents`. Coherence is equal to the trace candidate's between
overlapping writes only: `toCand`'s relates every two writes, and GPUCoreTest/SCContract.lean's
`twoW` (two writes to two bytes, no coherence) is an SC-consistent candidate with these hypotheses
that keeps coherence on all writes with no trace's candidate (`twoW_not_trace`). -/
@[stratum U]
theorem exists_represents {X : PTX.Cand} (hX : X.SCConsistent) [Finite X.E]
    (hlab : ∀ a, ∃ t : TEvent (ℕ × ℕ × ℕ × ℕ) ℕ, X.lab a = ptxLabel id id t)
    (hdep : ∀ a b, ¬ X.dep a b) (hsdep : ∀ a b, ¬ X.sdep a b) :
    ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : X.E ≃ Fin tr.n), Represents X tr e := by
  classical
  obtain ⟨⟨hrfT, hrfF, hcoW, hscF, hpoT, -, -, -, hpoTot⟩, hco, -, -, hac⟩ := hX
  let po : PartialOrder X.E :=
    { le := Relation.ReflTransGen X.SCStep
      le_refl := fun _ => Relation.ReflTransGen.refl
      le_trans := fun _ _ _ => Relation.ReflTransGen.trans
      le_antisymm := fun a b hab hba => by
        rcases Relation.reflTransGen_iff_eq_or_transGen.1 hab with h | h
        · exact h.symm
        rcases Relation.reflTransGen_iff_eq_or_transGen.1 hba with h' | h'
        · exact h'
        exact absurd (h.trans h') (hac a) }
  have : Finite (LinearExtension X.E) := inferInstanceAs (Finite X.E)
  let : Fintype (LinearExtension X.E) := Fintype.ofFinite _
  let f := Fintype.orderIsoFinOfCardEq (LinearExtension X.E) rfl
  let e : X.E ≃ Fin (Fintype.card (LinearExtension X.E)) := f.symm.toEquiv
  have hlt : ∀ a b, X.SCStep a b → e a < e b := by
    intro a b h
    have hne : a ≠ b := by
      rintro rfl
      exact hac a (Relation.TransGen.single h)
    have hle : toLinearExtension a ≤ toLinearExtension b :=
      toLinearExtension.monotone (Relation.ReflTransGen.single h)
    exact f.symm.lt_iff_lt.2 (lt_of_le_of_ne hle hne)
  let ev : Fin (Fintype.card (LinearExtension X.E)) → TEvent (ℕ × ℕ × ℕ × ℕ) ℕ := fun i =>
    let t := Classical.choose (hlab (e.symm i))
    { t with src := if h : ∃ w, X.rf w (e.symm i) t.loc then some (e (Classical.choose h)).val
                    else none }
  let tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ := ⟨_, ev⟩
  have hl' : ∀ i, (tr.toInterleaving id id).lab i = X.lab (e.symm i) := fun i =>
    (Classical.choose_spec (hlab (e.symm i))).symm
  have hl : ∀ a, (tr.toInterleaving id id).lab (e a) = X.lab a := fun a =>
    (hl' (e a)).trans (congrArg X.lab (e.symm_apply_apply a))
  have hRW : ∀ a, (X.lab a).IsRead → ¬ (X.lab a).IsWrite := fun a h₁ h₂ => by
    obtain ⟨t, ht⟩ := hlab a
    rw [ht, ptxLabel_isRead] at h₁
    rw [ht, ptxLabel_isWrite] at h₂
    rw [h₁] at h₂
    cases h₂
  have hSC : ∀ a, ¬ (X.lab a).IsFenceSC := fun a h => by
    obtain ⟨t, ht⟩ := hlab a
    rw [ht] at h
    cases h.2
  have hFR : ∀ r w ℓ, (X.lab r).IsRead → (X.lab w).IsWrite → (X.lab w).Byte ℓ →
      ((∃ w', X.rf w' r ℓ ∧ X.co w' w) ∨ X.ReadsInit r ℓ) → e r < e w :=
    fun r w ℓ hr hw hb h => hlt r w (Or.inr (Or.inl (Or.inr (Or.inr
      ⟨fun hrw => hRW r hr (hrw ▸ hw), ℓ, hw, hb, h⟩))))
  have hrf : ∀ w r ℓ, X.rf w r ℓ ↔ (tr.toInterleaving id id).LastWrite (e w) (e r) ℓ := by
    intro w r ℓ
    constructor
    · intro h
      obtain ⟨hw, hr, hbw, hbr⟩ := hrfT w r ℓ h
      refine ⟨hlt w r (Or.inr (Or.inl (Or.inl ⟨ℓ, h⟩))), (hl w).symm ▸ hw, (hl w).symm ▸ hbw,
        (hl r).symm ▸ hr, (hl r).symm ▸ hbr, fun w' h₁ h₂ hw' hb' => ?_⟩
      rw [hl'] at hw' hb'
      have h₁' : e w < e (e.symm w') := lt_of_lt_of_eq h₁ (e.apply_symm_apply w').symm
      have h₂' : e (e.symm w') < e r := lt_of_eq_of_lt (e.apply_symm_apply w') h₂
      have hne : w ≠ e.symm w' := fun hh => lt_irrefl _ (hh ▸ h₁')
      rcases hco w (e.symm w') hne hw hw' ⟨ℓ, hbw, hb'⟩ with hc | hc
      · exact lt_asymm h₂' (hFR r _ ℓ hr hw' hb' (Or.inl ⟨w, h, hc⟩))
      · exact lt_asymm h₁' (hlt _ _ (Or.inr (Or.inl (Or.inr (Or.inl hc)))))
    · rintro ⟨hwr, hw, hbw, hr, hbr, hlast⟩
      rw [hl] at hw hbw hr hbr
      by_cases h0 : ∃ w0, X.rf w0 r ℓ
      · obtain ⟨w0, h0⟩ := h0
        by_cases hw0 : w0 = w
        · exact hw0 ▸ h0
        obtain ⟨hw0', -, hb0, -⟩ := hrfT w0 r ℓ h0
        rcases hco w w0 (Ne.symm hw0) hw hw0' ⟨ℓ, hbw, hb0⟩ with hc | hc
        · exact absurd ((hl w0).symm ▸ hb0) (hlast (e w0) (hlt _ _ (Or.inr (Or.inl (Or.inr
            (Or.inl hc))))) (hlt _ _ (Or.inr (Or.inl (Or.inl ⟨ℓ, h0⟩)))) ((hl w0).symm ▸ hw0'))
        · exact absurd hwr (lt_asymm (hFR r w ℓ hr hw hbw (Or.inl ⟨w0, h0, hc⟩)))
      · exact absurd hwr (lt_asymm (hFR r w ℓ hr hw hbw (Or.inr ⟨hr, hbr, fun w h => h0 ⟨w, h⟩⟩)))
  have hfw : ∀ a b, X.co a b → (tr.toInterleaving id id).toCand.co (e a) (e b) := fun a b h =>
    ⟨hlt a b (Or.inr (Or.inl (Or.inr (Or.inl h)))), (hl a).symm ▸ (hcoW a b h).1,
      (hl b).symm ▸ (hcoW a b h).2⟩
  refine ⟨tr, e, ⟨?_, hl, fun a b => ⟨fun h => ⟨hlt a b (Or.inl h), ?_⟩, fun h => ?_⟩,
    hrf, fun a b hab => ⟨hfw a b, fun h => ?_⟩,
    fun a b => ⟨fun h => ?_, fun h => ?_⟩, fun a b => ⟨fun h => absurd h (hdep a b), False.elim⟩,
    fun a b => ⟨fun h => absurd h (hsdep a b), False.elim⟩⟩, hfw⟩
  · refine (wf_iff_lastWrite (th := id) (ad := id) Function.injective_id tr).2 fun r _ =>
      ⟨fun k hk => ?_, fun w => ?_⟩
    · change (if h : ∃ w, X.rf w (e.symm r) _ then some (e (Classical.choose h)).val
        else none) = some k at hk
      split at hk
      · cases hk
        exact Fin.isLt _
      · cases hk
    · have hrw : X.rf (e.symm w) (e.symm r) (Classical.choose (hlab (e.symm r))).loc ↔
          (tr.toInterleaving id id).LastWrite w r (id (tr.ev r).loc) := by
        have h := hrf (e.symm w) (e.symm r) (Classical.choose (hlab (e.symm r))).loc
        rw [e.apply_symm_apply, e.apply_symm_apply] at h
        exact h
      refine Iff.trans ?_ hrw
      change (if h : ∃ w, X.rf w (e.symm r) _ then some (e (Classical.choose h)).val
        else none) = some w.val ↔ _
      split
      · rename_i h
        constructor
        · intro hs
          have : e (Classical.choose h) = w := Fin.ext (Option.some.inj hs)
          rw [← this, e.symm_apply_apply]
          exact Classical.choose_spec h
        · intro hs
          rw [hrfF _ _ _ _ (Classical.choose_spec h) hs, e.apply_symm_apply]
      · rename_i h
        exact ⟨fun hs => (Option.some_ne_none _ hs.symm).elim, fun hs => (h ⟨_, hs⟩).elim⟩
  · rw [hl, hl]
    exact hpoT a b h
  · obtain ⟨h₁, h₂⟩ := h
    rw [hl, hl] at h₂
    rcases hpoTot a b h₂ with hh | hh | hh
    · exact absurd (hh ▸ h₁) (lt_irrefl _)
    · exact hh
    · exact absurd h₁ (lt_asymm (hlt b a (Or.inl hh)))
  · obtain ⟨h₁, h₂, h₃⟩ := h
    rw [hl] at h₂ h₃
    have hne : a ≠ b := fun hh => lt_irrefl _ (hh ▸ h₁)
    rcases hco a b hne h₂ h₃ hab with hc | hc
    · exact hc
    · exact absurd h₁ (lt_asymm (hlt b a (Or.inr (Or.inl (Or.inr (Or.inl hc))))))
  · exact absurd (hscF a b h).1 (hSC a)
  · exact absurd ((hl a).symm ▸ h.2.1 : (X.lab a).IsFenceSC) (hSC a)

/-- **The trace of an SC-consistent candidate, without the order condition** (the
statement of round 140, kept: a corollary of `Trace.exists_represents`), for every candidate `X`
with the hypotheses of `Trace.exists_represents` (SC-consistent, finitely many events, each
labelled `Trace.ptxLabel id id t`, which every `Trace.ptxLabel th ad t` is (`Trace.ptxLabel_id`),
and no dependency): some well-formed trace `tr` and bijection `e` of `X`'s events with `tr`'s keep
labels, program order, reads-from at every byte, coherence between overlapping writes, the Fence-SC
order and both dependency relations, with `tr.toInterleaving id id`'s candidate. This is one way
only: these conclusions do not decide SC-consistency, since GPUCoreTest/SCContract.lean's
`twoWco` (`twoW` with coherence `a ≠ b`, a cycle of SC order) meets them at `twoW`'s trace
(`twoWco_old`) and is not SC-consistent (`twoWco_not_sc`). With the order condition
(every coherence edge of `X` joins two writes and goes forward in trace order, `Trace.Represents`)
they do (`Trace.scConsistent_iff_represents`). -/
@[stratum U]
theorem exists_of_scConsistent {X : PTX.Cand} (hX : X.SCConsistent) [Finite X.E]
    (hlab : ∀ a, ∃ t : TEvent (ℕ × ℕ × ℕ × ℕ) ℕ, X.lab a = ptxLabel id id t)
    (hdep : ∀ a b, ¬ X.dep a b) (hsdep : ∀ a b, ¬ X.sdep a b) :
    ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : X.E ≃ Fin tr.n), tr.WF ∧
      (∀ a, (tr.toInterleaving id id).lab (e a) = X.lab a) ∧
      (∀ a b, X.po a b ↔ (tr.toInterleaving id id).toCand.po (e a) (e b)) ∧
      (∀ w r ℓ, X.rf w r ℓ ↔ (tr.toInterleaving id id).toCand.rf (e w) (e r) ℓ) ∧
      (∀ a b, (X.lab a).Overlap (X.lab b) →
        (X.co a b ↔ (tr.toInterleaving id id).toCand.co (e a) (e b))) ∧
      (∀ a b, X.sc a b ↔ (tr.toInterleaving id id).toCand.sc (e a) (e b)) ∧
      (∀ a b, X.dep a b ↔ (tr.toInterleaving id id).toCand.dep (e a) (e b)) ∧
      ∀ a b, X.sdep a b ↔ (tr.toInterleaving id id).toCand.sdep (e a) (e b) :=
  (exists_represents hX hlab hdep hsdep).imp fun _ => Exists.imp fun _ => And.left

/-- **A candidate that a well-formed trace represents is SC-consistent** (the reverse
of `Trace.exists_represents`), for every candidate `X`, trace `tr` and bijection `e` with
`Trace.Represents X tr e`, with no other hypothesis (the representation gives finitely many events,
trace labels and no dependency). Every step of SC order (`PTX.Cand.SCStep`) goes forward in trace
order under `e`: program order and reads-from as in the trace's candidate, coherence by the order
condition, a from-read as a from-read of the trace's candidate (`PTX.Interleaving.fr_lt`), and
barrier synchronization and the Fence-SC order never (no trace label is a barrier arrive) or as in
the trace's candidate; so SC order has no cycle. `X` is well formed (reads-from is a last write, so
from one write per byte; coherence and the Fence-SC order relate what the trace's candidate's do, so
coherence relates writes, the endpoint part of the order condition; program order is trace order
within a thread), coherence relates every two distinct overlapping writes and the Fence-SC order
every two distinct `fence.sc` (they are related one way in trace order), and dependencies are none.
The order condition is needed: without it, GPUCoreTest/SCContract.lean's `twoWco` meets the rest
(`twoWco_old`) and is not SC-consistent, and so is its endpoint part: with going forward in trace
order in its place, GPUCoreTest/SCContract.lean's `fenceCo` meets the rest and goes forward
(`fenceCo_old`) and is not well formed (`fenceCo_not_wf`). -/
@[stratum U]
theorem scConsistent_of_represents {X : PTX.Cand} {tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ}
    {e : X.E ≃ Fin tr.n} (h : Represents X tr e) : X.SCConsistent := by
  obtain ⟨⟨-, hl, hpo, hrf, hco, hsc, hdep, hsdep⟩, hfw⟩ := h
  have hfin : Finite X.E := Finite.of_equiv _ e.symm
  have hlw : ∀ w r ℓ, X.rf w r ℓ → (tr.toInterleaving id id).LastWrite (e w) (e r) ℓ :=
    fun w r ℓ h => (hrf w r ℓ).1 h
  have hstep : ∀ a b, X.SCStep a b → e a < e b := by
    rintro a b (h | (⟨ℓ, h⟩ | h | ⟨hne, ℓ, hw, hb, hc⟩) | h | h)
    · exact ((hpo a b).1 h).1
    · exact (hlw a b ℓ h).1
    · exact (hfw a b h).1
    · have hl' : ∀ a, (tr.toInterleaving id id).toCand.lab (e a) = X.lab a := hl
      refine (tr.toInterleaving id id).fr_lt ⟨e.injective.ne hne, ℓ, (hl' b).symm ▸ hw,
        (hl' b).symm ▸ hb, ?_⟩
      rcases hc with ⟨w', h₁, h₂⟩ | ⟨hr, hbr, hn⟩
      · exact Or.inl ⟨e w', hlw w' a ℓ h₁, hfw w' b h₂⟩
      · refine Or.inr ⟨(hl' a).symm ▸ hr, (hl' a).symm ▸ hbr, fun w hw' => ?_⟩
        obtain ⟨w, rfl⟩ := e.surjective w
        exact hn w ((hrf _ _ _).2 hw')
    · have h₁ : (X.lab a).kind = .barArrive := h.1
      rw [← hl a] at h₁
      exact absurd h₁ (ptxLabel_kind_ne_barArrive _)
    · exact ((hsc a b).1 h).1
  have hlt : ∀ a b, Relation.TransGen X.SCStep a b → e a < e b := by
    intro a b h
    induction h with
    | single h => exact hstep _ _ h
    | tail _ h ih => exact ih.trans (hstep _ _ h)
  refine ⟨⟨fun w r ℓ h => ?_, fun w w' r ℓ h h' => ?_, fun w w' h => ?_, fun a b h => ?_,
    fun a b h => ?_, fun a h => lt_irrefl _ ((hpo a a).1 h).1, fun a b c h h' => (hpo a c).2
      (PTX.Interleaving.po_trans _ _ _ _ ((hpo a b).1 h) ((hpo b c).1 h')),
    fun _ => Set.toFinite _, fun a b hab => ?_⟩, fun w w' hne hw hw' ho => ?_,
    fun f₁ f₂ hne h₁ h₂ => ?_, ?_, fun a h => lt_irrefl _ (hlt a a h)⟩
  · obtain ⟨-, hw, hbw, hr, hbr, -⟩ := hlw w r ℓ h
    exact ⟨hl w ▸ hw, hl r ▸ hr, hl w ▸ hbw, hl r ▸ hbr⟩
  · have h₁ := hlw w r ℓ h
    have h₂ := hlw w' r ℓ h'
    refine e.injective ?_
    rcases lt_trichotomy (e w) (e w') with hh | hh | hh
    · exact absurd h₂.2.2.1 (h₁.2.2.2.2.2 (e w') hh h₂.1 h₂.2.1)
    · exact hh
    · exact absurd h₁.2.2.1 (h₂.2.2.2.2.2 (e w) hh h₁.1 h₁.2.1)
  · obtain ⟨-, hw, hw'⟩ := hfw w w' h
    exact ⟨hl w ▸ hw, hl w' ▸ hw'⟩
  · obtain ⟨-, h₁, h₂⟩ := (hsc a b).1 h
    exact ⟨hl a ▸ h₁, hl b ▸ h₂⟩
  · obtain ⟨-, h'⟩ := (hpo a b).1 h
    rw [hl, hl] at h'
    exact h'
  · by_cases hne : a = b
    · exact Or.inl hne
    · rcases lt_or_gt_of_ne (e.injective.ne hne) with hh | hh
      · exact Or.inr (Or.inl ((hpo a b).2 ⟨hh, by rw [hl, hl]; exact hab⟩))
      · exact Or.inr (Or.inr ((hpo b a).2 ⟨hh, by rw [hl, hl]; exact Eq.symm hab⟩))
  · rcases lt_or_gt_of_ne (e.injective.ne hne) with hh | hh
    · exact Or.inl ((hco w w' ho).2 ⟨hh, (hl w).symm ▸ hw, (hl w').symm ▸ hw'⟩)
    · obtain ⟨ℓ, h₁, h₂⟩ := ho
      exact Or.inr ((hco w' w ⟨ℓ, h₂, h₁⟩).2 ⟨hh, (hl w').symm ▸ hw', (hl w).symm ▸ hw⟩)
  · rcases lt_or_gt_of_ne (e.injective.ne hne) with hh | hh
    · exact Or.inl ((hsc f₁ f₂).2 ⟨hh, (hl f₁).symm ▸ h₁, (hl f₂).symm ▸ h₂⟩)
    · exact Or.inr ((hsc f₂ f₁).2 ⟨hh, (hl f₂).symm ▸ h₂, (hl f₁).symm ▸ h₁⟩)
  · rintro (_ | _) a b h
    · exact False.elim ((hdep a b).1 h)
    · exact False.elim ((hsdep a b).1 h)

/-- **SC-consistency is being represented by a well-formed trace**, for every
candidate `X` with finitely many events, each labelled as a trace event at the identity maps
(`Trace.ptxLabel id id t`), and no dependency, syntactic or semantic (the hypotheses of
`Trace.exists_represents`, each with the candidates it excludes there): `X` is SC-consistent
exactly when some well-formed trace and bijection represent it (`Trace.Represents`: labels,
program order, reads-from, coherence between overlapping writes, the Fence-SC order and the
dependencies kept, and every coherence edge joining two writes and going forward in trace
order). Forward is
`Trace.exists_represents`, back `Trace.scConsistent_of_represents`, which needs no hypothesis. -/
@[stratum U]
theorem scConsistent_iff_represents {X : PTX.Cand} [Finite X.E]
    (hlab : ∀ a, ∃ t : TEvent (ℕ × ℕ × ℕ × ℕ) ℕ, X.lab a = ptxLabel id id t)
    (hdep : ∀ a b, ¬ X.dep a b) (hsdep : ∀ a b, ¬ X.sdep a b) :
    X.SCConsistent ↔ ∃ (tr : Trace (ℕ × ℕ × ℕ × ℕ) ℕ) (e : X.E ≃ Fin tr.n), Represents X tr e :=
  ⟨fun hX => exists_represents hX hlab hdep hsdep, fun ⟨_, _, h⟩ => scConsistent_of_represents h⟩

end Trace

open PTX

/-- **Sequential consistency as a contract** (reading R-SC-CAND) over the executions of `ptxSpace P
O`, for every program, observations and fence proxy reading `fp`: the clauses
`Cand.SCConsistent`, sequential consistency with dependencies in program order, which is not the
trace model of GPUCore/SC.lean (it rejects a valid interleaving's candidate with a
dependency across threads, `PTX.Interleaving.scConsistent_iff`); applicability at every launch (an SC machine); no surviving law; the laws
`Cand.scHolds fp`; base causality order as `ord` at every location and moral strength as `exempt`,
as for `PTX95`; races with defined behaviour; no UB (`perExecution`, vacuously); and the id of its
reading. -/
def SC (P : Prog) (O : SpaceObs P) (fp : FenceProxy) : Contract (ptxSpace P O) PTXVocab where
  Consistent X := X.1.SCConsistent
  Applies _ := True
  survives := []
  Holds l _ X := X.1.scHolds fp l
  ord X _ a b := X.1.Base fp a b
  exempt X a b := X.1.MS fp a b
  outcome := .defined
  ubScope := .perExecution
  clauses := ["R-SC-CAND"]

variable {P : Prog} {O : SpaceObs P} {fp : FenceProxy}

/-- **`noReadFuture`** of `SC`, for every program, observations and fence proxy reading. -/
@[stratum U]
theorem SC.provides_noReadFuture : Provides (SC P O fp) .noReadFuture :=
  ⟨fun X (h : X.1.SCConsistent) => h.noReadFuture⟩

/-- **`noReadStale`** of `SC`, for every program, observations and fence proxy reading. -/
@[stratum U]
theorem SC.provides_noReadStale : Provides (SC P O fp) .noReadStale :=
  ⟨fun X (h : X.1.SCConsistent) => h.noReadStale⟩

/-- **`coOrd`** of `SC`, for every program, observations and fence proxy reading. -/
@[stratum U]
theorem SC.provides_coOrd : Provides (SC P O fp) .coOrd :=
  ⟨fun X (h : X.1.SCConsistent) => h.coOrd⟩

/-- **`ordAcyclic`** of `SC`, for every program, observations and fence proxy reading: base
causality order lies in SC order (`Cand.scOrd_of_base`), which has no cycle. -/
@[stratum U]
theorem SC.provides_ordAcyclic : Provides (SC P O fp) .ordAcyclic :=
  ⟨fun X (h : X.1.SCConsistent) => h.baseAcyclic⟩

/-- **`chain`** of `SC`, for every program, observations, fence proxy reading and endpoint rule:
it holds of every candidate, since `ord` is base causality order. -/
@[stratum U]
theorem SC.provides_chain (ep : PTXVocab.EndpointRule) : Provides (SC P O fp) (.chain ep) :=
  ⟨fun _ _ _ _ h _ => h⟩

/-- **`edge barPhase`** of `SC`, for every program, observations and fence proxy reading. -/
@[stratum U]
theorem SC.provides_barPhase : Provides (SC P O fp) (.edge .barPhase) :=
  ⟨fun _ _ _ _ hb => .single (.inr (.inr (.inl hb)))⟩

/-- **`rmwAtomic`** of `SC`, for every program, observations, fence proxy reading, RMW operation,
scope pair and memory kind: serial atomics follow from coherence on overlapping writes and the
acyclicity of SC order. -/
@[stratum U]
theorem SC.provides_rmwAtomic (op : PTXVocab.RMWOp) (sc : PTXVocab.ScopePair) (k : MemKind) :
    Provides (SC P O fp) (.rmwAtomic op sc k) :=
  ⟨fun X (h : X.1.SCConsistent) => h.rmwSerial k⟩

/-- **`coTotalStrong`** of `SC`, for every program, observations and fence proxy reading. -/
@[stratum U]
theorem SC.provides_coTotalStrong : Provides (SC P O fp) .coTotalStrong :=
  ⟨fun X (h : X.1.SCConsistent) => h.2.1⟩

/-- **`ntaSem`** of `SC`, for every program, observations, fence proxy reading and dependency
relation: dependencies follow program order (`Cand.DepsPo`). -/
@[stratum U]
theorem SC.provides_ntaSem (d : PTXVocab.DepRel) : Provides (SC P O fp) (.ntaSem d) :=
  ⟨fun X (h : X.1.SCConsistent) => h.ntaOf d⟩

/-- **`fenceSC`** of `SC`, for every program, observations, fence proxy reading and Fence-SC
option, at every causality shape. -/
@[stratum U]
theorem SC.provides_fenceSC (b : PTXVocab.SCOrderOpt) : Provides (SC P O fp) (.fenceSC b) :=
  ⟨fun X (h : X.1.SCConsistent) cs => h.fenceSCClause fp cs b⟩

/-- **`SC`'s meaning of `ordAcyclic` is sound**, for every program, observations and fence proxy
reading: it is `Contract.OrdAcyclic` at every location. -/
@[stratum U]
theorem SC.lawSound : LawSound (SC P O fp) :=
  ⟨fun _ h _ a => h a⟩

/-- **D1's laws of `SC`**, for every program, observations, fence proxy reading and set of
endpoint rules. -/
@[stratum U]
theorem SC.d1Laws (E : Set PTXVocab.EndpointRule) : D1Laws (SC P O fp) E :=
  ⟨SC.provides_noReadFuture, SC.provides_noReadStale, SC.provides_coOrd, SC.provides_ordAcyclic,
    fun ep _ => SC.provides_chain ep, SC.provides_coTotalStrong, SC.lawSound⟩

attribute [instance] SC.provides_noReadFuture SC.provides_noReadStale SC.provides_coOrd
  SC.provides_ordAcyclic SC.provides_chain SC.provides_barPhase SC.provides_rmwAtomic
  SC.provides_coTotalStrong SC.provides_ntaSem SC.provides_fenceSC SC.lawSound

end GPUCore
