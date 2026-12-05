; ModuleID = 'test_repeat_interleave_gpu.mojo'
source_filename = "test_repeat_interleave_gpu.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: norecurse
define dso_local ptx_kernel void @repeat_interleave_emit_float32_256_038f86d8(ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %0, ptr noundef nonnull readonly byval({ ptr, { { {} }, { {} } } }) %1, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) %2, i64 noundef %3, i64 noundef %4, i64 noundef %5, i64 noundef %6) #0 {
  %8 = load { ptr, { { i64 }, { {} } } }, ptr %2, align 8
  %9 = load { ptr, { { {} }, { {} } } }, ptr %1, align 8
  %10 = load { ptr, { { {} }, { {} } } }, ptr %0, align 8
  %11 = extractvalue { ptr, { { {} }, { {} } } } %10, 0
  %12 = extractvalue { ptr, { { {} }, { {} } } } %9, 0
  %13 = extractvalue { ptr, { { i64 }, { {} } } } %8, 0
  %14 = icmp slt i64 %4, 0
  %15 = icmp eq i64 %4, 0
  %16 = select i1 %15, i64 1, i64 %4
  %17 = mul i64 %6, %4
  %18 = icmp eq i64 %17, 0
  %19 = select i1 %18, i64 1, i64 %17
  %20 = icmp slt i64 %6, 0
  %21 = icmp eq i64 %6, 0
  %22 = select i1 %21, i64 1, i64 %6
  %23 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %24 = zext i32 %23 to i64
  %25 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %26 = zext i32 %25 to i64
  %27 = mul i64 %26, 256
  %28 = add i64 %27, %24
  %29 = getelementptr inbounds float, ptr %12, i64 %28
  %30 = icmp slt i64 %28, 0
  %31 = xor i1 %20, %30
  %32 = mul i64 %5, %4
  %33 = mul i64 %32, %6
  %34 = icmp sge i64 %28, %33
  br i1 %34, label %35, label %36

35:                                               ; preds = %7
  br label %80

36:                                               ; preds = %7
  %37 = sdiv i64 %28, %22
  %38 = mul i64 %37, %6
  %39 = sub i64 %28, %38
  %40 = icmp ne i64 %39, 0
  %41 = and i1 %31, %40
  %42 = select i1 %41, i64 %6, i64 0
  %43 = add i64 %39, %42
  %44 = select i1 %21, i64 0, i64 %43
  %45 = mul i64 %37, %22
  %46 = icmp eq i64 %45, %28
  %47 = xor i64 %28, %22
  %48 = ashr i64 %47, 63
  %49 = select i1 %46, i64 0, i64 %48
  %50 = add i64 %37, %49
  %51 = select i1 %21, i64 0, i64 %50
  %52 = sdiv i64 %51, %16
  %53 = mul i64 %52, %4
  %54 = sub i64 %51, %53
  %55 = icmp slt i64 %51, 0
  %56 = xor i1 %14, %55
  %57 = icmp ne i64 %54, 0
  %58 = and i1 %56, %57
  %59 = select i1 %58, i64 %4, i64 0
  %60 = add i64 %54, %59
  %61 = select i1 %15, i64 0, i64 %60
  %62 = sdiv i64 %28, %19
  %63 = mul i64 %62, %19
  %64 = icmp eq i64 %63, %28
  %65 = xor i64 %28, %19
  %66 = ashr i64 %65, 63
  %67 = select i1 %64, i64 0, i64 %66
  %68 = add i64 %62, %67
  %69 = select i1 %18, i64 0, i64 %68
  %70 = getelementptr inbounds i32, ptr %13, i64 %61
  %71 = load i32, ptr %70, align 4, !invariant.load !1
  %72 = sext i32 %71 to i64
  %73 = mul i64 %69, %3
  %74 = mul i64 %73, %6
  %75 = mul i64 %72, %6
  %76 = add i64 %74, %75
  %77 = add i64 %76, %44
  %78 = getelementptr inbounds float, ptr %11, i64 %77
  %79 = load float, ptr %78, align 4, !invariant.load !1
  store float %79, ptr %29, align 4
  br label %80

80:                                               ; preds = %36, %35
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

attributes #0 = { norecurse "nvvm.maxntid"="256" "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{}
