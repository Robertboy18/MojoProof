import MojoProof.Kernels.FootRun

/-!
# The values of a path's operands at a thread's start

The facts that give a block's `getelementptr`s their operands, and its loads, float operations
and stores their values, at a thread's entry valuation on a start's memory, for the theorem over
a launch family (docs/proofs/safe.md, "The theorem over a launch family (plan)"):
`Sym.Kernel.Foot.Pre.gep_node` (MojoProof/Kernels/FootLaunch.lean) asks of a `getelementptr` node a
base that is a buffer's block at offset 0, an index that is a word below the buffer's count, and
a memory of the caller's shape at the block; a load or a store at that pointer asks the block
itself. No module of the witness check imports it.

* `Sym.Kernel.Foot.Pre.start_shape`: the start's memory has the caller's shape at each buffer's
  block (`Sem.Grid.start_blocks`).
* `Sym.Kernel.lastWith_sameShape`: along a path whose summaries have no `alloca`'s effects, a
  shape the first block's entry memory has is the last block's entry memory's too
  (`Sym.Valuation.lastWith_shape`).
* `Sym.SEff.apply_load_log`: a `load` effect logs one read of its pointer by its thread.
* `Sym.SEff.apply_load_blocks`, `Sym.SEff.foldlM_loads_blocks`, `Sym.Valuation.after_loads_blocks`:
  a block whose effects are all loads keeps the memory's blocks.
* `Sym.Kernel.Foot.Pre.load_data`, `Sym.Kernel.Foot.Pre.store_at`: at a memory with the caller's
  block but for its bytes, whose bytes over the buffer's extent are data, the load of an element
  of a buffer gives a defined value, and the store of an encodable value into a written buffer
  succeeds.
* `Sym.Kernel.load_scalar_bits`, `Sym.Kernel.load_fp_bits`, `Sym.Kernel.floatBin_bits`,
  `Sym.SNode.eval_fbin_bits`: a defined integer or float load is a word, and a float operation
  `Kernel.floatV` accepts on two words is a word.
* `Sym.Grid.start_reach_advance_keeps`, `Sym.Grid.start_others_keep`: a step keeps every block
  whose owner excludes its thread, so the other threads' runs keep the blocks a thread owns (its
  copies), bytes included.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The start keeps a buffer's shape**: for every footprint `F`, kernel `fn`, layout,
