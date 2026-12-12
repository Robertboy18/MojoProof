import MojoProof.Kernels.FootPre
import MojoProof.Sem.Elementwise

/-!
# The kernel theorem of an elementwise kernel whose parameters are raw pointers and scalars

`Kernel.sound_map2` takes Mojo's buffers, `byval` structs that hold a pointer; Triton passes each
buffer as a `ptr addrspace(1)` parameter. For every kernel none of whose parameters is `byval`,
the one at each position `j` named `%j`:

* `Kernel.Rets`: every thread's frame, whose register `%j` is argument `j`, on a memory of
  `Elem` from one with the caller's output block, has a path that is a `Ret` to `Elem` after one
  more thread;
* `Kernel.sound_ptrs`: `Kernel.sound_mapNWith` at no structs, each parameter a scalar whose
  argument its attributes keep on the memories that keep the caller's blocks, with no loops, the
  set of all threads and one oracle: the kernel is sound for the observation of the blocks and
  `Elem.Out` under `Kernel.Rets`;
* `Kernel.sound_ptrs_foot`: the same with the caller's side of a footprint (`Kernel.Foot.Pre`)
  in place of the memory's and the attributes' premises, the output block being the block of one
  of its buffers;
* `Elem.Out.tensor_add`: after the threads of an add of floats of one format (`Elem.map2` of
  `Model.add`), the output block holds TorchLean's `x + y` when no element of it is a NaN;
* `Kernel.sound_ptrs_add`: `Kernel.sound_ptrs_foot` at those bytes, read as that tensor;
* `Kernel.sound_ptrs_add_bufs`: the same with `x` and `y` the floats the caller's memory holds in
  two blocks, the observed tensor the sum of those blocks' contents;
* `Kernel.Foot.Pre.fits`, `Elem.fits_addr`: a buffer of the caller's side in space 1 has its block's
  address plus its extent within the width of space 1's pointers (from the field `nowrap`), and
  after the threads the output block keeps such a fit;
* `Kernel.Foot.Pre.buffer`: the block a buffer's argument names is a buffer of its extent, with
  that fit when its accesses are in space 1;
* `Func.checkLaunch_reqntid`: a launch that passes the check of `"nvvm.reqntid"` has its sides;
* `Mem.Holds.int_iff_fp`: a tensor held as words is held as floats of their width.

