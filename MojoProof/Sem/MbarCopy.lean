import MojoProof.Sem.Mbarrier
import MojoProof.Sem.Async

/-!
# Bulk copies that complete on an mbarrier object

PTX's bulk copy with the mbarrier completion mechanism, `cp.async.bulk.shared::cta.global
.mbarrier::complete_tx::bytes [dstMem], [srcMem], size, [mbar]` (PTX ISA 9.5, section
9.7.10.28.4.1, the form the Tensor Memory Accelerator's tile loads share): "The modifier
.mbarrier::complete_tx::bytes specifies that the cp.async.bulk variant uses mbarrier based
completion mechanism. The complete-tx operation, with completeCount argument equal to amount of
data copied in bytes, will be performed on the mbarrier object specified by the operand mbar". As
a state and its operations: one mbarrier object (`MbarState`, MojoProof/Sem/Mbarrier.lean), the
bulk copies in flight that complete on it, and the shared memory they write.

Definitions:
* `TxOp`: an operation on the object (`MbarState.MbarOp`: an arrive, mbarrier.arrive.expect_tx,
  the issue of `cp.async.mbarrier.arrive`, a complete-tx), the issue of a bulk copy
  (`AsyncCopy`, whose `srcSize` is its `size`), or the landing of the copy at an index of the
  copies in flight;
  `TxOp.bal`: what the operation adds to the bytes announced and not yet issued (an expect-tx's
  count, less a complete-tx's count and an issued copy's size);
* `TxState`: the object, the copies in flight (oldest first) and the shared memory;
  `TxState.step gm`: one operation, reading the global memory `gm` when a copy lands: the
  landing writes the copy's bytes (`AsyncCopy.land`) and performs the complete-tx of its size on
  the object, `none` at undefined behavior (a count out of Table 43's range) or at an index with no
  copy in flight; `TxState.run gm`: a list of them in order. Every order of issues and landings
  that the threads and the copy engine may take is a list, so a statement about every list is one
  about every completion order.

Proved: `TxState.run_bal` (in every run, the object's tx-count less the bytes in flight changes by
the operations' `bal`); `TxState.run_advance` (a run that ends at a later phase has a first
operation that completes the start's phase); and the headline, `TxState.wait_landed`: in every
run from an object with no transaction pending and no copy in flight, in which every issued copy
has a positive size and no part of the run issues more bytes than it announced by expect-tx (the
pattern of a producer that announces a stage's bytes with mbarrier.arrive.expect_tx and then
issues its copies), if a parity wait on the start's phase reports it complete at the end (at most
one phase on), then the phase completed at a point of the run at which no copy is in flight:
every copy issued before the completion has landed and written its bytes. With the ordering of
section 9.7.15.16.19 (a completed wait sees the accesses before the phase's arrivals,
`MbarState.wait_after_arrivals`) this is the fact a consumer's wait rests on: the stage's bytes are in
shared memory when its wait returns True. It covers every run of the operations on one object,
not one example.

Limits: one object and its copies; the copies' sources are read when they land, from one global
memory that no step here writes (that no other access touches a copy's source or destination while
it is in flight is the caller's premise, as in `Async`); the multicast, cluster and tensor forms
and `.bulk_group` completion are not modelled here; the grid does not run this model yet
(`MojoProof.Sem.intrinsic` answers the bulk copies unsupported, docs/TRUST.md T34).
-/

namespace MojoProof.Sem

/-- An operation on one mbarrier object and the bulk copies that complete on it. -/
inductive TxOp
  /-- An operation on the object (`MbarState.MbarOp`, PTX ISA 9.5, section 9.7.15.16). -/
  | mbar (o : MbarState.MbarOp)
  /-- The issue of `cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes` with
  destination, source and size `c` (section 9.7.10.28.4.1; `c.srcSize = c.size`). -/
  | issue (c : AsyncCopy)
  /-- The copy at index `i` of the copies in flight lands, and the complete-tx of its size is
  performed on the object. -/
  | land (i : Nat)
  deriving DecidableEq, Repr

/-- What operation `op` adds to the bytes announced by expect-tx and not yet issued: the
object operation's change to the tx-count (`MbarState.MbarOp.txDelta`), less an issued copy's
size. -/
def TxOp.bal : TxOp → Int
  | .mbar o => o.txDelta
  | .issue c => -(c.size : Int)
  | .land _ => 0

/-- One mbarrier object, the bulk copies in flight that complete on it, oldest first, and the
shared memory. -/
structure TxState where
  /-- Builds a state from the object, the copies in flight and the shared memory. -/
  mk ::
  /-- The mbarrier object. -/
  mbar : MbarState
  /-- The copies issued and not landed, oldest first. -/
  flight : List AsyncCopy
  /-- The shared memory, byte by byte. -/
  sm : Nat → UInt8

namespace TxState

/-- The bytes in flight: the sum of the sizes of the copies in flight. -/
def inFlight (s : TxState) : Int := (s.flight.map fun c => (c.size : Int)).sum

/-- One operation (`TxOp`) on the global memory `gm`: an object operation steps the object
(`MbarState.step`); an issue puts the copy in flight; a landing of the copy at index `i` writes
its bytes into shared memory (`AsyncCopy.land`), takes it out of flight and performs the
complete-tx of its size. `none` at undefined behavior or at an index with no copy. -/
def step (gm : Nat → UInt8) : TxOp → TxState → Option TxState
  | .mbar o, s => (MbarState.step o s.mbar).map fun m => { s with mbar := m }
  | .issue c, s => some { s with flight := s.flight ++ [c] }
  | .land i, s => match s.flight[i]? with
    | some c => (MbarState.step (.completeTx c.size) s.mbar).map fun m =>
        ⟨m, s.flight.eraseIdx i, c.land gm s.sm⟩
    | none => none

/-- The operations `ops` in order. -/
def run (gm : Nat → UInt8) : List TxOp → TxState → Option TxState
  | [], s => some s
  | op :: ops, s => (step gm op s).bind (run gm ops)

/-- A run of two lists of operations is the run of the first, then the run of the second. -/
theorem run_append (gm : Nat → UInt8) : ∀ (a b : List TxOp) (s : TxState),
    run gm (a ++ b) s = (run gm a s).bind (run gm b)
  | [], b, s => by simp [run]
  | op :: a, b, s => by
    simp only [List.cons_append, run]
    cases step gm op s <;> simp [run_append gm a b]

/-- Taking out the element at an index that holds one lowers a sum by that element. -/
theorem sum_eraseIdx {f : AsyncCopy → Int} : ∀ {l : List AsyncCopy} {i : Nat} {c : AsyncCopy},
    l[i]? = some c → (l.map f).sum = f c + ((l.eraseIdx i).map f).sum
  | [], _, _, h => by simp at h
  | a :: l, 0, c, h => by simp at h; subst h; simp
  | a :: l, i + 1, c, h => by
    simp only [List.getElem?_cons_succ] at h
    simp only [List.map_cons, List.sum_cons, List.eraseIdx_cons_succ, sum_eraseIdx h]
    omega

/-- What one operation does, for every operation: the tx-count less the bytes in flight changes
by the operation's `bal`, and the phase stays or advances by one, to a tx-count of zero. -/
theorem step_bal {gm : Nat → UInt8} {op : TxOp} {s t : TxState} (h : step gm op s = some t) :
    t.mbar.tx - t.inFlight = s.mbar.tx - s.inFlight + op.bal ∧
      (t.mbar.phase = s.mbar.phase ∨ (t.mbar.phase = s.mbar.phase + 1 ∧ t.mbar.tx = 0)) := by
  have ph : ∀ {o : MbarState.MbarOp} {m : MbarState}, MbarState.step o s.mbar = some m →
      m.phase = s.mbar.phase ∨ (m.phase = s.mbar.phase + 1 ∧ m.tx = 0) := by
    intro o m hm
    rcases MbarState.step_phase hm with ⟨e, -⟩ | ⟨e, -⟩
    · exact .inr ⟨e, (MbarState.step_tx hm).2 e⟩
    · exact .inl e
  cases op with
  | mbar o =>
    simp only [step, Option.map_eq_some_iff] at h
    obtain ⟨m, hm, rfl⟩ := h
    refine ⟨?_, ph hm⟩
    simp only [inFlight, (MbarState.step_tx hm).1, TxOp.bal]
    omega
  | issue c =>
    simp only [step, Option.some.injEq] at h
    subst h
    refine ⟨?_, .inl rfl⟩
    simp only [inFlight, List.map_append, List.sum_append, List.map_cons, List.map_nil,
      List.sum_cons, List.sum_nil, TxOp.bal]
    omega
  | land i =>
    simp only [step] at h
    split at h
    · rename_i c hc
      simp only [Option.map_eq_some_iff] at h
      obtain ⟨m, hm, rfl⟩ := h
      refine ⟨?_, ph hm⟩
      have := sum_eraseIdx (f := fun c => (c.size : Int)) hc
      simp only [inFlight, (MbarState.step_tx hm).1, TxOp.bal, MbarState.MbarOp.txDelta]
      omega
    · cases h

/-- **The balance of a run**, for every run of operations: the object's tx-count less the bytes in
flight at the end is the start's plus the operations' `bal`. -/
theorem run_bal {gm : Nat → UInt8} : ∀ {ops : List TxOp} {s t : TxState},
    run gm ops s = some t →
      t.mbar.tx - t.inFlight = s.mbar.tx - s.inFlight + (ops.map TxOp.bal).sum
  | [], s, t, h => by cases h; simp
  | op :: ops, s, t, h => by
    simp only [run, Option.bind_eq_some_iff] at h
    obtain ⟨u, hu, h⟩ := h
    rw [run_bal h, (step_bal hu).1]
    simp only [List.map_cons, List.sum_cons]
    omega

/-- In every run of operations, the object's phase never goes back. -/
theorem run_phase_le {gm : Nat → UInt8} : ∀ {ops : List TxOp} {s t : TxState},
    run gm ops s = some t → s.mbar.phase ≤ t.mbar.phase
  | [], s, t, h => by cases h; omega
  | op :: ops, s, t, h => by
    simp only [run, Option.bind_eq_some_iff] at h
    obtain ⟨u, hu, h⟩ := h
    have := run_phase_le h
    rcases (step_bal hu).2 with e | ⟨e, -⟩ <;> omega

/-- **The phase's first completion**, for every run of operations that ends at a later phase than
its start: the run is a part that stays at the start's phase, one operation that advances it by
one to a tx-count of zero, and the rest. -/
theorem run_advance {gm : Nat → UInt8} : ∀ {ops : List TxOp} {s t : TxState},
    run gm ops s = some t → s.mbar.phase < t.mbar.phase →
    ∃ ops₁ op ops₂ u v, ops = ops₁ ++ op :: ops₂ ∧ run gm ops₁ s = some u ∧
      u.mbar.phase = s.mbar.phase ∧ step gm op u = some v ∧ v.mbar.phase = s.mbar.phase + 1 ∧
      v.mbar.tx = 0 ∧ run gm ops₂ v = some t
  | [], s, t, h, hp => by cases h; omega
  | op :: ops, s, t, h, hp => by
    simp only [run, Option.bind_eq_some_iff] at h
    obtain ⟨w, hw, h⟩ := h
    rcases (step_bal hw).2 with e | ⟨e, hz⟩
    · obtain ⟨ops₁, op', ops₂, u, v, rfl, h1, hu, h2, hv, hz, h3⟩ := run_advance h (by omega)
      exact ⟨op :: ops₁, op', ops₂, u, v, rfl, by simp [run, hw, h1], by omega, h2, by omega,
        hz, h3⟩
    · exact ⟨[], op, ops, s, w, rfl, rfl, rfl, hw, e, hz, h⟩

/-- In every run of operations, a copy in flight at the end was in flight at the start or is
issued by an operation of the run. -/
theorem run_flight {gm : Nat → UInt8} : ∀ {ops : List TxOp} {s t : TxState},
    run gm ops s = some t → ∀ c ∈ t.flight, c ∈ s.flight ∨ TxOp.issue c ∈ ops
  | [], s, t, h, c, hc => by cases h; exact .inl hc
  | op :: ops, s, t, h, c, hc => by
    simp only [run, Option.bind_eq_some_iff] at h
    obtain ⟨u, hu, h⟩ := h
    rcases run_flight h c hc with hc | hc
    · cases op with
      | mbar o =>
        simp only [step, Option.map_eq_some_iff] at hu
        obtain ⟨m, -, rfl⟩ := hu
        exact .inl hc
      | issue d =>
        simp only [step, Option.some.injEq] at hu
        subst hu
        simp only [List.mem_append, List.mem_singleton] at hc
        rcases hc with hc | rfl
        · exact .inl hc
        · exact .inr (by simp)
      | land i =>
        simp only [step] at hu
        split at hu
        · simp only [Option.map_eq_some_iff] at hu
          obtain ⟨m, -, rfl⟩ := hu
          exact .inl (List.mem_of_mem_eraseIdx hc)
        · cases hu
    · exact .inr (List.mem_cons_of_mem _ hc)

/-- **A completed wait comes after the phase's copies have landed**, for every run of operations
and every global memory: from an object with no transaction pending and no copy in flight, in a
run in which every issued copy has a positive size and no first part issues more bytes than it
announced by expect-tx (`0 ≤` the sum of `TxOp.bal` over every first part), if a parity wait on
the start's phase reports it complete at the end, at most one phase on (the waits are defined
only there), then the run is a first part, at whose end the phase is complete and no copy is in
flight (every copy issued before the completion has landed and written its bytes), and the
rest. -/
theorem wait_landed {gm : Nat → UInt8} {ops : List TxOp} {s t : TxState}
    (h : run gm ops s = some t) (h0 : s.mbar.tx = 0) (hf : s.flight = [])
    (hpos : ∀ c, TxOp.issue c ∈ ops → 0 < c.size)
    (hbal : ∀ k, 0 ≤ ((ops.take k).map TxOp.bal).sum)
    (hnear : t.mbar.phase ≤ s.mbar.phase + 1) (hw : t.mbar.parityDone s.mbar.phase = true) :
    ∃ k u, run gm (ops.take k) s = some u ∧ u.mbar.phase = s.mbar.phase + 1 ∧ u.flight = [] ∧
      run gm (ops.drop k) u = some t := by
  have hlt : s.mbar.phase < t.mbar.phase := by
    rw [MbarState.parityDone_iff] at hw
    have hle := run_phase_le h
    rcases Nat.lt_or_ge s.mbar.phase t.mbar.phase with hl | hl
    · exact hl
    · exact absurd (by rw [show t.mbar.phase = s.mbar.phase by omega]) hw
  obtain ⟨ops₁, op, ops₂, u, v, rfl, h1, -, h2, hv, hz, h3⟩ := run_advance h hlt
  have hrun : run gm (ops₁ ++ [op]) s = some v := by
    rw [run_append, h1]; simp [run, h2]
  have ht : (ops₁ ++ op :: ops₂).take (ops₁.length + 1) = ops₁ ++ [op] := by
    simp [List.take_append, List.take_of_length_le (Nat.le_succ ops₁.length)]
  have hd : (ops₁ ++ op :: ops₂).drop (ops₁.length + 1) = ops₂ := by
    simp [List.drop_append]
  refine ⟨ops₁.length + 1, v, by rw [ht]; exact hrun, hv, ?_, by rw [hd]; exact h3⟩
  have hb := run_bal hrun
  have hk := hbal (ops₁.length + 1)
  rw [ht] at hk
  have hs0 : s.inFlight = 0 := by simp [inFlight, hf]
  have hle : v.inFlight ≤ 0 := by omega
  have hmem : ∀ c ∈ v.flight, 0 < c.size := by
    intro c hc
    rcases run_flight hrun c hc with hc | hc
    · simp [hf] at hc
    · exact hpos c (by simp only [List.mem_append, List.mem_cons] at hc ⊢; tauto)
  cases hfl : v.flight with
  | nil => rfl
  | cons c rest =>
    exfalso
    have hc := hmem c (by simp [hfl])
    have hr : ∀ l : List AsyncCopy, 0 ≤ (l.map fun c => (c.size : Int)).sum := by
      intro l
      induction l with
      | nil => simp
      | cons a l ih => simp only [List.map_cons, List.sum_cons]; omega
    have := hr rest
    simp only [inFlight, hfl, List.map_cons, List.sum_cons] at hle
    omega

end TxState

end MojoProof.Sem
