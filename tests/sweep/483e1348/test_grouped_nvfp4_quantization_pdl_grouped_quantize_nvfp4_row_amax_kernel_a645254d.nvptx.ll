; ModuleID = 'test_grouped_nvfp4_quantization_pdl.mojo'
source_filename = "test_grouped_nvfp4_quantization_pdl.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

@grouped_quantize_nvfp4_row_amax_kernel_a645254d._global_alloc_0._gpu_shared_mem = internal addrspace(3) global [1 x i32] undef, align 16

; Function Attrs: noinline
define internal void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc() #0 {
  call void @llvm.nvvm.griddepcontrol.wait()
  ret void
}

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @grouped_quantize_nvfp4_row_amax_kernel_a645254d(ptr noundef nonnull readonly byval({ ptr, { { i64, {} }, { {}, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64, {}, {}, {}, {} }, { {}, {}, {}, {}, {} } } }) %1, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %2, ptr noundef nonnull readonly byval({ ptr, { { i64, {} }, { {}, {} } } }) %3, ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %4, ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %5, { { i64, [1 x i64] }, i8 } noundef %6) #1 {
  %8 = alloca { i64, [1 x i64] }, i64 1, align 8
  %9 = load { ptr, { { {} }, { {} } } }, ptr %5, align 8
  %10 = load { ptr, { { {} }, { {} } } }, ptr %4, align 8
  %11 = load { ptr, { { i64, {} }, { {}, {} } } }, ptr %3, align 8
  %12 = load { ptr, { { i64 }, { {} } } }, ptr %2, align 8
  %13 = load { ptr, { { i64, {}, {}, {}, {} }, { {}, {}, {}, {}, {} } } }, ptr %1, align 8
  %14 = load { ptr, { { i64, {} }, { {}, {} } } }, ptr %0, align 8
  %15 = extractvalue { ptr, { { i64, {} }, { {}, {} } } } %14, 0
  %16 = extractvalue { ptr, { { i64, {} }, { {}, {} } } } %14, 1, 0, 0
  %17 = extractvalue { ptr, { { i64, {}, {}, {}, {} }, { {}, {}, {}, {}, {} } } } %13, 0
  %18 = extractvalue { ptr, { { i64 }, { {} } } } %12, 0
  %19 = extractvalue { ptr, { { i64, {} }, { {}, {} } } } %11, 0
  %20 = extractvalue { ptr, { { {} }, { {} } } } %10, 0
  %21 = extractvalue { ptr, { { {} }, { {} } } } %9, 0
  %22 = call float @llvm.nvvm.rcp.approx.ftz.f(float 6.000000e+00)
  %23 = call float @llvm.nvvm.rcp.approx.ftz.f(float 1.000000e+00)
  %24 = getelementptr inbounds i32, ptr %20, i32 32
  %25 = udiv i64 %16, 4
  %26 = urem i64 %16, 4
  %27 = icmp ne i64 %26, 0
  %28 = select i1 %27, i64 1, i64 0
  %29 = add i64 %25, %28
  %30 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %31 = zext i32 %30 to i64
  %32 = trunc i64 %31 to i32
  %33 = sext i32 %32 to i64
  %34 = getelementptr inbounds i32, ptr %21, i64 %33
  %35 = getelementptr inbounds i32, ptr %20, i64 %33
  %36 = icmp slt i64 %31, 32
  %37 = select i1 %36, i1 %36, i1 false
  %38 = icmp eq i64 %31, 0
  %39 = sdiv i64 %31, 32
  %40 = mul i64 %39, 32
  %41 = icmp eq i64 %40, %31
  %42 = xor i64 %31, 32
  %43 = ashr i64 %42, 63
  %44 = select i1 %41, i64 0, i64 %43
  %45 = add i64 %39, %44
  %46 = sub i64 %31, %40
  %47 = icmp slt i64 %31, 0
  %48 = icmp ne i64 %46, 0
  %49 = and i1 %47, %48
  %50 = select i1 %49, i64 32, i64 0
  %51 = add i64 %46, %50
  %52 = icmp slt i64 %51, 0
  %53 = mul i64 %51, 8
  %54 = icmp eq i64 %51, 0
  %55 = mul i64 %51, 16
  %56 = icmp slt i64 %51, 32
  %57 = trunc i64 %51 to i32
  %58 = sext i32 %57 to i64
  %59 = getelementptr inbounds i32, ptr %20, i64 %58
  %60 = getelementptr inbounds i32, ptr %21, i64 %58
  call void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc()
  call void @llvm.nvvm.griddepcontrol.launch.dependents()
  %61 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %62 = zext i32 %61 to i64
  %63 = mul i64 %62, 4
  %64 = add i64 %63, %45
  %65 = mul i64 %64, 3584
  %66 = getelementptr inbounds bfloat, ptr %18, i64 %64
  %67 = icmp slt i64 %64, %16
  %68 = sub i64 %62, %29
  %69 = mul i64 %68, 57344
  %70 = icmp sge i64 %62, %29
  br i1 %70, label %71, label %173