`Kernel.sound_mapNWith` asks a codec of the structs' type even when there are none; the four
kernel theorems take it as a premise, which `Layout.Codec.ptrArg` meets at every layout whose
pointers of some address space have a byte.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **Every thread of a launch returns to `Elem` after one more thread**, for program `prog`,
kernel `fn`, launch `L`, arguments `args`, memory `m`, output block `o`, cells `cell` of `w`
bytes, bytes `bs`, paths `paths` and oracle `ω`: for every thread `k` of the launch, context of
`prog` with thread `k`'s registers, identity and oracle `ω k`, memory `m₀` that has `m`'s block
`o`, memory `m'` of `Elem` from `m₀` after `k` threads with every block of `m` but `o` unchanged,
and frame of `fn` whose register `%j` is argument `j`, some path of `paths` from the frame's entry
is a `Ret` to `Elem` from `m₀` after `k + 1` threads: block `o` is `m₀`'s with the bytes `bs i`
of each thread `i ≤ k` put at `cell i` in turn (nothing for an `i` with `bs i = none`), every
other block is `m₀`'s, and every access of the trace is owned (`Elem.Own`).
`Kernel.sound_mapNWith`'s per-thread premise at no structs and no loops. -/
def Kernel.Rets (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem) (o w : Nat)
    (cell : Nat → Nat) (bs : Nat → Option (List MemByte))
    (paths : List (List (Nat × List Cond × Summary))) (ω : Nat → Nat → Nat) : Prop :=
  ∀ k, k < volume L.grid * volume L.block → ∀ c : Ctx, c.prog = prog →
    c.env = L.env k → c.who = ⟨k, k / volume L.block⟩ → c.oracle = ω k →
    ∀ (m₀ m' : Mem) (f : Frame), f.fn = fn → (∀ j v, args[j]? = some v → f.regs j = some v) →
    (∀ q, q ≠ o → ∀ x, m.blocks q = some x → m'.blocks q = some x) →
    (∀ x, m.blocks o = some x → m₀.blocks o = some x) → Elem m₀ o w cell bs k m' →
    ∃ ps ∈ paths, Ret (Valuation.entry c 0 m' f) (Elem m₀ o w cell bs (k + 1)) ps

/-- **The kernel theorem of an elementwise kernel with no `byval` parameter.** For every program
`prog`, kernel `fn` none of whose parameters is `byval`, the one at each position `j` named `%j`,
type `T` whose values `.agg [.ptr p, z]` have a codec (`Layout.Codec`, asked by
`Kernel.sound_mapNWith` of its structs, of which there are none here), launch `L`, paths from the
entry (`coversEntry`), arguments `args`, one for each parameter, caller's memory `m` such that
each parameter's attributes keep its argument on every memory that keeps `m`'s blocks
(`withAttrs`, `Mem.KeepsBlocks`: a `nonnull` or `align` pointer reads its block's address, which
only such memories need have), whose pointer bytes are known and which has an output block `o`
owned by all threads, oracle `ω`, cells `cell` of `w` bytes apart (`Apart`) and bytes `bs`: if
the start on `args` succeeds on every address choice at `ω` and every thread returns to `Elem`
after one more thread (`Kernel.Rets`), then `fn` is sound at every address choice and `ω`
(`Kernel.Sound`) for the observation of the blocks and `Elem.Out`. It is
`Kernel.sound_mapNWith` at no structs, each parameter a scalar of its argument, no loops, the set
of all threads and the admission of `ω` alone; `Kernel.Rets`, the start on every choice and the
codec are the caller's premises. -/
theorem Kernel.sound_ptrs {prog : Program} {fn : Func} {L : Launch}
    {paths : List (List (Nat × List Cond × Summary))} (hc : coversEntry prog fn paths = true)
    (hn : ∀ j (p : Param), fn.params[j]? = some p → p.name = some j)
    (hb : ∀ p ∈ fn.params, p.byval? = none) {T : Ty} {z : Val}
    (hcod : prog.layout.Codec T fun p => .agg [.ptr p, z]) {args : List Val}
    (hlen : args.length = fn.params.length) {m : Mem}
    (hw : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ m', m.KeepsBlocks m' →
      withAttrs prog.layout m' p.ty p.attrs v = .ok v)
    (hm : m.BytesIn m.Known) {o : Nat} (hO : ∃ x, m.blocks o = some x ∧ x.owner = .all)
    {ω : Nat → Nat → Nat} (hs : ∀ ch, ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    {w : Nat} {cell : Nat → Nat} (hap : Apart cell w) {bs : Nat → Option (List MemByte)}
    (H : Kernel.Rets prog fn L args m o w cell bs paths ω)
    (hfn : prog.entry fn.name = some fn := by rfl) :
    Kernel.Sound prog fn L args m (fun _ ω' => ω' = ω) (fun m => some m.blocks)
      (Elem.Out m o cell bs (volume L.grid * volume L.block)) := by
  let sc : List (Param × Val × Val) := (fn.params.zip args).map fun pv => (pv.1, pv.2, pv.2)
  have hsl : sc.length = args.length := by simp [sc, hlen]
  have h1 : sc.map (·.1) = fn.params := by
    simp only [sc, List.map_map, Function.comp_def]
    exact List.map_fst_zip (by omega)
  have h2 : ([] : List Nat).map (fun a => Val.agg [.ptr ⟨a, 0⟩, z]) ++ sc.map (·.2.1) = args := by
    simp only [sc, List.map_map, Function.comp_def, List.map_nil, List.nil_append]
    exact List.map_snd_zip (by omega)
  have hS := Kernel.sound_mapNWith (contract := false) (chains := []) (ps := []) (bl := [])
    (sc := sc) (S := fun _ => True) (adm := fun _ ω' => ω' = ω) hc rfl
    (by rw [List.nil_append, h1]) hn (by simp)
    (fun s hs => by
      obtain ⟨pv, hpv, rfl⟩ := List.mem_map.1 hs
      exact hb _ (List.of_mem_zip hpv).1)
    hcod (al' := 1) ⟨Nat.one_dvd _, Nat.one_dvd _⟩ rfl
    (fun s hs m' hm' => by
      obtain ⟨pv, hpv, rfl⟩ := List.mem_map.1 hs
      exact hw pv.1 pv.2 hpv m' hm')
    hm hO (fun ch _ e => by subst e; rw [h2]; exact hs ch) (hap.comp Subtype.val_injective)
    (fun ch _ e k hk c hcp hce hcw hco m₀ m' f hf _ hr hrest h₀ hE _ => .inl <| by
      subst e
      refine (H k hk c hcp hce hcw hco m₀ m' f hf (fun j v hv => ?_) hrest h₀ hE).imp
        fun _ ⟨hp, hR⟩ => ⟨hp, hR.mono fun _ h => ⟨h, fun _ _ _ => trivial⟩⟩
      obtain ⟨hj, rfl⟩ := List.getElem?_eq_some_iff.1 hv
      have := hr j (by omega)
      simp only [List.length_nil, Nat.zero_add] at this
      rw [this]
      simp [sc])
    hfn
  rw [h2] at hS
  exact hS

/-- **The kernel theorem of an elementwise kernel with no `byval` parameter, at the caller's side
of a footprint**: `Kernel.sound_ptrs` with `Kernel.Foot.Pre` of a footprint `F` for the memory's
and the attributes' premises (its arity, its attributes, which keep each argument on the memories
that keep `m`'s blocks, its closed memory, which has its pointer bytes known, and its buffers,
each a block owned by all threads), at the output block `o` of one of `F`'s buffers. For every
program,
kernel, codec, footprint, arguments, memory, output, launch, paths, oracle, cells and bytes as in
`Kernel.sound_ptrs`; `Kernel.Rets`, the start on every choice and the codec are the caller's
premises. -/
theorem Kernel.sound_ptrs_foot {prog : Program} {fn : Func} {L : Launch}
    {paths : List (List (Nat × List Cond × Summary))} (hc : coversEntry prog fn paths = true)
    (hn : ∀ j (p : Param), fn.params[j]? = some p → p.name = some j)
    (hb : ∀ p ∈ fn.params, p.byval? = none) {T : Ty} {z : Val}
    (hcod : prog.layout.Codec T fun p => .agg [.ptr p, z]) {F : Kernel.Foot} {args : List Val}
    {m : Mem} (hP : F.Pre fn prog.layout args m)
    {o : Nat} (ho : ∃ e ∈ F.bufs, Kernel.argBlock fn args e.param = some o)
    {ω : Nat → Nat → Nat} (hs : ∀ ch, ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    {w : Nat} {cell : Nat → Nat} (hap : Apart cell w) {bs : Nat → Option (List MemByte)}
    (H : Kernel.Rets prog fn L args m o w cell bs paths ω)
    (hfn : prog.entry fn.name = some fn := by rfl) :
    Kernel.Sound prog fn L args m (fun _ ω' => ω' = ω) (fun m => some m.blocks)
      (Elem.Out m o cell bs (volume L.grid * volume L.block)) := by
  obtain ⟨e, he, heo⟩ := ho
  obtain ⟨c, hc', ⟨blk, hblk, -, -, hown, -⟩, -⟩ := hP.bufs e he
  rw [heo] at hc'
  cases hc'
  exact Kernel.sound_ptrs hc hn hb hcod hP.arity
    (fun p v hpv => hP.attrs p v hpv (Kernel.byval_none (hb p (List.of_mem_zip hpv).1)))
    hP.closed.bytesIn ⟨blk, hblk, hown⟩ hs hap H hfn

open FloatLib.Floats.Formats FloatLib.Floats.Formats.BinaryInterchange in
/-- **The output block holds TorchLean's sum after the threads of an add**, for every layout `l`,
memory `m` whose block `o` is `blk`, cells `cell` that are `l.stored (.fp ft)` bytes apart
(`Apart`) and inside `blk` below `N`, oracle numbers `oc`, vectors `x`, `y` of `N` floats of format
`ft` no element of whose sum is a NaN, count `M ≥ N` and blocks `B` of `Elem.Out` after `M` threads
for the bytes `Elem.map2` of `Model.add` at the count `N`: `m` with the blocks `B` holds `x + y`,
TorchLean's `Add`, in block `o` at the offsets `cell i` (`Mem.tensor`; by `Elem.put_read`,
`Elem.encode_float` and `deliver_of_isNaN_eq_false`). -/
theorem Elem.Out.tensor_add {l : Layout} {m : Mem} {o : Nat} {cell : Nat → Nat} {oc : Nat → Nat}
    {ft : FloatTy} {N M : Nat} {x y : TorchLean.Tensor (Model ft.fmt) [N]}
    {B : Nat → Option Sem.Block}
    (h : Elem.Out m o cell (Elem.map2 l ft Model.add oc x y N) M B) {blk : Sem.Block}
    (hb : m.blocks o = some blk) (hap : Apart cell (l.stored (.fp ft)))
    (hsz : ∀ i, i < N → cell i + l.stored (.fp ft) ≤ blk.size) (hNM : N ≤ M)
    (hnan : ∀ i, (x i + y i).isNaN = false) :
    Mem.tensor l { m with blocks := B } o (.fp ft) (Val.ofFloat ft)
      (fun i : TorchLean.Shape.Coord [N] => cell i.1.val) = some (x + y) := by
  have hl : ∀ k b, Elem.map2 l ft Model.add oc x y N k = some b →
      b.length = l.stored (.fp ft) := fun k b hb => by
    unfold Elem.map2 at hb
    split at hb
    · exact (Elem.encode_float hb).1
    · cases hb
  refine Mem.tensor_eq (Layout.Codec.float l ft) ⟨_, h.1 blk hb, fun i => ?_⟩
  obtain ⟨⟨k, hk⟩, ⟨⟩⟩ := i
  obtain ⟨b, he, -, hd⟩ := (Layout.Codec.float l ft).round
    (deliver (Model.add (x (⟨k, hk⟩, PUnit.unit)) (y (⟨k, hk⟩, PUnit.unit))) (oc k))
  have e : Elem.map2 l ft Model.add oc x y N k = some b := by
    unfold Elem.map2
    split
    · exact he
    · rename_i h
      exact absurd ⟨hk, hk⟩ h
  refine ⟨(Elem.put_fields cell _ M blk).2.2.2.2.1 ▸ hsz k hk, ?_⟩
  rw [Elem.put_read (hap.comp Subtype.val_injective) hl blk (k := k) (by simp [e]) M,
    ite_eq_left (show k < M by omega), e, Option.getD_some, hd, TorchLean.Tensor.add_apply,
    ← deliver_of_isNaN_eq_false (hnan (⟨k, hk⟩, PUnit.unit)) (oc k)]
  rfl

open FloatLib.Floats.Formats FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorem of an add of floats with no `byval` parameter, against
TorchLean's `x + y`**: `Kernel.sound_ptrs_foot` at the bytes `Elem.map2` of `Model.add` at the
count `N`, cells `prog.layout.stored (.fp ft)` bytes apart, read through
`Elem.Out.tensor_add`. For every program, kernel, codec, footprint, arguments, memory, output
block `o`, launch, paths and oracle `ω` as in `Kernel.sound_ptrs_foot`, cells `cell` inside the
caller's block `o` below `N`, oracle numbers `oc` and vectors `x`, `y` of `N` floats of a format
`ft`, `N` at most the launch's threads, no element of `x + y` a NaN: if the start on `args`
succeeds on every address choice at `ω` and every thread returns to `Elem` after one more thread
for these bytes (`Kernel.Rets`), then `fn` is sound at every address choice and `ω`
(`Kernel.Sound`) for the observation of block `o` as a tensor at the offsets `cell i`
(`Mem.tensor`) and the relation `· = x + y`. `Kernel.Rets`, the start on every choice and the
codec are the caller's premises. -/
theorem Kernel.sound_ptrs_add {prog : Program} {fn : Func} {L : Launch}
    {paths : List (List (Nat × List Cond × Summary))} (hc : coversEntry prog fn paths = true)
    (hn : ∀ j (p : Param), fn.params[j]? = some p → p.name = some j)
    (hb : ∀ p ∈ fn.params, p.byval? = none) {T : Ty} {z : Val}
    (hcod : prog.layout.Codec T fun p => .agg [.ptr p, z]) {F : Kernel.Foot} {args : List Val}
    {m : Mem} (hP : F.Pre fn prog.layout args m)
    {o : Nat} (ho : ∃ e ∈ F.bufs, Kernel.argBlock fn args e.param = some o)
    {ω : Nat → Nat → Nat} (hs : ∀ ch, ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    {ft : FloatTy} {cell : Nat → Nat} (hap : Apart cell (prog.layout.stored (.fp ft)))
    {oc : Nat → Nat} {N : Nat} {x y : TorchLean.Tensor (Model ft.fmt) [N]}
    (hsz : ∃ blk, m.blocks o = some blk ∧
      ∀ i, i < N → cell i + prog.layout.stored (.fp ft) ≤ blk.size)
    (hN : N ≤ volume L.grid * volume L.block) (hnan : ∀ i, (x i + y i).isNaN = false)
    (H : Kernel.Rets prog fn L args m o (prog.layout.stored (.fp ft)) cell
      (Elem.map2 prog.layout ft Model.add oc x y N) paths ω)
    (hfn : prog.entry fn.name = some fn := by rfl) :
    Kernel.Sound prog fn L args m (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor prog.layout o (.fp ft) (Val.ofFloat ft)
        (fun i : TorchLean.Shape.Coord [N] => cell i.1.val)) (· = x + y) := by
  obtain ⟨blk, hblk, hsz⟩ := hsz
  have hS := (Kernel.sound_ptrs_foot hc hn hb hcod hP ho hs hap H hfn).map
    (f := fun B => Mem.tensor prog.layout { m with blocks := B } o (.fp ft)
      (Val.ofFloat ft) (fun i : TorchLean.Shape.Coord [N] => cell i.1.val))
    (R' := (· = x + y)) fun B hB => ⟨_, Elem.Out.tensor_add hB hblk hap hsz hN hnan, rfl⟩
  have e : (fun m' : Mem => (some m'.blocks).bind fun B => Mem.tensor prog.layout
      { m with blocks := B } o (.fp ft) (Val.ofFloat ft)
      (fun i : TorchLean.Shape.Coord [N] => cell i.1.val)) = fun m' => m'.tensor prog.layout o
      (.fp ft) (Val.ofFloat ft) (fun i : TorchLean.Shape.Coord [N] => cell i.1.val) :=
    funext fun m' => by simp only [Option.bind, Mem.tensor, Mem.Holds]; rfl
  rw [e] at hS
  exact hS

open FloatLib.Floats.Formats FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorem of an add of floats with no `byval` parameter, against TorchLean's
`x + y` of the input blocks' contents**: `Kernel.sound_ptrs_add` with `x` and `y` the floats the
caller's memory `m` holds in blocks `a` and `b` at the offsets `offA` and `offB` (`Mem.Holds` at
`.fp ft`, through `Val.ofFloat ft`). For every program, kernel, codec, footprint, arguments,
memory, output block `o`, launch, paths, oracle `ω`, cells, oracle numbers, count and vectors as
in `Kernel.sound_ptrs_add`, and blocks `a`, `b` of `m` that hold `x` and `y`: under
`Kernel.sound_ptrs_add`'s premises, `fn` is sound at every address choice and `ω`
(`Kernel.Sound`) for the observation of block `o` as a tensor at the offsets `cell i` and the
relation that the observed tensor is TorchLean's sum of the tensors `m` holds in blocks `a` and
`b` (`Mem.tensor`, decoded at the layout). Two input pairs with one sum meet one `Kernel.Rets`
premise; here the summands are the input blocks' contents. -/
theorem Kernel.sound_ptrs_add_bufs {prog : Program} {fn : Func} {L : Launch}
    {paths : List (List (Nat × List Cond × Summary))} (hc : coversEntry prog fn paths = true)
    (hn : ∀ j (p : Param), fn.params[j]? = some p → p.name = some j)
    (hb : ∀ p ∈ fn.params, p.byval? = none) {T : Ty} {z : Val}
    (hcod : prog.layout.Codec T fun p => .agg [.ptr p, z]) {F : Kernel.Foot} {args : List Val}
    {m : Mem} (hP : F.Pre fn prog.layout args m)
    {o : Nat} (ho : ∃ e ∈ F.bufs, Kernel.argBlock fn args e.param = some o)
    {ω : Nat → Nat → Nat} (hs : ∀ ch, ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    {ft : FloatTy} {cell : Nat → Nat} (hap : Apart cell (prog.layout.stored (.fp ft)))
    {oc : Nat → Nat} {N : Nat} {x y : TorchLean.Tensor (Model ft.fmt) [N]}
    {a b : Nat} {offA offB : TorchLean.Shape.Coord [N] → Nat}
    (hx : m.Holds prog.layout a (.fp ft) (Val.ofFloat ft) offA x)
    (hy : m.Holds prog.layout b (.fp ft) (Val.ofFloat ft) offB y)
    (hsz : ∃ blk, m.blocks o = some blk ∧
      ∀ i, i < N → cell i + prog.layout.stored (.fp ft) ≤ blk.size)
    (hN : N ≤ volume L.grid * volume L.block) (hnan : ∀ i, (x i + y i).isNaN = false)
    (H : Kernel.Rets prog fn L args m o (prog.layout.stored (.fp ft)) cell
      (Elem.map2 prog.layout ft Model.add oc x y N) paths ω)
    (hfn : prog.entry fn.name = some fn := by rfl) :
    Kernel.Sound prog fn L args m (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor prog.layout o (.fp ft) (Val.ofFloat ft)
        (fun i : TorchLean.Shape.Coord [N] => cell i.1.val))
      (fun t => ∃ u v, m.tensor prog.layout a (.fp ft) (Val.ofFloat ft) offA = some u ∧
        m.tensor prog.layout b (.fp ft) (Val.ofFloat ft) offB = some v ∧ t = u + v) := by
  have hS := (Kernel.sound_ptrs_add hc hn hb hcod hP ho hs hap hsz hN hnan H hfn).map
    (f := some) (R' := fun t => ∃ u v, m.tensor prog.layout a (.fp ft) (Val.ofFloat ft) offA =
      some u ∧ m.tensor prog.layout b (.fp ft) (Val.ofFloat ft) offB = some v ∧ t = u + v)
    fun t ht => ⟨t, rfl, x, y, Mem.tensor_eq (Layout.Codec.float prog.layout ft) hx,
      Mem.tensor_eq (Layout.Codec.float prog.layout ft) hy, ht⟩
  simpa only [Option.bind_fun_some] using hS

/-- **A buffer of the caller's side fits in space 1 at its block's own address**: for every
footprint `F`, kernel, layout `l`, arguments, memory `m` of its caller's side
(`Kernel.Foot.Pre`) and buffer `e` of `F` whose accesses are in space 1, the block `c` its
argument names has its address plus the buffer's extent at most `2 ^` the width of space 1's
pointers: `Kernel.Foot.Pre.nowrap`'s `Mem.FitsIn` at the block's own space (a buffer's block is in
space 1, `Mem.Buffer`), the fit the `getelementptr` of a raw `ptr addrspace(1)` parameter asks. -/
theorem Kernel.Foot.Pre.fits {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (hP : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    (hs : e.space = 1) : ∃ c, Kernel.argBlock fn args e.param = some c ∧
      ∃ blk, m.blocks c = some blk ∧ blk.addr + e.extent.eval args ≤ 2 ^ (l.ptr 1).1 := by
  obtain ⟨c, hc, -, blk, hb, hf⟩ := hP.nowrap e he
  obtain ⟨c', hc', ⟨blk', hb', h1, -⟩, -⟩ := hP.bufs e he
  rw [hc, Option.some.injEq] at hc'
  subst hc'
  rw [hb, Option.some.injEq] at hb'
  subst hb'
  simp only [hs, h1, ↓reduceIte] at hf
  exact ⟨_, hc, _, hb, hf⟩

/-- **A buffer of the caller's side at its argument's block**: for every footprint `F`, kernel,
layout `l`, arguments, memory `m` of its caller's side (`Kernel.Foot.Pre`), buffer `e` of `F` and
block `c` that `e`'s argument names, `c` is a buffer of `m` of `e`'s extent at the arguments, its
alignment and its writability (`Mem.Buffer`, the field `bufs`), and if `e`'s accesses are in
space 1, `c`'s address plus that extent is at most `2 ^` the width of space 1's pointers
(`Kernel.Foot.Pre.fits`). -/
theorem Kernel.Foot.Pre.buffer {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (hP : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) :
    m.Buffer c (e.extent.eval args) e.align e.writes ∧ (e.space = 1 → ∃ blk,
      m.blocks c = some blk ∧ blk.addr + e.extent.eval args ≤ 2 ^ (l.ptr 1).1) := by
  obtain ⟨c', hc', hB, -⟩ := hP.bufs e he
  rw [hc, Option.some.injEq] at hc'
  subst hc'
  refine ⟨hB, fun hs => ?_⟩
  obtain ⟨c'', hc'', hf⟩ := Kernel.Foot.Pre.fits hP he hs
  rw [hc, Option.some.injEq] at hc''
  subst hc''
  exact hf

/-- **A launch that passes the check of `"nvvm.reqntid"` has its block's sides**: for every
module `md`, kernel `fn`, block sides `block` and number `n` of arguments, if `fn` has no
`!nvvm.annotations` entry, no `"nvvm.maxntid"` and `"nvvm.reqntid"` `v`, `v` reads as extents
`(x, y, z)` (`ntidDims`) and `Func.checkLaunch` passes, then the block's sides are `x`, `y` and
`z`. -/
theorem _root_.MojoProof.LLVM.Func.checkLaunch_reqntid {md : Module} {fn : Func}
    {block : Dim → Nat} {n x y z : Nat} {v : String} (ha : fn.annots md = .ok [])
    (hm : fn.strAttr md "nvvm.maxntid" = none) (hv : fn.strAttr md "nvvm.reqntid" = some v)
    (hd : ntidDims v = some (x, y, z)) (h : fn.checkLaunch md block n = .ok ()) :
    block .x = x ∧ block .y = y ∧ block .z = z := by
  simp [Func.checkLaunch, Func.ntidLimit, annotDims, ha, hv, hm, hd, bind, Except.bind, pure,
    Except.pure] at h
  split_ifs at h with h1 h2
  exact h2

/-- **A fit of the output block's own address holds after the threads** (`Elem.fits` is the one
of its generic address): for all memories `m`, `m₀` and `m'`, output block `o`, cells, bytes,
thread `k` and bound `B`, if `m₀` has `m`'s block `o` and `m'` is of `Elem` from `m₀` after `k`
threads, then `m'`'s block `o` has the address of `m`'s (`Elem.put_fields`), so a fit
`blk.addr + n ≤ B` of `m`'s block `o` holds of `m'`'s. -/
theorem Elem.fits_addr {m m₀ m' : Mem} {o w : Nat} {cell : Nat → Nat}
    {bs : Nat → Option (List MemByte)} {k : Nat} (h : Elem m₀ o w cell bs k m')
    (h₀ : ∀ x, m.blocks o = some x → m₀.blocks o = some x) {n B : Nat}
    (hf : ∃ blk, m.blocks o = some blk ∧ blk.addr + n ≤ B) :
    ∃ blk, m'.blocks o = some blk ∧ blk.addr + n ≤ B := by
  obtain ⟨blk, hb, hle⟩ := hf
  refine ⟨_, by rw [h.cells, h₀ blk hb]; rfl, ?_⟩
  show (Elem.put cell bs k blk).addr + n ≤ B
  rw [(Elem.put_fields cell bs k blk).2.2.2.2.2.1]
  exact hle

-- `Kernel.sound_ptrs` at 4d1a696b, its `Kernel.Rets` premise unfolded as it was then (a `Ret` from
-- every memory `m₀`, also one without `m`'s block `o`), from the theorem.
example {prog : Program} {fn : Func} {L : Launch}
    {paths : List (List (Nat × List Cond × Summary))} (hc : coversEntry prog fn paths = true)
    (hn : ∀ j (p : Param), fn.params[j]? = some p → p.name = some j)
    (hb : ∀ p ∈ fn.params, p.byval? = none) {T : Ty} {z : Val}
    (hcod : prog.layout.Codec T fun p => .agg [.ptr p, z]) {args : List Val}
    (hlen : args.length = fn.params.length)
    (hw : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ m',
      withAttrs prog.layout m' p.ty p.attrs v = .ok v)
    {m : Mem} (hm : m.BytesIn m.Known) {o : Nat} (hO : ∃ x, m.blocks o = some x ∧ x.owner = .all)
    {ω : Nat → Nat → Nat} (hs : ∀ ch, ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    {w : Nat} {cell : Nat → Nat} (hap : Apart cell w) {bs : Nat → Option (List MemByte)}
    (H : ∀ k, k < volume L.grid * volume L.block → ∀ c : Ctx, c.prog = prog →
      c.env = L.env k → c.who = ⟨k, k / volume L.block⟩ → c.oracle = ω k →
      ∀ (m₀ m' : Mem) (f : Frame), f.fn = fn → (∀ j v, args[j]? = some v → f.regs j = some v) →
      (∀ q, q ≠ o → ∀ x, m.blocks q = some x → m'.blocks q = some x) →
      Elem m₀ o w cell bs k m' →
      ∃ ps ∈ paths, Ret (Valuation.entry c 0 m' f) (Elem m₀ o w cell bs (k + 1)) ps)
    (hfn : prog.entry fn.name = some fn := by rfl) :
    Kernel.Sound prog fn L args m (fun _ ω' => ω' = ω) (fun m => some m.blocks)
      (Elem.Out m o cell bs (volume L.grid * volume L.block)) :=
  Kernel.sound_ptrs hc hn hb hcod hlen (fun p v h m' _ => hw p v h m') hm hO hs hap
    (fun k hk c hcp hce hcw hco m₀ m' f hf hr hrest _ hE =>
      H k hk c hcp hce hcw hco m₀ m' f hf hr hrest hE) hfn

-- `Kernel.sound_ptrs_foot` at 4d1a696b, its `Kernel.Rets` premise unfolded as it was then, from
-- the theorem.
example {prog : Program} {fn : Func} {L : Launch}
    {paths : List (List (Nat × List Cond × Summary))} (hc : coversEntry prog fn paths = true)
    (hn : ∀ j (p : Param), fn.params[j]? = some p → p.name = some j)
    (hb : ∀ p ∈ fn.params, p.byval? = none) {T : Ty} {z : Val}
    (hcod : prog.layout.Codec T fun p => .agg [.ptr p, z]) {F : Kernel.Foot} {args : List Val}
    {m : Mem} (hP : F.Pre fn prog.layout args m)
    (_hw : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ m',
      withAttrs prog.layout m' p.ty p.attrs v = .ok v)
    {o : Nat} (ho : ∃ e ∈ F.bufs, Kernel.argBlock fn args e.param = some o)
    {ω : Nat → Nat → Nat} (hs : ∀ ch, ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    {w : Nat} {cell : Nat → Nat} (hap : Apart cell w) {bs : Nat → Option (List MemByte)}
    (H : ∀ k, k < volume L.grid * volume L.block → ∀ c : Ctx, c.prog = prog →
      c.env = L.env k → c.who = ⟨k, k / volume L.block⟩ → c.oracle = ω k →
      ∀ (m₀ m' : Mem) (f : Frame), f.fn = fn → (∀ j v, args[j]? = some v → f.regs j = some v) →
      (∀ q, q ≠ o → ∀ x, m.blocks q = some x → m'.blocks q = some x) →
      Elem m₀ o w cell bs k m' →
      ∃ ps ∈ paths, Ret (Valuation.entry c 0 m' f) (Elem m₀ o w cell bs (k + 1)) ps)
    (hfn : prog.entry fn.name = some fn := by rfl) :
    Kernel.Sound prog fn L args m (fun _ ω' => ω' = ω) (fun m => some m.blocks)
      (Elem.Out m o cell bs (volume L.grid * volume L.block)) :=
  Kernel.sound_ptrs_foot hc hn hb hcod hP ho hs hap
    (fun k hk c hcp hce hcw hco m₀ m' f hf hr hrest _ hE =>
      H k hk c hcp hce hcw hco m₀ m' f hf hr hrest hE) hfn


-- `Kernel.sound_ptrs` at b550c1c4 (the attributes asked on every memory), from the theorem.
example {prog : Program} {fn : Func} {L : Launch}
    {paths : List (List (Nat × List Cond × Summary))} (hc : coversEntry prog fn paths = true)
    (hn : ∀ j (p : Param), fn.params[j]? = some p → p.name = some j)
    (hb : ∀ p ∈ fn.params, p.byval? = none) {T : Ty} {z : Val}
    (hcod : prog.layout.Codec T fun p => .agg [.ptr p, z]) {args : List Val}
    (hlen : args.length = fn.params.length)
    (hw : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ m',
      withAttrs prog.layout m' p.ty p.attrs v = .ok v)
    {m : Mem} (hm : m.BytesIn m.Known) {o : Nat} (hO : ∃ x, m.blocks o = some x ∧ x.owner = .all)
    {ω : Nat → Nat → Nat} (hs : ∀ ch, ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    {w : Nat} {cell : Nat → Nat} (hap : Apart cell w) {bs : Nat → Option (List MemByte)}
    (H : Kernel.Rets prog fn L args m o w cell bs paths ω)
    (hfn : prog.entry fn.name = some fn := by rfl) :
    Kernel.Sound prog fn L args m (fun _ ω' => ω' = ω) (fun m => some m.blocks)
      (Elem.Out m o cell bs (volume L.grid * volume L.block)) :=
  Kernel.sound_ptrs hc hn hb hcod hlen (fun p v h m' _ => hw p v h m') hm hO hs hap H hfn

-- `Kernel.sound_ptrs_foot` at b550c1c4 (with a premise on the attributes at every memory, which
-- `Kernel.Foot.Pre` now gives at the memories the start reads them on), from the theorem.
example {prog : Program} {fn : Func} {L : Launch}
    {paths : List (List (Nat × List Cond × Summary))} (hc : coversEntry prog fn paths = true)
    (hn : ∀ j (p : Param), fn.params[j]? = some p → p.name = some j)
    (hb : ∀ p ∈ fn.params, p.byval? = none) {T : Ty} {z : Val}
    (hcod : prog.layout.Codec T fun p => .agg [.ptr p, z]) {F : Kernel.Foot} {args : List Val}
    {m : Mem} (hP : F.Pre fn prog.layout args m)
    (_hw : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ m',
      withAttrs prog.layout m' p.ty p.attrs v = .ok v)
    {o : Nat} (ho : ∃ e ∈ F.bufs, Kernel.argBlock fn args e.param = some o)
    {ω : Nat → Nat → Nat} (hs : ∀ ch, ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    {w : Nat} {cell : Nat → Nat} (hap : Apart cell w) {bs : Nat → Option (List MemByte)}
    (H : Kernel.Rets prog fn L args m o w cell bs paths ω)
    (hfn : prog.entry fn.name = some fn := by rfl) :
    Kernel.Sound prog fn L args m (fun _ ω' => ω' = ω) (fun m => some m.blocks)
      (Elem.Out m o cell bs (volume L.grid * volume L.block)) :=
  Kernel.sound_ptrs_foot hc hn hb hcod hP ho hs hap H hfn

open FloatLib.Floats.Formats FloatLib.Floats.Formats.BinaryInterchange in
-- `Kernel.sound_ptrs_add` at b550c1c4 (with that premise too), from the theorem.
example {prog : Program} {fn : Func} {L : Launch}
    {paths : List (List (Nat × List Cond × Summary))} (hc : coversEntry prog fn paths = true)
    (hn : ∀ j (p : Param), fn.params[j]? = some p → p.name = some j)
    (hb : ∀ p ∈ fn.params, p.byval? = none) {T : Ty} {z : Val}
    (hcod : prog.layout.Codec T fun p => .agg [.ptr p, z]) {F : Kernel.Foot} {args : List Val}
    {m : Mem} (hP : F.Pre fn prog.layout args m)
    (_hw : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ m',
      withAttrs prog.layout m' p.ty p.attrs v = .ok v)
    {o : Nat} (ho : ∃ e ∈ F.bufs, Kernel.argBlock fn args e.param = some o)
    {ω : Nat → Nat → Nat} (hs : ∀ ch, ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    {ft : FloatTy} {cell : Nat → Nat} (hap : Apart cell (prog.layout.stored (.fp ft)))
    {oc : Nat → Nat} {N : Nat} {x y : TorchLean.Tensor (Model ft.fmt) [N]}
    (hsz : ∃ blk, m.blocks o = some blk ∧
      ∀ i, i < N → cell i + prog.layout.stored (.fp ft) ≤ blk.size)
    (hN : N ≤ volume L.grid * volume L.block) (hnan : ∀ i, (x i + y i).isNaN = false)
    (H : Kernel.Rets prog fn L args m o (prog.layout.stored (.fp ft)) cell
      (Elem.map2 prog.layout ft Model.add oc x y N) paths ω)
    (hfn : prog.entry fn.name = some fn := by rfl) :
    Kernel.Sound prog fn L args m (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor prog.layout o (.fp ft) (Val.ofFloat ft)
        (fun i : TorchLean.Shape.Coord [N] => cell i.1.val)) (· = x + y) :=
  Kernel.sound_ptrs_add hc hn hb hcod hP ho hs hap hsz hN hnan H hfn

/-- **A tensor of words is the tensor of floats of their width**: for every layout `l` at which a
word of `ft`'s width (`.int ft.fmt.bitWidth`) and a float of format `ft` (`.fp ft`) have one size,
memory `m`, block `b`, encoding `enc`, base and tensor `x`, `m` holds `x` in block `b` at the
row-major offsets of words iff it holds it at those of floats (`Mem.Holds`): the two offsets
agree, and at one offset the two statements are one. A premise on words (the vector add loads
`i32`) is met from one on floats. -/
theorem Mem.Holds.int_iff_fp {l : Layout} {m : Mem} {b : Nat} {ft : FloatTy} {α : Type}
    {enc : α → Val} {s : TorchLean.Shape} {base : Nat} {x : TorchLean.Tensor α s}
    (hsz : l.size (.int ft.fmt.bitWidth) = l.size (.fp ft)) :
    m.Holds l b (.int ft.fmt.bitWidth) enc (rowMajor l (.int ft.fmt.bitWidth) base) x ↔
      m.Holds l b (.fp ft) enc (rowMajor l (.fp ft) base) x := by
  have h : rowMajor (s := s) l (.int ft.fmt.bitWidth) base = rowMajor l (.fp ft) base :=
    funext fun i => by simp only [rowMajor, hsz]
  rw [h]
  exact Iff.rfl

end MojoProof.Sym
