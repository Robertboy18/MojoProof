module

public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# One witness, one choice, through every connective (  audit 141 H2, H3), every premise and every invariant, every order
 , every goal not read, every goal built, and a
  projection of a constrained value

Regressions of `jointMayBuild`, `jointGoals`, `jointAbstract`, `heldDomain`, `jointGiven`,
`jointRigidHead?`, `premisesJointly`, `projConstrained`, `leftAbstract` and `abstractRoot?` of
GPUCore/LintWalk.lean, read by rule R6
(`aboutWitnessesIn`, `guardCanFail`, `hangEvidenceGaps`).

Audit 139 H1: until round 140 the check that one witness serves every conjunct at once
(`jointMayBuild`) read `And` and `Exists` only, and R6 walked a disjunction's and an `Iff`'s sides
one at a time, so the witness could take one value on one side and another on the other. `TwoJ n 1
X` needs `n = 0` and `TwoJ 0 n X` needs `n = 1` (`TwoJ.eq`), so each `h1_` premise below is false at
every `X` (refuted below, `h1_refuted`): `P ∨ P` on the left (`h1_orl`) and on the right
(`h1_orr`) of the other conjunct, under the guard `X = X` (`h1_org`), `P ↔ True` (`h1_iff`), a
two-constructor inductive of this module (`h1_eith`), `P ∨ False` (`h1_orf`), an `Or` under an
existential inside the conjunct (`h1_orex`), a `PSum` domain (`h1_psum`) and an implication
(`h1_imp`). At the base 69c9d91f R6 accepted `h1_orl`, `h1_orr`, `h1_org`, `h1_iff`, `h1_eith`,
`h1_orex` and `h1_imp`, and rejected `h1_orf` (its `False` side) and `h1_psum` (a data domain it
did not read) (scratch/s140/b/verify/base.lean and base2.lean, committed in this repository
(d8c49849); only their logs, logs/s140/b/verify-base2.log and verify-base3.log, are in the campaign
root). Now `jointGoals` reads every connective: a structure's fields join the goals, an inductive
with two or more constructors (`Or`, `Eith`, `PSum`) is a choice, each constructor tried in its own
state, an indexed family is matched at the shared values, and an implication, a universal or a
negation is read through a domain shown to hold, and otherwise read again under the final
assignment (below); each `h1_` premise is rejected.

The controls `c1_` hold (`c1_hold`): `∃ n, (TwoJ n 1 X ∨ TwoJ 0 n X) ∧ TwoJ 0 n X` (`c1_or`, at
`n := 1`) and `∃ n, TwoJ n 1 X ∧ TwoJ 0 1 X` (`c1_lit`) are accepted, at the base and now. Two
hold and are rejected, conservative rejections: `∃ n, (False ∨ TwoJ n 1 X) ∧ TwoJ n 1 X`
(`c1_orf`, at `n := 0`), rejected at the base too, since R6's walk (`aboutWitnessesIn`) asks each
side of a disjunction to be about the witnesses and an unguarded `False` is not (unchanged); and,
until round 145, `∃ n, ¬ TwoJ n 1 X ∧ TwoJ 0 n X` (`c1_neg`, at `n := 1`), accepted at the base
69c9d91f, whose negation mentions the search variable of `n` that the other conjunct mentions, and
which the shared check did not decide (fail closed). Since round 145 the negation
is read again under the final assignment, `?n := 1`, where its domain `TwoJ 1 1 X` is shown empty,
and `c1_neg` is accepted.

Audit 139 H2: until round 140 a projection of a value was abstract whatever the value's type, so
`s.val X → False` at `s : {f // ∀ x, f x}` (`h2_sub`), false at every `s` and `X` (`s.property X`,
`h2_refuted`), was a guard that the caller can make fail, and so were its forms at a structure
whose proposition field constrains its data field (`h2_struct`) and at a `PSigma` whose second
component is a proof about the first (`h2_psig`); each was accepted at the base. Now
`projConstrained` reads a projection of a structure that has a proposition field, or a data field
whose type mentions the projected one and is not free (a sort, an inhabited type, an enumeration,
another field), as constrained, and `leftAbstract` and `abstractRoot?` do not read it as abstract,
so each is rejected. `h2_opaque` (an `opaque` constant of the subtype) was rejected at the base and
still is. The controls `c2_` (a plain one-field structure, `c2_plain`, and a local predicate,
`c2_local`) hold at a value the caller chooses (`c2_hold`) and are accepted.

Audit 139 M6: until round 140 the shared check spent one unit of its budget of 16 at every
connective, so a conjunction of 16 `True` premises ending in `X = X` was rejected. Now it spends
one at each indexed family it matches, each data field of a structure (an existential's witness),
each choice of a constructor and each step that unfolds a head, and none at a proposition field:
`m6_t17` (17 `True` premises and `X = X`) is accepted. The bound is pinned one step past it: a
conjunction of 16 copies of `X = X` (`m6_e16`) is accepted, and one of 17 (`m6_e17`), true at
every `X`, is rejected (fail closed), as at the base.

Audit 140 H2: until round 141 the shared check (`jointGoals`) dropped a goal that mentions no
variable, and R6's walk passed a proposition of several constructors of the user's as a
proposition, so `∃ n, Eith False (TwoJ n 1 X) ∧ TwoJ 0 n X` (`r2_rev`), false at every `X` (the
left constructor needs `False`, the right `n = 0`, the last conjunct `n = 1`; `r2_refuted`), was
accepted: the left constructor was tried, its `False` dropped, and the last conjunct set `n = 1`.
So were its forms with `0 = 1` (`r2_eq`), a constructor with an `Empty` field (`r2_empty`), a
constructorless proposition (`r2_none`) and three constructors, two impossible (`r2_tri`); `False
∨ TwoJ n 1 X` (`r2_or`) was rejected at the base (R6 walks both sides of `Or`), and still is. Now
a goal that mentions no variable fails its branch when it is shown to have no value or its search
is unknown (fail closed), and R6 walks every constructor of such a proposition as it walks `Or`'s
sides; each `r2_` premise is rejected. The controls `k2_tru` (`Eith True (TwoJ n 1 X)`) and
`k2_tri` (three constructors, all possible) hold at `n := 1` (`k2_hold`) and are accepted, at the
base and now.

Audit 140 H3: until round 141 the fields of an indexed family's constructor were read one by one
(`mayBuildIn`, which accepts a field with no index, as an `Or`, at once), and only the later goals
stayed in the shared check, so `∃ n, Wrap X n ∧ TwoJ 0 n X` (`r3_rev`; `Wrap`'s one constructor
at the index `n` needs `TwoJ n 1 X ∨ TwoJ n 1 X`, so `n = 0`, while the last conjunct needs `n =
1`) was accepted, and so were `Wrap1` (the field `TwoJ n 1 X` alone, `r3_one`), `Wrap2` (two
fields, `r3_two`) and `∃ n, Wrap3 X n` (two fields that need `n = 0` and `n = 1`, `r3_self`), each
false at every `X` (`r3_refuted`). Each family keeps its index (`inductive.autoPromoteIndices` is
off at its declaration; the guard below prints `numIndices 1`). Now the fields join the shared
goals under the constructor's unification, and each is rejected. The control `k3_wrap`, `∃ n, Wrap
X n ∧ TwoJ n 1 X`, holds at `n := 0` (`k3_hold`) and is accepted, at the base and now.

Audit 140 M5: until round 141 `projConstrained` read a field whose type mentions the projected one
and concludes with a sibling field (`v : F f`) as free, one step, so with `CertS`'s fields `f`,
`F`, `v : F f` and `certify : ∀ g, F g → PLift (∀ x, g x)`, `s.f X → False` (`r5_rev`), false at
every `s` and `X` (`(s.certify s.f s.v).down X`, `r5_refuted`), was a guard that can fail, and so
was its form with the consumer two fields away (`Cert2`, `r5_two`). Now the constraint is followed
through every field (a closure), and both are rejected. The control `k5_free` (`FreeS`, the same
fields without `certify`) holds at a record the caller chooses (`k5_hold`) and is accepted. The
base verdicts of these premises (their twins `h2_`, `h3_`, `m5_`, `c2_`, `c3_` and `c5_`): the
witness scratch/s141/b/verify/base.lean, committed in this repository (851a253a), run at
2ad6c270; only its log, logs/s141/b/verify-base.log, is in the campaign root.

Audit 141 H2: until round 142 a bare indexed premise was read by `mayBuild`, which tried a
constructor's fields one at a time, so `WJ X true` (`w2_bare`; `WJ`'s one constructor, at the index
`true`, takes `n : ℕ`, `TwoJ n 1 X` and `TwoJ 0 n X`, which never hold together: `w2_refuted`) was
accepted, and so were its forms as the field of a one-field structure (`SWJ X`, `w2_field`) and
behind a definition (`DWJ X`, `w2_def`); beside `True` (`w2_and`) and behind `¬ ¬` (`w2_nn`) it
was rejected at the base already. `WJ` keeps its index (the literal `true`; the guard below prints
`numIndices 1`, `X` promoted to a parameter). Now every indexed family R6 reads, the bare premise
included, takes the shared check (`jointMayBuild`), and `mayBuild` is deleted; each `w2_` premise
is rejected. The control `o2_bare` (`WJok X true`, the fields `TwoJ n 1 X` and `TwoJ 0 1 X`) holds
at `n := 0` (`o2_hold`) and is accepted, at the base and now.

Audit 141 H3: until round 142 the shared check replaced each argument that mentions a witness by a
metavariable of its own, so with `w := ToyExec.write X` (the execution's `write` field),
`TwoJ 0 w X ∧ TwoJ 0 (Nat.succ w) X` (`w3_rev`, false at every `X`: `w = 1` and `w + 1 = 1`;
`w3_refuted`) was accepted, and so were `TwoJ 0 w X ∧ TwoJ 0 (w + 1) X` (`w3_add`),
`TwoJ (dblJ w) 1 X ∧ TwoJ 0 (halfJ w) X` (`w3_fg`: `2 * w = 0` and `w / 2 = 1`), the two conjuncts
of `w3_rev` as one constructor's fields (`SuccJ X true`, `w3_ctor`), and, read by `mayBuild`, the
bare `TwoJ (dblJ w) (halfJ w) X` (`w3_fun`) and its constructor form (`FunJ X true`, `w3_funf`);
`SuccJ X true ∧ True` (`w3_ctora`), the bare `TwoJ (w + 1) w X` (`w3_mb`, whose first index is
apart from `0`) and its constructor form (`AddJ X true`, `w3_mbf`) were rejected at the base
already. Now each witness is generalized once (`jointAbstract`: `X` is one value
`⟨?w, ?a, ?t, ?r⟩` of `ToyExec`'s four fields, so `ToyExec.write X` is `?w` at every index), and
an index that is a function unification does not invert (`dblJ ?w` against `0`) is not unified
(fail closed); each `w3_` premise is rejected. The control `o3_two`,
`TwoJ 0 (w + 1) X ∧ TwoJ w 1 X`, holds at an execution whose `write` is `0` (`o3_hold`) and is
accepted (at `?w := 0`), at the base and now. The base verdicts of these premises (their twins
`h2_`, `k2_`, `h3_` and `k3_`): the witness scratch/s142/b/verify/base.lean, committed in this
repository, run at b22594a2; only its log, logs/s142/b/verify-base2.log, is in the campaign root.

Audit 142 H1: until round 143 R6 walked the fields of one constructor (a structure's, a
one-constructor proposition's, each constructor's of a choice) one at a time, each indexed field
read by its own shared check, so with `w := ToyExec.write X` the two fields `TwoJ 0 w X` and
`TwoJ 0 (Nat.succ w) X` of a structure (`S2J X`, `s1_st`) passed, the first at `w = 1` and the
second at `w = 0`, though no `X` has both (`s1_refuted`); so did their forms as the fields of a
one-constructor proposition (`I2J X`, `s1_ind`), of a structure nested in a field (`N2J X`,
`s1_nest`) and of both constructors of a proposition (`E2J X`, `s1_two`), and a data field `n`
with the fields `TwoJ n 1 X` and `TwoJ 0 n X` (`SNJ X`, `s1_var`). Under `Exists` (`s1_ex`, whose
shared check reads the structure's fields together) and as a data type of two constructors under
the guard `X = X` (`D2J X`, `s1_data`) they were rejected at the base already. Now every
constructor whose fields R6 walks is first read by the shared check over all its fields at once
(`jointCtorMayBuild`: one assignment per candidate), and each `s1_` premise is rejected. The
controls `t1_st` (`o3_two`'s conjuncts as two fields, `S2okJ`) and `t1_var` (`SNokJ`, at
`n := 0`) hold (`t1_hold`) and are accepted, at the base and now.

Audit 142 H2: until round 143 the shared check made a witness's value of new metavariables
(`jointValue`) and never read those that no goal unified, so a witness `X : {n : ℕ // n = 0}` (a
binder of the type `(objJ SubNJ).Exec ()`, the head `ExecSpace.Exec`, which R6 marks a witness as
it marks `famSpace.Exec ()`) was `⟨?n, ?h⟩`, and `X.val = 1` (`s2_sub`) was built at `?n := 1`,
`?h : 1 = 0` unread; so were `X.n = 1` at a structure whose proof field says `n = 0` (`PZJ`,
`s2_pst`) and `X.n = 0` at one with the dependent data field `f : Fin n` (`DFJ`, `s2_dep`), each
false at every `X` (`s2_refuted`). Now the metavariables of each witness's value are obligations,
read when the goals are done (`jointGoalsIn`), and each `s2_` premise is rejected. The controls
`t2_sub` (`X.val = 0`) and `t2_pst` (`X.n = 0`, its proof field holding) hold at `⟨0, rfl⟩`
(`t2_hold`) and are accepted, at the base and now.

Audit 142 M4: round 142's report said `TwoJ (halfJ w) 1 X` holds at `w = 2`; it does not
(`halfJ 2 = 1`, `q4_two`). It holds at an `X` whose `write` is `0` and at one whose `write` is `1`
(`q4_hold`), and so do `TwoJ (w - 1) 1 X` and (at `0`) `TwoJ (w % 2) 1 X`; R6 rejects all three
(`q4_half`, `q4_sub`, `q4_mod`), at the base and now, since an index that is a function of a
witness that unification does not invert is not unified (fail closed): three true premises
rejected, named conservative rejections. The base verdicts of these premises: the witnesses
scratch/s143/b/verify/base.lean (their twins with `TwoV`) and tip.lean (this module's text of
them), committed in this repository, run at 32e1e820; only their logs, logs/s143/b/verify-base2.log
and verify-tip1.log, are in the campaign root.

Audit 143 H1: until round 144 R6 read each premise of a statement alone (`aboutWitnessesAlone`
per binder), so `w3_rev`'s two conjuncts as two binders, `(_a : TwoJ 0 w X) (_b : TwoJ 0
(Nat.succ w) X)` (`p1_two`), passed, each at its own `X` (`p1_alone`), though no `X` has both
(`p1_refuted`); so did its forms with a harmless third binder `X = X` (`p1_three`, and between the
two, `p1_mid`), in the other order (`p1_rev`) and with the second beside `X = X` in one conjunction
(`p1_conj`). Now the premises about the witnesses alone are read together too (`premisesJointly`,
one `jointGoals` search for all of them), and each `p1_` statement is rejected, its message naming
the premises. The control `q1_two` (`o3_two`'s conjuncts as two binders) holds at `w = 0`
(`q1_hold`) and is accepted, at the base and now.

Audit 143 H2: until round 144 the shared check passed an obligation of a witness's value that is
a function type (`jointGoalsIn`: its metavariable `?n` was no other goal's, and its domain was not
read), so `X.n = 1` was built at a witness of a structure whose proof field says `n = 0` behind
`Unit →` (`PUJ`, `p2_unit`), `True →` (`PTJ`, `p2_true`), `(0 = 0) →` (`PEJ`, `p2_eq`) and an
`abbrev` of `Unit → n = 0` (`PAJ`, `p2_abb`), each false at every `X` (`p2_refuted`); the plain
field is `s2_pst` (above). So was the same invariant as a field of a premise, `FUJ X` with the
fields `X.write = 1` and `Unit → X.write = 0` (`p2_fld`). Now a function type whose domain is
shown to hold (`heldDomain`, at the witnesses' values and under the assignment) is read through to
its codomain, and an obligation tied to the assignment that is not read is unknown (fail closed);
each `p2_` premise is rejected. The controls `q2_unit` and `q2_abb` (`X.n = 0`) hold at
`⟨0, fun _ => rfl⟩` (`q2_hold`) and are accepted, at the base and now. The base verdicts of these
fixtures: the witness scratch/s144/b/verify/base.lean (this module's text of them, in the
namespace `S144B`), committed in this repository, run at c04eb25b; only its log,
logs/s144/b/verify-base1.log, is in the campaign root.

Audit 144 H5: until round 145 the shared check passed an implication whose domain was not shown to
hold when it was read and whose metavariables, as it was written, no other goal shared; a
premise's goal is written with the witness `X`, not its value's metavariables, so
`(_a : w = 0 → w = 1) (_b : w = 0)` (`w := ToyExec.write X`, `p5_ab`) was accepted: `_a` was read
first, its domain `?w = 0` undecided, and passed, and `_b` then set `?w := 0`. In the other order
(`p5_ba`) the premises were rejected (`_a` read through `0 = 0` to `0 = 1`), and so were the two as
one conjunction: `p5_cab` (the implication first) accepted, `p5_cba` rejected. No `X` satisfies
them (`p5_refuted`, `p5_refuted_rev`, `p5_refuted_and`), though each holds alone (`p5_alone`). Now
a forall goal whose domain is not shown to hold is deferred and read again when the other goals
are done, under the final assignment: through its domain when that is now shown to hold (one
step), passed when its domain is shown empty or when no metavariable of it is assigned, one of a
goal read or one of a goal after it, and otherwise unknown (fail closed); each `p5_` statement is
rejected, whatever the order. Audit 144 M1: until round 145 a forall goal that shared
a metavariable with another goal was unknown even when its domain was shown to hold, so
`∃ n, (Unit → TwoJ n 1 X) ∧ TwoJ n 1 X` (`p6_ab`, and with the conjuncts swapped `p6_ba`), true at
`n := 0` (`p6_hold`), was rejected; now a function type whose domain is shown to hold is read
through to its codomain whatever goal shares its metavariables, and both are accepted. The
controls `q5_` (`w = 0 → w = 0` with `w = 0`, in `p5_`'s four forms) hold at `write := 0`
(`q5_hold`) and are accepted, at the base and now. The base verdicts of these fixtures: the
witness scratch/s145/b/verify/h5m1.lean (this module's text of them, in the namespace `S145B`,
named `h5_`, `m1_` and `k5_`), committed in this repository, run at 1ff72a1a; only its log,
logs/s145/b/verify-base1.log, is in the campaign root.

Audit 145 H5: until round 146 a goal the shared check does not read (a local predicate's
application, a projection) was passed and dropped, so `∃ n, (Unit → P X n) ∧ ¬ P X n` (`P` a local
predicate, `p7_ab`) was accepted: the function type was read through `Unit` to `P X ?n`, dropped,
and the negation `P X ?n → False`, deferred with no goal after it and no goal of `done` sharing
`?n`, was passed. The conjuncts swapped (`p7_ba`) were rejected (the negation was tied to the goal
after it), and the pair as two hypotheses, in both orders (`p7_hab`, `p7_hba`), was accepted (each
goal is written with `X`, so none shared a metavariable). No `P` and `X` satisfy them
(`p7_refuted`, `p7_refuted_hyp`), though each conjunct holds alone (`p7_alone`). Now a goal that
is not read joins `done`, marked, and a forall whose domain it is, up to definitional equality with
no metavariable assigned (`jointGiven`), is read through that domain, so each `p7_` statement is
rejected; and a forall deferred whose metavariable such a goal shares is unknown unless their heads
are two different locals or projections (`jointRigidHead?`). The controls `q7_` (`P X n` for
`¬ P X n`, true at `P := True`, `q7_hold`) are accepted, and so are `r7_ab`, `r7_hab` and `r7_hba`
(`¬ Q X n` for `¬ P X n`, a second local predicate, true at `P := True` and `Q := False`,
`r7_hold`); `r7_ba` is rejected, as at the base: its negation is tied to the goal after it (a cost
of failing closed, `r7_hold` its witness). The base verdicts of these fixtures: the witness
scratch/s146/b/verify/h5.lean (this module's text of them, in the namespace `S146B`, named `h5_`,
`k5_` and `j5_`), committed in this repository, run at cc47992d and 1ff72a1a; only its log,
logs/s146/b/verify-base1.log, is in the campaign root.

Audit 146 H1: until round 147 a goal decomposed into its fields (the one-constructor case) left
`done` and only its fields stayed, so `∃ n, P X n ∧ (P X n → Q X ∧ R X) ∧ (P X n → ¬ (Q X ∧ R X))`
(`p8_abc`) was accepted: `P X ?n` was kept unread, the first implication was read through it to
`Q X ∧ R X`, which was decomposed into `Q X` and `R X`, and the second implication's codomain
`¬ (Q X ∧ R X)` has no metavariable, so it was deferred and passed. Now every goal the search
builds (a goal not read, a decomposed goal, a goal with no metavariable) stays in `done`, marked,
and a forall whose domain is one of them up to definitional equality (`jointGiven`) is read
through it; a variable-free forall that is not read through is deferred, so `¬ (Q X ∧ R X)` meets
`Q X ∧ R X` in either order. Each `p8_` statement is rejected: the three orders, the three
hypotheses in two orders, `S` a local predicate `S X` (`p8_local`), an `Iff` (`p8_iff`), the
three-field structure `ThreeJ` (`p8_three`), an `Or` (`p8_or`), the indexed family `TwoJ 0 1 X`
(`p8_two`), propositions with no witness (`p8_prop`) and the plain pair `S ∧ ¬ S` (`p8_ab`,
`p8_ba`); no choice of the predicates and `X` satisfies them (`p8_refuted`, `p8_refuted_hyp`),
though each conjunct holds alone (`p8_alone`). The controls `q8_` (`¬ (Q' X ∧ R' X)` for
`¬ (Q X ∧ R X)`, true at `P Q R := True` and `Q' R' := False`, `q8_hold`) are accepted. The
decomposed and variable-free goals are not in the shared-variable tests of a deferred forall
(only goals read and goals not read are), so the sharing verdicts of the earlier fixtures do not
change. At 42aea624, `#lint_strata` rejected only `p8_local` and `p8_prop` of these and accepted
the controls; at cc47992d it rejected the three orders and `p8_local`, `p8_iff`, `p8_three`,
`p8_or`, `p8_two` and `p8_prop`, accepted the hypotheses and the plain pairs, and rejected
`q8_abc` and `q8_cba` (fail closed). The base verdicts of these fixtures: the witness
scratch/s147/b/verify/h1.lean (this module's text of them, in the namespace `S147B`, named `h1_`,
`n1_`, `i1_`, `t1_`, `o1_`, `x1_`, `v1_`, `s1_` and `c1_`), committed in this repository, run at
42aea624, cc47992d and the fix; only its logs, logs/s147/b/h1-base.log and logs/s147/b/h1-tip.log,
are in the campaign root.

