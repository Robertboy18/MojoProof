import MojoProof.Kernels.FootVals
import MojoProof.Kernels.FootSafe

/-!
# The invariant over a footprint's threads

The relations over every footprint of the theorem over a launch family (docs/proofs/safe.md,
"The theorem over a launch family (plan)"): the memory the other threads leave a thread, the
accesses of the threads that have run, which give the final trace's race freedom and its
`!invariant.load` promises, and the invariant over the threads they give from each thread's step.
No module of the witness check imports it.

* `Sym.Kernel.Foot.Pre.start_bufs`: at a start from a memory of `Kernel.Foot.Pre`, each buffer's
  block is owned by every thread and read-only where the footprint does not write the buffer
  (`Mem.Buffer`, `Sem.Grid.start_blocks`).
* `Sym.noAlloca_mem`: no block of a path of `noAlloca` paths has an `alloca`'s effect.
* `Sym.Kernel.Foot.Keeps`: a memory that has the start's blocks that a set of threads own, and
  each buffer's block but for its bytes, its bytes where the footprint does not write the buffer.
  `Sym.Kernel.Foot.Keeps.refl`, `Sym.Kernel.Foot.Keeps.mono`, `Sym.Kernel.Foot.Keeps.of_blocks`:
  the start's memory has it, at each smaller set, and so does a memory of the same blocks.
* `Sym.Kernel.Foot.Keeps.store`, `Sym.Kernel.Foot.Keeps.apply`, `Sym.Kernel.Foot.Keeps.foldlM`,
  `Sym.Kernel.Foot.Keeps.after`, `Sym.Kernel.Foot.Keeps.lastWith`, `Sym.Kernel.Foot.Keeps.path`:
  a thread outside the set keeps it, by a store, an effect other than an `alloca`'s, a block's
  effects, along a path and on the path's last block's run.
* `Sym.Kernel.Foot.Accs`: the accesses of a trace by threads below a count, plain reads of blocks
  no written buffer names, or accesses of a written buffer's element at the thread's index and
  the buffer's element width.
* `Sym.Kernel.Foot.Accs.nil`, `Sym.Kernel.Foot.Accs.read`, `Sym.Kernel.Foot.Accs.write`,
  `Sym.Kernel.Foot.Accs.mono`: the empty trace has them; a plain read of a block no written
  buffer names, and an access of a thread's element of a written buffer, keep them; they hold at
  every larger count.
* `Sym.Kernel.Foot.Accs.racy_kept`: where each written buffer's index is injective and the
  buffers' blocks are distinct, a trace of `Kernel.Foot.Accs` is race-free under the premises of
  `Sem.racy_iff` and keeps the `!invariant.load` promises (`Sem.kept_of_split`).
* `Sym.Kernel.Foot.EffAt`: an effect at a footprint's place, an implication: a load or store
  whose statement is one and whose pointer has an address is a load of a block no written buffer
  names, or a load or store of the thread's element of a written buffer, of its element width and
  without `!invariant.load`; an effect whose statement is not one, or whose pointer has no
  address, meets it and logs no access.
* `Sym.Kernel.Foot.Accs.apply`, `Sym.Kernel.Foot.Accs.foldlM`, `Sym.Kernel.Foot.Accs.after`,
  `Sym.Kernel.Foot.Accs.path`: for every footprint, an effect, a block's effects and a thread's
  run of a path whose effects are at the footprint's places keep `Kernel.Foot.Accs`: the
  accesses part of `Kernel.Foot.Step` at each path, from the places of its effects.
* `Sym.Kernel.Foot.Step`: a footprint's step of one thread at a start, the kernel's own part:
  the guards of its paths, the run of each one's last block and the accesses it adds.
* `Sym.Kernel.Foot.H_of_step`: from the step, the premise `H` of `Sym.Kernel.safe_of_tree` at the
  invariant `Kernel.Foot.Keeps` at the threads still to run and `Kernel.Foot.Accs` at those run;
  `Sym.Kernel.Foot.safe_of_step`: `Kernel.Safe` from the step, the start and the checks.

