module

public import GPUCore.MachineAdmission

/-!
# Float admission reads the reply

`Exec.AdmittedBy` (GPUCore/MachineAdmission.lean) judges the word that a float event's reply
carries, the value that `Follows` hands the agent's next step. Audit 105 H2's counterexample
(scratch/s106/a/verify/R105-H2.lean) was one float event whose exact result is NaN, whose reply is
`+0` and whose profile word is the canonical NaN: the judgment before, of the profile word, admitted
it (it is `Exec.ProfileAdmittedBy` now), and the step after the event received `+0`.

The fixtures are over `fV f`, one agent whose words and replies are the words of a format `f`, and
`fSem f`, one float operation then an exit; `fX f y φ L` is the execution whose float event replies
`y` and whose profile word is `φ`, and `fD f k₀` decodes a reply as its word, under the rules
`fN f` (each key's result in `f`, the rule `exact`). At every format, `fX f y φ L` is admitted
exactly when `y` is a NaN (`fX_admittedBy_iff`), whatever `φ`; its profile admission holds exactly
when `φ` is a NaN (`fX_profileAdmittedBy_iff`). Instances at binary32 and bfloat16: the old
mismatch (reply `+0`, profile NaN) is no longer admitted though its profile is, and the event
replying the canonical NaN is admitted. Audit GPU-05's rest: `fX f y φ L`'s decoded profile is
admissible in the sense of `Num.Profile.Admissible` exactly when `y` is a NaN
(`fX_admissible_iff`, through `Exec.admittedBy_iff_admissible`), with instances at binary32 (the
mismatch's decoded profile is not admissible) and bfloat16 (the NaN reply's is).

Audit 106 M3: the decoding is trusted, not checked. `fDc f k₀ c` is `fD f k₀` with every reply
carrying the constant `c`; under it `fX f y φ L` is admitted exactly when `c` is a NaN, whatever
the reply `y` (`fX_admittedBy_const_iff`), so at binary32 and bfloat16 the decoding whose every
reply carries the canonical NaN admits the delivered `+0` at the exact result NaN, which `fD`
does not admit (`constNaN_admits_posZero`).

Audit GPU-05's rest, at the machine: `machineSpace` admits an execution when its
observations do and every float event's reply is admitted under the observations' decoding
(`MachineObs.decode`). `fObs f D` are observations of `fSem f` that admit every execution and
decode by `D`; under them `machineSpace` admits `fX f y φ L` exactly when `D` does
(`fObs_admissible_iff`). `zD f k₀` is `fD f k₀` for the deterministic operation whose exact result
is the finite `0`; at every format the machine over `fObs f (zD f k₀)` admits `fX f y φ L` exactly
when `y` is finite of value `0` (`fObs_zD_iff`, through `machineSpace_admissible_iff_profile`), and
over `fObs f (fD f k₀)` exactly when `y` is a NaN (`fObs_fD_iff`). Regressions at binary32 and
bfloat16: the right word `+0` of the zero operation is admitted and the wrong words, the canonical
NaN and `+∞`, are rejected (`zero_op_judged`); the audit 105 H2 mismatch is rejected by the machine
and the NaN reply admitted (`nan_op_judged`). Before, observations with `admissible _ _ := True`
made `machineSpace` admit all of them (scratch/s113/b/verify/GPU-05.lean). The machine computes no
float: the decoding gives the exact result and the word, and the rule judges.
-/

@[expose] public section

namespace GPUCore.Tests.MachineFloat

open GPUCore FloatLib.Floats.Formats.BinaryInterchange
  FloatLib.Floats.Formats.BinaryInterchange.FloatFormat

/-- One agent; words and replies are the words of the format `f`; one float operation key. -/
abbrev fV (f : FloatFormat) : Vocab where
  Agent := Unit
  Scope := Unit
  ScopeId := Unit
  scopeOf _ _ _ := none
  incl := .exact
  Path := Unit
  Alloc := Unit
  memKind _ := .device
  translate _ _ := ∅
  Instr := Unit
  granule _ _ _ := 1
  Access := Unit
  Loc := Unit
  Val := Unit
  reads _ := ∅
  writes _ _ := none
  FenceReq := Unit
  Domain := Unit
  SyncObj := Unit
  CollRole := Unit
  Participation := Unit
  JobReq := Unit
  JobId := Unit
  Resource := Unit
  OpKey := Unit
  Word := Model f
  LaunchEdge := Unit
  Reply := Model f
  readReply _ _ := none
  readReply_congr _ _ _ _ := rfl
  SyncInst := Unit
  JobFail := Unit
  Payload := Unit

/-- A float operation without operands, then an exit. -/
abbrev fSem (f : FloatFormat) : ThreadSem (fV f) where
  Prog := Unit
  TState := ℕ
  init _ _ _ := 0
  step _ s _ := if s = 0 then .ok (1, .float () []) else .ok (2, .exit)
  initMem _ _ _ := ()

/-- The execution of `fSem f` at `L` whose one event is the float operation, with the reply `y`
and the profile word `φ`. -/
def fX (f : FloatFormat) (y φ : Model f) (L : Launch) : Exec (fSem f) () L where
  E := Unit
  ev _ := .step () (.float () []) (some y)
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sync _ := ∅
  land _ := none
  Φ _ := φ
  follows := by
    refine ⟨fun _ => 0, fun _ n => if n = 0 then 0 else 1,
      fun _ n => if n = 0 then none else some y, fun _ => ⟨rfl, rfl⟩,
      fun a n hn => ?_, ⟨.of_injective fun _ _ _ => rfl, fun _ _ _ _ _ => iff_of_false id (lt_irrefl _)⟩,
      fun e a r y he => ?_, fun e a f he => (by cases he), fun _ _ h => False.elim h,
      fun _ _ he => (by cases he)⟩
    · have : n ≠ 0 := fun h => hn () rfl h.symm
      simp [this]
    · cases he
      exact ⟨rfl, rfl⟩
  readsFrom := ⟨fun _ _ _ h => False.elim h, fun _ _ _ _ he => (by cases he)⟩

/-- The decoding of `fV f`: the key `k₀`, the exact result NaN, a machine word of `f` is itself,
and a reply carries itself. -/
noncomputable def fD (f : FloatFormat) (k₀ : Num.OpKey) : FloatDecode (fV f) where
  key _ := k₀
  exact _ _ := .nan
  word g w := by classical exact if h : f = g then some (h ▸ w) else none
  result y := some y

/-- The rules: every key's result in the format `f`, under the rule `exact`. -/
def fN (f : FloatFormat) : NumRules := fun _ => ⟨f, .exact⟩

/-- `fD f k₀` decodes a word of `f` as itself (every format, key and word). -/
theorem fD_word (f : FloatFormat) (k₀ : Num.OpKey) (w : Model f) :
    (fD f k₀).word f w = some w := by
  simp [fD]

/-- The rule `exact` admits a word at the exact result NaN exactly when it is a NaN (every format
and word). -/
theorem exact_nan_iff (f : FloatFormat) (w : Model f) :
    (Num.NumRule.exact : Num.NumRule f).AdmitsOver .nan w ↔ w.isNaN = true :=
  ⟨fun h => by cases h with | leafNaN _ h => exact h, fun h => .leafNaN trivial h⟩

/-- **The reply decides admission** (every format, key, reply, profile word and
launch): `fX f y φ L` is admitted by `fD f k₀` under `fN f` exactly when its reply `y` is a NaN,
whatever its profile word `φ`. -/
theorem fX_admittedBy_iff (f : FloatFormat) (k₀ : Num.OpKey) (y φ : Model f) (L : Launch) :
    (fX f y φ L).AdmittedBy (fD f k₀) (fN f) ↔ y.isNaN = true := by
  refine ⟨fun h => ?_, fun h e a k args y' he => ?_⟩
  · obtain ⟨x, w, hx, hw, hr⟩ := h () () () [] (some y) rfl
    obtain rfl : y = x := Option.some_inj.mp hx
    obtain rfl : y = w := Option.some_inj.mp ((fD_word f k₀ y).symm.trans hw)
    exact (exact_nan_iff f y).1 hr
  · cases he
    exact ⟨y, y, rfl, fD_word f k₀ y, (exact_nan_iff f y).2 h⟩

/-- **The profile decides profile admission** (every format, key, reply, profile word and
launch): `fX f y φ L`'s profile admission (`Exec.AdmittedBy` before audit 105 H2) holds exactly
when its profile word `φ` is a NaN, whatever its reply `y`. -/
theorem fX_profileAdmittedBy_iff (f : FloatFormat) (k₀ : Num.OpKey) (y φ : Model f)
    (L : Launch) : (fX f y φ L).ProfileAdmittedBy (fD f k₀) (fN f) ↔ φ.isNaN = true := by
  refine ⟨fun h => ?_, fun h e a k args y' he => ?_⟩
  · obtain ⟨w, hw, hr⟩ := h () () () [] (some y) rfl
    obtain rfl : φ = w := Option.some_inj.mp ((fD_word f k₀ φ).symm.trans hw)
    exact (exact_nan_iff f φ).1 hr
  · exact ⟨φ, fD_word f k₀ φ, (exact_nan_iff f φ).2 h⟩

/-- **Regression (every key and launch, at binary32).** The verify file's mismatch,
the reply `+0` and the profile word the canonical NaN at the exact result NaN, is not admitted,
though its profile admission holds (as `Exec.AdmittedBy` did before). -/
theorem mismatch_binary32 (k₀ : Num.OpKey) (L : Launch) :
    ¬ (fX binary32 (Model.posZero binary32) (Model.canonicalNaN binary32) L).AdmittedBy
        (fD binary32 k₀) (fN binary32) ∧
      (fX binary32 (Model.posZero binary32) (Model.canonicalNaN binary32) L).ProfileAdmittedBy
        (fD binary32 k₀) (fN binary32) :=
  ⟨fun h => absurd ((fX_admittedBy_iff _ _ _ _ _).1 h) (by decide),
    (fX_profileAdmittedBy_iff _ _ _ _ _).2 (by decide)⟩

/-- **Regression (every key and launch, at bfloat16).** The mismatch at bfloat16:
the reply `+0` with the canonical NaN as profile word is not admitted, though its profile is. -/
theorem mismatch_bfloat16 (k₀ : Num.OpKey) (L : Launch) :
    ¬ (fX bfloat16 (Model.posZero bfloat16) (Model.canonicalNaN bfloat16) L).AdmittedBy
        (fD bfloat16 k₀) (fN bfloat16) ∧
      (fX bfloat16 (Model.posZero bfloat16) (Model.canonicalNaN bfloat16) L).ProfileAdmittedBy
        (fD bfloat16 k₀) (fN bfloat16) :=
  ⟨fun h => absurd ((fX_admittedBy_iff _ _ _ _ _).1 h) (by decide),
    (fX_profileAdmittedBy_iff _ _ _ _ _).2 (by decide)⟩

/-- **Accepted (every key, profile word and launch, at binary32 and bfloat16).** A
float event replying the canonical NaN at the exact result NaN is admitted, whatever its profile
word. -/
theorem nan_reply_admitted (k₀ : Num.OpKey) (L : Launch) (φ₃₂ : Model binary32)
    (φ₁₆ : Model bfloat16) :
    (fX binary32 (Model.canonicalNaN binary32) φ₃₂ L).AdmittedBy (fD binary32 k₀)
        (fN binary32) ∧
      (fX bfloat16 (Model.canonicalNaN bfloat16) φ₁₆ L).AdmittedBy (fD bfloat16 k₀)
        (fN bfloat16) :=
  ⟨(fX_admittedBy_iff _ _ _ _ _).2 (by decide), (fX_admittedBy_iff _ _ _ _ _).2 (by decide)⟩

/-- `Exec.admittedBy_iff_profile` at `fX f y y L`, whose profile word is its reply (every format,
key, word and launch; binary32 and bfloat16 by `f`): reply and profile admission agree. -/
example (f : FloatFormat) (k₀ : Num.OpKey) (y : Model f) (L : Launch) :
    (fX f y y L).AdmittedBy (fD f k₀) (fN f) ↔ (fX f y y L).ProfileAdmittedBy (fD f k₀) (fN f) :=
  Exec.admittedBy_iff_profile _ _ _ fun _ _ _ _ _ he => by cases he; rfl

/-- `Exec.admittedBy_iff_profile` at binary32 and bfloat16 with the canonical NaN as reply and
profile word (every key and launch): both admissions hold. -/
example (k₀ : Num.OpKey) (L : Launch) :
    (fX binary32 (Model.canonicalNaN binary32) (Model.canonicalNaN binary32) L).ProfileAdmittedBy
        (fD binary32 k₀) (fN binary32) ∧
      (fX bfloat16 (Model.canonicalNaN bfloat16) (Model.canonicalNaN bfloat16) L).ProfileAdmittedBy
        (fD bfloat16 k₀) (fN bfloat16) :=
  ⟨(Exec.admittedBy_iff_profile _ _ _ fun _ _ _ _ _ he => by cases he; rfl).1
      (nan_reply_admitted k₀ L _ (Model.canonicalNaN bfloat16)).1,
    (Exec.admittedBy_iff_profile _ _ _ fun _ _ _ _ _ he => by cases he; rfl).1
      (nan_reply_admitted k₀ L (Model.canonicalNaN binary32) _).2⟩

/-- **`Exec.admittedBy_iff_admissible` at `fX`** (audit GPU-05's rest; every format, key, reply,
profile word and launch): `fX f y φ L` has a decoded profile under `fD f k₀` that the rule `exact`
admits in the sense of `Num.Profile.Admissible` exactly when its reply `y` is a NaN. -/
theorem fX_admissible_iff (f : FloatFormat) (k₀ : Num.OpKey) (y φ : Model f) (L : Launch) :
    (∃ Φ : (fX f y φ L).FloatEvent → Model f,
        (∀ p, ∃ x, p.1.2.2.2.2.bind (fD f k₀).result = some x ∧ (fD f k₀).word f x = some (Φ p)) ∧
          Num.Profile.Admissible (fun p args => (fD f k₀).exact p.1.2.2.1 args) Φ
            (fun p => (fD f k₀).key p.1.2.2.1) (fun p => p.1.2.2.2.1) (fun _ => .exact)) ↔
      y.isNaN = true :=
  (Exec.admittedBy_iff_admissible (fD f k₀) (fun _ => .exact) (fX f y φ L)).symm.trans
    (fX_admittedBy_iff f k₀ y φ L)

/-- `Exec.admittedBy_iff_admissible` at binary32 (every key and launch): the mismatch's decoded
profile, the reply `+0` at the exact result NaN, is not admissible under `exact`. -/
example (k₀ : Num.OpKey) (L : Launch) :
    ¬ ∃ Φ : (fX binary32 (Model.posZero binary32) (Model.canonicalNaN binary32) L).FloatEvent →
        Model binary32,
      (∀ p, ∃ x, p.1.2.2.2.2.bind (fD binary32 k₀).result = some x ∧
          (fD binary32 k₀).word binary32 x = some (Φ p)) ∧
        Num.Profile.Admissible (fun p args => (fD binary32 k₀).exact p.1.2.2.1 args) Φ
          (fun p => (fD binary32 k₀).key p.1.2.2.1) (fun p => p.1.2.2.2.1) (fun _ => .exact) :=
  fun h => (mismatch_binary32 k₀ L).1 ((Exec.admittedBy_iff_admissible (fD binary32 k₀)
    (fun _ => .exact) _).2 h)

/-- `Exec.admittedBy_iff_admissible` at bfloat16 (every key, profile word and launch): the decoded
profile of the canonical NaN reply is admissible under `exact`. -/
example (k₀ : Num.OpKey) (L : Launch) (φ : Model bfloat16) :
    ∃ Φ : (fX bfloat16 (Model.canonicalNaN bfloat16) φ L).FloatEvent → Model bfloat16,
      (∀ p, ∃ x, p.1.2.2.2.2.bind (fD bfloat16 k₀).result = some x ∧
          (fD bfloat16 k₀).word bfloat16 x = some (Φ p)) ∧
        Num.Profile.Admissible (fun p args => (fD bfloat16 k₀).exact p.1.2.2.1 args) Φ
          (fun p => (fD bfloat16 k₀).key p.1.2.2.1) (fun p => p.1.2.2.2.1) (fun _ => .exact) :=
  (Exec.admittedBy_iff_admissible (fD bfloat16 k₀) (fun _ => .exact) _).1
    (nan_reply_admitted k₀ L (Model.canonicalNaN binary32) φ).2

/-- **A decoding that ignores the reply**: `fD f k₀` with every reply carrying the
constant word `c`. -/
noncomputable def fDc (f : FloatFormat) (k₀ : Num.OpKey) (c : Model f) : FloatDecode (fV f) :=
  { fD f k₀ with result := fun _ => some c }

/-- **The decoding decides, not the reply** (every format, key, reply, profile word,
constant and launch): under `fDc f k₀ c`, `fX f y φ L` is admitted exactly when the constant `c` is
a NaN, whatever its reply `y`. -/
theorem fX_admittedBy_const_iff (f : FloatFormat) (k₀ : Num.OpKey) (y φ c : Model f)
    (L : Launch) : (fX f y φ L).AdmittedBy (fDc f k₀ c) (fN f) ↔ c.isNaN = true := by
  refine ⟨fun h => ?_, fun h e a k args y' he => ?_⟩
  · obtain ⟨x, w, hx, hw, hr⟩ := h () () () [] (some y) rfl
    obtain rfl : c = x := Option.some_inj.mp hx
    obtain rfl : c = w := Option.some_inj.mp ((fD_word f k₀ c).symm.trans hw)
    exact (exact_nan_iff f c).1 hr
  · cases he
    exact ⟨c, c, rfl, fD_word f k₀ c, (exact_nan_iff f c).2 h⟩

/-- **Regression (every key, profile word and launch, at binary32 and bfloat16).**
The decoding whose every reply carries the canonical NaN admits the delivered reply `+0` at the
exact result NaN, which the decoding `fD`, reading the reply's own word, does not admit: the
admission judges decoded words, and the decoding is trusted. -/
theorem constNaN_admits_posZero (k₀ : Num.OpKey) (L : Launch) (φ₃₂ : Model binary32)
    (φ₁₆ : Model bfloat16) :
    ((fX binary32 (Model.posZero binary32) φ₃₂ L).AdmittedBy
          (fDc binary32 k₀ (Model.canonicalNaN binary32)) (fN binary32) ∧
        ¬ (fX binary32 (Model.posZero binary32) φ₃₂ L).AdmittedBy (fD binary32 k₀)
          (fN binary32)) ∧
      ((fX bfloat16 (Model.posZero bfloat16) φ₁₆ L).AdmittedBy
          (fDc bfloat16 k₀ (Model.canonicalNaN bfloat16)) (fN bfloat16) ∧
        ¬ (fX bfloat16 (Model.posZero bfloat16) φ₁₆ L).AdmittedBy (fD bfloat16 k₀)
          (fN bfloat16)) :=
  ⟨⟨(fX_admittedBy_const_iff _ _ _ _ _ _).2 (by decide),
      fun h => absurd ((fX_admittedBy_iff _ _ _ _ _).1 h) (by decide)⟩,
    ⟨(fX_admittedBy_const_iff _ _ _ _ _ _).2 (by decide),
      fun h => absurd ((fX_admittedBy_iff _ _ _ _ _).1 h) (by decide)⟩⟩

/-! ## The machine judges the float words (audit GPU-05's rest) -/

/-- Observations of `fSem f` that admit every execution and decode the float replies by `D`:
nothing blocked or launchable, every run complete, every agent a device thread, steps counted `⊤`,
no word polled and no events conflicting. -/
def fObs (f : FloatFormat) (D : FloatDecode (fV f)) : MachineObs (fSem f) () where
  blocked _ _ := False
  launchable _ _ := False
  complete _ := True
  mixedSize _ := False
  frozenKept _ := True
  countedSteps _ := ⊤
  card_le_countedSteps _ := le_top
  resClosed _ := True
  prefixRunnable _ _ := False
  prefixLaunchable _ _ := False
  device _ := True
  Word := Unit
  WordClass := Unit
  awaited _ _ := False
  memKind _ _ := .device
  wordClass _ _ := ()
  coFrFinite _ _ := True
  decode := D
  admissible _ _ := True
  Loc := Unit
  Conflict _ _ _ _ := False
  PartialOverlap _ _ _ := False

/-- **The machine over `fObs f D` admits what `D` admits** (`machineSpace_admissible_iff`; every
format, decoding, rules, launch and execution). -/
theorem fObs_admissible_iff (f : FloatFormat) (D : FloatDecode (fV f)) (N : NumRules) {L : Launch}
    (X : Exec (fSem f) () L) :
    (machineSpace (fSem f) () (fObs f D)).admissible N X ↔ X.AdmittedBy D N :=
  (machineSpace_admissible_iff _ N X).trans (and_iff_right trivial)

/-- The decoding `fD f k₀` of the deterministic operation whose exact result is the finite `0`. -/
noncomputable def zD (f : FloatFormat) (k₀ : Num.OpKey) : FloatDecode (fV f) :=
  { fD f k₀ with exact := fun _ _ => .real 0 }

/-- The rule `exact` admits a word at the exact result `0` exactly when it is finite of value `0`
(every format and word): `+0`, and `−0` where the format has it. -/
theorem exact_zero_iff (f : FloatFormat) (w : Model f) :
    (Num.NumRule.exact : Num.NumRule f).AdmitsOver (.real 0) w ↔
      w.isFinite = true ∧ w.toReal = 0 := by
  refine ⟨fun h => ?_, fun h => .leaf trivial h⟩
  cases h with
  | leaf _ h => exact h
  | leafOver h =>
    obtain ⟨m, hm, -⟩ := h
    simp [Num.NumRule.modes] at hm

/-- **The reply decides admission at the exact result `0`** (every format, key, reply, profile word
and launch): `fX f y φ L` is admitted by `zD f k₀` under `fN f` exactly when its reply `y` is finite
of value `0`, whatever its profile word `φ`. -/
theorem fX_zD_iff (f : FloatFormat) (k₀ : Num.OpKey) (y φ : Model f) (L : Launch) :
    (fX f y φ L).AdmittedBy (zD f k₀) (fN f) ↔ y.isFinite = true ∧ y.toReal = 0 := by
  refine ⟨fun h => ?_, fun h e a k args y' he => ?_⟩
  · obtain ⟨x, w, hx, hw, hr⟩ := h () () () [] (some y) rfl
    obtain rfl : y = x := Option.some_inj.mp hx
    obtain rfl : y = w := Option.some_inj.mp ((fD_word f k₀ y).symm.trans hw)
    exact (exact_zero_iff f y).1 hr
  · cases he
    exact ⟨y, y, rfl, fD_word f k₀ y, (exact_zero_iff f y).2 h⟩

/-- **`Exec.admittedBy_iff_admissibleFmt` at `fX` under `zD`** (every format, key, reply, profile
word and launch): `fX f y φ L` has a decoded profile under `zD f k₀`, one format per event, that
the rule `exact` admits (`Num.Profile.AdmissibleFmt`) exactly when its reply is finite of value
`0`. -/
theorem fX_zD_admissibleFmt_iff (f : FloatFormat) (k₀ : Num.OpKey) (y φ : Model f) (L : Launch) :
    (∃ Φ : (fX f y φ L).FloatEvent → Model f,
        (∀ p : (fX f y φ L).FloatEvent, ∃ x, p.1.2.2.2.2.bind (zD f k₀).result = some x ∧
          (zD f k₀).word f x = some (Φ p)) ∧
          Num.Profile.AdmissibleFmt (fun _ => f)
            (fun (p : (fX f y φ L).FloatEvent) args => (zD f k₀).exact p.1.2.2.1 args) Φ
            (fun p : (fX f y φ L).FloatEvent => p.1.2.2.2.1) (fun _ => .exact)) ↔
      y.isFinite = true ∧ y.toReal = 0 :=
  (Exec.admittedBy_iff_admissibleFmt (zD f k₀) (fN f) (fX f y φ L)).symm.trans
    (fX_zD_iff f k₀ y φ L)

/-- **`Exec.admittedBy_iff_admissibleFmt` at `fX` under `fD`** (every format, key, reply, profile
word and launch): `fX f y φ L` has a decoded profile under `fD f k₀`, one format per event, that
the rule `exact` admits exactly when its reply is a NaN. -/
theorem fX_fD_admissibleFmt_iff (f : FloatFormat) (k₀ : Num.OpKey) (y φ : Model f) (L : Launch) :
    (∃ Φ : (fX f y φ L).FloatEvent → Model f,
        (∀ p : (fX f y φ L).FloatEvent, ∃ x, p.1.2.2.2.2.bind (fD f k₀).result = some x ∧
          (fD f k₀).word f x = some (Φ p)) ∧
          Num.Profile.AdmissibleFmt (fun _ => f)
            (fun (p : (fX f y φ L).FloatEvent) args => (fD f k₀).exact p.1.2.2.1 args) Φ
            (fun p : (fX f y φ L).FloatEvent => p.1.2.2.2.1) (fun _ => .exact)) ↔
      y.isNaN = true :=
  (Exec.admittedBy_iff_admissibleFmt (fD f k₀) (fN f) (fX f y φ L)).symm.trans
    (fX_admittedBy_iff f k₀ y φ L)

/-- **The machine judges the zero operation's word** (`machineSpace_admissible_iff_profile`; every
format, key, reply, profile word and launch): `machineSpace` over `fObs f (zD f k₀)` admits
`fX f y φ L` exactly when its reply `y` is finite of value `0`. -/
theorem fObs_zD_iff (f : FloatFormat) (k₀ : Num.OpKey) (y φ : Model f) (L : Launch) :
    (machineSpace (fSem f) () (fObs f (zD f k₀))).admissible (fN f) (fX f y φ L) ↔
      y.isFinite = true ∧ y.toReal = 0 :=
  (machineSpace_admissible_iff_profile _ _ _).trans <|
    (and_iff_right trivial).trans (fX_zD_admissibleFmt_iff f k₀ y φ L)

