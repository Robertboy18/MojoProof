# Triton kernels through the LLVM IR importer

Lean: `MojoProof/LLVM/Parser.lean` (Triton's syntax), `MojoProof/LLVM/Asm.lean` (`PredAsm`, the
predicated loads and stores), `MojoProof/LLVM/Expand.lean` (`Func.expandAsm`), and the start's
checks in `MojoProof/Sem/Thread.lean` (`Func.check`). Tests: `MojoProofTest/Triton.lean` on the
files of `tests/triton/` (made by `tests/triton/gen.py` with Triton 3.9.0 for
`GPUTarget("cuda", 80, 32)`, no GPU), the parser's refusals and round trip in
`MojoProofTest/Main.lean`, and the `tail` rule's in `MojoProofTest/Import.lean`. Trusted:
docs/TRUST.md, T4 (the parser's third normalization), T12 (the promises of Triton's syntax) and
T25 (the meaning of the predicated templates).

**Scope.** The importer reads every module of Triton's NVIDIA backend that uses only the syntax
below and the subset Mojo's kernels use, and `Kernel.footOf` reads Triton's 32-bit index in every
program; both are readings for all programs. The theorems proved are each for one program:
Triton's vector add with blocks of 128 elements (`mojo_foot`, at every launch, arguments and
memory its footprint admits; `mojo_safe`, at the runs its checked paths admit; the entry block's
branch by `mojo_obl`) and Triton's iota with blocks of 128 (`mojo_foot`).

## What the importer reads

- `tail call`, refused in a function with an `alloca` or a `byval` parameter (elsewhere the
  marker promises nothing); `tail` before another instruction, `musttail` and `notail` are
  refused.
- A call's attribute group `#n`, of `nounwind` and `convergent` only.
- `zext nneg` and `uitofp nneg`, poison on an operand with its sign bit set (`Val.nneg`).
- `local_unnamed_addr` and `unnamed_addr` on a function, and an unlabeled entry block.
- `nofree`, `readnone`, `readonly`, `writeonly`, `captures(none)` and `nocapture` on a parameter
  the function never uses (Triton's two trailing scratch pointers).
- `mustprogress` on an intrinsic that completes alone, and the module flag `nvvm-reflect-ftz` (its
  reader `__nvvm_reflect` refused).
- The predicated global loads and stores of `PredAsm.all` (20 templates, T25). Each of the 20 occurs
  in a file of `tests/triton` (`MojoProofTest.Triton.witnessed`); the converse is not checked, and
  Triton writes forms outside the family (What is left), which are refused. Six members
  (`Asm.clobber?`), a store's call that names a result, a data layout that pads the lanes
  (`PredAsm.packed`), and every module whose explicit triple names no entry of the target table
  (`nvptx64`, `Module.tripleBad`) or whose layout differs from each of NVPTX's layouts at a field
  LangRef's "Data Layout" defines (`Target.layoutBad`: `p42:32:32`, `f128:64` and `i32:32:128` are
  refused) or with no layout line (LangRef's defaults), with or without inline assembly, are
  refused. Each other call is expanded into a branch around one access of all its lanes (T25).
  `mojo_import` checks that the program's module is the expansion of the parsed module and that the
  parsed module prints back to the file.

Ten of the fourteen test files import with no preprocessing: vector add with blocks of 128 and
1024, the second also with 16-byte divisible pointers, so its accesses are `.v4`, a row sum with
blocks of 128, five vector adds whose load of `x` takes `other=y` (fp32, fp16 and bf16, with
accesses of 2, 4, 8 and 16 bytes: fp16's and bf16's scalar `.b16` at alignment 2), and an iota
with blocks of 128 (`out[i] = i`, one predicated store, no load). The other four (`other=y` at
fp64, and at fp32 of two and four lanes) call refused members (tests/triton/REFUSALS.tsv).

## Triton's index in the footprint

`Kernel.footOf` reads the 32-bit global index (`Kernel.isGidx32`) in the forms Triton writes,
for every program, by three facts about words (MojoProof/Sem/Index.lean): a `shl` by `k < w` is a
multiplication by `2 ^ k` when twice the product is below `2 ^ w`, so no bit is shifted out and
the sign bit stays clear (`intBin_shl_ofNat`, any flags: `shl nsw i8 64, 1` shifts out no bit but
sets the sign bit, and is poison), an `or` of
two words with no common bit is their sum (`intBin_or_ofNat`, with or without `disjoint`), and
an `and` with `2 ^ j - 1` keeps a word below `2 ^ j` (`intBin_and_mask`). The literal stride
(`Kernel.fnStride`) is the first `mul` of `ctaid.x` by a positive literal or the first `shl` of
it by a literal `k` below 31, `2 ^ k`; the product is `ctaid.x` times it, by a `mul` or by a
`shl` (`Kernel.isStride32`); `tid.x` may be masked by `2 ^ j - 1` with the stride at most `2 ^ j`
(`Kernel.isTid32`, `Kernel.maskLit`: the launch test asks `block.x ≤ C`, so `tid.x < 2 ^ j`,
`Kernel.Foot.tid_lt`); the two are joined by `add`, or by `or` when the stride is a power of two
(`Kernel.strideTwo`); and the `sext` of that 32-bit index, below `2 ^ 31`, is keyed like its
`zext` (`Kernel.indexKey`). Triton's `or disjoint (shl ctaid.x 7) (and tid.x 127)` is one case.

## What is proved

`MojoProofTest.TritonFoot.vadd128_foot`: for every launch of its footprint's launch test (one
dimension, blocks of 128 threads as `"nvvm.reqntid"` asks, `grid.x * 128 < 2 ^ 31`), every
arguments and memory of its caller's side (`Kernel.Foot.Pre` of the footprint of the paths read on
their edges: the buffers `%0` and `%1` read and `%2` written, 4-aligned in the global space, and
the count `%3`, a 32-bit word below `2 ^ 31`) and every admission, Triton's vector add with blocks
of 128 is `Kernel.Safe` (`mojo_foot`, `Kernel.safe_of_edges_ok`). It covers one program, not the
values stored. Its witness `vadd128_foot.wit` (one block of 128 threads, the count 0) shows the
premises satisfiable, and `vadd128_foot_at4` applies it at the count 4 (`vadd128_pre4`). Neither
it nor `vadd128_safe.safe` below gives the other: it takes any admission but asks the caller's
side and the launch test.

