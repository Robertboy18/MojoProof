; ModuleID = 'test_routed_rows_finalize.mojo'
source_filename = "test_routed_rows_finalize.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

@extern_ptr_syml_2 = external dso_local addrspace(3) global [0 x i8], align 128

; Function Attrs: noinline
define internal void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc() #0 {
  call void @llvm.nvvm.griddepcontrol.wait()
  ret void
}

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @nn_routed_rows_finalize__route6A6A6A6A_6aa33bc2a7670379(ptr noundef nonnull readonly byval({ ptr, ptr, ptr, ptr, ptr, ptr, i64, i64, float }) %0) #1 {
  %2 = getelementptr { ptr, ptr, ptr, ptr, ptr, ptr, i64, i64, float }, ptr %0, i32 0, i32 5
  %3 = getelementptr { ptr, ptr, ptr, ptr, ptr, ptr, i64, i64, float }, ptr %0, i32 0, i32 8
  %4 = getelementptr { ptr, ptr, ptr, ptr, ptr, ptr, i64, i64, float }, ptr %0, i32 0, i32 4
  %5 = getelementptr { ptr, ptr, ptr, ptr, ptr, ptr, i64, i64, float }, ptr %0, i32 0, i32 3
  %6 = getelementptr { ptr, ptr, ptr, ptr, ptr, ptr, i64, i64, float }, ptr %0, i32 0, i32 7
  %7 = getelementptr { ptr, ptr, ptr, ptr, ptr, ptr, i64, i64, float }, ptr %0, i32 0, i32 2
  %8 = call i32 @llvm.nvvm.read.ptx.sreg.laneid()
  %9 = sext i32 %8 to i64
  %10 = getelementptr { ptr, ptr, ptr, ptr, ptr, ptr, i64, i64, float }, ptr %0, i32 0, i32 0
  %11 = getelementptr { ptr, ptr, ptr, ptr, ptr, ptr, i64, i64, float }, ptr %0, i32 0, i32 1
  %12 = icmp eq i64 %9, 0
  %13 = xor i1 %12, true
  %14 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %15 = zext i32 %14 to i64
  %16 = add i64 %15, 256
  %17 = mul i64 %16, 8
  %18 = add i64 %17, 4096
  %19 = mul i64 %15, 8
  %20 = add i64 %19, 4096
  %21 = icmp eq i64 %15, 0
  br i1 %21, label %22, label %23

22:                                               ; preds = %1
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 128), i32 1, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 152), i32 256, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 136), i32 1, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 160), i32 256, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 144), i32 1, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 168), i32 256, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.fence.mbarrier_init.release.cluster()
  br label %24

23:                                               ; preds = %1
  br label %24

24:                                               ; preds = %23, %22
  call void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc()
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %25 = getelementptr { ptr, ptr, ptr, ptr, ptr, ptr, i64, i64, float }, ptr %0, i32 0, i32 6
  %26 = load i64, ptr %25, align 8
  %27 = call i32 @llvm.nvvm.read.ptx.sreg.nctaid.x()
  %28 = sext i32 %27 to i64
  %29 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %30 = zext i32 %29 to i64
  %31 = sub i64 %26, %30
  %32 = sub i64 0, %28
  %33 = icmp eq i64 %32, 0
  %34 = select i1 %33, i64 1, i64 %32
  %35 = sdiv i64 %31, %34
  %36 = mul i64 %35, %34
  %37 = icmp eq i64 %36, %31
  %38 = xor i64 %31, %34
  %39 = ashr i64 %38, 63
  %40 = select i1 %37, i64 0, i64 %39
  %41 = add i64 %35, %40
  %42 = select i1 %33, i64 0, i64 %41
  %43 = sub i64 0, %42
  %44 = call i64 @llvm.smax.i64(i64 %43, i64 0)
  %45 = udiv i64 %15, 32
  %46 = icmp eq i64 %45, 8
  br i1 %46, label %47, label %108

47:                                               ; preds = %24
  br i1 %13, label %48, label %49

48:                                               ; preds = %47
  br label %107

49:                                               ; preds = %47
  br label %50

50:                                               ; preds = %53, %49
  %51 = phi i64 [ 0, %49 ], [ %56, %53 ]
  %52 = icmp slt i64 %51, %44
  br i1 %52, label %53, label %106

