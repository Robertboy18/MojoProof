import MojoProof.Bridge.AsyncJob
import MojoProof.Bridge.BulkOk

/-!
# The bridge's race checks on the per-job reading (B8581)

MojoProof/Bridge/AsyncJob.lean reads the accesses and the complete-tx of a bulk copy's job `j` as
events of a pseudo-thread `jobPt t j` (`Bridge.atJob`), so two copies one thread has in flight are
not in program order. This module relates the race checks on the two generic images, `t.toTrace`
and `(atJob (jobPt t) t).toTrace`, and states the kernel premise on the per-job one. No GPUCore
definition or statement changes.

* `Bridge.relab tr θ`: the interleaving `tr` with the thread of event `i` set to `θ i`, every other
  field of each label and the dependencies kept. `Bridge.atJob_relab`: the per-job image of `t` is
  `relab t.toTrace (jobTh pt t)`, read through any predicate.
* `Bridge.po_relab`, `Bridge.wwOrd_of_relab`: for every interleaving and map `θ` whose relabelled
  threads are one only where `tr`'s are (`hθ`), **program order of the relabelled candidate is
  inside `tr`'s, so `WWOrd` of the relabelled interleaving gives `tr`'s**.
* `Bridge.sameThread_atJobPt`: at `jobPt t`, for every async interleaving with the async clauses,
  the per-job image's threads are one only where `t`'s are, and then of one job or of none.
  `Bridge.wwOrd_of_atJob`: so **the per-job race check gives the existing one**, for every async
  interleaving with the async clauses.
* The converse is false. `Bridge.base_job`: in the per-job candidate, every base causality path
  into an event of a job whose events are weak starts at an event of that job (GPUCore's
  candidate has no edge from a job's issue to its accesses other than program order, which the
  per-job reading drops), so `Bridge.racy_job` and `Bridge.not_wwFree_of_jobRace`: **two
  overlapping writes of two jobs, the later the first write of its job, race in the per-job
  candidate whatever synchronizes them** (`Bridge.JobRace`, decidable), for every option and
  async interleaving with the async clauses and a valid generic image. MojoProofTest/BridgeJob.lean
  evaluates it at the re-armed mbarrier kernel (a second copy of one destination after the wait on
  the first), which passes the existing check `WWOrd` and has `JobRace`: the per-job reading
  orders strictly less.
* `Sem.Kernel.ABulkOrdJ`: the kernel premise on the per-job image; `Sem.Kernel.ABulkOrdJ.ord`: it
  gives the existing one (`Sem.Kernel.ABulkOrd`). MojoProof/Bridge/JobFix.lean adds the issue's
  synchronization to the per-job reading (`Bridge.fixJ`) and proves that `ABulkOrdJ` gives its
  premise (`Sem.Kernel.ABulkOrdJ.fix`), which supersedes the per-job reading's kernel theorems.

Not proved: an order from a job's issue to its accesses in the per-job reading (JobFix.lean adds
it); `ABulkOrdJ` at any corpus kernel.
-/

namespace MojoProof.Bridge

open GPUCore GPUCore.PTX

/-- The interleaving `tr` with the thread of event `i` set to `θ i`: every other field of each
label, and the dependencies, kept. -/
def relab (tr : PTX.Interleaving) (θ : Fin tr.n → ℕ) : PTX.Interleaving :=
  ⟨tr.n, fun i => { tr.lab i with thread := θ i }, tr.dep, tr.sdep⟩

section relab

variable {tr : PTX.Interleaving} {θ : Fin tr.n → ℕ}
  (hθ : ∀ a b : Fin tr.n, ((relab tr θ).lab a).SameThread ((relab tr θ).lab b) →
    (tr.lab a).SameThread (tr.lab b))

include hθ

/-- Program order of the relabelled candidate is `tr`'s, for `θ` as `hθ`. -/
theorem po_relab {a b : Fin tr.n} (h : (relab tr θ).toCand.po a b) : tr.toCand.po a b :=
  ⟨h.1, hθ _ _ h.2⟩

