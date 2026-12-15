; ModuleID = 'test_gemm_mma_cpasync.mojo'
source_filename = "test_gemm_mma_cpasync.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

@extern_ptr_syml_4 = external dso_local addrspace(3) global [0 x i8], align 128

; Function Attrs: noinline
define internal void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc() #0 {
  call void @llvm.nvvm.griddepcontrol.wait()
  ret void
}

; Function Attrs: convergent
define internal { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } @linalg_gemv__MmaCpAsyncGmemLoa6A6A6A6A_f1b1d3f0b15dee32({ { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } noundef %0, i64 noundef %1) #1 {
  %3 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 0, 0
  %4 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 0, 1, 0, 1
  %5 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 0, 1, 0, 2
  %6 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 0, 1, 1, 0
  %7 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 0, 1, 1, 1
  %8 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 1
  %9 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 2
  %10 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 3
  %11 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 4
  %12 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 5
  %13 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 6
  %14 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 7
  %15 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 8
  %16 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 9
  %17 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 10
  %18 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 11, 0, 0
  %19 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 11, 0, 1
  %20 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 12, 0, 0
  %21 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %0, 12, 0, 1
  %22 = sub i64 %1, 1
  %23 = call i64 @llvm.smax.i64(i64 %1, i64 0)
  br label %24

24:                                               ; preds = %186, %2
  %25 = phi i64 [ %37, %186 ], [ 0, %2 ]
  %26 = phi i64 [ %80, %186 ], [ %15, %2 ]
  %27 = phi i32 [ %79, %186 ], [ %16, %2 ]
  %28 = phi i1 [ %94, %186 ], [ %17, %2 ]
  %29 = phi i64 [ %190, %186 ], [ 0, %2 ]
  %30 = phi i64 [ %80, %186 ], [ %15, %2 ]
  %31 = phi i32 [ %79, %186 ], [ %16, %2 ]
  %32 = phi i1 [ %94, %186 ], [ %17, %2 ]
  %33 = icmp slt i64 %25, %23
  br i1 %33, label %34, label %38

34:                                               ; preds = %24
  %35 = icmp eq i64 %25, %23
  %36 = add i64 %25, 1
  %37 = select i1 %35, i64 %25, i64 %36
  br i1 %32, label %67, label %74

38:                                               ; preds = %24
  %39 = insertvalue { {}, i64, i64 } undef, i64 %4, 1
  %40 = insertvalue { {}, i64, i64 } %39, i64 %5, 2
  %41 = insertvalue { i64, i64, {} } undef, i64 %6, 0
  %42 = insertvalue { i64, i64, {} } %41, i64 %7, 1
  %43 = insertvalue { i64, i64, {} } %42, {} undef, 2
  %44 = insertvalue { { {}, i64, i64 }, { i64, i64, {} } } undef, { {}, i64, i64 } %40, 0
  %45 = insertvalue { { {}, i64, i64 }, { i64, i64, {} } } %44, { i64, i64, {} } %43, 1
  %46 = insertvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } undef, ptr %3, 0
  %47 = insertvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %46, { { {}, i64, i64 }, { i64, i64, {} } } %45, 1
  %48 = insertvalue [2 x i64] undef, i64 %18, 0
  %49 = insertvalue [2 x i64] %48, i64 %19, 1
  %50 = insertvalue { [2 x i64] } undef, [2 x i64] %49, 0
  %51 = insertvalue [2 x i1] undef, i1 %20, 0
  %52 = insertvalue [2 x i1] %51, i1 %21, 1
  %53 = insertvalue { [2 x i1] } undef, [2 x i1] %52, 0
  %54 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } undef, { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %47, 0
  %55 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %54, ptr addrspace(3) %8, 1
  %56 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %55, ptr addrspace(3) %9, 2
  %57 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %56, i64 %10, 3
  %58 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %57, i64 %11, 4
  %59 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %58, i64 %12, 5
  %60 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %59, i64 %13, 6
  %61 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %60, i64 %14, 7
  %62 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %61, i64 %26, 8
  %63 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %62, i32 %27, 9
  %64 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %63, i1 %28, 10
  %65 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %64, { [2 x i64] } %50, 11
  %66 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %65, { [2 x i1] } %53, 12
  ret { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %66

67:                                               ; preds = %34
  %68 = mul i64 %30, 2
  %69 = add i64 %68, 1
  %70 = trunc i64 %69 to i32
  %71 = getelementptr inbounds i64, ptr addrspace(3) %9, i32 %70
  %72 = ptrtoint ptr addrspace(3) %71 to i64
  %73 = trunc i64 %72 to i32
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 %73, i32 %31)
  br label %75

74:                                               ; preds = %34
  br label %75

75:                                               ; preds = %74, %67
  %76 = add i64 %30, 1
  %77 = icmp eq i64 %76, 75
  %78 = select i1 %77, i32 1, i32 0
  %79 = xor i32 %31, %78
  %80 = select i1 %77, i64 0, i64 %76
  %81 = mul i64 %80, 2
  %82 = add i64 %81, 1
  %83 = icmp eq i64 %25, %22
  %84 = xor i1 %83, true
  br i1 %84, label %85, label %92

85:                                               ; preds = %75
  %86 = trunc i64 %82 to i32
  %87 = getelementptr inbounds i64, ptr addrspace(3) %9, i32 %86
  %88 = ptrtoint ptr addrspace(3) %87 to i64
  %89 = trunc i64 %88 to i32
  %90 = call i1 asm sideeffect "mbarrier.try_wait.parity.shared::cta.b64 $0, [$1], $2;", "=b,r,r"(i32 %89, i32 %79)
  %91 = xor i1 %90, true
  br label %93

92:                                               ; preds = %75
  br label %93

93:                                               ; preds = %92, %85
  %94 = phi i1 [ %32, %92 ], [ %91, %85 ]
  %95 = addrspacecast ptr %3 to ptr addrspace(1)
  %96 = mul i64 %30, 1024
  %97 = trunc i64 %96 to i32
  %98 = getelementptr inbounds bfloat, ptr addrspace(3) %8, i32 %97
  %99 = mul i64 %10, 8
  %100 = sdiv i64 %99, 64
  %101 = mul i64 %100, 64
  %102 = sub i64 %99, %101
  %103 = icmp slt i64 %99, 0
  %104 = icmp ne i64 %102, 0
  %105 = and i1 %103, %104
  %106 = select i1 %105, i64 1, i64 0
  %107 = sub i64 %100, %106
  %108 = select i1 %105, i64 64, i64 0
  %109 = add i64 %102, %108
  %110 = sdiv i64 %109, 16
  %111 = mul i64 %110, 16
  %112 = icmp eq i64 %111, %109
  %113 = xor i64 %109, 16
  %114 = ashr i64 %113, 63
  %115 = select i1 %112, i64 0, i64 %114
  %116 = add i64 %110, %115
  %117 = mul i64 %116, %14
  %118 = sub i64 %109, %111
  %119 = icmp slt i64 %109, 0
  %120 = icmp ne i64 %118, 0
  %121 = and i1 %119, %120
  %122 = select i1 %121, i64 16, i64 0
  %123 = add i64 %118, %122
  %124 = add i64 %117, %123
  %125 = add i64 %124, %29
  br i1 %20, label %126, label %137

126:                                              ; preds = %93
  %127 = add i64 %12, %107
  %128 = mul i64 %11, %6
  %129 = mul i64 %127, %7
  %130 = add i64 %128, %129
  %131 = add i64 %130, %125
  %132 = getelementptr inbounds bfloat, ptr addrspace(1) %95, i64 %131
  %133 = trunc i64 %18 to i32
  %134 = getelementptr inbounds bfloat, ptr addrspace(3) %98, i32 %133
  %135 = ptrtoint ptr addrspace(3) %134 to i64
  %136 = trunc i64 %135 to i32
  call void asm sideeffect "cp.async.cg.shared.global.L2::128B [$0], [$1], $2;", "r,l,n"(i32 %136, ptr addrspace(1) %132, i32 16)
  br label %142

137:                                              ; preds = %93
  %138 = trunc i64 %18 to i32
  %139 = getelementptr inbounds bfloat, ptr addrspace(3) %98, i32 %138
  %140 = ptrtoint ptr addrspace(3) %139 to i64
  %141 = trunc i64 %140 to i32
  call void asm sideeffect "cp.async.cg.shared.global [$0], [$1], $2, $3;", "r,l,n,r"(i32 %141, ptr addrspace(1) %95, i32 16, i32 0)
  br label %142

142:                                              ; preds = %137, %126
  %143 = add i64 %99, 512
  %144 = sdiv i64 %143, 64
  %145 = mul i64 %144, 64
  %146 = sub i64 %143, %145
  %147 = icmp slt i64 %143, 0
  %148 = icmp ne i64 %146, 0
  %149 = and i1 %147, %148
  %150 = select i1 %149, i64 1, i64 0
  %151 = sub i64 %144, %150
  %152 = select i1 %149, i64 64, i64 0
  %153 = add i64 %146, %152
  %154 = sdiv i64 %153, 16
  %155 = mul i64 %154, 16
  %156 = icmp eq i64 %155, %153
  %157 = xor i64 %153, 16
  %158 = ashr i64 %157, 63
  %159 = select i1 %156, i64 0, i64 %158
  %160 = add i64 %154, %159
  %161 = mul i64 %160, %14
  %162 = sub i64 %153, %155
  %163 = icmp slt i64 %153, 0
  %164 = icmp ne i64 %162, 0
  %165 = and i1 %163, %164
  %166 = select i1 %165, i64 16, i64 0
  %167 = add i64 %162, %166
  %168 = add i64 %161, %167
  %169 = add i64 %168, %29
  br i1 %21, label %170, label %181

170:                                              ; preds = %142
  %171 = add i64 %12, %151
  %172 = mul i64 %11, %6
  %173 = mul i64 %171, %7
  %174 = add i64 %172, %173
  %175 = add i64 %174, %169
  %176 = getelementptr inbounds bfloat, ptr addrspace(1) %95, i64 %175
  %177 = trunc i64 %19 to i32
  %178 = getelementptr inbounds bfloat, ptr addrspace(3) %98, i32 %177
  %179 = ptrtoint ptr addrspace(3) %178 to i64
  %180 = trunc i64 %179 to i32
  call void asm sideeffect "cp.async.cg.shared.global.L2::128B [$0], [$1], $2;", "r,l,n"(i32 %180, ptr addrspace(1) %176, i32 16)
  br label %186

181:                                              ; preds = %142
  %182 = trunc i64 %19 to i32
  %183 = getelementptr inbounds bfloat, ptr addrspace(3) %98, i32 %182
  %184 = ptrtoint ptr addrspace(3) %183 to i64
  %185 = trunc i64 %184 to i32
  call void asm sideeffect "cp.async.cg.shared.global [$0], [$1], $2, $3;", "r,l,n,r"(i32 %185, ptr addrspace(1) %95, i32 16, i32 0)
  br label %186

186:                                              ; preds = %181, %170
  %187 = mul i64 %30, 2
  %188 = trunc i64 %187 to i32
  %189 = getelementptr inbounds i64, ptr addrspace(3) %9, i32 %188
  call void @llvm.nvvm.cp.async.mbarrier.arrive.noinc.shared(ptr addrspace(3) %189)
  %190 = add i64 %29, 16
  br label %24
}