/-- **The machine judges the NaN operation's word** (`machineSpace_admissible_iff_profile`; every
format, key, reply, profile word and launch): `machineSpace` over `fObs f (fD f k₀)` admits
`fX f y φ L` exactly when its reply `y` is a NaN. -/
theorem fObs_fD_iff (f : FloatFormat) (k₀ : Num.OpKey) (y φ : Model f) (L : Launch) :
    (machineSpace (fSem f) () (fObs f (fD f k₀))).admissible (fN f) (fX f y φ L) ↔
      y.isNaN = true :=
  (machineSpace_admissible_iff_profile _ _ _).trans <|
    (and_iff_right trivial).trans (fX_fD_admissibleFmt_iff f k₀ y φ L)

/-- **Regression (audit GPU-05's rest; every key, profile word and launch, at binary32 and
bfloat16).** For the deterministic operation whose exact result is the finite `0` (`zD`), the
machine over `fObs f (zD f k₀)` admits the float event returning the right word `+0` and rejects
the ones returning the wrong words, the canonical NaN and `+∞`. Before round 113 the machine's
admission was the observations' alone, and observations with `admissible _ _ := True` admitted all
three (scratch/s113/b/verify/GPU-05.lean, `zero_op_wrong_word`). -/
theorem zero_op_judged (k₀ : Num.OpKey) (L : Launch) (φ₃₂ : Model binary32)
    (φ₁₆ : Model bfloat16) :
    ((machineSpace (fSem binary32) () (fObs binary32 (zD binary32 k₀))).admissible (fN binary32)
        (fX binary32 (Model.posZero binary32) φ₃₂ L) ∧
      ¬ (machineSpace (fSem binary32) () (fObs binary32 (zD binary32 k₀))).admissible
        (fN binary32) (fX binary32 (Model.canonicalNaN binary32) φ₃₂ L) ∧
      ¬ (machineSpace (fSem binary32) () (fObs binary32 (zD binary32 k₀))).admissible
        (fN binary32) (fX binary32 (Model.posInf binary32) φ₃₂ L)) ∧
    ((machineSpace (fSem bfloat16) () (fObs bfloat16 (zD bfloat16 k₀))).admissible
        (fN bfloat16) (fX bfloat16 (Model.posZero bfloat16) φ₁₆ L) ∧
      ¬ (machineSpace (fSem bfloat16) () (fObs bfloat16 (zD bfloat16 k₀))).admissible
        (fN bfloat16) (fX bfloat16 (Model.canonicalNaN bfloat16) φ₁₆ L) ∧
      ¬ (machineSpace (fSem bfloat16) () (fObs bfloat16 (zD bfloat16 k₀))).admissible
        (fN bfloat16) (fX bfloat16 (Model.posInf bfloat16) φ₁₆ L)) :=
  ⟨⟨(fObs_zD_iff _ _ _ _ _).2 ⟨Model.isFinite_posZero _, Model.toReal_posZero _⟩,
      fun h => absurd ((fObs_zD_iff _ _ _ _ _).1 h).1 (by decide),
      fun h => absurd ((fObs_zD_iff _ _ _ _ _).1 h).1 (by decide)⟩,
    ⟨(fObs_zD_iff _ _ _ _ _).2 ⟨Model.isFinite_posZero _, Model.toReal_posZero _⟩,
      fun h => absurd ((fObs_zD_iff _ _ _ _ _).1 h).1 (by decide),
      fun h => absurd ((fObs_zD_iff _ _ _ _ _).1 h).1 (by decide)⟩⟩

