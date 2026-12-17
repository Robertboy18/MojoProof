# Sound from Safe and one run, and the sweep's family specs

Lean: `MojoProof/Kernels/SpecFam.lean`, tested in `MojoProofTest/SpecFam.lean`. Script: `scripts/sweep_sound.py`.

**Scope.** `Kernel.Sound.of_safe`, `Kernel.sound_of_runSpec` and `Kernel.sound_at_runSpec` hold for every
program, kernel, launch, arguments, memory and admission. A use of `sound_at_runSpec` (a generated
`sound_<kernel>` theorem, or a test) is about one launch, arguments, memory, choice and oracle: it is
not a family theorem.

## Statements

1. `Kernel.Sound.of_safe`: a kernel that is `Kernel.Safe` for an observation `obs` is `Kernel.Sound` for
   `obs` and a relation `R` when, at every admitted choice and oracle, the start's grid reaches a grid in
   which every thread has returned and whose observation meets `R`. The proof takes the other fields from
   `Kernel.Safe`. Its determinacy field (`Grid.Sound.determinate`) gives every other done grid the same
   observation.
2. `Kernel.runSpec`: the launch starts, `Grid.run` returns a grid, and a Boolean spec `p` holds of that
   grid's blocks. It is decided by evaluation.
3. `Kernel.sound_of_runSpec`: Safe for the observation of the blocks, plus `runSpec` at every admitted choice
   and oracle, gives Sound for `p y = true`. `Kernel.sound_at_runSpec` is the same at the admission of one
   choice and oracle, which is the admission of `mojo_safe`'s `safe_at`.

## Family specs

Each spec reads cells of `w` bytes of the final blocks (`Spec.cell`):

- `Spec.gather src dst w n idx` covers copies and permutations. `Spec.krsc C RS` is the FCRS-to-KRSC filter
  transpose: `[F, C, RS]` becomes `[F, RS, C]`.
- `Spec.indexSelect` is the gather along the middle axis that `repeat_interleave`'s emit kernel does.
- `Spec.fill` covers `set_buf` and `cumsum_row_chain_clear`.

The `vector_addition` row is the same IR as `Kernels.vadd`, so `vadd.correct` covers it at every valid
launch, against TorchLean's add.

The specs are index functions on bytes. Their link to TorchLean is partial:

- Proved for every `C`, `RS`, filter, tap and channel: `Spec.krsc_eq` says output position
  `f * (C * RS) + (tap * C + c)` reads input position `f * (C * RS) + (c * RS + tap)`.
- Proved for every element type, extents, tensor and pair of coordinates:
  `MojoProof.Import.permute_swap12_apply` (in `MojoProof/Import/TorchLean.lean`) says TorchLean's
  `permute` swapping axes 1 and 2 of an `[F, C, RS]` tensor reads, at an output coordinate, the input at
  the coordinate with those indices swapped.
- Not linked: those row-major positions to TorchLean's coordinates (`Shape.Coord.equivFin`), the bytes to
  tensor values, and `Spec.indexSelect` and `Spec.fill` to TorchLean's gather and fill.

## Not done

- A value invariant through the footprint route (`Kernel.Foot.safe_of_step`), which would give Sound at
  every launch of a `.fam` theorem, is not proved.
- No kernel of the scan family (cumsum) is Safe at every launch in the sweep.
