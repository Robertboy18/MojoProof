import MojoProof.Kernels.FootVals
import MojoProof.Kernels.FootSafe
import MojoProof.Kernels.FootXor

/-!
# The invariant over a footprint's threads

The relations over every footprint of the theorem over a launch family (docs/proofs/safe.md,
"The theorem over a launch family (plan)"): the memory the other threads leave a thread, the
accesses of the threads that have run, which give the final trace's race freedom and its
`!invariant.load` promises, and the invariant over the threads they give from each thread's step.

* `Sym.Kernel.Foot.Pre.start_bufs`: at a start from a memory of `Kernel.Foot.Pre`, each buffer's
  block is owned by every thread and read-only where the footprint does not write the buffer
  (`Mem.Buffer`, `Sem.Grid.start_blocks`).
* `Sym.noAlloca_mem`: no block of a path of `noAlloca` paths has an `alloca`'s effect.
* `Sym.Kernel.Foot.Keeps`: a memory that has the start's blocks that a set of threads own, and
  each buffer's block but for its bytes, its bytes where the footprint does not write the buffer,
  and its bytes over its extent data where the footprint reads it and the start's are.
  `Sym.Kernel.Foot.Keeps.refl`, `Sym.Kernel.Foot.Keeps.mono`, `Sym.Kernel.Foot.Keeps.of_blocks`:
  the start's memory has it, at each smaller set, and so does a memory of the same blocks;
  `Sym.Kernel.Foot.Keeps.of_ro`: at a footprint with no buffer both read and written, its first
  two clauses give it.
* `Sym.Kernel.Foot.Keeps.store`, `Sym.Kernel.Foot.Keeps.apply`, `Sym.Kernel.Foot.Keeps.foldlM`,
  `Sym.Kernel.Foot.Keeps.after`, `Sym.Kernel.Foot.Keeps.lastWith`, `Sym.Kernel.Foot.Keeps.path`:
  a thread outside the set keeps it, by a store, an effect other than an `alloca`'s, a block's
  effects, along a path and on the path's last block's run, when the effects keep data bytes.
* `Sym.Kernel.Foot.KeepsData`: a summary whose effects keep each block's data bytes data;
  `Sym.Kernel.Foot.foldlM_data`, `Sym.Valuation.lastWith_data`: so do a block's effects run in
  turn and a path's blocks.
* `Sym.Kernel.Foot.Accs`: the accesses of a trace by threads below a count, plain reads of blocks
  no written buffer names, or accesses of a written buffer's element at one of the thread's
  indices and the buffer's element width.
* `Sym.Kernel.Foot.Accs.nil`, `Sym.Kernel.Foot.Accs.read`, `Sym.Kernel.Foot.Accs.write`,
  `Sym.Kernel.Foot.Accs.mono`: the empty trace has them; a plain read of a block no written
  buffer names, and an access of a thread's element of a written buffer, keep them; they hold at
  every larger count.
* `Sym.Kernel.Foot.Excl`, `Sym.Kernel.Foot.Excl.of_injective`: each element of a written buffer
  is one thread's at most; so it is where a thread has one element, by an injective index.
* `Sym.Kernel.pairIx`, `Sym.Kernel.Foot.Excl.of_pair`: a thread's elements of a buffer, its index
  `a` or, at a buffer with a partner `s`, `a` and `a ^^^ s` when `a < a ^^^ s`; by an injective
  index they meet `Kernel.Foot.Excl` (`Kernel.xor_apart`), and at no partner they are
  `Kernel.Foot.Excl.of_injective`'s; `Sym.Kernel.pairIx_none`, `Sym.Kernel.pairIx_some`: the
  elements at a buffer without and with a partner.
* `Sym.Kernel.Foot.Accs.racy_kept`: where each written buffer's element is one thread's and the
  buffers' blocks are distinct, a trace of `Kernel.Foot.Accs` is race-free under the premises of
  `Sem.racy_iff` and keeps the `!invariant.load` promises (`Sem.kept_of_split`).
* `Sym.Kernel.Foot.EffAt`: an effect at a footprint's place, an implication: a load or store
  whose statement is one and whose pointer has an address is a load of a block no written buffer
  names, or a load or store of the thread's element of a written buffer, of its element width and
  without `!invariant.load`; an effect whose statement is not one, or whose pointer has no
  address, meets it and logs no access. `Sym.Kernel.Foot.EffAt.congr`,
  `Sym.Kernel.Foot.EffAt.unpair`: at more elements of each written buffer, and at the index alone
  where no written buffer has a partner.
* `Sym.Kernel.Foot.Accs.apply`, `Sym.Kernel.Foot.Accs.foldlM`, `Sym.Kernel.Foot.Accs.after`,
  `Sym.Kernel.Foot.Accs.path`: for every footprint, an effect, a block's effects and a thread's
  run of a path whose effects are at the footprint's places keep `Kernel.Foot.Accs`: the
  accesses part of `Kernel.Foot.Step` at each path, from the places of its effects.
* `Sym.Kernel.Foot.Step`: a footprint's step of one thread at a start, the kernel's own part:
  the guards of its paths, the run of each one's last block and the accesses it adds;
  `Sym.Kernel.Foot.Accs.congr`, `Sym.Kernel.Foot.Step.congr`: both at indices that give each
  thread the same elements of each written buffer, as `Kernel.pairIx` at no partner and the index
  alone (`Sym.Kernel.pairIx_none`, `Sym.Kernel.Foot.Step.unpair`).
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
Where `F` reads `e` and `m₀`'s bytes over `e`'s extent are data (`Mem.DataBytes`), so are
`M`'s. It says nothing of the other blocks, nor of the values of a written buffer's bytes. -/
def Kernel.Foot.Keeps (F : Kernel.Foot) (fn : Func) (args : List Val) (m₀ : Mem)
    (T : Nat → Prop) (M : Mem) : Prop :=
  (∀ j, T j → ∀ b x, m₀.blocks b = some x → x.owner = .thread j → M.blocks b = some x) ∧
  ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb →
    ∀ x, m₀.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
      (e.writes = false → bs = x.bytes) ∧
      (e.reads = true → m₀.DataBytes cb (e.extent.eval args) →
        M.DataBytes cb (e.extent.eval args))

/-- **A block's run keeps data**: for valuation `V` and summary `S`, each effect of `S` at `V`
and its node values (`SEff.apply`) that runs from a memory to another keeps each block's data
bytes (`Mem.DataBytes`), at every size. A store of a word does (`Mem.store_dataBytes`). -/
def Kernel.Foot.KeepsData (V : Valuation) (S : Summary) : Prop :=
  ∀ e ∈ S.effs, ∀ M M', e.apply V (vals V S.nodes) M = .ok M' →
    ∀ c size, M.DataBytes c size → M'.DataBytes c size

