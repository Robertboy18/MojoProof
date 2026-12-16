; ModuleID = 'test_conv2d_sm100.mojo'
source_filename = "test_conv2d_sm100.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

@extern_ptr_syml_96 = external dso_local addrspace(3) global [0 x i8], align 1024

; Function Attrs: noinline
define internal void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc() #0 {
  call void @llvm.nvvm.griddepcontrol.wait()
  ret void
}

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @sm100_conv2d_k1x5_fprop_bfloat16_5b822579(ptr noundef nonnull readonly byval({ { [128 x i8] }, i32, i32, i32, i32, i32, i32, i32, [36 x i8] }) align 64 "nvvm.grid_constant" %0, ptr noundef nonnull readonly byval({ { [128 x i8] } }) align 64 "nvvm.grid_constant" %1, ptr noundef nonnull readonly byval({ { [128 x i8] } }) align 64 "nvvm.grid_constant" %2, i32 noundef %3, i32 noundef %4, i32 noundef %5, ptr noundef %6, ptr noundef %7, float noundef %8, { i64, i64, {} } noundef %9) #1 {
  %11 = alloca { float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float }, i64 1, align 4
  %12 = alloca { float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float }, i64 1, align 4
  %13 = sext i32 %3 to i64
  %14 = sext i32 %4 to i64
  %15 = sext i32 %5 to i64
  %16 = getelementptr { { [128 x i8] } }, ptr %1, i32 0, i32 0
  %17 = getelementptr { { [128 x i8] }, i32, i32, i32, i32, i32, i32, i32, [36 x i8] }, ptr %0, i32 0, i32 0
  %18 = getelementptr { { [128 x i8] } }, ptr %2, i32 0, i32 0
  %19 = icmp slt i64 %13, 0
  %20 = icmp eq i64 %13, 0
  %21 = select i1 %20, i64 1, i64 %13
  %22 = icmp slt i64 %14, 0
  %23 = icmp eq i64 %14, 0
  %24 = select i1 %23, i64 1, i64 %14
  %25 = lshr i32 ptrtoint (ptr addrspace(3) @extern_ptr_syml_96 to i32), 4
  %26 = and i32 %25, 16383
  %27 = zext i32 %26 to i64
  %28 = shl i64 %27, 0
  %29 = or i64 %28, 0
  %30 = or i64 %29, 65536
  %31 = or i64 %30, 274877906944
  %32 = or i64 %31, 70368744177664
  %33 = or i64 %32, 4611686018427387904
  %34 = lshr i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 98304) to i32), 4
  %35 = and i32 %34, 16383
  %36 = zext i32 %35 to i64
  %37 = shl i64 %36, 0
  %38 = or i64 %37, 0
  %39 = or i64 %38, 33554432
  %40 = or i64 %39, 274877906944
  %41 = or i64 %40, 70368744177664
  %42 = or i64 %41, 4611686018427387904
  %43 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %44 = zext i32 %43 to i64
  %45 = icmp slt i64 %44, 0
  %46 = sdiv i64 %44, 32
  %47 = mul i64 %46, 32
  %48 = icmp eq i64 %47, %44
  %49 = xor i64 %44, 32
  %50 = ashr i64 %49, 63
  %51 = select i1 %48, i64 0, i64 %50
  %52 = add i64 %46, %51
  %53 = icmp eq i64 %52, 4
  %54 = mul i64 %52, 16
  %55 = icmp eq i64 %44, 0
  br i1 %55, label %56, label %57

56:                                               ; preds = %10
  call void @llvm.nvvm.prefetch.tensormap.p0(ptr %17)
  call void @llvm.nvvm.prefetch.tensormap.p0(ptr %16)
  call void @llvm.nvvm.prefetch.tensormap.p0(ptr %18)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204800), i32 1, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204808), i32 1, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204816), i32 1, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204824), i32 1, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204832), i32 1, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204840), i32 1, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204848), i32 1, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204856), i32 128, /* layout=v0 */ i32 0)
  br label %58

57:                                               ; preds = %10
  br label %58

58:                                               ; preds = %57, %56
  call void @llvm.nvvm.fence.mbarrier_init.release.cluster()
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %59 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %60 = zext i32 %59 to i64
  %61 = mul i64 %60, 64
  %62 = icmp slt i64 %61, 0
  %63 = xor i1 %22, %62
  %64 = add i64 %61, %54
  %65 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.y()
  %66 = zext i32 %65 to i64
  %67 = mul i64 %66, 64
  %68 = trunc i64 %67 to i32
  %69 = icmp slt i64 %52, 4
  br i1 %69, label %70, label %412

