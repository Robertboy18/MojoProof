module

public import GPUCoreTest.LintJoint4
import all GPUCoreTest.Lint

/-!
# A fact inside a conjunction, and a conjunction lookup at linear cost

Regressions of the shared check `jointGoals` (`jointGoalsIn`) of GPUCore/LintWalk.lean, read by
rule R6 (`aboutWitnessesIn`, `premisesJointly`), continuing GPUCoreTest/LintJoint4.lean (whose
`Tail` this module reads).

Audit 153 H4. `[f : D → R, s : S, k : ((D → R) ∧ S) → Q, nq : ¬ Q]`, which no assignment
satisfies (`nq (k ⟨f, s⟩)`, with no proof of `D`), was accepted at the base (19d234f1): `f`,
whose domain is not given, is deferred, and `jointGiven` matched each side of `k`'s conjunctive
domain against the facts of the whole domain, a conjunction and no forall, which `jointFactsOf`
does not extend with the foralls deferred; so `D → R` was no fact for its side, `k` was deferred,
and `¬ Q` had no `Q` to be read through. Its dependent spelling `f : (h : D) → Tail D R h` is
pending, a fact, and was rejected. Since round 154 each side of a conjunctive domain is matched
against the facts of its own position (`jointGivenBy` with `jointFactsOf done g b`), so a side that
is a forall and no negation is matched against the foralls deferred too: the list is built in none
of its `24` orders, at `f` and `k`'s side each non-dependent or dependent (`nn`, `dd`, `nd`,
`dn`), and so is the list with both sides deferred (`[f, f', (F ∧ F') → Q, ¬ Q]`); the
satisfiable controls (the list without `nq`, with `¬ Q'` for `¬ Q`, with `k`'s domain `F ∧ S'`,
`S'` not given) are built in every order. The base verdicts were measured with
scratch/s154/b/verify/h4.lean and h4o.lean (the campaign root's logs/s154/b/base.log and
out-base/).

At the outer lint, in the review's order (`f`, `s`, `k`, `nq`), every `p15_` fixture (the
review's list at the witness `X`, `nn`, `dd`, `nd` and `dn`), true of no `X` (`p15_refuted`), is
rejected, and every `q15_` control (`nn` and `dd`: without `_nq`, with `¬ Q' X`, with `S'`), whose
premises hold together (`q15_hold`), is accepted. The other orders are pinned at `jointGoals`
above; through the outer lint each fixture of this module costs `10` to `15` seconds, and all `96`
orders in one module ran out of the default `maxHeartbeats` at the fix (round 154's drafts), since
each lint reads the module's declarations; h4o.lean (the campaign root's scratch/s154/b/h4o/,
not committed: its census would pass the inventory's 900 seconds) runs every order.

Audit 153 M4. `jointGiven`'s conjunction lookup decided each occurrence of a side again, so
`both^k D` (`both P := P ∧ P`), with `D` the only fact, cost `2 ^ (k + 1) - 1` rounds. Since
round 154 a side decided once is read from a memo (`jointGivenIn`), and `both^k D` costs `k + 1`
rounds: `both^20 D` is given by `D` directly and through `jointGoals`, and `m4_deep20` (`_d : D X`,
`_k : both^20 (D X) → Q X`), true at every `X` (`m4_hold`), is accepted by R6.
Audit 154 H5. `[f : D → R, k : ((D → R) ∧ True) → Q, nq : ¬ Q]`, which no assignment satisfies
(`nq (k ⟨f, trivial⟩)`), was accepted at the base (54dbfc4a) in each of its `6` orders: a side of
a conjunctive domain was given by a fact only, so `True`, shown to hold (`heldDomain`) but no
fact, left `k` deferred, and `¬ Q` had no `Q` to be read through. Since round 155 a side that no
fact matches is given when it is shown to hold, as a whole domain is (`jointGivenBy`): the list is
built in none of its orders, at `f` and `k`'s side each non-dependent or dependent (`nn`, `dd`,
`nd`, `dn`), with `True`, `0 = 0` and `Nonempty ℕ` in `True`'s place and the sides in either
order, and so is the nest `((F ∧ True) ∧ True) → Q`; the satisfiable controls (each list without
`nq`; `True` replaced by an `S` not given) are built in every order. Until round 156 `heldDomain`
did not show `¬ False`, as a side or as a whole domain, so with `¬ False` in `True`'s place the list
was still built (B236's residual); since round 156 a proposition whose `whnf` at `.all` is a
function from a type with no constructor holds (`heldDomain`), and that list is built in none of
its orders (pinned below, and `[¬ False → Q, ¬ Q]` with the H6 lists). At the outer lint every
`p16_` fixture (the review's list at the witness `X`), true of no `X` (`p16_refuted`), is
rejected, in each of the `6` orders at `nn` and at `dd`, and every `q16_` control, whose premises
hold together (`q16_hold`), is accepted. The base verdicts were measured with
scratch/s155/b/verify/h5.lean (the campaign root's logs/s155/b/base.log).

Audit 154 M6. A conjunction goal that mentions no variable was first tested whole by the
constructor search at `16` levels, which is `unknown` past `16` nested conjunctions, so
`[both^17 D]` was rejected (fail closed), and which reads each occurrence of a side again
(`[both^15 D]` took about 95 s at the base and `[both^16 D]` did not finish in 600 s;
scratch/s155/b/verify/m6/). Since round 155 it is read through its distinct sides (`jointSides`),
with no fuel: `[both^k D]`, `[D, both^k D]` and, at a codomain, `[D, D → both^k R]` are built,
and `[both^k D, ¬ D]` and `[D, D → both^k R, ¬ R]` are not, at k = 17 and 20 (at a domain,
`[D, both^20 D → Q]` is pinned above, since round 154). These verdicts are `jointGoals`'s, measured
through `jointGoals` (pinned below), not the outer lint's: `#lint_strata` on a
fixture with a premise `both^20 (D X)` exceeds the heartbeat limit (`maxHeartbeats` `200000`, in
simp and `isDefEq`), and with such fixtures in this module the fixtures linted after them exceeded
it too (round 155),
so no committed module has such a fixture, and this module claims no verdict of `#lint_strata` at
that depth (`m4_deep20` above has `both^20 (D X)` only as a domain, behind `_d : D X`).

Audit 154 L1. `jointGivenBy` with a `facts` callback that throws, at the whole domain or at a
side of it, returns `false` (until round 155 the exception reached the caller).

Audit 155 H6. `[f : D → R, s : S, k : ((D → R) ∧ (S ∨ T)) → Q, nq : ¬ Q]`, which no assignment
satisfies (`nq (k ⟨f, Or.inl s⟩)`), was built at the base (78ae676d) in each of its `24` orders:
a side was given by a fact that matches it or when shown to hold, and no fact is `S ∨ T`, so `k`
was deferred and `¬ Q` had no `Q` to be read through. Since round 156 a side, or a whole domain,
that no fact matches and `heldDomain` does not show is given when one constructor of its inductive
type (in `whnf` at `.all`; a proposition with no index and no recursive constructor) has each field
given by the same lookup, a data field by a fact that fixes it (`jointGivenBy`): the list is built
in none of its orders, at `nn`, `dd`, `nd` and `dn`, with `t : T` for `s` (`Or.inr`) and with the
conjunction's sides swapped; and none of the orders of the whole domain `S ∨ T` (with `s` or `t`),
the nest `((F ∧ S) ∨ T) → Q`, an `∃` side from `p : P 0` (as a side and as the whole domain), an
`Iff` side from `a : S → T` and `b : T → S` is built (each was built in every order at the base),
nor of an `And` side from `s` and `t` (built in none at the base too: a conjunction is read through
its sides since round 153). The satisfiable controls (each list without `nq`; without `s`; the `∃`
list without `p` or with `p' : P' 0`; the `Iff` list with `a` only; the `And` list with `s` only)
are built in every order. The base verdicts were measured with scratch/s156/b/verify/h6.lean (the
campaign root's logs/s156/b/base.log). At the outer lint every `p17_` fixture (the review's list at `nn`,
`dd`, `nd` and `dn`, `Or.inr`, the sides swapped, the whole disjunction, the `∃`, `Iff` and `And`
sides, and B236's `¬ False` side), true of no `X` (`p17_refuted`), is rejected, and every `q17_`
control, whose premises hold together (`q17_hold`), is accepted; each in one order, since through
the outer lint each fixture costs seconds and reads the module's declarations (audit 153 H4
above), and the other orders are pinned at `jointGoals`.

Audit 155 M3. A `facts` callback of `jointGivenBy` ran outside `withoutModifyingState` at the base
(78ae676d), so a callback that assigns a metavariable it captured and returns `#[]` left the
assignment after the call (the coordinator's check, the campaign root's logs/s156/m/m3-check.log,
and scratch/s156/b/verify/m3.lean). Since round 156 every call of `facts` runs inside
`withoutModifyingState`, so nothing a callback assigns survives (pinned below, by `MVarId.assign`
and by `isDefEq`). The memo makes a callback's first answer for a side final: a state-dependent
callback is read once per distinct side (pinned below at `both^2 D`: three calls, at
`both (both D)`, `both D` and `D`, whose answers decide the verdict).

Audit 156 M2, M3 and M4 (the base 4bbf95d5 measured with scratch/s157/b/verify/base.lean, the
campaign root's logs/s157/b/base2.log). M2: a callback's facts were read after its state was undone,
so a callback that assigns a metavariable it captured (`?p := D`, by `MVarId.assign` or `isDefEq`)
and returns `#[?p]` gave `false` at `D`, and so did one that makes `?q := D` and returns it, and the
open field of `∃ x, P x` with `?p := P 0`; since round 157 the facts are instantiated in the
callback's own state, so each is `true`, and `?p` is unassigned after the call. M3: an open field's
facts were read once per attempt of the fields before it: at `PQ P Q` (`PQ.intro (n : ℕ) (p : P n)
(m : ℕ) (q : Q m)`, the facts `P 0` and `P 1` for a side `P _`), a callback that gives no fact for
`Q _` at its first read and `Q 0` at its second was read twice (`true`); since round 157 each
distinct open side is read once per call (`false`, one read; the other order `true`, one read, as at
the base). M4: `[s : S, k : (∃ _ : Unit, S) → Q, nq : ¬ Q]`, refuted by `nq (k ⟨(), s⟩)`, was built
in all 6 orders, and so at the witness types `Bool`, `ℕ`, `Fin 1` and `PUnit`: the witness, which no
other field mentions, had to be assigned. Since round 157 such a data field is given when its type is
shown inhabited (`domainShownInhabited`), so these lists are built in no order, and the lists at
`Empty`, `[k : (∃ _ : Empty, S) → Q, s : S]` and `[k : (∃ x : Unit, P' x) → Q, nq : ¬ Q]` (no fact
for the field that mentions the witness) in every order. The outer lints of these lists (every
`p18_` fixture rejected, every `q18_` control accepted) are GPUCoreTest/LintJoint7.lean's since
round 167, a module of their own: here each of them used over 99% of the default heartbeat limit.
A residual: a data field that another data field's type mentions stays open, so `[s : S, k : Sig S
→ Q, nq : ¬ Q]` (`Sig.intro (n : ℕ) (v : Fin n) (s : S)`) is built.
-/

public section

namespace GPUCore.Tests.LintJoint5

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint GPUCore.Tests.LintJoint4

/-- A companion of rule R3 in this module: a hang with no premise. -/
@[stratum L]
theorem l_comp : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Every `p15_` list is **true of no `X`**: at every `A`, `R`, `S`, `Q` and `X`, each spelling of
`[F, S X, G ∧ S X → Q X, ¬ Q X]` (`F` and `G` each `A X → R X` or `(h : A X) → Tail (A X) (R X) h`)
implies `False`, by `nq (k ⟨f, s⟩)`. -/
theorem p15_refuted (A R S Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) :
    ((A X → R X) → S X → ((A X → R X) ∧ S X → Q X) → ¬ Q X → False) ∧
    (((h : A X) → Tail (A X) (R X) h) → S X →
      (((h : A X) → Tail (A X) (R X) h) ∧ S X → Q X) → ¬ Q X → False) ∧
    ((A X → R X) → S X → (((h : A X) → Tail (A X) (R X) h) ∧ S X → Q X) → ¬ Q X → False) ∧
    (((h : A X) → Tail (A X) (R X) h) → S X → ((A X → R X) ∧ S X → Q X) → ¬ Q X → False) :=
  ⟨fun f s k nq => nq (k ⟨f, s⟩), fun f s k nq => nq (k ⟨f, s⟩),
    fun f s k nq => nq (k ⟨f, s⟩), fun f s k nq => nq (k ⟨f, s⟩)⟩

/-- Every `q15_` control's premises **hold together**: some predicates make them true at every `X`
(each list without `_nq`, with `¬ Q' X` for it, and with `k`'s domain `F ∧ S' X`, at `F` and
`G` both non-dependent and both dependent). -/
theorem q15_hold :
    (∃ (A R S Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → R X) ∧ S X ∧ ((A X → R X) ∧ S X → Q X)) ∧
    (∃ (A R S Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X) → Tail (A X) (R X) h) ∧ S X ∧
        (((h : A X) → Tail (A X) (R X) h) ∧ S X → Q X)) ∧
    (∃ (A R S Q Q' : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → R X) ∧ S X ∧ ((A X → R X) ∧ S X → Q X) ∧ ¬ Q' X) ∧
    (∃ (A R S Q Q' : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X) → Tail (A X) (R X) h) ∧ S X ∧
        (((h : A X) → Tail (A X) (R X) h) ∧ S X → Q X) ∧ ¬ Q' X) ∧
    (∃ (A R S S' Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → R X) ∧ S X ∧ ((A X → R X) ∧ S' X → Q X) ∧ ¬ Q X) ∧
    (∃ (A R S S' Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X) → Tail (A X) (R X) h) ∧ S X ∧
        (((h : A X) → Tail (A X) (R X) h) ∧ S' X → Q X) ∧ ¬ Q X) :=
  ⟨⟨fun _ => True, fun _ => True, fun _ => True, fun _ => True, fun _ =>
      ⟨fun _ => trivial, trivial, fun _ => trivial⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ => True, fun _ =>
      ⟨fun _ => trivial, trivial, fun _ => trivial⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ => True, fun _ => False, fun _ =>
      ⟨fun _ => trivial, trivial, fun _ => trivial, id⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ => True, fun _ => False, fun _ =>
      ⟨fun _ => trivial, trivial, fun _ => trivial, id⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ => False, fun _ => False, fun _ =>
      ⟨fun _ => trivial, trivial, fun h => h.2, id⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ => False, fun _ => False, fun _ =>
      ⟨fun _ => trivial, trivial, fun h => h.2, id⟩⟩⟩

/--
info: [f, s, (F ∧ S) → Q, ¬ Q] nn: 24 orders, 0 built
---
info: [f, f', (F ∧ F') → Q, ¬ Q] nn: 24 orders, 0 built
---
info: ctl [f, s, (F ∧ S) → Q] nn: 6 orders, 6 built
---
info: ctl [f, s, (F ∧ S) → Q, ¬ Q'] nn: 24 orders, 24 built
---
info: ctl [f, s, (F ∧ S') → Q, ¬ Q] nn: 24 orders, 24 built
---
info: [f, s, (F ∧ S) → Q, ¬ Q] dd: 24 orders, 0 built
---
info: [f, f', (F ∧ F') → Q, ¬ Q] dd: 24 orders, 0 built
---
info: ctl [f, s, (F ∧ S) → Q] dd: 6 orders, 6 built
---
info: ctl [f, s, (F ∧ S) → Q, ¬ Q'] dd: 24 orders, 24 built
---
info: ctl [f, s, (F ∧ S') → Q, ¬ Q] dd: 24 orders, 24 built
---
info: [f, s, (F ∧ S) → Q, ¬ Q] nd: 24 orders, 0 built
---
info: [f, f', (F ∧ F') → Q, ¬ Q] nd: 24 orders, 0 built
---
info: ctl [f, s, (F ∧ S) → Q] nd: 6 orders, 6 built
---
info: ctl [f, s, (F ∧ S) → Q, ¬ Q'] nd: 24 orders, 24 built
---
info: ctl [f, s, (F ∧ S') → Q, ¬ Q] nd: 24 orders, 24 built
---
info: [f, s, (F ∧ S) → Q, ¬ Q] dn: 24 orders, 0 built
---
info: [f, f', (F ∧ F') → Q, ¬ Q] dn: 24 orders, 0 built
---
info: ctl [f, s, (F ∧ S) → Q] dn: 6 orders, 6 built
---
info: ctl [f, s, (F ∧ S) → Q, ¬ Q'] dn: 24 orders, 24 built
---
info: ctl [f, s, (F ∧ S') → Q, ¬ Q] dn: 24 orders, 24 built
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `R (.sort 0) fun R =>
  withLocalDeclD `D' (.sort 0) fun D' => withLocalDeclD `R' (.sort 0) fun R' =>
  withLocalDeclD `S (.sort 0) fun S => withLocalDeclD `S' (.sort 0) fun S' =>
  withLocalDeclD `Q (.sort 0) fun Q => withLocalDeclD `Q' (.sort 0) fun Q' => do
    let fdep := Expr.forallE `h D (mkApp3 (mkConst ``Tail) D R (.bvar 0)) .default
    let fnd := Expr.forallE `h D R .default
    let fdep' := Expr.forallE `h D' (mkApp3 (mkConst ``Tail) D' R' (.bvar 0)) .default
    let fnd' := Expr.forallE `h D' R' .default
    let kk (g s : Expr) := Expr.forallE `p (mkAnd g s) Q .default
    let run (s : String) (gs : List Expr) : MetaM Unit := do
      let vs ← gs.permutations.mapM fun gs =>
        withoutModifyingState <| withNewMCtxDepth <| jointGoals (fun _ => false) 16 #[] #[] gs
      logInfo m!"{s}: {vs.length} orders, {(vs.filter id).length} built"
    for (s, f, g, f', g') in [("nn", fnd, fnd, fnd', fnd'), ("dd", fdep, fdep, fdep', fdep'),
        ("nd", fnd, fdep, fnd', fdep'), ("dn", fdep, fnd, fdep', fnd')] do
      run s!"[f, s, (F ∧ S) → Q, ¬ Q] {s}" [f, S, kk g S, mkNot Q]
      run s!"[f, f', (F ∧ F') → Q, ¬ Q] {s}" [f, f', kk g g', mkNot Q]
      run s!"ctl [f, s, (F ∧ S) → Q] {s}" [f, S, kk g S]
      run s!"ctl [f, s, (F ∧ S) → Q, ¬ Q'] {s}" [f, S, kk g S, mkNot Q']
      run s!"ctl [f, s, (F ∧ S') → Q, ¬ Q] {s}" [f, S, kk g S', mkNot Q]

/-- The review's list (f non-dependent, `k`'s side non-dependent), order fskn. -/
@[stratum L] theorem p15_nn_fskn (A R S Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_s : S X)
    (_k : (A X → R X) ∧ S X → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list (f dependent, `k`'s side dependent), order fskn. -/
@[stratum L] theorem p15_dd_fskn (A R S Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_s : S X)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ S X → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list (f non-dependent, `k`'s side dependent), order fskn. -/
@[stratum L] theorem p15_nd_fskn (A R S Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_s : S X)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ S X → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, Q)) famSpec famPM := l_hangs_early 0
/-- The review's list (f dependent, `k`'s side non-dependent), order fskn. -/
@[stratum L] theorem p15_dn_fskn (A R S Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_s : S X)
    (_k : (A X → R X) ∧ S X → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the list without `nq` (f non-dependent, `k`'s side non-dependent), order fsk. -/
@[stratum L] theorem q15_nn_fsk (A R S Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_s : S X)
    (_k : (A X → R X) ∧ S X → Q X)
    : Hangs (earlyAt (A, R, S, Q)) famSpec famPM := l_hangs_early 0
/-- Control: `¬ Q' X` for `¬ Q X` (f non-dependent, `k`'s side non-dependent), order fskn. -/
@[stratum L] theorem q15_qnn_fskn (A R S Q Q' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_s : S X)
    (_k : (A X → R X) ∧ S X → Q X)
    (_nq : ¬ Q' X)
    : Hangs (earlyAt (A, R, S, Q, Q')) famSpec famPM := l_hangs_early 0
/-- Control: `k`'s domain `F ∧ S' X`, `S'` not given (f non-dependent, `k`'s side non-dependent), order fskn. -/
@[stratum L] theorem q15_snn_fskn (A R S Q S' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_s : S X)
    (_k : (A X → R X) ∧ S' X → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, Q, S')) famSpec famPM := l_hangs_early 0
/-- Control: the list without `nq` (f dependent, `k`'s side dependent), order fsk. -/
@[stratum L] theorem q15_dd_fsk (A R S Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_s : S X)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ S X → Q X)
    : Hangs (earlyAt (A, R, S, Q)) famSpec famPM := l_hangs_early 0
/-- Control: `¬ Q' X` for `¬ Q X` (f dependent, `k`'s side dependent), order fskn. -/
@[stratum L] theorem q15_qdd_fskn (A R S Q Q' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_s : S X)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ S X → Q X)
    (_nq : ¬ Q' X)
    : Hangs (earlyAt (A, R, S, Q, Q')) famSpec famPM := l_hangs_early 0
/-- Control: `k`'s domain `F ∧ S' X`, `S'` not given (f dependent, `k`'s side dependent), order fskn. -/
@[stratum L] theorem q15_sdd_fskn (A R S Q S' : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_s : S X)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ S' X → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, Q, S')) famSpec famPM := l_hangs_early 0
/-- `both P` is `P ∧ P` (audit 153 M4's nest). -/
def both (P : Prop) : Prop := P ∧ P

/-- Audit 153 M4: `both^20 (D X)` behind `D X`, accepted (`m4_hold`). -/
@[stratum L] theorem m4_deep20 (D Q : famSpace.Exec () → Prop) (X : famSpace.Exec ())
    (_d : D X)
    (_k : both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (D X)))))))))))))))))))) → Q X) :
    Hangs (earlyAt (D, Q)) famSpec famPM := l_hangs_early 0

/-- `m4_deep20`'s premises **hold together**: at `D` and `Q` true, at every `X`. -/
theorem m4_hold : ∃ (D Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
    D X ∧ (both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (both (D X)))))))))))))))))))) → Q X) :=
  ⟨fun _ => True, fun _ => True, fun _ => ⟨trivial, fun _ => trivial⟩⟩

