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
Triton's vector add with blocks of 128 elements (`mojo_safe`, at the runs its checked paths
admit, and the entry block's branch by `mojo_obl`) and Triton's iota with blocks of 128
(`mojo_foot`, at every launch, arguments and memory its footprint admits).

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
- The predicated global loads and stores: `@p ld.global[.vN].bW` with its outputs set first to
  zero or to an operand, and `@p st.global[.vN].bW`, for one lane of 16, 32 or 64 bits or two or
  four lanes of 32 bits or two of 64, and a load by tied operands of two or four 32-bit words
  (`PredAsm.all`, 20 templates). Each of the 20 occurs in a file of `tests/triton`
  (`MojoProofTest.Triton.witnessed`). Each call is expanded into
  `br i1 %p`, one `load` or `store` of all its lanes with the alignment of the access size, and
  for a load a `phi` of the loaded value and the value of the false predicate. `mojo_import`
  checks that the program's module is the expansion of the parsed module and that the parsed
  module prints back to the file.

The fourteen test files import with no preprocessing: vector add with blocks of 128 and 1024,
the second also with 16-byte divisible pointers, so its accesses are `.v4`, a row sum with blocks
of 128, nine vector adds whose load of `x` takes `other=y` (fp32, fp16, bf16 and fp64, at
alignments of 4, 8 and 16 bytes), which call the members the first four do not, and an iota with
blocks of 128 (`out[i] = i`, one predicated store, no load).

## Triton's index in the footprint

`Kernel.footOf` reads the 32-bit global index (`Kernel.isGidx32`) in the forms Triton writes,
for every program, by three facts about words (MojoProof/Sem/Index.lean): a `shl` by `k` is a
multiplication by `2 ^ k` when nothing is shifted out (`intBin_shl_ofNat`, any flags), an `or` of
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

`MojoProofTest.Triton.vadd128_safe.safe`: for every launch, argument list and memory whose
pointers name only its own blocks, the vector add with blocks of 128 is `Kernel.Safe` at the
runs its checked paths admit (`Kernel.Admits`), the spec-free theorem `mojo_safe` gives every
kernel in its fragment. Its axioms are Lean's three. The admission holds at one launch
(`MojoProofTest.Triton.vadd128_admits`, by `decide +kernel`): one block of 128 threads at the
count 4, one choice and one oracle (`vadd128_safe_at`: `Kernel.Safe` there); no other launch is
shown to pass it.

`MojoProofTest.Triton.iota128_safe`: for every launch of its footprint's launch test (one
dimension, blocks of 128 threads as `"nvvm.reqntid"` asks, at most the stride 128, and
`grid.x * 128 < 2 ^ 31`), every arguments and memory of its caller's
side (`Kernel.Foot.Pre`: the output a buffer of `n` words) and every admission, Triton's iota
with blocks of 128 is `Kernel.Safe` (`mojo_foot`, `Kernel.safe_of_foot_ok`). It covers one
program; the reading of the index it rests on is for all programs. Two witnesses show its
premises satisfiable, both at one block of 128 threads in a grid of one block: `iota128_safe.wit`
(the one `mojo_foot` picks, the least count, `n = 0`, an output of no bytes) and
`MojoProofTest.Triton.iota128_wit128` (`n = 128`, above each thread's number, an output of 512
zero bytes); each is the premises only. The family applied to the second is checked in the test
file.

`MojoProofTest.Triton.vadd128_entry_do_idx` and `vadd128_entry_join_idx` (by `mojo_obl`): for
every valid one-dimensional launch of at most `2 ^ 31` threads, thread `k` below the thread count
whose index `ctaid.x * 128 + tid.x` is `k` with `tid.x < 128`, and a frame whose `%3` is a count
`n < 2 ^ 31`, the vector add's entry block branches to the first load's block (label 23) when
`k < n` and to its join block (label 24) when `n ≤ k`. Their corollaries `vadd128_entry_do` and
`vadd128_entry_join` take blocks of 128 threads instead (`Launch.oneDim_thread`).

The pairs `Kernel.isStride32_eval`/`_val` and `Kernel.isTid32_eval`/`_val` (and
`Kernel.isGidx32_eval`/`_val` over them, like the 64-bit `Kernel.isGidx_eval`/`_val`) stay two
lemmas each: the `_eval` lemma (MojoProof/Kernels/FootEvalGidx.lean) reads a value when there is
one, on any path whose blocks exit without `phi`s; the `_val` lemma
(MojoProof/Kernels/FootHold.lean) shows the value exists, and needs the path's blocks ordered
(`Kernel.ordered`). Neither statement gives the other.

## What is left

- Triton's forms outside the family, refused as inline assembly: `.b8` lanes (8-bit elements),
  loads with no predicate (a mask known true) and outputs first set to a nonzero constant (an
  integer `other`); on 105 compiles (seven dtypes, five alignments, scalar and tensor `other`)
  these were the only others.