; Function Attrs: convergent
define internal { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } @linalg_gemv__MmaCpAsyncMmaComp6A6A6A6A_ccd0af362748dc46({ ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } noundef %0, i64 noundef %1) #1 {
  %3 = alloca [4 x ptr], i64 1, align 8
  %4 = alloca float, i64 1, align 4
  %5 = alloca float, i64 1, align 4
  %6 = alloca float, i64 1, align 4
  %7 = alloca float, i64 1, align 4
  %8 = alloca [4 x ptr], i64 1, align 8
  %9 = alloca bfloat, i64 1, align 2
  %10 = alloca bfloat, i64 1, align 2
  %11 = alloca bfloat, i64 1, align 2
  %12 = alloca bfloat, i64 1, align 2
  %13 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 0
  %14 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 1
  %15 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 2
  %16 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 3
  %17 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 4
  %18 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 5
  %19 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 6
  %20 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 7
  %21 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 8
  %22 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 9
  %23 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 10
  %24 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 11
  %25 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 12
  %26 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 14
  %27 = call i64 @llvm.smax.i64(i64 %1, i64 0)
  br label %28

28:                                               ; preds = %37, %2
  %29 = phi i64 [ %40, %37 ], [ 0, %2 ]
  %30 = phi i64 [ %196, %37 ], [ %24, %2 ]
  %31 = phi i32 [ %195, %37 ], [ %25, %2 ]
  %32 = phi <4 x float> [ %187, %37 ], [ %26, %2 ]
  %33 = phi i64 [ %196, %37 ], [ %24, %2 ]
  %34 = phi i32 [ %195, %37 ], [ %25, %2 ]
  %35 = phi <4 x float> [ %187, %37 ], [ %26, %2 ]
  %36 = icmp slt i64 %29, %27
  br i1 %36, label %37, label %197

