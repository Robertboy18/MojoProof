module

public import GPUCore.Par
public import GPUCore.Frag

/-!
# PTX95, the HSA model and SC as instances of the parallel machine

GPUCore/Par.lean's machine at the candidates every memory contract is stated over (`PTX.Cand`):

* `candArch` and `candGraph X s`: a candidate as an execution graph, its workers the threads
  (GPU, cluster, CTA, thread), its spaces the memory kinds, its locations the bytes, its
  synchronization edges the relation `s` (the instance's choice), its dependencies the candidate's
  syntactic and semantic ones, its waiting the barrier waits (`Cand.BarNeeds`), and no copy;
* `candGraph_hb`: the graph's happens-before is the closure of program order and `s`
  (`valueLaws_candGraph_hb`: `Frag.ValueLaws` at the one is `Frag.ValueLaws` at the other);
* `laws_of_valueLaws`: the machine's laws (`Par.ExecGraph.Laws`) from `Frag.ValueLaws` at that
  closure; `candGraph_copyWf`: copy completion is well formed (no event is a copy);
  `raceFree_of`: race freedom from the ordering of `Cand.Conflict`;
  `ExecGraph.exists_seq` and `ExecGraph.exists_sched`: a finite race-free graph with the laws has a
  sequential order when happens-before has no cycle, and a schedule when it completes
  (`Par.ExecGraph.Completes`; `Frag.exists_linear`);
* `interleaving_of_sched`: a schedule of a candidate's graph numbers the candidate as an
  interleaving (`Frag.IsInterleaving`); `rf_iff_of_seq`: in a sequential order, reads-from is the
  last write before the read;
* `run_values_par`: the machine's value theorem (`Par.ExecGraph.par_value`) at the graph of a
  run's candidate, the machine's sequential value read as the interleaving's (`Frag.seqVal_scByte`);
* the value theorems at runs, in two families. With no completion premise, the
  statements of ce837a82, each a numbering along the instance's happens-before with
  `Frag.RunValues`: `run_par` (any synchronization edges), `ptx95_par_value`, `amd_par_value` and
  `sc_par_value`. With the completion premise, an interleaving whose numbering keeps that
  happens-before too: `cand_par` (candidates; it keeps the dependencies and the barrier waits as
  well), `run_il` (runs) and `amd_il` (the HSA model), round 183's `run_par` and `amd_par_value`
  under new names; `completes_of` and `not_completes_of`: completion from, and its failure at, a
  cycle of the instance's happens-before and the barrier waits;
* PTX95, synchronization edges `Cand.SW` (happens-before is base causality order, `Cand.Base`):
  `ptx95_seq` (candidates), `ptx95_acyclic` and `ptx95_base_irrefl` (no cycle of base causality
  order with the barrier waits, nor of its own, in a terminating candidate with no `fence.sc`),
  `ptx95_par_value` and `Frag.ptx95_value_of_weak` (runs, corollaries of `run_par` and `run_il`);
  `cands_base_irrefl` (B365: base causality order irreflexive at every candidate with
  `Frag.Cands`' labels and program order of a program that is paired, stores only weakly, has no
  `fence.sc` and whose threads take the same barrier operations, `Frag.Litmus.SameBars`);
* the HSA model, synchronization edges `Cand.HsaSSO` and `Cand.HsaBarSync` (happens-before is
  `Cand.HsaHB`): `amd_seq` (candidates), `amd_par_value` (runs, no completion premise), `amd_il`
  (runs, with it) and `Frag.amd_value_bar` (`amd_il` at a terminating candidate);
* SC, synchronization edges communication order, `Cand.BarSW` and the Fence-SC order
  (happens-before is SC order, `Cand.SCStep`'s closure): `sc_valueLaws`, `sc_raceFree` (every
  SC-consistent candidate is race free), `sc_seq`, with no race premise, and `sc_par_value`;
* atomicity of racing read-modify-writes (`Par.ExecGraph.RmwAtomic`, coherence as the order):
  `ptx95_rmwAtomic` (from R-RMW-SERIAL, at the scope of PTX's serial pairs) and `amd_rmwAtomic`
  (per byte, at every scope, from coherence totality and R-AMD-CO-LOC; not the contract law
  `rmwAtomic`).

* the value theorem over any contract with the laws (R184-M2): `closure_eq_of_valueLaws`
  (an order with `Frag.ValueLaws` is its closure with program order), so `Frag.value_of_laws` is
  `cand_par` (a schedule, `ExecGraph.exists_sched`, with no value step) and
  `Frag.run_value_of_laws` is `run_il` (whose value step is `ExecGraph.par_value`, through
  `run_values_par`) at the synchronization edges `hb` itself; the latter's corollaries
  `Frag.ptx95_value`, `Frag.ptx95_value_of_terminates`, `Frag.ptx95_value_of_noFenceSC`,
  `Frag.amd_value`, `Frag.amd_value_of_noRace` and `Frag.amd_value_of_weak`.

Which run value theorems go through the machine's value theorem `Par.ExecGraph.par_value`
(shifts 185 and 186): `run_par` and `run_il` (through `run_values_par`), and so all
their corollaries: `ptx95_par_value`, `amd_par_value`, `sc_par_value`, `amd_il`,
`Frag.ptx95_value_of_weak`, `Frag.amd_value_bar`, `Frag.run_value_of_laws` and its six PTX95 and
HSA corollaries above. The candidate theorem `Frag.value_of_laws` goes through the machine's
schedule (`cand_par`, `ExecGraph.exists_sched`). One run value theorem does not:
GPUCore/Frag.lean's `Frag.ptx95_value_weak`, whose witness is a weak interleaving
(`Frag.IsWeakInterleaving`, from `Frag.weak_value_of_laws`'s linear extension) and whose value step
is `Frag.run_values`, the machine's value case analysis (`Par.ExecGraph.seq_value`) at the run.

The theorems in the namespace `GPUCore.Frag` here (`Frag.ptx95_value_of_weak` and
`Frag.amd_value_bar` since round 183; `Frag.value_of_laws`, `Frag.run_value_of_laws` and its six
corollaries, moved from GPUCore/Frag.lean in round 186; since round 188 the definitions
`Frag.Instr.isBar`, `Frag.Instr.weakSt`, `Frag.Litmus.WeakStores` and `Frag.Litmus.SameBars`
and the lemmas `Frag.filter_take_le`, `Frag.arrivePhase_bars`, `Frag.paired_wait` and
`Frag.posLabel_instr` of `cands_base_irrefl`) are declared in this module, not in
GPUCore/Frag.lean: every caller of them, and of the moved run theorems in particular, imports
GPUCore.ParInst (`import GPUCore.ParInst`; importing GPUCore.Frag alone does not declare them).

Design note (the plan order puts TorchLean's block runs next; the plan of shift
177 is campaign/attic/s177-lane-a-runblock/README.md; BUGS.md B301, B302). The target is a theorem
that the global stores of a run of a TorchLean block program (TorchLean.Kernel.Block.Program,
TorchLean/CUDA/Kernel/Block.lean) are those of Program.runBlock. At this machine it does not go
through `Frag`, which has no arithmetic and only byte values (B301), but through an execution
graph of the program built directly. Round 186 built it for programs without asynchronous copies:
GPUCore/Rounds.lean's `Par.Rounds` (workers, per round the writes, a barrier, the reads and a
second barrier), whose graph with its barriers is ordered in rounds, completes, and meets the
round value theorem at every reads-from with the laws (`Par.Rounds.value`, from the round
program's `DisjointWrites`), with the negative control `Par.Rounds.laws_unsynced`; each contract
is a corollary through its synchronization edges in GPUCore/RoundsInst.lean
(`Par.Rounds.ptx95_round_value`, `Par.Rounds.amd_round_value` with fenced barriers,
`Cand.HsaBarSync`, as GPUCoreTest/FragAMD.lean's `fstagedP`, and `Par.Rounds.sc_round_value`).
Their premise that the candidate embeds the round program (`Par.Rounds.CandEmbeds`, a map whose
fibers are the bytes of one access since round 187) is met at concrete candidates of a fragment
program in GPUCoreTest/RoundsFrag.lean: for one round program of four-byte stores and loads
(two workers, one round and two rounds), a candidate of `Frag.Cands` of its fragment program
(barrier labels of size 0, exits included) embeds it with the barrier premise, at SC and PTX95
(`Cand.BarSW`) and, with the barriers fenced as in `fstagedP`, at the HSA model
(`Cand.HsaBarSync`); without the barriers a candidate that every contract allows has a stale read.
Open: that every candidate of the fragment program of every round program embeds it (B301's
`Rounds.embed_of_run`), an asynchronous copy in a round (published by a covering wait,
`Par.ExecGraph.CopyWf`), and the values: an induction over the rounds (TorchLean's
Program.rounds_ok and Program.runBlock_ok, with Interleaving.apply and apply_get) at
`Par.Rounds.value`. A GPUCore module that imports TorchLean is outside Release.lean's import cone,
which GPUCore's import rule forbids (B302), so the mapping is to live outside GPUCore.
-/

@[expose] public section

namespace GPUCore.Par

open PTX GPUCore.Frag

/-- The machine of PTX candidates: workers are (GPU, cluster, CTA, thread), spaces memory kinds,
locations bytes. -/
def candArch : Arch where
  Worker := ℕ × ℕ × ℕ × ℕ
  Space := MemKind
  Loc := ℕ

/-- The machine operation of a candidate's event kind: an arrive signals, a barrier wait waits. -/
def kindOp : Kind → Op
  | .read => .load
  | .write => .store
  | .rmw => .rmw
  | .fence => .fence
  | .barArrive => .signal
  | .barWait => .wait
  | .exit => .exit

/-- No event kind of a candidate is an asynchronous copy (for every kind). -/
theorem kindOp_ne_copy (k : Kind) : kindOp k ≠ .copy := by cases k <;> decide

/-- **The graph of the candidate `X` with the synchronization edges `s`**: an event reads (writes)
the byte `ℓ` when it is a read (write) or a read-modify-write that accesses `ℓ`; reads-from and
program order are `X`'s; the dependencies are `X`'s syntactic and semantic ones; a barrier wait
waits for the events it needs (`Cand.BarNeeds`: its arrives and holds); no event is a copy, so no
wait covers one. An event's space is its label's memory kind; at an access of GPUCore/Frag.lean's
fragment that is its first byte's, the kind of every byte it accesses when the program's accesses
are of one kind (`Frag.Litmus.OneKind`, `Frag.posLabel_mem`). -/
def candGraph (X : Cand) (s : X.E → X.E → Prop) : ExecGraph candArch where
  E := X.E
  worker e := ((X.lab e).gpu, (X.lab e).cluster, (X.lab e).cta, (X.lab e).thread)
  op e := kindOp (X.lab e).kind
  space e := (X.lab e).mem
  rd e ℓ := (X.lab e).IsRead ∧ (X.lab e).Byte ℓ
  wr e ℓ := (X.lab e).IsWrite ∧ (X.lab e).Byte ℓ
  rf := X.rf
  po := X.po
  sync := s
  dep a b := X.dep a b ∨ X.sdep a b
  waitsFor := X.BarNeeds
  cover _ _ := False

/-- **The happens-before of a candidate's graph is the closure of program order and `s`** (for
every candidate and synchronization edges): no event is a copy (`kindOp_ne_copy`), and no wait
covers one. -/
@[stratum U]
theorem candGraph_hb {X : Cand} {s : X.E → X.E → Prop} {a b : X.E} :
    (candGraph X s).Hb a b ↔ Relation.TransGen (fun a b => X.po a b ∨ s a b) a b :=
  ⟨fun h => Relation.TransGen.mono (r := (candGraph X s).HbStep) (p := fun a b => X.po a b ∨ s a b)
      (fun _ _ h => h.elim (fun h => .inl h.1) fun h => h.elim .inr False.elim) _ _ h,
    fun h => Relation.TransGen.mono (r := fun a b => X.po a b ∨ s a b) (p := (candGraph X s).HbStep)
      (fun _ _ h => h.elim (fun h => .inl ⟨h, kindOp_ne_copy _⟩) fun h => .inr (.inl h)) _ _ h⟩

/-- **The value laws at the graph's happens-before are the value laws at the closure of program
order and `s`** (for every candidate and synchronization edges): the two orders are one
(`candGraph_hb`). -/
@[stratum U]
theorem valueLaws_candGraph_hb {X : Cand} {s : X.E → X.E → Prop} :
    ValueLaws X (candGraph X s).Hb ↔
      ValueLaws X (Relation.TransGen fun a b => X.po a b ∨ s a b) := by
  rw [show (candGraph X s).Hb = Relation.TransGen (fun a b => X.po a b ∨ s a b) from
    funext fun _ => funext fun _ => propext candGraph_hb]

/-- **The machine's laws from the value laws** (for every candidate and synchronization edges `s`):
a well-formed candidate whose reads-from joins distinct events, with `Frag.ValueLaws` at the closure
of program order and `s`, has the laws (`ExecGraph.Laws`). The publishing law is `noReadStale`,
with `coOrd` for a read from a write before the published one. Copy completion, no law since
audit 184 H1, is `candGraph_copyWf`. -/
@[stratum U]
theorem laws_of_valueLaws {X : Cand} {s : X.E → X.E → Prop}
    (hL : ValueLaws X (Relation.TransGen fun a b => X.po a b ∨ s a b))
    (hwf : X.WellFormed) (hrfne : ∀ w r ℓ, X.rf w r ℓ → w ≠ r) : (candGraph X s).Laws := by
  refine ⟨fun w r ℓ h => ?_, fun w r ℓ h hw hr => ⟨?_, fun w₀ h₀ h₁ => ?_⟩,
    fun w r ℓ h h' => hL.noReadFuture r w ℓ (candGraph_hb.1 h') h⟩
  · obtain ⟨h1, h2, h3, h4⟩ := hwf.1 w r ℓ h
    exact ⟨⟨h1, h3⟩, ⟨h2, h4⟩, hrfne w r ℓ h⟩
  · by_contra hn
    exact hL.noReadStale w r ℓ (candGraph_hb.1 h)
      ⟨hw.1, hw.2, .inr ⟨hr.1, hr.2, fun w₀ h₀ => hn ⟨w₀, h₀⟩⟩⟩
  · obtain ⟨h1, -, h3, -⟩ := hwf.1 w₀ r ℓ h₀
    exact hL.noReadStale w r ℓ (candGraph_hb.1 h)
      ⟨hw.1, hw.2, .inl ⟨w₀, h₀, hL.coOrd w₀ w h1 hw.1 ⟨ℓ, h3, hw.2⟩ (candGraph_hb.1 h₁)⟩⟩

/-- **Copy completion is well formed at a candidate's graph** (for every candidate and
synchronization edges): no event is a copy (`kindOp_ne_copy`) and nothing covers one
(`ExecGraph.CopyWf`). -/
@[stratum U]
theorem candGraph_copyWf (X : Cand) (s : X.E → X.E → Prop) : (candGraph X s).CopyWf :=
  ⟨fun _ _ h => False.elim h, fun _ _ _ => kindOp_ne_copy _⟩

/-- **Race freedom from ordered conflicts** (for every candidate and synchronization edges): if
every conflicting pair (`Cand.Conflict`) is ordered by the closure of program order and `s`, the
graph is race free; a clash of the graph is a conflict. -/
@[stratum U]
theorem raceFree_of {X : Cand} {s : X.E → X.E → Prop}
    (h : ∀ a b ℓ, X.Conflict a b ℓ → Relation.TransGen (fun a b => X.po a b ∨ s a b) a b ∨
      Relation.TransGen (fun a b => X.po a b ∨ s a b) b a) :
    (candGraph X s).RaceFree := by
  rintro a b ℓ ⟨hne, ha, hb, hw⟩
  exact (h a b ℓ ⟨hne, ha.elim (·.2) (·.2), hb.elim (·.2) (·.2), hw.imp (·.1) (·.1)⟩).imp
    candGraph_hb.2 candGraph_hb.2

/-- **A sequential order exists** (for every machine and finite graph with the laws, no race and
no happens-before cycle): a linear extension of happens-before's steps (`Frag.exists_linear`) is
one (`seq_of_laws`). -/
theorem ExecGraph.exists_seq {A : Arch} {G : ExecGraph A} [Finite G.E] (hL : G.Laws)
    (hR : G.RaceFree) (hac : ∀ a, ¬ G.Hb a a) : ∃ n, ∃ e : G.E ≃ Fin n, G.Seq e := by
  obtain ⟨n, e, he⟩ := exists_linear G.HbStep hac
  exact ⟨n, e, seq_of_laws hL hR e fun _ _ => hb_lt e he⟩

/-- **A schedule exists** (for every machine and finite graph with the laws and no race that
completes, `ExecGraph.Completes`): a linear extension of the execution steps
(`ExecGraph.SchedStep`; `Frag.exists_linear`) is one (`sched_of_laws`). -/
theorem ExecGraph.exists_sched {A : Arch} {G : ExecGraph A} [Finite G.E] (hL : G.Laws)
    (hR : G.RaceFree) (hc : G.Completes) : ∃ n, ∃ e : G.E ≃ Fin n, G.Schedule e := by
  obtain ⟨n, e, he⟩ := exists_linear G.SchedStep hc
  exact ⟨n, e, sched_of_laws hL hR e he⟩

/-- **In a sequential order, reads-from is the last write before the read** (for every well-formed
candidate, synchronization edges `s`, sequential order `e` of `candGraph X s`, and dependencies
`d` and `sd` of the interleaving of `X`'s labels read back through `e`): `w` reads the byte `ℓ`
to `r` exactly when `w` is the interleaving's last write of `ℓ` before `r`
(`PTX.Interleaving.LastWrite`). -/
@[stratum U]
theorem rf_iff_of_seq {X : Cand} {s : X.E → X.E → Prop} (hwf : X.WellFormed) {n : ℕ}
    {e : X.E ≃ Fin n} (hS : (candGraph X s).Seq e) (d sd : Fin n → Fin n → Prop) (w r : X.E)
    (ℓ : ℕ) : X.rf w r ℓ ↔
      (⟨n, fun i => X.lab (e.symm i), d, sd⟩ : Interleaving).LastWrite (e w) (e r) ℓ := by
  let tr : Interleaving := ⟨n, fun i => X.lab (e.symm i), d, sd⟩
  show X.rf w r ℓ ↔ tr.LastWrite (e w) (e r) ℓ
  have hl : ∀ a, tr.lab (e a) = X.lab a := fun a => congrArg X.lab (e.symm_apply_apply a)
  have hw : ∀ w ℓ, (candGraph X s).wr w ℓ ↔ (tr.lab (e w)).IsWrite ∧ (tr.lab (e w)).Byte ℓ :=
    fun w ℓ => by show _ ∧ _ ↔ _; rw [hl w]
  have key := lastWrite_iff_lastBefore (G := candGraph X s) (tr := tr) e hw w r ℓ
  constructor
  · intro hrf
    obtain ⟨-, hr, -, hbr⟩ := hwf.1 w r ℓ hrf
    have h2 : (tr.lab (e r)).IsRead ∧ (tr.lab (e r)).Byte ℓ := by rw [hl r]; exact ⟨hr, hbr⟩
    exact key.2 ⟨(hS.2 w r ℓ ⟨hr, hbr⟩).1 hrf, h2⟩
  · intro h
    obtain ⟨h1, h2⟩ := key.1 h
    have h3 : (X.lab r).IsRead ∧ (X.lab r).Byte ℓ := by rw [← hl r]; exact h2
    exact (hS.2 w r ℓ h3).2 h1

/-- **A schedule of a candidate's graph numbers the candidate as an interleaving** (for every
well-formed candidate, synchronization edges `s` and schedule `e` of `candGraph X s`): the
interleaving of `X`'s labels and dependencies read back through `e` is valid (dependencies and
`Cand.BarSW` go forwards: they are the graph's dependencies and waiting), each hold
(`Cand.BarHold`, waiting too) goes forwards, program order is trace order within a thread
(`Cand.WellFormed`: program order relates the events of one thread, totally), and reads-from is the
last write before the read (`rf_iff_of_seq`). So `Frag.IsInterleaving` holds. -/
@[stratum U]
theorem interleaving_of_sched {X : Cand} {s : X.E → X.E → Prop} (hwf : X.WellFormed) {n : ℕ}
    {e : X.E ≃ Fin n} (hS : (candGraph X s).Schedule e) :
    IsInterleaving X ⟨n, fun i => X.lab (e.symm i), fun i j => X.dep (e.symm i) (e.symm j),
      fun i j => X.sdep (e.symm i) (e.symm j)⟩ e := by
  let tr : Interleaving := ⟨n, fun i => X.lab (e.symm i), fun i j => X.dep (e.symm i) (e.symm j),
    fun i j => X.sdep (e.symm i) (e.symm j)⟩
  have hl : ∀ a, tr.lab (e a) = X.lab a := fun a => congrArg X.lab (e.symm_apply_apply a)
  have back : ∀ {i j : Fin n}, e (e.symm i) < e (e.symm j) → i < j := fun h => by
    rwa [e.apply_symm_apply, e.apply_symm_apply] at h
  have hpoLt : ∀ a b, X.po a b → e a < e b := fun a b h => hS.2 a b (.inl h)
  have hvalid : tr.Valid :=
    ⟨fun i j h => back (hS.2 (e.symm i) (e.symm j) (.inr (.inr (.inr (.inl (.inl h)))))),
      fun i j h => back (hS.2 (e.symm i) (e.symm j) (.inr (.inr (.inr (.inl (.inr h)))))),
      fun i j h => back (hS.2 (e.symm i) (e.symm j) (.inr (.inr (.inr (.inr (.inl h))))))⟩
  have hhold : ∀ i j : Fin tr.n, tr.toCand.BarHold i j → i < j := fun i j h => by
    obtain ⟨a, rfl⟩ := e.surjective i
    obtain ⟨b, rfl⟩ := e.surjective j
    exact hS.2 a b (.inr (.inr (.inr (.inr (.inr (barHold_of_equiv (Y := tr.toCand) e hl h))))))
  have hpo : ∀ a b, X.po a b ↔ tr.toCand.po (e a) (e b) := by
    intro a b
    constructor
    · intro h
      refine ⟨hpoLt a b h, ?_⟩
      show (X.lab (e.symm (e a))).SameThread (X.lab (e.symm (e b)))
      rw [e.symm_apply_apply, e.symm_apply_apply]; exact hwf.2.2.2.2.1 a b h
    · rintro ⟨hab, hs⟩
      have hs' : (X.lab (e.symm (e a))).SameThread (X.lab (e.symm (e b))) := hs
      rw [e.symm_apply_apply, e.symm_apply_apply] at hs'
      rcases hwf.2.2.2.2.2.2.2.2 a b hs' with rfl | h | h
      · exact absurd hab (lt_irrefl _)
      · exact h
      · exact absurd hab (lt_asymm (hpoLt b a h))
  have hdepI : ∀ a b, X.dep a b ↔ tr.dep (e a) (e b) := by
    intro a b
    show _ ↔ X.dep (e.symm (e a)) (e.symm (e b))
    rw [e.symm_apply_apply, e.symm_apply_apply]
  have hsdepI : ∀ a b, X.sdep a b ↔ tr.sdep (e a) (e b) := by
    intro a b
    show _ ↔ X.sdep (e.symm (e a)) (e.symm (e b))
    rw [e.symm_apply_apply, e.symm_apply_apply]
  exact ⟨hvalid, hhold, hl, hpo, hdepI, hsdepI,
    rf_iff_of_seq hwf hS.1 (fun i j => X.dep (e.symm i) (e.symm j)) fun i j =>
      X.sdep (e.symm i) (e.symm j)⟩

/-- **The machine's value theorem at a candidate** (for every finite candidate and synchronization
edges `s`): a well-formed candidate whose reads-from joins distinct events, with `Frag.ValueLaws`
at the closure of program order and `s`, whose graph completes (`Par.ExecGraph.Completes`), and
whose conflicting accesses are ordered by that closure, is numbered by an interleaving
(`Frag.IsInterleaving`) along which that closure, the dependencies (syntactic and semantic) and the
barrier waits (`Cand.BarNeeds`: each wait after its arrives and holds) go forwards: a schedule (`ExecGraph.exists_sched`), read as one (`interleaving_of_sched`). Round 183's
statement is its first conjunct. -/
@[stratum U]
theorem cand_par {X : Cand} [Finite X.E] {s : X.E → X.E → Prop}
    (hL : ValueLaws X (Relation.TransGen fun a b => X.po a b ∨ s a b)) (hwf : X.WellFormed)
    (hrfne : ∀ w r ℓ, X.rf w r ℓ → w ≠ r) (hc : (candGraph X s).Completes)
    (hrace : ∀ a b ℓ, X.Conflict a b ℓ → Relation.TransGen (fun a b => X.po a b ∨ s a b) a b ∨
      Relation.TransGen (fun a b => X.po a b ∨ s a b) b a) :
    ∃ (tr : Interleaving) (e : X.E ≃ Fin tr.n), IsInterleaving X tr e ∧
      (∀ a b, Relation.TransGen (fun a b => X.po a b ∨ s a b) a b → e a < e b) ∧
      (∀ a b, X.dep a b ∨ X.sdep a b → e a < e b) ∧ ∀ a b, X.BarNeeds a b → e a < e b := by
  have : Finite (candGraph X s).E := ‹Finite X.E›
  obtain ⟨n, e, hS⟩ :=
    ExecGraph.exists_sched (laws_of_valueLaws hL hwf hrfne) (raceFree_of hrace) hc
  exact ⟨⟨n, fun i => X.lab (e.symm i), fun i j => X.dep (e.symm i) (e.symm j),
    fun i j => X.sdep (e.symm i) (e.symm j)⟩, e, interleaving_of_sched hwf hS,
    fun a b h => hS.1.1 a b (candGraph_hb.2 h), fun a b h => hS.2 a b (.inr (.inr (.inr (.inl h)))),
    fun a b h => hS.2 a b (.inr (.inr (.inr (.inr h))))⟩