53:                                               ; preds = %50
  %54 = icmp eq i64 %51, %44
  %55 = add i64 %51, 1
  %56 = select i1 %54, i64 %51, i64 %55
  %57 = sdiv i64 %51, 3
  %58 = mul i64 %57, 3
  %59 = sub i64 %51, %58
  %60 = icmp slt i64 %51, 0
  %61 = icmp ne i64 %59, 0
  %62 = and i1 %60, %61
  %63 = select i1 %62, i64 3, i64 0
  %64 = add i64 %59, %63
  %65 = trunc i64 %64 to i32
  %66 = getelementptr inbounds i64, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 128), i32 %65
  %67 = add i64 %64, 3
  %68 = trunc i64 %67 to i32
  %69 = getelementptr inbounds i64, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 128), i32 %68
  %70 = icmp eq i64 %58, %51
  %71 = xor i64 %51, 3
  %72 = ashr i64 %71, 63
  %73 = select i1 %70, i64 0, i64 %72
  %74 = add i64 %57, %73
  %75 = and i64 %74, 1
  %76 = trunc i64 %75 to i32
  %77 = xor i32 %76, 1
  %78 = ptrtoint ptr addrspace(3) %69 to i64
  %79 = trunc i64 %78 to i32
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 %79, i32 %77)
  call void @llvm.nvvm.fence.proxy.async.shared_cta()
  %80 = call i64 @llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta(ptr addrspace(3) %66, i32 16384)
  %81 = mul i64 %51, %28
  %82 = add i64 %30, %81
  %83 = mul i64 %64, 2
  %84 = mul i64 %83, 8192
  %85 = trunc i64 %84 to i32
  %86 = getelementptr inbounds i8, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 256), i32 %85
  %87 = mul i64 %82, 2
  %88 = load ptr, ptr %5, align 8
  %89 = getelementptr inbounds i32, ptr %88, i64 %87
  %90 = load i32, ptr %89, align 4
  %91 = zext i32 %90 to i64
  %92 = mul i64 %91, 4096
  %93 = load ptr, ptr %10, align 8
  %94 = getelementptr inbounds bfloat, ptr %93, i64 %92
  %95 = addrspacecast ptr %94 to ptr addrspace(1)
  call void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3) %86, ptr addrspace(3) %66, ptr addrspace(1) %95, i32 8192, i32 0, i32 0, i64 0, i1 false, i1 false, /* flag_valid_pattern=disabled */ i32 0)
  %96 = add i64 %87, 1
  %97 = load ptr, ptr %5, align 8
  %98 = getelementptr inbounds i32, ptr %97, i64 %96
  %99 = load i32, ptr %98, align 4
  %100 = zext i32 %99 to i64
  %101 = getelementptr inbounds i8, ptr addrspace(3) %86, i32 8192
  %102 = mul i64 %100, 4096
  %103 = load ptr, ptr %10, align 8
  %104 = getelementptr inbounds bfloat, ptr %103, i64 %102
  %105 = addrspacecast ptr %104 to ptr addrspace(1)
  call void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3) %101, ptr addrspace(3) %66, ptr addrspace(1) %105, i32 8192, i32 0, i32 0, i64 0, i1 false, i1 false, /* flag_valid_pattern=disabled */ i32 0)
  br label %50

106:                                              ; preds = %50
  br label %107

107:                                              ; preds = %106, %48
  br label %360

108:                                              ; preds = %24
  %109 = load ptr, ptr %11, align 8
  %110 = getelementptr inbounds bfloat, ptr %109, i64 %19
  %111 = load <8 x bfloat>, ptr %110, align 16, !invariant.load !1
  %112 = fadd contract <8 x bfloat> %111, splat (bfloat 1.000000e+00)
  %113 = getelementptr inbounds bfloat, ptr %109, i64 %17
  %114 = load <8 x bfloat>, ptr %113, align 16, !invariant.load !1
  %115 = fadd contract <8 x bfloat> %114, splat (bfloat 1.000000e+00)
  br label %116

116:                                              ; preds = %251, %108
  %117 = phi i64 [ 0, %108 ], [ %122, %251 ]
  %118 = icmp slt i64 %117, %44
  br i1 %118, label %119, label %202

