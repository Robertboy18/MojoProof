; Written by hand for MojoProofTest/FootXor.lean, not compiled: thread i (the global index
; ctaid.x * ntid.x + tid.x) with i < %1 stores to the destination's i32 cell i the count %1 when
; i == 0 and 7 otherwise, a `select` of two defined words on a comparison of two.
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define dso_local ptx_kernel void @select_store(ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %0, i32 noundef %1) #0 {
  %3 = load { ptr, { { i64 }, { {} } } }, ptr %0, align 8
  %4 = extractvalue { ptr, { { i64 }, { {} } } } %3, 0
  %5 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %6 = zext i32 %5 to i64
  %7 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %8 = sext i32 %7 to i64
  %9 = mul i64 %6, %8
  %10 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %11 = zext i32 %10 to i64
  %12 = add i64 %9, %11
  %13 = sext i32 %1 to i64
  %14 = icmp sge i64 %12, %13
  br i1 %14, label %19, label %15

15:                                               ; preds = %2
  %16 = icmp eq i64 %12, 0
  %17 = select i1 %16, i32 %1, i32 7
  %18 = getelementptr inbounds i32, ptr %4, i64 %12
  store i32 %17, ptr %18, align 4
  br label %19

19:                                               ; preds = %15, %2
  ret void
}

declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
