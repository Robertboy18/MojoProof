from std.sys import size_of

from max.gpu import thread_idx, warp_id
from max.gpu.sync import barrier
from max.gpu.host import DeviceContext
from max.gpu.memory import cp_async_bulk_shared_cluster_global, fence_mbarrier_init
from max.gpu.primitives.cluster import elect_one_sync
from std.memory import unsafe_stack_allocation

from layout.tma_async import SharedMemBarrier


def kernel_bulk_g2s[
    NUM_ELEMS: Int, src_origin: ImmOrigin, dst_origin: MutOrigin
](src: ImmPointer[Float32, src_origin], dst: MutPointer[Float32, dst_origin],):
    comptime BYTES = NUM_ELEMS * size_of[Float32]()

    var smem = unsafe_stack_allocation[
        NUM_ELEMS, Float32, address_space=.SHARED
    ]()
    var mbar = unsafe_stack_allocation[
        1, SharedMemBarrier, address_space=.SHARED
    ]()

    var tid = thread_idx.x

    if warp_id() == 0 and elect_one_sync():
        mbar[].init()
        fence_mbarrier_init()
        mbar[].expect_bytes(Int32(BYTES))
        cp_async_bulk_shared_cluster_global(
            smem, src, Int32(BYTES), mbar[].unsafe_ptr()
        )
        mbar[].wait()

    barrier()
    dst[tid] = smem[tid]


def main() raises:
    with DeviceContext() as ctx:
        var in_dev = ctx.enqueue_create_buffer[.float32](4)
        var out_dev = ctx.enqueue_create_buffer[.float32](4)
        ctx.enqueue_function[
            kernel_bulk_g2s[4, ImmOrigin(origin_of(in_dev)), origin_of(out_dev)]
        ](in_dev, out_dev, grid_dim=(1,), block_dim=(4,))
        ctx.synchronize()
