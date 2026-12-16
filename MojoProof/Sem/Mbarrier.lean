/-!
# Mbarrier: the phases and counts of one mbarrier object

An mbarrier object (PTX ISA 9.5, section 9.7.15.16, "a barrier created in shared memory") of
`.layout::v0`, the layout of every `mbarrier.init` the importer reads (`MojoProof.LLVM.Mbar`;
docs/TRUST.md, T27), as a state and its operations. Section 9.7.15.16.3: the object "keeps track
of the following information : Current primary and conditional phases of the mbarrier object;
Count of pending arrivals for the current phase of the mbarrier object; Count of expected
arrivals for the next phase of the mbarrier object; Count of pending asynchronous memory
operations (or transactions) tracked by the current phase of the mbarrier object. This is also
referred to as tx-count". At `.layout::v0` the two phases advance together (9.7.15.16.5.2: "both
phases advancing in unison"), so one phase number stands for both.

Definitions:
* `MbarState`: the phase number, the pending and expected arrival counts and the tx-count;
  `MbarState.Valid`: the counts in the ranges of Table 43 at `.layout::v0` (expected arrivals 1 to
  2^20 - 1, pending arrivals 0 to 2^20 - 1, tx-count -(2^20 - 1) to 2^20 - 1);
* `MbarState.init`: `mbarrier.init` (9.7.15.16.12), `none` (undefined behavior) at a count out of
  range;
* `MbarState.settle`: the phase transition of 9.7.15.16.8, taken when the pending arrivals and
  the tx-count are zero;
* `MbarOp` and `MbarState.step`: an arrive-on of a count (9.7.15.16.9; `mbarrier.arrive`, count
  1), mbarrier.arrive.expect_tx (an expect-tx, 9.7.15.16.6.1, then an arrive-on of 1), the issue
  of `cp.async.mbarrier.arrive` with or without `.noinc` (9.7.15.16.18: the increment of the
  pending count; its asynchronous arrive-on is an arrive-on of 1), and a complete-tx
  (9.7.15.16.6.2), each `none` when a count leaves Table 43's range; `MbarState.run`: a list of
  them in order;
* `MbarState.parityDone`: `mbarrier.test_wait.parity` and `mbarrier.try_wait.parity`'s
  `waitComplete` (9.7.15.16.19): "test for the completion of the phase indicated by the integer
  parity of the operand phaseParity, which denotes either the current phase or the immediately
  preceding phase"; "the current incomplete phase, for which waitComplete returns False"; "the
  immediately preceding phase, for which waitComplete returns True".

Proved: `MbarState.init_valid` (an initialized object is valid, at phase 0, with its phase
incomplete); `MbarState.step_valid` (every operation keeps the object valid); `MbarState.step_phase`
(an operation advances the phase by at most one); `MbarState.arrives_run` (`k` arrivals of 1 on an
object at the start of a phase with `k` pending arrivals and no transaction pending complete the
phase exactly at the `k`-th, and the next phase starts with the expected count pending);
`MbarState.parityDone_iff` (the parity rule); and the ordering the waits rest on,
`MbarState.wait_after_arrivals`: in every run of operations from a valid object at phase `p`, if a
parity wait on `p`'s parity reports the phase complete at the end and the object is then at most
one phase further on (the waits are defined only there), the run made at least as many arrivals as
were pending at its start. So a thread whose wait on phase `p` returns True comes after every
arrival phase `p` waited for; section 9.7.15.16.19 makes that the ordering of memory: "All memory
accesses (except async operations) requested prior, in program order, to mbarrier.arrive having
release semantics during the completed phase by the participating threads of the CTA are performed
and are visible to the executing thread". The tx-count: `MbarState.run_tx` (a run changes it by
its operations' `MbarState.MbarOp.txDelta`) and `MbarState.wait_after_tx` (in the same runs, the
wait's phase completed at a first part of the run that made the pending arrivals and whose
expect-tx and complete-tx counts cancel the start's tx-count), for every run of operations.