70:                                               ; preds = %58
  call void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc()
  call void @llvm.nvvm.barrier.cta.sync.aligned.count(i32 1, i32 160)
  %71 = load i32, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204864), align 4
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204848) to i32), i32 0)
  call void asm sideeffect "tcgen05.fence::after_thread_sync;", ""()
  %72 = sub i64 %44, %47
  %73 = icmp ne i64 %72, 0
  %74 = and i1 %45, %73
  %75 = select i1 %74, i64 32, i64 0
  %76 = add i64 %72, %75
  %77 = add i64 %64, %76
  %78 = icmp slt i64 %76, 16
  %79 = icmp slt i64 %77, %15
  %80 = select i1 %78, i1 %79, i1 false
  %81 = mul i64 %77, 1024
  %82 = add i64 %81, %67
  %83 = getelementptr inbounds bfloat, ptr %6, i64 %82
  %84 = add i64 %82, 56
  %85 = getelementptr inbounds bfloat, ptr %6, i64 %84
  %86 = add i64 %82, 48
  %87 = getelementptr inbounds bfloat, ptr %6, i64 %86
  %88 = add i64 %82, 40
  %89 = getelementptr inbounds bfloat, ptr %6, i64 %88
  %90 = add i64 %82, 32
  %91 = getelementptr inbounds bfloat, ptr %6, i64 %90
  %92 = add i64 %82, 8
  %93 = getelementptr inbounds bfloat, ptr %6, i64 %92
  %94 = add i64 %82, 16
  %95 = getelementptr inbounds bfloat, ptr %6, i64 %94
  %96 = add i64 %82, 24
  %97 = getelementptr inbounds bfloat, ptr %6, i64 %96
  %98 = call { float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float } asm sideeffect "tcgen05.ld.sync.aligned.32x32b.x32.b32 {$0,$1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21,$22,$23,$24,$25,$26,$27,$28,$29,$30,$31}, [$32];", "=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,r"(i32 %71)
  call void @llvm.lifetime.end.p0(ptr %12)
  call void @llvm.lifetime.start.p0(ptr %12)
  store { float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float } %98, ptr %12, align 4
  %99 = getelementptr { float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float }, ptr %12, i32 0, i32 0
  %100 = load float, ptr %99, align 4
  %101 = insertelement <8 x float> zeroinitializer, float %100, i64 0
  %102 = getelementptr inbounds float, ptr %12, i32 1
  %103 = load float, ptr %102, align 4
  %104 = insertelement <8 x float> %101, float %103, i64 1
  %105 = getelementptr inbounds float, ptr %12, i32 2
  %106 = load float, ptr %105, align 4
  %107 = insertelement <8 x float> %104, float %106, i64 2
  %108 = getelementptr inbounds float, ptr %12, i32 3
  %109 = load float, ptr %108, align 4
  %110 = insertelement <8 x float> %107, float %109, i64 3
  %111 = getelementptr inbounds float, ptr %12, i32 4
  %112 = load float, ptr %111, align 4
  %113 = insertelement <8 x float> %110, float %112, i64 4
  %114 = getelementptr inbounds float, ptr %12, i32 5
  %115 = load float, ptr %114, align 4
  %116 = insertelement <8 x float> %113, float %115, i64 5
  %117 = getelementptr inbounds float, ptr %12, i32 6
  %118 = load float, ptr %117, align 4
  %119 = insertelement <8 x float> %116, float %118, i64 6
  %120 = getelementptr inbounds float, ptr %12, i32 7
  %121 = load float, ptr %120, align 4
  %122 = insertelement <8 x float> %119, float %121, i64 7
  %123 = fptrunc <8 x float> %122 to <8 x bfloat>
  %124 = fpext <8 x bfloat> %123 to <8 x float>
  %125 = fadd contract <8 x float> %124, splat (float 1.000000e+00)
  %126 = fptrunc <8 x float> %125 to <8 x bfloat>
  %127 = getelementptr inbounds float, ptr %12, i32 8
  %128 = load float, ptr %127, align 4
  %129 = insertelement <8 x float> zeroinitializer, float %128, i64 0
  %130 = getelementptr inbounds float, ptr %12, i32 9
  %131 = load float, ptr %130, align 4
  %132 = insertelement <8 x float> %129, float %131, i64 1
  %133 = getelementptr inbounds float, ptr %12, i32 10
  %134 = load float, ptr %133, align 4
  %135 = insertelement <8 x float> %132, float %134, i64 2
  %136 = getelementptr inbounds float, ptr %12, i32 11
  %137 = load float, ptr %136, align 4
  %138 = insertelement <8 x float> %135, float %137, i64 3
  %139 = getelementptr inbounds float, ptr %12, i32 12
  %140 = load float, ptr %139, align 4
  %141 = insertelement <8 x float> %138, float %140, i64 4
  %142 = getelementptr inbounds float, ptr %12, i32 13
  %143 = load float, ptr %142, align 4
  %144 = insertelement <8 x float> %141, float %143, i64 5
  %145 = getelementptr inbounds float, ptr %12, i32 14
  %146 = load float, ptr %145, align 4
  %147 = insertelement <8 x float> %144, float %146, i64 6
  %148 = getelementptr inbounds float, ptr %12, i32 15
  %149 = load float, ptr %148, align 4
  %150 = insertelement <8 x float> %147, float %149, i64 7
  %151 = fptrunc <8 x float> %150 to <8 x bfloat>
  %152 = fpext <8 x bfloat> %151 to <8 x float>
  %153 = fadd contract <8 x float> %152, splat (float 1.000000e+00)
  %154 = fptrunc <8 x float> %153 to <8 x bfloat>
  %155 = getelementptr inbounds float, ptr %12, i32 16
  %156 = load float, ptr %155, align 4
  %157 = insertelement <8 x float> zeroinitializer, float %156, i64 0
  %158 = getelementptr inbounds float, ptr %12, i32 17
  %159 = load float, ptr %158, align 4
  %160 = insertelement <8 x float> %157, float %159, i64 1
  %161 = getelementptr inbounds float, ptr %12, i32 18
  %162 = load float, ptr %161, align 4
  %163 = insertelement <8 x float> %160, float %162, i64 2
  %164 = getelementptr inbounds float, ptr %12, i32 19
  %165 = load float, ptr %164, align 4
  %166 = insertelement <8 x float> %163, float %165, i64 3
  %167 = getelementptr inbounds float, ptr %12, i32 20
  %168 = load float, ptr %167, align 4
  %169 = insertelement <8 x float> %166, float %168, i64 4
  %170 = getelementptr inbounds float, ptr %12, i32 21
  %171 = load float, ptr %170, align 4
  %172 = insertelement <8 x float> %169, float %171, i64 5
  %173 = getelementptr inbounds float, ptr %12, i32 22
  %174 = load float, ptr %173, align 4
  %175 = insertelement <8 x float> %172, float %174, i64 6
  %176 = getelementptr inbounds float, ptr %12, i32 23
  %177 = load float, ptr %176, align 4
  %178 = insertelement <8 x float> %175, float %177, i64 7
  %179 = fptrunc <8 x float> %178 to <8 x bfloat>
  %180 = fpext <8 x bfloat> %179 to <8 x float>
  %181 = fadd contract <8 x float> %180, splat (float 1.000000e+00)
  %182 = fptrunc <8 x float> %181 to <8 x bfloat>
  %183 = getelementptr inbounds float, ptr %12, i32 24
  %184 = load float, ptr %183, align 4
  %185 = insertelement <8 x float> zeroinitializer, float %184, i64 0
  %186 = getelementptr inbounds float, ptr %12, i32 25
  %187 = load float, ptr %186, align 4
  %188 = insertelement <8 x float> %185, float %187, i64 1
  %189 = getelementptr inbounds float, ptr %12, i32 26
  %190 = load float, ptr %189, align 4
  %191 = insertelement <8 x float> %188, float %190, i64 2
  %192 = getelementptr inbounds float, ptr %12, i32 27
  %193 = load float, ptr %192, align 4
  %194 = insertelement <8 x float> %191, float %193, i64 3
  %195 = getelementptr inbounds float, ptr %12, i32 28
  %196 = load float, ptr %195, align 4
  %197 = insertelement <8 x float> %194, float %196, i64 4
  %198 = getelementptr inbounds float, ptr %12, i32 29
  %199 = load float, ptr %198, align 4
  %200 = insertelement <8 x float> %197, float %199, i64 5
  %201 = getelementptr inbounds float, ptr %12, i32 30
  %202 = load float, ptr %201, align 4
  %203 = insertelement <8 x float> %200, float %202, i64 6
  %204 = getelementptr inbounds float, ptr %12, i32 31
  %205 = load float, ptr %204, align 4
  %206 = insertelement <8 x float> %203, float %205, i64 7
  %207 = fptrunc <8 x float> %206 to <8 x bfloat>
  %208 = fpext <8 x bfloat> %207 to <8 x float>
  %209 = fadd contract <8 x float> %208, splat (float 1.000000e+00)
  %210 = fptrunc <8 x float> %209 to <8 x bfloat>
  call void @llvm.lifetime.end.p0(ptr %12)
  %211 = add i32 %71, 32
  %212 = call { float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float } asm sideeffect "tcgen05.ld.sync.aligned.32x32b.x32.b32 {$0,$1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21,$22,$23,$24,$25,$26,$27,$28,$29,$30,$31}, [$32];", "=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,=f,r"(i32 %211)
  call void @llvm.lifetime.end.p0(ptr %11)
  call void @llvm.lifetime.start.p0(ptr %11)
  store { float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float } %212, ptr %11, align 4
  %213 = getelementptr { float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float, float }, ptr %11, i32 0, i32 0
  %214 = load float, ptr %213, align 4
  %215 = insertelement <8 x float> zeroinitializer, float %214, i64 0
  %216 = getelementptr inbounds float, ptr %11, i32 1
  %217 = load float, ptr %216, align 4
  %218 = insertelement <8 x float> %215, float %217, i64 1
  %219 = getelementptr inbounds float, ptr %11, i32 2
  %220 = load float, ptr %219, align 4
  %221 = insertelement <8 x float> %218, float %220, i64 2
  %222 = getelementptr inbounds float, ptr %11, i32 3
  %223 = load float, ptr %222, align 4
  %224 = insertelement <8 x float> %221, float %223, i64 3
  %225 = getelementptr inbounds float, ptr %11, i32 4
  %226 = load float, ptr %225, align 4
  %227 = insertelement <8 x float> %224, float %226, i64 4
  %228 = getelementptr inbounds float, ptr %11, i32 5
  %229 = load float, ptr %228, align 4
  %230 = insertelement <8 x float> %227, float %229, i64 5
  %231 = getelementptr inbounds float, ptr %11, i32 6
  %232 = load float, ptr %231, align 4
  %233 = insertelement <8 x float> %230, float %232, i64 6
  %234 = getelementptr inbounds float, ptr %11, i32 7
  %235 = load float, ptr %234, align 4
  %236 = insertelement <8 x float> %233, float %235, i64 7
  %237 = fptrunc <8 x float> %236 to <8 x bfloat>
  %238 = fpext <8 x bfloat> %237 to <8 x float>
  %239 = fadd contract <8 x float> %238, splat (float 1.000000e+00)
  %240 = fptrunc <8 x float> %239 to <8 x bfloat>
  %241 = getelementptr inbounds float, ptr %11, i32 8
  %242 = load float, ptr %241, align 4
  %243 = insertelement <8 x float> zeroinitializer, float %242, i64 0
  %244 = getelementptr inbounds float, ptr %11, i32 9
  %245 = load float, ptr %244, align 4
  %246 = insertelement <8 x float> %243, float %245, i64 1
  %247 = getelementptr inbounds float, ptr %11, i32 10
  %248 = load float, ptr %247, align 4
  %249 = insertelement <8 x float> %246, float %248, i64 2
  %250 = getelementptr inbounds float, ptr %11, i32 11
  %251 = load float, ptr %250, align 4
  %252 = insertelement <8 x float> %249, float %251, i64 3
  %253 = getelementptr inbounds float, ptr %11, i32 12
  %254 = load float, ptr %253, align 4
  %255 = insertelement <8 x float> %252, float %254, i64 4
  %256 = getelementptr inbounds float, ptr %11, i32 13
  %257 = load float, ptr %256, align 4
  %258 = insertelement <8 x float> %255, float %257, i64 5
  %259 = getelementptr inbounds float, ptr %11, i32 14
  %260 = load float, ptr %259, align 4
  %261 = insertelement <8 x float> %258, float %260, i64 6
  %262 = getelementptr inbounds float, ptr %11, i32 15
  %263 = load float, ptr %262, align 4
  %264 = insertelement <8 x float> %261, float %263, i64 7
  %265 = fptrunc <8 x float> %264 to <8 x bfloat>
  %266 = fpext <8 x bfloat> %265 to <8 x float>
  %267 = fadd contract <8 x float> %266, splat (float 1.000000e+00)
  %268 = fptrunc <8 x float> %267 to <8 x bfloat>
  %269 = getelementptr inbounds float, ptr %11, i32 16
  %270 = load float, ptr %269, align 4
  %271 = insertelement <8 x float> zeroinitializer, float %270, i64 0
  %272 = getelementptr inbounds float, ptr %11, i32 17
  %273 = load float, ptr %272, align 4
  %274 = insertelement <8 x float> %271, float %273, i64 1
  %275 = getelementptr inbounds float, ptr %11, i32 18
  %276 = load float, ptr %275, align 4
  %277 = insertelement <8 x float> %274, float %276, i64 2
  %278 = getelementptr inbounds float, ptr %11, i32 19
  %279 = load float, ptr %278, align 4
  %280 = insertelement <8 x float> %277, float %279, i64 3
  %281 = getelementptr inbounds float, ptr %11, i32 20
  %282 = load float, ptr %281, align 4
  %283 = insertelement <8 x float> %280, float %282, i64 4
  %284 = getelementptr inbounds float, ptr %11, i32 21
  %285 = load float, ptr %284, align 4
  %286 = insertelement <8 x float> %283, float %285, i64 5
  %287 = getelementptr inbounds float, ptr %11, i32 22
  %288 = load float, ptr %287, align 4
  %289 = insertelement <8 x float> %286, float %288, i64 6
  %290 = getelementptr inbounds float, ptr %11, i32 23
  %291 = load float, ptr %290, align 4
  %292 = insertelement <8 x float> %289, float %291, i64 7
  %293 = fptrunc <8 x float> %292 to <8 x bfloat>
  %294 = fpext <8 x bfloat> %293 to <8 x float>
  %295 = fadd contract <8 x float> %294, splat (float 1.000000e+00)
  %296 = fptrunc <8 x float> %295 to <8 x bfloat>
  %297 = getelementptr inbounds float, ptr %11, i32 24
  %298 = load float, ptr %297, align 4
  %299 = insertelement <8 x float> zeroinitializer, float %298, i64 0
  %300 = getelementptr inbounds float, ptr %11, i32 25
  %301 = load float, ptr %300, align 4
  %302 = insertelement <8 x float> %299, float %301, i64 1
  %303 = getelementptr inbounds float, ptr %11, i32 26
  %304 = load float, ptr %303, align 4
  %305 = insertelement <8 x float> %302, float %304, i64 2
  %306 = getelementptr inbounds float, ptr %11, i32 27
  %307 = load float, ptr %306, align 4
  %308 = insertelement <8 x float> %305, float %307, i64 3
  %309 = getelementptr inbounds float, ptr %11, i32 28
  %310 = load float, ptr %309, align 4
  %311 = insertelement <8 x float> %308, float %310, i64 4
  %312 = getelementptr inbounds float, ptr %11, i32 29
  %313 = load float, ptr %312, align 4
  %314 = insertelement <8 x float> %311, float %313, i64 5
  %315 = getelementptr inbounds float, ptr %11, i32 30
  %316 = load float, ptr %315, align 4
  %317 = insertelement <8 x float> %314, float %316, i64 6
  %318 = getelementptr inbounds float, ptr %11, i32 31
  %319 = load float, ptr %318, align 4
  %320 = insertelement <8 x float> %317, float %319, i64 7
  %321 = fptrunc <8 x float> %320 to <8 x bfloat>
  %322 = fpext <8 x bfloat> %321 to <8 x float>
  %323 = fadd contract <8 x float> %322, splat (float 1.000000e+00)
  %324 = fptrunc <8 x float> %323 to <8 x bfloat>
  call void @llvm.lifetime.end.p0(ptr %11)
  call void asm sideeffect "tcgen05.wait::ld.sync.aligned;", ""()
  %325 = xor i1 %80, true
  br i1 %325, label %326, label %327