`mojo_foot` reads `Kernel.safe_of_edges` (MojoProof/Kernels/FootStep.lean:295, decided form
MojoProof/Kernels/FootDec.lean:652): `Kernel.safe_of_foot`'s statement at a footprint of
`paths.map (Kernel.edges fn)`, the edges passing `Kernel.edgesOk` (each entry of a `phi` on an edge
the operand of a `Cond.ok` among the block's conditions). On the edge from `l` to the path's next
block `d`, a summary `S` exiting by `Exit.phi c d₁ d₂` is `Summary.edge fn l d S`
(MojoProof/Kernels/FootEdge.lean): the exit `Exit.cond c d₁ d₂` and, before `S.regs`, each `phi`
of `d` with its operand for `l` in `S`'s terms (`Summary.phiRegs`). `enter` evaluates the operands
before it sets a register, so the edge enters the same valuation (`Summary.intoWith_edge`), and a
walk along a path is one along its edges with the same entry valuations, last block and
guards (`Kernel.walk_edges`, `Kernel.lastWith_edges`, `Kernel.guard_edges`). The readers read a
same-width `bitcast` between words and floats and an `fbin` of such floats (`Kernel.floatR` at
`Kernel.wordR`, `Kernel.castFW`). `Kernel.safe_of_foot` and its forms are corollaries
(`Kernel.edges_of_foot`). The tree check `Kernel.treeOk` (MojoProof/Kernels/FootSafe.lean:37)
also tries `pathTree` with `Cond.bool (.int 1 1)`, the condition of a `br` into a block with
`phi`s, at each block (`Kernel.withTrue`); a walk with that constant is one without
(`Kernel.treeOk_sound`).

The values (MojoProof/Kernels/FootAdd.lean, every program): a same-width `bitcast` of a word to a
float is FloatLib's decoding of its bits (`SNode.eval_bitcast_ofBits`), one of a float to a word
keeps its bits (`SNode.eval_bitcast_toBits`), and an `fadd` with at most `contract` of two words'
floats, neither operand an `fmul contract`'s (`SVal.prods`; otherwise `contract` admits the fused
value too), is FloatLib's `Model.add` through `deliver`, which replaces a NaN only
(`SNode.eval_fadd_ofBits`). In MojoProofTest/TritonFoot.lean, at every valuation of the kernel whose
`%16` and `%18` are 32-bit words, `%16` no `fmul contract`'s, block 27 sets `%22`, the word the
store writes, to the bits of `deliver` of their floats' sum (a NaN sum becomes the oracle's NaN,
whose bits may differ; `vadd128_sum27`); at thread 0 of `vadd128_foot_at4`'s launch, the first path
walks on its edges, at whose last block `%22` is the bits of `deliver` of the sum of the floats of
the words 1 and 5 it loads (`vadd128_sum0`, a test).