37:                                               ; preds = %28
  %38 = icmp eq i64 %29, %27
  %39 = add i64 %29, 1
  %40 = select i1 %38, i64 %29, i64 %39
  %41 = mul i64 %33, 2
  %42 = trunc i64 %41 to i32
  %43 = getelementptr inbounds i64, ptr addrspace(3) %15, i32 %42
  %44 = ptrtoint ptr addrspace(3) %43 to i64
  %45 = trunc i64 %44 to i32
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 %45, i32 %34)
  %46 = mul i64 %33, 1024
  %47 = trunc i64 %46 to i32
  %48 = getelementptr inbounds bfloat, ptr addrspace(3) %13, i32 %47
  %49 = mul i64 %33, 512
  %50 = trunc i64 %49 to i32
  %51 = getelementptr inbounds bfloat, ptr addrspace(3) %14, i32 %50
  %52 = sdiv i64 %18, 16
  %53 = mul i64 %52, 16
  %54 = sub i64 %18, %53
  %55 = icmp slt i64 %18, 0
  %56 = icmp ne i64 %54, 0
  %57 = and i1 %55, %56
  %58 = select i1 %57, i64 16, i64 0
  %59 = add i64 %54, %58
  %60 = icmp eq i64 %53, %18
  %61 = xor i64 %18, 16
  %62 = ashr i64 %61, 63
  %63 = select i1 %60, i64 0, i64 %62
  %64 = add i64 %52, %63
  %65 = mul i64 %64, 8
  %66 = add i64 %19, %65
  %67 = mul i64 %59, 64
  %68 = add i64 %67, %66
  %69 = and i64 %68, 448
  %70 = ashr i64 %69, 3
  %71 = xor i64 %68, %70
  %72 = trunc i64 %71 to i32
  %73 = getelementptr inbounds bfloat, ptr addrspace(3) %48, i32 %72
  %74 = call { i32, i32, i32, i32 } @llvm.nvvm.ldmatrix.sync.aligned.m8n8.x4.b16.p3(ptr addrspace(3) %73)
  %75 = extractvalue { i32, i32, i32, i32 } %74, 0
  %76 = bitcast i32 %75 to <2 x bfloat>
  %77 = extractvalue { i32, i32, i32, i32 } %74, 1
  %78 = bitcast i32 %77 to <2 x bfloat>
  %79 = extractvalue { i32, i32, i32, i32 } %74, 2
  %80 = bitcast i32 %79 to <2 x bfloat>
  %81 = extractvalue { i32, i32, i32, i32 } %74, 3
  %82 = bitcast i32 %81 to <2 x bfloat>
  %83 = shufflevector <2 x bfloat> %76, <2 x bfloat> %78, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %84 = shufflevector <2 x bfloat> %80, <2 x bfloat> %82, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %85 = shufflevector <4 x bfloat> %83, <4 x bfloat> %84, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %86 = sdiv i64 %18, 8
  %87 = mul i64 %86, 8
  %88 = sub i64 %18, %87
  %89 = icmp ne i64 %88, 0
  %90 = and i1 %55, %89
  %91 = select i1 %90, i64 8, i64 0
  %92 = add i64 %88, %91
  %93 = icmp eq i64 %87, %18
  %94 = xor i64 %18, 8
  %95 = ashr i64 %94, 63
  %96 = select i1 %93, i64 0, i64 %95
  %97 = add i64 %86, %96
  %98 = mul i64 %97, 8
  %99 = add i64 %19, %98
  %100 = icmp sge i64 %99, 64
  %101 = select i1 %100, i64 %19, i64 %99
  %102 = mul i64 %92, 64
  %103 = add i64 %102, %101
  %104 = and i64 %103, 448
  %105 = ashr i64 %104, 3
  %106 = xor i64 %103, %105
  %107 = trunc i64 %106 to i32
  %108 = getelementptr inbounds bfloat, ptr addrspace(3) %51, i32 %107
  %109 = call { i32, i32, i32, i32 } @llvm.nvvm.ldmatrix.sync.aligned.m8n8.x4.b16.p3(ptr addrspace(3) %108)
  %110 = extractvalue { i32, i32, i32, i32 } %109, 0
  %111 = bitcast i32 %110 to <2 x bfloat>
  %112 = extractvalue { i32, i32, i32, i32 } %109, 1
  %113 = bitcast i32 %112 to <2 x bfloat>
  %114 = extractvalue { i32, i32, i32, i32 } %109, 2
  %115 = bitcast i32 %114 to <2 x bfloat>
  %116 = extractvalue { i32, i32, i32, i32 } %109, 3
  %117 = bitcast i32 %116 to <2 x bfloat>
  %118 = shufflevector <2 x bfloat> %111, <2 x bfloat> %113, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %119 = shufflevector <2 x bfloat> %115, <2 x bfloat> %117, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %120 = shufflevector <4 x bfloat> %118, <4 x bfloat> %119, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %121 = extractelement <8 x bfloat> %120, i64 0
  call void @llvm.lifetime.end.p0(ptr %12)
  call void @llvm.lifetime.start.p0(ptr %12)
  store bfloat %121, ptr %12, align 2
  %122 = extractelement <8 x bfloat> %120, i64 1
  call void @llvm.lifetime.end.p0(ptr %11)
  call void @llvm.lifetime.start.p0(ptr %11)
  store bfloat %122, ptr %11, align 2
  %123 = extractelement <8 x bfloat> %120, i64 2
  call void @llvm.lifetime.end.p0(ptr %10)
  call void @llvm.lifetime.start.p0(ptr %10)
  store bfloat %123, ptr %10, align 2
  %124 = extractelement <8 x bfloat> %120, i64 3
  call void @llvm.lifetime.end.p0(ptr %9)
  call void @llvm.lifetime.start.p0(ptr %9)
  store bfloat %124, ptr %9, align 2
  call void @llvm.lifetime.end.p0(ptr %8)
  %125 = insertvalue [4 x ptr] undef, ptr %12, 0
  %126 = insertvalue [4 x ptr] %125, ptr %11, 1
  %127 = insertvalue [4 x ptr] %126, ptr %10, 2
  %128 = insertvalue [4 x ptr] %127, ptr %9, 3
  call void @llvm.lifetime.start.p0(ptr %8)
  store [4 x ptr] %128, ptr %8, align 8
  %129 = getelementptr inbounds [4 x ptr], ptr %8, i32 0, i32 0
  %130 = load ptr, ptr %129, align 8
  %131 = load bfloat, ptr %130, align 2
  %132 = insertelement <4 x bfloat> undef, bfloat %131, i64 0
  %133 = getelementptr inbounds ptr, ptr %129, i32 1
  %134 = load ptr, ptr %133, align 8
  %135 = load bfloat, ptr %134, align 2
  %136 = insertelement <4 x bfloat> %132, bfloat %135, i64 1
  %137 = getelementptr inbounds ptr, ptr %129, i32 2
  %138 = load ptr, ptr %137, align 8
  %139 = load bfloat, ptr %138, align 2
  %140 = insertelement <4 x bfloat> %136, bfloat %139, i64 2
  %141 = getelementptr inbounds ptr, ptr %129, i32 3
  %142 = load ptr, ptr %141, align 8
  %143 = load bfloat, ptr %142, align 2
  %144 = insertelement <4 x bfloat> %140, bfloat %143, i64 3
  call void @llvm.lifetime.end.p0(ptr %8)
  call void @llvm.lifetime.end.p0(ptr %9)
  call void @llvm.lifetime.end.p0(ptr %10)
  call void @llvm.lifetime.end.p0(ptr %11)
  call void @llvm.lifetime.end.p0(ptr %12)
  %145 = call <4 x bfloat> @llvm.vector.extract.v4bf16.v8bf16(<8 x bfloat> %85, i64 0)
  %146 = call <4 x bfloat> @llvm.vector.extract.v4bf16.v8bf16(<8 x bfloat> %85, i64 4)
  %147 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v4bf16(<4 x bfloat> %145, i64 0)
  %148 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v4bf16(<4 x bfloat> %145, i64 2)
  %149 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v4bf16(<4 x bfloat> %146, i64 0)
  %150 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v4bf16(<4 x bfloat> %146, i64 2)
  %151 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v4bf16(<4 x bfloat> %144, i64 0)
  %152 = call <2 x bfloat> @llvm.vector.extract.v2bf16.v4bf16(<4 x bfloat> %144, i64 2)
  %153 = bitcast <2 x bfloat> %147 to i32
  %154 = bitcast <2 x bfloat> %148 to i32
  %155 = bitcast <2 x bfloat> %149 to i32
  %156 = bitcast <2 x bfloat> %150 to i32
  %157 = bitcast <2 x bfloat> %151 to i32
  %158 = bitcast <2 x bfloat> %152 to i32
  %159 = extractelement <4 x float> %35, i64 0
  %160 = extractelement <4 x float> %35, i64 1
  %161 = extractelement <4 x float> %35, i64 2
  %162 = extractelement <4 x float> %35, i64 3
  %163 = call { float, float, float, float } @llvm.nvvm.mma.m16n8k16.row.col.bf16(i32 %153, i32 %154, i32 %155, i32 %156, i32 %157, i32 %158, float %159, float %160, float %161, float %162)
  %164 = extractvalue { float, float, float, float } %163, 0
  %165 = extractvalue { float, float, float, float } %163, 1
  %166 = extractvalue { float, float, float, float } %163, 2
  %167 = extractvalue { float, float, float, float } %163, 3
  call void @llvm.lifetime.end.p0(ptr %7)
  call void @llvm.lifetime.start.p0(ptr %7)
  store float %164, ptr %7, align 4
  call void @llvm.lifetime.end.p0(ptr %6)
  call void @llvm.lifetime.start.p0(ptr %6)
  store float %165, ptr %6, align 4
  call void @llvm.lifetime.end.p0(ptr %5)
  call void @llvm.lifetime.start.p0(ptr %5)
  store float %166, ptr %5, align 4
  call void @llvm.lifetime.end.p0(ptr %4)
  call void @llvm.lifetime.start.p0(ptr %4)
  store float %167, ptr %4, align 4
  call void @llvm.lifetime.end.p0(ptr %3)
  %168 = insertvalue [4 x ptr] undef, ptr %7, 0
  %169 = insertvalue [4 x ptr] %168, ptr %6, 1
  %170 = insertvalue [4 x ptr] %169, ptr %5, 2
  %171 = insertvalue [4 x ptr] %170, ptr %4, 3
  call void @llvm.lifetime.start.p0(ptr %3)
  store [4 x ptr] %171, ptr %3, align 8
  %172 = getelementptr inbounds [4 x ptr], ptr %3, i32 0, i32 0
  %173 = load ptr, ptr %172, align 8
  %174 = load float, ptr %173, align 4
  %175 = insertelement <4 x float> undef, float %174, i64 0
  %176 = getelementptr inbounds ptr, ptr %172, i32 1
  %177 = load ptr, ptr %176, align 8
  %178 = load float, ptr %177, align 4
  %179 = insertelement <4 x float> %175, float %178, i64 1
  %180 = getelementptr inbounds ptr, ptr %172, i32 2
  %181 = load ptr, ptr %180, align 8
  %182 = load float, ptr %181, align 4
  %183 = insertelement <4 x float> %179, float %182, i64 2
  %184 = getelementptr inbounds ptr, ptr %172, i32 3
  %185 = load ptr, ptr %184, align 8
  %186 = load float, ptr %185, align 4
  %187 = insertelement <4 x float> %183, float %186, i64 3
  call void @llvm.lifetime.end.p0(ptr %3)
  call void @llvm.lifetime.end.p0(ptr %4)
  call void @llvm.lifetime.end.p0(ptr %5)
  call void @llvm.lifetime.end.p0(ptr %6)
  call void @llvm.lifetime.end.p0(ptr %7)
  %188 = add i64 %41, 1
  %189 = trunc i64 %188 to i32
  %190 = getelementptr inbounds i64, ptr addrspace(3) %15, i32 %189
  %191 = call i64 @llvm.nvvm.mbarrier.arrive.shared(ptr addrspace(3) %190)
  %192 = add i64 %33, 1
  %193 = icmp eq i64 %192, 75
  %194 = select i1 %193, i32 1, i32 0
  %195 = xor i32 %34, %194
  %196 = select i1 %193, i64 0, i64 %192
  br label %28

