import MojoProof.Bridge.AsyncBulk

/-!
# The per-job pseudo-thread reading of the async proxy (B8581)

GPUCore's async clauses (GPUCore/PTXAsync.lean) give an access and a complete-tx of a bulk copy's
job the issuing thread (`AInterleaving.TxThread`), so the generic image's program order
(`Interleaving.toCand`'s `po`, trace order within one `Label.SameThread`) orders the accesses of
two copies one thread has in flight, which PTX ISA 9.5 §8.6 does not order. This module adds,
with no change to any GPUCore definition or statement, the reading in which the events of job
`j` belong to a pseudo-thread `pt j` of the issuing thread's CTA, cluster and GPU:

* `Bridge.jobEv pt e`, `Bridge.atJob pt t`: the event `e`, and each event of the async
  interleaving `t`, with the thread of an access or a complete-tx of job `j` set to `pt j`; every
  other field, event and dependency is kept.
* `Bridge.TxJob pt t`: an access and a complete-tx of job `j` carry the thread `pt j` and the
  CTA, cluster and GPU of `j`'s issue (the variant of `TxThread`). `Bridge.ClausesJ pt t`:
  `Issued`, `TxLast`, `TxMbar`, `AccAsync` and `TxJob pt`. `Bridge.AllowedJ o pt t`: `ClausesJ pt
  t` and PTX95's clauses (`Cand.Allowed o`) on the generic image, as `AInterleaving.Allowed` with
  `TxJob pt` for `TxThread`.

Theorems, for every async interleaving, pseudo-thread map and option:

* `Bridge.clausesJ_atJob`: **the existing clauses give the variant's at the relabelled
  interleaving**: `t.Clauses → (atJob pt t).ClausesJ pt`. The converse fails: `atJob pt t` does
  not meet `TxThread` once `pt j` is not the issuing thread (MojoProofTest/BridgeJob.lean).
* `Bridge.job_eq_of_po_atJob`, `Bridge.po_atJob`: for `pt` injective and off the threads of the
  events of no job, **the relabelled program order orders only two events of one job or two
  events of no job, and is inside the existing program order**: each order the per-job reading
  gives, `t`'s generic image gives too. So two accesses of two copies are not ordered by it.
* `Bridge.threadBound`, `Bridge.jobPt`, `Bridge.thread_lt_bound`, `Bridge.po_atJobPt`: the
  pseudo-thread of job `j` at `t` is `threadBound t + j`, one past the largest thread of `t`'s
  events plus `j`; it is injective and past every thread of `t`, so **at it, for every async
  interleaving with the async clauses, the per-job program order orders only events of one job or
  of no job and is inside the existing one, with no premise on the pseudo-threads**.
  `Bridge.ofBulk_po_atJob`: so at every logged state of every launch.
* `Bridge.tscJ`: T-SC in the variant: `ClausesJ pt t`, a valid generic image with no data race
  give `AllowedJ o pt t` (`tsc_ptx95`).
* `Bridge.ofBulk_clausesJ`: at every logged state of every launch, `atJob pt` of the async
  interleaving meets `ClausesJ pt` (`ofBulk_clauses`).

Not proved: any relation between PTX95's clauses on the two generic images (`Cand.Allowed o` of
`t.toTrace` and of `(atJob pt t).toTrace`), so neither `Allowed` gives `AllowedJ` nor the converse
in general; the bridge's race checks (`WWFree`, `WWOrd`) and `kernel_agrid_bulk` still read `t`.
Nor that one map fixed by the launch, such as the grid's thread count plus `j`, is past every
event's thread at every logged state: `jobPt t` depends on the interleaving `t`.
-/

namespace MojoProof.Bridge

open GPUCore GPUCore.PTX

/-- The event `e` with the thread of an access or a complete-tx of job `j` set to `pt j`; a
generic event and an issue are kept. -/
def jobEv (pt : ℕ → ℕ) : AEv → AEv
  | .acc j l => .acc j { l with thread := pt j }
  | .completeTx j mb tx l => .completeTx j mb tx { l with thread := pt j }
  | e => e

/-- The async interleaving `t` with each event relabelled by `jobEv pt` (the per-job
pseudo-thread reading); its dependencies are `t`'s. -/
def atJob (pt : ℕ → ℕ) (t : AInterleaving) : AInterleaving :=
  ⟨t.n, fun i => jobEv pt (t.ev i), t.dep, t.sdep⟩

