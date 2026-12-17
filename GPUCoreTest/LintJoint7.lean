module

public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# Rule R6 at a witness shown inhabited, the outer lints in a module of their own (B257)

The outer lints of audit 156 M4's lists, moved here from the end of GPUCoreTest/LintJoint5.lean
in round 167 with their fixtures (renamed from `GPUCore.Tests.LintJoint5` to this module's
namespace; the statements and the verdicts are unchanged). Rule R3 asks a companion of each clause
among the declarations of the linted declaration's own module (`companions`, GPUCore/Lint.lean),
so each lint runs `establishesHangAt` at every `@[stratum L]` or `@[stratum E]` declaration of its
module whose footprint holds the clause: at the end of LintJoint5 each of these eight lints made 112
such calls (the campaign root's logs/s165/a/g5c-h2.log) and used 99.35% to 99.55% of the default
heartbeat limit (200000) at round 166's base (logs/s166/a/g5-base.log), so a cost increase under
one percent in any check turned their verdicts into timeouts (BUGS B257). Here the module holds the
companion `l_comp` and the eight fixtures only.

Every `p18_` fixture takes the list `[s : S X, k : (∃ _ : W, S X) → Q X, nq : ¬ Q X]` at a witness
type `W` that no other field mentions (`Unit` in two orders, `Bool`, `ℕ`, `Fin 1`, `PUnit`), true
of no `X` (`p18_refuted`), and is rejected: a data field left open is given when its type is shown
inhabited (`domainShownInhabited`, GPUCore/LintWalk.lean), so `nq (k ⟨w, s⟩)` refutes the list.
Each `q18_` control, whose premises hold together (`q18_hold`), is accepted: the witness type
`Empty`, and a `Unit` witness that the field `P X x` mentions, with no fact for it. The check
`jointGoals` on the same lists, in every order, stays GPUCoreTest/LintJoint5.lean's.
-/

public section

namespace GPUCore.Tests.LintJoint7

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint

/-- A companion of rule R3 in this module: a hang with no premise. -/
@[stratum L]
theorem l_comp : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Every `p18_` list is **true of no `X`**: at every `S`, `Q` and `X`, the list
`[S X, (∃ _ : W, S X) → Q X, ¬ Q X]` at each witness type `W` (`Unit`, `Bool`, `ℕ`, `Fin 1`,
`PUnit`) implies `False`, by `nq (k ⟨w, s⟩)` with `w` any value of `W`. -/
theorem p18_refuted (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) :
    (S X → ((∃ _ : Unit, S X) → Q X) → ¬ Q X → False) ∧
    (S X → ((∃ _ : Bool, S X) → Q X) → ¬ Q X → False) ∧
    (S X → ((∃ _ : ℕ, S X) → Q X) → ¬ Q X → False) ∧
    (S X → ((∃ _ : Fin 1, S X) → Q X) → ¬ Q X → False) ∧
    (S X → ((∃ _ : PUnit.{1}, S X) → Q X) → ¬ Q X → False) :=
  ⟨fun s k nq => nq (k ⟨(), s⟩), fun s k nq => nq (k ⟨false, s⟩), fun s k nq => nq (k ⟨0, s⟩),
    fun s k nq => nq (k ⟨0, s⟩), fun s k nq => nq (k ⟨PUnit.unit, s⟩)⟩

/-- Every `q18_` control's premises **hold together**: some predicates make them true at every `X`
(the list at the witness type `Empty`; the `Unit` list with `P X x` for `S X`, no fact for it). -/
theorem q18_hold :
    (∃ (S Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      S X ∧ ((∃ _ : Empty, S X) → Q X) ∧ ¬ Q X) ∧
    (∃ (Q : famSpace.Exec () → Prop) (P : famSpace.Exec () → Unit → Prop),
      ∀ X : famSpace.Exec (), ((∃ x, P X x) → Q X) ∧ ¬ Q X) :=
  ⟨⟨fun _ => True, fun _ => False, fun _ => ⟨trivial, fun ⟨e, _⟩ => e.elim, id⟩⟩,
    ⟨fun _ => False, fun _ _ => False, fun _ => ⟨fun ⟨_, h⟩ => h, id⟩⟩⟩

/-- Audit 156 M4: the review's list, the witness type `Unit`, order skn. -/
@[stratum L] theorem p18_unit_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : Unit, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 156 M4: the review's list, the witness type `Unit`, order kns. -/
@[stratum L] theorem p18_unit_kns (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_k : (∃ _ : Unit, S X) → Q X) (_nq : ¬ Q X) (_s : S X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 156 M4: the witness type `Bool`, order skn. -/
@[stratum L] theorem p18_bool_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : Bool, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 156 M4: the witness type `ℕ`, order skn. -/
@[stratum L] theorem p18_nat_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : ℕ, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 156 M4: the witness type `Fin 1`, order skn. -/
@[stratum L] theorem p18_fin_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : Fin 1, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 156 M4: the witness type `PUnit`, order skn. -/
@[stratum L] theorem p18_punit_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : PUnit.{1}, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the witness type `Empty` (`k`'s domain not given), order skn. -/
@[stratum L] theorem q18_empty_skn (S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_s : S X) (_k : (∃ _ : Empty, S X) → Q X) (_nq : ¬ Q X)
    : Hangs (earlyAt (S, Q)) famSpec famPM := l_hangs_early 0
/-- Control: a `Unit` witness that the field `P X x` mentions, with no fact for it, order kn. -/
@[stratum L] theorem q18_unitp_kn (Q : famSpace.Exec () → Prop)
    (P : famSpace.Exec () → Unit → Prop) (X : famSpace.Exec ()) (_k : (∃ x, P X x) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (Q, P)) famSpec famPM := l_hangs_early 0

/--
info: R6: GPUCore.Tests.LintJoint7.p18_unit_skn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint7.p18_unit_kns is @[stratum L], concludes with a hang and takes the hypotheses _k
---
info: R6: GPUCore.Tests.LintJoint7.p18_bool_skn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint7.p18_nat_skn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint7.p18_fin_skn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint7.p18_punit_skn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: GPUCore.Tests.LintJoint7.q18_empty_skn: no violation
---
info: GPUCore.Tests.LintJoint7.q18_unitp_kn: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p18_unit_skn, ``p18_unit_kns, ``p18_bool_skn, ``p18_nat_skn, ``p18_fin_skn,
      ``p18_punit_skn, ``q18_empty_skn, ``q18_unitp_kn] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

end GPUCore.Tests.LintJoint7

end
