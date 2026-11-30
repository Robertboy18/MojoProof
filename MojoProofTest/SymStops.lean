import MojoProofTest.SymSeg

/-!
# The stops of a block, computed

`pieceStops P b alloca` (MojoProof/Sym/Segment.lean) is the list of positions of block `b`'s calls
of a collective (`Coll.of`: the barrier and the shuffles) and, with the `alloca` flag off, of a
lifetime marker, read from the callee's name in `P.intrinsics`. These tests pin it at the two
kernels of tests/corpus/gemv/ (fixtures `gemv` and `gevm`, MojoProofTest/SymLane.lean), against
the hand lists of MojoProofTest/SymSeg.lean, and run `summarizePieces` at its value as the
sweep's step 2 does (scripts/SafeSweep.lean). Each is a fact of one block, by evaluation.

* `gemv_stops`: at gemv_kernel's entry block `%6` (block 0) with the flag off, the value is
  `gemvStops`, the hand list of `gemv_segs`; with the flag on it is the two shuffles at 17 and 18
  only; at the warp reduction `%78` (block 10) it is the five `shfl.sync.bfly` calls of
  `gemv_segments`.
* `gevm_stops`: at gevm_kernel's `%59` (block 5) it is the barrier at 6 and the shuffles at 11,
  15, 19, 23 and 27 of `gevm_through`, with either flag, since the block has no lifetime marker;
  at its entry block `%6` (block 0, no collective) it is empty.
* `stops_pieces`: `summarizePieces` at the computed stops gives a summary for gemv_kernel's `%6`
  from statement 0 with the flag on (the sweep's step 2 at that block), and for `%78` and gevm's
  `%59` from statement 1, after the `phi`.
* `stops_pieces_twin`: the open twin: gemv_kernel's `%6` from statement 0 with the flag off has no
  summary at the computed stops (the checker refuses the first `alloca`), and with the flag on
  but the stops of the flag off, it has one too, since a lifetime marker may end a segment with
  either flag.
-/

namespace MojoProofTest.SymStops

open MojoProof MojoProof.LLVM MojoProof.Sym MojoProofTest.SymLane MojoProofTest.SymSeg

/-- **gemv_kernel's stops**: `pieceStops` at the entry block `%6` (`gemv.fn_0.b_0`) with the
`alloca` flag off is `gemvStops` (the shuffles at 17 and 18 and the nine lifetime markers); with
the flag on it is `[17, 18]`, the shuffles; at the warp reduction `%78` (`gemv.fn_0.b_10`) it is
`[2, 6, 10, 14, 18]`, the five `shfl.sync.bfly` calls. -/
theorem gemv_stops :
    pieceStops gemv.prog gemv.fn_0.b_0 = gemvStops ∧
    pieceStops gemv.prog gemv.fn_0.b_0 true = [17, 18] ∧
    pieceStops gemv.prog gemv.fn_0.b_10 = [2, 6, 10, 14, 18] := by
  decide +kernel

/-- **gevm_kernel's stops**: `pieceStops` at `%59` (`gevm.fn_0.b_5`) is the barrier at 6 and the
shuffles at 11, 15, 19, 23 and 27, with the `alloca` flag off and on (the block has no lifetime
marker); at the entry block `%6` (`gevm.fn_0.b_0`), which has no collective, it is empty. -/
theorem gevm_stops :
    pieceStops gevm.prog gevm.fn_0.b_5 = [6, 11, 15, 19, 23, 27] ∧
    pieceStops gevm.prog gevm.fn_0.b_5 true = [6, 11, 15, 19, 23, 27] ∧
    pieceStops gevm.prog gevm.fn_0.b_0 true = [] := by
  decide +kernel

/-- **`summarizePieces` at the computed stops**: with the stops `pieceStops` gives, there is a
summary of gemv_kernel's `%6` from statement 0 with the `alloca` flag on (the sweep's step 2 at
that block), of `%78` from statement 1 and of gevm_kernel's `%59` from statement 1 (each after its
`phi`). -/
theorem stops_pieces :
    (summarizePieces gemv.prog gemv.fn_0 gemv.fn_0.b_0.label 0
      (pieceStops gemv.prog gemv.fn_0.b_0 true) true).isSome ∧
    (summarizePieces gemv.prog gemv.fn_0 gemv.fn_0.b_10.label 1
      (pieceStops gemv.prog gemv.fn_0.b_10 true) true).isSome ∧
    (summarizePieces gevm.prog gevm.fn_0 gevm.fn_0.b_5.label 1
      (pieceStops gevm.prog gevm.fn_0.b_5 true) true).isSome := by
  decide +kernel

/-- **The open twin of `stops_pieces`**: gemv_kernel's `%6` from statement 0 with the `alloca`
flag off has no summary at the stops `pieceStops` gives with the flag off (the checker refuses the
`alloca` at 0); with the flag on, the stops of the flag off give a summary too (a lifetime marker
may end a segment with either flag, `summarizePiece`). -/
theorem stops_pieces_twin :
    (summarizePieces gemv.prog gemv.fn_0 gemv.fn_0.b_0.label 0
      (pieceStops gemv.prog gemv.fn_0.b_0)).isNone ∧
    (summarizePieces gemv.prog gemv.fn_0 gemv.fn_0.b_0.label 0
      (pieceStops gemv.prog gemv.fn_0.b_0) true).isSome := by
  decide +kernel

end MojoProofTest.SymStops