71:                                               ; preds = %7
  br i1 %36, label %72, label %99

72:                                               ; preds = %71
  br i1 %37, label %73, label %82

73:                                               ; preds = %72
  %74 = load i32, ptr %35, align 4, !invariant.load !1
  %75 = zext i32 %74 to i64
  %76 = udiv i64 %75, 128
  %77 = load i32, ptr %34, align 4, !invariant.load !1
  %78 = zext i32 %77 to i64
  %79 = add i64 %76, %78
  %80 = icmp sle i64 %79, %68
  %81 = select i1 %80, i64 %31, i64 0
  br label %83

82:                                               ; preds = %72
  br label %83

83:                                               ; preds = %82, %73
  %84 = phi i64 [ 0, %82 ], [ %81, %73 ]
  %85 = trunc i64 %84 to i32
  %86 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %85, i32 16, i32 31)
  %87 = call i32 @llvm.smax.i32(i32 %85, i32 %86)
  %88 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %87, i32 8, i32 31)
  %89 = call i32 @llvm.smax.i32(i32 %87, i32 %88)
  %90 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %89, i32 4, i32 31)
  %91 = call i32 @llvm.smax.i32(i32 %89, i32 %90)
  %92 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %91, i32 2, i32 31)
  %93 = call i32 @llvm.smax.i32(i32 %91, i32 %92)
  %94 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %93, i32 1, i32 31)
  %95 = call i32 @llvm.smax.i32(i32 %93, i32 %94)
  br i1 %38, label %96, label %97

96:                                               ; preds = %83
  store i32 %95, ptr addrspace(3) @grouped_quantize_nvfp4_row_amax_kernel_a645254d._global_alloc_0._gpu_shared_mem, align 4
  br label %98

97:                                               ; preds = %83
  br label %98

98:                                               ; preds = %97, %96
  br label %100

99:                                               ; preds = %71
  br label %100

100:                                              ; preds = %99, %98
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %101 = load i32, ptr addrspace(3) @grouped_quantize_nvfp4_row_amax_kernel_a645254d._global_alloc_0._gpu_shared_mem, align 4
  %102 = sext i32 %101 to i64
  %103 = trunc i64 %102 to i32
  %104 = sext i32 %103 to i64
  %105 = getelementptr inbounds i32, ptr %20, i64 %104
  %106 = load i32, ptr %105, align 4, !invariant.load !1
  %107 = zext i32 %106 to i64
  %108 = add i64 %102, 1
  %109 = trunc i64 %108 to i32
  %110 = sext i32 %109 to i64
  %111 = getelementptr inbounds i32, ptr %20, i64 %110
  %112 = load i32, ptr %111, align 4, !invariant.load !1
  %113 = zext i32 %112 to i64
  %114 = udiv i64 %107, 128
  %115 = getelementptr inbounds i32, ptr %21, i64 %104
  %116 = load i32, ptr %115, align 4, !invariant.load !1
  %117 = zext i32 %116 to i64
  %118 = add i64 %114, %117
  %119 = sub i64 %68, %118
  %120 = mul i64 %119, 128
  %121 = sub i64 %113, %107
  %122 = sub i64 %121, %120
  %123 = call i64 @llvm.smin.i64(i64 %122, i64 128)
  %124 = sub i64 %123, %51
  %125 = call i64 @llvm.smax.i64(i64 %124, i64 0)
  %126 = udiv i64 %121, 128
  %127 = urem i64 %121, 128
  %128 = icmp ne i64 %127, 0
  %129 = select i1 %128, i64 1, i64 0
  %130 = add i64 %126, %129
  %131 = icmp slt i64 %119, %130
  br i1 %131, label %132, label %171

