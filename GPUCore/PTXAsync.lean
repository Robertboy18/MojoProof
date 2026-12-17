module

public import GPUCore.PTXLaws

/-!
# The async proxy of PTX ISA 9.5 over interleavings

BUGS.md B8400's first layer: the events PTX ISA 9.5 adds for the async proxy, beside the generic
events of GPUCore/PTX95.lean, over interleavings (`PTX.Interleaving`, GPUCore/PTXLaws.lean). This
module only adds definitions; no definition or statement of PTX95.lean or PTXLaws.lean changes.

* `PTX.AEv`: an event of an async interleaving: a generic event (`AEv.gen`, a PTX95 label), the
  issue of an async-proxy job by a thread (`AEv.issue`: a `cp.async.bulk`, PTX ISA 9.5
  §9.7.10.28.4, whose completion an mbarrier of §9.7.15.16 tracks), an access of a job through the
  async proxy (`AEv.acc`, §8.6), and a job's complete-tx on its mbarrier (`AEv.completeTx`,
  §9.7.15.16's tx-count).
* `PTX.AEv.label`: the PTX95 label of each event. A complete-tx is read as an arrive at its
  mbarrier (`Label.bar`), by the issuing thread, at the phase it completes in (`Label.phase`), so
  that R-BAR-PHASE's synchronization (`Cand.BarSW`) orders it before every wait of that phase: the
  phase of an mbarrier completes only once its tx-count is zero (§9.7.15.16), that is after every
  complete-tx of the phase. The mbarrier phases are the phases of these labels; there is no
  separate phase event. A reading (docs/TRUST.md, GPUCore: the async-proxy reading).