326:                                              ; preds = %70
  br label %328

327:                                              ; preds = %70
  store <8 x bfloat> %126, ptr %83, align 16
  store <8 x bfloat> %154, ptr %93, align 16
  store <8 x bfloat> %182, ptr %95, align 16
  store <8 x bfloat> %210, ptr %97, align 16
  store <8 x bfloat> %240, ptr %91, align 16
  store <8 x bfloat> %268, ptr %89, align 16
  store <8 x bfloat> %296, ptr %87, align 16
  store <8 x bfloat> %324, ptr %85, align 16
  br label %328

328:                                              ; preds = %327, %326
  call void asm sideeffect "tcgen05.fence::before_thread_sync;", ""()
  %329 = call i64 @llvm.nvvm.mbarrier.arrive.shared(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204856))
  br label %595

330:                                              ; preds = %412
  call void asm sideeffect "tcgen05.alloc.cta_group::1.sync.aligned.shared::cta.b32 [$0], $1;", "r,r"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204864) to i32), i32 64)
  call void @llvm.nvvm.bar.warp.sync(i32 -1)
  %331 = load i32, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204864), align 4
  call void @llvm.nvvm.barrier.cta.arrive.aligned.count(i32 1, i32 160)
  br label %332

332:                                              ; preds = %403, %330
  %333 = phi i64 [ 0, %330 ], [ %391, %403 ]
  %334 = phi i64 [ 0, %330 ], [ %406, %403 ]
  %335 = phi i32 [ 0, %330 ], [ %408, %403 ]
  %336 = icmp slt i64 %333, 10
  br i1 %336, label %337, label %398

