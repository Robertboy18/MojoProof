; ModuleID = 'test_warp_bitonic_sort.mojo'
source_filename = "test_warp_bitonic_sort.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

@group_limited_router_float32_float32_t64_1852864e.shared_mem_storage_0._gpu_shared_mem = internal addrspace(3) global [1 x { [32 x { i64, float }] }] undef, align 8
@group_limited_router_float32_float32_t64_1852864e.selected_group_storage_1._gpu_shared_mem = internal addrspace(3) global [1 x { [4 x i32] }] undef, align 4

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @group_limited_router_float32_float32_t64_1852864e(ptr noundef nonnull readonly byval({ ptr, { { {}, {} }, { {}, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { {}, {} }, { {}, {} } } }) %1, ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %2, float noundef %3, ptr noundef nonnull readonly byval({ { { { ptr } } } }) %4) #0 {
  %6 = load { ptr, { { {} }, { {} } } }, ptr %2, align 8
  %7 = load { ptr, { { {}, {} }, { {}, {} } } }, ptr %1, align 8
  %8 = load { ptr, { { {}, {} }, { {}, {} } } }, ptr %0, align 8
  %9 = extractvalue { ptr, { { {}, {} }, { {}, {} } } } %8, 0
  %10 = extractvalue { ptr, { { {}, {} }, { {}, {} } } } %7, 0
  %11 = extractvalue { ptr, { { {} }, { {} } } } %6, 0
  %12 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %13 = mul i32 %12, 8
  %14 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %15 = zext i32 %14 to i64
  %16 = icmp slt i64 %15, 8
  %17 = icmp slt i64 %15, 32
  %18 = mul i64 %15, 2
  %19 = add i64 %18, 1
  %20 = icmp slt i64 %15, 4
  %21 = select i1 %16, i64 %15, i64 0
  %22 = trunc i64 %21 to i32
  %23 = udiv i64 %15, 32
  %24 = trunc i64 %15 to i32
  %25 = getelementptr inbounds { i64, float }, ptr addrspace(3) @group_limited_router_float32_float32_t64_1852864e.shared_mem_storage_0._gpu_shared_mem, i32 %24
  %26 = trunc i64 %19 to i32
  %27 = getelementptr inbounds { i64, float }, ptr addrspace(3) @group_limited_router_float32_float32_t64_1852864e.shared_mem_storage_0._gpu_shared_mem, i32 %26
  %28 = getelementptr { i64, float }, ptr addrspace(3) %27, i32 0, i32 1
  %29 = trunc i64 %18 to i32
  %30 = getelementptr inbounds { i64, float }, ptr addrspace(3) @group_limited_router_float32_float32_t64_1852864e.shared_mem_storage_0._gpu_shared_mem, i32 %29
  %31 = getelementptr { i64, float }, ptr addrspace(3) %30, i32 0, i32 1
  %32 = getelementptr inbounds i32, ptr addrspace(3) @group_limited_router_float32_float32_t64_1852864e.selected_group_storage_1._gpu_shared_mem, i32 %24
  %33 = sdiv i64 %15, 8
  %34 = mul i64 %33, 8
  %35 = sub i64 %15, %34
  %36 = icmp slt i64 %15, 0
  %37 = icmp ne i64 %35, 0
  %38 = and i1 %36, %37
  %39 = select i1 %38, i64 1, i64 0
  %40 = sub i64 %33, %39
  %41 = mul i64 %40, 2
  %42 = select i1 %38, i64 8, i64 0
  %43 = add i64 %35, %42
  %44 = trunc i64 %43 to i32
  %45 = icmp slt i64 %43, 8
  %46 = add i64 %41, %43
  %47 = trunc i64 %46 to i32
  %48 = getelementptr inbounds { i64, float }, ptr addrspace(3) @group_limited_router_float32_float32_t64_1852864e.shared_mem_storage_0._gpu_shared_mem, i32 %47
  %49 = add i32 %13, %24
  %50 = sext i32 %49 to i64
  %51 = getelementptr inbounds float, ptr %10, i64 %50
  %52 = getelementptr inbounds i32, ptr %9, i64 %50
  %53 = sext i32 %24 to i64
  %54 = getelementptr inbounds float, ptr %11, i64 %53
  %55 = load float, ptr %54, align 4, !invariant.load !1
  %56 = sitofp i64 %15 to float
  %57 = fsub contract float 6.400000e+01, %56
  %58 = fadd contract float %57, %55
  %59 = insertvalue { i64, float } undef, i64 %15, 0
  %60 = insertvalue { i64, float } %59, float %58, 1
  %61 = call i32 @llvm.nvvm.read.ptx.sreg.laneid()
  %62 = sext i32 %61 to i64
  %63 = urem i64 %62, 8
  %64 = trunc i64 %63 to i32
  %65 = bitcast float %58 to i32
  %66 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %65, i32 1, i32 31)
  %67 = bitcast i32 %66 to float
  %68 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %24, i32 1, i32 31)
  %69 = sext i32 %68 to i64
  %70 = insertvalue { i64, float } undef, i64 %69, 0
  %71 = insertvalue { i64, float } %70, float %67, 1
  %72 = fcmp olt float %58, %67
  %73 = xor i1 %72, true
  %74 = fcmp oeq float %58, %67
  %75 = icmp slt i64 %15, %69
  %76 = select i1 %74, i1 %75, i1 %73
  %77 = and i32 %64, 3
  %78 = call i32 @llvm.ctpop.i32(i32 %77)
  %79 = icmp eq i32 %78, 1
  %80 = xor i1 %76, %79
  %81 = xor i1 %80, true
  %82 = select i1 %81, { i64, float } %71, { i64, float } %60
  %83 = extractvalue { i64, float } %82, 0
  %84 = extractvalue { i64, float } %82, 1
  %85 = bitcast float %84 to i32
  %86 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %85, i32 2, i32 31)
  %87 = bitcast i32 %86 to float
  %88 = trunc i64 %83 to i32
  %89 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %88, i32 2, i32 31)
  %90 = sext i32 %89 to i64
  %91 = insertvalue { i64, float } undef, i64 %90, 0
  %92 = insertvalue { i64, float } %91, float %87, 1
  %93 = fcmp olt float %84, %87
  %94 = xor i1 %93, true
  %95 = fcmp oeq float %84, %87
  %96 = icmp slt i64 %83, %90
  %97 = select i1 %95, i1 %96, i1 %94
  %98 = and i32 %64, 6
  %99 = call i32 @llvm.ctpop.i32(i32 %98)
  %100 = icmp eq i32 %99, 1
  %101 = xor i1 %97, %100
  %102 = xor i1 %101, true
  %103 = select i1 %102, { i64, float } %92, { i64, float } %82
  %104 = extractvalue { i64, float } %103, 0
  %105 = extractvalue { i64, float } %103, 1
  %106 = bitcast float %105 to i32
  %107 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %106, i32 1, i32 31)
  %108 = bitcast i32 %107 to float
  %109 = trunc i64 %104 to i32
  %110 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %109, i32 1, i32 31)
  %111 = sext i32 %110 to i64
  %112 = insertvalue { i64, float } undef, i64 %111, 0
  %113 = insertvalue { i64, float } %112, float %108, 1
  %114 = fcmp olt float %105, %108
  %115 = xor i1 %114, true
  %116 = fcmp oeq float %105, %108
  %117 = icmp slt i64 %104, %111
  %118 = select i1 %116, i1 %117, i1 %115
  %119 = and i32 %64, 5
  %120 = call i32 @llvm.ctpop.i32(i32 %119)
  %121 = icmp eq i32 %120, 1
  %122 = xor i1 %118, %121
  %123 = xor i1 %122, true
  %124 = select i1 %123, { i64, float } %113, { i64, float } %103
  %125 = extractvalue { i64, float } %124, 0
  %126 = extractvalue { i64, float } %124, 1
  %127 = bitcast float %126 to i32
  %128 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %127, i32 4, i32 31)
  %129 = bitcast i32 %128 to float
  %130 = trunc i64 %125 to i32
  %131 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %130, i32 4, i32 31)
  %132 = sext i32 %131 to i64
  %133 = insertvalue { i64, float } undef, i64 %132, 0
  %134 = insertvalue { i64, float } %133, float %129, 1
  %135 = fcmp olt float %126, %129
  %136 = xor i1 %135, true
  %137 = fcmp oeq float %126, %129
  %138 = icmp slt i64 %125, %132
  %139 = select i1 %137, i1 %138, i1 %136
  %140 = and i32 %64, 12
  %141 = call i32 @llvm.ctpop.i32(i32 %140)
  %142 = icmp eq i32 %141, 1
  %143 = xor i1 %139, %142
  %144 = xor i1 %143, true
  %145 = select i1 %144, { i64, float } %134, { i64, float } %124
  %146 = extractvalue { i64, float } %145, 0
  %147 = extractvalue { i64, float } %145, 1
  %148 = bitcast float %147 to i32
  %149 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %148, i32 2, i32 31)
  %150 = bitcast i32 %149 to float
  %151 = trunc i64 %146 to i32
  %152 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %151, i32 2, i32 31)
  %153 = sext i32 %152 to i64
  %154 = insertvalue { i64, float } undef, i64 %153, 0
  %155 = insertvalue { i64, float } %154, float %150, 1
  %156 = fcmp olt float %147, %150
  %157 = xor i1 %156, true
  %158 = fcmp oeq float %147, %150
  %159 = icmp slt i64 %146, %153
  %160 = select i1 %158, i1 %159, i1 %157
  %161 = and i32 %64, 10
  %162 = call i32 @llvm.ctpop.i32(i32 %161)
  %163 = icmp eq i32 %162, 1
  %164 = xor i1 %160, %163
  %165 = xor i1 %164, true
  %166 = select i1 %165, { i64, float } %155, { i64, float } %145
  %167 = extractvalue { i64, float } %166, 0
  %168 = extractvalue { i64, float } %166, 1
  %169 = bitcast float %168 to i32
  %170 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %169, i32 1, i32 31)
  %171 = bitcast i32 %170 to float
  %172 = trunc i64 %167 to i32
  %173 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %172, i32 1, i32 31)
  %174 = sext i32 %173 to i64
  %175 = insertvalue { i64, float } undef, i64 %174, 0
  %176 = insertvalue { i64, float } %175, float %171, 1
  %177 = fcmp olt float %168, %171
  %178 = xor i1 %177, true
  %179 = fcmp oeq float %168, %171
  %180 = icmp slt i64 %167, %174
  %181 = select i1 %179, i1 %180, i1 %178
  %182 = and i32 %64, 9
  %183 = call i32 @llvm.ctpop.i32(i32 %182)
  %184 = icmp eq i32 %183, 1
  %185 = xor i1 %181, %184
  %186 = xor i1 %185, true
  %187 = select i1 %186, { i64, float } %176, { i64, float } %166
  %188 = extractvalue { i64, float } %187, 1
  %189 = insertvalue { i64, float } undef, i64 %40, 0
  %190 = insertvalue { i64, float } %189, float %188, 1
  %191 = icmp eq i64 %43, 0
  %192 = icmp eq i64 %43, 1
  %193 = select i1 %191, i1 true, i1 %192
  br i1 %193, label %194, label %195

