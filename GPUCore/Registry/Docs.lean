module

public import GPUCore.Evidence

/-!
# The pinned documents of the registry

The documents the registry entries of `GPUCore.Registry.NVIDIA`, `GPUCore.Registry.AMD` and
`GPUCore.Registry.Khronos` quote, and the AMD memory-model texts (`amdgpuUsage`,
`amdgpuMemoryModel`, `hsaPsa`). Each `Doc` carries the sha256 digest of its normalized pinned text;
the text and the stored digest stay outside the repository, and `scripts/gpucore_quotes.py check` verifies
the digests and finds every quote in its text (the owner's rule).
The digests are written as one literal each, in the form `scripts/gpucore_quotes.py` reads.
-/

@[expose] public section

namespace GPUCore.Registry

/-- The pinned document `ptx-isa`: the PTX ISA 9.5 page
(https://docs.nvidia.com/cuda/parallel-thread-execution/index.html), dated 2026-11-02. -/
def ptx : Doc := ⟨"ptx-isa", "PTX ISA 9.5, page dated 2026-11-02", "68d852d6d4e59a40510ae6bc0f4fad64ca6677d60212eb9a19912ef4d0d0ee8f"⟩

/-- The pinned document `cuda-guide-5.9`: the CUDA Programming Guide's §5.9 page, CUDA C++ Execution
model
(https://docs.nvidia.com/cuda/cuda-programming-guide/05-appendices/cuda-cpp-execution-model.html),
dated 2026-10-31. -/
def cuda : Doc := ⟨"cuda-guide-5.9", "CUDA Programming Guide 13.5, §5.9 page dated 2026-10-31", "46ccf83f71e23f7491d5b2c9dfb319c392f8f93e4c06ad9e67c96a25f5d290c7"⟩

/-- The pinned document `cdna4-isa`: the AMD Instinct CDNA4 ISA Reference Guide (PDF), dated
5-August-2025. -/
def cdna4 : Doc := ⟨"cdna4-isa", "AMD Instinct CDNA4 ISA Reference Guide, 5-August-2025", "1e7fbcbf3bb1d49092c15699c9d555c37465b96b0234b8e0db3150ae3ff3bf74"⟩

/-- The pinned document `amdgpu-exec-sync`: LLVM's AMDGPU Execution Synchronization document at
llvm-project 373d1cb2 (llvm/docs/AMDGPUExecutionSynchronization.md, the barrier model). -/
def llvm : Doc := ⟨"amdgpu-exec-sync", "LLVM main 373d1cb2, llvm/docs/AMDGPUExecutionSynchronization.md", "8db5c0c6f9339fa48c9c729b13ac3b88f1f55d003b18844c488a9d992604ceaa"⟩

/-- The pinned document `vulkan-mm`: the Vulkan memory model appendix at Vulkan-Docs 825e9b73
(appendices/memorymodel.adoc). -/
def vulkan : Doc := ⟨"vulkan-mm", "Vulkan 1.4.369, Vulkan-Docs 825e9b73, appendices/memorymodel.adoc", "0f8a3d9ee8d3046584ea9b7a12c279e94856d3f7b9584990caa822b24ca45807"⟩

/-- The pinned document `amdgpu-usage`: LLVM's User Guide for AMDGPU Backend at llvm-project
373d1cb2 (llvm/docs/AMDGPUUsage.md), whose section "Memory Model GFX942" maps the scoped memory
model to GFX942 code. -/
def amdgpuUsage : Doc := ⟨"amdgpu-usage", "LLVM main 373d1cb2, llvm/docs/AMDGPUUsage.md (Memory Model GFX942)", "02ee436c3f856ffa0952f66d5655e2eca1dd7a48a7cd8df845855d6b1a1bba7f"⟩

/-- The pinned document `amdgpu-mm`: LLVM's AMDGPU memory model document at llvm-project 373d1cb2
(llvm/docs/AMDGPUMemoryModel.md), the scoped AMDGPU model on its own. -/
def amdgpuMemoryModel : Doc := ⟨"amdgpu-mm", "LLVM main 373d1cb2, llvm/docs/AMDGPUMemoryModel.md", "b81179aeeb5855050e451c274dc654c27e1dfd86a69ddfa157cb1fbc8cb187c5"⟩

/-- The pinned document `hsa-psa-1.2`: the HSA Platform System Architecture Specification 1.2,
dated 2018-05-07, chapter 3, the HSA Memory Consistency Model (candidate executions, coherent order,
scoped synchronization order, HSA-happens-before). -/
def hsaPsa : Doc := ⟨"hsa-psa-1.2", "HSA Platform System Architecture Specification 1.2, 2018-05-07, chapter 3 HSA Memory Consistency Model", "fde183a91e29ffaf3ac9e29e8a6a8598532057b4608b56022b71a6b7f0e3c078"⟩

end GPUCore.Registry
