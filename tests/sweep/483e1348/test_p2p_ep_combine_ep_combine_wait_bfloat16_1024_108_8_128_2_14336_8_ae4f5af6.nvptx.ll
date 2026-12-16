; ModuleID = 'test_p2p_ep_combine.mojo'
source_filename = "test_p2p_ep_combine.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @ep_combine_wait_bfloat16_1024_108_8_128_2_14336_8_ae4f5af6(i32 noundef %0, ptr noundef %1, ptr noundef %2, ptr noundef %3, i32 noundef %4, ptr noundef nonnull readonly byval({ ptr, { { i64, {}, {} }, { {}, {}, {} } } }) %5) #0 {
  %7 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %8 = zext i32 %7 to i64
  %9 = call i32 @llvm.nvvm.read.ptx.sreg.laneid()
  %10 = sext i32 %9 to i64
  %11 = call i32 @llvm.nvvm.read.ptx.sreg.nctaid.x()
  %12 = sext i32 %11 to i64
  %13 = sext i32 %0 to i64
  %14 = getelementptr inbounds i64, ptr %2, i64 %8
  %15 = mul i64 %10, 8
  %16 = mul i64 %10, 16
  %17 = icmp eq i64 %8, 0
  %18 = mul i64 %13, 28
  %19 = icmp slt i64 %8, 128
  %20 = sub i64 %12, 1
  %21 = mul i64 %20, 32
  %22 = icmp eq i64 %21, 0
  %23 = select i1 %22, i64 1, i64 %21
  %24 = icmp sgt i64 %23, 0
  %25 = icmp slt i64 %23, 0
  %26 = select i1 %22, i64 0, i64 %18
  %27 = icmp slt i64 %8, %20
  %28 = getelementptr inbounds i32, ptr %3, i32 1297
  %29 = getelementptr inbounds i32, ptr %28, i64 %8
  %30 = getelementptr inbounds i32, ptr %3, i32 1296
  %31 = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %32 = zext i32 %31 to i64
  %33 = sub i64 %32, 1
  %34 = getelementptr inbounds i32, ptr %30, i64 %32
  %35 = icmp slt i64 %32, 1
  br i1 %35, label %36, label %50

36:                                               ; preds = %6
  br i1 %19, label %37, label %45

37:                                               ; preds = %36
  %38 = load volatile i64, ptr %14, align 8
  br label %39

39:                                               ; preds = %42, %37
  %40 = phi i64 [ %38, %37 ], [ %43, %42 ]
  %41 = icmp eq i64 %40, -1
  br i1 %41, label %42, label %44

42:                                               ; preds = %39
  %43 = load volatile i64, ptr %14, align 8
  br label %39

44:                                               ; preds = %39
  fence acquire
  store i64 -1, ptr %14, align 8
  br label %46

45:                                               ; preds = %36
  br label %46

46:                                               ; preds = %45, %44
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  br i1 %27, label %47, label %48

47:                                               ; preds = %46
  store atomic i32 1024, ptr %29 syncscope("device") release, align 4
  br label %49

48:                                               ; preds = %46
  br label %49

49:                                               ; preds = %48, %47
  br label %186

50:                                               ; preds = %6
  br i1 %17, label %51, label %60

51:                                               ; preds = %50
  %52 = load volatile i32, ptr %34, align 4
  br label %53

53:                                               ; preds = %57, %51
  %54 = phi i32 [ %52, %51 ], [ %58, %57 ]
  %55 = icmp eq i32 %54, 1024
  %56 = xor i1 %55, true
  br i1 %56, label %57, label %59

57:                                               ; preds = %53
  %58 = load volatile i32, ptr %34, align 4
  br label %53

59:                                               ; preds = %53
  fence syncscope("device") acquire
  store i32 0, ptr %34, align 4
  br label %61

60:                                               ; preds = %50
  br label %61

61:                                               ; preds = %60, %59
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %62 = udiv i64 %8, 32
  %63 = mul i64 %62, %20
  %64 = add i64 %33, %63
  %65 = select i1 %22, i64 0, i64 %64
  br label %66