119:                                              ; preds = %116
  %120 = icmp eq i64 %117, %44
  %121 = add i64 %117, 1
  %122 = select i1 %120, i64 %117, i64 %121
  %123 = sdiv i64 %117, 3
  %124 = mul i64 %123, 3
  %125 = sub i64 %117, %124
  %126 = icmp slt i64 %117, 0
  %127 = icmp ne i64 %125, 0
  %128 = and i1 %126, %127
  %129 = select i1 %128, i64 3, i64 0
  %130 = add i64 %125, %129
  %131 = trunc i64 %130 to i32
  %132 = getelementptr inbounds i64, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 128), i32 %131
  %133 = icmp eq i64 %124, %117
  %134 = xor i64 %117, 3
  %135 = ashr i64 %134, 63
  %136 = select i1 %133, i64 0, i64 %135
  %137 = add i64 %123, %136
  %138 = and i64 %137, 1
  %139 = trunc i64 %138 to i32
  %140 = ptrtoint ptr addrspace(3) %132 to i64
  %141 = trunc i64 %140 to i32
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 %141, i32 %139)
  %142 = mul i64 %117, %28
  %143 = add i64 %30, %142
  %144 = mul i64 %130, 2
  %145 = mul i64 %144, 8192
  %146 = trunc i64 %145 to i32
  %147 = getelementptr inbounds i8, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 256), i32 %146
  %148 = and i64 %117, 1
  %149 = mul i64 %148, 2
  %150 = add i64 %149, 1
  %151 = mul i64 %150, 8
  %152 = add i64 %151, %45
  %153 = trunc i64 %152 to i32
  %154 = getelementptr inbounds float, ptr addrspace(3) @extern_ptr_syml_2, i32 %153
  %155 = mul i64 %149, 8
  %156 = add i64 %155, %45
  %157 = trunc i64 %156 to i32
  %158 = getelementptr inbounds float, ptr addrspace(3) @extern_ptr_syml_2, i32 %157
  %159 = trunc i64 %19 to i32
  %160 = getelementptr inbounds bfloat, ptr addrspace(3) %147, i32 %159
  %161 = load <8 x bfloat>, ptr addrspace(3) %160, align 16
  %162 = fmul contract <8 x bfloat> %161, %112
  %163 = trunc i64 %17 to i32
  %164 = getelementptr inbounds bfloat, ptr addrspace(3) %147, i32 %163
  %165 = load <8 x bfloat>, ptr addrspace(3) %164, align 16
  %166 = fmul contract <8 x bfloat> %165, %115
  %167 = fpext <8 x bfloat> %162 to <8 x float>
  %168 = fmul contract <8 x float> %167, %167
  %169 = fadd contract <8 x float> %168, zeroinitializer
  %170 = fpext <8 x bfloat> %166 to <8 x float>
  %171 = fmul contract <8 x float> %170, %170
  %172 = fadd contract <8 x float> %169, %171
  %173 = call <4 x float> @llvm.vector.extract.v4f32.v8f32(<8 x float> %172, i64 0)
  %174 = call <4 x float> @llvm.vector.extract.v4f32.v8f32(<8 x float> %172, i64 4)
  %175 = fadd contract <4 x float> %173, %174
  %176 = call <2 x float> @llvm.vector.extract.v2f32.v4f32(<4 x float> %175, i64 0)
  %177 = call <2 x float> @llvm.vector.extract.v2f32.v4f32(<4 x float> %175, i64 2)
  %178 = fadd contract <2 x float> %176, %177
  %179 = extractelement <2 x float> %178, i64 0
  %180 = extractelement <2 x float> %178, i64 1
  %181 = fadd contract float %179, %180
  %182 = bitcast float %181 to i32
  %183 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %182, i32 16, i32 31)
  %184 = bitcast i32 %183 to float
  %185 = fadd contract float %181, %184
  %186 = bitcast float %185 to i32
  %187 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %186, i32 8, i32 31)
  %188 = bitcast i32 %187 to float
  %189 = fadd contract float %185, %188
  %190 = bitcast float %189 to i32
  %191 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %190, i32 4, i32 31)
  %192 = bitcast i32 %191 to float
  %193 = fadd contract float %189, %192
  %194 = bitcast float %193 to i32
  %195 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %194, i32 2, i32 31)
  %196 = bitcast i32 %195 to float
  %197 = fadd contract float %193, %196
  %198 = bitcast float %197 to i32
  %199 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %198, i32 1, i32 31)
  %200 = bitcast i32 %199 to float
  %201 = fadd contract float %197, %200
  br i1 %12, label %203, label %204

202:                                              ; preds = %116
  br label %360

203:                                              ; preds = %119
  store float %201, ptr addrspace(3) %158, align 4
  br label %205

