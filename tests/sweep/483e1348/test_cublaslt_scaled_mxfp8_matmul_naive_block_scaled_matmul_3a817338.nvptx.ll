; ModuleID = 'test_cublaslt_scaled_mxfp8_matmul.mojo'
source_filename = "test_cublaslt_scaled_mxfp8_matmul.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define internal i8 @linalg_fp4_utils_get_scale_fac6A6A6A6A_fd3d190a850f53e2({ ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } noundef %0, i64 noundef %1, i64 noundef %2) #0 {
  %4 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %0, 0
  %5 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %0, 1, 1, 0
  %6 = sdiv i64 %1, 128
  %7 = mul i64 %6, 128
  %8 = icmp eq i64 %7, %1
  %9 = xor i64 %1, 128
  %10 = ashr i64 %9, 63
  %11 = select i1 %8, i64 0, i64 %10
  %12 = add i64 %6, %11
  %13 = sdiv i64 %2, 128
  %14 = mul i64 %13, 128
  %15 = icmp eq i64 %14, %2
  %16 = xor i64 %2, 128
  %17 = ashr i64 %16, 63
  %18 = select i1 %15, i64 0, i64 %17
  %19 = add i64 %13, %18
  %20 = sdiv i64 %1, 32
  %21 = mul i64 %20, 32
  %22 = sub i64 %1, %21
  %23 = icmp slt i64 %1, 0
  %24 = icmp ne i64 %22, 0
  %25 = and i1 %23, %24
  %26 = select i1 %25, i64 32, i64 0
  %27 = add i64 %22, %26
  %28 = sub i64 %1, %7
  %29 = icmp ne i64 %28, 0
  %30 = and i1 %23, %29
  %31 = select i1 %30, i64 128, i64 0
  %32 = add i64 %28, %31
  %33 = sdiv i64 %32, 32
  %34 = mul i64 %33, 32
  %35 = icmp eq i64 %34, %32
  %36 = xor i64 %32, 32
  %37 = ashr i64 %36, 63
  %38 = select i1 %35, i64 0, i64 %37
  %39 = add i64 %33, %38
  %40 = sdiv i64 %2, 32
  %41 = mul i64 %40, 32
  %42 = icmp eq i64 %41, %2
  %43 = xor i64 %2, 32
  %44 = ashr i64 %43, 63
  %45 = select i1 %42, i64 0, i64 %44
  %46 = add i64 %40, %45
  %47 = sdiv i64 %46, 4
  %48 = mul i64 %47, 4
  %49 = sub i64 %46, %48
  %50 = icmp slt i64 %46, 0
  %51 = icmp ne i64 %49, 0
  %52 = and i1 %50, %51
  %53 = select i1 %52, i64 4, i64 0
  %54 = add i64 %49, %53
  %55 = mul i64 %12, %5
  %56 = mul i64 %19, 512
  %57 = add i64 %55, %56
  %58 = mul i64 %27, 16
  %59 = add i64 %57, %58
  %60 = mul i64 %39, 4
  %61 = add i64 %59, %60
  %62 = add i64 %61, %54
  %63 = getelementptr inbounds i8, ptr %4, i64 %62
  br label %64

64:                                               ; preds = %68, %3
  %65 = phi i64 [ %71, %68 ], [ 0, %3 ]
  %66 = phi i8 [ %73, %68 ], [ 0, %3 ]
  %67 = icmp slt i64 %65, 1
  br i1 %67, label %68, label %74

68:                                               ; preds = %64
  %69 = icmp eq i64 %65, 1
  %70 = add i64 %65, 1
  %71 = select i1 %69, i64 %65, i64 %70
  %72 = getelementptr inbounds i8, ptr %63, i64 %65
  %73 = load i8, ptr %72, align 1, !invariant.load !1
  br label %64

74:                                               ; preds = %64
  ret i8 %66
}

