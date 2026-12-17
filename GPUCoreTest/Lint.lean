module

public import GPUCoreTest.FootprintToys
public import GPUCoreTest.Handoff
public import GPUCoreTest.LaunchOrderSat

/-!
# The strata linter on mutants

LANES.md A4's tests of GPUCore/Lint.lean, with exact messages. `#lint_strata` rejects five
mutants:

1. `u_names_pm`, a U declaration that names a `ProgressModel`;
2. `u_mentions_wait`, a U declaration that mentions `LivenessUB.waitNeverCompletes`;
3. `u_uses_res_ext`, a U declaration that uses the resource-availability clause `ResExt` (RES-EXT);
4. `uses_contradicted`, a theorem that uses a contradicted clause;
5. `uses_denied`, which uses a denied clause that has no companion `Hangs` declaration.

It accepts `u_tmem_grant`, a U declaration that uses the stated TMEM safety rule
`DeallocBeforeExit` and `tcgen05.alloc`'s stated release condition `AllocUnblocks`, `u_domain`, a
U declaration that uses an environment premise of kind `"env"`, the four
declarations of GPUCoreTest/FootprintToys.lean, and `u_unconditional`, a U declaration whose
statement is the shape `Unconditional`. Ten more mutants exercise R4-R7 (four of them R6's
`PTXOptions.tops` half, audit GPU-08 and audit 103 F4, against the accepted certificate
`l_hangs_all_tops`; `toyFam_no_cert` is a family that hangs at each top by a different execution
and has no certificate), two of them R4's operation keys (`uses_keyed`, whose numeric clause has
a full key, is accepted), and `u_host_progress`, a U declaration that uses a progress premise of
kind `"prog"`, is rejected. Every registry entry here is a toy: the identifiers
start with `TOY-` and the quotes are placeholders. R3's companions establish a hang rather than
receive it (audit GPU-15): `launchOrder_countermodel`'s shape, an introduction rule whose premises
supply the whole hang, is no companion of the denied `LaunchOrderGuaranteed`, while a separation,
`launchOrder_separates`'s shape, is. An introduction rule counts only where a declaration that
takes no premise and no launch or execution applies it (`l_circ_ne`), and a
separation's premises supply its hang at the unfair execution (`lo_sep_two`) and
are certified satisfiable together (`lo_sep_ne`, which also takes `X ≠ X`): a
theorem states their existential closure, here GPUCoreTest/LaunchOrderSat.lean's
`launchOrder_separates_premises`, which certifies `lo_sep` and `launchOrder_separates`.
-/

public section

namespace GPUCore.Tests.Lint

open GPUCore.Tests.Footprint

