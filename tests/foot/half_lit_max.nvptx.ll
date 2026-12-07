; Written by hand for MojoProofTest/FootFits.lean, not compiled: half_copy.nvptx.ll with the
; source read at the literal cell 2 ^ 61 - 2 (a float, so a source of 2 ^ 63 - 4 bytes, below the bound) instead of
; cell i / 2; thread i with i < %2 copies it to the destination's cell i.
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define dso_local ptx_kernel void @half_copy(ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %1, i32 noundef %2) #0 {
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
  %17 = icmp slt i64 %15, %16
  br i1 %17, label %18, label %23

18:                                               ; preds = %3
  %19 = udiv i64 %15, 2
  %20 = getelementptr inbounds float, ptr %5, i64 2305843009213693950
  %21 = load float, ptr %20, align 4, !invariant.load !0
  %22 = getelementptr inbounds float, ptr %7, i64 %15
  store float %21, ptr %22, align 4
  br label %23

23:                                               ; preds = %18, %3
  ret void
}

declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!0 = !{}