337:                                              ; preds = %332
  %338 = add i64 %334, 3
  %339 = trunc i64 %338 to i32
  %340 = getelementptr inbounds i64, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204800), i32 %339
  %341 = ptrtoint ptr addrspace(3) %340 to i64
  %342 = trunc i64 %341 to i32
  %343 = icmp eq i64 %333, 0
  %344 = select i1 %343, i1 false, i1 %343
  %345 = select i1 %344, i1 false, i1 %344
  %346 = select i1 %345, i32 0, i32 1
  %347 = select i1 %344, i1 true, i1 %344
  %348 = select i1 %347, i32 0, i32 1
  %349 = select i1 %343, i1 true, i1 %343
  %350 = select i1 %349, i1 false, i1 %349
  %351 = select i1 %350, i32 0, i32 1
  %352 = select i1 %349, i1 true, i1 %349
  %353 = select i1 %352, i32 0, i32 1
  %354 = mul i64 %334, 32768
  %355 = ashr i64 %354, 4
  %356 = and i64 %355, 16383
  %357 = add i64 %42, %356
  %358 = add i64 %357, 1536
  %359 = add i64 %358, 384
  %360 = add i64 %358, 256
  %361 = add i64 %358, 128
  %362 = add i64 %357, 1024
  %363 = add i64 %362, 384
  %364 = add i64 %362, 256
  %365 = add i64 %362, 128
  %366 = add i64 %357, 512
  %367 = add i64 %366, 384
  %368 = add i64 %366, 256
  %369 = add i64 %366, 128
  %370 = add i64 %357, 384
  %371 = add i64 %357, 256
  %372 = add i64 %357, 128
  %373 = add i64 %33, %356
  %374 = add i64 %373, 1536
  %375 = add i64 %374, 6
  %376 = add i64 %374, 4
  %377 = add i64 %374, 2
  %378 = add i64 %373, 1024
  %379 = add i64 %378, 6
  %380 = add i64 %378, 4
  %381 = add i64 %378, 2
  %382 = add i64 %373, 512
  %383 = add i64 %382, 6
  %384 = add i64 %382, 4
  %385 = add i64 %382, 2
  %386 = add i64 %373, 6
  %387 = add i64 %373, 4
  %388 = add i64 %373, 2
  %389 = icmp eq i64 %333, 10
  %390 = add i64 %333, 1
  %391 = select i1 %389, i64 %333, i64 %390
  %392 = trunc i64 %334 to i32
  %393 = getelementptr inbounds i64, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204800), i32 %392
  %394 = ptrtoint ptr addrspace(3) %393 to i64
  %395 = trunc i64 %394 to i32
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 %395, i32 %335)
  %396 = call { i32, i1 } @llvm.nvvm.elect.sync(i32 -1)
  %397 = extractvalue { i32, i1 } %396, 1
  br i1 %397, label %401, label %402

