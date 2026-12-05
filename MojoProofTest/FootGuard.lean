import MojoProof.Kernels.Vadd
import MojoProof.Kernels.Foot
import MojoProof.Sym.PathTree

/-!
# A kernel `Kernel.footOf` refuses: vector_addition without its bounds check

The guards of `Kernel.safe_of_foot`'s premise `hG` (each thread's `PathGuard` along each path)
are false at a kernel whose loads fault past the buffers' ends, so a theorem giving them for
every footprint `Kernel.footOf` accepts must have premises that refuse such a kernel. Here
vector_addition's IR (tests/corpus/vadd/, the text `Kernels.vadd` is imported from) with its
bounds check removed: the branch `br i1 %20, label %21, label %30` on `i < n` replaced by
`br label %21`, so at a launch of more threads than elements the loads of block `%21` read past
the buffers' ends. The importer parses the edited text (no hand-written AST); the paths are
`kernelLoops`' from the block checker's summaries (`summarizeAt`), as `mojo_kernel` derives them.

* `vaddText`, `cut`: the IR file's text and the branch removed, which it has once.
* `textPaths`: the program, the kernel and its paths, of a text.
* The control: the unedited text's paths are `Kernels.vadd.paths`, and `Kernel.footOf` accepts
  them, with three buffers.
* The edit: the path checker accepts its paths (`coversEntryWith`, `noAlloca`, `pathTree`), and
  `Kernel.footOf` refuses them: their accesses (`Kernel.pathAccs`) have none, since block `%21`'s
  index has no `slt` bound by the count on the path. The refusal is `footOf`'s: the launch test
  `Kernel.launchOf` reads the launch only (a valid, one-dimensional launch), not the count, so it
  would not exclude a launch of more threads than elements.
-/

namespace MojoProofTest.FootGuard

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels

/-- vector_addition's IR, the file `Kernels.vadd` is imported from. -/
def vaddText : String :=
  include_str "../tests/corpus/vadd/vadd_vector_addition_vector_addition6A6A_793e5fe36a195e73.nvptx.ll"

/-- The bounds check's branch, on `i < n` (`%20`), to the loads' block `%21` or the exit `%30`. -/
def cut : String := "br i1 %20, label %21, label %30"

/-- The program a text imports to, its first function, and that function's paths: the block
checker's summary of each block (`summarizeAt`, without `alloca`), and the paths from the entry
block to a `ret` that `kernelLoops` gives with no loop header, each block with its label, the
conditions its summary records and its summary. `none` if the text does not import, has no
function, a block is outside the checker's fragment or `kernelLoops` refuses. -/
def textPaths (text : String) :
    Option (Program × Func × List (List (Nat × List Cond × Summary))) := do
  let .ok P := importBytes text.toUTF8 | none
  let fn ← P.module.funcs[0]?
  let sums ← fn.blocks.toList.mapM fun b =>
    summarizeAt false P fn b.label (phiCount fn b.label) (fun σ tm => σ.exitAt fn b.label tm)
  let sums := sums.toArray
  let .ok (ps, _, _) := kernelLoops fn (sums.map Summary.exit) [] | none
  some (P, fn, ps.map fun p => p.map fun i =>
    ((fn.blocks.getD i default).label, (sums.getD i default).obls, sums.getD i default))

#guard (vaddText.splitOn cut).length == 2

-- The control: the text's paths are `Kernels.vadd.paths`, and `footOf` accepts them.
#guard match textPaths vaddText with
  | some (P, fn, ps) => ps == Kernels.vadd.paths && (Kernel.footOf P fn ps).any (·.bufs.length == 3)
  | none => false

-- The edit: the path checker accepts its paths, and `footOf` refuses them at their accesses.
#guard match textPaths (vaddText.replace cut "br label %21") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps && noAlloca ps && pathTree ps && ps.length == 1 &&
      (ps.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] p).isNone &&
      (Kernel.footOf P fn ps).isNone
  | none => false

end MojoProofTest.FootGuard
