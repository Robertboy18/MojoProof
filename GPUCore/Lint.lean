module

public import GPUCore.Progress
public meta import GPUCore.LintWalk
public meta import GPUCore.LintJointly
public meta import GPUCore.LintLimits
public meta import GPUCore.Footprint
public meta import GPUCore.Evidence
public meta import Lean.Elab.Command

/-!
# The strata linter

REDESIGN.md section 2's linter rules, on the footprint walk of GPUCore/Footprint.lean.

* `@[stratum U]`, `@[stratum L]` and `@[stratum E]` put a declaration in a stratum (REDESIGN.md
  1.1): U, unconditional; L, liveness; E, evidence.
* `@[resource_safety]` marks a clause of kind `"res"` as a finite resource-safety rule or a
  stated release condition of a blocking instruction, which U may use (R1).
* `@[stated_text]` advertises a declaration as resting on stated text (R5).
* `#lint_strata n₁ … nₙ` checks the named declarations; `#lint_strata` alone checks every
  declaration of the current module with a stratum or `@[stated_text]`. Each violation is an
  error; with none, it prints `lint_strata: N declarations, no violation`.
* `#lint_release p₁ … pₙ` is the release-wide check (`lintRelease`). Its scope is every
  declaration of every module in the import cone of GPUCore/Footprint.lean, the module that
  defines `@[clause]` (`releaseCone`; only those modules can reach a clause), whose name starts
  with one of the prefixes `pᵢ` (every module of the cone when none is given). It checks every
  tagged declaration by rules R1-R7, and every untagged released theorem (`isReleasedTheorem`:
  every exported theorem, with or without declaration ranges, whatever its name) whose
  footprint holds a clause by R2, and rejects it as unclassified (such a theorem needs a stratum
  or `@[stated_text]`) unless Lean marks it as generated for a declaration `p`
  (`generatedFor?`) or it is spelled as abstracted out of `p` (`abstractedFor?`,
  audit 94 F3), and `p` is not private, has a stratum or `@[stated_text]`, and reaches every
  clause the theorem reaches. Audit 95 F4: no mark of either kind is out of a command's reach,
  so a theorem is waived only where `p` is checked itself.
* The attributes `stratum`, `resource_safety` and `stated_text` may be attached only in the
  module that declares the declaration (`requireLocal`), as `clause` and `liveness_only`.

The rules, as this file reads them (`lintDecl`):

* **R1.** The footprint of a `@[stratum U]` declaration holds no liveness-only declaration
  (`@[liveness_only]`: progress models and their parts, the liveness-UB view and `LivenessUB`,
  and any clause so tagged, such as a memory-fairness clause of kind `"mem"`), no clause with an
  entry of kind `"prog"` (progress and availability premises, HOST-CFP among them), and no
  clause with an entry of kind `"res"` unless the clause is `@[resource_safety]` and has a stated
  entry or one stated by example. A resource-availability clause (eventual availability,
  admission, occupancy, RES-EXT) is of kind `"res"` without `@[resource_safety]`. A clause of
  kind `"env"`, an environment premise of a library contract such as ENV-DOMAIN0, is allowed
  (REDESIGN.md 2 R1 bans progress and availability assumptions only). The footprint holds no
  memory-fairness law `Law.memFair` (REDESIGN.md 4.1: liveness only, never in U): it is a
  sentinel of the walk (GPUCore/Footprint.lean), recorded wherever a type or value reached
  mentions it, so a helper definition that names it is caught too, while a definition by cases
  on `Law` is not, since only the matcher's type names the constructor. A clause's derived entries
  are read through their ancestors (`clauseAncestors`): the clause is rejected when
  an ancestor is of kind `"prog"`, when an ancestor is the entry of a liveness-only clause (such
  as a memory-fairness clause), and when an ancestor is of kind `"res"` unless the clause is
  `@[resource_safety]` and the ancestor is stated, stated by example, or derived (its own
  ancestors are read too). A reading: an ancestor of kind `"mem"` is allowed, as a clause of kind
  `"mem"` is, unless a liveness-only clause holds it; REDESIGN.md 2 R1 bans memory fairness, not
  memory-model clauses.
* **R2.** The footprint of every checked declaration holds no clause with a stale, challenged,
  contradicted or retracted entry, and no clause with a derived entry one of whose ancestors
  (`clauseAncestors`) has such a status.
* **R3.** For every clause with a denied entry in the footprint of a checked declaration, the
  declaration's module has a companion of it, a `@[stratum L]` declaration with no R6 violation
  whose statement concludes with `Hangs` or `HangsAtTops`, or a separation (below), whose footprint
  holds the clause and that establishes a hang at it (`companions`); so
  does every clause with a derived entry one of whose ancestors is denied.
  Audit 107 H4: an E copy of a hang, or an L hang that R6 rejects, discharged R3; a hang claim is
  release evidence only in stratum L and only where R6 accepts it. Audit 108 H4: a transfer
  `HangsAtTops F Sp PM → HangsAtTops F Sp PM`, and a hang that mentioned the clause only in an
  unused implication, counted. A companion now establishes a hang at the clause
  (`establishesHangAt`): it is independently established, taking no supplied hang, and it is for
  the clause, taking a premise that asserts the clause of a launch or execution it takes
  (`introducesHangAt`, as `launchOrder_countermodel` does), or taking no premise, with a statement
  that reads the clause (`closedHangAt`, as GPUCoreTest/FootprintToys.lean's `launch_order_hangs`
  does), or it takes no premise and is proved by applying such a declaration. Audit 109 H3: a
  premise `ReadBeforeArrive X ∧ H`, with `H` a hang, was no supplied hang, since only the head of a
  premise was read, and `ReadBeforeArrive X ∧ False` asserted the clause, so the companion of a
  hang that does not exist counted. Now no binder makes a hang claim anywhere (`claimsHang`: under
  any connective, structure or definition), every premise of an introduction rule is about its
  witnesses alone (`aboutWitnesses`), and a proof that applies a companion counts only when it
  takes no premise, so that the companion's premises are discharged; a premise that no witness
  meets, such as `X ≠ X`, is a residual (STATE D75). A reading, printed in every R3 message:
  REDESIGN.md 2's R3 names a `Fails` companion too, but REDESIGN.md defines no `Fails` (it appears
  only in R3), so only `Hangs` and `HangsAtTops` count. Reading `Fails` as some predicate, a
  fault or a failed postcondition, would add a companion that the design does not state.
  Audit GPU-15: an introduction rule whose premises supply every component of its hang at an
  execution (`X.Maximal`, `PM.Fair X`, `¬ S.complete X` and `¬ S.killed X`), so that its proof
  projects the hang and uses the clause nowhere, counted, though its caller supplies the whole
  hang. Such a rule (`receivesHang`, which fails closed) now counts only where a declaration that
  takes no premise applies it (the third kind), which supplies the hang at a concrete execution.
  A fourth kind replaces it as `GPUCore/ProgressModels.lean`'s companion: a separation
  (`separatesAt`), a `@[stratum E]` or `@[stratum L]` statement `Hangs Sem Sp PM ∧ ¬ M.Fair X`
  that asserts the clause of its witnesses and takes neither a hang nor a premise that reaches
  `M`, a progress model that reads the clause, as `launchOrder_separates` does. It establishes
  the clause's part in the hang: under `PM` the execution hangs, and the progress model that
  guarantees the clause excludes it. `launchOrder_countermodel` is still linted and accepted, but
  it is no longer a companion. B162's reading of the third kind is unchanged.
  Audit 110 H1: an introduction rule counted by itself unless it received its hang, so
  `(h : ReadBeforeArrive X ∧ X ≠ X) : Hangs …` over a specification with no hang counted. An
  introduction rule is conditional, so it now counts only as the declaration a proof applies that
  takes no premise and no launch or execution (`takesNoWitness`), which discharges its premises at
  a witness it builds, as `l_hangs_early` applies `l_hangs_early_of` (GPUCoreTest/Lint.lean).
  Audit 112 H1: `Hangs` is an existential, so a separation whose premises gave the hang at one
  execution `Y` and the unfairness at another, `X`, counted. A separation now takes premises that
  supply every condition of the hang at `X` (`suppliesHangAt`), so `X` is one execution that hangs
  under `PM` and that `M` excludes. Audit 114 H3: the premises of a separation were not checked
  to be satisfiable together (STATE D75), so a separation that also took `hbad : X ≠ X` counted.
  A separation now counts only when its premises are certified satisfiable
  (`premisesCertified`): a theorem of the current module or of one that imports the separation's
  states their existential closure `∃ x₁ … xₖ, P₁ ∧ … ∧ Pₙ` (its binders that are no
  propositions, then its premises, in order; `premiseClosure`) with no axiom but Lean's three,
  so some execution, launch and observations meet every premise, and the separation's hang and
  unfairness hold there (`launchOrder_separates`'s is GPUCoreTest/LaunchOrderSat.lean's
  `launchOrder_separates_premises`, at the toy machine of GPUCoreTest/ProgressModels.lean). A
  reading: a conclusion that states the hang and the unfairness in one existential is not read,
  so no such companion counts.
  Audit 115 H4: a closed hang counted by its statement alone, so
  `{Sem : {n : ℕ // n < 0} → Semantics famSpace} (O : CudaObs famSpace) (z : {n : ℕ // n < 0}) :
  Hangs (Sem z) noSpec (launchOrder O)`, which holds vacuously over a specification that admits no
  launch, counted. A closed hang, and a declaration of the third kind, now count only when their
  binders are certified inhabited (`premisesCertified`: no binder, a `Nonempty` instance of each
  binder in turn, `instancesInstantiate`, or a certificate of their closure), so the statement
  holds at an instance of its binders, where `Hangs`, like `HangCert`, gives a launch that the
  specification admits and an execution of it that hangs. B174: the premise and witness readers
  read a binder's type as written, so a premise `PLift q` and a witness `Unit → S.Exec L` were
  neither; both now read what a binder carries (`carries`: under any arity, at its unfoldings and
  in the fields of a structure, failing closed). Audit 115 M3: the certificate search read only
  the modules that import the separation's and only a statement that is an existential as written,
  so a module importing a separation and its certificate's module, which does not import the
  separation's, saw no certificate, and a certificate stated through an `abbrev` was none; it now
  reads every module and unfolds a candidate's head before the shape test (`statesExists`).
  B185: an `@[irreducible]` head was not unfolded, so a certificate stated through one was none;
  `statesExists` now unfolds one at `.all` transparency. B185's rest: the existential
  reached was matched against the closure at the ambient transparency only, so a premise stated
  through an `@[irreducible]` definition below its head was not read; a failed match is now tried
  again at `.all` transparency. Audit 123 M8: `takesNoPremise`, `introducesHangAt`,
  `receivesHang` and `separatesAt` read a binder as a premise only when `isProp` held of its type,
  at the default transparency, so at an `@[irreducible]` alias of `Prop` a premise was none; a
  binder is now a premise unless it is data (`isData`), fail closed.
  Audit 116 M2: `carries` read only structures, so a witness `S.Exec L ⊕ S.Exec L` was none; it
  now reads every constructor of every inductive type, each once, to `4` levels of fields, and an
  inductive type with a field at the bound carries (fail closed). Audit 117 M2: `carries` read a
  constructor's fields at the type's parameters only, so a witness `Box (S.Exec L)`, through
  `pack {α} : α → Box α`, was none, and `Tag 1` carried the execution of `exec`, whose type is
  `Tag 0`; a constructor now counts only when its result type unifies with the binder's type, its
  fields read at the unification, and an undecided unification carries (fail closed). Audit 117
  M3: `carries` tested `8` unfoldings and then `whnf`, so a witness behind nine definitions was
  none; it now tests every step, to `1024` steps, past which it carries (fail closed).
  Audit 118 H2: `carries` took a failed unification with a type of closed indices for an
  impossible constructor, so `Box true` with `pack (b : Bool) (x : S.Exec L) : Box (flipB b)`, at
  `flipB` defined by cases, was none, and a stuck type, as `Pay ?b` with `Pay` defined by cases, had
  no constructor and was none; a constructor is now skipped only when it provably produces no
  value of the type (`cannotProduce`), and a stuck definition, matcher or recursor carries (fail
  closed). Audit 119 H1: `cannotProduce` still took a failed unification at indices that are all
  closed terms for a proof, so `Box True` with `pack : S.Exec L → Box (True ∧ True)`, whose indices
  `propext` equates, was none; a constructor is now skipped only on positive evidence, a clash of
  constructors or literals at an index of one type (`ctorClash`), and an undecided one carries
  when a field's type has a metavariable the unification left unsolved or carries.
  B188: `ctorClash` had no evidence at propositions, so `Box False` with `pack : S.Exec L → Box
  (True ∧ True)` carried, though no value of it exists; propositions that decide to different
  booleans (`decideProp?`) now clash.
  Audit 120 H1: `carries` read a constructor's fields at the one solution a successful
  unification picks, so `Box (q false)` with `pack (b : Bool) (x : Pay b) : Box (q b)`, at a
  quotient map `q` that equates `true` and `false`, was read at `b := false` only and was none,
  though the cast of `pack true x` is a `Box (q false)` that holds `x`; a field is now read at the
  solution only when the index determines it (`injMVars`), and otherwise as at an undecided
  unification.
  Audit 121 H1: `injMVars` read the fields of proofs as determined, so `Box (q false) (p false)`
  with `pack (b : Bool) (x : Pay b) : Box (q b) (p b)` and `p b := ⟨b, trivial⟩ : ∃ _ : Bool,
  True` was read at `b := false`, through `Exists.intro`, and was none, though `p true` and `p
  false` are one proof and the cast of `pack true x` is a `Box (q false) (p false)` that holds
  `x`; the walk now stops at every proof (`isProof`), at every level.
  Audit 122 H1: `isProof` reads the sort at the default transparency while the walk normalizes at
  `.all`, so with `U := Prop` irreducible, a proof index `hideP b : P`, `P : U`, was entered at
  `Exists.intro b trivial` and determined `b`, and `ctorClash` took two such proofs for different;
  the walk and `ctorClash` now enter a constructor view only on positive evidence that it is no
  proof (`isData`: the sort of its type, in `whnf` at `.all`, is never zero), fail closed.
  Audit 116 M3: the shape test stopped after `8` unfoldings, so a certificate behind nine
  definitions was none; it now ends at `whnf`, the reduction of `isDefEq`, so a certificate behind
  any number counts.
* **R4.** Every measured entry of a clause in the footprint, and every measured ancestor of its
  derived entries, cites its experiment: every field of the `Experiment` is
  nonempty. Every numeric clause in the footprint (one with an entry of kind `"num"`, or with a
  derived entry one of whose ancestors is of kind `"num"`) carries a full `OpKey` (REDESIGN.md
  7.2): its type or value names an operation key,
  a constant of type `GPUCore.Num.OpKey` or a literal, and every key it names gives the ISA, the
  operation, the shape and types, and the target as nonempty string literals (`readKeys`).
* **R5.** Every clause in the footprint of a `@[stated_text]` declaration has a stated, example or
  derived entry, and no reading or denied entry, and every ancestor of its derived entries is
  stated, stated by example, or derived (REDESIGN.md 2 R5: stated clauses, clauses stated by
  example, and their derivations). A derived entry, of the clause or among the ancestors, is a
  derivation only when its proof is the full name of a theorem whose statement is a positive
  implication at matching arguments (`derivationGap`): under its binders, its conclusion is a
  clause that holds the entry applied to distinct variables of the statement; every binder that
  is data (`isData`: data, a type or an instance) is one of those variables, a parameter of the
  clause; and every other binder, a hypothesis, is, for each premise and for
  nothing else, a clause that holds the premise applied to the same arguments. So R5 accepts
  exactly the theorems `∀ x₁ … xₙ, P₁ x₁ … xₙ → … → Pₘ x₁ … xₙ → C x₁ … xₙ`, the binders in any
  order, each `Pᵢ` a clause of a premise and every premise met, and rejects any other binder.
  Audit GPU-16: the proof was a string the linter discarded, so any clause could be called derived
  from stated text. Audit 103 F3: round 103 looked for the clauses anywhere in the conclusion and
  the hypotheses, so a refutation of the clause from its premise passed. Audit 104 F1: round 104
  skipped every binder that is not a proposition, so `(n : Nat) (z : Empty) (h : StatedClause n)
  : BogusClause n := Empty.elim z` passed, and so did an instance binder `[Inhabited Empty]`.
  Audit 123 M8: a binder was a parameter unless `isProp` held of its type, at the
  default transparency, so with `U := Prop` made `@[irreducible]`, a hypothesis `h : F`,
  `F : U := False`, was a parameter and a vacuous derivation passed; a binder is now a parameter
  only when it is data (fail closed).
  The proofs compose: a hypothesis for a premise that is itself derived is the clause that the
  premise's proof concludes with (`provenHolder`), so the holder a proof establishes is the one the
  next proof assumes. Audit 105 H6: an entry may have two holders, and R5 accepted any holder in a
  premise and any as an ancestor proof's conclusion, so `D₀ n := n = 0` derived from the stated
  `n = 0` and a next proof from the other holder `D₁ n := n = 1` passed. Audit 106 H5: R5 then
  compared only the name of the clause, so a proof of `Mid.{0} n` composed with a next proof from
  `Mid.{1} n`, where `Mid.{u} n := ∀ α : Sort u, Subsingleton α` holds at `0` and fails at `1`;
  the hypothesis is now the proposition that the premise's proof concludes with, its universe
  levels and binders instantiated, at reducible transparency (`concludesWith`), and a composition
  that cannot be confirmed so is rejected. Audit 107 H3: the final use was checked by name, so
  `(h : UnivMid.{1} n) : UnivMid.{1} n` passed, though `UnivMid` is derived at `UnivMid.{0} n`;
  now each use of a clause with a derived and no stated or example entry, in the declaration and
  in each constant it reaches at the levels and arguments of the use, is the
  conclusion of a derived entry's proof, at as many arguments, fresh levels and binders and
  reducible transparency (`useGaps`), and an unconfirmed use, an unread constant and a clause
  with no use found are rejected. Audit 108 H3: round 108 did not walk a clause's body, so a
  use of `UnivMid.{1} n` inside a tagged wrapper went unchecked once `UnivMid.{0} n` was used
  elsewhere; each occurrence is now checked at its own levels and arguments, through clause bodies
  too (`walkUseConst`). Audit 109 M2: a definition's value was walked only once applied to the
  arguments of the use (`Expr.beta`), which drops the annotations of the binders they consume, so
  `fun (_ : D (UnivMid.{1} 0)) => UnivMid.{0} 0` applied to `n` hid the use at `1` once the body's
  use at `0` marked `UnivMid` used; those annotations are walked too, at the arguments they
  consume. B146: a clause parameter of an empty type made a derivation hold vacuously, so
  `(z : Empty) (_ : StatedE z) : BogusE z`, `BogusE z` being `False`, passed; a binder of the proof
  whose type is provably empty (`provablyEmpty`: instance search finds `IsEmpty` of it, or simp
  rewrites `Nonempty` of it to `False`) is rejected; round 116 added simp, so a subtype such as
  `{n : ℕ // n < 0}`, which has no `IsEmpty` instance, is rejected too. The check stays syntactic
  (STATE D75): a clause is read as the theorem states it, not through a definition, and a parameter
  whose type is empty but neither instance search nor simp shows it is still accepted.
