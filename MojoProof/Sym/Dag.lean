import MojoProof.LLVM.Import
import Batteries.Data.List.Basic

/-!
# Dag: a function's block graph without cycles, and its registers' single definitions

The first layer of the reading of a function block by block (docs/proofs/dag.md): two checks of
a function, each evaluated once and proved for every function, about its blocks and edges, and a
cut check at a label.

- The edges: `Func.succs fn u`, the labels the terminator of the block labelled `u` (the first
  such block, the one `step` and `enter` find) branches to, and `Func.Edge fn u v`, `v` among
  them (`Func.mem_succs`: the edge is a destination of a block of `fn` labelled `u`).
- The order check: `Func.forwardBy fn rk`, every destination of every block's terminator has a
  higher rank `rk` than the block's label; `Func.forward fn`, the check at the rank `Func.pos`, a
  label's position among the blocks, which a function whose blocks are listed in an order of its
  graph without cycles passes.
- What the order check proves, for every function and rank it accepts: an edge raises the rank
  (`Func.lt_of_edge`), so does every chain of edges (`Func.lt_of_transGen`), so no label reaches
  itself (`Func.not_transGen_self`), and every list of labels that follows edges
  (`List.IsChain fn.Edge`) has its ranks increasing (`Func.pairwise_of_isChain`) and no label
  twice (`Func.nodup_of_isChain`).
- The cut check: `Func.cutAt fn rk d`, every branch from a label of rank below `rk d` to one of
  rank at least `rk d` goes to `d`. What it proves: such an edge goes to `d`
  (`Func.eq_of_cutAt`), and a list of labels that follows edges from a label below `rk d` to one
  at or above it passes `d` (`Func.split_of_cutAt`).
- The single-definition check: `Func.ssa fn`, the names of the parameters and the results of the
  statements of all blocks (`Block.results`, `Func.results`) are distinct. What it proves, for
  every function it accepts: no result is a parameter (`Func.not_param_of_ssa`), a block defines
  each register at most once (`Func.nodup_results`), two blocks that define one register are one
  block (`Func.eq_of_results`), two labels whose blocks define one register are one label
  (`Func.eq_of_definesAt`), and with the order check, along every list of labels that follows
  edges at most one label's block defines a given register (`Func.definesAt_le_one`).

What is not proved here: that the blocks a thread runs follow edges, which
MojoProof/Sym/DagRun.lean proves of a run of one frame (`FrameSteps`), with that at a function the
order check accepts such a run takes each block at most once; and anything about values. This
module is the graph and its checks only.
-/

namespace MojoProof.LLVM

/-- The labels the terminator of function `fn`'s block labelled `u` branches to
(`Term.dests`, in order, with repeats), for the first block with that label (the one `step` and
`enter` find with `find?`); none when no block has the label. -/
def Func.succs (fn : Func) (u : Nat) : List Nat :=
  ((fn.blocks.find? (·.label == u)).map (·.term.dests)).getD []

/-- An edge of function `fn` from label `u` to label `v`: `v` is a destination of the terminator of
the block labelled `u` (`Func.succs`). -/
def Func.Edge (fn : Func) (u v : Nat) : Prop := v ∈ fn.succs u

/-- **The order check at a rank**: for every block `b` of function `fn` (each block of a label
two blocks share included) and every destination `d` of its terminator, `rk b.label < rk d`. -/
def Func.forwardBy (fn : Func) (rk : Nat → Nat) : Bool :=
  fn.blocks.toList.all fun b => b.term.dests.all fun d => decide (rk b.label < rk d)

/-- The position among function `fn`'s blocks of the first block labelled `l`; the number of
blocks when no block is. -/
def Func.pos (fn : Func) (l : Nat) : Nat :=
  (fn.blocks.toList.findIdx? (·.label == l)).getD fn.blocks.size

/-- **The order check**: `Func.forwardBy` at the blocks' positions (`Func.pos`), every branch
going to a block listed after its own. A function whose graph has a cycle (a loop) fails it, and
so does a function without one whose blocks are listed with a destination before its source;
a branch to a label no block has goes to position `fn.blocks.size`, after every block. -/
def Func.forward (fn : Func) : Bool := fn.forwardBy fn.pos

