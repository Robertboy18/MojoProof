import MojoProofTest.WarpVote
import MojoProof.Sym.Segment

/-!
# The warp collectives and `fmul contract` in the segment checker

The sweep's step 2 (scripts/SafeSweep.lean) runs `summarizePieces P fn b.label p0 ps true true`
at every block `b` with a stop, from after its `phi`s (`phiCount`), at the stops `ps` that
`pieceStops P b true` gives. Two of its buckets at revision 61b139dc of
tmp/s176m/sweep/attempts.tsv were the warp collectives that were not stops (`redux.sync`, the warp
barrier and the votes: `Coll` had the barrier and the shuffles only) and `fmul contract` between
collective calls (the segment checker ran the block checker's statement case without the flag
`contract`). Both are now the general mechanism of MojoProof/Sym/Segment.lean: `Coll.redux` and
`Coll.warp` (for each, `intrinsic` gives no value and `Grid.fire` completes it, as at the barrier
and the shuffles), and the flag `contract` of `summarizeTo`, `summarizeLife`, `summarizeCall`,
`summarizePiece` and `summarizePieces`, which `Seg.sound`, `Seg.life`, `Seg.call` and
`Piece.through` carry to `EndsAt contract`.

These tests run step 2 at one block of each of four sweep files of tests/sweep/483e1348/ and two
hand kernels of MojoProofTest/WarpVote.lean, each line the block, the callees at its stops, and
whether `summarizePieces` gives segments (`pieces n`, `n` segments before the last) or `none`
(`refused`), at three settings:

* `new`: the stops of `pieceStops P b true` and the flag `contract` on (the sweep's step 2);
* `old stops`: the mutant without the stops at `Coll.redux` and `Coll.warp` (the stops of the
  barrier, the shuffles and the defined functions only), with `contract` on;
* `no contract`: the stops of `pieceStops`, with `contract` off.

The blocks: fuzz_mla_decode's `%86` (one `redux.sync.fmax.NaN` and `fmul contract` in its
segments), fuzz_moe_router's `%75` (`redux.sync.umin` among 30 stops), the gemv epilogue kernel's
`%68` (`fmul contract` between its shuffles), and the hand kernels' entry blocks (`voteKernel`:
the four votes; `syncKernel`: `bar.warp.sync`); each passes at `new` and is refused at the mutant
whose stop or flag it needs (`old stops` at a warp collective, `no contract` at `fmul contract`).
The open twin: gemv2 multistage's `%497`, whose `cp.async.wait.group` is not a collective
(`Coll.of` is `none`, so it is no stop and the block checker refuses it), is refused at every
setting. Each line is a fact of one block of one program, by evaluation; the mechanism is
`Piece.through`, for every program.
-/

namespace MojoProofTest.SegColl

open MojoProof MojoProof.LLVM MojoProof.Sym

/-- Whether the stop at position `j` of block `b` calls a warp collective of `Coll.redux` or
`Coll.warp` (the stops the mutant `old stops` drops). -/
def warpStop (P : Program) (b : LLVM.Block) (j : Nat) : Bool :=
  match b.stmts[j]?.map Stmt.inst with
  | some (.call _ _ (.fn g) _) => match (P.intrinsics.lookup g).bind Coll.of with
    | some (.redux _) | some (.warp _) => true
    | _ => false
  | _ => false

/-- The callee's name of the call at position `j` of block `b`. -/
def callee (b : LLVM.Block) (j : Nat) : String :=
  match b.stmts[j]?.map Stmt.inst with
  | some (.call _ _ (.fn g) _) => g
  | _ => "?"

/-- What `summarizePieces` gives at block `b` of `fn` from after its `phi`s at the stops `ps`
with the `alloca` flag and the flag `contract`. -/
def piecesAt (P : Program) (fn : Func) (b : LLVM.Block) (ps : List Nat) (contract : Bool) :
    String :=
  match summarizePieces P fn b.label (phiCount fn b.label) ps true contract with
  | some (Ss, _) => s!"pieces {Ss.length}"
  | none => "refused"

