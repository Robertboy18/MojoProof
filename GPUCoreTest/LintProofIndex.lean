module

public import GPUCoreTest.Lint
import all GPUCoreTest.Lint

/-!
# R3 at an index that mentions a field only inside a proof

Regressions of rule R3 of GPUCore/Lint.lean for audit 121 H1, in a module of their own (R3 reads
the companions of a declaration's own module, and GPUCoreTest/Lint.lean is near its length
bound). Round 121's `injMVars` walked into proofs, so a constructor's field that an index mentions
only inside a proof counted as determined by it, and `carriesInductive` read the payload at the
one solution the unification picks. Each mutant below has `pack (b : Bool) (x : Pay b)` and an
index at which the unification solves `b := false` (through `qb`, the quotient map of
GPUCoreTest/Lint.lean, at which `qb true = qb false`), where `b` occurs injectively only inside
a proof:

1. `ExBox (qb false) ⟨false, trivial⟩`, the review's case: the second index is the proof
   `⟨b, trivial⟩ : ∃ _ : Bool, True` (the review's `p b`, written out in the constructor's type);
2. `SubBox (qb false, ⟨0, ⟨false, trivial⟩⟩)`: one index, a pair whose second component is a
   `Subtype` value whose proof field mentions `b`;
3. `PLiftBox (qb false) (PLift.up ⟨⟨false, trivial⟩, trivial⟩)`: a `PLift` of a conjunction whose
   first part is the existential.

In each, the proof at `true` is the proof at `false` (proof irrelevance), so the cast of `pack true
X` along `qb_true_eq` (`subIx_eq` for `SubBox`) is a box at the mutant's index that holds the
execution `X` (the theorems `exBox_cast`, `subBox_cast` and `pliftBox_cast`). At the base a16d315b,
`#lint_strata` accepted a denied clause's use beside each (scratch/s122/b/verify/H1-exin.lean,
H1-sub.lean and H1-plift.lean; logs/s122/b/verify-base4.log and verify-base3.log). The module also
imports GPUCoreTest/Lint.lean with `all` (in the private scope), so that its proofs unfold that
module's toy definitions (`earlyAt`, `ReadBeforeArrive`) as that module's own do. Now each binder
carries an execution and a proof (the field `Pay ?b` that no index determines has a metavariable:
fail closed), so none is a closed hang, and `uses_rba` is rejected. The controls: `DetExBox`, whose
first index is the Boolean itself beside the same proof, is read at `b := false` (the data index
determines `b`), as `OptBox (some false)` and `SuccPay 2` of GPUCoreTest/Lint.lean are (through
`some` and `Nat.succ`), and carries no execution.

Audit 122 H1 adds four mutants (4 to 7 in their section below) whose proof is stated at an
`@[irreducible]` alias of `Prop` or `Sort 0`, which `isProof` (default transparency) does not see
through; R3 now enters a constructor view, in `injMVars` and in `ctorClash`, only when the sort of
its type, in `whnf` at `.all`, is never zero (`isData`), so each of the four carries an execution
too, and `ctorClash` no longer separates two forms of one proof.

Mutant 8 (open item
7) is the first case of `ctorClash`'s type guard: two
constructors of different types, `true : Bool` and `(0 : Fin 2)`, at one index. The guard leaves
them undecided, so the constructor stays and the binder carries an execution.
-/

public section

namespace GPUCore.Tests.LintProofIndex

open GPUCore GPUCore.Tests.Lint GPUCore.Tests.Footprint

/-! ## The review's case: a proof index -/

/-- The review's box: `pack b x` holds a `Pay b` at the indices `qb b` and the proof
`⟨b, trivial⟩` that some Boolean exists. -/
inductive ExBox : QBool → (∃ _ : Bool, True) → Type where
  | pack (b : Bool) (x : Pay b) : ExBox (qb b) (⟨b, trivial⟩ : ∃ _ : Bool, True)

/-- The execution an `ExBox` holds: its field at `true`, none at `false`. -/
@[expose] def ExBox.get : {c : QBool} → {e : ∃ _ : Bool, True} → ExBox c e →
    Option (famSpace.Exec ())
  | _, _, .pack true x => some x
  | _, _, .pack false _ => none

