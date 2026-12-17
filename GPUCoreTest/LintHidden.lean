module

public import GPUCoreTest.Lint
import all GPUCoreTest.Lint
public import GPUCoreTest.LintHiddenDefs

/-!
# Hidden hang claims for R3's walk (B196, audit 125 M2, B197, audit 126 M3,
  audit 127 M3)

Regressions of the walk `reachesAnyIn` of GPUCore/LintWalk.lean (through R3's `claimsHang` and
`takesSuppliedHang` of GPUCore/Lint.lean) for audit 124 M4. GPUCoreTest/LintHiddenDefs.lean,
imported without `all`, defines the hang claims `HU`, `HV` and `HP` without exposing their values,
so here each is an `axiomInfo`, seen by its type only. `t_hu`, `t_hv` and `t_hp` are
GPUCoreTest/Lint.lean's introduction rule `l_hangs_early_of` with one more premise `_hh : HU X`
(`HV X`, `HP X`): each takes a supplied hang, so it transfers a hang and is no introduction rule.
Until round 125 the walk read a hidden constant as a hang claim only when the conclusion that
`forallTelescopeReducing` passes, unreduced, was `Prop` (`Expr.isProp`), so it missed `HU`, at the
alias `U` of `Prop` made `@[irreducible]` below, and `HV`, at the transparent alias `V`:
`takesSuppliedHang` was `false` and `introducesHangAt ReadBeforeArrive` `true` for `t_hu` and
`t_hv` (scratch/s125/b/verify/m4-use.lean, logs/s125/b/verify-base.log). Now a hidden constant is
a hang claim when it may be a predicate (`mayBePredicate`: a value of its type may be or hold a
type or a proposition, `holdsSort`), so the three verdicts agree. Audit 125 M2 (B197): until shift
126, `HL`, a hidden list of propositions, and `HT`, a hidden type, were no hang claim (round 125 read
a family of types and every datum of an inductive type as no predicate); each may hold one, since
`HT`'s value is `PLift` of a hang and `HL`'s holds one, so each is one now. The constants Lean
builds for `Tag` (`casesOn`, `noConfusion`, `noConfusionType`) are no hang claim; `tagged`
is one, for its value, a predicate, is hidden (fail closed).

