import MojoProof.Kernels.Foot

/-!
# Facts of a footprint `Kernel.footOf` computed

The facts on a footprint's data types, copies, bitwise parameters, invariant loads, conditions,
obligations and stores that no definition of MojoProof/Kernels/Foot.lean reads:

* `Sym.Kernel.dataTy_decode` and `Sym.Kernel.dataTy_load`: data bytes decode to a defined value
  of a data type (`Sym.Kernel.dataTy`), and a load of a data type inside a buffer's data extent
  is a defined value (with `Sym.Kernel.ofLeBytes_data`, `Sym.Kernel.scalarOf_data`,
  `Sym.Kernel.dataElt_decode`, `Sym.Kernel.decodeAll_defined` and `Sym.Kernel.read_data`).
* `Sym.Kernel.copyLoad_whole`, `Sym.Kernel.copyLoad_struct` and `Sym.Kernel.copyLoad_round`: a
  load `Sym.Kernel.copyLoad` accepts reads the whole copy at its type, is of a struct, and decodes
  the start's encoding back.
* `Sym.Kernel.bitWords_ty`, `Sym.Kernel.bitScalars_bound` and `Sym.Kernel.bitScalars_ty`: a
  bitwise or cast parameter is an integer parameter of its width (with
  `Sym.Kernel.paramWord_ty`, `Sym.Kernel.bitOpnd_ty` and `Sym.Kernel.bitParamsAt_ty`), and a
  partner's scalar is bounded by its sign bit and is an integer parameter of its width;
  `Sym.Kernel.prodScalars_bound` and `Sym.Kernel.prodScalars_ty`: so is a product factor's.
* `Sym.Kernel.footOf_inv`, `Sym.Kernel.footOf_conds` and `Sym.Kernel.footOf_obls`: no buffer a
  path loads with `!invariant.load` is written, every branch of every path is on a condition
  `Sym.Kernel.condDef` accepts, and every obligation and every store of every path is read
  (`Sym.Kernel.pathObls`, `Sym.Kernel.pathStores`).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **Data bytes hold a number of their width**, for every list of bytes of data: `ofLeBytes`
gives a number below `2 ^ (8 * n)`, `n` the list's length. -/
theorem Kernel.ofLeBytes_data : ∀ {bs : List MemByte}, (∀ b ∈ bs, ∃ x, b = .byte x) →
    ∃ n, ofLeBytes bs = some n ∧ n < 2 ^ (8 * bs.length)
  | [], _ => ⟨0, rfl, by simp⟩
  | b :: bs, h => by
    obtain ⟨x, rfl⟩ := h b List.mem_cons_self
    obtain ⟨n, hn, hlt⟩ := Kernel.ofLeBytes_data (bs := bs) fun b hb =>
      h b (List.mem_cons_of_mem _ hb)
    refine ⟨x.toNat + 256 * n, by simp only [ofLeBytes, hn, Option.map_some], ?_⟩
    have hx : x.toNat < 256 := x.isLt
    have h2 : 256 * (n + 1) ≤ 256 * 2 ^ (8 * bs.length) := Nat.mul_le_mul_left _ hlt
    rw [List.length_cons, Nat.mul_succ, Nat.pow_add]
    generalize 2 ^ (8 * bs.length) = P at h2 ⊢
    have : (2 : Nat) ^ 8 = 256 := rfl
    rw [this]
    omega

