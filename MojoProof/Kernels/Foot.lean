import MojoProof.Kernels.FootRead

/-!
# A kernel's footprint, computed from its paths

The checker that reads a footprint (`Kernel.Foot`, MojoProof/Kernels/FootPre.lean, with the
terms of the arguments, `Kernel.Extent`, and the caller's side of a footprint,
`Kernel.Foot.Pre`) off a kernel's paths for the theorem over a launch family (docs/proofs/safe.md,
"The theorem over a launch family (plan)"), and the start at a footprint's caller. The readers of
the operands it builds on (a register's entry along a path, a buffer's base, the global index, the
guards' counts and the index bound `Sym.Kernel.idxUbMaps`) are in
MojoProof/Kernels/FootRead.lean.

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
  in 32 bits and zero- or sign-extended (`Sym.Kernel.isGidx32`, also as Triton writes it, the
  `or` of the `shl` of `ctaid.x` and the masked `tid.x`), or the sign extension of the 64-bit
  index's truncation; a load's index as that or as a 64-bit word (`Sym.Kernel.wordW`) with an upper
  bound `Sym.Kernel.idxUbMaps` reads under the path's guards at the footprint's maps, the
  buffer's extent then
  `Sym.Kernel.idxCnt` of the bound (the bound plus one when its obligations hold, else `2 ^ 64`,
  which `nowrap` refuses), and a buffer so read is written by no path (`Sym.Kernel.guardExt`;
  `Sym.Kernel.footOf_writes`, MojoProof/Kernels/FootIdx.lean); each special register a call
  whose declaration's return attributes keep every word of a valid launch (`Sym.Kernel.sregOf`,
  at `x` `Sym.Kernel.isSreg`); at every valid launch such a call's node evaluates to the
  thread's register word (`Sym.Kernel.sregOf_eval`, MojoProof/Kernels/FootIdx.lean). Its launch
  test is `Sym.Kernel.launchOf P fn`, the index test (`Sym.Kernel.idxTest`), the one-dimensional
  shape, `Launch.valid` and the kernel's launch check (`Sym.Kernel.footOf_launch`), and one
  thread when a path loads or stores at the base itself of a written buffer of one element
  (`Sym.Kernel.baseAcc`, `Sym.Kernel.pathBase`, `Sym.Kernel.footOf_one_written`: every thread's
  access is at the element 0, so a written buffer accessed there asks one thread; with no such
  buffer the test is `Sym.Kernel.launchOf P fn` itself, `Sym.Kernel.footOf_launch_eq`);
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
  `Sym.Kernel.footOf_conds`: an `icmp` of two defined words of its width, a defined word of
  width 1 (`Sym.Kernel.wordWith`), or a `select` of such conditions and `i1` constants); every
  obligation of every block of every path, those its summary records (`Summary.obls`) and the
  conditions of its entry in the path, is one `Sym.Kernel.oblOk` reads as holding
  (`Sym.Kernel.pathObls`: each node reads only nodes before it, through every operand its evaluation
  reads, `Sym.SNode.opnds`, and each node such an obligation names is one that evaluates without a
  fault, `Sym.Kernel.total`: an integer operation, `icmp`, cast or minimum or maximum of defined
  words, `Sym.Kernel.wordW`, whose operands have no flag, with no division by a word that may be 0 and
  no shift by a register (`Sym.Kernel.binOkAt`: a literal divisor, or one a `select` chooses away
  from 0, `Sym.Kernel.divSel`, with a signed dividend whose magnitude `Sym.Kernel.sAbs` bounds
  below the sign bit; `Sym.Kernel.binOk_intBin` and `Sym.Kernel.intBin_div` give the
  operation's value); a float operation at its type other than `frem` with no flag but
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
  each scalar is a parameter with no `byval` (`Sym.Kernel.footOf_scalar`). Its words
  (`Sem.Kernel.Foot`'s field `words`) are the integer parameters a bitwise or cast node reads
  that are no scalar (`Sym.Kernel.bitWords`): their arguments must be words, of any value.
  `Sym.Kernel.footOf_parts` gives each part of what it computed, the paths' accesses at its maps;
  `Sym.Kernel.footOf_some`, at a footprint with no map, gives them at no map. Its maps
  (`Sem.Kernel.Foot`'s field `maps`, each a buffer parameter whose words are below a term, which
  the index bound reads at an `i32` load from the buffer) are the first list of
  `Sym.Kernel.footMaps` at which `Sym.Kernel.footWith` gives a footprint each of whose maps is a
  buffer it reads and does not write, with an extent the witness has a word above 0 for at that
  footprint (`Sem.Kernel.Foot.mapWit`, `Sem.Kernel.Foot.witWord`): no map first, so a kernel read
  at no map keeps its footprint (`Sym.Kernel.footOf_nil`), then each one map `[(q, .word i)]` for a
  buffer `q` an `i32` load reads through a `getelementptr` (`Sym.Kernel.mapBufs`) and an integer
  parameter `i`, in that order (`Sym.Kernel.footOf_with`, `Sym.Kernel.footOf_maps_ro`).
  `Sym.Kernel.dataTy_decode`, `Sym.Kernel.dataTy_load`, `Sym.Kernel.copyLoad_whole`,
  `Sym.Kernel.copyLoad_round`, `Sym.Kernel.footOf_inv`, `Sym.Kernel.footOf_conds`,
  `Sym.Kernel.footOf_obls`, the bitwise parameters' type and their partners' bound
  (`Sym.Kernel.bitWords_ty`, `Sym.Kernel.bitScalars_bound`, `Sym.Kernel.bitScalars_ty`) and their
  lemmas are in MojoProof/Kernels/FootOf.lean.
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
* `Sym.Kernel.Foot.Pre.start`: the launch starts (`Grid.start` returns `.ok`) for every footprint
  `footOf` gives, every launch of its launch test, and arguments and memory of its
  `Kernel.Foot.Pre`, given the module's premises of `Sym.Grid.start_ok_at`, at the memories that
  keep the caller's blocks.
* `Sym.Kernel.launchArgs_kept`, `Sym.Kernel.start_args_at` (MojoProof/Sym/Start.lean),
  `Sym.Kernel.Foot.Pre.scalar_regs` and `Sym.Kernel.Foot.Pre.regs`
  (MojoProof/Kernels/FootIdx.lean): the start installs the argument of a parameter with no
  `byval` whose attributes give it back on every memory that keeps the caller's blocks
  (`Sym.Kernel.byval_none`), each thread's arguments are made from a memory of every invariant of
  the launch's allocations, so at a footprint's caller every register naming a scalar's
  parameter holds the scalar's argument, a word below its bound, in each thread's start frame:
  the premise on the registers of `Sym.Kernel.condDef_eval` there (each word of its parameter's
  width, `Sym.Kernel.Foot.Pre.scalar_regs`), and on the count's of `Sym.Kernel.guardCount_lt`.
* The launch's facts (`Sym.Kernel.Foot.launch_valid`, `Sym.Kernel.Foot.cell_word`) and the
  global index's word below a count (`Sym.Kernel.Foot.index_word`, `Sym.Kernel.Foot.index_in`,
  `Sym.Kernel.Foot.index_nowrap`) are in MojoProof/Kernels/FootLaunch.lean; the special registers'
  nodes, the cells and the guards' comparisons (`Sym.Kernel.sregOf_eval`,
  `Sym.Kernel.cellOf_none`, `Sym.Kernel.cellOf_injective`, `Sym.Kernel.ltPol_slt`,
  `Sym.Kernel.ultPol_ult`, `Sym.Kernel.cmp_lt`, `Sym.Kernel.cmp_lt_mul`,
  `Sym.Kernel.guardBound_some`) in MojoProof/Kernels/FootIdx.lean.

The operands these definitions read evaluated along a path (`Sym.Kernel.nodeOf_lastWith`,
`Sym.Kernel.isGidx_eval`, `Sym.Kernel.indexKey_eval`, `Sym.Kernel.condDef_eval`,
`Sym.Kernel.keyOf_lastWith` and `Sym.Kernel.guardCount_lt`) are in MojoProof/Kernels/FootEval.lean.
The rest of the link from the summaries' operands to these values along a run (the run's
valuations along a path its `lastWith` ones, whose registers at the path's start are the start
frame's, and each access of a run along a path inside its buffer's extent), and the theorem from
`Kernel.Foot.Pre` to `Kernel.Safe`, are not here.
vector_addition's footprint computed by `footOf` is in MojoProof/Kernels/VaddFoot.lean, and a
launch, arguments and memory of its `Kernel.Foot.Pre` at each of two launches are in
MojoProofTest/Foot.lean; kernels whose
obligations or stores `footOf` refuses (a division by 0 or by a count that may be 0, a store of
`poison` or at a type that is no data type), and ones it accepts, are in MojoProofTest/FootObl.lean.
-/


namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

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

/-- **The literal arm of a divisor chosen away from 0**, of an operand `b` of the block heading
`ctx`: `some k` when `b` is a `select` whose condition is an `icmp eq` of an operand `y` and the
literal 0, whose true arm is `k` and whose false arm `x` has `y`'s key (`Kernel.keyOf`, so the same
value): `b` is `k` where `x` is 0 and `x` elsewhere, so it is 0 only when `k` is
(`Kernel.divSel_val`); `none` otherwise. -/
def Kernel.divSel (fuel : Nat) (ctx : List Summary) (b : SVal) : Option SVal :=
  match Kernel.nodeOf fuel ctx b with
  | some (c₁, .select _ c k x) => match Kernel.nodeOf fuel c₁ c with
    | some (c₂, .icmp .eq _ y (.int _ 0)) =>
      if (Kernel.keyOf fuel c₁ x).isSome ∧ Kernel.keyOf fuel c₂ y = Kernel.keyOf fuel c₁ x then
        some k
      else none
    | _ => none
  | _ => none

/-- **A bound on the magnitude of a signed word**, of width `w`, for an operand `v` of the block
heading `ctx`, read in at most `d` steps: `some B` with `B` at least the absolute value of the
integer that `v`'s word of width `w` is read as signed (`BitVec.toInt`, `Kernel.sAbs_le`), when `v`
is
* an integer constant: its `w`-bit word's;
* the 64-bit global index (`Kernel.isGidx`, `w = 64`): `2 ^ 42`, above every cell;
* a `select` of two such operands, on any condition: the larger of their bounds;
* an `add` of two such operands whose bounds sum below `2 ^ (w - 1)`: the sum, as the sum does
  not wrap;
* an `sdiv` of such an operand by any divisor: its bound, as a quotient rounded toward 0 is at
  most the dividend in absolute value;
* an `ashr` of any operand by an integer constant `k`: `2 ^ (w - 1 - k)`, the shift of a word
  between `-2 ^ (w - 1)` and `2 ^ (w - 1)` (a shift by `w` or more is `poison`, no word);
and `none` otherwise. -/
def Kernel.sAbs (P : Program) (fn : Func) (fuel w : Nat) : Nat → List Summary → SVal → Option Nat
  | 0, _, _ => none
  | d + 1, ctx, v => match v with
    | .int _ c => some (BitVec.ofInt w c).toInt.natAbs
    | _ =>
      if w == 64 && Kernel.isGidx P fn fuel ctx v then some (2 ^ 42)
      else match Kernel.nodeOf fuel ctx v with
        | some (c₁, .select _ _ x y) =>
          match Kernel.sAbs P fn fuel w d c₁ x, Kernel.sAbs P fn fuel w d c₁ y with
          | some A, some B => some (max A B)
          | _, _ => none
        | some (c₁, .bin .add _ _ x y) =>
          match Kernel.sAbs P fn fuel w d c₁ x, Kernel.sAbs P fn fuel w d c₁ y with
          | some A, some B => if A + B < 2 ^ (w - 1) then some (A + B) else none
          | _, _ => none
        | some (c₁, .bin .sdiv _ _ x _) => Kernel.sAbs P fn fuel w d c₁ x
        | some (_, .bin .ashr _ _ _ (.int _ k)) => some (2 ^ (w - 1 - (BitVec.ofInt w k).toNat))
        | _ => none