/-- An access and a complete-tx of job `j` carry the thread `pt j` and the CTA, cluster and GPU
of `j`'s issue: `TxThread` with the per-job pseudo-thread for the issuing thread (a reading,
B8581). -/
def TxJob (pt : ℕ → ℕ) (t : AInterleaving) : Prop :=
  ∀ i k, ((t.ev i).job?.all fun j => (t.ev k).issued?.all fun p =>
    p.1 != j || decide ((t.ev i).label.tid =
      ((t.ev k).label.gpu, (t.ev k).label.cluster, (t.ev k).label.cta, pt j))) = true

/-- The async clauses of the per-job reading: `Issued`, `TxLast`, `TxMbar`, `AccAsync` and
`TxJob pt`. -/
def ClausesJ (pt : ℕ → ℕ) (t : AInterleaving) : Prop :=
  t.Issued ∧ t.TxLast ∧ t.TxMbar ∧ t.AccAsync ∧ TxJob pt t

/-- `t` is allowed at the option `o` in the per-job reading: `ClausesJ pt t` and PTX95's clauses
on its generic image. -/
def AllowedJ (o : PTXOptions) (pt : ℕ → ℕ) (t : AInterleaving) : Prop :=
  ClausesJ pt t ∧ t.toTrace.toCand.Allowed o

/-- `TxJob` is decidable. -/
instance (pt : ℕ → ℕ) (t : AInterleaving) : Decidable (TxJob pt t) := by
  unfold TxJob; infer_instance

/-- `ClausesJ` is decidable. -/
instance (pt : ℕ → ℕ) (t : AInterleaving) : Decidable (ClausesJ pt t) := by
  unfold ClausesJ; infer_instance

section

variable {pt : ℕ → ℕ}

/-- `jobEv` keeps the job and mbarrier of an issue. -/
theorem jobEv_issued (e : AEv) : (jobEv pt e).issued? = e.issued? := by
  cases e <;> rfl

/-- `jobEv` keeps the job of an access. -/
theorem jobEv_acc (e : AEv) : (jobEv pt e).acc? = e.acc? := by
  cases e <;> rfl

/-- `jobEv` keeps the job and mbarrier of a complete-tx. -/
theorem jobEv_tx (e : AEv) : (jobEv pt e).tx? = e.tx? := by
  cases e <;> rfl

/-- `jobEv` keeps the job of an access or a complete-tx. -/
theorem jobEv_job (e : AEv) : (jobEv pt e).job? = e.job? := by
  cases e <;> rfl

/-- `jobEv` keeps the kind of the label. -/
theorem jobEv_kind (e : AEv) : (jobEv pt e).label.kind = e.label.kind := by
  cases e <;> rfl

/-- `jobEv` keeps the proxy of the label. -/
theorem jobEv_proxy (e : AEv) : (jobEv pt e).label.proxy = e.label.proxy := by
  cases e <;> rfl

/-- The label of an event of job `j` under `jobEv` is its label with the thread `pt j`. -/
theorem jobEv_label_of_job {e : AEv} {j : ℕ} (h : e.job? = some j) :
    (jobEv pt e).label = { e.label with thread := pt j } := by
  cases e <;> simp_all [jobEv, AEv.label, AEv.job?, AEv.acc?, AEv.tx?]

/-- An event of no job is kept by `jobEv`. -/
theorem jobEv_of_none {e : AEv} (h : e.job? = none) : jobEv pt e = e := by
  cases e <;> simp_all [jobEv, AEv.job?, AEv.acc?, AEv.tx?]