/-- **Data bytes are a word of a width they fit**, for every width `w` and list of bytes of data
with `8 * n ≤ w`, `n` its length: `Layout.scalarOf w` gives a word of `w` bits (no `poison`, no
`undef`, the number below `2 ^ w`). -/
theorem Kernel.scalarOf_data {w : Nat} {bs : List MemByte} (h : ∀ b ∈ bs, ∃ x, b = .byte x)
    (hw : 8 * bs.length ≤ w) : ∃ b, Layout.scalarOf w bs = some (.bits w b) := by
  have hp : MemByte.poison ∉ bs := fun hm => by obtain ⟨x, hx⟩ := h _ hm; cases hx
  have hu : MemByte.undef ∉ bs := fun hm => by obtain ⟨x, hx⟩ := h _ hm; cases hx
  obtain ⟨n, hn, hlt⟩ := Kernel.ofLeBytes_data h
  have hw' : n < 2 ^ w := lt_of_lt_of_le hlt (Nat.pow_le_pow_right (by decide) hw)
  exact ⟨BitVec.ofNat w n, by simp [Layout.scalarOf, hp, hu, hn, hw']⟩

/-- **Data bytes decode to a defined element**, for every layout, element type `t` of
`Kernel.dataElt` and list of bytes of data at most `t`'s width (`Layout.stored`): `Layout.decode`
gives a defined value (`Val.defined`). -/
theorem Kernel.dataElt_decode (l : Layout) {t : Ty} (ht : Kernel.dataElt t = true)
    {bs : List MemByte} (h : ∀ b ∈ bs, ∃ x, b = .byte x) (hn : bs.length ≤ l.stored t) :
    ∃ v, l.decode t bs = some v ∧ v.defined = true := by
  cases t with
  | int w =>
    simp only [Kernel.dataElt, beq_iff_eq] at ht
    simp only [Layout.stored, Layout.storeSize, Layout.scalarBits] at hn
    obtain ⟨b, hb⟩ := Kernel.scalarOf_data (w := w) h (by omega)
    exact ⟨_, hb, rfl⟩
  | fp f =>
    have := f.bitWidth_mod
    simp only [Layout.stored, Layout.storeSize, Layout.scalarBits] at hn
    obtain ⟨b, hb⟩ := Kernel.scalarOf_data (w := f.fmt.bitWidth) h (by omega)
    exact ⟨_, hb, rfl⟩
  | _ => simp [Kernel.dataElt] at ht

/-- **Elements that each decode to a defined value decode together to defined values**, for every
decoder `dec`, element width `k` and bytes `bs` on whose every slice of `k` bytes (`Layout.slice`)
`dec` gives a defined value: `Layout.decodeAll` gives `n` values, all defined, at every stride
and offset. -/
theorem Kernel.decodeAll_defined {dec : List MemByte → Option Val} {k : Nat} {bs : List MemByte}
    (hd : ∀ o, ∃ v, dec (Layout.slice bs o k) = some v ∧ v.defined = true) :
    ∀ n stride o, ∃ vs, Layout.decodeAll dec k n stride o bs = some vs ∧
      Val.allDefined vs = true
  | 0, _, _ => ⟨[], rfl, rfl⟩
  | n + 1, stride, o => by
    obtain ⟨x, hx, hxd⟩ := hd o
    obtain ⟨vs, hvs, hvd⟩ := Kernel.decodeAll_defined hd n stride (o + stride)
    refine ⟨x :: vs, by simp [Layout.decodeAll, hx, hvs], ?_⟩
    simp [Val.allDefined, hxd, hvd]

/-- **Data bytes decode to a defined value of a data type**, for every layout, type `t` of
`Kernel.dataTy` and list of bytes of data at most `t`'s width (`Layout.stored`, what `Mem.load`
reads): `Layout.decode` gives a defined value (`Val.defined`), an element by
`Kernel.dataElt_decode` and a vector's elements, each from a slice of the bytes, by
`Kernel.decodeAll_defined`. So a load of such a type from a buffer's data bytes is no undefined
behavior under `!noundef` and no `poison`. -/
theorem Kernel.dataTy_decode (l : Layout) {t : Ty} (ht : Kernel.dataTy t = true)
    {bs : List MemByte} (h : ∀ b ∈ bs, ∃ x, b = .byte x) (hn : bs.length ≤ l.stored t) :
    ∃ v, l.decode t bs = some v ∧ v.defined = true := by
  cases t with
  | vec n e =>
    simp only [Kernel.dataTy] at ht
    have hs : e.scalar = true ∧ l.scalarBits e % 8 = 0 := by
      cases e with
      | int w => simpa [Kernel.dataElt, Ty.scalar, Layout.scalarBits] using ht
      | fp f => exact ⟨rfl, f.bitWidth_mod⟩
      | _ => simp [Kernel.dataElt] at ht
    have hd : ∀ o, ∃ v, l.decode e (Layout.slice bs o (l.stored e)) = some v ∧
        v.defined = true := fun o =>
      Kernel.dataElt_decode l ht (fun b hb => h b (List.mem_of_mem_drop
        (List.mem_of_mem_take hb))) (List.length_take_le _ _)
    obtain ⟨vs, hvs, hvd⟩ := Kernel.decodeAll_defined hd n (l.scalarBits e / 8) 0
    refine ⟨.vec vs, ?_, by simpa [Val.defined] using hvd⟩
    simp only [Layout.decode, hs, and_self, ↓reduceIte, hvs, Option.map_some]
  | int w => exact Kernel.dataElt_decode (t := .int w) l ht h hn
  | fp f => exact Kernel.dataElt_decode (t := .fp f) l ht h hn
  | _ => simp [Kernel.dataTy, Kernel.dataElt] at ht