194:                                              ; preds = %5
  store { i64, float } %190, ptr addrspace(3) %48, align 8
  br label %196

195:                                              ; preds = %5
  br label %196

196:                                              ; preds = %195, %194
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %197 = icmp eq i64 %23, 0
  br i1 %197, label %198, label %318

198:                                              ; preds = %196
  br i1 %16, label %199, label %203

199:                                              ; preds = %198
  %200 = load float, ptr addrspace(3) %31, align 4
  %201 = load float, ptr addrspace(3) %28, align 4
  %202 = fadd contract float %200, %201
  br label %204

203:                                              ; preds = %198
  br label %204

204:                                              ; preds = %203, %199
  %205 = phi float [ -inf, %203 ], [ %202, %199 ]
  %206 = insertvalue { i64, float } undef, i64 %21, 0
  %207 = insertvalue { i64, float } %206, float %205, 1
  %208 = bitcast float %205 to i32
  %209 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %208, i32 1, i32 31)
  %210 = bitcast i32 %209 to float
  %211 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %22, i32 1, i32 31)
  %212 = sext i32 %211 to i64
  %213 = insertvalue { i64, float } undef, i64 %212, 0
  %214 = insertvalue { i64, float } %213, float %210, 1
  %215 = fcmp olt float %205, %210
  %216 = xor i1 %215, true
  %217 = fcmp oeq float %205, %210
  %218 = icmp slt i64 %21, %212
  %219 = select i1 %217, i1 %218, i1 %216
  %220 = xor i1 %219, %79
  %221 = xor i1 %220, true
  %222 = select i1 %221, { i64, float } %214, { i64, float } %207
  %223 = extractvalue { i64, float } %222, 0
  %224 = extractvalue { i64, float } %222, 1
  %225 = bitcast float %224 to i32
  %226 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %225, i32 2, i32 31)
  %227 = bitcast i32 %226 to float
  %228 = trunc i64 %223 to i32
  %229 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %228, i32 2, i32 31)
  %230 = sext i32 %229 to i64
  %231 = insertvalue { i64, float } undef, i64 %230, 0
  %232 = insertvalue { i64, float } %231, float %227, 1
  %233 = fcmp olt float %224, %227
  %234 = xor i1 %233, true
  %235 = fcmp oeq float %224, %227
  %236 = icmp slt i64 %223, %230
  %237 = select i1 %235, i1 %236, i1 %234
  %238 = xor i1 %237, %100
  %239 = xor i1 %238, true
  %240 = select i1 %239, { i64, float } %232, { i64, float } %222
  %241 = extractvalue { i64, float } %240, 0
  %242 = extractvalue { i64, float } %240, 1
  %243 = bitcast float %242 to i32
  %244 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %243, i32 1, i32 31)
  %245 = bitcast i32 %244 to float
  %246 = trunc i64 %241 to i32
  %247 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %246, i32 1, i32 31)
  %248 = sext i32 %247 to i64
  %249 = insertvalue { i64, float } undef, i64 %248, 0
  %250 = insertvalue { i64, float } %249, float %245, 1
  %251 = fcmp olt float %242, %245
  %252 = xor i1 %251, true
  %253 = fcmp oeq float %242, %245
  %254 = icmp slt i64 %241, %248
  %255 = select i1 %253, i1 %254, i1 %252
  %256 = xor i1 %255, %121
  %257 = xor i1 %256, true
  %258 = select i1 %257, { i64, float } %250, { i64, float } %240
  %259 = extractvalue { i64, float } %258, 0
  %260 = extractvalue { i64, float } %258, 1
  %261 = bitcast float %260 to i32
  %262 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %261, i32 4, i32 31)
  %263 = bitcast i32 %262 to float
  %264 = trunc i64 %259 to i32
  %265 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %264, i32 4, i32 31)
  %266 = sext i32 %265 to i64
  %267 = insertvalue { i64, float } undef, i64 %266, 0
  %268 = insertvalue { i64, float } %267, float %263, 1
  %269 = fcmp olt float %260, %263
  %270 = xor i1 %269, true
  %271 = fcmp oeq float %260, %263
  %272 = icmp slt i64 %259, %266
  %273 = select i1 %271, i1 %272, i1 %270
  %274 = xor i1 %273, %142
  %275 = xor i1 %274, true
  %276 = select i1 %275, { i64, float } %268, { i64, float } %258
  %277 = extractvalue { i64, float } %276, 0
  %278 = extractvalue { i64, float } %276, 1
  %279 = bitcast float %278 to i32
  %280 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %279, i32 2, i32 31)
  %281 = bitcast i32 %280 to float
  %282 = trunc i64 %277 to i32
  %283 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %282, i32 2, i32 31)
  %284 = sext i32 %283 to i64
  %285 = insertvalue { i64, float } undef, i64 %284, 0
  %286 = insertvalue { i64, float } %285, float %281, 1
  %287 = fcmp olt float %278, %281
  %288 = xor i1 %287, true
  %289 = fcmp oeq float %278, %281
  %290 = icmp slt i64 %277, %284
  %291 = select i1 %289, i1 %290, i1 %288
  %292 = xor i1 %291, %163
  %293 = xor i1 %292, true
  %294 = select i1 %293, { i64, float } %286, { i64, float } %276
  %295 = extractvalue { i64, float } %294, 0
  %296 = extractvalue { i64, float } %294, 1
  %297 = bitcast float %296 to i32
  %298 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %297, i32 1, i32 31)
  %299 = bitcast i32 %298 to float
  %300 = trunc i64 %295 to i32
  %301 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %300, i32 1, i32 31)
  %302 = sext i32 %301 to i64
  %303 = insertvalue { i64, float } undef, i64 %302, 0
  %304 = insertvalue { i64, float } %303, float %299, 1
  %305 = fcmp olt float %296, %299
  %306 = xor i1 %305, true
  %307 = fcmp oeq float %296, %299
  %308 = icmp slt i64 %295, %302
  %309 = select i1 %307, i1 %308, i1 %306
  %310 = xor i1 %309, %184
  %311 = xor i1 %310, true
  %312 = select i1 %311, { i64, float } %304, { i64, float } %294
  %313 = extractvalue { i64, float } %312, 0
  %314 = trunc i64 %313 to i32
  br i1 %20, label %315, label %316