204:                                              ; preds = %119
  br label %205

205:                                              ; preds = %204, %203
  %206 = trunc i64 %20 to i32
  %207 = getelementptr inbounds bfloat, ptr addrspace(3) %147, i32 %206
  %208 = load <8 x bfloat>, ptr addrspace(3) %207, align 16
  %209 = fmul contract <8 x bfloat> %208, %112
  %210 = trunc i64 %18 to i32
  %211 = getelementptr inbounds bfloat, ptr addrspace(3) %147, i32 %210
  %212 = load <8 x bfloat>, ptr addrspace(3) %211, align 16
  %213 = fmul contract <8 x bfloat> %212, %115
  %214 = fpext <8 x bfloat> %209 to <8 x float>
  %215 = fmul contract <8 x float> %214, %214
  %216 = fadd contract <8 x float> %215, zeroinitializer
  %217 = fpext <8 x bfloat> %213 to <8 x float>
  %218 = fmul contract <8 x float> %217, %217
  %219 = fadd contract <8 x float> %216, %218
  %220 = call <4 x float> @llvm.vector.extract.v4f32.v8f32(<8 x float> %219, i64 0)
  %221 = call <4 x float> @llvm.vector.extract.v4f32.v8f32(<8 x float> %219, i64 4)
  %222 = fadd contract <4 x float> %220, %221
  %223 = call <2 x float> @llvm.vector.extract.v2f32.v4f32(<4 x float> %222, i64 0)
  %224 = call <2 x float> @llvm.vector.extract.v2f32.v4f32(<4 x float> %222, i64 2)
  %225 = fadd contract <2 x float> %223, %224
  %226 = extractelement <2 x float> %225, i64 0
  %227 = extractelement <2 x float> %225, i64 1
  %228 = fadd contract float %226, %227
  %229 = bitcast float %228 to i32
  %230 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %229, i32 16, i32 31)
  %231 = bitcast i32 %230 to float
  %232 = fadd contract float %228, %231
  %233 = bitcast float %232 to i32
  %234 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %233, i32 8, i32 31)
  %235 = bitcast i32 %234 to float
  %236 = fadd contract float %232, %235
  %237 = bitcast float %236 to i32
  %238 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %237, i32 4, i32 31)
  %239 = bitcast i32 %238 to float
  %240 = fadd contract float %236, %239
  %241 = bitcast float %240 to i32
  %242 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %241, i32 2, i32 31)
  %243 = bitcast i32 %242 to float
  %244 = fadd contract float %240, %243
  %245 = bitcast float %244 to i32
  %246 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %245, i32 1, i32 31)
  %247 = bitcast i32 %246 to float
  %248 = fadd contract float %244, %247
  br i1 %12, label %249, label %250

249:                                              ; preds = %205
  store float %248, ptr addrspace(3) %154, align 4
  br label %251

250:                                              ; preds = %205
  br label %251