/-- A run's event that reads the byte `ℓ` reads it in the graph of the run's candidate (for every
run, Fence-SC order and synchronization edges): its label is a read of `ℓ` (`Frag.reads_label`;
an access step accesses one location set, `Frag.run_access_one`). -/
@[stratum U]
theorem run_rd {P : Litmus} {L : Launch} (R : Run P L) (sc s : R.1.E → R.1.E → Prop)
    {x : R.1.E} {ℓ : ℕ} (h : (R.1.ev x).Reads ℓ) : (candGraph (R.cand sc) s).rd x ℓ := by
  obtain ⟨a, q, y, hev, -⟩ := R.2.2.1 x
  rw [hev] at h
  show (evLabel P (R.1.ev x)).IsRead ∧ (evLabel P (R.1.ev x)).Byte ℓ
  rw [hev]
  exact reads_label (fun as h' => by subst h'; exact run_access_one R hev) h

/-- **The machine's value theorem at a run** (for every program, launch, run, Fence-SC order,
synchronization edges `s`, interleaving `tr` with the candidate's labels and numbering `e`): when
the graph of the run's candidate has the laws (`Par.ExecGraph.Laws`) and no race, and `e` keeps its
happens-before, each read returns the bytes `tr` gives it (`Frag.RunValues`):
`Par.ExecGraph.par_value` at that graph, a read's value its reply byte, a write's its written byte
(`Frag.reply_rf`, `Frag.reply_init`), and the machine's sequential value `tr`'s
(`Frag.seqVal_scByte`). Audit 184 M2: the run value theorems below go through it. -/
@[stratum U]
theorem run_values_par {P : Litmus} {L : Launch} (R : Run P L) (sc s : R.1.E → R.1.E → Prop)
    {tr : Interleaving} (e : R.1.E ≃ Fin tr.n) (hl : ∀ a, tr.lab (e a) = (R.cand sc).lab a)
    (hL : (candGraph (R.cand sc) s).Laws) (hR : (candGraph (R.cand sc) s).RaceFree)
    (he : ∀ a b, (candGraph (R.cand sc) s).Hb a b → e a < e b) : RunValues R tr e := by
  classical
  have hw : ∀ w ℓ, (candGraph (R.cand sc) s).wr w ℓ ↔
      (tr.lab (e w)).IsWrite ∧ (tr.lab (e w)).Byte ℓ :=
    fun w ℓ => by show _ ∧ _ ↔ _; rw [hl w]
  have hv := ExecGraph.par_value hL hR e he
    (fun r ℓ => if (R.1.ev r).Reads ℓ then replyByte R r ℓ else P.init ℓ) (writeByte R) P.init
    (fun w r ℓ h => by rw [ite_eq_left (R.1.readsFrom.1 w r ℓ h).2.1]; exact reply_rf R h)
    (fun r ℓ _ hn => by split_ifs with h; exacts [reply_init R h hn, rfl])
  intro x ℓ hx
  have hrd := run_rd R sc s hx
  have h1 := hv x ℓ hrd
  rw [ite_eq_left hx] at h1
  have hx' : (tr.lab (e x)).IsRead ∧ (tr.lab (e x)).Byte ℓ := by rw [hl x]; exact hrd
  exact h1.trans (seqVal_scByte (G := candGraph (R.cand sc) s) e hw _ _ hx')

/-- **A run's reads return the bytes of a sequential order** (no completion premise; for every
program, launch, run, Fence-SC order and synchronization edges `s`): with `Frag.ValueLaws` at the
happens-before of `candGraph (R.cand sc) s`, no cycle of it, and every conflicting pair ordered by
it, some numbering `e` of the events, the trace order of an interleaving `tr` with the candidate's
labels, keeps happens-before, and each read returns the bytes `tr` gives it (`RunValues`): a
sequential order of the graph (`ExecGraph.exists_seq`), the machine's value theorem there
(`run_values_par`). The statement of ce837a82, restored by audit 183
H1(b). It does not
show that `e` keeps the dependencies or the barrier holds (`Frag.IsInterleaving`); `run_il` does,
under the completion premise. -/
@[stratum U]
theorem run_par {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    (s : R.1.E → R.1.E → Prop) (hL : ValueLaws (R.cand sc) (candGraph (R.cand sc) s).Hb)
    (hwf : (R.cand sc).WellFormed) (hac : ∀ a, ¬ (candGraph (R.cand sc) s).Hb a a)
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      (candGraph (R.cand sc) s).Hb a b ∨ (candGraph (R.cand sc) s).Hb b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), (∀ a, tr.lab (e a) = (R.cand sc).lab a) ∧
      (∀ a b, (candGraph (R.cand sc) s).Hb a b → e a < e b) ∧ RunValues R tr e := by
  have : Finite (candGraph (R.cand sc) s).E := R.2.1
  have hLaws := laws_of_valueLaws (valueLaws_candGraph_hb.1 hL) hwf
    fun w r ℓ h => (R.1.readsFrom.1 w r ℓ h).2.2.1
  have hR := raceFree_of fun a b ℓ h => (hrace a b ℓ h).imp candGraph_hb.1 candGraph_hb.1
  obtain ⟨n, e, hS⟩ := ExecGraph.exists_seq hLaws hR hac
  let tr : Interleaving := ⟨n, fun i => (R.cand sc).lab (e.symm i), fun _ _ => False,
    fun _ _ => False⟩
  have hl : ∀ a, tr.lab (e a) = (R.cand sc).lab a :=
    fun a => congrArg (R.cand sc).lab (e.symm_apply_apply a)
  exact ⟨tr, e, hl, hS.1, run_values_par R sc s (tr := tr) e hl hLaws hR hS.1⟩