/-- **Whether an integer operation on words of width `w`, with dividend `a` and divisor or shift
amount `b` of the block heading `ctx`, gives a word**: `Kernel.binOk` accepts `b`; or `b` is a
divisor chosen away from 0 (`Kernel.divSel`) whose literal arm `k` `Kernel.binOk` accepts, for
`udiv` and `urem`, and for `sdiv` and `srem` when the dividend is not the smallest word, which
`intBits` faults on divided by -1: one whose magnitude `Kernel.sAbs` bounds, in 8 steps, below
`2 ^ (w - 1)` (the 64-bit global index, below `2 ^ 42`, among them). -/
def Kernel.binOkAt (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (op : BinOp)
    (w : Nat) (a b : SVal) : Bool :=
  Kernel.binOk op w b || match Kernel.divSel fuel ctx b with
    | some k => Kernel.binOk op w k && match op with
      | .udiv | .urem => true
      | .sdiv | .srem => match Kernel.sAbs P fn fuel w 8 ctx a with
        | some B => decide (B < 2 ^ (w - 1))
        | none => false
      | _ => false
    | none => false

/-- **An integer operation `Kernel.binOk` accepts gives a value**, for every operation `op`,
flags `fl`, width `w`, operand `y` that `Kernel.binOk op w y` accepts and words `a`, `b` of width
`w` with `b` the `w`-bit word of `y` when `y` is a constant (`.int k c`): `intBin` gives a value
(no division or remainder by 0, no signed one of the smallest word by -1), a word of width `w`
when none of the flags `nuw`, `nsw`, `exact` and `disjoint` is set (no `poison`: no shift by `w`
or more). -/
theorem Kernel.binOk_intBin {op : BinOp} {fl : IntFlags} {w : Nat} {y : SVal}
    (hb : Kernel.binOk op w y = true) {a b : BitVec w}
    (hy : ∀ k c, y = .int k c → b = BitVec.ofInt w c) :
    ∃ v, intBin w op fl (.bits w a) (.bits w b) = .ok v ∧
      (fl.nuw = false → fl.nsw = false → fl.exact = false → fl.disjoint = false →
        ∃ r, v = .bits w r) := by
  simp only [intBin, and_self, ↓reduceDIte, BitVec.cast_eq]
  cases op
  case add | sub | mul | and | or | xor =>
    exact ⟨_, rfl, fun h1 h2 _ h4 => by simp [h1, h2, h4]⟩
  all_goals
    cases y <;> simp only [Kernel.binOk, Bool.false_eq_true] at hb
    obtain rfl := hy _ _ rfl
    simp only [decide_eq_true_eq, Bool.and_eq_true, ne_eq] at hb
  case shl | lshr | ashr =>
    have hk : ¬ w ≤ (BitVec.ofInt w _).toNat := Nat.not_le.2 hb
    refine ⟨_, rfl, fun h1 h2 h3 _ => ?_⟩
    simp only [h1, h2, h3, Bool.false_and, Bool.or_false, ge_iff_le, decide_eq_true_eq]
    exact ⟨_, ite_eq_right hk⟩
  case udiv | urem =>
    refine ⟨_, ite_eq_right hb, fun _ _ h3 _ => ?_⟩
    simp only [h3, Bool.false_and, Bool.false_eq_true, ↓reduceIte]
    exact ⟨_, rfl⟩
  case sdiv | srem =>
    have hm : ¬ (a = BitVec.intMin w ∧ BitVec.ofInt w _ = BitVec.allOnes w) := fun h => hb.2 h.2
    refine ⟨_, (ite_eq_right hb.1).trans (ite_eq_right hm), fun _ _ h3 _ => ?_⟩
    simp only [h3, Bool.false_and, Bool.false_eq_true, ↓reduceIte]
    exact ⟨_, rfl⟩

/-- **An integer division by a word that is not 0 gives a value**, for every operation `op`
among `udiv`, `urem`, `sdiv` and `srem`, flags `fl`, width `w` and words `a`, `b` of width `w`
with `b` not 0 and, for `sdiv` and `srem`, `a` not the smallest word (`BitVec.intMin`): `intBin`
gives a value, a word of width `w` when none of the flags `nuw`, `nsw`, `exact` and `disjoint` is
set. -/
theorem Kernel.intBin_div {op : BinOp} {fl : IntFlags} {w : Nat} {a b : BitVec w}
    (hop : op = .udiv ∨ op = .urem ∨ op = .sdiv ∨ op = .srem) (hb : b ≠ 0)
    (ha : op = .sdiv ∨ op = .srem → a ≠ BitVec.intMin w) :
    ∃ v, intBin w op fl (.bits w a) (.bits w b) = .ok v ∧
      (fl.nuw = false → fl.nsw = false → fl.exact = false → fl.disjoint = false →
        ∃ r, v = .bits w r) := by
  simp only [intBin, and_self, ↓reduceDIte, BitVec.cast_eq]
  rcases hop with rfl | rfl | rfl | rfl
  · refine ⟨_, ite_eq_right hb, fun _ _ h3 _ => ?_⟩
    simp only [h3, Bool.false_and, Bool.false_eq_true, ↓reduceIte]
    exact ⟨_, rfl⟩
  · refine ⟨_, ite_eq_right hb, fun _ _ _ _ => ?_⟩
    simp only [Bool.false_eq_true, ↓reduceIte]
    exact ⟨_, rfl⟩
  · have hm : ¬ (a = BitVec.intMin w ∧ b = BitVec.allOnes w) := fun h => ha (.inl rfl) h.1
    refine ⟨_, (ite_eq_right hb).trans (ite_eq_right hm), fun _ _ h3 _ => ?_⟩
    simp only [h3, Bool.false_and, Bool.false_eq_true, ↓reduceIte]
    exact ⟨_, rfl⟩
  · have hm : ¬ (a = BitVec.intMin w ∧ b = BitVec.allOnes w) := fun h => ha (.inr rfl) h.1
    refine ⟨_, (ite_eq_right hb).trans (ite_eq_right hm), fun _ _ _ _ => ?_⟩
    simp only [Bool.false_eq_true, ↓reduceIte]
    exact ⟨_, rfl⟩

/-- A vector of lanes is no word. -/
theorem Kernel.vec_map_ne {m : Except Fault (List Val)} {w : Nat} {r : BitVec w} :
    (Val.vec <$> m) ≠ .ok (.bits w r) := by
  cases m <;> simp [Functor.map, Except.map]

/-- **An operation on pairs of lanes whose result is a word** is the operation on the operands
themselves (two vector operands give a vector or a fault). -/
theorem Kernel.lanes2_bits {f : Nat → Val → Val → Except Fault Val} {x y : Val} {w : Nat}
    {r : BitVec w} (h : lanes2 f x y = .ok (.bits w r)) : f 0 x y = .ok (.bits w r) := by
  unfold lanes2 at h
  split at h
  · split at h
    · exact absurd h Kernel.vec_map_ne
    · cases h
  · exact h

/-- **An integer operation of width `w` whose result is a word** had words of width `w` as its
operands, and is `intBits` on them. -/
theorem Kernel.intBin_bits {w : Nat} {op : BinOp} {fl : IntFlags} {x y : Val} {w' : Nat}
    {r : BitVec w'} (h : intBin w op fl x y = .ok (.bits w' r)) :
    ∃ a b : BitVec w, x = .bits w a ∧ y = .bits w b ∧ intBits op fl a b = .ok (.bits w' r) := by
  unfold intBin at h
  split at h
  · rename_i w₁ a w₂ b
    split at h
    · rename_i hw
      obtain ⟨rfl, rfl⟩ := hw
      simp only [BitVec.cast_eq] at h
      exact ⟨a, b, rfl, rfl, h⟩
    · cases h
  all_goals first
    | cases h
    | (split at h <;> cases h)

/-- **A `select` whose result is a word** had a word as its condition, and is the operand that
bit 0 of the condition picks. -/
theorem Kernel.selectV_bits {t : Ty} {c a b : Val} {w : Nat} {r : BitVec w}
    (h : selectV t c a b = .ok (.bits w r)) :
    ∃ (n : Nat) (y : BitVec n), c = .bits n y ∧ (if y.getLsbD 0 then a else b) = .bits w r := by
  unfold selectV at h
  split at h
  · split at h
    · exact absurd h Kernel.vec_map_ne
    · cases h
  · unfold selectV.pick at h
    split at h
    · exact ⟨_, _, rfl, Except.ok.inj h⟩
    · have h' : fill .poison t = .bits w r := Except.ok.inj h
      cases t <;> simp [fill] at h'
    · cases h
    · cases h

/-- **An `sdiv` whose result is a word** is at most its dividend in absolute value, read as
signed, for every flags and words `a`, `b` of width `w`: the smallest word divided by -1 faults,
and every other quotient is the integer one rounded toward 0 (`BitVec.toInt_sdiv_of_ne_or_ne`). -/
theorem Kernel.intBits_sdiv_natAbs {w : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat}
    {r : BitVec w'} (h : intBits .sdiv fl a b = .ok (.bits w' r)) :
    w' = w ∧ r.toInt.natAbs ≤ a.toInt.natAbs := by
  unfold intBits at h
  dsimp only at h
  split at h
  · cases h
  · split at h
    · cases h
    · rename_i hm
      cases hbad : (fl.exact && a.srem b != 0) <;> rw [hbad] at h <;>
        simp only [Bool.false_eq_true, ↓reduceIte, pure, Except.pure, Except.ok.injEq,
          Val.bits.injEq, reduceCtorEq] at h
      obtain ⟨rfl, h⟩ := h
      cases h
      refine ⟨rfl, ?_⟩
      have hne : a ≠ BitVec.intMin w ∨ b ≠ -1#w := by
        rw [BitVec.neg_one_eq_allOnes]
        by_cases ha : a = BitVec.intMin w
        · exact .inr fun hb => hm ⟨ha, hb⟩
        · exact .inl ha
      rw [BitVec.toInt_sdiv_of_ne_or_ne a b hne]
      exact Int.natAbs_tdiv_le_natAbs _ _

/-- **An `ashr` whose result is a word** is at most `2 ^ (w - 1 - k)` in absolute value, read as
signed, for every flags and words `a`, `b` of width `w` with `k` the number `b`: a shift by `w` or
more is `poison`, and the shift's integer is the floor division of `a`'s integer, at least
`-2 ^ (w - 1)` and below `2 ^ (w - 1)`, by `2 ^ k` (`BitVec.toInt_sshiftRight`,
`Int.shiftRight_eq_div_pow`). -/
theorem Kernel.intBits_ashr_natAbs {w : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat}
    {r : BitVec w'} (h : intBits .ashr fl a b = .ok (.bits w' r)) :
    w' = w ∧ r.toInt.natAbs ≤ 2 ^ (w - 1 - b.toNat) := by
  unfold intBits at h
  dsimp only at h
  by_cases hk : b.toNat ≥ w
  · simp [hk, pure, Except.pure] at h
  · simp only [hk, decide_false, Bool.false_or] at h
    cases hbad : (fl.exact && a.sshiftRight b.toNat <<< b.toNat != a) <;> rw [hbad] at h <;>
      simp only [Bool.false_eq_true, ↓reduceIte, pure, Except.pure, Except.ok.injEq,
        Val.bits.injEq, reduceCtorEq] at h
    obtain ⟨rfl, h⟩ := h
    cases h
    refine ⟨rfl, ?_⟩
    rw [BitVec.toInt_sshiftRight, Int.shiftRight_eq_div_pow]
    have h1 := BitVec.toInt_lt (x := a)
    have h2 := BitVec.le_toInt a
    have hp : (2 : Int) ^ (w - 1) =
        ((2 ^ (w - 1 - b.toNat) : Nat) : Int) * ((2 ^ b.toNat : Nat) : Int) := by
      push_cast; rw [← Int.pow_add]; congr 1; omega
    have hc : (0 : Int) < ((2 ^ b.toNat : Nat) : Int) := Int.natCast_pos.2 (Nat.two_pow_pos _)
    have hl : -((2 ^ (w - 1 - b.toNat) : Nat) : Int) ≤ a.toInt / ((2 ^ b.toNat : Nat) : Int) :=
      Int.le_ediv_of_mul_le hc (by rw [Int.neg_mul, ← hp]; exact h2)
    have hu : a.toInt / ((2 ^ b.toNat : Nat) : Int) < ((2 ^ (w - 1 - b.toNat) : Nat) : Int) :=
      Int.ediv_lt_of_lt_mul hc (by rw [← hp]; exact h1)
    omega