; Function Attrs: norecurse
define dso_local ptx_kernel void @naive_block_scaled_matmul_3a817338(ptr noundef nonnull readonly byval({ ptr, { { i64, {} }, { {}, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64, {} }, { {}, {} } } }) %1, ptr noundef nonnull readonly byval({ ptr, { { {}, {} }, { {}, {} } } }) %2, ptr noundef nonnull readonly byval({ ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } }) %3, ptr noundef nonnull readonly byval({ ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } }) %4, float noundef %5) #1 {
  %7 = load { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } }, ptr %4, align 8
  %8 = load { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } }, ptr %3, align 8
  %9 = load { ptr, { { {}, {} }, { {}, {} } } }, ptr %2, align 8
  %10 = load { ptr, { { i64, {} }, { {}, {} } } }, ptr %1, align 8
  %11 = load { ptr, { { i64, {} }, { {}, {} } } }, ptr %0, align 8
  %12 = extractvalue { ptr, { { i64, {} }, { {}, {} } } } %11, 0
  %13 = extractvalue { ptr, { { i64, {} }, { {}, {} } } } %11, 1, 0, 0
  %14 = extractvalue { ptr, { { i64, {} }, { {}, {} } } } %10, 0
  %15 = extractvalue { ptr, { { {}, {} }, { {}, {} } } } %9, 0
  %16 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %8, 0
  %17 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %8, 1, 0, 0
  %18 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %8, 1, 0, 1
  %19 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %8, 1, 1, 0
  %20 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %7, 0
  %21 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %7, 1, 0, 0
  %22 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %7, 1, 0, 1
  %23 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %7, 1, 1, 0
  %24 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %25 = zext i32 %24 to i64
  %26 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %27 = zext i32 %26 to i64
  %28 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %29 = sext i32 %28 to i64
  %30 = mul i64 %27, %29
  %31 = add i64 %30, %25
  %32 = mul i64 %31, 384
  %33 = mul i64 %31, 128
  %34 = call i32 @llvm.nvvm.read.ptx.sreg.tid.y()
  %35 = zext i32 %34 to i64
  %36 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.y()
  %37 = zext i32 %36 to i64
  %38 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.y()
  %39 = sext i32 %38 to i64
  %40 = mul i64 %37, %39
  %41 = add i64 %40, %35
  %42 = trunc i64 %41 to i32
  %43 = mul i32 %42, 384
  %44 = add i64 %33, %41
  %45 = getelementptr inbounds bfloat, ptr %12, i64 %44
  %46 = icmp sge i64 %31, %13
  %47 = icmp sge i64 %41, 128
  %48 = select i1 %46, i1 true, i1 %47
  br i1 %48, label %49, label %50

49:                                               ; preds = %6
  br label %155

50:                                               ; preds = %6
  br label %51

51:                                               ; preds = %133, %50
  %52 = phi float [ 0.000000e+00, %50 ], [ %154, %133 ]
  %53 = phi i64 [ 0, %50 ], [ %62, %133 ]
  %54 = phi i64 [ 0, %50 ], [ %63, %133 ]
  %55 = add i64 %53, 1
  %56 = icmp slt i64 %55, %53
  %57 = select i1 %56, i64 1, i64 0
  %58 = icmp sge i64 %53, 384
  %59 = icmp eq i64 %54, 0
  %60 = xor i1 %59, true
  %61 = or i1 %60, %58
  %62 = select i1 %61, i64 %53, i64 %55
  %63 = select i1 %61, i64 %54, i64 %57
  br i1 %61, label %64, label %67

64:                                               ; preds = %51
  %65 = fmul contract float %52, %5
  %66 = fptrunc float %65 to bfloat
  store bfloat %66, ptr %45, align 2
  br label %155

