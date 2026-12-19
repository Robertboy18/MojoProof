import MojoProof.Kernels.SpecConvTorch
import MojoProof.Kernels.Vadd
import MojoProof.Kernels.Witness

/-!
# Tests of the kernel-order convolution spec (MojoProof/Kernels/SpecConv.lean)

At two memories (layout `Kernels.vadd.prog.layout`, all cells `bfloat16` words) of the geometry
`cg`: a `[1, 1, 3, 1]` input `1, 2, 3` (block 1), a `[1, 2, 1, 1]` filter `1, 2` (block 2), a
`[1, 1, 3, 1]` output (block 3), stride and dilation 1, one column of low padding: output column
`wo` adds input column `wo + s - 1` times filter tap `s` for `s = 0, 1`, skipping column `-1`, so
the output is `0 + 1 * 2 = 2`, `0 + 1 * 1 + 2 * 2 = 5` and `0 + 2 * 1 + 3 * 2 = 8`. `cPre` is the
memory before the run (the output all `+0.0`), `cPost` after it (the output `2, 5, 8`):

* `convCells`: `Spec.convAt` holds from `cPre` to `cPost`, decided by the kernel;
* `convNoPad`: the mutant without the padding (`pw = 0`, so column `wo` reads columns `wo` and
  `wo + 1` and the first output would be `5`) is refused;
* `convTorch`: so, by `Spec.holds_conv`, for every input and filter blocks 1 and 2 hold in `cPre`,
  block 3 of `cPost` holds the kernel-order convolution `Spec.convK` of them;
* `convInput`: blocks 1 and 2 of `cPre` hold some tensors (`Spec.holds_exists`), so `convTorch`'s
  premises are met.
* `cgValid`, `cgShape`, `convInt`: `cg` is a geometry TorchLean's `Tensor.conv` accepts, its
  output shape is `[1, 1, 3, 1]`, and over the integers `Spec.convK` at `s + x * y` from `0` is
  `Tensor.conv` at every input, filter and output coordinate (`Spec.convK_conv`, no high padding).

Tests of the spec at hand memories of one geometry, not of a kernel.
-/

namespace MojoProofTest.SpecConv

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Kernels TorchLean FloatLib
  FloatLib.Floats.Formats.BinaryInterchange

/-- The geometry of the module docstring: a `[1, 1, 3, 1]` input, a `[1, 2, 1, 1]` filter, a
`[1, 1, 3, 1]` output, one column of low padding. -/
def cg : Spec.ConvGeo :=
  { N := 1, H := 1, W := 3, I := 1, R := 1, S := 2, C := 1, F := 1, P := 1, Q := 3, sh := 1,
    sw := 1, dh := 1, dw := 1, ph := 0, pw := 1, G := 1 }

/-- The mutant geometry: `cg` without the padding. -/
def cgNoPad : Spec.ConvGeo := { cg with pw := 0 }

/-- Before the run: the input `1, 2, 3`, the filter `1, 2`, the output all `+0.0`. -/
def cPre : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [16256, 16384, 16448]), (2, [16256, 16384]), (2, [0, 0, 0])]

/-- After the run: the output `2, 5, 8`. -/
def cPost : Mem :=
  Witness.mem Kernels.vadd.prog.layout
    [(2, [16256, 16384, 16448]), (2, [16256, 16384]), (2, [16384, 16544, 16640])]

/-- The `bfloat16` step `s + p * q` of FloatLib. -/
def cStep : Nat → Val → Val → Val → Option Val :=
  Spec.liftDot2 (Val.float? .bfloat) (Val.float? .bfloat) (Val.float? .bfloat) (Val.ofFloat .bfloat)
    (fun s p q => s + p * q)

/-- The conv spec holds from `cPre` to `cPost`. -/
theorem convCells : Spec.convAt Kernels.vadd.prog.layout (.fp .bfloat) (.fp .bfloat) (.fp .bfloat)
    1 2 3 2 2 2 cg cStep some (Val.ofFloat .bfloat 0) cPre.blocks cPost.blocks = true := by
  decide +kernel

/-- Without the padding the spec is refused. -/
theorem convNoPad : Spec.convAt Kernels.vadd.prog.layout (.fp .bfloat) (.fp .bfloat) (.fp .bfloat)
    1 2 3 2 2 2 cgNoPad cStep some (Val.ofFloat .bfloat 0) cPre.blocks cPost.blocks = false := by
  decide +kernel