132:                                              ; preds = %100
  %133 = sdiv i64 %125, -32
  %134 = mul i64 %133, -32
  %135 = icmp eq i64 %134, %125
  %136 = xor i64 %125, -32
  %137 = ashr i64 %136, 63
  %138 = select i1 %135, i64 0, i64 %137
  %139 = add i64 %133, %138
  %140 = sub i64 0, %139
  %141 = call i64 @llvm.smin.i64(i64 %140, i64 4)
  %142 = call i64 @llvm.smax.i64(i64 %141, i64 4)
  br label %143

143:                                              ; preds = %170, %132
  %144 = phi i64 [ %45, %132 ], [ %156, %170 ]
  %145 = phi i64 [ 0, %132 ], [ %157, %170 ]
  %146 = mul i64 %144, 512
  %147 = add i64 %69, %146
  %148 = add i64 %147, %55
  %149 = add i64 %144, 4
  %150 = icmp slt i64 %149, %144
  %151 = select i1 %150, i64 1, i64 0
  %152 = icmp sge i64 %144, 112
  %153 = icmp eq i64 %145, 0
  %154 = xor i1 %153, true
  %155 = or i1 %154, %152
  %156 = select i1 %155, i64 %144, i64 %149
  %157 = select i1 %155, i64 %145, i64 %151
  br i1 %155, label %158, label %159

158:                                              ; preds = %143
  br label %172

159:                                              ; preds = %143
  br label %160

160:                                              ; preds = %163, %159
  %161 = phi i64 [ %141, %159 ], [ %166, %163 ]
  %162 = icmp slt i64 %161, %142
  br i1 %162, label %163, label %170

163:                                              ; preds = %160
  %164 = icmp eq i64 %161, %142
  %165 = add i64 %161, 1
  %166 = select i1 %164, i64 %161, i64 %165
  %167 = mul i64 %161, 4
  %168 = add i64 %148, %167
  %169 = getelementptr inbounds i8, ptr %17, i64 %168
  store <4 x i8> zeroinitializer, ptr %169, align 4
  br label %160

170:                                              ; preds = %160
  br label %143

171:                                              ; preds = %100
  br label %172

172:                                              ; preds = %171, %158
  br label %454

173:                                              ; preds = %7
  br i1 %56, label %174, label %182

174:                                              ; preds = %173
  %175 = load i32, ptr %59, align 4, !invariant.load !1
  %176 = load i32, ptr %60, align 4, !invariant.load !1
  %177 = sext i32 %175 to i64
  %178 = icmp sle i64 %177, %64
  %179 = select i1 %178, i32 %175, i32 0
  %180 = select i1 %178, i32 %176, i32 0
  %181 = select i1 %178, i32 %57, i32 -1
  br label %183

182:                                              ; preds = %173
  br label %183

