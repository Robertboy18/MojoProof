# Licensed under the Apache License v2.0 with LLVM Exceptions (the repository's LICENSE).
"""Compile the Triton kernels of tests/triton to LLVM IR, with no GPU.

Run with Triton 3.9.0 (Python 3.12):

    CUDA_VISIBLE_DEVICES= TRITON_DISABLE_LINE_INFO=1 python gen.py <outdir> [cuda | hip]

At the target `cuda` (the default) each kernel is compiled by `triton.compile(ASTSource(...),
target=GPUTarget("cuda", 80, 32))`, with the job's number of warps, and its `llir` (Triton's LLVM
IR after its LLVM passes, before the NVPTX backend) is written to `<outdir>/<name>.ll`. At the
target `hip` (with `HIP_VISIBLE_DEVICES= ROCR_VISIBLE_DEVICES=` too) the jobs of `AMD_JOBS`, the
vector add and `iota_kernel`, are compiled by `GPUTarget("hip", "gfx942", 64)`, and their `llir`
(before the AMDGPU backend) is written to `<outdir>/<name>_gfx942.ll`. A `d8` or `d16` variant
marks the three pointers divisible by 8 or 16 bytes and the count by 16 (`tt.divisibility`), which
is how Triton specializes a launch on aligned tensors, so the vector forms `.v2` and `.v4` appear.

The `vadd_other_*` jobs witness the members of the predicated family (MojoProof.LLVM.PredAsm) that
the plain vector add does not: `add_other_kernel` loads `x` with `other=y`, a tensor, so its load
of `x` sets its outputs from operands (`mov` or tied) and its load of `y` sets them to zero. With
16-bit elements one lane is a `.b16` access (constraint `c`) and with more elements per thread
Triton packs two of them in each 32-bit word; with 64-bit elements a lane is `.b64`.
MojoProofTest/Triton.lean checks that every member of the family occurs in these files.

`iota_kernel` stores each element's own index, one predicated store and no load, so its paths
have no `phi` (a load's expansion joins its two values with one): MojoProofTest/Triton.lean
proves its footprint family (`mojo_foot`) on Triton's index `or disjoint (shl ctaid.x 7)
(and tid.x 127)`.
"""
import sys
import triton
import triton.language as tl
from triton.compiler import ASTSource
from triton.backends.compiler import GPUTarget


@triton.jit
def add_kernel(x_ptr, y_ptr, out_ptr, n_elements, BLOCK_SIZE: tl.constexpr):
    pid = tl.program_id(axis=0)
    offs = pid * BLOCK_SIZE + tl.arange(0, BLOCK_SIZE)
    mask = offs < n_elements
    x = tl.load(x_ptr + offs, mask=mask)
    y = tl.load(y_ptr + offs, mask=mask)
    tl.store(out_ptr + offs, x + y, mask=mask)


@triton.jit
def add_other_kernel(x_ptr, y_ptr, out_ptr, n_elements, BLOCK_SIZE: tl.constexpr):
    pid = tl.program_id(axis=0)
    offs = pid * BLOCK_SIZE + tl.arange(0, BLOCK_SIZE)
    mask = offs < n_elements
    y = tl.load(y_ptr + offs, mask=mask)
    x = tl.load(x_ptr + offs, mask=mask, other=y)
    tl.store(out_ptr + offs, x + y, mask=mask)


@triton.jit
def iota_kernel(out_ptr, n_elements, BLOCK_SIZE: tl.constexpr):
    offs = tl.program_id(axis=0) * BLOCK_SIZE + tl.arange(0, BLOCK_SIZE)
    tl.store(out_ptr + offs, offs, mask=offs < n_elements)


@triton.jit
def row_sum_kernel(x_ptr, out_ptr, n_cols, stride, BLOCK: tl.constexpr):
    row = tl.program_id(0)
    cols = tl.arange(0, BLOCK)
    mask = cols < n_cols
    x = tl.load(x_ptr + row * stride + cols, mask=mask, other=0.0)
    tl.store(out_ptr + row, tl.sum(x, axis=0))


