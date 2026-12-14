import MojoProof.Kernels.Vadd
import MojoProofTest.SymLoop

/-!
# The derivation of the paths and the loops from the program, refused

`mojo_kernel` derives a kernel's paths and loops from its program by one function, `kernelLoops`
(MojoProof/Sym/KernelCmd.lean), for the loop clause (at the headers the clauses give) and for the
`mat` clause without terms (at the header of `cutPoints`). Its values for the naive kernel are
the hand-written ones (`naive_derived`, MojoProofTest/NaiveSound.lean); here the kernels it
refuses, each refusal before anything is added, with the message pinned (SymLoop's `nest` is no
program's entry: the entry check comes after these checks):

* `two`: `mat` on SymLoop's `cnt2`, two loops in sequence (headers 1 and 4): `mat` derives a
  kernel of one loop.
* `nested`: `mat inv` on SymLoop's `nest`, a loop nested in another (headers 2 and 1, in the
  order of their back edges, as `cutPoints` gives them).
* `noloop`: `mat` on `vector_addition`, whose `cutPoints` is empty.
* `wrong_header`: the loop clause on SymLoop's `cnt` at block 3 (its `ret` block), not at the
  loop's header 1: the derivation meets the loop at block 1 and names both blocks.
* `inner_only`: the loop clause on `nest` at the outer header alone: the derivation meets the
  inner loop, which the clause does not cover.
* No summary, path or chain of these commands is declared (checked on the environment by
  `#eval`).

The loop clause with a tactic that leaves an obligation open is `cnt_open`
(MojoProofTest/KernelCmd.lean) and `cnt2_open` (MojoProofTest/KernelLoop.lean).

Each test covers the kernel named, not every program.
-/

namespace MojoProofTest.MatDerive

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.SymLoop

-- `two`: two loops in sequence under `mat`, refused by the derivation.
/--
error: mojo_kernel: mat derives the paths and the chain of a kernel of one loop; cnt2 has 2 loops, at block %hdr (block 1 of cnt2), block %hdr2 (block 4 of cnt2) (cutPoints), in sequence or nested: give the paths and the chains as terms
-/
#guard_msgs in
mojo_kernel two := cnt2P cnt2 mat

-- `nested`: a nested loop under `mat inv`, refused by the derivation.
/--
error: mojo_kernel: mat derives the paths and the chain of a kernel of one loop; nest has 2 loops, at block %inner (block 2 of nest), block %outer (block 1 of nest) (cutPoints), in sequence or nested: give the paths and the chains as terms
-/
#guard_msgs in
mojo_kernel nested := nestP nest mat inv

-- `noloop`: `mat` on a kernel without a loop, refused by the derivation.
/--
error: mojo_kernel: mat derives the paths and the chain of a kernel of one loop; Kernels.vadd.fn_0 has no loop (cutPoints is empty): give the paths and the chains as terms
-/
#guard_msgs in
mojo_kernel noloop := Kernels.vadd.prog Kernels.vadd.fn_0
  reads a := a0, b := a1
  writes out := a2
  scalars n := a3
  mat

-- `wrong_header`: the loop clause at a block that is not the loop's header.
/--
error: mojo_kernel: loop at block %hdr (block 1 of cnt), not at the loop clause's header block %exit (block 3 of cnt); the clause covers one loop, with no loop in it or after it
-/
#guard_msgs in
mojo_kernel wrong_header := cntP cnt
  loop 3 := (fun _ => True) (fun _ _ _ => True) (fun _ => 0) (fun _ _ => True)

-- `inner_only`: the loop clause at the outer header of a nested loop.
/--
error: mojo_kernel: loop at block %inner (block 2 of nest), not at the loop clause's header block %outer (block 1 of nest); the clause covers one loop, with no loop in it or after it
-/
#guard_msgs in
mojo_kernel inner_only := nestP nest
  loop 1 := (fun _ => True) (fun _ _ _ => True) (fun _ => 0) (fun _ _ => True)

-- A refused command adds nothing: none of these names is declared.
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for c in [`two.b0, `two.paths, `two.seg, `two.chain, `two.chains, `nested.b0, `nested.paths,
      `nested.chains, `noloop.b0, `noloop.paths, `wrong_header.b0, `wrong_header.paths,
      `inner_only.b0, `inner_only.paths] do
    if (← Lean.getEnv).contains (`MojoProofTest.MatDerive ++ c) then
      throwError "{c} is declared"

end MojoProofTest.MatDerive
