import MojoProofTest.Foot
import MojoProof.Kernels.FootRun

/-!
# vector_addition's footprint along a run of its paths

Instances of MojoProof/Kernels/FootRun.lean and of `Kernel.Foot.Pre.scalar_regs` at
`vector_addition`'s footprint `vaddF` and its caller's side `vaddF_pre23` (count 5, launch
`L23`, MojoProofTest/Foot.lean):

* `vaddF_bound`: `Kernel.footOf_bound` at `vaddF`: its one scalar, the count, has bound at most
  `2 ^ 31`.
* `vaddF_ty`: `Kernel.footOf_scalar_ty` at `vaddF`: the count's parameter, 3, is an `i32`.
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
* `vadd_path_guard`: `Kernel.pathAccs_guard` at the first path's split before block 21 and each
  of its three effects, the two inputs' loads and the output's store: each its access of
  `vaddAccs`, its index's key bounded by the entry block's condition, the one guard there, taken
  to block 21.
* `guard_two`: `Kernel.pathAccs_guard` at two loads of equal accesses under different guards
  (`guardS2`, `guardGs`; the reviewer's case): at each, the theorem's guard is that load's own.
* `vadd_store_base`: `Kernel.bufBase_some` at that store's base, register 6: the first field of
  the copy load of the output's parameter, statement 0 of the entry block.
* `run23`, `start23`, `fr23` and `vaddW`: the start at `L23`, `ch₀` and `ω₀` by evaluation, and
  each thread's entry valuation there.
* `vaddW_walk_lt`: `Kernel.Foot.Pre.taken_lt` at each thread's own valuation there: every
  thread whose run walks the first path's first two blocks has its number below the count's
  argument, the exit's destination from the walk (`WalkWith.taken_at`), the count's register
  from the start's frame (`Kernel.Foot.Pre.scalar_regs`), the frame's kernel
  (`Kernel.start_frame_fn`) and the context (`Grid.start_ctx`) from the start.
* `vaddW_taken_lt`: thread 4's run walks them (at thread 5 it does not), so its number is below
  the count's argument.
* `vaddW_copy`: `Kernel.copyLoad_start` at each thread's entry valuation there, its round trip
  from `vaddF_pre23` (`Kernel.Foot.Pre.copy_round`): the load of the output's copy gives the
  output's argument, a pointer to block 3.
* `poison_not_pre`: the reviewer's case, a struct argument with a `poison` tail, which encodes but
  does not decode back, meets no `vaddF.Pre` (`Kernel.Foot.Pre.copy_round`).
* `vaddF_effAt21`: `Kernel.Foot.effAt_reach` at `vaddF_of`, at every start: when the entry block
  exits to block 21, block 21's effects are at `vaddF`'s places, with no walk to `ret` asked.
-/

namespace MojoProofTest.FootRun

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels MojoProofTest.Kernel
  MojoProofTest.Foot

/-- **`Kernel.footOf_bound` at vector_addition**: every scalar of `vaddF` has bound at most its
sign bit; the one scalar, the 32-bit count, has bound `2 ^ 31` (`vaddF_eq`). -/
theorem vaddF_bound : ∀ s ∈ vaddF.scalars, s.bound ≤ 2 ^ (s.width - 1) :=
  Kernel.footOf_bound vaddF_of

/-- **`Kernel.footOf_scalar_ty` at vector_addition**: the parameter of every scalar of `vaddF` is
an integer of the scalar's width; for the one scalar, the count, parameter 3 is an `i32`. -/
theorem vaddF_ty : ∀ s ∈ vaddF.scalars,
    Kernels.vadd.fn_0.params[s.param]?.map (·.ty) = some (.int s.width) :=
  Kernel.footOf_scalar_ty vaddF_of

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
  suffices h : Kernel.cellOf Kernels.vadd.fn_0 L23 4 < Kernel.wordArg (vaddArgs 5) 3 by
    rwa [Kernels.vadd_cell, id_eq] at h
  have hk : Kernel.keyOf 2 (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.reg 19) =
      some (.inr (1, .node 14)) := by decide +kernel
  have hg : Kernel.guardCount Kernels.vadd.fn_0 2 (.inr (1, .node 14))
      ((((4, vaddD4, vaddS4) :: []).map (·.2.2)).reverse, .node 15, true) = some (3, 32) := by
    decide +kernel
  refine Kernel.Foot.Pre.guard_lt (fuel := 2) (ds := vaddD4) (ps := [vaddB21]) (ps₁ := [])
    (ps₂ := [vaddB21]) (V := vaddVc 4 5) (b := 2 ^ 31) (i := Kernel.cellOf Kernels.vadd.fn_0 L23 4)
    vaddF_of vaddF_pre23.2.2 vadd_path2_phi List.nil_prefix (List.prefix_refl _) hk
    (fun _ hu => Kernel.isGidxAny_eval (fuel := 2) vaddF_of vaddF_pre23.2.1 (by decide +kernel)
      (Kernel.noPhi_prefix vadd_path2_phi (List.prefix_refl _)) (by decide +kernel) rfl rfl rfl hu)
    hg vadd_guard_true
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
  obtain ⟨c, hc, hg⟩ := Kernel.Foot.Pre.gep_eq (src := .fp .float) (cnt := .word 3)
    (e := ⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false, none⟩) vaddF_pre23.2.2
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
      ((((4, vaddD4, vaddS4) :: []).map (·.2.2)).reverse, .node 15, true) = some (3, 32) := by
    decide +kernel
  have hd : vaddS4.exit.dest (vaddVc 4 5) (vals (vaddVc 4 5) vaddS4.nodes) = some 21 := rfl
  suffices h : Kernel.cellOf Kernels.vadd.fn_0 L23 4 < Kernel.wordArg (vaddArgs 5) 3 by
    rw [Kernels.vadd_cell, id_eq] at h
    exact ⟨hd, h⟩
  refine Kernel.Foot.Pre.taken_lt (fuel := 2) (ds := vaddD4) (ps := [vaddB21]) (ps₁ := [])
    (ps₂ := [vaddB21]) (V := vaddVc 4 5) (b := 2 ^ 31) (l' := 21)
    (i := Kernel.cellOf Kernels.vadd.fn_0 L23 4) vaddF_of vaddF_pre23.2.2 vadd_path2_phi
    List.nil_prefix (List.prefix_refl _) hk
    (fun _ hu => Kernel.isGidxAny_eval (fuel := 2) vaddF_of vaddF_pre23.2.1 (by decide +kernel)
      (Kernel.noPhi_prefix vadd_path2_phi (List.prefix_refl _)) (by decide +kernel) rfl rfl rfl hu)
    hg (by decide +kernel) hd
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

-- At thread 5 and the count 5 the exit goes to block 22, not the first path's next block.
example : vaddS4.exit.dest (vaddVc 5 5) (vals (vaddVc 5 5) vaddS4.nodes) = some 22 := rfl

/-- **`Kernel.accOf` at vector_addition's store**: the output's store, the effect of block 21
at statement 8, through node 7 (the `getelementptr` of statement 7), in the context of blocks 21
and 4 (the latest first) with the entry block's condition, node 15, taken as true, at the
first path's fuel 4: the output buffer (parameter 2, extent the count times 4, written) and the
count (parameter 3, 32 bits, below `2 ^ 31`), by evaluation. -/
theorem vadd_store_acc : Kernel.accOf Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [vaddB21.2.2, vaddS4]
    [([vaddS4], .node 15, true)] true false (.fp .float) 0 (some 4) (.node 7) =
      some (⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false, none⟩,
        some ⟨3, 32, 2 ^ 31⟩) := by
  decide +kernel

/-- **`Kernel.accOf_some` at vector_addition's store**: the guard of the output's index is the
entry block's condition, the one guard of the context, bounding the index's key by parameter 3
at width 32, and the buffer's extent is that parameter's value times the float's store size. -/
theorem vadd_store_guard :
    (∃ k, ([([vaddS4], .node 15, true)] : List (List Summary × SVal × Bool)).findSome?
      (Kernel.guardCount Kernels.vadd.fn_0 4 k) = some (3, 32)) ∧
    Kernel.Extent.mul (.word 3) (.const 4) =
      .mul (.word 3) (.const (Kernels.vadd.prog.layout.stored (.fp .float))) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, -, -, -, -, -, -, -, -, -,
    ⟨k, _, -, hg, -⟩ | ⟨_, -, -, -, -, ⟨⟩, -⟩ | ⟨_, _, -, -, -, -, -, ⟨⟩⟩ |
    ⟨_, _, _, -, -, -, -, ⟨⟩, -⟩, hx, -⟩ :=
    Kernel.accOf_some vadd_store_acc
  obtain ⟨hc, rfl, -⟩ := Kernel.findSome?_guardBound hg
  exact ⟨⟨k, hc⟩, hx⟩

/-- vector_addition's first path's accesses, through block 21, at its fuel 4, from no block
before and no guard (`Kernel.footOf`'s start); `vaddAccs_of`. -/
def vaddAccs : List (Kernel.FootBuf × Option Kernel.FootScalar) :=
  (Kernel.pathAccs Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [] [] Kernels.vadd.paths.head!).getD []

/-- `Kernel.pathAccs` gives `vaddAccs` at vector_addition's first path, by evaluation. -/
theorem vaddAccs_of :
    Kernel.pathAccs Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [] [] Kernels.vadd.paths.head! =
      some vaddAccs := by
  decide +kernel

/-- The output's store is one of the first path's accesses (`vadd_store_acc`'s), by evaluation. -/
theorem vadd_store_mem :
    (⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false, none⟩, some ⟨3, 32, 2 ^ 31⟩) ∈
      vaddAccs := by
  decide +kernel

/-- The first input's access, read, with the count as its scalar: `vaddAccs`' first, and the
access of each of `guardS2`'s loads. -/
def guardAcc : Kernel.FootBuf × Option Kernel.FootScalar :=
  (⟨0, .mul (.word 3) (.const 4), 4, true, false, 0, true, none⟩, some ⟨3, 32, 2 ^ 31⟩)

/-- **`Kernel.pathAccs_guard` at vector_addition's two loads and its store**: at the first path's
split before block 21 (the entry block before it, block 31 after it), each effect `j` of block
21's summary, the load of each input and the output's store, has access `vaddAccs[j]`, read by
`Kernel.effAcc` in the context of block 21 and the entry block under the guards
`Kernel.guardsTo` gives there, the entry block's condition `%15` alone (taken to block 21), with
the count as its scalar; it is a `load` or `store` through a `getelementptr` node whose index has
key `k`, and `%15` bounds `k` by parameter 3 at width 32. The split, the guards and each effect's
access by evaluation; the guard of each occurrence from the theorem. -/
theorem vadd_path_guard : ∀ j < 3, ∃ x a, vaddB21.2.2.effs[j]? = some x ∧ vaddAccs[j]? = some a ∧
    Kernel.effAcc Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [vaddB21.2.2, vaddS4]
      [([vaddS4], .node 15, true)] x = some (some a) ∧ a.2 = some ⟨3, 32, 2 ^ 31⟩ ∧
    ∃ lbl pc p, (x = .load lbl pc p ∨ ∃ v, x = .store lbl pc v p) ∧
    ∃ ctx₁ glbl gpc base idx k tw,
      Kernel.nodeOf 4 [vaddB21.2.2, vaddS4] p = some (ctx₁, .gep glbl gpc base idx) ∧
      Kernel.indexKey Kernels.vadd.prog Kernels.vadd.fn_0 4 ctx₁ idx = some (k, tw) ∧
      Kernel.guardCount Kernels.vadd.fn_0 4 k ([vaddS4], .node 15, true) = some (3, 32) := by
  have hps : Kernels.vadd.paths.head! = [(4, vaddD4, vaddS4)] ++
      (21, vaddB21.2.1, vaddB21.2.2) :: [Kernels.vadd.paths.head![2]!] := by decide +kernel
  have hg : Kernel.guardsTo [] [] 21 [(4, vaddD4, vaddS4)] = [([vaddS4], .node 15, true)] := by
    decide +kernel
  have key : ∀ j < 3, vaddB21.2.2.effs[j]? = some vaddB21.2.2.effs[j]! ∧
      vaddAccs[j]? = some (vaddAccs.getD j guardAcc) ∧
      Kernel.effAcc Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [vaddB21.2.2, vaddS4]
        [([vaddS4], .node 15, true)] vaddB21.2.2.effs[j]! = some (some (vaddAccs.getD j guardAcc)) ∧
      (vaddAccs.getD j guardAcc).2 = some ⟨3, 32, 2 ^ 31⟩ ∧
      (vaddAccs.getD j guardAcc).1.xor = none := by decide +kernel
  intro j hj
  obtain ⟨hx, ha, he, hs, hxn⟩ := key j hj
  obtain ⟨-, -, lbl, pc, p, hlp, ctx₁, glbl, gpc, base, idx, hn, hor⟩ :=
    Kernel.pathAccs_guard vaddAccs_of hps hx (a := vaddAccs.getD j guardAcc) (by rw [hg]; exact he)
  obtain ⟨k, tw, hk, g, hgm, cnt, hgc⟩ := hor.resolve_right fun h =>
    h.elim (fun h => nomatch h.1.symm.trans hs) fun h =>
      h.elim (fun ⟨_, h, _⟩ => nomatch h.symm.trans hxn) fun ⟨_, _, h, _⟩ => nomatch h.symm.trans hs
  have hp : Kernel.guardParts 4 [([vaddS4], .node 15, true)] = [([vaddS4], .node 15, true)] := by
    decide +kernel
  rw [hg, hp, List.mem_singleton] at hgm
  subst hgm
  rw [hs] at hgc
  exact ⟨_, _, hx, ha, he, hs, lbl, pc, p, hlp, ctx₁, glbl, gpc, base, idx, k, tw, hn, hk,
    Kernel.guardBound_count hgc⟩

-- `vadd_path_guard` before, at the store (some effect, some guards, all `%15`): it follows.
example : ∃ (j : Nat) (x : SEff), vaddB21.2.2.effs[j]? = some x ∧ ∃ gs₀,
    Kernel.effAcc Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [vaddB21.2.2, vaddS4] gs₀ x =
      some (some (⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false, none⟩,
        some ⟨3, 32, 2 ^ 31⟩)) ∧
    (∀ g ∈ gs₀, g = ([vaddS4], .node 15, true)) ∧
    ∃ lbl pc p, (x = .load lbl pc p ∨ ∃ v, x = .store lbl pc v p) ∧
    ∃ ctx₁ glbl gpc base idx k tw,
      Kernel.nodeOf 4 [vaddB21.2.2, vaddS4] p = some (ctx₁, .gep glbl gpc base idx) ∧
      Kernel.indexKey Kernels.vadd.prog Kernels.vadd.fn_0 4 ctx₁ idx = some (k, tw) ∧
      Kernel.guardCount Kernels.vadd.fn_0 4 k ([vaddS4], .node 15, true) = some (3, 32) := by
  obtain ⟨x, a, hx, ha, he, -, h⟩ := vadd_path_guard 2 (by decide)
  obtain rfl : a =
      (⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false, none⟩, some ⟨3, 32, 2 ^ 31⟩) :=
    Option.some.inj (ha.symm.trans (by decide +kernel))
  exact ⟨2, x, hx, _, he, fun g hg => List.mem_singleton.1 hg, h⟩

-- `vadd_path_guard` two forms before: the guard and a split of the path at the guard's block.
example : ∃ g k, Kernel.guardCount Kernels.vadd.fn_0 4 k g = some (3, 32) ∧
    ∃ ps₁ x y ps₂ c, Kernels.vadd.paths.head! = ps₁ ++ x :: y :: ps₂ ∧
      Kernel.taken x.2.2.exit (some y.1) = some c ∧
      g = (x.2.2 :: (ps₁.map (·.2.2)).reverse, c) := by
  obtain ⟨-, -, -, -, -, -, -, -, -, -, -, -, -, -, -, k, -, -, -, hk⟩ :=
    vadd_path_guard 2 (by decide)
  exact ⟨_, k, hk, [], (4, vaddD4, vaddS4), vaddB21, [Kernels.vadd.paths.head![2]!],
    (.node 15, true), by decide +kernel, by decide +kernel, rfl⟩

/-- A block like vector_addition's block 21 (`vaddB21`) whose two effects load the first input
through one statement (`21 3`), so with equal footprint fields: the first at the entry block's
global index (its node 14, through block 21's `trunc` and `sext`), the second at a global index
the block computes itself (its node 15), compared with the count by the block's own condition
(node 18, `icmp slt`). The case it tests: a guard for an access read off the accesses' list
could be the first's for the second. -/
def guardS2 : Summary :=
  { vaddB21.2.2 with
    nodes := vaddB21.2.2.nodes ++ [.call 4 7, .cast .zext 64 (.node 8), .call 4 9,
      .cast .zext 64 (.node 10), .call 4 11, .cast .sext 64 (.node 12),
      .bin .mul { nuw := false, nsw := false, exact := false, disjoint := false } 64 (.node 11)
        (.node 13),
      .bin .add { nuw := false, nsw := false, exact := false, disjoint := false } 64 (.node 14)
        (.node 9),
      .gep 21 2 (.reg 10) (.node 15), .cast .sext 64 (.reg 3), .icmp .slt 64 (.node 15) (.node 17)]
    effs := [.load 21 3 (.node 2), .load 21 3 (.node 16)] }

/-- The guards before `guardS2`: the entry block's condition `%15`, then `guardS2`'s node 18. -/
def guardGs : List (List Summary × SVal × Bool) :=
  [([vaddS4], .node 15, true), ([guardS2, vaddS4], .node 18, true)]

/-- **Two equal accesses with different guards, each its own** (`Kernel.pathAccs_guard`): the
path of `guardS2` alone after the entry block, under `guardGs`, has two equal accesses
`guardAcc`; at effect `j` (0 or 1) the theorem gives a load through a `getelementptr` whose index
key `k` a guard bounds by the count, and that guard is guard `j` of `guardGs`, the one guard of
`guardGs` that bounds `k` (`Kernel.guardCount`). The accesses, keys and counts by evaluation; the
guard from the theorem. -/
theorem guard_two :
    Kernel.pathAccs Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [vaddS4] guardGs [(21, [], guardS2)] =
      some [guardAcc, guardAcc] ∧
    ∀ j < 2, ∃ x, guardS2.effs[j]? = some x ∧ ∃ lbl pc p, x = .load lbl pc p ∧
      ∃ ctx₁ glbl gpc base idx k tw,
        Kernel.nodeOf 4 [guardS2, vaddS4] p = some (ctx₁, .gep glbl gpc base idx) ∧
        Kernel.indexKey Kernels.vadd.prog Kernels.vadd.fn_0 4 ctx₁ idx = some (k, tw) ∧
        ∃ g, guardGs[j]? = some g ∧ Kernel.guardCount Kernels.vadd.fn_0 4 k g = some (3, 32) ∧
        ∀ g' ∈ guardGs, Kernel.guardCount Kernels.vadd.fn_0 4 k g' = some (3, 32) → g' = g := by
  have hp : Kernel.pathAccs Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [vaddS4] guardGs
      [(21, [], guardS2)] = some [guardAcc, guardAcc] := by decide +kernel
  have key : ∀ j < 2, guardS2.effs[j]? = some guardS2.effs[j]! ∧
      Kernel.effAcc Kernels.vadd.prog Kernels.vadd.fn_0 4 [] [guardS2, vaddS4] guardGs
        guardS2.effs[j]! = some (some guardAcc) ∧
      (match guardS2.effs[j]! with | .load .. => true | _ => false) = true ∧
      ∀ g ∈ guardGs, (match guardS2.effs[j]! with
        | .load _ _ p => (Kernel.nodeOf 4 [guardS2, vaddS4] p).bind fun
          | (c, .gep _ _ _ idx) =>
            (Kernel.indexKey Kernels.vadd.prog Kernels.vadd.fn_0 4 c idx).map
              fun kt => decide (Kernel.guardCount Kernels.vadd.fn_0 4 kt.1 g = some (3, 32))
          | _ => none
        | _ => none) = some (decide (guardGs[j]? = some g)) := by decide +kernel
  refine ⟨hp, fun j hj => ?_⟩
  obtain ⟨hx, he, hl, hg⟩ := key j hj
  obtain ⟨-, -, lbl, pc, p, hlp, ctx₁, glbl, gpc, base, idx, hn, hor⟩ :=
    Kernel.pathAccs_guard hp (ps₀ := []) (l := 21) (ds := []) (S := guardS2) (rest := []) rfl hx he
  obtain ⟨k, tw, hk, g, hgm, cnt, hgc⟩ := hor.resolve_right fun h => by simp [guardAcc] at h
  have hlp' : guardS2.effs[j]! = .load lbl pc p := by
    rcases hlp with h | ⟨v, h⟩
    · exact h
    · rw [h] at hl
      simp at hl
  have hn' : Kernel.nodeOf 4 [guardS2, vaddS4] p = some (ctx₁, .gep glbl gpc base idx) := hn
  have hgc' : Kernel.guardCount Kernels.vadd.fn_0 4 k g = some (3, 32) :=
    Kernel.guardBound_count (s := ⟨3, 32, 2 ^ 31⟩) hgc
  have hj : ∀ g' ∈ guardGs, Kernel.guardCount Kernels.vadd.fn_0 4 k g' = some (3, 32) →
      guardGs[j]? = some g' := by
    intro g' hg' hc
    have h := hg g' hg'
    rw [hlp'] at h
    simp only [hn', Option.bind_some, hk, Option.map_some, Option.some.injEq] at h
    exact (decide_eq_decide.1 h).1 hc
  have hgj := hj g hgm hgc'
  exact ⟨_, hx, lbl, pc, p, hlp', ctx₁, glbl, gpc, base, idx, k, tw, hn', hk, g, hgj, hgc',
    fun g' hg' hc => Option.some.inj ((hj g' hg' hc).symm.trans hgj)⟩

/-- **`Kernel.bufBase_some` at the output's store**: the store's pointer (node 7 of block 21) is
a `getelementptr` on register 6, which `Kernel.bufBase` takes, in the context of the first
path's first two blocks, to parameter 2 (the output); by `Kernel.bufBase_some` register 6 is the
node `extractvalue … 0` of a node `load` through parameter 2's register, a buffer parameter, and
that load is statement 0 of the entry block, the copy load of `vadd_copy_round` at `i = 0`. -/
theorem vadd_store_base : vaddB21.2.2.nodes[7]? = some (.gep 21 7 (.reg 6) (.node 1)) ∧
    Kernel.bufBase Kernels.vadd.prog.layout Kernels.vadd.fn_0 4 [vaddB21.2.2, vaddS4] (.reg 6) =
      some 2 ∧
    ∃ ctx₁ a ctx₂ lbl pc p r,
      Kernel.nodeOf 4 [vaddB21.2.2, vaddS4] (.reg 6) = some (ctx₁, .extract [0] a) ∧
      Kernel.nodeOf 4 ctx₁ a = some (ctx₂, .load lbl pc p) ∧
      Kernel.resolve 4 ctx₂ p = some (.inl r) ∧ Kernel.paramOf Kernels.vadd.fn_0 r = some 2 ∧
      Kernels.vadd.fn_0.params[2]?.any Param.buffer = true ∧
      Kernels.vadd.fn_0.stmtAt lbl pc = some ⟨some 5,
        .load false Kernels.vadd.argTy (.mk (.ptr 0) (.loc 2)) (some 8), []⟩ := by
  have hb : Kernel.bufBase Kernels.vadd.prog.layout Kernels.vadd.fn_0 4 [vaddB21.2.2, vaddS4]
      (.reg 6) = some 2 := by
    decide +kernel
  refine ⟨by decide +kernel, hb, ?_⟩
  rcases Kernel.bufBase_some hb with ⟨r, -, -, hq⟩ | ⟨ctx₁, a, ctx₂, lbl, pc, p, r, hn, hl, h⟩
  · exact absurd hq (by decide +kernel)
  · have hn' : Kernel.nodeOf 4 [vaddB21.2.2, vaddS4] (.reg 6) =
        some ([vaddS4], .extract [0] (.node 0)) := by decide +kernel
    rw [hn'] at hn
    cases hn
    have hl' : Kernel.nodeOf 4 [vaddS4] (.node 0) = some ([vaddS4], .load 4 0 (.reg 2)) := by
      decide +kernel
    rw [hl'] at hl
    cases hl
    exact ⟨_, _, _, _, _, _, _, hn', hl', h.1, h.2.1, h.2.2.1, rfl⟩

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
      ((((4, vaddD4, vaddS4) :: qs).map (·.2.2)).reverse, .node 15, true) = some (3, 32) := by
    rw [hc]
    decide +kernel
  have ht : Kernel.taken ((vaddW k).lastWith false 4 vaddS4 qs).2.2.exit (some vaddB21.1) =
      some (.node 15, true) := by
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
  suffices h : Kernel.cellOf Kernels.vadd.fn_0 L23 k < Kernel.wordArg (vaddArgs 5) 3 by
    rwa [Kernels.vadd_cell, id_eq] at h
  refine Kernel.Foot.Pre.taken_lt (fuel := 2) (ds := vaddD4) (ps := [vaddB21]) (ps₁ := qs)
    (ps₂ := [vaddB21]) (V := vaddW k) (b := 2 ^ 31) (l' := vaddB21.1)
    (i := Kernel.cellOf Kernels.vadd.fn_0 L23 k) vaddF_of vaddF_pre23.2.2 vadd_path2_phi hq
    (List.prefix_refl _) hky
    (fun _ hu => Kernel.isGidxAny_eval (fuel := 2) vaddF_of vaddF_pre23.2.1 hn
      (Kernel.noPhi_prefix vadd_path2_phi (List.prefix_refl _)) (by decide +kernel) hP hfn hE hu)
    hg ht hd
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

/-- **`Kernel.copyLoad_start` at vector_addition**: at the start `run23`, every thread `k` (of
the 6) loads the output's argument from its copy at its entry valuation `vaddW k`: the load of
the entry block's statement 0 through register 2, the output's copy (the node whose first field
is the output store's base, `vadd_store_base`), evaluates at every node values to the output's
argument, a pointer to offset 0 of block 3 with the empty tail, whose round trip at the copy's
type `vaddF_pre23` gives (`Kernel.Foot.Pre.copy_round`). -/
theorem vaddW_copy {k : Nat} (hk : k < 6) (vs : List (Except Fault Val)) :
    (SNode.load 4 0 (.reg 2)).eval (vaddW k) vs =
      .ok (.agg [.ptr ⟨3, 0⟩, Kernels.vadd.argTail]) := by
  have hsz : k < run23.1.threads.size := by
    have h6 : run23.1.threads.size = 6 := by decide +kernel
    omega
  obtain ⟨t, f, h1, h2, -, -⟩ := Kernel.start_frame_fn start23 (by rfl) k hsz
  have hf : (Grid.thread run23.1 k).frames = [fr23 k] := by
    simp only [fr23, Grid.thread, h1, h2, List.head?_cons, Option.getD_some]
  exact Kernel.copyLoad_start start23 hsz hf (i := 2) (lbl := 4) (pc := 0) (d := some 5)
    (vol := false) (sp := 0) (o := .loc 2) (al := some 8) (md := []) rfl rfl (by decide +kernel)
    rfl (by decide +kernel) rfl
    (Kernel.Foot.Pre.copy_round vaddF_pre23.2.2 (i := 2) rfl (by decide +kernel) rfl)
    (by decide +kernel) (fun _ _ e _ => e) 0 vs

/-- vector_addition's arguments at count 5 with the first input's struct `{ ptr ⟨1, 0⟩, poison }`,
its tail `poison` in place of the empty `argTail` (the reviewer's case). -/
def argsPoison : List Val := (vaddArgs 5).set 0 (.agg [.ptr ⟨1, 0⟩, .poison])

/-- **The reviewer's `poison`-tail argument fails `F.Pre`**: in `argsPoison` the
first input's struct encodes at the copy's type (all that `F.Pre`'s `byval` asked at fea1c6ff) and
is not defined (`Val.defined`), so in no codec's image (`Layout.Codec.defined`), and its bytes do
not decode back to it (they decode to `{ ptr ⟨1, 0⟩, argTail }`: the tail `poison` has no bytes),
so with no memory do these arguments meet `vaddF.Pre` (`Kernel.Foot.Pre.copy_round`). By
evaluation. -/
theorem poison_not_pre :
    (Kernels.vadd.prog.layout.encode Kernels.vadd.argTy (.agg [.ptr ⟨1, 0⟩, .poison])).isSome ∧
    (Val.agg [.ptr ⟨1, 0⟩, .poison]).defined = false ∧
    ∀ m, ¬ vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout argsPoison m := by
  refine ⟨by decide +kernel, by decide +kernel, fun m hP => ?_⟩
  obtain ⟨bs, he, hd⟩ := Kernel.Foot.Pre.copy_round hP (i := 0) (t := Kernels.vadd.argTy)
    (v := .agg [.ptr ⟨1, 0⟩, .poison]) rfl (by decide +kernel) rfl
  have h : (Kernels.vadd.prog.layout.encode Kernels.vadd.argTy (.agg [.ptr ⟨1, 0⟩, .poison])).bind
      (Kernels.vadd.prog.layout.decode Kernels.vadd.argTy) = some (.agg [.ptr ⟨1, 0⟩, .poison]) :=
    Option.bind_eq_some_iff.2 ⟨bs, he, hd⟩
  exact absurd h (by decide +kernel)

/-- **`Kernel.Foot.effAt_reach` at vector_addition, at every start**: at every launch of
`vaddF`'s launch test, arguments and memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with
frame `f`, memory `M` of `Kernel.Foot.Keeps` at `(· = k)` and step count `n` whose entry block
exits to block 21 (at thread `k`'s entry valuation on `M`), each effect of block 21 (the inputs'
loads and the output's store) at its entry valuation along `[4, 21]` is at `vaddF`'s place
(`Kernel.Foot.EffAt`). The prefix `[4, 21]` of the first path, its blocks without `phi` exits
(`vadd_path2_phi`), the one exit before block 21 the entry block's. -/
theorem vaddF_effAt21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M) (n : Nat)
    (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    ∀ x ∈ ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.effs,
      Kernel.Foot.EffAt vaddF Kernels.vadd.fn_0 args (fun _ t j => j = t) Kernel.FootBuf.width
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
          ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) x := by
  have hp : (4, vaddD4, vaddS4) :: [vaddB21, Kernels.vadd.paths.head![2]!] ∈
      Kernels.vadd.paths := by decide +kernel
  rw [← Kernels.vadd_cells L]
  refine fun x hx => Kernel.Foot.EffAt.unpair (fun e he _ => by simp [vaddF_xor e he])
    (Kernel.Foot.effAt_reach vaddF_of hL (by decide +kernel) hP h hk hf hM n hp
      (List.prefix_append [vaddB21] [_]) vadd_path2_phi ?_ (by rfl) x hx)
  rintro qs y ⟨t, ht⟩
  rcases qs with _ | ⟨a, qs⟩
  · simp only [List.nil_append, List.singleton_append, List.cons.injEq] at ht
    obtain ⟨rfl, -⟩ := ht
    exact hd.trans (by decide +kernel)
  · simp at ht

end MojoProofTest.FootRun