/-- **An `add` whose result is a word** has width `w`, and is at most the sum of its operands'
absolute values, read as signed, when that sum is below `2 ^ (w - 1)` (the integer sum does not
wrap), for every flags and words `a`, `b` of width `w`. -/
theorem Kernel.intBits_add_natAbs {w : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat}
    {r : BitVec w'} (h : intBits .add fl a b = .ok (.bits w' r)) :
    w' = w ∧ (a.toInt.natAbs + b.toInt.natAbs < 2 ^ (w - 1) →
      r.toInt.natAbs ≤ a.toInt.natAbs + b.toInt.natAbs) := by
  unfold intBits at h
  dsimp only at h
  cases hbad : (fl.nuw && decide (a.toNat + b.toNat ≥ 2 ^ w) ||
      fl.nsw && outS w (a.toInt + b.toInt)) <;> rw [hbad] at h <;>
    simp only [Bool.false_eq_true, ↓reduceIte, pure, Except.pure, Except.ok.injEq,
      Val.bits.injEq, reduceCtorEq] at h
  obtain ⟨rfl, h⟩ := h
  cases h
  refine ⟨rfl, fun hab => ?_⟩
  rw [BitVec.toInt_add]
  rcases Nat.eq_zero_or_pos w with rfl | hw
  · simp [BitVec.toInt_zero_length]
  have h2 : (2 : Nat) ^ w = 2 * 2 ^ (w - 1) := by
    rw [← Nat.pow_succ']; congr 1; omega
  rw [h2, Int.bmod_eq_of_le]
  all_goals
    generalize 2 ^ (w - 1) = N at hab ⊢
    push_cast
    omega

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

/-- **A mask of the bits a word may set**, for width `w`, at depth `d`, of an operand `v` of the
block heading `ctx`: a number whose set bits include every set bit of `v`'s value when that value
is a word of width `w` (`Kernel.bitsOf_sound`): a constant's own bits (its `w`-bit word); or (at a
positive depth) a special register's (`Kernel.sregOf` at `r` and dimension `a`) bits below the bit
length of `r.hi a - 1`, its largest value on a valid launch (`2 ^ 10 - 1` at `tid.x`,
`2 ^ 31 - 1` at `ctaid.x`); an `and`'s the `&&&` of its operands' masks at the depth below; an
`or`'s, with or without `disjoint`, their `|||`; a `shl`'s by a constant `k` below `w` its first
operand's mask shifted left by `k` and cut to its low `w` bits, the shift amount compared with `w`
before any shift (each a mask whatever the flags, a `poison` result being no word); every bit
below `w` (`2 ^ w - 1`) otherwise, a `shl` by `w` or more among them. The known bits
`Kernel.wordWith` reads an `or disjoint` with. -/
def Kernel.bitsOf (P : Program) (fn : Func) (fuel w : Nat) : Nat → List Summary → SVal → Nat
  | 0, _, v => match v with
    | .int _ c => (BitVec.ofInt w c).toNat
    | _ => 2 ^ w - 1
  | d + 1, ctx, v => match v with
    | .int _ c => (BitVec.ofInt w c).toNat
    | _ => match Kernel.sregOf P fn fuel ctx v with
      | some (r, a) => 2 ^ ((r.hi a - 1).log2 + 1) - 1
      | none => match Kernel.nodeOf fuel ctx v with
        | some (ctx₁, .bin .and _ _ a b) =>
          Kernel.bitsOf P fn fuel w d ctx₁ a &&& Kernel.bitsOf P fn fuel w d ctx₁ b
        | some (ctx₁, .bin .or _ _ a b) =>
          Kernel.bitsOf P fn fuel w d ctx₁ a ||| Kernel.bitsOf P fn fuel w d ctx₁ b
        | some (ctx₁, .bin .shl _ _ a (.int _ c)) =>
          if (BitVec.ofInt w c).toNat < w then
            (Kernel.bitsOf P fn fuel w d ctx₁ a <<< (BitVec.ofInt w c).toNat) % 2 ^ w
          else 2 ^ w - 1
        | _ => 2 ^ w - 1