/-- A cast of an `ExBox` along an equality of its first index holds the same execution. -/
theorem exBox_get_cast {c d : QBool} {e : ∃ _ : Bool, True} (h : c = d) (x : ExBox c e) :
    (cast (congrArg (ExBox · e) h) x).get = x.get := by
  subst h; rfl

/-- **The cast of `pack true X` is an `ExBox (qb false) ⟨false, trivial⟩`, and it holds `X`**
(`⟨true, trivial⟩` is `⟨false, trivial⟩` by proof irrelevance). -/
theorem exBox_cast (X : famSpace.Exec ()) :
    (cast (congrArg (ExBox · (⟨false, trivial⟩ : ∃ _ : Bool, True)) qb_true_eq)
      (ExBox.pack true X : ExBox (qb true) (⟨false, trivial⟩ : ∃ _ : Bool, True))).get = some X :=
  exBox_get_cast qb_true_eq (ExBox.pack true X)

/-- **Mutant.** `l_hangs_early 0` with an execution behind
`ExBox (qb false) ⟨false, trivial⟩`. -/
@[stratum L]
theorem l_ex_witness (X : ExBox (qb false) (⟨false, trivial⟩ : ∃ _ : Bool, True)) :
    Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_ex_witness`'s binder is inhabited** (one example), at `pack false 0`. -/
theorem exBox_inhabited : ∃ _ : ExBox (qb false) (⟨false, trivial⟩ : ∃ _ : Bool, True), True :=
  ⟨.pack false (0 : ℕ), trivial⟩

/-! ## A proof inside a data index -/

/-- The index type of `SubBox`: a `QBool` beside a natural number with a proof that some Boolean
exists. -/
abbrev SubIx : Type := QBool × {_n : ℕ // ∃ _ : Bool, True}

/-- The index of `SubBox.pack b`, `qb b` beside `0` with the proof `⟨b, trivial⟩`. -/
abbrev subIx (b : Bool) : SubIx := (qb b, ⟨0, ⟨b, trivial⟩⟩)

/-- `subIx true` and `subIx false` are equal: `qb_true_eq` in the first component, proof irrelevance
in the second. -/
theorem subIx_eq : subIx true = subIx false := by
  unfold subIx; rw [qb_true_eq]

/-- The box: `pack b x` holds a `Pay b` at the index `(qb b, ⟨0, ⟨b, trivial⟩⟩)`, written out in the
constructor's type. -/
inductive SubBox : SubIx → Type where
  | pack (b : Bool) (x : Pay b) : SubBox ((qb b, ⟨0, ⟨b, trivial⟩⟩) : SubIx)

/-- The execution a `SubBox` holds: its field at `true`, none at `false`. -/
@[expose] def SubBox.get : {i : SubIx} → SubBox i → Option (famSpace.Exec ())
  | _, .pack true x => some x
  | _, .pack false _ => none

/-- A cast of a `SubBox` along an equality of its index holds the same execution. -/
theorem subBox_get_cast {i j : SubIx} (h : i = j) (x : SubBox i) :
    (cast (congrArg SubBox h) x).get = x.get := by
  subst h; rfl

/-- **The cast of `pack true X` is a `SubBox (subIx false)`, and it holds `X`.** -/
theorem subBox_cast (X : famSpace.Exec ()) :
    (cast (congrArg SubBox subIx_eq) (SubBox.pack true X)).get = some X :=
  subBox_get_cast subIx_eq (SubBox.pack true X)

/-- **Mutant.** `l_hangs_early 0` with an execution behind
`SubBox (qb false, ⟨0, ⟨false, trivial⟩⟩)`. -/
@[stratum L]
theorem l_sub_witness (X : SubBox ((qb false, ⟨0, ⟨false, trivial⟩⟩) : SubIx)) :
    Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_sub_witness`'s binder is inhabited** (one example), at `pack false 0`. -/
theorem subBox_inhabited : ∃ _ : SubBox ((qb false, ⟨0, ⟨false, trivial⟩⟩) : SubIx), True :=
  ⟨.pack false (0 : ℕ), trivial⟩

/-! ## A proof under `PLift` and `And.intro` -/

/-- The lifted proof `⟨⟨b, trivial⟩, trivial⟩` that some Boolean exists, and `True`. -/
abbrev pl (b : Bool) : PLift ((∃ _ : Bool, True) ∧ True) := ⟨⟨⟨b, trivial⟩, trivial⟩⟩

