import MojoProof.Sym.Path

/-!
# The tree check: a list of paths that every run from the first block ends on

`Kernel.sound_of_paths` (MojoProof/Sym/Kernel.lean) asks of each thread a path of its list that
is a `RetWith` from the thread's entry valuation (its premise `H`, `∃ ps ∈ paths`), while the
entry check `coversEntryWith` checks each path of the list alone and accepts every sublist of it
(the empty list among them). The tree check is the other half: the list holds a path for every
run from the first block.

* `pathsAt d ps`: the paths of `ps` after their first block, of those whose second block has
  label `d`.
* `pathTreeN n ps` and `pathTree ps`: whether `ps` covers the tree of its blocks' exits, `n`
  levels deep (`pathTree`: as deep as the longest path): all paths of `ps` start with one block;
  at an exit `ret` the one-block path is in `ps`; at an exit `br d` the paths that go on to `d`
  cover such a tree again; at an exit `cond x d e` or `phi x d e`, the block's conditions say
  that `x` is a word of some width (`Cond.bool x`, which the block checker adds for every such
  exit; not that its width is 1), and the paths that go on to `d` and those that go on to `e`
  cover trees again. The kernel evaluates it. It checks coverage, not that `ps` is exactly the
  tree: a path that goes on past a block that returns, or stops at a block that branches, is
  not refused (for a block `R` that returns, `[[R], [R, R]]` passes), and is never the path
  `pathTree_sound` gives, which is a walk whose last block returns.
* `PathGuard contract V p`: the conditions of each block of `p` hold at its entry valuation, for
  every block that a run from `V` reaches along `p` (the block's exit going to the next block's
  label, `Exit.dest`): `WalkWith` with each exit's destination a hypothesis, not a fact.
* `pathTreeN_sound`, `pathTree_sound`: for every flag, list of paths that the tree check accepts
  and valuation at which every path of the list is guarded, some path of the list is a
  `WalkWith` from the valuation whose last block returns.
* `RetWith.of_tree`: with the effects of each such path's last block succeeding with a memory of
  `Q`, some path of the list is a `RetWith` to `Q`: the shape of `Kernel.sound_of_paths`'s `H`
  for one thread.
* `WalkWith.next_eq` and `PathGuard.of_walk_ne`: two walks from one valuation leave the first
  block for one label, and a walk gives `PathGuard` of every path that parts from it there.
* `PathGuard.of_walk`: `PathGuard` of a path from its blocks' conditions, each at its entry
  valuation after a walk to the block before it that exits to it.

No block of a path that the check accepts needs to be entered once only: the list is finite, so
a run that follows it ends at a `ret`, and the tree of a loop's exits has no finite list (the
deepest copy of the loop's head has no path on to the head again). Nothing here is trusted: the
check is evaluated by the kernel, and the theorems hold of every list it accepts.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- The paths of `ps` after their first block, of those whose second block has label `d`, in
order; a path of fewer than two blocks, or whose second block has another label, gives none. -/
def pathsAt (d : Nat) (ps : List (List (Nat × List Cond × Summary))) :
    List (List (Nat × List Cond × Summary)) :=
  ps.filterMap fun p => match p with
    | _ :: (l, ds, S) :: q => if l = d then some ((l, ds, S) :: q) else none
    | _ => none

/-- **The tree check, `n` levels deep**: for every depth `n` and list `ps` of paths, whether
`ps` is not empty, every path of `ps` starts with the first path's first block `(l, ds, S)`,
and, by its exit `S.exit`: at `ret`, the path `[(l, ds, S)]` is in `ps`; at `br d`,
`pathsAt d ps` passes the check `n - 1` levels deep; at `cond x d e` or `phi x d e`, the
condition `Cond.bool x` (a word of some width) is one of `ds`, and `pathsAt d ps` and
`pathsAt e ps` pass the check `n - 1` levels deep. At depth 0 it refuses every list. Other
paths of `ps` are not checked: at `ret` the paths of more than one block, and at the other
exits the one-block path and the paths whose second block is neither destination, pass. -/
def pathTreeN : Nat → List (List (Nat × List Cond × Summary)) → Bool
  | 0, _ => false
  | _ + 1, [] => false
  | _ + 1, [] :: _ => false
  | n + 1, ps@(((l, ds, S) :: _) :: _) =>
    ps.all (fun p => decide (p.head? = some (l, ds, S))) &&
      match S.exit with
      | .ret => ps.any fun p => decide (p = [(l, ds, S)])
      | .br d => pathTreeN n (pathsAt d ps)
      | .cond x d e => ds.any (fun c => decide (c = .bool x)) &&
          pathTreeN n (pathsAt d ps) && pathTreeN n (pathsAt e ps)
      | .phi x d e => ds.any (fun c => decide (c = .bool x)) &&
          pathTreeN n (pathsAt d ps) && pathTreeN n (pathsAt e ps)

