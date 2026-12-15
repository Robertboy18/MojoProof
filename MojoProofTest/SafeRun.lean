import MojoProofTest.SymLane
import MojoProofTest.Corpus
import MojoProof.Kernels.SafeRun
import MojoProof.Kernels.Witness
import MojoProof.Kernels.SafeCmd

/-!
# Tests of the spec-free theorem by the grid's run (MojoProof/Kernels/SafeRun.lean)

Kernels with loops and collective calls, from the corpus: gemv_kernel at float32 (`gemv` of
MojoProofTest/SymLane.lean: two `shfl.sync.idx` in its entry block, its loop at `%54`, five
`shfl.sync.bfly` after it), gevm_kernel at float32 and 1024 (`gevm`, the same module: its loop at
`%39`, a CTA barrier and five shuffles after it) and the reduction kernel of tests/corpus/reduction/
(MojoProofTest/Corpus.lean's import, `redP` and `redF` here: its loop at `%24`, then barriers
between conditionally executed stores), each at the
separating choice `Kernel.SepChoice` and the oracle 0.

* `gemv_runs`: gemv_kernel's run at one block of 32 threads, zero-filled buffers and the integer
  arguments 1, 0 and 4, passes `Kernel.admitsRun` (by `decide +kernel`), and `gemv_safe` is the
  kernel safe (`Kernel.Safe`) at that launch, arguments and memory for the admission of that one
  choice and oracle, by `Kernel.safe_of_runs` narrowed to it (`Kernel.Safe.narrow`).
* `#guard`s by evaluation: gemv_kernel's admission is false at too little fuel (10 steps per
  thread and phase) and at too few phases (1); gevm_kernel's holds at one block of 1024 threads
  and buffers of 32, 1024 and 1024 cells and is false at a block of 64 threads and buffers of 2, 4
  and 4 cells, where a thread's access is out of bounds (`Kernel.replay` names the fault); the
  reduction kernel's holds at one block of 512 threads on buffers of 4096 cells and is false at one
  block of 32 threads, where a thread uses `undef` (a cell of the kernel's 512 shared cells that
  no thread of the block wrote; unsupported).
-/

namespace MojoProofTest.SafeRun

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProofTest.SymLane MojoProofTest.Corpus

/-- The reduction kernel's program (MojoProofTest/Corpus.lean's import). -/
local notation "redP" =>
  reduction.reduction_reduction_sum_kernel_SIMD_DTy6A6AcB6A6AcB_950d42eb4d93545d.prog

/-- The reduction kernel. -/
local notation "redF" =>
  reduction.reduction_reduction_sum_kernel_SIMD_DTy6A6AcB6A6AcB_950d42eb4d93545d.fn_0

/-- gemv_kernel's buffers: 1, 4 and 4 cells, 4 bytes a cell, zero-filled. -/
def gemvMem : Mem :=
  Witness.mem gemv.prog.layout [(4, [0]), (4, List.replicate 4 0), (4, List.replicate 4 0)]

/-- gemv_kernel's arguments: the three buffers, then the integers 1, 0 and 4. -/
def gemvArgs : List Val :=
  [Witness.ptr 1, Witness.ptr 2, Witness.ptr 3, Witness.int 32 1, Witness.int 32 0,
    Witness.int 32 4]

set_option maxHeartbeats 0 in
/-- gemv_kernel's run at one block of 32 threads passes the admission, at 1000 steps per thread
and phase and 10 phases. -/
theorem gemv_runs : Kernel.admitsRun gemv.prog gemv.fn_0 (launch2 1 1 32 1) gemvArgs gemvMem
    1000 10 Kernel.SepChoice (fun _ _ => 0) = true := by
  decide +kernel

/-- **gemv_kernel is safe at that launch**, for the admission of the one choice and oracle
`gemv_runs` is decided at: `Kernel.safe_of_runs`, narrowed. -/
theorem gemv_safe : Kernel.Safe gemv.prog gemv.fn_0 (launch2 1 1 32 1) gemvArgs gemvMem
    (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0) (fun m => some m.blocks) :=
  Kernel.Safe.narrow (Kernel.safe_of_runs (prog := gemv.prog) (fn := gemv.fn_0) 1000 10
      (launch2 1 1 32 1) gemvArgs gemvMem (Witness.mem_bytesIn _ _))
    (by rintro _ _ ⟨rfl, rfl⟩; exact gemv_runs)

-- too little fuel, too few phases: the admission is false, no theorem
#guard !Kernel.admitsRun gemv.prog gemv.fn_0 (launch2 1 1 32 1) gemvArgs gemvMem 10 10
  Kernel.SepChoice (fun _ _ => 0)
#guard !Kernel.admitsRun gemv.prog gemv.fn_0 (launch2 1 1 32 1) gemvArgs gemvMem 1000 1
  Kernel.SepChoice (fun _ _ => 0)

/-- gevm_kernel's buffers at `k`: `k`, `k * k` and `k * k` cells, 4 bytes a cell, zero-filled. -/
def gevmMem (k : Nat) : Mem :=
  Witness.mem gevm.prog.layout
    [(4, List.replicate k 0), (4, List.replicate (k * k) 0), (4, List.replicate (k * k) 0)]

/-- gevm_kernel's arguments at `k`: the three buffers, then the integers 0, `k` and `k`. -/
def gevmArgs (k : Nat) : List Val :=
  [Witness.ptr 1, Witness.ptr 2, Witness.ptr 3, Witness.int 32 0, Witness.int 32 k,
    Witness.int 32 k]

-- the barrier and the shuffles at one block of 1024 threads
#guard Kernel.admitsRun gevm.prog gevm.fn_0 (launch2 1 1 1024 1) (gevmArgs 32) (gevmMem 32)
  100000 100 Kernel.SepChoice (fun _ _ => 0)
-- a block of 64 threads: an access out of bounds
#guard !Kernel.admitsRun gevm.prog gevm.fn_0 (launch2 1 1 64 1) (gevmArgs 2) (gevmMem 2)
  100000 100 Kernel.SepChoice (fun _ _ => 0)
#guard match Kernel.replay gevm.prog gevm.fn_0 (launch2 1 1 64 1) (gevmArgs 2) (gevmMem 2)
    Kernel.SepChoice (fun _ _ => 0) 100000 100 (fun _ => some ()) (fun _ => True) with
  | .ub _ s => s == "access out of bounds"
  | _ => false

/-- The reduction kernel's buffers: two of `n` cells, 4 bytes a cell, zero-filled. -/
def redMem (n : Nat) : Mem :=
  Witness.mem (redP).layout [(4, List.replicate n 0), (4, List.replicate n 0)]

-- the loop, then the barriers between conditionally executed stores, at one block of 512
#guard Kernel.admitsRun redP redF (launch2 1 1 512 1) [Witness.ptr 1, Witness.ptr 2]
  (redMem 4096) 100000 100 Kernel.SepChoice (fun _ _ => 0)
-- at one block of 32 threads a thread uses `undef` (a shared cell no thread wrote)
#guard !Kernel.admitsRun redP redF (launch2 1 1 32 1) [Witness.ptr 1, Witness.ptr 2]
  (redMem 1024) 100000 100 Kernel.SepChoice (fun _ _ => 0)

end MojoProofTest.SafeRun
