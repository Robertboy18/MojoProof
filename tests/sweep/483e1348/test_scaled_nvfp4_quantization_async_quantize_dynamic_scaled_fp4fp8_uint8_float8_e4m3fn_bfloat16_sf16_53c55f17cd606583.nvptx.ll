; ModuleID = 'test_scaled_nvfp4_quantization_async.mojo'
source_filename = "test_scaled_nvfp4_quantization_async.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: noinline
define internal void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc() #0 {
  call void @llvm.nvvm.griddepcontrol.wait()
  ret void
}

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @quantize_dynamic_scaled_fp4fp8_uint8_float8_e4m3fn_bfloat16_sf16_1f35a5bb(ptr noundef nonnull readonly byval({ ptr, { { {}, {} }, { {}, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } }) %1, ptr noundef nonnull readonly byval({ ptr, { { {}, {} }, { {}, {} } } }) %2, i32 noundef %3, i32 noundef %4, float noundef %5, { { i64, [3 x i64] }, i8 } noundef %6, { { i64, [3 x i64] }, i8 } noundef %7) #1 {
  %9 = load { ptr, { { {}, {} }, { {}, {} } } }, ptr %2, align 8
  %10 = load { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } }, ptr %1, align 8
  %11 = load { ptr, { { {}, {} }, { {}, {} } } }, ptr %0, align 8
  %12 = extractvalue { ptr, { { {}, {} }, { {}, {} } } } %11, 0
  %13 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %10, 0
  %14 = extractvalue { ptr, { { i64, i64, {}, {}, {} }, { i64, {}, {}, {}, {} } } } %10, 1, 1, 0
  %15 = extractvalue { ptr, { { {}, {} }, { {}, {} } } } %9, 0
  %16 = call float @llvm.nvvm.rcp.approx.ftz.f(float %5)
  %17 = call i32 @llvm.nvvm.read.ptx.sreg.nctaid.y()
  %18 = sext i32 %17 to i64
  %19 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.y()
  %20 = zext i32 %19 to i64
  %21 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %22 = sext i32 %21 to i64
  %23 = mul i64 %18, %22
  %24 = trunc i64 %23 to i32
  %25 = mul i64 %20, %22
  %26 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %27 = zext i32 %26 to i64
  %28 = add i64 %25, %27
  %29 = trunc i64 %28 to i32
  %30 = call i32 @llvm.nvvm.read.ptx.sreg.nctaid.x()
  %31 = call float @llvm.nvvm.rcp.approx.ftz.f(float 6.000000e+00)
  %32 = icmp eq i64 %20, 0
  %33 = icmp eq i64 %27, 0
  %34 = select i1 %33, i1 %32, i1 false
  %35 = trunc i64 %14 to i32
  %36 = udiv i32 %4, 64
  %37 = urem i32 %4, 64
  %38 = icmp ne i32 %37, 0
  %39 = select i1 %38, i32 1, i32 0
  %40 = add i32 %36, %39
  %41 = mul i32 %40, 64
  %42 = udiv i32 %3, 8
  %43 = udiv i32 %4, 8
  %44 = udiv i32 %41, 8
  call void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc()
  call void @llvm.nvvm.griddepcontrol.launch.dependents()
  %45 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  br label %46

46:                                               ; preds = %100, %8
  %47 = phi i32 [ %45, %8 ], [ %52, %100 ]
  %48 = mul i32 %47, 288
  %49 = mul i32 %47, 576
  %50 = icmp ult i32 %47, 1024
  br i1 %50, label %51, label %59

51:                                               ; preds = %46
  %52 = add i32 %47, %30
  %53 = zext i32 %52 to i64
  %54 = mul i64 %53, 576
  %55 = getelementptr inbounds bfloat, ptr %15, i64 %54
  %56 = addrspacecast ptr %55 to ptr addrspace(1)
  %57 = icmp ult i32 %52, 999
  %58 = select i1 %34, i1 %57, i1 false
  br i1 %58, label %60, label %61

59:                                               ; preds = %46
  ret void

60:                                               ; preds = %51
  call void @llvm.nvvm.cp.async.bulk.prefetch.L2(ptr addrspace(1) %56, i32 1152, i64 0, i1 false)
  br label %62