The raw-pointer twin of `Kernel.sound_map2` (MojoProof/Kernels/FootRaw.lean) is
`Kernel.sound_ptrs`, `Kernel.sound_mapNWith` at no structs, each parameter a scalar, as
`Kernel.sound_map2With` is it at three structs and one scalar. `Kernel.sound_ptrs_foot` takes
the memory's and the attributes' premises from the caller's side `Kernel.Foot.Pre` of a footprint;
the caller gives the start at every address choice, the cells apart and `Kernel.Rets`,
`Kernel.sound_map2`'s `H` with the arguments in the frame's registers, from each `m₀` with `m`'s
block `o`. `Kernel.sound_ptrs_add` reads `Elem.Out` at `Model.add`'s bytes as TorchLean's `x + y`
without NaNs, `x` and `y` tied to the memory only through `Kernel.Rets`;
`Kernel.sound_ptrs_add_bufs` takes them as the floats the memory holds in two blocks
(`Mem.Holds`), so the output is the sum of the input blocks' contents (`Mem.tensor`). All are for
every kernel. The vector add is the last one's instance (`F = vadd128_foot.foot`,
`cell k = 4 * k`), one kernel's proof (`MojoProofTest.TritonFoot.vadd128_add`): from the caller's
side (buffers, fits, distinct blocks: `Kernel.Foot.Pre.buffer`), a test launch of at least `N`
threads and no NaN, at every count `N ≤ 2 ^ 31 - 128` (`vadd128_shape`, `vadd128_launch`). In
`Kernel.Rets` (`vadd128_rets`) each thread's `Ret` is mojo_ret's on a path chosen by hand: the
first below `N` (`vadd128_ret_lt`), the eighth from `N` on (`vadd128_ret_ge`). The start is
`Kernel.Foot.Pre.start`, the loads' `.int 32` reading is the `.fp` one (`Mem.Holds.int_iff_fp`);
at the count 4 every premise holds (`vadd128_add4`).

`MojoProofTest.Triton.vadd128_safe.safe`: for every launch, argument list and memory whose
pointers name only its own blocks, the vector add with blocks of 128 is `Kernel.Safe` at the
runs its checked paths admit (`Kernel.Admits`), the spec-free theorem `mojo_safe` gives every
kernel in its fragment. Its axioms are Lean's three. The admission holds at one launch
(`MojoProofTest.Triton.vadd128_admits`, by `decide +kernel`: one block of 128 threads at the count
4, one choice and one oracle; `vadd128_safe_at`); no other launch is shown to pass it.

`MojoProofTest.Triton.iota128_safe`: for every launch of its footprint's launch test (one
dimension, blocks of 128 threads, at most the stride 128, `grid.x * 128 < 2 ^ 31`), every
arguments and memory of its caller's side (the output a buffer of `n` words) and every
admission, Triton's iota with blocks of 128 is `Kernel.Safe` (`Kernel.safe_of_foot_ok`), one
program. Its witnesses at one block of 128 threads: `iota128_safe.wit` (`n = 0`) and
`MojoProofTest.Triton.iota128_wit128` (`n = 128`), at which the test file applies the family.

`MojoProofTest.Triton.vadd128_entry_do_idx` and `vadd128_entry_join_idx` (by `mojo_obl`): for
every valid one-dimensional launch of at most `2 ^ 31` threads, thread `k` below the thread count
whose index `ctaid.x * 128 + tid.x` is `k` with `tid.x < 128`, and a frame whose `%3` is a count
`n < 2 ^ 31`, the entry block branches to the first load's block (label 23) when `k < n` and to
its join block (label 24) when `n ≤ k`; `vadd128_entry_do` and `vadd128_entry_join` take blocks of
128 threads instead (`Launch.oneDim_thread`).

`Kernel.isStride32_eval`/`_val`, `Kernel.isTid32_eval`/`_val` and `Kernel.isGidx32_eval`/`_val`
stay pairs: the `_eval` lemma (MojoProof/Kernels/FootEvalGidx.lean) reads a value when there is
one, on paths whose blocks exit without `phi`s; the `_val` lemma (MojoProof/Kernels/FootHold.lean)
shows it exists, on ordered paths (`Kernel.ordered`). Neither gives the other.

## What is left

- Triton's forms outside the family, refused as inline assembly: `.b8` lanes (8-bit elements),
  loads with no predicate (a mask known true) and outputs first set to a nonzero constant (an
  integer `other`); on 105 compiles (seven dtypes, five alignments, scalar and tensor `other`)
  these were the only others.
- The vector add's paths themselves: each expanded load joins its two values with a `phi`, so
  `Kernel.pathAccs` refuses them (`Kernel.pathAccs_phi`); `mojo_foot` reads the edges only when
  `Kernel.footOf` refuses the paths, so it gives the footprints it gave before. On their
  edges `Kernel.footOf` still refuses the three eight-path `vadd_other` files the importer reads
  (bf16, f16, f32): on the four paths that skip the first load, `Kernel.oblOk` does not resolve
  the register their entry edge sets to 0. `mojo_safe … at` (`Kernel.footRoute`) has no edges
  route.
- Blocks of 1024: 8 elements a thread, so 24 masked accesses and 2^24 paths (the checker does not
  know that one element's three accesses branch on one `i1`); the route by blocks is chosen and its
  layers 1 and 2 built (`dag.md`); the `.v4` file's loads join `zeroinitializer` of a struct of
  four `i32`, an aggregate constant, which `SVal` lacks.
- Reductions (the row sum): `shfl.sync.bfly`, the barrier and Triton's `@global_smem`, an
  `external` `[0 x i8]` shared global, are outside the block checker's one-line fragment; Mojo's
  GEMV uses the segment machinery with hand proofs.
