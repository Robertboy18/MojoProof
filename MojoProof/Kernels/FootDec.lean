import MojoProof.Kernels.FootGuard

/-!
# The caller's side of a footprint, decided

`Kernel.Foot.Pre` (MojoProof/Kernels/FootPre.lean, fourteen fields) as a test,
`Kernel.Foot.pre?`, and its soundness for every footprint, kernel, layout, arguments and memory
with no block from its `next` on (`Kernel.Foot.pre?_sound`): `pre?` passing gives `Pre`. Each
field is one test with a lemma of its own:

* `closed`: the start's check `Mem.checkClosed` (reused), which with `Mem.FreeAbove` gives
  `Mem.Closed` (`Mem.closed_of_check`, the converse of `Mem.checkClosed_of_closed`). No test can
  check `FreeAbove` (a block at every number of a function), so `pre?_sound` takes it as a
  premise, as `mojo_safe … at` takes it (`hf`, `Witness.mem_free`).
* `arity`: the lengths. `byval`: each `byval(T)` attribute's argument encodes as a `T` to bytes
  that decode back to it (`Kernel.byvalRound`, `Kernel.byvalOk`). `placed`: `Func.byvalPlaced`
  (reused, the field is that test).
* `attrs`: each other parameter's attributes give its argument back **at `m` itself**, and the
  argument names only blocks of `m` (`Mem.namedIn`: a pointer to a block of `m`, a vector or an
  aggregate each of whose elements does, or a value with no pointer); then they give it back at
  every memory that keeps `m`'s blocks, which has the same blocks there, so the same shapes
  (`Mem.KeepsBlocks.sameShape`, `withAttrs_shape`) (`Kernel.attrsOk_sound`). This field's test is
  sufficient, not necessary: it refuses a pointer to a number with no block in `m`, alone or in
  a vector or aggregate, at a parameter with no `byval`, which `Pre` may accept.
* `bufs`, `data`, `nowrap`: per buffer (`Kernel.FootBuf.ok?`), its argument's block a buffer
  (`Mem.buffer?`), its extent's generic addresses not wrapping (`Mem.fits?`), data if read
  (`Mem.dataBytes?`), below the sign bit and not wrapping in its accesses' space
  (`Mem.fitsIn?`). `apart`: `List.Nodup`, decided. `scalars`: `Kernel.FootScalar.ok?`.
* `typed`: the start's argument check `Func.checkArgs` (reused, the field is that check), so
  `pre?` refuses every argument list the start's argument check refuses, and of `pre?`'s
  conjuncts only this one rejects what that check rejects. `pre?` refuses more: buffers that
  alias pass `Func.checkArgs` and fail `apart`.
* `ints`: each product factor's argument (`Kernel.Foot.factors`) at an integer parameter with no
  `byval` a word of its width (`Kernel.intsAt`); a `poison` or `undef` argument there passes
  `Func.checkArgs` and fails it. At a footprint with no product factor it passes
  (`Kernel.intsAt_nil`). `Kernel.intsOk`, the test at every integer parameter, is kept.
* `maps`: each map's parameter names a block each of whose `i32` cells that holds a word holds
  one below the map's extent (`Kernel.mapOk`, `Block.cellsBelow`), every cell read; at no map it
  passes (`Kernel.mapsOk_nil`).
* `words`: each word's argument (`Kernel.Foot.words`) a word of its width (`Kernel.wordsAt`); at
  no word it passes (`Kernel.wordsAt_nil`).
* `below`: each bound's extent (`Kernel.Foot.below`) at most its number at the arguments
  (`Kernel.belowAt`); at no bound it passes (`Kernel.belowAt_nil`).