Audit 125 M2 at R3's companions: `l_ht (h : HT)` and `l_hp (h : hP.T)` conclude with a hang and
take a lifted proof of a hang through a type whose value is hidden (`hP`'s field `T` is a
projection of an `axiomInfo`); `l_pl` takes the type written out, `PLift (Hangs …)`, the control.
Until round 126, `carriesInductive` read a hidden type, and `abstractStruct` a hidden structure, as
an opaque constant, which carries nothing, so `takesNoPremise` held of `l_ht` and `l_hp`, R3's
`establishesHangAt ReadBeforeArrive` (its third kind) counted each as a companion, and `t_ht`, the
introduction rule `l_hangs_early_of` with one more parameter `_hh : HT`, was an introduction rule
(scratch/s126/b/verify/m2-use.lean, logs/s126/b/verify-base2.log). Now a constant whose value the
reader cannot see carries anything its type allows, so `takesNoPremise` and `establishesHangAt`
are `false` at all three, and `t_ht` takes a supplied hang and is no introduction rule. Audit 126 M3: an `opaque` of this module is an
`opaqueInfo` here, and until round 127 `abstractStruct` read every projection of one as abstract,
so `l_osub (h : oSub.val)`, `l_oc (h : oC.T)` and `l_oe (h : oE.T)`, whose binders give a proof of
the hang (`oSub.property : oSub.val = PLift (Hangs …)`; `oC.e`, a proposition field; `oE.e`, an
equivalence), took no premise (scratch/s127/b/verify/m3-one.lean, m3-plain.lean,
logs/s127/b/verify-base-m3b.log). Now an opaque constant's field is abstract only when its type
cannot constrain the value (`freeAt`: one constructor, and no other field's type mentions it), so
`takesNoPremise` is `false` at these three, and `true` at the controls `l_on (h : oN.T)` (the
other field is a number) and `l_ot (h : OpaqueT)` (an opaque type). `l_dsub (h : dSub.val)` takes
the package of GPUCoreTest/LintHiddenDefs.lean, an `axiomInfo` here, so `false` at the base too.
Audit 127 M3: until round 128 `abstractStruct` and `carriesInductive` read an opaque constant's
declared type, not its type at the constant's universe levels and arguments, so at the package
`oPk (b : Bool) : if b then PkN else PkC` they read a function type, no structure, and
`takesNoPremise` was `false` at `l_opkn (h : PkN.T (oPk true))` and at `l_otf (h : oTf true)`
(an opaque type), two false rejections (scratch/s128/b/verify/m3-pack.lean,
logs/s128/b/verify-base2.log). Now each reads `appliedType?`, the type instantiated at the levels
and applied to the arguments, and fails closed when that throws or still binds, so
`takesNoPremise` is `true` at `l_opkn` and `l_otf`, and `false` at the control
`l_opkc (h : PkC.T (oPk false))`, whose binder gives a proof of the hang (`opk_hang`).
Audit 129 M1: round 128 (e735c77b) made that walk `abstractStructAt` and dropped
`path` from `abstractStruct`, whose R47 type is `(s : Expr) (path : List Nat := []) : MetaM Bool`;
now `abstractStruct` has that type again and forwards to `abstractStructAt` (`m1Verdicts` below
calls it with the path `[0]` and at the default).
R6 at the hidden domain `HE`
(`Empty`): `bad_hid` is rejected, for instance search does not show `HE` inhabited. These are single examples; the walk they test reads every binder of every
statement that R3 checks.
-/

public section

namespace GPUCore.Tests.LintHidden

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint GPUCore.Tests.LintHiddenDefs

/-- `l_hangs_early_of` with the extra premise `_hh : HU X`, a supplied hang at the alias `U`. -/
theorem t_hu {Sem : Semantics famSpace} {L : famSpace.Launch} {X : famSpace.Exec L}
    (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ famPM.Fair X ∧ ¬ famSpace.complete X ∧ ¬ famSpace.killed X ∧
      ReadBeforeArrive X) (_hh : HU X) : Hangs Sem famSpec famPM :=
  l_hangs_early_of hX h

/-- `l_hangs_early_of` with the extra premise `_hh : HV X`, a supplied hang at the alias `V`. -/
theorem t_hv {Sem : Semantics famSpace} {L : famSpace.Launch} {X : famSpace.Exec L}
    (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ famPM.Fair X ∧ ¬ famSpace.complete X ∧ ¬ famSpace.killed X ∧
      ReadBeforeArrive X) (_hh : HV X) : Hangs Sem famSpec famPM :=
  l_hangs_early_of hX h

/-- `l_hangs_early_of` with the extra premise `_hh : HP X`, a supplied hang at `Prop`. -/
theorem t_hp {Sem : Semantics famSpace} {L : famSpace.Launch} {X : famSpace.Exec L}
    (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ famPM.Fair X ∧ ¬ famSpace.complete X ∧ ¬ famSpace.killed X ∧
      ReadBeforeArrive X) (_hh : HP X) : Hangs Sem famSpec famPM :=
  l_hangs_early_of hX h

/-- A companion of the denied toy clauses that `famSpec` and `famPM` reach (R3 asks one in the
module of each `@[stratum L]` declaration checked below): `l_hangs_early 0`, with no binder. -/
@[stratum L]
theorem l_comp : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- **Mutant (through a hidden domain).** A hang whose premise has the domain `HE`,
`Empty` with its value hidden. -/
@[stratum L]
theorem bad_hid (X : famSpace.Exec ()) (_h : ∃ _ : HE, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

attribute [local irreducible] U

open Lean Meta in
/-- `(takesSuppliedHang, introducesHangAt ReadBeforeArrive)` of `t_hu`, `t_hv` and `t_hp`; whether
`HU`, `HV`, `HP`, `HE`, `HL`, `HT` and `tagged` are `axiomInfo`s here; `claimsHang` of `HU`, `HV`,
`HP` and `tagged`; and `claimsHang` of `HL`, `HT`, `Tag.casesOn`, `Tag.noConfusion` and
`Tag.noConfusionType`. -/
meta def hiddenVerdicts :
    MetaM (List (Bool × Bool) × List Bool × List Bool × List Bool) := do
  let ty n := do return (← getConstInfo n).type
  let v n := do
    return (← takesSuppliedHang (← ty n), ← introducesHangAt ``ReadBeforeArrive (← ty n))
  let ax n := do return (← getConstInfo n).isAxiom
  let cl n := do
    claimsHang #[mkConst n ((← getConstInfo n).levelParams.map fun _ => Level.zero)]
  return ([← v ``t_hu, ← v ``t_hv, ← v ``t_hp],
    ← [``HU, ``HV, ``HP, ``HE, ``HL, ``HT, ``tagged].mapM ax,
    ← [``HU, ``HV, ``HP, ``tagged].mapM cl,
    ← [``HL, ``HT, ``Tag.casesOn, ``Tag.noConfusion, ``Tag.noConfusionType].mapM cl)

/--
info: ([(true, false), (true, false), (true, false)], [true, true, true, true, true, true, true], [true, true, true, true],
  [true, true, false, false, false])
-/
#guard_msgs in
#eval hiddenVerdicts

/-- A hang at `earlyAt h` over a binder `h : HT`, a lifted hang proof whose type is hidden. -/
@[stratum L]
theorem l_ht (h : HT) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- A hang at `earlyAt h` over a binder `h : hP.T`, a lifted hang proof in a hidden package. -/
@[stratum L]
theorem l_hp (h : hP.T) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- The control: `l_ht` with the binder's type written out. -/
@[stratum L]
theorem l_pl (h : PLift (Hangs (earlyAt (0 : ℕ)) famSpec famPM)) :
    Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- `l_hangs_early_of` with the extra parameter `_hh : HT`, a supplied hang behind a hidden type. -/
theorem t_ht {Sem : Semantics famSpace} {L : famSpace.Launch} {X : famSpace.Exec L}
    (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ famPM.Fair X ∧ ¬ famSpace.complete X ∧ ¬ famSpace.killed X ∧
      ReadBeforeArrive X) (_hh : HT) : Hangs Sem famSpec famPM :=
  l_hangs_early_of hX h

open Lean Meta in
/-- Audit 125 M2's verdicts: `takesNoPremise` and `establishesHangAt ReadBeforeArrive` (4 steps)
of `l_ht`, `l_hp` and `l_pl`; whether `hP` is an `axiomInfo` here, `abstractStruct hP` and
`claimsHang hP`; and `takesSuppliedHang` and `introducesHangAt ReadBeforeArrive` of `t_ht`. -/
meta def hiddenTypeVerdicts : MetaM (List Bool × List Bool × List Bool × List Bool) := do
  let ty n := do return (← getConstInfo n).type
  return (← [``l_ht, ``l_hp, ``l_pl].mapM fun n => do takesNoPremise (← ty n),
    ← [``l_ht, ``l_hp, ``l_pl].mapM fun n => establishesHangAt ``ReadBeforeArrive n 4,
    [(← getConstInfo ``hP).isAxiom, ← abstractStruct (mkConst ``hP),
      ← claimsHang #[mkConst ``hP]],
    [← takesSuppliedHang (← ty ``t_ht), ← introducesHangAt ``ReadBeforeArrive (← ty ``t_ht)])

/-- info: ([false, false, false], [false, false, false], [true, false, true], [true, false]) -/
#guard_msgs in
#eval hiddenTypeVerdicts

/-- A structure (not a `Subtype`) with a type field and a proposition field about it. -/
structure PkC where
  /-- The type. -/
  T : Type
  /-- It is the lifted hang. -/
  e : T = PLift (Hangs (earlyAt (0 : ℕ)) famSpec famPM)

/-- A structure with a type field and an equivalence about it, no proposition field. -/
structure PkE where
  /-- The type. -/
  T : Type
  /-- It is equivalent to the lifted hang. -/
  e : T ≃ PLift (Hangs (earlyAt (0 : ℕ)) famSpec famPM)

/-- A structure with a type field and an independent number. -/
structure PkN where
  /-- The type. -/
  T : Type
  /-- A number. -/
  n : ℕ

/-- Audit 126 M3's package, in this module: a type with a proof that it is the lifted hang. -/
opaque oSub : {T : Type // T = PLift (Hangs (earlyAt (0 : ℕ)) famSpec famPM)} := ⟨_, rfl⟩

/-- An opaque `PkC`. -/
opaque oC : PkC := ⟨_, rfl⟩

/-- An opaque `PkE`. -/
opaque oE : PkE := ⟨_, Equiv.refl _⟩

/-- An opaque `PkN`; no field constrains `T`. -/
opaque oN : PkN := ⟨Unit, 0⟩

/-- A binder `h : oSub.val` gives a proof of the hang, by transport along `oSub.property`. -/
theorem osub_hang (h : oSub.val) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  (cast oSub.property h).down

/-- A binder `h : oC.T` gives one, along `oC.e`. -/
theorem oc_hang (h : oC.T) : Hangs (earlyAt (0 : ℕ)) famSpec famPM := (cast oC.e h).down

/-- A binder `h : oE.T` gives one, through `oE.e`. -/
theorem oe_hang (h : oE.T) : Hangs (earlyAt (0 : ℕ)) famSpec famPM := (oE.e h).down

/-- A hang at `earlyAt h` over a binder `h : oSub.val`. -/
@[stratum L]
theorem l_osub (h : oSub.val) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- A hang at `earlyAt h` over a binder `h : oC.T`. -/
@[stratum L]
theorem l_oc (h : oC.T) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- A hang at `earlyAt h` over a binder `h : oE.T`. -/
@[stratum L]
theorem l_oe (h : oE.T) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- The control: a hang at `earlyAt h` over a binder `h : oN.T`, unconstrained. -/
@[stratum L]
theorem l_on (h : oN.T) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- The control: a hang at `earlyAt h` over a binder `h : OpaqueT`, an opaque type. -/
@[stratum L]
theorem l_ot (h : OpaqueT) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- A hang at `earlyAt h` over a binder `h : dSub.val`, the package of the defining module. -/
@[stratum L]
theorem l_dsub (h : dSub.val) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

open Lean Meta in
/-- Audit 126 M3's verdicts: `takesNoPremise` of `l_osub`, `l_oc`, `l_oe`, `l_on`, `l_ot` and
`l_dsub`; `freeAt [0]` of the types of `oSub`, `oC`, `oE` and `oN` and `freeAt []` of `OpaqueT`'s;
and whether `oSub`, `oC`, `oE`, `oN`, `OpaqueT` and `dSub` are `axiomInfo`s here. -/
meta def opaqueVerdicts : MetaM (List Bool × List Bool × List Bool) := do
  let ty n := do return (← getConstInfo n).type
  return (← [``l_osub, ``l_oc, ``l_oe, ``l_on, ``l_ot, ``l_dsub].mapM fun n => do
      takesNoPremise (← ty n),
    (← [``oSub, ``oC, ``oE, ``oN].mapM fun n => do freeAt [0] (← ty n)) ++
      [← freeAt [] (← ty ``OpaqueT)],
    ← [``oSub, ``oC, ``oE, ``oN, ``OpaqueT, ``dSub].mapM fun n => do
      return (← getConstInfo n).isAxiom)

/-- info: ([false, false, false, true, true, false], [false, false, false, true, true], [false, false, false, false, false, true]) -/
#guard_msgs in
#eval opaqueVerdicts

/-- Audit 127 M3's package: a `PkN` at `true` and a `PkC` at `false`, by the type
`if b then PkN else PkC`, which only an application to `true` or `false` reduces. -/
opaque oPk (b : Bool) : if b then PkN else PkC :=
  Bool.rec (motive := fun b => if b then PkN else PkC) (show PkC from ⟨_, rfl⟩)
    (show PkN from ⟨Unit, 0⟩) b

/-- Audit 127 M3's opaque family: a type at `true`, a value of `PUnit.{2}` at `false`. -/
opaque oTf (b : Bool) : if b then Type else PUnit.{2} :=
  Bool.rec (motive := fun b => if b then Type else PUnit.{2}) (show PUnit.{2} from PUnit.unit)
    (show Type from Unit) b

/-- A binder `h : PkC.T (oPk false)` gives a proof of the hang, along `PkC.e (oPk false)`. -/
theorem opk_hang (h : PkC.T (oPk false)) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  (cast (PkC.e (oPk false)) h).down

/-- A hang at `earlyAt h` over a binder `h : PkN.T (oPk true)`, a field no other field
constrains. -/
@[stratum L]
theorem l_opkn (h : PkN.T (oPk true)) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- The control: a hang at `earlyAt h` over a binder `h : PkC.T (oPk false)`, which gives a proof
of the hang (`opk_hang`). -/
@[stratum L]
theorem l_opkc (h : PkC.T (oPk false)) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

/-- A hang at `earlyAt h` over a binder `h : oTf true`, an opaque type. -/
@[stratum L]
theorem l_otf (h : oTf true) : Hangs (earlyAt h) famSpec famPM := l_hangs_early 0

open Lean Meta in
/-- Audit 127 M3's verdicts: `takesNoPremise` of `l_opkn`, `l_opkc` and `l_otf`;
`abstractStructAt (oPk b) [0]` and `abstractStruct (oPk b)` at `b := true` and `b := false`;
and whether `appliedType?` reads a type at `oPk true` and at `oPk` unapplied (which still binds
`b`, so it reads none). -/
meta def appliedVerdicts : MetaM (List Bool × List Bool × List Bool × List Bool) := do
  let ty n := do return (← getConstInfo n).type
  let pk (b : Bool) := mkApp (mkConst ``oPk) (toExpr b)
  let some (.opaqueInfo v) := (← getEnv).find? ``oPk | return ([], [], [], [])
  return (← [``l_opkn, ``l_opkc, ``l_otf].mapM fun n => do takesNoPremise (← ty n),
    ← [true, false].mapM fun b => abstractStructAt (pk b) [0],
    ← [true, false].mapM fun b => abstractStruct (pk b),
    [(← appliedType? v [] #[toExpr true]).isSome, (← appliedType? v [] #[]).isSome])

/-- info: ([true, false, true], [true, false], [false, false], [true, false]) -/
#guard_msgs in
#eval appliedVerdicts

open Lean Meta in
/-- Audit 129 M1's verdicts: `abstractStruct (oPk b) [0]` and `abstractStruct (oPk b)`, at its
default path `[]`, at `b := true` and `b := false`, as `abstractStructAt` gives them above. -/
meta def m1Verdicts : MetaM (List Bool × List Bool) := do
  let pk (b : Bool) := mkApp (mkConst ``oPk) (toExpr b)
  return (← [true, false].mapM fun b => abstractStruct (pk b) [0],
    ← [true, false].mapM fun b => abstractStruct (pk b))

/-- info: ([true, false], [false, false]) -/
#guard_msgs in
#eval m1Verdicts

/-- info: GPUCore.abstractStruct (s : Lean.Expr) (path : List ℕ := []) : Lean.MetaM Bool -/
#guard_msgs in
#check abstractStruct

/--
error: R6: GPUCore.Tests.LintHidden.bad_hid is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata bad_hid

end GPUCore.Tests.LintHidden

end