* `PTX.AInterleaving`: an interleaving of such events; `AInterleaving.toTrace`, its generic image
  (each event's label, the same dependencies); `AInterleaving.ofTrace`, a PTX95 interleaving as one
  with no async event.
* The clauses of the async proxy, each a reading of §9.7.10.28.4 and §9.7.15.16 (docs/TRUST.md,
  GPUCore: the async-proxy reading):
  `AInterleaving.Issued` (every access and complete-tx of a job follows the job's issue),
  `AInterleaving.TxLast` (a job's complete-tx follows each of its accesses: the copy signals its
  completion after its writes are performed), `AInterleaving.TxMbar` (a job's complete-tx is on the
  mbarrier its issue names), `AInterleaving.AccAsync` (an access of a job is a memory access through
  the async proxy) and `AInterleaving.TxThread` (an access and a complete-tx of a job carry the
  issuing thread's thread, CTA, cluster and GPU). `AInterleaving.Clauses`, all five;
  `AInterleaving.Allowed o`, the clauses and PTX95's (`Cand.Allowed o`) on the generic image.

Theorems, for every async interleaving and every option:

* `PTX.AInterleaving.toTrace_ofTrace`: the generic image of `ofTrace tr` is `tr`, for every
  interleaving.
* `PTX.AInterleaving.clauses_of_gen`: an interleaving with no async event (every event `AEv.gen`)
  satisfies every async clause; `PTX.AInterleaving.allowed_iff_of_gen`: so it is `Allowed o`
  exactly when its generic image satisfies PTX95's clauses, and `PTX.AInterleaving.allowed_ofTrace`:
  `ofTrace tr` is `Allowed o` exactly when `tr`'s candidate is (the PTX95 candidate as a
  corollary: an execution with no async event is exactly a PTX95 one).
* `PTX.AInterleaving.tsc`: T-SC with the async proxy: an interleaving satisfying the async clauses
  whose generic image is valid (`Interleaving.Valid`) and has no data race is `Allowed o`
  (`tsc_ptx95`).

GPUCoreTest/PTXAsync.lean has the instances: a bulk copy landing a byte that another thread of the
CTA reads after its mbarrier wait, which satisfies the clauses, and its mutants (the complete-tx
before the landing, on another mbarrier, the landing through the generic proxy, with no issue, by
another thread), which do not, and the PTX95 corollary at an interleaving of GPUCoreTest/PTX95.lean.
Not here (B8400's next layers): the map of MojoProof's bulk landings
(`MojoProof.Sem.AGrid.landBulk`) to these events; expect-tx and the arrival count of an mbarrier
phase; `fence.proxy.async`.
-/

@[expose] public section

namespace GPUCore.PTX

/-- The events of an async interleaving (PTX ISA 9.5 §8.6, §9.7.10.28.4 and §9.7.15.16): a generic
event with its PTX95 label; the issue of the async-proxy job `job` by a thread, whose completion
the mbarrier `mb` tracks, labelled with the issuing instruction's label in its thread; an access of
the job `job` through the async proxy, labelled with its bytes; and the job's complete-tx of `tx`
bytes on the mbarrier `mb`, labelled with the issuing thread and the phase it completes in. -/
inductive AEv where
  /-- A generic event, with its label. -/
  | gen (l : Label)
  /-- The issue of the job `job`, tracked by the mbarrier `mb`. -/
  | issue (job mb : ℕ) (l : Label)
  /-- An access of the job `job` through the async proxy. -/
  | acc (job : ℕ) (l : Label)
  /-- The complete-tx of `tx` bytes of the job `job` on the mbarrier `mb`. -/
  | completeTx (job mb tx : ℕ) (l : Label)
  deriving DecidableEq

namespace AEv

/-- The PTX95 label of an event (docs/TRUST.md, GPUCore: the async-proxy reading): a generic
event's, an issue's and an access's own label, and for a complete-tx on `mb` its label as an
arrive at the barrier `mb` (`Kind.barArrive`, `Label.bar`), at the label's thread and phase. -/
def label : AEv → Label
  | gen l | issue _ _ l | acc _ l => l
  | completeTx _ mb _ l => { l with kind := .barArrive, bar := mb }

/-- The job and mbarrier of an issue. -/
def issued? : AEv → Option (ℕ × ℕ)
  | issue j mb _ => some (j, mb)
  | _ => none

/-- The job of an access. -/
def acc? : AEv → Option ℕ
  | acc j _ => some j
  | _ => none

/-- The job and mbarrier of a complete-tx. -/
def tx? : AEv → Option (ℕ × ℕ)
  | completeTx j mb _ _ => some (j, mb)
  | _ => none

/-- The job of an access or a complete-tx. -/
def job? (e : AEv) : Option ℕ := e.acc? <|> e.tx?.map Prod.fst

/-- `e` is a generic event. -/
def IsGen (e : AEv) : Prop := ∃ l, e = gen l

end AEv

/-- An interleaving with async-proxy events (PTX ISA 9.5 §8.6): `n` events in trace order, each an
`AEv`, and the syntactic and semantic dependency relations between them. -/
structure AInterleaving where
  /-- The number of events. -/
  n : ℕ
  /-- Each event, in trace order. -/
  ev : Fin n → AEv
  /-- The syntactic dependency relation. -/
  dep : Fin n → Fin n → Prop
  /-- The semantic dependency relation. -/
  sdep : Fin n → Fin n → Prop

namespace AInterleaving

variable (t : AInterleaving)

/-- The generic image of `t`: the interleaving of the events' labels (`AEv.label`), with `t`'s
dependencies. -/
def toTrace : Interleaving := ⟨t.n, fun i => (t.ev i).label, t.dep, t.sdep⟩

/-- The interleaving `tr` as an async interleaving with no async event. -/
def ofTrace (tr : Interleaving) : AInterleaving := ⟨tr.n, fun i => .gen (tr.lab i), tr.dep, tr.sdep⟩

/-- Every access and complete-tx of a job follows an issue of that job in trace order (PTX ISA 9.5
§9.7.10.28.4: a job's accesses are those of the copy the thread issues; a reading). -/
def Issued : Prop :=
  ∀ i, ((t.ev i).job?.all fun j =>
    decide (∃ k, k < i ∧ (t.ev k).issued?.map Prod.fst = some j)) = true

/-- A job's complete-tx follows each of its accesses (§9.7.15.16: the copy signals its completion
on the mbarrier once its writes are performed; a reading). -/
def TxLast : Prop :=
  ∀ i k, ((t.ev i).acc?.all fun j => (t.ev k).tx?.all fun p => p.1 != j || decide (i < k)) = true

/-- A job's complete-tx is on the mbarrier its issue names (§9.7.10.28.4's `.mbarrier::complete_tx`
operand; a reading). -/
def TxMbar : Prop :=
  ∀ i k, ((t.ev i).issued?.all fun p => (t.ev k).tx?.all fun q => q.1 != p.1 || q.2 == p.2) = true

/-- An access of a job is a memory access (a read, a write or a read-modify-write, `Label.IsMem`)
through the async proxy (§8.6; a reading). -/
def AccAsync : Prop :=
  ∀ i, (t.ev i).acc?.isSome = true → ((t.ev i).label.kind = .read ∨ (t.ev i).label.kind = .write ∨
    (t.ev i).label.kind = .rmw) ∧ (t.ev i).label.proxy = some .async

/-- An access and a complete-tx of a job carry the thread, CTA, cluster and GPU of the job's
issue (`Label.SameThread`), so that an access precedes the complete-tx after it in program order
(a reading). -/
def TxThread : Prop :=
  ∀ i k, ((t.ev i).job?.all fun j => (t.ev k).issued?.all fun p =>
    p.1 != j || decide ((t.ev i).label.tid = (t.ev k).label.tid)) = true

/-- The async clauses of `t`: `Issued`, `TxLast`, `TxMbar`, `AccAsync` and `TxThread`. -/
def Clauses : Prop := t.Issued ∧ t.TxLast ∧ t.TxMbar ∧ t.AccAsync ∧ t.TxThread

/-- `Issued` is decidable: a statement over the finitely many events of `t`. -/
instance : Decidable t.Issued := by unfold Issued; infer_instance

/-- `TxLast` is decidable. -/
instance : Decidable t.TxLast := by unfold TxLast; infer_instance

/-- `TxMbar` is decidable. -/
instance : Decidable t.TxMbar := by unfold TxMbar; infer_instance

/-- `AccAsync` is decidable. -/
instance : Decidable t.AccAsync := by unfold AccAsync; infer_instance

/-- `TxThread` is decidable. -/
instance : Decidable t.TxThread := by unfold TxThread; infer_instance

/-- The async clauses are decidable. -/
instance : Decidable t.Clauses := by unfold Clauses; infer_instance

/-- `t` is allowed at the option `o`: its async clauses hold and its generic image's candidate
satisfies PTX95's clauses (`Cand.Allowed o`). -/
def Allowed (o : PTXOptions) : Prop := t.Clauses ∧ t.toTrace.toCand.Allowed o

/-- **The generic image of `ofTrace tr` is `tr`**, for every interleaving. -/
@[stratum U]
theorem toTrace_ofTrace (tr : Interleaving) : (ofTrace tr).toTrace = tr := rfl

/-- **An interleaving with no async event satisfies every async clause**, for every async
interleaving all of whose events are generic (`AEv.IsGen`). -/
@[stratum U]
theorem clauses_of_gen (h : ∀ i, (t.ev i).IsGen) : t.Clauses := by
  have hj : ∀ i, (t.ev i).job? = none ∧ (t.ev i).acc? = none ∧ (t.ev i).issued? = none :=
    fun i => by
      obtain ⟨l, e⟩ := h i; simp [e, AEv.job?, AEv.acc?, AEv.tx?, AEv.issued?]
  refine ⟨fun i => ?_, fun i _ => ?_, fun i _ => ?_, fun i => ?_, fun i _ => ?_⟩ <;>
    simp [(hj i).1, (hj i).2.1, (hj i).2.2]

/-- **With no async event, `Allowed` is PTX95's clauses on the generic image**, for every option
and every async interleaving all of whose events are generic. -/
@[stratum U]
theorem allowed_iff_of_gen (o : PTXOptions) (h : ∀ i, (t.ev i).IsGen) :
    t.Allowed o ↔ t.toTrace.toCand.Allowed o :=
  and_iff_right (t.clauses_of_gen h)

/-- **The PTX95 candidate is the async one with no async event** (B8400), for every option and
interleaving: `ofTrace tr` is `Allowed o` exactly when `tr`'s candidate satisfies PTX95's
clauses. -/
@[stratum U]
theorem allowed_ofTrace (o : PTXOptions) (tr : Interleaving) :
    (ofTrace tr).Allowed o ↔ tr.toCand.Allowed o :=
  (ofTrace tr).allowed_iff_of_gen o fun _ => ⟨_, rfl⟩

/-- **T-SC with the async proxy**, for every option and async interleaving: one that satisfies the
async clauses, whose generic image is valid (`Interleaving.Valid`) and has no data race, is
`Allowed o` (`tsc_ptx95`). -/
@[stratum U]
theorem tsc (o : PTXOptions) (hc : t.Clauses) (hw : t.toTrace.Valid)
    (hr : ¬ t.toTrace.toCand.DataRace o.fenceProxy o.causality) : t.Allowed o :=
  ⟨hc, tsc_ptx95 o hw hr⟩

end AInterleaving

end GPUCore.PTX