/-- Every input and filter blocks 1 and 2 hold before the run give the kernel-order convolution
in block 3 after it. -/
theorem convTorch (X : Tensor (Model FloatTy.bfloat.fmt) [1, 1, 3, 1])
    (Wt : Tensor (Model FloatTy.bfloat.fmt) [1, 2, 1, 1])
    (hx : Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2
      (Shape.size [1, 1, 3, 1]) X cPre.blocks)
    (hw : Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2
      (Shape.size [1, 2, 1, 1]) Wt cPre.blocks) :
    Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 3 2
      (Shape.size [1, 1, 3, 1])
      (Tensor.map id (Spec.convK cg (fun s p q => s + p * q) 0 0 0 X Wt)) cPost.blocks :=
  Spec.holds_conv 0 0 0 (by decide)
    (Spec.liftDot2_enc (Val.float?_ofFloat _) (Val.float?_ofFloat _) (Val.float?_ofFloat _))
    (fun _ => rfl) convCells hx hw

/-- Blocks 1 and 2 of `cPre` hold some input and filter. -/
theorem convInput :
    (∃ X : Tensor (Model FloatTy.bfloat.fmt) [1, 1, 3, 1],
      Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 1 2
        (Shape.size [1, 1, 3, 1]) X cPre.blocks) ∧
    ∃ Wt : Tensor (Model FloatTy.bfloat.fmt) [1, 2, 1, 1],
      Spec.Holds Kernels.vadd.prog.layout (.fp .bfloat) (Val.ofFloat .bfloat) 2 2
        (Shape.size [1, 2, 1, 1]) Wt cPre.blocks :=
  ⟨Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel),
    Spec.holds_exists (Layout.onto_float _ _) (by decide +kernel)⟩

/-- `cg` is a geometry `Tensor.conv` accepts (`ConvDims.Valid`). -/
theorem cgValid : (Spec.nhwc cg.N cg.H cg.W cg.I cg.R cg.S cg.C cg.F).Valid ![cg.sh, cg.sw]
    (fun _ => 1) ![cg.dh, cg.dw] cg.G 1 := by
  decide

/-- `Tensor.conv`'s output shape at `cg` without high padding is `[1, 1, 3, 1]`. -/
theorem cgShape : Shape.conv [cg.N, cg.H, cg.W, cg.I] [cg.R, cg.S, cg.C, cg.F]
    (Spec.nhwc cg.N cg.H cg.W cg.I cg.R cg.S cg.C cg.F) ![cg.sh, cg.sw] ![cg.ph, cg.pw]
    (fun _ => 0) (fun _ => 1) ![cg.dh, cg.dw] 1 = [cg.N, cg.P, cg.Q, cg.F] := by
  decide

/-- Over the integers the kernel-order convolution at `cg` is TorchLean's `Tensor.conv`. -/
theorem convInt (X : Tensor ℤ [cg.N, cg.H, cg.W, cg.I]) (Wt : Tensor ℤ [cg.R, cg.S, cg.C, cg.F])
    (o : Shape.Coord (Shape.conv [cg.N, cg.H, cg.W, cg.I] [cg.R, cg.S, cg.C, cg.F]
      (Spec.nhwc cg.N cg.H cg.W cg.I cg.R cg.S cg.C cg.F) ![cg.sh, cg.sw] ![cg.ph, cg.pw]
      (fun _ => 0) (fun _ => 1) ![cg.dh, cg.dw] 1)) :
    Spec.convK cg (fun s x y => s + x * y) 0 0 0 X Wt (cast (congrArg Shape.Coord cgShape) o) =
      (Tensor.conv X Wt (Spec.nhwc cg.N cg.H cg.W cg.I cg.R cg.S cg.C cg.F) ![cg.sh, cg.sw]
        ![cg.ph, cg.pw] (fun _ => 0) (fun _ => 1) ![cg.dh, cg.dw] cg.G 1 cgValid) o :=
  Spec.convK_conv cg X Wt (fun _ => 0) cgValid cgShape o 0 0

/-- info: 'MojoProofTest.SpecConv.convTorch' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms convTorch

end MojoProofTest.SpecConv