197:                                              ; preds = %28
  %198 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } undef, ptr addrspace(3) %13, 0
  %199 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %198, ptr addrspace(3) %14, 1
  %200 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %199, ptr addrspace(3) %15, 2
  %201 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %200, ptr %16, 3
  %202 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %201, i64 %17, 4
  %203 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %202, i64 %18, 5
  %204 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %203, i64 %19, 6
  %205 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %204, i64 %20, 7
  %206 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %205, i64 %21, 8
  %207 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %206, i64 %22, 9
  %208 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %207, i64 %23, 10
  %209 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %208, i64 %30, 11
  %210 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %209, i32 %31, 12
  %211 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %210, <4 x float> %32, 14
  ret { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %211
}

; Function Attrs: convergent
define internal { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } @linalg_gemv__MmaCpAsyncMmaComp6A6A6A6A_08c5114ebb289346({ ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } noundef %0) #1 {
  %2 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 0
  %3 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 3
  %4 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 4
  %5 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 5
  %6 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 7
  %7 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 8
  %8 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 9
  %9 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 10
  %10 = extractvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0, 14
  %11 = mul i64 %4, 16
  %12 = mul i64 %11, 8
  %13 = sdiv i64 %5, 4
  %14 = mul i64 %13, 4
  %15 = icmp eq i64 %14, %5
  %16 = xor i64 %5, 4
  %17 = ashr i64 %16, 63
  %18 = select i1 %15, i64 0, i64 %17
  %19 = add i64 %13, %18
  %20 = sub i64 %5, %14
  %21 = icmp slt i64 %5, 0
  %22 = icmp ne i64 %20, 0
  %23 = and i1 %21, %22
  %24 = select i1 %23, i64 4, i64 0
  %25 = add i64 %20, %24
  %26 = mul i64 %25, 2
  %27 = mul i64 %19, 8
  %28 = add i64 %12, %27
  %29 = add i64 %28, %26
  %30 = trunc i64 %29 to i32
  %31 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %30
  %32 = extractelement <4 x float> %10, i64 0
  store float %32, ptr addrspace(3) %31, align 4
  %33 = add i64 %29, 1
  %34 = trunc i64 %33 to i32
  %35 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %34
  %36 = extractelement <4 x float> %10, i64 1
  store float %36, ptr addrspace(3) %35, align 4
  %37 = add i64 %19, 8
  %38 = mul i64 %37, 8
  %39 = add i64 %12, %38
  %40 = add i64 %39, %26
  %41 = trunc i64 %40 to i32
  %42 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %41
  %43 = extractelement <4 x float> %10, i64 2
  store float %43, ptr addrspace(3) %42, align 4
  %44 = add i64 %40, 1
  %45 = trunc i64 %44 to i32
  %46 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %45
  %47 = extractelement <4 x float> %10, i64 3
  store float %47, ptr addrspace(3) %46, align 4
  call void @llvm.nvvm.barrier.cta.sync.aligned.count(i32 1, i32 128)
  %48 = icmp eq i64 %4, 0
  br i1 %48, label %49, label %264

49:                                               ; preds = %1
  %50 = sdiv i64 %5, 16
  %51 = mul i64 %50, 16
  %52 = sub i64 %5, %51
  %53 = icmp ne i64 %52, 0
  %54 = and i1 %21, %53
  %55 = select i1 %54, i64 16, i64 0
  %56 = add i64 %52, %55
  %57 = icmp eq i64 %51, %5
  %58 = xor i64 %5, 16
  %59 = ashr i64 %58, 63
  %60 = select i1 %57, i64 0, i64 %59
  %61 = add i64 %50, %60
  %62 = mul i64 %56, 8
  %63 = add i64 %62, %61
  %64 = trunc i64 %63 to i32
  %65 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %64
  %66 = load float, ptr addrspace(3) %65, align 4
  %67 = fadd contract float %66, 0.000000e+00
  %68 = add i64 %62, 128
  %69 = add i64 %68, %61
  %70 = trunc i64 %69 to i32
  %71 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %70
  %72 = load float, ptr addrspace(3) %71, align 4
  %73 = fadd contract float %67, %72
  %74 = add i64 %62, 256
  %75 = add i64 %74, %61
  %76 = trunc i64 %75 to i32
  %77 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %76
  %78 = load float, ptr addrspace(3) %77, align 4
  %79 = fadd contract float %73, %78
  %80 = add i64 %62, 384
  %81 = add i64 %80, %61
  %82 = trunc i64 %81 to i32
  %83 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %82
  %84 = load float, ptr addrspace(3) %83, align 4
  %85 = fadd contract float %79, %84
  %86 = fptrunc float %85 to bfloat
  %87 = add i64 %6, %56
  %88 = icmp slt i64 %87, %8
  br i1 %88, label %89, label %92

89:                                               ; preds = %49
  %90 = add i64 %7, %61
  %91 = icmp slt i64 %90, %9
  br label %93

92:                                               ; preds = %49
  br label %93

93:                                               ; preds = %92, %89
  %94 = phi i1 [ false, %92 ], [ %91, %89 ]
  br i1 %94, label %95, label %100

