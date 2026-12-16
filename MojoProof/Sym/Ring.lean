import MojoProof.Sem.Mbarrier

/-!
# Pipelined loops: a ring of stages and its invariant per iteration

A pipelined loop (copy, wait, compute, repeat) keeps `k` stages in flight: iteration `j` uses
stage `j % k` (`Ring.stage`), its buffers and its mbarrier, and waits on that mbarrier with the
parity `(j / k) % 2` (`Ring.parity`), the phase `j / k` (`Ring.phase`) being the number of earlier
iterations that used the same stage. This module states that shape once, for every number of
stages, every expected arrival count and every iteration, so that a kernel's invariant is
generated from `k`, the expected count and its stages' buffers, not written by hand.

Definitions:
* `Ring.stage k j`, `Ring.phase k j`, `Ring.parity k j`: iteration `j`'s stage, the phase of the
  stage's mbarrier it waits for, and that phase's parity (the operand of
  `mbarrier.try_wait.parity`).
* `Ring.uses k s n`: how many of the iterations before `n` used stage `s` (a closed form;
  `Ring.uses_succ` is its step).
* `Ring.start e ph`: an mbarrier object (`MojoProof.Sem.MbarState`) at the start of phase `ph`
  with `e` arrivals expected and pending and no transaction pending.