183:                                              ; preds = %182, %174
  %184 = phi i32 [ -1, %182 ], [ %181, %174 ]
  %185 = phi i32 [ 0, %182 ], [ %179, %174 ]
  %186 = phi i32 [ 0, %182 ], [ %180, %174 ]
  %187 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %184, i32 16, i32 31)
  %188 = call i32 @llvm.smax.i32(i32 %184, i32 %187)
  %189 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %188, i32 8, i32 31)
  %190 = call i32 @llvm.smax.i32(i32 %188, i32 %189)
  %191 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %190, i32 4, i32 31)
  %192 = call i32 @llvm.smax.i32(i32 %190, i32 %191)
  %193 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %192, i32 2, i32 31)
  %194 = call i32 @llvm.smax.i32(i32 %192, i32 %193)
  %195 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %194, i32 1, i32 31)
  %196 = call i32 @llvm.smax.i32(i32 %194, i32 %195)
  %197 = sext i32 %196 to i64
  %198 = trunc i64 %197 to i32
  %199 = icmp eq i32 %184, %198
  %200 = select i1 %199, i32 %185, i32 -1
  %201 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %200, i32 16, i32 31)
  %202 = call i32 @llvm.smax.i32(i32 %200, i32 %201)
  %203 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %202, i32 8, i32 31)
  %204 = call i32 @llvm.smax.i32(i32 %202, i32 %203)
  %205 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %204, i32 4, i32 31)
  %206 = call i32 @llvm.smax.i32(i32 %204, i32 %205)
  %207 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %206, i32 2, i32 31)
  %208 = call i32 @llvm.smax.i32(i32 %206, i32 %207)
  %209 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %208, i32 1, i32 31)
  %210 = call i32 @llvm.smax.i32(i32 %208, i32 %209)
  %211 = sext i32 %210 to i64
  %212 = sub i64 %64, %211
  %213 = icmp slt i64 %212, 0
  %214 = select i1 %199, i32 %186, i32 -1
  %215 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %214, i32 16, i32 31)
  %216 = call i32 @llvm.smax.i32(i32 %214, i32 %215)
  %217 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %216, i32 8, i32 31)
  %218 = call i32 @llvm.smax.i32(i32 %216, i32 %217)
  %219 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %218, i32 4, i32 31)
  %220 = call i32 @llvm.smax.i32(i32 %218, i32 %219)
  %221 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %220, i32 2, i32 31)
  %222 = call i32 @llvm.smax.i32(i32 %220, i32 %221)
  %223 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %222, i32 1, i32 31)
  %224 = call i32 @llvm.smax.i32(i32 %222, i32 %223)
  %225 = sext i32 %224 to i64
  %226 = load i32, ptr %24, align 4, !invariant.load !1
  %227 = zext i32 %226 to i64
  %228 = icmp slt i64 %64, %227
  %229 = select i1 %67, i1 %228, i1 false
  %230 = icmp sge i64 %197, 0
  %231 = select i1 %229, i1 %230, i1 false
  br i1 %231, label %232, label %452

232:                                              ; preds = %183
  %233 = udiv i64 %211, 128
  %234 = add i64 %233, %225
  %235 = udiv i64 %212, 128
  %236 = add i64 %234, %235
  %237 = mul i64 %236, 57344
  %238 = sdiv i64 %212, 128
  %239 = mul i64 %238, 128
  %240 = sub i64 %212, %239
  %241 = icmp ne i64 %240, 0
  %242 = and i1 %213, %241
  %243 = select i1 %242, i64 128, i64 0
  %244 = add i64 %240, %243
  %245 = sdiv i64 %244, 32
  %246 = mul i64 %245, 32
  %247 = sub i64 %244, %246
  %248 = icmp slt i64 %244, 0
  %249 = icmp ne i64 %247, 0
  %250 = and i1 %248, %249
  %251 = select i1 %250, i64 32, i64 0
  %252 = add i64 %247, %251
  %253 = mul i64 %252, 16
  %254 = icmp eq i64 %246, %244
  %255 = xor i64 %244, 32
  %256 = ashr i64 %255, 63
  %257 = select i1 %254, i64 0, i64 %256
  %258 = add i64 %245, %257
  %259 = mul i64 %258, 4
  %260 = extractvalue { { i64, [1 x i64] }, i8 } %6, 1
  %261 = icmp eq i8 %260, 1
  %262 = select i1 %261, i64 1, i64 0
  %263 = icmp eq i64 %262, 1
  br i1 %263, label %264, label %280

264:                                              ; preds = %232
  call void @llvm.lifetime.end.p0(ptr %8)
  call void @llvm.lifetime.start.p0(ptr %8)
  %265 = extractvalue { { i64, [1 x i64] }, i8 } %6, 0
  store { i64, [1 x i64] } %265, ptr %8, align 8
  %266 = getelementptr { { { ptr, { { i64 }, { {} } } } } }, ptr %8, i32 0, i32 0
  %267 = getelementptr { { ptr, { { i64 }, { {} } } } }, ptr %266, i32 0, i32 0
  %268 = load { ptr, { { i64 }, { {} } } }, ptr %267, align 8
  call void @llvm.lifetime.end.p0(ptr %8)
  %269 = extractvalue { ptr, { { i64 }, { {} } } } %268, 0
  %270 = getelementptr inbounds i32, ptr %269, i64 %64
  %271 = load i32, ptr %270, align 4, !invariant.load !1
  %272 = zext i32 %271 to i64
  %273 = sdiv i64 %272, 1
  %274 = mul i64 %273, 1
  %275 = icmp eq i64 %274, %272
  %276 = xor i64 %272, 1
  %277 = ashr i64 %276, 63
  %278 = select i1 %275, i64 0, i64 %277
  %279 = add i64 %273, %278
  br label %281