66:                                               ; preds = %92, %61
  %67 = phi i64 [ %65, %61 ], [ %89, %92 ]
  %68 = phi i64 [ 0, %61 ], [ %90, %92 ]
  %69 = icmp sge i64 %26, %67
  %70 = icmp sge i64 %67, %26
  %71 = add i64 %67, %23
  %72 = icmp slt i64 %71, %67
  %73 = xor i1 %72, %25
  %74 = select i1 %73, i64 1, i64 0
  %75 = icmp eq i64 %68, 0
  %76 = xor i1 %75, true
  %77 = or i1 %76, %69
  %78 = or i1 %76, %70
  br i1 %24, label %79, label %83

79:                                               ; preds = %66
  br i1 %78, label %80, label %81

80:                                               ; preds = %79
  br label %86

81:                                               ; preds = %79
  br label %85

82:                                               ; preds = %83
  br label %85

83:                                               ; preds = %66
  br i1 %77, label %84, label %82

84:                                               ; preds = %83
  br label %86

85:                                               ; preds = %82, %81
  br label %86

86:                                               ; preds = %85, %84, %80
  %87 = phi i1 [ true, %80 ], [ true, %84 ], [ false, %85 ]
  %88 = phi i64 [ undef, %80 ], [ undef, %84 ], [ %67, %85 ]
  %89 = phi i64 [ %67, %80 ], [ %67, %84 ], [ %71, %85 ]
  %90 = phi i64 [ %68, %80 ], [ %68, %84 ], [ %74, %85 ]
  br i1 %87, label %91, label %92

91:                                               ; preds = %86
  br label %186

