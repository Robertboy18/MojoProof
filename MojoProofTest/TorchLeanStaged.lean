import MojoProof.LLVM.Quote

/-!
# TorchLean's staged matrix product, compiled to LLVM IR, at the importer

tests/foot/torchlean_staged.nvptx.ll is clang 15.0.7's LLVM IR (`-O2 -ffp-contract=off`, sm_80) of
tests/foot/torchlean_staged.cu, the CUDA text TorchLean's
`TorchLean.Kernel.Matmul.Staged.source .binary32 s false` gives at
`s = Problem.batched 1 64 2 64 false true`, the smallest problem with `k > 0` that TorchLean's
`Matmul.Variant.choose` sends to the staged kernel; tests/foot/torchlean_staged_prelude.h holds the
declarations the text takes from NVIDIA's headers and the command. The importer reads the file's
`tail` calls (its function has no `alloca` or `byval` parameter) and refuses it at its
`!nvvm.annotations` entry (which precedes its module flags and `!llvm.ident`), which makes the
function a kernel by the key `kernel` where this library reads a kernel as `define ptx_kernel` only;
past it the file holds `!tbaa` attachments, the function attribute `readnone` and
`llvm.nvvm.barrier0`, none of which this library reads (docs/proofs/torchlean.md), and
`llvm.fma.f32`, which it reads since `Intrinsic.fma`.

This module imports no kernel and adds no definition: it pins the importer's first refusal of the
file, through `mojo_import`, which reads it under `tests/foot` with its `MANIFEST.tsv` digest.
-/

namespace MojoProofTest.TorchLeanStaged

/-- error: mojo_import: torchlean_staged.nvptx.ll is outside the subset: unsupported: the
!nvvm.annotations entry !0 on @torchlean_kernel, which is no ptx_kernel definition of this module:
this library reads the keys of an entry as properties of a kernel (PTX ISA 9.5, sections 11.3.1,
11.5.2 and 11.5.3: .entry, .maxntid, .reqntid), and does not read the key kernel as making a
function a kernel (a kernel is written define ptx_kernel) -/
#guard_msgs (whitespace := lax) in
set_option mojo_import.root "tests/foot" in
mojo_import "torchlean_staged.nvptx.ll" as staged

end MojoProofTest.TorchLeanStaged