/-- **A data extent's bytes are data**, for every block whose bytes below `size` are data (the
block of `Mem.DataBytes`) and every `n` bytes from offset `o` with `o + n ≤ size`: each byte that
`Block.read` gives is a byte of data. -/
theorem Kernel.read_data {blk : Sem.Block} {size o n : Nat}
    (h : ∀ i < size, (match blk.bytes i with
      | MemByte.byte _ => true
      | _ => false) = true)
    (hn : o + n ≤ size) : ∀ b ∈ blk.read o n, ∃ x, b = MemByte.byte x := by
  intro b hb
  simp only [Sem.Block.read, List.mem_map, List.mem_range] at hb
  obtain ⟨i, hi, rfl⟩ := hb
  have := h (o + i) (by omega)
  revert this
  generalize blk.bytes (o + i) = x
  cases x <;> simp

/-- **A load of a data type inside a buffer's data extent is a defined value**, for every
layout, type `t` of `Kernel.dataTy`, memory `m`, block `c` whose first `size` bytes are data
(`Mem.DataBytes`) and offset `o` with `o + l.stored t ≤ size`: the `l.stored t` bytes from `o`
(what `Mem.load` reads, `Block.read`) decode to a defined value (`Kernel.read_data`,
`Kernel.dataTy_decode`). -/
theorem Kernel.dataTy_load (l : Layout) {t : Ty} (ht : Kernel.dataTy t = true) {m : Mem}
    {c size o : Nat} (hd : m.DataBytes c size) (hn : o + l.stored t ≤ size) :
    ∃ blk v, m.blocks c = some blk ∧ l.decode t (blk.read o (l.stored t)) = some v ∧
      v.defined = true := by
  obtain ⟨blk, hb, hdat⟩ := hd
  obtain ⟨v, hv, hvd⟩ := Kernel.dataTy_decode l ht (Kernel.read_data hdat hn)
    (by simp [Sem.Block.read])
  exact ⟨blk, v, hb, hv, hvd⟩

