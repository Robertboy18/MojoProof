; ModuleID = 'vector_addition.mojo'
source_filename = "vector_addition.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: norecurse
define dso_local ptx_kernel void @vector_addition_vector_addition6A6A_4343bce2f2bfb847(ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %1, ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %2) #0 {
  %4 = load { ptr, { { {} }, { {} } } }, ptr %2, align 8
  %5 = extractvalue { ptr, { { {} }, { {} } } } %4, 0
  %6 = load { ptr, { { {} }, { {} } } }, ptr %1, align 8
  %7 = extractvalue { ptr, { { {} }, { {} } } } %6, 0
  %8 = load { ptr, { { {} }, { {} } } }, ptr %0, align 8
  %9 = extractvalue { ptr, { { {} }, { {} } } } %8, 0
  %10 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %11 = zext i32 %10 to i64
  %12 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %13 = sext i32 %12 to i64
  %14 = mul i64 %11, %13
  %15 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %16 = zext i32 %15 to i64
  %17 = add i64 %14, %16
  %18 = icmp slt i64 %17, 1000
  br i1 %18, label %19, label %28

19:                                               ; preds = %3
  %20 = trunc i64 %17 to i32
  %21 = sext i32 %20 to i64
  %22 = getelementptr inbounds float, ptr %9, i64 %21
  %23 = load float, ptr %22, align 4, !invariant.load !1
  %24 = getelementptr inbounds float, ptr %7, i64 %21
  %25 = load float, ptr %24, align 4, !invariant.load !1
  %26 = fadd contract float %23, %25
  %27 = getelementptr inbounds float, ptr %5, i64 %21
  store float %26, ptr %27, align 4
  br label %29

28:                                               ; preds = %3
  br label %29

29:                                               ; preds = %28, %19
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
