; ModuleID = 'test_cumsum_gpu.mojo'
source_filename = "test_cumsum_gpu.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: norecurse
define dso_local ptx_kernel void @cumsum_serial_float32_False_False_False_2b853b00(ptr noundef nonnull readonly byval({ ptr, { { i64, i64, i64 }, { i64, i64, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64, i64, i64 }, { i64, i64, {} } } }) %1, ptr noundef nonnull readonly byval({ ptr, { { i64, i64 }, { i64, {} } } }) %2, i32 noundef %3) #0 {
  %5 = load { ptr, { { i64, i64, i64 }, { i64, i64, {} } } }, ptr %1, align 8
  %6 = load { ptr, { { i64, i64, i64 }, { i64, i64, {} } } }, ptr %0, align 8
  %7 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %6, 0
  %8 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %6, 1, 1, 0
  %9 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %6, 1, 1, 1
  %10 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %5, 0
  %11 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %5, 1, 0, 0
  %12 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %5, 1, 0, 1
  %13 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %5, 1, 0, 2
  %14 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %5, 1, 1, 0
  %15 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %5, 1, 1, 1
  %16 = sext i32 %3 to i64
  %17 = call i64 @llvm.smin.i64(i64 %16, i64 %12)
  %18 = call i64 @llvm.smax.i64(i64 %17, i64 0)
  %19 = icmp slt i64 %13, 0
  %20 = icmp eq i64 %13, 0
  %21 = select i1 %20, i64 1, i64 %13
  %22 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %23 = zext i32 %22 to i64
  %24 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %25 = zext i32 %24 to i64
  %26 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %27 = sext i32 %26 to i64
  %28 = mul i64 %25, %27
  %29 = add i64 %28, %23
  %30 = icmp slt i64 %29, 0
  %31 = xor i1 %19, %30
  %32 = mul i64 %11, %13
  %33 = icmp sge i64 %29, %32
  br i1 %33, label %34, label %35

34:                                               ; preds = %4
  br label %68

35:                                               ; preds = %4
  %36 = sdiv i64 %29, %21
  %37 = mul i64 %36, %13
  %38 = sub i64 %29, %37
  %39 = icmp ne i64 %38, 0
  %40 = and i1 %31, %39
  %41 = select i1 %40, i64 1, i64 0
  %42 = sub i64 %36, %41
  %43 = select i1 %20, i64 0, i64 %42
  %44 = mul i64 %43, %8
  %45 = mul i64 %43, %14
  %46 = select i1 %40, i64 %13, i64 0
  %47 = add i64 %38, %46
  %48 = select i1 %20, i64 0, i64 %47
  br label %49

49:                                               ; preds = %53, %35
  %50 = phi i64 [ 0, %35 ], [ %56, %53 ]
  %51 = phi float [ 0.000000e+00, %35 ], [ %62, %53 ]
  %52 = icmp slt i64 %50, %18
  br i1 %52, label %53, label %67

53:                                               ; preds = %49
  %54 = icmp eq i64 %50, %18
  %55 = add i64 %50, 1
  %56 = select i1 %54, i64 %50, i64 %55
  %57 = mul i64 %50, %15
  %58 = add i64 %45, %57
  %59 = add i64 %58, %48
  %60 = getelementptr inbounds float, ptr %10, i64 %59
  %61 = load float, ptr %60, align 4, !invariant.load !1
  %62 = fadd contract float %51, %61
  %63 = mul i64 %50, %9
  %64 = add i64 %44, %63
  %65 = add i64 %64, %48
  %66 = getelementptr inbounds float, ptr %7, i64 %65
  store float %62, ptr %66, align 4
  br label %49

67:                                               ; preds = %49
  br label %68

68:                                               ; preds = %67, %34
  ret void
}

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.smin.i64(i64, i64) #1

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.smax.i64(i64, i64) #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #2

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #2

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #2

attributes #0 = { norecurse "nvvm.maxntid"="256" "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none) }
attributes #2 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