/--
info: jointGiven #[D] (both^20 D): true
---
info: jointGiven #[Q] (both^20 D): false
---
info: jointGoals [D, both^20 D → Q]: true
---
info: jointGoals [D, both^20 D → Q, ¬ Q]: false
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `Q (.sort 0) fun Q => do
    let mut e := D
    for _ in [0:20] do e := mkApp (mkConst ``both) e
    let run (s : String) (m : MetaM Bool) : MetaM Unit := do
      logInfo m!"{s}: {← withoutModifyingState <| withNewMCtxDepth m}"
    run "jointGiven #[D] (both^20 D)" <| jointGiven (fun _ => false) #[] #[D] e
    run "jointGiven #[Q] (both^20 D)" <| jointGiven (fun _ => false) #[] #[Q] e
    run "jointGoals [D, both^20 D → Q]" <|
      jointGoals (fun _ => false) 16 #[] #[] [D, .forallE `h e Q .default]
    run "jointGoals [D, both^20 D → Q, ¬ Q]" <|
      jointGoals (fun _ => false) 16 #[] #[] [D, .forallE `h e Q .default, mkNot Q]

/--
info: R6: GPUCore.Tests.LintJoint5.p15_nn_fskn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p15_dd_fskn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p15_nd_fskn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p15_dn_fskn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: GPUCore.Tests.LintJoint5.q15_nn_fsk: no violation
---
info: GPUCore.Tests.LintJoint5.q15_qnn_fskn: no violation
---
info: GPUCore.Tests.LintJoint5.q15_snn_fskn: no violation
---
info: GPUCore.Tests.LintJoint5.q15_dd_fsk: no violation
---
info: GPUCore.Tests.LintJoint5.q15_qdd_fskn: no violation
---
info: GPUCore.Tests.LintJoint5.q15_sdd_fskn: no violation
---
info: GPUCore.Tests.LintJoint5.m4_deep20: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p15_nn_fskn, ``p15_dd_fskn, ``p15_nd_fskn, ``p15_dn_fskn, ``q15_nn_fsk,
      ``q15_qnn_fskn, ``q15_snn_fskn, ``q15_dd_fsk, ``q15_qdd_fskn, ``q15_sdd_fskn,
      ``m4_deep20] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/-- Every `p16_` list is **true of no `X`**: at every `A`, `R`, `Q` and `X`, each spelling of
