import MojoProof.Kernels
import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.Witness
import MojoProofTest.SweepSafe

/-!
# The sweep's generated theorems at a witness launch

The theorems below are the text `lake env lean --run scripts/SafeSweep.lean --text tests/sweep
<file> <kernel> <witness> <origin> <alias>` writes at each proved case of SafeSweep.lean's
`witCases` (`theoremOf`), unedited, each after a doc comment saying where its launch came from
(the generator's origin argument: the test's, read by the witness step, or one supplied by hand)
and its memory, and after the `example` that pins the imported file's digest:
`mojo_safe n := P fn at L args m Kernel.SepChoice (fun _ _ => 0) hm hf`
(MojoProof/Kernels/SafeCmd.lean) at a kept file's launch, with the arguments built from the
kernel's IR parameter types and the memory `Witness.mem` of one global block of zero cells per
buffer, whose `Mem.BytesIn` and `Mem.FreeAbove` are `Witness.mem_bytesIn` and `Witness.mem_free`
(MojoProof/Kernels/Witness.lean). SafeSweep.lean's self-test checks that this module holds each
text it generates for its two proved cases. Each `n.safe_at` is the kernel safe (`Kernel.Safe`)
at that one launch, those arguments and that memory, at the separating choice and the oracle 0,
the admission decided by `decide +kernel`; `#guard_msgs` pins its axioms. Each covers one kernel
file at one launch, not every launch (`n.safe`, the command's theorem for every launch,
arguments and memory of the admission, is the earlier one of that statement).

* `safe_bitonic_global_step_True_06300ccc`: the bitonic step (`True`) of tests/sweep/483e1348/,
  at MojoProofTest/SweepSafe.lean's reduced launch of 2 blocks of 4 threads (two buffers of 8
  cells of 8 bytes, `n = 8`, `j = 1`, `k = 2`), a launch supplied by hand (origin `hand`), not
  its test's launch; the file is SweepSafe.lean's `bt` (one module imports a file once), its
  digest pinned by the `example`.
* `safe_vector_addition_vector_addition6A6A_793e5fe36a195e73`: `vector_addition` of
  modular/modular@483e1348's max/examples/gpu-functions/vector_addition.mojo, the kept file
  tests/sweep/483e1348/vector_addition_vector_addition_vector_addition6A6A_793e5fe36a195e73.nvptx.ll,
  at that example's geometry and sizes as the witness step reads them (origin `test`;
  `grid_dim = ceildiv(10, 5) = 2`, `block_dim = 5`; three buffers of 10 `float32` cells,
  `size = 10`), zero-filled memory (the example fills its inputs with 1.25 and 2.5); its bytes
  are tests/corpus/vadd's, which MojoProof/Kernels.lean imports as `Kernels.vadd`, its digest
  pinned by the `example`.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

example : MojoProofTest.SweepSafe.bt.prog.sha256 = "68ecc49ab7d0e1b78bde8fde51d3bc10e62707df9fc3b15ac13f3391ed05eca0" := rfl

/-! `safe_bitonic_global_step_True_06300ccc.safe_at`:
the IR's kernel `@bitonic_global_step_True_06300ccc`
safe at a launch supplied by hand (reduced), not the test's
(`launch2 2 1 4 1`, its buffer sizes and integer arguments), zero-filled memory
(`Witness.mem`: every cell 0), not the test's data. -/

mojo_safe safe_bitonic_global_step_True_06300ccc :=
    MojoProofTest.SweepSafe.bt.prog MojoProofTest.SweepSafe.bt.fn_0
  at (launch2 2 1 4 1)
    [.agg [Witness.ptr 1, .agg [.agg [Witness.int 64 8], .agg [.agg []]]],
     .agg [Witness.ptr 2, .agg [.agg [Witness.int 64 8], .agg [.agg []]]],
     Witness.int 32 8,
     Witness.int 32 1,
     Witness.int 32 2]
    (Witness.mem MojoProofTest.SweepSafe.bt.prog.layout
      [(8, List.replicate 8 0),
       (8, List.replicate 8 0)])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'safe_bitonic_global_step_True_06300ccc.safe_at' depends on axioms:
[propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms safe_bitonic_global_step_True_06300ccc.safe_at

example : MojoProof.Kernels.vadd.prog.sha256 = "8e4779ad54f40f0a4a38467397efdf29deaa0a4c39c35825e5c4eeb13b458b0c" := rfl

/-! `safe_vector_addition_vector_addition6A6A_793e5fe36a195e73.safe_at`:
the IR's kernel `@vector_addition_vector_addition6A6A_793e5fe36a195e73`
safe at the test's geometry and sizes, read by the witness step
(`launch2 2 1 5 1`, its buffer sizes and integer arguments), zero-filled memory
(`Witness.mem`: every cell 0), not the test's data. -/

mojo_safe safe_vector_addition_vector_addition6A6A_793e5fe36a195e73 :=
    MojoProof.Kernels.vadd.prog MojoProof.Kernels.vadd.fn_0
  at (launch2 2 1 5 1)
    [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
     .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
     .agg [Witness.ptr 3, .agg [.agg [.agg []], .agg [.agg []]]],
     Witness.int 32 10]
    (Witness.mem MojoProof.Kernels.vadd.prog.layout
      [(4, List.replicate 10 0),
       (4, List.replicate 10 0),
       (4, List.replicate 10 0)])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'safe_vector_addition_vector_addition6A6A_793e5fe36a195e73.safe_at' depends on axioms:
[propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms safe_vector_addition_vector_addition6A6A_793e5fe36a195e73.safe_at
