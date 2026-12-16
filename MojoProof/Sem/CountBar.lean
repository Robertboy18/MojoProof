/-!
# CountBar: the arrivals of one counted barrier or of a cluster's barrier

A barrier that completes on a count of arrivals, as one object with its own phase:
* `barrier{.cta}.sync{.aligned} a, b` and `barrier{.cta}.arrive{.aligned} a, b` (PTX ISA 9.5,
  section 9.7.15.1) at barrier `a` with thread count `b`: "When a barrier completes, the waiting
  threads are restarted without delay, and the barrier is reinitialized so that it can be
  immediately reused"; "the arrival count is incremented by the warp size (not the number of
  active threads in the warp)"; "Different warps may execute different forms of the barrier{.cta}
  instruction using the same barrier name and thread count". So an arrival is one of weight 32
  (a warp) toward the count `b`.
* `barrier.cluster.arrive` and `barrier.cluster.wait` (section 9.7.15.3): the wait "causes the
  executing thread to wait for all non-exited threads of the cluster to perform
  barrier.cluster.arrive". So an arrival is one of weight 1 (a thread) toward the cluster's count
  of threads.

Definitions: `CountBar`, the object's phase and, while a phase has arrivals, its count and the
weight arrived; `CountBar.step k n`, one arrival of weight `k` toward count `n` (`sync` and
`arrive` arrive alike: the waiting is the thread's, a wait on phase `p` being over once the phase
is not `p`); it completes the phase when the weight arrived reaches the count, and is `none` (this
library's refusal) at a weight or count of 0, at a count that is not a multiple of the weight,
past the count, and at a count other than the phase's (the section names one count per barrier
name); `CountBar.run`, a list of arrivals in order.

Proved: `CountBar.step_cases` (an arrival completes the phase, or records itself at the phase's
count); and the headline, `CountBar.wait_after`: in every run of arrivals from a barrier with no
arrival in its phase that ends at a later phase, a first part of the run, at one count `n`, has
weights that sum to `n` and ends at the next phase: a thread whose wait on the phase is over comes
after arrivals that make up the count. `CountBar.cta_wait_after` is its corollary at warps
(weight 32): `n / 32` warps arrived. They cover every run of arrivals on one object, not one
example. Section 9.7.15.1 makes that the ordering of memory: "barrier{.cta} instruction guarantees
that when the barrier completes, prior memory accesses requested by this thread are performed
relative to all threads participating in the barrier".

Limits: one barrier; which warps take part, the barrier number's range (0 to 15) and the
`.aligned` conditions are the caller's; the grid does not run this model yet:
`MojoProof.Sem.barFault` (MojoProof/Sem/Grid.lean) answers a barrier with a thread count other
than the block's, every arrive and the cluster barrier unsupported, so no theorem about a kernel
rests on it.
-/

namespace MojoProof.Sem

/-- One counted barrier: its phase, and, while the phase has arrivals, its count and the weight
arrived. -/
structure CountBar where
  /-- Builds a barrier from its phase and its phase's count and weight arrived. -/
  mk ::
  /-- The number of phases completed. -/
  phase : Nat
  /-- The phase's count and the weight arrived, `none` before its first arrival. -/
  cur : Option (Nat × Nat)
  deriving DecidableEq, Repr

namespace CountBar

/-- The weight arrived in the current phase. -/
def acc (s : CountBar) : Nat := match s.cur with
  | none => 0
  | some (_, a) => a

/-- One arrival of weight `k` toward count `n`: it completes the phase when the weight arrived
reaches `n`, and is `none` at a weight or count of 0, a count that is not a multiple of the
weight, past the count, or at a count other than the phase's. -/
def step (k n : Nat) (s : CountBar) : Option CountBar :=
  if k = 0 ∨ n % k ≠ 0 ∨ n = 0 then none
  else if s.cur.any (·.1 ≠ n) then none
  else if s.acc + k = n then some ⟨s.phase + 1, none⟩
  else if s.acc + k < n then some ⟨s.phase, some (n, s.acc + k)⟩
  else none

/-- The arrivals `ops`, each a weight and a count, in order. -/
def run : List (Nat × Nat) → CountBar → Option CountBar
  | [], s => some s
  | (k, n) :: ops, s => (step k n s).bind (run ops)

