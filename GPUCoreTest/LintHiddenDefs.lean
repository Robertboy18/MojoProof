module

public import GPUCoreTest.Lint

/-!
# Hidden hang claims for R3's walk (B196): the defining module

The defining module of GPUCoreTest/LintHidden.lean, which imports it without `all`. Lean exports
an unexposed definition of a `module` file to an importing module as an `axiomInfo`, with its type
and no value (Lean/AddDecl.lean:128-:131 of Lean v4.36.0), so the importing module sees each of
`HU`, `HV`, `HP`, `HE`, `HL`, `HT` and `tagged` below by its type only, and no `axiom` declaration
is involved. `HU`, `HV` and `HP` are the hang `Hangs (earlyAt X) famSpec famPM` about an execution
`X`, at the alias `U` of `Prop` (made `@[irreducible]` in LintHidden.lean), at the transparent
alias `V` and at `Prop`; `HE` is `Empty`; `HL` (a list of propositions) and `HT` (a type) carry the
hang as data, and so does `hP`, a package whose type field `T` is `HT`'s value;
`tagged` is a predicate defined by pattern matching over the inductive type `Tag`. `dSub` is
audit 126 M3's opaque package, a type with a proof that it is the lifted hang; the importing module
sees it as an `axiomInfo` too, so R3 reads it as carrying anything (fail closed at the base
ac0e4b1b already, scratch/s127/b/verify/m3-use.lean).
-/

public section

namespace GPUCore.Tests.LintHiddenDefs

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint

set_option linter.defProp false in
/-- An alias of `Prop`, made `@[irreducible]` in GPUCoreTest/LintHidden.lean. -/
@[expose] def U := Prop

set_option linter.defProp false in
/-- An alias of `Prop`, kept transparent. -/
@[expose] def V := Prop

set_option linter.defProp false in
/-- The hang `Hangs (earlyAt X) famSpec famPM` at the alias `U`; its value is not exposed. -/
def HU {L : famSpace.Launch} (X : famSpace.Exec L) : U := Hangs (earlyAt X) famSpec famPM

set_option linter.defProp false in
/-- The hang `Hangs (earlyAt X) famSpec famPM` at the alias `V`; its value is not exposed. -/
def HV {L : famSpace.Launch} (X : famSpace.Exec L) : V := Hangs (earlyAt X) famSpec famPM

set_option linter.defProp false in
/-- The hang `Hangs (earlyAt X) famSpec famPM` at `Prop`; its value is not exposed. -/
def HP {L : famSpace.Launch} (X : famSpace.Exec L) : Prop := Hangs (earlyAt X) famSpec famPM

/-- `Empty`, at `Type`; its value is not exposed. -/
def HE : Type := Empty

/-- The one-element list of the hang `Hangs (earlyAt (0 : ℕ)) famSpec famPM`; its value is not
exposed. -/
def HL : List Prop := [Hangs (earlyAt (0 : ℕ)) famSpec famPM]

/-- The type of proofs of the hang `Hangs (earlyAt (0 : ℕ)) famSpec famPM`, lifted to `Type`; its
value is not exposed. -/
def HT : Type := PLift (Hangs (earlyAt (0 : ℕ)) famSpec famPM)

/-- A package of one type. -/
structure Pkg where
  /-- The packaged type. -/
  T : Type

/-- The package of the proofs of the hang `Hangs (earlyAt (0 : ℕ)) famSpec famPM`, lifted to
`Type`; its value is not exposed. -/
def hP : Pkg := ⟨PLift (Hangs (earlyAt (0 : ℕ)) famSpec famPM)⟩

/-- A type with two values. -/
inductive Tag : Type
  | a
  | b

set_option linter.defProp false in
/-- `True` at `Tag.a` and `False` at `Tag.b`, by pattern matching; its value is not exposed. -/
def tagged : Tag → Prop
  | .a => True
  | .b => False

/-- Audit 126 M3's package: a type with a proof that it is the proofs of the hang
`Hangs (earlyAt (0 : ℕ)) famSpec famPM`, lifted to `Type`. -/
opaque dSub : {T : Type // T = PLift (Hangs (earlyAt (0 : ℕ)) famSpec famPM)} := ⟨_, rfl⟩

end GPUCore.Tests.LintHiddenDefs

end
