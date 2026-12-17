import MojoProof.Kernels.FootIdxEval
import MojoProof.Kernels.FootOf
import MojoProof.Kernels.FootProd

/-!
# A footprint's facts along a run of a path

The facts the theorem over a launch family (docs/proofs/safe.md, "The theorem over a launch
family (plan)") chains along a thread's run of one of its kernel's paths, on top of the
footprint and the caller's side of it (`Kernel.footOf`, MojoProof/Kernels/Foot.lean;
`Kernel.Foot.Pre`, MojoProof/Kernels/FootPre.lean) and its operands' values along a path
(MojoProof/Kernels/FootEval.lean).

* `Sym.Kernel.footOf_bound`: every scalar of a footprint has a bound at most its sign bit, by its
  paths' accesses (`Sym.Kernel.pathAccs_bound`, `Sym.Kernel.effAcc_bound`,
  `Sym.Kernel.accOf_bound`, `Sym.Kernel.countBound_le`), each read at an effect of its path
  (`Sym.Kernel.pathAccs_mem`).
* `Sym.Kernel.xorCnt_some`: what an access at a partner cell (`Kernel.xorCnt`) reads: the
  partner index, its key, the guard `i < i ^ q` and the count's guard.
* `Sym.Kernel.Foot.Pre.guard_lt`: a guard taken at its value along a path bounds the thread's cell
  (`Sym.Kernel.cellOf`) by its count's argument (`Kernel.wordArg`), at a valuation whose
  scalars' registers hold their arguments (`Sym.Kernel.Foot.Pre.scalar_regs`, the start
  frame's): `Sym.Kernel.guardCount_lt` with
  the count below its sign bit by `Sym.Kernel.footOf_bound`. With `Sym.Kernel.Foot.Pre.gep_eq` it
  puts the access's address inside its buffer. It and `Sym.Kernel.Foot.Pre.taken_lt` and
  `Sym.Kernel.Foot.Pre.bound_lt` bound every number whose word the guard's operand is, below the
  word's sign bit (`Sym.Kernel.guardCount_val_lt`, `Sym.Kernel.guardConst_lt`): the cell at
  the global index (`Sym.Kernel.isGidxAny_eval`), the cell plus an offset at an operand
  `Kernel.offOf` reads (`Sym.Kernel.offOf_eval`, MojoProof/Kernels/FootOff.lean).