67:                                               ; preds = %51
  %68 = insertvalue { i64, i64, {}, {}, {} } undef, i64 %17, 0
  %69 = insertvalue { i64, i64, {}, {}, {} } %68, i64 %18, 1
  %70 = insertvalue { i64, i64, {}, {}, {} } %69, {} undef, 2
  %71 = insertvalue { i64, i64, {}, {}, {} } %70, {} undef, 3
  %72 = insertvalue { i64, i64, {}, {}, {} } %71, {} undef, 4
  %73 = insertvalue { i64, {}, {}, {}, {} } undef, i64 %19, 0
  %74 = insertvalue { i64, {}, {}, {}, {} } %73, {} undef, 1
  %75 = insertvalue { i64, {}, {}, {}, {} } %74, {} undef, 2
  %76 = insertvalue { i64, {}, {}, {}, {} } %75, {} undef, 3
  %77 = insertvalue { i64, {}, {}, {}, {} } %76, {} undef, 4
  %78 = insertvalue { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } undef, { i64, i64, {}, {}, {} } %72, 0
  %79 = insertvalue { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } %78, { i64, {}, {}, {}, {} } %77, 1
  %80 = insertvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } undef, ptr %16, 0
  %81 = insertvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %80, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } %79, 1
  %82 = call i8 @linalg_fp4_utils_get_scale_fac6A6A6A6A_fd3d190a850f53e2({ ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %81, i64 %31, i64 %53)
  %83 = insertvalue { i64, i64, {}, {}, {} } undef, i64 %21, 0
  %84 = insertvalue { i64, i64, {}, {}, {} } %83, i64 %22, 1
  %85 = insertvalue { i64, i64, {}, {}, {} } %84, {} undef, 2
  %86 = insertvalue { i64, i64, {}, {}, {} } %85, {} undef, 3
  %87 = insertvalue { i64, i64, {}, {}, {} } %86, {} undef, 4
  %88 = insertvalue { i64, {}, {}, {}, {} } undef, i64 %23, 0
  %89 = insertvalue { i64, {}, {}, {}, {} } %88, {} undef, 1
  %90 = insertvalue { i64, {}, {}, {}, {} } %89, {} undef, 2
  %91 = insertvalue { i64, {}, {}, {}, {} } %90, {} undef, 3
  %92 = insertvalue { i64, {}, {}, {}, {} } %91, {} undef, 4
  %93 = insertvalue { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } undef, { i64, i64, {}, {}, {} } %87, 0
  %94 = insertvalue { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } %93, { i64, {}, {}, {}, {} } %92, 1
  %95 = insertvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } undef, ptr %20, 0
  %96 = insertvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %95, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } %94, 1
  %97 = call i8 @linalg_fp4_utils_get_scale_fac6A6A6A6A_fd3d190a850f53e2({ ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %96, i64 %41, i64 %53)
  %98 = sdiv i64 %53, 1
  %99 = mul i64 %98, 1
  %100 = icmp eq i64 %99, %53
  %101 = xor i64 %53, 1
  %102 = ashr i64 %101, 63
  %103 = select i1 %100, i64 0, i64 %102
  %104 = add i64 %98, %103
  %105 = add i64 %32, %104
  %106 = getelementptr inbounds i8, ptr %14, i64 %105
  br label %107

107:                                              ; preds = %111, %67
  %108 = phi i64 [ 0, %67 ], [ %114, %111 ]
  %109 = phi i8 [ 0, %67 ], [ %116, %111 ]
  %110 = icmp slt i64 %108, 1
  br i1 %110, label %111, label %117

111:                                              ; preds = %107
  %112 = icmp eq i64 %108, 1
  %113 = add i64 %108, 1
  %114 = select i1 %112, i64 %108, i64 %113
  %115 = getelementptr inbounds i8, ptr %106, i64 %108
  %116 = load i8, ptr %115, align 1, !invariant.load !1
  br label %107

117:                                              ; preds = %107
  %118 = call float @__kgen_pop_cast_f8e4m3fn_to_f32_branching(i8 %109)
  %119 = trunc i64 %104 to i32
  %120 = add i32 %43, %119
  %121 = sext i32 %120 to i64
  %122 = getelementptr inbounds i8, ptr %15, i64 %121
  br label %123

123:                                              ; preds = %127, %117
  %124 = phi i64 [ 0, %117 ], [ %130, %127 ]
  %125 = phi i8 [ 0, %117 ], [ %132, %127 ]
  %126 = icmp slt i64 %124, 1
  br i1 %126, label %127, label %133

127:                                              ; preds = %123
  %128 = icmp eq i64 %124, 1
  %129 = add i64 %124, 1
  %130 = select i1 %128, i64 %124, i64 %129
  %131 = getelementptr inbounds i8, ptr %122, i64 %124
  %132 = load i8, ptr %131, align 1, !invariant.load !1
  br label %123

133:                                              ; preds = %123
  %134 = call float @__kgen_pop_cast_f8e4m3fn_to_f32_branching(i8 %125)
  %135 = zext i8 %82 to i32
  %136 = shl i32 %135, 23
  %137 = icmp eq i8 %82, 0
  %138 = select i1 %137, i32 4194304, i32 %136
  %139 = icmp eq i8 %82, -1
  %140 = select i1 %139, i32 2147483647, i32 %138
  %141 = bitcast i32 %140 to float
  %142 = call float @llvm.fabs.f32(float %141)
  %143 = zext i8 %97 to i32
  %144 = shl i32 %143, 23
  %145 = icmp eq i8 %97, 0
  %146 = select i1 %145, i32 4194304, i32 %144
  %147 = icmp eq i8 %97, -1
  %148 = select i1 %147, i32 2147483647, i32 %146
  %149 = bitcast i32 %148 to float
  %150 = call float @llvm.fabs.f32(float %149)
  %151 = fmul contract float %118, %134
  %152 = fmul contract float %151, %142
  %153 = fmul contract float %152, %150
  %154 = fadd contract float %52, %153
  br label %51

155:                                              ; preds = %64, %49
  ret void
}

