; ModuleID = 'test_indexer_candidates.mojo'
source_filename = "test_indexer_candidates.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: norecurse
define dso_local ptx_kernel void @indexer_remap_b8_048677ff(ptr noundef %0, ptr noundef %1, ptr noundef %2, ptr noundef %3, i32 noundef %4, i32 noundef %5, i32 noundef %6, i32 noundef %7, i32 noundef %8, i32 noundef %9) #0 {
  %11 = sext i32 %7 to i64
  %12 = sext i32 %8 to i64
  %13 = sext i32 %9 to i64
  %14 = sext i32 %6 to i64
  %15 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.y()
  %16 = zext i32 %15 to i64
  %17 = mul i64 %16, %11
  %18 = mul i64 %16, %12
  %19 = getelementptr inbounds i32, ptr %2, i64 %18
  %20 = mul i64 %16, %13
  %21 = mul i64 %16, %14
  %22 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %23 = zext i32 %22 to i64
  %24 = mul i64 %23, 128
  %25 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %26 = zext i32 %25 to i64
  %27 = add i64 %24, %26
  %28 = add i64 %20, %27
  %29 = getelementptr inbounds i32, ptr %3, i64 %28
  %30 = add i64 %21, %27
  %31 = getelementptr inbounds i32, ptr %0, i64 %30
  %32 = sext i32 %4 to i64
  %33 = icmp slt i64 %27, %32
  br i1 %33, label %34, label %71

34:                                               ; preds = %10
  %35 = load i32, ptr %31, align 4
  %36 = icmp slt i32 %35, 0
  %37 = icmp sge i32 %35, 0
  %38 = icmp slt i32 %35, %5
  %39 = select i1 %37, i1 %38, i1 false
  br i1 %39, label %40, label %68

40:                                               ; preds = %34
  %41 = load i32, ptr %19, align 4
  %42 = sdiv i32 %41, 8
  %43 = mul i32 %42, 8
  %44 = icmp eq i32 %43, %41
  %45 = xor i32 %41, 8
  %46 = ashr i32 %45, 31
  %47 = select i1 %44, i32 0, i32 %46
  %48 = add i32 %42, %47
  %49 = sdiv i32 %35, 8
  %50 = mul i32 %49, 8
  %51 = icmp eq i32 %50, %35
  %52 = xor i32 %35, 8
  %53 = ashr i32 %52, 31
  %54 = select i1 %51, i32 0, i32 %53
  %55 = add i32 %49, %54
  %56 = sext i32 %55 to i64
  %57 = add i64 %17, %56
  %58 = getelementptr inbounds i32, ptr %1, i64 %57
  %59 = load i32, ptr %58, align 4
  %60 = sub i32 %59, %48
  %61 = mul i32 %60, 8
  %62 = sub i32 %35, %50
  %63 = icmp ne i32 %62, 0
  %64 = and i1 %36, %63
  %65 = select i1 %64, i32 8, i32 0
  %66 = add i32 %62, %65
  %67 = add i32 %61, %66
  br label %69

68:                                               ; preds = %34
  br label %69

69:                                               ; preds = %68, %40
  %70 = phi i32 [ -1, %68 ], [ %67, %40 ]
  store i32 %70, ptr %29, align 4
  br label %72

71:                                               ; preds = %10
  br label %72

72:                                               ; preds = %71, %69
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 65535) i32 @llvm.nvvm.read.ptx.sreg.ctaid.y() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

attributes #0 = { norecurse "nvvm.maxntid"="128" "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