315:                                              ; preds = %204
  store i32 %314, ptr addrspace(3) %32, align 4
  br label %317

316:                                              ; preds = %204
  br label %317

317:                                              ; preds = %316, %315
  br label %319

318:                                              ; preds = %196
  br label %319

319:                                              ; preds = %318, %317
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %320 = trunc i64 %40 to i32
  %321 = load i32, ptr addrspace(3) @group_limited_router_float32_float32_t64_1852864e.selected_group_storage_1._gpu_shared_mem, align 4
  %322 = icmp eq i32 %321, %320
  %323 = select i1 %322, i32 0, i32 -1
  %324 = load i32, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @group_limited_router_float32_float32_t64_1852864e.selected_group_storage_1._gpu_shared_mem, i32 4), align 4
  %325 = icmp eq i32 %324, %320
  %326 = select i1 %325, i32 8, i32 %323
  %327 = load i32, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @group_limited_router_float32_float32_t64_1852864e.selected_group_storage_1._gpu_shared_mem, i32 8), align 4
  %328 = icmp eq i32 %327, %320
  %329 = select i1 %328, i32 16, i32 %326
  %330 = load i32, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @group_limited_router_float32_float32_t64_1852864e.selected_group_storage_1._gpu_shared_mem, i32 12), align 4
  %331 = icmp eq i32 %330, %320
  %332 = select i1 %331, i32 24, i32 %329
  %333 = add i32 %332, %44
  %334 = sext i32 %333 to i64
  %335 = trunc i64 %334 to i32
  %336 = getelementptr inbounds { i64, float }, ptr addrspace(3) @group_limited_router_float32_float32_t64_1852864e.shared_mem_storage_0._gpu_shared_mem, i32 %335
  %337 = icmp sge i32 %332, 0
  br i1 %337, label %338, label %342

