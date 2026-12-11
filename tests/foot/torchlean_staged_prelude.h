// What torchlean_staged.cu needs beyond its own text, which assumes NVIDIA's CUDA headers: the two
// declaration specifiers, the thread and block registers, and the three functions it calls, each
// as the clang builtin that libdevice's definition reduces to (__nv_fadd_rn, __nv_fmaf_rn,
// __nv_uint_as_float). __syncthreads is a clang builtin (llvm.nvvm.barrier0).
//
// torchlean_staged.cu is, byte for byte, the text of TorchLean.Kernel.Matmul.Staged.source
// .binary32 s false (TorchLean 41562cf0), with s = Problem.batched 1 64 2 64 false true: one
// product of a 64 x 2 left operand stored row-major and a 2 x 64 right operand stored transposed.
// torchlean_staged.nvptx.ll is its compilation by clang 15.0.7, run in this directory:
//   clang -x cuda --cuda-device-only --cuda-gpu-arch=sm_80 -nocudainc -nocudalib -O2 -S -emit-llvm
//     -ffp-contract=off -include torchlean_staged_prelude.h torchlean_staged.cu
//     -o torchlean_staged.nvptx.ll
// with a comment header put before its first line. Without -ffp-contract=off the output has the
// same bytes: the text calls __fmaf_rn and __fadd_rn by name, so clang has no product and sum to
// fuse. The result is LLVM IR, not the PTX that NVRTC builds from the same text.
#define __global__ __attribute__((global))
#define __shared__ __attribute__((shared))
#include <__clang_cuda_builtin_vars.h>
static __attribute__((device)) inline float __fadd_rn(float a, float b) {
  return __nvvm_add_rn_f(a, b);
}
static __attribute__((device)) inline float __fmaf_rn(float a, float b, float c) {
  return __nvvm_fma_rn_f(a, b, c);
}
static __attribute__((device)) inline float __uint_as_float(unsigned int a) {
  return __builtin_bit_cast(float, a);
}
