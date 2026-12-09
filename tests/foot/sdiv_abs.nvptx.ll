; Written by hand for MojoProofTest/RepeatRead.lean, not compiled: thread i (the global index
; ctaid.x * ntid.x + tid.x) with i < %2 stores s / d to the destination's cell i, at
; s = select (%2 == 0), 0, (i / e + ((i xor e) >> 63)) for e = select (%2 == 0), 1, %2 (the
; quotient rounded down of repeat_interleave's index arithmetic, at most 2 ^ 42 + 1 in absolute
; value, so not the smallest i64) and d = select (c == 0), 1, c for c the destination's cell i,
; which may be -1. Divisions are signed; >> is arithmetic. The source's cell i is loaded and not
; used.
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define dso_local ptx_kernel void @sdiv_abs(ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %1, i64 noundef %2) #0 {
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
  %16 = icmp sge i64 %15, %2
  br i1 %16, label %32, label %17

17:                                               ; preds = %3
  %18 = icmp eq i64 %2, 0
  %19 = select i1 %18, i64 1, i64 %2
  %20 = sdiv i64 %15, %19
  %21 = xor i64 %15, %19
  %22 = ashr i64 %21, 63
  %23 = add i64 %20, %22
  %24 = select i1 %18, i64 0, i64 %23
  %25 = getelementptr inbounds i64, ptr %5, i64 %15
  %26 = load i64, ptr %25, align 8
  %27 = icmp eq i64 %26, 0
  %28 = select i1 %27, i64 1, i64 %26
  %29 = getelementptr inbounds i64, ptr %7, i64 %15
  %30 = load i64, ptr %29, align 8
  %31 = sdiv i64 %24, %28
  store i64 %31, ptr %25, align 8
  br label %32

32:                                               ; preds = %17, %3
  ret void
}

declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
