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
branch by `mojo_obl`), Triton's iota with blocks of 128 (`mojo_foot`) and the three `vadd_other`
files, binary32, binary16 and bfloat16 (`mojo_foot` each, instantiated at the count 4): these
are safety. The vector add's and the three files' outputs equal TorchLean's add at a count `N`
on launches that pass the footprint's launch test (one row of blocks of 128 threads) with at least
`N` threads, at memory of the footprint's caller's side whose two input buffers hold the tensors,
with no NaN sum (`Kernel.Foot.sound_add`, below); such launches exist at every `N ≤ 2^31 - 128`.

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
  (`nvptx64` or `amdgpu9.42`, `Module.tripleBad`) or whose layout differs from each of NVPTX's layouts at a field
  LangRef's "Data Layout" defines (`Target.layoutBad`: `p42:32:32`, `f128:64`, `i32:32:128` and
  `n64:32:16` are refused, and `f80:128` by a policy stricter than LLVM's, which gives `x86_fp80` 16
  bytes without it too) or with no layout line (LangRef's defaults), with or without inline
  assembly, are refused. Each other call is expanded into a branch around one access of all its
  lanes (T25). `mojo_import` checks that the program's module is the expansion of the parsed module
  and that the parsed module prints back to the file.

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
`shl` (`Kernel.isStride32`); `tid.x` may be masked by `2 ^ j - 1` with `2 ^ j` at least the stride or the
bound on the block that the launch check asks, whichever is less (`Kernel.isTid32`,
`Kernel.maskCap` at `Kernel.blockCap`: the launch test asks `block.x ≤ C`, and the launch check
`block.x` at most the bound, so `tid.x < 2 ^ j`, `Kernel.Foot.tid_cap`); the two are joined by `add`, or by `or` when the stride is a power of two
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
premises satisfiable, and `vadd128_foot_at128` applies it at the count 128 (`vadd128_wit128`,
`mojo_pre`). Neither it nor `vadd128_safe.safe` gives the other: it takes any admission but asks
the caller's side and the launch test.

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
whose bits may differ; `vadd128_sum27`; `vadd128_sum0` tests it at thread 0 of the count 4).

The raw-pointer twin of `Kernel.sound_map2` (MojoProof/Kernels/FootRaw.lean) is
`Kernel.sound_ptrs`, `Kernel.sound_mapNWith` at no structs, each parameter a scalar, as
`Kernel.sound_map2With` is it at three structs and one scalar. `Kernel.sound_ptrs_foot` takes
the memory's and the attributes' premises from the caller's side `Kernel.Foot.Pre` of a footprint;
the caller gives the start at every address choice, the cells apart and `Kernel.Rets`,
`Kernel.sound_map2`'s `H` with the arguments in the frame's registers, from each `m₀` with `m`'s
block `o`. `Kernel.sound_ptrs_add` reads `Elem.Out` at `Model.add`'s bytes as TorchLean's `x + y`
without NaNs, `x` and `y` tied to the memory only through `Kernel.Rets`. All are for every
kernel. `Kernel.Foot.sound_add` (MojoProof/Kernels/FootSum.lean), its observed output the sum of
the tensors the input blocks hold (`Mem.Holds`, `Mem.tensor`), is the add's theorem at
every float format and every required block size `C` dividing `2^31` (`hC`, a hypothesis of this
library, not PTX's; every instance has `C = 128`) for a store of `x + y` or `y + x` (`x + y` with no
NaN sum, `Model.add_comm_of_not_isNaN`): from the caller's side (each buffer and its fit:
`Kernel.Foot.Pre.buffer`; their distinct blocks: `Pre`'s field `apart`), a test launch of at least
`N` threads and no NaN. `Kernel.Rets` is `Kernel.rets_of_bufs` at one fact per path, a `Ret` or
`Kernel.Parts`, by `mojo_add_parts` (its order check tested at `vadd128Out`, `vadd128Swap`); the
tree check finds each thread's path. The start is `Kernel.Foot.Pre.start`, the loads' word reading
is the `.fp` one (`Mem.Holds.int_iff_fp`). Its
instances are the vector add (`MojoProofTest.TritonFoot.vadd128_add`, `cell k = 4 * k`, at every
count `N ≤ 2 ^ 31 - 128`: `vadd128_shape`, `vadd128_launch`) and
`MojoProofTest.TritonOther.other32_add`, `other16_add`, `otherBf16_add`, the three `vadd_other`
files (one `fadd` at the format, no `fpext`), with launches at every count `N ≤ 2^31 - 128`
(`other32_launch`, `other16_launch`, `otherBf16_launch`); every premise holds at the counts 4
(`vadd128_add4`, `other32_add4`, `other_add4`) and 128 (`vadd128_add128`, `other_add128`), each
the sum; `vadd128_foot_at4`, `other_foot_at4`, `vadd128_foot_at128` and `other_foot_at128` are
`Kernel.Safe` only.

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
`MojoProofTest.Triton.iota128_wit128` (`n = 128`), where the family is applied.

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
  `Kernel.footOf` refuses the paths, so it gives the footprints it gave before. `mojo_safe … at`
  (`Kernel.footRoute`) has no edges route.