280:                                              ; preds = %232
  br label %281

281:                                              ; preds = %280, %264
  %282 = phi i64 [ %279, %264 ], [ %64, %280 ]
  %283 = mul i64 %282, 7168
  br label %284

284:                                              ; preds = %329, %281
  %285 = phi float [ 0.000000e+00, %281 ], [ %330, %329 ]
  %286 = phi i64 [ 0, %281 ], [ %295, %329 ]
  %287 = phi i64 [ 0, %281 ], [ %296, %329 ]
  %288 = add i64 %286, 256
  %289 = icmp slt i64 %288, %286
  %290 = select i1 %289, i64 1, i64 0
  %291 = icmp sge i64 %286, 7168
  %292 = icmp eq i64 %287, 0
  %293 = xor i1 %292, true
  %294 = or i1 %293, %291
  %295 = select i1 %294, i64 %286, i64 %288
  %296 = select i1 %294, i64 %287, i64 %290
  br i1 %294, label %297, label %306

297:                                              ; preds = %284
  %298 = call float asm sideeffect "redux.sync.max.NaN.f32 $0, $1, $2;", "=f,f,i"(float %285, i32 -1)
  %299 = fdiv float %298, 2.688000e+03
  %300 = call float @llvm.maxnum.f32(float %299, float 1.000000e-30)
  %301 = fptrunc float %300 to bfloat
  %302 = fpext bfloat %301 to float
  %303 = fdiv float 1.000000e+00, %302
  %304 = insertelement <8 x float> undef, float %303, i32 0
  %305 = shufflevector <8 x float> %304, <8 x float> undef, <8 x i32> zeroinitializer
  br i1 %54, label %331, label %332

306:                                              ; preds = %284
  %307 = add i64 %286, %53
  %308 = add i64 %283, %307
  %309 = getelementptr inbounds bfloat, ptr %19, i64 %308
  %310 = icmp slt i64 %307, 7168
  br i1 %310, label %311, label %328

311:                                              ; preds = %306
  %312 = load <8 x bfloat>, ptr %309, align 16, !invariant.load !1
  %313 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %312, i64 0)
  %314 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %313)
  %315 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> poison, <2 x bfloat> %314, i64 0)
  %316 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %312, i64 2)
  %317 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %316)
  %318 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %315, <2 x bfloat> %317, i64 2)
  %319 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %312, i64 4)
  %320 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %319)
  %321 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %318, <2 x bfloat> %320, i64 4)
  %322 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %312, i64 6)
  %323 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %322)
  %324 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %321, <2 x bfloat> %323, i64 6)
  %325 = call bfloat @llvm.vector.reduce.fmax.v8bf16(<8 x bfloat> %324)
  %326 = fpext bfloat %325 to float
  %327 = call float @llvm.maxnum.f32(float %285, float %326)
  br label %329

328:                                              ; preds = %306
  br label %329

329:                                              ; preds = %328, %311
  %330 = phi float [ %285, %328 ], [ %327, %311 ]
  br label %284

331:                                              ; preds = %297
  store bfloat %301, ptr %66, align 2
  br label %333

332:                                              ; preds = %297
  br label %333

333:                                              ; preds = %332, %331
  br label %334

334:                                              ; preds = %451, %333
  %335 = phi i64 [ 0, %333 ], [ %344, %451 ]
  %336 = phi i64 [ 0, %333 ], [ %345, %451 ]
  %337 = add i64 %335, 256
  %338 = icmp slt i64 %337, %335
  %339 = select i1 %338, i64 1, i64 0
  %340 = icmp sge i64 %335, 7168
  %341 = icmp eq i64 %336, 0
  %342 = xor i1 %341, true
  %343 = or i1 %342, %340
  %344 = select i1 %343, i64 %335, i64 %337
  %345 = select i1 %343, i64 %336, i64 %339
  br i1 %343, label %346, label %347

346:                                              ; preds = %334
  br label %453

347:                                              ; preds = %334
  %348 = add i64 %335, %53
  %349 = add i64 %283, %348
  %350 = getelementptr inbounds bfloat, ptr %19, i64 %349
  %351 = icmp slt i64 %348, 7168
  br i1 %351, label %352, label %354

352:                                              ; preds = %347
  %353 = load <8 x bfloat>, ptr %350, align 16, !invariant.load !1
  br label %355