/-- The box: `pack b x` holds a `Pay b` at the indices `qb b` and `pl b`, written out in the
constructor's type. -/
inductive PLiftBox : QBool → PLift ((∃ _ : Bool, True) ∧ True) → Type where
  | pack (b : Bool) (x : Pay b) :
      PLiftBox (qb b) (PLift.up (⟨⟨b, trivial⟩, trivial⟩ : (∃ _ : Bool, True) ∧ True))

/-- The execution a `PLiftBox` holds: its field at `true`, none at `false`. -/
@[expose] def PLiftBox.get : {c : QBool} → {e : PLift ((∃ _ : Bool, True) ∧ True)} → PLiftBox c e →
    Option (famSpace.Exec ())
  | _, _, .pack true x => some x
  | _, _, .pack false _ => none

/-- A cast of a `PLiftBox` along an equality of its first index holds the same execution. -/
theorem pliftBox_get_cast {c d : QBool} {e : PLift ((∃ _ : Bool, True) ∧ True)} (h : c = d)
    (x : PLiftBox c e) : (cast (congrArg (PLiftBox · e) h) x).get = x.get := by
  subst h; rfl

/-- **The cast of `pack true X` is a `PLiftBox (qb false) (pl false)`, and it holds `X`** (`pl true`
is `pl false` by proof irrelevance under `PLift.up`). -/
theorem pliftBox_cast (X : famSpace.Exec ()) :
    (cast (congrArg (PLiftBox · (pl false)) qb_true_eq)
      (PLiftBox.pack true X : PLiftBox (qb true) (pl false))).get = some X :=
  pliftBox_get_cast qb_true_eq (PLiftBox.pack true X)

/-- **Mutant.** `l_hangs_early 0` with an execution behind
`PLiftBox (qb false) (PLift.up ⟨⟨false, trivial⟩, trivial⟩)`. -/
@[stratum L]
theorem l_plift_witness
    (X : PLiftBox (qb false) (PLift.up (⟨⟨false, trivial⟩, trivial⟩ : (∃ _ : Bool, True) ∧ True))) :
    Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_plift_witness`'s binder is inhabited** (one example), at `pack false 0`. -/
theorem pliftBox_inhabited : ∃ _ : PLiftBox (qb false)
    (PLift.up (⟨⟨false, trivial⟩, trivial⟩ : (∃ _ : Bool, True) ∧ True)), True :=
  ⟨.pack false (0 : ℕ), trivial⟩

/-! ## The control: a data index beside the proof -/

/-- A box whose first index is the Boolean itself: `pack b x` holds a `Pay b` at `b` and
`⟨b, trivial⟩`, so every `DetExBox false ⟨false, trivial⟩` built by `pack` has `b = false` (the
first index is `b`), and holds a natural number. -/
inductive DetExBox : Bool → (∃ _ : Bool, True) → Type where
  | pack (b : Bool) (x : Pay b) : DetExBox b (⟨b, trivial⟩ : ∃ _ : Bool, True)

/-! ## Audit 122 H1: a proposition behind an `@[irreducible]` sort

Round 122's `injMVars` stopped where `isProof` saw a proof, and `isProof` reads the sort of a type
at the default transparency, while the walk normalizes at `.all`. Each box below states its proof
index at an alias of `Prop` that is made `@[irreducible]` after the declarations elaborate (the
`attribute` line at the end of this section), so `isProof` sees no proof there:

4. `IrrBox (qb false) (hideP false)`, the review's case: `U := Prop`, `P : U`, `hideP b : P` (the
   review's `hidden`, renamed beside Lean's deprecated `hidden`);
5. `NBox (qb false, ⟨0, hideR false⟩)`: the proof `hideR b : R`, `R : V`, `V := Sort 0`, in a
   `Subtype` value inside a pair index (`SubBox`'s shape);
6. `IBox (qb false) (Q.mk false)`: `inductive Q : U`, whose constructor application needs no
   unfolding, so a second `isProof` after `whnf` would not see the proof either;
7. `CBox True (hideP false)`: `pack : famSpace.Exec () → CBox (True ∧ True) (hideP true)`, whose
   unification with it fails at `True ∧ True`, and which `ctorClash` skipped on the clash of
   `Exists.intro true trivial` with `Exists.intro false trivial`, two forms of one proof.

At the base aeb271fd `#lint_strata` accepted a use of the denied clause beside each
(scratch/s123/b/verify/H1-irr.lean, H1-nest.lean, H1-ind.lean and H1-clash.lean;
logs/s123/b/verify-base.log). Each cast below holds the execution. -/

