; ModuleID = 'fuzz_mla_decode.mojo'
source_filename = "fuzz_mla_decode.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: noinline
define internal void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc() #0 {
  call void @llvm.nvvm.griddepcontrol.wait()
  ret void
}

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @softmax_warp_float32_4_fused_True_3ba5949e(ptr noundef nonnull readonly byval({ ptr, { { i64, i64, i64 }, { i64, i64, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64, i64, i64 }, { i64, i64, {} } } }) %1) #1 {
  %3 = load { ptr, { { i64, i64, i64 }, { i64, i64, {} } } }, ptr %0, align 8
  %4 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %3, 0
  %5 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %3, 1, 0, 0
  %6 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %3, 1, 0, 1
  %7 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %3, 1, 0, 2
  %8 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %3, 1, 1, 1
  %9 = icmp eq i64 %5, 0
  %10 = select i1 %9, i64 1, i64 %5
  %11 = icmp eq i64 %6, 0
  %12 = select i1 %11, i64 1, i64 %6
  %13 = mul i64 %5, %6
  %14 = mul i64 %13, %7
  %15 = icmp eq i64 %7, 0
  %16 = select i1 %15, i64 1, i64 %7
  %17 = udiv i64 %14, %16
  %18 = select i1 %15, i64 0, i64 %17
  %19 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %20 = zext i32 %19 to i64
  %21 = udiv i64 %20, 32
  %22 = call i32 @llvm.nvvm.read.ptx.sreg.laneid()
  %23 = sext i32 %22 to i64
  %24 = icmp slt i64 %23, %7
  %25 = call i32 @llvm.nvvm.read.ptx.sreg.nctaid.x()
  %26 = sext i32 %25 to i64
  %27 = mul i64 %26, 4
  call void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc()
  %28 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %29 = zext i32 %28 to i64
  %30 = mul i64 %29, 4
  %31 = add i64 %30, %21
  %32 = icmp eq i64 %27, 0
  %33 = select i1 %32, i64 0, i64 %31
  %34 = select i1 %32, i64 0, i64 %18
  %35 = select i1 %32, i64 1, i64 %27
  %36 = icmp slt i64 %35, 0
  %37 = icmp sgt i64 %35, 0
  br label %38

38:                                               ; preds = %121, %2
  %39 = phi i64 [ %33, %2 ], [ %61, %121 ]
  %40 = phi i64 [ 0, %2 ], [ %62, %121 ]
  %41 = icmp sge i64 %34, %39
  %42 = icmp sge i64 %39, %34
  %43 = add i64 %39, %35
  %44 = icmp slt i64 %43, %39
  %45 = xor i1 %44, %36
  %46 = select i1 %45, i64 1, i64 0
  %47 = icmp eq i64 %40, 0
  %48 = xor i1 %47, true
  %49 = or i1 %48, %41
  %50 = or i1 %48, %42
  br i1 %37, label %51, label %55

51:                                               ; preds = %38
  br i1 %50, label %52, label %53

52:                                               ; preds = %51
  br label %58

53:                                               ; preds = %51
  br label %57

54:                                               ; preds = %55
  br label %57

55:                                               ; preds = %38
  br i1 %49, label %56, label %54

56:                                               ; preds = %55
  br label %58

57:                                               ; preds = %54, %53
  br label %58

58:                                               ; preds = %57, %56, %52
  %59 = phi i1 [ true, %52 ], [ true, %56 ], [ false, %57 ]
  %60 = phi i64 [ undef, %52 ], [ undef, %56 ], [ %39, %57 ]
  %61 = phi i64 [ %39, %52 ], [ %39, %56 ], [ %43, %57 ]
  %62 = phi i64 [ %40, %52 ], [ %40, %56 ], [ %46, %57 ]
  %63 = mul i64 %60, %8
  %64 = add i64 %63, %23
  %65 = getelementptr inbounds float, ptr %4, i64 %64
  br i1 %59, label %66, label %67

