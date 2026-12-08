import MojoProof.Kernels.BitonicFoot
import MojoProofTest.SweepSafe

/-!
# Callers of argsort's bitonic step at 512 and 1024 cells

`Kernels.bitonicT_safe.foot`'s and `Kernels.bitonicF_safe.foot`'s caller's side
(`Kernel.Foot.Pre`, MojoProof/Kernels/BitonicFoot.lean) at concrete arguments and memory, at a
launch of 2 blocks of 256 threads (the IR's limit, `"nvvm.maxntid"="256"`) on 512 cells at the
step `j = 256`, `k = 512`, so that the families' premises have an instance there. These are tests
of the families at one launch, arguments and memory, not kernel theorems: the kernel theorems are
`Kernels.bitonicT_safe` and `Kernels.bitonicF_safe`, at every launch of their footprints' launch
tests.

* `mem512`: `memN 512`, MojoProofTest/SweepSafe.lean's `memRW` at 8-byte cells, the indices 0
  to 511 in block 1 and the values 0 to 511 in block 2, both global and writable (the values are
  not the test's data; the families ask the read extents' bytes to be data, which these are).
* `args512`: SweepSafe's `argsB` at length 512, the count 512, `j = 256` and `k = 512`.
* `preT`, `preF`: the caller's side at them, by `Kernel.Foot.pre?_sound` and the test `pre?`
  evaluated; `launchT`, `launchF`: the launch valid, of the footprint's launch test, and the start
  accepting it (`Kernel.Foot.Pre.start`); `safeT`, `safeF`: the families there.
* `launch_257`: the launch test refuses a block of 257 threads, past the kernel's limit.
* At 1024 cells, the test's three launches of 4 blocks of 256 threads (`(j, k)` = (256, 512),
  (512, 1024), (256, 1024)) on `memN 1024`, the indices and values 0 to 1023, as at 512:
  `preTa` to `preTc` and `preFa` to `preFc` (one `pre?` evaluation each, by `preT_of`, `preF_of`),
  `launchT4`, `launchF4`, `startT1024`, `startF1024` (by `startT_of`, `startF_of`), `safeT1024`
  and `safeF1024`.
-/

namespace MojoProofTest.BitonicFoot

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels
open MojoProofTest.SweepSafe (memRW memRW_free argsB)

/-- The caller's memory at `n` cells: the indices 0 to `n - 1` in block 1 and the values 0 to
`n - 1` in block 2, each 8-byte little-endian cells (`memRW`). -/
def memN (n : Nat) : Mem := memRW Kernels.bitonicT.prog.layout 8 (List.range n) (List.range n)

/-- The caller's memory: `memN` at 512 cells, the indices 0 to 511 in block 1 and the values 0 to
511 in block 2. -/
def mem512 : Mem := memN 512

/-- The arguments: the two buffers of length 512, the count 512, `j = 256` and `k = 512`. -/
def args512 : List Val := argsB 512 512 256 512

/-- **A caller of the footprint** (`True`): `args512` and `mem512` meet every field of
`Kernels.bitonicT_safe.foot.Pre`, by `Kernel.Foot.pre?_sound` at the test `pre?`, evaluated by the
kernel, and `memRW_free`. -/
theorem preT : Kernels.bitonicT_safe.foot.Pre Kernels.bitonicT.fn_0 Kernels.bitonicT.prog.layout
    args512 mem512 :=
  Kernel.Foot.pre?_sound (memRW_free _ _ _ _) (by decide +kernel)

