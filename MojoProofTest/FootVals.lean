import MojoProofTest.FootObl
import MojoProofTest.FootRun
import MojoProof.Kernels.FootInv

/-!
# vector_addition's block 21 at every start, and its invariant and safety at one launch

The lemmas at vector_addition (`Kernels.vadd`, its footprint `vaddF`) of block 21's operands and
run at every launch of `vaddF`'s launch test, arguments and memory of `vaddF.Pre`, start, thread
and step count, on a memory that keeps the start's blocks for `vaddF` at the thread
(`Kernel.Foot.Keeps` at `(· = k)`, MojoProof/Kernels/FootInv.lean), are in
MojoProofTest/VaddBlocks.lean (`vadd_ptr21`, `vadd_loads21`, `vadd_fadd21`, `vadd_run21`
and `vadd_ret21`); the guards are `Kernel.Foot.guard_of_foot`'s (MojoProof/Kernels/FootGuard.lean,
for every footprint), and MojoProof/Kernels/VaddFoot.lean has the step (`vadd_foot_step`,
`Kernel.Foot.step_of_foot`) and `vadd_safe_tree` (`Kernel.safe_of_foot_ro`). Here:

* first, examples: the earlier statements of the eight deleted lemmas that `vadd_ptr21` and
  `Kernel.Foot.ElemAt.load_at` replaced (each named in its comment), from what remains, and
  `vadd_blocks21_form`, the statement of a deleted lemma on block 21's blocks, which
  `Kernel.Foot.walk_keeps` replaced;
* `vadd_store_out`: the store into the output buffer succeeds on every memory with the caller's
  block but for its bytes (`Kernel.Foot.Pre.store_at`), so after other threads' stores;
  `vadd_load_out`: a load of it gives a defined value on such a memory whose bytes over its extent
  are data (`Kernel.Foot.Pre.load_data`; the output is written, not read); `vadd_store_load_out`:
  so after a store of a float word into it (`vadd_store_data` keeps the data bytes).
* `vadd_entry_kept`: the entry block's nodes and conditions (`vadd_entry_holds`) at a thread's
  entry valuation on the memory after every run of the other threads, which keeps the thread's
  copies (`Grid.start_others_keep`).
* `vadd_ret`: `RetWith.of_tree` at vector_addition's tree: some path is a `RetWith` to every
  predicate of the memory block 21's run gives and of the memory after the entry block, the
  clause of `Kernel.sound_of_paths`'s premise `H` for one thread on such a memory.
* `vadd_H`: `Kernel.Foot.H_of_step` (MojoProof/Kernels/FootInv.lean) at `vadd_foot_step`: the
  three parts of `Kernel.safe_of_tree`'s premise `H` at vector_addition.

At the end, examples at one launch: at the start `run23` (`L23`, count 5) the premises of
`vadd_run21`, `vadd_ret`, `Kernel.Foot.guard_of_foot` and `vadd_entry_kept` hold at threads 4
and 5 on the start's memory, thread 4 exiting the entry block to block 21 and thread 5 to block
22; thread 4's first path and thread 5's paths leave memories that keep the start's blocks at the
threads after them, with the accesses in their traces; `vadd_H`'s invariant holds of the start's
memory, and its final traces are race-free and keep their promises; the entry check refuses the
hand-built path of `MojoProofTest.FootObl.footOf_hand_udiv`; the start at `L23` from
`Kernel.Foot.Pre.start`, and vector_addition is safe there from `vadd_safe_tree`. Last, the earlier
statements of the lemmas restated over `Kernel.Foot.Keeps`, from them, and the bodies of three
deleted vector_addition relations from `Kernel.Foot.Keeps` and `Kernel.Foot.Accs`;
`vadd_obl21`, block 21's conditions passing `Kernel.oblOk` along `[4, 21]`
(`Kernel.footOf_obl_at`); `vadd_ok21`, each operand obligation of block 21 having a value at
every start or being a node `Kernel.total` accepts (`Kernel.Foot.ok_holds`);
`Kernel.Foot.ElemAt.load_ro`'s premise `hro` at `vaddF`, false once its output is also read; and
`vadd_store21`, block 21's stores' values accepted by `Kernel.defV` (`Kernel.footOf_store_at`).
-/

namespace MojoProofTest.FootVals

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels MojoProofTest.Kernel
  MojoProofTest.Foot MojoProofTest.FootObl MojoProofTest.VaddBlocks

-- The 6e041630 form of `vadd_count21`, deleted when `vadd_ptr21` took block 21's pointers, on the
-- start's memory: the bound from `vadd_ptr21`, the count below `2 ^ 31` from `vaddF.Pre`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (n : Nat) (hd : vaddS4.exit.dest (Valuation.entry (c k) n g.mem f)
      (vals (Valuation.entry (c k) n g.mem f) vaddS4.nodes) = some 21) :
    k < Kernel.wordArg args 3 ∧ Kernel.wordArg args 3 < 2 ^ 31 := by
  obtain ⟨_, -, _, -, -, hlt, -⟩ :=
    vadd_ptr21 hL hP h hk hf Kernel.Foot.Keeps.refl n hd (7, true) (by simp)
  have hs : (⟨3, 32, 2 ^ 31⟩ : Kernel.FootScalar) ∈ vaddF.scalars := by
    rw [vaddF_eq.2.1]
    exact List.mem_singleton_self _
  obtain ⟨v, hv, hvb⟩ := hP.scalars _ hs
  refine ⟨hlt, ?_⟩
  simp only [Kernel.wordArg, hv]
  exact hvb

-- `vadd_ptr21` on the start's memory (`Kernel.Foot.Keeps.refl`), at every start.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (n : Nat) (hd : vaddS4.exit.dest (Valuation.entry (c k) n g.mem f)
      (vals (Valuation.entry (c k) n g.mem f) vaddS4.nodes) = some 21) :
    ∀ x ∈ [(2, false), (4, false), (7, true)], ∃ e ∈ vaddF.bufs, ∃ cb,
      (if x.2 then e.writes else e.reads) = true ∧
      Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb ∧ k < Kernel.wordArg args 3 ∧
      (SVal.node x.1).eval ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).1
        (vals ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).1
          ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) =
        .ok (.ptr ⟨cb, ((k * 4 : Nat) : Int)⟩) :=
  vadd_ptr21 hL hP h hk hf Kernel.Foot.Keeps.refl n hd

-- The 413cd32d form of `vadd_shape21`, deleted when `vadd_ptr21` took block 21's pointers
-- (`Kernel.Foot.acc_ptr` reads the shape), from `Kernel.Foot.Pre.start_shape` and
-- `Kernel.lastWith_sameShape`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    (k : Nat) (f : Frame) {M : Mem}
    (hM : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M) (n : Nat) :
    ∀ e ∈ vaddF.bufs, ∃ cb, Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb ∧
      m.SameShape (· = cb)
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1.mem := by
  intro e he
  obtain ⟨cb, hc, ⟨x, hx, -⟩, -⟩ := hP.bufs e he
  obtain ⟨bs, hMb, -⟩ := hM.2 e he cb hc x (Grid.start_blocks h hx)
  have hs : m.SameShape (· = cb) (Valuation.entry (c k) n M f).mem := by
    rintro b rfl
    rw [Kernel.Foot.Pre.start_shape hP he hc h b rfl, Grid.start_blocks h hx]
    show _ = (M.blocks b).map Block.shape
    rw [hMb]
    rfl
  exact ⟨cb, hc, Kernel.lastWith_sameShape (V := Valuation.entry (c k) n M f) hs false 4 vaddS4
    [vaddB21] (by decide +kernel) (by decide +kernel)⟩

-- The 413cd32d form of `vadd_bases21`, deleted with it, from `Kernel.Foot.Pre.root_val`
-- (`Kernel.bufBase` reads the bases, no cast's nodes).
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x)
    (n : Nat) : ∀ i ∈ [0, 1, 2], ∃ cb, Kernel.argBlock Kernels.vadd.fn_0 args (2 - i) = some cb ∧
      (SVal.reg (6 + 2 * i)).eval
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
          ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) =
        .ok (.ptr ⟨cb, 0⟩) := by
  intro i hi
  have key : ∀ i ∈ [0, 1, 2], Kernel.bufBase Kernels.vadd.prog.layout Kernels.vadd.fn_0 2
      (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.reg (6 + 2 * i)) =
        some (2 - i) ∧ ∃ e ∈ vaddF.bufs, e.param = 2 - i := by
    decide +kernel
  obtain ⟨hb, e, he, hep⟩ := key i hi
  obtain ⟨cb, hcb, -⟩ := hP.bufs e he
  rw [hep] at hcb
  exact ⟨cb, hcb, Kernel.Foot.Pre.root_val hP h hk hf hM n vadd_path2_phi (by decide +kernel) hb
    hcb⟩

