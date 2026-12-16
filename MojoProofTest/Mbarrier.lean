import MojoProof.LLVM.Import
import MojoProof.Sem.Mbarrier
import MojoProof.Sem.MbarCopy

/-!
# The mbarrier family: the importer's reading and the model of one object

Two kernels of the breadth sweep that the importer refused at an mbarrier declaration (sweep.tsv,
round 16): `_routed_rows_finalize` (`llvm.nvvm.mbarrier.init.p3`, the reason of 1,737 rows) and
gemm_mma_cpasync_kernel (`llvm.nvvm.cp.async.mbarrier.arrive.noinc.shared`, 46 rows), both
in tests/sweep/483e1348/. For each, every mbarrier declaration is read as its member of
`MojoProof.LLVM.Mbar` (`Intrinsic.ofDecl`), every inline-assembly wait and predicated arrive on an
mbarrier object is a form `AsmCall.ofText?` recognizes, and the importer's refusal, if any, names
no mbarrier operation: the kernels now stop at a construct of another class.

Then the model `MojoProof.Sem.MbarState` (MojoProof/Sem/Mbarrier.lean), by evaluation and by its
theorems: an object of 3 arrivals completes its phase at the third (`MbarState.arrives_run`),
the producer's mbarrier.arrive.expect_tx and the copy's complete-tx complete the phase in
either order, and a wait on the old phase's parity follows the arrivals
(`MbarState.wait_after_arrivals`). Last, the bulk copies that complete on an object
(`MojoProof.Sem.TxState`, MojoProof/Sem/MbarCopy.lean): a producer's expect-tx of 8 bytes and two
copies of 4 bytes that land in either order complete the phase with the bytes in shared memory,
and `TxState.wait_landed`'s premises hold for that run.
-/

namespace MojoProofTest.Mbarrier

open MojoProof MojoProof.LLVM MojoProof.Sem

/-- The sweep files of this test, in tests/sweep/483e1348/. -/
def files : List String :=
  ["test_routed_rows_finalize_nn_routed_rows_finalize__route6A6A6A6A_6aa33bc2a7670379.nvptx.ll",
   "test_gemm_mma_cpasync_gemm_mma_cpasync_bfloat16_bfloat16_bfloat16_64_75_d8b93cdd.nvptx.ll"]

/-- What the importer reads of the mbarrier family in sweep file `f`: each declaration whose name
holds `mbarrier`, with the member `Intrinsic.ofDecl` gives it; the number of inline-assembly calls
whose template holds `mbarrier` and how many of them `AsmCall.ofText?` recognizes; and whether
the importer's refusal of the file, if any, names an mbarrier operation. -/
def report (f : String) : IO Unit := do
  let bytes ← IO.FS.readBinFile ("tests/sweep/483e1348/" ++ f)
  match parse bytes with
  | .error e => IO.println s!"{f}: parse error {e}"
  | .ok m =>
    IO.println f
    for d in m.funcs.toList.filter fun d => d.blocks.isEmpty && (d.name.splitOn "mbarrier").length > 1 do
      let i := Intrinsic.ofDecl d.name d.ret (d.params.map (·.ty))
      IO.println s!"  {d.name}: {repr i}"
    let asms := m.funcs.toList.flatMap fun g => g.blocks.toList.flatMap fun b =>
      b.stmts.toList.filterMap fun st => match st.inst with
        | .call _ _ (.asm se t k) _ => if (t.splitOn "mbarrier").length > 1 then some (se, t, k)
          else none
        | _ => none
    let read := asms.filter fun (se, t, k) => (AsmCall.ofText? se t k).isSome
    IO.println s!"  inline mbarrier assembly: {asms.length} calls, {read.length} recognized"
    match importBytes bytes with
    | .ok _ => IO.println "  imported"
    | .error e => IO.println s!"  refusal names an mbarrier operation: {decide ((e.splitOn "mbarrier").length > 1)}"

