; ModuleID = 'test_cumsum_gpu.mojo'
source_filename = "test_cumsum_gpu.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

@cumsum_row_chain64_int32_True_True_c016a706._global_alloc_0._gpu_shared_mem = internal addrspace(3) global [1 x i32] undef, align 4
@cumsum_row_chain64_int32_True_True_c016a706.warp_storage_1._gpu_shared_mem = internal addrspace(3) global [1 x { [32 x i32] }] undef, align 4

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @cumsum_row_chain64_int32_True_True_c016a706(ptr noundef nonnull readonly byval({ ptr, { { i64, i64 }, { i64, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64, i64 }, { i64, {} } } }) %1, ptr noundef nonnull readonly byval({ ptr, { { i64, i64 }, { i64, {} } } }) %2, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %3, i32 noundef %4) #0 {
  %6 = load { ptr, { { i64 }, { {} } } }, ptr %3, align 8
  %7 = load { ptr, { { i64, i64 }, { i64, {} } } }, ptr %2, align 8
  %8 = load { ptr, { { i64, i64 }, { i64, {} } } }, ptr %1, align 8
  %9 = load { ptr, { { i64, i64 }, { i64, {} } } }, ptr %0, align 8
  %10 = extractvalue { ptr, { { i64, i64 }, { i64, {} } } } %9, 0
  %11 = extractvalue { ptr, { { i64, i64 }, { i64, {} } } } %9, 1, 1, 0
  %12 = extractvalue { ptr, { { i64, i64 }, { i64, {} } } } %8, 0
  %13 = extractvalue { ptr, { { i64, i64 }, { i64, {} } } } %8, 1, 0, 1
  %14 = extractvalue { ptr, { { i64, i64 }, { i64, {} } } } %8, 1, 1, 0
  %15 = extractvalue { ptr, { { i64, i64 }, { i64, {} } } } %7, 0
  %16 = extractvalue { ptr, { { i64, i64 }, { i64, {} } } } %7, 1, 1, 0
  %17 = extractvalue { ptr, { { i64 }, { {} } } } %6, 0
  %18 = sext i32 %4 to i64
  %19 = sub i64 %13, 1
  %20 = sub i64 0, %18
  %21 = icmp eq i64 %20, 0
  %22 = select i1 %21, i64 1, i64 %20
  %23 = sdiv i64 %13, %22
  %24 = mul i64 %23, %22
  %25 = icmp eq i64 %24, %13
  %26 = xor i64 %13, %22
  %27 = ashr i64 %26, 63
  %28 = select i1 %25, i64 0, i64 %27
  %29 = add i64 %23, %28
  %30 = select i1 %21, i64 0, i64 %29
  %31 = sub i64 0, %30
  %32 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %33 = zext i32 %32 to i64
  %34 = icmp eq i64 %31, 0
  %35 = select i1 %34, i64 1, i64 %31
  %36 = sdiv i64 %33, %35
  %37 = mul i64 %36, %31
  %38 = sub i64 %33, %37
  %39 = icmp slt i64 %31, 0
  %40 = icmp slt i64 %33, 0
  %41 = xor i1 %39, %40
  %42 = icmp ne i64 %38, 0
  %43 = and i1 %41, %42
  %44 = select i1 %43, i64 1, i64 0
  %45 = sub i64 %36, %44
  %46 = select i1 %34, i64 0, i64 %45
  %47 = mul i64 %46, %11
  %48 = mul i64 %46, %16
  %49 = mul i64 %46, %14
  %50 = select i1 %43, i64 %31, i64 0
  %51 = add i64 %38, %50
  %52 = select i1 %34, i64 0, i64 %51
  %53 = call i64 @llvm.smax.i64(i64 %52, i64 0)
  %54 = mul i64 %52, 8
  %55 = shl i64 1, %54
  %56 = sub i64 %55, 1
  %57 = icmp sgt i64 %52, 0
  %58 = add i64 %48, %52
  %59 = getelementptr inbounds i32, ptr %15, i64 %58
  %60 = mul i64 %52, %18
  %61 = add i64 %60, %18
  %62 = call i64 @llvm.smin.i64(i64 %61, i64 %13)
  %63 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %64 = zext i32 %63 to i64
  %65 = mul i64 %64, 8
  %66 = add i64 %60, %65
  %67 = sub i64 %19, %66
  %68 = add i64 %47, %67
  %69 = getelementptr inbounds i32, ptr %10, i64 %68
  %70 = add i64 %49, %67
  %71 = getelementptr inbounds i32, ptr %12, i64 %70
  %72 = icmp slt i64 %66, %62
  br i1 %72, label %73, label %76