/-- **A load a copy check accepts reads the whole copy at its type**, for every layout, parameter
`q`, type `t`, space, alignment and metadata that `Kernel.copyLoad` accepts: `q`'s `byval` type
is `t`, the space is 0, the load has no `!noundef`, and its alignment divides `t`'s. The bytes it
reads are the start's encoding of the argument at `t` (`launchArgs`, `Layout.encode`); that they
decode back is the round trip of `Layout.encode` and `Layout.decode`, `Kernel.copyLoad_round` at
every codec of `t`, which `Kernel.Foot.Pre`'s field `byval` asks of the argument. -/
theorem Kernel.copyLoad_whole {l : Layout} {q : Param} {t : Ty} {sp : Nat} {al : Option Nat}
    {md : List (String × Nat)} (h : Kernel.copyLoad l q t sp al md = true) :
    q.byval? = some t ∧ sp = 0 ∧ md.any (·.1 == "noundef") = false ∧
      ∃ a, al = some a ∧ l.align t % a = 0 := by
  unfold Kernel.copyLoad at h
  revert h
  cases q.byval? with
  | none => simp
  | some T =>
    cases al with
    | none => simp
    | some a =>
      simp only [Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq, Bool.not_eq_true']
      rintro ⟨⟨⟨h1, h2⟩, -⟩, ⟨rfl, h3⟩, -⟩
      exact ⟨rfl, h1, h2, a, rfl, h3⟩

/-- **A load a copy check accepts is of a struct**, for every layout, parameter `q`, type `t`,
space, alignment and metadata that `Kernel.copyLoad` accepts: `t` is a struct type. -/
theorem Kernel.copyLoad_struct {l : Layout} {q : Param} {t : Ty} {sp : Nat} {al : Option Nat}
    {md : List (String × Nat)} (h : Kernel.copyLoad l q t sp al md = true) :
    ∃ fs, t = .struct fs := by
  unfold Kernel.copyLoad at h
  revert h
  cases q.byval? with
  | none => simp
  | some T =>
    cases al with
    | none => simp
    | some a =>
      simp only [Bool.and_eq_true, decide_eq_true_eq]
      rintro ⟨-, ⟨rfl, -⟩, hT⟩
      cases t <;> simp_all

-- `Kernel.copyLoad` before compared `t`'s store size with `T`'s allocation size; every load it
-- accepts now it accepted then: no type's store size is above its allocation size.
example (l : Layout) (q : Param) (t : Ty) (sp : Nat) (al : Option Nat)
    (md : List (String × Nat)) (h : Kernel.copyLoad l q t sp al md = true) :
    (sp == 0 && !md.any (·.1 == "noundef") && q.buffer && match q.byval?, al with
      | some T, some a => decide (l.storeSize t ≤ l.size T) && l.align T % a == 0
      | _, _ => false) = true := by
  obtain ⟨hb, hsp, hmd, a, hal, ha⟩ := Kernel.copyLoad_whole h
  have hq : q.buffer = true := by
    unfold Kernel.copyLoad at h
    simp only [Bool.and_eq_true] at h
    exact h.1.2
  have hs : l.storeSize t ≤ l.size t := by
    have := l.stored_le_size t
    cases t <;> first | exact this | simp [Layout.storeSize, Layout.scalarBits]
  subst hsp hal
  simp only [hb, hmd, hq, ha, decide_eq_true hs, beq_self_eq_true, Bool.not_false, Bool.and_self]

/-- **A load a copy check accepts decodes the start's encoding back**, for every layout,
parameter `q`, type `t`, space, alignment and metadata that `Kernel.copyLoad` accepts, every
codec `enc` of `t` (`Layout.Codec`) and every `a`: `q`'s `byval` type is `t`, and `enc a`
encodes at `t` (`Layout.encode`, the start's copy) to `l.stored t` bytes, the bytes the load
reads, that decode at `t` back to `enc a` (`Layout.decode`, the load). `Layout.Codec.ptrArg` is
such a codec at every structure of a pointer and a zero-size, defined tail (Mojo's
`LayoutTensor` with a static layout). That a run's load reads those bytes (the copy's block
unchanged from the start to the load) is not proved here. -/
theorem Kernel.copyLoad_round {l : Layout} {q : Param} {t : Ty} {sp : Nat} {al : Option Nat}
    {md : List (String × Nat)} (h : Kernel.copyLoad l q t sp al md = true) {α : Type}
    {enc : α → Val} (hc : l.Codec t enc) (a : α) :
    q.byval? = some t ∧ ∃ bs, l.encode t (enc a) = some bs ∧ bs.length = l.stored t ∧
      l.decode t bs = some (enc a) :=
  ⟨(Kernel.copyLoad_whole h).1, hc.round a⟩

/-- **A bitwise partner's scalar is bounded by its sign bit**: every scalar of
`Kernel.bitScalars` has bound `2 ^ (w - 1)` at its width `w`. -/
theorem Kernel.bitScalars_bound {fn : Func} {paths : List (List (Nat × List Cond × Summary))}
    {s₀ : List Kernel.FootScalar} {bufs : List Kernel.FootBuf} {s : Kernel.FootScalar}
    (hs : s ∈ Kernel.bitScalars fn paths s₀ bufs) : s.bound ≤ 2 ^ (s.width - 1) := by
  simp only [Kernel.bitScalars, List.mem_map] at hs
  obtain ⟨qw, -, rfl⟩ := hs
  exact Nat.le_refl _

/-- **The parameter `Kernel.paramWord` reads has its width's type**: if it gives `(q, w)`, `fn`'s
parameter `q` has type `i<w>`. -/
theorem Kernel.paramWord_ty {fn : Func} {fuel : Nat} {ctx : List Summary} {v : SVal}
    {q w : Nat} (h : Kernel.paramWord fn fuel ctx v = some (q, w)) :
    fn.params[q]?.map (·.ty) = some (.int w) := by
  unfold Kernel.paramWord at h
  split at h
  · obtain ⟨q', -, h⟩ := Option.bind_eq_some_iff.1 h
    split at h
    · rename_i w' _ _ hq
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      simp [hq]
    · cases h
  · cases h

/-- **The parameter `Kernel.bitOpnd` reads has its width's type**: if it gives `(q, w)`, `fn`'s
parameter `q` has type `i<w>` (`Kernel.paramWord_ty`). -/
theorem Kernel.bitOpnd_ty {fn : Func} {fuel : Nat} {ctx : List Summary} {v : SVal} {q w : Nat}
    (h : Kernel.bitOpnd fn fuel ctx v = some (q, w)) :
    fn.params[q]?.map (·.ty) = some (.int w) := by
  unfold Kernel.bitOpnd at h
  split at h
  · rename_i qw hp
    cases h
    exact Kernel.paramWord_ty hp
  · split at h
    · exact Kernel.paramWord_ty h
    · cases h

/-- **The parameters `Kernel.bitParamsAt` gives have their widths' types**: at any operands
`args`, for each `(q, w)` it gives, `fn`'s parameter `q` has type `i<w>` (`Kernel.bitOpnd_ty`). -/
theorem Kernel.bitParamsAt_ty {args : SNode → List SVal} {fn : Func} {fuel : Nat} :
    ∀ {pre : List Summary} {p : List (Nat × List Cond × Summary)} {q w : Nat},
      (q, w) ∈ Kernel.bitParamsAt args fn fuel pre p → fn.params[q]?.map (·.ty) = some (.int w)
  | _, [], _, _, h => by simp [Kernel.bitParamsAt] at h
  | pre, (_, _, S) :: rest, q, w, h => by
    simp only [Kernel.bitParamsAt, List.mem_append, List.mem_flatMap] at h
    rcases h with ⟨nd, -, hnd⟩ | h
    · simp only [List.mem_filterMap] at hnd
      obtain ⟨_, -, hx⟩ := hnd
      exact Kernel.bitOpnd_ty hx
    · exact Kernel.bitParamsAt_ty h

/-- **A bitwise or cast parameter is an integer parameter of its width**: for each `(q, w)` of
`Kernel.bitWords`, `fn`'s parameter `q` has type `i<w>` (`Kernel.bitParamsAt_ty`). -/
theorem Kernel.bitWords_ty {fn : Func} {paths : List (List (Nat × List Cond × Summary))}
    {s₀ : List Kernel.FootScalar} {q w : Nat} (h : (q, w) ∈ Kernel.bitWords fn paths s₀) :
    fn.params[q]?.map (·.ty) = some (.int w) := by
  simp only [Kernel.bitWords, List.mem_filter, List.mem_eraseDups, List.mem_append,
    List.mem_flatMap] at h
  obtain ⟨⟨p, -, hp⟩ | ⟨p, -, hp⟩, -⟩ := h <;> exact Kernel.bitParamsAt_ty hp

/-- **A bitwise partner's scalar is an integer parameter of its width**: the parameter of every
scalar `s` of `Kernel.bitScalars` has type `i<w>` at `s`'s width `w` (`Kernel.bitWords_ty`). -/
theorem Kernel.bitScalars_ty {fn : Func} {paths : List (List (Nat × List Cond × Summary))}
    {s₀ : List Kernel.FootScalar} {bufs : List Kernel.FootBuf} {s : Kernel.FootScalar}
    (hs : s ∈ Kernel.bitScalars fn paths s₀ bufs) :
    fn.params[s.param]?.map (·.ty) = some (.int s.width) := by
  simp only [Kernel.bitScalars, List.mem_map, List.mem_filter] at hs
  obtain ⟨⟨q, w⟩, ⟨hw, -⟩, rfl⟩ := hs
  exact Kernel.bitWords_ty hw

/-- **A product factor's scalar is bounded by its sign bit**: every scalar of
`Kernel.prodScalars` has bound `2 ^ (w - 1)` at its width `w`. -/
theorem Kernel.prodScalars_bound {fn : Func} {bufs : List Kernel.FootBuf}
    {s₁ : List Kernel.FootScalar} {s : Kernel.FootScalar}
    (hs : s ∈ Kernel.prodScalars fn bufs s₁) : s.bound ≤ 2 ^ (s.width - 1) := by
  simp only [Kernel.prodScalars, List.mem_filterMap] at hs
  obtain ⟨q, -, hq⟩ := hs
  split at hq
  · cases hq
    exact Nat.le_refl _
  · cases hq

/-- **A product factor's scalar is an integer parameter of its width**: the parameter of every
scalar `s` of `Kernel.prodScalars` has type `i<w>` at `s`'s width `w`. -/
theorem Kernel.prodScalars_ty {fn : Func} {bufs : List Kernel.FootBuf}
    {s₁ : List Kernel.FootScalar} {s : Kernel.FootScalar}
    (hs : s ∈ Kernel.prodScalars fn bufs s₁) :
    fn.params[s.param]?.map (·.ty) = some (.int s.width) := by
  simp only [Kernel.prodScalars, List.mem_filterMap] at hs
  obtain ⟨q, -, hq⟩ := hs
  split at hq
  · rename_i w hw
    cases hq
    exact hw
  · cases hq

/-- **No buffer loaded with `!invariant.load` is written**, for every program `P`, kernel `fn`,
list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: every buffer of `F` that
a path loads with `!invariant.load` (`Kernel.FootBuf.inv`) no path writes. LangRef makes such a
load's location unmodified while it is dereferenceable; a run that stores to it is outside
that promise, so the footprint refuses the kernel. -/
theorem Kernel.footOf_inv {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) : ∀ e ∈ F.bufs, e.inv = true → e.writes = false := by
  obtain ⟨-, -, -, -, -, hi, -, -⟩ := Kernel.footOf_parts hF
  intro e he hinv
  have := List.all_eq_true.1 hi e he
  simp only [hinv, Bool.true_and, Bool.not_eq_true'] at this
  exact this

/-- **Every branch of a footprint's paths is on a condition `Kernel.condDef` accepts**, for every
program `P`, kernel `fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives:
each path `p` of the list passes `Kernel.pathConds` at its fuel and the parameters of `F`'s scalars,
of its words and the `noundef` integer ones (`Kernel.defArgs`). -/
theorem Kernel.footOf_conds {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {p : List (Nat × List Cond × Summary)}
    (hp : p ∈ paths) :
    Kernel.pathConds P fn (p.length + 1)
      (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn) [] p = true := by
  obtain ⟨-, -, -, -, -, -, hc, -⟩ := Kernel.footOf_parts hF
  exact List.all_eq_true.1 hc p hp

/-- **Every obligation and every store of a footprint's paths is read**, for every program `P`,
kernel `fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: each path `p`
of the list passes `Kernel.pathObls` (each block's nodes read only nodes before them, through
every operand their evaluation reads, and each obligation of each block, its summary's own
(`Summary.obls`) and its entry's conditions in the path, is an operand that evaluates without
a fault (to some value, `undef` and `poison` among them), a condition `Kernel.condDef` reads as
an `i1` word or the run of the block's effects: `Kernel.oblOk`) and
`Kernel.pathStores` (each store's value is defined: `Kernel.defV`) at its fuel, the
parameters of `F`'s scalars, of its words and the `noundef` integer ones (`Kernel.defArgs`) and,
for `Kernel.pathObls`, those of `F`'s buffers. -/
theorem Kernel.footOf_obls {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {p : List (Nat × List Cond × Summary)}
    (hp : p ∈ paths) :
    Kernel.pathObls P fn (p.length + 1)
        (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn)
        (F.bufs.map (·.param)) [] p = true ∧
      Kernel.pathStores P fn (p.length + 1)
        (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn) [] p = true := by
  obtain ⟨maps, hF⟩ : ∃ maps, Kernel.footWith P fn maps paths = some F := ⟨_, Kernel.footOf_with hF⟩
  unfold Kernel.footWith at hF
  split at hF
  · cases hF
  split at hF
  · cases hF
  · split at hF
    · cases hF
    · split at hF
      · cases hF
      dsimp only at hF
      split at hF
      · rename_i hg
        cases hF
        simp only [Bool.and_eq_true] at hg
        have := List.all_eq_true.1 hg.2 p hp
        simpa only [Bool.and_eq_true] using this
      · cases hF

/-- **A footprint's partners are its scalars' parameters**, for every program `P`, kernel `fn`,
list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: each buffer of `F` with a
partner `q` (`Kernel.FootBuf`'s field `xor`, a load at a thread's partner cell, `Kernel.xorCnt`)
has a scalar of `F` whose parameter is `q`, so the start's `q` argument is a word of the
scalar's width below its bound (`Kernel.Foot.Pre`'s field `scalars`). -/
theorem Kernel.footOf_xor_scalar {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) :
    ∀ e ∈ F.bufs, ∀ q, e.xor = some q → ∃ s ∈ F.scalars, s.param = q := by
  obtain ⟨maps, hF⟩ : ∃ maps, Kernel.footWith P fn maps paths = some F := ⟨_, Kernel.footOf_with hF⟩
  unfold Kernel.footWith at hF
  split at hF
  · cases hF
  split at hF
  · cases hF
  · split at hF
    · cases hF
    · split at hF
      · cases hF
      dsimp only at hF
      split at hF
      · rename_i hg
        cases hF
        simp only [Bool.and_eq_true] at hg
        intro e he q hq
        have := List.all_eq_true.1 hg.1.1.1.1 e he
        simp only [hq, Option.all_some, List.any_eq_true, beq_iff_eq] at this
        obtain ⟨s, hs, hsq⟩ := this
        exact ⟨s, hs, hsq⟩
      · cases hF

end MojoProof.Sym