* **R6.** The statement of a `@[stratum L]` declaration concludes with `Terminates`,
  `TerminatesOrKilled`, `Hangs`, `HangsAtTops` or `NoLivenessUB`, which use only the
  extension-free `Fair` and `Maximal` of REDESIGN.md 6.1. A hang over the PTX 9.5 contract
  `PTX95` or `PTX95Raw` is stated as `HangsAtTops Sem Sp PM` (GPUCore/PTX95.lean): one launch and
  one execution, a `HangCert`, that hang at every member of `PTXOptions.tops` (4.6 and 6.4: one
  witness checked at every top). So a `@[stratum L]` statement concluding with `Hangs` whose
  conclusion names `PTX95` or `PTX95Raw` is rejected (`hangsOverPTX`), and one concluding with
  `HangsAtTops` takes the contract in its family `fun o => ...` at that family's option `o` and
  at no other (`familyOffTops`). Audit GPU-08: the hang at one option passed. Audit 103 F4:
  round 103 accepted a membership premise that named `o` and `PTXOptions.tops`, so
  `o ∈ PTXOptions.tops ∩ ∅` passed; and even `∀ o ∈ PTXOptions.tops, Hangs (Ax (PTX95 P obs o)
  N) Sp PM` lets each option have its own witness, since `Hangs` is existential. The semantics of
  a `Hangs` and the family of a `HangsAtTops` are unfolded at their head, delta and then beta
  (`unfoldHeadUntil`), and the family's body at its head again until it is `Ax C N` or `Hw C N`,
  and `C` at its head until it is a contract of `ptxContracts`, whose option is the one checked
  (`governingOption`; audit 105 H7: round 105 read the option of any application of a contract of
  `ptxContracts` in the body, so `fun o => ignoreContract (PTX95 P O o)` passed, though
  `ignoreContract` discards its contract and returns the semantics of a contract at one option); a
  `HangsAtTops` family whose contract cannot be read so is rejected, since its options cannot be
  inspected (a named constant-option family passed), and a `Hangs` whose semantics
  is determined so by a contract of `ptxContracts` counts as a hang over PTX 9.5. R6 fails closed
  on `Hangs` too (round 106 read a semantics it could not inspect as no hang over
  PTX 9.5, so `Ax C N` rebuilt as `⟨(Ax C N).execs, (Ax C N).Race, (Ax C N).rule⟩` passed at one
  option): a `Hangs` over an execution space that may be the PTX execution space `ptxSpace P O`
  (`mayBePTXSpace`, by unification at default transparency) whose contract is not read so is
  rejected (`hangUnread`); a `Hangs` over another space passes this check, since a PTX 9.5
  contract is over the PTX space (a residual: a semantics of another space that a definition
  builds from a PTX 9.5 contract, out of `namesPTX`'s reach, is not read). A
  `@[stratum L]` statement concluding with `Hangs` or `HangsAtTops` is evidence of a hang only
  when it assumes nothing beyond its parameters, or only one of three named kinds
  (`hangEvidenceGaps`; audit 104 F2: `(h : False) : HangsAtTops …` passed). Every binder whose
  type is not a proposition (a parameter: every binder but one whose type `isProp` shows a
  proposition) is a parameter its conclusion uses, or a witness, a launch or an execution that the
  conclusion does not use (`hangWitnessTypes`). Every binder whose type may be a proposition (a
  hypothesis: every binder but one that `isData` shows data, at `.all`; audit 123 M8: round 123
  asked `isProp`, at the default transparency, so a hypothesis at an `@[irreducible]` alias of
  `Prop` was a parameter) is a supplied hang (its type concludes with `Hangs` or `HangsAtTops`),
  a proposition about the witnesses alone (`aboutWitnesses`, as the premises of the introduction
  rule `launchOrder_countermodel` are; audit 109 H3: any type that mentions a witness passed, so
  `False ∧ X = X` did over a space other than the PTX one),
  or, in a statement that takes a supplied hang, a premise of `hangSidePremises`
  (`Contract.SurvivorsRaw`, as the transfer `Hangs.hw` takes). Each kind gives a hang only where
  the hang or the witness is supplied, and a closed hang statement is checked where it is stated.
  Audit 107 H4: `(X : (ptxSpace P O).Exec L) (h : False ∧ X = X) : HangsAtTops …` passed as a
  property of a witness. A hang over the PTX execution space or a PTX 9.5 contract
  (`hangClaimOverPTX`) takes no witness, since its `HangsAtTops` certificate states them: there
  only a supplied hang and, with one, a premise of `hangSidePremises` are accepted, over every
  other space witnesses and their properties too (`launchOrder_countermodel`, over its own `S`).
  The
  check stays syntactic (STATE D75): only heads are unfolded, so a family whose body names a
  contract only under another definition is rejected as not inspectable, a contract under a
  definition in a body that names another one is not read, whether a property of a witness can
  hold is not decided (so `(X : S.Exec L) (h : X ≠ X)` passes), and a parameter whose type is
  empty but not provably empty (`provablyEmpty`: neither instance search nor simp shows it) is not
  rejected. B147: a parameter of an empty type that the
  conclusion uses made a hang statement hold vacuously, so
  `(z : Empty) : Hangs (Sem z) Sp (launchOrder O)` passed and was R3's companion of
  `LaunchOrderGuaranteed`; a binder whose type is provably empty (`provablyEmpty`) is now
  rejected, and no separation takes one.
* **R7.** A declaration whose statement reaches `NoLivenessUB` (a sentinel of the walk: the
  statement, or a definition it uses, mentions it) is `@[stratum L]`; since `NoLivenessUB`
  takes the progress model, such a statement names it. Audit GPU-07: the other half, the
  applicability premise of a hardware statement over a contract whose UB voids the whole input
  (4.1), and the `NoLivenessUB` companion of an L one, were not checked. Now R7 classifies
  the claims of a conclusion (`ruleR7Hw`): `Unconditional`, `Terminates`, `TerminatesOrKilled`
  and `NoLivenessUB` (`hwShapes`), each read through definitions at its head and through
  conjunctions, over hardware admission `Hw C N` (its semantics unfolded at its head). The
  contract's UB scope is read by reducing `C.ubScope` (`ubPerInput?`). Unless it is
  `.perExecution`, so also where R7 cannot decide it (a contract that is a variable, or a
  definition whose body is not exposed), the statement takes the applicability premise
  `∀ L ∈ Sp.admits, C.Applies L`, or, for `C` that unfolds to `C₀.raw N₀`, the raw U statement
  `Unconditional (Ax C₀ N₀) Sp` that discharges it (`Unconditional.applies_raw`). A statement
  that takes a progress model, or any one in `@[stratum L]`, takes a `NoLivenessUB` premise over
  `Ax C N` or `Hw C N` at the same specification and progress model. Audit 112 M1: a semantics
  that does not unfold at its head to `Ax` or `Hw` was read only when it named `Hw`, so one stated
  through a helper, `⟨hardwareExecs C N, C.Race, N⟩` with `hardwareExecs C N := (Hw C N).execs`,
  passed as no hardware statement. A semantics that reaches `Hw` through any definition
  (`reachesHw`) is now read up to definitional equality as `Hw C N` or `Ax C N`
  (`semOfContract?`, also for the semantics of a `NoLivenessUB` companion), and rejected when it is
  neither. So `Unconditional.hw` passes by its premise
  `hap`, `Unconditional.hw_raw` by its raw U statement, and the hangs `Hangs.hw` and
  `Hangs.hw_raw` are no claims of these shapes: a hang is a countermodel, which needs no
  applicability (4.1). A residual (STATE D75): R7 reads premises and claims syntactically, so a
  premise that implies applicability in another form, or a claim under another connective, is
  not read; and an untagged theorem is not checked by R7.
-/

public meta section

namespace GPUCore

open Lean Meta Elab Command

/-- The strata (REDESIGN.md 1.1). -/
def strata : List Name := [`U, `L, `E]

/-- The stratum of each declaration tagged `@[stratum …]`. -/
initialize stratumExt : SimplePersistentEnvExtension (Name × Name) (NameMap Name) ←
  registerSimplePersistentEnvExtension {
    addEntryFn := fun m p => m.insert p.1 p.2
    addImportedFn := fun as => as.foldl (fun m a => a.foldl (fun m p => m.insert p.1 p.2) m) {} }

/-- The clauses tagged `@[resource_safety]`. -/
initialize resourceSafetyExt : TagDeclarationExtension ← mkTagDeclarationExtension

/-- The declarations tagged `@[stated_text]`. -/
initialize statedTextExt : TagDeclarationExtension ← mkTagDeclarationExtension

/-- The stratum of `n`, if it has one. -/
def stratumOf? (env : Environment) (n : Name) : Option Name := (stratumExt.getState env).find? n

/-- `@[stratum U]`, `@[stratum L]` or `@[stratum E]`: the declaration's stratum. -/
syntax (name := stratum) "stratum " ident : attr

/-- `@[resource_safety]`: the clause is a finite resource-safety rule or a stated release
condition (rule R1). -/
syntax (name := resource_safety) "resource_safety" : attr

/-- `@[stated_text]`: the declaration is advertised as resting on stated text (rule R5). -/
syntax (name := stated_text) "stated_text" : attr

initialize registerBuiltinAttribute {
  name := `stratum
  descr := "the stratum of a declaration: U, L or E"
  add := fun decl stx kind => do
    unless kind == AttributeKind.global do throwError "stratum: the attribute must be global"
    let s := stx[1].getId
    unless strata.contains s do throwError "stratum: {s} is not one of U, L and E"
    requireLocal "stratum" decl
    if (stratumOf? (← getEnv) decl).isSome then throwError "stratum: {decl} already has one"
    modifyEnv (stratumExt.addEntry · (decl, s)) }

initialize registerBuiltinAttribute {
  name := `resource_safety
  descr := "a resource-safety rule or a stated release condition"
  add := fun decl _ kind => do
    unless kind == AttributeKind.global do
      throwError "resource_safety: the attribute must be global"
    requireLocal "resource_safety" decl
    modifyEnv (resourceSafetyExt.tag · decl) }

initialize registerBuiltinAttribute {
  name := `stated_text
  descr := "a declaration advertised as resting on stated text"
  add := fun decl _ kind => do
    unless kind == AttributeKind.global do throwError "stated_text: the attribute must be global"
    requireLocal "stated_text" decl
    modifyEnv (statedTextExt.tag · decl) }

/-- The tiers in `#footprint`'s order. -/
def tierOrder : List String := ["stated", "example", "reading", "measured", "denied", "derived"]

/-- The tier set of the entries `es`. -/
def tiersOf (es : Array Entry) : List String := ordered tierOrder (es.toList.map (tierName ·.ev))

/-- The names `ns`, separated by commas. -/
def commaNames (ns : Array Name) : String := ", ".intercalate (ns.toList.map toString)

/-- The fields of the experiment `x` that are empty or blank. -/
def emptyFields (x : Experiment) : List String :=
  [("device", x.device), ("uuid", x.uuid), ("arch", x.arch), ("toolkit", x.toolkit),
    ("driver", x.driver), ("compiler", x.compiler), ("date", x.date), ("sampling", x.sampling),
    ("source", x.source), ("dataHash", x.dataHash)].filterMap fun (k, v) =>
    if v.trimAscii.isEmpty then some k else none

/-- The declarations of the module `m`, sorted by name: an imported module's exported ones, or
every declaration of the current module so far. -/
def declsOf (env : Environment) (m : Name) : Array Name :=
  let ns := match env.getModuleIdx? m with
    | some i =>
      (env.header.moduleData[i.toNat]?.map (fun (d : ModuleData) => d.constNames)).getD #[]
    | none => env.constants.foldStage2 (fun ns n _ => ns.push n) #[]
  ns.qsort Name.lt

/-- The head constant of the conclusion of the type `t`, under its binders. -/
def conclusionHead? (t : Expr) : Option Name := t.getForallBody.getAppFn.constName?

/-- The memory-fairness law of GPUCore/Contract.lean, which a U declaration may not reach (rule
R1). The name is not resolved here, since GPUCore/Contract.lean imports this file. -/
def memFairLaw : Name := `GPUCore.Law.memFair

/-- The hang certificate's proposition of GPUCore/PTX95.lean (rule R6): one launch
and one execution that hang at every member of `PTXOptions.tops`. The name is not resolved here,
since GPUCore/PTX95.lean imports this file. -/
def hangsAtTops : Name := `GPUCore.HangsAtTops

/-- The hang certificate of GPUCore/PTX95.lean (rule R3): a structure whose
inhabitant is one launch and one execution that hang at every member of `PTXOptions.tops`, which
`HangsAtTops` asks to be nonempty. The name is not resolved here, since GPUCore/PTX95.lean imports
this file. -/
def hangCert : Name := `GPUCore.HangCert

/-- The L shapes of REDESIGN.md 6.1 (rule R6). -/
def lShapes : List Name :=
  [``Terminates, ``TerminatesOrKilled, ``Hangs, hangsAtTops, ``NoLivenessUB]

/-- The bad statuses among the entries `es`: stale, challenged, contradicted or retracted. -/
def badStatuses (es : List Entry) : List String :=
  ordered ["stale", "challenged", "contradicted", "retracted"]
    ((es.map (statusName ·.status)).filter (· != "active"))

/-- The violations of rule R2 by the declaration `n`, whose footprint holds the clauses
`clauses` with their entries: each clause with a bad status, and each ancestor with one of a
clause's derived entries. -/
def ruleR2 (env : Environment) (n : Name) (clauses : Array (Name × Array Entry)) :
    Array String := Id.run do
  let mut out := #[]
  for (c, es) in clauses do
    let bad := badStatuses es.toList
    unless bad.isEmpty do
      out := out.push s!"R2: {n} reaches the clause {c}, with the status {braces bad}"
    for (a, e) in clauseAncestors env c do
      let bad := badStatuses [e]
      unless bad.isEmpty do
        out := out.push s!"R2: {n} reaches the clause {c}, derived from the entry {a}, with the \
          status {braces bad}"
  return out

/-- The clause that the proof of the derived entry `a` concludes with (`conclusionHead?`), when
`a` is a derived entry among `ancestors` whose proof names a theorem; `none` otherwise (rule R5). -/
def provenHolder (env : Environment) (ancestors : Array (Name × Entry)) (a : Name) : Option Name := do
  let (_, e) ← ancestors.find? (·.1 == a)
  let .derived _ pf := e.ev | none
  let some (.thmInfo ti) := env.find? pf.toName | none
  conclusionHead? ti.type

/-- The proof of the derived entry `a`, the full name of a theorem, when `a` is a derived entry
among `ancestors` whose proof names a theorem; `none` otherwise (rule R5). -/
def provenProof? (env : Environment) (ancestors : Array (Name × Entry)) (a : Name) :
    Option Name := do
  let (_, e) ← ancestors.find? (·.1 == a)
  let .derived _ pf := e.ev | none
  let some (.thmInfo _) := env.find? pf.toName | none
  return pf.toName

/-- Whether the theorem `pf` concludes with the proposition `ty` (rule R5): with its
universe parameters instantiated by fresh level metavariables and its binders by fresh
metavariables (`forallMetaTelescope`), its conclusion is `ty` at reducible transparency, every
universe level and every argument included. A check that throws gives `false`, so a composition
that cannot be confirmed is rejected. -/
def concludesWith (pf : Name) (ty : Expr) : MetaM Bool := do
  try
    withNewMCtxDepth <| withReducible do
      let c ← mkConstWithFreshMVarLevels pf
      let (_, _, concl) ← forallMetaTelescope (← inferType c)
      isDefEq concl ty
  catch _ => return false

/-- The conclusion of the theorem `pf` under its binders, printed with its universe levels, or
`none` when `pf` is not a declaration (rule R5). -/
def conclusionText (pf : Name) : MetaM String := do
  let some ci := (← getEnv).find? pf | return "none"
  forallTelescope ci.type fun _ b => do
    return toString (← withOptions (·.setBool `pp.universes true) (ppExpr b))

/-- Why the derived entry `e`, held by the clauses `holders`, is not derived (rule R5, audit GPU-16), or `none` when it is. Its proof must be the full name of a theorem
whose statement is a positive implication at matching arguments: under its binders, the conclusion
is one of `holders` applied to distinct variables of the statement, with no negation or other
connective around it; every binder that is data (`isData`: the sort of its type, in `whnf` at
`.all`, is never zero) is one of those variables (round 104 skipped such binders, so an extra
`z : Empty` or `[Inhabited Empty]` proved anything), and its type is not provably empty
(`provablyEmpty`; B146: a clause parameter `z : Empty` made the derivation hold vacuously); and the
other binders, the hypotheses, are, for each premise and for nothing else, a clause that holds the
premise (`entryHolders`) applied to those same arguments; when
that premise is itself a derived entry among `ancestors` (the ancestors of the clause being checked,
each with its entry, `clauseAncestors`), the hypothesis is the clause that the premise's proof
concludes with, not another of its holders (an entry may have two holders, so a proof
from `D₀ n := n = 0` to the entry and a next proof from its other holder `D₁ n := n = 1` passed one
by one, though they do not compose). Round 103 looked for the clauses anywhere in the conclusion and
the hypotheses, so the refutation `StatedClause n → ¬ BogusClause n` passed as a derivation of
`BogusClause`. A hypothesis is read syntactically, as the theorem states it: a clause hidden under a
definition does not count. `none` when `e` is not derived. Round 124 (audit 123 M8's other
sites): round 123 read a binder as a variable unless `isProp` held of its type, at the default
transparency, so with `U := Prop` made `@[irreducible]`, a hypothesis `h : F`, `F : U := False`,
passed as an argument of the clause whose type `provablyEmpty` does not see empty, and the vacuous
derivation passed (GPUCoreTest/LintAlias.lean); a binder of `Sort u` is a hypothesis too (fail
closed). -/
def derivationGap (holders : Array Name) (e : Entry) (ancestors : Array (Name × Entry)) :
    MetaM (Option String) := do
  let .derived ps pf := e.ev | return none
  let env ← getEnv
  let p := pf.toName
  let some (.thmInfo ti) := env.find? p | return some s!"its proof \"{pf}\" names no theorem"
  if holders.isEmpty then return some "no clause holds it"
  forallTelescope ti.type fun xs body => do
    let body := (← instantiateMVars body).cleanupAnnotations
    let args := body.getAppArgs
    let head := body.getAppFn.constName?
    let headName := (head.map toString).getD "not a constant"
    unless head.any holders.contains do
      return some s!"the conclusion of its proof {p} is not one of {commaNames holders} applied \
        to arguments (its head is {headName}), so it is not a positive implication"
    unless args.all (fun a => a.isFVar && xs.contains a) &&
        args.toList.eraseDups.length == args.size do
      return some s!"the conclusion of its proof {p} applies {headName} to arguments that are \
        not distinct variables of its statement"
    let mut covered : Array Bool := ps.toArray.map fun _ => false
    for x in xs do
      let ty ← instantiateMVars (← inferType x)
      if ← isData x then
        unless args.contains x do
          return some s!"the binder {← ppExpr x} : {← ppExpr ty} of its proof {p} is not a \
            proposition and not an argument of its conclusion's clause"
        match ← provablyEmptyS ty with
        | .proved => return some s!"the binder {← ppExpr x} : {← ppExpr ty} of its proof {p}, an \
            argument of its conclusion's clause, has a provably empty type (instance search finds \
            IsEmpty of it, or simp rewrites Nonempty of it to False), so the derivation holds vacuously"
        | .unknown => return some s!"the binder {← ppExpr x} : {← ppExpr ty} of its proof {p}: the \
            search for a proof that its type is empty ran out of a budget, so it is not shown nonempty"
        | .unproved => continue
      let ty := ty.cleanupAnnotations
      let d := ty.getAppFn.constName?
      let dName := (d.map toString).getD "not a constant"
      let holds := (List.range ps.length).filter fun i =>
        d.any (entryHolders env (ps[i]!).toName).contains
      if holds.isEmpty then
        return some s!"a hypothesis of its proof {p} (its head is {dName}) is not a clause that \
          holds one of its premises"
      let hits := holds.filter fun i => (provenHolder env ancestors (ps[i]!).toName).all (d == some ·)
      if hits.isEmpty then
        let i := holds.head!
        let q := ((provenHolder env ancestors (ps[i]!).toName).map toString).getD "none"
        return some s!"a hypothesis of its proof {p} is {dName}, a clause that holds its premise \
          {ps[i]!}, but the proof of that premise concludes with {q}, so the two derivations do \
          not compose"
      unless ty.getAppArgs == args do
        return some s!"a hypothesis of its proof {p} applies {dName} to other arguments than \
          its conclusion"
      let composed ← hits.filterM fun i => do
        match provenProof? env ancestors (ps[i]!).toName with
        | some q => concludesWith q ty
        | none => pure true
      if composed.isEmpty then
        let i := hits.head!
        let q := (provenProof? env ancestors (ps[i]!).toName).getD .anonymous
        return some s!"a hypothesis of its proof {p} is \
          {← withOptions (·.setBool `pp.universes true) (ppExpr ty)}, a clause that holds its \
          premise {ps[i]!}, but the proof {q} of that premise concludes with \
          {← conclusionText q}, which is not that proposition at reducible transparency, so \
          the two derivations do not compose"
      for i in composed do covered := covered.set! i true
    for i in [0:ps.length] do
      unless covered[i]! do
        return some s!"no hypothesis of its proof {p} is a clause that holds its premise \
          {ps[i]!} at the arguments of its conclusion"
    return none

