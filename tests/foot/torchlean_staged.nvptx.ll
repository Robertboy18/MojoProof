; Compiled, not written by hand: clang 15.0.7's LLVM IR of torchlean_staged.cu, the CUDA text of
; TorchLean's staged matrix product (TorchLean 41562cf0, TorchLean.Kernel.Matmul.Staged.source
; .binary32 s false, s = Problem.batched 1 64 2 64 false true), with the declarations of
; torchlean_staged_prelude.h, which gives the command. One block of 256 threads computes the 64 x 64
; result in one round of two 64 x 32 tiles staged in shared memory; the kernel's count operand must
; be 256. This header is the only change to clang's output.
; ModuleID = 'torchlean_staged.cu'
source_filename = "torchlean_staged.cu"
target datalayout = "e-i64:64-i128:128-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

@_ZZ16torchlean_kernelE6input2 = internal unnamed_addr addrspace(3) global [2112 x float] undef, align 4
@_ZZ16torchlean_kernelE6input3 = internal unnamed_addr addrspace(3) global [2112 x float] undef, align 4

; Function Attrs: convergent mustprogress norecurse nounwind
define dso_local void @torchlean_kernel(ptr nocapture noundef readonly %0, i64 noundef %1, ptr nocapture noundef readonly %2, i64 noundef %3, ptr nocapture noundef writeonly %4, ptr nocapture noundef readnone %5, i64 noundef %6) local_unnamed_addr #0 {
  %8 = tail call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %9 = zext i32 %8 to i64
  %10 = tail call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %11 = zext i32 %10 to i64
  %12 = mul nuw i64 %9, %11
  %13 = tail call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %14 = zext i32 %13 to i64
  %15 = add nuw i64 %12, %14
  %16 = icmp eq i64 %6, 256
  %17 = icmp ult i64 %15, 256
  %18 = and i1 %17, %16
  br i1 %18, label %19, label %249

19:                                               ; preds = %7
  %20 = icmp ne i32 %10, 256
  %21 = icmp ult i64 %1, 128
  %22 = or i1 %20, %21
  %23 = icmp ult i64 %3, 128
  %24 = or i1 %22, %23
  br i1 %24, label %249, label %25