Limits: one object; `.layout::v0` only (no payload report, no conditional phase of its own); no
`mbarrier.inval` (no kernel of the sweep calls it), and no expect_tx outside an arrive; the
`state` an arrive returns and test_wait without `.parity` are not modelled; which thread
performs an operation, the cluster's objects (`.shared::cluster`) and the wait's `.acquire` are
not modelled here. The grid does not run this model: `MojoProof.Sem.Grid.fire` refuses every
mbarrier operation but fence.mbarrier_init, which does nothing (`MojoProof.Sem.intrinsic`), so
no theorem about a kernel rests on it.
-/

namespace MojoProof.Sem

/-- The contents of an mbarrier object of `.layout::v0` (PTX ISA 9.5, section 9.7.15.16.3). -/
structure MbarState where
  /-- Builds a state from its phase and counts. -/
  mk ::
  /-- The current phase, primary and conditional (they advance in unison at `.layout::v0`). -/
  phase : Nat
  /-- The count of pending arrivals for the current phase. -/
  pending : Nat
  /-- The count of expected arrivals for the next phase. -/
  expected : Nat
  /-- The tx-count: the asynchronous transactions the current phase still waits for. -/
  tx : Int
  deriving DecidableEq, Repr

namespace MbarState

/-- The largest count of `.layout::v0` (Table 43: expected and pending arrivals at most
2^20 - 1, the tx-count between -(2^20 - 1) and 2^20 - 1). -/
def maxCount : Nat := 2 ^ 20 - 1

/-- The counts are in the ranges of Table 43 at `.layout::v0`: expected arrivals from 1, pending
arrivals from 0, each at most `maxCount`, and the tx-count within `maxCount` of zero. -/
def Valid (s : MbarState) : Prop :=
  1 ≤ s.expected ∧ s.expected ≤ maxCount ∧ s.pending ≤ maxCount ∧
    -(maxCount : Int) ≤ s.tx ∧ s.tx ≤ maxCount

/-- `mbarrier.init` with count `count` (section 9.7.15.16.12): "The primary and conditional
phases are initialized to zero. The expected arrival and pending arrival counts are initialized to
count. The initial transaction count tx-count is initialized to zero"; a count outside "[1, …,
2^20 - 1] for mbarrier with .layout::v0" is undefined behavior (`none`). -/
def init (count : Nat) : Option MbarState :=
  if 1 ≤ count ∧ count ≤ maxCount then some ⟨0, count, count, 0⟩ else none

