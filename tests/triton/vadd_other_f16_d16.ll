; ModuleID = 'LLVMDialectModule'
source_filename = "LLVMDialectModule"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"

; Function Attrs: nounwind
define ptx_kernel void @add_other_kernel(ptr addrspace(1) %0, ptr addrspace(1) %1, ptr addrspace(1) %2, i32 %3, ptr addrspace(1) nofree readnone captures(none) %4, ptr addrspace(1) nofree readnone captures(none) %5) local_unnamed_addr #0 {
  %7 = tail call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()
  %8 = shl i32 %7, 8
  %9 = tail call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %10 = shl nuw nsw i32 %9, 3
  %11 = and i32 %10, 248
  %12 = or disjoint i32 %11, %8
  %13 = icmp slt i32 %12, %3
  %14 = sext i32 %12 to i64
  %15 = getelementptr [2 x i8], ptr addrspace(1) %1, i64 %14
  %16 = tail call { i32, i32, i32, i32 } asm sideeffect "mov.u32 $0, 0x0;\0A\09mov.u32 $1, 0x0;\0A\09mov.u32 $2, 0x0;\0A\09mov.u32 $3, 0x0;\0A\09@$5 ld.global.v4.b32 { $0, $1, $2, $3 }, [ $4 + 0 ];", "=r,=r,=r,=r,l,b"(ptr addrspace(1) %15, i1 %13) #2
  %17 = extractvalue { i32, i32, i32, i32 } %16, 0
  %18 = bitcast i32 %17 to <2 x half>
  %19 = extractvalue { i32, i32, i32, i32 } %16, 1
  %20 = bitcast i32 %19 to <2 x half>
  %21 = extractvalue { i32, i32, i32, i32 } %16, 2
  %22 = bitcast i32 %21 to <2 x half>
  %23 = extractvalue { i32, i32, i32, i32 } %16, 3
  %24 = bitcast i32 %23 to <2 x half>
  %25 = getelementptr [2 x i8], ptr addrspace(1) %0, i64 %14
  %26 = tail call { i32, i32, i32, i32 } asm sideeffect "@$9 ld.global.v4.b32 { $0, $1, $2, $3 }, [ $8 + 0 ];", "=r,=r,=r,=r,0,1,2,3,l,b"(i32 %17, i32 %19, i32 %21, i32 %23, ptr addrspace(1) %25, i1 %13) #2
  %27 = extractvalue { i32, i32, i32, i32 } %26, 0
  %28 = bitcast i32 %27 to <2 x half>
  %29 = extractvalue { i32, i32, i32, i32 } %26, 1
  %30 = bitcast i32 %29 to <2 x half>
  %31 = extractvalue { i32, i32, i32, i32 } %26, 2
  %32 = bitcast i32 %31 to <2 x half>
  %33 = extractvalue { i32, i32, i32, i32 } %26, 3
  %34 = bitcast i32 %33 to <2 x half>
  %35 = getelementptr [2 x i8], ptr addrspace(1) %2, i64 %14
  %36 = fadd <2 x half> %18, %28
  %37 = bitcast <2 x half> %36 to i32
  %38 = fadd <2 x half> %20, %30
  %39 = bitcast <2 x half> %38 to i32
  %40 = fadd <2 x half> %22, %32
  %41 = bitcast <2 x half> %40 to i32
  %42 = fadd <2 x half> %24, %34
  %43 = bitcast <2 x half> %42 to i32
  tail call void asm sideeffect "@$5 st.global.v4.b32 [ $4 + 0 ], { $0, $1, $2, $3 };", "r,r,r,r,l,b"(i32 %37, i32 %39, i32 %41, i32 %43, ptr addrspace(1) %35, i1 %13) #2
  ret void
}

; Function Attrs: mustprogress nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 2147483647) i32 @llvm.nvvm.read.ptx.sreg.ctaid.x() #1

; Function Attrs: mustprogress nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

attributes #0 = { nounwind "nvvm.reqntid"="32" }
attributes #1 = { mustprogress nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #2 = { nounwind }

!llvm.module.flags = !{!0, !1}

!0 = !{i32 2, !"Debug Info Version", i32 3}
!1 = !{i32 4, !"nvvm-reflect-ftz", i32 1}
