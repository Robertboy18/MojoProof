module

public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# R6 at an indexed family at indices no constructor fits

Regressions of rule R6 of GPUCore/Lint.lean (`aboutWitnesses`, with `cannotBuild` and
`blocksGuard` of GPUCore/LintWalk.lean) for audit 135 H5, in a module of their own beside
GPUCoreTest/LintEmpty.lean, so that the two build in parallel. Until round 136 `cannotBuild` and
`blocksGuard` returned at once at an inductive family with an index: such a family was "not shown
to have no value" and "not shown to block a guard" whenever it had a constructor, at any index. So
at the base 77c1b1fd R6 accepted a guarded premise whose domain is the family at indices that no
constructor fits, in each shape below (scratch/s136/b/verify/h5.lean,
logs/s136/b/verify-base2.log). The families are

1. `At2`, with constructors at the indices `0` and `1`, at `2`;
2. `Two`, with two indices and one constructor at `0 1`, at `0 0`;
3. `RAt`, recursive, with a constructor at `0` and one at every `n` whose field is `RAt n X`, at
   `1` (it has a value at `0` only: `RAt.eq_zero`);

and the shapes (the `s_`, `g_` and `p_` hangs at a domain `D`) are
`X = X → ∃ _ : (Unit → At2 2 X) ⊕ D, X = X`
(audit 134 H4's `res_hat1` of GPUCoreTest/LintEmpty.lean, `s_`), `X = X → ∃ _ : D, X = X`
(`g_`) and `X = X → ∃ _ : D × Unit, X = X` (`p_`). Each premise is refuted at every `X` below.

Now `cannotBuild` and `blocksGuard` read a family at the constructors that may build it: a
constructor whose result indices are apart from the target's (`apart`: constructor applications of
one inductive type with different constructors, or with fields past the parameters apart; a numeral
is read as its constructor) is dropped; one whose result unifies with the target is read at the
fields that unification leaves open (`atCtor`); one that is neither (the target's index is a local,
or a term that no reduction decides) can build the family for `cannotBuild` and blocks the guard
for `blocksGuard`, so R6 fails closed. A recursive occurrence of a family on the path is read as
empty, which is sound by induction on the least fixed point. So R6 rejects all nine. The positive
controls are the same shapes at an index a constructor fits (`At2 1 X`, `Two 0 1 X`, `RAt 0 X`;
`c_`), each proved below; R6 accepts them, at the base and now. Two proofs are never apart (proof
irrelevance), so `PrfAt (Or.inr rfl) X`, whose one constructor is at the proof `Or.inl rfl` of the
same proposition, has a value, and its controls `c_prf` are accepted too; the last guard checks
`apart` at proofs, numerals and pairs.

Audit 136 H1: at 8c1abc01 R6 accepted the `Two t t X` premises, empty at every `t`, at an index
that is no literal and that no reduction decides: `Classical.choice (inferInstance : Nonempty ℕ)`,
`Classical.ofNonempty` and an opaque constant (scratch/s137/b/verify/h1h2.lean,
logs/s137/b/verify-base2.log at the campaign root). `blocksGuard` was right that such a domain
blocks the guard, but the last case of `aboutWitnessesIn` passed any type under a guard, so the
existential's domain, refused once, was passed when read again under the same guard. Now that case
passes a type that is not shown a proposition under a guard only when it does not block one, as at
an existential's domain and a field. So R6 rejects each premise below in which a literal index of
a fixture above is replaced by the undecided `Classical.choice (inferInstance : Nonempty ℕ)` (`u_`),
and the `Two t t X` premises at `Classical.ofNonempty` (`o_`), `kOp` (`k_`), a parameter `k`
(`v_`, which R6 also rejects for the parameter its conclusion does not use), `(fun n => n) 0`
(`r_`) and a universal `∀ k` (`a_twog`); each `u_two`, `u_two1`, `o_`, `k_`, `v_`, `r_` and
`a_twog` premise is refuted below. The fail-closed cost: `u_at2`, `u_two2`, `u_two3` and `u_rat`
have a value exactly when the undecided index is one a constructor has, which Lean does not
decide, and R6 rejects them too. The controls `c_red` (`Two ((fun n => n) 0) ((fun n => n) 1) X`,
which reduces to `Two 0 1 X`) and `c_uprf` (`PrfAt (Classical.choice ⟨Or.inl rfl⟩) X`, which has
a value by proof irrelevance) hold, are proved below, and are accepted at the base and now.

Audit 136 M1: the fixtures are made by the declaring command `index_hangs` (registered in
tools/statements.py's `DECLARING_COMMANDS`, so that the inventory listed what each call made, until
7c1b0ca3 deleted that tool); the 21 of round 136 keep their names and statements.

