import MojoProof.Sym.Segment
import MojoProof.LLVM.Quote
import MojoProofTest.HelpWanted

/-!
# Segments that end at a call of a defined function

The sweep's grid helper class (roadmap/kernels/sweep.tsv: `outside the fragment: call: ... call
void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc()`): Modular's kernels call
Mojo's wait_on_dependent_grids, compiled to an `internal` function whose one block calls
`llvm.nvvm.griddepcontrol.wait` and returns. The segment checker ends a segment at the call
(`summarizeCall`, MojoProof/Sym/CallSeg.lean) and the callee runs along a path the path checker
accepts (`Piece.throughTo`, MojoProof/Sym/Segment.lean). Tests at mha_bmm1 of
tests/sweep/483e1348/test_mha_sm100_crossp_last_block_mha_bmm1_bfloat16_float32_False_733bcf4c.nvptx.ll,
one of the sweep's rows of the class (fixture `mb`: mb.fn_0 the helper, mb.fn_1 the kernel, whose
entry block `%9`, mb.fn_1.b_0, calls the helper at statement 51):

* `mb_stops`: the stops of `%9` (`pieceStops` with the `alloca` flag) are `[51]`, the call.
* `mb_pieces`: `summarizePieces` from statement 0 with that stop gives one segment, a call of the
  helper (`Piece.call`) after 51 statements with no argument term, and the summary of the rest of
  the block; `mb_rest`: the rest is the block checker's summary from statement 52.
* `mb_callee`: the helper's one block, summarized from position 0, is a path the path checker
  accepts without `fmul contract` from position 0, and its exit is `ret void`, so
  `Piece.throughTo`'s call case runs the helper along it.
* `mb_through`: on a thread at `%9`'s statement 0, whatever the collectives deliver (none here),
  the thread runs the block through the call and its rest (`Piece.Through`, by `Piece.through`).
* `mb_old`: the whole block from statement 0 is outside the block checker's fragment
  (`summarizeAt` with both flags), as the sweep found: only the segment checker takes the call.

The module imports MojoProofTest/HelpWanted.lean so that the block mha_bmm1 has in common with a
kernel imported there is that module's constant (`mojo_import` names a block an imported module
defines), not defined twice.
-/

namespace MojoProofTest.SymDefCall

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_mha_sm100_crossp_last_block_mha_bmm1_bfloat16_float32_False_733bcf4c.nvptx.ll" as mb

/-- The stops of mha_bmm1's entry block `%9`: the call of the grid helper at statement 51. -/
theorem mb_stops : pieceStops mb.prog mb.fn_1.b_0 true = [51] := by
  decide +kernel

/-- `%9` from statement 0 through its call of the grid helper: one segment that ends at the call
(51 statements before it, no argument term), then the rest of the block. -/
theorem mb_pieces : ((summarizePieces mb.prog mb.fn_1 mb.fn_1.b_0.label 0 [51] true).map
    fun r => r.1.map fun
      | .call _ g xs n => some (g, xs.length, n)
      | _ => none) =
    some [some ("max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc", 0, 51)] := by
  decide +kernel

/-- The rest of `%9` after the call is the block checker's summary from statement 52. -/
theorem mb_rest : ((summarizePieces mb.prog mb.fn_1 mb.fn_1.b_0.label 0 [51] true).map (·.2)) =
    summarizeAt true mb.prog mb.fn_1 mb.fn_1.b_0.label 52
      (fun σ tm => σ.exitAt mb.fn_1 mb.fn_1.b_0.label tm) := by
  decide +kernel

/-- The grid helper's one block, summarized from position 0, is a path the path checker accepts
without `fmul contract` from position 0, and it returns (`ret void`). -/
theorem mb_callee : ((summarize mb.prog mb.fn_0 mb.fn_0.b_0.label 0).map fun S =>
    (coversPathWith false mb.prog mb.fn_0 0 [(mb.fn_0.b_0.label, S.obls, S)], S.exit)) =
    some (true, .ret) := by
  decide +kernel

/-- **mha_bmm1's `%9` through its call of the grid helper on one thread**: for every context of
the program, deliveries `w`, and thread whose innermost frame `f` (above frames `rest`) runs the
kernel at `%9`'s statement 0, the thread runs the call's segment and then the rest of the block
(`Piece.Through`), each part's obligations a premise at its own start frame. -/
theorem mb_through {c : Ctx} (hP : c.prog = mb.prog) {rest : List Frame} :
    ∃ Ss L, summarizePieces mb.prog mb.fn_1 mb.fn_1.b_0.label 0 [51] true = some (Ss, L) ∧
      ∀ (w : Nat → Option Val × Mem) {t : Thread} {m : Mem} {f : Frame}, t.frames = f :: rest →
        f.fn = mb.fn_1 → f.label = mb.fn_1.b_0.label → f.pc = 0 →
        Piece.Through c mb.fn_1.b_0.label rest L Ss w t m f := by
  obtain ⟨⟨Ss, L⟩, h⟩ :
      ∃ r, summarizePieces mb.prog mb.fn_1 mb.fn_1.b_0.label 0 [51] true = some r :=
    Option.isSome_iff_exists.1 (by decide +kernel)
  exact ⟨Ss, L, h, fun w _ _ _ ht hfn hl hp => Piece.through hP h w ht hfn hl hp⟩

/-- The whole of `%9` from statement 0 is outside the block checker's fragment, with `alloca` and
`fmul contract`: the call of a defined function is no statement of it. -/
theorem mb_old : summarizeAt true mb.prog mb.fn_1 mb.fn_1.b_0.label 0
    (fun σ tm => σ.exitAt mb.fn_1 mb.fn_1.b_0.label tm) true = none := by
  decide +kernel

end MojoProofTest.SymDefCall
