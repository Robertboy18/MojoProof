import MojoProof.Kernels.Vadd
import MojoProof.Kernels.FootInv
import MojoProof.Kernels.FootPtr
import MojoProof.Kernels.FootStep

/-!
# vector_addition safe at every launch of its footprint's launch test

`Kernel.safe_of_foot` (MojoProof/Kernels/FootStep.lean) at vector_addition (`Kernels.vadd`,
MojoProof/Kernels/Vadd.lean), with what its premises need at this kernel. Blocks are named here
by the importer's labels 4, 21, 22 and 31, which are the text's `%4`, `%21`, `%30` and `%31`
(Vadd.lean's names), so the two paths are `[4, 21, 31]` and `[4, 22, 31]`:

* `vaddF`: its footprint, computed by `Kernel.footOf` from its two paths `Kernels.vadd.paths`
  (`vaddF_of`); `vaddF_eq`: its value, by evaluation. `vaddS4`, `vaddD4` and `vaddB21`: the
  entry block's summary and conditions and block 21 of the first path; `vadd_path2_phi`: no
  `phi` exit before the path's last block (`Kernel.footOf_phi`).
* `vadd_copy_round`: the copies of the pointer arguments decode back at every pointer
  (`Kernel.copyLoad_round`).
* `vadd_vals`, `vadd_start_thread` and `vadd_entry_holds`: at every start of a launch of
  `vaddF.launch` and every arguments and memory of `vaddF.Pre`, every node of the entry block has
  a value and every condition of its blocks holds.
* Block 21 at every start, on every memory that keeps the start's blocks for `vaddF` at the
  thread (`Kernel.Foot.Keeps` at `(· = k)`): its pointers (`vadd_acc21` and `vadd_ptr21`,
  `Kernel.Foot.acc_ptr` of MojoProof/Kernels/FootPtr.lean, for every footprint), blocks
  (`vadd_blocks21`), loads (`vadd_loads21`, `Kernel.Foot.ElemAt.load_at` of FootPtr.lean),
  `fadd` (`vadd_fadd21`), effects' run (`vadd_run21`, `Kernel.Foot.run_ptr` of FootPtr.lean)
  and the ret of the path `[4, 21, 31]` (`vadd_ret21`);
  `vadd_guard`: every path's guard (`PathGuard.of_walk`).
* `vadd_foot_step`: `Kernel.Foot.Step` at `vaddF`, at every start of a launch of `vaddF.launch`
  and every arguments and memory of `vaddF.Pre`: `Kernel.Foot.step_of_foot`
  (MojoProof/Kernels/FootStep.lean, for every footprint) at the guards `vadd_guard`.
* `vadd_safe_tree`: `Kernel.Safe` for the observation of the blocks at every launch of
  `vaddF.launch`, every arguments and memory of `vaddF.Pre` and every admission:
  `Kernel.safe_of_foot` at the guards `vadd_guard`.

One program, every launch: the guards are proved for this kernel's paths, the rest of the step
(the ret runs and the accesses) from the footprint's summaries for every footprint. No module of
the witness check imports this one. Its tests are in MojoProofTest/Foot.lean, FootObl.lean,
FootRun.lean and FootVals.lean.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

/-- **vector_addition's footprint**, computed by `Kernel.footOf` from its paths
`Kernels.vadd.paths` (`vaddF_of`; the empty footprint if it gave none). -/
def vaddF : Kernel.Foot :=
  (Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 Kernels.vadd.paths).getD
    ⟨[], [], fun _ => false⟩

/-- **`Kernel.footOf` accepts vector_addition's paths**, and `vaddF` is what it gives. -/
theorem vaddF_of : Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 Kernels.vadd.paths =
    some vaddF := rfl

/-- **The computed footprint's value**: `a` (parameter 0) and `b` (parameter 1) read and `out`
(parameter 2) written, each of extent the count (parameter 3) times 4 bytes, at alignment 4; the
count a 32-bit word below `2 ^ 31`; every access through a generic pointer (address space 0); the
inputs loaded with `!invariant.load` and the output not; the one-dimensional launch shape and
`Launch.valid` (the kernel has no launch limit, so its launch check passes on every block). By
evaluation. -/
theorem vaddF_eq : vaddF.bufs = [⟨0, .mul (.word 3) (.const 4), 4, true, false, 0, true⟩,
      ⟨1, .mul (.word 3) (.const 4), 4, true, false, 0, true⟩,
      ⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false⟩] ∧
    vaddF.scalars = [⟨3, 32, 2 ^ 31⟩] ∧ vaddF.launch = fun L => Kernel.oneD L && L.valid := by
  refine ⟨by decide +kernel, by decide +kernel, funext fun L => ?_⟩
  have hk : Kernels.vadd.fn_0.checkLaunch Kernels.vadd.prog.module L.block 4 = .ok () := rfl
  show (Kernel.oneD L && L.valid &&
      (Kernels.vadd.fn_0.checkLaunch Kernels.vadd.prog.module L.block 4).toBool) =
    (Kernel.oneD L && L.valid)
  rw [hk]
  exact Bool.and_true _

/-- vector_addition's summary of its entry block (block 4), the first block of each of its
paths. -/
def vaddS4 : Summary := Kernels.vadd.paths.head!.head!.2.2

/-- The conditions of vector_addition's entry block (block 4) on its first path
(`Kernels.vadd.paths`), the path through block 21, its access block. -/
def vaddD4 : List Cond := Kernels.vadd.paths.head!.head!.2.1

/-- Block 21 of vector_addition's first path, its label, conditions and summary: the block of
its loads and its store, whose index reads register 19 (`trunc` of it, node 0). -/
def vaddB21 : Nat × List Cond × Summary := Kernels.vadd.paths.head![1]!

/-- **No `phi` exit on vector_addition's first two blocks of its first path**, the blocks before
its last: `Kernel.footOf_phi` at `vaddF_of`, the footprint `Kernel.footOf` gives for the paths. -/
theorem vadd_path2_phi :
    ∀ b ∈ [(4, vaddD4, vaddS4), vaddB21], ∀ x d e, b.2.2.exit ≠ .phi x d e :=
  Kernel.footOf_phi vaddF_of (List.head!_mem_self (by decide +kernel))

/-- **vector_addition's copies decode back at every pointer** (`Kernel.copyLoad_round` with
`Layout.Codec.ptrArg`): for each `i` of 0, 1 and 2, statement `2 i` of its entry block is a load
at `Kernels.vadd.argTy` through register `2 - i`, the copy of parameter `2 - i`, that
`Kernel.copyLoad` accepts, and at every pointer `p` the struct `{ p, argTail }` (the form of its
struct arguments, `Kernels.vadd.args`) encodes at that type to `stored argTy` bytes that decode
back to it. -/
theorem vadd_copy_round : ∀ i ∈ [0, 1, 2], ∃ q, Kernels.vadd.fn_0.params[2 - i]? = some q ∧
    Kernels.vadd.fn_0.stmtAt 4 (2 * i) = some ⟨some (5 + 2 * i),
      .load false Kernels.vadd.argTy (.mk (.ptr 0) (.loc (2 - i))) (some 8), []⟩ ∧
    Kernel.copyLoad Kernels.vadd.prog.layout q Kernels.vadd.argTy 0 (some 8) [] = true ∧
    ∀ p : Ptr, q.byval? = some Kernels.vadd.argTy ∧ ∃ bs,
      Kernels.vadd.prog.layout.encode Kernels.vadd.argTy (.agg [.ptr p, Kernels.vadd.argTail]) =
        some bs ∧ bs.length = Kernels.vadd.prog.layout.stored Kernels.vadd.argTy ∧
      Kernels.vadd.prog.layout.decode Kernels.vadd.argTy bs =
        some (.agg [.ptr p, Kernels.vadd.argTail]) := by
  intro i hi
  have hc : Kernels.vadd.prog.layout.Codec Kernels.vadd.argTy
      (fun p : Ptr => Val.agg [.ptr p, Kernels.vadd.argTail]) :=
    Layout.Codec.ptrArg _ 0 (by decide +kernel) (by decide +kernel) rfl rfl rfl
  simp only [List.mem_cons, List.mem_nil_iff, or_false] at hi
  rcases hi with rfl | rfl | rfl <;>
    refine ⟨_, rfl, rfl, ?_, Kernel.copyLoad_round (sp := 0) (al := some 8) (md := []) ?_ hc⟩ <;>
      decide +kernel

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
branch's `icmp` (`Kernel.condDef_val`), the run of the block's effects, the three loads of the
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
  · obtain ⟨b, hb⟩ := Kernel.condDef_val (V := Valuation.entry (c k) n M f) (fuel := 2) (l := 4)
      (ds := vaddD4) (S := vaddS4) (ps := []) (c := .node 15) vaddF_of hL hn hsc hPr hfn hE
      (fun b hb => vadd_path2_phi b (by rw [List.mem_singleton.1 hb]; exact List.mem_cons_self))
      (by decide +kernel) (by decide +kernel)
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

