; ModuleID = 'test_conv2d_sm100_column.mojo'
source_filename = "test_conv2d_sm100_column.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: norecurse
define dso_local ptx_kernel void @cudnn_filter_fcrs_to_krsc_float32_1_6e66d10b(ptr noundef nonnull readonly byval({ ptr, { { i64, i64, i64, i64 }, { i64, i64, i64, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64, i64, i64, i64 }, { i64, i64, i64, {} } } }) %1, i32 noundef %2, i32 noundef %3, i32 noundef %4) #0 {
  %6 = load { ptr, { { i64, i64, i64, i64 }, { i64, i64, i64, {} } } }, ptr %1, align 8
  %7 = load { ptr, { { i64, i64, i64, i64 }, { i64, i64, i64, {} } } }, ptr %0, align 8
  %8 = extractvalue { ptr, { { i64, i64, i64, i64 }, { i64, i64, i64, {} } } } %7, 0
  %9 = extractvalue { ptr, { { i64, i64, i64, i64 }, { i64, i64, i64, {} } } } %6, 0
  %10 = mul i32 %2, %3
  %11 = icmp eq i32 %2, 0
  %12 = select i1 %11, i32 1, i32 %2
  %13 = icmp eq i32 %12, 0
  %14 = select i1 %13, i32 1, i32 %12
  %15 = icmp eq i32 %10, 0
  %16 = select i1 %15, i32 1, i32 %10
  %17 = icmp eq i32 %16, 0
  %18 = select i1 %17, i32 1, i32 %16
  %19 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %20 = mul i32 %19, 256
  %21 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %22 = add i32 %20, %21
  %23 = zext i32 %22 to i64
  %24 = getelementptr inbounds float, ptr %9, i64 %23
  %25 = icmp uge i32 %22, %4
  br i1 %25, label %26, label %27

26:                                               ; preds = %5
  br label %47

27:                                               ; preds = %5
  %28 = udiv i32 %22, %18
  %29 = select i1 %17, i32 0, i32 %28
  %30 = urem i32 %22, %18
  %31 = select i1 %17, i32 0, i32 %30
  %32 = select i1 %15, i32 0, i32 %29
  %33 = select i1 %15, i32 0, i32 %31
  %34 = udiv i32 %33, %14
  %35 = select i1 %13, i32 0, i32 %34
  %36 = urem i32 %33, %14
  %37 = select i1 %13, i32 0, i32 %36
  %38 = select i1 %11, i32 0, i32 %35
  %39 = select i1 %11, i32 0, i32 %37
  %40 = mul i32 %32, %10
  %41 = mul i32 %39, %3
  %42 = add i32 %40, %41
  %43 = add i32 %42, %38
  %44 = zext i32 %43 to i64
  %45 = getelementptr inbounds float, ptr %8, i64 %44
  %46 = load float, ptr %45, align 4, !invariant.load !1
  store float %46, ptr %24, align 4
  br label %47

47:                                               ; preds = %27, %26
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
