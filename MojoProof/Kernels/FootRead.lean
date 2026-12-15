import MojoProof.Kernels.FootPre

/-!
# The readers of a footprint's operands

The definitions `Sym.Kernel.footOf` (MojoProof/Kernels/Foot.lean) reads a kernel's paths with,
each for every program and kernel: where a register's entry comes from along a path
(`Sym.Kernel.chaseReg`, `Sym.Kernel.resolve`, `Sym.Kernel.nodeOf`, `Sym.Kernel.keyOf`), the
parameter a register names (`Sym.Kernel.paramOf`), a buffer's base (`Sym.Kernel.copyLoad`,
`Sym.Kernel.copyAt`, `Sym.Kernel.bufBase`, `Sym.Kernel.bufParam`), the special registers and the
global index (`Sym.Kernel.sregOf`, `Sym.Kernel.isSreg`, `Sym.Kernel.isGidx`, `Sym.Kernel.isGidx32`,
`Sym.Kernel.indexKey`, `Sym.Kernel.cellOf`, `Sym.Kernel.idxTest`), a guard's count
(`Sym.Kernel.guardCount`, `Sym.Kernel.guardConst`, `Sym.Kernel.guardBound`,
`Sym.Kernel.guardProd`, `Sym.Kernel.prodExt`), the data types (`Sym.Kernel.dataTy`), and:

* `Sym.Kernel.countBound w tw`: a count's bound at its width `w` and its index's truncation
  width `tw`, below `2 ^ (w - 1)` and at most `2 ^ (t - 1)` (`Sym.Kernel.countBound_lt`).