-- The 413cd32d form of `vadd_count21`, at every memory `M` (`vadd_ptr21` asks
-- `Kernel.Foot.Keeps`), from `Kernel.Foot.Pre.taken_lt`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (n : Nat) (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    k < Kernel.wordArg args 3 ∧ Kernel.wordArg args 3 < 2 ^ 31 := by
  obtain ⟨hn, hPr, hfn, hE, hr, -⟩ := vadd_start_thread hP h hk hf n
  have hx1 : ∀ b ∈ [(4, vaddD4, vaddS4)], ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
    vadd_path2_phi b (by rw [List.mem_singleton.1 hb]; exact List.mem_cons_self)
  have hs : (⟨3, 32, 2 ^ 31⟩ : Kernel.FootScalar) ∈ vaddF.scalars := by
    rw [vaddF_eq.2.1]
    exact List.mem_singleton_self _
  have hkg : ((Kernel.keyOf 2 (([(4, vaddD4, vaddS4)].map (·.2.2)).reverse) (.node 14)).bind
      fun kk => Kernel.guardCount Kernels.vadd.fn_0 2 kk
        (([(4, vaddD4, vaddS4)].map (·.2.2)).reverse, .node 15, true)) = some (3, 32) := by
    decide +kernel
  obtain ⟨kk, hky, hg⟩ := Option.bind_eq_some_iff.1 hkg
  have hgx : Kernel.isGidxAny Kernels.vadd.prog Kernels.vadd.fn_0 2
      (([(4, vaddD4, vaddS4)].map (·.2.2)).reverse) (.node 14) = true := by
    decide +kernel
  have hy := fun w => Kernel.isGidxAny_eval (fuel := 2) (V := Valuation.entry (c k) n M f)
    (w := w) vaddF_of hL hn hx1 hgx hPr hfn hE
  have hlt := Kernel.Foot.Pre.taken_lt (fuel := 2) (l := 4) (ds := vaddD4) (S := vaddS4)
    (ps := []) (ps₁ := []) (ps₂ := []) (V := Valuation.entry (c k) n M f) (l' := 21)
    (i := Kernel.cellOf Kernels.vadd.fn_0 L k) vaddF_of hP hx1 (List.prefix_refl _)
    (List.prefix_refl _) hky hy hg
    (show Kernel.taken vaddS4.exit (some 21) = some (.node 15, true) by decide +kernel) hd hs hr
  rw [Kernels.vadd_cell, id_eq] at hlt
  refine ⟨hlt, ?_⟩
  obtain ⟨v, hv, hvb⟩ := hP.scalars _ hs
  simp only [Kernel.wordArg, hv]
  exact hvb

-- The 413cd32d form of `vadd_index21`, at every memory `M`: the bound as in `vadd_count21`'s form
-- above (`Kernel.Foot.Pre.taken_lt`), the value from `Kernel.indexKey_val`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (n : Nat) (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    (SVal.node 1).eval ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
          ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) =
        .ok (.bits 64 (BitVec.ofNat 64 k)) ∧ k < 2 ^ 31 := by
  obtain ⟨hn, hPr, hfn, hE, hr, -⟩ := vadd_start_thread hP h hk hf n
  have hx1 : ∀ b ∈ [(4, vaddD4, vaddS4)], ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
    vadd_path2_phi b (by rw [List.mem_singleton.1 hb]; exact List.mem_cons_self)
  have hs : (⟨3, 32, 2 ^ 31⟩ : Kernel.FootScalar) ∈ vaddF.scalars := by
    rw [vaddF_eq.2.1]
    exact List.mem_singleton_self _
  have hkg : ((Kernel.keyOf 2 (([(4, vaddD4, vaddS4)].map (·.2.2)).reverse) (.node 14)).bind
      fun kk => Kernel.guardCount Kernels.vadd.fn_0 2 kk
        (([(4, vaddD4, vaddS4)].map (·.2.2)).reverse, .node 15, true)) = some (3, 32) := by
    decide +kernel
  obtain ⟨kk, hky, hg⟩ := Option.bind_eq_some_iff.1 hkg
  have hgx : Kernel.isGidxAny Kernels.vadd.prog Kernels.vadd.fn_0 2
      (([(4, vaddD4, vaddS4)].map (·.2.2)).reverse) (.node 14) = true := by
    decide +kernel
  have hy := fun w => Kernel.isGidxAny_eval (fuel := 2) (V := Valuation.entry (c k) n M f)
    (w := w) vaddF_of hL hn hx1 hgx hPr hfn hE
  have hlt := Kernel.Foot.Pre.taken_lt (fuel := 2) (l := 4) (ds := vaddD4) (S := vaddS4)
    (ps := []) (ps₁ := []) (ps₂ := []) (V := Valuation.entry (c k) n M f) (l' := 21)
    (i := Kernel.cellOf Kernels.vadd.fn_0 L k) vaddF_of hP hx1 (List.prefix_refl _)
    (List.prefix_refl _) hky hy hg
    (show Kernel.taken vaddS4.exit (some 21) = some (.node 15, true) by decide +kernel) hd hs hr
  rw [Kernels.vadd_cell, id_eq] at hlt
  obtain ⟨v, hv, hvb⟩ := hP.scalars _ hs
  have h31 : Kernel.wordArg args 3 < 2 ^ 31 := by
    simp only [Kernel.wordArg, hv]
    exact hvb
  have hk31 : k < 2 ^ 31 := lt_trans hlt h31
  have hkey : (Kernel.indexKey Kernels.vadd.prog Kernels.vadd.fn_0 2
      (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.node 1)).map (·.2) =
        some (some 32) := by decide +kernel
  obtain ⟨⟨kk', tw⟩, hkey, htw⟩ := Option.map_eq_some_iff.1 hkey
  obtain ⟨b, hb, hb'⟩ := Kernel.indexKey_val (V := Valuation.entry (c k) n M f) (ds := vaddD4)
    vaddF_of hL hn vadd_path2_phi (by decide +kernel) hkey hPr hfn hE
  rw [Kernels.vadd_cell, id_eq] at hb'
  rw [hb, hb' (fun t ht => by cases htw; cases ht; exact hk31)]
  exact ⟨rfl, hk31⟩

-- The 413cd32d form of `vadd_gep_at`, deleted with `vadd_gep21`, from
-- `Kernel.Foot.Pre.gep_node`.
example {args : List Val} {m : Mem} {V : Valuation}
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    {e : Kernel.FootBuf} (he : e ∈ vaddF.bufs) {cb : Nat}
    (hcb : Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb)
    (hPr : V.ctx.prog = Kernels.vadd.prog) (hfn : V.fn = Kernels.vadd.fn_0)
    {vs : List (Except Fault Val)} {pc : Nat} {base idx : SVal} {dst : Option Nat}
    {fl : GepFlags} {pv : Value} {ix : TValue} {md : List (String × Nat)}
    (hst : Kernels.vadd.fn_0.stmtAt 21 pc =
      some ⟨dst, .gep fl (.fp .float) (.mk (.ptr 0) pv) [ix], md⟩)
    {k : Nat} (hk : k < Kernel.wordArg args 3) (h31 : k < 2 ^ 31)
    (hi : idx.eval V vs = .ok (.bits 64 (BitVec.ofNat 64 k)))
    (hb : base.eval V vs = .ok (.ptr ⟨cb, 0⟩)) (hM : m.SameShape (· = cb) V.mem) :
    (SNode.gep 21 pc base idx).eval V vs = .ok (.ptr ⟨cb, ((k * 4 : Nat) : Int)⟩) := by
  have hx : e.extent = .mul (.word 3) (.const 4) ∧ e.space = 0 := by
    have he' := he
    rw [vaddF_eq.1] at he'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
    rcases he' with rfl | rfl | rfl <;> exact ⟨rfl, rfl⟩
  have hst' : Kernels.vadd.fn_0.stmtAt 21 pc =
      some ⟨dst, .gep fl (.fp .float) (.mk (.ptr e.space) pv) [ix], md⟩ := by
    rw [hx.2]
    exact hst
  have hsz : Kernels.vadd.prog.layout.size (.fp .float) = 4 := by decide +kernel
  have hg := Kernel.Foot.Pre.gep_node (P := Kernels.vadd.prog) (src := .fp .float)
    (cnt := .word 3) hP he (by rw [hsz]; exact hx.1) (by rw [hsz]; decide) (.inl hx.2)
    (by rw [hx.2]; decide +kernel) hk (by omega) hfn hPr hst' hi hcb hb hM
  rw [hsz] at hg
  exact hg

-- The 413cd32d form of `vadd_gep21`, deleted when `vadd_ptr21` took block 21's pointers: the
-- bound from `vadd_ptr21`, the index from `Kernel.indexKey_val`, the base from
-- `Kernel.Foot.Pre.base_val`, the shape from `Kernel.lastWith_sameShape`, the node from
-- `Kernel.Foot.Pre.gep_node`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M) (n : Nat)
    (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    ∀ x ∈ [(7, 0), (4, 1), (2, 2)], ∃ cb,
      Kernel.argBlock Kernels.vadd.fn_0 args (2 - x.2) = some cb ∧
      vaddB21.2.2.nodes[x.1]? = some (.gep 21 x.1 (.reg (6 + 2 * x.2)) (.node 1)) ∧
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)[x.1]? =
        some (.ok (.ptr ⟨cb, ((k * 4 : Nat) : Int)⟩)) := by
  intro x hx
  obtain ⟨hn, hPr, hfn, hE, -⟩ := vadd_start_thread hP h hk hf n
  obtain ⟨k1, k2, -⟩ :=
    Valuation.lastWith_k false (Valuation.entry (c k) n M f) 4 vaddS4 [vaddB21]
  obtain ⟨_, -, _, -, -, hlt, -⟩ := vadd_ptr21 hL hP h hk hf hM n hd (7, true) (by simp)
  have hs : (⟨3, 32, 2 ^ 31⟩ : Kernel.FootScalar) ∈ vaddF.scalars := by
    rw [vaddF_eq.2.1]
    exact List.mem_singleton_self _
  obtain ⟨v, hv, hvb⟩ := hP.scalars _ hs
  have h31 : Kernel.wordArg args 3 < 2 ^ 31 := by
    simp only [Kernel.wordArg, hv]
    exact hvb
  have hk31 : k < 2 ^ 31 := lt_trans hlt h31
  have hkey : (Kernel.indexKey Kernels.vadd.prog Kernels.vadd.fn_0 2
      (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.node 1)).map (·.2) =
        some (some 32) := by decide +kernel
  obtain ⟨⟨kk, tw⟩, hkey, htw⟩ := Option.map_eq_some_iff.1 hkey
  obtain ⟨b, hi, hb'⟩ := Kernel.indexKey_val (V := Valuation.entry (c k) n M f) (ds := vaddD4)
    vaddF_of hL hn vadd_path2_phi (by decide +kernel) hkey hPr hfn hE
  rw [Kernels.vadd_cell, id_eq] at hb'
  rw [hb' (fun t ht => by cases htw; cases ht; exact hk31)] at hi
  have key : ∀ x ∈ [(7, 0), (4, 1), (2, 2)],
      vaddB21.2.2.nodes[x.1]? = some (.gep 21 x.1 (.reg (6 + 2 * x.2)) (.node 1)) ∧
      x.2 ∈ [0, 1, 2] ∧ ∃ e ∈ vaddF.bufs, e.param = 2 - x.2 := by
    decide +kernel
  obtain ⟨hnd, hi3, e, he, hep⟩ := key x hx
  have hbp : ∀ i ∈ [0, 1, 2], Kernel.bufParam Kernels.vadd.prog.layout Kernels.vadd.fn_0 2
      (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.reg (6 + 2 * i)) =
        some (2 - i) := by
    decide +kernel
  obtain ⟨cb, hcb, ⟨y, hy, -⟩, -⟩ := hP.bufs e he
  have hcb' : Kernel.argBlock Kernels.vadd.fn_0 args (2 - x.2) = some cb := by
    rw [← hep]
    exact hcb
  have hbase := Kernel.Foot.Pre.base_val hP h hk hf (hM.1 k rfl) n vadd_path2_phi
    (by decide +kernel) (hbp x.2 hi3) hcb' (Kernel.Foot.Pre.block_ne hP he hcb)
    (by decide +kernel) (by decide +kernel) (Kernel.Foot.Keeps.space hP h hM he hcb)
  obtain ⟨bs, hMb, -⟩ := hM.2 e he cb hcb y (Grid.start_blocks h hy)
  have hs0 : m.SameShape (· = cb) (Valuation.entry (c k) n M f).mem := by
    rintro b rfl
    rw [Kernel.Foot.Pre.start_shape hP he hcb h b rfl, Grid.start_blocks h hy]
    show _ = (M.blocks b).map Block.shape
    rw [hMb]
    rfl
  have hMs := Kernel.lastWith_sameShape (V := Valuation.entry (c k) n M f) hs0 false 4 vaddS4
    [vaddB21] (by decide +kernel) (by decide +kernel)
  obtain ⟨dst, fl, pv, ix, md, hst⟩ : ∃ dst fl pv ix md, Kernels.vadd.fn_0.stmtAt 21 x.1 =
      some ⟨dst, .gep fl (.fp .float) (.mk (.ptr 0) pv) [ix], md⟩ := by
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl | rfl <;> exact ⟨_, _, _, _, _, rfl⟩
  have hx' : e.extent = .mul (.word 3) (.const 4) ∧ e.space = 0 := by
    have he' := he
    rw [vaddF_eq.1] at he'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
    rcases he' with rfl | rfl | rfl <;> exact ⟨rfl, rfl⟩
  have hst' : Kernels.vadd.fn_0.stmtAt 21 x.1 =
      some ⟨dst, .gep fl (.fp .float) (.mk (.ptr e.space) pv) [ix], md⟩ := by
    rw [hx'.2]
    exact hst
  have hsz : Kernels.vadd.prog.layout.size (.fp .float) = 4 := by decide +kernel
  have hg := Kernel.Foot.Pre.gep_node (P := Kernels.vadd.prog) (src := .fp .float)
    (cnt := .word 3) hP he (by rw [hsz]; exact hx'.1) (by rw [hsz]; decide) (.inl hx'.2)
    (by rw [hx'.2]; decide +kernel) hlt (by omega) (by rw [k2]; exact hfn)
    (by rw [k1]; exact hPr) hst' hi hcb hbase hMs
  rw [hsz] at hg
  have hord : Kernel.ordered vaddB21.2.2 = true := by decide +kernel
  have hv := Kernel.vals_ordered
    (V := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1)
    (S := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2) hord hnd
  rw [hg] at hv
  exact ⟨cb, hcb', hnd, hv⟩

-- The 413cd32d form of `vadd_load_at`, deleted when `Kernel.Foot.ElemAt.load_at` took block
-- 21's loads, from `Kernel.Foot.Pre.load_data` at the element size 4 and `F.Pre`'s field `data`.
example {args : List Val} {m : Mem} {V : Valuation}
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    {e : Kernel.FootBuf} (he : e ∈ vaddF.bufs) (hr : e.reads = true) {cb : Nat}
    (hcb : Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb)
    (hPr : V.ctx.prog = Kernels.vadd.prog) (hfn : V.fn = Kernels.vadd.fn_0)
    (hM : V.mem.blocks cb = m.blocks cb) {vs : List (Except Fault Val)} {pc : Nat} {p : SVal}
    {dst : Option Nat} {vol : Bool} {pv : Value} {md : List (String × Nat)}
    (hst : Kernels.vadd.fn_0.stmtAt 21 pc =
      some ⟨dst, .load vol (.fp .float) (.mk (.ptr 0) pv) (some 4), md⟩)
    {k : Nat} (hk : k < Kernel.wordArg args 3)
    (hp : p.eval V vs = .ok (.ptr ⟨cb, ((k * 4 : Nat) : Int)⟩)) :
    ∃ b : BitVec 32, (SNode.load 21 pc p).eval V vs = .ok (.bits 32 b) := by
  have hx : e.extent = .mul (.word 3) (.const 4) ∧ e.space = 0 ∧ e.align = 4 := by
    have he' := he
    rw [vaddF_eq.1] at he'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
    rcases he' with rfl | rfl | rfl <;> exact ⟨rfl, rfl, rfl⟩
  have hal : Kernels.vadd.prog.layout.alignOf (some 4) (.fp .float) = 4 := by decide +kernel
  obtain ⟨c₃, hc₃, blk, hb, hdat⟩ := hP.data e he hr
  rw [hcb] at hc₃
  cases hc₃
  rw [hx.1] at hdat
  obtain ⟨v, hl, hd⟩ := Kernel.Foot.Pre.load_data (t := .fp .float) (cnt := .word 3) (A := 4) hP
    he hx.1 (by decide) (by decide +kernel) (by decide) (.inl hx.2.1) (by rw [hx.2.2])
    (Nat.dvd_refl 4) hk hcb (fun x hx' => ⟨x.bytes, by rw [hM, hx']⟩)
    ⟨blk, by rw [hM]; exact hb, hdat⟩ V.ctx.who
  rw [hx.2.1] at hl
  obtain ⟨b, rfl⟩ := Kernel.load_fp_bits hl hd
  exact ⟨b, SNode.eval_load_at hfn hPr hst hp (by rw [hal]; exact hl) (by simp [Val.defined])⟩

-- The 413cd32d form of `Kernel.Foot.Pre.load_at` (MojoProof/Kernels/FootVals.lean), deleted when
-- `Kernel.Foot.ElemAt.load_at` took its place, from `Kernel.Foot.Pre.load_data` at the element
-- size `l.size t` and `F.Pre`'s field `data`.
example {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    (hr : e.reads = true) {q : Nat} {t : Ty} (hx : e.extent = .mul (.word q) (.const (l.size t)))
    (ht : Kernel.dataTy t = true) (hs : 0 < l.size t) (hsp : e.space = 0 ∨ e.space = 1)
    {A : Nat} (hA : A ∣ e.align) (hAs : A ∣ l.size t) {n : Nat}
    (hn : n < Kernel.wordArg args q) {c : Nat} (hc : Kernel.argBlock fn args e.param = some c)
    {M : Mem} (hM : M.blocks c = m.blocks c) (w : Who) :
    ∃ v, M.load l w e.space t ⟨c, ((n * l.size t : Nat) : Int)⟩ (some A) = .ok v ∧
      v.defined = true := by
  obtain ⟨c₃, hc₃, blk, hb, hdat⟩ := h.data e he hr
  rw [hc] at hc₃
  cases hc₃
  rw [hx] at hdat
  exact Kernel.Foot.Pre.load_data h he hx ht (l.stored_le_size t) hs hsp hA hAs hn hc
    (fun x hx' => ⟨x.bytes, by rw [hM, hx']⟩) ⟨blk, by rw [hM]; exact hb, hdat⟩ w

/-- `vadd_blocks21`'s statement, deleted from the library when `vadd_loads21` and `vadd_run21`
took their memories from `Kernel.Foot.walk_keeps` (every footprint): at every valuation `V`,
block 21's entry memory along `[4, 21]` of vector_addition has the blocks of `V`'s memory, the
entry block's effects being loads (`Valuation.intoWith_mem`, `Valuation.after_loads_blocks`).
One program, every valuation; no premise. -/
theorem vadd_blocks21_form (V : Valuation) :
    (V.lastWith false 4 vaddS4 [vaddB21]).1.mem.blocks = V.mem.blocks :=
  (congrArg Mem.blocks (Valuation.intoWith_mem false _ 4 vaddS4)).trans
    (Valuation.after_loads_blocks (by decide +kernel))

-- The 6e041630 form, on the start's memory and at the caller's buffers' blocks.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    (k : Nat) (f : Frame) (n : Nat) :
    ∀ e ∈ vaddF.bufs, ∃ cb, Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb ∧
      ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).1.mem.blocks cb =
        m.blocks cb := by
  intro e he
  obtain ⟨cb, hc, ⟨blk, hb, -⟩, -⟩ := hP.bufs e he
  refine ⟨cb, hc, ?_⟩
  rw [vadd_blocks21_form, hb]
  exact Grid.start_blocks h hb

-- The 6e041630 form, on the start's memory.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (n : Nat) (hd : vaddS4.exit.dest (Valuation.entry (c k) n g.mem f)
      (vals (Valuation.entry (c k) n g.mem f) vaddS4.nodes) = some 21) :
    ∀ x ∈ [(3, 2, 0), (5, 4, 1)], ∃ b : BitVec 32,
      vaddB21.2.2.nodes[x.1]? = some (.load 21 x.1 (.node x.2.1)) ∧
      (vals ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)[x.1]? =
        some (.ok (.bits 32 b)) :=
  vadd_loads21 hL hP h hk hf Kernel.Foot.Keeps.refl n hd

-- The 6e041630 form, on the start's memory.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (n : Nat) (hd : vaddS4.exit.dest (Valuation.entry (c k) n g.mem f)
      (vals (Valuation.entry (c k) n g.mem f) vaddS4.nodes) = some 21) :
    ∃ r : BitVec 32,
      vaddB21.2.2.nodes[6]? = some (.fbin .fadd { contract := true } .float 6 (.node 3) (.node 5)) ∧
      (vals ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)[6]? =
        some (.ok (.bits 32 r)) :=
  vadd_fadd21 hL hP h hk hf Kernel.Foot.Keeps.refl n hd

/-- **vector_addition's store into its output on other bytes**: at every arguments and memory
`m` of `vaddF.Pre`, block `cb` that parameter 2's argument names, memory `M` whose block `cb` is
`m`'s but for its bytes (a memory after other threads' stores into the output), element
`i < Kernel.wordArg args 3` (the count's word), thread `who` and 32-bit word `r`, the store of `r`
as a `float` by `who` through the generic space at byte `4 i` of `cb` with alignment 4 succeeds:
`Kernel.Foot.Pre.store_at` at the output buffer of `vaddF`, the store of block 21 (statement 8).
A test of the lemma at one footprint, every launch. -/
theorem vadd_store_out {args : List Val} {m : Mem}
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m) {cb : Nat}
    (hcb : Kernel.argBlock Kernels.vadd.fn_0 args 2 = some cb) {M : Mem}
    (hM : ∀ x, m.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs })
    {i : Nat} (hi : i < Kernel.wordArg args 3) (who : Who) (r : BitVec 32) :
    ∃ M', M.store Kernels.vadd.prog.layout who 0 (.fp .float) (.bits 32 r)
      ⟨cb, ((i * 4 : Nat) : Int)⟩ (some 4) = .ok M' := by
  obtain ⟨e, he, hep, hw⟩ : ∃ e ∈ vaddF.bufs, e.param = 2 ∧ e.writes = true := by decide +kernel
  have hx : e.extent = .mul (.word 3) (.const 4) ∧ e.space = 0 ∧ e.align = 4 := by
    have he' := he
    rw [vaddF_eq.1] at he'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
    rcases he' with rfl | rfl | rfl <;> exact ⟨rfl, rfl, rfl⟩
  have hs := Kernel.Foot.Pre.store_at (t := .fp .float) (cnt := .word 3) (A := 4) hP he hw hx.1
    (by decide +kernel) (by decide) (.inl hx.2.1) (by rw [hx.2.2]) (Nat.dvd_refl 4)
    hi (by rw [hep]; exact hcb) hM who (v := .bits 32 r) (by simp only [Layout.encode]; simp; rfl)
  rw [hx.2.1] at hs
  exact hs

/-- **A load of vector_addition's output buffer on data bytes**: at every arguments and memory
`m` of `vaddF.Pre`, block `cb` that parameter 2's argument names, memory `M` whose block `cb` is
`m`'s but for its bytes and whose bytes over the output's extent are data (`Mem.DataBytes`, as
after stores of defined floats into it), element `i < Kernel.wordArg args 3` and thread `who`,
the load of a `float` by `who` through the generic space at byte `4 i` of `cb` with alignment 4
gives a defined value: `Kernel.Foot.Pre.load_data` at the output buffer of `vaddF`, which is
written and not read, so `Kernel.Foot.ElemAt.load_at` does not apply to it. A test of the lemma at
one footprint, every launch. -/
theorem vadd_load_out {args : List Val} {m : Mem}
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m) {cb : Nat}
    (hcb : Kernel.argBlock Kernels.vadd.fn_0 args 2 = some cb) {M : Mem}
    (hM : ∀ x, m.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs })
    (hD : M.DataBytes cb (Kernel.wordArg args 3 * 4)) {i : Nat}
    (hi : i < Kernel.wordArg args 3) (who : Who) :
    ∃ v, M.load Kernels.vadd.prog.layout who 0 (.fp .float) ⟨cb, ((i * 4 : Nat) : Int)⟩
      (some 4) = .ok v ∧ v.defined = true := by
  obtain ⟨e, he, hep, hw, hr⟩ : ∃ e ∈ vaddF.bufs, e.param = 2 ∧ e.writes = true ∧
      e.reads = false := by decide +kernel
  have hx : e.extent = .mul (.word 3) (.const 4) ∧ e.space = 0 ∧ e.align = 4 := by
    have he' := he
    rw [vaddF_eq.1] at he'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
    rcases he' with rfl | rfl | rfl <;> exact ⟨rfl, rfl, rfl⟩
  have hl := Kernel.Foot.Pre.load_data (t := .fp .float) (cnt := .word 3) (A := 4) hP he hx.1
    (by decide) (by decide +kernel) (by decide) (.inl hx.2.1) (by rw [hx.2.2]) (Nat.dvd_refl 4)
    hi (by rw [hep]; exact hcb) hM hD who
  rw [hx.2.1] at hl
  exact hl