/-- **The width of a defined word**, for the parameters `sc` of the footprint's scalars, the
integers `ia` of the path's start (register and width), whether held integer loads are read
(`ld`), at
depth `d`, of an operand `v` of the block heading `ctx`: `some w` when `v` is an integer constant
of width `w`, or (at a positive depth) the one-dimensional global index (`Kernel.isGidx`, width
64; computed in 32 bits, `Kernel.isGidx32`, with or without flags, width 32), the call of a special
register (`Kernel.sregOf`: `tid`, `ntid`, `ctaid` or `nctaid` at `x`, `y` or `z`, width 32), a
register no block of the path sets that is an integer parameter of width `w` in `sc` (a footprint
scalar, a word of its width by `Kernel.Foot.Pre`'s field `scalars`), a register no block of the
path sets that is no parameter, at the width `ia` lists it with (`List.lookup`: an integer the
caller proves the start holds, such as one computed on the path into a loop and read in the path
out), a `trunc` to `w` bits of a
defined word of more bits at the depth below, a `zext` or `sext` to `w` bits of one of fewer
(LangRef, "'trunc' Instruction", "'zext' Instruction", "'sext' Instruction", Arguments: a cast
of another width is no instruction), an integer operation with no flag at width
`w` on two defined words of width `w` at the depth below that `Kernel.binOkAt` accepts, or an
`or disjoint` of two such words whose masks at the depth below (`Kernel.bitsOf`) share no set bit
(LangRef, "'or' Instruction": `disjoint` makes it `poison` only where both operands have a one in
the same bit position), (width
1) an `icmp` at width `w'` of two defined words of width `w'` at the depth below, or a `select`
whose condition is a defined word of width 1 and whose two arms are defined words of width `w` at
the depth below (`selectV` picks an arm by the condition's bit 0), or, when `ld` holds, a held
integer load of width `w` (`Kernel.loadW`); `none` otherwise: an operand that may be `poison` or
`undef` (a parameter that is no scalar, a loaded value when `ld` is `false`, an operation with
flags but an `or disjoint` of operands with disjoint masks, a shift by a register) has none. -/
def Kernel.wordWithAt (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat)
    (ia : List (Nat × Nat)) (ld : Bool) : Nat → List Summary → SVal → Option Nat
  | 0, _, v => match v with
    | .int w _ => some w
    | _ => none
  | d + 1, ctx, v => match v with
    | .int w _ => some w
    | _ =>
      if Kernel.isGidx P fn fuel ctx v then some 64
      else if Kernel.isGidx32 P fn fuel ctx v then some 32
      else if (Kernel.sregOf P fn fuel ctx v).isSome then some 32
      else match Kernel.resolve fuel ctx v with
        | some (.inl r) => match Kernel.paramOf fn r with
          | some q => if sc.contains q then
              (match fn.params[q]? with
                | some ⟨.int w, _, _⟩ => some w
                | _ => none)
            else none
          | none => ia.lookup r
        | _ => match Kernel.nodeOf fuel ctx v with
          | some (ctx₁, .cast op w a) =>
            match Kernel.wordWithAt P fn fuel sc ia ld d ctx₁ a with
            | some w₁ =>
              if op = .trunc ∧ w < w₁ ∨ (op = .zext ∨ op = .sext) ∧ w₁ < w then some w
              else none
            | none => none
          | some (ctx₁, .bin op fl w a b) =>
            if fl.nuw = false ∧ fl.nsw = false ∧ fl.exact = false ∧
                (fl.disjoint = false ∨ op = .or ∧
                  Kernel.bitsOf P fn fuel w d ctx₁ a &&& Kernel.bitsOf P fn fuel w d ctx₁ b = 0) ∧
                Kernel.wordWithAt P fn fuel sc ia ld d ctx₁ a = some w ∧
                Kernel.wordWithAt P fn fuel sc ia ld d ctx₁ b = some w ∧
                Kernel.binOkAt P fn fuel ctx₁ op w a b = true then
              some w
            else none
          | some (ctx₁, .icmp _ w a b) =>
            if Kernel.wordWithAt P fn fuel sc ia ld d ctx₁ a = some w ∧
                Kernel.wordWithAt P fn fuel sc ia ld d ctx₁ b = some w then
              some 1
            else none
          | some (ctx₁, .select _ c a b) =>
            match Kernel.wordWithAt P fn fuel sc ia ld d ctx₁ a with
            | some w =>
              if Kernel.wordWithAt P fn fuel sc ia ld d ctx₁ c = some 1 ∧
                  Kernel.wordWithAt P fn fuel sc ia ld d ctx₁ b = some w then
                some w
              else none
            | none => none
          | _ => if ld then Kernel.loadW fn fuel ctx v else none

/-- **The width of a defined word, no register of the path's start read but parameters**:
`Kernel.wordWithAt` with no integer of the path's start, so a register no block of the path sets
is a word only when it is a footprint scalar. -/
def Kernel.wordWith (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ld : Bool) :
    Nat → List Summary → SVal → Option Nat :=
  Kernel.wordWithAt P fn fuel sc [] ld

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
the literal 1). `Kernel.footOf`'s launch test asks one thread when a written buffer with such an
extent has an access at its base on a path (`Kernel.footOf_one_written`). -/
def Kernel.unitExt : Kernel.Extent → Bool
  | .mul (.const 1) _ => true
  | _ => false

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

/-- **A guard's conjuncts**: a guard `g` (context, condition, value taken) whose condition
`Kernel.nodeOf` gives as a `select c, a, b` splits, when it is taken true and `b` is the `i1`
literal 0 (`select c, a, false`, the `and` of `c` and `a`), into `a` taken true and, when
`Kernel.nodeOf` gives `c` as an `icmp`, `c` taken true; when it is taken false and `a` is the `i1`
literal 1 (`select c, true, b`, the `or` of `c` and `b`), into `b` taken false and, when `c` is an
`icmp`, `c` taken false; each in the context of the `select`. A guard that `Kernel.nodeOf` gives as
a one-bit `and c, d` taken true, or a one-bit `or c, d` taken false, splits into `c` and `d` taken
at the guard's value, in the context of the operation. Any other guard gives none. -/
def Kernel.andParts (fuel : Nat) (g : List Summary × SVal × Bool) :
    List (List Summary × SVal × Bool) :=
  match Kernel.nodeOf fuel g.1 g.2.1 with
  | some (ctx₁, .select _ c a b) =>
    if (if g.2.2 then b == .int 1 0 else a == .int 1 1) = true then
      (match Kernel.nodeOf fuel ctx₁ c with
        | some (_, .icmp ..) => [(ctx₁, c, g.2.2)]
        | _ => []) ++ [(ctx₁, if g.2.2 then a else b, g.2.2)]
    else []
  | some (ctx₁, .bin op _ 1 c d) =>
    if (if g.2.2 then op == .and else op == .or) = true then
      [(ctx₁, c, g.2.2), (ctx₁, d, g.2.2)]
    else []
  | _ => []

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

/-- **The count and scalar of an index a guard bounds**, at the access's space `sp` and element
size `size`, of an index `idx` of the block heading `ctx`: the first guard of `gs` or conjunct of
one (`Kernel.guardParts`) that `Kernel.guardBound` reads at the index's key (`Kernel.indexKey`);
when none does and the index has no truncation, the first guard of `gs` that `Kernel.guardProd`
reads at that key, as the product of its word parameters (`Kernel.prodExt`) with no scalar; when
the count times the size passes
`Kernel.Extent.fits` in the space (a word parameter's count or a product always does; a literal's
only when its extent in bytes is below the sign bit of the space's pointers), the check
`Kernel.footOf` asks of every buffer's extent. A product with a truncation is not read: at a
truncation to `t` bits the index is the sign extension of the cell's low `t` bits, the cell
itself only below `2 ^ (t - 1)`, which a product up to `2 ^ t` does not give. -/
def Kernel.guardCnt (P : Program) (fn : Func) (fuel : Nat) (gs : List (List Summary × SVal × Bool))
    (sp size : Nat) (ctx : List Summary) (idx : SVal) :
    Option (Kernel.Extent × Option Kernel.FootScalar) := do
  let (k, tw) ← Kernel.indexKey P fn fuel ctx idx
  let (cnt, s) ← (match (Kernel.guardParts fuel gs).findSome?
      (Kernel.guardBound fn fuel tw k) with
    | some r => some r
    | none => if tw = none then
        (gs.findSome? (Kernel.guardProd fn fuel k)).map fun r => (Kernel.prodExt r.1, none)
      else none)
  guard ((Kernel.Extent.mul cnt (.const size)).fits P.layout sp = true)
  some (cnt, s)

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

/-- **The `noundef` integer parameters** of kernel `fn`: the positions `q` of its parameters of an
integer type with the attribute `noundef`. A launch passes each a word of its width (the start
checks the attribute, `withAttrs`, and the type, `Func.checkArgs`;
`Kernel.Foot.Pre.defArgs_regs`), so `Kernel.accOf` reads them as defined words at a bounded
read's index, and `Kernel.footOf`'s checks of conditions, obligations and stores with the
scalars' parameters. -/
def Kernel.defArgs (fn : Func) : List Nat :=
  (List.range fn.params.length).filter fun q => match fn.params[q]? with
    | some p => (p.ty matches .int _) && p.attrs.contains (.flag "noundef")
    | none => false

/-- **The `getelementptr` of an access**, the pointer checks `Kernel.accOf` and `Kernel.accLoop`
both make, for program `P`, kernel `fn`, fuel, the block heading `ctx`, and an access of type `t`
at alignment `al` through the operand `p`, a pointer of address space `sp`: when `al` is an
alignment `a`, `sp` is 0 (generic) or 1 (global) with 64-bit pointers (`Layout.ptr`), `p`'s node
(`Kernel.nodeOf`) is the `getelementptr` node of position `gpc` of block `glbl` on `base` at
`idx`, whose statement there (`Func.stmtAt`) is a one-index `getelementptr` of source type `src`
on a pointer of space `sp`, `t`'s width `size` (`Layout.stored`) is positive, `t` is a data type
(`Kernel.dataTy`), `src`'s size (`Layout.size`) is `size` and `a` divides `size`: the context
`ctx₁` of the node's operands, `glbl`, `gpc`, `base`, `idx`, `src`, `size` and `a`; `none`
otherwise. It reads neither the base nor the index: each reader reads them, the index's
definedness included. Its theorem is `Kernel.gepOf_some`. -/
def Kernel.gepOf (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (t : Ty) (sp : Nat)
    (al : Option Nat) (p : SVal) :
    Option (List Summary × Nat × Nat × SVal × SVal × Ty × Nat × Nat) := do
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
  some (ctx₁, glbl, gpc, base, idx, src, size, a)

/-- **What `Kernel.gepOf` checks**, for every program `P`, kernel `fn`, fuel, context `ctx`, type
`t`, space `sp`, alignment `al` and operand `p` that `Kernel.gepOf` reads as
`(ctx₁, glbl, gpc, base, idx, src, size, a)`: `al` is `some a`, `sp` is 0 or 1 with 64-bit
pointers, `p`'s node at `ctx` is the `getelementptr` node `SNode.gep glbl gpc base idx` of the
block heading `ctx₁`, the statement at position `gpc` of block `glbl` is a one-index
`getelementptr` of source type `src` on a pointer of space `sp`, `size` is `t`'s stored size,
which is positive, `t` is a data type, `src`'s size is `size` and `a` divides `t`'s stored
size. -/
theorem Kernel.gepOf_some {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary} {t : Ty}
    {sp : Nat} {al : Option Nat} {p : SVal} {ctx₁ : List Summary} {glbl gpc : Nat}
    {base idx : SVal} {src : Ty} {size a : Nat}
    (h : Kernel.gepOf P fn fuel ctx t sp al p = some (ctx₁, glbl, gpc, base, idx, src, size, a)) :
    al = some a ∧ (sp = 0 ∨ sp = 1) ∧ (P.layout.ptr sp).1 = 64 ∧
      Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
      (∃ res fl pv ix md,
        fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr sp) pv) [ix], md⟩) ∧
      size = P.layout.stored t ∧ 0 < P.layout.stored t ∧ Kernel.dataTy t = true ∧
      P.layout.size src = size ∧ P.layout.stored t % a = 0 := by
  unfold Kernel.gepOf at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.guard_eq_some'] at h
  obtain ⟨a', ha, -, hsp, nd, hnd, hm⟩ := h
  split at hm
  · split at hm
    · rename_i _ glbl' gpc' base' idx' hg _ res fl src' gsp pv ix md hst
      simp only [Option.bind_eq_some_iff, Option.guard_eq_some', Option.some.injEq,
        Prod.mk.injEq] at hm
      obtain ⟨-, rfl, -, h0, -, hdt, -, hsz, -, hal, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩ := hm
      have hn : Kernel.nodeOf fuel ctx p = some (nd.1, .gep glbl' gpc' base' idx') := by
        rw [hnd, ← hg]
      exact ⟨ha, hsp.1, hsp.2, hn, ⟨res, fl, pv, ix, md, hst⟩, rfl, h0, hdt, hsz, hal⟩
    · cases hm
  · cases hm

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
a defined word of 64 bits read with the `noundef` integer parameters and the held integer
loads (`Kernel.wordWith` at `Kernel.defArgs` with `ld`, `Kernel.loadW`) that `Kernel.idxUbMaps`
bounds by `B` at the maps `maps` along `gs`, the
buffer is read with extent `Kernel.idxCnt B` times the size (`B`'s term plus 1, under `B`'s
obligations), no partner and no scalar; a buffer read at two such indices takes their extent
only when the two are equal (`Kernel.addBuf`). `none` otherwise (a store at a bounded index
among them). The checks on the space, the type, the alignment and the `getelementptr` are
`Kernel.gepOf`'s. -/
def Kernel.accOf (P : Program) (fn : Func) (fuel : Nat) (maps : List (Nat × Kernel.Extent))
    (ctx : List Summary)
    (gs : List (List Summary × SVal × Bool)) (st inv : Bool) (t : Ty) (sp : Nat) (al : Option Nat)
    (p : SVal) : Option (Kernel.FootBuf × Option Kernel.FootScalar) := do
  let (ctx₁, _, _, base, idx, _, size, a) ← Kernel.gepOf P fn fuel ctx t sp al p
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
      guard (Kernel.wordWith P fn fuel (Kernel.defArgs fn) true 64 ctx₁ idx = some 64)
      let B ← Kernel.idxUbMaps P fn fuel maps gs 64 ctx₁ idx
      some (⟨i, .mul (Kernel.idxCnt B) (.const size), a, true, false, sp, inv, none⟩, none)

/-- **An effect's access**, for effect `e` of the block heading `ctx` with the conditions `gs`
taken before it: `some none` for a non-volatile `load` through a buffer parameter's copy inside
its type's layout, aligned there, through a generic pointer and with no `!noundef`
(`Kernel.copyLoad`; the start's copy, no buffer of the footprint), `some (some a)` for a `load`
or `store` that `Kernel.accOf` reads at the maps `maps`, at the space of its pointer, and `none`
for every other effect (an `alloca`, a lifetime marker, another access, a load of a copy at
another type than its own, misaligned in it, of another space or with `!noundef`). A buffer's
load is marked with `!invariant.load` when its metadata has the attachment. -/
def Kernel.effAcc (P : Program) (fn : Func) (fuel : Nat) (maps : List (Nat × Kernel.Extent))
    (ctx : List Summary)
    (gs : List (List Summary × SVal × Bool)) :
    SEff → Option (Option (Kernel.FootBuf × Option Kernel.FootScalar))
  | .load lbl pc p => match Kernel.resolve fuel ctx p with
    | some (.inl r) => match (Kernel.paramOf fn r).bind (fn.params[·]?), fn.stmtAt lbl pc with
      | some q, some ⟨_, .load false t (.mk (.ptr sp) _) al, md⟩ =>
        if Kernel.copyLoad P.layout q t sp al md then some none else none
      | _, _ => none
    | _ => match fn.stmtAt lbl pc with
      | some ⟨_, .load false t (.mk (.ptr sp) _) al, md⟩ =>
        (Kernel.accOf P fn fuel maps ctx gs false (md.any (·.1 == "invariant.load")) t sp al
          p).map some
      | _ => none
  | .store lbl pc _ p => match fn.stmtAt lbl pc with
    | some ⟨_, .store false ⟨t, _⟩ (.mk (.ptr sp) _) al, _⟩ =>
      (Kernel.accOf P fn fuel maps ctx gs true false t sp al p).map some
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
fuel, maps, the block heading `ctx` and the conditions `gs` taken before it: `Kernel.effAcc`'s, and
for an effect it reads as none, the access at the base (`Kernel.baseEff`) with no scalar. The
access `Kernel.pathAccs` reads of each effect. -/
def Kernel.effAt (P : Program) (fn : Func) (fuel : Nat) (maps : List (Nat × Kernel.Extent))
    (ctx : List Summary)
    (gs : List (List Summary × SVal × Bool)) (x : SEff) :
    Option (Option (Kernel.FootBuf × Option Kernel.FootScalar)) :=
  match Kernel.effAcc P fn fuel maps ctx gs x with
  | some o => some o
  | none => (Kernel.baseEff P fn fuel ctx x).map fun e => some (e, none)

/-- **Whether an effect is at the base of parameter `i`'s buffer**, for layout `l`, kernel `fn`,
fuel, the block heading `ctx` and parameter `i`: a `load` or `store` whose pointer
`Kernel.bufParam` reads as the base of `i`'s buffer. -/
def Kernel.effBase (l : Layout) (fn : Func) (fuel : Nat) (ctx : List Summary) (i : Nat) :
    SEff → Bool
  | .load _ _ p | .store _ _ _ p => Kernel.bufParam l fn fuel ctx p == some i
  | _ => false

/-- **Whether a path has an effect at the base of parameter `i`'s buffer**, for layout `l`,
kernel `fn`, fuel, parameter `i` and the summaries `pre` before the path (the latest first): some
effect of some block is, in the context of the block and those before it (`Kernel.effBase`). -/
def Kernel.pathBase (l : Layout) (fn : Func) (fuel : Nat) (i : Nat) :
    List Summary → List (Nat × List Cond × Summary) → Bool
  | _, [] => false
  | pre, (_, _, S) :: rest =>
    S.effs.any (Kernel.effBase l fn fuel (S :: pre) i) ||
      Kernel.pathBase l fn fuel i (S :: pre) rest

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
accesses at the maps `maps` (`Kernel.effAt`), in order; `none` if an effect is none that
`Kernel.effAt` reads, or a block before the last exits with `phi`s (`Exit.phi`: the registers
its successor's `phi`s set are not followed by `Kernel.chaseReg`, whose reading of a path,
`Kernel.chaseReg_lastWith`, asks for none; `Kernel.pathAccs_phi`). -/
def Kernel.pathAccs (P : Program) (fn : Func) (fuel : Nat) (maps : List (Nat × Kernel.Extent)) :
    List Summary → List (List Summary × SVal × Bool) → List (Nat × List Cond × Summary) →
      Option (List (Kernel.FootBuf × Option Kernel.FootScalar))
  | _, _, [] => some []
  | pre, gs, (_, _, S) :: rest =>
    if rest ≠ [] ∧ (S.exit matches .phi ..) then none else do
    let here ← S.effs.mapM (Kernel.effAt P fn fuel maps (S :: pre) gs)
    let gs' :=
      gs ++ ((Kernel.taken S.exit (rest.head?.map (·.1))).map fun c => (S :: pre, c)).toList
    let more ← Kernel.pathAccs P fn fuel maps (S :: pre) gs' rest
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
theorem Kernel.pathAccs_phi {P : Program} {fn : Func} {fuel : Nat}
    {maps : List (Nat × Kernel.Extent)} :
    ∀ {pre : List Summary} {gs : List (List Summary × SVal × Bool)}
      {ps : List (Nat × List Cond × Summary)}
        {accs : List (Kernel.FootBuf × Option Kernel.FootScalar)},
      Kernel.pathAccs P fn fuel maps pre gs ps = some accs →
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

/-- **Whether an `i1` operand is a defined comparison or constant**, for the parameters `sc` of
the footprint's scalars, of the block heading `ctx`: an integer `icmp` at width `w` of two
defined words of width `w` (`Kernel.wordWith`, at depth 8, held integer loads read; `icmpV`
faults on operands of other widths than each other), or a defined word of width 1 that
`Kernel.wordWith` reads at depth 8, held integer loads read (the constant `i1`, an `icmp` of
operands at the depth below, an operation with no flag that `Kernel.binOkAt` accepts on two such
words, as bitonic_global_step's `%39 = xor i1 %38, true` of `%38 = xor i1 %37, %23` or
repeat_interleave's `%41 = and i1 %31, %40` of `%40 = icmp ne i64 %39, 0`, a `select` of them, a
held `i1` load; `intBin` faults on operands of another width than the node's), whose value when
it has one is an `i1` word (`Kernel.condAtom_eval`; that it has one, under the footprint's
premises, is `Kernel.condAtom_val`). The parts of a condition `Kernel.condDef` reads. -/
def Kernel.condAtom (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ctx : List Summary)
    (c : SVal) : Bool :=
  (match Kernel.nodeOf fuel ctx c with
    | some (ctx₁, .icmp _ w a b) =>
      Kernel.wordWith P fn fuel sc true 8 ctx₁ a == some w &&
        Kernel.wordWith P fn fuel sc true 8 ctx₁ b == some w
    | _ => false) ||
  Kernel.wordWith P fn fuel sc true 8 ctx c == some 1

/-- **Whether a branch's condition is defined**, for the parameters `sc` of the footprint's
scalars, of the block heading `ctx`: one `Kernel.condAtom` reads (the constant `i1`, an
unconditional branch written as a condition, an `icmp` of two defined words of its width, or a
defined word of width 1), or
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
  | .select _ c a b | .selectR _ c a b => [c, a, b]
  | .insEltAt _ _ a e i => [a, e, i]
  | .fbinP _ _ _ _ a b pa pb =>
    [a, b] ++ (pa.toList.flatMap fun q => [q.1, q.2]) ++ pb.toList.flatMap fun q => [q.1, q.2]
  | .call .. | .flit .. | .globalAt .. | .constAt .. | .fresh .. => []
  | .loadAfter _ _ p es => p :: es.flatMap SEff.opnds
  | .gepN _ _ a is => a :: is
  | .icmpAfter _ _ a b es | .gepAfter _ _ a b es => a :: b :: es.flatMap SEff.opnds
  | .castAfter _ _ _ a es => a :: es.flatMap SEff.opnds
  | .gepNAfter _ _ a is es => a :: is ++ es.flatMap SEff.opnds
  | .callAt _ _ _ xs => xs.filterMap id

/-- **The operands `Kernel.total`'s induction reads**: both of a binary operation, an `icmp` and
a float operation (`fbin`, `fbinP`, without the `fmul contract` operand terms) and a minimum or
maximum (`minmax`), the base and the index of a `getelementptr`, the one of a cast, an
`extractvalue` and a `load`; none for every other node. They are among the node's operands (`Kernel.totalOps_sublist`, a sublist of
`SNode.opnds`). -/
def Kernel.totalOps : SNode → List SVal
  | .bin _ _ _ a b | .icmp _ _ a b | .fbin _ _ _ _ a b | .fbinP _ _ _ _ a b _ _
  | .minmax _ _ a b => [a, b]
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

/-- **Whether an operand is a float of type `ft`, for a word reader `wr`, the float casts flag `cv`
and the floats `acc` of the path's start**, for every kernel `fn` and fuel, at depth `d`, of the
block heading `ctx`: a
register of the path's start (`Kernel.resolve` gives `.inl r`: no block of the path before sets
it) that `acc` lists at `ft` (a loop's accumulator at its header, whose float the caller proves:
`Kernel.floatAt_val` premises it), a `load` of `ft` (the type of its statement in
`fn`) that its block's effects hold, a float constant of `ft` that `floatLit` gives, a `bitcast`
of an integer of `ft`'s width to `ft` (the node `SNode.castAt` of a statement `bitcast iw x to
ft`, `w` the bit width of `ft`'s format) whose operand `wr` reads as a word of width `w` (at depth
`d`, in the terms of the block heading the node's context), or (at a positive depth) a float
operation at `ft` other than `frem` with no flag but `contract` on two floats of `ft` at the
depth below, or, when `cv`, an `fpext` or `fptrunc` to `ft` of a float of its source type at the
depth below (`floatCast` gives a float of `ft` from a word of the source's width), or a `sitofp`
or `uitofp` of an integer of width `w` to `ft` whose operand `wr` reads as a word of width `w`
(`intToFloat` gives a float of `ft` from every word). A load at a data type from data bytes is a defined float (`Kernel.dataTy_load`); a
bitcast between two scalar types of one width keeps the bits (`bitcast_bits`); `floatBin` faults
on a flag `nsz`, `reassoc`, `arcp` or `afn`, on `frem` and on `undef`, and gives `poison` only
under `nnan` or `ninf` or on `poison`. `Kernel.floatR` is the reader with no such register,
`Kernel.floatV` the one with no word reader either (no `bitcast`), `Kernel.floatWith` the one
with `Kernel.wordR`. -/
def Kernel.floatAt (fn : Func) (fuel : Nat) (wr : Nat → List Summary → SVal → Option Nat)
    (cv : Bool) (acc : List (Nat × FloatTy)) : Nat → List Summary → FloatTy → SVal → Bool
  | d, ctx, ft, v => match Kernel.nodeOf fuel ctx v with
    | some (c, .load lbl pc p) =>
      (c.head?.any fun S => S.effs.contains (.load lbl pc p)) &&
        (match fn.stmtAt lbl pc with
          | some ⟨_, .load _ (.fp ft') _ _, _⟩ => decide (ft' = ft)
          | _ => false)
    | some (_, .flit ft' lit) => decide (ft' = ft) && (floatLit ft lit matches .ok _)
    | some (c, .castAt lbl pc _ a) => match fn.stmtAt lbl pc with
      | some ⟨_, .cast .bitcast (.mk (.int w) _) (.fp ft'), _⟩ =>
        decide (ft' = ft) && decide (w = ft.fmt.bitWidth) && wr d c a == some w
      | some ⟨_, .cast op (.mk (.fp s) _) (.fp ft'), _⟩ => match d with
        | 0 => false
        | d + 1 => cv && (op matches .fpext | .fptrunc) && decide (ft' = ft) &&
          Kernel.floatAt fn fuel wr cv acc d c s a
      | some ⟨_, .cast op (.mk (.int w) _) (.fp ft'), _⟩ =>
        cv && (op matches .sitofp | .uitofp) && decide (ft' = ft) && wr d c a == some w
      | _ => false
    | some (c, .fbin op fm ft' _ a b) | some (c, .fbinP op fm ft' _ a b _ _) => match d with
      | 0 => false
      | d + 1 => decide (ft' = ft) && op != .frem &&
        !(fm.nnan || fm.ninf || fm.nsz || fm.arcp || fm.reassoc || fm.afn) &&
        Kernel.floatAt fn fuel wr cv acc d c ft a && Kernel.floatAt fn fuel wr cv acc d c ft b
    | _ => match Kernel.resolve fuel ctx v with
      | some (.inl r) => acc.contains (r, ft)
      | _ => false

/-- **Whether an operand is a float of type `ft`, for a word reader `wr`**: `Kernel.floatAt` with
no float cast read and no register of the path's start read as a float. -/
def Kernel.floatR (fn : Func) (fuel : Nat) (wr : Nat → List Summary → SVal → Option Nat) :
    Nat → List Summary → FloatTy → SVal → Bool :=
  Kernel.floatAt fn fuel wr false []

/-- **Whether an operand is a float of type `ft`**, at depth `d`, of the block heading `ctx`: the
reader `Kernel.floatR` with no word reader, so a held `load` of `ft`, a float constant of `ft`
that `floatLit` gives, or (at a positive depth) a float operation at `ft` other than `frem` with
no flag but `contract` on two such floats at the depth below; no `bitcast`. -/
def Kernel.floatV (fn : Func) (fuel : Nat) : Nat → List Summary → FloatTy → SVal → Bool :=
  Kernel.floatR fn fuel fun _ _ _ => none

/-- **The width of a defined word, a constant through registers read, integers of the path's
start read**: the width `w` of an integer constant `.int w _` that the operand resolves to along
the path (`Kernel.resolve`; a register a `phi` sets on an edge to a constant, `Summary.edge`), and
otherwise the width `Kernel.wordWithAt` reads with the integers `ia` of the path's start and held
integer loads (`ld` true) at depth `d`. -/
def Kernel.wordRAt (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ia : List (Nat × Nat))
    (d : Nat) (ctx : List Summary) (a : SVal) : Option Nat :=
  match Kernel.resolve fuel ctx a with
  | some (.inr (_, .int w _)) => some w
  | _ => Kernel.wordWithAt P fn fuel sc ia true d ctx a

/-- **The width of a defined word, a constant through registers read**: `Kernel.wordRAt` with no
integer of the path's start, so the width `w` of an integer constant `.int w _` that the operand
resolves to along the path (`Kernel.resolve`; a register a `phi` sets on an edge to a constant,
`Summary.edge`), and otherwise the width `Kernel.wordWith` reads with held integer loads (`ld`
true) at depth `d`. -/
def Kernel.wordR (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (d : Nat)
    (ctx : List Summary) (a : SVal) : Option Nat :=
  Kernel.wordRAt P fn fuel sc [] d ctx a

/-- **Whether an operand is a float of type `ft`, bitcasts read**, for the parameters `sc` of the
footprint's scalars, at depth `d`, of the block heading `ctx`: the reader `Kernel.floatR` with the
word reader `Kernel.wordR`, so what `Kernel.floatV` reads (a held `load` of `ft`, a float constant
of `ft` that `floatLit` gives, a float operation at `ft` on two such floats at the depth below)
and a `bitcast` of an integer of `ft`'s width to `ft` whose operand is a defined word of that
width (`Kernel.wordR`, at depth `d`). -/
def Kernel.floatWith (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    Nat → List Summary → FloatTy → SVal → Bool :=
  Kernel.floatR fn fuel (Kernel.wordR P fn fuel sc)

/-- **Whether an operand is a bitcast of a float to a word of width `w`**, for the parameters `sc`
of the footprint's scalars, at depth `d`, of the block heading `ctx`: the node `SNode.castAt` of a
statement `bitcast ft x to iw` with `w` the bit width of `ft`'s format, whose operand is a float
of `ft` (`Kernel.floatWith`, at depth `d`). -/
def Kernel.castFW (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (d : Nat)
    (ctx : List Summary) (w : Nat) (x : SVal) : Bool :=
  match Kernel.nodeOf fuel ctx x with
  | some (c, .castAt lbl pc _ a) => match fn.stmtAt lbl pc with
    | some ⟨_, .cast .bitcast (.mk (.fp ft) _) (.int w'), _⟩ =>
      decide (w' = w) && decide (ft.fmt.bitWidth = w) && Kernel.floatWith P fn fuel sc d c ft a
    | _ => false
  | _ => false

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
(`Kernel.wordW`, at depth 8) that `Kernel.binOkAt` accepts (no division by a word that may be 0);
an `icmp` at width `w` of two defined words of width `w`; a `trunc`, `zext` or `sext` of a
defined word; a signed or unsigned minimum or maximum (`SNode.minmax`, `intMinMax`) of two defined
words of one width; the call of a special register at any dimension (`Kernel.sregOf`);
a `getelementptr` node `j` of its block that an effect of that block (a `load` or a `store`)
has as its pointer, compared in that block's terms (`Kernel.resolve` gives `.node j`; the effect's
pointer is then an access `Kernel.accOf` reads, at a `getelementptr` statement of `fn`), a
`load` that is one of its block's effects (`Kernel.pathAccs` reads every effect of a path and
bounds each access's offset), of a struct only through a copy in the path's first block
(`Kernel.copyAt`; `Kernel.Foot.ElemAt.load_ro` gives a buffer's element, `Kernel.copyLoad_start`
a copy's); an `extractvalue` at index 0 of such a copy's `load` of a struct with a first field;
a float operation that `Kernel.floatWith` reads, at depth
8; a float constant that `floatLit` gives; a constant of its operand's type (`Kernel.constAt`);
a `bitcast` to a float that `Kernel.floatWith` reads or to a word that `Kernel.castFW` reads, at
depth 8;
or a `select` whose condition `Kernel.condAtom` reads (an `i1` word, so `selectV` picks an arm:
no fault on `undef`, no `poison`) and each of whose arms is a defined word (`Kernel.wordW`, at
depth 8) or one `Kernel.condAtom` reads. Every other node, and an operand that is no node, is
refused. -/
def Kernel.total (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ctx : List Summary)
    (x : SVal) : Bool :=
  match Kernel.nodeOf fuel ctx x with
  | some (c, .bin op _ w a b) => Kernel.wordW P fn fuel sc 8 c a == some w &&
    Kernel.wordW P fn fuel sc 8 c b == some w && Kernel.binOkAt P fn fuel c op w a b
  | some (c, .icmp _ w a b) =>
    Kernel.wordW P fn fuel sc 8 c a == some w && Kernel.wordW P fn fuel sc 8 c b == some w
  | some (c, .cast op _ a) =>
    (op == .trunc || op == .zext || op == .sext) && (Kernel.wordW P fn fuel sc 8 c a).isSome
  | some (c, .minmax _ _ a b) => (Kernel.wordW P fn fuel sc 8 c a).isSome &&
    Kernel.wordW P fn fuel sc 8 c a == Kernel.wordW P fn fuel sc 8 c b
  | some (_, .call _ _) => (Kernel.sregOf P fn fuel ctx x).isSome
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
    Kernel.floatWith P fn fuel sc 8 ctx ft x
  | some (_, .castAt lbl pc _ _) => match fn.stmtAt lbl pc with
    | some ⟨_, .cast .bitcast _ (.fp ft), _⟩ => Kernel.floatWith P fn fuel sc 8 ctx ft x
    | some ⟨_, .cast .bitcast _ (.int w), _⟩ => Kernel.castFW P fn fuel sc 8 ctx w x
    | _ => false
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
`poison` meet) when `x` is an integer constant, `null`, a word `Kernel.wordR` reads (an integer
constant `x` resolves to along the path, such as a register a `phi` sets on an edge to a
constant, or a word `Kernel.wordWith` reads with held integer loads; at depth 64, the depth
`Kernel.accOf` reads a load's index at), a node that
evaluates without a fault (`Kernel.total`) or a `getelementptr` on a buffer's base at a word
(`Kernel.gepOk`); a branch's condition (`Cond.bool x`, a word) that `Kernel.condDef` reads as an
`i1` word; and the run of the block's effects succeeding (`Cond.mem es`, `es` the block's effects,
whose accesses `Kernel.pathAccs` reads). -/
def Kernel.oblOk (P : Program) (fn : Func) (fuel : Nat) (sc bs : List Nat) (ctx : List Summary)
    (effs : List SEff) : Cond → Bool
  | .ok x => (x matches .int _ _) || (x matches .null) ||
    (Kernel.wordR P fn fuel sc 64 ctx x).isSome || Kernel.total P fn fuel sc ctx x ||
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
footprint's scalars, the float casts flag `cv`, the floats `acc` and the integers `ia` of the
path's start, of the operand `x` of the block heading `ctx`: a defined word of `t`'s width for an
integer type (`Kernel.wordWithAt` at `ia`, at depth 12, held integer loads read, or a bitcast of
a float of that width, `Kernel.castFW`, at depth 8), a float of `t` for a float type
(`Kernel.floatAt` with the word reader `Kernel.wordRAt` at `ia`, `cv` and `acc`, at depth 12),
or a `zeroinitializer` constant of `t` itself whose zero encodes at `t` (`Kernel.zeroAt`);
neither `poison` nor `undef`, nor a value that may be either, nor a constant of another type. -/
def Kernel.defVIn (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (cv : Bool)
    (acc : List (Nat × FloatTy)) (ia : List (Nat × Nat)) (ctx : List Summary) (t : Ty)
    (x : SVal) : Bool :=
  (match t with
    | .int w => Kernel.wordWithAt P fn fuel sc ia true 12 ctx x == some w ||
      Kernel.castFW P fn fuel sc 8 ctx w x
    | .fp ft => Kernel.floatAt fn fuel (Kernel.wordRAt P fn fuel sc ia) cv acc 12 ctx ft x
    | _ => false) ||
  match Kernel.nodeOf fuel ctx x with
  | some (_, .constAt lbl pc i) => Kernel.zeroAt P fn t lbl pc i
  | _ => false

/-- **Whether a stored value of type `t` is defined at `t`, floats of the path's start read**:
`Kernel.defVIn` with no integer of the path's start. -/
def Kernel.defVAt (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (cv : Bool)
    (acc : List (Nat × FloatTy)) (ctx : List Summary) (t : Ty) (x : SVal) : Bool :=
  Kernel.defVIn P fn fuel sc cv acc [] ctx t x

/-- **Whether a stored value of type `t` is defined at `t`**: `Kernel.defVAt` with no float cast
read and no register of the path's start read as a float. -/
def Kernel.defV (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ctx : List Summary)
    (t : Ty) (x : SVal) : Bool :=
  Kernel.defVAt P fn fuel sc false [] ctx t x

/-- **Whether every store of a path stores a defined value**, for the parameters `sc` of the
footprint's scalars, the float casts flag `cv`, the floats `acc` (`Kernel.floatAt`) and the
integers `ia` (`Kernel.wordWithAt`) of the path's start and the summaries
`pre` of the blocks before (the latest first): each `store` effect of each block, of the value
`x` at the type `t` of its statement, has `x` defined in the block (`Kernel.defVIn`), so the
bytes it writes are bytes of data. -/
def Kernel.pathStoresIn (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (cv : Bool)
    (acc : List (Nat × FloatTy)) (ia : List (Nat × Nat)) :
    List Summary → List (Nat × List Cond × Summary) → Bool
  | _, [] => true
  | pre, (_, _, S) :: rest => S.effs.all (fun
      | .store lbl pc x _ => match fn.stmtAt lbl pc with
        | some ⟨_, .store _ ⟨t, _⟩ _ _, _⟩ => Kernel.defVIn P fn fuel sc cv acc ia (S :: pre) t x
        | _ => false
      | _ => true) &&
    Kernel.pathStoresIn P fn fuel sc cv acc ia (S :: pre) rest

/-- **Whether every store of a path stores a defined value, floats of the path's start read**:
`Kernel.pathStoresIn` with no integer of the path's start (`Kernel.defVAt` at each store). -/
def Kernel.pathStoresAt (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (cv : Bool)
    (acc : List (Nat × FloatTy)) : List Summary → List (Nat × List Cond × Summary) → Bool :=
  Kernel.pathStoresIn P fn fuel sc cv acc []

/-- **Whether every store of a path stores a defined value**: `Kernel.pathStoresAt` with no float
cast read and no register of the path's start read as a float (`Kernel.defV` at each store). -/
def Kernel.pathStores (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    List Summary → List (Nat × List Cond × Summary) → Bool :=
  Kernel.pathStoresAt P fn fuel sc false []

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

/-- **The operand of an integer cast**: of a `trunc`, `zext` or `sext`, its operand; of any other
node, none. A cast evaluates on a word and faults on `undef` (`intCast`), the argument of an
integer parameter that is no footprint scalar or word (`Kernel.Foot.Pre`'s field `typed` lets it
pass), so a cast of a parameter makes it a word (`Kernel.bitWords`), whether a later node reads the
cast or not: the block runs every node, and a node no effect, condition or store reads may
fault. -/
def Kernel.castArgs : SNode → List SVal
  | .cast .trunc _ a | .cast .zext _ a | .cast .sext _ a => [a]
  | _ => []

/-- **The word parameters a path's nodes read**, at the operands `args` of a node
(`Kernel.bitArgs`, `Kernel.castArgs`), for the summaries `pre` of the blocks before (the latest
first): of each block, the parameters of each node's operands (`Kernel.bitOpnd`), in the block's
context, and their widths. -/
def Kernel.bitParamsAt (args : SNode → List SVal) (fn : Func) (fuel : Nat) :
    List Summary → List (Nat × List Cond × Summary) → List (Nat × Nat)
  | _, [] => []
  | pre, (_, _, S) :: rest =>
    S.nodes.flatMap (fun nd => (args nd).filterMap (Kernel.bitOpnd fn fuel (S :: pre))) ++
      Kernel.bitParamsAt args fn fuel (S :: pre) rest

/-- **A footprint's bitwise and cast parameters**, for the scalars `s₀` its accesses give: each
word parameter `q` of width `w` that a `xor` or `and` node of a path reads, then each one a
`trunc`, `zext` or `sext` node reads (`Kernel.bitParamsAt`), that is no scalar of `s₀`, with its
width, without repeats. `Kernel.wordW` reads the register of each as a word, so that the `ok`
obligation of such a node holds and a branch on a comparison of it is defined: those that are a
buffer's partner are scalars (`Kernel.bitScalars`), and the rest that are no scalar the
footprint's words (`Kernel.Foot.words`, `Kernel.footWith`). -/
def Kernel.bitWords (fn : Func) (paths : List (List (Nat × List Cond × Summary)))
    (s₀ : List Kernel.FootScalar) : List (Nat × Nat) :=
  ((paths.flatMap fun p => Kernel.bitParamsAt Kernel.bitArgs fn (p.length + 1) [] p) ++
      paths.flatMap fun p => Kernel.bitParamsAt Kernel.castArgs fn (p.length + 1) [] p).eraseDups
    |>.filter fun qw => !s₀.any (·.param == qw.1)

/-- **The scalars of a footprint's bitwise partners**, for the scalars `s₀` its accesses give and
its buffers `bufs`: each parameter `q` of width `w` of `Kernel.bitWords` that is a buffer's
partner (`Kernel.FootBuf.xor`), as the scalar `q` of width `w` with bound `2 ^ (w - 1)` (its
argument a word below its sign bit, `Kernel.Foot.Pre`'s field `scalars`), in that order. A
partner's cell `i ^ q` is below a count only with `q` below the sign bit
(`Kernel.footOf_bound`, MojoProof/Kernels/FootRun.lean); a bitwise parameter that is no partner
is a word with no bound (`Kernel.Foot.words`). -/
def Kernel.bitScalars (fn : Func) (paths : List (List (Nat × List Cond × Summary)))
    (s₀ : List Kernel.FootScalar) (bufs : List Kernel.FootBuf) : List Kernel.FootScalar :=
  ((Kernel.bitWords fn paths s₀).filter fun qw => bufs.any (·.xor == some qw.1)).map fun qw =>
    ⟨qw.1, qw.2, 2 ^ (qw.2 - 1)⟩

/-- **The scalars of a footprint's product counts**, for its buffers `bufs` and the scalars `s₁`
before them: each product factor `q` of the buffers (`Kernel.bufFactors`, the parameters of a
buffer's extent that is a product times a literal: a word parameter's or a literal's count, or
`Kernel.idxCnt`'s, has none, so only the extents `Kernel.guardCnt` gives at a product guard name
one, the factors `Kernel.Foot.factors` reads at the footprint) that is no
scalar of `s₁` and is an integer parameter of a width `w`, as the scalar `q` of width `w` with
bound `2 ^ (w - 1)` (its argument a word below its sign bit, `Kernel.Foot.Pre`'s field
`scalars`), without repeats. `Kernel.wordWith` reads the register of a
scalar as a word, so that a branch on the comparison of the global index with the product is
defined. -/
def Kernel.prodScalars (fn : Func) (bufs : List Kernel.FootBuf) (s₁ : List Kernel.FootScalar) :
    List Kernel.FootScalar :=
  ((Kernel.bufFactors bufs).eraseDups.filter fun q => !s₁.any (·.param == q)).filterMap fun q =>
    match fn.params[q]?.map Param.ty with
    | some (Ty.int w) => some ⟨q, w, 2 ^ (w - 1)⟩
    | _ => none

/-- **The footprint of a kernel's loop-free paths at maps**, computed from their summaries, for
every program `P`, function `fn`, maps `maps` (each a buffer parameter with a term, the bound of
its words that `Kernel.idxUbMaps` reads its `i32` loads below) and list of paths: every
parameter of `fn` has at most one `byval` attribute, and only a pointer of the generic space has
one (`Kernel.byvalOne`), a literal stride (`Kernel.fnStride`) is below `2 ^ 31` (at or above it
no launch passes the index test, `Kernel.idxTest`), and the type of every first `byval`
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
parameter of width `w` that a `xor`, `and` or integer cast node reads, that is no count and that
is a buffer's partner, below `2 ^ (w - 1)` (`Kernel.bitScalars`), then each parameter of width `w`
of a product count that is neither, below `2 ^ (w - 1)` (`Kernel.prodScalars`); the words are the
other parameters such a node reads that are no scalar, each with its width and no bound
(`Kernel.bitWords`); the launch test is `Kernel.launchOf P fn`
(`Kernel.idxTest`:
at most `C` threads a block and `grid.x * C < 2 ^ 31` for a kernel with a literal stride `C`,
otherwise at most `2 ^ 31` threads for a kernel that computes the global index in 32 bits; the
one-dimensional shape, `Kernel.oneD`, `Launch.valid` and `fn`'s launch check), and one thread when a
written buffer whose extent is one element has an access at its base on a path
(`Kernel.pathBase`, `Kernel.unitExt`, `Kernel.footOf_one_written`): a buffer accessed at its base
has that extent, so a written one asks one thread, and every thread may read a read-only one. No
buffer a path loads with `!invariant.load` is written (`Kernel.footOf_inv`), and every branch of
every path is on a condition `Kernel.condDef` accepts (`Kernel.pathConds`, `Kernel.footOf_conds`),
every obligation of every block, each its summary records (`Summary.obls`) whatever the path's
conditions are and each of the conditions of its entry in the path, is one it reads as holding
(`Kernel.pathObls`, at the parameters of the scalars, the words and the `noundef` integer ones,
`Kernel.defArgs`, and of the buffers) and every store stores a defined value
(`Kernel.pathStores`, `Kernel.footOf_obls`); each buffer's extent, a bounded read's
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
def Kernel.footWith (P : Program) (fn : Func) (maps : List (Nat × Kernel.Extent))
    (paths : List (List (Nat × List Cond × Summary))) : Option Kernel.Foot :=
  if !fn.params.all Kernel.byvalOne || !fn.byvalPlaced P.layout (fn.params.map fun _ => .undef) ||
      !(Kernel.fnStride fn).all (fun C => decide (C < 2 ^ 31))
  then none else
  match paths.mapM fun p => Kernel.pathAccs P fn (p.length + 1) maps [] [] p with
  | none => none
  | some accs =>
    match accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] with
    | none => none
    | some bufs =>
      if !(bufs.all fun e => !e.writes || Kernel.guardExt e.extent) ||
          !(bufs.all fun e => e.extent.fits P.layout e.space) then none else
      let s₀ := (accs.flatten.filterMap (·.2)).eraseDups
      let s₁ := s₀ ++ Kernel.bitScalars fn paths s₀ bufs
      let scalars := s₁ ++ Kernel.prodScalars fn bufs s₁
      let words := (Kernel.bitWords fn paths s₀).filter fun qw => !scalars.any (·.param == qw.1)
      let sc := scalars.map (·.param) ++ words.map (·.1) ++ Kernel.defArgs fn
      if (bufs.all fun e => e.xor.all fun q => scalars.any (·.param == q)) &&
          (bufs.all fun e => !(e.inv && e.writes)) &&
          (scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) &&
          (paths.all fun p => Kernel.pathConds P fn (p.length + 1) sc [] p) &&
          paths.all fun p => Kernel.pathObls P fn (p.length + 1) sc (bufs.map (·.param)) [] p &&
            Kernel.pathStores P fn (p.length + 1) sc [] p then
        some { bufs, scalars, maps, words,
               launch := fun L =>
                 (!(bufs.any fun e => e.writes && Kernel.unitExt e.extent &&
                     paths.any fun p => Kernel.pathBase P.layout fn (p.length + 1) e.param [] p) ||
                   volume L.grid * volume L.block == 1) && Kernel.launchOf P fn L }
      else none

/-- **The buffers a map may bound the words of**, for program `P`, kernel `fn` and a list of
paths: without repeats, in order of first occurrence, each parameter `q` through whose pointer
`Kernel.gepBuf` reads the pointer of a load node of a block of a path, in the context of that
block and those before it at the path's length plus 1 as fuel, when the node's statement loads an
`i32` (`Kernel.intLoadW`). The buffers `Kernel.footMaps` tries as maps. -/
def Kernel.mapBufs (P : Program) (fn : Func) (paths : List (List (Nat × List Cond × Summary))) :
    List Nat :=
  (paths.flatMap fun p => (List.range p.length).flatMap fun j =>
    match ((p.take (j + 1)).map (·.2.2)).reverse with
    | [] => []
    | ctx@(S :: _) => S.nodes.filterMap fun
      | .load lbl pc v =>
        if Kernel.intLoadW fn lbl pc = some 32 then Kernel.gepBuf P.layout fn (p.length + 1) ctx v
        else none
      | _ => none).eraseDups

/-- The least `w`-bit word below `bound` that every `range` attribute of `attrs` admits, read as
`withAttrs` reads one (`x` is in `range(t lo, hi)` when `(x - lo) mod 2 ^ w < (hi - lo) mod 2 ^ w`);
`none` if there is none. It tries 0 and each range's low end mod `2 ^ w`: each range admits one
interval of words or two, each starting at 0 or at its low end, and so does the bound, so the
least word of their intersection, if any, is one of these. -/
def leastIn (w bound : Nat) (attrs : List Attr) : Option Nat :=
  let ok (x : Nat) : Bool := decide (x < bound) && attrs.all fun
    | .range _ lo hi => decide (((x : Int) - lo) % (2 ^ w : Int) < (hi - lo) % (2 ^ w : Int))
    | _ => true
  let lows := attrs.filterMap fun | .range _ lo _ => some (lo % (2 ^ w : Int)).toNat | _ => none
  (0 :: lows).foldl (fun acc x => if ok x && acc.all (x < ·) then some x else acc) none

/-- **The witness's word of integer parameter `i`** of width `w` with the attributes `attrs`, at
footprint `F`: the least word below `i`'s scalar's bound (`2 ^ w` if `i` is no scalar of `F`, as
at a word of `F`, `Kernel.Foot.words`, whose argument may be any word of its width) that all of
`attrs`' `range` attributes accept at once (`leastIn`), above 0 when a map of `F` has `i`'s word as
extent (`.word i`; `range(1, 0)` admits every word but 0, and adds 1 to try): a map's block holds
the word 0 in each cell, which is below the map's extent (`Kernel.mapOk`) exactly when that extent
is above 0. `none` if there is none. The one test of the witness's integers: `footWitness`
(MojoProof/Kernels/FootCmd.lean) gives it as `i`'s argument, and `Kernel.footOf` takes a map only
when its parameter has one (`Kernel.Foot.mapWit`). -/
def _root_.MojoProof.Sem.Kernel.Foot.witWord (F : Kernel.Foot) (w i : Nat) (attrs : List Attr) :
    Option Nat :=
  MojoProof.Sym.leastIn w (((F.scalars.find? (·.param == i)).map (·.bound)).getD (2 ^ w))
    (if F.maps.any (·.2 == .word i) then .range (.int w) 1 0 :: attrs else attrs)

/-- **Whether the witness has a word for a map's extent**, at footprint `F` of kernel `fn`: at
`.word i`, `i` is an integer parameter of `fn` with a witness word (`Kernel.Foot.witWord`, above 0
when a map of `F` has that extent); every other extent passes (`Kernel.footMaps` gives none). -/
def _root_.MojoProof.Sem.Kernel.Foot.mapWit (F : Kernel.Foot) (fn : Func) : Kernel.Extent → Bool
  | .word i => fn.params[i]?.any fun r => match r.ty with
    | .int w => (F.witWord w i r.attrs).isSome
    | _ => false
  | _ => true

/-- **The maps `Kernel.footOf` tries**, for program `P`, kernel `fn` and a list of paths, in
order: no map (`[]`) first, then, for each buffer `q` of `Kernel.mapBufs` in its order and each
integer parameter `i` of `fn` in order of position, the one map `[(q, .word i)]` (each word of
`q`'s buffer below the unsigned value of argument `i`). `Kernel.footOf` takes a map only when the
witness has a word above 0 for its parameter at the footprint (`Kernel.Foot.mapWit`), so a
parameter whose `range`s allow only 0 does not take the place of a later parameter at which the
witness exists. -/
def Kernel.footMaps (P : Program) (fn : Func) (paths : List (List (Nat × List Cond × Summary))) :
    List (List (Nat × Kernel.Extent)) :=
  [] :: (Kernel.mapBufs P fn paths).flatMap fun q =>
    ((List.range fn.params.length).filter fun i =>
        fn.params[i]?.any fun r => r.ty matches .int _).map fun i => [(q, .word i)]

/-- **The footprint of a kernel's loop-free paths**, for every program `P`, function `fn` and list
of paths: the first footprint `F` that `Kernel.footWith P fn maps paths` gives at the maps `maps` of
`Kernel.footMaps P fn paths`, tried in its order (no map first, then each one map of a buffer an
`i32` load node reads through a `getelementptr`, `Kernel.mapBufs`, at each integer parameter),
each of whose maps is the parameter of a buffer of `F` that `F` reads and does not write and has an
extent the witness has a word for at `F` (`Kernel.Foot.mapWit`: above 0, below its parameter's
scalar's bound and in all of its `range` attributes at once, so neither a parameter whose ranges
allow only 0 nor a scalar of bound 1 or less is a map's extent); `none` when there is no such
footprint. At no map it is `Kernel.footWith`'s
footprint when that is some (`Kernel.footOf_nil`); the footprint is `Kernel.footWith`'s at its own
maps (`Kernel.footOf_with`), each a buffer it reads and does not write (`Kernel.footOf_maps_ro`). A
map changes only the bound `Kernel.idxUbMaps` gives a read's index (`Kernel.accOf`), and
`Kernel.accOf` asks that index to be a defined word, its integer loads read (`Kernel.wordWith`): an
index that adds a map's loaded entry is bounded at the map (MojoProofTest/RepeatRead.lean, `riAccs`
at the map), as is a load-free index under a guard whose bound reads a map's entry
(`Kernel.idxGuard`, `Kernel.mapBnd`; MojoProofTest/FootMap.lean, the map `[(0, .word 2)]`). -/
def Kernel.footOf (P : Program) (fn : Func) (paths : List (List (Nat × List Cond × Summary))) :
    Option Kernel.Foot :=
  (Kernel.footMaps P fn paths).findSome? fun maps =>
    (Kernel.footWith P fn maps paths).bind fun F =>
      if (F.maps.all fun T => F.bufs.any fun e => e.param == T.1 && e.reads && !e.writes) &&
          F.maps.all fun T => F.mapWit fn T.2 then some F
      else none

/-- **`Kernel.footWith`'s footprint has its maps**, for every program `P`, kernel `fn`, maps
`maps`, list of paths and footprint `F` that `Kernel.footWith P fn maps paths` gives:
`F.maps = maps`. -/
theorem Kernel.footWith_maps {P : Program} {fn : Func} {maps : List (Nat × Kernel.Extent)}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footWith P fn maps paths = some F) : F.maps = maps := by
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
      · cases hF
        rfl
      · cases hF

/-- **A footprint is `Kernel.footWith`'s at its maps, each a buffer it reads and does not write**,
for every program `P`, kernel `fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths`
gives: `Kernel.footWith P fn F.maps paths = some F`, and for each map of `F` some buffer of `F` has
its parameter and is read and not written. -/
theorem Kernel.footOf_pick {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) :
    Kernel.footWith P fn F.maps paths = some F ∧
      (F.maps.all fun T => F.bufs.any fun e => e.param == T.1 && e.reads && !e.writes) = true := by
  unfold Kernel.footOf at hF
  obtain ⟨maps, -, h⟩ := List.exists_of_findSome?_eq_some hF
  cases hW : Kernel.footWith P fn maps paths with
  | none => rw [hW] at h; cases h
  | some F' =>
    rw [hW] at h
    change (if _ then some F' else none) = some F at h
    split at h
    · rename_i hg
      cases h
      rw [Bool.and_eq_true] at hg
      exact ⟨by rw [Kernel.footWith_maps hW]; exact hW, hg.1⟩
    · cases h

/-- **A footprint is `Kernel.footWith`'s at its maps**, for every program `P`, kernel `fn`, list of
paths and footprint `F` that `Kernel.footOf P fn paths` gives:
`Kernel.footWith P fn F.maps paths = some F`. -/
theorem Kernel.footOf_with {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) : Kernel.footWith P fn F.maps paths = some F :=
  (Kernel.footOf_pick hF).1

/-- **A footprint's maps are buffers it reads and does not write**, for every program `P`, kernel
`fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: for each map `(i, T)`
of `F`, a buffer of `F` has parameter `i`, is read and is not written (the premise `hro` of
`Kernel.Foot.load_maps`). -/
theorem Kernel.footOf_maps_ro {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) :
    ∀ i T, (i, T) ∈ F.maps → ∃ e ∈ F.bufs, e.param = i ∧ e.reads = true ∧ e.writes = false := by
  intro i T hiT
  have h := List.all_eq_true.1 (Kernel.footOf_pick hF).2 _ hiT
  obtain ⟨e, he, h⟩ := List.any_eq_true.1 h
  simp only [Bool.and_eq_true, beq_iff_eq, Bool.not_eq_true'] at h
  exact ⟨e, he, h.1.1, h.1.2, h.2⟩

/-- **At no map, `Kernel.footOf` is `Kernel.footWith`**, for every program `P`, kernel `fn`, list
of paths and footprint `F` that `Kernel.footWith P fn [] paths` gives: `Kernel.footOf P fn paths`
gives `F` (no map is tried first, `Kernel.footMaps`). -/
theorem Kernel.footOf_nil {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (h : Kernel.footWith P fn [] paths = some F) : Kernel.footOf P fn paths = some F := by
  have hm := Kernel.footWith_maps h
  rw [Kernel.footOf, Kernel.footMaps, List.findSome?_cons]
  simp [h, hm]

/-- **What a footprint is made of, at its maps**, for every program `P`, kernel `fn`, list of
paths and footprint `F` that `Kernel.footOf P fn paths` gives: the paths' accesses `accs` at `F`'s
maps (`Kernel.pathAccs` at `F.maps`), whose buffers joined (`Kernel.addBuf`) are `F`'s buffers
and whose scalars without repeats, then the scalars of the paths' bitwise parameters
(`Kernel.bitScalars`, the partners among them), then those of the buffers' product counts
(`Kernel.prodScalars`), are `F`'s; `F`'s launch test is `Kernel.launchOf P fn`, at one thread when
a written buffer whose extent is one element (`Kernel.unitExt`) has an effect at its base on a
path (`Kernel.pathBase`); no buffer of `F` is both loaded with `!invariant.load` and written; every
branch of every path is on a defined condition (`Kernel.pathConds`) for the parameters of `F`'s
scalars, each a parameter with no `byval` attribute, of its words and the `noundef` integer
parameters (`Kernel.defArgs`); and `F`'s words are the paths' bitwise parameters
(`Kernel.bitWords`) that are no scalar of `F`. At no map it is `Kernel.footOf_some`. -/
theorem Kernel.footOf_parts {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) :
    ∃ accs, (paths.mapM fun p => Kernel.pathAccs P fn (p.length + 1) F.maps [] [] p) = some accs ∧
      accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] = some F.bufs ∧
      F.scalars = (accs.flatten.filterMap (·.2)).eraseDups ++
          Kernel.bitScalars fn paths (accs.flatten.filterMap (·.2)).eraseDups F.bufs ++
        Kernel.prodScalars fn F.bufs ((accs.flatten.filterMap (·.2)).eraseDups ++
          Kernel.bitScalars fn paths (accs.flatten.filterMap (·.2)).eraseDups F.bufs) ∧
      F.launch = (fun L =>
        (!(F.bufs.any fun e => e.writes && Kernel.unitExt e.extent &&
            paths.any fun p => Kernel.pathBase P.layout fn (p.length + 1) e.param [] p) ||
          volume L.grid * volume L.block == 1) && Kernel.launchOf P fn L) ∧
      (F.bufs.all fun e => !(e.inv && e.writes)) = true ∧
      (paths.all fun p =>
        Kernel.pathConds P fn (p.length + 1)
          (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn) [] p) = true ∧
      (F.scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) = true ∧
      F.words = (Kernel.bitWords fn paths (accs.flatten.filterMap (·.2)).eraseDups).filter
        fun qw => !F.scalars.any (·.param == qw.1) := by
  obtain ⟨maps, hF⟩ : ∃ maps, Kernel.footWith P fn maps paths = some F := ⟨_, Kernel.footOf_with hF⟩
  unfold Kernel.footWith at hF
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
        exact ⟨accs, h1, h2, rfl, rfl, hg.1.1.1.2, hg.1.2, hg.1.1.2, rfl⟩
      · cases hF

/-- **What a footprint with no map is made of**, for every program `P`, kernel `fn`, list of paths
and footprint `F` that `Kernel.footOf P fn paths` gives and that has no map (`F.maps = []`):
`Kernel.footOf_parts` at no map, the paths' accesses `accs` at no map (`Kernel.pathAccs` at `[]`),
whose buffers joined (`Kernel.addBuf`) are `F`'s buffers and whose scalars without repeats, then
the scalars of the paths' bitwise parameters (`Kernel.bitScalars`, the partners among them), then
those of the buffers' product counts (`Kernel.prodScalars`), are `F`'s; `F`'s launch test is
`Kernel.launchOf P fn`, at one thread when a written buffer whose extent is one element
(`Kernel.unitExt`) has an effect at its base on a path (`Kernel.pathBase`); no buffer of `F` is
both loaded with `!invariant.load` and written; every branch of every path is on a defined
condition (`Kernel.pathConds`) for the parameters of `F`'s scalars, each a parameter with no
`byval` attribute, of its words and the `noundef` integer parameters (`Kernel.defArgs`); and `F`'s
words are the paths' bitwise parameters (`Kernel.bitWords`) that are no scalar of `F`. At a
footprint with a map the paths' accesses at no map may fail (MojoProofTest/FootMap.lean). -/
theorem Kernel.footOf_some {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) (hm : F.maps = []) :
    ∃ accs, (paths.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] [] p) = some accs ∧
      accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] = some F.bufs ∧
      F.scalars = (accs.flatten.filterMap (·.2)).eraseDups ++
          Kernel.bitScalars fn paths (accs.flatten.filterMap (·.2)).eraseDups F.bufs ++
        Kernel.prodScalars fn F.bufs ((accs.flatten.filterMap (·.2)).eraseDups ++
          Kernel.bitScalars fn paths (accs.flatten.filterMap (·.2)).eraseDups F.bufs) ∧
      F.launch = (fun L =>
        (!(F.bufs.any fun e => e.writes && Kernel.unitExt e.extent &&
            paths.any fun p => Kernel.pathBase P.layout fn (p.length + 1) e.param [] p) ||
          volume L.grid * volume L.block == 1) && Kernel.launchOf P fn L) ∧
      (F.bufs.all fun e => !(e.inv && e.writes)) = true ∧
      (paths.all fun p =>
        Kernel.pathConds P fn (p.length + 1)
          (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn) [] p) = true ∧
      (F.scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) = true ∧
      F.words = (Kernel.bitWords fn paths (accs.flatten.filterMap (·.2)).eraseDups).filter
        fun qw => !F.scalars.any (·.param == qw.1) := by
  have h := Kernel.footOf_parts hF
  rw [hm] at h
  exact h

