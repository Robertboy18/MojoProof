; ModuleID = 'test_index_fp8.mojo'
source_filename = "test_index_fp8.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define internal { { i64, i64 } } @std_builtin_builtin_slice_Con6A6A6A6A6A6A_5a8b2b1222e0d101({ { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } noundef %0, i64 noundef %1) #0 {
  %3 = alloca { i64 }, i64 1, align 8
  %4 = alloca { i64 }, i64 1, align 8
  %5 = extractvalue { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } %0, 0, 0, 0, 0, 0
  %6 = extractvalue { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } %0, 0, 0, 0, 0, 1
  %7 = extractvalue { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } %0, 1, 0, 0, 0, 0
  %8 = extractvalue { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } %0, 1, 0, 0, 0, 1
  call void @llvm.lifetime.start.p0(ptr %4)
  %9 = getelementptr { { i64 } }, ptr %4, i32 0, i32 0
  %10 = getelementptr { i64 }, ptr %9, i32 0, i32 0
  store { i64 } %5, ptr %4, align 8
  %11 = icmp eq i8 %6, 0
  %12 = xor i1 %11, true
  br i1 %12, label %13, label %15

13:                                               ; preds = %2
  %14 = load i64, ptr %10, align 8
  br label %16

15:                                               ; preds = %2
  br label %16

16:                                               ; preds = %15, %13
  %17 = phi i64 [ 0, %15 ], [ %14, %13 ]
  %18 = icmp sge i64 %17, %1
  %19 = add i64 %17, %1
  %20 = call i64 @llvm.smax.i64(i64 %19, i64 0)
  call void @llvm.lifetime.start.p0(ptr %3)
  %21 = getelementptr { { i64 } }, ptr %3, i32 0, i32 0
  %22 = getelementptr { i64 }, ptr %21, i32 0, i32 0
  store { i64 } %7, ptr %3, align 8
  %23 = icmp eq i8 %8, 0
  %24 = xor i1 %23, true
  br i1 %24, label %25, label %27

25:                                               ; preds = %16
  %26 = load i64, ptr %22, align 8
  br label %28

27:                                               ; preds = %16
  br label %28

28:                                               ; preds = %27, %25
  %29 = phi i64 [ %1, %27 ], [ %26, %25 ]
  %30 = icmp sge i64 %29, %1
  %31 = add i64 %29, %1
  %32 = call i64 @llvm.smax.i64(i64 %31, i64 0)
  %33 = icmp slt i64 %17, 0
  br i1 %33, label %34, label %37

34:                                               ; preds = %28
  br label %40

35:                                               ; preds = %37
  %36 = phi i64 [ %17, %37 ]
  br label %40

37:                                               ; preds = %28
  br i1 %18, label %38, label %35

38:                                               ; preds = %37
  %39 = phi i64 [ %17, %37 ]
  br label %40

40:                                               ; preds = %38, %35, %34
  %41 = phi i64 [ %1, %38 ], [ %36, %35 ], [ %20, %34 ]
  %42 = icmp slt i64 %29, 0
  br i1 %42, label %43, label %46

43:                                               ; preds = %40
  br label %49

44:                                               ; preds = %46
  %45 = phi i64 [ %29, %46 ]
  br label %49

46:                                               ; preds = %40
  br i1 %30, label %47, label %44

47:                                               ; preds = %46
  %48 = phi i64 [ %29, %46 ]
  br label %49

49:                                               ; preds = %47, %44, %43
  %50 = phi i64 [ %1, %47 ], [ %45, %44 ], [ %32, %43 ]
  %51 = insertvalue { i64, i64 } undef, i64 %41, 0
  %52 = insertvalue { i64, i64 } %51, i64 %50, 1
  %53 = insertvalue { { i64, i64 } } undef, { i64, i64 } %52, 0
  call void @llvm.lifetime.end.p0(ptr %4)
  call void @llvm.lifetime.end.p0(ptr %3)
  ret { { i64, i64 } } %53
}

define internal void @layout_tile_tensor__IndexOrSli6A6A6A6A_b72b80dd9f836539(ptr noundef nonnull readonly %0, ptr noalias noundef nonnull %1) #0 {
  %3 = alloca { i64 }, i64 1, align 8
  %4 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %0, i32 0, i32 1
  %5 = load i8, ptr %4, align 1
  %6 = zext i8 %5 to i64
  %7 = icmp eq i64 %6, 1
  br i1 %7, label %8, label %12