/-- **A load of vector_addition's output buffer after a store into it**: at every arguments and
memory `m` of `vaddF.Pre`, block `cb` that parameter 2's argument names, memory `M` whose block
`cb` is `m`'s but for its bytes and whose bytes over the output's extent are data, elements `i`
and `j` below `Kernel.wordArg args 3`, threads `who` and `who'` and 32-bit word `r`, if the store
of `r` as a `float` by `who` at byte `4 j` of `cb` gives `M'`, the load of a `float` by `who'` at
byte `4 i` of `cb` from `M'` gives a defined value: the store keeps the data bytes
(`vadd_store_data`, `Mem.store_dataBytes`) and puts bytes into `cb` only (`Mem.store_inv`), so
`vadd_load_out` applies at `M'`. The chain a buffer both read and written needs, at one footprint:
`hD` along the stores of words. -/
theorem vadd_store_load_out {args : List Val} {m : Mem}
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m) {cb : Nat}
    (hcb : Kernel.argBlock Kernels.vadd.fn_0 args 2 = some cb) {M M' : Mem}
    (hM : ∀ x, m.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs })
    (hD : M.DataBytes cb (Kernel.wordArg args 3 * 4)) {i j : Nat}
    (hi : i < Kernel.wordArg args 3) (who who' : Who) (r : BitVec 32)
    (hs : M.store Kernels.vadd.prog.layout who 0 (.fp .float) (.bits 32 r)
      ⟨cb, ((j * 4 : Nat) : Int)⟩ (some 4) = .ok M') :
    ∃ v, M'.load Kernels.vadd.prog.layout who' 0 (.fp .float) ⟨cb, ((i * 4 : Nat) : Int)⟩
      (some 4) = .ok v ∧ v.defined = true := by
  have hM' : ∀ x, m.blocks cb = some x → ∃ bs, M'.blocks cb = some { x with bytes := bs } := by
    intro x hx
    obtain ⟨bs, hb⟩ := hM x hx
    obtain ⟨blk, bs', hc, -, -, rfl⟩ := Mem.store_inv hs
    have hb' : M.blocks cb = some blk := (Mem.check_inv hc).1
    rw [hb] at hb'
    cases hb'
    exact ⟨_, by simp [Mem.log, Mem.set]; rfl⟩
  exact vadd_load_out hP hcb hM' (vadd_store_data.2 hs hD) hi who'

-- The 6e041630 form, on the start's memory.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (n : Nat) (hd : vaddS4.exit.dest (Valuation.entry (c k) n g.mem f)
      (vals (Valuation.entry (c k) n g.mem f) vaddS4.nodes) = some 21) :
    ∃ me, SEff.run ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)
      ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).2.2.effs = .ok me :=
  vadd_run21 hL hP h hk hf Kernel.Foot.Keeps.refl n hd

