; ModuleID = 'fuzz_moe_router.mojo'
source_filename = "fuzz_moe_router.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @single_group_router_float32_t128_14885df3(ptr noundef nonnull readonly byval({ ptr, { { i64, {} }, { {}, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { i64, {} }, { {}, {} } } }) %1, i32 noundef %2, float noundef %3, ptr noundef nonnull readonly byval({ { { { ptr } } } }) %4, ptr noundef nonnull readonly byval({ ptr, { { i64, {} }, { {}, {} } } }) %5, ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %6) #0 {
  %8 = alloca float, i64 1, align 4
  %9 = alloca float, i64 1, align 4
  %10 = alloca i32, i64 1, align 4
  %11 = alloca i32, i64 1, align 4
  %12 = alloca float, i64 1, align 4
  %13 = alloca float, i64 1, align 4
  %14 = alloca float, i64 1, align 4
  %15 = alloca float, i64 1, align 4
  %16 = alloca i32, i64 1, align 4
  %17 = alloca i32, i64 1, align 4
  %18 = alloca float, i64 1, align 4
  %19 = alloca float, i64 1, align 4
  %20 = alloca float, i64 1, align 4
  %21 = alloca float, i64 1, align 4
  %22 = alloca i32, i64 1, align 4
  %23 = alloca i32, i64 1, align 4
  %24 = alloca float, i64 1, align 4
  %25 = alloca float, i64 1, align 4
  %26 = alloca float, i64 1, align 4
  %27 = alloca float, i64 1, align 4
  %28 = alloca i32, i64 1, align 4
  %29 = alloca i32, i64 1, align 4
  %30 = alloca float, i64 1, align 4
  %31 = alloca float, i64 1, align 4
  %32 = alloca float, i64 1, align 4
  %33 = alloca float, i64 1, align 4
  %34 = alloca i32, i64 1, align 4
  %35 = alloca i32, i64 1, align 4
  %36 = alloca float, i64 1, align 4
  %37 = alloca float, i64 1, align 4
  %38 = load { ptr, { { i64, {} }, { {}, {} } } }, ptr %1, align 8
  %39 = load { ptr, { { i64, {} }, { {}, {} } } }, ptr %0, align 8
  %40 = extractvalue { ptr, { { i64, {} }, { {}, {} } } } %39, 0
  %41 = extractvalue { ptr, { { i64, {} }, { {}, {} } } } %38, 0
  %42 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %43 = zext i32 %42 to i64
  %44 = mul i64 %43, 4
  %45 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %46 = zext i32 %45 to i64
  %47 = udiv i64 %46, 32
  %48 = add i64 %44, %47
  %49 = mul i64 %48, 4
  %50 = mul i64 %48, 128
  %51 = call i32 @llvm.nvvm.read.ptx.sreg.laneid()
  %52 = sext i32 %51 to i64
  %53 = add i64 %49, %52
  %54 = getelementptr inbounds float, ptr %41, i64 %53
  %55 = getelementptr inbounds i32, ptr %40, i64 %53
  %56 = icmp slt i64 %52, 4
  %57 = icmp eq i64 %52, 3
  %58 = icmp eq i64 %52, 2
  %59 = icmp eq i64 %52, 1
  %60 = icmp eq i64 %52, 0
  %61 = mul i64 %52, 4
  %62 = add i64 %61, 3
  %63 = trunc i64 %62 to i32
  %64 = add i64 %61, 2
  %65 = trunc i64 %64 to i32
  %66 = icmp slt i32 %63, %65
  %67 = add i64 %61, 1
  %68 = trunc i64 %67 to i32
  %69 = trunc i64 %61 to i32
  %70 = icmp slt i32 %68, %69
  %71 = sext i32 %69 to i64
  %72 = add i64 %50, %61
  %73 = sext i32 %2 to i64
  %74 = icmp slt i64 %48, %73
  br i1 %74, label %75, label %344