Audit 147 H1: until round 148 an implication read through its domain left `done`, as did the
codomain it reached when that was read through in turn, so `a : A`, `b : A → S`, `c : A → ¬ S`
with `A := P X` and `S := True → Q X` (`p9_abc`) was accepted: `P X` was kept unread, `b` was read
through it to `True → Q X` and that through `True` to `Q X`, and the domain `True → Q X` of `c`'s
negation matched no goal in `done`, so it was deferred and passed. Now an implication read through
stays in `done`, marked as built (`jointFacts`), so `¬ (True → Q X)` is read through it. Each `p9_`
statement is rejected: the review's order and its reverse (`p9_cba`), under an existential in
both orders (`p9_ex`, `p9_exr`), `S := B X → Q X` with `B X` a hypothesis (`p9_held`), a two-step
chain (`p9_chain`) and `S := Unit → Q X` (`p9_unit`); no choice of the predicates and `X`
satisfies them (`p9_refuted`). The controls `q9_` (`¬ (True → Q' X)` for `¬ S`, true at
`P Q R := True` and `Q' := False`, `q9_hold`) are accepted. Built goals are not in the
shared-variable tests of a deferred forall, so the sharing verdicts of the earlier fixtures do not
change. At 968de4de `#lint_strata` accepted every `p9_` and `q9_` fixture. The base verdicts of
these fixtures: the witness scratch/s148/b/verify/h1.lean (this module's text of them, in the
namespace `S148B`, named `h_` and `k_`, with two further rejected cases, `h_direct` and `h_and`),
committed in this repository, run at 968de4de and the fix; only its logs, logs/s148/b/h1-base.log
and logs/s148/b/h1-tip1.log, are in the campaign root.

