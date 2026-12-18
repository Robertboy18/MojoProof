import MojoProof.Kernels.FootCell
import MojoProof.Kernels.FootLoopFoot

/-!
# The footprint of a counted loop: the path in, the round and the path out

docs/proofs/safe.md, "The footprint through a counted loop (plan)": the footprint of a kernel with
one counted loop (`Kernel.loopOf`) whose round only loads and whose path out's first block stores
once (its other effects loads, `Kernel.oneStore`), at the thread's two-dimensional cell
(`Kernel.cellStore`), with the row bounded by a guard of the path into the loop. Code that reads a
kernel's chain, and theorems about what it reads; the run to `Kernel.Safe` (the kept register's
value after the rounds, each access of a run) is not here.

* `Sym.Kernel.rowBound`: the guard, or a conjunct of one (`Kernel.guardParts`), on the path into
  the loop that compares the 64-bit global index of `x` (`Kernel.isGidxIn`) with a word parameter
  (`Kernel.guardCount`): the parameter `q` and its width.
* `Sym.Kernel.rowBound_lt`, for all programs: on a path whose guards hold, the thread's row is
  below the value of the registers naming `q`.
* `Sym.Kernel.outStore`, `Sym.Kernel.outStore_some`: a store as `Kernel.cellStore` reads it,
  with its space and alignment.
* `Sym.Kernel.oneStore`, `Sym.Kernel.oneStore_some`: a block's effects that are loads and one
  store through a register, the store.
* `Sym.Kernel.footLoopOf`: the footprint of a loop whose path out's first block stores once (its
  other effects loads, which the footprint does not cover), through a register the rounds keep
  (`Kernel.keptRegs`), at the cell `Kernel.cellStore` reads at that register's operand at the end of
  the path into the loop: the written buffer of extent `q * S * size`, then the round's buffers
  (`Kernel.roundBufs`); the scalar `q` below its sign bit; the launch test `Kernel.loopLaunch`
  (valid, the kernel's launch check, `Kernel.cellTest S w`).
* `Sym.Kernel.footLoopOf_some`: what `Kernel.footLoopOf` reads; `Sym.Kernel.footLoopOf_covers`:
  its buffers cover the round's, the premise `hcvF` of `Kernel.roundBufs_full`;
  `Sym.Kernel.footLoopOf_store`: at a launch of its test, along the path into the loop whose
  guards hold, the store's register's operand is a `getelementptr` at the thread's cell and the
  cell's bytes are inside the written buffer's extent. For all programs.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The word parameter a guard bounds the row by**, for program `P`, kernel `fn`, fuel and
guards `gs`: for the first guard of `Kernel.guardParts fuel gs` whose condition's node is an
`icmp` whose first operand `Kernel.isGidxIn` reads as the 64-bit global index of `x`, the
parameter `q` and width `w` that `Kernel.guardCount` reads at that operand's key
(`Kernel.keyOf`); `none` when there is none. Its theorem is `Kernel.rowBound_lt`. -/
def Kernel.rowBound (P : Program) (fn : Func) (fuel : Nat)
    (gs : List (List Summary × SVal × Bool)) : Option (Nat × Nat) :=
  (Kernel.guardParts fuel gs).findSome? fun g =>
    match Kernel.nodeOf fuel g.1 g.2.1 with
    | some (ctx₁, .icmp _ _ x _) =>
      if Kernel.isGidxIn P fn fuel ctx₁ .x x then
        (Kernel.keyOf fuel ctx₁ x).bind fun k => Kernel.guardCount fn fuel k g
      else none
    | _ => none

/-- **A guard that holds bounds the row**, for every program `P`, kernel `fn`, fuel, guards `gs`
that `Kernel.rowBound` reads as the parameter `q` of width `w`, valid launch `L`, thread number
`n`, valuation `V` of `P`, `fn` and thread `n`'s environment, and path `(l, ds, S) :: ps` whose
blocks exit without `phi`s and along which each guard of `gs` is a condition of the last block of
a prefix whose word's bit 0 is the value it is taken at (`Kernel.guardParts_bits`' form): if the
registers naming `q` (`Kernel.paramOf`) hold a word `cv` of `w` bits below `2 ^ (w - 1)`, the
thread's row `L.index n .x` is below `cv`'s value. The compared operand is the row's word
(`Kernel.isGidxIn_eval`, below `2 ^ 42` by `Launch.index_lt`), so `Kernel.guardCount_val_lt`
applies. For all programs, on every valuation. -/
theorem Kernel.rowBound_lt {P : Program} {fn : Func} {fuel : Nat}
    {gs : List (List Summary × SVal × Bool)} {q w : Nat}
    (h : Kernel.rowBound P fn fuel gs = some (q, w))
    {L : Launch} (hv : L.Valid) {n : Nat} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {cv : BitVec w}
    (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) : L.index n .x < cv.toNat := by
  obtain ⟨⟨g1, c, pol⟩, hgm, hgs⟩ := List.exists_of_findSome?_eq_some h
  obtain ⟨ps₁, hps, hcq, w₀, b₀, hev, hl⟩ := Kernel.guardParts_bits hx hg _ hgm
  dsimp only at hcq hev hl hgs
  subst hcq
  split at hgs
  · rename_i ctx₁ pr w₁ x b hnd
    split at hgs
    · rename_i hgi
      obtain ⟨k, hk, hgc⟩ := Option.bind_eq_some_iff.1 hgs
      have hx₁ := Kernel.noPhi_prefix hx hps
      have hc := Kernel.guardCount_true hx₁ hgc hev hl
      obtain ⟨qs, j, hq, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx₁ hnd hc
      subst hc₁
      exact Kernel.guardCount_val_lt hx hps (hq.trans hps) hk (fun u hu => ⟨64, by
        have := Launch.index_lt hv n .x
        simp only [Launch.index] at this ⊢
        omega, Kernel.isGidxIn_eval hv (Kernel.noPhi_prefix hx (hq.trans hps)) hgi hP hfn hE hu⟩)
        hgc hc hr hb
    · cases hgs
  · cases hgs

