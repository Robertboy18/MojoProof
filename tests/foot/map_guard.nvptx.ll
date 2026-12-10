; Written by hand for MojoProofTest/FootMap.lean, not compiled: every thread loads the i32 word r at
; cell 0 of the map %0 (an explicit i32 getelementptr), computes x = %2 & 1, and reads the float at
; cell x of %1 only when x <u zext r. The index x reads no load; only the guard's right operand does.
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

define dso_local ptx_kernel void @map_guard(ptr addrspace(1) noundef %0, ptr addrspace(1) noundef %1, i64 noundef %2) #0 {
  %4 = getelementptr inbounds i32, ptr addrspace(1) %0, i64 0
  %5 = load i32, ptr addrspace(1) %4, align 4
  %6 = and i64 %2, 1
  %7 = zext i32 %5 to i64
  %8 = icmp ult i64 %6, %7
  br i1 %8, label %9, label %12

9:                                                ; preds = %3
  %10 = getelementptr inbounds float, ptr addrspace(1) %1, i64 %6
  %11 = load float, ptr addrspace(1) %10, align 4
  br label %12

12:                                               ; preds = %9, %3
  ret void
}

attributes #0 = { norecurse "target-cpu"="sm_80" "target-features"="+ptx81,+sm_80" "tune-cpu"="sm_80" }
