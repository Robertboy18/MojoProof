import MojoProofTest.WarpVote
import MojoProof.LLVM.Import
import MojoProof.Sym.Checker
import MojoProof.Sym.Info

/-!
# A `volatile` load or store in the block checker

`Stmt.checkMd` (MojoProof/Sem/Thread.lean) passes a non-atomic `volatile` `load` or `store`, and
`exec` runs it as the plain access (TRUST T57, docs/TRUST.md); a `volatile` `atomicrmw` stays
unsupported. The block checker's statement case (MojoProof/Sym/Checker.lean) ignores the flag,
so a block whose only refusal was a `volatile` access now passes it, and its first refusal (if
any) moves to a later statement. The volatile bucket at revision 61b139dc of
tmp/s176m/sweep/attempts.tsv (788 rows: `store volatile iN`, `load volatile iN` and
`load volatile <N x bfloat>`) was each refused at such a statement.

These tests run the block checker (`summarizeAt` with the `alloca` flag off and `fmul contract`
on, from after the block's `phi`s, as the sweep's walk mode does; `refusalAt` for the statement it
refuses at): at ep_combine_wait's `%37` (`load volatile i64`; tests/sweep/483e1348/), and at the
entry block of a hand kernel with a `store volatile i32` and a `load volatile <4 x bfloat>` (the
other two kinds); each line the block, the positions of its volatile statements, and `passes` or
the statement refused. The refused twin: ep_combine_wait with its volatile loads made
`load atomic volatile … monotonic`, which the importer refuses (`Module.expandAtomic`), as it did
before T57. The run-level twins, a volatile `atomicrmw` unsupported and a volatile load and store
as the plain access, are in MojoProofTest/Eval.lean. Each line is a fact of one block of one
program, by evaluation.
-/

namespace MojoProofTest.Volatile

open MojoProof MojoProof.LLVM MojoProof.Sym

/-- The positions of the `volatile` loads and stores of block `b`. -/
def volAt (b : LLVM.Block) : List Nat :=
  (List.range b.stmts.size).filter fun j => match b.stmts[j]?.map Stmt.inst with
    | some (.load true ..) | some (.store true ..) => true
    | _ => false

/-- The block checker at the block of local name `blk` of the kernel of `P`: the volatile
statements' positions, and `passes` or where it refuses. -/
def report (P : Program) (blk : String) : String :=
  match P.module.funcs.find? fun fd => P.kernels.contains fd.name && !fd.blocks.isEmpty with
  | none => "no kernel"
  | some fn => match fn.blocks.find? fun b => fn.names[b.label]? == some blk with
    | none => s!"no block %{blk}"
    | some b =>
      let p0 := phiCount fn b.label
      let r := match summarizeAt false P fn b.label p0 (fun σ tm => σ.exitAt fn b.label tm) true
        with
        | some _ => "passes"
        | none =>
          s!"refused {refusedText fn b ((refusalAt false true P fn b p0).getD b.stmts.size)}"
      s!"%{blk}: volatile at {volAt b}; {r}"

/-- ep_combine_wait's sweep file, in tests/sweep/483e1348/. -/
def epFile : String :=
  "tests/sweep/483e1348/test_p2p_ep_combine_ep_combine_wait_bfloat16_1024_108_8_128_2_14336_8_\
ae4f5af6.nvptx.ll"

/-- A kernel whose entry block stores `7` to word `%tid.x` and loads the `<4 x bfloat>` at
element `%tid.x`, both `volatile`. -/
def handKernel : String :=
  WarpVote.kernelAt "sm_80" "  %p = getelementptr i32, ptr addrspace(1) %0, i32 %t\n\
    store volatile i32 7, ptr addrspace(1) %p, align 4\n\
    %q = getelementptr <4 x bfloat>, ptr addrspace(1) %0, i32 %t\n\
    %v = load volatile <4 x bfloat>, ptr addrspace(1) %q, align 8\n\
    br label %exit\n\
  exit:\n\
    ret void\n"

/--
info: ep_combine_wait: %37: volatile at [0]; passes
hand: %entry: volatile at [2, 4]; passes
-/
#guard_msgs in
#eval do
  match importBytes (← IO.FS.readBinFile epFile) with
  | .error e => IO.println s!"ep_combine_wait: import error {e}"
  | .ok P => IO.println s!"ep_combine_wait: {report P "37"}"
  match importBytes (Target.nvptx.layoutLine ++ handKernel).toUTF8 with
  | .error e => IO.println s!"hand: import error {e}"
  | .ok P => IO.println s!"hand: {report P "entry"}"

/--
info: mutant: import error unsupported: a volatile atomic load or store in @ep_combine_wait_bfloat16_1024_108_8_128_2_14336_8_ae4f5af6, where LangRef ("Volatile Memory Accesses") says a volatile access "can read and/or modify state which is not accessible via a regular load or store in this module"
-/
#guard_msgs in
#eval do
  let s := (← IO.FS.readFile epFile).replace "load volatile i64, ptr %14, align 8"
    "load atomic volatile i64, ptr %14 monotonic, align 8"
  match importBytes s.toUTF8 with
  | .error e => IO.println s!"mutant: import error {e}"
  | .ok P => IO.println s!"mutant: {report P "37"}"

end MojoProofTest.Volatile