/-- The toy PTX document of these tests, with a placeholder digest. The entries of a clause are read
when `@[clause]` is applied, so the documents they name are declared here, where their bodies are
visible (an imported document's body must be exposed). -/
def doc : Doc := { key := "ptx-isa", version := "9.5, page dated 2026-11-02", digest := "toy" }

/-- A toy experiment with no UUID; every other field is a placeholder. -/
def noUuidRun : Experiment :=
  { device := "toy", uuid := "", arch := "toy", toolkit := "toy", driver := "toy",
    compiler := "toy", date := "toy", sampling := "toy", source := "toy", dataHash := "toy" }

/-! ## Mutant 1: a U declaration that names a `ProgressModel` -/

/-- **Mutant 1.** A U declaration that names a progress model. -/
@[stratum U]
theorem u_names_pm {S : ExecSpace} (PM : ProgressModel S) : PM.minimal = PM.minimal := rfl

/--
error: R1: GPUCore.Tests.Lint.u_names_pm is @[stratum U] and reaches liveness-only GPUCore.Admission, GPUCore.EnvPremises, GPUCore.ProgressModel
-/
#guard_msgs in
#lint_strata u_names_pm

/-! ## Mutant 2: a U declaration that mentions `LivenessUB.waitNeverCompletes` -/

/-- **Mutant 2.** A U declaration that mentions the liveness UB of a barrier wait that never
completes. -/
@[stratum U]
theorem u_mentions_wait {S : ExecSpace} {L : S.Launch} (V : LiveView S) (X : S.Exec L)
    (h : ¬ V.livenessUB X .waitNeverCompletes) : ¬ V.livenessUB X .waitNeverCompletes := h

/--
error: R1: GPUCore.Tests.Lint.u_mentions_wait is @[stratum U] and reaches liveness-only GPUCore.LiveView, GPUCore.LivenessUB
-/
#guard_msgs in
#lint_strata u_mentions_wait

/-! ## Mutant 3: a U declaration that uses RES-EXT -/

/-- The toy RES-EXT entry: a reading of kind `"res"`, active. -/
def resExtReading : Entry :=
  { id := "TOY-RES-EXT", kind := "res",
    ev := .reading [] "a holder outside the program releases within finite time",
    status := .active, dir := "reading" }

/-- The toy resource-availability clause RES-EXT: the holder outside the program has released
the resource by the time the wait returns. -/
@[clause resExtReading]
def ResExt (X : ToyExec) : Prop := X.arrive ≤ X.wait

/-- **Mutant 3.** A U declaration that uses RES-EXT: the wait returns no earlier than the
arrival because the outside holder has released. -/
@[stratum U]
theorem u_uses_res_ext (X : ToyExec) (h : ResExt X) : X.arrive ≤ X.wait := h

/--
error: R1: GPUCore.Tests.Lint.u_uses_res_ext is @[stratum U] and reaches the clause GPUCore.Tests.Lint.ResExt, of kind res, which is not a stated resource-safety rule or release condition
-/
#guard_msgs in
#lint_strata u_uses_res_ext

/-! ## Mutant 4: a theorem that uses a contradicted clause -/

/-- The toy entry of `BarCount`: stated, but contradicted. -/
def barCountContradicted : Entry :=
  { id := "TOY-BAR-COUNT", kind := "mem", ev := .stated { doc := doc, sec := "toy", text := "toy" },
    status := .contradicted "a toy observation", dir := "equal" }

/-- The contradicted toy clause: the write comes no later than the arrival. -/
@[clause barCountContradicted]
def BarCount (X : ToyExec) : Prop := X.write ≤ X.arrive

/-- **Mutant 4.** A theorem that uses the contradicted clause `BarCount`. -/
@[stratum U]
theorem uses_contradicted (X : ToyExec) (h : BarCount X) : X.write ≤ X.arrive := h

/--
error: R2: GPUCore.Tests.Lint.uses_contradicted reaches the clause GPUCore.Tests.Lint.BarCount, with the status {contradicted}
-/
#guard_msgs in
#lint_strata uses_contradicted

/-! ## Mutant 5: a denied clause with no companion -/

/-- The toy entry of `ReadBeforeArrive`: denied, active. -/
def readBeforeArriveDenied : Entry :=
  { id := "TOY-READ-EARLY", kind := "mem", ev := .denied { doc := doc, sec := "toy", text := "toy" },
    status := .active, dir := "equal" }

/-- The denied toy clause: the read comes before the arrival. -/
@[clause readBeforeArriveDenied]
def ReadBeforeArrive (X : ToyExec) : Prop := X.read < X.arrive

/-- **Mutant 5.** A declaration that uses the denied clause `ReadBeforeArrive`, in a module with
no `Hangs` declaration. -/
@[stratum E]
theorem uses_denied (X : ToyExec) (h : ReadBeforeArrive X) : X.read < X.arrive := h

/--
error: R3: GPUCore.Tests.Lint.uses_denied reaches the denied clause GPUCore.Tests.Lint.ReadBeforeArrive, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
-/
#guard_msgs in
#lint_strata uses_denied

/-! ## Accepted: a U declaration on a stated TMEM safety rule and a stated release condition -/

/-- The toy entry of `DeallocBeforeExit`: stated, of kind `"res"`, active. -/
def deallocBeforeExitStated : Entry :=
  { id := "TOY-TMEM-DEALLOC", kind := "res",
    ev := .stated { doc := doc, sec := "9.7.18.7.1", text := "toy" }, status := .active,
    dir := "equal" }

/-- The toy entry of `AllocUnblocks`: stated, of kind `"res"`, active. -/
def allocUnblocksStated : Entry :=
  { id := "TOY-TMEM-ALLOC-RELEASE", kind := "res",
    ev := .stated { doc := doc, sec := "9.7.18.7.1", text := "toy" }, status := .active,
    dir := "equal" }

/-- A toy execution of two Tensor Memory allocations: the first holder deallocates its columns and
exits; the second allocation requests them and returns. -/
structure TmemExec where
  /-- The time the first holder deallocates. -/
  dealloc : Nat
  /-- The time the first holder exits. -/
  exit : Nat
  /-- The time the second allocation requests the columns. -/
  request : Nat
  /-- The time the second allocation returns. -/
  grant : Nat

/-- The toy TMEM safety rule: the holder deallocates before it exits. -/
@[clause deallocBeforeExitStated, resource_safety]
def DeallocBeforeExit (X : TmemExec) : Prop := X.dealloc < X.exit

/-- The toy stated release condition of `tcgen05.alloc`: a blocked allocation returns once it has
been requested and the columns are deallocated. -/
@[clause allocUnblocksStated, resource_safety]
def AllocUnblocks (X : TmemExec) : Prop := X.grant ≤ max X.request X.dealloc

/-- **Accepted.** In the toy execution, the second allocation returns by the later of its request
and the first holder's exit. -/
@[stratum U]
theorem u_tmem_grant (X : TmemExec) (h₁ : DeallocBeforeExit X) (h₂ : AllocUnblocks X) :
    X.grant ≤ max X.request X.exit := by
  unfold DeallocBeforeExit at h₁; unfold AllocUnblocks at h₂; omega

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata u_tmem_grant

/-! ## Environment premises and progress premises in U -/

/-- The toy entry of `DomainPremise`: an environment premise of a library contract (as
ENV-DOMAIN0), stated, of kind `"env"`, active. -/
def domainStated : Entry :=
  { id := "TOY-ENV-DOMAIN0", kind := "env",
    ev := .stated { doc := doc, sec := "toy", text := "toy" }, status := .active, dir := "equal" }

/-- The toy environment premise: the write comes no later than the arrival. -/
@[clause domainStated]
def DomainPremise (X : ToyExec) : Prop := X.write ≤ X.arrive

/-- **Accepted.** A U declaration that uses the environment premise `DomainPremise`. -/
@[stratum U]
theorem u_domain (X : ToyExec) (h : DomainPremise X) : X.write ≤ X.arrive := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata u_domain

/-- The toy entry of `HostProgress`: a progress premise of the host (as HOST-CFP), stated, of
kind `"prog"`, active. -/
def hostProgressStated : Entry :=
  { id := "TOY-HOST-CFP", kind := "prog",
    ev := .stated { doc := doc, sec := "toy", text := "toy" }, status := .active, dir := "equal" }

/-- The toy progress premise: the wait returns no earlier than the arrival. -/
@[clause hostProgressStated]
def HostProgress (X : ToyExec) : Prop := X.arrive ≤ X.wait

/-- **Mutant.** A U declaration that uses the progress premise `HostProgress`. -/
@[stratum U]
theorem u_host_progress (X : ToyExec) (h : HostProgress X) : X.arrive ≤ X.wait := h

/--
error: R1: GPUCore.Tests.Lint.u_host_progress is @[stratum U] and reaches the clause GPUCore.Tests.Lint.HostProgress, of kind prog, a progress or availability clause
-/
#guard_msgs in
#lint_strata u_host_progress

/-! ## Accepted: the toy theorems -/

/-- info: lint_strata: 4 declarations, no violation -/
#guard_msgs in
#lint_strata write_before_read toy_ptx_ordered launch_order_toy launch_order_hangs

/-! ## Accepted: the U shape itself -/

/-- **Accepted.** A U declaration whose statement is `Unconditional`: the shape reaches no
liveness-only declaration. -/
@[stratum U]
theorem u_unconditional {S : ExecSpace} (Sem : Semantics S) (Sp : Spec S)
    (h : Unconditional Sem Sp) : Unconditional Sem Sp := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata u_unconditional

/-! ## The `stratum` attribute rejects other strata -/

/-- error: stratum: X is not one of U, L and E -/
#guard_msgs in
/-- A declaration given the stratum `X`, which is not one. -/
@[stratum X]
theorem not_a_stratum : True := trivial

/-! ## Rules R4-R7 -/

/-- The toy entry of `ArriveMeasured`: measured in `noUuidRun`, active. -/
def arriveMeasuredNoUuid : Entry :=
  { id := "TOY-ARRIVE", kind := "mem", ev := .measured noUuidRun, status := .active,
    dir := "equal" }

/-- The measured toy clause: the arrival comes no later than the wait's return. -/
@[clause arriveMeasuredNoUuid]
def ArriveMeasured (X : ToyExec) : Prop := X.arrive ≤ X.wait

/-- **R4 mutant.** A declaration that uses a measured clause whose experiment has no UUID. -/
@[stratum E]
theorem uses_no_uuid (X : ToyExec) (h : ArriveMeasured X) : X.arrive ≤ X.wait := h

/--
error: R4: GPUCore.Tests.Lint.uses_no_uuid reaches the clause GPUCore.Tests.Lint.ArriveMeasured, whose measured entry TOY-ARRIVE cites an experiment without uuid
-/
#guard_msgs in
#lint_strata uses_no_uuid

/-- A toy numeric entry (kind `"num"`): stated, active. -/
def numStated : Entry :=
  { id := "TOY-NUM", kind := "num", ev := .stated { doc := doc, sec := "toy", text := "toy" },
    status := .active, dir := "equal" }

/-- A toy operation key with every required field. -/
def toyKey : Num.OpKey :=
  { isa := "ptx-9.5", op := "toy.op", kind := "toy.f32", target := "sm_toy", sass := none,
    sku := none, mode := { ftz := false, satfinite := false, registers := [] }, tool := none }

/-- `toyKey` without its ISA. -/
def noIsaKey : Num.OpKey := { toyKey with isa := "" }

/-- A numeric toy clause with a full operation key: `toyKey`'s result is a binary32 value. -/
@[clause numStated]
def NumKeyed (N : NumRules) : Prop :=
  (N toyKey).1 = FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32

/-- A numeric toy clause that names no operation key: every result is a binary32 value. -/
@[clause numStated]
def NumUnkeyed (N : NumRules) : Prop :=
  ∀ k, (N k).1 = FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32

/-- A numeric toy clause whose operation key has no ISA. -/
@[clause numStated]
def NumNoIsa (N : NumRules) : Prop :=
  (N noIsaKey).1 = FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32

/-- **Accepted.** A declaration that uses the numeric clause `NumKeyed`, whose key is full. -/
@[stratum E]
theorem uses_keyed (N : NumRules) (h : NumKeyed N) : NumKeyed N := h

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata uses_keyed

/-- **R4 mutant.** A declaration that uses the numeric clause `NumUnkeyed`, which names no key. -/
@[stratum E]
theorem uses_unkeyed (N : NumRules) (h : NumUnkeyed N) : NumUnkeyed N := h

/--
error: R4: GPUCore.Tests.Lint.uses_unkeyed reaches the numeric clause GPUCore.Tests.Lint.NumUnkeyed, which names no operation key
-/
#guard_msgs in
#lint_strata uses_unkeyed

/-- **R4 mutant.** A declaration that uses the numeric clause `NumNoIsa`, whose key has no ISA. -/
@[stratum E]
theorem uses_no_isa (N : NumRules) (h : NumNoIsa N) : NumNoIsa N := h

/--
error: R4: GPUCore.Tests.Lint.uses_no_isa reaches the numeric clause GPUCore.Tests.Lint.NumNoIsa, whose operation key GPUCore.Tests.Lint.noIsaKey lacks isa
-/
#guard_msgs in
#lint_strata uses_no_isa

/-- **R5 mutant.** A declaration advertised as resting on stated text that uses the reading
`BarPhase`, through `toy_ptx_ordered`. -/
@[stated_text]
theorem stated_uses_reading (X : ToyExec) (h : toyPTX.Consistent X) : X.write < X.read :=
  toy_ptx_ordered X h

/--
error: R5: GPUCore.Tests.Lint.stated_uses_reading is @[stated_text] and reaches the clause GPUCore.Tests.Footprint.BarPhase, with the tiers {reading, measured}
-/
#guard_msgs in
#lint_strata stated_uses_reading

/-- **R6 mutant.** An L declaration whose statement is not an L shape. -/
@[stratum L]
theorem l_not_a_shape (X : ToyExec) : X.read = X.read := rfl

/--
error: R6: GPUCore.Tests.Lint.l_not_a_shape is @[stratum L] and its statement does not conclude with Terminates, TerminatesOrKilled, Hangs, HangsAtTops or NoLivenessUB
-/
#guard_msgs in
#lint_strata l_not_a_shape

/-! R6 asks the hang of an L statement over `PTX95` as `HangsAtTops`: one launch and one execution
at every member of `PTXOptions.tops` (audit GPU-08), on the hand-off of
GPUCoreTest/Handoff.lean. -/

/-- One option, `PTXOptions.bot .generic .rfFr`, below every member of `PTXOptions.tops`. -/
def oneOption : PTXOptions := PTXOptions.bot .generic .rfFr

/-- **R6 mutant (audit GPU-08).** The hand-off's hang at the one option `oneOption`. -/
@[stratum L]
theorem l_hangs_one_option :
    Hangs (Ax (PTX95 Handoff.handoff Handoff.obs oneOption) Handoff.N) Handoff.twoClusters
      (cudaStated Handoff.cobs) :=
  Handoff.twoCta_hangs _

/--
error: R6: GPUCore.Tests.Lint.l_hangs_one_option is @[stratum L] and concludes with Hangs over a PTX 9.5 contract, which lets each option have its own launch and execution; a hang over PTX 9.5 is stated as HangsAtTops, one launch and one execution at every member of PTXOptions.tops
-/
#guard_msgs in
#lint_strata l_hangs_one_option

/-- **R6 mutant.** The hand-off's hang at each member of `PTXOptions.tops`
separately, round 103's accepted shape: `Hangs` is existential, so each option may have its own
launch and execution (`toyFam_hangs` and `toyFam_no_cert` below). -/
@[stratum L]
theorem l_hangs_per_option (o : PTXOptions) (_ : o ∈ PTXOptions.tops) :
    Hangs (Ax (PTX95 Handoff.handoff Handoff.obs o) Handoff.N) Handoff.twoClusters
      (cudaStated Handoff.cobs) :=
  Handoff.twoCta_hangs o

/--
error: R6: GPUCore.Tests.Lint.l_hangs_per_option is @[stratum L] and concludes with Hangs over a PTX 9.5 contract, which lets each option have its own launch and execution; a hang over PTX 9.5 is stated as HangsAtTops, one launch and one execution at every member of PTXOptions.tops
---
error: R6: GPUCore.Tests.Lint.l_hangs_per_option is @[stratum L], concludes with a hang and takes the hypothesis x✝ : o ∈ PTXOptions.tops, so it is no evidence of a hang: a hang over the PTX execution space or a PTX 9.5 contract assumes nothing beyond its parameters, unless it transfers a hang it takes, and takes no launch or execution, which its HangsAtTops certificate states
-/
#guard_msgs in
#lint_strata l_hangs_per_option

/-- **R6 mutant.** A hang at the members of `PTXOptions.tops ∩ ∅`, which are none,
so it holds of a hang at no option; round 103's check accepted it, since its premise names `o` and
`PTXOptions.tops`. -/
@[stratum L]
theorem l_hangs_no_option (o : PTXOptions) (h : o ∈ PTXOptions.tops ∩ ∅) :
    Hangs (Ax (PTX95 Handoff.handoff Handoff.obs o) Handoff.N) Handoff.twoClusters
      (cudaStated Handoff.cobs) := by
  simp at h

/--
error: R6: GPUCore.Tests.Lint.l_hangs_no_option is @[stratum L] and concludes with Hangs over a PTX 9.5 contract, which lets each option have its own launch and execution; a hang over PTX 9.5 is stated as HangsAtTops, one launch and one execution at every member of PTXOptions.tops
---
error: R6: GPUCore.Tests.Lint.l_hangs_no_option is @[stratum L], concludes with a hang and takes the hypothesis h : o ∈ PTXOptions.tops ∩ ∅, so it is no evidence of a hang: a hang over the PTX execution space or a PTX 9.5 contract assumes nothing beyond its parameters, unless it transfers a hang it takes, and takes no launch or execution, which its HangsAtTops certificate states
-/
#guard_msgs in
#lint_strata l_hangs_no_option

/-- **R6 mutant.** A certificate whose family takes the contract at the one option
`oneOption` at every option, so it is the hang at `oneOption` only. -/
@[stratum L]
theorem l_cert_one_option :
    HangsAtTops (fun _ => Ax (PTX95 Handoff.handoff Handoff.obs oneOption) Handoff.N)
      Handoff.twoClusters (cudaStated Handoff.cobs) :=
  ⟨⟨Handoff.twoL, ⟨by decide, rfl⟩, Handoff.starveX Handoff.twoL,
    fun _ _ => (⟨Handoff.starve_allowed Handoff.twoL oneOption, trivial⟩ : _ ∧ _),
    Or.inl (Handoff.starve_infiniteRun Handoff.twoL),
    Handoff.starve_fair, Handoff.starve_not_complete _, fun h => (h : False)⟩⟩

/--
error: R6: GPUCore.Tests.Lint.l_cert_one_option is @[stratum L] and concludes with HangsAtTops over a family whose PTX 9.5 contract is at the option oneOption, not at the family's option
-/
#guard_msgs in
#lint_strata l_cert_one_option

/-- **Accepted.** The hand-off's hang at every member of `PTXOptions.tops` by one
witness, a `HangCert`: the launch `twoL` and the execution `starveX twoL`, an execution of `PTX95
handoff obs o` at every option `o`. It is `Handoff.twoCta_hangs_across_clusters`, whose statement
it has (B151: before, the same certificate was built here again). One example. -/
@[stratum L]
theorem l_hangs_all_tops :
    HangsAtTops (fun o => Ax (PTX95 Handoff.handoff Handoff.obs o) Handoff.N)
      Handoff.twoClusters (cudaStated Handoff.cobs) :=
  Handoff.twoCta_hangs_across_clusters

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata l_hangs_all_tops

/-- The certificate gives the per-option hang back. -/
example : ∀ o ∈ PTXOptions.tops,
    Hangs (Ax (PTX95 Handoff.handoff Handoff.obs o) Handoff.N) Handoff.twoClusters
      (cudaStated Handoff.cobs) :=
  l_hangs_all_tops.hangs

/-- **R6 mutant.** A hang over every member of `PTXOptions.tops` from `False`:
round 104 read only the conclusion, so the hypothesis made any family hang. -/
@[stratum L]
theorem l_false (h : False) :
    HangsAtTops (fun o => Ax (PTX95 Handoff.handoff Handoff.obs o) Handoff.N)
      Handoff.twoClusters (cudaStated Handoff.cobs) :=
  h.elim

/--
error: R6: GPUCore.Tests.Lint.l_false is @[stratum L], concludes with a hang and takes the hypothesis h : False, so it is no evidence of a hang: a hang over the PTX execution space or a PTX 9.5 contract assumes nothing beyond its parameters, unless it transfers a hang it takes, and takes no launch or execution, which its HangsAtTops certificate states
-/
#guard_msgs in
#lint_strata l_false

/-- **R6 mutant.** `l_false` with an execution among its parameters: its
hypothesis `False` is no property of it, and since audit 107 H4 no binder of a hang over the PTX
execution space is a witness, so the execution is a parameter its conclusion does not use. -/
@[stratum L]
theorem l_witness_false (_X : (PTX.ptxSpace Handoff.handoff Handoff.obs).Exec Handoff.twoL)
    (h : False) :
    HangsAtTops (fun o => Ax (PTX95 Handoff.handoff Handoff.obs o) Handoff.N)
      Handoff.twoClusters (cudaStated Handoff.cobs) :=
  h.elim

/--
error: R6: GPUCore.Tests.Lint.l_witness_false is @[stratum L], concludes with a hang and takes the parameter _X : (PTX.ptxSpace Handoff.handoff Handoff.obs).Exec Handoff.twoL, which its conclusion does not use, and a hang over the PTX execution space or a PTX 9.5 contract takes no launch or execution, which its HangsAtTops certificate states
---
error: R6: GPUCore.Tests.Lint.l_witness_false is @[stratum L], concludes with a hang and takes the hypothesis h : False, so it is no evidence of a hang: a hang over the PTX execution space or a PTX 9.5 contract assumes nothing beyond its parameters, unless it transfers a hang it takes, and takes no launch or execution, which its HangsAtTops certificate states
-/
#guard_msgs in
#lint_strata l_witness_false

/-- The family that takes the contract at `oneOption` at every option, named by a definition. -/
noncomputable def constFam : PTXOptions → Semantics (PTX.ptxSpace Handoff.handoff Handoff.obs) :=
  fun _ => Ax (PTX95 Handoff.handoff Handoff.obs oneOption) Handoff.N

/-- **R6 mutant.** `l_cert_one_option` over the family named `constFam`: shift
104 did not unfold the family, so it passed. -/
@[stratum L]
theorem l_named : HangsAtTops constFam Handoff.twoClusters (cudaStated Handoff.cobs) :=
  l_cert_one_option

/--
error: R6: GPUCore.Tests.Lint.l_named is @[stratum L] and concludes with HangsAtTops over a family whose PTX 9.5 contract is at the option oneOption, not at the family's option
-/
#guard_msgs in
#lint_strata l_named

/-- The contract at `oneOption`, named by a definition. -/
noncomputable def oneContract := PTX95 Handoff.handoff Handoff.obs oneOption

/-- **R6 mutant.** `l_cert_one_option` with its contract under the
definition `oneContract`, below the family's head `Ax`: round 104 rejected it since the family
names no contract once unfolded at its head; R6 now unfolds the contract that determines the
semantics, which is at the option `oneOption`. -/
@[stratum L]
theorem l_hidden :
    HangsAtTops (fun _ => Ax oneContract Handoff.N) Handoff.twoClusters
      (cudaStated Handoff.cobs) :=
  l_cert_one_option

/--
error: R6: GPUCore.Tests.Lint.l_hidden is @[stratum L] and concludes with HangsAtTops over a family whose PTX 9.5 contract is at the option oneOption, not at the family's option
-/
#guard_msgs in
#lint_strata l_hidden

/-- The semantics `Ax oneContract N` of the hand-off at `oneOption`, whatever the contract given:
it discards its argument. -/
noncomputable def ignoreContract (_ : Contract (PTX.ptxSpace Handoff.handoff Handoff.obs) PTXVocab) :
    Semantics (PTX.ptxSpace Handoff.handoff Handoff.obs) :=
  Ax oneContract Handoff.N

/-- **R6 mutant.** `l_cert_one_option` over `fun o => ignoreContract (PTX95
handoff obs o)`, a constant family that names `PTX95` at the family's option in an argument it
discards: round 105 read that application's option and passed it. -/
@[stratum L]
theorem l_ignored :
    HangsAtTops (fun o => ignoreContract (PTX95 Handoff.handoff Handoff.obs o))
      Handoff.twoClusters (cudaStated Handoff.cobs) :=
  l_cert_one_option

/--
error: R6: GPUCore.Tests.Lint.l_ignored is @[stratum L] and concludes with HangsAtTops over a family whose PTX 9.5 contract is at the option oneOption, not at the family's option
-/
#guard_msgs in
#lint_strata l_ignored

/-- **R6 mutant.** `l_hangs_one_option` with its contract under the definition
`oneContract`: its semantics `Ax oneContract N` is determined by a PTX 9.5 contract, though its
conclusion names none once unfolded at its head. -/
@[stratum L]
theorem l_hangs_hidden :
    Hangs (Ax oneContract Handoff.N) Handoff.twoClusters (cudaStated Handoff.cobs) :=
  l_hangs_one_option

/--
error: R6: GPUCore.Tests.Lint.l_hangs_hidden is @[stratum L] and concludes with Hangs over a PTX 9.5 contract, which lets each option have its own launch and execution; a hang over PTX 9.5 is stated as HangsAtTops, one launch and one execution at every member of PTXOptions.tops
-/
#guard_msgs in
#lint_strata l_hangs_hidden

/-- The family `fun o => Ax (PTX95 handoff obs o) N`, named by a definition. -/
noncomputable def allFam : PTXOptions → Semantics (PTX.ptxSpace Handoff.handoff Handoff.obs) :=
  fun o => Ax (PTX95 Handoff.handoff Handoff.obs o) Handoff.N

/-- **Accepted.** `l_hangs_all_tops` over the family named `allFam`, which
unfolds to the contract at its option. One example. -/
@[stratum L]
theorem l_named_all_tops : HangsAtTops allFam Handoff.twoClusters (cudaStated Handoff.cobs) :=
  l_hangs_all_tops

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata l_named_all_tops

/-! A witness valid at one top and invalid at another: a toy family over
PTX 9.5 options on `famSpace`, the toy space `toySpace` with no complete execution, whose one
execution differs between the two fence proxy readings. It hangs at each member of
`PTXOptions.tops`, but no one execution hangs at every member, so the per-option statement does
not give a `HangsAtTops`. The space, specification and progress model are declared here, since the
bodies of `toySpec` and `toyPM` are not exposed. -/

/-- The toy space `toySpace` with no complete execution. Its body is exposed, so that the code of
`famSpec`, `famPM` and `toyFam` compiles. -/
@[expose] def famSpace : ExecSpace := { toySpace with complete := fun _ => False }

/-- The specification of the toy family: the one launch, the postcondition `True`, not every wait
blocking, and the step bound `0`. -/
def famSpec : Spec famSpace :=
  { admits := Set.univ, Meets := fun _ _ => True, blockingOnly := False, bound := fun _ => 0 }

/-- The progress model of the toy family, `toyPM`'s fields over `famSpace`. -/
def famPM : ProgressModel famSpace :=
  { guaranteed := fun _ _ _ _ => True, kick := fun _ _ => False, minimal := true,
    memFair := fun _ _ => False, env := { noKill := True, Holds := fun _ => True },
    admission := .kick }

/-- The wait time of the toy family's execution at the option `o`: `0` with the generic fence
proxy, `1` otherwise. -/
def toyWait (o : PTXOptions) : ℕ :=
  match o.fenceProxy with
  | .generic => 0
  | .notGeneric => 1

/-- The toy family: at the option `o`, the one execution `⟨0, 0, toyWait o, 0⟩`, no race, and no
stated rule for any operation key. -/
def toyFam (o : PTXOptions) : Semantics famSpace :=
  { execs := fun _ => {X | X = ⟨0, 0, toyWait o, 0⟩}, Race := fun _ => False,
    rule := fun _ =>
      ⟨FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32, .unspecified⟩ }

/-- **The toy family hangs at every member of `PTXOptions.tops`**, each by its own execution,
which is maximal (infinite), fair, not complete and not killed. All options. -/
theorem toyFam_hangs (o : PTXOptions) (_ : o ∈ PTXOptions.tops) : Hangs (toyFam o) famSpec famPM :=
  ⟨(), Set.mem_univ _, ⟨0, 0, toyWait o, 0⟩, rfl, Or.inl trivial,
    And.intro (fun h => False.elim h) (fun _ =>
      ⟨fun _ _ => Or.inl trivial, fun P => Empty.elim P, fun _ => Or.inl trivial,
        fun _ h _ => False.elim h, trivial⟩),
    id, id⟩

/-- **No certificate for the toy family**: its executions at the tops
`(PTXOptions.bot .generic .rfFr).top` and `(PTXOptions.bot .notGeneric .rfFr).top` differ in
their wait time, so no one execution is an execution at both. -/
theorem toyFam_no_cert : ¬ HangsAtTops toyFam famSpec famPM := fun ⟨c⟩ => by
  have h₀ : c.X = ⟨0, 0, 0, 0⟩ := c.execs _ (PTXOptions.top_mem (.bot .generic .rfFr))
  have h₁ : c.X = ⟨0, 0, 1, 0⟩ := c.execs _ (PTXOptions.top_mem (.bot .notGeneric .rfFr))
  exact absurd (congrArg ToyExec.wait (h₀.symm.trans h₁)) (by decide)

/-- **R7 mutant.** An E declaration whose statement mentions `NoLivenessUB`. -/
@[stratum E]
theorem e_mentions_no_ub {S : ExecSpace} (Sem : Semantics S) (Sp : Spec S)
    (PM : ProgressModel S) (V : LiveView S) (h : NoLivenessUB Sem Sp PM V) :
    NoLivenessUB Sem Sp PM V := h

/--
error: R7: GPUCore.Tests.Lint.e_mentions_no_ub has a statement that reaches NoLivenessUB and is not @[stratum L]
-/
#guard_msgs in
#lint_strata e_mentions_no_ub

/-! ## The whole module

`#lint_strata` alone checks every declaration of this module with a stratum or `@[stated_text]`,
in name order: the twenty-two mutants are rejected, and `l_hangs_all_tops`, `l_named_all_tops`,
`u_domain`, `u_tmem_grant`, `u_unconditional` and `uses_keyed` are accepted. -/

/--
error: R7: GPUCore.Tests.Lint.e_mentions_no_ub has a statement that reaches NoLivenessUB and is not @[stratum L]
---
error: R6: GPUCore.Tests.Lint.l_cert_one_option is @[stratum L] and concludes with HangsAtTops over a family whose PTX 9.5 contract is at the option oneOption, not at the family's option
---
error: R6: GPUCore.Tests.Lint.l_false is @[stratum L], concludes with a hang and takes the hypothesis h : False, so it is no evidence of a hang: a hang over the PTX execution space or a PTX 9.5 contract assumes nothing beyond its parameters, unless it transfers a hang it takes, and takes no launch or execution, which its HangsAtTops certificate states
---
error: R6: GPUCore.Tests.Lint.l_hangs_hidden is @[stratum L] and concludes with Hangs over a PTX 9.5 contract, which lets each option have its own launch and execution; a hang over PTX 9.5 is stated as HangsAtTops, one launch and one execution at every member of PTXOptions.tops
---
error: R6: GPUCore.Tests.Lint.l_hangs_no_option is @[stratum L] and concludes with Hangs over a PTX 9.5 contract, which lets each option have its own launch and execution; a hang over PTX 9.5 is stated as HangsAtTops, one launch and one execution at every member of PTXOptions.tops
---
error: R6: GPUCore.Tests.Lint.l_hangs_no_option is @[stratum L], concludes with a hang and takes the hypothesis h : o ∈ PTXOptions.tops ∩ ∅, so it is no evidence of a hang: a hang over the PTX execution space or a PTX 9.5 contract assumes nothing beyond its parameters, unless it transfers a hang it takes, and takes no launch or execution, which its HangsAtTops certificate states
---
error: R6: GPUCore.Tests.Lint.l_hangs_one_option is @[stratum L] and concludes with Hangs over a PTX 9.5 contract, which lets each option have its own launch and execution; a hang over PTX 9.5 is stated as HangsAtTops, one launch and one execution at every member of PTXOptions.tops
---
error: R6: GPUCore.Tests.Lint.l_hangs_per_option is @[stratum L] and concludes with Hangs over a PTX 9.5 contract, which lets each option have its own launch and execution; a hang over PTX 9.5 is stated as HangsAtTops, one launch and one execution at every member of PTXOptions.tops
---
error: R6: GPUCore.Tests.Lint.l_hangs_per_option is @[stratum L], concludes with a hang and takes the hypothesis x✝ : o ∈ PTXOptions.tops, so it is no evidence of a hang: a hang over the PTX execution space or a PTX 9.5 contract assumes nothing beyond its parameters, unless it transfers a hang it takes, and takes no launch or execution, which its HangsAtTops certificate states
---
error: R6: GPUCore.Tests.Lint.l_hidden is @[stratum L] and concludes with HangsAtTops over a family whose PTX 9.5 contract is at the option oneOption, not at the family's option
---
error: R6: GPUCore.Tests.Lint.l_ignored is @[stratum L] and concludes with HangsAtTops over a family whose PTX 9.5 contract is at the option oneOption, not at the family's option
---
error: R6: GPUCore.Tests.Lint.l_named is @[stratum L] and concludes with HangsAtTops over a family whose PTX 9.5 contract is at the option oneOption, not at the family's option
---
error: R6: GPUCore.Tests.Lint.l_not_a_shape is @[stratum L] and its statement does not conclude with Terminates, TerminatesOrKilled, Hangs, HangsAtTops or NoLivenessUB
---
error: R6: GPUCore.Tests.Lint.l_witness_false is @[stratum L], concludes with a hang and takes the parameter _X : (PTX.ptxSpace Handoff.handoff Handoff.obs).Exec Handoff.twoL, which its conclusion does not use, and a hang over the PTX execution space or a PTX 9.5 contract takes no launch or execution, which its HangsAtTops certificate states
---
error: R6: GPUCore.Tests.Lint.l_witness_false is @[stratum L], concludes with a hang and takes the hypothesis h : False, so it is no evidence of a hang: a hang over the PTX execution space or a PTX 9.5 contract assumes nothing beyond its parameters, unless it transfers a hang it takes, and takes no launch or execution, which its HangsAtTops certificate states
---
error: R5: GPUCore.Tests.Lint.stated_uses_reading is @[stated_text] and reaches the clause GPUCore.Tests.Footprint.BarPhase, with the tiers {reading, measured}
---
error: R1: GPUCore.Tests.Lint.u_host_progress is @[stratum U] and reaches the clause GPUCore.Tests.Lint.HostProgress, of kind prog, a progress or availability clause
---
error: R1: GPUCore.Tests.Lint.u_mentions_wait is @[stratum U] and reaches liveness-only GPUCore.LiveView, GPUCore.LivenessUB
---
error: R1: GPUCore.Tests.Lint.u_names_pm is @[stratum U] and reaches liveness-only GPUCore.Admission, GPUCore.EnvPremises, GPUCore.ProgressModel
---
error: R1: GPUCore.Tests.Lint.u_uses_res_ext is @[stratum U] and reaches the clause GPUCore.Tests.Lint.ResExt, of kind res, which is not a stated resource-safety rule or release condition
---
error: R2: GPUCore.Tests.Lint.uses_contradicted reaches the clause GPUCore.Tests.Lint.BarCount, with the status {contradicted}
---
error: R3: GPUCore.Tests.Lint.uses_denied reaches the denied clause GPUCore.Tests.Lint.ReadBeforeArrive, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R4: GPUCore.Tests.Lint.uses_no_isa reaches the numeric clause GPUCore.Tests.Lint.NumNoIsa, whose operation key GPUCore.Tests.Lint.noIsaKey lacks isa
---
error: R4: GPUCore.Tests.Lint.uses_no_uuid reaches the clause GPUCore.Tests.Lint.ArriveMeasured, whose measured entry TOY-ARRIVE cites an experiment without uuid
---
error: R4: GPUCore.Tests.Lint.uses_unkeyed reaches the numeric clause GPUCore.Tests.Lint.NumUnkeyed, which names no operation key
-/
#guard_msgs in
#lint_strata

/-! ## R6 fails closed on a `Hangs`

A `Hangs` over the PTX execution space whose semantics R6 cannot read as `Ax` or `Hw` of a PTX 9.5
contract is rejected (GPUCore/Lint.lean `hangUnread`). These declarations follow the module's
`#lint_strata` above, so its list stays as it was. -/

/-- `Ax oneContract Handoff.N` rebuilt from its three fields: definitionally that semantics, with
the head `Semantics.mk`, so `governingOption` does not reach its contract. -/
noncomputable def copySem : Semantics (PTX.ptxSpace Handoff.handoff Handoff.obs) :=
  ⟨(Ax oneContract Handoff.N).execs, (Ax oneContract Handoff.N).Race,
    (Ax oneContract Handoff.N).rule⟩

/-- **Mutant.** The one-option hang `l_hangs_hidden` over the copy `copySem`. -/
@[stratum L]
theorem l_hangs_copy : Hangs copySem Handoff.twoClusters (cudaStated Handoff.cobs) :=
  l_hangs_hidden

/--
error: R6: GPUCore.Tests.Lint.l_hangs_copy is @[stratum L] and concludes with Hangs over the PTX execution space, whose semantics is not Ax or Hw of a contract once unfolded at its head, so the contract that determines it cannot be inspected; R6 fails closed: a hang over the PTX execution space is stated as HangsAtTops, one launch and one execution at every member of PTXOptions.tops
-/
#guard_msgs in
#lint_strata l_hangs_copy

/-- **Mutant.** The same, the copy written out in the statement. -/
@[stratum L]
theorem l_hangs_mk :
    Hangs ⟨(Ax oneContract Handoff.N).execs, (Ax oneContract Handoff.N).Race,
      (Ax oneContract Handoff.N).rule⟩ Handoff.twoClusters (cudaStated Handoff.cobs) :=
  l_hangs_hidden

/--
error: R6: GPUCore.Tests.Lint.l_hangs_mk is @[stratum L] and concludes with Hangs over the PTX execution space, whose semantics is not Ax or Hw of a contract once unfolded at its head, so the contract that determines it cannot be inspected; R6 fails closed: a hang over the PTX execution space is stated as HangsAtTops, one launch and one execution at every member of PTXOptions.tops
-/
#guard_msgs in
#lint_strata l_hangs_mk

/-- **Accepted.** The hang of `toyFam` at the top `(PTXOptions.bot .generic .rfFr).top` over the
toy space `famSpace`, which is not the PTX execution space, so no PTX 9.5 contract determines its
semantics, a structure instance that `governingOption` does not read. -/
@[stratum L]
theorem l_hangs_fam : Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) famSpec famPM :=
  toyFam_hangs _ (PTXOptions.top_mem (.bot .generic .rfFr))

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata l_hangs_fam