/-- **The machine's value theorem at a run, as an interleaving** (with the completion premise; for
every program, launch, run, Fence-SC order and synchronization edges `s`): with `Frag.ValueLaws`
at the closure of program order and `s`, the graph of the run's candidate completing
(`Par.ExecGraph.Completes`), and every conflicting pair ordered by that closure, the candidate is
numbered by an interleaving (`Frag.IsInterleaving`) whose numbering keeps that closure, and each
read returns the bytes the interleaving gives it (`Frag.RunValues`): `cand_par`, and the
machine's value theorem at the run's graph (`run_values_par`). Round 183's `run_par`
(81874a8b), renamed by audit 183 H1(b), with the order conjunct added. -/
@[stratum U]
theorem run_il {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    (s : R.1.E → R.1.E → Prop)
    (hL : ValueLaws (R.cand sc) (Relation.TransGen fun a b => (R.cand sc).po a b ∨ s a b))
    (hwf : (R.cand sc).WellFormed) (hc : (candGraph (R.cand sc) s).Completes)
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      Relation.TransGen (fun a b => (R.cand sc).po a b ∨ s a b) a b ∨
        Relation.TransGen (fun a b => (R.cand sc).po a b ∨ s a b) b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      (∀ a b, Relation.TransGen (fun a b => (R.cand sc).po a b ∨ s a b) a b → e a < e b) ∧
      RunValues R tr e := by
  have : Finite (R.cand sc).E := R.2.1
  have hrfne : ∀ w r ℓ, (R.cand sc).rf w r ℓ → w ≠ r :=
    fun w r ℓ h => (R.1.readsFrom.1 w r ℓ h).2.2.1
  obtain ⟨tr, e, h, ho, -⟩ := cand_par hL hwf hrfne hc hrace
  exact ⟨tr, e, h, ho, run_values_par R sc s e h.2.2.1 (laws_of_valueLaws hL hwf hrfne)
    (raceFree_of hrace) fun a b hab => ho a b (candGraph_hb.1 hab)⟩

/-- **Completion from a cycle-free order with the barrier waits** (for every candidate,
synchronization edges `s` and order `hb` that contains program order and `s`): when the
dependencies lie in program order and no cycle of `hb` and the barrier waits (`Cand.BarNeeds`)
exists, the graph completes. -/
@[stratum U]
theorem completes_of {X : Cand} {s hb : X.E → X.E → Prop} (hpo : ∀ a b, X.po a b → hb a b)
    (hs : ∀ a b, s a b → hb a b) (hdep : ∀ a b, X.dep a b ∨ X.sdep a b → X.po a b)
    (hc : ∀ a, ¬ Relation.TransGen (fun a b => hb a b ∨ X.BarNeeds a b) a a) :
    (candGraph X s).Completes :=
  fun a h => hc a (Relation.TransGen.mono (r := (candGraph X s).SchedStep)
    (p := fun a b => hb a b ∨ X.BarNeeds a b) (fun _ _ h => by
    rcases h with h | h | h | h | h
    · exact .inl (hpo _ _ h)
    · exact .inl (hs _ _ h)
    · exact h.elim
    · exact .inl (hpo _ _ (hdep _ _ h))
    · exact .inr h) a a h)

/-- **No completion at a cycle of happens-before and the barrier waits** (for every candidate,
synchronization edges `s` and event `a`): a cycle through `a` of the closure of program order and
`s` and of `Cand.BarNeeds` is one of the graph's execution steps (`Par.ExecGraph.SchedStep`). -/
@[stratum U]
theorem not_completes_of {X : Cand} {s : X.E → X.E → Prop} {a : X.E}
    (h : Relation.TransGen (fun a b => Relation.TransGen (fun a b => X.po a b ∨ s a b) a b ∨
      X.BarNeeds a b) a a) : ¬ (candGraph X s).Completes :=
  fun hc => hc a (Relation.TransGen.closed
    (r := fun a b => Relation.TransGen (fun a b => X.po a b ∨ s a b) a b ∨ X.BarNeeds a b)
    (p := (candGraph X s).SchedStep)
    (fun _ _ h => h.elim (fun h => Relation.TransGen.mono (r := fun a b => X.po a b ∨ s a b)
      (p := (candGraph X s).SchedStep) (fun _ _ h => h.elim (fun h => .inl h)
        fun h => .inr (.inl h)) _ _ h) fun h => .single (.inr (.inr (.inr (.inr h))))) a a h)

/-! ## PTX95: synchronization edges `Cand.SW`, happens-before base causality order -/

/-- **PTX95 candidates are sequential when conflicts are base-ordered** (for every finite
candidate and option at which PTX95 allows it, of one view and the generic proxy, with base
causality order irreflexive and reads-from joining distinct events): the laws are `ptx95_laws`'. -/
@[stratum U]
theorem ptx95_seq {X : Cand} [Finite X.E] {o : PTXOptions} (hA : X.Allowed o)
    (hv : ∀ a b, (X.lab a).view = (X.lab b).view) (hg : ∀ a, (X.lab a).Generic)
    (hrfne : ∀ w r ℓ, X.rf w r ℓ → w ≠ r) (hirr : ∀ a, ¬ X.Base o.fenceProxy a a)
    (hrace : ∀ a b ℓ, X.Conflict a b ℓ → X.Base o.fenceProxy a b ∨ X.Base o.fenceProxy b a) :
    ∃ n, ∃ e : X.E ≃ Fin n, (candGraph X (X.SW o.fenceProxy)).Seq e :=
  have : Finite (candGraph X (X.SW o.fenceProxy)).E := ‹Finite X.E›
  ExecGraph.exists_seq (laws_of_valueLaws (ptx95_laws hA hv hg) hA.1 hrfne) (raceFree_of hrace)
    fun a h => hirr a (candGraph_hb.1 h)

/-- **Base causality order has no cycle with the barrier waits** (for every program, launch, run,
Fence-SC order and option): in a terminating candidate of a run that PTX95 allows, with no
`fence.sc`, no cycle of base causality order and `Cand.BarNeeds` (`base_barNeeds_acyclic`, the
Fence-SC order being empty). -/
@[stratum U]
theorem ptx95_acyclic {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    {o : PTXOptions} (hA : (R.cand sc).Allowed o) (hT : Frag.Terminates (R.cand sc))
    (hnf : ∀ a, ¬ ((R.cand sc).lab a).IsFenceSC) : ∀ a, ¬ Relation.TransGen
      (fun a b => (R.cand sc).Base o.fenceProxy a b ∨ (R.cand sc).BarNeeds a b) a a :=
  base_barNeeds_acyclic hA.1 fun a h =>
    (Replay.forall_reached_iff.1 hT).2 a (Relation.TransGen.mono
      (r := fun a b => (R.cand sc).PreservedRfBar a b ∨ (R.cand sc).sc a b)
      (p := (R.cand sc).PreservedRfBar)
      (fun x y h => h.resolve_right fun hs => hnf x (hA.1.2.2.2.1 x y hs).1) a a h)

/-- Base causality order of a terminating candidate of a run that PTX95 allows, with no
`fence.sc`, is irreflexive (for every program, launch, run, Fence-SC order and option): it has no
cycle with the barrier waits (`ptx95_acyclic`). The statement of ce837a82, public
again by audit 183 H1(b). -/
@[stratum U]
theorem ptx95_base_irrefl {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    {o : PTXOptions} (hA : (R.cand sc).Allowed o) (hT : Frag.Terminates (R.cand sc))
    (hnf : ∀ a, ¬ ((R.cand sc).lab a).IsFenceSC) : ∀ a, ¬ (R.cand sc).Base o.fenceProxy a a :=
  fun a ha => ptx95_acyclic R sc hA hT hnf a (.single (.inl ha))

/-- **PTX95's value theorem at the machine** (`Frag.ptx95_value_of_weak`'s premises; for every
program, launch, run, Fence-SC order and option): some numbering of the events, the trace order of
an interleaving with the candidate's labels, keeps base causality order, and each read returns the
bytes the interleaving gives it (`RunValues`): `run_par` at the synchronization edges `Cand.SW`,
the laws `ptx95_laws`, the ordering `base_of_weak`. The statement of ce837a82, restored
by audit 183 H1(b); `Frag.ptx95_value_of_weak` concludes `Frag.IsInterleaving` in its place. -/
@[stratum U]
theorem ptx95_par_value {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    {o : PTXOptions} (hA : (R.cand sc).Allowed o) (hT : Frag.Terminates (R.cand sc))
    (hnf : ∀ a, ¬ ((R.cand sc).lab a).IsFenceSC)
    (hr : ¬ (R.cand sc).DataRace o.fenceProxy o.causality)
    (hw : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      ¬ ((R.cand sc).lab a).Strong ∨ ¬ ((R.cand sc).lab b).Strong)
    (hco : o.causality = .rfCoFr → ∀ w w', (R.cand sc).co w w' →
      Relation.TransGen (fun x y => (R.cand sc).co x y ∧
        ((R.cand sc).lab x).Overlap ((R.cand sc).lab y)) w w') :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), (∀ a, tr.lab (e a) = (R.cand sc).lab a) ∧
      (∀ a b, (R.cand sc).Base o.fenceProxy a b → e a < e b) ∧ RunValues R tr e := by
  have : Finite (R.cand sc).E := R.2.1
  have hv : ∀ a b, ((R.cand sc).lab a).view = ((R.cand sc).lab b).view := fun _ _ =>
    (evLabel_view P _).trans (evLabel_view P _).symm
  have hg : ∀ a, ((R.cand sc).lab a).Generic := fun _ => evLabel_generic P _
  have hb := ptx95_base_irrefl R sc hA hT hnf
  obtain ⟨tr, e, hl, ho, hrv⟩ := run_par R sc ((R.cand sc).SW o.fenceProxy)
    (valueLaws_candGraph_hb.2 (ptx95_laws hA hv hg)) hA.1 (fun a h => hb a (candGraph_hb.1 h))
    fun _ _ _ h => (base_of_weak hA hv hg hb hr hw hco h).imp candGraph_hb.2 candGraph_hb.2
  exact ⟨tr, e, hl, fun a b h => ho a b (candGraph_hb.2 h), hrv⟩

/-- **PTX95's value theorem when each conflicting pair has a weak access** (R177-M2's positive
class, by analogy with `amd_value_of_weak`; for every program, launch, run, Fence-SC order and
option): a terminating candidate of a run that PTX95 allows, with no `fence.sc`, no data race
(`Cand.DataRace`, PTX ISA 9.5 §8.7.1), a weak access in each conflicting pair, and, under the
causality shape `rfCoFr`, each coherence edge a chain of coherence edges between overlapping
writes, is numbered by an interleaving (`IsInterleaving`), and each read returns its sequential
bytes. A corollary of the machine's `Par.run_il` at the synchronization edges `Cand.SW`: the laws
are `ptx95_laws`; the graph completes (`Par.completes_of`) because base causality has no cycle
with the barrier waits (`Par.ptx95_acyclic`, from `Terminates` and no `fence.sc`); the ordering
premise is race freedom by `base_of_weak`. Declared in GPUCore/ParInst.lean: a module that uses it
needs `import GPUCore.ParInst`. `Par.ptx95_par_value` has its premises and concludes the numbering
along base causality order with no interleaving. Without `hw`, race freedom does not give it
(GPUCoreTest/FragValue.lean's `mr_ptx95_raceFree`: morally strong pairs, which §8.7.1 exempts).
`hco` is `base_of_weak`'s restriction, not PTX ISA 9.5 §8.9.6's: coherence may
relate writes that share no byte. It holds when coherence relates only overlapping writes (a chain
of one link), as at GPUCoreTest/FragCo.lean's `tw_value` (two threads, two writes of one byte),
and at its `h1_co_value`, whose coherence relates two writes that share no byte. Whether this
theorem needs `hco` is not settled here; `base_of_weak`, its route, does. -/
@[stratum U]
theorem _root_.GPUCore.Frag.ptx95_value_of_weak {P : Litmus} {L : Launch} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop)
    {o : PTXOptions} (hA : (R.cand sc).Allowed o) (hT : Frag.Terminates (R.cand sc))
    (hnf : ∀ a, ¬ ((R.cand sc).lab a).IsFenceSC)
    (hr : ¬ (R.cand sc).DataRace o.fenceProxy o.causality)
    (hw : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      ¬ ((R.cand sc).lab a).Strong ∨ ¬ ((R.cand sc).lab b).Strong)
    (hco : o.causality = .rfCoFr → ∀ w w', (R.cand sc).co w w' →
      Relation.TransGen (fun x y => (R.cand sc).co x y ∧
        ((R.cand sc).lab x).Overlap ((R.cand sc).lab y)) w w') :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e := by
  have : Finite (R.cand sc).E := R.2.1
  have hv : ∀ a b, ((R.cand sc).lab a).view = ((R.cand sc).lab b).view := fun _ _ =>
    (evLabel_view P _).trans (evLabel_view P _).symm
  have hg : ∀ a, ((R.cand sc).lab a).Generic := fun _ => evLabel_generic P _
  obtain ⟨tr, e, h, -, hrv⟩ := run_il R sc ((R.cand sc).SW o.fenceProxy) (ptx95_laws hA hv hg) hA.1
    (completes_of (hb := (R.cand sc).Base o.fenceProxy) (fun _ _ h => .single (.inl h))
      (fun _ _ h => .single (.inr h))
      (fun _ _ h => h.elim (·.1) (·.1)) (ptx95_acyclic R sc hA hT hnf))
    fun _ _ _ h => base_of_weak hA hv hg (ptx95_base_irrefl R sc hA hT hnf) hr hw hco h
  exact ⟨tr, e, h, hrv⟩

/-! ### Base causality order from the program (B365)

`ptx95_base_irrefl` takes irreflexivity from `Frag.Terminates`, which a candidate of a deadlocked
program fails; GPUCoreTest/RoundsFrag.lean's `dl_base_refl` is a supported program with a
candidate in `Frag.Cands`, allowed by PTX95 at every option, whose base causality order has a
cycle. `cands_base_irrefl` takes it from the program instead: at every candidate with
`Frag.Cands`' labels and program order, of a program whose threads are paired, take the same
barrier operations in the same order, store only weakly and have no `fence.sc`. -/

/-- The instruction is a barrier operation (an arrive or a wait). -/
def _root_.GPUCore.Frag.Instr.isBar : Instr → Bool
  | .arrive _ => true
  | .wait _ => true
  | _ => false

/-- The instruction is not a store, or a weak one. -/
def _root_.GPUCore.Frag.Instr.weakSt : Instr → Bool
  | .st _ _ _ s _ => decide (s = .weak)
  | _ => true

/-- Every store of `P` is weak (`Instr.weakSt`). -/
def _root_.GPUCore.Frag.Litmus.WeakStores (P : Litmus) : Prop :=
  ∀ t ∈ P.threads, ∀ i ∈ t, i.weakSt = true

/-- `Litmus.WeakStores` is decidable. -/
instance (P : Litmus) : Decidable P.WeakStores :=
  inferInstanceAs (Decidable (∀ t ∈ P.threads, ∀ i ∈ t, i.weakSt = true))

/-- The threads of `P` take the same barrier operations in the same order: the arrives and waits
of any two threads, in program order, are one list (`Instr.isBar`). -/
def _root_.GPUCore.Frag.Litmus.SameBars (P : Litmus) : Prop :=
  ∀ t ∈ P.threads, ∀ t' ∈ P.threads, t.filter Instr.isBar = t'.filter Instr.isBar

/-- `Litmus.SameBars` is decidable. -/
instance (P : Litmus) : Decidable P.SameBars :=
  inferInstanceAs (Decidable (∀ t ∈ P.threads, ∀ t' ∈ P.threads,
    t.filter Instr.isBar = t'.filter Instr.isBar))

/-- A count of the elements of a prefix grows with the prefix (every predicate, list and lengths
`a ≤ b`). -/
theorem _root_.GPUCore.Frag.filter_take_le {α : Type} (q : α → Bool) (l : List α) {a b : ℕ}
    (h : a ≤ b) : ((l.take a).filter q).length ≤ ((l.take b).filter q).length := by
  obtain ⟨d, rfl⟩ := Nat.exists_eq_add_of_le h
  simp only [List.take_add, List.filter_append, List.length_append]
  exact Nat.le_add_right _ _

/-- The arrive count at a position is read off the barrier operations alone (every instruction
list, barrier and position): the arrives at `id` among the first `m` barrier operations, `m` the
number of barrier operations before the position. -/
theorem _root_.GPUCore.Frag.arrivePhase_bars (is : List Instr) (id pc : ℕ) :
    arrivePhase is id pc = (((is.filter Instr.isBar).take
      ((is.take pc).filter Instr.isBar).length).filter (· == .arrive id)).length := by
  have hp := List.prefix_iff_eq_take.1 ((List.take_prefix pc is).filter Instr.isBar)
  rw [← hp, List.filter_filter]
  unfold arrivePhase
  congr 1
  exact List.filter_congr fun i _ => by cases i <;> simp [Instr.isBar]

/-- In paired instructions, a wait follows an arrive at its barrier (every instruction list read
from the open barriers `o` with `pairedFrom`, barrier and position): the barrier is open at the
start or its thread arrives at it before the wait. -/
theorem _root_.GPUCore.Frag.paired_wait {is : List Instr} {o : List ℕ}
    (h : pairedFrom is o = true) {b pc : ℕ} (hw : is[pc]? = some (.wait b)) :
    b ∈ o ∨ 0 < arrivePhase is b pc := by
  induction is generalizing o pc with
  | nil => simp at hw
  | cons i is ih =>
    have hle : arrivePhase is b (pc - 1) ≤ arrivePhase (i :: is) b pc := by
      cases pc with
      | zero => simp [arrivePhase]
      | succ pc =>
        simp only [arrivePhase, List.take_succ_cons, List.filter_cons, Nat.add_sub_cancel]
        split <;> simp
    cases pc with
    | zero =>
      simp only [List.getElem?_cons_zero, Option.some.injEq] at hw
      subst hw
      simp only [pairedFrom, Bool.and_eq_true, List.contains_iff_mem] at h
      exact .inl h.1
    | succ pc =>
      simp only [List.getElem?_cons_succ] at hw
      simp only [Nat.add_sub_cancel] at hle
      cases i with
      | arrive b' =>
        simp only [pairedFrom, Bool.and_eq_true, Bool.not_eq_true'] at h
        rcases ih h.2 hw with h' | h'
        · rcases List.mem_cons.1 h' with rfl | h'
          · exact .inr (by simp [arrivePhase])
          · exact .inl h'
        · exact .inr (lt_of_lt_of_le h' hle)
      | wait b' =>
        simp only [pairedFrom, Bool.and_eq_true, List.contains_iff_mem] at h
        rcases ih h.2 hw with h' | h'
        · exact .inl (List.mem_of_mem_erase h')
        · exact .inr (lt_of_lt_of_le h' hle)
      | ld => exact (ih h hw).imp id fun h' => lt_of_lt_of_le h' hle
      | st => exact (ih h hw).imp id fun h' => lt_of_lt_of_le h' hle
      | fence => exact (ih h hw).imp id fun h' => lt_of_lt_of_le h' hle

/-- The instruction at a position of a `fence.sc`, strong write, arrive or wait label (every
program and position): a `fence.sc`, a store that is not weak, an arrive at the label's barrier
at the arrive count, or a wait on it at the waited phase. -/
theorem _root_.GPUCore.Frag.posLabel_instr {P : Litmus} (p : InstrPos P) :
    ((posLabel P p).IsFenceSC → ∃ sc, (P.instrs p.1.1)[p.1.2]? = some (.fence .sc sc)) ∧
    ((posLabel P p).IsWrite → (posLabel P p).Strong → ∃ addr size src s sc,
      (P.instrs p.1.1)[p.1.2]? = some (.st addr size src s sc) ∧ s ≠ .weak) ∧
    ((posLabel P p).kind = .barArrive →
      (P.instrs p.1.1)[p.1.2]? = some (.arrive (posLabel P p).bar) ∧
      (posLabel P p).phase = arrivePhase (P.instrs p.1.1) (posLabel P p).bar p.1.2) ∧
    ((posLabel P p).kind = .barWait →
      (P.instrs p.1.1)[p.1.2]? = some (.wait (posLabel P p).bar) ∧
      (posLabel P p).phase = waitedPhase (P.instrs p.1.1) (posLabel P p).bar p.1.2) := by
  rcases hi : (P.instrs p.1.1)[p.1.2]? with _ | i
  · simp [posLabel, hi, evLabel, PTX.Label.IsFenceSC, PTX.Label.IsWrite]
  · cases i <;> simp [posLabel, hi, evLabel, request, PTX.Label.IsFenceSC, PTX.Label.IsWrite,
      PTX.Label.Strong]

/-- **Base causality order is irreflexive at every candidate of a barrier-disciplined program**
(B365; every program `P` whose threads are paired, `Litmus.Paired`, store only weakly,
`Litmus.WeakStores`, have no `fence.sc`, `Litmus.NoFenceSC`, and take the same barrier operations
in the same order, `Litmus.SameBars`; every fence proxy and candidate whose labels and program
order are those of `Frag.Cands` at the positions `pos`; no contract premise). Each step of program
order or synchronizes-with goes forwards in the number of barrier operations before the position,
and then in the position: program order stays in a thread; there is no `fence.sc` to order; a
release pattern needs a strong write; and at an arrive and a wait of one barrier and phase, the
waiting thread has arrived at the barrier before the wait (`paired_wait`), so its arrive count
there, one more than the phase, exceeds the count at the arrive's position, and both counts are
read off the one list of barrier operations (`arrivePhase_bars`), so more barrier operations
precede the wait. GPUCoreTest/RoundsFrag.lean's `dl_base_refl` (`crP`, whose two threads take
the barriers `0` and `1` in opposite orders) fails `Litmus.SameBars` and the conclusion. -/
@[stratum U]
theorem cands_base_irrefl {P : Litmus} (hP : P.Paired) (hW : P.WeakStores) (hF : P.NoFenceSC)
    (hS : P.SameBars) {X : PTX.Cand} (pos : X.E ≃ InstrPos P)
    (hlab : ∀ e, X.lab e = posLabel P (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    (fp : FenceProxy) (a : X.E) : ¬ X.Base fp a a := by
  obtain ⟨bc, hbc⟩ : ∃ bc : X.E → ℕ, ∀ e,
      bc e = (((P.instrs (pos e).1.1).take (pos e).1.2).filter Instr.isBar).length :=
    ⟨_, fun _ => rfl⟩
  have mem : ∀ e, P.instrs (pos e).1.1 ∈ P.threads := fun e => instrs_mem (pos e).2.1
  have hstep : ∀ x y, X.po x y ∨ X.SW fp x y →
      bc x < bc y ∨ bc x = bc y ∧ (pos x).1.2 < (pos y).1.2 := by
    rintro x y (h | ⟨hf, -⟩ | h | ⟨w, _, ⟨hw, hs, -⟩, -⟩)
    · obtain ⟨ht, hlt⟩ := (hpo x y).1 h
      have : bc x ≤ bc y := by
        rw [hbc, hbc, ht]
        exact filter_take_le _ _ hlt.le
      omega
    · rw [hlab] at hf
      obtain ⟨sc, hi⟩ := (posLabel_instr (pos x)).1 hf
      have := hF _ (mem x) _ (List.mem_of_getElem? hi)
      simp [Instr.scFence] at this
    · obtain ⟨hka, hkw, hb, hph, -⟩ := h
      simp only [hlab] at hka hkw hb hph
      obtain ⟨-, pa⟩ := (posLabel_instr (pos x)).2.2.1 hka
      obtain ⟨iw, pw⟩ := (posLabel_instr (pos y)).2.2.2 hkw
      have hpos := (paired_wait (hP _ (mem y)) iw).resolve_left (by simp)
      rw [pa, pw, waitedPhase, hb] at hph
      simp only [arrivePhase_bars] at hph hpos
      rw [hS _ (mem x) _ (mem y)] at hph
      rw [hbc, hbc]
      left
      by_contra hle
      have := filter_take_le (· == Instr.arrive (posLabel P (pos y)).bar)
        ((P.instrs (pos y).1.1).filter Instr.isBar) (not_lt.1 hle)
      omega
    · rw [hlab] at hw hs
      obtain ⟨addr, size, src, s, sc, hi, hs'⟩ := (posLabel_instr (pos w)).2.1 hw hs
      have := hW _ (mem w) _ (List.mem_of_getElem? hi)
      simp only [Instr.weakSt, decide_eq_true_eq] at this
      exact (hs' this).elim
  intro h
  unfold PTX.Cand.Base at h
  have key : ∀ x y, Relation.TransGen (fun a b => X.po a b ∨ X.SW fp a b) x y →
      bc x < bc y ∨ bc x = bc y ∧ (pos x).1.2 < (pos y).1.2 := fun x y h => by
    induction h with
    | single h => exact hstep _ _ h
    | tail _ h ih => have := hstep _ _ h; omega
  have := key a a h
  omega

/-! ## The HSA model: synchronization edges `Cand.HsaSSO` and `Cand.HsaBarSync` -/

/-- **HSA candidates are sequential when conflicts are HSA-happens-before ordered** (for every
finite candidate consistent with the HSA model whose reads-from joins distinct events): the laws
are `amd_laws`', the cycle premise `Cand.HsaHbAcyclic`. -/
@[stratum U]
theorem amd_seq {X : Cand} [Finite X.E] (hX : X.AMDConsistent) (hrfne : ∀ w r ℓ, X.rf w r ℓ → w ≠ r)
    (hrace : ∀ a b ℓ, X.Conflict a b ℓ → X.HsaHB a b ∨ X.HsaHB b a) :
    ∃ n, ∃ e : X.E ≃ Fin n, (candGraph X fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b).Seq e :=
  have : Finite (candGraph X fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b).E := ‹Finite X.E›
  ExecGraph.exists_seq (laws_of_valueLaws (amd_laws hX) hX.1 hrfne) (raceFree_of hrace)
    fun a h => hX.2.2.2.1 a (candGraph_hb.1 h)

/-- **The HSA model's value theorem at the machine** (`Frag.amd_value_bar`'s premises without
`Frag.Terminates`; for every program, launch, run and Fence-SC order): some numbering of the events
of a candidate the HSA model allows, whose conflicting accesses are HSA-happens-before ordered, the
trace order of an interleaving with the candidate's labels, keeps HSA-happens-before, and each read
returns the bytes the interleaving gives it (`RunValues`): `run_par` at the synchronization edges
`Cand.HsaSSO` and `Cand.HsaBarSync`, the laws `amd_laws`, the cycle premise `Cand.HsaHbAcyclic`.
The statement of ce837a82, restored by audit 183 H1(b). It does not conclude
`Frag.IsInterleaving` (`amd_il` does, under the completion premise): GPUCoreTest/Par.lean's
`br_par_value` meets its premises at a candidate with no interleaving. -/
@[stratum U]
theorem amd_par_value {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    (hX : (R.cand sc).AMDConsistent)
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ → (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), (∀ a, tr.lab (e a) = (R.cand sc).lab a) ∧
      (∀ a b, (R.cand sc).HsaHB a b → e a < e b) ∧ RunValues R tr e := by
  obtain ⟨tr, e, hl, ho, hrv⟩ :=
    run_par R sc (fun a b => (R.cand sc).HsaSSO a b ∨ (R.cand sc).HsaBarSync a b)
      (valueLaws_candGraph_hb.2 (amd_laws hX)) hX.1 (fun a h => hX.2.2.2.1 a (candGraph_hb.1 h))
      fun _ _ _ h => (hrace _ _ _ h).imp candGraph_hb.2 candGraph_hb.2
  exact ⟨tr, e, hl, fun a b h => ho a b (candGraph_hb.2 h), hrv⟩

/-- **The HSA model's value theorem at the machine, as an interleaving** (with the completion
premise; for every program, launch, run and Fence-SC order): a candidate of a run that the HSA
model allows, whose graph at the synchronization edges `Cand.HsaSSO` and `Cand.HsaBarSync`
completes (`Par.ExecGraph.Completes`: no cycle of HSA-happens-before, the dependencies and the
barrier waits), and whose conflicting accesses are HSA-happens-before ordered, is numbered by an
interleaving (`IsInterleaving`) whose numbering keeps HSA-happens-before, and each read returns
its sequential bytes: `run_il`, the laws `amd_laws`. Round 183's `amd_par_value` (81874a8b),
renamed by audit 183 H1(b), with the order conjunct added.

Why the completion premise: HSA-happens-before has no edge for a barrier without fences (the fenced
barrier law, `Cand.HsaBarSync`, is its only barrier edge), and a wait's holds (`Cand.BarHold`) are
never in it. So a candidate that the HSA model allows, with every conflict ordered, can wait for an
event that happens after the wait: GPUCoreTest/FragValue.lean's `br_amd_control` meets this
theorem's other premises, has a cycle of HSA-happens-before and the barrier waits, and has no
interleaving; it fails completion (GPUCoreTest/Par.lean's `br_not_completes`). A terminating
candidate completes (`Frag.amd_value_bar`, by `hsa_barNeeds_acyclic`). -/
@[stratum U]
theorem amd_il {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    (hX : (R.cand sc).AMDConsistent)
    (hc : (candGraph (R.cand sc) fun a b => (R.cand sc).HsaSSO a b ∨
      (R.cand sc).HsaBarSync a b).Completes)
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ → (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      (∀ a b, (R.cand sc).HsaHB a b → e a < e b) ∧ RunValues R tr e :=
  run_il R sc (fun a b => (R.cand sc).HsaSSO a b ∨ (R.cand sc).HsaBarSync a b) (amd_laws hX) hX.1
    hc hrace

/-- **The HSA model's value theorem with barriers** (B299(b); for every program,
launch, run and Fence-SC order, no `Litmus.Supported` or `Litmus.Paired` premise): `amd_value`
without its premise that no event is a barrier arrive, so it holds at the two-round shared copy and
Matmul.Staged's shape (GPUCoreTest/FragValue.lean's `stagedP n k`) at every size. A terminating
candidate of a run that the HSA model allows, whose conflicting accesses are HSA-happens-before
ordered, is numbered by an interleaving (`IsInterleaving`, holds forwards), and each read returns
its sequential bytes. A corollary of `Par.amd_il`: HSA-happens-before has no cycle with the
barrier waits in a terminating candidate (`hsa_barNeeds_acyclic`), so the graph completes
(`Par.completes_of`). Declared in GPUCore/ParInst.lean: a module that uses it needs
`import GPUCore.ParInst`. -/
@[stratum U]
theorem _root_.GPUCore.Frag.amd_value_bar {P : Litmus} {L : Launch} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop) (hX : (R.cand sc).AMDConsistent) (hT : Frag.Terminates (R.cand sc))
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ → (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e :=
  have : Finite (R.cand sc).E := R.2.1
  (amd_il R sc hX (completes_of (hb := (R.cand sc).HsaHB) (fun _ _ h => .single (.inl h))
    (fun _ _ h => .single (.inr h)) (fun _ _ h => h.elim (·.1) (·.1))
    (hsa_barNeeds_acyclic hX.1 hT hX.2.2.1 hX.2.2.2.1 hrace)) hrace).imp fun _ h =>
      h.imp fun _ h => ⟨h.1, h.2.2⟩

/-! ## The value theorem over any contract with the laws, through the machine

R184-M2: `Frag.value_of_laws` is a corollary of the machine's `cand_par` (a schedule,
`ExecGraph.exists_sched`; it has no value step), and `Frag.run_value_of_laws` and its PTX95 and
HSA corollaries of `run_il`, whose value step is the machine's value theorem
`ExecGraph.par_value` (`run_values_par`), both at the synchronization edges `hb` itself: an
order with `Frag.ValueLaws` is its closure with program order (`closure_eq_of_valueLaws`), and
the completion premise is the order's cycle premise with the barrier waits (`completes_of`).
Their statements are those they had in GPUCore/Frag.lean, which declared them until round 186;
they keep the namespace `GPUCore.Frag`. -/

/-- **An order with the value laws is its closure with program order** (for every candidate and
order `hb` with `Frag.ValueLaws`): `hb` contains program order and is transitive. -/
@[stratum U]
theorem closure_eq_of_valueLaws {X : Cand} {hb : X.E → X.E → Prop} (hL : ValueLaws X hb) :
    (Relation.TransGen fun a b => X.po a b ∨ hb a b) = hb :=
  funext fun a => funext fun b => propext ⟨fun h => by
    induction h with
    | single h => exact h.elim (hL.po _ _) id
    | tail _ h ih => exact hL.trans _ _ _ ih (h.elim (hL.po _ _) id),
    fun h => .single (.inr h)⟩

/-- **The value theorem over any contract with the laws it uses** (G1 step 2; for every finite
candidate and order `hb` with `ValueLaws`): a well-formed candidate whose reads-from joins distinct
events, whose dependencies lie in program order, with no cycle of `hb` and the barrier waits
(`Cand.BarNeeds`: arrives and holds), and whose conflicting accesses are `hb`-ordered one way
(race freedom at `hb`; `Cand.Conflict`) is numbered by an interleaving (`IsInterleaving`, holds
forwards). The machine's `cand_par` at the synchronization edges `hb` (R184-M2): a
schedule of the candidate's graph (`ExecGraph.exists_sched`), which completes by `completes_of`.
The race-freedom premise is hb-race freedom, not the absence of PTX95's `DataRace`, which is
insufficient (lane report s176/a, relaxed store buffering). Declared in GPUCore/ParInst.lean since
round 186. -/
@[stratum U]
theorem _root_.GPUCore.Frag.value_of_laws {X : Cand} [Finite X.E] {hb : X.E → X.E → Prop}
    (hL : ValueLaws X hb)
    (hwf : X.WellFormed) (hrfne : ∀ w r ℓ, X.rf w r ℓ → w ≠ r)
    (hdep : ∀ a b, X.dep a b → X.po a b) (hsdep : ∀ a b, X.sdep a b → X.po a b)
    (hcyc : ∀ a, ¬ Relation.TransGen (fun a b => hb a b ∨ X.BarNeeds a b) a a)
    (hrace : ∀ a b ℓ, X.Conflict a b ℓ → hb a b ∨ hb b a) :
    ∃ (tr : Interleaving) (e : X.E ≃ Fin tr.n), IsInterleaving X tr e := by
  have hL' : ValueLaws X (Relation.TransGen fun a b => X.po a b ∨ hb a b) := by
    rw [closure_eq_of_valueLaws hL]; exact hL
  obtain ⟨tr, e, h, -⟩ := cand_par hL' hwf hrfne
    (completes_of (s := hb) (hb := hb) hL.po (fun _ _ h => h)
      (fun _ _ h => h.elim (hdep _ _) (hsdep _ _)) hcyc)
    fun a b ℓ h => (hrace a b ℓ h).imp (fun h => .single (.inr h)) fun h => .single (.inr h)
  exact ⟨tr, e, h⟩

/-- **The value theorem at runs, over any contract with the laws** (G1 step 2; for every program,
launch, run, Fence-SC order and order `hb` with `ValueLaws`): a well-formed candidate of a run
with no cycle of `hb` and the barrier waits (`Cand.BarNeeds`), whose conflicting accesses are
`hb`-ordered, is numbered by an interleaving (`IsInterleaving`), and each read of the run returns
the bytes that interleaving gives it (`RunValues`). The machine's `run_il` at the synchronization
edges `hb` (R184-M2): its value step is `ExecGraph.par_value` at the run's graph
(`run_values_par`). Declared in GPUCore/ParInst.lean since round 186. -/
@[stratum U]
theorem _root_.GPUCore.Frag.run_value_of_laws {P : Litmus} {L : Launch} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop)
    {hb : R.1.E → R.1.E → Prop} (hL : ValueLaws (R.cand sc) hb) (hwf : (R.cand sc).WellFormed)
    (hcyc : ∀ a, ¬ Relation.TransGen (fun a b => hb a b ∨ (R.cand sc).BarNeeds a b) a a)
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ → hb a b ∨ hb b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e := by
  have hL' : ValueLaws (R.cand sc) (Relation.TransGen fun a b => (R.cand sc).po a b ∨ hb a b) := by
    rw [closure_eq_of_valueLaws hL]; exact hL
  obtain ⟨tr, e, h, -, hv⟩ := run_il R sc hb hL' hwf
    (completes_of (X := R.cand sc) (s := hb) (hb := hb) hL.po (fun _ _ h => h)
      (fun _ _ h => h.elim (fun h => h.1) fun h => h.1) hcyc)
    fun a b ℓ h => (hrace a b ℓ h).imp (fun h => .single (.inr h)) fun h => .single (.inr h)
  exact ⟨tr, e, h, hv⟩

/-- **PTX95's value theorem** (G1 step 2; for every program, launch, run, Fence-SC order and
option, no `Litmus.Supported` premise needed): a candidate of a run that PTX95 allows, with no
cycle of `Cand.PreservedRfBar` and the Fence-SC order (so every event is reached, `Terminates`,
and the Fence-SC order agrees with the waits), whose conflicting accesses are ordered by the base
causality order, is numbered by an interleaving (`IsInterleaving`, holds forwards), and each read
returns its sequential bytes. `Frag.run_value_of_laws` (so the machine's `run_il`): the laws are
`ptx95_laws`, from `Cand.Allowed`; the barrier waits go forwards by `base_barNeeds_acyclic`.
`hsc` does not follow from `Cand.Allowed` and `Terminates` (B305: GPUCoreTest/FragValue.lean's
`fsc_control`); without it, `Frag.ptx95_value_weak`. Declared in GPUCore/ParInst.lean since
round 186. -/
@[stratum U]
theorem _root_.GPUCore.Frag.ptx95_value {P : Litmus} {L : Launch} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop)
    {o : PTXOptions} (hA : (R.cand sc).Allowed o)
    (hsc : ∀ a, ¬ Relation.TransGen
      (fun a b => (R.cand sc).PreservedRfBar a b ∨ (R.cand sc).sc a b) a a)
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      (R.cand sc).Base o.fenceProxy a b ∨ (R.cand sc).Base o.fenceProxy b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e :=
  run_value_of_laws R sc (ptx95_laws hA (fun _ _ => (evLabel_view P _).trans
    (evLabel_view P _).symm) fun _ => evLabel_generic P _) hA.1 (base_barNeeds_acyclic hA.1 hsc)
    hrace

/-- **PTX95's value theorem without `fence.sc`** (G1 step 2; for every program, launch, run,
Fence-SC order and option): a terminating (`Terminates`) candidate of a run that PTX95 allows, with
no `fence.sc` event, whose conflicting accesses are ordered by the base causality order, is
numbered by an interleaving, and each read returns its sequential bytes: `Frag.run_value_of_laws`
with `ptx95_laws`, the cycle premise `ptx95_acyclic` (the Fence-SC order relates only `fence.sc`
events, `Cand.WellFormed`, so it is empty). Declared in GPUCore/ParInst.lean since round 186. -/
@[stratum U]
theorem _root_.GPUCore.Frag.ptx95_value_of_terminates {P : Litmus} {L : Launch} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop) {o : PTXOptions} (hA : (R.cand sc).Allowed o)
    (hT : Frag.Terminates (R.cand sc)) (hnf : ∀ a, ¬ ((R.cand sc).lab a).IsFenceSC)
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      (R.cand sc).Base o.fenceProxy a b ∨ (R.cand sc).Base o.fenceProxy b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e :=
  run_value_of_laws R sc (ptx95_laws hA (fun _ _ => (evLabel_view P _).trans
    (evLabel_view P _).symm) fun _ => evLabel_generic P _) hA.1 (ptx95_acyclic R sc hA hT hnf)
    hrace

/-- **PTX95's value theorem for programs with no `fence.sc`** (for every program
with `Litmus.NoFenceSC`, launch, run, Fence-SC order and option): `ptx95_value_of_terminates`, whose
premise that no event is a Fence-SC is `run_not_fenceSC`. Declared in GPUCore/ParInst.lean since
round 186. -/
@[stratum U]
theorem _root_.GPUCore.Frag.ptx95_value_of_noFenceSC {P : Litmus} {L : Launch} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop) {o : PTXOptions} (hP : P.NoFenceSC) (hA : (R.cand sc).Allowed o)
    (hT : Frag.Terminates (R.cand sc))
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      (R.cand sc).Base o.fenceProxy a b ∨ (R.cand sc).Base o.fenceProxy b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e :=
  ptx95_value_of_terminates R sc hA hT (run_not_fenceSC R sc hP) hrace

/-- **The HSA model's value theorem without barrier arrives** (G1 step 2; for every program,
launch, run and Fence-SC order, no `Litmus.Supported` premise needed): a terminating candidate of a
run that the HSA model allows, with no barrier arrive, whose conflicting accesses are
HSA-happens-before ordered, is numbered by an interleaving (`IsInterleaving`, holds forwards), and
each read returns its sequential bytes. The laws are `amd_laws`, from `AMDConsistent`; such a
candidate has no barrier wait (`run_no_wait`), so `Cand.BarNeeds` is empty and
HSA-happens-before is acyclic (`HsaHbAcyclic`). `Frag.run_value_of_laws`, so the machine's
`run_il`. Declared in GPUCore/ParInst.lean since round 186. -/
@[stratum U]
theorem _root_.GPUCore.Frag.amd_value {P : Litmus} {L : Launch} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop)
    (hX : (R.cand sc).AMDConsistent) (hT : Frag.Terminates (R.cand sc))
    (hnb : ∀ a, ((R.cand sc).lab a).kind ≠ .barArrive)
    (hrace : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ → (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e :=
  run_value_of_laws R sc (amd_laws hX) hX.1 (acyclic_of_noWait (hb := (R.cand sc).HsaHB)
    (fun _ _ _ h h' => Relation.TransGen.trans h h') hX.2.2.2.1 (run_no_wait R sc hX.1 hT hnb))
    hrace

/-- **The HSA model's value theorem from its race freedom** (G1 step 2; for every program, launch,
run and Fence-SC order): `amd_value` with its ordering premise replaced by the absence of an
HSA-race (`Cand.HsaRace`, which `Contract.Race` is at the HSA model) and `hex`, the ordering of the
conflicting pairs that the race exempts (`Cand.HsaExempt`: atomic, of the same bytes, with
inclusive scopes); `hsaHB_of_noRace` orders the others. The absence of an HSA-race says nothing of
the exempt pairs, so it is not by itself the ordering premise: `hex` is a real premise
(GPUCoreTest/FragValue.lean's `mr_hsa_control`: race free, terminating, no interleaving). -/
@[stratum U]
theorem _root_.GPUCore.Frag.amd_value_of_noRace {P : Litmus} {L : Launch} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop)
    (hX : (R.cand sc).AMDConsistent) (hT : Frag.Terminates (R.cand sc))
    (hnb : ∀ a, ((R.cand sc).lab a).kind ≠ .barArrive) (hr : ¬ (R.cand sc).HsaRace)
    (hex : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ → (R.cand sc).HsaExempt a b →
      (R.cand sc).HsaHB a b ∨ (R.cand sc).HsaHB b a) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e :=
  amd_value R sc hX hT hnb fun a b ℓ h =>
    (hsaHB_of_noRace hT hr h).elim .inl fun h' => h'.elim .inr (hex a b ℓ h)

/-- **The HSA model's value theorem when each conflicting pair has a weak access** (for every program, launch, run and Fence-SC order): `amd_value_of_noRace` with `hex`
discharged, since `Cand.HsaExempt` asks both accesses strong. -/
@[stratum U]
theorem _root_.GPUCore.Frag.amd_value_of_weak {P : Litmus} {L : Launch} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop)
    (hX : (R.cand sc).AMDConsistent) (hT : Frag.Terminates (R.cand sc))
    (hnb : ∀ a, ((R.cand sc).lab a).kind ≠ .barArrive) (hr : ¬ (R.cand sc).HsaRace)
    (hw : ∀ a b ℓ, (R.cand sc).Conflict a b ℓ →
      ¬ ((R.cand sc).lab a).Strong ∨ ¬ ((R.cand sc).lab b).Strong) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), IsInterleaving (R.cand sc) tr e ∧
      RunValues R tr e :=
  amd_value_of_noRace R sc hX hT hnb hr fun a b ℓ h he =>
    ((hw a b ℓ h).elim (· he.1) (· he.2.1)).elim

/-! ## SC: synchronization edges communication order, `Cand.BarSW` and the Fence-SC order -/

/-- **SC provides the value laws at SC order** (for every SC-consistent candidate): a read from a
later write, a stale read, coherence against SC order, or two overlapping writes in SC order not in
coherence (`Cand.CoTotal`) would close a cycle of `Cand.SCStep`. -/
@[stratum U]
theorem sc_valueLaws {X : Cand} (hX : X.SCConsistent) :
    ValueLaws X (Relation.TransGen X.SCStep) := by
  refine ⟨fun _ _ _ h h' => h.trans h', fun _ _ h => .single (Or.inl h),
    fun r w ℓ h hrf => hX.acyclic r (h.tail (Or.inr (Or.inl (.inl ⟨ℓ, hrf⟩)))),
    fun w r ℓ h hrb => ?_, fun w w' hw hw' ho h => ?_,
    fun w w' hc _ h => hX.acyclic w (h.head (Or.inr (Or.inl (.inr (.inl hc)))))⟩
  · by_cases e : r = w
    · subst e
      exact hX.acyclic _ h
    · exact hX.acyclic w (h.tail (Or.inr (Or.inl (.inr (.inr ⟨e, ℓ, hrb⟩)))))
  · by_cases e : w = w'
    · subst e
      exact absurd h (hX.acyclic _)
    · rcases hX.2.1 w w' e hw hw' ho with hc | hc
      · exact hc
      · exact absurd (h.tail (Or.inr (Or.inl (.inr (.inl hc))))) (hX.acyclic w)

/-- **Every SC-consistent candidate is race free at SC order** (for every SC-consistent candidate
and conflicting pair): two overlapping writes are in coherence (`Cand.CoTotal`); a read of the
byte of a write `w` reads from `w`, from a write before `w` in coherence (a from-read), from one
after it, or from the initial value (a from-read). -/
@[stratum U]
theorem sc_raceFree {X : Cand} (hX : X.SCConsistent) {a b : X.E} {ℓ : ℕ} (h : X.Conflict a b ℓ) :
    Relation.TransGen X.SCStep a b ∨ Relation.TransGen X.SCStep b a := by
  classical
  have com : ∀ {x y}, X.Com x y → Relation.TransGen X.SCStep x y := fun h =>
    .single (Or.inr (Or.inl h))
  have key : ∀ a b, a ≠ b → (X.lab a).IsWrite → (X.lab a).Byte ℓ → (X.lab b).Byte ℓ →
      Relation.TransGen X.SCStep a b ∨ Relation.TransGen X.SCStep b a := by
    intro a b hne hw ha hb
    by_cases hbw : (X.lab b).IsWrite
    · exact (hX.2.1 a b hne hw hbw ⟨ℓ, ha, hb⟩).imp (fun h => com (.inr (.inl h)))
        fun h => com (.inr (.inl h))
    have hbr : (X.lab b).IsRead := hb.1.resolve_right hbw
    by_cases hs : ∃ w', X.rf w' b ℓ
    · obtain ⟨w', hw'⟩ := hs
      by_cases e : w' = a
      · subst e
        exact .inl (com (.inl ⟨ℓ, hw'⟩))
      obtain ⟨h1, -, h3, -⟩ := hX.1.1 w' b ℓ hw'
      rcases hX.2.1 w' a e h1 hw ⟨ℓ, h3, ha⟩ with hc | hc
      · exact .inr (com (.inr (.inr ⟨Ne.symm hne, ℓ, hw, ha, .inl ⟨w', hw', hc⟩⟩)))
      · exact .inl ((com (.inr (.inl hc))).tail (Or.inr (Or.inl (.inl ⟨ℓ, hw'⟩))))
    · exact .inr (com (.inr (.inr ⟨Ne.symm hne, ℓ, hw, ha, .inr ⟨hbr, hb, fun w h => hs ⟨w, h⟩⟩⟩)))
  obtain ⟨hne, ha, hb, hw | hw⟩ := h
  · exact key a b hne hw ha hb
  · exact (key b a (Ne.symm hne) hw hb ha).symm

/-- Reads-from of an SC-consistent candidate joins distinct events: a read from itself would be a
cycle of `Cand.SCStep`. -/
@[stratum U]
theorem sc_rf_ne {X : Cand} (hX : X.SCConsistent) {w r : X.E} {ℓ : ℕ} (h : X.rf w r ℓ) : w ≠ r :=
  fun e => hX.acyclic r (.single (Or.inr (Or.inl (.inl ⟨ℓ, e ▸ h⟩))))

/-- **Every finite SC-consistent candidate is sequential** (no other premise): the laws are
`sc_valueLaws`', race freedom `sc_raceFree`, the cycle premise `Cand.SCConsistent.acyclic`. -/
@[stratum U]
theorem sc_seq {X : Cand} [Finite X.E] (hX : X.SCConsistent) :
    ∃ n, ∃ e : X.E ≃ Fin n, (candGraph X fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b).Seq e :=
  have : Finite (candGraph X fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b).E := ‹Finite X.E›
  ExecGraph.exists_seq (laws_of_valueLaws (sc_valueLaws hX) hX.1 fun _ _ _ => sc_rf_ne hX)
    (raceFree_of fun _ _ _ => sc_raceFree hX) fun a h => hX.acyclic a (candGraph_hb.1 h)

/-- **SC's value theorem at a run** (for every program, launch, run and Fence-SC order at which the
run's candidate is SC-consistent; no race and no completion premise): some numbering of the
events, the trace order of an interleaving with the candidate's labels, keeps SC order
(`Cand.SCStep`), and each read returns the bytes the interleaving gives it (`RunValues`): `run_par`
at the synchronization edges communication order, `Cand.BarSW` and the Fence-SC order. Shift
182's statement, deleted in ab664d18 and restored in round 183. It is not `Frag.IsInterleaving`:
SC order holds neither `Cand.BarHold` nor the dependencies, and an SC-consistent candidate need
not complete (one thread waits and then stores; a thread of its CTA that never arrives reads that
store and exits, and its exit holds the wait). -/
@[stratum U]
theorem sc_par_value {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop)
    (hX : (R.cand sc).SCConsistent) :
    ∃ (tr : Interleaving) (e : R.1.E ≃ Fin tr.n), (∀ a, tr.lab (e a) = (R.cand sc).lab a) ∧
      (∀ a b, Relation.TransGen (R.cand sc).SCStep a b → e a < e b) ∧ RunValues R tr e := by
  obtain ⟨tr, e, hl, ho, hrv⟩ :=
    run_par R sc (fun a b => (R.cand sc).Com a b ∨ (R.cand sc).BarSW a b ∨ (R.cand sc).sc a b)
      (valueLaws_candGraph_hb.2 (sc_valueLaws hX)) hX.1 (fun a h => hX.acyclic a (candGraph_hb.1 h))
      fun _ _ _ h => (sc_raceFree hX h).imp candGraph_hb.2 candGraph_hb.2
  exact ⟨tr, e, hl, fun a b h => ho a b (candGraph_hb.2 h), hrv⟩

/-! ## Atomicity of racing read-modify-writes (`Par.ExecGraph.RmwAtomic`) -/

/-- An event of a candidate's graph is a read-modify-write exactly when its label is one (for
every kind). -/
theorem kindOp_eq_rmw {k : Kind} (h : kindOp k = .rmw) : k = .rmw := by
  cases k <;> first | rfl | exact absurd h (by decide)

/-- **PTX95's read-modify-writes are atomic, racing or not** (for every candidate with R-RMW-SERIAL
on every memory kind, `Cand.RmwSerial`, every synchronization edges and byte `ℓ`): the graph has
`RmwAtomic` at the scope relation of PTX ISA 9.5 §8.7.2's serial pairs (each includes the other's
thread) with coherence as the order. `Cand.Allowed` has `RmwSerial` at every kind (its sixth
clause), and so does every SC-consistent candidate (`Cand.SCConsistent.rmwSerial`). It reads only
`RmwSerial`: two serial read-modify-writes are related in coherence, and the later reads no byte of
the earlier from before it nor the initial value, the earlier none from the later or after it. -/
@[stratum U]
theorem ptx95_rmwAtomic {X : Cand} {s : X.E → X.E → Prop} (hS : ∀ k, X.RmwSerial k) (ℓ : ℕ) :
    (candGraph X s).RmwAtomic (fun a b => (X.lab a).Includes (X.lab b) ∧
      (X.lab b).Includes (X.lab a)) ℓ X.co := by
  intro v u hv hu hrv hru hsc hne
  have hv' := kindOp_eq_rmw hv
  obtain ⟨htot, hord⟩ := hS _ v u
    ⟨hne, hv', kindOp_eq_rmw hu, ⟨ℓ, hrv.2, hru.2⟩, hsc.1, hsc.2, rfl⟩
  refine ⟨htot, fun h => ?_⟩
  obtain ⟨hb, ha⟩ := hord h
  refine ⟨?_, fun w hw hwv => hb ℓ ⟨.inr hv', hrv.2, .inl ⟨w, hw, hwv⟩⟩, fun w hw => ha ℓ w hw⟩
  by_contra hn
  exact hb ℓ ⟨.inr hv', hrv.2, .inr ⟨hru.1, hru.2, fun w hw => hn ⟨w, hw⟩⟩⟩

/-- **The HSA model's read-modify-writes are atomic at one byte, at every scope, racing or not**
(B340; for every candidate consistent with the HSA model, every synchronization edges, scope
relation and byte `ℓ`): the graph has `RmwAtomic inScope ℓ X.co`. Exactly: for two distinct
read-modify-writes `v` and `u` that both touch `ℓ`, coherence relates them one way, and when `v` is
before `u` in coherence, `u` reads `ℓ` from some write, from none coherence-before `v`, and `v`
reads `ℓ` from neither `u` nor a write coherence-after `u`. It is per byte: it says nothing of the
other bytes of a multi-byte read-modify-write. The scope relation is not read (the scopes the model
reads are those of synchronization). It follows from coherence being total on overlapping writes
(`Cand.CoTotal`) and from R-AMD-CO-LOC (`Cand.HsaCoLoc`), whose per-byte order has no cycle, since
a read-modify-write is one event: a read of `ℓ` by `u` from before `v`, or from the initial value,
is a from-read step from `u` to `v`, and `v` precedes `u` in coherence; a read by `v` from `u`, or
from a write after `u` in coherence, closes a cycle likewise.

It is not the contract law `rmwAtomic` (`Cand.RmwSerial`, R-RMW-SERIAL: all bytes, at the scope of
PTX's serial pairs), which GPUCore/AMDContract.lean's `amdHolds` sets False, since HSA's
indivisibility of read-modify-writes is unstated (R-AMD-UNSTATED); whether `Cand.AMDConsistent`
implies `Cand.RmwSerial` is not proved here. -/
@[stratum U]
theorem amd_rmwAtomic {X : Cand} {s : X.E → X.E → Prop} (hX : X.AMDConsistent)
    (inScope : X.E → X.E → Prop) (ℓ : ℕ) : (candGraph X s).RmwAtomic inScope ℓ X.co := by
  intro v u hv hu hrv hru _ hne
  have hv' := kindOp_eq_rmw hv
  have hu' := kindOp_eq_rmw hu
  have hcyc := hX.2.2.2.2.2.2.1 ℓ
  refine ⟨hX.2.1 v u hne (.inr hv') (.inr hu') ⟨ℓ, hrv.2, hru.2⟩, fun h => ?_⟩
  have hvu : X.HsaLocStep ℓ v u := ⟨hrv.2, hru.2, .inr (.inr (.inl h))⟩
  have hfr : ∀ w, X.rf w u ℓ → X.co w v → False := fun w hw hwv =>
    hcyc v (.tail (.single hvu) ⟨hru.2, hrv.2, .inr (.inr (.inr ⟨hne.symm, .inr hv', hrv.2,
      .inl ⟨w, hw, hwv⟩⟩))⟩)
  refine ⟨?_, hfr, fun w hw => ⟨?_, fun huw => ?_⟩⟩
  · by_contra hn
    exact hcyc v (.tail (.single hvu) ⟨hru.2, hrv.2, .inr (.inr (.inr ⟨hne.symm, .inr hv', hrv.2,
      .inr ⟨hru.1, hru.2, fun w hw => hn ⟨w, hw⟩⟩⟩))⟩)
  · rintro rfl
    exact hcyc v (.tail (.single hvu) ⟨hru.2, hrv.2, .inr (.inl hw)⟩)
  · have hwB := (hX.1.1 w v ℓ hw).2.2.1
    exact hcyc v (.tail (.tail (.single hvu) ⟨hru.2, hwB, .inr (.inr (.inl huw))⟩)
      ⟨hwB, hrv.2, .inr (.inl hw)⟩)

end GPUCore.Par