- Blocks of 1024 (`dag.md`): 24 masked accesses a thread and 2^24 paths; the route by blocks has
  its layers 1 and 2 and its guards read at launches of at most `2^21` blocks; the `.v4` file's
  loads join an aggregate constant (`zeroinitializer` of four `i32`), which `SVal` lacks.
- Reductions (the row sum): `shfl.sync.bfly`, the barrier and Triton's `@global_smem`, an
  `external` `[0 x i8]` shared global, are outside the block checker's one-line fragment; Mojo's
  GEMV uses the segment machinery with hand proofs.

## gfx942 (AMD)

Nothing is proved for gfx942: no theorem names a `_gfx942` program. The importer reads both files
up to one intrinsic and refuses them there.

The files are `tests/triton/vadd_b128_gfx942.ll` and `iota_b128_gfx942.ll`. They are Triton 3.9.0's
vector add and iota with blocks of 128, compiled for `GPUTarget("hip", "gfx942", 64)` by
`python gen.py <outdir> hip`, with no GPU. Their digests and gen.py's are in
`tests/triton/MANIFEST.tsv`. Tests: `MojoProofTest/TritonAmd.lean`.

What the importer reads in them:

- **The target.** The target table (`LLVM.Target.all`) has a second entry, `Target.amdgpu`. Its
  architecture is `amdgpu9.42`, as Triton writes the triple `amdgpu9.42-amd-amdhsa`. Its one
  layout is the files' string, and its convention is `amdgpu_kernel`.
- **The layout.** `Sem.Layout.parse` reads every specification of the AMDGPU layout by LangRef's
  "Data Layout":
  - a pointer's index width (`p7:160:256:256:32`, kept in `ptrIdxs`);
  - `m:e`, `S32` and `A5`;
  - `G1`, the globals' address space (`globalSpace`);
  - `ni:7:8:9`, the non-integral spaces (`unstable`).

  `Target.diff` compares the index widths, the non-integral spaces and the globals' space too.
  A module that writes a pointer of a space whose index width is not its size, or of a
  non-integral space, is refused (`Module.spaceBad`). At the AMDGPU layout these are the buffer
  spaces 7, 8 and 9. The semantics computes a pointer's offsets at its size and reads every
  pointer as its address.
- **Calling conventions and attributes.** The importer reads `amdgpu_kernel` as a kernel
  (`Func.kernel`, `Program.entry`), `inreg` parameters, and `range` results on declarations.
- **The module flag.** It reads the flag `amdhsa_code_object_version`, which no instruction reads
  (`MD.flagsRead`).
- **Intrinsics.** `llvm.amdgcn.workitem.id.{x,y,z}` is read as `%tid` and
  `llvm.amdgcn.workgroup.id.{x,y,z}` as `%ctaid` (`Intrinsic.amdName`). This reading is trusted:
  LLVM's AMDGPUUsage is not on this machine.
- **Refusals.** A module of one target that holds another target's calling convention or
  intrinsic declaration is refused, and so is inline assembly outside NVPTX (`Module.foreignBad`,
  `Module.expandAsm`). The start refuses a kernel of another target's calling convention too, in
  a program built without the importer (`Func.check`, by `Module.foreignConv`). The intrinsic
  prefix is one rule at the module's target (`Module.foreignDecl`), run by the importer and, in a
  module whose triple is not NVPTX's, by the start at every function of the module and by the
  check of a declaration at its call; in an NVPTX module an AMDGPU name declares no member
  (`Func.declares` reads `Intrinsic.amdName` off NVPTX only), so a program built by hand whose
  NVPTX module declares `llvm.amdgcn.workitem.id.x` as `%tid.x` is refused at the start
  (`Func.declBad`) and at the dispatch (`Func.declares`), as at the import
  (`MojoProofTest.TritonAmd`). The check of an
  intrinsic declaration at its call also refuses one that holds what `Module.offTargetAt` refuses
  (as a `"target-cpu"` in its attribute group) in a module whose triple is not NVPTX's.