* `Sym.Kernel.idxUb`: an upper bound on an integer operand of a block of a path
  (`Sym.Kernel.IdxBnd`: a term of the arguments, the word's width, whether the value is the
  term's, and the obligations, each a term below a power of 2, under which it holds), read from
  the guards the path takes and the operand's nodes by rules for every program
  (`Sym.Kernel.idxNode`, `Sym.Kernel.idxStep`, `Sym.Kernel.idxGuard`; the rules and their theorem,
  `Sym.Kernel.idxUb_holds`, are in MojoProof/Kernels/FootIdxEval.lean).
* `Sym.Kernel.offStep`, `Sym.Kernel.isBase32`, `Sym.Kernel.offOf` and `Sym.Kernel.offKey`: the
  32-bit global index in either order of its operands, and that index plus a literal offset with
  the offset, keyed at the 64-bit extension an address takes (their theorems, `Sym.Kernel.offOf_ok`,
  `Sym.Kernel.offOf_eval` and `Sym.Kernel.offKey_eval`, are in MojoProof/Kernels/FootOff.lean);
  `Sym.Kernel.footOf` does not read them yet.
* `Sym.Kernel.chaseReg_lastWith` and `Sym.Kernel.resolve_lastWith`: along a path whose blocks
  exit without `phi`s, at the entry valuation of its last block (`Valuation.lastWith false`), a
  register holds the path's start's value or the value of the entry `Kernel.chaseReg` finds,
  at the entry valuation of the block that sets it, and an operand has the value of what
  `Kernel.resolve` gives; on every valuation.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **Where a register's entry comes from along a path**: for the summaries `pre` of the blocks
before a block, the latest first, the first of them that sets register `r` (`Summary.regs`),
with the blocks before it, and `r`'s entry there; `none` when none of them sets it (the
register holds at the block what it held at the path's start). -/
def Kernel.chaseReg (r : Nat) : List Summary → Option (List Summary × SVal)
  | [] => none
  | S :: pre => match S.regs.lookup r with
    | some v => some (S :: pre, v)
    | none => Kernel.chaseReg r pre

/-- **An operand along a path, its registers followed back**: for an operand `v` of the block
whose summary heads `ctx` (the blocks before it after it, the latest first), at most `fuel`
registers followed: `.inl r` when `v` is a register that no block of the path before sets (the
path's start holds it, a parameter at the entry block), and `.inr (ctx', v')` with `v'` no
register when `v` is `v'` of the block heading `ctx'` (the block itself when `v` is not a
register). -/
def Kernel.resolve : Nat → List Summary → SVal → Option (Nat ⊕ (List Summary × SVal))
  | fuel + 1, _ :: pre, .reg r => match Kernel.chaseReg r pre with
    | none => some (.inl r)
    | some (ctx', v) => Kernel.resolve fuel ctx' v
  | _, _, .reg _ => none
  | _, ctx, v => some (.inr (ctx, v))

/-- **The node an operand is along a path**: `Kernel.resolve`'s operand when it is node `j` of
its block's table, with the blocks from it; `none` for a register of the path's start, a
constant, or a node past the table. -/
def Kernel.nodeOf (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option (List Summary × SNode) :=
  match Kernel.resolve fuel ctx v with
  | some (.inr (S :: pre, .node j)) => S.nodes[j]?.map fun nd => (S :: pre, nd)
  | _ => none

/-- **A register chased back is set at most as many blocks back as there are**, for every
register `r`, summaries `pre`, context `ctx` and entry `v`: when `Kernel.chaseReg r pre` gives
`(ctx, v)`, `ctx` is no longer than `pre`. -/
theorem Kernel.chaseReg_length {r : Nat} :
    ∀ {pre ctx : List Summary} {v : SVal}, Kernel.chaseReg r pre = some (ctx, v) →
      ctx.length ≤ pre.length
  | [], _, _, h => by simp [Kernel.chaseReg] at h
  | S :: pre, ctx, v, h => by
    simp only [Kernel.chaseReg] at h
    split at h
    · cases h; exact Nat.le_refl _
    · exact Nat.le_succ_of_le (Kernel.chaseReg_length h)

/-- **An operand resolved along a path is itself or one of an earlier block**, for every fuel,
contexts `ctx`, `ctx'` and operands `v`, `v'`: when `Kernel.resolve fuel ctx v` gives
`.inr (ctx', v')`, either `ctx'` is `ctx` and `v'` is `v`, or `ctx'` is shorter than `ctx` (a
register followed back to a block before, `Kernel.chaseReg_length`). -/
theorem Kernel.resolve_short : ∀ (fuel : Nat) {ctx ctx' : List Summary} {v v' : SVal},
    Kernel.resolve fuel ctx v = some (.inr (ctx', v')) →
      ctx' = ctx ∧ v' = v ∨ ctx'.length < ctx.length := by
  intro fuel
  induction fuel with
  | zero =>
    intro ctx ctx' v v' h
    cases v with
    | reg r => simp [Kernel.resolve] at h
    | _ =>
      simp only [Kernel.resolve, Option.some.injEq, Sum.inr.injEq, Prod.mk.injEq] at h
      exact .inl ⟨h.1.symm, h.2.symm⟩
  | succ n ih =>
    intro ctx ctx' v v' h
    cases ctx with
    | nil =>
      cases v with
      | reg r => simp [Kernel.resolve] at h
      | _ =>
        simp only [Kernel.resolve, Option.some.injEq, Sum.inr.injEq, Prod.mk.injEq] at h
        exact .inl ⟨h.1.symm, h.2.symm⟩
    | cons S pre =>
      cases v with
      | reg r =>
        simp only [Kernel.resolve] at h
        split at h
        · cases h
        · rename_i c u hc
          refine .inr (Nat.lt_of_le_of_lt ?_ (Nat.lt_succ_of_le (Kernel.chaseReg_length hc)))
          rcases ih h with ⟨rfl, -⟩ | hl
          · exact Nat.le_refl _
          · exact Nat.le_of_lt hl
      | _ =>
        simp only [Kernel.resolve, Option.some.injEq, Sum.inr.injEq, Prod.mk.injEq] at h
        exact .inl ⟨h.1.symm, h.2.symm⟩

/-- **The last block of a path joined to another**, for every flag, valuation `V`, label `l`,
summary `S` and paths `ps` and `qs`: the last block of `(l, ds, S) :: (ps ++ qs)` from `V` is
that of `qs` from the last block of `(l, ds, S) :: ps`, its entry valuation, label and summary
(`Valuation.lastWith`). -/
theorem Valuation.lastWith_append (c : Bool) : ∀ (V : Valuation) (l : Nat) (S : Summary)
    (ps qs : List (Nat × List Cond × Summary)),
    V.lastWith c l S (ps ++ qs) =
      (V.lastWith c l S ps).1.lastWith c (V.lastWith c l S ps).2.1 (V.lastWith c l S ps).2.2 qs
  | _, _, _, [], _ => rfl
  | V, l, S, (l', _, S') :: ps, qs => Valuation.lastWith_append c (V.intoWith c l S) l' S' ps qs

/-- **The context of a path's last block**, for every flag, valuation, label, conditions,
summary and path: the summaries of the path `(l, ds, S) :: ps`, the latest first (the list
`Kernel.pathAccs` gives a block's accesses), start with the last block's summary
(`Valuation.lastWith`). -/
theorem Valuation.lastWith_ctx (c : Bool) (V : Valuation) (l : Nat) (ds : List Cond)
    (S : Summary) (ps : List (Nat × List Cond × Summary)) :
    ∃ pre, (((l, ds, S) :: ps).map (·.2.2)).reverse = (V.lastWith c l S ps).2.2 :: pre := by
  induction ps using List.reverseRecOn with
  | nil => exact ⟨[], rfl⟩
  | append_singleton qs q _ =>
    refine ⟨(((l, ds, S) :: qs).map (·.2.2)).reverse, ?_⟩
    rw [← List.cons_append, List.map_append, List.reverse_append, Valuation.lastWith_append]
    rfl

/-- **A register chased back along a path holds the value of its entry**, for every flag `c`,
valuation `V`, label `l`, conditions, summary `S`, path `ps` whose blocks before the last exit
without `phi`s (no `Exit.phi`), and register `r`: at the entry valuation of the path's last block
(`Valuation.lastWith c`, with `fmul contract` or not: a block's registers are its entries'
values on `vals` at either flag), `r` holds `V`'s value of it when no block before sets it
(`Kernel.chaseReg` gives `none` on the summaries before, the latest first), and otherwise the
value of the entry `v` that `Kernel.chaseReg` finds, at the entry valuation of the block that
sets it: the last block of a prefix `qs` of `ps`, with the context `Kernel.chaseReg` gives.
On every valuation, not only along a run. -/
theorem Kernel.chaseReg_lastWithAt (c : Bool) {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e) (r : Nat) :
    match Kernel.chaseReg r (((l, ds, S) :: ps).map (·.2.2)).reverse.tail with
    | none => (V.lastWith c l S ps).1.regs r = V.regs r
    | some (ctx, v) => ∃ qs, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
        (V.lastWith c l S ps).1.regs r = (v.eval (V.lastWith c l S qs).1
          (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes)).toOption := by
  induction ps using List.reverseRecOn with
  | nil => exact rfl
  | append_singleton qs q ih =>
    have hd : ((l, ds, S) :: (qs ++ [q])).dropLast = (l, ds, S) :: qs := by
      rw [← List.cons_append, List.dropLast_concat]
    rw [hd] at hx
    have ih := ih fun b hb => hx b (List.mem_of_mem_dropLast hb)
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx c V l ds S qs
    have hc : (((l, ds, S) :: (qs ++ [q])).map (·.2.2)).reverse.tail =
        (V.lastWith c l S qs).2.2 :: pre := by
      rw [← List.cons_append, List.map_append, List.reverse_append, hpre]; rfl
    have hlast : (V.lastWith c l S (qs ++ [q])).1 =
        (V.lastWith c l S qs).1.intoWith c (V.lastWith c l S qs).2.1
          (V.lastWith c l S qs).2.2 := by
      rw [Valuation.lastWith_append]; rfl
    have hS : ∀ x d e, (V.lastWith c l S qs).2.2.exit ≠ .phi x d e := by
      have hm : (V.lastWith c l S qs).2.2 ∈ ((l, ds, S) :: qs).map (·.2.2) := by
        rw [← List.mem_reverse, hpre]; exact List.mem_cons_self
      obtain ⟨b, hb, he⟩ := List.mem_map.1 hm
      rw [← he]; exact hx b hb
    have hinto : ((V.lastWith c l S qs).1.intoWith c (V.lastWith c l S qs).2.1
        (V.lastWith c l S qs).2.2).regs r =
        regVal (V.lastWith c l S qs).1
          (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes)
          (V.lastWith c l S qs).2.2.regs r := by
      unfold Valuation.intoWith
      cases hxe : (V.lastWith c l S qs).2.2.exit with
      | phi x d e => exact absurd hxe (hS x d e)
      | _ => rfl
    rw [hc, hlast, hinto]
    unfold regVal
    cases hv : (V.lastWith c l S qs).2.2.regs.lookup r with
    | some v =>
      simp only [Kernel.chaseReg, hv]
      exact ⟨qs, List.prefix_append qs [q], hpre, rfl⟩
    | none =>
      simp only [Kernel.chaseReg, hv]
      rw [hpre] at ih
      simp only [List.tail_cons] at ih
      rcases hch : Kernel.chaseReg r pre with _ | ⟨ctx, v⟩
      · simp only [hch] at ih ⊢; exact ih
      · simp only [hch] at ih ⊢
        obtain ⟨qs', hq, he, hr⟩ := ih
        exact ⟨qs', hq.trans (List.prefix_append qs [q]), he, hr⟩


/-- **A register chased back along a path holds the value of its entry**,
`Kernel.chaseReg_lastWithAt` at flag false: for every valuation `V`, label `l`, conditions,
summary `S`, path `ps` whose blocks before the last exit without `phi`s (no `Exit.phi`), and
register `r`: at the entry valuation of the path's last block
(`Valuation.lastWith false`), `r` holds `V`'s value of it when no block before sets it
(`Kernel.chaseReg` gives `none` on the summaries before, the latest first), and otherwise the
value of the entry `v` that `Kernel.chaseReg` finds, at the entry valuation of the block that
sets it: the last block of a prefix `qs` of `ps`, with the context `Kernel.chaseReg` gives.
On every valuation, not only along a run. -/
theorem Kernel.chaseReg_lastWith {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e) (r : Nat) :
    match Kernel.chaseReg r (((l, ds, S) :: ps).map (·.2.2)).reverse.tail with
    | none => (V.lastWith false l S ps).1.regs r = V.regs r
    | some (ctx, v) => ∃ qs, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
        (V.lastWith false l S ps).1.regs r = (v.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)).toOption :=
  Kernel.chaseReg_lastWithAt false hx r

/-- **A prefix's blocks before its last are the path's**, for every entry `a`, paths `qs` and
`ps` with `qs` a prefix of `ps`, and entry `b`: `b` in `(a :: qs).dropLast` is in
`(a :: ps).dropLast`. -/
theorem Kernel.mem_dropLast_prefix {α : Type} {a b : α} {qs ps : List α} (hq : qs <+: ps)
    (hb : b ∈ (a :: qs).dropLast) : b ∈ (a :: ps).dropLast := by
  obtain ⟨t, rfl⟩ := hq
  cases t with
  | nil => simpa using hb
  | cons x t =>
    rw [← List.cons_append, List.dropLast_append_of_ne_nil (List.cons_ne_nil x t)]
    exact List.mem_append_left _ (List.dropLast_subset _ hb)

/-- **An operand resolved along a path has the value of what it resolves to**, for every flag
`c`, valuation `V`, label `l`, conditions, summary `S`, fuel, path `ps` whose blocks before the
last exit without `phi`s (no `Exit.phi`; the last block's exit is not read), and operand `v` of
the path's last block: at the entry valuations (`Valuation.lastWith c`) and node values
(`vals`) of the blocks, `v`'s value (as an `Option`) is `V`'s value of register `r` when
`Kernel.resolve` gives `.inl r` (a register no block before sets), and the value of `v'` at the
last block of a prefix `qs` of `ps` when it gives `.inr (ctx, v')`, `ctx` that block's context
(by `Kernel.chaseReg_lastWithAt` at each register followed). On every valuation, not only
along a run. -/
theorem Kernel.resolve_lastWithAt (c : Bool) {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} (fuel : Nat) : ∀ {ps : List (Nat × List Cond × Summary)},
    (∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e) → ∀ v : SVal,
    match Kernel.resolve fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v with
    | some (.inl r) => (v.eval (V.lastWith c l S ps).1
        (vals (V.lastWith c l S ps).1 (V.lastWith c l S ps).2.2.nodes)).toOption =
          V.regs r
    | some (.inr (ctx, v')) => ∃ qs, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
        (v.eval (V.lastWith c l S ps).1
          (vals (V.lastWith c l S ps).1 (V.lastWith c l S ps).2.2.nodes)).toOption =
        (v'.eval (V.lastWith c l S qs).1
          (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes)).toOption
    | none => True := by
  induction fuel with
  | zero =>
    intro ps _ v
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx c V l ds S ps
    rw [hpre]
    cases v with
    | reg r => simp only [Kernel.resolve]
    | _ => simp only [Kernel.resolve]; exact ⟨ps, List.prefix_refl ps, hpre, rfl⟩
  | succ n ih =>
    intro ps hx v
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx c V l ds S ps
    rw [hpre]
    cases v with
    | reg r =>
      have hc := Kernel.chaseReg_lastWithAt c (V := V) hx r
      rw [hpre] at hc
      simp only [List.tail_cons] at hc
      have hr : ((SVal.reg r).eval (V.lastWith c l S ps).1
          (vals (V.lastWith c l S ps).1 (V.lastWith c l S ps).2.2.nodes)).toOption =
          (V.lastWith c l S ps).1.regs r := by
        simp only [SVal.eval]
        cases (V.lastWith c l S ps).1.regs r <;> rfl
      simp only [Kernel.resolve]
      rcases hch : Kernel.chaseReg r pre with _ | ⟨ctx', v'⟩
      · simp only [hch] at hc ⊢
        rw [hr]; exact hc
      · simp only [hch] at hc ⊢
        obtain ⟨qs, hq, rfl, he⟩ := hc
        have hi := ih (ps := qs) (fun b hb => hx b (Kernel.mem_dropLast_prefix hq hb)) v'
        revert hi
        rcases hres : Kernel.resolve n (((l, ds, S) :: qs).map (·.2.2)).reverse v'
          with _ | (r' | ⟨ctx'', v''⟩)
        · simp only [hres]; exact fun _ => trivial
        · simp only [hres]; intro h; rw [hr, he]; exact h
        · simp only [hres]
          rintro ⟨qs', hq', hc', he'⟩
          exact ⟨qs', hq'.trans hq, hc', by rw [hr, he, he']⟩
    | _ => simp only [Kernel.resolve]; exact ⟨ps, List.prefix_refl ps, hpre, rfl⟩

/-- **An operand resolved along a path has the value of what it resolves to**,
`Kernel.resolve_lastWithAt` at flag false with every block's exit asked, for every valuation
`V`, label `l`, conditions, summary `S`, fuel, path `ps` whose blocks exit without `phi`s (no
`Exit.phi`), and operand `v` of the path's last block: at the entry valuations
(`Valuation.lastWith false`) and node values (`vals`) of the blocks, `v`'s value (as an
`Option`) is `V`'s value of register `r` when `Kernel.resolve` gives `.inl r` (a register no
block before sets), and the value of `v'` at the last block of a prefix `qs` of `ps` when it
gives `.inr (ctx, v')`, `ctx` that block's context (by `Kernel.resolve_lastWithAt` at flag
false, which follows each register by `Kernel.chaseReg_lastWithAt`). On every valuation, not only
along a run. -/
theorem Kernel.resolve_lastWith {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    (fuel : Nat) : ∀ {ps : List (Nat × List Cond × Summary)},
    (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) → ∀ v : SVal,
    match Kernel.resolve fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v with
    | some (.inl r) => (v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)).toOption =
          V.regs r
    | some (.inr (ctx, v')) => ∃ qs, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
        (v.eval (V.lastWith false l S ps).1
          (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)).toOption =
        (v'.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)).toOption
    | none => True := fun hx =>
  Kernel.resolve_lastWithAt false fuel fun b hb => hx b (List.mem_of_mem_dropLast hb)

/-- **An operand's key along a path**, to compare two operands of the path: `.inl r` for a
register of the path's start, and `.inr (n, v)` for operand `v` of the block with `n` blocks
before it (`Kernel.resolve`). -/
def Kernel.keyOf (fuel : Nat) (ctx : List Summary) (v : SVal) : Option (Nat ⊕ (Nat × SVal)) :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => some (.inl r)
  | some (.inr (ctx', v')) => some (.inr (ctx'.length, v'))
  | none => none

/-- **The parameter of a register of the path's start**: the position in `fn.params` of the
parameter named `r`. -/
def Kernel.paramOf (fn : Func) (r : Nat) : Option Nat :=
  fn.params.findIdx? (·.name == some r)

/-- **A load inside a `byval` copy**: whether a load of type `t` at alignment `al` with the
metadata `md`, through parameter `q` itself (offset 0 of its copy) as a pointer of address space
`sp`, stays inside the copy and is aligned there, and is no undefined behavior on the bytes the
copy holds: `sp` is 0 (the copy's space, `launchArgs`), the load has no `!noundef` (the one
attachment the semantics makes undefined behavior on a loaded value that is not defined,
`exec`; a copy's bytes are the caller's argument's encoding, which may hold `poison`, and
`!invariant.load` only marks the access in the trace), `q` is a buffer parameter
(`Param.buffer`) whose `byval` type `T` (`Param.byval?`) is `t` itself (the load reads the
whole copy, `l.stored T ≤ l.size T` bytes by `Layout.stored_le_size`, at the type the start
encoded it at: a load of a part of it at another type may read a pointer's bytes as an integer,
which `Layout.decode` refuses, and a load of an aggregate past the copy has store size 0), and
the load has an alignment `a` that divides `T`'s (`launchArgs` places the copy at `T`'s
alignment), and `T` is a struct (`Kernel.copyLoad_struct`: a copy's load is never a float's or
an integer's, so a float load is a buffer's). -/
def Kernel.copyLoad (l : Layout) (q : Param) (t : Ty) (sp : Nat) (al : Option Nat)
    (md : List (String × Nat)) : Bool :=
  sp == 0 && !md.any (·.1 == "noundef") && q.buffer && match q.byval?, al with
    | some T, some a => decide (t = T) && l.align T % a == 0 && (T matches .struct _)
    | _, _ => false

/-- **Whether a load is of a `byval` copy in the path's first block**, for program `P`, kernel
`fn`, fuel and the block heading `ctx`: the block is the path's first (`ctx` of one summary: the
load reads the thread's entry memory, where the start left the copy), the pointer `p` resolves
to the register `r` of a parameter `q` (`Kernel.paramOf`), and statement `pc` of block `lbl` of
`fn` is a load that `Kernel.copyLoad` accepts for `q` at an alignment that divides the generic
pointers' range (`Kernel.copyLoad_start`'s premises; `Kernel.bufParam` asks the same of a
buffer's copy). -/
def Kernel.copyAt (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (lbl pc : Nat)
    (p : SVal) : Bool :=
  match Kernel.resolve fuel ctx p, fn.stmtAt lbl pc with
  | some (.inl r), some ⟨_, .load _ t (.mk (.ptr sp) _) al, md⟩ =>
    ctx.length == 1 && 2 ^ (P.layout.ptr 0).1 % P.layout.alignOf al t == 0 &&
      (Kernel.paramOf fn r).any fun i =>
        fn.params[i]?.any fun q => Kernel.copyLoad P.layout q t sp al md
  | _, _ => false

/-- **The parameter whose argument names a buffer**, for layout `l` and a base operand `v` of the
block heading `ctx`: the parameter `i` when `v` is the first element (`extractvalue … 0`) of a
`load` through the copy of the buffer parameter `i` (`Param.buffer`: `byval` of a struct whose
first field is a pointer, as Mojo passes a `LayoutTensor`) in the path's first block (`ctx` of one
summary: the load reads the thread's entry memory, where the start left the copy), a load
`Kernel.copyLoad` accepts at an alignment that divides the generic pointers' range (so it reads
the start's encoding of the argument, `Kernel.copyLoad_start`), or `v` is the pointer parameter
`i` itself (`Param.pointer`); `none` otherwise. Both are what `Kernel.argBlock` reads.
`Kernel.bufParam` reads it through an `addrspacecast`. -/
def Kernel.bufBase (l : Layout) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option Nat :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => (Kernel.paramOf fn r).filter (fun i => fn.params[i]?.any Param.pointer)
  | some (.inr _) => match Kernel.nodeOf fuel ctx v with
    | some (ctx₁, .extract [0] a) => match Kernel.nodeOf fuel ctx₁ a with
      | some (ctx₂, .load lbl pc p) => match Kernel.resolve fuel ctx₂ p, fn.stmtAt lbl pc with
        | some (.inl r), some ⟨_, .load _ t (.mk (.ptr sp) _) al, md⟩ =>
          if ctx₂.length = 1 ∧ 2 ^ (l.ptr 0).1 % l.alignOf al t = 0 then
            (Kernel.paramOf fn r).filter fun i =>
              fn.params[i]?.any fun q => q.buffer && Kernel.copyLoad l q t sp al md
          else none
        | _, _ => none
      | _ => none
    | _ => none
  | none => none

/-- **What `Kernel.bufBase` reads**, for every layout `l`, function, fuel, context and operand
`v` it takes to parameter `i`: either `v` resolves to the register `r` of the pointer parameter
`i` (`Kernel.paramOf`, `Param.pointer`), or `v` is the node `extractvalue … 0` of the node
`load lbl pc p` of the block heading `ctx₂`, one summary (the path's first block), `p` resolving
there to the register `r` of the buffer parameter `i` (`Param.buffer`), and the load's statement
is a load that `Kernel.copyLoad` accepts for parameter `i` at an alignment that divides
`2 ^ (l.ptr 0).1`. -/
theorem Kernel.bufBase_some {l : Layout} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {v : SVal} {i : Nat} (h : Kernel.bufBase l fn fuel ctx v = some i) :
    (∃ r, Kernel.resolve fuel ctx v = some (.inl r) ∧ Kernel.paramOf fn r = some i ∧
      fn.params[i]?.any Param.pointer = true) ∨
    ∃ ctx₁ a ctx₂ lbl pc p r, Kernel.nodeOf fuel ctx v = some (ctx₁, .extract [0] a) ∧
      Kernel.nodeOf fuel ctx₁ a = some (ctx₂, .load lbl pc p) ∧
      Kernel.resolve fuel ctx₂ p = some (.inl r) ∧ Kernel.paramOf fn r = some i ∧
      fn.params[i]?.any Param.buffer = true ∧ ctx₂.length = 1 ∧
      ∃ q d vol t sp o al md, fn.params[i]? = some q ∧
        fn.stmtAt lbl pc = some ⟨d, .load vol t ⟨.ptr sp, o⟩ al, md⟩ ∧
        Kernel.copyLoad l q t sp al md = true ∧ 2 ^ (l.ptr 0).1 % l.alignOf al t = 0 := by
  unfold Kernel.bufBase at h
  split at h
  · rename_i r hr
    rw [Option.filter_eq_some_iff] at h
    exact .inl ⟨r, hr, h.1, h.2⟩
  · split at h
    · rename_i ctx₁ a hn
      split at h
      · rename_i ctx₂ lbl pc p hl
        split at h
        next r d vol t sp o al md hr hst =>
          split_ifs at h with hc
          rw [Option.filter_eq_some_iff] at h
          obtain ⟨hi, hq⟩ := h
          cases hp : fn.params[i]? with
          | none => rw [hp] at hq; cases hq
          | some q =>
            simp only [hp, Option.any_some, Bool.and_eq_true] at hq
            exact .inr ⟨ctx₁, a, ctx₂, lbl, pc, p, r, hn, hl, hr, hi, by simpa using hq.1,
              hc.1, q, d, vol, t, sp, o, al, md, rfl, hst, hq.2, hc.2⟩
        · cases h
      · cases h
    · cases h
  · cases h

/-- Whether statement `pc` of block `lbl` of `fn` is an `addrspacecast` of an operand written at
`ptr` or `ptr addrspace(1)` to `ptr` or `ptr addrspace(1)`: the generic space and the global
space, the spaces in which a buffer's block, of space 1 (`Mem.Buffer`), keeps its pointer
(`castV`, `Mem.castFrom`, `Mem.castSpace`: a cast from or to another space gives `poison` or is
unsupported; one of a pointer to block 0 faults). -/
def Kernel.spaceCast (fn : Func) (lbl pc : Nat) : Bool :=
  match fn.stmtAt lbl pc with
  | some ⟨_, .cast .addrspacecast (.mk s _) t, _⟩ =>
    decide (s = .ptr 0 ∨ s = .ptr 1) && decide (t = .ptr 0 ∨ t = .ptr 1)
  | _ => false

/-- **The parameter whose argument names a buffer, through an `addrspacecast`**, for layout `l`
and a base operand `v` of the block heading `ctx`: when `v` is the node of an `addrspacecast`
(`SNode.castAt` at a statement `Kernel.spaceCast` reads) of `a` in the block heading `ctx₁`,
`Kernel.bufBase`'s parameter of `a` there; otherwise `Kernel.bufBase`'s of `v`. Mojo's global
loads read through such a cast of a `LayoutTensor`'s pointer to space 1. -/
def Kernel.bufParam (l : Layout) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option Nat :=
  match Kernel.nodeOf fuel ctx v with
  | some (ctx₁, .castAt lbl pc _ a) =>
    if Kernel.spaceCast fn lbl pc then Kernel.bufBase l fn fuel ctx₁ a else none
  | _ => Kernel.bufBase l fn fuel ctx v

/-- **What `Kernel.bufParam` reads**, for every layout, function, fuel, context and operand `v`
it takes to parameter `i`: `Kernel.bufBase` takes `v` to `i`, or `v` is the node of an
`addrspacecast` of an operand written at `ptr` or `ptr addrspace(1)` to `ptr` or
`ptr addrspace(1)` at statement `pc` of block `lbl` of an operand `a` of the block heading `ctx₁`
that `Kernel.bufBase` takes to `i`. -/
theorem Kernel.bufParam_cast {l : Layout} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {v : SVal} {i : Nat} (h : Kernel.bufParam l fn fuel ctx v = some i) :
    Kernel.bufBase l fn fuel ctx v = some i ∨
    ∃ ctx₁ lbl pc n a d s x t md, Kernel.nodeOf fuel ctx v = some (ctx₁, .castAt lbl pc n a) ∧
      fn.stmtAt lbl pc = some ⟨d, .cast .addrspacecast (.mk s x) t, md⟩ ∧
      (s = .ptr 0 ∨ s = .ptr 1) ∧ (t = .ptr 0 ∨ t = .ptr 1) ∧
      Kernel.bufBase l fn fuel ctx₁ a = some i := by
  unfold Kernel.bufParam at h
  split at h
  · rename_i ctx₁ lbl pc n a hn
    split_ifs at h with hs
    unfold Kernel.spaceCast at hs
    split at hs
    · rename_i d s x t md hst
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hs
      exact .inr ⟨ctx₁, lbl, pc, n, a, d, s, x, t, md, hn, hst, hs.1, hs.2, h⟩
    · cases hs
  · exact .inl h

/-- `Kernel.bufParam_cast`'s form before the cast's source was read: the cast's operand is some
typed operand. -/
example {l : Layout} {fn : Func} {fuel : Nat} {ctx : List Summary} {v : SVal} {i : Nat}
    (h : Kernel.bufParam l fn fuel ctx v = some i) :
    Kernel.bufBase l fn fuel ctx v = some i ∨
    ∃ ctx₁ lbl pc n a d x t md, Kernel.nodeOf fuel ctx v = some (ctx₁, .castAt lbl pc n a) ∧
      fn.stmtAt lbl pc = some ⟨d, .cast .addrspacecast x t, md⟩ ∧ (t = .ptr 0 ∨ t = .ptr 1) ∧
      Kernel.bufBase l fn fuel ctx₁ a = some i :=
  (Kernel.bufParam_cast h).imp id fun ⟨ctx₁, lbl, pc, n, a, d, s, x, t, md, hn, hs, _, ht, hb⟩ =>
    ⟨ctx₁, lbl, pc, n, a, d, .mk s x, t, md, hn, hs, ht, hb⟩

/-- `Kernel.bufParam_cast`'s form before the cast's destination was read: the cast is some
`addrspacecast`. -/
example {l : Layout} {fn : Func} {fuel : Nat} {ctx : List Summary} {v : SVal} {i : Nat}
    (h : Kernel.bufParam l fn fuel ctx v = some i) :
    Kernel.bufBase l fn fuel ctx v = some i ∨
    ∃ ctx₁ lbl pc n a d x t md, Kernel.nodeOf fuel ctx v = some (ctx₁, .castAt lbl pc n a) ∧
      fn.stmtAt lbl pc = some ⟨d, .cast .addrspacecast x t, md⟩ ∧
      Kernel.bufBase l fn fuel ctx₁ a = some i :=
  (Kernel.bufParam_cast h).imp id fun ⟨ctx₁, lbl, pc, n, a, d, s, x, t, md, hn, hs, _, _, hb⟩ =>
    ⟨ctx₁, lbl, pc, n, a, d, .mk s x, t, md, hn, hs, hb⟩

-- The deleted `Kernel.stmtAt fn lbl pc` had this body: it is `fn.stmtAt lbl pc`.
example (fn : Func) (lbl pc : Nat) :
    fn.stmtAt lbl pc = (fn.blocks.find? (·.label == lbl)).bind (·.stmts[pc]?) := rfl

/-- **The special register an operand reads along a path**: `some (r, d)` when operand `v` of
the block heading `ctx` is the node of a call (`SNode.call`, `Kernel.nodeOf`), with no argument,
of a function that `P.intrinsics` names the special register `r` at the dimension `d`
(`Intrinsic.sreg r d`, any register `tid`, `ntid`, `ctaid` or `nctaid` at `x`, `y` or `z`) and
that the module declares returning `i32` with return attributes that keep every word the
register takes on a valid launch (`keepsWord 32 r.lo (r.hi d)`: `noundef`, or a `range`
containing `[r.lo, r.hi d)`); `none` otherwise. A declaration with a narrower `range` makes the
call's result `poison`, and with `noundef` undefined behavior, at some valid launch. -/
def Kernel.sregOf (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option (SReg × Dim) :=
  match Kernel.nodeOf fuel ctx v with
  | some (_, .call lbl pc) => match fn.stmtAt lbl pc with
    | some ⟨_, .call _ _ (.fn g) [], _⟩ =>
      match P.intrinsics.lookup g, P.module.funcs.find? (·.name == g) with
      | some (.sreg r d), some f =>
        if f.ret = Ty.int 32 ∧ f.retAttrs.all (keepsWord 32 r.lo (r.hi d)) then some (r, d)
        else none
      | _, _ => none
    | _ => none
  | _ => none

/-- **Whether an operand is a special register of the `x` dimension along a path**: operand `v`
of the block heading `ctx` reads the special register `r` at `x` (`Kernel.sregOf` gives
`(r, .x)`). -/
def Kernel.isSreg (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal)
    (r : SReg) : Bool :=
  Kernel.sregOf P fn fuel ctx v == some (r, .x)

/-- **Whether a statement's result is `ctaid.x`**: some statement of `fn` with result `a` calls
`llvm.nvvm.read.ptx.sreg.ctaid.x` with no arguments. -/
def Kernel.ctaidCall (fn : Func) (a : Nat) : Bool :=
  fn.blocks.toList.any fun b => b.stmts.toList.any fun s => match s.res, s.inst with
    | some r, .call _ _ (.fn g) [] => r == a && g == "llvm.nvvm.read.ptx.sreg.ctaid.x"
    | _, _ => false

/-- **Whether a statement's result is the `zext` of `ctaid.x`**: some statement of `fn` with
result `a` is a `zext` of the result of a statement calling `ctaid.x` (`Kernel.ctaidCall`). -/
def Kernel.ctaidZext (fn : Func) (a : Nat) : Bool :=
  fn.blocks.toList.any fun b => b.stmts.toList.any fun s => match s.res, s.inst with
    | some r, .cast .zext (.mk _ (.loc a')) _ => r == a && Kernel.ctaidCall fn a'
    | _, _ => false

/-- **A kernel's literal stride**: `some C` when the first statement of `fn` that multiplies
`ctaid.x` or its `zext` (`Kernel.ctaidCall`, `Kernel.ctaidZext`) by a literal multiplies it by
the positive `C`, or shifts it left by the literal `k` below 31 (`shl`, a multiplication by
`C = 2 ^ k`), at any width; `none` when no statement multiplies or shifts either by a literal. A
kernel with a literal stride has the global index `ctaid.x * C + tid.x` (`Kernel.isGidx`,
`Kernel.isGidx32`) and not `ctaid.x * ntid.x + tid.x`, and its launch test asks `block.x ≤ C`
(`Kernel.idxTest`), so that thread `n`'s index, its cell `Kernel.cellOf`, is no other thread's. -/
def Kernel.fnStride (fn : Func) : Option Nat :=
  fn.blocks.toList.findSome? fun b => b.stmts.toList.findSome? fun s => match s.inst with
    | .bin .mul _ _ (.loc a) (.int c) =>
      if Kernel.ctaidCall fn a || Kernel.ctaidZext fn a then
        if 0 < c then some c.toNat else none
      else none
    | .bin .shl _ _ (.loc a) (.int c) =>
      if Kernel.ctaidCall fn a || Kernel.ctaidZext fn a then
        if 0 ≤ c ∧ c < 31 then some (2 ^ c.toNat) else none
      else none
    | _ => none

/-- **A thread's cell**: the index `ctaid.x * C + tid.x` of thread `n` of the one-dimensional
launch `L`, `n / block.x * C + n % block.x`, at the kernel's literal stride `C`
(`Kernel.fnStride`), and at `C = block.x` (`ntid.x`) for a kernel with none, where it is `n`
(`Kernel.cellOf_none`). Distinct threads have distinct cells when `block.x ≤ C`
(`Kernel.cellOf_injective`), which the launch test asks (`Kernel.idxTest`). -/
def Kernel.cellOf (fn : Func) (L : Launch) (n : Nat) : Nat :=
  n / L.block .x * (Kernel.fnStride fn).getD (L.block .x) + n % L.block .x

/-- **Whether an operand is the kernel's literal stride at a width**: the kernel has a literal
stride `C` (`Kernel.fnStride`) and `s` is the constant `C` at width `w`. -/
def Kernel.strideLit (fn : Func) (w : Nat) (s : SVal) : Bool :=
  match Kernel.fnStride fn with
  | some C => s == .int w (C : Int)
  | none => false

/-- **Whether an operand is the one-dimensional global index along a path**: operand `v` of the
block heading `ctx` is the 64-bit `add` of the 64-bit `mul` of the `zext` of `ctaid.x` by the
stride, and the `zext` of `tid.x` (`Kernel.isSreg`), each to 64 bits, with every flag: the IR of
`block_idx.x * block_dim.x + thread_idx.x`, in that order of operands (`Launch.index_ops`), the
stride the `sext` of `ntid.x` to 64 bits in a kernel without a literal stride, or the kernel's
literal stride `C` (`Kernel.fnStride`, `Kernel.strideLit`), the IR of
`block_idx.x * C + thread_idx.x`. -/
def Kernel.isGidx (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) : Bool :=
  match Kernel.nodeOf fuel ctx v with
  | some (c₁, .bin .add _ 64 p t) =>
    (match Kernel.nodeOf fuel c₁ p with
      | some (c₂, .bin .mul _ 64 b n) =>
        (match Kernel.nodeOf fuel c₂ b with
          | some (c₃, .cast .zext 64 b') => Kernel.isSreg P fn fuel c₃ b' .ctaid
          | _ => false) &&
        (Kernel.strideLit fn 64 n || Kernel.fnStride fn == none &&
          match Kernel.nodeOf fuel c₂ n with
          | some (c₄, .cast .sext 64 n') => Kernel.isSreg P fn fuel c₄ n' .ntid
          | _ => false)
      | _ => false) &&
    (match Kernel.nodeOf fuel c₁ t with
      | some (c₅, .cast .zext 64 t') => Kernel.isSreg P fn fuel c₅ t' .tid
      | _ => false)
  | _ => false

/-- **Whether a kernel multiplies `ctaid.x` in 32 bits**: some statement of `fn` is a 32-bit
`mul` or `shl` whose first operand is the result of a statement of `fn` calling
`llvm.nvvm.read.ptx.sreg.ctaid.x` with no arguments (`Kernel.ctaidCall`). Only such a kernel has
a global index computed in 32 bits (`Kernel.isGidx32`), and its launch test bounds its thread
count (`Kernel.idxTest`). -/
def Kernel.fn32 (fn : Func) : Bool :=
  fn.blocks.toList.any fun b => b.stmts.toList.any fun s => match s.inst with
    | .bin op _ (.int w) (.loc a) _ =>
      (op == .mul || op == .shl) && w == 32 && Kernel.ctaidCall fn a
    | _ => false

/-- **Whether an operand is the kernel's literal stride as a shift at a width**: the kernel has
a literal stride `2 ^ k` (`Kernel.fnStride`) and `s` is the constant `k` at width `w`, with
`k < w` (a `shl` by `k` multiplies by the stride). -/
def Kernel.strideShl (fn : Func) (w : Nat) (s : SVal) : Bool :=
  match Kernel.fnStride fn, s with
  | some C, .int w' k => w' == w && decide (0 ≤ k) && decide (k.toNat < w) && C == 2 ^ k.toNat
  | _, _ => false

/-- **Whether a kernel's literal stride is a power of two**: `Kernel.fnStride fn` is `some C` with
`C = 2 ^ log2 C`. Then `ctaid.x * C` has no bit below `C`, and its `or` with `tid.x`, below `C`
at a launch of the launch test, is their sum (`Kernel.isGidx32`). -/
def Kernel.strideTwo (fn : Func) : Bool :=
  match Kernel.fnStride fn with
  | some C => C == 2 ^ Nat.log2 C
  | none => false

/-- **A bound on a kernel's block along `x` that its launch check asks**, for every module `md`
and kernel `fn` with no `!nvvm.annotations` pair (`Func.annots` is `.ok []`, which an entry
`!{ptr @k}` that lists no key leaves it): with `"nvvm.reqntid"` and no `"nvvm.maxntid"`, the `x`
extent of its value (`ntidDims`), which is `block.x` at every launch that passes
`Func.checkLaunch`; with `"nvvm.maxntid"` and no `"nvvm.reqntid"`, the product of its value's
extents, which bounds the block's thread count; `none` otherwise (no limit, both, a value
`ntidDims` does not read, an annotation pair, or annotations the reader refuses). At every launch
of a footprint's launch test, which asks `Func.checkLaunch`, `block.x` is at most the bound
(`Kernel.Foot.launch_cap`). -/
def Kernel.blockCap (md : Module) (fn : Func) : Option Nat :=
  match fn.annots md, fn.strAttr md "nvvm.maxntid", fn.strAttr md "nvvm.reqntid" with
  | .ok [], none, some v => (ntidDims v).map (·.1)
  | .ok [], some v, none => (ntidDims v).map fun d => d.1 * d.2.1 * d.2.2
  | _, _, _ => none

/-- **Whether an integer is a mask that keeps `tid.x` below a bound on the block**, for every
kernel `fn` and bound `cap` (`none` for no bound): the kernel has a literal stride `C`
(`Kernel.fnStride`) and `m` is `2 ^ j - 1` with `j ≤ 32` and `2 ^ j` at least `C` or `cap`,
whichever is less. At a launch of the launch test `tid.x < block.x`, with `block.x ≤ C`
(`Kernel.idxTest`), and with `cap` the bound on the block that the launch check asks
(`Kernel.blockCap`), `block.x` at most `cap` (`Func.checkLaunch`, `Kernel.Foot.tid_cap`), so
`tid.x & m` is `tid.x`: Triton's `and tid.x, 127` at the stride 1024 of a kernel with
`"nvvm.reqntid"="128"` among them. -/
def Kernel.maskCap (fn : Func) (cap : Option Nat) (m : Int) : Bool :=
  match Kernel.fnStride fn with
  | some C => decide (0 ≤ m) && decide (min C (cap.getD C) ≤ m.toNat + 1) &&
      m.toNat + 1 == 2 ^ Nat.log2 (m.toNat + 1) && decide (Nat.log2 (m.toNat + 1) ≤ 32)
  | none => false

/-- **Whether an integer is a mask that keeps `tid.x`**: the kernel has a literal stride `C`
(`Kernel.fnStride`) and `m` is `2 ^ j - 1` with `C ≤ 2 ^ j` and `j ≤ 32` (`Kernel.maskCap` with
no bound on the block). At a launch of the launch test `tid.x < block.x ≤ C`, so `tid.x & m` is
`tid.x`. -/
def Kernel.maskLit (fn : Func) (m : Int) : Bool := Kernel.maskCap fn none m

/-- **Whether an operand is `ctaid.x` times the stride in 32 bits along a path**: operand `p` of
the block heading `ctx` is the 32-bit `mul` of `ctaid.x` (`Kernel.isSreg`) by the stride, with
every flag, the stride `ntid.x` in a kernel without a literal stride or the kernel's literal
stride (`Kernel.strideLit`), or the 32-bit `shl` of `ctaid.x` by the stride's logarithm
(`Kernel.strideShl`), with every flag. -/
def Kernel.isStride32 (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (p : SVal) :
    Bool :=
  match Kernel.nodeOf fuel ctx p with
  | some (c, .bin .mul _ 32 b n) =>
    Kernel.isSreg P fn fuel c b .ctaid && (Kernel.strideLit fn 32 n ||
      Kernel.fnStride fn == none && Kernel.isSreg P fn fuel c n .ntid)
  | some (c, .bin .shl _ 32 b n) => Kernel.isSreg P fn fuel c b .ctaid && Kernel.strideShl fn 32 n
  | _ => false

/-- **Whether an operand is `tid.x` in 32 bits along a path**: operand `t` of the block heading
`ctx` is `tid.x` (`Kernel.isSreg`), or its 32-bit `and` with a literal mask that keeps it below
the stride or the bound on the block that the launch check asks (`Kernel.maskCap` at
`Kernel.blockCap`). -/
def Kernel.isTid32 (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (t : SVal) :
    Bool :=
  Kernel.isSreg P fn fuel ctx t .tid || match Kernel.nodeOf fuel ctx t with
  | some (c, .bin .and _ 32 t' (.int 32 m)) =>
    Kernel.isSreg P fn fuel c t' .tid && Kernel.maskCap fn (Kernel.blockCap P.module fn) m
  | _ => false

/-- **Whether an operand is the one-dimensional global index computed in 32 bits**: the kernel
multiplies `ctaid.x` in 32 bits (`Kernel.fn32`), and operand `v` of the block heading `ctx` is
the 32-bit `add`, with every flag, of `ctaid.x` times the stride (`Kernel.isStride32`: a `mul` by
`ntid.x` or the literal stride, or a `shl` by its logarithm) and `tid.x` (`Kernel.isTid32`:
`tid.x` or its `and` with a mask that keeps it): the IR of
`block_idx.x * block_dim.x + thread_idx.x` on `UInt32`s; or their 32-bit `or`, with every flag,
when the literal stride is a power of two (`Kernel.strideTwo`), Triton's
`or disjoint (shl ctaid.x k) (and tid.x (2 ^ k' - 1))` at `k' ≤ k`, with `2 ^ k'` threads a
block or fewer when `k' < k` (`Kernel.maskCap`, `Kernel.blockCap`). At a launch that is
one-dimensional (`Kernel.oneD`) and passes `Kernel.idxTest` and `Func.checkLaunch`, as a
footprint's launch test asks (`Kernel.launchOf`), it is each thread's cell (`Kernel.cellOf`)
below `2 ^ 31` (`Kernel.isGidx32_eval`). Neither of the other two gives it without the first:
at tests/triton/vadd_b1024.ll's kernel (`"nvvm.reqntid"="128"`), one block of 256 threads passes
`idxTest`, and thread 128's `tid.x & 127` is 0 where its cell is 128; two blocks along `y` of
128 threads pass both `idxTest` and the launch check, and thread 128 (`ctaid.x = 0`,
`tid.x = 0`) has the index 0 where its cell is 1024. -/
def Kernel.isGidx32 (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Bool :=
  Kernel.fn32 fn && match Kernel.nodeOf fuel ctx v with
  | some (c₁, .bin op _ 32 p t) =>
    (op == .add || op == .or && Kernel.strideTwo fn) && Kernel.isStride32 P fn fuel c₁ p &&
      Kernel.isTid32 P fn fuel c₁ t
  | _ => false

/-- **Whether an operand is the one-dimensional global index, in 64 or in 32 bits**
(`Kernel.isGidx`, `Kernel.isGidx32`). -/
def Kernel.isGidxAny (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Bool :=
  Kernel.isGidx P fn fuel ctx v || Kernel.isGidx32 P fn fuel ctx v

/-- **A launch's index test**, for every kernel `fn`: a kernel with a literal stride `C`
(`Kernel.fnStride`) is launched with `block.x ≤ C`, so that distinct threads have distinct cells
(`Kernel.cellOf_injective`), and `grid.x * C < 2 ^ 31`, so that every cell is below `2 ^ 31`; a
kernel without one that multiplies `ctaid.x` in 32 bits (`Kernel.fn32`) is launched with at most
`2 ^ 31` threads along `x`, so that its 32-bit global index (`Kernel.isGidx32`) is each thread's
number, below the sign bit of 32 bits; every launch of any other kernel passes. -/
def Kernel.idxTest (fn : Func) (L : Launch) : Bool :=
  match Kernel.fnStride fn with
  | some C => decide (L.block .x ≤ C) && decide (L.grid .x * C < 2 ^ 31)
  | none => !Kernel.fn32 fn || decide (L.grid .x * L.block .x ≤ 2 ^ 31)

/-- **An index's key with a sign extension of its truncation or a zero extension left out**, and
the truncation's width, for an index that is the one-dimensional global index: the key
(`Kernel.keyOf`) of `x` and `some t` when the index `v` is the `sext` to 64 bits of `trunc x`
with the truncation to `t` bits and `x` the 64-bit global index (`Kernel.isGidx`), the key of
`a` and `none` when `v` is the `zext` or the `sext` to 64 bits of `a` and `a` the 32-bit global
index (`Kernel.isGidx32`, below `2 ^ 31`, so both extensions keep it; a guard compares `a`, the
address takes `v`), the key of `v` and `none` when `v` is the 64-bit global index itself, and
`none` otherwise (an index the global index does not give, which may be negative). -/
def Kernel.indexKey (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option ((Nat ⊕ (Nat × SVal)) × Option Nat) :=
  let self := if Kernel.isGidx P fn fuel ctx v then (Kernel.keyOf fuel ctx v).map (·, none)
    else none
  match Kernel.nodeOf fuel ctx v with
  | some (ctx₁, .cast .sext 64 a) => match Kernel.nodeOf fuel ctx₁ a with
    | some (ctx₂, .cast .trunc t x) =>
      if Kernel.isGidx P fn fuel ctx₂ x then (Kernel.keyOf fuel ctx₂ x).map (·, some t) else none
    | _ => if Kernel.isGidx32 P fn fuel ctx₁ a then (Kernel.keyOf fuel ctx₁ a).map (·, none)
      else self
  | some (ctx₁, .cast .zext 64 a) =>
    if Kernel.isGidx32 P fn fuel ctx₁ a then (Kernel.keyOf fuel ctx₁ a).map (·, none) else self
  | _ => self

/-- **The step of a kernel's literal offsets**, for every stride `C` and bound `cap` on the block
(`none` for no bound): `2 ^ log2 (2 T - 1)`, the least power of two at least
`T = min C (cap.getD C)` (`Kernel.le_offStep`), the bound below which `tid.x` is at a launch of
a footprint's launch test (`Kernel.Foot.tid_cap`). A multiple of it has no bit of `tid.x`. -/
def Kernel.offStep (C : Nat) (cap : Option Nat) : Nat :=
  2 ^ Nat.log2 (2 * min C (cap.getD C) - 1)

/-- **Whether an operand is the 32-bit global index, in either order of its operands**: operand
`v` of the block heading `ctx` is the 32-bit global index that `Kernel.isGidx32` reads
(`ctaid.x` times the stride first), or the kernel multiplies `ctaid.x` in 32 bits
(`Kernel.fn32`) and `v` is the 32-bit `add`, with every flag, of `tid.x` (`Kernel.isTid32`) and
`ctaid.x` times the stride (`Kernel.isStride32`), or their 32-bit `or`, with every flag, when the
literal stride is a power of two (`Kernel.strideTwo`): Triton's `or disjoint tid.x, (shl ctaid.x
k)`, tests/triton/vadd_b1024.ll:18. -/
def Kernel.isBase32 (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Bool :=
  Kernel.isGidx32 P fn fuel ctx v || Kernel.fn32 fn && match Kernel.nodeOf fuel ctx v with
  | some (c₁, .bin op _ 32 t p) =>
    (op == .add || op == .or && Kernel.strideTwo fn) && Kernel.isTid32 P fn fuel c₁ t &&
      Kernel.isStride32 P fn fuel c₁ p
  | _ => false

/-- **Whether an operand is the 32-bit global index plus a literal offset**, and the offset, at
a kernel with no literal stride or whose literal stride `C` (`Kernel.fnStride`) is at least the
step `D` of the kernel's offsets (`Kernel.offStep` at the bound on the block that the launch
check asks, `Kernel.blockCap`), `none` at every other kernel (stride 3 and no bound: `D = 4`):
`0` when operand `v` of the block heading `ctx` is the 32-bit global index in either order
(`Kernel.isBase32`); `c` when the kernel has the literal stride `C` and `v` is the 32-bit `add`,
with every flag, of that index and the literal `c`, or their 32-bit `or`, with every flag
(`disjoint` or not), at a stride that is a power of two (`Kernel.strideTwo`), with `c` a
multiple of `D` and `c + D ≤ C`; `none` otherwise. Every offset it reads at a kernel with a
literal stride meets the injectivity premises `D ∣ c` and `c + D ≤ C` (`Kernel.offOf_ok`), and
`tid.x + c < C`, so the sum does not reach the next block's cells. At the `or` (a stride
`2 ^ K`) `c` has no bit of `tid.x` (below `D`) nor of `ctaid.x * C`, so the `or` is the sum; at
the `add` the literal may share bits with the cell (stride 6, `"nvvm.reqntid"="2"`, so `D = 2`,
`ctaid.x = 1`, `tid.x = 0` and `c = 2`: `6 &&& 2 = 2`), and the `add` is the sum
(`Kernel.offOf_eval`). tests/triton/vadd_b1024.ll's `%11` to `%19` have the offsets 0, 128, ...,
768, 0 and 896 (`%18` is the index with `tid.x` first). -/
def Kernel.offOf (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option Nat :=
  if (Kernel.fnStride fn).all fun C => decide (Kernel.offStep C (Kernel.blockCap P.module fn) ≤ C)
  then
    if Kernel.isBase32 P fn fuel ctx v then some 0 else
    match Kernel.fnStride fn, Kernel.nodeOf fuel ctx v with
    | some C, some (c₁, .bin op _ 32 a (.int 32 c)) =>
      if (op == .add || op == .or && Kernel.strideTwo fn) && Kernel.isBase32 P fn fuel c₁ a &&
          decide (0 ≤ c) &&
          decide (c.toNat + Kernel.offStep C (Kernel.blockCap P.module fn) ≤ C) &&
          c.toNat % Kernel.offStep C (Kernel.blockCap P.module fn) == 0
      then some c.toNat else none
    | _, _ => none
  else none

/-- **An index's key and offset, the 64-bit extension of the 32-bit global index plus a literal
offset**: the key (`Kernel.keyOf`) of `a` and the offset `c` when the index `v` of the block
heading `ctx` is the `sext` or the `zext` to 64 bits of an operand `a` that `Kernel.offOf` reads
with the offset `c` (the cell plus `c`, below `2 ^ 31`, so both extensions keep it); `none`
otherwise. A guard compares `a`, the address takes `v`: tests/triton/vadd_b1024.ll's `%30` is
`sext i32 %12 to i64` and its guard `%21` is `icmp slt i32 %12, %3`, so the key is the one the
guard's reader `Kernel.guardCount` matches. `Kernel.indexKey` reads the index itself only, with no
offset; `Kernel.footOf` does not read this key yet. -/
def Kernel.offKey (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option ((Nat ⊕ (Nat × SVal)) × Nat) :=
  match Kernel.nodeOf fuel ctx v with
  | some (ctx₁, .cast .sext 64 a) =>
    (Kernel.offOf P fn fuel ctx₁ a).bind fun c => (Kernel.keyOf fuel ctx₁ a).map (·, c)
  | some (ctx₁, .cast .zext 64 a) =>
    (Kernel.offOf P fn fuel ctx₁ a).bind fun c => (Kernel.keyOf fuel ctx₁ a).map (·, c)
  | _ => none

/-- **How a comparison taken at a value says its first operand is below its second**: `some
false` (unsigned) for `icmp ult` taken as true and `icmp uge` as false, `some true` (signed) for
`icmp slt` as true and `icmp sge` as false, `none` otherwise. The one reading of a guard as
`x < b`, of `Kernel.guardCount`'s counts and literal bounds (`Kernel.ltPol`, `Kernel.ultPol`) and
of `Kernel.idxUb`'s guard rule (`Kernel.idxGuard`). -/
def Kernel.idxLt : ICmp → Bool → Option Bool
  | .ult, true | .uge, false => some false
  | .slt, true | .sge, false => some true
  | _, _ => none

/-- **Whether a comparison taken at a value says its first operand is below its second, signed**:
`Kernel.idxLt` reads it signed (`icmp slt` taken as true, or `icmp sge` taken as false). -/
def Kernel.ltPol (p : ICmp) (pol : Bool) : Bool :=
  Kernel.idxLt p pol == some true

/-- **Whether a comparison taken at a value says its first operand is below its second,
unsigned**: `Kernel.idxLt` reads it unsigned (`icmp ult` taken as true, or `icmp uge` taken as
false). -/
def Kernel.ultPol (p : ICmp) (pol : Bool) : Bool :=
  Kernel.idxLt p pol == some false

/-- **The word parameter an operand is**: for an operand `v` of the block heading `ctx`, the
parameter `q` and its width `w` when `v` resolves to a register no block of the path sets
(`Kernel.resolve`) that names `fn`'s parameter `q` (`Kernel.paramOf`) of type `i<w>`; `none`
otherwise. -/
def Kernel.paramWord (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option (Nat × Nat) :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => (Kernel.paramOf fn r).bind fun q => match fn.params[q]? with
    | some ⟨.int w, _, _⟩ => some (q, w)
    | _ => none
  | _ => none

/-- **The word parameter a count operand names, at a comparison's width**: for an operand `b` of
the block heading `ctx` compared at width `w₀`, the parameter `q` and its width `w` when `b` is
the `sext` or `zext` to `w₀` bits of the word parameter `q` of width `w` (`Kernel.paramWord`),
or that parameter itself with `w = w₀`; `none` otherwise. -/
def Kernel.countParam (fn : Func) (fuel : Nat) (w₀ : Nat) (ctx : List Summary) (b : SVal) :
    Option (Nat × Nat) :=
  match Kernel.nodeOf fuel ctx b with
  | some (ctx₂, .cast op w₁ n) =>
    if (op = .sext ∨ op = .zext) ∧ w₁ = w₀ then Kernel.paramWord fn fuel ctx₂ n else none
  | _ => (Kernel.paramWord fn fuel ctx b).filter fun qw => qw.2 = w₀

/-- **The count a guard bounds an index by**: for a condition `c` of the block heading `ctx` that
the path takes at the value `pol`, the parameter `q` and its width `w` when `c` is `icmp p w₀ x b`
with `p` and `pol` saying `x` is below `b` signed (`Kernel.ltPol`: `slt` taken as true, `sge` as
false) or unsigned (`Kernel.ultPol`: `ult` taken as true, `uge` as false), `x`'s key `k` and `b`
the word parameter `q` of width `w` at the comparison's width `w₀`, or its `sext` or `zext` to
`w₀` bits (`Kernel.countParam`; `x < n` for the count `n`); `none` otherwise. -/
def Kernel.guardCount (fn : Func) (fuel : Nat) (k : Nat ⊕ (Nat × SVal))
    (g : List Summary × SVal × Bool) : Option (Nat × Nat) :=
  match Kernel.nodeOf fuel g.1 g.2.1 with
  | some (ctx₁, .icmp p w₀ x b) =>
    if (Kernel.ltPol p g.2.2 || Kernel.ultPol p g.2.2) = true ∧
        Kernel.keyOf fuel ctx₁ x = some k then
      Kernel.countParam fn fuel w₀ ctx₁ b
    else none
  | _ => none

/-- **The bound of a guard's count**, for the count's width `w` and the width of its index's
truncation (`none` when it has none): below `2 ^ (w - 1)`, so that the count compared signed is
its unsigned value, and for a truncation to `t` bits also at most `2 ^ (t - 1)`, so that every
index below the count, at most `2 ^ (t - 1) - 1`, is given back by the truncation and its sign
extension (`Kernel.countBound_lt`, `Kernel.Foot.index_in`). -/
def Kernel.countBound (w : Nat) : Option Nat → Nat
  | some t => min (2 ^ (w - 1)) (2 ^ (t - 1) + 1)
  | none => 2 ^ (w - 1)

/-- **A count below its bound**, for every widths `w`, truncation width `tw` and count `c` below
`Kernel.countBound w tw`: `c < 2 ^ (w - 1)`, and `c ≤ 2 ^ (t - 1)` for a truncation to `t` bits
(the non-strict premise of `Kernel.Foot.index_in`). -/
theorem Kernel.countBound_lt {w c : Nat} {tw : Option Nat} (h : c < Kernel.countBound w tw) :
    c < 2 ^ (w - 1) ∧ ∀ t, tw = some t → c ≤ 2 ^ (t - 1) := by
  cases tw with
  | none => exact ⟨h, fun _ ht => by cases ht⟩
  | some t =>
    simp only [Kernel.countBound, Nat.lt_min] at h
    exact ⟨h.1, fun t' ht => by cases ht; omega⟩

-- The bound before was `2 ^ (w' - 1)`, `w'` the smaller of `w` and the truncation's width; the
-- bound now admits every count it did.
example {w c : Nat} {tw : Option Nat} (h : c < 2 ^ ((tw.map (min w)).getD w - 1)) :
    c < Kernel.countBound w tw := by
  cases tw with
  | none => exact h
  | some t =>
    simp only [Option.map_some, Option.getD_some] at h
    simp only [Kernel.countBound, Nat.lt_min]
    exact ⟨lt_of_lt_of_le h (Nat.pow_le_pow_right (by omega) (by omega)),
      Nat.lt_succ_of_le (le_of_lt (lt_of_lt_of_le h (Nat.pow_le_pow_right (by omega)
        (by omega))))⟩

/-- **The literal a guard bounds an index by**, for every fuel, truncation width `tw`, key `k`
and condition `c` of the block heading `ctx` that the path takes: the number `i` when
`c` is `icmp p x (i<w> i)` taken at a value `Kernel.ltPol` reads as `x` below the literal signed
(`slt` taken as true, `sge` as false) or `Kernel.ultPol` reads as below it unsigned (`ult` taken
as true, `uge` as false), with `x`'s key `k`, the literal `i` at every width `w` with `0 ≤ i` and
`i < Kernel.countBound w tw` (below `2 ^ (w - 1)`, so the literal compared signed or unsigned is
`i` itself, neither negative nor wrapped; and at most `2 ^ (t - 1)` for a truncation to `t` bits,
so every index below it is given back by the truncation and its sign extension); `none`
otherwise. -/
def Kernel.guardConst (fuel : Nat) (tw : Option Nat) (k : Nat ⊕ (Nat × SVal))
    (g : List Summary × SVal × Bool) : Option Nat :=
  match Kernel.nodeOf fuel g.1 g.2.1 with
  | some (ctx₁, .icmp p _ x (.int w i)) =>
    if (Kernel.ltPol p g.2.2 || Kernel.ultPol p g.2.2) = true ∧
      Kernel.keyOf fuel ctx₁ x = some k ∧ 0 ≤ i ∧ i.toNat < Kernel.countBound w tw then
      some i.toNat
    else none
  | _ => none

/-- **The count a guard bounds an index by, as an extent term, and its scalar**, for every
kernel `fn`, fuel, truncation width `tw`, key `k` and condition `g`: the word parameter `q` of
width `w` that `Kernel.guardCount` reads (`x < q` signed or unsigned, at the comparison's width:
`q` itself, its `sext` or its `zext`), as `.word q` with the scalar `q` of width `w` below
`Kernel.countBound w tw`; else the literal `c` that `Kernel.guardConst` reads (`x < c` signed or
unsigned, `0 ≤ c < Kernel.countBound w tw` at the literal's width `w`), as `.const c` with no
scalar; `none` otherwise. -/
def Kernel.guardBound (fn : Func) (fuel : Nat) (tw : Option Nat) (k : Nat ⊕ (Nat × SVal))
    (g : List Summary × SVal × Bool) : Option (Kernel.Extent × Option Kernel.FootScalar) :=
  match Kernel.guardCount fn fuel k g with
  | some (q, w) => some (.word q, some ⟨q, w, Kernel.countBound w tw⟩)
  | none => (Kernel.guardConst fuel tw k g).map fun c => (.const c, none)

/-- **The parameters a product operand multiplies**, for every kernel `fn`, fuel, width `w₀` and
depth: for an operand `b` of the block heading `ctx`, the list of the word parameters of width
`w₀` it multiplies when `b` is one (`Kernel.paramWord`), or a `mul` of width `w₀` with no `nuw`
or `nsw` flag of two operands each read so at one depth less (`Kernel.nodeOf`); `none` otherwise
and at depth 0. -/
def Kernel.prodParams (fn : Func) (fuel w₀ : Nat) : Nat → List Summary → SVal → Option (List Nat)
  | 0, _, _ => none
  | d + 1, ctx, b =>
    match Kernel.nodeOf fuel ctx b with
    | some (ctx₁, .bin .mul fl w a c) =>
      if fl.nuw = false ∧ fl.nsw = false ∧ w = w₀ then
        (Kernel.prodParams fn fuel w₀ d ctx₁ a).bind fun qa =>
          (Kernel.prodParams fn fuel w₀ d ctx₁ c).bind fun qc => some (qa ++ qc)
      else none
    | _ => ((Kernel.paramWord fn fuel ctx b).filter fun qw => qw.2 = w₀).map fun qw => [qw.1]

/-- **The product a guard bounds an index by**: for a condition `c` of the block heading `ctx`
that the path takes at the value `pol`, the parameters `qs` and the width `w₀` when `c` is
`icmp p w₀ x b` with `p` and `pol` saying `x` is below `b` signed (`Kernel.ltPol`) or unsigned
(`Kernel.ultPol`), `x` of key `k` (`Kernel.keyOf`), and `b` a product of the word parameters `qs`
of width `w₀` (`Kernel.prodParams` at depth `fuel`); `none` otherwise. -/
def Kernel.guardProd (fn : Func) (fuel : Nat) (k : Nat ⊕ (Nat × SVal))
    (g : List Summary × SVal × Bool) : Option (List Nat × Nat) :=
  match Kernel.nodeOf fuel g.1 g.2.1 with
  | some (ctx₁, .icmp p w₀ x b) =>
    if (Kernel.ltPol p g.2.2 || Kernel.ultPol p g.2.2) = true ∧
        Kernel.keyOf fuel ctx₁ x = some k then
      (Kernel.prodParams fn fuel w₀ fuel ctx₁ b).map fun qs => (qs, w₀)
    else none
  | _ => none

/-- **The product of word arguments as an extent**: `.const 1` for no parameter, and the word
argument of the first parameter times the product of the others. -/
def Kernel.prodExt : List Nat → Kernel.Extent
  | [] => .const 1
  | q :: qs => .mul (.word q) (Kernel.prodExt qs)

/-- **An element type whose data bytes decode to a defined value**: an integer of a width that is
a multiple of 8 (so every number its bytes hold fits it: no padding bit, which `Layout.scalarOf`
makes `poison`) or a float. -/
def Kernel.dataElt : Ty → Bool
  | .int w => w % 8 == 0
  | .fp _ => true
  | _ => false

/-- **A type every string of data bytes of its width decodes to a defined value of**
(`Kernel.dataTy_decode`): an element type of `Kernel.dataElt` or a vector of one. Not an `i1`
(a data byte 2 decodes to `poison`), a pointer (data bytes are not a pointer's but zeros) or an
aggregate. -/
def Kernel.dataTy : Ty → Bool
  | .vec _ t => Kernel.dataElt t
  | t => Kernel.dataElt t

/-- **A bound on an operand**: its term `hi`, the width of the operand's word, whether the value
is the term's exactly (`exact`), and the obligations, each a term and a width `w`, that the term
is below `2 ^ w` at the arguments, under which the bound holds (`Kernel.IdxBnd.Ok`). -/
structure Kernel.IdxBnd where
  /-- The bound of term `hi`, width `width`, exactness `exact` and obligations `obl`. -/
  mk ::
  /-- The term the unsigned value is at most. -/
  hi : Kernel.Extent
  /-- The width of the operand's word. -/
  width : Nat
  /-- Whether the unsigned value is the term's. -/
  exact : Bool
  /-- The obligations: each term below 2 to the power of its width. -/
  obl : List (Kernel.Extent × Nat)
  deriving DecidableEq, Repr

/-- **What a bound says of a value**, at the arguments `args`: when the value is a word, it has
the bound's width, its unsigned value is at most the term's value, and is that value when the
bound is exact. Of a value that is not a word (`poison`, a vector) it says nothing. -/
def Kernel.IdxBnd.Holds (B : Kernel.IdxBnd) (args : List Val) (u : Val) : Prop :=
  ∀ w (b : BitVec w), u = .bits w b →
    w = B.width ∧ b.toNat ≤ B.hi.eval args ∧ (B.exact = true → b.toNat = B.hi.eval args)

/-- **A bound's obligations hold** at the arguments `args`: each term is below 2 to the power of
its width there. -/
def Kernel.IdxBnd.Ok (B : Kernel.IdxBnd) (args : List Val) : Prop :=
  ∀ o ∈ B.obl, o.1.eval args < 2 ^ o.2

/-- **The obligation that a term is below `2 ^ w`**: decided when the term is closed (no
obligation when it holds, `none` when it does not: a `mul` or `add` of literals that wraps is
refused), else the obligation itself. -/
def Kernel.oblig (t : Kernel.Extent) (w : Nat) : Option (List (Kernel.Extent × Nat)) :=
  if t.closed then (if t.eval [] < 2 ^ w then some [] else none) else some [(t, w)]

/-- **A bound with its term less 1 and its obligations**: the bound `x < b` gives on `x`, from
`b`'s bound `B`, at `B`'s width (`x` and `b` are words of one width, `icmpV`), never exact. -/
def Kernel.IdxBnd.pred (B : Kernel.IdxBnd) (os : List (Kernel.Extent × Nat)) : Kernel.IdxBnd :=
  ⟨(Kernel.Extent.sub B.hi (.const 1)).norm, B.width, false, os ++ B.obl⟩

/-- **The bound of a sum or product of width `w`**, from the operands' bounds `A` and `B` and
the term `t` of their bounds: `t`, with the obligation that `t` is below `2 ^ w` (no wrap), exact
when both are. -/
def Kernel.IdxBnd.arith (w : Nat) (A B : Kernel.IdxBnd) (t : Kernel.Extent) :
    Option Kernel.IdxBnd :=
  (Kernel.oblig t.norm w).map fun os => ⟨t.norm, w, A.exact && B.exact, A.obl ++ B.obl ++ os⟩

/-- **The bound of a cast to `w` bits** keeping the value, from the operand's bound `A` and the
obligations `os` of the cast: `A`'s term, exact when `A` is, with the obligation that the term is
below `2 ^ w` (the value fits the width) then. -/
def Kernel.IdxBnd.cast (w : Nat) (A : Kernel.IdxBnd) (os : List (Kernel.Extent × Nat)) :
    Option Kernel.IdxBnd :=
  if A.exact then (Kernel.oblig A.hi w).map fun os' => ⟨A.hi, w, true, A.obl ++ os ++ os'⟩
  else some ⟨A.hi, w, false, A.obl ++ os⟩

/-- **The range of a call's value**, for a kernel `fn` of program `P` and the call node of the
statement at `(lbl, pc)`: when that statement calls `@g` with no argument and `P` declares `g`
returning `i<w>` with a return attribute `range(i<w> lo, hi)`, `0 ≤ lo < hi ≤ 2 ^ w`, the bound
`hi - 1` at width `w` (`withAttrs` makes the value poison outside the range). -/
def Kernel.callBnd (P : Program) (fn : Func) (lbl pc : Nat) : Option Kernel.IdxBnd :=
  match fn.stmtAt lbl pc with
  | some ⟨_, .call _ _ (.fn g) [], _⟩ =>
    match P.module.funcs.find? (·.name == g) with
    | some fn' => match fn'.ret with
      | .int w =>
        match fn'.retAttrs.findSome? fun
          | .range (.int w') lo hi => if w' = w then some (lo, hi) else none
          | _ => none with
        | some (lo, hi) =>
          if 0 ≤ lo ∧ lo < hi ∧ hi ≤ 2 ^ w then some ⟨.const (hi.toNat - 1), w, false, []⟩
          else none
        | none => none
      | _ => none
    | none => none
  | _ => none

/-- **The quotient `zext (select (icmp eq t, 0), 0, udiv (trunc x'), d))` of the remainder
rule**, for the operand `x` of the block heading `ctx` and the quotient `q` of the block heading
`cb` (`Kernel.nodeOf` at each operand), with the divisor's bound `E` and `x`'s bound `X`: when
`x'` is of `x`'s key (`Kernel.keyOf`), `t` exactly `E`'s term and `d` exactly `E`'s term or
`Kernel.Extent.ite0 E 1 E` (`d`'s value is `E`'s when `E` is not 0), the obligations of `t`, `d`
and that `X` is below `2 ^ v` for the `udiv`'s width `v` (the `trunc` keeps `x`), so that the
quotient is `x / E` when `E` is not 0; `none` otherwise. -/
def Kernel.remQuotZ (fuel : Nat) (rec : List Summary → SVal → Option Kernel.IdxBnd)
    (ctx cb : List Summary) (x q : SVal) (E X : Kernel.IdxBnd) :
    Option (List (Kernel.Extent × Nat)) := do
  let (cq, .cast .zext _ q₁) ← Kernel.nodeOf fuel cb q | none
  let (cs, .select _ c (.int _ 0) q₂) ← Kernel.nodeOf fuel cq q₁ | none
  let (cc, .icmp .eq _ t (.int _ 0)) ← Kernel.nodeOf fuel cs c | none
  let (cu, .bin .udiv _ v y d) ← Kernel.nodeOf fuel cs q₂ | none
  let (cy, .cast .trunc _ x') ← Kernel.nodeOf fuel cu y | none
  let k ← Kernel.keyOf fuel ctx x
  guard (Kernel.keyOf fuel cy x' = some k)
  let T ← rec cc t
  let D ← rec cu d
  let os ← Kernel.oblig X.hi v
  if T.exact ∧ D.exact ∧ T.hi = E.hi ∧
      (D.hi = E.hi ∨ D.hi = (Kernel.Extent.ite0 E.hi (.const 1) E.hi).norm) then
    some (T.obl ++ D.obl ++ os)
  else none

/-- **The quotient `udiv x', d` of the remainder rule**, for the operand `x` of the block heading
`ctx` and the quotient `q` of the block heading `cb`, with the divisor's bound `E`: when `x'` is of
`x`'s key (so of `x`'s width: the quotient is `x / d`) and `d` exactly `E`'s term or
`Kernel.Extent.ite0 E 1 E`, the obligations of `d`; `none` otherwise. -/
def Kernel.remQuotU (fuel : Nat) (rec : List Summary → SVal → Option Kernel.IdxBnd)
    (ctx cb : List Summary) (x q : SVal) (E : Kernel.IdxBnd) :
    Option (List (Kernel.Extent × Nat)) := do
  let (cu, .bin .udiv _ _ x' d) ← Kernel.nodeOf fuel cb q | none
  let k ← Kernel.keyOf fuel ctx x
  guard (Kernel.keyOf fuel cu x' = some k)
  let D ← rec cu d
  if D.exact ∧ (D.hi = E.hi ∨ D.hi = (Kernel.Extent.ite0 E.hi (.const 1) E.hi).norm) then
    some D.obl
  else none

/-- **The quotients the remainder rule reads**: `Kernel.remQuotZ`'s form, else
`Kernel.remQuotU`'s; each gives obligations under which `q`'s value is `x / E` when `E` is not
0. -/
def Kernel.remQuot (fuel : Nat) (rec : List Summary → SVal → Option Kernel.IdxBnd)
    (ctx cb : List Summary) (x q : SVal) (E X : Kernel.IdxBnd) :
    Option (List (Kernel.Extent × Nat)) :=
  (Kernel.remQuotZ fuel rec ctx cb x q E X).orElse fun _ => Kernel.remQuotU fuel rec ctx cb x q E

/-- **The remainder rule at `sub x, m` for the product `q * e`** of the block heading `cb`: when
`e` is exactly one term `E` and `q` a quotient `Kernel.remQuot` reads (`x / E` when `E` is not
0): `ite0 E X (E - 1)` at `x`'s bound's width, for `x`'s bound `X` (`x - (x / E) * E` is
`x % E`, and `x` when `E` is 0), with the obligations of `X`, `E` and the quotient's; `none`
otherwise. The bound holds where `q` evaluates to a word (`Kernel.remMul_holds`' premise): the
plain quotient `udiv x, E` at `E = 0` is undefined behavior and `udiv exact` of an inexact quotient
poison (LangRef "'udiv' Instruction"), so no run gives it a value there. -/
def Kernel.remMul (fuel : Nat) (rec : List Summary → SVal → Option Kernel.IdxBnd)
    (ctx cb : List Summary) (x q e : SVal) : Option Kernel.IdxBnd := do
  let X ← rec ctx x
  let E ← rec cb e
  let os ← Kernel.remQuot fuel rec ctx cb x q E X
  if E.exact then
    some ⟨(Kernel.Extent.ite0 E.hi X.hi (.sub E.hi (.const 1))).norm, X.width, false,
      X.obl ++ E.obl ++ os⟩
  else none

/-- **The remainder rule at `sub x, m`** of the block heading `ctx`, for every fuel and bound
`rec` of the operands: when `m` is `mul a, b` (`Kernel.nodeOf`), `Kernel.remMul`'s bound with the
quotient `a` and the divisor `b`, else with the quotient `b` and the divisor `a` (the product's
operands in either order); `none` otherwise. -/
def Kernel.remBnd (fuel : Nat) (rec : List Summary → SVal → Option Kernel.IdxBnd)
    (ctx : List Summary) (x m : SVal) : Option Kernel.IdxBnd := do
  let (cb, .bin .mul _ _ q e) ← Kernel.nodeOf fuel ctx m | none
  (Kernel.remMul fuel rec ctx cb x q e).orElse fun _ => Kernel.remMul fuel rec ctx cb x e q

/-- **The signed remainder rule at `sub x, m`** of the block heading `ctx`, for every fuel and
bound `rec` of the operands: when `m` is `mul (sdiv x' d), e` (`Kernel.nodeOf` at each operand),
`x'` of `x`'s key (`Kernel.keyOf`), `e` exactly one term `E` and `d` exactly `E` or
`Kernel.Extent.ite0 E 1 E`: `ite0 E X (E - 1)` at `x`'s bound's width, for `x`'s bound `X`, with
the obligations that `X` and `d`'s term are below the sign bit `2 ^ (v - 1)` of the `sdiv`'s
width `v` (both operands nonnegative, where `sdiv` is `udiv`, so `x - (x / E) * E` is `x % E`,
and `x` when `E` is 0); `none` otherwise. -/
def Kernel.sremBnd (fuel : Nat) (rec : List Summary → SVal → Option Kernel.IdxBnd)
    (ctx : List Summary) (x m : SVal) : Option Kernel.IdxBnd := do
  let (cb, .bin .mul _ _ q e) ← Kernel.nodeOf fuel ctx m | none
  let (cu, .bin .sdiv _ v x' d) ← Kernel.nodeOf fuel cb q | none
  let k ← Kernel.keyOf fuel ctx x
  guard (Kernel.keyOf fuel cu x' = some k)
  let X ← rec ctx x
  let E ← rec cb e
  let D ← rec cu d
  let os ← Kernel.oblig X.hi (v - 1)
  let od ← Kernel.oblig D.hi (v - 1)
  if E.exact ∧ D.exact ∧
      (D.hi = E.hi ∨ D.hi = (Kernel.Extent.ite0 E.hi (.const 1) E.hi).norm) then
    some ⟨(Kernel.Extent.ite0 E.hi X.hi (.sub E.hi (.const 1))).norm, X.width, false,
      X.obl ++ E.obl ++ D.obl ++ os ++ od⟩
  else none

/-- **A `select` of a condition the rules do not read**, of the arms' bounds `A` and `B` of one
width: the other arm's term when one arm's term is the literal 0, else `A`'s term when the two
terms are equal; not exact, with both arms' obligations. `none` otherwise. -/
def Kernel.IdxBnd.join (A B : Kernel.IdxBnd) : Option Kernel.IdxBnd :=
  if A.width = B.width then
    if A.hi = .const 0 then some ⟨B.hi, A.width, false, A.obl ++ B.obl⟩
    else if B.hi = .const 0 ∨ A.hi = B.hi then some ⟨A.hi, A.width, false, A.obl ++ B.obl⟩
    else none
  else none

/-- **The bound of an `xor`** of two operands at most the terms `a` and `b`: when both terms are
closed, the least of their sum and `2 ^ k - 1` for the least `k ≥ 1` with both below `2 ^ k` (`k`
the larger's `Nat.log2` plus 1; an `xor` of numbers below `2 ^ k` is below it,
`Nat.xor_lt_two_pow`); when one names an argument, their sum (an `xor` is at most the `or`, at
most the sum). -/
def Kernel.xorHi (a b : Kernel.Extent) : Kernel.Extent :=
  if a.closed && b.closed then
    .const (min (a.eval [] + b.eval []) (2 ^ ((max (a.eval []) (b.eval [])).log2 + 1) - 1))
  else .add a b

/-- **A known-false condition** of the block heading `ctx` at depth `d`, for every fuel and bound
`rec` of the operands: the obligations under which bit 0 of the operand `c`'s value is 0, for
`icmp slt x, 0` of an `x` whose bound is below its sign bit (`x`'s obligations and that one),
`xor` of two known-false conditions (both's) and `and` with a known-false condition (the first
operand's, else the second's), at the node `Kernel.nodeOf` reads; `none` otherwise, and at depth
0. -/
def Kernel.idxCond (fuel : Nat) (rec : List Summary → SVal → Option Kernel.IdxBnd) :
    Nat → List Summary → SVal → Option (List (Kernel.Extent × Nat))
  | 0, _, _ => none
  | d + 1, ctx, c => do
    let (cx, nd) ← Kernel.nodeOf fuel ctx c
    match nd with
    | .icmp .slt _ x (.int _ 0) => do
      let X ← rec cx x
      let o ← Kernel.oblig X.hi (X.width - 1)
      some (X.obl ++ o)
    | .bin .xor _ _ a b => do
      let oa ← Kernel.idxCond fuel rec d cx a
      let ob ← Kernel.idxCond fuel rec d cx b
      some (oa ++ ob)
    | .bin .and _ _ a b =>
      (Kernel.idxCond fuel rec d cx a).orElse fun _ => Kernel.idxCond fuel rec d cx b
    | _ => none

/-- **The width of an integer load's statement**: `some w` when statement `pc` of block `lbl` of
`fn` loads an integer of width `w` (`.int w`), `none` otherwise. -/
def Kernel.intLoadW (fn : Func) (lbl pc : Nat) : Option Nat :=
  match fn.stmtAt lbl pc with
  | some ⟨_, .load _ (.int w) _ _, _⟩ => some w
  | _ => none

/-- **The buffer a `getelementptr` indexes**, for every layout `l`, kernel `fn`, fuel and operand
`p` of the block heading `ctx`: `some q` when `p` is a `getelementptr` node (`Kernel.nodeOf`) on
the base of parameter `q`'s buffer (`Kernel.bufParam`), `none` otherwise. -/
def Kernel.gepBuf (l : Layout) (fn : Func) (fuel : Nat) (ctx : List Summary) (p : SVal) :
    Option Nat :=
  match Kernel.nodeOf fuel ctx p with
  | some (c, .gep _ _ base _) => Kernel.bufParam l fn fuel c base
  | _ => none

/-- **The bound of a map's entry**, for every program `P`, kernel `fn`, fuel, list `maps` of
buffer parameters `q` each with a term `T` (a map: a buffer of `i32` entries that the caller keeps
below `T`), the block heading `ctx` and the load node at statement `pc` of block `lbl` through the
operand `p`: when the statement loads an `i32` (`Kernel.intLoadW`), the effects of the heading's
first block hold the load (`Summary.effs`) and `p` is a `getelementptr` on the base of the buffer
of a parameter `q` (`Kernel.gepBuf`) with a term `T` in `maps` (the first, `List.find?`), the
bound `T - 1` at width 32, not exact, with no obligation; `none` otherwise, a load of another
width among them. It holds of the load's word when each such load gives a word below `T`
(`Kernel.MapLoads`, `Kernel.mapBnd_holds`); nothing in the kernel says so, its caller fills the
map. -/
def Kernel.mapBnd (P : Program) (fn : Func) (fuel : Nat) (maps : List (Nat × Kernel.Extent))
    (ctx : List Summary) (lbl pc : Nat) (p : SVal) : Option Kernel.IdxBnd :=
  if Kernel.intLoadW fn lbl pc = some 32 then do
    let q ← Kernel.gepBuf P.layout fn fuel ctx p
    let e ← maps.find? (·.1 == q)
    if (ctx.head?.any fun s => s.effs.contains (.load lbl pc p)) = true then
      some ⟨(Kernel.Extent.sub e.2 (.const 1)).norm, 32, false, []⟩
    else none
  else none

/-- **The rules at a node** of the block heading `ctx`, for every program `P`, kernel `fn`, fuel
and bound `rec` of the operands (of the blocks of the path): `add`, `mul`, `udiv`, `sdiv`, `xor`
(`Kernel.xorHi` of the operands' terms), `ashr`, `urem`, `sub` (the remainder rules,
`Kernel.remBnd` then `Kernel.sremBnd`), `trunc` to fewer bits than the operand's bound has and
`zext` and `sext` to more (LangRef, "'trunc' Instruction", "'zext' Instruction", "'sext'
Instruction", Arguments; a cast of another width is refused), `select` on `icmp eq x, 0`,
`select` on a known-false condition (`Kernel.idxCond`, at depth `fuel`: its false arm's bound,
with the condition's obligations), `select` on any other node (`Kernel.IdxBnd.join`), a call
with a `range`, and a load of a map's entry (`Kernel.mapBnd`, at the maps `maps`), as
MojoProof/Kernels/FootIdxEval.lean's docstring says; `none` for every other node. -/
def Kernel.idxNode (P : Program) (fn : Func) (fuel : Nat) (maps : List (Nat × Kernel.Extent))
    (rec : List Summary → SVal → Option Kernel.IdxBnd) (ctx : List Summary) :
    SNode → Option Kernel.IdxBnd
  | .bin .add _ w a b => do
    let A ← rec ctx a
    let B ← rec ctx b
    Kernel.IdxBnd.arith w A B (.add A.hi B.hi)
  | .bin .mul _ w a b => do
    let A ← rec ctx a
    let B ← rec ctx b
    Kernel.IdxBnd.arith w A B (.mul A.hi B.hi)
  | .bin .udiv _ w a b => do
    let A ← rec ctx a
    let B ← rec ctx b
    if B.exact ∧ B.hi.pos then
      some ⟨(Kernel.Extent.div A.hi B.hi).norm, w, A.exact, A.obl ++ B.obl⟩
    else none
  | .bin .sdiv _ w a b => do
    let A ← rec ctx a
    let B ← rec ctx b
    let oa ← Kernel.oblig A.hi (w - 1)
    let ob ← Kernel.oblig B.hi (w - 1)
    if B.exact ∧ B.hi.pos then
      some ⟨(Kernel.Extent.div A.hi B.hi).norm, w, A.exact, A.obl ++ B.obl ++ oa ++ ob⟩
    else none
  | .bin .xor _ w a b => do
    let A ← rec ctx a
    let B ← rec ctx b
    some ⟨Kernel.xorHi A.hi B.hi, w, false, A.obl ++ B.obl⟩
  | .bin .ashr _ w a b => do
    let A ← rec ctx a
    let B ← rec ctx b
    let oa ← Kernel.oblig A.hi (w - 1)
    if B.exact ∧ B.hi = .const (w - 1) then some ⟨.const 0, w, true, A.obl ++ B.obl ++ oa⟩
    else none
  | .bin .urem _ w _ b => do
    let B ← rec ctx b
    if B.exact ∧ B.hi.pos then some ⟨(Kernel.Extent.sub B.hi (.const 1)).norm, w, false, B.obl⟩
    else none
  | .bin .sub _ _ a b =>
    (Kernel.remBnd fuel rec ctx a b).orElse fun _ => Kernel.sremBnd fuel rec ctx a b
  | .cast .trunc w a => do
    let A ← rec ctx a
    if w < A.width then Kernel.IdxBnd.cast w A [] else none
  | .cast .zext w a => do
    let A ← rec ctx a
    if A.width < w then Kernel.IdxBnd.cast w A [] else none
  | .cast .sext w a => do
    let A ← rec ctx a
    if A.width < w then
      let os ← Kernel.oblig A.hi (A.width - 1)
      Kernel.IdxBnd.cast w A os
    else none
  | .select _ c a b => do
    let (ctx₁, .icmp .eq _ x (.int _ 0)) ← Kernel.nodeOf fuel ctx c |
      match Kernel.idxCond fuel rec fuel ctx c with
      | some os => (rec ctx b).map fun B => { B with obl := os ++ B.obl }
      | none => (rec ctx a).bind fun A => (rec ctx b).bind fun B => A.join B
    let X ← rec ctx₁ x
    let A ← rec ctx a
    let B ← rec ctx b
    if X.exact ∧ A.width = B.width then
      some ⟨(Kernel.Extent.ite0 X.hi A.hi B.hi).norm, A.width, A.exact && B.exact,
        X.obl ++ A.obl ++ B.obl⟩
    else none
  | .call lbl pc => Kernel.callBnd P fn lbl pc
  | .load lbl pc p => Kernel.mapBnd P fn fuel maps ctx lbl pc p
  | _ => none

/-- **The rules at an operand** of the block heading `ctx`, at the maps `maps`: a literal, a
register of the path's start naming an integer parameter, and a node's rules (`Kernel.idxNode`, at
the node `Kernel.nodeOf` reads); `none` otherwise. -/
def Kernel.idxStep (P : Program) (fn : Func) (fuel : Nat) (maps : List (Nat × Kernel.Extent))
    (rec : List Summary → SVal → Option Kernel.IdxBnd) (ctx : List Summary) (v : SVal) :
    Option Kernel.IdxBnd :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => (Kernel.paramOf fn r).bind fun q => match fn.params[q]? with
    | some ⟨.int w, _, _⟩ => some ⟨.word q, w, true, []⟩
    | _ => none
  | some (.inr (_, .int w i)) => some ⟨.const (BitVec.ofInt w i).toNat, w, true, []⟩
  | _ => (Kernel.nodeOf fuel ctx v).bind fun n => Kernel.idxNode P fn fuel maps rec n.1 n.2

/-- **The guards an `or` taken false gives**, for fuel `fuel` and a guard `g` (the block context,
condition and value it is taken at): when `g` is taken false and its condition is the node
`select x, (i1 i), y` with `i` odd (Mojo's short-circuit encoding of `x || y`: `true` if bit 0
of `x` is set, else `y`; LangRef, "'select' Instruction", Semantics), `x` and `y` each taken
false in the node's context; nothing otherwise. It is not LLVM's `or`: at `x` true and `y`
poison the `select` is `true` and `or` is poison (LangRef, "Poison Values": most instructions
return poison at a poison argument, `select` excepted). The rule reads the `select` taken false
only: its true arm `i1 i` is true, so a false result means that the condition `x` and the false
arm `y` are false. -/
def Kernel.orParts (fuel : Nat) (g : List Summary × SVal × Bool) :
    List (List Summary × SVal × Bool) :=
  match g.2.2, Kernel.nodeOf fuel g.1 g.2.1 with
  | false, some (ctx₁, .select _ x (.int 1 i) y) =>
    if i % 2 = 1 then [(ctx₁, x, false), (ctx₁, y, false)] else []
  | _, _ => []

/-- **The guards with those their `or`s taken false give**: the guards `gs`, then each one's
`Kernel.orParts` in order. -/
def Kernel.orGuards (fuel : Nat) (gs : List (List Summary × SVal × Bool)) :
    List (List Summary × SVal × Bool) :=
  gs ++ gs.flatMap (Kernel.orParts fuel)

/-- **The guard rule at an operand** of the block heading `ctx`, for the guards `gs` and the
operand's own bound `own` (`Kernel.idxStep`'s): the first guard of `Kernel.orGuards` whose
condition is `icmp p x b` with `x` of the operand's key (`Kernel.keyOf`) and `p` taken at a value
that `Kernel.idxLt` reads as `x < b`: `b`'s bound less 1 (`Kernel.IdxBnd.pred`), for a signed
comparison with the obligation that `own`'s term is below the sign bit (and `own`'s). -/
def Kernel.idxGuard (fuel : Nat) (gs : List (List Summary × SVal × Bool))
    (rec : List Summary → SVal → Option Kernel.IdxBnd) (ctx : List Summary) (v : SVal)
    (own : Option Kernel.IdxBnd) : Option Kernel.IdxBnd := do
  let k ← Kernel.keyOf fuel ctx v
  (Kernel.orGuards fuel gs).findSome? fun g => match Kernel.nodeOf fuel g.1 g.2.1 with
    | some (ctx₁, .icmp p _ x b) =>
      if Kernel.keyOf fuel ctx₁ x = some k then
        match Kernel.idxLt p g.2.2 with
        | some false => (rec ctx₁ b).map (·.pred [])
        | some true => do
          let O ← own
          let B ← rec ctx₁ b
          let os ← Kernel.oblig O.hi (B.width - 1)
          some (B.pred (O.obl ++ os))
        | none => none
      else none
    | _ => none

/-- **An upper bound on an operand along a path, at maps**, for every program `P`, kernel `fn`,
fuel, maps `maps` (`Kernel.mapBnd`), guards `gs` and depth: the guard rule's (`Kernel.idxGuard`) or
else the operand's own (`Kernel.idxStep`), each operand below read at one depth less; `none` at
depth 0. The bound's theorem is `Kernel.idxUb_holds_maps` (MojoProof/Kernels/FootIdxEval.lean). -/
def Kernel.idxUbMaps (P : Program) (fn : Func) (fuel : Nat) (maps : List (Nat × Kernel.Extent))
    (gs : List (List Summary × SVal × Bool)) : Nat → List Summary → SVal → Option Kernel.IdxBnd
  | 0, _, _ => none
  | d + 1, ctx, v =>
    let own := Kernel.idxStep P fn fuel maps (Kernel.idxUbMaps P fn fuel maps gs d) ctx v
    (Kernel.idxGuard fuel gs (Kernel.idxUbMaps P fn fuel maps gs d) ctx v own).or own

/-- **An upper bound on an operand along a path**, for every program `P`, kernel `fn`, fuel,
guards `gs` and depth: `Kernel.idxUbMaps` at no map, where the map rule (`Kernel.mapBnd`) bounds
no load; a guard still bounds a loaded operand (`x < b` bounds a loaded `x`, `Kernel.idxGuard`).
The bound's theorem is `Kernel.idxUb_holds` (MojoProof/Kernels/FootIdxEval.lean). -/
def Kernel.idxUb (P : Program) (fn : Func) (fuel : Nat) (gs : List (List Summary × SVal × Bool)) :
    Nat → List Summary → SVal → Option Kernel.IdxBnd :=
  Kernel.idxUbMaps P fn fuel [] gs

end MojoProof.Sym