/-- **A footprint's scalars are parameters with no `byval`**, for every program `P`, kernel `fn`,
list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: the parameter of each
scalar of `F` exists and has no `byval` attribute (`Param.byval?`), so the start installs the
caller's argument in its register (`Kernel.launchArgs_kept`) rather than a pointer to a copy of
it. -/
theorem Kernel.footOf_scalar {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {s : Kernel.FootScalar} (hs : s ∈ F.scalars) :
    ∃ p, fn.params[s.param]? = some p ∧ p.byval? = none := by
  obtain ⟨-, -, -, -, -, -, -, hb, -⟩ := Kernel.footOf_parts hF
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
  rw [(Kernel.footOf_parts hF).choose_spec.2.2.2.1, Bool.and_eq_true] at hL
  exact hL.2

/-- **A footprint with an effect at the base of a written buffer of one element is launched with
one thread**: for every program `P`, kernel `fn`, list of paths, footprint `F` that
`Kernel.footOf P fn paths` gives, launch `L` of `F`'s launch test, path `p` of the list and
buffer `e` of `F` that is written, whose extent is one element (`Kernel.unitExt`) and that `p`
has an effect at the base of (`Kernel.pathBase` at `footOf`'s fuel and `e`'s parameter), the
launch has one thread. A buffer accessed at its base has that extent (`Kernel.baseAcc`;
`Kernel.addBuf` joins accesses at one extent only), so one written by any access asks one
thread: every thread that took the path would access the base's element 0. `Kernel.pathBase`
reads the path's effects and not its conditions, so one `load` or `store` at such a buffer's base
on any path of the list makes the launch test ask one thread, whether or not the launch takes
that path. A read-only buffer read at its base, and a written buffer of one element accessed at
no base (an index under the guard `i < 1`), ask none. -/
theorem Kernel.footOf_one_written {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    {p : List (Nat × List Cond × Summary)} (hp : p ∈ paths) {e : Kernel.FootBuf}
    (he : e ∈ F.bufs) (hw : e.writes = true) (hu : Kernel.unitExt e.extent = true)
    (hb : Kernel.pathBase P.layout fn (p.length + 1) e.param [] p = true) :
    volume L.grid * volume L.block = 1 := by
  rw [(Kernel.footOf_parts hF).choose_spec.2.2.2.1, Bool.and_eq_true] at hL
  have hw' : (F.bufs.any fun e => e.writes && Kernel.unitExt e.extent &&
      paths.any fun p => Kernel.pathBase P.layout fn (p.length + 1) e.param [] p) = true :=
    List.any_eq_true.2 ⟨e, he, by
      simp only [hw, hu, Bool.true_and]; exact List.any_eq_true.2 ⟨p, hp, hb⟩⟩
  simpa [hw'] using hL.1

/-- **With no access at the base of a written buffer of one element, the footprint's launch test
is `Kernel.launchOf`**: for every program `P`, kernel `fn`, list of paths, footprint `F` that
`Kernel.footOf P fn paths` gives, each of whose written buffers of one element
(`Kernel.unitExt`) no path has an effect at the base of (`Kernel.pathBase` at `footOf`'s fuel and
the buffer's parameter is `false` on each), and launch `L`, `F.launch L` is
`Kernel.launchOf P fn L`: the one-thread test asks nothing then. The equality
`Kernel.footOf_launch` stated before the one-thread test; with such a buffer the launch test may
ask one thread, and only the implication `Kernel.footOf_launch` holds. -/
theorem Kernel.footOf_launch_eq {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F)
    (hb : ∀ e ∈ F.bufs, e.writes = true → Kernel.unitExt e.extent = true →
      (paths.any fun p => Kernel.pathBase P.layout fn (p.length + 1) e.param [] p) = false)
    (L : Launch) : F.launch L = Kernel.launchOf P fn L := by
  rw [(Kernel.footOf_parts hF).choose_spec.2.2.2.1]
  have h0 : (F.bufs.any fun e => e.writes && Kernel.unitExt e.extent &&
      paths.any fun p => Kernel.pathBase P.layout fn (p.length + 1) e.param [] p) = false := by
    rw [List.any_eq_false]
    intro e he
    by_cases hw : e.writes = true
    · by_cases hu : Kernel.unitExt e.extent = true
      · simp [hw, hu, hb e he hw hu]
      · simp [hu]
    · simp [hw]
  simp [h0]

/-- **A footprint's paths exit without `phi`s before their last block**: for every program `P`,
kernel `fn`, list of paths, footprint that `Kernel.footOf P fn paths` gives and path `p` of the
list, no block of `p` but the last exits with `phi`s (`Exit.phi`, `Kernel.pathAccs_phi`): the
premise of `Kernel.isGidx_eval` and `Kernel.indexKey_eval` on the blocks of `p` before the
last. -/
theorem Kernel.footOf_phi {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {p : List (Nat × List Cond × Summary)}
    (hp : p ∈ paths) : ∀ b ∈ p.dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e := by
  obtain ⟨accs, h1, -⟩ := Kernel.footOf_parts hF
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
    (ch : Nat → Nat) (oracle : Nat → Nat → Nat) (hfn : P.entry fn.name = some fn := by mojo_entry)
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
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