/-- **The tree check**: for every list `ps` of paths, `pathTreeN` at the length of its longest
path: whether `ps` covers the tree of its blocks' exits from its first block (every branch of
the exits reaches a block that returns along a path of `ps`), not whether every path of `ps` is
a path of that tree (for a block `R` that returns, `[[R], [R, R]]` passes). The kernel
evaluates it. -/
def pathTree (ps : List (List (Nat × List Cond × Summary))) : Bool :=
  pathTreeN (ps.foldr (fun p n => max p.length n) 0) ps

/-- **The conditions of a path, at the blocks a run reaches along it**, with or without `fmul
contract`, from valuation `V` at its first block's entry: the conditions of the first block hold
at `V`, and, when its exit goes to the next block's label (`Exit.dest`), the rest of the path
meets `PathGuard` from the next block's entry valuation (`Valuation.intoWith contract`).
`WalkWith contract` gives it (`WalkWith.guard`). -/
def PathGuard (contract : Bool) (V : Valuation) : List (Nat × List Cond × Summary) → Prop
  | [] => True
  | [(_, ds, S)] => ∀ d ∈ ds, d.Holds V (vals V S.nodes)
  | (l, ds, S) :: (l', ds', S') :: ps => (∀ d ∈ ds, d.Holds V (vals V S.nodes)) ∧
      (S.exit.dest V (vals V S.nodes) = some l' →
        PathGuard contract (V.intoWith contract l S) ((l', ds', S') :: ps))

/-- Whether `PathGuard contract` holds, decided by evaluating it (the kernel reduces it on a
concrete valuation). -/
instance PathGuard.dec (contract : Bool) (V : Valuation) :
    (p : List (Nat × List Cond × Summary)) → Decidable (PathGuard contract V p)
  | [] => isTrue trivial
  | [(_, ds, S)] => inferInstanceAs (Decidable (∀ d ∈ ds, d.Holds V (vals V S.nodes)))
  | (l, ds, S) :: (l', ds', S') :: ps =>
    have := PathGuard.dec contract (V.intoWith contract l S) ((l', ds', S') :: ps)
    inferInstanceAs (Decidable ((∀ d ∈ ds, d.Holds V (vals V S.nodes)) ∧
      (S.exit.dest V (vals V S.nodes) = some l' →
        PathGuard contract (V.intoWith contract l S) ((l', ds', S') :: ps))))

/-- For every flag, valuation and path, a path that is a `WalkWith contract` from `V` meets
`PathGuard contract` from `V`. -/
theorem WalkWith.guard {contract : Bool} :
    ∀ {V : Valuation} {p : List (Nat × List Cond × Summary)}, WalkWith contract V p →
      PathGuard contract V p
  | _, [], _ => trivial
  | _, [(_, _, _)], h => h
  | _, (_, _, _) :: (_, _, _) :: _, ⟨hd, _, hw⟩ => ⟨hd, fun _ => WalkWith.guard hw⟩

/-- The conditions of the first block of a path that meets `PathGuard contract` from `V` hold
at `V`, for every flag, valuation, block and rest of the path. -/
theorem PathGuard.head {contract : Bool} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {q : List (Nat × List Cond × Summary)}
    (h : PathGuard contract V ((l, ds, S) :: q)) : ∀ d ∈ ds, d.Holds V (vals V S.nodes) := by
  cases q with
  | nil => exact h
  | cons b q => obtain ⟨_, _, _⟩ := b; exact h.1

/-- **The guard of a path, block by block**, for every flag, valuation `V`, first block
`(l, ds, S)` and rest `ps` of a path: if the first block's conditions hold at `V`, and, for each
block `ps[i]`, its conditions hold at its entry valuation (`Valuation.lastWith contract` along
`ps.take (i + 1)`) whenever the path up to the block before it is a `WalkWith contract` from `V`
whose last block exits to `ps[i]`'s label, the path meets `PathGuard contract` from `V`. By
induction on `ps`: each block's conditions are asked for only at a run that reaches it along the
path, with the earlier blocks' conditions holding. -/
theorem PathGuard.of_walk {contract : Bool} :
    ∀ {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
      {ps : List (Nat × List Cond × Summary)}, (∀ d ∈ ds, d.Holds V (vals V S.nodes)) →
      (∀ i (hi : i < ps.length), WalkWith contract V ((l, ds, S) :: ps.take i) →
        (V.lastWith contract l S (ps.take i)).2.2.exit.dest
            (V.lastWith contract l S (ps.take i)).1 (vals (V.lastWith contract l S (ps.take i)).1
              (V.lastWith contract l S (ps.take i)).2.2.nodes) = some ps[i].1 →
          ∀ d ∈ ps[i].2.1, d.Holds (V.lastWith contract l S (ps.take (i + 1))).1
            (vals (V.lastWith contract l S (ps.take (i + 1))).1 ps[i].2.2.nodes)) →
      PathGuard contract V ((l, ds, S) :: ps)
  | _, _, _, _, [], h0, _ => h0
  | _, _, _, _, (_, _, _) :: _, h0, hs => ⟨h0, fun hd =>
      PathGuard.of_walk (hs 0 (Nat.zero_lt_succ _) h0 hd) fun i hi hw hd' =>
        hs (i + 1) (Nat.succ_lt_succ hi) ⟨h0, hd, hw⟩ hd'⟩

/-- A path `q` of `pathsAt d ps` is a path of `ps` after its first block, for every label,
list and path, and its first block has label `d`. -/
theorem mem_pathsAt {d : Nat} {ps : List (List (Nat × List Cond × Summary))}
    {q : List (Nat × List Cond × Summary)} (h : q ∈ pathsAt d ps) :
    ∃ b ds S q', b :: q ∈ ps ∧ q = (d, ds, S) :: q' := by
  obtain ⟨p, hp, hq⟩ := List.mem_filterMap.1 h
  match p, hp, hq with
  | b :: (l, ds, S) :: q', hp, hq =>
    simp only at hq
    split at hq
    · cases hq
      rename_i hl
      exact ⟨b, ds, S, q', hp, by rw [hl]⟩
    · cases hq

/-- **One level of the tree check**: for every flag, depth, list `ps` of paths that all start
with block `(l, ds, S)`, valuation `V` at which every path of `ps` meets `PathGuard` and label
`d` that the block's exit goes to from `V`, if `pathsAt d ps` meets the conclusion of
`pathTreeN_sound` from the next block's entry valuation, `ps` meets it from `V`. -/
theorem pathTree_step {contract : Bool} {ps : List (List (Nat × List Cond × Summary))}
    {l : Nat} {ds : List Cond} {S : Summary}
    (hh : ∀ p ∈ ps, p.head? = some (l, ds, S)) {V : Valuation}
    (hG : ∀ p ∈ ps, PathGuard contract V p) {d : Nat}
    (hd : S.exit.dest V (vals V S.nodes) = some d)
    (ih : (∀ p ∈ pathsAt d ps, PathGuard contract (V.intoWith contract l S) p) →
      ∃ l' ds' S' q, (l', ds', S') :: q ∈ pathsAt d ps ∧
        WalkWith contract (V.intoWith contract l S) ((l', ds', S') :: q) ∧
        ((V.intoWith contract l S).lastWith contract l' S' q).2.2.exit = .ret) :
    ∃ l' ds' S' q, (l', ds', S') :: q ∈ ps ∧ WalkWith contract V ((l', ds', S') :: q) ∧
      (V.lastWith contract l' S' q).2.2.exit = .ret := by
  have hG' : ∀ p ∈ pathsAt d ps, PathGuard contract (V.intoWith contract l S) p := by
    intro p hp
    obtain ⟨b, ds₁, S₁, q', hb, rfl⟩ := mem_pathsAt hp
    have hb' := hh _ hb
    simp only [List.head?_cons, Option.some.injEq] at hb'
    subst hb'
    exact (hG _ hb).2 hd
  obtain ⟨l', ds', S', q, hq, hw, hr⟩ := ih hG'
  obtain ⟨b, ds₁, S₁, q', hb, he⟩ := mem_pathsAt hq
  have hb' := hh _ hb
  simp only [List.head?_cons, Option.some.injEq] at hb'
  subst hb'
  obtain ⟨rfl, rfl, rfl, rfl⟩ : l' = d ∧ ds' = ds₁ ∧ S' = S₁ ∧ q = q' := by
    simp only [List.cons.injEq, Prod.mk.injEq] at he
    exact ⟨he.1.1, he.1.2.1, he.1.2.2, he.2⟩
  exact ⟨l, ds, S, (l', ds', S') :: q, hb, ⟨(hG _ hb).head, hd, hw⟩, hr⟩

/-- **The tree check is sound**: for every flag, depth `n` and list `ps` of paths that
`pathTreeN n` accepts, and every valuation `V` at which every path of `ps` meets `PathGuard
contract`, some path of `ps` is a `WalkWith contract` from `V` whose last block returns: a run
from `V` that follows the blocks' exits ends, at a `ret`, on a path of the list. By induction on
`n`: the first block's conditions hold at `V` (the guard of any path of `ps`), so the branch's
condition is a word (`Cond.bool x` is one of them) and its exit goes to one label `d` from `V`,
at which `pathsAt d ps` passes the check one level less deep (`pathTree_step`). -/
theorem pathTreeN_sound {contract : Bool} :
    ∀ (n : Nat) {ps : List (List (Nat × List Cond × Summary))}, pathTreeN n ps = true →
      ∀ {V : Valuation}, (∀ p ∈ ps, PathGuard contract V p) →
      ∃ l ds S q, (l, ds, S) :: q ∈ ps ∧ WalkWith contract V ((l, ds, S) :: q) ∧
        (V.lastWith contract l S q).2.2.exit = .ret
  | 0, _, h, _, _ => by cases h
  | _ + 1, [], h, _, _ => by cases h
  | _ + 1, [] :: _, h, _, _ => by cases h
  | n + 1, ((l, ds, S) :: r) :: rest, h, V, hG => by
    simp only [pathTreeN, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
    obtain ⟨hh, h⟩ := h
    have hmem : ((l, ds, S) :: r) ∈ ((l, ds, S) :: r) :: rest := List.mem_cons_self
    have hds := (hG _ hmem).head
    have hbit {x : SVal} (hx : (ds.any fun c => decide (c = .bool x)) = true) :
        ∃ w b, x.eval V (vals V S.nodes) = .ok (.bits w b) := by
      obtain ⟨c, hc, he⟩ := List.any_eq_true.1 hx
      rw [decide_eq_true_eq] at he
      subst he
      exact hds _ hc
    revert h
    cases hx : S.exit with
    | ret =>
      intro h
      obtain ⟨p, hp, he⟩ := List.any_eq_true.1 h
      rw [decide_eq_true_eq] at he
      subst he
      exact ⟨l, ds, S, [], hp, hds, hx⟩
    | br d =>
      intro h
      exact pathTree_step hh hG (d := d) (by rw [hx]; rfl) (pathTreeN_sound n h)
    | cond x d e =>
      intro h
      simp only [Bool.and_eq_true] at h
      obtain ⟨⟨hb, hd⟩, he⟩ := h
      obtain ⟨w, b, hev⟩ := hbit hb
      have hdest : S.exit.dest V (vals V S.nodes) = some (if b.getLsbD 0 then d else e) := by
        rw [hx]; simp only [Exit.dest, Exit.target, hev]
      refine pathTree_step hh hG hdest (pathTreeN_sound n ?_)
      split
      · exact hd
      · exact he
    | phi x d e =>
      intro h
      simp only [Bool.and_eq_true] at h
      obtain ⟨⟨hb, hd⟩, he⟩ := h
      obtain ⟨w, b, hev⟩ := hbit hb
      have hdest : S.exit.dest V (vals V S.nodes) = some (if b.getLsbD 0 then d else e) := by
        rw [hx]; simp only [Exit.dest, hev]
      refine pathTree_step hh hG hdest (pathTreeN_sound n ?_)
      split
      · exact hd
      · exact he

/-- **`pathTree` is sound**: for every flag, list `ps` of paths that `pathTree` accepts and
valuation `V` at which every path of `ps` meets `PathGuard contract`, some path of `ps` is a
`WalkWith contract` from `V` whose last block returns (`pathTreeN_sound` at the depth
`pathTree` takes). -/
theorem pathTree_sound {contract : Bool} {ps : List (List (Nat × List Cond × Summary))}
    (h : pathTree ps = true) {V : Valuation} (hG : ∀ p ∈ ps, PathGuard contract V p) :
    ∃ l ds S q, (l, ds, S) :: q ∈ ps ∧ WalkWith contract V ((l, ds, S) :: q) ∧
      (V.lastWith contract l S q).2.2.exit = .ret :=
  pathTreeN_sound _ h hG

/-- **A path of a tree to `ret`**, for every flag, list `ps` of paths that `pathTree` accepts,
valuation `V` at which every path of `ps` meets `PathGuard contract`, and predicate `Q` on
memories such that the effects of the last block of each path of `ps` that is a `WalkWith
contract` from `V` and returns succeed with a memory of `Q`: some path of `ps` is a `RetWith
contract` from `V` to `Q`, the shape of a thread's part of `Kernel.sound_of_paths`'s premise
`H` (`pathTree_sound`). -/
theorem RetWith.of_tree {contract : Bool} {ps : List (List (Nat × List Cond × Summary))}
    (h : pathTree ps = true) {V : Valuation} {Q : Mem → Prop}
    (hG : ∀ p ∈ ps, PathGuard contract V p)
    (hE : ∀ l ds S q, (l, ds, S) :: q ∈ ps → WalkWith contract V ((l, ds, S) :: q) →
      (V.lastWith contract l S q).2.2.exit = .ret →
      ∃ me, SEff.run (V.lastWith contract l S q).1
        (vals (V.lastWith contract l S q).1 (V.lastWith contract l S q).2.2.nodes)
        (V.lastWith contract l S q).2.2.effs = .ok me ∧ Q me) :
    ∃ p ∈ ps, RetWith contract V Q p := by
  obtain ⟨l, ds, S, q, hp, hw, hr⟩ := pathTree_sound h hG
  exact ⟨_, hp, hw, hr, hE l ds S q hp hw hr⟩

/-- **Two walks from one valuation leave the first block alike**, for every flag, valuation and
two paths with the same first block: when both are a `WalkWith contract` from `V`, their second
blocks have one label (the first block's exit goes to one label, `Exit.dest`). -/
theorem WalkWith.next_eq {contract : Bool} {V : Valuation} {l l' l'' : Nat}
    {ds ds₁ ds' ds'' : List Cond} {S S' S'' : Summary} {ps qs : List (Nat × List Cond × Summary)}
    (h : WalkWith contract V ((l, ds, S) :: (l', ds', S') :: ps))
    (h' : WalkWith contract V ((l, ds₁, S) :: (l'', ds'', S'') :: qs)) : l' = l'' :=
  Option.some.inj (h.2.1.symm.trans h'.2.1)

/-- **The guard of a path not taken, from the walk of the one taken**, for every flag and
valuation: when a path from block `l` on to `l'` is a `WalkWith contract` from `V`, every path
from `l` (with its conditions) on to a label `l'' ≠ l'` meets `PathGuard contract` from `V`: the
first block's conditions hold (the walk's), and its exit goes to `l'`, so the rest is not
reached. -/
theorem PathGuard.of_walk_ne {contract : Bool} {V : Valuation} {l l' l'' : Nat}
    {ds ds' ds'' : List Cond} {S S' S'' : Summary} {ps qs : List (Nat × List Cond × Summary)}
    (hne : l' ≠ l'') (h : WalkWith contract V ((l, ds, S) :: (l', ds', S') :: ps)) :
    PathGuard contract V ((l, ds, S) :: (l'', ds'', S'') :: qs) :=
  ⟨h.1, fun hd => absurd (Option.some.inj (h.2.1.symm.trans hd)) hne⟩

end MojoProof.Sym