/-! ## R3's companions are `@[stratum L]` hangs that R6 accepts

Round 107 counted every declaration of the module that concludes with `Hangs` or `HangsAtTops`
and reaches the denied clause, so an E copy of a hang, or an L hang that R6 rejects, discharged
R3 for `uses_denied` (GPUCore/Lint.lean `companions`). These declarations follow the module's
`#lint_strata` above, so its list stays as it was. -/

/-- **Mutant.** An E copy of the accepted hang `l_hangs_fam` that reaches the
denied clause `ReadBeforeArrive`: it is no companion, and it reaches the clause itself. -/
@[stratum E]
theorem e_hangs_denied : Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) famSpec famPM :=
  have _ : ∀ X, ReadBeforeArrive X → True := fun _ _ => trivial
  l_hangs_fam

/-- **Mutant.** An L hang from `False` that reaches `ReadBeforeArrive`: R6 rejects
it, so it is no companion. -/
@[stratum L]
theorem l_hangs_denied_false (h : False) :
    Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) famSpec famPM :=
  have _ : ∀ X, ReadBeforeArrive X → True := fun _ _ => trivial
  h.elim

/--
error: R3: GPUCore.Tests.Lint.uses_denied reaches the denied clause GPUCore.Tests.Lint.ReadBeforeArrive, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.Lint.e_hangs_denied reaches the denied clause GPUCore.Tests.Lint.ReadBeforeArrive, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.Lint.l_hangs_denied_false reaches the denied clause GPUCore.Tests.Lint.ReadBeforeArrive, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R6: GPUCore.Tests.Lint.l_hangs_denied_false is @[stratum L], concludes with a hang and takes the hypothesis h : False, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata uses_denied e_hangs_denied l_hangs_denied_false

/-- **R6 mutant.** `l_witness_false` with the hypothesis `False ∧ X = X`, which
mentions the execution `X`: round 107 read it as a property of a witness. Over the PTX execution
space no binder is a witness, since a `HangsAtTops` certificate states its launch and execution. -/
@[stratum L]
theorem l_witness_and (X : (PTX.ptxSpace Handoff.handoff Handoff.obs).Exec Handoff.twoL)
    (h : False ∧ X = X) :
    HangsAtTops (fun o => Ax (PTX95 Handoff.handoff Handoff.obs o) Handoff.N)
      Handoff.twoClusters (cudaStated Handoff.cobs) :=
  h.1.elim

/--
error: R6: GPUCore.Tests.Lint.l_witness_and is @[stratum L], concludes with a hang and takes the parameter X : (PTX.ptxSpace Handoff.handoff Handoff.obs).Exec Handoff.twoL, which its conclusion does not use, and a hang over the PTX execution space or a PTX 9.5 contract takes no launch or execution, which its HangsAtTops certificate states
---
error: R6: GPUCore.Tests.Lint.l_witness_and is @[stratum L], concludes with a hang and takes the hypothesis h : False ∧ X = X, so it is no evidence of a hang: a hang over the PTX execution space or a PTX 9.5 contract assumes nothing beyond its parameters, unless it transfers a hang it takes, and takes no launch or execution, which its HangsAtTops certificate states
-/
#guard_msgs in
#lint_strata l_witness_and

/-- **Mutant.** The same hypothesis over the toy space `famSpace`,
which is not the PTX execution space: there a launch and an execution that the conclusion does not
use are witnesses, but a hypothesis must be about them alone (GPUCore/Lint.lean `aboutWitnesses`),
and its conjunct `False` is not. Round 109 read any hypothesis that mentions a witness as a property
of it and accepted this one, a residual of audit 107 H4. -/
@[stratum L]
theorem l_fam_witness_and {L : famSpace.Launch} (X : famSpace.Exec L) (h : False ∧ X = X) :
    Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) famSpec famPM :=
  h.1.elim

/--
error: R6: GPUCore.Tests.Lint.l_fam_witness_and is @[stratum L], concludes with a hang and takes the hypothesis h : False ∧ X = X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata l_fam_witness_and

/-- **Mutant.** An L hang that R6 accepts and that reaches `ReadBeforeArrive`
only in an unused implication to `True`, returning the unrelated hang `l_hangs_fam`: round 108
counted it as the companion of `uses_denied`. It asserts `ReadBeforeArrive` of no witness, and
`l_hangs_fam`, which its proof applies last, establishes no hang at it. -/
@[stratum L]
theorem l_hangs_denied : Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) famSpec famPM :=
  have _ : ∀ X, ReadBeforeArrive X → True := fun _ _ => trivial
  l_hangs_fam

/-- A specification of `famSpace` that admits no launch, so that no hang over it exists. -/
def noSpec : Spec famSpace :=
  { admits := ∅, Meets := fun _ _ => True, blockingOnly := False, bound := fun _ => 0 }

/-- **Mutant.** A circular transfer that reaches `ReadBeforeArrive`: from a hang
over `noSpec` to the same hang, which does not exist (the `example` below). It takes a supplied
hang, so it is not independently established. -/
@[stratum L]
theorem l_hangs_circ (h : Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM) :
    Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM :=
  have _ : ∀ X, ReadBeforeArrive X → True := fun _ _ => trivial
  h

/-- No hang over `noSpec` exists: it admits no launch. -/
example : ¬ Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM :=
  fun ⟨_, h, _⟩ => h

/-- **Mutant.** An introduction rule of the hang over `noSpec`, which does not
exist, from the contradictory premise `ReadBeforeArrive X ∧ X ≠ X`, which is about its execution
`X` alone and asserts the denied clause of it: R6 accepted it until round 136 (it now rejects
`X ≠ X`, `False` under a guard that holds: audit 135 H5), and round 110 counted it as the
companion of `ReadBeforeArrive`. An introduction rule is conditional, so it counts only where a
declaration that takes no premise and no witness applies it (GPUCore/Lint.lean
`establishesHangAt`), and none can discharge `X ≠ X`. -/
@[stratum L]
theorem l_circ_ne {L : famSpace.Launch} (X : famSpace.Exec L)
    (h : ReadBeforeArrive X ∧ X ≠ X) :
    Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM :=
  (h.2 rfl).elim

/--
error: R3: GPUCore.Tests.Lint.uses_denied reaches the denied clause GPUCore.Tests.Lint.ReadBeforeArrive, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.Lint.l_hangs_denied reaches the denied clause GPUCore.Tests.Lint.ReadBeforeArrive, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.Lint.l_hangs_circ reaches the denied clause GPUCore.Tests.Lint.ReadBeforeArrive, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.Lint.l_circ_ne reaches the denied clause GPUCore.Tests.Lint.ReadBeforeArrive, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R6: GPUCore.Tests.Lint.l_circ_ne is @[stratum L], concludes with a hang and takes the hypothesis h : ReadBeforeArrive X ∧ X ≠ X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata uses_denied l_hangs_denied l_hangs_circ l_circ_ne

/-- **The introduction rule of a hang at `ReadBeforeArrive`**, for every semantics
of `famSpace`: an execution of a semantics, maximal, fair under `famPM`, neither complete nor
killed, and in which the read comes before the arrival (`ReadBeforeArrive`), is a hang under
`famSpec`. Its premise asserts the denied clause of its execution, as `launchOrder_countermodel`
asserts `LaunchOrderGuaranteed`; it takes no supplied hang. -/
@[stratum L]
theorem l_hangs_early_of {Sem : Semantics famSpace} {L : famSpace.Launch} {X : famSpace.Exec L}
    (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ famPM.Fair X ∧ ¬ famSpace.complete X ∧ ¬ famSpace.killed X ∧
      ReadBeforeArrive X) :
    Hangs Sem famSpec famPM :=
  ⟨L, Set.mem_univ _, X, hX, h.1, h.2.1, h.2.2.1, h.2.2.2.1⟩

/-- The toy semantics whose one execution reads before it arrives: `⟨0, t + 1, 0, t⟩` at the
arrival time `t + 1`. -/
def earlyFam (t : ℕ) : Semantics famSpace :=
  { execs := fun _ => {X | X = ⟨0, t + 1, 0, t⟩}, Race := fun _ => False,
    rule := fun _ =>
      ⟨FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32, .unspecified⟩ }

/-- **The hang of `earlyFam t`**, for every arrival time `t + 1`, by `l_hangs_early_of`: its
execution `⟨0, t + 1, 0, t⟩` is maximal (infinite), fair, neither complete nor killed, and reads
before it arrives. Applying the introduction rule establishes a hang at `ReadBeforeArrive`. -/
@[stratum L]
theorem l_hangs_early (t : ℕ) : Hangs (earlyFam t) famSpec famPM :=
  l_hangs_early_of (L := ()) (X := ⟨0, t + 1, 0, t⟩) rfl
    ⟨Or.inl trivial, And.intro (fun h => False.elim h) (fun _ =>
      ⟨fun _ _ => Or.inl trivial, fun P => Empty.elim P, fun _ => Or.inl trivial,
        fun _ h _ => False.elim h, trivial⟩), id, id, Nat.lt_succ_self t⟩