95:                                               ; preds = %93
  %96 = add i64 %7, %61
  %97 = mul i64 %87, %9
  %98 = add i64 %97, %96
  %99 = getelementptr inbounds bfloat, ptr %3, i64 %98
  store bfloat %86, ptr %99, align 2
  br label %101

100:                                              ; preds = %93
  br label %101

101:                                              ; preds = %100, %95
  %102 = add i64 %5, 32
  %103 = sdiv i64 %102, 16
  %104 = mul i64 %103, 16
  %105 = sub i64 %102, %104
  %106 = icmp slt i64 %102, 0
  %107 = icmp ne i64 %105, 0
  %108 = and i1 %106, %107
  %109 = select i1 %108, i64 16, i64 0
  %110 = add i64 %105, %109
  %111 = icmp eq i64 %104, %102
  %112 = xor i64 %102, 16
  %113 = ashr i64 %112, 63
  %114 = select i1 %111, i64 0, i64 %113
  %115 = add i64 %103, %114
  %116 = mul i64 %110, 8
  %117 = add i64 %116, %115
  %118 = trunc i64 %117 to i32
  %119 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %118
  %120 = load float, ptr addrspace(3) %119, align 4
  %121 = fadd contract float %120, 0.000000e+00
  %122 = add i64 %116, 128
  %123 = add i64 %122, %115
  %124 = trunc i64 %123 to i32
  %125 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %124
  %126 = load float, ptr addrspace(3) %125, align 4
  %127 = fadd contract float %121, %126
  %128 = add i64 %116, 256
  %129 = add i64 %128, %115
  %130 = trunc i64 %129 to i32
  %131 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %130
  %132 = load float, ptr addrspace(3) %131, align 4
  %133 = fadd contract float %127, %132
  %134 = add i64 %116, 384
  %135 = add i64 %134, %115
  %136 = trunc i64 %135 to i32
  %137 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %136
  %138 = load float, ptr addrspace(3) %137, align 4
  %139 = fadd contract float %133, %138
  %140 = fptrunc float %139 to bfloat
  %141 = add i64 %6, %110
  %142 = icmp slt i64 %141, %8
  br i1 %142, label %143, label %146

143:                                              ; preds = %101
  %144 = add i64 %7, %115
  %145 = icmp slt i64 %144, %9
  br label %147

146:                                              ; preds = %101
  br label %147

147:                                              ; preds = %146, %143
  %148 = phi i1 [ false, %146 ], [ %145, %143 ]
  br i1 %148, label %149, label %154

149:                                              ; preds = %147
  %150 = add i64 %7, %115
  %151 = mul i64 %141, %9
  %152 = add i64 %151, %150
  %153 = getelementptr inbounds bfloat, ptr %3, i64 %152
  store bfloat %140, ptr %153, align 2
  br label %155

154:                                              ; preds = %147
  br label %155

155:                                              ; preds = %154, %149
  %156 = add i64 %5, 64
  %157 = sdiv i64 %156, 16
  %158 = mul i64 %157, 16
  %159 = sub i64 %156, %158
  %160 = icmp slt i64 %156, 0
  %161 = icmp ne i64 %159, 0
  %162 = and i1 %160, %161
  %163 = select i1 %162, i64 16, i64 0
  %164 = add i64 %159, %163
  %165 = icmp eq i64 %158, %156
  %166 = xor i64 %156, 16
  %167 = ashr i64 %166, 63
  %168 = select i1 %165, i64 0, i64 %167
  %169 = add i64 %157, %168
  %170 = mul i64 %164, 8
  %171 = add i64 %170, %169
  %172 = trunc i64 %171 to i32
  %173 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %172
  %174 = load float, ptr addrspace(3) %173, align 4
  %175 = fadd contract float %174, 0.000000e+00
  %176 = add i64 %170, 128
  %177 = add i64 %176, %169
  %178 = trunc i64 %177 to i32
  %179 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %178
  %180 = load float, ptr addrspace(3) %179, align 4
  %181 = fadd contract float %175, %180
  %182 = add i64 %170, 256
  %183 = add i64 %182, %169
  %184 = trunc i64 %183 to i32
  %185 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %184
  %186 = load float, ptr addrspace(3) %185, align 4
  %187 = fadd contract float %181, %186
  %188 = add i64 %170, 384
  %189 = add i64 %188, %169
  %190 = trunc i64 %189 to i32
  %191 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %190
  %192 = load float, ptr addrspace(3) %191, align 4
  %193 = fadd contract float %187, %192
  %194 = fptrunc float %193 to bfloat
  %195 = add i64 %6, %164
  %196 = icmp slt i64 %195, %8
  br i1 %196, label %197, label %200

197:                                              ; preds = %155
  %198 = add i64 %7, %169
  %199 = icmp slt i64 %198, %9
  br label %201

200:                                              ; preds = %155
  br label %201

201:                                              ; preds = %200, %197
  %202 = phi i1 [ false, %200 ], [ %199, %197 ]
  br i1 %202, label %203, label %208

203:                                              ; preds = %201
  %204 = add i64 %7, %169
  %205 = mul i64 %195, %9
  %206 = add i64 %205, %204
  %207 = getelementptr inbounds bfloat, ptr %3, i64 %206
  store bfloat %194, ptr %207, align 2
  br label %209

208:                                              ; preds = %201
  br label %209

209:                                              ; preds = %208, %203
  %210 = add i64 %5, 96
  %211 = sdiv i64 %210, 16
  %212 = mul i64 %211, 16
  %213 = sub i64 %210, %212
  %214 = icmp slt i64 %210, 0
  %215 = icmp ne i64 %213, 0
  %216 = and i1 %214, %215
  %217 = select i1 %216, i64 16, i64 0
  %218 = add i64 %213, %217
  %219 = icmp eq i64 %212, %210
  %220 = xor i64 %210, 16
  %221 = ashr i64 %220, 63
  %222 = select i1 %219, i64 0, i64 %221
  %223 = add i64 %211, %222
  %224 = mul i64 %218, 8
  %225 = add i64 %224, %223
  %226 = trunc i64 %225 to i32
  %227 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %226
  %228 = load float, ptr addrspace(3) %227, align 4
  %229 = fadd contract float %228, 0.000000e+00
  %230 = add i64 %224, 128
  %231 = add i64 %230, %223
  %232 = trunc i64 %231 to i32
  %233 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %232
  %234 = load float, ptr addrspace(3) %233, align 4
  %235 = fadd contract float %229, %234
  %236 = add i64 %224, 256
  %237 = add i64 %236, %223
  %238 = trunc i64 %237 to i32
  %239 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %238
  %240 = load float, ptr addrspace(3) %239, align 4
  %241 = fadd contract float %235, %240
  %242 = add i64 %224, 384
  %243 = add i64 %242, %223
  %244 = trunc i64 %243 to i32
  %245 = getelementptr inbounds float, ptr addrspace(3) %2, i32 %244
  %246 = load float, ptr addrspace(3) %245, align 4
  %247 = fadd contract float %241, %246
  %248 = fptrunc float %247 to bfloat
  %249 = add i64 %6, %218
  %250 = icmp slt i64 %249, %8
  br i1 %250, label %251, label %254

251:                                              ; preds = %209
  %252 = add i64 %7, %223
  %253 = icmp slt i64 %252, %9
  br label %255

254:                                              ; preds = %209
  br label %255

255:                                              ; preds = %254, %251
  %256 = phi i1 [ false, %254 ], [ %253, %251 ]
  br i1 %256, label %257, label %262

257:                                              ; preds = %255
  %258 = add i64 %7, %223
  %259 = mul i64 %249, %9
  %260 = add i64 %259, %258
  %261 = getelementptr inbounds bfloat, ptr %3, i64 %260
  store bfloat %248, ptr %261, align 2
  br label %263

262:                                              ; preds = %255
  br label %263