398:                                              ; preds = %332
  %399 = call { i32, i1 } @llvm.nvvm.elect.sync(i32 -1)
  %400 = extractvalue { i32, i1 } %399, 1
  br i1 %400, label %409, label %410

401:                                              ; preds = %337
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %373, i64 %357, i32 68224144, i32 %353, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %388, i64 %372, i32 68224144, i32 %351, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %387, i64 %371, i32 68224144, i32 %351, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %386, i64 %370, i32 68224144, i32 %351, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %382, i64 %366, i32 68224144, i32 %348, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %385, i64 %369, i32 68224144, i32 %346, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %384, i64 %368, i32 68224144, i32 %346, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %383, i64 %367, i32 68224144, i32 %346, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %378, i64 %362, i32 68224144, i32 %348, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %381, i64 %365, i32 68224144, i32 %346, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %380, i64 %364, i32 68224144, i32 %346, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %379, i64 %363, i32 68224144, i32 %346, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %374, i64 %358, i32 68224144, i32 %348, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %377, i64 %361, i32 68224144, i32 %346, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %376, i64 %360, i32 68224144, i32 %346, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "{\0A                    .reg .pred p;\0A                    setp.ne.b32 p, $4, 0;\0A                    tcgen05.mma.cta_group::1.kind::f16 [$0], $1, $2, $3, {$5, $6, $7, $8}, p;\0A                }", "r,l,l,r,r,r,r,r,r"(i32 %331, i64 %375, i64 %359, i32 68224144, i32 %346, i32 0, i32 0, i32 0, i32 0)
  call void asm sideeffect "tcgen05.commit.cta_group::1.mbarrier::arrive::one.shared::cluster.b64 [$0];", "r"(i32 %342)
  br label %403