`[F, G ∧ T → Q X, ¬ Q X]` (`F` and `G` each `A X → R X` or `(h : A X) → Tail (A X) (R X) h`, `T`
one of `True`, `0 = 0` and `Nonempty ℕ`, or the sides swapped) implies `False`, by
`nq (k ⟨f, t⟩)`. -/
theorem p16_refuted (A R Q : famSpace.Exec () → Prop) (X : famSpace.Exec ()) :
    ((A X → R X) → ((A X → R X) ∧ True → Q X) → ¬ Q X → False) ∧
    (((h : A X) → Tail (A X) (R X) h) → (((h : A X) → Tail (A X) (R X) h) ∧ True → Q X) →
      ¬ Q X → False) ∧
    ((A X → R X) → (((h : A X) → Tail (A X) (R X) h) ∧ True → Q X) → ¬ Q X → False) ∧
    (((h : A X) → Tail (A X) (R X) h) → ((A X → R X) ∧ True → Q X) → ¬ Q X → False) ∧
    ((A X → R X) → (True ∧ (A X → R X) → Q X) → ¬ Q X → False) ∧
    ((A X → R X) → ((A X → R X) ∧ (0 : ℕ) = 0 → Q X) → ¬ Q X → False) ∧
    ((A X → R X) → ((A X → R X) ∧ Nonempty ℕ → Q X) → ¬ Q X → False) :=
  ⟨fun f k nq => nq (k ⟨f, trivial⟩), fun f k nq => nq (k ⟨f, trivial⟩),
    fun f k nq => nq (k ⟨f, trivial⟩), fun f k nq => nq (k ⟨f, trivial⟩),
    fun f k nq => nq (k ⟨trivial, f⟩), fun f k nq => nq (k ⟨f, rfl⟩),
    fun f k nq => nq (k ⟨f, ⟨0⟩⟩)⟩

