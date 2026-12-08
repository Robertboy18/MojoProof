import MojoProof.Kernels.FootPre

/-!
# A kernel's footprint, computed from its paths

The checker that reads a footprint (`Kernel.Foot`, MojoProof/Kernels/FootPre.lean, with the
terms of the arguments, `Kernel.Extent`, and the caller's side of a footprint,
`Kernel.Foot.Pre`) off a kernel's paths for the theorem over a launch family (docs/proofs/safe.md,
"The theorem over a launch family (plan)"), and the start at a footprint's caller:

* `Sym.Kernel.countBound w tw`: a count's bound at its width `w` and its index's truncation
  width `tw`, below `2 ^ (w - 1)` and at most `2 ^ (t - 1)` (`Sym.Kernel.countBound_lt`).
* `Sym.Kernel.idxUb`: an upper bound on an integer operand of a block of a path
  (`Sym.Kernel.IdxBnd`: a term of the arguments, the word's width, whether the value is the
  term's, and the obligations, each a term below a power of 2, under which it holds), read from
  the guards the path takes and the operand's nodes by rules for every program
  (`Sym.Kernel.idxNode`, `Sym.Kernel.idxStep`, `Sym.Kernel.idxGuard`; the rules and their theorem,
  `Sym.Kernel.idxUb_holds`, are in MojoProof/Kernels/FootIdxEval.lean).
* `Sym.Kernel.footOf P fn paths`: the footprint of a kernel's loop-free paths, computed from
  their summaries (the pattern it accepts is in its docstring); `none` for every path it does
  not read, for a kernel with a parameter marked `byval` twice or a non-pointer or a pointer of
  another space than 0 marked `byval` (`Sym.Kernel.byvalOne`), for one with a literal stride at
  or above `2 ^ 31` (`Sym.Kernel.fnStride`), and for one with a `byval` type `Func.byvalPlaced`
  refuses (a copy that cannot be placed, a type with padding, `Layout.dense`, or one the
  semantics does not store, `Layout.encodes`), and for a buffer whose extent names no argument
  and is at or above the bound `Kernel.Foot.Pre`'s field `nowrap` asks of it, `2 ^ 63` bytes in
  a space of 64-bit pointers (`Kernel.Extent.fits`, on both routes of an access; an extent that
  names an argument is not checked, and may be at or above the bound at every arguments). It
  reads a store's index only as the one-dimensional global index
  `block_idx.x * S + thread_idx.x`, at the stride `S` the kernel's literal stride
  (`Sym.Kernel.fnStride`) or else `block_dim.x`, in 64 bits (`Sym.Kernel.isGidx`) or computed
  in 32 bits and zero-extended (`Sym.Kernel.isGidx32`), or the sign extension of the 64-bit
  index's truncation; a load's index as that or as a 64-bit word (`Sym.Kernel.wordW`) with an upper
  bound `Sym.Kernel.idxUb` reads under the path's guards, the buffer's extent then
  `Sym.Kernel.idxCnt` of the bound (the bound plus one when its obligations hold, else `2 ^ 64`,
  which `nowrap` refuses), and a buffer so read is written by no path (`Sym.Kernel.guardExt`;
  `Sym.Kernel.footOf_writes`, MojoProof/Kernels/FootIdx.lean); each special register a call
  whose declaration's return attributes keep every word of a valid launch (`Sym.Kernel.isSreg`);
  at every valid launch such a call's node evaluates to the thread's register word
  (`Sym.Kernel.isSreg_eval`, MojoProof/Kernels/FootIdx.lean). Its launch test is
  `Sym.Kernel.launchOf P fn`, the index test (`Sym.Kernel.idxTest`), the one-dimensional shape,
  `Launch.valid` and the kernel's launch check (`Sym.Kernel.footOf_launch`), and one thread when
  a path loads or stores at a buffer's base itself (`Sym.Kernel.baseAcc`, `Sym.Kernel.pathBase`,
  `Sym.Kernel.footOf_one_written`: every thread's access is at the element 0, so a written buffer
  accessed there asks one thread);
  `Sym.Kernel.Foot.launch_valid` and `Sym.Kernel.Foot.launch_stride` read it back. No block
  of a path it reads but the last exits with `phi`s (`Sym.Kernel.pathAccs_phi`,
  `Sym.Kernel.footOf_phi`). Each access's width is `Layout.stored`, what `Mem.load` and
  `Mem.store` access; each load and store of a buffer is at a data type (`Sym.Kernel.dataTy`),
  at which data bytes decode to a defined value (`Sym.Kernel.dataTy_decode`,
  `Sym.Kernel.dataTy_load`); each load of a copy is whole, at the copy's type
  (`Sym.Kernel.copyLoad_whole`), at which every codec's encoding decodes back
  (`Sym.Kernel.copyLoad_round`); each buffer's base is the first field of a load through its
  copy, or the pointer parameter itself (`Sym.Kernel.bufBase_some`), or an `addrspacecast` of
  one (`Sym.Kernel.bufParam_cast`); no buffer a path loads
  with `!invariant.load` is written (`Sym.Kernel.footOf_inv`); every branch of every path is on
  a condition `Sym.Kernel.condDef` reads as defined (`Sym.Kernel.pathConds`,
  `Sym.Kernel.footOf_conds`: an `icmp` of two defined words of its width, the `xor` or `and` of
  two defined words one, or a `select` of such comparisons and `i1` constants); every obligation of
  every
  block of every path, those its summary records (`Summary.obls`) and the conditions of its
  entry in the path, is one `Sym.Kernel.oblOk` reads as holding (`Sym.Kernel.pathObls`: each
  node reads only nodes before it, through every operand its evaluation reads,
  `Sym.SNode.opnds`, and each node such an obligation names is one that evaluates without a
  fault, `Sym.Kernel.total`: an integer operation, `icmp` or cast of defined words,
  `Sym.Kernel.wordW`, whose operands have no flag, with no division by a word that may be 0 and
  no shift by a register; a float operation at its type other than `frem` with no flag but
  `contract`; a `select` whose condition `Sym.Kernel.condAtom` reads and whose arms are defined
  words or ones it reads; or `Sym.Kernel.gepOk`: a one-index `getelementptr` in space 0 or 1 on a
  footprint buffer's base at a defined word, in any block, whether an access uses it or not, or
  the base itself (`Sym.Kernel.bufParam`, an `addrspacecast` of the pointer among them); the
  obligations are read from the summaries, not computed from the nodes, so a
  hand-built summary that omits one is not refused for it, `footOf_hand_udiv`, while the block
  checker records one with each node `Sym.SState.def` adds), whatever the path's conditions are,
  and every store stores a defined value of
  its type (`Sym.Kernel.pathStores`, `Sym.Kernel.defV`; in FootEval.lean, `Sem.Mem.store_dataBytes`:
  a store of a word at an integer or float type keeps the data bytes) (`Sym.Kernel.footOf_obls`);
  each scalar is a parameter with no `byval` (`Sym.Kernel.footOf_scalar`). `Sym.Kernel.footOf_some`
  gives each part of what it computed. `Sym.Kernel.dataTy_decode`, `Sym.Kernel.dataTy_load`,
  `Sym.Kernel.copyLoad_whole`, `Sym.Kernel.copyLoad_round`, `Sym.Kernel.footOf_inv`,
  `Sym.Kernel.footOf_conds`, `Sym.Kernel.footOf_obls`, the bitwise parameters' scalars' bound and
  type (`Sym.Kernel.bitScalars_bound`, `Sym.Kernel.bitScalars_ty`) and their lemmas are in
  MojoProof/Kernels/FootOf.lean.
* `Sym.Kernel.xorIdx`, `Sym.Kernel.andParts`, `Sym.Kernel.idxGt`, `Sym.Kernel.xorAbove`,
  `Sym.Kernel.guardParts`, `Sym.Kernel.xorCnt` and `Sym.Kernel.xorQ`: the readers of an access
  at a thread's partner, an index the global index xor a word parameter `q`, under a guard or
  conjunct `i < i ^ q` and a guard that bounds it by a count. A buffer `Sym.Kernel.accOf` gives
  has a partner `q` (`Sym.Kernel.FootBuf`'s field `xor`) when the access, a load or a store, is
  at the partner cell (`Sym.Kernel.xorCnt`), or is at the thread's own cell under a guard
  `i < i ^ q` (`Sym.Kernel.xorQ`); any other access has none, and two accesses of one buffer
  join only at one partner (`Sym.Kernel.addBuf`). A partner names a scalar of the footprint
  (`Sym.Kernel.footOf_xor_scalar`). So the source of tests/foot/xor_copy.nvptx.ll, read at
  `i ^ s`, and its destination, written at `i` under `i < i ^ s`, both have the partner `s`, a
  swap kernel's one buffer too, and a read-only source at `i / 2` has none
  (MojoProofTest/FootXor.lean, MojoProofTest/FootHalf.lean). Their lemmas
  (`Sym.Kernel.xorCnt_eval`, `Sym.Kernel.xorQ_cell` and those they are made of) are in
  MojoProof/Kernels/FootXor.lean.
* `Sym.Kernel.chaseReg_lastWith` and `Sym.Kernel.resolve_lastWith`: along a path whose blocks
  exit without `phi`s, at the entry valuation of its last block (`Valuation.lastWith false`), a
  register holds the path's start's value or the value of the entry `Kernel.chaseReg` finds,
  at the entry valuation of the block that sets it, and an operand has the value of what
  `Kernel.resolve` gives; on every valuation.
* `Sym.Kernel.Foot.Pre.start`: the launch starts (`Grid.start` returns `.ok`) for every footprint
  `footOf` gives, every launch of its launch test, and arguments and memory of its
  `Kernel.Foot.Pre`, given the module's premises of `Sym.Grid.start_ok_at`, at the memories that
  keep the caller's blocks.
* `Sym.Kernel.launchArgs_kept`, `Sym.Kernel.start_args_at`, `Sym.Kernel.Foot.Pre.scalar_regs`
  and `Sym.Kernel.Foot.Pre.regs` (MojoProof/Kernels/FootIdx.lean): the start installs the
  argument of a parameter with no `byval` whose attributes give it back on every memory that keeps
  the caller's blocks
  (`Sym.Kernel.byval_none`), each thread's arguments are made from a memory of every invariant of
  the launch's allocations, so at a footprint's caller every register naming a scalar's
  parameter holds the scalar's argument, a word below its bound, in each thread's start frame:
  the premise on the registers of `Sym.Kernel.defd_eval` and `Sym.Kernel.condDef_eval` there,
  and on the count's of `Sym.Kernel.guardCount_lt`.
* The launch's facts (`Sym.Kernel.Foot.launch_valid`, `Sym.Kernel.Foot.cell_word`) and the
  global index's word below a count (`Sym.Kernel.Foot.index_word`, `Sym.Kernel.Foot.index_in`,
  `Sym.Kernel.Foot.index_nowrap`) are in MojoProof/Kernels/FootLaunch.lean; the special registers'
  nodes, the cells and the guards' comparisons (`Sym.Kernel.isSreg_eval`,
  `Sym.Kernel.cellOf_none`, `Sym.Kernel.cellOf_injective`, `Sym.Kernel.ltPol_slt`,
  `Sym.Kernel.ultPol_ult`, `Sym.Kernel.cmp_lt`, `Sym.Kernel.cmp_lt_mul`,
  `Sym.Kernel.guardBound_some`) in MojoProof/Kernels/FootIdx.lean.

The operands these definitions read evaluated along a path (`Sym.Kernel.nodeOf_lastWith`,
`Sym.Kernel.isGidx_eval`, `Sym.Kernel.indexKey_eval`, `Sym.Kernel.defd_eval`,
`Sym.Kernel.condDef_eval`, `Sym.Kernel.keyOf_lastWith` and `Sym.Kernel.guardCount_lt`) are in
MojoProof/Kernels/FootEval.lean. The rest of the link from the summaries' operands to these
values along a run (the run's valuations along a path its `lastWith` ones, whose registers at the
path's start are the start frame's, and each access of a run along a path inside its buffer's
extent), and the theorem from `Kernel.Foot.Pre` to `Kernel.Safe`, are not here.
vector_addition's footprint computed by `footOf` is in MojoProof/Kernels/VaddFoot.lean, and a
launch, arguments and memory of its `Kernel.Foot.Pre` at each of two launches are in
MojoProofTest/Foot.lean; kernels whose
obligations or stores `footOf` refuses (a division by 0 or by a count that may be 0, a store of
`poison` or at a type that is no data type), and ones it accepts, are in MojoProofTest/FootObl.lean.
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

/-- **A register chased back along a path holds the value of its entry**, for every valuation
`V`, label `l`, conditions, summary `S`, path `ps` whose blocks before the last exit without
`phi`s (no `Exit.phi`), and register `r`: at the entry valuation of the path's last block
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
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)).toOption := by
  induction ps using List.reverseRecOn with
  | nil => exact rfl
  | append_singleton qs q ih =>
    have hd : ((l, ds, S) :: (qs ++ [q])).dropLast = (l, ds, S) :: qs := by
      rw [← List.cons_append, List.dropLast_concat]
    rw [hd] at hx
    have ih := ih fun b hb => hx b (List.mem_of_mem_dropLast hb)
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S qs
    have hc : (((l, ds, S) :: (qs ++ [q])).map (·.2.2)).reverse.tail =
        (V.lastWith false l S qs).2.2 :: pre := by
      rw [← List.cons_append, List.map_append, List.reverse_append, hpre]; rfl
    have hlast : (V.lastWith false l S (qs ++ [q])).1 =
        (V.lastWith false l S qs).1.intoWith false (V.lastWith false l S qs).2.1
          (V.lastWith false l S qs).2.2 := by
      rw [Valuation.lastWith_append]; rfl
    have hS : ∀ x d e, (V.lastWith false l S qs).2.2.exit ≠ .phi x d e := by
      have hm : (V.lastWith false l S qs).2.2 ∈ ((l, ds, S) :: qs).map (·.2.2) := by
        rw [← List.mem_reverse, hpre]; exact List.mem_cons_self
      obtain ⟨b, hb, he⟩ := List.mem_map.1 hm
      rw [← he]; exact hx b hb
    have hinto : ((V.lastWith false l S qs).1.intoWith false (V.lastWith false l S qs).2.1
        (V.lastWith false l S qs).2.2).regs r =
        regVal (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)
          (V.lastWith false l S qs).2.2.regs r := by
      unfold Valuation.intoWith
      cases hxe : (V.lastWith false l S qs).2.2.exit with
      | phi x d e => exact absurd hxe (hS x d e)
      | _ => rfl
    rw [hc, hlast, hinto]
    unfold regVal
    cases hv : (V.lastWith false l S qs).2.2.regs.lookup r with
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