75:                                               ; preds = %7
  %76 = load { ptr, { { i64, {} }, { {}, {} } } }, ptr %5, align 8
  %77 = extractvalue { ptr, { { i64, {} }, { {}, {} } } } %76, 0
  %78 = getelementptr inbounds float, ptr %77, i64 %72
  %79 = load <4 x float>, ptr %78, align 16, !invariant.load !1
  %80 = load { ptr, { { {} }, { {} } } }, ptr %6, align 8
  %81 = extractvalue { ptr, { { {} }, { {} } } } %80, 0
  %82 = getelementptr inbounds float, ptr %81, i64 %71
  %83 = load <4 x float>, ptr %82, align 16, !invariant.load !1
  %84 = fadd contract <4 x float> %79, %83
  %85 = extractelement <4 x float> %79, i64 0
  %86 = extractelement <4 x float> %84, i64 0
  %87 = fcmp oeq float %86, %86
  %88 = select i1 %87, float %86, float -inf
  %89 = extractelement <4 x float> %79, i64 1
  %90 = extractelement <4 x float> %84, i64 1
  %91 = fcmp oeq float %90, %90
  %92 = select i1 %91, float %90, float -inf
  %93 = fcmp oeq float %92, %88
  %94 = select i1 %93, i1 %70, i1 false
  %95 = extractelement <4 x float> %79, i64 2
  %96 = extractelement <4 x float> %84, i64 2
  %97 = fcmp oeq float %96, %96
  %98 = select i1 %97, float %96, float -inf
  %99 = extractelement <4 x float> %79, i64 3
  %100 = extractelement <4 x float> %84, i64 3
  %101 = fcmp oeq float %100, %100
  %102 = select i1 %101, float %100, float -inf
  %103 = fcmp oeq float %102, %98
  %104 = select i1 %103, i1 %66, i1 false
  %105 = fcmp ogt float %92, %88
  %106 = select i1 %105, i1 true, i1 %94
  call void @llvm.lifetime.end.p0(ptr %37)
  call void @llvm.lifetime.end.p0(ptr %36)
  call void @llvm.lifetime.start.p0(ptr %37)
  store float %88, ptr %37, align 4
  call void @llvm.lifetime.start.p0(ptr %36)
  store float %92, ptr %36, align 4
  call void @llvm.lifetime.end.p0(ptr %35)
  call void @llvm.lifetime.end.p0(ptr %34)
  call void @llvm.lifetime.start.p0(ptr %35)
  store i32 %69, ptr %35, align 4
  call void @llvm.lifetime.start.p0(ptr %34)
  store i32 %68, ptr %34, align 4
  call void @llvm.lifetime.end.p0(ptr %33)
  call void @llvm.lifetime.end.p0(ptr %32)
  call void @llvm.lifetime.start.p0(ptr %33)
  store float %85, ptr %33, align 4
  call void @llvm.lifetime.start.p0(ptr %32)
  store float %89, ptr %32, align 4
  %107 = select i1 %106, ptr %36, ptr %37
  %108 = load float, ptr %107, align 4
  %109 = select i1 %106, ptr %37, ptr %36
  %110 = load float, ptr %109, align 4
  call void @llvm.lifetime.end.p0(ptr %36)
  call void @llvm.lifetime.end.p0(ptr %37)
  %111 = select i1 %106, ptr %34, ptr %35
  %112 = load i32, ptr %111, align 4
  %113 = select i1 %106, ptr %35, ptr %34
  %114 = load i32, ptr %113, align 4
  call void @llvm.lifetime.end.p0(ptr %34)
  call void @llvm.lifetime.end.p0(ptr %35)
  %115 = select i1 %106, ptr %32, ptr %33
  %116 = load float, ptr %115, align 4
  %117 = select i1 %106, ptr %33, ptr %32
  %118 = load float, ptr %117, align 4
  call void @llvm.lifetime.end.p0(ptr %32)
  call void @llvm.lifetime.end.p0(ptr %33)
  %119 = fcmp ogt float %102, %98
  %120 = select i1 %119, i1 true, i1 %104
  call void @llvm.lifetime.end.p0(ptr %31)
  call void @llvm.lifetime.end.p0(ptr %30)
  call void @llvm.lifetime.start.p0(ptr %31)
  store float %98, ptr %31, align 4
  call void @llvm.lifetime.start.p0(ptr %30)
  store float %102, ptr %30, align 4
  call void @llvm.lifetime.end.p0(ptr %29)
  call void @llvm.lifetime.end.p0(ptr %28)
  call void @llvm.lifetime.start.p0(ptr %29)
  store i32 %65, ptr %29, align 4
  call void @llvm.lifetime.start.p0(ptr %28)
  store i32 %63, ptr %28, align 4
  call void @llvm.lifetime.end.p0(ptr %27)
  call void @llvm.lifetime.end.p0(ptr %26)
  call void @llvm.lifetime.start.p0(ptr %27)
  store float %95, ptr %27, align 4
  call void @llvm.lifetime.start.p0(ptr %26)
  store float %99, ptr %26, align 4
  %121 = select i1 %120, ptr %30, ptr %31
  %122 = load float, ptr %121, align 4
  %123 = fcmp oeq float %122, %108
  %124 = select i1 %120, ptr %31, ptr %30
  %125 = load float, ptr %124, align 4
  %126 = fcmp oeq float %125, %110
  call void @llvm.lifetime.end.p0(ptr %30)
  call void @llvm.lifetime.end.p0(ptr %31)
  %127 = select i1 %120, ptr %28, ptr %29
  %128 = load i32, ptr %127, align 4
  %129 = icmp slt i32 %128, %112
  %130 = select i1 %123, i1 %129, i1 false
  %131 = select i1 %120, ptr %29, ptr %28
  %132 = load i32, ptr %131, align 4
  %133 = icmp slt i32 %132, %114
  %134 = select i1 %126, i1 %133, i1 false
  call void @llvm.lifetime.end.p0(ptr %28)
  call void @llvm.lifetime.end.p0(ptr %29)
  %135 = select i1 %120, ptr %26, ptr %27
  %136 = load float, ptr %135, align 4
  %137 = select i1 %120, ptr %27, ptr %26
  %138 = load float, ptr %137, align 4
  call void @llvm.lifetime.end.p0(ptr %26)
  call void @llvm.lifetime.end.p0(ptr %27)
  %139 = fcmp ogt float %122, %108
  %140 = select i1 %139, i1 true, i1 %130
  call void @llvm.lifetime.end.p0(ptr %25)
  call void @llvm.lifetime.end.p0(ptr %24)
  call void @llvm.lifetime.start.p0(ptr %25)
  store float %108, ptr %25, align 4
  call void @llvm.lifetime.start.p0(ptr %24)
  store float %122, ptr %24, align 4
  call void @llvm.lifetime.end.p0(ptr %23)
  call void @llvm.lifetime.end.p0(ptr %22)
  call void @llvm.lifetime.start.p0(ptr %23)
  store i32 %112, ptr %23, align 4
  call void @llvm.lifetime.start.p0(ptr %22)
  store i32 %128, ptr %22, align 4
  call void @llvm.lifetime.end.p0(ptr %21)
  call void @llvm.lifetime.end.p0(ptr %20)
  call void @llvm.lifetime.start.p0(ptr %21)
  store float %116, ptr %21, align 4
  call void @llvm.lifetime.start.p0(ptr %20)
  store float %136, ptr %20, align 4
  %141 = select i1 %140, ptr %24, ptr %25
  %142 = load float, ptr %141, align 4
  %143 = select i1 %140, ptr %25, ptr %24
  %144 = load float, ptr %143, align 4
  call void @llvm.lifetime.end.p0(ptr %24)
  call void @llvm.lifetime.end.p0(ptr %25)
  %145 = select i1 %140, ptr %22, ptr %23
  %146 = load i32, ptr %145, align 4
  %147 = select i1 %140, ptr %23, ptr %22
  %148 = load i32, ptr %147, align 4
  call void @llvm.lifetime.end.p0(ptr %22)
  call void @llvm.lifetime.end.p0(ptr %23)
  %149 = select i1 %140, ptr %20, ptr %21
  %150 = load float, ptr %149, align 4
  %151 = select i1 %140, ptr %21, ptr %20
  %152 = load float, ptr %151, align 4
  call void @llvm.lifetime.end.p0(ptr %20)
  call void @llvm.lifetime.end.p0(ptr %21)
  %153 = fcmp ogt float %125, %110
  %154 = select i1 %153, i1 true, i1 %134
  call void @llvm.lifetime.end.p0(ptr %19)
  call void @llvm.lifetime.end.p0(ptr %18)
  call void @llvm.lifetime.start.p0(ptr %19)
  store float %110, ptr %19, align 4
  call void @llvm.lifetime.start.p0(ptr %18)
  store float %125, ptr %18, align 4
  call void @llvm.lifetime.end.p0(ptr %17)
  call void @llvm.lifetime.end.p0(ptr %16)
  call void @llvm.lifetime.start.p0(ptr %17)
  store i32 %114, ptr %17, align 4
  call void @llvm.lifetime.start.p0(ptr %16)
  store i32 %132, ptr %16, align 4
  call void @llvm.lifetime.end.p0(ptr %15)
  call void @llvm.lifetime.end.p0(ptr %14)
  call void @llvm.lifetime.start.p0(ptr %15)
  store float %118, ptr %15, align 4
  call void @llvm.lifetime.start.p0(ptr %14)
  store float %138, ptr %14, align 4
  %155 = select i1 %154, ptr %18, ptr %19
  %156 = load float, ptr %155, align 4
  %157 = fcmp oeq float %144, %156
  %158 = select i1 %154, ptr %19, ptr %18
  %159 = load float, ptr %158, align 4
  call void @llvm.lifetime.end.p0(ptr %18)
  call void @llvm.lifetime.end.p0(ptr %19)
  %160 = select i1 %154, ptr %16, ptr %17
  %161 = load i32, ptr %160, align 4
  %162 = icmp slt i32 %148, %161
  %163 = select i1 %157, i1 %162, i1 false
  %164 = select i1 %154, ptr %17, ptr %16
  %165 = load i32, ptr %164, align 4
  call void @llvm.lifetime.end.p0(ptr %16)
  call void @llvm.lifetime.end.p0(ptr %17)
  %166 = select i1 %154, ptr %14, ptr %15
  %167 = load float, ptr %166, align 4
  %168 = select i1 %154, ptr %15, ptr %14
  %169 = load float, ptr %168, align 4
  call void @llvm.lifetime.end.p0(ptr %14)
  call void @llvm.lifetime.end.p0(ptr %15)
  %170 = fcmp ogt float %144, %156
  %171 = select i1 %170, i1 true, i1 %163
  call void @llvm.lifetime.end.p0(ptr %13)
  call void @llvm.lifetime.end.p0(ptr %12)
  call void @llvm.lifetime.start.p0(ptr %13)
  store float %156, ptr %13, align 4
  call void @llvm.lifetime.start.p0(ptr %12)
  store float %144, ptr %12, align 4
  call void @llvm.lifetime.end.p0(ptr %11)
  call void @llvm.lifetime.end.p0(ptr %10)
  call void @llvm.lifetime.start.p0(ptr %11)
  store i32 %161, ptr %11, align 4
  call void @llvm.lifetime.start.p0(ptr %10)
  store i32 %148, ptr %10, align 4
  call void @llvm.lifetime.end.p0(ptr %9)
  call void @llvm.lifetime.end.p0(ptr %8)
  call void @llvm.lifetime.start.p0(ptr %9)
  store float %167, ptr %9, align 4
  call void @llvm.lifetime.start.p0(ptr %8)
  store float %152, ptr %8, align 4
  %172 = select i1 %171, ptr %12, ptr %13
  %173 = load float, ptr %172, align 4
  %174 = select i1 %171, ptr %13, ptr %12
  %175 = load float, ptr %174, align 4
  call void @llvm.lifetime.end.p0(ptr %12)
  call void @llvm.lifetime.end.p0(ptr %13)
  %176 = select i1 %171, ptr %10, ptr %11
  %177 = load i32, ptr %176, align 4
  %178 = select i1 %171, ptr %11, ptr %10
  %179 = load i32, ptr %178, align 4
  call void @llvm.lifetime.end.p0(ptr %10)
  call void @llvm.lifetime.end.p0(ptr %11)
  %180 = select i1 %171, ptr %8, ptr %9
  %181 = load float, ptr %180, align 4
  %182 = select i1 %171, ptr %9, ptr %8
  %183 = load float, ptr %182, align 4
  call void @llvm.lifetime.end.p0(ptr %8)
  call void @llvm.lifetime.end.p0(ptr %9)
  %184 = bitcast float %142 to i32
  %185 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %184, i32 16, i32 31)
  %186 = bitcast i32 %185 to float
  %187 = call float @llvm.maxnum.f32(float %142, float %186)
  %188 = bitcast float %187 to i32
  %189 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %188, i32 8, i32 31)
  %190 = bitcast i32 %189 to float
  %191 = call float @llvm.maxnum.f32(float %187, float %190)
  %192 = bitcast float %191 to i32
  %193 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %192, i32 4, i32 31)
  %194 = bitcast i32 %193 to float
  %195 = call float @llvm.maxnum.f32(float %191, float %194)
  %196 = bitcast float %195 to i32
  %197 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %196, i32 2, i32 31)
  %198 = bitcast i32 %197 to float
  %199 = call float @llvm.maxnum.f32(float %195, float %198)
  %200 = bitcast float %199 to i32
  %201 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %200, i32 1, i32 31)
  %202 = bitcast i32 %201 to float
  %203 = call float @llvm.maxnum.f32(float %199, float %202)
  %204 = fcmp oeq float %142, %203
  %205 = select i1 %204, i32 %146, i32 128
  %206 = call i32 asm sideeffect "redux.sync.min.u32 $0, $1, $2;", "=r,r,i"(i32 %205, i32 -1)
  %207 = icmp eq i32 %146, %206
  %208 = urem i32 %206, 128
  %209 = udiv i32 %208, 4
  %210 = select i1 %60, i32 %206, i32 0
  %211 = select i1 %207, float %173, float %142
  %212 = select i1 %207, i32 %177, i32 %146
  %213 = select i1 %207, float %181, float %150
  %214 = select i1 %207, float %175, float %173
  %215 = select i1 %207, i32 %179, i32 %177
  %216 = select i1 %207, float %183, float %181
  %217 = select i1 %207, float %159, float %175
  %218 = select i1 %207, i32 %165, i32 %179
  %219 = select i1 %207, float %169, float %183
  %220 = bitcast float %211 to i32
  %221 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %220, i32 16, i32 31)
  %222 = bitcast i32 %221 to float
  %223 = call float @llvm.maxnum.f32(float %211, float %222)
  %224 = bitcast float %223 to i32
  %225 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %224, i32 8, i32 31)
  %226 = bitcast i32 %225 to float
  %227 = call float @llvm.maxnum.f32(float %223, float %226)
  %228 = bitcast float %227 to i32
  %229 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %228, i32 4, i32 31)
  %230 = bitcast i32 %229 to float
  %231 = call float @llvm.maxnum.f32(float %227, float %230)
  %232 = bitcast float %231 to i32
  %233 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %232, i32 2, i32 31)
  %234 = bitcast i32 %233 to float
  %235 = call float @llvm.maxnum.f32(float %231, float %234)
  %236 = bitcast float %235 to i32
  %237 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %236, i32 1, i32 31)
  %238 = bitcast i32 %237 to float
  %239 = call float @llvm.maxnum.f32(float %235, float %238)
  %240 = fcmp oeq float %211, %239
  %241 = select i1 %240, i32 %212, i32 128
  %242 = call i32 asm sideeffect "redux.sync.min.u32 $0, $1, $2;", "=r,r,i"(i32 %241, i32 -1)
  %243 = icmp eq i32 %212, %242
  %244 = urem i32 %242, 128
  %245 = udiv i32 %244, 4
  %246 = select i1 %59, i32 %242, i32 %210
  %247 = select i1 %243, float %214, float %211
  %248 = select i1 %243, i32 %215, i32 %212
  %249 = select i1 %243, float %216, float %213
  %250 = select i1 %243, float %217, float %214
  %251 = select i1 %243, i32 %218, i32 %215
  %252 = select i1 %243, float %219, float %216
  %253 = bitcast float %247 to i32
  %254 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %253, i32 16, i32 31)
  %255 = bitcast i32 %254 to float
  %256 = call float @llvm.maxnum.f32(float %247, float %255)
  %257 = bitcast float %256 to i32
  %258 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %257, i32 8, i32 31)
  %259 = bitcast i32 %258 to float
  %260 = call float @llvm.maxnum.f32(float %256, float %259)
  %261 = bitcast float %260 to i32
  %262 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %261, i32 4, i32 31)
  %263 = bitcast i32 %262 to float
  %264 = call float @llvm.maxnum.f32(float %260, float %263)
  %265 = bitcast float %264 to i32
  %266 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %265, i32 2, i32 31)
  %267 = bitcast i32 %266 to float
  %268 = call float @llvm.maxnum.f32(float %264, float %267)
  %269 = bitcast float %268 to i32
  %270 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %269, i32 1, i32 31)
  %271 = bitcast i32 %270 to float
  %272 = call float @llvm.maxnum.f32(float %268, float %271)
  %273 = fcmp oeq float %247, %272
  %274 = select i1 %273, i32 %248, i32 128
  %275 = call i32 asm sideeffect "redux.sync.min.u32 $0, $1, $2;", "=r,r,i"(i32 %274, i32 -1)
  %276 = icmp eq i32 %248, %275
  %277 = urem i32 %275, 128
  %278 = udiv i32 %277, 4
  %279 = select i1 %58, i32 %275, i32 %246
  %280 = select i1 %276, float %250, float %247
  %281 = select i1 %276, i32 %251, i32 %248
  %282 = select i1 %276, float %252, float %249
  %283 = bitcast float %280 to i32
  %284 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %283, i32 16, i32 31)
  %285 = bitcast i32 %284 to float
  %286 = call float @llvm.maxnum.f32(float %280, float %285)
  %287 = bitcast float %286 to i32
  %288 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %287, i32 8, i32 31)
  %289 = bitcast i32 %288 to float
  %290 = call float @llvm.maxnum.f32(float %286, float %289)
  %291 = bitcast float %290 to i32
  %292 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %291, i32 4, i32 31)
  %293 = bitcast i32 %292 to float
  %294 = call float @llvm.maxnum.f32(float %290, float %293)
  %295 = bitcast float %294 to i32
  %296 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %295, i32 2, i32 31)
  %297 = bitcast i32 %296 to float
  %298 = call float @llvm.maxnum.f32(float %294, float %297)
  %299 = bitcast float %298 to i32
  %300 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %299, i32 1, i32 31)
  %301 = bitcast i32 %300 to float
  %302 = call float @llvm.maxnum.f32(float %298, float %301)
  %303 = fcmp oeq float %280, %302
  %304 = select i1 %303, i32 %281, i32 128
  %305 = call i32 asm sideeffect "redux.sync.min.u32 $0, $1, $2;", "=r,r,i"(i32 %304, i32 -1)
  %306 = urem i32 %305, 128
  %307 = udiv i32 %306, 4
  %308 = select i1 %57, i32 %305, i32 %279
  %309 = bitcast float %150 to i32
  %310 = call i32 @llvm.nvvm.shfl.sync.idx.i32(i32 -1, i32 %309, i32 %209, i32 31)
  %311 = bitcast i32 %310 to float
  %312 = select i1 %60, float %311, float 0.000000e+00
  %313 = bitcast float %213 to i32
  %314 = call i32 @llvm.nvvm.shfl.sync.idx.i32(i32 -1, i32 %313, i32 %245, i32 31)
  %315 = bitcast i32 %314 to float
  %316 = select i1 %59, float %315, float %312
  %317 = bitcast float %249 to i32
  %318 = call i32 @llvm.nvvm.shfl.sync.idx.i32(i32 -1, i32 %317, i32 %278, i32 31)
  %319 = bitcast i32 %318 to float
  %320 = select i1 %58, float %319, float %316
  %321 = bitcast float %282 to i32
  %322 = call i32 @llvm.nvvm.shfl.sync.idx.i32(i32 -1, i32 %321, i32 %307, i32 31)
  %323 = bitcast i32 %322 to float
  %324 = select i1 %57, float %323, float %320
  %325 = bitcast float %324 to i32
  %326 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %325, i32 2, i32 31)
  %327 = bitcast i32 %326 to float
  %328 = fadd contract float %324, %327
  %329 = bitcast float %328 to i32
  %330 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 %329, i32 1, i32 31)
  %331 = bitcast i32 %330 to float
  %332 = fadd contract float %328, %331
  %333 = fcmp oeq float %332, 0.000000e+00
  %334 = xor i1 %333, true
  br i1 %334, label %335, label %337