/-- Step 2 at the block of local name `blk` of the kernel of `P`: the callees at its stops and
the three settings `new`, `old stops` and `no contract`. -/
def report (P : Program) (blk : String) : String :=
  match P.module.funcs.find? fun fd => P.kernels.contains fd.name && !fd.blocks.isEmpty with
  | none => "no kernel"
  | some fn => match fn.blocks.find? fun b => fn.names[b.label]? == some blk with
    | none => s!"no block %{blk}"
    | some b =>
      let ps := pieceStops P b true
      let names := (ps.map (callee b)).dedup
      s!"%{blk}: stops {ps.length} ({", ".intercalate names}); new: {piecesAt P fn b ps true}; \
        old stops: {piecesAt P fn b (ps.filter (!warpStop P b ·)) true}; \
        no contract: {piecesAt P fn b ps false}"

/-- The sweep files of this test with the block each reports, in tests/sweep/483e1348/. -/
def files : List (String × String) :=
  [("fuzz_mla_decode_softmax_warp_float32_4_fused_True_3ba5949e.nvptx.ll", "86"),
   ("fuzz_moe_router_single_group_router_float32_t128_14885df3.nvptx.ll", "75"),
   ("test_matmul_epilogue_fn_sm100_dispatch_gemv_kernel_epilogue_fn_float32_float32_float32_\
True_a18324a4.nvptx.ll", "68"),
   ("test_gemv2_multistage_gemm_kernel_bfloat16_bfloat16_bfloat16_True_229063f4.nvptx.ll", "497")]

/--
info: fuzz_mla_decode_softmax_warp_float32_4_fused_True_3ba5949e.nvptx.ll
  %86: stops 1 (llvm.nvvm.redux.sync.fmax.NaN); new: pieces 1; old stops: refused; no contract: refused
fuzz_moe_router_single_group_router_float32_t128_14885df3.nvptx.ll
  %75: stops 30 (llvm.nvvm.redux.sync.umin, llvm.nvvm.shfl.sync.idx.i32, llvm.nvvm.shfl.sync.bfly.i32); new: pieces 30; old stops: refused; no contract: pieces 30
test_matmul_epilogue_fn_sm100_dispatch_gemv_kernel_epilogue_fn_float32_float32_float32_True_a18324a4.nvptx.ll
  %68: stops 5 (llvm.nvvm.shfl.sync.bfly.i32); new: pieces 5; old stops: pieces 5; no contract: refused
test_gemv2_multistage_gemm_kernel_bfloat16_bfloat16_bfloat16_True_229063f4.nvptx.ll
  %497: stops 2 (llvm.nvvm.shfl.sync.idx.i32, llvm.nvvm.barrier.cta.sync.aligned.all); new: refused; old stops: refused; no contract: refused
-/
#guard_msgs in
#eval do
  for (f, blk) in files do
    IO.println f
    match importBytes (← IO.FS.readBinFile ("tests/sweep/483e1348/" ++ f)) with
    | .error e => IO.println s!"  import error {e}"
    | .ok P => IO.println s!"  {report P blk}"

/--
info: vote: %entry: stops 7 (llvm.nvvm.vote.ballot.sync, llvm.nvvm.vote.all.sync, llvm.nvvm.vote.uni.sync, llvm.nvvm.vote.any.sync); new: pieces 7; old stops: refused; no contract: pieces 7
sync: %entry: stops 1 (llvm.nvvm.bar.warp.sync); new: pieces 1; old stops: refused; no contract: pieces 1
-/
#guard_msgs in
#eval do
  for (nm, src) in [("vote", WarpVote.voteKernel "sm_80"), ("sync", WarpVote.syncKernel)] do
    match importBytes (Target.nvptx.layoutLine ++ src).toUTF8 with
    | .error e => IO.println s!"{nm}: import error {e}"
    | .ok P => IO.println s!"{nm}: {report P "entry"}"

end MojoProofTest.SegColl
