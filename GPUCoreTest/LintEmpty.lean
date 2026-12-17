module

public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# R6 at a premise with an empty data domain or field (  audit 127 H6), and evidence on other axioms
 , and a guard at a function type with an inhabited domain, at a
  data type that holds one and at a data type with an alternative that cannot be
  built

Regressions of rule R6 of GPUCore/Lint.lean (`hangEvidenceGaps`, through `aboutWitnessesAlone`
of GPUCore/LintWalk.lean) for audit 124 H3. Until round 125, `aboutWitnesses` skipped an
existential's domain and a structure premise's field whenever a variable of it was data
(`isData`), so a premise such as `∃ _ : Empty, X = X` was about the witness `X`, though no proof
of it exists, and R6 accepted a hang statement that takes it: a statement that holds vacuously.
The six declarations below conclude with a hang and take such a premise, each over the execution
`X : famSpace.Exec ()`:

1. `bad_empty (h : ∃ _ : Empty, X = X)`;
2. `bad_fin0 (h : ∃ _ : Fin 0, X = X)`;
3. `bad_sub (h : ∃ _ : {n : ℕ // n < 0}, X = X)`;
4. `bad_void (h : ∃ _ : Void0, X = X)`, `Void0` an inductive type with no constructor;
5. `bad_alias (h : ∃ _ : EAlias, X = X)`, `EAlias := Empty` made `@[irreducible]` below;
6. `bad_field (h : EF X)`, where the one-constructor inductive proposition `EF X` has the fields
   `eq : X = X` and `e : Empty`.

At the base 64a2dff1, R6 accepted each (scratch/s125/b/verify/h3-*.lean,
logs/s125/b/verify-base.log). Now a data domain or field outside a guard counts only when
instance search shows it inhabited (`provablyInhabited`) or the statement leaves it abstract
(`leftAbstract`); otherwise it is read as a proposition, which these, about no witness, are not.
So R6 rejects all six. The controls: `ctl_false (h : ∃ _ : False, X = X)` is
rejected at the base as now, and `good_nat (h : ∃ n : ℕ, n = n ∧ X = X)` and `good_field
(h : NF X)`, whose data domain and field `ℕ` are shown inhabited, are accepted at both.

Audit 125 H3: until round 126, an application about a witness that neither unfolds nor is a
non-dependent structure was accepted whatever it was, so a data domain that mentions the witness
and is not shown inhabited was accepted there. Each of these six took such a premise, over
`X : famSpace.Exec ()`, and R6 accepted it at the base 837b6c7c
(scratch/s126/b/verify/h3-*.lean, logs/s126/b/verify-base.log, logs/s126/b/verify-base3.log):

7. `bad_voidat (_h : ∃ _ : VoidAt X, X = X)`, `VoidAt` an inductive family with no constructor;
8. `bad_at1 (_h : ∃ _ : At 1 X, X = X)`, `At`'s one constructor `z X : At 0 X`;
9. `bad_vfield (_h : VF X)`, the one-constructor proposition `VF X` with the field `v : VoidAt X`;
10. `bad_nested (_h : ∃ _ : Fin 1 × VoidAt X, X = X)`;
11. `bad_nop (_h : NoP X)`, `NoP` an inductive predicate with no constructor;
12. `bad_at0 (_h : ∃ _ : At 0 X, X = X)`: `At 0 X` has the value `z X`, but no instance shows it.

Now that point accepts a type only when it is guarded, shown a proposition, shown inhabited or
left abstract, and an inductive type with no constructor only when guarded, so R6 rejects all
six; the sixth is the fail-closed cost, a change of R6's acceptance at a premise that does hold.
The positive controls: `good_nat` above (a data domain `ℕ` and a body about `X`), `good_ati
(_h : ∃ _ : AtI 0 X, X = X)`, `AtI` as `At` with an instance `Nonempty (AtI 0 X)`, and `good_box
(_h : ∃ _ : BoxAt X, X = X)`, `mk X : BoxAt X`, which Lean makes a structure with the parameter `X`
(it promotes a uniform index to a parameter) and no field, are accepted at the base and now. The
known false accept (STATE D75) until round 137: `res_atp (_h : AtP 1 X)`, `AtP` an inductive
predicate whose one constructor is `z X : AtP 0 X`, was accepted, as `X ≠ X` is; R6 rejects it
since audit 136 H2 (the last guard). These are single examples; the rule they test
covers every premise of every declaration R3 and R6 check.

Audit 126 H6: until round 127, a hypothesis that mentions a witness was a guard in a data domain
as in a proposition, so in the function type `(X = X) → VoidAt X` the constructorless `VoidAt X`
was accepted under the guard `X = X`, though the type has no value (apply a function to `rfl`).
Each of these four took such a premise and R6 accepted it at the base ac0e4b1b
(scratch/s127/b/verify/h6-review.lean, h6-shapes.lean, logs/s127/b/verify-base.log):

13. `bad_fguard (_h : ∃ _ : ((X = X) → VoidAt X), X = X)`, the review's shape;
14. `bad_fguard2 (_h : ∃ _ : (X = X → X = X → VoidAt X), X = X)`;
15. `bad_ffield (_h : FG X)`, the one-constructor proposition `FG X` with the fields `eq : X = X`
    and `f : X = X → VoidAt X`;
16. `bad_fsfield (_h : ∃ _ : SG X, X = X)`, the structure `SG X` with the field
    `f : X = X → VoidAt X`.

Now a hypothesis is a guard only in an implication shown a proposition, and a function type that is
not one is accepted when its binder's type is provably empty or else read as its codomain, so R6
rejects all four. The positive controls, accepted at the base and now: `good_fne (_h : ∃ _ :
(X ≠ X → VoidAt X), X = X)`, whose domain has the value `fun h => absurd rfl h` and whose binder's
type `X ≠ X` simp shows empty, and `good_fnat (_h : ∃ _ : (X = X → ℕ), X = X)`, shown inhabited; and
the guarded shapes of a proposition, read as negations of a property of `X` (STATE D75's residual,
like `X ≠ X`): `res_not (_h : ¬ (X = X))` (rejected since round 136, audit 135 H5: its guard
`X = X` cannot fail) and `res_outer (_h : X = X → ∃ _ : VoidAt X, X = X)` (rejected since shift
135, audit 134 H4: a data type shown to have no value is no way out under a guard).

Audit 127 H6: until round 128, a local bound by a universal or a function type whose type mentions
a witness was read as a witness the premise fixes, and a type headed by it, or by a projection of
it, as left abstract (`leftAbstract`), so in `(p : Pick X) → p.T`, with `Pick X` a structure with the
field `T : Type`, the codomain `p.T` was accepted, though the caller picks `p := ⟨Empty⟩`. Each of
these nine took such a premise, over `X : famSpace.Exec ()`, and R6 accepted it at the base
fa203693 (scratch/s128/b/verify/h6-review.lean, h6-shapes.lean, h6-app.lean,
logs/s128/b/verify-base.log, verify-base3.log, verify-base4.log); `PickN X` has the field `n : ℕ`:

17. `bad_pick (_h : ∃ _ : ((p : Pick X) → p.T), X = X)`, the review's shape;
18. `bad_pickfin (_h : ∃ _ : ((p : PickN X) → Fin p.n), X = X)`;
19. `bad_pick2 (_h : ∃ _ : ((p q : Pick X) → p.T × q.T), X = X)`;
20. `bad_pickapp (_h : ∃ _ : ((G : Pick X → Type) → G ⟨Unit⟩), X = X)`;
21. `bad_fnbox (_h : ∃ _ : FnBox X, X = X)`, the structure `FnBox X` with the field
    `f : (p : Pick X) → p.T`;
22. `bad_fnp (_h : FnP X)`, the proposition `FnP X` with the fields `eq : X = X` and that `f`;
23. `bad_allpick (_h : ∀ p : Pick X, ∃ _ : p.T, X = X)`;
24. `bad_allne (_h : ∀ p : Pick X, Nonempty p.T)`;
25. `bad_allfin (_h : ∀ p : PickN X, ∃ _ : Fin p.n, X = X)`.

Now such a local is an input of the walk (`aboutWitnessesOf`): a type that mentions one is never
left abstract, and a data type that mentions one passes only when guarded or shown inhabited, so
R6 rejects all nine. Mutant 26 is the fail-closed cost, a change of R6's acceptance at a premise
that does hold: `bad_pickfam (F : ℕ → Type) (_h : ∃ _ : ((p : PickN X) → F p.n), X = X)`, at a
parameter `F` that the conclusion uses, holds at `F := fun _ => Unit` and was accepted at the base
(`s_fixed` of h6-shapes.lean); `F p.n` is no type shown inhabited at every `p`, and R6 rejects it.
The positive controls, accepted at the base and now: `good_plist (_h : ∃ _ : ((p : Pick X) →
List p.T), X = X)` and `good_pfin (_h : ∃ _ : ((p : PickN X) → Fin (p.n + 1)), X = X)`, whose
domains instance search shows inhabited (the `#eval` below), and, until round 130, `good_expick
(_h : ∃ p : Pick X, ∃ _ : p.T, X = X)`, whose `p` an existential binds (the prover picks `⟨Unit⟩`,
so `p.T` was left abstract; a fail-closed cost of audit 129 H4 below). The residuals (STATE D75) until round 137, propositions about an input whose type mentions `X`,
false at every `X` and accepted, as `X ≠ X` is: `res_alleq (_h : ∀ p : PickN X, p.n = 0)` and
`res_allneg (_h : ∀ p : Pick X, ¬ Nonempty p.T)`; R6 rejects both since audit 136 H2 (the last
guard).

Audit 129 H4: until round 130, a local bound by an existential or as a field of a structure was a
witness but no input, so a type headed by it (or by a projection of it) was left abstract, though
the rest of the premise may tie it to an input or to a constant. Each of these fourteen took such
a premise, over `X : famSpace.Exec ()`, refuted below (each at every `X`, and mutant 35 at the
parameter `F := fun _ => Empty` only: at `F := fun _ => Unit` its premise holds, the example
below), and R6 accepted it
at the base 872acd96 (scratch/s130/b/verify/h4-linked.lean, logs/s130/b/verify-base.log); `PickA X
:= Pick X` is a definition:

27. `bad_link (_h : ∀ p : Pick X, ∃ q : Pick X, q = p ∧ ∃ _ : q.T, X = X)`, the review's shape;
28. `bad_linkflip`, with `p = q`; 29. `bad_linkheq`, with `HEq q p`; 30. `bad_linkiff`, with
    `(q = p ↔ True)`; 31. `bad_linklet`, with the body `let r := q; ∃ _ : r.T, X = X`;
    32. `bad_linkswap`, with the conjuncts swapped; 33. `bad_linkalias`, with `p : PickA X`;
34. `bad_linkne (_h : ∀ p : Pick X, ∃ q : Pick X, q = p ∧ Nonempty q.T)`;
35. `bad_linkfam (F : ℕ → Type) (_h : ∀ p : PickN X, ∃ q : ℕ, q = p.n ∧ ∃ _ : F q, X = X)`,
    refuted at `F := fun _ => Empty` (and true at `F := fun _ => Unit`);
36. `bad_linkclosed (_h : ∃ q : Pick X, q = ⟨Empty⟩ ∧ ∃ _ : q.T, X = X)`, with no input;
37. `bad_linkneg (_h : ∃ q : Pick X, ¬ Nonempty q.T ∧ ∃ _ : q.T, X = X)`;
38. `bad_linkfin (_h : ∃ n : ℕ, n = 0 ∧ ∃ _ : Fin n, X = X)`;
39. `bad_linkfield (_h : ∀ p : Pick X, LinkP X p)`, the proposition `LinkP X p` with the fields
    `q : Pick X`, `eq : q = p` and `t : q.T`;
40. `bad_linktfield (_h : LinkT X)`, the proposition `LinkT X` with the fields `T : Type`,
    `eq : T = Empty` and `x : T`.

Now such a local is an input of the walk as well (`aboutWitnessesOf`), so a data type that
mentions it passes only when guarded or shown inhabited at each of its values, and R6 rejects all
fourteen. The fail-closed cost, premises that hold and that R6 accepted at the base and now
rejects: `good_expick` above and `cost_linkfree (_h : ∀ _ : Pick X, ∃ q : Pick X, ∃ _ : q.T,
X = X)`. The positive controls, accepted at the base and now: `good_nat`, `good_linkfin (_h : ∃ n :
ℕ, n = 0 ∧ ∃ _ : Fin (n + 1), X = X)` and `good_linklist (_h : ∀ p : Pick X, ∃ q : Pick X, q = p
∧ ∃ _ : List q.T, X = X)`, whose types instance search shows inhabited at every value. Until
round 131 the residual (STATE D75) `res_implink (_h : ∀ p q : Pick X, q = p → ∃ _ : q.T, X = X)`,
false at every `X`, was accepted, as its conclusion is guarded by `q = p`, as `res_outer`'s is by
`X = X`.

Audit 130 M2: until round 131 a guard passed any data type, so R6 accepted these three, each false
at every `X` (scratch/s131/b/verify/m2-base.lean, logs/s131/b/base2.log, at the base 5ee8bdaf):

41. `res_implink`, above (the name it had as the residual);
42. `bad_guardpick (_h : ∀ p : Pick X, X = X → ∃ _ : p.T, X = X)`;
43. `bad_guardfield (_h : X = X → LinkT X)`.

Now a guard passes a data type only when it mentions no input (`aboutWitnessesOf`), so R6 rejects
all three. The fail-closed cost, premises that hold and that R6 accepted at the base and now
rejects: `cost_guardne (_h : ∀ p : Pick X, Nonempty p.T → ∃ _ : p.T, X = X)` and `cost_guardpos
(_h : ∀ p : PickN X, 0 < p.n → ∃ _ : Fin p.n, X = X)`. The positive control, accepted at the base
and now: `good_guardlist (_h : ∀ p : Pick X, X = X → ∃ _ : List p.T, X = X)`. The residuals (STATE
D75), accepted at the base: `res_outer` (a guard of a type that mentions no input; rejected since
round 135) and `res_guardfalse (_h : ∀ p : Pick X, Nonempty p.T → False)`, false at
`p := ⟨Unit⟩`, a guarded `False` under a guard that can fail (a known false accept until shift
137; R6 rejects it since audit 136 H2, the last guard).

Audit 130 M3 (B208): `provablyEmpty` now checks the proof of each `true` and leaves out the
simproc `existsAndEq`, which panicked in this file's `#lint_strata` runs (114 `PANIC` lines at the
base); its answers at the types below are those of the base (the `#eval` at the end).