/-- **The launch** (`True`): 2 blocks of 256 threads are valid and pass the footprint's launch
test, and the start accepts them with `args512` and `mem512` (`Kernel.Foot.Pre.start` at `preT`,
for every address choice `ch` and oracle; the module has no global). -/
theorem launchT (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (launch2 2 1 256 1).Valid ∧
      Kernels.bitonicT_safe.foot.launch (launch2 2 1 256 1) = true ∧
      ∃ g c, Grid.start Kernels.bitonicT.prog Kernels.bitonicT.fn_0 (launch2 2 1 256 1)
        args512 mem512 ch oracle = .ok (g, c) :=
  have hL : Kernels.bitonicT_safe.foot.launch (launch2 2 1 256 1) = true := by decide +kernel
  ⟨launch2_valid (by decide), hL,
    Kernel.Foot.Pre.start Kernels.bitonicT_safe.foot_eq hL preT rfl
      (fun g hg => by
        rw [show Kernels.bitonicT.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch oracle⟩

/-- **`Kernels.bitonicT_safe` has a caller**: at `launchT`'s launch, `args512` and `mem512`
(`preT`), at every admission. A test of the family at this one launch, not a kernel theorem. -/
theorem safeT (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe Kernels.bitonicT.prog Kernels.bitonicT.fn_0 (launch2 2 1 256 1) args512 mem512
      adm (fun m => some m.blocks) :=
  bitonicT_safe (launchT id (fun _ _ => 0)).2.1 preT

/-- **A caller of the footprint** (`False`): `args512` and `mem512` meet every field of
`Kernels.bitonicF_safe.foot.Pre`, by `Kernel.Foot.pre?_sound` at the test `pre?`, evaluated by the
kernel, and `memRW_free`. -/
theorem preF : Kernels.bitonicF_safe.foot.Pre Kernels.bitonicF.fn_0 Kernels.bitonicF.prog.layout
    args512 mem512 :=
  Kernel.Foot.pre?_sound (memRW_free _ _ _ _) (by decide +kernel)

/-- **The launch** (`False`): 2 blocks of 256 threads are valid and pass the footprint's launch
test, and the start accepts them with `args512` and `mem512` (`Kernel.Foot.Pre.start` at `preF`,
for every address choice `ch` and oracle; the module has no global). -/
theorem launchF (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (launch2 2 1 256 1).Valid ∧
      Kernels.bitonicF_safe.foot.launch (launch2 2 1 256 1) = true ∧
      ∃ g c, Grid.start Kernels.bitonicF.prog Kernels.bitonicF.fn_0 (launch2 2 1 256 1)
        args512 mem512 ch oracle = .ok (g, c) :=
  have hL : Kernels.bitonicF_safe.foot.launch (launch2 2 1 256 1) = true := by decide +kernel
  ⟨launch2_valid (by decide), hL,
    Kernel.Foot.Pre.start Kernels.bitonicF_safe.foot_eq hL preF rfl
      (fun g hg => by
        rw [show Kernels.bitonicF.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch oracle⟩

/-- **`Kernels.bitonicF_safe` has a caller**: at `launchF`'s launch, `args512` and `mem512`
(`preF`), at every admission. A test of the family at this one launch, not a kernel theorem. -/
theorem safeF (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe Kernels.bitonicF.prog Kernels.bitonicF.fn_0 (launch2 2 1 256 1) args512 mem512
      adm (fun m => some m.blocks) :=
  bitonicF_safe (launchF id (fun _ _ => 0)).2.1 preF

/-- **A block past the kernel's limit is refused**: the footprint's launch test refuses 2 blocks
of 257 threads (the IR's `"nvvm.maxntid"="256"`). -/
theorem launch_257 : Kernels.bitonicT_safe.foot.launch (launch2 2 1 257 1) = false := by
  decide +kernel

/-- **The caller's side from the test `pre?` at `memN n`** (`True`): for all arguments `args` and
cell count `n` that `Kernel.Foot.pre?` accepts, `args` and `memN n` meet every field of
`Kernels.bitonicT_safe.foot.Pre` (`Kernel.Foot.pre?_sound`, `memRW_free`). -/
theorem preT_of {args : List Val} {n : Nat}
    (h : Kernels.bitonicT_safe.foot.pre? Kernels.bitonicT.fn_0 Kernels.bitonicT.prog.layout args
      (memN n) = true) :
    Kernels.bitonicT_safe.foot.Pre Kernels.bitonicT.fn_0 Kernels.bitonicT.prog.layout args
      (memN n) :=
  Kernel.Foot.pre?_sound (memRW_free _ _ _ _) h

/-- **The start accepts a launch of the footprint** (`True`): for every launch `L` of
`Kernels.bitonicT_safe.foot`'s launch test, arguments `args` and memory `m` of its
`Kernel.Foot.Pre`, address choice `ch` and oracle, `Grid.start` accepts them
(`Kernel.Foot.Pre.start`; the module has no global). -/
theorem startT_of {L : Launch} {args : List Val} {m : Mem}
    (hL : Kernels.bitonicT_safe.foot.launch L = true)
    (hP : Kernels.bitonicT_safe.foot.Pre Kernels.bitonicT.fn_0 Kernels.bitonicT.prog.layout args
      m)
    (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    ∃ g c, Grid.start Kernels.bitonicT.prog Kernels.bitonicT.fn_0 L args m ch oracle = .ok (g, c) :=
  Kernel.Foot.Pre.start Kernels.bitonicT_safe.foot_eq hL hP rfl
    (fun g hg => by
      rw [show Kernels.bitonicT.prog.module.globals.toList = [] from rfl] at hg; cases hg)
    ch oracle

/-- **The launch at 1024 cells** (`True`): 4 blocks of 256 threads pass the launch test. -/
theorem launchT4 : Kernels.bitonicT_safe.foot.launch (launch2 4 1 256 1) = true := by
  decide +kernel

/-- **The caller's side at 1024 cells, `j = 256`, `k = 512`** (`True`): `argsB 1024 1024 256 512`
and `memN 1024` meet `Kernels.bitonicT_safe.foot.Pre`, by `preT_of` at the test `pre?` evaluated by
the kernel. -/
theorem preTa : Kernels.bitonicT_safe.foot.Pre Kernels.bitonicT.fn_0
    Kernels.bitonicT.prog.layout (argsB 1024 1024 256 512) (memN 1024) :=
  preT_of (by decide +kernel)

/-- **The caller's side at 1024 cells, `j = 512`, `k = 1024`** (`True`): `argsB 1024 1024 512 1024`
and `memN 1024` meet `Kernels.bitonicT_safe.foot.Pre`, by `preT_of` at the test `pre?` evaluated by
the kernel. -/
theorem preTb : Kernels.bitonicT_safe.foot.Pre Kernels.bitonicT.fn_0
    Kernels.bitonicT.prog.layout (argsB 1024 1024 512 1024) (memN 1024) :=
  preT_of (by decide +kernel)

/-- **The caller's side at 1024 cells, `j = 256`, `k = 1024`** (`True`): `argsB 1024 1024 256 1024`
and `memN 1024` meet `Kernels.bitonicT_safe.foot.Pre`, by `preT_of` at the test `pre?` evaluated by
the kernel. -/
theorem preTc : Kernels.bitonicT_safe.foot.Pre Kernels.bitonicT.fn_0
    Kernels.bitonicT.prog.layout (argsB 1024 1024 256 1024) (memN 1024) :=
  preT_of (by decide +kernel)

/-- **The start accepts the test's launches at 1024 cells** (`True`): 4 blocks of 256 threads
(`launchT4`) with `memN 1024` at each of the three steps `(j, k)` = (256, 512), (512, 1024), (256,
1024) (`preTa`, `preTb`, `preTc`), for every address choice `ch` and oracle (`startT_of`). -/
theorem startT1024 (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (∃ g c, Grid.start Kernels.bitonicT.prog Kernels.bitonicT.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 256 512) (memN 1024) ch oracle = .ok (g, c)) ∧
    (∃ g c, Grid.start Kernels.bitonicT.prog Kernels.bitonicT.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 512 1024) (memN 1024) ch oracle = .ok (g, c)) ∧
    (∃ g c, Grid.start Kernels.bitonicT.prog Kernels.bitonicT.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 256 1024) (memN 1024) ch oracle = .ok (g, c)) :=
  ⟨startT_of launchT4 preTa _ _, startT_of launchT4 preTb _ _, startT_of launchT4 preTc _ _⟩

/-- **`Kernels.bitonicT_safe` at the test's launches of 1024 cells**: 4 blocks of 256 threads
(`launchT4`) with `memN 1024` at each of the three steps (`preTa`, `preTb`, `preTc`), at every
admission. A test of the family at these three launches, not a kernel theorem. -/
theorem safeT1024 (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe Kernels.bitonicT.prog Kernels.bitonicT.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 256 512) (memN 1024) adm (fun m => some m.blocks) ∧
    Kernel.Safe Kernels.bitonicT.prog Kernels.bitonicT.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 512 1024) (memN 1024) adm (fun m => some m.blocks) ∧
    Kernel.Safe Kernels.bitonicT.prog Kernels.bitonicT.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 256 1024) (memN 1024) adm (fun m => some m.blocks) :=
  ⟨bitonicT_safe launchT4 preTa, bitonicT_safe launchT4 preTb, bitonicT_safe launchT4 preTc⟩

/-- **The caller's side from the test `pre?` at `memN n`** (`False`): for all arguments `args` and
cell count `n` that `Kernel.Foot.pre?` accepts, `args` and `memN n` meet every field of
`Kernels.bitonicF_safe.foot.Pre` (`Kernel.Foot.pre?_sound`, `memRW_free`). -/
theorem preF_of {args : List Val} {n : Nat}
    (h : Kernels.bitonicF_safe.foot.pre? Kernels.bitonicF.fn_0 Kernels.bitonicF.prog.layout args
      (memN n) = true) :
    Kernels.bitonicF_safe.foot.Pre Kernels.bitonicF.fn_0 Kernels.bitonicF.prog.layout args
      (memN n) :=
  Kernel.Foot.pre?_sound (memRW_free _ _ _ _) h

/-- **The start accepts a launch of the footprint** (`False`): for every launch `L` of
`Kernels.bitonicF_safe.foot`'s launch test, arguments `args` and memory `m` of its
`Kernel.Foot.Pre`, address choice `ch` and oracle, `Grid.start` accepts them
(`Kernel.Foot.Pre.start`; the module has no global). -/
theorem startF_of {L : Launch} {args : List Val} {m : Mem}
    (hL : Kernels.bitonicF_safe.foot.launch L = true)
    (hP : Kernels.bitonicF_safe.foot.Pre Kernels.bitonicF.fn_0 Kernels.bitonicF.prog.layout args
      m)
    (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    ∃ g c, Grid.start Kernels.bitonicF.prog Kernels.bitonicF.fn_0 L args m ch oracle = .ok (g, c) :=
  Kernel.Foot.Pre.start Kernels.bitonicF_safe.foot_eq hL hP rfl
    (fun g hg => by
      rw [show Kernels.bitonicF.prog.module.globals.toList = [] from rfl] at hg; cases hg)
    ch oracle

/-- **The launch at 1024 cells** (`False`): 4 blocks of 256 threads pass the launch test. -/
theorem launchF4 : Kernels.bitonicF_safe.foot.launch (launch2 4 1 256 1) = true := by
  decide +kernel

/-- **The caller's side at 1024 cells, `j = 256`, `k = 512`** (`False`): `argsB 1024 1024 256 512`
and `memN 1024` meet `Kernels.bitonicF_safe.foot.Pre`, by `preF_of` at the test `pre?` evaluated by
the kernel. -/
theorem preFa : Kernels.bitonicF_safe.foot.Pre Kernels.bitonicF.fn_0
    Kernels.bitonicF.prog.layout (argsB 1024 1024 256 512) (memN 1024) :=
  preF_of (by decide +kernel)

/-- **The caller's side at 1024 cells, `j = 512`, `k = 1024`** (`False`): `argsB 1024 1024 512 1024`
and `memN 1024` meet `Kernels.bitonicF_safe.foot.Pre`, by `preF_of` at the test `pre?` evaluated by
the kernel. -/
theorem preFb : Kernels.bitonicF_safe.foot.Pre Kernels.bitonicF.fn_0
    Kernels.bitonicF.prog.layout (argsB 1024 1024 512 1024) (memN 1024) :=
  preF_of (by decide +kernel)

/-- **The caller's side at 1024 cells, `j = 256`, `k = 1024`** (`False`): `argsB 1024 1024 256 1024`
and `memN 1024` meet `Kernels.bitonicF_safe.foot.Pre`, by `preF_of` at the test `pre?` evaluated by
the kernel. -/
theorem preFc : Kernels.bitonicF_safe.foot.Pre Kernels.bitonicF.fn_0
    Kernels.bitonicF.prog.layout (argsB 1024 1024 256 1024) (memN 1024) :=
  preF_of (by decide +kernel)

/-- **The start accepts the test's launches at 1024 cells** (`False`): 4 blocks of 256 threads
(`launchF4`) with `memN 1024` at each of the three steps `(j, k)` = (256, 512), (512, 1024), (256,
1024) (`preFa`, `preFb`, `preFc`), for every address choice `ch` and oracle (`startF_of`). -/
theorem startF1024 (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (∃ g c, Grid.start Kernels.bitonicF.prog Kernels.bitonicF.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 256 512) (memN 1024) ch oracle = .ok (g, c)) ∧
    (∃ g c, Grid.start Kernels.bitonicF.prog Kernels.bitonicF.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 512 1024) (memN 1024) ch oracle = .ok (g, c)) ∧
    (∃ g c, Grid.start Kernels.bitonicF.prog Kernels.bitonicF.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 256 1024) (memN 1024) ch oracle = .ok (g, c)) :=
  ⟨startF_of launchF4 preFa _ _, startF_of launchF4 preFb _ _, startF_of launchF4 preFc _ _⟩

/-- **`Kernels.bitonicF_safe` at the test's launches of 1024 cells**: 4 blocks of 256 threads
(`launchF4`) with `memN 1024` at each of the three steps (`preFa`, `preFb`, `preFc`), at every
admission. A test of the family at these three launches, not a kernel theorem. -/
theorem safeF1024 (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe Kernels.bitonicF.prog Kernels.bitonicF.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 256 512) (memN 1024) adm (fun m => some m.blocks) ∧
    Kernel.Safe Kernels.bitonicF.prog Kernels.bitonicF.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 512 1024) (memN 1024) adm (fun m => some m.blocks) ∧
    Kernel.Safe Kernels.bitonicF.prog Kernels.bitonicF.fn_0 (launch2 4 1 256 1)
      (argsB 1024 1024 256 1024) (memN 1024) adm (fun m => some m.blocks) :=
  ⟨bitonicF_safe launchF4 preFa, bitonicF_safe launchF4 preFb, bitonicF_safe launchF4 preFc⟩

end MojoProofTest.BitonicFoot
