; ModuleID = 'test_cumsum_gpu.mojo'
source_filename = "test_cumsum_gpu.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: norecurse
define dso_local ptx_kernel void @cumsum_row_chain_clear_f8baf2a1(ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %0, i32 noundef %1) #0 {
  %3 = load { ptr, { { i64 }, { {} } } }, ptr %0, align 8
  %4 = extractvalue { ptr, { { i64 }, { {} } } } %3, 0
  %5 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %6 = zext i32 %5 to i64
  %7 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %8 = zext i32 %7 to i64
  %9 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %10 = sext i32 %9 to i64
  %11 = mul i64 %8, %10
  %12 = add i64 %11, %6
  %13 = getelementptr inbounds i64, ptr %4, i64 %12
  %14 = sext i32 %1 to i64
  %15 = icmp slt i64 %12, %14
  br i1 %15, label %16, label %17

16:                                               ; preds = %2
  store i64 0, ptr %13, align 8
  br label %18

17:                                               ; preds = %2
  br label %18

18:                                               ; preds = %17, %16
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "nvvm.maxntid"="128" "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