* `Sym.Kernel.accOf_some`: an access of a footprint is a `getelementptr` on a buffer's
  parameter at an index a guard bounds by the count term of the buffer's extent
  (`Kernel.guardBound`: a word parameter's sign extension, or a literal below its sign bit and
  the truncation's), or, when no guard is read so and the index has no truncation, by a product
  guard's product of word parameters (`Kernel.guardProd`, `Kernel.prodExt`) with no scalar;
  `Sym.Kernel.findSome?_guardBound`: an access with a scalar is bounded by the first word guard,
  as before the literal guard (`Sym.Kernel.guardBound_count`: one guard).
* `Sym.Kernel.Foot.Pre.taken_lt`: the same bound when the guard's block exits to the block the
  path takes next (`Exit.dest`): the condition the exit takes there, as true to its true destination
  or as false to its false one, has bit 0 that value (`Sym.Kernel.taken_dest`), so is that `i1`
  (`Sym.Kernel.guardCount_true`, `Sym.Kernel.icmp_pol`, `Sym.Kernel.icmpV_lsb`).
  `Sym.Kernel.Foot.Pre.bound_lt`: for a guard `Kernel.guardBound` reads, the thread's cell is
  below its count term's value, which is at most `2 ^ (t - 1)` for a truncation to `t` bits
  (`Sym.Kernel.guardConst_lt` for a literal). `Sym.Kernel.guardProd_taken_lt`: for a product
  guard, the cell is below the product's value (`Sym.Kernel.guardProd_lt`).
* `Sym.Kernel.pathAccs_guard`: at a given split of a path, `ps₀` before block `l` with summary
  `S`, and effect `j` of `S` whose access is `a`, `a` is one of the path's accesses, and it is
  through a `getelementptr` whose index's key is bounded by a guard of the conditions the path
  takes before `l` (`Sym.Kernel.guardsTo`, `Kernel.taken`) at a block before `l`'s: the guard of
  that occurrence, whatever other effects of the path have an equal access (the premise `ht` of
  `Sym.Kernel.Foot.Pre.taken_lt`; `Sym.Kernel.effAcc_guard`, `Sym.Kernel.guardsTo_mem`).
* `Sym.Kernel.footOf_scalar_ty`: each scalar of a footprint is an integer parameter of its width,
  the width of its guard's count (`Sym.Kernel.guardCount_ty`), of its bitwise partner or of its
  product (`Sym.Kernel.bitScalars_ty`, `Sym.Kernel.prodScalars_ty`).
* `Sym.WalkWith.dest_lastWith`, `Sym.WalkWith.dests` and `Sym.WalkWith.taken_at`: on a walk
  (`WalkWith`, the path `pathTree_sound` gives), each block's exit at its entry valuation
  (`Valuation.lastWith`) goes to the next block's label; at the split of a path that
  `Sym.Kernel.pathAccs_guard` gives, the premises `h₁`, `ht` and `hd` of
  `Sym.Kernel.Foot.Pre.taken_lt` and its guard's context, from those exits only
  (`Sym.Valuation.taken_at_dests`).
* `Sym.Thread.start_fn` and `Sym.Kernel.start_frame_fn`: each thread of a start has one frame,
  of the kernel, at its first statement: the premise `hfn` of `Sym.Kernel.Foot.Pre.taken_lt` at
  a thread's entry valuation.
* `Sym.Kernel.copyLoad_start`: a load `Sym.Kernel.copyLoad` accepts, through a copy's register
  at a thread's entry valuation on every memory with the start's blocks that the thread owns (on
  the start's memory, and after every run of the other threads), evaluates to the argument when the
  argument encodes at the copy's type to bytes that decode back to it, which `Kernel.Foot.Pre`
  asks of every `byval` argument, a premise that narrows the arguments
  (`Sym.Kernel.Foot.Pre.copy_round`; `Sym.Grid.start_arg`, `Mem.load_byval`).

The run's valuations along a path as the `lastWith` ones of its start frame (that a thread's
steps from its start are a walk's, and so that a copy is unchanged up to its load), the guard
of the path a run takes (`PathGuard`), and the theorem from `Kernel.Foot.Pre` to `Kernel.Safe`
are not here.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A guard's count bound is at most the count's sign bit**: for every width `w` and truncation
width `tw`, `Kernel.countBound w tw ≤ 2 ^ (w - 1)`. -/
theorem Kernel.countBound_le (w : Nat) (tw : Option Nat) :
    Kernel.countBound w tw ≤ 2 ^ (w - 1) := by
  cases tw with
  | none => exact Nat.le_refl _
  | some t => exact Nat.min_le_left _ _

/-- **What an access of a footprint is made of**: for every access that `Kernel.accOf` reads
as buffer `e` and scalar `s` (`none` for a literal count), the access has an alignment `a` in
space 0 or 1, whose pointers are 64 bits wide; its pointer is the `getelementptr` node of
statement `gpc` of block `glbl` (`Kernel.nodeOf`), a one-index `getelementptr` of a `src` element
on a pointer of the access's space, whose size is the access type's store size, a multiple of
`a`; its base is a buffer's parameter, `e`'s (`Kernel.bufParam`); and either its index has key
`k` and truncation width `tw` (`Kernel.indexKey`), the first guard of `gs` or conjunct of one
(`Kernel.guardParts`) that `Kernel.guardBound` reads at key `k` and `tw` gives the count term
`cnt` and `s` (the sign
extension of a word parameter, `.word q` with the scalar `q`, or a literal below
`Kernel.countBound` at its width and `tw`, `.const c` with none), `e` is written for a store
and read for a load, and its partner (`Kernel.FootBuf`'s field `xor`) is the guards'
(`Kernel.xorQ`); or the access is a load whose index is a 64-bit word read with the `noundef`
integer parameters and the held integer loads (`Kernel.wordWith` at `Kernel.defArgs` with `ld`)
with a bound `B` under the guards `gs` at the maps `maps` (`Kernel.idxUbMaps`), the
count term is
`Kernel.idxCnt B`, `s` is none and `e` is read and not written; or the access is a load or a
store at a thread's partner cell, `Kernel.xorCnt` reading its index under `gs` with the partner
`q`, the count term `cnt` and the scalar `s`, and `e` is written for a store and read for a
load, with partner `q`; or its index has key `k` and no truncation, no guard of `gs` or conjunct
of one is read by `Kernel.guardBound` at `k`, the first guard of `gs` that `Kernel.guardProd`
reads at `k` gives the factors `qs`
at width `w₀`, the count term is `Kernel.prodExt qs`, `s` is none, `e` is written for a store and
read for a load, and its partner is the guards'. In all four, `e`'s extent is `cnt`
times the store size, at space `sp`, alignment `a`, with the access's `!invariant.load` flag
`inv`; the access type is a data type (`Kernel.dataTy`). The premises of
`Kernel.Foot.Pre.gep_node` and of `Kernel.Foot.Pre.bound_lt` or `Kernel.idxUb_holds` at the
access, but for the index's and the base's values. -/
theorem Kernel.accOf_some {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {st inv : Bool} {t : Ty} {sp : Nat} {al : Option Nat}
    {p : SVal} {e : Kernel.FootBuf} {s : Option Kernel.FootScalar}
    (h : Kernel.accOf P fn fuel maps ctx gs st inv t sp al p = some (e, s)) :
    ∃ a ctx₁ glbl gpc base idx res fl src pv ix md cnt,
      al = some a ∧ (sp = 0 ∨ sp = 1) ∧ (P.layout.ptr sp).1 = 64 ∧
      Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr sp) pv) [ix], md⟩ ∧
      0 < P.layout.stored t ∧ P.layout.size src = P.layout.stored t ∧
      P.layout.stored t % a = 0 ∧ Kernel.bufParam P.layout fn fuel ctx₁ base = some e.param ∧
      ((∃ k tw, Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
          (Kernel.guardParts fuel gs).findSome? (Kernel.guardBound fn fuel tw k) = some (cnt, s) ∧
          e.writes = st ∧ e.reads = !st ∧ e.xor = Kernel.xorQ P fn fuel gs) ∨
        (∃ B, Kernel.wordWith P fn fuel (Kernel.defArgs fn) true 64 ctx₁ idx = some 64 ∧
          Kernel.idxUbMaps P fn fuel maps gs 64 ctx₁ idx = some B ∧ cnt = Kernel.idxCnt B ∧
          s = none ∧ st = false ∧ e.writes = false ∧ e.reads = true) ∨
        (∃ q sc, Kernel.xorCnt P fn fuel gs sp (P.layout.stored t) ctx₁ idx =
            some (q, cnt, some sc) ∧ Kernel.wordW P fn fuel [q] 64 ctx₁ idx = some 64 ∧
          s = some sc ∧ e.writes = st ∧ e.reads = !st ∧ e.xor = some q) ∨
        ∃ k qs w₀, Kernel.indexKey P fn fuel ctx₁ idx = some (k, none) ∧
          (Kernel.guardParts fuel gs).findSome? (Kernel.guardBound fn fuel none k) = none ∧
          gs.findSome? (Kernel.guardProd fn fuel k) = some (qs, w₀) ∧ cnt = Kernel.prodExt qs ∧
          s = none ∧ e.writes = st ∧ e.reads = !st ∧ e.xor = Kernel.xorQ P fn fuel gs) ∧
      e.extent = .mul cnt (.const (P.layout.stored t)) ∧ e.space = sp ∧
      e.align = a ∧ e.inv = inv ∧ Kernel.dataTy t = true := by
  unfold Kernel.accOf at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨⟨ctx₁, glbl, gpc, base, idx, src, size, a⟩, hg, i, hi, hm⟩ := h
  obtain ⟨ha, hsp0, hsp1, hn, ⟨res, fl, pv, ix, md, hst⟩, rfl, h0, hdt, hsz, hal⟩ :=
    Kernel.gepOf_some hg
  split at hm
  · rename_i cnt s' hc
    simp only [Option.some.injEq, Prod.mk.injEq] at hm
    obtain ⟨rfl, rfl⟩ := hm
    unfold Kernel.guardCnt at hc
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.guard_eq_some',
      Option.some.injEq, Prod.mk.injEq] at hc
    obtain ⟨x, hx, y, hy, -, -, rfl, rfl⟩ := hc
    split at hy
    · rename_i r hr
      cases hy
      exact ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, _, ha, hsp0, hsp1,
        hn, hst, h0, hsz, hal, hi, .inl ⟨x.1, x.2, by rw [hx], hr, rfl, rfl, rfl⟩, rfl, rfl,
        rfl, rfl, hdt⟩
    · rename_i hr
      split at hy
      · rename_i htw
        obtain ⟨r, hr', rfl⟩ := Option.map_eq_some_iff.1 hy
        rw [htw] at hr
        exact ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, _, ha, hsp0, hsp1,
          hn, hst, h0, hsz, hal, hi, .inr (.inr (.inr ⟨x.1, r.1, r.2,
            by rw [hx, ← htw], hr, hr', rfl, rfl, rfl, rfl, rfl⟩)), rfl, rfl, rfl, rfl, hdt⟩
      · cases hy
  · split at hm
    · rename_i q cnt s' hx
      simp only [Option.bind_eq_some_iff, Option.guard_eq_some', Option.some.injEq,
        Prod.mk.injEq] at hm
      obtain ⟨-, hwq, rfl, rfl⟩ := hm
      exact ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, cnt, ha, hsp0, hsp1,
        hn, hst, h0, hsz, hal, hi, .inr (.inr (.inl ⟨q, s', hx, hwq, rfl, rfl, rfl, rfl⟩)),
        rfl, rfl, rfl, rfl, hdt⟩
    · simp only [Option.bind_eq_some_iff, Option.guard_eq_some', Option.some.injEq,
        Prod.mk.injEq] at hm
      obtain ⟨-, hst', -, hw, B, hB, rfl, rfl⟩ := hm
      exact ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, _, ha, hsp0, hsp1,
        hn, hst, h0, hsz, hal, hi, .inr (.inl ⟨B, hw, hB, rfl, rfl, hst', rfl, rfl⟩), rfl,
        rfl, rfl, rfl, hdt⟩

-- `Kernel.accOf_some`'s 0b79b783 form, at a buffer with no partner and guards none of which
-- `Kernel.guardProd` reads (`hnp`): an access is read at a guard's count or at a bounded index (an
-- access at a partner cell, the third case above, gives its buffer a partner, the first case's
-- partner is dropped, and the fourth case is a product guard's), at no map; its bounded index is
-- read with the held integer loads (`Kernel.wordWith`), as `Kernel.accOf` now reads it; at guards
-- with no conjuncts (`hgp`, `Kernel.guardParts`), since a conjunct of one may bound the index.
example {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {st inv : Bool} {t : Ty} {sp : Nat} {al : Option Nat}
    {p : SVal} {e : Kernel.FootBuf} {s : Option Kernel.FootScalar}
    (h : Kernel.accOf P fn fuel [] ctx gs st inv t sp al p = some (e, s)) (hxn : e.xor = none)
    (hnp : ∀ k, gs.findSome? (Kernel.guardProd fn fuel k) = none)
    (hgp : Kernel.guardParts fuel gs = gs) :
    ∃ a ctx₁ glbl gpc base idx res fl src pv ix md cnt,
      al = some a ∧ (sp = 0 ∨ sp = 1) ∧ (P.layout.ptr sp).1 = 64 ∧
      Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr sp) pv) [ix], md⟩ ∧
      0 < P.layout.stored t ∧ P.layout.size src = P.layout.stored t ∧
      P.layout.stored t % a = 0 ∧ Kernel.bufParam P.layout fn fuel ctx₁ base = some e.param ∧
      ((∃ k tw, Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
          gs.findSome? (Kernel.guardBound fn fuel tw k) = some (cnt, s) ∧ e.writes = st ∧
          e.reads = !st) ∨
        ∃ B, Kernel.wordWith P fn fuel (Kernel.defArgs fn) true 64 ctx₁ idx = some 64 ∧
          Kernel.idxUb P fn fuel gs 64 ctx₁ idx = some B ∧ cnt = Kernel.idxCnt B ∧ s = none ∧
          st = false ∧ e.writes = false ∧ e.reads = true) ∧
      e.extent = .mul cnt (.const (P.layout.stored t)) ∧ e.space = sp ∧
      e.align = a ∧ e.inv = inv ∧ Kernel.dataTy t = true := by
  obtain ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, cnt, h1, h2, h3, h4, h5, h6,
    h7, h8, h9, ⟨k, tw, h10, h12, h13, h14, -⟩ | h10 | ⟨_, -, -, -, -, -, -, h0⟩ |
    ⟨k, _, _, -, -, hp, -⟩, h11⟩ := Kernel.accOf_some h
  · rw [hgp] at h12
    exact ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, cnt, h1, h2, h3, h4, h5, h6,
      h7, h8, h9, .inl ⟨k, tw, h10, h12, h13, h14⟩, h11⟩
  · exact ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, cnt, h1, h2, h3, h4, h5, h6,
      h7, h8, h9, .inr h10, h11⟩
  · rw [hxn] at h0
    cases h0
  · rw [hnp k] at hp
    cases hp

-- `Kernel.accOf_some`'s 75ddda1a form, at a store (`st = true`): a load may be read at a bounded
-- index instead (the second case above), whose extent no guard gives; at a buffer with no partner
-- (`hxn`), since a store may be at a partner cell (the third case: MojoProofTest/FootXor.lean's
-- swap kernel), and at guards none of which `Kernel.guardProd` reads (`hnp`, the fourth case),
-- with no conjuncts (`hgp`, `Kernel.guardParts`).
example {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {st inv : Bool} {t : Ty} {sp : Nat} {al : Option Nat}
    {p : SVal} {e : Kernel.FootBuf} {s : Option Kernel.FootScalar}
    (h : Kernel.accOf P fn fuel maps ctx gs st inv t sp al p = some (e, s)) (hst : st = true)
    (hxn : e.xor = none) (hnp : ∀ k, gs.findSome? (Kernel.guardProd fn fuel k) = none)
    (hgp : Kernel.guardParts fuel gs = gs) :
    ∃ a ctx₁ glbl gpc base idx res fl src pv ix md k tw cnt,
      al = some a ∧ (sp = 0 ∨ sp = 1) ∧ (P.layout.ptr sp).1 = 64 ∧
      Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr sp) pv) [ix], md⟩ ∧
      0 < P.layout.stored t ∧ P.layout.size src = P.layout.stored t ∧
      P.layout.stored t % a = 0 ∧ Kernel.bufParam P.layout fn fuel ctx₁ base = some e.param ∧
      Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
      gs.findSome? (Kernel.guardBound fn fuel tw k) = some (cnt, s) ∧
      e.extent = .mul cnt (.const (P.layout.stored t)) ∧ e.space = sp ∧
      e.align = a ∧ e.writes = st ∧ e.inv = inv ∧ Kernel.dataTy t = true ∧ e.reads = !st := by
  obtain ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, cnt, h1, h2, h3, h4, h5, h6,
    h7, h8, h9, ⟨k, tw, h10, h11, h14, h18, -⟩ | ⟨-, -, -, -, -, h0, -⟩ |
    ⟨_, -, -, -, -, -, -, h0⟩ | ⟨k, _, _, -, -, hp, -⟩, h12, h13, h15, h16, h17⟩ :=
    Kernel.accOf_some h
  · rw [hgp] at h11
    exact ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, k, tw, cnt, h1, h2, h3, h4,
      h5, h6, h7, h8, h9, h10, h11, h12, h13, h15, h14, h16, h17, h18⟩
  · rw [hst] at h0
    cases h0
  · rw [hxn] at h0
    cases h0
  · rw [hnp k] at hp
    cases hp

/-- **The first guard read with a scalar is the first word guard**, for every kernel `fn`, fuel,
truncation width `tw`, key `k`, guards `gs` and scalar `s`: if the first guard of `gs` that
`Kernel.guardBound` reads gives the count term `cnt` and the scalar `s`, then `s`'s parameter at
its width is the first count of `gs` that `Kernel.guardCount` reads, `cnt` is `.word` of that
parameter and `s`'s bound is `Kernel.countBound` at its width and `tw`: each guard before it
gives `none` to `Kernel.guardBound`, so to `Kernel.guardCount`. So an access with a scalar is the
one `Kernel.accOf` read before the literal guard (`Kernel.guardConst`). -/
theorem Kernel.findSome?_guardBound {fn : Func} {fuel : Nat} {tw : Option Nat}
    {k : Nat ⊕ (Nat × SVal)} {s : Kernel.FootScalar} :
    ∀ {gs : List (List Summary × SVal × Bool)} {cnt : Kernel.Extent},
      gs.findSome? (Kernel.guardBound fn fuel tw k) = some (cnt, some s) →
      gs.findSome? (Kernel.guardCount fn fuel k) = some (s.param, s.width) ∧
        cnt = .word s.param ∧ s.bound = Kernel.countBound s.width tw
  | [], _, h => by cases h
  | g :: gs, cnt, h => by
    simp only [List.findSome?_cons] at h ⊢
    unfold Kernel.guardBound at h
    rcases hq : Kernel.guardCount fn fuel k g with _ | ⟨q, w⟩
    · rw [hq] at h
      rcases hc : Kernel.guardConst fuel tw k g with _ | c
      · rw [hc] at h
        exact Kernel.findSome?_guardBound h
      · rw [hc] at h
        cases h
    · rw [hq] at h
      cases h
      exact ⟨rfl, rfl, rfl⟩

/-- **A guard read with a scalar is a word guard**: for every kernel `fn`, fuel, truncation
width `tw`, key `k` and guard `g`, if `Kernel.guardBound` reads `g` as a count term `cnt` with a
scalar `s`, `Kernel.guardCount` reads `g` as `s`'s parameter at `s`'s width (a literal guard,
`Kernel.guardConst`, has no scalar). -/
theorem Kernel.guardBound_count {fn : Func} {fuel : Nat} {tw : Option Nat}
    {k : Nat ⊕ (Nat × SVal)} {g : List Summary × SVal × Bool} {cnt : Kernel.Extent}
    {s : Kernel.FootScalar} (h : Kernel.guardBound fn fuel tw k g = some (cnt, some s)) :
    Kernel.guardCount fn fuel k g = some (s.param, s.width) := by
  rcases Kernel.guardBound_some h with ⟨q, w, hq, -, he⟩ | ⟨-, -, -, -, he⟩
  · cases he
    exact hq
  · cases he

-- `Kernel.accOf_some`'s form before the literal guard, at an access with a scalar: the guard is
-- the first word guard (`Kernel.guardCount`), the extent its parameter's value times the size,
-- and the scalar's bound `Kernel.countBound` at `tw` (`Kernel.findSome?_guardBound`); at a
-- buffer with no partner, since an access at a partner cell gives its buffer one; at guards with
-- no conjuncts (`hgp`, `Kernel.guardParts`).
example {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {st inv : Bool} {t : Ty} {sp : Nat} {al : Option Nat}
    {p : SVal} {e : Kernel.FootBuf} {s : Kernel.FootScalar}
    (h : Kernel.accOf P fn fuel maps ctx gs st inv t sp al p = some (e, some s))
    (hxn : e.xor = none) (hgp : Kernel.guardParts fuel gs = gs) :
    ∃ a ctx₁ glbl gpc base idx res fl src pv ix md k tw,
      al = some a ∧ (sp = 0 ∨ sp = 1) ∧ (P.layout.ptr sp).1 = 64 ∧
      Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr sp) pv) [ix], md⟩ ∧
      0 < P.layout.stored t ∧ P.layout.size src = P.layout.stored t ∧
      P.layout.stored t % a = 0 ∧ Kernel.bufParam P.layout fn fuel ctx₁ base = some e.param ∧
      Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
      gs.findSome? (Kernel.guardCount fn fuel k) = some (s.param, s.width) ∧
      e.extent = .mul (.word s.param) (.const (P.layout.stored t)) ∧ e.space = sp ∧
      e.align = a ∧ e.writes = st ∧ s.bound = Kernel.countBound s.width tw ∧ e.inv = inv ∧
      Kernel.dataTy t = true ∧ e.reads = !st := by
  obtain ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, cnt, h1, h2, h3, h4, h5, h6,
    h7, h8, h9, ⟨k, tw, h10, h11, h14, h18, -⟩ | ⟨-, -, -, -, h0, -⟩ | ⟨_, -, -, -, -, -, -, h0⟩ |
    ⟨_, _, _, -, -, -, -, h0, -⟩, h12, h13, h15, h16, h17⟩ := Kernel.accOf_some h
  · rw [hgp] at h11
    obtain ⟨hc, rfl, hb⟩ := Kernel.findSome?_guardBound h11
    exact ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, k, tw, h1, h2, h3, h4, h5, h6,
      h7, h8, h9, h10, hc, h12, h13, h15, h14, hb, h16, h17, h18⟩
  · cases h0
  · rw [hxn] at h0
    cases h0
  · cases h0

-- `Kernel.accOf_some`'s 22ea6873 form: a `getelementptr` of any index list, without the access
-- type's `Kernel.dataTy` and the buffer's read flag, at an access with a scalar, at a buffer with
-- no partner, at guards with no conjuncts (`hgp`).
example {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {st inv : Bool} {t : Ty} {sp : Nat} {al : Option Nat}
    {p : SVal} {e : Kernel.FootBuf} {s : Kernel.FootScalar}
    (h : Kernel.accOf P fn fuel maps ctx gs st inv t sp al p = some (e, some s))
    (hxn : e.xor = none) (hgp : Kernel.guardParts fuel gs = gs) :
    ∃ a ctx₁ glbl gpc base idx res fl src pv ix md k tw,
      al = some a ∧ (sp = 0 ∨ sp = 1) ∧ (P.layout.ptr sp).1 = 64 ∧
      Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr sp) pv) ix, md⟩ ∧
      0 < P.layout.stored t ∧ P.layout.size src = P.layout.stored t ∧
      P.layout.stored t % a = 0 ∧ Kernel.bufParam P.layout fn fuel ctx₁ base = some e.param ∧
      Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
      gs.findSome? (Kernel.guardCount fn fuel k) = some (s.param, s.width) ∧
      e.extent = .mul (.word s.param) (.const (P.layout.stored t)) ∧ e.space = sp ∧
      e.align = a ∧ e.writes = st ∧ s.bound = Kernel.countBound s.width tw ∧ e.inv = inv := by
  obtain ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, cnt, h1, h2, h3, h4, h5, h6,
    h7, h8, h9, ⟨k, tw, h10, h11, h14, -⟩ | ⟨-, -, -, -, h0, -⟩ | ⟨_, -, -, -, -, -, -, h0⟩ |
    ⟨_, _, _, -, -, -, -, h0, -⟩, h12, h13, h15, h16, -⟩ := Kernel.accOf_some h
  · rw [hgp] at h11
    obtain ⟨hc, rfl, hb⟩ := Kernel.findSome?_guardBound h11
    exact ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, [ix], md, k, tw, h1, h2, h3, h4, h5,
      h6, h7, h8, h9, h10, hc, h12, h13, h15, h14, hb, h16⟩
  · cases h0
  · rw [hxn] at h0
    cases h0
  · cases h0

/-- **What an index at a partner's reading says**, for every program `P`, kernel `fn`, fuel,
guards `gs`, space `sp`, size, context and index `idx` that `Kernel.xorCnt` reads with the
partner `q`, the count `cnt` and the scalar `s`: `Kernel.xorIdx` reads `idx` as the global index
xor the word parameter `q` of some width `w`, `idx` has a key `k`, some guard or conjunct of `gs`
(`Kernel.guardParts`) is `i < i ^ q` at that width (`Kernel.xorAbove`), the first that
`Kernel.guardBound` reads at `k` with no truncation gives `cnt` and `s`, and the extent `cnt`
times the size passes `Kernel.Extent.fits` in space `sp`: the premises of `Kernel.xorIdx_eval`,
`Kernel.xorAbove_lt` and `Kernel.xorGuard_lt` at the access. -/
theorem Kernel.xorCnt_some {P : Program} {fn : Func} {fuel : Nat}
    {gs : List (List Summary × SVal × Bool)} {sp size : Nat} {ctx : List Summary} {idx : SVal}
    {q : Nat} {cnt : Kernel.Extent} {s : Option Kernel.FootScalar}
    (h : Kernel.xorCnt P fn fuel gs sp size ctx idx = some (q, cnt, s)) :
    ∃ w k, Kernel.xorIdx P fn fuel ctx idx = some (q, w) ∧ Kernel.keyOf fuel ctx idx = some k ∧
      (∃ g ∈ Kernel.guardParts fuel gs, Kernel.xorAbove P fn fuel g = some (q, w)) ∧
      (Kernel.guardParts fuel gs).findSome? (Kernel.guardBound fn fuel none k) = some (cnt, s) ∧
      (Kernel.Extent.mul cnt (.const size)).fits P.layout sp = true := by
  unfold Kernel.xorCnt at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.guard_eq_some',
    Option.some.injEq, Prod.mk.injEq] at h
  obtain ⟨x, hx, k, hk, -, ha, y, hy, -, hf, rfl, rfl, rfl⟩ := h
  obtain ⟨g, hg, hga⟩ := List.any_eq_true.1 ha
  exact ⟨x.2, k, by rw [hx], hk, ⟨g, hg, beq_iff_eq.1 hga⟩, by rw [hy], hf⟩

/-- **An access's scalar is bounded below its sign bit**: for every access that `Kernel.accOf`
reads with a scalar `s` (a word parameter's count, at a guard or at a partner cell,
`Kernel.xorCnt`), `s`'s bound is at most `2 ^ (w - 1)` at its width `w`
(`Kernel.findSome?_guardBound`, `Kernel.countBound_le`). -/
theorem Kernel.accOf_bound {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {st inv : Bool} {t : Ty} {sp : Nat} {al : Option Nat}
    {p : SVal} {e : Kernel.FootBuf} {s : Kernel.FootScalar}
    (h : Kernel.accOf P fn fuel maps ctx gs st inv t sp al p = some (e, some s)) :
    s.bound ≤ 2 ^ (s.width - 1) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, -, -, -, -, -, -, -, -, -,
    ⟨_, _, -, hg, -⟩ | ⟨-, -, -, -, h0, -⟩ | ⟨q, sc, hx, -, hs, -⟩ |
    ⟨_, _, _, -, -, -, -, h0, -⟩, -⟩ := Kernel.accOf_some h
  · rw [(Kernel.findSome?_guardBound hg).2.2]
    exact Kernel.countBound_le _ _
  · cases h0
  · cases hs
    obtain ⟨_, _, -, -, -, hy, -⟩ := Kernel.xorCnt_some hx
    rw [(Kernel.findSome?_guardBound hy).2.2]
    exact Kernel.countBound_le _ _
  · cases h0

/-- **An effect's scalar is bounded below its sign bit**: for every effect whose access
`Kernel.effAcc` reads as a buffer's with a scalar (`some (some (e, some s))`), `s`'s bound is at
most `2 ^ (w - 1)` at its width `w`: the access is `Kernel.accOf`'s (`Kernel.accOf_bound`); a
copy's load has no access. -/
theorem Kernel.effAcc_bound {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff} {e : Kernel.FootBuf} {s : Kernel.FootScalar}
    (h : Kernel.effAcc P fn fuel maps ctx gs x = some (some (e, some s))) :
    s.bound ≤ 2 ^ (s.width - 1) := by
  unfold Kernel.effAcc at h
  split at h
  · split at h
    · split at h
      · split at h
        · cases h
        · cases h
      · cases h
    · split at h
      · obtain ⟨a, ha, he⟩ := Option.map_eq_some_iff.1 h
        cases he
        exact Kernel.accOf_bound ha
      · cases h
  · split at h
    · obtain ⟨a, ha, he⟩ := Option.map_eq_some_iff.1 h
      cases he
      exact Kernel.accOf_bound ha
    · cases h
  · cases h

/-- **`Kernel.effAt` reads an effect `Kernel.effAcc` reads as it does**: for every program, kernel,
fuel, context, guards and effect `x` that `Kernel.effAcc` reads as `o`, `Kernel.effAt` reads `x` as
`o`. -/
theorem Kernel.effAt_of_effAcc {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff}
    {o : Option (Kernel.FootBuf × Option Kernel.FootScalar)}
    (h : Kernel.effAcc P fn fuel maps ctx gs x = some o) :
    Kernel.effAt P fn fuel maps ctx gs x = some o := by
  unfold Kernel.effAt
  rw [h]

/-- **The cases of an effect's access**: for every program, kernel, fuel, context `ctx`, guards
`gs` and effect `x` that `Kernel.effAt` reads as `o`, `Kernel.effAcc` reads `x` as `o`, or `o` is
an access at a buffer's base `e` with no scalar (`Kernel.baseEff`). -/
theorem Kernel.effAt_cases {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff}
    {o : Option (Kernel.FootBuf × Option Kernel.FootScalar)}
    (h : Kernel.effAt P fn fuel maps ctx gs x = some o) :
    Kernel.effAcc P fn fuel maps ctx gs x = some o ∨
      ∃ e, o = some (e, none) ∧ Kernel.baseEff P fn fuel ctx x = some e := by
  unfold Kernel.effAt at h
  split at h
  · rename_i o' ho
    obtain rfl := Option.some.inj h
    exact .inl ho
  · obtain ⟨e, he, rfl⟩ := Option.map_eq_some_iff.1 h
    exact .inr ⟨e, rfl, he⟩

/-- **An effect `Kernel.effAt` reads as no access is one `Kernel.effAcc` reads so**: an access at
a buffer's base is an access. -/
theorem Kernel.effAt_none {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff}
    (h : Kernel.effAt P fn fuel maps ctx gs x = some none) :
    Kernel.effAcc P fn fuel maps ctx gs x = some none := by
  rcases Kernel.effAt_cases h with h | ⟨_, h0, -⟩
  · exact h
  · simp at h0

/-- **What an access at a buffer's base is made of**: for every access `e` that `Kernel.baseAcc`
reads at a store (`st`) or a load, with `!invariant.load` flag `inv`, of type `t` in space `sp`
at alignment `al` through `p`: the alignment is some `a` dividing `t`'s positive stored size, the
space is 0 or 1 with 64-bit pointers, `t` is a data type, `Kernel.bufParam` reads `p` as a
parameter `i`, and `e` is `i`'s buffer of one element, read for a load and written for a store,
in space `sp`, with no partner. -/
theorem Kernel.baseAcc_some {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {st inv : Bool} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal} {e : Kernel.FootBuf}
    (h : Kernel.baseAcc P fn fuel ctx st inv t sp al p = some e) :
    ∃ a i, al = some a ∧ (sp = 0 ∨ sp = 1) ∧ (P.layout.ptr sp).1 = 64 ∧
      0 < P.layout.stored t ∧ Kernel.dataTy t = true ∧ P.layout.stored t % a = 0 ∧
      Kernel.bufParam P.layout fn fuel ctx p = some i ∧
      e = ⟨i, .mul (.const 1) (.const (P.layout.stored t)), a, !st, st, sp, inv, none⟩ := by
  unfold Kernel.baseAcc at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.guard_eq_some',
    Option.some.injEq] at h
  obtain ⟨a, ha, -, hsp, -, h0, -, hdt, -, hal, i, hi, rfl⟩ := h
  exact ⟨a, i, ha, hsp.1, hsp.2, h0, hdt, hal, hi, rfl⟩

/-- **An effect read at a buffer's base is a plain load or store there**: for every program `P`,
kernel `fn`, fuel, context `ctx` and effect `x` that `Kernel.baseEff` reads as `e`, `x` is a load
at a plain load statement whose access at the base `Kernel.baseAcc` gives with the statement's
`!invariant.load` flag, or a store at a plain store statement whose access it gives as a
write. -/
theorem Kernel.baseEff_acc {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {x : SEff} {e : Kernel.FootBuf} (h : Kernel.baseEff P fn fuel ctx x = some e) :
    (∃ lbl pc p d t sp o al md, x = .load lbl pc p ∧
      fn.stmtAt lbl pc = some ⟨d, .load false t (.mk (.ptr sp) o) al, md⟩ ∧
      Kernel.baseAcc P fn fuel ctx false (md.any (·.1 == "invariant.load")) t sp al p =
        some e) ∨
    ∃ lbl pc v p d t tv sp o al md, x = .store lbl pc v p ∧
      fn.stmtAt lbl pc = some ⟨d, .store false ⟨t, tv⟩ (.mk (.ptr sp) o) al, md⟩ ∧
      Kernel.baseAcc P fn fuel ctx true false t sp al p = some e := by
  unfold Kernel.baseEff at h
  split at h
  · rename_i lbl pc p
    split at h
    · rename_i d t sp o al md hs
      exact .inl ⟨lbl, pc, p, d, t, sp, o, al, md, rfl, hs, h⟩
    · cases h
  · rename_i lbl pc v p
    split at h
    · rename_i d t tv sp o al md hs
      exact .inr ⟨lbl, pc, v, p, d, t, tv, sp, o, al, md, rfl, hs, h⟩
    · cases h
  · cases h

/-- **An effect at a buffer's base is one `Kernel.effBase` reads**: for every program `P`, kernel
`fn`, fuel, context `ctx` and effect `x` that `Kernel.baseEff` reads as an access `e`,
`Kernel.effBase` holds of `x` at `P`'s layout and `e`'s parameter. -/
theorem Kernel.baseEff_base {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {x : SEff} {e : Kernel.FootBuf} (h : Kernel.baseEff P fn fuel ctx x = some e) :
    Kernel.effBase P.layout fn fuel ctx e.param x = true := by
  rcases Kernel.baseEff_acc h with ⟨_, _, p, _, _, _, _, _, _, rfl, -, ha⟩ |
    ⟨_, _, _, p, _, _, _, _, _, _, _, rfl, -, ha⟩ <;>
  · obtain ⟨_, i, -, -, -, -, -, -, hi, rfl⟩ := Kernel.baseAcc_some ha
    simp [Kernel.effBase, hi]

/-- **A path has an effect at a buffer's base at each block's**: for every layout, kernel, fuel,
parameter `i`, summaries `pre` before the path, split `ps₀ ++ (l, ds, S) :: rest` of it and
effect `x` of `S` that `Kernel.effBase` reads at `i` in the context of `S` and the blocks of
`ps₀`, the latest first, then `pre`, `Kernel.pathBase` holds of the path at `i`. -/
theorem Kernel.pathBase_at {lay : Layout} {fn : Func} {fuel : Nat} {i : Nat} {l : Nat}
    {ds : List Cond} {S : Summary} {rest : List (Nat × List Cond × Summary)} {x : SEff}
    (hx : x ∈ S.effs) :
    ∀ {pre : List Summary} {ps₀ : List (Nat × List Cond × Summary)},
      Kernel.effBase lay fn fuel (S :: ((ps₀.map (·.2.2)).reverse ++ pre)) i x = true →
      Kernel.pathBase lay fn fuel i pre (ps₀ ++ (l, ds, S) :: rest) = true
  | pre, [], h => by
    simp only [List.map_nil, List.reverse_nil, List.nil_append] at h
    simp only [List.nil_append, Kernel.pathBase, Bool.or_eq_true, List.any_eq_true]
    exact .inl ⟨x, hx, h⟩
  | pre, (l₀, ds₀, S₀) :: ps₀, h => by
    simp only [List.cons_append, Kernel.pathBase, Bool.or_eq_true]
    refine .inr (Kernel.pathBase_at hx ?_)
    simpa only [List.map_cons, List.reverse_cons, List.append_assoc, List.singleton_append]
      using h

/-- **An effect's scalar is bounded below its sign bit, at an index or at a base**: for every
effect whose access `Kernel.effAt` reads as a buffer's with a scalar, `Kernel.effAcc_bound`: an
access at a buffer's base has no scalar. -/
theorem Kernel.effAt_bound {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff} {e : Kernel.FootBuf} {s : Kernel.FootScalar}
    (h : Kernel.effAt P fn fuel maps ctx gs x = some (some (e, some s))) :
    s.bound ≤ 2 ^ (s.width - 1) := by
  rcases Kernel.effAt_cases h with h | ⟨_, h0, -⟩
  · exact Kernel.effAcc_bound h
  · simp at h0

/-- **Each result of a `mapM` in `Option` is a result of one element**: for every function `f`
to `Option`, list `l` and list `bs` that `l.mapM f` gives, every `b` of `bs` is `f a` for an
`a` of `l`. -/
theorem Kernel.mem_of_mapM {α β : Type} {f : α → Option β} {l : List α} {bs : List β}
    (h : l.mapM f = some bs) : ∀ b ∈ bs, ∃ a ∈ l, f a = some b := by
  have h2 := List.mapM_eq_some_iff_forall₂.1 h
  clear h
  induction h2 with
  | nil => intro b hb; cases hb
  | cons hab _ ih =>
    intro b hb
    rcases List.mem_cons.1 hb with rfl | hb
    · exact ⟨_, List.mem_cons_self, hab⟩
    · obtain ⟨a, ha, hr⟩ := ih b hb
      exact ⟨a, List.mem_cons_of_mem _ ha, hr⟩

/-- **A path's accesses are its effects'**: for every program, kernel, fuel, summaries before,
conditions and path whose accesses `accs` `Kernel.pathAccs` reads, each access of `accs` is the
one `Kernel.effAt` reads at some context, guards and effect (the conclusion does not say that
the effect is one of a block of the path, nor that the context is the path's). -/
theorem Kernel.pathAccs_mem {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} :
    ∀ {pre : List Summary} {gs : List (List Summary × SVal × Bool)}
      {ps : List (Nat × List Cond × Summary)}
        {accs : List (Kernel.FootBuf × Option Kernel.FootScalar)},
      Kernel.pathAccs P fn fuel maps pre gs ps = some accs →
      ∀ a ∈ accs, ∃ ctx gs' x, Kernel.effAt P fn fuel maps ctx gs' x = some (some a)
  | _, _, [], _, h => by
    rw [Kernel.pathAccs] at h
    cases h
    simp
  | pre, gs, (l, ds, S) :: rest, accs, h => by
    rw [Kernel.pathAccs] at h
    split_ifs at h with hc
    · obtain ⟨here, hh, h⟩ := Option.bind_eq_some_iff.1 h
      obtain ⟨more, hm, h⟩ := Option.bind_eq_some_iff.1 h
      cases h
      intro a ha
      rcases List.mem_append.1 ha with ha | ha
      · rw [List.mem_filterMap] at ha
        obtain ⟨o, ho, rfl⟩ := ha
        obtain ⟨x, -, hx⟩ := Kernel.mem_of_mapM hh _ ho
        exact ⟨_, _, x, hx⟩
      · exact Kernel.pathAccs_mem hm a ha

/-- **A path's scalars are bounded below their sign bits**: for every program, kernel, fuel,
summaries before, conditions and path whose accesses `Kernel.pathAccs` reads, each access's
scalar `s` (an access of a literal count has none) has bound at most `2 ^ (w - 1)` at its width
`w`, by `Kernel.effAt_bound` at the effect each access is read at (`Kernel.pathAccs_mem`). -/
theorem Kernel.pathAccs_bound {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} :
    ∀ {pre : List Summary} {gs : List (List Summary × SVal × Bool)}
      {ps : List (Nat × List Cond × Summary)}
        {accs : List (Kernel.FootBuf × Option Kernel.FootScalar)},
      Kernel.pathAccs P fn fuel maps pre gs ps = some accs →
      ∀ a ∈ accs, ∀ s, a.2 = some s → s.bound ≤ 2 ^ (s.width - 1) := by
  rintro _ _ _ _ h ⟨e, s⟩ ha s' hs
  cases hs
  obtain ⟨_, _, _, hx⟩ := Kernel.pathAccs_mem h _ ha
  exact Kernel.effAt_bound hx

/-- **A footprint's scalars are bounded below their sign bits**: for every program `P`, kernel
`fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives, every scalar of `F`
has bound at most `2 ^ (w - 1)` at its width `w`: its scalars are its paths' accesses' and its
bitwise partners' and its product counts' parameters (`Kernel.footOf_parts`,
`Kernel.pathAccs_bound`, `Kernel.bitScalars_bound`, `Kernel.prodScalars_bound`). So a scalar's
argument below its bound (`Kernel.Foot.Pre`'s field `scalars`) is below its sign bit, the premise
on the count of `Kernel.guardCount_lt`. -/
theorem Kernel.footOf_bound {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) : ∀ s ∈ F.scalars, s.bound ≤ 2 ^ (s.width - 1) := by
  obtain ⟨accs, h1, -, h3, -⟩ := Kernel.footOf_parts hF
  intro s hs
  rw [h3, List.mem_append, List.mem_append] at hs
  rcases hs with (hs | hs) | hs
  rotate_left
  · exact Kernel.bitScalars_bound hs
  · exact Kernel.prodScalars_bound hs
  rw [List.mem_eraseDups, List.mem_filterMap] at hs
  obtain ⟨a, ha, has⟩ := hs
  obtain ⟨xs, hxs, ha'⟩ := List.mem_flatten.1 ha
  obtain ⟨p, -, hp⟩ := Kernel.mem_of_mapM h1 xs hxs
  exact Kernel.pathAccs_bound hp a ha' s has

/-- **A guard taken at its value bounds the value its operand has by its count's argument**, for
every program `P`, kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives,
arguments `args` and memory `m` of its caller's side (`Kernel.Foot.Pre`), number `i`, and the
operand `y`, key `k`, condition `c`, value `pol`, path and prefixes of `Kernel.guardCount_val_lt`,
with `y`'s every value at the entry valuation of its block the word of `i` below its sign bit and
`c` being `pol` (`Val.ofBool pol`) at the entry valuation of its block: if the guard's count `q` of
width `w` is a scalar of `F` and in `V` the register of every scalar's parameter holds the
scalar's argument (`Kernel.Foot.Pre.scalar_regs`, the start frame's), then `i` is below `q`'s
argument (`Kernel.wordArg`). The argument is below the scalar's bound (`Kernel.Foot.Pre`'s field
`scalars`), so below its sign bit (`Kernel.footOf_bound`). At an operand `Kernel.isGidxAny` reads
as the global index, `i` is thread `n`'s cell (`Kernel.cellOf`, `Kernel.isGidxAny_eval` at a launch
of `F`'s launch test and a valuation of `P`, `fn` and `n`'s environment); at one `Kernel.offOf`
reads with the offset `c'`, the cell plus `c'` (`Kernel.offOf_eval`). It is the premise on the
index of `Kernel.Foot.Pre.gep_eq`. -/
theorem Kernel.Foot.Pre.guard_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    {args : List Val} {m : Mem} (hF : Kernel.footOf P fn paths = some F)
    (hPre : F.Pre fn P.layout args m) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps) {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k) {i : Nat}
    (hy : ∀ u, y.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
        ∃ W, i < 2 ^ (W - 1) ∧ u = .bits W (BitVec.ofNat W i))
    {c : SVal} {pol : Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    {b : Nat} (hs : (⟨q, w, b⟩ : Kernel.FootScalar) ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    i < Kernel.wordArg args q := by
  obtain ⟨v, hv, hvb⟩ : ∃ v : BitVec w, args[q]? = some (.bits w v) ∧ v.toNat < b :=
    hPre.scalars _ hs
  have hb : v.toNat < 2 ^ (w - 1) := Nat.lt_of_lt_of_le hvb (Kernel.footOf_bound hF _ hs)
  have h := Kernel.guardCount_val_lt hx h₁ h₂ hky hy hg hc (cv := v)
    (fun r hq => by
      obtain ⟨v', hv', -, hreg⟩ := hr _ hs r hq
      rw [hv] at hv'
      cases hv'
      exact hreg) hb
  simp only [Kernel.wordArg, hv]
  exact h

-- `Kernel.Foot.Pre.guard_lt`'s 1c947a05 form, at the operand `Kernel.isGidxAny` reads as the
-- global index: the cell's word below its sign bit (`Kernel.isGidxAny_eval`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {n : Nat} (hF : Kernel.footOf P fn paths = some F)
    (hL : F.launch L = true) (hPre : F.Pre fn P.layout args m)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    {b : Nat} (hs : (⟨q, w, b⟩ : Kernel.FootScalar) ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    Kernel.cellOf fn L n < Kernel.wordArg args q :=
  Kernel.Foot.Pre.guard_lt (i := Kernel.cellOf fn L n) hF hPre hx h₁ h₂ hky
    (fun _ hu => Kernel.isGidxAny_eval hF hL hn (Kernel.noPhi_prefix hx h₂) hy hP hfn hE hu)
    hg hc hs hr


-- `Kernel.Foot.Pre.guard_lt`'s 7059b5af form: the 64-bit global index (`Kernel.isGidx`) and the
-- thread's number, which is at most its cell (`Kernel.Foot.le_cell`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {n : Nat} (hF : Kernel.footOf P fn paths = some F)
    (hL : F.launch L = true) (hPre : F.Pre fn P.layout args m)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    {b : Nat} (hs : (⟨q, w, b⟩ : Kernel.FootScalar) ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    n < Kernel.wordArg args q :=
  lt_of_le_of_lt (Kernel.Foot.le_cell hF hL n)
    (Kernel.Foot.Pre.guard_lt (i := Kernel.cellOf fn L n) hF hPre hx h₁ h₂ hky
      (fun _ hu => Kernel.isGidxAny_eval hF hL hn (Kernel.noPhi_prefix hx h₂)
        (Bool.or_eq_true_iff.2 (.inl hy)) hP hfn hE hu) hg hc hs hr)

/-- **An `icmp` word is the `i1` of its bit 0**: for every layout, memory, predicate, type and
operands, a word `b` that `icmpV` gives (`Val.ofBool` of the comparison, the one word it gives) is
`Val.ofBool` of `b`'s bit 0. -/
theorem Kernel.icmpV_lsb {l : Layout} {m : Mem} {p : ICmp} {t : Ty} {x y : Val} {w : Nat}
    {b : BitVec w} (h : icmpV l m p t x y = .ok (.bits w b)) :
    Val.bits w b = Val.ofBool (b.getLsbD 0) := by
  have hof : ∀ z : Bool, Val.ofBool z = .bits w b → Val.bits w b = Val.ofBool (b.getLsbD 0) := by
    intro z hz
    simp only [Val.ofBool] at hz
    cases hz
    cases z <;> rfl
  unfold icmpV lanes2 at h
  split at h
  · split at h
    · simp only [Functor.map, Except.map] at h
      split at h <;> cases h
    · cases h
  · dsimp only [strict2] at h
    split at h
    · cases h
    · cases h
    · cases h
    · cases h
    · split at h
      · split at h
        · exact hof _ (Except.ok.inj h)
        · cases h
      · simp only [bind, Except.bind, pure, Except.pure] at h
        split at h
        · cases h
        · split at h
          · cases h
          · exact hof _ (Except.ok.inj h)
      · cases h


/-- **The condition an exit takes to its destination has bit 0 its value there**: for every exit
`x`, block `n`, condition `c` and value `pol` that `Kernel.taken x (some n)` gives (a branch or
`phi` exit whose two destinations differ, one of them `n`: `pol` is true for the true destination,
false for the false one), if `x` goes to `n` at a valuation and node values (`Exit.dest`), then `c`
evaluates there to a word whose bit 0 is `pol`: a set bit 0 goes to the true destination, a clear
one to the false. -/
theorem Kernel.taken_dest {x : Exit} {n : Nat} {c : SVal} {pol : Bool} {V : Valuation}
    {vs : List (Except Fault Val)} (ht : Kernel.taken x (some n) = some (c, pol))
    (hd : x.dest V vs = some n) :
    ∃ w b, c.eval V vs = .ok (.bits w b) ∧ b.getLsbD 0 = pol := by
  cases x with
  | cond c' d e =>
    simp only [Kernel.taken] at ht
    split at ht
    · rename_i hnd
      cases ht
      simp only [Exit.dest, Exit.target] at hd
      split at hd
      · rename_i w b hc
        refine ⟨w, b, hc, ?_⟩
        by_contra hl
        simp only [Bool.not_eq_true] at hl
        simp only [hl, Bool.false_eq_true, ↓reduceIte, Option.some.injEq] at hd
        omega
      · cases hd
    · split at ht
      · rename_i hne
        cases ht
        simp only [Exit.dest, Exit.target] at hd
        split at hd
        · rename_i w b hc
          refine ⟨w, b, hc, ?_⟩
          by_contra hl
          simp only [Bool.not_eq_false] at hl
          simp only [hl, ↓reduceIte, Option.some.injEq] at hd
          omega
        · cases hd
      · cases ht
  | phi c' d e =>
    simp only [Kernel.taken] at ht
    split at ht
    · rename_i hnd
      cases ht
      simp only [Exit.dest] at hd
      split at hd
      · rename_i w b hc
        refine ⟨w, b, hc, ?_⟩
        by_contra hl
        simp only [Bool.not_eq_true] at hl
        simp only [hl, Bool.false_eq_true, ↓reduceIte, Option.some.injEq] at hd
        omega
      · cases hd
    · split at ht
      · rename_i hne
        cases ht
        simp only [Exit.dest] at hd
        split at hd
        · rename_i w b hc
          refine ⟨w, b, hc, ?_⟩
          by_contra hl
          simp only [Bool.not_eq_false] at hl
          simp only [hl, ↓reduceIte, Option.some.injEq] at hd
          omega
        · cases hd
      · cases ht
  | br d => simp [Kernel.taken] at ht
  | ret => simp [Kernel.taken] at ht

/-- **An `icmp` condition is the `i1` of its bit 0**, along a path whose blocks exit without
`phi`s: for a condition `c` of the last block of `(l, ds, S) :: ps` whose node is an `icmp`
(`Kernel.nodeOf`, any predicate and operands), and every value `pol`, if `c` evaluates at that
block's entry valuation and node values (`Valuation.lastWith false`) to a word whose bit 0 is
`pol`, it evaluates to `Val.ofBool pol` (`Kernel.nodeOf_lastWith`, `Kernel.icmpV_lsb`). -/
theorem Kernel.icmp_pol {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    {c : SVal} {ctx₁ : List Summary} {p : ICmp} {w₁ : Nat} {x y : SVal}
    (hnd : Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse c =
      some (ctx₁, .icmp p w₁ x y))
    {w₀ : Nat} {b₀ : BitVec w₀}
    (hc : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (.bits w₀ b₀))
    {pol : Bool} (hl : b₀.getLsbD 0 = pol) :
    c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (Val.ofBool pol) := by
  obtain ⟨qs₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx hnd hc
  obtain ⟨xv, bv, -, -, hcmp⟩ := SNode.eval_icmp_ok hv₁
  rw [hc, Kernel.icmpV_lsb hcmp, hl]

/-- **A guard's condition is the `i1` of its bit 0**, along a path whose blocks exit without
`phi`s: for a condition `c` of the last block of `(l, ds, S) :: ps` and a value `pol` that
`Kernel.guardCount` reads (an `icmp`), if `c` evaluates at that block's entry valuation and node
values (`Valuation.lastWith false`) to a word whose bit 0 is `pol`, it evaluates to
`Val.ofBool pol` (`Kernel.icmp_pol`): the premise on the condition of `Kernel.guardCount_lt`. -/
theorem Kernel.guardCount_true {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    {k : Nat ⊕ (Nat × SVal)} {c : SVal} {pol : Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    {w₀ : Nat} {b₀ : BitVec w₀}
    (hc : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (.bits w₀ b₀))
    (hl : b₀.getLsbD 0 = pol) :
    c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (Val.ofBool pol) := by
  unfold Kernel.guardCount at hg
  dsimp only at hg
  split at hg
  · rename_i hnd
    exact Kernel.icmp_pol hx hnd hc hl
  · cases hg

/-- **A guard on the path a run takes bounds the value its operand has by its count's argument**:
for the footprint, caller, path, prefixes, operand, number `i`, key and guard of
`Kernel.Foot.Pre.guard_lt`, if the guard's condition and value `c` are the ones the last block
of `(l, ds, S) :: ps₁` takes to block `l'` (`Kernel.taken`: true to its true destination, false to
its false one) and that block's exit goes to `l'` at its entry valuation (`Exit.dest`, the step of
a run that follows the path there), then `i` is below the count's argument: the condition has bit
0 its value (`Kernel.taken_dest`), so is that value (`Kernel.guardCount_true`). At the access's
own guard of an index plus an offset (tests/triton/vadd_b1024.ll's `icmp slt i32 %12, %3`, `%12`
the index plus 128, `Kernel.offOf`), `i` is the cell plus the offset (`Kernel.offOf_eval`). -/
theorem Kernel.Foot.Pre.taken_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    {args : List Val} {m : Mem} (hF : Kernel.footOf P fn paths = some F)
    (hPre : F.Pre fn P.layout args m) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps) {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k) {i : Nat}
    (hy : ∀ u, y.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
        ∃ W, i < 2 ^ (W - 1) ∧ u = .bits W (BitVec.ofNat W i))
    {c : SVal × Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (q, w))
    {l' : Nat} (ht : Kernel.taken (V.lastWith false l S ps₁).2.2.exit (some l') = some c)
    (hd : (V.lastWith false l S ps₁).2.2.exit.dest (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) = some l')
    {b : Nat} (hs : (⟨q, w, b⟩ : Kernel.FootScalar) ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    i < Kernel.wordArg args q := by
  obtain ⟨c, pol⟩ := c
  obtain ⟨w₀, b₀, hc, hl⟩ := Kernel.taken_dest ht hd
  exact Kernel.Foot.Pre.guard_lt hF hPre hx h₁ h₂ hky hy hg
    (Kernel.guardCount_true (Kernel.noPhi_prefix hx h₁) hg hc hl) hs hr

-- `Kernel.Foot.Pre.taken_lt`'s 1c947a05 form, at the operand `Kernel.isGidxAny` reads as the
-- global index: the cell's word below its sign bit (`Kernel.isGidxAny_eval`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {n : Nat} (hF : Kernel.footOf P fn paths = some F)
    (hL : F.launch L = true) (hPre : F.Pre fn P.layout args m)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal × Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (q, w))
    {l' : Nat} (ht : Kernel.taken (V.lastWith false l S ps₁).2.2.exit (some l') = some c)
    (hd : (V.lastWith false l S ps₁).2.2.exit.dest (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) = some l')
    {b : Nat} (hs : (⟨q, w, b⟩ : Kernel.FootScalar) ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    Kernel.cellOf fn L n < Kernel.wordArg args q :=
  Kernel.Foot.Pre.taken_lt (i := Kernel.cellOf fn L n) hF hPre hx h₁ h₂ hky
    (fun _ hu => Kernel.isGidxAny_eval hF hL hn (Kernel.noPhi_prefix hx h₂) hy hP hfn hE hu)
    hg ht hd hs hr


-- `Kernel.Foot.Pre.taken_lt`'s 7059b5af form: the 64-bit global index (`Kernel.isGidx`) and the
-- thread's number, which is at most its cell (`Kernel.Foot.le_cell`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {n : Nat} (hF : Kernel.footOf P fn paths = some F)
    (hL : F.launch L = true) (hPre : F.Pre fn P.layout args m)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal × Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (q, w))
    {l' : Nat} (ht : Kernel.taken (V.lastWith false l S ps₁).2.2.exit (some l') = some c)
    (hd : (V.lastWith false l S ps₁).2.2.exit.dest (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) = some l')
    {b : Nat} (hs : (⟨q, w, b⟩ : Kernel.FootScalar) ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    n < Kernel.wordArg args q :=
  lt_of_le_of_lt (Kernel.Foot.le_cell hF hL n)
    (Kernel.Foot.Pre.taken_lt (i := Kernel.cellOf fn L n) hF hPre hx h₁ h₂ hky
      (fun _ hu => Kernel.isGidxAny_eval hF hL hn (Kernel.noPhi_prefix hx h₂)
        (Bool.or_eq_true_iff.2 (.inl hy)) hP hfn hE hu) hg ht hd hs hr)

/-- **A guard that holds bounds the value its operand has by its count term**: for every
program `P`, kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives,
arguments and memory of `F.Pre`, valuation `V`, path `(l, ds, S) :: ps` whose blocks exit without
`phi`s, prefixes `ps₁` and `ps₂` of `ps`, operand `y` of the last block of `(l, ds, S) :: ps₂` with
key `k` (`Kernel.keyOf`) each of whose values is the word of `i` below its sign bit, and condition
`c` taken at `pol` in the context of the last block of `(l, ds, S) :: ps₁` that
`Kernel.guardBound` reads at key `k` and truncation width `tw` as the count term `cnt` with scalar
`s`, a scalar of `F` when there is one: if `c` evaluates at that block's entry valuation to a word
whose bit 0 is `pol` (the form `Kernel.guardsTo_hg` gives a path's guards and
`Kernel.andParts_bits` their conjuncts), `i` is below `cnt`'s value at the arguments, and that
value is at most `2 ^ (t - 1)` for a truncation to `t` bits. For the sign extension of a word
parameter `q` (`Kernel.guardCount`), `cnt` is `.word q` (`Kernel.Foot.Pre.guard_lt`,
`Kernel.guardCount_true`), and the argument is below the scalar's bound `Kernel.countBound`
(`Kernel.Foot.Pre`'s field `scalars`, `Kernel.countBound_lt`); for a literal `b`
(`Kernel.guardConst`), `cnt` is `.const b`, by `Kernel.guardConst_lt` with the condition its value
(`Kernel.icmp_pol`). -/
theorem Kernel.Foot.Pre.bits_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    {args : List Val} {m : Mem} (hF : Kernel.footOf P fn paths = some F)
    (hPre : F.Pre fn P.layout args m) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps) {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k) {i : Nat}
    (hy : ∀ u, y.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
        ∃ W, i < 2 ^ (W - 1) ∧ u = .bits W (BitVec.ofNat W i))
    {c : SVal} {pol : Bool} {tw : Option Nat} {cnt : Kernel.Extent}
    {s : Option Kernel.FootScalar}
    (hg : Kernel.guardBound fn fuel tw k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (cnt, s))
    {w₀ : Nat} {b₀ : BitVec w₀}
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (.bits w₀ b₀)) (hl : b₀.getLsbD 0 = pol)
    (hs : ∀ s', s = some s' → s' ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    i < cnt.eval args ∧ ∀ t, tw = some t → cnt.eval args ≤ 2 ^ (t - 1) := by
  rcases Kernel.guardBound_some hg with ⟨q, w, hq, rfl, rfl⟩ | ⟨-, b, hb, rfl, rfl⟩
  · have hsF := hs _ rfl
    obtain ⟨v, hv, hvb⟩ : ∃ v : BitVec w, args[q]? = some (.bits w v) ∧
        v.toNat < Kernel.countBound w tw := hPre.scalars _ hsF
    refine ⟨Kernel.Foot.Pre.guard_lt hF hPre hx h₁ h₂ hky hy hq
      (Kernel.guardCount_true (Kernel.noPhi_prefix hx h₁) hq hc hl) hsF hr, fun t htw => ?_⟩
    simp only [Kernel.Extent.eval, Kernel.wordArg, hv]
    exact (Kernel.countBound_lt hvb).2 t htw
  · have hb' := hb
    unfold Kernel.guardConst at hb'
    dsimp only at hb'
    split at hb'
    · rename_i hnd
      exact Kernel.guardConst_lt hx h₁ h₂ hky hy hb
        (Kernel.icmp_pol (Kernel.noPhi_prefix hx h₁) hnd hc hl)
    · cases hb'

/-- **A guard on the path a run takes bounds the value its operand has by its count term**: for
the footprint, caller, path, prefixes, operand, number `i`, key, block `l'` and run of
`Kernel.Foot.Pre.taken_lt`, a condition and value `c` taken to `l'` that `Kernel.guardBound` reads
at key `k` and truncation width `tw` as the count term `cnt` with scalar `s`, a scalar of `F`
when there is one: `i` is below `cnt`'s value at the arguments (`Kernel.Extent.eval`), and that
value is at most `2 ^ (t - 1)` for a truncation to `t` bits. For the sign extension of a word
parameter `q` (`Kernel.guardCount`), `cnt` is `.word q`, by `Kernel.Foot.Pre.taken_lt`, and the
argument is below the scalar's bound `Kernel.countBound` (`Kernel.Foot.Pre`'s field `scalars`,
`Kernel.countBound_lt`); for a literal `b` (`Kernel.guardConst`), `cnt` is `.const b`, by
`Kernel.guardConst_lt` with the condition its value (`Kernel.taken_dest`,
`Kernel.icmp_pol`). -/
theorem Kernel.Foot.Pre.bound_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    {args : List Val} {m : Mem} (hF : Kernel.footOf P fn paths = some F)
    (hPre : F.Pre fn P.layout args m) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps) {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k) {i : Nat}
    (hy : ∀ u, y.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
        ∃ W, i < 2 ^ (W - 1) ∧ u = .bits W (BitVec.ofNat W i))
    {c : SVal × Bool} {tw : Option Nat} {cnt : Kernel.Extent} {s : Option Kernel.FootScalar}
    (hg : Kernel.guardBound fn fuel tw k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (cnt, s))
    {l' : Nat} (ht : Kernel.taken (V.lastWith false l S ps₁).2.2.exit (some l') = some c)
    (hd : (V.lastWith false l S ps₁).2.2.exit.dest (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) = some l')
    (hs : ∀ s', s = some s' → s' ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    i < cnt.eval args ∧ ∀ t, tw = some t → cnt.eval args ≤ 2 ^ (t - 1) := by
  obtain ⟨c, pol⟩ := c
  rcases Kernel.guardBound_some hg with ⟨q, w, hq, rfl, rfl⟩ | ⟨-, b, hb, rfl, rfl⟩
  · have hsF := hs _ rfl
    obtain ⟨v, hv, hvb⟩ : ∃ v : BitVec w, args[q]? = some (.bits w v) ∧
        v.toNat < Kernel.countBound w tw := hPre.scalars _ hsF
    refine ⟨Kernel.Foot.Pre.taken_lt hF hPre hx h₁ h₂ hky hy hq ht hd hsF hr, fun t htw => ?_⟩
    simp only [Kernel.Extent.eval, Kernel.wordArg, hv]
    exact (Kernel.countBound_lt hvb).2 t htw
  · obtain ⟨w₀, b₀, hc, hl⟩ := Kernel.taken_dest ht hd
    have hb' := hb
    unfold Kernel.guardConst at hb'
    dsimp only at hb'
    split at hb'
    · rename_i hnd
      exact Kernel.guardConst_lt hx h₁ h₂ hky hy hb
        (Kernel.icmp_pol (Kernel.noPhi_prefix hx h₁) hnd hc hl)
    · cases hb'

-- `Kernel.Foot.Pre.bound_lt`'s 1c947a05 form, at the operand `Kernel.isGidxAny` reads as the
-- global index: the cell's word below its sign bit (`Kernel.isGidxAny_eval`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {n : Nat} (hF : Kernel.footOf P fn paths = some F)
    (hL : F.launch L = true) (hPre : F.Pre fn P.layout args m)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal × Bool} {tw : Option Nat} {cnt : Kernel.Extent} {s : Option Kernel.FootScalar}
    (hg : Kernel.guardBound fn fuel tw k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (cnt, s))
    {l' : Nat} (ht : Kernel.taken (V.lastWith false l S ps₁).2.2.exit (some l') = some c)
    (hd : (V.lastWith false l S ps₁).2.2.exit.dest (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) = some l')
    (hs : ∀ s', s = some s' → s' ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    Kernel.cellOf fn L n < cnt.eval args ∧ ∀ t, tw = some t → cnt.eval args ≤ 2 ^ (t - 1) :=
  Kernel.Foot.Pre.bound_lt (i := Kernel.cellOf fn L n) hF hPre hx h₁ h₂ hky
    (fun _ hu => Kernel.isGidxAny_eval hF hL hn (Kernel.noPhi_prefix hx h₂) hy hP hfn hE hu)
    hg ht hd hs hr


-- `Kernel.Foot.Pre.bound_lt`'s 7059b5af form: the 64-bit global index (`Kernel.isGidx`) and the
-- thread's number, which is at most its cell (`Kernel.Foot.le_cell`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {n : Nat} (hF : Kernel.footOf P fn paths = some F)
    (hL : F.launch L = true) (hPre : F.Pre fn P.layout args m)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal × Bool} {tw : Option Nat} {cnt : Kernel.Extent} {s : Option Kernel.FootScalar}
    (hg : Kernel.guardBound fn fuel tw k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (cnt, s))
    {l' : Nat} (ht : Kernel.taken (V.lastWith false l S ps₁).2.2.exit (some l') = some c)
    (hd : (V.lastWith false l S ps₁).2.2.exit.dest (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) = some l')
    (hs : ∀ s', s = some s' → s' ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    n < cnt.eval args ∧ ∀ t, tw = some t → cnt.eval args ≤ 2 ^ (t - 1) :=
  (Kernel.Foot.Pre.bound_lt (i := Kernel.cellOf fn L n) hF hPre hx h₁ h₂ hky
      (fun _ hu => Kernel.isGidxAny_eval hF hL hn (Kernel.noPhi_prefix hx h₂)
        (Bool.or_eq_true_iff.2 (.inl hy)) hP hfn hE hu) hg ht hd hs hr).imp_left
    (lt_of_le_of_lt (Kernel.Foot.le_cell hF hL n))

/-- **A product guard on the path a run takes bounds the thread's cell by the product**: for the
footprint, launch, thread, path, prefixes, operand, key, block `l'` and run of
`Kernel.Foot.Pre.bound_lt`, a condition and value `c` taken to `l'` that `Kernel.guardProd` reads
at key `k` as a comparison with the product of the word parameters `qs` of width `w₀`: if for
each of `qs` its argument is a word of `w₀` bits that the registers naming it hold in `V`
(`Kernel.Foot.Pre.prod_regs` at the start's frame), thread `n`'s cell (`Kernel.cellOf`) is below
the product extent's value at the arguments (`Kernel.prodExt`): `Kernel.guardProd_lt`, with the
condition its value (`Kernel.taken_dest`, `Kernel.icmp_pol`). No premise bounds the product. -/
theorem Kernel.guardProd_taken_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {n : Nat} (hF : Kernel.footOf P fn paths = some F)
    (hL : F.launch L = true) (hn : n < volume L.grid * volume L.block) {fuel : Nat}
    {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal × Bool} {qs : List Nat} {w₀ : Nat}
    (hg : Kernel.guardProd fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (qs, w₀))
    {l' : Nat} (ht : Kernel.taken (V.lastWith false l S ps₁).2.2.exit (some l') = some c)
    (hd : (V.lastWith false l S ps₁).2.2.exit.dest (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) = some l')
    (hr : ∀ q ∈ qs, ∃ v : BitVec w₀, args[q]? = some (.bits w₀ v) ∧
      ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w₀ v)) :
    Kernel.cellOf fn L n < (Kernel.prodExt qs).eval args := by
  obtain ⟨c, pol⟩ := c
  have hx₁ : ∀ b ∈ (l, ds, S) :: ps₁, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (h₁.subset h))
  obtain ⟨w₁, b₁, hc, hl⟩ := Kernel.taken_dest ht hd
  have hg' := hg
  unfold Kernel.guardProd at hg'
  dsimp only at hg'
  split at hg'
  · rename_i hnd
    exact Kernel.guardProd_lt hF hL hn hx h₁ h₂ hP hfn hE hy hky hg
      (Kernel.icmp_pol hx₁ hnd hc hl) hr
  · cases hg'

/-- **An effect's access, its pointer's index's key and a guard of its context bounding it**:
for every effect `x` whose access `Kernel.effAcc` reads as a buffer's (`some (some (e, s))`),
`x` is a `load` or a `store` of statement `pc` of block `lbl` through a pointer `p`, `p` is a
`getelementptr` node (of statement `gpc` of block `glbl`, in the context `ctx₁`,
`Kernel.nodeOf`), and either its index has key `k` (`Kernel.indexKey`, with truncation width
`tw`) and a guard `g` of `gs` or a conjunct of one (`Kernel.guardParts`) bounds the key `k` by a
count term with scalar `s`
(`Kernel.guardBound`), or `s` is none and `e` is not written (a read at a bounded index,
`Kernel.idxUbMaps`), or `e` has a partner `q` and a guard or conjunct of `gs` (`Kernel.guardParts`)
bounds some key by a count term with scalar `s` with no truncation (a load or store at a partner
cell, `Kernel.xorCnt_some`), or the index has key `k` with no truncation, `s` is none and
`Kernel.guardProd` reads a guard `g` of `gs` at `k` as a product (an access at a product guard):
the access is `Kernel.accOf`'s at `p` (`Kernel.accOf_some`); a copy's load has no access. -/
theorem Kernel.effAcc_guard {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff} {e : Kernel.FootBuf}
    {s : Option Kernel.FootScalar}
    (h : Kernel.effAcc P fn fuel maps ctx gs x = some (some (e, s))) :
    ∃ lbl pc p, (x = .load lbl pc p ∨ ∃ v, x = .store lbl pc v p) ∧
      ∃ ctx₁ glbl gpc base idx,
        Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
        ((∃ k tw, Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
          ∃ g ∈ Kernel.guardParts fuel gs, ∃ cnt,
            Kernel.guardBound fn fuel tw k g = some (cnt, s)) ∨
        s = none ∧ e.writes = false ∨ (∃ q, e.xor = some q ∧ ∃ k, ∃ g ∈ Kernel.guardParts fuel gs,
          ∃ cnt, Kernel.guardBound fn fuel none k g = some (cnt, s)) ∨
        ∃ k, Kernel.indexKey P fn fuel ctx₁ idx = some (k, none) ∧ s = none ∧
          ∃ g ∈ gs, ∃ qs w₀, Kernel.guardProd fn fuel k g = some (qs, w₀)) := by
  have hacc : ∀ {st inv t sp al p},
      Kernel.accOf P fn fuel maps ctx gs st inv t sp al p = some (e, s) →
      ∃ ctx₁ glbl gpc base idx,
        Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
        ((∃ k tw, Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
          ∃ g ∈ Kernel.guardParts fuel gs, ∃ cnt,
            Kernel.guardBound fn fuel tw k g = some (cnt, s)) ∨
        s = none ∧ e.writes = false ∨ (∃ q, e.xor = some q ∧ ∃ k, ∃ g ∈ Kernel.guardParts fuel gs,
          ∃ cnt, Kernel.guardBound fn fuel none k g = some (cnt, s)) ∨
        ∃ k, Kernel.indexKey P fn fuel ctx₁ idx = some (k, none) ∧ s = none ∧
          ∃ g ∈ gs, ∃ qs w₀, Kernel.guardProd fn fuel k g = some (qs, w₀)) := by
    intro st inv t sp al p ha
    obtain ⟨_, ctx₁, glbl, gpc, base, idx, -, -, -, -, -, -, cnt, -, -, -, hn, -, -, -, -, -,
      ⟨k, tw, hk, hg, -⟩ | ⟨-, -, -, -, hs, -, hw, -⟩ | ⟨q, sc, hx, -, hs, -, -, hxo⟩ |
      ⟨k, qs, w₀, hk, -, hp, -, hs, -⟩, -⟩ := Kernel.accOf_some ha
    · obtain ⟨g, hg1, hg2⟩ := List.exists_of_findSome?_eq_some hg
      exact ⟨ctx₁, glbl, gpc, base, idx, hn, .inl ⟨k, tw, hk, g, hg1, cnt, hg2⟩⟩
    · exact ⟨ctx₁, glbl, gpc, base, idx, hn, .inr (.inl ⟨hs, hw⟩)⟩
    · obtain ⟨-, k, -, -, -, hy, -⟩ := Kernel.xorCnt_some hx
      obtain ⟨g, hg1, hg2⟩ := List.exists_of_findSome?_eq_some hy
      rw [← hs] at hg2
      exact ⟨ctx₁, glbl, gpc, base, idx, hn, .inr (.inr (.inl ⟨q, hxo, k, g, hg1, cnt, hg2⟩))⟩
    · obtain ⟨g, hg1, hg2⟩ := List.exists_of_findSome?_eq_some hp
      exact ⟨ctx₁, glbl, gpc, base, idx, hn, .inr (.inr (.inr ⟨k, hk, hs, g, hg1, qs, w₀, hg2⟩))⟩
  unfold Kernel.effAcc at h
  split at h
  · split at h
    · split at h
      · split at h
        · cases h
        · cases h
      · cases h
    · split at h
      · obtain ⟨a, ha, he⟩ := Option.map_eq_some_iff.1 h
        cases he
        exact ⟨_, _, _, .inl rfl, hacc ha⟩
      · cases h
  · split at h
    · obtain ⟨a, ha, he⟩ := Option.map_eq_some_iff.1 h
      cases he
      exact ⟨_, _, _, .inr ⟨_, rfl⟩, hacc ha⟩
    · cases h
  · cases h

-- `Kernel.effAcc_guard`'s 75ddda1a form, at an access of a written buffer (`e.writes`): a read at
-- a bounded index (`Kernel.accOf`) has no guard; at a buffer with no partner (`hxn`), since an
-- access at a partner cell may be written (MojoProofTest/FootXor.lean's swap kernel), and at
-- guards none of which `Kernel.guardProd` reads (`hnp`), since an access at a product guard may be,
-- with no conjuncts (`hgp`, `Kernel.guardParts`).
example {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff} {e : Kernel.FootBuf}
    {s : Option Kernel.FootScalar} (h : Kernel.effAcc P fn fuel maps ctx gs x = some (some (e, s)))
    (hw : e.writes = true) (hxn : e.xor = none)
    (hnp : ∀ k, ∀ g ∈ gs, Kernel.guardProd fn fuel k g = none)
    (hgp : Kernel.guardParts fuel gs = gs) :
    ∃ lbl pc p, (x = .load lbl pc p ∨ ∃ v, x = .store lbl pc v p) ∧
      ∃ ctx₁ glbl gpc base idx k tw,
        Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
        Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
        ∃ g ∈ gs, ∃ cnt, Kernel.guardBound fn fuel tw k g = some (cnt, s) := by
  obtain ⟨lbl, pc, p, hx, ctx₁, glbl, gpc, base, idx, hn, ⟨k, tw, hk, hg⟩ | ⟨-, h0⟩ |
    ⟨q, h0, -⟩ | ⟨k, -, -, g, hg, qs, w₀, hp⟩⟩ := Kernel.effAcc_guard h
  · rw [hgp] at hg
    exact ⟨lbl, pc, p, hx, ctx₁, glbl, gpc, base, idx, k, tw, hn, hk, hg⟩
  · rw [hw] at h0
    cases h0
  · rw [hxn] at h0
    cases h0
  · rw [hnp k g hg] at hp
    cases hp

-- `Kernel.effAcc_guard`'s 0b79b783 form, at a buffer with no partner (`e.xor = none`): an access
-- at no guard's count is a read with no scalar (an access at a partner cell gives its buffer a
-- partner), at guards none of which `Kernel.guardProd` reads (`hnp`), with no conjuncts (`hgp`).
example {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff} {e : Kernel.FootBuf}
    {s : Option Kernel.FootScalar} (h : Kernel.effAcc P fn fuel maps ctx gs x = some (some (e, s)))
    (hxn : e.xor = none) (hnp : ∀ k, ∀ g ∈ gs, Kernel.guardProd fn fuel k g = none)
    (hgp : Kernel.guardParts fuel gs = gs) :
    ∃ lbl pc p, (x = .load lbl pc p ∨ ∃ v, x = .store lbl pc v p) ∧
      ∃ ctx₁ glbl gpc base idx,
        Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
        ((∃ k tw, Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
          ∃ g ∈ gs, ∃ cnt, Kernel.guardBound fn fuel tw k g = some (cnt, s)) ∨
        s = none ∧ e.writes = false) := by
  obtain ⟨lbl, pc, p, hx, ctx₁, glbl, gpc, base, idx, hn, hk | ⟨h0, hw⟩ | ⟨q, h0, -⟩ |
    ⟨k, -, -, g, hg, qs, w₀, hp⟩⟩ := Kernel.effAcc_guard h
  · rw [hgp] at hk
    exact ⟨lbl, pc, p, hx, ctx₁, glbl, gpc, base, idx, hn, .inl hk⟩
  · exact ⟨lbl, pc, p, hx, ctx₁, glbl, gpc, base, idx, hn, .inr ⟨h0, hw⟩⟩
  · rw [hxn] at h0
    cases h0
  · rw [hnp k g hg] at hp
    cases hp

-- `Kernel.effAcc_guard`'s form before the literal guard, at an access with a scalar: the guard's
-- word count is the scalar's parameter at its width (`Kernel.guardBound_count`); at a buffer with
-- no partner, since an access at a partner cell, whose guard may be a conjunct of one of `gs`,
-- gives its buffer one; at guards with no conjuncts (`hgp`, `Kernel.guardParts`).
example {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff} {e : Kernel.FootBuf} {s : Kernel.FootScalar}
    (h : Kernel.effAcc P fn fuel maps ctx gs x = some (some (e, some s))) (hxn : e.xor = none)
    (hgp : Kernel.guardParts fuel gs = gs) :
    ∃ lbl pc p, (x = .load lbl pc p ∨ ∃ v, x = .store lbl pc v p) ∧
      ∃ ctx₁ glbl gpc base idx k tw,
        Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
        Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
        ∃ g ∈ gs, Kernel.guardCount fn fuel k g = some (s.param, s.width) := by
  obtain ⟨lbl, pc, p, hx, ctx₁, glbl, gpc, base, idx, hn, ⟨k, tw, hk, g, hg, cnt, hb⟩ |
    ⟨h0, -⟩ | ⟨q, h0, -⟩ | ⟨_, -, h0, -⟩⟩ := Kernel.effAcc_guard h
  · rw [hgp] at hg
    exact ⟨lbl, pc, p, hx, ctx₁, glbl, gpc, base, idx, k, tw, hn, hk, g, hg,
      Kernel.guardBound_count hb⟩
  · cases h0
  · rw [hxn] at h0
    cases h0
  · cases h0

-- The form before that gave only a guard of `gs` and some key, at an access with a scalar, at a
-- buffer with no partner, at guards with no conjuncts (`hgp`).
example {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff} {e : Kernel.FootBuf} {s : Kernel.FootScalar}
    (h : Kernel.effAcc P fn fuel maps ctx gs x = some (some (e, some s))) (hxn : e.xor = none)
    (hgp : Kernel.guardParts fuel gs = gs) :
    ∃ g ∈ gs, ∃ k, Kernel.guardCount fn fuel k g = some (s.param, s.width) := by
  obtain ⟨-, -, -, -, -, -, -, -, -, -, ⟨k, tw, -, g, hg, cnt, hb⟩ | ⟨h0, -⟩ | ⟨q, h0, -⟩ |
    ⟨_, -, h0, -⟩⟩ := Kernel.effAcc_guard h
  · rw [hgp] at hg
    exact ⟨g, hg, k, Kernel.guardBound_count hb⟩
  · cases h0
  · rw [hxn] at h0
    cases h0
  · cases h0

/-- **A guard's count is an integer parameter of its width**: for every kernel `fn`, fuel, key
`k` and guard `g` whose count `Kernel.guardCount` reads as parameter `q` at width `w`, `fn`'s
parameter `q` has type `i<w>` (`Kernel.countParam`'s `Kernel.paramWord`). -/
theorem Kernel.guardCount_ty {fn : Func} {fuel : Nat} {k : Nat ⊕ (Nat × SVal)}
    {g : List Summary × SVal × Bool} {q w : Nat} (h : Kernel.guardCount fn fuel k g = some (q, w)) :
    fn.params[q]?.map (·.ty) = some (.int w) := by
  obtain ⟨ctx, v, hp⟩ : ∃ ctx v, Kernel.paramWord fn fuel ctx v = some (q, w) := by
    unfold Kernel.guardCount at h
    split at h
    · split at h
      · unfold Kernel.countParam at h
        split at h
        · split_ifs at h
          exact ⟨_, _, h⟩
        · exact ⟨_, _, (Option.filter_eq_some_iff.1 h).1⟩
      · cases h
    · cases h
  unfold Kernel.paramWord at hp
  split at hp
  · obtain ⟨q', -, hq⟩ := Option.bind_eq_some_iff.1 hp
    split at hq
    · rename_i hpq
      simp only [Option.some.injEq, Prod.mk.injEq] at hq
      obtain ⟨rfl, rfl⟩ := hq
      simp [hpq]
    · cases hq
  · cases hp

/-- **A footprint's scalars are integer parameters of their widths**: for every program `P`,
kernel `fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives, the
parameter of each scalar `s` of `F` has type `i<w>` at `s`'s width `w`: `s` is the scalar of an
access of a path (`Kernel.footOf_parts`, `Kernel.pathAccs_mem`; one at a buffer's base has none,
`Kernel.effAt_cases`), bounded by a guard whose count is
`s`'s parameter at `s`'s width (`Kernel.effAcc_guard`, `Kernel.guardBound_some`,
`Kernel.guardCount_ty`): a literal count has no scalar; or the parameter that an operand of a
`xor` or an `and` is or casts, or that an integer cast reads, at the parameter's width, that is a
buffer's partner (`Kernel.bitScalars_ty`), or a factor of
a buffer's product count (`Kernel.prodScalars_ty`). With
`Kernel.Foot.Pre.scalar_regs` it gives the premise `hsc` of `Kernel.condDef_val` at a thread's
entry valuation. -/
theorem Kernel.footOf_scalar_ty {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) :
    ∀ s ∈ F.scalars, fn.params[s.param]?.map (·.ty) = some (.int s.width) := by
  obtain ⟨accs, h1, -, h3, -⟩ := Kernel.footOf_parts hF
  intro s hs
  rw [h3, List.mem_append, List.mem_append] at hs
  rcases hs with (hs | hs) | hs
  rotate_left
  · exact Kernel.bitScalars_ty hs
  · exact Kernel.prodScalars_ty hs
  rw [List.mem_eraseDups, List.mem_filterMap] at hs
  obtain ⟨⟨e, s'⟩, ha, hs'⟩ := hs
  cases hs'
  obtain ⟨xs, hxs, ha'⟩ := List.mem_flatten.1 ha
  obtain ⟨p, -, hp⟩ := Kernel.mem_of_mapM h1 xs hxs
  obtain ⟨_, _, _, hx⟩ := Kernel.pathAccs_mem hp _ ha'
  rcases Kernel.effAt_cases hx with hx | ⟨_, h0, -⟩
  swap
  · simp at h0
  obtain ⟨_, _, _, -, _, _, _, _, _, -, ⟨_, _, -, _, -, _, hb⟩ | ⟨h0, -⟩ |
    ⟨_, -, _, _, -, _, hb⟩ | ⟨_, -, h0, -⟩⟩ := Kernel.effAcc_guard hx
  rotate_left
  · cases h0
  rotate_left
  · cases h0
  all_goals
    rcases Kernel.guardBound_some hb with ⟨q, w, hq, -, he⟩ | ⟨-, -, -, -, he⟩
    · cases he
      exact Kernel.guardCount_ty hq
    · cases he

/-- **Each element of a `mapM` in `Option` has its result at its position**: for every function
`f` to `Option`, list `l` and list `bs` that `l.mapM f` gives, and element `x` at position `j` of
`l`, `f x` is some `b`, the element at position `j` of `bs`. -/
theorem Kernel.getElem?_of_mapM {α β : Type} {f : α → Option β} {l : List α} {bs : List β}
    (h : l.mapM f = some bs) {j : Nat} {x : α} (hj : l[j]? = some x) :
    ∃ b, f x = some b ∧ bs[j]? = some b := by
  have h2 := List.mapM_eq_some_iff_forall₂.1 h
  clear h
  induction h2 generalizing j with
  | nil => simp at hj
  | cons hab _ ih =>
    cases j with
    | zero =>
      simp only [List.getElem?_cons_zero, Option.some.injEq] at hj
      subst hj
      exact ⟨_, hab, rfl⟩
    | succ j =>
      simp only [List.getElem?_cons_succ] at hj ⊢
      exact ih hj

/-- **The guards before a block are conditions its path takes**, for every summaries `pre`
before the path, conditions `gs` taken before it, blocks `ps₀` before the block `(l, ds, S)`:
every guard of `Kernel.guardsTo pre gs l ps₀` is one of `gs` or the condition `c` some block `y`
of `ps₀` takes to the block `z` after it in `ps₀ ++ [(l, ds, S)]` (`Kernel.taken`), in the
context of `y` and the blocks before it, the latest first, then `pre`: the premise `ht` of
`Kernel.Foot.Pre.taken_lt` at the block `y`. -/
theorem Kernel.guardsTo_mem {l : Nat} {ds : List Cond} {S : Summary} :
    ∀ {pre : List Summary} {gs : List (List Summary × SVal × Bool)}
      {ps₀ : List (Nat × List Cond × Summary)}, ∀ g ∈ Kernel.guardsTo pre gs l ps₀,
      g ∈ gs ∨ ∃ ps₁ y z ps₂ c, ps₀ ++ [(l, ds, S)] = ps₁ ++ y :: z :: ps₂ ∧
        Kernel.taken y.2.2.exit (some z.1) = some c ∧
        g = (y.2.2 :: ((ps₁.map (·.2.2)).reverse ++ pre), c) := by
  intro pre gs ps₀
  induction ps₀ generalizing pre gs with
  | nil => exact fun g hg => .inl hg
  | cons b ps₀ ih =>
    obtain ⟨l₀, ds₀, S₀⟩ := b
    intro g hg
    rcases ih g hg with hg | ⟨ps₁, y, z, ps₂, c, he, ht, rfl⟩
    · rcases List.mem_append.1 hg with hg | hg
      · exact .inl hg
      · right
        cases ps₀ with
        | nil =>
          simp only [List.head?_nil, Option.map_none, Option.getD_none, Option.mem_toList,
            Option.map_eq_some_iff] at hg
          obtain ⟨c, hc', rfl⟩ := hg
          exact ⟨[], (l₀, ds₀, S₀), (l, ds, S), [], c, rfl, hc', by simp⟩
        | cons z ps₂ =>
          simp only [List.head?_cons, Option.map_some, Option.getD_some, Option.mem_toList,
            Option.map_eq_some_iff] at hg
          obtain ⟨c, hc', rfl⟩ := hg
          exact ⟨[], (l₀, ds₀, S₀), z, ps₂ ++ [(l, ds, S)], c, by simp, hc', by simp⟩
    · right
      exact ⟨(l₀, ds₀, S₀) :: ps₁, y, z, ps₂, c, by rw [List.cons_append, he]; rfl, ht, by simp⟩

/-- **A path's access at a site is one of its accesses**: for every program, kernel, fuel,
summaries `pre` before (the latest first), guards `gs` and path `ps` whose accesses `accs`
`Kernel.pathAccs` reads, every split `ps = ps₀ ++ (l, ds, S) :: rest` of the path at a block and
effect `x` at position `j` of `S`'s effects whose access `Kernel.effAt` reads as `a` in the context
of `S` and the blocks of `ps₀`, the latest first, then `pre`, under the guards taken before the
block (`Kernel.guardsTo`): `a` is one of `accs`. -/
theorem Kernel.pathAccs_at {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {pre : List Summary}
    {gs : List (List Summary × SVal × Bool)} {ps : List (Nat × List Cond × Summary)}
    {accs : List (Kernel.FootBuf × Option Kernel.FootScalar)}
    (h : Kernel.pathAccs P fn fuel maps pre gs ps = some accs)
    {ps₀ : List (Nat × List Cond × Summary)} {l : Nat} {ds : List Cond} {S : Summary}
    {rest : List (Nat × List Cond × Summary)} (hps : ps = ps₀ ++ (l, ds, S) :: rest)
    {j : Nat} {x : SEff} (hj : S.effs[j]? = some x) {a : Kernel.FootBuf × Option Kernel.FootScalar}
    (hx : Kernel.effAt P fn fuel maps (S :: ((ps₀.map (·.2.2)).reverse ++ pre))
      (Kernel.guardsTo pre gs l ps₀) x = some (some a)) :
    a ∈ accs := by
  subst hps
  induction ps₀ generalizing pre gs accs with
  | nil =>
    rw [List.nil_append, Kernel.pathAccs] at h
    split_ifs at h
    obtain ⟨here, hh, h⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨more, -, h⟩ := Option.bind_eq_some_iff.1 h
    cases h
    obtain ⟨o, ho, hjo⟩ := Kernel.getElem?_of_mapM hh hj
    simp only [List.map_nil, List.reverse_nil, List.nil_append, Kernel.guardsTo] at hx
    rw [hx, Option.some.injEq] at ho
    subst ho
    exact List.mem_append_left _ (List.mem_filterMap.2 ⟨_, List.mem_of_getElem? hjo, rfl⟩)
  | cons b ps₀ ih =>
    obtain ⟨l₀, ds₀, S₀⟩ := b
    rw [List.cons_append, Kernel.pathAccs] at h
    split_ifs at h
    obtain ⟨here, -, h⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨more, hm, h⟩ := Option.bind_eq_some_iff.1 h
    cases h
    have e : (ps₀ ++ (l, ds, S) :: rest).head?.map (·.1) =
        some ((ps₀.head?.map (·.1)).getD l) := by
      cases ps₀ <;> rfl
    rw [e] at hm
    refine List.mem_append_right _ (ih ?_ hm)
    simpa only [Kernel.guardsTo, List.map_cons, List.reverse_cons, List.append_assoc,
      List.singleton_append] using hx

/-- **A path's access at the site it is read at, bounded by a guard taken before it**: for every
program, kernel, fuel, summaries `pre` before (the latest first), guards `gs` and path `ps` whose
accesses `accs` `Kernel.pathAccs` reads, every split `ps = ps₀ ++ (l, ds, S) :: rest` of the path
at a block and effect `x` at position `j` of `S`'s effects whose access `Kernel.effAcc` reads as
`a` in the context of `S` and the blocks of `ps₀`, the latest first, then `pre`, under the guards
taken before the block (`Kernel.guardsTo`): `a` is one of `accs` (`Kernel.pathAccs_at`), every
one of those guards is
one of `gs` or a condition a block of `ps₀` takes to the block after it (`Kernel.guardsTo_mem`),
and `x` is a `load` or `store` through a `getelementptr` node whose index has a key `k` that one
of those guards or a conjunct of one (`Kernel.guardParts`) bounds by a count term with `a`'s
scalar (`Kernel.guardBound`), or `a` is not
written and has no scalar (a read at a bounded index) or has a partner and a conjunct of one of
those guards bounds some key by a count term with its scalar (an access at a partner cell), or
the index has a key `k` with no truncation, `a` has no scalar and one of those guards is a
product guard at `k` (`Kernel.guardProd`; `Kernel.effAcc_guard`). The guard and the
key are those of that effect, at that block of the path: two effects with equal
accesses may have different guards (MojoProofTest/FootRun.lean, `guard_two`). So at
`Kernel.footOf`'s start (`pre` and `gs` empty) the guard of every access is a condition its path
takes at a block before the access's, the premise `ht` of `Kernel.Foot.Pre.taken_lt` at that
block, at the key of the access's index. -/
theorem Kernel.pathAccs_guard {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {pre : List Summary}
    {gs : List (List Summary × SVal × Bool)} {ps : List (Nat × List Cond × Summary)}
    {accs : List (Kernel.FootBuf × Option Kernel.FootScalar)}
    (h : Kernel.pathAccs P fn fuel maps pre gs ps = some accs)
    {ps₀ : List (Nat × List Cond × Summary)} {l : Nat} {ds : List Cond} {S : Summary}
    {rest : List (Nat × List Cond × Summary)} (hps : ps = ps₀ ++ (l, ds, S) :: rest)
    {j : Nat} {x : SEff} (hj : S.effs[j]? = some x) {a : Kernel.FootBuf × Option Kernel.FootScalar}
    (hx : Kernel.effAcc P fn fuel maps (S :: ((ps₀.map (·.2.2)).reverse ++ pre))
      (Kernel.guardsTo pre gs l ps₀) x = some (some a)) :
    a ∈ accs ∧
    (∀ g ∈ Kernel.guardsTo pre gs l ps₀, g ∈ gs ∨ ∃ ps₁ y z ps₂ c,
      ps₀ ++ [(l, ds, S)] = ps₁ ++ y :: z :: ps₂ ∧
      Kernel.taken y.2.2.exit (some z.1) = some c ∧
      g = (y.2.2 :: ((ps₁.map (·.2.2)).reverse ++ pre), c)) ∧
    ∃ lbl pc p, (x = .load lbl pc p ∨ ∃ v, x = .store lbl pc v p) ∧
    ∃ ctx₁ glbl gpc base idx,
      Kernel.nodeOf fuel (S :: ((ps₀.map (·.2.2)).reverse ++ pre)) p =
        some (ctx₁, .gep glbl gpc base idx) ∧
      ((∃ k tw, Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
        ∃ g ∈ Kernel.guardParts fuel (Kernel.guardsTo pre gs l ps₀), ∃ cnt,
          Kernel.guardBound fn fuel tw k g = some (cnt, a.2)) ∨
      a.2 = none ∧ a.1.writes = false ∨ (∃ q, a.1.xor = some q ∧ ∃ k,
          ∃ g ∈ Kernel.guardParts fuel (Kernel.guardsTo pre gs l ps₀), ∃ cnt,
            Kernel.guardBound fn fuel none k g = some (cnt, a.2)) ∨
      ∃ k, Kernel.indexKey P fn fuel ctx₁ idx = some (k, none) ∧ a.2 = none ∧
        ∃ g ∈ Kernel.guardsTo pre gs l ps₀, ∃ qs w₀,
          Kernel.guardProd fn fuel k g = some (qs, w₀)) := by
  exact ⟨Kernel.pathAccs_at h hps hj (Kernel.effAt_of_effAcc hx), Kernel.guardsTo_mem,
    Kernel.effAcc_guard hx⟩

-- `Kernel.pathAccs_guard`'s 75ddda1a form, at an access of a written buffer (`a.1.writes`): a read
-- at a bounded index (`Kernel.accOf`) has no guard. It holds at an access with no partner
-- (`hxn`); without it it is false since a store at a partner cell: MojoProofTest/FootXor.lean's
-- swap kernel stores at the partner, at an index no guard bounds; and at guards none of which
-- `Kernel.guardProd` reads (`hnp`), since a store at a product guard has no `Kernel.guardBound`,
-- with no conjuncts (`hgp`, `Kernel.guardParts`).
example {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {pre : List Summary}
    {gs : List (List Summary × SVal × Bool)} {ps : List (Nat × List Cond × Summary)}
    {accs : List (Kernel.FootBuf × Option Kernel.FootScalar)}
    (h : Kernel.pathAccs P fn fuel maps pre gs ps = some accs)
    {ps₀ : List (Nat × List Cond × Summary)} {l : Nat} {ds : List Cond} {S : Summary}
    {rest : List (Nat × List Cond × Summary)} (hps : ps = ps₀ ++ (l, ds, S) :: rest)
    {j : Nat} {x : SEff} (hj : S.effs[j]? = some x) {a : Kernel.FootBuf × Option Kernel.FootScalar}
    (hx : Kernel.effAcc P fn fuel maps (S :: ((ps₀.map (·.2.2)).reverse ++ pre))
      (Kernel.guardsTo pre gs l ps₀) x = some (some a)) (hw : a.1.writes = true)
    (hxn : a.1.xor = none)
    (hnp : ∀ k, ∀ g ∈ Kernel.guardsTo pre gs l ps₀, Kernel.guardProd fn fuel k g = none)
    (hgp : Kernel.guardParts fuel (Kernel.guardsTo pre gs l ps₀) = Kernel.guardsTo pre gs l ps₀) :
    a ∈ accs ∧
    (∀ g ∈ Kernel.guardsTo pre gs l ps₀, g ∈ gs ∨ ∃ ps₁ y z ps₂ c,
      ps₀ ++ [(l, ds, S)] = ps₁ ++ y :: z :: ps₂ ∧
      Kernel.taken y.2.2.exit (some z.1) = some c ∧
      g = (y.2.2 :: ((ps₁.map (·.2.2)).reverse ++ pre), c)) ∧
    ∃ lbl pc p, (x = .load lbl pc p ∨ ∃ v, x = .store lbl pc v p) ∧
    ∃ ctx₁ glbl gpc base idx k tw,
      Kernel.nodeOf fuel (S :: ((ps₀.map (·.2.2)).reverse ++ pre)) p =
        some (ctx₁, .gep glbl gpc base idx) ∧
      Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
      ∃ g ∈ Kernel.guardsTo pre gs l ps₀, ∃ cnt,
        Kernel.guardBound fn fuel tw k g = some (cnt, a.2) := by
  obtain ⟨h1, h2, lbl, pc, p, hx', ctx₁, glbl, gpc, base, idx, hn,
    ⟨k, tw, hk, hg⟩ | ⟨-, h0⟩ | ⟨q, h0, -⟩ | ⟨k, -, -, g, hg, qs, w₀, hp⟩⟩ :=
    Kernel.pathAccs_guard h hps hj hx
  · rw [hgp] at hg
    exact ⟨h1, h2, lbl, pc, p, hx', ctx₁, glbl, gpc, base, idx, k, tw, hn, hk, hg⟩
  · rw [hw] at h0
    cases h0
  · rw [hxn] at h0
    cases h0
  · rw [hnp k g hg] at hp
    cases hp

-- `Kernel.pathAccs_guard`'s 0b79b783 form, at an access of a buffer with no partner
-- (`a.1.xor = none`) under guards none of which `Kernel.guardProd` reads (`hnp`): one at no
-- guard's count is a read with no scalar; with no conjuncts (`hgp`).
example {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} {pre : List Summary}
    {gs : List (List Summary × SVal × Bool)} {ps : List (Nat × List Cond × Summary)}
    {accs : List (Kernel.FootBuf × Option Kernel.FootScalar)}
    (h : Kernel.pathAccs P fn fuel maps pre gs ps = some accs)
    {ps₀ : List (Nat × List Cond × Summary)} {l : Nat} {ds : List Cond} {S : Summary}
    {rest : List (Nat × List Cond × Summary)} (hps : ps = ps₀ ++ (l, ds, S) :: rest)
    {j : Nat} {x : SEff} (hj : S.effs[j]? = some x) {a : Kernel.FootBuf × Option Kernel.FootScalar}
    (hx : Kernel.effAcc P fn fuel maps (S :: ((ps₀.map (·.2.2)).reverse ++ pre))
      (Kernel.guardsTo pre gs l ps₀) x = some (some a)) (hxn : a.1.xor = none)
    (hnp : ∀ k, ∀ g ∈ Kernel.guardsTo pre gs l ps₀, Kernel.guardProd fn fuel k g = none)
    (hgp : Kernel.guardParts fuel (Kernel.guardsTo pre gs l ps₀) = Kernel.guardsTo pre gs l ps₀) :
    a ∈ accs ∧
    (∀ g ∈ Kernel.guardsTo pre gs l ps₀, g ∈ gs ∨ ∃ ps₁ y z ps₂ c,
      ps₀ ++ [(l, ds, S)] = ps₁ ++ y :: z :: ps₂ ∧
      Kernel.taken y.2.2.exit (some z.1) = some c ∧
      g = (y.2.2 :: ((ps₁.map (·.2.2)).reverse ++ pre), c)) ∧
    ∃ lbl pc p, (x = .load lbl pc p ∨ ∃ v, x = .store lbl pc v p) ∧
    ∃ ctx₁ glbl gpc base idx,
      Kernel.nodeOf fuel (S :: ((ps₀.map (·.2.2)).reverse ++ pre)) p =
        some (ctx₁, .gep glbl gpc base idx) ∧
      ((∃ k tw, Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
        ∃ g ∈ Kernel.guardsTo pre gs l ps₀, ∃ cnt,
          Kernel.guardBound fn fuel tw k g = some (cnt, a.2)) ∨
      a.2 = none ∧ a.1.writes = false) := by
  obtain ⟨h1, h2, lbl, pc, p, hx', ctx₁, glbl, gpc, base, idx, hn, hk | ⟨h0, hw⟩ | ⟨q, h0, -⟩ |
    ⟨k, -, -, g, hg, qs, w₀, hp⟩⟩ := Kernel.pathAccs_guard h hps hj hx
  · rw [hgp] at hk
    exact ⟨h1, h2, lbl, pc, p, hx', ctx₁, glbl, gpc, base, idx, hn, .inl hk⟩
  · exact ⟨h1, h2, lbl, pc, p, hx', ctx₁, glbl, gpc, base, idx, hn, .inr ⟨h0, hw⟩⟩
  · rw [hxn] at h0
    cases h0
  · rw [hnp k g hg] at hp
    cases hp

/-- **A walk goes on to each next block**: for every flag `c`, valuation `V`, path
`(l, ds, S) :: (ps₁ ++ y :: ps₂)` that is a `WalkWith c` from `V`, the exit of the last block of
`(l, ds, S) :: ps₁` at its entry valuation (`Valuation.lastWith c`) goes to `y`'s label
(`Exit.dest`): the premise `hd` of `Sym.Kernel.Foot.Pre.taken_lt` on a walk. -/
theorem WalkWith.dest_lastWith {c : Bool} {y : Nat × List Cond × Summary}
    {ps₂ : List (Nat × List Cond × Summary)} :
    ∀ {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
      {ps₁ : List (Nat × List Cond × Summary)},
      WalkWith c V ((l, ds, S) :: (ps₁ ++ y :: ps₂)) →
      (V.lastWith c l S ps₁).2.2.exit.dest (V.lastWith c l S ps₁).1
        (vals (V.lastWith c l S ps₁).1 (V.lastWith c l S ps₁).2.2.nodes) = some y.1
  | _, _, _, _, [], h => by
    obtain ⟨l', ds', S'⟩ := y
    exact h.2.1
  | V, l, _, S, (l', ds', S') :: ps₁, h =>
    WalkWith.dest_lastWith (V := V.intoWith c l S) (l := l') (ds := ds') (S := S') (ps₁ := ps₁)
      h.2.2

/-- **A walk's exits go to the next block**: for every flag `c`, valuation `V` and path
`(l, ds, S) :: ps` that is a `WalkWith c` from `V`, for each block `y` of `ps` after a prefix
`qs` (`qs ++ [y] <+: ps`), the exit of the last block of `(l, ds, S) :: qs` at its entry
valuation (`Valuation.lastWith c`) goes to `y`'s label (`Sym.WalkWith.dest_lastWith`): the
premise `hd` of `Sym.Valuation.taken_at_dests`, which asks none of the blocks' conditions. -/
theorem WalkWith.dests {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} (hw : WalkWith c V ((l, ds, S) :: ps)) :
    ∀ qs y, qs ++ [y] <+: ps → (V.lastWith c l S qs).2.2.exit.dest (V.lastWith c l S qs).1
      (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) = some y.1 := by
  rintro qs y ⟨t, rfl⟩
  rw [List.append_assoc, List.singleton_append] at hw
  exact WalkWith.dest_lastWith hw

/-- **The block a path's guard is taken at, from the path's exits**: for every flag `c`,
valuation `V`, path `(l, ds, S) :: ps` whose exits go to the next block (for each block `y` of
`ps` after a prefix `qs`, the exit of the last block of `(l, ds, S) :: qs` at its entry
valuation, `Valuation.lastWith c`, goes to `y`'s label; a walk's, `Sym.WalkWith.dests`, or a
walk's to a block whose conditions are not known yet) and split `ps₁ ++ x :: y :: ps₂` of it (the
form `Sym.Kernel.pathAccs_guard` gives for a guard the path takes, with the blocks after the
access's appended to `ps₂`), some prefix `qs` of `ps` ends at `x`: the last block of
`(l, ds, S) :: qs` has `x`'s summary, its blocks' summaries, the latest first, are `x`'s and then
those of `ps₁`, and its exit at its entry valuation goes to `y`'s label. These are the premises
`h₁`, `ht` (from `Kernel.taken` at `x`'s exit), `hd` and the guard's context in `hg` of
`Sym.Kernel.Foot.Pre.taken_lt`. -/
theorem Valuation.taken_at_dests {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)} {x y : Nat × List Cond × Summary}
    (hd : ∀ qs y, qs ++ [y] <+: ps → (V.lastWith c l S qs).2.2.exit.dest (V.lastWith c l S qs).1
      (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) = some y.1)
    (hs : (l, ds, S) :: ps = ps₁ ++ x :: y :: ps₂) :
    ∃ qs, qs <+: ps ∧ (V.lastWith c l S qs).2.2 = x.2.2 ∧
      (((l, ds, S) :: qs).map (·.2.2)).reverse = x.2.2 :: (ps₁.map (·.2.2)).reverse ∧
      (V.lastWith c l S qs).2.2.exit.dest (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) = some y.1 := by
  obtain ⟨lx, dx, Sx⟩ := x
  cases ps₁ with
  | nil =>
    simp only [List.nil_append, List.cons.injEq] at hs
    obtain ⟨hx, rfl⟩ := hs
    simp only [Prod.mk.injEq] at hx
    obtain ⟨rfl, rfl, rfl⟩ := hx
    exact ⟨[], List.nil_prefix, rfl, rfl, hd [] y ⟨ps₂, by simp⟩⟩
  | cons a r =>
    simp only [List.cons_append, List.cons.injEq] at hs
    obtain ⟨rfl, rfl⟩ := hs
    refine ⟨r ++ [(lx, dx, Sx)], ⟨y :: ps₂, by simp⟩, ?_, by simp, hd _ y ⟨ps₂, by simp⟩⟩
    rw [Valuation.lastWith_append]
    rfl

/-- **The block a path's guard is taken at, on a walk**: for every flag `c`, valuation `V`, path
`(l, ds, S) :: ps` that is a `WalkWith c` from `V` and split `ps₁ ++ x :: y :: ps₂` of it, some
prefix `qs` of `ps` ends at `x`, its blocks' summaries `x`'s and then those of `ps₁`, and its
exit goes to `y`'s label: `Sym.Valuation.taken_at_dests` at the walk's exits
(`Sym.WalkWith.dests`). -/
theorem WalkWith.taken_at {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps ps₁ ps₂ : List (Nat × List Cond × Summary)} {x y : Nat × List Cond × Summary}
    (hw : WalkWith c V ((l, ds, S) :: ps)) (hs : (l, ds, S) :: ps = ps₁ ++ x :: y :: ps₂) :
    ∃ qs, qs <+: ps ∧ (V.lastWith c l S qs).2.2 = x.2.2 ∧
      (((l, ds, S) :: qs).map (·.2.2)).reverse = x.2.2 :: (ps₁.map (·.2.2)).reverse ∧
      (V.lastWith c l S qs).2.2.exit.dest (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) = some y.1 :=
  Valuation.taken_at_dests (WalkWith.dests hw) hs

/-- **The guards before a block are words on a path's exits**: for every valuation `V`, path
`(l, ds, S) :: qb` whose exits go to the next block (as in `Sym.Valuation.taken_at_dests`) and
whose last block is `(lb, dsb, Sb)` after the blocks `ps₀`, each guard `g` of
`Kernel.guardsTo [] [] lb ps₀` is the condition the last block of some prefix
`(l, ds, S) :: ps₁` of the path takes (its context those blocks' summaries, the latest first), and
there the condition evaluates to a word whose bit 0 is `g`'s polarity (`Kernel.taken_dest`): the
premise `hg` of `Kernel.idxUb_holds`. -/
theorem Kernel.guardsTo_hg {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {qb ps₀ : List (Nat × List Cond × Summary)} {lb : Nat} {dsb : List Cond} {Sb : Summary}
    (hd : ∀ qs y, qs ++ [y] <+: qb → (V.lastWith false l S qs).2.2.exit.dest
      (V.lastWith false l S qs).1
      (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = some y.1)
    (hsplit : (l, ds, S) :: qb = ps₀ ++ [(lb, dsb, Sb)]) :
    ∀ g ∈ Kernel.guardsTo [] [] lb ps₀, ∃ ps₁, ps₁ <+: qb ∧
      g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2 := by
  intro g hg
  rcases Kernel.guardsTo_mem (ds := dsb) (S := Sb) g hg with hg | ⟨ps₁, y, z, ps₂, c, hs, ht, rfl⟩
  · cases hg
  obtain ⟨qs, hqs, hyy, hcq, hdest⟩ := Valuation.taken_at_dests hd (hsplit.trans hs)
  refine ⟨qs, hqs, by rw [hcq, List.append_nil], ?_⟩
  rw [← hyy] at ht
  exact Kernel.taken_dest ht hdest

/-- **A thread starts in its kernel**: for every kernel `fn`, values `ws` and thread `t` that
`Thread.start` gives, `t` has one frame `f`, of `fn`, at statement 0. -/
theorem Thread.start_fn {fn : Func} {ws : List Val} {t : Thread}
    (h : Thread.start fn ws = .ok t) : ∃ f, t.frames = [f] ∧ f.fn = fn ∧ f.pc = 0 := by
  unfold Thread.start at h
  cases hb : fn.blocks[0]? with
  | none => rw [hb] at h; cases h
  | some e =>
    rw [hb] at h
    cases h
    exact ⟨_, rfl, rfl, rfl⟩

/-- **Each thread of a start runs the kernel**: for every program, kernel `fn` that is the
program's entry of its name, launch, argument values, memory, address choice and oracle whose
`Grid.start` gives grid `g`, each thread `k` of `g` runs with one frame `f`, of `fn`, at
statement 0 (`Sym.Kernel.start_args_at`, `Sym.Thread.start_fn`). -/
theorem Kernel.start_frame_fn {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch oracle = .ok (g, c))
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    ∀ k < g.threads.size, ∃ t f, g.threads[k]? = some (.run t) ∧ t.frames = [f] ∧ f.fn = fn ∧
      f.pc = 0 := by
  intro k hk
  obtain ⟨m₁, m₂, ws, t, -, -, ht, hg⟩ :=
    Kernel.start_args_at (R := fun _ => True) (fun _ _ => trivial) trivial h hfn k hk
  obtain ⟨f, hf, hfn', hpc⟩ := Thread.start_fn ht
  exact ⟨t, f, hg, hf, hfn', hpc⟩

/-- **`F.Pre` gives each copy's round trip**, for every footprint `F`, kernel `fn`, layout,
arguments and memory of `F.Pre`, and position `i` whose parameter `q` is `byval(T)`
(`Param.byval?`) with argument `v`: `v` encodes as a `T` to bytes that decode back to `v`
(`F.Pre`'s `byval` at `q`, `Kernel.byval_some`). The round trip is `F.Pre`'s premise, not proved
from the encoding: it narrows the arguments, so a struct whose `poison` tail encodes but decodes to
another value meets no `F.Pre` (`poison_not_pre`); every codec's image meets it
(`Kernel.copyLoad_round`; vector_addition's pointer arguments, `vadd_copy_round`). -/
theorem Kernel.Foot.Pre.copy_round {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (hP : F.Pre fn l args m) {i : Nat} {q : Param} {t : Ty} {v : Val}
    (hq : fn.params[i]? = some q) (ht : q.byval? = some t) (hv : args[i]? = some v) :
    ∃ bs, l.encode t v = some bs ∧ l.decode t bs = some v :=
  hP.byval q v (List.mem_iff_getElem?.2 ⟨i, List.getElem?_zip_eq_some.2 ⟨hq, hv⟩⟩) t
    (Kernel.byval_some ht)

/-- **A copy's load at a thread's entry valuation reads the argument**, for every program,
kernel `fn` that is the program's entry of its name, launch, argument values `args`, memory,
address choice and oracle whose `Grid.start` gives `(g, c)`, thread `k` of `g` with frame `f`,
position `i` whose parameter `q` names register `r` (no earlier parameter naming `r`), statement
`pc` of block `lbl` of `fn` that loads a `t` through a pointer of space `sp` with alignment `al`
and metadata `md` that `Kernel.copyLoad` accepts at `q`, argument `v` at position `i` that encodes
as a `t` to bytes that decode back to `v` (what `F.Pre` gives, `Kernel.Foot.Pre.copy_round`), and
alignment `al` (`Layout.alignOf`) dividing `2 ^ w` (`w` the width of an address-space-0 pointer),
and memory `M` that has each block of the start's memory that thread `k` owns (its copies among
them; after every run of the other threads, `Grid.start_others_keep`): at every step count `n` and
node values `vs`, the load of that statement through register `r` (`SNode.load`) at thread `k`'s
entry valuation on `M` evaluates to `v` (`Kernel.copyLoad_whole`, `Grid.start_arg`,
`Mem.load_byval`). That the thread's own steps before the load leave the copy unchanged is not
here. -/
theorem Kernel.copyLoad_start {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {i : Nat} {q : Param} {r : Nat}
    (hp : fn.params[i]? = some q) (hr : q.name = some r)
    (hu : (fn.params.take i).all (·.name != some r) = true) {lbl pc : Nat} {d : Option Nat}
    {vol : Bool} {t : Ty} {sp : Nat} {o : Value} {al : Option Nat} {md : List (String × Nat)}
    (hs : fn.stmtAt lbl pc = some ⟨d, .load vol t ⟨.ptr sp, o⟩ al, md⟩)
    (hl : Kernel.copyLoad prog.layout q t sp al md = true) {v : Val} (hv : args[i]? = some v)
    (hrt : ∃ bs, prog.layout.encode t v = some bs ∧ prog.layout.decode t bs = some v)
    (hal : prog.layout.alignOf al t ∣ 2 ^ (prog.layout.ptr 0).1) {M : Mem}
    (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x)
    (n : Nat) (vs : List (Except Fault Val)) (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    (SNode.load lbl pc (.reg r)).eval (Valuation.entry (c k) n M f) vs = .ok v := by
  obtain ⟨ht, rfl, hmd, a, rfl, ha⟩ := Kernel.copyLoad_whole hl
  have hda : prog.layout.alignOf (some a) t ∣ prog.layout.align t := by
    match a with
    | 0 => exact Nat.dvd_refl _
    | a + 1 => exact Nat.dvd_of_mod_eq_zero ha
  obtain ⟨w, hreg, hA⟩ := Grid.start_arg h hk hf hp hv hr hu hfn
  obtain ⟨b, bs, rfl, hb0, hpl, he, hb⟩ := hA.1 t ht
  obtain ⟨bs', he', hd⟩ := hrt
  rw [he, Option.some.injEq] at he'
  subst he'
  have hld : M.load prog.layout (c k).who 0 t ⟨b, 0⟩
      (some (prog.layout.alignOf (some a) t)) = .ok v :=
    Mem.load_byval (hM _ _ hb rfl) hb0 hpl he hd (by rw [(Grid.start_ctx h k).2.1]) hda hal
  obtain ⟨t', f', h1, h2, h3, -⟩ := Kernel.start_frame_fn h hfn k hk
  have hff : f' = f := by
    simp only [Grid.thread, h1] at hf
    rw [h2] at hf
    exact (List.cons.inj hf).1
  subst hff
  obtain ⟨hP, -, -, -⟩ := Grid.start_ctx h k
  simp only [SNode.eval, Valuation.stmt, Valuation.entry, h3, hs, SVal.eval, hreg, hP, hmd]
  simp [bind, Except.bind, pure, Except.pure, Val.addr?, hld]

-- The 8c7a9212 form, on the start's memory itself: it has its own blocks.
example {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {i : Nat} {q : Param} {r : Nat}
    (hp : fn.params[i]? = some q) (hr : q.name = some r)
    (hu : (fn.params.take i).all (·.name != some r) = true) {lbl pc : Nat} {d : Option Nat}
    {vol : Bool} {t : Ty} {sp : Nat} {o : Value} {al : Option Nat} {md : List (String × Nat)}
    (hs : fn.stmtAt lbl pc = some ⟨d, .load vol t ⟨.ptr sp, o⟩ al, md⟩)
    (hl : Kernel.copyLoad prog.layout q t sp al md = true) {v : Val} (hv : args[i]? = some v)
    (hrt : ∃ bs, prog.layout.encode t v = some bs ∧ prog.layout.decode t bs = some v)
    (hal : prog.layout.alignOf al t ∣ 2 ^ (prog.layout.ptr 0).1)
    (n : Nat) (vs : List (Except Fault Val)) (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    (SNode.load lbl pc (.reg r)).eval (Valuation.entry (c k) n g.mem f) vs = .ok v :=
  Kernel.copyLoad_start h hk hf hp hr hu hs hl hv hrt hal (fun _ _ e _ => e) n vs hfn

-- The fea1c6ff form, at a codec `enc` of `t` with argument `enc x`: the codec's round trip
-- (`Layout.Codec.round`) is the round trip `Kernel.copyLoad_start` asks.
example {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {i : Nat} {q : Param} {r : Nat}
    (hp : fn.params[i]? = some q) (hr : q.name = some r)
    (hu : (fn.params.take i).all (·.name != some r) = true) {lbl pc : Nat} {d : Option Nat}
    {vol : Bool} {t : Ty} {sp : Nat} {o : Value} {al : Option Nat} {md : List (String × Nat)}
    (hs : fn.stmtAt lbl pc = some ⟨d, .load vol t ⟨.ptr sp, o⟩ al, md⟩)
    (hl : Kernel.copyLoad prog.layout q t sp al md = true)
    {α : Type} {enc : α → Val} (hc : prog.layout.Codec t enc) {x : α}
    (hv : args[i]? = some (enc x)) (hal : prog.layout.alignOf al t ∣ 2 ^ (prog.layout.ptr 0).1)
    (n : Nat) (vs : List (Except Fault Val)) (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    (SNode.load lbl pc (.reg r)).eval (Valuation.entry (c k) n g.mem f) vs = .ok (enc x) := by
  obtain ⟨bs, he, -, hd⟩ := hc.round x
  exact Kernel.copyLoad_start h hk hf hp hr hu hs hl hv ⟨bs, he, hd⟩ hal (fun _ _ e _ => e) n vs
    hfn

end MojoProof.Sym