402:                                              ; preds = %337
  br label %403

403:                                              ; preds = %402, %401
  %404 = add i64 %334, 1
  %405 = icmp eq i64 %404, 3
  %406 = select i1 %405, i64 0, i64 %404
  %407 = xor i32 %335, 1
  %408 = select i1 %405, i32 %407, i32 %335
  br label %332

409:                                              ; preds = %398
  call void asm sideeffect "tcgen05.commit.cta_group::1.mbarrier::arrive::one.shared::cluster.b64 [$0];", "r"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204848) to i32))
  br label %411

410:                                              ; preds = %398
  br label %411

411:                                              ; preds = %410, %409
  call void asm sideeffect "tcgen05.relinquish_alloc_permit.cta_group::1.sync.aligned;", ""()
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204856) to i32), i32 0)
  call void asm sideeffect "tcgen05.fence::after_thread_sync;", ""()
  call void asm sideeffect "tcgen05.dealloc.cta_group::1.sync.aligned.b32 $0, $1;", "r,r"(i32 %331, i32 64)
  br label %595

412:                                              ; preds = %58
  br i1 %53, label %413, label %330

413:                                              ; preds = %412
  %414 = sdiv i64 %61, %24
  %415 = mul i64 %414, %14
  %416 = sub i64 %61, %415
  %417 = icmp ne i64 %416, 0
  %418 = and i1 %63, %417
  %419 = select i1 %418, i64 1, i64 0
  %420 = sub i64 %414, %419
  %421 = select i1 %23, i64 0, i64 %420
  %422 = select i1 %418, i64 %14, i64 0
  %423 = add i64 %416, %422
  %424 = select i1 %23, i64 0, i64 %423
  %425 = sdiv i64 %421, %21
  %426 = mul i64 %425, %13
  %427 = sub i64 %421, %426
  %428 = icmp slt i64 %421, 0
  %429 = xor i1 %19, %428
  %430 = icmp ne i64 %427, 0
  %431 = and i1 %429, %430
  %432 = select i1 %431, i64 1, i64 0
  %433 = sub i64 %425, %432
  %434 = select i1 %20, i64 0, i64 %433
  %435 = select i1 %431, i64 %13, i64 0
  %436 = add i64 %427, %435
  %437 = select i1 %20, i64 0, i64 %436
  %438 = trunc i64 %434 to i32
  %439 = trunc i64 %437 to i32
  %440 = trunc i64 %424 to i32
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204824) to i32), i32 1)
  %441 = call { i32, i1 } @llvm.nvvm.elect.sync(i32 -1)
  %442 = extractvalue { i32, i1 } %441, 1
  br i1 %442, label %443, label %445

443:                                              ; preds = %413
  %444 = call i64 @llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204800), i32 65536)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) @extern_ptr_syml_96 to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204800) to i32), i32 0, i32 %440, i32 %439, i32 %438, i16 0, i16 0)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 8192) to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204800) to i32), i32 64, i32 %440, i32 %439, i32 %438, i16 0, i16 0)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 16384) to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204800) to i32), i32 128, i32 %440, i32 %439, i32 %438, i16 0, i16 0)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 24576) to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204800) to i32), i32 192, i32 %440, i32 %439, i32 %438, i16 0, i16 0)
  br label %446

445:                                              ; preds = %413
  br label %446

446:                                              ; preds = %445, %443
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204832) to i32), i32 1)
  %447 = call { i32, i1 } @llvm.nvvm.elect.sync(i32 -1)
  %448 = extractvalue { i32, i1 } %447, 1
  br i1 %448, label %449, label %451

449:                                              ; preds = %446
  %450 = call i64 @llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204808), i32 65536)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 32768) to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204808) to i32), i32 256, i32 %440, i32 %439, i32 %438, i16 0, i16 0)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 40960) to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204808) to i32), i32 320, i32 %440, i32 %439, i32 %438, i16 0, i16 0)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 49152) to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204808) to i32), i32 384, i32 %440, i32 %439, i32 %438, i16 0, i16 0)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 57344) to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204808) to i32), i32 448, i32 %440, i32 %439, i32 %438, i16 0, i16 0)
  br label %452

451:                                              ; preds = %446
  br label %452

452:                                              ; preds = %451, %449
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204840) to i32), i32 1)
  %453 = call { i32, i1 } @llvm.nvvm.elect.sync(i32 -1)
  %454 = extractvalue { i32, i1 } %453, 1
  br i1 %454, label %455, label %457

455:                                              ; preds = %452
  %456 = call i64 @llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta(ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204816), i32 65536)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 65536) to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204816) to i32), i32 0, i32 %440, i32 %439, i32 %438, i16 1, i16 0)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 73728) to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204816) to i32), i32 64, i32 %440, i32 %439, i32 %438, i16 1, i16 0)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 81920) to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204816) to i32), i32 128, i32 %440, i32 %439, i32 %438, i16 1, i16 0)
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 90112) to i32), ptr %17, i32 ptrtoint (ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204816) to i32), i32 192, i32 %440, i32 %439, i32 %438, i16 1, i16 0)
  br label %458

