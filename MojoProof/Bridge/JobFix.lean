import MojoProof.Bridge.JobRace

/-!
# The per-job reading with the issue's synchronization (B8820)

MojoProof/Bridge/JobRace.lean shows that the per-job image `atJob (jobPt t) t` has no edge from a
job's issue to its accesses, so a kernel that copies twice into one destination races there
whatever its issuing thread waits for (`Bridge.not_wwFree_of_jobRace`). This module adds the
edge: an arrive by the issuing thread at the issue, and a wait of the job's pseudo-thread on an
object of that issue alone right after it, before the job's events. No GPUCore definition or
statement changes.

* `Bridge.fixJ t`: the fixed per-job image of `t`, of `2 * t.n` events. Event `2 * i` is `t`'s
  event `i` with the thread of a job's event set to its pseudo-thread (`jobEv (jobPt t)`), and an
  issue relabelled as an arrive (`Bridge.arriveL`) of the issuing thread on the barrier
  `barBound t + i` (past every barrier of `t`) at phase 0. Event `2 * i + 1` is, after an issue
  of job `j`, the wait (`Bridge.waitL`) of `j`'s pseudo-thread on that barrier and phase, in the
  issue's CTA, and otherwise a weak fence of the thread of event `2 * i` (`Bridge.nopL`). Event
  `x` reads `t`'s dependencies at `x / 2`.
* `Bridge.fixJ_valid`: **the fixed image is valid when `t`'s generic image is**, for every async
  interleaving: each wait follows every arrive it synchronizes with. No clause is needed: the
  new barrier is one issue's.
* `Bridge.path_wait`, `Bridge.path_issue`, `Bridge.base_issue`: **the issuing thread's program
  order before the issue reaches the copy's events**: for every async interleaving with
  `TxThread`, an issue's arrive, and an event of no job of the issuing thread before the issue,
  precede in base causality of the fixed image each event of the issue's job after it (arrive,
  wait, then the pseudo-thread's program order).
* `Bridge.thread_of_job`, `Bridge.not_po_jobs`: **two copies in flight are still not in program
  order**: an event of job `j` in the fixed image is of the pseudo-thread `jobPt t j`, so events
  of two distinct jobs are never in program order.
* `Bridge.Step1`, `Bridge.reach`, `Bridge.WWOrdT`: a decidable race check on any interleaving:
  every two overlapping writes in trace order are of one view and proxy and the second is reached
  from the first by program order and barrier synchronizations (`Cand.BarSW`), in at most
  `n + 1` steps. `Bridge.path_of_reach`, `Bridge.base_of_path`: a reached event is in base causality
  in one CTA. `Bridge.wwFree_of_ordT`: **the check gives `WWFree`**, for every interleaving and
  option; `Bridge.fixJ_allowed`: so the fixed image is `Cand.Allowed` (`tsc_ww`).
  `Bridge.reach_of_path`: at a valid interleaving `reach` finds every event of the closure, so
  `WWOrdT` is exactly the check that the pairs are in it.
* `Bridge.ordT_of_issue`: **the fixed check holds when every write overlapping a later write is
  ordered before it, or before the issue of the later write's job**, in the fixed image, for
  every async interleaving with `TxThread` and a valid generic image (the precise form of the
  transfer).
* `Bridge.clausesJ_fixJ`: **the fixed image meets the per-job clauses** (`ClausesJ` at
  `jobPt t`) for every async interleaving with the async clauses (`Bridge.issued_fixJ`,
  `Bridge.txLast_fixJ`, `Bridge.txMbar_fixJ`, `Bridge.accAsync_fixJ`, `Bridge.txJob_fixJ`), so
  `Bridge.allowedJ_fixJ`: passing `WWOrdT`, it is `AllowedJ`.
* `Bridge.ordT_of_ordJ`: **the old per-job check (`WWOrd` of `atJob (jobPt t) t`) gives the
  fixed one** for every async interleaving with a valid generic image and `Bridge.IssueFence` (no
  issue is labelled as a barrier arrive or wait), through `Bridge.path_of_ord1J`.
  `Bridge.issueFence_ofBulk`: **`IssueFence` holds at the async interleaving of every logged
  state**, for every launch, with no premise on the run: an issue comes only from `insOf`, as a
  weak fence of its thread (`Bridge.cands_fence`, `Bridge.mem_build`).
* `Sem.Kernel.ABulkOrdF`: the kernel premise on the fixed image; `Bridge.kernel_agrid_bulkF`:
  **for every program, kernel, launch, arguments, memory and admission with `ABulkOrdF`, the
  fixed image of every logged state's async interleaving is `AllowedJ` at every option**.
  `Sem.Kernel.ABulkOrdJ.fix`: **the per-job premise gives it** (`ordT_of_ordJ` at
  `issueFence_ofBulk`), for every program, kernel, launch, arguments, memory and admission, so
  the fixed reading supersedes the old one.

MojoProofTest/BridgeJob.lean evaluates `WWOrdT` of the fixed image: the re-armed mbarrier kernel
(a second copy of one destination after the wait on the first), which fails the per-job check of
JobRace.lean, passes it; two copies of one destination in flight at once fail it.

MojoProofTest/BridgeJob.lean also has the counterexample to a transfer from `WWOrd` of `t` alone
(`transferCheck`): two copies in flight, the issuing thread's wait on the first's mbarrier between
the two landings. `WWOrd` of `t` orders the landings through that wait, but the second job's
pseudo-thread starts at its issue, before the wait, so the fixed check fails.

Not proved: a race freedom statement on `t` itself from the fixed image's; that the counterexample's
landing order is reachable at a kernel; `ABulkOrdF` at any corpus kernel.
-/

namespace MojoProof.Bridge

open GPUCore GPUCore.PTX Relation

/-- Past every barrier of an event label of `t`: one more than their sum. -/
def barBound (t : AInterleaving) : ℕ :=
  (List.ofFn fun i => (t.ev i).label.bar).sum + 1

/-- Every event's barrier is below `barBound`, for every async interleaving. -/
theorem bar_lt_bound (t : AInterleaving) (i : Fin t.n) : (t.ev i).label.bar < barBound t :=
  Nat.lt_succ_of_le (List.le_sum_of_mem ((List.mem_ofFn ..).2 ⟨i, rfl⟩))

/-- The issue at event `k` as an arrive of its thread on the barrier `barBound t + k`, phase 0. -/
def arriveL (t : AInterleaving) (k : ℕ) (l : Label) : Label :=
  { l with kind := .barArrive, bar := barBound t + k, phase := 0 }

/-- The wait of job `j`'s pseudo-thread on the barrier of the issue at event `k`, phase 0, in the
issue's CTA. -/
def waitL (t : AInterleaving) (k j : ℕ) (l : Label) : Label :=
  { l with kind := .barWait, thread := jobPt t j, bar := barBound t + k, phase := 0 }

/-- A weak fence of the thread of `l`, of no proxy. -/
def nopL (l : Label) : Label := { l with kind := .fence, sem := .weak, proxy := none }

/-- An event of no issue, relabelled by `jobEv (jobPt t)`, and a weak fence of its thread. -/
def keep (t : AInterleaving) (e : AEv) : AEv × AEv :=
  (jobEv (jobPt t) e, .gen (nopL (jobEv (jobPt t) e).label))

/-- The two events of the fixed image for `t`'s event `e` at index `k`: an issue as its arrive
and the wait of its job's pseudo-thread, any other event as `keep`. -/
def fixEv (t : AInterleaving) (k : ℕ) : AEv → AEv × AEv
  | .issue j mb l => (.issue j mb (arriveL t k l), .gen (waitL t k j l))
  | .gen l => keep t (.gen l)
  | .acc j l => keep t (.acc j l)
  | .completeTx j mb tx l => keep t (.completeTx j mb tx l)

