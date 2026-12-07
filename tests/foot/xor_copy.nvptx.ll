; Written by hand for MojoProofTest/FootXor.lean, not compiled: thread i (the global index
; ctaid.x * ntid.x + tid.x) with i < %2, and p = i xor %3 below %2 and above i (the guard of
; bitonic_global_step's swap, a select of the two), copies the source's float at cell p to the
; destination's cell i.
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define dso_local ptx_kernel void @xor_copy(ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %1, i32 noundef %2, i32 noundef %3) #0 {
  %5 = load { ptr, { { i64 }, { {} } } }, ptr %0, align 8
  %6 = extractvalue { ptr, { { i64 }, { {} } } } %5, 0
  %7 = load { ptr, { { i64 }, { {} } } }, ptr %1, align 8
  %8 = extractvalue { ptr, { { i64 }, { {} } } } %7, 0
  %9 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %10 = zext i32 %9 to i64
  %11 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %12 = sext i32 %11 to i64
  %13 = mul i64 %10, %12
  %14 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %15 = zext i32 %14 to i64
  %16 = add i64 %13, %15
  %17 = sext i32 %2 to i64
  %18 = sext i32 %3 to i64
  %19 = xor i64 %16, %18
  %20 = icmp slt i64 %19, %17
  %21 = icmp sgt i64 %19, %16
  %22 = select i1 %21, i1 %20, i1 false
  %23 = icmp sge i64 %16, %17
  br i1 %23, label %29, label %24

24:                                               ; preds = %4
  br i1 %22, label %25, label %29

25:                                               ; preds = %24
  %26 = getelementptr inbounds float, ptr %6, i64 %19
  %27 = load float, ptr %26, align 4, !invariant.load !0
  %28 = getelementptr inbounds float, ptr %8, i64 %16
  store float %27, ptr %28, align 4
  br label %29

29:                                               ; preds = %25, %24, %4
  ret void
}

declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!0 = !{}