/--
info: test_routed_rows_finalize_nn_routed_rows_finalize__route6A6A6A6A_6aa33bc2a7670379.nvptx.ll
  llvm.nvvm.mbarrier.init.p3: some (MojoProof.LLVM.Intrinsic.mbarrier (MojoProof.LLVM.Mbar.init))
  llvm.nvvm.fence.mbarrier_init.release.cluster: some (MojoProof.LLVM.Intrinsic.mbarrier (MojoProof.LLVM.Mbar.fenceInit))
  llvm.nvvm.mbarrier.arrive.shared: some (MojoProof.LLVM.Intrinsic.mbarrier (MojoProof.LLVM.Mbar.arrive))
  llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta: some (MojoProof.LLVM.Intrinsic.mbarrier (MojoProof.LLVM.Mbar.arriveExpectTx))
  inline mbarrier assembly: 2 calls, 2 recognized
  imported
test_gemm_mma_cpasync_gemm_mma_cpasync_bfloat16_bfloat16_bfloat16_64_75_d8b93cdd.nvptx.ll
  llvm.nvvm.cp.async.mbarrier.arrive.noinc.shared: some (MojoProof.LLVM.Intrinsic.mbarrier (MojoProof.LLVM.Mbar.cpArriveNoinc))
  llvm.nvvm.mbarrier.arrive.shared: some (MojoProof.LLVM.Intrinsic.mbarrier (MojoProof.LLVM.Mbar.arrive))
  llvm.nvvm.mbarrier.init.p3: some (MojoProof.LLVM.Intrinsic.mbarrier (MojoProof.LLVM.Mbar.init))
  inline mbarrier assembly: 5 calls, 5 recognized
  refusal names an mbarrier operation: false
-/
#guard_msgs in
#eval do
  for f in files do report f

/-- An object of 3 arrivals: two arrivals leave one pending, the third completes phase 0, and the
next phase waits for 3 again (`MbarState.arrives_run` at `j = 3`). -/
example : MbarState.run (MbarState.arrives 3) ⟨0, 3, 3, 0⟩ = some ⟨1, 3, 3, 0⟩ := by
  simpa using MbarState.arrives_run 0 3 3 3 (by omega) (by omega)

example : MbarState.run (MbarState.arrives 2) ⟨0, 3, 3, 0⟩ = some ⟨0, 1, 3, 0⟩ := by decide

/-- The TMA pattern of one producer: `mbarrier.init` of 1, the producer's
`mbarrier.arrive.expect_tx` of 16384 bytes, and the copy's complete-tx of 16384: phase 0
completes whichever comes first. -/
example : (MbarState.init 1).bind (MbarState.run [.arriveExpectTx 16384, .completeTx 16384]) =
    some ⟨1, 1, 1, 0⟩ := by decide

example : (MbarState.init 1).bind (MbarState.run [.completeTx 16384, .arriveExpectTx 16384]) =
    some ⟨1, 1, 1, 0⟩ := by decide

/-- Before the copy completes, a wait on phase 0's parity is not done; after, it is. -/
example : ((MbarState.init 1).bind (MbarState.run [.arriveExpectTx 16384])).map
    (·.parityDone 0) = some false := by decide

example : ((MbarState.init 1).bind (MbarState.run [.arriveExpectTx 16384, .completeTx 16384])).map
    (·.parityDone 0) = some true := by decide

/-- A count of 0 or of 2^20 is undefined behavior at `mbarrier.init`. -/
example : MbarState.init 0 = none ∧ MbarState.init (2 ^ 20) = none := by decide

/-- For every run of operations from an object at phase 0 with 3 arrivals pending that ends at
phase 1, at which a wait on parity 0 is done: the run made at least 3 arrivals. -/
example (ops : List MbarState.MbarOp) (t : MbarState)
    (h : MbarState.run ops ⟨0, 3, 3, 0⟩ = some t) (ht : t.phase = 1) :
    3 ≤ (ops.map MbarState.MbarOp.arrivals).sum :=
  MbarState.wait_after_arrivals h (by simp [ht]) (by simp [MbarState.parityDone, ht])