/-- **The proxy-aware race check of the relabelled interleaving gives `tr`'s**, for every
interleaving and map `θ` as `hθ`: each synchronization path and program order pair of the
relabelled one is one of `tr`. -/
theorem wwOrd_of_relab (h : WWOrd (relab tr θ)) : WWOrd tr := by
  have sw {a b : Fin tr.n} (h : Sw1 (relab tr θ) a b) : Sw1 tr a b :=
    let ⟨x, y, hx, hs, hy⟩ := h
    ⟨x, y, hx.imp_right (po_relab hθ), hs, hy.imp_right (po_relab hθ)⟩
  intro w w' hlt hw hw' h1 h2
  obtain ⟨hv, hp, ho⟩ := h w w' hlt hw hw' h1 h2
  refine ⟨hv, hp, ?_⟩
  by_cases e : (tr.lab w).proxy = some .async
  · have e' : ((relab tr θ).lab w).proxy = some .async := e
    simp only [e, e', ↓reduceIte] at ho ⊢
    exact sw ho
  · have e' : ¬ ((relab tr θ).lab w).proxy = some .async := e
    simp only [e, e', ↓reduceIte] at ho ⊢
    exact ho.imp (po_relab hθ) sw

end relab

/-- The thread of event `i` of `t` in the per-job reading at `pt`. -/
def jobTh (pt : ℕ → ℕ) (t : AInterleaving) (i : Fin t.n) : ℕ := (jobEv pt (t.ev i)).label.thread

/-- `jobEv` changes at most the thread of a label. -/
theorem jobEv_label {pt : ℕ → ℕ} (e : AEv) :
    (jobEv pt e).label = { e.label with thread := (jobEv pt e).label.thread } := by
  cases e <;> rfl

/-- **The per-job image is the relabelled generic image**, read through any predicate, for every
async interleaving and map: `P` holds of `(atJob pt t).toTrace` exactly when it holds of
`relab t.toTrace (jobTh pt t)`. -/
theorem atJob_relab (pt : ℕ → ℕ) (t : AInterleaving) (P : PTX.Interleaving → Prop) :
    P (atJob pt t).toTrace ↔ P (relab t.toTrace (jobTh pt t)) := by
  have : (atJob pt t).toTrace = relab t.toTrace (jobTh pt t) := by
    have hl : (fun i => (jobEv pt (t.ev i)).label) =
        fun i => { (t.ev i).label with thread := jobTh pt t i } :=
      funext fun i => jobEv_label (t.ev i)
    show PTX.Interleaving.mk t.n (fun i => (jobEv pt (t.ev i)).label) t.dep t.sdep =
      PTX.Interleaving.mk t.n (fun i => { (t.ev i).label with thread := jobTh pt t i }) t.dep t.sdep
    rw [hl]
  rw [this]

section jobPt

variable {t : AInterleaving}

/-- **At `jobPt t` the per-job threads are one only where `t`'s are, and then of one job or of
none**, for every async interleaving with the async clauses (`po_atJobPt` either way round). -/
theorem sameThread_atJobPt (h : t.Clauses) {a b : Fin t.n}
    (hs : ((relab t.toTrace (jobTh (jobPt t) t)).lab a).SameThread
      ((relab t.toTrace (jobTh (jobPt t) t)).lab b)) :
    (t.toTrace.lab a).SameThread (t.toTrace.lab b) ∧ (t.ev a).job? = (t.ev b).job? := by
  have po {a b : Fin t.n} (hab : a < b)
      (hs : ((relab t.toTrace (jobTh (jobPt t) t)).lab a).SameThread
        ((relab t.toTrace (jobTh (jobPt t) t)).lab b)) :
      t.toTrace.toCand.po a b ∧ (t.ev a).job? = (t.ev b).job? := by
    refine po_atJobPt h ⟨hab, ?_⟩
    show (jobEv (jobPt t) (t.ev a)).label.tid = (jobEv (jobPt t) (t.ev b)).label.tid
    rw [jobEv_label (pt := jobPt t) (t.ev a), jobEv_label (pt := jobPt t) (t.ev b)]
    exact hs
  rcases lt_trichotomy a b with hab | rfl | hab
  · exact (po hab hs).imp_left (·.2)
  · exact ⟨rfl, rfl⟩
  · obtain ⟨h1, h2⟩ := po hab (Eq.symm hs)
    exact ⟨Eq.symm h1.2, h2.symm⟩

/-- **The per-job race check gives the existing one**, for every async interleaving with the async
clauses (`wwOrd_of_relab`). -/
theorem wwOrd_of_atJob (h : t.Clauses) (hr : WWOrd (atJob (jobPt t) t).toTrace) :
    WWOrd t.toTrace :=
  wwOrd_of_relab (fun _ _ hs => (sameThread_atJobPt h hs).1) ((atJob_relab _ _ WWOrd).1 hr)

/-- An event of a job is no barrier wait, for every async interleaving with `AccAsync`. -/
theorem kind_of_job (h : t.AccAsync) {i : Fin t.n} (hj : (t.ev i).job?.isSome) :
    (t.ev i).label.kind ≠ .barWait := by
  have hi := h i
  rcases e : t.ev i with l | ⟨j, mb, l⟩ | ⟨j, l⟩ | ⟨j, mb, tx, l⟩
  · simp [e, AEv.job?, AEv.acc?, AEv.tx?] at hj
  · simp [e, AEv.job?, AEv.acc?, AEv.tx?] at hj
  · rw [e] at hi
    rcases (hi rfl).1 with k | k | k <;> rw [k] <;> decide
  · simp [AEv.label]

/-- **In the per-job candidate every base causality path into an event of a weak job starts in
that job**, for every async interleaving with the async clauses, fence proxy reading and job `j`
all of whose events are weak: the last edge into such an event is program order of its
pseudo-thread (`sameThread_atJobPt`), as it is no `fence.sc`, barrier wait or acquire. -/
theorem base_job (h : t.Clauses) {fp : FenceProxy} {j : ℕ}
    (hw : ∀ i, (t.ev i).job? = some j → (t.ev i).label.sem = .weak) {a b : Fin t.n}
    (hb : (t.ev b).job? = some j)
    (hB : (relab t.toTrace (jobTh (jobPt t) t)).toCand.Base fp a b) : (t.ev a).job? = some j := by
  have step {c d : Fin t.n} (hd : (t.ev d).job? = some j)
      (hs : (relab t.toTrace (jobTh (jobPt t) t)).toCand.po c d ∨
        (relab t.toTrace (jobTh (jobPt t) t)).toCand.SW fp c d) : (t.ev c).job? = some j := by
    have hwd : (t.ev d).label.sem = .weak := hw d hd
    rcases hs with hs | ⟨_, hf, _⟩ | hs | ⟨_, _, _, ha, _⟩
    · exact (sameThread_atJobPt h hs.2).2.trans hd
    · exact absurd (hwd.symm.trans hf.2) (by decide)
    · exact absurd hs.2.1 (kind_of_job h.2.2.2.1 (by simp [hd]))
    · rcases ha.2.2.1 with e | e | e <;> exact absurd (hwd.symm.trans e) (by decide)
  induction hB with
  | single hs => exact step hb hs
  | tail _ hs ih => exact ih (step hb hs)

/-- Two overlapping writes `a < b` of `t` (of positive sizes), `b` the first write of its job `j`, `a` of no job or
another, every event of `j` weak (decidable): the pair `racy_job` reads as a race of the per-job
candidate. -/
def JobRace (t : AInterleaving) : Prop :=
  ∃ a b : Fin t.n, a < b ∧ (t.ev a).label.IsWrite ∧ (t.ev b).label.IsWrite ∧
    0 < (t.ev a).label.size ∧ 0 < (t.ev b).label.size ∧
    (t.ev a).label.addr < (t.ev b).label.addr + (t.ev b).label.size ∧
    (t.ev b).label.addr < (t.ev a).label.addr + (t.ev a).label.size ∧
    ((t.ev b).job?.any fun j => decide ((t.ev a).job? ≠ some j ∧
      (∀ i, (t.ev i).job? = some j → (t.ev i).label.sem = .weak) ∧
      ∀ z : Fin t.n, z < b → (t.ev z).job? = some j →
        ¬ ((t.ev z).label.kind = .write ∨ (t.ev z).label.kind = .rmw))) = true

/-- `JobRace` is decidable. -/
instance (t : AInterleaving) : Decidable (JobRace t) := by
  unfold JobRace PTX.Label.IsWrite; infer_instance

/-- **Two writes of two jobs race in the per-job candidate whatever synchronizes them**, for every
async interleaving with the async clauses and a valid generic image, fence proxy reading, shape
and events `a < b`, `b` the first write of its job `j`, `a` of no job or another, every event of
`j` weak: no causality path reaches `b` from outside `j` (`base_job`; an observation step into `j`
is from a write of `j`, a from-read or coherence step into `j` ends at a write of `j` before `b`),
none goes back in trace order (`Interleaving.cause_lt`), and two events of distinct pseudo-threads,
one weak, are not morally strong. -/
theorem racy_job (h : t.Clauses) (hv : t.toTrace.Valid) {fp : FenceProxy} {cs : CausalityShape}
    {j : ℕ} {a b : Fin t.n} (hab : a < b) (hb : (t.ev b).job? = some j) (ha : (t.ev a).job? ≠ some j)
    (hw : ∀ i, (t.ev i).job? = some j → (t.ev i).label.sem = .weak)
    (hf : ∀ z, z < b → (t.ev z).job? = some j → ¬ (t.ev z).label.IsWrite) :
    (relab t.toTrace (jobTh (jobPt t) t)).toCand.Racy fp cs a b := by
  have hv' : (relab t.toTrace (jobTh (jobPt t) t)).Valid := hv
  refine ⟨fun hc => ?_, fun hc => absurd (PTX.Interleaving.cause_lt hv' fp cs hc) (not_lt.2 hab.le),
    fun hm => ?_⟩
  · rcases hc with hc | ⟨z, hs, hc⟩
    · exact ha (base_job h hw hb hc.1)
    · have hz := base_job h hw hb hc.1
      have hzb : z < b := PTX.Interleaving.base_lt hv' fp hc.1
      rcases hs with hs | ⟨-, ℓ, hs, -⟩ | ⟨-, hs⟩
      · have obs {c d : Fin t.n} (hd : (t.ev d).job? = some j)
            (hs : (relab t.toTrace (jobTh (jobPt t) t)).toCand.MS fp c d ∧ ∃ ℓ,
              (relab t.toTrace (jobTh (jobPt t) t)).toCand.rf c d ℓ) :
            (t.ev c).job? = some j := by
          rcases hs.1.1 with e | e
          · exact (sameThread_atJobPt h e).2.trans hd
          · exact absurd (hw _ hd) e.2.1
        have key {d : Fin t.n} (hs : (relab t.toTrace (jobTh (jobPt t) t)).toCand.ObsOrd fp a d) :
            (t.ev d).job? = some j → (t.ev a).job? = some j := by
          induction hs with
          | single hs => exact fun hd => obs hd hs
          | tail _ hs ih => exact fun hd => ih (obs hd hs)
        exact ha (key hs hz)
      · exact hf z hzb hz hs
      · exact hf z hzb hz hs.2.2
  · rcases hm.1 with e | ⟨-, e, -⟩
    · exact ha ((sameThread_atJobPt h e).2.trans hb)
    · exact e (hw b hb)

/-- **Per-job race freedom fails at every `JobRace`**, for every option and async interleaving
with the async clauses and a valid generic image: the per-job image has two overlapping writes
that race (`racy_job`), so it is not `WWFree`, whatever the existing reading says. -/
theorem not_wwFree_of_jobRace (o : PTXOptions) (h : t.Clauses) (hv : t.toTrace.Valid)
    (hj : JobRace t) : ¬ WWFree o (atJob (jobPt t) t).toTrace := by
  intro hr
  have hr' := (atJob_relab _ _ (WWFree o)).1 hr
  obtain ⟨a, b, hab, hwa, hwb, sa, sb, h1, h2, hk⟩ := hj
  rcases e : (t.ev b).job? with _ | j
  · simp [e] at hk
  simp only [e, Option.any_some, decide_eq_true_eq] at hk
  obtain ⟨ha, hw, hf⟩ := hk
  obtain ⟨ℓ, l1, l2, l3, l4⟩ : ∃ ℓ, (t.ev a).label.addr ≤ ℓ ∧ ℓ < (t.ev a).label.addr +
      (t.ev a).label.size ∧ (t.ev b).label.addr ≤ ℓ ∧ ℓ < (t.ev b).label.addr + (t.ev b).label.size := by
    rcases le_total (t.ev a).label.addr (t.ev b).label.addr with e | e
    · exact ⟨_, e, by omega, le_refl _, by omega⟩
    · exact ⟨_, le_refl _, by omega, e, by omega⟩
  exact hr' a b ℓ hwa hwb ⟨ne_of_lt hab, ⟨.inr hwa, l1, l2⟩, ⟨.inr hwb, l3, l4⟩, .inl hwa⟩
    (racy_job h hv hab e ha hw hf)

end jobPt

end MojoProof.Bridge

namespace MojoProof.Sem

open LLVM Relation

/-- Kernel `fn` of `prog`, launched with `L` on arguments `args` and memory `m`, passes the
proxy-aware race check in the per-job reading: for every address choice `ch` and oracle that
`adm` admits, the launch starts and, at every choice of the elected lane, every state of every
logged run from `AGrid.init` of its grid with no objects and the empty log has an async
interleaving (`Bridge.ofBulk`) whose per-job image at its pseudo-threads (`Bridge.atJob`,
`Bridge.jobPt`) meets `Bridge.WWOrd` (decidable at each state). -/
def Kernel.ABulkOrdJ (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem)
    (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) : Prop :=
  ∀ ch oracle, adm ch oracle → ∃ g c, Grid.start prog fn L args m ch oracle = .ok (g, c) ∧
    ∀ pick x, ReflTransGen (AGrid.LBStep L c pick) (AGrid.init ⟨g, Objs.empty⟩, []) x →
      Bridge.WWOrd (Bridge.atJob (Bridge.jobPt (Bridge.ofBulk L x)) (Bridge.ofBulk L x)).toTrace

variable {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
  {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}

/-- **The per-job race check gives the existing one** (`Bridge.wwOrd_of_atJob` at each logged
state), for every program, kernel, launch, arguments, memory and admission. -/
theorem Kernel.ABulkOrdJ.ord (h : Kernel.ABulkOrdJ prog fn L args m adm) :
    Kernel.ABulkOrd prog fn L args m adm :=
  fun ch ω ha =>
    let ⟨g, c, hs, hS⟩ := h ch ω ha
    ⟨g, c, hs, fun pick x hx => Bridge.wwOrd_of_atJob (Bridge.ofBulk_clauses L x) (hS pick x hx)⟩

end MojoProof.Sem