73:                                               ; preds = %5
  %74 = load i32, ptr %71, align 4, !invariant.load !1
  %75 = insertelement <8 x i32> zeroinitializer, i32 %74, i64 0
  br label %77

76:                                               ; preds = %5
  br label %77

77:                                               ; preds = %76, %73
  %78 = phi <8 x i32> [ zeroinitializer, %76 ], [ %75, %73 ]
  %79 = add i64 %66, 1
  %80 = sub i64 %19, %79
  %81 = add i64 %47, %80
  %82 = getelementptr inbounds i32, ptr %10, i64 %81
  %83 = add i64 %49, %80
  %84 = getelementptr inbounds i32, ptr %12, i64 %83
  %85 = icmp slt i64 %79, %62
  br i1 %85, label %86, label %89

86:                                               ; preds = %77
  %87 = load i32, ptr %84, align 4, !invariant.load !1
  %88 = insertelement <8 x i32> %78, i32 %87, i64 1
  br label %90

89:                                               ; preds = %77
  br label %90

90:                                               ; preds = %89, %86
  %91 = phi <8 x i32> [ %78, %89 ], [ %88, %86 ]
  %92 = add i64 %66, 2
  %93 = sub i64 %19, %92
  %94 = add i64 %47, %93
  %95 = getelementptr inbounds i32, ptr %10, i64 %94
  %96 = add i64 %49, %93
  %97 = getelementptr inbounds i32, ptr %12, i64 %96
  %98 = icmp slt i64 %92, %62
  br i1 %98, label %99, label %102

99:                                               ; preds = %90
  %100 = load i32, ptr %97, align 4, !invariant.load !1
  %101 = insertelement <8 x i32> %91, i32 %100, i64 2
  br label %103

102:                                              ; preds = %90
  br label %103

103:                                              ; preds = %102, %99
  %104 = phi <8 x i32> [ %91, %102 ], [ %101, %99 ]
  %105 = add i64 %66, 3
  %106 = sub i64 %19, %105
  %107 = add i64 %47, %106
  %108 = getelementptr inbounds i32, ptr %10, i64 %107
  %109 = add i64 %49, %106
  %110 = getelementptr inbounds i32, ptr %12, i64 %109
  %111 = icmp slt i64 %105, %62
  br i1 %111, label %112, label %115

112:                                              ; preds = %103
  %113 = load i32, ptr %110, align 4, !invariant.load !1
  %114 = insertelement <8 x i32> %104, i32 %113, i64 3
  br label %116

115:                                              ; preds = %103
  br label %116

116:                                              ; preds = %115, %112
  %117 = phi <8 x i32> [ %104, %115 ], [ %114, %112 ]
  %118 = add i64 %66, 4
  %119 = sub i64 %19, %118
  %120 = add i64 %47, %119
  %121 = getelementptr inbounds i32, ptr %10, i64 %120
  %122 = add i64 %49, %119
  %123 = getelementptr inbounds i32, ptr %12, i64 %122
  %124 = icmp slt i64 %118, %62
  br i1 %124, label %125, label %128

125:                                              ; preds = %116
  %126 = load i32, ptr %123, align 4, !invariant.load !1
  %127 = insertelement <8 x i32> %117, i32 %126, i64 4
  br label %129

128:                                              ; preds = %116
  br label %129

129:                                              ; preds = %128, %125
  %130 = phi <8 x i32> [ %117, %128 ], [ %127, %125 ]
  %131 = add i64 %66, 5
  %132 = sub i64 %19, %131
  %133 = add i64 %47, %132
  %134 = getelementptr inbounds i32, ptr %10, i64 %133
  %135 = add i64 %49, %132
  %136 = getelementptr inbounds i32, ptr %12, i64 %135
  %137 = icmp slt i64 %131, %62
  br i1 %137, label %138, label %141

138:                                              ; preds = %129
  %139 = load i32, ptr %136, align 4, !invariant.load !1
  %140 = insertelement <8 x i32> %130, i32 %139, i64 5
  br label %142

141:                                              ; preds = %129
  br label %142

142:                                              ; preds = %141, %138
  %143 = phi <8 x i32> [ %130, %141 ], [ %140, %138 ]
  %144 = add i64 %66, 6
  %145 = sub i64 %19, %144
  %146 = add i64 %47, %145
  %147 = getelementptr inbounds i32, ptr %10, i64 %146
  %148 = add i64 %49, %145
  %149 = getelementptr inbounds i32, ptr %12, i64 %148
  %150 = icmp slt i64 %144, %62
  br i1 %150, label %151, label %154