/-- Whether the theorem `pf` proves the use `u`, a clause applied to `k ≥ 0` arguments (rule R5): at fresh level and binder metavariables (`forallMetaTelescope`), its conclusion's
head applied to its first `k` arguments is `u` at reducible transparency. A conclusion with fewer
than `k` arguments, or a check that throws, gives `false`, so an unconfirmed use is no credit. -/
def provesUse (pf : Name) (u : Expr) : MetaM Bool := do
  try
    withNewMCtxDepth <| withReducible do
      let c ← mkConstWithFreshMVarLevels pf
      let (_, _, concl) ← forallMetaTelescope (← inferType c)
      let concl := (← instantiateMVars concl).cleanupAnnotations
      let k := u.getAppNumArgs
      unless k ≤ concl.getAppNumArgs do return false
      isDefEq (mkAppN concl.getAppFn (concl.getAppArgs.extract 0 k)) u
  catch _ => return false

/-- Why the use `u` of a clause with the entries `es` is not credited (rule R5), or
`none` when one of `es` is stated or stated by example, or derived by a theorem that proves `u`
(`provesUse`); the result names each derived entry's proof and what it concludes with. -/
def useGap (es : Array Entry) (u : Expr) : MetaM (Option String) := do
  if es.any fun e => ["stated", "example"].contains (tierName e.ev) then return none
  let mut why := #[]
  for e in es do
    let .derived _ pf := e.ev | continue
    let p := pf.toName
    unless ((← getEnv).find? p) matches some (.thmInfo _) do
      why := why.push s!"the proof \"{pf}\" of its derived entry {e.id} names no theorem"
      continue
    if ← provesUse p u then return none
    why := why.push s!"the proof {p} of its derived entry {e.id} concludes with \
      {← conclusionText p}"
  return some (if why.isEmpty then "it has no derived entry" else "; ".intercalate why.toList)