/-- `l_hangs_early` at the arrival time `1`. -/
example : Hangs (earlyFam 0) famSpec famPM := l_hangs_early 0

/-- `l_hangs_early` at the arrival time `3`. -/
example : Hangs (earlyFam 2) famSpec famPM := l_hangs_early 2

/-! **Accepted.** `uses_denied`'s companion is `l_hangs_early`, the application
of the introduction rule `l_hangs_early_of`, which establishes a hang at `ReadBeforeArrive`
(GPUCore/Lint.lean `establishesHangAt`). Audit GPU-15: the introduction rule itself receives its
hang (`receivesHang`: its premise supplies every component of the hang), so it is no companion
by itself; its premise-free application supplies the hang at a concrete execution. -/

/--
info: lint_strata: 3 declarations, no violation
-/
#guard_msgs in
#lint_strata uses_denied l_hangs_early_of l_hangs_early

/-! **Audit 109 H3.** An introduction rule whose premises are not discharged is no independently
established hang. Each mutant below is an L hang over `noSpec`, which admits no launch, so that
its conclusion `H` does not exist (the `example` after `l_hangs_circ`); it takes an execution of
`famSpace` and a premise that asserts `ReadBeforeArrive` of it beside a hang claim or a premise
not about it. Round 109 counted each as a companion of `ReadBeforeArrive` (scratch/s110/a/verify/
R109-H3.lean, logs/s110/a/verify-base-h3.log); now none establishes a hang at it, none is an
introduction rule of one, R6 rejects each, and the introduction rule `l_hangs_early_of` and its
application `l_hangs_early` still establish one. -/

/-- **Mutant, the review's shape.** The premise `ReadBeforeArrive X ∧ H` supplies
the hang `H` under a conjunction. -/
@[stratum L]
theorem l_circ_and {L : famSpace.Launch} (X : famSpace.Exec L)
    (h : ReadBeforeArrive X ∧ Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM) :
    Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM :=
  h.2

/-- **Mutant.** The hang `H` under an existential over `True` in a conjunct. -/
@[stratum L]
theorem l_circ_ex {L : famSpace.Launch} (X : famSpace.Exec L)
    (h : ReadBeforeArrive X ∧
      ∃ _ : True, Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM) :
    Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM :=
  h.2.elim fun _ hh => hh

/-- A structure about the execution `X` of `famSpace` whose second field is the hang `H` over
`noSpec` (a hang claim hidden in a structure premise). -/
structure CircBox {L : famSpace.Launch} (X : famSpace.Exec L) : Prop where
  /-- The read of `X` comes before its arrival. -/
  early : ReadBeforeArrive X
  /-- The hang `H`. -/
  hang : Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM

/-- **Mutant.** The hang `H` as a field of the structure premise `CircBox X`. -/
@[stratum L]
theorem l_circ_struct {L : famSpace.Launch} (X : famSpace.Exec L) (h : CircBox X) :
    Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM :=
  h.hang

/-- **Mutant.** `False` beside `ReadBeforeArrive X`: no hang claim, but a premise
that is not about `X`. -/
@[stratum L]
theorem l_circ_false {L : famSpace.Launch} (X : famSpace.Exec L)
    (h : ReadBeforeArrive X ∧ False) :
    Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM :=
  h.2.elim

/-- **Mutant.** An admitted launch of `noSpec`, written out, under an arrow from a
property of `X`: the conclusion of the arrow is not about `X`. -/
@[stratum L]
theorem l_circ_arrow {L : famSpace.Launch} (X : famSpace.Exec L)
    (h : ReadBeforeArrive X ∧ (X = X → ∃ L' : famSpace.Launch, L' ∈ noSpec.admits)) :
    Hangs (toyFam (PTXOptions.bot .generic .rfFr).top) noSpec famPM :=
  (h.2 rfl).elim fun _ h' => h'.elim

/-- **Not counted, conservatively.** A hang that applies the companion
`l_hangs_early` under a premise about its witness `X`: R6 accepts it, and it is a hang, but a proof
that takes a premise may pass it undischarged to the companion it applies, so applying a companion
makes a companion only of a statement that takes no premise. -/
@[stratum L]
theorem l_apply_premise {L : famSpace.Launch} (X : famSpace.Exec L) (_h : X = X) :
    Hangs (earlyFam 0) famSpec famPM :=
  l_hangs_early 0

/-- **Not counted, conservatively.** `l_apply_premise` without its premise: R6
accepts it, and it takes no premise, but it takes the execution `X`, at which a proof could apply
an introduction rule, so applying a companion makes a companion only of a statement that takes no
launch or execution either (GPUCore/Lint.lean `takesNoWitness`). -/
@[stratum L]
theorem l_apply_witness {L : famSpace.Launch} (_X : famSpace.Exec L) :
    Hangs (earlyFam 0) famSpec famPM :=
  l_hangs_early 0

/-- info: lint_strata: 2 declarations, no violation -/
#guard_msgs in
#lint_strata l_apply_premise l_apply_witness

-- The six establish no hang at `ReadBeforeArrive`, nor do the introduction rules `l_circ_ne`
-- and `l_hangs_early_of`, which receives its hang (audit GPU-15), nor
-- `l_apply_witness`, which takes an execution, while the application `l_hangs_early` does.
/--
info: [false, false, false, false, false, false, false, false, false, true]
-/
#guard_msgs in
#eval show Lean.Meta.MetaM (List Bool) from
  [``l_circ_and, ``l_circ_ex, ``l_circ_struct, ``l_circ_false, ``l_circ_arrow,
    ``l_apply_premise, ``l_circ_ne, ``l_apply_witness, ``l_hangs_early_of,
    ``l_hangs_early].mapM (establishesHangAt ``ReadBeforeArrive · 4)

-- The R3 reading alone, without R6: the first three take a supplied hang (`takesSuppliedHang`),
-- and none of the five is an introduction rule of a hang at `ReadBeforeArrive`
-- (`introducesHangAt`), while `l_hangs_early_of` is and takes none; `l_circ_ne` was one until
-- round 136, when R6 came to reject its premise (`X ≠ X` is `False` under a guard
-- that holds), so it is about its execution no more (`aboutWitnessesAlone`).
/--
info: [(true, false), (true, false), (true, false), (false, false), (false, false), (false, true), (false, false)]
-/
#guard_msgs in
#eval show Lean.Meta.MetaM (List (Bool × Bool)) from
  [``l_circ_and, ``l_circ_ex, ``l_circ_struct, ``l_circ_false, ``l_circ_arrow,
    ``l_hangs_early_of, ``l_circ_ne].mapM fun n => do
    let t := (← Lean.getConstInfo n).type
    return (← takesSuppliedHang t, ← introducesHangAt ``ReadBeforeArrive t)

-- R6 rejects each of the five premises.
/--
error: R6: GPUCore.Tests.Lint.l_circ_and is @[stratum L], concludes with a hang and takes the hypothesis h : ReadBeforeArrive X ∧ Hangs (toyFam (PTXOptions.bot FenceProxy.generic CausalityShape.rfFr).top) noSpec famPM, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.Lint.l_circ_ex is @[stratum L], concludes with a hang and takes the hypothesis h : ReadBeforeArrive X ∧
  ∃ (_ : True), Hangs (toyFam (PTXOptions.bot FenceProxy.generic CausalityShape.rfFr).top) noSpec famPM, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.Lint.l_circ_struct is @[stratum L], concludes with a hang and takes the hypothesis h : CircBox X, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.Lint.l_circ_false is @[stratum L], concludes with a hang and takes the hypothesis h : ReadBeforeArrive X ∧ False, so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
---
error: R6: GPUCore.Tests.Lint.l_circ_arrow is @[stratum L], concludes with a hang and takes the hypothesis h : ReadBeforeArrive X ∧ (X = X → ∃ L', L' ∈ noSpec.admits), so it is no evidence of a hang: a hang statement assumes nothing beyond its parameters, unless it transfers a hang it takes or states a property of a launch or execution it takes
-/
#guard_msgs in
#lint_strata l_circ_and l_circ_ex l_circ_struct l_circ_false l_circ_arrow

/-! ## R3: a companion establishes its hang (audit GPU-15)

A declaration that reaches the denied clause `LaunchOrderGuaranteed` (CUDA-5.9.3.1-NO-LAUNCH-ORDER)
through `launchOrder`, beside three declarations that only receive what they conclude: two
introduction rules of a hang, `launchOrder_countermodel`'s shape, whose premises supply every
component of the hang (in one conjunction and in four premises), and a separation whose
unfairness under `launchOrder O` is a premise. R3 rejects all four (none is a companion), and
`receivesHang` reads the introduction rules, `l_hangs_early_of` and `launchOrder_countermodel` as
receiving their hang, and `l_hangs_early`, which takes no premise, as not. Once the module has
`lo_sep`, `launchOrder_separates`'s shape, whose unfairness under `launchOrder O` is no premise and
whose premise `ha` asserts the clause of its witnesses, the four are accepted: `lo_sep` is their
companion. Audit 112 H1: `lo_sep_two`, a separation whose hang is at another execution than its
unfairness, is no companion either, and is accepted beside `lo_sep`. -/