/-- **An operand resolved along a path has the value of what it resolves to**, for every
valuation `V`, label `l`, conditions, summary `S`, fuel, path `ps` whose blocks exit without
`phi`s (no `Exit.phi`), and operand `v` of the path's last block: at the entry valuations
(`Valuation.lastWith false`) and node values (`vals`) of the blocks, `v`'s value (as an
`Option`) is `V`'s value of register `r` when `Kernel.resolve` gives `.inl r` (a register no
block before sets), and the value of `v'` at the last block of a prefix `qs` of `ps` when it
gives `.inr (ctx, v')`, `ctx` that block's context (by `Kernel.chaseReg_lastWith` at each
register followed). On every valuation, not only along a run. -/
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
    | none => True := by
  induction fuel with
  | zero =>
    intro ps _ v
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S ps
    rw [hpre]
    cases v with
    | reg r => simp only [Kernel.resolve]
    | _ => simp only [Kernel.resolve]; exact ⟨ps, List.prefix_refl ps, hpre, rfl⟩
  | succ n ih =>
    intro ps hx v
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S ps
    rw [hpre]
    cases v with
    | reg r =>
      have hc := Kernel.chaseReg_lastWith (V := V)
        (fun b hb => hx b (List.mem_of_mem_dropLast hb)) r
      rw [hpre] at hc
      simp only [List.tail_cons] at hc
      have hr : ((SVal.reg r).eval (V.lastWith false l S ps).1
          (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)).toOption =
          (V.lastWith false l S ps).1.regs r := by
        simp only [SVal.eval]
        cases (V.lastWith false l S ps).1.regs r <;> rfl
      simp only [Kernel.resolve]
      rcases hch : Kernel.chaseReg r pre with _ | ⟨ctx', v'⟩
      · simp only [hch] at hc ⊢
        rw [hr]; exact hc
      · simp only [hch] at hc ⊢
        obtain ⟨qs, hq, rfl, he⟩ := hc
        have hi := ih (ps := qs) (fun b hb => hx b (by
          rcases List.mem_cons.1 hb with h | h
          · exact h ▸ List.mem_cons_self
          · exact List.mem_cons_of_mem _ (hq.subset h))) v'
        revert hi
        rcases hres : Kernel.resolve n (((l, ds, S) :: qs).map (·.2.2)).reverse v'
          with _ | (r' | ⟨ctx'', v''⟩)
        · simp only [hres]; exact fun _ => trivial
        · simp only [hres]; intro h; rw [hr, he]; exact h
        · simp only [hres]
          rintro ⟨qs', hq', hc', he'⟩
          exact ⟨qs', hq'.trans hq, hc', by rw [hr, he, he']⟩
    | _ => simp only [Kernel.resolve]; exact ⟨ps, List.prefix_refl ps, hpre, rfl⟩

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

/-- **Whether an operand is a special register of the `x` dimension along a path**: operand `v`
of the block heading `ctx` is the node of a call (`SNode.call`, `Kernel.nodeOf`), with no
argument, of a function that `P.intrinsics` names the special register `r` at `x`
(`Intrinsic.sreg r .x`) and that the module declares returning `i32` with return attributes
that keep every word the register takes on a valid launch (`keepsWord 32 r.lo (r.hi .x)`:
`noundef`, or a `range` containing `[r.lo, r.hi .x)`). A declaration with a narrower `range`
makes the call's result `poison`, and with `noundef` undefined behavior, at some valid launch. -/
def Kernel.isSreg (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal)
    (r : SReg) : Bool :=
  match Kernel.nodeOf fuel ctx v with
  | some (_, .call lbl pc) => match fn.stmtAt lbl pc with
    | some ⟨_, .call _ _ (.fn g) [], _⟩ =>
      match P.intrinsics.lookup g, P.module.funcs.find? (·.name == g) with
      | some (.sreg r' .x), some d => decide (r' = r) && decide (d.ret = Ty.int 32) &&
        d.retAttrs.all (keepsWord 32 r.lo (r.hi .x))
      | _, _ => false
    | _ => false
  | _ => false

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
the positive `C`, at any width; `none` when no statement multiplies either by a literal. A
kernel with a literal stride has the global index `ctaid.x * C + tid.x` (`Kernel.isGidx`,
`Kernel.isGidx32`) and not `ctaid.x * ntid.x + tid.x`, and its launch test asks `block.x ≤ C`
(`Kernel.idxTest`), so that thread `n`'s index, its cell `Kernel.cellOf`, is no other thread's. -/
def Kernel.fnStride (fn : Func) : Option Nat :=
  fn.blocks.toList.findSome? fun b => b.stmts.toList.findSome? fun s => match s.inst with
    | .bin .mul _ _ (.loc a) (.int c) =>
      if Kernel.ctaidCall fn a || Kernel.ctaidZext fn a then
        if 0 < c then some c.toNat else none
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
`mul` whose first operand is the result of a statement of `fn` calling
`llvm.nvvm.read.ptx.sreg.ctaid.x` with no arguments (`Kernel.ctaidCall`). Only such a kernel has
a global index computed in 32 bits (`Kernel.isGidx32`), and its launch test bounds its thread
count (`Kernel.idxTest`). -/
def Kernel.fn32 (fn : Func) : Bool :=
  fn.blocks.toList.any fun b => b.stmts.toList.any fun s => match s.inst with
    | .bin .mul _ (.int w) (.loc a) _ => w == 32 && Kernel.ctaidCall fn a
    | _ => false

/-- **Whether an operand is the one-dimensional global index computed in 32 bits**: the kernel
multiplies `ctaid.x` in 32 bits (`Kernel.fn32`), and operand `v` of the block heading `ctx` is
the 32-bit `add` of the 32-bit `mul` of `ctaid.x` by the stride, and `tid.x` (`Kernel.isSreg`),
with every flag: the IR of `block_idx.x * block_dim.x + thread_idx.x` on `UInt32`s, the stride
`ntid.x` in a kernel without a literal stride or the kernel's literal stride
(`Kernel.strideLit`). At a launch of `Kernel.idxTest` it is each thread's cell
(`Kernel.cellOf`) below `2 ^ 31`. -/
def Kernel.isGidx32 (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Bool :=
  Kernel.fn32 fn && match Kernel.nodeOf fuel ctx v with
  | some (c₁, .bin .add _ 32 p t) =>
    (match Kernel.nodeOf fuel c₁ p with
      | some (c₂, .bin .mul _ 32 b n) =>
        Kernel.isSreg P fn fuel c₂ b .ctaid && (Kernel.strideLit fn 32 n ||
          Kernel.fnStride fn == none && Kernel.isSreg P fn fuel c₂ n .ntid)
      | _ => false) && Kernel.isSreg P fn fuel c₁ t .tid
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
`a` and `none` when `v` is the `zext` to 64 bits of `a` and `a` the 32-bit global index
(`Kernel.isGidx32`; a guard compares `a`, the address takes `v`), the key of `v` and `none` when
`v` is the 64-bit global index itself, and `none` otherwise (an index the global index does not
give, which may be negative). -/
def Kernel.indexKey (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option ((Nat ⊕ (Nat × SVal)) × Option Nat) :=
  let self := if Kernel.isGidx P fn fuel ctx v then (Kernel.keyOf fuel ctx v).map (·, none)
    else none
  match Kernel.nodeOf fuel ctx v with
  | some (ctx₁, .cast .sext 64 a) => match Kernel.nodeOf fuel ctx₁ a with
    | some (ctx₂, .cast .trunc t x) =>
      if Kernel.isGidx P fn fuel ctx₂ x then (Kernel.keyOf fuel ctx₂ x).map (·, some t) else none
    | _ => self
  | some (ctx₁, .cast .zext 64 a) =>
    if Kernel.isGidx32 P fn fuel ctx₁ a then (Kernel.keyOf fuel ctx₁ a).map (·, none) else self
  | _ => self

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

/-- **The remainder rule at `sub x, m`** of the block heading `ctx`, for every fuel and bound
`rec` of the operands: when `m` is `mul (zext (select (icmp eq t, 0), 0, udiv (trunc x'), d)), e`
(`Kernel.nodeOf` at each operand), `x'` of `x`'s key (`Kernel.keyOf`), `e` and `t` exactly one
term `E`, and `d` exactly `E` or `Kernel.Extent.ite0 E 1 E` (`d`'s value is `E`'s when `E` is not
0): `ite0 E X (E - 1)` at `x`'s bound's width, for `x`'s bound `X` (`x - (x / E) * E` is
`x % E`, and `x` when `E` is 0), with the obligation that `X` is below `2 ^ v` for the `udiv`'s
width `v`; `none` otherwise. -/
def Kernel.remBnd (fuel : Nat) (rec : List Summary → SVal → Option Kernel.IdxBnd)
    (ctx : List Summary) (x m : SVal) : Option Kernel.IdxBnd := do
  let (cb, .bin .mul _ _ q e) ← Kernel.nodeOf fuel ctx m | none
  let (cq, .cast .zext _ q₁) ← Kernel.nodeOf fuel cb q | none
  let (cs, .select _ c (.int _ 0) q₂) ← Kernel.nodeOf fuel cq q₁ | none
  let (cc, .icmp .eq _ t (.int _ 0)) ← Kernel.nodeOf fuel cs c | none
  let (cu, .bin .udiv _ v y d) ← Kernel.nodeOf fuel cs q₂ | none
  let (cy, .cast .trunc _ x') ← Kernel.nodeOf fuel cu y | none
  let k ← Kernel.keyOf fuel ctx x
  guard (Kernel.keyOf fuel cy x' = some k)
  let X ← rec ctx x
  let E ← rec cb e
  let T ← rec cc t
  let D ← rec cu d
  let os ← Kernel.oblig X.hi v
  if E.exact ∧ T.exact ∧ D.exact ∧ T.hi = E.hi ∧
      (D.hi = E.hi ∨ D.hi = (Kernel.Extent.ite0 E.hi (.const 1) E.hi).norm) then
    some ⟨(Kernel.Extent.ite0 E.hi X.hi (.sub E.hi (.const 1))).norm, X.width, false,
      X.obl ++ E.obl ++ T.obl ++ D.obl ++ os⟩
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

/-- **The rules at a node** of the block heading `ctx`, for every program `P`, kernel `fn`, fuel
and bound `rec` of the operands (of the blocks of the path): `add`, `mul`, `udiv`, `sdiv`, `xor`,
`ashr`, `urem`, `sub` (the remainder rule, `Kernel.remBnd`), `trunc`, `zext`, `sext`, `select` on
`icmp eq x, 0`, `select` on any other node (`Kernel.IdxBnd.join`) and a call with a `range`, as
the module's docstring says; `none` for every other node. -/
def Kernel.idxNode (P : Program) (fn : Func) (fuel : Nat)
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
    let oa ← Kernel.oblig A.hi (w - 1)
    let ob ← Kernel.oblig B.hi (w - 1)
    some ⟨.const (2 ^ (w - 1) - 1), w, false, A.obl ++ B.obl ++ oa ++ ob⟩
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
  | .bin .sub _ _ a b => Kernel.remBnd fuel rec ctx a b
  | .cast .trunc w a | .cast .zext w a => do
    Kernel.IdxBnd.cast w (← rec ctx a) []
  | .cast .sext w a => do
    let A ← rec ctx a
    let os ← Kernel.oblig A.hi (A.width - 1)
    Kernel.IdxBnd.cast w A os
  | .select _ c a b => do
    let (ctx₁, .icmp .eq _ x (.int _ 0)) ← Kernel.nodeOf fuel ctx c |
      (rec ctx a).bind fun A => (rec ctx b).bind fun B => A.join B
    let X ← rec ctx₁ x
    let A ← rec ctx a
    let B ← rec ctx b
    if X.exact ∧ A.width = B.width then
      some ⟨(Kernel.Extent.ite0 X.hi A.hi B.hi).norm, A.width, A.exact && B.exact,
        X.obl ++ A.obl ++ B.obl⟩
    else none
  | .call lbl pc => Kernel.callBnd P fn lbl pc
  | _ => none

/-- **The rules at an operand** of the block heading `ctx`: a literal, a register of the path's
start naming an integer parameter, and a node's rules (`Kernel.idxNode`, at the node
`Kernel.nodeOf` reads); `none` otherwise. -/
def Kernel.idxStep (P : Program) (fn : Func) (fuel : Nat)
    (rec : List Summary → SVal → Option Kernel.IdxBnd) (ctx : List Summary) (v : SVal) :
    Option Kernel.IdxBnd :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => (Kernel.paramOf fn r).bind fun q => match fn.params[q]? with
    | some ⟨.int w, _, _⟩ => some ⟨.word q, w, true, []⟩
    | _ => none
  | some (.inr (_, .int w i)) => some ⟨.const (BitVec.ofInt w i).toNat, w, true, []⟩
  | _ => (Kernel.nodeOf fuel ctx v).bind fun n => Kernel.idxNode P fn fuel rec n.1 n.2

/-- **The guard rule at an operand** of the block heading `ctx`, for the guards `gs` and the
operand's own bound `own` (`Kernel.idxStep`'s): the first guard whose condition is
`icmp p x b` with `x` of the operand's key (`Kernel.keyOf`) and `p` taken at a value that
`Kernel.idxLt` reads as `x < b`: `b`'s bound less 1 (`Kernel.IdxBnd.pred`), for a signed
comparison with the obligation that `own`'s term is below the sign bit (and `own`'s). -/
def Kernel.idxGuard (fuel : Nat) (gs : List (List Summary × SVal × Bool))
    (rec : List Summary → SVal → Option Kernel.IdxBnd) (ctx : List Summary) (v : SVal)
    (own : Option Kernel.IdxBnd) : Option Kernel.IdxBnd := do
  let k ← Kernel.keyOf fuel ctx v
  gs.findSome? fun g => match Kernel.nodeOf fuel g.1 g.2.1 with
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

/-- **An upper bound on an operand along a path**, for every program `P`, kernel `fn`, fuel,
guards `gs` and depth: the guard rule's (`Kernel.idxGuard`) or else the operand's own
(`Kernel.idxStep`), each operand below read at one depth less; `none` at depth 0. The bound's
theorem is `Kernel.idxUb_holds` (MojoProof/Kernels/FootIdxEval.lean). -/
def Kernel.idxUb (P : Program) (fn : Func) (fuel : Nat) (gs : List (List Summary × SVal × Bool)) :
    Nat → List Summary → SVal → Option Kernel.IdxBnd
  | 0, _, _ => none
  | d + 1, ctx, v =>
    let own := Kernel.idxStep P fn fuel (Kernel.idxUb P fn fuel gs d) ctx v
    (Kernel.idxGuard fuel gs (Kernel.idxUb P fn fuel gs d) ctx v own).or own

/-- **Whether an integer operation on words of width `w` with divisor or shift amount `b` gives
a word**: a division or remainder (`udiv`, `urem`, `sdiv`, `srem`) only by an integer constant
whose `w`-bit word is not 0 (`intBits` faults on a zero divisor), and for the signed ones also not
all ones (`intBits` faults on the smallest word divided by -1); a shift (`shl`, `lshr`, `ashr`)
only by an integer constant whose `w`-bit word is below `w` (`intBits` gives `poison` for a shift
by `w` or more, flags or none); every other operation (`add`, `sub`, `mul`, `and`, `or`, `xor`)
on any operand. -/
def Kernel.binOk (op : BinOp) (w : Nat) (b : SVal) : Bool :=
  match op, b with
  | .udiv, .int _ c | .urem, .int _ c => decide (BitVec.ofInt w c ≠ 0)
  | .sdiv, .int _ c | .srem, .int _ c =>
    decide (BitVec.ofInt w c ≠ 0) && decide (BitVec.ofInt w c ≠ BitVec.allOnes w)
  | .shl, .int _ c | .lshr, .int _ c | .ashr, .int _ c => decide ((BitVec.ofInt w c).toNat < w)
  | .udiv, _ | .urem, _ | .sdiv, _ | .srem, _ | .shl, _ | .lshr, _ | .ashr, _ => false
  | _, _ => true