/-- **Effects that each keep data keep data**: for every valuation `V`, node values `vs` and
list of effects each of which, from every memory it runs from, keeps each block's data bytes
(`Mem.DataBytes`), their fold from `M` to `M'` keeps each block's data bytes. -/
theorem Kernel.Foot.foldlM_data {V : Valuation} {vs : List (Except Fault Val)} :
    ∀ {es : List SEff} {M M' : Mem},
      (∀ e ∈ es, ∀ M M', e.apply V vs M = .ok M' →
        ∀ c size, M.DataBytes c size → M'.DataBytes c size) →
      es.foldlM (SEff.apply V vs) M = .ok M' → ∀ c size, M.DataBytes c size → M'.DataBytes c size
  | [], _, _, _, h, _, _, hm => by
    cases h
    exact hm
  | e :: es, _, _, hd, h, c, size, hm => by
    rw [List.foldlM_cons] at h
    obtain ⟨M₁, h₁, h⟩ := Except.bind_eq_ok.1 h
    exact Kernel.Foot.foldlM_data (fun e' he' => hd e' (List.mem_cons_of_mem _ he')) h c size
      (hd e List.mem_cons_self _ _ h₁ c size hm)

/-- **A path's blocks that keep data keep its memory's data to each block**: for every valuation
`V`, block `l` with summary `S` and blocks `qb` after it, if each block before the last of
`(l, _, S) :: qb` keeps data at its entry valuation (`Kernel.Foot.KeepsData`, contract off), each
block's data bytes in `V`'s memory (`Mem.DataBytes`) are data in the last block's entry memory
(`Valuation.lastWith`): a block whose effects fault leaves the memory as it is
(`Valuation.after`), one whose effects run keeps them (`Kernel.Foot.foldlM_data`). -/
theorem Valuation.lastWith_data (V : Valuation) (l : Nat) (S : Summary) :
    ∀ qb : List (Nat × List Cond × Summary),
      (∀ qs y, qs ++ [y] <+: qb →
        Kernel.Foot.KeepsData (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2) →
      ∀ c size, V.mem.DataBytes c size → (V.lastWith false l S qb).1.mem.DataBytes c size := by
  intro qb
  induction qb using List.reverseRecOn with
  | nil => exact fun _ _ _ hm => hm
  | append_singleton qs y ih =>
    intro hk c size hm
    have hm' := ih (fun qs' y' h' => hk qs' y' (h'.trans (List.prefix_append qs [y]))) c size hm
    obtain ⟨ly, dy, Sy⟩ := y
    have e : (V.lastWith false l S (qs ++ [(ly, dy, Sy)])).1.mem =
        ((V.lastWith false l S qs).1.after (V.lastWith false l S qs).2.2).mem := by
      rw [Valuation.lastWith_append]
      exact Valuation.intoWith_mem false _ _ _
    rw [e]
    cases hr : SEff.run (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)
        (V.lastWith false l S qs).2.2.effs with
    | error =>
      show ((SEff.run _ _ _).toOption.getD _).DataBytes c size
      rw [hr]
      exact hm'
    | ok me =>
      rw [Valuation.after_mem hr]
      exact Kernel.Foot.foldlM_data (hk qs _ (List.prefix_refl _)) hr c size hm'

/-- **A memory keeps its own blocks**: for every footprint, kernel, arguments, memory `m₀` and
set of threads, `m₀` is a `Kernel.Foot.Keeps` of `m₀` (each block as it is). -/
theorem Kernel.Foot.Keeps.refl {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ : Mem}
    {T : Nat → Prop} : Kernel.Foot.Keeps F fn args m₀ T m₀ :=
  ⟨fun _ _ _ _ h _ => h, fun _ _ _ _ x hx => ⟨x.bytes, hx, fun _ => rfl, fun _ h => h⟩⟩

/-- **`Kernel.Foot.Keeps` at a set of threads holds at each smaller set**: for every footprint,
kernel, arguments, memories `m₀` and `M`, and sets `T` and `T'` of threads with each thread of
`T'` in `T`. -/
theorem Kernel.Foot.Keeps.mono {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ M : Mem}
    {T T' : Nat → Prop} (h : Kernel.Foot.Keeps F fn args m₀ T M) (hT : ∀ j, T' j → T j) :
    Kernel.Foot.Keeps F fn args m₀ T' M :=
  ⟨fun j hj => h.1 j (hT j hj), h.2⟩

/-- **`Kernel.Foot.Keeps` from its first two clauses, at a footprint with no buffer both read
and written**: for every footprint `F` none of whose buffers is both read and written (`hro`),
kernel, arguments, memories `m₀` and `M` and set `T` of threads, if `M` has each block of `m₀`
that a thread of `T` owns and each buffer's block of `m₀` but for its bytes, its own bytes where
`F` does not write the buffer, `M` is a `Kernel.Foot.Keeps`: a read buffer is not written, so its
block's bytes are `m₀`'s and data where `m₀`'s are. `Kernel.Foot.Keeps` before its data clause
was these two clauses; at such a footprint the two forms agree. -/
theorem Kernel.Foot.Keeps.of_ro {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ M : Mem}
    {T : Nat → Prop} (hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
    (h : (∀ j, T j → ∀ b x, m₀.blocks b = some x → x.owner = .thread j → M.blocks b = some x) ∧
      ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb →
        ∀ x, m₀.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs } ∧
          (e.writes = false → bs = x.bytes)) :
    Kernel.Foot.Keeps F fn args m₀ T M := by
  refine ⟨h.1, fun e he cb hcb x hx => ?_⟩
  obtain ⟨bs, hb, hw⟩ := h.2 e he cb hcb x hx
  refine ⟨bs, hb, hw, fun hr ⟨blk, hblk, hby⟩ => ?_⟩
  have hwe : e.writes = false := by
    have := List.all_eq_true.1 hro e he
    simp only [hr, Bool.true_and, Bool.not_eq_true'] at this
    exact this
  rw [hx] at hblk
  cases hblk
  rw [hw hwe] at hb
  exact ⟨_, hb, hby⟩

/-- **A memory with the blocks of a `Kernel.Foot.Keeps` is one**: for every footprint, kernel,
arguments, memory `m₀`, set of threads and memories `M` and `M'` with `M'.blocks = M.blocks`. -/
theorem Kernel.Foot.Keeps.of_blocks {F : Kernel.Foot} {fn : Func} {args : List Val}
    {m₀ M M' : Mem} {T : Nat → Prop} (h : Kernel.Foot.Keeps F fn args m₀ T M)
    (hb : M'.blocks = M.blocks) : Kernel.Foot.Keeps F fn args m₀ T M' := by
  refine ⟨fun j hj b x hx ho => ?_, fun e he cb hcb x hx => ?_⟩
  · rw [hb]
    exact h.1 j hj b x hx ho
  · obtain ⟨bs, h1, h2, h3⟩ := h.2 e he cb hcb x hx
    refine ⟨bs, by rw [hb]; exact h1, h2, fun hr hd => ?_⟩
    obtain ⟨blk, hblk, hby⟩ := h3 hr hd
    exact ⟨blk, by rw [hb]; exact hblk, hby⟩

/-- **A store by a thread outside the set keeps `Kernel.Foot.Keeps`**: for every footprint `F`,
kernel `fn`, arguments `args`, memory `m₀` whose block at each buffer `e`'s argument is read-only
unless `F` writes `e` (`hB`; `Kernel.Foot.Pre.start_bufs` at a start), set `T` of threads, memory
`M` of `Kernel.Foot.Keeps` and store by a thread `w` not in `T` that succeeds with `M'` and keeps
each block's data bytes (`hd`, `Mem.DataBytes`), `M'` is one. The store passed its check
(`Mem.store_inv`, `Mem.check_inv`): its block admits `w`, so it is no block a thread of `T` owns,
and it is writable, so at a buffer's block `F` writes the buffer; it changes only that block's
bytes (`Mem.store_blocks_self`, `Block.put`) and keeps the other blocks (`Mem.store_blocks`). -/
theorem Kernel.Foot.Keeps.store {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ M M' : Mem}
    {T : Nat → Prop}
    (hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      m₀.blocks cb = some x → x.readOnly = !e.writes)
    {l : Layout} {w : Who} {a : Nat} {t : Ty} {v : Val} {p : Ptr} {al : Option Nat}
    {op : Option RmwOp} (hw : ¬ T w.thread) (h : M.store l w a t v p al op = .ok M')
    (hd : ∀ c size, M.DataBytes c size → M'.DataBytes c size)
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
  · obtain ⟨bs0, hbs0, hw0, hd0⟩ := hM.2 e he cb hcb x hx
    by_cases hq : p.block = cb
    · subst hq
      rw [hblk] at hbs0
      cases hbs0
      refine ⟨_, hB2, fun hwe => ?_, fun hr hm => hd _ _ (hd0 hr hm)⟩
      have h1 : x.readOnly = true := by simp [hB e he _ hcb x hx, hwe]
      have h2 : x.readOnly = false := hro
      rw [h1] at h2
      cases h2
    · rw [Mem.store_blocks h hq]
      exact ⟨bs0, hbs0, hw0, fun hr hm => hd _ _ (hd0 hr hm)⟩

/-- **An effect of a thread outside the set keeps `Kernel.Foot.Keeps`**: under `hB` of
`Kernel.Foot.Keeps.store`, for every valuation `V` whose thread is not in `T`, node values,
effect other than an `alloca`'s or a lifetime marker's (`SEff.allocates`) and memory `M` of
`Kernel.Foot.Keeps`, the memory the effect gives from `M` is one if it keeps each block's data
bytes (`hd`, `Mem.DataBytes`): a `load` only logs
(`SEff.apply_load_blocks`), a `store` is the semantics' store (`Kernel.Foot.Keeps.store`). -/
theorem Kernel.Foot.Keeps.apply {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ M M' : Mem}
    {T : Nat → Prop}
    (hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      m₀.blocks cb = some x → x.readOnly = !e.writes)
    {V : Valuation} {vs : List (Except Fault Val)} {e : SEff} (hV : ¬ T V.ctx.who.thread)
    (ha : SEff.allocates [e] = false) (h : e.apply V vs M = .ok M')
    (hd : ∀ c size, M.DataBytes c size → M'.DataBytes c size)
    (hM : Kernel.Foot.Keeps F fn args m₀ T M) : Kernel.Foot.Keeps F fn args m₀ T M' := by
  cases e with
  | load lbl pc p => exact hM.of_blocks (SEff.apply_load_blocks h)
  | store lbl pc v p =>
    simp only [SEff.apply] at h
    split at h
    · obtain ⟨x, -, h⟩ := Except.bind_eq_ok.1 h
      obtain ⟨y, -, h⟩ := Except.bind_eq_ok.1 h
      obtain ⟨q, -, h⟩ := Except.bind_eq_ok.1 h
      exact hM.store hB hV h hd
    · cases h
  | alloca | live => cases ha

/-- **Effects of a thread outside the set keep `Kernel.Foot.Keeps`**: under `hB` of
`Kernel.Foot.Keeps.store`, for every valuation `V` whose thread is not in `T`, node values,
effects `es` without an `alloca`'s or a lifetime marker's (`SEff.allocates`), each keeping each
block's data bytes from every memory it runs from (`hd`, `Mem.DataBytes`), and memories `M` and
`M'`, if `es` run from `M` (`SEff.apply` in turn) to `M'` and `M` is a `Kernel.Foot.Keeps`, so is
`M'` (`Kernel.Foot.Keeps.apply` at each effect). -/
theorem Kernel.Foot.Keeps.foldlM {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ : Mem}
    {T : Nat → Prop}
    (hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      m₀.blocks cb = some x → x.readOnly = !e.writes)
    {V : Valuation} {vs : List (Except Fault Val)} (hV : ¬ T V.ctx.who.thread) :
    ∀ {es : List SEff} {M M' : Mem}, SEff.allocates es = false →
      (∀ e ∈ es, ∀ M M', e.apply V vs M = .ok M' →
        ∀ c size, M.DataBytes c size → M'.DataBytes c size) →
      es.foldlM (SEff.apply V vs) M = .ok M' → Kernel.Foot.Keeps F fn args m₀ T M →
      Kernel.Foot.Keeps F fn args m₀ T M'
  | [], _, _, _, _, h, hM => by
    cases h
    exact hM
  | e :: es, _, _, hA, hd, h, hM => by
    simp only [SEff.allocates, List.any_cons, Bool.or_eq_false_iff] at hA
    rw [List.foldlM_cons] at h
    obtain ⟨M₁, h₁, h⟩ := Except.bind_eq_ok.1 h
    exact Kernel.Foot.Keeps.foldlM hB hV hA.2 (fun e' he' => hd e' (List.mem_cons_of_mem _ he')) h
      (hM.apply hB hV
        (by simp only [SEff.allocates, List.any_cons, List.any_nil, Bool.or_false]; exact hA.1) h₁
        (hd e List.mem_cons_self _ _ h₁))

/-- **A block of a thread outside the set keeps `Kernel.Foot.Keeps`**: under `hB` of
`Kernel.Foot.Keeps.store`, for every valuation `V` whose thread is not in `T` and whose memory is
a `Kernel.Foot.Keeps`, and summary `S` without an `alloca`'s or a lifetime marker's effect whose
effects keep data (`hd`, `Kernel.Foot.KeepsData`), the memory after `S` (`Valuation.after`) is
one: the run's when it succeeds (`Kernel.Foot.Keeps.foldlM`), `V`'s memory when it faults. -/
theorem Kernel.Foot.Keeps.after {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ : Mem}
    {T : Nat → Prop}
    (hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      m₀.blocks cb = some x → x.readOnly = !e.writes)
    {V : Valuation} (hV : ¬ T V.ctx.who.thread) {S : Summary} (hS : SEff.allocates S.effs = false)
    (hd : Kernel.Foot.KeepsData V S) (hM : Kernel.Foot.Keeps F fn args m₀ T V.mem) :
    Kernel.Foot.Keeps F fn args m₀ T (V.after S).mem := by
  show Kernel.Foot.Keeps F fn args m₀ T ((SEff.run V (vals V S.nodes) S.effs).toOption.getD V.mem)
  cases hr : SEff.run V (vals V S.nodes) S.effs with
  | error => exact hM
  | ok me => exact Kernel.Foot.Keeps.foldlM hB hV hS hd hr hM

/-- **A path of a thread outside the set keeps `Kernel.Foot.Keeps` to its last block's entry**:
under `hB` of `Kernel.Foot.Keeps.store`, for every flag, valuation `V` whose thread is not in `T`
and whose memory is a `Kernel.Foot.Keeps`, and path `(l, ds, S) :: ps` whose summaries have no
`alloca`'s or lifetime marker's effect and whose blocks before the last keep data at their entry
valuations (`hd`, `Kernel.Foot.KeepsData`), the entry memory of the path's last block
(`Valuation.lastWith`) is one (`Kernel.Foot.Keeps.after` at each block before it). -/
theorem Kernel.Foot.Keeps.lastWith {F : Kernel.Foot} {fn : Func} {args : List Val} {m₀ : Mem}
    {T : Nat → Prop}
    (hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      m₀.blocks cb = some x → x.readOnly = !e.writes) (contract : Bool) :
    ∀ (V : Valuation) (l : Nat) (S : Summary) (ps : List (Nat × List Cond × Summary)),
      ¬ T V.ctx.who.thread → SEff.allocates S.effs = false →
      (∀ x ∈ ps, SEff.allocates x.2.2.effs = false) →
      (∀ qs, qs <+: ps → Kernel.Foot.KeepsData (V.lastWith contract l S qs).1
        (V.lastWith contract l S qs).2.2) → Kernel.Foot.Keeps F fn args m₀ T V.mem →
      Kernel.Foot.Keeps F fn args m₀ T (V.lastWith contract l S ps).1.mem
  | _, _, _, [], _, _, _, _, hM => hM
  | V, l, S, (l', d', S') :: ps, hV, hS, hps, hd, hM => by
    have h₁ : Kernel.Foot.Keeps F fn args m₀ T (V.intoWith contract l S).mem := by
      rw [Valuation.intoWith_mem]
      exact Kernel.Foot.Keeps.after hB hV hS (hd [] List.nil_prefix) hM
    exact Kernel.Foot.Keeps.lastWith hB contract (V.intoWith contract l S) l' S' ps
      (by rw [(Valuation.intoWith_k contract V l S).1]; exact hV) (hps _ List.mem_cons_self)
      (fun x hx => hps x (List.mem_cons_of_mem _ hx))
      (fun qs hq => hd ((l', d', S') :: qs) ((List.prefix_cons_inj _).2 hq)) h₁

/-- **A thread outside the set that returns along a path keeps `Kernel.Foot.Keeps`**: under `hB`
of `Kernel.Foot.Keeps.store`, for every flag, valuation `V` whose thread is not in `T` and whose
memory is a `Kernel.Foot.Keeps`, path `(l, ds, S) :: ps` whose summaries have no `alloca`'s or
lifetime marker's effect (`noAlloca_mem` at a path of `noAlloca` paths) and whose blocks keep
data at their entry valuations (`hd`, `Kernel.Foot.KeepsData`; `Kernel.Foot.walk_keepsData` at a
footprint's path), and memory `me` that the effects of the path's last block give at its entry
valuation (`SEff.run` at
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
    (hd : ∀ qs, qs <+: ps → Kernel.Foot.KeepsData (V.lastWith contract l S qs).1
      (V.lastWith contract l S qs).2.2)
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
    (Valuation.lastWith_shape contract V l S ps hS hps).2 (hd ps (List.prefix_refl _)) hr
    (Kernel.Foot.Keeps.lastWith hB contract V l S ps hV hS hps hd hM)

/-- **The accesses of a footprint's threads that have run**: for footprint `F`, kernel `fn`,
arguments `args`, indices `ix e t j` (element `j` is one of thread `t`'s in buffer `e`), element
width `wd e` of buffer `e` in bytes, count `k` and trace `tr`, every access of `tr` is by a thread
below `k`, and is either a read, not an `atomicrmw`'s, of a block that no buffer `F` writes names
(`Kernel.argBlock`), or an access without `!invariant.load` of the `wd e` bytes at offset
`j * wd e` of the block of a buffer `e` that `F` writes, for an element `j` of its thread `t`
(`ix e t j`). -/
def Kernel.Foot.Accs (F : Kernel.Foot) (fn : Func) (args : List Val)
    (ix : Kernel.FootBuf → Nat → Nat → Prop) (wd : Kernel.FootBuf → Nat) (k : Nat)
    (tr : List Event) : Prop :=
  ∀ a, Event.access a ∈ tr → a.who.thread < k ∧
    ((∀ e ∈ F.bufs, e.writes = true → Kernel.argBlock fn args e.param ≠ some a.ptr.block) ∧
        a.write = false ∧ a.atomic = none ∨
      ∃ e ∈ F.bufs, e.writes = true ∧ Kernel.argBlock fn args e.param = some a.ptr.block ∧
        a.invariant = false ∧
        (∃ j, ix e a.who.thread j ∧ a.ptr.off = ((j * wd e : Nat) : Int)) ∧ a.len = wd e)

/-- **The empty trace has a footprint's accesses**, for every footprint, kernel, arguments,
indices, widths and count. -/
theorem Kernel.Foot.Accs.nil {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {k : Nat} :
    Kernel.Foot.Accs F fn args ix wd k [] :=
  fun _ ha => by cases ha

/-- **A read of a block no written buffer names keeps `Kernel.Foot.Accs`**: for every footprint
`F`, kernel `fn`, arguments `args`, indices, widths, count `k` and trace of `Kernel.Foot.Accs` at
`k`, thread `w` below `k`, pointer `q` into a block that no buffer `F` writes names, length and
`!invariant.load` flag, the trace with `w`'s read of `q` (not an `atomicrmw`'s) before it is one at
`k`. -/
theorem Kernel.Foot.Accs.read {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {k : Nat} {tr : List Event}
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
thread `w` below `k`, offset `o` equal to an element `j` of `w`'s (`ix e` at `w`'s number) times
`wd e`, length `n` equal to `wd e`, write flag and `atomicrmw` operation, the trace with `w`'s
access of the `n` bytes at `o` of `b`, without `!invariant.load`, before it is one at `k`. -/
theorem Kernel.Foot.Accs.write {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {k : Nat} {tr : List Event}
    (h : Kernel.Foot.Accs F fn args ix wd k tr) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    (hwe : e.writes = true) {b : Nat} (hb : Kernel.argBlock fn args e.param = some b) {w : Who}
    (hw : w.thread < k) {o : Int} (ho : ∃ j, ix e w.thread j ∧ o = ((j * wd e : Nat) : Int))
    {n : Nat}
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
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {k j : Nat}
    {tr : List Event}
    (h : Kernel.Foot.Accs F fn args ix wd k tr) (hj : k ≤ j) :
    Kernel.Foot.Accs F fn args ix wd j tr :=
  fun a ha => ⟨Nat.lt_of_lt_of_le (h a ha).1 hj, (h a ha).2⟩

/-- **Each element of a written buffer is one thread's at most**: for footprint `F` and indices
`ix`, two threads `t` and `t'` whose elements (`ix e t j`, `ix e t' j`) of a buffer `e` that `F`
writes share an element `j` are one thread. -/
def Kernel.Foot.Excl (F : Kernel.Foot) (ix : Kernel.FootBuf → Nat → Nat → Prop) : Prop :=
  ∀ e ∈ F.bufs, e.writes = true → ∀ t t' j, ix e t j → ix e t' j → t = t'

/-- **A thread's elements of a buffer: its index, or its index and its partner**: for indices
`f e t` of thread `t` in buffer `e` and partners `x e`, the elements `j` of `t` in `e`. At a
buffer with no partner (`x e = none`) the one element `f e t`; at one with partner `s`, the
elements `f e t` and `f e t ^^^ s` when `f e t < f e t ^^^ s` (the guard `i < i ^ s` of a
compare-and-swap step, as in bitonic_global_step of max/kernels/src/nn/argsort.mojo), and none
when not. -/
def Kernel.pairIx (f : Kernel.FootBuf → Nat → Nat) (x : Kernel.FootBuf → Option Nat) :
    Kernel.FootBuf → Nat → Nat → Prop :=
  fun e t j => match x e with
    | none => j = f e t
    | some s => f e t < f e t ^^^ s ∧ (j = f e t ∨ j = f e t ^^^ s)

/-- **A buffer with no partner has its thread's index as its one element**: for every index
`f`, partners `x` and buffer `e` with no partner (`x e = none`), thread `t` and element `j`,
`Kernel.pairIx f x e t j` holds exactly when `j = f e t`. -/
theorem Kernel.pairIx_none {f : Kernel.FootBuf → Nat → Nat} {x : Kernel.FootBuf → Option Nat}
    {e : Kernel.FootBuf} (h : x e = none) (t j : Nat) :
    Kernel.pairIx f x e t j ↔ j = f e t := by
  simp only [Kernel.pairIx, h]

/-- **A buffer with a partner has its thread's index and the index xor the partner as its
elements, the first below the second**: for every index `f`, partners `x` and buffer `e` with the
partner `s` (`x e = some s`), thread `t` and element `j`, `Kernel.pairIx f x e t j` holds exactly
when `f e t < f e t ^^^ s` and `j` is one of the two. -/
theorem Kernel.pairIx_some {f : Kernel.FootBuf → Nat → Nat} {x : Kernel.FootBuf → Option Nat}
    {e : Kernel.FootBuf} {s : Nat} (h : x e = some s) (t j : Nat) :
    Kernel.pairIx f x e t j ↔ f e t < f e t ^^^ s ∧ (j = f e t ∨ j = f e t ^^^ s) := by
  simp only [Kernel.pairIx, h]

/-- **A thread's index and its partner above it, by an injective index, are
`Kernel.Foot.Excl`**: for every footprint `F`, index `f e t` of thread `t` in buffer `e`
injective at each buffer `F` writes, and partners `x`, the elements `Kernel.pairIx f x` meet
`Kernel.Foot.Excl`. Two threads' indices `a ≠ b` with `a < a ^^^ s` and `b < b ^^^ s` share no
element of `a`, `a ^^^ s`, `b` and `b ^^^ s` (`Kernel.xor_apart`). -/
theorem Kernel.Foot.Excl.of_pair {F : Kernel.Foot} {f : Kernel.FootBuf → Nat → Nat}
    {x : Kernel.FootBuf → Option Nat}
    (h : ∀ e ∈ F.bufs, e.writes = true → Function.Injective (f e)) :
    Kernel.Foot.Excl F (Kernel.pairIx f x) := by
  intro e he hw t t' j h₁ h₂
  cases hx : x e with
  | none =>
    simp only [Kernel.pairIx, hx] at h₁ h₂
    exact h e he hw (h₁.symm.trans h₂)
  | some s =>
    simp only [Kernel.pairIx, hx] at h₁ h₂
    obtain ⟨ha, h₁⟩ := h₁
    obtain ⟨hb, h₂⟩ := h₂
    by_contra hne
    have hab : f e t ≠ f e t' := fun hq => hne (h e he hw hq)
    obtain ⟨d₁, d₂, d₃⟩ := Kernel.xor_apart hab ha hb
    rcases h₁ with rfl | rfl <;> rcases h₂ with h₂ | h₂
    · exact hab h₂
    · exact d₁ h₂
    · exact d₂ h₂
    · exact d₃ h₂

/-- **One element a thread, injective at each written buffer, is `Kernel.Foot.Excl`**: for
every footprint `F` and index `f e t` of thread `t` in buffer `e` injective at each buffer `F`
writes, the indices whose only element of thread `t` is `f e t` meet `Kernel.Foot.Excl`:
`Kernel.Foot.Excl.of_pair` at no partner. -/
theorem Kernel.Foot.Excl.of_injective {F : Kernel.Foot} {f : Kernel.FootBuf → Nat → Nat}
    (h : ∀ e ∈ F.bufs, e.writes = true → Function.Injective (f e)) :
    Kernel.Foot.Excl F fun e t j => j = f e t :=
  Kernel.Foot.Excl.of_pair (x := fun _ => none) h

/-- **A trace of a footprint's accesses is race-free and keeps its promises**: for every
footprint `F`, kernel `fn`, arguments `args`, indices `ix`, widths `wd`, count, trace `tr` of
`Kernel.Foot.Accs` and launch `L`, if each element of a buffer that `F` writes is one thread's at
most (`Kernel.Foot.Excl`, so distinct threads access distinct elements of it) and the buffers'
arguments name distinct blocks (`Kernel.Foot.Pre`'s field `apart`; so one buffer's element width
at each written block), then under the premises of `racy_iff` the trace has no race (the core's
`racy` at `sig`), and it keeps the promise of `!invariant.load` (the core's `kept` at `sig`,
`kept_of_split` at the written buffers' blocks). Two conflicting accesses of different threads
would be at one written buffer's block, a plain read there being excluded, at elements `j * wd e`
of that buffer of the two threads, which are distinct elements and so disjoint.
`racy_kept_pointwise` is the case of one written block and the thread's number as its index;
`wd e` may be 0, where no access overlaps. -/
theorem Kernel.Foot.Accs.racy_kept {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {k : Nat} {tr : List Event}
    {L : Launch} (h : Kernel.Foot.Accs F fn args ix wd k tr) (hix : Kernel.Foot.Excl F ix)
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
      obtain ⟨jx, hjx, hxo⟩ := hxo
      obtain ⟨jy, hjy, hyo⟩ := hyo
      have hA : jx * wd ex + wd ex ≤ jy * wd ex ∨ jy * wd ex + wd ex ≤ jx * wd ex := by
        have := apart_stride 0 (le_refl (wd ex)) jx jy
          (fun hj : jx = jy => ht (hix ex hex hexw _ _ _ hjx (by rw [hj]; exact hjy)))
        simpa using this
      generalize jx * wd ex = A at hA hxo
      generalize jy * wd ex = B at hA hyo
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
`j * wd e` for an element `j` of `V`'s thread `t` (`ix e t j`), the load's type stores the length
`wd e` (`Layout.stored`)
and it has no `!invariant.load`. For a `store`: if its statement is a `store` and its pointer
has an address, that address is in a written buffer `e`'s block at that offset and the store's
type stores that length. An `alloca`'s or a lifetime marker's effect never meets it. Where the
statement is not the effect's kind or the pointer has no address, it holds and says nothing: such
an effect faults in `SEff.apply` and logs no access. The places of the accesses
`Kernel.Foot.Accs` allows. A store at `Kernel.Foot.Pre.store_at`'s pointer
`⟨c, n * z⟩` of `e`'s block `c` is at its place where `ix e t n` holds and `wd e` is `z`,
`t`'s stored size; a load at `Kernel.Foot.Pre.load_data`'s pointer of a buffer `F` does not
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
    (ix : Kernel.FootBuf → Nat → Nat → Prop) (wd : Kernel.FootBuf → Nat) (V : Valuation)
    (vs : List (Except Fault Val)) : SEff → Prop
  | .load lbl pc p => ∀ (dst : Option Nat) (vol : Bool) (t : Ty) (a : Nat) (pv : Value)
      (al : Option Nat) (md : List (String × Nat)),
      V.stmt lbl pc = some ⟨dst, .load vol t (.mk (.ptr a) pv) al, md⟩ →
      ∀ y q, p.eval V vs = .ok y → y.addr? = .ok q →
        (∀ e ∈ F.bufs, e.writes = true → Kernel.argBlock fn args e.param ≠ some q.block) ∨
        ∃ e ∈ F.bufs, e.writes = true ∧ Kernel.argBlock fn args e.param = some q.block ∧
          md.any (·.1 == "invariant.load") = false ∧
          (∃ j, ix e V.ctx.who.thread j ∧ q.off = ((j * wd e : Nat) : Int)) ∧
          V.ctx.prog.layout.stored t = wd e
  | .store lbl pc _ p => ∀ (dst : Option Nat) (vol : Bool) (t : Ty) (pv : Value) (a : Nat)
      (pv' : Value) (al : Option Nat) (md : List (String × Nat)),
      V.stmt lbl pc = some ⟨dst, .store vol (.mk t pv) (.mk (.ptr a) pv') al, md⟩ →
      ∀ y q, p.eval V vs = .ok y → y.addr? = .ok q →
        ∃ e ∈ F.bufs, e.writes = true ∧ Kernel.argBlock fn args e.param = some q.block ∧
          (∃ j, ix e V.ctx.who.thread j ∧ q.off = ((j * wd e : Nat) : Int)) ∧
          V.ctx.prog.layout.stored t = wd e
  | .alloca .. | .live .. => False

/-- **An effect at a footprint's place at fewer elements is at its place at more**: for every
footprint `F`, kernel `fn`, arguments `args`, indices `ix` and `ix'`, widths `wd`, valuation `V`
and node values `vs`, if at each written buffer of `F` every element `ix` gives a thread is one
`ix'` gives it, every effect at `F`'s place at `ix` (`Kernel.Foot.EffAt`) is at its place at
`ix'`: `EffAt` reads `ix` only at a written buffer's element. -/
theorem Kernel.Foot.EffAt.congr {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix ix' : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {V : Valuation}
    {vs : List (Except Fault Val)}
    (hix : ∀ e ∈ F.bufs, e.writes = true → ∀ t j, ix e t j → ix' e t j) :
    ∀ {x : SEff}, Kernel.Foot.EffAt F fn args ix wd V vs x →
      Kernel.Foot.EffAt F fn args ix' wd V vs x
  | .load .., h => fun dst vol t a pv al md hs y q hy hq =>
    (h dst vol t a pv al md hs y q hy hq).imp id fun ⟨e, he, hw, hb, hi, ⟨j, hj, ho⟩, hn⟩ =>
      ⟨e, he, hw, hb, hi, ⟨j, hix e he hw _ _ hj, ho⟩, hn⟩
  | .store .., h => fun dst vol t pv a pv' al md hs y q hy hq =>
    let ⟨e, he, hw, hb, ⟨j, hj, ho⟩, hn⟩ := h dst vol t pv a pv' al md hs y q hy hq
    ⟨e, he, hw, hb, ⟨j, hix e he hw _ _ hj, ho⟩, hn⟩
  | .alloca .., h => False.elim h
  | .live .., h => False.elim h

/-- **An effect at a thread's index and partner, at written buffers with no partner, is at its
index**: for every footprint `F`, kernel `fn`, arguments `args`, index `f` and partners `x` with
no partner at a buffer of `F` that `F` writes (`hx`), widths `wd`, valuation `V`, node values `vs`
and effect `y`, if `y` is at `F`'s place at `Kernel.pairIx f x` (`Kernel.Foot.EffAt`), it is at
its place at the index `f` alone (`Kernel.Foot.EffAt.congr`, `Kernel.pairIx_none`). -/
theorem Kernel.Foot.EffAt.unpair {F : Kernel.Foot} {fn : Func} {args : List Val}
    {f : Kernel.FootBuf → Nat → Nat} {x : Kernel.FootBuf → Option Nat} {wd : Kernel.FootBuf → Nat}
    {V : Valuation} {vs : List (Except Fault Val)}
    (hx : ∀ e ∈ F.bufs, e.writes = true → x e = none) {y : SEff}
    (h : Kernel.Foot.EffAt F fn args (Kernel.pairIx f x) wd V vs y) :
    Kernel.Foot.EffAt F fn args (fun e t j => j = f e t) wd V vs y :=
  Kernel.Foot.EffAt.congr (fun e he hw t j => (Kernel.pairIx_none (hx e he hw) t j).1) h

/-- **An effect at a footprint's place keeps `Kernel.Foot.Accs`**: for every footprint `F`,
kernel `fn`, arguments `args`, indices `ix`, widths `wd`, count `j`, valuation `V` whose thread
is below `j`, node values `vs`, effect `e` at `F`'s place (`Kernel.Foot.EffAt`) and memories `M`
and `M'`, if `e` gives `M'` from `M` (`SEff.apply`) and `M`'s trace has `F`'s accesses at `j`,
so does `M'`'s. A `load` logs one access of the length its type stores (`Layout.stored`) with
its `!invariant.load` flag (`Kernel.Foot.Accs.read`, `Kernel.Foot.Accs.write`); a `store` that
succeeds logs one write of that length (`Mem.store_inv`, `Kernel.Foot.Accs.write`). The premises
that carry the weight are `he`, the access's place, length and flag, and `hw`, its thread. -/
theorem Kernel.Foot.Accs.apply {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {j : Nat} {V : Valuation}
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
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {j : Nat} {V : Valuation}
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
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {j : Nat} {V : Valuation}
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
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {j : Nat}
    {contract : Bool} :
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
valuation (step count 0), and on each path it walks to `ret` the effects of each block keep data
bytes (`Kernel.Foot.KeepsData`), the last block's effects run (to `me`) and add only accesses
of thread `k` that `Kernel.Foot.Accs` allows, so that `me`'s trace has them at `k + 1`. The
kernel's own part of `Kernel.safe_of_tree`'s premise `H`: the guards of its paths, the data its
blocks keep, the run of the effects of each one's last block and the place of their accesses;
the memory the other threads leave is `Kernel.Foot.Keeps.path`'s, and the accesses follow from
the places of the effects along the path (`Kernel.Foot.Accs.path`, `Kernel.Foot.EffAt`). -/
def Kernel.Foot.Step (F : Kernel.Foot) (fn : Func) (args : List Val)
    (ix : Kernel.FootBuf → Nat → Nat → Prop) (wd : Kernel.FootBuf → Nat) (contract : Bool)
    (paths : List (List (Nat × List Cond × Summary))) (g : Grid) (c : Nat → Ctx) : Prop :=
  ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (· = k) M →
    Kernel.Foot.Accs F fn args ix wd k M.trace → (Grid.thread g k).frames = [f] →
    (∀ p ∈ paths, PathGuard contract (Valuation.entry (c k) 0 M f) p) ∧
    ∀ l ds S q, (l, ds, S) :: q ∈ paths →
      WalkWith contract (Valuation.entry (c k) 0 M f) ((l, ds, S) :: q) →
      ((Valuation.entry (c k) 0 M f).lastWith contract l S q).2.2.exit = .ret →
      (∀ qs, qs <+: q → Kernel.Foot.KeepsData
        ((Valuation.entry (c k) 0 M f).lastWith contract l S qs).1
        ((Valuation.entry (c k) 0 M f).lastWith contract l S qs).2.2) ∧
      ∃ me, SEff.run ((Valuation.entry (c k) 0 M f).lastWith contract l S q).1
        (vals ((Valuation.entry (c k) 0 M f).lastWith contract l S q).1
          ((Valuation.entry (c k) 0 M f).lastWith contract l S q).2.2.nodes)
        ((Valuation.entry (c k) 0 M f).lastWith contract l S q).2.2.effs = .ok me ∧
        Kernel.Foot.Accs F fn args ix wd (k + 1) me.trace

/-- **A footprint's accesses at indices that agree on its written buffers**: for every footprint
`F`, kernel `fn`, arguments `args`, indices `ix` and `ix'` that give each thread the same
elements of each buffer of `F` that `F` writes (`hix`), widths `wd`, count `k` and trace `tr`, if
`tr` has `F`'s accesses at `ix` (`Kernel.Foot.Accs`, which reads the indices of written buffers
only), it has them at `ix'`. -/
theorem Kernel.Foot.Accs.congr {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix ix' : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {k : Nat}
    {tr : List Event} (hix : ∀ e ∈ F.bufs, e.writes = true → ∀ t j, ix e t j ↔ ix' e t j)
    (h : Kernel.Foot.Accs F fn args ix wd k tr) : Kernel.Foot.Accs F fn args ix' wd k tr := by
  intro a ha
  obtain ⟨hk, h⟩ := h a ha
  exact ⟨hk, h.imp id fun ⟨e, he, hw, hb, hi, ⟨j, hj, ho⟩, hl⟩ =>
    ⟨e, he, hw, hb, hi, ⟨j, (hix e he hw _ j).1 hj, ho⟩, hl⟩⟩

-- `Kernel.Foot.Accs.congr`'s 0b79b783 form, at indices that agree on every buffer.
example {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix ix' : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {k : Nat}
    {tr : List Event} (hix : ∀ e ∈ F.bufs, ∀ t j, ix e t j ↔ ix' e t j)
    (h : Kernel.Foot.Accs F fn args ix wd k tr) : Kernel.Foot.Accs F fn args ix' wd k tr :=
  h.congr fun e he _ => hix e he

/-- **A footprint's step at indices that agree on its written buffers**: for every footprint `F`,
kernel `fn`, arguments `args`, indices `ix` and `ix'` that give each thread the same elements of
each buffer of `F` that `F` writes (`hix`), widths `wd`, flag `contract`, paths, grid `g` and
contexts `c`, if the paths step at `ix` (`Kernel.Foot.Step`), they step at `ix'`
(`Kernel.Foot.Accs.congr` on the accesses it is given and on those it adds). -/
theorem Kernel.Foot.Step.congr {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix ix' : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {contract : Bool}
    {paths : List (List (Nat × List Cond × Summary))} {g : Grid} {c : Nat → Ctx}
    (hix : ∀ e ∈ F.bufs, e.writes = true → ∀ t j, ix e t j ↔ ix' e t j)
    (h : Kernel.Foot.Step F fn args ix wd contract paths g c) :
    Kernel.Foot.Step F fn args ix' wd contract paths g c := by
  intro k hk M f hM hA hf
  obtain ⟨hG, hW⟩ := h k hk M f hM (hA.congr fun e he hw t j => (hix e he hw t j).symm) hf
  refine ⟨hG, fun l ds S q hp hw hr => ?_⟩
  obtain ⟨hK, me, hme, hA'⟩ := hW l ds S q hp hw hr
  exact ⟨hK, me, hme, hA'.congr hix⟩

-- `Kernel.Foot.Step.congr`'s 0b79b783 form, at indices that agree on every buffer.
example {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix ix' : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {contract : Bool}
    {paths : List (List (Nat × List Cond × Summary))} {g : Grid} {c : Nat → Ctx}
    (hix : ∀ e ∈ F.bufs, ∀ t j, ix e t j ↔ ix' e t j)
    (h : Kernel.Foot.Step F fn args ix wd contract paths g c) :
    Kernel.Foot.Step F fn args ix' wd contract paths g c :=
  h.congr fun e he _ => hix e he

/-- **A step at a thread's index and partner, at written buffers with no partner, is a step at
its index**: for every footprint `F`, kernel `fn`, arguments `args`, index `f` and partners `x`
with no partner at a buffer of `F` that `F` writes (`hx`), widths `wd`, flag `contract`, paths,
grid `g` and contexts `c`, if the paths step at `Kernel.pairIx f x`, they step at the index `f`
alone (`Kernel.Foot.Step.congr`, `Kernel.pairIx_none`). -/
theorem Kernel.Foot.Step.unpair {F : Kernel.Foot} {fn : Func} {args : List Val}
    {f : Kernel.FootBuf → Nat → Nat} {x : Kernel.FootBuf → Option Nat} {wd : Kernel.FootBuf → Nat}
    {contract : Bool} {paths : List (List (Nat × List Cond × Summary))} {g : Grid}
    {c : Nat → Ctx} (hx : ∀ e ∈ F.bufs, e.writes = true → x e = none)
    (h : Kernel.Foot.Step F fn args (Kernel.pairIx f x) wd contract paths g c) :
    Kernel.Foot.Step F fn args (fun e t j => j = f e t) wd contract paths g c :=
  h.congr fun e he hw t j => Kernel.pairIx_none (hx e he hw) t j

-- `Kernel.Foot.Step.unpair`'s 0b79b783 form, with no partner at any buffer.
example {F : Kernel.Foot} {fn : Func} {args : List Val}
    {f : Kernel.FootBuf → Nat → Nat} {x : Kernel.FootBuf → Option Nat} {wd : Kernel.FootBuf → Nat}
    {contract : Bool} {paths : List (List (Nat × List Cond × Summary))} {g : Grid}
    {c : Nat → Ctx} (hx : ∀ e ∈ F.bufs, x e = none)
    (h : Kernel.Foot.Step F fn args (Kernel.pairIx f x) wd contract paths g c) :
    Kernel.Foot.Step F fn args (fun e t j => j = f e t) wd contract paths g c :=
  h.unpair fun e he _ => hx e he

/-- **The invariant over a footprint's threads, from its step**: for every footprint `F`, kernel
`fn`, layout, arguments `args` and memory `m` of `F.Pre`, program, launch `L`, address choice,
oracle, start `(g, c)` from `m`, indices `ix` with each element of a written buffer one thread's
at most (`hix`, `Kernel.Foot.Excl`), widths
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
each written buffer's access at offset `j * wd e` for an element `j` of the thread's
(`ix e t j`) and length `wd e` and says nothing of the
values stored or loaded (a `poison` store and a `!noundef` load after it are the guards' and the
runs' part of `hstep`). `F.Pre` gives only the buffers' blocks and their distinctness here; where
no memory has it (an argument it refuses), the statement holds and says nothing. -/
theorem Kernel.Foot.H_of_step {F : Kernel.Foot} {fn : Func} {lay : Layout} {args : List Val}
    {m : Mem} {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {contract : Bool}
    {paths : List (List (Nat × List Cond × Summary))} {prog : Program} {L : Launch}
    {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hP : F.Pre fn lay args m) (h : Grid.start prog fn L args m ch ω = .ok (g, c))
    (hix : Kernel.Foot.Excl F ix)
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
  obtain ⟨hd, me, hr', ha⟩ := hE l' ds S q hp hw hr
  have hV : ¬ k + 1 ≤ (Valuation.entry (c k) 0 M f).ctx.who.thread := by
    show ¬ k + 1 ≤ (c k).who.thread
    rw [(Grid.start_ctx h k).2.1]
    exact Nat.not_succ_le_self k
  exact ⟨me, hr', Kernel.Foot.Keeps.path (T := (k + 1 ≤ ·)) hB hV (noAlloca_mem hn hp) hd
    (hM.1.mono fun _ hj => Nat.le_of_succ_le hj) hr', ha⟩

/-- **A loop-free kernel is safe from its footprint's step**, for every footprint `F`, flag,
program, kernel `fn`, launch, layout, arguments and memory of `F.Pre`, admission, indices `ix`
with each element of a written buffer one thread's at most (`Kernel.Foot.Excl`), widths and list
of paths that the entry check, the tree check and `noAlloca` accept: `Kernel.Safe` for the
observation of the blocks, from the start at every admitted choice (`hs`) and `F`'s step at
each such start (`hstep`, `Kernel.Foot.Step`); the tree check is `Kernel.treeOk`.
`Kernel.safe_of_tree` at `Kernel.Foot.H_of_step`, the caller's pointer bytes from `F.Pre`'s field
`closed` (`Mem.Closed.bytesIn`). The premises that carry the weight: the entry check `hc` alone
ties the summaries of `paths` to `fn`'s code (the path checker refuses a summary without its
nodes' obligations), and `hstep` and `hix` (`Kernel.Foot.H_of_step`); where no memory has
`F.Pre`, it says nothing. -/
theorem Kernel.Foot.safe_of_step {F : Kernel.Foot} {contract : Bool} {prog : Program} {fn : Func}
    {L : Launch} {lay : Layout} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} {ix : Kernel.FootBuf → Nat → Nat → Prop}
    {wd : Kernel.FootBuf → Nat} {paths : List (List (Nat × List Cond × Summary))}
    (hc : coversEntryWith contract prog fn paths = true) (ht : Kernel.treeOk paths = true)
    (hn : noAlloca paths = true) (hP : F.Pre fn lay args m)
    (hs : ∀ ch ω, adm ch ω → ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    (hix : Kernel.Foot.Excl F ix)
    (hstep : ∀ ch ω g c, adm ch ω → Grid.start prog fn L args m ch ω = .ok (g, c) →
      Kernel.Foot.Step F fn args ix wd contract paths g c)
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_tree hc ht hP.closed.bytesIn hs
    (fun ch ω g c ha hst => Kernel.Foot.H_of_step hP hst hix hn (hstep ch ω g c ha hst)) hfn


-- `Kernel.Foot.safe_of_step`'s form at 5a7795a9, the tree check `pathTree` itself.
example {F : Kernel.Foot} {contract : Bool} {prog : Program} {fn : Func}
    {L : Launch} {lay : Layout} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} {ix : Kernel.FootBuf → Nat → Nat → Prop}
    {wd : Kernel.FootBuf → Nat} {paths : List (List (Nat × List Cond × Summary))}
    (hc : coversEntryWith contract prog fn paths = true) (ht : pathTree paths = true)
    (hn : noAlloca paths = true) (hP : F.Pre fn lay args m)
    (hs : ∀ ch ω, adm ch ω → ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    (hix : Kernel.Foot.Excl F ix)
    (hstep : ∀ ch ω g c, adm ch ω → Grid.start prog fn L args m ch ω = .ok (g, c) →
      Kernel.Foot.Step F fn args ix wd contract paths g c)
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) :=
  Kernel.Foot.safe_of_step hc (Kernel.treeOk_of_tree ht) hn hP hs hix hstep hfn

end MojoProof.Sym