354:                                              ; preds = %347
  br label %355

355:                                              ; preds = %354, %352
  %356 = phi <8 x bfloat> [ zeroinitializer, %354 ], [ %353, %352 ]
  %357 = fpext <8 x bfloat> %356 to <8 x float>
  %358 = fmul contract <8 x float> %357, %305
  %359 = fptrunc <8 x float> %358 to <8 x bfloat>
  %360 = fpext <8 x bfloat> %359 to <8 x float>
  %361 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %359, i64 0)
  %362 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %361)
  %363 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> poison, <2 x bfloat> %362, i64 0)
  %364 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %359, i64 2)
  %365 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %364)
  %366 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %363, <2 x bfloat> %365, i64 2)
  %367 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %359, i64 4)
  %368 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %367)
  %369 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %366, <2 x bfloat> %368, i64 4)
  %370 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat> %359, i64 6)
  %371 = call <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat> %370)
  %372 = call <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat> %369, <2 x bfloat> %371, i64 6)
  %373 = call bfloat @llvm.vector.reduce.fmax.v8bf16(<8 x bfloat> %372)
  %374 = insertelement <2 x bfloat> undef, bfloat %373, i32 0
  %375 = shufflevector <2 x bfloat> %374, <2 x bfloat> undef, <2 x i32> zeroinitializer
  %376 = bitcast <2 x bfloat> %375 to i32
  %377 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %376, i32 1, i32 31)
  %378 = bitcast i32 %377 to <2 x bfloat>
  %379 = extractelement <2 x bfloat> %378, i64 0
  %380 = call bfloat @llvm.maxnum.bf16(bfloat %379, bfloat %373)
  %381 = fpext bfloat %380 to float
  %382 = fmul contract float %381, %22
  %383 = call i16 asm "cvt.rn.satfinite.e4m3x2.f32 $0, $1, $2;", "=h,f,f"(float 0.000000e+00, float %382)
  %384 = trunc i16 %383 to i8
  %385 = zext i8 %384 to i16
  %386 = call i32 asm "cvt.rn.f16x2.e4m3x2 $0, $1;", "=r,h"(i16 %385)
  %387 = trunc i32 %386 to i16
  %388 = bitcast i16 %387 to half
  %389 = fpext half %388 to float
  %390 = fmul contract float %389, %23
  %391 = call float @llvm.nvvm.rcp.approx.ftz.f(float %390)
  %392 = fcmp oeq float %381, 0.000000e+00
  %393 = xor i1 %392, true
  %394 = select i1 %393, float %391, float 0.000000e+00
  %395 = insertelement <8 x float> undef, float %394, i32 0
  %396 = shufflevector <8 x float> %395, <8 x float> undef, <8 x i32> zeroinitializer
  %397 = fmul contract <8 x float> %360, %396
  %398 = extractelement <8 x float> %397, i64 7
  %399 = extractelement <8 x float> %397, i64 6
  %400 = extractelement <8 x float> %397, i64 5
  %401 = extractelement <8 x float> %397, i64 4
  %402 = extractelement <8 x float> %397, i64 3
  %403 = extractelement <8 x float> %397, i64 2
  %404 = extractelement <8 x float> %397, i64 1
  %405 = extractelement <8 x float> %397, i64 0
  br i1 %351, label %406, label %418

406:                                              ; preds = %355
  %407 = sdiv i64 %348, 2
  %408 = mul i64 %407, 2
  %409 = icmp eq i64 %408, %348
  %410 = xor i64 %348, 2
  %411 = ashr i64 %410, 63
  %412 = select i1 %409, i64 0, i64 %411
  %413 = add i64 %407, %412
  %414 = call i32 asm sideeffect "{\0A.reg .b8 byte0;\0A.reg .b8 byte1;\0A.reg .b8 byte2;\0A.reg .b8 byte3;\0Acvt.rn.satfinite.e2m1x2.f32   byte0, $2, $1;\0Acvt.rn.satfinite.e2m1x2.f32   byte1, $4, $3;\0Acvt.rn.satfinite.e2m1x2.f32   byte2, $6, $5;\0Acvt.rn.satfinite.e2m1x2.f32   byte3, $8, $7;\0Amov.b32 $0, {byte0, byte1, byte2, byte3};\0A}\0A", "=r,f,f,f,f,f,f,f,f"(float %405, float %404, float %403, float %402, float %401, float %400, float %399, float %398)
  %415 = bitcast i32 %414 to <4 x i8>
  %416 = add i64 %65, %413
  %417 = getelementptr inbounds i8, ptr %15, i64 %416
  store <4 x i8> %415, ptr %417, align 4
  br label %419

