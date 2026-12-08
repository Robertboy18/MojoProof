; Written by hand for MojoProofTest/ProdFoot.lean, not compiled: thread i (the global index
; ctaid.x * ntid.x + tid.x) with i < %1 * %2 * %3 (the branch on icmp sge taken as false; two mul
; of i64 words with no nuw or nsw flag, as in repeat_interleave's guard) loads the buffer's float
; at cell i, adds it to itself and stores the sum back to cell i.
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define dso_local ptx_kernel void @prod_guard(ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %0, i64 noundef %1, i64 noundef %2, i64 noundef %3) #0 {
  %5 = load { ptr, { { i64 }, { {} } } }, ptr %0, align 8
  %6 = extractvalue { ptr, { { i64 }, { {} } } } %5, 0
  %7 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %8 = zext i32 %7 to i64
  %9 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %10 = sext i32 %9 to i64
  %11 = mul i64 %8, %10
  %12 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %13 = zext i32 %12 to i64
  %14 = add i64 %11, %13
  %15 = mul i64 %1, %2
  %16 = mul i64 %15, %3
  %17 = icmp sge i64 %14, %16
  br i1 %17, label %22, label %18

18:                                               ; preds = %4
  %19 = getelementptr inbounds float, ptr %6, i64 %14
  %20 = load float, ptr %19, align 4
  %21 = fadd contract float %20, %20
  store float %21, ptr %19, align 4
  br label %22

22:                                               ; preds = %18, %4
  ret void
}

declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
