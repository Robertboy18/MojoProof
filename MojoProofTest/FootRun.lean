import MojoProofTest.Foot
import MojoProof.Kernels.FootRun

/-!
# vector_addition's footprint along a run of its paths

Instances of MojoProof/Kernels/FootRun.lean and of `Kernel.Foot.Pre.scalar_regs` at
`vector_addition`'s footprint `vaddF` and its caller's side `vaddF_pre23` (count 5, launch
`L23`, MojoProofTest/Foot.lean):

* `vaddF_bound`: `Kernel.footOf_bound` at `vaddF`: its one scalar, the count, has bound at most
  `2 ^ 31`.
* `vaddF_scalar_regs`: `Kernel.Foot.Pre.scalar_regs` at `vaddF_pre23`: every thread of every
  start at `L23` runs with one frame whose register 3, the count's, holds the word 5.
* `vaddF_guard_lt`: `Kernel.Foot.Pre.guard_lt` at `vaddF_pre23`, at thread 4 and a valuation
  whose register 3 holds the word 5, the entry block's condition true there (`vadd_guard_true`):
  4 is below the count's argument, with no premise on the register's bound.
* `vaddF_taken_lt`: `Kernel.Foot.Pre.taken_lt` at the same valuation: the entry block's exit
  goes to block 21 there, the block the first path takes next, and so 4 is below the count's
  argument with no premise on the condition.
* `vadd_store_acc`: `Kernel.accOf` at the output's store (block 21, statement 8), in the
  context of the first path's first two blocks and the entry block's guard: the output buffer and
  the count; `vadd_store_guard`: `Kernel.accOf_some` there, the guard of its index is the entry
  block's condition, bounding it by parameter 3 of width 32.
* `vaddF_guard_gep`: that bound as the index premise of `Kernel.Foot.Pre.gep_eq` at the output:
  its `getelementptr` of a float at index 4 on the output's block 3 gives offset 16, on `mem5`.
* `vadd_path_guard`: `Kernel.pathAccs_guard` at the first path's accesses `vaddAccs` and the
  output's store among them: its guard is a condition the path takes.
* `run23`, `start23`, `fr23` and `vaddW`: the start at `L23`, `ch₀` and `ω₀` by evaluation, and
  each thread's entry valuation there.
* `vaddW_walk_lt`: `Kernel.Foot.Pre.taken_lt` at each thread's own valuation there: every
  thread whose run walks the first path's first two blocks has its number below the count's
  argument, the exit's destination from the walk (`WalkWith.taken_at`), the count's register
  from the start's frame (`Kernel.Foot.Pre.scalar_regs`), the frame's kernel
  (`Kernel.start_frame_fn`) and the context (`Grid.start_ctx`) from the start.
* `vaddW_taken_lt`: thread 4's run walks them (at thread 5 it does not), so its number is below
  the count's argument.
-/

namespace MojoProofTest.FootRun

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Kernel MojoProofTest.Foot

/-- **`Kernel.footOf_bound` at vector_addition**: every scalar of `vaddF` has bound at most its
sign bit; the one scalar, the 32-bit count, has bound `2 ^ 31` (`vaddF_eq`). -/
theorem vaddF_bound : ∀ s ∈ vaddF.scalars, s.bound ≤ 2 ^ (s.width - 1) :=
  Kernel.footOf_bound vaddF_of

example : vaddF.scalars = [⟨3, 32, 2 ^ 31⟩] := vaddF_eq.2.1