-- The 6e041630 form, on the start's memory.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (n : Nat) {Q : Mem → Prop}
    (hQ : ∀ me, SEff.run ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)
      ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).2.2.effs = .ok me →
      Q me) :
    ∀ l ds S q, (l, ds, S) :: q = Kernels.vadd.paths.head! →
      WalkWith false (Valuation.entry (c k) n g.mem f) ((l, ds, S) :: q) →
      ((Valuation.entry (c k) n g.mem f).lastWith false l S q).2.2.exit = .ret →
      ∃ me, SEff.run ((Valuation.entry (c k) n g.mem f).lastWith false l S q).1
        (vals ((Valuation.entry (c k) n g.mem f).lastWith false l S q).1
          ((Valuation.entry (c k) n g.mem f).lastWith false l S q).2.2.nodes)
        ((Valuation.entry (c k) n g.mem f).lastWith false l S q).2.2.effs = .ok me ∧ Q me :=
  vadd_ret21 hL hP h hk hf Kernel.Foot.Keeps.refl n hQ

/-- **vector_addition's entry block after the other threads' runs**: at every launch of `vaddF`'s
launch test, arguments and memory of `vaddF.Pre`, address choice and oracle whose start gives
`(g, c)`, thread `k` of `g` with frame `f`, grid `g₂` reached from `g` by steps and collective
completions of threads other than `k` (`Grid.advance`, `Grid.fire`), and step count `n`: at
thread `k`'s entry valuation on `g₂`'s memory, each of the entry block's 16 nodes has its value
in the block's node values and each of the 18 conditions `vaddD4` of the paths' first block holds
(`vadd_entry_holds`; `g₂`'s memory has the start's blocks thread `k` owns, its copies among them,
`Grid.start_others_keep`). One program, every launch. -/
theorem vadd_entry_kept {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g g₂ : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (hs : Relation.ReflTransGen (fun a a' => ∃ j, j ≠ k ∧
      (a.advance c j = .ok (some a') ∨ a.fire L c j = .ok (some a'))) g g₂)
    (n : Nat) :
    (∀ j < vaddS4.nodes.length,
      ∃ v, (vals (Valuation.entry (c k) n g₂.mem f) vaddS4.nodes)[j]? = some (.ok v)) ∧
    ∀ d ∈ vaddD4, d.Holds (Valuation.entry (c k) n g₂.mem f)
      (vals (Valuation.entry (c k) n g₂.mem f) vaddS4.nodes) :=
  vadd_entry_holds hL hP h hk hf (fun _ _ hx ho => Grid.start_others_keep h .refl hs hx ho) n

-- The 6e041630 form of the deleted `vadd_guard`, on the start's memory, from
-- `Kernel.Foot.guard_of_foot`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (n : Nat) :
    ∀ p ∈ Kernels.vadd.paths, PathGuard false (Valuation.entry (c k) n g.mem f) p :=
  Kernel.Foot.guard_of_foot vaddF_of (by decide +kernel) (by decide +kernel)
    hL hP rfl _ _ _ _ h _ hk _ _ Kernel.Foot.Keeps.refl hf n

/-- **A path of vector_addition to `ret`, at every start**: at every launch of `vaddF`'s launch
test, arguments and memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory
`M` of `Kernel.Foot.Keeps` at `(· = k)`, step count `n` and predicate `Q` on memories that holds of
every memory block 21's effects leave at its entry valuation along `[4, 21]` (`hQ`, as in
`vadd_ret21`) and of the memory after the entry block (`hQ'`: there `[4, 22, 31]` returns, blocks 22
and 31 having no effects), some path of `Kernels.vadd.paths` is a `RetWith false` from thread `k`'s
entry valuation on `M` to `Q`: `RetWith.of_tree` at the tree `Kernels.vadd.paths` (`pathTree`), with
`hG` by `Kernel.Foot.guard_of_foot` and `hE` by `vadd_ret21` on the first path and the memory
after the entry block on the second (`Valuation.intoWith_mem`, `Valuation.after_mem`). The clause of
`Kernel.sound_of_paths`'s premise `H` for thread `k` on every memory of `Kernel.Foot.Keeps` at
`(· = k)`; that each memory of an invariant after the threads before `k` is one is
`Kernel.Foot.Keeps.path`'s. One program, every launch. -/
theorem vadd_ret {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M) (n : Nat)
    {Q : Mem → Prop}
    (hQ : ∀ me, SEff.run ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)
      ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.effs = .ok me →
      Q me)
    (hQ' : Q ((Valuation.entry (c k) n M f).intoWith false 4 vaddS4).mem) :
    ∃ p ∈ Kernels.vadd.paths, RetWith false (Valuation.entry (c k) n M f) Q p := by
  have ht : pathTree Kernels.vadd.paths = true := by decide +kernel
  have hps : Kernels.vadd.paths = [Kernels.vadd.paths.head!, Kernels.vadd.paths[1]!] := by
    decide +kernel
  have hp2 : Kernels.vadd.paths[1]! = (4, vaddD4, vaddS4) ::
      (22, [.mem []], ((Kernels.vadd.paths[1]!)[1]!).2.2) ::
      [(31, [.mem []], ((Kernels.vadd.paths[1]!)[2]!).2.2)] := by decide +kernel
  refine RetWith.of_tree ht (Kernel.Foot.guard_of_foot vaddF_of (by decide +kernel)
    (by decide +kernel) hL hP rfl _ _ _ _ h _ hk _ _ hM hf n) ?_
  intro l ds S q hp hw hr
  rw [hps] at hp
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with hp | hp
  · exact vadd_ret21 hL hP h hk hf hM n hQ l ds S q hp hw hr
  · rw [hp2] at hp
    simp only [List.cons.injEq, Prod.mk.injEq] at hp
    obtain ⟨⟨rfl, rfl, rfl⟩, rfl⟩ := hp
    have e22 : ((Kernels.vadd.paths[1]!)[1]!).2.2.effs = [] := by decide +kernel
    have e31 : ((Kernels.vadd.paths[1]!)[2]!).2.2.effs = [] := by decide +kernel
    refine ⟨((Valuation.entry (c k) n M f).intoWith false 4 vaddS4).mem, ?_, hQ'⟩
    simp only [Valuation.lastWith]
    rw [e31]
    show Except.ok (((Valuation.entry (c k) n M f).intoWith false 4 vaddS4).intoWith false 22
      ((Kernels.vadd.paths[1]!)[1]!).2.2).mem = _
    rw [Valuation.intoWith_mem]
    exact congrArg Except.ok (Valuation.after_mem (V := (Valuation.entry (c k) n M f).intoWith
      false 4 vaddS4) (S := ((Kernels.vadd.paths[1]!)[1]!).2.2) (by rw [e22]; rfl))

-- The 6e041630 form, on the start's memory.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (n : Nat) {Q : Mem → Prop}
    (hQ : ∀ me, SEff.run ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)
      ((Valuation.entry (c k) n g.mem f).lastWith false 4 vaddS4 [vaddB21]).2.2.effs = .ok me →
      Q me)
    (hQ' : Q ((Valuation.entry (c k) n g.mem f).intoWith false 4 vaddS4).mem) :
    ∃ p ∈ Kernels.vadd.paths, RetWith false (Valuation.entry (c k) n g.mem f) Q p :=
  vadd_ret hL hP h hk hf Kernel.Foot.Keeps.refl n hQ hQ'

/-- **The invariant's three premises at vector_addition**: at every launch of `vaddF`'s launch
test, arguments and memory of `vaddF.Pre` and start `(g, c)`, there is an invariant `P` that
holds of `g`'s memory at 0; at each thread `k` of `g` with frame `f` and memory of `P k`, each
path of `Kernels.vadd.paths` meets `PathGuard false` at the thread's entry valuation (step count
0) and each path it walks to `ret` runs its last block's effects to a memory of `P (k + 1)`; and
on each memory of `P` at the number of threads, the trace is race-free under the premises of
`racy_iff` and keeps its promises. `Kernel.Foot.H_of_step` at `vaddF` with the thread's number as
each buffer's index and width 4 (injective, and no `alloca`s on the paths, by evaluation) and
the step `vadd_foot_step`; `P k` is that the memory keeps `g`'s blocks for `vaddF` at the threads
from `k` on and its trace has `vaddF`'s accesses at `k`. With `RetWith.of_tree`, the premise `H`
of `Kernel.sound_of_paths` at vector_addition. One program, every launch. -/
theorem vadd_H {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c)) :
    ∃ P : Nat → Mem → Prop, P 0 g.mem ∧
      (∀ k < g.threads.size, ∀ m' f, P k m' → (Grid.thread g k).frames = [f] →
        (∀ p ∈ Kernels.vadd.paths, PathGuard false (Valuation.entry (c k) 0 m' f) p) ∧
        (∀ l ds S q, (l, ds, S) :: q ∈ Kernels.vadd.paths →
          WalkWith false (Valuation.entry (c k) 0 m' f) ((l, ds, S) :: q) →
          ((Valuation.entry (c k) 0 m' f).lastWith false l S q).2.2.exit = .ret →
          ∃ me, SEff.run ((Valuation.entry (c k) 0 m' f).lastWith false l S q).1
            (vals ((Valuation.entry (c k) 0 m' f).lastWith false l S q).1
              ((Valuation.entry (c k) 0 m' f).lastWith false l S q).2.2.nodes)
            ((Valuation.entry (c k) 0 m' f).lastWith false l S q).2.2.effs = .ok me ∧
            P (k + 1) me)) ∧
      (∀ m', P g.threads.size m' →
        ((∀ a, Event.access a ∈ m'.trace → a.who.thread < volume L.grid * volume L.block ∧
            a.who.cta = a.who.thread / volume L.block) → Trace.Shaped m'.trace.reverse →
          MojoProof.Core.racy sig (m'.trace.map (Event.toCore L)).reverse = false) ∧
        MojoProof.Core.kept sig (m'.trace.map (Event.toCore L)).reverse = true) :=
  Kernel.Foot.H_of_step hP h
    (Kernel.Foot.Excl.of_injective (f := fun _ t => t) fun _ _ _ _ _ h => h) (by decide +kernel)
    (vadd_foot_step hL hP h)

unseal Array.anyM.loop in

-- At the start `run23`, thread 4 exits the entry block to block 21, and `vadd_run21`'s and
-- `vadd_ret`'s premises hold at its entry valuation `vaddW 4` on the start's memory.
open MojoProofTest.FootRun in
example : (∃ me, SEff.run ((vaddW 4).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((vaddW 4).lastWith false 4 vaddS4 [vaddB21]).1
        ((vaddW 4).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)
      ((vaddW 4).lastWith false 4 vaddS4 [vaddB21]).2.2.effs = .ok me) ∧
    ∃ p ∈ Kernels.vadd.paths, RetWith false (vaddW 4) (fun _ => True) p := by
  have h6 : run23.1.threads.size = 6 := by decide +kernel
  have hsz : 4 < run23.1.threads.size := by omega
  obtain ⟨t, f, h1, h2, -, -⟩ := Kernel.start_frame_fn start23 (by rfl) 4 hsz
  have hf : (Grid.thread run23.1 4).frames = [fr23 4] := by
    simp only [fr23, Grid.thread, h1, h2, List.head?_cons, Option.getD_some]
  have hd : vaddS4.exit.dest (vaddW 4) (vals (vaddW 4) vaddS4.nodes) = some 21 := by
    decide +kernel
  exact ⟨vadd_run21 vaddF_pre23.2.1 vaddF_pre23.2.2 start23 hsz hf Kernel.Foot.Keeps.refl 0 hd,
    vadd_ret vaddF_pre23.2.1 vaddF_pre23.2.2 start23 hsz hf Kernel.Foot.Keeps.refl 0
      (fun _ _ => trivial) trivial⟩

-- At the start `run23`, thread 5 exits the entry block to block 22; the guards and
-- `vadd_entry_kept` (after the empty run of the other threads) hold at its entry valuation.
open MojoProofTest.FootRun in
example : vaddS4.exit.dest (vaddW 5) (vals (vaddW 5) vaddS4.nodes) = some 22 ∧
    (∀ p ∈ Kernels.vadd.paths, PathGuard false (vaddW 5) p) ∧
    ∀ d ∈ vaddD4, d.Holds (vaddW 5) (vals (vaddW 5) vaddS4.nodes) := by
  have h6 : run23.1.threads.size = 6 := by decide +kernel
  have hsz : 5 < run23.1.threads.size := by omega
  obtain ⟨t, f, h1, h2, -, -⟩ := Kernel.start_frame_fn start23 (by rfl) 5 hsz
  have hf : (Grid.thread run23.1 5).frames = [fr23 5] := by
    simp only [fr23, Grid.thread, h1, h2, List.head?_cons, Option.getD_some]
  exact ⟨by decide +kernel,
    Kernel.Foot.guard_of_foot vaddF_of (by decide +kernel) (by decide +kernel)
      vaddF_pre23.2.1 vaddF_pre23.2.2 rfl _ _ _ _ start23 _ hsz _ _ Kernel.Foot.Keeps.refl hf 0,
    (vadd_entry_kept vaddF_pre23.2.1 vaddF_pre23.2.2 start23 hsz hf
      Relation.ReflTransGen.refl 0).2⟩

-- At the start `run23`, every memory the first path `[4, 21, 31]`'s run gives at thread 4 (which
-- walks it to `ret`) on the start's memory keeps the start's blocks for `vaddF` at the threads
-- from 5 on (`Kernel.Foot.Keeps.path`), and its trace has `vaddF`'s accesses at 5
-- (`Kernel.Foot.Accs.of_foot`, for every footprint, at `vaddF_of`).
open MojoProofTest.FootRun in
example : ∀ me, SEff.run ((vaddW 4).lastWith false 4 vaddS4
        [vaddB21, Kernels.vadd.paths.head![2]!]).1
      (vals ((vaddW 4).lastWith false 4 vaddS4 [vaddB21, Kernels.vadd.paths.head![2]!]).1
        ((vaddW 4).lastWith false 4 vaddS4 [vaddB21, Kernels.vadd.paths.head![2]!]).2.2.nodes)
      ((vaddW 4).lastWith false 4 vaddS4 [vaddB21, Kernels.vadd.paths.head![2]!]).2.2.effs =
        .ok me →
    Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 (vaddArgs 5) run23.1.mem (5 ≤ ·) me ∧
      Kernel.Foot.Accs vaddF Kernels.vadd.fn_0 (vaddArgs 5) (fun _ t j => j = t) (fun _ => 4) 5
        me.trace := by
  have h6 : run23.1.threads.size = 6 := by decide +kernel
  have hsz : 4 < run23.1.threads.size := by omega
  obtain ⟨t, f, h1, h2, -, -⟩ := Kernel.start_frame_fn start23 (by rfl) 4 hsz
  have hf : (Grid.thread run23.1 4).frames = [fr23 4] := by
    simp only [fr23, Grid.thread, h1, h2, List.head?_cons, Option.getD_some]
  have hp : (4, vaddD4, vaddS4) :: [vaddB21, Kernels.vadd.paths.head![2]!] ∈
      Kernels.vadd.paths := by decide +kernel
  have hw : WalkWith false (vaddW 4)
      ((4, vaddD4, vaddS4) :: [vaddB21, Kernels.vadd.paths.head![2]!]) := by decide +kernel
  have hr : ((vaddW 4).lastWith false 4 vaddS4
      [vaddB21, Kernels.vadd.paths.head![2]!]).2.2.exit = .ret := by decide +kernel
  intro me hme
  rw [← Kernels.vadd_cells L23]
  exact ⟨Kernel.Foot.Keeps.path (T := (5 ≤ ·)) (ds := vaddD4)
      (fun e he cb hcb x hx => (Kernel.Foot.Pre.start_bufs vaddF_pre23.2.2 start23 e he cb hcb x
        hx).2)
      (by show ¬ 5 ≤ (run23.2 4).who.thread; rw [(Grid.start_ctx start23 4).2.1]; decide)
      (noAlloca_mem (by decide +kernel) hp)
      (Kernel.Foot.walk_keepsData vaddF_of vaddF_pre23.2.1 (by decide +kernel) vaddF_pre23.2.2
        start23 hsz hf Kernel.Foot.Keeps.refl 0 hp (List.prefix_refl _)
        (Kernel.footOf_phi_ret vaddF_of hp hr) (WalkWith.dests hw))
      Kernel.Foot.Keeps.refl hme,
    (Kernel.Foot.Accs.of_foot vaddF_of vaddF_pre23.2.1 (by decide +kernel) vaddF_pre23.2.2 start23
      hsz hf Kernel.Foot.Keeps.refl 0 hp hw hr (wd := fun _ => 4) (by decide +kernel)
      (by rw [Grid.start_trace start23]; exact Kernel.Foot.Accs.nil) hme).congr
        fun e he _ t j => Kernel.pairIx_none (by simp [vaddF_xor e he]) t j⟩

-- At the start `run23`, each path thread 5 (which exits the entry block to block 22) walks to
-- `ret` on the start's memory runs its last block's effects to a memory that keeps the start's
-- blocks for `vaddF` at the threads from 6 on (`Kernel.Foot.Keeps.path`) and whose trace has
-- `vaddF`'s accesses at 6 (`vadd_foot_step`).
open MojoProofTest.FootRun in
example : ∀ l ds S q, (l, ds, S) :: q ∈ Kernels.vadd.paths →
    WalkWith false (vaddW 5) ((l, ds, S) :: q) → ((vaddW 5).lastWith false l S q).2.2.exit = .ret →
      ∃ me, SEff.run ((vaddW 5).lastWith false l S q).1
        (vals ((vaddW 5).lastWith false l S q).1 ((vaddW 5).lastWith false l S q).2.2.nodes)
        ((vaddW 5).lastWith false l S q).2.2.effs = .ok me ∧
        Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 (vaddArgs 5) run23.1.mem (6 ≤ ·) me ∧
        Kernel.Foot.Accs vaddF Kernels.vadd.fn_0 (vaddArgs 5) (fun _ t j => j = t) (fun _ => 4) 6
          me.trace := by
  have h6 : run23.1.threads.size = 6 := by decide +kernel
  have hsz : 5 < run23.1.threads.size := by omega
  obtain ⟨t, f, h1, h2, -, -⟩ := Kernel.start_frame_fn start23 (by rfl) 5 hsz
  have hf : (Grid.thread run23.1 5).frames = [fr23 5] := by
    simp only [fr23, Grid.thread, h1, h2, List.head?_cons, Option.getD_some]
  intro l ds S q hp hw hr
  obtain ⟨hkd, me, hr', ha⟩ := (vadd_foot_step vaddF_pre23.2.1 vaddF_pre23.2.2 start23 5 hsz
    run23.1.mem (fr23 5) Kernel.Foot.Keeps.refl
    (by rw [Grid.start_trace start23]; exact Kernel.Foot.Accs.nil) hf).2 l ds S q hp hw hr
  exact ⟨me, hr', Kernel.Foot.Keeps.path (T := (6 ≤ ·))
    (fun e he cb hcb x hx => (Kernel.Foot.Pre.start_bufs vaddF_pre23.2.2 start23 e he cb hcb x
      hx).2)
    (by show ¬ 6 ≤ (run23.2 5).who.thread; rw [(Grid.start_ctx start23 5).2.1]; decide)
    (noAlloca_mem (by decide +kernel) hp) hkd Kernel.Foot.Keeps.refl hr', ha⟩

-- The entry check refuses the hand-built path of `footOf_hand_udiv`, whose `udiv` by 0 faults
-- and which `Kernel.footOf` and the tree check accept, and accepts `@k`'s path from the block
-- checker: in `Kernel.Foot.safe_of_step` and `Kernel.safe_of_tree` it is the premise `hc` that
-- ties the paths' summaries to the kernel's code.
example : coversEntryWith false udivP udivK [[(0, [], {udivS with obls := []})]] = false ∧
    pathTree [[(0, [], {udivS with obls := []})]] = true ∧
    coversEntryWith false udivP udivK udivPaths = true := by
  decide +kernel

-- At the start `run23`, the invariant `vadd_H` gives holds of the start's memory, and every
-- memory of it at the six threads has a race-free trace that keeps its promises.
open MojoProofTest.FootRun in
example : ∃ P : Nat → Mem → Prop, P 0 run23.1.mem ∧
    ∀ m', P run23.1.threads.size m' →
      ((∀ a, Event.access a ∈ m'.trace → a.who.thread < volume L23.grid * volume L23.block ∧
          a.who.cta = a.who.thread / volume L23.block) → Trace.Shaped m'.trace.reverse →
        MojoProof.Core.racy sig (m'.trace.map (Event.toCore L23)).reverse = false) ∧
      MojoProof.Core.kept sig (m'.trace.map (Event.toCore L23)).reverse = true :=
  (vadd_H vaddF_pre23.2.1 vaddF_pre23.2.2 start23).imp fun _ h => ⟨h.1, h.2.2⟩

-- `vaddF_start23`, the start at `L23`, from `Kernel.Foot.Pre.start` at `vaddF_of`.
example (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    ∃ g c, Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L23 (vaddArgs 5) mem5 ch oracle =
      .ok (g, c) :=
  Kernel.Foot.Pre.start vaddF_of vaddF_pre23.2.1 vaddF_pre23.2.2 rfl
    (fun g hg => by rw [show Kernels.vadd.prog.module.globals.toList = [] from rfl] at hg; cases hg)
    ch oracle

-- vector_addition is safe at `L23` and `mem5` at every address choice and oracle, from the
-- footprint's caller's side (`vaddF_pre23`) alone.
example : Kernel.Safe Kernels.vadd.prog Kernels.vadd.fn_0 L23 (vaddArgs 5) mem5 (fun _ _ => True)
    (fun m => some m.blocks) :=
  vadd_safe_tree vaddF_pre23.2.1 vaddF_pre23.2.2

-- `vadd_loads21`'s 03c090ba form over the deleted `VaddMem args g k M`, its body inlined, from
-- `vadd_loads21` at `Kernel.Foot.Keeps` at `(· = k)`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem}
    (hM : (∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) ∧
      ∀ e ∈ vaddF.bufs, ∀ cb, Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb →
        ∀ x, g.mem.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
          (e.writes = false → bs = x.bytes))
    (n : Nat)
    (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    ∀ x ∈ [(3, 2, 0), (5, 4, 1)], ∃ b : BitVec 32,
      vaddB21.2.2.nodes[x.1]? = some (.load 21 x.1 (.node x.2.1)) ∧
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)[x.1]? =
        some (.ok (.bits 32 b)) := by
  have hK : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M :=
    Kernel.Foot.Keeps.of_ro (by decide +kernel)
      ⟨fun j (hj : j = k) => by subst hj; exact hM.1, hM.2⟩
  exact vadd_loads21 hL hP h hk hf hK n hd

-- `vadd_fadd21`'s 03c090ba form over the deleted `VaddMem args g k M`, its body inlined, from
-- `vadd_fadd21` at `Kernel.Foot.Keeps` at `(· = k)`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem}
    (hM : (∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) ∧
      ∀ e ∈ vaddF.bufs, ∀ cb, Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb →
        ∀ x, g.mem.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
          (e.writes = false → bs = x.bytes))
    (n : Nat)
    (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    ∃ r : BitVec 32,
      vaddB21.2.2.nodes[6]? = some (.fbin .fadd { contract := true } .float 6 (.node 3) (.node 5)) ∧
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)[6]? =
        some (.ok (.bits 32 r)) := by
  have hK : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M :=
    Kernel.Foot.Keeps.of_ro (by decide +kernel)
      ⟨fun j (hj : j = k) => by subst hj; exact hM.1, hM.2⟩
  exact vadd_fadd21 hL hP h hk hf hK n hd

-- `vadd_run21`'s 03c090ba form over the deleted `VaddMem args g k M`, its body inlined, from
-- `vadd_run21` at `Kernel.Foot.Keeps` at `(· = k)`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem}
    (hM : (∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) ∧
      ∀ e ∈ vaddF.bufs, ∀ cb, Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb →
        ∀ x, g.mem.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
          (e.writes = false → bs = x.bytes))
    (n : Nat)
    (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    ∃ me, SEff.run ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)
      ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.effs = .ok me := by
  have hK : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M :=
    Kernel.Foot.Keeps.of_ro (by decide +kernel)
      ⟨fun j (hj : j = k) => by subst hj; exact hM.1, hM.2⟩
  exact vadd_run21 hL hP h hk hf hK n hd

-- `vadd_ret21`'s 03c090ba form over the deleted `VaddMem args g k M`, its body inlined, from
-- `vadd_ret21` at `Kernel.Foot.Keeps` at `(· = k)`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem}
    (hM : (∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) ∧
      ∀ e ∈ vaddF.bufs, ∀ cb, Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb →
        ∀ x, g.mem.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
          (e.writes = false → bs = x.bytes))
    (n : Nat) {Q : Mem → Prop}
    (hQ : ∀ me, SEff.run ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)
      ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.effs = .ok me →
      Q me) :
    ∀ l ds S q, (l, ds, S) :: q = Kernels.vadd.paths.head! →
      WalkWith false (Valuation.entry (c k) n M f) ((l, ds, S) :: q) →
      ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.exit = .ret →
      ∃ me, SEff.run ((Valuation.entry (c k) n M f).lastWith false l S q).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S q).1
          ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.nodes)
        ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.effs = .ok me ∧ Q me := by
  have hK : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M :=
    Kernel.Foot.Keeps.of_ro (by decide +kernel)
      ⟨fun j (hj : j = k) => by subst hj; exact hM.1, hM.2⟩
  exact vadd_ret21 hL hP h hk hf hK n hQ

-- The deleted `vadd_guard`'s 03c090ba form over the deleted `VaddMem args g k M`, its body
-- inlined, from `Kernel.Foot.guard_of_foot` at `Kernel.Foot.Keeps` at `(· = k)`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem}
    (hM : (∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) ∧
      ∀ e ∈ vaddF.bufs, ∀ cb, Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb →
        ∀ x, g.mem.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
          (e.writes = false → bs = x.bytes))
    (n : Nat) :
    ∀ p ∈ Kernels.vadd.paths, PathGuard false (Valuation.entry (c k) n M f) p := by
  have hK : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M :=
    Kernel.Foot.Keeps.of_ro (by decide +kernel)
      ⟨fun j (hj : j = k) => by subst hj; exact hM.1, hM.2⟩
  exact Kernel.Foot.guard_of_foot vaddF_of (by decide +kernel) (by decide +kernel)
    hL hP rfl _ _ _ _ h _ hk _ _ hK hf n

-- `vadd_ret`'s 03c090ba form over the deleted `VaddMem args g k M`, its body inlined, from
-- `vadd_ret` at `Kernel.Foot.Keeps` at `(· = k)`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem}
    (hM : (∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) ∧
      ∀ e ∈ vaddF.bufs, ∀ cb, Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb →
        ∀ x, g.mem.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
          (e.writes = false → bs = x.bytes))
    (n : Nat) {Q : Mem → Prop}
    (hQ : ∀ me, SEff.run ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)
      ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.effs = .ok me →
      Q me)
    (hQ' : Q ((Valuation.entry (c k) n M f).intoWith false 4 vaddS4).mem) :
    ∃ p ∈ Kernels.vadd.paths, RetWith false (Valuation.entry (c k) n M f) Q p := by
  have hK : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M :=
    Kernel.Foot.Keeps.of_ro (by decide +kernel)
      ⟨fun j (hj : j = k) => by subst hj; exact hM.1, hM.2⟩
  exact vadd_ret hL hP h hk hf hK n hQ hQ'

-- The body of the deleted `VaddMem args g k M` (03c090ba), verbatim, is `Kernel.Foot.Keeps` at
-- `(· = k)` (the old statements over it: the examples above): `vaddF` has no buffer both read and
-- written (`Kernel.Foot.Keeps.of_ro`).
example (args : List Val) (g : Grid) (k : Nat) (M : Mem) :
    ((∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) ∧
      ∀ e ∈ vaddF.bufs, ∀ cb, Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb →
        ∀ x, g.mem.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
          (e.writes = false → bs = x.bytes)) ↔
      Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M :=
  ⟨fun h => Kernel.Foot.Keeps.of_ro (by decide +kernel)
      ⟨fun j (hj : j = k) => by subst hj; exact h.1, h.2⟩,
    fun h => ⟨h.1 k rfl, fun e he cb hcb x hx =>
      (h.2 e he cb hcb x hx).imp fun _ ⟨h1, h2, _⟩ => ⟨h1, h2⟩⟩⟩

-- The body of the deleted `VaddInv args g k M` (03c090ba), verbatim, is `Kernel.Foot.Keeps` at
-- `(k ≤ ·)` (`Kernel.Foot.Keeps.of_ro`).
example (args : List Val) (g : Grid) (k : Nat) (M : Mem) :
    ((∀ j, k ≤ j → ∀ b x, g.mem.blocks b = some x → x.owner = .thread j → M.blocks b = some x) ∧
      ∀ e ∈ vaddF.bufs, ∀ cb, Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb →
        ∀ x, g.mem.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
          (e.writes = false → bs = x.bytes)) ↔
      Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (k ≤ ·) M :=
  ⟨Kernel.Foot.Keeps.of_ro (by decide +kernel), fun h => ⟨h.1, fun e he cb hcb x hx =>
    (h.2 e he cb hcb x hx).imp fun _ ⟨h1, h2, _⟩ => ⟨h1, h2⟩⟩⟩

-- The body of the deleted `VaddP args g k M` (03c090ba), with `VaddInv` and `VaddTr` unfolded
-- verbatim, follows from `Kernel.Foot.H_of_step`'s invariant at vector_addition: `Keeps` at
-- `(k ≤ ·)` and `Kernel.Foot.Accs` at the thread's number as the index and width 4.
example (args : List Val) (g : Grid) (k : Nat) (M : Mem)
    (h : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (k ≤ ·) M ∧
      Kernel.Foot.Accs vaddF Kernels.vadd.fn_0 args (fun _ t j => j = t) (fun _ => 4) k M.trace) :
    ((∀ j, k ≤ j → ∀ b x, g.mem.blocks b = some x → x.owner = .thread j → M.blocks b = some x) ∧
      ∀ e ∈ vaddF.bufs, ∀ cb, Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb →
        ∀ x, g.mem.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
          (e.writes = false → bs = x.bytes)) ∧
    ∀ out, Kernel.argBlock Kernels.vadd.fn_0 args 2 = some out →
      ∀ a, Event.access a ∈ M.trace → (a.ptr.block ≠ out ∧ a.write = false ∧ a.atomic = none) ∨
        (a.ptr.block = out ∧ a.invariant = false ∧ a.who.thread < k ∧
          a.ptr.off = ((a.who.thread * 4 : Nat) : Int) ∧ a.len = 4) := by
  refine ⟨⟨h.1.1, fun e he cb hcb x hx => (h.1.2 e he cb hcb x hx).imp
    fun _ ⟨h1, h2, _⟩ => ⟨h1, h2⟩⟩, fun out ho a ha => ?_⟩
  have h2 : (⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false, none⟩ : Kernel.FootBuf) ∈
      vaddF.bufs := by
    rw [vaddF_eq.1]; simp
  rcases h.2 a ha with ⟨hk, ⟨hn, hw, hat⟩ | ⟨e, he, hwr, hb, hi, ⟨_, rfl, hoff⟩, hl⟩⟩
  · exact .inl ⟨fun hb => hn _ h2 rfl (hb ▸ ho), hw, hat⟩
  · rw [vaddF_eq.1] at he
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he
    rcases he with rfl | rfl | rfl
    · exact absurd hwr (by decide)
    · exact absurd hwr (by decide)
    · exact .inr ⟨Option.some.inj (hb.symm.trans ho), hi, hk, hoff, hl⟩

/-- The parameters vector_addition's footprint checks read as words: `vaddF`'s scalars', its
words' (it has none) and the `noundef` integer ones (`Kernel.defArgs`), the count `%3` twice. -/
def vaddSc : List Nat :=
  vaddF.scalars.map (·.param) ++ vaddF.words.map (·.1) ++ Kernel.defArgs Kernels.vadd.fn_0

/-- **Block 21's conditions pass the obligation check along `[4, 21]`**: at every valuation `V`
whose entry block exits to block 21 (`hd`), each condition of vector_addition's block 21 passes
`Kernel.oblOk` at fuel 4, `vaddSc` and `vaddF`'s buffers' parameters, the summaries of blocks 21
and 4 and the effects of the summary `V.lastWith` reaches along `[4, 21]`: `Kernel.footOf_obl_at`
at `vadd_walk21`. One program, every valuation. -/
theorem vadd_obl21 {V : Valuation} (hd : vaddS4.exit.dest V (vals V vaddS4.nodes) = some 21) :
    ∀ d ∈ vaddB21.2.1, Kernel.oblOk Kernels.vadd.prog Kernels.vadd.fn_0 4
      vaddSc (vaddF.bufs.map (·.param)) [vaddB21.2.2, vaddS4]
      (V.lastWith false 4 vaddS4 [vaddB21]).2.2.effs d = true :=
  Kernel.footOf_obl_at (qb := [vaddB21]) vaddF_of (vadd_walk21 hd).1 ⟨_, rfl⟩ false V

/-- **At block 21 each `getelementptr` `Kernel.gepOk` accepts `Kernel.total` accepts too**: each
condition `Cond.ok x` of vector_addition's block 21 that `Kernel.gepOk` accepts at fuel 4,
`vaddSc` and `vaddF`'s buffers' parameters and the summaries of blocks 21 and 4 is a node
`Kernel.total` accepts there (each is the pointer of an access of block 21). By evaluation. -/
theorem vadd_gep21 : vaddB21.2.1.all (fun
    | .ok x => !Kernel.gepOk Kernels.vadd.prog Kernels.vadd.fn_0 4 vaddSc
        (vaddF.bufs.map (·.param)) [vaddB21.2.2, vaddS4] x ||
      Kernel.total Kernels.vadd.prog Kernels.vadd.fn_0 4 vaddSc
        [vaddB21.2.2, vaddS4] x
    | _ => true) = true := by
  decide +kernel

/-- **Block 21's operand obligations have values at every start, or are nodes `Kernel.total`
accepts**: for every launch `L` of `vaddF`'s launch test, arguments `args` and memory `m` of
`vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory `M` and step count `n`, each
condition `Cond.ok x` of vector_addition's block 21 either evaluates without a fault at block 21's
entry valuation along `[4, 21]` from thread `k`'s on `M`, or is a node `Kernel.total` accepts at
fuel 4, `vaddSc` and the summaries of blocks 21 and 4:
`Kernel.Foot.ok_holds` at `vadd_path1`, whose third case, a node `Kernel.gepOk` accepts,
`Kernel.total` accepts too at block 21 (`vadd_gep21`). One program, every start. -/
theorem vadd_ok21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (M : Mem) (n : Nat) {x : SVal} (hd : Cond.ok x ∈ vaddB21.2.1) :
    (∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) = .ok v) ∨
      Kernel.total Kernels.vadd.prog Kernels.vadd.fn_0 4 vaddSc
        [vaddB21.2.2, vaddS4] x = true := by
  rcases Kernel.Foot.ok_holds (qb := [vaddB21]) vaddF_of hL hP h hk hf M n vadd_path1 ⟨_, rfl⟩
    vadd_path2_phi (Kernel.IntLoads.of_free (by decide +kernel) (by decide +kernel)) (hd := hd)
    with hv | ht | hg
  · exact .inl hv
  · exact .inr ht
  · have e := List.all_eq_true.1 vadd_gep21 _ hd
    have hg' : Kernel.gepOk Kernels.vadd.prog Kernels.vadd.fn_0 4 vaddSc
        (vaddF.bufs.map (·.param)) [vaddB21.2.2, vaddS4] x = true := hg
    simp only [hg', Bool.not_true, Bool.false_or] at e
    exact .inr e

-- `Kernel.Foot.ElemAt.load_ro`'s premise `hro` at vector_addition: no buffer of `vaddF` is both
-- read and written. With its output also read, the footprint is outside it.
example : vaddF.bufs.all (fun e => !(e.reads && e.writes)) = true := by decide +kernel

example : ({ vaddF with bufs := vaddF.bufs.map fun e => { e with reads := true } } :
    Kernel.Foot).bufs.all (fun e => !(e.reads && e.writes)) = false := by decide +kernel

/-- **Block 21's stores store defined values along `[4, 21]`**: at every valuation `V`, each
`store` effect of the summary `V.lastWith` reaches along `[4, 21]` is of a `store` statement of
vector_addition, of some type `t`, and its value is one `Kernel.defV` accepts at `t`, fuel 4,
`vaddSc` and the summaries of blocks 21 and 4: `Kernel.footOf_store_at` at
`vadd_path1`. One program, every valuation. -/
theorem vadd_store21 (V : Valuation) :
    ∀ lbl pc x p, SEff.store lbl pc x p ∈ (V.lastWith false 4 vaddS4 [vaddB21]).2.2.effs →
      ∃ dst vol t pv o al md,
        Kernels.vadd.fn_0.stmtAt lbl pc = some ⟨dst, .store vol (.mk t pv) o al, md⟩ ∧
          Kernel.defV Kernels.vadd.prog Kernels.vadd.fn_0 4 vaddSc
            [vaddB21.2.2, vaddS4] t x = true :=
  Kernel.footOf_store_at (qb := [vaddB21]) vaddF_of vadd_path1 ⟨_, rfl⟩ false V

end MojoProofTest.FootVals
