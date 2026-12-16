import MojoProof.Sem.Async
import MojoProof.Sym.Ring

/-!
# The ring of a cp.async pipeline: every completion choice reads the stage's copies

A pipelined loop of `k` stages over `cp.async` (`cp.async.cg.shared.global`,
cp.async.commit_group, `cp.async.wait_group (k - 1)`) keeps `k - 1` groups in flight: a
prologue issues the copies of iterations `0` to `k - 2`, each committed as a group; iteration `j`
issues the copies of iteration `j + k - 1`, commits them, waits with `wait_group (k - 1)` and
reads the buffer of its stage `Ring.stage k j`. This module states that schedule once, for every
number of stages, every family of copies and every iteration, over the asynchronous copies' model
`MojoProof.Sem.Async` (every completion choice), and proves that the consumer reads what its own
iteration's copies wrote.

Definitions:
* `Ring.issue cs`: the copies `cs` and one commit, one group.
* `Ring.pipeline k cp n`: the operations of the prologue and of the first `n` iterations, the
  copies of iteration `i` being `cp i`; the head of iteration `n`.

Proved, for every `k ≥ 1`, buffer base and size, copies `cp` whose copies of iteration `i` write
only bytes of stage `Ring.stage k i`'s buffer (`Ring.Owns`) and are pairwise disjoint, and every
iteration `n`:
* `Ring.lazy_pipeline`: the lazy completion choice at the head of iteration `n` has no uncommitted
  copy, the groups of iterations `n` to `n + k - 2` pending and the copies of iterations `0` to
  `n - 1` landed, in order.
* `Ring.pipeline_determined`: in every run of the operations through iteration `n`'s wait (every
  completion choice), every byte of stage `Ring.stage k n`'s buffer holds the value the copies of
  iterations `0` to `n` give it in issue order, whatever landed early.
* `Ring.pipeline_reads`: so every byte that a copy of iteration `n` writes holds that copy's byte
  (from the global memory, or zero past its `srcSize`) under every completion choice.

What this does not do: it is about one thread's asynchronous copies in the model, not about a
kernel's run. The grid (`MojoProof.Sem.Grid`) faults at a `cp.async`'s inline assembly today, so no
kernel theorem rests on this module yet; that no other access touches a stage's buffer while its
copies are pending is the model's premise (`MojoProof.Sem.Async`). Tests: MojoProofTest/Ring.lean.
-/

namespace MojoProof.Sym.Ring

open MojoProof.Sem

/-- The copies `cs` issued in order, then one cp.async.commit_group: one group. -/
def issue (cs : List AsyncCopy) : List AsyncOp := cs.map .copy ++ [.commit]

/-- The operations of a `k`-stage cp.async pipeline before iteration `n`, iteration `i`'s copies
being `cp i`: the prologue issues iterations `0` to `k - 2`, a group each; iteration `j` issues
iteration `j + (k - 1)`'s group, then `cp.async.wait_group (k - 1)`. -/
def pipeline (k : Nat) (cp : Nat → List AsyncCopy) : Nat → List AsyncOp
  | 0 => (List.range (k - 1)).flatMap fun i => issue (cp i)
  | n + 1 => pipeline k cp n ++ issue (cp (n + (k - 1))) ++ [.wait (k - 1)]

private theorem lazyRun_copies (cs : List AsyncCopy) :
    ∀ s : Async, s.lazyRun (cs.map .copy) = { s with pending := s.pending ++ cs } := by
  induction cs with
  | nil => intro s; simp [Async.lazyRun]
  | cons c cs ih =>
    intro s
    have := ih { s with pending := s.pending ++ [c] }
    simp only [Async.lazyRun] at this ⊢
    simp [List.foldl_cons, Async.lazy, this]

private theorem lazyRun_issue (cs : List AsyncCopy) (gs : List (List AsyncCopy))
    (l : List AsyncCopy) : (⟨[], gs, l⟩ : Async).lazyRun (issue cs) = ⟨[], gs ++ [cs], l⟩ := by
  have h := lazyRun_copies cs ⟨[], gs, l⟩
  simp only [Async.lazyRun] at h ⊢
  simp [issue, List.foldl_append, h, Async.lazy]

