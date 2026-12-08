import MojoProof.Kernels.VaddFoot

/-!
# vector_addition's blocks at every start, from the theorems for every footprint

Lemmas at vector_addition (`Kernels.vadd`, its footprint `vaddF`) that the tests of
MojoProofTest/FootObl.lean and FootVals.lean read, each at every launch of `vaddF`'s launch test,
arguments and memory of `vaddF.Pre`, start, thread and step count. `vadd_safe_tree`
(MojoProof/Kernels/VaddFoot.lean) uses none of them: its guards are
`Kernel.Foot.guard_of_foot`'s. Each states more of this kernel than the theorem for every footprint
it instantiates (a pointer's offset, a load's width, a memory with the thread's own blocks only):

* `vadd_vals` (`Kernel.total_node`), `vadd_start_thread` (the start's thread, its registers) and
  `vadd_entry_holds` (the entry block's nodes and conditions on a memory with the thread's own
  blocks, `Kernel.copyLoad_start`, `Kernel.Foot.bool_holds`);
* block 21 on every memory of `Kernel.Foot.Keeps` at `(· = k)`: the walk `vadd_walk21`, its
  pointers `vadd_ptr21` (`Kernel.Foot.acc_ptr`), loads `vadd_loads21`
  (`Kernel.Foot.load_words`), `fadd` `vadd_fadd21` (`Kernel.floatV_val`), effects' run
  `vadd_run21` (`Kernel.Foot.walk_run` and `Kernel.Foot.store_vals`) and the ret of the path
  `[4, 21, 31]`, `vadd_ret21`;
* examples, the old statements of deleted lemmas: block 21's accesses (from
  `Kernel.Foot.acc_ptr`), the guards of the two paths by hand (from
  `Kernel.Foot.guard_of_foot`), and the second path's guard on a memory with the thread's own
  blocks only.
-/

namespace MojoProofTest.VaddBlocks

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels

/-- **`Kernel.total_node` at vector_addition's entry block and block 21**: at every launch of
`vaddF`'s launch test, thread number `n` below its thread count and valuation `V` of the program,
the kernel and thread `n`'s environment whose register of each integer scalar parameter holds a
word of its width, the entry block's nodes 6 to 15 (the count's `sext`, the calls of `tid.x`,
`ntid.x` and `ctaid.x`, their casts, the global index's `mul` and `add`, and the branch's
`icmp slt`) have their values in its node values at `V`, and block 21's nodes 0 and 1 (the
`trunc` and the `sext` of the index register) in block 21's node values at its entry valuation.
The nodes, their kinds, `Kernel.total` and the blocks' order (`Kernel.ordered`) by evaluation.
The other nodes of the two blocks are not `Kernel.stepKind`'s: the entry block's nodes 0 to 5 are
the loads of the arguments' copies and their `extractvalue`s; block 21's nodes 2, 4 and 7 are
`getelementptr`s, 3 and 5 loads, and 6 the `fadd` of the loads. -/
theorem vadd_vals :
    ∀ {L : Launch} {n : Nat} {V : Valuation}, vaddF.launch L = true →
      n < volume L.grid * volume L.block →
      (∀ r q w, Kernel.paramOf Kernels.vadd.fn_0 r = some q → [3].contains q = true →
        Kernels.vadd.fn_0.params[q]?.map (·.ty) = some (.int w) →
        ∃ b : BitVec w, V.regs r = some (.bits w b)) →
      V.ctx.prog = Kernels.vadd.prog → V.fn = Kernels.vadd.fn_0 → V.ctx.env = L.env n →
      (∀ k ∈ List.range' 6 10, ∃ v, (vals V vaddS4.nodes)[k]? = some (.ok v)) ∧
      ∀ k ∈ [0, 1], ∃ v, (vals (V.lastWith false 4 vaddS4 [vaddB21]).1
        (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)[k]? = some (.ok v) := by
  intro L n V hL hn hsc hP hF hE
  refine ⟨fun j hj => ?_, fun j hj => ?_⟩
  · obtain ⟨h1, h2, h3⟩ : vaddS4.nodes[j]? = some (vaddS4.nodes.getD j (.call 0 0)) ∧
        Kernel.stepKind (vaddS4.nodes.getD j (.call 0 0)) = true ∧
        Kernel.total Kernels.vadd.prog Kernels.vadd.fn_0 2 [3]
          ([(4, vaddD4, vaddS4)].map (·.2.2)).reverse (.node j) = true := by
      revert j; decide +kernel
    exact Kernel.total_node (ps := []) vaddF_of hL hn hsc hP hF hE (fun b hb =>
      vadd_path2_phi b (by rw [List.mem_singleton.1 hb]; exact List.mem_cons_self))
      (by decide +kernel) h1 h2 h3
  · obtain ⟨h1, h2, h3⟩ : vaddB21.2.2.nodes[j]? = some (vaddB21.2.2.nodes.getD j (.call 0 0)) ∧
        Kernel.stepKind (vaddB21.2.2.nodes.getD j (.call 0 0)) = true ∧
        Kernel.total Kernels.vadd.prog Kernels.vadd.fn_0 2 [3]
          ([(4, vaddD4, vaddS4), vaddB21].map (·.2.2)).reverse (.node j) = true := by
      revert j; decide +kernel
    exact Kernel.total_node vaddF_of hL hn hsc hP hF hE vadd_path2_phi (by decide +kernel) h1 h2 h3

/-- **A thread of a start of vector_addition**: at every arguments and memory of `vaddF.Pre`,
launch, address choice and oracle whose start gives `(g, c)`, thread `k` of `g` with frame `f`
and step count `n`, `k` is below the launch's thread count (`Grid.start_size`), thread `k`'s entry
valuation on the start's memory is of vector_addition's program and kernel at thread `k`'s
environment (`Grid.start_ctx`, `Kernel.start_frame_fn`), the register of the count's parameter
holds its argument there, a word below its bound (`Kernel.Foot.Pre.scalar_regs`), and so each
register of an integer parameter among `[3]` a word of its width: the premises on the thread of
`Kernel.Foot.Pre.taken_lt` and `vadd_vals` at it. -/
theorem vadd_start_thread {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (n : Nat) :
    k < volume L.grid * volume L.block ∧
      (Valuation.entry (c k) n g.mem f).ctx.prog = Kernels.vadd.prog ∧
      (Valuation.entry (c k) n g.mem f).fn = Kernels.vadd.fn_0 ∧
      (Valuation.entry (c k) n g.mem f).ctx.env = L.env k ∧
      (∀ s ∈ vaddF.scalars, ∀ r, Kernel.paramOf Kernels.vadd.fn_0 r = some s.param →
        ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
          (Valuation.entry (c k) n g.mem f).regs r = some (.bits s.width v)) ∧
      ∀ r q w, Kernel.paramOf Kernels.vadd.fn_0 r = some q → [3].contains q = true →
        Kernels.vadd.fn_0.params[q]?.map (·.ty) = some (.int w) →
        ∃ b : BitVec w, (Valuation.entry (c k) n g.mem f).regs r = some (.bits w b) := by
  obtain ⟨t, f', h1, h2, h3⟩ := Kernel.Foot.Pre.scalar_regs vaddF_of hP h rfl k hk
  have e1 : f' = f := by
    simp only [Grid.thread, h1, h2] at hf
    exact (List.cons.inj hf).1
  subst f'
  obtain ⟨t', f'', h1', h2', hfn, -⟩ := Kernel.start_frame_fn h rfl k hk
  have e2 : f'' = f := by
    rw [h1] at h1'
    injection h1' with h1'
    injection h1' with h1'
    subst h1'
    rw [h2] at h2'
    exact (List.cons.inj h2').1.symm
  subst f''
  obtain ⟨hPr, -, hE, -⟩ := Grid.start_ctx h k
  refine ⟨Grid.start_size h ▸ hk, hPr, hfn, hE, h3, fun r q w hq hc hw => ?_⟩
  obtain rfl : q = 3 := by simpa using hc
  have h32 : Kernels.vadd.fn_0.params[3]?.map (·.ty) = some (.int 32) := by decide +kernel
  rw [h32] at hw
  injection hw with hw
  injection hw with hw
  subst hw
  obtain ⟨v, -, -, hv⟩ :=
    h3 ⟨3, 32, 2 ^ 31⟩ (by rw [vaddF_eq.2.1]; exact List.mem_singleton_self _) r hq
  exact ⟨v, hv⟩

/-- **Every node of vector_addition's entry block has a value, and every condition of its block
holds, at every start**: at every launch of `vaddF`'s launch test, arguments and memory of
`vaddF.Pre`, address choice and oracle whose start gives `(g, c)`, thread `k` of `g` with frame
`f`, memory `M` with each block of the start's memory that thread `k` owns (the start's memory,
or the memory after a run of the other threads, `Grid.start_others_keep`), and step count `n`, at
thread `k`'s entry valuation on `M`, each of the entry block's 16 nodes has its value in the
block's node values, and each of the 18 conditions `vaddD4` of the paths' first block holds
(`Cond.Holds`; `PathGuard`'s and `WalkWith`'s part at that block): the `i1` word of the
branch's `icmp` (`Kernel.Foot.bool_holds`, for every footprint, at `vadd_path1`), the run of the
block's effects, the three loads of the
arguments' copies (`SEff.run_loads`), and the value of each node. Nodes 0, 2 and 4, the loads
of the copies, by `Kernel.copyLoad_start`, each round trip from `vaddF.Pre`
(`Kernel.Foot.Pre.copy_round`); nodes 1, 3 and 5, their `extractvalue`s, by
`SNode.extract_load`; nodes 6 to 15 by `vadd_vals`, the registers from
`Kernel.Foot.Pre.scalar_regs`. The copies' loads read `M` at the copies' blocks, which `M` has. -/
theorem vadd_entry_holds {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x)
    (n : Nat) :
    (∀ j < vaddS4.nodes.length, ∃ v, (vals (Valuation.entry (c k) n M f) vaddS4.nodes)[j]? =
      some (.ok v)) ∧
    ∀ d ∈ vaddD4, d.Holds (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) := by
  obtain ⟨hn, hPr, hfn, hE, -, hsc⟩ := vadd_start_thread hP h hk hf n
  obtain ⟨h6, -⟩ := vadd_vals (V := Valuation.entry (c k) n M f) hL hn hsc hPr hfn hE
  have hord4 : Kernel.ordered vaddS4 = true := by decide +kernel
  have hlen : args.length = 4 := hP.arity.trans (by decide +kernel)
  have hv : ∀ i < 4, ∃ v, args[i]? = some v := fun i hi => ⟨_, List.getElem?_eq_getElem (hlen ▸ hi)⟩
  obtain ⟨v2, hv2⟩ := hv 2 (by decide)
  obtain ⟨v1, hv1⟩ := hv 1 (by decide)
  obtain ⟨v0, hv0⟩ := hv 0 (by decide)
  have hl0 := Kernel.copyLoad_start h hk hf (i := 2) (lbl := 4) (pc := 0) (d := some 5)
    (vol := false) (sp := 0) (o := .loc 2) (al := some 8) (md := []) rfl rfl (by decide +kernel)
    rfl (by decide +kernel) hv2
    (Kernel.Foot.Pre.copy_round hP (i := 2) rfl (by decide +kernel) hv2)
    (by decide +kernel) hM n (vals (Valuation.entry (c k) n M f) vaddS4.nodes)
  have hl2 := Kernel.copyLoad_start h hk hf (i := 1) (lbl := 4) (pc := 2) (d := some 7)
    (vol := false) (sp := 0) (o := .loc 1) (al := some 8) (md := []) rfl rfl (by decide +kernel)
    rfl (by decide +kernel) hv1
    (Kernel.Foot.Pre.copy_round hP (i := 1) rfl (by decide +kernel) hv1)
    (by decide +kernel) hM n (vals (Valuation.entry (c k) n M f) vaddS4.nodes)
  have hl4 := Kernel.copyLoad_start h hk hf (i := 0) (lbl := 4) (pc := 4) (d := some 9)
    (vol := false) (sp := 0) (o := .loc 0) (al := some 8) (md := []) rfl rfl (by decide +kernel)
    rfl (by decide +kernel) hv0
    (Kernel.Foot.Pre.copy_round hP (i := 0) rfl (by decide +kernel) hv0)
    (by decide +kernel) hM n (vals (Valuation.entry (c k) n M f) vaddS4.nodes)
  have hcopy : ∀ i ∈ [0, 1, 2], ∃ v,
      (SNode.load 4 (2 * i) (.reg (2 - i))).eval (Valuation.entry (c k) n M f)
        (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = .ok v := by
    intro i hi
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hi
    rcases hi with rfl | rfl | rfl
    · exact ⟨_, hl0⟩
    · exact ⟨_, hl2⟩
    · exact ⟨_, hl4⟩
  have key : ∀ i ∈ [0, 1, 2], vaddS4.nodes[2 * i]? = some (.load 4 (2 * i) (.reg (2 - i))) ∧
      vaddS4.nodes[2 * i + 1]? = some (.extract [0] (.node (2 * i))) := by
    decide +kernel
  have hpair : ∀ i ∈ [0, 1, 2], (∃ v, (vals (Valuation.entry (c k) n M f) vaddS4.nodes)[2 * i]? =
      some (.ok v)) ∧ ∃ v, (vals (Valuation.entry (c k) n M f) vaddS4.nodes)[2 * i + 1]? =
      some (.ok v) := by
    intro i hi
    obtain ⟨hn0, hn1⟩ := key i hi
    obtain ⟨-, -, hst, -⟩ := vadd_copy_round i hi
    obtain ⟨v, hv⟩ := hcopy i hi
    have e0 := Kernel.vals_ordered (V := Valuation.entry (c k) n M f) hord4 hn0
    rw [hv] at e0
    refine ⟨⟨v, e0⟩, ?_⟩
    have e1 := Kernel.vals_ordered (V := Valuation.entry (c k) n M f) hord4 hn1
    have hs' := Valuation.stmt_of_fn (V := Valuation.entry (c k) n M f) hfn hst
    obtain ⟨x, xs, -, hx⟩ := SNode.extract_load hs' hv (SVal.eval_node e0)
    rw [hx] at e1
    exact ⟨x, e1⟩
  have hall : ∀ j < vaddS4.nodes.length, ∃ v,
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes)[j]? = some (.ok v) := by
    intro j hj
    have h16 : vaddS4.nodes.length = 16 := by decide +kernel
    rw [h16] at hj
    by_cases h6' : 6 ≤ j
    · exact h6 j (List.mem_range'_1.2 ⟨h6', by omega⟩)
    · have : j = 2 * (j / 2) ∨ j = 2 * (j / 2) + 1 := by omega
      have hi : j / 2 ∈ [0, 1, 2] := by
        have : j / 2 < 3 := by omega
        interval_cases (j / 2) <;> simp
      rcases this with e | e
      · rw [e]; exact (hpair _ hi).1
      · rw [e]; exact (hpair _ hi).2
  refine ⟨hall, fun d hd => ?_⟩
  have hD : vaddD4 = .bool (.node 15) ::
      .mem [.load 4 0 (.reg 2), .load 4 2 (.reg 1), .load 4 4 (.reg 0)] ::
      (List.range 16).reverse.map (fun j => .ok (.node j)) := by decide +kernel
  rw [hD] at hd
  simp only [List.mem_cons, List.mem_map, List.mem_reverse, List.mem_range] at hd
  rcases hd with rfl | rfl | ⟨j, hj, rfl⟩
  · obtain ⟨b, hb⟩ := Kernel.Foot.bool_holds vaddF_of hL hP h hk hf M n vadd_path1
      List.nil_prefix
      (fun b hb => vadd_path2_phi b (by rw [List.mem_singleton.1 hb]; exact List.mem_cons_self))
      (Kernel.IntLoads.of_free (by decide +kernel) rfl) (x := .node 15)
      (hd := by rw [List.getLast_singleton, hD]; exact List.mem_cons_self)
    simp only [Valuation.lastWith] at hb
    exact ⟨1, b, hb⟩
  · refine SEff.run_loads ?_ _
    intro e he
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he
    rcases he with rfl | rfl | rfl
    · exact ⟨_, _, _, _, rfl, (hcopy 0 (by decide)).choose_spec⟩
    · exact ⟨_, _, _, _, rfl, (hcopy 1 (by decide)).choose_spec⟩
    · exact ⟨_, _, _, _, rfl, (hcopy 2 (by decide)).choose_spec⟩
  · obtain ⟨v, hv⟩ := hall j (by rw [show vaddS4.nodes.length = 16 by decide +kernel]; exact hj)
    exact ⟨v, SVal.eval_node hv⟩

/-- **vector_addition's first path to block 21**: the first path of `Kernels.vadd.paths` is
`(4, vaddD4, vaddS4) :: vaddB21 :: [its third block]`, one of the paths, and at every valuation
`V` whose entry block exits to block 21 (`hd`), each prefix `qs ++ [y]` of `[vaddB21]` exits to
`y`'s label from `V` (`Valuation.lastWith`): the premises `hp` and `hd` of
`Kernel.Foot.acc_ptr`, `Kernel.Foot.ElemAt.load_ro` and `Kernel.Foot.walk_run` at the prefix
`[4, 21]`. One program, every valuation. -/
theorem vadd_walk21 {V : Valuation} (hd : vaddS4.exit.dest V (vals V vaddS4.nodes) = some 21) :
    (4, vaddD4, vaddS4) :: vaddB21 :: [Kernels.vadd.paths.head![2]!] ∈ Kernels.vadd.paths ∧
    ∀ qs y, qs ++ [y] <+: [vaddB21] →
      (V.lastWith false 4 vaddS4 qs).2.2.exit.dest (V.lastWith false 4 vaddS4 qs).1
        (vals (V.lastWith false 4 vaddS4 qs).1 (V.lastWith false 4 vaddS4 qs).2.2.nodes) =
        some y.1 := by
  refine ⟨vadd_path1, fun qs y hq => ?_⟩
  obtain ⟨rfl, rfl⟩ : qs = [] ∧ y = vaddB21 := by
    obtain ⟨t, ht⟩ := hq
    cases qs with
    | nil =>
      simp only [List.nil_append, List.singleton_append, List.cons.injEq] at ht
      exact ⟨rfl, ht.1⟩
    | cons a qs => simp at ht
  rw [show vaddB21.1 = 21 by decide +kernel]
  exact hd

-- `vadd_acc21` (MojoProof/Kernels/VaddFoot.lean), deleted when `vadd_ptr21` read
-- `Kernel.Foot.acc_ptr` itself: its statement, from `Kernel.Foot.acc_ptr` at the walk
-- `vadd_walk21`.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M) (n : Nat)
    (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    ∀ x ∈ ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.effs,
      Kernel.Foot.PtrAt vaddF Kernels.vadd.fn_0 args Kernels.vadd.prog.layout k
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
          ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) x := by
  have := Kernel.Foot.acc_ptr (qb := [vaddB21]) vaddF_of hL (by decide +kernel) hP h hk hf hM n
    (vadd_walk21 hd).1 ⟨_, rfl⟩ vadd_path2_phi (vadd_walk21 hd).2
  rwa [Kernels.vadd_cell, id_eq] at this

/-- **Block 21's pointers at every start**: `Kernel.Foot.acc_ptr` (for every footprint) at the
walk `vadd_walk21`, read at block 21's three effects. At every
launch of `vaddF`'s launch test, arguments and memory of `vaddF.Pre`, start `(g, c)`, thread `k`
of `g` with frame `f`, memory `M` of `Kernel.Foot.Keeps` at `(· = k)` and step count `n` whose
entry block exits to block 21 (at thread `k`'s entry valuation on `M`), for each pair `(j, st)`
of `(2, false)`, `(4, false)` and `(7, true)` (the pointers of the loads at statements 3 and 5
and of the store at statement 8), a buffer `e` of `vaddF` that reads (`st` false) or writes (`st`
true) has an argument naming a block `cb`, `k` is below the count's argument (`Kernel.wordArg`,
parameter 3), and node `j` is the pointer `4 k` bytes into `cb` at block 21's entry valuation
along `[4, 21]`. Block 21's effects (by evaluation) and their statements' float type, generic
space and alignment 4 pick the case of `Kernel.Foot.PtrAt`; the extent is `vaddF_eq`'s. -/
theorem vadd_ptr21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M) (n : Nat)
    (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    ∀ x ∈ [(2, false), (4, false), (7, true)], ∃ e ∈ vaddF.bufs, ∃ cb,
      (if x.2 then e.writes else e.reads) = true ∧
      Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb ∧ k < Kernel.wordArg args 3 ∧
      (SVal.node x.1).eval ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
          ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) =
        .ok (.ptr ⟨cb, ((k * 4 : Nat) : Int)⟩) := by
  have hA := Kernel.Foot.acc_ptr (qb := [vaddB21]) vaddF_of hL (by decide +kernel) hP h hk hf hM n
    (vadd_walk21 hd).1 ⟨_, rfl⟩ vadd_path2_phi (vadd_walk21 hd).2
  rw [Kernels.vadd_cell, id_eq] at hA
  have heffs : vaddB21.2.2.effs =
      [.load 21 3 (.node 2), .load 21 5 (.node 4), .store 21 8 (.node 6) (.node 7)] := by
    decide +kernel
  have hE : ∀ x ∈ ([.load 21 3 (.node 2), .load 21 5 (.node 4), .store 21 8 (.node 6) (.node 7)] :
      List SEff), Kernel.Foot.PtrAt vaddF Kernels.vadd.fn_0 args Kernels.vadd.prog.layout k
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
          ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) x := by
    rw [← heffs]
    exact hA
  obtain ⟨-, -, hfn, -⟩ := vadd_start_thread hP h hk hf n
  obtain ⟨-, k2, -⟩ :=
    Valuation.lastWith_k false (Valuation.entry (c k) n M f) 4 vaddS4 [vaddB21]
  have hF : ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1.fn =
      Kernels.vadd.fn_0 := by rw [k2]; exact hfn
  have hsz : Kernels.vadd.prog.layout.stored (.fp .float) = 4 := by decide +kernel
  -- an element of a float at alignment 4 in space 0 is `4 k` bytes in, `k` below parameter 3
  have elem : ∀ {V : Valuation} {vs : List (Except Fault Val)} {st : Bool} {p : SVal},
      Kernel.Foot.ElemAt vaddF Kernels.vadd.fn_0 args Kernels.vadd.prog.layout k V vs st
        (.fp .float) 0 (some 4) p →
      ∃ e ∈ vaddF.bufs, ∃ cb, (if st then e.writes else e.reads) = true ∧
        Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb ∧ k < Kernel.wordArg args 3 ∧
        p.eval V vs = .ok (.ptr ⟨cb, ((k * 4 : Nat) : Int)⟩) := by
    rintro V vs st p ⟨e, he, cb, A, cnt, hr, hcb, -, -, -, -, -, -, -, hx, hk, hp⟩
    rw [hsz] at hx hp
    have hq : e.extent = .mul (.word 3) (.const 4) := by
      have he' := he
      rw [vaddF_eq.1] at he'
      simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
      rcases he' with rfl | rfl | rfl <;> rfl
    rw [hq] at hx
    injection hx with h1
    subst h1
    exact ⟨e, he, cb, hr, hcb, hk, hp⟩
  have load : ∀ pc j, (pc, j) ∈ [(3, 2), (5, 4)] → ∃ e ∈ vaddF.bufs, ∃ cb,
      (if false then e.writes else e.reads) = true ∧
      Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb ∧ k < Kernel.wordArg args 3 ∧
      (SVal.node j).eval ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
          ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) =
        .ok (.ptr ⟨cb, ((k * 4 : Nat) : Int)⟩) := by
    intro pc j hpj
    simp only [List.mem_cons, Prod.mk.injEq, List.not_mem_nil, or_false] at hpj
    obtain ⟨d', v', p', md', hs, hx⟩ : ∃ dst vol pv md, Kernels.vadd.fn_0.stmtAt 21 pc =
        some ⟨dst, .load vol (.fp .float) (.mk (.ptr 0) pv) (some 4), md⟩ ∧
        SEff.load 21 pc (.node j) ∈ ([.load 21 3 (.node 2), .load 21 5 (.node 4),
          .store 21 8 (.node 6) (.node 7)] : List SEff) := by
      rcases hpj with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
      · exact ⟨_, _, _, _, rfl, List.mem_cons_self⟩
      · exact ⟨_, _, _, _, rfl, List.mem_cons_of_mem _ List.mem_cons_self⟩
    obtain ⟨_, _, _, _, _, _, _, hst, ⟨r, b, hr, -⟩ | ⟨j', hj', hc⟩⟩ := hE _ hx
    · cases hr
    · rw [Valuation.stmt_of_fn hF hs] at hst
      cases hst
      rw [hj' (by decide +kernel)] at hc
      exact elem hc
  intro x hx
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
  rcases hx with rfl | rfl | rfl
  · exact load 3 2 List.mem_cons_self
  · exact load 5 4 (List.mem_cons_of_mem _ List.mem_cons_self)
  · obtain ⟨d8, v8, p8, p8', md8, hs8⟩ : ∃ dst vol pv pv' md, Kernels.vadd.fn_0.stmtAt 21 8 =
        some ⟨dst, .store vol (.mk (.fp .float) pv) (.mk (.ptr 0) pv') (some 4), md⟩ :=
      ⟨_, _, _, _, _, rfl⟩
    obtain ⟨_, _, _, _, _, _, _, _, hst, j', hj', hc⟩ :=
      hE _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
    rw [Valuation.stmt_of_fn hF hs8] at hst
    cases hst
    rw [hj' (by decide +kernel)] at hc
    exact elem hc

/-- **Block 21's loads at every start**: at every launch of `vaddF`'s launch test, arguments and
memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory `M` of
`Kernel.Foot.Keeps` at `(· = k)` and step count `n` whose entry block exits to block 21 (at thread
`k`'s entry valuation on `M`), for each triple `(pc, j, i)` of `(3, 2, 0)` and `(5, 4, 1)`, node
`pc` of block 21 is the load at statement `pc` through node `j`, and its entry in block 21's node
values at block 21's entry valuation along `[4, 21]` is a 32-bit word: thread `k`'s elements of the
inputs (parameters 0 and 1): `Kernel.Foot.load_words` (for every footprint) at the walk
`vadd_walk21`, the blocks before block 21 keeping data (`Kernel.Foot.walk_keepsData`), the two
loads being ones `Kernel.floatV` accepts at the float type (by evaluation). -/
theorem vadd_loads21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M) (n : Nat)
    (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    ∀ x ∈ [(3, 2, 0), (5, 4, 1)], ∃ b : BitVec 32,
      vaddB21.2.2.nodes[x.1]? = some (.load 21 x.1 (.node x.2.1)) ∧
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)[x.1]? =
        some (.ok (.bits 32 b)) := by
  intro x hx
  have key : vaddB21.2.2.nodes[x.1]? = some (.load 21 x.1 (.node x.2.1)) ∧
      Kernel.floatV Kernels.vadd.fn_0 2 0 [vaddB21.2.2, vaddS4] .float (.node x.1) = true := by
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl <;> decide +kernel
  obtain ⟨b, hb⟩ := Kernel.Foot.load_words (qb := [vaddB21]) vaddF_of hL (by decide +kernel)
    hP h hk hf hM n (vadd_walk21 hd).1 ⟨_, rfl⟩ vadd_path2_phi (vadd_walk21 hd).2
    (fun qs y h' => Kernel.Foot.walk_keepsData vaddF_of hL (by decide +kernel) hP h hk hf hM n
      (vadd_walk21 hd).1 ⟨_, rfl⟩ vadd_path2_phi (vadd_walk21 hd).2 rfl qs
      ((List.prefix_append qs [y]).trans h'))
    rfl 2 .float [vaddB21] (List.prefix_refl _) x.1 21 x.1 (.node x.2.1) key.1 key.2
  exact ⟨b, key.1, hb⟩

/-- **Block 21's `fadd` at every start**: under the premises of `vadd_loads21`, node 6 of block
21 is the `fadd` with flag `contract` of nodes 3 and 5, and its entry in block 21's node values at
block 21's entry valuation along `[4, 21]` is a 32-bit word: `Kernel.floatV_val` at the float
operand `Kernel.floatV` reads, its premise on the loads `Kernel.Foot.load_words`'. -/
theorem vadd_fadd21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M) (n : Nat)
    (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    ∃ r : BitVec 32,
      vaddB21.2.2.nodes[6]? = some (.fbin .fadd { contract := true } .float 6 (.node 3) (.node 5)) ∧
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)[6]? =
        some (.ok (.bits 32 r)) := by
  have hnd : vaddB21.2.2.nodes[6]? =
      some (.fbin .fadd { contract := true } .float 6 (.node 3) (.node 5)) := by decide +kernel
  obtain ⟨r, hr⟩ := Kernel.floatV_val (fn := Kernels.vadd.fn_0) (fuel := 2)
    (V := Valuation.entry (c k) n M f) (ft := .float) 8 (ps := [vaddB21]) vadd_path2_phi
    (by decide +kernel) (Kernel.Foot.load_words (qb := [vaddB21]) vaddF_of hL (by decide +kernel)
      hP h hk hf hM n (vadd_walk21 hd).1 ⟨_, rfl⟩ vadd_path2_phi (vadd_walk21 hd).2
      (fun qs y h' => Kernel.Foot.walk_keepsData vaddF_of hL (by decide +kernel) hP h hk hf hM n
        (vadd_walk21 hd).1 ⟨_, rfl⟩ vadd_path2_phi (vadd_walk21 hd).2 rfl qs
        ((List.prefix_append qs [y]).trans h'))
      rfl 2 .float) (v := .node 6) (by decide +kernel)
  have hord : Kernel.ordered vaddB21.2.2 = true := by decide +kernel
  have hv := Kernel.vals_ordered
    (V := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1)
    (S := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2) hord hnd
  simp only [SVal.eval, hv, Option.getD_some] at hr
  rw [hr] at hv
  exact ⟨r, hnd, hv⟩

/-- **Block 21's effects run at every start**: under the premises of `vadd_loads21`, the effects
of block 21 (the loads of nodes 3 and 5 and the store of node 6 at node 7) run from block 21's
entry valuation along `[4, 21]` to some memory: `Kernel.Foot.walk_run` (for every footprint) at
`vaddF` and the walk `vadd_walk21`, the stores' values `Kernel.Foot.store_vals`' (for every
footprint, the blocks before block 21 keeping data, `Kernel.Foot.walk_keepsData`). -/
theorem vadd_run21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M) (n : Nat)
    (hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21) :
    ∃ me, SEff.run ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)
      ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.effs = .ok me :=
  Kernel.Foot.walk_run (qb := [vaddB21]) vaddF_of hL (by decide +kernel) hP h hk hf hM n
    (vadd_walk21 hd).1 ⟨_, rfl⟩ vadd_path2_phi (vadd_walk21 hd).2
    fun lbl pc v p hs => (Kernel.Foot.store_vals vaddF_of hL (by decide +kernel) hP h hk hf hM n
      (vadd_walk21 hd).1 ⟨_, rfl⟩ vadd_path2_phi (vadd_walk21 hd).2
      (fun qs y h' => Kernel.Foot.walk_keepsData vaddF_of hL (by decide +kernel) hP h hk hf hM n
        (vadd_walk21 hd).1 ⟨_, rfl⟩ vadd_path2_phi (vadd_walk21 hd).2 rfl qs
        ((List.prefix_append qs [y]).trans h'))
      rfl lbl pc v p hs).imp fun _ ⟨hx', he⟩ =>
        ⟨hx', fun dst vol t pv sp pv' al md hs' => (he dst vol t pv sp pv' al md hs').1⟩

/-- **`RetWith.of_tree`'s premise `hE` at vector_addition's path `[4, 21, 31]`**: at every launch of
`vaddF`'s launch test, arguments and memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with
frame `f`, memory `M` of `Kernel.Foot.Keeps` at `(· = k)`, step count `n` and predicate `Q` on
memories that holds of every memory block 21's effects give at its entry valuation along `[4, 21]`:
for the first path of `Kernels.vadd.paths`, a walk from thread `k`'s entry valuation on `M` that
returns runs its last block's effects to a memory of `Q`. The walk's first step exits to block 21
(`WalkWith`), so block 21's effects run (`vadd_run21`); block 31 has no effects, so the path's last
memory is block 21's (`Valuation.intoWith_mem`, `Valuation.after_mem`). Not here: the second path
`[4, 22, 31]` (the step's runs are `Sym.WalkWith.run_last`'s for every path, `vadd_foot_step`),
and that a later thread's entry memory after other threads' stores is one
(`Kernel.Foot.Keeps.path`). -/
theorem vadd_ret21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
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
      Q me) :
    ∀ l ds S q, (l, ds, S) :: q = Kernels.vadd.paths.head! →
      WalkWith false (Valuation.entry (c k) n M f) ((l, ds, S) :: q) →
      ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.exit = .ret →
      ∃ me, SEff.run ((Valuation.entry (c k) n M f).lastWith false l S q).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S q).1
          ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.nodes)
        ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.effs = .ok me ∧ Q me := by
  intro l ds S q hq hw _
  have hps : Kernels.vadd.paths.head! = (4, vaddD4, vaddS4) ::
      (21, vaddB21.2.1, vaddB21.2.2) :: [Kernels.vadd.paths.head![2]!] := by decide +kernel
  rw [hps] at hq
  simp only [List.cons.injEq, Prod.mk.injEq] at hq
  obtain ⟨⟨rfl, rfl, rfl⟩, rfl⟩ := hq
  have hd := hw.2.1
  obtain ⟨me, hr⟩ := vadd_run21 hL hP h hk hf hM n hd
  have h31 : (Kernels.vadd.paths.head![2]!).2.2.effs = [] := by decide +kernel
  have hm : ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4
      [(21, vaddB21.2.1, vaddB21.2.2), Kernels.vadd.paths.head![2]!]).1.mem = me := by
    rw [← Valuation.after_mem hr]
    exact Valuation.intoWith_mem false
      ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1 21 vaddB21.2.2
  refine ⟨me, ?_, hQ me hr⟩
  show SEff.run _ _ (Kernels.vadd.paths.head![2]!).2.2.effs = _
  rw [h31, ← hm]
  rfl
-- `vadd_guard` (MojoProof/Kernels/VaddFoot.lean), the guards of vector_addition's two paths by
-- hand from the lemmas above, deleted when `Kernel.Foot.guard_of_foot` gave them for every
-- footprint with no `alloca` and no path whose last block exits by a `phi`: its statement, from
-- `Kernel.Foot.guard_of_foot` (its two premises by evaluation).
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M) (n : Nat) :
    ∀ p ∈ Kernels.vadd.paths, PathGuard false (Valuation.entry (c k) n M f) p :=
  Kernel.Foot.guard_of_foot vaddF_of (by decide +kernel) (by decide +kernel)
    hL hP rfl _ _ _ _ h _ hk _ _ hM hf n

-- `vadd_guard22` (a73a8c94, MojoProof/Kernels/VaddFoot.lean), deleted in 1f8c417b when
-- `vadd_guard` took both paths by `PathGuard.of_walk`: its old statement, at a memory with the
-- thread's own blocks only (`Kernel.Foot.guard_of_foot` asks `Kernel.Foot.Keeps`).
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x)
    (n : Nat) : PathGuard false (Valuation.entry (c k) n M f) Kernels.vadd.paths[1]! := by
  have hp2 : Kernels.vadd.paths[1]! = (4, vaddD4, vaddS4) ::
      [(22, [.mem []], ((Kernels.vadd.paths[1]!)[1]!).2.2),
        (31, [.mem []], ((Kernels.vadd.paths[1]!)[2]!).2.2)] := by decide +kernel
  have hnil : ∀ {V : Valuation} {vs : List (Except Fault Val)}, ∀ d ∈ [Cond.mem []],
      d.Holds V vs := fun d hd => by rw [List.mem_singleton.1 hd]; exact ⟨_, rfl⟩
  rw [hp2]
  refine PathGuard.of_walk (vadd_entry_holds hL hP h hk hf hM n).2 fun i hi _ _ => ?_
  rcases i with _ | _ | i
  · exact hnil
  · exact hnil
  · exact absurd hi (by simp)
end MojoProofTest.VaddBlocks
