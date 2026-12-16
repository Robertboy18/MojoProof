; ModuleID = 'test_grouped_nvfp4_quantization_pdl.mojo'
source_filename = "test_grouped_nvfp4_quantization_pdl.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

@grouped_quantize_dynamic_scaled_async_fp4_kernel_81b8054e._global_alloc_0._gpu_shared_mem = internal addrspace(3) global [1 x i32] undef, align 16
@grouped_quantize_dynamic_scaled_async_fp4_kernel_81b8054e._global_alloc_1._gpu_shared_mem = internal addrspace(3) global [512 x i8] undef, align 128

; Function Attrs: noinline
define internal void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc() #0 {
  call void @llvm.nvvm.griddepcontrol.wait()
  ret void
}

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @grouped_quantize_dynamic_scaled_async_fp4_kernel_81b8054e(ptr noundef nonnull readonly byval({ ptr, { { i64, {} }, { {}, {} } } }) %0, ptr noundef nonnull readonly byval({ { [128 x i8] } }) align 64 "nvvm.grid_constant" %1, ptr noundef nonnull readonly byval({ ptr, { { i64, {} }, { {}, {} } } }) %2, ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %3, ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %4, ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %5, ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %6, { { i64, [1 x i64] }, i8 } noundef %7) #1 {
  %9 = alloca { i64, [1 x i64] }, i64 1, align 8
  %10 = load { ptr, { { {} }, { {} } } }, ptr %6, align 8
  %11 = load { ptr, { { {} }, { {} } } }, ptr %5, align 8
  %12 = load { ptr, { { {} }, { {} } } }, ptr %4, align 8
  %13 = load { ptr, { { {} }, { {} } } }, ptr %3, align 8
  %14 = load { ptr, { { i64, {} }, { {}, {} } } }, ptr %2, align 8
  %15 = load { ptr, { { i64, {} }, { {}, {} } } }, ptr %0, align 8
  %16 = extractvalue { ptr, { { i64, {} }, { {}, {} } } } %15, 0
  %17 = extractvalue { ptr, { { i64, {} }, { {}, {} } } } %14, 0
  %18 = extractvalue { ptr, { { {} }, { {} } } } %13, 0
  %19 = extractvalue { ptr, { { {} }, { {} } } } %12, 0
  %20 = extractvalue { ptr, { { {} }, { {} } } } %11, 0
  %21 = extractvalue { ptr, { { {} }, { {} } } } %10, 0
  %22 = getelementptr { { [128 x i8] } }, ptr %1, i32 0, i32 0
  %23 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.y()
  %24 = zext i32 %23 to i64
  %25 = call float @llvm.nvvm.rcp.approx.ftz.f(float 6.000000e+00)
  %26 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %27 = zext i32 %26 to i64
  %28 = trunc i64 %27 to i32
  call void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc()
  call void @llvm.nvvm.griddepcontrol.launch.dependents()
  %29 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %30 = zext i32 %29 to i64
  %31 = mul i64 %30, 4
  %32 = trunc i64 %30 to i32
  %33 = sext i32 %32 to i64
  %34 = getelementptr inbounds i32, ptr %19, i64 %33
  %35 = getelementptr inbounds i32, ptr %18, i64 %33
  %36 = icmp eq i64 %30, 0
  %37 = icmp slt i64 %30, 32
  %38 = select i1 %37, i1 %37, i1 false
  br i1 %37, label %39, label %66

39:                                               ; preds = %8
  br i1 %38, label %40, label %49

40:                                               ; preds = %39
  %41 = load i32, ptr %35, align 4, !invariant.load !1
  %42 = zext i32 %41 to i64
  %43 = udiv i64 %42, 128
  %44 = load i32, ptr %34, align 4, !invariant.load !1
  %45 = zext i32 %44 to i64
  %46 = add i64 %43, %45
  %47 = icmp sle i64 %46, %27
  %48 = select i1 %47, i64 %30, i64 0
  br label %50

49:                                               ; preds = %39
  br label %50

