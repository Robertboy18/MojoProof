; ModuleID = 'bulk_g2s.mojo'
source_filename = "bulk_g2s.mojo"
target datalayout = "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64"
target triple = "nvptx64-nvidia-cuda"

@bulk_g2s_kernel_bulk_g2s_LITImm6A6AcB_a9af1a069ff9c41b._global_alloc_0._gpu_shared_mem = internal addrspace(3) global [4 x float] undef, align 4
@bulk_g2s_kernel_bulk_g2s_LITImm6A6AcB_a9af1a069ff9c41b._global_alloc_1._gpu_shared_mem = internal addrspace(3) global [1 x i64] undef, align 8

; Function Attrs: convergent norecurse
define dso_local ptx_kernel void @bulk_g2s_kernel_bulk_g2s_LITImm6A6AcB_a9af1a069ff9c41b(ptr noundef %0, ptr noundef %1) #0 {
  %3 = addrspacecast ptr %0 to ptr addrspace(1)
  %4 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()
  %5 = zext i32 %4 to i64
  %6 = udiv i64 %5, 32
  %7 = icmp eq i64 %6, 0
  br i1 %7, label %8, label %11

8:                                                ; preds = %2
  %9 = call { i32, i1 } @llvm.nvvm.elect.sync(i32 -1)
  %10 = extractvalue { i32, i1 } %9, 1
  br label %12

11:                                               ; preds = %2
  br label %12

12:                                               ; preds = %11, %8
  %13 = phi i1 [ false, %11 ], [ %10, %8 ]
  br i1 %13, label %14, label %16

14:                                               ; preds = %12
  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) @bulk_g2s_kernel_bulk_g2s_LITImm6A6AcB_a9af1a069ff9c41b._global_alloc_1._gpu_shared_mem, i32 1, /* layout=v0 */ i32 0)
  call void @llvm.nvvm.fence.mbarrier_init.release.cluster()
  %15 = call i64 @llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta(ptr addrspace(3) @bulk_g2s_kernel_bulk_g2s_LITImm6A6AcB_a9af1a069ff9c41b._global_alloc_1._gpu_shared_mem, i32 16)
  call void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3) @bulk_g2s_kernel_bulk_g2s_LITImm6A6AcB_a9af1a069ff9c41b._global_alloc_0._gpu_shared_mem, ptr addrspace(3) @bulk_g2s_kernel_bulk_g2s_LITImm6A6AcB_a9af1a069ff9c41b._global_alloc_1._gpu_shared_mem, ptr addrspace(1) %3, i32 16, i32 0, i32 0, i64 0, i1 false, i1 false, /* flag_valid_pattern=disabled */ i32 0)
  call void asm sideeffect "{\0A            .reg .pred P1;\0A            LAB_WAIT:\0A            mbarrier.try_wait.parity.shared::cta.b64 P1, [$0], $1;\0A            @P1 bra DONE;\0A            bra LAB_WAIT;\0A            DONE:\0A        }", "r,r"(i32 ptrtoint (ptr addrspace(3) @bulk_g2s_kernel_bulk_g2s_LITImm6A6AcB_a9af1a069ff9c41b._global_alloc_1._gpu_shared_mem to i32), i32 0)
  br label %17

16:                                               ; preds = %12
  br label %17

17:                                               ; preds = %16, %14
  call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)
  %18 = getelementptr inbounds float, ptr %1, i64 %5
  %19 = trunc i64 %5 to i32
  %20 = getelementptr inbounds float, ptr addrspace(3) @bulk_g2s_kernel_bulk_g2s_LITImm6A6AcB_a9af1a069ff9c41b._global_alloc_0._gpu_shared_mem, i32 %19
  %21 = load float, ptr addrspace(3) %20, align 4
  store float %21, ptr %18, align 4
  ret void
}

; Function Attrs: nocallback nofree nosync nounwind speculatable willreturn memory(none)
declare noundef range(i32 0, 1024) i32 @llvm.nvvm.read.ptx.sreg.tid.x() #1

; Function Attrs: convergent nocallback nofree nosync nounwind willreturn memory(inaccessiblemem: readwrite)
declare { i32, i1 } @llvm.nvvm.elect.sync(i32) #2

; Function Attrs: convergent nocallback nofree nosync nounwind willreturn
declare void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3), i32, i32 immarg range(i32 0, 2)) #3

; Function Attrs: nocallback nounwind
declare void @llvm.nvvm.fence.mbarrier_init.release.cluster() #4

; Function Attrs: convergent nocallback nounwind
declare i64 @llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta(ptr addrspace(3), i32) #5

; Function Attrs: convergent nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)
declare void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3) writeonly, ptr addrspace(3), ptr addrspace(1) readonly, i32, i32, i32, i64, i1 immarg, i1 immarg, i32 immarg range(i32 0, 6)) #6

; Function Attrs: convergent nocallback nounwind
declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #5

attributes #0 = { convergent norecurse "target-cpu"="sm_100a" "target-features"="+ptx88,+sm_100a" "tune-cpu"="sm_100a" }
attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
attributes #2 = { convergent nocallback nofree nosync nounwind willreturn memory(inaccessiblemem: readwrite) }
attributes #3 = { convergent nocallback nofree nosync nounwind willreturn }
attributes #4 = { nocallback nounwind }
attributes #5 = { convergent nocallback nounwind }
attributes #6 = { convergent nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }

!llvm.module.flags = !{!0}

!0 = !{i32 2, !"Debug Info Version", i32 3}
