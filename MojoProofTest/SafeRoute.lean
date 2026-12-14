import MojoProof.Kernels.FootFams
import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.Vsub
import MojoProofTest.PreDec
import MojoProofTest.SweepSafe
import MojoProofTest.KernelCmd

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
  unification. `vaddPlaceholder`: the placeholder `sorryAx _ false` in that slot, refused.
  `vaddGap`: the name of a constant of that slot's type whose value is that placeholder (added
  by `addDecl` for that command alone, the environment restored after it): refused, naming
  `sorryAx`, nothing added; its neighbour `vaddNamed`, the name of `wBytes` (by
  `Witness.mem_bytesIn`), takes the route. `vaddGapF`: the same at the `hf` slot (the memory
  free above its blocks), the constant `gapFree`: refused, naming `sorryAx`, nothing added.
* `vaddCtx`: at the `hf` slot, a tactic whose first branch elaborates only once the command has
  added `vaddCtx.fam` and then uses `gapFree` (the slot's own check, earlier, takes the honest
  second branch): its theorem safe_at, checked as it is added (`Sym.addAudited`), is refused,
  naming `sorryAx` and `gapFree`. `vaddCtxM`: the same at the `hm` slot off the route (every
  buffer writable), at `vaddQ` (`vector_addition`'s program under another name, so that the
  command adds its own `vaddCtxM.safe`), the first branch elaborating once `vaddCtxM.safe` exists
  and using `gapBytes`: `vaddCtxM.apart` is refused the same way, so it adds no safe_at or
  obs either. Their neighbours `vaddCtxOk` (on the route) and `vaddCtxMOk` (by the
  admission, the environment restored after it), with the honest proof in both branches, add
  their theorems (`vaddCtxOk` at 4 blocks of one thread, a launch no other theorem here has).
* `vaddD` and `vaddDW`: `vaddR`'s memory (`vaddD` at another launch of 1,024 threads,
  `launch2 8 1 128 1`, `vaddDW` at `vaddR`'s) by the caller's side's data route
  (`Kernel.Foot.pre?_of_data`, which reads no byte of the memory but the maps' cells): `vaddD`
  with `data hd`, `hd` the memory's `Mem.DataBelow` by `Witness.mem_data` (`wmem` is a
  definition, so `vaddR`, without `data`, takes the scan), `vaddDW` at the memory written as an
  application of `Witness.mem`, whose `Mem.DataBelow` the command proves; their axioms pinned, and
  which route each `n.safe_at` took read from its proof (`vaddR`, `vaddI32` and `vaddNamed` by the
  scan). `vaddDG`: a constant `gapData` of `hd`'s type whose value is the placeholder (added and
  removed as `gapBytes` is) after `data`: refused, naming `sorryAx`, nothing added. `vaddN0`:
  `data hd` at a memory whose `next` is 0, which the data route does not take (it asks `next`
  positive and no block 0): the scan refuses the memory, and the admission's start faults there
  (`#guard_msgs`), nothing added.
* `gapVoidF`: `mojo_foot` at `voidP voidK` (`define ptx_kernel void @k() { ret void }`) when an
  earlier theorem `gapVoid.covers` of the paths' check at that program and function, whose value
  is the placeholder, is in the environment (added by `addDecl` for that command alone, the
  environment restored after it): refused, naming `sorryAx`, nothing added (the command reuses
  an earlier `covers` theorem instead of proving one, and does not fall back to proving it). Its
  neighbour `voidF`, at the same kernel under other names (`voidP2 voidK2`), reuses the honest
  `voidH.covers` that `mojo_kernel` adds; its axioms pinned. `voidS`: `mojo_foot` at `voidP3`
  and the term `void_late%`, which is `voidK3` (`voidK` under a third name, so that no earlier
  `covers` theorem is reused) until `voidS.covers` exists and then the same function through a
  constant `gapTrue : True` whose value is the placeholder (added and removed as `gapVoid.covers`
  is): `mojo_kernel`'s `voidS.covers` rests on no axiom but the three, and its `n.sound_of` at
  `voidS`, of the function elaborated again, rests on `sorryAx`: refused, naming that theorem,
  nothing added (`voidS.paths`, `voidS.covers` included). `voidT`: `mojo_foot` at `voidP4` and
  the term `void_swap%`, which is `voidK3` at the command's own text and `voidK` at the text
  `mojo_kernel` is run with: `voidT.covers` is not of the function the command elaborated,
  refused, nothing added. `voidK` is `retFn` (MojoProof/Sem/Trace.lean), and these commands set
  `mojo_kernel.share`, so that the block and the arguments `mojo_kernel` names are the imports'
  (`Kernels.vadd.b3`, and `cntk.args` of MojoProofTest/KernelCmd.lean, which this module imports
  for it), not the same values defined again.