/-- **Not a companion (audit GPU-15).** `launchOrder_countermodel`'s shape: the hang under
`cudaStated O` from a premise that supplies it, beside the launch-order conjunct, which the
proof does not use. -/
@[stratum L]
theorem lo_proj {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {X : S.Exec L} (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X ∧
      ∃ a, LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a ∧
        ¬ S.started X a) :
    Hangs Sem Sp (cudaStated O) :=
  launchOrder_countermodel O hL hX h

/-- **Not a companion (audit GPU-15).** `lo_proj` with the components of the hang in four
premises and the launch-order guarantee in a fifth. -/
@[stratum L]
theorem lo_proj_split {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {X : S.Exec L} (hX : X ∈ Sem.execs L)
    (hm : X.Maximal) (hf : (cudaStated O).Fair X) (hc : ¬ S.complete X) (hk : ¬ S.killed X)
    (ha : ∃ a, LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a ∧
      ¬ S.started X a) :
    Hangs Sem Sp (cudaStated O) :=
  lo_proj O hL hX ⟨hm, hf, hc, hk, ha⟩

/-- **Not a companion (audit GPU-15).** A separation whose unfairness under `launchOrder O` is
the premise `hu`, so the progress model that reads the clause is supplied, not excluded. -/
@[stratum E]
theorem lo_sep_given {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {X : S.Exec L} (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) {a : S.Agent}
    (_ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a)
    (hu : ¬ (launchOrder O).Fair X) :
    Hangs Sem Sp (cudaStated O) ∧ ¬ (launchOrder O).Fair X :=
  ⟨⟨L, hL, X, hX, h⟩, hu⟩

/-- A declaration that reaches the denied clause `LaunchOrderGuaranteed` through `launchOrder`. -/
@[stratum E]
theorem lo_uses {S : ExecSpace} (O : CudaObs S) : cudaStated O ≤ launchOrder O :=
  cudaStated_le_launchOrder O

/-- **Not a companion (B147).** A closed hang under `launchOrder O`, which reads the denied clause,
of a semantics indexed by `Empty`, which its conclusion uses: it holds vacuously, R6 rejects it
(the binder `z` has a provably empty type), and so R3 does not count it. -/
@[stratum L]
theorem lo_empty {S : ExecSpace} {Sem : Empty → Semantics S} {Sp : Spec S} (O : CudaObs S)
    (z : Empty) : Hangs (Sem z) Sp (launchOrder O) :=
  z.elim

/-- **Not a companion (B147).** `lo_sep`'s shape without the premise `hn`, which the unfairness
under `launchOrder O` needs, and with a binder `z : Empty`, from which it follows vacuously; R3
counts no separation that takes a binder of a provably empty type. -/
@[stratum E]
theorem lo_sep_empty {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (_hL : L ∈ Sp.admits) {X : S.Exec L} (_hX : X ∈ Sem.execs L)
    (_h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) {a : S.Agent}
    (_ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a) (z : Empty) :
    Hangs Sem Sp (cudaStated O) ∧ ¬ (launchOrder O).Fair X :=
  z.elim

/-- **Not a companion.** `lo_sep`'s shape with the hang at one execution `Y` and
the unfairness under `launchOrder O` at another, `X`, of the same launch: `Hangs` is an
existential, so the hang is not tied to `X`, and no execution is shown to hang under
`cudaStated O` and to be excluded under `launchOrder O`. A separation's premises supply every
condition of the hang at `X` (GPUCore/Lint.lean `suppliesHangAt`); here `X ∈ Sem.execs L`,
`X.Maximal`, `(cudaStated O).Fair X` and `¬ S.complete X` are not supplied. -/
@[stratum E]
theorem lo_sep_two {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {Y : S.Exec L} (hY : Y ∈ Sem.execs L)
    (h : Y.Maximal ∧ (cudaStated O).Fair Y ∧ ¬ S.complete Y ∧ ¬ S.killed Y)
    {X : S.Exec L} (hk : ¬ S.killed X) {a : S.Agent}
    (ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a)
    (hn : ¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) :
    Hangs Sem Sp (cudaStated O) ∧ ¬ (launchOrder O).Fair X :=
  ⟨⟨L, hL, Y, hY, h⟩, launchOrder_not_fair O hk ha hn⟩

/-- **Not a companion.** `lo_sep`'s shape with the premise `hbad : X ≠ X` too,
which no execution meets: its premises supply the hang at `X` (`suppliesHangAt`), but no theorem
states their existential closure (GPUCore/Lint.lean `premisesCertified`), and none can, since the
closure is false. Before audit 114 H3 it counted (STATE D75; scratch/s115/b/verify/R114-H3.lean
at the base tree). -/
@[stratum E]
theorem lo_sep_ne {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (_hL : L ∈ Sp.admits) {X : S.Exec L} (_hX : X ∈ Sem.execs L)
    (_h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) {a : S.Agent}
    (_ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a)
    (_hn : ¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) (hbad : X ≠ X) :
    Hangs Sem Sp (cudaStated O) ∧ ¬ (launchOrder O).Fair X :=
  absurd rfl hbad

/--
error: R3: GPUCore.Tests.Lint.lo_uses reaches the denied clause GPUCore.LaunchOrderGuaranteed, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.Lint.lo_proj reaches the denied clause GPUCore.LaunchOrderGuaranteed, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.Lint.lo_proj_split reaches the denied clause GPUCore.LaunchOrderGuaranteed, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.Lint.lo_sep_given reaches the denied clause GPUCore.LaunchOrderGuaranteed, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.Lint.lo_sep_two reaches the denied clause GPUCore.LaunchOrderGuaranteed, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
---
error: R3: GPUCore.Tests.Lint.lo_sep_ne reaches the denied clause GPUCore.LaunchOrderGuaranteed, and its module GPUCoreTest.Lint has no companion of it: a @[stratum L] Hangs or HangsAtTops declaration without an R6 violation that reaches it and establishes a hang at it, with no hang claim in its binders, and either no premise, binders certified inhabited and a statement that reads it, or no premise, no launch or execution among its binders, binders certified inhabited and a proof that applies such a declaration or an introduction rule of a hang at it, one whose premises are about a launch or execution it takes alone and one of which asserts it of them (a binder is a premise, or a launch or execution, when its type is, unfolds to (at any of up to 1024 steps), returns or holds in a field of a constructor that can produce it, of any inductive type and to 4 levels, a proof, or a launch or execution; binders are certified inhabited when there is none, when instance search finds Nonempty of each in turn, or when a theorem of any module states their existential closure); or a separation, a @[stratum E] or @[stratum L] declaration that reaches it and concludes Hangs Sem Sp PM ∧ ¬ M.Fair X under a progress model M that reads it, with no hang claim and no binder of a provably empty type in its binders, no premise that reaches M, premises that supply every condition of the hang at X, and premises about a launch, execution or agent it takes alone, X among them, one of which asserts it of them, and a theorem of any module that states, up to definitional equality, the existential closure of its premises, so that they hold together (a reading: REDESIGN.md does not define the Fails companion, so only Hangs counts)
-/
#guard_msgs in
#lint_strata lo_uses lo_proj lo_proj_split lo_sep_given lo_sep_two lo_sep_ne

-- None of the five establishes a hang at `LaunchOrderGuaranteed`, nor does
-- `launchOrder_countermodel`; the separation `launchOrder_separates` does, with its certificate.
/--
info: [false, false, false, false, false, false, true]
-/
#guard_msgs in
#eval show Lean.Meta.MetaM (List Bool) from
  [``lo_proj, ``lo_proj_split, ``lo_sep_given, ``lo_sep_two, ``lo_sep_ne,
    ``launchOrder_countermodel, ``launchOrder_separates].mapM
    (establishesHangAt ``LaunchOrderGuaranteed · 4)

-- `lo_sep_ne` was a separation at the clause (`separatesAt`, statement only) until round 136, with
-- premises that lack a certificate; now it is none, since its premise `X ≠ X` is
-- `False` under a guard that holds, so it is about its witnesses no more.
/--
info: [(false, false), (true, true)]
-/
#guard_msgs in
#eval show Lean.Meta.MetaM (List (Bool × Bool)) from
  [``lo_sep_ne, ``launchOrder_separates].mapM fun n => do
    return (← separatesAt ``LaunchOrderGuaranteed (← Lean.getConstInfo n).type,
      ← premisesCertified n)

-- The introduction rules receive their hang; `l_hangs_early`, which takes no premise, does not.
/--
info: [true, true, true, true, false]
-/
#guard_msgs in
#eval show Lean.Meta.MetaM (List Bool) from
  [``lo_proj, ``lo_proj_split, ``l_hangs_early_of, ``launchOrder_countermodel,
    ``l_hangs_early].mapM fun n => do receivesHang (← Lean.getConstInfo n).type

/-- **The companion (audit GPU-15).** `launchOrder_separates`'s shape: a hang under `cudaStated O`
whose execution is not fair under `launchOrder O`, which reads the denied clause; the premise
`ha` asserts the clause of the witnesses, and the unfairness is proved from it. -/
@[stratum E]
theorem lo_sep {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {X : S.Exec L} (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) {a : S.Agent}
    (ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a)
    (hn : ¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) :
    Hangs Sem Sp (cudaStated O) ∧ ¬ (launchOrder O).Fair X :=
  launchOrder_separates O hL hX h ha hn

/-- info: lint_strata: 7 declarations, no violation -/
#guard_msgs in
#lint_strata lo_uses lo_proj lo_proj_split lo_sep_given lo_sep_two lo_sep_ne lo_sep

-- `lo_sep`'s premises have the closure of `launchOrder_separates`'s, which
-- `launchOrder_separates_premises` states; `lo_sep_ne`'s still have none.
/-- info: [true, false] -/
#guard_msgs in
#eval show Lean.Meta.MetaM (List Bool) from
  [``lo_sep, ``lo_sep_ne].mapM (establishesHangAt ``LaunchOrderGuaranteed · 4)

/-! ## Binders of a provably empty type (B146, B147)

A binder whose type is provably empty (GPUCore/Lint.lean `provablyEmpty`: instance search finds
`IsEmpty` of it, or simp rewrites `Nonempty` of it to `False`) makes a statement hold vacuously. R5
rejects a derivation whose clause takes one (B146), R6 a hang statement that takes one (B147), and
R3 counts no such hang or separation as a companion: `lo_empty` and `lo_sep_empty`, declared before
the guard of `lo_uses` above, which they leave rejected. Each R5 and R6 mutant is stated at the two
empty types `Empty` and `Fin 0`, which instance search finds, and at `{n : ℕ // n < 0}`, which has
no `IsEmpty` instance and which simp shows empty (STATE Next 5: `stated_neg` and
`l_hangs_neg` were accepted before); the accepted counterparts take `ℕ` (`stated_nat` here,
`l_hangs_early` above). -/

/-- A toy stated entry, of the clause `StatedEmpty`. -/
def statedEmptyE : Entry :=
  { id := "TOY-STATED-EMPTY", kind := "mem",
    ev := .stated { doc := doc, sec := "toy", text := "toy" }, status := .active,
    dir := "equal" }

/-- A toy stated clause over `Empty`. -/
@[clause statedEmptyE]
def StatedEmpty (_z : Empty) : Prop := True

/-- A toy entry derived from `statedEmptyE` by `derive_empty`. -/
def bogusEmptyE : Entry :=
  { id := "TOY-BOGUS-EMPTY", kind := "mem",
    ev := .derived ["GPUCore.Tests.Lint.statedEmptyE"] "GPUCore.Tests.Lint.derive_empty",
    status := .active, dir := "equal" }

/-- A toy derived clause over `Empty`: `False`. -/
@[clause bogusEmptyE]
def BogusEmpty (_z : Empty) : Prop := False

/-- **Mutant (B146).** The derivation of `BogusEmpty` from `StatedEmpty` at matching arguments; it
holds vacuously, since `Empty` has no element. -/
@[stratum E]
theorem derive_empty (z : Empty) (_h : StatedEmpty z) : BogusEmpty z := z.elim

/-- **Mutant (B146).** A theorem advertised as resting on stated text: `BogusEmpty z`, `False`. -/
@[stated_text, stratum E]
theorem stated_empty (z : Empty) : BogusEmpty z := derive_empty z trivial

/-- A toy stated entry, of the clause `StatedFin0`. -/
def statedFin0E : Entry :=
  { id := "TOY-STATED-FIN0", kind := "mem",
    ev := .stated { doc := doc, sec := "toy", text := "toy" }, status := .active,
    dir := "equal" }

/-- A toy stated clause over `Fin 0`. -/
@[clause statedFin0E]
def StatedFin0 (_i : Fin 0) : Prop := True

/-- A toy entry derived from `statedFin0E` by `derive_fin0`. -/
def bogusFin0E : Entry :=
  { id := "TOY-BOGUS-FIN0", kind := "mem",
    ev := .derived ["GPUCore.Tests.Lint.statedFin0E"] "GPUCore.Tests.Lint.derive_fin0",
    status := .active, dir := "equal" }

/-- A toy derived clause over `Fin 0`: `False`. -/
@[clause bogusFin0E]
def BogusFin0 (_i : Fin 0) : Prop := False

/-- **Mutant (B146).** The derivation of `BogusFin0` from `StatedFin0`; it holds vacuously. -/
@[stratum E]
theorem derive_fin0 (i : Fin 0) (_h : StatedFin0 i) : BogusFin0 i := i.elim0

/-- **Mutant (B146).** A theorem advertised as resting on stated text: `BogusFin0 i`, `False`. -/
@[stated_text, stratum E]
theorem stated_fin0 (i : Fin 0) : BogusFin0 i := derive_fin0 i trivial

/-- A toy stated entry, of the clause `StatedNat`. -/
def statedNatE : Entry :=
  { id := "TOY-STATED-NAT", kind := "mem",
    ev := .stated { doc := doc, sec := "toy", text := "toy" }, status := .active,
    dir := "equal" }

/-- A toy stated clause over `ℕ`. -/
@[clause statedNatE]
def StatedNat (n : ℕ) : Prop := n = n

/-- A toy entry derived from `statedNatE` by `derive_nat`. -/
def derivedNatE : Entry :=
  { id := "TOY-DERIVED-NAT", kind := "mem",
    ev := .derived ["GPUCore.Tests.Lint.statedNatE"] "GPUCore.Tests.Lint.derive_nat",
    status := .active, dir := "equal" }

/-- A toy derived clause over `ℕ`. -/
@[clause derivedNatE]
def DerivedNat (n : ℕ) : Prop := n + 0 = n

/-- **Accepted (B146).** The derivation of `DerivedNat` from `StatedNat`, over `ℕ`. -/
@[stratum E]
theorem derive_nat (n : ℕ) (_h : StatedNat n) : DerivedNat n := Nat.add_zero n

/-- **Accepted (B146).** A theorem advertised as resting on stated text: `DerivedNat n`. -/
@[stated_text, stratum E]
theorem stated_nat (n : ℕ) : DerivedNat n := derive_nat n rfl

/-- A toy stated entry, of the clause `StatedNeg`. -/
def statedNegE : Entry :=
  { id := "TOY-STATED-NEG", kind := "mem",
    ev := .stated { doc := doc, sec := "toy", text := "toy" }, status := .active,
    dir := "equal" }

/-- A toy stated clause over `{n : ℕ // n < 0}`. -/
@[clause statedNegE]
def StatedNeg (_z : {n : ℕ // n < 0}) : Prop := True

/-- A toy entry derived from `statedNegE` by `derive_neg`. -/
def bogusNegE : Entry :=
  { id := "TOY-BOGUS-NEG", kind := "mem",
    ev := .derived ["GPUCore.Tests.Lint.statedNegE"] "GPUCore.Tests.Lint.derive_neg",
    status := .active, dir := "equal" }

/-- A toy derived clause over `{n : ℕ // n < 0}`: `False`. -/
@[clause bogusNegE]
def BogusNeg (_z : {n : ℕ // n < 0}) : Prop := False

/-- **Mutant (STATE Next 5).** The derivation of `BogusNeg` from `StatedNeg`; it holds
vacuously, since `{n : ℕ // n < 0}` has no element (simp shows it; no `IsEmpty` instance does). -/
@[stratum E]
theorem derive_neg (z : {n : ℕ // n < 0}) (_h : StatedNeg z) : BogusNeg z :=
  absurd z.2 (Nat.not_lt_zero _)

/-- **Mutant (STATE Next 5).** A theorem advertised as resting on stated text:
`BogusNeg z`, `False`. -/
@[stated_text, stratum E]
theorem stated_neg (z : {n : ℕ // n < 0}) : BogusNeg z := derive_neg z trivial

/--
error: R5: GPUCore.Tests.Lint.stated_empty is @[stated_text] and reaches the clause GPUCore.Tests.Lint.BogusEmpty, whose derived entry TOY-BOGUS-EMPTY is not derived: the binder z : Empty of its proof GPUCore.Tests.Lint.derive_empty, an argument of its conclusion's clause, has a provably empty type (instance search finds IsEmpty of it, or simp rewrites Nonempty of it to False), so the derivation holds vacuously
---
error: R5: GPUCore.Tests.Lint.stated_fin0 is @[stated_text] and reaches the clause GPUCore.Tests.Lint.BogusFin0, whose derived entry TOY-BOGUS-FIN0 is not derived: the binder i : Fin 0 of its proof GPUCore.Tests.Lint.derive_fin0, an argument of its conclusion's clause, has a provably empty type (instance search finds IsEmpty of it, or simp rewrites Nonempty of it to False), so the derivation holds vacuously
---
error: R5: GPUCore.Tests.Lint.stated_neg is @[stated_text] and reaches the clause GPUCore.Tests.Lint.BogusNeg, whose derived entry TOY-BOGUS-NEG is not derived: the binder z : { n // n < 0 } of its proof GPUCore.Tests.Lint.derive_neg, an argument of its conclusion's clause, has a provably empty type (instance search finds IsEmpty of it, or simp rewrites Nonempty of it to False), so the derivation holds vacuously
-/
#guard_msgs in
#lint_strata stated_empty stated_fin0 stated_neg stated_nat

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata stated_nat

/-- **Mutant (B147).** A hang over `famSpace` of a semantics indexed by `Empty`, which the
conclusion uses; it holds vacuously. -/
@[stratum L]
theorem l_hangs_empty {Sem : Empty → Semantics famSpace} (z : Empty) :
    Hangs (Sem z) famSpec famPM :=
  z.elim

/-- **Mutant (B147).** A hang over `famSpace` of a semantics indexed by `Fin 0`; it holds
vacuously. -/
@[stratum L]
theorem l_hangs_fin0 {Sem : Fin 0 → Semantics famSpace} (i : Fin 0) :
    Hangs (Sem i) famSpec famPM :=
  i.elim0

/-- **Mutant (STATE Next 5; accepted before as a residual of STATE D75).** A hang of a
semantics indexed by `{n : ℕ // n < 0}`, which is empty: instance search finds no `IsEmpty` of it,
but simp rewrites `Nonempty` of it to `False`; it holds vacuously. -/
@[stratum L]
theorem l_hangs_neg {Sem : {n : ℕ // n < 0} → Semantics famSpace} (z : {n : ℕ // n < 0}) :
    Hangs (Sem z) famSpec famPM :=
  absurd z.2 (Nat.not_lt_zero _)

/--
error: R6: GPUCore.Tests.Lint.l_hangs_empty is @[stratum L], concludes with a hang and takes the parameter z : Empty, whose type is provably empty (instance search finds IsEmpty of it, or simp rewrites Nonempty of it to False), so it holds vacuously and is no evidence of a hang
---
error: R6: GPUCore.Tests.Lint.l_hangs_fin0 is @[stratum L], concludes with a hang and takes the parameter i : Fin 0, whose type is provably empty (instance search finds IsEmpty of it, or simp rewrites Nonempty of it to False), so it holds vacuously and is no evidence of a hang
---
error: R6: GPUCore.Tests.Lint.l_hangs_neg is @[stratum L], concludes with a hang and takes the parameter z : { n // n < 0 }, whose type is provably empty (instance search finds IsEmpty of it, or simp rewrites Nonempty of it to False), so it holds vacuously and is no evidence of a hang
---
error: R6: GPUCore.Tests.Lint.lo_empty is @[stratum L], concludes with a hang and takes the parameter z : Empty, whose type is provably empty (instance search finds IsEmpty of it, or simp rewrites Nonempty of it to False), so it holds vacuously and is no evidence of a hang
-/
#guard_msgs in
#lint_strata l_hangs_empty l_hangs_fin0 l_hangs_neg lo_empty lo_sep_empty

-- Neither `lo_empty` nor `lo_sep_empty` establishes a hang at `LaunchOrderGuaranteed`;
-- `l_hangs_early` still establishes one at `ReadBeforeArrive`.
/--
info: [false, false, true]
-/
#guard_msgs in
#eval show Lean.Meta.MetaM (List Bool) from do
  return [← establishesHangAt ``LaunchOrderGuaranteed ``lo_empty 4,
    ← establishesHangAt ``LaunchOrderGuaranteed ``lo_sep_empty 4,
    ← establishesHangAt ``ReadBeforeArrive ``l_hangs_early 4]

-- `provablyEmpty` at `Empty`, `Fin 0`, `{n : ℕ // n < 0}` and `ℕ × {n : ℕ // n < 0}` (empty), and
-- at `ℕ`, `{n : ℕ // n < 3}` and `Fin 3 × ℕ` (inhabited).
/--
info: [true, true, true, true, false, false, false]
-/
#guard_msgs in
#eval show Lean.Elab.Term.TermElabM (List Bool) from do
  let ts ← [← `(term| Empty), ← `(term| Fin 0), ← `(term| {n : ℕ // n < 0}),
    ← `(term| ℕ × {n : ℕ // n < 0}), ← `(term| ℕ), ← `(term| {n : ℕ // n < 3}),
    ← `(term| Fin 3 × ℕ)].mapM fun s => Lean.Elab.Term.elabTerm s none
  ts.mapM fun t => provablyEmpty t

/-! ## R3's third kind: certified binders, carried premises and witnesses (B174)

A declaration of R3's third kind takes no premise and no launch or execution, and, since
audit 115 H4, its binders are certified inhabited (GPUCore/Lint.lean `premisesCertified`), as a
closed hang's are (GPUCoreTest/LintCompanions.lean): `early_void`, at a binder of the empty
`Void0`, is no companion, while `early_nat` is. B174: a binder takes a premise or a witness when
its type is, unfolds to, returns or holds in a field of a constructor a proof, or a launch or
execution (`carries`): `l_plift`, a false premise behind `PLift`, and `l_fun_witness`, an execution
behind `Unit → _`, are no companions, while `l_plift_nat` and `l_fun_nat` take neither.
Audit 116 M2: `carries` read only structures, so `l_sum_witness`, an execution behind `_ ⊕ _`,
with its binder certified inhabited by `sum_exec_inhabited`, counted; it reads every constructor of
every inductive type now. Audit 117 M2: `carries` read a constructor's fields at the type's
parameters only, so `l_box_witness`, an execution behind the indexed `ExecBox`, counted, and
`l_tag_nat`, at `ExecTag 1`, whose only constructor `num` holds a natural number, did not; a
constructor now counts only when its result type unifies with the binder's type. Audit 117 M3:
`carries` tested `8` unfoldings and then `whnf`, so `l_alias_witness`, an execution behind nine
definitions, counted; it tests every unfolding now. -/

/-- An inductive type with no constructor: empty, though instance search finds no `IsEmpty` of
it, and a binder of it carries no proof, since it is no proposition and has no constructor. -/
inductive Void0 : Type

/-- `earlyFam 0`, indexed by an argument it ignores, so that a statement's conclusion uses its
binder. -/
def earlyAt {α : Sort _} (_ : α) : Semantics famSpace := earlyFam 0

/-- The semantics of `l_circ_ne`'s conclusion, indexed by an argument it ignores. -/
def famSemAt {α : Sort _} (_ : α) : Semantics famSpace :=
  toyFam (PTXOptions.bot .generic .rfFr).top

/-- The execution `⟨0, 1, 0, 0⟩`: written at `0`, arriving at `1`, read at `0`. -/
def x0 : ToyExec := ⟨0, 1, 0, 0⟩

/-- **Mutant.** `l_hangs_early 0` at every value of the empty `Void0`, so it
states nothing; round 115 counted it as R3's third kind. -/
@[stratum L]
theorem early_void (v : Void0) : Hangs (earlyAt v) famSpec famPM :=
  l_hangs_early 0

/-- **Accepted.** `l_hangs_early 0` at every natural number. -/
@[stratum L]
theorem early_nat (t : ℕ) : Hangs (earlyAt t) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant (B174).** A false premise behind `PLift`, from which `l_circ_ne`'s premise follows:
a hang over `noSpec`, which does not exist. Round 115 read `PLift (x0.write = 1)` as no premise,
so it counted. -/
@[stratum L]
theorem l_plift (h : PLift (x0.write = 1)) : Hangs (famSemAt h) noSpec famPM :=
  l_circ_ne (L := ()) x0 (absurd h.down (by decide))

/-- **Mutant (B174).** `l_apply_witness` with its execution behind `Unit → _`, which round 115
read as no witness. -/
@[stratum L]
theorem l_fun_witness (X : Unit → famSpace.Exec ()) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **Mutant.** `l_fun_witness` with its execution behind `_ ⊕ _`, a type of two
constructors, which round 116 read as no witness. -/
@[stratum L]
theorem l_sum_witness (X : famSpace.Exec () ⊕ famSpace.Exec ()) :
    Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_sum_witness`'s binder is inhabited** (one example): its existential closure, which
instance search does not give, at `x0`. -/
theorem sum_exec_inhabited : ∃ _ : famSpace.Exec () ⊕ famSpace.Exec (), True :=
  ⟨.inl x0, trivial⟩

/-- **Accepted (B174).** A binder `PLift ℕ`, which carries no proof. -/
@[stratum L]
theorem l_plift_nat (h : PLift ℕ) : Hangs (earlyAt h) famSpec famPM :=
  l_hangs_early 0

/-- **Accepted (B174).** A binder `Unit → ℕ`, which returns no launch or execution. -/
@[stratum L]
theorem l_fun_nat (f : Unit → ℕ) : Hangs (earlyAt f) famSpec famPM :=
  l_hangs_early 0

-- `takesNoPremise`, `takesNoWitness` and `establishesHangAt` at `ReadBeforeArrive`.
/--
info: [(true, true, false), (true, true, true), (false, true, false), (true, false, false), (true, false, false),
  (true, true, true), (true, true, true)]
-/
#guard_msgs in
#eval show Lean.Meta.MetaM (List (Bool × Bool × Bool)) from
  [``early_void, ``early_nat, ``l_plift, ``l_fun_witness, ``l_sum_witness, ``l_plift_nat,
    ``l_fun_nat].mapM
    fun n => do
      let t := (← Lean.getConstInfo n).type
      return (← takesNoPremise t, ← takesNoWitness t, ← establishesHangAt ``ReadBeforeArrive n 4)

-- What a binder's type carries: a subtype, a structure with a proof field (`CudaObs`'s
-- `group_equivalence`) and a function returning a proposition carry a proof, and `ℕ`, `Unit → ℕ`
-- and `PLift ℕ` do not; `Unit → famSpace.Exec ()` carries an execution and `famSpace.Launch → ℕ`
-- none.
/-- info: [true, true, true, false, false, false, true, false] -/
#guard_msgs in
open Lean Elab Term in
#eval show TermElabM (List Bool) from do
  let tys ← [← `(term| {n : ℕ // n < 0}), ← `(term| CudaObs famSpace), ← `(term| Unit → 0 = 1),
    ← `(term| ℕ), ← `(term| Unit → ℕ), ← `(term| PLift ℕ)].mapM fun s => do
      instantiateMVars (← elabType s)
  let ws ← [← `(term| Unit → famSpace.Exec ()), ← `(term| famSpace.Launch → ℕ)].mapM fun s => do
      instantiateMVars (← elabType s)
  return (← tys.mapM fun t => carries Meta.isProp 4 t) ++ (← ws.mapM fun t =>
    carries (fun e => return e.getAppFn.constName?.any hangWitnessTypes.contains) 4 t)

-- Audit 116 M2: every constructor of every inductive type, each read once. A sum, a list and two
-- `Option`s over a proof carry a proof, and `Option ℕ`, `Bool` and `Void0` do not; at
-- the bound, `4` levels of fields, the nest of five `Option`s over `Bool` carries one (fail
-- closed), and with `5` it does not. `_ ⊕ _` and `List` of executions carry an execution, and
-- `Option ℕ` and `ℕ → Bool ⊕ ℕ` none.
/-- info: [true, true, true, false, false, false, true, false, true, true, false, false] -/
#guard_msgs in
open Lean Elab Term in
#eval show TermElabM (List Bool) from do
  let tys ← [← `(term| ℕ ⊕ {n : ℕ // n < 0}), ← `(term| List (PLift ((0 : ℕ) = 1))),
    ← `(term| Option (Option (PLift ((0 : ℕ) = 1)))),
    ← `(term| Option ℕ), ← `(term| Bool), ← `(term| Void0)].mapM fun s => do
      instantiateMVars (← elabType s)
  let nest ← instantiateMVars
    (← elabType (← `(term| Option (Option (Option (Option (Option Bool)))))))
  let ws ← [← `(term| famSpace.Exec () ⊕ famSpace.Exec ()), ← `(term| List (famSpace.Exec ())),
    ← `(term| Option ℕ), ← `(term| ℕ → Bool ⊕ ℕ)].mapM fun s => do
      instantiateMVars (← elabType s)
  return (← tys.mapM fun t => carries Meta.isProp 4 t) ++
    [← carries Meta.isProp 4 nest, ← carries Meta.isProp 5 nest] ++ (← ws.mapM fun t =>
      carries (fun e => return e.getAppFn.constName?.any hangWitnessTypes.contains) 4 t)

/-- The audit 117 M2 box, indexed by the type it holds: `pack` holds a value of its index, and
`nat` holds nothing, at `ℕ` only. -/
inductive ExecBox : Type → Type 1 where
  | pack {α : Type} : α → ExecBox α
  | nat : ExecBox ℕ

/-- The value an `ExecBox α` holds, or `d` at `nat`: a box of executions supplies one. -/
@[expose] def ExecBox.unbox : {α : Type} → ExecBox α → α → α
  | _, .pack x, _ => x
  | _, .nat, d => d

/-- **`unbox` returns the packed execution** (one example, at every execution of `famSpace`). -/
theorem unbox_pack (X : famSpace.Exec ()) : (ExecBox.pack X).unbox x0 = X := rfl

/-- An indexed type whose constructor `exec` holds an execution at the index `0` only. -/
inductive ExecTag : ℕ → Type where
  | exec : famSpace.Exec () → ExecTag 0
  | num : ℕ → ExecTag 1

/-- **Every `ExecTag 1` is a `num`** (one example): the index rules `exec` out, so an `ExecTag 1`
holds no execution. -/
theorem execTag_one (t : ExecTag 1) : ∃ n, t = .num n := by
  cases t with
  | num n => exact ⟨n, rfl⟩

/-- `famSpace.Exec ()` behind one definition. -/
def ExecAlias1 : Type := famSpace.Exec ()
/-- `famSpace.Exec ()` behind two definitions. -/
def ExecAlias2 : Type := ExecAlias1
/-- `famSpace.Exec ()` behind three definitions. -/
def ExecAlias3 : Type := ExecAlias2
/-- `famSpace.Exec ()` behind four definitions. -/
def ExecAlias4 : Type := ExecAlias3
/-- `famSpace.Exec ()` behind five definitions. -/
def ExecAlias5 : Type := ExecAlias4
/-- `famSpace.Exec ()` behind six definitions. -/
def ExecAlias6 : Type := ExecAlias5
/-- `famSpace.Exec ()` behind seven definitions. -/
def ExecAlias7 : Type := ExecAlias6
/-- `famSpace.Exec ()` behind eight definitions. -/
def ExecAlias8 : Type := ExecAlias7
/-- `famSpace.Exec ()` behind nine definitions. -/
def ExecAlias9 : Type := ExecAlias8

/-- **Mutant.** `l_fun_witness` with its execution behind `ExecBox`, whose `pack`
holds it at the index; round 117 read `pack`'s field at an abstract type and counted it. -/
@[stratum L]
theorem l_box_witness (X : ExecBox (famSpace.Exec ())) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_box_witness`'s binder is inhabited** (one example), at `x0`. -/
theorem box_exec_inhabited : ∃ _ : ExecBox (famSpace.Exec ()), True :=
  ⟨.pack x0, trivial⟩

/-- **Accepted.** `l_hangs_early 0` at every `ExecTag 1`, which holds no execution
(`execTag_one`); round 117 read `exec`'s field, which only an `ExecTag 0` holds, and counted a
witness. -/
@[stratum L]
theorem l_tag_nat (t : ExecTag 1) : Hangs (earlyAt t) famSpec famPM :=
  l_hangs_early 0

/-- **`l_tag_nat`'s binder is inhabited** (one example), at `num 0`. -/
theorem tag_one_inhabited : ∃ _ : ExecTag 1, True :=
  ⟨.num 0, trivial⟩

/-- **Mutant.** `l_fun_witness` with its execution behind nine definitions; shift
117 tested `8` unfoldings and then `whnf`, which reduces `ExecAlias1` past `famSpace.Exec ()` to
`ToyExec`, and counted it. -/
@[stratum L]
theorem l_alias_witness (X : ExecAlias9) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_alias_witness`'s binder is inhabited** (one example), at `x0`. -/
theorem alias_exec_inhabited : ∃ _ : ExecAlias9, True :=
  ⟨x0, trivial⟩

-- Audit 117 M2 and M3: `takesNoPremise`, `takesNoWitness` and `establishesHangAt` at
-- `ReadBeforeArrive`. The boxed and the aliased executions are witnesses, so neither declaration is
-- R3's third kind; `l_tag_nat` takes none and is.
/-- info: [(true, false, false), (true, true, true), (true, false, false)] -/
#guard_msgs in
#eval show Lean.Meta.MetaM (List (Bool × Bool × Bool)) from
  [``l_box_witness, ``l_tag_nat, ``l_alias_witness].mapM fun n => do
    let t := (← Lean.getConstInfo n).type
    return (← takesNoPremise t, ← takesNoWitness t, ← establishesHangAt ``ReadBeforeArrive n 4)

-- Audit 117 M2: an execution in `ExecBox (famSpace.Exec ())` (through `pack`) and in `ExecTag 0`
-- (through `exec`), and, since the index is unknown, in a function `(n : ℕ) → ExecTag n`; none in
-- `ExecBox ℕ` or `ExecTag 1`. A proof in `ExecBox (0 = 1)`, none in `ExecBox ℕ`. Audit 117 M3:
-- an execution behind each of one to nine definitions.
/-- info: [true, true, true, false, false, true, false, true, true, true, true, true, true, true, true, true] -/
#guard_msgs in
open Lean Elab Term in
#eval show TermElabM (List Bool) from do
  let ws ← [← `(term| ExecBox (famSpace.Exec ())), ← `(term| ExecTag 0),
    ← `(term| (n : ℕ) → ExecTag n), ← `(term| ExecBox ℕ), ← `(term| ExecTag 1)].mapM fun s => do
      instantiateMVars (← elabType s)
  let tys ← [← `(term| ExecBox (PLift ((0 : ℕ) = 1))), ← `(term| ExecBox ℕ)].mapM fun s => do
      instantiateMVars (← elabType s)
  let as := [``ExecAlias1, ``ExecAlias2, ``ExecAlias3, ``ExecAlias4, ``ExecAlias5, ``ExecAlias6,
    ``ExecAlias7, ``ExecAlias8, ``ExecAlias9].map Lean.mkConst
  let w : Expr → MetaM Bool := fun e => return e.getAppFn.constName?.any hangWitnessTypes.contains
  return (← ws.mapM fun t => carries w 4 t) ++ (← tys.mapM fun t => carries Meta.isProp 4 t) ++
    (← as.mapM fun t => carries w 4 t)

/-! ### A failed unification is no proven clash

Round 118's `carriesInductive` skipped a constructor whose result type did not unify with a binder's
type of closed indices, and gave `false` at every type whose `whnf` is no inductive type or
quotient. So `l_flip_witness`, an execution behind `FlipBox true`, whose `pack false X` holds `X`
though `flipB ?b =?= true` is stuck, and `l_wrap_witness`, an execution behind `PayWrap`, whose
field `Pay ?b` is stuck, counted as R3's third kind (scratch/s119/b/verify/H2-flip.lean and
H2-pay.lean). A constructor is now skipped only when it provably produces no value of the type
(`cannotProduce`), an undecided one carries through its fields (failing closed at a field whose
type has a metavariable the unification left unsolved, since audit 119 H1; round 119 counted any
field), and a stuck type carries (fail closed): neither declaration is a companion, nor is
`l_pay_witness`, an execution in `Pay b` at its own `b`. `l_succ_nat`, at `SuccTag 0`, whose `exec` gives `SuccTag (n + 1)`, still takes
none: `n + 1` and `0` differ by constructors (`ctorClash`), though `?n` is unknown. -/

/-- Boolean negation, by cases. -/
@[expose] def flipB : Bool → Bool
  | true => false
  | false => true

/-- The audit 118 H2 box: `pack b x` holds the execution `x` at the index `flipB b`. -/
inductive FlipBox : Bool → Type where
  | pack (b : Bool) (x : famSpace.Exec ()) : FlipBox (flipB b)

/-- The execution a `FlipBox` holds. -/
@[expose] def FlipBox.unbox : {c : Bool} → FlipBox c → famSpace.Exec ()
  | _, .pack _ x => x

/-- **`pack false X` is a `FlipBox true`, and it holds `X`** (one example, at every execution of
`famSpace`). -/
theorem flipBox_true (X : famSpace.Exec ()) : (FlipBox.pack false X : FlipBox true).unbox = X :=
  rfl

/-- An execution at `true` and a natural number at `false`, by cases. -/
@[expose] def Pay : Bool → Type
  | true => famSpace.Exec ()
  | false => ℕ

/-- The audit 118 H2 wrapper: `mk b x` holds a `Pay b`. -/
inductive PayWrap : Type where
  | mk (b : Bool) (x : Pay b) : PayWrap

/-- The execution a `PayWrap` holds at `true`, or none. -/
@[expose] def PayWrap.get : PayWrap → Option (famSpace.Exec ())
  | .mk true x => some x
  | .mk false _ => none

/-- **`mk true X` holds `X`** (one example, at every execution of `famSpace`). -/
theorem payWrap_get (X : famSpace.Exec ()) : (PayWrap.mk true X).get = some X := rfl

/-- An indexed type whose constructor `exec` holds an execution at a successor index only. -/
inductive SuccTag : ℕ → Type where
  | exec (n : ℕ) : famSpace.Exec () → SuccTag (n + 1)
  | num : ℕ → SuccTag 0

/-- **Every `SuccTag 0` is a `num`** (one example): `exec` gives a successor index, so a
`SuccTag 0` holds no execution. -/
theorem succTag_zero (t : SuccTag 0) : ∃ n, t = .num n := by
  cases t with
  | num n => exact ⟨n, rfl⟩

/-- An opaque type: no constructor and no definition to compute, so a binder of it carries
nothing. -/
opaque OpaqueT : Type

/-- **Mutant.** `l_fun_witness` with its execution behind `FlipBox true`; round 118
took the stuck `flipB ?b =?= true` for a clash and counted it. -/
@[stratum L]
theorem l_flip_witness (X : FlipBox true) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_flip_witness`'s binder is inhabited** (one example), at `pack false x0`. -/
theorem flip_exec_inhabited : ∃ _ : FlipBox true, True :=
  ⟨.pack false x0, trivial⟩

/-- **Mutant.** `l_fun_witness` with its execution behind `PayWrap`; round 118 read
the stuck field `Pay ?b` as no inductive type and counted it. -/
@[stratum L]
theorem l_wrap_witness (X : PayWrap) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_wrap_witness`'s binder is inhabited** (one example), at `mk true x0`. -/
theorem wrap_exec_inhabited : ∃ _ : PayWrap, True :=
  ⟨.mk true x0, trivial⟩

/-- **Mutant.** An execution in `Pay b` at the statement's own `b`. -/
@[stratum L]
theorem l_pay_witness (b : Bool) (X : Pay b) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **Accepted.** `l_hangs_early 0` at every `SuccTag 0`, which holds no execution
(`succTag_zero`). -/
@[stratum L]
theorem l_succ_nat (t : SuccTag 0) : Hangs (earlyAt t) famSpec famPM :=
  l_hangs_early 0

/-- **`l_succ_nat`'s binder is inhabited** (one example), at `num 0`. -/
theorem succ_zero_inhabited : ∃ _ : SuccTag 0, True :=
  ⟨.num 0, trivial⟩

-- Audit 118 H2: `takesNoPremise`, `takesNoWitness` and `establishesHangAt` at `ReadBeforeArrive`.
-- The three mutants take a witness, so none is R3's third kind; `l_wrap_witness` and
-- `l_pay_witness` take a premise too, failing closed at the stuck `Pay ?b` and `Pay b`, while
-- `l_flip_witness` takes none since audit 119 H1 (its undecided `pack` carries through its fields
-- only, `Bool` and an execution, neither of which carries a proof); `l_succ_nat` takes neither and is.
/-- info: [(true, false, false), (false, false, false), (false, false, false), (true, true, true)] -/
#guard_msgs in
#eval show Lean.Meta.MetaM (List (Bool × Bool × Bool)) from
  [``l_flip_witness, ``l_wrap_witness, ``l_pay_witness, ``l_succ_nat].mapM fun n => do
    let t := (← Lean.getConstInfo n).type
    return (← takesNoPremise t, ← takesNoWitness t, ← establishesHangAt ``ReadBeforeArrive n 4)

-- Audit 118 H2: an execution in `FlipBox true` (an undecided `pack`), in `PayWrap` and in
-- `(b : Bool) → Pay b` (stuck at `?b` and at `b`), and in `Pay true`, which reduces to
-- `famSpace.Exec ()`; none in `Pay false`, in `SuccTag 0` (a proven clash) or in `OpaqueT`; one
-- in `SuccTag 1`, where `exec` unifies. A proof in the stuck `PayWrap` (fail closed), none in
-- `Pay false` or `SuccTag 0`.
/-- info: [true, true, true, true, false, false, false, true, true, false, false] -/
#guard_msgs in
open Lean Elab Term in
#eval show TermElabM (List Bool) from do
  let ws ← [← `(term| FlipBox true), ← `(term| PayWrap), ← `(term| (b : Bool) → Pay b),
    ← `(term| Pay true), ← `(term| Pay false), ← `(term| SuccTag 0), ← `(term| OpaqueT),
    ← `(term| SuccTag 1)].mapM fun s => do instantiateMVars (← elabType s)
  let tys ← [← `(term| PayWrap), ← `(term| Pay false), ← `(term| SuccTag 0)].mapM fun s => do
    instantiateMVars (← elabType s)
  let w : Expr → MetaM Bool := fun e => return e.getAppFn.constName?.any hangWitnessTypes.contains
  return (← ws.mapM fun t => carries w 4 t) ++ (← tys.mapM fun t => carries Meta.isProp 4 t)

/-! ### Indices equal but not definitionally

Round 119's `cannotProduce` took a failed unification at indices that are all closed terms for a
proof that a constructor produces no value of the type, so `l_prop_witness`, an execution behind
`PropBox True`, whose `pack` gives a `PropBox (True ∧ True)`, and `l_fext_witness`, an execution
behind `FunBox (fun n => n)`, whose `pack` gives a `FunBox (fun n => 0 + n)`, counted as R3's
third kind, though `and_self` (`propext`) and `funext` equate the indices and the casts of `pack X`
along them are values of the binders' types that hold `X` (scratch/s120/b/verify/H1-prop.lean,
H1-fun.lean and H1-type.lean, which prove the recovery). A constructor is now skipped only on a
clash of constructors or literals (`ctorClash`), so neither declaration is a companion.
`l_num_prop`, at `NumBox True`, whose undecided constructor has the one field `ℕ`, still takes
none: an undecided constructor carries only through a field whose type carries or has a
metavariable the unification left unsolved. -/

/-- The audit 119 H1 box: `pack x` holds the execution `x` at the index `True ∧ True`. -/
inductive PropBox : Prop → Type where
  | pack (x : famSpace.Exec ()) : PropBox (True ∧ True)

/-- A box indexed by a function: `pack x` holds the execution `x` at `fun n => 0 + n`. -/
inductive FunBox : (ℕ → ℕ) → Type where
  | pack (x : famSpace.Exec ()) : FunBox (fun n => 0 + n)

/-- A box whose constructor holds a natural number at the index `True ∧ True`. -/
inductive NumBox : Prop → Type where
  | num : ℕ → NumBox (True ∧ True)

/-- **Mutant.** `l_fun_witness` with its execution behind `PropBox True`; round 119
took the failed `True ∧ True =?= True` for a clash and counted it. -/
@[stratum L]
theorem l_prop_witness (X : PropBox True) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_prop_witness`'s binder is inhabited** (one example), at the cast of `pack x0`. -/
theorem prop_exec_inhabited : ∃ _ : PropBox True, True :=
  ⟨cast (congrArg PropBox (and_self True)) (.pack x0), trivial⟩

/-- **Mutant.** `l_fun_witness` with its execution behind `FunBox (fun n => n)`;
round 119 took the failed `(fun n => 0 + n) =?= fun n => n` for a clash and counted it. -/
@[stratum L]
theorem l_fext_witness (X : FunBox (fun n => n)) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_fext_witness`'s binder is inhabited** (one example), at the cast of `pack x0`. -/
theorem fext_exec_inhabited : ∃ _ : FunBox (fun n => n), True :=
  ⟨cast (congrArg FunBox (funext Nat.zero_add)) (.pack x0), trivial⟩

/-- **Accepted.** `l_hangs_early 0` at every `NumBox True`, which holds a natural
number only. -/
@[stratum L]
theorem l_num_prop (t : NumBox True) : Hangs (earlyAt t) famSpec famPM :=
  l_hangs_early 0

/-- **`l_num_prop`'s binder is inhabited** (one example), at the cast of `num 0`. -/
theorem num_prop_inhabited : ∃ _ : NumBox True, True :=
  ⟨cast (congrArg NumBox (and_self True)) (.num 0), trivial⟩

-- Audit 119 H1: `takesNoPremise`, `takesNoWitness` and `establishesHangAt` at `ReadBeforeArrive`.
-- The two mutants take a witness, so neither is R3's third kind; `l_num_prop` takes neither and is.
/-- info: [(true, false, false), (true, false, false), (true, true, true)] -/
#guard_msgs in
#eval show Lean.Meta.MetaM (List (Bool × Bool × Bool)) from
  [``l_prop_witness, ``l_fext_witness, ``l_num_prop].mapM fun n => do
    let t := (← Lean.getConstInfo n).type
    return (← takesNoPremise t, ← takesNoWitness t, ← establishesHangAt ``ReadBeforeArrive n 4)

-- Audit 119 H1: an execution in `PropBox True`, in `FunBox (fun n => n)` and in
-- `{n : ℕ // True} → PropBox True`, none in `NumBox True` or `PropBox False` (B188: round 120 read
-- `pack` there as undecided and its field, an execution, so it carried one, fail closed, though no
-- `PropBox False` exists; `True ∧ True` and `False` now clash, deciding differently); no proof in
-- `PropBox True` or `NumBox True`.
/-- info: [true, true, true, false, false, false, false] -/
#guard_msgs in
open Lean Elab Term in
#eval show TermElabM (List Bool) from do
  let ws ← [← `(term| PropBox True), ← `(term| FunBox (fun n => n)),
    ← `(term| {n : ℕ // True} → PropBox True), ← `(term| NumBox True),
    ← `(term| PropBox False)].mapM fun s => do instantiateMVars (← elabType s)
  let tys ← [← `(term| PropBox True), ← `(term| NumBox True)].mapM fun s => do
    instantiateMVars (← elabType s)
  let w : Expr → MetaM Bool := fun e => return e.getAppFn.constName?.any hangWitnessTypes.contains
  return (← ws.mapM fun t => carries w 4 t) ++ (← tys.mapM fun t => carries Meta.isProp 4 t)

/-! ### A unification that picks one of several solutions

Round 120's `carriesInductive` read a constructor's fields at the one solution a successful
unification picks. So `l_quot_witness`, an execution behind `QuotBox (qb false)`, whose `pack b x`
holds a `Pay b` at the index `qb b`, was read at `b := false` only, a `Pay false`, and counted as
R3's third kind, though `qb true = qb false` (`Quot.sound`) and the cast of `pack true X` is a
`QuotBox (qb false)` that holds `X` (`quotBox_cast`); likewise `l_const_witness`, behind
`ZeroBox (cz false)` at the constant `cz`, and `l_min_witness`, behind `MinBox (min 2 1)`
(scratch/s121/b/verify/H1-quot.lean, H1-const.lean and H1-min.lean), and `l_qwrap_witness`,
behind `QWrap`, whose field `QPairBox c (qb c)` was read at the one solution `c := true` of an
outer constructor's open field. A field is now read at the solution only when the index
determines it (`injMVars`) and the unification fixes none of the type's own metavariables, so
none of the four is a companion. `l_det_nat`, at `DetBox false`, whose index is `pack`'s field
`b`, still takes none: the index determines `b := false`, at which the field is a `Pay false`, a
natural number; and `OptBox (some false)` and `SuccPay 2` carry no execution, `some b` and `n + 1`
determining `b` and `n` through their constructors. -/

/-- The quotient of `Bool` by the full relation: one class. -/
@[expose] def QBool : Type := Quot (fun _ _ : Bool => True)

/-- The map of `Bool` onto `QBool`. -/
@[expose] def qb (b : Bool) : QBool := Quot.mk _ b

/-- `qb true` and `qb false` are equal (`Quot.sound`), though not definitionally. -/
theorem qb_true_eq : qb true = qb false := Quot.sound trivial

/-- The audit 120 H1 box: `pack b x` holds a `Pay b` at the index `qb b`. -/
inductive QuotBox : QBool → Type where
  | pack (b : Bool) (x : Pay b) : QuotBox (qb b)

/-- The execution a `QuotBox` holds at `true`, or none. -/
@[expose] def QuotBox.get : {c : QBool} → QuotBox c → Option (famSpace.Exec ())
  | _, .pack true x => some x
  | _, .pack false _ => none

/-- **The cast of `pack true X` is a `QuotBox (qb false)`, and it holds `X`** (one example, at
every execution of `famSpace`). -/
theorem quotBox_cast (X : famSpace.Exec ()) :
    (cast (congrArg QuotBox qb_true_eq) (QuotBox.pack true X)).get = some X := by
  have h : ∀ {c d : QBool} (e : c = d) (y : QuotBox c),
      (cast (congrArg QuotBox e) y).get = y.get := by
    intro c d e y; subst e; rfl
  exact h qb_true_eq (QuotBox.pack true X)

/-- The constant `0` on `Bool`. -/
@[expose] def cz (_ : Bool) : ℕ := 0

/-- A box whose index forgets the Boolean: `pack b x` holds a `Pay b` at `cz b`. -/
inductive ZeroBox : ℕ → Type where
  | pack (b : Bool) (x : Pay b) : ZeroBox (cz b)

/-- The execution a `ZeroBox` holds at `true`, or none. -/
@[expose] def ZeroBox.get : {n : ℕ} → ZeroBox n → Option (famSpace.Exec ())
  | _, .pack true x => some x
  | _, .pack false _ => none

/-- **`pack true X` is a `ZeroBox (cz false)`, and it holds `X`** (one example, at every execution
of `famSpace`). -/
theorem zeroBox_true (X : famSpace.Exec ()) :
    (ZeroBox.pack true X : ZeroBox (cz false)).get = some X :=
  rfl

/-- A box whose index collapses every `n ≥ 1` to `1`: `pack n x` holds a `Pay (n == 1)` at
`min n 1`. -/
inductive MinBox : ℕ → Type where
  | pack (n : ℕ) (x : Pay (n == 1)) : MinBox (min n 1)

/-- The execution a `MinBox` holds at `1`, or none. -/
@[expose] def MinBox.get : {k : ℕ} → MinBox k → Option (famSpace.Exec ())
  | _, .pack 1 x => some x
  | _, .pack _ _ => none

/-- **`pack 1 X` is a `MinBox (min 2 1)`, and it holds `X`** (one example, at every execution of
`famSpace`). -/
theorem minBox_one (X : famSpace.Exec ()) : (MinBox.pack 1 X : MinBox (min 2 1)).get = some X :=
  rfl

/-- A box at a parameter `c` and a `QBool` index: `pack x` holds a `Pay (!c)` at `qb true`. -/
inductive QPairBox (c : Bool) : QBool → Type where
  | pack (x : Pay (!c)) : QPairBox c (qb true)

/-- A wrapper whose field's type has the open Boolean `c` of its constructor at a parameter and in
an index. -/
inductive QWrap : Type where
  | mk (c : Bool) (y : QPairBox c (qb c)) : QWrap

/-- The field a `QPairBox` holds. -/
@[expose] def QPairBox.get {c : Bool} : {i : QBool} → QPairBox c i → Pay (!c)
  | _, .pack x => x

/-- The execution a `QWrap` holds at `false`, or none. -/
@[expose] def QWrap.get : QWrap → Option (famSpace.Exec ())
  | .mk false y => some y.get
  | .mk true _ => none

/-- A box whose index is its constructor's Boolean: `pack b x` holds a `Pay b` at `b`. -/
inductive DetBox : Bool → Type where
  | pack (b : Bool) (x : Pay b) : DetBox b

/-- A box whose index holds its constructor's Boolean under `some`. -/
inductive OptBox : Option Bool → Type where
  | pack (b : Bool) (x : Pay b) : OptBox (some b)

/-- A box at a successor index: `pack n x` holds a `Pay (n == 0)` at `n + 1`. -/
inductive SuccPay : ℕ → Type where
  | pack (n : ℕ) (x : Pay (n == 0)) : SuccPay (n + 1)

/-- **Mutant.** `l_fun_witness` with its execution behind `QuotBox (qb false)`;
round 120 read `pack`'s field at `b := false` only and counted it. -/
@[stratum L]
theorem l_quot_witness (X : QuotBox (qb false)) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_quot_witness`'s binder is inhabited** (one example), at `pack false 0`. -/
theorem quot_exec_inhabited : ∃ _ : QuotBox (qb false), True :=
  ⟨.pack false (0 : ℕ), trivial⟩

/-- **Mutant.** `l_fun_witness` with its execution behind `ZeroBox (cz false)`;
round 120 read `pack`'s field at `b := false` only and counted it. -/
@[stratum L]
theorem l_const_witness (X : ZeroBox (cz false)) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_const_witness`'s binder is inhabited** (one example), at `pack false 0`. -/
theorem const_exec_inhabited : ∃ _ : ZeroBox (cz false), True :=
  ⟨.pack false (0 : ℕ), trivial⟩

/-- **Mutant.** `l_fun_witness` with its execution behind `MinBox (min 2 1)`;
round 120 read `pack`'s field at `n := 2` only and counted it. -/
@[stratum L]
theorem l_min_witness (X : MinBox (min 2 1)) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_min_witness`'s binder is inhabited** (one example), at `pack 2 0`. -/
theorem min_exec_inhabited : ∃ _ : MinBox (min 2 1), True :=
  ⟨.pack 2 (0 : ℕ), trivial⟩

/-- **Mutant.** `l_fun_witness` with its execution behind `QWrap`; round 120 read
the field `QPairBox ?c (qb ?c)` of `mk` at the one solution `?c := true` and counted it. -/
@[stratum L]
theorem l_qwrap_witness (X : QWrap) : Hangs (earlyAt X) famSpec famPM :=
  l_hangs_early 0

/-- **`l_qwrap_witness`'s binder is inhabited** (one example), at `mk true (pack 0)`. -/
theorem qwrap_exec_inhabited : ∃ _ : QWrap, True :=
  ⟨.mk true (.pack (0 : ℕ)), trivial⟩

/-- **A `QWrap` holds an execution**: `mk false` of the cast of `pack X` holds `X` (one example,
at every execution of `famSpace`). -/
theorem qwrap_cast (X : famSpace.Exec ()) :
    (QWrap.mk false (cast (congrArg (QPairBox false) qb_true_eq) (QPairBox.pack X))).get =
      some X := by
  have h : ∀ {i j : QBool} (e : i = j) (y : QPairBox false i),
      (cast (congrArg (QPairBox false) e) y).get = y.get := by
    intro i j e y; subst e; rfl
  exact congrArg some (h qb_true_eq (QPairBox.pack X))

/-- **Accepted.** `l_hangs_early 0` at every `DetBox false`, which holds a natural
number only. -/
@[stratum L]
theorem l_det_nat (t : DetBox false) : Hangs (earlyAt t) famSpec famPM :=
  l_hangs_early 0

/-- **`l_det_nat`'s binder is inhabited** (one example), at `pack false 0`. -/
theorem det_nat_inhabited : ∃ _ : DetBox false, True :=
  ⟨.pack false (0 : ℕ), trivial⟩

-- Audit 120 H1: `takesNoPremise`, `takesNoWitness` and `establishesHangAt` at `ReadBeforeArrive`.
-- The four mutants take a witness and a premise (each field `Pay ?b` that the index does not
-- determine has a metavariable: fail closed), so none is R3's third kind; `l_det_nat` takes
-- neither and is.
/--
info: [(false, false, false), (false, false, false), (false, false, false), (false, false, false), (true, true, true)]
-/
#guard_msgs in
#eval show Lean.Meta.MetaM (List (Bool × Bool × Bool)) from
  [``l_quot_witness, ``l_const_witness, ``l_min_witness, ``l_qwrap_witness, ``l_det_nat].mapM
    fun n => do
      let t := (← Lean.getConstInfo n).type
      return (← takesNoPremise t, ← takesNoWitness t, ← establishesHangAt ``ReadBeforeArrive n 4)

-- Audit 120 H1: an execution in `QuotBox (qb false)`, `ZeroBox (cz false)`, `MinBox (min 2 1)`
-- and `QWrap` (undetermined fields), in `DetBox true` and `OptBox (some true)` (determined at
-- `true`), none in `DetBox false`, `OptBox (some false)` or `SuccPay 2` (determined at `false`
-- and `1`).
/-- info: [true, true, true, true, true, true, false, false, false] -/
#guard_msgs in
open Lean Elab Term in
#eval show TermElabM (List Bool) from do
  let ws ← [← `(term| QuotBox (qb false)), ← `(term| ZeroBox (cz false)),
    ← `(term| MinBox (min 2 1)), ← `(term| QWrap), ← `(term| DetBox true),
    ← `(term| OptBox (some true)), ← `(term| DetBox false), ← `(term| OptBox (some false)),
    ← `(term| SuccPay 2)].mapM fun s => do instantiateMVars (← elabType s)
  let w : Expr → MetaM Bool := fun e => return e.getAppFn.constName?.any hangWitnessTypes.contains
  ws.mapM fun t => carries w 4 t

/-! ### A proposition index that decides (B188)

Round 120's `ctorClash` had no evidence at propositions, so `PropBox False`, whose `pack` gives a
`PropBox (True ∧ True)`, carried an execution, though no value of it exists: `True ∧ True` and
`False` differ, as their decisions (`true` and `false`) show. Propositions that decide to different
booleans (`decideProp?`) now clash, so `PropBox False` and `PropBox ((1 : ℕ) = 2)` carry none;
`PropBox (True ∨ False)`, which decides as `True ∧ True` does (and `propext` equates the two), and
`PropBox (∀ n : ℕ, n + 0 = n)`, which has no `Decidable` instance, still carry one. -/

-- B188: no execution in `PropBox False` or `PropBox ((1 : ℕ) = 2)`; one in
-- `PropBox (True ∨ False)` and in `PropBox (∀ n : ℕ, n + 0 = n)`.
/-- info: [false, false, true, true] -/
#guard_msgs in
open Lean Elab Term in
#eval show TermElabM (List Bool) from do
  let ws ← [← `(term| PropBox False), ← `(term| PropBox ((1 : ℕ) = 2)),
    ← `(term| PropBox (True ∨ False)), ← `(term| PropBox (∀ n : ℕ, n + 0 = n))].mapM fun s => do
    instantiateMVars (← elabType s)
  let w : Expr → MetaM Bool := fun e => return e.getAppFn.constName?.any hangWitnessTypes.contains
  ws.mapM fun t => carries w 4 t

/-! ## A certificate stated through a definition

`premisesCertified` unfolds a candidate's statement at its head before the shape test
(`statesExists`), so a certificate stated through a definition counts: `lo_sep_true`, `lo_sep`
with one more premise, `True`, has a closure that no theorem states until
`lo_sep_true_premises` states it through the definition `LoSepTrueClosure`. -/

/-- **The separation `lo_sep` with one more premise, `True`.** Its closure is that of `lo_sep`'s
premises with `∧ True`. -/
@[stratum E]
theorem lo_sep_true {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {X : S.Exec L} (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) {a : S.Agent}
    (ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a)
    (hn : ¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) (_ht : True) :
    Hangs Sem Sp (cudaStated O) ∧ ¬ (launchOrder O).Fair X :=
  launchOrder_separates O hL hX h ha hn

/-- info: (true, false) -/
#guard_msgs in
#eval show Lean.Meta.MetaM (Bool × Bool) from do
  return (← separatesAt ``LaunchOrderGuaranteed (← Lean.getConstInfo ``lo_sep_true).type,
    ← premisesCertified ``lo_sep_true)

/-- The existential closure of `lo_sep_true`'s premises, as a definition. -/
def LoSepTrueClosure : Prop :=
  ∃ (S : ExecSpace.{0}) (Sem : Semantics S) (Sp : Spec S) (O : CudaObs S) (L : S.Launch)
    (X : S.Exec L) (a : S.Agent), L ∈ Sp.admits ∧ X ∈ Sem.execs L ∧
    (X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) ∧
    LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a ∧
    (¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) ∧ True

open GPUCore.Tests.ProgressModels in
/-- **The premises of `lo_sep_true` hold together**, stated through `LoSepTrueClosure` (one
example): at the toy machine of GPUCoreTest/ProgressModels.lean, Stream.0 with the run `s0Hang`
and thread `0`, as GPUCoreTest/LaunchOrderSat.lean's `launchOrder_separates_premises`. -/
theorem lo_sep_true_premises : LoSepTrueClosure :=
  ⟨toy, GPUCore.Tests.ProgressModels.toySem, GPUCore.Tests.ProgressModels.toySpec .stream0, toyObs,
    Prog.stream0, Run.s0Hang, 0, rfl, show (Run.row .s0Hang).prog = .stream0 from rfl,
    by toy_decide, by toy_decide, by decide, trivial⟩

/-- info: (true, true) -/
#guard_msgs in
#eval show Lean.Meta.MetaM (Bool × Bool) from do
  return (← premisesCertified ``lo_sep_true,
    ← establishesHangAt ``LaunchOrderGuaranteed ``lo_sep_true 4)

/-! ## A certificate behind nine definitions

`statesExists` stopped after `8` head unfoldings, so a certificate behind nine definitions was
none; it now ends at `whnf`, the reduction under which `isDefEq` matches the closure: the premises of
`lo_sep_zero`, `lo_sep` with one more premise, `(0 : ℕ) = 0`, are certified by
`lo_sep_zero_premises`, stated as `LoSepZero9`, nine definitions above its existential
`LoSepZero1`. `lo_sep_zero` is no separation (`separatesAt` is `false`: its premise `(0 : ℕ) = 0`
is about none of its witnesses, `aboutWitnessesAlone`), and none is needed: the regression is
`premisesCertified`, as in scratch/s117/b/verify/M3.lean, which reads it alone. -/

/-- **The separation `lo_sep` with one more premise, `(0 : ℕ) = 0`.** Its closure is that of
`lo_sep`'s premises with `∧ (0 : ℕ) = 0`. -/
@[stratum E]
theorem lo_sep_zero {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {X : S.Exec L} (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) {a : S.Agent}
    (ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a)
    (hn : ¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) (_hz : (0 : ℕ) = 0) :
    Hangs Sem Sp (cudaStated O) ∧ ¬ (launchOrder O).Fair X :=
  launchOrder_separates O hL hX h ha hn

-- Before its certificate: no separation, and no theorem states its closure.
/-- info: (false, false) -/
#guard_msgs in
#eval show Lean.Meta.MetaM (Bool × Bool) from do
  return (← separatesAt ``LaunchOrderGuaranteed (← Lean.getConstInfo ``lo_sep_zero).type,
    ← premisesCertified ``lo_sep_zero)

/-- The existential closure of `lo_sep_zero`'s premises, as a definition. -/
def LoSepZero1 : Prop :=
  ∃ (S : ExecSpace.{0}) (Sem : Semantics S) (Sp : Spec S) (O : CudaObs S) (L : S.Launch)
    (X : S.Exec L) (a : S.Agent), L ∈ Sp.admits ∧ X ∈ Sem.execs L ∧
    (X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) ∧
    LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a ∧
    (¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) ∧ (0 : ℕ) = 0

/-- `LoSepZero1`, behind one more definition. -/
def LoSepZero2 : Prop := LoSepZero1
/-- `LoSepZero1`, behind two more definitions. -/
def LoSepZero3 : Prop := LoSepZero2
/-- `LoSepZero1`, behind three more definitions. -/
def LoSepZero4 : Prop := LoSepZero3
/-- `LoSepZero1`, behind four more definitions. -/
def LoSepZero5 : Prop := LoSepZero4
/-- `LoSepZero1`, behind five more definitions. -/
def LoSepZero6 : Prop := LoSepZero5
/-- `LoSepZero1`, behind six more definitions. -/
def LoSepZero7 : Prop := LoSepZero6
/-- `LoSepZero1`, behind seven more definitions. -/
def LoSepZero8 : Prop := LoSepZero7
/-- `LoSepZero1`, behind eight more definitions: nine definitions above the existential. -/
def LoSepZero9 : Prop := LoSepZero8

-- Round 116's reading, `8` unfoldings, does not reach the existential; the `whnf` fallback does.
/-- info: (false, true, true) -/
#guard_msgs in
#eval show Lean.Meta.MetaM (Bool × Bool × Bool) from do
  let p := Lean.mkConst ``LoSepZero9
  let rec go : ℕ → Lean.Expr → Lean.Meta.MetaM Bool
    | 0, e => return (← Lean.Meta.whnfCore e).isAppOfArity ``Exists 2
    | n + 1, e => do
      let e ← Lean.Meta.whnfCore e
      if e.isAppOfArity ``Exists 2 then return true
      match ← Lean.Meta.unfoldDefinition? e with
      | some q => go n q
      | none => return false
  return (← go 8 p, (← statesExists 8 p).isSome, (← statesExists 0 p).isSome)

open GPUCore.Tests.ProgressModels in
/-- **The premises of `lo_sep_zero` hold together**, stated through `LoSepZero9` (one example), at
the witnesses of `lo_sep_true_premises`. -/
theorem lo_sep_zero_premises : LoSepZero9 :=
  show LoSepZero1 from
  ⟨toy, GPUCore.Tests.ProgressModels.toySem, GPUCore.Tests.ProgressModels.toySpec .stream0, toyObs,
    Prog.stream0, Run.s0Hang, 0, rfl, show (Run.row .s0Hang).prog = .stream0 from rfl,
    by toy_decide, by toy_decide, by decide, rfl⟩

-- After it: the premises are certified through the nine definitions; still no separation.
/-- info: (true, false) -/
#guard_msgs in
#eval show Lean.Meta.MetaM (Bool × Bool) from do
  return (← premisesCertified ``lo_sep_zero,
    ← establishesHangAt ``LaunchOrderGuaranteed ``lo_sep_zero 4)

/-! ## A certificate stated through an irreducible definition (B185)

`statesExists` ended at `whnf` at the default transparency, which does not unfold an
`@[irreducible]` definition, so a certificate stated through one was none
(scratch/s119/b/verify/N6-irr.lean). It now unfolds an irreducible head at `.all` transparency:
the premises of `lo_sep_one`, `lo_sep` with one more premise, `(1 : ℕ) = 1`, are certified by
`lo_sep_one_premises`, stated as the irreducible `LoSepOneClosure`. -/

/-- **The separation `lo_sep` with one more premise, `(1 : ℕ) = 1`.** Its closure is that of
`lo_sep`'s premises with `∧ (1 : ℕ) = 1`. -/
@[stratum E]
theorem lo_sep_one {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {X : S.Exec L} (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) {a : S.Agent}
    (ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a)
    (hn : ¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) (_h1 : (1 : ℕ) = 1) :
    Hangs Sem Sp (cudaStated O) ∧ ¬ (launchOrder O).Fair X :=
  launchOrder_separates O hL hX h ha hn

-- Before its certificate: no theorem states its closure.
/-- info: false -/
#guard_msgs in
#eval show Lean.Meta.MetaM Bool from premisesCertified ``lo_sep_one

/-- The existential closure of `lo_sep_one`'s premises, as an irreducible definition. -/
@[irreducible] def LoSepOneClosure : Prop :=
  ∃ (S : ExecSpace.{0}) (Sem : Semantics S) (Sp : Spec S) (O : CudaObs S) (L : S.Launch)
    (X : S.Exec L) (a : S.Agent), L ∈ Sp.admits ∧ X ∈ Sem.execs L ∧
    (X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) ∧
    LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a ∧
    (¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) ∧ (1 : ℕ) = 1

open GPUCore.Tests.ProgressModels in
/-- **The premises of `lo_sep_one` hold together**, stated through the irreducible
`LoSepOneClosure` (one example), at the witnesses of `lo_sep_true_premises`. -/
theorem lo_sep_one_premises : LoSepOneClosure := by
  unfold LoSepOneClosure
  exact ⟨toy, GPUCore.Tests.ProgressModels.toySem, GPUCore.Tests.ProgressModels.toySpec .stream0,
    toyObs, Prog.stream0, Run.s0Hang, 0, rfl, show (Run.row .s0Hang).prog = .stream0 from rfl,
    by toy_decide, by toy_decide, by decide, rfl⟩

-- After it: certified through the irreducible definition, with no `unseal`; the default `whnf`
-- alone stops at `LoSepOneClosure`.
/-- info: (true, false) -/
#guard_msgs in
#eval show Lean.Meta.MetaM (Bool × Bool) from do
  return (← premisesCertified ``lo_sep_one,
    (← Lean.Meta.whnf (Lean.mkConst ``LoSepOneClosure)).isAppOfArity ``Exists 2)


/-! ## An irreducible definition below the certificate's existential (B185's rest)

`premisesCertified` matched the existential that `statesExists` reaches against the closure at the
ambient transparency only, which does not unfold an `@[irreducible]` definition below that
existential's head, so a certificate stating a premise through one was none
(scratch/s122/b/verify/B185-rest.lean). A failed match is now tried again at `.all` transparency:
the premises of `lo_sep_three`, `lo_sep` with one more premise, `(3 : ℕ) = 3`, are certified by
`lo_sep_three_premises`, whose last premise is the irreducible `ThreeEq`. -/

/-- **The separation `lo_sep` with one more premise, `(3 : ℕ) = 3`.** Its closure is that of
`lo_sep`'s premises with `∧ (3 : ℕ) = 3`. -/
@[stratum E]
theorem lo_sep_three {S : ExecSpace} {Sem : Semantics S} {Sp : Spec S} (O : CudaObs S)
    {L : S.Launch} (hL : L ∈ Sp.admits) {X : S.Exec L} (hX : X ∈ Sem.execs L)
    (h : X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) {a : S.Agent}
    (ha : LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a)
    (hn : ¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) (_h3 : (3 : ℕ) = 3) :
    Hangs Sem Sp (cudaStated O) ∧ ¬ (launchOrder O).Fair X :=
  launchOrder_separates O hL hX h ha hn

-- Before its certificate: no theorem states its closure.
/-- info: false -/
#guard_msgs in
#eval show Lean.Meta.MetaM Bool from premisesCertified ``lo_sep_three

/-- The premise `(3 : ℕ) = 3`, as an irreducible definition. -/
@[irreducible] def ThreeEq : Prop := (3 : ℕ) = 3

open GPUCore.Tests.ProgressModels in
/-- **The premises of `lo_sep_three` hold together**, the last stated as the irreducible `ThreeEq`
below the existential's head (one example), at the witnesses of `lo_sep_true_premises`. -/
theorem lo_sep_three_premises :
    ∃ (S : ExecSpace.{0}) (Sem : Semantics S) (Sp : Spec S) (O : CudaObs S) (L : S.Launch)
      (X : S.Exec L) (a : S.Agent), L ∈ Sp.admits ∧ X ∈ Sem.execs L ∧
      (X.Maximal ∧ (cudaStated O).Fair X ∧ ¬ S.complete X ∧ ¬ S.killed X) ∧
      LaunchOrderGuaranteed O L {b | S.started X b} {b | ¬ S.done X b} a ∧
      (¬ S.infinite X a ∧ ¬ S.done X a ∧ ¬ S.blocked X a) ∧ ThreeEq := by
  unfold ThreeEq
  exact ⟨toy, GPUCore.Tests.ProgressModels.toySem, GPUCore.Tests.ProgressModels.toySpec .stream0,
    toyObs, Prog.stream0, Run.s0Hang, 0, rfl, show (Run.row .s0Hang).prog = .stream0 from rfl,
    by toy_decide, by toy_decide, by decide, rfl⟩

-- After it: certified, though `ThreeEq` and `(3 : ℕ) = 3` are not equal at the default
-- transparency, only at `.all`.
/-- info: (true, false, true) -/
#guard_msgs in
#eval show Lean.Meta.MetaM (Bool × Bool × Bool) from do
  let three := Lean.mkApp3 (.const ``Eq [1]) (.const ``Nat []) (Lean.mkNatLit 3) (Lean.mkNatLit 3)
  return (← premisesCertified ``lo_sep_three, ← Lean.Meta.isDefEq (Lean.mkConst ``ThreeEq) three,
    ← Lean.Meta.withTransparency .all (Lean.Meta.isDefEq (Lean.mkConst ``ThreeEq) three))

end GPUCore.Tests.Lint
