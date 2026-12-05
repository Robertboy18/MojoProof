; ModuleID = 'test_conv_gpu.mojo'
source_filename = "test_conv_gpu.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: norecurse
define dso_local ptx_kernel void @conv3d_transpose_qrscf_to_nk_bfloat16_4a6ca6ec(ptr noundef nonnull readonly byval({ ptr, { { {}, {}, {}, {}, {} }, { {}, {}, {}, {}, {} } } }) %0, ptr noundef %1) #0 {
  %3 = load { ptr, { { {}, {}, {}, {}, {} }, { {}, {}, {}, {}, {} } } }, ptr %0, align 8
  %4 = extractvalue { ptr, { { {}, {}, {}, {}, {} }, { {}, {}, {}, {}, {} } } } %3, 0
  %5 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %6 = zext i32 %5 to i64
  %7 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %8 = zext i32 %7 to i64
  %9 = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()
  %10 = sext i32 %9 to i64
  %11 = mul i64 %8, %10
  %12 = add i64 %11, %6
  %13 = getelementptr inbounds bfloat, ptr %1, i64 %12
  %14 = icmp sge i64 %12, 221184
  br i1 %14, label %15, label %16

15:                                               ; preds = %2
  br label %41

16:                                               ; preds = %2
  %17 = udiv i64 %12, 576
  %18 = urem i64 %12, 576
  %19 = udiv i64 %18, 192
  %20 = urem i64 %18, 192
  %21 = udiv i64 %20, 192
  %22 = urem i64 %20, 192
  %23 = udiv i64 %22, 192
  %24 = urem i64 %22, 192
  %25 = trunc i64 %19 to i32
  %26 = mul i32 %25, 73728
  %27 = trunc i64 %21 to i32
  %28 = mul i32 %27, 73728
  %29 = add i32 %26, %28
  %30 = trunc i64 %23 to i32
  %31 = mul i32 %30, 73728
  %32 = add i32 %29, %31
  %33 = trunc i64 %24 to i32
  %34 = mul i32 %33, 384
  %35 = add i32 %32, %34
  %36 = trunc i64 %17 to i32
  %37 = add i32 %35, %36
  %38 = sext i32 %37 to i64
  %39 = getelementptr inbounds bfloat, ptr %4, i64 %38
  %40 = load bfloat, ptr %39, align 2, !invariant.load !1
  store bfloat %40, ptr %13, align 2
  br label %41

41:                                               ; preds = %16, %15
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, 1025) i32 @llvm.nvvm.read.ptx.sreg.ntid.x() #1

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