418:                                              ; preds = %355
  br label %419

419:                                              ; preds = %418, %406
  %420 = zext i8 %384 to i32
  %421 = call i32 @llvm.nvvm.shfl.sync.down.i32(i32 -1, i32 %420, i32 2, i32 31)
  %422 = shl i32 %421, 8
  %423 = or i32 %420, %422
  %424 = call i32 @llvm.nvvm.shfl.sync.down.i32(i32 -1, i32 %420, i32 4, i32 31)
  %425 = shl i32 %424, 16
  %426 = or i32 %423, %425
  %427 = call i32 @llvm.nvvm.shfl.sync.down.i32(i32 -1, i32 %420, i32 6, i32 31)
  %428 = shl i32 %427, 24
  %429 = or i32 %426, %428
  %430 = bitcast i32 %429 to <4 x i8>
  br i1 %351, label %431, label %440

431:                                              ; preds = %419
  %432 = sdiv i64 %51, 8
  %433 = mul i64 %432, 8
  %434 = sub i64 %51, %433
  %435 = icmp ne i64 %434, 0
  %436 = and i1 %52, %435
  %437 = select i1 %436, i64 8, i64 0
  %438 = add i64 %434, %437
  %439 = icmp eq i64 %438, 0
  br label %441

440:                                              ; preds = %419
  br label %441

441:                                              ; preds = %440, %431
  %442 = phi i1 [ false, %440 ], [ %439, %431 ]
  br i1 %442, label %443, label %450

443:                                              ; preds = %441
  %444 = udiv i64 %348, 64
  %445 = mul i64 %444, 512
  %446 = add i64 %237, %445
  %447 = add i64 %446, %253
  %448 = add i64 %447, %259
  %449 = getelementptr inbounds i8, ptr %17, i64 %448
  store <4 x i8> %430, ptr %449, align 4
  br label %451

450:                                              ; preds = %441
  br label %451

451:                                              ; preds = %450, %443
  br label %334

452:                                              ; preds = %183
  br label %453

453:                                              ; preds = %452, %346
  br label %454

454:                                              ; preds = %453, %172
  ret void
}

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.wait() #2

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind willreturn memory(none)
declare float @llvm.nvvm.rcp.approx.ftz.f(float) #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #4

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.launch.dependents() #2

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #4

; Function Attrs: convergent nocallback nounwind memory(inaccessiblemem: readwrite)
declare i32 @llvm.nvvm.shfl.sync.bfly.i32(i32, i32, i32, i32) #5

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i32 @llvm.smax.i32(i32, i32) #6

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.end.p0(ptr captures(none)) #7

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.start.p0(ptr captures(none)) #7

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare <2 x bfloat> @llvm.vector.extract.v2bf16.v8bf16(<8 x bfloat>, i64 immarg) #4

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare <2 x bfloat> @llvm.nvvm.fabs.v2bf16(<2 x bfloat>) #6

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare <8 x bfloat> @llvm.vector.insert.v8bf16.v2bf16(<8 x bfloat>, <2 x bfloat>, i64 immarg) #4

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare bfloat @llvm.vector.reduce.fmax.v8bf16(<8 x bfloat>) #6

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare float @llvm.maxnum.f32(float, float) #6

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare bfloat @llvm.maxnum.bf16(bfloat, bfloat) #6

; Function Attrs: convergent nocallback nounwind memory(inaccessiblemem: readwrite)
declare i32 @llvm.nvvm.shfl.sync.down.i32(i32, i32, i32, i32) #5

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #8

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.smin.i64(i64, i64) #6

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.smax.i64(i64, i64) #6

attributes #0 = { noinline "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #1 = { convergent norecurse "nvvm.maxntid"="128" "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #2 = { nounwind }
attributes #3 = { nocallback nocreateundeforpoison nofree nosync nounwind willreturn memory(none) }
attributes #4 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #5 = { convergent nocallback nounwind memory(inaccessiblemem: readwrite) }
attributes #6 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none) }
attributes #7 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #8 = { convergent nocallback nounwind }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