/-- **Whether a load's earlier effects store loaded words**, for kernel `fn`, the summary `S` of
the load's block and the effects `es` before the load (`SNode.loadAfter`'s): each effect of `es`
is a `load`, or a `store` whose statement in `fn` stores an integer of width `w` (`.int w`) and
whose value is a node of `S` that is a `load` its block's effects hold of an integer of width
`w`. Such a store writes a word of the loaded bytes, data when those are
(`Kernel.Foot.load_ints`). -/
def Kernel.storesLoaded (fn : Func) (S : Summary) (es : List SEff) : Bool :=
  es.all fun
    | .load .. => true
    | .store lbl pc (.node i) _ => match S.nodes[i]?, fn.stmtAt lbl pc with
      | some (.load l' pc' q), some ⟨_, .store _ (.mk (.int w) _) _ _, _⟩ =>
        S.effs.contains (.load l' pc' q) && match fn.stmtAt l' pc' with
          | some ⟨_, .load _ (.int w') _ _, _⟩ => w' == w
          | _ => false
      | _, _ => false
    | _ => false

/-- **The width of a held integer load**, of an operand `v` of the block heading `ctx`: `some w`
when `v` is a `load` node that its block's effects hold (`Summary.effs`) whose statement in `fn`
loads an integer of width `w` (`.int w`), any buffer and any width, or such a load after effects
`es` of its block (`SNode.loadAfter`) that are the first of the block's effects
(`List.isPrefixOf`) and store only loaded words (`Kernel.storesLoaded`); `none` otherwise.
Under the premise `Kernel.IntLoads` (its loads' bytes are data, `Kernel.Foot.load_ints`) such a
load is some defined word of width `w`; it is not said to be a word `es` stored (the load may read
another buffer than the stores write). -/
def Kernel.loadW (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) : Option Nat :=
  match Kernel.nodeOf fuel ctx v with
  | some (c, .load lbl pc p) =>
    if (c.head?.any fun S => S.effs.contains (.load lbl pc p)) = true then
      match fn.stmtAt lbl pc with
      | some ⟨_, .load _ (.int w) _ _, _⟩ => some w
      | _ => none
    else none
  | some (c, .loadAfter lbl pc p es) =>
    if (c.head?.any fun S => S.effs.contains (.load lbl pc p) && es.isPrefixOf S.effs &&
        Kernel.storesLoaded fn S es) = true then
      match fn.stmtAt lbl pc with
      | some ⟨_, .load _ (.int w) _ _, _⟩ => some w
      | _ => none
    else none
  | _ => none

/-- **The width of a defined word**, for the parameters `sc` of the footprint's scalars, whether
held integer loads are read (`ld`), at
depth `d`, of an operand `v` of the block heading `ctx`: `some w` when `v` is an integer constant
of width `w`, or (at a positive depth) the one-dimensional global index (`Kernel.isGidx`, width
64; computed in 32 bits, `Kernel.isGidx32`, with or without flags, width 32), the call of a special
register `tid.x`, `ntid.x` or `ctaid.x` (`Kernel.isSreg`, width 32), a
register no block of the path sets that is an integer parameter of width `w` in `sc` (a footprint
scalar, a word of its width by `Kernel.Foot.Pre`'s field `scalars`), a `trunc`, `zext` or `sext`
to `w` bits of a defined word at the depth below, an integer operation with no flag at width
`w` on two defined words of width `w` at the depth below that `Kernel.binOk` accepts, (width
1) an `icmp` at width `w'` of two defined words of width `w'` at the depth below, or a `select`
whose condition is a defined word of width 1 and whose two arms are defined words of width `w` at
the depth below (`selectV` picks an arm by the condition's bit 0), or, when `ld` holds, a held
integer load of width `w` (`Kernel.loadW`); `none` otherwise: an operand that may be `poison` or
`undef` (a parameter that is no scalar, a loaded value when `ld` is `false`, an operation with
flags, a shift by a register) has none. -/
def Kernel.wordWith (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ld : Bool) :
    Nat → List Summary → SVal → Option Nat
  | 0, _, v => match v with
    | .int w _ => some w
    | _ => none
  | d + 1, ctx, v => match v with
    | .int w _ => some w
    | _ =>
      if Kernel.isGidx P fn fuel ctx v then some 64
      else if Kernel.isGidx32 P fn fuel ctx v then some 32
      else if Kernel.isSreg P fn fuel ctx v .tid || Kernel.isSreg P fn fuel ctx v .ntid ||
        Kernel.isSreg P fn fuel ctx v .ctaid then some 32
      else match Kernel.resolve fuel ctx v with
        | some (.inl r) => match Kernel.paramOf fn r with
          | some q => if sc.contains q then
              (match fn.params[q]? with
                | some ⟨.int w, _, _⟩ => some w
                | _ => none)
            else none
          | none => none
        | _ => match Kernel.nodeOf fuel ctx v with
          | some (ctx₁, .cast op w a) =>
            if op = .trunc ∨ op = .zext ∨ op = .sext then
              (Kernel.wordWith P fn fuel sc ld d ctx₁ a).map fun _ => w
            else none
          | some (ctx₁, .bin op fl w a b) =>
            if fl.nuw = false ∧ fl.nsw = false ∧ fl.exact = false ∧ fl.disjoint = false ∧
                Kernel.wordWith P fn fuel sc ld d ctx₁ a = some w ∧
                Kernel.wordWith P fn fuel sc ld d ctx₁ b = some w ∧ Kernel.binOk op w b = true then
              some w
            else none
          | some (ctx₁, .icmp _ w a b) =>
            if Kernel.wordWith P fn fuel sc ld d ctx₁ a = some w ∧
                Kernel.wordWith P fn fuel sc ld d ctx₁ b = some w then
              some 1
            else none
          | some (ctx₁, .select _ c a b) =>
            match Kernel.wordWith P fn fuel sc ld d ctx₁ a with
            | some w =>
              if Kernel.wordWith P fn fuel sc ld d ctx₁ c = some 1 ∧
                  Kernel.wordWith P fn fuel sc ld d ctx₁ b = some w then
                some w
              else none
            | none => none
          | _ => if ld then Kernel.loadW fn fuel ctx v else none

/-- **The width of a defined word, no load read**: `Kernel.wordWith` with `ld` false, the reading
of an index or a node's operand, where a load is no defined word. -/
def Kernel.wordW (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    Nat → List Summary → SVal → Option Nat :=
  Kernel.wordWith P fn fuel sc false

/-- **The count of a read at a bounded index**, from the index's bound `B` (`Kernel.idxUb`): `B`'s
term plus 1 when each of `B`'s obligations holds (its term divided by 2 to the power of its width
is 0), else `2 ^ 64`, an extent `Kernel.Foot.Pre`'s field `nowrap` refuses at every positive size
(`Kernel.idxCnt_eval`): the caller's side of a footprint asks the obligations through the extent. -/
def Kernel.idxCnt (B : Kernel.IdxBnd) : Kernel.Extent :=
  B.obl.foldr (fun o e => .ite0 (.div o.1 (.const (2 ^ o.2))) e (.const (2 ^ 64)))
    (.add B.hi (.const 1))

/-- **Whether an extent is a count times a literal size**, the count a word parameter's, a
literal or a product whose first factor is a word parameter's (`Kernel.prodExt` of a nonempty
list): the extents `Kernel.accOf` gives at a guard, the only ones `Kernel.footOf` lets a written
buffer have (`Kernel.footOf_writes`); `Kernel.idxCnt`'s count is none of them. -/
def Kernel.guardExt : Kernel.Extent → Bool
  | .mul (.word _) (.const _) | .mul (.const _) (.const _) | .mul (.mul (.word _) _) (.const _) =>
    true
  | _ => false

/-- **Whether an extent is one element**: the literal count 1 times a size, the extent
`Kernel.baseAcc` gives an access at a buffer's base (and `Kernel.accOf` an access under a guard by
the literal 1). `Kernel.footOf`'s launch test asks one thread when a path has an access at a
buffer's base and a written buffer has such an extent (`Kernel.footOf_one_written`). -/
def Kernel.unitExt : Kernel.Extent → Bool
  | .mul (.const 1) _ => true
  | _ => false

/-- **The count and scalar of an index a guard bounds**, at the access's space `sp` and element
size `size`, of an index `idx` of the block heading `ctx`: the first guard of `gs` that
`Kernel.guardBound` reads at the index's key (`Kernel.indexKey`); when none does and the index has
no truncation, the first that `Kernel.guardProd` reads at that key, as the product of its word
parameters (`Kernel.prodExt`) with no scalar; when the count times the size passes
`Kernel.Extent.fits` in the space (a word parameter's count or a product always does; a literal's
only when its extent in bytes is below the sign bit of the space's pointers), the check
`Kernel.footOf` asks of every buffer's extent. A product with a truncation is not read: at a
truncation to `t` bits the index is the sign extension of the cell's low `t` bits, the cell
itself only below `2 ^ (t - 1)`, which a product up to `2 ^ t` does not give. -/
def Kernel.guardCnt (P : Program) (fn : Func) (fuel : Nat) (gs : List (List Summary × SVal × Bool))
    (sp size : Nat) (ctx : List Summary) (idx : SVal) :
    Option (Kernel.Extent × Option Kernel.FootScalar) := do
  let (k, tw) ← Kernel.indexKey P fn fuel ctx idx
  let (cnt, s) ← (match gs.findSome? (Kernel.guardBound fn fuel tw k) with
    | some r => some r
    | none => if tw = none then
        (gs.findSome? (Kernel.guardProd fn fuel k)).map fun r => (Kernel.prodExt r.1, none)
      else none)
  guard ((Kernel.Extent.mul cnt (.const size)).fits P.layout sp = true)
  some (cnt, s)

/-- **The xor index's reading**: an operand `v` in context `ctx` that `Kernel.nodeOf` gives as the
node `xor i64 a b` with `a` the global index (`Kernel.isGidx`) and `b` a word parameter
(`Kernel.countParam` at 64 bits) of width at most 64 gives that parameter and its width; anything
else `none`. -/
def Kernel.xorIdx (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option (Nat × Nat) :=
  match Kernel.nodeOf fuel ctx v with
  | some (c₁, .bin .xor _ 64 a b) =>
    if Kernel.isGidx P fn fuel c₁ a then
      (Kernel.countParam fn fuel 64 c₁ b).filter fun qw => decide (qw.2 ≤ 64)
    else none
  | _ => none

/-- **A guard's conjuncts**: a guard `g` (context, condition, value taken) taken true whose
condition `Kernel.nodeOf` gives as `select c, a, false` (the `i1` literal 0 as its false arm)
splits into `a` taken true and, when `Kernel.nodeOf` gives `c` as an `icmp`, `c` taken true, each
in the context of the `select`; any other guard gives none. -/
def Kernel.andParts (fuel : Nat) (g : List Summary × SVal × Bool) :
    List (List Summary × SVal × Bool) :=
  if g.2.2 then
    match Kernel.nodeOf fuel g.1 g.2.1 with
    | some (ctx₁, .select _ c a (.int 1 0)) =>
      (match Kernel.nodeOf fuel ctx₁ c with
        | some (_, .icmp ..) => [(ctx₁, c, true)]
        | _ => []) ++ [(ctx₁, a, true)]
    | _ => []
  else []

/-- **How a comparison taken at a value says its first operand is above its second**: `some
false` (unsigned) for `icmp ugt` taken as true and `icmp ule` as false, `some true` (signed) for
`icmp sgt` as true and `icmp sle` as false, `none` otherwise; `Kernel.idxLt` with the operands
the other way round. -/
def Kernel.idxGt : ICmp → Bool → Option Bool
  | .ugt, true | .ule, false => some false
  | .sgt, true | .sle, false => some true
  | _, _ => none

/-- **The partner-above guard's reading**: for a guard `g` (context, condition, value taken) whose
condition `Kernel.nodeOf` gives as a 64-bit `icmp p x y`, the word parameter `q` and its width `w`
when `p` and the value say `x` is below `y` (`Kernel.idxLt`, signed or unsigned), `x` is the global
index (`Kernel.isGidx`) and `Kernel.xorIdx` reads `y` as the global index xor `q`, or when they say
`x` is above `y` (`Kernel.idxGt`), `Kernel.xorIdx` reads `x` so and `y` is the global index: the
guard `i < i ^ q` of a step that pairs a cell with its partner; `none` otherwise. -/
def Kernel.xorAbove (P : Program) (fn : Func) (fuel : Nat) (g : List Summary × SVal × Bool) :
    Option (Nat × Nat) :=
  match Kernel.nodeOf fuel g.1 g.2.1 with
  | some (ctx₁, .icmp p 64 x y) =>
    if ((Kernel.idxLt p g.2.2).isSome && Kernel.isGidx P fn fuel ctx₁ x) = true then
      Kernel.xorIdx P fn fuel ctx₁ y
    else if ((Kernel.idxGt p g.2.2).isSome && Kernel.isGidx P fn fuel ctx₁ y) = true then
      Kernel.xorIdx P fn fuel ctx₁ x
    else none
  | _ => none

/-- **A path's guards and their conjuncts**: each guard of `gs` (context, condition, value taken)
followed by the parts `Kernel.andParts` splits it into, in order. -/
def Kernel.guardParts (fuel : Nat) (gs : List (List Summary × SVal × Bool)) :
    List (List Summary × SVal × Bool) :=
  gs.flatMap fun g => g :: Kernel.andParts fuel g

/-- **The partner, count and scalar of an index at a partner**, at the access's space `sp` and
element size `size`, of an index `idx` of the block heading `ctx` under the guards `gs` the path
takes before it: when `Kernel.xorIdx` reads `idx` as the global index xor the word parameter `q`
of width `w`, a guard of `gs` or a conjunct of one (`Kernel.guardParts`) is `i < i ^ q`
(`Kernel.xorAbove`), and the first of them that `Kernel.guardBound` reads at `idx`'s key
(`Kernel.keyOf`, no truncation) bounds it by a count whose extent, the count times the size,
passes `Kernel.Extent.fits` in the space: `q`, the count and its scalar; `none` otherwise. The
reading of a load or store at a thread's partner cell, a buffer's partner `q` and its extent the
count times the size, that `Kernel.accOf` takes when the count is a word parameter's. -/
def Kernel.xorCnt (P : Program) (fn : Func) (fuel : Nat) (gs : List (List Summary × SVal × Bool))
    (sp size : Nat) (ctx : List Summary) (idx : SVal) :
    Option (Nat × Kernel.Extent × Option Kernel.FootScalar) := do
  let (q, w) ← Kernel.xorIdx P fn fuel ctx idx
  let k ← Kernel.keyOf fuel ctx idx
  guard (((Kernel.guardParts fuel gs).any fun g => Kernel.xorAbove P fn fuel g == some (q, w)) =
    true)
  let (cnt, s) ← (Kernel.guardParts fuel gs).findSome? (Kernel.guardBound fn fuel none k)
  guard ((Kernel.Extent.mul cnt (.const size)).fits P.layout sp = true)
  some (q, cnt, s)

/-- **The partner of a path's guards**: the word parameter `q` of the first guard of `gs` or
conjunct of one (`Kernel.guardParts`) that `Kernel.xorAbove` reads as `i < i ^ q`; `none` when
there is none. The partner `Kernel.accOf` gives an access at the thread's own cell, so that the
buffer of an access at the cell and of one at the partner cell under the same guard is one
buffer with one partner (`Kernel.addBuf`), and a thread with such a guard has the cell below
its partner (`Kernel.xorQ_cell`). -/
def Kernel.xorQ (P : Program) (fn : Func) (fuel : Nat) (gs : List (List Summary × SVal × Bool)) :
    Option Nat :=
  (Kernel.guardParts fuel gs).findSome? fun g => (Kernel.xorAbove P fn fuel g).map (·.1)

/-- **An access's buffer, extent and scalar**, for the `load` (`st = false`) or `store` (`st =
true`) at position `pc` of block `lbl` of `fn`, of type `t` at alignment `al`, through the operand
`p`, a pointer of address space `sp`, of the block heading `ctx`, with the conditions `gs` the path
takes before it (each with the value it is taken at), a load with `!invariant.load` when `inv`:
when `sp` is 0 (generic) or 1 (global, the space of a buffer's block, `Mem.Buffer`; in another
space `Mem.addr` gives the block no address) with 64-bit pointers (`Layout.ptr`: an index below
a buffer's extent is then below `2 ^ 63`, `Kernel.Foot.Pre.gep_node`), `t`'s width
(`Layout.stored`, the bytes `Mem.load` and `Mem.store` access: an aggregate's allocation size,
not its store size, which is 0) is positive, its type is a data type
(`Kernel.dataTy`: data bytes decode to a defined value of it, `Kernel.dataTy_decode`; a store's
too, so that a defined value it stores, `Kernel.pathStores`, leaves data bytes), the access
has an alignment `a` that divides that width (so every element's address is as aligned as the
buffer's) and `p` is the one-index `getelementptr` on a pointer of space `sp` of an element of that
size on the base of a buffer's parameter (`Kernel.bufParam`) at an index, the one-dimensional global
index, the sign extension of its truncation or the `zext` of the global index computed in 32 bits
(`Kernel.isGidx32`), whose key (`Kernel.indexKey`) a guard of `gs` bounds
(`Kernel.guardBound`, the first guard of `gs` it reads): by a word parameter `q` of width `w`
(`x < q` signed or unsigned, `Kernel.guardCount`), the buffer of that parameter with extent `q`'s
value times the size and the scalar `q` of width `w` below `Kernel.countBound w tw`; or by a literal
`c` (`x < c` signed or unsigned at every width `w` of the literal, `Kernel.guardConst`) with `0 ≤ c`
and `c < Kernel.countBound w tw`, the buffer with extent `c` times the size, which must be below the
sign bit of the space's pointers (`2 ^ 63`, the bound `Kernel.Foot.Pre`'s field `nowrap` asks of
every extent, `Kernel.Extent.fits`: at or above it the guard bounds no index), and no scalar; for
`tw` the width of the index's truncation (`none` when it has none), at alignment `a` in space `sp`,
loaded with `!invariant.load` when `inv`: below that bound the guard's count compared signed or
unsigned is its unsigned value, and the truncation and its sign extension give each index below the
count back (`Kernel.intCast_sext_trunc`, `Kernel.countBound_lt`); its partner is the guards'
(`Kernel.xorQ`: `q` under a guard `i < i ^ q`, none without one). A load or store whose index no
guard bounds so (`Kernel.guardCnt` gives `none`) is at a thread's partner cell when
`Kernel.xorCnt` reads the index as the global index xor a word parameter `q` under a guard
`i < i ^ q` and bounds it by a word parameter's count, the index a defined word of 64 bits read
with `q` its one parameter (`Kernel.wordW` at the scalar `q`): the buffer, written for a store
and read for a load, its partner `q` (`Kernel.FootBuf`'s field `xor`), with extent the count
times the size and the count's scalar; otherwise a load is at a bounded index: when the index is
a defined word of 64 bits read with no parameter (`Kernel.wordW` at no scalar) that
`Kernel.idxUb` bounds by `B` along `gs`, the buffer is read with extent `Kernel.idxCnt B` times
the size (`B`'s term plus 1, under `B`'s obligations), no partner and no scalar; a buffer read at
two such indices takes their extent only when the two are equal (`Kernel.addBuf`). `none`
otherwise (a store at a bounded index among them). -/
def Kernel.accOf (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary)
    (gs : List (List Summary × SVal × Bool)) (st inv : Bool) (t : Ty) (sp : Nat) (al : Option Nat)
    (p : SVal) : Option (Kernel.FootBuf × Option Kernel.FootScalar) := do
  let a ← al
  guard ((sp = 0 ∨ sp = 1) ∧ (P.layout.ptr sp).1 = 64)
  let (ctx₁, nd) ← Kernel.nodeOf fuel ctx p
  let .gep glbl gpc base idx := nd | none
  let some ⟨_, .gep _ src (.mk (.ptr gsp) _) [_], _⟩ := fn.stmtAt glbl gpc | none
  guard (gsp = sp)
  let size := P.layout.stored t
  guard (0 < size)
  guard (Kernel.dataTy t)
  guard (P.layout.size src = size)
  guard (size % a = 0)
  let i ← Kernel.bufParam P.layout fn fuel ctx₁ base
  match Kernel.guardCnt P fn fuel gs sp size ctx₁ idx with
  | some (cnt, s) =>
    some (⟨i, .mul cnt (.const size), a, !st, st, sp, inv, Kernel.xorQ P fn fuel gs⟩, s)
  | none =>
    match Kernel.xorCnt P fn fuel gs sp size ctx₁ idx with
    | some (q, cnt, some s) => do
      guard (Kernel.wordW P fn fuel [q] 64 ctx₁ idx = some 64)
      some (⟨i, .mul cnt (.const size), a, !st, st, sp, inv, some q⟩, some s)
    | _ => do
      guard (st = false)
      guard (Kernel.wordW P fn fuel [] 64 ctx₁ idx = some 64)
      let B ← Kernel.idxUb P fn fuel gs 64 ctx₁ idx
      some (⟨i, .mul (Kernel.idxCnt B) (.const size), a, true, false, sp, inv, none⟩, none)

/-- **An effect's access**, for effect `e` of the block heading `ctx` with the conditions `gs`
taken before it: `some none` for a non-volatile `load` through a buffer parameter's copy inside
its type's layout, aligned there, through a generic pointer and with no `!noundef`
(`Kernel.copyLoad`; the start's copy, no buffer of the footprint), `some (some a)` for a `load`
or `store` that `Kernel.accOf` reads, at the space of its pointer, and `none` for every other
effect (an `alloca`, a lifetime marker, another access, a load of a copy at another type than
its own, misaligned in it, of another space or with `!noundef`). A buffer's load is marked with
`!invariant.load` when its metadata has the attachment. -/
def Kernel.effAcc (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary)
    (gs : List (List Summary × SVal × Bool)) :
    SEff → Option (Option (Kernel.FootBuf × Option Kernel.FootScalar))
  | .load lbl pc p => match Kernel.resolve fuel ctx p with
    | some (.inl r) => match (Kernel.paramOf fn r).bind (fn.params[·]?), fn.stmtAt lbl pc with
      | some q, some ⟨_, .load false t (.mk (.ptr sp) _) al, md⟩ =>
        if Kernel.copyLoad P.layout q t sp al md then some none else none
      | _, _ => none
    | _ => match fn.stmtAt lbl pc with
      | some ⟨_, .load false t (.mk (.ptr sp) _) al, md⟩ =>
        (Kernel.accOf P fn fuel ctx gs false (md.any (·.1 == "invariant.load")) t sp al
          p).map some
      | _ => none
  | .store lbl pc _ p => match fn.stmtAt lbl pc with
    | some ⟨_, .store false ⟨t, _⟩ (.mk (.ptr sp) _) al, _⟩ =>
      (Kernel.accOf P fn fuel ctx gs true false t sp al p).map some
    | _ => none
  | _ => none

/-- **An access at a buffer's base**, for program `P`, kernel `fn`, fuel, the block heading `ctx`,
a store (`st`) or a load (with `!invariant.load` when `inv`) of type `t` in space `sp` at
alignment `al` through the pointer `p`: when `p` is a buffer's base itself (`Kernel.bufParam`,
no `getelementptr`), the space 0 or 1 with 64-bit pointers, `t` a data type of positive stored
size that the alignment divides, the buffer read for a load or written for a store with extent
one element (the count `.const 1` times the size), no partner. Every thread reads it at the same
address, the element 0: `Kernel.footOf`'s launch test then asks for one thread when the buffer
is written (`Kernel.pathBase`, `Kernel.footOf_one_written`). -/
def Kernel.baseAcc (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (st inv : Bool)
    (t : Ty) (sp : Nat) (al : Option Nat) (p : SVal) : Option Kernel.FootBuf := do
  let a ← al
  guard ((sp = 0 ∨ sp = 1) ∧ (P.layout.ptr sp).1 = 64)
  let size := P.layout.stored t
  guard (0 < size)
  guard (Kernel.dataTy t)
  guard (size % a = 0)
  let i ← Kernel.bufParam P.layout fn fuel ctx p
  some ⟨i, .mul (.const 1) (.const size), a, !st, st, sp, inv, none⟩

/-- **An effect's access at a buffer's base**, for program `P`, kernel `fn`, fuel and the block
heading `ctx`: for a non-volatile `load` or `store` at its statement, `Kernel.baseAcc` at the
statement's type, space, alignment and pointer (a load's `!invariant.load` flag from its
metadata); `none` for every other effect. -/
def Kernel.baseEff (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) :
    SEff → Option Kernel.FootBuf
  | .load lbl pc p => match fn.stmtAt lbl pc with
    | some ⟨_, .load false t (.mk (.ptr sp) _) al, md⟩ =>
      Kernel.baseAcc P fn fuel ctx false (md.any (·.1 == "invariant.load")) t sp al p
    | _ => none
  | .store lbl pc _ p => match fn.stmtAt lbl pc with
    | some ⟨_, .store false ⟨t, _⟩ (.mk (.ptr sp) _) al, _⟩ =>
      Kernel.baseAcc P fn fuel ctx true false t sp al p
    | _ => none
  | _ => none

/-- **An effect's access, at an index or at a buffer's base**, for program `P`, kernel `fn`,
fuel, the block heading `ctx` and the conditions `gs` taken before it: `Kernel.effAcc`'s, and
for an effect it reads as none, the access at the base (`Kernel.baseEff`) with no scalar. The
access `Kernel.pathAccs` reads of each effect. -/
def Kernel.effAt (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary)
    (gs : List (List Summary × SVal × Bool)) (x : SEff) :
    Option (Option (Kernel.FootBuf × Option Kernel.FootScalar)) :=
  match Kernel.effAcc P fn fuel ctx gs x with
  | some o => some o
  | none => (Kernel.baseEff P fn fuel ctx x).map fun e => some (e, none)

/-- **Whether an effect is at a buffer's base**, for layout `l`, kernel `fn`, fuel and the block
heading `ctx`: a `load` or `store` whose pointer `Kernel.bufParam` reads as a buffer's base. -/
def Kernel.effBase (l : Layout) (fn : Func) (fuel : Nat) (ctx : List Summary) : SEff → Bool
  | .load _ _ p | .store _ _ _ p => (Kernel.bufParam l fn fuel ctx p).isSome
  | _ => false

/-- **Whether a path has an effect at a buffer's base**, for layout `l`, kernel `fn`, fuel and
the summaries `pre` before the path (the latest first): some effect of some block is, in the
context of the block and those before it (`Kernel.effBase`). -/
def Kernel.pathBase (l : Layout) (fn : Func) (fuel : Nat) :
    List Summary → List (Nat × List Cond × Summary) → Bool
  | _, [] => false
  | pre, (_, _, S) :: rest =>
    S.effs.any (Kernel.effBase l fn fuel (S :: pre)) || Kernel.pathBase l fn fuel (S :: pre) rest

/-- The condition a block's exit takes along a path, with the value it takes it at, when the next
block of the path is `next`: `(c, true)` for a branch `.cond c d e` or `.phi c d e` with
`next = d ≠ e` (the true destination), `(c, false)` with `next = e ≠ d` (the false one); none
otherwise. -/
def Kernel.taken (x : Exit) (next : Option Nat) : Option (SVal × Bool) :=
  match x, next with
  | .cond c d e, some n | .phi c d e, some n =>
    if n = d ∧ d ≠ e then some (c, true) else if n = e ∧ d ≠ e then some (c, false) else none
  | _, _ => none

/-- **The accesses of a path**, for the summaries `pre` of the blocks before (the latest first)
and the conditions `gs` they take (each with the value it is taken at): each block's effects'
accesses (`Kernel.effAt`), in order; `none` if an effect is none that `Kernel.effAt` reads, or
a block before the last exits with `phi`s (`Exit.phi`: the registers its successor's `phi`s set
are not followed by `Kernel.chaseReg`, whose reading of a path, `Kernel.chaseReg_lastWith`, asks
for none; `Kernel.pathAccs_phi`). -/
def Kernel.pathAccs (P : Program) (fn : Func) (fuel : Nat) :
    List Summary → List (List Summary × SVal × Bool) → List (Nat × List Cond × Summary) →
      Option (List (Kernel.FootBuf × Option Kernel.FootScalar))
  | _, _, [] => some []
  | pre, gs, (_, _, S) :: rest =>
    if rest ≠ [] ∧ (S.exit matches .phi ..) then none else do
    let here ← S.effs.mapM (Kernel.effAt P fn fuel (S :: pre) gs)
    let gs' :=
      gs ++ ((Kernel.taken S.exit (rest.head?.map (·.1))).map fun c => (S :: pre, c)).toList
    let more ← Kernel.pathAccs P fn fuel (S :: pre) gs' rest
    some (here.filterMap id ++ more)

/-- **The conditions taken before a block of a path**, for the summaries `pre` before the path
(the latest first), the conditions `gs` taken before it, the blocks `ps₀` of the path before the
block and the block's label `l`: `gs` and, for each block of `ps₀`, the condition its exit takes
to the next block, `l` after the last (`Kernel.taken`), in the context of that block and those
before it; the guards `Kernel.pathAccs` reads the block's effects under (`Kernel.pathAccs_guard`,
`Kernel.guardsTo_mem`). -/
def Kernel.guardsTo (pre : List Summary) (gs : List (List Summary × SVal × Bool)) (l : Nat) :
    List (Nat × List Cond × Summary) → List (List Summary × SVal × Bool)
  | [] => gs
  | (_, _, S) :: rest => Kernel.guardsTo (S :: pre)
      (gs ++ ((Kernel.taken S.exit (some ((rest.head?.map (·.1)).getD l))).map
        fun c => (S :: pre, c)).toList) l rest

/-- **A path whose accesses are read exits without `phi`s before its last block**: for every
program, kernel, fuel, summaries before, conditions and path whose accesses `Kernel.pathAccs`
reads, no block of the path but the last exits with `phi`s (`Exit.phi`): the premise of
`Kernel.chaseReg_lastWith` and `Kernel.resolve_lastWith` on the blocks before the last. -/
theorem Kernel.pathAccs_phi {P : Program} {fn : Func} {fuel : Nat} :
    ∀ {pre : List Summary} {gs : List (List Summary × SVal × Bool)}
      {ps : List (Nat × List Cond × Summary)}
        {accs : List (Kernel.FootBuf × Option Kernel.FootScalar)},
      Kernel.pathAccs P fn fuel pre gs ps = some accs →
      ∀ b ∈ ps.dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e
  | _, _, [], _, _ => fun b hb => by simp at hb
  | pre, gs, (l, ds, S) :: rest, accs, h => by
    intro b hb x d e hx
    cases rest with
    | nil => simp at hb
    | cons q rest' =>
      rw [List.dropLast_cons_cons] at hb
      rw [Kernel.pathAccs] at h
      by_cases hc : (q :: rest' ≠ [] ∧ (S.exit matches .phi ..) = true)
      · simp [hc] at h
      · rcases List.mem_cons.1 hb with rfl | hb
        · exact hc ⟨List.cons_ne_nil _ _, by simp only at hx; rw [hx]⟩
        · simp only [hc, ↓reduceIte] at h
          obtain ⟨_, -, h⟩ := Option.bind_eq_some_iff.1 h
          obtain ⟨_, hm, -⟩ := Option.bind_eq_some_iff.1 h
          exact Kernel.pathAccs_phi hm b hb x d e hx

/-- **Whether an operand is a defined word**, for the summaries `sc` of the footprint's scalars'
parameters, at depth `d`, of the block heading `ctx`: an integer constant, or (at a positive depth)
the one-dimensional global index, in 64 or in 32 bits (`Kernel.isGidxAny`), a register no block of
the path sets that is a parameter of `sc` (a footprint scalar, a word of its width by
`Kernel.Foot.Pre`'s field `scalars`), an integer cast of a defined word at the depth below, the
`xor` or `and`, or the `mul` with no `nuw` or `nsw` flag, of two defined words at the depth below
(on words of one width a word, never `poison`), an `icmp` of two defined words at the depth below
(on words of one width an `i1` word), or a held integer load (`Kernel.loadW`). On a valuation whose
such parameters' registers hold words and whose held integer loads are words (`Kernel.IntLoads`),
each has a word as its value when it has one (`Kernel.defd_eval`): an operand that may be `poison`
or `undef` (a parameter that is no scalar, a load no block effect holds, an operation with flags, a
shift) is not one. -/
def Kernel.defd (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    Nat → List Summary → SVal → Bool
  | 0, _, v => (v matches .int _ _)
  | d + 1, ctx, v => (v matches .int _ _) || Kernel.isGidxAny P fn fuel ctx v ||
    (match Kernel.resolve fuel ctx v with
      | some (.inl r) => ((Kernel.paramOf fn r).map sc.contains).getD false
      | _ => false) ||
    (match Kernel.nodeOf fuel ctx v with
      | some (ctx₁, .cast _ _ a) => Kernel.defd P fn fuel sc d ctx₁ a
      | some (ctx₁, .bin op fl _ a b) =>
        ((op matches .xor | .and) || (op matches .mul) && !fl.nuw && !fl.nsw) &&
        Kernel.defd P fn fuel sc d ctx₁ a && Kernel.defd P fn fuel sc d ctx₁ b
      | some (ctx₁, .icmp _ _ a b) =>
        Kernel.defd P fn fuel sc d ctx₁ a && Kernel.defd P fn fuel sc d ctx₁ b
      | _ => (Kernel.loadW fn fuel ctx v).isSome)

/-- **Whether an `i1` operand is a defined comparison or constant**, for the parameters `sc` of
the footprint's scalars, of the block heading `ctx`: the constant `i1`, an integer `icmp` at
width `w` of two defined words of width `w` (`Kernel.wordWith`, at depth 8, held integer loads
read; `icmpV` faults on operands of other widths than each other), or the `xor i1` of two defined
words (`Kernel.defd`, at depth 8, which reads comparisons, their `xor`s and held integer loads)
that `Kernel.wordWith` reads at width 1 (as
bitonic_global_step's `%39 = xor i1 %38, true` of `%38 = xor i1 %37, %23`; `intBin` faults on
operands of another width than the node's), whose value when it has one is an `i1` word
(`Kernel.condAtom_eval`; that it has one, under the footprint's premises, is
`Kernel.condAtom_val`). The parts of a condition `Kernel.condDef` reads. -/
def Kernel.condAtom (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ctx : List Summary)
    (c : SVal) : Bool :=
  (match c with
    | .int w _ => w == 1
    | _ => false) ||
  match Kernel.nodeOf fuel ctx c with
  | some (ctx₁, .icmp _ w a b) =>
    Kernel.defd P fn fuel sc 8 ctx₁ a && Kernel.defd P fn fuel sc 8 ctx₁ b &&
      Kernel.wordWith P fn fuel sc true 8 ctx₁ a == some w &&
      Kernel.wordWith P fn fuel sc true 8 ctx₁ b == some w
  | some (ctx₁, .bin op _ w a b) => (op matches .xor) && w == 1 &&
    Kernel.defd P fn fuel sc 8 ctx₁ a && Kernel.defd P fn fuel sc 8 ctx₁ b &&
      Kernel.wordWith P fn fuel sc true 8 ctx c == some 1
  | _ => false

/-- **Whether a branch's condition is defined**, for the parameters `sc` of the footprint's
scalars, of the block heading `ctx`: one `Kernel.condAtom` reads (the constant `i1`, an
unconditional branch written as a condition, an `icmp` of two defined words of its width, or the
`xor i1` of two defined words of width 1), or
a `select` whose condition and two arms it reads (`select c, a, false` is the conjunction of `c`
and `a`), whose value when it has one is an `i1` word (`Kernel.condDef_eval`; that it has one,
under the footprint's premises, is `Kernel.condDef_val`): a branch on it is neither on `poison`
nor on `undef` (undefined behavior, LangRef's `br`) nor on a value that is not an `i1`. -/
def Kernel.condDef (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ctx : List Summary)
    (c : SVal) : Bool :=
  Kernel.condAtom P fn fuel sc ctx c ||
  match Kernel.nodeOf fuel ctx c with
  | some (ctx₁, .select _ x a b) =>
    Kernel.condAtom P fn fuel sc ctx₁ x && Kernel.condAtom P fn fuel sc ctx₁ a &&
      Kernel.condAtom P fn fuel sc ctx₁ b
  | _ => false

/-- **Whether every branch of a path is on a condition `Kernel.condDef` accepts**, for the
parameters `sc` of the footprint's scalars and the summaries `pre` of the blocks before (the latest
first): the condition of each block's two-way exit (`Exit.cond`, `Exit.phi`) is defined in the block
(`Kernel.condDef`). -/
def Kernel.pathConds (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    List Summary → List (Nat × List Cond × Summary) → Bool
  | _, [] => true
  | pre, (_, _, S) :: rest =>
    (match S.exit with
      | .cond c _ _ | .phi c _ _ => Kernel.condDef P fn fuel sc (S :: pre) c
      | _ => true) && Kernel.pathConds P fn fuel sc (S :: pre) rest

/-- The operands an effect's application reads (`SEff.apply`): a `load`'s pointer, a `store`'s
value and pointer, an `alloca`'s count (`SEff.count`; none without one) and a lifetime marker's
pointer. -/
def SEff.opnds : SEff → List SVal
  | .load _ _ p | .live _ _ p _ => [p]
  | .store _ _ v p => [v, p]
  | .alloca _ _ _ cnt => cnt.toList

/-- **Every operand a node's evaluation reads** (`SNode.eval`, `SNode.evalMore`), for every node
kind: both of a binary operation, an `icmp`, a `getelementptr` with one index, a float operation,
an integer maximum or minimum, an `insertvalue` and an `extractelement`; the one of a cast, an
`extractvalue`, a `load`, a cast at a statement and an `SNode.arg`; the condition and both
values of a `select`; the vector, element and lane of an `insertelement`; an `fbinP`'s two
operands and the components of its `fmul contract` operand terms (`SVal.prodsWith`); the base
and every index of a `getelementptr` with other than one index; the operands of a node after a
`store` or an `alloca` with every operand of the effects it carries (`SEff.opnds`, read by
`SEff.run`); a `callAt`'s operand arguments; none for a special register's call, a float
constant, a global, a constant of a type and an `alloca`'s pointer. Two node value tables on
which these operands evaluate alike give the node one value (`SNode.eval_congr`). -/
def SNode.opnds : SNode → List SVal
  | .bin _ _ _ a b | .icmp _ _ a b | .gep _ _ a b | .fbin _ _ _ _ a b | .minmax _ _ a b
  | .insert _ a b | .eltAt _ _ a b => [a, b]
  | .cast _ _ a | .extract _ a | .load _ _ a | .castAt _ _ _ a | .arg a => [a]
  | .select _ c a b => [c, a, b]
  | .insEltAt _ _ a e i => [a, e, i]
  | .fbinP _ _ _ _ a b pa pb =>
    [a, b] ++ (pa.toList.flatMap fun q => [q.1, q.2]) ++ pb.toList.flatMap fun q => [q.1, q.2]
  | .call .. | .flit .. | .globalAt .. | .constAt .. | .fresh .. => []
  | .loadAfter _ _ p es => p :: es.flatMap SEff.opnds
  | .gepN _ _ a is => a :: is
  | .icmpAfter _ _ a b es | .gepAfter _ _ a b es => a :: b :: es.flatMap SEff.opnds
  | .castAfter _ _ _ a es => a :: es.flatMap SEff.opnds
  | .gepNAfter _ _ a is es => a :: is ++ es.flatMap SEff.opnds
  | .callAt _ _ xs => xs.filterMap id

/-- **The operands `Kernel.total`'s induction reads**: both of a binary operation, an `icmp` and
a float operation (`fbin`, `fbinP`, without the `fmul contract` operand terms), the base and the
index of a `getelementptr`, the one of a cast, an `extractvalue` and a `load`; none for every
other node. They are among the node's operands (`Kernel.totalOps_sublist`, a sublist of
`SNode.opnds`). -/
def Kernel.totalOps : SNode → List SVal
  | .bin _ _ _ a b | .icmp _ _ a b | .fbin _ _ _ _ a b | .fbinP _ _ _ _ a b _ _ => [a, b]
  | .gep _ _ base idx => [base, idx]
  | .cast _ _ a | .extract _ a | .load _ _ a => [a]
  | _ => []

/-- **The operands `Kernel.total`'s induction reads are among those the node's evaluation
reads**: for every node `nd`, `Kernel.totalOps nd` is a sublist of `SNode.opnds nd`. -/
theorem Kernel.totalOps_sublist (nd : SNode) : (Kernel.totalOps nd).Sublist nd.opnds := by
  cases nd <;> simp [Kernel.totalOps, SNode.opnds]

/-- **Whether a block's nodes read only nodes before them**: every node operand `.node k` of
node `j` of the table that its evaluation reads (`SNode.opnds`: a `select`'s three, an `fbinP`'s
`fmul contract` operand terms, the operands of the effects a node carries, every kind's) has
`k < j`. A node is evaluated on the values of the nodes before it (`vals`), where a node operand
at or after it has no value. -/
def Kernel.ordered (S : Summary) : Bool :=
  (List.range S.nodes.length).all fun j =>
    ((S.nodes[j]?.map SNode.opnds).getD []).all fun
      | .node k => decide (k < j)
      | _ => true

/-- **Whether an operand is a float of type `ft`**, at depth `d`, of the block heading `ctx`: a
`load` of `ft` (the type of its statement in `fn`) that its block's effects hold, a float constant
of `ft` that `floatLit` gives, or (at a positive depth) a float operation at `ft` other than
`frem` with no flag but `contract` on two floats of `ft` at the depth below. A load at a data type
from data bytes is a defined float (`Kernel.dataTy_load`); `floatBin` faults on a flag `nsz`,
`reassoc`, `arcp` or `afn`, on `frem` and on `undef`, and gives `poison` only under `nnan` or
`ninf` or on `poison`. -/
def Kernel.floatV (fn : Func) (fuel : Nat) : Nat → List Summary → FloatTy → SVal → Bool
  | d, ctx, ft, v => match Kernel.nodeOf fuel ctx v with
    | some (c, .load lbl pc p) =>
      (c.head?.any fun S => S.effs.contains (.load lbl pc p)) &&
        (match fn.stmtAt lbl pc with
          | some ⟨_, .load _ (.fp ft') _ _, _⟩ => decide (ft' = ft)
          | _ => false)
    | some (_, .flit ft' lit) => decide (ft' = ft) && (floatLit ft lit matches .ok _)
    | some (c, .fbin op fm ft' _ a b) | some (c, .fbinP op fm ft' _ a b _ _) => match d with
      | 0 => false
      | d + 1 => decide (ft' = ft) && op != .frem &&
        !(fm.nnan || fm.ninf || fm.nsz || fm.arcp || fm.reassoc || fm.afn) &&
        Kernel.floatV fn fuel d c ft a && Kernel.floatV fn fuel d c ft b
    | _ => false

/-- **Whether `zeroinitializer` of a type is a value `Layout.zero` gives**, read without
recursion: an integer, float or pointer type, or a vector or an array of one
(`Kernel.zeroTy_zero`); `false` for every other type. -/
def Kernel.zeroTy : Ty → Bool
  | .int _ | .fp _ | .ptr _ => true
  | .vec _ t | .arr _ t => match t with
    | .int _ | .fp _ | .ptr _ => true
    | _ => false
  | _ => false

/-- **`zeroinitializer` of a type `Kernel.zeroTy` accepts has a value**, for every layout `l`:
`Layout.zero` gives one. -/
theorem Kernel.zeroTy_zero (l : Layout) {t : Ty} (h : Kernel.zeroTy t = true) :
    (l.zero t).isSome = true := by
  match t, h with
  | .int _, _ | .fp _, _ | .ptr _, _ => simp [Layout.zero]
  | .vec _ (.int _), _ | .vec _ (.fp _), _ | .vec _ (.ptr _), _ => simp [Layout.zero]
  | .arr _ (.int _), _ | .arr _ (.fp _), _ | .arr _ (.ptr _), _ => simp [Layout.zero]

/-- **Whether a node is a constant its operand's type gives**: the node `SNode.constAt lbl pc i`
of operand `i` of statement `pc` of block `lbl` of `fn`, when that operand is `zeroinitializer`
of a type `Kernel.zeroTy` accepts (a value `Layout.zero` gives), `undef` or `poison`. -/
def Kernel.constAt (fn : Func) (lbl pc i : Nat) : Bool :=
  match fn.stmtAt lbl pc with
  | some st => match st.inst.operands[i]? with
    | some (.mk t .zero) => Kernel.zeroTy t
    | some (.mk _ .undef) | some (.mk _ .poison) => true
    | _ => false
  | none => false

/-- **Whether a node is a zero of a type that encodes at it**, for program `P`, kernel `fn` and
type `t`: operand `i` of statement `pc` of block `lbl` of `fn` is `zeroinitializer` of `t` itself,
of a type `Kernel.zeroTy` accepts that `P`'s layout stores (`Layout.encodes`; not `<8 x i1>`,
its elements narrower than a byte), so its zero encodes at `t` (`Kernel.zeroAt_encode`);
`false` for every other operand, `undef` and `poison` among them, and for a zero of another type
than `t`. -/
def Kernel.zeroAt (P : Program) (fn : Func) (t : Ty) (lbl pc i : Nat) : Bool :=
  match fn.stmtAt lbl pc with
  | some st => match st.inst.operands[i]? with
    | some (.mk t' .zero) => decide (t' = t) && Kernel.zeroTy t && P.layout.encodes t
    | _ => false
  | none => false

/-- **Whether a node evaluates without a fault**, for the parameters `sc` of the footprint's
scalars, of the operand `x` of the block heading `ctx` that `Kernel.nodeOf` reads as a node, by
its kind: an integer operation at width `w` on two defined words of width `w`
(`Kernel.wordW`, at depth 8) that `Kernel.binOk` accepts (no division by a word that may be 0);
an `icmp` at width `w` of two defined words of width `w`; a `trunc`, `zext` or `sext` of a
defined word; the call of a special register `tid.x`, `ntid.x` or `ctaid.x` (`Kernel.isSreg`);
a `getelementptr` node `j` of its block that an effect of that block (a `load` or a `store`)
has as its pointer, compared in that block's terms (`Kernel.resolve` gives `.node j`; the effect's
pointer is then an access `Kernel.accOf` reads, at a `getelementptr` statement of `fn`), a
`load` that is one of its block's effects (`Kernel.pathAccs` reads every effect of a path and
bounds each access's offset), of a struct only through a copy in the path's first block
(`Kernel.copyAt`; `Kernel.Foot.ElemAt.load_ro` gives a buffer's element, `Kernel.copyLoad_start`
a copy's); an `extractvalue` at index 0 of such a copy's `load` of a struct with a first field;
a float operation that `Kernel.floatV` reads, at depth
8; a float constant that `floatLit` gives; a constant of its operand's type (`Kernel.constAt`);
or a `select` whose condition `Kernel.condAtom` reads (an `i1` word, so `selectV` picks an arm:
no fault on `undef`, no `poison`) and each of whose arms is a defined word (`Kernel.wordW`, at
depth 8) or one `Kernel.condAtom` reads. Every other node, and an operand that is no node, is
refused. -/
def Kernel.total (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ctx : List Summary)
    (x : SVal) : Bool :=
  match Kernel.nodeOf fuel ctx x with
  | some (c, .bin op _ w a b) => Kernel.wordW P fn fuel sc 8 c a == some w &&
    Kernel.wordW P fn fuel sc 8 c b == some w && Kernel.binOk op w b
  | some (c, .icmp _ w a b) =>
    Kernel.wordW P fn fuel sc 8 c a == some w && Kernel.wordW P fn fuel sc 8 c b == some w
  | some (c, .cast op _ a) =>
    (op == .trunc || op == .zext || op == .sext) && (Kernel.wordW P fn fuel sc 8 c a).isSome
  | some (_, .call _ _) => Kernel.isSreg P fn fuel ctx x .tid ||
    Kernel.isSreg P fn fuel ctx x .ntid || Kernel.isSreg P fn fuel ctx x .ctaid
  | some (_, .gep _ _ _ _) => match Kernel.resolve fuel ctx x with
    | some (.inr (S :: _, v)) => S.effs.any fun
      | .load _ _ p | .store _ _ _ p => p == v
      | _ => false
    | _ => false
  | some (c, .load lbl pc p) => (c.head?.any fun S => S.effs.contains (.load lbl pc p)) &&
    (Kernel.copyAt P fn fuel c lbl pc p ||
      !(fn.stmtAt lbl pc matches some ⟨_, .load _ (.struct _) _ _, _⟩))
  | some (c, .extract [0] a) => match Kernel.nodeOf fuel c a with
    | some (c', .load lbl pc p) => (c'.head?.any fun S => S.effs.contains (.load lbl pc p)) &&
      Kernel.copyAt P fn fuel c' lbl pc p &&
      (match fn.stmtAt lbl pc with
        | some ⟨_, .load _ (.struct (_ :: _)) _ _, _⟩ => true
        | _ => false)
    | _ => false
  | some (_, .fbin _ _ ft _ _ _) | some (_, .fbinP _ _ ft _ _ _ _ _) =>
    Kernel.floatV fn fuel 8 ctx ft x
  | some (_, .flit ft lit) => (floatLit ft lit matches .ok _)
  | some (_, .constAt lbl pc i) => Kernel.constAt fn lbl pc i
  | some (c, .select _ cnd a b) => Kernel.condAtom P fn fuel sc c cnd &&
    ((Kernel.wordW P fn fuel sc 8 c a).isSome || Kernel.condAtom P fn fuel sc c a) &&
    ((Kernel.wordW P fn fuel sc 8 c b).isSome || Kernel.condAtom P fn fuel sc c b)
  | _ => false

/-- **Whether statement `pc` of block `lbl` is a one-index `getelementptr` in space 0 or 1**, for
every kernel `fn`: a `getelementptr` with one index whose base operand is a pointer of the
generic space 0 or the global space 1, of any flags and source type. -/
def Kernel.gepSpace (fn : Func) (lbl pc : Nat) : Bool :=
  match fn.stmtAt lbl pc with
  | some ⟨_, .gep _ _ (.mk (.ptr a) _) [_], _⟩ => a == 0 || a == 1
  | _ => false

/-- **Whether a node is a `getelementptr` on a buffer's base**, for the parameters `sc` of the
footprint's scalars and `bs` of its buffers, of the operand `x` of the block heading `ctx` that
`Kernel.nodeOf` reads as a node: a one-index `getelementptr` in space 0 or 1
(`Kernel.gepSpace`) whose base `Kernel.bufParam` reads as a parameter of `bs` and whose index is
a defined word (`Kernel.wordW`, at depth 8), in any block of the path, whether an effect has it
as its pointer or not. A global buffer is a block of space 1, at which such a `getelementptr`
has an address and so a value (a pointer, or poison when an `inbounds` or no-wrap check fails),
not a fault, at every index (`gep_buffer_ok`). Every other operand is accepted when it is the
base itself, one `Kernel.bufParam` reads as a parameter of `bs` (the pointer to the buffer's
block, an `addrspacecast` of it among them: no block is number 0), and refused otherwise. -/
def Kernel.gepOk (P : Program) (fn : Func) (fuel : Nat) (sc bs : List Nat) (ctx : List Summary)
    (x : SVal) : Bool :=
  match Kernel.nodeOf fuel ctx x with
  | some (c, .gep lbl pc base idx) => Kernel.gepSpace fn lbl pc &&
    (Kernel.bufParam P.layout fn fuel c base).any bs.contains &&
    (Kernel.wordW P fn fuel sc 8 c idx).isSome
  | _ => (Kernel.bufParam P.layout fn fuel ctx x).any bs.contains

/-- **Whether an obligation of a block is one the footprint reads as holding**, for the
parameters `sc` of the footprint's scalars and `bs` of its buffers, of the block heading `ctx`
with effects `effs`: an operand's evaluation to some value (`Cond.ok x`, which `undef` and
`poison` meet) when `x` is an integer constant, `null`, a word `Kernel.wordWith` reads with held
integer loads (at depth 64, the depth `Kernel.accOf` reads a load's index at), a node that
evaluates without a fault (`Kernel.total`) or a `getelementptr` on a buffer's base at a word
(`Kernel.gepOk`); a branch's condition (`Cond.bool x`, a word) that `Kernel.condDef` reads as an
`i1` word; and the run of the block's effects succeeding (`Cond.mem es`, `es` the block's effects,
whose accesses `Kernel.pathAccs` reads). -/
def Kernel.oblOk (P : Program) (fn : Func) (fuel : Nat) (sc bs : List Nat) (ctx : List Summary)
    (effs : List SEff) : Cond → Bool
  | .ok x => (x matches .int _ _) || (x matches .null) ||
    (Kernel.wordWith P fn fuel sc true 64 ctx x).isSome || Kernel.total P fn fuel sc ctx x ||
    Kernel.gepOk P fn fuel sc bs ctx x
  | .bool x => Kernel.condDef P fn fuel sc ctx x
  | .mem es => es == effs

/-- **Whether every obligation of a path is one the footprint reads as holding**, for the
parameters `sc` of the footprint's scalars and `bs` of its buffers and the summaries `pre` of the
blocks before (the latest first): each block's nodes read only nodes before them
(`Kernel.ordered`), each obligation the block's summary records (`Summary.obls`, the block
checker's when the summary is its own; checked whatever the path's conditions are) and each of
the conditions `ds` of its entry in the path (which `PathGuard` reads) passes `Kernel.oblOk` in
the block. It reads only the obligations the summaries and the path list: a node no listed
obligation names is not checked for a fault (`footOf_hand_udiv`). -/
def Kernel.pathObls (P : Program) (fn : Func) (fuel : Nat) (sc bs : List Nat) :
    List Summary → List (Nat × List Cond × Summary) → Bool
  | _, [] => true
  | pre, (_, ds, S) :: rest => Kernel.ordered S &&
    S.obls.all (Kernel.oblOk P fn fuel sc bs (S :: pre) S.effs) &&
    ds.all (Kernel.oblOk P fn fuel sc bs (S :: pre) S.effs) &&
    Kernel.pathObls P fn fuel sc bs (S :: pre) rest

/-- **Whether a stored value of type `t` is defined at `t`**, for the parameters `sc` of the
footprint's scalars, of the operand `x` of the block heading `ctx`: a defined word of `t`'s width
for an integer type (`Kernel.wordWith`, at depth 8, held integer loads read), a float of `t` for
a float type (`Kernel.floatV`, at depth 8), or a `zeroinitializer` constant of `t` itself whose
zero encodes at `t` (`Kernel.zeroAt`); neither `poison` nor `undef`, nor a value that may be either,
nor a constant of another type. -/
def Kernel.defV (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ctx : List Summary)
    (t : Ty) (x : SVal) : Bool :=
  (match t with
    | .int w => Kernel.wordWith P fn fuel sc true 8 ctx x == some w
    | .fp ft => Kernel.floatV fn fuel 8 ctx ft x
    | _ => false) ||
  match Kernel.nodeOf fuel ctx x with
  | some (_, .constAt lbl pc i) => Kernel.zeroAt P fn t lbl pc i
  | _ => false

/-- **Whether every store of a path stores a defined value**, for the parameters `sc` of the
footprint's scalars and the summaries `pre` of the blocks before (the latest first): each
`store` effect of each block, of the value `x` at the type `t` of its statement, has `x` defined
in the block (`Kernel.defV`), so the bytes it writes are bytes of data. -/
def Kernel.pathStores (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    List Summary → List (Nat × List Cond × Summary) → Bool
  | _, [] => true
  | pre, (_, _, S) :: rest => S.effs.all (fun
      | .store lbl pc x _ => match fn.stmtAt lbl pc with
        | some ⟨_, .store _ ⟨t, _⟩ _ _, _⟩ => Kernel.defV P fn fuel sc (S :: pre) t x
        | _ => false
      | _ => true) &&
    Kernel.pathStores P fn fuel sc (S :: pre) rest

/-- **A buffer added to a footprint's buffers**: a buffer of a new parameter goes last; one of a
parameter already there must have its extent, alignment, space and partner, and the reads,
writes and `!invariant.load` marks are joined; `none` if they differ. -/
def Kernel.addBuf (b : Kernel.FootBuf) : List Kernel.FootBuf → Option (List Kernel.FootBuf)
  | [] => some [b]
  | e :: es =>
    if e.param = b.param then
      if e.extent = b.extent ∧ e.align = b.align ∧ e.space = b.space ∧ e.xor = b.xor then
        some (⟨e.param, e.extent, e.align, e.reads || b.reads, e.writes || b.writes, e.space,
          e.inv || b.inv, e.xor⟩ :: es)
      else none
    else (Kernel.addBuf b es).map (e :: ·)

/-- **A parameter's `byval` attributes are well placed**, for every parameter `p`: at most one
attribute of `p` is `byval(T)`, and a parameter with one is a pointer of the generic space
(LangRef, "Parameter Attributes", `byval`: "This attribute is only valid on LLVM pointer
arguments"; the start makes the copy in the generic space). It holds exactly when
`Param.byvalBad p` is `none`: the start's function check (`Func.check`, which `Grid.start` runs
before it reads any argument) refuses a parameter marked `byval` that is no pointer, a `byval`
pointer of another space than 0, and a parameter marked `byval` more than once, so at a kernel
with a parameter that fails it no launch starts. `Kernel.footOf` refuses such a kernel before it
reads the paths; at a parameter marked `byval` twice, `Kernel.Foot.Pre`'s field `byval` would
also ask the one argument to decode back at both types, which no argument does when one is
`float` and the other a struct (MojoProofTest/FootGuard.lean, `qF_no_pre`). -/
def Kernel.byvalOne (p : Param) : Bool :=
  match p.attrs.filter (· matches .ty "byval" _) with
  | [] => true
  | [_] => (p.ty matches .ptr 0)
  | _ => false

/-- **A footprint's launch test**, for every program `P` and kernel `fn`: the launch passes the
index test (`Kernel.idxTest`: for a kernel with a literal stride `C`, `Kernel.fnStride`, at
most `C` threads a block and `grid.x * C < 2 ^ 31`; otherwise at most `2 ^ 31` threads along `x`
for a kernel that multiplies `ctaid.x` in 32 bits), is one-dimensional (`Kernel.oneD`), valid
(`Launch.valid`: every side of the grid and the block positive and within its limit, at most
1024 threads a block; `Grid.start` does not check it) and passes `fn`'s launch check against
`P`'s module with as many arguments as parameters (`Func.checkLaunch`: the block within the
kernel's launch limits). -/
def Kernel.launchOf (P : Program) (fn : Func) (L : Launch) : Bool :=
  Kernel.idxTest fn L && Kernel.oneD L && L.valid &&
    (fn.checkLaunch P.module L.block fn.params.length).toBool

/-- **The word parameter an operand of a bitwise node reads**, of the block heading `ctx`: the
parameter and its width (`Kernel.paramWord`) that the operand `v` is, or that the operand of the
integer cast `v` is; `none` otherwise. -/
def Kernel.bitOpnd (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option (Nat × Nat) :=
  match Kernel.paramWord fn fuel ctx v with
  | some qw => some qw
  | none => match Kernel.nodeOf fuel ctx v with
    | some (ctx₁, .cast _ _ a) => Kernel.paramWord fn fuel ctx₁ a
    | _ => none

/-- **The operands of a bitwise node**: of a `xor` or an `and`, its two operands; of any other
node, none. On two words of one width each gives a word, never `poison`: neither has flags
(`intBits`). -/
def Kernel.bitArgs : SNode → List SVal
  | .bin .xor _ _ a b => [a, b]
  | .bin .and _ _ a b => [a, b]
  | _ => []

/-- **The word parameters a path's bitwise nodes read**, for the summaries `pre` of the blocks
before (the latest first): of each block, the parameters of each `xor` or `and` node's operands
(`Kernel.bitArgs`, `Kernel.bitOpnd`), in the block's context, and their widths. -/
def Kernel.bitParamsAt (fn : Func) (fuel : Nat) :
    List Summary → List (Nat × List Cond × Summary) → List (Nat × Nat)
  | _, [] => []
  | pre, (_, _, S) :: rest =>
    S.nodes.flatMap (fun nd => (Kernel.bitArgs nd).filterMap (Kernel.bitOpnd fn fuel (S :: pre))) ++
      Kernel.bitParamsAt fn fuel (S :: pre) rest

/-- **The scalars of a footprint's bitwise parameters**, for the scalars `s₀` its accesses give:
each word parameter `q` of width `w` that a `xor` or `and` node of a path reads
(`Kernel.bitParamsAt`) and that is no scalar of `s₀`, as the scalar `q` of width `w` with bound
`2 ^ (w - 1)` (its argument a word below its sign bit, `Kernel.Foot.Pre`'s field `scalars`),
without repeats. `Kernel.wordW` and `Kernel.defd` read the register of a scalar as a word, so
that the `ok` obligation of such a node holds and a branch on a comparison of it is defined. -/
def Kernel.bitScalars (fn : Func) (paths : List (List (Nat × List Cond × Summary)))
    (s₀ : List Kernel.FootScalar) : List Kernel.FootScalar :=
  ((paths.flatMap fun p => Kernel.bitParamsAt fn (p.length + 1) [] p).eraseDups.filter
    fun qw => !s₀.any (·.param == qw.1)).map fun qw => ⟨qw.1, qw.2, 2 ^ (qw.2 - 1)⟩

/-- **The scalars of a footprint's product counts**, for its buffers `bufs` and the scalars `s₁`
before them: each parameter `q` of a buffer's extent that is a product times a literal
(`Kernel.prodWords` of the count: a word parameter's or a literal's count, or `Kernel.idxCnt`'s,
has none, so only the extents `Kernel.guardCnt` gives at a product guard name one) that is no
scalar of `s₁` and is an integer parameter of a width `w`, as the scalar `q` of width `w` with
bound `2 ^ (w - 1)` (its argument a word below its sign bit, `Kernel.Foot.Pre`'s field
`scalars`), without repeats. `Kernel.wordWith` and `Kernel.defd` read the register of a
scalar as a word, so that a branch on the comparison of the global index with the product is
defined. -/
def Kernel.prodScalars (fn : Func) (bufs : List Kernel.FootBuf) (s₁ : List Kernel.FootScalar) :
    List Kernel.FootScalar :=
  ((bufs.flatMap fun e => match e.extent with
      | .mul c (.const _) => Kernel.prodWords c
      | _ => []).eraseDups.filter fun q => !s₁.any (·.param == q)).filterMap fun q =>
    match fn.params[q]?.map Param.ty with
    | some (Ty.int w) => some ⟨q, w, 2 ^ (w - 1)⟩
    | _ => none

/-- **The footprint of a kernel's loop-free paths**, computed from their summaries, for every
program `P`, function `fn` and list of paths: every parameter of `fn` has at most one `byval`
attribute, and only a pointer of the generic space has one (`Kernel.byvalOne`), a literal
stride (`Kernel.fnStride`) is below `2 ^ 31` (at or above it no launch passes the index test,
`Kernel.idxTest`), and the type of every first `byval`
attribute passes `Func.byvalPlaced` (its copy can be placed, it has no padding, `Layout.dense`,
and the semantics stores its values, `Layout.encodes`; a test of the types alone, at any
arguments: both checked before the paths are read); no
block of a path but the last exits with `phi`s,
and every `load` and `store` of every path's blocks is, through a 64-bit pointer of address
space 0 or 1, the one-index `getelementptr` on a buffer's pointer (a pointer parameter,
`Param.pointer`, or the first element of a buffer parameter's struct, `Param.buffer`, loaded
whole from its copy in the path's first block, or an `addrspacecast` of either,
`Kernel.bufParam`) at an index, the
one-dimensional global index at the stride `ntid.x` or at the kernel's literal stride
(`Kernel.fnStride`), the sign extension of its truncation or the `zext` of that index computed
in 32 bits (`Kernel.indexKey`), that a
branch the path took before bounds by a signed or unsigned comparison (`Kernel.guardBound`) with
a word parameter of width `w`, its `sext` or its `zext` (`Kernel.guardCount`) or with a literal `c`
of any width `w` with `0 ≤ c < Kernel.countBound w tw` (`Kernel.guardConst`) and `c` times the
element's size below `2 ^ 63`, or, when none does and the index has no truncation, with a product of
word parameters of the comparison's width (`Kernel.guardProd`), at an alignment that divides the
element's size (`Kernel.accOf`), or is a non-volatile `load` with no `!noundef`, through a generic
pointer, of a buffer parameter's copy inside its type's layout and aligned there
(`Kernel.copyLoad`), or else is a plain `load` or `store` through a buffer's pointer itself
(`Kernel.baseAcc`, one element at offset 0); the buffers are the parameters accessed, in order of
first access, each read if a path loads it and written if one stores it, with extent the count (the
word parameter's value, the literal or the product, `Kernel.prodExt`) times the element's size, in
the space of its accesses; the scalars are the word counts, each below `Kernel.countBound w tw` at
its width `w`, `tw` the width of its index's truncation (a literal is no scalar), then each word
parameter of width `w` that a `xor` or `and` node reads and that is no count, below `2 ^ (w - 1)`
(`Kernel.bitScalars`), then each parameter of width `w` of a product count that is neither, below
`2 ^ (w - 1)` (`Kernel.prodScalars`); the launch test is `Kernel.launchOf P fn` (`Kernel.idxTest`:
at most `C` threads a block and `grid.x * C < 2 ^ 31` for a kernel with a literal stride `C`,
otherwise at most `2 ^ 31` threads for a kernel that computes the global index in 32 bits; the
one-dimensional shape, `Kernel.oneD`, `Launch.valid` and `fn`'s launch check), and one thread when a
path has an access at a buffer's base and a written buffer's extent is one element
(`Kernel.pathBase`, `Kernel.unitExt`, `Kernel.footOf_one_written`): a buffer accessed at its base
has that extent, so a written one asks one thread, and every thread may read a read-only one. No
buffer a path loads with `!invariant.load` is written (`Kernel.footOf_inv`), and every branch of
every path is on a condition `Kernel.condDef` accepts (`Kernel.pathConds`, `Kernel.footOf_conds`),
every obligation of every block, each its summary records (`Summary.obls`) whatever the path's
conditions are and each of the conditions of its entry in the path, is one it reads as holding
(`Kernel.pathObls`, at the parameters of the scalars and of the buffers) and every store stores a
defined value (`Kernel.pathStores`, `Kernel.footOf_obls`); each buffer's extent, a bounded read's
(`Kernel.idxCnt`) among them, names an argument or is below the bound `Kernel.Foot.Pre`'s field
`nowrap` asks of it in its space (`Kernel.Extent.fits`, `Kernel.footOf_fits`), a check of the
extents that name no argument only (`Kernel.footOf_closed`): an extent that names an argument is not
compared with the bound, and may be at or above it at every arguments, so that no caller meets the
footprint (MojoProofTest/FootFits.lean, `addOver`). A load or store at a thread's partner cell
(`Kernel.xorCnt`), or at its own cell under a guard `i < i ^ q` (`Kernel.xorQ`), gives its buffer a
partner, a parameter that must be a scalar's (`Kernel.footOf_xor_scalar`). `none` for a parameter
marked `byval` twice or a non-pointer or a pointer of another space than 0 marked `byval`, a literal
stride at or above `2 ^ 31`, a buffer whose extent names no argument and is at or above that bound
(at it no arguments and memory meet `nowrap`), any other effect, a `phi` exit before a path's last
block, an access at another index, in another space or none of whose guards reads (among them a
literal below 0, at least `2 ^ (w - 1)` or above `2 ^ (t - 1)` for a truncation to `t` bits), an
access of width 0, an access of a type that is no data type (`Kernel.dataTy`), a load of a copy at
another type than its own, misaligned in it or with `!noundef`, an access whose alignment does not
divide its element's size, two accesses of one buffer at different extents, alignments, spaces or
partners, a partner no scalar's parameter, a buffer loaded with `!invariant.load` and written, a
scalar whose parameter has `byval` (a word, which the start refuses so marked, `Param.byvalBad`), a
branch on a condition that may not be defined, a node that reads a later node, an obligation the
summary records or the path's entry lists that `Kernel.oblOk` does not read as holding (among them a
node's evaluation that may fault: a division by a word that may be 0, an operation on a value that
may be `poison` or `undef`), or a store of a value that may be `poison` or `undef`. A node that may
fault is refused only through an obligation its summary records (`Summary.obls`) or its path's entry
lists: `footOf` reads the summaries it is given and computes no obligation from the nodes, so a
summary that omits the obligation is not refused for it (`footOf_hand_udiv`,
MojoProofTest/FootObl.lean: a hand-built summary of a `udiv` by 0 with no obligations is accepted).
The block checker's summaries (`summarizeAt`) record, with each node `SState.def` adds, the
obligation that it evaluates. -/
def Kernel.footOf (P : Program) (fn : Func) (paths : List (List (Nat × List Cond × Summary))) :
    Option Kernel.Foot :=
  if !fn.params.all Kernel.byvalOne || !fn.byvalPlaced P.layout (fn.params.map fun _ => .undef) ||
      !(Kernel.fnStride fn).all (fun C => decide (C < 2 ^ 31))
  then none else
  match paths.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] p with
  | none => none
  | some accs =>
    match accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] with
    | none => none
    | some bufs =>
      if !(bufs.all fun e => !e.writes || Kernel.guardExt e.extent) ||
          !(bufs.all fun e => e.extent.fits P.layout e.space) then none else
      let s₀ := (accs.flatten.filterMap (·.2)).eraseDups
      let s₁ := s₀ ++ Kernel.bitScalars fn paths s₀
      let scalars := s₁ ++ Kernel.prodScalars fn bufs s₁
      if (bufs.all fun e => e.xor.all fun q => scalars.any (·.param == q)) &&
          (bufs.all fun e => !(e.inv && e.writes)) &&
          (scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) &&
          (paths.all fun p => Kernel.pathConds P fn (p.length + 1) (scalars.map (·.param)) [] p) &&
          paths.all fun p => Kernel.pathObls P fn (p.length + 1) (scalars.map (·.param))
              (bufs.map (·.param)) [] p &&
            Kernel.pathStores P fn (p.length + 1) (scalars.map (·.param)) [] p then
        some ⟨bufs, scalars, fun L =>
          (!(paths.any (fun p => Kernel.pathBase P.layout fn (p.length + 1) [] p) &&
              bufs.any fun e => e.writes && Kernel.unitExt e.extent) ||
            volume L.grid * volume L.block == 1) && Kernel.launchOf P fn L⟩
      else none

/-- **What a footprint is made of**, for every program `P`, kernel `fn`, list of paths and
footprint `F` that `Kernel.footOf P fn paths` gives: the paths' accesses `accs`
(`Kernel.pathAccs`), whose buffers joined (`Kernel.addBuf`) are `F`'s buffers and whose scalars
without repeats, then the scalars of the paths' bitwise parameters (`Kernel.bitScalars`), then
those of the buffers' product counts (`Kernel.prodScalars`), are `F`'s; `F`'s launch test is
`Kernel.launchOf P fn`, at one thread when a path has an effect at a buffer's base
(`Kernel.pathBase`) and a written buffer's extent is one element (`Kernel.unitExt`); no buffer of
`F` is both loaded with `!invariant.load` and written; and every branch of every path is on a
defined condition (`Kernel.pathConds`) for the parameters of `F`'s scalars, each a parameter with no
`byval` attribute. -/
theorem Kernel.footOf_some {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) :
    ∃ accs, (paths.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] p) = some accs ∧
      accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] = some F.bufs ∧
      F.scalars = (accs.flatten.filterMap (·.2)).eraseDups ++
          Kernel.bitScalars fn paths (accs.flatten.filterMap (·.2)).eraseDups ++
        Kernel.prodScalars fn F.bufs ((accs.flatten.filterMap (·.2)).eraseDups ++
          Kernel.bitScalars fn paths (accs.flatten.filterMap (·.2)).eraseDups) ∧
      F.launch = (fun L =>
        (!(paths.any (fun p => Kernel.pathBase P.layout fn (p.length + 1) [] p) &&
            F.bufs.any fun e => e.writes && Kernel.unitExt e.extent) ||
          volume L.grid * volume L.block == 1) && Kernel.launchOf P fn L) ∧
      (F.bufs.all fun e => !(e.inv && e.writes)) = true ∧
      (paths.all fun p =>
        Kernel.pathConds P fn (p.length + 1) (F.scalars.map (·.param)) [] p) = true ∧
      (F.scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) = true := by
  unfold Kernel.footOf at hF
  split at hF
  · cases hF
  split at hF
  · cases hF
  · rename_i accs h1
    split at hF
    · cases hF
    · rename_i bufs h2
      split at hF
      · cases hF
      dsimp only at hF
      split at hF
      · rename_i hg
        cases hF
        simp only [Bool.and_eq_true] at hg
        exact ⟨accs, h1, h2, rfl, rfl, hg.1.1.1.2, hg.1.2, hg.1.1.2⟩
      · cases hF

/-- **A footprint's scalars are parameters with no `byval`**, for every program `P`, kernel `fn`,
list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: the parameter of each
scalar of `F` exists and has no `byval` attribute (`Param.byval?`), so the start installs the
caller's argument in its register (`Kernel.launchArgs_kept`) rather than a pointer to a copy of
it. -/
theorem Kernel.footOf_scalar {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {s : Kernel.FootScalar} (hs : s ∈ F.scalars) :
    ∃ p, fn.params[s.param]? = some p ∧ p.byval? = none := by
  obtain ⟨-, -, -, -, -, -, -, hb⟩ := Kernel.footOf_some hF
  have h := List.all_eq_true.1 hb s hs
  cases hp : fn.params[s.param]? with
  | none => rw [hp] at h; cases h
  | some p =>
    rw [hp] at h
    simp only [Option.any_some, Option.isNone_iff_eq_none] at h
    exact ⟨p, rfl, h⟩

/-- **The footprint's launch test passes `Kernel.launchOf`**: for every program `P`, kernel
`fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives and launch `L` of `F`'s
launch test, `Kernel.launchOf P fn L`. -/
theorem Kernel.footOf_launch {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true) :
    Kernel.launchOf P fn L = true := by
  rw [(Kernel.footOf_some hF).choose_spec.2.2.2.1, Bool.and_eq_true] at hL
  exact hL.2

/-- **A footprint with an effect at a buffer's base and a written buffer of one element is
launched with one thread**: for every program `P`, kernel `fn`, list of paths, footprint `F` that
`Kernel.footOf P fn paths` gives, launch `L` of `F`'s launch test, path `p` of the list with an
effect at a buffer's base (`Kernel.pathBase` at `footOf`'s fuel) and buffer of `F` that is written
and whose extent is one element (`Kernel.unitExt`), the launch has one thread. A buffer accessed
at its base has that extent (`Kernel.baseAcc`; `Kernel.addBuf` joins accesses at one extent
only), so one written by any access asks one thread: every thread that took the path would access
the base's element 0. `Kernel.pathBase` reads the path's effects and not its conditions, so with
such a buffer one `load` or `store` at a buffer's base on any path of the list makes the launch
test ask one thread, whether or not the launch takes that path. A read-only buffer read at its
base asks none. -/
theorem Kernel.footOf_one_written {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    {p : List (Nat × List Cond × Summary)} (hp : p ∈ paths)
    (hb : Kernel.pathBase P.layout fn (p.length + 1) [] p = true)
    (hw : ∃ e ∈ F.bufs, e.writes = true ∧ Kernel.unitExt e.extent = true) :
    volume L.grid * volume L.block = 1 := by
  rw [(Kernel.footOf_some hF).choose_spec.2.2.2.1, Bool.and_eq_true] at hL
  have ha : paths.any (fun p => Kernel.pathBase P.layout fn (p.length + 1) [] p) = true :=
    List.any_eq_true.2 ⟨p, hp, hb⟩
  obtain ⟨e, he, hwe, hue⟩ := hw
  have hw' : F.bufs.any (fun e => e.writes && Kernel.unitExt e.extent) = true :=
    List.any_eq_true.2 ⟨e, he, by rw [hwe, hue]; rfl⟩
  simpa [ha, hw'] using hL.1

/-- **A footprint's paths exit without `phi`s before their last block**: for every program `P`,
kernel `fn`, list of paths, footprint that `Kernel.footOf P fn paths` gives and path `p` of the
list, no block of `p` but the last exits with `phi`s (`Exit.phi`, `Kernel.pathAccs_phi`): the
premise of `Kernel.isGidx_eval` and `Kernel.indexKey_eval` on the blocks of `p` before the
last. -/
theorem Kernel.footOf_phi {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {p : List (Nat × List Cond × Summary)}
    (hp : p ∈ paths) : ∀ b ∈ p.dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e := by
  obtain ⟨accs, h1, -⟩ := Kernel.footOf_some hF
  obtain ⟨_, ha⟩ := List.exists_mapM_eq_some_iff.1 ⟨accs, h1⟩ p hp
  exact Kernel.pathAccs_phi ha

/-- **The launch starts for a footprint's caller**: for every program `P`, kernel `fn`, list of
paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test
(`F.launch L`), arguments `args`, memory `m` of its caller's side (`Kernel.Foot.Pre`), address
choice `ch` and oracle, `Grid.start` returns a grid and contexts (`.ok`) if `fn` passes its check
against the module (`Func.check`), every global of the module is in address space 3 and either
has no initializer and is not `constant` or is initialized with `undef`, `fn` is the module's
`ptx_kernel` definition of its name (`Program.entry`, `hfn`) and each block of the shared memory
is individually placeable (`sharedFits`, `hsh`: the dynamic block and each `undef` global's
block, each tested on its own, not together, and no device capacity; the launch test does not
read `L.dynShared`), the last two by `rfl` at a concrete module and launch. It is
`Sym.Grid.start_ok_at` at the memories that keep `m`'s blocks (`Mem.KeepsBlocks`), its launch
check from `F.launch L` (`Kernel.footOf_launch`) and its argument premises from the fields of
`Kernel.Foot.Pre`. -/
theorem Kernel.Foot.Pre.start {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hP : F.Pre fn P.layout args m) (hf : fn.check P.module = .ok ())
    (hg : ∀ g ∈ P.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (ch : Nat → Nat) (oracle : Nat → Nat → Nat) (hfn : P.entry fn.name = some fn := by rfl)
    (hsh : sharedFits P.layout P.module.globals.toList L.dynShared = true := by rfl) :
    ∃ g c, Sem.Grid.start P fn L args m ch oracle = .ok (g, c) := by
  replace hL := Kernel.footOf_launch hF hL
  have hk : fn.checkLaunch P.module L.block args.length = .ok () := by
    rw [hP.arity]
    have h : (fn.checkLaunch P.module L.block fn.params.length).toBool = true := by
      simp only [Kernel.launchOf, Bool.and_eq_true] at hL
      exact hL.2
    revert h
    cases fn.checkLaunch P.module L.block fn.params.length with
    | ok u => intro _; rfl
    | error _ => intro h; cases h
  exact Sym.Grid.start_ok_at (R := m.KeepsBlocks) ch oracle hf hk hP.closed hg
    (fun h hk => Mem.KeepsBlocks.allocNext h hk) (Mem.KeepsBlocks.refl m)
    (fun p v hq t ht => by obtain ⟨bs, he, -⟩ := hP.byval p v hq t ht; simp [he])
    (fun p v hq hn m' hm' => ⟨v, hP.attrs p v hq hn m' hm'⟩) hP.placed hfn hsh hP.typed

/-- **A parameter with no `byval` type has no `byval` attribute**: for every parameter `p` whose
`Param.byval?` is `none`, no attribute of `p` is `byval(T)`, for any `T`. -/
theorem Kernel.byval_none {p : Param} (h : p.byval? = none) :
    ∀ t, Attr.ty "byval" t ∉ p.attrs := by
  intro t ht
  have h' : p.attrs.findSome? (fun | .ty "byval" t => some t | _ => none) = none := h
  have := List.findSome?_eq_none_iff.1 h' _ ht
  simp at this

/-- **A parameter's `byval` type is one of its attributes**: for every parameter `p` whose
`Param.byval?` is `t`, `byval(t)` is an attribute of `p`. -/
theorem Kernel.byval_some {p : Param} {t : Ty} (h : p.byval? = some t) :
    Attr.ty "byval" t ∈ p.attrs := by
  have h' : p.attrs.findSome? (fun | .ty "byval" t => some t | _ => none) = some t := h
  obtain ⟨a, ha, he⟩ := List.exists_of_findSome?_eq_some h'
  split at he
  · cases he
    exact ha
  · cases he

/-- **The start installs an argument its attributes keep**: for every layout, memory `m`, thread
number, kernel `fn`, arguments `args` and address choice for which `launchArgs` returns memory
`m'` and values `vs`, and every position `i` whose parameter `p` has no `byval` attribute and
whose argument `v` the attributes of `p` give back on every memory that keeps `m`'s blocks
(`withAttrs`, `Mem.KeepsBlocks`; `Kernel.Foot.Pre`'s field `attrs`), the value at `i` of `vs` is
`v` itself. `Sym.launchArgs_byval` says only that `withAttrs` gives it on some memory; here the
fold's memories keep `m`'s blocks (`Mem.KeepsBlocks.allocNext`). -/
theorem Kernel.launchArgs_kept {l : Layout} {m m' : Mem} {n : Nat} {fn : Func}
    {args vs : List Val} {ch : Nat → Nat} (h : launchArgs l m n fn args ch = .ok (m', vs))
    {i : Nat} {p : Param} {v : Val} (hp : fn.params[i]? = some p) (hv : args[i]? = some v)
    (hn : p.byval? = none)
    (ha : ∀ m₁ : Mem, m.KeepsBlocks m₁ → withAttrs l m₁ p.ty p.attrs v = .ok v) :
    vs[i]? = some v := by
  unfold launchArgs at h
  split at h
  swap
  · cases h
  have hi : i < (fn.params.zip args).length := by
    rw [List.length_zip]
    exact Nat.lt_min.2 ⟨(List.getElem?_eq_some_iff.1 hp).1, (List.getElem?_eq_some_iff.1 hv).1⟩
  refine (foldlM_zipIdx_inv (P := fun j (r : Mem × List Val) => m.KeepsBlocks r.1 ∧
      r.2.length = j ∧ (i < j → r.2[i]? = some v)) (fn.params.zip args)
    (fun j pv r r' hpv hs hr => ?_) h
    ⟨Mem.KeepsBlocks.refl m, rfl, fun h => absurd h (Nat.not_lt_zero i)⟩).2.2 hi
  obtain ⟨m1, acc⟩ := r
  obtain ⟨q, u⟩ := pv
  obtain ⟨hk, hlen, hr⟩ := hr
  dsimp only at hk hlen hr
  obtain ⟨hq, hu⟩ := List.getElem?_zip_eq_some.1 hpv
  dsimp only at hq hu
  simp only [bind, Except.bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw] at hs
  split at hs
  · rename_i t ht
    have ht' : q.byval? = some t := ht
    split at hs
    · split at hs
      · cases hs
      · rename_i w hw
        obtain ⟨m2, d⟩ := w
        cases hs
        refine ⟨Mem.KeepsBlocks.allocNext hw hk, by simp [hlen], fun hij => ?_⟩
        have hj : i < j := by
          rcases Nat.lt_succ_iff_lt_or_eq.1 hij with hj | hj
          · exact hj
          · subst hj
            rw [hp] at hq
            cases hq
            rw [hn] at ht'
            cases ht'
        dsimp only
        rw [List.getElem?_append_left (by omega)]
        exact hr hj
    · cases hs
  · split at hs
    · cases hs
    · rename_i w hw
      cases hs
      refine ⟨hk, by simp [hlen], fun hij => ?_⟩
      dsimp only
      rcases Nat.lt_succ_iff_lt_or_eq.1 hij with hj | hj
      · rw [List.getElem?_append_left (by omega)]
        exact hr hj
      · subst hj
        rw [hp] at hq
        rw [hv] at hu
        cases hq
        cases hu
        rw [ha m1 hk] at hw
        cases hw
        rw [List.getElem?_append_right (by omega), hlen, Nat.sub_self]
        rfl

/-- **The start's threads, with an invariant of the memories their arguments are made from.**
For every program, kernel `fn`, launch, arguments, memory `m`, address choice `ch`, oracle and
property `R` of memories that every launch allocation that succeeds keeps (`Mem.allocNext`) and
that holds at `m`, whose start gives grid `g`, with `fn` the module's `ptx_kernel` definition of
its name (`Program.entry`, by `rfl` at a concrete module): every thread `k` of `g` runs at the
start of `fn` (`Thread.start`) with the arguments `launchArgs` makes for thread `k` from a memory
of `R`, with thread `k`'s address choices. `Sym.Grid.start_args` with the invariant: the start
makes the shared memory and each thread's copies by `Mem.allocNext` alone. -/
theorem Kernel.start_args_at {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    {R : Mem → Prop}
    (hR : ∀ {m m' : Mem} {space size align : Nat} {live readOnly : Bool} {owner : Owner}
      {addr gaddr : Nat} {init : List MemByte} {d : Nat},
      m.allocNext prog.layout space size align live readOnly owner addr gaddr init =
        .ok (m', d) → R m → R m')
    (hm : R m) (h : Grid.start prog fn L args m ch oracle = .ok (g, c))
    (hfn : prog.entry fn.name = some fn := by rfl) :
    ∀ k < g.threads.size, ∃ m₁ m₂ ws t, R m₁ ∧
      launchArgs prog.layout m₁ k fn args (fun i => ch (Nat.pair 0 (Nat.pair k i))) =
        .ok (m₂, ws) ∧ Thread.start fn ws = .ok t ∧ g.threads[k]? = some (.run t) := by
  unfold Grid.start at h
  simp only [bind, Except.bind, hfn] at h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  rename_i v1 h1
  have hp1 := foldlM_inv (P := fun r : Mem × List (List (String × Ptr)) => R r.1)
    (fun r k r' hs hr => by
      simp only [pure, Except.pure] at hs
      split at hs
      · cases hs
      · rename_i v hv
        cases hs
        exact shared_inv hR hv hr) _ _ h1 hm
  split at h
  · cases h
  rename_i v2 h2
  cases h
  rw [List.range_eq_range'] at h2
  have I := foldlM_range'_inv (P := fun i (r : Mem × Array Status) => R r.1 ∧
      r.2.size = i ∧ ∀ k < i,
      ∃ m₁ m₂ ws t, R m₁ ∧
        launchArgs prog.layout m₁ k fn args (fun j => ch (Nat.pair 0 (Nat.pair k j))) =
        .ok (m₂, ws) ∧ Thread.start fn ws = .ok t ∧ r.2[k]? = some (.run t))
    (fun i r r' hs hr => by
      obtain ⟨m1, ts⟩ := r
      obtain ⟨hpos, hsz, hr⟩ := hr
      dsimp only at hpos hsz hr
      simp only [pure, Except.pure] at hs
      split at hs
      · cases hs
      · rename_i v hv
        split at hs
        · cases hs
        · rename_i t ht
          cases hs
          refine ⟨launchArgs_inv hR hv hpos, by simp [hsz], fun k hk => ?_⟩
          by_cases hki : k < i
          · obtain ⟨m₁, m₂, ws, t', h0, h1, h2, h3⟩ := hr k hki
            refine ⟨m₁, m₂, ws, t', h0, h1, h2, ?_⟩
            rw [Array.getElem?_push, ite_eq_right (by omega)]
            exact h3
          · obtain rfl : k = i := by omega
            refine ⟨m1, v.1, v.2, t, hpos, hv, ht, ?_⟩
            rw [Array.getElem?_push, ite_eq_left hsz.symm])
    _ 0 _ h2 ⟨hp1, rfl, fun k hk => absurd hk (Nat.not_lt_zero k)⟩
  rw [Nat.zero_add] at I
  intro k hk
  exact I.2.2 k (by rw [← I.2.1]; exact hk)

/-- **The start installs each scalar's argument in its register**: for every program `P`, kernel
`fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, arguments `args` and
memory `m` of its caller's side (`Kernel.Foot.Pre`), launch, address choice and oracle whose
start gives grid `g`, with `fn` the module's `ptx_kernel` definition of its name: every thread
of `g` runs with one frame `f`, and for every scalar `s` of `F` and register `r` that names its
parameter (`Kernel.paramOf`), the argument is a word `v` of `s`'s width below its bound (the
field `scalars`) and `r` holds `v` in `f`. The scalar's parameter has no `byval`
(`Kernel.footOf_scalar`), so the start installs its argument there (`Kernel.launchArgs_kept`,
at the memories that keep `m`'s blocks, `Kernel.start_args_at`, and `Thread.start_regs`). It is
the premise on the count's registers of `Kernel.guardCount_lt` at the start's frame. -/
theorem Kernel.Foot.Pre.scalar_regs {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c))
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∀ k < g.threads.size, ∃ t f, g.threads[k]? = some (.run t) ∧ t.frames = [f] ∧
      ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
        ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
          f.regs r = some (.bits s.width v) := by
  intro k hk
  obtain ⟨m₁, m₂, ws, t, hk₁, hl, ht, hg⟩ :=
    Kernel.start_args_at (R := m.KeepsBlocks) (fun h hk => Mem.KeepsBlocks.allocNext h hk)
      (Mem.KeepsBlocks.refl m) h hfn k hk
  obtain ⟨f, hf, hr⟩ := Thread.start_regs ht
  refine ⟨t, f, hg, hf, fun s hs r hq => ?_⟩
  obtain ⟨p, hp, hn⟩ := Kernel.footOf_scalar hF hs
  obtain ⟨v, hv, hvb⟩ := hP.scalars s hs
  obtain ⟨hlt, hname, hbefore⟩ := List.findIdx?_eq_some_iff_getElem.1 hq
  have hpe : fn.params[s.param] = p := by
    rw [List.getElem?_eq_some_iff] at hp
    exact hp.2
  have hpn : p.name = some r := by
    rw [← hpe]
    simpa using hname
  have htake : (fn.params.take s.param).all (·.name != some r) = true := by
    rw [List.all_eq_true]
    intro x hx
    obtain ⟨j, hj, rfl⟩ := List.getElem_of_mem hx
    rw [List.length_take] at hj
    have hjs : j < s.param := by omega
    have := hbefore j hjs
    simpa [List.getElem_take] using this
  have hmem : (p, Val.bits s.width v) ∈ fn.params.zip args :=
    List.mem_of_getElem? (List.getElem?_zip_eq_some.2 ⟨hp, hv⟩)
  have hw := Kernel.launchArgs_kept hl hp hv hn fun m' hm' =>
    hP.attrs p _ hmem (Kernel.byval_none hn) m' (hk₁.trans hm')
  exact ⟨v, hv, hvb, hr s.param p _ r hp hpn htake hw⟩

end MojoProof.Sym
