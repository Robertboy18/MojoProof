import MojoProof.Kernels.FootFams
import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.Vsub
import MojoProofTest.PreDec
import MojoProofTest.SweepSafe

/-!
# The footprint's route of `mojo_safe … at`

`mojo_safe n := P fn at L args m ch ω hm hf` (MojoProof/Kernels/SafeCmd.lean) with no `walk` and no
`contract`: when `Kernel.footRoute` passes (`Kernel.footOf` gives a footprint `F`, the program
passes `Kernel.progOk`, `F.launch L`, the caller's side `F.pre?` and the shared memory's placement),
the command adds `n.foot`, its equation n.foot_eq, the family `n.fam` and `n.safe_at` as its
instance, and runs no thread; otherwise it runs the admission, unchanged. An earlier footprint
equation and family are reused: `n.foot`, its equation and `n.fam` are then aliases.

* `vaddR`: `vector_addition` at 4 blocks of 256 threads (1,024 threads) on three buffers of 1,024
  floats with the inputs read-only (`MojoProofTest.PreDec.wargs`, `wmem`), at the separating
  choice; the axioms of `vaddR.safe_at` pinned; no `vaddR.apart` or `vaddR.obs` (the route does
  not decide the address check); `vaddR.foot`, its equation and `vaddR.fam` are aliases of
  `vaddF`, `vaddF_of` and `vadd_safe_tree` (MojoProof/Kernels/VaddFoot.lean); `vaddR.fam` at
  another launch of 1,024 threads (`launch2 8 1 128 1`) and at `L23` on `mem5`
  (MojoProofTest/Foot.lean).
* `vaddM`: at `kernel22`'s launch, arguments and memory `mem0` (the inputs read-only) at the
  separating choice: `vaddS.safe_at`'s old statement (`vaddS` now runs on `mem0w`, the inputs
  writable, by the admission). `vaddS.apart`'s and `vaddS.obs`'s old statements at `mem0`, by
  `Kernel.sound_apart` at `Kernels.vadd.covers`.
* `vsubR`: vector_subtraction (MojoProof/Kernels/Vsub.lean) at 2 blocks of 2 threads on three
  buffers of 4 floats, the inputs read-only: `vsubR.foot`, its equation and `vsubR.fam` are
  aliases of `Kernels.vsub_safe.foot`, `Kernels.vsub_safe.foot_eq` and `Kernels.vsub_safe`, which
  `mojo_foot` adds by the same code (MojoProof/Kernels/FootFams.lean; no premise `hsh`: the
  program has no globals, so `sharedFits` holds by `rfl` at every launch), their axioms pinned;
  `vsubR4` at one block of 4 threads reuses them too (aliases).
* `vaddI8`: `vector_addition` at one block of 4 threads with its count an `i8` word
  (`Witness.int 8 4`) at its `i32` parameter: the start's argument check (`Func.checkArgs`)
  refuses it, so `Kernel.Foot.pre?` fails, the route is not taken, and the admission's start
  faults: refused (`#guard_msgs`), nothing added. No `n.safe_at` is added at a launch the
  start refuses (`Kernel.Safe` asks the start to succeed). Its neighbour `vaddI32`, the `i32` word
  (`wargs 4`), takes the route: `vaddI32.fam` is an alias of `vadd_safe_tree`.
* `vaddHm`: an unknown identifier in the `hm` slot (the memory's `Mem.BytesIn`) on the route,
  which the route's theorems do not use: refused (`#guard_msgs`), and nothing added. `vaddHole`:
  a hole, `_`, in that slot: refused (`#guard_msgs`), nothing added; its neighbours are the
  route's commands here, whose `hm` is `Witness.mem_bytesIn _ _`, the holes filled by
  unification.
* `vaddW`: the witness theorem's old statements at 793e5fe3 (MojoProofTest/SweepWitness.lean's
  text before the read-only flags: 2 blocks of 5 threads, three buffers of 10 zero floats, every
  block writable), by the admission (`Kernel.Foot.pre?` fails there): `vaddW.safe_at`,
  `vaddW.apart` and `vaddW.obs`.
* The fallbacks, by the admission: MojoProofTest/SweepSafe.lean's `vaddS` (on `mem0w`
  `Kernel.Foot.pre?` fails), `bitonicT` (its value buffer is read and written, so
  `Kernel.progOk` fails) and `vaddZero` (refused, `#guard_msgs`) have no footprint's names;
  `vector_addition` at one block of 2 × 2 threads (`launch2 1 1 2 2`; `vaddF.launch` asks a
  one-dimensional launch) runs the admission, which refuses it (the two rows of threads store the
  same cells, `#guard_msgs`).

Each covers this one kernel at the launches, arguments and memories named; `vaddR.fam` and
`vsubR.fam` cover every launch, arguments, memory and admission of the footprint.
-/

namespace MojoProofTest.SafeRoute

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels MojoProofTest.Kernel
open MojoProofTest.SymRun MojoProofTest.SweepSafe MojoProofTest.PreDec MojoProofTest.Foot