; Function Attrs: alwaysinline
define internal float @__kgen_pop_cast_f8e4m3fn_to_f32_branching(i8 %0) #2 {
  %2 = lshr i8 %0, 3
  %3 = and i8 %2, 15
  %4 = zext i8 %3 to i64
  %5 = sext i8 %0 to i64
  %6 = and i64 %5, 7
  %7 = xor i64 %6, -1
  %8 = icmp slt i64 %6, 0
  %9 = select i1 %8, i64 %7, i64 %6
  %10 = icmp eq i64 %6, 0
  %11 = xor i1 %10, true
  %12 = icmp eq i64 %4, 0
  %13 = select i1 %12, i1 %11, i1 false
  br i1 %13, label %14, label %22

14:                                               ; preds = %1
  %15 = call i64 @llvm.ctlz.i64(i64 %9, i1 false)
  %16 = sub i64 64, %15
  %17 = sub i64 3, %16
  %18 = sub i64 %4, %17
  %19 = add i64 %17, 1
  %20 = shl i64 %6, %19
  %21 = and i64 %20, 7
  br label %23

22:                                               ; preds = %1
  br label %23

23:                                               ; preds = %22, %14
  %24 = phi i64 [ %4, %22 ], [ %18, %14 ]
  %25 = phi i64 [ %6, %22 ], [ %21, %14 ]
  %26 = add i64 %24, 120
  %27 = shl i64 %25, 20
  %28 = shl i64 %26, 23
  %29 = and i64 %28, -2155872256
  %30 = or i64 %29, 0
  %31 = trunc i64 %30 to i32
  %32 = sext i32 %31 to i64
  %33 = and i64 %32, -8388608
  %34 = and i64 %27, 8388607
  %35 = or i64 %33, %34
  %36 = trunc i64 %35 to i32
  %37 = bitcast i32 %36 to float
  %38 = and i8 %0, 127
  %39 = icmp eq i8 %38, 0
  %40 = select i1 %39, float 0.000000e+00, float %37
  %41 = icmp eq i8 %38, 127
  %42 = select i1 %41, float +qnan, float %40
  %43 = and i64 %5, 128
  %44 = icmp eq i64 %43, 0
  %45 = xor i1 %44, true
  %46 = bitcast float %42 to i32
  %47 = sext i32 %46 to i64
  %48 = and i64 %47, -2147483649
  %49 = or i64 %48, 2147483648
  %50 = select i1 %45, i64 %49, i64 %48
  %51 = trunc i64 %50 to i32
  %52 = bitcast i32 %51 to float
  ret float %52
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.y() #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 65535) i32 @llvm.nvvm.read.ptx.sreg.ctaid.y() #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.y() #3

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare float @llvm.fabs.f32(float) #4

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.ctlz.i64(i64, i1 immarg) #3

attributes #0 = { "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #2 = { alwaysinline }
attributes #3 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #4 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
