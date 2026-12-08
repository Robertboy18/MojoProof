import MojoProof.Kernels
import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.VaddFoot
import MojoProof.Kernels.VaddIntro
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
buffer, the buffers the kernel only reads read-only when `Kernel.footOf` gives the kernel a
footprint (the generator's `readOnly`), whose `Mem.BytesIn` and `Mem.FreeAbove` are
`Witness.mem_bytesIn` and `Witness.mem_free` (MojoProof/Kernels/Witness.lean). SafeSweep.lean's
self-test checks that this module holds each text it generates for its three proved cases, and the
flags in them. Each `n.safe_at` is the kernel safe (`Kernel.Safe`) at that one launch, those
arguments and that memory, at the separating choice and the oracle 0, `#guard_msgs` pinning its
axioms: by the footprint's route when `Kernel.footRoute` passes (`n.safe_at` is `n.fam`'s
instance, `n.fam` the kernel safe at every launch, arguments, memory and admission of the
footprint `n.foot`; no thread run), else by the admission decided by `decide +kernel` (`n.safe`
is the command's theorem for every launch, arguments and memory of the admission). Each
`n.safe_at` covers one kernel file at one launch, not every launch.

* `safe_bitonic_global_step_True_06300ccc`: the bitonic step (`True`) of tests/sweep/483e1348/,
  at MojoProofTest/SweepSafe.lean's reduced launch of 2 blocks of 4 threads (two buffers of 8
  cells of 8 bytes, `n = 8`, `j = 1`, `k = 2`), a launch supplied by hand (origin `hand`), not
  its test's launch; the file is SweepSafe.lean's `bt`, MojoProof/Kernels/BitonicFoot.lean's
  `Kernels.bitonicT`, its digest pinned by the `example`; it reads and writes each of its buffers
  at the cell and at the partner: by the footprint's route.
* `safe_vector_addition_vector_addition6A6A_793e5fe36a195e73`: `vector_addition` of
  modular/modular@483e1348's max/examples/gpu-functions/vector_addition.mojo, the kept file
  tests/sweep/483e1348/vector_addition_vector_addition_vector_addition6A6A_793e5fe36a195e73.nvptx.ll,
  at that example's geometry and sizes as the witness step reads them (origin `test`;
  `grid_dim = ceildiv(10, 5) = 2`, `block_dim = 5`; three buffers of 10 `float32` cells,
  `size = 10`), zero-filled memory (the example fills its inputs with 1.25 and 2.5), its two
  inputs read-only and its output writable (`[true, true, false]`), so by the footprint's route:
  its `fam` is `vector_addition` safe at every launch, arguments and memory of its footprint
  (`foot`); this module imports MojoProof/Kernels/VaddFoot.lean, so `foot`, its equation and `fam`
  are aliases of its `vaddF`, `vaddF_of` and `vadd_safe_tree`; it has no `apart` or `obs`; its bytes
  are tests/corpus/vadd's, which MojoProof/Kernels.lean imports as `Kernels.vadd`, its digest
  pinned by the `example`.
* `safe_vector_addition_vector_addition6A6A_4343bce2f2bfb847`: `vector_addition` of
  modular/modular@483e1348's max/examples/gpu-intro/vector_addition.mojo, the kept file
  tests/sweep/483e1348/vector_addition_vector_addition_vector_addition6A6A_4343bce2f2bfb847.nvptx.ll,
  at that example's launch as the witness step reads it (origin `test`; 4 blocks of 256 threads;
  three buffers of 1000 `float32` cells), zero-filled memory, its two inputs read-only and its
  output writable (`[true, true, false]`), so by the footprint's route: this module imports
  MojoProof/Kernels/VaddIntro.lean, so `foot`, its equation and `fam` are aliases of its
  `vaddIntroF`, `vaddIntroF_of` and `vaddIntro_safe`; it has no `apart` or `obs`; the file is
  MojoProof/Kernels/VaddIntro.lean's `Kernels.vaddIntro` (the kernel takes no count: the
  launch's 1,024 threads index the 1000 cells by the footprint's literal bound), its digest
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
(`Witness.mem`: every cell 0,
the buffers the kernel only reads read-only), not the test's data. -/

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
       (4, List.replicate 10 0)]
      [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'safe_vector_addition_vector_addition6A6A_793e5fe36a195e73.safe_at' depends on axioms:
[propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms safe_vector_addition_vector_addition6A6A_793e5fe36a195e73.safe_at

example : MojoProof.Kernels.vaddIntro.prog.sha256 = "6fd12f5270853dbefabc0df2c20399074517774419d7a3119e43d046f68849e6" := rfl

/-! `safe_vector_addition_vector_addition6A6A_4343bce2f2bfb847.safe_at`:
the IR's kernel `@vector_addition_vector_addition6A6A_4343bce2f2bfb847`
safe at the test's geometry and sizes, read by the witness step
(`launch2 4 1 256 1`, its buffer sizes and integer arguments), zero-filled memory
(`Witness.mem`: every cell 0,
the buffers the kernel only reads read-only), not the test's data. -/

mojo_safe safe_vector_addition_vector_addition6A6A_4343bce2f2bfb847 :=
    MojoProof.Kernels.vaddIntro.prog MojoProof.Kernels.vaddIntro.fn_0
  at (launch2 4 1 256 1)
    [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
     .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
     .agg [Witness.ptr 3, .agg [.agg [.agg []], .agg [.agg []]]]]
    (Witness.mem MojoProof.Kernels.vaddIntro.prog.layout
      [(4, List.replicate 1000 0),
       (4, List.replicate 1000 0),
       (4, List.replicate 1000 0)]
      [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'safe_vector_addition_vector_addition6A6A_4343bce2f2bfb847.safe_at' depends on axioms:
[propext, Classical.choice, Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms safe_vector_addition_vector_addition6A6A_4343bce2f2bfb847.safe_at
