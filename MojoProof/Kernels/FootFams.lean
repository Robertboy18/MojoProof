import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.Vmul
import MojoProof.Kernels.Vsub

/-!
# Footprint families of vector_multiply and vector_subtraction

`mojo_foot` (MojoProof/Kernels/FootCmd.lean) at two corpus kernels, one line each, each at its
one IR file and format (`f32`):

* `vmul_safe`: vector_multiply, tests/corpus/vmul/ (IR 227fc544, `Kernels.vmul.prog`);
* `vsub_safe`: vector_subtraction, tests/corpus/vsub/ (IR a0b4d9d2, `Kernels.vsub.prog`).

Each is `Kernel.Safe` for the observation of the blocks at every launch of its footprint's launch
test (`hL`: one-dimensional and valid), every arguments and memory of its caller's side
(`hP`, `Kernel.Foot.Pre`) and every admission, with no premise `hsh` (the programs have no
globals). Each says nothing of the bytes the kernel stores. Neither is vacuous: `mojo_foot` adds
the witnesses `vmul_safe.wit` and `vsub_safe.wit`, the launch test and `Kernel.Foot.Pre` by
`decide +kernel` at one thread (`launch2 1 1 1 1`: neither kernel has `"nvvm.reqntid"`), three
empty buffers (`Witness.mem`, the inputs read-only) and the count 0. Next to `vmul.family` and
`vsub.family` (MojoProof/Kernels/Formats.lean: `Kernel.Sound` at every float format, at the
caller's memories of `Map2.Pre`, with the arguments `vadd.args a b out n` and the admission of
every address choice at one oracle, the output's bytes `Elem.Out`), a family here holds at every
admission and at the arguments and memories of `Kernel.Foot.Pre`, which `Map2.Pre` does not name;
neither is derived from the other here (their premises on the memory differ). Neither kernel is a
Modular function: their sources are this repository's (tests/corpus/MANIFEST.tsv).
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

mojo_foot vmul_safe := Kernels.vmul.prog Kernels.vmul.fn_0

mojo_foot vsub_safe := Kernels.vsub.prog Kernels.vsub.fn_0

end MojoProof.Kernels