66:                                               ; preds = %58
  call void @llvm.nvvm.griddepcontrol.launch.dependents()
  ret void

67:                                               ; preds = %58
  br i1 %24, label %68, label %85

68:                                               ; preds = %67
  %69 = urem i64 %60, %12
  %70 = select i1 %11, i64 0, i64 %69
  %71 = udiv i64 %60, %12
  %72 = select i1 %11, i64 0, i64 %71
  %73 = urem i64 %72, %10
  %74 = select i1 %9, i64 0, i64 %73
  %75 = load { ptr, { { i64, i64, i64 }, { i64, i64, {} } } }, ptr %1, align 8
  %76 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %75, 0
  %77 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %75, 1, 1, 0
  %78 = extractvalue { ptr, { { i64, i64, i64 }, { i64, i64, {} } } } %75, 1, 1, 1
  %79 = mul i64 %74, %77
  %80 = mul i64 %70, %78
  %81 = add i64 %79, %80
  %82 = add i64 %81, %23
  %83 = getelementptr inbounds float, ptr %76, i64 %82
  %84 = load float, ptr %83, align 4
  br label %86

85:                                               ; preds = %67
  br label %86

86:                                               ; preds = %85, %68
  %87 = phi float [ -inf, %85 ], [ %84, %68 ]
  %88 = call float asm sideeffect "redux.sync.max.NaN.f32 $0, $1, $2;", "=f,f,i"(float %87, i32 -1)
  %89 = fsub contract float %87, %88
  %90 = fmul contract float %89, f0x3FB8AA3B
  br i1 %24, label %91, label %93

91:                                               ; preds = %86
  %92 = call float asm "ex2.approx.ftz.f32 $0, $1;", "=f,f"(float %90)
  br label %94

93:                                               ; preds = %86
  br label %94

94:                                               ; preds = %93, %91
  %95 = phi float [ 0.000000e+00, %93 ], [ %92, %91 ]
  %96 = bitcast float %95 to i32
  %97 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %96, i32 16, i32 31)
  %98 = bitcast i32 %97 to float
  %99 = fadd contract float %95, %98
  %100 = bitcast float %99 to i32
  %101 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %100, i32 8, i32 31)
  %102 = bitcast i32 %101 to float
  %103 = fadd contract float %99, %102
  %104 = bitcast float %103 to i32
  %105 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %104, i32 4, i32 31)
  %106 = bitcast i32 %105 to float
  %107 = fadd contract float %103, %106
  %108 = bitcast float %107 to i32
  %109 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %108, i32 2, i32 31)
  %110 = bitcast i32 %109 to float
  %111 = fadd contract float %107, %110
  %112 = bitcast float %111 to i32
  %113 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %112, i32 1, i32 31)
  %114 = bitcast i32 %113 to float
  %115 = fadd contract float %111, %114
  %116 = fdiv float 1.000000e+00, %115
  br i1 %24, label %117, label %120

117:                                              ; preds = %94
  %118 = call float asm "ex2.approx.ftz.f32 $0, $1;", "=f,f"(float %90)
  %119 = fmul contract float %118, %116
  store float %119, ptr %65, align 4
  br label %121

120:                                              ; preds = %94
  br label %121

121:                                              ; preds = %120, %117
  br label %38
}

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.wait() #2

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 32) i32 @llvm.nvvm.read.ptx.sreg.laneid() #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, -2147483648) i32 @llvm.nvvm.read.ptx.sreg.nctaid.x() #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #3

; Function Attrs: convergent nocallback nounwind memory(inaccessiblemem: readwrite)
declare i32 @llvm.nvvm.shfl.sync.bfly.i32(i32, i32, i32, i32) #4

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.launch.dependents() #2

attributes #0 = { noinline "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #1 = { convergent norecurse "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #2 = { nounwind }
attributes #3 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #4 = { convergent nocallback nounwind memory(inaccessiblemem: readwrite) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