/-- Every operation keeps an initialized object valid. -/
example (op : MbarState.MbarOp) (s t : MbarState) (h0 : MbarState.init 4 = some s)
    (h : MbarState.step op s = some t) : t.Valid :=
  MbarState.step_valid (MbarState.init_valid h0).1 h

/-- For every run from an object at phase 0 with 1 arrival pending and no transaction, that ends
at phase 1: a first part of the run made the arrival and its expect-tx and complete-tx counts
cancel (`MbarState.wait_after_tx`). -/
example (ops : List MbarState.MbarOp) (t : MbarState)
    (h : MbarState.run ops ⟨0, 1, 1, 0⟩ = some t) (ht : t.phase = 1) :
    ∃ k u, MbarState.run (ops.take k) ⟨0, 1, 1, 0⟩ = some u ∧ u.phase = 1 ∧
      1 ≤ ((ops.take k).map MbarState.MbarOp.arrivals).sum ∧
      0 + ((ops.take k).map MbarState.MbarOp.txDelta).sum = 0 :=
  MbarState.wait_after_tx h (by simp [ht]) (by simp [MbarState.parityDone, ht])

/-- Two bulk copies of 4 bytes, global 100-103 and 200-203 to shared 0-3 and 4-7. -/
def copies : List AsyncCopy := [⟨0, 100, 4, 4⟩, ⟨4, 200, 4, 4⟩]

/-- A global memory whose byte at `x` is `x + 1 mod 256`. -/
def gm : Nat → UInt8 := fun x => (x + 1).toUInt8

/-- The producer's `mbarrier.arrive.expect_tx` of 8 bytes, the issue of both copies, then the
landings: the second copy first (index 1), then the first (now index 0). -/
def ops : List TxOp := [.mbar (.arriveExpectTx 8)] ++ copies.map .issue ++ [.land 1, .land 0]

/-- The object of `mbarrier.init 1`, no copy in flight, shared memory of zeros. -/
def start : TxState := ⟨⟨0, 1, 1, 0⟩, [], fun _ => 0⟩

/-- The run completes phase 0, with no copy in flight and the copied bytes in shared memory. -/
example : ((TxState.run gm ops start).map fun t =>
    (t.mbar, t.flight, (List.range 8).map t.sm)) =
    some (⟨1, 1, 1, 0⟩, [], [101, 102, 103, 104, 201, 202, 203, 204]) := by decide

/-- After the issues and one landing, a wait on parity 0 is not done. -/
example : ((TxState.run gm (ops.take 4) start).map (·.mbar.parityDone 0)) = some false := by
  decide

/-- `TxState.wait_landed`'s premises hold for this run: the copies have positive sizes and no
first part issues more bytes than the expect-tx announced. -/
example : ∃ k u, TxState.run gm (ops.take k) start = some u ∧ u.mbar.phase = 1 ∧
    u.flight = [] ∧ TxState.run gm (ops.drop k) u = TxState.run gm ops start := by
  have hr : (TxState.run gm ops start).map (·.mbar.phase) = some 1 := by decide
  cases ht : TxState.run gm ops start with
  | none => simp [ht] at hr
  | some t =>
    simp only [ht, Option.map_some, Option.some.injEq] at hr
    refine TxState.wait_landed ht rfl rfl ?_ ?_ (by simp [start, hr]) (by
      simp [start, hr, MbarState.parityDone])
    · intro c hc; simp [ops, copies] at hc; rcases hc with rfl | rfl <;> decide
    · intro k
      rcases k with _ | _ | _ | _ | _ | _ | k <;>
        simp [ops, copies, TxOp.bal, MbarState.MbarOp.txDelta]

end MojoProofTest.Mbarrier
