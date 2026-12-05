import MojoProof.Kernels.Vadd
import MojoProof.Kernels.FootInv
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
* `vadd_index21_eval`: block 21's index is the thread's number (`Kernel.indexKey_eval`);
  `vadd_copy_round`: the copies of the pointer arguments decode back at every pointer
  (`Kernel.copyLoad_round`).
* `vadd_vals`, `vadd_start_thread` and `vadd_entry_holds`: at every start of a launch of
  `vaddF.launch` and every arguments and memory of `vaddF.Pre`, every node of the entry block has
  a value and every condition of its blocks holds.
* Block 21 at every start, on every memory that keeps the start's blocks for `vaddF` at the
  thread (`Kernel.Foot.Keeps` at `(· = k)`): its memory's shapes (`vadd_shape21`), base registers
  (`vadd_bases21`), count (`vadd_count21`), index (`vadd_index21`), `getelementptr`s
  (`vadd_gep_at`, `vadd_gep21`), blocks (`vadd_blocks21`), loads (`vadd_load_at`,
  `vadd_loads21`), `fadd` (`vadd_fadd21`), effects' run (`vadd_run21`) and the ret of the path
  `[4, 21, 31]` (`vadd_ret21`); `vadd_guard22` and `vadd_guard`: every path's guard.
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