/-- **A store at a cell with its space and alignment**, for program `P`, kernel `fn`, fuel, the
block heading `ctx` and effect `e`: for a `store` whose statement is a non-volatile store through
a pointer of space `sp` at alignment `a` and that `Kernel.cellStore` reads as `(i, S, w, size)`,
the six; `none` otherwise. Its theorem is `Kernel.outStore_some`. -/
def Kernel.outStore (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (e : SEff) :
    Option (Nat × Nat × Nat × Nat × Nat × Nat) :=
  match e with
  | .store lbl pc _ _ => match fn.stmtAt lbl pc with
    | some ⟨_, .store false _ (.mk (.ptr sp) _) (some a), _⟩ =>
      (Kernel.cellStore P fn fuel ctx e).map fun (i, S, w, size) => (i, S, w, size, sp, a)
    | _ => none
  | _ => none

/-- **What `Kernel.outStore` reads**, for every program `P`, kernel `fn`, fuel, context `ctx`
and effect `e` it reads as `(i, S, w, size, sp, a)`: `e` is the `store` at position `pc` of block
`lbl` of `v` through `p`, whose statement is a non-volatile store of type `t` through a pointer of
space `sp` at alignment `a`, and `Kernel.cellStore` reads it as `(i, S, w, size)`. -/
theorem Kernel.outStore_some {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {e : SEff} {i S w size sp a : Nat}
    (h : Kernel.outStore P fn fuel ctx e = some (i, S, w, size, sp, a)) :
    ∃ lbl pc v p d t pv md, e = .store lbl pc v p ∧
      fn.stmtAt lbl pc = some ⟨d, .store false t (.mk (.ptr sp) pv) (some a), md⟩ ∧
      Kernel.cellStore P fn fuel ctx e = some (i, S, w, size) := by
  cases e with
  | store lbl pc v p =>
    simp only [Kernel.outStore] at h
    split at h
    next d t sp' pv a' md hs =>
      obtain ⟨⟨i', S', w', size'⟩, hc, he⟩ := Option.map_eq_some_iff.1 h
      simp only [Prod.mk.injEq] at he
      obtain ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩ := he
      exact ⟨lbl, pc, v, p, d, t, pv, md, rfl, hs, hc⟩
    next => cases h
  | load => simp [Kernel.outStore] at h
  | alloca => simp [Kernel.outStore] at h
  | live => simp [Kernel.outStore] at h

/-- **The one store among loads**, for effects `es`: when the effects of `es` that are not loads
are one store of `v` through register `r`, at position `pc` of block `lbl`, the four; `none`
otherwise. Its theorem is `Kernel.oneStore_some`. -/
def Kernel.oneStore (es : List SEff) : Option (Nat × Nat × SVal × Nat) :=
  match es.filter (fun e => !(e matches .load ..)) with
  | [.store lbl pc v (.reg r)] => some (lbl, pc, v, r)
  | _ => none

/-- **What `Kernel.oneStore` reads**, for all effects `es` it reads as `(lbl, pc, v, r)`: the
store of `v` through register `r` at position `pc` of block `lbl` is one of `es`, and every other
effect of `es` is a load. -/
theorem Kernel.oneStore_some {es : List SEff} {lbl pc : Nat} {v : SVal} {r : Nat}
    (h : Kernel.oneStore es = some (lbl, pc, v, r)) :
    SEff.store lbl pc v (.reg r) ∈ es ∧
      ∀ e ∈ es, (∃ l' pc' p, e = .load l' pc' p) ∨ e = .store lbl pc v (.reg r) := by
  have hf : es.filter (fun e => !(e matches .load ..)) = [.store lbl pc v (.reg r)] := by
    unfold Kernel.oneStore at h
    split at h
    next lbl' pc' v' r' hm =>
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl, rfl, rfl⟩ := h
      exact hm
    next => cases h
  have hm : ∀ e ∈ es, (!(e matches .load ..)) = true → e = .store lbl pc v (.reg r) :=
    fun e he hn => List.mem_singleton.1 (hf ▸ List.mem_filter.2 ⟨he, hn⟩)
  refine ⟨(List.mem_filter.1 (hf ▸ List.mem_singleton_self _ :
    SEff.store lbl pc v (.reg r) ∈ es.filter _)).1, fun e he => ?_⟩
  cases e with
  | load l' pc' p => exact .inl ⟨l', pc', p, rfl⟩
  | store => exact .inr (hm _ he (by simp))
  | alloca => exact .inr (hm _ he (by simp))
  | live => exact .inr (hm _ he (by simp))

/-- **The launch test of a counted loop's footprint**, for program `P`, kernel `fn`, row stride
`S` and cell width `w`: the launch is valid (`Launch.valid`), `fn` passes its launch check against
the module (`Func.checkLaunch`, as in `Kernel.launchOf`, which `Grid.start` asks) and the launch
passes the cell test (`Kernel.cellTest S w`: two-dimensional at stride `S`, its cells below
`2 ^ w` with room to spare). Unlike `Kernel.launchOf` it does not ask a one-dimensional launch. -/
def Kernel.loopLaunch (P : Program) (fn : Func) (S w : Nat) (L : Launch) : Bool :=
  L.valid && (fn.checkLaunch P.module L.block fn.params.length).toBool && Kernel.cellTest S w L

/-- **The footprint of a counted loop**, for program `P`, kernel `fn`, flag `c` and fuel, from the
chain and loop `Kernel.loopOf P fn c` reads (`none` when it refuses) with one loop `L` whose path
out starts at a block whose effects are loads and one store through a register `r` the rounds keep
(`Kernel.oneStore`, `Kernel.keptRegs`; the footprint does not cover the loads): the round's buffers
`bs` (`Kernel.roundBufs` at the counter's width `Kernel.ctrWidth`, the bases `Kernel.loopBases` and
the pins `Kernel.loopPins`), the store as `Kernel.outStore` reads it through `r`'s operand at the
end of the path into the loop (`Kernel.regOut` of `Kernel.inLast`) in that path's context
(`Kernel.inCtx`, its last exit made `ret`), with parameter `i`, cell `(S, w)`, element size `size`,
space `sp` and alignment `a`, and the row's bound `(q, wq)` that `Kernel.rowBound` reads off the
guards the path into the loop takes (`Kernel.guardsTo`, as `Kernel.loopPins`); with `i` no parameter
of `bs`. The footprint's buffers are the written buffer of parameter `i` of extent `q * S * size`
(`Kernel.Extent.mul`) then `bs`, its one scalar is `q` of width `wq` below `2 ^ (wq - 1)`, its
launch test is `Kernel.loopLaunch P fn S w`, with no map. Its theorems are `Kernel.footLoopOf_some`,
`Kernel.footLoopOf_covers` and `Kernel.footLoopOf_store`. -/
def Kernel.footLoopOf (P : Program) (fn : Func) (c : Bool) (fuel : Nat) :
    Option Kernel.Foot := do
  let (C, F) ← (Kernel.loopOf P fn c).toOption
  let [L] := C.loops | none
  let (_, _, Sx) ← L.X.head?
  let (lbl, pc, v, r) ← Kernel.oneStore Sx.effs
  guard ((Kernel.keptRegs fn C L).contains r)
  let w ← Kernel.ctrWidth fn F
  let bs ← Kernel.roundBufs P fn fuel F w (Kernel.loopBases P fn fuel C L)
    (Kernel.loopPins P fn fuel C L) L []
  let (i, S, w', size, sp, a) ← Kernel.outStore P fn fuel (Kernel.inCtx C)
    (.store lbl pc v (Kernel.regOut (Kernel.inLast C).2.2 r))
  let (q, wq) ← Kernel.rowBound P fn fuel
    (Kernel.guardsTo [] [] (Kernel.inLast C).1 ((C.l, C.ds, C.S) :: C.E).dropLast)
  guard (bs.all fun x => x.param != i && !x.writes)
  some ⟨⟨i, .mul (.mul (.word q) (.const S)) (.const size), a, false, true, sp, false, none⟩ :: bs,
    [⟨q, wq, 2 ^ (wq - 1)⟩], Kernel.loopLaunch P fn S w', [], [], []⟩

/-- **What `Kernel.footLoopOf` reads**, for every program `P`, kernel `fn`, flag `c`, fuel and
footprint `Fo` it gives: `Kernel.loopOf P fn c` reads a chain `C` with one loop `L` and the loop
`F`, the path out's first block `(lx, dx, Sx)` has loads and one store, of `v` through register `r`
(`Kernel.oneStore`), a register the rounds keep (`Kernel.keptRegs`), whose statement is a store at
space `sp` and alignment `a`, and `Kernel.cellStore` reads the store through `r`'s operand at the
end of the path into the loop (`Kernel.regOut` of `Kernel.inLast`), in that path's context
(`Kernel.inCtx`), as `(i, S, w', size)`; the round's buffers are `bs`, none of parameter `i`;
`Kernel.rowBound` reads `(q, wq)` off the path into the loop's guards; and `Fo` is the footprint of
those. -/
theorem Kernel.footLoopOf_some {P : Program} {fn : Func} {c : Bool} {fuel : Nat} {Fo : Kernel.Foot}
    (h : Kernel.footLoopOf P fn c fuel = some Fo) :
    ∃ C F L lx dx Sx X' lbl pc v r w bs d t sp pv a md i S w' size q wq,
      Kernel.loopOf P fn c = .ok (C, F) ∧ C.loops = [L] ∧ L.X = (lx, dx, Sx) :: X' ∧
      Kernel.oneStore Sx.effs = some (lbl, pc, v, r) ∧ r ∈ Kernel.keptRegs fn C L ∧
      Kernel.ctrWidth fn F = some w ∧
      Kernel.roundBufs P fn fuel F w (Kernel.loopBases P fn fuel C L)
        (Kernel.loopPins P fn fuel C L) L [] = some bs ∧
      fn.stmtAt lbl pc = some ⟨d, .store false t (.mk (.ptr sp) pv) (some a), md⟩ ∧
      Kernel.cellStore P fn fuel (Kernel.inCtx C)
        (.store lbl pc v (Kernel.regOut (Kernel.inLast C).2.2 r)) = some (i, S, w', size) ∧
      Kernel.rowBound P fn fuel
        (Kernel.guardsTo [] [] (Kernel.inLast C).1 ((C.l, C.ds, C.S) :: C.E).dropLast) =
          some (q, wq) ∧
      (∀ x ∈ bs, x.param ≠ i ∧ x.writes = false) ∧
      Fo = ⟨⟨i, .mul (.mul (.word q) (.const S)) (.const size), a, false, true, sp, false,
          none⟩ :: bs, [⟨q, wq, 2 ^ (wq - 1)⟩], Kernel.loopLaunch P fn S w', [], [], []⟩ := by
  unfold Kernel.footLoopOf at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨⟨C, F⟩, hl, h⟩ := h
  have hl' : Kernel.loopOf P fn c = .ok (C, F) := by
    revert hl
    cases Kernel.loopOf P fn c with
    | error => intro h; cases h
    | ok r => intro h; cases h; rfl
  dsimp only at h
  split at h
  next L hL =>
    obtain ⟨⟨lx, dx, Sx⟩, hX, h⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨X', hX'⟩ := List.head?_eq_some_iff.1 hX
    dsimp only at h
    obtain ⟨⟨lbl, pc, v, r⟩, he, h⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨u₀, hk, h0⟩ := Option.bind_eq_some_iff.1 h
    have hkr : (Kernel.keptRegs fn C L).contains r = true := by
      revert hk
      cases (Kernel.keptRegs fn C L).contains r with
      | false => intro h; cases h
      | true => intro _; rfl
    obtain ⟨w, hw, h1⟩ := Option.bind_eq_some_iff.1 h0
    obtain ⟨bs, hbs, h2⟩ := Option.bind_eq_some_iff.1 h1
    obtain ⟨⟨i, S, w', size, sp, a⟩, ho, h3⟩ := Option.bind_eq_some_iff.1 h2
    obtain ⟨⟨q, wq⟩, hrb, h4⟩ := Option.bind_eq_some_iff.1 h3
    obtain ⟨u, hgd, h5⟩ := Option.bind_eq_some_iff.1 h4
    have hall : (bs.all fun x => x.param != i && !x.writes) = true := by
      revert hgd
      cases (bs.all fun x => x.param != i && !x.writes) with
      | false => intro h; cases h
      | true => intro _; rfl
    obtain ⟨lbl', pc', v', p', d, t, pv, md, he', hs, hc⟩ := Kernel.outStore_some ho
    cases he'
    refine ⟨C, F, L, lx, dx, Sx, X', lbl, pc, v, r, w, bs, d, t, sp, pv, a, md, i, S, w', size,
      q, wq, hl', hL, hX', he, List.contains_iff_mem.1 hkr, hw, hbs, hs, hc, hrb,
      fun x hx => ?_, (Option.some.inj h5).symm⟩
    have := List.all_eq_true.1 hall x hx
    simpa using this
  next => cases h

/-- **The footprint's buffers cover the round's**, for every program `P`, kernel `fn`, flag `c`,
fuel and footprint `Fo` that `Kernel.footLoopOf` gives: `Kernel.loopOf P fn c` reads a chain `C`
with the one loop `L` and the loop `F` at counter width `w`, and each buffer of the round's buffers
`Kernel.roundBufs` reads there is covered by a buffer of `Fo` (`Kernel.FootBuf.Covers.refl`), the
premise `hcvF` of `Kernel.roundBufs_full`. -/
theorem Kernel.footLoopOf_covers {P : Program} {fn : Func} {c : Bool} {fuel : Nat}
    {Fo : Kernel.Foot}
    (h : Kernel.footLoopOf P fn c fuel = some Fo) :
    ∃ C F L w bs, Kernel.loopOf P fn c = .ok (C, F) ∧ C.loops = [L] ∧
      Kernel.ctrWidth fn F = some w ∧
      Kernel.roundBufs P fn fuel F w (Kernel.loopBases P fn fuel C L)
        (Kernel.loopPins P fn fuel C L) L [] = some bs ∧
      ∀ x ∈ bs, ∃ e ∈ Fo.bufs, x.Covers e := by
  obtain ⟨C, F, L, -, -, -, -, -, -, -, -, w, bs, -, -, -, -, -, -, -, -, -, -, -, -, hl, hL, -,
    -, -, hw, hbs, -, -, -, -, rfl⟩ := Kernel.footLoopOf_some h
  exact ⟨C, F, L, w, bs, hl, hL, hw, hbs, fun x hx =>
    ⟨x, List.mem_cons_of_mem _ hx, Kernel.FootBuf.Covers.refl x⟩⟩

/-- **The path out's store is inside the footprint**, for every program `P`, kernel `fn`, fuel,
footprint `Fo` that `Kernel.footLoopOf` gives (from the chain `C` whose path into the loop is
`(C.l, C.ds, C.S) :: (ps ++ [(l', ds', S')])`, the one loop `L` and the path out's first block
`Sx`), arguments `args` and memory `m` of its caller's side (`Kernel.Foot.Pre`), valid launch `Lc`
of its launch test, thread number `n`, and valuation `V` of `P`, `fn` and thread `n`'s environment
whose registers naming the scalar's parameter hold its argument, with the blocks of
`(C.l, C.ds, C.S) :: ps` exiting without `phi`s and the guards of the path into the loop holding
along it, its last exit made `ret` (`Kernel.guardParts_bits`' form, `Kernel.roundBufs_full`'s
`hg`): the store of `v` through `p` of `Sx` stores through a register `r` the rounds keep, to a
written buffer `o` of `Fo` whose space and alignment are the store's; the cell `Kernel.cellXY Lc S
n`'s `size` bytes, `size` the stored size of the store's type, are inside `o`'s extent (the row
below the scalar's argument, `Kernel.rowBound_lt`, the column below `S`, `Kernel.twoDAt_col`);
and if `r`'s operand at the end of the path into the loop (`Kernel.regOut S' r`) has a value
there, its node is a `getelementptr` on parameter `o.param`'s base at an index whose value is the
i64 word of that cell (`Kernel.cellStore_cell`, `Kernel.retHead_path`). For all programs. -/
theorem Kernel.footLoopOf_store {P : Program} {fn : Func} {c : Bool} {fuel : Nat} {Fo : Kernel.Foot}
    (h : Kernel.footLoopOf P fn c fuel = some Fo) {C : LoopChain} {F : Kernel.FootLoop}
    (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg} (hL : C.loops = [L])
    {lx : Nat} {dx : List Cond} {Sx : Summary} {X' : List (Nat × List Cond × Summary)}
    (hX : L.X = (lx, dx, Sx) :: X') {ps : List (Nat × List Cond × Summary)} {l' : Nat}
    {ds' : List Cond} {S' : Summary} (hC : C.E = ps ++ [(l', ds', S')])
    (hx : ∀ b ∈ (C.l, C.ds, C.S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    {args : List Val} {m : Mem} (hPre : Fo.Pre fn P.layout args m)
    {Lc : Launch} (hv : Lc.Valid) (hLc : Fo.launch Lc = true) {n : Nat} {V : Valuation}
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = Lc.env n)
    (hg : ∀ g ∈ Kernel.guardsTo [] [] (Kernel.inLast C).1 ((C.l, C.ds, C.S) :: C.E).dropLast,
      ∃ ps₁, ps₁ <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
        g.1 = (((C.l, C.ds, C.S) :: ps₁).map (·.2.2)).reverse ∧
        ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false C.l C.S ps₁).1
          (vals (V.lastWith false C.l C.S ps₁).1 (V.lastWith false C.l C.S ps₁).2.2.nodes) =
            .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hr : ∀ s ∈ Fo.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v))
    {lbl pc : Nat} {v p : SVal} (he : SEff.store lbl pc v p ∈ Sx.effs) :
    ∃ r, p = .reg r ∧ r ∈ Kernel.keptRegs fn C L ∧ ∃ o ∈ Fo.bufs, o.writes = true ∧
      ∃ d t tv pv md S size, fn.stmtAt lbl pc =
        some ⟨d, .store false ⟨t, tv⟩ (.mk (.ptr o.space) pv) (some o.align), md⟩ ∧
      size = P.layout.stored t ∧ Kernel.cellXY Lc S n * size + size ≤ o.extent.eval args ∧
      ∀ y, (Kernel.regOut S' r).eval (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1
          (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).2.2.nodes) = .ok y →
      ∃ qs glbl gpc base idx, qs <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
        Kernel.nodeOf fuel (Kernel.inCtx C) (Kernel.regOut S' r) =
          some ((((C.l, C.ds, C.S) :: qs).map (·.2.2)).reverse, .gep glbl gpc base idx) ∧
        Kernel.bufParam P.layout fn fuel (((C.l, C.ds, C.S) :: qs).map (·.2.2)).reverse base =
          some o.param ∧
        idx.eval (V.lastWith false C.l C.S qs).1
          (vals (V.lastWith false C.l C.S qs).1 (V.lastWith false C.l C.S qs).2.2.nodes) =
          .ok (.bits 64 (BitVec.ofNat 64 (Kernel.cellXY Lc S n))) := by
  obtain ⟨C', F', L', lx', dx', Sx', X'', lbl', pc', v', r, w, bs, d, t, sp, pv, a, md, i, S, w',
    size, q, wq, hl', hL', hX', he', hkr, -, -, hs, hc, hrb, -, rfl⟩ := Kernel.footLoopOf_some h
  rw [hl] at hl'
  simp only [Except.ok.injEq, Prod.mk.injEq] at hl'
  obtain ⟨rfl, rfl⟩ := hl'
  rw [hL] at hL'
  simp only [List.cons.injEq, and_true] at hL'
  subst hL'
  rw [hX] at hX'
  simp only [List.cons.injEq, Prod.mk.injEq] at hX'
  obtain ⟨⟨rfl, rfl, rfl⟩, rfl⟩ := hX'
  rcases (Kernel.oneStore_some he').2 _ he with ⟨_, _, _, hld⟩ | hst
  · cases hld
  rw [SEff.store.injEq] at hst
  obtain ⟨rfl, rfl, rfl, rfl⟩ := hst
  have hin : Kernel.inLast C = (l', ds', S') := by simp [Kernel.inLast, hC]
  have hctx : Kernel.inCtx C = (((C.l, C.ds, C.S) ::
      (ps ++ [(l', ds', { S' with exit := .ret })])).map (·.2.2)).reverse := by
    rw [Kernel.inCtx, hC]
    exact (Kernel.retHead_path V C.l C.ds C.S ps l' ds' S').1
  rw [hin, hctx] at hc
  have hx' := Kernel.retHead_exit l' ds' S' hx
  have hLc' : Kernel.cellTest S w' Lc = true := by
    simp only [Kernel.loopLaunch, Bool.and_eq_true] at hLc
    exact hLc.2
  have h2 : Kernel.twoDAt S Lc = true := by
    simp only [Kernel.cellTest, Bool.and_eq_true] at hLc'
    exact hLc'.1
  obtain ⟨cv, hcv, hcb⟩ := hPre.scalars _ (List.mem_singleton_self _)
  dsimp only at cv hcv hcb
  have hrow := Kernel.rowBound_lt hrb hv hx' hg hP hfn hE (cv := cv) (fun r hq => by
    obtain ⟨v', hv', -, hreg⟩ := hr _ (List.mem_singleton_self _) r hq
    dsimp only at v' hv' hreg
    rw [hcv] at hv'
    cases hv'
    exact hreg) hcb
  have hcol := Kernel.twoDAt_col hv h2 n
  obtain ⟨_, _, _, _, _, t₁, tv₁, _, _, _, _, _, _, _, _, _, _, _, he₁, hs₁, hg₁, -, -⟩ :=
    Kernel.cellStore_some hc
  cases he₁
  rw [hs] at hs₁
  cases hs₁
  obtain ⟨-, -, -, -, -, hsz, -⟩ := Kernel.gepOf_some hg₁
  refine ⟨r, rfl, hkr, _, List.mem_cons_self, rfl, d, _, _, pv, md, S, size, hs, hsz, ?_,
    fun y hy => ?_⟩
  · have hM : Kernel.wordArg args q = cv.toNat := by simp only [Kernel.wordArg, hcv]
    simp only [Kernel.Extent.eval, hM]
    have h1 : (Lc.index n .x + 1) * S ≤ cv.toNat * S := Nat.mul_le_mul_right _ hrow
    have h3 : Kernel.cellXY Lc S n + 1 ≤ cv.toNat * S := by
      simp only [Kernel.cellXY]
      rw [Nat.add_mul, Nat.one_mul] at h1
      omega
    calc Kernel.cellXY Lc S n * size + size = (Kernel.cellXY Lc S n + 1) * size := by
          rw [Nat.add_mul, Nat.one_mul]
      _ ≤ cv.toNat * S * size := Nat.mul_le_mul_right _ h3
  · obtain ⟨e1, e2, e3⟩ := Kernel.retHead_path V C.l C.ds C.S ps l' ds' S'
    rw [← e2, ← e3] at hy
    obtain ⟨qs, glbl, gpc, base, idx, hq, hnd, hb, hix⟩ :=
      Kernel.cellStore_cell hx' hc hv hLc' hP hfn hE hy
    exact ⟨qs, glbl, gpc, base, idx, hq, hctx ▸ hnd, hb, hix⟩

end MojoProof.Sym