338:                                              ; preds = %319
  br i1 %45, label %339, label %340

339:                                              ; preds = %338
  store { i64, float } %187, ptr addrspace(3) %336, align 8
  br label %341

340:                                              ; preds = %338
  br label %341

341:                                              ; preds = %340, %339
  br label %343

342:                                              ; preds = %319
  br label %343

343:                                              ; preds = %342, %341
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  br i1 %197, label %344, label %698

344:                                              ; preds = %343
  br i1 %17, label %345, label %349

345:                                              ; preds = %344
  %346 = load { i64, float }, ptr addrspace(3) %25, align 8
  %347 = extractvalue { i64, float } %346, 0
  %348 = extractvalue { i64, float } %346, 1
  br label %350

349:                                              ; preds = %344
  br label %350

350:                                              ; preds = %349, %345
  %351 = phi i64 [ 0, %349 ], [ %347, %345 ]
  %352 = phi float [ -inf, %349 ], [ %348, %345 ]
  %353 = insertvalue { i64, float } undef, i64 %351, 0
  %354 = insertvalue { i64, float } %353, float %352, 1
  %355 = urem i64 %62, 32
  %356 = trunc i64 %355 to i32
  %357 = bitcast float %352 to i32
  %358 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %357, i32 1, i32 31)
  %359 = bitcast i32 %358 to float
  %360 = trunc i64 %351 to i32
  %361 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %360, i32 1, i32 31)
  %362 = sext i32 %361 to i64
  %363 = insertvalue { i64, float } undef, i64 %362, 0
  %364 = insertvalue { i64, float } %363, float %359, 1
  %365 = fcmp olt float %352, %359
  %366 = xor i1 %365, true
  %367 = fcmp oeq float %352, %359
  %368 = icmp slt i64 %351, %362
  %369 = select i1 %367, i1 %368, i1 %366
  %370 = and i32 %356, 3
  %371 = call i32 @llvm.ctpop.i32(i32 %370)
  %372 = icmp eq i32 %371, 1
  %373 = xor i1 %369, %372
  %374 = xor i1 %373, true
  %375 = select i1 %374, { i64, float } %364, { i64, float } %354
  %376 = extractvalue { i64, float } %375, 0
  %377 = extractvalue { i64, float } %375, 1
  %378 = bitcast float %377 to i32
  %379 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %378, i32 2, i32 31)
  %380 = bitcast i32 %379 to float
  %381 = trunc i64 %376 to i32
  %382 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %381, i32 2, i32 31)
  %383 = sext i32 %382 to i64
  %384 = insertvalue { i64, float } undef, i64 %383, 0
  %385 = insertvalue { i64, float } %384, float %380, 1
  %386 = fcmp olt float %377, %380
  %387 = xor i1 %386, true
  %388 = fcmp oeq float %377, %380
  %389 = icmp slt i64 %376, %383
  %390 = select i1 %388, i1 %389, i1 %387
  %391 = and i32 %356, 6
  %392 = call i32 @llvm.ctpop.i32(i32 %391)
  %393 = icmp eq i32 %392, 1
  %394 = xor i1 %390, %393
  %395 = xor i1 %394, true
  %396 = select i1 %395, { i64, float } %385, { i64, float } %375
  %397 = extractvalue { i64, float } %396, 0
  %398 = extractvalue { i64, float } %396, 1
  %399 = bitcast float %398 to i32
  %400 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %399, i32 1, i32 31)
  %401 = bitcast i32 %400 to float
  %402 = trunc i64 %397 to i32
  %403 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %402, i32 1, i32 31)
  %404 = sext i32 %403 to i64
  %405 = insertvalue { i64, float } undef, i64 %404, 0
  %406 = insertvalue { i64, float } %405, float %401, 1
  %407 = fcmp olt float %398, %401
  %408 = xor i1 %407, true
  %409 = fcmp oeq float %398, %401
  %410 = icmp slt i64 %397, %404
  %411 = select i1 %409, i1 %410, i1 %408
  %412 = and i32 %356, 5
  %413 = call i32 @llvm.ctpop.i32(i32 %412)
  %414 = icmp eq i32 %413, 1
  %415 = xor i1 %411, %414
  %416 = xor i1 %415, true
  %417 = select i1 %416, { i64, float } %406, { i64, float } %396
  %418 = extractvalue { i64, float } %417, 0
  %419 = extractvalue { i64, float } %417, 1
  %420 = bitcast float %419 to i32
  %421 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %420, i32 4, i32 31)
  %422 = bitcast i32 %421 to float
  %423 = trunc i64 %418 to i32
  %424 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %423, i32 4, i32 31)
  %425 = sext i32 %424 to i64
  %426 = insertvalue { i64, float } undef, i64 %425, 0
  %427 = insertvalue { i64, float } %426, float %422, 1
  %428 = fcmp olt float %419, %422
  %429 = xor i1 %428, true
  %430 = fcmp oeq float %419, %422
  %431 = icmp slt i64 %418, %425
  %432 = select i1 %430, i1 %431, i1 %429
  %433 = and i32 %356, 12
  %434 = call i32 @llvm.ctpop.i32(i32 %433)
  %435 = icmp eq i32 %434, 1
  %436 = xor i1 %432, %435
  %437 = xor i1 %436, true
  %438 = select i1 %437, { i64, float } %427, { i64, float } %417
  %439 = extractvalue { i64, float } %438, 0
  %440 = extractvalue { i64, float } %438, 1
  %441 = bitcast float %440 to i32
  %442 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %441, i32 2, i32 31)
  %443 = bitcast i32 %442 to float
  %444 = trunc i64 %439 to i32
  %445 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %444, i32 2, i32 31)
  %446 = sext i32 %445 to i64
  %447 = insertvalue { i64, float } undef, i64 %446, 0
  %448 = insertvalue { i64, float } %447, float %443, 1
  %449 = fcmp olt float %440, %443
  %450 = xor i1 %449, true
  %451 = fcmp oeq float %440, %443
  %452 = icmp slt i64 %439, %446
  %453 = select i1 %451, i1 %452, i1 %450
  %454 = and i32 %356, 10
  %455 = call i32 @llvm.ctpop.i32(i32 %454)
  %456 = icmp eq i32 %455, 1
  %457 = xor i1 %453, %456
  %458 = xor i1 %457, true
  %459 = select i1 %458, { i64, float } %448, { i64, float } %438
  %460 = extractvalue { i64, float } %459, 0
  %461 = extractvalue { i64, float } %459, 1
  %462 = bitcast float %461 to i32
  %463 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %462, i32 1, i32 31)
  %464 = bitcast i32 %463 to float
  %465 = trunc i64 %460 to i32
  %466 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %465, i32 1, i32 31)
  %467 = sext i32 %466 to i64
  %468 = insertvalue { i64, float } undef, i64 %467, 0
  %469 = insertvalue { i64, float } %468, float %464, 1
  %470 = fcmp olt float %461, %464
  %471 = xor i1 %470, true
  %472 = fcmp oeq float %461, %464
  %473 = icmp slt i64 %460, %467
  %474 = select i1 %472, i1 %473, i1 %471
  %475 = and i32 %356, 9
  %476 = call i32 @llvm.ctpop.i32(i32 %475)
  %477 = icmp eq i32 %476, 1
  %478 = xor i1 %474, %477
  %479 = xor i1 %478, true
  %480 = select i1 %479, { i64, float } %469, { i64, float } %459
  %481 = extractvalue { i64, float } %480, 0
  %482 = extractvalue { i64, float } %480, 1
  %483 = bitcast float %482 to i32
  %484 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %483, i32 8, i32 31)
  %485 = bitcast i32 %484 to float
  %486 = trunc i64 %481 to i32
  %487 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %486, i32 8, i32 31)
  %488 = sext i32 %487 to i64
  %489 = insertvalue { i64, float } undef, i64 %488, 0
  %490 = insertvalue { i64, float } %489, float %485, 1
  %491 = fcmp olt float %482, %485
  %492 = xor i1 %491, true
  %493 = fcmp oeq float %482, %485
  %494 = icmp slt i64 %481, %488
  %495 = select i1 %493, i1 %494, i1 %492
  %496 = and i32 %356, 24
  %497 = call i32 @llvm.ctpop.i32(i32 %496)
  %498 = icmp eq i32 %497, 1
  %499 = xor i1 %495, %498
  %500 = xor i1 %499, true
  %501 = select i1 %500, { i64, float } %490, { i64, float } %480
  %502 = extractvalue { i64, float } %501, 0
  %503 = extractvalue { i64, float } %501, 1
  %504 = bitcast float %503 to i32
  %505 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %504, i32 4, i32 31)
  %506 = bitcast i32 %505 to float
  %507 = trunc i64 %502 to i32
  %508 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %507, i32 4, i32 31)
  %509 = sext i32 %508 to i64
  %510 = insertvalue { i64, float } undef, i64 %509, 0
  %511 = insertvalue { i64, float } %510, float %506, 1
  %512 = fcmp olt float %503, %506
  %513 = xor i1 %512, true
  %514 = fcmp oeq float %503, %506
  %515 = icmp slt i64 %502, %509
  %516 = select i1 %514, i1 %515, i1 %513
  %517 = and i32 %356, 20
  %518 = call i32 @llvm.ctpop.i32(i32 %517)
  %519 = icmp eq i32 %518, 1
  %520 = xor i1 %516, %519
  %521 = xor i1 %520, true
  %522 = select i1 %521, { i64, float } %511, { i64, float } %501
  %523 = extractvalue { i64, float } %522, 0
  %524 = extractvalue { i64, float } %522, 1
  %525 = bitcast float %524 to i32
  %526 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %525, i32 2, i32 31)
  %527 = bitcast i32 %526 to float
  %528 = trunc i64 %523 to i32
  %529 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %528, i32 2, i32 31)
  %530 = sext i32 %529 to i64
  %531 = insertvalue { i64, float } undef, i64 %530, 0
  %532 = insertvalue { i64, float } %531, float %527, 1
  %533 = fcmp olt float %524, %527
  %534 = xor i1 %533, true
  %535 = fcmp oeq float %524, %527
  %536 = icmp slt i64 %523, %530
  %537 = select i1 %535, i1 %536, i1 %534
  %538 = and i32 %356, 18
  %539 = call i32 @llvm.ctpop.i32(i32 %538)
  %540 = icmp eq i32 %539, 1
  %541 = xor i1 %537, %540
  %542 = xor i1 %541, true
  %543 = select i1 %542, { i64, float } %532, { i64, float } %522
  %544 = extractvalue { i64, float } %543, 0
  %545 = extractvalue { i64, float } %543, 1
  %546 = bitcast float %545 to i32
  %547 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %546, i32 1, i32 31)
  %548 = bitcast i32 %547 to float
  %549 = trunc i64 %544 to i32
  %550 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %549, i32 1, i32 31)
  %551 = sext i32 %550 to i64
  %552 = insertvalue { i64, float } undef, i64 %551, 0
  %553 = insertvalue { i64, float } %552, float %548, 1
  %554 = fcmp olt float %545, %548
  %555 = xor i1 %554, true
  %556 = fcmp oeq float %545, %548
  %557 = icmp slt i64 %544, %551
  %558 = select i1 %556, i1 %557, i1 %555
  %559 = and i32 %356, 17
  %560 = call i32 @llvm.ctpop.i32(i32 %559)
  %561 = icmp eq i32 %560, 1
  %562 = xor i1 %558, %561
  %563 = xor i1 %562, true
  %564 = select i1 %563, { i64, float } %553, { i64, float } %543
  %565 = extractvalue { i64, float } %564, 0
  %566 = extractvalue { i64, float } %564, 1
  %567 = bitcast float %566 to i32
  %568 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %567, i32 16, i32 31)
  %569 = bitcast i32 %568 to float
  %570 = trunc i64 %565 to i32
  %571 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %570, i32 16, i32 31)
  %572 = sext i32 %571 to i64
  %573 = insertvalue { i64, float } undef, i64 %572, 0
  %574 = insertvalue { i64, float } %573, float %569, 1
  %575 = fcmp olt float %566, %569
  %576 = xor i1 %575, true
  %577 = fcmp oeq float %566, %569
  %578 = icmp slt i64 %565, %572
  %579 = select i1 %577, i1 %578, i1 %576
  %580 = and i32 %356, 48
  %581 = call i32 @llvm.ctpop.i32(i32 %580)
  %582 = icmp eq i32 %581, 1
  %583 = xor i1 %579, %582
  %584 = xor i1 %583, true
  %585 = select i1 %584, { i64, float } %574, { i64, float } %564
  %586 = extractvalue { i64, float } %585, 0
  %587 = extractvalue { i64, float } %585, 1
  %588 = bitcast float %587 to i32
  %589 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %588, i32 8, i32 31)
  %590 = bitcast i32 %589 to float
  %591 = trunc i64 %586 to i32
  %592 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %591, i32 8, i32 31)
  %593 = sext i32 %592 to i64
  %594 = insertvalue { i64, float } undef, i64 %593, 0
  %595 = insertvalue { i64, float } %594, float %590, 1
  %596 = fcmp olt float %587, %590
  %597 = xor i1 %596, true
  %598 = fcmp oeq float %587, %590
  %599 = icmp slt i64 %586, %593
  %600 = select i1 %598, i1 %599, i1 %597
  %601 = and i32 %356, 40
  %602 = call i32 @llvm.ctpop.i32(i32 %601)
  %603 = icmp eq i32 %602, 1
  %604 = xor i1 %600, %603
  %605 = xor i1 %604, true
  %606 = select i1 %605, { i64, float } %595, { i64, float } %585
  %607 = extractvalue { i64, float } %606, 0
  %608 = extractvalue { i64, float } %606, 1
  %609 = bitcast float %608 to i32
  %610 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %609, i32 4, i32 31)
  %611 = bitcast i32 %610 to float
  %612 = trunc i64 %607 to i32
  %613 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %612, i32 4, i32 31)
  %614 = sext i32 %613 to i64
  %615 = insertvalue { i64, float } undef, i64 %614, 0
  %616 = insertvalue { i64, float } %615, float %611, 1
  %617 = fcmp olt float %608, %611
  %618 = xor i1 %617, true
  %619 = fcmp oeq float %608, %611
  %620 = icmp slt i64 %607, %614
  %621 = select i1 %619, i1 %620, i1 %618
  %622 = and i32 %356, 36
  %623 = call i32 @llvm.ctpop.i32(i32 %622)
  %624 = icmp eq i32 %623, 1
  %625 = xor i1 %621, %624
  %626 = xor i1 %625, true
  %627 = select i1 %626, { i64, float } %616, { i64, float } %606
  %628 = extractvalue { i64, float } %627, 0
  %629 = extractvalue { i64, float } %627, 1
  %630 = bitcast float %629 to i32
  %631 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %630, i32 2, i32 31)
  %632 = bitcast i32 %631 to float
  %633 = trunc i64 %628 to i32
  %634 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %633, i32 2, i32 31)
  %635 = sext i32 %634 to i64
  %636 = insertvalue { i64, float } undef, i64 %635, 0
  %637 = insertvalue { i64, float } %636, float %632, 1
  %638 = fcmp olt float %629, %632
  %639 = xor i1 %638, true
  %640 = fcmp oeq float %629, %632
  %641 = icmp slt i64 %628, %635
  %642 = select i1 %640, i1 %641, i1 %639
  %643 = and i32 %356, 34
  %644 = call i32 @llvm.ctpop.i32(i32 %643)
  %645 = icmp eq i32 %644, 1
  %646 = xor i1 %642, %645
  %647 = xor i1 %646, true
  %648 = select i1 %647, { i64, float } %637, { i64, float } %627
  %649 = extractvalue { i64, float } %648, 0
  %650 = extractvalue { i64, float } %648, 1
  %651 = bitcast float %650 to i32
  %652 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %651, i32 1, i32 31)
  %653 = bitcast i32 %652 to float
  %654 = trunc i64 %649 to i32
  %655 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %654, i32 1, i32 31)
  %656 = sext i32 %655 to i64
  %657 = insertvalue { i64, float } undef, i64 %656, 0
  %658 = insertvalue { i64, float } %657, float %653, 1
  %659 = fcmp olt float %650, %653
  %660 = xor i1 %659, true
  %661 = fcmp oeq float %650, %653
  %662 = icmp slt i64 %649, %656
  %663 = select i1 %661, i1 %662, i1 %660
  %664 = and i32 %356, 33
  %665 = call i32 @llvm.ctpop.i32(i32 %664)
  %666 = icmp eq i32 %665, 1
  %667 = xor i1 %663, %666
  %668 = xor i1 %667, true
  %669 = select i1 %668, { i64, float } %658, { i64, float } %648
  %670 = extractvalue { i64, float } %669, 0
  %671 = trunc i64 %670 to i32
  %672 = sext i32 %671 to i64
  %673 = getelementptr inbounds float, ptr %11, i64 %672
  %674 = extractvalue { i64, float } %669, 1
  br i1 %16, label %675, label %678