arguments `args` and memory `m` of `F.Pre`, buffer `e` of `F` whose argument names block `c`
(`Kernel.argBlock`), and program, launch, address choice and oracle whose start from `m` gives
grid `g`: the start's memory has `m`'s shape at `c` (`Mem.SameShape`, `Block.shape`). Block `c`
is a block of `m` (`F.Pre`'s field `nowrap`, `Mem.FitsIn`), which the start keeps unchanged
(`Grid.start_blocks`). It is the premise on the memory of `Kernel.Foot.Pre.gep_node` at a
thread's entry valuation on the start's memory (`Valuation.entry`). -/
theorem Kernel.Foot.Pre.start_shape {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (hP : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) {prog : Program} {L : Launch}
    {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {cx : Nat → Ctx}
    (h : Grid.start prog fn L args m ch oracle = .ok (g, cx)) : m.SameShape (· = c) g.mem := by
  obtain ⟨c', hc', -, blk, hb, -⟩ := hP.nowrap e he
  rw [hc] at hc'
  cases hc'
  intro b hbc
  subst hbc
  rw [hb, Grid.start_blocks h hb]

/-- **A path without `alloca`'s keeps a shape to its last block**: for every set of block
numbers `T`, memory `m`, valuation `V` whose memory has `m`'s shape at every number of `T`
(`Mem.SameShape`), flag, label, summary `S` and path `ps` whose summaries have no `alloca`'s
effect (`SEff.allocates`): the entry memory of the path's last block (`Valuation.lastWith`) has
`m`'s shape at every number of `T` (`Valuation.lastWith_shape`: each block's effects keep every
block's shape). With `Kernel.Foot.Pre.start_shape` at a thread's entry valuation on the start's
memory, the premise on the memory of `Kernel.Foot.Pre.gep_node` at every block of such a path. -/
theorem Kernel.lastWith_sameShape {T : Nat → Prop} {m : Mem} {V : Valuation}
    (hV : m.SameShape T V.mem) (contract : Bool) (l : Nat) (S : Summary)
    (ps : List (Nat × List Cond × Summary)) (hS : SEff.allocates S.effs = false)
    (hps : ∀ x ∈ ps, SEff.allocates x.2.2.effs = false) :
    m.SameShape T (V.lastWith contract l S ps).1.mem :=
  fun b hb => (hV b hb).trans ((Valuation.lastWith_shape contract V l S ps hS hps).1 b trivial)

-- `Kernel.argBlock_agg` and `Kernel.Foot.Pre.copyBase_start` (a73a8c94, this file), deleted in
-- 7551f2cd when nothing used them (`Kernel.Foot.Pre.base_val` gives a buffer's base at every block
-- of a path): their old statements, from `Kernel.argBlock_some` and `Kernel.copyLoad_start`.
example {fn : Func} {args : List Val} {i c : Nat}
    (h : Kernel.argBlock fn args i = some c) {x : Val} {xs : List Val}
    (hv : args[i]? = some (.agg (x :: xs))) : x = .ptr ⟨c, 0⟩ := by
  obtain ⟨⟨b, o⟩, rfl, h0, hp | ⟨vs, hp⟩⟩ := Kernel.argBlock_some h
  · rw [hv] at hp
    cases hp
  · rw [hv] at hp
    cases hp
    simp only at h0
    subst h0
    rfl

example {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (h : Grid.start prog fn L args m ch oracle = .ok (g, c)) {k : Nat}
    (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f]) {i : Nat}
    {q : Param} {r : Nat} (hp : fn.params[i]? = some q) (hr : q.name = some r)
    (hu : (fn.params.take i).all (·.name != some r) = true) {lbl pc : Nat} {d : Option Nat}
    {vol : Bool} {t : Ty} {ts : List Ty} {sp : Nat} {o : Value} {al : Option Nat}
    {md : List (String × Nat)}
    (hs : fn.stmtAt lbl pc = some ⟨d, .load vol (.struct (t :: ts)) ⟨.ptr sp, o⟩ al, md⟩)
    (hl : Kernel.copyLoad prog.layout q (.struct (t :: ts)) sp al md = true) {v : Val}
    (hv : args[i]? = some v)
    (hrt : ∃ bs, prog.layout.encode (.struct (t :: ts)) v = some bs ∧
      prog.layout.decode (.struct (t :: ts)) bs = some v)
    (hal : prog.layout.alignOf al (.struct (t :: ts)) ∣ 2 ^ (prog.layout.ptr 0).1) {b : Nat}
    (hb : Kernel.argBlock fn args i = some b) {M : Mem}
    (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) (n : Nat)
    {vs : List (Except Fault Val)} {a : SVal} (ha : a.eval (Valuation.entry (c k) n M f) vs = .ok v)
    (hfn : prog.entry fn.name = some fn := by rfl) :
    (SNode.extract [0] a).eval (Valuation.entry (c k) n M f) vs = .ok (.ptr ⟨b, 0⟩) := by
  have hld := Kernel.copyLoad_start h hk hf hp hr hu hs hl hv hrt hal hM n vs hfn
  obtain ⟨t', f', h1, h2, h3, -⟩ := Kernel.start_frame_fn h hfn k hk
  have hff : f' = f := by
    simp only [Grid.thread, h1] at hf
    rw [h2] at hf
    exact (List.cons.inj hf).1
  subst hff
  obtain ⟨x, xs, rfl, hx⟩ :=
    SNode.extract_load (Valuation.stmt_of_fn (V := Valuation.entry (c k) n M f') h3 hs) hld ha
  obtain ⟨⟨b', o'⟩, rfl, h0, hq | ⟨ws, hq⟩⟩ := Kernel.argBlock_some hb
  · rw [hv] at hq
    cases hq
  · rw [hv] at hq
    cases hq
    simp only at h0
    subst h0
    rw [hx]

/-- **A `load` effect logs one read**: for every valuation `V`, node values, memories `m` and `m'`,
label, statement and pointer operand `p`, if the `load` effect gives `m'` from `m` (`SEff.apply`),
then `p` has a value `y` whose address is some pointer `q`, and `m'` is `m` with the read of `q` by
`V`'s thread, not an `atomicrmw`'s, logged (`Mem.log`), of some length and `!invariant.load`
flag. -/
theorem SEff.apply_load_log {V : Valuation} {vs : List (Except Fault Val)} {m m' : Mem}
    {lbl pc : Nat} {p : SVal} (h : (SEff.load lbl pc p).apply V vs m = .ok m') :
    ∃ y q n inv, p.eval V vs = .ok y ∧ y.addr? = .ok q ∧
      m' = m.log (.access ⟨V.ctx.who, q, n, false, none, inv⟩) := by
  simp only [SEff.apply] at h
  split at h
  · obtain ⟨y, hy, h⟩ := Except.bind_eq_ok.1 h
    obtain ⟨q, hq, h⟩ := Except.bind_eq_ok.1 h
    cases h
    exact ⟨y, q, _, _, hy, hq, rfl⟩
  · cases h

/-- **A `load` effect keeps the blocks**: for every valuation, node values, memories `m` and `m'`,
label, statement and pointer operand, if the `load` effect gives `m'` from `m` (`SEff.apply`),
`m'` has `m`'s blocks: the effect only logs the access (`SEff.apply_load_log`, `Mem.log`). -/
theorem SEff.apply_load_blocks {V : Valuation} {vs : List (Except Fault Val)} {m m' : Mem}
    {lbl pc : Nat} {p : SVal} (h : (SEff.load lbl pc p).apply V vs m = .ok m') :
    m'.blocks = m.blocks := by
  obtain ⟨-, -, -, -, -, -, rfl⟩ := SEff.apply_load_log h
  rfl

/-- **Effects that are all `load`s keep the blocks**: for every valuation, node values, list of
effects each a `load` and memories `m` and `m'`, if the fold of the effects from `m` gives `m'`,
`m'` has `m`'s blocks (`SEff.apply_load_blocks` at each effect). -/
theorem SEff.foldlM_loads_blocks {V : Valuation} {vs : List (Except Fault Val)} :
    ∀ {es : List SEff}, (es.all fun e => e matches .load ..) = true → ∀ {m m' : Mem},
      es.foldlM (SEff.apply V vs) m = .ok m' → m'.blocks = m.blocks
  | [], _, _, _, h => by cases h; rfl
  | e :: es, hes, m, m', h => by
    simp only [List.all_cons, Bool.and_eq_true] at hes
    obtain ⟨he, hes⟩ := hes
    rw [List.foldlM_cons] at h
    obtain ⟨m₁, h₁, h₂⟩ := Except.bind_eq_ok.1 h
    rw [SEff.foldlM_loads_blocks hes h₂]
    cases e with
    | load lbl pc p => exact SEff.apply_load_blocks h₁
    | _ => simp at he

/-- **A block whose effects are all `load`s keeps the blocks**: for every valuation `V` and
summary `S` whose effects are all `load`s, the memory after `S` (`Valuation.after`) has `V`'s
memory's blocks: the run's memory when the run succeeds (`SEff.foldlM_loads_blocks`), `V.mem` when
it faults. With `Valuation.intoWith_mem`, the entry memory of the next block along a path. -/
theorem Valuation.after_loads_blocks {V : Valuation} {S : Summary}
    (h : (S.effs.all fun e => e matches .load ..) = true) :
    (V.after S).mem.blocks = V.mem.blocks := by
  cases hr : SEff.run V (vals V S.nodes) S.effs with
  | ok me =>
    rw [Valuation.after_mem hr]
    exact SEff.foldlM_loads_blocks h hr
  | error e =>
    show ((SEff.run V (vals V S.nodes) S.effs).toOption.getD V.mem).blocks = _
    rw [hr]
    rfl

/-- **The load of an element of a buffer whose bytes are data gives a defined value**: for every
footprint `F`, kernel `fn`, layout `l`, arguments `args` and memory `m` of `F.Pre`, buffer `e` of
`F` (read, written or both), whose extent is a count term `cnt` (the word argument `q` at
`.word q`, the literal `c` at `.const c`) times a positive element size `z` at least the stored
size of a data type `t` (`Layout.stored`, `Kernel.dataTy`; any such size, a stride past `t`'s
size included), in the generic space 0 or space 1, alignment `A` dividing the buffer's and `z`,
element `n` below `cnt`'s value (`Kernel.Extent.eval`), block `c` that `e`'s argument names
(`Kernel.argBlock`), memory `M` whose block `c` is `m`'s but for its bytes (`hM`) and whose bytes
over the buffer's extent are data (`hD`, `Mem.DataBytes`), and thread `w`: the load of `t` by `w`
through space `e.space` at the pointer `n · z` bytes into `c` with alignment `A` gives a defined
value (`Val.defined`). `F.Pre`'s fields `bufs` (a buffer of `m`, `Mem.Buffer`, owned by
every thread) and `nowrap` (its addresses fit its space, `Mem.FitsIn`) at `e` for the block's shape,
which `hM` keeps; `Mem.check_ok` for the access, `Kernel.dataTy_load` on `hD` for the bytes. `hD` is
the invariant a buffer both read and written needs at a thread's memory: its bytes over its extent
stay data after the stores into it before the load, the thread's own and the earlier threads' (each
of a defined value of a data type, `Kernel.pathStores`), which `F.Pre`'s field `data` gives at `m`
only, and for a read buffer. -/
theorem Kernel.Foot.Pre.load_data {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {cnt : Kernel.Extent}
    {t : Ty} {z : Nat} (hx : e.extent = .mul cnt (.const z)) (ht : Kernel.dataTy t = true)
    (hz : l.stored t ≤ z) (hs : 0 < z) (hsp : e.space = 0 ∨ e.space = 1) {A : Nat}
    (hA : A ∣ e.align) (hAs : A ∣ z) {n : Nat} (hn : n < cnt.eval args) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) {M : Mem}
    (hM : ∀ x, m.blocks c = some x → ∃ bs, M.blocks c = some { x with bytes := bs })
    (hD : M.DataBytes c (cnt.eval args * z)) (w : Who) :
    ∃ v, M.load l w e.space t ⟨c, ((n * z : Nat) : Int)⟩ (some A) = .ok v ∧
      v.defined = true := by
  obtain ⟨c₁, hc₁, hB, -⟩ := h.bufs e he
  obtain ⟨c₂, hc₂, -, blk, hb, hfit⟩ := h.nowrap e he
  rw [hc] at hc₁ hc₂
  cases hc₁
  cases hc₂
  rw [hx] at hB hfit
  simp only [Kernel.Extent.eval] at hB hfit
  have hB' := hB.bufferIn
  obtain ⟨blk', hb', hsp1, hl, ho, -, hsz, -, -, -⟩ := hB
  rw [hb] at hb'
  cases hb'
  obtain ⟨bs, hMc⟩ := hM blk hb
  have hin : n * z + z ≤ cnt.eval args * z := by
    have := Nat.mul_le_mul_right z hn
    rwa [Nat.succ_mul] at this
  obtain ⟨g, hg, -, hga, hgz⟩ := addr_buffer (l := l) (a := e.space) (o := n * z) hB'
    hsp ⟨blk, hb, by rw [hsp1] at hfit; exact hfit⟩ (by omega)
  have hMa : M.addr l e.space ⟨c, ((n * z : Nat) : Int)⟩ =
      m.addr l e.space ⟨c, ((n * z : Nat) : Int)⟩ := by
    simp only [Mem.addr, Mem.block, hMc, hb]
  have hck := Mem.check_ok (m := M) (l := l) (w := w) (a := e.space) (n := l.stored t)
    (al := some A) (p := ⟨c, ((n * z : Nat) : Int)⟩) (blk := { blk with bytes := bs })
    hMc hl (by show blk.owner.admits w = true; rw [ho]; rfl) (Int.natCast_nonneg _)
    (by simp only; omega) (hMa.trans hg) (hgz.imp id fun h => by omega)
    (fun k hk => by
      cases hk
      exact Nat.mod_eq_zero_of_dvd
        (Nat.dvd_add (Nat.dvd_trans hA hga) (Nat.dvd_mul_left_of_dvd hAs n)))
  obtain ⟨blk₂, v, hb₂, hdec, hdef⟩ := Kernel.dataTy_load l ht (m := M) (o := n * z) hD
    (by omega)
  rw [hMc] at hb₂
  cases hb₂
  refine ⟨v, Mem.load_of_check hck ?_, hdef⟩
  simpa only [Int.toNat_natCast] using hdec

-- The 1a68e190 form, at a word argument's count.
example {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {q : Nat} {t : Ty}
    {z : Nat} (hx : e.extent = .mul (.word q) (.const z)) (ht : Kernel.dataTy t = true)
    (hz : l.stored t ≤ z) (hs : 0 < z) (hsp : e.space = 0 ∨ e.space = 1) {A : Nat}
    (hA : A ∣ e.align) (hAs : A ∣ z) {n : Nat} (hn : n < Kernel.wordArg args q) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) {M : Mem}
    (hM : ∀ x, m.blocks c = some x → ∃ bs, M.blocks c = some { x with bytes := bs })
    (hD : M.DataBytes c (Kernel.wordArg args q * z)) (w : Who) :
    ∃ v, M.load l w e.space t ⟨c, ((n * z : Nat) : Int)⟩ (some A) = .ok v ∧
      v.defined = true :=
  Kernel.Foot.Pre.load_data h he hx ht hz hs hsp hA hAs hn hc hM hD w

-- The a72daeea form, at the element size `l.size t`.
example {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {q : Nat} {t : Ty}
    (hx : e.extent = .mul (.word q) (.const (l.size t))) (ht : Kernel.dataTy t = true)
    (hs : 0 < l.size t) (hsp : e.space = 0 ∨ e.space = 1) {A : Nat} (hA : A ∣ e.align)
    (hAs : A ∣ l.size t) {n : Nat} (hn : n < Kernel.wordArg args q) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) {M : Mem}
    (hM : ∀ x, m.blocks c = some x → ∃ bs, M.blocks c = some { x with bytes := bs })
    (hD : M.DataBytes c (Kernel.wordArg args q * l.size t)) (w : Who) :
    ∃ v, M.load l w e.space t ⟨c, ((n * l.size t : Nat) : Int)⟩ (some A) = .ok v ∧
      v.defined = true :=
  Kernel.Foot.Pre.load_data h he hx ht (l.stored_le_size t) hs hsp hA hAs hn hc hM hD w

/-- **The store of an element into a written buffer succeeds**: for every footprint `F`, kernel
`fn`, layout `l`, arguments `args` and memory `m` of `F.Pre`, buffer `e` of `F` that is written,
whose extent is a count term `cnt` (the word argument `q` at `.word q`, the literal `c` at
`.const c`) times a positive element size `z` at least the stored size of `t` (`Layout.stored`;
any such size, a stride past `t`'s size included), in the generic space 0 or space 1, alignment
`A` dividing the buffer's and `z`, element `n` below `cnt`'s value (`Kernel.Extent.eval`), block
`c` that `e`'s argument names (`Kernel.argBlock`), memory `M` whose block `c` is `m`'s but for
its bytes, thread `who` and value `v` the layout encodes at `t`: the store of `v` by `who` through
space `e.space` at the pointer `n · z` bytes into `c` with alignment `A` succeeds. `F.Pre`'s
fields `bufs` (a writable buffer of `m`, `Mem.Buffer`) and `nowrap` at `e` for the block's shape,
liveness, owner and writability, which `hM` keeps; then `Mem.check_ok` for the access and
`Mem.write_of_check`. `M` is any memory with `m`'s block `c` up to its bytes: a memory
after loads only, and one after other stores into `c`. -/
theorem Kernel.Foot.Pre.store_at {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    (hw : e.writes = true) {cnt : Kernel.Extent} {t : Ty} {z : Nat}
    (hx : e.extent = .mul cnt (.const z)) (hz : l.stored t ≤ z) (hs : 0 < z)
    (hsp : e.space = 0 ∨ e.space = 1) {A : Nat} (hA : A ∣ e.align) (hAs : A ∣ z)
    {n : Nat} (hn : n < cnt.eval args) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) {M : Mem}
    (hM : ∀ x, m.blocks c = some x → ∃ bs, M.blocks c = some { x with bytes := bs })
    (who : Who) {v : Val} (hv : (l.encode t v).isSome = true) :
    ∃ M', M.store l who e.space t v ⟨c, ((n * z : Nat) : Int)⟩ (some A) = .ok M' := by
  obtain ⟨c₁, hc₁, hB, -⟩ := h.bufs e he
  obtain ⟨c₂, hc₂, -, blk, hb, hfit⟩ := h.nowrap e he
  rw [hc] at hc₁ hc₂
  cases hc₁
  cases hc₂
  rw [hx] at hB hfit
  rw [hw] at hB
  simp only [Kernel.Extent.eval] at hB hfit
  have hB' := hB.bufferIn
  obtain ⟨blk', hb', hsp1, hl, ho, hro, hsz, -⟩ := hB
  rw [hb] at hb'
  cases hb'
  obtain ⟨bs, hMc⟩ := hM blk hb
  have hin : n * z + z ≤ cnt.eval args * z := by
    have := Nat.mul_le_mul_right z hn
    rwa [Nat.succ_mul] at this
  obtain ⟨g, hg, -, hga, hgz⟩ := addr_buffer (l := l) (a := e.space) (o := n * z) hB'
    hsp ⟨blk, hb, by rw [hsp1] at hfit; exact hfit⟩ (by omega)
  have hMa : M.addr l e.space ⟨c, ((n * z : Nat) : Int)⟩ =
      m.addr l e.space ⟨c, ((n * z : Nat) : Int)⟩ := by
    simp only [Mem.addr, Mem.block, hMc, hb]
  obtain ⟨vb, hvb⟩ := Option.isSome_iff_exists.1 hv
  have hlen := Layout.encode_length l t v vb hvb
  have hck := Mem.check_ok (m := M) (l := l) (w := who) (a := e.space) (n := vb.length)
    (al := some A) (p := ⟨c, ((n * z : Nat) : Int)⟩) (blk := { blk with bytes := bs })
    hMc hl (by show blk.owner.admits who = true; rw [ho]; rfl) (Int.natCast_nonneg _)
    (by simp only; omega) (hMa.trans hg) (hgz.imp id fun h => by omega)
    (fun k hk => by
      cases hk
      exact Nat.mod_eq_zero_of_dvd
        (Nat.dvd_add (Nat.dvd_trans hA hga) (Nat.dvd_mul_left_of_dvd hAs n)))
  have hwr := Mem.write_of_check hck (by show blk.readOnly = false; rw [hro]; rfl)
  exact ⟨_, by simp only [Mem.store, hvb, hwr]; rfl⟩

-- The 1a68e190 form, at a word argument's count.
example {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    (hw : e.writes = true) {q : Nat} {t : Ty} {z : Nat}
    (hx : e.extent = .mul (.word q) (.const z)) (hz : l.stored t ≤ z) (hs : 0 < z)
    (hsp : e.space = 0 ∨ e.space = 1) {A : Nat} (hA : A ∣ e.align) (hAs : A ∣ z)
    {n : Nat} (hn : n < Kernel.wordArg args q) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) {M : Mem}
    (hM : ∀ x, m.blocks c = some x → ∃ bs, M.blocks c = some { x with bytes := bs })
    (who : Who) {v : Val} (hv : (l.encode t v).isSome = true) :
    ∃ M', M.store l who e.space t v ⟨c, ((n * z : Nat) : Int)⟩ (some A) = .ok M' :=
  Kernel.Foot.Pre.store_at h he hw hx hz hs hsp hA hAs hn hc hM who hv

-- The 6e041630 form, at the element size `l.size t`.
example {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    (hw : e.writes = true) {q : Nat} {t : Ty}
    (hx : e.extent = .mul (.word q) (.const (l.size t))) (hs : 0 < l.size t)
    (hsp : e.space = 0 ∨ e.space = 1) {A : Nat} (hA : A ∣ e.align) (hAs : A ∣ l.size t)
    {n : Nat} (hn : n < Kernel.wordArg args q) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) {M : Mem}
    (hM : ∀ x, m.blocks c = some x → ∃ bs, M.blocks c = some { x with bytes := bs })
    (who : Who) {v : Val} (hv : (l.encode t v).isSome = true) :
    ∃ M', M.store l who e.space t v ⟨c, ((n * l.size t : Nat) : Int)⟩ (some A) = .ok M' :=
  Kernel.Foot.Pre.store_at h he hw hx (l.stored_le_size t) hs hsp hA hAs hn hc hM who hv

-- The 8c7a9212 form, on a memory whose block `c` is `m`'s itself.
example {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    (hw : e.writes = true) {q : Nat} {t : Ty}
    (hx : e.extent = .mul (.word q) (.const (l.size t))) (hs : 0 < l.size t)
    (hsp : e.space = 0 ∨ e.space = 1) {A : Nat} (hA : A ∣ e.align) (hAs : A ∣ l.size t)
    {n : Nat} (hn : n < Kernel.wordArg args q) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) {M : Mem} (hM : M.blocks c = m.blocks c)
    (who : Who) {v : Val} (hv : (l.encode t v).isSome = true) :
    ∃ M', M.store l who e.space t v ⟨c, ((n * l.size t : Nat) : Int)⟩ (some A) = .ok M' :=
  Kernel.Foot.Pre.store_at h he hw hx (l.stored_le_size t) hs hsp hA hAs hn hc
    (fun _ hx => ⟨_, hM.trans hx⟩) who hv

/-- **A defined scalar load is a word of the scalar's width**: for every layout `l`, memory,
thread, address space, type `t` that `l` decodes as a scalar of `k` bits (`ht`: an integer type
`.int k`, or a float type of width `k`), pointer and alignment, a load of `t` that gives a defined
value `v` (`Val.defined`) gives the word `.bits k b` for some `b`: the load decodes a scalar
(`Mem.load_inv`, `Layout.scalarOf_scalar`), a word, `poison` or `undef`, and the last two are not
defined. -/
theorem Kernel.load_scalar_bits {l : Layout} {m : Mem} {w : Who} {a : Nat} {t : Ty} {k : Nat}
    (ht : ∀ bs, l.decode t bs = Layout.scalarOf k bs) {p : Ptr} {al : Option Nat} {v : Val}
    (h : m.load l w a t p al = .ok v) (hd : v.defined = true) : ∃ b, v = .bits k b := by
  obtain ⟨blk, -, hdec⟩ := Mem.load_inv h
  rw [ht] at hdec
  rcases Layout.scalarOf_scalar hdec with ⟨b, rfl⟩ | rfl | rfl
  · exact ⟨b, rfl⟩
  · cases hd
  · cases hd

/-- **A defined float load is a word of the float's width**: for every layout, memory, thread,
address space, float type `ft`, pointer and alignment, a load of `ft` that gives a defined value
`v` (`Val.defined`) gives the word `.bits ft.fmt.bitWidth b` for some `b`
(`Kernel.load_scalar_bits`: `ft` decodes as a scalar of its width). -/
theorem Kernel.load_fp_bits {l : Layout} {m : Mem} {w : Who} {a : Nat} {ft : FloatTy} {p : Ptr}
    {al : Option Nat} {v : Val} (h : m.load l w a (.fp ft) p al = .ok v)
    (hd : v.defined = true) : ∃ b, v = .bits ft.fmt.bitWidth b :=
  Kernel.load_scalar_bits (fun _ => rfl) h hd

/-- **A float operation on two words gives a word**: for every float type `t`, operation `op`
other than `frem`, fast-math flags `fm` with none of `nnan`, `ninf`, `nsz`, `arcp`, `reassoc` and
`afn` (so at most `contract`, the flags `Kernel.floatV` accepts), words `a` and `b` of `t`'s
width, operand products and oracle value, `floatBin` gives a word of `t`'s width: the flags'
check passes (`FastMath.check`), no result is `poison` (`FastMath.poisons`), and the operation's
model value encodes to bits (`Val.ofFloat`). It is `Kernel.floatV`'s case of a float operation,
one step of its value lemma `Kernel.floatV_val` (MojoProof/Kernels/FootHold.lean). -/
theorem Kernel.floatBin_bits {t : FloatTy} {op : FBinOp} {fm : FastMath} (hop : op ≠ .frem)
    (hfm : (fm.nnan || fm.ninf || fm.nsz || fm.arcp || fm.reassoc || fm.afn) = false)
    (a b : BitVec t.fmt.bitWidth) (px py : Option (Val × Val)) (n : Nat) :
    ∃ r, floatBin t op fm (.bits _ a) (.bits _ b) px py n = .ok (.bits t.fmt.bitWidth r) := by
  simp only [Bool.or_eq_false_iff] at hfm
  obtain ⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩ := hfm
  have hc : fm.check = .ok () := by
    simp [FastMath.check, h3, h4, h5, h6, pure, Except.pure]
  have hp : ∀ r : List (FloatLib.Floats.Formats.BinaryInterchange.Model t.fmt),
      fm.poisons r = false := by
    intro r
    simp [FastMath.poisons, h1, h2]
  cases op with
  | frem => exact absurd rfl hop
  | _ => exact ⟨_, by simp [floatBin, hc, Val.float?, withFlags, hp, fbin, Val.ofFloat, bind,
      Except.bind, pure, Except.pure]; rfl⟩

/-- **A float operation node on two words is a word**: for every valuation, node values,
operation `op` other than `frem`, flags `fm` with none of `nnan`, `ninf`, `nsz`, `arcp`, `reassoc`
and `afn`, float type `ft`, number `n` and operands `a` and `b` whose values are words `x` and `y`
of `ft`'s width, the node `SNode.fbin op fm ft n a b` evaluates to a word of `ft`'s width
(`Kernel.floatBin_bits` at lane 0, `lanes2` on scalars). -/
theorem SNode.eval_fbin_bits {V : Valuation} {vs : List (Except Fault Val)} {op : FBinOp}
    {fm : FastMath} {ft : FloatTy} {n : Nat} {a b : SVal} (hop : op ≠ .frem)
    (hfm : (fm.nnan || fm.ninf || fm.nsz || fm.arcp || fm.reassoc || fm.afn) = false)
    {x y : BitVec ft.fmt.bitWidth} (ha : a.eval V vs = .ok (.bits _ x))
    (hb : b.eval V vs = .ok (.bits _ y)) :
    ∃ r, (SNode.fbin op fm ft n a b).eval V vs = .ok (.bits ft.fmt.bitWidth r) := by
  obtain ⟨r, hr⟩ := Kernel.floatBin_bits hop hfm x y (laneOf (a.prods V) 0)
    (laneOf (b.prods V) 0) (V.ctx.oracle (Nat.pair (V.k + n) 0))
  exact ⟨r, by simp only [SNode.eval, ha, hb, bind, Except.bind, lanes2]; exact hr⟩

/-- **A step keeps every block its thread may not access**, for every program, kernel, launch,
arguments, memory, address choice and oracle whose `Grid.start` gives `(g, c)`, grid `g₁`
reachable from `g` (`Grid.Step`), and step of thread `n` from `g₁` to `g₂` (`Grid.advance`):
every block `x` of `g₁`'s memory whose owner excludes `n`'s context's thread (`Owner.admits`
false) is the block of `g₂`'s memory at its number, bytes included. The step changes
the memory only at the blocks thread `n` owns, at the bytes its accesses write and by a new block
(`Grid.start_reach_changes`), and each of its accesses is to a block whose owner admits its
thread (`Grid.advance_admits`). -/
theorem Grid.start_reach_advance_keeps {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g g₁ g₂ : Grid}
    {c : Nat → Ctx} {n : Nat} (h : Grid.start prog fn L args m ch oracle = .ok (g, c))
    (hr : Relation.ReflTransGen (Grid.Step L c) g g₁) (h₂ : g₁.advance c n = .ok (some g₂))
    {b : Nat} {x : Sem.Block} (hx : g₁.mem.blocks b = some x)
    (ho : x.owner.admits (c n).who = false) : g₂.mem.blocks b = some x := by
  obtain ⟨t, ht, htr⟩ := Grid.advance_pending h₂
  have hC := Grid.start_reach_changes h hr ht h₂
  obtain ⟨d, hd, hold⟩ := hC.old
  obtain ⟨x', hx', hro, hown, hl⟩ := hold b x hx
  have hdp : d = t.pending (c n) g₁.mem := by
    rw [htr] at hd
    exact (List.append_cancel_right hd).symm
  have hsh := hC.keeps.blocks b x hx
  rw [hx'] at hsh
  rcases hl with ⟨y, hy, hyo⟩ | ⟨hlive, hbytes⟩
  · rw [hx] at hy
    cases hy
    simp [hyo, Owner.admits] at ho
  · have hb : x'.bytes = x.bytes := funext fun i => by
      rcases hbytes i with e | ⟨-, a, ha, hw⟩
      · exact e
      · obtain ⟨y, hy, hya⟩ := Grid.advance_admits h₂ a (by simpa [Grid.pending, ht, hdp] using ha)
        rw [hw.2.1, hx] at hy
        cases hy
        rw [ho] at hya
        cases hya
    obtain ⟨_, _, _, _, _, _, _, _⟩ := x
    obtain ⟨_, _, _, _, _, _, _, _⟩ := x'
    simp only [Option.map_some, Option.some.injEq, Block.shape, Prod.mk.injEq] at hsh
    obtain ⟨rfl, rfl, rfl, rfl⟩ := hsh
    simp only at hro hown hlive hb
    subst hro hown hlive hb
    exact hx'

/-- **The other threads' runs keep a thread's blocks**, for every program, kernel, launch,
arguments, memory, address choice and oracle whose `Grid.start` gives `(g, c)`, thread number
`k`, grid `g₁` reachable from `g` (`Grid.Step`), and grid `g₂` reached from `g₁` by steps and
collective completions of threads other than `k` (`Grid.advance`, `Grid.fire`): every block of
`g₁`'s memory that thread `k` owns (owner `.thread k`; at `g₁ = g`, its `byval` copies,
`byvalBlock`) is the block of `g₂`'s memory at its number, bytes included. A step of thread `j`
runs in a context whose thread is `j` (`Grid.start_ctx`), which the owner `.thread k` excludes
(`Grid.start_reach_advance_keeps`), and a completion changes no block (`Grid.fire_blocks`).
Thread `k`'s own steps are not here. -/
theorem Grid.start_others_keep {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g g₁ g₂ : Grid}
    {c : Nat → Ctx} {k : Nat} (h : Grid.start prog fn L args m ch oracle = .ok (g, c))
    (hr : Relation.ReflTransGen (Grid.Step L c) g g₁)
    (hs : Relation.ReflTransGen (fun a a' => ∃ j, j ≠ k ∧
      (a.advance c j = .ok (some a') ∨ a.fire L c j = .ok (some a'))) g₁ g₂)
    {b : Nat} {x : Sem.Block} (hx : g₁.mem.blocks b = some x) (ho : x.owner = .thread k) :
    g₂.mem.blocks b = some x := by
  suffices H : Relation.ReflTransGen (Grid.Step L c) g g₂ ∧ g₂.mem.blocks b = some x from H.2
  induction hs with
  | refl => exact ⟨hr, hx⟩
  | tail _ hst ih =>
    obtain ⟨hr', ih⟩ := ih
    obtain ⟨j, hj, hst | hst⟩ := hst
    · refine ⟨hr'.tail ⟨j, .inl hst⟩, Grid.start_reach_advance_keeps h hr' hst ih ?_⟩
      rw [ho, (Grid.start_ctx h j).2.1]
      simp [Owner.admits, hj]
    · rw [(Grid.fire_blocks hst).1]
      exact ⟨hr'.tail ⟨j, .inr hst⟩, ih⟩

end MojoProof.Sym