61:                                               ; preds = %51
  br label %62

62:                                               ; preds = %61, %60
  %63 = icmp uge i32 %47, 999
  %64 = xor i1 %63, true
  br label %65

65:                                               ; preds = %162, %62
  %66 = phi i32 [ %29, %62 ], [ %163, %162 ]
  %67 = mul i32 %66, 4
  %68 = add i32 %48, %67
  %69 = sext i32 %68 to i64
  %70 = getelementptr inbounds i8, ptr %12, i64 %69
  %71 = icmp ult i32 %66, %43
  %72 = select i1 %64, i1 %71, i1 false
  %73 = icmp ult i32 %66, %44
  br i1 %73, label %74, label %100

74:                                               ; preds = %65
  %75 = mul i32 %66, 8
  %76 = add i32 %49, %75
  %77 = sext i32 %76 to i64
  %78 = getelementptr inbounds bfloat, ptr %15, i64 %77
  %79 = urem i32 %75, 16
  %80 = icmp eq i32 %79, 0
  %81 = udiv i32 %47, 128
  %82 = udiv i32 %75, 64
  %83 = urem i32 %47, 32
  %84 = urem i32 %47, 128
  %85 = udiv i32 %84, 32
  %86 = udiv i32 %75, 16
  %87 = urem i32 %86, 4
  %88 = mul i32 %81, %35
  %89 = mul i32 %82, 512
  %90 = add i32 %88, %89
  %91 = mul i32 %83, 16
  %92 = add i32 %90, %91
  %93 = mul i32 %85, 4
  %94 = add i32 %92, %93
  %95 = add i32 %94, %87
  %96 = zext i32 %95 to i64
  %97 = getelementptr inbounds i8, ptr %13, i64 %96
  %98 = icmp uge i32 %66, %42
  %99 = select i1 %63, i1 true, i1 %98
  br i1 %99, label %101, label %108

100:                                              ; preds = %65
  br label %46

101:                                              ; preds = %74
  br i1 %72, label %102, label %103

102:                                              ; preds = %101
  store <4 x i8> zeroinitializer, ptr %70, align 4
  br label %104

103:                                              ; preds = %101
  br label %104

104:                                              ; preds = %103, %102
  br i1 %80, label %105, label %106

105:                                              ; preds = %104
  store i8 0, ptr %97, align 1
  br label %107

106:                                              ; preds = %104
  br label %107

107:                                              ; preds = %106, %105
  br label %162

108:                                              ; preds = %74
  %109 = load <8 x bfloat>, ptr %78, align 16, !invariant.load !1
  %110 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %109, i64 0)
  %111 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %110)
  %112 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> poison, <2 x bfloat> %111, i64 0)
  %113 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %109, i64 2)
  %114 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %113)
  %115 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %112, <2 x bfloat> %114, i64 2)
  %116 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %109, i64 4)
  %117 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %116)
  %118 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %115, <2 x bfloat> %117, i64 4)
  %119 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %109, i64 6)
  %120 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %119)
  %121 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %118, <2 x bfloat> %120, i64 6)
  %122 = call bfloat @llvm.vector.reduce.fmax.v8bf16(<8 x bfloat> %121)
  %123 = insertelement <2 x bfloat> undef, bfloat %122, i32 0
  %124 = shufflevector <2 x bfloat> %123, <2 x bfloat> undef, <2 x i32> zeroinitializer
  %125 = bitcast <2 x bfloat> %124 to i32
  %126 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %125, i32 1, i32 31)
  %127 = bitcast i32 %126 to <2 x bfloat>
  %128 = extractelement <2 x bfloat> %127, i64 0
  %129 = call bfloat @llvm.maxnum.bf16(bfloat %128, bfloat %122)
  %130 = fpext bfloat %129 to float
  %131 = fmul contract float %130, %31
  %132 = fmul contract float %5, %131
  %133 = call i16 asm "cvt.rn.satfinite.e4m3x2.f32 $0, $1, $2;", "=h,f,f"(float 0.000000e+00, float %132)
  %134 = trunc i16 %133 to i8
  %135 = zext i8 %134 to i16
  %136 = call i32 asm "cvt.rn.f16x2.e4m3x2 $0, $1;", "=r,h"(i16 %135)
  %137 = trunc i32 %136 to i16
  %138 = bitcast i16 %137 to half
  %139 = fpext half %138 to float
  %140 = fmul contract float %139, %16
  %141 = call float @llvm.nvvm.rcp.approx.ftz.f(float %140)
  %142 = fcmp oeq float %130, 0.000000e+00
  %143 = xor i1 %142, true
  %144 = select i1 %143, float %141, float 0.000000e+00
  br i1 %80, label %145, label %146

