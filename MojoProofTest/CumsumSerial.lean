import MojoProofTest.HelpWanted

/-!
# _cumsum_serial_kernel at its test's launches

`k.safe_at` in each namespace below: `Kernel.Safe` (no undefined behaviour, no data race, one
result whatever the schedule) of the kernel `_cumsum_serial_kernel` (max/kernels/src/nn/cumsum.mojo
:867 at modular 483e1348, at `float32`, inclusive, forward, with no carry; the compiled file
tests/sweep/483e1348/test_cumsum_gpu_cumsum_serial_float32_False_False_False_2b853b00.nvptx.ll,
the program `MojoProofTest.HelpWanted.Serial.ir`) at **one launch, its arguments and its
memory**, at the separating address choice `Kernel.SepChoice` and the oracle 0, by `mojo_safe`'s
walk mode (fuel 64) with an `at` clause: the admission is decided by evaluation at that launch.
Each theorem covers that one launch; it says nothing of another launch, other arguments or other
data.

The launches are the ones max/kernels/test/gpu/nn/test_cumsum_gpu.mojo (at 483e1348) makes of
this kernel. `main` (:164) runs `_check_shapes[.float32]` with zero_input False (:167) and True
(:179); `_check_shapes` (:118-:161) calls `_check_modes` (:104-:115) for each shape, whose first
call is `_check[.float32, axis, False, False]` (:112, exclusive and reverse False, integral
values). `_check` (:28-:102) fills an input of `n` elements (zeros when zero_input, :49) and an
output of `n + 64` elements, all NaN (`_GUARD` 64 at :25, the fill at :57-:62), copies the input
(:63), then calls `cumsum`. In cumsum.mojo, `_cumsum_gpu` (:1227) takes num_rows, axis_len
and `stride` of the shape at the axis (`_cumsum_shape`, :218); `_use_row_scan`
(:1207-:1225) is False for these shapes (a stride other than 1, or an axis_len below 128 whose
`_chunk_len` is axis_len); `_chunk_len` (:1157-:1205, `_CUMSUM_MIN_SERIAL_CHUNK` 32 at :119)
gives axis_len, at any SM count, since twice 32 is at least axis_len; so chunk_len == axis_len
(:1269) calls `_enqueue_scan` (:964) with no carry and row_scan False, which launches
this kernel (:1083-:1102) at grid `ceildiv(num_rows * stride * num_chunks, 256)` (num_chunks
`ceildiv(axis_len, chunk_len)` at :991, so 1) and block 256 (`_CUMSUM_SERIAL_BLOCK_SIZE`, :97),
with the output and the input as `[num_rows, axis_len, stride]` tensors, the carry a `[1, 1]`
view of the input (:1268) and chunk_len as the `i32` argument.

* `Zero13`: shape `[13]`, axis 0 (:120): lines `[1, 13, 1]`, grid 1, block 256, argument 13; the
  zero_input run's memory: 77 NaN floats (the word `0x7fc00000`) and 13 zeros. The test's
  geometry and logical zero-input initialization in one modeled allocation (`Kernel.SepChoice`
  places the blocks, the oracle answers 0), not the test's device addresses or buffers.
* `Data13`: shape `[13]` with 13 integers from -4 to 4 chosen here: the launch of the run with
  zero_input False, at other data than the test's (its inputs are `random_float64(-4, 4)`
  rounded, from `seed(0)`, which this library does not reproduce).

Not here: the shapes `[9, 4, 5]` at axis 0 (:132, lines `[1, 9, 20]`, 20 threads, argument 9)
and `[37, 63]` at axis 1 (:121, lines `[37, 63, 1]`, 37 threads), at either run, and every shape
the dispatcher sends to another kernel. Blocks are placed by `Witness.mem` (block 1 the output,
block 2 the input), the address choice is `Kernel.SepChoice`: the test's device addresses are
not read. `#guard_msgs` pins each theorem's axioms.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.HelpWanted

set_option mojo_kernel.share true

namespace MojoProofTest.CumsumSerial

/-- The kernel's three tensor arguments and its `i32` argument at the lines
`[rows, len, stride]`: the output at block 1, the input at block 2, and the carry, a `[1, 1]` view
of the input; the strides are row-major, the last one a compile-time 1. -/
def args (rows len stride : Nat) : List Val :=
  let t (b : Nat) := Val.agg [Witness.ptr b, .agg [.agg [Witness.int 64 rows, Witness.int 64 len,
    Witness.int 64 stride], .agg [Witness.int 64 (len * stride), Witness.int 64 stride, .agg []]]]
  [t 1, t 2, .agg [Witness.ptr 2, .agg [.agg [Witness.int 64 1, Witness.int 64 1],
    .agg [Witness.int 64 1, .agg []]]], Witness.int 32 len]

end MojoProofTest.CumsumSerial

namespace MojoProofTest.CumsumSerial.Zero13

mojo_safe k := Serial.ir.prog Serial.ir.fn_0 walk 64
  at (launch2 1 1 256 1) (args 1 13 1)
    (Witness.mem Serial.ir.prog.layout
      [(4, List.replicate 77 2143289344), (4, List.replicate 13 0)])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProofTest.CumsumSerial.Zero13.k.safe_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms k.safe_at

end MojoProofTest.CumsumSerial.Zero13

namespace MojoProofTest.CumsumSerial.Data13

mojo_safe k := Serial.ir.prog Serial.ir.fn_0 walk 64
  at (launch2 1 1 256 1) (args 1 13 1)
    (Witness.mem Serial.ir.prog.layout [(4, List.replicate 77 2143289344),
      (4, [1065353216, 3221225472, 1073741824, 0, 3212836864, 1082130432, 3229614080, 1077936128,
        1065353216, 0, 3221225472, 1073741824, 3212836864])])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProofTest.CumsumSerial.Data13.k.safe_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms k.safe_at

end MojoProofTest.CumsumSerial.Data13
