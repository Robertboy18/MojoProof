target datalayout = "e-p6:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64" define ptx_kernel void @k(i32 noundef range(i32 0, 2) %0) {
  %2 = add i32 1, 1
  ret void
}