/-- **What one arrival does**, for every arrival and barrier: it completes the phase, the weight
arrived and its own making up its count, or records itself at its count in the same phase; in
both, a count the phase had is its count. -/
theorem step_cases {k n : Nat} {s t : CountBar} (h : step k n s = some t) :
    (∀ m a, s.cur = some (m, a) → m = n) ∧
      ((t.phase = s.phase + 1 ∧ t.cur = none ∧ s.acc + k = n) ∨
        (t.phase = s.phase ∧ t.cur = some (n, s.acc + k))) := by
  unfold step at h
  split at h
  · cases h
  rename_i h0
  split at h
  · cases h
  rename_i hc
  refine ⟨fun m a hs => ?_, ?_⟩
  · simpa [hs] using hc
  split at h
  · cases h; exact .inl ⟨rfl, rfl, by assumption⟩
  split at h
  · cases h; exact .inr ⟨rfl, rfl⟩
  · cases h

/-- **A completed wait comes after arrivals that make up the count**, for every run of arrivals
`ops` from a barrier `s` with no arrival in its phase that ends at a later phase: a first part of
the run has one count `n`, weights that sum to `n`, and ends at the next phase. -/
theorem wait_after {ops : List (Nat × Nat)} {s t : CountBar} (h : run ops s = some t)
    (h0 : s.cur = none) (hp : s.phase < t.phase) :
    ∃ k n u, 0 < k ∧ run (ops.take k) s = some u ∧ u.phase = s.phase + 1 ∧
      (∀ o ∈ ops.take k, o.2 = n) ∧ ((ops.take k).map (·.1)).sum = n := by
  suffices ∀ (ops : List (Nat × Nat)) (s t : CountBar), run ops s = some t → s.phase < t.phase →
      ∃ k n u, 0 < k ∧ run (ops.take k) s = some u ∧ u.phase = s.phase + 1 ∧
        (∀ o ∈ ops.take k, o.2 = n) ∧ (∀ m a, s.cur = some (m, a) → m = n) ∧
        s.acc + ((ops.take k).map (·.1)).sum = n by
    obtain ⟨k, n, u, hk, hr, hu, hn, -, hs⟩ := this ops s t h hp
    exact ⟨k, n, u, hk, hr, hu, hn, by simpa [acc, h0] using hs⟩
  intro ops
  induction ops with
  | nil => intro s t h hp; cases h; omega
  | cons op ops ih =>
    intro s t h hp
    obtain ⟨k, n⟩ := op
    simp only [run, Option.bind_eq_some_iff] at h
    obtain ⟨u, hu, h⟩ := h
    obtain ⟨hm, (⟨e, -, ha⟩ | ⟨e, hc⟩)⟩ := step_cases hu
    · refine ⟨1, n, u, by omega, by simp [run, hu], e, by simp, hm, by simpa using ha⟩
    · obtain ⟨j, n', v, -, hr, hv, hn, hm', hs⟩ := ih u t h (by omega)
      have hn' : n = n' := hm' n _ hc
      subst hn'
      refine ⟨j + 1, n, v, by omega, by simp [run, hu, hr], by omega, ?_, hm, ?_⟩
      · intro o ho
        simp only [List.take_succ_cons, List.mem_cons] at ho
        rcases ho with rfl | ho
        · rfl
        · exact hn o ho
      · have hua : u.acc = s.acc + k := by unfold acc; rw [hc]; rfl
        simp only [List.take_succ_cons, List.map_cons, List.sum_cons]
        omega

/-- **At warps**, for every run of warp arrivals (weight 32) from a barrier with no arrival in its
phase that ends at a later phase: a first part of `j` arrivals at one count `n` with `32 * j = n`
ends at the next phase. -/
theorem cta_wait_after {ops : List (Nat × Nat)} {s t : CountBar} (h : run ops s = some t)
    (h0 : s.cur = none) (hp : s.phase < t.phase) (hw : ∀ o ∈ ops, o.1 = 32) :
    ∃ j n u, run (ops.take j) s = some u ∧ u.phase = s.phase + 1 ∧
      (∀ o ∈ ops.take j, o.2 = n) ∧ 32 * (ops.take j).length = n := by
  obtain ⟨k, n, u, -, hr, hu, hn, hs⟩ := wait_after h h0 hp
  refine ⟨k, n, u, hr, hu, hn, ?_⟩
  have sum32 : ∀ l : List (Nat × Nat), (∀ o ∈ l, o.1 = 32) →
      (l.map (·.1)).sum = 32 * l.length := by
    intro l hl
    induction l with
    | nil => rfl
    | cons o l ih =>
      simp only [List.map_cons, List.sum_cons, List.length_cons, hl o (by simp),
        ih fun x hx => hl x (by simp [hx])]
      omega
  rw [sum32 _ fun o ho => hw o (List.mem_of_mem_take ho)] at hs
  exact hs

end CountBar

end MojoProof.Sem