Audit 148 H5: until round 149 a forall the search deferred was no fact, so `p9_held` without
`_d : B X` (`p10_held`: `a : P X`, `b : P X → B X → Q X`, `c : P X → ¬ (B X → Q X)`, false by
`c a (b a)` with no `B X`) was accepted: `b` was read through `P X` to `B X → Q X`, deferred (its
domain `B X` not shown to hold) and so left out of the facts, and `c`'s `¬ (B X → Q X)`, read
through `P X` and deferred too, matched nothing; both then passed as untied. Now a codomain the
search derives (read through) is marked (`lintJointDerived`) and stays a fact when it is deferred
(`jointFacts`), and every forall deferred, derived or a hypothesis, is a fact for a later negation
(`jointFactsFor`, `jointDeferred`). Each `p10_` statement is rejected: the review's order and its
reverse, under an existential in both orders, every other `p9_` fixture with a held domain
replaced by the local `B X` (`p10_chain`, `p10_chain1`, `p10_unit`), a codomain deferred twice
(`p10_twice`), the negation reached through a chain (`p10_negchain`), a deferred fact read through
by a later implication (`p10_onward`), and the deferred fact a hypothesis (`p10_direct`,
`p10_direct2` and their reverses, `p10_exfact`, `p10_exdirect`); no choice of the predicates and
`X` satisfies them (`p10_refuted`). The controls `q10_` (satisfiable, `q10_hold`) are accepted but
`q10_exnoa` (`p10_ex` without the fact `P X n`), rejected at the base too (fail closed: its two
deferred foralls share `?n`). At e656e2c3 `#lint_strata` accepted every `p10_` fixture but
`p10_direct`, `p10_directr` and `p10_exdirect`, which it rejected fail closed (a deferred forall
left undecided, not the contradiction read), and every
`q10_` fixture but `q10_exnoa`. A forall deferred that is no derived codomain is no fact for a
later implication: reading `Fair`'s `¬ S.killed X → ThreadFair X ∧ …` through the hypothesis
`¬ S.killed X`, itself deferred, rejected `lo_proj` (GPUCoreTest/Lint.lean), true, in a trial
(logs/s149/b/build-lint1.log). The base verdicts: the witness scratch/s149/b/verify/h5.lean (this
module's text of them, in the namespace `S149B`, named `h_` and `k_`), committed in this
repository, run at e656e2c3 and the fix; only its logs, logs/s149/b/h5-base2.log and
logs/s149/b/build-lint2.log, are in the campaign root. -/

public section

namespace GPUCore.Tests.LintJoint

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint

/-- A two-index family of propositions whose one constructor is at the numbers `0 1`. -/
inductive TwoJ : ℕ → ℕ → famSpace.Exec () → Prop
  | z (X : famSpace.Exec ()) : TwoJ 0 1 X

/-- `TwoJ a b X` holds only at `a = 0` and `b = 1` (its one constructor). -/
theorem TwoJ.eq {a b : ℕ} {X : famSpace.Exec ()} (t : TwoJ a b X) : a = 0 ∧ b = 1 := by
  cases t; exact ⟨rfl, rfl⟩

/-- A two-constructor proposition of this module, `Or` under another name. -/
inductive Eith (a b : Prop) : Prop
  | l : a → Eith a b
  | r : b → Eith a b

/-- A structure whose proposition field constrains its data field. -/
structure AllP where
  /-- A predicate on executions. -/
  f : famSpace.Exec () → Prop
  /-- It holds at every execution. -/
  h : ∀ x, f x

/-- A plain one-field structure: nothing constrains its field. -/
structure PlainP where
  /-- A predicate on executions. -/
  f : famSpace.Exec () → Prop

/-- An opaque constant of the subtype of predicates that hold everywhere. -/
opaque oAll : {f : famSpace.Exec () → Prop // ∀ x, f x} := ⟨fun _ => True, fun _ => trivial⟩

/-- `TwoJ n 1 X` and `TwoJ 0 n X` do not hold together (`TwoJ.eq`). -/
theorem TwoJ.clash {n : ℕ} {X : famSpace.Exec ()} (a : TwoJ n 1 X) (b : TwoJ 0 n X) : False := by
  have := (TwoJ.eq a).1; have := (TwoJ.eq b).2; omega

/-- A two-constructor proposition whose left constructor takes an `Empty`. -/
inductive EithE (b : Prop) : Prop
  | l : Empty → EithE b
  | r : b → EithE b

/-- A proposition with no constructor. -/
inductive NoneJ : Prop

/-- A three-constructor proposition. -/
inductive Tri (a b c : Prop) : Prop
  | x : a → Tri a b c
  | y : b → Tri a b c
  | z : c → Tri a b c

set_option inductive.autoPromoteIndices false in
/-- An indexed family whose one constructor needs `TwoJ n 1 X ∨ TwoJ n 1 X`. -/
inductive Wrap (X : famSpace.Exec ()) : ℕ → Prop
  | mk (n : ℕ) : TwoJ n 1 X ∨ TwoJ n 1 X → Wrap X n

set_option inductive.autoPromoteIndices false in
/-- `Wrap` with the field `TwoJ n 1 X` alone. -/
inductive Wrap1 (X : famSpace.Exec ()) : ℕ → Prop
  | mk (n : ℕ) : TwoJ n 1 X → Wrap1 X n

set_option inductive.autoPromoteIndices false in
/-- `Wrap` with two fields, `TwoJ n 1 X` and `X = X`. -/
inductive Wrap2 (X : famSpace.Exec ()) : ℕ → Prop
  | mk (n : ℕ) : TwoJ n 1 X → X = X → Wrap2 X n

set_option inductive.autoPromoteIndices false in
/-- An indexed family whose two fields `TwoJ n 1 X` and `TwoJ 0 n X` never hold together. -/
inductive Wrap3 (X : famSpace.Exec ()) : ℕ → Prop
  | mk (n : ℕ) : TwoJ n 1 X → TwoJ 0 n X → Wrap3 X n

/-- Audit 140 M5's record: `certify` consumes `v : F f` and returns `∀ x, f x`. -/
structure CertS where
  /-- A predicate on executions. -/
  f : famSpace.Exec () → Prop
  /-- A family of types over predicates. -/
  F : (famSpace.Exec () → Prop) → Type
  /-- A value at `f`. -/
  v : F f
  /-- A value at `g` certifies `g` everywhere. -/
  certify : ∀ g, F g → PLift (∀ x, g x)

/-- `CertS` with the consumer two fields away from `f`: `v : F f`, `w : G f v`. -/
structure Cert2 where
  /-- A predicate on executions. -/
  f : famSpace.Exec () → Prop
  /-- A family of types over predicates. -/
  F : (famSpace.Exec () → Prop) → Type
  /-- A value at `f`. -/
  v : F f
  /-- A family of types over values of `F`. -/
  G : ∀ g, F g → Type
  /-- A value at `v`. -/
  w : G f v
  /-- A value of `G g a` certifies `g` everywhere. -/
  certify : ∀ g a, G g a → PLift (∀ x, g x)

/-- `CertS` without its consumer `certify`: nothing constrains `f`. -/
structure FreeS where
  /-- A predicate on executions. -/
  f : famSpace.Exec () → Prop
  /-- A family of types over predicates. -/
  F : (famSpace.Exec () → Prop) → Type
  /-- A value at `f`. -/
  v : F f

/-- Audit 141 H2's `WJ`: one constructor, at the index `true`, that takes `n : ℕ`, `TwoJ n 1 X`
and `TwoJ 0 n X`, which never hold together. -/
inductive WJ : famSpace.Exec () → Bool → Prop
  | mk (X : famSpace.Exec ()) (n : ℕ) : TwoJ n 1 X → TwoJ 0 n X → WJ X true

/-- `WJ` with the fields `TwoJ n 1 X` and `TwoJ 0 1 X`, which hold together at `n := 0`. -/
inductive WJok : famSpace.Exec () → Bool → Prop
  | mk (X : famSpace.Exec ()) (n : ℕ) : TwoJ n 1 X → TwoJ 0 1 X → WJok X true

/-- A one-field structure whose field is `WJ X true`. -/
structure SWJ (X : famSpace.Exec ()) : Prop where
  /-- The field. -/
  h : WJ X true

/-- A definition that unfolds to `WJ X true`. -/
def DWJ (X : famSpace.Exec ()) : Prop := WJ X true

/-- Twice a number. -/
def dblJ (w : ℕ) : ℕ := 2 * w

/-- Half a number, rounded down. -/
def halfJ (w : ℕ) : ℕ := w / 2

/-- One constructor, at `true`, whose fields `TwoJ 0 w X` and `TwoJ 0 (Nat.succ w) X`, at
`w := ToyExec.write X`, need `w = 1` and `w + 1 = 1`. -/
inductive SuccJ : famSpace.Exec () → Bool → Prop
  | mk (X : famSpace.Exec ()) :
      TwoJ 0 (ToyExec.write X) X → TwoJ 0 (Nat.succ (ToyExec.write X)) X → SuccJ X true

/-- One constructor, at `true`, whose field `TwoJ (w + 1) w X` needs `w + 1 = 0`. -/
inductive AddJ : famSpace.Exec () → Bool → Prop
  | mk (X : famSpace.Exec ()) : TwoJ (ToyExec.write X + 1) (ToyExec.write X) X → AddJ X true

/-- One constructor, at `true`, whose field `TwoJ (dblJ w) (halfJ w) X` needs `2 * w = 0` and
`w / 2 = 1`. -/
inductive FunJ : famSpace.Exec () → Bool → Prop
  | mk (X : famSpace.Exec ()) :
      TwoJ (dblJ (ToyExec.write X)) (halfJ (ToyExec.write X)) X → FunJ X true

/-- Audit 142 H1: two fields that need `w = 1` and `w + 1 = 1` (`w := ToyExec.write X`). -/
structure S2J (X : famSpace.Exec ()) : Prop where
  /-- The first field. -/
  a : TwoJ 0 (ToyExec.write X) X
  /-- The second field. -/
  b : TwoJ 0 (Nat.succ (ToyExec.write X)) X

/-- `S2J`'s fields as the fields of a one-constructor inductive proposition. -/
inductive I2J (X : famSpace.Exec ()) : Prop
  | mk : TwoJ 0 (ToyExec.write X) X → TwoJ 0 (Nat.succ (ToyExec.write X)) X → I2J X

/-- `S2J X` nested in a field. -/
structure N2J (X : famSpace.Exec ()) : Prop where
  /-- The field. -/
  s : S2J X

/-- `S2J`'s fields as the fields of each of two constructors. -/
inductive E2J (X : famSpace.Exec ()) : Prop
  | l : TwoJ 0 (ToyExec.write X) X → TwoJ 0 (Nat.succ (ToyExec.write X)) X → E2J X
  | r : TwoJ 0 (ToyExec.write X) X → TwoJ 0 (Nat.succ (ToyExec.write X)) X → E2J X

/-- One constructor with a data field `n` and the fields `TwoJ n 1 X` and `TwoJ 0 n X`, which need
`n = 0` and `n = 1`. -/
inductive SNJ (X : famSpace.Exec ()) : Prop
  | mk (n : ℕ) : TwoJ n 1 X → TwoJ 0 n X → SNJ X

/-- `E2J` as a data type: each of its two constructors takes `S2J`'s two fields. -/
inductive D2J (X : famSpace.Exec ()) : Type
  | l : TwoJ 0 (ToyExec.write X) X → TwoJ 0 (Nat.succ (ToyExec.write X)) X → D2J X
  | r : TwoJ 0 (ToyExec.write X) X → TwoJ 0 (Nat.succ (ToyExec.write X)) X → D2J X

/-- Two fields that hold together at `w = 0`: `o3_two`'s conjuncts `TwoJ 0 (w + 1) X` and
`TwoJ w 1 X`. -/
structure S2okJ (X : famSpace.Exec ()) : Prop where
  /-- The first field. -/
  a : TwoJ 0 (ToyExec.write X + 1) X
  /-- The second field. -/
  b : TwoJ (ToyExec.write X) 1 X

/-- `SNJ` with the fields `TwoJ n 1 X` and `TwoJ 0 1 X`, which hold together at `n := 0`. -/
inductive SNokJ (X : famSpace.Exec ()) : Prop
  | mk (n : ℕ) : TwoJ n 1 X → TwoJ 0 1 X → SNokJ X

/-- Audit 142 H2: the toy space whose executions are `E` (its other fields as `toySpace`'s, with
`complete` false), so a hang's binder `X : (objJ E).Exec ()` is a witness of rule R6. -/
@[expose] def objJ (E : Type) : ExecSpace where
  Launch := Unit
  Agent := Unit
  Exec _ := E
  started _ _ := True
  done _ _ := False
  infinite _ _ := True
  blocked _ _ := False
  launchable _ _ := False
  infiniteRun _ := True
  killed _ := False
  complete _ := False
  mixedSize _ := False
  frozenKept _ := True
  fault _ _ := False
  countedSteps _ := ⊤
  resClosed _ := True
  Prefix _ := Empty
  prefixRunnable _ _ := False
  prefixLaunchable _ _ := False
  device _ := True
  deviceStepAfter _ := True
  Word := Unit
  WordClass := Unit
  awaited _ _ := False
  memKind _ _ := .device
  wordClass _ _ := ()
  coFrFinite _ _ := True
  admissible _ _ := True
  Ev _ := Empty
  Loc := Unit
  Conflict _ _ _ _ := False
  PartialOverlap _ _ _ := False
  evAgent _ := none
  evReached _ := False
  evStores _ _ := False
  evAwaits _ _ := False
  sameBlock _ _ _ := False

/-- The naturals equal to `0` (audit 142 H2's subtype). -/
abbrev SubNJ : Type := {n : ℕ // n = 0}

/-- A structure with a proof field about its data field. -/
structure PZJ where
  /-- The number. -/
  n : ℕ
  /-- It is `0`. -/
  h : n = 0

/-- A structure with a dependent data field. -/
structure DFJ where
  /-- The number. -/
  n : ℕ
  /-- A number below it. -/
  f : Fin n

/-- A companion of rule R3 in this module: a hang with no premise. -/
@[stratum L]
theorem l_comp : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- H1: `P ∨ P` beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem h1_orl (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (TwoJ n 1 X ∨ TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H1: `h1_orl` with its conjuncts swapped. -/
@[stratum L] theorem h1_orr (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, TwoJ 0 n X ∧ (TwoJ n 1 X ∨ TwoJ n 1 X)) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H1: `h1_orl` under the guard `X = X`. -/
@[stratum L] theorem h1_org (X : famSpace.Exec ())
    (_h : X = X → ∃ n : ℕ, (TwoJ n 1 X ∨ TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H1: `P ↔ True` beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem h1_iff (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (TwoJ n 1 X ↔ True) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H1: a two-constructor inductive of this module beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem h1_eith (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, Eith (TwoJ n 1 X) (TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H1: `P ∨ False` beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem h1_orf (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (TwoJ n 1 X ∨ False) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H1: an `Or` under an existential inside the conjunct. -/
@[stratum L] theorem h1_orex (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (∃ _ : Unit, TwoJ n 1 X ∨ TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H1: a `PSum` domain, a choice of data. -/
@[stratum L] theorem h1_psum (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, ∃ _ : PSum (TwoJ n 1 X) (TwoJ n 1 X), TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H1: an implication beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem h1_imp (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (X = X → TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- H1 control: one side of the disjunction fits the other conjunct. -/
@[stratum L] theorem c1_or (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (TwoJ n 1 X ∨ TwoJ 0 n X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H1: a `False` side and a side that fits, true at `n := 0` (a conservative rejection). -/
@[stratum L] theorem c1_orf (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (False ∨ TwoJ n 1 X) ∧ TwoJ n 1 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H1 control: the conjunct `TwoJ 0 1 X` names no variable. -/
@[stratum L] theorem c1_lit (X : famSpace.Exec ()) (_h : ∃ n : ℕ, TwoJ n 1 X ∧ TwoJ 0 1 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H1: a negation that shares the variable, true at `n := 1` (a conservative rejection until
round 145; accepted since). -/
@[stratum L] theorem c1_neg (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, ¬ TwoJ n 1 X ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- H2: a projection of a subtype whose property constrains it. -/
@[stratum L] theorem h2_sub (s : {f : famSpace.Exec () → Prop // ∀ x, f x})
    (X : famSpace.Exec ()) (_h : s.val X → False) : Hangs (earlyAt s) famSpec famPM :=
  l_hangs_early 0
/-- H2: a projection of a structure whose proposition field constrains it. -/
@[stratum L] theorem h2_struct (s : AllP) (X : famSpace.Exec ()) (_h : s.f X → False) :
    Hangs (earlyAt s) famSpec famPM := l_hangs_early 0
/-- H2: a projection of a `PSigma` whose second component is a proof about the first. -/
@[stratum L] theorem h2_psig (s : (f : famSpace.Exec () → Prop) ×' ∀ x, f x)
    (X : famSpace.Exec ()) (_h : s.1 X → False) : Hangs (earlyAt s) famSpec famPM :=
  l_hangs_early 0
/-- H2: a projection of an `opaque` constant of the subtype. -/
@[stratum L] theorem h2_opaque (X : famSpace.Exec ()) (_h : oAll.val X → False) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- H2 control: a projection of a plain one-field structure. -/
@[stratum L] theorem c2_plain (s : PlainP) (X : famSpace.Exec ()) (_h : s.f X → False) :
    Hangs (earlyAt s) famSpec famPM := l_hangs_early 0
/-- H2 control: a local predicate. -/
@[stratum L] theorem c2_local (P : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_h : P X → False) : Hangs (earlyAt P) famSpec famPM := l_hangs_early 0

/-- M6: 17 `True` premises and `X = X`. -/
@[stratum L] theorem m6_t17 (X : famSpace.Exec ())
    (_h : True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧
      True ∧ True ∧ True ∧ True ∧ True ∧ X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- M6: 16 copies of `X = X`, the shared check's bound. -/
@[stratum L] theorem m6_e16 (X : famSpace.Exec ())
    (_h : X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧
      X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- M6: 17 copies of `X = X`, one step past the shared check's bound. -/
@[stratum L] theorem m6_e17 (X : famSpace.Exec ())
    (_h : X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧
      X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Audit 140 H2: the review's `Eith False (TwoJ n 1 X)` beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem r2_rev (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, Eith False (TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 140 H2: `False ∨ TwoJ n 1 X` beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem r2_or (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (False ∨ TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 140 H2: `Eith (0 = 1) (TwoJ n 1 X)` beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem r2_eq (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, Eith ((0 : ℕ) = 1) (TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 140 H2: a constructor with an `Empty` field beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem r2_empty (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, EithE (TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 140 H2: a constructorless proposition as a side, beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem r2_none (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, Eith NoneJ (TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 140 H2: three constructors, two impossible, beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem r2_tri (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, Tri False ((0 : ℕ) = 1) (TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 140 H2 control: a `True` side, which fits the conjunct `TwoJ 0 n X` at `n := 1`. -/
@[stratum L] theorem k2_tru (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, Eith True (TwoJ n 1 X) ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 140 H2 control: three constructors, each possible, one fitting `TwoJ 0 n X`. -/
@[stratum L] theorem k2_tri (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, Tri (TwoJ n 1 X) (TwoJ 0 n X) True ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Audit 140 H3: the review's `Wrap X n` beside the conjunct `TwoJ 0 n X`. -/
@[stratum L] theorem r3_rev (X : famSpace.Exec ()) (_h : ∃ n : ℕ, Wrap X n ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 140 H3: `Wrap1 X n` (the field `TwoJ n 1 X` alone) beside `TwoJ 0 n X`. -/
@[stratum L] theorem r3_one (X : famSpace.Exec ()) (_h : ∃ n : ℕ, Wrap1 X n ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 140 H3: `Wrap2 X n` (two fields) beside `TwoJ 0 n X`. -/
@[stratum L] theorem r3_two (X : famSpace.Exec ()) (_h : ∃ n : ℕ, Wrap2 X n ∧ TwoJ 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 140 H3: `Wrap3 X n`, whose two fields need `n = 0` and `n = 1`. -/
@[stratum L] theorem r3_self (X : famSpace.Exec ()) (_h : ∃ n : ℕ, Wrap3 X n) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 140 H3 control: `Wrap X n` beside `TwoJ n 1 X`, both at `n := 0`. -/
@[stratum L] theorem k3_wrap (X : famSpace.Exec ()) (_h : ∃ n : ℕ, Wrap X n ∧ TwoJ n 1 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Audit 140 M5: a projection of `CertS`, whose `certify` constrains it through `v`. -/
@[stratum L] theorem r5_rev (s : CertS) (X : famSpace.Exec ()) (_h : s.f X → False) :
    Hangs (earlyAt s) famSpec famPM := l_hangs_early 0
/-- Audit 140 M5: a projection of `Cert2`, the consumer two fields away. -/
@[stratum L] theorem r5_two (s : Cert2) (X : famSpace.Exec ()) (_h : s.f X → False) :
    Hangs (earlyAt s) famSpec famPM := l_hangs_early 0
/-- Audit 140 M5 control: a projection of `FreeS`, which no field constrains. -/
@[stratum L] theorem k5_free (s : FreeS) (X : famSpace.Exec ()) (_h : s.f X → False) :
    Hangs (earlyAt s) famSpec famPM := l_hangs_early 0

/-- Audit 141 H2: the review's bare `WJ X true`. -/
@[stratum L] theorem w2_bare (X : famSpace.Exec ()) (_h : WJ X true) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H2: `WJ X true` beside `True`. -/
@[stratum L] theorem w2_and (X : famSpace.Exec ()) (_h : WJ X true ∧ True) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H2: `WJ X true` as the field of a one-field structure. -/
@[stratum L] theorem w2_field (X : famSpace.Exec ()) (_h : SWJ X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H2: `WJ X true` behind `¬ ¬`. -/
@[stratum L] theorem w2_nn (X : famSpace.Exec ()) (_h : ¬ ¬ WJ X true) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H2: `WJ X true` behind a definition. -/
@[stratum L] theorem w2_def (X : famSpace.Exec ()) (_h : DWJ X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H2 control: `WJok X true`, whose fields hold together at `n := 0`. -/
@[stratum L] theorem o2_bare (X : famSpace.Exec ()) (_h : WJok X true) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Audit 141 H3: the review's `TwoJ 0 w X ∧ TwoJ 0 (Nat.succ w) X`, `w` the `write` field. -/
@[stratum L] theorem w3_rev (X : famSpace.Exec ())
    (_h : TwoJ 0 (ToyExec.write X) X ∧ TwoJ 0 (Nat.succ (ToyExec.write X)) X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H3: `w3_rev` with `w + 1` for `Nat.succ w`. -/
@[stratum L] theorem w3_add (X : famSpace.Exec ())
    (_h : TwoJ 0 (ToyExec.write X) X ∧ TwoJ 0 (ToyExec.write X + 1) X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H3: two functions of `w`, `dblJ w = 0` and `halfJ w = 1`, apart. -/
@[stratum L] theorem w3_fg (X : famSpace.Exec ())
    (_h : TwoJ (dblJ (ToyExec.write X)) 1 X ∧ TwoJ 0 (halfJ (ToyExec.write X)) X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H3: `w3_rev`'s conjuncts as one constructor's fields. -/
@[stratum L] theorem w3_ctor (X : famSpace.Exec ()) (_h : SuccJ X true) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H3: `SuccJ X true` beside `True`. -/
@[stratum L] theorem w3_ctora (X : famSpace.Exec ()) (_h : SuccJ X true ∧ True) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H3: the bare `TwoJ (w + 1) w X`, whose first index is never `0`. -/
@[stratum L] theorem w3_mb (X : famSpace.Exec ())
    (_h : TwoJ (ToyExec.write X + 1) (ToyExec.write X) X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H3: `TwoJ (w + 1) w X` as a constructor's field. -/
@[stratum L] theorem w3_mbf (X : famSpace.Exec ()) (_h : AddJ X true) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H3: the bare `TwoJ (dblJ w) (halfJ w) X`. -/
@[stratum L] theorem w3_fun (X : famSpace.Exec ())
    (_h : TwoJ (dblJ (ToyExec.write X)) (halfJ (ToyExec.write X)) X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H3: `TwoJ (dblJ w) (halfJ w) X` as a constructor's field. -/
@[stratum L] theorem w3_funf (X : famSpace.Exec ()) (_h : FunJ X true) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 141 H3 control: two indices of one witness that hold together at `w = 0`. -/
@[stratum L] theorem o3_two (X : famSpace.Exec ())
    (_h : TwoJ 0 (ToyExec.write X + 1) X ∧ TwoJ (ToyExec.write X) 1 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Audit 142 H1: the review's two fields `TwoJ 0 w X` and `TwoJ 0 (Nat.succ w) X` of a structure. -/
@[stratum L] theorem s1_st (X : famSpace.Exec ()) (_h : S2J X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H1: the two fields of a one-constructor inductive proposition. -/
@[stratum L] theorem s1_ind (X : famSpace.Exec ()) (_h : I2J X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H1: the structure nested in a field. -/
@[stratum L] theorem s1_nest (X : famSpace.Exec ()) (_h : N2J X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H1: the structure under `Exists`. -/
@[stratum L] theorem s1_ex (X : famSpace.Exec ()) (_h : ∃ _ : Unit, S2J X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H1: the two fields at each of two constructors of a proposition. -/
@[stratum L] theorem s1_two (X : famSpace.Exec ()) (_h : E2J X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H1: a data field `n` and two fields that need `n = 0` and `n = 1`. -/
@[stratum L] theorem s1_var (X : famSpace.Exec ()) (_h : SNJ X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H1: the two-constructor data type under the guard `X = X`, which cannot fail. -/
@[stratum L] theorem s1_data (X : famSpace.Exec ()) (_h : X = X → D2J X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H1 control: two fields that hold together at `w = 0`. -/
@[stratum L] theorem t1_st (X : famSpace.Exec ()) (_h : S2okJ X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H1 control: a data field `n` and two fields that hold together at `n := 0`. -/
@[stratum L] theorem t1_var (X : famSpace.Exec ()) (_h : SNokJ X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Audit 142 H2: the review's `X.val = 1` at a witness `X : {n : ℕ // n = 0}`. -/
@[stratum L] theorem s2_sub (X : (objJ SubNJ).Exec ())
    (_h : @Subtype.val ℕ (fun n => n = 0) X = 1) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H2: `X.n = 1` at a witness of a structure whose proof field says `n = 0`. -/
@[stratum L] theorem s2_pst (X : (objJ PZJ).Exec ()) (_h : PZJ.n X = 1) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H2: `X.n = 0` at a witness of a structure whose data field is a `Fin n`. -/
@[stratum L] theorem s2_dep (X : (objJ DFJ).Exec ()) (_h : DFJ.n X = 0) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H2 control: `X.val = 0` at a witness `X : {n : ℕ // n = 0}`. -/
@[stratum L] theorem t2_sub (X : (objJ SubNJ).Exec ())
    (_h : @Subtype.val ℕ (fun n => n = 0) X = 0) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 H2 control: `X.n = 0` at a witness of the structure with the proof field. -/
@[stratum L] theorem t2_pst (X : (objJ PZJ).Exec ()) (_h : PZJ.n X = 0) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Audit 142 M4 control: `TwoJ (halfJ w) 1 X`, true at an `X` whose `write` is `0` or `1`. -/
@[stratum L] theorem q4_half (X : famSpace.Exec ()) (_h : TwoJ (halfJ (ToyExec.write X)) 1 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 M4 cost: `TwoJ (w - 1) 1 X`, true at an `X` whose `write` is `0` or `1`. -/
@[stratum L] theorem q4_sub (X : famSpace.Exec ()) (_h : TwoJ (ToyExec.write X - 1) 1 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 142 M4 cost: `TwoJ (w % 2) 1 X`, true at an `X` whose `write` is even. -/
@[stratum L] theorem q4_mod (X : famSpace.Exec ()) (_h : TwoJ (ToyExec.write X % 2) 1 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Each `h1_` premise is refuted at every `X`. -/
theorem h1_refuted (X : famSpace.Exec ()) :
    ¬ (∃ n : ℕ, (TwoJ n 1 X ∨ TwoJ n 1 X) ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, TwoJ 0 n X ∧ (TwoJ n 1 X ∨ TwoJ n 1 X)) ∧
    ¬ (X = X → ∃ n : ℕ, (TwoJ n 1 X ∨ TwoJ n 1 X) ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, (TwoJ n 1 X ↔ True) ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, Eith (TwoJ n 1 X) (TwoJ n 1 X) ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, (TwoJ n 1 X ∨ False) ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, (∃ _ : Unit, TwoJ n 1 X ∨ TwoJ n 1 X) ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, ∃ _ : PSum (TwoJ n 1 X) (TwoJ n 1 X), TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, (X = X → TwoJ n 1 X) ∧ TwoJ 0 n X) := by
  have j : ∀ {n : ℕ}, TwoJ n 1 X → TwoJ 0 n X → False := fun a b => by
    have := (TwoJ.eq a).1; have := (TwoJ.eq b).2; omega
  refine ⟨fun ⟨_, o, b⟩ => o.elim (j · b) (j · b), fun ⟨_, b, o⟩ => o.elim (j · b) (j · b),
    fun h => ?_, fun ⟨_, i, b⟩ => j (i.2 trivial) b, fun ⟨_, e, b⟩ => ?_,
    fun ⟨_, o, b⟩ => o.elim (j · b) False.elim, fun ⟨_, ⟨_, o⟩, b⟩ => o.elim (j · b) (j · b),
    fun ⟨_, s, b⟩ => ?_, fun ⟨_, i, b⟩ => j (i rfl) b⟩
  · obtain ⟨_, o, b⟩ := h rfl; exact o.elim (j · b) (j · b)
  · cases e with
    | l a => exact j a b
    | r a => exact j a b
  · cases s with
    | inl a => exact j a b
    | inr a => exact j a b

/-- Each `c1_` premise holds at every `X`, `c1_neg`'s included. -/
theorem c1_hold (X : famSpace.Exec ()) :
    (∃ n : ℕ, (TwoJ n 1 X ∨ TwoJ 0 n X) ∧ TwoJ 0 n X) ∧
    (∃ n : ℕ, (False ∨ TwoJ n 1 X) ∧ TwoJ n 1 X) ∧ (∃ n : ℕ, TwoJ n 1 X ∧ TwoJ 0 1 X) ∧
    (∃ n : ℕ, ¬ TwoJ n 1 X ∧ TwoJ 0 n X) :=
  ⟨⟨1, .inr (.z X), .z X⟩, ⟨0, .inr (.z X), .z X⟩, ⟨0, .z X, .z X⟩,
    ⟨1, fun t => absurd (TwoJ.eq t).1 (by decide), .z X⟩⟩

/-- Each `h2_` premise is refuted at every `s` and `X`. -/
theorem h2_refuted (X : famSpace.Exec ()) :
    (∀ s : {f : famSpace.Exec () → Prop // ∀ x, f x}, ¬ (s.val X → False)) ∧
    (∀ s : AllP, ¬ (s.f X → False)) ∧
    (∀ s : (f : famSpace.Exec () → Prop) ×' ∀ x, f x, ¬ (s.1 X → False)) ∧
    ¬ (oAll.val X → False) :=
  ⟨fun s h => h (s.property X), fun s h => h (s.h X), fun s h => h (s.2 X),
    fun h => h (oAll.property X)⟩

/-- Each `c2_` premise holds at a value the caller chooses (`fun _ => False`). -/
theorem c2_hold (X : famSpace.Exec ()) :
    (∃ s : PlainP, s.f X → False) ∧ (∃ P : famSpace.Exec () → Prop, P X → False) :=
  ⟨⟨⟨fun _ => False⟩, id⟩, ⟨fun _ => False, id⟩⟩

/-- Each `m6_` premise holds at every `X` (`m6_e16`'s is a tail of `m6_e17`'s). -/
theorem m6_hold (X : famSpace.Exec ()) :
    (True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧ True ∧
      True ∧ True ∧ True ∧ True ∧ True ∧ X = X) ∧
    (X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧
      X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X ∧ X = X) :=
  ⟨⟨trivial, trivial, trivial, trivial, trivial, trivial, trivial, trivial, trivial, trivial,
      trivial, trivial, trivial, trivial, trivial, trivial, trivial, rfl⟩,
    ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩⟩

/-- Each `r2_` premise is refuted at every `X`. -/
theorem r2_refuted (X : famSpace.Exec ()) :
    ¬ (∃ n : ℕ, Eith False (TwoJ n 1 X) ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, (False ∨ TwoJ n 1 X) ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, Eith ((0 : ℕ) = 1) (TwoJ n 1 X) ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, EithE (TwoJ n 1 X) ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, Eith NoneJ (TwoJ n 1 X) ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, Tri False ((0 : ℕ) = 1) (TwoJ n 1 X) ∧ TwoJ 0 n X) := by
  refine ⟨fun ⟨_, e, b⟩ => ?_, fun ⟨_, o, b⟩ => o.elim False.elim (TwoJ.clash · b),
    fun ⟨_, e, b⟩ => ?_, fun ⟨_, e, b⟩ => ?_, fun ⟨_, e, b⟩ => ?_, fun ⟨_, t, b⟩ => ?_⟩
  · cases e with
    | l a => exact a
    | r a => exact TwoJ.clash a b
  · cases e with
    | l a => exact absurd a (by decide)
    | r a => exact TwoJ.clash a b
  · cases e with
    | l a => exact a.elim
    | r a => exact TwoJ.clash a b
  · cases e with
    | l a => exact nomatch a
    | r a => exact TwoJ.clash a b
  · cases t with
    | x a => exact a
    | y a => exact absurd a (by decide)
    | z a => exact TwoJ.clash a b

/-- Each `k2_` premise holds at every `X` (at `n := 1`). -/
theorem k2_hold (X : famSpace.Exec ()) :
    (∃ n : ℕ, Eith True (TwoJ n 1 X) ∧ TwoJ 0 n X) ∧
    (∃ n : ℕ, Tri (TwoJ n 1 X) (TwoJ 0 n X) True ∧ TwoJ 0 n X) :=
  ⟨⟨1, .l trivial, .z X⟩, ⟨1, .y (.z X), .z X⟩⟩

/-- Each `r3_` premise is refuted at every `X`. -/
theorem r3_refuted (X : famSpace.Exec ()) :
    ¬ (∃ n : ℕ, Wrap X n ∧ TwoJ 0 n X) ∧ ¬ (∃ n : ℕ, Wrap1 X n ∧ TwoJ 0 n X) ∧
    ¬ (∃ n : ℕ, Wrap2 X n ∧ TwoJ 0 n X) ∧ ¬ (∃ n : ℕ, Wrap3 X n) := by
  refine ⟨fun ⟨_, w, b⟩ => ?_, fun ⟨_, w, b⟩ => ?_, fun ⟨_, w, b⟩ => ?_, fun ⟨_, w⟩ => ?_⟩
  · cases w with
    | mk _ o => exact o.elim (TwoJ.clash · b) (TwoJ.clash · b)
  · cases w with
    | mk _ a => exact TwoJ.clash a b
  · cases w with
    | mk _ a _ => exact TwoJ.clash a b
  · cases w with
    | mk _ a b => exact TwoJ.clash a b

/-- `k3_wrap`'s premise holds at every `X` (at `n := 0`). -/
theorem k3_hold (X : famSpace.Exec ()) : ∃ n : ℕ, Wrap X n ∧ TwoJ n 1 X :=
  ⟨0, .mk 0 (.inl (.z X)), .z X⟩

/-- Each `r5_` premise is refuted at every record and `X`. -/
theorem r5_refuted (X : famSpace.Exec ()) :
    (∀ s : CertS, ¬ (s.f X → False)) ∧ (∀ s : Cert2, ¬ (s.f X → False)) :=
  ⟨fun s h => h ((s.certify s.f s.v).down X), fun s h => h ((s.certify s.f s.v s.w).down X)⟩

/-- `k5_free`'s premise holds at a record the caller chooses. -/
theorem k5_hold (X : famSpace.Exec ()) : ∃ s : FreeS, s.f X → False :=
  ⟨⟨fun _ => False, fun _ => Unit, ()⟩, id⟩

/-- `WJ X true` has no proof at any `X` (`TwoJ.clash`). -/
theorem WJ.none {X : famSpace.Exec ()} (w : WJ X true) : False := by
  cases w with
  | mk n a b => exact TwoJ.clash a b

/-- Each `w2_` premise is refuted at every `X`. -/
theorem w2_refuted (X : famSpace.Exec ()) :
    ¬ WJ X true ∧ ¬ (WJ X true ∧ True) ∧ ¬ SWJ X ∧ ¬ ¬ ¬ WJ X true ∧ ¬ DWJ X :=
  ⟨WJ.none, fun h => WJ.none h.1, fun h => WJ.none h.h, fun h => h WJ.none, WJ.none⟩

/-- `o2_bare`'s premise holds at every `X` (at `n := 0`). -/
theorem o2_hold (X : famSpace.Exec ()) : WJok X true := .mk X 0 (.z X) (.z X)

/-- Each `w3_` premise is refuted at every `X`. -/
theorem w3_refuted (X : famSpace.Exec ()) :
    ¬ (TwoJ 0 (ToyExec.write X) X ∧ TwoJ 0 (Nat.succ (ToyExec.write X)) X) ∧
    ¬ (TwoJ 0 (ToyExec.write X) X ∧ TwoJ 0 (ToyExec.write X + 1) X) ∧
    ¬ (TwoJ (dblJ (ToyExec.write X)) 1 X ∧ TwoJ 0 (halfJ (ToyExec.write X)) X) ∧
    ¬ SuccJ X true ∧ ¬ (SuccJ X true ∧ True) ∧
    ¬ TwoJ (ToyExec.write X + 1) (ToyExec.write X) X ∧ ¬ AddJ X true ∧
    ¬ TwoJ (dblJ (ToyExec.write X)) (halfJ (ToyExec.write X)) X ∧ ¬ FunJ X true := by
  have rs : ¬ SuccJ X true := fun w => by
    cases w with
    | mk a b => have := (TwoJ.eq a).2; have := (TwoJ.eq b).2; omega
  have ra : ¬ TwoJ (ToyExec.write X + 1) (ToyExec.write X) X := fun t => by
    have := (TwoJ.eq t).1; omega
  have rf : ¬ TwoJ (dblJ (ToyExec.write X)) (halfJ (ToyExec.write X)) X := fun t => by
    have h1 := (TwoJ.eq t).1; have h2 := (TwoJ.eq t).2; simp only [dblJ, halfJ] at h1 h2; omega
  refine ⟨fun ⟨a, b⟩ => ?_, fun ⟨a, b⟩ => ?_, fun ⟨a, b⟩ => ?_, rs, fun h => rs h.1, ra,
    fun w => ?_, rf, fun w => ?_⟩
  · have := (TwoJ.eq a).2; have := (TwoJ.eq b).2; omega
  · have := (TwoJ.eq a).2; have := (TwoJ.eq b).2; omega
  · have h1 := (TwoJ.eq a).1; have h2 := (TwoJ.eq b).2; simp only [dblJ, halfJ] at h1 h2; omega
  · cases w with
    | mk t => exact ra t
  · cases w with
    | mk t => exact rf t

/-- `o3_two`'s premise holds at an execution whose `write` is `0`. -/
theorem o3_hold : ∃ X : famSpace.Exec (),
    TwoJ 0 (ToyExec.write X + 1) X ∧ TwoJ (ToyExec.write X) 1 X :=
  ⟨({ write := 0, arrive := 0, wait := 0, read := 0 } : ToyExec), .z _, .z _⟩

-- `Wrap`, `Wrap1`, `Wrap2` and `Wrap3` keep their index, and audit 141's `WJ`,
-- `WJok`, `SuccJ`, `AddJ` and `FunJ` theirs (the literal `true`, `X` promoted): `numIndices 1`.
/--
info: GPUCore.Tests.LintJoint.Wrap: numParams 1, numIndices 1
---
info: GPUCore.Tests.LintJoint.Wrap1: numParams 1, numIndices 1
---
info: GPUCore.Tests.LintJoint.Wrap2: numParams 1, numIndices 1
---
info: GPUCore.Tests.LintJoint.Wrap3: numParams 1, numIndices 1
---
info: GPUCore.Tests.LintJoint.WJ: numParams 1, numIndices 1
---
info: GPUCore.Tests.LintJoint.WJok: numParams 1, numIndices 1
---
info: GPUCore.Tests.LintJoint.SuccJ: numParams 1, numIndices 1
---
info: GPUCore.Tests.LintJoint.AddJ: numParams 1, numIndices 1
---
info: GPUCore.Tests.LintJoint.FunJ: numParams 1, numIndices 1
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``Wrap, ``Wrap1, ``Wrap2, ``Wrap3, ``WJ, ``WJok, ``SuccJ, ``AddJ, ``FunJ] do
    let some (.inductInfo v) := (← Lean.getEnv).find? n | throwError "no {n}"
    Lean.logInfo m!"{n}: numParams {v.numParams}, numIndices {v.numIndices}"

-- R6's verdict on each declaration above (each error cut before the premise's text): every `h1_`
-- and `h2_` premise, `c1_orf` and `m6_e17` are rejected, and the other controls accepted (`c1_neg`
-- since round 145).
/--
info: R6: GPUCore.Tests.LintJoint.h1_orl is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.h1_orr is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.h1_org is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.h1_iff is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.h1_eith is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.h1_orf is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.h1_orex is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.h1_psum is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.h1_imp is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.c1_or: no violation
---
info: R6: GPUCore.Tests.LintJoint.c1_orf is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.c1_lit: no violation
---
info: GPUCore.Tests.LintJoint.c1_neg: no violation
---
info: R6: GPUCore.Tests.LintJoint.h2_sub is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.h2_struct is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.h2_psig is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.h2_opaque is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.c2_plain: no violation
---
info: GPUCore.Tests.LintJoint.c2_local: no violation
---
info: GPUCore.Tests.LintJoint.m6_t17: no violation
---
info: GPUCore.Tests.LintJoint.m6_e16: no violation
---
info: R6: GPUCore.Tests.LintJoint.m6_e17 is @[stratum L], concludes with a hang and takes the hypothesis _h
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``h1_orl, ``h1_orr, ``h1_org, ``h1_iff, ``h1_eith, ``h1_orf, ``h1_orex, ``h1_psum,
      ``h1_imp, ``c1_or, ``c1_orf, ``c1_lit, ``c1_neg, ``h2_sub, ``h2_struct, ``h2_psig,
      ``h2_opaque, ``c2_plain, ``c2_local, ``m6_t17, ``m6_e16, ``m6_e17] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/-- info: lint_strata: 6 declarations, no violation -/
#guard_msgs in
#lint_strata c1_or c1_lit c2_plain c2_local m6_t17 m6_e16

-- R6's verdict on each audit 140 and audit 141 fixture (each error cut before the premise's text):
-- every `r2_`, `r3_`, `r5_`, `w2_` and `w3_` premise is rejected, and the controls `k2_`, `k3_`,
-- `k5_`, `o2_` and `o3_` are accepted.
/--
info: R6: GPUCore.Tests.LintJoint.r2_rev is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.r2_or is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.r2_eq is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.r2_empty is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.r2_none is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.r2_tri is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.k2_tru: no violation
---
info: GPUCore.Tests.LintJoint.k2_tri: no violation
---
info: R6: GPUCore.Tests.LintJoint.r3_rev is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.r3_one is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.r3_two is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.r3_self is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.k3_wrap: no violation
---
info: R6: GPUCore.Tests.LintJoint.r5_rev is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.r5_two is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.k5_free: no violation
---
info: R6: GPUCore.Tests.LintJoint.w2_bare is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w2_and is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w2_field is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w2_nn is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w2_def is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.o2_bare: no violation
---
info: R6: GPUCore.Tests.LintJoint.w3_rev is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w3_add is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w3_fg is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w3_ctor is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w3_ctora is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w3_mb is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w3_mbf is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w3_fun is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.w3_funf is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.o3_two: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``r2_rev, ``r2_or, ``r2_eq, ``r2_empty, ``r2_none, ``r2_tri, ``k2_tru, ``k2_tri,
      ``r3_rev, ``r3_one, ``r3_two, ``r3_self, ``k3_wrap, ``r5_rev, ``r5_two, ``k5_free,
      ``w2_bare, ``w2_and, ``w2_field, ``w2_nn, ``w2_def, ``o2_bare, ``w3_rev, ``w3_add,
      ``w3_fg, ``w3_ctor, ``w3_ctora, ``w3_mb, ``w3_mbf, ``w3_fun, ``w3_funf, ``o3_two] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/-- info: lint_strata: 6 declarations, no violation -/
#guard_msgs in
#lint_strata k2_tru k2_tri k3_wrap k5_free o2_bare o3_two

/-- Each `s1_` premise is refuted at every `X` (`s1_data`'s is a data type with no value). -/
theorem s1_refuted (X : famSpace.Exec ()) :
    ¬ S2J X ∧ ¬ I2J X ∧ ¬ N2J X ∧ ¬ (∃ _ : Unit, S2J X) ∧ ¬ E2J X ∧ ¬ SNJ X ∧
    ((X = X → D2J X) → False) := by
  have c : TwoJ 0 (ToyExec.write X) X → TwoJ 0 (Nat.succ (ToyExec.write X)) X → False :=
    fun a b => by have := (TwoJ.eq a).2; have := (TwoJ.eq b).2; omega
  have s : ¬ S2J X := fun h => c h.a h.b
  refine ⟨s, fun ⟨a, b⟩ => c a b, fun h => s h.s, fun ⟨_, h⟩ => s h, fun h => ?_,
    fun ⟨_, a, b⟩ => TwoJ.clash a b, fun f => ?_⟩
  · cases h with
    | l a b => exact c a b
    | r a b => exact c a b
  · rcases f rfl with ⟨a, b⟩ | ⟨a, b⟩
    · exact c a b
    · exact c a b

/-- `t1_st`'s premise holds at an execution whose `write` is `0`, and `t1_var`'s at every `X`
(at `n := 0`). -/
theorem t1_hold : (∃ X : famSpace.Exec (), S2okJ X) ∧ ∀ X : famSpace.Exec (), SNokJ X :=
  ⟨⟨({ write := 0, arrive := 0, wait := 0, read := 0 } : ToyExec), ⟨.z _, .z _⟩⟩,
    fun X => .mk 0 (.z X) (.z X)⟩

/-- Each `s2_` premise is refuted at every `X`: the subtype's proof, the proof field `h` and the
bound of `f : Fin n`. -/
theorem s2_refuted :
    (∀ X : (objJ SubNJ).Exec (), ¬ @Subtype.val ℕ (fun n => n = 0) X = 1) ∧
    (∀ X : (objJ PZJ).Exec (), ¬ PZJ.n X = 1) ∧ (∀ X : (objJ DFJ).Exec (), ¬ DFJ.n X = 0) :=
  ⟨fun X _ => by have := @Subtype.property ℕ (fun n => n = 0) X; omega,
    fun X _ => by have := PZJ.h X; omega, fun X _ => by have := (DFJ.f X).isLt; omega⟩

/-- `t2_sub`'s and `t2_pst`'s premises hold at `⟨0, rfl⟩`, a value whose proof field holds. -/
theorem t2_hold : (∃ X : (objJ SubNJ).Exec (), @Subtype.val ℕ (fun n => n = 0) X = 0) ∧
    (∃ X : (objJ PZJ).Exec (), PZJ.n X = 0) :=
  ⟨⟨(⟨0, rfl⟩ : SubNJ), rfl⟩, ⟨(⟨0, rfl⟩ : PZJ), rfl⟩⟩

/-- Round 142's witness corrected: `halfJ 2 = 1`, so `q4_half`'s premise is false
at every `X` whose `write` is `2`. -/
theorem q4_two : halfJ 2 = 1 ∧
    ∀ X : famSpace.Exec (), ToyExec.write X = 2 → ¬ TwoJ (halfJ (ToyExec.write X)) 1 X :=
  ⟨rfl, fun _ hw t => by have := (TwoJ.eq t).1; simp [halfJ, hw] at this⟩

/-- `q4_half`'s premise holds at an `X` whose `write` is `0` and at one whose `write` is `1`;
`q4_sub`'s at both too, and `q4_mod`'s at the one whose `write` is `0`. -/
theorem q4_hold :
    (∃ X : famSpace.Exec (), ToyExec.write X = 0 ∧ TwoJ (halfJ (ToyExec.write X)) 1 X) ∧
    (∃ X : famSpace.Exec (), ToyExec.write X = 1 ∧ TwoJ (halfJ (ToyExec.write X)) 1 X) ∧
    (∃ X : famSpace.Exec (), ToyExec.write X = 0 ∧ TwoJ (ToyExec.write X - 1) 1 X) ∧
    (∃ X : famSpace.Exec (), ToyExec.write X = 1 ∧ TwoJ (ToyExec.write X - 1) 1 X) ∧
    (∃ X : famSpace.Exec (), ToyExec.write X = 0 ∧ TwoJ (ToyExec.write X % 2) 1 X) :=
  ⟨⟨({ write := 0, arrive := 0, wait := 0, read := 0 } : ToyExec), rfl, .z _⟩,
    ⟨({ write := 1, arrive := 0, wait := 0, read := 0 } : ToyExec), rfl, .z _⟩,
    ⟨({ write := 0, arrive := 0, wait := 0, read := 0 } : ToyExec), rfl, .z _⟩,
    ⟨({ write := 1, arrive := 0, wait := 0, read := 0 } : ToyExec), rfl, .z _⟩,
    ⟨({ write := 0, arrive := 0, wait := 0, read := 0 } : ToyExec), rfl, .z _⟩⟩

-- The audit 142 H1 families are plain (`X` a parameter, no index), so R6 reads their constructors'
-- fields (`fieldsAbout`).
/--
info: GPUCore.Tests.LintJoint.I2J: numParams 1, numIndices 0
---
info: GPUCore.Tests.LintJoint.E2J: numParams 1, numIndices 0
---
info: GPUCore.Tests.LintJoint.SNJ: numParams 1, numIndices 0
---
info: GPUCore.Tests.LintJoint.D2J: numParams 1, numIndices 0
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``I2J, ``E2J, ``SNJ, ``D2J] do
    let some (.inductInfo v) := (← Lean.getEnv).find? n | throwError "no {n}"
    Lean.logInfo m!"{n}: numParams {v.numParams}, numIndices {v.numIndices}"

-- R6's verdict on each audit 142 fixture (each error cut before the premise's text): every `s1_`
-- and `s2_` premise is rejected and the controls `t1_` and `t2_` are accepted; the `q4_` premises,
-- true at some `X` (`q4_hold`, proved above), are rejected (conservative rejections, fail closed).
/--
info: R6: GPUCore.Tests.LintJoint.s1_st is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.s1_ind is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.s1_nest is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.s1_ex is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.s1_two is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.s1_var is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.s1_data is @[stratum L], concludes with a hang and takes the parameter _h
---
info: GPUCore.Tests.LintJoint.t1_st: no violation
---
info: GPUCore.Tests.LintJoint.t1_var: no violation
---
info: R6: GPUCore.Tests.LintJoint.s2_sub is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.s2_pst is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.s2_dep is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.t2_sub: no violation
---
info: GPUCore.Tests.LintJoint.t2_pst: no violation
---
info: R6: GPUCore.Tests.LintJoint.q4_half is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.q4_sub is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.q4_mod is @[stratum L], concludes with a hang and takes the hypothesis _h
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``s1_st, ``s1_ind, ``s1_nest, ``s1_ex, ``s1_two, ``s1_var, ``s1_data, ``t1_st, ``t1_var,
      ``s2_sub, ``s2_pst, ``s2_dep, ``t2_sub, ``t2_pst, ``q4_half, ``q4_sub, ``q4_mod] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/-- info: lint_strata: 4 declarations, no violation -/
#guard_msgs in
#lint_strata t1_st t1_var t2_sub t2_pst

/-- Audit 143 H2: a structure whose proof field says `n = 0` behind `Unit →`. -/
structure PUJ where
  /-- The number. -/
  n : ℕ
  /-- It is `0`, at `()`. -/
  h : Unit → n = 0

/-- Audit 143 H2: the proof field behind `True →`. -/
structure PTJ where
  /-- The number. -/
  n : ℕ
  /-- It is `0`, at `trivial`. -/
  h : True → n = 0

/-- Audit 143 H2: the proof field behind `(0 = 0) →`. -/
structure PEJ where
  /-- The number. -/
  n : ℕ
  /-- It is `0`, at `rfl`. -/
  h : (0 = 0) → n = 0

/-- `Unit → n = 0` under another name. -/
abbrev UZJ (n : ℕ) : Prop := Unit → n = 0

/-- Audit 143 H2: the proof field behind an `abbrev` of `Unit → n = 0`. -/
structure PAJ where
  /-- The number. -/
  n : ℕ
  /-- It is `0`, at `()`. -/
  h : UZJ n

/-- Audit 143 H2 as a premise's fields: `X.write = 1` and `Unit → X.write = 0`. -/
structure FUJ (X : famSpace.Exec ()) : Prop where
  /-- The first field. -/
  a : ToyExec.write X = 1
  /-- The second field. -/
  b : Unit → ToyExec.write X = 0

/-- Audit 143 H1: `w3_rev`'s two conjuncts (`w := ToyExec.write X`) as two binders. -/
@[stratum L] theorem p1_two (X : famSpace.Exec ()) (_a : TwoJ 0 (ToyExec.write X) X)
    (_b : TwoJ 0 (Nat.succ (ToyExec.write X)) X) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0
/-- Audit 143 H1: three binders, the third harmless. -/
@[stratum L] theorem p1_three (X : famSpace.Exec ()) (_a : TwoJ 0 (ToyExec.write X) X)
    (_b : TwoJ 0 (Nat.succ (ToyExec.write X)) X) (_c : X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 143 H1: the two binders in the other order. -/
@[stratum L] theorem p1_rev (X : famSpace.Exec ()) (_b : TwoJ 0 (Nat.succ (ToyExec.write X)) X)
    (_a : TwoJ 0 (ToyExec.write X) X) : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 143 H1: the harmless third between the two. -/
@[stratum L] theorem p1_mid (X : famSpace.Exec ()) (_a : TwoJ 0 (ToyExec.write X) X) (_c : X = X)
    (_b : TwoJ 0 (Nat.succ (ToyExec.write X)) X) : Hangs (earlyAt (0 : ℕ)) famSpec famPM :=
  l_hangs_early 0
/-- Audit 143 H1: one binder beside a conjunction. -/
@[stratum L] theorem p1_conj (X : famSpace.Exec ()) (_a : TwoJ 0 (ToyExec.write X) X)
    (_h : TwoJ 0 (Nat.succ (ToyExec.write X)) X ∧ X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 143 H1 control: `o3_two`'s conjuncts as two binders, which hold together at `w = 0`. -/
@[stratum L] theorem q1_two (X : famSpace.Exec ()) (_a : TwoJ 0 (ToyExec.write X + 1) X)
    (_b : TwoJ (ToyExec.write X) 1 X) : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Audit 143 H2: `X.n = 1` behind `Unit →`. -/
@[stratum L] theorem p2_unit (X : (objJ PUJ).Exec ()) (_h : PUJ.n X = 1) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 143 H2: `X.n = 1` behind `True →`. -/
@[stratum L] theorem p2_true (X : (objJ PTJ).Exec ()) (_h : PTJ.n X = 1) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 143 H2: `X.n = 1` behind `(0 = 0) →`. -/
@[stratum L] theorem p2_eq (X : (objJ PEJ).Exec ()) (_h : PEJ.n X = 1) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 143 H2: `X.n = 1` behind an `abbrev` of `Unit → n = 0`. -/
@[stratum L] theorem p2_abb (X : (objJ PAJ).Exec ()) (_h : PAJ.n X = 1) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 143 H2: the invariant as a premise's field. -/
@[stratum L] theorem p2_fld (X : famSpace.Exec ()) (_h : FUJ X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 143 H2 control: `X.n = 0` behind `Unit →`, true at `⟨0, fun _ => rfl⟩`. -/
@[stratum L] theorem q2_unit (X : (objJ PUJ).Exec ()) (_h : PUJ.n X = 0) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 143 H2 control: `X.n = 0` behind the `abbrev`, true at `⟨0, fun _ => rfl⟩`. -/
@[stratum L] theorem q2_abb (X : (objJ PAJ).Exec ()) (_h : PAJ.n X = 0) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- The `p1_` premises do not hold together at any `X`: they need `w = 1` and `w + 1 = 1`. -/
theorem p1_refuted (X : famSpace.Exec ()) :
    TwoJ 0 (ToyExec.write X) X → TwoJ 0 (Nat.succ (ToyExec.write X)) X → False :=
  fun a b => by have := (TwoJ.eq a).2; have := (TwoJ.eq b).2; omega

/-- Each `p1_` premise holds alone, at an `X` of its own (`write` `1`, and `0`). -/
theorem p1_alone : (∃ X : famSpace.Exec (), TwoJ 0 (ToyExec.write X) X) ∧
    ∃ X : famSpace.Exec (), TwoJ 0 (Nat.succ (ToyExec.write X)) X :=
  ⟨⟨({ write := 1, arrive := 0, wait := 0, read := 0 } : ToyExec), .z _⟩,
    ⟨({ write := 0, arrive := 0, wait := 0, read := 0 } : ToyExec), .z _⟩⟩

/-- `q1_two`'s premises hold together at an execution whose `write` is `0`. -/
theorem q1_hold :
    ∃ X : famSpace.Exec (), TwoJ 0 (ToyExec.write X + 1) X ∧ TwoJ (ToyExec.write X) 1 X :=
  ⟨({ write := 0, arrive := 0, wait := 0, read := 0 } : ToyExec), .z _, .z _⟩

/-- Each `p2_` premise is refuted at every `X`: the proof field at `()`, `trivial` or `rfl`, and
`FUJ`'s two fields. -/
theorem p2_refuted :
    (∀ X : (objJ PUJ).Exec (), ¬ PUJ.n X = 1) ∧ (∀ X : (objJ PTJ).Exec (), ¬ PTJ.n X = 1) ∧
    (∀ X : (objJ PEJ).Exec (), ¬ PEJ.n X = 1) ∧ (∀ X : (objJ PAJ).Exec (), ¬ PAJ.n X = 1) ∧
    (∀ X : famSpace.Exec (), ¬ FUJ X) :=
  ⟨fun X _ => by have := PUJ.h X (); omega, fun X _ => by have := PTJ.h X trivial; omega,
    fun X _ => by have := PEJ.h X rfl; omega, fun X _ => by have := PAJ.h X (); omega,
    fun _ f => by have := f.a; have := f.b (); omega⟩

/-- `q2_unit`'s and `q2_abb`'s premises hold at `⟨0, fun _ => rfl⟩`, a value whose proof field
holds. -/
theorem q2_hold :
    (∃ X : (objJ PUJ).Exec (), PUJ.n X = 0) ∧ (∃ X : (objJ PAJ).Exec (), PAJ.n X = 0) :=
  ⟨⟨(⟨0, fun _ => rfl⟩ : PUJ), rfl⟩, ⟨(⟨0, fun _ => rfl⟩ : PAJ), rfl⟩⟩

-- R6's verdict on each audit 143 fixture (each error cut before the premise's text): every `p1_`
-- statement (its premises read together) and every `p2_` premise is rejected, and the controls
-- `q1_two`, `q2_unit` and `q2_abb` are accepted. The plain proof field is `s2_pst`, pinned above.
/--
info: R6: GPUCore.Tests.LintJoint.p1_two is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p1_three is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p1_rev is @[stratum L], concludes with a hang and takes the hypotheses _b
---
info: R6: GPUCore.Tests.LintJoint.p1_mid is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p1_conj is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: GPUCore.Tests.LintJoint.q1_two: no violation
---
info: R6: GPUCore.Tests.LintJoint.p2_unit is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p2_true is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p2_eq is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p2_abb is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p2_fld is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.q2_unit: no violation
---
info: GPUCore.Tests.LintJoint.q2_abb: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p1_two, ``p1_three, ``p1_rev, ``p1_mid, ``p1_conj, ``q1_two, ``p2_unit, ``p2_true,
      ``p2_eq, ``p2_abb, ``p2_fld, ``q2_unit, ``q2_abb] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/-- info: lint_strata: 3 declarations, no violation -/
#guard_msgs in
#lint_strata q1_two q2_unit q2_abb

/-- Audit 144 H5: `w = 0 → w = 1` and `w = 0` (`w := ToyExec.write X`), the implication first. -/
@[stratum L] theorem p5_ab (X : famSpace.Exec ())
    (_a : ToyExec.write X = 0 → ToyExec.write X = 1) (_b : ToyExec.write X = 0) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 144 H5: the two binders in the other order, the equation first. -/
@[stratum L] theorem p5_ba (X : famSpace.Exec ()) (_b : ToyExec.write X = 0)
    (_a : ToyExec.write X = 0 → ToyExec.write X = 1) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 144 H5: the two as one conjunction, the implication first. -/
@[stratum L] theorem p5_cab (X : famSpace.Exec ())
    (_h : (ToyExec.write X = 0 → ToyExec.write X = 1) ∧ ToyExec.write X = 0) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 144 H5: the two as one conjunction, the equation first. -/
@[stratum L] theorem p5_cba (X : famSpace.Exec ())
    (_h : ToyExec.write X = 0 ∧ (ToyExec.write X = 0 → ToyExec.write X = 1)) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 144 M1: `Unit → TwoJ n 1 X` beside `TwoJ n 1 X`, which share `n`, the function type
first; true at `n := 0`. -/
@[stratum L] theorem p6_ab (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (Unit → TwoJ n 1 X) ∧ TwoJ n 1 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 144 M1: the conjuncts swapped. -/
@[stratum L] theorem p6_ba (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, TwoJ n 1 X ∧ (Unit → TwoJ n 1 X)) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 144 H5 control: `w = 0 → w = 0` and `w = 0`, the implication first. -/
@[stratum L] theorem q5_ab (X : famSpace.Exec ())
    (_a : ToyExec.write X = 0 → ToyExec.write X = 0) (_b : ToyExec.write X = 0) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 144 H5 control: the equation first. -/
@[stratum L] theorem q5_ba (X : famSpace.Exec ()) (_b : ToyExec.write X = 0)
    (_a : ToyExec.write X = 0 → ToyExec.write X = 0) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 144 H5 control: one conjunction, the implication first. -/
@[stratum L] theorem q5_cab (X : famSpace.Exec ())
    (_h : (ToyExec.write X = 0 → ToyExec.write X = 0) ∧ ToyExec.write X = 0) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- Audit 144 H5 control: one conjunction, the equation first. -/
@[stratum L] theorem q5_cba (X : famSpace.Exec ())
    (_h : ToyExec.write X = 0 ∧ (ToyExec.write X = 0 → ToyExec.write X = 0)) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- `p5_ab`'s premises do not hold together at any `X`: the implication at the equation gives
`0 = 1`. -/
theorem p5_refuted (X : famSpace.Exec ()) :
    (ToyExec.write X = 0 → ToyExec.write X = 1) → ToyExec.write X = 0 → False :=
  fun h a => by have := h a; omega

/-- `p5_ba`'s premises, in its order, do not hold together at any `X`. -/
theorem p5_refuted_rev (X : famSpace.Exec ()) :
    ToyExec.write X = 0 → (ToyExec.write X = 0 → ToyExec.write X = 1) → False :=
  fun a h => by have := h a; omega

/-- `p5_cab`'s and `p5_cba`'s premises (the two conjunctions) are false at every `X`. -/
theorem p5_refuted_and (X : famSpace.Exec ()) :
    ¬ ((ToyExec.write X = 0 → ToyExec.write X = 1) ∧ ToyExec.write X = 0) ∧
    ¬ (ToyExec.write X = 0 ∧ (ToyExec.write X = 0 → ToyExec.write X = 1)) :=
  ⟨fun ⟨h, a⟩ => by have := h a; omega, fun ⟨a, h⟩ => by have := h a; omega⟩

/-- Each of `p5_ab`'s premises holds alone, at an `X` of its own (`write` `1`, and `0`). -/
theorem p5_alone : (∃ X : famSpace.Exec (), ToyExec.write X = 0 → ToyExec.write X = 1) ∧
    ∃ X : famSpace.Exec (), ToyExec.write X = 0 :=
  ⟨⟨({ write := 1, arrive := 0, wait := 0, read := 0 } : ToyExec), fun h => by simp at h⟩,
    ⟨({ write := 0, arrive := 0, wait := 0, read := 0 } : ToyExec), rfl⟩⟩

/-- `p6_ab`'s and `p6_ba`'s premises hold at every `X`, at `n := 0` with `TwoJ.z X` twice. -/
theorem p6_hold (X : famSpace.Exec ()) :
    (∃ n : ℕ, (Unit → TwoJ n 1 X) ∧ TwoJ n 1 X) ∧ ∃ n : ℕ, TwoJ n 1 X ∧ (Unit → TwoJ n 1 X) :=
  ⟨⟨0, fun _ => .z X, .z X⟩, ⟨0, .z X, fun _ => .z X⟩⟩

/-- The `q5_` premises hold together at an execution whose `write` is `0`. -/
theorem q5_hold : ∃ X : famSpace.Exec (),
    (ToyExec.write X = 0 → ToyExec.write X = 0) ∧ ToyExec.write X = 0 :=
  ⟨({ write := 0, arrive := 0, wait := 0, read := 0 } : ToyExec), id, rfl⟩

-- R6's verdict on each audit 144 fixture (each error cut before the premise's text): every `p5_`
-- statement is rejected, in both orders and both forms, and `p6_ab`, `p6_ba` and the controls `q5_`
-- are accepted.
/--
info: R6: GPUCore.Tests.LintJoint.p5_ab is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p5_ba is @[stratum L], concludes with a hang and takes the hypotheses _b
---
info: R6: GPUCore.Tests.LintJoint.p5_cab is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p5_cba is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.p6_ab: no violation
---
info: GPUCore.Tests.LintJoint.p6_ba: no violation
---
info: GPUCore.Tests.LintJoint.q5_ab: no violation
---
info: GPUCore.Tests.LintJoint.q5_ba: no violation
---
info: GPUCore.Tests.LintJoint.q5_cab: no violation
---
info: GPUCore.Tests.LintJoint.q5_cba: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p5_ab, ``p5_ba, ``p5_cab, ``p5_cba, ``p6_ab, ``p6_ba, ``q5_ab, ``q5_ba, ``q5_cab,
      ``q5_cba] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/-- info: lint_strata: 6 declarations, no violation -/
#guard_msgs in
#lint_strata p6_ab p6_ba q5_ab q5_ba q5_cab q5_cba

/-- Audit 145 H5: `∃ n, (Unit → P X n) ∧ ¬ P X n`, `P` a local predicate, the function type
first. -/
@[stratum L] theorem p7_ab (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (Unit → P X n) ∧ ¬ P X n) : Hangs (earlyAt P) famSpec famPM :=
  l_hangs_early 0
/-- Audit 145 H5: the conjuncts swapped. -/
@[stratum L] theorem p7_ba (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, ¬ P X n ∧ (Unit → P X n)) : Hangs (earlyAt P) famSpec famPM :=
  l_hangs_early 0
/-- Audit 145 H5: the pair as two hypotheses at `n := ToyExec.write X`, the function type
first. -/
@[stratum L] theorem p7_hab (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_a : Unit → P X (ToyExec.write X)) (_b : ¬ P X (ToyExec.write X)) :
    Hangs (earlyAt P) famSpec famPM := l_hangs_early 0
/-- Audit 145 H5: the two hypotheses, the negation first. -/
@[stratum L] theorem p7_hba (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_b : ¬ P X (ToyExec.write X)) (_a : Unit → P X (ToyExec.write X)) :
    Hangs (earlyAt P) famSpec famPM := l_hangs_early 0
/-- Audit 145 H5 control: `P X n` for `¬ P X n`, the function type first. -/
@[stratum L] theorem q7_ab (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (Unit → P X n) ∧ P X n) : Hangs (earlyAt P) famSpec famPM :=
  l_hangs_early 0
/-- Audit 145 H5 control: the conjuncts swapped. -/
@[stratum L] theorem q7_ba (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, P X n ∧ (Unit → P X n)) : Hangs (earlyAt P) famSpec famPM :=
  l_hangs_early 0
/-- Audit 145 H5 control: two hypotheses, the function type first. -/
@[stratum L] theorem q7_hab (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_a : Unit → P X (ToyExec.write X)) (_b : P X (ToyExec.write X)) :
    Hangs (earlyAt P) famSpec famPM := l_hangs_early 0
/-- Audit 145 H5 control: two hypotheses, the other order. -/
@[stratum L] theorem q7_hba (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_b : P X (ToyExec.write X)) (_a : Unit → P X (ToyExec.write X)) :
    Hangs (earlyAt P) famSpec famPM := l_hangs_early 0
/-- Audit 145 H5 control: `¬ Q X n` for a second local predicate `Q`, the function type
first. -/
@[stratum L] theorem r7_ab (P Q : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (Unit → P X n) ∧ ¬ Q X n) : Hangs (earlyAt (P, Q)) famSpec famPM :=
  l_hangs_early 0
/-- Audit 145 H5 control: the conjuncts swapped. -/
@[stratum L] theorem r7_ba (P Q : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, ¬ Q X n ∧ (Unit → P X n)) : Hangs (earlyAt (P, Q)) famSpec famPM :=
  l_hangs_early 0
/-- Audit 145 H5 control: two hypotheses, the function type first. -/
@[stratum L] theorem r7_hab (P Q : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_a : Unit → P X (ToyExec.write X)) (_b : ¬ Q X (ToyExec.write X)) :
    Hangs (earlyAt (P, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 145 H5 control: two hypotheses, the other order. -/
@[stratum L] theorem r7_hba (P Q : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_b : ¬ Q X (ToyExec.write X)) (_a : Unit → P X (ToyExec.write X)) :
    Hangs (earlyAt (P, Q)) famSpec famPM := l_hangs_early 0

/-- `p7_ab`'s and `p7_ba`'s premises are false at every `P` and `X`: apply the function to `()`
and the negation to the result. -/
theorem p7_refuted (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ()) :
    ((∃ n : ℕ, (Unit → P X n) ∧ ¬ P X n) → False) ∧
    ((∃ n : ℕ, ¬ P X n ∧ (Unit → P X n)) → False) :=
  ⟨fun ⟨_, h, k⟩ => k (h ()), fun ⟨_, k, h⟩ => k (h ())⟩

/-- `p7_hab`'s and `p7_hba`'s premises, each in its order, do not hold together at any `P` and
`X`. -/
theorem p7_refuted_hyp (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ()) :
    ((Unit → P X (ToyExec.write X)) → ¬ P X (ToyExec.write X) → False) ∧
    (¬ P X (ToyExec.write X) → (Unit → P X (ToyExec.write X)) → False) :=
  ⟨fun h k => k (h ()), fun k h => k (h ())⟩

/-- Each of `p7_ab`'s conjuncts holds alone, at a predicate of its own: `Unit → P X n` at
`P := True`, `¬ P X n` at `P := False` (every `X`, every `n`). -/
theorem p7_alone (X : famSpace.Exec ()) (n : ℕ) :
    (∃ P : famSpace.Exec () → ℕ → Prop, Unit → P X n) ∧
    ∃ P : famSpace.Exec () → ℕ → Prop, ¬ P X n :=
  ⟨⟨fun _ _ => True, fun _ => trivial⟩, ⟨fun _ _ => False, id⟩⟩

/-- The `q7_` premises hold at `P := True`, at every `X` (`n := 0` for the existentials). -/
theorem q7_hold : ∃ P : famSpace.Exec () → ℕ → Prop, ∀ X : famSpace.Exec (),
    (∃ n : ℕ, (Unit → P X n) ∧ P X n) ∧ (∃ n : ℕ, P X n ∧ (Unit → P X n)) ∧
    ((Unit → P X (ToyExec.write X)) ∧ P X (ToyExec.write X)) :=
  ⟨fun _ _ => True, fun _ =>
    ⟨⟨0, fun _ => trivial, trivial⟩, ⟨0, trivial, fun _ => trivial⟩, fun _ => trivial, trivial⟩⟩

/-- The `r7_` premises hold at `P := True` and `Q := False`, at every `X` (`n := 0` for the
existentials). -/
theorem r7_hold : ∃ P Q : famSpace.Exec () → ℕ → Prop, ∀ X : famSpace.Exec (),
    (∃ n : ℕ, (Unit → P X n) ∧ ¬ Q X n) ∧ (∃ n : ℕ, ¬ Q X n ∧ (Unit → P X n)) ∧
    ((Unit → P X (ToyExec.write X)) ∧ ¬ Q X (ToyExec.write X)) :=
  ⟨fun _ _ => True, fun _ _ => False, fun _ =>
    ⟨⟨0, fun _ => trivial, id⟩, ⟨0, id, fun _ => trivial⟩, fun _ => trivial, id⟩⟩

-- R6's verdict on each audit 145 fixture (each error cut before the premise's text)
/--
info: R6: GPUCore.Tests.LintJoint.p7_ab is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p7_ba is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p7_hab is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p7_hba is @[stratum L], concludes with a hang and takes the hypotheses _b
---
info: GPUCore.Tests.LintJoint.q7_ab: no violation
---
info: GPUCore.Tests.LintJoint.q7_ba: no violation
---
info: GPUCore.Tests.LintJoint.q7_hab: no violation
---
info: GPUCore.Tests.LintJoint.q7_hba: no violation
---
info: GPUCore.Tests.LintJoint.r7_ab: no violation
---
info: R6: GPUCore.Tests.LintJoint.r7_ba is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.r7_hab: no violation
---
info: GPUCore.Tests.LintJoint.r7_hba: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p7_ab, ``p7_ba, ``p7_hab, ``p7_hba, ``q7_ab, ``q7_ba, ``q7_hab, ``q7_hba, ``r7_ab,
      ``r7_ba, ``r7_hab, ``r7_hba] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/-- A three-field structure of three local predicates at `X` (audit 146 H1's `S`, three
fields). -/
structure ThreeJ (Q R T : famSpace.Exec () → Prop) (X : famSpace.Exec ()) : Prop where
  q : Q X
  r : R X
  t : T X

/-- Audit 146 H1: `∃ n, A n ∧ (A n → S) ∧ (A n → ¬ S)` with `A n := P X n` and
`S := Q X ∧ R X`, in the order of the review. -/
@[stratum L] theorem p8_abc (P : famSpace.Exec () → ℕ → Prop) (Q R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, P X n ∧ (P X n → Q X ∧ R X) ∧ (P X n → ¬ (Q X ∧ R X))) :
    Hangs (earlyAt (P, Q, R)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1: the conjuncts reversed. -/
@[stratum L] theorem p8_cba (P : famSpace.Exec () → ℕ → Prop) (Q R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, (P X n → ¬ (Q X ∧ R X)) ∧ (P X n → Q X ∧ R X) ∧ P X n) :
    Hangs (earlyAt (P, Q, R)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1: the fact last. -/
@[stratum L] theorem p8_bca (P : famSpace.Exec () → ℕ → Prop) (Q R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, (P X n → Q X ∧ R X) ∧ (P X n → ¬ (Q X ∧ R X)) ∧ P X n) :
    Hangs (earlyAt (P, Q, R)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1: the premise as three hypotheses at `n := ToyExec.write X`. -/
@[stratum L] theorem p8_habc (P : famSpace.Exec () → ℕ → Prop) (Q R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_a : P X (ToyExec.write X)) (_b : P X (ToyExec.write X) → Q X ∧ R X)
    (_c : P X (ToyExec.write X) → ¬ (Q X ∧ R X)) :
    Hangs (earlyAt (P, Q, R)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1: the three hypotheses reversed. -/
@[stratum L] theorem p8_hcba (P : famSpace.Exec () → ℕ → Prop) (Q R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_c : P X (ToyExec.write X) → ¬ (Q X ∧ R X))
    (_b : P X (ToyExec.write X) → Q X ∧ R X) (_a : P X (ToyExec.write X)) :
    Hangs (earlyAt (P, Q, R)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1's shape with `S` a local predicate `S X`, no structure. -/
@[stratum L] theorem p8_local (P : famSpace.Exec () → ℕ → Prop) (S : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, P X n ∧ (P X n → S X) ∧ (P X n → ¬ S X)) :
    Hangs (earlyAt (P, S)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1's shape with `S` an `Iff`. -/
@[stratum L] theorem p8_iff (P : famSpace.Exec () → ℕ → Prop) (Q R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, P X n ∧ (P X n → (Q X ↔ R X)) ∧ (P X n → ¬ (Q X ↔ R X))) :
    Hangs (earlyAt (P, Q, R)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1's shape with `S` the three-field structure `ThreeJ Q R T X`. -/
@[stratum L] theorem p8_three (P : famSpace.Exec () → ℕ → Prop) (Q R T : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, P X n ∧ (P X n → ThreeJ Q R T X) ∧ (P X n → ¬ ThreeJ Q R T X)) :
    Hangs (earlyAt (P, Q, R, T)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1's shape with `S` an `Or`, a choice. -/
@[stratum L] theorem p8_or (P : famSpace.Exec () → ℕ → Prop) (Q R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, P X n ∧ (P X n → Q X ∨ R X) ∧ (P X n → ¬ (Q X ∨ R X))) :
    Hangs (earlyAt (P, Q, R)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1's shape with `S` the indexed family `TwoJ 0 1 X`. -/
@[stratum L] theorem p8_two (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, P X n ∧ (P X n → TwoJ 0 1 X) ∧ (P X n → ¬ TwoJ 0 1 X)) :
    Hangs (earlyAt P) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1's shape with `S := Q ∧ R`, two propositions that mention no witness. -/
@[stratum L] theorem p8_prop (P : famSpace.Exec () → ℕ → Prop) (Q R : Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, P X n ∧ (P X n → Q ∧ R) ∧ (P X n → ¬ (Q ∧ R))) :
    Hangs (earlyAt (P, Q, R)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1: the plain pair `S ∧ ¬ S`. -/
@[stratum L] theorem p8_ab (Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_h : (Q X ∧ R X) ∧ ¬ (Q X ∧ R X)) : Hangs (earlyAt (Q, R)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1: the plain pair, swapped. -/
@[stratum L] theorem p8_ba (Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_h : ¬ (Q X ∧ R X) ∧ (Q X ∧ R X)) : Hangs (earlyAt (Q, R)) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1 control: `¬ (Q' X ∧ R' X)`, a different structure, for `¬ S`. -/
@[stratum L] theorem q8_abc (P : famSpace.Exec () → ℕ → Prop) (Q R Q' R' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, P X n ∧ (P X n → Q X ∧ R X) ∧ (P X n → ¬ (Q' X ∧ R' X))) :
    Hangs (earlyAt (P, Q, R, Q', R')) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1 control: the conjuncts reversed. -/
@[stratum L] theorem q8_cba (P : famSpace.Exec () → ℕ → Prop) (Q R Q' R' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, (P X n → ¬ (Q' X ∧ R' X)) ∧ (P X n → Q X ∧ R X) ∧ P X n) :
    Hangs (earlyAt (P, Q, R, Q', R')) famSpec famPM := l_hangs_early 0
/-- Audit 146 H1 control: three hypotheses. -/
@[stratum L] theorem q8_habc (P : famSpace.Exec () → ℕ → Prop) (Q R Q' R' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_a : P X (ToyExec.write X)) (_b : P X (ToyExec.write X) → Q X ∧ R X)
    (_c : P X (ToyExec.write X) → ¬ (Q' X ∧ R' X)) :
    Hangs (earlyAt (P, Q, R, Q', R')) famSpec famPM := l_hangs_early 0

/-- Each `p8_` premise is false at every choice of the predicates and `X`: apply the negation to
the fact and to the implication's value at it (`k h (f h)`), or to the pair. -/
theorem p8_refuted (P : famSpace.Exec () → ℕ → Prop) (Q R T S : famSpace.Exec () → Prop)
    (Q₀ R₀ : Prop) (X : famSpace.Exec ()) :
    ((∃ n : ℕ, P X n ∧ (P X n → Q X ∧ R X) ∧ (P X n → ¬ (Q X ∧ R X))) → False) ∧
    ((∃ n : ℕ, (P X n → ¬ (Q X ∧ R X)) ∧ (P X n → Q X ∧ R X) ∧ P X n) → False) ∧
    ((∃ n : ℕ, (P X n → Q X ∧ R X) ∧ (P X n → ¬ (Q X ∧ R X)) ∧ P X n) → False) ∧
    ((∃ n : ℕ, P X n ∧ (P X n → S X) ∧ (P X n → ¬ S X)) → False) ∧
    ((∃ n : ℕ, P X n ∧ (P X n → (Q X ↔ R X)) ∧ (P X n → ¬ (Q X ↔ R X))) → False) ∧
    ((∃ n : ℕ, P X n ∧ (P X n → ThreeJ Q R T X) ∧ (P X n → ¬ ThreeJ Q R T X)) → False) ∧
    ((∃ n : ℕ, P X n ∧ (P X n → Q X ∨ R X) ∧ (P X n → ¬ (Q X ∨ R X))) → False) ∧
    ((∃ n : ℕ, P X n ∧ (P X n → TwoJ 0 1 X) ∧ (P X n → ¬ TwoJ 0 1 X)) → False) ∧
    ((∃ n : ℕ, P X n ∧ (P X n → Q₀ ∧ R₀) ∧ (P X n → ¬ (Q₀ ∧ R₀))) → False) ∧
    (((Q X ∧ R X) ∧ ¬ (Q X ∧ R X)) → False) ∧ ((¬ (Q X ∧ R X) ∧ (Q X ∧ R X)) → False) :=
  ⟨fun ⟨_, h, f, k⟩ => k h (f h), fun ⟨_, k, f, h⟩ => k h (f h), fun ⟨_, f, k, h⟩ => k h (f h),
    fun ⟨_, h, f, k⟩ => k h (f h), fun ⟨_, h, f, k⟩ => k h (f h), fun ⟨_, h, f, k⟩ => k h (f h),
    fun ⟨_, h, f, k⟩ => k h (f h), fun ⟨_, h, f, k⟩ => k h (f h), fun ⟨_, h, f, k⟩ => k h (f h),
    fun ⟨s, k⟩ => k s, fun ⟨k, s⟩ => k s⟩

/-- `p8_habc`'s and `p8_hcba`'s premises, each in its order, do not hold together at any choice
of the predicates and `X`. -/
theorem p8_refuted_hyp (P : famSpace.Exec () → ℕ → Prop) (Q R : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) :
    (P X (ToyExec.write X) → (P X (ToyExec.write X) → Q X ∧ R X) →
      (P X (ToyExec.write X) → ¬ (Q X ∧ R X)) → False) ∧
    ((P X (ToyExec.write X) → ¬ (Q X ∧ R X)) → (P X (ToyExec.write X) → Q X ∧ R X) →
      P X (ToyExec.write X) → False) :=
  ⟨fun h f k => k h (f h), fun k f h => k h (f h)⟩

/-- Each conjunct (each hypothesis) of `p8_abc`'s premise holds alone, at predicates of its own:
`P X n` and `P X n → Q X ∧ R X` at `P Q R := True`, `P X n → ¬ (Q X ∧ R X)` at `Q := False`
(every `X`, every `n`). -/
theorem p8_alone (X : famSpace.Exec ()) (n : ℕ) :
    (∃ P : famSpace.Exec () → ℕ → Prop, P X n) ∧
    (∃ (P : famSpace.Exec () → ℕ → Prop) (Q R : famSpace.Exec () → Prop), P X n → Q X ∧ R X) ∧
    ∃ (P : famSpace.Exec () → ℕ → Prop) (Q R : famSpace.Exec () → Prop), P X n → ¬ (Q X ∧ R X) :=
  ⟨⟨fun _ _ => True, trivial⟩, ⟨fun _ _ => True, fun _ => True, fun _ => True,
    fun _ => ⟨trivial, trivial⟩⟩, ⟨fun _ _ => True, fun _ => False, fun _ => True,
    fun _ ⟨q, _⟩ => q⟩⟩

/-- The `q8_` premises hold at `P Q R := True` and `Q' R' := False`, at every `X` (`n := 0` for
the existentials). -/
theorem q8_hold : ∃ (P : famSpace.Exec () → ℕ → Prop) (Q R Q' R' : famSpace.Exec () → Prop),
    ∀ X : famSpace.Exec (),
    (∃ n : ℕ, P X n ∧ (P X n → Q X ∧ R X) ∧ (P X n → ¬ (Q' X ∧ R' X))) ∧
    (∃ n : ℕ, (P X n → ¬ (Q' X ∧ R' X)) ∧ (P X n → Q X ∧ R X) ∧ P X n) ∧
    (P X (ToyExec.write X) ∧ (P X (ToyExec.write X) → Q X ∧ R X) ∧
      (P X (ToyExec.write X) → ¬ (Q' X ∧ R' X))) :=
  ⟨fun _ _ => True, fun _ => True, fun _ => True, fun _ => False, fun _ => False, fun _ =>
    ⟨⟨0, trivial, fun _ => ⟨trivial, trivial⟩, fun _ ⟨q, _⟩ => q⟩,
      ⟨0, fun _ ⟨q, _⟩ => q, fun _ => ⟨trivial, trivial⟩, trivial⟩,
      trivial, fun _ => ⟨trivial, trivial⟩, fun _ ⟨q, _⟩ => q⟩⟩

-- R6's verdict on each audit 146 fixture (each error cut before the premise's text)
/--
info: R6: GPUCore.Tests.LintJoint.p8_abc is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p8_cba is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p8_bca is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p8_habc is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p8_hcba is @[stratum L], concludes with a hang and takes the hypotheses _c
---
info: R6: GPUCore.Tests.LintJoint.p8_local is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p8_iff is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p8_three is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p8_or is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p8_two is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p8_prop is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p8_ab is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p8_ba is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.q8_abc: no violation
---
info: GPUCore.Tests.LintJoint.q8_cba: no violation
---
info: GPUCore.Tests.LintJoint.q8_habc: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p8_abc, ``p8_cba, ``p8_bca, ``p8_habc, ``p8_hcba, ``p8_local, ``p8_iff, ``p8_three,
      ``p8_or, ``p8_two, ``p8_prop, ``p8_ab, ``p8_ba, ``q8_abc, ``q8_cba, ``q8_habc] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"


/-- Audit 147 H1: `a : A`, `b : A → S`, `c : A → ¬ S` with `A := P X` and `S := True → Q X`, in
the order of the review. -/
@[stratum L] theorem p9_abc (P Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : P X → True → Q X) (_c : P X → ¬ (True → Q X)) :
    Hangs (earlyAt (P, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 147 H1: the three hypotheses reversed. -/
@[stratum L] theorem p9_cba (P Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_c : P X → ¬ (True → Q X)) (_b : P X → True → Q X) (_a : P X) :
    Hangs (earlyAt (P, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 147 H1 under an existential, `A := P X n`. -/
@[stratum L] theorem p9_ex (P : famSpace.Exec () → ℕ → Prop) (Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, P X n ∧ (P X n → True → Q X) ∧ (P X n → ¬ (True → Q X))) :
    Hangs (earlyAt (P, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 147 H1 under an existential, the conjuncts reversed. -/
@[stratum L] theorem p9_exr (P : famSpace.Exec () → ℕ → Prop) (Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, (P X n → ¬ (True → Q X)) ∧ (P X n → True → Q X) ∧ P X n) :
    Hangs (earlyAt (P, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 147 H1 with `S := B X → Q X`, `B X` another hypothesis. -/
@[stratum L] theorem p9_held (P B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_d : B X) (_b : P X → B X → Q X) (_c : P X → ¬ (B X → Q X)) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 147 H1 as a two-step chain `A → S₁`, `S₁ → S`, `A → ¬ S`, `S₁ := True → R X`. -/
@[stratum L] theorem p9_chain (P Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : P X → True → R X) (_e : (True → R X) → True → Q X) (_c : P X → ¬ (True → Q X)) :
    Hangs (earlyAt (P, Q, R)) famSpec famPM := l_hangs_early 0
/-- Audit 147 H1 with `S := Unit → Q X`. -/
@[stratum L] theorem p9_unit (P Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : P X → Unit → Q X) (_c : P X → ¬ (Unit → Q X)) :
    Hangs (earlyAt (P, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 147 H1 control: `¬ (True → Q' X)` for `¬ S`. -/
@[stratum L] theorem q9_abc (P Q Q' : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : P X → True → Q X) (_c : P X → ¬ (True → Q' X)) :
    Hangs (earlyAt (P, Q, Q')) famSpec famPM := l_hangs_early 0
/-- Audit 147 H1 control: the existential form with `¬ (True → Q' X)`. -/
@[stratum L] theorem q9_ex (P : famSpace.Exec () → ℕ → Prop) (Q Q' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, P X n ∧ (P X n → True → Q X) ∧ (P X n → ¬ (True → Q' X))) :
    Hangs (earlyAt (P, Q, Q')) famSpec famPM := l_hangs_early 0
/-- Audit 147 H1 control: the chain with `¬ (True → Q' X)`. -/
@[stratum L] theorem q9_chain (P Q Q' R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : P X → True → R X) (_e : (True → R X) → True → Q X) (_c : P X → ¬ (True → Q' X)) :
    Hangs (earlyAt (P, Q, Q', R)) famSpec famPM := l_hangs_early 0

/-- Each `p9_` premise list is false at every choice of the predicates and `X`: apply the
negation to the fact and to the implication's value at it (`c a (b a)`, through the chain
`c a (e (b a))`). -/
theorem p9_refuted (P B Q R : famSpace.Exec () → Prop) (P' : famSpace.Exec () → ℕ → Prop)
    (X : famSpace.Exec ()) :
    (P X → (P X → True → Q X) → (P X → ¬ (True → Q X)) → False) ∧
    ((P X → ¬ (True → Q X)) → (P X → True → Q X) → P X → False) ∧
    ((∃ n : ℕ, P' X n ∧ (P' X n → True → Q X) ∧ (P' X n → ¬ (True → Q X))) → False) ∧
    ((∃ n : ℕ, (P' X n → ¬ (True → Q X)) ∧ (P' X n → True → Q X) ∧ P' X n) → False) ∧
    (P X → B X → (P X → B X → Q X) → (P X → ¬ (B X → Q X)) → False) ∧
    (P X → (P X → True → R X) → ((True → R X) → True → Q X) → (P X → ¬ (True → Q X)) → False) ∧
    (P X → (P X → Unit → Q X) → (P X → ¬ (Unit → Q X)) → False) :=
  ⟨fun a b c => c a (b a), fun c b a => c a (b a), fun ⟨_, a, b, c⟩ => c a (b a),
    fun ⟨_, c, b, a⟩ => c a (b a), fun a _ b c => c a (b a), fun a b e c => c a (e (b a)),
    fun a b c => c a (b a)⟩

/-- The `q9_` premises hold at `P Q R := True` and `Q' := False`, at every `X` (`n := 0` for the
existential). -/
theorem q9_hold : ∃ (P Q Q' R : famSpace.Exec () → Prop) (P' : famSpace.Exec () → ℕ → Prop),
    ∀ X : famSpace.Exec (),
    (P X ∧ (P X → True → Q X) ∧ (P X → ¬ (True → Q' X))) ∧
    (∃ n : ℕ, P' X n ∧ (P' X n → True → Q X) ∧ (P' X n → ¬ (True → Q' X))) ∧
    (P X ∧ (P X → True → R X) ∧ ((True → R X) → True → Q X) ∧ (P X → ¬ (True → Q' X))) :=
  ⟨fun _ => True, fun _ => True, fun _ => False, fun _ => True, fun _ _ => True, fun _ =>
    ⟨⟨trivial, fun _ _ => trivial, fun _ k => k trivial⟩,
      ⟨0, trivial, fun _ _ => trivial, fun _ k => k trivial⟩,
      ⟨trivial, fun _ _ => trivial, fun _ _ => trivial, fun _ k => k trivial⟩⟩⟩

-- R6's verdict on each audit 147 fixture (each error cut before the premise's text)
/--
info: R6: GPUCore.Tests.LintJoint.p9_abc is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p9_cba is @[stratum L], concludes with a hang and takes the hypotheses _c
---
info: R6: GPUCore.Tests.LintJoint.p9_ex is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p9_exr is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p9_held is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p9_chain is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p9_unit is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: GPUCore.Tests.LintJoint.q9_abc: no violation
---
info: GPUCore.Tests.LintJoint.q9_ex: no violation
---
info: GPUCore.Tests.LintJoint.q9_chain: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p9_abc, ``p9_cba, ``p9_ex, ``p9_exr, ``p9_held, ``p9_chain, ``p9_unit, ``q9_abc,
      ``q9_ex, ``q9_chain] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"


/-- The review's premise: `p9_held` without `_d : B X`. -/
@[stratum L] theorem p10_held (P B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : P X → B X → Q X) (_c : P X → ¬ (B X → Q X)) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0
/-- The review's premise, the hypotheses reversed. -/
@[stratum L] theorem p10_heldr (P B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_c : P X → ¬ (B X → Q X)) (_b : P X → B X → Q X) (_a : P X) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0
/-- The review's premise under an existential (`p9_ex` with `B X` for `True`). -/
@[stratum L] theorem p10_ex (P : famSpace.Exec () → ℕ → Prop) (B Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, P X n ∧ (P X n → B X → Q X) ∧ (P X n → ¬ (B X → Q X))) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0
/-- The review's premise under an existential, the conjuncts reversed (`p9_exr`). -/
@[stratum L] theorem p10_exr (P : famSpace.Exec () → ℕ → Prop) (B Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, (P X n → ¬ (B X → Q X)) ∧ (P X n → B X → Q X) ∧ P X n) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0
/-- `p9_chain` with the held `True` of `S := True → Q X` replaced by `B X`. -/
@[stratum L] theorem p10_chain (P B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : P X → True → R X) (_e : (True → R X) → B X → Q X) (_c : P X → ¬ (B X → Q X)) :
    Hangs (earlyAt (P, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- `p9_chain` with the held `True` of `S₁ := True → R X` replaced by `B X`. -/
@[stratum L] theorem p10_chain1 (P B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : P X → B X → R X) (_e : (B X → R X) → True → Q X) (_c : P X → ¬ (True → Q X)) :
    Hangs (earlyAt (P, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- `p9_unit` with the held `Unit` replaced by `B X` read as a type: `S := PLift (B X) → Q X`. -/
@[stratum L] theorem p10_unit (P B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : P X → PLift (B X) → Q X) (_c : P X → ¬ (PLift (B X) → Q X)) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0
/-- A codomain deferred twice: `S := B X → C X → Q X`. -/
@[stratum L] theorem p10_twice (P B C Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : P X → B X → C X → Q X) (_c : P X → ¬ (B X → C X → Q X)) :
    Hangs (earlyAt (P, B, C, Q)) famSpec famPM := l_hangs_early 0
/-- The negation reached through a chain: `e : P X → R X`, `c : R X → ¬ S`. -/
@[stratum L] theorem p10_negchain (P B Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : P X) (_b : P X → B X → Q X) (_e : P X → R X) (_c : R X → ¬ (B X → Q X)) :
    Hangs (earlyAt (P, B, Q, R)) famSpec famPM := l_hangs_early 0
/-- A deferred fact read through by a later implication: `e : (B X → Q X) → C X → R X` and
`c : P X → ¬ (C X → R X)`. -/
@[stratum L] theorem p10_onward (P B C Q R : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : P X) (_b : P X → B X → Q X) (_e : (B X → Q X) → C X → R X)
    (_c : P X → ¬ (C X → R X)) :
    Hangs (earlyAt (P, B, C, Q, R)) famSpec famPM := l_hangs_early 0
/-- The deferred fact as a hypothesis: `b : B X → Q X`, `c : ¬ (B X → Q X)`. -/
@[stratum L] theorem p10_direct (B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_b : B X → Q X) (_c : ¬ (B X → Q X)) :
    Hangs (earlyAt (B, Q)) famSpec famPM := l_hangs_early 0
/-- The deferred fact as a hypothesis, reversed. -/
@[stratum L] theorem p10_directr (B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_c : ¬ (B X → Q X)) (_b : B X → Q X) :
    Hangs (earlyAt (B, Q)) famSpec famPM := l_hangs_early 0
/-- The deferred fact as a hypothesis, the negation guarded by the fact `a : P X`:
`b : B X → Q X`, `c : P X → ¬ (B X → Q X)`. -/
@[stratum L] theorem p10_direct2 (P B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : B X → Q X) (_c : P X → ¬ (B X → Q X)) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0
/-- The guarded direct form, reversed. -/
@[stratum L] theorem p10_direct2r (P B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_c : P X → ¬ (B X → Q X)) (_b : B X → Q X) (_a : P X) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0
/-- The guarded direct form under an existential: `∃ n, P X n ∧ (B X → Q X) ∧ (P X n → ¬ (B X → Q X))`. -/
@[stratum L] theorem p10_exfact (P : famSpace.Exec () → ℕ → Prop) (B Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, P X n ∧ (B X → Q X) ∧ (P X n → ¬ (B X → Q X))) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0
/-- The deferred fact under an existential, one metavariable in both: `(B X → Q X n) ∧ ¬ (B X → Q X n)`. -/
@[stratum L] theorem p10_exdirect (B : famSpace.Exec () → Prop) (Q : famSpace.Exec () → ℕ → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, (B X → Q X n) ∧ ¬ (B X → Q X n)) :
    Hangs (earlyAt (B, Q)) famSpec famPM := l_hangs_early 0
/-- Control: `p9_held` without `_d` and with `¬ (B X → Q' X)` for `¬ S`. -/
@[stratum L] theorem q10_held (P B Q Q' : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : P X → B X → Q X) (_c : P X → ¬ (B X → Q' X)) :
    Hangs (earlyAt (P, B, Q, Q')) famSpec famPM := l_hangs_early 0
/-- Control: the review's premise without the fact `a : P X` (satisfiable at `P := False`). -/
@[stratum L] theorem q10_noa (P B Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_b : P X → B X → Q X) (_c : P X → ¬ (B X → Q X)) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0
/-- Control: `p9_abc` without the fact `a : P X`. -/
@[stratum L] theorem q10_noa9 (P Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_b : P X → True → Q X) (_c : P X → ¬ (True → Q X)) :
    Hangs (earlyAt (P, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the existential form without the fact `P X n` (true at `P := False`, `q10_hold`),
rejected (fail closed): its two foralls, deferred, share `?n`, so their verdicts depend on the
assignment. -/
@[stratum L] theorem q10_exnoa (P : famSpace.Exec () → ℕ → Prop) (B Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, (P X n → B X → Q X) ∧ (P X n → ¬ (B X → Q X))) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the existential form with `¬ (B X → Q' X)`. -/
@[stratum L] theorem q10_ex (P : famSpace.Exec () → ℕ → Prop) (B Q Q' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, P X n ∧ (P X n → B X → Q X) ∧ (P X n → ¬ (B X → Q' X))) :
    Hangs (earlyAt (P, B, Q, Q')) famSpec famPM := l_hangs_early 0
/-- Control: the codomain deferred twice with `¬ (B X → C X → Q' X)`. -/
@[stratum L] theorem q10_twice (P B C Q Q' : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : P X) (_b : P X → B X → C X → Q X) (_c : P X → ¬ (B X → C X → Q' X)) :
    Hangs (earlyAt (P, B, C, Q, Q')) famSpec famPM := l_hangs_early 0
/-- Control: the deferred fact as a hypothesis, with `P X → ¬ (C X → Q X)`. -/
@[stratum L] theorem q10_direct (P B C Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) (_a : P X)
    (_b : B X → Q X) (_c : P X → ¬ (C X → Q X)) :
    Hangs (earlyAt (P, B, C, Q)) famSpec famPM := l_hangs_early 0
/-- Control: a later implication from the deferred fact, with `¬ (C X → R' X)`. -/
@[stratum L] theorem q10_onward (P B C Q R R' : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_a : P X) (_b : P X → B X → Q X) (_e : (B X → Q X) → C X → R X)
    (_c : P X → ¬ (C X → R' X)) :
    Hangs (earlyAt (P, B, C, Q, R, R')) famSpec famPM := l_hangs_early 0
/-- Control: a deferred fact at a metavariable and a negation at another value,
`∃ n, P X ∧ (B X → Q X n) ∧ (P X → ¬ (B X → Q X 0))` (true at `n := 1`, `Q X m := m = 1`,
`P X, B X := True`): the fact is matched without assigning `?n`. -/
@[stratum L] theorem q10_exdirect (P B : famSpace.Exec () → Prop) (Q : famSpace.Exec () → ℕ → Prop)
    (X : famSpace.Exec ()) (_h : ∃ n : ℕ, P X ∧ (B X → Q X n) ∧ (P X → ¬ (B X → Q X 0))) :
    Hangs (earlyAt (P, B, Q)) famSpec famPM := l_hangs_early 0

/-- Each `p10_` premise list is false at every choice of the predicates and `X`: apply the
negation to the fact and to the implication's value at it (`c a (b a)`, through a chain
`c a (e (b a))` or `c (e a) (b a)`), or to the hypothesis itself (`c b`, `c a b`). -/
theorem p10_refuted (P B C Q R : famSpace.Exec () → Prop) (P' Q' : famSpace.Exec () → ℕ → Prop)
    (X : famSpace.Exec ()) :
    (P X → (P X → B X → Q X) → (P X → ¬ (B X → Q X)) → False) ∧
    ((P X → ¬ (B X → Q X)) → (P X → B X → Q X) → P X → False) ∧
    ((∃ n : ℕ, P' X n ∧ (P' X n → B X → Q X) ∧ (P' X n → ¬ (B X → Q X))) → False) ∧
    ((∃ n : ℕ, (P' X n → ¬ (B X → Q X)) ∧ (P' X n → B X → Q X) ∧ P' X n) → False) ∧
    (P X → (P X → True → R X) → ((True → R X) → B X → Q X) → (P X → ¬ (B X → Q X)) → False) ∧
    (P X → (P X → B X → R X) → ((B X → R X) → True → Q X) → (P X → ¬ (True → Q X)) → False) ∧
    (P X → (P X → PLift (B X) → Q X) → (P X → ¬ (PLift (B X) → Q X)) → False) ∧
    (P X → (P X → B X → C X → Q X) → (P X → ¬ (B X → C X → Q X)) → False) ∧
    (P X → (P X → B X → Q X) → (P X → R X) → (R X → ¬ (B X → Q X)) → False) ∧
    (P X → (P X → B X → Q X) → ((B X → Q X) → C X → R X) → (P X → ¬ (C X → R X)) → False) ∧
    ((B X → Q X) → ¬ (B X → Q X) → False) ∧
    (¬ (B X → Q X) → (B X → Q X) → False) ∧
    (P X → (B X → Q X) → (P X → ¬ (B X → Q X)) → False) ∧
    ((P X → ¬ (B X → Q X)) → (B X → Q X) → P X → False) ∧
    ((∃ n : ℕ, P' X n ∧ (B X → Q X) ∧ (P' X n → ¬ (B X → Q X))) → False) ∧
    ((∃ n : ℕ, (B X → Q' X n) ∧ ¬ (B X → Q' X n)) → False) :=
  ⟨fun a b c => c a (b a), fun c b a => c a (b a), fun ⟨_, a, b, c⟩ => c a (b a),
    fun ⟨_, c, b, a⟩ => c a (b a), fun a b e c => c a (e (b a)), fun a b e c => c a (e (b a)),
    fun a b c => c a (b a), fun a b c => c a (b a), fun a b e c => c (e a) (b a),
    fun a b e c => c a (e (b a)), fun b c => c b, fun c b => c b, fun a b c => c a b,
    fun c b a => c a b, fun ⟨_, a, b, c⟩ => c a b, fun ⟨_, b, c⟩ => c b⟩

/-- The `q10_` premises hold at `P := True` for those with the fact `P X` (else `P := False`),
`B C Q R := True`, `Q' R' := False` (`B X := False`, `C X := True` and `Q X := False` for
`q10_direct`; `Q X m := m = 1` and `n := 1` for `q10_exdirect`), at every `X`. -/
theorem q10_hold : (∃ (P B Q Q' C R R' : famSpace.Exec () → Prop) (P' : famSpace.Exec () → ℕ → Prop),
    ∀ X : famSpace.Exec (),
    (P X ∧ (P X → B X → Q X) ∧ (P X → ¬ (B X → Q' X))) ∧
    (∃ n : ℕ, P' X n ∧ (P' X n → B X → Q X) ∧ (P' X n → ¬ (B X → Q' X))) ∧
    (P X ∧ (P X → B X → C X → Q X) ∧ (P X → ¬ (B X → C X → Q' X))) ∧
    (P X ∧ (P X → B X → Q X) ∧ ((B X → Q X) → C X → R X) ∧ (P X → ¬ (C X → R' X)))) ∧
    (∃ (P B Q : famSpace.Exec () → Prop) (P' : famSpace.Exec () → ℕ → Prop),
    ∀ X : famSpace.Exec (),
    ((P X → B X → Q X) ∧ (P X → ¬ (B X → Q X))) ∧ ((P X → True → Q X) ∧ (P X → ¬ (True → Q X))) ∧
    (∃ n : ℕ, (P' X n → B X → Q X) ∧ (P' X n → ¬ (B X → Q X)))) ∧
    (∃ (P B C Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      P X ∧ (B X → Q X) ∧ (P X → ¬ (C X → Q X))) ∧
    (∃ (P B : famSpace.Exec () → Prop) (Q' : famSpace.Exec () → ℕ → Prop), ∀ X : famSpace.Exec (),
      ∃ n : ℕ, P X ∧ (B X → Q' X n) ∧ (P X → ¬ (B X → Q' X 0))) :=
  ⟨⟨fun _ => True, fun _ => True, fun _ => True, fun _ => False, fun _ => True, fun _ => True,
      fun _ => False, fun _ _ => True, fun _ =>
      ⟨⟨trivial, fun _ _ => trivial, fun _ k => k trivial⟩,
        ⟨0, trivial, fun _ _ => trivial, fun _ k => k trivial⟩,
        ⟨trivial, fun _ _ _ => trivial, fun _ k => k trivial trivial⟩,
        ⟨trivial, fun _ _ => trivial, fun _ _ => trivial, fun _ k => k trivial⟩⟩⟩,
    ⟨fun _ => False, fun _ => True, fun _ => True, fun _ _ => False, fun _ =>
      ⟨⟨fun p => p.elim, fun p => p.elim⟩, ⟨fun p => p.elim, fun p => p.elim⟩,
        ⟨0, fun p => p.elim, fun p => p.elim⟩⟩⟩,
    ⟨fun _ => True, fun _ => False, fun _ => True, fun _ => False, fun _ =>
      ⟨trivial, fun b => b.elim, fun _ k => k trivial⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ m => m = 1, fun _ =>
      ⟨1, trivial, fun _ => rfl, fun _ k => Nat.zero_ne_one (k trivial)⟩⟩⟩

-- R6's verdict on each audit 148 fixture (each error cut before the premise's text)
/--
info: R6: GPUCore.Tests.LintJoint.p10_held is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p10_heldr is @[stratum L], concludes with a hang and takes the hypotheses _c
---
info: R6: GPUCore.Tests.LintJoint.p10_ex is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p10_exr is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p10_chain is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p10_chain1 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p10_unit is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p10_twice is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p10_negchain is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p10_onward is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p10_direct is @[stratum L], concludes with a hang and takes the hypothesis _c
---
info: R6: GPUCore.Tests.LintJoint.p10_directr is @[stratum L], concludes with a hang and takes the hypothesis _c
---
info: R6: GPUCore.Tests.LintJoint.p10_direct2 is @[stratum L], concludes with a hang and takes the hypotheses _a
---
info: R6: GPUCore.Tests.LintJoint.p10_direct2r is @[stratum L], concludes with a hang and takes the hypotheses _c
---
info: R6: GPUCore.Tests.LintJoint.p10_exfact is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintJoint.p10_exdirect is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.q10_held: no violation
---
info: GPUCore.Tests.LintJoint.q10_noa: no violation
---
info: GPUCore.Tests.LintJoint.q10_noa9: no violation
---
info: R6: GPUCore.Tests.LintJoint.q10_exnoa is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: GPUCore.Tests.LintJoint.q10_ex: no violation
---
info: GPUCore.Tests.LintJoint.q10_twice: no violation
---
info: GPUCore.Tests.LintJoint.q10_direct: no violation
---
info: GPUCore.Tests.LintJoint.q10_onward: no violation
---
info: GPUCore.Tests.LintJoint.q10_exdirect: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p10_held, ``p10_heldr, ``p10_ex, ``p10_exr, ``p10_chain, ``p10_chain1, ``p10_unit,
      ``p10_twice, ``p10_negchain, ``p10_onward, ``p10_direct, ``p10_directr, ``p10_direct2,
      ``p10_direct2r, ``p10_exfact, ``p10_exdirect, ``q10_held, ``q10_noa, ``q10_noa9, ``q10_exnoa,
      ``q10_ex, ``q10_twice, ``q10_direct, ``q10_onward, ``q10_exdirect] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

end GPUCore.Tests.LintJoint

end
