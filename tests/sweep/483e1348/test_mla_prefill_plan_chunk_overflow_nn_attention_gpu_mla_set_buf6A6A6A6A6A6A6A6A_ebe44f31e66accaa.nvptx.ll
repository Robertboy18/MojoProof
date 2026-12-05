; ModuleID = 'test_mla_prefill_plan_chunk_overflow.mojo'
source_filename = "test_mla_prefill_plan_chunk_overflow.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: norecurse
define dso_local ptx_kernel void @nn_attention_gpu_mla_set_buf6A6A6A6A6A6A6A6A_ebe44f31e66accaa(ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %0) #0 {
  %2 = load { ptr, { { {} }, { {} } } }, ptr %0, align 8
  %3 = extractvalue { ptr, { { {} }, { {} } } } %2, 0
  store i32 0, ptr %3, align 4
  ret void
}

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
