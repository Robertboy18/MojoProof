; Written by hand for MojoProofTest/FootGep.lean, not compiled: thread i (the global index
; ctaid.x * ntid.x + tid.x) with i < %2 copies the source's float at cell i to the destination's
; cell i, the source read through the global pointer `addrspacecast` gives of its generic base.
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define dso_local ptx_kernel void @cast_copy(ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %1, i32 noundef %2) #0 {
  %4 = load { ptr, { { i64 }, { {} } } }, ptr %0, align 8
  %5 = extractvalue { ptr, { { i64 }, { {} } } } %4, 0
  %6 = load { ptr, { { i64 }, { {} } } }, ptr %1, align 8
  %7 = extractvalue { ptr, { { i64 }, { {} } } } %6, 0
  %8 = addrspacecast ptr %5 to ptr addrspace(1)
  %9 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %10 = zext i32 %9 to i64
  %11 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %12 = sext i32 %11 to i64
  %13 = mul i64 %10, %12
  %14 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %15 = zext i32 %14 to i64
  %16 = add i64 %13, %15
  %17 = sext i32 %2 to i64
  %18 = icmp sge i64 %16, %17
  br i1 %18, label %24, label %19

19:                                               ; preds = %3
  %20 = getelementptr inbounds float, ptr addrspace(1) %8, i64 %16
  %21 = load float, ptr addrspace(1) %20, align 4, !invariant.load !0
  %22 = getelementptr inbounds float, ptr %7, i64 %16
  store float %21, ptr %22, align 4
  br label %24

24:                                               ; preds = %19, %3
  ret void
}

declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!0 = !{}