-- 1,024 threads on 1,024 floats, the inputs read-only: the footprint's route
mojo_safe vaddR := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 4 1 256 1) (wargs 1024) (wmem 1024 [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProofTest.SafeRoute.vaddR.safe_at' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms vaddR.safe_at

/-- The family at every admission, at 8 blocks of 128 threads: `vaddR.fam` with the launch test
evaluated and the caller's side `pre1024_sound`. -/
example : Kernel.Safe Kernels.vadd.prog Kernels.vadd.fn_0 (launch2 8 1 128 1) (wargs 1024)
    (wmem 1024 [true, true, false]) (fun _ _ => True) (fun m => some m.blocks) :=
  vaddR.fam (by decide +kernel) pre1024_sound

/-- The family at `L23` (2 blocks of 3 threads) on `mem5`, the caller's side by
`Kernel.Foot.pre?_sound` and `pre5`'s `closed`. -/
example : Kernel.Safe Kernels.vadd.prog Kernels.vadd.fn_0 L23 (vaddArgs 5) mem5
    (fun _ _ => True) (fun m => some m.blocks) :=
  vaddR.fam (by decide +kernel) (Kernel.Foot.pre?_sound pre5.closed.above (by decide +kernel))

-- `kernel22`'s launch, arguments and memory, at the separating choice
mojo_safe vaddM := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 2 1 2 1) args3 mem0 Kernel.SepChoice ω₀ mem0_bytesIn mem0_free

/-- `vaddS.safe_at`'s old statement (at `mem0`), by the route. -/
example : Kernel.Safe Kernels.vadd.prog Kernels.vadd.fn_0 (launch2 2 1 2 1) args3 mem0
    (fun ch' ω' => ch' = Kernel.SepChoice ∧ ω' = ω₀) (fun m => some m.blocks) :=
  vaddM.safe_at

unseal Array.anyM.loop in
/-- `vaddS.apart`'s old statement (at `mem0`), by `Kernel.sound_apart` with the admission and
the address check decided. -/
example : Kernel.Sound Kernels.vadd.prog Kernels.vadd.fn_0 (launch2 2 1 2 1) args3 mem0
    (fun ch' ω' => ch' = Kernel.SepChoice ∧ ω' = ω₀) (fun m => some m.blocks)
    (Kernel.Apart (fun a => (Kernels.vadd.prog.layout.ptr a).1)) :=
  Kernel.sound_apart (hfn := rfl) Kernels.vadd.covers mem0_bytesIn mem0_free (by decide +kernel)

unseal Array.anyM.loop in
/-- `vaddS.obs`'s old statement (at `mem0`), by `Kernel.Sound.exists_obs` at the same. -/
example : Launch.Valid (launch2 2 1 2 1) ∧ ∃ y, Kernel.Obs Kernels.vadd.prog Kernels.vadd.fn_0
    (launch2 2 1 2 1) args3 mem0 (fun m => some m.blocks) Kernel.SepChoice ω₀ y ∧
    Kernel.Apart (fun a => (Kernels.vadd.prog.layout.ptr a).1) y :=
  have h : Kernel.Sound Kernels.vadd.prog Kernels.vadd.fn_0 (launch2 2 1 2 1) args3 mem0
      (fun ch' ω' => ch' = Kernel.SepChoice ∧ ω' = ω₀) (fun m => some m.blocks)
      (Kernel.Apart (fun a => (Kernels.vadd.prog.layout.ptr a).1)) :=
    Kernel.sound_apart (hfn := rfl) Kernels.vadd.covers mem0_bytesIn mem0_free (by decide +kernel)
  ⟨Launch.Valid.of_valid (by decide), Kernel.Sound.exists_obs h ⟨rfl, rfl⟩⟩

/-- The witness memory of vector_subtraction: three buffers of 4 zero floats, the inputs
read-only. -/
def vsubMem : Mem :=
  Witness.mem Kernels.vsub.prog.layout (List.replicate 3 (4, List.replicate 4 0))
    [true, true, false]

-- `Kernels.vsub_safe`'s footprint and family reused
mojo_safe vsubR := Kernels.vsub.prog Kernels.vsub.fn_0
  at (launch2 2 1 2 1) (wargs 4) vsubMem
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProof.Kernels.vsub_safe' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms vsubR.fam

/-- info: 'MojoProofTest.SafeRoute.vsubR.safe_at' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms vsubR.safe_at

-- one block of 4 threads: the same footprint and family reused
mojo_safe vsubR4 := Kernels.vsub.prog Kernels.vsub.fn_0
  at (launch2 1 1 4 1) (wargs 4) vsubMem
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

-- the witness theorem's text at 793e5fe3 before the flags (every block writable): the admission
mojo_safe vaddW :=
    Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 2 1 5 1)
    [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
     .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
     .agg [Witness.ptr 3, .agg [.agg [.agg []], .agg [.agg []]]],
     Witness.int 32 10]
    (Witness.mem Kernels.vadd.prog.layout
      [(4, List.replicate 10 0),
       (4, List.replicate 10 0),
       (4, List.replicate 10 0)])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