25:                                               ; preds = %19
  %26 = lshr i64 %15, 1
  %27 = and i64 %26, 9223372036854775680
  %28 = lshr i64 %15, 4
  %29 = and i64 %28, 14
  %30 = or i64 %27, %29
  %31 = or i64 %30, 112
  %32 = and i64 %15, 30
  %33 = icmp eq i64 %32, 0
  %34 = and i64 %15, 31
  %35 = select i1 %33, i64 %34, i64 1
  %36 = add nuw nsw i64 %31, %35
  %37 = getelementptr inbounds float, ptr %2, i64 %36
  %38 = or i64 %30, 96
  %39 = add nuw nsw i64 %38, %35
  %40 = getelementptr inbounds float, ptr %2, i64 %39
  %41 = or i64 %30, 80
  %42 = add nuw nsw i64 %41, %35
  %43 = getelementptr inbounds float, ptr %2, i64 %42
  %44 = or i64 %30, 64
  %45 = add nuw nsw i64 %44, %35
  %46 = getelementptr inbounds float, ptr %2, i64 %45
  %47 = or i64 %30, 48
  %48 = add nuw nsw i64 %47, %35
  %49 = getelementptr inbounds float, ptr %2, i64 %48
  %50 = or i64 %30, 32
  %51 = add nuw nsw i64 %50, %35
  %52 = getelementptr inbounds float, ptr %2, i64 %51
  %53 = or i64 %30, 16
  %54 = add nuw nsw i64 %53, %35
  %55 = getelementptr inbounds float, ptr %2, i64 %54
  %56 = add nuw nsw i64 %30, %35
  %57 = getelementptr inbounds float, ptr %2, i64 %56
  %58 = getelementptr inbounds float, ptr %0, i64 %36
  %59 = getelementptr inbounds float, ptr %0, i64 %39
  %60 = getelementptr inbounds float, ptr %0, i64 %42
  %61 = getelementptr inbounds float, ptr %0, i64 %45
  %62 = getelementptr inbounds float, ptr %0, i64 %48
  %63 = getelementptr inbounds float, ptr %0, i64 %51
  %64 = getelementptr inbounds float, ptr %0, i64 %54
  %65 = getelementptr inbounds float, ptr %0, i64 %56
  %66 = lshr i64 %15, 5
  %67 = mul nuw nsw i64 %66, 33
  %68 = add nuw nsw i64 %67, %34
  %69 = or i64 %66, 8
  %70 = mul nuw nsw i64 %69, 33
  %71 = add nuw nsw i64 %70, %34
  %72 = or i64 %66, 16
  %73 = mul nuw nsw i64 %72, 33
  %74 = add nuw nsw i64 %73, %34
  %75 = or i64 %66, 24
  %76 = mul nuw nsw i64 %75, 33
  %77 = add nuw nsw i64 %76, %34
  %78 = or i64 %66, 32
  %79 = mul nuw nsw i64 %78, 33
  %80 = add nuw nsw i64 %79, %34
  %81 = or i64 %66, 40
  %82 = mul nuw nsw i64 %81, 33
  %83 = add nuw nsw i64 %82, %34
  %84 = or i64 %66, 48
  %85 = mul nuw nsw i64 %84, 33
  %86 = add nuw nsw i64 %85, %34
  %87 = or i64 %66, 56
  %88 = mul nuw nsw i64 %87, 33
  %89 = add nuw nsw i64 %88, %34
  %90 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %68
  %91 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %71
  %92 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %74
  %93 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %77
  %94 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %80
  %95 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %83
  %96 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %86
  %97 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %89
  %98 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %68
  %99 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %71
  %100 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %74
  %101 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %77
  %102 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %80
  %103 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %83
  %104 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %86
  %105 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %89
  %106 = or i64 %28, 48
  %107 = mul nuw nsw i64 %106, 33
  %108 = or i64 %28, 32
  %109 = mul nuw nsw i64 %108, 33
  %110 = or i64 %28, 16
  %111 = mul nuw nsw i64 %110, 33
  %112 = mul nuw nsw i64 %28, 33
  %113 = and i64 %15, 15
  %114 = or i64 %113, 48
  %115 = mul nuw nsw i64 %114, 33
  %116 = or i64 %113, 32
  %117 = mul nuw nsw i64 %116, 33
  %118 = or i64 %113, 16
  %119 = mul nuw nsw i64 %118, 33
  %120 = mul nuw nsw i64 %113, 33
  %121 = load float, ptr %37, align 4, !tbaa !5
  %122 = load float, ptr %40, align 4, !tbaa !5
  %123 = load float, ptr %43, align 4, !tbaa !5
  %124 = load float, ptr %46, align 4, !tbaa !5
  %125 = load float, ptr %49, align 4, !tbaa !5
  %126 = load float, ptr %52, align 4, !tbaa !5
  %127 = load float, ptr %55, align 4, !tbaa !5
  %128 = load float, ptr %57, align 4, !tbaa !5
  %129 = load float, ptr %58, align 4, !tbaa !5
  %130 = load float, ptr %59, align 4, !tbaa !5
  %131 = load float, ptr %60, align 4, !tbaa !5
  %132 = load float, ptr %61, align 4, !tbaa !5
  %133 = load float, ptr %62, align 4, !tbaa !5
  %134 = load float, ptr %63, align 4, !tbaa !5
  %135 = load float, ptr %64, align 4, !tbaa !5
  %136 = load float, ptr %65, align 4, !tbaa !5
  store float %136, ptr %90, align 4, !tbaa !5
  store float %135, ptr %91, align 4, !tbaa !5
  store float %134, ptr %92, align 4, !tbaa !5
  store float %133, ptr %93, align 4, !tbaa !5
  store float %132, ptr %94, align 4, !tbaa !5
  store float %131, ptr %95, align 4, !tbaa !5
  store float %130, ptr %96, align 4, !tbaa !5
  store float %129, ptr %97, align 4, !tbaa !5
  store float %128, ptr %98, align 4, !tbaa !5
  store float %127, ptr %99, align 4, !tbaa !5
  store float %126, ptr %100, align 4, !tbaa !5
  store float %125, ptr %101, align 4, !tbaa !5
  store float %124, ptr %102, align 4, !tbaa !5
  store float %123, ptr %103, align 4, !tbaa !5
  store float %122, ptr %104, align 4, !tbaa !5
  store float %121, ptr %105, align 4, !tbaa !5
  tail call void @llvm.nvvm.barrier0()
  %137 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %107
  %138 = load float, ptr %137, align 4, !tbaa !5
  %139 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %109
  %140 = load float, ptr %139, align 4, !tbaa !5
  %141 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %111
  %142 = load float, ptr %141, align 4, !tbaa !5
  %143 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %112
  %144 = load float, ptr %143, align 4, !tbaa !5
  %145 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %115
  %146 = load float, ptr %145, align 4, !tbaa !5
  %147 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %117
  %148 = load float, ptr %147, align 4, !tbaa !5
  %149 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %119
  %150 = load float, ptr %149, align 4, !tbaa !5
  %151 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %120
  %152 = load float, ptr %151, align 4, !tbaa !5
  %153 = tail call float @llvm.fma.f32(float %138, float %146, float 0.000000e+00)
  %154 = tail call float @llvm.fma.f32(float %138, float %148, float 0.000000e+00)
  %155 = tail call float @llvm.fma.f32(float %138, float %150, float 0.000000e+00)
  %156 = tail call float @llvm.fma.f32(float %138, float %152, float 0.000000e+00)
  %157 = tail call float @llvm.fma.f32(float %140, float %146, float 0.000000e+00)
  %158 = tail call float @llvm.fma.f32(float %140, float %148, float 0.000000e+00)
  %159 = tail call float @llvm.fma.f32(float %140, float %150, float 0.000000e+00)
  %160 = tail call float @llvm.fma.f32(float %140, float %152, float 0.000000e+00)
  %161 = tail call float @llvm.fma.f32(float %142, float %146, float 0.000000e+00)
  %162 = tail call float @llvm.fma.f32(float %142, float %148, float 0.000000e+00)
  %163 = tail call float @llvm.fma.f32(float %142, float %150, float 0.000000e+00)
  %164 = tail call float @llvm.fma.f32(float %142, float %152, float 0.000000e+00)
  %165 = tail call float @llvm.fma.f32(float %144, float %146, float 0.000000e+00)
  %166 = tail call float @llvm.fma.f32(float %144, float %148, float 0.000000e+00)
  %167 = tail call float @llvm.fma.f32(float %144, float %150, float 0.000000e+00)
  %168 = tail call float @llvm.fma.f32(float %144, float %152, float 0.000000e+00)
  %169 = add nuw nsw i64 %107, 1
  %170 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %169
  %171 = load float, ptr %170, align 4, !tbaa !5
  %172 = add nuw nsw i64 %109, 1
  %173 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %172
  %174 = load float, ptr %173, align 4, !tbaa !5
  %175 = add nuw nsw i64 %111, 1
  %176 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %175
  %177 = load float, ptr %176, align 4, !tbaa !5
  %178 = add nuw nsw i64 %112, 1
  %179 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input2 to ptr), i64 0, i64 %178
  %180 = load float, ptr %179, align 4, !tbaa !5
  %181 = add nuw nsw i64 %115, 1
  %182 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %181
  %183 = load float, ptr %182, align 4, !tbaa !5
  %184 = add nuw nsw i64 %117, 1
  %185 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %184
  %186 = load float, ptr %185, align 4, !tbaa !5
  %187 = add nuw nsw i64 %119, 1
  %188 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %187
  %189 = load float, ptr %188, align 4, !tbaa !5
  %190 = add nuw nsw i64 %120, 1
  %191 = getelementptr inbounds [2112 x float], ptr addrspacecast (ptr addrspace(3) @_ZZ16torchlean_kernelE6input3 to ptr), i64 0, i64 %190
  %192 = load float, ptr %191, align 4, !tbaa !5
  %193 = tail call float @llvm.fma.f32(float %171, float %183, float %153)
  %194 = tail call float @llvm.fma.f32(float %171, float %186, float %154)
  %195 = tail call float @llvm.fma.f32(float %171, float %189, float %155)
  %196 = tail call float @llvm.fma.f32(float %171, float %192, float %156)
  %197 = tail call float @llvm.fma.f32(float %174, float %183, float %157)
  %198 = tail call float @llvm.fma.f32(float %174, float %186, float %158)
  %199 = tail call float @llvm.fma.f32(float %174, float %189, float %159)
  %200 = tail call float @llvm.fma.f32(float %174, float %192, float %160)
  %201 = tail call float @llvm.fma.f32(float %177, float %183, float %161)
  %202 = tail call float @llvm.fma.f32(float %177, float %186, float %162)
  %203 = tail call float @llvm.fma.f32(float %177, float %189, float %163)
  %204 = tail call float @llvm.fma.f32(float %177, float %192, float %164)
  %205 = tail call float @llvm.fma.f32(float %180, float %183, float %165)
  %206 = tail call float @llvm.fma.f32(float %180, float %186, float %166)
  %207 = tail call float @llvm.fma.f32(float %180, float %189, float %167)
  %208 = tail call float @llvm.fma.f32(float %180, float %192, float %168)
  tail call void @llvm.nvvm.barrier0()
  %209 = shl nuw nsw i64 %15, 4
  %210 = and i64 %209, -4096
  %211 = shl nuw nsw i64 %15, 2
  %212 = and i64 %211, 960
  %213 = or i64 %210, %212
  %214 = or i64 %213, %113
  %215 = or i64 %213, %118
  %216 = or i64 %213, %116
  %217 = or i64 %213, %114
  %218 = or i64 %213, 1024
  %219 = or i64 %218, %113
  %220 = or i64 %218, %118
  %221 = or i64 %218, %116
  %222 = or i64 %218, %114
  %223 = or i64 %213, 2048
  %224 = or i64 %223, %113
  %225 = or i64 %223, %118
  %226 = or i64 %223, %116
  %227 = or i64 %223, %114
  %228 = or i64 %213, 3072
  %229 = or i64 %228, %113
  %230 = or i64 %228, %118
  %231 = or i64 %228, %116
  %232 = or i64 %228, %114
  %233 = getelementptr inbounds float, ptr %4, i64 %214
  store float %208, ptr %233, align 4, !tbaa !5
  %234 = getelementptr inbounds float, ptr %4, i64 %215
  store float %207, ptr %234, align 4, !tbaa !5
  %235 = getelementptr inbounds float, ptr %4, i64 %216
  store float %206, ptr %235, align 4, !tbaa !5
  %236 = getelementptr inbounds float, ptr %4, i64 %217
  store float %205, ptr %236, align 4, !tbaa !5
  %237 = getelementptr inbounds float, ptr %4, i64 %219
  store float %204, ptr %237, align 4, !tbaa !5
  %238 = getelementptr inbounds float, ptr %4, i64 %220
  store float %203, ptr %238, align 4, !tbaa !5
  %239 = getelementptr inbounds float, ptr %4, i64 %221
  store float %202, ptr %239, align 4, !tbaa !5
  %240 = getelementptr inbounds float, ptr %4, i64 %222
  store float %201, ptr %240, align 4, !tbaa !5
  %241 = getelementptr inbounds float, ptr %4, i64 %224
  store float %200, ptr %241, align 4, !tbaa !5
  %242 = getelementptr inbounds float, ptr %4, i64 %225
  store float %199, ptr %242, align 4, !tbaa !5
  %243 = getelementptr inbounds float, ptr %4, i64 %226
  store float %198, ptr %243, align 4, !tbaa !5
  %244 = getelementptr inbounds float, ptr %4, i64 %227
  store float %197, ptr %244, align 4, !tbaa !5
  %245 = getelementptr inbounds float, ptr %4, i64 %229
  store float %196, ptr %245, align 4, !tbaa !5
  %246 = getelementptr inbounds float, ptr %4, i64 %230
  store float %195, ptr %246, align 4, !tbaa !5
  %247 = getelementptr inbounds float, ptr %4, i64 %231
  store float %194, ptr %247, align 4, !tbaa !5
  %248 = getelementptr inbounds float, ptr %4, i64 %232
  store float %193, ptr %248, align 4, !tbaa !5
  br label %249