457:                                              ; preds = %452
  br label %458

458:                                              ; preds = %457, %455
  call void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc()
  br label %459

459:                                              ; preds = %590, %458
  %460 = phi i64 [ 0, %458 ], [ %526, %590 ]
  %461 = phi i64 [ 0, %458 ], [ %593, %590 ]
  %462 = phi i32 [ 0, %458 ], [ %594, %590 ]
  %463 = icmp slt i64 %460, 10
  br i1 %463, label %464, label %528

464:                                              ; preds = %459
  %465 = trunc i64 %461 to i32
  %466 = getelementptr inbounds i64, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204800), i32 %465
  %467 = ptrtoint ptr addrspace(3) %466 to i64
  %468 = trunc i64 %467 to i32
  %469 = and i32 %468, -16777217
  %470 = mul i64 %461, 16384
  %471 = add i64 %470, 12288
  %472 = trunc i64 %471 to i32
  %473 = getelementptr inbounds bfloat, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 98304), i32 %472
  %474 = ptrtoint ptr addrspace(3) %473 to i64
  %475 = trunc i64 %474 to i32
  %476 = add i64 %470, 8192
  %477 = trunc i64 %476 to i32
  %478 = getelementptr inbounds bfloat, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 98304), i32 %477
  %479 = ptrtoint ptr addrspace(3) %478 to i64
  %480 = trunc i64 %479 to i32
  %481 = add i64 %470, 4096
  %482 = trunc i64 %481 to i32
  %483 = getelementptr inbounds bfloat, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 98304), i32 %482
  %484 = ptrtoint ptr addrspace(3) %483 to i64
  %485 = trunc i64 %484 to i32
  %486 = trunc i64 %470 to i32
  %487 = getelementptr inbounds bfloat, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 98304), i32 %486
  %488 = ptrtoint ptr addrspace(3) %487 to i64
  %489 = trunc i64 %488 to i32
  %490 = mul i64 %460, 4
  %491 = add i64 %490, 3
  %492 = mul i64 %491, 64
  %493 = trunc i64 %492 to i32
  %494 = add i64 %490, 2
  %495 = mul i64 %494, 64
  %496 = trunc i64 %495 to i32
  %497 = add i64 %490, 1
  %498 = mul i64 %497, 64
  %499 = trunc i64 %498 to i32
  %500 = mul i64 %490, 64
  %501 = trunc i64 %500 to i32
  %502 = getelementptr inbounds bfloat, ptr addrspace(3) @extern_ptr_syml_96, i32 %472
  %503 = ptrtoint ptr addrspace(3) %502 to i64
  %504 = trunc i64 %503 to i32
  %505 = getelementptr inbounds bfloat, ptr addrspace(3) @extern_ptr_syml_96, i32 %477
  %506 = ptrtoint ptr addrspace(3) %505 to i64
  %507 = trunc i64 %506 to i32
  %508 = getelementptr inbounds bfloat, ptr addrspace(3) @extern_ptr_syml_96, i32 %482
  %509 = ptrtoint ptr addrspace(3) %508 to i64
  %510 = trunc i64 %509 to i32
  %511 = getelementptr inbounds bfloat, ptr addrspace(3) @extern_ptr_syml_96, i32 %486
  %512 = ptrtoint ptr addrspace(3) %511 to i64
  %513 = trunc i64 %512 to i32
  %514 = icmp slt i64 %491, 0
  %515 = icmp slt i64 %494, 0
  %516 = icmp slt i64 %497, 0
  %517 = icmp slt i64 %490, 0
  %518 = xor i32 %462, 1
  %519 = add i64 %461, 3
  %520 = trunc i64 %519 to i32
  %521 = getelementptr inbounds i64, ptr addrspace(3) getelementptr inbounds nuw (i8, ptr addrspace(3) @extern_ptr_syml_96, i32 204800), i32 %520
  %522 = ptrtoint ptr addrspace(3) %521 to i64
  %523 = trunc i64 %522 to i32
  %524 = icmp eq i64 %460, 10
  %525 = add i64 %460, 1
  %526 = select i1 %524, i64 %460, i64 %525
  %527 = icmp sge i64 %460, 3
  br i1 %527, label %529, label %584

528:                                              ; preds = %459
  br label %595

529:                                              ; preds = %464
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 %523, i32 %518)
  %530 = call { i32, i1 } @llvm.nvvm.elect.sync(i32 -1)
  %531 = extractvalue { i32, i1 } %530, 1
  br i1 %531, label %532, label %582