8:                                                ; preds = %2
  %9 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %0, i32 0, i32 0
  %10 = getelementptr { { { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } } }, ptr %9, i32 0, i32 0
  %11 = getelementptr { { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } }, ptr %10, i32 0, i32 0
  call void @llvm.memcpy.p0.p0.i64(ptr %1, ptr %11, i64 32, i1 false)
  ret void

12:                                               ; preds = %2
  %13 = load i8, ptr %4, align 1
  %14 = zext i8 %13 to i64
  %15 = icmp eq i64 %14, 3
  br i1 %15, label %16, label %29

16:                                               ; preds = %12
  call void @llvm.lifetime.start.p0(ptr %3)
  %17 = getelementptr { { i64 } }, ptr %3, i32 0, i32 0
  %18 = getelementptr { i64 }, ptr %17, i32 0, i32 0
  store i64 -1, ptr %18, align 8
  %19 = load { i64 }, ptr %3, align 8
  %20 = insertvalue { { i64 }, i8 } undef, { i64 } %19, 0
  %21 = insertvalue { { i64 }, i8 } %20, i8 1, 1
  %22 = insertvalue { { { i64 }, i8 } } undef, { { i64 }, i8 } %21, 0
  %23 = getelementptr { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, ptr %1, i32 0, i32 0
  %24 = getelementptr { { { { { i64 }, i8 } } } }, ptr %23, i32 0, i32 0
  %25 = getelementptr { { { { i64 }, i8 } } }, ptr %24, i32 0, i32 0
  store { { { i64 }, i8 } } %22, ptr %25, align 8
  %26 = getelementptr { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, ptr %1, i32 0, i32 1
  %27 = getelementptr { { { { { i64 }, i8 } } } }, ptr %26, i32 0, i32 0
  %28 = getelementptr { { { { i64 }, i8 } } }, ptr %27, i32 0, i32 0
  store { { { i64 }, i8 } } { { { i64 }, i8 } { { i64 } undef, i8 0 } }, ptr %28, align 8
  call void @llvm.lifetime.end.p0(ptr %3)
  ret void

29:                                               ; preds = %12
  call void @llvm.trap()
  br label %30

30:                                               ; preds = %30, %29
  br label %30
}

; Function Attrs: norecurse
define dso_local ptx_kernel void @fp8_index_reduce_logits_2596b737(ptr noundef nonnull readonly byval({ ptr, { { i64, i64, {} }, { i64, {}, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64, i64 }, { i64, {} } } }) %1, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %2, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %3, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %4) #1 {
  %6 = alloca { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, i64 1, align 8
  %7 = alloca { { { i64, [24 x i8] }, i8 } }, i64 1, align 8
  %8 = alloca { i64 }, i64 1, align 8
  %9 = alloca { i64 }, i64 1, align 8
  %10 = alloca { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, i64 1, align 8
  %11 = alloca { { { i64, [24 x i8] }, i8 } }, i64 1, align 8
  %12 = alloca { { { i64, [24 x i8] }, i8 } }, i64 1, align 8
  %13 = alloca { { { i64, [24 x i8] }, i8 } }, i64 1, align 8
  %14 = alloca { i64 }, i64 1, align 8
  %15 = alloca { i64 }, i64 1, align 8
  %16 = alloca { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, i64 1, align 8
  %17 = alloca { { { i64, [24 x i8] }, i8 } }, i64 1, align 8
  %18 = alloca { { { i64, [24 x i8] }, i8 } }, i64 1, align 8
  %19 = alloca { i64 }, i64 1, align 8
  %20 = alloca { i64 }, i64 1, align 8
  %21 = load { ptr, { { i64 }, { {} } } }, ptr %4, align 8
  %22 = load { ptr, { { i64 }, { {} } } }, ptr %3, align 8
  %23 = load { ptr, { { i64 }, { {} } } }, ptr %2, align 8
  %24 = load { ptr, { { i64, i64 }, { i64, {} } } }, ptr %1, align 8
  %25 = load { ptr, { { i64, i64, {} }, { i64, {}, {} } } }, ptr %0, align 8
  %26 = extractvalue { ptr, { { i64, i64, {} }, { i64, {}, {} } } } %25, 0
  %27 = extractvalue { ptr, { { i64, i64, {} }, { i64, {}, {} } } } %25, 1, 0, 0
  %28 = extractvalue { ptr, { { i64, i64, {} }, { i64, {}, {} } } } %25, 1, 1, 0
  %29 = extractvalue { ptr, { { i64, i64 }, { i64, {} } } } %24, 0
  %30 = extractvalue { ptr, { { i64, i64 }, { i64, {} } } } %24, 1, 0, 0
  %31 = extractvalue { ptr, { { i64, i64 }, { i64, {} } } } %24, 1, 1, 0
  %32 = extractvalue { ptr, { { i64 }, { {} } } } %23, 0
  %33 = extractvalue { ptr, { { i64 }, { {} } } } %23, 1, 0, 0
  %34 = extractvalue { ptr, { { i64 }, { {} } } } %22, 0
  %35 = extractvalue { ptr, { { i64 }, { {} } } } %21, 0
  %36 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.z()
  %37 = zext i32 %36 to i64
  %38 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %39 = zext i32 %38 to i64
  %40 = mul i64 %39, 16
  %41 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %42 = zext i32 %41 to i64
  %43 = add i64 %40, %42
  %44 = mul i64 %43, %28
  %45 = mul i64 %43, %31
  %46 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.y()
  %47 = zext i32 %46 to i64
  %48 = mul i64 %47, 16
  %49 = call i32 @llvm.nvvm.read.ptx.sreg.tid.y()
  %50 = zext i32 %49 to i64
  %51 = add i64 %48, %50
  %52 = mul i64 %51, 128
  %53 = add i64 %44, %52
  %54 = add i64 %45, %51
  %55 = getelementptr inbounds i32, ptr %34, i64 %37
  %56 = load i32, ptr %55, align 4, !invariant.load !1
  %57 = zext i32 %56 to i64
  %58 = add i64 %37, 1
  %59 = getelementptr inbounds i32, ptr %34, i64 %58
  %60 = load i32, ptr %59, align 4, !invariant.load !1
  %61 = zext i32 %60 to i64
  %62 = sub i32 %60, %56
  %63 = getelementptr inbounds i32, ptr %35, i64 %37
  %64 = load i32, ptr %63, align 4, !invariant.load !1
  %65 = zext i32 %64 to i64
  %66 = getelementptr inbounds i32, ptr %35, i64 %58
  %67 = load i32, ptr %66, align 4, !invariant.load !1
  %68 = zext i32 %67 to i64
  %69 = sub i32 %67, %64
  %70 = zext i32 %69 to i64
  %71 = zext i32 %62 to i64
  %72 = icmp sge i64 %43, %71
  %73 = icmp sge i64 %51, %70
  %74 = select i1 %72, i1 true, i1 %73
  br i1 %74, label %75, label %76

75:                                               ; preds = %5
  br label %180

76:                                               ; preds = %5
  call void @llvm.lifetime.start.p0(ptr %20)
  %77 = getelementptr { { i64 } }, ptr %20, i32 0, i32 0
  %78 = getelementptr { i64 }, ptr %77, i32 0, i32 0
  store i64 %57, ptr %78, align 8
  %79 = load { i64 }, ptr %20, align 8
  %80 = insertvalue { { i64 }, i8 } undef, { i64 } %79, 0
  %81 = insertvalue { { i64 }, i8 } %80, i8 1, 1
  %82 = insertvalue { { { i64 }, i8 } } undef, { { i64 }, i8 } %81, 0
  call void @llvm.lifetime.start.p0(ptr %19)
  %83 = getelementptr { { i64 } }, ptr %19, i32 0, i32 0
  %84 = getelementptr { i64 }, ptr %83, i32 0, i32 0
  store i64 %61, ptr %84, align 8
  %85 = load { i64 }, ptr %19, align 8
  %86 = insertvalue { { i64 }, i8 } undef, { i64 } %85, 0
  %87 = insertvalue { { i64 }, i8 } %86, i8 1, 1
  %88 = insertvalue { { { i64 }, i8 } } undef, { { i64 }, i8 } %87, 0
  call void @llvm.lifetime.end.p0(ptr %18)
  call void @llvm.lifetime.start.p0(ptr %18)
  %89 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %18, i32 0, i32 0
  call void @llvm.memset.p0.i64(ptr %89, i8 0, i64 32, i1 false)
  %90 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %18, i32 0, i32 1
  store i8 1, ptr %90, align 1
  %91 = getelementptr { { { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } } }, ptr %89, i32 0, i32 0
  %92 = getelementptr { { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } }, ptr %91, i32 0, i32 0
  %93 = getelementptr { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, ptr %92, i32 0, i32 0
  %94 = insertvalue { { { { i64 }, i8 } } } undef, { { { i64 }, i8 } } %82, 0
  %95 = insertvalue { { { { { i64 }, i8 } } } } undef, { { { { i64 }, i8 } } } %94, 0
  store { { { { { i64 }, i8 } } } } %95, ptr %93, align 8
  %96 = getelementptr { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, ptr %92, i32 0, i32 1
  %97 = insertvalue { { { { i64 }, i8 } } } undef, { { { i64 }, i8 } } %88, 0
  %98 = insertvalue { { { { { i64 }, i8 } } } } undef, { { { { i64 }, i8 } } } %97, 0
  store { { { { { i64 }, i8 } } } } %98, ptr %96, align 8
  call void @llvm.lifetime.end.p0(ptr %17)
  call void @llvm.lifetime.start.p0(ptr %17)
  %99 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %17, i32 0, i32 0
  call void @llvm.memset.p0.i64(ptr %99, i8 0, i64 32, i1 false)
  %100 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %17, i32 0, i32 1
  store i8 3, ptr %100, align 1
  call void @llvm.lifetime.end.p0(ptr %16)
  call void @llvm.lifetime.start.p0(ptr %16)
  call void @layout_tile_tensor__IndexOrSli6A6A6A6A_b72b80dd9f836539(ptr %18, ptr %16)
  %101 = load { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, ptr %16, align 8
  %102 = call { { i64, i64 } } @std_builtin_builtin_slice_Con6A6A6A6A6A6A_5a8b2b1222e0d101({ { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } %101, i64 %30)
  call void @llvm.lifetime.end.p0(ptr %16)
  %103 = extractvalue { { i64, i64 } } %102, 0, 0
  %104 = mul i64 %103, %31
  %105 = getelementptr inbounds float, ptr %29, i64 %104
  call void @llvm.lifetime.start.p0(ptr %15)
  %106 = getelementptr { { i64 } }, ptr %15, i32 0, i32 0
  %107 = getelementptr { i64 }, ptr %106, i32 0, i32 0
  store i64 %57, ptr %107, align 8
  %108 = load { i64 }, ptr %15, align 8
  %109 = insertvalue { { i64 }, i8 } undef, { i64 } %108, 0
  %110 = insertvalue { { i64 }, i8 } %109, i8 1, 1
  %111 = insertvalue { { { i64 }, i8 } } undef, { { i64 }, i8 } %110, 0
  call void @llvm.lifetime.start.p0(ptr %14)
  %112 = getelementptr { { i64 } }, ptr %14, i32 0, i32 0
  %113 = getelementptr { i64 }, ptr %112, i32 0, i32 0
  store i64 %61, ptr %113, align 8
  %114 = load { i64 }, ptr %14, align 8
  %115 = insertvalue { { i64 }, i8 } undef, { i64 } %114, 0
  %116 = insertvalue { { i64 }, i8 } %115, i8 1, 1
  %117 = insertvalue { { { i64 }, i8 } } undef, { { i64 }, i8 } %116, 0
  call void @llvm.lifetime.end.p0(ptr %13)
  call void @llvm.lifetime.start.p0(ptr %13)
  %118 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %13, i32 0, i32 0
  call void @llvm.memset.p0.i64(ptr %118, i8 0, i64 32, i1 false)
  %119 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %13, i32 0, i32 1
  store i8 1, ptr %119, align 1
  %120 = getelementptr { { { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } } }, ptr %118, i32 0, i32 0
  %121 = getelementptr { { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } }, ptr %120, i32 0, i32 0
  %122 = getelementptr { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, ptr %121, i32 0, i32 0
  %123 = insertvalue { { { { i64 }, i8 } } } undef, { { { i64 }, i8 } } %111, 0
  %124 = insertvalue { { { { { i64 }, i8 } } } } undef, { { { { i64 }, i8 } } } %123, 0
  store { { { { { i64 }, i8 } } } } %124, ptr %122, align 8
  %125 = getelementptr { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, ptr %121, i32 0, i32 1
  %126 = insertvalue { { { { i64 }, i8 } } } undef, { { { i64 }, i8 } } %117, 0
  %127 = insertvalue { { { { { i64 }, i8 } } } } undef, { { { { i64 }, i8 } } } %126, 0
  store { { { { { i64 }, i8 } } } } %127, ptr %125, align 8
  call void @llvm.lifetime.end.p0(ptr %12)
  call void @llvm.lifetime.start.p0(ptr %12)
  %128 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %12, i32 0, i32 0
  call void @llvm.memset.p0.i64(ptr %128, i8 0, i64 32, i1 false)
  %129 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %12, i32 0, i32 1
  store i8 3, ptr %129, align 1
  call void @llvm.lifetime.end.p0(ptr %11)
  call void @llvm.lifetime.start.p0(ptr %11)
  %130 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %11, i32 0, i32 0
  call void @llvm.memset.p0.i64(ptr %130, i8 0, i64 32, i1 false)
  %131 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %11, i32 0, i32 1
  store i8 3, ptr %131, align 1
  call void @llvm.lifetime.end.p0(ptr %10)
  call void @llvm.lifetime.start.p0(ptr %10)
  call void @layout_tile_tensor__IndexOrSli6A6A6A6A_b72b80dd9f836539(ptr %13, ptr %10)
  %132 = load { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, ptr %10, align 8
  %133 = call { { i64, i64 } } @std_builtin_builtin_slice_Con6A6A6A6A6A6A_5a8b2b1222e0d101({ { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } %132, i64 %27)
  call void @llvm.lifetime.end.p0(ptr %10)
  %134 = extractvalue { { i64, i64 } } %133, 0, 0
  %135 = mul i64 %134, %28
  %136 = getelementptr inbounds float, ptr %26, i64 %135
  call void @llvm.lifetime.start.p0(ptr %9)
  %137 = getelementptr { { i64 } }, ptr %9, i32 0, i32 0
  %138 = getelementptr { i64 }, ptr %137, i32 0, i32 0
  store i64 %65, ptr %138, align 8
  %139 = load { i64 }, ptr %9, align 8
  %140 = insertvalue { { i64 }, i8 } undef, { i64 } %139, 0
  %141 = insertvalue { { i64 }, i8 } %140, i8 1, 1
  %142 = insertvalue { { { i64 }, i8 } } undef, { { i64 }, i8 } %141, 0
  call void @llvm.lifetime.start.p0(ptr %8)
  %143 = getelementptr { { i64 } }, ptr %8, i32 0, i32 0
  %144 = getelementptr { i64 }, ptr %143, i32 0, i32 0
  store i64 %68, ptr %144, align 8
  %145 = load { i64 }, ptr %8, align 8
  %146 = insertvalue { { i64 }, i8 } undef, { i64 } %145, 0
  %147 = insertvalue { { i64 }, i8 } %146, i8 1, 1
  %148 = insertvalue { { { i64 }, i8 } } undef, { { i64 }, i8 } %147, 0
  call void @llvm.lifetime.end.p0(ptr %7)
  call void @llvm.lifetime.start.p0(ptr %7)
  %149 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %7, i32 0, i32 0
  call void @llvm.memset.p0.i64(ptr %149, i8 0, i64 32, i1 false)
  %150 = getelementptr { { i64, [24 x i8] }, i8 }, ptr %7, i32 0, i32 1
  store i8 1, ptr %150, align 1
  %151 = getelementptr { { { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } } }, ptr %149, i32 0, i32 0
  %152 = getelementptr { { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } }, ptr %151, i32 0, i32 0
  %153 = getelementptr { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, ptr %152, i32 0, i32 0
  %154 = insertvalue { { { { i64 }, i8 } } } undef, { { { i64 }, i8 } } %142, 0
  %155 = insertvalue { { { { { i64 }, i8 } } } } undef, { { { { i64 }, i8 } } } %154, 0
  store { { { { { i64 }, i8 } } } } %155, ptr %153, align 8
  %156 = getelementptr { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, ptr %152, i32 0, i32 1
  %157 = insertvalue { { { { i64 }, i8 } } } undef, { { { i64 }, i8 } } %148, 0
  %158 = insertvalue { { { { { i64 }, i8 } } } } undef, { { { { i64 }, i8 } } } %157, 0
  store { { { { { i64 }, i8 } } } } %158, ptr %156, align 8
  call void @llvm.lifetime.end.p0(ptr %6)
  call void @llvm.lifetime.start.p0(ptr %6)
  call void @layout_tile_tensor__IndexOrSli6A6A6A6A_b72b80dd9f836539(ptr %7, ptr %6)
  %159 = load { { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } }, ptr %6, align 8
  %160 = call { { i64, i64 } } @std_builtin_builtin_slice_Con6A6A6A6A6A6A_5a8b2b1222e0d101({ { { { { { i64 }, i8 } } } }, { { { { { i64 }, i8 } } } } } %159, i64 %33)
  call void @llvm.lifetime.end.p0(ptr %6)
  %161 = extractvalue { { i64, i64 } } %160, 0, 0
  %162 = getelementptr inbounds float, ptr %32, i64 %161
  br label %163

163:                                              ; preds = %167, %76
  %164 = phi i64 [ 0, %76 ], [ %170, %167 ]
  %165 = phi float [ 0.000000e+00, %76 ], [ %174, %167 ]
  %166 = icmp slt i64 %164, 128
  br i1 %166, label %167, label %175

167:                                              ; preds = %163
  %168 = icmp eq i64 %164, 128
  %169 = add i64 %164, 1
  %170 = select i1 %168, i64 %164, i64 %169
  %171 = add i64 %53, %164
  %172 = getelementptr inbounds float, ptr %136, i64 %171
  %173 = load float, ptr %172, align 4
  %174 = fadd contract float %165, %173
  br label %163

175:                                              ; preds = %163
  %176 = getelementptr inbounds float, ptr %162, i64 %51
  %177 = load float, ptr %176, align 4, !invariant.load !1
  %178 = fmul contract float %165, %177
  %179 = getelementptr inbounds float, ptr %105, i64 %54
  store float %178, ptr %179, align 4
  call void @llvm.lifetime.end.p0(ptr %7)
  call void @llvm.lifetime.end.p0(ptr %11)
  call void @llvm.lifetime.end.p0(ptr %12)
  call void @llvm.lifetime.end.p0(ptr %13)
  call void @llvm.lifetime.end.p0(ptr %17)
  call void @llvm.lifetime.end.p0(ptr %18)
  call void @llvm.lifetime.end.p0(ptr %20)
  call void @llvm.lifetime.end.p0(ptr %19)
  call void @llvm.lifetime.end.p0(ptr %15)
  call void @llvm.lifetime.end.p0(ptr %14)
  call void @llvm.lifetime.end.p0(ptr %9)
  call void @llvm.lifetime.end.p0(ptr %8)
  br label %180

180:                                              ; preds = %175, %75
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.start.p0(ptr captures(none)) #2

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.smax.i64(i64, i64) #3

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.end.p0(ptr captures(none)) #2

; Function Attrs: cold noreturn nounwind memory(inaccessiblemem: write)
declare void @llvm.trap() #4

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.memcpy.p0.p0.i64(ptr noalias writeonly captures(none), ptr noalias readonly captures(none), i64, i1 immarg) #2

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 65535) i32 @llvm.nvvm.read.ptx.sreg.ctaid.z() #5

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #5

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #5

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 65535) i32 @llvm.nvvm.read.ptx.sreg.ctaid.y() #5

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.y() #5

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: write)
declare void @llvm.memset.p0.i64(ptr writeonly captures(none), i8, i64, i1 immarg) #6

attributes #0 = { "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #2 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #3 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none) }
attributes #4 = { cold noreturn nounwind memory(inaccessiblemem: write) }
attributes #5 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #6 = { nocallback nofree nosync nounwind willreturn memory(argmem: write) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
