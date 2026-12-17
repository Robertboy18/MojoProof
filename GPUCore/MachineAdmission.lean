module

public import GPUCore.Progress
public import GPUCore.Num.Profile

/-!
# The machine's numeric admission, decoded (audit GPU-05)

Before round 113, `machineSpace`'s numeric admission was its observations' (`admissible :=
O.admissible`, GPUCore/Progress.lean), so by itself it inspected no float event, operand word,
result word or rule (audit A62-GPU-05). Since round 113 (GPU-05's rest) the observations carry a
decoding (`MachineObs.decode`), and `machineSpace` admits an execution when the observations do
and every float event's reply is admitted under that decoding (`machineSpace_admissible_iff`), so
every admitted execution's float replies meet their rules (`machineSpace_admittedBy_decode`), and
its decoded profile is admissible, one format per event (`machineSpace_admissible_iff_profile`).
The machine computes no float: the decoding reads the replies and the rules judge them. This
module states the judgments' theorems, and the premise under which an observation's own admission
meets a decoding (the audit's second proposal: keep the observation and require a proved
refinement from it to the profile judgment).

* `FloatDecode V` (GPUCore/Progress.lean since round 113): what the machine's float operations
  mean, for a vocabulary `V`: each operation key's key of REDESIGN.md 7.1 (`Num.OpKey`), the exact
  result of a key on operand words, the word of a format that a machine word holds, and the
  machine word that a reply carries.
* `Exec.AdmittedBy D N X` (GPUCore/Progress.lean since round 113): every float event of `X`, a
  step `.float k args` of some agent with the
  reply `y`, got a reply that carries a word (`D.result`) that decodes, in the format of `k`'s key
  under `N`, to a word that the key's rule admits at the exact result of `args`
  (`NumRule.AdmitsOver`, REDESIGN v5 7.1's judgment of `Profile.Admissible`,
  GPUCore/Num/Profile.lean, read per key: a `NumRules` gives each key its own format, where
  `Profile.Admissible` has one format). The judgment is of the reply, the value that `Follows`
  hands the agent's next step; before, it was of the profile word `X.Φ e`, which
  no step reads, and that judgment is `Exec.ProfileAdmittedBy`. The two agree when each float
  event's reply carries its profile word (`Exec.admittedBy_iff_profile`).
* `Exec.FloatEvent X` and `Exec.admittedBy_iff_admissible` (audit GPU-05's rest, R-PROFILE-FORMAT
  of GPUCore/Num/Profile.lean): when every key's result is in one format `f` under `rule` (the rules
  `fun k => ⟨f, rule k⟩`), `X.AdmittedBy D` holds exactly when some profile of `X`'s float events,
  each event's word the decoded word of its reply, is admissible in the sense of
  `Num.Profile.Admissible` (REDESIGN v5 7.1) with `D`'s keys, operand words and exact results. So
  the decoded judgment is the profile judgment of GPUCore/Num/Profile.lean at the decoded profile,
  per format. `Exec.admittedBy_iff_admissibleFmt` states it for every `NumRules`, a format per
  event (`Num.Profile.AdmissibleFmt`, REDESIGN v5 7.1 with 7.2's formats).
* `Exec.admittedBy_of_noFloatStep`: an execution of a thread semantics that issues no float request
  is admitted under every decoding; `Exec.admittedBy_rejectAll_iff`: `FloatDecode.rejectAll`
  admits exactly the executions without float events.
* `machineSpace_admissible_iff`, `machineSpace_admittedBy_decode`,
  `machineSpace_admissible_iff_profile` and `machineSpace_admissible_of_true` (GPU-05's rest):
  `machineSpace`'s admission is the observations' and the decoded judgment under `O.decode`.
* `MachineObs.AdmissionSound O D`: the observations' admission implies `AdmittedBy D` at every
  launch, rules and execution; `machineSpace_admittedBy` is then the certificate that the audit
  asks of an `Ax` or `Hw` membership for a decoding `D` other than `O.decode`.
  `MachineObs.withAdmittedBy O D` replaces the observation's admission by `AdmittedBy D`, and is
  sound (`MachineObs.withAdmittedBy_admissionSound`).

**What is proved, and what is trusted**. Every result here is an equivalence or an
implication between judgments that one supplied decoding `D` makes: nothing checks `D` against
the vocabulary, the thread semantics or the replies. In particular `D.result` is trusted to read
the machine word that a reply carries: a decoding whose `result` ignores the reply (in the
review's example, every reply carries the canonical NaN) admits any reply, and
GPUCoreTest/MachineFloat.lean states that it admits a delivered `+0` at the exact result NaN.
`machineSpace_admittedBy` and `machineSpace_admittedBy_decode` certify the words that the decoding
reads from the replies, so they are an IEEE guarantee about the consumed replies only for a
decoding that is faithful to them, which is a premise of whoever names it (docs/TRUST.md T76).
-/

@[expose] public section

namespace GPUCore

open FloatLib.Floats.Formats.BinaryInterchange FloatLib.Floats.Formats.Flocq

variable {V : Vocab} {I : ThreadSem V} {P : I.Prog} {L : Launch}

/-- **Profile admission** (`Exec.AdmittedBy` before audit 105 H2): every float event `e` of `X`,
a step of an agent with the request `.float k args`, has a profile word `X.Φ e` that `D` decodes,
in the format that `N` gives `k`'s key, to a word that the key's rule admits at the exact result
of `args`. It does not read the reply. -/
def Exec.ProfileAdmittedBy (D : FloatDecode V) (N : NumRules) (X : Exec I P L) : Prop :=
  ∀ e a k args y, X.ev e = .step a (.float k args) y →
    ∃ w, D.word (N (D.key k)).1 (X.Φ e) = some w ∧
      (N (D.key k)).2.AdmitsOver (D.exact k args) w

/-- The profile of `X` is its float replies' words under `D`: the reply of each float event
carries its profile word. -/
def Exec.ProfileIsReply (D : FloatDecode V) (X : Exec I P L) : Prop :=
  ∀ e a k args y, X.ev e = .step a (.float k args) y → y.bind D.result = some (X.Φ e)

/-- **Reply and profile admission agree when the profile is the replies' words** (for every thread semantics, program, launch, decoding, rules and execution): under
`X.ProfileIsReply D`, `X.AdmittedBy D N` holds exactly when `X.ProfileAdmittedBy D N` does. -/
theorem Exec.admittedBy_iff_profile (D : FloatDecode V) (N : NumRules) (X : Exec I P L)
    (h : X.ProfileIsReply D) : X.AdmittedBy D N ↔ X.ProfileAdmittedBy D N := by
  refine ⟨fun hA e a k args y he => ?_, fun hP e a k args y he => ?_⟩
  · obtain ⟨x, w, hx, hw, hr⟩ := hA e a k args y he
    obtain rfl : x = X.Φ e := Option.some_inj.mp (hx.symm.trans (h e a k args y he))
    exact ⟨w, hw, hr⟩
  · obtain ⟨w, hw, hr⟩ := hP e a k args y he
    exact ⟨X.Φ e, w, h e a k args y he, hw, hr⟩

/-- An execution without float events is admitted under every decoding and rules (for every
thread semantics, program, launch and execution). -/
theorem Exec.admittedBy_of_noFloat (D : FloatDecode V) (N : NumRules) (X : Exec I P L)
    (h : ∀ e a k args y, X.ev e ≠ .step a (.float k args) y) : X.AdmittedBy D N :=
  fun e a k args y he => absurd he (h e a k args y)

/-- The float events of `X` (audit GPU-05's rest): an event `p.1.1` with its agent `p.1.2.1`, its
operation key `p.1.2.2.1`, its operand words `p.1.2.2.2.1` and its reply `p.1.2.2.2.2`, at which
`X.ev` is the step `.float` of that key on those words with that reply. -/
def Exec.FloatEvent (X : Exec I P L) : Type :=
  {p : X.E × V.Agent × V.OpKey × List V.Word × Option V.Reply //
    X.ev p.1 = .step p.2.1 (.float p.2.2.1 p.2.2.2.1) p.2.2.2.2}

/-- **Decoded admission is REDESIGN v5 7.1's profile admission at the decoded profile** (audit
GPU-05's rest; for every thread semantics, program, launch, decoding, format, rules and execution):
when every key's result is in the one format `f` under `rule`, `X.AdmittedBy D` holds exactly when
some assignment `Φ` of words of `f` to the float events of `X` (`Exec.FloatEvent`), each event's
word the decoded word of a machine word that its reply carries, is admissible in the sense of
`Num.Profile.Admissible`, with the events' keys `D.key k`, operand words `args` and exact results
`D.exact k args`. -/
theorem Exec.admittedBy_iff_admissible (D : FloatDecode V) {f : FloatFormat}
    (rule : Num.OpKey → Num.NumRule f) (X : Exec I P L) :
    X.AdmittedBy D (fun k => ⟨f, rule k⟩) ↔
      ∃ Φ : X.FloatEvent → Model f,
        (∀ p, ∃ x, p.1.2.2.2.2.bind D.result = some x ∧ D.word f x = some (Φ p)) ∧
          Num.Profile.Admissible (fun p args => D.exact p.1.2.2.1 args) Φ
            (fun p => D.key p.1.2.2.1) (fun p => p.1.2.2.2.1) rule := by
  constructor
  · intro h
    have h' : ∀ p : X.FloatEvent, ∃ w : Model f,
        (∃ x, p.1.2.2.2.2.bind D.result = some x ∧ D.word f x = some w) ∧
          (rule (D.key p.1.2.2.1)).AdmitsOver (D.exact p.1.2.2.1 p.1.2.2.2.1) w := by
      intro p
      obtain ⟨x, w, hx, hw, hr⟩ := h _ _ _ _ _ p.2
      exact ⟨w, ⟨x, hx, hw⟩, hr⟩
    choose Φ hΦ using h'
    exact ⟨Φ, fun p => (hΦ p).1, fun p => (hΦ p).2⟩
  · rintro ⟨Φ, hΦ, hA⟩ e a k args y he
    obtain ⟨x, hx, hw⟩ := hΦ ⟨(e, a, k, args, y), he⟩
    exact ⟨x, Φ ⟨(e, a, k, args, y), he⟩, hx, hw, hA ⟨(e, a, k, args, y), he⟩⟩

/-- **The observations' admission is sound for a decoding** (audit GPU-05's second proposal):
at every launch, rules and execution, an execution that the observations `O` admit is admitted by
the decoding `D`. -/
def MachineObs.AdmissionSound (O : MachineObs I P) (D : FloatDecode V) : Prop :=
  ∀ {L} (N : NumRules) (X : Exec I P L), O.admissible N X → X.AdmittedBy D N

/-- **Machine admission certifies the float words** (audit GPU-05; for every thread semantics,
program, observations, decoding, rules, launch and execution): under `O.AdmissionSound D`, an
execution that `machineSpace` admits (as `Ax` and `Hw` ask, GPUCore/Contract.lean) returned at
each float event a reply whose word under `D` (`D.result`, then `D.word`) its key's rule admits.
It is a guarantee about the replies' own words only for a decoding faithful to them. -/
theorem machineSpace_admittedBy (O : MachineObs I P) (D : FloatDecode V)
    (hO : O.AdmissionSound D) {N : NumRules} {X : Exec I P L}
    (h : (machineSpace I P O).admissible N X) : X.AdmittedBy D N :=
  hO N X h.1

/-- The observations `O` with their admission replaced by the decoded one, `Exec.AdmittedBy D`
(audit GPU-05's first proposal, as a constructor). -/
def MachineObs.withAdmittedBy (O : MachineObs I P) (D : FloatDecode V) : MachineObs I P :=
  { O with admissible := fun N X => X.AdmittedBy D N }

/-- The decoded observations are sound for their decoding (for every thread semantics, program,
observations and decoding). -/
theorem MachineObs.withAdmittedBy_admissionSound (O : MachineObs I P) (D : FloatDecode V) :
    (O.withAdmittedBy D).AdmissionSound D :=
  fun _ _ h => h

/-- Observations that admit every execution (`admissible _ _ := True`, the shape of audit
GPU-05) are sound for a decoding exactly when the decoding admits every execution (for every
thread semantics, program, observations and decoding). -/
theorem MachineObs.admissionSound_iff_of_true (O : MachineObs I P) (D : FloatDecode V)
    (hO : ∀ {L} (N : NumRules) (X : Exec I P L), O.admissible N X) :
    O.AdmissionSound D ↔ ∀ {L} (N : NumRules) (X : Exec I P L), X.AdmittedBy D N :=
  ⟨fun h _ N X => h N X (hO N X), fun h _ N X _ => h N X⟩

/-- **An execution of a semantics without float requests is admitted** (GPU-05's rest; for every
thread semantics, program, launch, decoding, rules and execution): when no step of `I` on `P`
issues a float request, from any state and last reply, every execution is admitted under every
decoding, since `Follows` makes each step event's request one that `I.step` issues. -/
theorem Exec.admittedBy_of_noFloatStep (D : FloatDecode V) (N : NumRules) (X : Exec I P L)
    (h : ∀ s y s' k args, I.step P s y ≠ .ok (s', .float k args)) : X.AdmittedBy D N := by
  obtain ⟨t, st, rep, -, -, -, hs, -⟩ := X.follows
  exact fun e a k args y he => absurd (hs e a _ y he).1 (h _ _ _ _ _)

/-- **The decoding that reads no word admits exactly the executions without float events**
(GPU-05's rest; for every thread semantics, program, launch, rules and execution). -/
theorem Exec.admittedBy_rejectAll_iff (N : NumRules) (X : Exec I P L) :
    X.AdmittedBy FloatDecode.rejectAll N ↔ ∀ e a k args y, X.ev e ≠ .step a (.float k args) y :=
  ⟨fun h e a k args y he => by
    obtain ⟨x, w, hx, -⟩ := h e a k args y he
    cases y <;> simp [FloatDecode.rejectAll] at hx,
    Exec.admittedBy_of_noFloat _ N X⟩

/-- **Decoded admission is the profile judgment, one format per event** (GPU-05's rest; for every
thread semantics, program, launch, decoding, rules and execution): `X.AdmittedBy D N` holds
exactly when some assignment `Φ` to each float event `p` of `X` (`Exec.FloatEvent`) of a word of
the format that `N` gives its key, the decoded word of a machine word that its reply carries, is
admissible in the sense of `Num.Profile.AdmissibleFmt`, each event under its key's rule, at its
operand words and the exact result `D.exact k args`. With one format this is
`Exec.admittedBy_iff_admissible`. -/
theorem Exec.admittedBy_iff_admissibleFmt (D : FloatDecode V) (N : NumRules) (X : Exec I P L) :
    X.AdmittedBy D N ↔
      ∃ Φ : (p : X.FloatEvent) → Model (N (D.key p.1.2.2.1)).1,
        (∀ p : X.FloatEvent, ∃ x, p.1.2.2.2.2.bind D.result = some x ∧
            D.word (N (D.key p.1.2.2.1)).1 x = some (Φ p)) ∧
          Num.Profile.AdmissibleFmt (fun p : X.FloatEvent => (N (D.key p.1.2.2.1)).1)
            (fun (p : X.FloatEvent) args => D.exact p.1.2.2.1 args) Φ
            (fun p : X.FloatEvent => p.1.2.2.2.1)
            (fun p : X.FloatEvent => (N (D.key p.1.2.2.1)).2) := by
  constructor
  · intro h
    have h' : ∀ p : X.FloatEvent, ∃ w : Model (N (D.key p.1.2.2.1)).1,
        (∃ x, p.1.2.2.2.2.bind D.result = some x ∧ D.word (N (D.key p.1.2.2.1)).1 x = some w) ∧
          (N (D.key p.1.2.2.1)).2.AdmitsOver (D.exact p.1.2.2.1 p.1.2.2.2.1) w := by
      intro p
      obtain ⟨x, w, hx, hw, hr⟩ := h _ _ _ _ _ p.2
      exact ⟨w, ⟨x, hx, hw⟩, hr⟩
    choose Φ hΦ using h'
    exact ⟨Φ, fun p => (hΦ p).1, fun p => (hΦ p).2⟩
  · rintro ⟨Φ, hΦ, hA⟩ e a k args y he
    obtain ⟨x, hx, hw⟩ := hΦ ⟨(e, a, k, args, y), he⟩
    exact ⟨x, Φ ⟨(e, a, k, args, y), he⟩, hx, hw, hA ⟨(e, a, k, args, y), he⟩⟩

/-- **The machine's admission is the observations' and the decoded judgment** (GPU-05's rest; for
every thread semantics, program, observations, rules, launch and execution): `machineSpace I P O`
admits `X` under `N` exactly when `O` does and every float event's reply is admitted under the
observations' decoding `O.decode` (`Exec.AdmittedBy`). -/
theorem machineSpace_admissible_iff (O : MachineObs I P) (N : NumRules) (X : Exec I P L) :
    (machineSpace I P O).admissible N X ↔ O.admissible N X ∧ X.AdmittedBy O.decode N :=
  Iff.rfl

/-- **Machine admission certifies the decoded float words** (GPU-05's rest; for every thread
semantics, program, observations, rules, launch and execution), with no premise on `O`: an
execution that `machineSpace I P O` admits, as `Ax` and `Hw` ask (GPUCore/Contract.lean),
returned at each float event a reply whose word under `O.decode` its key's rule admits. It is a
guarantee about the replies' own words only for a decoding faithful to them. -/
theorem machineSpace_admittedBy_decode (O : MachineObs I P) {N : NumRules} {X : Exec I P L}
    (h : (machineSpace I P O).admissible N X) : X.AdmittedBy O.decode N :=
  h.2

/-- **The machine's admission is the observations' and the profile judgment** (GPU-05's rest; for
every thread semantics, program, observations, rules, launch and execution): `machineSpace I P O`
admits `X` under `N` exactly when `O` does and some profile of `X`'s float events, each event's
word the word that `O.decode` reads off its reply, in the format that `N` gives its key, is
admissible (`Num.Profile.AdmissibleFmt`, one format per event). -/
theorem machineSpace_admissible_iff_profile (O : MachineObs I P) (N : NumRules) (X : Exec I P L) :
    (machineSpace I P O).admissible N X ↔ O.admissible N X ∧
      ∃ Φ : (p : X.FloatEvent) → Model (N (O.decode.key p.1.2.2.1)).1,
        (∀ p : X.FloatEvent, ∃ x, p.1.2.2.2.2.bind O.decode.result = some x ∧
            O.decode.word (N (O.decode.key p.1.2.2.1)).1 x = some (Φ p)) ∧
          Num.Profile.AdmissibleFmt (fun p : X.FloatEvent => (N (O.decode.key p.1.2.2.1)).1)
            (fun (p : X.FloatEvent) args => O.decode.exact p.1.2.2.1 args) Φ
            (fun p : X.FloatEvent => p.1.2.2.2.1)
            (fun p : X.FloatEvent => (N (O.decode.key p.1.2.2.1)).2) :=
  and_congr Iff.rfl (Exec.admittedBy_iff_admissibleFmt O.decode N X)

/-- **Observations that admit every execution leave the decoded judgment** (GPU-05's rest; for
every thread semantics, program, observations, rules, launch and execution): when `O.admissible`
holds everywhere (`admissible _ _ := True`, the shape of audit GPU-05), `machineSpace I P O`
admits exactly the executions admitted under `O.decode`. -/
theorem machineSpace_admissible_of_true (O : MachineObs I P)
    (hO : ∀ {L} (N : NumRules) (X : Exec I P L), O.admissible N X) (N : NumRules)
    (X : Exec I P L) : (machineSpace I P O).admissible N X ↔ X.AdmittedBy O.decode N :=
  and_iff_right (hO N X)

end GPUCore
