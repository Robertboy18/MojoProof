import MojoProof.Kernels.FootOff
import MojoProofTest.DagChain

/-!
# vadd_b1024.ll's literal offsets

The instances of MojoProof/Kernels/FootOff.lean (which holds for every kernel) at
tests/triton/vadd_b1024.ll, whose block of 128 threads (`"nvvm.reqntid"="128"`) computes 1024
elements, eight a thread:

* the step of its offsets is 128 (`Kernel.offStep` at the stride 1024 and the launch check's
  bound 128), and `Kernel.offOf` reads its entry's `%11` to `%19` with the offsets 0, 128, ...,
  768, 0 and 896: `%12` to `%17` are `or disjoint %11, 128 j`, `%18` is `or disjoint %9, %8` (the
  index with the unmasked `tid.x` first) and `%19` is `or %18, 896` (no `disjoint`);
* the index of each of its 24 accesses (the loads of `x` and `y` and the store of `out`, each at
  `sext %(11 + j)` for `j < 7` and at `sext %19`) is read, on the block's path from the entry
  (`blockPath`), at the offset `128 j`;
* each access block has one predecessor, which ends in a `br i1` on a register whose true side
  is the access block (the route's per-block paths, docs/proofs/dag.md);
* at mutants of `%12` the reader refuses an offset with a bit of `tid.x` (64), one that reaches the
  next block's cells (1024, 960) and a negative one, and takes `add %11, 128`; each mutant passes
  module validation (`Module.check`: the `add` mutants drop `disjoint`, which LangRef's `add`
  does not admit);
* the key and offset of each access's index (`Kernel.offKey`), each the key of the operand its own
  guard compares with the count `%3`;
* the race step's premise `Kernel.Foot.Excl` at its threads' cells at the eight offsets, at its
  launch of one block of 128 threads (`Kernel.Foot.Excl.of_off`), and two threads sharing a cell
  at the offset 64, which is no multiple of the step;
* the same premise at the eight offsets with no partner and at the cell and any partner at the
  offset 0 (`Kernel.Foot.Excl.of_offPair`), the latter at `Kernel.pairIx` itself
  (`Kernel.offPair_zero`).

Two kernels from text show the reader's restrictions: at the stride 6 and
`"nvvm.reqntid"="2"` the reader takes the `add` of the index and 2, which shares a bit with the
cell of block 1 (so the `add` is not an `or`); at the stride 3 with no bound on the block the
step is 4, above the stride, and the reader refuses the index itself.
-/

namespace MojoProofTest.DagOff

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Triton MojoProofTest.Dag
  MojoProofTest.DagWitness MojoProofTest.DagChain

-- the step: the least power of two at least the bound on `tid.x`, the stride or the launch
-- check's bound on the block, whichever is less
#guard Kernel.offStep 1024 (Kernel.blockCap vadd1024.prog.module vadd1024.fn_0) == 128 &&
  Kernel.offStep 1024 none == 1024 && Kernel.offStep 1024 (some 100) == 128 &&
  Kernel.offStep 1024 (some 256) == 256

-- the entry's `%11` to `%19` and their offsets; `%11` and `%18` are the index itself, in either
-- order of its operands (`Kernel.isBase32`), and only `%11` is the one `Kernel.isGidx32` reads
#guard (List.range' 11 9).map (fun r => ((sumAt 6).regs.lookup r).bind
    (Kernel.offOf vadd1024.prog vadd1024.fn_0 50 [sumAt 6])) ==
  [some 0, some 128, some 256, some 384, some 512, some 640, some 768, some 0, some 896]
#guard (List.range' 11 9).map (fun r => ((sumAt 6).regs.lookup r).map
    (Kernel.isBase32 vadd1024.prog vadd1024.fn_0 50 [sumAt 6])) ==
  [true, false, false, false, false, false, false, true, false].map some