-- an unknown identifier as `hm` on the route: refused
/-- error: Unknown identifier `noSuchBytesIn` -/
#guard_msgs (whitespace := lax) in
mojo_safe vaddHm := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 2 1 2 1) (wargs 4) (wmem 4 [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) noSuchBytesIn (Witness.mem_free _ _)

-- a hole as `hm` on the route: refused
/-- error: mojo_safe: _ leaves a hole of the memory's pointer bytes (Mem.BytesIn), no proof
(Kernels.vadd.fn_0) -/
#guard_msgs (whitespace := lax) in
mojo_safe vaddHole := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 2 1 2 1) (wargs 4) (wmem 4 [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) _ (Witness.mem_free _ _)

-- an elaborated placeholder as `hm` on the route (what the keyword for a missing proof elaborates
-- to): refused
/-- error: mojo_safe: (sorryAx _ false) holds a placeholder for a missing proof of the memory's
pointer bytes (Mem.BytesIn), no proof (Kernels.vadd.fn_0) -/
#guard_msgs (whitespace := lax) in
mojo_safe vaddPlaceholder := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 2 1 2 1) (wargs 4) (wmem 4 [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) (sorryAx _ false) (Witness.mem_free _ _)

-- an `i8` word at the `i32` count: the start's argument check refuses it, so off the route and
-- refused by the admission; next to the `i32` word, on the route
/--
error: mojo_safe: the admission does not hold at (launch2 1 1 4 1): the start faults:
unsupported: argument 3 (from 0) of @vector_addition_vector_addition6A6A_793e5fe36a195e73 is not
a value of its type i32 (Kernels.vadd.fn_0)
-/
#guard_msgs (whitespace := lax) in
mojo_safe vaddI8 := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 1 1 4 1) ((wargs 4).set 3 (Witness.int 8 4)) (wmem 4 [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

mojo_safe vaddI32 := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 1 1 4 1) (wargs 4) (wmem 4 [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

-- the route's names: added, or aliases of earlier ones; none at the admission's commands
open Lean in
run_meta do
  let env ← getEnv
  let ns := `MojoProofTest.SafeRoute
  for c in [`vsubR.safe_at, `vsubR4.safe_at, `vaddR.safe_at, `vaddM.safe_at, `vaddW.safe_at,
      `vaddW.apart, `vaddW.obs, `vaddI32.safe_at] do
    unless env.contains (ns ++ c) do throwError "missing {ns ++ c}"
  let vs := `MojoProof.Kernels.vsub_safe
  for (c, d) in [(`vaddR.foot, ``vaddF), (`vaddR.foot_eq, ``vaddF_of),
      (`vaddR.fam, ``vadd_safe_tree), (`vaddM.fam, ``vadd_safe_tree),
      (`vaddI32.fam, ``vadd_safe_tree),
      (`vsubR.foot, vs ++ `foot), (`vsubR.foot_eq, vs ++ `foot_eq), (`vsubR.fam, vs),
      (`vsubR4.foot, vs ++ `foot), (`vsubR4.foot_eq, vs ++ `foot_eq), (`vsubR4.fam, vs)] do
    unless getAliases env (ns ++ c) false == [d] && !env.contains (ns ++ c) do
      throwError "{ns ++ c} is not an alias of {d}"
  let sw := `MojoProofTest.SweepSafe
  for c in [ns ++ `vaddR.apart, ns ++ `vaddR.obs, ns ++ `vsubR.apart, ns ++ `vaddW.fam,
      ns ++ `vaddHm.safe_at, ns ++ `vaddHm.foot, ns ++ `vaddI8.safe_at, ns ++ `vaddI8.foot,
      ns ++ `vaddHole.safe_at, ns ++ `vaddHole.foot, ns ++ `vaddHole.fam,
      sw ++ `vaddS.foot, sw ++ `vaddS.fam, sw ++ `bitonicT.foot, sw ++ `bitonicT.fam,
      sw ++ `vaddZero.foot] do
    if env.contains c || !(getAliases env c false).isEmpty then throwError "unexpected {c}"
  for c in [`vaddS.apart, `vaddS.obs, `bitonicT.apart, `bitonicT.obs] do
    unless env.contains (sw ++ c) do throwError "missing {sw ++ c}"

-- a launch of 2 × 2 threads: off the route, the admission's refusal
/--
error: mojo_safe: the admission does not hold at (launch2 1 1 2 2): race freedom: the trace of
the threads, run in turn, has a data race (MojoProof.Core.racy) (Kernels.vadd.fn_0)
-/
#guard_msgs (whitespace := lax) in
mojo_safe vadd2D := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 1 1 2 2) (wargs 4) (wmem 4 [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

end MojoProofTest.SafeRoute
