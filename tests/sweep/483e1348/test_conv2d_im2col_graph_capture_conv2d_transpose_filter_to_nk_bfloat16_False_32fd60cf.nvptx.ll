; ModuleID = 'test_conv2d_im2col_graph_capture.mojo'
source_filename = "test_conv2d_im2col_graph_capture.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: norecurse
define dso_local ptx_kernel void @conv2d_transpose_filter_to_nk_bfloat16_False_32fd60cf(ptr noundef nonnull readonly byval({ ptr, { { {}, {}, {}, {} }, { {}, {}, {}, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64, i64 }, { i64, {} } } }) %1, i32 noundef %2, i32 noundef %3, i32 noundef %4, i32 noundef %5, i32 noundef %6) #0 {
  %8 = load { ptr, { { i64, i64 }, { i64, {} } } }, ptr %1, align 8
  %9 = load { ptr, { { {}, {}, {}, {} }, { {}, {}, {}, {} } } }, ptr %0, align 8
  %10 = extractvalue { ptr, { { {}, {}, {}, {} }, { {}, {}, {}, {} } } } %9, 0
  %11 = extractvalue { ptr, { { i64, i64 }, { i64, {} } } } %8, 0
  %12 = sext i32 %4 to i64
  %13 = trunc i64 %12 to i32
  %14 = sext i32 %3 to i64
  %15 = mul i64 %14, %12
  %16 = trunc i64 %15 to i32
  %17 = sext i32 %2 to i64
  %18 = mul i64 %17, %14
  %19 = mul i64 %18, %12
  %20 = icmp eq i32 %16, 0
  %21 = icmp eq i32 %13, 0
  %22 = select i1 %20, i32 1, i32 %16
  %23 = select i1 %21, i32 1, i32 %13
  %24 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %25 = zext i32 %24 to i64
  %26 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %27 = zext i32 %26 to i64
  %28 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %29 = sext i32 %28 to i64
  %30 = mul i64 %27, %29
  %31 = add i64 %30, %25
  %32 = trunc i64 %31 to i32
  %33 = getelementptr inbounds bfloat, ptr %11, i64 %31
  %34 = sext i32 %5 to i64
  %35 = sext i32 %6 to i64
  %36 = trunc i64 %35 to i32
  %37 = icmp eq i32 %36, 0
  %38 = select i1 %37, i32 1, i32 %36
  %39 = mul i64 %34, %35
  %40 = icmp sge i64 %31, %39
  br i1 %40, label %41, label %42

41:                                               ; preds = %7
  br label %77

42:                                               ; preds = %7
  %43 = udiv i32 %32, %38
  %44 = select i1 %37, i32 0, i32 %43
  %45 = zext i32 %44 to i64
  %46 = trunc i64 %45 to i32
  %47 = mul i64 %45, %35
  %48 = sub i64 %31, %47
  %49 = trunc i64 %48 to i32
  %50 = icmp sge i64 %48, %19
  br i1 %50, label %51, label %52

51:                                               ; preds = %42
  store bfloat 0.000000e+00, ptr %33, align 2
  br label %76

52:                                               ; preds = %42
  %53 = udiv i32 %49, %22
  %54 = select i1 %20, i32 0, i32 %53
  %55 = zext i32 %54 to i64
  %56 = mul i64 %55, %15
  %57 = sub i64 %48, %56
  %58 = trunc i64 %57 to i32
  %59 = udiv i32 %58, %23
  %60 = select i1 %21, i32 0, i32 %59
  %61 = zext i32 %60 to i64
  %62 = mul i64 %61, %12
  %63 = sub i64 %57, %62
  %64 = trunc i64 %55 to i32
  %65 = mul i32 %64, 20480
  %66 = trunc i64 %61 to i32
  %67 = mul i32 %66, 4096
  %68 = add i32 %65, %67
  %69 = trunc i64 %63 to i32
  %70 = mul i32 %69, 64
  %71 = add i32 %68, %70
  %72 = add i32 %71, %46
  %73 = sext i32 %72 to i64
  %74 = getelementptr inbounds bfloat, ptr %10, i64 %73
  %75 = load bfloat, ptr %74, align 2, !invariant.load !1
  store bfloat %75, ptr %33, align 2
  br label %76

76:                                               ; preds = %52, %51
  br label %77

77:                                               ; preds = %76, %41
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
