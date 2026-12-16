import MojoProof.Core.Race
import MojoProof.Sem.Event
import MojoProof.Sem.Mbarrier

/-!
# An mbarrier's phases as events of the memory model

A recorded run of one mbarrier object `o` (MojoProof/Sem/Mbarrier.lean's `MbarState`) names who
performs each operation (`MLbl`): an agent's operation on the object (`MbarState.step`), a
thread's parity wait, an access, or a thread's `fence.proxy.async`. `mbarEvs` gives its events
(MojoProof/Sem/Event.lean), `none` at undefined behavior: an arrive-on, an expect-tx arrive or a
complete-tx in phase `P` releases phase `P` of `o` (`Ev.arrive`; a job's complete-tx is by its
writing side `dst j`); a complete-tx by job `j`'s writing side is the completion of a bulk copy,
so before its release it is the job's landing as a bulk copy (`Ev.land j true`: the implicit
async-to-generic proxy fence of the completion, docs/TRUST.md T13's reading of PTX ISA 9.5,
sections 8.6 and 9.7.10.28.2, then the release of the job's completion, which no event of an
mbarrier run acquires), while a thread's complete-tx (mbarrier.complete_tx) brings no fence; a
`fence.proxy.async` is a fence each way between the proxies (`Ev.proxyFence`); the
issue of `cp.async.mbarrier.arrive` adds no event (its asynchronous arrive-on is a later arrive-on
of the job); a wait at phase `P` whose parity names the phase before (`MbarState.parityDone`)
acquires phase `P - 1` (`Ev.acquire`; section 9.7.15.16.19, the reading of docs/TRUST.md T13); a
wait that reports the phase incomplete, or one at phase 0 (whose parity names no phase, the
caller's obligation of `MbarState.parityDone`), adds no edge.

* `mbarEvs_order`: in the core trace of every recorded run from every object that is not a job's
  completion (`∀ j, o ≠ .job j`, so that a landing's release is not one of `o`), every release of a
  phase `ph` of `o` comes before every acquire of `ph`: a wait acquires only a phase that its
  object completed, so after every arrival of that phase. Every object state, every run.
* `mbarEvs_hb`: so every access by an agent before its arrival in phase `ph` happens before every
  later event of a thread whose wait acquires `ph`: the arrivals' and complete-tx's writes are
  released to every wait that observes the parity flip. Every run.

An async-proxy write before the release is ordered before a generic-proxy read after the acquire
only through a proxy fence between them (the core's `Ordered`): the landing's, or a
`fence.proxy.async`. The instances, a completed phase and its racy twin (a read of the copied
bytes without the wait), are MojoProofTest/MbarEv.lean's; a bulk copy's async-proxy write read
after the completed phase, a thread's async-proxy write with and without `fence.proxy.async`, and
the twin without the wait are MojoProofTest/MbarProxy.lean's. Not here: the grid does not run
mbarriers (the limits of MojoProof/Sem/Mbarrier.lean), and the scope of an arrive (`.cta`,
`.cluster`) is not modelled: every release reaches every acquire of its phase.
-/

namespace MojoProof.Sem

open MojoProof.Core

/-- One step of a recorded run of an mbarrier object: agent `w`'s operation `x` on it, thread
`t`'s `mbarrier.try_wait.parity` or `test_wait.parity` with parity `p`, an access, or thread `t`'s
`fence.proxy.async`. -/
inductive MLbl
  /-- Agent `w` performs operation `x` on the object. -/
  | op (w : AAgent) (x : MbarState.MbarOp)
  /-- Thread `t` waits on the phase of parity `p`. -/
  | wait (t : Nat) (p : Nat)
  /-- The access `a`. -/
  | access (a : AAccess)
  /-- Thread `t`'s `fence.proxy.async`. -/
  | fence (t : Nat)

/-- Whether a wait with parity `p` at object state `s` acquires a phase: `p`'s phase is complete
(`MbarState.parityDone`) and a phase before the current one exists. -/
def MbarState.acquires (s : MbarState) (p : Nat) : Bool := s.parityDone p && 0 < s.phase

/-- One label's object state after it and its events, at object `o` in state `s`; `none` at
undefined behavior. An arrive-on, expect-tx arrive or complete-tx releases the current phase; a
complete-tx by the writing side of job `j` (the completion of a bulk copy) is first the job's
landing as a bulk copy (`Ev.land j true`: the implicit async-to-generic proxy fence of its
completion, then the release of the job's completion, which no event of such a run acquires); a
cp.async arrive's issue adds no event; a wait that acquires (`MbarState.acquires`) acquires the
phase before the current one, else adds no event; an access is itself; a `fence.proxy.async` is
`Ev.proxyFence`. -/
def MLbl.step (o : SyncObj) (s : MbarState) : MLbl → Option (MbarState × List Ev)
  | .op w x => (MbarState.step x s).map fun s' =>
    (s', match x, w with
      | .cpIssue _, _ => []
      | .completeTx _, .job (j, true) => [.land j true, .arrive w o s.phase]
      | _, _ => [.arrive w o s.phase])
  | .wait t p => some (s, if s.acquires p then [.acquire t o (s.phase - 1)] else [])
  | .access a => some (s, [.access a])
  | .fence t => some (s, [.proxyFence t])

/-- The events of a recorded run `ls` of object `o` from state `s`, in order; `none` at undefined
behavior. -/
def mbarEvs (o : SyncObj) (s : MbarState) : List MLbl → Option (List Ev)
  | [] => some []
  | l :: ls => (l.step o s).bind fun r => (mbarEvs o r.1 ls).map (r.2 ++ ·)

private theorem trace_cons (e : Ev) (es : List Ev) : Ev.trace (e :: es) = e.core ++ Ev.trace es :=
  List.flatMap_cons ..

/-- The ordering of the phases of `o` in core trace `tr`, with the bounds the induction carries:
every release names phase `p` or later, every acquire phase `p - 1` or later, and every release
of a phase is before every acquire of it. -/
private def Ok (o : SyncObj) (p : Nat) (tr : List asig.Event) : Prop :=
  (∀ (i : Nat) (w : AAgent) (ph : Nat), tr[i]? = some (.rel w o ph) → p ≤ ph) ∧
  (∀ (k : Nat) (t : AAgent) (ph : Nat), tr[k]? = some (.acq t o ph) → p ≤ ph + 1) ∧
  (∀ (i k : Nat) (w t : AAgent) (ph : Nat), tr[i]? = some (.rel w o ph) →
    tr[k]? = some (.acq t o ph) → i < k)

private theorem Ok.mono {o : SyncObj} {p q : Nat} {tr : List asig.Event} (h : Ok o q tr)
    (hpq : p ≤ q) : Ok o p tr :=
  ⟨fun i w ph hi => hpq.trans (h.1 i w ph hi), fun k t ph hk => hpq.trans (h.2.1 k t ph hk), h.2.2⟩

/-- An event that is neither a release nor an acquire of `o` keeps `Ok`. -/
private theorem Ok.quiet {o : SyncObj} {p : Nat} {tr : List asig.Event} {e : asig.Event}
    (hr : ∀ (w : AAgent) (ph : Nat), e ≠ .rel w o ph)
    (ha : ∀ (t : AAgent) (ph : Nat), e ≠ .acq t o ph) (h : Ok o p tr) : Ok o p (e :: tr) := by
  refine ⟨fun i w ph hi => ?_, fun k t ph hk => ?_, fun i k w t ph hi hk => ?_⟩
  · cases i with
    | zero => exact absurd (Option.some.inj hi) (hr w ph)
    | succ i => exact h.1 i w ph (by simpa using hi)
  · cases k with
    | zero => exact absurd (Option.some.inj hk) (ha t ph)
    | succ k => exact h.2.1 k t ph (by simpa using hk)
  · cases i with
    | zero => exact absurd (Option.some.inj hi) (hr w ph)
    | succ i =>
      cases k with
      | zero => exact absurd (Option.some.inj hk) (ha t ph)
      | succ k => exact Nat.succ_lt_succ (h.2.2 i k w t ph (by simpa using hi) (by simpa using hk))

/-- A release of phase `p` keeps `Ok` at `p`. -/
private theorem Ok.rel {o : SyncObj} {p : Nat} {tr : List asig.Event} (w : AAgent)
    (h : Ok o p tr) : Ok o p (.rel w o p :: tr) := by
  refine ⟨fun i w' ph hi => ?_, fun k t ph hk => ?_, fun i k w' t ph hi hk => ?_⟩
  · cases i with
    | zero => simp at hi; omega
    | succ i => exact h.1 i w' ph (by simpa using hi)
  · cases k with
    | zero => simp at hk
    | succ k => exact h.2.1 k t ph (by simpa using hk)
  · cases k with
    | zero => simp at hk
    | succ k =>
      cases i with
      | zero => omega
      | succ i => exact Nat.succ_lt_succ (h.2.2 i k w' t ph (by simpa using hi) (by simpa using hk))

/-- An acquire of phase `p - 1`, for `0 < p`, keeps `Ok` at `p`. -/
private theorem Ok.acq {o : SyncObj} {p : Nat} {tr : List asig.Event} (t : AAgent) (hp : 0 < p)
    (h : Ok o p tr) : Ok o p (.acq t o (p - 1) :: tr) := by
  refine ⟨fun i w ph hi => ?_, fun k t' ph hk => ?_, fun i k w t' ph hi hk => ?_⟩
  · cases i with
    | zero => simp at hi
    | succ i => exact h.1 i w ph (by simpa using hi)
  · cases k with
    | zero => simp at hk; omega
    | succ k => exact h.2.1 k t' ph (by simpa using hk)
  · cases i with
    | zero => simp at hi
    | succ i =>
      have := h.1 i w ph (by simpa using hi)
      cases k with
      | zero =>
        simp at hk
        omega
      | succ k => exact Nat.succ_lt_succ (h.2.2 i k w t' ph (by simpa using hi) (by simpa using hk))

/-- The ordering of a run's phases, for every object that is not a job's completion. -/
private theorem order_aux (o : SyncObj) (ho : ∀ j, o ≠ .job j) :
    ∀ (ls : List MLbl) (s : MbarState) (es : List Ev), mbarEvs o s ls = some es →
      Ok o s.phase (Ev.trace es)
  | [], s, es, h => by
    cases h
    simp [Ok, Ev.trace]
  | l :: ls, s, es, h => by
    simp only [mbarEvs, Option.bind_eq_some_iff, Option.map_eq_some_iff] at h
    obtain ⟨⟨s', hd⟩, hl, rest, hr, rfl⟩ := h
    have ih := order_aux o ho ls s' rest hr
    have qa : ∀ a : AAccess,
        (∀ (w : AAgent) (ph : Nat), (Core.Event.access a : asig.Event) ≠ .rel w o ph) ∧
        (∀ (t : AAgent) (ph : Nat), (Core.Event.access a : asig.Event) ≠ .acq t o ph) :=
      fun _ => ⟨fun _ _ h => (nomatch h), fun _ _ h => nomatch h⟩
    have qf : ∀ (u : AAgent) (x y : Proxy),
        (∀ (w : AAgent) (ph : Nat), (Core.Event.fence u x y : asig.Event) ≠ .rel w o ph) ∧
        (∀ (t : AAgent) (ph : Nat), (Core.Event.fence u x y : asig.Event) ≠ .acq t o ph) :=
      fun _ _ _ => ⟨fun _ _ h => (nomatch h), fun _ _ h => nomatch h⟩
    cases l with
    | op w x =>
      simp only [MLbl.step, Option.map_eq_some_iff, Prod.mk.injEq] at hl
      obtain ⟨u, hu, rfl, rfl⟩ := hl
      have hle : s.phase ≤ u.phase := by rcases MbarState.step_phase hu with h | h <;> omega
      have im := ih.mono hle
      cases x with
      | cpIssue _ => simpa using im
      | completeTx n =>
        rcases w with t | ⟨j, _ | _⟩
        · simpa [trace_cons, Ev.core] using im.rel (.thread t)
        · simpa [trace_cons, Ev.core] using im.rel (.job (j, false))
        · have hj : ∀ (w : AAgent) (ph : Nat),
              (Core.Event.rel (dst j) (.job j) 0 : asig.Event) ≠ .rel w o ph := by
            intro w ph h
            injection h with _ h2
            exact ho j h2.symm
          simp only [List.cons_append, List.nil_append, trace_cons, Ev.core, ite_true]
          exact (((im.rel _).quiet hj (fun _ _ h => nomatch h)).quiet (qf _ _ _).1 (qf _ _ _).2)
      | arrive c => simpa [trace_cons, Ev.core] using im.rel w
      | arriveExpectTx n => simpa [trace_cons, Ev.core] using im.rel w
    | wait t p =>
      simp only [MLbl.step, Option.some.injEq, Prod.mk.injEq] at hl
      obtain ⟨rfl, rfl⟩ := hl
      by_cases hq : s.acquires p
      · have hp : 0 < s.phase := by
          simp only [MbarState.acquires, Bool.and_eq_true, decide_eq_true_eq] at hq
          exact hq.2
        simpa [hq, trace_cons, Ev.core] using ih.acq (.thread t) hp
      · simpa [hq] using ih
    | access a =>
      simp only [MLbl.step, Option.some.injEq, Prod.mk.injEq] at hl
      obtain ⟨rfl, rfl⟩ := hl
      simpa [trace_cons, Ev.core] using ih.quiet (qa a).1 (qa a).2
    | fence t =>
      simp only [MLbl.step, Option.some.injEq, Prod.mk.injEq] at hl
      obtain ⟨rfl, rfl⟩ := hl
      simpa [trace_cons, Ev.core] using
        (ih.quiet (qf _ _ _).1 (qf _ _ _).2).quiet (qf _ _ _).1 (qf _ _ _).2

/-- **A wait acquires a phase only after every release of it**, for every object `o` that is not
a job's completion, state `s` and recorded run `ls` with events `es`: in the core trace, every
release of phase `ph` of `o` (an arrival in phase `ph`) is before every acquire of `ph` (a wait
that observed the parity flip of `ph`'s completion). -/
theorem mbarEvs_order {o : SyncObj} (ho : ∀ j, o ≠ .job j) {s : MbarState} {ls : List MLbl}
    {es : List Ev} (h : mbarEvs o s ls = some es) {i k : Nat} {w : AAgent} {t : AAgent} {ph : Nat}
    (hi : (Ev.trace es)[i]? = some (.rel w o ph)) (hk : (Ev.trace es)[k]? = some (.acq t o ph)) :
    i < k :=
  (order_aux o ho ls s es h).2.2 i k w t ph hi hk

/-- **A phase's arrivals release their agents' earlier accesses to every wait that observes its
completion**, for every object `o` that is not a job's completion, state `s` and recorded run
`ls` with events `es`: an access by agent `w` at `x`, before `w`'s release of phase `ph` at `i`
(an arrival or a complete-tx of phase `ph`), happens before every event of thread `t` at `l` after
`t`'s acquire of `ph` at `k` (a wait that returned True for `ph`). -/
theorem mbarEvs_hb {o : SyncObj} (ho : ∀ j, o ≠ .job j) {s : MbarState} {ls : List MLbl}
    {es : List Ev} (h : mbarEvs o s ls = some es) {x i k l t ph : Nat} {w : AAgent} {a : AAccess}
    {e : AEvent}
    (hx : (Ev.trace es)[x]? = some (.access a)) (ha : a.who = w) (hxi : x < i)
    (hi : (Ev.trace es)[i]? = some (.rel w o ph))
    (hk : (Ev.trace es)[k]? = some (.acq (.thread t) o ph)) (hkl : k < l)
    (hl : (Ev.trace es)[l]? = some e) (he : .thread t ∈ e.agents) : HB asig (Ev.trace es) x l := by
  have hik := mbarEvs_order ho h hi hk
  have e1 : edge asig (Ev.trace es) x i = true := by
    simp [edge, hxi, hx, hi, Event.agents, ha]
  have e2 : edge asig (Ev.trace es) i k = true := by
    simp [edge, hik, hi, hk, Event.relAcq]
  have e3 : edge asig (Ev.trace es) k l = true := by
    simp only [edge, hkl, hk, hl, decide_true, Bool.true_and, Option.any_some]
    exact Bool.or_eq_true_iff.2 (.inl (List.any_eq_true.2
      ⟨.thread t, List.mem_singleton_self _, decide_eq_true he⟩))
  exact .tail (.tail (.single e1) e2) e3

end MojoProof.Sem