/-- **Regression (audit 105 H2 at the machine, audit GPU-05's rest; every key, profile word and
launch, at binary32 and bfloat16).** The machine over `fObs f (fD f k₀)` rejects the float event
returning `+0` at the exact result NaN, whatever its profile word, and admits the one returning
the canonical NaN. -/
theorem nan_op_judged (k₀ : Num.OpKey) (L : Launch) (φ₃₂ : Model binary32)
    (φ₁₆ : Model bfloat16) :
    (¬ (machineSpace (fSem binary32) () (fObs binary32 (fD binary32 k₀))).admissible
        (fN binary32) (fX binary32 (Model.posZero binary32) φ₃₂ L) ∧
      (machineSpace (fSem binary32) () (fObs binary32 (fD binary32 k₀))).admissible
        (fN binary32) (fX binary32 (Model.canonicalNaN binary32) φ₃₂ L)) ∧
    (¬ (machineSpace (fSem bfloat16) () (fObs bfloat16 (fD bfloat16 k₀))).admissible
        (fN bfloat16) (fX bfloat16 (Model.posZero bfloat16) φ₁₆ L) ∧
      (machineSpace (fSem bfloat16) () (fObs bfloat16 (fD bfloat16 k₀))).admissible
        (fN bfloat16) (fX bfloat16 (Model.canonicalNaN bfloat16) φ₁₆ L)) :=
  ⟨⟨fun h => absurd ((fObs_fD_iff _ _ _ _ _).1 h) (by decide),
      (fObs_fD_iff _ _ _ _ _).2 (by decide)⟩,
    ⟨fun h => absurd ((fObs_fD_iff _ _ _ _ _).1 h) (by decide),
      (fObs_fD_iff _ _ _ _ _).2 (by decide)⟩⟩