* `vaddW`: the witness theorem's old statements at 793e5fe3 (MojoProofTest/SweepWitness.lean's
  text before the read-only flags: 2 blocks of 5 threads, three buffers of 10 zero floats, every
  block writable), by the admission (`Kernel.Foot.pre?` fails there): `vaddW.safe_at`,
  `vaddW.apart` and `vaddW.obs`.
* The fallbacks, by the admission: MojoProofTest/SweepSafe.lean's `vaddS` (on `mem0w`
  `Kernel.Foot.pre?` fails) and `vaddZero` (refused, `#guard_msgs`) have no footprint's names;
  its `bitonicT` (the footprint's partner `i ^ j`, `Kernel.footOf` accepting its paths) takes the
  route: `bitonicT.foot` and `bitonicT.fam`, no `bitonicT.apart` or `bitonicT.obs`;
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

-- a constant `gapBytes` of the type of `hm` whose value is the placeholder `sorryAx _ false`,
-- added by `addDecl` for one command and removed after it (the environment restored, so no
-- declaration of this module depends on `sorryAx`; no proof is written here): its name as `hm`
-- on the route is refused, the axiom named; next to it, a constant proved by
-- `Witness.mem_bytesIn`, accepted (the refusal is listed first: its position is the command
-- text's own, line 1)
open Lean Elab Command in
/--
error: mojo_safe: gapBytes depends on sorryAx, beyond the axioms propext, Classical.choice
and Quot.sound: no proof of the memory's pointer bytes (Mem.BytesIn) (Kernels.vadd.fn_0)
---
warning: declaration uses `sorry`
-/
#guard_msgs (whitespace := lax) in
run_cmd do
  let env ← getEnv
  liftTermElabM do
    let ty ← instantiateMVars (← Term.elabType
      (← `((wmem 4 [true, true, false]).BytesIn (wmem 4 [true, true, false]).Known)))
    let v := mkApp2 (Lean.mkConst ``sorryAx [.zero]) ty (toExpr false)
    let name := (← getCurrNamespace) ++ `gapBytes
    addDecl <| .thmDecl { name, levelParams := [], type := ty, value := v }
  let text := "mojo_safe vaddGap := Kernels.vadd.prog Kernels.vadd.fn_0 \
    at (launch2 2 1 2 1) (wargs 4) (wmem 4 [true, true, false]) \
    Kernel.SepChoice (fun _ _ => 0) gapBytes (Witness.mem_free _ _)"
  match Parser.runParserCategory (← getEnv) `command text with
  | .ok stx => try elabCommand stx catch e => logException e
  | .error e => logError m!"does not parse: {e}"
  setEnv env

/-- The memory's pointer bytes known at `wmem 4 [true, true, false]`, by `Witness.mem_bytesIn`. -/
theorem wBytes : (wmem 4 [true, true, false]).BytesIn (wmem 4 [true, true, false]).Known :=
  Witness.mem_bytesIn _ _

mojo_safe vaddNamed := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 2 1 2 1) (wargs 4) (wmem 4 [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) wBytes (Witness.mem_free _ _)

-- a constant `gapFree` of the type of `hf` (the memory free above its blocks) whose value is the
-- placeholder, added and removed the same way: its name as `hf` on the route is refused, the axiom
-- named; its neighbours are the route's commands here, whose `hf` is `Witness.mem_free _ _`
open Lean Elab Command in
/--
error: mojo_safe: gapFree depends on sorryAx, beyond the axioms propext, Classical.choice
and Quot.sound: no proof that the memory is free above its blocks (Mem.FreeAbove)
(Kernels.vadd.fn_0)
---
warning: declaration uses `sorry`
-/
#guard_msgs (whitespace := lax) in
run_cmd do
  let env ← getEnv
  liftTermElabM do
    let ty ← instantiateMVars (← Term.elabType (← `((wmem 4 [true, true, false]).FreeAbove)))
    let v := mkApp2 (Lean.mkConst ``sorryAx [.zero]) ty (toExpr false)
    let name := (← getCurrNamespace) ++ `gapFree
    addDecl <| .thmDecl { name, levelParams := [], type := ty, value := v }
  let text := "mojo_safe vaddGapF := Kernels.vadd.prog Kernels.vadd.fn_0 \
    at (launch2 2 1 2 1) (wargs 4) (wmem 4 [true, true, false]) \
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) gapFree"
  match Parser.runParserCategory (← getEnv) `command text with
  | .ok stx => try elabCommand stx catch e => logException e
  | .error e => logError m!"does not parse: {e}"
  setEnv env

-- a context-dependent `hf`: a tactic whose first branch elaborates only where the command's
-- family `vaddCtx.fam` exists, and then proves the slot by the constant `gapFree` (the
-- placeholder, added and removed the same way); the slot's own check, before the family is added,
-- takes the second branch, and its theorem safe_at, checked as it is added, is refused,
-- the axiom named
open Lean Elab Command in
/--
error: mojo_safe: the proof of MojoProofTest.SafeRoute.vaddCtx.safe_at depends on sorryAx (through
MojoProofTest.SafeRoute.gapFree), beyond the axioms propext, Classical.choice and Quot.sound
(Kernels.vadd.fn_0)
---
warning: declaration uses `sorry`
-/
#guard_msgs (whitespace := lax) in
run_cmd do
  let env ← getEnv
  liftTermElabM do
    let ty ← instantiateMVars (← Term.elabType (← `((wmem 4 [true, true, false]).FreeAbove)))
    let v := mkApp2 (Lean.mkConst ``sorryAx [.zero]) ty (toExpr false)
    let name := (← getCurrNamespace) ++ `gapFree
    addDecl <| .thmDecl { name, levelParams := [], type := ty, value := v }
  let text := "mojo_safe vaddCtx := Kernels.vadd.prog Kernels.vadd.fn_0 \
    at (launch2 2 1 2 1) (wargs 4) (wmem 4 [true, true, false]) \
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) \
    (by first | (have := @vaddCtx.fam; exact gapFree) | exact Witness.mem_free _ _)"
  match Parser.runParserCategory (← getEnv) `command text with
  | .ok stx => try elabCommand stx catch e => logException e
  | .error e => logError m!"does not parse: {e}"
  -- the refusal adds nothing: no declaration under `vaddCtx` (its family among them) stays
  let ks := (← getEnv).constants.map₂.toList.filterMap fun (n, _) =>
    if (`MojoProofTest.SafeRoute.vaddCtx).isPrefixOf n then some n else none
  unless ks.isEmpty do logError m!"kept after the refusal: {ks}"
  setEnv env

-- its neighbour: the same tactic with the honest proof in both branches, on the route
mojo_safe vaddCtxOk := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 4 1 1 1) (wargs 4) (wmem 4 [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _)
    (by first | (have := @vaddCtxOk.fam; exact Witness.mem_free _ _) | exact Witness.mem_free _ _)

section

set_option mojo_kernel.share true

/-- `vector_addition`'s program under another name: no earlier theorem has the statement that
`n.safe` is to have at it, so `mojo_safe` at it adds its own `n.safe`. -/
def vaddQ : Program := Kernels.vadd.prog

-- a context-dependent `hm` off the route (every buffer writable, so the admission), at `vaddQ`: a
-- tactic whose first branch elaborates only where `vaddCtxM.safe` exists, then proving the slot
-- by the constant `gapBytes` (the placeholder); the slot's own check, before `vaddCtxM.safe` is
-- added, takes the second branch, and the theorem `vaddCtxM.apart`, checked as it is added, is
-- refused, the axiom named
open Lean Elab Command in
/--
error: mojo_safe: the proof of MojoProofTest.SafeRoute.vaddCtxM.apart depends on sorryAx (through
MojoProofTest.SafeRoute.gapBytes), beyond the axioms propext, Classical.choice and Quot.sound
(Kernels.vadd.fn_0)
---
warning: declaration uses `sorry`
-/
#guard_msgs (whitespace := lax) in
run_cmd do
  let env ← getEnv
  liftTermElabM do
    let ty ← instantiateMVars (← Term.elabType
      (← `((wmem 2 [false, false, false]).BytesIn (wmem 2 [false, false, false]).Known)))
    let v := mkApp2 (Lean.mkConst ``sorryAx [.zero]) ty (toExpr false)
    let name := (← getCurrNamespace) ++ `gapBytes
    addDecl <| .thmDecl { name, levelParams := [], type := ty, value := v }
  let text := "mojo_safe vaddCtxM := vaddQ Kernels.vadd.fn_0 \
    at (launch2 1 1 2 1) (wargs 2) (wmem 2 [false, false, false]) \
    Kernel.SepChoice (fun _ _ => 0) \
    (by first | (have := vaddCtxM.safe; exact gapBytes) | exact Witness.mem_bytesIn _ _) \
    (Witness.mem_free _ _)"
  match Parser.runParserCategory (← getEnv) `command text with
  | .ok stx => try elabCommand stx catch e => logException e
  | .error e => logError m!"does not parse: {e}"
  setEnv env

-- its neighbour: the same tactic with the honest proof in both branches, by the admission: its
-- four theorems added (checked before the environment is restored)
open Lean Elab Command in
run_cmd do
  let env ← getEnv
  let text := "mojo_safe vaddCtxMOk := vaddQ Kernels.vadd.fn_0 \
    at (launch2 1 1 2 1) (wargs 2) (wmem 2 [false, false, false]) \
    Kernel.SepChoice (fun _ _ => 0) \
    (by first | (have := vaddCtxMOk.safe; exact Witness.mem_bytesIn _ _) | \
      exact Witness.mem_bytesIn _ _) \
    (Witness.mem_free _ _)"
  match Parser.runParserCategory (← getEnv) `command text with
  | .ok stx => elabCommand stx
  | .error e => throwError "does not parse: {e}"
  for c in [`vaddCtxMOk.safe, `vaddCtxMOk.apart, `vaddCtxMOk.safe_at, `vaddCtxMOk.obs] do
    unless (← getEnv).contains ((← getCurrNamespace) ++ c) do throwError "missing {c}"
  setEnv env

end

section

set_option mojo_kernel.share true

/-- The kernel `define ptx_kernel void @k() { ret void }` (`retFn`). -/
def voidK : Func := retFn

/-- `voidK`'s program alone. -/
def voidP : Program := Program.ofFunc voidK

/-- `voidK` under another name, so that a `covers` theorem at `voidP2 voidK2` is none at
`voidP voidK`. -/
def voidK2 : Func := voidK

/-- `voidP` under another name. -/
def voidP2 : Program := voidP

mojo_kernel voidH := voidP2 voidK2

-- an earlier theorem `gapVoid.covers` of `voidH.covers`'s statement at `voidP voidK`, whose value
-- is the placeholder, added and removed the same way: `mojo_foot` at `voidP voidK`, which would
-- reuse it instead of proving the paths' check, is refused, the axiom named (it does not fall
-- back to proving its own); its neighbour `voidF` at `voidP2 voidK2` reuses the honest
-- `voidH.covers`
open Lean Elab Command in
/--
error: mojo_foot: the earlier theorem MojoProofTest.SafeRoute.gapVoid.covers depends on sorryAx,
beyond the axioms propext, Classical.choice and Quot.sound, which it would reuse (voidK)
---
warning: declaration uses `sorry`
-/
#guard_msgs (whitespace := lax) in
run_cmd do
  let env ← getEnv
  let ns ← getCurrNamespace
  let ty := (← getConstInfo (ns ++ `voidH.covers)).type.replace fun e =>
    if e.isConstOf (ns ++ `voidP2) then some (mkConst (ns ++ `voidP)) else
    if e.isConstOf (ns ++ `voidK2) then some (mkConst (ns ++ `voidK)) else none
  let v := mkApp2 (Lean.mkConst ``sorryAx [.zero]) ty (toExpr false)
  let name := ns ++ `gapVoid.covers
  liftCoreM <| addDecl <| .thmDecl { name, levelParams := [], type := ty, value := v }
  match Parser.runParserCategory (← getEnv) `command "mojo_foot gapVoidF := voidP voidK" with
  | .ok stx => try elabCommand stx catch e => logException e
  | .error e => logError m!"does not parse: {e}"
  setEnv env

mojo_foot voidF := voidP2 voidK2

/-- `voidK2` under another name (`voidK` under a third): no earlier theorem has the statement of
`voidS.covers`. -/
def voidK3 : Func := voidK2

/-- `voidK3`'s program alone. -/
def voidP3 : Program := Program.ofFunc voidK3

open Lean Elab Term Meta in
/-- The term `void_late%`: `voidK3` until a constant `voidS.covers` of this namespace exists, and
then `Function.const True voidK3 gapTrue`, the same function, its term naming the constant
`gapTrue` (a function term whose elaboration depends on the environment, as a tactic's may). -/
elab "void_late%" : term => do
  let ns := `MojoProofTest.SafeRoute
  if (← getEnv).contains (ns ++ `voidS.covers) then
    return mkApp (← mkAppM ``Function.const #[mkConst ``True, mkConst (ns ++ `voidK3)])
      (mkConst (ns ++ `gapTrue))
  else return mkConst (ns ++ `voidK3)

-- a constant `gapTrue : True` whose value is the placeholder, added and removed as
-- `gapVoid.covers` is: `mojo_foot voidS` proves `voidS.covers` at `voidK3` (no axiom but the
-- three) and `mojo_kernel`'s `voidS.sound_of`, of `void_late%` elaborated again, names
-- `gapTrue`: refused, naming `voidS.sound_of`, and nothing `mojo_kernel` added stays
open Lean Elab Command in
/--
error: mojo_foot: MojoProofTest.SafeRoute.voidS.sound_of depends on sorryAx, beyond the axioms
propext, Classical.choice and Quot.sound, which mojo_kernel added (void_late%)
---
warning: declaration uses `sorry`
-/
#guard_msgs (whitespace := lax) in
run_cmd do
  let env ← getEnv
  let ns ← getCurrNamespace
  let v := mkApp2 (Lean.mkConst ``sorryAx [.zero]) (mkConst ``True) (toExpr false)
  liftCoreM <| addDecl <| .thmDecl
    { name := ns ++ `gapTrue, levelParams := [], type := mkConst ``True, value := v }
  match Parser.runParserCategory (← getEnv) `command "mojo_foot voidS := voidP3 void_late%" with
  | .ok stx => try elabCommand stx catch e => logException e
  | .error e => logError m!"does not parse: {e}"
  for c in [`voidS.paths, `voidS.covers, `voidS.sound_of, `voidS.foot, `voidS] do
    if (← getEnv).contains (ns ++ c) then logError m!"unexpected {ns ++ c}"
  setEnv env

/-- `voidP3` under another name: no earlier theorem has the statement of `voidT.covers`. -/
def voidP4 : Program := voidP3

open Lean Elab Term Meta in
/-- The term `void_swap%`: `voidK3` where its text is the command's own (its position original)
and `voidK` where it is synthetic, as in the command `mojo_foot` runs `mojo_kernel` with (the same
function under another name: an elaboration that differs from the command's). -/
elab "void_swap%" : term => do
  let ns := `MojoProofTest.SafeRoute
  match (← getRef).getHeadInfo with
  | .original .. => return mkConst (ns ++ `voidK3)
  | _ => return mkConst (ns ++ `voidK)

-- `mojo_kernel`'s `voidT.covers` is of `voidP4 voidK`, the term elaborated again, not of the
-- command's `voidP4 voidK3`: refused, and nothing `mojo_kernel` added stays
/--
error: mojo_foot: mojo_kernel added no theorem MojoProofTest.SafeRoute.voidT.covers of the entry's
check of the program and the function the command elaborated (void_swap%)
-/
#guard_msgs (whitespace := lax) in
mojo_foot voidT := voidP4 void_swap%

/-- info: 'MojoProofTest.SafeRoute.voidF' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms voidF

end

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

-- `data hd` at a memory whose `next` is 0: not the data route (it asks `next` positive and no
-- block 0), so the scan, which refuses the memory, and off the route the admission, whose start
-- refuses it
/--
error: mojo_safe: the admission does not hold at (launch2 2 1 2 1): the start faults:
unsupported: caller memory with next 0 or a block 0 (Kernels.vadd.fn_0)
-/
#guard_msgs (whitespace := lax) in
mojo_safe vaddN0 := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 2 1 2 1) (wargs 4) ({ next := 0 } : Mem)
    Kernel.SepChoice (fun _ _ => 0) (fun _ _ _ _ _ h => by cases h) (fun _ _ => rfl)
    data (fun _ _ h => by cases h)

-- the route's names: added, or aliases of earlier ones; none at the admission's commands
open Lean in
run_meta do
  let env ← getEnv
  let ns := `MojoProofTest.SafeRoute
  for c in [`vsubR.safe_at, `vsubR4.safe_at, `vaddR.safe_at, `vaddM.safe_at, `vaddW.safe_at,
      `vaddW.apart, `vaddW.obs, `vaddI32.safe_at, `vaddNamed.safe_at, `vaddCtxOk.safe_at] do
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
      ns ++ `gapBytes, ns ++ `vaddGap.safe_at, ns ++ `vaddGap.foot, ns ++ `vaddGap.fam,
      ns ++ `gapFree, ns ++ `vaddGapF.safe_at, ns ++ `vaddGapF.foot, ns ++ `vaddGapF.fam,
      ns ++ `vaddCtx.safe_at, ns ++ `vaddCtx.foot, ns ++ `vaddCtx.fam, ns ++ `vaddCtxM.apart,
      ns ++ `vaddCtxM.safe_at, ns ++ `vaddCtxM.obs, ns ++ `vaddCtxMOk.apart,
      ns ++ `gapVoid.covers, ns ++ `gapVoidF, ns ++ `gapVoidF.foot, ns ++ `gapVoidF.wit,
      ns ++ `voidT, ns ++ `voidT.covers, ns ++ `voidT.paths, ns ++ `voidT.sound_of,
      ns ++ `voidT.foot, ns ++ `vaddN0.safe_at, ns ++ `vaddN0.foot, ns ++ `vaddN0.fam,
      sw ++ `vaddS.foot, sw ++ `vaddS.fam, sw ++ `bitonicT.apart, sw ++ `bitonicT.obs,
      sw ++ `vaddZero.foot] do
    if env.contains c || !(getAliases env c false).isEmpty then throwError "unexpected {c}"
  for c in [`vaddS.apart, `vaddS.obs, `bitonicT.foot, `bitonicT.fam] do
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

-- the caller's side by the data route: `data hd` at `wmem`, a definition (so without `data`, as
-- `vaddR`, the scan), and at an application of `Witness.mem`, whose `Mem.DataBelow` the command
-- proves (`Witness.mem_data`)
mojo_safe vaddD := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 8 1 128 1) (wargs 1024) (wmem 1024 [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)
    data (Witness.mem_data _ _)

/-- info: 'MojoProofTest.SafeRoute.vaddD.safe_at' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms vaddD.safe_at

mojo_safe vaddDW := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 4 1 256 1) (wargs 1024)
    (Witness.mem Kernels.vadd.prog.layout (List.replicate 3 (4, List.replicate 1024 0))
      [true, true, false])
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- info: 'MojoProofTest.SafeRoute.vaddDW.safe_at' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms vaddDW.safe_at

-- a constant `gapData` of the type of `hd` whose value is the placeholder, added and removed as
-- `gapBytes` is: its name after `data` is refused, the axiom named, nothing added
open Lean Elab Command in
/--
error: mojo_safe: gapData depends on sorryAx, beyond the axioms propext, Classical.choice
and Quot.sound: no proof of the memory's data bytes below its blocks' sizes (Mem.DataBelow)
(Kernels.vadd.fn_0)
---
warning: declaration uses `sorry`
-/
#guard_msgs (whitespace := lax) in
run_cmd do
  let env ← getEnv
  liftTermElabM do
    let ty ← instantiateMVars (← Term.elabType (← `((wmem 4 [true, true, false]).DataBelow)))
    let v := mkApp2 (Lean.mkConst ``sorryAx [.zero]) ty (toExpr false)
    let name := (← getCurrNamespace) ++ `gapData
    addDecl <| .thmDecl { name, levelParams := [], type := ty, value := v }
  let text := "mojo_safe vaddDG := Kernels.vadd.prog Kernels.vadd.fn_0 \
    at (launch2 2 1 2 1) (wargs 4) (wmem 4 [true, true, false]) \
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _) \
    data gapData"
  match Parser.runParserCategory (← getEnv) `command text with
  | .ok stx => try elabCommand stx catch e => logException e
  | .error e => logError m!"does not parse: {e}"
  setEnv env

-- the route each `n.safe_at` took: the data route's proof uses `Kernel.Foot.pre?_of_data`, the
-- scan's does not; nothing of `vaddDG`
open Lean in
run_meta do
  let env ← getEnv
  let ns := `MojoProofTest.SafeRoute
  let data (c : Name) : MetaM Bool := do
    let some v := (← getConstInfo (ns ++ c)).value? (allowOpaque := true)
      | throwError "{c} has no value"
    pure (v.getUsedConstants.contains ``Kernel.Foot.pre?_of_data)
  for c in [`vaddD.safe_at, `vaddDW.safe_at] do
    unless ← data c do throwError "{c} is not by the data route"
  for c in [`vaddR.safe_at, `vaddI32.safe_at, `vaddNamed.safe_at] do
    if ← data c then throwError "{c} is not by the scan"
  for c in [`gapData, `vaddDG.safe_at, `vaddDG.foot, `vaddDG.fam] do
    if env.contains (ns ++ c) || !(getAliases env (ns ++ c) false).isEmpty then
      throwError "unexpected {c}"

end MojoProofTest.SafeRoute
