target datalayout = "e-p6:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64" define ptx_kernel void @k() {
  %1 = udiv i32 1, 0
  ret void
}