* `Ring.Round e ops` (**the hook** for the semantics of the instructions a loop body issues on its
  stage's mbarrier): from the start of every phase, the operations `ops` run to the start of the
  next. Its instances: `Ring.round_arrives` (`e` arrivals of 1, `mbarrier.arrive` by `e`
  threads) and `Ring.round_tx` (a producer's mbarrier.arrive.expect_tx of `n` bytes, then the
  complete-tx of the `n` bytes that an asynchronous bulk copy performs on completion).
* `Ring.iter`, `Ring.runTo`: iteration `j` runs its operations on its stage's mbarrier; the first
  `n` iterations from a state of the `k` objects.
* `Ring.Inv k e n st`: **the generated invariant** at the head of iteration `n`: every stage `s`
  is at the start of phase `uses k s n`.
* `Ring.slot base size s`, `Ring.Owns`: the buffer stage `s` owns, bytes `base + s * size` to
  `base + (s + 1) * size`.

Proved, for every `k ≥ 1`, expected count and iteration:
* `Ring.uses_stage`: before iteration `j`, its stage was used `j / k` times; `Ring.stage_ne`:
  iterations less than `k` apart use different stages.
* `Ring.Inv.iter` and `Ring.runTo_inv`: from `k` objects at the start of phase 0 (each the
  result of `mbarrier.init e`, `Ring.init_start`), when every iteration's operations complete one
  phase (`Round`), the first `n` iterations run without undefined behavior and the invariant
  holds after them, for every `n`.
* `Ring.wait_pending` and `Ring.wait_done`: at the invariant of `n`, the wait of iteration `j` at
  its parity reports its phase incomplete when `n ≤ j < n + k` (its producer has not run) and
  complete when `j < n ≤ j + k` (its producer ran, and no later iteration used the stage); so a
  consumer waits on the parity `Ring.parity k j` and on no other, and with
  `MojoProof.Sem.MbarState.wait_after_arrivals` a completed wait comes after the phase's
  arrivals.
* `Ring.owns_apart`: iterations less than `k` apart own disjoint buffers, so the buffer the
  producer fills up to `k - 1` iterations ahead is never the one the consumer reads.

What this does not do: it is about the mbarrier objects' states and the stages' byte ranges, not
about a kernel's run. The grid (`MojoProof.Sem.Grid.fire`) refuses every mbarrier operation but
fence.mbarrier_init today, so no kernel theorem rests on this module yet; when the grid runs them,
a kernel's loop body gives the operations of each iteration on its stage's object, and `Round` is
the premise they discharge. Tests: MojoProofTest/Ring.lean.
-/

namespace MojoProof.Sym.Ring

open MojoProof.Sem

/-- The stage iteration `j` of a ring of `k` stages uses: `j % k`. -/
def stage (k j : Nat) : Nat := j % k

/-- The phase of its stage's mbarrier that iteration `j` of a ring of `k` stages waits for: the
number of earlier iterations that used the stage, `j / k` (`uses_stage`). -/
def phase (k j : Nat) : Nat := j / k

/-- The parity of the phase iteration `j` waits for, the operand of `mbarrier.try_wait.parity`. -/
def parity (k j : Nat) : Nat := phase k j % 2

/-- How many of the iterations before `n` of a ring of `k` stages used stage `s`, for `s < k`:
`n / k`, and one more when `s < n % k`. -/
def uses (k s n : Nat) : Nat := n / k + if s < n % k then 1 else 0

/-- No iteration comes before the first. -/
theorem uses_zero (k s : Nat) : uses k s 0 = 0 := by simp [uses]

/-- **The step of `uses`**, for every `k ≥ 1` and stage `s < k`: iteration `n` adds one use to its
stage and none to the others. -/
theorem uses_succ {k s : Nat} (hk : 0 < k) (hs : s < k) (n : Nat) :
    uses k s (n + 1) = uses k s n + if stage k n = s then 1 else 0 := by
  have hd := Nat.div_add_mod n k
  have hr := Nat.mod_lt n hk
  unfold uses stage
  rcases Nat.lt_or_ge (n % k + 1) k with h | h
  · have e : n + 1 = k * (n / k) + (n % k + 1) := by omega
    rw [e, Nat.mul_add_div hk, Nat.mul_add_mod, Nat.div_eq_of_lt h, Nat.mod_eq_of_lt h]
    (repeat' split) <;> omega
  · have e : n + 1 = k * (n / k + 1) := by rw [Nat.mul_succ]; omega
    rw [e, Nat.mul_div_cancel_left _ hk, Nat.mul_mod_right]
    (repeat' split) <;> omega

/-- **Before iteration `j`, its stage was used `j / k` times**, the phase it waits for
(`phase k j`). -/
theorem uses_stage (k j : Nat) : uses k (stage k j) j = j / k := by
  simp [uses, stage]

/-- **Iterations less than `k` apart use different stages**, for every `k` and iterations
`i < j < i + k`. -/
theorem stage_ne {k i j : Nat} (h1 : i < j) (h2 : j < i + k) : stage k i ≠ stage k j := by
  intro h
  have h0 : (j - i) % k = 0 := Nat.sub_mod_eq_zero_of_mod_eq h.symm
  have := Nat.le_of_dvd (by omega) (Nat.dvd_of_mod_eq_zero h0)
  omega

/-- The uses of stage `s` do not change over iterations `n` to `m` that do not use it. -/
theorem uses_between {k s n : Nat} (hk : 0 < k) (hs : s < k) :
    ∀ m, n ≤ m → (∀ i, n ≤ i → i < m → stage k i ≠ s) → uses k s m = uses k s n := by
  intro m
  induction m with
  | zero => intro h _; obtain rfl : n = 0 := by omega
            rfl
  | succ m ih =>
    intro h hi
    rcases Nat.eq_or_lt_of_le h with rfl | h
    · rfl
    rw [uses_succ hk hs, ih (by omega) (fun i a b => hi i a (by omega))]
    simp [hi m (by omega) (by omega)]

/-- The uses of iteration `j`'s stage at the head of iteration `n`, for `n ≤ j < n + k`: `j / k`
(`phase k j`), no iteration from `n` to `j` using it. -/
theorem uses_before {k j n : Nat} (hk : 0 < k) (h1 : n ≤ j) (h2 : j < n + k) :
    uses k (stage k j) n = j / k := by
  rw [← uses_stage k j, uses_between (s := stage k j) hk (Nat.mod_lt _ hk) j h1 fun i a b =>
    stage_ne b (by omega)]

/-- The uses of iteration `j`'s stage at the head of iteration `n`, for `j < n ≤ j + k`:
`j / k + 1`, iteration `j` the last that used it. -/
theorem uses_after {k j n : Nat} (hk : 0 < k) (h1 : j < n) (h2 : n ≤ j + k) :
    uses k (stage k j) n = j / k + 1 := by
  have hs : stage k j < k := Nat.mod_lt j hk
  rw [uses_between hk hs n h1 fun i a b => (stage_ne a (by omega)).symm, uses_succ hk hs,
    uses_stage, ite_eq_left_iff.2 (fun h => absurd rfl h)]

/-- An mbarrier object at the start of phase `ph`, `e` arrivals expected and pending, no
transaction pending. -/
def start (e ph : Nat) : MbarState := ⟨ph, e, e, 0⟩

/-- `mbarrier.init e`, for `1 ≤ e ≤ maxCount`, is the start of phase 0. -/
theorem init_start {e : Nat} (h1 : 1 ≤ e) (h2 : e ≤ MbarState.maxCount) :
    MbarState.init e = some (start e 0) := by
  simp [MbarState.init, h1, h2, start]

/-- **The hook**: the operations `ops` complete exactly one phase of an object expecting `e`
arrivals, from the start of every phase to the start of the next. The semantics of the
instructions a loop body issues on its stage's mbarrier in one iteration discharge it. -/
def Round (e : Nat) (ops : List MbarState.MbarOp) : Prop :=
  ∀ ph, MbarState.run ops (start e ph) = some (start e (ph + 1))

/-- **`e` arrivals of 1 complete a phase of `e`**, for every `e ≥ 1` (`MbarState.arrives_run`):
`mbarrier.arrive` by each of `e` threads, or the asynchronous arrive-on of `e`
`cp.async.mbarrier.arrive.noinc`s. -/
theorem round_arrives {e : Nat} (he : 1 ≤ e) : Round e (MbarState.arrives e) := by
  intro ph
  unfold start
  rw [MbarState.arrives_run ph e e e he (Nat.le_refl _)]
  simp

/-- **A producer's expect-tx and its copy's complete-tx complete a phase of one arrival**, for
every byte count `n ≤ maxCount`: `mbarrier.arrive.expect_tx` of `n` (the tx-count raised by `n`,
then the one arrival) and the complete-tx of `n` that an asynchronous copy of `n` bytes performs
on the object when it completes (the TMA producer of a pipelined loop). -/
theorem round_tx {n : Nat} (hn : n ≤ MbarState.maxCount) :
    Round 1 [MbarState.MbarOp.arriveExpectTx n, .completeTx n] := by
  intro ph
  have hm : MbarState.maxCount = 1048575 := rfl
  rw [hm] at hn
  have hn' : (n : Int) ≤ 1048575 := by omega
  by_cases h0 : n = 0
  · subst h0
    simp [MbarState.run, MbarState.step, MbarState.checked, MbarState.arriveOn,
      MbarState.settle, MbarState.complete, start, hm]
  · simp [MbarState.run, MbarState.step, MbarState.checked, MbarState.arriveOn,
      MbarState.settle, MbarState.complete, start, hm, hn', h0]

/-- Iteration `j` of a ring of `k` stages: its stage's object runs `ops`, the others are kept;
`none` at undefined behavior. -/
def iter (k : Nat) (ops : List MbarState.MbarOp) (j : Nat) (st : Nat → MbarState) :
    Option (Nat → MbarState) :=
  (MbarState.run ops (st (stage k j))).map fun t s => if s = stage k j then t else st s

/-- The first `n` iterations from the objects `st`, iteration `j` running `ops j`. -/
def runTo (k : Nat) (ops : Nat → List MbarState.MbarOp) (st : Nat → MbarState) :
    Nat → Option (Nat → MbarState)
  | 0 => some st
  | n + 1 => (runTo k ops st n).bind (iter k (ops n) n)

/-- **The invariant of a ring at the head of iteration `n`**: every stage `s < k`'s object is at
the start of phase `uses k s n`, `e` arrivals pending. Generated from `k` and `e` alone. -/
def Inv (k e n : Nat) (st : Nat → MbarState) : Prop :=
  ∀ s < k, st s = start e (uses k s n)

/-- **One iteration keeps the invariant**, for every `k ≥ 1`, `e`, `n` and objects at the
invariant of `n`, when the iteration's operations complete one phase (`Round`). -/
theorem Inv.iter {k e n : Nat} {ops : List MbarState.MbarOp} {st : Nat → MbarState} (hk : 0 < k)
    (hr : Round e ops) (h : Inv k e n st) :
    ∃ st', Ring.iter k ops n st = some st' ∧ Inv k e (n + 1) st' := by
  have hs : stage k n < k := Nat.mod_lt _ hk
  unfold Ring.iter
  rw [h _ hs, hr]
  refine ⟨_, rfl, fun s hs' => ?_⟩
  rw [uses_succ hk hs']
  by_cases he : s = stage k n
  · subst he
    simp [uses_stage]
  · simp [he, Ne.symm he, h s hs']

/-- **The ring runs at its invariant**, for every `k ≥ 1`, expected count `e`, operations `ops`
whose every iteration completes one phase, and number of iterations `n`: from `k` objects at the
start of phase 0, the first `n` iterations have no undefined behavior and end at `Inv k e n`. -/
theorem runTo_inv {k e : Nat} {ops : Nat → List MbarState.MbarOp} (hk : 0 < k)
    (hr : ∀ j, Round e (ops j)) :
    ∀ n, ∃ st, runTo k ops (fun _ => start e 0) n = some st ∧ Inv k e n st
  | 0 => ⟨_, rfl, fun s _ => by simp [uses_zero]⟩
  | n + 1 =>
    let ⟨st, h1, h2⟩ := runTo_inv hk hr n
    let ⟨st', h3, h4⟩ := h2.iter hk (hr n)
    ⟨st', by simp [runTo, h1, h3], h4⟩

/-- **Iteration `j`'s wait is pending until its producer runs**, for every `k ≥ 1`, `e` and
objects at the invariant of `n` with `n ≤ j < n + k`: the wait at parity `parity k j` on its
stage's object reports the phase incomplete. -/
theorem wait_pending {k e n j : Nat} {st : Nat → MbarState} (hk : 0 < k) (h : Inv k e n st)
    (h1 : n ≤ j) (h2 : j < n + k) : (st (stage k j)).parityDone (parity k j) = false := by
  rw [h (stage k j) (Nat.mod_lt _ hk), uses_before hk h1 h2]
  simp [MbarState.parityDone, start, parity, phase]

/-- **Iteration `j`'s wait completes after its producer runs**, for every `k ≥ 1`, `e` and
objects at the invariant of `n` with `j < n ≤ j + k`: the wait at parity `parity k j` on its
stage's object reports the phase complete. -/
theorem wait_done {k e n j : Nat} {st : Nat → MbarState} (hk : 0 < k) (h : Inv k e n st)
    (h1 : j < n) (h2 : n ≤ j + k) : (st (stage k j)).parityDone (parity k j) = true := by
  rw [h (stage k j) (Nat.mod_lt _ hk), uses_after hk h1 h2, MbarState.parityDone_iff]
  simp only [start, parity, phase]
  omega

/-- The first byte of the buffer stage `s` owns: `base + s * size`. -/
def slot (base size s : Nat) : Nat := base + s * size

/-- Stage `s` owns byte `x`: `x` is in `slot base size s` to `slot base size s + size`. -/
def Owns (base size s x : Nat) : Prop := slot base size s ≤ x ∧ x < slot base size s + size

/-- **Iterations less than `k` apart own disjoint buffers**, for every base, size and
iterations `i < j < i + k`: no byte is owned by both their stages. -/
theorem owns_apart {base size k i j x : Nat} (h1 : i < j) (h2 : j < i + k) :
    Owns base size (stage k i) x → ¬ Owns base size (stage k j) x := by
  have hne := stage_ne (k := k) h1 h2
  intro ⟨a1, a2⟩ ⟨b1, b2⟩
  unfold slot at a1 a2 b1 b2
  rcases Nat.lt_or_gt_of_ne hne with h | h
  · have := Nat.mul_le_mul_right size (Nat.succ_le_of_lt h)
    rw [Nat.succ_mul] at this
    omega
  · have := Nat.mul_le_mul_right size (Nat.succ_le_of_lt h)
    rw [Nat.succ_mul] at this
    omega

end MojoProof.Sym.Ring
