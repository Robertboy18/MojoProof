import Batteries.Data.List.Perm
import MojoProof.Sym.DagRun
import MojoProof.Kernels.FootSafe
import MojoProof.Kernels.FootGuard

/-!
# DagChain: a function's edge chains from its entry block to a `ret`, and the tree check

The first theorems of the third layer of the reading of a function block by block
(docs/proofs/dag.md), for every function.

- The chains: `Func.Chain fn u c`, the list of labels `c` follows edges (`Func.Edge`) from `u` to
  a label whose block ends in a `ret` (`Func.retAt`), and `Func.chains fn`, the list of the
  chains from the entry block's label, a definition evaluated at vector_addition's kernel (two
  chains, MojoProofTest/DagChain.lean's `vadd_safe_of_chains`) and never at vadd_b1024.ll's, which
  has 2^24. What is proved of them: a chain is a list that starts at its label, follows edges and
  ends at a `ret` (`Func.Chain.isChain`), and every such list is a chain
  (`Func.Chain.of_isChain`); every chain from the entry block's label is in `Func.chains`
  (`Func.mem_chains`, under the order check, which bounds a chain's length by the number of
  blocks: `Func.Chain.length_le`) and every member of it is one (`Func.chain_of_mem_chains`). A
  run of one frame from the entry block to a `ret` is one of them (`FrameSteps.chain`,
  `FrameSteps.mem_chains`).
- The block checker gives chains: at a function the order check accepts whose every block the
  block checker accepts (`coversAt` with the exit of `SState.exitAt`), every label with a block
  starts a chain (`Func.chain_of_covers`), and each block's exit goes along edges to labels that
  start chains, a `br i1`'s condition among the block's conditions (`Func.exitsTo_of_covers`,
  `Func.ExitsTo`).
- **The tree theorem**: the chains with their blocks' conditions and summaries pass the tree
  check one level at a time (`Func.pathTreeN_chains`): at a label that starts a chain, the
  chains from it hold both sides of its exit, so `pathTree` accepts the entry's chains
  (`Func.pathTree_chains`) and, at a function the order check and the block checker accept,
  `Kernel.treeOk` does (`Kernel.treeOk_chains`), through its disjunct with the constant `true`
  a word (`Kernel.withTrue`): a `br` into a block that starts with a `phi` exits as
  `Exit.phi (.int 1 1) d d`, whose `Cond.bool` is no obligation. `Kernel.treeOk_summaries` is
  that theorem at the block checker's own summaries (`Func.covers_summaries`), from one check
  that it summarizes each block.
- **The guards along the chains** (`Kernel.Foot.step_of_edges`' `hG`): at a function that calls
  no function with blocks (`Func.callsNoBody`), steps from a thread of one frame are a run of one
  frame (`Steps.frameSteps`, by `step_one`); at a function whose every block the block checker
  accepts from its `phiCount` and whose exits enter after their destinations' `phi`s
  (`Func.entersAfter`), every list of labels along edges from a run's block entry meets
  `PathGuard` when each label's conditions hold at every run's block entry
  (`PathGuard.of_steps`), so every chain does from a thread at the first block's label and its
  `phiCount` (`Func.guard_chains`). The order check is not used.
- **The other checks of `Kernel.Foot.step_of_edges` at the chains**: the entry check
  (`Func.coversEntry_chains`, the first block without `phi`), `noAlloca`
  (`Func.noAlloca_chains`) and the edges' test (`Func.edgesOk_chains`, from each edge's,
  `Func.edgesOkBy`).
- **The kernel's safety from its chains' footprint** (`Kernel.safe_of_chains`):
  `Kernel.safe_of_edges_ro` at the chains, from those checks of each block and edge and the
  footprint `Kernel.footOf` gives of the chains read on their edges, whose guards then hold
  (`Kernel.Foot.guard_of_foot`), with no premise on runs.
- **Where `Kernel.footOf` gives no footprint** (`Kernel.footOf_none_of_cond`): at paths one of
  which starts with a branch whose condition `Kernel.condDef` refuses with every parameter a
  scalar, since a condition read at some parameters is read at more (`Kernel.wordWith_mono`,
  `Kernel.condAtom_mono`, `Kernel.condDef_mono`); one block's check, whichever other paths. The
  conclusion is of `Kernel.footOf`, which tries its own maps (`Kernel.footMaps`), and the refusal
  is the reader's: a condition `Kernel.condDef` refuses may be defined at a run.

What is not proved here: that footprint from the blocks' summaries, without reading each chain
(docs/proofs/dag.md "Layer 3").
-/

namespace MojoProof.LLVM

/-- Whether the block of function `fn` labelled `u` (the first such block, the one `step` and
`enter` find) ends in a `ret`; false when no block has the label. -/
def Func.retAt (fn : Func) (u : Nat) : Bool :=
  (fn.blocks.find? (·.label == u)).any fun b => b.term matches .ret _

/-- A block found at its label that ends in a `ret` makes `Func.retAt` hold. -/
theorem Func.retAt_of {fn : Func} {u : Nat} {b : Block} {v : Option TValue}
    (hb : fn.blocks.find? (·.label == u) = some b) (hv : b.term = .ret v) : fn.retAt u = true := by
  simp [Func.retAt, hb, hv]

/-- A destination of the terminator of the block found at a label is an edge from it. -/
theorem Func.edge_of {fn : Func} {u d : Nat} {b : Block}
    (hb : fn.blocks.find? (·.label == u) = some b) (hd : d ∈ b.term.dests) : fn.Edge u d := by
  unfold Func.Edge Func.succs
  rw [hb]
  exact hd

private theorem isSome_of_retAt {fn : Func} {u : Nat} (h : fn.retAt u = true) :
    (fn.blocks.find? (·.label == u)).isSome := by
  revert h
  unfold Func.retAt
  cases fn.blocks.find? (·.label == u) <;> simp

private theorem isSome_of_edge {fn : Func} {u v : Nat} (h : fn.Edge u v) :
    (fn.blocks.find? (·.label == u)).isSome := by
  revert h
  unfold Func.Edge Func.succs
  cases fn.blocks.find? (·.label == u) <;> simp

/-- A label that has a block has its position (`Func.pos`) below the number of blocks. -/
theorem Func.pos_lt {fn : Func} {u : Nat} (h : (fn.blocks.find? (·.label == u)).isSome) :
    fn.pos u < fn.blocks.size := by
  have hs : (fn.blocks.toList.findIdx? (·.label == u)).isSome := by
    rw [List.findIdx?_isSome, List.any_eq_true]
    obtain ⟨b, hb, hp⟩ := Array.find?_isSome.1 h
    exact ⟨b, Array.mem_toList_iff.2 hb, hp⟩
  obtain ⟨i, hi⟩ := Option.isSome_iff_exists.1 hs
  unfold Func.pos
  rw [hi, Option.getD_some]
  exact (List.findIdx?_eq_some_iff_getElem.1 hi).1

/-- **A chain of function `fn` from label `u`**: the labels `c` from `u`, each with an edge to
the next (`Func.Edge`), the last one's block ending in a `ret` (`Func.retAt`). -/
inductive Func.Chain (fn : Func) : Nat → List Nat → Prop
  /-- The chain of one label, whose block ends in a `ret`. -/
  | ret {u : Nat} : fn.retAt u = true → fn.Chain u [u]
  /-- An edge from `u` to `v`, then a chain from `v`. -/
  | edge {u v : Nat} {c : List Nat} : fn.Edge u v → fn.Chain v c → fn.Chain u (u :: c)

/-- A chain from `u` starts with `u`. -/
theorem Func.Chain.eq_cons {fn : Func} {u : Nat} {c : List Nat} (h : fn.Chain u c) :
    ∃ c', c = u :: c' := by
  cases h <;> exact ⟨_, rfl⟩

/-- **A chain is a path of the function's edges to a `ret`**, for every function `fn`: a chain
from `u` starts with `u`, each of its labels has an edge to the next (`List.IsChain fn.Edge`), and
its last label's block ends in a `ret`. -/
theorem Func.Chain.isChain {fn : Func} {u : Nat} {c : List Nat} (h : fn.Chain u c) :
    c.head? = some u ∧ c.IsChain fn.Edge ∧ ∃ v, c.getLast? = some v ∧ fn.retAt v = true := by
  induction h with
  | ret hr => exact ⟨rfl, .singleton _, _, rfl, hr⟩
  | edge he hc ih =>
    obtain ⟨c', rfl⟩ := hc.eq_cons
    obtain ⟨-, h2, w, h3, h4⟩ := ih
    refine ⟨rfl, List.isChain_cons_cons.2 ⟨he, h2⟩, w, ?_, h4⟩
    rw [List.getLast?_cons_cons]
    exact h3

/-- **Every path of the function's edges to a `ret` is a chain**, for every function `fn`: a list
of labels that starts with `u`, has an edge from each label to the next and whose last label's
block ends in a `ret` is a chain from `u`. -/
theorem Func.Chain.of_isChain {fn : Func} : ∀ {u : Nat} {c : List Nat}, c.head? = some u →
    c.IsChain fn.Edge → (∃ v, c.getLast? = some v ∧ fn.retAt v = true) → fn.Chain u c
  | _, [], h, _, _ => by cases h
  | _, [a], h, _, ⟨v, hv, hr⟩ => by
    obtain rfl := Option.some.inj h
    obtain rfl := Option.some.inj hv
    exact .ret hr
  | _, a :: b :: l, h, hc, ⟨v, hv, hr⟩ => by
    obtain rfl := Option.some.inj h
    obtain ⟨he, hc⟩ := List.isChain_cons_cons.1 hc
    rw [List.getLast?_cons_cons] at hv
    exact .edge he (Func.Chain.of_isChain rfl hc ⟨v, hv, hr⟩)

/-- Each label of a chain has a block. -/
theorem Func.Chain.labels {fn : Func} {u : Nat} {c : List Nat} (h : fn.Chain u c) :
    ∀ v ∈ c, (fn.blocks.find? (·.label == v)).isSome := by
  induction h with
  | ret hr =>
    intro v hv
    obtain rfl := List.mem_singleton.1 hv
    exact isSome_of_retAt hr
  | edge he _ ih =>
    intro v hv
    rcases List.mem_cons.1 hv with rfl | hv
    · exact isSome_of_edge he
    · exact ih v hv

/-- **A chain is no longer than the function's blocks**, at every function `fn` the order check
accepts: its labels are distinct (`Func.nodup_of_isChain`) and each has a block. -/
theorem Func.Chain.length_le {fn : Func} {u : Nat} {c : List Nat} (hf : fn.forward = true)
    (h : fn.Chain u c) : c.length ≤ fn.blocks.size := by
  have hn := Func.nodup_of_isChain (rk := fn.pos) hf h.isChain.2.1
  have hs : c ⊆ fn.blocks.toList.map (·.label) := fun v hv => by
    obtain ⟨b, hb⟩ := Option.isSome_iff_exists.1 (h.labels v hv)
    exact List.mem_map.2 ⟨b, Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb),
      beq_iff_eq.1 (Array.find?_some (p := fun x : Block => x.label == v) hb)⟩
  simpa using (List.subperm_of_subset hn hs).length_le