/-- Every `q16_` control's premises **hold together**: some predicates make them true at every `X`
(each list without `_nq`, and with `k`'s domain `F ∧ S X`, `S` not given, at `F` and `G` both
non-dependent and both dependent). -/
theorem q16_hold :
    (∃ (A R Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → R X) ∧ ((A X → R X) ∧ True → Q X)) ∧
    (∃ (A R Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X) → Tail (A X) (R X) h) ∧ (((h : A X) → Tail (A X) (R X) h) ∧ True → Q X)) ∧
    (∃ (A R S Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → R X) ∧ ((A X → R X) ∧ S X → Q X) ∧ ¬ Q X) ∧
    (∃ (A R S Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      ((h : A X) → Tail (A X) (R X) h) ∧ (((h : A X) → Tail (A X) (R X) h) ∧ S X → Q X) ∧
        ¬ Q X) :=
  ⟨⟨fun _ => True, fun _ => True, fun _ => True, fun _ => ⟨fun _ => trivial, fun _ => trivial⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => True, fun _ => ⟨fun _ => trivial, fun _ => trivial⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => False, fun _ => False, fun _ =>
      ⟨fun _ => trivial, fun h => h.2, id⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => False, fun _ => False, fun _ =>
      ⟨fun _ => trivial, fun h => h.2, id⟩⟩⟩

/--
info: [f, (F ∧ True) → Q, ¬ Q] nn: 6 orders, 0 built
---
info: [f, (True ∧ F) → Q, ¬ Q] nn: 6 orders, 0 built
---
info: [f, (F ∧ 0 = 0) → Q, ¬ Q] nn: 6 orders, 0 built
---
info: [f, (0 = 0 ∧ F) → Q, ¬ Q] nn: 6 orders, 0 built
---
info: [f, (F ∧ Nonempty ℕ) → Q, ¬ Q] nn: 6 orders, 0 built
---
info: [f, (Nonempty ℕ ∧ F) → Q, ¬ Q] nn: 6 orders, 0 built
---
info: ctl [f, (F ∧ True) → Q] nn: 2 orders, 2 built
---
info: ctl [f, (True ∧ F) → Q] nn: 2 orders, 2 built
---
info: ctl [f, (F ∧ S) → Q, ¬ Q] nn: 6 orders, 6 built
---
info: [f, (F ∧ True) → Q, ¬ Q] dd: 6 orders, 0 built
---
info: [f, (True ∧ F) → Q, ¬ Q] dd: 6 orders, 0 built
---
info: [f, (F ∧ 0 = 0) → Q, ¬ Q] dd: 6 orders, 0 built
---
info: [f, (0 = 0 ∧ F) → Q, ¬ Q] dd: 6 orders, 0 built
---
info: [f, (F ∧ Nonempty ℕ) → Q, ¬ Q] dd: 6 orders, 0 built
---
info: [f, (Nonempty ℕ ∧ F) → Q, ¬ Q] dd: 6 orders, 0 built
---
info: ctl [f, (F ∧ True) → Q] dd: 2 orders, 2 built
---
info: ctl [f, (True ∧ F) → Q] dd: 2 orders, 2 built
---
info: ctl [f, (F ∧ S) → Q, ¬ Q] dd: 6 orders, 6 built
---
info: [f, (F ∧ True) → Q, ¬ Q] nd: 6 orders, 0 built
---
info: [f, (True ∧ F) → Q, ¬ Q] nd: 6 orders, 0 built
---
info: [f, (F ∧ 0 = 0) → Q, ¬ Q] nd: 6 orders, 0 built
---
info: [f, (0 = 0 ∧ F) → Q, ¬ Q] nd: 6 orders, 0 built
---
info: [f, (F ∧ Nonempty ℕ) → Q, ¬ Q] nd: 6 orders, 0 built
---
info: [f, (Nonempty ℕ ∧ F) → Q, ¬ Q] nd: 6 orders, 0 built
---
info: ctl [f, (F ∧ True) → Q] nd: 2 orders, 2 built
---
info: ctl [f, (True ∧ F) → Q] nd: 2 orders, 2 built
---
info: ctl [f, (F ∧ S) → Q, ¬ Q] nd: 6 orders, 6 built
---
info: [f, (F ∧ True) → Q, ¬ Q] dn: 6 orders, 0 built
---
info: [f, (True ∧ F) → Q, ¬ Q] dn: 6 orders, 0 built
---
info: [f, (F ∧ 0 = 0) → Q, ¬ Q] dn: 6 orders, 0 built
---
info: [f, (0 = 0 ∧ F) → Q, ¬ Q] dn: 6 orders, 0 built
---
info: [f, (F ∧ Nonempty ℕ) → Q, ¬ Q] dn: 6 orders, 0 built
---
info: [f, (Nonempty ℕ ∧ F) → Q, ¬ Q] dn: 6 orders, 0 built
---
info: ctl [f, (F ∧ True) → Q] dn: 2 orders, 2 built
---
info: ctl [f, (True ∧ F) → Q] dn: 2 orders, 2 built
---
info: ctl [f, (F ∧ S) → Q, ¬ Q] dn: 6 orders, 6 built
---
info: [f, ((F ∧ True) ∧ True) → Q, ¬ Q] nn: 6 orders, 0 built
---
info: [f, (F ∧ ¬ False) → Q, ¬ Q] nn: 6 orders, 0 built
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `R (.sort 0) fun R =>
  withLocalDeclD `S (.sort 0) fun S => withLocalDeclD `Q (.sort 0) fun Q => do
    let fdep := Expr.forallE `h D (mkApp3 (mkConst ``Tail) D R (.bvar 0)) .default
    let fnd := Expr.forallE `h D R .default
    let kk (d : Expr) := Expr.forallE `p d Q .default
    let run (s : String) (gs : List Expr) : MetaM Unit := do
      let vs ← gs.permutations.mapM fun gs =>
        withoutModifyingState <| withNewMCtxDepth <| jointGoals (fun _ => false) 16 #[] #[] gs
      logInfo m!"{s}: {vs.length} orders, {(vs.filter id).length} built"
    let tt := mkConst ``True
    let ts : List (String × Expr) := [("True", tt),
      ("0 = 0", ← mkEq (toExpr (0 : Nat)) (toExpr (0 : Nat))),
      ("Nonempty ℕ", mkApp (mkConst ``Nonempty [1]) (mkConst ``Nat))]
    for (s, f, g) in [("nn", fnd, fnd), ("dd", fdep, fdep), ("nd", fnd, fdep), ("dn", fdep, fnd)] do
      for (tn, t) in ts do
        run s!"[f, (F ∧ {tn}) → Q, ¬ Q] {s}" [f, kk (mkAnd g t), mkNot Q]
        run s!"[f, ({tn} ∧ F) → Q, ¬ Q] {s}" [f, kk (mkAnd t g), mkNot Q]
      run s!"ctl [f, (F ∧ True) → Q] {s}" [f, kk (mkAnd g tt)]
      run s!"ctl [f, (True ∧ F) → Q] {s}" [f, kk (mkAnd tt g)]
      run s!"ctl [f, (F ∧ S) → Q, ¬ Q] {s}" [f, kk (mkAnd g S), mkNot Q]
    run "[f, ((F ∧ True) ∧ True) → Q, ¬ Q] nn" [fnd, kk (mkAnd (mkAnd fnd tt) tt), mkNot Q]
    run "[f, (F ∧ ¬ False) → Q, ¬ Q] nn"
      [fnd, kk (mkAnd fnd (mkNot (mkConst ``False))), mkNot Q]

/--
info: jointGoals [both^17 D]: true
---
info: jointGoals [D, both^17 D]: true
---
info: jointGoals [both^17 D, ¬ D]: false
---
info: jointGoals [D, D → both^17 R]: true
---
info: jointGoals [D, D → both^17 R, ¬ R]: false
---
info: jointGoals [both^20 D]: true
---
info: jointGoals [D, both^20 D]: true
---
info: jointGoals [both^20 D, ¬ D]: false
---
info: jointGoals [D, D → both^20 R]: true
---
info: jointGoals [D, D → both^20 R, ¬ R]: false
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `R (.sort 0) fun R => do
    let bothN (k : Nat) (p : Expr) : Expr := Id.run do
      let mut e := p
      for _ in [0:k] do e := mkApp (mkConst ``both) e
      return e
    let run (s : String) (gs : List Expr) : MetaM Unit := do
      logInfo m!"{s}: {← withoutModifyingState <| withNewMCtxDepth <|
        jointGoals (fun _ => false) 16 #[] #[] gs}"
    for k in [17, 20] do
      let e := bothN k D
      let c := Expr.forallE `h D (bothN k R) .default
      run s!"jointGoals [both^{k} D]" [e]
      run s!"jointGoals [D, both^{k} D]" [D, e]
      run s!"jointGoals [both^{k} D, ¬ D]" [e, mkNot D]
      run s!"jointGoals [D, D → both^{k} R]" [D, c]
      run s!"jointGoals [D, D → both^{k} R, ¬ R]" [D, c, mkNot R]

/--
info: jointGivenBy, a callback that throws, at D: false
---
info: jointGivenBy, a callback that throws at R and gives D otherwise, at D ∧ R: false
---
info: jointGivenBy, a callback that throws at R and gives D otherwise, at D ∧ True: true
---
info: jointGivenBy, control: the facts #[D], at D: true
---
info: jointGivenBy, control: the facts #[D, R], at D ∧ R: true
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `R (.sort 0) fun R => do
    let call (s : String) (facts : Expr → MetaM (Array Expr)) (d : Expr) : MetaM Unit := do
      let r ← try
          let v ← withoutModifyingState <| withNewMCtxDepth <|
            jointGivenBy (fun _ => false) #[] facts d
          pure s!"{v}"
        catch e => pure s!"threw: {← e.toMessageData.toString}"
      logInfo m!"jointGivenBy, {s}: {r}"
    call "a callback that throws, at D" (fun _ => throwError "the callback threw") D
    call "a callback that throws at R and gives D otherwise, at D ∧ R"
      (fun e => if e == R then throwError "the callback threw at R" else pure #[D]) (mkAnd D R)
    call "a callback that throws at R and gives D otherwise, at D ∧ True"
      (fun e => if e == R then throwError "the callback threw at R" else pure #[D])
      (mkAnd D (mkConst ``True))
    call "control: the facts #[D], at D" (fun _ => pure #[D]) D
    call "control: the facts #[D, R], at D ∧ R" (fun _ => pure #[D, R]) (mkAnd D R)

/-- Audit 154 H5: the review's list (`f` and `k`'s side non-dependent, `True`), order fkn. -/
@[stratum L] theorem p16_nn_fkn (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_k : (A X → R X) ∧ True → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the review's list (`f` and `k`'s side non-dependent, `True`), order fnk. -/
@[stratum L] theorem p16_nn_fnk (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_nq : ¬ Q X)
    (_k : (A X → R X) ∧ True → Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the review's list (`f` and `k`'s side non-dependent, `True`), order kfn. -/
@[stratum L] theorem p16_nn_kfn (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_k : (A X → R X) ∧ True → Q X)
    (_f : A X → R X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the review's list (`f` and `k`'s side non-dependent, `True`), order knf. -/
@[stratum L] theorem p16_nn_knf (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_k : (A X → R X) ∧ True → Q X)
    (_nq : ¬ Q X)
    (_f : A X → R X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the review's list (`f` and `k`'s side non-dependent, `True`), order nfk. -/
@[stratum L] theorem p16_nn_nfk (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_nq : ¬ Q X)
    (_f : A X → R X)
    (_k : (A X → R X) ∧ True → Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the review's list (`f` and `k`'s side non-dependent, `True`), order nkf. -/
@[stratum L] theorem p16_nn_nkf (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_nq : ¬ Q X)
    (_k : (A X → R X) ∧ True → Q X)
    (_f : A X → R X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the review's list (`f` and `k`'s side dependent, `True`), order fkn. -/
@[stratum L] theorem p16_dd_fkn (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ True → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the review's list (`f` and `k`'s side dependent, `True`), order fnk. -/
@[stratum L] theorem p16_dd_fnk (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_nq : ¬ Q X)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ True → Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the review's list (`f` and `k`'s side dependent, `True`), order kfn. -/
@[stratum L] theorem p16_dd_kfn (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ True → Q X)
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the review's list (`f` and `k`'s side dependent, `True`), order knf. -/
@[stratum L] theorem p16_dd_knf (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ True → Q X)
    (_nq : ¬ Q X)
    (_f : (h : A X) → Tail (A X) (R X) h)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the review's list (`f` and `k`'s side dependent, `True`), order nfk. -/
@[stratum L] theorem p16_dd_nfk (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_nq : ¬ Q X)
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ True → Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the review's list (`f` and `k`'s side dependent, `True`), order nkf. -/
@[stratum L] theorem p16_dd_nkf (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_nq : ¬ Q X)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ True → Q X)
    (_f : (h : A X) → Tail (A X) (R X) h)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: `f` non-dependent, `k`'s side dependent, `True`, order fkn. -/
@[stratum L] theorem p16_nd_fkn (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ True → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: `f` dependent, `k`'s side non-dependent, `True`, order fkn. -/
@[stratum L] theorem p16_dn_fkn (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_k : (A X → R X) ∧ True → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: the sides swapped (`True ∧ F`), order fkn. -/
@[stratum L] theorem p16_swap_fkn (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_k : True ∧ (A X → R X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: `0 = 0` for `True`, order fkn. -/
@[stratum L] theorem p16_eq_fkn (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_k : (A X → R X) ∧ (0 : ℕ) = 0 → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 154 H5: `Nonempty ℕ` for `True`, order fkn. -/
@[stratum L] theorem p16_ne_fkn (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_k : (A X → R X) ∧ Nonempty ℕ → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the list without `nq` (`f` and `k`'s side non-dependent), order fk. -/
@[stratum L] theorem q16_nn_fk (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_k : (A X → R X) ∧ True → Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the list without `nq` (`f` and `k`'s side dependent), order fk. -/
@[stratum L] theorem q16_dd_fk (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ True → Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Control: `S X` for `True`, `S` not given (non-dependent), order fkn. -/
@[stratum L] theorem q16_snn_fkn (A R S Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_k : (A X → R X) ∧ S X → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, Q)) famSpec famPM := l_hangs_early 0
/-- Control: `S X` for `True`, `S` not given (dependent), order fkn. -/
@[stratum L] theorem q16_sdd_fkn (A R S Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ S X → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, Q)) famSpec famPM := l_hangs_early 0
/--
info: R6: GPUCore.Tests.LintJoint5.p16_nn_fkn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p16_nn_fnk is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p16_nn_kfn is @[stratum L], concludes with a hang and takes the hypotheses _k
---
info: R6: GPUCore.Tests.LintJoint5.p16_nn_knf is @[stratum L], concludes with a hang and takes the hypotheses _k
---
info: R6: GPUCore.Tests.LintJoint5.p16_nn_nfk is @[stratum L], concludes with a hang and takes the hypotheses _nq
---
info: R6: GPUCore.Tests.LintJoint5.p16_nn_nkf is @[stratum L], concludes with a hang and takes the hypotheses _nq
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p16_nn_fkn, ``p16_nn_fnk, ``p16_nn_kfn, ``p16_nn_knf, ``p16_nn_nfk, ``p16_nn_nkf] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/--
info: R6: GPUCore.Tests.LintJoint5.p16_dd_fkn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p16_dd_fnk is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p16_dd_kfn is @[stratum L], concludes with a hang and takes the hypotheses _k
---
info: R6: GPUCore.Tests.LintJoint5.p16_dd_knf is @[stratum L], concludes with a hang and takes the hypotheses _k
---
info: R6: GPUCore.Tests.LintJoint5.p16_dd_nfk is @[stratum L], concludes with a hang and takes the hypotheses _nq
---
info: R6: GPUCore.Tests.LintJoint5.p16_dd_nkf is @[stratum L], concludes with a hang and takes the hypotheses _nq
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p16_dd_fkn, ``p16_dd_fnk, ``p16_dd_kfn, ``p16_dd_knf, ``p16_dd_nfk, ``p16_dd_nkf] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/--
info: R6: GPUCore.Tests.LintJoint5.p16_nd_fkn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p16_dn_fkn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p16_swap_fkn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p16_eq_fkn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p16_ne_fkn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: GPUCore.Tests.LintJoint5.q16_nn_fk: no violation
---
info: GPUCore.Tests.LintJoint5.q16_dd_fk: no violation
---
info: GPUCore.Tests.LintJoint5.q16_snn_fkn: no violation
---
info: GPUCore.Tests.LintJoint5.q16_sdd_fkn: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p16_nd_fkn, ``p16_dn_fkn, ``p16_swap_fkn, ``p16_eq_fkn, ``p16_ne_fkn, ``q16_nn_fk,
      ``q16_dd_fk, ``q16_snn_fkn, ``q16_sdd_fkn] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/-- Every `p17_` list is **true of no `X`**: at every `A`, `R`, `S`, `T`, `Q`, `P`
and `X`, each list implies `False`, by `nq (k c)` with `c` the domain of `k` built by its
constructors from the other premises (`⟨f, Or.inl s⟩`, `⟨f, Or.inr t⟩`, `⟨Or.inl s, f⟩`,
`Or.inl s`, `⟨f, ⟨0, p⟩⟩`, `⟨f, ⟨a, b⟩⟩`, `⟨f, ⟨s, t⟩⟩`, `⟨f, id⟩`). -/
theorem p17_refuted (A R S T Q : famSpace.Exec () → Prop) (P : famSpace.Exec () → ℕ → Prop)
    (X : famSpace.Exec ()) :
    ((A X → R X) → S X → ((A X → R X) ∧ (S X ∨ T X) → Q X) → ¬ Q X → False) ∧
    (((h : A X) → Tail (A X) (R X) h) → S X →
      (((h : A X) → Tail (A X) (R X) h) ∧ (S X ∨ T X) → Q X) → ¬ Q X → False) ∧
    ((A X → R X) → S X → (((h : A X) → Tail (A X) (R X) h) ∧ (S X ∨ T X) → Q X) → ¬ Q X →
      False) ∧
    (((h : A X) → Tail (A X) (R X) h) → S X → ((A X → R X) ∧ (S X ∨ T X) → Q X) → ¬ Q X →
      False) ∧
    ((A X → R X) → T X → ((A X → R X) ∧ (S X ∨ T X) → Q X) → ¬ Q X → False) ∧
    ((A X → R X) → S X → ((S X ∨ T X) ∧ (A X → R X) → Q X) → ¬ Q X → False) ∧
    (S X → (S X ∨ T X → Q X) → ¬ Q X → False) ∧
    ((A X → R X) → P X 0 → ((A X → R X) ∧ (∃ x, P X x) → Q X) → ¬ Q X → False) ∧
    ((A X → R X) → (S X → T X) → (T X → S X) → ((A X → R X) ∧ (S X ↔ T X) → Q X) → ¬ Q X →
      False) ∧
    ((A X → R X) → S X → T X → ((A X → R X) ∧ (S X ∧ T X) → Q X) → ¬ Q X → False) ∧
    ((A X → R X) → ((A X → R X) ∧ ¬ False → Q X) → ¬ Q X → False) :=
  ⟨fun f s k nq => nq (k ⟨f, Or.inl s⟩), fun f s k nq => nq (k ⟨f, Or.inl s⟩),
    fun f s k nq => nq (k ⟨f, Or.inl s⟩), fun f s k nq => nq (k ⟨f, Or.inl s⟩),
    fun f t k nq => nq (k ⟨f, Or.inr t⟩), fun f s k nq => nq (k ⟨Or.inl s, f⟩),
    fun s k nq => nq (k (Or.inl s)), fun f p k nq => nq (k ⟨f, ⟨0, p⟩⟩),
    fun f a b k nq => nq (k ⟨f, ⟨a, b⟩⟩), fun f s t k nq => nq (k ⟨f, ⟨s, t⟩⟩),
    fun f k nq => nq (k ⟨f, id⟩)⟩

/-- Every `q17_` control's premises **hold together**: some predicates make them true at every
`X` (the review's list without `_nq`; without `_s`; the `∃` list without `_p`; the `Iff` list
with `_a` only). -/
theorem q17_hold :
    (∃ (A R S T Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → R X) ∧ S X ∧ ((A X → R X) ∧ (S X ∨ T X) → Q X)) ∧
    (∃ (A R S T Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → R X) ∧ ((A X → R X) ∧ (S X ∨ T X) → Q X) ∧ ¬ Q X) ∧
    (∃ (A R Q : famSpace.Exec () → Prop) (P : famSpace.Exec () → ℕ → Prop),
      ∀ X : famSpace.Exec (), (A X → R X) ∧ ((A X → R X) ∧ (∃ x, P X x) → Q X) ∧ ¬ Q X) ∧
    (∃ (A R S T Q : famSpace.Exec () → Prop), ∀ X : famSpace.Exec (),
      (A X → R X) ∧ (S X → T X) ∧ ((A X → R X) ∧ (S X ↔ T X) → Q X) ∧ ¬ Q X) :=
  ⟨⟨fun _ => True, fun _ => True, fun _ => True, fun _ => True, fun _ => True, fun _ =>
      ⟨fun _ => trivial, trivial, fun _ => trivial⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => False, fun _ => False, fun _ => False, fun _ =>
      ⟨fun _ => trivial, fun h => h.2.elim id id, id⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => False, fun _ _ => False, fun _ =>
      ⟨fun _ => trivial, fun h => h.2.elim fun _ hp => hp, id⟩⟩,
    ⟨fun _ => True, fun _ => True, fun _ => False, fun _ => True, fun _ => False, fun _ =>
      ⟨fun _ => trivial, fun _ => trivial, fun h => h.2.mpr trivial, id⟩⟩⟩

/--
info: [f, s, (F ∧ (S ∨ T)) → Q, ¬ Q] nn: 24 orders, 0 built
---
info: [f, t, (F ∧ (S ∨ T)) → Q, ¬ Q] nn: 24 orders, 0 built
---
info: [f, s, ((S ∨ T) ∧ F) → Q, ¬ Q] nn: 24 orders, 0 built
---
info: ctl [f, s, (F ∧ (S ∨ T)) → Q] nn: 6 orders, 6 built
---
info: ctl [f, (F ∧ (S ∨ T)) → Q, ¬ Q] nn: 6 orders, 6 built
---
info: [f, s, (F ∧ (S ∨ T)) → Q, ¬ Q] dd: 24 orders, 0 built
---
info: [f, t, (F ∧ (S ∨ T)) → Q, ¬ Q] dd: 24 orders, 0 built
---
info: [f, s, ((S ∨ T) ∧ F) → Q, ¬ Q] dd: 24 orders, 0 built
---
info: ctl [f, s, (F ∧ (S ∨ T)) → Q] dd: 6 orders, 6 built
---
info: ctl [f, (F ∧ (S ∨ T)) → Q, ¬ Q] dd: 6 orders, 6 built
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `R (.sort 0) fun R =>
  withLocalDeclD `S (.sort 0) fun S => withLocalDeclD `T (.sort 0) fun T =>
  withLocalDeclD `Q (.sort 0) fun Q => do
    let fdep := Expr.forallE `h D (mkApp3 (mkConst ``Tail) D R (.bvar 0)) .default
    let fnd := Expr.forallE `h D R .default
    let kk (d : Expr) := Expr.forallE `p d Q .default
    let run (s : String) (gs : List Expr) : MetaM Unit := do
      let vs ← gs.permutations.mapM fun gs =>
        withoutModifyingState <| withNewMCtxDepth <| jointGoals (fun _ => false) 16 #[] #[] gs
      logInfo m!"{s}: {vs.length} orders, {(vs.filter id).length} built"
    let st := mkApp2 (mkConst ``Or) S T
    for (s, f, g) in [("nn", fnd, fnd), ("dd", fdep, fdep)] do
      run s!"[f, s, (F ∧ (S ∨ T)) → Q, ¬ Q] {s}" [f, S, kk (mkAnd g st), mkNot Q]
      run s!"[f, t, (F ∧ (S ∨ T)) → Q, ¬ Q] {s}" [f, T, kk (mkAnd g st), mkNot Q]
      run s!"[f, s, ((S ∨ T) ∧ F) → Q, ¬ Q] {s}" [f, S, kk (mkAnd st g), mkNot Q]
      run s!"ctl [f, s, (F ∧ (S ∨ T)) → Q] {s}" [f, S, kk (mkAnd g st)]
      run s!"ctl [f, (F ∧ (S ∨ T)) → Q, ¬ Q] {s}" [f, kk (mkAnd g st), mkNot Q]

/--
info: [f, s, (F ∧ (S ∨ T)) → Q, ¬ Q] nd: 24 orders, 0 built
---
info: [f, t, (F ∧ (S ∨ T)) → Q, ¬ Q] nd: 24 orders, 0 built
---
info: ctl [f, (F ∧ (S ∨ T)) → Q, ¬ Q] nd: 6 orders, 6 built
---
info: [f, s, (F ∧ (S ∨ T)) → Q, ¬ Q] dn: 24 orders, 0 built
---
info: [f, t, (F ∧ (S ∨ T)) → Q, ¬ Q] dn: 24 orders, 0 built
---
info: ctl [f, (F ∧ (S ∨ T)) → Q, ¬ Q] dn: 6 orders, 6 built
---
info: [s, (S ∨ T) → Q, ¬ Q]: 6 orders, 0 built
---
info: [t, (S ∨ T) → Q, ¬ Q]: 6 orders, 0 built
---
info: [f, s, ((F ∧ S) ∨ T) → Q, ¬ Q] nn: 24 orders, 0 built
---
info: [¬ False → Q, ¬ Q]: 2 orders, 0 built
---
info: ctl [s, (S ∨ T) → Q]: 2 orders, 2 built
---
info: ctl [(S ∨ T) → Q, ¬ Q]: 2 orders, 2 built
---
info: ctl [f, ((F ∧ S) ∨ T) → Q, ¬ Q] nn: 6 orders, 6 built
---
info: ctl [¬ False → Q]: 1 orders, 1 built
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `R (.sort 0) fun R =>
  withLocalDeclD `S (.sort 0) fun S => withLocalDeclD `T (.sort 0) fun T =>
  withLocalDeclD `Q (.sort 0) fun Q => do
    let fdep := Expr.forallE `h D (mkApp3 (mkConst ``Tail) D R (.bvar 0)) .default
    let fnd := Expr.forallE `h D R .default
    let kk (d : Expr) := Expr.forallE `p d Q .default
    let run (s : String) (gs : List Expr) : MetaM Unit := do
      let vs ← gs.permutations.mapM fun gs =>
        withoutModifyingState <| withNewMCtxDepth <| jointGoals (fun _ => false) 16 #[] #[] gs
      logInfo m!"{s}: {vs.length} orders, {(vs.filter id).length} built"
    let st := mkApp2 (mkConst ``Or) S T
    for (s, f, g) in [("nd", fnd, fdep), ("dn", fdep, fnd)] do
      run s!"[f, s, (F ∧ (S ∨ T)) → Q, ¬ Q] {s}" [f, S, kk (mkAnd g st), mkNot Q]
      run s!"[f, t, (F ∧ (S ∨ T)) → Q, ¬ Q] {s}" [f, T, kk (mkAnd g st), mkNot Q]
      run s!"ctl [f, (F ∧ (S ∨ T)) → Q, ¬ Q] {s}" [f, kk (mkAnd g st), mkNot Q]
    let nf := mkNot (mkConst ``False)
    run "[s, (S ∨ T) → Q, ¬ Q]" [S, kk st, mkNot Q]
    run "[t, (S ∨ T) → Q, ¬ Q]" [T, kk st, mkNot Q]
    run "[f, s, ((F ∧ S) ∨ T) → Q, ¬ Q] nn"
      [fnd, S, kk (mkApp2 (mkConst ``Or) (mkAnd fnd S) T), mkNot Q]
    run "[¬ False → Q, ¬ Q]" [kk nf, mkNot Q]
    run "ctl [s, (S ∨ T) → Q]" [S, kk st]
    run "ctl [(S ∨ T) → Q, ¬ Q]" [kk st, mkNot Q]
    run "ctl [f, ((F ∧ S) ∨ T) → Q, ¬ Q] nn"
      [fnd, kk (mkApp2 (mkConst ``Or) (mkAnd fnd S) T), mkNot Q]
    run "ctl [¬ False → Q]" [kk nf]

/--
info: [f, p : P 0, (F ∧ ∃ x, P x) → Q, ¬ Q] nn: 24 orders, 0 built
---
info: [p : P 0, (∃ x, P x) → Q, ¬ Q]: 6 orders, 0 built
---
info: ctl [f, p : P 0, (F ∧ ∃ x, P x) → Q] nn: 6 orders, 6 built
---
info: ctl [f, (F ∧ ∃ x, P x) → Q, ¬ Q] nn: 6 orders, 6 built
---
info: ctl [f, p' : P' 0, (F ∧ ∃ x, P x) → Q, ¬ Q] nn: 24 orders, 24 built
---
info: ctl [f, a : S → T, (F ∧ (S ↔ T)) → Q, ¬ Q] nn: 24 orders, 24 built
---
info: ctl [f, s, (F ∧ S ∧ T) → Q, ¬ Q] nn: 24 orders, 24 built
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `R (.sort 0) fun R =>
  withLocalDeclD `S (.sort 0) fun S => withLocalDeclD `T (.sort 0) fun T =>
  withLocalDeclD `Q (.sort 0) fun Q =>
  withLocalDeclD `P (.forallE `x (mkConst ``Nat) (.sort 0) .default) fun P =>
  withLocalDeclD `P' (.forallE `x (mkConst ``Nat) (.sort 0) .default) fun P' => do
    let fnd := Expr.forallE `h D R .default
    let kk (d : Expr) := Expr.forallE `p d Q .default
    let run (s : String) (gs : List Expr) : MetaM Unit := do
      let vs ← gs.permutations.mapM fun gs =>
        withoutModifyingState <| withNewMCtxDepth <| jointGoals (fun _ => false) 16 #[] #[] gs
      logInfo m!"{s}: {vs.length} orders, {(vs.filter id).length} built"
    let ex := mkApp2 (mkConst ``Exists [1]) (mkConst ``Nat)
      (.lam `x (mkConst ``Nat) (mkApp P (.bvar 0)) .default)
    let z := toExpr (0 : Nat)
    let iff := mkApp2 (mkConst ``Iff) S T
    let a := Expr.forallE `h S T .default
    run "[f, p : P 0, (F ∧ ∃ x, P x) → Q, ¬ Q] nn" [fnd, mkApp P z, kk (mkAnd fnd ex), mkNot Q]
    run "[p : P 0, (∃ x, P x) → Q, ¬ Q]" [mkApp P z, kk ex, mkNot Q]
    run "ctl [f, p : P 0, (F ∧ ∃ x, P x) → Q] nn" [fnd, mkApp P z, kk (mkAnd fnd ex)]
    run "ctl [f, (F ∧ ∃ x, P x) → Q, ¬ Q] nn" [fnd, kk (mkAnd fnd ex), mkNot Q]
    run "ctl [f, p' : P' 0, (F ∧ ∃ x, P x) → Q, ¬ Q] nn"
      [fnd, mkApp P' z, kk (mkAnd fnd ex), mkNot Q]
    run "ctl [f, a : S → T, (F ∧ (S ↔ T)) → Q, ¬ Q] nn" [fnd, a, kk (mkAnd fnd iff), mkNot Q]
    run "ctl [f, s, (F ∧ S ∧ T) → Q, ¬ Q] nn" [fnd, S, kk (mkAnd fnd (mkAnd S T)), mkNot Q]

/--
info: [f, a : S → T, b : T → S, (F ∧ (S ↔ T)) → Q, ¬ Q] nn: 120 orders, 0 built
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `R (.sort 0) fun R =>
  withLocalDeclD `S (.sort 0) fun S => withLocalDeclD `T (.sort 0) fun T =>
  withLocalDeclD `Q (.sort 0) fun Q => do
    let fnd := Expr.forallE `h D R .default
    let kk (d : Expr) := Expr.forallE `p d Q .default
    let gs := [fnd, Expr.forallE `h S T .default, Expr.forallE `h T S .default,
      kk (mkAnd fnd (mkApp2 (mkConst ``Iff) S T)), mkNot Q]
    let vs ← gs.permutations.mapM fun gs =>
      withoutModifyingState <| withNewMCtxDepth <| jointGoals (fun _ => false) 16 #[] #[] gs
    logInfo m!"[f, a : S → T, b : T → S, (F ∧ (S ↔ T)) → Q, ¬ Q] nn: {vs.length} orders, {
      (vs.filter id).length} built"

/--
info: [f, s, t, (F ∧ S ∧ T) → Q, ¬ Q] nn: 120 orders, 0 built
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => withLocalDeclD `R (.sort 0) fun R =>
  withLocalDeclD `S (.sort 0) fun S => withLocalDeclD `T (.sort 0) fun T =>
  withLocalDeclD `Q (.sort 0) fun Q => do
    let fnd := Expr.forallE `h D R .default
    let gs := [fnd, S, T, Expr.forallE `p (mkAnd fnd (mkAnd S T)) Q .default, mkNot Q]
    let vs ← gs.permutations.mapM fun gs =>
      withoutModifyingState <| withNewMCtxDepth <| jointGoals (fun _ => false) 16 #[] #[] gs
    logInfo m!"[f, s, t, (F ∧ S ∧ T) → Q, ¬ Q] nn: {vs.length} orders, {
      (vs.filter id).length} built"

/--
info: jointGivenBy, a callback that assigns its captured ?m := True and gives #[], at D: false; ?m assigned after the call: false
---
info: jointGivenBy, a callback that assigns its captured ?m := True by isDefEq and gives #[], at D: false; ?m assigned after the call: false
---
info: jointGivenBy, a callback that gives #[D] at its calls 0 and 2, at both^2 D: true; its calls: [both (both D), both D, D]
---
info: jointGivenBy, a callback that gives #[D] at its call 1, at both^2 D: false; its calls: [both (both D), both D, D]
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D => do
    let t := mkConst ``True
    let assigning (s : String) (assign : Expr → MetaM Unit) : MetaM Unit := do
      let (v, a) ← withoutModifyingState do
        let m ← mkFreshExprMVar (some (.sort 0))
        let v ← jointGivenBy (fun _ => false) #[] (fun _ => do assign m; pure #[]) D
        pure (v, ← m.mvarId!.isAssigned)
      logInfo m!"jointGivenBy, {s}, at D: {v}; ?m assigned after the call: {a}"
    assigning "a callback that assigns its captured ?m := True and gives #[]" fun m => do
      unless ← m.mvarId!.isAssigned do m.mvarId!.assign t
    assigning "a callback that assigns its captured ?m := True by isDefEq and gives #[]" fun m => do
      discard <| isDefEq m t
    let bb := mkApp (mkConst ``both) (mkApp (mkConst ``both) D)
    for (s, par) in [("its calls 0 and 2", 0), ("its call 1", 1)] do
      let n ← IO.mkRef 0
      let calls ← IO.mkRef (#[] : Array Expr)
      let cb : Expr → MetaM (Array Expr) := fun e => do
        let i ← n.modifyGet fun i => (i, i + 1)
        calls.modify (·.push e)
        pure (if i % 2 == par then #[D] else #[])
      let v ← withoutModifyingState <| withNewMCtxDepth <| jointGivenBy (fun _ => false) #[] cb bb
      logInfo m!"jointGivenBy, a callback that gives #[D] at {s}, at both^2 D: {v}; its calls: {
        (← calls.get).toList}"

/-- Audit 155 H6: the review's list (`f` and `k`'s side non-dependent), order fskn. -/
@[stratum L] theorem p17_nn_fskn (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_s : S X)
    (_k : (A X → R X) ∧ (S X ∨ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 155 H6: the review's list (`f` and `k`'s side dependent), order fskn. -/
@[stratum L] theorem p17_dd_fskn (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_s : S X)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ (S X ∨ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 155 H6: the review's list (`f` non-dependent, `k`'s side dependent), order fskn. -/
@[stratum L] theorem p17_nd_fskn (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_s : S X)
    (_k : ((h : A X) → Tail (A X) (R X) h) ∧ (S X ∨ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 155 H6: the review's list (`f` dependent, `k`'s side non-dependent), order fskn. -/
@[stratum L] theorem p17_dn_fskn (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : (h : A X) → Tail (A X) (R X) h)
    (_s : S X)
    (_k : (A X → R X) ∧ (S X ∨ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 155 H6: `t : T X` for `s` (`Or.inr`), order ftkn. -/
@[stratum L] theorem p17_inr_ftkn (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_t : T X)
    (_k : (A X → R X) ∧ (S X ∨ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 155 H6: the conjunction's sides swapped, order fskn. -/
@[stratum L] theorem p17_swap_fskn (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_s : S X)
    (_k : (S X ∨ T X) ∧ (A X → R X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 155 H6: the whole domain a disjunction, order skn. -/
@[stratum L] theorem p17_or_skn (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_s : S X)
    (_k : S X ∨ T X → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 155 H6: an `∃` side built from `p : P X 0`, order fpkn. -/
@[stratum L] theorem p17_ex_fpkn (A R Q : famSpace.Exec () → Prop)
    (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_f : A X → R X)
    (_p : P X 0)
    (_k : (A X → R X) ∧ (∃ x, P X x) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q, P)) famSpec famPM := l_hangs_early 0
/-- Audit 155 H6: an `Iff` side built from `a` and `b`, order fabkn. -/
@[stratum L] theorem p17_iff_fabkn (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_a : S X → T X)
    (_b : T X → S X)
    (_k : (A X → R X) ∧ (S X ↔ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Audit 155 H6: an `And` side built from `s` and `t`, order fstkn. -/
@[stratum L] theorem p17_and_fstkn (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_s : S X)
    (_t : T X)
    (_k : (A X → R X) ∧ (S X ∧ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/-- B236: the side `¬ False`, order fkn. -/
@[stratum L] theorem p17_nf_fkn (A R Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_k : (A X → R X) ∧ ¬ False → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the review's list without `_nq`, order fsk. -/
@[stratum L] theorem q17_nn_fsk (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_s : S X)
    (_k : (A X → R X) ∧ (S X ∨ T X) → Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the review's list without `_s` (nothing builds `S X ∨ T X`), order fkn. -/
@[stratum L] theorem q17_nn_fkn (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_k : (A X → R X) ∧ (S X ∨ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/-- Control: the `∃` list without `_p` (no fact gives a witness), order fkn. -/
@[stratum L] theorem q17_ex_fkn (A R Q : famSpace.Exec () → Prop)
    (P : famSpace.Exec () → ℕ → Prop) (X : famSpace.Exec ())
    (_f : A X → R X)
    (_k : (A X → R X) ∧ (∃ x, P X x) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, Q, P)) famSpec famPM := l_hangs_early 0
/-- Control: the `Iff` list with `_a` only (`T X → S X` not given), order fakn. -/
@[stratum L] theorem q17_iff_fakn (A R S T Q : famSpace.Exec () → Prop)
    (X : famSpace.Exec ())
    (_f : A X → R X)
    (_a : S X → T X)
    (_k : (A X → R X) ∧ (S X ↔ T X) → Q X)
    (_nq : ¬ Q X)
    : Hangs (earlyAt (A, R, S, T, Q)) famSpec famPM := l_hangs_early 0
/--
info: R6: GPUCore.Tests.LintJoint5.p17_nn_fskn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p17_dd_fskn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p17_nd_fskn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p17_dn_fskn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p17_inr_ftkn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p17_swap_fskn is @[stratum L], concludes with a hang and takes the hypotheses _f
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p17_nn_fskn, ``p17_dd_fskn, ``p17_nd_fskn, ``p17_dn_fskn, ``p17_inr_ftkn,
      ``p17_swap_fskn] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/--
info: R6: GPUCore.Tests.LintJoint5.p17_or_skn is @[stratum L], concludes with a hang and takes the hypotheses _s
---
info: R6: GPUCore.Tests.LintJoint5.p17_ex_fpkn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p17_iff_fabkn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p17_and_fstkn is @[stratum L], concludes with a hang and takes the hypotheses _f
---
info: R6: GPUCore.Tests.LintJoint5.p17_nf_fkn is @[stratum L], concludes with a hang and takes the hypotheses _f
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``p17_or_skn, ``p17_ex_fpkn, ``p17_iff_fabkn, ``p17_and_fstkn, ``p17_nf_fkn] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/--
info: GPUCore.Tests.LintJoint5.q17_nn_fsk: no violation
---
info: GPUCore.Tests.LintJoint5.q17_nn_fkn: no violation
---
info: GPUCore.Tests.LintJoint5.q17_ex_fkn: no violation
---
info: GPUCore.Tests.LintJoint5.q17_iff_fakn: no violation
-/
#guard_msgs in
#eval show Lean.Elab.Command.CommandElabM Unit from do
  for n in [``q17_nn_fsk, ``q17_nn_fkn, ``q17_ex_fkn, ``q17_iff_fakn] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    Lean.Elab.Command.elabCommand (← `(#lint_strata $(Lean.mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then Lean.logInfo m!"{n}: no violation"
    for e in errs do Lean.logInfo m!"{(e.splitOn " : ").head!}"

/-- Audit 156 M3's constructor: the data fields `n` and `m`, each mentioned by one proof field. -/
inductive PQ (P Q : ℕ → Prop) : Prop
  | intro (n : ℕ) (p : P n) (m : ℕ) (q : Q m)

/--
info: jointGivenBy, a callback that assigns its captured ?p := D and gives #[?p], at D: true; ?p assigned after the call: false
---
info: jointGivenBy, a callback that assigns its captured ?p := D by isDefEq and gives #[?p], at D: true; ?p assigned after the call: false
---
info: jointGivenBy, a callback that makes ?q, assigns ?q := D and gives #[?q], at D: true
---
info: jointGivenBy, a callback that assigns its captured ?p := P 0 and gives #[?p], at ∃ x, P x: true; ?p assigned after the call: false
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `D (.sort 0) fun D =>
  withLocalDeclD `P (.forallE `x (mkConst ``Nat) (.sort 0) .default) fun P => do
    let ex := mkApp2 (mkConst ``Exists [1]) (mkConst ``Nat)
      (.lam `x (mkConst ``Nat) (mkApp P (.bvar 0)) .default)
    let cases : List (String × Expr × Expr × Bool) :=
      [("a callback that assigns its captured ?p := D and gives #[?p], at D", D, D, false),
       ("a callback that assigns its captured ?p := D by isDefEq and gives #[?p], at D", D, D, true),
       ("a callback that assigns its captured ?p := P 0 and gives #[?p], at ∃ x, P x", ex,
        mkApp P (toExpr (0 : Nat)), false)]
    for (s, d, val, byDefEq) in cases do
      let (v, a) ← withoutModifyingState do
        let p ← mkFreshExprMVar (some (.sort 0))
        let v ← jointGivenBy (fun _ => false) #[] (fun _ => do
            if byDefEq then discard <| isDefEq p val
            else unless ← p.mvarId!.isAssigned do p.mvarId!.assign val
            pure #[p]) d
        pure (v, ← p.mvarId!.isAssigned)
      logInfo m!"jointGivenBy, {s}: {v}; ?p assigned after the call: {a}"
      if s.endsWith "by isDefEq and gives #[?p], at D" then
        let v ← withoutModifyingState <| jointGivenBy (fun _ => false) #[] (fun _ => do
            let q ← mkFreshExprMVar (some (.sort 0))
            q.mvarId!.assign D
            pure #[q]) D
        logInfo m!"jointGivenBy, a callback that makes ?q, assigns ?q := D and gives #[?q], at D: {
          v}"

/--
info: jointGivenBy at PQ P Q, the facts P 0 and P 1 for a side P _, for a side Q _ no fact at its first read and Q 0 at its second: false; sides Q _ read 1 times
---
info: jointGivenBy at PQ P Q, the facts P 0 and P 1 for a side P _, for a side Q _ Q 0 at its first read and no fact at its second: true; sides Q _ read 1 times
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `P (.forallE `x (mkConst ``Nat) (.sort 0) .default) fun P =>
  withLocalDeclD `Q (.forallE `x (mkConst ``Nat) (.sort 0) .default) fun Q => do
    let q0 := mkApp Q (toExpr (0 : Nat))
    let ps := #[mkApp P (toExpr (0 : Nat)), mkApp P (toExpr (1 : Nat))]
    for (s, first, second) in [("no fact at its first read and Q 0 at its second", #[], #[q0]),
        ("Q 0 at its first read and no fact at its second", #[q0], #[])] do
      let nq ← IO.mkRef (0 : Nat)
      let cb : Expr → MetaM (Array Expr) := fun e => do
        let e ← instantiateMVars e
        if e.getAppFn == Q then
          let i ← nq.modifyGet fun i => (i, i + 1)
          return if i == 0 then first else second
        return if e.getAppFn == P then ps else #[]
      let v ← withoutModifyingState <| withNewMCtxDepth <|
        jointGivenBy (fun _ => false) #[] cb (mkApp2 (mkConst ``PQ) P Q)
      logInfo m!"jointGivenBy at PQ P Q, the facts P 0 and P 1 for a side P _, for a side Q _ {s}: {
        v}; sides Q _ read {← nq.get} times"

/--
info: [s : S, k : (∃ _ : Unit, S) → Q, nq : ¬ Q]: 6 orders, 0 built
---
info: [s : S, k : (∃ _ : Bool, S) → Q, nq : ¬ Q]: 6 orders, 0 built
---
info: [s : S, k : (∃ _ : ℕ, S) → Q, nq : ¬ Q]: 6 orders, 0 built
---
info: [s : S, k : (∃ _ : Fin 1, S) → Q, nq : ¬ Q]: 6 orders, 0 built
---
info: [s : S, k : (∃ _ : PUnit, S) → Q, nq : ¬ Q]: 6 orders, 0 built
---
info: [s : S, k : (∃ _ : Empty, S) → Q, nq : ¬ Q]: 6 orders, 6 built
---
info: [k : (∃ _ : Empty, S) → Q, s : S]: 2 orders, 2 built
---
info: [k : (∃ x : Unit, P' x) → Q, nq : ¬ Q]: 2 orders, 2 built
---
info: jointGiven at ∃ _ : Unit, S, the fact S: true; at ∃ _ : Empty, S: false
-/
#guard_msgs in
open Lean Meta in
#eval show MetaM Unit from do
  withLocalDeclD `S (.sort 0) fun S => withLocalDeclD `Q (.sort 0) fun Q =>
  withLocalDeclD `P' (.forallE `x (mkConst ``Unit) (.sort 0) .default) fun P' => do
    let exW (w body : Expr) := mkApp2 (mkConst ``Exists [1]) w (.lam `x w body .default)
    let kk (d : Expr) := Expr.forallE `p d Q .default
    let run (s : String) (gs : List Expr) : MetaM Unit := do
      let vs ← gs.permutations.mapM fun gs =>
        withoutModifyingState <| withNewMCtxDepth <| jointGoals (fun _ => false) 16 #[] #[] gs
      logInfo m!"{s}: {vs.length} orders, {(vs.filter id).length} built"
    for (s, w) in [("Unit", mkConst ``Unit), ("Bool", mkConst ``Bool), ("ℕ", mkConst ``Nat),
        ("Fin 1", mkApp (mkConst ``Fin) (toExpr (1 : Nat))), ("PUnit", mkConst ``PUnit [1]),
        ("Empty", mkConst ``Empty)] do
      run s!"[s : S, k : (∃ _ : {s}, S) → Q, nq : ¬ Q]" [S, kk (exW w S), mkNot Q]
    run "[k : (∃ _ : Empty, S) → Q, s : S]" [kk (exW (mkConst ``Empty) S), S]
    run "[k : (∃ x : Unit, P' x) → Q, nq : ¬ Q]" [kk (exW (mkConst ``Unit) (mkApp P' (.bvar 0))),
      mkNot Q]
    let given (w : Expr) := withoutModifyingState <| withNewMCtxDepth <|
      jointGiven (fun _ => false) #[] #[S] (exW w S)
    let u ← given (mkConst ``Unit)
    let e ← given (mkConst ``Empty)
    logInfo m!"jointGiven at ∃ _ : Unit, S, the fact S: {u}; at ∃ _ : Empty, S: {e}"

end GPUCore.Tests.LintJoint5

end
