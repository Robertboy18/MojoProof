; Written by hand for MojoProofTest/FootBase.lean, not compiled: base_lit1.nvptx.ll with a dead
; sext of %2 (%16, which no effect, condition or store reads): thread i (the global index
; ctaid.x * ntid.x + tid.x) with i < 1 copies the source's float at its base (cell 0) to the
; destination's cell i. The sext faults when %2 is undef, so %2 is a footprint scalar.
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define dso_local ptx_kernel void @dead_sext(ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %1, i32 noundef %2) #0 {
  %4 = load { ptr, { { i64 }, { {} } } }, ptr %0, align 8
  %5 = extractvalue { ptr, { { i64 }, { {} } } } %4, 0
  %6 = load { ptr, { { i64 }, { {} } } }, ptr %1, align 8
  %7 = extractvalue { ptr, { { i64 }, { {} } } } %6, 0
  %8 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %9 = zext i32 %8 to i64
  %10 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %11 = sext i32 %10 to i64
  %12 = mul i64 %9, %11
  %13 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %14 = zext i32 %13 to i64
  %15 = add i64 %12, %14
  %16 = sext i32 %2 to i64
  %17 = icmp slt i64 %15, 1
  br i1 %17, label %18, label %21

18:                                               ; preds = %3
  %19 = load float, ptr %5, align 4, !invariant.load !0
  %20 = getelementptr inbounds float, ptr %7, i64 %15
  store float %19, ptr %20, align 4
  br label %21

21:                                               ; preds = %18, %3
  ret void
}

declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!0 = !{}