532:                                              ; preds = %529
  %533 = call i64 @llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta(ptr addrspace(3) %466, i32 65536)
  %534 = sdiv i64 %490, 8
  %535 = mul i64 %534, 8
  %536 = sub i64 %490, %535
  %537 = icmp ne i64 %536, 0
  %538 = and i1 %517, %537
  %539 = select i1 %538, i64 1, i64 0
  %540 = sub i64 %534, %539
  %541 = select i1 %538, i64 8, i64 0
  %542 = add i64 %536, %541
  %543 = mul i64 %542, 64
  %544 = trunc i64 %543 to i32
  %545 = trunc i64 %540 to i16
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 %513, ptr %17, i32 %468, i32 %544, i32 %440, i32 %439, i32 %438, i16 %545, i16 0)
  %546 = sdiv i64 %497, 8
  %547 = mul i64 %546, 8
  %548 = sub i64 %497, %547
  %549 = icmp ne i64 %548, 0
  %550 = and i1 %516, %549
  %551 = select i1 %550, i64 1, i64 0
  %552 = sub i64 %546, %551
  %553 = select i1 %550, i64 8, i64 0
  %554 = add i64 %548, %553
  %555 = mul i64 %554, 64
  %556 = trunc i64 %555 to i32
  %557 = trunc i64 %552 to i16
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 %510, ptr %17, i32 %468, i32 %556, i32 %440, i32 %439, i32 %438, i16 %557, i16 0)
  %558 = sdiv i64 %494, 8
  %559 = mul i64 %558, 8
  %560 = sub i64 %494, %559
  %561 = icmp ne i64 %560, 0
  %562 = and i1 %515, %561
  %563 = select i1 %562, i64 1, i64 0
  %564 = sub i64 %558, %563
  %565 = select i1 %562, i64 8, i64 0
  %566 = add i64 %560, %565
  %567 = mul i64 %566, 64
  %568 = trunc i64 %567 to i32
  %569 = trunc i64 %564 to i16
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 %507, ptr %17, i32 %468, i32 %568, i32 %440, i32 %439, i32 %438, i16 %569, i16 0)
  %570 = sdiv i64 %491, 8
  %571 = mul i64 %570, 8
  %572 = sub i64 %491, %571
  %573 = icmp ne i64 %572, 0
  %574 = and i1 %514, %573
  %575 = select i1 %574, i64 1, i64 0
  %576 = sub i64 %570, %575
  %577 = select i1 %574, i64 8, i64 0
  %578 = add i64 %572, %577
  %579 = mul i64 %578, 64
  %580 = trunc i64 %579 to i32
  %581 = trunc i64 %576 to i16
  call void asm sideeffect "cp.async.bulk.tensor.4d.shared::cluster.global.im2col.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4, $5, $6}], [$2], {$7, $8};", "r,l,r,r,r,r,r,h,h"(i32 %504, ptr %17, i32 %468, i32 %580, i32 %440, i32 %439, i32 %438, i16 %581, i16 0)
  br label %583

582:                                              ; preds = %529
  br label %583

583:                                              ; preds = %582, %532
  br label %585

584:                                              ; preds = %464
  br label %585

585:                                              ; preds = %584, %583
  %586 = call { i32, i1 } @llvm.nvvm.elect.sync(i32 -1)
  %587 = extractvalue { i32, i1 } %586, 1
  br i1 %587, label %588, label %589

588:                                              ; preds = %585
  call void asm sideeffect "cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4}], [$2];", "r,l,r,r,r"(i32 %489, ptr %16, i32 %469, i32 %68, i32 %501)
  call void asm sideeffect "cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4}], [$2];", "r,l,r,r,r"(i32 %485, ptr %16, i32 %469, i32 %68, i32 %499)
  call void asm sideeffect "cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4}], [$2];", "r,l,r,r,r"(i32 %480, ptr %16, i32 %469, i32 %68, i32 %496)
  call void asm sideeffect "cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes [$0], [$1, {$3, $4}], [$2];", "r,l,r,r,r"(i32 %475, ptr %16, i32 %469, i32 %68, i32 %493)
  br label %590

589:                                              ; preds = %585
  br label %590

590:                                              ; preds = %589, %588
  %591 = add i64 %461, 1
  %592 = icmp eq i64 %591, 3
  %593 = select i1 %592, i64 0, i64 %591
  %594 = select i1 %592, i32 %518, i32 %462
  br label %459

595:                                              ; preds = %528, %411, %328
  ret void
}

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.wait() #2

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #3

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.nvvm.prefetch.tensormap.p0(ptr readonly captures(none)) #4

; Function Attrs: convergent nocallback nofree nosync nounwind willreturn
declare void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3), i32, i32 immarg range(i32 0, 2)) #5

; Function Attrs: nocallback nounwind
declare void @llvm.nvvm.fence.mbarrier_init.release.cluster() #6

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #7

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #3

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 65535) i32 @llvm.nvvm.read.ptx.sreg.ctaid.y() #3

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.bar.warp.sync(i32) #7

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.arrive.aligned.count(i32, i32) #7

; Function Attrs: convergent nocallback nofree nosync nounwind willreturn memory(inaccessiblemem: readwrite)
declare { i32, i1 } @llvm.nvvm.elect.sync(i32) #8

; Function Attrs: convergent nocallback nounwind
declare i64 @llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta(ptr addrspace(3), i32) #7

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.count(i32, i32) #7

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.end.p0(ptr captures(none)) #4

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.start.p0(ptr captures(none)) #4

; Function Attrs: convergent nocallback nounwind
declare i64 @llvm.nvvm.mbarrier.arrive.shared(ptr addrspace(3)) #7

attributes #0 = { noinline "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #1 = { convergent norecurse "nvvm.maxntid"="192" "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #2 = { nounwind }
attributes #3 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #4 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #5 = { convergent nocallback nofree nosync nounwind willreturn }
attributes #6 = { nocallback nounwind }
attributes #7 = { convergent nocallback nounwind }
attributes #8 = { convergent nocallback nofree nosync nounwind willreturn memory(inaccessiblemem: readwrite) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