/-- The current phase is complete (section 9.7.15.16.8, "Current primary phase completion
requirements"): "The count of the pending arrivals has reached zero. The tx-count has reached
zero." -/
def complete (s : MbarState) : Bool := s.pending == 0 && s.tx == 0

/-- The phase transition (section 9.7.15.16.8, "Phase transition"): when the current phase is
complete, "The mbarrier object transitions to the next primary and conditional phases. The pending
arrival count is reinitialized to the expected arrival count". -/
def settle (s : MbarState) : MbarState :=
  if s.complete then { s with phase := s.phase + 1, pending := s.expected } else s

/-- `s` when its counts are in Table 43's ranges (`Valid`), else `none`: a count out of range is
undefined behavior ("The value of the operand count must be in the range as specified in Contents
of the mbarrier object", 9.7.15.16.16; "should not exceed the limit", 9.7.15.16.18). -/
def checked (s : MbarState) : Option MbarState :=
  if 1 ≤ s.expected ∧ s.expected ≤ maxCount ∧ s.pending ≤ maxCount ∧
    -(maxCount : Int) ≤ s.tx ∧ s.tx ≤ maxCount then some s else none

/-- The operations on an mbarrier object after its `mbarrier.init`. -/
inductive MbarOp
  /-- An arrive-on operation with count `c` (section 9.7.15.16.9): "the pending arrival count is
  decremented by count", then the phase completes if it can; `mbarrier.arrive.shared` is the
  count 1, and so is the asynchronous arrive-on of `cp.async.mbarrier.arrive`. -/
  | arrive (c : Nat)
  /-- `mbarrier.arrive.expect_tx` with `txCount` `n` (section 9.7.15.16.16): an expect-tx
  operation, which "increases the tx-count of an mbarrier object by the value specified by
  expectCount" (9.7.15.16.6.1), then an arrive-on of 1. -/
  | arriveExpectTx (n : Nat)
  /-- The issue of `cp.async.mbarrier.arrive`, `.noinc` when `noinc` (section 9.7.15.16.18):
  without `.noinc`, "the pending count of the mbarrier object is incremented by 1 prior to the
  asynchronous arrive-on operation"; with it, nothing. -/
  | cpIssue (noinc : Bool)
  /-- A complete-tx operation with `completeCount` `n` (section 9.7.15.16.6.2): "tx-count is
  decremented by completeCount", then the phase completes if it can. -/
  | completeTx (n : Nat)
  deriving DecidableEq, Repr

/-- An arrive-on of count `c` (section 9.7.15.16.9); `none` when it would take the pending count
below zero, Table 43's minimum. -/
def arriveOn (c : Nat) (s : MbarState) : Option MbarState :=
  if c ≤ s.pending then some (settle { s with pending := s.pending - c }) else none

/-- One operation on the object (`MbarOp`), `none` at undefined behavior. The caller's obligation,
which `step` and `run` do not check: section 9.7.15.16.5.1 requires that "For each primary phase of
the mbarrier object, at least one test_wait or try_wait operation must be performed which returns
True for waitComplete before an arrive-on operation in the subsequent primary phase", so a list of
operations that completes a phase and arrives again with no such wait between is not a run PTX
defines, though `run` gives it a state. -/
def step : MbarOp → MbarState → Option MbarState
  | .arrive c, s => arriveOn c s
  | .arriveExpectTx n, s => (checked { s with tx := s.tx + n }).bind (arriveOn 1)
  | .cpIssue noinc, s => if noinc then some s else checked { s with pending := s.pending + 1 }
  | .completeTx n, s => (checked { s with tx := s.tx - n }).map settle

/-- The operations `ops` in order. -/
def run : List MbarOp → MbarState → Option MbarState
  | [], s => some s
  | op :: ops, s => (step op s).bind (run ops)

/-- The arrivals operation `op` makes: its arrive-on's count (1 for `mbarrier.arrive.expect_tx`),
none for the others. -/
def MbarOp.arrivals : MbarOp → Nat
  | .arrive c => c
  | .arriveExpectTx _ => 1
  | .cpIssue _ | .completeTx _ => 0

/-- The waits' answer at parity `p` (section 9.7.15.16.19, `.parity`): the phase that `p`'s parity
names is complete. Of the current phase and the one before it, the only two a wait may name, the
current one is incomplete and the one before it complete, and an even phase "has integer parity 0
and an odd phase has integer parity of 1", so the answer is that `p`'s parity is not the current
phase's. The caller's obligation: `p` names the current phase or the one before it, which exists
(the phase is at least 1 for the one before); at phase 0 a parity of 1 names no phase, and the
answer `true` here is not one the section gives. -/
def parityDone (s : MbarState) (p : Nat) : Bool := s.phase % 2 != p % 2

/-- **The parity rule**, for every object and parity: a parity wait reports the phase complete
exactly when the parity is not the current phase's. -/
theorem parityDone_iff (s : MbarState) (p : Nat) : s.parityDone p = true ↔ s.phase % 2 ≠ p % 2 := by
  simp [parityDone]

/-- **An initialized object is valid**, for every count: when `mbarrier.init` is defined, the
object is in Table 43's ranges, at phase 0, with its phase incomplete (`count` arrivals pending). -/
theorem init_valid {count : Nat} {s : MbarState} (h : init count = some s) :
    s.Valid ∧ s.phase = 0 ∧ s.pending = count ∧ s.complete = false := by
  unfold init at h
  split at h
  · cases h
    rename_i hc
    refine ⟨⟨hc.1, hc.2, hc.2, by simp only; omega, by simp only; omega⟩, rfl, rfl, ?_⟩
    simp only [complete, Bool.and_eq_false_iff, beq_eq_false_iff_ne]
    left; omega
  · cases h

/-- `checked` gives back its state, which is then valid. -/
theorem checked_valid {s t : MbarState} (h : checked s = some t) : t = s ∧ t.Valid := by
  unfold checked at h
  split at h
  · cases h; exact ⟨rfl, by assumption⟩
  · cases h

/-- The transition keeps a valid object valid (the pending count becomes the expected one). -/
theorem settle_valid {s : MbarState} (h : s.Valid) : (settle s).Valid := by
  unfold settle
  split
  · exact ⟨h.1, h.2.1, h.2.1, h.2.2.2⟩
  · exact h

/-- The transition advances the phase by one exactly when the phase is complete. -/
theorem settle_phase (s : MbarState) :
    (settle s).phase = if s.complete then s.phase + 1 else s.phase := by
  unfold settle; split <;> rfl

/-- **Every operation keeps the object valid**, for every operation: from a valid object, a
defined operation gives a valid one. -/
theorem step_valid {op : MbarOp} {s t : MbarState} (hs : s.Valid) (h : step op s = some t) :
    t.Valid := by
  have arr : ∀ {c} {u : MbarState}, u.Valid → arriveOn c u = some t → t.Valid := by
    intro c u hu h
    unfold arriveOn at h
    split at h
    · cases h
      exact settle_valid ⟨hu.1, hu.2.1, by have := hu.2.2.1; simp only; omega, hu.2.2.2⟩
    · cases h
  cases op with
  | arrive c => exact arr hs h
  | arriveExpectTx n =>
    simp only [step, Option.bind_eq_some_iff] at h
    obtain ⟨u, hu, h⟩ := h
    exact arr (checked_valid hu).2 h
  | cpIssue noinc =>
    simp only [step] at h
    split at h
    · cases h; exact hs
    · exact (checked_valid h).2
  | completeTx n =>
    simp only [step, Option.map_eq_some_iff] at h
    obtain ⟨u, hu, rfl⟩ := h
    exact settle_valid (checked_valid hu).2

/-- What one operation does to the phase and the pending arrivals: it advances the phase by one or
keeps it; when it advances it, the operation's arrivals were at least the pending ones, and when it
keeps it, the pending arrivals after it and its arrivals make at least those before it. -/
theorem step_phase {op : MbarOp} {s t : MbarState} (h : step op s = some t) :
    (t.phase = s.phase + 1 ∧ s.pending ≤ op.arrivals) ∨
      (t.phase = s.phase ∧ s.pending ≤ t.pending + op.arrivals) := by
  have arr : ∀ {c} {u : MbarState}, u.phase = s.phase → u.pending = s.pending →
      arriveOn c u = some t →
      (t.phase = s.phase + 1 ∧ s.pending ≤ c) ∨ (t.phase = s.phase ∧ s.pending ≤ t.pending + c) := by
    intro c u hp hq h
    unfold arriveOn at h
    split at h
    · cases h
      rename_i hc
      unfold settle complete
      by_cases hz : u.pending - c = 0 ∧ u.tx = 0
      · left; simp only [hz, beq_self_eq_true, Bool.and_self, ite_true]; omega
      · right
        have : (u.pending - c == 0 && u.tx == 0) = false := by
          simp only [Bool.and_eq_false_iff, beq_eq_false_iff_ne, ne_eq]; omega
        simp only [this, Bool.false_eq_true, ite_false]; omega
    · cases h
  cases op with
  | arrive c =>
    rcases arr rfl rfl h with h | h
    · left; exact h
    · right; exact h
  | arriveExpectTx n =>
    simp only [step, Option.bind_eq_some_iff] at h
    obtain ⟨u, hu, h⟩ := h
    obtain ⟨rfl, -⟩ := checked_valid hu
    exact arr (c := 1) (u := { s with tx := s.tx + n }) rfl rfl h
  | cpIssue noinc =>
    simp only [step] at h
    right
    split at h
    · cases h; exact ⟨rfl, by simp [MbarOp.arrivals]⟩
    · obtain ⟨rfl, -⟩ := checked_valid h
      exact ⟨rfl, by simp only [MbarOp.arrivals]; omega⟩
  | completeTx n =>
    simp only [step, Option.map_eq_some_iff] at h
    obtain ⟨u, hu, rfl⟩ := h
    obtain ⟨rfl, -⟩ := checked_valid hu
    rw [settle_phase]
    split
    · rename_i hc
      simp only [complete, Bool.and_eq_true, beq_iff_eq] at hc
      left; exact ⟨rfl, by simp only [MbarOp.arrivals]; omega⟩
    · right; unfold settle
      split
      · contradiction
      · exact ⟨rfl, by simp [MbarOp.arrivals]⟩

/-- In every run of operations, the phase never goes back. -/
theorem run_phase_le : ∀ {ops : List MbarOp} {s t : MbarState}, run ops s = some t →
    s.phase ≤ t.phase
  | [], s, t, h => by cases h; omega
  | op :: ops, s, t, h => by
    simp only [run, Option.bind_eq_some_iff] at h
    obtain ⟨u, hu, h⟩ := h
    have := run_phase_le h
    rcases step_phase hu with ⟨e, -⟩ | ⟨e, -⟩ <;> omega

/-- In every run of operations from object `s` that ends at a later phase than `s`'s, the
operations' arrivals are at least the arrivals `s` had pending. -/
theorem run_arrivals : ∀ {ops : List MbarOp} {s t : MbarState}, run ops s = some t →
    s.phase < t.phase → s.pending ≤ (ops.map MbarOp.arrivals).sum
  | [], s, t, h, hp => by cases h; omega
  | op :: ops, s, t, h, hp => by
    simp only [run, Option.bind_eq_some_iff] at h
    obtain ⟨u, hu, h⟩ := h
    simp only [List.map_cons, List.sum_cons]
    rcases step_phase hu with ⟨e, hle⟩ | ⟨e, hle⟩
    · omega
    · have := run_arrivals h (by omega)
      omega

/-- **A completed wait comes after the phase's arrivals**, for every run of operations: from an
object `s` at phase `p`, a run that ends at an object at most one phase further on, at which a
parity wait on `p`'s parity reports the phase complete, made at least `s.pending` arrivals (by
`step_phase`, the phase advances only at an operation whose arrivals end the pending ones, and
arrivals are the only operations that lower them). -/
theorem wait_after_arrivals {ops : List MbarOp} {s t : MbarState} (h : run ops s = some t)
    (hnear : t.phase ≤ s.phase + 1) (hw : t.parityDone s.phase = true) :
    s.pending ≤ (ops.map MbarOp.arrivals).sum := by
  apply run_arrivals h
  rw [parityDone_iff] at hw
  have hle := run_phase_le h
  rcases Nat.lt_or_ge s.phase t.phase with hl | hl
  · exact hl
  · exact absurd (by rw [show t.phase = s.phase by omega]) hw

/-- The change operation `op` makes to the tx-count: `n` for mbarrier.arrive.expect_tx's
expect-tx of `n` (section 9.7.15.16.6.1), `-n` for a complete-tx of `n` (9.7.15.16.6.2), none for
the others. -/
def MbarOp.txDelta : MbarOp → Int
  | .arriveExpectTx n => n
  | .completeTx n => -n
  | .arrive _ | .cpIssue _ => 0

/-- The transition leaves the tx-count as it is. -/
theorem settle_tx (s : MbarState) : (settle s).tx = s.tx := by
  unfold settle; split <;> rfl

/-- What one operation does to the tx-count, for every operation: it adds the operation's change
(`MbarOp.txDelta`), and when the operation advances the phase the tx-count after it is zero (the
phase completes only at a zero tx-count, 9.7.15.16.8). -/
theorem step_tx {op : MbarOp} {s t : MbarState} (h : step op s = some t) :
    t.tx = s.tx + op.txDelta ∧ (t.phase = s.phase + 1 → t.tx = 0) := by
  have arr : ∀ {c} {u : MbarState}, arriveOn c u = some t →
      t.tx = u.tx ∧ (t.phase = u.phase + 1 → t.tx = 0) := by
    intro c u h
    unfold arriveOn at h
    split at h
    · cases h
      unfold settle complete
      split
      · rename_i hc
        simp only [Bool.and_eq_true, beq_iff_eq] at hc
        exact ⟨rfl, fun _ => hc.2⟩
      · exact ⟨rfl, fun e => by simp only at e; omega⟩
    · cases h
  cases op with
  | arrive c =>
    obtain ⟨h1, h2⟩ := arr h
    exact ⟨by simp [h1, MbarOp.txDelta], h2⟩
  | arriveExpectTx n =>
    simp only [step, Option.bind_eq_some_iff] at h
    obtain ⟨u, hu, h⟩ := h
    obtain ⟨rfl, -⟩ := checked_valid hu
    obtain ⟨h1, h2⟩ := arr h
    exact ⟨by simp [h1, MbarOp.txDelta], h2⟩
  | cpIssue noinc =>
    simp only [step] at h
    split at h
    · cases h; exact ⟨by simp [MbarOp.txDelta], fun e => by omega⟩
    · obtain ⟨rfl, -⟩ := checked_valid h
      exact ⟨by simp [MbarOp.txDelta], fun e => by simp only at e; omega⟩
  | completeTx n =>
    simp only [step, Option.map_eq_some_iff] at h
    obtain ⟨u, hu, rfl⟩ := h
    obtain ⟨rfl, -⟩ := checked_valid hu
    refine ⟨by simp [settle_tx, MbarOp.txDelta, Int.sub_eq_add_neg], fun e => ?_⟩
    unfold settle at e ⊢
    split
    · rename_i hc
      simp only [complete, Bool.and_eq_true, beq_iff_eq] at hc
      exact hc.2
    · rename_i hc; simp only [hc, Bool.false_eq_true, ite_false] at e; omega

/-- A run of two lists of operations is the run of the first, then the run of the second. -/
theorem run_append : ∀ (a b : List MbarOp) (s : MbarState), run (a ++ b) s = (run a s).bind (run b)
  | [], b, s => by simp [run]
  | op :: a, b, s => by
    simp only [List.cons_append, run]
    cases step op s <;> simp [run_append a b]

/-- **The phase's first completion**, for every run of operations that ends at a later phase than
its start: the run is a part that stays at the start's phase, one operation that advances it by
one, and the rest. -/
theorem run_advance : ∀ {ops : List MbarOp} {s t : MbarState}, run ops s = some t →
    s.phase < t.phase → ∃ ops₁ op ops₂ u v, ops = ops₁ ++ op :: ops₂ ∧ run ops₁ s = some u ∧
      u.phase = s.phase ∧ step op u = some v ∧ v.phase = s.phase + 1 ∧ run ops₂ v = some t
  | [], s, t, h, hp => by cases h; omega
  | op :: ops, s, t, h, hp => by
    simp only [run, Option.bind_eq_some_iff] at h
    obtain ⟨w, hw, h⟩ := h
    rcases step_phase hw with ⟨e, -⟩ | ⟨e, -⟩
    · exact ⟨[], op, ops, s, w, rfl, rfl, rfl, hw, e, h⟩
    · obtain ⟨ops₁, op', ops₂, u, v, rfl, h1, hu, h2, hv, h3⟩ := run_advance h (by omega)
      exact ⟨op :: ops₁, op', ops₂, u, v, rfl, by simp [run, hw, h1], by omega, h2,
        by omega, h3⟩

/-- In every run of operations, the tx-count at the end is the start's plus the operations'
changes. -/
theorem run_tx : ∀ {ops : List MbarOp} {s t : MbarState}, run ops s = some t →
    t.tx = s.tx + (ops.map MbarOp.txDelta).sum
  | [], s, t, h => by cases h; simp
  | op :: ops, s, t, h => by
    simp only [run, Option.bind_eq_some_iff] at h
    obtain ⟨u, hu, h⟩ := h
    rw [run_tx h, (step_tx hu).1]
    simp only [List.map_cons, List.sum_cons]
    omega

/-- **A completed wait comes after the phase's transactions**, for every run of operations: from
an object `s` at phase `p`, a run that ends at an object at most one phase further on, at which a
parity wait on `p`'s parity reports the phase complete, has a first part (its first `k`
operations) after which the phase is complete, in which the operations' arrivals are at least the
arrivals `s` had pending, and in which the tx-count's changes (the expect-tx counts less the
complete-tx counts) cancel `s`'s tx-count. So with no transaction pending at the start, the
bytes the completed phase's complete-tx operations reported are exactly the bytes its expect-tx
operations announced. -/
theorem wait_after_tx {ops : List MbarOp} {s t : MbarState} (h : run ops s = some t)
    (hnear : t.phase ≤ s.phase + 1) (hw : t.parityDone s.phase = true) :
    ∃ k, ∃ u, run (ops.take k) s = some u ∧ u.phase = s.phase + 1 ∧
      s.pending ≤ ((ops.take k).map MbarOp.arrivals).sum ∧
      s.tx + ((ops.take k).map MbarOp.txDelta).sum = 0 := by
  have hlt : s.phase < t.phase := by
    rw [parityDone_iff] at hw
    have hle := run_phase_le h
    rcases Nat.lt_or_ge s.phase t.phase with hl | hl
    · exact hl
    · exact absurd (by rw [show t.phase = s.phase by omega]) hw
  obtain ⟨ops₁, op, ops₂, u, v, rfl, h1, hu, h2, hv, -⟩ := run_advance h hlt
  have hrun : run (ops₁ ++ [op]) s = some v := by
    rw [run_append, h1]; simp [run, h2]
  have ht : (ops₁ ++ op :: ops₂).take (ops₁.length + 1) = ops₁ ++ [op] := by
    simp [List.take_append, List.take_of_length_le (Nat.le_succ ops₁.length)]
  refine ⟨ops₁.length + 1, v, ht ▸ hrun, hv, ht ▸ run_arrivals hrun (by omega), ?_⟩
  rw [ht]
  have e1 := run_tx hrun
  have e2 := (step_tx h2).2 (by omega)
  omega