/-- The chains of function `fn` from label `u` of at most `n` labels: `[u]` when `u`'s block ends
in a `ret`, then for each edge from `u` to `d`, in order, `u` before each chain from `d` of at
most `n - 1` labels. A destination repeated in `Func.succs` (a `br i1` with one label twice)
repeats its chains, so `k` such branches along a chain list it `2 ^ k` times; the theorems read
membership alone. -/
def Func.chainsN (fn : Func) : Nat → Nat → List (List Nat)
  | 0, _ => []
  | n + 1, u => (if fn.retAt u then [[u]] else []) ++
      (fn.succs u).flatMap fun d => (fn.chainsN n d).map (u :: ·)

/-- **The chains of function `fn`**: its chains from its first block's label of at most as many
labels as it has blocks (`Func.chainsN`), each chain at a function the order check accepts
(`Func.mem_chains`); none when it has no block. A finite list, evaluated at vector_addition's
kernel (MojoProofTest/DagChain.lean's `vadd_safe_of_chains`, two chains) and never at
vadd_b1024.ll's 1024-thread-block kernel, which has 2^24 chains. -/
def Func.chains (fn : Func) : List (List Nat) :=
  (fn.blocks[0]?.map fun b => fn.chainsN fn.blocks.size b.label).getD []

/-- A member of `Func.chainsN fn n u` is a chain from `u` of at most `n` labels. -/
theorem Func.chain_of_mem_chainsN {fn : Func} :
    ∀ {n u : Nat} {c : List Nat}, c ∈ fn.chainsN n u → fn.Chain u c ∧ c.length ≤ n
  | 0, _, _, h => by cases h
  | n + 1, u, c, h => by
    unfold Func.chainsN at h
    rcases List.mem_append.1 h with h | h
    · split at h
      · obtain rfl := List.mem_singleton.1 h
        exact ⟨.ret ‹_›, by simp⟩
      · cases h
    · obtain ⟨d, hd, h⟩ := List.mem_flatMap.1 h
      obtain ⟨a, ha, rfl⟩ := List.mem_map.1 h
      obtain ⟨hc, hl⟩ := Func.chain_of_mem_chainsN ha
      exact ⟨.edge hd hc, by simpa using hl⟩

/-- A chain from `u` of at most `n` labels is a member of `Func.chainsN fn n u`. -/
theorem Func.mem_chainsN {fn : Func} {u : Nat} {c : List Nat} (h : fn.Chain u c) :
    ∀ {n : Nat}, c.length ≤ n → c ∈ fn.chainsN n u := by
  induction h with
  | ret hr =>
    intro n hn
    obtain ⟨n, rfl⟩ : ∃ n', n = n' + 1 := ⟨n - 1, by simp at hn; omega⟩
    simp [Func.chainsN, hr]
  | @edge u v c he _ ih =>
    intro n hn
    obtain ⟨n, rfl⟩ : ∃ n', n = n' + 1 := ⟨n - 1, by simp at hn; omega⟩
    unfold Func.chainsN
    exact List.mem_append_right _ (List.mem_flatMap.2 ⟨v, he,
      List.mem_map.2 ⟨c, ih (by simpa using hn), rfl⟩⟩)

/-- **Every chain is a path from the entry block**, for every function `fn`: a member of
`Func.chains fn` is a chain from the label of `fn`'s first block. -/
theorem Func.chain_of_mem_chains {fn : Func} {c : List Nat} (h : c ∈ fn.chains) :
    ∃ b, fn.blocks[0]? = some b ∧ fn.Chain b.label c := by
  unfold Func.chains at h
  cases hb : fn.blocks[0]? with
  | none => simp [hb] at h
  | some b =>
    rw [hb, Option.map_some, Option.getD_some] at h
    exact ⟨b, rfl, (Func.chain_of_mem_chainsN h).1⟩

/-- **Every path from the entry block to a `ret` is a chain**, at every function `fn` the order
check accepts: a chain from the label of `fn`'s first block (by `Func.Chain.of_isChain`, every
list of labels from it along edges to a `ret`) is a member of `Func.chains fn`. -/
theorem Func.mem_chains {fn : Func} {b : Block} {c : List Nat} (hf : fn.forward = true)
    (hb : fn.blocks[0]? = some b) (hc : fn.Chain b.label c) : c ∈ fn.chains := by
  unfold Func.chains
  rw [hb, Option.map_some, Option.getD_some]
  exact Func.mem_chainsN hc (hc.length_le hf)

/-- Whether no statement of function `fn` calls a function of module `M` with blocks
(`Stmt.callsNoBody` at each statement of each block), so that a step of a thread of one frame of
`fn` never pushes a frame. -/
def Func.callsNoBody (M : Module) (fn : Func) : Bool :=
  fn.blocks.all fun b => b.stmts.all (·.callsNoBody M)