/-- The first of a pair at `0`, the second otherwise. -/
def sel (p : AEv × AEv) : ℕ → AEv
  | 0 => p.1
  | _ + 1 => p.2

/-- The fixed per-job image of `t` (B8820): `fixEv` of `t`'s event `x / 2`, its first event at
even `x`, its second at odd `x`; the dependencies of `t` at `x / 2`. -/
def fixJ (t : AInterleaving) : AInterleaving where
  n := 2 * t.n
  ev x := sel (fixEv t (x.1 / 2) (t.ev ⟨x.1 / 2, by have := x.2; omega⟩)) (x.1 % 2)
  dep x y := t.dep ⟨x.1 / 2, by have := x.2; omega⟩ ⟨y.1 / 2, by have := y.2; omega⟩
  sdep x y := t.sdep ⟨x.1 / 2, by have := x.2; omega⟩ ⟨y.1 / 2, by have := y.2; omega⟩

/-- The event of `t` that the event `x` of the fixed image reads. -/
def hf (t : AInterleaving) (x : Fin (fixJ t).n) : Fin t.n :=
  ⟨x.1 / 2, by have := x.2; show x.1 / 2 < t.n; change x.1 < 2 * t.n at this; omega⟩

/-- The first event of the fixed image for `t`'s event `x`. -/
def dbl {t : AInterleaving} (x : Fin t.n) : Fin (fixJ t).n :=
  ⟨2 * x.1, by have := x.2; show 2 * x.1 < 2 * t.n; omega⟩

/-- The second event of the fixed image for `t`'s event `x`. -/
def dbl1 {t : AInterleaving} (x : Fin t.n) : Fin (fixJ t).n :=
  ⟨2 * x.1 + 1, by have := x.2; show 2 * x.1 + 1 < 2 * t.n; omega⟩

/-- Each event of the fixed image is the first or the second of `fixEv` at `x / 2`. -/
theorem fix_ev_cases (t : AInterleaving) (x : Fin (fixJ t).n) :
    (x.1 % 2 = 0 ∧ (fixJ t).ev x = (fixEv t (x.1 / 2) (t.ev (hf t x))).1) ∨
      (x.1 % 2 = 1 ∧ (fixJ t).ev x = (fixEv t (x.1 / 2) (t.ev (hf t x))).2) := by
  have hev : (fixJ t).ev x = sel (fixEv t (x.1 / 2) (t.ev (hf t x))) (x.1 % 2) := rfl
  rcases Nat.mod_two_eq_zero_or_one x.1 with h | h <;> rw [h] at hev
  · exact .inl ⟨h, hev⟩
  · exact .inr ⟨h, hev⟩

/-- The first event of the fixed image for `t`'s event `x` is `fixEv`'s first. -/
theorem fix_even (t : AInterleaving) (x : Fin t.n) :
    (fixJ t).ev (dbl x) = (fixEv t x.1 (t.ev x)).1 := by
  have h1 : hf t (dbl x) = x := Fin.ext (show 2 * x.1 / 2 = x.1 by omega)
  have h2 : (dbl x).1 / 2 = x.1 := show 2 * x.1 / 2 = x.1 by omega
  rcases fix_ev_cases t (dbl x) with ⟨-, h⟩ | ⟨h, -⟩
  · rw [h, h1, h2]
  · exact absurd h (show ¬ 2 * x.1 % 2 = 1 by omega)

/-- The second event of the fixed image for `t`'s event `x` is `fixEv`'s second. -/
theorem fix_odd (t : AInterleaving) (x : Fin t.n) :
    (fixJ t).ev (dbl1 x) = (fixEv t x.1 (t.ev x)).2 := by
  have h1 : hf t (dbl1 x) = x := Fin.ext (show (2 * x.1 + 1) / 2 = x.1 by omega)
  have h2 : (dbl1 x).1 / 2 = x.1 := show (2 * x.1 + 1) / 2 = x.1 by omega
  rcases fix_ev_cases t (dbl1 x) with ⟨h, -⟩ | ⟨-, h⟩
  · exact absurd h (show ¬ (2 * x.1 + 1) % 2 = 0 by omega)
  · rw [h, h1, h2]

/-- The label of each event of the fixed image: an issue's arrive, an event of no issue with its
thread set, an issue's wait, or a fence. -/
theorem fix_cases (t : AInterleaving) (x : Fin (fixJ t).n) :
    (x.1 % 2 = 0 ∧ ∃ j mb l, t.ev (hf t x) = .issue j mb l ∧
        ((fixJ t).ev x).label = arriveL t (x.1 / 2) l) ∨
      (x.1 % 2 = 0 ∧ (t.ev (hf t x)).issued? = none ∧
        ∃ th, ((fixJ t).ev x).label = { (t.ev (hf t x)).label with thread := th }) ∨
      (x.1 % 2 = 1 ∧ ∃ j mb l, t.ev (hf t x) = .issue j mb l ∧
        ((fixJ t).ev x).label = waitL t (x.1 / 2) j l) ∨
      (x.1 % 2 = 1 ∧ ((fixJ t).ev x).label.kind = .fence) := by
  rcases fix_ev_cases t x with ⟨h, hx⟩ | ⟨h, hx⟩
  · rw [hx]
    rcases e : t.ev (hf t x) with l | ⟨j, mb, l⟩ | ⟨j, l⟩ | ⟨j, mb, tx, l⟩
    · exact .inr (.inl ⟨h, rfl, l.thread, rfl⟩)
    · exact .inl ⟨h, j, mb, l, rfl, rfl⟩
    · exact .inr (.inl ⟨h, rfl, jobPt t j, rfl⟩)
    · exact .inr (.inl ⟨h, rfl, jobPt t j, rfl⟩)
  · rw [hx]
    rcases e : t.ev (hf t x) with l | ⟨j, mb, l⟩ | ⟨j, l⟩ | ⟨j, mb, tx, l⟩
    · exact .inr (.inr (.inr ⟨h, rfl⟩))
    · exact .inr (.inr (.inl ⟨h, j, mb, l, rfl, rfl⟩))
    · exact .inr (.inr (.inr ⟨h, rfl⟩))
    · exact .inr (.inr (.inr ⟨h, rfl⟩))

