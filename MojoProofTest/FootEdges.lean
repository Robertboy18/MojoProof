import MojoProofTest.FootWit

/-!
# The witness's and `n.starts`'s edges

* `zeroArrTy n`, `{ptr, [0 x [n x i8]]}`: `zeroNodes`, a construction budget, counts the
  element of an array of no element once (`Layout.zero` builds it before it repeats it no
  times), so at `n = 10 ^ 9` `footWitness` refuses `fnZero (10 ^ 9)`'s witness, naming the
  budget of `2 ^ 16` values, before it builds anything; at `n = 60000` it builds the empty
  array.
* `noBuf0`: `posFam.foot` (MojoProofTest/FootFams.lean) without its buffer of parameter 0:
  `footWitness` gives that parameter's `byval` struct a pointer to block 0, and the other two
  buffers blocks 1 and 2.
* `fnShared`: `fnPos` with a fifth parameter, a plain pointer of address space 3: `footWitness`
  gives it a block of its own after the buffers', global, so the start's argument check fails
  there and `preWhy` names it; `mojo_foot sharedFam` refuses with that reason. (Block 0 would
  not serve: `Kernel.attrsOk` asks a parameter with no `byval` to name blocks of the memory.)
* `fnExtra`: `fnPos` with a fifth parameter, a `byval` buffer struct no path reads:
  `mojo_foot extraFam` accepts it, its struct's pointer at block 0, which `Func.checkArgs`
  (`spaceOk`: the null block passes) and the caller's side (`Kernel.attrsOk` skips a `byval`
  parameter) accept, as `extraFam.wit`'s statement shows.
* `rangeStarts`: `mojo_kernel` at MojoProofTest/FootWit.lean's `rangeK`, whose scalar is
  `noundef range(i32 0, 2)`: refused at `n.starts`, naming the scalar and the two attributes.
  The refusal restores the environment from before the command: none of the declarations the
  run adds before `n.starts` stays (its summary `rangeStarts.b0`, which would be `rangeFam.b0`
  again, and its paths, cover and soundness theorems and arguments), while the cover and
  soundness theorems that `mojo_foot rangeFam` adds are there.
-/

namespace MojoProofTest.FootEdges

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels MojoProofTest.PreDec
open MojoProofTest.FootFams MojoProofTest.FootWit

/-- The type `{ptr, [0 x [n x i8]]}`: a buffer struct whose second field is an array of no element,
the element an array of `n` bytes. -/
def zeroArrTy (n : Nat) : Ty := .struct [.ptr 0, .arr 0 (.arr n (.int 8))]

/-- `fnPos` with its first parameter's `byval` type `zeroArrTy n`. -/
def fnZero (n : Nat) : Func :=
  let p := fnPos.params[0]!
  { fnPos with params := fnPos.params.set 0 { p with attrs := p.attrs.map fun
      | .ty "byval" _ => .ty "byval" (zeroArrTy n) | a => a } }

#guard zeroNodes (zeroArrTy 1000000000) = 1000000004
#guard zeroNodes (zeroArrTy 60000) = 60004

/-- Whether `s` occurs in `e`. -/
def hasText (e s : String) : Bool := (e.splitOn s).length != 1

-- refused before it is built
#guard match footWitness posFam.foot (vaddReq fnPos).layout (fnZero 1000000000) with
  | .error e =>
    hasText e "takes 1000000004 values to build its zero value" &&
      hasText e "more than the witness's construction budget of 2 ^ 16"
  | .ok _ => false

-- within the limit: the empty array
#guard match footWitness posFam.foot (vaddReq fnPos).layout (fnZero 60000) with
  | .ok (args, _, _, _) => args.head? == some (Val.agg [Witness.ptr 1, Val.agg []])
  | .error _ => false

/-- `posFam.foot` without its buffer of parameter 0. -/
def noBuf0 : Kernel.Foot :=
  { posFam.foot with bufs := posFam.foot.bufs.filter (·.param != 0) }