set_option linter.defProp false in
/-- An alias of `Prop`, made `@[irreducible]` at the end of this section. -/
@[expose] def U := Prop

/-- An alias of `Sort 0`, made `@[irreducible]` at the end of this section. -/
@[expose] def V := Sort 0

set_option linter.defProp false in
/-- The proposition that some Boolean exists, at the alias `U`. -/
@[expose] def P : U := ∃ _ : Bool, True

set_option linter.defProp false in
/-- The proof of `P` at the witness `b`. -/
def hideP (b : Bool) : P := ⟨b, trivial⟩

set_option linter.defProp false in
/-- The proposition that some Boolean exists, at the alias `V`. -/
@[expose] def R : V := ∃ _ : Bool, True

set_option linter.defProp false in
/-- The proof of `R` at the witness `b`. -/
def hideR (b : Bool) : R := ⟨b, trivial⟩

/-- A proposition declared at the alias `U`, with one constructor that takes a Boolean. -/
inductive Q : U where
  | mk (b : Bool) : Q

/-- The review's box: `pack b x` holds a `Pay b` at the indices `qb b` and `hideP b`. -/
inductive IrrBox : QBool → P → Type where
  | pack (b : Bool) (x : Pay b) : IrrBox (qb b) (hideP b)

/-- The execution an `IrrBox` holds: its field at `true`, none at `false`. -/
@[expose] def IrrBox.get : {c : QBool} → {e : P} → IrrBox c e → Option (famSpace.Exec ())
  | _, _, .pack true x => some x
  | _, _, .pack false _ => none

/-- **The cast of `pack true X` is an `IrrBox (qb false) (hideP false)`, and it holds `X`**
(`hideP true` is `hideP false` by proof irrelevance). -/
theorem irrBox_cast (X : famSpace.Exec ()) :
    (cast (congrArg (IrrBox · (hideP false)) qb_true_eq)
      (IrrBox.pack true X : IrrBox (qb true) (hideP false))).get = some X := by
  have h {c d : QBool} {e : P} (h : c = d) (x : IrrBox c e) :
      (cast (congrArg (IrrBox · e) h) x).get = x.get := by subst h; rfl
  exact h qb_true_eq (IrrBox.pack true X)

/-- **Mutant.** `l_hangs_early 0` with an execution behind
`IrrBox (qb false) (hideP false)`. -/
@[stratum L]
theorem l_irr_witness (X : IrrBox (qb false) (hideP false)) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_irr_witness`'s binder is inhabited** (one example), at `pack false 0`. -/
theorem irrBox_inhabited : ∃ _ : IrrBox (qb false) (hideP false), True :=
  ⟨.pack false (0 : ℕ), trivial⟩

/-- The index type of `NBox`: a `QBool` beside a natural number with a proof of `R`. -/
abbrev NIx : Type := QBool × {_n : ℕ // R}

/-- `(qb true, ⟨0, hideR true⟩)` and `(qb false, ⟨0, hideR false⟩)` are equal: `qb_true_eq` in the
first component, proof irrelevance in the second. -/
theorem nix_eq : ((qb true, ⟨0, hideR true⟩) : NIx) = (qb false, ⟨0, hideR false⟩) := by
  rw [qb_true_eq]

/-- The box: `pack b x` holds a `Pay b` at the index `(qb b, ⟨0, hideR b⟩)`. -/
inductive NBox : NIx → Type where
  | pack (b : Bool) (x : Pay b) : NBox ((qb b, ⟨0, hideR b⟩) : NIx)

/-- The execution an `NBox` holds: its field at `true`, none at `false`. -/
@[expose] def NBox.get : {i : NIx} → NBox i → Option (famSpace.Exec ())
  | _, .pack true x => some x
  | _, .pack false _ => none

/-- **The cast of `pack true X` is an `NBox (qb false, ⟨0, hideR false⟩)`, and it holds `X`.** -/
theorem nBox_cast (X : famSpace.Exec ()) :
    (cast (congrArg NBox nix_eq) (NBox.pack true X)).get = some X := by
  have h {i j : NIx} (h : i = j) (x : NBox i) : (cast (congrArg NBox h) x).get = x.get := by
    subst h; rfl
  exact h nix_eq (NBox.pack true X)

/-- **Mutant.** `l_hangs_early 0` with an execution behind
`NBox (qb false, ⟨0, hideR false⟩)`. -/
@[stratum L]
theorem l_nest_witness (X : NBox ((qb false, ⟨0, hideR false⟩) : NIx)) :
    Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_nest_witness`'s binder is inhabited** (one example), at `pack false 0`. -/