/-- **Block 21's effects have their pointers at every start**: `Kernel.Foot.acc_ptr`
(MojoProof/Kernels/FootPtr.lean, for every footprint) at vector_addition's path `[4, 21, 31]` and
its prefix `[4, 21]`. At every launch of `vaddF`'s launch test, arguments and memory of
`vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory `M` of `Kernel.Foot.Keeps`
at `(· = k)` and step count `n` whose entry block exits to block 21 (at thread `k`'s entry
valuation on `M`), each effect of block 21 has its pointer (`Kernel.Foot.PtrAt`) at block 21's
entry valuation along `[4, 21]`. -/
theorem vadd_acc21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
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
  have hp1 : Kernels.vadd.paths.head! =
      (4, vaddD4, vaddS4) :: vaddB21 :: [Kernels.vadd.paths.head![2]!] := by decide +kernel
  exact Kernel.Foot.acc_ptr (l := 4) (ds := vaddD4) (S := vaddS4)
    (q := vaddB21 :: [Kernels.vadd.paths.head![2]!]) (qb := [vaddB21]) vaddF_of hL
    (by decide +kernel) hP h hk hf hM n
    (by rw [← hp1]; exact List.head!_mem_self (by decide +kernel)) ⟨_, rfl⟩ vadd_path2_phi
    (fun qs y hq => by
      obtain ⟨rfl, rfl⟩ : qs = [] ∧ y = vaddB21 := by
        obtain ⟨t, ht⟩ := hq
        cases qs with
        | nil =>
          simp only [List.nil_append, List.singleton_append, List.cons.injEq] at ht
          exact ⟨rfl, ht.1⟩
        | cons a qs => simp at ht
      rw [show vaddB21.1 = 21 by decide +kernel]
      exact hd)

/-- **Block 21's pointers at every start**: `vadd_acc21` (`Kernel.Foot.acc_ptr`, for every
footprint) read at its three effects. At every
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
  have hA := vadd_acc21 hL hP h hk hf hM n hd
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
    rintro V vs st p ⟨e, he, cb, A, q, hr, hcb, -, -, -, -, -, -, -, hx, hk, hp⟩
    rw [hsz] at hx hp
    have hq : e.extent = .mul (.word 3) (.const 4) := by
      have he' := he
      rw [vaddF_eq.1] at he'
      simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
      rcases he' with rfl | rfl | rfl <;> rfl
    rw [hq] at hx
    injection hx with h1
    injection h1 with h1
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
    obtain ⟨_, _, _, _, _, _, _, hst, ⟨r, b, hr, -⟩ | hc⟩ := hE _ hx
    · cases hr
    · rw [Valuation.stmt_of_fn hF hs] at hst
      cases hst
      exact elem hc
  intro x hx
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
  rcases hx with rfl | rfl | rfl
  · exact load 3 2 List.mem_cons_self
  · exact load 5 4 (List.mem_cons_of_mem _ List.mem_cons_self)
  · obtain ⟨d8, v8, p8, p8', md8, hs8⟩ : ∃ dst vol pv pv' md, Kernels.vadd.fn_0.stmtAt 21 8 =
        some ⟨dst, .store vol (.mk (.fp .float) pv) (.mk (.ptr 0) pv') (some 4), md⟩ :=
      ⟨_, _, _, _, _, rfl⟩
    obtain ⟨_, _, _, _, _, _, _, _, hst, hc⟩ :=
      hE _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ List.mem_cons_self))
    rw [Valuation.stmt_of_fn hF hs8] at hst
    cases hst
    exact elem hc

/-- **Block 21's memory has the blocks of the thread's entry memory**: at every valuation `V`,
block 21's entry memory along `[4, 21]` from `V` (`Valuation.lastWith false`) has the blocks of
`V`'s memory: the entry block's effects are loads (`Valuation.after_loads_blocks`, by
evaluation). With `Kernel.Foot.Keeps`, it gives the premise `hM` of
`Kernel.Foot.ElemAt.load_at` and `Kernel.Foot.Pre.store_at` at block 21. One program, every
valuation. -/
theorem vadd_blocks21 (V : Valuation) :
    (V.lastWith false 4 vaddS4 [vaddB21]).1.mem.blocks = V.mem.blocks :=
  (congrArg Mem.blocks (Valuation.intoWith_mem false _ 4 vaddS4)).trans
    (Valuation.after_loads_blocks (by decide +kernel))

/-- **Block 21's loads at every start**: at every launch of `vaddF`'s launch test, arguments and
memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory `M` of
`Kernel.Foot.Keeps` at `(· = k)` and step count `n` whose entry block exits to block 21 (at thread
`k`'s entry valuation on `M`), for each triple `(pc, j, i)` of `(3, 2, 0)` and `(5, 4, 1)`, node
`pc` of block 21 is the load at statement `pc` through node `j`, and its entry in block 21's node
values at block 21's entry valuation along `[4, 21]` is a 32-bit word: thread `k`'s elements of the
inputs (parameters 0 and 1). The pointer is `vadd_ptr21`'s, the memory's block of each input
`M`'s (`vadd_blocks21`), which is the caller's (`Kernel.Foot.Keeps` keeps the bytes of a buffer no
path writes), the load `Kernel.Foot.ElemAt.load_at` (for every footprint) at the float type,
the generic space and alignment 4 (`vaddF_eq`). -/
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
  obtain ⟨-, hPr, hfn, -⟩ := vadd_start_thread hP h hk hf n
  obtain ⟨k1, k2, -⟩ :=
    Valuation.lastWith_k false (Valuation.entry (c k) n M f) 4 vaddS4 [vaddB21]
  have key : ∀ x ∈ [(3, 2, 0), (5, 4, 1)],
      vaddB21.2.2.nodes[x.1]? = some (.load 21 x.1 (.node x.2.1)) ∧
      (x.2.1, false) ∈ [(2, false), (4, false), (7, true)] := by
    decide +kernel
  obtain ⟨hnd, hg⟩ := key x hx
  -- each input's block at block 21 is the caller's: no path writes it
  have hB : ∀ e ∈ vaddF.bufs, e.reads = true → ∀ cb,
      Kernel.argBlock Kernels.vadd.fn_0 args e.param = some cb →
      ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1.mem.blocks cb =
        m.blocks cb := by
    intro e he hr cb hcb
    have hwr : e.writes = false := by
      have he' := he
      rw [vaddF_eq.1] at he'
      simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
      rcases he' with rfl | rfl | rfl
      · rfl
      · rfl
      · exact absurd hr Bool.false_ne_true
    obtain ⟨cb', hcb', ⟨blk, hblk, -⟩, -⟩ := hP.bufs e he
    rw [hcb, Option.some.injEq] at hcb'
    subst hcb'
    obtain ⟨bs, hMb, hbs⟩ := hM.2 e he _ hcb blk (Grid.start_blocks h hblk)
    obtain rfl := hbs hwr
    rw [vadd_blocks21, hblk]
    exact hMb
  obtain ⟨e, he, cb, hr, hcb, hlt, hv⟩ := vadd_ptr21 hL hP h hk hf hM n hd _ hg
  change e.reads = true at hr
  dsimp only at hv
  have hx4 : e.extent = .mul (.word 3) (.const 4) ∧ e.space = 0 ∧ e.align = 4 := by
    have he' := he
    rw [vaddF_eq.1] at he'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
    rcases he' with rfl | rfl | rfl <;> exact ⟨rfl, rfl, rfl⟩
  have hsz : Kernels.vadd.prog.layout.stored (.fp .float) = 4 := by decide +kernel
  obtain ⟨dst, vol, pv, md, hst⟩ : ∃ dst vol pv md, Kernels.vadd.fn_0.stmtAt 21 x.1 =
      some ⟨dst, .load vol (.fp .float) (.mk (.ptr 0) pv) (some 4), md⟩ := by
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl <;> exact ⟨_, _, _, _, rfl⟩
  obtain ⟨v, hb, -, hw⟩ := Kernel.Foot.ElemAt.load_at (t := .fp .float) (sp := 0) (al := some 4)
    (p := .node x.2.1) hP
    ⟨e, he, cb, 4, 3, hr, hcb, hx4.2.1, .inl rfl, rfl, hx4.2.2, by rw [hsz]; decide,
      by rw [hsz], rfl, by rw [hsz]; exact hx4.1, hlt, by rw [hsz]; exact hv⟩
    (by rw [k1]; exact hPr) (Valuation.stmt_of_fn (by rw [k2]; exact hfn) hst) hB
  obtain ⟨b, rfl⟩ := hw .float rfl
  have hord : Kernel.ordered vaddB21.2.2 = true := by decide +kernel
  have hv' := Kernel.vals_ordered
    (V := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1)
    (S := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2) hord hnd
  rw [hb] at hv'
  exact ⟨b, hnd, hv'⟩

/-- **Block 21's `fadd` at every start**: under the premises of `vadd_loads21`, node 6 of block
21 is the `fadd` with flag `contract` of nodes 3 and 5, and its entry in block 21's node values at
block 21's entry valuation along `[4, 21]` is a 32-bit word: `Kernel.floatV_val` at the float
operand `Kernel.floatV` reads, whose premise on the loads holds at the two loads of block 21
(`vadd_loads21`), block 4 having none of a float. -/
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
  have h4 : ∀ j < 16, Kernel.floatV Kernels.vadd.fn_0 2 0
      ([(4, vaddD4, vaddS4)].map (·.2.2)).reverse .float (.node j) = false := by decide +kernel
  have h21 : ∀ j < 8, (vaddB21.2.2.nodes[j]?.any fun nd => nd matches .load ..) = true →
      j = 3 ∨ j = 5 := by decide +kernel
  obtain ⟨r, hr⟩ := Kernel.floatV_val (fn := Kernels.vadd.fn_0) (fuel := 2)
    (V := Valuation.entry (c k) n M f) (ft := .float) 8 (ps := [vaddB21]) vadd_path2_phi
    (by decide +kernel) (fun qs hq j lbl pc p hj h0 => by
      obtain rfl | ⟨t, rfl, ht⟩ := List.prefix_cons_iff.1 hq
      · have hlt : j < 16 := by
          have : j < vaddS4.nodes.length := (List.getElem?_eq_some_iff.1 hj).1
          rwa [show vaddS4.nodes.length = 16 by decide +kernel] at this
        rw [h4 j hlt] at h0
        cases h0
      · obtain rfl := List.prefix_nil.1 ht
        have hlt : j < 8 := by
          have : j < vaddB21.2.2.nodes.length := (List.getElem?_eq_some_iff.1 hj).1
          rwa [show vaddB21.2.2.nodes.length = 8 by decide +kernel] at this
        rcases h21 j hlt (by rw [show vaddB21.2.2.nodes[j]? = _ from hj]; rfl) with rfl | rfl
        · obtain ⟨x, -, hx⟩ := vadd_loads21 hL hP h hk hf hM n hd (3, 2, 0) (by simp)
          exact ⟨x, hx⟩
        · obtain ⟨y, -, hy⟩ := vadd_loads21 hL hP h hk hf hM n hd (5, 4, 1) (by simp)
          exact ⟨y, hy⟩) (v := .node 6) (by decide +kernel)
  have hord : Kernel.ordered vaddB21.2.2 = true := by decide +kernel
  have hv := Kernel.vals_ordered
    (V := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1)
    (S := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2) hord hnd
  simp only [SVal.eval, hv, Option.getD_some] at hr
  rw [hr] at hv
  exact ⟨r, hnd, hv⟩

/-- **Block 21's effects run at every start**: under the premises of `vadd_loads21`, the effects
of block 21 (the loads of nodes 3 and 5 and the store of node 6 at node 7) run from block 21's
entry valuation along `[4, 21]` to some memory: `Kernel.Foot.run_ptr` (for every footprint) at
`vaddF`, on its effects' pointers (`vadd_acc21`), the store's value `vadd_fadd21`'s word, which
the layout encodes as a `float`, and the start's blocks of the written output but for their
bytes, which `Kernel.Foot.Keeps` gives at `M` and the loads of the entry block keep
(`vadd_blocks21`). -/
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
      ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.effs = .ok me := by
  obtain ⟨-, hPr, hfn, -⟩ := vadd_start_thread hP h hk hf n
  obtain ⟨k1, k2, -⟩ :=
    Valuation.lastWith_k false (Valuation.entry (c k) n M f) 4 vaddS4 [vaddB21]
  obtain ⟨r, -, hv6⟩ := vadd_fadd21 hL hP h hk hf hM n hd
  have heffs : vaddB21.2.2.effs =
      [.load 21 3 (.node 2), .load 21 5 (.node 4), .store 21 8 (.node 6) (.node 7)] := by
    decide +kernel
  obtain ⟨d8, v8, p8, p8', md8, hs8⟩ : ∃ dst vol pv pv' md, Kernels.vadd.fn_0.stmtAt 21 8 =
      some ⟨dst, .store vol (.mk (.fp .float) pv) (.mk (.ptr 0) pv') (some 4), md⟩ :=
    ⟨_, _, _, _, _, rfl⟩
  have hF : ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1.fn =
      Kernels.vadd.fn_0 := by rw [k2]; exact hfn
  rw [SEff.run]
  refine Kernel.Foot.run_ptr hP (by rw [k1]; exact hPr) (vadd_acc21 hL hP h hk hf hM n hd)
    (fun lbl pc v p hx => ?_) fun e he _ cb hcb x hx =>
      (hM.2 e he cb hcb x (Grid.start_blocks h hx)).imp fun _ hb =>
        (congrFun (vadd_blocks21 (Valuation.entry (c k) n M f)) cb).trans hb.1
  change SEff.store lbl pc v p ∈ vaddB21.2.2.effs at hx
  rw [heffs] at hx
  rcases List.mem_cons.1 hx with hx | hx
  · cases hx
  rcases List.mem_cons.1 hx with hx | hx
  · cases hx
  rcases List.mem_cons.1 hx with hx | hx
  · cases hx
    refine ⟨.bits 32 r, SVal.eval_node hv6, fun _ _ _ _ _ _ _ _ hs => ?_⟩
    rw [Valuation.stmt_of_fn hF hs8] at hs
    cases hs
    simp only [Layout.encode]
    simp
    rfl
  · cases hx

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

/-- **`RetWith.of_tree`'s premise `hG` at vector_addition**: at every launch of `vaddF`'s launch
test, arguments and memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory
`M` of `Kernel.Foot.Keeps` at `(· = k)` (the start's memory, `Kernel.Foot.Keeps.refl`, among them)
and step count `n`, each path of `Kernels.vadd.paths` meets `PathGuard false` from thread `k`'s
entry valuation on `M` (`PathGuard.of_walk`). On both paths, the entry block's conditions
(`vadd_entry_holds`); on `[4, 21, 31]`, when the entry block exits to block 21, block 21's: the
run of its effects (`vadd_run21`) and the values of its eight nodes (nodes 0 and 1 by
`vadd_vals`, the `getelementptr`s 2, 4 and 7 by `vadd_ptr21`, the loads 3 and 5 by
`vadd_loads21`, the `fadd` 6 by `vadd_fadd21`); blocks 22 and 31 ask only that no effects
run. -/
theorem vadd_guard {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : Kernel.Foot.Keeps vaddF Kernels.vadd.fn_0 args g.mem (· = k) M) (n : Nat) :
    ∀ p ∈ Kernels.vadd.paths, PathGuard false (Valuation.entry (c k) n M f) p := by
  have hps : Kernels.vadd.paths = [Kernels.vadd.paths.head!, Kernels.vadd.paths[1]!] := by
    decide +kernel
  have hp1 : Kernels.vadd.paths.head! = (4, vaddD4, vaddS4) ::
      [(21, vaddB21.2.1, vaddB21.2.2), (31, [.mem []], (Kernels.vadd.paths.head![2]!).2.2)] := by
    decide +kernel
  have hp2 : Kernels.vadd.paths[1]! = (4, vaddD4, vaddS4) ::
      [(22, [.mem []], ((Kernels.vadd.paths[1]!)[1]!).2.2),
        (31, [.mem []], ((Kernels.vadd.paths[1]!)[2]!).2.2)] := by decide +kernel
  have h0 := (vadd_entry_holds hL hP h hk hf (hM.1 k rfl) n).2
  have hnil : ∀ {V : Valuation} {vs : List (Except Fault Val)}, ∀ d ∈ [Cond.mem []],
      d.Holds V vs := fun d hd => by rw [List.mem_singleton.1 hd]; exact ⟨_, rfl⟩
  intro p hp
  rw [hps] at hp
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl
  · rw [hp1]
    refine PathGuard.of_walk h0 fun i hi _ hd => ?_
    rcases i with _ | _ | i
    · replace hd : vaddS4.exit.dest (Valuation.entry (c k) n M f)
          (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = some 21 := hd
      show ∀ d ∈ vaddB21.2.1, d.Holds ((Valuation.entry (c k) n M f).intoWith false 4 vaddS4)
        (vals ((Valuation.entry (c k) n M f).intoWith false 4 vaddS4) vaddB21.2.2.nodes)
      have hD : vaddB21.2.1 = .mem vaddB21.2.2.effs ::
          (List.range 8).reverse.map (fun j => .ok (.node j)) := by decide +kernel
      obtain ⟨hn, hPr, hfn, hE, -, hsc⟩ := vadd_start_thread hP h hk hf n
      obtain ⟨-, h01⟩ := vadd_vals (V := Valuation.entry (c k) n M f) hL hn hsc hPr hfn hE
      intro d hd'
      rw [hD] at hd'
      simp only [List.mem_cons, List.mem_map, List.mem_reverse, List.mem_range] at hd'
      rcases hd' with rfl | ⟨j, hj, rfl⟩
      · exact vadd_run21 hL hP h hk hf hM n hd
      · have hv : ∃ v, (SVal.node j).eval ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4
            [vaddB21]).1 (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4
              [vaddB21]).1 ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4
              [vaddB21]).2.2.nodes) = .ok v := by
          interval_cases j
          · obtain ⟨v, hv⟩ := h01 0 (by decide)
            exact ⟨v, SVal.eval_node hv⟩
          · obtain ⟨v, hv⟩ := h01 1 (by decide)
            exact ⟨v, SVal.eval_node hv⟩
          · obtain ⟨_, -, _, -, -, -, hv⟩ := vadd_ptr21 hL hP h hk hf hM n hd (2, false) (by simp)
            exact ⟨_, hv⟩
          · obtain ⟨_, -, hv⟩ := vadd_loads21 hL hP h hk hf hM n hd (3, 2, 0) (by simp)
            exact ⟨_, SVal.eval_node hv⟩
          · obtain ⟨_, -, _, -, -, -, hv⟩ := vadd_ptr21 hL hP h hk hf hM n hd (4, false) (by simp)
            exact ⟨_, hv⟩
          · obtain ⟨_, -, hv⟩ := vadd_loads21 hL hP h hk hf hM n hd (5, 4, 1) (by simp)
            exact ⟨_, SVal.eval_node hv⟩
          · obtain ⟨_, -, hv⟩ := vadd_fadd21 hL hP h hk hf hM n hd
            exact ⟨_, SVal.eval_node hv⟩
          · obtain ⟨_, -, _, -, -, -, hv⟩ := vadd_ptr21 hL hP h hk hf hM n hd (7, true) (by simp)
            exact ⟨_, hv⟩
        exact hv
    · exact hnil
    · exact absurd hi (by simp)
  · rw [hp2]
    refine PathGuard.of_walk h0 fun i hi _ _ => ?_
    rcases i with _ | _ | i
    · exact hnil
    · exact hnil
    · exact absurd hi (by simp)

-- `vadd_guard22` (a73a8c94, this file), deleted in 1f8c417b when `vadd_guard` took both paths by
-- `PathGuard.of_walk`: its old statement, at a memory with the thread's own blocks only.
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

/-- **vector_addition's step** (`Kernel.Foot.Step`): at every launch of `vaddF`'s launch test,
arguments and memory of `vaddF.Pre` and start `(g, c)`, vector_addition's paths step at `vaddF`
with the thread's number as each buffer's index and width 4: `Kernel.Foot.step_of_foot` at
`vaddF_of`, the entry check (`Kernels.vadd.covers`) and no `alloca`s (by evaluation), at the
guards of its two paths, `vadd_guard`, proved by hand (width 4 is `Kernel.FootBuf.width` on
`vaddF`'s three buffers, by evaluation). One program, every launch. -/
theorem vadd_foot_step {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c)) :
    Kernel.Foot.Step vaddF Kernels.vadd.fn_0 args (fun _ => id) (fun _ => 4) false
      Kernels.vadd.paths g c :=
  Kernel.Foot.step_of_foot vaddF_of Kernels.vadd.covers (by decide +kernel) hL hP h
    (fun _ hk _ _ hM hf => vadd_guard hL hP h hk hf hM 0) (by decide +kernel)

/-- **vector_addition is safe at every launch of `vaddF`'s launch test** (`Kernel.Safe`), for every
launch `L` of `vaddF.launch`, arguments and memory of `vaddF.Pre` and admission `adm`, for the
observation of the blocks: at every admitted address choice and oracle the launch starts, and its
grid does not fault, race, break an `!invariant.load` promise or deadlock, terminates, and observes
one value of the blocks for every schedule. `Kernel.safe_of_foot`
(MojoProof/Kernels/FootStep.lean, for every footprint) at `vaddF_of`, the entry check
(`Kernels.vadd.covers`), the tree check and no `alloca`s (by evaluation), `vaddF.Pre`, the
kernel's check and its module's globals (none), `hfn` and `hsh`, each block of the shared memory
individually placeable (by `rfl` at every launch: with no globals the one block, the dynamic
one, has size 0, `dynSize`), and the guards of its two paths at every start, `vadd_guard`, the
one premise proved by hand. Its premises are the footprint's only, not `Map2.Pre`'s (the test
`MojoProofTest.SafeVadd.vadd_safe`); it says nothing of the output's bytes. One program, every
launch: the family theorem
`Kernel.safe_of_foot` but for the guards. -/
theorem vadd_safe_tree {L : Launch} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m) :
    Kernel.Safe Kernels.vadd.prog Kernels.vadd.fn_0 L args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_foot vaddF_of Kernels.vadd.covers (by decide +kernel) (by decide +kernel) hL hP
    rfl (fun g hg => by
      rw [show Kernels.vadd.prog.module.globals.toList = [] from rfl] at hg; cases hg)
    (fun _ _ _ _ hst _ hk _ _ hM hf => vadd_guard hL hP hst hk hf hM 0)

end MojoProof.Kernels