/-- **The existing async clauses give the per-job ones at the relabelled interleaving**, for
every async interleaving and pseudo-thread map: `t.Clauses → (atJob pt t).ClausesJ pt`. -/
theorem clausesJ_atJob {t : AInterleaving} (h : t.Clauses) : ClausesJ pt (atJob pt t) := by
  obtain ⟨h1, h2, h3, h4, h5⟩ := h
  have ei : ∀ k, ((atJob pt t).ev k).issued? = (t.ev k).issued? := fun k => jobEv_issued _
  have ea : ∀ k, ((atJob pt t).ev k).acc? = (t.ev k).acc? := fun k => jobEv_acc _
  have et : ∀ k, ((atJob pt t).ev k).tx? = (t.ev k).tx? := fun k => jobEv_tx _
  have ej : ∀ k, ((atJob pt t).ev k).job? = (t.ev k).job? := fun k => jobEv_job _
  refine ⟨fun i => ?_, fun i k => ?_, fun i k => ?_, fun i hi => ?_, fun i k => ?_⟩
  · have := h1 i
    simp only [Option.all_eq_true, decide_eq_true_eq] at this ⊢
    simp only [ei, ej]
    exact this
  · have := h2 i k
    simp only [ea, et]
    exact this
  · have := h3 i k
    simp only [ei, et]
    exact this
  · have hk : ((atJob pt t).ev i).label.kind = (t.ev i).label.kind := jobEv_kind _
    have hp : ((atJob pt t).ev i).label.proxy = (t.ev i).label.proxy := jobEv_proxy _
    rw [ea] at hi
    rw [hk, hp]
    exact h4 i hi
  · have h5 := h5 i k
    rw [ej, ei]
    rcases hj : (t.ev i).job? with _ | j
    · rfl
    rcases hk : (t.ev k).issued? with _ | ⟨j', mb⟩
    · rfl
    rw [hj, hk] at h5
    simp only [Option.all_some, Bool.or_eq_true, bne_iff_ne, ne_eq, decide_eq_true_eq] at h5 ⊢
    rcases h5 with h5 | h5
    · exact .inl h5
    · right
      have hk' : ((atJob pt t).ev k).label = (t.ev k).label := by
        show (jobEv pt (t.ev k)).label = _
        rcases e : t.ev k <;> simp_all [AEv.issued?, jobEv]
      have hi' : ((atJob pt t).ev i).label = { (t.ev i).label with thread := pt j } :=
        jobEv_label_of_job hj
      simp only [Label.tid, Prod.mk.injEq] at h5
      simp only [hk', hi', Label.tid, h5.1, h5.2.1, h5.2.2.1]

