module

public import GPUCoreTest.LintJoint5
public import GPUCoreTest.LintJoint7
import all GPUCoreTest.Lint

/-!
# The ten declarations round 167 moved from LintJoint5 to LintJoint7, each old proposition checked

Round 167 moved ten declarations from GPUCoreTest/LintJoint5.lean (at b2c390d9, lines 1408 to
1459, namespace `GPUCore.Tests.LintJoint5`) to GPUCoreTest/LintJoint7.lean (namespace
`GPUCore.Tests.LintJoint7`), so their old qualified names are gone (a breaking change of test
names; no alias is kept). Each `example` below has as its type the old declaration's statement,
copied exactly from LintJoint5.lean at b2c390d9 and elaborated as there: inside the old namespace,
with the old file's `open` line and its imports (`GPUCoreTest.LintJoint4`, publicly through
LintJoint5, and `import all GPUCoreTest.Lint`). Its proof is one term, the moved theorem of
LintJoint7 applied to the same arguments, so each old proposition is the proposition of the moved
theorem with no conversion. This module declares nothing.
-/

public section

namespace GPUCore.Tests.LintJoint5

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint GPUCore.Tests.LintJoint4

-- GPUCore.Tests.LintJoint5.p18_refuted is GPUCore.Tests.LintJoint7.p18_refuted
example (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) :
    (S X → ((∃ _ : Unit, S X) → Q X) → ¬ Q X → False) ∧
    (S X → ((∃ _ : Bool, S X) → Q X) → ¬ Q X → False) ∧
    (S X → ((∃ _ : ℕ, S X) → Q X) → ¬ Q X → False) ∧
    (S X → ((∃ _ : Fin 1, S X) → Q X) → ¬ Q X → False) ∧
    (S X → ((∃ _ : PUnit.{1}, S X) → Q X) → ¬ Q X → False) :=
  GPUCore.Tests.LintJoint7.p18_refuted S Q X

-- GPUCore.Tests.LintJoint5.q18_hold is GPUCore.Tests.LintJoint7.q18_hold
example :
    (∃ (S Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      S X ∧ ((∃ _ : Empty, S X) → Q X) ∧ ¬ Q X) ∧
    (∃ (Q : famSpace.Exec () → Prop) (P : famSpace.Exec () → Unit → Prop),
      ∀ X : famSpace.Exec (), ((∃ x, P X x) → Q X) ∧ ¬ Q X) :=
  GPUCore.Tests.LintJoint7.q18_hold

-- GPUCore.Tests.LintJoint5.p18_unit_skn is GPUCore.Tests.LintJoint7.p18_unit_skn
example (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : Unit, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := GPUCore.Tests.LintJoint7.p18_unit_skn S Q X _s _k _nq

-- GPUCore.Tests.LintJoint5.p18_unit_kns is GPUCore.Tests.LintJoint7.p18_unit_kns
example (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_k : (∃ _ : Unit, S X) → Q X) (_nq : ¬ Q X) (_s : S X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := GPUCore.Tests.LintJoint7.p18_unit_kns S Q X _k _nq _s

-- GPUCore.Tests.LintJoint5.p18_bool_skn is GPUCore.Tests.LintJoint7.p18_bool_skn
example (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : Bool, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := GPUCore.Tests.LintJoint7.p18_bool_skn S Q X _s _k _nq

-- GPUCore.Tests.LintJoint5.p18_nat_skn is GPUCore.Tests.LintJoint7.p18_nat_skn
example (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : ℕ, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := GPUCore.Tests.LintJoint7.p18_nat_skn S Q X _s _k _nq

-- GPUCore.Tests.LintJoint5.p18_fin_skn is GPUCore.Tests.LintJoint7.p18_fin_skn
example (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : Fin 1, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := GPUCore.Tests.LintJoint7.p18_fin_skn S Q X _s _k _nq

-- GPUCore.Tests.LintJoint5.p18_punit_skn is GPUCore.Tests.LintJoint7.p18_punit_skn
example (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : PUnit.{1}, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM :=
  GPUCore.Tests.LintJoint7.p18_punit_skn S Q X _s _k _nq

-- GPUCore.Tests.LintJoint5.q18_empty_skn is GPUCore.Tests.LintJoint7.q18_empty_skn
example (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : Empty, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM :=
  GPUCore.Tests.LintJoint7.q18_empty_skn S Q X _s _k _nq

-- GPUCore.Tests.LintJoint5.q18_unitp_kn is GPUCore.Tests.LintJoint7.q18_unitp_kn
example (Q : famSpace.Exec () → Prop)
    (P : famSpace.Exec () → Unit → Prop) (X : famSpace.Exec ()) (_k : (∃ x, P X x) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (Q, P)) famSpec famPM := GPUCore.Tests.LintJoint7.q18_unitp_kn Q P X _k _nq

end GPUCore.Tests.LintJoint5

end