/-- **vector_addition's index is the thread's number**: `Kernel.indexKey_eval` at the first two
blocks of its first path. Node 1 of block 21, the index of its loads and its store, the sign
extension to i64 of the truncation to i32 of register 19, is read by `Kernel.indexKey` with
truncation width 32; so at every launch of `vaddF`'s launch test, thread number `n` below its
thread count and below `2 ^ 31`, and valuation `V` of the program, the kernel and thread `n`'s
environment, its value at block 21's entry valuation, when it has one, is the i64 word of `n`.
-/
theorem vadd_index21_eval {L : Launch} {n : Nat} (hL : vaddF.launch L = true)
    (hn : n < volume L.grid * volume L.block) (h31 : n < 2 ^ 31) {V : Valuation}
    (hP : V.ctx.prog = Kernels.vadd.prog) (hF : V.fn = Kernels.vadd.fn_0)
    (hE : V.ctx.env = L.env n) {w : Val}
    (hw : (SVal.node 1).eval (V.lastWith false 4 vaddS4 [vaddB21]).1
        (vals (V.lastWith false 4 vaddS4 [vaddB21]).1
          (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) = .ok w) :
    w = .bits 64 (BitVec.ofNat 64 n) := by
  have hk : (Kernel.indexKey Kernels.vadd.prog Kernels.vadd.fn_0 2
      (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse (.node 1)).map (·.2) =
        some (some 32) := by decide +kernel
  obtain ⟨⟨k, tw⟩, hkey, htw⟩ := Option.map_eq_some_iff.1 hk
  exact Kernel.indexKey_eval (fuel := 2) (ds := vaddD4) vaddF_of hL hn vadd_path2_phi hkey
    (fun t ht => by cases htw; cases ht; exact h31) hP hF hE hw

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

/-- **`Kernel.total_vals` at vector_addition's entry block and block 21**: at every launch of
`vaddF`'s launch test, thread number `n` below its thread count and valuation `V` of the program,
the kernel and thread `n`'s environment whose register of each integer scalar parameter holds a
word of its width, the entry block's nodes 6 to 15 (the count's `sext`, the calls of `tid.x`,
`ntid.x` and `ctaid.x`, their casts, the global index's `mul` and `add`, and the branch's
`icmp slt`) have their values in its node values at `V`, and block 21's nodes 0 and 1 (the
`trunc` and the `sext` of the index register) in block 21's node values at its entry valuation:
register 19 holds the entry block's node 14 there (`Kernel.resolve_lastWith`), which has a value.
The nodes, their kinds and `Kernel.total` by evaluation. The other nodes of the two blocks are
not `Kernel.stepKind`'s: the entry block's nodes 0 to 5 are the loads of the arguments' copies and
their `extractvalue`s; block 21's nodes 2, 4 and 7 are `getelementptr`s, 3 and 5 loads, and 6 the
`fadd` of the loads. -/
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
  have hx1 : ∀ b ∈ [(4, vaddD4, vaddS4)], ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
    vadd_path2_phi b (by rw [List.mem_singleton.1 hb]; exact List.mem_cons_self)
  obtain ⟨b3, hb3⟩ := hsc 3 3 32 (by decide +kernel) (by decide) (by decide +kernel)
  have key4 : ∀ k ∈ List.range' 6 10,
      vaddS4.nodes[k]? = some (vaddS4.nodes.getD k (.call 0 0)) ∧
      Kernel.stepKind (vaddS4.nodes.getD k (.call 0 0)) = true ∧
      Kernel.total Kernels.vadd.prog Kernels.vadd.fn_0 2 [3]
        (([(4, vaddD4, vaddS4)]).map (·.2.2)).reverse (.node k) = true ∧
      ∀ y ∈ Kernel.totalOps (vaddS4.nodes.getD k (.call 0 0)),
        (∃ k' ∈ List.range' 6 10, y = .node k') ∨ y = .reg 3 := by
    decide +kernel
  have hord4 : Kernel.ordered vaddS4 = true := by decide +kernel
  have h4 := Kernel.total_vals (fuel := 2) (sc := [3]) (l := 4) (ds := vaddD4) (S := vaddS4)
    (ps := []) (J := List.range' 6 10) vaddF_of hL hn hsc hP hF hE hx1 hord4 fun k hk => by
      obtain ⟨h1, h2, h3, h4⟩ := key4 k hk
      refine ⟨_, h1, h2, h3, fun y hy => (h4 y hy).imp id fun h => ?_⟩
      subst h
      exact ⟨.bits 32 b3, by simp [Valuation.lastWith, SVal.eval, hb3, pure, Except.pure]⟩
  refine ⟨h4, ?_⟩
  have hr := Kernel.resolve_lastWith (V := V) (l := 4) (ds := vaddD4) (S := vaddS4) 2
    vadd_path2_phi (.reg 19)
  have hres : Kernel.resolve 2 (([(4, vaddD4, vaddS4), vaddB21]).map (·.2.2)).reverse (.reg 19) =
      some (.inr ([vaddS4], .node 14)) := by decide +kernel
  rw [hres] at hr
  obtain ⟨qs, -, hq, he⟩ := hr
  obtain rfl : qs = [] := by simpa using congrArg List.length hq
  obtain ⟨v14, hv14⟩ := h4 14 (by decide)
  have hv14' : (vals (V.lastWith false 4 vaddS4 []).1
      (V.lastWith false 4 vaddS4 []).2.2.nodes)[14]? = some (.ok v14) := hv14
  rw [SVal.eval_node hv14'] at he
  have h19 : ∃ x, (SVal.reg 19).eval (V.lastWith false 4 vaddS4 [vaddB21]).1
      (vals (V.lastWith false 4 vaddS4 [vaddB21]).1
        (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) = .ok x := by
    revert he
    cases (SVal.reg 19).eval (V.lastWith false 4 vaddS4 [vaddB21]).1
        (vals (V.lastWith false 4 vaddS4 [vaddB21]).1
          (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) with
    | ok x => exact fun _ => ⟨x, rfl⟩
    | error e => intro he; simp [Except.toOption] at he
  have key21 : ∀ k ∈ [0, 1],
      vaddB21.2.2.nodes[k]? = some (vaddB21.2.2.nodes.getD k (.call 0 0)) ∧
      Kernel.stepKind (vaddB21.2.2.nodes.getD k (.call 0 0)) = true ∧
      Kernel.total Kernels.vadd.prog Kernels.vadd.fn_0 2 [3]
        (([(4, vaddD4, vaddS4), vaddB21]).map (·.2.2)).reverse (.node k) = true ∧
      ∀ y ∈ Kernel.totalOps (vaddB21.2.2.nodes.getD k (.call 0 0)),
        (∃ k' ∈ [0, 1], y = .node k') ∨ y = .reg 19 := by
    decide +kernel
  have hord : Kernel.ordered vaddB21.2.2 = true := by decide +kernel
  exact Kernel.total_vals (fuel := 2) (sc := [3]) (ds := vaddD4) (J := [0, 1]) vaddF_of hL hn hsc
    hP hF hE vadd_path2_phi hord fun k hk => by
      obtain ⟨h1, h2, h3, h4⟩ := key21 k hk
      refine ⟨_, h1, h2, h3, fun y hy => (h4 y hy).imp id fun h => ?_⟩
      subst h
      exact h19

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
branch's `icmp` (`Kernel.condDef_eval`), the run of the block's effects, the three loads of the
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
  · obtain ⟨w, hw⟩ := hall 15 (by decide +kernel)
    have hc : Kernel.condDef Kernels.vadd.prog Kernels.vadd.fn_0 2 [3]
        (([(4, vaddD4, vaddS4)]).map (·.2.2)).reverse (.node 15) = true := by decide +kernel
    have hsc' : ∀ r q, Kernel.paramOf Kernels.vadd.fn_0 r = some q → [3].contains q = true →
        ∃ w b, (Valuation.entry (c k) n M f).regs r = some (.bits w b) := by
      intro r q hq hc
      obtain rfl : q = 3 := by simpa using hc
      obtain ⟨b, hb⟩ := hsc r 3 32 hq hc (by decide +kernel)
      exact ⟨32, b, hb⟩
    obtain ⟨b, rfl⟩ := Kernel.condDef_eval (ps := []) (ds := vaddD4) vaddF_of hL hn hsc' hPr hfn hE
      (fun b hb => vadd_path2_phi b (by rw [List.mem_singleton.1 hb]; exact List.mem_cons_self))
      hc (SVal.eval_node hw)
    exact ⟨1, b, SVal.eval_node hw⟩
  · refine SEff.run_loads ?_ _
    intro e he
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he
    rcases he with rfl | rfl | rfl
    · exact ⟨_, _, _, _, rfl, (hcopy 0 (by decide)).choose_spec⟩
    · exact ⟨_, _, _, _, rfl, (hcopy 1 (by decide)).choose_spec⟩
    · exact ⟨_, _, _, _, rfl, (hcopy 2 (by decide)).choose_spec⟩
  · obtain ⟨v, hv⟩ := hall j (by rw [show vaddS4.nodes.length = 16 by decide +kernel]; exact hj)
    exact ⟨v, SVal.eval_node hv⟩

/-- **Block 21's memory keeps the caller's buffers' shapes**: at every arguments and memory `m` of
`vaddF.Pre`, launch, address choice and oracle whose start gives `(g, c)`, thread `k`, frame `f`,
memory `M` of `Kernel.Foot.Keeps` at `(· = k)` (with the start's block of each buffer but for its
bytes) and step count `n`, for each buffer of `vaddF`, its argument names a block `cb`
(`Kernel.argBlock`) at which block 21's entry memory along `[4, 21]` from thread `k`'s entry
valuation on `M` has `m`'s shape (`Mem.SameShape`): the start keeps the block
(`Kernel.Foot.Pre.start_shape`), `M` has it but for its bytes, which a shape does not read, and the
entry block's effects, the three loads of the copies, keep every shape (`Kernel.lastWith_sameShape`;
no `alloca`'s, by evaluation). It is the premise `hM` of `Kernel.Foot.Pre.gep_node` at block 21. -/
theorem vadd_shape21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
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

/-- **Block 21's base registers are the buffers' pointers**: at every arguments and memory of
`vaddF.Pre`, launch, address choice and oracle whose start gives `(g, c)`, thread `k` of `g` with
frame `f`, memory `M` with each block of the start's memory that thread `k` owns (its copies of the
arguments) and step count `n`, for each `i` of 0, 1 and 2, parameter `2 - i`'s argument names a
block `cb` (`Kernel.argBlock`), and register `6 + 2 i` (the `extractvalue` at index 0 of the copy of
parameter `2 - i`) holds the pointer to `cb` at offset 0 at block 21's entry valuation along
`[4, 21]` from thread `k`'s entry valuation on `M`. The register is the entry block's node `2 i + 1`
there (`Kernel.resolve_lastWith`), the `extractvalue` of node `2 i`, the load of the copy
(`Kernel.copyLoad_start` on `M`, its round trip from `vaddF.Pre`), so the buffer's pointer
(`Kernel.Foot.Pre.copyBase_start` on `M`). It is the premise `hb` of
`Kernel.Foot.Pre.gep_node` at block 21. -/
theorem vadd_bases21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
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
  have key : ∀ i ∈ [0, 1, 2], vaddS4.nodes[2 * i]? = some (.load 4 (2 * i) (.reg (2 - i))) ∧
      vaddS4.nodes[2 * i + 1]? = some (.extract [0] (.node (2 * i))) ∧
      Kernel.resolve 2 (((4, vaddD4, vaddS4) :: [vaddB21]).map (·.2.2)).reverse
        (.reg (6 + 2 * i)) = some (.inr ([vaddS4], .node (2 * i + 1))) ∧
      Kernels.vadd.fn_0.params[2 - i]?.map (·.name) = some (some (2 - i)) ∧
      (Kernels.vadd.fn_0.params.take (2 - i)).all (·.name != some (2 - i)) = true ∧
      ∃ e ∈ vaddF.bufs, e.param = 2 - i := by
    decide +kernel
  obtain ⟨hn0, hn1, hres, hname, hu, e, he, hep⟩ := key i hi
  obtain ⟨q, hq, hst, hcl, hrt⟩ := vadd_copy_round i hi
  obtain ⟨cb, hcb, -⟩ := hP.bufs e he
  rw [hep] at hcb
  have hlen : args.length = 4 := hP.arity.trans (by decide +kernel)
  obtain ⟨v, hv⟩ : ∃ v, args[2 - i]? = some v := ⟨_, List.getElem?_eq_getElem (by omega)⟩
  have hr : q.name = some (2 - i) := by
    rw [hq] at hname
    simpa using hname
  have hround := Kernel.Foot.Pre.copy_round hP hq (hrt ⟨0, 0⟩).1 hv
  obtain ⟨t, ts, hty⟩ : ∃ t ts, Kernels.vadd.argTy = .struct (t :: ts) := ⟨_, _, rfl⟩
  have hal : Kernels.vadd.prog.layout.alignOf (some 8) Kernels.vadd.argTy ∣
      2 ^ (Kernels.vadd.prog.layout.ptr 0).1 := by decide +kernel
  have hord4 : Kernel.ordered vaddS4 = true := by decide +kernel
  have hl := Kernel.copyLoad_start h hk hf hq hr hu hst hcl hv hround hal hM n
    (vals (Valuation.entry (c k) n M f) vaddS4.nodes)
  have e0 := Kernel.vals_ordered (V := Valuation.entry (c k) n M f) hord4 hn0
  rw [hl] at e0
  rw [hty] at hst hcl hround hal
  have hx : (SNode.extract [0] (.node (2 * i))).eval (Valuation.entry (c k) n M f)
      (vals (Valuation.entry (c k) n M f) vaddS4.nodes) = .ok (.ptr ⟨cb, 0⟩) :=
    Kernel.Foot.Pre.copyBase_start h hk hf hq hr hu hst hcl hv hround hal hcb hM n
      (SVal.eval_node e0)
  have e1 := Kernel.vals_ordered (V := Valuation.entry (c k) n M f) hord4 hn1
  rw [hx] at e1
  have hr' := Kernel.resolve_lastWith (V := Valuation.entry (c k) n M f) (l := 4)
    (ds := vaddD4) (S := vaddS4) 2 vadd_path2_phi (.reg (6 + 2 * i))
  rw [hres] at hr'
  obtain ⟨qs, -, hqs, he'⟩ := hr'
  obtain rfl : qs = [] := by simpa using congrArg List.length hqs
  have e1' : (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 []).1
      ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 []).2.2.nodes)[2 * i + 1]? =
      some (.ok (.ptr ⟨cb, 0⟩)) := e1
  rw [SVal.eval_node e1'] at he'
  refine ⟨cb, hcb, ?_⟩
  revert he'
  cases (SVal.reg (6 + 2 * i)).eval
      ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
      (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1
        ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) with
  | ok x => intro he'; simp only [Except.toOption, Option.some.injEq] at he'; rw [he']
  | error e => intro he'; simp [Except.toOption] at he'

/-- **The guard bounds the thread's number at every start**: at every launch of `vaddF`'s
launch test, arguments and memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame
`f`, memory `M` and step count `n`, if the entry block's exit at thread `k`'s entry valuation on
`M` goes to block 21 (`Exit.dest`: the run takes the path `[4, 21, 31]`), then `k` is below
the count's argument (`Kernel.wordArg`, parameter 3), which is below `2 ^ 31` (the scalar's bound
in `vaddF`). `Kernel.Foot.Pre.taken_lt` at the entry block: the exit takes node 15, the
`icmp slt` of the global index (node 14, `Kernel.isGidx`) and the count's `sext`, as true to
block 21 (`Kernel.taken`), and `Kernel.guardCount` reads the count's parameter 3 there; the
count's register holds its argument (`vadd_start_thread`). It is the premise `hn` of
`Kernel.Foot.Pre.gep_node` at block 21. -/
theorem vadd_count21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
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
        (([(4, vaddD4, vaddS4)].map (·.2.2)).reverse, .node 15)) = some (3, 32) := by
    decide +kernel
  obtain ⟨kk, hky, hg⟩ := Option.bind_eq_some_iff.1 hkg
  have hlt := Kernel.Foot.Pre.taken_lt (fuel := 2) (l := 4) (ds := vaddD4) (S := vaddS4)
    (ps := []) (ps₁ := []) (ps₂ := []) (V := Valuation.entry (c k) n M f) (l' := 21)
    vaddF_of hL hP hn hx1 (List.prefix_refl _) (List.prefix_refl _) hPr hfn hE
    (by decide +kernel) hky hg
    (show Kernel.taken vaddS4.exit (some 21) = some (.node 15) by decide +kernel) hd hs hr
  refine ⟨hlt, ?_⟩
  obtain ⟨v, hv, hvb⟩ := hP.scalars _ hs
  simp only [Kernel.wordArg, hv]
  exact hvb

/-- **Block 21's index is the thread's number at every start**: at every launch of `vaddF`'s
launch test, arguments and memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame
`f`, memory `M` and step count `n` whose entry block exits to block 21 (at thread `k`'s entry
valuation on `M`), node 1 of block 21 (the `sext` to
i64 of the `trunc` to i32 of register 19, the global index) is the i64 word of `k` at block 21's
entry valuation along `[4, 21]` from thread `k`'s entry valuation on `M`, and
`k < 2 ^ 31`. It has a value there (`vadd_vals`: `Kernel.total` accepts it), which is the word
(`vadd_index21_eval`, `Kernel.indexKey_eval`: the round trip of the `trunc` and the `sext` below
`2 ^ 31`, from `vadd_count21`). It is the premise `hi` of `Kernel.Foot.Pre.gep_node` at block
21. -/
theorem vadd_index21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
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
  obtain ⟨hn, hPr, hfn, hE, -, hsc⟩ := vadd_start_thread hP h hk hf n
  obtain ⟨hlt, h31⟩ := vadd_count21 hL hP h hk hf n hd
  have hk31 : k < 2 ^ 31 := lt_trans hlt h31
  obtain ⟨-, h21⟩ := vadd_vals (V := Valuation.entry (c k) n M f) hL hn hsc hPr hfn hE
  obtain ⟨w, hw⟩ := h21 1 (by decide)
  have hw' := SVal.eval_node
    (V := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1) hw
  obtain rfl := vadd_index21_eval (V := Valuation.entry (c k) n M f) hL hn hk31 hPr
    hfn hE hw'
  exact ⟨hw', hk31⟩

/-- **A `getelementptr` of a float on a buffer of `vaddF` at block 21**: `Kernel.Foot.Pre.gep_node`
at vector_addition. For every arguments and memory `m` of `vaddF.Pre`, buffer `e` of `vaddF`
whose argument names block `cb`, valuation `V` of the program and kernel, node values, statement
`pc` of block 21 that is a `getelementptr` of a float through a generic pointer at one index,
operands `base` and `idx`, and index `k` below the count's argument and `2 ^ 31`: if `idx` is
`k`'s i64 word, `base` the pointer to `cb` at offset 0 and `V`'s memory has `m`'s shape at `cb`,
the node `SNode.gep 21 pc base idx` is the pointer `4 k` bytes into `cb` (each buffer's extent is
the count times 4 bytes in space 0, `vaddF_eq`). -/
theorem vadd_gep_at {args : List Val} {m : Mem} {V : Valuation}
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
  have hg := Kernel.Foot.Pre.gep_node (P := Kernels.vadd.prog) (src := .fp .float) (q := 3) hP
    he (by rw [hsz]; exact hx.1) (by rw [hsz]; decide) (.inl hx.2)
    (by rw [hx.2]; decide +kernel) hk (by omega) hfn hPr hst' hi hcb hb hM
  rw [hsz] at hg
  exact hg

/-- **Block 21's `getelementptr`s at every start**: at every launch of `vaddF`'s launch test,
arguments and memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory `M` of
`Kernel.Foot.Keeps` at `(· = k)` and step count `n` whose entry block exits to block 21 (at thread
`k`'s entry valuation on `M`), for each pair `(pc, i)` of `(7, 0)`, `(4, 1)` and `(2, 2)`, parameter
`2 - i`'s argument names a block `cb`, node `pc` of block 21 is the `getelementptr` at statement
`pc` on register `6 + 2 i` at index node 1, and its entry in block 21's node values at block 21's
entry valuation along `[4, 21]` is the pointer `4 k` bytes into `cb`: the element of thread `k` in
the output (node 7, parameter 2) and the inputs (nodes 4 and 2, parameters 1 and 0).
`Kernel.Foot.Pre.gep_node` (`vadd_gep_at`) with its four inputs: the index (`vadd_index21`), the
bound (`vadd_count21`), the base (`vadd_bases21`) and the memory's shape (`vadd_shape21`). Not here:
that a thread's entry memory after the other threads' runs is one (`Kernel.Foot.Keeps.path`). -/
theorem vadd_gep21 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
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
  obtain ⟨-, hPr, hfn, -⟩ := vadd_start_thread hP h hk hf n
  obtain ⟨hi, hk31⟩ := vadd_index21 hL hP h hk hf n hd
  obtain ⟨hlt, -⟩ := vadd_count21 hL hP h hk hf n hd
  obtain ⟨k1, k2, -⟩ :=
    Valuation.lastWith_k false (Valuation.entry (c k) n M f) 4 vaddS4 [vaddB21]
  have key : ∀ x ∈ [(7, 0), (4, 1), (2, 2)],
      vaddB21.2.2.nodes[x.1]? = some (.gep 21 x.1 (.reg (6 + 2 * x.2)) (.node 1)) ∧
      x.2 ∈ [0, 1, 2] ∧ ∃ e ∈ vaddF.bufs, e.param = 2 - x.2 := by
    decide +kernel
  obtain ⟨hnd, hi3, e, he, hep⟩ := key x hx
  obtain ⟨cb, hcb, hbase⟩ := vadd_bases21 hP h hk hf (hM.1 k rfl) n x.2 hi3
  obtain ⟨dst, fl, pv, ix, md, hst⟩ : ∃ dst fl pv ix md, Kernels.vadd.fn_0.stmtAt 21 x.1 =
      some ⟨dst, .gep fl (.fp .float) (.mk (.ptr 0) pv) [ix], md⟩ := by
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl | rfl <;> exact ⟨_, _, _, _, _, rfl⟩
  obtain ⟨cb', hcb', hM⟩ := vadd_shape21 hP h k f hM n e he
  rw [hep, hcb] at hcb'
  cases hcb'
  have hg := vadd_gep_at hP he (by rw [hep]; exact hcb) (by rw [k1]; exact hPr)
    (by rw [k2]; exact hfn) hst hlt hk31 hi hbase hM
  have hord : Kernel.ordered vaddB21.2.2 = true := by decide +kernel
  have hv := Kernel.vals_ordered
    (V := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1)
    (S := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2) hord hnd
  rw [hg] at hv
  exact ⟨cb, hcb, hnd, hv⟩

/-- **Block 21's memory has the blocks of the thread's entry memory**: at every valuation `V`,
block 21's entry memory along `[4, 21]` from `V` (`Valuation.lastWith false`) has the blocks of
`V`'s memory: the entry block's effects are loads (`Valuation.after_loads_blocks`, by
evaluation). With `Kernel.Foot.Keeps`, it gives the premise `hM` of `Kernel.Foot.Pre.load_at` and
`Kernel.Foot.Pre.store_at` at block 21. One program, every valuation. -/
theorem vadd_blocks21 (V : Valuation) :
    (V.lastWith false 4 vaddS4 [vaddB21]).1.mem.blocks = V.mem.blocks :=
  (congrArg Mem.blocks (Valuation.intoWith_mem false _ 4 vaddS4)).trans
    (Valuation.after_loads_blocks (by decide +kernel))

/-- **A load of a float from an input buffer of `vaddF` at block 21**: `Kernel.Foot.Pre.load_at`
at vector_addition. For every arguments and memory `m` of `vaddF.Pre`, read buffer `e` of `vaddF`
whose argument names block `cb`, valuation `V` of the program and kernel whose block `cb` is
`m`'s, node values, statement `pc` of block 21 that loads a float through a generic pointer with
alignment 4, operand `p` and element `k` below the count's argument: if `p` is the pointer `4 k`
bytes into `cb`, the node `SNode.load 21 pc p` is a 32-bit word (each buffer's extent is the count
times 4 bytes in space 0 with alignment 4, `vaddF_eq`; the loaded value is defined,
`Kernel.load_fp_bits`). -/
theorem vadd_load_at {args : List Val} {m : Mem} {V : Valuation}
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
  have hsz : Kernels.vadd.prog.layout.size (.fp .float) = 4 := by decide +kernel
  have hal : Kernels.vadd.prog.layout.alignOf (some 4) (.fp .float) = 4 := by decide +kernel
  obtain ⟨v, hl, hd⟩ := Kernel.Foot.Pre.load_at (t := .fp .float) (q := 3) (A := 4) hP he hr
    (by rw [hsz]; exact hx.1) (by decide +kernel) (by rw [hsz]; decide) (.inl hx.2.1)
    (by rw [hx.2.2]) (by rw [hsz]) hk hcb hM V.ctx.who
  rw [hsz, hx.2.1] at hl
  obtain ⟨b, rfl⟩ := Kernel.load_fp_bits hl hd
  exact ⟨b, SNode.eval_load_at hfn hPr hst hp (by rw [hal]; exact hl) (by simp [Val.defined])⟩

/-- **Block 21's loads at every start**: at every launch of `vaddF`'s launch test, arguments and
memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory `M` of
`Kernel.Foot.Keeps` at `(· = k)` and step count `n` whose entry block exits to block 21 (at thread
`k`'s entry valuation on `M`), for each triple `(pc, j, i)` of `(3, 2, 0)` and `(5, 4, 1)`, node
`pc` of block 21 is the load at statement `pc` through node `j`, and its entry in block 21's node
values at block 21's entry valuation along `[4, 21]` is a 32-bit word: thread `k`'s elements of the
inputs (parameters 0 and 1). The pointer is `vadd_gep21`'s, the memory's block of the input `M`'s
(`vadd_blocks21`), which is the caller's (`Kernel.Foot.Keeps` keeps the bytes of a buffer no path
writes), the load `vadd_load_at`. -/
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
  obtain ⟨hlt, -⟩ := vadd_count21 hL hP h hk hf n hd
  obtain ⟨k1, k2, -⟩ :=
    Valuation.lastWith_k false (Valuation.entry (c k) n M f) 4 vaddS4 [vaddB21]
  have key : ∀ x ∈ [(3, 2, 0), (5, 4, 1)],
      vaddB21.2.2.nodes[x.1]? = some (.load 21 x.1 (.node x.2.1)) ∧
      (x.2.1, 2 - x.2.2) ∈ [(7, 0), (4, 1), (2, 2)] ∧ 2 - (2 - x.2.2) = x.2.2 ∧
      ∃ e ∈ vaddF.bufs, e.param = x.2.2 ∧ e.reads = true ∧ e.writes = false := by
    decide +kernel
  obtain ⟨hnd, hg, hpar, e, he, hep, hr, hwr⟩ := key x hx
  obtain ⟨cb, hcb, -, hv⟩ := vadd_gep21 hL hP h hk hf hM n hd _ hg
  simp only [hpar] at hcb hv
  obtain ⟨cb', hcb', ⟨blk, hblk, -⟩, -⟩ := hP.bufs e he
  have e' : cb' = cb := by
    rw [hep, hcb] at hcb'
    exact (Option.some.inj hcb').symm
  rw [e'] at hblk
  obtain ⟨bs, hMb, hbs⟩ := hM.2 e he cb (by rw [hep]; exact hcb) blk (Grid.start_blocks h hblk)
  obtain rfl := hbs hwr
  have hB : ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1.mem.blocks cb =
      m.blocks cb := by
    rw [vadd_blocks21, hblk]
    exact hMb
  obtain ⟨dst, vol, pv, md, hst⟩ : ∃ dst vol pv md, Kernels.vadd.fn_0.stmtAt 21 x.1 =
      some ⟨dst, .load vol (.fp .float) (.mk (.ptr 0) pv) (some 4), md⟩ := by
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
    rcases hx with rfl | rfl <;> exact ⟨_, _, _, _, rfl⟩
  obtain ⟨b, hb⟩ := vadd_load_at hP he hr (by rw [hep]; exact hcb) (by rw [k1]; exact hPr)
    (by rw [k2]; exact hfn) hB hst hlt (SVal.eval_node hv)
  have hord : Kernel.ordered vaddB21.2.2 = true := by decide +kernel
  have hv' := Kernel.vals_ordered
    (V := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1)
    (S := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2) hord hnd
  rw [hb] at hv'
  exact ⟨b, hnd, hv'⟩

/-- **Block 21's `fadd` at every start**: under the premises of `vadd_loads21`, node 6 of block
21 is the `fadd` with flag `contract` of nodes 3 and 5, and its entry in block 21's node values at
block 21's entry valuation along `[4, 21]` is a 32-bit word: the two loads' words
(`vadd_loads21`) and `SNode.eval_fbin_bits`. -/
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
  obtain ⟨x, -, hx⟩ := vadd_loads21 hL hP h hk hf hM n hd (3, 2, 0) (by simp)
  obtain ⟨y, -, hy⟩ := vadd_loads21 hL hP h hk hf hM n hd (5, 4, 1) (by simp)
  have hnd : vaddB21.2.2.nodes[6]? =
      some (.fbin .fadd { contract := true } .float 6 (.node 3) (.node 5)) := by decide +kernel
  obtain ⟨r, hr⟩ := SNode.eval_fbin_bits (ft := .float) (op := .fadd) (fm := { contract := true })
    (n := 6) (by decide) (by decide) (x := x) (y := y) (SVal.eval_node hx) (SVal.eval_node hy)
  have hord : Kernel.ordered vaddB21.2.2 = true := by decide +kernel
  have hv := Kernel.vals_ordered
    (V := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1)
    (S := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).2.2) hord hnd
  rw [hr] at hv
  exact ⟨r, hnd, hv⟩

/-- **Block 21's effects run at every start**: under the premises of `vadd_loads21`, the effects
of block 21 (the loads of nodes 3 and 5 and the store of node 6 at node 7) run from block 21's
entry valuation along `[4, 21]` to some memory: the loads through `vadd_gep21`'s pointers only log
their accesses (`SEff.apply_load_at`), and the store of `vadd_fadd21`'s word at the output's
pointer succeeds (`Kernel.Foot.Pre.store_at` on the output buffer, parameter 2, at the memory
after the two logs, which has `M`'s blocks, `vadd_blocks21`, so the start's block of the output
but for its bytes, `Kernel.Foot.Keeps`; `SEff.apply_store_ex`). -/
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
  obtain ⟨hlt, -⟩ := vadd_count21 hL hP h hk hf n hd
  obtain ⟨k1, k2, -⟩ :=
    Valuation.lastWith_k false (Valuation.entry (c k) n M f) 4 vaddS4 [vaddB21]
  obtain ⟨cb, hcb, -, hv7⟩ := vadd_gep21 hL hP h hk hf hM n hd (7, 0) (by simp)
  replace hcb : Kernel.argBlock Kernels.vadd.fn_0 args 2 = some cb := hcb
  obtain ⟨cb1, -, -, hv4⟩ := vadd_gep21 hL hP h hk hf hM n hd (4, 1) (by simp)
  obtain ⟨cb0, -, -, hv2⟩ := vadd_gep21 hL hP h hk hf hM n hd (2, 2) (by simp)
  obtain ⟨r, -, hv6⟩ := vadd_fadd21 hL hP h hk hf hM n hd
  have heffs : vaddB21.2.2.effs =
      [.load 21 3 (.node 2), .load 21 5 (.node 4), .store 21 8 (.node 6) (.node 7)] := by
    decide +kernel
  obtain ⟨e, he, hep, hw⟩ : ∃ e ∈ vaddF.bufs, e.param = 2 ∧ e.writes = true := by decide +kernel
  have hx : e.extent = .mul (.word 3) (.const 4) ∧ e.space = 0 ∧ e.align = 4 := by
    have he' := he
    rw [vaddF_eq.1] at he'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at he'
    rcases he' with rfl | rfl | rfl <;> exact ⟨rfl, rfl, rfl⟩
  have hsz : Kernels.vadd.prog.layout.size (.fp .float) = 4 := by decide +kernel
  have hal : Kernels.vadd.prog.layout.alignOf (some 4) (.fp .float) = 4 := by decide +kernel
  obtain ⟨d3, v3, p3, md3, hs3⟩ : ∃ dst vol pv md, Kernels.vadd.fn_0.stmtAt 21 3 =
      some ⟨dst, .load vol (.fp .float) (.mk (.ptr 0) pv) (some 4), md⟩ := ⟨_, _, _, _, rfl⟩
  obtain ⟨d5, v5, p5, md5, hs5⟩ : ∃ dst vol pv md, Kernels.vadd.fn_0.stmtAt 21 5 =
      some ⟨dst, .load vol (.fp .float) (.mk (.ptr 0) pv) (some 4), md⟩ := ⟨_, _, _, _, rfl⟩
  obtain ⟨d8, v8, p8, p8', md8, hs8⟩ : ∃ dst vol pv pv' md, Kernels.vadd.fn_0.stmtAt 21 8 =
      some ⟨dst, .store vol (.mk (.fp .float) pv) (.mk (.ptr 0) pv') (some 4), md⟩ :=
    ⟨_, _, _, _, _, rfl⟩
  have hF : ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1.fn =
      Kernels.vadd.fn_0 := by rw [k2]; exact hfn
  have hPr' : ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1.ctx.prog =
      Kernels.vadd.prog := by rw [k1]; exact hPr
  have h1 := SEff.apply_load_at
    (m := ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1.mem) hF hs3
    (SVal.eval_node hv2)
  obtain ⟨M1, h1, hb1⟩ := (⟨_, h1, rfl⟩ : ∃ M1, _ = Except.ok M1 ∧
    M1.blocks = ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1.mem.blocks)
  have h2 := SEff.apply_load_at (m := M1) hF hs5 (SVal.eval_node hv4)
  obtain ⟨M2, h2, hb2⟩ := (⟨_, h2, rfl⟩ : ∃ M2, _ = Except.ok M2 ∧ M2.blocks = M1.blocks)
  obtain ⟨M', hM'⟩ := Kernel.Foot.Pre.store_at (t := .fp .float) (q := 3) (A := 4) hP he hw
    (by rw [hsz]; exact hx.1) (by rw [hsz]; decide) (.inl hx.2.1) (by rw [hx.2.2]) (by rw [hsz])
    hlt (by rw [hep]; exact hcb) (M := M2)
    (fun x hx => (hM.2 e he cb (by rw [hep]; exact hcb) x (Grid.start_blocks h hx)).imp
      fun _ hb => ((congrFun (hb2.trans hb1) cb).trans
        (congrFun (vadd_blocks21 (Valuation.entry (c k) n M f)) cb)).trans hb.1)
    ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4 [vaddB21]).1.ctx.who
    (v := .bits 32 r) (by simp only [Layout.encode]; simp; rfl)
  rw [hsz, hx.2.1] at hM'
  obtain ⟨M'', h3⟩ := SEff.apply_store_ex hF hPr' hs8 (SVal.eval_node hv6) (SVal.eval_node hv7)
    ⟨M', by rw [hal]; exact hM'⟩
  refine ⟨M'', ?_⟩
  rw [SEff.run]
  show vaddB21.2.2.effs.foldlM _ _ = _
  rw [heffs]
  exact SEff.foldlM_cons_ok h1 (SEff.foldlM_cons_ok h2 (SEff.foldlM_cons_ok h3 rfl))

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

/-- **`PathGuard` of vector_addition's path `[4, 22, 31]`**: at every launch of `vaddF`'s launch
test, arguments and memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`,
memory `M` with each block of the start's memory that thread `k` owns (the start's memory, or the
memory after a run of the other threads, `Grid.start_others_keep`) and step count `n`, the second
path of `Kernels.vadd.paths` meets `PathGuard false` from thread `k`'s entry valuation on `M`: the
entry block's conditions (`vadd_entry_holds`), and blocks 22 and 31 ask only that no effects
run. -/
theorem vadd_guard22 {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {M : Mem} (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x)
    (n : Nat) : PathGuard false (Valuation.entry (c k) n M f) Kernels.vadd.paths[1]! := by
  have hp2 : Kernels.vadd.paths[1]! = (4, vaddD4, vaddS4) ::
      (22, [.mem []], ((Kernels.vadd.paths[1]!)[1]!).2.2) ::
      [(31, [.mem []], ((Kernels.vadd.paths[1]!)[2]!).2.2)] := by decide +kernel
  rw [hp2]
  exact ⟨(vadd_entry_holds hL hP h hk hf hM n).2, fun _ =>
    ⟨fun d hd => by rw [List.mem_singleton.1 hd]; exact ⟨_, rfl⟩,
     fun _ d hd => by rw [List.mem_singleton.1 hd]; exact ⟨_, rfl⟩⟩⟩

/-- **`RetWith.of_tree`'s premise `hG` at vector_addition**: at every launch of `vaddF`'s launch
test, arguments and memory of `vaddF.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory
`M` of `Kernel.Foot.Keeps` at `(· = k)` (the start's memory, `Kernel.Foot.Keeps.refl`, among them)
and step count `n`, each path of `Kernels.vadd.paths` meets `PathGuard false` from thread `k`'s
entry valuation on `M`. On `[4, 21, 31]`: the entry block's conditions (`vadd_entry_holds`); when it
exits to block 21, block 21's: the run of its effects (`vadd_run21`) and the values of its eight
nodes (nodes 0 and 1 by `vadd_vals`, the `getelementptr`s 2, 4 and 7 by `vadd_gep21`, the loads 3
and 5 by `vadd_loads21`, the `fadd` 6 by `vadd_fadd21`); block 31 asks only that no effects run. On
`[4, 22, 31]`: `vadd_guard22`. -/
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
      (21, vaddB21.2.1, vaddB21.2.2) :: [(31, [.mem []], (Kernels.vadd.paths.head![2]!).2.2)] := by
    decide +kernel
  intro p hp
  rw [hps] at hp
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl
  · rw [hp1]
    refine ⟨(vadd_entry_holds hL hP h hk hf (hM.1 k rfl) n).2,
      fun hd => ⟨?_, fun _ d hd' => ?_⟩⟩
    · have hD : vaddB21.2.1 = .mem vaddB21.2.2.effs ::
          (List.range 8).reverse.map (fun j => .ok (.node j)) := by decide +kernel
      obtain ⟨hn, hPr, hfn, hE, -, hsc⟩ := vadd_start_thread hP h hk hf n
      obtain ⟨-, h01⟩ := vadd_vals (V := Valuation.entry (c k) n M f) hL hn hsc hPr hfn hE
      intro d hd'
      rw [hD] at hd'
      simp only [List.mem_cons, List.mem_map, List.mem_reverse, List.mem_range] at hd'
      rcases hd' with rfl | ⟨j, hj, rfl⟩
      · exact vadd_run21 hL hP h hk hf hM n hd
      · have hv : ∃ v, (vals ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4
            [vaddB21]).1 ((Valuation.entry (c k) n M f).lastWith false 4 vaddS4
              [vaddB21]).2.2.nodes)[j]? = some (.ok v) := by
          interval_cases j
          · exact h01 0 (by decide)
          · exact h01 1 (by decide)
          · obtain ⟨_, -, -, hv⟩ := vadd_gep21 hL hP h hk hf hM n hd (2, 2) (by simp)
            exact ⟨_, hv⟩
          · obtain ⟨_, -, hv⟩ := vadd_loads21 hL hP h hk hf hM n hd (3, 2, 0) (by simp)
            exact ⟨_, hv⟩
          · obtain ⟨_, -, -, hv⟩ := vadd_gep21 hL hP h hk hf hM n hd (4, 1) (by simp)
            exact ⟨_, hv⟩
          · obtain ⟨_, -, hv⟩ := vadd_loads21 hL hP h hk hf hM n hd (5, 4, 1) (by simp)
            exact ⟨_, hv⟩
          · obtain ⟨_, -, hv⟩ := vadd_fadd21 hL hP h hk hf hM n hd
            exact ⟨_, hv⟩
          · obtain ⟨_, -, -, hv⟩ := vadd_gep21 hL hP h hk hf hM n hd (7, 0) (by simp)
            exact ⟨_, hv⟩
        obtain ⟨v, hv⟩ := hv
        exact ⟨v, SVal.eval_node hv⟩
    · rw [List.mem_singleton.1 hd']
      exact ⟨_, rfl⟩
  · exact vadd_guard22 hL hP h hk hf (hM.1 k rfl) n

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
kernel's check and its module's globals (none), and the guards of its two paths at every start,
`vadd_guard`, the one premise proved by hand. Its premises are the footprint's only, not
`Map2.Pre`'s (the test `MojoProofTest.SafeVadd.vadd_safe`); it says nothing of the output's
bytes. One program, every launch: the family theorem `Kernel.safe_of_foot` but for the guards. -/
theorem vadd_safe_tree {L : Launch} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m) :
    Kernel.Safe Kernels.vadd.prog Kernels.vadd.fn_0 L args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_foot vaddF_of Kernels.vadd.covers (by decide +kernel) (by decide +kernel) hL hP
    rfl (fun g hg => by
      rw [show Kernels.vadd.prog.module.globals.toList = [] from rfl] at hg; cases hg)
    (fun _ _ _ _ hst _ hk _ _ hM hf => vadd_guard hL hP hst hk hf hM 0)

end MojoProof.Kernels