VADD = {"x_ptr": "*fp32", "y_ptr": "*fp32", "out_ptr": "*fp32", "n_elements": "i32",
        "BLOCK_SIZE": "constexpr"}
ROWSUM = {"x_ptr": "*fp32", "out_ptr": "*fp32", "n_cols": "i32", "stride": "i32",
          "BLOCK": "constexpr"}
IOTA = {"out_ptr": "*i32", "n_elements": "i32", "BLOCK_SIZE": "constexpr"}
D16 = {(i,): [["tt.divisibility", 16]] for i in range(4)}
D8 = {**{(i,): [["tt.divisibility", 8]] for i in range(3)}, (3,): [["tt.divisibility", 16]]}


def vadd(ty):
    """The vector add's signature with elements of type `ty`."""
    return {**VADD, "x_ptr": "*" + ty, "y_ptr": "*" + ty, "out_ptr": "*" + ty}


# name, kernel, signature, constexprs, attrs, number of warps
JOBS = [
    ("vadd_b128", add_kernel, VADD, {"BLOCK_SIZE": 128}, {}, 4),
    ("vadd_b1024", add_kernel, VADD, {"BLOCK_SIZE": 1024}, {}, 4),
    ("vadd_b1024_d16", add_kernel, VADD, {"BLOCK_SIZE": 1024}, D16, 4),
    ("rowsum_b128", row_sum_kernel, ROWSUM, {"BLOCK": 128}, {}, 4),
    ("vadd_other_f32", add_other_kernel, VADD, {"BLOCK_SIZE": 128}, {}, 4),
    ("vadd_other_f16", add_other_kernel, vadd("fp16"), {"BLOCK_SIZE": 128}, {}, 4),
    ("vadd_other_bf16", add_other_kernel, vadd("bf16"), {"BLOCK_SIZE": 128}, {}, 4),
    ("vadd_other_f64", add_other_kernel, vadd("fp64"), {"BLOCK_SIZE": 128}, {}, 4),
    ("vadd_other_f32_d8", add_other_kernel, VADD, {"BLOCK_SIZE": 64}, D8, 1),
    ("vadd_other_f32_d16", add_other_kernel, VADD, {"BLOCK_SIZE": 128}, D16, 1),
    ("vadd_other_f64_d16", add_other_kernel, vadd("fp64"), {"BLOCK_SIZE": 64}, D16, 1),
    ("vadd_other_f16_d8", add_other_kernel, vadd("fp16"), {"BLOCK_SIZE": 128}, D8, 1),
    ("vadd_other_f16_d16", add_other_kernel, vadd("fp16"), {"BLOCK_SIZE": 256}, D16, 1),
    ("iota_b128", iota_kernel, IOTA, {"BLOCK_SIZE": 128}, {}, 4),
]

# the jobs compiled at the target `hip`: the vector add and the iota, at their NVPTX jobs' options
AMD_JOBS = [job for job in JOBS if job[0] in ("vadd_b128", "iota_b128")]

if __name__ == "__main__":
    out = sys.argv[1]
    amd = sys.argv[2:] == ["hip"]
    if sys.argv[2:] not in ([], ["cuda"], ["hip"]):
        sys.exit("usage: python gen.py <outdir> [cuda | hip]")
    target = GPUTarget("hip", "gfx942", 64) if amd else GPUTarget("cuda", 80, 32)
    for name, fn, sig, consts, attrs, warps in AMD_JOBS if amd else JOBS:
        name = name + "_gfx942" if amd else name
        k = triton.compile(ASTSource(fn=fn, signature=sig, constexprs=consts, attrs=attrs),
                           target=target, options={"num_warps": warps})
        with open(f"{out}/{name}.ll", "w") as f:
            f.write(k.asm["llir"])
        print(name, len(k.asm["llir"].splitlines()))