theorem nBox_inhabited : ∃ _ : NBox ((qb false, ⟨0, hideR false⟩) : NIx), True :=
  ⟨.pack false (0 : ℕ), trivial⟩

/-- The box: `pack b x` holds a `Pay b` at the indices `qb b` and `Q.mk b`. -/
inductive IBox : QBool → Q → Type where
  | pack (b : Bool) (x : Pay b) : IBox (qb b) (Q.mk b)

/-- The execution an `IBox` holds: its field at `true`, none at `false`. -/
@[expose] def IBox.get : {c : QBool} → {e : Q} → IBox c e → Option (famSpace.Exec ())
  | _, _, .pack true x => some x
  | _, _, .pack false _ => none

/-- **The cast of `pack true X` is an `IBox (qb false) (Q.mk false)`, and it holds `X`.** -/
theorem iBox_cast (X : famSpace.Exec ()) :
    (cast (congrArg (IBox · (Q.mk false)) qb_true_eq)
      (IBox.pack true X : IBox (qb true) (Q.mk false))).get = some X := by
  have h {c d : QBool} {e : Q} (h : c = d) (x : IBox c e) :
      (cast (congrArg (IBox · e) h) x).get = x.get := by subst h; rfl
  exact h qb_true_eq (IBox.pack true X)

/-- **Mutant.** `l_hangs_early 0` with an execution behind
`IBox (qb false) (Q.mk false)`. -/
@[stratum L]
theorem l_ind_witness (X : IBox (qb false) (Q.mk false)) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_ind_witness`'s binder is inhabited** (one example), at `pack false 0`. -/
theorem iBox_inhabited : ∃ _ : IBox (qb false) (Q.mk false), True :=
  ⟨.pack false (0 : ℕ), trivial⟩

/-- The box: `pack x` holds an execution at `True ∧ True` and `hideP true`, `nat n` a natural
number at `True` and `hideP false`. -/
inductive CBox : Prop → P → Type where
  | pack (x : famSpace.Exec ()) : CBox (True ∧ True) (hideP true)
  | nat (n : ℕ) : CBox True (hideP false)

/-- The execution a `CBox` holds: `pack`'s field, none for `nat`. -/
@[expose] def CBox.get : {c : Prop} → {e : P} → CBox c e → Option (famSpace.Exec ())
  | _, _, .pack x => some x
  | _, _, .nat _ => none

/-- **The cast of `pack X` is a `CBox True (hideP false)`, and it holds `X`** (`and_self` in the
first index, proof irrelevance in the second). -/
theorem cBox_cast (X : famSpace.Exec ()) :
    (cast (congrArg (CBox · (hideP false)) (and_self True))
      (CBox.pack X : CBox (True ∧ True) (hideP false))).get = some X := by
  have h {c d : Prop} {e : P} (h : c = d) (x : CBox c e) :
      (cast (congrArg (CBox · e) h) x).get = x.get := by subst h; rfl
  exact h (and_self True) (CBox.pack X)

/-- **Mutant.** `l_hangs_early 0` with an execution behind
`CBox True (hideP false)`. -/
@[stratum L]
theorem l_clash_witness (X : CBox True (hideP false)) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_clash_witness`'s binder is inhabited** (one example), at `nat 0`. -/
theorem cBox_inhabited : ∃ _ : CBox True (hideP false), True :=
  ⟨.nat 0, trivial⟩

attribute [irreducible] U V

/-! ## `ctorClash`'s type guard: constructors of different types at one index