/-- **`Kernel.Foot.Pre.scalar_regs` at vector_addition**: at every address choice and oracle,
every thread of the start at `L23` on the arguments of blocks 1, 2, 3 and count 5 and `mem5`
(`vaddF_start23`) runs with one frame whose register 3 holds the count's word 5. -/
theorem vaddF_scalar_regs {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx}
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L23 (vaddArgs 5) mem5 ch oracle =
      .ok (g, c)) :
    ∀ k < g.threads.size, ∃ t f, g.threads[k]? = some (.run t) ∧ t.frames = [f] ∧
      f.regs 3 = some (.bits 32 (BitVec.ofNat 32 5)) := by
  intro k hk
  obtain ⟨t, f, h1, h2, h3⟩ :=
    Kernel.Foot.Pre.scalar_regs vaddF_of vaddF_pre23.2.2 h (by rfl) k hk
  obtain ⟨v, hv, -, hr⟩ :=
    h3 ⟨3, 32, 2 ^ 31⟩ (by rw [vaddF_eq.2.1]; exact List.mem_singleton_self _) 3
      (by decide +kernel)
  have h5 : (vaddArgs 5)[3]? = some (.bits 32 (BitVec.ofNat 32 5)) := rfl
  rw [h5] at hv
  cases hv
  exact ⟨t, f, h1, h2, hr⟩