335:                                              ; preds = %75
  %336 = fdiv float %324, %332
  br label %338

337:                                              ; preds = %75
  br label %338

338:                                              ; preds = %337, %335
  %339 = phi float [ %324, %337 ], [ %336, %335 ]
  %340 = fmul contract float %339, %3
  br i1 %56, label %341, label %342

341:                                              ; preds = %338
  store i32 %308, ptr %55, align 4
  store float %340, ptr %54, align 4
  br label %343

342:                                              ; preds = %338
  br label %343

343:                                              ; preds = %342, %341
  br label %345

344:                                              ; preds = %7
  br label %345

345:                                              ; preds = %344, %343
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 32) i32 @llvm.nvvm.read.ptx.sreg.laneid() #1

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.end.p0(ptr captures(none)) #2

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.start.p0(ptr captures(none)) #2

; Function Attrs: convergent nocallback nounwind memory(inaccessiblemem: readwrite)
declare i32 @llvm.nvvm.shfl.sync.bfly.i32(i32, i32, i32, i32) #3

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare float @llvm.maxnum.f32(float, float) #4

; Function Attrs: convergent nocallback nounwind memory(inaccessiblemem: readwrite)
declare i32 @llvm.nvvm.shfl.sync.idx.i32(i32, i32, i32, i32) #3

attributes #0 = { convergent norecurse "nvvm.maxntid"="128" "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #2 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #3 = { convergent nocallback nounwind memory(inaccessiblemem: readwrite) }
attributes #4 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