/-- `fObs_admissible_iff` at the zero operation, with `+0`'s execution at bfloat16 (every key,
profile word and launch): the machine admits it because `zD` does. -/
example (k₀ : Num.OpKey) (L : Launch) (φ : Model bfloat16) :
    (fX bfloat16 (Model.posZero bfloat16) φ L).AdmittedBy (zD bfloat16 k₀) (fN bfloat16) :=
  (fObs_admissible_iff _ _ _ _).1 (zero_op_judged k₀ L (Model.posZero binary32) φ).2.1

/-- `machineSpace_admittedBy_decode` at `fObs f (fD f k₀)` (every format, key, reply, profile word
and launch): an execution the machine admits replied a NaN. -/
example (f : FloatFormat) (k₀ : Num.OpKey) (y φ : Model f) (L : Launch)
    (h : (machineSpace (fSem f) () (fObs f (fD f k₀))).admissible (fN f) (fX f y φ L)) :
    y.isNaN = true :=
  (fX_admittedBy_iff f k₀ y φ L).1 (machineSpace_admittedBy_decode _ h)

/-- `machineSpace_admissible_of_true` at `fObs f (zD f k₀)` (every format, key, reply, profile word
and launch): the observations admit every execution, so the machine's admission is `zD`'s. -/
example (f : FloatFormat) (k₀ : Num.OpKey) (y φ : Model f) (L : Launch) :
    (machineSpace (fSem f) () (fObs f (zD f k₀))).admissible (fN f) (fX f y φ L) ↔
      (fX f y φ L).AdmittedBy (zD f k₀) (fN f) :=
  machineSpace_admissible_of_true _ (fun _ _ => trivial) _ _

/-- `Exec.admittedBy_rejectAll_iff` at `fX f y φ L` (every format, rules, reply, profile word and
launch): `FloatDecode.rejectAll` rejects the execution, whose one event is a float event. -/
example (f : FloatFormat) (N : NumRules) (y φ : Model f) (L : Launch) :
    ¬ (fX f y φ L).AdmittedBy FloatDecode.rejectAll N :=
  fun h => (Exec.admittedBy_rejectAll_iff N _).1 h () () () [] (some y) rfl

end GPUCore.Tests.MachineFloat