/-- `n` arrive-on operations of count 1. -/
def arrives (n : Nat) : List MbarOp := List.replicate n (.arrive 1)

/-- One arrive-on of 1 on an object with `p ≥ 1` arrivals pending and no transaction pending:
the last arrival completes the phase, any other lowers the pending count by one. -/
theorem step_arrive_one {ph p e : Nat} (hp : 1 ≤ p) :
    step (.arrive 1) ⟨ph, p, e, 0⟩ =
      some (if p = 1 then ⟨ph + 1, e, e, 0⟩ else ⟨ph, p - 1, e, 0⟩) := by
  unfold step arriveOn settle complete
  by_cases h1 : p = 1
  · subst h1; rfl
  · have h2 : ¬ p - 1 = 0 := by omega
    simp [hp, h1, h2]

/-- **`k` arrivals complete a phase of `k`**, for every phase, expected count, `k ≥ 1` and
`j ≤ k`: on an object at phase `ph` with `k` arrivals pending and no transaction pending, `j`
arrivals of 1 leave the phase incomplete with `k - j` pending when `j < k`, and at `j = k`
complete it: the object is at phase `ph + 1` with the expected count `e` pending. -/
theorem arrives_run (ph e : Nat) : ∀ j k, 1 ≤ k → j ≤ k →
    run (arrives j) ⟨ph, k, e, 0⟩ =
      some (if j = k then ⟨ph + 1, e, e, 0⟩ else ⟨ph, k - j, e, 0⟩) := by
  intro j
  induction j with
  | zero =>
    intro k hk _
    simp [arrives, run, show 0 ≠ k by omega]
  | succ j ih =>
    intro k hk hj
    simp only [arrives, List.replicate_succ, run, step_arrive_one hk, Option.bind_some]
    by_cases h1 : k = 1
    · subst h1
      obtain rfl : j = 0 := by omega
      rfl
    · have := ih (k - 1) (by omega) (by omega)
      simp only [arrives] at this
      simp only [h1, ite_false, this]
      by_cases hj' : j = k - 1
      · simp [hj']; omega
      · simp [hj', show j + 1 ≠ k by omega, show k - 1 - j = k - (j + 1) by omega]

end MbarState

end MojoProof.Sem