/-- **`Kernel.Foot.Pre.guard_lt` at vector_addition**: at `vaddF_pre23`, thread 4 of `L23` and
the valuation `vaddVc 4 5` (register 3 holds the word 5, the count's argument), whose entry
block's condition, node 15, is true (`vadd_guard_true`): 4 is below the count's argument. The
premise on the register's bound of `vadd_guard_lt` is gone: the count's argument is below its
bound by `vaddF_pre23`, and the bound below the sign bit by `Kernel.footOf_bound`. -/
theorem vaddF_guard_lt : 4 < Kernel.wordArg (vaddArgs 5) 3 := by
  have hk : Kernel.keyOf 2 (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.reg 19) =
      some (.inr (1, .node 14)) := by decide +kernel
  have hg : Kernel.guardCount Kernels.vadd.fn_0 2 (.inr (1, .node 14))
      ((((4, vaddD4, vaddS4) :: []).map (·.2.2)).reverse, .node 15) = some (3, 32) := by
    decide +kernel
  refine Kernel.Foot.Pre.guard_lt (fuel := 2) (ds := vaddD4) (ps := [vaddB21]) (ps₁ := [])
    (ps₂ := [vaddB21]) (V := vaddVc 4 5) (b := 2 ^ 31) vaddF_of vaddF_pre23.2.1
    vaddF_pre23.2.2 (by decide +kernel) vadd_path2_phi List.nil_prefix (List.prefix_refl _) rfl
    rfl rfl (by decide +kernel) hk hg vadd_guard_true
    (by rw [vaddF_eq.2.1]; exact List.mem_singleton_self _) ?_
  intro s hs r hq
  rw [vaddF_eq.2.1, List.mem_singleton] at hs
  subst hs
  obtain ⟨h3, hp, -⟩ := List.findIdx?_eq_some_iff_getElem.1 hq
  have hn3 : Kernels.vadd.fn_0.params[3]?.map (·.name) = some (some 3) := by decide +kernel
  rw [List.getElem?_eq_getElem h3, Option.map_some, Option.some.injEq] at hn3
  rw [hn3] at hp
  have : 3 = r := by simpa using hp
  subst this
  exact ⟨BitVec.ofNat 32 5, rfl, by decide, rfl⟩

/-- **The guard puts the output's address inside its buffer** at vector_addition:
`Kernel.Foot.Pre.gep_eq` at `vaddF_pre23` and the output (parameter 2, block 3), with the index
premise `vaddF_guard_lt`: the `getelementptr` of a float at index 4 on the output's offset 0 gives
offset 16, on `mem5`, for every flags. -/
theorem vaddF_guard_gep (fl : GepFlags) :
    gep Kernels.vadd.prog.layout mem5 fl (.fp .float) 0 [.bits 64 (BitVec.ofNat 64 4)]
      (.ptr ⟨3, 0⟩) = .ok (.ptr ⟨3, 16⟩) := by
  obtain ⟨c, hc, hg⟩ := Kernel.Foot.Pre.gep_eq (src := .fp .float) (q := 3)
    (e := ⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false⟩) vaddF_pre23.2.2
    (by rw [vaddF_eq.1]; simp) rfl (by decide +kernel) (.inl rfl) (by decide +kernel)
    vaddF_guard_lt (by decide) fl
  have h3 : Kernel.argBlock Kernels.vadd.fn_0 (vaddArgs 5) 2 = some 3 := rfl
  rw [h3] at hc
  cases hc
  exact hg mem5 (fun _ _ => rfl)

/-- **`Kernel.Foot.Pre.taken_lt` at vector_addition**: at `vaddF_pre23`, thread 4 of `L23` and
the valuation `vaddVc 4 5`, the entry block's exit, the branch on node 15 to blocks 21 and 22,
goes to block 21 (`Exit.dest`, by evaluation), the block the first path takes next, whose
condition it takes as true is node 15 (`Kernel.taken`): so 4 is below the count's argument, with
no premise on the condition's value. -/
theorem vaddF_taken_lt :
    vaddS4.exit.dest (vaddVc 4 5) (vals (vaddVc 4 5) vaddS4.nodes) = some 21 ∧
      4 < Kernel.wordArg (vaddArgs 5) 3 := by
  have hk : Kernel.keyOf 2 (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.reg 19) =
      some (.inr (1, .node 14)) := by decide +kernel
  have hg : Kernel.guardCount Kernels.vadd.fn_0 2 (.inr (1, .node 14))
      ((((4, vaddD4, vaddS4) :: []).map (·.2.2)).reverse, .node 15) = some (3, 32) := by
    decide +kernel
  have hd : vaddS4.exit.dest (vaddVc 4 5) (vals (vaddVc 4 5) vaddS4.nodes) = some 21 := rfl
  refine ⟨hd, Kernel.Foot.Pre.taken_lt (fuel := 2) (ds := vaddD4) (ps := [vaddB21]) (ps₁ := [])
    (ps₂ := [vaddB21]) (V := vaddVc 4 5) (b := 2 ^ 31) (l' := 21) vaddF_of vaddF_pre23.2.1
    vaddF_pre23.2.2 (by decide +kernel) vadd_path2_phi List.nil_prefix (List.prefix_refl _) rfl
    rfl rfl (by decide +kernel) hk hg (by decide +kernel) hd
    (by rw [vaddF_eq.2.1]; exact List.mem_singleton_self _) ?_⟩
  intro s hs r hq
  rw [vaddF_eq.2.1, List.mem_singleton] at hs
  subst hs
  obtain ⟨h3, hp, -⟩ := List.findIdx?_eq_some_iff_getElem.1 hq
  have hn3 : Kernels.vadd.fn_0.params[3]?.map (·.name) = some (some 3) := by decide +kernel
  rw [List.getElem?_eq_getElem h3, Option.map_some, Option.some.injEq] at hn3
  rw [hn3] at hp
  have : 3 = r := by simpa using hp
  subst this
  exact ⟨BitVec.ofNat 32 5, rfl, by decide, rfl⟩

-- At thread 5 and the count 5 the exit goes to block 22, not the first path's next block.
example : vaddS4.exit.dest (vaddVc 5 5) (vals (vaddVc 5 5) vaddS4.nodes) = some 22 := rfl

/-- **`Kernel.accOf` at vector_addition's store**: the output's store, the effect of block 21
at statement 8, through node 7 (the `getelementptr` of statement 7), in the context of blocks 21
and 4 (the latest first) with the entry block's condition, node 15, taken as true, at the
first path's fuel 4: the output buffer (parameter 2, extent the count times 4, written) and the
count (parameter 3, 32 bits, below `2 ^ 31`), by evaluation. -/
theorem vadd_store_acc : Kernel.accOf Kernels.vadd.prog Kernels.vadd.fn_0 4 [vaddB21.2.2, vaddS4]
    [([vaddS4], .node 15)] true false (.fp .float) 0 (some 4) (.node 7) =
      some (⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false⟩, ⟨3, 32, 2 ^ 31⟩) := by
  decide +kernel

/-- **`Kernel.accOf_some` at vector_addition's store**: the guard of the output's index is the
entry block's condition, the one guard of the context, bounding the index's key by parameter 3
at width 32, and the buffer's extent is that parameter's value times the float's store size. -/
theorem vadd_store_guard : (∃ k, ([([vaddS4], .node 15)] : List (List Summary × SVal)).findSome?
      (Kernel.guardCount Kernels.vadd.fn_0 4 k) = some (3, 32)) ∧
    Kernel.Extent.mul (.word 3) (.const 4) =
      .mul (.word 3) (.const (Kernels.vadd.prog.layout.stored (.fp .float))) := by
  obtain ⟨_, -, -, -, -, -, -, -, -, -, -, -, k, -, -, -, -, -, -, -, -, -, -, hg, hx, -⟩ :=
    Kernel.accOf_some vadd_store_acc
  exact ⟨⟨k, hg⟩, hx⟩

/-- vector_addition's first path's accesses, through block 21, at its fuel 4, from no block
before and no guard (`Kernel.footOf`'s start); `vaddAccs_of`. -/
def vaddAccs : List (Kernel.FootBuf × Kernel.FootScalar) :=
  (Kernel.pathAccs Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [] Kernels.vadd.paths.head!).getD []

/-- `Kernel.pathAccs` gives `vaddAccs` at vector_addition's first path, by evaluation. -/
theorem vaddAccs_of :
    Kernel.pathAccs Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [] Kernels.vadd.paths.head! =
      some vaddAccs := by
  decide +kernel

/-- The output's store is one of the first path's accesses (`vadd_store_acc`'s), by evaluation. -/
theorem vadd_store_mem :
    (⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false⟩, ⟨3, 32, 2 ^ 31⟩) ∈ vaddAccs := by
  decide +kernel

/-- **`Kernel.pathAccs_guard` at vector_addition's output store**: the guard bounding the store's
index by parameter 3 at width 32 is the condition a block of the first path takes to the block
after it, in the context of that block and those before it; there is no guard before the path. -/
theorem vadd_path_guard : ∃ g k, Kernel.guardCount Kernels.vadd.fn_0 4 k g = some (3, 32) ∧
    ∃ ps₁ x y ps₂ c, Kernels.vadd.paths.head! = ps₁ ++ x :: y :: ps₂ ∧
      Kernel.taken x.2.2.exit (some y.1) = some c ∧
      g = (x.2.2 :: (ps₁.map (·.2.2)).reverse, c) := by
  obtain ⟨g, k, hk, hg⟩ := Kernel.pathAccs_guard vaddAccs_of _ vadd_store_mem
  rcases hg with hg | ⟨ps₁, x, y, ps₂, c, h1, h2, h3⟩
  · cases hg
  · exact ⟨g, k, hk, ps₁, x, y, ps₂, c, h1, h2, by simpa using h3⟩

/-- The start of vector_addition at `L23` on the arguments of blocks 1, 2, 3 and count 5 and
`mem5`, at address choice `ch₀` and oracle `ω₀` (`vaddF_start23`): its grid and contexts, by
evaluation (the empty grid if it faults). -/
def run23 : Grid × (Nat → Ctx) :=
  match Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L23 (vaddArgs 5) mem5 ch₀ ω₀ with
  | .ok r => r
  | .error _ => (⟨#[], {}⟩, fun _ => MojoProofTest.SymRun.ctx0)

/-- **The start at `L23` is `run23`**, by evaluation. -/
theorem start23 : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L23 (vaddArgs 5) mem5 ch₀ ω₀ =
    .ok (run23.1, run23.2) := rfl

/-- Thread `k`'s frame at the start `run23` (`MojoProofTest.SymRun.frame4 0` if it has none). -/
def fr23 (k : Nat) : Frame :=
  ((Grid.thread run23.1 k).frames.head?).getD (MojoProofTest.SymRun.frame4 0)

/-- Thread `k`'s entry valuation at the start `run23`: its context, step 0, the start's memory
and its frame. -/
def vaddW (k : Nat) : Valuation := Valuation.entry (run23.2 k) 0 run23.1.mem (fr23 k)

/-- **`Kernel.Foot.Pre.taken_lt` along a walk at vector_addition's start**: at `vaddF_pre23`
and the start `run23`, every thread `k` (of the 6) whose run walks the first path's first two
blocks from its entry valuation `vaddW k` has its number below the count's argument: the exit's
destination from the walk (`WalkWith.taken_at` at the split of the form `vadd_path_guard`
gives: the entry block, then block 21), the count's register from the start's frame
(`Kernel.Foot.Pre.scalar_regs`), the frame's kernel (`Kernel.start_frame_fn`) and the context
(`Grid.start_ctx`) from the start. The premises by evaluation are the guard's: its key, its
count and the condition the exit takes, none of them the thread's. -/
theorem vaddW_walk_lt {k : Nat} (hk : k < 6)
    (hw : WalkWith false (vaddW k) [(4, vaddD4, vaddS4), vaddB21]) :
    k < Kernel.wordArg (vaddArgs 5) 3 := by
  have hsz : k < run23.1.threads.size := by
    have h6 : run23.1.threads.size = 6 := by decide +kernel
    omega
  obtain ⟨qs, hq, hx, hc, hd⟩ := WalkWith.taken_at (ps₁ := []) (ps₂ := [])
    (x := (4, vaddD4, vaddS4)) (y := vaddB21) hw rfl
  have hky : Kernel.keyOf 2 (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.reg 19) =
      some (.inr (1, .node 14)) := by decide +kernel
  have hg : Kernel.guardCount Kernels.vadd.fn_0 2 (.inr (1, .node 14))
      ((((4, vaddD4, vaddS4) :: qs).map (·.2.2)).reverse, .node 15) = some (3, 32) := by
    rw [hc]
    decide +kernel
  have ht : Kernel.taken ((vaddW k).lastWith false 4 vaddS4 qs).2.2.exit (some vaddB21.1) =
      some (.node 15) := by
    rw [hx]
    decide +kernel
  obtain ⟨t, f, h1, h2, h3⟩ :=
    Kernel.Foot.Pre.scalar_regs vaddF_of vaddF_pre23.2.2 start23 (by rfl) k hsz
  have hf : fr23 k = f := by
    simp only [fr23, Grid.thread, h1, h2, List.head?_cons, Option.getD_some]
  obtain ⟨t', f', h1', h2', h3', -⟩ := Kernel.start_frame_fn start23 (by rfl) k hsz
  have hfn : (vaddW k).fn = Kernels.vadd.fn_0 := by
    rw [h1] at h1'
    cases h1'
    rw [h2] at h2'
    have hff : f = f' := (List.cons.inj h2').1
    show (fr23 k).fn = _
    rw [hf, hff, h3']
  obtain ⟨hP, -, hE, -⟩ := Grid.start_ctx start23 k
  have hn : k < volume L23.grid * volume L23.block := by
    rw [show volume L23.grid * volume L23.block = 6 by decide +kernel]
    exact hk
  refine Kernel.Foot.Pre.taken_lt (fuel := 2) (ds := vaddD4) (ps := [vaddB21]) (ps₁ := qs)
    (ps₂ := [vaddB21]) (V := vaddW k) (b := 2 ^ 31) (l' := vaddB21.1) vaddF_of
    vaddF_pre23.2.1 vaddF_pre23.2.2 hn vadd_path2_phi hq (List.prefix_refl _)
    hP hfn hE (by decide +kernel) hky hg ht hd
    (by rw [vaddF_eq.2.1]; exact List.mem_singleton_self _) ?_
  intro s hs r hr
  obtain ⟨v, hv, hb, hreg⟩ := h3 s hs r hr
  exact ⟨v, hv, hb, by rw [← hf] at hreg; exact hreg⟩

/-- **Thread 4 walks the first path's first two blocks** at the start `run23`, by evaluation,
and so its number is below the count's argument (`vaddW_walk_lt`). -/
theorem vaddW_taken_lt : WalkWith false (vaddW 4) [(4, vaddD4, vaddS4), vaddB21] ∧
    4 < Kernel.wordArg (vaddArgs 5) 3 := by
  have hw : WalkWith false (vaddW 4) [(4, vaddD4, vaddS4), vaddB21] := by decide +kernel
  exact ⟨hw, vaddW_walk_lt (by decide) hw⟩

-- At thread 5 the first path's first two blocks are no walk: its index is not below the count.
example : ¬ WalkWith false (vaddW 5) [(4, vaddD4, vaddS4), vaddB21] := by decide +kernel

end MojoProofTest.FootRun