50:                                               ; preds = %49, %40
  %51 = phi i64 [ 0, %49 ], [ %48, %40 ]
  %52 = trunc i64 %51 to i32
  %53 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %52, i32 16, i32 31)
  %54 = call i32 @llvm.smax.i32(i32 %52, i32 %53)
  %55 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %54, i32 8, i32 31)
  %56 = call i32 @llvm.smax.i32(i32 %54, i32 %55)
  %57 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %56, i32 4, i32 31)
  %58 = call i32 @llvm.smax.i32(i32 %56, i32 %57)
  %59 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %58, i32 2, i32 31)
  %60 = call i32 @llvm.smax.i32(i32 %58, i32 %59)
  %61 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %60, i32 1, i32 31)
  %62 = call i32 @llvm.smax.i32(i32 %60, i32 %61)
  br i1 %36, label %63, label %64

63:                                               ; preds = %50
  store i32 %62, ptr addrspace(3) @grouped_quantize_dynamic_scaled_async_fp4_kernel_81b8054e._global_alloc_0._gpu_shared_mem, align 4
  br label %65

64:                                               ; preds = %50
  br label %65

65:                                               ; preds = %64, %63
  br label %67

66:                                               ; preds = %8
  br label %67

67:                                               ; preds = %66, %65
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %68 = load i32, ptr addrspace(3) @grouped_quantize_dynamic_scaled_async_fp4_kernel_81b8054e._global_alloc_0._gpu_shared_mem, align 4
  %69 = sext i32 %68 to i64
  %70 = trunc i64 %69 to i32
  %71 = sext i32 %70 to i64
  %72 = getelementptr inbounds i32, ptr %20, i64 %71
  %73 = getelementptr inbounds i32, ptr %18, i64 %71
  %74 = load i32, ptr %73, align 4, !invariant.load !1
  %75 = zext i32 %74 to i64
  %76 = add i64 %69, 1
  %77 = trunc i64 %76 to i32
  %78 = sext i32 %77 to i64
  %79 = getelementptr inbounds i32, ptr %18, i64 %78
  %80 = load i32, ptr %79, align 4, !invariant.load !1
  %81 = zext i32 %80 to i64
  %82 = udiv i64 %75, 128
  %83 = getelementptr inbounds i32, ptr %19, i64 %71
  %84 = load i32, ptr %83, align 4, !invariant.load !1
  %85 = zext i32 %84 to i64
  %86 = add i64 %82, %85
  %87 = sub i64 %27, %86
  %88 = mul i64 %87, 128
  %89 = add i64 %75, %88
  %90 = sub i64 %81, %89
  %91 = call i64 @llvm.smin.i64(i64 %90, i64 128)
  %92 = sub i64 %81, %75
  %93 = udiv i64 %92, 128
  %94 = urem i64 %92, 128
  %95 = icmp ne i64 %94, 0
  %96 = select i1 %95, i64 1, i64 0
  %97 = add i64 %93, %96
  %98 = add i64 %86, %97
  %99 = icmp sge i64 %27, %98
  br i1 %99, label %100, label %101

100:                                              ; preds = %67
  br label %285

101:                                              ; preds = %67
  %102 = load i32, ptr %72, align 4, !invariant.load !1
  %103 = sext i32 %102 to i64
  %104 = getelementptr inbounds float, ptr %21, i64 %103
  %105 = load float, ptr %104, align 4, !invariant.load !1
  %106 = call float @llvm.nvvm.rcp.approx.ftz.f(float %105)
  %107 = udiv i64 %30, 8
  %108 = urem i64 %30, 8
  %109 = icmp slt i64 %108, 0
  %110 = udiv i64 %107, 1
  %111 = urem i64 %107, 1
  %112 = add i64 %24, %111
  %113 = mul i64 %111, 512
  %114 = trunc i64 %113 to i32
  %115 = getelementptr inbounds i8, ptr addrspace(3) @grouped_quantize_dynamic_scaled_async_fp4_kernel_81b8054e._global_alloc_1._gpu_shared_mem, i32 %114
  %116 = mul i64 %112, 64
  %117 = mul i64 %108, 8
  %118 = add i64 %116, %117
  %119 = udiv i64 %118, 2
  %120 = icmp slt i64 %118, 7168
  %121 = trunc i64 %31 to i32
  %122 = getelementptr inbounds i8, ptr addrspace(3) @grouped_quantize_dynamic_scaled_async_fp4_kernel_81b8054e._global_alloc_1._gpu_shared_mem, i32 %121
  store <4 x i8> zeroinitializer, ptr addrspace(3) %122, align 1
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %123 = udiv i64 %91, 16
  %124 = urem i64 %91, 16
  %125 = icmp ne i64 %124, 0
  %126 = select i1 %125, i64 1, i64 0
  %127 = add i64 %123, %126
  %128 = call i64 @llvm.smin.i64(i64 %127, i64 8)
  %129 = call i64 @llvm.smax.i64(i64 %128, i64 0)
  br label %130