249:                                              ; preds = %19, %7, %25
  ret void
}

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier0() #1

; Function Attrs: mustprogress nocallback nofree nosync nounwind readnone speculatable willreturn
declare i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #2

; Function Attrs: mustprogress nocallback nofree nosync nounwind readnone speculatable willreturn
declare i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #2

; Function Attrs: mustprogress nocallback nofree nosync nounwind readnone speculatable willreturn
declare i32 @llvm.nvvm.read.ptx.sreg.tid.x() #2

; Function Attrs: nocallback nofree nosync nounwind readnone speculatable willreturn
declare float @llvm.fma.f32(float, float, float) #3

attributes #0 = { convergent mustprogress norecurse nounwind "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="sm_80" "target-features"="+ptx75,+sm_80" }
attributes #1 = { convergent nocallback nounwind }
attributes #2 = { mustprogress nocallback nofree nosync nounwind readnone speculatable willreturn }
attributes #3 = { nocallback nofree nosync nounwind readnone speculatable willreturn }

!nvvm.annotations = !{!0}
!llvm.module.flags = !{!1, !2, !3}
!llvm.ident = !{!4}

!0 = !{ptr @torchlean_kernel, !"kernel", i32 1}
!1 = !{i32 1, !"wchar_size", i32 4}
!2 = !{i32 4, !"nvvm-reflect-ftz", i32 0}
!3 = !{i32 7, !"frame-pointer", i32 2}
!4 = !{!"clang version 15.0.7 (AWS 15.0.7-3.amzn2023.0.4)"}
!5 = !{!6, !6, i64 0}
!6 = !{!"float", !7, i64 0}
!7 = !{!"omnipotent char", !8, i64 0}
!8 = !{!"Simple C++ TBAA"}