`ctorClash` compares two terms only when their types are definitionally equal at `.all`: a clash
refutes the equality of the indices, and the casts compare them by `HEq`, which a clash of
constructors of different types does not refute (`HEq true (0 : Fin 2)` only needs
`Bool = Fin 2` and a cast that sends `true` to `0`, and Lean refutes neither). Mutant 8 is
`TBox (Fin 2) 0`, at which `pack : famSpace.Exec () → TBox Bool true` meets `Fin 2` and `0` with
`Bool` and `true`: both pairs are undecided (`Bool` and `Fin 2` are no constructors, and `true` and
`0` are of different types), so `pack` stays, and the binder carries an execution. Without the
guard the second pair would clash (both are data, and their `whnf` at `.all` are `Bool.true` and
`Fin.mk`), `pack` would be skipped, and `l_tg_witness` would be a companion of `uses_rba`
(scratch/s123/b/verify/tg.lean prints these parts at the base aeb271fd and at the fix). -/

/-- The box over a type and a value of it: `pack x` holds an execution at `Bool` and `true`,
`empty` nothing at `Fin 2` and `0`. -/
inductive TBox : (α : Type) → α → Type where
  | pack (x : famSpace.Exec ()) : TBox Bool true
  | empty : TBox (Fin 2) 0

/-- **Mutant 8 (open item
7).** `l_hangs_early 0` with a binder `TBox (Fin 2) 0`. -/
@[stratum L]
theorem l_tg_witness (X : TBox (Fin 2) 0) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_tg_witness`'s binder is inhabited** (one example), at `empty`. -/
theorem tBox_inhabited : ∃ _ : TBox (Fin 2) 0, True :=
  ⟨.empty, trivial⟩

/-! ## The verdicts -/

-- Audit 121 H1: `takesNoPremise`, `takesNoWitness` and `establishesHangAt` at `ReadBeforeArrive`.
-- The three mutants take a witness and a premise (the field `Pay ?b`, which no index determines,
-- has a metavariable: fail closed), so none is R3's third kind.
/-- info: [(false, false, false), (false, false, false), (false, false, false)] -/
#guard_msgs in
#eval show Lean.Meta.MetaM (List (Bool × Bool × Bool)) from
  [``l_ex_witness, ``l_sub_witness, ``l_plift_witness].mapM fun n => do
    let t := (← Lean.getConstInfo n).type
    return (← takesNoPremise t, ← takesNoWitness t, ← establishesHangAt ``ReadBeforeArrive n 4)

-- Audit 121 H1: an execution in the three mutants' binder types (the field is undetermined) and in
-- `DetExBox true ⟨true, trivial⟩` (determined at `true`), none in
-- `DetExBox false ⟨false, trivial⟩`, `OptBox (some false)` or `SuccPay 2` (determined at `false`
-- and `1` through data constructors).
/-- info: [true, true, true, true, false, false, false] -/
#guard_msgs in
open Lean Elab Term in
#eval show TermElabM (List Bool) from do
  let ws ← [← `(term| ExBox (qb false) (⟨false, trivial⟩ : ∃ _ : Bool, True)),
    ← `(term| SubBox ((qb false, ⟨0, ⟨false, trivial⟩⟩) : SubIx)),
    ← `(term| PLiftBox (qb false)
      (PLift.up (⟨⟨false, trivial⟩, trivial⟩ : (∃ _ : Bool, True) ∧ True))),
    ← `(term| DetExBox true (⟨true, trivial⟩ : ∃ _ : Bool, True)),
    ← `(term| DetExBox false (⟨false, trivial⟩ : ∃ _ : Bool, True)),
    ← `(term| OptBox (some false)), ← `(term| SuccPay 2)].mapM fun s => do
    instantiateMVars (← elabType s)
  let w : Expr → MetaM Bool := fun e => return e.getAppFn.constName?.any hangWitnessTypes.contains
  ws.mapM fun t => carries w 4 t