251:                                              ; preds = %250, %249
  call void @llvm.nvvm.barrier.cta.sync.aligned.count(i32 1, i32 256)
  %252 = load i64, ptr %6, align 8
  %253 = load ptr, ptr %7, align 8
  %254 = getelementptr inbounds i32, ptr %253, i64 %252
  %255 = load i32, ptr %254, align 4
  %256 = trunc i64 %155 to i32
  %257 = getelementptr inbounds float, ptr addrspace(3) @extern_ptr_syml_2, i32 %256
  %258 = load <8 x float>, ptr addrspace(3) %257, align 32
  %259 = call <4 x float> @llvm.vector.extract.v4f32.v8f32(<8 x float> %258, i64 0)
  %260 = call <4 x float> @llvm.vector.extract.v4f32.v8f32(<8 x float> %258, i64 4)
  %261 = fadd contract <4 x float> %259, %260
  %262 = call <2 x float> @llvm.vector.extract.v2f32.v4f32(<4 x float> %261, i64 0)
  %263 = call <2 x float> @llvm.vector.extract.v2f32.v4f32(<4 x float> %261, i64 2)
  %264 = fadd contract <2 x float> %262, %263
  %265 = extractelement <2 x float> %264, i64 0
  %266 = extractelement <2 x float> %264, i64 1
  %267 = fadd contract float %265, %266
  %268 = mul i64 %143, 2
  %269 = load ptr, ptr %5, align 8
  %270 = getelementptr inbounds i32, ptr %269, i64 %268
  %271 = load i32, ptr %270, align 4
  %272 = icmp ult i32 %271, %255
  %273 = load ptr, ptr %4, align 8
  %274 = getelementptr inbounds float, ptr %273, i64 %268
  %275 = load float, ptr %274, align 4
  %276 = load <8 x bfloat>, ptr addrspace(3) %160, align 16
  %277 = fmul contract <8 x bfloat> %276, %112
  %278 = load float, ptr %3, align 4
  %279 = fdiv float %267, 4.096000e+03
  %280 = fadd contract float %279, %278
  %281 = call float @llvm.nvvm.rsqrt.approx.ftz.f(float %280)
  %282 = fpext <8 x bfloat> %277 to <8 x float>
  %283 = insertelement <8 x float> undef, float %281, i32 0
  %284 = shufflevector <8 x float> %283, <8 x float> undef, <8 x i32> zeroinitializer
  %285 = fmul contract <8 x float> %282, %284
  %286 = fptrunc <8 x float> %285 to <8 x bfloat>
  %287 = fpext <8 x bfloat> %286 to <8 x float>
  %288 = select i1 %272, i1 %272, i1 true
  %289 = insertelement <8 x i1> undef, i1 %288, i32 0
  %290 = shufflevector <8 x i1> %289, <8 x i1> undef, <8 x i32> zeroinitializer
  %291 = insertelement <8 x float> undef, float %275, i32 0
  %292 = shufflevector <8 x float> %291, <8 x float> undef, <8 x i32> zeroinitializer
  %293 = fmul contract <8 x float> %287, %292
  %294 = select <8 x i1> %290, <8 x float> %293, <8 x float> zeroinitializer
  %295 = fadd contract <8 x float> %294, zeroinitializer
  %296 = load <8 x bfloat>, ptr addrspace(3) %164, align 16
  %297 = fmul contract <8 x bfloat> %296, %115
  %298 = fpext <8 x bfloat> %297 to <8 x float>
  %299 = fmul contract <8 x float> %298, %284
  %300 = fptrunc <8 x float> %299 to <8 x bfloat>
  %301 = fpext <8 x bfloat> %300 to <8 x float>
  %302 = fmul contract <8 x float> %301, %292
  %303 = select <8 x i1> %290, <8 x float> %302, <8 x float> zeroinitializer
  %304 = fadd contract <8 x float> %303, zeroinitializer
  %305 = trunc i64 %151 to i32
  %306 = getelementptr inbounds float, ptr addrspace(3) @extern_ptr_syml_2, i32 %305
  %307 = load <8 x float>, ptr addrspace(3) %306, align 32
  %308 = call <4 x float> @llvm.vector.extract.v4f32.v8f32(<8 x float> %307, i64 0)
  %309 = call <4 x float> @llvm.vector.extract.v4f32.v8f32(<8 x float> %307, i64 4)
  %310 = fadd contract <4 x float> %308, %309
  %311 = call <2 x float> @llvm.vector.extract.v2f32.v4f32(<4 x float> %310, i64 0)
  %312 = call <2 x float> @llvm.vector.extract.v2f32.v4f32(<4 x float> %310, i64 2)
  %313 = fadd contract <2 x float> %311, %312
  %314 = extractelement <2 x float> %313, i64 0
  %315 = extractelement <2 x float> %313, i64 1
  %316 = fadd contract float %314, %315
  %317 = add i64 %268, 1
  %318 = getelementptr inbounds i32, ptr %269, i64 %317
  %319 = load i32, ptr %318, align 4
  %320 = icmp ult i32 %319, %255
  %321 = getelementptr inbounds float, ptr %273, i64 %317
  %322 = load float, ptr %321, align 4
  %323 = load <8 x bfloat>, ptr addrspace(3) %207, align 16
  %324 = fmul contract <8 x bfloat> %323, %112
  %325 = fdiv float %316, 4.096000e+03
  %326 = fadd contract float %325, %278
  %327 = call float @llvm.nvvm.rsqrt.approx.ftz.f(float %326)
  %328 = fpext <8 x bfloat> %324 to <8 x float>
  %329 = insertelement <8 x float> undef, float %327, i32 0
  %330 = shufflevector <8 x float> %329, <8 x float> undef, <8 x i32> zeroinitializer
  %331 = fmul contract <8 x float> %328, %330
  %332 = fptrunc <8 x float> %331 to <8 x bfloat>
  %333 = fpext <8 x bfloat> %332 to <8 x float>
  %334 = select i1 %320, i1 %320, i1 true
  %335 = insertelement <8 x i1> undef, i1 %334, i32 0
  %336 = shufflevector <8 x i1> %335, <8 x i1> undef, <8 x i32> zeroinitializer
  %337 = insertelement <8 x float> undef, float %322, i32 0
  %338 = shufflevector <8 x float> %337, <8 x float> undef, <8 x i32> zeroinitializer
  %339 = fmul contract <8 x float> %333, %338
  %340 = select <8 x i1> %336, <8 x float> %339, <8 x float> zeroinitializer
  %341 = fadd contract <8 x float> %295, %340
  %342 = load <8 x bfloat>, ptr addrspace(3) %211, align 16
  %343 = fmul contract <8 x bfloat> %342, %115
  %344 = fpext <8 x bfloat> %343 to <8 x float>
  %345 = fmul contract <8 x float> %344, %330
  %346 = fptrunc <8 x float> %345 to <8 x bfloat>
  %347 = fpext <8 x bfloat> %346 to <8 x float>
  %348 = fmul contract <8 x float> %347, %338
  %349 = select <8 x i1> %336, <8 x float> %348, <8 x float> zeroinitializer
  %350 = fadd contract <8 x float> %304, %349
  %351 = mul i64 %143, 4096
  %352 = load ptr, ptr %2, align 8
  %353 = getelementptr inbounds float, ptr %352, i64 %351
  %354 = getelementptr inbounds float, ptr %353, i64 %19
  store <8 x float> %341, ptr %354, align 32
  %355 = getelementptr inbounds float, ptr %353, i64 %17
  store <8 x float> %350, ptr %355, align 32
  %356 = add i64 %130, 3
  %357 = trunc i64 %356 to i32
  %358 = getelementptr inbounds i64, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_2, i32 128), i32 %357
  %359 = call i64 @llvm.nvvm.mbarrier.arrive.shared(ptr addrspace(3) %358)
  br label %116