Audit 137 H3: at 75643fcc R6 accepted the `Prop` twins of the families above (`At2P`, `TwoP`,
`RAtP`, `PrfAtP`) and of two more, `TwoC` (constructors at `0 1` and `1 0`) and `Diag` (one
constructor at `n n`), at indices that no constructor fits: `cannotBuild` read each index alone,
so `TwoP k k X` was not shown to have no proof, and an indexed proposition that it did not show
empty passed as a proposition (scratch/s138/b/verify/h3h4.lean, logs/s138/b/verify-base2.log at
the campaign root). The fixtures below have the shapes `X = X → ∃ _ : D, X = X` (the names ending
in `g`) and the bare `D` (in `b`), made by the declaring command `index_props` (registered in
tools/statements.py's `DECLARING_COMMANDS` until 7c1b0ca3 deleted that tool). Now the indices
are read together (`apartAll`), and
an indexed proposition passes only when one of its constructors may build it, its arguments that
mention a witness generalized (`mayBuild` until round 142, `jointMayBuild` since). So R6 rejects
the twins at literal indices (`pe_`),
`TwoP k k X` at `Classical.choice _` (`pu_two`), `Classical.ofNonempty` (`po_`), `kOp`
(`pk_two`), a parameter (`pv_`), a term that reduces to `0` (`pr_`) and a universal's variable
(`pa_two`), `TwoP (Classical.choice _) 0 X` (`pu_two1`), `TwoP t (2 * t) X` (`pf_`), `Diag 0 1
X` (`pd_`), `TwoC kOp kOp X` (`pk_twoc`) and `∀ k, At2P k X` (`pa_at2`, false at `k := 2`); each
of those premises is refuted below, at every `X`. The fail-closed cost: the undecided `pu_at2`,
`pu_two2`, `pu_two3` and `pu_rat` are rejected too; each holds if and only if `Classical.choice _`
is an index a constructor has, which Lean does not decide, so none is known to hold, and
`pu_two2`'s and `pu_two3`'s premises are not both true (`pu_two23_not_both`). The controls `pc_` hold, are proved below, and are accepted. A
residual (STATE D75): `res_fn`, `X = X → ∃ n : ℕ, ∃ _ : TwoP n (2 * n) X, X = X`, false at every
`X` (refuted below), is accepted, since its index `n` is an existential's variable, a witness, and
so generalized.

Audit 137 H4: until round 138 `cannotBuild` was `true` when its fuel of `16` levels ran out, so
R6 read a proposition nested deeper in one-field structures (`Box`) as `False`
(scratch/s138/b/verify/h3h4.lean measured the bound from `0` to `20` boxes: at the base `Gd X → ∀
p : Pick X, Box^n (Nonempty p.T ∧ X = X)`, false at every `X`, was accepted from `n = 15`). Now
its search is three-valued (`Shown`) and a proposition whose search is `unknown` is rejected. So
R6 rejects `w17_neg` (`Gd X → ∀ n : ℕ, Box17 (n = 0 ∧ X = X)`) and `w2_neg` (the same at two
boxes), each refuted at `n := 1` below, and accepts `w2_eq`, `w2_bare` and `w2_gd`, which hold; the
fail-closed cost: `w17_eq`, `w17_bare` and `w17_gd` hold (proved below) and are rejected, since
the search of `17` boxes runs out.

Audit 138 H3: until round 139 R6 read each conjunct of an existential's body at its own choice of
the witness, and any guard that it did not show to hold as one that can fail. So `∃ n : ℕ, TwoP n
1 X ∧ TwoP 0 n X` (`TwoP n 1 X` needs `n = 0`, `TwoP 0 n X` needs `n = 1`), with or without the
guard `X = X`, with the conjuncts swapped, as nested existentials' domains or as the fields of one
structure (`Both`), and `Gd X → False` and `Gd X → TwoP 0 0 X` (refuted by `Gd.c X`), each false at
every `X`, were about the witnesses (scratch/s139/b/verify/h3m1.lean at the base). Now the leaves of
a conjunction or an existential are built at one choice of the witnesses (`jointMayBuild`), and a
guard can fail only when it is shown possibly false (`guardCanFail`, fail closed). R6 rejects
those premises and `res_fn` (each refuted below), and accepts the controls `c_h3litg`,
`c_h3twog`, `c_h3ntwo` and `c_m1_d300`, which hold (proved below). Until round 140 `res_ne`,
`∃ n : ℕ, n ≠ 0 ∧ ∃ _ : TwoP n 1 X, X = X`, false at every `X` (refuted below), was accepted
(STATE D75, B221): `n ≠ 0` is shown possibly false at `n := 0`, which `TwoP n 1 X` was not checked
against. Now the shared check reads `n ≠ 0` as an implication that mentions `n`,
which the other conjunct mentions, so it is unknown (fail closed), and R6 rejects `res_ne`.

Audit 138 M1: until round 139 `apartAll`'s budget of `256` steps answered `false` (not apart)
when it ran out, so `Diag 300 301 X` (whose numerals peel one `succ` a step) was not shown empty
and `X = X → ∃ _ : PProd Unit (Diag 300 301 X), X = X` (`m1_d300`), false at every `X`, was about
the witnesses. Now `apartAll`, `apart` and `resolveIn` answer `unknown` when the budget runs out,
`cannotBuild` reads it as `unknown` and the other readers reject (fail closed): `m1_d300` is
rejected, and so is `m1_d200`, within the budget, as before. The bound is measured below. -/

public section

namespace GPUCore.Tests.LintIndex

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint

/-- A family with constructors at the numbers `0` and `1` only. -/
inductive At2 : ℕ → famSpace.Exec () → Type
  | z (X : famSpace.Exec ()) : At2 0 X
  | o (X : famSpace.Exec ()) : At2 1 X

/-- A two-index family whose one constructor is at the numbers `0 1`. -/
inductive Two : ℕ → ℕ → famSpace.Exec () → Type
  | z (X : famSpace.Exec ()) : Two 0 1 X

/-- A recursive family: a constructor at `0`, and one at every `n` whose field is `RAt n X`. -/
inductive RAt : ℕ → famSpace.Exec () → Type
  | z (X : famSpace.Exec ()) : RAt 0 X
  | s (X : famSpace.Exec ()) (n : ℕ) : RAt n X → RAt n X

/-- A family indexed by a proof, with its one constructor at `Or.inl rfl`; it has a value at
`Or.inr rfl` too, the same proof (proof irrelevance). -/
inductive PrfAt : ((0 : ℕ) = 0 ∨ (0 : ℕ) = 0) → famSpace.Exec () → Type
  | c (X : famSpace.Exec ()) : PrfAt (Or.inl rfl) X

/-- `RAt n X` has a value at `n = 0` only. -/
theorem RAt.eq_zero {n : ℕ} {X : famSpace.Exec ()} (r : RAt n X) : n = 0 := by
  induction r with
  | z => rfl
  | s _ _ _ ih => exact ih

/-- A companion of rule R3 in this module: a hang with no premise. -/
@[stratum L]
theorem l_comp : Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

set_option hygiene false in
/-- `index_hangs s g p bs : D` declares the `@[stratum L]` hangs `s`, `g` and `p` over the
execution `X : famSpace.Exec ()` and the binders `bs` (none, or parameters that `D` may name),
with the premises `X = X → ∃ _ : (Unit → At2 2 X) ⊕ D, X = X` (`s`), `X = X → ∃ _ : D, X = X`
(`g`) and `X = X → ∃ _ : D × Unit, X = X` (`p`); `D` may name `X`. It was a declaring command of
tools/statements.py (`DECLARING_COMMANDS`) until 7c1b0ca3 deleted that tool, so the inventory
listed what each call made: `s` by the call's first argument, `g` and `p` by their declaration
ranges, the call's. -/
local macro "index_hangs " s:ident g:ident p:ident bs:bracketedBinder* " : " d:term : command =>
  `(@[stratum L] theorem $s (X : famSpace.Exec ()) $bs*
        (_h : X = X → ∃ _ : (Unit → At2 2 X) ⊕ $d, X = X) :
      Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
    @[stratum L] theorem $g (X : famSpace.Exec ()) $bs* (_h : X = X → ∃ _ : $d, X = X) :
      Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
    @[stratum L] theorem $p (X : famSpace.Exec ()) $bs* (_h : X = X → ∃ _ : $d × Unit, X = X) :
      Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0)

-- The three shapes at `At2 2 X`, `Two 0 0 X` and `RAt 1 X`, which have no value.
index_hangs s_at2 g_at2 p_at2 : At2 2 X
index_hangs s_two g_two p_two : Two 0 0 X
index_hangs s_rat g_rat p_rat : RAt 1 X

-- The three shapes at `At2 1 X`, `Two 0 1 X`, `RAt 0 X` and `PrfAt (Or.inr rfl) X`, which have
-- one (the controls).
index_hangs c_at2s c_at2g c_at2p : At2 1 X
index_hangs c_twos c_twog c_twop : Two 0 1 X
index_hangs c_rats c_ratg c_ratp : RAt 0 X
index_hangs c_prfs c_prfg c_prfp : PrfAt (Or.inr rfl) X

/-- An opaque number, which no reduction decides. -/
opaque kOp : ℕ

-- Audit 136 H1: each literal index above replaced by the undecided `Classical.choice
-- (inferInstance : Nonempty ℕ)` (`u_`): `At2 2 X` and `At2 1 X` give `u_at2`; `Two 0 0 X` gives
-- `u_two` (both indices), `u_two1` (the first, so `Two _ 0 X`, empty) and `u_two2` (the second);
-- `Two 0 1 X` gives `u_two` and `u_two2` again and `u_two3` (the first); `RAt 1 X` and `RAt 0 X`
-- give `u_rat`; the proof `Or.inr rfl` of `PrfAt (Or.inr rfl) X`, replaced by the undecided proof
-- `Classical.choice ⟨Or.inl rfl⟩`, gives `c_uprf`, which has a value (proof irrelevance).
index_hangs u_at2s u_at2g u_at2p : At2 (Classical.choice (inferInstance : Nonempty ℕ)) X
index_hangs u_twos u_twog u_twop : Two (Classical.choice (inferInstance : Nonempty ℕ)) (Classical.choice (inferInstance : Nonempty ℕ)) X
index_hangs u_two1s u_two1g u_two1p : Two (Classical.choice (inferInstance : Nonempty ℕ)) 0 X
index_hangs u_two2s u_two2g u_two2p : Two 0 (Classical.choice (inferInstance : Nonempty ℕ)) X
index_hangs u_two3s u_two3g u_two3p : Two (Classical.choice (inferInstance : Nonempty ℕ)) 1 X
index_hangs u_rats u_ratg u_ratp : RAt (Classical.choice (inferInstance : Nonempty ℕ)) X
index_hangs c_uprfs c_uprfg c_uprfp : PrfAt (Classical.choice ⟨Or.inl rfl⟩) X

-- Audit 136 H1: `Two t t X`, which has no value, at other indices that are no literal: the
-- undecided `Classical.ofNonempty` (`o_`) and opaque `kOp` (`k_`), a parameter `k` of the theorem
-- (`v_`), a term that reduces to `0` (`r_`), and a universal `∀ k` of the premise (`a_twog`); and
-- the control `Two ((fun n => n) 0) ((fun n => n) 1) X`, which reduces to `Two 0 1 X` (`c_red`).
index_hangs o_twos o_twog o_twop : Two (Classical.ofNonempty : ℕ) (Classical.ofNonempty : ℕ) X
index_hangs k_twos k_twog k_twop : Two kOp kOp X
index_hangs v_twos v_twog v_twop (k : ℕ) : Two k k X
index_hangs r_twos r_twog r_twop : Two ((fun n : ℕ => n) 0) ((fun n : ℕ => n) 0) X
index_hangs c_reds c_redg c_redp : Two ((fun n : ℕ => n) 0) ((fun n : ℕ => n) 1) X

/-- The premise `g_two`'s at every index `k`, bound by a universal of the premise. -/
@[stratum L] theorem a_twog (X : famSpace.Exec ())
    (_h : ∀ k : ℕ, X = X → ∃ _ : Two k k X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- `At2 2 X`, `Two 0 0 X` and `RAt 1 X` have no value. -/
theorem empty (X : famSpace.Exec ()) :
    (At2 2 X → False) ∧ (Two 0 0 X → False) ∧ (RAt 1 X → False) :=
  ⟨fun a => (nomatch a), fun a => (nomatch a), fun r => absurd (RAt.eq_zero r) (by decide)⟩

/-- Each `s_`, `g_` and `p_` premise is refuted at every `X`, from `empty`. -/
example (X : famSpace.Exec ()) :
    ¬ (X = X → ∃ _ : (Unit → At2 2 X) ⊕ At2 2 X, X = X) ∧ ¬ (X = X → ∃ _ : At2 2 X, X = X) ∧
    ¬ (X = X → ∃ _ : At2 2 X × Unit, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → At2 2 X) ⊕ Two 0 0 X, X = X) ∧ ¬ (X = X → ∃ _ : Two 0 0 X, X = X) ∧
    ¬ (X = X → ∃ _ : Two 0 0 X × Unit, X = X) ∧
    ¬ (X = X → ∃ _ : (Unit → At2 2 X) ⊕ RAt 1 X, X = X) ∧ ¬ (X = X → ∃ _ : RAt 1 X, X = X) ∧
    ¬ (X = X → ∃ _ : RAt 1 X × Unit, X = X) := by
  obtain ⟨e1, e2, e3⟩ := empty X
  exact ⟨fun h => (h rfl).elim fun f _ => (match f with | .inl g => e1 (g ()) | .inr a => e1 a),
    fun h => (h rfl).elim fun a _ => e1 a, fun h => (h rfl).elim fun a _ => e1 a.1,
    fun h => (h rfl).elim fun f _ => (match f with | .inl g => e1 (g ()) | .inr a => e2 a),
    fun h => (h rfl).elim fun a _ => e2 a, fun h => (h rfl).elim fun a _ => e2 a.1,
    fun h => (h rfl).elim fun f _ => (match f with | .inl g => e1 (g ()) | .inr a => e3 a),
    fun h => (h rfl).elim fun a _ => e3 a, fun h => (h rfl).elim fun a _ => e3 a.1⟩

/-- `Two a b X` has a value only at `a = 0` and `b = 1` (its one constructor). -/
theorem Two.eq {a b : ℕ} {X : famSpace.Exec ()} (t : Two a b X) : a = 0 ∧ b = 1 := by
  cases t; exact ⟨rfl, rfl⟩

/-- The three shapes at a domain `D` with no value are refuted. -/
theorem shapes_false {X : famSpace.Exec ()} {D : Type} (e : D → False) :
    ¬ (X = X → ∃ _ : (Unit → At2 2 X) ⊕ D, X = X) ∧ ¬ (X = X → ∃ _ : D, X = X) ∧
    ¬ (X = X → ∃ _ : D × Unit, X = X) :=
  ⟨fun h => (h rfl).elim fun f _ => (match f with | .inl g => (nomatch g ()) | .inr a => e a),
   fun h => (h rfl).elim fun a _ => e a, fun h => (h rfl).elim fun a _ => e a.1⟩

/-- Each premise at `Two t t X` and at `Two t 0 X` is refuted at every `X` and every `t`, so those
of `u_two` and `u_two1` (at `t := Classical.choice _`), `o_two`, `k_two`, `v_two` (at every `k`)
and `r_two`; and so is `a_twog`'s. -/
example (X : famSpace.Exec ()) (t : ℕ) :
    (¬ (X = X → ∃ _ : (Unit → At2 2 X) ⊕ Two t t X, X = X) ∧ ¬ (X = X → ∃ _ : Two t t X, X = X) ∧
      ¬ (X = X → ∃ _ : Two t t X × Unit, X = X)) ∧
    (¬ (X = X → ∃ _ : (Unit → At2 2 X) ⊕ Two t 0 X, X = X) ∧ ¬ (X = X → ∃ _ : Two t 0 X, X = X) ∧
      ¬ (X = X → ∃ _ : Two t 0 X × Unit, X = X)) ∧
    ¬ (∀ k : ℕ, X = X → ∃ _ : Two k k X, X = X) :=
  ⟨shapes_false fun a => by obtain ⟨h1, h2⟩ := Two.eq a; omega,
   shapes_false fun a => by obtain ⟨_, h2⟩ := Two.eq a; omega,
   fun h => (h 0 rfl).elim fun a _ => by obtain ⟨_, h2⟩ := Two.eq a; omega⟩

/-- Each `c_red` and `c_uprf` premise holds at every `X`. -/
example (X : famSpace.Exec ()) :
    (X = X → ∃ _ : (Unit → At2 2 X) ⊕ Two ((fun n : ℕ => n) 0) ((fun n : ℕ => n) 1) X, X = X) ∧
    (X = X → ∃ _ : Two ((fun n : ℕ => n) 0) ((fun n : ℕ => n) 1) X, X = X) ∧
    (X = X → ∃ _ : Two ((fun n : ℕ => n) 0) ((fun n : ℕ => n) 1) X × Unit, X = X) ∧
    (X = X → ∃ _ : (Unit → At2 2 X) ⊕ PrfAt (Classical.choice ⟨Or.inl rfl⟩) X, X = X) ∧
    (X = X → ∃ _ : PrfAt (Classical.choice ⟨Or.inl rfl⟩) X, X = X) ∧
    (X = X → ∃ _ : PrfAt (Classical.choice ⟨Or.inl rfl⟩) X × Unit, X = X) :=
  ⟨fun _ => ⟨.inr (.z X), rfl⟩, fun _ => ⟨.z X, rfl⟩, fun _ => ⟨(.z X, ()), rfl⟩,
   fun _ => ⟨.inr (.c X), rfl⟩, fun _ => ⟨.c X, rfl⟩, fun _ => ⟨(.c X, ()), rfl⟩⟩

/-- Each `c_` premise holds at every `X`. -/
example (X : famSpace.Exec ()) :
    (X = X → ∃ _ : (Unit → At2 2 X) ⊕ At2 1 X, X = X) ∧ (X = X → ∃ _ : At2 1 X, X = X) ∧
    (X = X → ∃ _ : At2 1 X × Unit, X = X) ∧
    (X = X → ∃ _ : (Unit → At2 2 X) ⊕ Two 0 1 X, X = X) ∧ (X = X → ∃ _ : Two 0 1 X, X = X) ∧
    (X = X → ∃ _ : Two 0 1 X × Unit, X = X) ∧
    (X = X → ∃ _ : (Unit → At2 2 X) ⊕ RAt 0 X, X = X) ∧ (X = X → ∃ _ : RAt 0 X, X = X) ∧
    (X = X → ∃ _ : RAt 0 X × Unit, X = X) ∧
    (X = X → ∃ _ : (Unit → At2 2 X) ⊕ PrfAt (Or.inr rfl) X, X = X) ∧
    (X = X → ∃ _ : PrfAt (Or.inr rfl) X, X = X) ∧ (X = X → ∃ _ : PrfAt (Or.inr rfl) X × Unit, X = X) :=
  ⟨fun _ => ⟨.inr (.o X), rfl⟩, fun _ => ⟨.o X, rfl⟩, fun _ => ⟨(.o X, ()), rfl⟩,
   fun _ => ⟨.inr (.z X), rfl⟩, fun _ => ⟨.z X, rfl⟩, fun _ => ⟨(.z X, ()), rfl⟩,
   fun _ => ⟨.inr (.z X), rfl⟩, fun _ => ⟨.z X, rfl⟩, fun _ => ⟨(.z X, ()), rfl⟩,
   fun _ => ⟨.inr (.c X), rfl⟩, fun _ => ⟨.c X, rfl⟩, fun _ => ⟨(.c X, ()), rfl⟩⟩

/-! ## R6 rejects the nine audit 135 H5 premises, and accepts the controls -/

/--
error: R6: GPUCore.Tests.LintIndex.s_at2 is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.g_at2 is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.p_at2 is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.s_two is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.g_two is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.p_two is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.s_rat is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.g_rat is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.p_rat is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata s_at2 g_at2 p_at2 s_two g_two p_two s_rat g_rat p_rat

/-! ## R6 rejects the audit 136 H1 premises at indices that are no literal -/

/--
error: R6: GPUCore.Tests.LintIndex.u_at2s is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_at2g is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_at2p is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_twos is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_twop is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_two1s is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_two1g is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_two1p is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_two2s is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_two2g is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_two2p is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_two3s is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_two3g is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_two3p is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_rats is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_ratg is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.u_ratp is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.o_twos is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.o_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.o_twop is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.k_twos is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.k_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.k_twop is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.v_twos is @[stratum L], concludes with a hang and takes the parameter k : ℕ, which its conclusion does not use
---
error: R6: GPUCore.Tests.LintIndex.v_twos is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.v_twog is @[stratum L], concludes with a hang and takes the parameter k : ℕ, which its conclusion does not use
---
error: R6: GPUCore.Tests.LintIndex.v_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.v_twop is @[stratum L], concludes with a hang and takes the parameter k : ℕ, which its conclusion does not use
---
error: R6: GPUCore.Tests.LintIndex.v_twop is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.r_twos is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.r_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.r_twop is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.a_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (k : ℕ), X = X → ∃ x, X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata u_at2s u_at2g u_at2p u_twos u_twog u_twop u_two1s u_two1g u_two1p u_two2s u_two2g
  u_two2p u_two3s u_two3g u_two3p u_rats u_ratg u_ratp o_twos o_twog o_twop k_twos k_twog k_twop
  v_twos v_twog v_twop r_twos r_twog r_twop a_twog

/-- info: lint_strata: 12 declarations, no violation -/
#guard_msgs in
#lint_strata c_at2s c_at2g c_at2p c_twos c_twog c_twop c_rats c_ratg c_ratp c_prfs c_prfg c_prfp

/-- info: lint_strata: 6 declarations, no violation -/
#guard_msgs in
#lint_strata c_reds c_redg c_redp c_uprfs c_uprfg c_uprfp

-- `apart` at two proofs of one proposition (`Or.inl rfl`, `Or.inr rfl`), at two values of a subtype
-- that differ in their proof field only, at two numerals and at two pairs: proofs are never apart
-- (`unproved`; three-valued since audit 138 M1).
/--
info: [GPUCore.Shown.unproved, GPUCore.Shown.unproved, GPUCore.Shown.proved, GPUCore.Shown.proved]
-/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM (List Shown) from do
  let e (s : Term) : TermElabM Expr := do
    let x ← elabTerm s none
    synthesizeSyntheticMVarsNoPostponing
    instantiateMVars x
  let ps : List (Term × Term) :=
    [(← `((Or.inl rfl : (0 : ℕ) = 0 ∨ (0 : ℕ) = 0)), ← `((Or.inr rfl : (0 : ℕ) = 0 ∨ (0 : ℕ) = 0))),
     (← `((⟨0, Or.inl rfl⟩ : {n : ℕ // n = 0 ∨ n = 0})),
       ← `((⟨0, Or.inr rfl⟩ : {n : ℕ // n = 0 ∨ n = 0}))),
     (← `((1 : ℕ)), ← `((0 : ℕ))), (← `(((0, 1) : ℕ × ℕ)), ← `(((0, 0) : ℕ × ℕ)))]
  ps.mapM fun (a, b) => do apart 64 (← e a) (← e b)

/-! ## Audit 137 H3 and H4: the `Prop` twins, and nested boxes -/

/-- `At2` as a proposition. -/
inductive At2P : ℕ → famSpace.Exec () → Prop
  | z (X : famSpace.Exec ()) : At2P 0 X
  | o (X : famSpace.Exec ()) : At2P 1 X

/-- `Two` as a proposition. -/
inductive TwoP : ℕ → ℕ → famSpace.Exec () → Prop
  | z (X : famSpace.Exec ()) : TwoP 0 1 X

/-- `RAt` as a proposition. -/
inductive RAtP : ℕ → famSpace.Exec () → Prop
  | z (X : famSpace.Exec ()) : RAtP 0 X
  | s (X : famSpace.Exec ()) (n : ℕ) : RAtP n X → RAtP n X

/-- `PrfAt` as a proposition. -/
inductive PrfAtP : ((0 : ℕ) = 0 ∨ (0 : ℕ) = 0) → famSpace.Exec () → Prop
  | c (X : famSpace.Exec ()) : PrfAtP (Or.inl rfl) X

/-- A two-index proposition with two constructors, at `0 1` and `1 0`: neither is at `k k`. -/
inductive TwoC : ℕ → ℕ → famSpace.Exec () → Prop
  | a (X : famSpace.Exec ()) : TwoC 0 1 X
  | b (X : famSpace.Exec ()) : TwoC 1 0 X

/-- A two-index proposition whose one constructor repeats its index (`Diag n n X`). -/
inductive Diag : ℕ → ℕ → famSpace.Exec () → Prop
  | d (X : famSpace.Exec ()) (n : ℕ) : Diag n n X

/-- A one-field proposition, nested around another. -/
structure Box (α : Prop) : Prop where
  /-- The proof inside. -/
  v : α

/-- `Box` nested `17` times around `q`, one level past `cannotBuild`'s fuel `16`. -/
abbrev Box17 (q : Prop) : Prop :=
  Box (Box (Box (Box (Box (Box (Box (Box (Box
    (Box (Box (Box (Box (Box (Box (Box (Box q))))))))))))))))

/-- A guard on `X` that holds at every `X` but that R6 does not show to hold. -/
inductive Gd : famSpace.Exec () → Prop
  | c (X : famSpace.Exec ()) : Gd X

/-- `RAtP n X` holds at `n = 0` only. -/
theorem RAtP.eq_zero {n : ℕ} {X : famSpace.Exec ()} (r : RAtP n X) : n = 0 := by
  induction r with
  | z => rfl
  | s _ _ _ ih => exact ih

/-- `TwoP a b X` holds only at `a = 0` and `b = 1`. -/
theorem TwoP.eq {a b : ℕ} {X : famSpace.Exec ()} (t : TwoP a b X) : a = 0 ∧ b = 1 := by
  cases t; exact ⟨rfl, rfl⟩

/-- `TwoC a b X` holds only at `a ≠ b`. -/
theorem TwoC.ne {a b : ℕ} {X : famSpace.Exec ()} (t : TwoC a b X) : a ≠ b := by
  cases t <;> decide

/-- `Diag a b X` holds only at `a = b`. -/
theorem Diag.eq {a b : ℕ} {X : famSpace.Exec ()} (t : Diag a b X) : a = b := by
  cases t; rfl

/-- The proof inside `n` nested boxes. -/
theorem unbox : (n : ℕ) → {Q : Prop} → Nat.iterate Box n Q → Q
  | 0, _, h => h
  | n + 1, Q, h => (unbox n (Q := Box Q) h).v

set_option hygiene false in
/-- `index_props g b bs : D` declares the `@[stratum L]` hangs `g` and `b` over the execution
`X : famSpace.Exec ()` and the binders `bs` (none, or parameters that `D` may name), with the
premises `X = X → ∃ _ : D, X = X` (`g`) and `D` (`b`), for a proposition `D` that may name `X`. It
was a declaring command of tools/statements.py (`DECLARING_COMMANDS`) until 7c1b0ca3 deleted that
tool, so the inventory listed what each call made: `g` by the call's first argument, `b` by its
declaration range, the call's. -/
local macro "index_props " g:ident b:ident bs:bracketedBinder* " : " d:term : command =>
  `(@[stratum L] theorem $g (X : famSpace.Exec ()) $bs* (_h : X = X → ∃ _ : $d, X = X) :
      Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
    @[stratum L] theorem $b (X : famSpace.Exec ()) $bs* (_h : $d) :
      Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0)

-- The twins of the fixtures above that have no value: at literal indices (`pe_`), at
-- `Classical.choice (inferInstance : Nonempty ℕ)` (`pu_two`, `pu_two1`), `Classical.ofNonempty`
-- (`po_`), `kOp` (`pk_`), a parameter `k` (`pv_`) and a term that reduces to `0` (`pr_`); and the
-- audit 137 H3 shapes: an index that is a function of another (`pf_two`, `TwoP t (2 * t) X`), a
-- repeated constructor index (`pd_diag`, `Diag 0 1 X`) and two constructors neither of which fits
-- (`pk_twoc`, `TwoC kOp kOp X`).
index_props pe_at2g pe_at2b : At2P 2 X
index_props pe_twog pe_twob : TwoP 0 0 X
index_props pe_ratg pe_ratb : RAtP 1 X
index_props pu_twog pu_twob : TwoP (Classical.choice (inferInstance : Nonempty ℕ))
  (Classical.choice (inferInstance : Nonempty ℕ)) X
index_props pu_two1g pu_two1b : TwoP (Classical.choice (inferInstance : Nonempty ℕ)) 0 X
index_props po_twog po_twob : TwoP (Classical.ofNonempty : ℕ) (Classical.ofNonempty : ℕ) X
index_props pk_twog pk_twob : TwoP kOp kOp X
index_props pv_twog pv_twob (k : ℕ) : TwoP k k X
index_props pr_twog pr_twob : TwoP ((fun n : ℕ => n) 0) ((fun n : ℕ => n) 0) X
index_props pf_twog pf_twob : TwoP (Classical.choice (inferInstance : Nonempty ℕ))
  (2 * Classical.choice (inferInstance : Nonempty ℕ)) X
index_props pd_diagg pd_diagb : Diag 0 1 X
index_props pk_twocg pk_twocb : TwoC kOp kOp X

/-- `pu_two`'s premise at every index `k`, bound by a universal of the premise. -/
@[stratum L] theorem pa_twog (X : famSpace.Exec ())
    (_h : ∀ k : ℕ, X = X → ∃ _ : TwoP k k X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `pu_two`'s bare premise at every index `k`. -/
@[stratum L] theorem pa_twob (X : famSpace.Exec ()) (_h : ∀ k : ℕ, TwoP k k X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `At2P k X` at every index `k`, which the caller chooses: false at `k := 2`. -/
@[stratum L] theorem pa_at2g (X : famSpace.Exec ())
    (_h : ∀ k : ℕ, X = X → ∃ _ : At2P k X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `pa_at2g`'s bare premise. -/
@[stratum L] theorem pa_at2b (X : famSpace.Exec ()) (_h : ∀ k : ℕ, At2P k X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

-- The undecided twins (`pu_`): each holds if and only if `Classical.choice _` is an index that a
-- constructor has, which Lean does not decide, so none is known to hold (the fail-closed cost);
-- `pu_two2`'s and `pu_two3`'s premises are not both true (`pu_two23_not_both`).
index_props pu_at2g pu_at2b : At2P (Classical.choice (inferInstance : Nonempty ℕ)) X
index_props pu_two2g pu_two2b : TwoP 0 (Classical.choice (inferInstance : Nonempty ℕ)) X
index_props pu_two3g pu_two3b : TwoP (Classical.choice (inferInstance : Nonempty ℕ)) 1 X
index_props pu_ratg pu_ratb : RAtP (Classical.choice (inferInstance : Nonempty ℕ)) X

-- The controls, which hold (`pc_`).
index_props pc_at2g pc_at2b : At2P 1 X
index_props pc_twog pc_twob : TwoP 0 1 X
index_props pc_ratg pc_ratb : RAtP 0 X
index_props pc_prfg pc_prfb : PrfAtP (Or.inr rfl) X
index_props pc_uprfg pc_uprfb : PrfAtP (Classical.choice ⟨Or.inl rfl⟩) X
index_props pc_redg pc_redb : TwoP ((fun n : ℕ => n) 0) ((fun n : ℕ => n) 1) X
index_props pc_diagg pc_diagb : Diag kOp kOp X
index_props pc_twocg pc_twocb : TwoC 1 0 X

/-- Audit 137 H3's residual, closed in round 139: an existential index that the
premise ties to another. Until round 139 R6 generalized it and accepted this premise, which is
refuted below; now the existential's variable is one metavariable for its body's leaves
(`jointMayBuild`), and `TwoP ?n (2 * ?n) X` has no constructor (`2 * 0 ≠ 1`), so R6 rejects it. -/
@[stratum L] theorem res_fn (X : famSpace.Exec ())
    (_h : X = X → ∃ n : ℕ, ∃ _ : TwoP n (2 * n) X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

-- Audit 137 H4: `17` and `2` nested boxes around `X = X` (`w17_eq`, `w2_eq`, and bare), under
-- the guard `Gd X` (`w17_gd`, `w2_gd`), and around `n = 0 ∧ X = X` under `Gd X` at every `n`
-- (`w17_neg`, `w2_neg`), which is refuted at `n := 1`.
index_props w17_eq w17_bare : Box17 (X = X)
index_props w2_eq w2_bare : Box (Box (X = X))
/-- `Box17 (X = X)` under the guard `Gd X`. -/
@[stratum L] theorem w17_gd (X : famSpace.Exec ()) (_h : Gd X → ∃ _ : Box17 (X = X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `Box (Box (X = X))` under the guard `Gd X`. -/
@[stratum L] theorem w2_gd (X : famSpace.Exec ()) (_h : Gd X → ∃ _ : Box (Box (X = X)), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `Box17 (n = 0 ∧ X = X)` under the guard `Gd X`, at every `n`. -/
@[stratum L] theorem w17_neg (X : famSpace.Exec ())
    (_h : Gd X → ∀ n : ℕ, Box17 (n = 0 ∧ X = X)) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `Box (Box (n = 0 ∧ X = X))` under the guard `Gd X`, at every `n`. -/
@[stratum L] theorem w2_neg (X : famSpace.Exec ())
    (_h : Gd X → ∀ n : ℕ, Box (Box (n = 0 ∧ X = X))) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- The two shapes at a proposition `D` that does not hold are refuted. -/
theorem props_false {X : famSpace.Exec ()} {D : Prop} (e : ¬ D) :
    ¬ (X = X → ∃ _ : D, X = X) ∧ ¬ D :=
  ⟨fun h => (h rfl).elim fun a _ => e a, e⟩

/-- Each `pe_`, `pu_two`, `pu_two1`, `po_`, `pk_`, `pv_`, `pr_`, `pf_`, `pd_` and `pk_twoc`
premise is refuted at every `X` and every `t` (so at `Classical.choice _`, `Classical.ofNonempty`,
`kOp` and every `k`), and so are the `pa_` and `res_fn` premises. -/
example (X : famSpace.Exec ()) (t : ℕ) :
    (¬ (X = X → ∃ _ : At2P 2 X, X = X) ∧ ¬ At2P 2 X) ∧
    (¬ (X = X → ∃ _ : TwoP 0 0 X, X = X) ∧ ¬ TwoP 0 0 X) ∧
    (¬ (X = X → ∃ _ : RAtP 1 X, X = X) ∧ ¬ RAtP 1 X) ∧
    (¬ (X = X → ∃ _ : TwoP t t X, X = X) ∧ ¬ TwoP t t X) ∧
    (¬ (X = X → ∃ _ : TwoP t 0 X, X = X) ∧ ¬ TwoP t 0 X) ∧
    (¬ (X = X → ∃ _ : TwoP t (2 * t) X, X = X) ∧ ¬ TwoP t (2 * t) X) ∧
    (¬ (X = X → ∃ _ : Diag 0 1 X, X = X) ∧ ¬ Diag 0 1 X) ∧
    (¬ (X = X → ∃ _ : TwoC t t X, X = X) ∧ ¬ TwoC t t X) ∧
    ¬ (∀ k : ℕ, X = X → ∃ _ : TwoP k k X, X = X) ∧ ¬ (∀ k : ℕ, TwoP k k X) ∧
    ¬ (∀ k : ℕ, X = X → ∃ _ : At2P k X, X = X) ∧ ¬ (∀ k : ℕ, At2P k X) ∧
    ¬ (X = X → ∃ n : ℕ, ∃ _ : TwoP n (2 * n) X, X = X) := by
  have d : ∀ {a}, ¬ TwoP a a X := fun h => by obtain ⟨h1, h2⟩ := TwoP.eq h; omega
  have f : ∀ {a}, ¬ TwoP a (2 * a) X := fun h => by obtain ⟨h1, h2⟩ := TwoP.eq h; omega
  have a2 : ¬ At2P 2 X := fun h => nomatch h
  exact ⟨props_false a2, props_false d, props_false fun r => absurd (RAtP.eq_zero r) (by decide),
    props_false d, props_false fun h => by obtain ⟨_, h2⟩ := TwoP.eq h; omega, props_false f,
    props_false fun h => absurd (Diag.eq h) (by decide), props_false fun h => TwoC.ne h rfl,
    fun h => (h 0 rfl).elim fun a _ => d a, fun h => d (h 0),
    fun h => (h 2 rfl).elim fun a _ => a2 a, fun h => a2 (h 2),
    fun h => (h rfl).elim fun _ ⟨a, _⟩ => f a⟩

/-- Each `pc_` premise holds at every `X`. -/
example (X : famSpace.Exec ()) :
    At2P 1 X ∧ TwoP 0 1 X ∧ RAtP 0 X ∧ PrfAtP (Or.inr rfl) X ∧
    PrfAtP (Classical.choice ⟨Or.inl rfl⟩) X ∧ TwoP ((fun n : ℕ => n) 0) ((fun n : ℕ => n) 1) X ∧
    Diag kOp kOp X ∧ TwoC 1 0 X :=
  ⟨.o X, .z X, .z X, .c X, .c X, .z X, .d X kOp, .b X⟩

/-- `w17_neg`'s and `w2_neg`'s premises are refuted at every `X` (`Gd.c X`, `n := 1`), and the
`w17_` and `w2_` premises around `X = X` hold at every `X`. -/
example (X : famSpace.Exec ()) :
    ¬ (Gd X → ∀ n : ℕ, Box17 (n = 0 ∧ X = X)) ∧ ¬ (Gd X → ∀ n : ℕ, Box (Box (n = 0 ∧ X = X))) ∧
    Box17 (X = X) ∧ (X = X → ∃ _ : Box17 (X = X), X = X) ∧
    (Gd X → ∃ _ : Box17 (X = X), X = X) ∧ Box (Box (X = X)) ∧
    (X = X → ∃ _ : Box (Box (X = X)), X = X) ∧ (Gd X → ∃ _ : Box (Box (X = X)), X = X) := by
  have b : Box17 (X = X) := by repeat (first | rfl | constructor)
  exact ⟨fun h => absurd (unbox 17 (Q := 1 = 0 ∧ X = X) (h (.c X) 1)).1 (by decide),
    fun h => absurd (unbox 2 (Q := 1 = 0 ∧ X = X) (h (.c X) 1)).1 (by decide),
    b, fun _ => ⟨b, rfl⟩, fun _ => ⟨b, rfl⟩, ⟨⟨rfl⟩⟩, fun _ => ⟨⟨⟨rfl⟩⟩, rfl⟩,
    fun _ => ⟨⟨⟨rfl⟩⟩, rfl⟩⟩

/-! ## R6 at the twins and the boxes -/

/--
error: R6: GPUCore.Tests.LintIndex.pe_at2g is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : At2P 2 X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pe_at2b is @[stratum L], concludes with a hang and takes the hypothesis _h : At2P 2 X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pe_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : TwoP 0 0 X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pe_twob is @[stratum L], concludes with a hang and takes the hypothesis _h : TwoP 0 0 X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pe_ratg is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : RAtP 1 X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pe_ratb is @[stratum L], concludes with a hang and takes the hypothesis _h : RAtP 1 X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pu_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : TwoP (Classical.choice ⋯) (Classical.choice ⋯) X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pu_twob is @[stratum L], concludes with a hang and takes the hypothesis _h : TwoP (Classical.choice ⋯) (Classical.choice ⋯) X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pu_two1g is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : TwoP (Classical.choice ⋯) 0 X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pu_two1b is @[stratum L], concludes with a hang and takes the hypothesis _h : TwoP (Classical.choice ⋯) 0 X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.po_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : TwoP Classical.ofNonempty Classical.ofNonempty X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.po_twob is @[stratum L], concludes with a hang and takes the hypothesis _h : TwoP Classical.ofNonempty Classical.ofNonempty X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pk_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : TwoP kOp kOp X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pk_twob is @[stratum L], concludes with a hang and takes the hypothesis _h : TwoP kOp kOp X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pv_twog is @[stratum L], concludes with a hang and takes the parameter k : ℕ, which its conclusion does not use
---
error: R6: GPUCore.Tests.LintIndex.pv_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : TwoP k k X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pv_twob is @[stratum L], concludes with a hang and takes the parameter k : ℕ, which its conclusion does not use
---
error: R6: GPUCore.Tests.LintIndex.pv_twob is @[stratum L], concludes with a hang and takes the hypothesis _h : TwoP k k X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pr_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : TwoP ((fun n => n) 0) ((fun n => n) 0) X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pr_twob is @[stratum L], concludes with a hang and takes the hypothesis _h : TwoP ((fun n => n) 0) ((fun n => n) 0) X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pf_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : TwoP (Classical.choice ⋯) (2 * Classical.choice ⋯) X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pf_twob is @[stratum L], concludes with a hang and takes the hypothesis _h : TwoP (Classical.choice ⋯) (2 * Classical.choice ⋯) X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pd_diagg is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : Diag 0 1 X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pd_diagb is @[stratum L], concludes with a hang and takes the hypothesis _h : Diag 0 1 X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pk_twocg is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : TwoC kOp kOp X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pk_twocb is @[stratum L], concludes with a hang and takes the hypothesis _h : TwoC kOp kOp X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pa_twog is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (k : ℕ), X = X → ∃ (_ : TwoP k k X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pa_twob is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (k : ℕ), TwoP k k X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pa_at2g is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (k : ℕ), X = X → ∃ (_ : At2P k X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pa_at2b is @[stratum L], concludes with a hang and takes the hypothesis _h : ∀ (k : ℕ), At2P k X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata pe_at2g pe_at2b pe_twog pe_twob pe_ratg pe_ratb pu_twog pu_twob pu_two1g pu_two1b
  po_twog po_twob pk_twog pk_twob pv_twog pv_twob pr_twog pr_twob pf_twog pf_twob pd_diagg
  pd_diagb pk_twocg pk_twocb pa_twog pa_twob pa_at2g pa_at2b

/--
error: R6: GPUCore.Tests.LintIndex.pu_at2g is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : At2P (Classical.choice ⋯) X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pu_at2b is @[stratum L], concludes with a hang and takes the hypothesis _h : At2P (Classical.choice ⋯) X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pu_two2g is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : TwoP 0 (Classical.choice ⋯) X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pu_two2b is @[stratum L], concludes with a hang and takes the hypothesis _h : TwoP 0 (Classical.choice ⋯) X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pu_two3g is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : TwoP (Classical.choice ⋯) 1 X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pu_two3b is @[stratum L], concludes with a hang and takes the hypothesis _h : TwoP (Classical.choice ⋯) 1 X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pu_ratg is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : RAtP (Classical.choice ⋯) X), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.pu_ratb is @[stratum L], concludes with a hang and takes the hypothesis _h : RAtP (Classical.choice ⋯) X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata pu_at2g pu_at2b pu_two2g pu_two2b pu_two3g pu_two3b pu_ratg pu_ratb

/-- info: lint_strata: 16 declarations, no violation -/
#guard_msgs in
#lint_strata pc_at2g pc_at2b pc_twog pc_twob pc_ratg pc_ratb pc_prfg pc_prfb pc_uprfg pc_uprfb
  pc_redg pc_redb pc_diagg pc_diagb pc_twocg pc_twocb

/--
error: R6: GPUCore.Tests.LintIndex.w17_eq is @[stratum L], concludes with a hang and takes the hypothesis _h : X = X → ∃ (_ : Box17 (X = X)), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.w17_bare is @[stratum L], concludes with a hang and takes the hypothesis _h : Box17 (X = X), so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.w17_gd is @[stratum L], concludes with a hang and takes the hypothesis _h : Gd X → ∃ (_ : Box17 (X = X)), X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.w17_neg is @[stratum L], concludes with a hang and takes the hypothesis _h : Gd X → ∀ (n : ℕ), Box17 (n = 0 ∧ X = X), so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.LintIndex.w2_neg is @[stratum L], concludes with a hang and takes the hypothesis _h : Gd X → ∀ (n : ℕ), Box (Box (n = 0 ∧ X = X)), so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata w17_eq w17_bare w2_eq w2_bare w17_gd w2_gd w17_neg w2_neg

/-! ## Audit 138 H3 and M1: one choice of a witness, guards that cannot fail, deep indices -/

/-- A two-field proposition, `TwoP n 1 X` and `TwoP 0 n X`, which no `n` has together
(`TwoP n 1 X` needs `n = 0`, `TwoP 0 n X` needs `n = 1`). -/
structure Both (n : ℕ) (X : famSpace.Exec ()) : Prop where
  /-- `TwoP n 1 X`, which needs `n = 0`. -/
  l : TwoP n 1 X
  /-- `TwoP 0 n X`, which needs `n = 1`. -/
  r : TwoP 0 n X

/-- One existential witness `n` for two conjuncts that need `n = 0` and `n = 1`, under the guard
`X = X`, which cannot fail. -/
@[stratum L] theorem h3_andg (X : famSpace.Exec ())
    (_h : X = X → ∃ n : ℕ, TwoP n 1 X ∧ TwoP 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `h3_andg`'s premise with no guard (audit 138 H3's case). -/
@[stratum L] theorem h3_andb (X : famSpace.Exec ()) (_h : ∃ n : ℕ, TwoP n 1 X ∧ TwoP 0 n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `h3_andg` with the conjuncts swapped. -/
@[stratum L] theorem h3_swapg (X : famSpace.Exec ())
    (_h : X = X → ∃ n : ℕ, TwoP 0 n X ∧ TwoP n 1 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `h3_andg` with the conjuncts as nested existentials' domains. -/
@[stratum L] theorem h3_exg (X : famSpace.Exec ())
    (_h : X = X → ∃ n : ℕ, ∃ _ : TwoP n 1 X, ∃ _ : TwoP 0 n X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `h3_exg`'s premise with no guard. -/
@[stratum L] theorem h3_exb (X : famSpace.Exec ())
    (_h : ∃ n : ℕ, ∃ _ : TwoP n 1 X, ∃ _ : TwoP 0 n X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `h3_andg` with the conjuncts as the fields of one structure (`Both`). -/
@[stratum L] theorem h3_bothg (X : famSpace.Exec ()) (_h : X = X → ∃ n : ℕ, Both n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `h3_bothg`'s premise with no guard. -/
@[stratum L] theorem h3_bothb (X : famSpace.Exec ()) (_h : ∃ n : ℕ, Both n X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `False` under the guard `Gd X`, which holds at every `X` (`Gd.c X`), so the premise is false at
every `X` (audit 138 H3's guard case). -/
@[stratum L] theorem h3_gdfalse (X : famSpace.Exec ()) (_h : Gd X → False) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `TwoP 0 0 X`, which has no proof, under the guard `Gd X`. -/
@[stratum L] theorem h3_gdtwo (X : famSpace.Exec ()) (_h : Gd X → TwoP 0 0 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `Diag 300 301 X`, which has no proof, past `apartAll`'s budget of `256` steps,
as a field of a data type under the guard `X = X`. -/
@[stratum L] theorem m1_d300 (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : PProd Unit (Diag 300 301 X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- `m1_d300` at `Diag 200 201 X`, within the budget (shown apart, so rejected before and after
audit 138 M1). -/
@[stratum L] theorem m1_d200 (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : PProd Unit (Diag 200 201 X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- A control that holds (`n := 0`): one witness for two conjuncts that both admit it. -/
@[stratum L] theorem c_h3litg (X : famSpace.Exec ())
    (_h : X = X → ∃ n : ℕ, TwoP n 1 X ∧ TwoP 0 1 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- A control that holds (`n := 0`, `m := 1`): two witnesses, one for each conjunct. -/
@[stratum L] theorem c_h3twog (X : famSpace.Exec ())
    (_h : X = X → ∃ n m : ℕ, TwoP n 1 X ∧ TwoP 0 m X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- A control that holds (`n := 1`): the negation of an indexed predicate at a witness. -/
@[stratum L] theorem c_h3ntwo (X : famSpace.Exec ()) (_h : ∃ n : ℕ, ¬ TwoP n 1 X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0
/-- A control that holds (`Diag.d X 300`): `m1_d300` at `Diag 300 300 X`. -/
@[stratum L] theorem c_m1_d300 (X : famSpace.Exec ())
    (_h : X = X → ∃ _ : PProd Unit (Diag 300 300 X), X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- A residual of round 139 (STATE D75, audit 138 H3, B221), closed in round 140: `n ≠ 0` is shown
possibly false (at `n := 0`), but the value that makes it false was not checked against
`TwoP n 1 X`, which needs `n = 0`, so R6 accepted this premise, which is refuted below. Now the
shared check (`jointGoals`) reads `n ≠ 0`, an implication that mentions `n`, which
`TwoP n 1 X` mentions too, as unknown, and R6 rejects it. -/
@[stratum L] theorem res_ne (X : famSpace.Exec ()) (_h : ∃ n : ℕ, n ≠ 0 ∧ ∃ _ : TwoP n 1 X, X = X) :
    Hangs (earlyAt (0 : ℕ)) famSpec famPM := l_hangs_early 0

/-- Each audit 138 H3 and M1 premise above is refuted at every `X`: `TwoP n 1 X` needs `n = 0`
and `TwoP 0 n X` needs `n = 1` (`TwoP.eq`), `Gd X` holds (`Gd.c X`), `TwoP 0 0 X` has no proof,
`Diag a b X` needs `a = b` (`Diag.eq`); and so is `res_ne`'s. -/
example (X : famSpace.Exec ()) :
    ¬ (X = X → ∃ n : ℕ, TwoP n 1 X ∧ TwoP 0 n X) ∧ ¬ (∃ n : ℕ, TwoP n 1 X ∧ TwoP 0 n X) ∧
    ¬ (X = X → ∃ n : ℕ, TwoP 0 n X ∧ TwoP n 1 X) ∧
    ¬ (X = X → ∃ n : ℕ, ∃ _ : TwoP n 1 X, ∃ _ : TwoP 0 n X, X = X) ∧
    ¬ (∃ n : ℕ, ∃ _ : TwoP n 1 X, ∃ _ : TwoP 0 n X, X = X) ∧
    ¬ (X = X → ∃ n : ℕ, Both n X) ∧ ¬ (∃ n : ℕ, Both n X) ∧
    ¬ (Gd X → False) ∧ ¬ (Gd X → TwoP 0 0 X) ∧
    ¬ (X = X → ∃ _ : PProd Unit (Diag 300 301 X), X = X) ∧
    ¬ (X = X → ∃ _ : PProd Unit (Diag 200 201 X), X = X) ∧
    ¬ (∃ n : ℕ, n ≠ 0 ∧ ∃ _ : TwoP n 1 X, X = X) := by
  have j : ∀ {n : ℕ}, TwoP n 1 X → TwoP 0 n X → False := fun a b => by
    have := (TwoP.eq a).1; have := (TwoP.eq b).2; omega
  refine ⟨fun h => ?_, fun ⟨_, a, b⟩ => j a b, fun h => ?_, fun h => ?_,
    fun ⟨_, a, b, _⟩ => j a b, fun h => ?_, fun ⟨_, a, b⟩ => j a b, fun h => h (.c X),
    fun h => ?_, fun h => ?_, fun h => ?_, fun ⟨_, hn, t, _⟩ => hn (TwoP.eq t).1⟩
  · obtain ⟨_, a, b⟩ := h rfl; exact j a b
  · obtain ⟨_, b, a⟩ := h rfl; exact j a b
  · obtain ⟨_, a, b, _⟩ := h rfl; exact j a b
  · obtain ⟨_, a, b⟩ := h rfl; exact j a b
  · have := (TwoP.eq (h (.c X))).2; omega
  · obtain ⟨⟨_, d⟩, _⟩ := h rfl; exact absurd (Diag.eq d) (by decide)
  · obtain ⟨⟨_, d⟩, _⟩ := h rfl; exact absurd (Diag.eq d) (by decide)

/-- The audit 138 H3 and M1 controls hold at every `X`. -/
example (X : famSpace.Exec ()) :
    (X = X → ∃ n : ℕ, TwoP n 1 X ∧ TwoP 0 1 X) ∧ (X = X → ∃ n m : ℕ, TwoP n 1 X ∧ TwoP 0 m X) ∧
    (∃ n : ℕ, ¬ TwoP n 1 X) ∧ (X = X → ∃ _ : PProd Unit (Diag 300 300 X), X = X) :=
  ⟨fun _ => ⟨0, .z X, .z X⟩, fun _ => ⟨0, 1, .z X, .z X⟩,
    ⟨1, fun t => absurd (TwoP.eq t).1 (by decide)⟩, fun _ => ⟨⟨(), .d X 300⟩, rfl⟩⟩

/-- `pu_two2`'s and `pu_two3`'s premises are not both true, at any `X`: `TwoP 0 k
X` needs `k = 1` and `TwoP k 1 X` needs `k = 0`, so at `k := Classical.choice _` at most one of
each pair holds, and Lean does not decide which. -/
theorem pu_two23_not_both (X : famSpace.Exec ()) :
    ¬ ((X = X → ∃ _ : TwoP 0 (Classical.choice (inferInstance : Nonempty ℕ)) X, X = X) ∧
      (X = X → ∃ _ : TwoP (Classical.choice (inferInstance : Nonempty ℕ)) 1 X, X = X)) ∧
    ¬ (TwoP 0 (Classical.choice (inferInstance : Nonempty ℕ)) X ∧
      TwoP (Classical.choice (inferInstance : Nonempty ℕ)) 1 X) := by
  have k : ∀ {k : ℕ}, ¬ (TwoP 0 k X ∧ TwoP k 1 X) := fun ⟨a, b⟩ => by
    have := (TwoP.eq a).2; have := (TwoP.eq b).1; omega
  exact ⟨fun ⟨a, b⟩ => (a rfl).elim fun ta _ => (b rfl).elim fun tb _ => k ⟨ta, tb⟩, k⟩

/-! ## R6 at audit 138 H3 and M1 -/

-- R6 rejects each premise above that is refuted at every `X`: each declaration's errors, each cut
-- before the premise's text (`" : "`), so one line names the rule, the declaration and the binder.
/--
info: R6: GPUCore.Tests.LintIndex.h3_andg is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.h3_andb is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.h3_swapg is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.h3_exg is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.h3_exb is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.h3_bothg is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.h3_bothb is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.h3_gdfalse is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.h3_gdtwo is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.m1_d300 is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.m1_d200 is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.res_fn is @[stratum L], concludes with a hang and takes the hypothesis _h
---
info: R6: GPUCore.Tests.LintIndex.res_ne is @[stratum L], concludes with a hang and takes the hypothesis _h
-/
#guard_msgs in
open Lean Elab Command in
#eval show CommandElabM Unit from do
  for n in [``h3_andg, ``h3_andb, ``h3_swapg, ``h3_exg, ``h3_exb, ``h3_bothg, ``h3_bothb, ``h3_gdfalse, ``h3_gdtwo, ``m1_d300, ``m1_d200, ``res_fn, ``res_ne] do
    let saved := (← get).messages
    modify fun s => { s with messages := {} }
    elabCommand (← `(#lint_strata $(mkIdent n)))
    let msgs := (← get).messages.toList
    modify fun s => { s with messages := saved }
    let errs ← (msgs.filter (·.severity == .error)).mapM fun m => m.data.toString
    if errs.isEmpty then logInfo m!"{n}: no violation"
    for e in errs do logInfo m!"{(e.splitOn " : ").head!}"

/-- info: lint_strata: 4 declarations, no violation -/
#guard_msgs in
#lint_strata c_h3litg c_h3twog c_h3ntwo c_m1_d300

-- Audit 138 M1: `apartAll 256` at `d` and `d + 1` (a numeral peels one `succ` a step), and
-- `cannotBuild 16` at `Diag d (d + 1) X`; past the budget each is `unknown`, which no caller reads
-- as `unproved` (at the base `apartAll` was `false` from `d = 256`, and `cannotBuild` `unproved`
-- from `d = 255`).
/-- info: 200: proved/proved, 254: proved/proved, 255: proved/unknown, 256: unknown/unknown, 300: unknown/unknown -/
#guard_msgs in
open Lean Elab Term Meta in
#eval show TermElabM Unit from do
  let ty ← elabTerm (← `(famSpace.Exec ())) none
  let str : Shown → String
    | .proved => "proved"
    | .unproved => "unproved"
    | .unknown => "unknown"
  withLocalDeclD `X ty fun X => do
    let mut out : Array String := #[]
    for d in [200, 254, 255, 256, 300] do
      let a ← apartAll 256 [(toExpr d, toExpr (d + 1))]
      let c ← cannotBuild 16 (← mkAppM ``Diag #[toExpr d, toExpr (d + 1), X])
      out := out.push s!"{d}: {str a}/{str c}"
    logInfo (", ".intercalate out.toList)

end GPUCore.Tests.LintIndex

end