675:                                              ; preds = %350
  %676 = load float, ptr %673, align 4, !invariant.load !1
  %677 = fsub contract float %674, %676
  br label %679

678:                                              ; preds = %350
  br label %679

679:                                              ; preds = %678, %675
  %680 = phi float [ 0.000000e+00, %678 ], [ %677, %675 ]
  %681 = bitcast float %680 to i32
  %682 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %681, i32 4, i32 31)
  %683 = bitcast i32 %682 to float
  %684 = fadd contract float %680, %683
  %685 = bitcast float %684 to i32
  %686 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %685, i32 2, i32 31)
  %687 = bitcast i32 %686 to float
  %688 = fadd contract float %684, %687
  %689 = bitcast float %688 to i32
  %690 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %689, i32 1, i32 31)
  %691 = bitcast i32 %690 to float
  %692 = fadd contract float %688, %691
  %693 = fdiv float %680, %692
  %694 = fmul contract float %693, %3
  br i1 %16, label %695, label %696

695:                                              ; preds = %679
  store i32 %671, ptr %52, align 4
  store float %694, ptr %51, align 4
  br label %697

696:                                              ; preds = %679
  br label %697

697:                                              ; preds = %696, %695
  br label %699

698:                                              ; preds = %343
  br label %699

699:                                              ; preds = %698, %697
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 32) i32 @llvm.nvvm.read.ptx.sreg.laneid() #1

; Function Attrs: convergent nocallback nounwind memory(inaccessiblemem: readwrite)
declare i32 @llvm.nvvm.shfl.sync.bfly.i32(i32, i32, i32, i32) #2

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i32 @llvm.ctpop.i32(i32) #3

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #4

attributes #0 = { convergent norecurse "nvvm.maxntid"="64" "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #2 = { convergent nocallback nounwind memory(inaccessiblemem: readwrite) }
attributes #3 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none) }
attributes #4 = { convergent nocallback nounwind }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