/-- The offsets `Kernel.offOf` reads at the accesses of vadd_b1024.ll's block labelled `u`, each
on the block's path from the entry (`blockPath`): for each `load` or `store` among its effects,
the offset of the operand whose `sext` is the index of the access's `getelementptr`, `none` when
the reader refuses it or the pointer is no such `getelementptr`. -/
def offsAt (u : Nat) : List (Option Nat) :=
  let ctx := ((blockPath u).map (·.2.2)).reverse
  (sumAt u).effs.filterMap fun e =>
    let idx : SVal → Option Nat := fun p => match Kernel.nodeOf 50 ctx p with
      | some (c₁, .gep _ _ _ i) => match Kernel.nodeOf 50 c₁ i with
        | some (c₂, .cast .sext 64 a) => Kernel.offOf vadd1024.prog vadd1024.fn_0 50 c₂ a
        | _ => none
      | _ => none
    match e with
    | .load _ _ p => some (idx p)
    | .store _ _ _ p => some (idx p)
    | _ => none

-- the 24 blocks with an access, in the order of their labels: the loads of `x`, the loads of
-- `y` and the stores of `out`, each at the offsets 0, 128, ..., 896, one access a block
#guard (vadd1024.fn_0.blocks.toList.filter fun b => !(sumAt b.label).effs.isEmpty).map
    (offsAt ·.label) ==
  (List.range 3).flatMap fun _ => (List.range 8).map fun j => [some (128 * j)]

/-- The keys and offsets `Kernel.offKey` reads at the accesses of vadd_b1024.ll's block labelled
`u`, each on the block's path from the entry (`blockPath`), and whether a guard the path takes
before the block (`Kernel.guardsTo`) compares the key with the count `%3`, the word parameter 3 of
32 bits (`Kernel.guardCount`): for each `load` or `store` among its effects, the offset and that
test at the index of the access's `getelementptr`, `none` when the reader refuses it or the pointer
is no such `getelementptr`. -/
def keysAt (u : Nat) : List (Option (Nat × Bool)) :=
  let ctx := ((blockPath u).map (·.2.2)).reverse
  let gs := Kernel.guardsTo [] [] u (blockPath u).dropLast
  (sumAt u).effs.filterMap fun e =>
    let idx : SVal → Option (Nat × Bool) := fun p => match Kernel.nodeOf 50 ctx p with
      | some (c₁, .gep _ _ _ i) =>
        (Kernel.offKey vadd1024.prog vadd1024.fn_0 50 c₁ i).map fun (k, c) =>
          (c, gs.any fun g => Kernel.guardCount vadd1024.fn_0 50 k g == some (3, 32))
      | _ => none
    match e with
    | .load _ _ p => some (idx p)
    | .store _ _ _ p => some (idx p)
    | _ => none

-- the 24 accesses' indices, keyed with their offsets: each guarded by its own compare with `%3`
-- (`icmp slt %(11 + j), %3`, and `icmp slt %19, %3` for the last), as the guard's reader matches
#guard (vadd1024.fn_0.blocks.toList.filter fun b => !(sumAt b.label).effs.isEmpty).map
    (keysAt ·.label) ==
  (List.range 3).flatMap fun _ => (List.range 8).map fun j => [some (128 * j, true)]

/-- The predecessors of vadd_b1024.ll's block labelled `u`, each with its terminator. -/
def predsOf (u : Nat) : List (Nat × Term) :=
  (vadd1024.fn_0.blocks.toList.filter fun b => vadd1024.fn_0.succs b.label |>.contains u).map
    fun b => (b.label, b.term)

-- the route's per-block paths (docs/proofs/dag.md, step 2): each of the 24 access blocks has one
-- predecessor, which ends in a `br i1` on a register taken to the access block on its true side
#guard (vadd1024.fn_0.blocks.toList.filter fun b => !(sumAt b.label).effs.isEmpty).all fun b =>
  match predsOf b.label with
  | [(_, .condBr (.loc _) t _)] => t == b.label
  | _ => false