92:                                               ; preds = %86
  %93 = udiv i64 %88, 28
  %94 = urem i64 %88, 28
  %95 = mul i64 %94, 512
  %96 = mul i64 %93, 114688
  %97 = add i64 %96, %95
  %98 = getelementptr inbounds i8, ptr %1, i64 %97
  %99 = getelementptr inbounds i8, ptr %98, i64 %16
  %100 = load <16 x i8>, ptr %99, align 16
  %101 = bitcast <16 x i8> %100 to <8 x bfloat>
  %102 = mul i64 %94, 256
  %103 = add i64 %102, %15
  %104 = load { ptr, { { i64, {}, {} }, { {}, {}, {} } } }, ptr %5, align 8
  %105 = extractvalue { ptr, { { i64, {}, {} }, { {}, {}, {} } } } %104, 0
  %106 = mul i64 %93, 57344
  %107 = add i64 %106, %103
  %108 = getelementptr inbounds bfloat, ptr %105, i64 %107
  store <8 x bfloat> %101, ptr %108, align 16
  %109 = add i64 %96, 14336
  %110 = add i64 %109, %95
  %111 = getelementptr inbounds i8, ptr %1, i64 %110
  %112 = getelementptr inbounds i8, ptr %111, i64 %16
  %113 = load <16 x i8>, ptr %112, align 16
  %114 = bitcast <16 x i8> %113 to <8 x bfloat>
  %115 = load { ptr, { { i64, {}, {} }, { {}, {}, {} } } }, ptr %5, align 8
  %116 = extractvalue { ptr, { { i64, {}, {} }, { {}, {}, {} } } } %115, 0
  %117 = add i64 %106, 7168
  %118 = add i64 %117, %103
  %119 = getelementptr inbounds bfloat, ptr %116, i64 %118
  store <8 x bfloat> %114, ptr %119, align 16
  %120 = add i64 %96, 28672
  %121 = add i64 %120, %95
  %122 = getelementptr inbounds i8, ptr %1, i64 %121
  %123 = getelementptr inbounds i8, ptr %122, i64 %16
  %124 = load <16 x i8>, ptr %123, align 16
  %125 = bitcast <16 x i8> %124 to <8 x bfloat>
  %126 = load { ptr, { { i64, {}, {} }, { {}, {}, {} } } }, ptr %5, align 8
  %127 = extractvalue { ptr, { { i64, {}, {} }, { {}, {}, {} } } } %126, 0
  %128 = add i64 %106, 14336
  %129 = add i64 %128, %103
  %130 = getelementptr inbounds bfloat, ptr %127, i64 %129
  store <8 x bfloat> %125, ptr %130, align 16
  %131 = add i64 %96, 43008
  %132 = add i64 %131, %95
  %133 = getelementptr inbounds i8, ptr %1, i64 %132
  %134 = getelementptr inbounds i8, ptr %133, i64 %16
  %135 = load <16 x i8>, ptr %134, align 16
  %136 = bitcast <16 x i8> %135 to <8 x bfloat>
  %137 = load { ptr, { { i64, {}, {} }, { {}, {}, {} } } }, ptr %5, align 8
  %138 = extractvalue { ptr, { { i64, {}, {} }, { {}, {}, {} } } } %137, 0
  %139 = add i64 %106, 21504
  %140 = add i64 %139, %103
  %141 = getelementptr inbounds bfloat, ptr %138, i64 %140
  store <8 x bfloat> %136, ptr %141, align 16
  %142 = add i64 %96, 57344
  %143 = add i64 %142, %95
  %144 = getelementptr inbounds i8, ptr %1, i64 %143
  %145 = getelementptr inbounds i8, ptr %144, i64 %16
  %146 = load <16 x i8>, ptr %145, align 16
  %147 = bitcast <16 x i8> %146 to <8 x bfloat>
  %148 = load { ptr, { { i64, {}, {} }, { {}, {}, {} } } }, ptr %5, align 8
  %149 = extractvalue { ptr, { { i64, {}, {} }, { {}, {}, {} } } } %148, 0
  %150 = add i64 %106, 28672
  %151 = add i64 %150, %103
  %152 = getelementptr inbounds bfloat, ptr %149, i64 %151
  store <8 x bfloat> %147, ptr %152, align 16
  %153 = add i64 %96, 71680
  %154 = add i64 %153, %95
  %155 = getelementptr inbounds i8, ptr %1, i64 %154
  %156 = getelementptr inbounds i8, ptr %155, i64 %16
  %157 = load <16 x i8>, ptr %156, align 16
  %158 = bitcast <16 x i8> %157 to <8 x bfloat>
  %159 = load { ptr, { { i64, {}, {} }, { {}, {}, {} } } }, ptr %5, align 8
  %160 = extractvalue { ptr, { { i64, {}, {} }, { {}, {}, {} } } } %159, 0
  %161 = add i64 %106, 35840
  %162 = add i64 %161, %103
  %163 = getelementptr inbounds bfloat, ptr %160, i64 %162
  store <8 x bfloat> %158, ptr %163, align 16
  %164 = add i64 %96, 86016
  %165 = add i64 %164, %95
  %166 = getelementptr inbounds i8, ptr %1, i64 %165
  %167 = getelementptr inbounds i8, ptr %166, i64 %16
  %168 = load <16 x i8>, ptr %167, align 16
  %169 = bitcast <16 x i8> %168 to <8 x bfloat>
  %170 = load { ptr, { { i64, {}, {} }, { {}, {}, {} } } }, ptr %5, align 8
  %171 = extractvalue { ptr, { { i64, {}, {} }, { {}, {}, {} } } } %170, 0
  %172 = add i64 %106, 43008
  %173 = add i64 %172, %103
  %174 = getelementptr inbounds bfloat, ptr %171, i64 %173
  store <8 x bfloat> %169, ptr %174, align 16
  %175 = add i64 %96, 100352
  %176 = add i64 %175, %95
  %177 = getelementptr inbounds i8, ptr %1, i64 %176
  %178 = getelementptr inbounds i8, ptr %177, i64 %16
  %179 = load <16 x i8>, ptr %178, align 16
  %180 = bitcast <16 x i8> %179 to <8 x bfloat>
  %181 = load { ptr, { { i64, {}, {} }, { {}, {}, {} } } }, ptr %5, align 8
  %182 = extractvalue { ptr, { { i64, {}, {} }, { {}, {}, {} } } } %181, 0
  %183 = add i64 %106, 50176
  %184 = add i64 %183, %103
  %185 = getelementptr inbounds bfloat, ptr %182, i64 %184
  store <8 x bfloat> %180, ptr %185, align 16
  br label %66

186:                                              ; preds = %91, %49
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 32) i32 @llvm.nvvm.read.ptx.sreg.laneid() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 1, -2147483648) i32 @llvm.nvvm.read.ptx.sreg.nctaid.x() #1

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #2

attributes #0 = { convergent norecurse "nvvm.maxntid"="1024" "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #2 = { convergent nocallback nounwind }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