130:                                              ; preds = %265, %101
  %131 = phi i64 [ 0, %101 ], [ %136, %265 ]
  %132 = icmp slt i64 %131, %129
  br i1 %132, label %133, label %146

133:                                              ; preds = %130
  %134 = icmp eq i64 %131, %129
  %135 = add i64 %131, 1
  %136 = select i1 %134, i64 %131, i64 %135
  %137 = mul i64 %131, 16
  %138 = add i64 %137, %110
  %139 = icmp slt i64 %138, 0
  %140 = add i64 %89, %138
  %141 = mul i64 %140, 3584
  %142 = add i64 %141, %119
  %143 = getelementptr inbounds i8, ptr %16, i64 %142
  %144 = icmp slt i64 %138, %91
  %145 = select i1 %144, i1 %120, i1 %144
  br i1 %145, label %147, label %175

146:                                              ; preds = %130
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  br i1 %36, label %266, label %283

147:                                              ; preds = %133
  %148 = extractvalue { { i64, [1 x i64] }, i8 } %7, 1
  %149 = icmp eq i8 %148, 1
  %150 = select i1 %149, i64 1, i64 0
  %151 = icmp eq i64 %150, 1
  br i1 %151, label %152, label %168

152:                                              ; preds = %147
  call void @llvm.lifetime.end.p0(ptr %9)
  call void @llvm.lifetime.start.p0(ptr %9)
  %153 = extractvalue { { i64, [1 x i64] }, i8 } %7, 0
  store { i64, [1 x i64] } %153, ptr %9, align 8
  %154 = getelementptr { { { ptr, { { i64 }, { {} } } } } }, ptr %9, i32 0, i32 0
  %155 = getelementptr { { ptr, { { i64 }, { {} } } } }, ptr %154, i32 0, i32 0
  %156 = load { ptr, { { i64 }, { {} } } }, ptr %155, align 8
  call void @llvm.lifetime.end.p0(ptr %9)
  %157 = extractvalue { ptr, { { i64 }, { {} } } } %156, 0
  %158 = getelementptr inbounds i32, ptr %157, i64 %140
  %159 = load i32, ptr %158, align 4, !invariant.load !1
  %160 = zext i32 %159 to i64
  %161 = sdiv i64 %160, 1
  %162 = mul i64 %161, 1
  %163 = icmp eq i64 %162, %160
  %164 = xor i64 %160, 1
  %165 = ashr i64 %164, 63
  %166 = select i1 %163, i64 0, i64 %165
  %167 = add i64 %161, %166
  br label %169

168:                                              ; preds = %147
  br label %169

169:                                              ; preds = %168, %152
  %170 = phi i64 [ %167, %152 ], [ %140, %168 ]
  %171 = mul i64 %170, 7168
  %172 = add i64 %171, %118
  %173 = getelementptr inbounds bfloat, ptr %17, i64 %172
  %174 = load <8 x bfloat>, ptr %173, align 16, !invariant.load !1
  br label %176

175:                                              ; preds = %133
  br label %176