Their instance is vector_addition (MojoProof/Kernels/VaddFoot.lean, `vadd_foot_step` and
`vadd_safe_tree`; MojoProofTest/FootVals.lean, `vadd_H`), whose step is
`Kernel.Foot.step_of_foot`'s for every footprint (MojoProof/Kernels/FootStep.lean: the ret runs
from the entry check, the accesses `Kernel.Foot.Accs.path`'s at the places of the effects,
`Kernel.Foot.effAt_path`) at the guards of its two paths, proved by hand.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The start keeps the buffers' blocks shared**: for every footprint `F`, kernel `fn`, layout,
arguments `args` and memory `m` of `F.Pre`, and program, launch, address choice and oracle whose
start from `m` gives grid `g`: for each buffer `e` of `F` whose argument names block `cb`
(`Kernel.argBlock`), the block `x` of `g`'s memory at `cb` is owned by every thread
(`Owner.all`) and is read-only unless `F` writes `e`. `F.Pre`'s field `bufs` gives `m`'s block
there (`Mem.Buffer`), which the start keeps (`Grid.start_blocks`). -/
theorem Kernel.Foot.Pre.start_bufs {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (hP : F.Pre fn l args m) {prog : Program} {L : Launch} {ch : Nat → Nat}
    {oracle : Nat → Nat → Nat} {g : Grid} {cx : Nat → Ctx}
    (h : Grid.start prog fn L args m ch oracle = .ok (g, cx)) :
    ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      g.mem.blocks cb = some x → x.owner = .all ∧ x.readOnly = !e.writes := by
  intro e he cb hcb x hx
  obtain ⟨cb', hcb', ⟨y, hy, -, -, hyo, hyr, -⟩, -⟩ := hP.bufs e he
  rw [hcb] at hcb'
  cases hcb'
  rw [Grid.start_blocks h hy] at hx
  cases hx
  exact ⟨hyo, hyr⟩

/-- No summary of a path of `paths` has an `alloca`'s effect (`noAlloca`): for every list of
paths with `noAlloca` and path `p` of it, no block of `p` has one (`SEff.allocates`). -/
theorem noAlloca_mem {paths : List (List (Nat × List Cond × Summary))}
    (hn : noAlloca paths = true) {p : List (Nat × List Cond × Summary)} (hp : p ∈ paths) :
    ∀ x ∈ p, SEff.allocates x.2.2.effs = false := by
  intro x hx
  have := List.all_eq_true.1 (List.all_eq_true.1 hn p hp) x hx
  simpa using this

/-- **A memory that keeps a start's blocks for a footprint**: for footprint `F`, kernel `fn`,
arguments `args`, memory `m₀` (the start's), set `T` of thread numbers and memory `M`, `M` has
each block of `m₀` that a thread of `T` owns (`Owner.thread`), as it is, and, for each buffer `e`
of `F` whose argument names block `cb` (`Kernel.argBlock`), `m₀`'s block at `cb` but for its
bytes, its own bytes where `F` does not write `e`. At `T` the threads still to run, it is what
the other threads' runs keep (`Kernel.Foot.Keeps.path`); `m₀` has it (`Kernel.Foot.Keeps.refl`).
It says nothing of the other blocks, nor of the bytes of a written buffer. -/
def Kernel.Foot.Keeps (F : Kernel.Foot) (fn : Func) (args : List Val) (m₀ : Mem)
    (T : Nat → Prop) (M : Mem) : Prop :=
  (∀ j, T j → ∀ b x, m₀.blocks b = some x → x.owner = .thread j → M.blocks b = some x) ∧
  ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb →
    ∀ x, m₀.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
      (e.writes = false → bs = x.bytes)

/-- **A memory keeps its own blocks**: for every footprint, kernel, arguments, memory `m₀` and
set of threads, `m₀` is a `Kernel.Foot.Keeps` of `m₀` (each block as it is). -/
theorem Kernel.Foot.Keeps.refl {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ : Mem}
    {T : Nat → Prop} : Kernel.Foot.Keeps F fn args m₀ T m₀ :=
  ⟨fun _ _ _ _ h _ => h, fun _ _ _ _ x hx => ⟨x.bytes, hx, fun _ => rfl⟩⟩

/-- **`Kernel.Foot.Keeps` at a set of threads holds at each smaller set**: for every footprint,
kernel, arguments, memories `m₀` and `M`, and sets `T` and `T'` of threads with each thread of
`T'` in `T`. -/
theorem Kernel.Foot.Keeps.mono {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ M : Mem}
    {T T' : Nat → Prop} (h : Kernel.Foot.Keeps F fn args m₀ T M) (hT : ∀ j, T' j → T j) :
    Kernel.Foot.Keeps F fn args m₀ T' M :=
  ⟨fun j hj => h.1 j (hT j hj), h.2⟩

/-- **A memory with the blocks of a `Kernel.Foot.Keeps` is one**: for every footprint, kernel,
arguments, memory `m₀`, set of threads and memories `M` and `M'` with `M'.blocks = M.blocks`. -/
theorem Kernel.Foot.Keeps.of_blocks {F : Kernel.Foot} {fn : Func} {args : List Val}
    {m₀ M M' : Mem} {T : Nat → Prop} (h : Kernel.Foot.Keeps F fn args m₀ T M)
    (hb : M'.blocks = M.blocks) : Kernel.Foot.Keeps F fn args m₀ T M' := by
  refine ⟨fun j hj b x hx ho => ?_, fun e he cb hcb x hx => ?_⟩
  · rw [hb]
    exact h.1 j hj b x hx ho
  · rw [hb]
    exact h.2 e he cb hcb x hx

/-- **A store by a thread outside the set keeps `Kernel.Foot.Keeps`**: for every footprint `F`,
kernel `fn`, arguments `args`, memory `m₀` whose block at each buffer `e`'s argument is read-only
unless `F` writes `e` (`hB`; `Kernel.Foot.Pre.start_bufs` at a start), set `T` of threads, memory
`M` of `Kernel.Foot.Keeps` and store by a thread `w` not in `T` that succeeds with `M'`, `M'` is
one. The store passed its check (`Mem.store_inv`, `Mem.check_inv`): its block admits `w`, so it
is no block a thread of `T` owns, and it is writable, so at a buffer's block `F` writes the
buffer; it changes only that block's bytes (`Mem.store_blocks_self`, `Block.put`) and keeps the
other blocks (`Mem.store_blocks`). -/
theorem Kernel.Foot.Keeps.store {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ M M' : Mem}
    {T : Nat → Prop}
    (hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      m₀.blocks cb = some x → x.readOnly = !e.writes)
    {l : Layout} {w : Who} {a : Nat} {t : Ty} {v : Val} {p : Ptr} {al : Option Nat}
    {op : Option RmwOp} (hw : ¬ T w.thread) (h : M.store l w a t v p al op = .ok M')
    (hM : Kernel.Foot.Keeps F fn args m₀ T M) : Kernel.Foot.Keeps F fn args m₀ T M' := by
  obtain ⟨blk, bs, hc, hro, -, -⟩ := Mem.store_inv h
  obtain ⟨hblk, -, had, -⟩ := Mem.check_inv hc
  obtain ⟨B, bs', hB1, hB2⟩ := Mem.store_blocks_self h
  rw [hblk] at hB1
  cases hB1
  refine ⟨fun j hj b x hx ho => ?_, fun e he cb hcb x hx => ?_⟩
  · have hb := hM.1 j hj b x hx ho
    by_cases hq : p.block = b
    · subst hq
      rw [hblk] at hb
      cases hb
      rw [ho] at had
      simp only [Owner.admits, beq_iff_eq] at had
      subst had
      exact absurd hj hw
    · rw [Mem.store_blocks h hq]
      exact hb
  · obtain ⟨bs0, hbs0, hw0⟩ := hM.2 e he cb hcb x hx
    by_cases hq : p.block = cb
    · subst hq
      rw [hblk] at hbs0
      cases hbs0
      refine ⟨_, hB2, fun hwe => ?_⟩
      have h1 : x.readOnly = true := by simp [hB e he _ hcb x hx, hwe]
      have h2 : x.readOnly = false := hro
      rw [h1] at h2
      cases h2
    · rw [Mem.store_blocks h hq]
      exact ⟨bs0, hbs0, hw0⟩

/-- **An effect of a thread outside the set keeps `Kernel.Foot.Keeps`**: under `hB` of
`Kernel.Foot.Keeps.store`, for every valuation `V` whose thread is not in `T`, node values,
effect other than an `alloca`'s or a lifetime marker's (`SEff.allocates`) and memory `M` of
`Kernel.Foot.Keeps`, the memory the effect gives from `M` is one: a `load` only logs
(`SEff.apply_load_blocks`), a `store` is the semantics' store (`Kernel.Foot.Keeps.store`). -/
theorem Kernel.Foot.Keeps.apply {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ M M' : Mem}
    {T : Nat → Prop}
    (hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      m₀.blocks cb = some x → x.readOnly = !e.writes)
    {V : Valuation} {vs : List (Except Fault Val)} {e : SEff} (hV : ¬ T V.ctx.who.thread)
    (ha : SEff.allocates [e] = false) (h : e.apply V vs M = .ok M')
    (hM : Kernel.Foot.Keeps F fn args m₀ T M) : Kernel.Foot.Keeps F fn args m₀ T M' := by
  cases e with
  | load lbl pc p => exact hM.of_blocks (SEff.apply_load_blocks h)
  | store lbl pc v p =>
    simp only [SEff.apply] at h
    split at h
    · obtain ⟨x, -, h⟩ := Except.bind_eq_ok.1 h
      obtain ⟨y, -, h⟩ := Except.bind_eq_ok.1 h
      obtain ⟨q, -, h⟩ := Except.bind_eq_ok.1 h
      exact hM.store hB hV h
    · cases h
  | alloca | live => cases ha

/-- **Effects of a thread outside the set keep `Kernel.Foot.Keeps`**: under `hB` of
`Kernel.Foot.Keeps.store`, for every valuation `V` whose thread is not in `T`, node values,
effects `es` without an `alloca`'s or a lifetime marker's (`SEff.allocates`) and memories `M` and
`M'`, if `es` run from `M` (`SEff.apply` in turn) to `M'` and `M` is a `Kernel.Foot.Keeps`, so is
`M'` (`Kernel.Foot.Keeps.apply` at each effect). -/
theorem Kernel.Foot.Keeps.foldlM {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ : Mem}
    {T : Nat → Prop}
    (hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      m₀.blocks cb = some x → x.readOnly = !e.writes)
    {V : Valuation} {vs : List (Except Fault Val)} (hV : ¬ T V.ctx.who.thread) :
    ∀ {es : List SEff} {M M' : Mem}, SEff.allocates es = false →
      es.foldlM (SEff.apply V vs) M = .ok M' → Kernel.Foot.Keeps F fn args m₀ T M →
      Kernel.Foot.Keeps F fn args m₀ T M'
  | [], _, _, _, h, hM => by
    cases h
    exact hM
  | e :: es, _, _, hA, h, hM => by
    simp only [SEff.allocates, List.any_cons, Bool.or_eq_false_iff] at hA
    rw [List.foldlM_cons] at h
    obtain ⟨M₁, h₁, h⟩ := Except.bind_eq_ok.1 h
    exact Kernel.Foot.Keeps.foldlM hB hV hA.2 h (hM.apply hB hV
      (by simp only [SEff.allocates, List.any_cons, List.any_nil, Bool.or_false]; exact hA.1) h₁)

/-- **A block of a thread outside the set keeps `Kernel.Foot.Keeps`**: under `hB` of
`Kernel.Foot.Keeps.store`, for every valuation `V` whose thread is not in `T` and whose memory is
a `Kernel.Foot.Keeps`, and summary `S` without an `alloca`'s or a lifetime marker's effect, the
memory after `S` (`Valuation.after`) is one: the run's when it succeeds
(`Kernel.Foot.Keeps.foldlM`), `V`'s memory when it faults. -/
theorem Kernel.Foot.Keeps.after {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ : Mem}
    {T : Nat → Prop}
    (hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      m₀.blocks cb = some x → x.readOnly = !e.writes)
    {V : Valuation} (hV : ¬ T V.ctx.who.thread) {S : Summary} (hS : SEff.allocates S.effs = false)
    (hM : Kernel.Foot.Keeps F fn args m₀ T V.mem) :
    Kernel.Foot.Keeps F fn args m₀ T (V.after S).mem := by
  show Kernel.Foot.Keeps F fn args m₀ T ((SEff.run V (vals V S.nodes) S.effs).toOption.getD V.mem)
  cases hr : SEff.run V (vals V S.nodes) S.effs with
  | error => exact hM
  | ok me => exact Kernel.Foot.Keeps.foldlM hB hV hS hr hM

/-- **A path of a thread outside the set keeps `Kernel.Foot.Keeps` to its last block's entry**:
under `hB` of `Kernel.Foot.Keeps.store`, for every flag, valuation `V` whose thread is not in `T`
and whose memory is a `Kernel.Foot.Keeps`, and path `(l, ds, S) :: ps` whose summaries have no
`alloca`'s or lifetime marker's effect, the entry memory of the path's last block
(`Valuation.lastWith`) is one (`Kernel.Foot.Keeps.after` at each block before it). -/
theorem Kernel.Foot.Keeps.lastWith {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ : Mem}
    {T : Nat → Prop}
    (hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      m₀.blocks cb = some x → x.readOnly = !e.writes) (contract : Bool) :
    ∀ (V : Valuation) (l : Nat) (S : Summary) (ps : List (Nat × List Cond × Summary)),
      ¬ T V.ctx.who.thread → SEff.allocates S.effs = false →
      (∀ x ∈ ps, SEff.allocates x.2.2.effs = false) → Kernel.Foot.Keeps F fn args m₀ T V.mem →
      Kernel.Foot.Keeps F fn args m₀ T (V.lastWith contract l S ps).1.mem
  | _, _, _, [], _, _, _, hM => hM
  | V, l, S, (l', _, S') :: ps, hV, hS, hps, hM => by
    have h₁ : Kernel.Foot.Keeps F fn args m₀ T (V.intoWith contract l S).mem := by
      rw [Valuation.intoWith_mem]
      exact Kernel.Foot.Keeps.after hB hV hS hM
    exact Kernel.Foot.Keeps.lastWith hB contract (V.intoWith contract l S) l' S' ps
      (by rw [(Valuation.intoWith_k contract V l S).1]; exact hV) (hps _ List.mem_cons_self)
      (fun x hx => hps x (List.mem_cons_of_mem _ hx)) h₁

/-- **A thread outside the set that returns along a path keeps `Kernel.Foot.Keeps`**: under `hB`
of `Kernel.Foot.Keeps.store`, for every flag, valuation `V` whose thread is not in `T` and whose
memory is a `Kernel.Foot.Keeps`, path `(l, ds, S) :: ps` whose summaries have no `alloca`'s or
lifetime marker's effect (`noAlloca_mem` at a path of `noAlloca` paths) and memory `me` that the
effects of the path's last block give at its entry valuation (`SEff.run` at
`Valuation.lastWith`), `me` is one (`Kernel.Foot.Keeps.lastWith`, `Kernel.Foot.Keeps.foldlM`;
the last block's summary has none either, `Valuation.lastWith_shape`). The memory part of
`Kernel.safe_of_tree`'s premise `H` at an invariant whose memories are `Kernel.Foot.Keeps` at the
threads still to run. -/
theorem Kernel.Foot.Keeps.path {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ : Mem}
    {T : Nat → Prop}
    (hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      m₀.blocks cb = some x → x.readOnly = !e.writes)
    {contract : Bool} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} (hV : ¬ T V.ctx.who.thread)
    (hA : ∀ x ∈ (l, ds, S) :: ps, SEff.allocates x.2.2.effs = false)
    (hM : Kernel.Foot.Keeps F fn args m₀ T V.mem) {me : Mem}
    (hr : SEff.run (V.lastWith contract l S ps).1
      (vals (V.lastWith contract l S ps).1 (V.lastWith contract l S ps).2.2.nodes)
      (V.lastWith contract l S ps).2.2.effs = .ok me) :
    Kernel.Foot.Keeps F fn args m₀ T me := by
  have hS := hA _ List.mem_cons_self
  have hps : ∀ x ∈ ps, SEff.allocates x.2.2.effs = false :=
    fun x hx => hA x (List.mem_cons_of_mem _ hx)
  exact Kernel.Foot.Keeps.foldlM hB
    (by rw [(Valuation.lastWith_k contract V l S ps).1]; exact hV)
    (Valuation.lastWith_shape contract V l S ps hS hps).2 hr
    (Kernel.Foot.Keeps.lastWith hB contract V l S ps hV hS hps hM)

/-- **The accesses of a footprint's threads that have run**: for footprint `F`, kernel `fn`,
arguments `args`, index `ix e t` of thread `t` in buffer `e`, element width `wd e` of buffer `e`
in bytes, count `k` and trace `tr`, every access of `tr` is by a thread below `k`, and is either
a read, not an `atomicrmw`'s, of a block that no buffer `F` writes names (`Kernel.argBlock`), or
an access without `!invariant.load` of the `wd e` bytes at offset `ix e t * wd e` of the block of
a buffer `e` that `F` writes, at its thread `t`. -/
def Kernel.Foot.Accs (F : Kernel.Foot) (fn : Func) (args : List Val)
    (ix : Kernel.FootBuf → Nat → Nat) (wd : Kernel.FootBuf → Nat) (k : Nat) (tr : List Event) :
    Prop :=
  ∀ a, Event.access a ∈ tr → a.who.thread < k ∧
    ((∀ e ∈ F.bufs, e.writes = true → Kernel.argBlock fn args e.param ≠ some a.ptr.block) ∧
        a.write = false ∧ a.atomic = none ∨
      ∃ e ∈ F.bufs, e.writes = true ∧ Kernel.argBlock fn args e.param = some a.ptr.block ∧
        a.invariant = false ∧ a.ptr.off = ((ix e a.who.thread * wd e : Nat) : Int) ∧
        a.len = wd e)

/-- **The empty trace has a footprint's accesses**, for every footprint, kernel, arguments,
indices, widths and count. -/
theorem Kernel.Foot.Accs.nil {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat} {wd : Kernel.FootBuf → Nat} {k : Nat} :
    Kernel.Foot.Accs F fn args ix wd k [] :=
  fun _ ha => by cases ha

/-- **A read of a block no written buffer names keeps `Kernel.Foot.Accs`**: for every footprint
`F`, kernel `fn`, arguments `args`, indices, widths, count `k` and trace of `Kernel.Foot.Accs` at
`k`, thread `w` below `k`, pointer `q` into a block that no buffer `F` writes names, length and
`!invariant.load` flag, the trace with `w`'s read of `q` (not an `atomicrmw`'s) before it is one at
`k`. -/
theorem Kernel.Foot.Accs.read {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat} {wd : Kernel.FootBuf → Nat} {k : Nat} {tr : List Event}
    (h : Kernel.Foot.Accs F fn args ix wd k tr) {w : Who} {q : Ptr} {n : Nat} {inv : Bool}
    (hw : w.thread < k)
    (hq : ∀ e ∈ F.bufs, e.writes = true → Kernel.argBlock fn args e.param ≠ some q.block) :
    Kernel.Foot.Accs F fn args ix wd k (.access ⟨w, q, n, false, none, inv⟩ :: tr) := by
  intro a ha
  rcases List.mem_cons.1 ha with ha | ha
  · cases ha
    exact ⟨hw, .inl ⟨hq, rfl, rfl⟩⟩
  · exact h a ha

/-- **An access of a thread's element of a written buffer keeps `Kernel.Foot.Accs`**: for every
footprint `F`, kernel `fn`, arguments `args`, indices `ix`, widths `wd`, count `k`, trace of
`Kernel.Foot.Accs` at `k`, buffer `e` of `F` that `F` writes, whose argument names block `b`,
thread `w` below `k`, offset `o` equal to `ix e` of `w`'s number times `wd e`, length `n` equal to
`wd e`, write flag and `atomicrmw` operation, the trace with `w`'s access of the `n` bytes at `o`
of `b`, without `!invariant.load`, before it is one at `k`. -/
theorem Kernel.Foot.Accs.write {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat} {wd : Kernel.FootBuf → Nat} {k : Nat} {tr : List Event}
    (h : Kernel.Foot.Accs F fn args ix wd k tr) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    (hwe : e.writes = true) {b : Nat} (hb : Kernel.argBlock fn args e.param = some b) {w : Who}
    (hw : w.thread < k) {o : Int} (ho : o = ((ix e w.thread * wd e : Nat) : Int)) {n : Nat}
    (hn : n = wd e) {wr : Bool} {op : Option RmwOp} :
    Kernel.Foot.Accs F fn args ix wd k (.access ⟨w, ⟨b, o⟩, n, wr, op, false⟩ :: tr) := by
  intro a ha
  rcases List.mem_cons.1 ha with ha | ha
  · cases ha
    exact ⟨hw, .inr ⟨e, he, hwe, hb, rfl, ho, hn⟩⟩
  · exact h a ha

/-- **`Kernel.Foot.Accs` at a count holds at every larger one**, for every footprint, kernel,
arguments, indices, widths, counts `k ≤ j` and trace. -/
theorem Kernel.Foot.Accs.mono {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat} {wd : Kernel.FootBuf → Nat} {k j : Nat} {tr : List Event}
    (h : Kernel.Foot.Accs F fn args ix wd k tr) (hj : k ≤ j) :
    Kernel.Foot.Accs F fn args ix wd j tr :=
  fun a ha => ⟨Nat.lt_of_lt_of_le (h a ha).1 hj, (h a ha).2⟩

/-- **A trace of a footprint's accesses is race-free and keeps its promises**: for every
footprint `F`, kernel `fn`, arguments `args`, indices `ix`, widths `wd`, count, trace `tr` of
`Kernel.Foot.Accs` and launch `L`, if the index `ix e` of each buffer `e` that `F` writes is
injective (so distinct threads access distinct elements of it) and the buffers' arguments name
distinct blocks (`Kernel.Foot.Pre`'s field `apart`; so one buffer's element width at each written
block), then under the premises of `racy_iff` the trace has no race (the core's `racy` at `sig`),
and it keeps the promise of `!invariant.load` (the core's `kept` at `sig`, `kept_of_split` at the
written buffers' blocks). Two conflicting accesses of different threads would be at one written
buffer's block, a plain read there being excluded, in that buffer's elements `ix e t * wd e` of
both threads, which are disjoint. `racy_kept_pointwise` is the case of one written block and the
thread's number as its index; `wd e` may be 0, where no access overlaps. -/
theorem Kernel.Foot.Accs.racy_kept {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat} {wd : Kernel.FootBuf → Nat} {k : Nat} {tr : List Event}
    {L : Launch} (h : Kernel.Foot.Accs F fn args ix wd k tr)
    (hix : ∀ e ∈ F.bufs, e.writes = true → Function.Injective (ix e))
    (hap : (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup) :
    ((∀ a, Event.access a ∈ tr → a.who.thread < volume L.grid * volume L.block ∧
        a.who.cta = a.who.thread / volume L.block) → Trace.Shaped tr.reverse →
      MojoProof.Core.racy sig (tr.map (Event.toCore L)).reverse = false) ∧
      MojoProof.Core.kept sig (tr.map (Event.toCore L)).reverse = true := by
  refine ⟨fun hU hs => ?_, kept_of_split
    (W := fun b => ∃ e ∈ F.bufs, e.writes = true ∧ Kernel.argBlock fn args e.param = some b)
    (fun a ha hi => ?_) fun a ha hw => ?_⟩
  · cases hr : MojoProof.Core.racy sig (tr.map (Event.toCore L)).reverse
    · rfl
    obtain ⟨x, hx, y, hy, hc⟩ := (racy_iff hU hs).1 hr
    simp only [clash, Bool.and_eq_true, bne_iff_ne, ne_eq, Bool.or_eq_true, beq_iff_eq] at hc
    obtain ⟨⟨ht, hc⟩, -⟩ := hc
    have hx' := mem_phases hx
    have hy' := mem_phases hy
    simp only [Access.conflict, Access.overlaps, Bool.and_eq_true, beq_iff_eq,
      decide_eq_true_eq, Bool.or_eq_true] at hc
    obtain ⟨⟨⟨⟨⟨⟨hb, -⟩, -⟩, o1⟩, o2⟩, hw⟩, -⟩ := hc
    rcases (h _ hx').2 with ⟨hxr, hxw, -⟩ | ⟨ex, hex, hexw, hexb, -, hxo, hxl⟩ <;>
      rcases (h _ hy').2 with ⟨hyr, hyw, -⟩ | ⟨ey, hey, heyw, heyb, -, hyo, hyl⟩
    · rcases hw with hw | hw
      · rw [hxw] at hw
        cases hw
      · rw [hyw] at hw
        cases hw
    · exact absurd (by rw [hb]; exact heyb) (hxr ey hey heyw)
    · exact absurd (by rw [← hb]; exact hexb) (hyr ex hex hexw)
    · have hee : ex = ey := List.inj_on_of_nodup_map hap hex hey (by rw [hexb, heyb, hb])
      rw [← hee] at hyo hyl
      have hA : ix ex x.1.who.thread * wd ex + wd ex ≤ ix ex y.1.who.thread * wd ex ∨
          ix ex y.1.who.thread * wd ex + wd ex ≤ ix ex x.1.who.thread * wd ex := by
        have := apart_stride 0 (le_refl (wd ex)) _ _ ((hix ex hex hexw).ne ht)
        simpa using this
      generalize ix ex x.1.who.thread * wd ex = A at hA hxo
      generalize ix ex y.1.who.thread * wd ex = B at hA hyo
      omega
  · rcases (h a ha).2 with ⟨hr, -⟩ | ⟨-, -, -, -, hi', -⟩
    · rintro ⟨e, he, hwe, heb⟩
      exact hr e he hwe heb
    · rw [hi'] at hi
      cases hi
  · rcases (h a ha).2 with ⟨-, h1, h2⟩ | ⟨e, he, hwe, heb, -⟩
    · simp [Access.kind_writes, h1, h2] at hw
    · exact ⟨e, he, hwe, heb⟩

/-- **An effect at a footprint's place**: for footprint `F`, kernel `fn`, arguments `args`,
indices `ix`, widths `wd`, valuation `V` and node values `vs`, a condition on each effect, an
implication from its statement and its pointer's address. For a `load`: if its statement
(`V.stmt`) is a `load` and its pointer has an address `q`, then `q` is in a block that no buffer
`F` writes names (`Kernel.argBlock`), or in the block of a buffer `e` that `F` writes, at offset
`ix e t * wd e` of `V`'s thread `t`, the load's type stores the length `wd e` (`Layout.stored`)
and it has no `!invariant.load`. For a `store`: if its statement is a `store` and its pointer
has an address, that address is in a written buffer `e`'s block at that offset and the store's
type stores that length. An `alloca`'s or a lifetime marker's effect never meets it. Where the
statement is not the effect's kind or the pointer has no address, it holds and says nothing: such
an effect faults in `SEff.apply` and logs no access. The places of the accesses
`Kernel.Foot.Accs` allows. A store at `Kernel.Foot.Pre.store_at`'s pointer
`⟨c, n * size t⟩` of `e`'s block `c` is at its place where `n` is `ix e t` and `wd e` is `t`'s
size and stored size; a load at `Kernel.Foot.Pre.load_at`'s pointer of a buffer `F` does not
write is at its place where no written buffer names its block (`Kernel.Foot.Pre`'s field `apart`).
It is a condition on each effect at its own label, statement and pointer operand, so two loads
with the same footprint fields are two conditions, not one occurrence standing for both. It says
nothing of values: what a load reads and whether a stored value is defined stay in the path
guards (a `store poison` then a `load !noundef` of the cell); and it reads no obligation of
`Kernel.footOf` (a hand-built summary without one is accepted, `footOf_hand_udiv`,
MojoProofTest/FootObl.lean). A `store` statement whose pointer has an address and whose type
stores another length than `wd e` for every written buffer `e` whose block holds the address
does not meet it (an `<8 x i1>` store, of 1 byte, at width 4): `EffAt` is false of it, and
`Kernel.Foot.Accs.apply` does not apply to it. -/
def Kernel.Foot.EffAt (F : Kernel.Foot) (fn : Func) (args : List Val)
    (ix : Kernel.FootBuf → Nat → Nat) (wd : Kernel.FootBuf → Nat) (V : Valuation)
    (vs : List (Except Fault Val)) : SEff → Prop
  | .load lbl pc p => ∀ (dst : Option Nat) (vol : Bool) (t : Ty) (a : Nat) (pv : Value)
      (al : Option Nat) (md : List (String × Nat)),
      V.stmt lbl pc = some ⟨dst, .load vol t (.mk (.ptr a) pv) al, md⟩ →
      ∀ y q, p.eval V vs = .ok y → y.addr? = .ok q →
        (∀ e ∈ F.bufs, e.writes = true → Kernel.argBlock fn args e.param ≠ some q.block) ∨
        ∃ e ∈ F.bufs, e.writes = true ∧ Kernel.argBlock fn args e.param = some q.block ∧
          md.any (·.1 == "invariant.load") = false ∧
          q.off = ((ix e V.ctx.who.thread * wd e : Nat) : Int) ∧
          V.ctx.prog.layout.stored t = wd e
  | .store lbl pc _ p => ∀ (dst : Option Nat) (vol : Bool) (t : Ty) (pv : Value) (a : Nat)
      (pv' : Value) (al : Option Nat) (md : List (String × Nat)),
      V.stmt lbl pc = some ⟨dst, .store vol (.mk t pv) (.mk (.ptr a) pv') al, md⟩ →
      ∀ y q, p.eval V vs = .ok y → y.addr? = .ok q →
        ∃ e ∈ F.bufs, e.writes = true ∧ Kernel.argBlock fn args e.param = some q.block ∧
          q.off = ((ix e V.ctx.who.thread * wd e : Nat) : Int) ∧
          V.ctx.prog.layout.stored t = wd e
  | .alloca .. | .live .. => False

/-- **An effect at a footprint's place keeps `Kernel.Foot.Accs`**: for every footprint `F`,
kernel `fn`, arguments `args`, indices `ix`, widths `wd`, count `j`, valuation `V` whose thread
is below `j`, node values `vs`, effect `e` at `F`'s place (`Kernel.Foot.EffAt`) and memories `M`
and `M'`, if `e` gives `M'` from `M` (`SEff.apply`) and `M`'s trace has `F`'s accesses at `j`,
so does `M'`'s. A `load` logs one access of the length its type stores (`Layout.stored`) with
its `!invariant.load` flag (`Kernel.Foot.Accs.read`, `Kernel.Foot.Accs.write`); a `store` that
succeeds logs one write of that length (`Mem.store_inv`, `Kernel.Foot.Accs.write`). The premises
that carry the weight are `he`, the access's place, length and flag, and `hw`, its thread. -/
theorem Kernel.Foot.Accs.apply {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat} {wd : Kernel.FootBuf → Nat} {j : Nat} {V : Valuation}
    {vs : List (Except Fault Val)} {e : SEff} {M M' : Mem} (hw : V.ctx.who.thread < j)
    (he : Kernel.Foot.EffAt F fn args ix wd V vs e) (h : e.apply V vs M = .ok M')
    (hT : Kernel.Foot.Accs F fn args ix wd j M.trace) :
    Kernel.Foot.Accs F fn args ix wd j M'.trace := by
  cases e with
  | load lbl pc p =>
    simp only [SEff.apply] at h
    split at h
    · rename_i hs
      obtain ⟨y, hy, h⟩ := Except.bind_eq_ok.1 h
      obtain ⟨q, hq, h⟩ := Except.bind_eq_ok.1 h
      cases h
      rcases he _ _ _ _ _ _ _ hs y q hy hq with hr | ⟨b, hb, hwb, hbb, hinv, ho, hn⟩
      · exact hT.read hw hr
      · show Kernel.Foot.Accs F fn args ix wd j (.access ⟨_, _, _, false, none, _⟩ :: M.trace)
        rw [hinv]
        exact hT.write hb hwb hbb hw ho hn
    · cases h
  | store lbl pc v p =>
    simp only [SEff.apply] at h
    split at h
    · rename_i hs
      obtain ⟨x, -, h⟩ := Except.bind_eq_ok.1 h
      obtain ⟨y, hy, h⟩ := Except.bind_eq_ok.1 h
      obtain ⟨q, hq, h⟩ := Except.bind_eq_ok.1 h
      obtain ⟨b, hb, hwb, hbb, ho, hn⟩ := he _ _ _ _ _ _ _ _ hs y q hy hq
      obtain ⟨-, -, -, -, -, rfl⟩ := Mem.store_inv h
      exact hT.write hb hwb hbb hw ho hn
    · cases h
  | alloca | live => exact he.elim

/-- **Effects at a footprint's places keep `Kernel.Foot.Accs`**: for every footprint `F`, kernel
`fn`, arguments `args`, indices `ix`, widths `wd`, count `j`, valuation `V` whose thread is below
`j`, node values `vs`, effects `es` each at `F`'s place (`Kernel.Foot.EffAt`) and memories `M`
and `M'`, if `es` run from `M` to `M'` (`SEff.apply` in turn) and `M`'s trace has `F`'s accesses
at `j`, so does `M'`'s (`Kernel.Foot.Accs.apply` at each effect). -/
theorem Kernel.Foot.Accs.foldlM {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat} {wd : Kernel.FootBuf → Nat} {j : Nat} {V : Valuation}
    {vs : List (Except Fault Val)} (hw : V.ctx.who.thread < j) :
    ∀ {es : List SEff} {M M' : Mem}, (∀ e ∈ es, Kernel.Foot.EffAt F fn args ix wd V vs e) →
      es.foldlM (SEff.apply V vs) M = .ok M' → Kernel.Foot.Accs F fn args ix wd j M.trace →
      Kernel.Foot.Accs F fn args ix wd j M'.trace
  | [], _, _, _, h, hT => by
    cases h
    exact hT
  | e :: es, _, _, hE, h, hT => by
    rw [List.foldlM_cons] at h
    obtain ⟨M₁, h₁, h⟩ := Except.bind_eq_ok.1 h
    exact Kernel.Foot.Accs.foldlM hw (fun x hx => hE x (List.mem_cons.2 (.inr hx))) h
      (hT.apply hw (hE e (List.mem_cons.2 (.inl rfl))) h₁)

/-- **A block of effects at a footprint's places keeps `Kernel.Foot.Accs`**: for every footprint
`F`, kernel `fn`, arguments `args`, indices `ix`, widths `wd`, count `j`, valuation `V` whose
thread is below `j` and whose memory's trace has `F`'s accesses at `j`, and summary `S` whose
effects are each at `F`'s place at `V` and `S`'s node values (`Kernel.Foot.EffAt`), the trace of
the memory after `S` (`Valuation.after`) has them: the run's memory where it succeeds
(`Kernel.Foot.Accs.foldlM`), `V`'s where it faults. -/
theorem Kernel.Foot.Accs.after {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat} {wd : Kernel.FootBuf → Nat} {j : Nat} {V : Valuation}
    {S : Summary} (hw : V.ctx.who.thread < j)
    (hE : ∀ e ∈ S.effs, Kernel.Foot.EffAt F fn args ix wd V (vals V S.nodes) e)
    (hT : Kernel.Foot.Accs F fn args ix wd j V.mem.trace) :
    Kernel.Foot.Accs F fn args ix wd j (V.after S).mem.trace := by
  cases hr : SEff.run V (vals V S.nodes) S.effs with
  | ok me =>
    rw [Valuation.after_mem hr]
    exact Kernel.Foot.Accs.foldlM hw hE hr hT
  | error _ =>
    show Kernel.Foot.Accs F fn args ix wd j
      ((SEff.run V (vals V S.nodes) S.effs).toOption.getD V.mem).trace
    rw [hr]
    exact hT

/-- **A thread's run of a path whose effects are at a footprint's places keeps
`Kernel.Foot.Accs`**: for every footprint `F`, kernel `fn`, arguments `args`, indices `ix`, widths
`wd`, count `j`, flag `contract`, valuation `V` whose thread is below `j` and whose memory's trace
has `F`'s accesses at `j`, path `(l, ds, S) :: ps` each of whose blocks' effects are at `F`'s
place at the block's entry valuation and node values (`Kernel.Foot.EffAt` along
`Valuation.blocksWith`) and memory `me` that the effects of the path's last block give at its
entry valuation (`SEff.run` at `Valuation.lastWith`), `me`'s trace has them at `j`
(`Kernel.Foot.Accs.after` at each block before the last, `Kernel.Foot.Accs.foldlM` at the last;
each block's entry valuation has `V`'s thread, `Valuation.intoWith_k`). With `j` the thread's
number plus one and the trace's accesses at the thread's number (`Kernel.Foot.Accs.mono`), the
accesses part of `Kernel.Foot.Step` at a path, for every footprint: the premises that carry the
weight are `hE`, the place, length and flag of each access, and `hw`, its thread. -/
theorem Kernel.Foot.Accs.path {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat} {wd : Kernel.FootBuf → Nat} {j : Nat} {contract : Bool} :
    ∀ {V : Valuation} {l : Nat} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      V.ctx.who.thread < j →
      (∀ b ∈ V.blocksWith contract l S ps, ∀ e ∈ b.2.2.effs,
        Kernel.Foot.EffAt F fn args ix wd b.1 (vals b.1 b.2.2.nodes) e) →
      Kernel.Foot.Accs F fn args ix wd j V.mem.trace → ∀ {me : Mem},
      SEff.run (V.lastWith contract l S ps).1
        (vals (V.lastWith contract l S ps).1 (V.lastWith contract l S ps).2.2.nodes)
        (V.lastWith contract l S ps).2.2.effs = .ok me →
      Kernel.Foot.Accs F fn args ix wd j me.trace
  | _, _, _, [], hw, hE, hT, _, hr => Kernel.Foot.Accs.foldlM hw (hE _ List.mem_cons_self) hr hT
  | V, l, S, (l', _, S') :: ps, hw, hE, hT, _, hr => by
    have h₁ : Kernel.Foot.Accs F fn args ix wd j (V.intoWith contract l S).mem.trace := by
      rw [Valuation.intoWith_mem]
      exact Kernel.Foot.Accs.after hw (hE _ List.mem_cons_self) hT
    exact Kernel.Foot.Accs.path (by rw [(Valuation.intoWith_k contract V l S).1]; exact hw)
      (fun b hb => hE b (List.mem_cons_of_mem _ hb)) h₁ hr

/-- **A footprint's step of one thread at a start**: for footprint `F`, kernel `fn`, arguments
`args`, indices `ix`, widths `wd`, flag `contract`, list `paths` of paths, grid `g` and contexts
`c` (a start's), each thread `k` of `g` with frame `f`, on each memory `M` that keeps the start's
blocks for `F` at `k` (`Kernel.Foot.Keeps` at `(· = k)`) and whose trace has `F`'s accesses at
`k` (`Kernel.Foot.Accs`), meets `PathGuard contract` along each path of `paths` at its entry
valuation (step count 0), and on each path it walks to `ret` the last block's effects run (to
`me`) and add only accesses of thread `k` that `Kernel.Foot.Accs` allows, so that `me`'s trace has
them at `k + 1`. The kernel's own part of `Kernel.safe_of_tree`'s premise `H`: the guards of its
paths, the run of the effects of each one's last block and the place of their accesses; the
memory the other threads leave is `Kernel.Foot.Keeps.path`'s, and the accesses follow from the
places of the effects along the path (`Kernel.Foot.Accs.path`, `Kernel.Foot.EffAt`). -/
def Kernel.Foot.Step (F : Kernel.Foot) (fn : Func) (args : List Val)
    (ix : Kernel.FootBuf → Nat → Nat) (wd : Kernel.FootBuf → Nat) (contract : Bool)
    (paths : List (List (Nat × List Cond × Summary))) (g : Grid) (c : Nat → Ctx) : Prop :=
  ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (· = k) M →
    Kernel.Foot.Accs F fn args ix wd k M.trace → (Grid.thread g k).frames = [f] →
    (∀ p ∈ paths, PathGuard contract (Valuation.entry (c k) 0 M f) p) ∧
    ∀ l ds S q, (l, ds, S) :: q ∈ paths →
      WalkWith contract (Valuation.entry (c k) 0 M f) ((l, ds, S) :: q) →
      ((Valuation.entry (c k) 0 M f).lastWith contract l S q).2.2.exit = .ret →
      ∃ me, SEff.run ((Valuation.entry (c k) 0 M f).lastWith contract l S q).1
        (vals ((Valuation.entry (c k) 0 M f).lastWith contract l S q).1
          ((Valuation.entry (c k) 0 M f).lastWith contract l S q).2.2.nodes)
        ((Valuation.entry (c k) 0 M f).lastWith contract l S q).2.2.effs = .ok me ∧
        Kernel.Foot.Accs F fn args ix wd (k + 1) me.trace

/-- **The invariant over a footprint's threads, from its step**: for every footprint `F`, kernel
`fn`, layout, arguments `args` and memory `m` of `F.Pre`, program, launch `L`, address choice,
oracle, start `(g, c)` from `m`, indices `ix` injective at each buffer `F` writes (`hix`), widths
`wd`, flag and list `paths` of paths without an `alloca`'s or lifetime marker's effect (`hn`,
`noAlloca`), if each thread steps (`hstep`, `Kernel.Foot.Step`), there is an invariant `P` that
holds of `g`'s memory at 0, along which each thread `k` meets `PathGuard` at its entry valuation
and each path it walks to `ret` leaves `P (k + 1)`, and on whose memories at the number of
threads the trace is race-free under the premises of `racy_iff` and keeps its promises: the
premise `H` of `Kernel.safe_of_tree`. `P k M` is that `M` keeps the start's blocks for `F` at the
threads from `k` on (`Kernel.Foot.Keeps` at `(k ≤ ·)`; `Kernel.Foot.Keeps.refl`,
`Kernel.Foot.Keeps.path`, with each buffer's block read-only unless `F` writes it from
`Kernel.Foot.Pre.start_bufs`) and its trace has `F`'s accesses at `k` (`Kernel.Foot.Accs`;
`Kernel.Foot.Accs.racy_kept` with `F.Pre`'s field `apart`).

The premises that carry the weight are `hstep` and `hix`: the guards, the runs' existence and
the accesses' places are all in `hstep`, which reads no obligation of `Kernel.footOf` (a summary
with its obligations dropped, which `footOf` accepts, has to meet `hstep` itself); `Accs` fixes
each written buffer's access at offset `ix e t * wd e` and length `wd e` and says nothing of the
values stored or loaded (a `poison` store and a `!noundef` load after it are the guards' and the
runs' part of `hstep`). `F.Pre` gives only the buffers' blocks and their distinctness here; where
no memory has it (an argument it refuses), the statement holds and says nothing. -/
theorem Kernel.Foot.H_of_step {F : Kernel.Foot} {fn : Func} {lay : Layout} {args : List Val}
    {m : Mem} {ix : Kernel.FootBuf → Nat → Nat} {wd : Kernel.FootBuf → Nat} {contract : Bool}
    {paths : List (List (Nat × List Cond × Summary))} {prog : Program} {L : Launch}
    {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hP : F.Pre fn lay args m) (h : Grid.start prog fn L args m ch ω = .ok (g, c))
    (hix : ∀ e ∈ F.bufs, e.writes = true → Function.Injective (ix e))
    (hn : noAlloca paths = true) (hstep : Kernel.Foot.Step F fn args ix wd contract paths g c) :
    ∃ P : Nat → Mem → Prop, P 0 g.mem ∧
      (∀ k < g.threads.size, ∀ m' f, P k m' → (Grid.thread g k).frames = [f] →
        (∀ p ∈ paths, PathGuard contract (Valuation.entry (c k) 0 m' f) p) ∧
        (∀ l ds S q, (l, ds, S) :: q ∈ paths →
          WalkWith contract (Valuation.entry (c k) 0 m' f) ((l, ds, S) :: q) →
          ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.exit = .ret →
          ∃ me, SEff.run ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).1
            (vals ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).1
              ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.nodes)
            ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.effs = .ok me ∧
            P (k + 1) me)) ∧
      (∀ m', P g.threads.size m' →
        ((∀ a, Event.access a ∈ m'.trace → a.who.thread < volume L.grid * volume L.block ∧
            a.who.cta = a.who.thread / volume L.block) → Trace.Shaped m'.trace.reverse →
          MojoProof.Core.racy sig (m'.trace.map (Event.toCore L)).reverse = false) ∧
        MojoProof.Core.kept sig (m'.trace.map (Event.toCore L)).reverse = true) := by
  have hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      g.mem.blocks cb = some x → x.readOnly = !e.writes :=
    fun e he cb hcb x hx => (Kernel.Foot.Pre.start_bufs hP h e he cb hcb x hx).2
  refine ⟨fun k M => Kernel.Foot.Keeps F fn args g.mem (k ≤ ·) M ∧
      Kernel.Foot.Accs F fn args ix wd k M.trace,
    ⟨Kernel.Foot.Keeps.refl, by rw [Grid.start_trace h]; exact Kernel.Foot.Accs.nil⟩,
    fun k hk M f hM hf => ?_, fun M hM => Kernel.Foot.Accs.racy_kept hM.2 hix hP.apart⟩
  obtain ⟨hG, hE⟩ := hstep k hk M f (hM.1.mono fun _ hj => Nat.le_of_eq hj.symm) hM.2 hf
  refine ⟨hG, fun l' ds S q hp hw hr => ?_⟩
  obtain ⟨me, hr', ha⟩ := hE l' ds S q hp hw hr
  have hV : ¬ k + 1 ≤ (Valuation.entry (c k) 0 M f).ctx.who.thread := by
    show ¬ k + 1 ≤ (c k).who.thread
    rw [(Grid.start_ctx h k).2.1]
    exact Nat.not_succ_le_self k
  exact ⟨me, hr', Kernel.Foot.Keeps.path (T := (k + 1 ≤ ·)) hB hV (noAlloca_mem hn hp)
    (hM.1.mono fun _ hj => Nat.le_of_succ_le hj) hr', ha⟩

/-- **A loop-free kernel is safe from its footprint's step**, for every footprint `F`, flag,
program, kernel `fn`, launch, layout, arguments and memory of `F.Pre`, admission, indices `ix`
injective at each buffer `F` writes, widths and list of paths that the entry check, the tree
check and `noAlloca` accept: `Kernel.Safe` for the observation of the blocks, from the start at
every admitted choice (`hs`) and `F`'s step at each such start (`hstep`, `Kernel.Foot.Step`).
`Kernel.safe_of_tree` at `Kernel.Foot.H_of_step`, the caller's pointer bytes from `F.Pre`'s field
`closed` (`Mem.Closed.bytesIn`). The premises that carry the weight: the entry check `hc` alone
ties the summaries of `paths` to `fn`'s code (the path checker refuses a summary without its
nodes' obligations), and `hstep` and `hix` (`Kernel.Foot.H_of_step`); where no memory has
`F.Pre`, it says nothing. -/
theorem Kernel.Foot.safe_of_step {F : Kernel.Foot} {contract : Bool} {prog : Program} {fn : Func}
    {L : Launch} {lay : Layout} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} {ix : Kernel.FootBuf → Nat → Nat}
    {wd : Kernel.FootBuf → Nat} {paths : List (List (Nat × List Cond × Summary))}
    (hc : coversEntryWith contract prog fn paths = true) (ht : pathTree paths = true)
    (hn : noAlloca paths = true) (hP : F.Pre fn lay args m)
    (hs : ∀ ch ω, adm ch ω → ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    (hix : ∀ e ∈ F.bufs, e.writes = true → Function.Injective (ix e))
    (hstep : ∀ ch ω g c, adm ch ω → Grid.start prog fn L args m ch ω = .ok (g, c) →
      Kernel.Foot.Step F fn args ix wd contract paths g c)
    (hfn : prog.entry fn.name = some fn := by rfl) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_tree hc ht hP.closed.bytesIn hs
    (fun ch ω g c ha hst => Kernel.Foot.H_of_step hP hst hix hn (hstep ch ω g c ha hst)) hfn

end MojoProof.Sym
