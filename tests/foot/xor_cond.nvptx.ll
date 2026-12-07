; Written by hand for MojoProofTest/FootXor.lean, not compiled: thread i (the global index
; ctaid.x * ntid.x + tid.x) with i < %2 copies the source's float at cell i to the destination's
; cell i when not ((i <u %3) xor ((i and %3) == 0)), the branch's condition the xor of two
; comparisons and true (bitonic_global_step's shape: %39 = xor i1 %38, true of
; %38 = xor i1 %37, %23).
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define dso_local ptx_kernel void @xor_cond(ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %1, i32 noundef %2, i32 noundef %3) #0 {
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
  %19 = and i64 %16, %18
  %20 = icmp sge i64 %16, %17
  br i1 %20, label %30, label %21

21:                                               ; preds = %4
  %22 = icmp eq i64 %19, 0
  %23 = icmp ult i64 %16, %18
  %24 = xor i1 %23, %22
  %25 = xor i1 %24, true
  br i1 %25, label %26, label %30

26:                                               ; preds = %21
  %27 = getelementptr inbounds float, ptr %6, i64 %16
  %28 = load float, ptr %27, align 4, !invariant.load !0
  %29 = getelementptr inbounds float, ptr %8, i64 %16
  store float %28, ptr %29, align 4
  br label %30

30:                                               ; preds = %26, %21, %4
  ret void
}

declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!0 = !{}
