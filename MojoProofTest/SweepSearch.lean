import MojoProof.Kernels
import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.SafeRun
import MojoProof.Kernels.Witness
import MojoProofTest.Nightly
import MojoProofTest.SymLane

/-!
# The sweep's searched theorem

The theorem below is the text
`lake env lean --run scripts/SafeSweep.lean --search-text tests/sweep <file> <kernel>` writes for
SafeSweep.lean's one search case (`searchCases`, `searchedTheorem`), unedited: the `gevm` kernel
(float32, 1024) of test_linalg_matmul_gpu, a loop, a barrier and five warp shuffles, whose attempt
chose no launch and whose run mode applies. Its launch, arguments and memory are the witness
search's, chosen from the kernel's IR parameter types and no test (one block of one thread,
`launch2 1 1 1 1`; the integer arguments and buffer sizes the search tried first that make some
thread store; every buffer cell 0). `n.runs` is `Kernel.admitsRun` at the grid's own run, by
`decide +kernel` (the loop unrolled and its barrier and shuffles completed); `n.safe_at` is the
kernel safe (`Kernel.Safe`) at that one launch, those arguments and that memory, at the separating
choice and the oracle 0 (`Kernel.safe_of_runs`, narrowed), `#guard_msgs` pinning its axioms; `n.work`
is `Kernel.runStores` at it, decided by the kernel, so the launch is not one where no thread writes.
It covers one kernel file at one launch, not every launch. The imports of MojoProof.Kernels,
MojoProofTest.Nightly and MojoProofTest.SymLane let `mojo_import` name the blocks and functions those
modules already define (the importer's `share`) rather than define them again. SafeSweep.lean's
self-test checks that this module holds the text it generates.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_linalg_matmul_gpu_gevm_kernel_float32_float32_float32_1024_256995ab.nvptx.ll" as ir_b57694dfc1f0

example : ir_b57694dfc1f0.prog.sha256 = "b57694dfc1f02079038198d598b3b7173a01b6d806e0ea39866ee8e177324574" := rfl

/-! `safe_gevm_kernel_float32_float32_float32_1024_256995ab.safe_at`:
the IR's kernel `@gevm_kernel_float32_float32_float32_1024_256995ab`
safe at a launch the witness search chose from the kernel's parameter types, not the test's
(`launch2 1 1 1 1`, its buffer sizes and integer arguments), zero-filled memory
(`Witness.mem`: every cell 0), not the test's data,
by the run mode (the grid's own run, `Grid.run`, at most 100000 steps per thread and phase
and 10000 phases; its loops run and its collective calls completed by `Grid.fire`). -/

set_option maxHeartbeats 0 in
/-- The grid's run at this launch passes the run mode's admission. -/
theorem safe_gevm_kernel_float32_float32_float32_1024_256995ab.runs :
    Kernel.admitsRun ir_b57694dfc1f0.prog ir_b57694dfc1f0.fn_0 (launch2 1 1 1 1)
    [Witness.ptr 1,
     Witness.ptr 2,
     Witness.ptr 3,
     Witness.int 32 1,
     Witness.int 32 1,
     Witness.int 32 1]
    (Witness.mem ir_b57694dfc1f0.prog.layout
      [(1, List.replicate 256 0),
       (1, List.replicate 256 0),
       (1, List.replicate 256 0)])
    100000 10000
    Kernel.SepChoice (fun _ _ => 0) = true := by
  decide +kernel

/-- The kernel is safe at this launch, for the admission of the one choice and oracle
`safe_gevm_kernel_float32_float32_float32_1024_256995ab.runs` is decided at: `Kernel.safe_of_runs`, narrowed. -/
theorem safe_gevm_kernel_float32_float32_float32_1024_256995ab.safe_at :
    Kernel.Safe ir_b57694dfc1f0.prog ir_b57694dfc1f0.fn_0 (launch2 1 1 1 1)
    [Witness.ptr 1,
     Witness.ptr 2,
     Witness.ptr 3,
     Witness.int 32 1,
     Witness.int 32 1,
     Witness.int 32 1]
    (Witness.mem ir_b57694dfc1f0.prog.layout
      [(1, List.replicate 256 0),
       (1, List.replicate 256 0),
       (1, List.replicate 256 0)])
    (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0) (fun m => some m.blocks) :=
  Kernel.Safe.narrow
    (Kernel.safe_of_runs (prog := ir_b57694dfc1f0.prog) (fn := ir_b57694dfc1f0.fn_0) 100000 10000 (launch2 1 1 1 1)
      [Witness.ptr 1,
     Witness.ptr 2,
     Witness.ptr 3,
     Witness.int 32 1,
     Witness.int 32 1,
     Witness.int 32 1]
      (Witness.mem ir_b57694dfc1f0.prog.layout
      [(1, List.replicate 256 0),
       (1, List.replicate 256 0),
       (1, List.replicate 256 0)])
      (Witness.mem_bytesIn _ _))
    (by rintro _ _ ⟨rfl, rfl⟩; exact safe_gevm_kernel_float32_float32_float32_1024_256995ab.runs)

/-- info: 'safe_gevm_kernel_float32_float32_float32_1024_256995ab.safe_at' depends on axioms:
[propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms safe_gevm_kernel_float32_float32_float32_1024_256995ab.safe_at

set_option maxHeartbeats 0 in
/-- At this launch some thread stores: the grid's run adds a write to the memory's trace
(`Kernel.runStores`, evaluated by the kernel). -/
theorem safe_gevm_kernel_float32_float32_float32_1024_256995ab.work :
    Kernel.runStores ir_b57694dfc1f0.prog ir_b57694dfc1f0.fn_0 (launch2 1 1 1 1)
    [Witness.ptr 1,
     Witness.ptr 2,
     Witness.ptr 3,
     Witness.int 32 1,
     Witness.int 32 1,
     Witness.int 32 1]
    (Witness.mem ir_b57694dfc1f0.prog.layout
      [(1, List.replicate 256 0),
       (1, List.replicate 256 0),
       (1, List.replicate 256 0)])
    100000 10000
    Kernel.SepChoice (fun _ _ => 0) = true := by
  decide +kernel

/-- info: 'safe_gevm_kernel_float32_float32_float32_1024_256995ab.work' depends on axioms:
[propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms safe_gevm_kernel_float32_float32_float32_1024_256995ab.work