private theorem lazyRun_prologue (cp : Nat → List AsyncCopy) (l : List AsyncCopy) :
    ∀ m, (⟨[], [], l⟩ : Async).lazyRun ((List.range m).flatMap fun i => issue (cp i)) =
      ⟨[], (List.range m).map cp, l⟩
  | 0 => by simp [Async.lazyRun]
  | m + 1 => by
    have h := lazyRun_prologue cp l m
    have h2 := lazyRun_issue (cp m) ((List.range m).map cp) l
    simp only [Async.lazyRun] at h h2 ⊢
    rw [List.range_succ, List.flatMap_append, List.foldl_append, h, List.flatMap_singleton, h2,
      List.map_append, List.map_singleton]

private theorem lazy_wait {k : Nat} (hk : 0 < k) (g : Nat → List AsyncCopy) (l : List AsyncCopy) :
    Async.lazy ⟨[], (List.range (k - 1)).map g ++ [g (k - 1)], l⟩ (.wait (k - 1)) =
      ⟨[], (List.range (k - 1)).map (fun i => g (i + 1)), l ++ g 0⟩ := by
  obtain ⟨k, rfl⟩ : ∃ k', k = k' + 1 := ⟨k - 1, by omega⟩
  simp only [Nat.add_sub_cancel]
  rw [← List.map_singleton (f := g), ← List.map_append, ← List.range_succ,
    List.range_succ_eq_map]
  simp [Async.lazy]

/-- **The lazy completion choice at the head of iteration `n`**, for every `k ≥ 1`, copies `cp`
and `n`: no copy uncommitted, the groups of iterations `n` to `n + k - 2` pending, oldest first,
and the copies of iterations `0` to `n - 1` landed, in order. -/
theorem lazy_pipeline {k : Nat} (hk : 0 < k) (cp : Nat → List AsyncCopy) :
    ∀ n, Async.init.lazyRun (pipeline k cp n) =
      ⟨[], (List.range (k - 1)).map (fun i => cp (n + i)), (List.range n).flatMap cp⟩
  | 0 => by simpa [pipeline, Async.init] using lazyRun_prologue cp [] (k - 1)
  | n + 1 => by
    have h := lazy_pipeline hk cp n
    have h2 := lazyRun_issue (cp (n + (k - 1))) ((List.range (k - 1)).map fun i => cp (n + i))
      ((List.range n).flatMap cp)
    have h3 := lazy_wait hk (fun i => cp (n + i)) ((List.range n).flatMap cp)
    simp only [Async.lazyRun] at h h2 ⊢
    rw [pipeline, List.foldl_append, List.foldl_append, h, h2, List.foldl_cons, List.foldl_nil,
      h3, List.range_succ, List.flatMap_append, List.flatMap_singleton, Nat.add_zero]
    simp only [Nat.add_assoc, Nat.add_comm 1]

/-- The premise of `Async.determined` for operations `ops` from the state `s` at byte `x`: every
copy that writes `x` is issued when no copy the lazy run has not landed writes `x`. -/
private def Fresh (s : Async) (ops : List AsyncOp) (x : Nat) : Prop :=
  ∀ p c q, ops = p ++ .copy c :: q → c.Writes x →
    ∀ d ∈ (s.lazyRun p).unlanded, ¬ d.Writes x

private theorem Fresh.append {s : Async} {a b : List AsyncOp} {x : Nat} (ha : Fresh s a x)
    (hb : Fresh (s.lazyRun a) b x) : Fresh s (a ++ b) x := by
  intro p c q h hw
  rcases List.append_eq_append_iff.1 h with ⟨a', rfl, rfl⟩ | ⟨c', rfl, h'⟩
  · have := hb a' c q rfl hw
    simpa [Async.lazyRun, List.foldl_append] using this
  · rcases List.cons_eq_append_iff.1 h' with ⟨rfl, rfl⟩ | ⟨c'', rfl, rfl⟩
    · simpa [Async.lazyRun] using hb [] c q rfl hw
    · exact ha p c c'' rfl hw

private theorem Fresh.op {s : Async} {o : AsyncOp} (ho : o.copy? = none) (x : Nat) :
    Fresh s [o] x := by
  intro p c q h
  rcases p with _ | ⟨a, p⟩
  · cases h
    simp [AsyncOp.copy?] at ho
  · simp at h