Audit 131 M1: until round 132 the codomain of a function type that is not a proposition was read
under the guard around it, its domain dropped, so R6 accepted each of these ten, refuted below at
every `X`, at the base ca0d9832 (scratch/s132/b/verify/m1-shapes.lean, m1-cost.lean,
logs/s132/b/verify-base2.log, verify-base3.log); `FunV X T := T → VoidAt X` is a reducible alias:

44. `bad_funpick (_h : ∀ p : Pick X, X = X → ∃ _ : (p.T → VoidAt X), X = X)`, the review's shape;
45. `bad_funne`, with the guard `Nonempty p.T`; 46. `bad_funeq`, with the domain reached through
    `∃ q : Pick X, q = p ∧ ...`; 47. `bad_funswap`, with the conjuncts swapped; 48. `bad_funiff`,
    with `(q = p ↔ True)`; 49. `bad_funlet`, with `let r := p`; 50. `bad_funalias`, with
    `p : PickA X`;
51. `bad_funabbrev (_h : ∀ p : Pick X, X = X → ∃ _ : FunV X p.T, X = X)`;
52. `bad_funfin (_h : ∀ p : PickN X, X = X → ∃ _ : (Fin (p.n + 1) → VoidAt X), X = X)`;
53. `bad_funfield (_h : ∀ p : Pick X, X = X → FunF X p)`, the proposition `FunF X p` with the
    field `f : p.T → VoidAt X`.

Now no guard passes the codomain of a function type whose domain mentions an input
(`aboutWitnessesOf`): the caller may pick the input so that the domain is inhabited, so the
codomain is read as it is unguarded, unless the domain is provably empty; R6 rejects all ten. The
control `ctl_funtrue`, with the hypothesis `True`, which mentions no witness and so guards nothing,
is rejected at the base and now (a negative control, not a mutant the fix caught). The
conservative rejections (the fail-closed cost), premises that hold and that R6 accepted at the base
of round 132 and rejects since:
`cost_funex (_h : X = X → ∃ q : Pick X, ∃ _ : (q.T → VoidAt X), X = X)` (at `q := ⟨Empty⟩`) and
`cost_funfield (_h : X = X → LinkF X)`, the proposition `LinkF X` with the
fields `T : Type` and `f : T → VoidAt X` (at `T := Empty`). The positive controls, accepted at the
base and now: `good_funempty (_h : ∀ p : Pick X, X = X → ∃ _ : (Fin 0 × p.T → VoidAt X), X = X)`,
whose domain is provably empty at every `p`, `good_funbox`, with the codomain `BoxAt X`, and
`good_funlist`, with the codomain `List p.T`. The residuals of round 132, false at every `X` and
accepted at its base: `res_fununit (_h : X = X → ∃ _ : (Unit → VoidAt X), X = X)`, whose domain
mentions no input, so that the guard passed the codomain as `res_outer`'s passes `VoidAt X`, and
`res_fununiv (_h : ∀ p : Pick X, X = X → ∀ _ : p.T, ∃ _ : VoidAt X, X = X)`, a universal, so a
proposition, whose body the guard passes as `res_outer`'s.

Audit 132 M3: the test below refutes both residuals at every `X`, and R6 accepted them. Now no
guard passes a data function type whose domain is shown inhabited (`provablyInhabited`, or a
proposition that is `True` or has an instance, at which the function can be applied), nor its
codomain, which is read unguarded, as the premise itself is. At the base 890d9633 R6 accepted
`res_fununit` and the premises `X = X → ∃ _ : (D → VoidAt X), X = X` at the domains `D` = `True`,
`PUnit`, `Fin 1` and `Nonempty ℕ` (scratch/s133/b/verify/m3.lean, logs/s133/b/verify-base2.log);
now it rejects `res_fununit`, `bad_funtrue`, `bad_funpunit`, `bad_funfin1` and `bad_funnenat`, each
refuted below. The positive controls, accepted at the base and now: `good_funvoid` and
`good_funfalse`, at the empty domains `Empty` and `False` (the function type has a value, so the
premise holds), and `good_funboxunit`, at the domain `Unit` with the codomain `BoxAt X`. The known
false accepts (STATE D75), each accepted at the base though a test below refutes it at every `X`:
`res_fununiv` (a universal is a proposition, read as before; rejected since round 135, audit 134
H4, as `res_outer`), `res_alleq`, `res_allneg` and `res_guardfalse` (rejected since round 137,
audit 136 H2, the last guard).

Audit 133 M2: until round 134 that check read the function type only, so a guard passed a data
type that holds one. At the base 81ad6b35 R6 accepted the premises `X = X → ∃ _ : D, X = X` at the
domains `D` = `(Unit → VoidAt X) × Unit`, `Unit × (Unit → VoidAt X)`,
`((Unit → VoidAt X) × Unit) × Unit`, `PProd (Unit → VoidAt X) Unit`, the one-field structure
`ArrBox X`, `Σ _ : Unit, (Unit → VoidAt X)`, `Σ' _ : Unit, (Unit → VoidAt X)`, a `let` of the
product, its alias `ArrProd X` and `(Unit → VoidAt X) ⊕ (Unit → VoidAt X)`, and `X = X → ArrP X`,
`ArrP X` a proposition with the field `f : (Unit → VoidAt X) × Unit`, each refuted below
(scratch/s134/b/verify/m2.lean, logs/s134/b/verify-base.log); now it rejects them (`bad_gprod` to
`bad_gfield`): no guard passes a data type that blocks one (`blocksGuard` of
GPUCore/LintWalk.lean), a structure is read field by field and a type of several constructors as
one of them. The fail-closed cost: `cost_gprod` and `cost_gsum`, at `(Unit → At 0 X) × Unit` and
`(Unit → At 0 X) ⊕ (Unit → At 0 X)`, which hold, accepted at the base and rejected now. The
positive controls, accepted at the base and now: `good_gempty`, `good_gbox`, `good_gsum` and
`good_gsumbox`. The known false accept (STATE D75) until round 136: `res_gand`, at
`(Unit → NoP X) ∧ True`, a proposition, read as before, as `res_fununiv` was (rejected since).

Audit 134 H4: until round 135 a type with no constructor did not block a guard, a constructor that
cannot be built counted as one that does not block, and a data type with no value was accepted
under a guard as `False` is. At the base 840a7ecd R6 accepted the premises `X = X → ∃ _ : D, X = X`
at `D` = `(Unit → VoidAt X) ⊕ E` for `E` = `Empty`, `PEmpty`, `VoidAt X`, `EAlias`, a `let` of
`Empty`, `(Unit → VoidAt X) ⊕ Empty` (three sides), the structure `EmptyBox` (a field
`e : Empty`) and the inductive `EmptyOne` (one constructor with the fields `n : ℕ` and
`e : Empty`), at `Empty ⊕ Empty`, and at the positive controls `good_gbox` and `good_gempty` with a
component replaced by `Empty`, `PEmpty` or `EAlias` (`E × Unit`, `(Unit → BoxAt X) × E`,
`(Empty → VoidAt X) × E`), each refuted below (scratch/s135/b/verify/h4.lean,
logs/s135/b/verify-base2.log); now it rejects them (`bad_hempty` to `bad_hemptyr_alias`), and
`res_outer` and `res_fununiv`, refuted above: a type shown to have no value (`cannotBuild` of
GPUCore/LintWalk.lean) blocks a guard, a data type shown to have no value is rejected guarded or
not, and of a type of several constructors read as one of them a constructor that cannot be built is
excluded. The fail-closed cost: `cost_hne (_h : X ≠ X → ∃ _ : VoidAt X, X = X)`, which holds (its
guard is false), accepted at the base and rejected now. The positive controls `good_gsum`,
`good_gsumbox`, `good_gbox` and `good_gempty` keep their verdicts, and so do their replacements that
hold: `good_gsum` and `good_gsumbox` with an alternative replaced (`E ⊕ Unit`,
`E ⊕ (Unit → BoxAt X)`, `(Unit → BoxAt X) ⊕ E`) and `good_gempty` with its codomain replaced
(`(Empty → E) × Unit`), accepted at the base and now. The known false accept (STATE D75)
until round 136: `res_hat1`, at `(Unit → VoidAt X) ⊕ At 1 X`, refuted below: the indexed family
`At 1 X` has a constructor (at the index `0`), so it was not shown to have no value, and the `Sum`
was read as before.