151:                                              ; preds = %142
  %152 = load i32, ptr %149, align 4, !invariant.load !1
  %153 = insertelement <8 x i32> %143, i32 %152, i64 6
  br label %155

154:                                              ; preds = %142
  br label %155

155:                                              ; preds = %154, %151
  %156 = phi <8 x i32> [ %143, %154 ], [ %153, %151 ]
  %157 = add i64 %66, 7
  %158 = sub i64 %19, %157
  %159 = add i64 %47, %158
  %160 = getelementptr inbounds i32, ptr %10, i64 %159
  %161 = add i64 %49, %158
  %162 = getelementptr inbounds i32, ptr %12, i64 %161
  %163 = icmp slt i64 %157, %62
  br i1 %163, label %164, label %167

164:                                              ; preds = %155
  %165 = load i32, ptr %162, align 4, !invariant.load !1
  %166 = insertelement <8 x i32> %156, i32 %165, i64 7
  br label %168

167:                                              ; preds = %155
  br label %168

168:                                              ; preds = %167, %164
  %169 = phi <8 x i32> [ %156, %167 ], [ %166, %164 ]
  %170 = extractelement <8 x i32> %169, i64 0
  %171 = insertelement <8 x i32> zeroinitializer, i32 %170, i64 1
  %172 = extractelement <8 x i32> %169, i64 1
  %173 = add i32 %170, %172
  %174 = insertelement <8 x i32> %171, i32 %173, i64 2
  %175 = extractelement <8 x i32> %169, i64 2
  %176 = add i32 %173, %175
  %177 = insertelement <8 x i32> %174, i32 %176, i64 3
  %178 = extractelement <8 x i32> %169, i64 3
  %179 = add i32 %176, %178
  %180 = insertelement <8 x i32> %177, i32 %179, i64 4
  %181 = extractelement <8 x i32> %169, i64 4
  %182 = add i32 %179, %181
  %183 = insertelement <8 x i32> %180, i32 %182, i64 5
  %184 = extractelement <8 x i32> %169, i64 5
  %185 = add i32 %182, %184
  %186 = insertelement <8 x i32> %183, i32 %185, i64 6
  %187 = extractelement <8 x i32> %169, i64 6
  %188 = add i32 %185, %187
  %189 = insertelement <8 x i32> %186, i32 %188, i64 7
  %190 = extractelement <8 x i32> %189, i64 7
  %191 = extractelement <8 x i32> %189, i64 6
  %192 = extractelement <8 x i32> %189, i64 5
  %193 = extractelement <8 x i32> %189, i64 4
  %194 = extractelement <8 x i32> %189, i64 3
  %195 = extractelement <8 x i32> %189, i64 2
  %196 = extractelement <8 x i32> %189, i64 1
  %197 = extractelement <8 x i32> %189, i64 0
  %198 = extractelement <8 x i32> %169, i64 7
  %199 = add i32 %188, %198
  %200 = udiv i64 %64, 32
  %201 = sub i64 %200, 1
  %202 = trunc i64 %201 to i32
  %203 = getelementptr inbounds i32, ptr addrspace(3) @cumsum_row_chain64_int32_True_True_c016a706.warp_storage_1._gpu_shared_mem, i32 %202
  %204 = trunc i64 %200 to i32
  %205 = getelementptr inbounds i32, ptr addrspace(3) @cumsum_row_chain64_int32_True_True_c016a706.warp_storage_1._gpu_shared_mem, i32 %204
  %206 = call i32 @llvm.nvvm.read.ptx.sreg.laneid()
  %207 = sext i32 %206 to i64
  %208 = icmp slt i64 %207, 32
  %209 = trunc i64 %207 to i32
  %210 = getelementptr inbounds i32, ptr addrspace(3) @cumsum_row_chain64_int32_True_True_c016a706.warp_storage_1._gpu_shared_mem, i32 %209
  %211 = call i32 @llvm.nvvm.shfl.sync.up.i32(i32 -1, i32 %199, i32 1, i32 0)
  %212 = icmp sge i64 %207, 1
  %213 = add i32 %199, %211
  %214 = select i1 %212, i32 %213, i32 %199
  %215 = call i32 @llvm.nvvm.shfl.sync.up.i32(i32 -1, i32 %214, i32 2, i32 0)
  %216 = icmp sge i64 %207, 2
  %217 = add i32 %214, %215
  %218 = select i1 %216, i32 %217, i32 %214
  %219 = call i32 @llvm.nvvm.shfl.sync.up.i32(i32 -1, i32 %218, i32 4, i32 0)
  %220 = icmp sge i64 %207, 4
  %221 = add i32 %218, %219
  %222 = select i1 %220, i32 %221, i32 %218
  %223 = call i32 @llvm.nvvm.shfl.sync.up.i32(i32 -1, i32 %222, i32 8, i32 0)
  %224 = icmp sge i64 %207, 8
  %225 = add i32 %222, %223
  %226 = select i1 %224, i32 %225, i32 %222
  %227 = call i32 @llvm.nvvm.shfl.sync.up.i32(i32 -1, i32 %226, i32 16, i32 0)
  %228 = icmp sge i64 %207, 16
  %229 = add i32 %226, %227
  %230 = select i1 %228, i32 %229, i32 %226
  %231 = call i32 @llvm.nvvm.shfl.sync.up.i32(i32 -1, i32 %230, i32 1, i32 0)
  %232 = icmp eq i64 %207, 0
  %233 = select i1 %232, i32 0, i32 %231
  %234 = add i32 %233, %199
  %235 = icmp eq i64 %207, 31
  br i1 %235, label %236, label %237