/-- `e` printed with its universe levels (rule R5). -/
def ppUniv (e : Expr) : MetaM String :=
  return toString (← withOptions (·.setBool `pp.universes true) (ppExpr e))

/-- The state of R5's walk of a declaration's uses of clauses (`useGaps`): the
constants walked, each as `Expr.const` at the levels of its use; the clauses of which a use was
found; and the ends of the messages found so far, each once. -/
structure UseWalk where
  seen : Std.HashSet Expr := {}
  used : NameSet := {}
  msgs : Array String := #[]

/-- Add the end of a message `m` to R5's walk, unless it is there. -/
def UseWalk.note (m : String) : StateRefT UseWalk MetaM Unit :=
  modify fun s => if s.msgs.contains m then s else { s with msgs := s.msgs.push m }

mutual

/-- R5's walk of `e`, a type or value of the declaration checked or, when `via` is
`some d`, of a constant `d` it reaches, its binders opened (`withLocalDecl`, `withLetDecl`): each
application of a clause of `targets` (each with its entries) to any number of arguments is checked
(`useGap`), and each constant, such a clause included, is walked at the levels and arguments of its
use (`walkUseConst`; audit 108 H3: a clause's body was not walked, so a use inside a tagged wrapper
was never checked). -/
partial def walkUses (targets : Array (Name × Array Entry)) (via : Option Name) (e : Expr) :
    StateRefT UseWalk MetaM Unit := do
  match e with
  | .app .. | .const .. =>
    match e.getAppFn with
    | .const c ls =>
      if let some (_, es) := targets.find? (·.1 == c) then
        modify fun s => { s with used := s.used.insert c }
        if let some why ← useGap es e then
          let loc := (via.map fun d => s!" in {d}").getD ""
          UseWalk.note s!"uses the clause {c} as {← ppUniv e}{loc}, which no entry of it credits: \
            {why}"
      walkUseConst targets c ls e.getAppArgs
    | f => walkUses targets via f
    for a in e.getAppArgs do walkUses targets via a
  | .lam n t b bi | .forallE n t b bi =>
    walkUses targets via t
    withLocalDecl n bi t fun x => walkUses targets via (b.instantiate1 x)
  | .letE n t v b _ =>
    for y in [t, v] do walkUses targets via y
    withLetDecl n t v fun x => walkUses targets via (b.instantiate1 x)
  | .mdata _ b | .proj _ _ b => walkUses targets via b
  | _ => pure ()

/-- R5's walk of the constant `d` applied to `args` at the levels `ls`,
when its footprint holds a clause of `targets`: a definition's type at `ls`, its value at `ls`
applied to `args` (`Expr.beta`), and the annotations of the binders of the value that `args`
consume, at the arguments before them (`Expr.beta` drops them, so a use in the
annotation of a consumed binder went unchecked), once per application, a clause's body included
(round 108 did not walk a clause's body, so `UnivMid.{1} n` inside a tagged wrapper went unchecked
once `UnivMid.{0} n` was used elsewhere); a theorem's or opaque constant's type and value at `ls`,
and an inductive type's type and constructors, once per `d` and `ls`. A `d` the walk cannot read
(an axiom, as a hidden body is, or levels that do not match) is a message: R5 fails closed. -/
partial def walkUseConst (targets : Array (Name × Array Entry)) (d : Name) (ls : List Level)
    (args : Array Expr) : StateRefT UseWalk MetaM Unit := do
  let env := (← getEnv).setExporting false
  let ci? := env.find? d
  let key := if ci? matches some (.defnInfo _) then mkAppN (mkConst d ls) args else mkConst d ls
  if (← get).seen.contains key then return
  modify fun s => { s with seen := s.seen.insert key }
  let hit := (targets.map (·.1)).filter (← footprint d).contains
  if hit.isEmpty then return
  let unread : StateRefT UseWalk MetaM Unit := UseWalk.note s!"reaches the clauses \
    {commaNames hit} through {← ppUniv (mkConst d ls)}, which R5 cannot read at those universe \
    levels, so their uses there are not checked against their entries"
  let some ci := ci? | unread
  if ci.levelParams.length != ls.length then return (← unread)
  let inst (e : Expr) := e.instantiateLevelParams ci.levelParams ls
  walkUses targets (some d) (inst ci.type)
  match ci with
  | .defnInfo v =>
    let val := inst v.value
    let mut e := val
    let mut i := 0
    while i < args.size do
      let .lam _ t b _ := e.consumeMData | break
      walkUses targets (some d) (t.instantiateRevRange 0 i args)
      e := b
      i := i + 1
    walkUses targets (some d) (val.beta args)
  | .thmInfo _ | .opaqueInfo _ =>
    if let some v := ci.value? (allowOpaque := true) then walkUses targets (some d) (inst v)
  | .inductInfo v => v.ctors.forM (walkUseConst targets · ls #[])
  | .axiomInfo _ => unread
  | _ => pure ()

end

/-- Why the uses of clauses by the `@[stated_text]` declaration `n` are not credited (rule R5), each as the end of its message: the uses in `n`'s type and value (`walkUses`) of
the clauses `targets` of its footprint, each with its entries, through every constant they reach,
clauses included, and each clause of `targets` other than `n` of which no use is
found (a fallback: the walk follows each path the footprint follows, so R5 fails closed). The
fallback reads names only, but it hides no occurrence: every occurrence the footprint's walk of a
stored value reaches is checked on its own, the annotations of consumed binders included, and the fallback only adds a message. -/
def useGaps (n : Name) (targets : Array (Name × Array Entry)) : MetaM (Array String) := do
  if targets.isEmpty then return #[]
  let some ci := ((← getEnv).setExporting false).find? n | return #[]
  let go : StateRefT UseWalk MetaM Unit := do
    walkUses targets none ci.type
    if let some v := ci.value? (allowOpaque := true) then walkUses targets none v
  let ((), s) ← go.run {}
  let missed := targets.filter fun (c, _) => c != n && !s.used.contains c
  return s.msgs ++ missed.map fun (c, _) => s!"reaches the clause {c}, of which R5 finds no use, \
    so its uses are not checked against its entries"

/-- The contracts over PTX 9.5 options whose hang REDESIGN.md 2 R6 asks by one witness at every
member of `PTXOptions.tops` (4.6), each with its arity and the index of its option argument. The
names are not resolved here, since GPUCore/PTX95.lean imports this file. -/
def ptxContracts : List (Name × Nat × Nat) := [(`GPUCore.PTX95, 3, 2), (`GPUCore.PTX95Raw, 4, 2)]

/-- The applications in `e` of the contracts of `ptxContracts`, each with the index of its option
argument. -/
def ptxApps (e : Expr) : Array (Expr × Nat) :=
  ptxContracts.foldl
    (fun acc (f, n, i) => (appsOf f n e #[]).foldl (fun acc a => acc.push (a, i)) acc) #[]

/-- `e` with its head unfolded, delta and then beta, until `stop` holds of it, its head does not
unfold, or `fuel` unfoldings are done (rule R6, audit 104 F2: a family or a semantics named by a
definition is read through that definition). -/
def unfoldHeadUntil (stop : Expr → Bool) : Nat → Expr → MetaM Expr
  | 0, e => return e
  | fuel + 1, e => do
    let e := e.consumeMData.headBeta
    if stop e then return e
    match ← unfoldDefinition? e with
    | some e' => unfoldHeadUntil stop fuel e'
    | none => return e

/-- Whether `e` applies a contract of `ptxContracts`. -/
def namesPTX (e : Expr) : Bool := !(ptxApps e).isEmpty

/-- The semantics of GPUCore/Contract.lean built from a contract, each with its arity and the index
of its contract argument: the raw model `Ax C N` and hardware admission `Hw C N` (rule R6). The names are not resolved here, since GPUCore/Contract.lean imports this file. -/
def semCtors : List (Name × Nat × Nat) := [(`GPUCore.Ax, 4, 2), (`GPUCore.Hw, 4, 2)]

/-- The argument at the index `i` of `e` for the first `(f, n, i)` of `fs` of which `e` is an
application of `f` to `n` arguments. -/
def argOfApp? (fs : List (Name × Nat × Nat)) (e : Expr) : Option Expr :=
  fs.findSome? fun (f, n, i) => if e.isAppOfArity f n then e.getAppArgs[i]? else none

/-- The option of the PTX 9.5 contract that determines the semantics `sem` (rule R6, audit 105
H7: R6 read the option of any application of a contract of `ptxContracts` in the family's body,
so `fun o => ignoreContract (PTX95 P O o)`, whose `ignoreContract` discards its contract and
returns the semantics of a contract at one option, passed). `sem` is unfolded at its head
(`unfoldHeadUntil`) until it is `Ax C N` or `Hw C N` (`semCtors`), whose semantics `C` determines,
and `C` at its head until it is an application of a contract of `ptxContracts`; the result is that
application's option argument. Otherwise the result is the end of a message that says which of
the two `sem` or `C` does not unfold to. -/
def governingOption (sem : Expr) : MetaM (Except String Expr) := do
  let sem ← unfoldHeadUntil (argOfApp? semCtors · |>.isSome) 64 sem
  let some c := argOfApp? semCtors sem
    | return .error "whose semantics is not Ax or Hw of a contract once unfolded at its head, so \
        the contract that determines it cannot be inspected"
  let c ← unfoldHeadUntil (argOfApp? ptxContracts · |>.isSome) 64 c
  let some x := argOfApp? ptxContracts c
    | return .error "whose semantics is determined by a contract that is no PTX 9.5 contract once \
        unfolded at its head, so its options cannot be inspected"
  return .ok x

/-- Whether the conclusion of the type `t`, a statement concluding with `Hangs Sem Sp PM`, names a
contract of `ptxContracts`, or `Sem` does once unfolded at its head (`unfoldHeadUntil`), or the
contract that determines `Sem` is one (`governingOption`) (rule R6, audit 103 F4: such a hang lets
each option have its own launch and execution, so it is stated as `HangsAtTops`; audit 104 F2: a
semantics named by a definition is read through it; audit 105 H7: so is its contract). -/
def hangsOverPTX (t : Expr) : MetaM Bool :=
  forallTelescope t fun _ body => do
    let body ← instantiateMVars body
    if namesPTX body then return true
    let some sem := body.getAppArgs[1]? | return false
    if namesPTX (← unfoldHeadUntil namesPTX 64 sem) then return true
    return (← governingOption sem) matches .ok _

/-- The PTX execution space of GPUCore/PTX95.lean, the space of every PTX 9.5 contract (rule R6). The name is not resolved here, since GPUCore/PTX95.lean imports this file. -/
def ptxSpaceName : Name := `GPUCore.PTX.ptxSpace

/-- Whether the execution space `S` may be the PTX execution space (rule R6): `S` is
`ptxSpace P O` for some `P` and `O` (fresh metavariables) at default transparency, or the check
throws, so that R6 fails closed; `false` when `ptxSpace` is not declared, since no PTX 9.5
contract is then. -/
def mayBePTXSpace (S : Expr) : MetaM Bool := do
  unless (← getEnv).contains ptxSpaceName do return false
  try
    withNewMCtxDepth do
      let c ← mkConstWithFreshMVarLevels ptxSpaceName
      let (xs, _, _) ← forallMetaTelescope (← inferType c)
      isDefEq S (mkAppN c xs)
  catch _ => return true

/-- Why R6 cannot read the semantics of the type `t`, a statement concluding with `Hangs Sem Sp PM`
over an execution space that may be the PTX execution space (`mayBePTXSpace`), as the end of its
message: the contract that determines `Sem` is not read as a contract of `ptxContracts`
(`governingOption`), so R6 cannot tell that it does not let each option have its own launch and
execution (rule R6). `none` when the space is another, or when the contract is read
(`hangsOverPTX` then counts it). Round 106 read such a semantics as no hang over PTX 9.5, so
`Ax C N` rebuilt from its fields, `⟨(Ax C N).execs, (Ax C N).Race, (Ax C N).rule⟩` with the head
`Semantics.mk`, passed at one option. -/
def hangUnread (t : Expr) : MetaM (Option String) :=
  forallTelescope t fun _ body => do
    let args := (← instantiateMVars body).getAppArgs
    let (some S, some sem) := (args[0]?, args[1]?)
      | return some "whose execution space and semantics are not its arguments"
    unless ← mayBePTXSpace S do return none
    match ← governingOption sem with
    | .ok _ => return none
    | .error m => return some m

/-- The violations of the family of the type `t`, a statement concluding with
`HangsAtTops Sem Sp PM` (rule R6), each as the end of
its message. `Sem` is unfolded at its head until it is a function `fun o => b`
(`unfoldHeadUntil`). The option of the PTX 9.5 contract that determines `b` (`governingOption`) is
a violation unless it is `o`, and so is a `b` whose contract cannot be read so, since its options
cannot be inspected; when `Sem` does not unfold to a function, each option of a contract it names
is a violation. -/
def familyOffTops (t : Expr) : MetaM (Array String) :=
  forallTelescope t fun _ body => do
    let some sem := (← instantiateMVars body).getAppArgs[1]? | return #[]
    let sem ← unfoldHeadUntil (·.isLambda) 64 sem
    let atOption (x : Expr) : MetaM String :=
      return s!"whose PTX 9.5 contract is at the option {← ppExpr x}, not at the family's option"
    if sem.isLambda then
      lambdaTelescope sem fun ys b => do
        let some o := ys[0]? | return #["that is no function of an option"]
        match ← governingOption b with
        | .error m => return #[m]
        | .ok x =>
          if x == o then return #[]
          return #[← atOption x]
    else
      unless namesPTX sem do
        return #["that names no PTX 9.5 contract once unfolded at its head, so its options \
          cannot be inspected"]
      (ptxApps sem).mapM fun (a, i) => atOption (a.getAppArgs[i]?.getD a)

/-- The premises other than a supplied hang that a `@[stratum L]` transfer of a hang may take
(rule R6): `Contract.SurvivorsRaw`, a property of the contract that `Hangs.hw`
takes, which each use of the transfer proves of its contract. The name is not resolved here,
since GPUCore/Contract.lean imports this file. -/
def hangSidePremises : List Name := [`GPUCore.Contract.SurvivorsRaw]

/-- The types of the witnesses of a hang that a `@[stratum L]` introduction rule of a hang may take
(rule R6): a launch (`ExecSpace.Launch`) and an execution (`ExecSpace.Exec`), the
two that `Hangs` and `HangCert` quantify, as `launchOrder_countermodel` takes them. The names are
not resolved here, since GPUCore/Progress.lean imports this file. -/
def hangWitnessTypes : List Name := [`GPUCore.ExecSpace.Launch, `GPUCore.ExecSpace.Exec]

/-- Whether the statement `t`, concluding with `Hangs` or `HangsAtTops`, claims a hang over the PTX
execution space or a PTX 9.5 contract (rule R6): `hangsOverPTX t`, or the space, the
conclusion's first argument, may be the PTX execution space (`mayBePTXSpace`) or is missing. -/
def hangClaimOverPTX (t : Expr) : MetaM Bool := do
  if ← hangsOverPTX t then return true
  forallTelescope t fun _ body => do
    let some S := (← instantiateMVars body).getAppArgs[0]? | return true
    mayBePTXSpace S

/-- The modules of `env` that import the module of `Hangs` (GPUCore/Progress.lean), that module
included (`modulesImporting`; rule R3): only their constants and those of the
current module can mention `Hangs`, `HangsAtTops` or `HangCert`. Every module is in it when
`Hangs` is not imported. -/
def hangModules (env : Environment) : Array Bool := modulesImporting env ``Hangs

/-- Whether one of the expressions `es` **reaches one of the constants `targets`** (rules R3 and R6; audit GPU-15): at `Hangs`, `HangsAtTops` and `HangCert` it makes a hang claim
(`claimsHang`). It mentions one of them, or a constant whose type, value (a definition's or an
opaque constant's), constructors (an inductive type's, so a structure's fields) or inductive type (a
constructor's) does, transitively: under every connective, binder, structure and arrow, through
every definition, clauses included, not only the reducible ones. Only the constants of the current
module and of the modules that import GPUCore/Progress.lean (`hangModules`) are walked, since no
other can mention the three or a progress model. It fails closed: a constant it cannot find
reaches them, and so does one whose value it cannot see (an `axiomInfo`: an axiom, a theorem, or
an unexposed definition as an importing module sees it) that may be a predicate (`mayBePredicate`:
a value of its type may be or hold a type or a proposition, as a hidden type, a hidden `List Prop`
and a hidden progress model may). A residual: a hidden datum of a
type that holds no type and no proposition (`ℕ`, `Fin n`) is read by its type only, though its
value may decide a proposition classically. Audit 109 H3: round 109 read
only the head of a premise's conclusion (`conclusionHead?`), so `ReadBeforeArrive X ∧ H`, with `H`
a hang, was no supplied hang. The walk is `reachesAnyIn` at the modules of `hangModules`. -/
def reachesAny (targets : List Name) (es : Array Expr) : MetaM Bool := do
  reachesAnyIn (hangModules ((← getEnv).setExporting false)) targets es

/-- Whether one of the expressions `es` makes a hang claim (`reachesAny` at `Hangs`, `HangsAtTops`
and `HangCert`; rule R3). -/
def claimsHang (es : Array Expr) : MetaM Bool :=
  reachesAny [``Hangs, hangsAtTops, hangCert] es

/-- Why the type `t`, the statement of a `@[stratum L]` declaration concluding with `Hangs` or
`HangsAtTops`, is not evidence of a hang (rule R6, audit 104 F2: `(h : False) : HangsAtTops …`
supplied no launch and no execution), each as the end of its message. Unless `t` is over PTX
(`hangClaimOverPTX`), a binder whose type is a launch or an execution
(`hangWitnessTypes`) and that the conclusion does not use is a witness. A binder is read as a
hypothesis unless it is data (`isData`: the sort of its type, in `whnf` at `.all`, is never zero),
and as a parameter unless its type is a proposition (`isProp`: the sort, in `whnf` at the default
transparency, is always zero, positive evidence); one of neither kind (a type at an
`@[irreducible]` alias of `Prop`, or of sort `Sort u`) is read as both and passes only both
checks. Each other binder read as a parameter that the conclusion does not use is a violation,
and so is each binder read as a hypothesis, unless its type concludes with `Hangs` or
`HangsAtTops` (a supplied hang, checked where it is stated), is about the witnesses alone
(`aboutWitnessesAlone`: a property of the witnesses, as in an introduction rule of a hang;
audit 109 H3: round 109 took any type that mentions a witness, so `ReadBeforeArrive X ∧ H` and
`False ∧ X = X` passed), or concludes with a premise of `hangSidePremises` in a statement that
takes a supplied hang (a transfer such as `Hangs.hw`; a supplied hang is a binder whose type is a
proposition to `isProp`). Each binder whose type is not a proposition to `isProp` and is provably
empty (`provablyEmpty`; B147: `(z : Empty) : Hangs (Sem z) Sp PM` held vacuously) is a violation
too, a witness included. Audit 123 M8 (B194): round 123 read a binder as a hypothesis only when
`isProp` held, so with `U := Prop` made `@[irreducible]`, `(h : F)` at `F : U := False` was a
parameter that the conclusion uses, and `Hangs (earlyAt h) …` passed as evidence of a hang.
Audit 143 H1: the hypotheses about the witnesses alone are read together too
(`premisesJointly`, one choice of the witnesses for all of them, as the conjuncts of one premise),
and when they are not shown to hold together that is one more violation, naming them; until shift
144 each was read alone, so `(_a : TwoJ 0 w X) (_b : TwoJ 0 (Nat.succ w) X)`, `w :=
ToyExec.write X` (GPUCoreTest/LintJoint.lean, which no `X` satisfies), passed. -/
def hangEvidenceGaps (t : Expr) : MetaM (Array String) := do
  let ptx ← hangClaimOverPTX t
  let ptxWitness := "a hang over the PTX execution space or a PTX 9.5 contract takes no launch or \
    execution, which its HangsAtTops certificate states"
  let ptxHang := "a hang over the PTX execution space or a PTX 9.5 contract assumes nothing \
    beyond its parameters, unless it transfers a hang it takes, and takes no launch or \
    execution, which its HangsAtTops certificate states"
  forallTelescope t fun xs body => do
    let body ← instantiateMVars body
    let mut wit : Array FVarId := #[]
    let mut supplied := false
    for x in xs do
      let ty ← instantiateMVars (← inferType x)
      if !ptx && (ty.getAppFn.constName?.any hangWitnessTypes.contains) &&
          !body.containsFVar x.fvarId! then
        wit := wit.push x.fvarId!
      if (← isProp ty) && (conclusionHead? ty).any [``Hangs, hangsAtTops].contains then
        supplied := true
    let mut out := #[]
    -- audit 143 H1: the hypotheses about the witnesses alone, read together after the loop
    let mut about : Array (Expr × Expr) := #[]
    for x in xs do
      let ty ← instantiateMVars (← inferType x)
      let prop ← isProp ty
      -- `provablyEmpty` runs only at a type that is not a proposition; a search
      -- that ran out of a budget at data is a gap, at a `Prop` alias left to the hypotheses
      let empty ← if prop then pure Shown.unproved else provablyEmptyS ty
      if empty == .unknown && (← isData x) then
        out := out.push s!"takes the parameter {← ppExpr x} : {← ppExpr ty}, at which the search \
          for a proof that its type is empty ran out of a budget, so it may hold vacuously"
        continue
      if empty == .proved then
        out := out.push s!"takes the parameter {← ppExpr x} : {← ppExpr ty}, whose type is \
          provably empty (instance search finds IsEmpty of it, or simp rewrites Nonempty of it to \
          False), so it holds vacuously and is no \
          evidence of a hang"
        continue
      if wit.contains x.fvarId! then continue
      unless ← isData x do
        let h := conclusionHead? ty
        let alone ← aboutWitnessesAlone wit ty
        if alone then about := about.push (x, ty)
        unless h.any [``Hangs, hangsAtTops].contains || alone ||
            (supplied && h.any hangSidePremises.contains) do
          out := out.push s!"takes the hypothesis {← ppExpr x} : {← ppExpr ty}, so it is no \
            evidence of a hang: {if ptx then ptxHang else "a hang statement assumes nothing \
            beyond its parameters, unless it transfers a hang it takes or states a property of a \
            launch or execution it takes"}"
      unless prop || body.containsFVar x.fvarId! do
        let w := ptx && ty.getAppFn.constName?.any hangWitnessTypes.contains
        out := out.push s!"takes the parameter {← ppExpr x} : {← ppExpr ty}, which its \
          conclusion does not use{if w then s!", and {ptxWitness}" else ""}"
    unless ← premisesJointly wit (about.map (·.2)) do
      let hs ← about.mapM fun (x, ty) => do return s!"{← ppExpr x} : {← ppExpr ty}"
      out := out.push s!"takes the hypotheses {", ".intercalate hs.toList}, each a property of \
        the launches and executions it takes, which one choice of them is not shown to satisfy \
        together (R6 reads them as one conjunction), so they are no evidence of a hang: a hang \
        statement assumes nothing beyond its parameters, unless it transfers a hang it takes or \
        states a property of a launch or execution it takes"
    return out

/-- The violations of rule R6 by `n`, of constant `ci` and stratum `st`, each as its message (none
unless `st` is `some L`; `lintDecl` and `companions` read it): `lShapes`,
`hangsOverPTX`, `hangUnread`, `familyOffTops` and `hangEvidenceGaps`. -/
def ruleR6 (n : Name) (ci : ConstantInfo) (st : Option Name) : MetaM (Array String) := do
  unless st == some `L do return #[]
  let mut out := #[]
  let head := conclusionHead? ci.type
  unless head.any lShapes.contains do
    out := out.push s!"R6: {n} is @[stratum L] and its statement does not conclude with \
      Terminates, TerminatesOrKilled, Hangs, HangsAtTops or NoLivenessUB"
  if head == some ``Hangs then
    if ← hangsOverPTX ci.type then
      out := out.push s!"R6: {n} is @[stratum L] and concludes with Hangs over a PTX 9.5 \
        contract, which lets each option have its own launch and execution; a hang over PTX 9.5 \
        is stated as HangsAtTops, one launch and one execution at every member of \
        PTXOptions.tops"
    else if let some why := (← hangUnread ci.type) then
      out := out.push s!"R6: {n} is @[stratum L] and concludes with Hangs over the PTX \
        execution space, {why}; R6 fails closed: a hang over the PTX execution space is stated \
        as HangsAtTops, one launch and one execution at every member of PTXOptions.tops"
  if head == some hangsAtTops then
    for why in ← familyOffTops ci.type do
      out := out.push s!"R6: {n} is @[stratum L] and concludes with HangsAtTops over a family \
        {why}"
  if head.any [``Hangs, hangsAtTops].contains then
    for why in ← hangEvidenceGaps ci.type do
      out := out.push s!"R6: {n} is @[stratum L], concludes with a hang and {why}"
  return out

/-- Whether the proposition `p` asserts the clause `c` of one of the free variables `ws` (rule R3), with `fuel` unfoldings: `p`, at reducible transparency, is an application of `c`
that mentions one of `ws`; or a conjunction one of whose sides asserts it; or an existential whose
body asserts it at a fresh variable; or, with `fuel` left, an application of a definition that is
no clause whose unfolding asserts it. A disjunction, an implication, a negation, a universal and
an unfolding that fails assert nothing, so a mention of `c` only under one of them, as in
`(∀ X, c X → True)`, is no assertion. -/
partial def assertsClauseOf (c : Name) (ws : Array FVarId) (fuel : Nat) (p : Expr) :
    MetaM Bool := do
  let p ← whnfR (← instantiateMVars p)
  let .const k _ := p.getAppFn | return false
  if k == c then return ws.any p.containsFVar
  if k == ``And && p.getAppNumArgs == 2 then
    return (← assertsClauseOf c ws fuel p.appFn!.appArg!) || (← assertsClauseOf c ws fuel p.appArg!)
  if k == ``Exists && p.getAppNumArgs == 2 then
    let body := p.appArg!
    let .forallE n t _ bi ← whnf (← inferType body) | return false
    return ← withLocalDecl n bi t fun x => assertsClauseOf c ws fuel (body.beta #[x])
  if fuel == 0 || (clauseEntries? (← getEnv) k).isSome then return false
  match ← (try unfoldDefinition? p catch _ => pure none) with
  | some q => assertsClauseOf c ws (fuel - 1) q
  | none => return false

/-- Whether the statement `t` takes a supplied hang (rule R3): the
type of one of its binders makes a hang claim (`claimsHang`), as a transfer of a hang does, under
any connective, structure or definition. Audit 109 H3: round 109 read the head of a proposition's
conclusion only, so `(h : ReadBeforeArrive X ∧ H) : H` took none. -/
def takesSuppliedHang (t : Expr) : MetaM Bool :=
  forallTelescope t fun xs _ => do claimsHang (← xs.mapM inferType)

/-- The number of steps `carriesAt` takes in one type before it gives `true` (fail closed; rule R3): binders entered and reduction steps (`whnfCore`, `unfoldDefinition?`, `whnf`)
together, `1024`. -/
def carriesSteps : Nat := 1024

/-- The **constructor view** of the term `e`, its own `whnf` (rule R3): the
natural-number literal `0` is `Nat.zero` with no field and `n + 1` is `Nat.succ` with the field
`n`; an application of a constructor to all its parameters and fields is that constructor with its
fields; any other term (a string literal, a local, a metavariable, a type, a stuck application, a
partly applied constructor) has none. -/
def ctorView? (e : Expr) : MetaM (Option (Name × Array Expr)) := do
  match e with
  | .lit (.natVal 0) => return some (``Nat.zero, #[])
  | .lit (.natVal (n + 1)) => return some (``Nat.succ, #[mkRawNatLit n])
  | _ =>
    let .const c _ := e.getAppFn | return none
    let some (.ctorInfo cv) := (← getEnv).find? c | return none
    unless e.getAppNumArgs == cv.numParams + cv.numFields do return none
    return some (c, e.getAppArgs.extract cv.numParams e.getAppNumArgs)

/-- The value to which the proposition `p` **decides** (rule R3, B188), if it has no metavariable,
`Decidable p` has an instance (`synthInstance?`) that is trusted evidence (`trustedEvidence`: the
kernel accepts it as a safe definition, audit 132 H2, and its axioms are among Lean's three), and
`decide p` at that instance reduces (`whnf` at transparency `.all`) to `true` or `false`; otherwise,
and when a step throws, `none`. Two equal propositions decide
alike: any two instances of `Decidable p` are equal (`Subsingleton`), so propositions that decide
to different booleans differ. Audit 131 M2: until round 132 the instance's axioms were not
checked, so an instance `Decidable p` by `sorryAx`, as `isTrue (sorryAx p)` at a false `p`,
decided `p` to `true` (GPUCoreTest/LintEmpty.lean); audit 132 H2: until round 133 so did an
`unsafe` instance `isTrue (False.elim (loop ()))` at an `unsafe` self-recursive
`loop : Unit → False` (scratch/s133/b/verify/h2.lean). -/
def decideProp? (p : Expr) : MetaM (Option Bool) := do
  if p.hasMVar then return none
  try
    let some inst ← synthInstance? (mkApp (mkConst ``Decidable) p) | return none
    unless ← trustedEvidence inst do return none
    let v ← withTransparency .all (whnf (mkApp2 (mkConst ``Decidable.decide) p inst))
    if v.isConstOf ``Bool.true then return some true
    if v.isConstOf ``Bool.false then return some false
    return none
  catch _ => return none

/-- Whether the terms `a` and `b` **provably differ** (rule R3), with
`fuel` levels of fields: neither is a proof to `isProof` (two proofs of one proposition are equal;
a fast exit), their types are definitionally equal (`isDefEq` at transparency `.all`, assigning no
metavariable), and after `whnf` at transparency `.all` they are two natural-number literals or two
string literals of different values, or they have constructor views (`ctorView?`), are both data
(`isData`: the sort of each one's type, in `whnf` at `.all`, is never zero) and are of different
constructors, or of one constructor at fields one pair of which provably differs; or, B188, they
are propositions that decide to different booleans (`decideProp?`). Two such terms differ at every
value of their metavariables, locals and universe parameters, in every model: a `whnf` that reaches
a literal or a constructor reaches it at every such value, values of one type built by different
constructors, or by one constructor from fields one pair of which differs, differ (no confusion;
injectivity gives the fields' equality, `HEq`, which at a pair of one type is `Eq`), and equal
propositions decide alike. Audit 119 H1: no failure of `isDefEq` is evidence here; a type other
than such a proposition (as `True ∧ True` and `True` are not: both decide to `true`) or a function
(as `fun n => 0 + n`) has no constructor view, so it differs from nothing. With no `fuel` left, and
at any other pair, they do not provably differ. Audit 122 H1: round 122 asked only `isProof`, which
reads the sort at the default transparency, and then compared the constructor views of the `.all`
normal forms, so `hideP true` and `hideP false`, proofs of `P : U` with `U := Prop` irreducible,
clashed at `Exists.intro true trivial` and `Exists.intro false trivial`, though they are one proof
(GPUCoreTest/LintProofIndex.lean's `CBox`). -/
def ctorClash : Nat → Expr → Expr → MetaM Bool
  | 0, _, _ => return false
  | fuel + 1, a, b => do
    if (← isProof a) || (← isProof b) then return false
    unless ← withNewMCtxDepth (withTransparency .all (isDefEq (← inferType a) (← inferType b))) do
      return false
    if ← isProp a then
      if let some da ← decideProp? a then
        if let some db ← decideProp? b then
          if da != db then return true
    let a ← withTransparency .all (whnf a)
    let b ← withTransparency .all (whnf b)
    match a, b with
    | .lit (.natVal m), .lit (.natVal n) => return m != n
    | .lit (.strVal s), .lit (.strVal t) => return s != t
    | _, _ =>
      let some (ca, xa) ← ctorView? a | return false
      let some (cb, xb) ← ctorView? b | return false
      unless (← isData a) && (← isData b) do return false
      if ca != cb then return true
      anyBudgetM (xa.zip xb).toList fun (x, y) => ctorClash fuel x y

/-- Whether a constructor whose result type, at metavariables for its fields, is `r` **provably
produces no value** of the type `t` (rule R3), where `r` and `t` are
applications of one inductive type with `np` parameters whose unification (`isDefEq`) has failed:
only on positive evidence, an index at which the two provably differ (`ctorClash`, to `8` levels of
fields). That evidence holds in every model: a value of `t` is the constructor's only at fields
whose result indices equal `t`'s, one by one (`HEq`, as its `casesOn` reads it), and at that index,
whose two sides are of one type, the equality is `Eq`, which `ctorClash` refutes. Every other
failure is undecided, and the constructor may produce a value of `t`: an unresolved computation, as
`flipB ?b =?= true` with `flipB` defined by cases is, a higher-order unification, or indices that
are equal by `propext` or `funext` but not definitionally, as `True ∧ True` and `True`, `fun n =>
0 + n` and `fun n => n`, or `{n : ℕ // True ∧ True}` and `{n : ℕ // True}` are. Audit 119 H1:
round 119 also took a failed `isDefEq` at indices that are all closed terms for a proof, so `pack :
S.Exec L → Box (True ∧ True)` was skipped at `Box True`, though the cast of `pack X` along
`propext` is a `Box True` that holds `X`. -/
def cannotProduce (np : Nat) (r t : Expr) : MetaM Bool := do
  let r ← instantiateMVars r
  let t ← instantiateMVars t
  let ri := r.getAppArgs.extract np r.getAppNumArgs
  let ti := t.getAppArgs.extract np t.getAppNumArgs
  anyBudgetM (ri.zip ti).toList fun (a, b) => ctorClash 8 a b

/-- The metavariables that the term `e` **determines** (rule R3), with `fuel` levels of fields: `e` itself when it is a metavariable; none when `e` is
a proof to `isProof` (a fast exit) or no `fuel` is left; otherwise, at `e`'s `whnf` at transparency
`.all`: itself when it is a metavariable, and when it has a constructor view (`ctorView?`, a literal
or a constructor applied to all its parameters and fields) **and is data** (`isData`: the type of
its type, put in `whnf` at `.all`, the transparency of the walk, is `Sort l` with `l` never zero),
those its fields determine, with one level less; none at any other term (fail closed). So `?m` is
determined exactly when there is a path `e = e₀, e₁, …, eₖ`, with `k ≤ fuel`, in which, for each
`i < k`, `eᵢ` is no proof to `isProof`, its `whnf` at `.all` is a constructor view that is data,
and `eᵢ₊₁` is one of that view's fields, and that ends at `?m`: `eₖ` is `?m`, or `k < fuel`, `eₖ`
is no proof to `isProof` and its `whnf` is `?m`. Then each value of `?m` is read off the value of
`e`: a `whnf` that reaches a constructor reaches it at every value of the metavariables, and each
constructor view on the path is a value of an inductive type whose sort is never `Prop`, at every
value of the universe parameters, two of whose values of one constructor are equal only at equal
fields (injectivity, `HEq`), so along the path each `eᵢ₊₁` is a function of `eᵢ`. The positive test
reads the sort at the transparency at which the walk normalizes, so no definition the walk unfolds
hides a proposition from it, and a term in `Sort u` at a universe variable `u` (a proof at `u = 0`)
is never entered; round 122's argument from Lean's `inductive` universe check is no longer needed.
A proof metavariable that ends a path is determined too: its values are all equal (proof
irrelevance). A metavariable in a parameter of a constructor, in a proof, under a function, a
quotient or a definition that `whnf` leaves stuck, or one that `whnf` removes is none, as `?b` in
`Quot.mk _ ?b`, in `(fun _ => 0) ?b`, in `min ?n 1` and in `(⟨?b, trivial⟩ : ∃ _ : Bool, True)` is,
since two values of it can give one value of `e`: the constructors of an inductive proposition are
not injective, so `⟨true, trivial⟩` and `⟨false, trivial⟩` are one proof. Audit 121 H1: round 121's
walk entered proofs, so `?b` in `⟨?b, trivial⟩` and in `(⟨0, ⟨?b, trivial⟩⟩ : {_n : ℕ // ∃ _ :
Bool, True})` was determined. Audit 122 H1: round 122 stopped only where `isProof` saw a proof,
which reads the sort at the default transparency, and then entered the `.all` normal form's
constructor view unchecked, so with `U := Prop` irreducible, `P : U` and `hideP b : P`, `?b` in
`hideP ?b` (`whnf`: `Exists.intro ?b trivial`), in a `Subtype` value's proof of a proposition at
`V := Sort 0` irreducible, and in `Q.mk ?b` with `inductive Q : U` was determined
(GPUCoreTest/LintProofIndex.lean). -/
def injMVars : Nat → Expr → MetaM (Array MVarId)
  | 0, e => return if let .mvar m := e then #[m] else #[]
  | fuel + 1, e => do
    if let .mvar m := e then return #[m]
    if ← isProof e then return #[]
    let e ← withTransparency .all (whnf e)
    if let .mvar m := e then return #[m]
    let some (_, xs) ← ctorView? e | return #[]
    unless ← isData e do return #[]
    xs.foldlM (init := #[]) fun acc x => return acc ++ (← injMVars fuel x)

/-- Whether a value of the type `ty` that no statement determines (an opaque constant's) is **free
at the fields `path`** (rule R3): under its binders (`forallTelescopeReducing` at
transparency `.all`), its conclusion, in `whnf` at `.all`, is a sort when `path` is empty (the
value is a type or a family of types, which the type leaves arbitrary), and at `i :: rest` a
structure (one constructor, no index, not recursive) applied to its parameters whose field `i`
(at those parameters) is mentioned by the type of no other field and has a type free at `rest`.
Then the type puts no constraint on that field: every value of the field's type is the field of
some value of `ty`, the other fields kept. Otherwise, and when a step throws, `false` (fail
closed): a field that another field's type mentions may be constrained by it, as `val` is by
`property : val = PLift H` in `{T : Type // T = PLift H}`, `T` by `e : T = PLift H` or by the
equivalence `e : T ≃ PLift H`, and a binder of such a field gives what the constraint says
(GPUCoreTest/LintHidden.lean). So `Type`, `ℕ → Type` and the field `T` of a structure with the
fields `T : Type` and `n : ℕ` are free, and `val` of that subtype is not. -/
partial def freeAt (path : List Nat) (ty : Expr) : MetaM Bool := do
  try
    withTransparency .all <| forallTelescopeReducing ty fun _ b => do
      let b ← whnf b
      let i :: rest := path | return b.isSort
      let .const k us := b.getAppFn | return false
      let env ← getEnv
      let some (.inductInfo v) := env.find? k | return false
      unless v.ctors.length == 1 && v.numIndices == 0 && !v.isRec &&
          b.getAppNumArgs == v.numParams do
        return false
      let some (.ctorInfo cv) := env.find? v.ctors.head! | return false
      let cty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams us) b.getAppArgs
      forallTelescopeReducing cty fun fs _ => do
        let some f := fs[i]? | return false
        let alone ← fs.allM fun g => do
          return g == f || !(← instantiateMVars (← inferType g)).containsFVar f.fvarId!
        return alone && (← freeAt rest (← inferType f))
  catch _ => return false

/-- The **type of an application of an opaque constant**, as the reader holds it (rule R3): the declared type `v.type` of the opaque constant `v`, at the universe levels `us`
of the application's head and at its arguments `args` (`instantiateLevelParams`, then
`instantiateForall` at transparency `.all`), so `if true then PkN else PkC` for `pack true`, with
`opaque pack (b : Bool) : if b then PkN else PkC`. `none` when a step throws, or when the result,
in `whnf` at `.all`, still binds (an application to fewer arguments than the type binds: fail
closed). -/
def appliedType? (v : OpaqueVal) (us : List Level) (args : Array Expr) : MetaM (Option Expr) := do
  try
    let t ← withTransparency .all <|
      instantiateForall (v.type.instantiateLevelParams v.levelParams us) args
    if (← withTransparency .all (whnf t)).isForall then return none
    return some t
  catch _ => return none

/-- Whether the structure `s` of a stuck projection is **abstract** at the fields `path` that the
projection reads below it (rule R3; `carriesInductive`
asks it at `[i]` for `s.i`): its `whnf`, applied or not, is a local or a metavariable (a value the
statement or a constructor binds), an application of an opaque constant whose type at that
application (`appliedType?`) is free at `path` (`freeAt`), or a projection `s'.j` of a structure
`s'` abstract at `j :: path`, as the space `S` of `S.Exec L` is when `S` is a binder. A constant whose value the reader cannot see (an `axiomInfo`: an axiom, or a
theorem or an unexposed definition of a `module` file as an importing module sees it) is not
abstract: its value may be a structure whose field is any type, `PLift` of a hang
included, and a theorem of its module may say so; round 125 read it as abstract. An opaque constant
has a value that no definition, theorem or proof can unfold, so its fields are those of a value
that only its type determines: free when the type puts no constraint on them. Audit 126 M3:
round 126 read every opaque constant as abstract, so with `opaque p : {T : Type // T = PLift H} :=
⟨PLift H, rfl⟩`, `H` a hang, a binder `h : p.val`, which gives a proof of `H` by transport along
`p.property`, carried nothing and `takesNoPremise` held of `(h : p.val) → Hangs …`; likewise a
structure with the fields `T : Type` and `e : T = PLift H`, or `e : T ≃ PLift H`
(scratch/s127/b/verify/m3-*.lean). Audit 127 M3: round 127 asked `freeAt` of the opaque
constant's declared type, under fresh binders for its arguments, so with `opaque pack (b : Bool) :
if b then PkN else PkC`, `PkN` with the fields `T : Type` and `n : ℕ` and `PkC` with `T : Type` and
`e : T = PLift H`, `(pack true).T`, a free field of a `PkN`, was read under a fresh `b`, where the
`if` does not reduce, and was not abstract (a false rejection; scratch/s128/b/verify/m3-pack.lean);
now the type is the one at the application (`appliedType?`), and `(pack false).T`, constrained by
`e`, is still not abstract. Round 127 also gave `abstractStruct` the argument `path`; this walk is
`abstractStructAt`, and `abstractStruct` keeps that type and forwards to it. -/
partial def abstractStructAt (s : Expr) (path : List Nat) : MetaM Bool := do
  let s ← whnf s
  match s.getAppFn with
  | .fvar _ | .mvar _ => return true
  | .proj _ j s' => abstractStructAt s' (j :: path)
  | .const k us => match (← getEnv).find? k with
    | some (.opaqueInfo v) => match ← appliedType? v us s.getAppArgs with
      | some t => freeAt path t
      | none => return false
    | _ => return false
  | _ => return false

/-- Whether the structure `s` is **abstract at the fields `path`** that a projection reads below
it (`abstractStructAt s path`, rule R3; at the default `path := []`: a local, a metavariable, an
application of an opaque constant whose type there is free (`freeAt []`: a type or a family of
types), or a projection of a structure abstract at that field). Its type is the one round 127 gave
it, `(s : Expr) (path : List Nat := []) : MetaM Bool` (release/R47.inventory.json, the review base
of audit 129); round 128 dropped `path` again (e735c77b, release/R48.inventory.json; 7c1b0ca3
deleted release/), which broke
a caller `abstractStruct s [0]`, and this forwarding wrapper restores it. -/
def abstractStruct (s : Expr) (path : List Nat := []) : MetaM Bool := abstractStructAt s path

mutual

/-- Whether a value of the type `ty` **carries** one of which `p` holds (`carries`), searching
with `seen`, the inductive types already read (each as its full type, parameters and indices,
with its metavariables abstracted, `abstractMVars`), and `fuel` levels of constructor fields left:
`carriesAt` from `ty` with `carriesSteps` steps. A check that throws carries such a value (fail
closed). -/
partial def carriesFrom (p : Expr → MetaM Bool) (seen : IO.Ref (Array Expr)) (fuel : Nat)
    (ty : Expr) : MetaM Bool := do
  try
    carriesAt p seen fuel carriesSteps (← instantiateMVars ty)
  catch _ => return true

/-- Whether the type `e`, with `steps` steps left, carries a value of which `p` holds
(`carriesFrom`, rule R3): `p` holds of `e`; or no step is left (fail closed); or
`e` is a function type whose result, under a local for its binder, carries one (so a function
that returns such a value carries one, at any arity); or the first of `whnfCore`,
`unfoldDefinition?` and `whnf` that changes `e` takes one step, and its result carries one; or,
at the fixpoint, where none changes `e`, so that `e` is its own `whnf`, its constructors carry one
(`carriesInductive`). So `p` is tested at every unfolding, one step at a time, and no reduction
passes a head it recognizes. Audit 117 M3: round 117 tested `p` at up to `8` unfoldings and then
at `whnf`, so a witness `famSpace.Exec ()` behind nine definitions went from the first straight to
`ToyExec` (GPUCoreTest/FootprintToys.lean), whose fields are all `ℕ`, and was none. -/
partial def carriesAt (p : Expr → MetaM Bool) (seen : IO.Ref (Array Expr)) (fuel steps : Nat)
    (e : Expr) : MetaM Bool := do
  if ← p e then return true
  if steps == 0 then return true
  if let .forallE n d b bi := e then
    return ← withLocalDecl n bi d fun x => carriesAt p seen fuel (steps - 1) (b.instantiate1 x)
  let c ← whnfCore e
  if c != e then return ← carriesAt p seen fuel (steps - 1) c
  if let some u := (← unfoldDefinition? e) then return ← carriesAt p seen fuel (steps - 1) u
  let w ← whnf e
  if w != e then return ← carriesAt p seen fuel (steps - 1) w
  carriesInductive p seen fuel e

/-- Whether the type `w`, its own `whnf`, carries a value of which `p` holds through its
constructors (`carriesFrom`, rule R3), by the head of
`w`:
* a quotient `Quot r` of a type `α` carries one when `α` does;
* an inductive type applied to its parameters and indices, not in `seen` (keyed by `w` itself, its
  metavariables abstracted), carries one when one of its constructors that is not proved unable to
  produce `w` has a field that carries one. A constructor's result type is unified with `w`
  (`isDefEq`, at transparency `.all`), each local of `w`'s indices read as an unknown; when the
  unification succeeds and the index determines each field it assigns, its fields are read at the
  arguments it gives. A field is determined there when, for some index, it is one of the
  metavariables that the constructor's index determines (`injMVars`: the index itself, or reached
  from it along at most `8` fields of constructor views after `whnf` at `.all`, each entered only
  when it is data, `isData`: the type of its type, in `whnf` at `.all`, is `Sort l` with `l` never
  zero) and the unification assigns no metavariable in `w`'s index, and the unification assigns
  none of `w`'s own metavariables either (which stand for values an outer constructor leaves open).
  Then every value of `w` that the constructor produces has those fields: `w`'s index equals the
  constructor's at it (`HEq`), so, by the injectivity of the constructors along the path, each of an
  inductive type whose sort is never `Prop` (`isData`), the field equals the part of `w`'s index the
  unification gave it,
  at every value of the unknowns. A path through a proof determines nothing, since two proofs of one
  proposition are equal whatever their fields are. A successful unification that does not determine
  its fields is undone and read as an undecided one (below), since `isDefEq` picks one solution
  where a function that is not injective (a quotient map, a constant function, `min · 1`) has
  several, and another value of the field may carry one. When the unification fails, the constructor
  is skipped only on positive
  evidence that it is unable (`cannotProduce`: at some index of one type the two differ by
  constructors or literals, `ctorClash`, which refutes the indices' equality in every model; a
  failed `isDefEq` alone is no evidence); otherwise the failure is undecided, and
  the constructor carries one when one of its fields has a type with a metavariable (a field or an
  index the unification left unsolved, on which the type may depend: fail closed) or a type that,
  with none, carries one, since such a type is the field's at every value of the constructor,
  whatever its indices are. At the depth bound, an inductive type not in `seen` with `fuel` `0`
  carries one when a constructor not proved unable to produce it has a field (fail closed). An
  inductive type in `seen` gives `false`, since its values are read where it was met, so a
  recursive or nested occurrence, as `ℕ` in `Nat.succ` or `List α` in `List.cons`, adds nothing;
* a sort, a local (a type variable of the statement, applied or not), a metavariable (a type
  variable a constructor binds, as `α` in `Σ α, α`: open item 6's residual), a projection of an
  abstract structure (`abstractStructAt` at the projected field, as `S.Exec L` at a local `S`) and
  an application of an opaque constant whose type there (`appliedType?`) is free
  (`freeAt []`: under its binders, a sort) carry nothing: they
  have no constructor, and nothing computes them further, so their values are those of a type the
  statement, the constructor or the opaque constant's type leaves abstract (an opaque constant has
  a value, but no definition, theorem or proof can unfold it); an opaque constant whose type is not
  free carries anything (fail closed), and so does a projection of an opaque structure at a field
  that another field's type mentions (`p.val` at `opaque p : {T : Type // T =
  PLift H}`);
* every other head carries one (fail closed): a definition, a matcher, a recursor, a quotient
  operation or a projection that `whnf` leaves stuck, as `Pay ?b` is with `Pay` defined by cases on
  a Boolean, is an unresolved computation, which a case analysis on what it is stuck on can resolve
  to a type that carries one; and a constant whose value the reader cannot see (an `axiomInfo`: an
  axiom, or a theorem or an unexposed definition of a `module` file as an importing module sees it)
  carries anything its type allows, since its value may be any type, `PLift` of a hang included,
  and a theorem of its module may say which (round 125 read it as an opaque
  constant, so `HT2 : Type`, an unexposed `PLift` of a hang, carried no proof, `takesNoPremise` held
  of `(h : HT2) → Hangs …` and rule R3 counted it as a companion, as it did with a field `T` of an
  unexposed structure, scratch/s126/b/verify/m2-use.lean).
Audit 117 M2: round 117 instantiated a constructor's parameters only and keyed `seen` by them, so
in `Box (famSpace.Exec ())`, with `pack {α : Type} : α → Box α` and `nat : Box ℕ`, it read `pack`'s
field at an abstract `α` and saw no execution, and at `Tag 1`, with `exec : famSpace.Exec () → Tag 0`
and `num : ℕ → Tag 1`, it read `exec`'s field, which no `Tag 1` holds (GPUCoreTest/Lint.lean).
Audit 118 H2: round 118 skipped a constructor whose unification failed whenever `w`'s indices were
closed, so `pack (b : Bool) (x : famSpace.Exec ()) : Box (flipB b)` was skipped at `Box true`,
though `pack false x` is one, and it gave `false` at every head that is no inductive type or
quotient, so a field `Pay ?b` carried nothing, though `Pay true` is `famSpace.Exec ()`. Audit 119
H1: round 119 still skipped a constructor whose unification failed at indices that are all closed
terms, so `pack : famSpace.Exec () → Box (True ∧ True)` was skipped at `Box True`, though `propext`
equates the indices and the cast of `pack x` is a `Box True` that holds `x`, and likewise at the
index `fun n => n` for `fun n => 0 + n` (`funext`) and at the type `{n : ℕ // True}` for
`{n : ℕ // True ∧ True}`; and it took any field of an undecided constructor for one that carries,
so `FlipBox true` carried a proof through `pack (b : Bool) (x : famSpace.Exec ())`, neither of whose
fields carries one (GPUCoreTest/Lint.lean). Audit 120 H1: round 120 read a constructor's fields
at the solution of every successful unification, so at `Box (q false)`, with `pack (b : Bool) (x :
Pay b) : Box (q b)` and `q` the map to the quotient of `Bool` by the full relation, it read `x` at
the one solution `b := false`, a `Pay false` with no execution, though the cast of `pack true x`
along `Quot.sound` is a `Box (q false)` that holds the execution `x : Pay true`; likewise at a
constant index map and at `min · 1` (GPUCoreTest/Lint.lean). Audit 121 H1: round 121's
`injMVars` entered proofs, so at `Box (q false) (p false)`, with `pack (b : Bool) (x : Pay b) :
Box (q b) (p b)` and `p b := ⟨b, trivial⟩ : ∃ _ : Bool, True`, it took `b` for determined by `p b`
and read `x` at `b := false`, though `p true` and `p false` are one proof and the cast of
`pack true x` is a `Box (q false) (p false)` that holds `x : Pay true`; likewise at a proof nested
in a `Subtype` value and in a `PLift` (GPUCoreTest/LintProofIndex.lean). Audit 122 H1: shift
122's `injMVars` stopped only where `isProof`, at the default transparency, saw a proof, so with
`U := Prop` irreducible it took `b` for determined by the proof index `hideP b : P`, `P : U`, and
`ctorClash` took `hideP true` and `hideP false` for different, so a constructor at `hideP true`
was skipped at `hideP false`; both now read the sort at `.all` (`isData`). -/
partial def carriesInductive (p : Expr → MetaM Bool) (seen : IO.Ref (Array Expr)) (fuel : Nat)
    (w : Expr) : MetaM Bool := do
  let w ← instantiateMVars w
  if w.isAppOfArity ``Quot 2 then return ← carriesFrom p seen fuel w.appFn!.appArg!
  let env ← getEnv
  match w.getAppFn with
  | .sort _ | .fvar _ | .mvar _ => return false
  | .proj _ i s => return !(← abstractStructAt s [i])
  | .const k us =>
    match env.find? k with
    | some (.inductInfo _) => pure ()
    | some (.opaqueInfo v) => match ← appliedType? v us w.getAppArgs with
      | some t => return !(← freeAt [] t)
      | none => return true
    | _ => return true
  | _ => return true
  let .const k _ := w.getAppFn | return true
  let some (.inductInfo iv) := env.find? k | return true
  let a ← abstractMVars w
  if (← seen.get).contains a.expr then return false
  seen.modify (·.push a.expr)
  anyBudgetM iv.ctors fun c => do
    let some (.ctorInfo cv) := env.find? c | return true
    withNewMCtxDepth do
      let (wms, _, w') ← openAbstractMVarsResult a
      let .const _ us := w'.getAppFn | return true
      let args := w'.getAppArgs
      let ps := args.extract 0 iv.numParams
      let is := args.extract iv.numParams args.size
      let fvs := (is.foldl Lean.collectFVars ({} : CollectFVars.State)).fvarIds
      let ms ← fvs.mapM fun f => do mkFreshExprMVar (← f.getType)
      let is' := is.map (·.replaceFVars (fvs.map mkFVar) ms)
      let target := mkAppN (mkAppN w'.getAppFn ps) is'
      let cty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams us) ps
      let (fs, _, r) ← forallMetaTelescopeReducing cty (some cv.numFields)
      let ri := r.getAppArgs.extract iv.numParams r.getAppNumArgs
      let det ← ri.mapM (injMVars 8)
      let s ← saveState
      let ok ← withTransparency .all (isDefEq r target)
      let unset (e : Expr) : MetaM Bool := return (← instantiateMVars e) == e
      let atSol ← if !ok then pure false else
        pure ((← wms.allM unset) && (← fs.allM fun f => do
          if ← unset f then return true
          (det.zip is').anyM fun (d, t) => return d.contains f.mvarId! && (← unset t)))
      if ok && !atSol then s.restore
      if !ok && (← cannotProduce iv.numParams r target) then return false
      if fuel == 0 then return cv.numFields != 0
      anyBudgetM fs.toList fun f => do
        let ft ← instantiateMVars (← inferType f)
        if !atSol && ft.hasMVar then return true
        carriesFrom p seen (fuel - 1) ft
end

/-- Whether a value of the type `ty` **carries** one of which `p` holds (rule R3, B174), with `fuel` levels of constructor fields (`carriesFrom`,
from no inductive type read): it satisfies `p` at every arity, as written or at any of its
unfoldings, tested one step at a time (`carriesAt`, to `carriesSteps` steps, `1024`, past which it
carries one, fail closed), or its `whnf` is a quotient of a type that carries one, or a stuck
computation (a definition, matcher, recursor or quotient operation that `whnf` cannot reduce
further, as `Pay b` with `Pay` defined by cases, fail closed), or an inductive type, of any number
of constructors, indices and recursive or nested occurrences, one of whose constructors that is not
proved unable to produce it (`carriesInductive`, `cannotProduce`) has a field that carries one, read
at the arguments the unification gives when it succeeds and the index determines each field it
assigns (`injMVars`: the field is the constructor's index or is reached from it along at most `8`
fields of constructor views after `whnf` at `.all`, each entered only when it is data, `isData`: the
type of its type, in `whnf` at `.all`, is `Sort l` with `l` never zero, at an index of the binder's
type in which the unification assigns no metavariable, and it assigns none of that type's own
metavariables; then every value of the type that the constructor produces has the field the
unification gave, by the injectivity of constructors outside `Prop`), or, when the unification
succeeds without determining them or is undecided (no constructor or literal clash at an index,
`ctorClash`; a failed `isDefEq` alone proves nothing), a field whose type has a metavariable (fail
closed) or a field whose type, with none, carries one, as `PLift q` carries a proof of `q`, `{n : ℕ
// n < 0}` one of `n < 0`, `CudaObs S` one of its `group_equivalence`, `S.Exec L ⊕ ℕ` and `List
(S.Exec L)` an execution, and `Box (S.Exec L)`, through `pack {α} : α → Box α`, one, while `ℕ`,
`Bool`, an inductive type with no constructor and `Tag 1`, whose `exec` field only a `Tag 0` holds,
carry nothing. Each inductive type, as its full type, is read once, and at the depth bound `fuel`
`0` an inductive type with a constructor not proved unable to produce it and with a field carries
one (fail closed), as a check that throws does. A sort, a type variable (a local or, open item
6's residual, a metavariable a constructor binds), a projection of an abstract structure at the
projected field (`abstractStructAt`: of a local, or of an opaque constant whose type at its
application, `appliedType?`, leaves the field free, `freeAt`) and an opaque type (an application of
an opaque constant whose type there is, under its binders, a sort) carry nothing; an axiom, and any other opaque constant, carry anything (fail closed). B174: round 115 read the type as written only, so neither a
premise `PLift q` nor a witness `Unit → S.Exec L` was seen. Audit 116 M2: round 116 read only
structures (one constructor, no index, no recursion) and gave `false` at any other inductive type,
so a witness `S.Exec L ⊕ S.Exec L` was none. Audit 117 M2: round 117 read a constructor's fields at
the type's parameters only, so a witness `Box (S.Exec L)` was none, and `Tag 1` carried `exec`'s
execution. Audit 117 M3: round 117 tested `8` unfoldings and then `whnf`, so a witness behind nine
definitions was none. Audit 118 H2: round 118 skipped a constructor whose unification with a type
of closed indices failed, though it was undecided, so `Box true` with `pack (b : Bool) (x : S.Exec
L) : Box (flipB b)` was none, and gave `false` at every stuck head, so a field `Pay ?b` was none.
Audit 119 H1: round 119 skipped a constructor whose unification failed at indices that are all
closed terms, so `Box True` with `pack : S.Exec L → Box (True ∧ True)`, whose indices `propext`
equates, was none; it is skipped now only on a clash. Audit 120 H1: round 120 read the fields at
the solution of every successful unification, so `Box (q false)` with `pack (b : Bool) (x : Pay b) :
Box (q b)`, at a quotient map `q` with `q true = q false`, was read at `b := false` only and was
none, though `pack true x`, cast, holds `x : Pay true`. Audit 121 H1: round 121 took a field
for determined through a proof, so `Box (q false) (p false)`, with a second index `p b :=
⟨b, trivial⟩ : ∃ _ : Bool, True`, was read at `b := false` and was none, though `p true` and
`p false` are one proof. Audit 122 H1: round 122 classified proofs by `isProof`, which reads the
sort at the default transparency, so with `U := Prop` irreducible the same box at `hideP b : P`,
`P : U`, was read at `b := false`, and a constructor at `hideP true` was skipped at `hideP false`
on a clash of two equal proofs; both checks now ask the sort at `.all` (`isData`). A reading: a
type that an execution space's `Exec` or `Launch` reduces to, such as
GPUCoreTest/FootprintToys.lean's `ToyExec`, is read by itself, not as an execution, since the
type does not name the space. -/
def carries (p : Expr → MetaM Bool) (fuel : Nat) (ty : Expr) : MetaM Bool := do
  carriesFrom p (← IO.mkRef #[]) fuel ty

/-- Whether the statement `t` takes no premise (rule R3, B174):
no binder of it carries a proof (`carries`, with `4` levels of constructor fields), so none is,
unfolds to (at any step, to `carriesSteps`), returns or holds in a field of a constructor that can
produce it of an inductive type, at any of those levels, a value that is not data (`isData` of a
local of the type: its sort, in `whnf` at `.all`, is never zero), so also a value of a type of
sort `Sort u` (fail closed). B174: round 115 asked only that no binder be a proposition, so
`(h : PLift q)` took none. Round 124 (audit 123 M8's other sites): round 123 asked `isProp`, at the
default transparency, so with `U := Prop` made `@[irreducible]`, `(h : QX X)`, `QX` an inductive
family into `U` with no field, took none (GPUCoreTest/LintAlias.lean). -/
def takesNoPremise (t : Expr) : MetaM Bool :=
  forallTelescope t fun xs _ => xs.allM fun x => do
    return !(← carries (fun ty => withLocalDeclD `p ty fun p => do return !(← isData p)) 4
      (← inferType x))

/-- Whether the statement `t` takes no witness (rule R3, audit 110 H1, B174): no binder of it carries a launch or an execution (`carries` at
`hangWitnessTypes`, with `4` levels of constructor fields), so none is, unfolds to (at any step, to
`carriesSteps`), returns or holds in a field of a constructor that can produce it of an inductive
type, at any of those levels, one, and a proof of `t` that applies an introduction rule of a hang
applies it at a witness it builds, not at one it is given. B174: round 115 read the binder's type as
written only, so `(X : Unit → S.Exec L)` was none. Audit 116 M2: round 116 read only structures, so
`(X : S.Exec L ⊕ S.Exec L)` was none. Audit 117 M2 and M3: round 117 read fields at parameters only
and tested `8` unfoldings, so `(X : Box (S.Exec L))` and `X` behind nine aliases of `S.Exec L` were
none. -/
def takesNoWitness (t : Expr) : MetaM Bool :=
  forallTelescope t fun xs _ => xs.allM fun x => do
    return !(← carries (fun e => return e.getAppFn.constName?.any hangWitnessTypes.contains) 4
      (← inferType x))

/-- Whether the statement `t`, concluding with `Hangs` or `HangsAtTops`, is an **introduction rule
of a hang at the clause `c`** (rule R3): it takes no supplied hang
(`takesSuppliedHang`), it takes a witness, a launch or execution (`hangWitnessTypes`) that its
conclusion does not use, every premise of it is about the witnesses alone (`aboutWitnessesAlone`),
and one of them asserts `c` of a witness (`assertsClauseOf`, with `8` unfoldings), as
`launchOrder_countermodel` asserts `LaunchOrderGuaranteed` of its execution. Audit 109 H3: shift
109 asked no premise to be about the witnesses, so `(h : ReadBeforeArrive X ∧ False)` introduced
any hang. Audit 143 H1: the premises are read together too (`aboutWitnessesAll`: one choice of the
witnesses for all of them); until round 144 each was read alone.
A premise is a binder that is not data (`isData`; audit 123 M8, round 124: round 123 asked
`isProp`, at the default transparency, so at an `@[irreducible]` alias of `Prop` a premise was
none; GPUCoreTest/LintAlias.lean). -/
def introducesHangAt (c : Name) (t : Expr) : MetaM Bool := do
  if ← takesSuppliedHang t then return false
  forallTelescope t fun xs body => do
    let body ← instantiateMVars body
    let wit ← xs.filterMapM fun x => do
      let ty ← instantiateMVars (← inferType x)
      return if (ty.getAppFn.constName?.any hangWitnessTypes.contains) &&
        !body.containsFVar x.fvarId! then some x.fvarId! else none
    if wit.isEmpty then return false
    let props ← xs.filterM fun x => do return !(← isData x)
    let about ← aboutWitnessesAll wit (← props.mapM inferType)
    if !about then return false
    anyBudgetM props.toList fun x => do assertsClauseOf c wit 8 (← inferType x)

/-- The parts that the propositions `ps` supply (rule R3, audit GPU-15), with `fuel` unfoldings,
passed to `k` with the variables of the existentials read: each proposition at reducible
transparency, and, when it is a conjunction, the parts of both sides; when an existential, the
parts of its body at a fresh variable; when a structure with one constructor, no index and no
recursion, the parts of each of its fields that is a proposition; and, with `fuel` left, the parts
of its unfolding (`unfoldDefinition?`, a clause included). -/
partial def withPremiseParts (fuel : Nat) (ps : List Expr) (acc vs : Array Expr)
    (k : Array Expr → Array Expr → MetaM Bool) : MetaM Bool := do
  match ps with
  | [] => k acc vs
  | p :: ps =>
    let p ← whnfR (← instantiateMVars p)
    let acc := acc.push p
    if p.isAppOfArity ``And 2 then
      return ← withPremiseParts fuel (p.appFn!.appArg! :: p.appArg! :: ps) acc vs k
    if p.isAppOfArity ``Exists 2 then
      let body := p.appArg!
      let .forallE n t _ bi ← whnf (← inferType body) | return ← withPremiseParts fuel ps acc vs k
      return ← withLocalDecl n bi t fun x =>
        withPremiseParts fuel (body.beta #[x] :: ps) acc (vs.push x) k
    if let some c := p.getAppFn.constName? then
      if let some (.inductInfo v) := (← getEnv).find? c then
        if v.ctors.length == 1 && v.numIndices == 0 && !v.isRec &&
            p.getAppNumArgs == v.numParams then
          if let some (.ctorInfo cv) := (← getEnv).find? v.ctors.head! then
            let ty ← instantiateForall (cv.type.instantiateLevelParams cv.levelParams
              p.getAppFn.constLevels!) p.getAppArgs
            return ← forallTelescope ty fun fs _ => do
              let fts ← fs.filterMapM fun f => do
                let ft ← inferType f
                return if ← isProp ft then some ft else none
              withPremiseParts fuel (fts.toList ++ ps) acc vs k
    if fuel > 0 then
      if let some q ← (try unfoldDefinition? p catch _ => pure none) then
        return ← withPremiseParts (fuel - 1) (q :: ps) acc vs k
    withPremiseParts fuel ps acc vs k

/-- The conjunction `p` as its conjuncts, right-nested as Lean elaborates `a ∧ b ∧ c`. -/
partial def conjuncts (p : Expr) : Array Expr :=
  if p.isAppOfArity ``And 2 then #[p.appFn!.appArg!] ++ conjuncts p.appArg! else #[p]

/-- The conditions of the hang `h`, an application `Hangs Sem Sp PM`, at the execution `x` of a
launch `L` (rule R3): `Hangs` unfolded at `L` and `x`, as its two memberships
`L ∈ Sp.admits` and `x ∈ Sem.execs L` and its conjuncts `x.Maximal`, `PM.Fair x`,
`¬ S.complete x` and `¬ S.killed x`, in this order; `none` when `h` or the type of `x` does not
read so. -/
def hangConditions (h x : Expr) : MetaM (Option (Array Expr)) := do
  let some l := (← instantiateMVars (← inferType x)).consumeMData.getAppArgs.back? | return none
  let some e ← unfoldDefinition? h | return none
  let e ← whnfR e
  unless e.isAppOfArity ``Exists 2 do return none
  let e ← whnfR (e.appArg!.beta #[l])
  unless e.isAppOfArity ``And 2 do return none
  let adm := e.appFn!.appArg!
  let e ← whnfR e.appArg!
  unless e.isAppOfArity ``Exists 2 do return none
  let e ← whnfR (e.appArg!.beta #[x])
  unless e.isAppOfArity ``And 2 do return none
  return some (#[adm, e.appFn!.appArg!] ++ conjuncts e.appArg!)

/-- The components of the hang `h`, an application `Hangs Sem Sp PM`, at the execution `x` of a
launch `L` (rule R3, audit GPU-15): its conditions at `x` (`hangConditions`) after the two
memberships `L ∈ Sp.admits` and `x ∈ Sem.execs L`, that is, `x.Maximal`, `PM.Fair x`,
`¬ S.complete x` and `¬ S.killed x`; `none` when `h` or the type of `x` does not read so. -/
def hangComponents (h x : Expr) : MetaM (Option (Array Expr)) := do
  return (← hangConditions h x).map fun cs => cs.extract 2 cs.size

/-- Whether the premises `hs` **supply the hang `h` at the execution `x`** (rule R3): every condition of `h` at `x` (`hangConditions`: `L ∈ Sp.admits`, `x ∈ Sem.execs L`,
`x.Maximal`, `PM.Fair x`, `¬ S.complete x` and `¬ S.killed x`) is, up to definitional equality, a
part that a premise supplies (`withPremiseParts`, with `16` unfoldings), so the hang is at `x`.
It fails closed: a hang whose conditions cannot be read at `x`, or a check that throws, is not
supplied. -/
def suppliesHangAt (h x : Expr) (hs : Array Expr) : MetaM Bool := do
  try
    let some cs ← hangConditions h x | return false
    withPremiseParts 16 hs.toList #[] #[] fun parts _ =>
      cs.allM fun c => anyBudgetM parts.toList fun q =>
        (try isDefEq q c catch ex => if budgetThrow ex then throw ex else pure false)
  catch _ => return false

/-- Whether the statement `t`, concluding with `Hangs Sem Sp PM`, **receives its hang** (rule R3,
audit GPU-15): at one of its executions `x`, a binder or the variable of an existential that a
premise reads, every component of the hang (`hangComponents`: `x.Maximal`, `PM.Fair x`,
`¬ S.complete x`, `¬ S.killed x`) is, up to definitional equality, a part that a premise supplies
(`withPremiseParts`, with `16` unfoldings), so its proof can project the hang from its premises
and use nothing else, as `launchOrder_countermodel`'s does. It fails closed: a hang whose
components cannot be read at an execution, or a check that throws, is received. A residual (STATE
D75): a component supplied under an implication or a definition that does not unfold is not
read, and the proof is not read, so a statement that could derive a component and receives every
one is received.
A premise is a binder that is not data (`isData`; audit 123 M8, round 124: round 123 asked
`isProp`, at the default transparency, so at an `@[irreducible]` alias of `Prop` a premise was
none; GPUCoreTest/LintAlias.lean). -/
def receivesHang (t : Expr) : MetaM Bool := do
  try
    forallTelescope t fun xs body => do
      let body ← instantiateMVars body
      unless body.isAppOfArity ``Hangs 4 do return false
      let hs ← (← xs.filterM fun x => do return !(← isData x)).mapM fun x => do
        instantiateMVars (← inferType x)
      withPremiseParts 16 hs.toList #[] #[] fun parts vs => do
        let execs ← (xs ++ vs).filterM fun x => do
          return (← instantiateMVars (← inferType x)).consumeMData.isAppOf ``ExecSpace.Exec
        anyBudgetM execs.toList fun x => do
          let some comps ← hangComponents body x | return true
          comps.allM fun c => anyBudgetM parts.toList fun q =>
            (try isDefEq q c catch ex => if budgetThrow ex then throw ex else pure false)
  catch _ => return true

/-- The types of the witnesses of a separation (rule R3, audit GPU-15): a launch, an execution or
an agent. The names are those of `ExecSpace`'s fields. -/
def sepWitnessTypes : List Name := hangWitnessTypes ++ [`GPUCore.ExecSpace.Agent]

/-- Whether the statement `t` is **a separation at the clause `c`** (rule R3, audit GPU-15), as
`launchOrder_separates` is: it concludes with `Hangs Sem Sp PM ∧ ¬ M.Fair X`, a hang under `PM`
whose execution `X`, a binder, is not fair under the progress model `M`, an application of a
constant `k` whose footprint (`footprintExpr`) holds `c`; it takes no supplied hang
(`takesSuppliedHang`); no premise reaches `k` (`reachesAny`), so the unfairness under `M` is not
supplied; no binder has a provably empty type (`provablyEmpty`; B147: it would hold
vacuously); its witnesses are its binders that are a launch, an execution or an agent
(`sepWitnessTypes`) and that `Hangs Sem Sp PM` does not use, `X` among them; every premise is
about the witnesses alone (`aboutWitnessesAlone`), they may hold together at one choice of the
witnesses (`aboutWitnessesAll`, audit 143 H1: until round 144 each was read alone), and one asserts
`c` of them (`assertsClauseOf`, with `8` unfoldings); the premises supply the hang at `X` (`suppliesHangAt`: every condition of
`Hangs Sem Sp PM` at `X`, its launch admitted, `X` an execution of it, maximal, fair under `PM`,
neither complete nor killed); and the hang is over no PTX 9.5 contract or execution space
(`hangClaimOverPTX`), which a hang over is stated as `HangsAtTops`. So the hang under `PM` is
excluded under `M`, which reads `c`, at an execution of which `c` is asserted: `c`, a guarantee,
is what the hang needs to be absent. Audit 112 H1: `Hangs` is an existential, and round 112 did
not tie its execution to `X`, so a separation whose premises supplied the hang at another
execution `Y` and the unfairness at `X` counted, though no execution was shown to hang and be
excluded. A reading (REDESIGN.md 2 R3 names a companion `Hangs` or `Fails` declaration): the
proof is not read, so `¬ M.Fair X` is not checked to follow from the assertion of `c` rather than
from another field of `M`; and a conclusion that states the hang and the unfairness in one
existential is not read. That the premises can hold together is not checked here but by
`premisesCertified`, which `establishesHangAt` asks of a separation too.
A premise is a binder that is not data (`isData`; audit 123 M8, round 124: round 123 asked
`isProp`, at the default transparency, so at an `@[irreducible]` alias of `Prop` a premise was
none; GPUCoreTest/LintAlias.lean). -/
def separatesAt (c : Name) (t : Expr) : MetaM Bool := do
  if ← takesSuppliedHang t then return false
  forallTelescope t fun xs body => do
    let body ← instantiateMVars body
    unless body.isAppOfArity ``And 2 do return false
    let hang := body.appFn!.appArg!
    let unfair := body.appArg!
    unless hang.isAppOfArity ``Hangs 4 && unfair.isAppOfArity ``Not 1 do return false
    let p := unfair.appArg!
    unless p.getAppFn.isConstOf ``ProgressModel.Fair do return false
    let some x := p.getAppArgs.back? | return false
    let some m ← p.getAppArgs.findM? fun a => do
        return (← whnfR (← inferType a)).isAppOf ``ProgressModel
      | return false
    let .const k _ := m.getAppFn | return false
    unless (← footprintExpr m).contains c do return false
    if ← xs.anyM fun y => do
        let ty ← instantiateMVars (← inferType y)
        if ← isProp ty then return false
        return (← provablyEmptyS ty) != .unproved then
      return false
    let wit ← xs.filterMapM fun y => do
      let ty ← instantiateMVars (← inferType y)
      return if (ty.getAppFn.constName?.any sepWitnessTypes.contains) &&
        !hang.containsFVar y.fvarId! then some y.fvarId! else none
    unless x.isFVar && wit.contains x.fvarId! do return false
    let tys ← (← xs.filterM fun y => do return !(← isData y)).mapM fun y => do
      instantiateMVars (← inferType y)
    if ← reachesAny [k] tys then return false
    unless ← aboutWitnessesAll wit tys do return false
    unless ← anyBudgetM tys.toList (assertsClauseOf c wit 8) do return false
    unless ← suppliesHangAt hang x tys do return false
    return !(← hangClaimOverPTX (← mkForallFVars xs hang))

/-- The **existential closure of the premises** of the statement `t` (rule R3):
`∃ x₁ … xₖ, P₁ ∧ … ∧ Pₙ`, where `x₁ … xₖ` are the binders of `t` that are no propositions, in
order, and `P₁ … Pₙ` the types of those that are, in order, right-nested (`True` when there is
none). It holds exactly when some instance of the binders meets every premise. `none` when the
type of a binder or a premise mentions a premise, which the closure cannot state. -/
def premiseClosure (t : Expr) : MetaM (Option Expr) :=
  forallTelescope t fun xs _ => do
    let mut vs : Array Expr := #[]
    let mut tys : Array Expr := #[]
    let mut ps : Array FVarId := #[]
    for x in xs do
      let ty ← instantiateMVars (← inferType x)
      if ps.any ty.containsFVar then return none
      if ← isProp ty then
        ps := ps.push x.fvarId!
        tys := tys.push ty
      else vs := vs.push x
    let mut e := tys.back?.getD (mkConst ``True)
    for q in tys.pop.reverse do e := mkApp2 (mkConst ``And) q e
    for v in vs.reverse do e ← mkAppM ``Exists #[← mkLambdaFVars #[v] e]
    return some e

/-- The axioms a certificate may use (rule R3): Lean's three standard axioms. -/
def standardAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- Whether every local of the term `e` **has a value** (rule R3): with `e`'s
metavariables instantiated, each local that `e` names is a `let` of the local context, dependent or
not, whose value has this property in turn. So `e` reads no hypothesis: with its `let`s
substituted it is closed. `false` at a local missing from the context, as at one without a value. -/
partial def localsHaveValues (e : Expr) : MetaM Bool := do
  for x in (collectFVars {} (← instantiateMVars e)).fvarIds do
    let some d := (← getLCtx).find? x | return false
    let some v := d.value? (allowNondep := true) | return false
    unless ← localsHaveValues v do return false
  return true

/-- `instancesInstantiate` with at most `fuel` normalizations of the head (rule R3): at a binder (`forallE`), instance search must find `Nonempty` of its type by trusted evidence
whose locals have values, and the body is read at `Classical.ofNonempty` of it; an annotation and a
`let` are read through (a `let` at its value). Any other head is put in `whnf` at transparency
`.all`, which unfolds every definition (reducible, instance, default and `@[irreducible]` ones
alike: Lean's `canUnfoldDefault` returns `true` at `.all`) and never a theorem, an `opaque`
constant or an axiom (`getUnfoldableConst?` unfolds definitions only); when that reveals a binder,
it is read as one, at one unit of `fuel`. So a binder behind an `abbrev`, a `def`, an
`@[irreducible] def`, a chain of them or a `let` of one is a binder. A head that is no binder in
`whnf` at `.all` is instantiated only when it is a sort or an application of an inductive type (as
`True`, `n = n`, `Nonempty α`), which no value of its locals makes a binder. Any other head fails
closed: a recursor, a `match` or a `casesOn` stuck at a value (a binder's
`Classical.ofNonempty` value, a local), a projection of one, a local or a metavariable applied, an
`opaque` constant and an axiom (an imported definition that its module does not expose is one) may each be a function type at some value or unfolding that `whnf` does not show,
so it instantiates nothing. `false` when `fuel` runs out (fail closed). Audit 135 M1: until shift
136 any such head but an axiom's was instantiated, so `∀ b : Bool, Bool.rec (motive := fun _ =>
Prop) (Empty → False) (PEmpty → False) b`, whose body at either value is a binder over a type with
no value, was instantiated, and `premisesCertified` certified a theorem stating it, and so did a
`match`, `Bool.casesOn`, `Nat.rec` and a projection `s.P` of a structure variable
(scratch/s136/b/verify/m1.lean, GPUCoreTest/LintKernel.lean). -/
partial def instancesInstantiateAt (fuel : Nat) (t : Expr) : MetaM Bool := do
  match ← instantiateMVars t with
  | .mdata _ e => instancesInstantiateAt fuel e
  | .letE _ _ v b _ => instancesInstantiateAt fuel (b.instantiate1 v)
  | .forallE _ d b _ =>
    let u ← getLevel d
    let some i ← synthInstance? (mkApp (mkConst ``Nonempty [u]) d) | return false
    let i ← instantiateMVars i
    unless (← trustedEvidence i) && (← localsHaveValues i) do return false
    instancesInstantiateAt fuel
      (b.instantiate1 (mkApp2 (mkConst ``Classical.ofNonempty [u]) d i))
  | e =>
    let w ← withTransparency .all (whnf e)
    if w.isForall then
      if fuel == 0 then return false
      return ← instancesInstantiateAt (fuel - 1) w
    -- audit 135 M1: only a sort or an inductive type is shown to bind nothing
    if w.isSort then return true
    let .const k _ := w.getAppFn | return false
    let some (.inductInfo _) := (← getEnv).find? k | return false
    return true

/-- Whether instance search **instantiates the binders** of the statement `t` (rule R3): for each binder in order, at the values chosen for the binders before it, instance search
finds `Nonempty` of its type, by an instance that is trusted evidence (`trustedEvidence`: every
constant it names, and the value of every `let` local it names, uses no axiom but Lean's three, and
the kernel accepts it as a safe definition, `kernelAcceptsSafe`) and whose locals all have values
(`localsHaveValues`), and the binder is read at `Classical.ofNonempty` of it. So some instance of
every binder exists, and the conclusion of a theorem stating `t` holds there. Annotations and `let`s
on the way are read through (a `let` at its value). A statement with no binder is instantiated. It
fails closed: a search that fails or throws instantiates nothing. Audit 132 H2: until round 133
the instance's axioms were checked and its safety was not, so an `unsafe` instance
`Nonempty Empty` whose value applies an `unsafe` self-recursive `loop : Unit → False` (which names
no axiom) instantiated `∀ _ : Empty, False` (scratch/s133/b/verify/h2.lean). Audit 133 H3: until
round 134 the axioms of the constants the instance names were checked and its locals were not, so a
local instance `let inst : Nonempty Empty := sorryAx _`, one whose value names a fresh `axiom`, and
a binder `[Nonempty Empty]` of the caller's context each instantiated `Empty → False`, and so did
that statement under an annotation or a `let`, which read as no binder
(scratch/s134/b/verify/h3.lean, GPUCoreTest/LintKernel.lean). A local instance with an honest
value (`⟨⟨2, rfl⟩⟩ : Nonempty {n : ℕ // n * n = 4}`) still instantiates. Audit 134 M1: until
round 135 any other head was read as no binder, so a statement `Hidden` with `abbrev Hidden :=
Empty → False` (or a plain `def`, an `@[irreducible] def`, a chain of two definitions, or a `let`
of one) was instantiated, and `premisesCertified` certified a theorem stating it
(scratch/s135/b/verify/m1.lean); now such a head is normalized (`instancesInstantiateAt`, with
`64` normalizations). Audit 135 M1: until round 136 a normalized head that was no binder and no
axiom was instantiated, so a binder behind a stuck `Bool.rec`, `match`, `casesOn`, `Nat.rec` or
projection was not read (scratch/s136/b/verify/m1.lean); now only a sort or an inductive type is
instantiated there, and every other head fails closed. -/
def instancesInstantiate (t : Expr) : MetaM Bool :=
  instancesInstantiateAt 64 t

/-- The existential that the proposition `p` states at its head up to definitional equality, if
any (rule R3, audit 115 M3, audit 116 M3, B185): `p` after up to `fuel` head unfoldings
(`whnfCore`, then `unfoldDefinition?`) when one of them is `Exists`; else, when those stop or
`fuel` runs out, its `whnf` at the ambient transparency when that is `Exists`; else, when that
`whnf` stops at an `@[irreducible]` definition, the existential that the definition's unfolding
states (one head unfolding at `.all` transparency, then this reading again), so that a theorem
that states the closure of premises through an alias, an `abbrev`, a `def` or an
`@[irreducible] def` of it, at any depth, is read. The `fuel` unfoldings are only a fast path.
Every step is a reduction, so the existential returned is definitionally equal to `p`; it is the
form that `premisesCertified` matches against the closure with `isDefEq` at the ambient
transparency and then at `.all`. A head with no unfolding (`opaque`, an axiom, a theorem, a
constructor) gives none.
Audit 115 M3: round 115 read the statement as written, so such a theorem was no certificate.
Audit 116 M3: round 116 stopped after `fuel` unfoldings, so a certificate behind `fuel + 1`
definitions was none. B185: `whnf` at the default transparency does not unfold an
`@[irreducible]` definition, so a certificate stated through one was none
(scratch/s119/b/verify/N6-irr.lean, scratch/s120/b/verify/B185-irr.lean). -/
partial def statesExists (fuel : Nat) (p : Expr) : MetaM (Option Expr) := do
  let p ← whnfCore p
  if p.isAppOfArity ``Exists 2 then return some p
  if fuel != 0 then
    if let some q ← unfoldDefinition? p then return ← statesExists (fuel - 1) q
  let w ← whnf p
  if w.isAppOfArity ``Exists 2 then return some w
  let .const k _ := w.getAppFn | return none
  unless (← getReducibilityStatus k) matches .irreducible do return none
  let some q ← withTransparency .all (unfoldDefinition? w) | return none
  statesExists fuel q

/-- Whether the binders and premises of `m` are **certified satisfiable** (rule R3): instance search instantiates every binder of `m`
(`instancesInstantiate`, which a statement with no binder meets), or a theorem of any module of the
environment, the current one included, states, up to definitional equality, the existential closure
of `m`'s premises (`premiseClosure`, at fresh universe levels; its head read by `statesExists`, with
`8` unfoldings, then `whnf`, then an `@[irreducible]` head unfolded, and the existential it reaches
matched with `isDefEq` at the ambient transparency or, when that fails, at `.all`), and its proof
uses no axiom but `propext`, `Classical.choice` and `Quot.sound` (`Lean.collectAxioms`, which reads
the axioms Lean records for an imported theorem, whose proof an importing module may see as an
axiom) and is a safe constant to the kernel (`kernelAcceptsSafe` of the constant, audit 132 H2: a
definition that a module does not expose is exported as an axiom, `unsafe` when the definition is
not safe, and its recorded axioms are read from its body, so the kernel's check that a safe
definition may name it is what rules out an `unsafe` or `partial` one). Either gives an instance
of every binder of `m` at which every premise holds, so `m`'s conclusion holds at that instance: for
a separation, the hang and the unfairness at one execution;
for a hang, a launch that the specification admits (`Hangs`, like `HangCert`, states it) and an
execution of it that hangs. Audit 115 M3: round 115 read only the modules that import `m`'s module
and only a theorem whose statement was an existential as written, so a module importing `m` and the
certificate's module, which does not import `m`'s, and a certificate stated through an `abbrev` gave
no certificate. Audit 116 M3: round 116 gave up on a candidate after `8` unfoldings, so a
certificate behind nine definitions gave none. It reads statements only, so it gives one verdict
wherever `m` and the certificate are in the environment. It fails closed: a closure that cannot be
stated, or a check that throws, certifies nothing. B185: a candidate stated through an
`@[irreducible]` definition was none, as `isDefEq` at the default transparency does not unfold it;
`statesExists` unfolds such a head. B185's rest: the existential reached was matched at
the ambient transparency only, which does not unfold an irreducible definition below its head, so a
certificate stating a premise through one was none (scratch/s122/b/verify/B185-rest.lean); a failed
match is now tried again at `.all` transparency, which is still definitional equality. An opaque
constant is never unfolded, so a closure that matches only through one is not certified (fail
closed). -/
def premisesCertified (m : Name) : MetaM Bool := do
  try
    let env := (← getEnv).setExporting false
    let some ci := env.find? m | return false
    if ← withoutModifyingState (try instancesInstantiate ci.type catch _ => pure false) then
      return true
    let t := ci.type.instantiateLevelParams ci.levelParams
      (← ci.levelParams.mapM fun _ => mkFreshLevelMVar)
    let some goal ← premiseClosure t | return false
    let mut cands : Array Name := env.constants.foldStage2 (fun ns n _ => ns.push n) #[]
    for d in env.header.moduleData do cands := cands ++ d.constNames
    for k in cands do
      let some v := env.find? k | continue
      unless v matches .thmInfo _ | .axiomInfo _ do continue
      if v.type.consumeMData.isForall then continue
      let ty := v.type.instantiateLevelParams v.levelParams
        (← v.levelParams.mapM fun _ => mkFreshLevelMVar)
      let some e ← withoutModifyingState (try statesExists 8 ty catch _ => pure none) | continue
      unless ← withoutModifyingState (try isDefEq e goal catch _ => pure false) <||>
          withoutModifyingState
            (try withTransparency .all (isDefEq e goal) catch _ => pure false) do
        continue
      if (← Lean.collectAxioms k).all standardAxioms.contains &&
          (← kernelAcceptsSafe (.const k (v.levelParams.map mkLevelParam))) then
        return true
    return false
  catch _ => return false

/-- `e` under its leading binders, `let`s, `have`s and annotations, beta-reduced at its head, and
under the casts `Eq.mpr`, `Eq.mp`, `cast` and `id` that `unfold`, `rw` and `show` leave, at their
last argument (rule R3): the application whose head names the declaration a proof
applies last. Loose bound variables are left in place, since only the head is read. -/
partial def proofHead (e : Expr) : Expr :=
  match e with
  | .lam _ _ b _ => proofHead b
  | .letE _ _ v b _ => proofHead (b.instantiate1 v)
  | .mdata _ b => proofHead b
  | _ =>
    let f := e.getAppFn
    if f.isLambda then proofHead e.headBeta
    else if f.isConstOf ``letFun && e.getAppNumArgs == 4 then
      proofHead (mkApp e.appArg! e.appFn!.appArg!).headBeta
    else if (f.constName?.any [``Eq.mpr, ``Eq.mp, ``cast, ``id].contains) &&
        e.getAppNumArgs > 0 then proofHead e.appArg!
    else e

/-- Whether the statement `t` is a **closed hang at the clause `c`** (rule R3): it
takes no premise (`takesNoPremise`: no binder carries a proof, B174), and the footprint of the
statement itself
(`footprintExpr`; not of its proof) holds `c`, so the semantics, specification or progress model
it is a hang of reads `c`, as the toy space of `launch_order_hangs` is complete exactly when
`LaunchOrder` holds (GPUCoreTest/FootprintToys.lean). A reading: the statement is not checked
to hang because of `c`, so a closed hang of a semantics that reads `c` in a field the hang does not
use counts too. That some instance of its binders exists is not checked here but by
`premisesCertified`, which `establishesHangAt` asks of a closed hang too. -/
def closedHangAt (c : Name) (t : Expr) : MetaM Bool := do
  return (← takesNoPremise t) && (← footprintExpr t).contains c

/-- Whether `m` **establishes a hang at the clause `c`** (rule R3), with `fuel`
steps: `m` is `@[stratum L]`, concludes with `Hangs` or `HangsAtTops`, has no R6 violation
(`ruleR6`), and one of: its statement is an introduction rule of a hang at `c`
(`introducesHangAt`) and it is `applied`; or its statement is a closed hang at `c`
(`closedHangAt`: no premise, and the statement itself reads `c`); or it takes no supplied hang, no
premise and no witness (`takesNoWitness`) and its proof applies last (`proofHead`) a declaration
other than `m` that establishes a hang at `c`, whose premises the application so discharges at a
witness it builds. Audit 110 H1: an introduction rule counted by itself unless it received its
hang, so `(h : ReadBeforeArrive X ∧ X ≠ X) : Hangs …` over a specification with no hang counted,
since its premises were about its witness alone; an introduction rule is conditional, so it now
counts only where a declaration that takes no premise and no witness applies it, which discharges
its premises at an instantiated witness. So a hang is **independently established** when no
supplied hang is assumed and every premise is about the witnesses alone, and **for the denied
clause** when the
clause is asserted of its witness, or read by the statement of a hang that assumes nothing
(round 109 let a premise hold a hang or `False` beside the assertion, and let the
third kind keep premises, so an introduction rule with undischarged premises counted): a transfer `HangsAtTops F Sp PM → HangsAtTops F Sp PM`
is neither, and a hang whose statement does not read `c` and whose proof mentions `c` only in an
unused implication, `have _ : ∀ X, c X → True := …`, before returning another hang, is not for
`c`. Audit GPU-15: an introduction rule that receives its hang (`receivesHang`) counted only
when `applied`, that is, as the declaration a premise-free proof applies (since audit 110 H1,
every introduction rule does); and a fourth kind, when not `applied`, is a `@[stratum E]` or
`@[stratum L]` separation at `c` (`separatesAt`) whose premises are certified satisfiable
(`premisesCertified`). Audit 114 H3: a separation counted by its statement alone, so one that
also took `hbad : X ≠ X`, which no execution meets, counted (STATE D75, which this supersedes;
scratch/s115/b/verify/R114-H3.lean); its premises now need a certificate, a theorem stating their
existential closure, which instantiates an execution, launch and observations at which the hang
and the unfairness hold. The second and the fourth read statements only, so they give one verdict
in `m`'s module and in a module that imports it, the fourth given the certificate in the
environment; the third reads the proof, which an importing module may not see, and then gives
`false`, and the first counts only through the third. Audit 115 H4: a closed hang counted by its
statement alone, so one taking `z : {n : ℕ // n < 0}`, over a specification that admits no launch,
counted (scratch/s116/b/verify/R115-H4.lean); the second and the third kinds, unless `applied`
(where the declaration that applies them is certified), now need their binders certified
inhabited too (`premisesCertified`), so the hang holds at some instance of them. B174: the second
and third kinds take no binder that carries a proof, and the third none that carries a launch or
execution (`carries`). A check that throws gives `false`. -/
partial def establishesHangAt (c m : Name) (fuel : Nat) (applied : Bool := false) :
    MetaM Bool := do
  try
    let env ← getEnv
    let some ci := (env.setExporting false).find? m | return false
    if !applied && [some `L, some `E].contains (stratumOf? env m) &&
        conclusionHead? ci.type == some ``And then
      return (← separatesAt c ci.type) && (← premisesCertified m)
    unless stratumOf? env m == some `L do return false
    unless (conclusionHead? ci.type).any [``Hangs, hangsAtTops].contains do return false
    unless (← ruleR6 m ci (some `L)).isEmpty do return false
    if ← introducesHangAt c ci.type then return applied
    if ← takesSuppliedHang ci.type then return false
    if ← closedHangAt c ci.type then return applied || (← premisesCertified m)
    if fuel == 0 then return false
    unless ← takesNoPremise ci.type do return false
    unless ← takesNoWitness ci.type do return false
    unless applied || (← premisesCertified m) do return false
    let some v := ci.value? (allowOpaque := true) | return false
    let .const g _ := (proofHead v).getAppFn | return false
    if g == m then return false
    establishesHangAt c g (fuel - 1) true
  catch _ => return false

/-- The companions of the clause `c` that `n` reaches, denied or derived from a denied entry (rule
R3): the declarations of `n`'s module whose footprint holds `c` and that establish a hang at `c`
(`establishesHangAt`, with `4` steps), of stratum L or, as a separation, E. Audit 107 H4: any
stratum and R6's verdict counted, so an E copy of a hang, or an L hang that R6 rejects,
discharged R3 (an E declaration counts now only as a separation, `separatesAt`). Audit 108 H4:
any R6-clean L hang whose footprint holds `c` counted, so a circular transfer and a hang that
mentions `c` only in an unused implication did. Audit 110 H1 and audit 112 H1: an introduction
rule counted by itself and a separation whose hang was at another execution counted; a companion
now exhibits one execution that hangs and that the progress model reading `c` excludes, or applies
an introduction rule at a witness it builds. Audit 114 H3: a separation whose premises no
execution meets counted; its premises are now certified satisfiable (`premisesCertified`).
Audit 115 H4: a closed hang whose binders no value meets counted; its binders, and those of the
third kind, are now certified inhabited too. -/
def companions (n c : Name) : MetaM (Array Name) := do
  let env ← getEnv
  (declsOf env (moduleOf env n)).filterM fun m => do
    unless [some `L, some `E].contains (stratumOf? env m) do return false
    unless (← footprint m).contains c do return false
    establishesHangAt c m 4

/-- The statements that rule R7 reads as hardware statements when their semantics is hardware
admission `Hw C N` (REDESIGN.md 2 R7, 4.1; audit GPU-07), each with its arity and the index of its
progress model when it takes one: `Unconditional Sem Sp` (a U statement), and `Terminates`,
`TerminatesOrKilled` and `NoLivenessUB`, which take a progress model, so are L statements. A hang
(`Hangs`, `HangsAtTops`) is none of them: it is existential, a countermodel, and needs no
applicability (4.1, `Hangs.hw`). -/
def hwShapes : List (Name × Nat × Option Nat) :=
  [(``Unconditional, 3, none), (``Terminates, 4, some 3), (``TerminatesOrKilled, 4, some 3),
    (``NoLivenessUB, 5, some 3)]

/-- The head of `e` and the index of its progress model, when `e` is of a shape of `hwShapes`. -/
def hwShape? (e : Expr) : Option (Name × Option Nat) :=
  hwShapes.findSome? fun (k, n, i) => if e.isAppOfArity k n then some (k, i) else none

/-- The claims of the conclusion `e` of a shape of `hwShapes` (rule R7): `e` unfolded at its head
(`unfoldHeadUntil`) until it is of such a shape or a conjunction, and both sides of a conjunction
read so. Other connectives are not read. -/
partial def hwClaims (e : Expr) : MetaM (Array Expr) := do
  let e ← unfoldHeadUntil (fun e => (hwShape? e).isSome || e.isAppOfArity ``And 2) 64 e
  if e.isAppOfArity ``And 2 then
    return (← hwClaims e.appFn!.appArg!) ++ (← hwClaims e.appArg!)
  return if (hwShape? e).isSome then #[e] else #[]

/-- The scope of the UB of the contract `c` (REDESIGN.md 4.1) as rule R7 reads it: `some true`
when `c.ubScope` reduces (`whnf`, default transparency) to `.perInput`, `some false` when it
reduces to `.perExecution`, and `none` when it reduces to neither (a contract that is a variable,
or a definition whose body is not exposed) or the check throws. The names are not resolved here,
since GPUCore/Contract.lean imports this file. -/
def ubPerInput? (c : Expr) : MetaM (Option Bool) := do
  try
    let s ← whnf (← mkAppM `GPUCore.Contract.ubScope #[c])
    if s.isConstOf `GPUCore.UBScope.perInput then return some true
    if s.isConstOf `GPUCore.UBScope.perExecution then return some false
    return none
  catch _ => return none

/-- Whether `p` is the applicability premise of the contract `c` at the specification `sp`
(rule R7, REDESIGN.md 4.1): `p` is `∀ L ∈ sp.admits, c.Applies L`, up to definitional equality at
default transparency (`false` when the check throws). -/
def isApplicability (c sp p : Expr) : MetaM Bool := do
  try
    let some s := (← whnf (← inferType sp)).getAppArgs[0]? | return false
    withLocalDeclD `L (← mkAppM `GPUCore.ExecSpace.Launch #[s]) fun l => do
      let mem ← mkAppM ``Membership.mem #[← mkAppM `GPUCore.Spec.admits #[sp], l]
      let want ← mkForallFVars #[l] (← mkArrow mem (← mkAppM `GPUCore.Contract.Applies #[c, l]))
      isDefEq p want
  catch _ => return false

/-- Whether the premises `hs` discharge the applicability of the contract `c` by the R-MIXED-RAW
route (rule R7, REDESIGN.md 4.1, `Unconditional.applies_raw`): `c` unfolds at its head
(`unfoldHeadUntil`) to `C.raw N`, and some premise is the raw U statement
`Unconditional (Ax C N) sp`, which discharges `(C.raw N).Applies` at every admitted launch. -/
def rawApplicability (c sp : Expr) (hs : Array Expr) : MetaM Bool := do
  try
    let c ← unfoldHeadUntil (·.isAppOfArity `GPUCore.Contract.raw 4) 64 c
    unless c.isAppOfArity `GPUCore.Contract.raw 4 do return false
    let ax ← mkAppM `GPUCore.Ax #[c.getAppArgs[2]!, c.getAppArgs[3]!]
    let want ← mkAppM ``Unconditional #[ax, sp]
    anyBudgetM hs.toList fun h => do isDefEq (← inferType h) want
  catch _ => return false

/-- The semantics `sem` as `Ax C N` or `Hw C N` of a contract (`semCtors`; rule R7):
`sem` unfolded at its head (`unfoldHeadUntil`) when that gives one; otherwise the first of
`Hw ?C ?N` and `Ax ?C ?N`, with fresh metavariables, that is definitionally equal to `sem` at
default transparency and leaves none unassigned, so a semantics stated through a helper, such as
`⟨hardwareExecs C N, C.Race, N⟩` with `hardwareExecs C N := (Hw C N).execs`, is read as `Hw C N`;
`none` when neither is, or the check throws. The names are not resolved here, since
GPUCore/Contract.lean imports this file. -/
def semOfContract? (sem : Expr) : MetaM (Option Expr) := do
  let s ← unfoldHeadUntil (argOfApp? semCtors · |>.isSome) 64 sem
  if (argOfApp? semCtors s).isSome then return some s
  for k in [`GPUCore.Hw, `GPUCore.Ax] do
    let r ← try
        withNewMCtxDepth do
          let f ← mkConstWithFreshMVarLevels k
          let (args, _, _) ← forallMetaTelescopeReducing (← inferType f)
          let e := mkAppN f args
          if ← withTransparency .default (isDefEq e sem) then
            let e ← instantiateMVars e
            pure (if e.hasMVar then none else some e)
          else pure none
      catch _ => pure none
    if r.isSome then return r
  return none

/-- Whether the semantics `sem` reaches hardware admission `GPUCore.Hw` (`reachesAnyIn` through the
modules that import `Hw`'s, `modulesImporting`; rule R7): it or a definition it
uses, transitively, mentions `Hw`. -/
def reachesHw (sem : Expr) : MetaM Bool := do
  let reach := modulesImporting ((← getEnv).setExporting false) `GPUCore.Hw
  reachesAnyIn reach [`GPUCore.Hw] #[sem]

/-- Whether `p` is a `NoLivenessUB` companion of an L hardware statement over `Hw c n` at the
specification `sp` and, when given, the progress model `pm` (rule R7, REDESIGN.md 2 R7, 4.1):
`p` unfolds at its head (`unfoldHeadUntil`) to `NoLivenessUB Sem sp' pm' V` whose `Sem` reads as
`Ax c' n'` or `Hw c' n'` (`semOfContract?`, at its head or up to definitional equality) with `c'`, `n'`, `sp'` and `pm'` definitionally equal to `c`, `n`, `sp` and `pm`. -/
def isLivenessCompanion (c n sp : Expr) (pm : Option Expr) (p : Expr) : MetaM Bool := do
  try
    let p ← unfoldHeadUntil (·.isAppOfArity ``NoLivenessUB 5) 64 p
    unless p.isAppOfArity ``NoLivenessUB 5 do return false
    let a := p.getAppArgs
    let some sem ← semOfContract? a[1]! | return false
    unless ← (isDefEq sem.getAppArgs[2]! c <&&> isDefEq sem.getAppArgs[3]! n <&&>
        isDefEq a[2]! sp) do return false
    match pm with
    | some pm => isDefEq a[3]! pm
    | none => return true
  catch _ => return false

/-- The violations of rule R7's second half by the declaration `n` of stratum `st` and type `t`
(REDESIGN.md 2 R7, 4.1; audit GPU-07: only the first half, a statement that reaches `NoLivenessUB`
is `@[stratum L]`, was checked, so a U statement `Unconditional (Hw C N) Sp` over a `.perInput`
contract with no applicability premise, and an L one with no `NoLivenessUB` companion, passed).
Each claim of the conclusion of a shape of `hwShapes` (`hwClaims`) is read: its semantics is
unfolded at its head until it is `Ax C N` or `Hw C N` (`semCtors`). A raw claim, over `Ax`, is no
hardware statement. A semantics that is neither once unfolded at its head is read up to
definitional equality (`semOfContract?`), whether or not it reaches `Hw`; when it is neither so
either, it is no hardware statement unless it reaches `Hw` (`reachesHw`), and then it is rejected,
since its contract cannot be read (R7 fails closed). Audit 112 M1: round 112 failed closed only at
a semantics that named `Hw` once unfolded at its head, so
`Unconditional ⟨hardwareExecs C N, C.Race, N⟩ Sp`, with `hardwareExecs C N := (Hw C N).execs`, was
read as no hardware statement and passed with no applicability premise. Audit 114 M1: round 114
tried definitional equality only at a semantics that reaches `Hw`, so `Hw C N`'s execution set
written out as a literal, `⟨fun L => {X | S.admissible N X ∧ (∀ l ∈ C.survives, C.Holds l X) ∧
(C.Applies L → C.Consistent X)}, C.Race, N⟩`, which names no `Hw`, was skipped
(scratch/s115/b/verify/R114-M1.lean, R114-M1-L.lean). Over `Hw c n`, the scope of `c`'s UB is read
(`ubPerInput?`); unless it is `.perExecution`, so also when R7 cannot decide it, the statement
takes the applicability premise `∀ L ∈ Sp.admits, c.Applies L` (`isApplicability`) or a raw U
statement that discharges it on the R-MIXED-RAW route (`rawApplicability`; so
`Unconditional.hw_raw` passes with no premise beyond its raw U statement), and an L statement (a
claim that takes a progress model, or any claim of a `@[stratum L]` declaration) takes a
`NoLivenessUB` companion over `Ax c n` or `Hw c n` at the same specification and the claim's
progress model (`isLivenessCompanion`). -/
def ruleR7Hw (n : Name) (st : Option Name) (t : Expr) : MetaM (Array String) :=
  forallTelescope t fun xs body => do
    let hs ← xs.filterM fun x => do isProp (← inferType x)
    let mut out := #[]
    for claim in ← hwClaims (← instantiateMVars body) do
      let some (k, pmIdx) := hwShape? claim | continue
      let a := claim.getAppArgs
      let mut sem ← unfoldHeadUntil (argOfApp? semCtors · |>.isSome) 64 a[1]!
      unless (argOfApp? semCtors sem).isSome do
        match ← semOfContract? a[1]! with
        | some s => sem := s
        | none =>
          unless ← reachesHw a[1]! do continue
          out := out.push s!"R7: {n} concludes with {k} over a semantics that reaches hardware \
            admission Hw but is not Ax or Hw of a contract, once unfolded at its head or up to \
            definitional equality, so its contract cannot be inspected; R7 fails closed \
            (REDESIGN.md 4.1)"
          continue
      if sem.isAppOfArity `GPUCore.Ax 4 then continue
      unless sem.isAppOfArity `GPUCore.Hw 4 do continue
      let c := sem.getAppArgs[2]!
      let nn := sem.getAppArgs[3]!
      let sp := a[2]!
      let pm := pmIdx.map (a[·]!)
      let scope ← ubPerInput? c
      if scope == some false then continue
      let cs ← ppExpr c
      let sps ← ppExpr sp
      let why := if scope == some true then "whose UB voids the whole input (its ubScope is \
          .perInput)" else "whose ubScope R7 cannot decide (it reduces to neither .perInput nor \
          .perExecution), so R7 reads it as .perInput"
      unless (← anyBudgetM hs.toList fun h => do isApplicability c sp (← inferType h)) ||
          (← rawApplicability c sp hs) do
        out := out.push s!"R7: {n} concludes with {k} over hardware admission under the contract \
          {cs}, {why}, and takes no applicability premise ∀ L ∈ {sps}.admits, ({cs}).Applies L \
          (REDESIGN.md 4.1)"
      if pm.isSome || st == some `L then
        unless ← (anyBudgetM hs.toList fun h => do isLivenessCompanion c nn sp pm (← inferType h)) do
          let pms ← match pm with
            | some pm => do pure s!"the progress model {← ppExpr pm}"
            | none => pure "the progress model it names"
          out := out.push s!"R7: {n} is an L hardware statement, {k} over hardware admission \
            under the contract {cs}, {why}, and names no NoLivenessUB companion: a premise \
            NoLivenessUB over Ax or Hw of that contract at the same numeric interpretation, with \
            the specification {sps} and {pms} (REDESIGN.md 2 R7)"
    return out

/-- The violations of rules R1-R7 by the declaration `n`, each as its message. -/
def lintDecl (n : Name) : MetaM (Array String) := do
  let env ← getEnv
  let some ci := env.find? n | throwError "lint_strata: unknown declaration {n}"
  let st := stratumOf? env n
  let fp ← footprint n
  let clauses := fp.filterMap fun c => (clauseEntries? env c).map (c, ·)
  let mut out := #[]
  -- R1
  if st == some `U then
    let live := fp.filter (livenessOnlyExt.isTagged env)
    unless live.isEmpty do
      out := out.push s!"R1: {n} is @[stratum U] and reaches liveness-only {commaNames live}"
    for (c, es) in clauses do
      if livenessOnlyExt.isTagged env c then continue
      let kinds := ordered entryKinds (es.toList.map (·.kind))
      if kinds.contains "prog" then
        out := out.push s!"R1: {n} is @[stratum U] and reaches the clause {c}, of kind \
          {", ".intercalate kinds}, a progress or availability clause"
      else if kinds.contains "res" && !(resourceSafetyExt.isTagged env c &&
          es.any fun e => tierName e.ev == "stated" || tierName e.ev == "example") then
        out := out.push s!"R1: {n} is @[stratum U] and reaches the clause {c}, of kind res, \
          which is not a stated resource-safety rule or release condition"
    for (c, _) in clauses do
      if livenessOnlyExt.isTagged env c then continue
      for (a, e) in clauseAncestors env c do
        let t := tierName e.ev
        if e.kind == "prog" then
          out := out.push s!"R1: {n} is @[stratum U] and reaches the clause {c}, derived from \
            the entry {a}, of kind prog, a progress or availability entry"
        else if e.kind == "res" && !(resourceSafetyExt.isTagged env c &&
            (t == "stated" || t == "example" || t == "derived")) then
          out := out.push s!"R1: {n} is @[stratum U] and reaches the clause {c}, derived from \
            the entry {a}, of kind res, and the clause is not a stated resource-safety rule or \
            release condition"
        let live := (entryHolders env a).filter (livenessOnlyExt.isTagged env)
        unless live.isEmpty do
          out := out.push s!"R1: {n} is @[stratum U] and reaches the clause {c}, derived from \
            the entry {a} of the liveness-only {commaNames live}"
    if fp.contains memFairLaw then
      out := out.push s!"R1: {n} is @[stratum U] and reaches the memory-fairness law {memFairLaw}"
  -- R2
  out := out ++ ruleR2 env n clauses
  -- R3
  for (c, es) in clauses do
    let direct := es.any (tierName ·.ev == "denied")
    let denied := (clauseAncestors env c).filter (tierName ·.2.ev == "denied")
    if direct || !denied.isEmpty then
      if (← companions n c).isEmpty then
        let noComp := s!"its module {moduleOf env n} has no companion of it: a @[stratum L] Hangs \
          or HangsAtTops declaration without an R6 violation that reaches it and establishes a \
          hang at it, with no hang claim in its binders, and either no premise, binders \
          certified inhabited and a statement that reads it, or no premise, no launch or \
          execution among its binders, binders certified inhabited and a proof that applies such \
          a declaration or an introduction rule of a hang at it, one whose premises are about a \
          launch or execution it takes alone and one of which asserts it of them (a binder is a \
          premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 \
          steps), returns or holds in a field of a constructor that can produce it, of any \
          inductive type and to 4 levels, a proof, or a launch or execution; binders are certified \
          inhabited when there is none, when instance search finds Nonempty of each in turn, or \
          when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it \
          and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, \
          with no hang claim and no binder of a provably empty type in its binders, no premise \
          that reaches M, premises that supply every condition of the hang at X, and premises \
          about a launch, execution or agent it takes alone, X among them, one of which asserts \
          it of them, and a theorem of any module that states, up to definitional equality, the \
          existential closure of its premises, so that they hold together (a \
          reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)"
        if direct then
          out := out.push s!"R3: {n} reaches the denied clause {c}, and {noComp}"
        for (a, _) in denied do
          out := out.push s!"R3: {n} reaches the clause {c}, derived from the denied entry {a}, \
            and {noComp}"
  -- R4
  for (c, es) in clauses do
    for e in es do
      if let .measured x := e.ev then
        let missing := emptyFields x
        unless missing.isEmpty do
          out := out.push s!"R4: {n} reaches the clause {c}, whose measured entry {e.id} cites \
            an experiment without {", ".intercalate missing}"
    for (a, e) in clauseAncestors env c do
      if let .measured x := e.ev then
        let missing := emptyFields x
        unless missing.isEmpty do
          out := out.push s!"R4: {n} reaches the clause {c}, derived from the measured entry \
            {a}, which cites an experiment without {", ".intercalate missing}"
  for (c, _) in clauses do
    if let some keys := clauseKeys? env c then
      if keys.isEmpty then
        out := out.push s!"R4: {n} reaches the numeric clause {c}, which names no operation key"
      for (k, missing) in keys do
        unless missing.isEmpty do
          out := out.push s!"R4: {n} reaches the numeric clause {c}, whose operation key {k} \
            lacks {", ".intercalate missing.toList}"
  -- R5
  if statedTextExt.isTagged env n then
    for (c, es) in clauses do
      let ts := tiersOf es
      unless ts.any (["stated", "example", "derived"].contains ·) &&
          !ts.any (["reading", "denied"].contains ·) do
        out := out.push s!"R5: {n} is @[stated_text] and reaches the clause {c}, with the tiers \
          {braces ts}"
      for (a, e) in clauseAncestors env c do
        let t := tierName e.ev
        unless ["stated", "example", "derived"].contains t do
          out := out.push s!"R5: {n} is @[stated_text] and reaches the clause {c}, derived from \
            the entry {a}, of the tier {t}"
      for e in es do
        if let some why ← derivationGap #[c] e (clauseAncestors env c) then
          out := out.push s!"R5: {n} is @[stated_text] and reaches the clause {c}, whose derived \
            entry {e.id} is not derived: {why}"
      for (a, e) in clauseAncestors env c do
        if let some why ← derivationGap (entryHolders env a) e (clauseAncestors env c) then
          out := out.push s!"R5: {n} is @[stated_text] and reaches the clause {c}, derived from \
            the entry {a}, which is not derived: {why}"
    let targets := clauses.filter fun (_, es) =>
      es.any (tierName ·.ev == "derived") &&
        !es.any fun e => ["stated", "example"].contains (tierName e.ev)
    for why in ← useGaps n targets do
      out := out.push s!"R5: {n} is @[stated_text] and {why}"
  -- R6
  out := out ++ (← ruleR6 n ci st)
  -- R7
  if st != some `L && (← footprintExpr ci.type).contains ``NoLivenessUB then
    out := out.push s!"R7: {n} has a statement that reaches NoLivenessUB and is not @[stratum L]"
  out := out ++ (← ruleR7Hw n st ci.type)
  return out

/-- The declarations of the current module with a stratum or `@[stated_text]`, sorted. -/
def taggedHere (env : Environment) : Array Name :=
  let ns := (stratumExt.getEntries env).map (·.1) ++ statedTextExt.getEntries env
  ns.eraseDups.toArray.qsort Name.lt

/-- `#lint_strata n₁ … nₙ` checks rules R1-R7 on the named declarations (`lintDecl`);
`#lint_strata` checks every declaration of the current module with a stratum or
`@[stated_text]`. -/
syntax (name := lintStrata) "#lint_strata" (ppSpace ident)* : command

/-- Elaborate `#lint_strata`: an error for each violation, or an information message when there
is none; each declaration checked at the default budgets (`withDefaultBudgets`). -/
@[command_elab lintStrata] def elabLintStrata : CommandElab := fun stx => do
  let ids := stx[1].getArgs
  let names ← if ids.isEmpty then pure (taggedHere (← getEnv))
    else ids.mapM fun id => liftCoreM <| realizeGlobalConstNoOverloadWithInfo id
  let mut count := 0
  for n in names do
    let msgs ← withDefaultBudgets <| liftTermElabM <| lintDecl n
    for m in msgs do logError m
    count := count + msgs.size
  if count == 0 then
    logInfo s!"lint_strata: {names.size} declaration{if names.size == 1 then "" else "s"}, \
      no violation"

/-- The import cone of the module that defines `@[clause]` (GPUCore/Footprint.lean): that module,
every imported module that imports it, directly or not, and the current module when it imports
one of them, in the order of `Environment.allImportedModuleNames`. Only these modules can reach a
clause. -/
def releaseCone (env : Environment) : Array Name := Id.run do
  let root := moduleOf env ``clauseEntries?
  let names := env.allImportedModuleNames
  let mut cone : NameSet := ({} : NameSet).insert root
  let mut grew := true
  while grew do
    grew := false
    for i in [0:names.size] do
      let m := names[i]!
      if cone.contains m then continue
      let imps := (env.header.moduleData[i]?.map (·.imports)).getD #[]
      if imps.any (cone.contains ·.module) then
        cone := cone.insert m
        grew := true
  let here := env.header.imports.any (cone.contains ·.module)
  return names.filter cone.contains ++ (if here then #[env.mainModule] else #[])

/-- The release-wide check of the declaration `n` (REDESIGN.md 2: the rules run over the
released declarations): `none` when `n` is not subject to it; otherwise its violations. A private
declaration is not released (`#lint_strata` checks a module's own). A declaration with a stratum
or `@[stated_text]` is checked by rules R1-R7 (`lintDecl`), and only a `@[stratum L]` hang that R6
accepts is the R3 companion of a denied clause (`companions`). An untagged released theorem
(`isReleasedTheorem`: every exported theorem, with or without declaration ranges, whatever its
name; a released theorem that uses a private one reaches its clauses) whose footprint holds a
clause is checked by R2, and is rejected as unclassified unless there is a declaration `p` that
Lean marks it as generated for (`generatedFor?`) or that it is spelled as
abstracted out of (`abstractedFor?`), such that `p` is not private, has a stratum
or `@[stated_text]`, and has a footprint that holds every clause the theorem reaches.

The condition is the same for both, since neither mark is out of a command's
reach: a command that calls `addDecl` can give a theorem the name of a constructor theorem with
no declaration ranges (GPUCoreTest/ReleaseToys.lean `PredC.mk.injEq`), and a source theorem
`p.proof_1` that a source definition `p` uses looks like a proof that Lean abstracts out of `p`.
So a theorem is waived only where `p` is checked itself, by R1-R7, over a footprint that holds
the theorem's clauses, and nothing that the theorem reaches escapes classification. A theorem
that Lean generates for, or abstracts out of, an untagged declaration `p` is rejected as
unclassified when it reaches a clause, and the remedy is to tag `p`. Such theorems are the
equation lemmas of an untagged definition or matcher, the constructor theorems of an untagged
constructor, the projections of an untagged structure, and the proofs abstracted out of an
untagged definition.

R2 skips no theorem: a contradicted or retracted clause is a defect wherever a released theorem
reaches it, and a theorem Lean generated for a type or a definition built on such a clause rests
on it as much as a user's does. Only the unclassified diagnostic is waived, since a generated
theorem has no stratum of its own to declare. -/
def lintRelease (n : Name) : MetaM (Option (Array String)) := do
  let env ← getEnv
  if isPrivateName n then return none
  if (stratumOf? env n).isSome || statedTextExt.isTagged env n then return some (← lintDecl n)
  unless isReleasedTheorem env n do return none
  let fp ← footprint n
  let clauses := fp.filterMap fun c => (clauseEntries? env c).map (c, ·)
  if clauses.isEmpty then return none
  let r2 := ruleR2 env n clauses
  for p in [generatedFor? env n, abstractedFor? env n].filterMap id do
    if !isPrivateName p && ((stratumOf? env p).isSome || statedTextExt.isTagged env p) then
      let fpp ← footprint p
      if clauses.all (fpp.contains ·.1) then return some r2
  return some (r2.push s!"unclassified: {n} reaches the clauses \
    {commaNames (clauses.map (·.1))} and has no stratum and no @[stated_text]")

/-- `#lint_release p₁ … pₙ` runs the release-wide check `lintRelease` on every declaration of
every module of `releaseCone` whose name starts with one of the prefixes `pᵢ`, or of every
module of the cone when none is given. -/
syntax (name := lintReleaseCmd) "#lint_release" (ppSpace ident)* : command

/-- Elaborate `#lint_release`: an error for each violation, or, when there is none, an
information message with the modules checked, the number of their declarations, and the number
subject to the check; each declaration checked at the default budgets (`withDefaultBudgets`). -/
@[command_elab lintReleaseCmd] def elabLintRelease : CommandElab := fun stx => do
  let env ← getEnv
  let pre := stx[1].getArgs.map (·.getId)
  let mods := (releaseCone env).filter fun m => pre.isEmpty || pre.any (·.isPrefixOf m)
  let mut total := 0
  let mut checked := 0
  let mut count := 0
  for m in mods do
    for n in declsOf env m do
      total := total + 1
      let some msgs ← withDefaultBudgets <| liftTermElabM <| lintRelease n | continue
      checked := checked + 1
      for msg in msgs do logError msg
      count := count + msgs.size
  if count == 0 then
    logInfo s!"lint_release: {mods.size} module{if mods.size == 1 then "" else "s"} \
      ({commaNames mods}), {total} declarations, {checked} checked, no violation"

end GPUCore