/-- **The fixed image is valid when `t`'s generic image is**, for every async interleaving: its
dependencies follow trace order, and each wait follows every arrive it synchronizes with (an
issue's arrive synchronizes only with the wait right after it, on a barrier past `t`'s). -/
theorem fixJ_valid {t : AInterleaving} (hv : t.toTrace.Valid) : (fixJ t).toTrace.Valid := by
  refine ⟨fun a b h => ?_, fun a b h => ?_, fun a b h => ?_⟩
  · have h2 : a.1 / 2 < b.1 / 2 := hv.1 (hf t a) (hf t b) h
    show a.1 < b.1
    omega
  · have h2 : a.1 / 2 < b.1 / 2 := hv.2.1 (hf t a) (hf t b) h
    show a.1 < b.1
    omega
  obtain ⟨ka, kb, hbar, hph, hc⟩ := h
  have ka : ((fixJ t).ev a).label.kind = .barArrive := ka
  have kb : ((fixJ t).ev b).label.kind = .barWait := kb
  have hbar : ((fixJ t).ev a).label.bar = ((fixJ t).ev b).label.bar := hbar
  have hph : ((fixJ t).ev a).label.phase = ((fixJ t).ev b).label.phase := hph
  have hc : ((fixJ t).ev a).label.SameCta ((fixJ t).ev b).label := hc
  show a.1 < b.1
  rcases fix_cases t a with ⟨pa, j, mb, l, -, la⟩ | ⟨pa, -, th, la⟩ | ⟨pa, j, mb, l, -, la⟩ |
      ⟨pa, la⟩
  · rcases fix_cases t b with ⟨pb, j', mb', l', -, lb⟩ | ⟨pb, -, th', lb⟩ |
        ⟨pb, j', mb', l', -, lb⟩ | ⟨pb, lb⟩
    · rw [lb] at kb; simp [arriveL] at kb
    · have hb : barBound t + a.1 / 2 = (t.ev (hf t b)).label.bar := by
        rw [la, lb] at hbar; exact hbar
      have := bar_lt_bound t (hf t b)
      omega
    · have hb : barBound t + a.1 / 2 = barBound t + b.1 / 2 := by
        rw [la, lb] at hbar; exact hbar
      omega
    · simp [lb] at kb
  · rcases fix_cases t b with ⟨pb, j', mb', l', -, lb⟩ | ⟨pb, -, th', lb⟩ |
        ⟨pb, j', mb', l', -, lb⟩ | ⟨pb, lb⟩
    · rw [lb] at kb; simp [arriveL] at kb
    · have h2 : a.1 / 2 < b.1 / 2 := hv.2.2 (hf t a) (hf t b)
        ⟨by rw [la] at ka; exact ka, by rw [lb] at kb; exact kb,
          by rw [la, lb] at hbar; exact hbar, by rw [la, lb] at hph; exact hph,
          by rw [la, lb] at hc; exact hc⟩
      omega
    · have hb : (t.ev (hf t a)).label.bar = barBound t + b.1 / 2 := by
        rw [la, lb] at hbar; exact hbar
      have := bar_lt_bound t (hf t a)
      omega
    · simp [lb] at kb
  · rw [la] at ka; simp [waitL] at ka
  · simp [la] at ka

/-- One step of the order the check `WWOrdT` reads: program order or a barrier
synchronization (`Cand.BarSW`). -/
def Step1 (tr : PTX.Interleaving) (a b : Fin tr.n) : Prop :=
  tr.toCand.po a b ∨ tr.toCand.BarSW a b

/-- `Step1` is decidable. -/
instance (tr : PTX.Interleaving) (a b : Fin tr.n) : Decidable (Step1 tr a b) := by
  unfold Step1 PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
  infer_instance

/-- The events reached from `a` by at most `k + 1` steps of `Step1`. -/
def reach (tr : PTX.Interleaving) (a : Fin tr.n) : ℕ → List (Fin tr.n)
  | 0 => (List.finRange tr.n).filter fun b => decide (Step1 tr a b)
  | k + 1 =>
    let S := reach tr a k
    (List.finRange tr.n).filter fun b => decide (b ∈ S) || S.any fun x => decide (Step1 tr x b)

/-- Each reached event is in the transitive closure of `Step1`. -/
theorem path_of_reach {tr : PTX.Interleaving} {a b : Fin tr.n} :
    ∀ {k}, b ∈ reach tr a k → TransGen (Step1 tr) a b
  | 0, h => by
    simp only [reach, List.mem_filter, decide_eq_true_eq] at h
    exact .single h.2
  | k + 1, h => by
    simp only [reach, List.mem_filter, Bool.or_eq_true, decide_eq_true_eq, List.any_eq_true] at h
    rcases h.2 with h | ⟨x, hx, hs⟩
    · exact path_of_reach h
    · exact (path_of_reach hx).tail hs

/-- A `Step1` pair is in base causality at every fence proxy reading, and of one CTA. -/
theorem base_of_step {tr : PTX.Interleaving} {a b : Fin tr.n} (h : Step1 tr a b)
    (fp : FenceProxy) : tr.toCand.Base fp a b ∧ (tr.lab a).SameCta (tr.lab b) :=
  base_of_ord1 (h.elim .inl fun hs => .inr ⟨a, b, .inl rfl, hs, .inl rfl⟩) fp

/-- A pair in the transitive closure of `Step1` is in base causality at every fence proxy
reading, and of one CTA. -/
theorem base_of_path {tr : PTX.Interleaving} {a b : Fin tr.n} (h : TransGen (Step1 tr) a b)
    (fp : FenceProxy) : tr.toCand.Base fp a b ∧ (tr.lab a).SameCta (tr.lab b) := by
  induction h with
  | single h => exact base_of_step h fp
  | tail _ h ih =>
    obtain ⟨b1, c1⟩ := ih
    obtain ⟨b2, c2⟩ := base_of_step h fp
    exact ⟨TransGen.trans b1 b2, ⟨c1.1.1.trans c2.1.1, c1.1.2.trans c2.1.2⟩, c1.2.trans c2.2⟩