236:                                              ; preds = %168
  store i32 %234, ptr addrspace(3) %205, align 4
  br label %238

237:                                              ; preds = %168
  br label %238

238:                                              ; preds = %237, %236
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %239 = icmp eq i64 %200, 0
  br i1 %239, label %240, label %260

240:                                              ; preds = %238
  %241 = load i32, ptr addrspace(3) %210, align 4
  %242 = call i32 @llvm.nvvm.shfl.sync.up.i32(i32 -1, i32 %241, i32 1, i32 0)
  %243 = add i32 %241, %242
  %244 = select i1 %212, i32 %243, i32 %241
  %245 = call i32 @llvm.nvvm.shfl.sync.up.i32(i32 -1, i32 %244, i32 2, i32 0)
  %246 = add i32 %244, %245
  %247 = select i1 %216, i32 %246, i32 %244
  %248 = call i32 @llvm.nvvm.shfl.sync.up.i32(i32 -1, i32 %247, i32 4, i32 0)
  %249 = add i32 %247, %248
  %250 = select i1 %220, i32 %249, i32 %247
  %251 = call i32 @llvm.nvvm.shfl.sync.up.i32(i32 -1, i32 %250, i32 8, i32 0)
  %252 = add i32 %250, %251
  %253 = select i1 %224, i32 %252, i32 %250
  %254 = call i32 @llvm.nvvm.shfl.sync.up.i32(i32 -1, i32 %253, i32 16, i32 0)
  %255 = add i32 %253, %254
  %256 = select i1 %228, i32 %255, i32 %253
  br i1 %208, label %257, label %258

257:                                              ; preds = %240
  store i32 %256, ptr addrspace(3) %210, align 4
  br label %259

258:                                              ; preds = %240
  br label %259

259:                                              ; preds = %258, %257
  br label %261

260:                                              ; preds = %238
  br label %261

261:                                              ; preds = %260, %259
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %262 = icmp sgt i64 %200, 0
  br i1 %262, label %263, label %266

263:                                              ; preds = %261
  %264 = load i32, ptr addrspace(3) %203, align 4
  %265 = add i32 %233, %264
  br label %267

266:                                              ; preds = %261
  br label %267

267:                                              ; preds = %266, %263
  %268 = phi i32 [ %233, %266 ], [ %265, %263 ]
  %269 = add i32 %268, %199
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %270 = getelementptr inbounds i64, ptr %17, i64 %46
  %271 = icmp eq i64 %64, 1023
  br i1 %271, label %272, label %274

272:                                              ; preds = %267
  store i32 %269, ptr %59, align 4
  %273 = atomicrmw add ptr %270, i64 %55 release, align 8
  br label %275

274:                                              ; preds = %267
  br label %275

275:                                              ; preds = %274, %272
  %276 = icmp eq i64 %64, 0
  br i1 %276, label %277, label %305

277:                                              ; preds = %275
  br i1 %57, label %278, label %302

278:                                              ; preds = %277
  %279 = udiv i64 %56, 255
  %280 = load atomic i64, ptr %270 acquire, align 8
  br label %281