private theorem Fresh.copies {x : Nat} :
    ∀ (cs : List AsyncCopy) (s : Async), cs.Pairwise AsyncCopy.Disjoint →
      (∀ c ∈ cs, c.Writes x → ∀ d ∈ s.unlanded, ¬ d.Writes x) → Fresh s (cs.map .copy) x
  | [], _, _, _ => by intro p c q h; simp at h
  | c :: cs, s, hp, h => by
    rw [List.map_cons, ← List.singleton_append]
    refine Fresh.append ?_ ?_
    · intro p c' q e
      rcases p with _ | ⟨a, p⟩
      · simp only [List.nil_append, List.cons.injEq, AsyncOp.copy.injEq] at e
        obtain ⟨rfl, -⟩ := e
        simpa [Async.lazyRun] using h _ List.mem_cons_self
      · simp at e
    · have e : s.lazyRun [.copy c] = { s with pending := s.pending ++ [c] } := by
        simp [Async.lazyRun, Async.lazy]
      rw [e]
      refine Fresh.copies cs _ (List.pairwise_cons.1 hp).2 fun c' hc' hw d hd => ?_
      simp only [Async.unlanded, ← List.append_assoc, List.mem_append, List.mem_singleton] at hd
      rcases hd with hd | rfl
      · exact h c' (List.mem_cons_of_mem _ hc') hw d (by simpa [Async.unlanded] using hd)
      · intro hd
        have := (List.pairwise_cons.1 hp).1 c' hc'
        unfold AsyncCopy.Disjoint at this
        unfold AsyncCopy.Writes at hw hd
        omega