/-- vadd_b1024.ll's kernel with the entry's `%12 = or disjoint %11, 128` made the instruction
`op` of `%11` and the literal `c`, with the same flags at `or` and none at any other `op`
(LangRef's `add` does not admit `disjoint`). -/
def offFn (op : BinOp) (c : Int) : Func :=
  { vadd1024.fn_0 with blocks := vadd1024.fn_0.blocks.modify 0 fun b =>
      { b with stmts := b.stmts.map fun s => match s.res, s.inst with
          | some 12, .bin .or fl t a _ =>
            { s with inst := .bin op (if op == .or then fl else {}) t a (.int c) }
          | _, _ => s } }

/-- vadd_b1024.ll's program with `offFn op c` for its kernel. -/
def offProg (op : BinOp) (c : Int) : Program :=
  { vadd1024.prog with module := { vadd1024.prog.module with
      funcs := vadd1024.prog.module.funcs.map fun f =>
        if f.name == vadd1024.fn_0.name then offFn op c else f } }

/-- The offset `Kernel.offOf` reads at `%12` of the entry of `offFn op c`, on the block checker's
summary of the entry block 6. -/
def offMut (op : BinOp) (c : Int) : Option Nat :=
  let S := (summarizeAt false (offProg op c) (offFn op c) 6 (phiCount (offFn op c) 6)
    (fun σ tm => σ.exitAt (offFn op c) 6 tm)).getD default
  (S.regs.lookup 12).bind (Kernel.offOf (offProg op c) (offFn op c) 50 [S])

-- the mutant at the original's `or` and 128 is read as the original; at 64 the literal has bit 6
-- of `tid.x` (a block of 128), at 1024 bit 10 of the shifted block index, at 960 both bit 6 and
-- a sum past the block's 1024 cells, at -128 it is negative: each refused; `add %11, 128` is read
-- (the sum without a carry), `add %11, 1024` is not (the next block's first cell)
#guard offMut .or 128 == some 128 && offMut .or 64 == none && offMut .or 1024 == none &&
  offMut .or 960 == none && offMut .or (-128) == none && offMut .add 128 == some 128 &&
  offMut .add 1024 == none

-- every mutant passes module validation; `add` with `disjoint` (the flag `or disjoint %11, 128`
-- carries) does not
#guard [(BinOp.or, 128), (.or, 64), (.or, 1024), (.or, 960), (.or, -128), (.add, 128),
    (.add, 1024)].all fun (op, c) => (Module.check (offProg op c).module "").toBool
#guard (BinOp.add.flagsBad { disjoint := true }).isSome &&
  (BinOp.or.flagsBad { disjoint := true }).isNone

/-! The race step's premise at the eight offsets. -/

/-- **vadd_b1024.ll's threads share no element of a written buffer at its eight offsets**, a test
of `Kernel.Foot.Excl.of_off` at one launch (one block of 128 threads, `D = 128`, `C = 1024`), for
every footprint `F`: the cells of the kernel's threads at the offsets 0, 128, ..., 896 of every
buffer meet `Kernel.Foot.Excl`. -/
theorem excl_vadd1024 (F : Kernel.Foot) : Kernel.Foot.Excl F
    (Kernel.offIx (fun _ => Kernel.cellOf vadd1024.fn_0 (launch2 1 1 128 1))
      fun _ c => c ∈ (List.range 8).map (128 * ·)) :=
  Kernel.Foot.Excl.of_off (C := 1024) (D := 128) (by decide +kernel) (by decide) (by decide)
    fun _ _ _ c hc => by
    simp only [List.mem_map, List.mem_range] at hc
    obtain ⟨j, hj, rfl⟩ := hc
    exact ⟨Nat.dvd_mul_right 128 j, by omega⟩

-- at the offset 64, no multiple of the step 128, thread 0's cell plus 64 is thread 64's cell
#guard Kernel.cellOf vadd1024.fn_0 (launch2 1 1 128 1) 0 + 64 ==
  Kernel.cellOf vadd1024.fn_0 (launch2 1 1 128 1) 64 + 0

-- vadd_b1024.ll's threads share no element of a written buffer at its eight offsets, with
-- partners at the offset 0 alone, a test of `Kernel.Foot.Excl.of_offPair` at one launch (one block
-- of 128 threads, `D = 128`, `C = 1024`), for every footprint `F`: at no partner the cells at the
-- offsets 0, 128, ..., 896 (as `excl_vadd1024`, through `Kernel.offPair_none`), and at the cells
-- with any partners `x` and the one offset 0 the elements `Kernel.pairIx` gives (through
-- `Kernel.offPair_zero`) meet `Kernel.Foot.Excl`.
example (F : Kernel.Foot) (x : Kernel.FootBuf → Option Nat) :
    Kernel.Foot.Excl F
        (Kernel.offPair (fun _ => Kernel.cellOf vadd1024.fn_0 (launch2 1 1 128 1)) (fun _ => none)
          fun _ c => c ∈ (List.range 8).map (128 * ·)) ∧
      Kernel.Foot.Excl F
        (Kernel.pairIx (fun _ => Kernel.cellOf vadd1024.fn_0 (launch2 1 1 128 1)) x) := by
  refine ⟨Kernel.Foot.Excl.of_offPair (C := 1024) (D := 128) (by decide +kernel) (by decide)
    (by decide) (fun _ _ _ c hc => ?_) (fun _ _ _ _ h => by cases h), fun e he hw t t' j h₁ h₂ =>
    Kernel.Foot.Excl.of_offPair (C := 1024) (D := 128) (offs := fun _ c => c = 0) (x := x)
      (by decide +kernel) (by decide) (by decide)
      (fun _ _ _ c hc => by subst hc; exact ⟨Nat.dvd_zero 128, by omega⟩)
      (fun _ _ _ _ _ _ hc => hc) e he hw t t' j
      (Kernel.offPair_zero h₁) (Kernel.offPair_zero h₂)⟩
  simp only [List.mem_map, List.mem_range] at hc
  obtain ⟨j, hj, rfl⟩ := hc
  exact ⟨Nat.dvd_mul_right 128 j, by omega⟩

-- at the one offset 0 the elements are the cell alone, as `Kernel.pairIx` at a buffer with no
-- partner
example (f : Kernel.FootBuf → Nat → Nat) (e : Kernel.FootBuf) (t j : Nat) :
    Kernel.offIx f (fun _ c => c = 0) e t j ↔ j = f e t := by
  simp [Kernel.offIx]

/-! Two kernels from text and the reader's restrictions. -/

/-- A kernel `@k(ptr addrspace(1) %0)` whose entry computes `%4 = mul i32 %2, C` of `ctaid.x`
(`%2`), `%5 = add i32 %4, %3` with `tid.x` (`%3`) and `%6 = add i32 %5, c`, with the attribute
group `#0 = attrs`, after NVPTX's first layout line, and its program (`importBytes`; `none` if it
is refused). -/
def textProg (C c : Nat) (attrs : String) : Option Program :=
  (importBytes (Target.nvptx.layoutLine ++
    s!"define ptx_kernel void @k(ptr addrspace(1) %0) #0 \{\n  \
    %2 = tail call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n  \
    %3 = tail call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n  \
    %4 = mul i32 %2, {C}\n  %5 = add i32 %4, %3\n  %6 = add i32 %5, {c}\n  ret void\n}\n\
    declare i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n\
    declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    attributes #0 = \{ {attrs} }\n").toUTF8).toOption