- The footprint of a kernel that loads (the vector adds). Each expanded load joins the loaded
  value and the false predicate's value with a `phi`, so every path of the vector add exits a
  block with `phi`s before its last (`Exit.phi`), and `Kernel.pathAccs` refuses such a path
  (`Kernel.pathAccs_phi`). That is not the only refusal. Measured on the vector add's 8 paths
  by `Kernel.oblOk`, `Kernel.pathObls` and `Kernel.pathStores` at the count as the scalar and the
  three buffers (`#guard`s in `MojoProofTest/Triton.lean`): every path also fails
  `Kernel.pathObls`, at the obligations `Cond.ok` of block 24's `bitcast` of the `phi`
  register `%15` and of block 27's `bitcast` of `%18`, its `fadd` and the sum's `bitcast` to
  `i32`, and the four paths that store fail `Kernel.pathStores` (the stored `i32` is that
  `bitcast`). `Kernel.total` and `Kernel.defV` read no `phi`'s register, no `castAt` and no
  `fbin`.

  The plan "replace the premise 'no `phi` exit' (219 theorems under MojoProof/Kernels/) by 'a
  register no `phi` sets keeps its value across the exit'" was not carried out, for two reasons.
  First, it cannot keep `Kernel.resolve_lastWith`'s statement under a premise on the path. Its
  `.inl r` case says that an operand resolving to a register no block of the path sets has the
  path's start's value of it; a `phi`'s register (`%15`, read by block 24) resolves to `.inl 15`
  as well, since `Kernel.chaseReg` reads summaries and no summary sets a `phi`'s register, and
  after the exit it holds the `phi`'s value. `Kernel.resolve` does not know which registers
  `phi`s set, so the weaker rule (`Valuation.intoWith_regs_keep`, at a register with
  `Func.phiSets fn r = false`, which the loop theorems already use at a path's last edge,
  `Kernel.resAt_head`) is a premise on each register chased, not on the path: `.inl r` would need
  the side condition `Func.phiSets fn r = false`, which a reader of a parameter can discharge (no
  parameter is a `phi`'s register, a test of the function) and `Kernel.keyOf_lastWith`'s callers
  cannot. Second, it would not give the vector add a footprint: the obligations above need the
  `phi`'s value, the incoming operand of the edge the path takes (the load's node, or the
  constant 0), and the rule lets only the registers no `phi` sets cross the exit.

  What covers both is a chase that follows a `phi`'s register to its incoming operand on the
  path's edge (the operands `SState.phiConds` already reads for the exit's obligations): either
  `Kernel.resolve` takes the function and the path's labels (its callers `Kernel.nodeOf`,
  `Kernel.keyOf` and every reader change signature), or `Kernel.footOf` reads each path through
  per-edge summaries whose registers hold the edge's `phi` entries, with one lemma that a walk
  (`WalkWith`) has the same valuations along both and the safety theorem (`Kernel.safe_of_foot`,
  `Kernel.Foot.step_of_foot`) moved to the per-edge paths; and then `Kernel.total` and
  `Kernel.defV` read a `bitcast` of a word of its width and an `fbin` of floats. Either changes
  the readers' definitions under MojoProof/Kernels/; not started, a design to settle first.
- The elementwise spec (`mojo_kernel ... map2`, `Kernel.sound_map2`) takes Mojo's `byval`
  buffer structs; Triton passes `ptr addrspace(1)` parameters (and two trailing scratch
  pointers). mojo_obl now evaluates Triton's index nodes (`shl`, `and`, `or disjoint`, the
  `sext`): `MojoProofTest.Triton.vadd128_entry_do` and `vadd128_entry_join` prove the entry
  block's branch at `k < n` and `n ≤ k`. What each thread's `Ret` still needs: mojo_ret at
  `k < n` gets the first load's pointer (register 14, a `getelementptr` of a `[4 x i8]` element,
  Triton's byte-typed address where Mojo's is `float`, read after the `phi` exit) as a
  `Classical.choose` term rather than a pointer into the buffer, and stops at that load
  (scratch probe, not in the repository); the loads are `i32` loads of a buffer that holds floats
  (`Mem.Holds` at `.fp .float`), the sum is stored as an `i32` through two `bitcast`s; and the
  general twin of `Kernel.sound_map2` for raw pointers, with a
  precondition whose closed arguments are the pointers themselves (`Map2.Pre` names the structs
  of `Map2.args`).
- Blocks of 1024: each thread has 8 elements, so 24 masked accesses and 2^24 paths for the path
  enumeration (the checker does not know that the three accesses of one element branch on one
  `i1`); the `.v4` file has 6 accesses, but its loads join `zeroinitializer` of a struct of four
  `i32`, an aggregate constant, and the symbolic values (`SVal`: a register, an integer, a node,
  `null`) have no aggregate constant.
- Reductions (the row sum): `shfl.sync.bfly`, the barrier and Triton's `@global_smem`, an
  `external` `[0 x i8]` global in shared memory (dynamic shared memory), are outside the block
  checker's one-line fragment; Mojo's GEMV uses the segment machinery with hand proofs.