281:                                              ; preds = %286, %278
  %282 = phi i64 [ %280, %278 ], [ %287, %286 ]
  %283 = and i64 %282, %279
  %284 = icmp eq i64 %283, %279
  %285 = xor i1 %284, true
  br i1 %285, label %286, label %288

286:                                              ; preds = %281
  %287 = load atomic i64, ptr %270 acquire, align 8
  br label %281

288:                                              ; preds = %281
  br label %289

289:                                              ; preds = %293, %288
  %290 = phi i64 [ 0, %288 ], [ %296, %293 ]
  %291 = phi i32 [ 0, %288 ], [ %300, %293 ]
  %292 = icmp slt i64 %290, %53
  br i1 %292, label %293, label %301

293:                                              ; preds = %289
  %294 = icmp eq i64 %290, %53
  %295 = add i64 %290, 1
  %296 = select i1 %294, i64 %290, i64 %295
  %297 = add i64 %48, %290
  %298 = getelementptr inbounds i32, ptr %15, i64 %297
  %299 = load i32, ptr %298, align 4
  %300 = add i32 %291, %299
  br label %289

301:                                              ; preds = %289
  br label %303

302:                                              ; preds = %277
  br label %303

303:                                              ; preds = %302, %301
  %304 = phi i32 [ 0, %302 ], [ %291, %301 ]
  store i32 %304, ptr addrspace(3) @cumsum_row_chain64_int32_True_True_c016a706._global_alloc_0._gpu_shared_mem, align 4
  br label %306

305:                                              ; preds = %275
  br label %306

306:                                              ; preds = %305, %303
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %307 = load i32, ptr addrspace(3) @cumsum_row_chain64_int32_True_True_c016a706._global_alloc_0._gpu_shared_mem, align 4
  %308 = add i32 %307, %268
  %309 = add i32 %308, %190
  %310 = add i32 %308, %191
  %311 = add i32 %308, %192
  %312 = add i32 %308, %193
  %313 = add i32 %308, %194
  %314 = add i32 %308, %195
  %315 = add i32 %308, %196
  %316 = add i32 %308, %197
  br i1 %72, label %317, label %318

317:                                              ; preds = %306
  store i32 %316, ptr %69, align 4
  br label %319

318:                                              ; preds = %306
  br label %319

319:                                              ; preds = %318, %317
  br i1 %85, label %320, label %321

320:                                              ; preds = %319
  store i32 %315, ptr %82, align 4
  br label %322

321:                                              ; preds = %319
  br label %322

322:                                              ; preds = %321, %320
  br i1 %98, label %323, label %324

323:                                              ; preds = %322
  store i32 %314, ptr %95, align 4
  br label %325

324:                                              ; preds = %322
  br label %325

325:                                              ; preds = %324, %323
  br i1 %111, label %326, label %327

326:                                              ; preds = %325
  store i32 %313, ptr %108, align 4
  br label %328

327:                                              ; preds = %325
  br label %328

328:                                              ; preds = %327, %326
  br i1 %124, label %329, label %330

329:                                              ; preds = %328
  store i32 %312, ptr %121, align 4
  br label %331

330:                                              ; preds = %328
  br label %331

331:                                              ; preds = %330, %329
  br i1 %137, label %332, label %333

332:                                              ; preds = %331
  store i32 %311, ptr %134, align 4
  br label %334

333:                                              ; preds = %331
  br label %334

334:                                              ; preds = %333, %332
  br i1 %150, label %335, label %336

335:                                              ; preds = %334
  store i32 %310, ptr %147, align 4
  br label %337

336:                                              ; preds = %334
  br label %337

337:                                              ; preds = %336, %335
  br i1 %163, label %338, label %339

338:                                              ; preds = %337
  store i32 %309, ptr %160, align 4
  br label %340

339:                                              ; preds = %337
  br label %340

340:                                              ; preds = %339, %338
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.smax.i64(i64, i64) #2

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.smin.i64(i64, i64) #2

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 32) i32 @llvm.nvvm.read.ptx.sreg.laneid() #1

; Function Attrs: convergent nocallback nounwind memory(inaccessiblemem: readwrite)
declare i32 @llvm.nvvm.shfl.sync.up.i32(i32, i32, i32, i32) #3

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #4

attributes #0 = { convergent norecurse "nvvm.maxntid"="1024" "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #2 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none) }
attributes #3 = { convergent nocallback nounwind memory(inaccessiblemem: readwrite) }
attributes #4 = { convergent nocallback nounwind }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