-- parameter 0's struct points to block 0; the other buffers are blocks 1 and 2
#guard match footWitness noBuf0 (vaddReq fnPos).layout fnPos with
  | .ok (args, bufs, _, _) =>
    args.take 3 == [.agg [Witness.ptr 0, .agg [.agg [.agg []], .agg [.agg []]]],
      .agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
      .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]]] && bufs.length == 2
  | .error _ => false

/-- `fnPos` with a fifth parameter, a plain pointer of address space 3. -/
def fnShared : Func :=
  { fnPos with params := fnPos.params ++ [{ ty := .ptr 3, attrs := [], name := none }] }

-- its pointer has block 4, of one read-only byte, and the start's argument check fails there
#guard match footWitness posFam.foot (vaddReq fnShared).layout fnShared with
  | .ok (args, bufs, ro, al) =>
    args[4]? == some (Witness.ptr 4) && bufs.length == 4 && ro.getLast? == some true &&
      (preWhy posFam.foot fnShared (vaddReq fnShared).layout args
        (Witness.mem (vaddReq fnShared).layout bufs ro al)).isSome
  | .error _ => false

/-- The entry check of vector_addition's paths at `fnShared` in `vaddReq fnShared`. By
`decide +kernel`. -/
theorem shared.covers :
    coversEntry (vaddReq fnShared) fnShared Kernels.vadd.paths = true := by
  decide +kernel

/--
error: mojo_foot: the caller's side of the footprint of fnShared fails at the witness: the start's
argument check (Func.checkArgs) faults: unsupported: argument 4 (from 0) of
@vector_addition_vector_addition6A6A_793e5fe36a195e73 names a block of another address space than
its type ptr addrspace(3) (Kernel.Foot.pre?)
-/
#guard_msgs (whitespace := lax) in
mojo_foot sharedFam := (vaddReq fnShared) fnShared

/-- `fnPos` with a fifth parameter, its first parameter's `byval` buffer struct again (unnamed),
which no path reads, so no buffer of the footprint is its. -/
def fnExtra : Func :=
  { fnPos with params := fnPos.params ++ [{ fnPos.params[0]! with name := none }] }

/-- The entry check of vector_addition's paths at `fnExtra` in `vaddReq fnExtra`. By
`decide +kernel`. -/
theorem extra.covers :
    coversEntry (vaddReq fnExtra) fnExtra Kernels.vadd.paths = true := by
  decide +kernel

-- accepted: the fifth parameter's struct points to block 0, which `Func.checkArgs` and the
-- caller's side accept
mojo_foot extraFam := (vaddReq fnExtra) fnExtra

#guard_msgs in
example : extraFam.foot.Pre fnExtra (vaddReq fnExtra).layout
    [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
      .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
      .agg [Witness.ptr 3, .agg [.agg [.agg []], .agg [.agg []]]], Witness.int 32 1,
      .agg [Witness.ptr 0, .agg [.agg [.agg []], .agg [.agg []]]]]
    (Witness.mem (vaddReq fnExtra).layout (List.replicate 3 (1, List.replicate 4 0))
      [true, true, false]) :=
  extraFam.wit.2

/--
error: mojo_kernel: scalar n (parameter a0) is marked noundef range(i32 0, 2), so the start refuses
its words outside the range (a word outside it is poison, which noundef refuses), where
rangeStarts.starts is the start at every word of each scalar (rangeK)
-/
#guard_msgs (whitespace := lax) in
mojo_kernel rangeStarts := rangeP rangeK scalars n := a0

-- the refusal keeps none of the run's declarations, where `rangeFam`'s are there
open Lean Elab Command in
run_cmd do
  let env ← getEnv
  for s in [`covers, `sound_of] do
    unless env.contains (`MojoProofTest.FootWit.rangeFam ++ s) do
      throwError "rangeFam.{s} is not where this test looks"
  for s in [`b0, `paths, `covers, `sound_of, `args, `starts] do
    if env.contains (`MojoProofTest.FootEdges.rangeStarts ++ s) then
      throwError "rangeStarts.{s} stays after the refusal"

end MojoProofTest.FootEdges
