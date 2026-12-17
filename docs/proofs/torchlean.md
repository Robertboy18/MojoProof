# TorchLean's staged matrix product as LLVM IR (a plan)

TorchLean cites: commit 41562cf0, `Kernel/` under `TorchLean/CUDA/`.

## The artifact

`Kernel/Matmul/Launch.lean:83` (`Variant.choose`) sends a product to the staged kernel when
`64 ≤ m`, `64 ≤ p`, the tiling is representable (`Kernel/Matmul/Staged.lean:316`) and the product
has `2 ^ 18` entries or a right operand whose columns are not contiguous (`right.outer ≠ 1`, which
`k = 0` also meets). The smallest such problem with `k > 0` is
`Problem.batched 1 64 2 64 false true` (`Kernel/Matmul.lean:144`): one 64 × 2 by 2 × 64 product, the
right one transposed. tests/foot/torchlean_staged.cu is `Staged.source .binary32 s false`
(`Kernel/Matmul/Staged.lean:1520`), byte for byte (sha256 `387fd5f2…`). `launch`
(`Kernel/Matmul/Launch.lean:112-130`) gives it 256 threads in blocks of 256, 4096 output entries and
the extents 128 and 128; the threads are also the kernel's count operand
(`Kernel/Matmul/Launch.lean:97`), which the text's guard requires to be 256.

clang 15.0.7 compiles it for `sm_80` (`-O2`, device only, no CUDA headers;
tests/foot/torchlean_staged_prelude.h gives the command and the four declarations the text takes
from NVIDIA's headers) to tests/foot/torchlean_staged.nvptx.ll (sha256 `ec8b3b49…`, a six-line
header added). `-ffp-contract=off` and the default give the same bytes: the text writes every
product and sum as an intrinsic. At `k = 2` the kernel has one round, no loop and no `__fadd_rn`:
each output is two `llvm.fma.f32` calls, the first adding `+0.0`.

## What is proved and what is not

Proved: nothing about this kernel. The importer reads the file up to its first semantic gap;
MojoProofTest/TorchLeanStaged.lean pins that refusal. To read that far the importer now takes
the marker `tail` in a function with no `alloca` or `byval` parameter (LangRef's promise that the
callee does not access the caller's stack frame holds there, as the frame has no such value; the
token check leaves the marker out, `Parser.St.drop`). It also takes three forms the file has past
the refusal, each tested on its own in MojoProofTest/Import.lean and
MojoProofTest/ImportText.lean: the module flags `wchar_size` at a positive integer and
`nvvm-reflect-ftz` (`MD.flagRuleWhy`), and `!llvm.ident` of one-string nodes (`MD.namedWhy`).

Not proved: TorchLean's theorem (`Staged.source_denotes`, `Kernel/Matmul/Staged.lean:1540`) is
about the CUDA text under `Kernel.CUDA.Block.Denotes`, whose compilation is an explicit contract;
nothing here connects it to this IR, or the IR to the PTX the native build loads.

## The label "LLVM IR"

The file is LLVM 15's textual IR, as clang writes it before the NVPTX backend runs: not what the
native build makes (step 4) and not PTX. LLVM 15 spells some forms that later versions upgrade on
reading; the importer reads the current LangRef's forms.