145:                                              ; preds = %108
  store i8 %134, ptr %97, align 1
  br label %147

146:                                              ; preds = %108
  br label %147

147:                                              ; preds = %146, %145
  %148 = fpext <8 x bfloat> %109 to <8 x float>
  %149 = insertelement <8 x float> undef, float %144, i32 0
  %150 = shufflevector <8 x float> %149, <8 x float> undef, <8 x i32> zeroinitializer
  %151 = fmul contract <8 x float> %148, %150
  %152 = extractelement <8 x float> %151, i64 0
  %153 = extractelement <8 x float> %151, i64 1
  %154 = extractelement <8 x float> %151, i64 2
  %155 = extractelement <8 x float> %151, i64 3
  %156 = extractelement <8 x float> %151, i64 4
  %157 = extractelement <8 x float> %151, i64 5
  %158 = extractelement <8 x float> %151, i64 6
  %159 = extractelement <8 x float> %151, i64 7
  %160 = call i32 asm sideeffect "{\0A.reg .b8 byte0;\0A.reg .b8 byte1;\0A.reg .b8 byte2;\0A.reg .b8 byte3;\0Acvt.rn.satfinite.e2m1x2.f32   byte0, $2, $1;\0Acvt.rn.satfinite.e2m1x2.f32   byte1, $4, $3;\0Acvt.rn.satfinite.e2m1x2.f32   byte2, $6, $5;\0Acvt.rn.satfinite.e2m1x2.f32   byte3, $8, $7;\0Amov.b32 $0, {byte0, byte1, byte2, byte3};\0A}\0A", "=r,f,f,f,f,f,f,f,f"(float %152, float %153, float %154, float %155, float %156, float %157, float %158, float %159)
  %161 = bitcast i32 %160 to <4 x i8>
  store <4 x i8> %161, ptr %70, align 4
  br label %162

162:                                              ; preds = %147, %107
  %163 = add i32 %66, %24
  br label %65
}

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.wait() #2

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind willreturn memory(none)
declare float @llvm.nvvm.rcp.approx.ftz.f(float) #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, 65536) i32 @llvm.nvvm.read.ptx.sreg.nctaid.y() #4

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 65535) i32 @llvm.nvvm.read.ptx.sreg.ctaid.y() #4

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #4

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #4

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, -2147483648) i32 @llvm.nvvm.read.ptx.sreg.nctaid.x() #4

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.launch.dependents() #2

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #4

; Function Attrs: convergent nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.nvvm.cp.async.bulk.prefetch.L2(ptr addrspace(1) readonly captures(none), i32, i64, i1 immarg) #5

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat>, i64 immarg) #4

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat>) #6

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat>, <2 x bfloat>, i64 immarg) #4

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare bfloat @llvm.vector.reduce.fmax.v8bf16(<8 x bfloat>) #6

; Function Attrs: convergent nocallback nounwind memory(inaccessiblemem: readwrite)
declare i32 @llvm.nvvm.shfl.sync.bfly.i32(i32, i32, i32, i32) #7

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare bfloat @llvm.maxnum.bf16(bfloat, bfloat) #6

attributes #0 = { noinline "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #1 = { convergent norecurse "nvvm.maxntid"="512" "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #2 = { nounwind }
attributes #3 = { nocallback nocreateundeforpoison nofree nosync nounwind willreturn memory(none) }
attributes #4 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #5 = { convergent nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #6 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none) }
attributes #7 = { convergent nocallback nounwind memory(inaccessiblemem: readwrite) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