/-- **Each block's labels before it, by one pass over the blocks in order**, for function `fn`:
the first block's entry is `[]`; each later block `b` into which a block with an entry so far has
an edge gets one, of the entries of those blocks (the first one's first), each followed by the
block's label, the labels of the first that are in every other, in its order; a block with no such
predecessor gets no entry (`List.lookup` gives `none`). A predecessor without an entry is dropped:
one that no path of edges from the first block reaches (at `entry → a → j` with `dead → j`, `j`'s
entry is `[entry, a]`) and one after `b` in the blocks' order. At a function the order check
accepts (`Func.forward`), whose blocks come after their predecessors, a block is meant to get an
entry when a path of edges from the first block reaches it, and the entry to be the labels every
such path passes before it (its dominators); neither is proved. The `dom` of
`Kernel.footBlocks`. -/
def Func.doms (fn : Func) : List (Nat × List Nat) :=
  match fn.blocks.toList with
  | [] => []
  | e :: bs => bs.foldl (fun acc b =>
      match (fn.blocks.toList.filter fun a => a.term.dests.contains b.label).filterMap fun a =>
          (acc.lookup a.label).map (· ++ [a.label]) with
      | [] => acc
      | d :: rest => acc ++ [(b.label, rest.foldl (fun x y => x.filter (· ∈ y)) d)])
    [(e.label, [])]

end MojoProof.LLVM

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A run of one frame from a block to a `ret` is a chain**, for every context and run
`FrameSteps c t m w t' m'` of one frame from a thread `t` whose frames are `f :: rest` to a
thread at a `ret` (`AtRet`): `w` is a chain of `f`'s function from `f`'s label (`steps_trace`,
`FrameSteps.isChain`). -/
theorem FrameSteps.chain {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    (h : FrameSteps c t m w t' m') {f : Frame} {rest : List Frame} (hf : t.frames = f :: rest)
    (hr : AtRet t') : f.fn.Chain f.label w := by
  obtain ⟨f', h', hfn, hw, hl, -⟩ := steps_trace h hf
  obtain ⟨g, rest', b, rv, hg, hb, -, hrv⟩ := hr
  rw [h'] at hg
  obtain ⟨rfl, -⟩ := List.cons.inj hg
  refine Func.Chain.of_isChain hw (h.isChain hf) ⟨_, hl, ?_⟩
  rw [← hfn]
  exact Func.retAt_of hb hrv

/-- **A run of one frame from the entry block to a `ret` is one of the chains**, at every
function the order check accepts: such a run's labels `w`, from a frame at the label of its
function's first block (as `Grid.start_thread` gives each thread of a start), are a member of
`Func.chains` (`FrameSteps.chain`, `Func.mem_chains`). -/
theorem FrameSteps.mem_chains {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    (h : FrameSteps c t m w t' m') {f : Frame} {rest : List Frame} (hf : t.frames = f :: rest)
    (hr : AtRet t') (hfw : f.fn.forward = true)
    (hb : f.fn.blocks[0]?.map (·.label) = some f.label) : w ∈ f.fn.chains := by
  obtain ⟨b, hb, hl⟩ := Option.map_eq_some_iff.1 hb
  exact Func.mem_chains hfw hb (by rw [show b.label = f.label from hl]; exact h.chain hf hr)

/-- **Where a block's exit goes, along chains**: at label `u` of function `fn`, with conditions
`ds`, exit `x` returns when `u`'s block ends in a `ret`; `br d` has an edge to `d`, which starts a
chain; `cond y d e` and `phi y d e` have `Cond.bool y` among `ds` and edges to `d` and `e`, each
of which starts a chain. -/
def _root_.MojoProof.LLVM.Func.ExitsTo (fn : Func) (u : Nat) (ds : List Cond) : Exit → Prop
  | .ret => fn.retAt u = true
  | .br d => fn.Edge u d ∧ ∃ c, fn.Chain d c
  | .cond y d e | .phi y d e => Cond.bool y ∈ ds ∧ fn.Edge u d ∧ fn.Edge u e ∧
      (∃ c, fn.Chain d c) ∧ ∃ c, fn.Chain e c

private theorem isSome_of_entersAt {fn : Func} {d : Nat} (h : entersAt fn d = true) :
    (fn.blocks.find? (·.label == d)).isSome := by
  unfold entersAt at h
  split at h
  · rename_i b hb
    simp [hb]
  · cases h

private theorem isSome_of_phiConds {fn : Func} {σ : SState} {u d : Nat} {cs : List Cond}
    (h : σ.phiConds fn u d = some cs) : (fn.blocks.find? (·.label == d)).isSome := by
  unfold SState.phiConds at h
  split at h
  · rename_i b hb
    simp [hb]
  · cases h

/-- The exits `SState.exitAt` gives: a `ret` at `ret void`; at `br d`, `br d` or
`phi (.int 1 1) d d`; at `br i1`, `cond y d e` or `phi y d e` with `Cond.bool y` among its
obligations; each destination has a block. -/
private theorem exitAt_cases {fn : Func} {u : Nat} {σ : SState} {tm : Term} {x : Exit}
    {cs : List Cond} (h : σ.exitAt fn u tm = some (x, cs)) :
    (x = .ret ∧ ∃ v, tm = .ret v) ∨
    (∃ d, tm = .br d ∧ (x = .br d ∨ x = .phi (.int 1 1) d d) ∧
      (fn.blocks.find? (·.label == d)).isSome) ∨
    (∃ cv y d e, tm = .condBr cv d e ∧ (x = .cond y d e ∨ x = .phi y d e) ∧ Cond.bool y ∈ cs ∧
      (fn.blocks.find? (·.label == d)).isSome ∧ (fn.blocks.find? (·.label == e)).isSome) := by
  unfold SState.exitAt at h
  cases tm with
  | ret v =>
    cases v with
    | none =>
      simp only [SState.exit, Option.some_or, Option.some.injEq, Prod.mk.injEq] at h
      exact .inl ⟨h.1.symm, _, rfl⟩
    | some v => simp [SState.exit, SState.phiExit] at h
  | br d =>
    simp only [SState.exit, SState.phiExit] at h
    split at h
    · rename_i he
      simp only [Option.some_or, Option.some.injEq, Prod.mk.injEq] at h
      exact .inr (.inl ⟨d, rfl, .inl h.1.symm, isSome_of_entersAt he⟩)
    · simp only [Option.none_or, Option.map_eq_some_iff, Prod.mk.injEq] at h
      obtain ⟨cs', hc, rfl, -⟩ := h
      exact .inr (.inl ⟨d, rfl, .inr rfl, isSome_of_phiConds hc⟩)
  | condBr cv d e =>
    simp only [SState.exit, SState.phiExit] at h
    cases hy : σ.op (.int 1) cv with
    | none => simp [hy] at h
    | some y =>
      simp only [hy] at h
      split at h
      · rename_i he
        simp only [Option.some_or, Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        rw [Bool.and_eq_true] at he
        exact .inr (.inr ⟨cv, y, d, e, rfl, .inl rfl, List.mem_singleton_self _,
          isSome_of_entersAt he.1, isSome_of_entersAt he.2⟩)
      · simp only [Option.none_or] at h
        cases hd : σ.phiConds fn u d with
        | none => simp [hd] at h
        | some cd =>
          cases he : σ.phiConds fn u e with
          | none => simp [hd, he] at h
          | some ce =>
            simp only [hd, he, Option.some.injEq, Prod.mk.injEq] at h
            obtain ⟨rfl, rfl⟩ := h
            exact .inr (.inr ⟨cv, y, d, e, rfl, .inr rfl, List.mem_cons_self,
              isSome_of_phiConds hd, isSome_of_phiConds he⟩)
  | switch => simp [SState.exit, SState.phiExit] at h
  | unreachable => simp [SState.exit, SState.phiExit] at h

/-- What the block checker with the exit of `SState.exitAt` says of a block's terminator and its
summary's exit, at the block found at label `u` (`exitAt_cases`), the obligations a prefix of
`ds`. -/
private theorem exit_of_covers {alloca : Bool} {P : Program} {fn : Func} {u p0 : Nat}
    {ds : List Cond} {S : Summary} {contract : Bool}
    (h : coversAt alloca P fn u p0 (fun σ tm => σ.exitAt fn u tm) ds S contract = true) :
    ∃ b, fn.blocks.find? (·.label == u) = some b ∧
      ((S.exit = .ret ∧ ∃ v, b.term = .ret v) ∨
       (∃ d, b.term = .br d ∧ (S.exit = .br d ∨ S.exit = .phi (.int 1 1) d d) ∧
         (fn.blocks.find? (·.label == d)).isSome) ∨
       (∃ cv y d e, b.term = .condBr cv d e ∧ (S.exit = .cond y d e ∨ S.exit = .phi y d e) ∧
         Cond.bool y ∈ ds ∧ (fn.blocks.find? (·.label == d)).isSome ∧
         (fn.blocks.find? (·.label == e)).isSome)) := by
  unfold coversAt at h
  split at h
  · rename_i S' hS
    simp only [Bool.and_eq_true, decide_eq_true_eq] at h
    obtain ⟨rfl, hp⟩ := h
    unfold summarizeAt at hS
    split at hS
    · rename_i b hb
      split at hS
      · rename_i σ hσ
        split at hS
        · rename_i x cs hx
          simp only [Option.some.injEq] at hS
          subst hS
          have hcs : ∀ c ∈ cs, c ∈ ds := fun c hc =>
            (List.isPrefixOf_iff_prefix.1 hp).subset (List.mem_append_left _ hc)
          refine ⟨b, hb, ?_⟩
          rcases exitAt_cases hx with h1 | ⟨d, h1, h2, h3⟩ | ⟨cv, y, d, e, h1, h2, h3, h4, h5⟩
          · exact .inl h1
          · exact .inr (.inl ⟨d, h1, h2, h3⟩)
          · exact .inr (.inr ⟨cv, y, d, e, h1, h2, hcs _ h3, h4, h5⟩)
        · cases hS
      · cases hS
    · cases hS
  · cases h

/-- The block checker at the block of every label that has one, from the check at every block. -/
private theorem covers_of {alloca : Bool} {P : Program} {fn : Func} {contract : Bool}
    {p : Nat → Nat} {ds : Nat → List Cond} {S : Nat → Summary}
    (hc : ∀ b ∈ fn.blocks.toList, coversAt alloca P fn b.label (p b.label)
      (fun σ tm => σ.exitAt fn b.label tm) (ds b.label) (S b.label) contract = true)
    {u : Nat} (hu : (fn.blocks.find? (·.label == u)).isSome) :
    coversAt alloca P fn u (p u) (fun σ tm => σ.exitAt fn u tm) (ds u) (S u) contract = true := by
  obtain ⟨b, hb⟩ := Option.isSome_iff_exists.1 hu
  have hl := beq_iff_eq.1 (Array.find?_some (p := fun x : LLVM.Block => x.label == u) hb)
  subst hl
  exact hc b (Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb))

/-- **Every block starts a chain**, at every function `fn` the order check accepts whose every
block `b` the block checker accepts (`coversAt`, at any flags, position `p b.label`, the exit of
`SState.exitAt`, conditions `ds b.label` and summary `S b.label`): every label with a block starts
a chain. By induction on the number of blocks after the label's (`Func.pos`): the block's exit
returns, or goes along an edge to a label with a block and a higher position (`Func.lt_of_edge`).
-/
theorem Func.chain_of_covers {alloca : Bool} {P : Program} {fn : Func} {contract : Bool}
    {p : Nat → Nat} {ds : Nat → List Cond} {S : Nat → Summary} (hf : fn.forward = true)
    (hc : ∀ b ∈ fn.blocks.toList, coversAt alloca P fn b.label (p b.label)
      (fun σ tm => σ.exitAt fn b.label tm) (ds b.label) (S b.label) contract = true)
    {u : Nat} (hu : (fn.blocks.find? (·.label == u)).isSome) : ∃ c, fn.Chain u c := by
  suffices ∀ k u, fn.blocks.size - fn.pos u ≤ k → (fn.blocks.find? (·.label == u)).isSome →
      ∃ c, fn.Chain u c from this _ u (Nat.le_refl _) hu
  intro k
  induction k with
  | zero =>
    intro u hk hu
    have := Func.pos_lt hu
    omega
  | succ k ih =>
    intro u hk hu
    obtain ⟨b, hb, hx⟩ := exit_of_covers (covers_of hc hu)
    have next : ∀ d, d ∈ b.term.dests → (fn.blocks.find? (·.label == d)).isSome →
        ∃ c, fn.Chain u c := fun d hd hds => by
      have he := Func.edge_of hb hd
      have h1 := Func.lt_of_edge (rk := fn.pos) hf he
      have h2 := Func.pos_lt hds
      obtain ⟨c, hc'⟩ := ih d (by omega) hds
      exact ⟨u :: c, .edge he hc'⟩
    rcases hx with ⟨-, v, hv⟩ | ⟨d, hd, -, hds⟩ | ⟨cv, y, d, e, hd, -, -, hds, -⟩
    · exact ⟨[u], .ret (Func.retAt_of hb hv)⟩
    · exact next d (by simp [hd, Term.dests]) hds
    · exact next d (by simp [hd, Term.dests]) hds

/-- **Each block's exit goes along chains**, at every function `fn` the order check accepts whose
every block the block checker accepts (as in `Func.chain_of_covers`): at every label `u` with a
block, the summary's exit goes where `Func.ExitsTo` says, with conditions `ds u` and the constant
`true` a word after them (`Kernel.withTrue`'s), the condition of the exit
`Exit.phi (.int 1 1) d d` of a `br` into a block that starts with a `phi`. -/
theorem Func.exitsTo_of_covers {alloca : Bool} {P : Program} {fn : Func} {contract : Bool}
    {p : Nat → Nat} {ds : Nat → List Cond} {S : Nat → Summary} (hf : fn.forward = true)
    (hc : ∀ b ∈ fn.blocks.toList, coversAt alloca P fn b.label (p b.label)
      (fun σ tm => σ.exitAt fn b.label tm) (ds b.label) (S b.label) contract = true)
    {u : Nat} (hu : (fn.blocks.find? (·.label == u)).isSome) :
    fn.ExitsTo u (ds u ++ [.bool (.int 1 1)]) (S u).exit := by
  obtain ⟨b, hb, hx⟩ := exit_of_covers (covers_of hc hu)
  rcases hx with ⟨hS, v, hv⟩ | ⟨d, hd, hS, hds⟩ | ⟨cv, y, d, e, hd, hS, hy, hds, hes⟩
  · rw [hS]
    exact Func.retAt_of hb hv
  · have he := Func.edge_of hb (d := d) (by simp [hd, Term.dests])
    have hcd := Func.chain_of_covers hf hc hds
    rcases hS with hS | hS <;> rw [hS] <;> simp only [Func.ExitsTo]
    · exact ⟨he, hcd⟩
    · exact ⟨List.mem_append_right _ (List.mem_singleton_self _), he, he, hcd, hcd⟩
  · have he := Func.edge_of hb (d := d) (by simp [hd, Term.dests])
    have he' := Func.edge_of hb (d := e) (by simp [hd, Term.dests])
    have hy' := List.mem_append_left [Cond.bool (.int 1 1)] hy
    have hcd := Func.chain_of_covers hf hc hds
    have hce := Func.chain_of_covers hf hc hes
    rcases hS with hS | hS <;> rw [hS] <;> simp only [Func.ExitsTo]
    · exact ⟨hy', he, he', hcd, hce⟩
    · exact ⟨hy', he, he', hcd, hce⟩

/-- One level down the tree: the paths after `u` of a list of the chains from `u` (each chain at
most `n + 1` labels long, each label `v` with `ds v` and `S v`), at label `d` of an edge from
`u`, are the chains from `d`, each at most `n` labels long. -/
private theorem pathsAt_chains {fn : Func} {ds : Nat → List Cond} {S : Nat → Summary}
    {n u d : Nat} {ps : List (List (Nat × List Cond × Summary))}
    (h1 : ∀ p ∈ ps, p.length ≤ n + 1 ∧ ∃ c, fn.Chain u c ∧ p = c.map fun v => (v, ds v, S v))
    (h2 : ∀ c, fn.Chain u c → (c.map fun v => (v, ds v, S v)) ∈ ps) (hd : fn.Edge u d) :
    (∀ p ∈ pathsAt d ps, p.length ≤ n ∧ ∃ c, fn.Chain d c ∧ p = c.map fun v => (v, ds v, S v)) ∧
      ∀ c, fn.Chain d c → (c.map fun v => (v, ds v, S v)) ∈ pathsAt d ps := by
  refine ⟨fun p hp => ?_, fun c hc => ?_⟩
  · obtain ⟨b, ds', S', q', hb, rfl⟩ := mem_pathsAt hp
    obtain ⟨hl, c, hc, he⟩ := h1 _ hb
    refine ⟨by simp only [List.length_cons] at hl ⊢; omega, ?_⟩
    cases hc with
    | ret _ => simp at he
    | @edge _ v c' _ hc' =>
      obtain ⟨c'', rfl⟩ := hc'.eq_cons
      simp only [List.map_cons, List.cons.injEq, Prod.mk.injEq] at he
      obtain ⟨-, ⟨rfl, rfl, rfl⟩, rfl⟩ := he
      exact ⟨_, hc', rfl⟩
  · obtain ⟨c', rfl⟩ := hc.eq_cons
    have hm := h2 _ (.edge hd hc)
    simp only [List.map_cons] at hm ⊢
    exact List.mem_filterMap.2 ⟨_, hm, by simp⟩

/-- **The tree theorem, `n` levels deep**, for every function `fn`, conditions `ds` and summaries
`S` of its labels whose exits go along chains (`hx`, `Func.ExitsTo` at every label that starts a
chain): every list `ps` of the chains from a label `u` that starts one, each as its labels with
their conditions and summaries, of at most `n` labels each, that holds all of them, passes the
tree check `n` levels deep (`pathTreeN`, `pathTreeN_sound`'s premise). By induction on `n`: the
chains from `u` start with `u`'s block, its exit's condition is among `ds u` and each label its
exit goes to starts chains, which are the paths after `u` at that label (`pathsAt`). -/
theorem Func.pathTreeN_chains {fn : Func} {ds : Nat → List Cond} {S : Nat → Summary}
    (hx : ∀ u, (∃ c, fn.Chain u c) → fn.ExitsTo u (ds u) (S u).exit) :
    ∀ (n : Nat) {u : Nat} {ps : List (List (Nat × List Cond × Summary))},
      (∀ p ∈ ps, p.length ≤ n ∧ ∃ c, fn.Chain u c ∧ p = c.map fun v => (v, ds v, S v)) →
      (∀ c, fn.Chain u c → (c.map fun v => (v, ds v, S v)) ∈ ps) → (∃ c, fn.Chain u c) →
      pathTreeN n ps = true
  | 0, _, _, h1, h2, ⟨c, hc⟩ => by
    obtain ⟨c', rfl⟩ := hc.eq_cons
    have := (h1 _ (h2 _ hc)).1
    simp at this
  | n + 1, u, ps, h1, h2, ⟨c, hc⟩ => by
    cases ps with
    | nil => exact absurd (h2 _ hc) (by simp)
    | cons p0 rest =>
      obtain ⟨-, c0, hc0, rfl⟩ := h1 p0 List.mem_cons_self
      obtain ⟨c0', rfl⟩ := hc0.eq_cons
      simp only [List.map_cons, pathTreeN, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq]
      refine ⟨fun p hp => ?_, ?_⟩
      · obtain ⟨-, c1, hc1, rfl⟩ := h1 p hp
        obtain ⟨c1', rfl⟩ := hc1.eq_cons
        rfl
      · have hX := hx u ⟨c, hc⟩
        have down := fun {d : Nat} (hd : fn.Edge u d) (hl : ∃ c, fn.Chain d c) =>
          have hs := pathsAt_chains h1 h2 hd
          Func.pathTreeN_chains hx n hs.1 hs.2 hl
        generalize (S u).exit = x at hX ⊢
        cases x with
        | ret =>
          simp only [Func.ExitsTo] at hX
          simp only [List.any_eq_true, decide_eq_true_eq]
          exact ⟨_, h2 _ (.ret hX), rfl⟩
        | br d =>
          simp only [Func.ExitsTo] at hX
          exact down hX.1 hX.2
        | cond y d e =>
          simp only [Func.ExitsTo] at hX
          obtain ⟨hy, hd, he, hcd, hce⟩ := hX
          simp only [Bool.and_eq_true, List.any_eq_true, decide_eq_true_eq]
          exact ⟨⟨⟨_, hy, rfl⟩, down hd hcd⟩, down he hce⟩
        | phi y d e =>
          simp only [Func.ExitsTo] at hX
          obtain ⟨hy, hd, he, hcd, hce⟩ := hX
          simp only [Bool.and_eq_true, List.any_eq_true, decide_eq_true_eq]
          exact ⟨⟨⟨_, hy, rfl⟩, down hd hcd⟩, down he hce⟩

private theorem le_foldr_max {α : Type} {ps : List (List α)} {p : List α} (h : p ∈ ps) :
    p.length ≤ ps.foldr (fun p n => max p.length n) 0 := by
  induction ps with
  | nil => cases h
  | cons q ps ih =>
    simp only [List.foldr_cons]
    rcases List.mem_cons.1 h with rfl | h
    · exact Nat.le_max_left _ _
    · exact Nat.le_trans (ih h) (Nat.le_max_right _ _)

/-- **The tree theorem**, at every function `fn` the order check accepts, with a first block `b`
whose label starts a chain, and conditions `ds` and summaries `S` of its labels whose exits go
along chains (`hx`): the tree check accepts its chains (`Func.chains`), each as its labels with
their conditions and summaries (`Func.pathTreeN_chains` at the longest chain's length). -/
theorem Func.pathTree_chains {fn : Func} {ds : Nat → List Cond} {S : Nat → Summary}
    {b : LLVM.Block} (hf : fn.forward = true) (hb : fn.blocks[0]? = some b)
    (hx : ∀ u, (∃ c, fn.Chain u c) → fn.ExitsTo u (ds u) (S u).exit)
    (h0 : ∃ c, fn.Chain b.label c) :
    pathTree (fn.chains.map (List.map fun v => (v, ds v, S v))) = true := by
  unfold pathTree
  refine Func.pathTreeN_chains hx _ (u := b.label) (fun p hp => ⟨le_foldr_max hp, ?_⟩)
    (fun c hc => List.mem_map.2 ⟨c, Func.mem_chains hf hb hc, rfl⟩) h0
  obtain ⟨c, hc, rfl⟩ := List.mem_map.1 hp
  obtain ⟨b', hb', hc'⟩ := Func.chain_of_mem_chains hc
  obtain rfl := Option.some.inj (hb.symm.trans hb')
  exact ⟨c, hc', rfl⟩

private theorem withTrue_map {ds : Nat → List Cond} {S : Nat → Summary} : ∀ c : List Nat,
    Kernel.withTrue (c.map fun u => (u, ds u, S u)) =
      c.map fun u => (u, ds u ++ [.bool (.int 1 1)], S u)
  | [] => rfl
  | u :: c => by simp only [List.map_cons, Kernel.withTrue, withTrue_map c]

/-- **The chains pass `Kernel.treeOk`**, at every function `fn` with a block that the order
check accepts and whose every block `b` the block checker accepts (`coversAt`, at any flags,
position `p b.label`, the exit of `SState.exitAt`, conditions `ds b.label` and summary
`S b.label`): its chains (`Func.chains`), each as its labels with their conditions and summaries,
pass the tree check with the constant `true` a word (`Kernel.withTrue`, `Func.pathTree_chains`
from `Func.exitsTo_of_covers` and `Func.chain_of_covers`), `Kernel.Foot.safe_of_step`'s `ht`. -/
theorem Kernel.treeOk_chains {alloca : Bool} {P : Program} {fn : Func} {contract : Bool}
    {p : Nat → Nat} {ds : Nat → List Cond} {S : Nat → Summary} (hf : fn.forward = true)
    (h0 : 0 < fn.blocks.size)
    (hc : ∀ b ∈ fn.blocks.toList, coversAt alloca P fn b.label (p b.label)
      (fun σ tm => σ.exitAt fn b.label tm) (ds b.label) (S b.label) contract = true) :
    Kernel.treeOk (fn.chains.map (List.map fun u => (u, ds u, S u))) = true := by
  obtain ⟨b, hb⟩ : ∃ b, fn.blocks[0]? = some b := ⟨_, Array.getElem?_eq_getElem h0⟩
  have hl : (fn.blocks.find? (·.label == b.label)).isSome :=
    Array.find?_isSome.2 ⟨b, Array.mem_of_getElem? hb, beq_self_eq_true _⟩
  have ht := Func.pathTree_chains (ds := fun u => ds u ++ [.bool (.int 1 1)]) (S := S) hf hb
    (fun _ ⟨_, hu⟩ => Func.exitsTo_of_covers hf hc (hu.labels _ (by
      obtain ⟨_, rfl⟩ := hu.eq_cons
      exact List.mem_cons_self))) (Func.chain_of_covers hf hc hl)
  unfold Kernel.treeOk
  rw [List.map_map, show (Kernel.withTrue ∘ List.map fun u => (u, ds u, S u)) =
    List.map fun u => (u, ds u ++ [.bool (.int 1 1)], S u) from funext withTrue_map, ht,
    Bool.or_true]

/-- **The block checker accepts each block at its own summary**, for every program `P`, function
`fn`, flags and positions `p`: if `summarizeAt` gives a summary of each block's label `u` from
`p u` with the exit of `SState.exitAt`, then `coversAt` accepts each block with that summary
(`Option.getD`) and its obligations. -/
theorem Func.covers_summaries {alloca : Bool} {P : Program} {fn : Func} {contract : Bool}
    {p : Nat → Nat}
    (hs : fn.blocks.toList.all (fun b => (summarizeAt alloca P fn b.label (p b.label)
      (fun σ tm => σ.exitAt fn b.label tm) contract).isSome) = true) :
    ∀ b ∈ fn.blocks.toList, coversAt alloca P fn b.label (p b.label)
      (fun σ tm => σ.exitAt fn b.label tm) ((summarizeAt alloca P fn b.label (p b.label)
        (fun σ tm => σ.exitAt fn b.label tm) contract).getD default).obls
      ((summarizeAt alloca P fn b.label (p b.label) (fun σ tm => σ.exitAt fn b.label tm)
        contract).getD default) contract = true := fun b hb => by
  obtain ⟨S, hS⟩ := Option.isSome_iff_exists.1 (List.all_eq_true.1 hs b hb)
  simp [coversAt, hS]

/-- **The chains with the block checker's summaries pass `Kernel.treeOk`**, at every program `P`
and function `fn` with a block that the order check accepts and whose every block's label `u`
the block checker summarizes from position `p u` (`summarizeAt` gives some summary, with the exit
of `SState.exitAt`): its chains, each label `u` with the summary's obligations and the summary
(`Option.getD` of `summarizeAt`), pass `Kernel.treeOk` (`Kernel.treeOk_chains`; `coversAt` holds
at a summary with its own obligations). -/
theorem Kernel.treeOk_summaries {alloca : Bool} {P : Program} {fn : Func} {contract : Bool}
    {p : Nat → Nat} (hf : fn.forward = true) (h0 : 0 < fn.blocks.size)
    (hs : fn.blocks.toList.all (fun b => (summarizeAt alloca P fn b.label (p b.label)
      (fun σ tm => σ.exitAt fn b.label tm) contract).isSome) = true) :
    Kernel.treeOk (fn.chains.map (List.map fun u =>
      let S := (summarizeAt alloca P fn u (p u) (fun σ tm => σ.exitAt fn u tm) contract).getD
        default
      (u, S.obls, S))) = true :=
  Kernel.treeOk_chains (alloca := alloca) (P := P) (contract := contract) (p := p)
    (ds := fun u => ((summarizeAt alloca P fn u (p u)
      (fun σ tm => σ.exitAt fn u tm) contract).getD default).obls)
    (S := fun u => (summarizeAt alloca P fn u (p u) (fun σ tm => σ.exitAt fn u tm) contract).getD
      default) hf h0 (Func.covers_summaries hs)

/-! ## The guards along the chains

`Kernel.Foot.step_of_edges`' `hG` at the chains: `PathGuard` of each chain at the start's entry
valuation, from the obligations of each block at each run's block entry. -/

/-- Whether the exit of each block's summary `S b.label` enters each destination `d` of the
block's terminator after `d`'s `phi`s (`Exit.pc` is `phiCount`): `coversPathAt_blocks`' edge
premise, decided. -/
def _root_.MojoProof.LLVM.Func.entersAfter (fn : Func) (S : Nat → Summary) : Bool :=
  fn.blocks.toList.all fun b => b.term.dests.all fun d => (S b.label).exit.pc fn d == phiCount fn d

/-- A step of a thread of one frame of a function that calls no function with blocks
(`Func.callsNoBody`), for every context: a step that continues the thread leaves one frame, of
the same function (a statement's `exec` or a terminator's `enter`; a call would push a frame). -/
theorem step_one {c : Ctx} {fn : Func} {t t' : Thread} {m m' : Mem} {f : Frame}
    (hn : fn.callsNoBody c.prog.module = true) (hf : t.frames = [f]) (hfn : f.fn = fn)
    (h : step c t m = .ok (.next t' m')) : ∃ f', t'.frames = [f'] ∧ f'.fn = fn := by
  have hB : ∀ b ∈ fn.blocks, ∀ st ∈ b.stmts, st.callsNoBody c.prog.module = true := by
    simpa only [Func.callsNoBody, Array.all_eq_true'] using hn
  have hfound : ∀ {b : LLVM.Block}, f.fn.blocks.find? (·.label == f.label) = some b →
      b ∈ fn.blocks := fun hb => by rw [← hfn]; exact Array.mem_of_find?_eq_some hb
  have brB : ∀ {s : Scope} {d d₁ d₂ : Nat} {v : Frame}, enter s f d = .ok v →
      ∃ f', [f.branched d₁ d₂ v] = [f'] ∧ f'.fn = fn := fun hv =>
    ⟨_, rfl, (enter_fn hv).1.trans hfn⟩
  have brS : ∀ {s : Scope} {d : Nat} {v : Frame}, enter s f d = .ok v →
      ∃ f', [f.switched v] = [f'] ∧ f'.fn = fn := fun hv =>
    ⟨_, rfl, (enter_fn hv).1.trans hfn⟩
  unfold step at h
  rw [hf] at h
  simp only [bind, Except.bind, pure, Except.pure] at h
  repeat' split at h
  all_goals cases h
  all_goals first
    | exact ⟨_, rfl, (exec_fn ‹_›).1.trans hfn⟩
    | exact ⟨_, rfl, (enter_fn ‹_›).1.trans hfn⟩
    | exact brB ‹_›
    | exact brS ‹_›
    | (exfalso
       obtain ⟨_, _, _, _, hi, hg, hne⟩ := exec_call ‹_›
       have hm := hB _ (hfound ‹_›) _ (Array.getElem_mem ‹_›)
       simp only [Stmt.callsNoBody, hi, hg, Option.all_some] at hm
       rw [hm] at hne
       cases hne)

/-- **Steps of one frame are a run of one frame**, for every context `c` and function `fn` that
calls no function of `c`'s module with blocks (`Func.callsNoBody`): steps from a thread of one
frame of `fn` are a run of one frame (`FrameSteps`) along some labels: each step keeps one frame
(`step_one`) and runs a statement or takes an edge (`step_edge`), from a block that does not end
in a `ret` (a `ret` of the last frame ends the thread). -/
theorem Steps.frameSteps {c : Ctx} {fn : Func} (hn : fn.callsNoBody c.prog.module = true)
    {t t' : Thread} {m m' : Mem} (h : Steps c t m t' m') :
    ∀ {f : Frame}, t.frames = [f] → f.fn = fn → ∃ w, FrameSteps c t m w t' m' := by
  induction h with
  | refl t m => intro f hf _; exact ⟨_, .refl m hf⟩
  | cons hs _ ih =>
    intro f hf hfn
    obtain ⟨f₁, hf₁, hfn₁⟩ := step_one hn hf hfn hs
    obtain ⟨w, hw⟩ := ih hf₁ hfn₁
    rcases step_edge hf hf₁ hs with ⟨-, he | ⟨-, b, hb, hpc⟩⟩
    · obtain ⟨b, hb⟩ := Option.isSome_iff_exists.1 (isSome_of_edge he)
      by_cases hpc : f.pc < b.stmts.size
      · exact ⟨w, .stmt hf hb hpc hs (by rw [hf, hf₁]; rfl) hw⟩
      · refine ⟨f.label :: w, .term hf hb (Nat.le_of_not_lt hpc) (fun rv hr => ?_) hs hw⟩
        unfold Func.Edge Func.succs at he
        simp [hb, hr, Term.dests] at he
    · exact ⟨w, .stmt hf hb hpc hs (by rw [hf, hf₁]; rfl) hw⟩

/-- A block that the block checker accepts with `SState.exitAt`, entered at its checked position
with its conditions holding at the entry valuation, ends, and its exit's step to the exit's
destination `v` enters `v` at `Exit.pc`, with the frames below kept and entry valuation
`Valuation.intoWith` (`Block.sound_pathAt_ptrs` at the one-block path, `Ends.edgeWith`). -/
private theorem enter_next {alloca contract : Bool} {P : Program} {fn : Func} {c : Ctx}
    (hP : c.prog = P) {u p0 v : Nat} {ds : List Cond} {S : Summary}
    (hc : coversAt alloca P fn u p0 (fun σ tm => σ.exitAt fn u tm) ds S contract = true)
    {t : Thread} {m : Mem} {f : Frame} {rest : List Frame} (ht : t.frames = f :: rest)
    (hfn : f.fn = fn) (hl : f.label = u) (hp : f.pc = p0)
    (hds : ∀ d ∈ ds, d.Holds (Valuation.entry c t.k m f)
      (vals (Valuation.entry c t.k m f) S.nodes))
    (hd : S.exit.dest (Valuation.entry c t.k m f) (vals (Valuation.entry c t.k m f) S.nodes) =
      some v) :
    ∃ t' m' f', Steps c t m t' m' ∧ t'.frames = f' :: rest ∧ f'.fn = fn ∧ f'.label = v ∧
      f'.pc = S.exit.pc fn v ∧
      Valuation.entry c t'.k m' f' = (Valuation.entry c t.k m f).intoWith contract u S := by
  have hE := (Block.sound_pathAt_ptrs (alloca := alloca) (contract := contract) hP []
    (l := u) (ds := ds) (S := S) hc ht hfn hl hp hds).1
  obtain ⟨t₁, m₁, f', hs, hst, hfn', hl', hp', -, -, hV⟩ :=
    Ends.edgeWith (V := Valuation.entry c t.k m f) (l := u) (S := S) rfl hE hd
  exact ⟨_, m₁, f', hs.trans_step hst (.refl _ _), rfl, hfn'.trans hfn, hl',
    hp'.trans (congrArg (fun g => S.exit.pc g v) hfn), hV⟩

/-- **`PathGuard` along every list of labels along edges, from every run's block entry**, for
both values of each flag, every program `P`, context `c` of it, function `fn` whose every block
`b` the block checker accepts from its `phiCount` (`coversAt` with the exit of `SState.exitAt`,
conditions `ds b.label`, summary `S b.label`), whose every edge from `u` to `v` enters `v` after
its `phi`s from `u`'s summary (`he`), thread `t₀`, memory `m₀` and frames `rest`: if each label's
conditions hold at the entry valuation of every frame of `fn` above `rest` at its block's
`phiCount` that steps from `t₀` reach (`hds`), then at each such frame `f`, every list of labels
from `f`'s along edges, with each label's conditions and summary, meets `PathGuard` from `f`'s
entry valuation: where a block's exit goes to the next label, the block ends and enters it after
its `phi`s (`Block.sound_pathAt_ptrs`, `Ends.edgeWith`) at a frame whose entry valuation is
`Valuation.intoWith` of the block's, so `hds` holds there. -/
theorem PathGuard.of_steps {alloca contract : Bool} {P : Program} {fn : Func} {c : Ctx}
    (hP : c.prog = P) {ds : Nat → List Cond} {S : Nat → Summary}
    (hc : ∀ b ∈ fn.blocks.toList, coversAt alloca P fn b.label (phiCount fn b.label)
      (fun σ tm => σ.exitAt fn b.label tm) (ds b.label) (S b.label) contract = true)
    (he : ∀ u v, fn.Edge u v → (S u).exit.pc fn v = phiCount fn v)
    {t₀ : Thread} {m₀ : Mem} {rest : List Frame}
    (hds : ∀ t m f, Steps c t₀ m₀ t m → t.frames = f :: rest → f.fn = fn →
      f.pc = phiCount fn f.label → ∀ d ∈ ds f.label,
        d.Holds (Valuation.entry c t.k m f) (vals (Valuation.entry c t.k m f) (S f.label).nodes)) :
    ∀ (w : List Nat) {t : Thread} {m : Mem} {f : Frame}, Steps c t₀ m₀ t m →
      t.frames = f :: rest → f.fn = fn → f.pc = phiCount fn f.label →
      (f.label :: w).IsChain fn.Edge →
      PathGuard contract (Valuation.entry c t.k m f) ((f.label :: w).map fun v => (v, ds v, S v))
  | [], t, m, f, hs, ht, hfn, hp, _ => by
    simp only [List.map_cons, List.map_nil, PathGuard]
    exact hds t m f hs ht hfn hp
  | v :: w, t, m, f, hs, ht, hfn, hp, hw => by
    obtain ⟨huv, hw'⟩ := List.isChain_cons_cons.1 hw
    simp only [List.map_cons, PathGuard]
    refine ⟨hds t m f hs ht hfn hp, fun hd => ?_⟩
    obtain ⟨t', m', f', hs', ht', hfn', hl', hp', hV⟩ := enter_next hP
      (covers_of (p := phiCount fn) hc (isSome_of_edge huv)) ht hfn rfl hp
      (hds t m f hs ht hfn hp) hd
    rw [← hV]
    have h := PathGuard.of_steps hP hc he hds w (hs.trans hs') ht' hfn'
      (by rw [hp', hl', he _ _ huv]) (by rw [hl']; exact hw')
    rw [hl'] at h
    exact h

/-- **`PathGuard` along the chains** (`Kernel.Foot.step_of_edges`' `hG` at `Func.chains`), for
both values of each flag, every program `P`, context `c` of it and function `fn` that calls no
function with blocks (`Func.callsNoBody`), whose every block `b` the block checker accepts from
its `phiCount` (`coversAt` with the exit of `SState.exitAt`, conditions `ds b.label`, summary
`S b.label`) and whose exits enter after their destinations' `phi`s (`Func.entersAfter`): from a
thread `t₀` of one frame `f₀` of `fn` at the first block's label and its `phiCount`, on memory
`m₀`, if each label's conditions hold at the entry valuation of every run of one frame from
`t₀` that ends at a block's `phiCount` (`hds`), then each chain, each label with its conditions
and summary, meets `PathGuard` from `f₀`'s entry valuation (`PathGuard.of_steps`; the steps are
runs of one frame, `Steps.frameSteps`). The order check is not used. -/
theorem Func.guard_chains {alloca contract : Bool} {P : Program} {fn : Func} {c : Ctx}
    (hP : c.prog = P) {ds : Nat → List Cond} {S : Nat → Summary}
    (hn : fn.callsNoBody P.module = true)
    (hc : ∀ b ∈ fn.blocks.toList, coversAt alloca P fn b.label (phiCount fn b.label)
      (fun σ tm => σ.exitAt fn b.label tm) (ds b.label) (S b.label) contract = true)
    (he : fn.entersAfter S = true) {t₀ : Thread} {m₀ : Mem} {f₀ : Frame}
    (h₀ : t₀.frames = [f₀]) (hfn₀ : f₀.fn = fn)
    (hl₀ : fn.blocks[0]?.map (·.label) = some f₀.label) (hp₀ : f₀.pc = phiCount fn f₀.label)
    (hds : ∀ w t m f, FrameSteps c t₀ m₀ w t m → t.frames = [f] → f.fn = fn →
      f.pc = phiCount fn f.label → ∀ d ∈ ds f.label,
        d.Holds (Valuation.entry c t.k m f) (vals (Valuation.entry c t.k m f) (S f.label).nodes)) :
    ∀ p ∈ fn.chains.map (List.map fun u => (u, ds u, S u)),
      PathGuard contract (Valuation.entry c t₀.k m₀ f₀) p := by
  intro p hp
  obtain ⟨w, hw, rfl⟩ := List.mem_map.1 hp
  obtain ⟨b, hb, hch⟩ := Func.chain_of_mem_chains hw
  obtain ⟨hh, hi, -⟩ := hch.isChain
  have hl : b.label = f₀.label := by
    rw [hb] at hl₀
    exact Option.some.inj hl₀
  have hn' : fn.callsNoBody c.prog.module = true := by rw [hP]; exact hn
  cases w with
  | nil => cases hh
  | cons x w' =>
    have hx : x = f₀.label := by
      simp only [List.head?_cons, Option.some.injEq] at hh
      rw [hh, hl]
    subst hx
    exact PathGuard.of_steps hP hc (fun _ v huv => by
      obtain ⟨b, hb, rfl, hv⟩ := Func.mem_succs huv
      exact beq_iff_eq.1 (List.all_eq_true.1 (List.all_eq_true.1 he b hb) v hv))
      (fun t m f hs ht hfn hp => by
        obtain ⟨w, hw⟩ := Steps.frameSteps hn' hs h₀ hfn₀
        exact hds w t m f hw ht hfn hp)
      w' (.refl _ _) h₀ hfn₀ hp₀ hi

/-! ## The other checks of `Kernel.Foot.step_of_edges` at the chains

Its entry check `hc`, its `hn` (no `alloca`) and its `he` (the edges' test), each from one check
of each block or each edge of the function. -/

/-- **The entry check at the chains**, for both values of each flag, every program `P` and
function `fn` whose every block `b` the block checker accepts from its `phiCount` (`coversAt` with
the exit of `SState.exitAt`, conditions `ds b.label`, summary `S b.label`), whose exits enter
after their destinations' `phi`s (`Func.entersAfter`) and whose first block has no `phi`: the
chains, each label with its conditions and summary, pass `coversEntryAt` (at both flags off,
`Kernel.Foot.step_of_edges`' `hc`): each starts at the first block's label
(`Func.chain_of_mem_chains`) and the path checker accepts it from position 0
(`coversPathAt_blocks`). -/
theorem Func.coversEntry_chains {alloca contract : Bool} {P : Program} {fn : Func}
    {ds : Nat → List Cond} {S : Nat → Summary}
    (hc : ∀ b ∈ fn.blocks.toList, coversAt alloca P fn b.label (phiCount fn b.label)
      (fun σ tm => σ.exitAt fn b.label tm) (ds b.label) (S b.label) contract = true)
    (he : fn.entersAfter S = true) (h0 : ∀ b, fn.blocks[0]? = some b → phiCount fn b.label = 0) :
    coversEntryAt alloca contract P fn (fn.chains.map (List.map fun u => (u, ds u, S u))) =
      true := by
  unfold coversEntryAt
  refine List.all_eq_true.2 fun p hp => ?_
  obtain ⟨w, hw, rfl⟩ := List.mem_map.1 hp
  obtain ⟨b, hb, hch⟩ := Func.chain_of_mem_chains hw
  obtain ⟨w', rfl⟩ := hch.eq_cons
  have hcov := coversPathAt_blocks (alloca := alloca) (contract := contract) (P := P) (ds := ds)
    (fun _ v huv => by
      obtain ⟨b, hb, rfl, hv⟩ := Func.mem_succs huv
      exact beq_iff_eq.1 (List.all_eq_true.1 (List.all_eq_true.1 he b hb) v hv)) hch.isChain.2.1
    (fun v hv => covers_of (p := phiCount fn) hc (hch.labels v hv))
  rw [h0 b hb] at hcov
  rw [Bool.and_eq_true]
  exact ⟨by simp [hb], hcov⟩

/-- The block of a chain's label: the first block with the label, in the function's blocks. -/
private theorem block_of_chain {fn : Func} {u v : Nat} {c : List Nat} (h : fn.Chain u c)
    (hv : v ∈ c) :
    ∃ b ∈ fn.blocks.toList, b.label = v ∧ fn.blocks.find? (·.label == v) = some b := by
  obtain ⟨b, hb⟩ := Option.isSome_iff_exists.1 (h.labels v hv)
  exact ⟨b, Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb),
    beq_iff_eq.1 (Array.find?_some (p := fun x : LLVM.Block => x.label == v) hb), hb⟩

/-- **No `alloca` along the chains**, for every function `fn` and summaries `S` of its labels
whose blocks' summaries allocate nothing (`SEff.allocates` false of each block's effects): the
chains, each label with conditions `ds` and summary `S`, pass `noAlloca`
(`Kernel.Foot.step_of_edges`' `hn`). -/
theorem Func.noAlloca_chains {fn : Func} {ds : Nat → List Cond} {S : Nat → Summary}
    (h : fn.blocks.toList.all (fun b => !SEff.allocates (S b.label).effs) = true) :
    noAlloca (fn.chains.map (List.map fun u => (u, ds u, S u))) = true := by
  unfold noAlloca
  refine List.all_eq_true.2 fun p hp => ?_
  obtain ⟨w, hw, rfl⟩ := List.mem_map.1 hp
  obtain ⟨b, -, hch⟩ := Func.chain_of_mem_chains hw
  refine List.all_eq_true.2 fun x hx => ?_
  obtain ⟨v, hv, rfl⟩ := List.mem_map.1 hx
  obtain ⟨b', hb', hl, -⟩ := block_of_chain hch hv
  have hb := List.all_eq_true.1 h b' hb'
  rw [hl] at hb
  exact hb

/-- Whether each edge of function `fn` from block `b` to destination `d` passes the edges' test
`Kernel.edgeOk` at `b`'s conditions `ds b.label` and summary `S b.label` (which reads of the rest
of a path only its first label, `d`). -/
def _root_.MojoProof.LLVM.Func.edgesOkBy (fn : Func) (ds : Nat → List Cond) (S : Nat → Summary) :
    Bool :=
  fn.blocks.toList.all fun b => b.term.dests.all fun d =>
    Kernel.edgeOk fn b.label (ds b.label) (S b.label) [(d, [], default)]

/-- `Kernel.edgesOk` along every list of labels along edges, each label with its conditions and
summary, from `Func.edgesOkBy`. -/
private theorem edgesOk_of_isChain {fn : Func} {ds : Nat → List Cond} {S : Nat → Summary}
    (h : fn.edgesOkBy ds S = true) :
    ∀ {c : List Nat}, c.IsChain fn.Edge → Kernel.edgesOk fn (c.map fun u => (u, ds u, S u)) = true
  | [], _ => rfl
  | [_], _ => rfl
  | u :: v :: c, hc => by
    obtain ⟨huv, hc'⟩ := List.isChain_cons_cons.1 hc
    have ih := edgesOk_of_isChain h hc'
    simp only [List.map_cons] at ih ⊢
    rw [Kernel.edgesOk_cons, ih, Bool.and_true]
    obtain ⟨b, hb⟩ := Option.isSome_iff_exists.1 (isSome_of_edge huv)
    unfold Func.Edge Func.succs at huv
    have hv : v ∈ b.term.dests := by simpa [hb] using huv
    have hl := beq_iff_eq.1 (Array.find?_some (p := fun x : LLVM.Block => x.label == u) hb)
    have hk := List.all_eq_true.1 (List.all_eq_true.1 h b
      (Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb))) v hv
    rw [hl] at hk
    exact hk

/-- **The edges' test at the chains**, for every function `fn`, conditions `ds` and summaries `S`
of its labels that pass `Func.edgesOkBy` (each edge's `Kernel.edgeOk`): every chain, each label
with its conditions and summary, passes `Kernel.edgesOk` (`Kernel.Foot.step_of_edges`' `he`). -/
theorem Func.edgesOk_chains {fn : Func} {ds : Nat → List Cond} {S : Nat → Summary}
    (h : fn.edgesOkBy ds S = true) :
    (fn.chains.map (List.map fun u => (u, ds u, S u))).all (Kernel.edgesOk fn) = true := by
  refine List.all_eq_true.2 fun p hp => ?_
  obtain ⟨w, hw, rfl⟩ := List.mem_map.1 hp
  obtain ⟨b, -, hch⟩ := Func.chain_of_mem_chains hw
  exact edgesOk_of_isChain h hch.isChain.2.1

/-! ## The kernel's safety from its chains' footprint -/

/-- **A kernel safe from its blocks' checks and its chains' footprint** (`Kernel.Safe`), for
every program `prog` and kernel `fn` that is its entry of its name (`hfn`) and passes its check
(`hf`), with module globals of the start's kinds (`hg`), and every conditions `ds` and summaries
`S` of its labels: if the order check accepts `fn` (`hw`), its first block has no `phi` (`h0`),
the block checker accepts each block `b` from its `phiCount` (`coversAt` with the exit of
`SState.exitAt`, both flags off, conditions `ds b.label`, summary `S b.label`; `hb`), each exit
enters after its destination's `phi`s (`he`, `Func.entersAfter`), no block's summary allocates
(`hA`), each edge passes the edges' test (`hE`, `Func.edgesOkBy`), no block that ends in a `ret`
exits by `Exit.phi` in its summary (`hr`) and `Kernel.footOf` gives a footprint `F` of the chains
read on their edges, each label with its conditions and summary (`hF`), then at each launch `L`
of `F`'s launch test (`hL`), with arguments and memory of `F.Pre` (`hP`) and the shared memory
placeable (`hsh`), the kernel is `Kernel.Safe` for every admission: `Kernel.safe_of_edges_ro` at
the chains, its checks by `Func.coversEntry_chains`, `Kernel.treeOk_chains`,
`Func.noAlloca_chains` and `Func.edgesOk_chains`, its guards from `hF`
(`Kernel.Foot.guard_of_foot`), so no premise on runs. -/
theorem Kernel.safe_of_chains {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {ds : Nat → List Cond} {S : Nat → Summary} (hw : fn.forward = true)
    (h0 : ∃ b, fn.blocks[0]? = some b ∧ phiCount fn b.label = 0)
    (hb : ∀ b ∈ fn.blocks.toList, coversAt false prog fn b.label (phiCount fn b.label)
      (fun σ tm => σ.exitAt fn b.label tm) (ds b.label) (S b.label) false = true)
    (he : fn.entersAfter S = true)
    (hA : fn.blocks.toList.all (fun b => !SEff.allocates (S b.label).effs) = true)
    (hE : fn.edgesOkBy ds S = true)
    (hr : fn.blocks.toList.all (fun b =>
      !fn.retAt b.label || !((S b.label).exit matches .phi ..)) = true)
    (hF : Kernel.footOf prog fn ((fn.chains.map (List.map fun u => (u, ds u, S u))).map
      (Kernel.edges fn)) = some F)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hf : fn.check prog.module = .ok ())
    (hg : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) := by
  obtain ⟨b₀, hb₀, hφ⟩ := h0
  have h0' : ∀ b, fn.blocks[0]? = some b → phiCount fn b.label = 0 := fun b hb' => by
    obtain rfl := Option.some.inj (hb'.symm.trans hb₀)
    exact hφ
  have hr' : ((fn.chains.map (List.map fun u => (u, ds u, S u))).all fun p =>
      p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) = true := by
    refine List.all_eq_true.2 fun p hp => ?_
    obtain ⟨w, hw', rfl⟩ := List.mem_map.1 hp
    obtain ⟨b₁, -, hch⟩ := Func.chain_of_mem_chains hw'
    obtain ⟨-, -, v, hv, hrv⟩ := hch.isChain
    obtain ⟨b, hbm, hl, -⟩ := block_of_chain hch (List.mem_of_getLast? hv)
    have h := List.all_eq_true.1 hr b hbm
    rw [hl, hrv] at h
    rw [List.getLast?_map, hv]
    simpa using h
  exact Kernel.safe_of_edges_ro hF (Func.coversEntry_chains hb he h0')
    (Kernel.treeOk_chains hw (Array.getElem?_eq_some_iff.1 hb₀).1 hb) (Func.noAlloca_chains hA)
    (Func.edgesOk_chains hE) hr' hL hP hf hg hfn hsh

/-- **The footprint of one path per block** (meant as `hF` of `Kernel.safe_of_chains` from the
blocks' summaries, docs/proofs/dag.md "Layer 3"), for program `P`, function `fn`, maps `maps`,
labels `dom u` before each label `u` (`Func.doms`), conditions `ds` and summaries `S`:
`Kernel.footWith P fn maps` at one path per block `b`, the labels `dom b.label` then `b.label`,
each with its conditions and summary, read on its edges (`Kernel.edges`). `Kernel.footWith` reads
every block of each path, so a block is read on its own path and again on the path of each block
whose `dom` holds it: on a line of `n` blocks, each the others before it as its `dom`,
`n(n+1)/2` block reads. Each block's effects, branch, obligations and stores are read in the
context of the summaries of `dom b.label`, the guards those labels' branches take to the next
among them or to `b`. No theorem relates it to `Kernel.footOf` at the chains; the one planned
(docs/proofs/dag.md) asks that each block read only registers it or a label of its `dom` defines,
and that the guarded edges, not only their blocks, come before it on every path. -/
def Kernel.footBlocks (P : Program) (fn : Func) (maps : List (Nat × Kernel.Extent))
    (dom : Nat → List Nat) (ds : Nat → List Cond) (S : Nat → Summary) : Option Kernel.Foot :=
  Kernel.footWith P fn maps (fn.blocks.toList.map fun b =>
    Kernel.edges fn ((dom b.label ++ [b.label]).map fun v => (v, ds v, S v)))

/-- **`Kernel.footBlocks` reads each block**, for every program `P`, function `fn`, maps `maps`,
labels `dom`, conditions `ds`, summaries `S`, footprint `F` that `Kernel.footBlocks P fn maps dom
ds S` gives and block `b` of `fn`, at `b`'s path `p` (the labels `dom b.label` then `b.label`, read
on its edges) and the parameters `sc` of `F`'s scalars and words and `Kernel.defArgs fn`:
`Kernel.pathAccs` reads `p`'s accesses, and `Kernel.pathConds`, `Kernel.pathObls` (at `F`'s
buffers) and `Kernel.pathStores` read its branches, obligations and stores at `sc`. The per-block
facts the planned theorem (docs/proofs/dag.md) starts from. -/
theorem Kernel.footBlocks_block {P : Program} {fn : Func} {maps : List (Nat × Kernel.Extent)}
    {dom : Nat → List Nat} {ds : Nat → List Cond} {S : Nat → Summary} {F : Kernel.Foot}
    (hF : Kernel.footBlocks P fn maps dom ds S = some F) {b : LLVM.Block}
    (hb : b ∈ fn.blocks.toList) :
    let p := Kernel.edges fn ((dom b.label ++ [b.label]).map fun v => (v, ds v, S v))
    let sc := F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn
    (Kernel.pathAccs P fn (p.length + 1) maps [] [] p).isSome ∧
      Kernel.pathConds P fn (p.length + 1) sc [] p ∧
      Kernel.pathObls P fn (p.length + 1) sc (F.bufs.map (·.param)) [] p ∧
      Kernel.pathStores P fn (p.length + 1) sc [] p := by
  have hp := List.mem_map_of_mem (f := fun b : LLVM.Block =>
    Kernel.edges fn ((dom b.label ++ [b.label]).map fun v => (v, ds v, S v))) hb
  unfold Kernel.footBlocks Kernel.footWith at hF
  split at hF
  · cases hF
  split at hF
  · cases hF
  rename_i accs hm
  obtain ⟨_, ha⟩ := List.exists_mapM_eq_some_iff.1 ⟨accs, hm⟩ _ hp
  split at hF
  · cases hF
  split at hF
  · cases hF
  dsimp only at hF
  split at hF
  · rename_i hg
    cases hF
    simp only [Bool.and_eq_true, List.all_eq_true] at hg
    exact ⟨Option.isSome_iff_exists.2 ⟨_, ha⟩, hg.1.2 _ hp, (hg.2 _ hp).1, (hg.2 _ hp).2⟩
  · cases hF

/-! ## Where `Kernel.footOf` gives no footprint -/

/-- **A word read at some parameters is read at more**, for every program `P`, function `fn`, fuel,
integers `ia` of the path's start, load flag `ld`, depth `d`, summaries `ctx` and operand `v`: if
each parameter of `sc` below `fn`'s parameter count is one of `sc'`, the width
`Kernel.wordWithAt` gives at the scalars `sc` it gives at `sc'` (it reads `sc` only at a
parameter's register, then the parameter's type). -/
theorem Kernel.wordWithAt_mono {P : Program} {fn : Func} {fuel : Nat} {sc sc' : List Nat}
    {ia : List (Nat × Nat)} {ld : Bool}
    (h : ∀ q, sc.contains q = true → q < fn.params.length → sc'.contains q = true) :
    ∀ {d : Nat} {ctx : List Summary} {v : SVal} {w : Nat},
      Kernel.wordWithAt P fn fuel sc ia ld d ctx v = some w →
        Kernel.wordWithAt P fn fuel sc' ia ld d ctx v = some w := by
  intro d
  induction d with
  | zero => intro ctx v w hw; unfold Kernel.wordWithAt at hw ⊢; exact hw
  | succ d ih =>
    intro ctx v w hw
    unfold Kernel.wordWithAt at hw ⊢
    split at hw
    · exact hw
    rename_i hv
    by_cases h1 : Kernel.isGidx P fn fuel ctx v = true
    · simp only [h1, ↓reduceIte] at hw ⊢; exact hw
    simp only [h1, Bool.false_eq_true, ↓reduceIte] at hw ⊢
    by_cases h2 : Kernel.isGidx32 P fn fuel ctx v = true
    · simp only [h2, ↓reduceIte] at hw ⊢; exact hw
    simp only [h2, Bool.false_eq_true, ↓reduceIte] at hw ⊢
    by_cases h3 : (Kernel.sregOf P fn fuel ctx v).isSome = true
    · simp only [h3, ↓reduceIte] at hw ⊢; exact hw
    simp only [h3, Bool.false_eq_true, ↓reduceIte] at hw ⊢
    rcases hr : Kernel.resolve fuel ctx v with _ | (r | x)
    all_goals simp only [hr] at hw ⊢
    case some.inl =>
      rcases hq : Kernel.paramOf fn r with _ | q
      all_goals simp only [hq] at hw ⊢
      case none => exact hw
      case some =>
        by_cases hc : sc.contains q = true
        · rw [ite_eq_left_of_eq_true _ _ (eq_true hc)] at hw
          rcases hp : fn.params[q]? with _ | ⟨t, a, n⟩
          · simp [hp] at hw
          · rw [ite_eq_left_of_eq_true _ _ (eq_true (h q hc (List.getElem?_eq_some_iff.1 hp).1))]
            simp only [hp] at hw ⊢
            exact hw
        · rw [ite_eq_right_of_eq_false _ _ (eq_false hc)] at hw; cases hw
    all_goals
      rcases hn : Kernel.nodeOf fuel ctx v with _ | ⟨ctx₁, nd⟩
      · simp only [hn] at hw ⊢; exact hw
      simp only [hn] at hw ⊢
      cases nd
      all_goals simp only at hw ⊢
      all_goals first
        | exact hw
        | (split at hw
           · rename_i w₁ ha
             rw [ih ha]; exact hw
           · cases hw)
        | (split at hw
           · rename_i w₁ ha
             simp only [ih ha]
             split at hw
             · rename_i hc
               rw [ite_eq_left_of_eq_true _ _ (eq_true ⟨ih hc.1, ih hc.2⟩)]; exact hw
             · cases hw
           · cases hw)
        | (split at hw
           · rename_i hc
             obtain ⟨c1, c2, c3, c4, ha, hb, c7⟩ := hc
             rw [ite_eq_left_of_eq_true _ _ (eq_true ⟨c1, c2, c3, c4, ih ha, ih hb, c7⟩)]; exact hw
           · cases hw)
        | (split at hw
           · rename_i hc
             rw [ite_eq_left_of_eq_true _ _ (eq_true ⟨ih hc.1, ih hc.2⟩)]; exact hw
           · cases hw)

/-- **A word read at some parameters is read at more**: `Kernel.wordWithAt_mono` with no integer of
the path's start (`Kernel.wordWith`). -/
theorem Kernel.wordWith_mono {P : Program} {fn : Func} {fuel : Nat} {sc sc' : List Nat}
    {ld : Bool} (h : ∀ q, sc.contains q = true → q < fn.params.length → sc'.contains q = true) :
    ∀ {d : Nat} {ctx : List Summary} {v : SVal} {w : Nat},
      Kernel.wordWith P fn fuel sc ld d ctx v = some w →
        Kernel.wordWith P fn fuel sc' ld d ctx v = some w :=
  Kernel.wordWithAt_mono h

/-- **A condition `Kernel.condAtom` reads at some parameters it reads at more**, for every program
`P`, function `fn`, fuel, summaries `ctx` and condition `c`, under `Kernel.wordWith_mono`'s
premise on `sc` and `sc'`. -/
theorem Kernel.condAtom_mono {P : Program} {fn : Func} {fuel : Nat} {sc sc' : List Nat}
    (h : ∀ q, sc.contains q = true → q < fn.params.length → sc'.contains q = true)
    {ctx : List Summary} {c : SVal} (hc : Kernel.condAtom P fn fuel sc ctx c = true) :
    Kernel.condAtom P fn fuel sc' ctx c = true := by
  unfold Kernel.condAtom at hc ⊢
  rw [Bool.or_eq_true] at hc ⊢
  rcases hc with hc | hc
  · left
    rcases hn : Kernel.nodeOf fuel ctx c with _ | ⟨ctx₁, nd⟩
    · simp [hn] at hc
    · simp only [hn] at hc ⊢
      cases nd
      all_goals first
        | (simp only [Bool.and_eq_true, beq_iff_eq] at hc ⊢
           exact ⟨Kernel.wordWith_mono h hc.1, Kernel.wordWith_mono h hc.2⟩)
        | simp at hc
  · right
    simp only [beq_iff_eq] at hc ⊢
    exact Kernel.wordWith_mono h hc

/-- **A condition defined at some parameters is defined at more** (`Kernel.condDef`), for every
program `P`, function `fn`, fuel, summaries `ctx` and condition `c`, under `Kernel.wordWith_mono`'s
premise on `sc` and `sc'`: its atoms by `Kernel.condAtom_mono`. -/
theorem Kernel.condDef_mono {P : Program} {fn : Func} {fuel : Nat} {sc sc' : List Nat}
    (h : ∀ q, sc.contains q = true → q < fn.params.length → sc'.contains q = true)
    {ctx : List Summary} {c : SVal} (hc : Kernel.condDef P fn fuel sc ctx c = true) :
    Kernel.condDef P fn fuel sc' ctx c = true := by
  unfold Kernel.condDef at hc ⊢
  rw [Bool.or_eq_true] at hc ⊢
  rcases hc with hc | hc
  · exact Or.inl (Kernel.condAtom_mono h hc)
  · right
    rcases hn : Kernel.nodeOf fuel ctx c with _ | ⟨ctx₁, nd⟩
    · simp [hn] at hc
    · simp only [hn] at hc ⊢
      cases nd
      all_goals first
        | (simp only [Bool.and_eq_true] at hc ⊢
           exact ⟨⟨Kernel.condAtom_mono h hc.1.1, Kernel.condAtom_mono h hc.1.2⟩,
             Kernel.condAtom_mono h hc.2⟩)
        | simp at hc

/-- **No footprint when `Kernel.condDef` refuses a path's first branch at every parameter**, for
every program `P`, function `fn` and paths `paths`: if a path `(l, ds, S) :: rest` of `paths`
starts with a block whose exit branches on `c` (`Exit.cond` or `Exit.phi`), and `Kernel.condDef` refuses `c` in that
block at the path's fuel (its length and 1) with every parameter of `fn` a scalar
(`List.range fn.params.length`), `Kernel.footOf` gives none: a footprint it gives passes
`Kernel.pathConds` at the parameters of its scalars, its words and `Kernel.defArgs fn`
(`Kernel.footOf_parts`), whose ones below the parameter count `List.range` holds
(`Kernel.condDef_mono`). So one block's check refutes `hF` of `Kernel.safe_of_chains` (a premise
on `Kernel.footOf`, which tries its own maps, `Kernel.footMaps`), whichever scalars and other
paths. The refusal is the reader's, not the run's: the condition may be defined at every run
(vadd_b1024.ll's entry compare is an `i1` at thread 0, `n = 1`). -/
theorem Kernel.footOf_none_of_cond {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {l : Nat} {ds : List Cond} {S : Summary}
    {rest : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: rest ∈ paths) {c : SVal}
    {d e : Nat} (hx : S.exit = .cond c d e ∨ S.exit = .phi c d e)
    (hc : Kernel.condDef P fn (((l, ds, S) :: rest).length + 1) (List.range fn.params.length)
      [S] c = false) :
    Kernel.footOf P fn paths = none := by
  rcases hF : Kernel.footOf P fn paths with _ | F
  · rfl
  obtain ⟨-, -, -, -, -, -, hC, -⟩ := Kernel.footOf_parts hF
  have h1 := List.all_eq_true.1 hC _ hp
  have h2 : Kernel.condDef P fn (((l, ds, S) :: rest).length + 1)
      (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn) [S] c = true := by
    unfold Kernel.pathConds at h1
    rcases hx with hx | hx
    all_goals
      simp only [hx, Bool.and_eq_true] at h1
      exact h1.1
  have h3 := Kernel.condDef_mono (sc' := List.range fn.params.length)
    (fun q _ hq => by simpa using hq) h2
  rw [hc] at h3
  cases h3

end MojoProof.Sym