Audit 135 H5: until round 136 `cannotBuild` and `blocksGuard` of GPUCore/LintWalk.lean returned
at once at an indexed or recursive family ("not shown to have no value", "not shown to block a
guard"), and a guarded `False` or predicate with no constructor was a way out under any guard. So
at the base 77c1b1fd R6 accepted `res_hat1`, `res_not` and `res_gand`, each refuted here, and the
neighbours of `res_hat1` at the families `At2 2 X`, `Two 0 0 X` and `RAt 1 X`
(scratch/s136/b/verify/h5.lean, logs/s136/b/verify-base2.log). Now a family is read at the
constructors that may build it at its indices (a constructor whose indices are apart from the
target's is dropped, one that is undecided fails closed), and a guarded `False` or predicate with
no constructor is a way out only under a guard that can fail (a hypothesis shown to hold, as `X =
X` by `rfl`, cannot), so R6 rejects the three (the guard after the audit 134 H4 ones); the
neighbours are GPUCoreTest/LintIndex.lean. The positive controls of audit 133 M2 and
audit 134 H4 keep their verdicts. The known false accepts that remained (STATE D75), `res_atp`,
`res_alleq`, `res_allneg` and `res_guardfalse`, were left out of the guards that expect no
violation, an `#eval` recording R6's verdict at each, `accepted` (until round 137).

Audit 136 H2: until round 137 R6 accepted those four, each refuted here at every `X`
(scratch/s137/b/verify/h1h2.lean, logs/s137/b/verify-base2.log at the campaign root). Now
`aboutWitnessesIn` of GPUCore/LintWalk.lean reads a proposition shown to have no proof by its
constructors at its indices (`cannotBuild`: `AtP 1 X`) as `False`; the variable of a universal of
a data type is no witness, as the caller chooses it; and a witness that occurs only at an argument
that another argument's type fixes (`dropFixedArgs`: the parameter `X` of the projections `p.n`,
`p : PickN X`, and `p.T`, `p : Pick X`) is not mentioned, so `p.n = 0` and `Nonempty p.T` are
about no witness. So R6 rejects all four (the last guard, which expects each violation;
logs/s137/b/verify-fix2.log). The positive controls of audit 127 H6 to audit 135 H5 keep their
verdicts. The known false accept that remains (STATE D75): a proposition about an input and a
witness together, as `∀ p : PickN X, (p.n = 0) = (X = X)`, false at `p := ⟨1⟩` (`res_mixed` of
scratch/s137/b/verify/h1h2.lean, accepted at the fix).

Audit 131 M2: until round 132 `provablyEmpty` and `provablyInhabited` checked the type of the
evidence they found, not its axioms, and `decideProp?` (rule R3) checked neither, so at the base
ca0d9832 a simproc that rewrites `Nonempty ℕ` to `False` by `sorryAx`, or an instance `IsEmpty ℕ`
by `sorryAx` or by a fresh axiom, made `provablyEmpty ℕ` `true`; an instance `Nonempty Empty` by
`sorryAx` made `provablyInhabited Empty` `true`; and an instance `isTrue (sorryAx (0 = 1))` decided
`0 = 1` to `true` (scratch/s132/b/verify/m2-*.lean, logs/s132/b/verify-base.log, verify-base2.log,
verify-base4.log). Now each accepts evidence only when its axioms are among `propext`,
`Classical.choice` and `Quot.sound` (`trustedEvidence` of GPUCore/LintLimits.lean): the `#eval`
at the end, which adds each piece of evidence to a copy of the environment that it then drops.
-/

public section

namespace GPUCore.Tests.LintEmpty

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint

/-! ## The types, the premises and the declarations -/

/-- An inductive type with no constructor, so with no value. -/
inductive Void0 : Type

/-- `Empty`, at `Type`, made `@[irreducible]` below. -/
def EAlias : Type := Empty

/-- `ℕ`, at `Type`, made `@[irreducible]` below. -/
def NAlias : Type := ℕ

/-- A proposition about the execution `X` with the fields `eq : X = X` and `e : Empty`, so with no
proof. -/
inductive EF (X : famSpace.Exec ()) : Prop where
  | mk (eq : X = X) (e : Empty)

/-- A proposition about the execution `X` with the fields `eq : X = X` and `n : ℕ`. -/
inductive NF (X : famSpace.Exec ()) : Prop where
  | mk (eq : X = X) (n : ℕ)

/-- A companion of the denied toy clauses that `famSpec` and `famPM` reach (R3 asks one in the
module of each `@[stratum L]` declaration checked below): `l_hangs_early 0`, with no binder. -/
@[stratum L]
theorem l_comp : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- **Mutant 1.** A hang whose premise has the empty domain `Empty`. -/
@[stratum L]
theorem bad_empty (X : famSpace.Exec ()) (h : ∃ _ : Empty, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  h.elim fun e _ => e.elim

/-- **Mutant 2.** A hang whose premise has the empty domain `Fin 0`. -/
@[stratum L]
theorem bad_fin0 (X : famSpace.Exec ()) (h : ∃ _ : Fin 0, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  h.elim fun i _ => i.elim0

/-- **Mutant 3.** A hang whose premise has the empty domain `{n : ℕ // n < 0}`. -/
@[stratum L]
theorem bad_sub (X : famSpace.Exec ()) (h : ∃ _ : {n : ℕ // n < 0}, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  h.elim fun s _ => absurd s.2 (Nat.not_lt_zero _)

/-- **Mutant 4.** A hang whose premise has the empty domain `Void0`. -/
@[stratum L]
theorem bad_void (X : famSpace.Exec ()) (h : ∃ _ : Void0, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  h.elim fun v _ => nomatch v

/-- **Mutant 5.** A hang whose premise has the empty domain `EAlias`. -/
@[stratum L]
theorem bad_alias (X : famSpace.Exec ()) (h : ∃ _ : EAlias, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  h.elim fun e _ => (show Empty from e).elim

/-- **Mutant 6.** A hang whose premise `EF X` has the field `e : Empty`. -/
@[stratum L]
theorem bad_field (X : famSpace.Exec ()) (h : EF X) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  match h with | ⟨_, e⟩ => nomatch e

/-- **Control.** A hang whose premise has the domain `False`, rejected at the base as now. -/
@[stratum L]
theorem ctl_false (X : famSpace.Exec ()) (h : ∃ _ : False, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  h.elim fun e _ => e.elim

/-- **Positive control.** A hang whose premise has the inhabited data domain `ℕ`. -/
@[stratum L]
theorem good_nat (X : famSpace.Exec ()) (_h : ∃ n : ℕ, n = n ∧ X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise `NF X` has the inhabited data field `n : ℕ`. -/
@[stratum L]
theorem good_field (X : famSpace.Exec ()) (_h : NF X) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-! ## Audit 125 H3: families at a witness -/

/-- A family over executions with no constructor, so with no value at any execution. -/
inductive VoidAt : famSpace.Exec () → Type

/-- A family over a number and an execution whose one constructor is at the number `0`. -/
inductive At : ℕ → famSpace.Exec () → Type
  | z (X : famSpace.Exec ()) : At 0 X

/-- `At`, with an instance at the number `0` below. -/
inductive AtI : ℕ → famSpace.Exec () → Type
  | z (X : famSpace.Exec ()) : AtI 0 X

/-- `AtI 0 X` has the value `z X`. -/
instance (X : famSpace.Exec ()) : Nonempty (AtI 0 X) := ⟨.z X⟩

/-- A family over executions with a value `mk X` at every `X`, and no instance; Lean promotes the
uniform index `X` to a parameter. -/
inductive BoxAt : famSpace.Exec () → Type
  | mk (X : famSpace.Exec ()) : BoxAt X

/-- A proposition about the execution `X` with the fields `eq : X = X` and `v : VoidAt X`, so with
no proof. -/
inductive VF (X : famSpace.Exec ()) : Prop where
  | mk (eq : X = X) (v : VoidAt X)

/-- An inductive predicate over executions with no constructor, so `False` at each. -/
inductive NoP : famSpace.Exec () → Prop

/-- An inductive predicate over a number and an execution whose one constructor is at `0`. -/
inductive AtP : ℕ → famSpace.Exec () → Prop
  | z (X : famSpace.Exec ()) : AtP 0 X

/-- **Mutant 7.** A hang whose premise has the empty domain `VoidAt X`. -/
@[stratum L]
theorem bad_voidat (X : famSpace.Exec ()) (_h : ∃ _ : VoidAt X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 8.** A hang whose premise has the empty domain `At 1 X`. -/
@[stratum L]
theorem bad_at1 (X : famSpace.Exec ()) (_h : ∃ _ : At 1 X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 9.** A hang whose premise `VF X` has the field `v : VoidAt X`. -/
@[stratum L]
theorem bad_vfield (X : famSpace.Exec ()) (_h : VF X) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 10.** A hang whose premise has the empty domain
`Fin 1 × VoidAt X`. -/
@[stratum L]
theorem bad_nested (X : famSpace.Exec ()) (_h : ∃ _ : Fin 1 × VoidAt X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 11.** A hang whose premise `NoP X` has no proof. -/
@[stratum L]
theorem bad_nop (X : famSpace.Exec ()) (_h : NoP X) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 12 (fail closed).** A hang whose premise has the domain `At 0 X`,
which has a value, but no instance shows it. -/
@[stratum L]
theorem bad_at0 (X : famSpace.Exec ()) (_h : ∃ _ : At 0 X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise has the domain `AtI 0 X`, which
instance search shows inhabited. -/
@[stratum L]
theorem good_ati (X : famSpace.Exec ()) (_h : ∃ _ : AtI 0 X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise has the domain `BoxAt X`, a
structure with no field. -/
@[stratum L]
theorem good_box (X : famSpace.Exec ()) (_h : ∃ _ : BoxAt X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Known false accept (STATE D75) until round 137, audit 136 H2 (B198).** A hang whose premise
`AtP 1 X` has no proof, accepted until round 137: an inductive predicate was a proposition, read at
no index (audit 135 H5 reads a data family at its indices). Now a proposition shown to have no
proof by its constructors (`cannotBuild`) is read as `False`, and R6 rejects it. -/
@[stratum L]
theorem res_atp (X : famSpace.Exec ()) (_h : AtP 1 X) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- A proposition about the execution `X` with the fields `eq : X = X` and
`f : X = X → VoidAt X`, so with no proof (apply `f` to `rfl`). -/
inductive FG (X : famSpace.Exec ()) : Prop where
  | mk (eq : X = X) (f : X = X → VoidAt X)

/-- A structure about the execution `X` with the field `f : X = X → VoidAt X`, so with no value. -/
structure SG (X : famSpace.Exec ()) where
  /-- A function that gives a value of `VoidAt X` from `X = X`. -/
  f : X = X → VoidAt X

/-- **Mutant 13.** A hang whose premise has the empty domain
`(X = X) → VoidAt X`. -/
@[stratum L]
theorem bad_fguard (X : famSpace.Exec ()) (_h : ∃ _ : ((X = X) → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 14.** A hang whose premise has the empty domain
`X = X → X = X → VoidAt X`. -/
@[stratum L]
theorem bad_fguard2 (X : famSpace.Exec ()) (_h : ∃ _ : (X = X → X = X → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 15.** A hang whose premise `FG X` has the field
`f : X = X → VoidAt X`. -/
@[stratum L]
theorem bad_ffield (X : famSpace.Exec ()) (_h : FG X) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 16.** A hang whose premise has the domain `SG X`, a structure with
the field `f : X = X → VoidAt X`. -/
@[stratum L]
theorem bad_fsfield (X : famSpace.Exec ()) (_h : ∃ _ : SG X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- `X ≠ X → VoidAt X` has a value, by `absurd`: the domain of `good_fne` is inhabited. -/
theorem fne_inh (X : famSpace.Exec ()) : Nonempty (X ≠ X → VoidAt X) :=
  ⟨fun h => absurd rfl h⟩

/-- **Positive control.** A hang whose premise has the domain
`X ≠ X → VoidAt X`, which has a value (`fne_inh`). -/
@[stratum L]
theorem good_fne (X : famSpace.Exec ()) (_h : ∃ _ : (X ≠ X → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise has the domain `X = X → ℕ`, which
instance search shows inhabited. -/
@[stratum L]
theorem good_fnat (X : famSpace.Exec ()) (_h : ∃ _ : (X = X → ℕ), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Residual (STATE D75), audit 126 H6, until round 136.** A hang whose premise `¬ (X = X)`, a
guarded `False`, has no proof; accepted until round 136 as a negation of a property of `X`, and
rejected since: its guard `X = X` is shown to hold (`rfl`), so it cannot fail. -/
@[stratum L]
theorem res_not (X : famSpace.Exec ()) (_h : ¬ (X = X)) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Residual (STATE D75), audit 126 H6, until round 135.** A hang whose premise
`X = X → ∃ _ : VoidAt X, X = X`, an empty domain under the guard `X = X` of a proposition, has no
proof; accepted as a negation of a property of `X` until round 135, rejected since (`VoidAt X` has no constructor, so it is shown to have no value, which no guard passes). -/
@[stratum L]
theorem res_outer (X : famSpace.Exec ()) (_h : X = X → ∃ _ : VoidAt X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- A structure about the execution `X` with the one type field `T`: its user may pick
`⟨Empty⟩`. -/
structure Pick (X : famSpace.Exec ()) where
  /-- The type. -/
  T : Type

/-- A structure about the execution `X` with the one number field `n`: its user may pick `⟨0⟩`. -/
structure PickN (X : famSpace.Exec ()) where
  /-- The number. -/
  n : ℕ

/-- A structure about the execution `X` with the field `f : (p : Pick X) → p.T`, so with no
value (apply `f` to `⟨Empty⟩`). -/
structure FnBox (X : famSpace.Exec ()) where
  /-- A value of every type that a `Pick X` holds. -/
  f : (p : Pick X) → p.T

/-- A proposition about the execution `X` with the fields `eq : X = X` and
`f : (p : Pick X) → p.T`, so with no proof. -/
inductive FnP (X : famSpace.Exec ()) : Prop where
  | mk (eq : X = X) (f : (p : Pick X) → p.T)

/-- **Mutant 17.** A hang whose premise has the empty domain
`(p : Pick X) → p.T`, the review's shape. -/
@[stratum L]
theorem bad_pick (X : famSpace.Exec ()) (_h : ∃ _ : ((p : Pick X) → p.T), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 18.** A hang whose premise has the empty domain
`(p : PickN X) → Fin p.n`. -/
@[stratum L]
theorem bad_pickfin (X : famSpace.Exec ()) (_h : ∃ _ : ((p : PickN X) → Fin p.n), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 19.** A hang whose premise has the empty domain
`(p q : Pick X) → p.T × q.T`. -/
@[stratum L]
theorem bad_pick2 (X : famSpace.Exec ()) (_h : ∃ _ : ((p q : Pick X) → p.T × q.T), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 20.** A hang whose premise has the empty domain
`(G : Pick X → Type) → G ⟨Unit⟩`, an application of the bound input. -/
@[stratum L]
theorem bad_pickapp (X : famSpace.Exec ())
    (_h : ∃ _ : ((G : Pick X → Type) → G ⟨Unit⟩), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 21.** A hang whose premise has the domain `FnBox X`, a structure with
the field `f : (p : Pick X) → p.T`. -/
@[stratum L]
theorem bad_fnbox (X : famSpace.Exec ()) (_h : ∃ _ : FnBox X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 22.** A hang whose premise `FnP X` has the field
`f : (p : Pick X) → p.T`. -/
@[stratum L]
theorem bad_fnp (X : famSpace.Exec ()) (_h : FnP X) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 23.** A hang whose premise `∀ p : Pick X, ∃ _ : p.T, X = X` fails
at `p := ⟨Empty⟩`. -/
@[stratum L]
theorem bad_allpick (X : famSpace.Exec ()) (_h : ∀ p : Pick X, ∃ _ : p.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 24.** A hang whose premise `∀ p : Pick X, Nonempty p.T` fails at
`p := ⟨Empty⟩`. -/
@[stratum L]
theorem bad_allne (X : famSpace.Exec ()) (_h : ∀ p : Pick X, Nonempty p.T) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 25.** A hang whose premise `∀ p : PickN X, ∃ _ : Fin p.n, X = X`
fails at `p := ⟨0⟩`. -/
@[stratum L]
theorem bad_allfin (X : famSpace.Exec ()) (_h : ∀ p : PickN X, ∃ _ : Fin p.n, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 26, the fail-closed cost.** A hang whose premise has the domain
`(p : PickN X) → F p.n` at a parameter `F : ℕ → Type` that the conclusion uses: the premise holds
at `F := fun _ => Unit`, but `F p.n` is no type shown inhabited at every `p`. -/
@[stratum L]
theorem bad_pickfam (X : famSpace.Exec ()) (F : ℕ → Type)
    (_h : ∃ _ : ((p : PickN X) → F p.n), X = X) : Hangs (earlyAt F) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise has the domain
`(p : Pick X) → List p.T`, which has the value `fun _ => []`. -/
@[stratum L]
theorem good_plist (X : famSpace.Exec ()) (_h : ∃ _ : ((p : Pick X) → List p.T), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise has the domain
`(p : PickN X) → Fin (p.n + 1)`, which has the value `fun _ => 0`. -/
@[stratum L]
theorem good_pfin (X : famSpace.Exec ()) (_h : ∃ _ : ((p : PickN X) → Fin (p.n + 1)), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **The fail-closed cost of audit 129 H4**, a positive control of audit 127 H6 until round 130.
A hang whose premise `∃ p : Pick X, ∃ _ : p.T, X = X` holds at `p := ⟨Unit⟩`; an existential's
variable is now an input, and `p.T` is no type shown inhabited at every `p`, so R6 rejects it. -/
@[stratum L]
theorem good_expick (X : famSpace.Exec ()) (_h : ∃ p : Pick X, ∃ _ : p.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Known false accept (STATE D75) until round 137, audit 127 H6, audit 132 M3, audit 136 H2.**
A hang whose premise `∀ p : PickN X, p.n = 0`, false at `p := ⟨1⟩` (refuted below), was accepted
as a proposition about `X`; now `p` is no witness and `p.n = 0` mentions `X` only at the
parameter of `PickN.n`, so R6 rejects it. -/
@[stratum L]
theorem res_alleq (X : famSpace.Exec ()) (_h : ∀ p : PickN X, p.n = 0) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Known false accept (STATE D75) until round 137, audit 127 H6, audit 132 M3, audit 136 H2.**
A hang whose premise `∀ p : Pick X, ¬ Nonempty p.T`, false at `p := ⟨Unit⟩` (refuted below), was
accepted as a negation of a property of `X`; now `Nonempty p.T` is about no witness, so R6
rejects it. -/
@[stratum L]
theorem res_allneg (X : famSpace.Exec ()) (_h : ∀ p : Pick X, ¬ Nonempty p.T) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- The premises of the positive controls of audit 127 H6 hold, and those of its mutants and
residuals do not (each at every `X`). -/
example (X : famSpace.Exec ()) :
    (∃ _ : ((p : Pick X) → List p.T), X = X) ∧ (∃ _ : ((p : PickN X) → Fin (p.n + 1)), X = X) ∧
      (∃ p : Pick X, ∃ _ : p.T, X = X) ∧ (∃ _ : ((p : PickN X) → (fun _ => Unit) p.n), X = X) :=
  ⟨⟨fun _ => [], rfl⟩, ⟨fun _ => 0, rfl⟩, ⟨⟨Unit⟩, (), rfl⟩, ⟨fun _ => (), rfl⟩⟩
example (X : famSpace.Exec ()) :
    ¬ (∃ _ : ((p : Pick X) → p.T), X = X) ∧ ¬ (∃ _ : ((p : PickN X) → Fin p.n), X = X) ∧
      ¬ (∃ _ : ((p q : Pick X) → p.T × q.T), X = X) ∧
      ¬ (∃ _ : ((G : Pick X → Type) → G ⟨Unit⟩), X = X) ∧ ¬ (∃ _ : FnBox X, X = X) ∧ ¬ FnP X ∧
      ¬ (∀ p : Pick X, ∃ _ : p.T, X = X) ∧ ¬ (∀ p : Pick X, Nonempty p.T) ∧
      ¬ (∀ p : PickN X, ∃ _ : Fin p.n, X = X) ∧ ¬ (∀ p : PickN X, p.n = 0) ∧
      ¬ (∀ p : Pick X, ¬ Nonempty p.T) :=
  ⟨fun ⟨f, _⟩ => (f ⟨Empty⟩).elim, fun ⟨f, _⟩ => (f ⟨0⟩).elim0,
    fun ⟨f, _⟩ => (f ⟨Empty⟩ ⟨Empty⟩).1.elim, fun ⟨f, _⟩ => (f fun _ => Empty).elim,
    fun ⟨b, _⟩ => (b.f ⟨Empty⟩).elim, fun ⟨_, f⟩ => (f ⟨Empty⟩).elim,
    fun h => (h ⟨Empty⟩).elim fun e _ => e.elim, fun h => (h ⟨Empty⟩).elim fun e => e.elim,
    fun h => (h ⟨0⟩).elim fun i _ => i.elim0, fun h => Nat.one_ne_zero (h ⟨1⟩),
    fun h => h ⟨Unit⟩ ⟨()⟩⟩

/-- A definitional alias of `Pick`, exposed so that the statements below unfold it. -/
@[expose] def PickA (X : famSpace.Exec ()) : Type 1 := Pick X

/-- A proposition about the pick `p` with the fields `q : Pick X`, `eq : q = p` and `t : q.T`, so
with no proof at `p := ⟨Empty⟩`. -/
inductive LinkP (X : famSpace.Exec ()) (p : Pick X) : Prop where
  | mk (q : Pick X) (eq : q = p) (t : q.T)

/-- A proposition about the execution `X` with the fields `T : Type`, `eq : T = Empty` and `x : T`,
so with no proof. -/
inductive LinkT (X : famSpace.Exec ()) : Prop where
  | mk (T : Type) (eq : T = Empty) (x : T)

/-- **Mutant 27.** A hang whose premise
`∀ p : Pick X, ∃ q : Pick X, q = p ∧ ∃ _ : q.T, X = X` fails at `p := ⟨Empty⟩`, the review's
shape. -/
@[stratum L]
theorem bad_link (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, ∃ q : Pick X, q = p ∧ ∃ _ : q.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 28.** As mutant 27 with the equation `p = q`. -/
@[stratum L]
theorem bad_linkflip (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, ∃ q : Pick X, p = q ∧ ∃ _ : q.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 29.** As mutant 27 with `HEq q p`. -/
@[stratum L]
theorem bad_linkheq (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, ∃ q : Pick X, HEq q p ∧ ∃ _ : q.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 30.** As mutant 27 with `(q = p ↔ True)`. -/
@[stratum L]
theorem bad_linkiff (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, ∃ q : Pick X, (q = p ↔ True) ∧ ∃ _ : q.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 31.** As mutant 27 with the body `let r := q; ∃ _ : r.T, X = X`. -/
@[stratum L]
theorem bad_linklet (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, ∃ q : Pick X, q = p ∧ let r := q; ∃ _ : r.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 32.** As mutant 27 with the conjuncts swapped. -/
@[stratum L]
theorem bad_linkswap (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, ∃ q : Pick X, (∃ _ : q.T, X = X) ∧ q = p) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 33.** As mutant 27 with `p : PickA X`, the alias. -/
@[stratum L]
theorem bad_linkalias (X : famSpace.Exec ())
    (_h : ∀ p : PickA X, ∃ q : Pick X, q = p ∧ ∃ _ : q.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 34.** A hang whose premise
`∀ p : Pick X, ∃ q : Pick X, q = p ∧ Nonempty q.T` fails at `p := ⟨Empty⟩`. -/
@[stratum L]
theorem bad_linkne (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, ∃ q : Pick X, q = p ∧ Nonempty q.T) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 35.** A hang whose premise
`∀ p : PickN X, ∃ q : ℕ, q = p.n ∧ ∃ _ : F q, X = X`, at a parameter `F : ℕ → Type` that the
conclusion uses, is refuted at `F := fun _ => Empty` (and holds at `F := fun _ => Unit`, by
`fun p => ⟨p.n, rfl, (), rfl⟩`): mutant 26's family, tied to `p.n`. -/
@[stratum L]
theorem bad_linkfam (X : famSpace.Exec ()) (F : ℕ → Type)
    (_h : ∀ p : PickN X, ∃ q : ℕ, q = p.n ∧ ∃ _ : F q, X = X) : Hangs (earlyAt F) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 36.** A hang whose premise
`∃ q : Pick X, q = ⟨Empty⟩ ∧ ∃ _ : q.T, X = X` ties `q` to a closed term, with no input. -/
@[stratum L]
theorem bad_linkclosed (X : famSpace.Exec ())
    (_h : ∃ q : Pick X, q = ⟨Empty⟩ ∧ ∃ _ : q.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 37.** A hang whose premise
`∃ q : Pick X, ¬ Nonempty q.T ∧ ∃ _ : q.T, X = X` ties `q` by a negation. -/
@[stratum L]
theorem bad_linkneg (X : famSpace.Exec ())
    (_h : ∃ q : Pick X, ¬ Nonempty q.T ∧ ∃ _ : q.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 38.** A hang whose premise `∃ n : ℕ, n = 0 ∧ ∃ _ : Fin n, X = X`
ties `n` to `0`. -/
@[stratum L]
theorem bad_linkfin (X : famSpace.Exec ()) (_h : ∃ n : ℕ, n = 0 ∧ ∃ _ : Fin n, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 39.** A hang whose premise `∀ p : Pick X, LinkP X p` fails at
`p := ⟨Empty⟩`: the fields `q`, `eq : q = p`, `t : q.T`. -/
@[stratum L]
theorem bad_linkfield (X : famSpace.Exec ()) (_h : ∀ p : Pick X, LinkP X p) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 40.** A hang whose premise `LinkT X` has no proof: the fields
`T : Type`, `eq : T = Empty`, `x : T`. -/
@[stratum L]
theorem bad_linktfield (X : famSpace.Exec ()) (_h : LinkT X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **The fail-closed cost of audit 129 H4.** A hang whose premise
`∀ _ : Pick X, ∃ q : Pick X, ∃ _ : q.T, X = X` holds at `q := ⟨Unit⟩`; `q` is an input, and
`q.T` is no type shown inhabited at every `q`, so R6 rejects it, as it does `good_expick`. -/
@[stratum L]
theorem cost_linkfree (X : famSpace.Exec ())
    (_h : ∀ _ : Pick X, ∃ q : Pick X, ∃ _ : q.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`∃ n : ℕ, n = 0 ∧ ∃ _ : Fin (n + 1), X = X` holds: `Fin (n + 1)` is shown inhabited at every
`n`. -/
@[stratum L]
theorem good_linkfin (X : famSpace.Exec ()) (_h : ∃ n : ℕ, n = 0 ∧ ∃ _ : Fin (n + 1), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`∀ p : Pick X, ∃ q : Pick X, q = p ∧ ∃ _ : List q.T, X = X` holds at `q := p`: `List q.T` is
shown inhabited at every `q`. -/
@[stratum L]
theorem good_linklist (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, ∃ q : Pick X, q = p ∧ ∃ _ : List q.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 41, the residual of audit 129 H4 until round 131.** A hang whose
premise `∀ p q : Pick X, q = p → ∃ _ : q.T, X = X`, false at `p := q := ⟨Empty⟩`, was accepted, its
conclusion guarded by `q = p`; the guard no longer passes `q.T`, which mentions the input `q`. -/
@[stratum L]
theorem res_implink (X : famSpace.Exec ())
    (_h : ∀ p q : Pick X, q = p → ∃ _ : q.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- The premises of the mutants of audit 129 H4 and of mutant 41 are refuted: each at every `X`,
and mutant 35's at `F := fun _ => Empty` only (it holds at `F := fun _ => Unit`, below). -/
example (X : famSpace.Exec ()) :
    ¬ (∀ p : Pick X, ∃ q : Pick X, q = p ∧ ∃ _ : q.T, X = X) ∧
    ¬ (∀ p : Pick X, ∃ q : Pick X, p = q ∧ ∃ _ : q.T, X = X) ∧
    ¬ (∀ p : Pick X, ∃ q : Pick X, HEq q p ∧ ∃ _ : q.T, X = X) ∧
    ¬ (∀ p : Pick X, ∃ q : Pick X, (q = p ↔ True) ∧ ∃ _ : q.T, X = X) ∧
    ¬ (∀ p : Pick X, ∃ q : Pick X, q = p ∧ let r := q; ∃ _ : r.T, X = X) ∧
    ¬ (∀ p : Pick X, ∃ q : Pick X, (∃ _ : q.T, X = X) ∧ q = p) ∧
    ¬ (∀ p : PickA X, ∃ q : Pick X, q = p ∧ ∃ _ : q.T, X = X) ∧
    ¬ (∀ p : Pick X, ∃ q : Pick X, q = p ∧ Nonempty q.T) ∧
    ¬ (∀ p : PickN X, ∃ q : ℕ, q = p.n ∧ ∃ _ : (fun _ => Empty) q, X = X) ∧
    ¬ (∃ q : Pick X, q = ⟨Empty⟩ ∧ ∃ _ : q.T, X = X) ∧
    ¬ (∃ q : Pick X, ¬ Nonempty q.T ∧ ∃ _ : q.T, X = X) ∧
    ¬ (∃ n : ℕ, n = 0 ∧ ∃ _ : Fin n, X = X) ∧ ¬ (∀ p : Pick X, LinkP X p) ∧ ¬ LinkT X ∧
    ¬ (∀ p q : Pick X, q = p → ∃ _ : q.T, X = X) :=
  ⟨fun h => (h ⟨Empty⟩).elim fun _ ⟨e, t, _⟩ => by subst e; exact t.elim,
   fun h => (h ⟨Empty⟩).elim fun _ ⟨e, t, _⟩ => by subst e; exact t.elim,
   fun h => (h ⟨Empty⟩).elim fun _ ⟨e, t, _⟩ => by cases e; exact t.elim,
   fun h => (h ⟨Empty⟩).elim fun _ ⟨e, t, _⟩ => by cases e.2 trivial; exact t.elim,
   fun h => (h ⟨Empty⟩).elim fun _ ⟨e, t, _⟩ => by subst e; exact t.elim,
   fun h => (h ⟨Empty⟩).elim fun _ ⟨⟨t, _⟩, e⟩ => by subst e; exact t.elim,
   fun h => (h (⟨Empty⟩ : Pick X)).elim fun _ ⟨e, t, _⟩ => by subst e; exact t.elim,
   fun h => (h ⟨Empty⟩).elim fun _ ⟨e, ⟨t⟩⟩ => by subst e; exact t.elim,
   fun h => (h ⟨0⟩).elim fun _ ⟨_, t, _⟩ => t.elim,
   fun ⟨_, e, t, _⟩ => by subst e; exact t.elim,
   fun ⟨_, n, t, _⟩ => n ⟨t⟩,
   fun ⟨_, e, t, _⟩ => by subst e; exact t.elim0,
   fun h => match h ⟨Empty⟩ with | ⟨_, e, t⟩ => by subst e; exact t.elim,
   fun ⟨_, e, x⟩ => by subst e; exact x.elim,
   fun h => (h ⟨Empty⟩ ⟨Empty⟩ rfl).elim fun t _ => t.elim⟩

/-- Mutant 35's premise holds at `F := fun _ => Unit` (so it is refuted at one
instance of `F` only, not at every `F`). -/
example (X : famSpace.Exec ()) :
    ∀ p : PickN X, ∃ q : ℕ, q = p.n ∧ ∃ _ : (fun _ => Unit) q, X = X :=
  fun p => ⟨p.n, rfl, (), rfl⟩

/-- **Mutant 42.** A hang whose premise `∀ p : Pick X, X = X → ∃ _ : p.T, X = X`
fails at `p := ⟨Empty⟩`; the guard `X = X` mentions no input, and `p.T` mentions the input `p`. -/
@[stratum L]
theorem bad_guardpick (X : famSpace.Exec ()) (_h : ∀ p : Pick X, X = X → ∃ _ : p.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 43.** A hang whose premise `X = X → LinkT X` has no proof at any `X`:
under the guard `X = X`, the field `x : T` mentions the field `T`, an input. -/
@[stratum L]
theorem bad_guardfield (X : famSpace.Exec ()) (_h : X = X → LinkT X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **The fail-closed cost of audit 130 M2.** A hang whose premise
`∀ p : Pick X, Nonempty p.T → ∃ _ : p.T, X = X` holds (take the value that `Nonempty p.T` has);
`p.T` mentions the input `p` and is no type shown inhabited at every `p`, so the guard
`Nonempty p.T` no longer passes it. -/
@[stratum L]
theorem cost_guardne (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, Nonempty p.T → ∃ _ : p.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **The fail-closed cost of audit 130 M2.** A hang whose premise
`∀ p : PickN X, 0 < p.n → ∃ _ : Fin p.n, X = X` holds (take `⟨0, h⟩`); `Fin p.n` mentions the
input `p` and is no type shown inhabited at every `p`. -/
@[stratum L]
theorem cost_guardpos (X : famSpace.Exec ())
    (_h : ∀ p : PickN X, 0 < p.n → ∃ _ : Fin p.n, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`∀ p : Pick X, X = X → ∃ _ : List p.T, X = X` holds: `List p.T` is shown inhabited at every `p`,
guarded or not. -/
@[stratum L]
theorem good_guardlist (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, X = X → ∃ _ : List p.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Known false accept (STATE D75) until round 137, audit 130 M2, audit 132 M3, audit 136 H2.**
A hang whose premise `∀ p : Pick X, Nonempty p.T → False`, false at `p := ⟨Unit⟩` (refuted
below), was accepted: a guarded `False` was a negation of a property of `X`, as `res_allneg`'s
was. Now the hypothesis `Nonempty p.T` is about no witness, so no guard, and R6 rejects it. -/
@[stratum L]
theorem res_guardfalse (X : famSpace.Exec ()) (_h : ∀ p : Pick X, Nonempty p.T → False) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- The premises of mutants 42 and 43 and of the residual of audit 130 M2 are refuted, each at
every `X`. -/
example (X : famSpace.Exec ()) :
    ¬ (∀ p : Pick X, X = X → ∃ _ : p.T, X = X) ∧ ¬ (X = X → LinkT X) ∧
    ¬ (∀ p : Pick X, Nonempty p.T → False) :=
  ⟨fun h => (h ⟨Empty⟩ rfl).elim fun t _ => t.elim,
   fun h => match h rfl with | ⟨_, e, x⟩ => by subst e; exact x.elim,
   fun h => h ⟨Unit⟩ ⟨()⟩⟩

/-- The premises of the costs and the positive control of audit 130 M2 hold (at every `X`). -/
example (X : famSpace.Exec ()) :
    (∀ p : Pick X, Nonempty p.T → ∃ _ : p.T, X = X) ∧
    (∀ p : PickN X, 0 < p.n → ∃ _ : Fin p.n, X = X) ∧
    (∀ p : Pick X, X = X → ∃ _ : List p.T, X = X) :=
  ⟨fun _ ⟨t⟩ => ⟨t, rfl⟩, fun _ h => ⟨⟨0, h⟩, rfl⟩, fun _ _ => ⟨[], rfl⟩⟩

/-- The premises of the cost and the positive controls of audit 129 H4 hold (at every `X`). -/
example (X : famSpace.Exec ()) :
    (∀ _ : Pick X, ∃ q : Pick X, ∃ _ : q.T, X = X) ∧
    (∃ n : ℕ, n = 0 ∧ ∃ _ : Fin (n + 1), X = X) ∧
    (∀ p : Pick X, ∃ q : Pick X, q = p ∧ ∃ _ : List q.T, X = X) :=
  ⟨fun _ => ⟨⟨Unit⟩, (), rfl⟩, ⟨0, rfl, 0, rfl⟩, fun p => ⟨p, rfl, [], rfl⟩⟩

/-- A reducible alias of the function type `T → VoidAt X`. -/
abbrev FunV (X : famSpace.Exec ()) (T : Type) : Type := T → VoidAt X

/-- A proposition about the execution `X` with the fields `T : Type` and `f : T → VoidAt X`, so with
the proof `⟨Empty, Empty.elim⟩`. -/
inductive LinkF (X : famSpace.Exec ()) : Prop where
  | mk (T : Type) (f : T → VoidAt X)

/-- A proposition about the execution `X` and the pick `p` with the field `f : p.T → VoidAt X`, so
with no proof at `p := ⟨Unit⟩`. -/
inductive FunF (X : famSpace.Exec ()) (p : Pick X) : Prop where
  | mk (f : p.T → VoidAt X)

/-- **Mutant 44, the review's shape.** A hang whose premise
`∀ p : Pick X, X = X → ∃ _ : (p.T → VoidAt X), X = X` fails at `p := ⟨Unit⟩`; the guard `X = X`
no longer passes the codomain `VoidAt X` of a function type whose domain mentions the input `p`. -/
@[stratum L]
theorem bad_funpick (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, X = X → ∃ _ : (p.T → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 45.** Mutant 44 with the guard `Nonempty p.T`. -/
@[stratum L]
theorem bad_funne (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, Nonempty p.T → ∃ _ : (p.T → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 46.** Mutant 44 with the domain reached through the equation
`q = p`. -/
@[stratum L]
theorem bad_funeq (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, X = X → ∃ q : Pick X, q = p ∧ ∃ _ : (q.T → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 47.** Mutant 46 with the conjuncts swapped. -/
@[stratum L]
theorem bad_funswap (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, X = X → ∃ q : Pick X, (∃ _ : (q.T → VoidAt X), X = X) ∧ q = p) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 48.** Mutant 46 with the link `(q = p ↔ True)`. -/
@[stratum L]
theorem bad_funiff (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, X = X → ∃ q : Pick X, (q = p ↔ True) ∧ ∃ _ : (q.T → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 49.** Mutant 44 with the domain reached through `let r := p`. -/
@[stratum L]
theorem bad_funlet (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, X = X → let r := p; ∃ _ : (r.T → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 50.** Mutant 46 with the input `p : PickA X`, the definitional alias
of `Pick X`. -/
@[stratum L]
theorem bad_funalias (X : famSpace.Exec ())
    (_h : ∀ p : PickA X, X = X → ∃ q : Pick X, q = p ∧ ∃ _ : (q.T → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 51.** Mutant 44 with the function type through the reducible alias
`FunV`. -/
@[stratum L]
theorem bad_funabbrev (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, X = X → ∃ _ : FunV X p.T, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 52.** A hang whose premise
`∀ p : PickN X, X = X → ∃ _ : (Fin (p.n + 1) → VoidAt X), X = X` fails at every `p`: the domain is
inhabited at every value of the input. -/
@[stratum L]
theorem bad_funfin (X : famSpace.Exec ())
    (_h : ∀ p : PickN X, X = X → ∃ _ : (Fin (p.n + 1) → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant 53.** A hang whose premise `∀ p : Pick X, X = X → FunF X p` fails at
`p := ⟨Unit⟩`: the field `f : p.T → VoidAt X` under the guard `X = X`. -/
@[stratum L]
theorem bad_funfield (X : famSpace.Exec ()) (_h : ∀ p : Pick X, X = X → FunF X p) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Control.** Mutant 44 with the hypothesis `True`, which mentions no witness and
so guards nothing: rejected at the base and now. -/
@[stratum L]
theorem ctl_funtrue (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, True → ∃ _ : (p.T → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **The fail-closed cost of audit 131 M1, a conservative rejection.** A hang whose premise
`X = X → ∃ q : Pick X, ∃ _ : (q.T → VoidAt X), X = X` holds (at `q := ⟨Empty⟩`); the domain `q.T`
mentions the input `q`, and the codomain `VoidAt X` is no type shown inhabited. -/
@[stratum L]
theorem cost_funex (X : famSpace.Exec ())
    (_h : X = X → ∃ q : Pick X, ∃ _ : (q.T → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **The fail-closed cost of audit 131 M1, a conservative rejection.** A hang whose premise
`X = X → LinkF X` holds (at
`T := Empty`); the field `f : T → VoidAt X` has a domain that mentions the field `T`, an input. -/
@[stratum L]
theorem cost_funfield (X : famSpace.Exec ()) (_h : X = X → LinkF X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`∀ p : Pick X, X = X → ∃ _ : (Fin 0 × p.T → VoidAt X), X = X` holds: the domain is provably empty at
every `p`. -/
@[stratum L]
theorem good_funempty (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, X = X → ∃ _ : (Fin 0 × p.T → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`∀ p : Pick X, X = X → ∃ _ : (p.T → BoxAt X), X = X` holds: the codomain is the structure
`BoxAt X`, with the value `mk X`. -/
@[stratum L]
theorem good_funbox (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, X = X → ∃ _ : (p.T → BoxAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`∀ p : Pick X, X = X → ∃ _ : (p.T → List p.T), X = X` holds: the codomain `List p.T` is shown
inhabited at every `p`. -/
@[stratum L]
theorem good_funlist (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, X = X → ∃ _ : (p.T → List p.T), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 132 M3** (a residual of audit 131 M1 until round 133). A hang whose
premise `X = X → ∃ _ : (Unit → VoidAt X), X = X` is false at every `X` (apply the function to
`()`); R6 accepted it at the base 890d9633 (the guard passed the codomain, as `res_outer`'s passes
`VoidAt X`) and rejects it now: the domain `Unit` is shown inhabited, so no guard passes the
function type, and its codomain `VoidAt X`, read unguarded, is no type shown inhabited. -/
@[stratum L]
theorem res_fununit (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Known false accept (STATE D75), audit 131 M1, audit 132 M3, until round 135.** A hang whose
premise `∀ p : Pick X, X = X → ∀ _ : p.T, ∃ _ : VoidAt X, X = X`, false at `p := ⟨Unit⟩` (refuted
below), was accepted: the universal over `p.T` is a proposition, whose body the guard `X = X`
passed, as `res_outer`'s. Rejected since round 135, as `res_outer` is. -/
@[stratum L]
theorem res_fununiv (X : famSpace.Exec ())
    (_h : ∀ p : Pick X, X = X → ∀ _ : p.T, ∃ _ : VoidAt X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 132 M3.** A hang whose premise `X = X → ∃ _ : (True → VoidAt X), X = X`
is false at every `X` (apply the function to `trivial`). -/
@[stratum L]
theorem bad_funtrue (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (True → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 132 M3.** A hang whose premise
`X = X → ∃ _ : (PUnit.{1} → VoidAt X), X = X` is false at every `X` (apply the function to `⟨⟩`). -/
@[stratum L]
theorem bad_funpunit (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (PUnit.{1} → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 132 M3.** A hang whose premise `X = X → ∃ _ : (Fin 1 → VoidAt X), X = X`
is false at every `X` (apply the function to `0`). -/
@[stratum L]
theorem bad_funfin1 (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Fin 1 → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 132 M3.** A hang whose premise
`X = X → ∃ _ : (Nonempty ℕ → VoidAt X), X = X` is false at every `X` (apply the function to
`⟨0⟩`). -/
@[stratum L]
theorem bad_funnenat (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Nonempty ℕ → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`X = X → ∃ _ : (Empty → VoidAt X), X = X` holds: the domain is provably empty. -/
@[stratum L]
theorem good_funvoid (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Empty → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`X = X → ∃ _ : (False → VoidAt X), X = X` holds: the domain is provably empty. -/
@[stratum L]
theorem good_funfalse (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (False → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`X = X → ∃ _ : (Unit → BoxAt X), X = X` holds: the codomain `BoxAt X` has the value `mk X`. -/
@[stratum L]
theorem good_funboxunit (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → BoxAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- The premises of mutants 44 to 53, of the control and of the residuals of audit 131 M1 are
refuted, each at every `X` (at `p := ⟨Unit⟩`, or `0 : Fin (p.n + 1)`, and the guard's proof). -/
example (X : famSpace.Exec ()) :
    ¬ (∀ p : Pick X, X = X → ∃ _ : (p.T → VoidAt X), X = X) ∧
    ¬ (∀ p : Pick X, Nonempty p.T → ∃ _ : (p.T → VoidAt X), X = X) ∧
    ¬ (∀ p : Pick X, X = X → ∃ q : Pick X, q = p ∧ ∃ _ : (q.T → VoidAt X), X = X) ∧
    ¬ (∀ p : Pick X, X = X → ∃ q : Pick X, (∃ _ : (q.T → VoidAt X), X = X) ∧ q = p) ∧
    ¬ (∀ p : Pick X, X = X → ∃ q : Pick X, (q = p ↔ True) ∧ ∃ _ : (q.T → VoidAt X), X = X) ∧
    ¬ (∀ p : Pick X, X = X → let r := p; ∃ _ : (r.T → VoidAt X), X = X) ∧
    ¬ (∀ p : PickA X, X = X → ∃ q : Pick X, q = p ∧ ∃ _ : (q.T → VoidAt X), X = X) ∧
    ¬ (∀ p : Pick X, X = X → ∃ _ : FunV X p.T, X = X) ∧
    ¬ (∀ p : PickN X, X = X → ∃ _ : (Fin (p.n + 1) → VoidAt X), X = X) ∧
    ¬ (∀ p : Pick X, X = X → FunF X p) ∧
    ¬ (∀ p : Pick X, True → ∃ _ : (p.T → VoidAt X), X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → VoidAt X), X = X) ∧
    ¬ (∀ p : Pick X, X = X → ∀ _ : p.T, ∃ _ : VoidAt X, X = X) :=
  ⟨fun h => (h ⟨Unit⟩ rfl).elim fun f _ => (nomatch f ()),
   fun h => (h ⟨Unit⟩ ⟨()⟩).elim fun f _ => (nomatch f ()),
   fun h => (h ⟨Unit⟩ rfl).elim fun _ ⟨e, f, _⟩ => by subst e; exact (nomatch f ()),
   fun h => (h ⟨Unit⟩ rfl).elim fun _ ⟨⟨f, _⟩, e⟩ => by subst e; exact (nomatch f ()),
   fun h => (h ⟨Unit⟩ rfl).elim fun _ ⟨e, f, _⟩ => by cases e.2 trivial; exact (nomatch f ()),
   fun h => (h ⟨Unit⟩ rfl).elim fun f _ => (nomatch f ()),
   fun h => (h (⟨Unit⟩ : Pick X) rfl).elim fun _ ⟨e, f, _⟩ => by subst e; exact (nomatch f ()),
   fun h => (h ⟨Unit⟩ rfl).elim fun f _ => (nomatch f ()),
   fun h => (h ⟨0⟩ rfl).elim fun f _ => (nomatch f 0),
   fun h => match h ⟨Unit⟩ rfl with | ⟨f⟩ => (nomatch f ()),
   fun h => (h ⟨Unit⟩ trivial).elim fun f _ => (nomatch f ()),
   fun h => (h rfl).elim fun f _ => (nomatch f ()),
   fun h => (h ⟨Unit⟩ rfl ()).elim fun v _ => (nomatch v)⟩

/-- The premises of the costs and the positive controls of audit 131 M1 hold (at every `X`). -/
example (X : famSpace.Exec ()) :
    (X = X → ∃ q : Pick X, ∃ _ : (q.T → VoidAt X), X = X) ∧ (X = X → LinkF X) ∧
    (∀ p : Pick X, X = X → ∃ _ : (Fin 0 × p.T → VoidAt X), X = X) ∧
    (∀ p : Pick X, X = X → ∃ _ : (p.T → BoxAt X), X = X) ∧
    (∀ p : Pick X, X = X → ∃ _ : (p.T → List p.T), X = X) :=
  ⟨fun _ => ⟨⟨Empty⟩, fun e => e.elim, rfl⟩, fun _ => ⟨Empty, fun e => e.elim⟩,
   fun _ _ => ⟨fun x => x.1.elim0, rfl⟩, fun _ _ => ⟨fun _ => .mk X, rfl⟩,
   fun _ _ => ⟨fun _ => [], rfl⟩⟩

/-- The premises of the mutants of audit 132 M3 are refuted, each at every `X` (apply the function
to the domain's value). -/
example (X : famSpace.Exec ()) :
    ¬ (X = X → ∃ _ : (True → VoidAt X), X = X) ∧ ¬ (X = X → ∃ _ : (PUnit.{1} → VoidAt X), X = X) ∧
    ¬ (X = X → ∃ _ : (Fin 1 → VoidAt X), X = X) ∧
    ¬ (X = X → ∃ _ : (Nonempty ℕ → VoidAt X), X = X) :=
  ⟨fun h => (h rfl).elim fun f _ => (nomatch f trivial),
   fun h => (h rfl).elim fun f _ => (nomatch f ⟨⟩), fun h => (h rfl).elim fun f _ => (nomatch f 0),
   fun h => (h rfl).elim fun f _ => (nomatch f ⟨0⟩)⟩

/-- The premises of the positive controls of audit 132 M3 hold (at every `X`). -/
example (X : famSpace.Exec ()) :
    (X = X → ∃ _ : (Empty → VoidAt X), X = X) ∧ (X = X → ∃ _ : (False → VoidAt X), X = X) ∧
    (X = X → ∃ _ : (Unit → BoxAt X), X = X) :=
  ⟨fun _ => ⟨fun e => e.elim, rfl⟩, fun _ => ⟨fun e => e.elim, rfl⟩, fun _ => ⟨fun _ => .mk X, rfl⟩⟩

/-! ## Audit 133 M2: a guard at a data type that holds a function type with an inhabited domain -/

/-- A one-field structure about `X` whose field `f : Unit → VoidAt X` has no value. -/
structure ArrBox (X : famSpace.Exec ()) where
  /-- The function, which has no value (apply it to `()`). -/
  f : Unit → VoidAt X

/-- The product `(Unit → VoidAt X) × Unit`, by a definition. -/
def ArrProd (X : famSpace.Exec ()) : Type := (Unit → VoidAt X) × Unit

/-- A proposition about `X` with the fields `eq : X = X` and `f : (Unit → VoidAt X) × Unit`, so
with no proof. -/
inductive ArrP (X : famSpace.Exec ()) : Prop where
  | mk (eq : X = X) (f : (Unit → VoidAt X) × Unit)

/-- **A mutant of audit 133 M2.** A hang whose premise
`X = X → ∃ _ : (Unit → VoidAt X) × Unit, X = X` is false at every `X` (apply the first component
to `()`); R6 accepted it at the base 81ad6b35 (the guard passed the product, whose function type
the check of audit 132 M3 did not see) and rejects it now. -/
@[stratum L]
theorem bad_gprod (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → VoidAt X) × Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 133 M2.** As `bad_gprod`, with the function at the right,
`Unit × (Unit → VoidAt X)`. -/
@[stratum L]
theorem bad_gprodr (X : famSpace.Exec ()) (_h : X = X → ∃ _ : Unit × (Unit → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 133 M2.** As `bad_gprod`, nested: `((Unit → VoidAt X) × Unit) × Unit`. -/
@[stratum L]
theorem bad_gnest (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : ((Unit → VoidAt X) × Unit) × Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 133 M2.** As `bad_gprod`, in `PProd`. -/
@[stratum L]
theorem bad_gpprod (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : PProd (Unit → VoidAt X) Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 133 M2.** As `bad_gprod`, in the one-field structure `ArrBox X`. -/
@[stratum L]
theorem bad_gbox (X : famSpace.Exec ()) (_h : X = X → ∃ _ : ArrBox X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 133 M2.** As `bad_gprod`, in `Σ _ : Unit, (Unit → VoidAt X)`. -/
@[stratum L]
theorem bad_gsigma (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Σ _ : Unit, (Unit → VoidAt X)), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 133 M2.** As `bad_gprod`, in `Σ' _ : Unit, (Unit → VoidAt X)`. -/
@[stratum L]
theorem bad_gpsigma (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Σ' _ : Unit, (Unit → VoidAt X)), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 133 M2.** As `bad_gprod`, through a `let`. -/
@[stratum L]
theorem bad_glet (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (let T := Unit → VoidAt X; T × Unit), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 133 M2.** As `bad_gprod`, through the definitional alias `ArrProd X`. -/
@[stratum L]
theorem bad_galias (X : famSpace.Exec ()) (_h : X = X → ∃ _ : ArrProd X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 133 M2.** A hang whose premise
`X = X → ∃ _ : (Unit → VoidAt X) ⊕ (Unit → VoidAt X), X = X` is false at every `X` (either side,
applied to `()`). -/
@[stratum L]
theorem bad_gsum (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Unit → VoidAt X) ⊕ (Unit → VoidAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 133 M2.** A hang whose premise `X = X → ArrP X` is false at every `X`
(the field `f`'s first component, applied to `()`). -/
@[stratum L]
theorem bad_gfield (X : famSpace.Exec ()) (_h : X = X → ArrP X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Known false accept (STATE D75), audit 133 M2, until round 136.** A hang whose premise
`X = X → ∃ _ : (Unit → NoP X) ∧ True, X = X`, false at every `X` (refuted below), was accepted:
`Unit → NoP X` is a proposition (a universal into the constructorless predicate `NoP X`), whose
body the guard passed. Since round 136 a predicate with no constructor is a way out
only under a guard that can fail, and `X = X` cannot (`rfl`), so R6 rejects it. -/
@[stratum L]
theorem res_gand (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → NoP X) ∧ True, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **The fail-closed cost of audit 133 M2.** A hang whose premise
`X = X → ∃ _ : (Unit → At 0 X) × Unit, X = X` holds (at `(fun _ => .z X, ())`, below) is
rejected: the product blocks the guard, and its function's codomain `At 0 X`, read unguarded, is no
type shown inhabited, as `bad_at0`'s domain. R6 accepted it at the base 81ad6b35. -/
@[stratum L]
theorem cost_gprod (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → At 0 X) × Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **The fail-closed cost of audit 133 M2.** As `cost_gprod`, at both sides of a `Sum`. -/
@[stratum L]
theorem cost_gsum (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Unit → At 0 X) ⊕ (Unit → At 0 X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`X = X → ∃ _ : (Empty → VoidAt X) × Unit, X = X` holds: the domain `Empty` is empty. -/
@[stratum L]
theorem good_gempty (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Empty → VoidAt X) × Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`X = X → ∃ _ : (Unit → BoxAt X) × Unit, X = X` holds: the codomain `BoxAt X`, read unguarded, is a
structure with no field. -/
@[stratum L]
theorem good_gbox (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → BoxAt X) × Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`X = X → ∃ _ : (Unit → VoidAt X) ⊕ Unit, X = X` holds (at `.inr ()`): the constructor `inr` has no
field that blocks the guard, so the `Sum` does not block it. -/
@[stratum L]
theorem good_gsum (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → VoidAt X) ⊕ Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** A hang whose premise
`X = X → ∃ _ : (Unit → BoxAt X) ⊕ (Unit → BoxAt X), X = X` holds: the `Sum` blocks the guard, and
it is read as its constructor `inl`, whose field is read as `good_gbox`'s. -/
@[stratum L]
theorem good_gsumbox (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Unit → BoxAt X) ⊕ (Unit → BoxAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- The premises of the mutants and of the known false accept of audit 133 M2 are refuted, each at
every `X`. -/
example (X : famSpace.Exec ()) :
    ¬ (X = X → ∃ _ : (Unit → VoidAt X) × Unit, X = X) ∧
    ¬ (X = X → ∃ _ : Unit × (Unit → VoidAt X), X = X) ∧
    ¬ (X = X → ∃ _ : ((Unit → VoidAt X) × Unit) × Unit, X = X) ∧
    ¬ (X = X → ∃ _ : PProd (Unit → VoidAt X) Unit, X = X) ∧
    ¬ (X = X → ∃ _ : ArrBox X, X = X) ∧
    ¬ (X = X → ∃ _ : (Σ _ : Unit, (Unit → VoidAt X)), X = X) ∧
    ¬ (X = X → ∃ _ : (Σ' _ : Unit, (Unit → VoidAt X)), X = X) ∧
    ¬ (X = X → ∃ _ : (let T := Unit → VoidAt X; T × Unit), X = X) ∧
    ¬ (X = X → ∃ _ : ArrProd X, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → VoidAt X) ⊕ (Unit → VoidAt X), X = X) ∧
    ¬ (X = X → ArrP X) ∧
    ¬ (X = X → ∃ _ : (Unit → NoP X) ∧ True, X = X) :=
  ⟨fun h => (h rfl).elim fun f _ => (nomatch f.1 ()),
   fun h => (h rfl).elim fun f _ => (nomatch f.2 ()),
   fun h => (h rfl).elim fun f _ => (nomatch f.1.1 ()),
   fun h => (h rfl).elim fun f _ => (nomatch f.1 ()),
   fun h => (h rfl).elim fun f _ => (nomatch f.f ()),
   fun h => (h rfl).elim fun f _ => (nomatch f.2 ()),
   fun h => (h rfl).elim fun f _ => (nomatch f.2 ()),
   fun h => (h rfl).elim fun f _ => (nomatch f.1 ()),
   fun h => (h rfl).elim fun f _ => (nomatch f.1 ()),
   fun h => (h rfl).elim fun f _ =>
     (match f with | .inl g => nomatch g () | .inr g => nomatch g ()),
   fun h => match h rfl with | ⟨_, f⟩ => (nomatch f.1 ()),
   fun h => (h rfl).elim fun f _ => (nomatch f.1 ())⟩

/-- The premises of the costs and of the positive controls of audit 133 M2 hold (at every `X`). -/
example (X : famSpace.Exec ()) :
    (X = X → ∃ _ : (Unit → At 0 X) × Unit, X = X) ∧
    (X = X → ∃ _ : (Unit → At 0 X) ⊕ (Unit → At 0 X), X = X) ∧
    (X = X → ∃ _ : (Empty → VoidAt X) × Unit, X = X) ∧
    (X = X → ∃ _ : (Unit → BoxAt X) × Unit, X = X) ∧
    (X = X → ∃ _ : (Unit → VoidAt X) ⊕ Unit, X = X) ∧
    (X = X → ∃ _ : (Unit → BoxAt X) ⊕ (Unit → BoxAt X), X = X) :=
  ⟨fun _ => ⟨(fun _ => .z X, ()), rfl⟩, fun _ => ⟨.inl fun _ => .z X, rfl⟩,
   fun _ => ⟨(fun e => e.elim, ()), rfl⟩, fun _ => ⟨(fun _ => .mk X, ()), rfl⟩,
   fun _ => ⟨.inr (), rfl⟩, fun _ => ⟨.inl fun _ => .mk X, rfl⟩⟩

/-! ### Audit 134 H4: an alternative that cannot be built

Each premise is `X = X → ∃ _ : D, X = X`. The mutants put at `D` a `Sum` one of whose
alternatives cannot be built, or a product with a component that has no value; the
replacements put `Empty`, `PEmpty` or the alias `EAlias` (`@[irreducible]` below) at each
alternative of the positive controls of audit 133 M2. -/

/-- A structure with the one field `e : Empty`, so with no value. -/
structure EmptyBox where
  /-- The empty field. -/
  e : Empty

/-- An inductive type whose only constructor has the fields `n : ℕ` and `e : Empty`, so with no
value. -/
inductive EmptyOne : Type where
  | mk (n : ℕ) (e : Empty)

/-- **A mutant of audit 134 H4.** A hang whose premise `X = X → ∃ _ : (Unit → VoidAt X) ⊕ Empty, X
= X` is false at every `X` (`inl` holds a function into `VoidAt X`, applied to `()`, and `inr` holds
a value of `Empty`); R6 accepted it at the base 840a7ecd (the `Sum` did not block the guard: its
constructor `inr` has a field that does not block one) and rejects it now. -/
@[stratum L]
theorem bad_hempty (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → VoidAt X) ⊕ Empty, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** As `bad_hempty`, at `PEmpty`. -/
@[stratum L]
theorem bad_hpempty (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → VoidAt X) ⊕ PEmpty, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** As `bad_hempty`, at `VoidAt X`. -/
@[stratum L]
theorem bad_hvoid (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → VoidAt X) ⊕ VoidAt X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** As `bad_hempty`, at the `@[irreducible]` alias `EAlias` of
`Empty`. -/
@[stratum L]
theorem bad_halias (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → VoidAt X) ⊕ EAlias, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** As `bad_hempty`, through a `let`. -/
@[stratum L]
theorem bad_hlet (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (let E := Empty; (Unit → VoidAt X) ⊕ E), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** A hang whose premise `X = X → ∃ _ : Empty ⊕ Empty, X = X` is
false at every `X`. -/
@[stratum L]
theorem bad_hee (X : famSpace.Exec ()) (_h : X = X → ∃ _ : Empty ⊕ Empty, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** As `bad_hempty`, at three sides, `(Unit → VoidAt X) ⊕ (Unit →
VoidAt X) ⊕ Empty`. -/
@[stratum L]
theorem bad_hthree (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Unit → VoidAt X) ⊕ (Unit → VoidAt X) ⊕ Empty, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** As `bad_hempty`, at the structure `EmptyBox`, whose field `e :
Empty` has no value. -/
@[stratum L]
theorem bad_hbox (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → VoidAt X) ⊕ EmptyBox, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** As `bad_hempty`, at `EmptyOne`, whose only constructor has the
fields `n : ℕ` and `e : Empty`. -/
@[stratum L]
theorem bad_hone (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → VoidAt X) ⊕ EmptyOne, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** `good_gbox` (and `good_gempty`) with its left component replaced
by `Empty`: the premise `X = X → ∃ _ : Empty × Unit, X = X` is false at every `X`. -/
@[stratum L]
theorem bad_hprodl_empty (X : famSpace.Exec ()) (_h : X = X → ∃ _ : Empty × Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** `good_gbox` (and `good_gempty`) with its left component replaced
by `PEmpty`: the premise `X = X → ∃ _ : PEmpty × Unit, X = X` is false at every `X`. -/
@[stratum L]
theorem bad_hprodl_pempty (X : famSpace.Exec ()) (_h : X = X → ∃ _ : PEmpty × Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** `good_gbox` (and `good_gempty`) with its left component replaced
by `EAlias`: the premise `X = X → ∃ _ : EAlias × Unit, X = X` is false at every `X`. -/
@[stratum L]
theorem bad_hprodl_alias (X : famSpace.Exec ()) (_h : X = X → ∃ _ : EAlias × Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** `good_gbox` with its right component replaced by `Empty`: the
premise `X = X → ∃ _ : (Unit → BoxAt X) × Empty, X = X` is false at every `X`. -/
@[stratum L]
theorem bad_hprodr_empty (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Unit → BoxAt X) × Empty, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** `good_gbox` with its right component replaced by `PEmpty`: the
premise `X = X → ∃ _ : (Unit → BoxAt X) × PEmpty, X = X` is false at every `X`. -/
@[stratum L]
theorem bad_hprodr_pempty (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Unit → BoxAt X) × PEmpty, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** `good_gbox` with its right component replaced by `EAlias`: the
premise `X = X → ∃ _ : (Unit → BoxAt X) × EAlias, X = X` is false at every `X`. -/
@[stratum L]
theorem bad_hprodr_alias (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Unit → BoxAt X) × EAlias, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** `good_gempty` with its right component replaced by `Empty`: the
premise `X = X → ∃ _ : (Empty → VoidAt X) × Empty, X = X` is false at every `X`. -/
@[stratum L]
theorem bad_hemptyr_empty (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Empty → VoidAt X) × Empty, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** `good_gempty` with its right component replaced by `PEmpty`: the
premise `X = X → ∃ _ : (Empty → VoidAt X) × PEmpty, X = X` is false at every `X`. -/
@[stratum L]
theorem bad_hemptyr_pempty (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Empty → VoidAt X) × PEmpty, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **A mutant of audit 134 H4.** `good_gempty` with its right component replaced by `EAlias`: the
premise `X = X → ∃ _ : (Empty → VoidAt X) × EAlias, X = X` is false at every `X`. -/
@[stratum L]
theorem bad_hemptyr_alias (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Empty → VoidAt X) × EAlias, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **The fail-closed cost of audit 134 H4.** A hang whose premise `X ≠ X → ∃ _ : VoidAt X, X = X`
holds at every `X` (its guard `X ≠ X` is false) is rejected: `VoidAt X` is shown to have no value,
which no guard passes. R6 accepted it at the base 840a7ecd. -/
@[stratum L]
theorem cost_hne (X : famSpace.Exec ()) (_h : X ≠ X → ∃ _ : VoidAt X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Known false accept (STATE D75), audit 134 H4, until round 136.** A hang whose premise `X = X →
∃ _ : (Unit → VoidAt X) ⊕ At 1 X, X = X`, false at every `X` (refuted below), was accepted: the
indexed family `At 1 X` has a constructor (at the index `0` only), so it was not shown to have no
value, and the guard passed the `Sum`. Since round 136 the constructor's index `0`
is apart from `1`, so `At 1 X` is shown to have no value and R6 rejects the premise. -/
@[stratum L]
theorem res_hat1 (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Unit → VoidAt X) ⊕ At 1 X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gsum` with its left alternative replaced by `Empty`:
the premise `X = X → ∃ _ : Empty ⊕ Unit, X = X` holds (at `.inr ()`). -/
@[stratum L]
theorem good_hsuml_empty (X : famSpace.Exec ()) (_h : X = X → ∃ _ : Empty ⊕ Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gsum` with its left alternative replaced by
`PEmpty`: the premise `X = X → ∃ _ : PEmpty ⊕ Unit, X = X` holds (at `.inr ()`). -/
@[stratum L]
theorem good_hsuml_pempty (X : famSpace.Exec ()) (_h : X = X → ∃ _ : PEmpty ⊕ Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gsum` with its left alternative replaced by
`EAlias`: the premise `X = X → ∃ _ : EAlias ⊕ Unit, X = X` holds (at `.inr ()`). -/
@[stratum L]
theorem good_hsuml_alias (X : famSpace.Exec ()) (_h : X = X → ∃ _ : EAlias ⊕ Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gsumbox` with its left alternative replaced by
`Empty`: the premise holds (at `.inr fun _ => .mk X`). -/
@[stratum L]
theorem good_hboxl_empty (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : Empty ⊕ (Unit → BoxAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gsumbox` with its left alternative replaced by
`PEmpty`: the premise holds (at `.inr fun _ => .mk X`). -/
@[stratum L]
theorem good_hboxl_pempty (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : PEmpty ⊕ (Unit → BoxAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gsumbox` with its left alternative replaced by
`EAlias`: the premise holds (at `.inr fun _ => .mk X`). -/
@[stratum L]
theorem good_hboxl_alias (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : EAlias ⊕ (Unit → BoxAt X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gsumbox` with its right alternative replaced by
`Empty`: the premise holds (at `.inl fun _ => .mk X`). -/
@[stratum L]
theorem good_hboxr_empty (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Unit → BoxAt X) ⊕ Empty, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gsumbox` with its right alternative replaced by
`PEmpty`: the premise holds (at `.inl fun _ => .mk X`). -/
@[stratum L]
theorem good_hboxr_pempty (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Unit → BoxAt X) ⊕ PEmpty, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gsumbox` with its right alternative replaced by
`EAlias`: the premise holds (at `.inl fun _ => .mk X`). -/
@[stratum L]
theorem good_hboxr_alias (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Unit → BoxAt X) ⊕ EAlias, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gempty` with its codomain replaced by `Empty`: the
premise `X = X → ∃ _ : (Empty → Empty) × Unit, X = X` holds. -/
@[stratum L]
theorem good_hcod_empty (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Empty → Empty) × Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gempty` with its codomain replaced by `PEmpty`: the
premise `X = X → ∃ _ : (Empty → PEmpty) × Unit, X = X` holds. -/
@[stratum L]
theorem good_hcod_pempty (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : (Empty → PEmpty) × Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- **Positive control.** `good_gempty` with its codomain replaced by `EAlias`: the
premise `X = X → ∃ _ : (Empty → EAlias) × Unit, X = X` holds. -/
@[stratum L]
theorem good_hcod_alias (X : famSpace.Exec ()) (_h : X = X → ∃ _ : (Empty → EAlias) × Unit, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0

/-- The premises of the mutants and of the known false accept of audit 134 H4 are refuted, each at
every `X`. -/
example (X : famSpace.Exec ()) :
    ¬ (X = X → ∃ _ : (Unit → VoidAt X) ⊕ Empty, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → VoidAt X) ⊕ PEmpty, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → VoidAt X) ⊕ VoidAt X, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → VoidAt X) ⊕ EAlias, X = X) ∧
    ¬ (X = X → ∃ _ : (let E := Empty; (Unit → VoidAt X) ⊕ E), X = X) ∧
    ¬ (X = X → ∃ _ : Empty ⊕ Empty, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → VoidAt X) ⊕ (Unit → VoidAt X) ⊕ Empty, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → VoidAt X) ⊕ EmptyBox, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → VoidAt X) ⊕ EmptyOne, X = X) ∧
    ¬ (X = X → ∃ _ : Empty × Unit, X = X) ∧
    ¬ (X = X → ∃ _ : PEmpty × Unit, X = X) ∧
    ¬ (X = X → ∃ _ : EAlias × Unit, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → BoxAt X) × Empty, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → BoxAt X) × PEmpty, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → BoxAt X) × EAlias, X = X) ∧
    ¬ (X = X → ∃ _ : (Empty → VoidAt X) × Empty, X = X) ∧
    ¬ (X = X → ∃ _ : (Empty → VoidAt X) × PEmpty, X = X) ∧
    ¬ (X = X → ∃ _ : (Empty → VoidAt X) × EAlias, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → VoidAt X) ⊕ At 1 X, X = X) :=
  ⟨fun h => (h rfl).elim fun f _ => (match f with | .inl g => nomatch g () | .inr e => (nomatch e)),
   fun h => (h rfl).elim fun f _ => (match f with | .inl g => nomatch g () | .inr e => (nomatch e)),
   fun h => (h rfl).elim fun f _ => (match f with | .inl g => nomatch g () | .inr e => (nomatch e)),
   fun h => (h rfl).elim fun f _ => (match f with
     | .inl g => nomatch g () | .inr e => (nomatch (e : Empty))),
   fun h => (h rfl).elim fun (f : (Unit → VoidAt X) ⊕ Empty) _ => (match f with
     | .inl g => nomatch g () | .inr e => (nomatch e)),
   fun h => (h rfl).elim fun f _ => (match f with | .inl e => nomatch e | .inr e => (nomatch e)),
   fun h => (h rfl).elim fun f _ => (match f with
     | .inl g => nomatch g () | .inr (.inl g) => nomatch g () | .inr (.inr e) => (nomatch e)),
   fun h => (h rfl).elim fun f _ => (match f with
     | .inl g => nomatch g () | .inr b => (nomatch b.e)),
   fun h => (h rfl).elim fun f _ => (match f with
     | .inl g => nomatch g () | .inr (.mk _ e) => (nomatch e)),
   fun h => (h rfl).elim fun f _ => (nomatch f.1),
   fun h => (h rfl).elim fun f _ => (nomatch f.1),
   fun h => (h rfl).elim fun f _ => (nomatch (f.1 : Empty)),
   fun h => (h rfl).elim fun f _ => (nomatch f.2),
   fun h => (h rfl).elim fun f _ => (nomatch f.2),
   fun h => (h rfl).elim fun f _ => (nomatch (f.2 : Empty)),
   fun h => (h rfl).elim fun f _ => (nomatch f.2),
   fun h => (h rfl).elim fun f _ => (nomatch f.2),
   fun h => (h rfl).elim fun f _ => (nomatch (f.2 : Empty)),
   fun h => (h rfl).elim fun f _ => (match f with | .inl g => nomatch g () | .inr a => (nomatch a))⟩

/-- The premises of the cost and of the replacements that hold of audit 134 H4 hold (at every
`X`). -/
example (X : famSpace.Exec ()) :
    (X ≠ X → ∃ _ : VoidAt X, X = X) ∧
    (X = X → ∃ _ : Empty ⊕ Unit, X = X) ∧ (X = X → ∃ _ : PEmpty ⊕ Unit, X = X) ∧
    (X = X → ∃ _ : EAlias ⊕ Unit, X = X) ∧
    (X = X → ∃ _ : Empty ⊕ (Unit → BoxAt X), X = X) ∧
    (X = X → ∃ _ : PEmpty ⊕ (Unit → BoxAt X), X = X) ∧
    (X = X → ∃ _ : EAlias ⊕ (Unit → BoxAt X), X = X) ∧
    (X = X → ∃ _ : (Unit → BoxAt X) ⊕ Empty, X = X) ∧
    (X = X → ∃ _ : (Unit → BoxAt X) ⊕ PEmpty, X = X) ∧
    (X = X → ∃ _ : (Unit → BoxAt X) ⊕ EAlias, X = X) ∧
    (X = X → ∃ _ : (Empty → Empty) × Unit, X = X) ∧
    (X = X → ∃ _ : (Empty → PEmpty) × Unit, X = X) ∧
    (X = X → ∃ _ : (Empty → EAlias) × Unit, X = X) :=
  ⟨fun h => absurd rfl h,
   fun _ => ⟨.inr (), rfl⟩, fun _ => ⟨.inr (), rfl⟩, fun _ => ⟨.inr (), rfl⟩,
   fun _ => ⟨.inr fun _ => .mk X, rfl⟩, fun _ => ⟨.inr fun _ => .mk X, rfl⟩,
   fun _ => ⟨.inr fun _ => .mk X, rfl⟩, fun _ => ⟨.inl fun _ => .mk X, rfl⟩,
   fun _ => ⟨.inl fun _ => .mk X, rfl⟩, fun _ => ⟨.inl fun _ => .mk X, rfl⟩,
   fun _ => ⟨(fun e => e, ()), rfl⟩, fun _ => ⟨(fun e => e.elim, ()), rfl⟩,
   fun _ => ⟨(fun e => e, ()), rfl⟩⟩

attribute [irreducible] EAlias NAlias

/-! ## R6 rejects the six mutants and the control, and accepts the positive controls -/

-- The delaborator prints the binder of a data domain by name (`∃ x, X = X`) and that of the
-- proof domain `False` as `_`.
/--
error: R6: GPUCore.Tests.LintEmpty.bad_empty is @[stratum L], concludes with a hang and takes the hypothesis h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_fin0 is @[stratum L], concludes with a hang and takes the hypothesis h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_sub is @[stratum L], concludes with a hang and takes the hypothesis h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_void is @[stratum L], concludes with a hang and takes the hypothesis h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_alias is @[stratum L], concludes with a hang and takes the hypothesis h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_field is @[stratum L], concludes with a hang and takes the hypothesis h : EF X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.ctl_false is @[stratum L], concludes with a hang and takes the hypothesis h : ∃ (_ : False), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata bad_empty bad_fin0 bad_sub bad_void bad_alias bad_field ctl_false

/-- info: lint_strata: 2 declarations, no violation -/
#guard_msgs in
#lint_strata good_nat good_field

/-! ## R6 rejects the six audit 125 H3 mutants, and accepts the positive controls and the residual -/

/--
error: R6: GPUCore.Tests.LintEmpty.bad_voidat is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_at1 is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_vfield is @[stratum L], concludes with a hang and takes the hypothesis _h : VF X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_nested is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_nop is @[stratum L], concludes with a hang and takes the hypothesis _h : NoP X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_at0 is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata bad_voidat bad_at1 bad_vfield bad_nested bad_nop bad_at0

/-- info: lint_strata: 2 declarations, no violation -/
#guard_msgs in
#lint_strata good_ati good_box

/-! ## R6 rejects the four audit 126 H6 mutants, and accepts the controls and the residuals -/

/--
error: R6: GPUCore.Tests.LintEmpty.bad_fguard is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_fguard2 is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_ffield is @[stratum L], concludes with a hang and takes the hypothesis _h : FG X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_fsfield is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata bad_fguard bad_fguard2 bad_ffield bad_fsfield

/-- info: lint_strata: 2 declarations, no violation -/
#guard_msgs in
#lint_strata good_fne good_fnat

/-! ## R6 rejects the ten audit 127 H6 mutants, and accepts the controls and the residuals -/

/--
error: R6: GPUCore.Tests.LintEmpty.bad_pick is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_pickfin is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_pick2 is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_pickapp is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_fnbox is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_fnp is @[stratum L], concludes with a hang and takes the hypothesis _h : FnP X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_allpick is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_allne is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), Nonempty p.T, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_allfin is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : PickN X), ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_pickfam is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata bad_pick bad_pickfin bad_pick2 bad_pickapp bad_fnbox bad_fnp bad_allpick bad_allne
  bad_allfin bad_pickfam

/-- info: lint_strata: 2 declarations, no violation -/
#guard_msgs in
#lint_strata good_plist good_pfin

-- The positive controls' domains are shown inhabited by instance search (`provablyInhabited`),
-- the review's and `bad_pickfin`'s are not.
/-- info: [true, true, false, false] -/
#guard_msgs in
open Lean Meta in
#eval show MetaM (List Bool) from do
  let x ← mkAppM ``ExecSpace.Exec #[mkConst ``famSpace, mkConst ``Unit.unit]
  withLocalDeclD `X x fun X => do
    let pick := mkApp (mkConst ``Pick) X
    let pickN := mkApp (mkConst ``PickN) X
    let dom (s : Expr) (c : Expr → MetaM Expr) := withLocalDeclD `p s fun p => do
      mkForallFVars #[p] (← c p)
    let doms := [← dom pick fun p => do mkAppM ``List #[← mkAppM ``Pick.T #[p]],
      ← dom pickN fun p => do
        return mkApp (mkConst ``Fin) (mkNatAdd (← mkAppM ``PickN.n #[p]) (mkNatLit 1)),
      ← dom pick fun p => mkAppM ``Pick.T #[p],
      ← dom pickN fun p => do return mkApp (mkConst ``Fin) (← mkAppM ``PickN.n #[p])]
    doms.mapM provablyInhabited

/-! ## R6 rejects the fourteen audit 129 H4 mutants and its two costs, and accepts the controls
and the residual -/

/--
error: R6: GPUCore.Tests.LintEmpty.bad_link is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), ∃ q, q = p ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linkflip is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), ∃ q, p = q ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linkheq is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), ∃ q, q ≍ p ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linkiff is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), ∃ q, (q = p ↔ True) ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linklet is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X),
  ∃ q,
    q = p ∧
      have r := q;
      ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linkswap is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), ∃ q, (∃ x, X = X) ∧ q = p, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linkalias is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : PickA X), ∃ q, q = p ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linkne is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), ∃ q, q = p ∧ Nonempty q.T, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linkfam is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : PickN X), ∃ q, q = p.n ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linkclosed is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ q, q = { T := Empty } ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linkneg is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ q, ¬Nonempty q.T ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linkfin is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ n, n = 0 ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linkfield is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), LinkP X p, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_linktfield is @[stratum L], concludes with a hang and takes the hypothesis _h : LinkT X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.cost_linkfree is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (x : Pick X), ∃ q x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.good_expick is @[stratum L], concludes with a hang and takes the hypothesis _h : ∃ p x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata bad_link bad_linkflip bad_linkheq bad_linkiff bad_linklet bad_linkswap bad_linkalias
  bad_linkne bad_linkfam bad_linkclosed bad_linkneg bad_linkfin bad_linkfield bad_linktfield
  cost_linkfree good_expick

/-- info: lint_strata: 3 declarations, no violation -/
#guard_msgs in
#lint_strata good_linkfin good_linklist good_nat

/-! ## R6 rejects the three audit 130 M2 mutants and its two costs, and accepts the control and
the residuals -/

/--
error: R6: GPUCore.Tests.LintEmpty.res_implink is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p q : Pick X), q = p → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_guardpick is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_guardfield is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → LinkT X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.cost_guardne is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), Nonempty p.T → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.cost_guardpos is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : PickN X), 0 < p.n → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata res_implink bad_guardpick bad_guardfield cost_guardne cost_guardpos

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata good_guardlist

/-! ## R6 rejects the ten audit 131 M1 mutants, the control and its two costs, and accepts the
positive controls and the residuals -/

/--
error: R6: GPUCore.Tests.LintEmpty.bad_funpick is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funne is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), Nonempty p.T → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funeq is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), X = X → ∃ q, q = p ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funswap is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), X = X → ∃ q, (∃ x, X = X) ∧ q = p, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funiff is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), X = X → ∃ q, (q = p ↔ True) ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funlet is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X),
  X = X →
    have r := p;
    ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funalias is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : PickA X), X = X → ∃ q, q = p ∧ ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funabbrev is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funfin is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : PickN X), X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funfield is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), X = X → FunF X p, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.ctl_funtrue is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), True → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.cost_funex is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ q x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.cost_funfield is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → LinkF X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata bad_funpick bad_funne bad_funeq bad_funswap bad_funiff bad_funlet bad_funalias
  bad_funabbrev bad_funfin bad_funfield ctl_funtrue cost_funex cost_funfield

/-- info: lint_strata: 3 declarations, no violation -/
#guard_msgs in
#lint_strata good_funempty good_funbox good_funlist

/-! ## R6 rejects the audit 132 M3 mutants and accepts its positive controls -/

/--
error: R6: GPUCore.Tests.LintEmpty.res_fununit is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funtrue is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funpunit is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funfin1 is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_funnenat is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata res_fununit bad_funtrue bad_funpunit bad_funfin1 bad_funnenat

/-- info: lint_strata: 3 declarations, no violation -/
#guard_msgs in
#lint_strata good_funvoid good_funfalse good_funboxunit

/-! ## R6 rejects the audit 133 M2 mutants and its two costs, and accepts its positive controls and
its known false accept -/

/--
error: R6: GPUCore.Tests.LintEmpty.bad_gprod is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_gprodr is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_gnest is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_gpprod is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_gbox is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_gsigma is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_gpsigma is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_glet is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_galias is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_gsum is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_gfield is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ArrP X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.cost_gprod is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.cost_gsum is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata bad_gprod bad_gprodr bad_gnest bad_gpprod bad_gbox bad_gsigma bad_gpsigma bad_glet
  bad_galias bad_gsum bad_gfield cost_gprod cost_gsum

/-- info: lint_strata: 4 declarations, no violation -/
#guard_msgs in
#lint_strata good_gempty good_gbox good_gsum good_gsumbox

/-! ## R6 rejects the audit 134 H4 mutants, its cost and `res_outer` and `res_fununiv`, and
accepts its replacements that hold, the positive controls of audit 133 M2 and its known false
accept -/

/--
error: R6: GPUCore.Tests.LintEmpty.bad_hempty is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hpempty is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hvoid is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_halias is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hlet is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hee is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hthree is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hbox is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hone is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hprodl_empty is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hprodl_pempty is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hprodl_alias is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hprodr_empty is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hprodr_pempty is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hprodr_alias is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hemptyr_empty is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hemptyr_pempty is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.bad_hemptyr_alias is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.cost_hne is @[stratum L], concludes with a hang and takes the hypothesis _h : X ≠ X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.res_outer is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.res_fununiv is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), X = X → ∀ (x : p.T), ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata bad_hempty bad_hpempty bad_hvoid bad_halias bad_hlet bad_hee bad_hthree bad_hbox
 bad_hone bad_hprodl_empty bad_hprodl_pempty bad_hprodl_alias bad_hprodr_empty bad_hprodr_pempty
 bad_hprodr_alias bad_hemptyr_empty bad_hemptyr_pempty bad_hemptyr_alias cost_hne res_outer
 res_fununiv

/-- info: lint_strata: 16 declarations, no violation -/
#guard_msgs in
#lint_strata good_hsuml_empty good_hsuml_pempty good_hsuml_alias good_hboxl_empty good_hboxl_pempty
 good_hboxl_alias good_hboxr_empty good_hboxr_pempty good_hboxr_alias good_hcod_empty
 good_hcod_pempty good_hcod_alias good_gsum good_gsumbox good_gbox good_gempty

/-! ## Audit 135 H5: R6 rejects three known false accepts (four more since audit 136 H2) -/

/--
error: R6: GPUCore.Tests.LintEmpty.res_not is @[stratum L], concludes with a hang and takes the hypothesis _h : ¬X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.res_gand is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : (∀ (a : Unit), NoP X) ∧ True), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.res_hat1 is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata res_not res_gand res_hat1

/-! ## Audit 136 H2: R6 rejects the four known false accepts that remained -/

/--
error: R6: GPUCore.Tests.LintEmpty.res_atp is @[stratum L], concludes with a hang and takes the hypothesis _h : AtP 1 X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.res_alleq is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : PickN X), p.n = 0, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.res_allneg is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), ¬Nonempty p.T, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintEmpty.res_guardfalse is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (p : Pick X), Nonempty p.T → False, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata res_atp res_alleq res_allneg res_guardfalse

/-! ## `provablyInhabited`

It finds `ℕ`, `Bool`, `Fin (n + 1)` and `ℕ × Bool`, and not `Empty`, `Fin 0`,
`{n : ℕ // n < 0}`, `Void0`, the `@[irreducible]` alias `NAlias` of `ℕ`, `famSpace.Exec ()`, or
`Empty` under a local instance `Nonempty Empty`. -/

/-- info: ([true, true, true, true], [false, false, false, false, false, false, false]) -/
#guard_msgs in
open Lean Meta in
#eval show MetaM (List Bool × List Bool) from do
  let nat := mkConst ``Nat
  withLocalDeclD `n nat fun n => do
    let fin k := mkApp (mkConst ``Fin) k
    let yes ← [nat, mkConst ``Bool, fin (mkNatAdd n (mkNatLit 1)),
      ← mkAppM ``Prod #[nat, mkConst ``Bool]].mapM provablyInhabited
    let sub ← mkAppM ``Subtype #[← withLocalDeclD `m nat fun m => do
      mkLambdaFVars #[m] (← mkAppM ``LT.lt #[m, mkNatLit 0])]
    let exec ← mkAppM ``ExecSpace.Exec #[mkConst ``famSpace, mkConst ``Unit.unit]
    let no ← [mkConst ``Empty, fin (mkNatLit 0), sub, mkConst ``Void0, mkConst ``NAlias,
      exec].mapM provablyInhabited
    let ne := mkApp (mkConst ``Nonempty [Level.one]) (mkConst ``Empty)
    let loc ← withLocalDecl `i .instImplicit ne fun _ => provablyInhabited (mkConst ``Empty)
    return (yes, no ++ [loc])

/-! ## `provablyEmpty`

Each `true` rests on a checked proof. The answers below are those of the base 5ee8bdaf
(scratch/s131/b/verify/m3-values.lean at both): `true` at `Empty`, `Fin 0`, `{n : ℕ // n < 0}` (by
simp), `ℕ × Empty` and `False`; `false` at `Void0` (an inductive type with no constructor and no
`IsEmpty` instance, which neither the instance search nor simp shows empty), `ℕ`, `Fin 1`, `Pick X`,
`Fin 0 → Empty` (which has a value) and the premise of `res_implink`. -/

/-- info: ([true, true, true, true, true], [false, false, false, false, false, false]) -/
#guard_msgs in
open Lean Meta in
#eval show MetaM (List Bool × List Bool) from do
  let nat := mkConst ``Nat
  let fin k := mkApp (mkConst ``Fin) (mkNatLit k)
  let sub ← mkAppM ``Subtype #[← withLocalDeclD `m nat fun m => do
    mkLambdaFVars #[m] (← mkAppM ``LT.lt #[m, mkNatLit 0])]
  let yes ← [mkConst ``Empty, fin 0, sub, ← mkAppM ``Prod #[nat, mkConst ``Empty],
    mkConst ``False].mapM provablyEmpty
  let exec ← mkAppM ``ExecSpace.Exec #[mkConst ``famSpace, mkConst ``Unit.unit]
  let no ← withLocalDeclD `X exec fun X => do
    let some ci := (← getEnv).find? ``res_implink | throwError "no res_implink"
    let premise ← forallTelescope (ci.type.bindingBody!.instantiate1 X) fun xs _ =>
      inferType xs[0]!
    [mkConst ``Void0, nat, fin 1, mkApp (mkConst ``Pick) X,
      ← mkArrow (fin 0) (mkConst ``Empty), premise].mapM provablyEmpty
  return (yes, no)

/-! ## Evidence that rests on another axiom

Each piece of evidence below is added to a copy of the environment that is then dropped
(`withoutModifyingEnv`), so this module declares no axiom, simproc or instance by it: a simproc that
rewrites `Nonempty ℕ` to `False` by `sorryAx`, an instance `IsEmpty ℕ` by `sorryAx`, one by a fresh
axiom, an instance `Nonempty Empty` by `sorryAx` and an instance `Decidable (0 = 1)` that is
`isTrue (sorryAx (0 = 1))`. At the base ca0d9832, `provablyEmpty ℕ` was `true` at each of the first
three, `provablyInhabited Empty` at the fourth, and `decideProp? (0 = 1)` was `some true` at the
fifth (scratch/s132/b/verify/m2-transient.lean, logs/s132/b/verify-base4.log); now each is `false`
(and `none`), and the controls are as at the base: `provablyEmpty Empty` and `provablyInhabited ℕ`
are `true` and `decideProp? (0 = 1)` is `some false`. The added definitions' messages (the use of
`sorryAx`, an instance's reducibility) are dropped with them. -/

/-- info: ([false, false, false, false, false], true, true, some false) -/
#guard_msgs in
open Lean Meta Simp in
#eval show MetaM (List Bool × Bool × Bool × Option Bool) from do
  let nat := mkConst ``Nat
  let empty := mkConst ``Empty
  let bogus (ty : Expr) : MetaM Expr := do
    return mkApp2 (mkConst ``sorryAx [← getLevel ty]) ty (toExpr false)
  let declareInst (n : Name) (ty v : Expr) (prio : Nat) : MetaM Unit := do
    let msgs := (← getThe Core.State).messages
    withOptions (Elab.async.set · false) <| addDecl <| .defnDecl
      { name := n, levelParams := [], type := ty, value := v, hints := .abbrev, safety := .safe }
    addInstance n .global prio
    modifyThe Core.State fun s => { s with messages := msgs }
  let isEmptyNat := mkApp (mkConst ``IsEmpty [Level.one]) nat
  let zeroOne ← mkEq (mkNatLit 0) (mkNatLit 1)
  let bySimproc ← withoutModifyingEnv do
    let ne := mkApp (mkConst ``Nonempty [Level.one]) nat
    let keys ← withSimpGlobalConfig <| DiscrTree.mkPath ne
    let proc : Simproc := fun _ => do
      return .done { expr := mkConst ``False, proof? := some (← bogus (← mkEq ne (mkConst ``False))) }
    modifyEnv fun env =>
      simprocExtension.modifyState env fun s => s.addCore keys `bogusSimproc true (.inl proc)
    provablyEmpty nat
  let bySorryInst ← withoutModifyingEnv do
    declareInst `bogusInst isEmptyNat (← bogus isEmptyNat) 1000
    provablyEmpty nat
  let byAxiom ← withoutModifyingEnv do
    withOptions (Elab.async.set · false) <| addDecl <| .axiomDecl
      { name := `freshAx, levelParams := [], type := isEmptyNat, isUnsafe := false }
    declareInst `freshInst isEmptyNat (mkConst `freshAx) 1000
    provablyEmpty nat
  let byInhabited ← withoutModifyingEnv do
    let ne := mkApp (mkConst ``Nonempty [Level.one]) empty
    declareInst `bogusNe ne (← bogus ne) 1000
    provablyInhabited empty
  let byDecide ← withoutModifyingEnv do
    declareInst `bogusDec (mkApp (mkConst ``Decidable) zeroOne)
      (mkApp2 (mkConst ``Decidable.isTrue) zeroOne (← bogus zeroOne)) 10000
    return (← decideProp? zeroOne) == some true
  return ([bySimproc, bySorryInst, byAxiom, byInhabited, byDecide], ← provablyEmpty empty,
    ← provablyInhabited nat, ← decideProp? zeroOne)

end GPUCore.Tests.LintEmpty

end