/-- **An edge is a block's branch**, for every function `fn` and labels `u` and `v`: an edge from
`u` to `v` (`Func.Edge`) is a destination of the terminator of a block of `fn` labelled `u`. -/
theorem Func.mem_succs {fn : Func} {u v : Nat} (h : fn.Edge u v) :
    ∃ b ∈ fn.blocks.toList, b.label = u ∧ v ∈ b.term.dests := by
  unfold Func.Edge Func.succs at h
  cases hb : fn.blocks.find? (·.label == u) with
  | none => simp [hb] at h
  | some b =>
    rw [hb] at h
    exact ⟨b, Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb),
      beq_iff_eq.1 (Array.find?_some (p := fun x : Block => x.label == u) hb), h⟩

/-- **An edge raises the rank**, for every function `fn` and rank `rk` that the order check
accepts (`Func.forwardBy fn rk`) and labels `u` and `v`: an edge from `u` to `v` has
`rk u < rk v`. -/
theorem Func.lt_of_edge {fn : Func} {rk : Nat → Nat} (h : fn.forwardBy rk = true) {u v : Nat}
    (he : fn.Edge u v) : rk u < rk v := by
  obtain ⟨b, hb, rfl, hv⟩ := Func.mem_succs he
  exact of_decide_eq_true (List.all_eq_true.1 (List.all_eq_true.1 h b hb) v hv)

/-- **A chain of edges raises the rank**, for every function `fn` and rank `rk` that the order
check accepts and labels `u` and `v`: if `v` is reached from `u` by one edge or more
(`Relation.TransGen fn.Edge`), `rk u < rk v`. -/
theorem Func.lt_of_transGen {fn : Func} {rk : Nat → Nat} (h : fn.forwardBy rk = true)
    {u v : Nat} (he : Relation.TransGen fn.Edge u v) : rk u < rk v := by
  induction he with
  | single he => exact Func.lt_of_edge h he
  | tail _ he ih => exact Nat.lt_trans ih (Func.lt_of_edge h he)

/-- **No cycle**, for every function `fn` and rank `rk` that the order check accepts: no label is
reached from itself by one edge or more. -/
theorem Func.not_transGen_self {fn : Func} {rk : Nat → Nat} (h : fn.forwardBy rk = true)
    (u : Nat) : ¬ Relation.TransGen fn.Edge u u :=
  fun he => Nat.lt_irrefl _ (Func.lt_of_transGen h he)

/-- **The ranks along a chain increase**, for every function `fn` and rank `rk` that the order
check accepts: along every list of labels each of which has an edge to the next
(`List.IsChain fn.Edge`), every label has a lower rank than every later one. -/
theorem Func.pairwise_of_isChain {fn : Func} {rk : Nat → Nat} (h : fn.forwardBy rk = true) :
    ∀ {l : List Nat}, l.IsChain fn.Edge → l.Pairwise fun u v => rk u < rk v
  | [], _ => .nil
  | [_], _ => List.pairwise_singleton _ _
  | u :: v :: l, hl => by
    obtain ⟨he, hl⟩ := List.isChain_cons_cons.1 hl
    have ih := Func.pairwise_of_isChain h hl
    refine List.pairwise_cons.2 ⟨fun w hw => ?_, ih⟩
    rcases List.mem_cons.1 hw with rfl | hw
    · exact Func.lt_of_edge h he
    · exact Nat.lt_trans (Func.lt_of_edge h he) (List.rel_of_pairwise_cons ih hw)

/-- **A chain enters each label once**, for every function `fn` and rank `rk` that the order
check accepts: every list of labels each of which has an edge to the next has no label twice. -/
theorem Func.nodup_of_isChain {fn : Func} {rk : Nat → Nat} (h : fn.forwardBy rk = true)
    {l : List Nat} (hl : l.IsChain fn.Edge) : l.Nodup :=
  (Func.pairwise_of_isChain h hl).imp fun hlt he => by subst he; exact Nat.lt_irrefl _ hlt

/-- **The cut check at a label**: every branch of function `fn` from a block whose label has a
lower rank than `d` (at rank `rk`) to a label of rank at least `rk d` goes to `d`. -/
def Func.cutAt (fn : Func) (rk : Nat → Nat) (d : Nat) : Bool :=
  fn.blocks.toList.all fun b => b.term.dests.all fun v =>
    !(decide (rk b.label < rk d) && decide (rk d ≤ rk v)) || v == d