-- Audit 122 H1: at the irreducible aliases `isProof` sees no proof in `hideP false`, `hideR false`
-- and `Q.mk false`, and `isData` (the sort at `.all`) sees no datum; `0`, `qb false` and
-- `(⟨0, trivial⟩ : {_n : ℕ // True})` are data.
/-- info: [(false, false), (false, false), (false, false), (false, true), (false, true), (false, true)] -/
#guard_msgs in
open Lean Elab Term in
#eval show TermElabM (List (Bool × Bool)) from do
  let es ← [← `(term| hideP false), ← `(term| hideR false), ← `(term| Q.mk false),
    ← `(term| (0 : ℕ)), ← `(term| qb false), ← `(term| (⟨0, trivial⟩ : {_n : ℕ // True}))].mapM
    fun s => do instantiateMVars (← elabTerm s none)
  es.mapM fun e => do return (← Meta.isProof e, ← isData e)

-- Audit 122 H1: at a universe variable `u`, a local `a : α` with `α : Sort u` is no datum (a proof
-- at `u = 0`), and `PLift.up a : PLift α : Type u` is one.
/-- info: (false, true) -/
#guard_msgs in
open Lean Meta in
#eval show MetaM (Bool × Bool) from do
  let u := mkLevelParam `u
  withLocalDeclD `α (mkSort u) fun α => withLocalDeclD `a α fun a => do
    return (← isData a, ← isData (mkApp2 (mkConst ``PLift.up [u]) α a))

-- Audit 122 H1: `hideP true` and `hideP false` no longer clash (one proof), `true` and `false`
-- still do.
/-- info: (false, true) -/
#guard_msgs in
open Lean in
#eval show Meta.MetaM (Bool × Bool) from do
  return (← ctorClash 8 (mkApp (mkConst ``hideP) (mkConst ``Bool.true))
      (mkApp (mkConst ``hideP) (mkConst ``Bool.false)),
    ← ctorClash 8 (mkConst ``Bool.true) (mkConst ``Bool.false))

-- `ctorClash 8 true (0 : Fin 2)`: undecided; the guard's `isDefEq` of `Bool` and `Fin 2` at `.all`
-- fails; both terms are data; their `whnf` at `.all` are the constructors `Bool.true` and `Fin.mk`.
/-- info: (false, false, true, true, some `Bool.true, some `Fin.mk) -/
#guard_msgs in
open Lean Meta Elab Term in
#eval show TermElabM (Bool × Bool × Bool × Bool × Option Name × Option Name) from do
  let a ← instantiateMVars (← elabTerm (← `(term| true)) none)
  let b ← instantiateMVars (← elabTerm (← `(term| (0 : Fin 2))) none)
  let ty ← withNewMCtxDepth (withTransparency .all (isDefEq (← inferType a) (← inferType b)))
  return (← ctorClash 8 a b, ty, ← isData a, ← isData b,
    (← withTransparency .all (whnf a)).getAppFn.constName?,
    (← withTransparency .all (whnf b)).getAppFn.constName?)

-- Audit 122 H1: the four mutants' binders carry an execution (the field `Pay ?b`, which no index
-- determines, has a metavariable; `CBox`'s `pack` is undecided, and its field is an execution);
-- so does mutant 8's (`TBox`'s `pack` is undecided).
/-- info: [(false, false, false), (false, false, false), (false, false, false), (true, false, false), (true, false, false)] -/
#guard_msgs in
#eval show Lean.Meta.MetaM (List (Bool × Bool × Bool)) from
  [``l_irr_witness, ``l_nest_witness, ``l_ind_witness, ``l_clash_witness,
    ``l_tg_witness].mapM fun n => do
    let t := (← Lean.getConstInfo n).type
    return (← takesNoPremise t, ← takesNoWitness t, ← establishesHangAt ``ReadBeforeArrive n 4)

/-- A declaration that uses the denied toy clause `ReadBeforeArrive`: none of this module's eight
mutants is its companion, so R3 rejects it (at the base a16d315b each of the first three was one,
and at the base aeb271fd each of mutants 4 to 7; mutant 8 was none at aeb271fd either). -/
@[stratum E]
theorem uses_rba (X : ToyExec) (h : ReadBeforeArrive X) : X.read < X.arrive := h

/--
error: R3: GPUCore.Tests.LintProofIndex.uses_rba reaches the denied clause GPUCore.Tests.Lint.ReadBeforeArrive, and its module GPUCoreTest.LintProofIndex has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
-/
#guard_msgs in
#lint_strata uses_rba

end GPUCore.Tests.LintProofIndex

end
