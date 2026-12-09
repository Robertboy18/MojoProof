; Written by hand for MojoProofTest/RepeatRead.lean, not compiled: thread i (the global index
; ctaid.x * ntid.x + tid.x) with i < %1 stores q / d + i / d to the destination's cell i, at
; d = select (q == 0), 1, q for q = %1 (the shape of repeat_interleave's divisors), q / d an
; unsigned and i / d a signed division.
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define dso_local ptx_kernel void @div_sel(ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %0, i64 noundef %1) #0 {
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
  %13 = icmp sge i64 %12, %1
  br i1 %13, label %21, label %14

14:                                               ; preds = %2
  %15 = icmp eq i64 %1, 0
  %16 = select i1 %15, i64 1, i64 %1
  %17 = udiv i64 %1, %16
  %18 = sdiv i64 %12, %16
  %19 = add i64 %17, %18
  %20 = getelementptr inbounds i64, ptr %4, i64 %12
  store i64 %19, ptr %20, align 8
  br label %21

21:                                               ; preds = %14, %2
  ret void
}

declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