/-- **The per-job program order orders only events of one job, or of no job**, for every async
interleaving with the async clauses and every injective pseudo-thread map whose threads no event
of no job has: two events in the relabelled program order have the same job (`AEv.job?`). -/
theorem job_eq_of_po_atJob {t : AInterleaving} (hpt : Function.Injective pt)
    (hr : ∀ i j, (t.ev i).job? = none → (t.ev i).label.thread ≠ pt j) {a b : Fin t.n}
    (hab : (atJob pt t).toTrace.toCand.po a b) : (t.ev a).job? = (t.ev b).job? := by
  have hs : (jobEv pt (t.ev a)).label.tid = (jobEv pt (t.ev b)).label.tid := hab.2
  rcases ha : (t.ev a).job? with _ | j <;> rcases hb : (t.ev b).job? with _ | j'
  · rfl
  · rw [jobEv_of_none ha, jobEv_label_of_job hb] at hs
    simp only [Label.tid, Prod.mk.injEq] at hs
    exact absurd hs.2.2.2 (hr a j' ha)
  · rw [jobEv_label_of_job ha, jobEv_of_none hb] at hs
    simp only [Label.tid, Prod.mk.injEq] at hs
    exact absurd hs.2.2.2.symm (hr b j hb)
  · rw [jobEv_label_of_job ha, jobEv_label_of_job hb] at hs
    simp only [Label.tid, Prod.mk.injEq] at hs
    rw [hpt hs.2.2.2]

/-- **The per-job program order is inside the existing one**, for every async interleaving with
the async clauses and every injective pseudo-thread map whose threads no event of no job has:
each pair the relabelled generic image orders in program order, `t`'s generic image orders too
(`job_eq_of_po_atJob`; two events of one job carry its issue's thread, `TxThread`). -/
theorem po_atJob {t : AInterleaving} (h : t.Clauses) (hpt : Function.Injective pt)
    (hr : ∀ i j, (t.ev i).job? = none → (t.ev i).label.thread ≠ pt j) {a b : Fin t.n}
    (hab : (atJob pt t).toTrace.toCand.po a b) : t.toTrace.toCand.po a b := by
  refine ⟨hab.1, ?_⟩
  have he := job_eq_of_po_atJob hpt hr hab
  have hs : (jobEv pt (t.ev a)).label.tid = (jobEv pt (t.ev b)).label.tid := hab.2
  show (t.ev a).label.tid = (t.ev b).label.tid
  rcases ha : (t.ev a).job? with _ | j
  · rw [jobEv_of_none ha, jobEv_of_none (he ▸ ha)] at hs
    exact hs
  · have hb : (t.ev b).job? = some j := he ▸ ha
    have hi := h.1 a
    rw [ha] at hi
    simp only [Option.all_some, decide_eq_true_eq] at hi
    obtain ⟨k, -, hk⟩ := hi
    rcases hk' : (t.ev k).issued? with _ | ⟨j', mb⟩
    · simp [hk'] at hk
    simp only [hk', Option.map_some, Option.some.injEq] at hk
    subst hk
    have tid_of {c : Fin t.n} (hc : (t.ev c).job? = some j') :
        (t.ev c).label.tid = (t.ev k).label.tid := by
      have h5 := h.2.2.2.2 c k
      rw [hc, hk'] at h5
      simpa using h5
    rw [tid_of ha, tid_of hb]

/-- **T-SC in the per-job reading**, for every option, pseudo-thread map and async interleaving:
one that satisfies `ClausesJ pt`, whose generic image is valid and has no data race, is
`AllowedJ o pt` (`tsc_ptx95`). -/
theorem tscJ (o : PTXOptions) {t : AInterleaving} (hc : ClausesJ pt t) (hw : t.toTrace.Valid)
    (hr : ¬ t.toTrace.toCand.DataRace o.fenceProxy o.causality) : AllowedJ o pt t :=
  ⟨hc, tsc_ptx95 o hw hr⟩

/-- **Every logged state's async interleaving meets the per-job clauses once relabelled**, for
every launch, logged state and pseudo-thread map (`ofBulk_clauses`, `clausesJ_atJob`). -/
theorem ofBulk_clausesJ (L : Sem.Launch) (x : Sem.AGrid × List Sem.AGrid.AItem) :
    ClausesJ pt (atJob pt (ofBulk L x)) :=
  clausesJ_atJob (ofBulk_clauses L x)

/-- One past the largest thread of an event of `t`: a thread no event of `t` has, nor any
larger one. -/
def threadBound (t : AInterleaving) : ℕ :=
  (List.ofFn fun i => (t.ev i).label.thread).foldr max 0 + 1

/-- The pseudo-thread of job `j` at `t`: `threadBound t + j`, past every thread of `t`'s events
and distinct for distinct jobs. -/
def jobPt (t : AInterleaving) (j : ℕ) : ℕ := threadBound t + j

/-- Every event's thread is below `threadBound`, for every async interleaving. -/
theorem thread_lt_bound (t : AInterleaving) (i : Fin t.n) :
    (t.ev i).label.thread < threadBound t := by
  have key : ∀ (l : List ℕ) (x : ℕ), x ∈ l → x ≤ l.foldr max 0 := by
    intro l x hx
    induction l with
    | nil => cases hx
    | cons y l ih =>
      rcases List.mem_cons.mp hx with rfl | hx
      · exact le_max_left _ _
      · exact (ih hx).trans (le_max_right _ _)
  exact Nat.lt_succ_of_le (key _ _ (by simp))

/-- **At `jobPt t` the per-job program order orders only events of one job, or of no job, and is
inside the existing program order**, for every async interleaving with the async clauses, with no
premise on the pseudo-threads (`jobPt t` is injective and past every thread of `t`,
`thread_lt_bound`; `po_atJob`, `job_eq_of_po_atJob`). So it orders no access of one bulk copy
before an access of another. -/
theorem po_atJobPt {t : AInterleaving} (h : t.Clauses) {a b : Fin t.n}
    (hab : (atJob (jobPt t) t).toTrace.toCand.po a b) :
    t.toTrace.toCand.po a b ∧ (t.ev a).job? = (t.ev b).job? := by
  have hpt : Function.Injective (jobPt t) := fun j j' e => by
    simpa [jobPt] using e
  have hr : ∀ i j, (t.ev i).job? = none → (t.ev i).label.thread ≠ jobPt t j :=
    fun i j _ e => by
      have := thread_lt_bound t i
      simp only [jobPt] at e
      omega
  exact ⟨po_atJob h hpt hr hab, job_eq_of_po_atJob hpt hr hab⟩

/-- **At every logged state the per-job program order never orders two copies' accesses**, for
every launch and logged state, at the pseudo-threads `jobPt` of the state's async interleaving:
two of its events in the relabelled program order have the same job, or none, and are in the
existing program order (`po_atJobPt`, `ofBulk_clauses`). -/
theorem ofBulk_po_atJob (L : Sem.Launch) (x : Sem.AGrid × List Sem.AGrid.AItem)
    {a b : Fin (ofBulk L x).n}
    (hab : (atJob (jobPt (ofBulk L x)) (ofBulk L x)).toTrace.toCand.po a b) :
    (ofBulk L x).toTrace.toCand.po a b ∧ ((ofBulk L x).ev a).job? = ((ofBulk L x).ev b).job? :=
  po_atJobPt (ofBulk_clauses L x) hab

end

end MojoProof.Bridge