Both files are refused at `llvm.amdgcn.readfirstlane.i32` (`Func.declBad`, which compares that
whole name, with the reason in `tests/triton/REFUSALS.tsv`). The intrinsic returns its operand's
value at the lowest active lane of the wave. It is convergent, and gfx942's waves are 64 lanes
(`Target.amdgpu.wave`; `Target.nvptx.wave` is 32, PTX's `WARP_SZ`). The semantics has warps of 32
lanes: `% 32` and the warp width are written into the semantics and the symbolic checker. It has
no wave of 64 to read that lane from. With the call read as its operand and the declaration
dropped, each file imports, and `MojoProofTest.TritonAmd` checks this.

With the call so read, each kernel is refused at the start, at its attribute
`"amdgpu-no-workitem-id-x"` (`Attr.noIdBad`, in `Func.check`). Attribute group `#0` of both files
carries `"amdgpu-no-workitem-id-x"` and `"amdgpu-no-workgroup-id-x"` (with the `y` and `z` ones),
and the kernels call `llvm.amdgcn.workitem.id.x` and `llvm.amdgcn.workgroup.id.x`. AMDGPUUsage
("LLVM IR Attributes") reads each attribute as a promise that the function does not depend on the
intrinsic, and a call of it under the promise as undefined behavior of the program. The semantics
gives the call a defined value, so the start refuses a function with one of the six attributes in
a module that declares the intrinsic it names. This is a correct result: the two files as Triton
wrote them have no behavior this library may claim, whatever `readfirstlane` reads.

## What is left for gfx942

- **A wave of 64.** The width is a target datum, `Target.wave` (32 for NVPTX, 64 for gfx942),
  which the `readfirstlane` refusal reads. The grid's collectives (`Grid.fire`: shuffles,
  `redux.sync`, the warp operations, `mma`) still count lanes at 32: every one of them is an
  NVPTX intrinsic, which a gfx942 program cannot declare. The lane id, the shuffles' lane
  resolution and the confluence proofs would read it. `readfirstlane`
  returns its operand at the first active lane of the wave's `EXEC` mask (AMD Instinct MI300 ISA,
  `V_READFIRSTLANE_B32`), so it is not a rendezvous of all lanes: its meaning needs the wave's
  active mask. Until the semantics has one, the refusal stays. An oracle reading (any value) is
  sound but proves no safety: under it, two waves may store at one index.
- **The footprint.** Both programs' index is
  `(tid.x & 63) | (readfirstlane(tid.x) & 64) | (ctaid.x << 7)`, an `or disjoint`. The vector
  add's store is guarded by `readfirstlane(tid.x) & 128 == 0`. `tid.x - tid.x % 64` is not its
  value: in a `(48,4,1)` workgroup the second wave starts at linear work-item 64, whose `x` is 16,
  so `readfirstlane(tid.x)` is 16 there, while `tid.x - tid.x % 64` is 0 at every lane. With the
  work-items numbered x fastest, a nonempty `EXEC` mask whose first active lane is `a`, wave `w`
  of the workgroup and block width `B = block.x`, the value is `(64 w + a) % B`
  (`V_READFIRSTLANE_B32`), at every shape. A reader case needs this formula and so the active
  mask, which the semantics does not have: the refusal stays until it does.
- **The imports and the start.** Neither original entry imports: the importer refuses each file
  at its declaration of `llvm.amdgcn.readfirstlane.i32` (`Func.declBad`;
  MojoProofTest/TritonAmd.lean:94). With the call read as its operand and the declaration dropped
  (`noRfl`), each file imports (MojoProofTest/TritonAmd.lean:103), and neither modified entry
  passes the start's preflight, the check `Grid.start` runs first (`Func.check`): it refuses
  `@add_kernel` and `@iota_kernel` at `Attr.noIdBad`, the attribute `"amdgpu-no-workitem-id-x"`
  in a module that declares `llvm.amdgcn.workitem.id.x` (MojoProofTest/TritonAmd.lean:399). With
  the six ID attributes removed from group `#0`, the vector add's kernel is refused by the next
  check of the same preflight, the loop over its function attributes, at `mustprogress`
  (MojoProofTest/TritonAmd.lean:457); behind it in that loop are the `amdgpu-` strings of group
  `#0`, `"amdgpu-flat-work-group-size"="1,256"` among them, which `Func.check` refuses as outside
  `strAttrs` (MojoProof/Sem/Thread.lean). A gfx942 launch theorem would still need a meaning for
  `readfirstlane` (the wave's active mask, above), files whose kernels keep their ID promises or a
  reading of the promises, a reading of each function attribute of group `#0` that `Func.check`
  refuses (`mustprogress` the first, the `amdgpu-` strings) as changing no run or as what it says,
  `"amdgpu-flat-work-group-size"` as a launch limit (a block of more than 256 or fewer than 1
  work-items a launch failure), and the wave of 64 in the collectives.