/-- The kernel of `textProg C c attrs`, the block checker's summary of its entry, and what
`Kernel.offOf` reads at the entry's register `r`. -/
def textOff (C c : Nat) (attrs : String) (r : Nat) : Option (Option Nat) :=
  (textProg C c attrs).bind fun P => (P.module.funcs.find? (!·.blocks.isEmpty)).bind fun fn =>
    (fn.blocks[0]?).map fun b =>
      let S := (summarizeAt false P fn b.label (phiCount fn b.label)
        (fun σ tm => σ.exitAt fn b.label tm)).getD default
      (S.regs.lookup r).bind (Kernel.offOf P fn 50 [S])

-- at the stride 6 and `"nvvm.reqntid"="2"` (step 2) the reader takes `add %5, 2`: block 1's cell
-- 6 shares bit 1 with 2, so the sum 8 is not the `or` 6; the `add` is the sum
#guard Kernel.offStep 6 (some 2) == 2 && textOff 6 2 "\"nvvm.reqntid\"=\"2\"" 6 == some (some 2) &&
  textOff 6 2 "\"nvvm.reqntid\"=\"2\"" 5 == some (some 0) && 6 &&& 2 == 2 && 6 + 2 != 6 ||| 2
-- at the stride 3 and no bound on the block the step is 4, above the stride, and no offset meets
-- `c + 4 ≤ 3`: the reader refuses the index itself (`%5`, which `Kernel.isBase32` reads)
#guard Kernel.offStep 3 none == 4 && textOff 3 0 "nounwind" 5 == some none &&
  textOff 3 0 "nounwind" 6 == some none

end MojoProofTest.DagOff