private theorem Fresh.issue {k base size m x : Nat} {cp : Nat → List AsyncCopy}
    (hown : ∀ i, ∀ c ∈ cp i, ∀ x, c.Writes x → Owns base size (stage k i) x)
    (hdis : ∀ i, (cp i).Pairwise AsyncCopy.Disjoint) (is : List Nat)
    (his : ∀ i ∈ is, i < m ∧ m < i + k) (l : List AsyncCopy) :
    Fresh ⟨[], is.map cp, l⟩ (issue (cp m)) x := by
  refine Fresh.append (Fresh.copies _ _ (hdis m) fun c hc hw d hd hd' => ?_) (Fresh.op rfl x)
  simp only [Async.unlanded, List.append_nil, List.mem_flatten, List.mem_map] at hd
  obtain ⟨_, ⟨i, hi, rfl⟩, hd⟩ := hd
  exact owns_apart (his i hi).1 (his i hi).2 (hown i d hd x hd') (hown m c hc x hw)

private theorem fresh_pipeline {k base size x : Nat} {cp : Nat → List AsyncCopy} (hk : 0 < k)
    (hown : ∀ i, ∀ c ∈ cp i, ∀ x, c.Writes x → Owns base size (stage k i) x)
    (hdis : ∀ i, (cp i).Pairwise AsyncCopy.Disjoint) :
    ∀ n, Fresh Async.init (pipeline k cp n) x
  | 0 => by
    suffices ∀ m ≤ k - 1, Fresh ⟨[], [], []⟩ ((List.range m).flatMap fun i => issue (cp i)) x from
      this _ (Nat.le_refl _)
    intro m
    induction m with
    | zero => intro _ p c q h; simp at h
    | succ m ih =>
      intro hm
      rw [List.range_succ, List.flatMap_append, List.flatMap_singleton]
      refine Fresh.append (ih (by omega)) ?_
      rw [lazyRun_prologue]
      exact Fresh.issue hown hdis _ (fun i hi => by simp at hi; omega) []
  | n + 1 => by
    rw [pipeline]
    refine Fresh.append (Fresh.append (fresh_pipeline hk hown hdis n) ?_) ?_
    · have e : (List.range (k - 1)).map (fun i => cp (n + i)) =
          ((List.range (k - 1)).map (n + ·)).map cp := by rw [List.map_map]; rfl
      rw [lazy_pipeline hk, e]
      exact Fresh.issue hown hdis _ (fun i hi => by simp at hi; omega) _
    · exact Fresh.op rfl x

/-- **Every completion choice gives the stage's bytes their copies' values**, for every `k ≥ 1`,
buffer base and size, copies `cp` whose copies of iteration `i` write only bytes of stage
`stage k i`'s buffer and are pairwise disjoint, iteration `n`, global memory `gm`, initial shared
memory `sm` and byte `x` of stage `stage k n`'s buffer: in every run of the operations through
iteration `n`'s `wait_group (k - 1)`, the shared memory holds at `x` the value the copies of
iterations `0` to `n` give it, landed in issue order. -/
theorem pipeline_determined {k base size : Nat} {cp : Nat → List AsyncCopy} (hk : 0 < k)
    (hown : ∀ i, ∀ c ∈ cp i, ∀ x, c.Writes x → Owns base size (stage k i) x)
    (hdis : ∀ i, (cp i).Pairwise AsyncCopy.Disjoint) (n : Nat) (gm sm : Nat → UInt8) {x : Nat}
    (hx : Owns base size (stage k n) x) {t : Async}
    (h : Async.Run Async.init (pipeline k cp (n + 1)) t) :
    t.smem gm sm x = ((List.range (n + 1)).flatMap cp).foldl (AsyncCopy.land gm) sm x := by
  rw [Async.determined _ gm sm x (fresh_pipeline hk hown hdis (n + 1)) ?_ h, Async.smem,
    lazy_pipeline hk]
  intro d hd hw
  simp only [lazy_pipeline hk, Async.unlanded, List.append_nil, List.mem_flatten,
    List.mem_map] at hd
  obtain ⟨_, ⟨i, hi, rfl⟩, hd⟩ := hd
  simp only [List.mem_range] at hi
  exact owns_apart (i := n) (j := n + 1 + i) (k := k) (by omega) (by omega) hx
    (hown _ d hd x hw)

/-- **The consumer reads its own iteration's copies, under every completion choice**, for every
`k ≥ 1`, buffer base and size, copies `cp` as in `pipeline_determined`, iteration `n`, copy `c` of
iteration `n`, offset `o < c.size`, global memory `gm` and initial shared memory `sm`: in every
run of the operations through iteration `n`'s `wait_group (k - 1)`, shared byte `c.dst + o` is
the global byte `c.src + o` when `o < c.srcSize` and zero otherwise. -/
theorem pipeline_reads {k base size : Nat} {cp : Nat → List AsyncCopy} (hk : 0 < k)
    (hown : ∀ i, ∀ c ∈ cp i, ∀ x, c.Writes x → Owns base size (stage k i) x)
    (hdis : ∀ i, (cp i).Pairwise AsyncCopy.Disjoint) (n : Nat) (gm sm : Nat → UInt8)
    {c : AsyncCopy} (hc : c ∈ cp n) {o : Nat} (ho : o < c.size) {t : Async}
    (h : Async.Run Async.init (pipeline k cp (n + 1)) t) :
    t.smem gm sm (c.dst + o) = if o < c.srcSize then gm (c.src + o) else 0 := by
  have hw : c.Writes (c.dst + o) := ⟨Nat.le_add_right _ _, by omega⟩
  rw [pipeline_determined hk hown hdis n gm sm (hown n c hc _ hw) h, List.range_succ,
    List.flatMap_append, List.flatMap_singleton]
  obtain ⟨u, v, e⟩ := List.append_of_mem hc
  have hv : ∀ d ∈ v, ¬ d.Writes (c.dst + o) := by
    have hp := hdis n
    rw [e, List.pairwise_append, List.pairwise_cons] at hp
    intro d hd hd'
    have := hp.2.1.1 d hd
    unfold AsyncCopy.Disjoint at this
    unfold AsyncCopy.Writes at hd'
    omega
  have out : ∀ (cs : List AsyncCopy) (m : Nat → UInt8), (∀ d ∈ cs, ¬ d.Writes (c.dst + o)) →
      cs.foldl (AsyncCopy.land gm) m (c.dst + o) = m (c.dst + o) := by
    intro cs
    induction cs with
    | nil => intro _ _; rfl
    | cons d cs ih =>
      intro m hd
      rw [List.foldl_cons, ih _ fun d' h' => hd d' (List.mem_cons_of_mem _ h')]
      simp [AsyncCopy.land, hd d List.mem_cons_self]
  rw [e, ← List.append_assoc, List.foldl_append, List.foldl_cons, out v _ hv]
  simp [AsyncCopy.land, hw]

end MojoProof.Sym.Ring