176:                                              ; preds = %175, %169
  %177 = phi <8 x bfloat> [ zeroinitializer, %175 ], [ %174, %169 ]
  %178 = fpext <8 x bfloat> %177 to <8 x float>
  %179 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %177, i64 0)
  %180 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %179)
  %181 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> poison, <2 x bfloat> %180, i64 0)
  %182 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %177, i64 2)
  %183 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %182)
  %184 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %181, <2 x bfloat> %183, i64 2)
  %185 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %177, i64 4)
  %186 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %185)
  %187 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %184, <2 x bfloat> %186, i64 4)
  %188 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %177, i64 6)
  %189 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %188)
  %190 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %187, <2 x bfloat> %189, i64 6)
  %191 = call bfloat @llvm.vector.reduce.fmax.v8bf16(<8 x bfloat> %190)
  %192 = insertelement <2 x bfloat> undef, bfloat %191, i32 0
  %193 = shufflevector <2 x bfloat> %192, <2 x bfloat> undef, <2 x i32> zeroinitializer
  %194 = bitcast <2 x bfloat> %193 to i32
  %195 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %194, i32 1, i32 31)
  %196 = bitcast i32 %195 to <2 x bfloat>
  %197 = extractelement <2 x bfloat> %196, i64 0
  %198 = call bfloat @llvm.maxnum.bf16(bfloat %197, bfloat %191)
  %199 = fpext bfloat %198 to float
  %200 = fmul contract float %105, %199
  %201 = fmul contract float %200, %25
  %202 = call i16 asm "cvt.rn.satfinite.e4m3x2.f32 $0, $1, $2;", "=h,f,f"(float 0.000000e+00, float %201)
  %203 = trunc i16 %202 to i8
  %204 = zext i8 %203 to i16
  %205 = call i32 asm "cvt.rn.f16x2.e4m3x2 $0, $1;", "=r,h"(i16 %204)
  %206 = trunc i32 %205 to i16
  %207 = bitcast i16 %206 to half
  %208 = fpext half %207 to float
  %209 = fmul contract float %208, %106
  %210 = call float @llvm.nvvm.rcp.approx.ftz.f(float %209)
  %211 = fcmp oeq float %199, 0.000000e+00
  %212 = xor i1 %211, true
  %213 = select i1 %212, float %210, float 0.000000e+00
  %214 = insertelement <8 x float> undef, float %213, i32 0
  %215 = shufflevector <8 x float> %214, <8 x float> undef, <8 x i32> zeroinitializer
  %216 = fmul contract <8 x float> %178, %215
  %217 = extractelement <8 x float> %216, i64 7
  %218 = extractelement <8 x float> %216, i64 6
  %219 = extractelement <8 x float> %216, i64 5
  %220 = extractelement <8 x float> %216, i64 4
  %221 = extractelement <8 x float> %216, i64 3
  %222 = extractelement <8 x float> %216, i64 2
  %223 = extractelement <8 x float> %216, i64 1
  %224 = extractelement <8 x float> %216, i64 0
  br i1 %145, label %225, label %228

225:                                              ; preds = %176
  %226 = call i32 asm sideeffect "{\0A.reg .b8 byte0;\0A.reg .b8 byte1;\0A.reg .b8 byte2;\0A.reg .b8 byte3;\0Acvt.rn.satfinite.e2m1x2.f32   byte0, $2, $1;\0Acvt.rn.satfinite.e2m1x2.f32   byte1, $4, $3;\0Acvt.rn.satfinite.e2m1x2.f32   byte2, $6, $5;\0Acvt.rn.satfinite.e2m1x2.f32   byte3, $8, $7;\0Amov.b32 $0, {byte0, byte1, byte2, byte3};\0A}\0A", "=r,f,f,f,f,f,f,f,f"(float %224, float %223, float %222, float %221, float %220, float %219, float %218, float %217)
  %227 = bitcast i32 %226 to <4 x i8>
  store <4 x i8> %227, ptr %143, align 4
  br label %229

228:                                              ; preds = %176
  br label %229

229:                                              ; preds = %228, %225
  %230 = sdiv i64 %108, 2
  %231 = mul i64 %230, 2
  %232 = sub i64 %108, %231
  %233 = icmp ne i64 %232, 0
  %234 = and i1 %109, %233
  %235 = select i1 %234, i64 2, i64 0
  %236 = add i64 %232, %235
  %237 = icmp eq i64 %236, 0
  br i1 %237, label %238, label %264

238:                                              ; preds = %229
  %239 = icmp eq i64 %231, %108
  %240 = xor i64 %108, 2
  %241 = ashr i64 %240, 63
  %242 = select i1 %239, i64 0, i64 %241
  %243 = add i64 %230, %242
  %244 = sdiv i64 %138, 32
  %245 = mul i64 %244, 32
  %246 = sub i64 %138, %245
  %247 = icmp ne i64 %246, 0
  %248 = and i1 %139, %247
  %249 = select i1 %248, i64 32, i64 0
  %250 = add i64 %246, %249
  %251 = mul i64 %250, 16
  %252 = icmp eq i64 %245, %138
  %253 = xor i64 %138, 32
  %254 = ashr i64 %253, 63
  %255 = select i1 %252, i64 0, i64 %254
  %256 = add i64 %244, %255
  %257 = mul i64 %256, 4
  %258 = add i64 %251, %257
  %259 = add i64 %258, %243
  %260 = trunc i64 %259 to i32
  %261 = sext i32 %260 to i64
  %262 = trunc i64 %261 to i32
  %263 = getelementptr inbounds i8, ptr addrspace(3) %115, i32 %262
  store i8 %203, ptr addrspace(3) %263, align 1
  br label %265