/-- Every two overlapping writes of `tr`, in trace order, are of one view and one proxy, and the
second is reached from the first by program order and barrier synchronizations (`reach`, at most
`tr.n + 1` steps): the race check of the fixed per-job image. -/
def WWOrdT (tr : PTX.Interleaving) : Prop :=
  ∀ w w' : Fin tr.n, w < w' → (tr.lab w).IsWrite → (tr.lab w').IsWrite →
    (tr.lab w).addr < (tr.lab w').addr + (tr.lab w').size →
    (tr.lab w').addr < (tr.lab w).addr + (tr.lab w).size →
    (tr.lab w).view = (tr.lab w').view ∧ (tr.lab w).proxy = (tr.lab w').proxy ∧
      (reach tr w tr.n).contains w' = true

/-- `WWOrdT` is decidable. -/
instance (tr : PTX.Interleaving) : Decidable (WWOrdT tr) := by
  unfold WWOrdT PTX.Label.IsWrite; infer_instance

/-- **Overlapping writes ordered by `WWOrdT` do not race** (`WWFree`, the premise of `tsc_ww`),
for every option and interleaving: each such pair is in the transitive closure of `Step1`
(`wwFree_of_base`, `base_of_path`). -/
theorem wwFree_of_ordT {tr : PTX.Interleaving} (h : WWOrdT tr) (o : PTXOptions) :
    WWFree o tr :=
  wwFree_of_base (R := TransGen (Step1 tr)) (fun ho => base_of_path ho)
    (fun w w' hlt hw hw' h1 h2 =>
      let ⟨hv, hp, ho⟩ := h w w' hlt hw hw' h1 h2
      ⟨hv, hp, path_of_reach (List.contains_iff_mem.mp ho)⟩) o

/-- **The fixed image passing `WWOrdT` is allowed**, for every option and async interleaving with
a valid generic image (`fixJ_valid`, `tsc_ww`). -/
theorem fixJ_allowed (o : PTXOptions) {t : AInterleaving} (hv : t.toTrace.Valid)
    (h : WWOrdT (fixJ t).toTrace) : (fixJ t).toTrace.toCand.Allowed o :=
  PTX.tsc_ww o (fixJ_valid hv) (wwFree_of_ordT h o)

/-- An event of a job is not an issue. -/
theorem issued_of_job {e : AEv} {j : ℕ} (h : e.job? = some j) : e.issued? = none := by
  cases e <;> simp_all [AEv.job?, AEv.acc?, AEv.tx?, AEv.issued?]

/-- `fixEv`'s first event for an event of no issue is its `jobEv` relabelling. -/
theorem fixEv_fst {t : AInterleaving} {k : ℕ} {e : AEv} (h : e.issued? = none) :
    (fixEv t k e).1 = jobEv (jobPt t) e := by
  cases e
  · rfl
  · simp [AEv.issued?] at h
  · rfl
  · rfl

/-- The first event for an event of job `j` is it at the thread `jobPt t j`. -/
theorem fix_lab_job {t : AInterleaving} {y : Fin t.n} {j : ℕ} (h : (t.ev y).job? = some j) :
    ((fixJ t).ev (dbl y)).label = { (t.ev y).label with thread := jobPt t j } := by
  rw [fix_even, fixEv_fst (issued_of_job h)]
  exact jobEv_label_of_job h

/-- The first event for an event of no job has its thread, CTA, cluster and GPU. -/
theorem fix_tid {t : AInterleaving} {x : Fin t.n} (h : (t.ev x).job? = none) :
    ((fixJ t).ev (dbl x)).label.tid = (t.ev x).label.tid := by
  rw [fix_even]
  rcases e : t.ev x with l | ⟨j, mb, l⟩ | ⟨j, l⟩ | ⟨j, mb, tx, l⟩ <;> rw [e] at h
  · rfl
  · rfl
  · simp [AEv.job?, AEv.acc?] at h
  · simp [AEv.job?, AEv.acc?, AEv.tx?] at h

/-- **An issue's arrive reaches its job's events after it** in the fixed image, for every async
interleaving with `TxThread`: the arrive at the issue `i` of job `j` synchronizes with the wait of
`j`'s pseudo-thread, which precedes in that thread's program order each event `y` of `j` after
`i`. -/
theorem path_wait {t : AInterleaving} (htx : t.TxThread) {i y : Fin t.n} {j mb : ℕ} {l : Label}
    (hi : t.ev i = .issue j mb l) (hy : (t.ev y).job? = some j) (hiy : i < y) :
    TransGen (Step1 (fixJ t).toTrace) (dbl i) (dbl y) := by
  have la : ((fixJ t).ev (dbl i)).label = arriveL t i.1 l := by rw [fix_even, hi]; rfl
  have lw : ((fixJ t).ev (dbl1 i)).label = waitL t i.1 j l := by rw [fix_odd, hi]; rfl
  have hty : (t.ev y).label.tid = l.tid := by
    have := htx y i
    rw [hy] at this
    have h' : (j != j || decide ((t.ev y).label.tid = (t.ev i).label.tid)) = true := by
      rw [hi] at this ⊢; exact this
    rcases Bool.or_eq_true_iff.mp h' with h'' | h''
    · simp at h''
    · rw [hi] at h''; exact of_decide_eq_true h''
  have hiy : i.1 < y.1 := hiy
  have e2 : Step1 (fixJ t).toTrace (dbl i) (dbl1 i) := by
    refine .inr ?_
    show ((fixJ t).ev (dbl i)).label.kind = .barArrive ∧
      ((fixJ t).ev (dbl1 i)).label.kind = .barWait ∧
      ((fixJ t).ev (dbl i)).label.bar = ((fixJ t).ev (dbl1 i)).label.bar ∧
      ((fixJ t).ev (dbl i)).label.phase = ((fixJ t).ev (dbl1 i)).label.phase ∧
      ((fixJ t).ev (dbl i)).label.SameCta ((fixJ t).ev (dbl1 i)).label
    rw [la, lw]
    exact ⟨rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩, rfl⟩
  have e3 : Step1 (fixJ t).toTrace (dbl1 i) (dbl y) := by
    refine .inl ⟨show 2 * i.1 + 1 < 2 * y.1 by omega, ?_⟩
    show ((fixJ t).ev (dbl1 i)).label.tid = ((fixJ t).ev (dbl y)).label.tid
    rw [lw, fix_lab_job hy]
    have h3 : ((t.ev y).label.gpu, (t.ev y).label.cluster, (t.ev y).label.cta,
        (t.ev y).label.thread) = (l.gpu, l.cluster, l.cta, l.thread) := hty
    simp only [Prod.mk.injEq] at h3
    show (l.gpu, l.cluster, l.cta, jobPt t j) =
      ((t.ev y).label.gpu, (t.ev y).label.cluster, (t.ev y).label.cta, jobPt t j)
    rw [h3.1, h3.2.1, h3.2.2.1]
  exact .head e2 (.single e3)

/-- **The issuing thread's program order before an issue reaches the job's events after it** in
the fixed image, for every async interleaving with `TxThread`: an event `x` of no job of the
thread of the issue `i` of job `j`, before it, reaches each event `y` of `j` after `i` by program
order to the issue's arrive, then `path_wait`. -/
theorem path_issue {t : AInterleaving} (htx : t.TxThread) {x i y : Fin t.n} {j mb : ℕ}
    {l : Label} (hi : t.ev i = .issue j mb l) (hxi : x < i) (hxt : (t.ev x).label.tid = l.tid)
    (hxj : (t.ev x).job? = none) (hy : (t.ev y).job? = some j) (hiy : i < y) :
    TransGen (Step1 (fixJ t).toTrace) (dbl x) (dbl y) := by
  have la : ((fixJ t).ev (dbl i)).label = arriveL t i.1 l := by rw [fix_even, hi]; rfl
  have hxi : x.1 < i.1 := hxi
  have e1 : Step1 (fixJ t).toTrace (dbl x) (dbl i) := by
    refine .inl ⟨show 2 * x.1 < 2 * i.1 by omega, ?_⟩
    show ((fixJ t).ev (dbl x)).label.tid = ((fixJ t).ev (dbl i)).label.tid
    rw [fix_tid hxj, la]
    exact hxt
  exact .head e1 (path_wait htx hi hy hiy)

/-- **The issuing thread's program order before an issue is in base causality with the job's
events after it** in the fixed image (`path_issue`, `base_of_path`), at every fence proxy
reading. -/
theorem base_issue {t : AInterleaving} (htx : t.TxThread) (fp : FenceProxy) {x i y : Fin t.n}
    {j mb : ℕ} {l : Label} (hi : t.ev i = .issue j mb l) (hxi : x < i)
    (hxt : (t.ev x).label.tid = l.tid) (hxj : (t.ev x).job? = none)
    (hy : (t.ev y).job? = some j) (hiy : i < y) :
    (fixJ t).toTrace.toCand.Base fp (dbl x) (dbl y) :=
  (base_of_path (path_issue htx hi hxi hxt hxj hy hiy) fp).1

/-- An event of job `j` in the fixed image is the first event for an event of `j`, at the thread
`jobPt t j`. -/
theorem thread_of_job {t : AInterleaving} {x : Fin (fixJ t).n} {j : ℕ}
    (h : ((fixJ t).ev x).job? = some j) :
    x.1 % 2 = 0 ∧ (t.ev (hf t x)).job? = some j ∧ ((fixJ t).ev x).label.thread = jobPt t j := by
  rcases fix_ev_cases t x with ⟨p, hx⟩ | ⟨p, hx⟩ <;> rw [hx] at h ⊢ <;>
    rcases e : t.ev (hf t x) with l | ⟨j', mb, l⟩ | ⟨j', l⟩ | ⟨j', mb, tx, l⟩ <;>
    rw [e] at h <;>
    simp_all [fixEv, keep, jobEv, AEv.job?, AEv.acc?, AEv.tx?, AEv.label]

/-- **Two copies in flight are not in program order in the fixed image**, for every async
interleaving: events of two distinct jobs are of two pseudo-threads. -/
theorem not_po_jobs {t : AInterleaving} {x y : Fin (fixJ t).n} {j j' : ℕ}
    (hx : ((fixJ t).ev x).job? = some j) (hy : ((fixJ t).ev y).job? = some j') (hne : j ≠ j') :
    ¬ (fixJ t).toTrace.toCand.po x y := by
  intro h
  have h2 : ((fixJ t).ev x).label.thread = ((fixJ t).ev y).label.thread :=
    congrArg (fun p : ℕ × ℕ × ℕ × ℕ => p.2.2.2) h.2
  rw [(thread_of_job hx).2.2, (thread_of_job hy).2.2] at h2
  unfold jobPt at h2
  omega

/-- `reach` grows with its bound. -/
theorem reach_succ {tr : PTX.Interleaving} {a b : Fin tr.n} {k : ℕ} (h : b ∈ reach tr a k) :
    b ∈ reach tr a (k + 1) := by
  simp only [reach, List.mem_filter, Bool.or_eq_true, decide_eq_true_eq, List.any_eq_true]
  exact ⟨List.mem_finRange b, .inl h⟩

/-- `reach` grows with its bound. -/
theorem reach_mono {tr : PTX.Interleaving} {a b : Fin tr.n} {k m : ℕ} (h : b ∈ reach tr a k)
    (hm : k ≤ m) : b ∈ reach tr a m := by
  induction m, hm using Nat.le_induction with
  | base => exact h
  | succ m _ ih => exact reach_succ ih

/-- **`reach` finds every event in the transitive closure of `Step1`** of a valid interleaving
(each step goes forward in trace order, so a path has at most `tr.n` steps): `WWOrdT` is the
check that each pair of overlapping writes in trace order is of one view and proxy and in that
closure. -/
theorem reach_of_path {tr : PTX.Interleaving} (hv : tr.Valid) {a b : Fin tr.n}
    (h : TransGen (Step1 tr) a b) : b ∈ reach tr a tr.n := by
  have hs : ∀ a b, Step1 tr a b → a < b := fun a b h => h.elim (·.1) (hv.2.2 a b)
  have key : ∀ {b}, TransGen (Step1 tr) a b → b ∈ reach tr a (b.1 - a.1 - 1) := by
    intro b h
    induction h with
    | single h =>
      refine reach_mono ?_ (Nat.zero_le _)
      simp only [reach, List.mem_filter, decide_eq_true_eq]
      exact ⟨List.mem_finRange _, h⟩
    | @tail c d hac hcd ih =>
      have h1 : d ∈ reach tr a (c.1 - a.1 - 1 + 1) := by
        simp only [reach, List.mem_filter, Bool.or_eq_true, decide_eq_true_eq, List.any_eq_true]
        exact ⟨List.mem_finRange _, .inr ⟨c, ih, hcd⟩⟩
      have := tr.lt_of_transGen hs hac
      have := hs c d hcd
      exact reach_mono h1 (by
        change a.1 < c.1 at *
        omega)
  exact reach_mono (key h) (by have := b.2; omega)

/-- A write of the fixed image is the first event for a write of `t` of no issue, at a thread. -/
theorem write_even {t : AInterleaving} {z : Fin (fixJ t).n} (hz : ((fixJ t).ev z).label.IsWrite) :
    z.1 % 2 = 0 ∧ (t.ev (hf t z)).issued? = none ∧
      ∃ th, ((fixJ t).ev z).label = { (t.ev (hf t z)).label with thread := th } := by
  rcases fix_cases t z with ⟨_, _, _, _, _, lz⟩ | hz' | ⟨_, _, _, _, _, lz⟩ | ⟨_, lz⟩
  · rw [lz] at hz; rcases hz with hz | hz <;> simp [arriveL] at hz
  · exact hz'
  · rw [lz] at hz; rcases hz with hz | hz <;> simp [waitL] at hz
  · rcases hz with hz | hz <;> simp [lz] at hz

/-- **The fixed per-job check holds when every two overlapping writes are ordered, or the first is
ordered before the later one's issue** (the precise form of B8820's transfer), for every async
interleaving with `TxThread` and a valid generic image: when every two overlapping writes `w < w'`
of `t` of no issue are of one view and proxy and, in the fixed image, the first reaches the
second (`Step1`), or reaches the issue of the second's job before it, the fixed image meets
`WWOrdT` (`path_wait`, `reach_of_path`). -/
theorem ordT_of_issue {t : AInterleaving} (htx : t.TxThread) (hv : t.toTrace.Valid)
    (h : ∀ w w' : Fin t.n, w < w' → (t.ev w).issued? = none → (t.ev w').issued? = none →
      (t.toTrace.lab w).IsWrite → (t.toTrace.lab w').IsWrite →
      (t.toTrace.lab w).addr < (t.toTrace.lab w').addr + (t.toTrace.lab w').size →
      (t.toTrace.lab w').addr < (t.toTrace.lab w).addr + (t.toTrace.lab w).size →
      (t.toTrace.lab w).view = (t.toTrace.lab w').view ∧
        (t.toTrace.lab w).proxy = (t.toTrace.lab w').proxy ∧
        (TransGen (Step1 (fixJ t).toTrace) (dbl w) (dbl w') ∨
          ∃ j i mb l, (t.ev w').job? = some j ∧ t.ev i = .issue j mb l ∧ i < w' ∧
            TransGen (Step1 (fixJ t).toTrace) (dbl w) (dbl i))) :
    WWOrdT (fixJ t).toTrace := by
  intro x x' hxx' hw hw' ho1 ho2
  have hw : ((fixJ t).ev x).label.IsWrite := hw
  have hw' : ((fixJ t).ev x').label.IsWrite := hw'
  obtain ⟨px, ix, th, lx⟩ := write_even hw
  obtain ⟨px', ix', th', lx'⟩ := write_even hw'
  have ex : dbl (hf t x) = x := Fin.ext (show 2 * (x.1 / 2) = x.1 by omega)
  have ex' : dbl (hf t x') = x' := Fin.ext (show 2 * (x'.1 / 2) = x'.1 by omega)
  have hlt : hf t x < hf t x' := show x.1 / 2 < x'.1 / 2 by
    have : x.1 < x'.1 := hxx'
    omega
  rw [lx] at hw
  rw [lx'] at hw'
  have ho1 : ((fixJ t).ev x).label.addr < ((fixJ t).ev x').label.addr +
      ((fixJ t).ev x').label.size := ho1
  have ho2 : ((fixJ t).ev x').label.addr < ((fixJ t).ev x).label.addr +
      ((fixJ t).ev x).label.size := ho2
  rw [lx, lx'] at ho1 ho2
  obtain ⟨hv', hp', hpath⟩ := h (hf t x) (hf t x') hlt ix ix' hw hw' ho1 ho2
  refine ⟨?_, ?_, ?_⟩
  · show ((fixJ t).ev x).label.view = ((fixJ t).ev x').label.view
    rw [lx, lx']; exact hv'
  · show ((fixJ t).ev x).label.proxy = ((fixJ t).ev x').label.proxy
    rw [lx, lx']; exact hp'
  · have hp : TransGen (Step1 (fixJ t).toTrace) (dbl (hf t x)) (dbl (hf t x')) := by
      rcases hpath with hp | ⟨j, i, mb, l, hj, hi, hiw, hp⟩
      · exact hp
      · exact hp.trans (path_wait htx hi hj hiw)
    rw [ex, ex'] at hp
    exact List.contains_iff_mem.mpr (reach_of_path (fixJ_valid hv) hp)

/-- Each event of the fixed image keeps the issue, the access and the complete-tx of `t`'s event
`x / 2` at even `x`, and has none at odd `x`. -/
theorem fix_meta (t : AInterleaving) (x : Fin (fixJ t).n) :
    (x.1 % 2 = 0 ∧ ((fixJ t).ev x).issued? = (t.ev (hf t x)).issued? ∧
        ((fixJ t).ev x).acc? = (t.ev (hf t x)).acc? ∧ ((fixJ t).ev x).tx? = (t.ev (hf t x)).tx?) ∨
      (x.1 % 2 = 1 ∧ ((fixJ t).ev x).issued? = none ∧ ((fixJ t).ev x).acc? = none ∧
        ((fixJ t).ev x).tx? = none) := by
  rcases fix_ev_cases t x with ⟨h, hx⟩ | ⟨h, hx⟩ <;> rw [hx] <;>
    rcases t.ev (hf t x) with l | ⟨j, mb, l⟩ | ⟨j, l⟩ | ⟨j, mb, tx, l⟩
  all_goals first | exact .inl ⟨h, rfl, rfl, rfl⟩ | exact .inr ⟨h, rfl, rfl, rfl⟩

/-- `fixEv`'s first event keeps the issue. -/
theorem fixEv_issued (t : AInterleaving) (k : ℕ) (e : AEv) :
    (fixEv t k e).1.issued? = e.issued? := by
  cases e <;> rfl

/-- `Issued` of `t` gives it of the fixed image. -/
theorem issued_fixJ {t : AInterleaving} (h : t.Issued) : (fixJ t).Issued := by
  intro x
  rcases fix_meta t x with ⟨px, -, ha, hx⟩ | ⟨px, -, ha, hx⟩
  · have hj : ((fixJ t).ev x).job? = (t.ev (hf t x)).job? := by simp only [AEv.job?, ha, hx]
    have h1 := h (hf t x)
    rw [hj]
    rcases e : (t.ev (hf t x)).job? with _ | j
    · rfl
    · rw [e] at h1
      obtain ⟨k, hk, hk'⟩ := of_decide_eq_true h1
      refine decide_eq_true ⟨dbl k, ?_, ?_⟩
      · show 2 * k.1 < x.1
        have : k.1 < x.1 / 2 := hk
        omega
      · rw [fix_even, fixEv_issued]; exact hk'
  · have hj : ((fixJ t).ev x).job? = none := by simp only [AEv.job?, ha, hx]; rfl
    rw [hj]; rfl

/-- `TxLast` of `t` gives it of the fixed image. -/
theorem txLast_fixJ {t : AInterleaving} (h : t.TxLast) : (fixJ t).TxLast := by
  intro x y
  rcases fix_meta t x with ⟨px, -, ha, -⟩ | ⟨px, -, ha, -⟩
  · rcases fix_meta t y with ⟨py, -, -, hy⟩ | ⟨py, -, -, hy⟩
    · have h1 := h (hf t x) (hf t y)
      rw [ha, hy]
      have hxy : decide (x < y) = decide (hf t x < hf t y) := decide_eq_decide.mpr
        (show x.1 < y.1 ↔ x.1 / 2 < y.1 / 2 by omega)
      rw [hxy]; exact h1
    · rw [ha, hy]; cases (t.ev (hf t x)).acc? <;> rfl
  · rw [ha]; rfl

/-- `TxMbar` of `t` gives it of the fixed image. -/
theorem txMbar_fixJ {t : AInterleaving} (h : t.TxMbar) : (fixJ t).TxMbar := by
  intro x y
  rcases fix_meta t x with ⟨-, hi, -, -⟩ | ⟨-, hi, -, -⟩
  · rcases fix_meta t y with ⟨-, -, -, hy⟩ | ⟨-, -, -, hy⟩
    · rw [hi, hy]; exact h (hf t x) (hf t y)
    · rw [hi, hy]; cases (t.ev (hf t x)).issued? <;> rfl
  · rw [hi]; rfl

/-- `AccAsync` of `t` gives it of the fixed image. -/
theorem accAsync_fixJ {t : AInterleaving} (h : t.AccAsync) : (fixJ t).AccAsync := by
  intro x hx
  rcases fix_meta t x with ⟨px, -, ha, -⟩ | ⟨px, -, ha, -⟩
  · rw [ha] at hx
    have h1 := h (hf t x) hx
    obtain ⟨j, hj⟩ : ∃ j, (t.ev (hf t x)).job? = some j := by
      rcases e : (t.ev (hf t x)).acc? with _ | j
      · rw [e] at hx; cases hx
      · exact ⟨j, by simp [AEv.job?, e]⟩
    have ex : dbl (hf t x) = x := Fin.ext (show 2 * (x.1 / 2) = x.1 by omega)
    have hl := fix_lab_job hj
    rw [ex] at hl
    rw [hl]
    exact h1
  · rw [ha] at hx; cases hx

/-- `TxThread` of `t` gives `TxJob (jobPt t)` of the fixed image: an event of job `j` there is of
`j`'s pseudo-thread, in the CTA of each issue of `j` (whose arrive keeps its CTA). -/
theorem txJob_fixJ {t : AInterleaving} (h : t.TxThread) : TxJob (jobPt t) (fixJ t) := by
  intro x y
  rcases e1 : ((fixJ t).ev x).job? with _ | j
  · rfl
  obtain ⟨px, hj, -⟩ := thread_of_job e1
  have none_of : ((fixJ t).ev y).issued? = none →
      ((some j).all fun j => ((fixJ t).ev y).issued?.all fun p => p.1 != j ||
        decide (((fixJ t).ev x).label.tid = (((fixJ t).ev y).label.gpu,
          ((fixJ t).ev y).label.cluster, ((fixJ t).ev y).label.cta, jobPt t j))) = true := by
    intro hn; rw [hn]; rfl
  rcases fix_cases t y with ⟨py, j', mb, l, ey, ly⟩ | ⟨py, iy, -, -⟩ | ⟨py, -⟩ | ⟨py, -⟩
  · have hiy : ((fixJ t).ev y).issued? = some (j', mb) := by
      rcases fix_meta t y with ⟨-, hi, -, -⟩ | ⟨py', -, -, -⟩
      · rw [hi, ey]; rfl
      · omega
    rw [hiy]
    have h1 := h (hf t x) (hf t y)
    rw [hj, ey] at h1
    have ex : dbl (hf t x) = x := Fin.ext (show 2 * (x.1 / 2) = x.1 by omega)
    have lx := fix_lab_job hj
    rw [ex] at lx
    rcases Bool.or_eq_true_iff.mp h1 with h2 | h2
    · exact Bool.or_eq_true_iff.mpr (.inl h2)
    · refine Bool.or_eq_true_iff.mpr (.inr (decide_eq_true ?_))
      have h3 : ((t.ev (hf t x)).label.gpu, (t.ev (hf t x)).label.cluster,
          (t.ev (hf t x)).label.cta, (t.ev (hf t x)).label.thread) =
          (l.gpu, l.cluster, l.cta, l.thread) := of_decide_eq_true h2
      simp only [Prod.mk.injEq] at h3
      rw [lx, ly]
      show ((t.ev (hf t x)).label.gpu, (t.ev (hf t x)).label.cluster,
        (t.ev (hf t x)).label.cta, jobPt t j) = (l.gpu, l.cluster, l.cta, jobPt t j)
      rw [h3.1, h3.2.1, h3.2.2.1]
  · apply none_of
    rcases fix_meta t y with ⟨-, hi, -, -⟩ | ⟨py', -, -, -⟩
    · rw [hi, iy]
    · omega
  all_goals
    apply none_of
    rcases fix_meta t y with ⟨py', -, -, -⟩ | ⟨-, hi, -, -⟩
    · omega
    · exact hi

/-- **The fixed image meets the per-job clauses** (`ClausesJ` at `jobPt t`), for every async
interleaving with the async clauses. -/
theorem clausesJ_fixJ {t : AInterleaving} (h : t.Clauses) : ClausesJ (jobPt t) (fixJ t) :=
  ⟨issued_fixJ h.1, txLast_fixJ h.2.1, txMbar_fixJ h.2.2.1, accAsync_fixJ h.2.2.2.1,
    txJob_fixJ h.2.2.2.2⟩

/-- **The fixed image passing `WWOrdT` is `AllowedJ`**, for every option and async interleaving
with the async clauses and a valid generic image (`clausesJ_fixJ`, `fixJ_allowed`). -/
theorem allowedJ_fixJ (o : PTXOptions) {t : AInterleaving} (hc : t.Clauses)
    (hv : t.toTrace.Valid) (h : WWOrdT (fixJ t).toTrace) : AllowedJ o (jobPt t) (fixJ t) :=
  ⟨clausesJ_fixJ hc, fixJ_allowed o hv h⟩

/-- No issue of `t` is labelled as a barrier arrive or wait (at every logged state the issue is a
weak fence of its thread, `insOf`): the premise under which the old per-job image's barrier
synchronizations are the fixed image's. -/
def IssueFence (t : AInterleaving) : Prop :=
  ∀ i, (t.ev i).issued?.isSome = true →
    (t.ev i).label.kind ≠ .barArrive ∧ (t.ev i).label.kind ≠ .barWait

/-- `IssueFence` is decidable. -/
instance (t : AInterleaving) : Decidable (IssueFence t) := by
  unfold IssueFence; infer_instance

/-- Each event of `push l e` is of `l`, is `e`, or is no issue (`push` adds only `e` or a
generic event), for every list and event. -/
theorem mem_push {l : List AEv} {e b : AEv} (h : b ∈ push l e) :
    b ∈ l ∨ b = e ∨ b.issued? = none := by
  unfold push at h
  split at h
  · rcases List.mem_append.1 h with h | h
    · exact .inl h
    · exact .inr (.inl (List.mem_singleton.1 h))
  · split at h
    · rcases List.mem_append.1 h with h | h
      · exact .inl h
      · rw [List.mem_singleton] at h; subst h; exact .inr (.inr rfl)
    · rcases List.mem_append.1 h with h | h
      · exact .inl h
      · rw [List.mem_singleton] at h; subst h; exact .inr (.inr rfl)
    · exact .inl h

/-- Each event of `cs.foldl push l` is of `l`, of `cs`, or no issue, for every two lists. -/
theorem mem_foldl : ∀ (cs l : List AEv) {b : AEv}, b ∈ cs.foldl push l →
    b ∈ l ∨ b ∈ cs ∨ b.issued? = none
  | [], _, _, h => .inl h
  | e :: cs, l, _, h => by
    rcases mem_foldl cs (push l e) h with h | h | h
    · rcases mem_push h with h | h | h
      · exact .inl h
      · exact .inr (.inl (h ▸ List.mem_cons_self))
      · exact .inr (.inr h)
    · exact .inr (.inl (List.mem_cons_of_mem _ h))
    · exact .inr (.inr h)

/-- Each event `build` keeps is a candidate or no issue, for every list of candidates. -/
theorem mem_build {cs : List AEv} {a : AEv} (h : a ∈ build cs) : a ∈ cs ∨ a.issued? = none :=
  (mem_foldl cs [] h).resolve_left (List.not_mem_nil)

/-- An issue of `insOf` is labelled as a fence, for every log item. -/
theorem insOf_fence {it : Sem.AGrid.AItem} {a : AEv} (h : a ∈ insOf it)
    (hi : a.issued?.isSome = true) : a.label.kind = .fence := by
  cases it <;> simp [insOf] at h <;> subst h <;> simp_all [AEv.issued?, AEv.label, barLabel]

/-- **Every issue among the candidates is labelled as a fence**, for every block size, trace and
log: an issue comes only from `insOf`. -/
theorem cands_fence {S : ℕ} {U : List Sem.Event} {ms : List Sem.AGrid.AItem} {a : AEv}
    (h : a ∈ cands S U ms) (hi : a.issued?.isSome = true) : a.label.kind = .fence := by
  have own {t : Tag} (h : a ∈ ownOf ms t) : a.label.kind = .fence := by
    rw [own_issued h] at hi; cases hi
  unfold cands at h
  rcases List.mem_append.1 h with h | h
  · obtain ⟨p, -, h⟩ := List.mem_flatMap.1 h
    rcases List.mem_append.1 h with h | h
    · obtain ⟨it, -, h⟩ := List.mem_flatMap.1 h; exact insOf_fence h hi
    · obtain ⟨t, -, h⟩ := List.mem_flatMap.1 h; exact own h
  · obtain ⟨it, -, h⟩ := List.mem_flatMap.1 h; exact insOf_fence h hi

/-- **Every issue of every logged state's async interleaving is a fence** (`insOf` labels it as a
weak fence of its thread, `cands_fence`, `mem_build`), so `IssueFence` holds there, for every
launch and logged state: with no premise on the run. -/
theorem issueFence_ofBulk (L : Sem.Launch) (x : Sem.AGrid × List Sem.AGrid.AItem) :
    IssueFence (ofBulk L x) := by
  intro i hi
  have hm : (ofBulk L x).ev i ∈ build (cands (Sem.volume L.block) x.1.og.g.mem.trace.reverse x.2) :=
    List.getElem_mem _
  rcases mem_build hm with h | h
  · rw [cands_fence h hi]; exact ⟨by decide, by decide⟩
  · rw [h] at hi; cases hi

/-- The first event for each event of `t` has its thread in the old per-job image. -/
theorem fix_tid_atJob (t : AInterleaving) (a : Fin t.n) :
    ((fixJ t).ev (dbl a)).label.tid = ((atJob (jobPt t) t).ev a).label.tid := by
  rw [fix_even]
  show _ = (jobEv (jobPt t) (t.ev a)).label.tid
  cases t.ev a <;> rfl

/-- The first event for an event of no issue has its label in the old per-job image. -/
theorem fix_lab_atJob {t : AInterleaving} {a : Fin t.n} (h : (t.ev a).issued? = none) :
    ((fixJ t).ev (dbl a)).label = ((atJob (jobPt t) t).ev a).label := by
  rw [fix_even, fixEv_fst h]; rfl

/-- Program order of the old per-job image is a `Step1` of the fixed image. -/
theorem step_of_poJ {t : AInterleaving} {a b : Fin t.n}
    (h : (atJob (jobPt t) t).toTrace.toCand.po a b) :
    Step1 (fixJ t).toTrace (dbl a) (dbl b) :=
  .inl ⟨show 2 * a.1 < 2 * b.1 by have : a.1 < b.1 := h.1; omega, by
    show ((fixJ t).ev (dbl a)).label.tid = ((fixJ t).ev (dbl b)).label.tid
    rw [fix_tid_atJob, fix_tid_atJob]; exact h.2⟩

/-- At `IssueFence`, a barrier synchronization of the old per-job image is one of the fixed
image. -/
theorem step_of_barJ {t : AInterleaving} (hif : IssueFence t) {a b : Fin t.n}
    (h : (atJob (jobPt t) t).toTrace.toCand.BarSW a b) :
    Step1 (fixJ t).toTrace (dbl a) (dbl b) := by
  have none_of : ∀ c : Fin t.n, (t.ev c).label.kind = .barArrive ∨
      (t.ev c).label.kind = .barWait → (t.ev c).issued? = none := by
    intro c hc
    rcases e : (t.ev c).issued? with _ | p
    · rfl
    · have := hif c (by rw [e]; rfl)
      rcases hc with hc | hc
      · exact absurd hc this.1
      · exact absurd hc this.2
  have ka : (t.ev a).label.kind = .barArrive := by
    rw [← jobEv_kind (pt := jobPt t)]; exact h.1
  have kb : (t.ev b).label.kind = .barWait := by
    rw [← jobEv_kind (pt := jobPt t)]; exact h.2.1
  have la := fix_lab_atJob (none_of a (.inl ka))
  have lb := fix_lab_atJob (none_of b (.inr kb))
  refine .inr ?_
  show ((fixJ t).ev (dbl a)).label.kind = .barArrive ∧
    ((fixJ t).ev (dbl b)).label.kind = .barWait ∧
    ((fixJ t).ev (dbl a)).label.bar = ((fixJ t).ev (dbl b)).label.bar ∧
    ((fixJ t).ev (dbl a)).label.phase = ((fixJ t).ev (dbl b)).label.phase ∧
    ((fixJ t).ev (dbl a)).label.SameCta ((fixJ t).ev (dbl b)).label
  rw [la, lb]
  exact h

/-- At `IssueFence`, an `Ord1` pair of the old per-job image is in the transitive closure of
`Step1` in the fixed image. -/
theorem path_of_ord1J {t : AInterleaving} (hif : IssueFence t) {a b : Fin t.n}
    (h : Ord1 (atJob (jobPt t) t).toTrace a b) :
    TransGen (Step1 (fixJ t).toTrace) (dbl a) (dbl b) := by
  rcases h with h | ⟨x, y, hx, hs, hy⟩
  · exact .single (step_of_poJ h)
  · have h2 : TransGen (Step1 (fixJ t).toTrace) (dbl a) (dbl y) := by
      rcases hx with rfl | hx
      · exact .single (step_of_barJ hif hs)
      · exact .head (step_of_poJ hx) (.single (step_of_barJ hif hs))
    rcases hy with rfl | hy
    · exact h2
    · exact h2.tail (step_of_poJ hy)

/-- **The old per-job check gives the fixed one**, for every async interleaving with a valid
generic image and `IssueFence`: each pair of overlapping writes of the fixed image is the pair
of the old per-job image at half their indices, and its order there (`Ord1`) is a path in the
fixed image (`path_of_ord1J`, `reach_of_path`). So the fixed image orders at least what the old
one does; the re-armed mbarrier kernel of MojoProofTest/BridgeJob.lean passes the fixed check and
fails the old. -/
theorem ordT_of_ordJ {t : AInterleaving} (hv : t.toTrace.Valid) (hif : IssueFence t)
    (h : WWOrd (atJob (jobPt t) t).toTrace) : WWOrdT (fixJ t).toTrace := by
  intro x x' hxx' hw hw' ho1 ho2
  have hw : ((fixJ t).ev x).label.IsWrite := hw
  have hw' : ((fixJ t).ev x').label.IsWrite := hw'
  obtain ⟨px, ix, -⟩ := write_even hw
  obtain ⟨px', ix', -⟩ := write_even hw'
  have ex : dbl (hf t x) = x := Fin.ext (show 2 * (x.1 / 2) = x.1 by omega)
  have ex' : dbl (hf t x') = x' := Fin.ext (show 2 * (x'.1 / 2) = x'.1 by omega)
  have lx := fix_lab_atJob ix
  have lx' := fix_lab_atJob ix'
  rw [ex] at lx
  rw [ex'] at lx'
  have hlt : hf t x < hf t x' := show x.1 / 2 < x'.1 / 2 by
    have : x.1 < x'.1 := hxx'
    omega
  have ho1 : ((fixJ t).ev x).label.addr < ((fixJ t).ev x').label.addr +
      ((fixJ t).ev x').label.size := ho1
  have ho2 : ((fixJ t).ev x').label.addr < ((fixJ t).ev x).label.addr +
      ((fixJ t).ev x).label.size := ho2
  rw [lx] at hw ho1 ho2
  rw [lx'] at hw' ho1 ho2
  obtain ⟨hv', hp', ho⟩ := h (hf t x) (hf t x') hlt hw hw' ho1 ho2
  have ho : Ord1 (atJob (jobPt t) t).toTrace (hf t x) (hf t x') := by
    split at ho; exacts [.inr ho, ho]
  have hp := path_of_ord1J hif ho
  rw [ex, ex'] at hp
  refine ⟨?_, ?_, List.contains_iff_mem.mpr (reach_of_path (fixJ_valid hv) hp)⟩
  · show ((fixJ t).ev x).label.view = ((fixJ t).ev x').label.view
    rw [lx, lx']; exact hv'
  · show ((fixJ t).ev x).label.proxy = ((fixJ t).ev x').label.proxy
    rw [lx, lx']; exact hp'

end MojoProof.Bridge

namespace MojoProof.Sem

open LLVM Relation

/-- Kernel `fn` of `prog`, launched with `L` on arguments `args` and memory `m`, passes the race
check of the fixed per-job image: for every address choice `ch` and oracle that `adm` admits,
the launch starts and, at every choice of the elected lane, every state of every logged run from
`AGrid.init` of its grid with no objects and the empty log has an async interleaving
(`Bridge.ofBulk`) whose fixed per-job image (`Bridge.fixJ`) meets `Bridge.WWOrdT` (decidable at
each state). -/
def Kernel.ABulkOrdF (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem)
    (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) : Prop :=
  ∀ ch oracle, adm ch oracle → ∃ g c, Grid.start prog fn L args m ch oracle = .ok (g, c) ∧
    ∀ pick x, ReflTransGen (AGrid.LBStep L c pick) (AGrid.init ⟨g, Objs.empty⟩, []) x →
      Bridge.WWOrdT (Bridge.fixJ (Bridge.ofBulk L x)).toTrace

/-- **The per-job race check gives the fixed one** (`Bridge.ordT_of_ordJ` at each logged state,
`Bridge.ofBulk_valid`, `Bridge.issueFence_ofBulk`), for every program, kernel, launch, arguments,
memory and admission. -/
theorem Kernel.ABulkOrdJ.fix {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} (h : Kernel.ABulkOrdJ prog fn L args m adm) :
    Kernel.ABulkOrdF prog fn L args m adm :=
  fun ch ω ha =>
    let ⟨g, c, hs, hS⟩ := h ch ω ha
    ⟨g, c, hs, fun pick x hx =>
      Bridge.ordT_of_ordJ (Bridge.ofBulk_valid L x) (Bridge.issueFence_ofBulk L x) (hS pick x hx)⟩

end MojoProof.Sem

namespace MojoProof.Bridge

open Relation

/-- **A kernel passing the fixed per-job check has an allowed fixed image at every logged
state** (B8820), for every program, kernel, launch, arguments, memory and admission with
`Sem.Kernel.ABulkOrdF`, and every admitted address choice and oracle: the launch starts and, at
every choice of the elected lane and every state of every logged run from `AGrid.init`, the
fixed per-job image of its async interleaving is `AllowedJ` at every option, at its
pseudo-threads (`allowedJ_fixJ`, `ofBulk_clauses`, `ofBulk_valid`): in it a copy is ordered
after its issuing thread's events before the issue, and two copies in flight are not in program
order. -/
theorem kernel_agrid_bulkF {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    (h : Sem.Kernel.ABulkOrdF prog fn L args m adm) {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ}
    (ha : adm ch ω) :
    ∃ g₀ c, Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) ∧
      ∀ pick x, ReflTransGen (Sem.AGrid.LBStep L c pick)
          (Sem.AGrid.init ⟨g₀, Sem.Objs.empty⟩, []) x →
        ∀ o, AllowedJ o (jobPt (ofBulk L x)) (fixJ (ofBulk L x)) :=
  let ⟨g, c, hs, hS⟩ := h ch ω ha
  ⟨g, c, hs, fun pick x hx o =>
    allowedJ_fixJ o (ofBulk_clauses L x) (ofBulk_valid L x) (hS pick x hx)⟩

end MojoProof.Bridge
