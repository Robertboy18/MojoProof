; Written by hand for MojoProofTest/FootXor.lean, not compiled: thread i (the global index
; ctaid.x * ntid.x + tid.x) with i < %1, and p = i xor %2 below %1 and above i (the guard of
; xor_swap and bitonic_global_step's swap), loads the buffer's i64 words at cells i and p and
; branches on their signed comparison; on true it stores each at the other's cell (the swap).
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define dso_local ptx_kernel void @cmp_swap(ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %0, i32 noundef %1, i32 noundef %2) #0 {
  %4 = load { ptr, { { i64 }, { {} } } }, ptr %0, align 8
  %5 = extractvalue { ptr, { { i64 }, { {} } } } %4, 0
  %6 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %7 = zext i32 %6 to i64
  %8 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %9 = sext i32 %8 to i64
  %10 = mul i64 %7, %9
  %11 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %12 = zext i32 %11 to i64
  %13 = add i64 %10, %12
  %14 = sext i32 %1 to i64
  %15 = sext i32 %2 to i64
  %16 = xor i64 %13, %15
  %17 = icmp slt i64 %16, %14
  %18 = icmp sgt i64 %16, %13
  %19 = select i1 %18, i1 %17, i1 false
  %20 = icmp sge i64 %13, %14
  br i1 %20, label %29, label %21

21:                                               ; preds = %3
  br i1 %19, label %22, label %29

22:                                               ; preds = %21
  %23 = getelementptr inbounds i64, ptr %5, i64 %13
  %24 = load i64, ptr %23, align 8
  %25 = getelementptr inbounds i64, ptr %5, i64 %16
  %26 = load i64, ptr %25, align 8
  %27 = icmp sgt i64 %24, %26
  br i1 %27, label %28, label %29

28:                                               ; preds = %22
  store i64 %26, ptr %23, align 8
  store i64 %24, ptr %25, align 8
  br label %29

29:                                               ; preds = %28, %22, %21, %3
  ret void
}

declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