264:                                              ; preds = %229
  br label %265

265:                                              ; preds = %264, %238
  br label %130

266:                                              ; preds = %146
  call void @llvm.nvvm.fence.proxy.async.shared_cta()
  br label %267

267:                                              ; preds = %277, %266
  %268 = phi i64 [ 0, %266 ], [ %271, %277 ]
  %269 = icmp eq i64 %268, 1
  %270 = add i64 %268, 1
  %271 = select i1 %269, i64 %268, i64 %270
  br i1 %269, label %272, label %273

272:                                              ; preds = %267
  br label %282

273:                                              ; preds = %267
  %274 = add i64 %24, %268
  %275 = icmp sge i64 %274, 112
  br i1 %275, label %276, label %277

276:                                              ; preds = %273
  br label %282

277:                                              ; preds = %273
  %278 = mul i64 %268, 512
  %279 = trunc i64 %278 to i32
  %280 = getelementptr inbounds i8, ptr addrspace(3) @grouped_quantize_dynamic_scaled_async_fp4_kernel_81b8054e._global_alloc_1._gpu_shared_mem, i32 %279
  %281 = trunc i64 %274 to i32
  call void @llvm.nvvm.cp.async.bulk.tensor.s2g.tile.4d(ptr addrspace(3) %280, ptr %22, i32 0, i32 0, i32 %281, i32 %28, i64 1652821063244972032, i1 false)
  br label %267

282:                                              ; preds = %276, %272
  call void @llvm.nvvm.cp.async.bulk.commit.group()
  call void @llvm.nvvm.cp.async.bulk.wait.group.read(i32 0)
  br label %284

283:                                              ; preds = %146
  br label %284

284:                                              ; preds = %283, %282
  br label %285

285:                                              ; preds = %284, %100
  ret void
}

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.wait() #2

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 65535) i32 @llvm.nvvm.read.ptx.sreg.ctaid.y() #3

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind willreturn memory(none)
declare float @llvm.nvvm.rcp.approx.ftz.f(float) #4

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #3

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.launch.dependents() #2

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #3

; Function Attrs: convergent nocallback nounwind memory(inaccessiblemem: readwrite)
declare i32 @llvm.nvvm.shfl.sync.bfly.i32(i32, i32, i32, i32) #5

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i32 @llvm.smax.i32(i32, i32) #6

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #7

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.smin.i64(i64, i64) #6

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.smax.i64(i64, i64) #6

; Function Attrs: nocallback nounwind
declare void @llvm.nvvm.fence.proxy.async.shared_cta() #8

; Function Attrs: convergent nocallback nofree nosync nounwind willreturn
declare void @llvm.nvvm.cp.async.bulk.tensor.s2g.tile.4d(ptr addrspace(3) readonly, ptr readonly, i32, i32, i32, i32, i64, i1 immarg) #9

; Function Attrs: nounwind
declare void @llvm.nvvm.cp.async.bulk.commit.group() #2

; Function Attrs: nounwind
declare void @llvm.nvvm.cp.async.bulk.wait.group.read(i32 immarg) #2

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.end.p0(ptr captures(none)) #10

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.start.p0(ptr captures(none)) #10

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat>, i64 immarg) #3

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat>) #6

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat>, <2 x bfloat>, i64 immarg) #3

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare bfloat @llvm.vector.reduce.fmax.v8bf16(<8 x bfloat>) #6

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare bfloat @llvm.maxnum.bf16(bfloat, bfloat) #6

attributes #0 = { noinline "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #1 = { convergent norecurse "nvvm.maxntid"="128" "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #2 = { nounwind }
attributes #3 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #4 = { nocallback nocreateundeforpoison nofree nosync nounwind willreturn memory(none) }
attributes #5 = { convergent nocallback nounwind memory(inaccessiblemem: readwrite) }
attributes #6 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none) }
attributes #7 = { convergent nocallback nounwind }
attributes #8 = { nocallback nounwind }
attributes #9 = { convergent nocallback nofree nosync nounwind willreturn }
attributes #10 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