The other tests of `Kernel.safe_of_foot_ro`: the kernel's check (`MojoProof.Sym.isOk_unit`), the
module's globals (`Kernel.globalsOk`), and with the paths' tests one
test of the program (`Kernel.progOk`), so that `Kernel.safe_of_foot_ok` is
`Kernel.safe_of_foot_ro` with one decided premise on the program (`Kernel.safe_of_edges_ok`, its
form on the paths' edges); `Kernel.footRoute`, the test
`mojo_safe … at` evaluates to take the footprint's route (MojoProof/Kernels/SafeCmd.lean). The
memory's tests read its bytes one at a time (`allBelow`), so their cost grows with the buffers'
sizes and not with the launch. Instances: MojoProofTest/PreDec.lean, MojoProofTest/SafeRoute.lean.
-/

namespace MojoProof.Sem

open MojoProof.LLVM

/-- **The start's check and no block from `next` on give a closed memory**, for every memory `m`
and argument values `vs`: if `Mem.checkClosed m vs` succeeds (`next` positive, no block 0, every
pointer of `vs` and of the bytes of the blocks below `next` naming a number below `next`) and no
block of `m` has a number from `next` on (`Mem.FreeAbove`), then `m` is closed for `vs`
(`Mem.Closed`). The converse of `Mem.checkClosed_of_closed`. -/
theorem Mem.closed_of_check {m : Mem} {vs : List Val} (hf : m.FreeAbove)
    (h : m.checkClosed vs = .ok ()) : m.Closed vs := by
  unfold Mem.checkClosed at h
  split at h
  · cases h
  rename_i h0
  split at h
  · rename_i hn
    unfold Mem.namesBelow at hn
    rw [Bool.and_eq_true, decide_eq_true_eq, allBelow_eq_all _ m.next] at hn
    obtain ⟨hv, hb⟩ := hn
    simp only [List.all_eq_true, List.mem_range] at hb
    refine ⟨Nat.pos_of_ne_zero fun e => h0 (.inl e), ?_, hf, hv, ?_⟩
    · cases h0' : m.blocks 0 with
      | none => rfl
      | some x => exact (h0 (.inr (by simp [h0']))).elim
    · intro c b i p j hc hi hp
      have hcn : c < m.next := by
        refine Nat.lt_of_not_le fun hge => ?_
        rw [hf c hge] at hc
        cases hc
      have hc' := hb c hcn
      rw [hc] at hc'
      dsimp only at hc'
      rw [allBelow_eq_all, List.all_eq_true] at hc'
      have hi' := hc' i (List.mem_range.2 hi)
      simp only [hp, decide_eq_true_eq] at hi'
      exact hi'
  · cases h

/-- `Kernel.Foot.Pre`'s field `byval` at one attribute, as a test: an attribute `byval(T)` passes
when argument `v` encodes as a `T` (`Layout.encode`) to bytes that decode back to `v`
(`Layout.decode`); every other attribute passes. -/
def Kernel.byvalRound (l : Layout) (v : Val) : Attr → Bool
  | .ty n t => !(n == "byval") || match l.encode t v with
    | some bs => decide (l.decode t bs = some v)
    | none => false
  | _ => true

/-- `Kernel.Foot.Pre`'s field `byval` as a test, for every layout, kernel and arguments: every
attribute of every parameter paired with an argument passes `Kernel.byvalRound`. -/
def Kernel.byvalOk (l : Layout) (fn : Func) (args : List Val) : Bool :=
  (fn.params.zip args).all fun pv => pv.1.attrs.all (Kernel.byvalRound l pv.2)

/-- **`Kernel.byvalOk` gives the field `byval`**, for every layout, kernel and arguments: the
argument of every `byval(T)` parameter encodes as a `T` to bytes that decode back to it. -/
theorem Kernel.byvalOk_sound {l : Layout} {fn : Func} {args : List Val}
    (h : Kernel.byvalOk l fn args = true) : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t,
      Attr.ty "byval" t ∈ p.attrs → ∃ bs, l.encode t v = some bs ∧ l.decode t bs = some v := by
  intro p v hq t ht
  have h' := List.all_eq_true.1 (List.all_eq_true.1 h _ hq) _ ht
  simp only [Kernel.byvalRound, beq_self_eq_true, Bool.not_true, Bool.false_or] at h'
  split at h'
  · exact ⟨_, ‹_›, of_decide_eq_true h'⟩
  · cases h'

mutual
  /-- Value `v` names only blocks of memory `m`, as a test: a pointer to a block of `m`, a vector
  or an aggregate each of whose elements passes (`Mem.allNamedIn`), or a value with no pointer. -/
  def Mem.namedIn (m : Mem) : Val → Bool
    | .ptr p => (m.blocks p.block).isSome
    | .vec xs | .agg xs => Mem.allNamedIn m xs
    | _ => true

  /-- Every value of `xs` passes `Mem.namedIn` at memory `m`, as a test. -/
  def Mem.allNamedIn (m : Mem) : List Val → Bool
    | [] => true
    | x :: xs => m.namedIn x && Mem.allNamedIn m xs
end

mutual
  /-- **A value that passes `Mem.namedIn` names only blocks of `m`**, for every memory and value:
  every pointer in it, in vectors and aggregates too, names a block of `m`. -/
  theorem Mem.namedIn_namesIn {m : Mem} :
      ∀ {v : Val}, m.namedIn v = true → v.NamesIn fun b => (m.blocks b).isSome = true
    | .ptr _, h => h
    | .vec xs, h => Mem.allNamedIn_namesIn (xs := xs) h
    | .agg xs, h => Mem.allNamedIn_namesIn (xs := xs) h
    | .bits .., _ | .poison, _ | .undef, _ => trivial

  /-- **Values that pass `Mem.allNamedIn` name only blocks of `m`**, for every memory and list of
  values. -/
  theorem Mem.allNamedIn_namesIn {m : Mem} :
      ∀ {xs : List Val}, Mem.allNamedIn m xs = true →
        Val.AllNamesIn (fun b => (m.blocks b).isSome = true) xs
    | [], _ => trivial
    | x :: xs, h => by
      simp only [Mem.allNamedIn, Bool.and_eq_true] at h
      exact ⟨Mem.namedIn_namesIn h.1, Mem.allNamedIn_namesIn h.2⟩
end

/-- **A memory that keeps `m`'s blocks has their shapes**, for every two memories: at every
number with a block of `m`, `m'` has the same block (`Mem.KeepsBlocks`), so the same shape
(`Mem.SameShape`). -/
theorem Mem.KeepsBlocks.sameShape {m m' : Mem} (h : m.KeepsBlocks m') :
    m.SameShape (fun b => (m.blocks b).isSome = true) m' := fun b hb => by
  obtain ⟨x, hx⟩ := Option.isSome_iff_exists.1 hb
  rw [hx, h b x hx]

/-- `Kernel.Foot.Pre`'s field `attrs` as a sufficient test, for every layout, kernel, arguments
and memory `m`: every parameter paired with an argument has a `byval` attribute, or its argument
names only blocks of `m` (`Mem.namedIn`) and its attributes give it back at `m` (`withAttrs`). -/
def Kernel.attrsOk (l : Layout) (fn : Func) (args : List Val) (m : Mem) : Bool :=
  (fn.params.zip args).all fun pv =>
    pv.1.attrs.any (fun | .ty n _ => n == "byval" | _ => false) ||
      (m.namedIn pv.2 && match withAttrs l m pv.1.ty pv.1.attrs pv.2 with
        | .ok w => decide (w = pv.2)
        | .error _ => false)

/-- **`Kernel.attrsOk` gives the field `attrs`**, for every layout, kernel, arguments and memory
`m`: the attributes of every parameter with no `byval` attribute give its argument back on every
memory that keeps `m`'s blocks, as they give it back at `m` and read a memory only at the shapes
of the blocks the argument names (`withAttrs_shape`, `Mem.KeepsBlocks.sameShape`). -/
theorem Kernel.attrsOk_sound {l : Layout} {fn : Func} {args : List Val} {m : Mem}
    (h : Kernel.attrsOk l fn args m = true) : ∀ p v, (p, v) ∈ fn.params.zip args →
      (∀ t, Attr.ty "byval" t ∉ p.attrs) →
      ∀ m' : Mem, m.KeepsBlocks m' → withAttrs l m' p.ty p.attrs v = .ok v := by
  intro p v hq hn m' hk
  have h' := List.all_eq_true.1 h _ hq
  simp only [Bool.or_eq_true, Bool.and_eq_true] at h'
  rcases h' with ha | ⟨hv, hw⟩
  · obtain ⟨a, ha, hb⟩ := List.any_eq_true.1 ha
    split at hb
    · rename_i n t
      rw [beq_iff_eq] at hb
      subst hb
      exact absurd ha (hn t)
    · cases hb
  · rw [← withAttrs_shape hk.sameShape (Mem.namedIn_namesIn hv)]
    split at hw
    · rename_i w hw'
      rw [hw', of_decide_eq_true hw]
    · cases hw

/-- `Mem.Buffer` as a test, for every memory, block number, size, alignment and writability. -/
def Mem.buffer? (m : Mem) (c size al : Nat) (w : Bool) : Bool :=
  match m.blocks c with
  | some blk => blk.space == 1 && blk.live && blk.owner == .all && blk.readOnly == !w &&
      decide (size ≤ blk.size) && decide (al ∣ blk.addr) && decide (al ∣ blk.gaddr) && c != 0 &&
      blk.gaddr != 0
  | none => false

/-- **`Mem.buffer?` gives `Mem.Buffer`**, for every memory, block number, size, alignment and
writability. -/
theorem Mem.buffer?_sound {m : Mem} {c size al : Nat} {w : Bool}
    (h : m.buffer? c size al w = true) : m.Buffer c size al w := by
  unfold Mem.buffer? at h
  split at h
  · rename_i blk hb
    simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq, bne_iff_ne, ne_eq] at h
    obtain ⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩, h9⟩ := h
    exact ⟨blk, hb, h1, h2, h3, h4, h5, h6, h7, h8, h9⟩
  · cases h

/-- `Mem.Fits` as a test, for every layout, memory, block number and size. -/
def Mem.fits? (l : Layout) (m : Mem) (c size : Nat) : Bool :=
  match m.blocks c with
  | some blk => decide (blk.gaddr + size ≤ 2 ^ (l.ptr 0).1)
  | none => false

/-- **`Mem.fits?` gives `Mem.Fits`**, for every layout, memory, block number and size. -/
theorem Mem.fits?_sound {l : Layout} {m : Mem} {c size : Nat} (h : m.fits? l c size = true) :
    m.Fits l c size := by
  unfold Mem.fits? at h
  split at h
  · exact ⟨_, ‹_›, of_decide_eq_true h⟩
  · cases h

/-- `Mem.FitsIn` as a test, for every layout, memory, block number, space and size. -/
def Mem.fitsIn? (l : Layout) (m : Mem) (c a size : Nat) : Bool :=
  match m.blocks c with
  | some blk => decide ((if a = blk.space then blk.addr else blk.gaddr) + size ≤ 2 ^ (l.ptr a).1)
  | none => false

/-- **`Mem.fitsIn?` gives `Mem.FitsIn`**, for every layout, memory, block number, space and
size. -/
theorem Mem.fitsIn?_sound {l : Layout} {m : Mem} {c a size : Nat}
    (h : m.fitsIn? l c a size = true) : m.FitsIn l c a size := by
  unfold Mem.fitsIn? at h
  split at h
  · exact ⟨_, ‹_›, of_decide_eq_true h⟩
  · cases h

/-- `Mem.DataBytes` as a test, for every memory, block number and size: each byte below the size
read once (`allBelow`). -/
def Mem.dataBytes? (m : Mem) (c size : Nat) : Bool :=
  match m.blocks c with
  | some blk => allBelow (fun i => match blk.bytes i with
    | .byte _ => true
    | _ => false) size
  | none => false

/-- **`Mem.dataBytes?` gives `Mem.DataBytes`**, for every memory, block number and size. -/
theorem Mem.dataBytes?_sound {m : Mem} {c size : Nat} (h : m.dataBytes? c size = true) :
    m.DataBytes c size := by
  unfold Mem.dataBytes? at h
  split at h
  · rw [allBelow_eq_all, List.all_eq_true] at h
    exact ⟨_, ‹_›, fun i hi => h i (List.mem_range.2 hi)⟩
  · cases h

/-- `Kernel.Foot.Pre`'s fields `bufs`, `data` and `nowrap` at one buffer `e`, as a test, for every
kernel, layout, arguments and memory: its argument names a block (`Kernel.argBlock`) that is a
buffer of its extent at its alignment, read-only unless written (`Mem.buffer?`), whose extent's
generic addresses do not wrap (`Mem.fits?`), whose extent is data if read (`Mem.dataBytes?`), and
whose extent is below the sign bit of its space's pointers with addresses there that do not wrap
(`Mem.fitsIn?`). -/
def Kernel.FootBuf.ok? (e : Kernel.FootBuf) (fn : Func) (l : Layout) (args : List Val) (m : Mem) :
    Bool :=
  match Kernel.argBlock fn args e.param with
  | some c => m.buffer? c (e.extent.eval args) e.align e.writes &&
      m.fits? l c (e.extent.eval args) &&
      (!e.reads || m.dataBytes? c (e.extent.eval args)) &&
      decide (e.extent.eval args < 2 ^ ((l.ptr e.space).1 - 1)) &&
      m.fitsIn? l c e.space (e.extent.eval args)
  | none => false

/-- **`Kernel.FootBuf.ok?` gives the fields `bufs`, `data` and `nowrap` at its buffer**, for every
buffer, kernel, layout, arguments and memory. -/
theorem Kernel.FootBuf.ok?_sound {e : Kernel.FootBuf} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : e.ok? fn l args m = true) : ∃ c, Kernel.argBlock fn args e.param = some c ∧
      m.Buffer c (e.extent.eval args) e.align e.writes ∧ m.Fits l c (e.extent.eval args) ∧
      (e.reads = true → m.DataBytes c (e.extent.eval args)) ∧
      e.extent.eval args < 2 ^ ((l.ptr e.space).1 - 1) ∧
      m.FitsIn l c e.space (e.extent.eval args) := by
  unfold Kernel.FootBuf.ok? at h
  split at h
  · rename_i c hc
    simp only [Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true', decide_eq_true_eq] at h
    obtain ⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩ := h
    refine ⟨c, hc, Mem.buffer?_sound h1, Mem.fits?_sound h2, fun hr => ?_, h4,
      Mem.fitsIn?_sound h5⟩
    rcases h3 with h3 | h3
    · rw [hr] at h3
      cases h3
    · exact Mem.dataBytes?_sound h3
  · cases h

/-- `Kernel.Foot.Pre`'s field `scalars` at one scalar `s`, as a test, for every arguments: its
argument is a word of its width below its bound. -/
def Kernel.FootScalar.ok? (s : Kernel.FootScalar) (args : List Val) : Bool :=
  match args[s.param]? with
  | some (.bits w v) => w == s.width && decide (v.toNat < s.bound)
  | _ => false

/-- **`Kernel.FootScalar.ok?` gives the field `scalars` at its scalar**, for every scalar and
arguments. -/
theorem Kernel.FootScalar.ok?_sound {s : Kernel.FootScalar} {args : List Val}
    (h : s.ok? args = true) :
    ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound := by
  unfold Kernel.FootScalar.ok? at h
  split at h
  · rename_i w v hv
    simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at h
    obtain ⟨rfl, h⟩ := h
    exact ⟨v, hv, h⟩
  · cases h

/-- `Kernel.Foot.Pre`'s field `ints` at c0d39af3 as a test, at every integer parameter, for every
kernel `fn` and arguments: each parameter paired with an argument (`List.zip`) that is an integer
of a width `w` with no `byval` has a word of `w` bits as its argument. -/
def Kernel.intsOk (fn : Func) (args : List Val) : Bool :=
  (fn.params.zip args).all fun pv => match pv.1.ty, pv.1.byval?, pv.2 with
    | .int w, none, .bits w' _ => w' == w
    | .int _, none, _ => false
    | _, _, _ => true

/-- **`Kernel.intsOk` gives the field `ints` at c0d39af3**, at every integer parameter, for every
kernel `fn` and arguments as many as its parameters. -/
theorem Kernel.intsOk_sound {fn : Func} {args : List Val} (ha : args.length = fn.params.length)
    (h : Kernel.intsOk fn args = true) : ∀ (q : Nat) (p : Param) (w : Nat),
      fn.params[q]? = some p → p.ty = .int w → p.byval? = none →
        ∃ v : BitVec w, args[q]? = some (.bits w v) := by
  intro q p w hp ht hn
  have hq : q < args.length := ha ▸ (List.getElem?_eq_some_iff.1 hp).1
  have hmem : (p, args[q]) ∈ fn.params.zip args :=
    List.mem_of_getElem? (List.getElem?_zip_eq_some.2 ⟨hp, List.getElem?_eq_getElem hq⟩)
  have h1 := List.all_eq_true.1 h _ hmem
  simp only [ht, hn] at h1
  revert h1
  cases hv : args[q] with
  | bits w' v =>
    intro h1
    simp only [beq_iff_eq] at h1
    subst h1
    exact ⟨v, by rw [List.getElem?_eq_getElem hq, hv]⟩
  | _ => intro h1; cases h1

/-- `Kernel.Foot.Pre`'s field `ints` as a test, for every kernel `fn`, arguments and parameters
`qs`: each of `qs` that is an integer parameter of a width `w` with no `byval` has a word of `w`
bits as its argument. -/
def Kernel.intsAt (fn : Func) (args : List Val) (qs : List Nat) : Bool :=
  qs.all fun q => match fn.params[q]? with
    | some p => match p.ty, p.byval? with
      | .int w, none => match args[q]? with
        | some (.bits w' _) => w' == w
        | _ => false
      | _, _ => true
    | none => true

/-- **`Kernel.intsAt` gives the field `ints` at its parameters**, for every kernel `fn`,
arguments and parameters `qs`. -/
theorem Kernel.intsAt_sound {fn : Func} {args : List Val} {qs : List Nat}
    (h : Kernel.intsAt fn args qs = true) : ∀ q ∈ qs, ∀ (p : Param) (w : Nat),
      fn.params[q]? = some p → p.ty = .int w → p.byval? = none →
        ∃ v : BitVec w, args[q]? = some (.bits w v) := by
  intro q hq p w hp ht hn
  have h1 := List.all_eq_true.1 h q hq
  simp only [hp, ht, hn] at h1
  split at h1
  · rename_i w' v hv
    simp only [beq_iff_eq] at h1
    subst h1
    exact ⟨v, hv⟩
  · cases h1

/-- **`Kernel.intsAt` at no parameter passes**, for every kernel and arguments: at a footprint
with no product factor (`Kernel.Foot.factors`) `Kernel.Foot.pre?`'s conjunct `Kernel.intsAt` is
`true`. -/
theorem Kernel.intsAt_nil (fn : Func) (args : List Val) : Kernel.intsAt fn args [] = true := rfl

/-- **A block's `i32` cells below a bound, as a test**, for every layout `l`, block `b` and bound
`n`: each cell of four bytes from a multiple of 4 within the block's size that holds a word
(`Layout.decode` at `i32`) holds one below `n`; a cell of `poison` or `undef` passes. It reads
every cell of the block. -/
def Block.cellsBelow (l : Layout) (b : Block) (n : Nat) : Bool :=
  (List.range (b.size / 4)).all fun i => match l.decode (.int 32) (b.read (4 * i) 4) with
    | some (.bits _ v) => decide (v.toNat < n)
    | _ => true

/-- **`Block.cellsBelow` gives the cells below the bound**, for every layout, block `b` and bound
`n`: each cell of four bytes from `4 * i` within `b`'s size that holds a word holds one below
`n`. -/
theorem Block.cellsBelow_sound {l : Layout} {b : Block} {n : Nat} (h : b.cellsBelow l n = true) :
    ∀ i, 4 * i + 4 ≤ b.size → ∀ w (v : BitVec w),
      l.decode (.int 32) (b.read (4 * i) 4) = some (.bits w v) → v.toNat < n := by
  intro i hi w v hd
  have h1 := List.all_eq_true.1 h i (List.mem_range.2 (by omega))
  simp only [hd, decide_eq_true_eq] at h1
  exact h1

/-- **A map as a test**, for every layout `l`, kernel `fn`, arguments, memory `m`, parameter `q`
and extent `T`: argument `q` names a block of `m` (`Kernel.argBlock`) each of whose `i32` cells
(four bytes from a multiple of 4 within the block's size) that decodes to a word holds one below
`T`'s value at the arguments (`Block.cellsBelow`); a cell that decodes to no word passes. -/
def Kernel.mapOk (l : Layout) (fn : Func) (args : List Val) (m : Mem) (q : Nat)
    (T : Kernel.Extent) : Bool :=
  match Kernel.argBlock fn args q with
  | some c => (m.blocks c).any fun b => b.cellsBelow l (T.eval args)
  | none => false

/-- `Kernel.Foot.Pre`'s field `maps` as a test, for every layout `l`, kernel `fn`, arguments,
memory `m` and maps: `Kernel.mapOk` at each. -/
def Kernel.mapsOk (l : Layout) (fn : Func) (args : List Val) (m : Mem)
    (maps : List (Nat × Kernel.Extent)) : Bool :=
  maps.all fun e => Kernel.mapOk l fn args m e.1 e.2

/-- **`Kernel.mapsOk` gives the field `maps` at its maps**, for every layout `l`, kernel `fn`,
arguments, memory `m` and maps. -/
theorem Kernel.mapsOk_sound {l : Layout} {fn : Func} {args : List Val} {m : Mem}
    {maps : List (Nat × Kernel.Extent)} (h : Kernel.mapsOk l fn args m maps = true) :
    ∀ q T, (q, T) ∈ maps → ∃ c b, Kernel.argBlock fn args q = some c ∧ m.blocks c = some b ∧
      ∀ i, 4 * i + 4 ≤ b.size → ∀ w (v : BitVec w),
        l.decode (.int 32) (b.read (4 * i) 4) = some (.bits w v) → v.toNat < T.eval args := by
  intro q T hq
  have h1 := List.all_eq_true.1 h _ hq
  simp only [Kernel.mapOk] at h1
  split at h1
  · rename_i c hc
    cases hb : m.blocks c with
    | none => rw [hb] at h1; cases h1
    | some b =>
      rw [hb, Option.any_some] at h1
      exact ⟨c, b, hc, hb, Block.cellsBelow_sound h1⟩
  · cases h1

/-- **`Kernel.mapsOk` at no map passes**, for every layout, kernel, arguments and memory:
`Kernel.mapsOk l fn args m [] = true`, so at a footprint with no map (`Kernel.Foot.maps`)
`Kernel.Foot.pre?`'s maps conjunct, the next to last, is `true`. -/
theorem Kernel.mapsOk_nil (l : Layout) (fn : Func) (args : List Val) (m : Mem) :
    Kernel.mapsOk l fn args m [] = true := rfl

/-- `Kernel.Foot.Pre`'s field `words` as a test, for every arguments and words (a parameter and a
width each): each word's argument is a word of its width. -/
def Kernel.wordsAt (args : List Val) (ws : List (Nat × Nat)) : Bool :=
  ws.all fun qw => match args[qw.1]? with
    | some (.bits w _) => w == qw.2
    | _ => false

/-- **`Kernel.wordsAt` gives the field `words` at its words**, for every arguments and words. -/
theorem Kernel.wordsAt_sound {args : List Val} {ws : List (Nat × Nat)}
    (h : Kernel.wordsAt args ws = true) :
    ∀ q w, (q, w) ∈ ws → ∃ v : BitVec w, args[q]? = some (.bits w v) := by
  intro q w hq
  have h1 := List.all_eq_true.1 h _ hq
  dsimp only at h1
  split at h1
  · rename_i w' v hv
    simp only [beq_iff_eq] at h1
    subst h1
    exact ⟨v, hv⟩
  · cases h1

/-- **`Kernel.wordsAt` at no word passes**, for every arguments: at a footprint with no word
(`Kernel.Foot.words`) `Kernel.Foot.pre?`'s last conjunct is `true`. -/
theorem Kernel.wordsAt_nil (args : List Val) : Kernel.wordsAt args [] = true := rfl

/-- `Kernel.Foot.Pre`'s field `below` as a test, for every arguments and bounds (an extent and a
number each): each bound's extent at the arguments is at most its number. -/
def Kernel.belowAt (args : List Val) (bs : List (Kernel.Extent × Nat)) : Bool :=
  bs.all fun Tc => decide (Tc.1.eval args ≤ Tc.2)

/-- **`Kernel.belowAt` gives the field `below` at its bounds**, for every arguments and bounds. -/
theorem Kernel.belowAt_sound {args : List Val} {bs : List (Kernel.Extent × Nat)}
    (h : Kernel.belowAt args bs = true) : ∀ T c, (T, c) ∈ bs → T.eval args ≤ c := by
  intro T c hT
  simpa using List.all_eq_true.1 h _ hT

/-- **`Kernel.belowAt` at no bound passes**, for every arguments: at a footprint with no bound
(`Kernel.Foot.below`) `Kernel.Foot.pre?`'s last conjunct is `true`. -/
theorem Kernel.belowAt_nil (args : List Val) : Kernel.belowAt args [] = true := rfl

/-- **`Kernel.Foot.Pre` as a test**, for every footprint `F`, kernel `fn`, layout `l`, arguments
and memory `m`: the start's check of `m` (`Mem.checkClosed`), as many arguments as parameters,
the start's argument check (`Func.checkArgs`, the one definition the start runs: each argument a
value of its parameter's type, or of `T` for `byval(T)`, naming no block of another address
space at that type), `Kernel.byvalOk`, `Kernel.attrsOk`, `Func.byvalPlaced`, each buffer's
`Kernel.FootBuf.ok?`, the buffers' blocks distinct, each scalar's `Kernel.FootScalar.ok?`,
`Kernel.intsAt` at the product factors (`Kernel.Foot.factors`), `Kernel.mapsOk` at the maps
(`Kernel.Foot.maps`), `Kernel.wordsAt` at the words (`Kernel.Foot.words`), and `Kernel.belowAt`
at the bounds (`Kernel.Foot.below`). Sound
(`Kernel.Foot.pre?_sound`); not complete (`Kernel.attrsOk`). -/
def Kernel.Foot.pre? (F : Kernel.Foot) (fn : Func) (l : Layout) (args : List Val) (m : Mem) :
    Bool :=
  (m.checkClosed args).toBool && args.length == fn.params.length &&
    (fn.checkArgs l m args).toBool &&
    Kernel.byvalOk l fn args && Kernel.attrsOk l fn args m && fn.byvalPlaced l args &&
    F.bufs.all (·.ok? fn l args m) &&
    decide (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup &&
    F.scalars.all (·.ok? args) && Kernel.intsAt fn args F.factors &&
    Kernel.mapsOk l fn args m F.maps && Kernel.wordsAt args F.words &&
    Kernel.belowAt args F.below

/-- **At a footprint with no product factor the test asks no more than before the field
`ints`**, for every footprint `F` with no product factor (`Kernel.Foot.factors`), kernel, layout,
arguments and memory: `Kernel.Foot.pre?` is its conjunction without the conjunct `Kernel.intsAt`
(`Kernel.intsAt_nil`), the test at d72bd62a with the maps' test (`Kernel.mapsOk`), the words'
test (`Kernel.wordsAt`) and the bounds' test (`Kernel.belowAt`) after it. -/
theorem Kernel.Foot.pre?_of_factors {F : Kernel.Foot} (h : F.factors = []) (fn : Func)
    (l : Layout) (args : List Val) (m : Mem) :
    F.pre? fn l args m =
      ((m.checkClosed args).toBool && args.length == fn.params.length &&
        (fn.checkArgs l m args).toBool &&
        Kernel.byvalOk l fn args && Kernel.attrsOk l fn args m && fn.byvalPlaced l args &&
        F.bufs.all (·.ok? fn l args m) &&
        decide (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup &&
        F.scalars.all (·.ok? args) && Kernel.mapsOk l fn args m F.maps &&
        Kernel.wordsAt args F.words && Kernel.belowAt args F.below) := by
  rw [Kernel.Foot.pre?, h, Kernel.intsAt_nil, Bool.and_true]

-- `Kernel.Foot.pre?_of_factors` at 8553d32d (its right side without the bounds'
-- test): it holds at a footprint with no bound (`Kernel.belowAt_nil`), and not at one whose
-- bound's extent is above its number.
example {F : Kernel.Foot} (h : F.factors = []) (hb : F.below = []) (fn : Func)
    (l : Layout) (args : List Val) (m : Mem) :
    F.pre? fn l args m =
      ((m.checkClosed args).toBool && args.length == fn.params.length &&
        (fn.checkArgs l m args).toBool &&
        Kernel.byvalOk l fn args && Kernel.attrsOk l fn args m && fn.byvalPlaced l args &&
        F.bufs.all (·.ok? fn l args m) &&
        decide (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup &&
        F.scalars.all (·.ok? args) && Kernel.mapsOk l fn args m F.maps &&
        Kernel.wordsAt args F.words) := by
  rw [Kernel.Foot.pre?_of_factors h, hb, Kernel.belowAt_nil, Bool.and_true]

-- `Kernel.Foot.pre?_of_factors` at 86946cd7 (its right side without the words' test): it holds at
-- a footprint with no word (`Kernel.wordsAt_nil`) and no bound (`Kernel.belowAt_nil`), and not at
-- one whose word's argument is not a word of its width.
example {F : Kernel.Foot} (h : F.factors = []) (hw : F.words = []) (hb : F.below = [])
    (fn : Func) (l : Layout) (args : List Val) (m : Mem) :
    F.pre? fn l args m =
      ((m.checkClosed args).toBool && args.length == fn.params.length &&
        (fn.checkArgs l m args).toBool &&
        Kernel.byvalOk l fn args && Kernel.attrsOk l fn args m && fn.byvalPlaced l args &&
        F.bufs.all (·.ok? fn l args m) &&
        decide (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup &&
        F.scalars.all (·.ok? args) && Kernel.mapsOk l fn args m F.maps) := by
  rw [Kernel.Foot.pre?_of_factors h, hw, hb, Kernel.wordsAt_nil, Kernel.belowAt_nil, Bool.and_true,
    Bool.and_true]

-- `Kernel.Foot.pre?_of_factors` at a3d5abb3 (its right side without the maps' test): it holds at
-- a footprint with no map (`Kernel.mapsOk_nil`), no word (`Kernel.wordsAt_nil`) and no bound
-- (`Kernel.belowAt_nil`), and not at one whose map's block has a cell at or above the map's extent.
example {F : Kernel.Foot} (h : F.factors = []) (hm : F.maps = []) (hw : F.words = [])
    (hb : F.below = []) (fn : Func) (l : Layout) (args : List Val) (m : Mem) :
    F.pre? fn l args m =
      ((m.checkClosed args).toBool && args.length == fn.params.length &&
        (fn.checkArgs l m args).toBool &&
        Kernel.byvalOk l fn args && Kernel.attrsOk l fn args m && fn.byvalPlaced l args &&
        F.bufs.all (·.ok? fn l args m) &&
        decide (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup &&
        F.scalars.all (·.ok? args)) := by
  rw [Kernel.Foot.pre?_of_factors h, hm, hw, hb, Kernel.mapsOk_nil, Kernel.wordsAt_nil,
    Kernel.belowAt_nil, Bool.and_true, Bool.and_true, Bool.and_true]

/-- **The test of the caller's side is sound**: for every footprint `F`, kernel `fn`, layout `l`,
arguments and memory `m` with no block from its `next` on (`hf`, `Mem.FreeAbove`, which no test
can check), if `F.pre? fn l args m` passes, then `F.Pre fn l args m`, each field by its test's
lemma (`Mem.closed_of_check`, `Kernel.byvalOk_sound`, `Kernel.attrsOk_sound`,
`Kernel.FootBuf.ok?_sound`, `Kernel.FootScalar.ok?_sound`, `Kernel.intsAt_sound`,
`Kernel.mapsOk_sound`, `Kernel.wordsAt_sound`, `Kernel.belowAt_sound`; the argument check's
conjunct gives the field
`typed`). -/
theorem Kernel.Foot.pre?_sound {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (hf : m.FreeAbove) (h : F.pre? fn l args m = true) : F.Pre fn l args m := by
  simp only [Kernel.Foot.pre?, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq,
    List.all_eq_true] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨hc, ha⟩, hy⟩, hb⟩, ht⟩, hp⟩, hB⟩, hn⟩, hs⟩, hi⟩, hm⟩, hw⟩, hbl⟩ := h
  exact
    { closed := Mem.closed_of_check hf (MojoProof.Sym.isOk_unit hc)
      arity := ha
      byval := Kernel.byvalOk_sound hb
      attrs := Kernel.attrsOk_sound ht
      placed := hp
      bufs := fun e he => by
        obtain ⟨c, h1, h2, h3, -⟩ := Kernel.FootBuf.ok?_sound (hB e he)
        exact ⟨c, h1, h2, h3⟩
      apart := hn
      scalars := fun s hs' => Kernel.FootScalar.ok?_sound (hs s hs')
      data := fun e he hr => by
        obtain ⟨c, h1, -, -, h4, -⟩ := Kernel.FootBuf.ok?_sound (hB e he)
        exact ⟨c, h1, h4 hr⟩
      nowrap := fun e he => by
        obtain ⟨c, h1, -, -, -, h5, h6⟩ := Kernel.FootBuf.ok?_sound (hB e he)
        exact ⟨c, h1, h5, h6⟩
      typed := MojoProof.Sym.isOk_unit hy
      ints := Kernel.intsAt_sound hi
      maps := Kernel.mapsOk_sound hm
      words := Kernel.wordsAt_sound hw
      below := Kernel.belowAt_sound hbl }

-- `Kernel.typesOk` at 5cc0d05c, the conjunct of `pre?` the start's argument check replaced (every
-- parameter paired with an argument has a `byval` attribute or its argument encodes at its type):
-- it no longer follows from the check, which takes at a parameter with no `byval` every value of
-- its type (`tyOk`), stored or not: at a `<8 x i1>` parameter, which `Layout.encode` does not
-- store, the check passes and the old conjunct fails.
example : ∃ (fn : Func) (args : List Val), fn.checkArgs ({} : Layout) {} args = .ok () ∧
    ((fn.params.zip args).all fun pv =>
      pv.1.attrs.any (fun | .ty n _ => n == "byval" | _ => false) ||
        (({} : Layout).encode pv.1.ty pv.2).isSome) = false :=
  ⟨{ (default : Func) with params := [⟨.vec 8 (.int 1), [], some 0⟩] },
    [.vec (List.replicate 8 (.bits 1 0))], rfl, rfl⟩

/-- `Kernel.safe_of_foot_ro`'s premise `hg` on a module's globals as a test: each is in address
space 3 (shared), and has no initializer and is not `constant`, or is initialized with
`undef`. -/
def Kernel.globalsOk (gs : List Global) : Bool :=
  gs.all fun g => g.addrSpace == 3 && ((g.init.isNone && !g.isConst) || match g.init with
    | some .undef => true
    | _ => false)

end MojoProof.Sem

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- `Kernel.safe_of_foot_ro`'s premises on the program as one test, for every program `prog`,
kernel `fn`, list of paths and footprint: the paths a tree (`Kernel.treeOk`: `pathTree`, of the
paths or of them with the constant `true` a word at each block, `Kernel.withTrue`) with no `alloca`
(`noAlloca`), no path whose last block exits by a `phi`, the kernel's check (`Func.check`) and
the module's globals (`Kernel.globalsOk`). It does not read the footprint, whose buffers may be
read, written or both. -/
def Kernel.progOk (prog : Program) (fn : Func) (paths : List (List (Nat × List Cond × Summary)))
    (_F : Kernel.Foot) : Bool :=
  Kernel.treeOk paths && noAlloca paths &&
    (paths.all fun p => p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) &&
    (fn.check prog.module).toBool && Kernel.globalsOk prog.module.globals.toList

/-- **`Kernel.safe_of_edges_ro` with its premises on the program decided by one test**: for
every footprint `F`, program `prog`, kernel `fn`, launch `L`, arguments, memory `m`, admission
`adm` and list of paths, if `Kernel.footOf` gives `F` of the paths read on their edges (`hF`,
`Kernel.edges`), the entry's check accepts the paths (`hc`), `Kernel.progOk` passes on them
(`hp`), so does the edges' test (`he`, `Kernel.edgesOk`), `F`'s launch test passes (`hL`) and
the caller's side holds (`hP`, `Kernel.Foot.Pre`), with the auto-params `hfn` (`fn` the module's
entry of its name) and `hsh` (the shared memory placeable at `L`), then the kernel is
`Kernel.Safe` at `L`. A corollary of `Kernel.safe_of_edges_ro` (`MojoProof.Sym.isOk_unit`, and
`Kernel.globalsOk`'s test unfolded for its premise `hg`). -/
theorem Kernel.safe_of_edges_ok {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))}
    (hF : Kernel.footOf prog fn (paths.map (Kernel.edges fn)) = some F)
    (hc : coversEntryWith false prog fn paths = true) (hp : Kernel.progOk prog fn paths F = true)
    (he : paths.all (Kernel.edgesOk fn) = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) := by
  unfold Kernel.progOk at hp
  simp only [Bool.and_eq_true] at hp
  obtain ⟨⟨⟨⟨ht, hn⟩, hr⟩, hf⟩, hg⟩ := hp
  refine Kernel.safe_of_edges_ro hF hc ht hn he hr hL hP (isOk_unit hf) (fun g hg' => ?_) hfn hsh
  have h' := List.all_eq_true.1 hg g hg'
  simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, Option.isNone_iff_eq_none,
    Bool.not_eq_true'] at h'
  refine ⟨h'.1, h'.2.imp id fun h2 => ?_⟩
  split at h2
  · assumption
  · cases h2

/-- **`Kernel.safe_of_foot_ro` with its premises on the program decided by one test**: for every
footprint `F`, program `prog`, kernel `fn`, launch `L`, arguments, memory `m`, admission `adm`
and list of paths, if `Kernel.footOf` gives `F` (`hF`), the entry's check accepts the paths
(`hc`), `Kernel.progOk` passes (`hp`), `F`'s launch test passes (`hL`) and the caller's side
holds (`hP`, `Kernel.Foot.Pre`), with the auto-params `hfn` (`fn` the module's entry of its name)
and `hsh` (the shared memory placeable at `L`), then the kernel is `Kernel.Safe` at `L`. A
corollary of `Kernel.safe_of_edges_ok`: `Kernel.footOf`'s paths have no `phi` exit before their
last block (`Kernel.edges_of_foot`, `Kernel.edgesOk_of_foot`). -/
theorem Kernel.safe_of_foot_ok {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))}
    (hF : Kernel.footOf prog fn paths = some F)
    (hc : coversEntryWith false prog fn paths = true) (hp : Kernel.progOk prog fn paths F = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_edges_ok (by rw [Kernel.edges_of_foot hF]; exact hF) hc hp
    (Kernel.edgesOk_of_foot hF) hL hP hfn hsh

/-- The footprint's route of `mojo_safe … at` (MojoProof/Kernels/SafeCmd.lean) as one test, for
every program, kernel, list of paths, launch `L`, arguments and memory `m`: `Kernel.footOf`
gives a footprint `F`, and `Kernel.progOk`, `F`'s launch test at `L`, `Kernel.Foot.pre?` at the
arguments and `m`, and `sharedFits` at `L` pass; `false` when `Kernel.footOf` gives none. The
command evaluates it to choose the route; the theorems it then adds are checked by the kernel
on their own (`Kernel.safe_of_foot_ok`, `Kernel.Foot.pre?_sound`). -/
def Kernel.footRoute (prog : Program) (fn : Func)
    (paths : List (List (Nat × List Cond × Summary))) (L : Launch) (args : List Val) (m : Mem) :
    Bool :=
  match Kernel.footOf prog fn paths with
  | some F => Kernel.progOk prog fn paths F && F.launch L && F.pre? fn prog.layout args m &&
      sharedFits prog.layout prog.module.globals.toList L.dynShared
  | none => false

end MojoProof.Sym