360:                                              ; preds = %202, %107
  ret void
}

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.wait() #2

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 32) i32 @llvm.nvvm.read.ptx.sreg.laneid() #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #3

; Function Attrs: convergent nocallback nofree nosync nounwind willreturn
declare void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3), i32, i32 immarg range(i32 0, 2)) #4

; Function Attrs: nocallback nounwind
declare void @llvm.nvvm.fence.mbarrier_init.release.cluster() #5

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #6

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, -2147483648) i32 @llvm.nvvm.read.ptx.sreg.nctaid.x() #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #3

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.smax.i64(i64, i64) #7

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare <4 x float> @llvm.vector.extract.v4f32.v8f32(<8 x float>, i64 immarg) #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare <2 x float> @llvm.vector.extract.v2f32.v4f32(<4 x float>, i64 immarg) #3

; Function Attrs: convergent nocallback nounwind memory(inaccessiblemem: readwrite)
declare i32 @llvm.nvvm.shfl.sync.bfly.i32(i32, i32, i32, i32) #8

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.count(i32, i32) #6

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind willreturn memory(none)
declare float @llvm.nvvm.rsqrt.approx.ftz.f(float) #9

; Function Attrs: convergent nocallback nounwind
declare i64 @llvm.nvvm.mbarrier.arrive.shared(ptr addrspace(3)) #6

; Function Attrs: nocallback nounwind
declare void @llvm.nvvm.fence.proxy.async.shared_cta() #5

; Function Attrs: convergent nocallback nounwind
declare i64 @llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta(ptr addrspace(3), i32) #6

; Function Attrs: convergent nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3) writeonly, ptr addrspace(3), ptr addrspace(1) readonly, i32, i32, i32, i64, i1 immarg, i1 immarg, i32 immarg range(i32 0, 6)) #10

attributes #0 = { noinline "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #1 = { convergent norecurse "nvvm.maxntid"="288" "nvvm.minctasm"="1" "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #2 = { nounwind }
attributes #3 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #4 = { convergent nocallback nofree nosync nounwind willreturn }
attributes #5 = { nocallback nounwind }
attributes #6 = { convergent nocallback nounwind }
attributes #7 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none) }
attributes #8 = { convergent nocallback nounwind memory(inaccessiblemem: readwrite) }
attributes #9 = { nocallback nocreateundeforpoison nofree nosync nounwind willreturn memory(none) }
attributes #10 = { convergent nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