263:                                              ; preds = %262, %257
  br label %265

264:                                              ; preds = %1
  br label %265

265:                                              ; preds = %264, %263
  ret { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %0
}

; Function Attrs: convergent
define internal { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } @linalg_gemv__MmaCpAsyncGmemLoa6A6A6A6A_bbf2b4e2cf716885({ { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } noundef %0, i64 noundef %1) #1 {
  %3 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 0, 0
  %4 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 0, 1, 0, 1
  %5 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 0, 1, 0, 2
  %6 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 0, 1, 1, 0
  %7 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 0, 1, 1, 1
  %8 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 1
  %9 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 2
  %10 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 3
  %11 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 4
  %12 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 5
  %13 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 6
  %14 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 7
  %15 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 8
  %16 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 9
  %17 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 10
  %18 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 11, 0, 0
  %19 = extractvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %0, 12, 0, 0
  %20 = sub i64 %1, 1
  %21 = call i64 @llvm.smax.i64(i64 %1, i64 0)
  br label %22

22:                                               ; preds = %138, %2
  %23 = phi i64 [ %35, %138 ], [ 0, %2 ]
  %24 = phi i64 [ %76, %138 ], [ %15, %2 ]
  %25 = phi i32 [ %75, %138 ], [ %16, %2 ]
  %26 = phi i1 [ %90, %138 ], [ %17, %2 ]
  %27 = phi i64 [ %142, %138 ], [ 0, %2 ]
  %28 = phi i64 [ %76, %138 ], [ %15, %2 ]
  %29 = phi i32 [ %75, %138 ], [ %16, %2 ]
  %30 = phi i1 [ %90, %138 ], [ %17, %2 ]
  %31 = icmp slt i64 %23, %21
  br i1 %31, label %32, label %36

32:                                               ; preds = %22
  %33 = icmp eq i64 %23, %21
  %34 = add i64 %23, 1
  %35 = select i1 %33, i64 %23, i64 %34
  br i1 %30, label %63, label %70

36:                                               ; preds = %22
  %37 = insertvalue { {}, i64, i64 } undef, i64 %4, 1
  %38 = insertvalue { {}, i64, i64 } %37, i64 %5, 2
  %39 = insertvalue { i64, i64, {} } undef, i64 %6, 0
  %40 = insertvalue { i64, i64, {} } %39, i64 %7, 1
  %41 = insertvalue { i64, i64, {} } %40, {} undef, 2
  %42 = insertvalue { { {}, i64, i64 }, { i64, i64, {} } } undef, { {}, i64, i64 } %38, 0
  %43 = insertvalue { { {}, i64, i64 }, { i64, i64, {} } } %42, { i64, i64, {} } %41, 1
  %44 = insertvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } undef, ptr %3, 0
  %45 = insertvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %44, { { {}, i64, i64 }, { i64, i64, {} } } %43, 1
  %46 = insertvalue [1 x i64] undef, i64 %18, 0
  %47 = insertvalue { [1 x i64] } undef, [1 x i64] %46, 0
  %48 = insertvalue [1 x i1] undef, i1 %19, 0
  %49 = insertvalue { [1 x i1] } undef, [1 x i1] %48, 0
  %50 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } undef, { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %45, 0
  %51 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %50, ptr addrspace(3) %8, 1
  %52 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %51, ptr addrspace(3) %9, 2
  %53 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %52, i64 %10, 3
  %54 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %53, i64 %11, 4
  %55 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %54, i64 %12, 5
  %56 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %55, i64 %13, 6
  %57 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %56, i64 %14, 7
  %58 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %57, i64 %24, 8
  %59 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %58, i32 %25, 9
  %60 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %59, i1 %26, 10
  %61 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %60, { [1 x i64] } %47, 11
  %62 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %61, { [1 x i1] } %49, 12
  ret { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %62

63:                                               ; preds = %32
  %64 = mul i64 %28, 2
  %65 = add i64 %64, 1
  %66 = trunc i64 %65 to i32
  %67 = getelementptr inbounds i64, ptr addrspace(3) %9, i32 %66
  %68 = ptrtoint ptr addrspace(3) %67 to i64
  %69 = trunc i64 %68 to i32
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 %69, i32 %29)
  br label %71

70:                                               ; preds = %32
  br label %71

71:                                               ; preds = %70, %63
  %72 = add i64 %28, 1
  %73 = icmp eq i64 %72, 75
  %74 = select i1 %73, i32 1, i32 0
  %75 = xor i32 %29, %74
  %76 = select i1 %73, i64 0, i64 %72
  %77 = mul i64 %76, 2
  %78 = add i64 %77, 1
  %79 = icmp eq i64 %23, %20
  %80 = xor i1 %79, true
  br i1 %80, label %81, label %88

81:                                               ; preds = %71
  %82 = trunc i64 %78 to i32
  %83 = getelementptr inbounds i64, ptr addrspace(3) %9, i32 %82
  %84 = ptrtoint ptr addrspace(3) %83 to i64
  %85 = trunc i64 %84 to i32
  %86 = call i1 asm sideeffect "mbarrier.try_wait.parity.shared::cta.b64 $0, [$1], $2;", "=b,r,r"(i32 %85, i32 %75)
  %87 = xor i1 %86, true
  br label %89

88:                                               ; preds = %71
  br label %89

89:                                               ; preds = %88, %81
  %90 = phi i1 [ %30, %88 ], [ %87, %81 ]
  %91 = addrspacecast ptr %3 to ptr addrspace(1)
  %92 = mul i64 %28, 512
  %93 = trunc i64 %92 to i32
  %94 = getelementptr inbounds bfloat, ptr addrspace(3) %8, i32 %93
  %95 = mul i64 %10, 8
  %96 = sdiv i64 %95, 64
  %97 = mul i64 %96, 64
  %98 = sub i64 %95, %97
  %99 = icmp slt i64 %95, 0
  %100 = icmp ne i64 %98, 0
  %101 = and i1 %99, %100
  %102 = select i1 %101, i64 1, i64 0
  %103 = sub i64 %96, %102
  %104 = select i1 %101, i64 64, i64 0
  %105 = add i64 %98, %104
  %106 = sdiv i64 %105, 16
  %107 = mul i64 %106, 16
  %108 = icmp eq i64 %107, %105
  %109 = xor i64 %105, 16
  %110 = ashr i64 %109, 63
  %111 = select i1 %108, i64 0, i64 %110
  %112 = add i64 %106, %111
  %113 = mul i64 %112, %14
  %114 = sub i64 %105, %107
  %115 = icmp slt i64 %105, 0
  %116 = icmp ne i64 %114, 0
  %117 = and i1 %115, %116
  %118 = select i1 %117, i64 16, i64 0
  %119 = add i64 %114, %118
  %120 = add i64 %113, %119
  %121 = add i64 %120, %27
  br i1 %19, label %122, label %133

122:                                              ; preds = %89
  %123 = add i64 %12, %103
  %124 = mul i64 %11, %6
  %125 = mul i64 %123, %7
  %126 = add i64 %124, %125
  %127 = add i64 %126, %121
  %128 = getelementptr inbounds bfloat, ptr addrspace(1) %91, i64 %127
  %129 = trunc i64 %18 to i32
  %130 = getelementptr inbounds bfloat, ptr addrspace(3) %94, i32 %129
  %131 = ptrtoint ptr addrspace(3) %130 to i64
  %132 = trunc i64 %131 to i32
  call void asm sideeffect "cp.async.cg.shared.global.L2::128B [$0], [$1], $2;", "r,l,n"(i32 %132, ptr addrspace(1) %128, i32 16)
  br label %138

133:                                              ; preds = %89
  %134 = trunc i64 %18 to i32
  %135 = getelementptr inbounds bfloat, ptr addrspace(3) %94, i32 %134
  %136 = ptrtoint ptr addrspace(3) %135 to i64
  %137 = trunc i64 %136 to i32
  call void asm sideeffect "cp.async.cg.shared.global [$0], [$1], $2, $3;", "r,l,n,r"(i32 %137, ptr addrspace(1) %91, i32 16, i32 0)
  br label %138

138:                                              ; preds = %133, %122
  %139 = mul i64 %28, 2
  %140 = trunc i64 %139 to i32
  %141 = getelementptr inbounds i64, ptr addrspace(3) %9, i32 %140
  call void @llvm.nvvm.cp.async.mbarrier.arrive.noinc.shared(ptr addrspace(3) %141)
  %142 = add i64 %27, 16
  br label %22
}

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @gemm_mma_cpasync_bfloat16_bfloat16_bfloat16_64_75_d8b93cdd(ptr noundef nonnull readonly byval({ ptr, { { {}, i64, i64 }, { i64, i64, {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { {}, i64, i64 }, { i64, i64, {} } } }) %1, ptr noundef nonnull readonly byval({ ptr, { { {}, i64, i64 }, { i64, i64, {} } } }) %2, i32 noundef %3, i32 noundef %4, i32 noundef %5, i32 noundef %6) #2 {
  %8 = load { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr %2, align 8
  %9 = load { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr %1, align 8
  %10 = load { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr %0, align 8
  %11 = extractvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %10, 0
  %12 = extractvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %9, 0
  %13 = extractvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %9, 1, 0, 1
  %14 = extractvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %9, 1, 0, 2
  %15 = extractvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %9, 1, 1, 0
  %16 = extractvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %9, 1, 1, 1
  %17 = extractvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %8, 0
  %18 = extractvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %8, 1, 0, 1
  %19 = extractvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %8, 1, 0, 2
  %20 = extractvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %8, 1, 1, 0
  %21 = extractvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %8, 1, 1, 1
  %22 = sext i32 %3 to i64
  %23 = sext i32 %4 to i64
  %24 = sext i32 %5 to i64
  %25 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %26 = zext i32 %25 to i64
  %27 = udiv i64 %26, 32
  %28 = icmp slt i64 %27, 4
  %29 = call i32 @llvm.nvvm.read.ptx.sreg.laneid()
  %30 = sext i32 %29 to i64
  %31 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %32 = zext i32 %31 to i64
  %33 = mul i64 %32, 16
  %34 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.y()
  %35 = zext i32 %34 to i64
  %36 = mul i64 %35, 8
  %37 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.z()
  %38 = zext i32 %37 to i64
  %39 = mul i64 %38, %22
  %40 = mul i64 %39, %24
  %41 = getelementptr inbounds bfloat, ptr %11, i64 %40
  %42 = sdiv i64 %23, 64
  %43 = mul i64 %42, 64
  %44 = icmp eq i64 %43, %23
  %45 = xor i64 %23, 64
  %46 = ashr i64 %45, 63
  %47 = select i1 %44, i64 0, i64 %46
  %48 = add i64 %42, %47
  %49 = sdiv i64 %23, 4
  %50 = mul i64 %49, 4
  %51 = icmp eq i64 %50, %23
  %52 = xor i64 %23, 4
  %53 = ashr i64 %52, 63
  %54 = select i1 %51, i64 0, i64 %53
  %55 = add i64 %49, %54
  %56 = sub i64 %26, 64
  %57 = sub i64 %27, 4
  %58 = mul i64 %57, 16
  %59 = icmp eq i64 %27, 4
  br i1 %59, label %60, label %75

60:                                               ; preds = %7
  br label %61

61:                                               ; preds = %64, %60
  %62 = phi i64 [ 0, %60 ], [ %67, %64 ]
  %63 = icmp slt i64 %62, 75
  br i1 %63, label %64, label %74

64:                                               ; preds = %61
  %65 = icmp eq i64 %62, 75
  %66 = add i64 %62, 1
  %67 = select i1 %65, i64 %62, i64 %66
  %68 = mul i64 %62, 2
  %69 = trunc i64 %68 to i32
  %70 = getelementptr inbounds i64, ptr addrspace(3) getelementptr (i8, ptr addrspace(3) @extern_ptr_syml_4, i32 230400), i32 %69
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) %70, i32 128, /* layout=v0 */ i32 0)
  %71 = add i64 %68, 1
  %72 = trunc i64 %71 to i32
  %73 = getelementptr inbounds i64, ptr addrspace(3) getelementptr (i8, ptr addrspace(3) @extern_ptr_syml_4, i32 230400), i32 %72
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) %73, i32 128, /* layout=v0 */ i32 0)
  br label %61

74:                                               ; preds = %61
  br label %76

75:                                               ; preds = %7
  br label %76

76:                                               ; preds = %75, %74
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %77 = icmp slt i64 %27, 2
  br i1 %77, label %78, label %148

78:                                               ; preds = %76
  call void @max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc()
  %79 = mul i64 %26, 8
  %80 = sdiv i64 %79, 64
  %81 = mul i64 %80, 64
  %82 = icmp eq i64 %81, %79
  %83 = xor i64 %79, 64
  %84 = ashr i64 %83, 63
  %85 = select i1 %82, i64 0, i64 %84
  %86 = add i64 %80, %85
  %87 = and i64 %79, 448
  %88 = ashr i64 %87, 3
  %89 = xor i64 %79, %88
  %90 = add i64 %33, %86
  %91 = icmp slt i64 %90, %22
  %92 = add i64 %79, 512
  %93 = sdiv i64 %92, 64
  %94 = mul i64 %93, 64
  %95 = icmp eq i64 %94, %92
  %96 = xor i64 %92, 64
  %97 = ashr i64 %96, 63
  %98 = select i1 %95, i64 0, i64 %97
  %99 = add i64 %93, %98
  %100 = and i64 %92, 448
  %101 = ashr i64 %100, 3
  %102 = xor i64 %92, %101
  %103 = add i64 %33, %99
  %104 = icmp slt i64 %103, %22
  %105 = insertvalue { {}, i64, i64 } undef, i64 %13, 1
  %106 = insertvalue { {}, i64, i64 } %105, i64 %14, 2
  %107 = insertvalue { i64, i64, {} } undef, i64 %15, 0
  %108 = insertvalue { i64, i64, {} } %107, i64 %16, 1
  %109 = insertvalue { i64, i64, {} } %108, {} undef, 2
  %110 = insertvalue { { {}, i64, i64 }, { i64, i64, {} } } undef, { {}, i64, i64 } %106, 0
  %111 = insertvalue { { {}, i64, i64 }, { i64, i64, {} } } %110, { i64, i64, {} } %109, 1
  %112 = insertvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } undef, ptr %12, 0
  %113 = insertvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %112, { { {}, i64, i64 }, { i64, i64, {} } } %111, 1
  %114 = insertvalue [2 x i64] undef, i64 %89, 0
  %115 = insertvalue [2 x i64] %114, i64 %102, 1
  %116 = insertvalue { [2 x i64] } undef, [2 x i64] %115, 0
  %117 = insertvalue [2 x i1] undef, i1 %91, 0
  %118 = insertvalue [2 x i1] %117, i1 %104, 1
  %119 = insertvalue { [2 x i1] } undef, [2 x i1] %118, 0
  %120 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } undef, { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %113, 0
  %121 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %120, ptr addrspace(3) @extern_ptr_syml_4, 1
  %122 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %121, ptr addrspace(3) getelementptr (i8, ptr addrspace(3) @extern_ptr_syml_4, i32 230400), 2
  %123 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %122, i64 %26, 3
  %124 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %123, i64 %38, 4
  %125 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %124, i64 %33, 5
  %126 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %125, i64 %22, 6
  %127 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %126, i64 %55, 7
  %128 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %127, i64 0, 8
  %129 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %128, i32 1, 9
  %130 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %129, i1 true, 10
  %131 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %130, { [2 x i64] } %116, 11
  %132 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %131, { [2 x i1] } %119, 12
  %133 = call { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } @linalg_gemv__MmaCpAsyncGmemLoa6A6A6A6A_f1b1d3f0b15dee32({ { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [2 x i64] }, { [2 x i1] } } %132, i64 %48)
  br label %190

134:                                              ; preds = %148
  %135 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } { ptr addrspace(3) @extern_ptr_syml_4, ptr addrspace(3) getelementptr (i8, ptr addrspace(3) @extern_ptr_syml_4, i32 153600), ptr addrspace(3) getelementptr (i8, ptr addrspace(3) @extern_ptr_syml_4, i32 230400), ptr undef, i64 undef, i64 undef, i64 undef, i64 undef, i64 undef, i64 undef, i64 undef, i64 undef, i32 undef, [4 x i8] undef, <4 x float> undef }, ptr %41, 3
  %136 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %135, i64 %57, 4
  %137 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %136, i64 %30, 5
  %138 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %137, i64 %58, 6
  %139 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %138, i64 %33, 7
  %140 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %139, i64 %36, 8
  %141 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %140, i64 %22, 9
  %142 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %141, i64 %24, 10
  %143 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %142, i64 0, 11
  %144 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %143, i32 0, 12
  %145 = insertvalue { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %144, <4 x float> zeroinitializer, 14
  %146 = call { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } @linalg_gemv__MmaCpAsyncMmaComp6A6A6A6A_ccd0af362748dc46({ ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %145, i64 %48)
  %147 = call { ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } @linalg_gemv__MmaCpAsyncMmaComp6A6A6A6A_08c5114ebb289346({ ptr addrspace(3), ptr addrspace(3), ptr addrspace(3), ptr, i64, i64, i64, i64, i64, i64, i64, i64, i32, [4 x i8], <4 x float> } %146)
  br label %190

148:                                              ; preds = %76
  br i1 %28, label %149, label %134

149:                                              ; preds = %148
  %150 = mul i64 %56, 8
  %151 = sdiv i64 %150, 64
  %152 = mul i64 %151, 64
  %153 = icmp eq i64 %152, %150
  %154 = xor i64 %150, 64
  %155 = ashr i64 %154, 63
  %156 = select i1 %153, i64 0, i64 %155
  %157 = add i64 %151, %156
  %158 = and i64 %150, 448
  %159 = ashr i64 %158, 3
  %160 = xor i64 %150, %159
  %161 = add i64 %36, %157
  %162 = icmp slt i64 %161, %24
  %163 = insertvalue { {}, i64, i64 } undef, i64 %18, 1
  %164 = insertvalue { {}, i64, i64 } %163, i64 %19, 2
  %165 = insertvalue { i64, i64, {} } undef, i64 %20, 0
  %166 = insertvalue { i64, i64, {} } %165, i64 %21, 1
  %167 = insertvalue { i64, i64, {} } %166, {} undef, 2
  %168 = insertvalue { { {}, i64, i64 }, { i64, i64, {} } } undef, { {}, i64, i64 } %164, 0
  %169 = insertvalue { { {}, i64, i64 }, { i64, i64, {} } } %168, { i64, i64, {} } %167, 1
  %170 = insertvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } undef, ptr %17, 0
  %171 = insertvalue { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %170, { { {}, i64, i64 }, { i64, i64, {} } } %169, 1
  %172 = insertvalue [1 x i64] undef, i64 %160, 0
  %173 = insertvalue { [1 x i64] } undef, [1 x i64] %172, 0
  %174 = insertvalue [1 x i1] undef, i1 %162, 0
  %175 = insertvalue { [1 x i1] } undef, [1 x i1] %174, 0
  %176 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } undef, { ptr, { { {}, i64, i64 }, { i64, i64, {} } } } %171, 0
  %177 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %176, ptr addrspace(3) getelementptr (i8, ptr addrspace(3) @extern_ptr_syml_4, i32 153600), 1
  %178 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %177, ptr addrspace(3) getelementptr (i8, ptr addrspace(3) @extern_ptr_syml_4, i32 230400), 2
  %179 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %178, i64 %56, 3
  %180 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %179, i64 %38, 4
  %181 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %180, i64 %36, 5
  %182 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %181, i64 %24, 6
  %183 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %182, i64 %55, 7
  %184 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %183, i64 0, 8
  %185 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %184, i32 1, 9
  %186 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %185, i1 true, 10
  %187 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %186, { [1 x i64] } %173, 11
  %188 = insertvalue { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %187, { [1 x i1] } %175, 12
  %189 = call { { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } @linalg_gemv__MmaCpAsyncGmemLoa6A6A6A6A_bbf2b4e2cf716885({ { ptr, { { {}, i64, i64 }, { i64, i64, {} } } }, ptr addrspace(3), ptr addrspace(3), i64, i64, i64, i64, i64, i64, i32, i1, { [1 x i64] }, { [1 x i1] } } %188, i64 %48)
  br label %190

190:                                              ; preds = %149, %134, %78
  call void @llvm.nvvm.griddepcontrol.launch.dependents()
  ret void
}

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.wait() #3

; Function Attrs: nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none)
declare i64 @llvm.smax.i64(i64, i64) #4

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.cp.async.mbarrier.arrive.noinc.shared(ptr addrspace(3)) #5

; Function Attrs: convergent nocallback nounwind memory(argmem: read)
declare { i32, i32, i32, i32 } @llvm.nvvm.ldmatrix.sync.aligned.m8n8.x4.b16.p3(ptr addrspace(3) readonly captures(none)) #6

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.end.p0(ptr captures(none)) #7

; Function Attrs: nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.lifetime.start.p0(ptr captures(none)) #7

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare <4 x bfloat> @llvm.vector.extract.v4bf16.v8bf16(<8 x bfloat>, i64 immarg) #8

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare <2 x bfloat> @llvm.vector.extract.v2bf16.v4bf16(<4 x bfloat>, i64 immarg) #8

; Function Attrs: nocallback nounwind memory(none)
declare { float, float, float, float } @llvm.nvvm.mma.m16n8k16.row.col.bf16(i32, i32, i32, i32, i32, i32, float, float, float, float) #9

; Function Attrs: convergent nocallback nounwind
declare i64 @llvm.nvvm.mbarrier.arrive.shared(ptr addrspace(3)) #5

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.count(i32, i32) #5

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #8

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 32) i32 @llvm.nvvm.read.ptx.sreg.laneid() #8

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #8

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 65535) i32 @llvm.nvvm.read.ptx.sreg.ctaid.y() #8

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 65535) i32 @llvm.nvvm.read.ptx.sreg.ctaid.z() #8

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #5

; Function Attrs: nounwind
declare void @llvm.nvvm.griddepcontrol.launch.dependents() #3

; Function Attrs: convergent nocallback nofree nosync nounwind willreturn
declare void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3), i32, i32 immarg range(i32 0, 2)) #10

attributes #0 = { noinline "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #1 = { convergent "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #2 = { convergent norecurse "nvvm.maxntid"="256" "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #3 = { nounwind }
attributes #4 = { nocallback nocreateundeforpoison nofree nosync nounwind speculatable willreturn memory(none) }
attributes #5 = { convergent nocallback nounwind }
attributes #6 = { convergent nocallback nounwind memory(argmem: read) }
attributes #7 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }
attributes #8 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #9 = { nocallback nounwind memory(none) }
attributes #10 = { convergent nocallback nofree nosync nounwind willreturn }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