/-- **An edge across a cut goes to its label**, for every function `fn`, rank `rk` and label `d`
at which the cut check accepts `fn` (`Func.cutAt`): an edge from `u` with `rk u < rk d` to `v`
with `rk d ≤ rk v` has `v = d`. -/
theorem Func.eq_of_cutAt {fn : Func} {rk : Nat → Nat} {d : Nat} (h : fn.cutAt rk d = true)
    {u v : Nat} (he : fn.Edge u v) (hu : rk u < rk d) (hv : rk d ≤ rk v) : v = d := by
  obtain ⟨b, hb, rfl, hm⟩ := Func.mem_succs he
  have := List.all_eq_true.1 (List.all_eq_true.1 h b hb) v hm
  simpa [hu, hv] using this

/-- **A chain across a cut passes its label**, for every function `fn`, rank `rk` and label `d`
at which the cut check accepts `fn`: every list `l` of labels each of which has an edge to the
next, whose first label `a` has `rk a < rk d`, and that has a label `v` with `rk d ≤ rk v`, is
`l₀ ++ d :: l'` with `l₀` not empty and `v` either `d` or a label of `l'`. -/
theorem Func.split_of_cutAt {fn : Func} {rk : Nat → Nat} {d : Nat} (h : fn.cutAt rk d = true) :
    ∀ {l : List Nat} {a v : Nat}, l.IsChain fn.Edge → l.head? = some a → rk a < rk d → v ∈ l →
      rk d ≤ rk v → ∃ l₀ l', l = l₀ ++ d :: l' ∧ l₀ ≠ [] ∧ (v = d ∨ v ∈ l')
  | [], _, _, _, ha, _, _, _ => by cases ha
  | [_], _, _, _, ha, hlt, hv, hle => by
    obtain rfl := Option.some.inj ha
    rw [List.mem_singleton] at hv
    subst hv
    omega
  | x :: y :: l, _, _, hl, ha, hlt, hv, hle => by
    obtain rfl := Option.some.inj ha
    obtain ⟨he, hl⟩ := List.isChain_cons_cons.1 hl
    rcases List.mem_cons.1 hv with rfl | hv
    · omega
    by_cases hy : rk d ≤ rk y
    · obtain rfl := Func.eq_of_cutAt h he hlt hy
      exact ⟨[x], l, rfl, List.cons_ne_nil _ _, List.mem_cons.1 hv⟩
    · obtain ⟨l₀, l', e, -, hv'⟩ := Func.split_of_cutAt h hl rfl (by omega) hv hle
      exact ⟨x :: l₀, l', by rw [e]; rfl, List.cons_ne_nil _ _, hv'⟩

/-- The registers block `b`'s statements define, in order: the result of each statement that has
one (`Stmt.res`). -/
def Block.results (b : Block) : List Nat := b.stmts.toList.filterMap (·.res)

/-- The registers function `fn`'s statements define, block after block (`Block.results`). -/
def Func.results (fn : Func) : List Nat := fn.blocks.toList.flatMap Block.results

/-- **The single-definition check**: the names of function `fn`'s parameters and the results of
its statements (`Func.results`) are distinct, so each register has at most one definition, a
parameter or a statement of one block. Labels are not read. -/
def Func.ssa (fn : Func) : Bool :=
  decide ((fn.params.filterMap (·.name) ++ fn.results).Nodup)

/-- **No result is a parameter**, for every function `fn` that the single-definition check
accepts: the name `r` of a parameter of `fn` is no statement's result. -/
theorem Func.not_param_of_ssa {fn : Func} (h : fn.ssa = true) {p : Param} (hp : p ∈ fn.params)
    {r : Nat} (hr : p.name = some r) : r ∉ fn.results := fun hm =>
  (List.nodup_append.1 (of_decide_eq_true h)).2.2 r (List.mem_filterMap.2 ⟨p, hp, hr⟩) r hm rfl

/-- **A block defines a register once**, for every function `fn` that the single-definition
check accepts and block `b` of it: `b`'s results are distinct. -/
theorem Func.nodup_results {fn : Func} (h : fn.ssa = true) {b : Block}
    (hb : b ∈ fn.blocks.toList) : b.results.Nodup :=
  (List.pairwise_flatMap.1 (List.nodup_append.1 (of_decide_eq_true h)).2.1).1 b hb

/-- **One block defines a register**, for every function `fn` that the single-definition check
accepts: two blocks of `fn` whose results both have register `r` are the same block. -/
theorem Func.eq_of_results {fn : Func} (h : fn.ssa = true) {b b' : Block}
    (hb : b ∈ fn.blocks.toList) (hb' : b' ∈ fn.blocks.toList) {r : Nat} (hr : r ∈ b.results)
    (hr' : r ∈ b'.results) : b = b' := by
  have hn : (fn.blocks.toList.flatMap Block.results).Nodup :=
    (List.nodup_append.1 (of_decide_eq_true h)).2.1
  revert hn hb hb'
  generalize fn.blocks.toList = bs
  intro hb hb' hn
  induction bs with
  | nil => cases hb
  | cons c bs ih =>
    rw [List.flatMap_cons, List.nodup_append] at hn
    obtain ⟨-, hn, hd⟩ := hn
    rcases List.mem_cons.1 hb with rfl | h1 <;> rcases List.mem_cons.1 hb' with rfl | h2
    · rfl
    · exact absurd rfl (hd r hr r (List.mem_flatMap.2 ⟨b', h2, hr'⟩))
    · exact absurd rfl (hd r hr' r (List.mem_flatMap.2 ⟨b, h1, hr⟩))
    · exact ih h1 h2 hn

/-- Whether the block of function `fn` labelled `u` (the first, the one `step` finds) defines
register `r`: `r` is among its results (`Block.results`); `false` when no block has the label. -/
def Func.definesAt (fn : Func) (u r : Nat) : Bool :=
  (fn.blocks.find? (·.label == u)).any fun b => decide (r ∈ b.results)

/-- **One label defines a register**, for every function `fn` that the single-definition check
accepts: two labels whose blocks both define register `r` (`Func.definesAt`) are the same label. -/
theorem Func.eq_of_definesAt {fn : Func} (h : fn.ssa = true) {u u' r : Nat}
    (hu : fn.definesAt u r = true) (hu' : fn.definesAt u' r = true) : u = u' := by
  unfold Func.definesAt at hu hu'
  cases hb : fn.blocks.find? (·.label == u) with
  | none => simp [hb] at hu
  | some b =>
    cases hb' : fn.blocks.find? (·.label == u') with
    | none => simp [hb'] at hu'
    | some b' =>
      simp only [hb, hb', Option.any_some, decide_eq_true_eq] at hu hu'
      have hbb := Func.eq_of_results h (Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb))
        (Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb')) hu hu'
      subst hbb
      exact (beq_iff_eq.1 (Array.find?_some (p := fun x : Block => x.label == u) hb)).symm.trans
        (beq_iff_eq.1 (Array.find?_some (p := fun x : Block => x.label == u') hb'))

/-- **A chain meets a register's definition once**, for every function `fn` and rank `rk` that
the order check and the single-definition check accept, every list `l` of labels each of which has
an edge to the next, and every register `r`: at most one label of `l` has a block that defines `r`
(`Func.definesAt`), counted with repeats (`Func.nodup_of_isChain`, `Func.eq_of_definesAt`). -/
theorem Func.definesAt_le_one {fn : Func} {rk : Nat → Nat} (hf : fn.forwardBy rk = true)
    (hs : fn.ssa = true) {l : List Nat} (hl : l.IsChain fn.Edge) (r : Nat) :
    (l.filter (fn.definesAt · r)).length ≤ 1 := by
  have key : ∀ L : List Nat, L.Nodup → (∀ u ∈ L, ∀ u' ∈ L, u = u') → L.length ≤ 1
    | [], _, _ => by simp
    | [_], _, _ => by simp
    | a :: b :: L, hn, he => by
      have hab : a = b := he a (by simp) b (by simp)
      subst hab
      simp at hn
  exact key _ (List.Pairwise.filter _ (Func.nodup_of_isChain hf hl)) fun u hu u' hu' =>
    Func.eq_of_definesAt hs (List.mem_filter.1 hu).2 (List.mem_filter.1 hu').2

end MojoProof.LLVM
