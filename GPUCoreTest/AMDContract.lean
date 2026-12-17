module

public import GPUCore.AMDContract
public import GPUCoreTest.SCContract
public import GPUCoreTest.Staged

/-!
# The HSA/AMDGPU memory model as a contract

Tests of GPUCore/AMDContract.lean:

* One law-parametric theorem at three contracts (contracts: 3 instances): `D1Laws.ordAcyclic`, an
  acyclic order on every raw-consistent execution of every contract with D1's laws, at `PTX95`
  and `SC` (GPUCoreTest/SCContract.lean's `ptx95_ordAcyclic` and `sc_ordAcyclic`) and at `AMD`
  (`amd_ordAcyclic`, the instance at `∅` of `amd_d1_ordAcyclic`, which takes D1's laws at every
  set of endpoint rules), with D1's laws of `AMD` proved (`AMD.d1Laws`), not assumed.
* Not vacuously: `AMD` admits the candidate `twoW` of GPUCoreTest/SCContract.lean (two one-byte
  writes to two bytes with empty relations; `twoW_amd`), and `amd_ordAcyclic` and `sc_ordAcyclic`
  apply to it at the program whose one candidate it is (`twoWProg_ordAcyclic`, and through
  `Set.univ` the `example` after it).
* `AMD` is not `SC`, as models: relaxed store buffering (`sbR`, HSA §3.13.3.1's Dekker example,
  whose outcome `s1 = s2 = 0` HSA calls valid) is admitted by `AMD` and not SC-consistent
  (`sbR_amd_not_sc`). As predicates only: `twoWco`, `twoW` with each write before the other in
  coherence, is admitted by `AMD` and not SC-consistent (`twoWco_amd_not_sc`), a coherence cycle
  between disjoint bytes that no vendor text speaks of.
* Coherence an order per byte and the litmus shapes, each against `OldClauses` (the five clauses
  of `AMD` before `HsaCoOrder`, `HsaCoLoc` and `HsaSingleCopy`, frozen at 0d1ae7b8; the same five
  over the live predicates with those three give `AMD`'s clauses for every candidate,
  `amd_of_old`) and `AMD`: coherence
  both ways between two relaxed stores of one byte (`coBoth`), CoRR (`corr`), a torn four-byte
  atomic load (`torn`) and CoRW (`corw`) are admitted by `OldClauses` and refused by `AMD`
  (`coBoth_old`, `coBoth_not_amd`, ...); CoWR and CoWW are refused (`cowr_not_amd`, `coww_not_amd`);
  relaxed message passing (`mpR_amd`) and relaxed store buffering (`sbR_amd`) are admitted.
* The per-byte order of program order, reads-from, coherence and from-reads (`Cand.HsaLocStepPo`):
  its steps are one step of SC order (`Cand.HsaLocStepPo.scStep` at `corr` and `corrX`,
  `corr_locStepPo_scStep`, `corrX_locStepPo_scStep`) and steps of `Cand.HsaLocStep`
  (`corr_locStepPo_locStep`, `corrX_locStepPo_locStep`); it has no cycle by disjoint bytes
  (`coLocPo_of_disjoint` at `twoW` and `twoWco`) or a rank (`coLocPo_of_rank` at `mpR` and `sbR`).
* Happens-before in the order of each byte (`Cand.HsaLocStep`): CoRR (`corrX`), CoRW (`corwX`),
  CoWR (`cowrX`) and CoWW (`cowwX`) across threads, through a release/acquire flag, are refused
  (`corrX_not_amd`, `corwX_not_amd`, `cowrX_not_amd`, `cowwX_not_amd`), and message passing through
  a flag that reads the new value is admitted (`mpF_amd`, `corrXok_amd`); `Cand.HsaLocStep.scOrd`
  at a reads-from step of `corr` and a happens-before step of `corrX` (`corr_locStep_scOrd`,
  `corrX_locStep_scOrd`).
* 0d1ae7b8's per-byte clause and clauses, over program order (`Cand.HsaCoLocPo`,
  `Cand.AMDConsistentPo`): `amd_of_old_po` is 0d1ae7b8's `amd_of_old` over them (the live
  `amd_of_old` has its text, over the live clauses), at `corrX` and `mpR` (`corrX_amdPo`,
  `mpR_amdPo`). The live clauses imply them: `Cand.HsaCoLoc.coLocPo` at `corrXok` and `mpF`
  (`corrXok_coLocPo`, `mpF_coLocPo`) and `Cand.AMDConsistent.amdConsistentPo` at `corrXok` and
  `twoW` (`corrXok_amdPo`, `twoW_amdPo`). Not conversely: `corrX` meets them (`corrX_coLocPo`,
  `corrX_amdPo`) and not the live ones (`corrX_not_coLoc`, `corrX_not_amd`), so neither implication
  reverses for every candidate (`coLocPo_not_coLoc`, `amdPo_not_amd`).
* Happens-before at work: message passing (`mp`) with an agent-scope release and acquire
  synchronizes (`mp_gpu_sso`) and its stale read is forbidden (`mp_gpu_not_amd`); at work-group
  scope with the reader in another CTA, nothing synchronizes (`mp_cta_no_sso`); cluster scope,
  read as agent scope on the targets without workgroup cluster launch mode that `AMD` describes, is
  GPUCoreTest/AMDFrozen.lean's `mpCl_sso`.
* Races: two unordered weak stores of one byte, with no load, are a race of `AMD`
  (`twoS_race_noLoad`), which HSA §3.12.4 does not count; and a store and a load of disjoint bytes
  (`karg`, which is how the model sees an update of one kernel argument before the dispatch completes
  and a load of another, a load HSA §3.3.3.1 makes undefined) are admitted with no race of `AMD`
  and no unaligned atomic access, so `AMD` applies at every launch of `prog karg` (`karg_amd`,
  `karg_no_race`, `karg_applies`). So HSA-3.12.4-RACE and HSA-3.12.5-UB are readings, with no
  direction against HSA (`unal` is a third shape).
* Where `AMD` applies (`AMDWellDefined`, HSA-3.12.5-UB): at no launch of `prog twoS`, whose one
  candidate is admitted and races (`twoS_not_applies`), so `True.intro` no longer discharges the
  applicability premise (`applies_not_trivial`); at every launch of `twoWProg` and of
  `prog corrXok` and of `prog mpF` (`twoWProg_applies`, `corrXok_applies`, `mpF_applies`), where
  neither the raw model nor hardware admission has a race (`twoWProg_no_race`, `corrXok_no_race`);
  and, vacuously, at every launch of `prog corrX`, whose one candidate `AMD` refuses
  (`corrX_applies_vacuous`): `Applies` is about the candidates the program supplies. The
  footprints of `AMD.applies_iff` and `AMD.not_race_of_applies` list HSA-3.12.5-UB,
  HSA-3.12.4-RACE and HSA-3.3.2-ALIGN (`#footprint`).
* An unaligned atomic load (`unal`, four bytes at the address 1): admitted by `AMD`'s clauses
  (`unal_amd`), with no race of `AMD` (`unal_no_race`), and an unaligned atomic access
  (`unal_unaligned`), so `AMD` applies at no launch of `prog unal` (`unal_not_applies`,
  HSA-3.3.2-ALIGN).
* The same load depending on itself (`unalDep`): admitted (`unalDep_amd`), its event waits for
  itself and is not reached (`unalDep_not_reached`), so it is strong and misaligned
  (`unalDep_misaligned`) and no unaligned atomic access of the model (`unalDep_not_unaligned`), and
  `AMD` applies at every launch of `prog unalDep` (`unalDep_applies`): HSA-3.3.2-ALIGN's direction
  is stated on the candidates whose events are all reached (`Cand.AllReached`), which `unalDep` is
  not (`unalDep_not_allReached`). On `unal` and `twoS`, whose events are all reached
  (`unal_allReached`, `twoS_allReached`), an unaligned atomic access is a strong misaligned access
  (`Cand.HsaUnaligned.iff_of_allReached`; `unal_unaligned_iff`, `twoS_unaligned_iff`).
* One store and no load (`loneStore`, which is how the model sees an access of an address another
  agent owns, which HSA §3.3.5 makes an undefined program): admitted (`loneStore_amd`), and `AMD`
  applies at every launch of `prog loneStore` (`loneStore_applies`): §3.3.5 is an omission from
  program definedness (HSA-3.12.5-UB), with no load.
* e656e2c3's clauses, frozen (`FrozenClauses`, e656e2c3's `Cand.AMDConsistent` stated with frozen
  copies of its predicates: `oldSSO`, `oldHB`, `oldHbCo`, ...; implied by `OldClauses`,
  `frozen_of_old`): message passing across two clusters (`mcl`) is admitted by `FrozenClauses`
  (`mcl_old`) and refused by `AMD` (`mcl_not_amd`); `AMD`'s clauses do not follow from
  `FrozenClauses` and the three added clauses (`amd_of_frozen_false`, at `mclw`, whose coherence
  edge joins writes of disjoint bytes: a counterexample about the predicates), and do for a
  candidate with no synchronization (`amd_of_old_noSSO`).
* 0d1ae7b8's and 7ad91cf3's `hb_po` and 7ad91cf3's `hb_old`, at their statements over the frozen
  `Cand.HsaHBPo` (`hbPo_po`, `hbPo_old`); the live `hb_po` and `hb_old` are their corollaries
  without a barrier synchronization (`Cand.HsaHB.hbPo`).
* In GPUCoreTest/AMDFrozen.lean, in this namespace: 7ad91cf3's `amd_of_old_noSSO` over frozen
  copies of its definitions, the candidates `wfa` (a barrier wait before its arrive, which meets
  both the frozen and the live clauses) and `dl` (a barrier deadlock, which meets the frozen
  clauses and not the live acyclicity), cluster scope (`mpCl_sso`) and rule R7 at `AMD`
  (`r7_amd_u_sub`, `r7_amd_u_applies`).
* SC order contains happens-before: `Cand.HsaStep.scOrd` at a step of program order of `seq3` and
  at the synchronization `mp_gpu_sso` (`seq3_step_scOrd`, `mp_step_scOrd`), `Cand.HsaHB.scOrd` at
  the same two (`seq3_hb_scOrd`, `mp_hb_scOrd`), and `Cand.SCConsistent.amdConsistent` at `twoW`
  (an `example`: `twoW_amd_of_sc` restates `twoW_amd`'s proposition and is proved by it) and at
  `seq3` (`seq3_amd`).
* A certificate-interface test on one trace: the law-parametric staged theorem `StagedCert.ord` at
  `AMD` on `seq3` (`genStaged_ord_seq3_amd`), beside its `PTX95` instance `genStaged_ord_seq3` of
  GPUCoreTest/Staged.lean: the same certificate `genStaged` and pair, with `AMD`'s laws
  (`AMD.d1Laws`), step meaning (`AMD.hbMeaning`, every step read as happens-before) and the
  program-order edge supplied explicitly. It is not a portability result: that needs a theorem
  derived from `AMD`'s laws for a family of programs.
* The shared meaning of `noReadStale` (`StaleSound`, a read ordered after a write by the contract's
  order does not read from before it in coherence), with the instances `amd_staleSound` and
  `ptx95_staleSound`, and a law-parametric theorem from it: for every contract over `ptxSpace` with
  D1's laws and `StaleSound` and every certificate with one-step witnesses whose check passes, the
  second event of each pair does not read from before the first (`staged_noReadStale`), at `AMD` on
  `seq3`, `fresh` and `mpF` (`seq3_noReadStale_amd`, `fresh_noReadStale_amd`, `mpF_noReadStale_amd`;
  `mpF`'s happens-before from program order and synchronization, `mpF_hb03`) and at `PTX95` on
  `seq3` and `fresh` under every option `o` (`seq3_staged_ptx95`, `fresh_staged_ptx95`: D1's laws,
  consistency, the check through `PTX95.stepMeaning … o` and the conclusion; the check at a second
  option is the `example` after them). `seq3_noReadStale_ptx95` and `fresh_noReadStale_ptx95` are
  their conclusions at `PTXOptions.bot .generic .rfFr`, whose statements are those of the `AMD`
  theorems: the conclusion mentions no option, so they bind none. At `AMD` the one-step
  condition is dropped (`amd_staged_noReadStale`, its order being transitive), at `fresh` (the
  `example` after `fresh_noReadStale_amd'`) and at `mpF` with the three-step witness `mp3Staged`,
  which is not one step (`mp3Staged_not_direct`; the check is GPUCoreTest/Portability.lean's
  `mpF_mp3Staged_check_amd`, with the route as the `example` after it). `fresh_noReadStale_amd'`
  and `mpF_noReadStale_amd3` restate the propositions of `fresh_noReadStale_amd` and
  `mpF_noReadStale_amd` and are proved by them. At `PTX95` it is
  kept: causality order is not transitive, at `seq3` (`seq3_cause_not_trans`,
  `seq3_rcause_not_trans`, GPUCoreTest/Portability.lean), so it cannot be dropped by
  transitivity; `seq3`'s events are writes, so this does not show that a no-stale theorem for a
  write and a read of one byte needs it.
* Message passing with `n` producer bytes for every `n` (`mpNs`, `mpN_noReadStale_amd`, and the
  family `mpNf` with free payload sources, `mpNf_noReadStale_amd`) is in
  GPUCoreTest/Portability.lean, in this namespace.
* The helpers `noHB` (no happens-before without program order and reads-from), `old_of_live`,
  `amd_of_old`, `amd_of_old_po`, `corrX_hb`, `karg_disjoint`, `old_of_noHB`, `hbPo_old`, `hb_old`,
  `old_hbPo`, `old_hb`, `frozen_of_old`, `amd_of_old_noSSO`, `amd_of_noHB`, `coOrder_of_disjoint`,
  `coLoc_of_disjoint`, `coLocPo_of_disjoint`, `coLoc_of_rank`, `coLocPo_of_rank`,
  `singleCopy_of_size_one`, `hbPo_po`, `oldHB_po`, `hb_sub`, `rb_addr`, `noRace_of_sys` and
  `aligned_of_size_one`.
-/

@[expose] public section

namespace GPUCore.Tests.AMDContract

open PTX GPUCore.Tests.SCContract GPUCore.Tests.PTX95 GPUCore.Tests.Staged

/-- **`D1Laws.ordAcyclic` at `AMD` through every set of endpoint rules `E`**, for every program,
observations and raw-consistent execution: D1's laws at `E` (`AMD.d1Laws E`) and, from them by
`D1Laws.ordAcyclic`, the acyclicity of the contract's order. `amd_ordAcyclic` is its second part
at `∅`, the `example` after `twoWProg_ordAcyclic` its instance at `Set.univ`. -/
theorem amd_d1_ordAcyclic {P : Prog} {O : SpaceObs P} (E : Set PTXVocab.EndpointRule)
    {L : (ptxSpace P O).Launch} (X : (ptxSpace P O).Exec L) (hX : (AMD P O).Consistent X) :
    D1Laws (AMD P O) E ∧ (AMD P O).OrdAcyclic X :=
  have h := AMD.d1Laws (P := P) (O := O) E
  ⟨h, D1Laws.ordAcyclic (h := h) X hX⟩

/-- **`D1Laws.ordAcyclic` at `AMD`**, for every program, observations and raw-consistent
execution: `amd_d1_ordAcyclic` at the empty set of endpoint rules (`OrdAcyclic` mentions none). -/
@[stratum U]
theorem amd_ordAcyclic {P : Prog} {O : SpaceObs P}
    {L : (ptxSpace P O).Launch} (X : (ptxSpace P O).Exec L) (hX : (AMD P O).Consistent X) :
    (AMD P O).OrdAcyclic X :=
  (amd_d1_ordAcyclic ∅ X hX).2

/-- **No happens-before** in a candidate with no program order and no reads-from: a step of
happens-before is program order, a scoped synchronization, which reads from a write, or a
synchronization through a barrier, which starts with program order. -/
theorem noHB {X : Cand} (hpo : ∀ a b, ¬ X.po a b) (hrf : ∀ w r ℓ, ¬ X.rf w r ℓ) :
    ∀ a b, ¬ X.HsaHB a b := by
  have hs : ∀ a b, ¬ X.HsaStep a b := by
    rintro a b (h | ⟨-, -, -, -, -, -, -, -, ℓ, h | ⟨w, -, h⟩⟩ | ⟨-, -, -, -, -, A, W, h, -⟩)
    · exact hpo a b h
    · exact hrf a b ℓ h
    · exact hrf w b ℓ h
    · exact hpo a A h
  intro a b h
  cases h with
  | single h => exact hs _ _ h
  | tail _ h => exact hs _ _ h

/-- The five clauses of `AMD` before `Cand.HsaCoOrder`, `Cand.HsaCoLoc` and `Cand.HsaSingleCopy`
were added to `Cand.AMDConsistent`, frozen at 0d1ae7b8: that revision's text is `def OldClauses (X :
Cand) : Prop := X.WellFormed ∧ X.CoTotal ∧ X.HsaHbCo ∧ X.HsaHbAcyclic ∧ X.HsaLoadValue`, here with
0d1ae7b8's clauses over its happens-before (`Cand.HsaHbCoPo`, `Cand.HsaHbAcyclicPo`,
`Cand.HsaLoadValuePo`, over `Cand.HsaHBPo`: program order or `Cand.HsaSSO`). It never follows a
change of the live clauses; the live five imply it (`old_of_live`), and not conversely (`dl`). -/
def OldClauses (X : Cand) : Prop :=
  X.WellFormed ∧ X.CoTotal ∧ X.HsaHbCoPo ∧ X.HsaHbAcyclicPo ∧ X.HsaLoadValuePo

/-- **The five live clauses imply the five old ones**, for every candidate: 0d1ae7b8's
happens-before lies in the live one (`Cand.HsaHBPo.hb`). -/
theorem old_of_live {X : Cand}
    (h : X.WellFormed ∧ X.CoTotal ∧ X.HsaHbCo ∧ X.HsaHbAcyclic ∧ X.HsaLoadValue) : OldClauses X :=
  ⟨h.1, h.2.1, fun w w' hc hb => h.2.2.1 w w' hc hb.hb, fun a hb => h.2.2.2.1 a hb.hb,
    fun r w ℓ hb => h.2.2.2.2.1 r w ℓ hb.hb, fun w r ℓ hb => h.2.2.2.2.2 w r ℓ hb.hb⟩

/-- **`AMD`'s clauses from the five live ones before the three new ones and the three new ones**,
for every candidate. This is the live statement: its premise, the five clauses over the live
happens-before, is the proposition `OldClauses X` stated at 25343afa, written out since
`OldClauses` is frozen at 0d1ae7b8; at 0d1ae7b8 and 7ad91cf3 this text, with `OldClauses X`,
stated 0d1ae7b8's proposition, which is `amd_of_old_po`. Erratum: release R70's record of this name
called it 0d1ae7b8's exact statement; it is not. -/
theorem amd_of_old {X : Cand}
    (h : X.WellFormed ∧ X.CoTotal ∧ X.HsaHbCo ∧ X.HsaHbAcyclic ∧ X.HsaLoadValue)
    (hord : X.HsaCoOrder) (hloc : X.HsaCoLoc) (hsca : X.HsaSingleCopy) : X.AMDConsistent :=
  ⟨h.1, h.2.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2, hord, hloc, hsca⟩

/-- **0d1ae7b8's clauses of `AMD` from the five old ones and the three new ones**, for every
candidate: 0d1ae7b8's `amd_of_old`, over that revision's frozen clauses (`OldClauses`,
`Cand.HsaCoLocPo`, `Cand.AMDConsistentPo`), in its hypothesis and its conclusion. -/
theorem amd_of_old_po {X : Cand} (h : OldClauses X) (hord : X.HsaCoOrder) (hloc : X.HsaCoLocPo)
    (hsca : X.HsaSingleCopy) : X.AMDConsistentPo :=
  ⟨h.1, h.2.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2, hord, hloc, hsca⟩

/-- **A well-formed candidate with coherence total on overlapping writes, no program order and no
reads-from meets the five live clauses before the three new ones** (so the five old ones,
`old_of_live`): it has no happens-before (`noHB`). -/
theorem old_of_noHB {X : Cand} (hwf : X.WellFormed) (hco : X.CoTotal)
    (hpo : ∀ a b, ¬ X.po a b) (hrf : ∀ w r ℓ, ¬ X.rf w r ℓ) :
    X.WellFormed ∧ X.CoTotal ∧ X.HsaHbCo ∧ X.HsaHbAcyclic ∧ X.HsaLoadValue :=
  have h := noHB hpo hrf
  ⟨hwf, hco, fun w w' _ hb => h w' w hb, fun a hb => h a a hb,
    fun r w _ hb => absurd hb (h r w), fun w r _ hb => absurd hb (h w r)⟩

/-- e656e2c3's `Cand.HsaInclusive` (GPUCore/AMDContract.lean:168), copied: `def HsaInclusive (a b :
X.E) : Prop := (X.lab a).Includes (X.lab b) ∧ (X.lab b).Includes (X.lab a)`, mutual
`Label.Includes` with `.cluster` read as cluster scope (no `Label.hsaNorm`). -/
def oldInclusive (X : Cand) (a b : X.E) : Prop :=
  (X.lab a).Includes (X.lab b) ∧ (X.lab b).Includes (X.lab a)

/-- e656e2c3's `Cand.HsaSSO` (GPUCore/AMDContract.lean:175), copied with `oldInclusive`: `a` is an
atomic release write, `b` an atomic acquire read of the same bytes, with inclusive scopes, and `b`
reads some byte from `a` or from a write after `a` in coherence. -/
def oldSSO (X : Cand) (a b : X.E) : Prop :=
  (X.lab a).IsWrite ∧ (X.lab a).Strong ∧ (X.lab a).Releasing ∧
  (X.lab b).IsRead ∧ (X.lab b).Strong ∧ (X.lab b).Acquiring ∧
  (X.lab a).SameBytes (X.lab b) ∧ oldInclusive X a b ∧
  ∃ ℓ, X.rf a b ℓ ∨ ∃ w, X.co a w ∧ X.rf w b ℓ

/-- e656e2c3's `Cand.HsaStep` (GPUCore/AMDContract.lean:182), copied: `def HsaStep (a b : X.E) :
Prop := X.po a b ∨ X.HsaSSO a b`, with `oldSSO`. -/
def oldStep (X : Cand) (a b : X.E) : Prop := X.po a b ∨ oldSSO X a b

/-- e656e2c3's `Cand.HsaHB` (GPUCore/AMDContract.lean:187), copied: `def HsaHB (a b : X.E) : Prop :=
Relation.TransGen X.HsaStep a b`, with `oldStep`. -/
def oldHB (X : Cand) (a b : X.E) : Prop := Relation.TransGen (oldStep X) a b

/-- e656e2c3's `Cand.HsaHbAcyclic` (GPUCore/AMDContract.lean:191), copied: `def HsaHbAcyclic :
Prop := ∀ a, ¬ X.HsaHB a a`, with `oldHB`. -/
def oldHbAcyclic (X : Cand) : Prop := ∀ a, ¬ oldHB X a a

/-- e656e2c3's `Cand.HsaHbCo` (GPUCore/AMDContract.lean:196), copied: `def HsaHbCo : Prop := ∀ w
w', X.co w w' → ¬ X.HsaHB w' w`, with `oldHB`. -/
def oldHbCo (X : Cand) : Prop := ∀ w w', X.co w w' → ¬ oldHB X w' w

/-- e656e2c3's `Cand.HsaLoadValue` (GPUCore/AMDContract.lean:202), copied with `oldHB`: a read
does not read a byte from a write after it in happens-before, nor a byte of a write before it in
happens-before from before that write in coherence. -/
def oldLoadValue (X : Cand) : Prop :=
  (∀ r w ℓ, oldHB X r w → ¬ X.rf w r ℓ) ∧ (∀ w r ℓ, oldHB X w r → ¬ X.ReadsBefore r w ℓ)

/-- e656e2c3's `Cand.AMDConsistent` (GPUCore/AMDContract.lean:216), the five clauses of `AMD`
before `Cand.HsaCoOrder`, `Cand.HsaCoLoc` and `Cand.HsaSingleCopy` were added, copied with the
frozen predicates above: well formed, `CoTotal`, `oldHbCo`, `oldHbAcyclic` and `oldLoadValue`.
`OldClauses`, the same five clauses over 0d1ae7b8's predicates, implies it (`frozen_of_old`). -/
def FrozenClauses (X : Cand) : Prop :=
  X.WellFormed ∧ X.CoTotal ∧ oldHbCo X ∧ oldHbAcyclic X ∧ oldLoadValue X

/-- **Without synchronization, 0d1ae7b8's happens-before is e656e2c3's**, for every candidate with
no scoped synchronization: a step of `Cand.HsaHBPo` is then program order, a step of `oldHB`. This
is 7ad91cf3's `hb_old`, over the frozen `Cand.HsaHBPo` (7ad91cf3's `Cand.HsaHB`). -/
theorem hbPo_old {X : Cand} (hsso : ∀ a b, ¬ X.HsaSSO a b) {a b : X.E} (h : X.HsaHBPo a b) :
    oldHB X a b := by
  induction h with
  | single h => exact .single (Or.inl (h.resolve_right (hsso _ _)))
  | tail _ h ih => exact .tail ih (Or.inl (h.resolve_right (hsso _ _)))

/-- **Without synchronization, happens-before is e656e2c3's**, for every candidate with neither a
scoped synchronization nor one through a barrier: it is 0d1ae7b8's (`Cand.HsaHB.hbPo`), which is
e656e2c3's (`hbPo_old`). -/
theorem hb_old {X : Cand} (hsso : ∀ a b, ¬ X.HsaSSO a b) (hbar : ∀ a b, ¬ X.HsaBarSync a b)
    {a b : X.E} (h : X.HsaHB a b) : oldHB X a b :=
  hbPo_old hsso (h.hbPo hbar)

/-- **e656e2c3's inclusion implies the live one**, for every candidate: `Label.hsaNorm` keeps every
scope but `.cluster`, which it reads as agent scope, and the same cluster is on the same GPU. -/
theorem hsaInclusive_of_old {X : Cand} {a b : X.E} (h : oldInclusive X a b) :
    X.HsaInclusive a b := by
  have k : ∀ l l' : Label, l.Includes l' → l.hsaNorm.Includes l'.hsaNorm := by
    intro l l' h
    cases hs : l.scope <;>
      simp_all [Label.Includes, Label.hsaNorm, Label.SameCta, Label.SameCluster]
  exact ⟨k _ _ h.1, k _ _ h.2⟩

/-- **e656e2c3's happens-before lies in 0d1ae7b8's**, for every candidate: its synchronization
(`oldSSO`) is a synchronization of `Cand.HsaSSO` (`hsaInclusive_of_old`). -/
theorem old_hbPo {X : Cand} {a b : X.E} (h : oldHB X a b) : X.HsaHBPo a b := by
  refine Relation.TransGen.mono (fun a b h => ?_) a b h
  rcases h with h | ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9⟩
  · exact Or.inl h
  · exact Or.inr ⟨h1, h2, h3, h4, h5, h6, h7, hsaInclusive_of_old h8, h9⟩

/-- **e656e2c3's happens-before lies in the live one**, for every candidate: it lies in 0d1ae7b8's
(`old_hbPo`), which lies in the live one (`Cand.HsaHBPo.hb`). -/
theorem old_hb {X : Cand} {a b : X.E} (h : oldHB X a b) : X.HsaHB a b := (old_hbPo h).hb

/-- **The five old clauses imply e656e2c3's five**, for every candidate: e656e2c3's
happens-before lies in 0d1ae7b8's (`old_hbPo`), and each of the five forbids edges of
happens-before. The converse fails: `mcl` meets e656e2c3's (`mcl_old`) and its stale read breaks
the live `Cand.HsaLoadValue` (`mcl_not_amd`). -/
theorem frozen_of_old {X : Cand} (h : OldClauses X) : FrozenClauses X :=
  ⟨h.1, h.2.1, fun w w' hc hb => h.2.2.1 w w' hc (old_hbPo hb),
    fun a hb => h.2.2.2.1 a (old_hbPo hb), fun r w ℓ hb => h.2.2.2.2.1 r w ℓ (old_hbPo hb),
    fun w r ℓ hb => h.2.2.2.2.2 w r ℓ (old_hbPo hb)⟩

/-- **`AMD`'s clauses from e656e2c3's five and the three new ones, for a candidate with no
synchronization** (`Cand.HsaSSO`, `Cand.HsaBarSync`): its happens-before is e656e2c3's (`hb_old`),
which e656e2c3's clauses (`FrozenClauses`) constrain. -/
theorem amd_of_old_noSSO {X : Cand} (h : FrozenClauses X) (hsso : ∀ a b, ¬ X.HsaSSO a b)
    (hbar : ∀ a b, ¬ X.HsaBarSync a b) (hord : X.HsaCoOrder) (hloc : X.HsaCoLoc)
    (hsca : X.HsaSingleCopy) : X.AMDConsistent :=
  ⟨h.1, h.2.1, fun w w' hc hb => h.2.2.1 w w' hc (hb_old hsso hbar hb),
    fun a hb => h.2.2.2.1 a (hb_old hsso hbar hb),
    ⟨fun r w ℓ hb => h.2.2.2.2.1 r w ℓ (hb_old hsso hbar hb),
      fun w r ℓ hb => h.2.2.2.2.2 w r ℓ (hb_old hsso hbar hb)⟩, hord, hloc, hsca⟩

/-- **A well-formed candidate with coherence total on overlapping writes and an order on the writes
of each byte (`Cand.HsaCoOrder`), whose bytes' orders have no cycle (`Cand.HsaCoLoc`), with no
program order and no reads-from, is admitted by `AMD`'s clauses**: it meets the five old clauses
(`old_of_noHB`, no happens-before), and single-copy atomicity asks nothing without reads-from
(`amd_of_old`). -/
theorem amd_of_noHB {X : Cand} (hwf : X.WellFormed) (hco : X.CoTotal) (hord : X.HsaCoOrder)
    (hloc : X.HsaCoLoc) (hpo : ∀ a b, ¬ X.po a b) (hrf : ∀ w r ℓ, ¬ X.rf w r ℓ) :
    X.AMDConsistent :=
  amd_of_old (old_of_noHB hwf hco hpo hrf) hord hloc
    fun _ _ _ _ _ _ _ _ ⟨ℓ, h⟩ => absurd h (hrf _ _ ℓ)

/-- **Coherence is an order on the writes of each byte when no two events share a byte** and
coherence is irreflexive: three events of one byte are one event. -/
theorem coOrder_of_disjoint {X : Cand}
    (hd : ∀ a b ℓ, (X.lab a).Byte ℓ → (X.lab b).Byte ℓ → a = b) (hco : ∀ a, ¬ X.co a a) :
    X.HsaCoOrder :=
  ⟨fun _ w _ => hco w, fun ℓ a b _ ha hb _ hab _ => by
    obtain rfl := hd a b ℓ ha hb
    exact absurd hab (hco a)⟩

/-- **The order of each byte has no cycle when no two events share a byte** and happens-before,
reads-from and coherence are irreflexive: a step of the order of a byte joins two events of that
byte, so an event to itself, and none does. -/
theorem coLoc_of_disjoint {X : Cand}
    (hd : ∀ a b ℓ, (X.lab a).Byte ℓ → (X.lab b).Byte ℓ → a = b) (hhb : ∀ a, ¬ X.HsaHB a a)
    (hrf : ∀ a ℓ, ¬ X.rf a a ℓ) (hco : ∀ a, ¬ X.co a a) : X.HsaCoLoc := by
  have hs : ∀ ℓ a b, ¬ X.HsaLocStep ℓ a b := by
    rintro ℓ a b ⟨ha, hb, h⟩
    obtain rfl := hd a b ℓ ha hb
    rcases h with h | h | h | ⟨h, -⟩
    · exact hhb a h
    · exact hrf a ℓ h
    · exact hco a h
    · exact h rfl
  intro ℓ a h
  cases h with
  | single h => exact hs _ _ _ h
  | tail _ h => exact hs _ _ _ h

/-- **The per-byte order of program order, reads-from, coherence and from-reads has no cycle when
no two events share a byte** and program order, reads-from and coherence are irreflexive, for
every candidate: a step of `Cand.HsaLocStepPo` joins two events of one byte, so an event to itself,
and none does. This is 0d1ae7b8's `coLoc_of_disjoint`, whose `HsaCoLoc` was this statement's
conclusion over the relation that `Cand.HsaLocStepPo` keeps. -/
theorem coLocPo_of_disjoint {X : Cand}
    (hd : ∀ a b ℓ, (X.lab a).Byte ℓ → (X.lab b).Byte ℓ → a = b) (hpo : ∀ a, ¬ X.po a a)
    (hrf : ∀ a ℓ, ¬ X.rf a a ℓ) (hco : ∀ a, ¬ X.co a a) :
    ∀ ℓ a, ¬ Relation.TransGen (X.HsaLocStepPo ℓ) a a := by
  have hs : ∀ ℓ a b, ¬ X.HsaLocStepPo ℓ a b := by
    rintro ℓ a b ⟨ha, hb, h⟩
    obtain rfl := hd a b ℓ ha hb
    rcases h with h | h | h | ⟨h, -⟩
    · exact hpo a h
    · exact hrf a ℓ h
    · exact hco a h
    · exact h rfl
  intro ℓ a h
  cases h with
  | single h => exact hs _ _ _ h
  | tail _ h => exact hs _ _ _ h

/-- No two events of `twoW` (so of `twoWco`, with the same labels) share a byte. -/
theorem twoW_disjoint : ∀ a b : twoW.E, ∀ ℓ, (twoW.lab a).Byte ℓ → (twoW.lab b).Byte ℓ → a = b :=
  fun _ _ ℓ ha hb => twoW_overlap ⟨ℓ, ha, hb⟩

/-- **`twoW` is admitted by `AMD`'s clauses**: it is well formed, its writes do not overlap, and it
has no program order, reads-from or coherence. `twoW_amd_of_sc` restates it as a one-line
corollary. -/
theorem twoW_amd : twoW.AMDConsistent :=
  amd_of_noHB twoW_sc.1 twoW_sc.2.1 (coOrder_of_disjoint twoW_disjoint fun _ h => h)
    (coLoc_of_disjoint twoW_disjoint (fun a => noHB (fun _ _ h => h) (fun _ _ _ h => h) a a)
      (fun _ _ h => h) fun _ h => h)
    (fun _ _ h => h) (fun _ _ _ h => h)

/-- **`twoWco` is admitted by `AMD`'s clauses**: it is well formed (`twoWco_wf`), its writes do not
overlap, so coherence between them, both ways, relates no two writes of one byte, and it has no
program order or reads-from. -/
theorem twoWco_amd : twoWco.AMDConsistent :=
  amd_of_noHB twoWco_wf (fun _ _ e _ _ ho => absurd (twoW_overlap ho) e)
    (coOrder_of_disjoint twoW_disjoint fun _ h => h rfl)
    (coLoc_of_disjoint twoW_disjoint (fun a => noHB (fun _ _ h => h) (fun _ _ _ h => h) a a)
      (fun _ _ h => h) fun _ h => h rfl)
    (fun _ _ h => h) (fun _ _ _ h => h)

/-- **`twoW`'s per-byte order of program order, reads-from, coherence and from-reads has no
cycle** (`coLocPo_of_disjoint`): its two writes share no byte. -/
theorem twoW_coLocPo : ∀ ℓ a, ¬ Relation.TransGen (twoW.HsaLocStepPo ℓ) a a :=
  coLocPo_of_disjoint twoW_disjoint (fun _ h => h) (fun _ _ h => h) fun _ h => h

/-- **`twoWco`'s per-byte order of program order, reads-from, coherence and from-reads has no
cycle** (`coLocPo_of_disjoint`): its two writes share no byte, and its coherence is irreflexive. -/
theorem twoWco_coLocPo : ∀ ℓ a, ¬ Relation.TransGen (twoWco.HsaLocStepPo ℓ) a a :=
  coLocPo_of_disjoint twoW_disjoint (fun _ h => h) (fun _ _ h => h) fun _ h => h rfl

/-- **`AMD` and `SC` differ as Lean predicates on a well-formed candidate**: `twoWco`, two one-byte
writes to the disjoint bytes 0 and 1 with each before the other in coherence, is admitted by
`AMD`'s clauses and is not SC-consistent. It separates the predicates, not the models: the cycle
is one of coherence between writes of disjoint bytes, which `AMD` orders per byte and `SC`'s
acyclicity reads across bytes, a behaviour no vendor text speaks of. The separation of the models
is `sbR_amd_not_sc`. -/
theorem twoWco_amd_not_sc : twoWco.AMDConsistent ∧ ¬ twoWco.SCConsistent :=
  ⟨twoWco_amd, twoWco_not_sc⟩

/-- The program whose one candidate at every launch is `twoW`. -/
def twoWProg : Prog := ⟨fun _ X => X = twoW⟩

/-- **`D1Laws.ordAcyclic` at `AMD` and at `SC`, at an execution admitted by both**: `twoW` as the
execution of `twoWProg` at every launch, observations and fence proxy reading. -/
theorem twoWProg_ordAcyclic (L : Launch) (O : SpaceObs twoWProg) (fp : FenceProxy) :
    (AMD twoWProg O).OrdAcyclic (L := L) (⟨twoW, rfl⟩ : twoWProg.Candidate L) ∧
      (SC twoWProg O fp).OrdAcyclic (L := L) (⟨twoW, rfl⟩ : twoWProg.Candidate L) :=
  ⟨amd_ordAcyclic _ twoW_amd, sc_ordAcyclic fp ∅ _ twoW_sc⟩

/-- `twoWProg_ordAcyclic`'s route through a second set of endpoint rules, `Set.univ`:
`amd_d1_ordAcyclic` and `sc_ordAcyclic` there, at `twoW`. -/
example (L : Launch) (O : SpaceObs twoWProg) (fp : FenceProxy) :
    D1Laws (AMD twoWProg O) Set.univ ∧
      (AMD twoWProg O).OrdAcyclic (L := L) (⟨twoW, rfl⟩ : twoWProg.Candidate L) ∧
      (SC twoWProg O fp).OrdAcyclic (L := L) (⟨twoW, rfl⟩ : twoWProg.Candidate L) :=
  have h := amd_d1_ordAcyclic (O := O) Set.univ (L := L) (⟨twoW, rfl⟩ : twoWProg.Candidate L)
    twoW_amd
  ⟨h.1, h.2, sc_ordAcyclic fp Set.univ _ twoW_sc⟩

/-- A one-byte label at `a` of the kind `k` and qualifier `m` at scope `sc`, by the thread `t` of
the CTA `c` (GPU 0, cluster 0). -/
def mlab (k : Kind) (m : Sem) (sc : Scope) (t c a : ℕ) : Label :=
  { kind := k, sem := m, scope := sc, thread := t, cta := c, cluster := 0, gpu := 0,
    proxy := none, addr := a, size := 1, bar := 0, phase := 0, mem := .device }

/-- Message passing at scope `sc`, with the reader in the CTA `c`: the thread 0 of CTA 0 writes the
byte 0 (weak) and then releases the byte 1; the thread 1 of CTA `c` acquires the byte 1, reading
the release, and then reads the byte 0 from the initial value. -/
def mp (sc : Scope) (c : ℕ) : Cand where
  E := Fin 4
  lab i := match i.val with
    | 0 => mlab .write .weak sc 0 0 0
    | 1 => mlab .write .release sc 0 0 1
    | 2 => mlab .read .acquire sc 1 c 1
    | _ => mlab .read .weak sc 1 c 0
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)
  rf w r ℓ := w = 1 ∧ r = 2 ∧ ℓ = 1
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **The release and the acquire of `mp .gpu 1` synchronize** (`Cand.HsaSSO`): an atomic release
write and an atomic acquire read of the same byte, with inclusive scopes (agent scope, one GPU),
the read reading the write. -/
theorem mp_gpu_sso : (mp .gpu 1).HsaSSO (1 : Fin 4) (2 : Fin 4) :=
  ⟨Or.inl rfl, fun h => Sem.noConfusion h, Or.inl rfl, Or.inl rfl, fun h => Sem.noConfusion h,
    Or.inl rfl, ⟨rfl, rfl⟩, ⟨rfl, rfl⟩,
    1, Or.inl ⟨rfl, rfl, rfl⟩⟩

/-- **`AMD` forbids message passing at agent scope**: in `mp .gpu 1`, the first write happens
before the last read (program order, the synchronization `mp_gpu_sso`, program order), which
reads the byte 0 from the initial value, before that write in coherence, against the value of a
load (`Cand.HsaLoadValue`). -/
theorem mp_gpu_not_amd : ¬ (mp .gpu 1).AMDConsistent := by
  intro hX
  have hb : (mp .gpu 1).HsaHB (0 : Fin 4) (3 : Fin 4) :=
    Relation.TransGen.head (Or.inl (Or.inl ⟨rfl, rfl⟩))
      (Relation.TransGen.head (Or.inr (Or.inl mp_gpu_sso))
        (Relation.TransGen.single (Or.inl (Or.inr ⟨rfl, rfl⟩))))
  have hr : (mp .gpu 1).ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
    ⟨Or.inl rfl, ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
      Or.inr ⟨Or.inl rfl, ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
        fun _ h => absurd h.2.1 (by decide)⟩⟩
  exact hX.2.2.2.2.1.2 (0 : Fin 4) (3 : Fin 4) 0 hb hr

/-- **No synchronization across CTAs at work-group scope**: in `mp .cta 1`, whose reader is in
another CTA, the release does not synchronize with the acquire, since their scopes are not
inclusive (R-AMD-CAND; `Label.hsaNorm` keeps `.cta`), and no other pair synchronizes either, as
`Cand.HsaSSO` needs a release write and an acquire read. -/
theorem mp_cta_no_sso : ∀ a b : Fin 4, ¬ (mp .cta 1).HsaSSO a b := by
  rintro a b ⟨hw, -, hrel, hr, -, hacq, -, ⟨hi, -⟩, -⟩
  fin_cases a <;> fin_cases b <;>
    simp_all (config := { decide := true }) [mp, mlab, Label.IsWrite, Label.IsRead,
      Label.Releasing, Label.Acquiring, Label.hsaNorm, Label.Includes, Label.SameCta,
      Label.SameCluster]

/-- **A step of program order of `seq3` is a path of SC order** (`Cand.HsaStep.scOrd`). -/
theorem seq3_step_scOrd :
    Relation.TransGen seq3.toCand.SCStep (0 : Fin 3) (1 : Fin 3) :=
  Cand.HsaStep.scOrd (Or.inl ⟨by decide, rfl⟩)

/-- **The synchronization of `mp .gpu 1` is a path of SC order** (`Cand.HsaStep.scOrd`). -/
theorem mp_step_scOrd :
    Relation.TransGen (mp .gpu 1).SCStep (1 : Fin 4) (2 : Fin 4) :=
  Cand.HsaStep.scOrd (Or.inr (Or.inl mp_gpu_sso))

/-- **Happens-before on `seq3` lies in SC order** (`Cand.HsaHB.scOrd`), at its events 0 and 2. -/
theorem seq3_hb_scOrd :
    Relation.TransGen seq3.toCand.SCStep (0 : Fin 3) (2 : Fin 3) :=
  Cand.HsaHB.scOrd (.tail (.single (b := (1 : Fin 3)) (Or.inl ⟨by decide, rfl⟩))
    (Or.inl ⟨by decide, rfl⟩))

/-- **Happens-before on `mp .gpu 1` lies in SC order** (`Cand.HsaHB.scOrd`), from its first write
to its last read. -/
theorem mp_hb_scOrd :
    Relation.TransGen (mp .gpu 1).SCStep (0 : Fin 4) (3 : Fin 4) :=
  Cand.HsaHB.scOrd (.head (Or.inl (Or.inl ⟨rfl, rfl⟩))
    (.head (Or.inr (Or.inl mp_gpu_sso)) (.single (Or.inl (Or.inr ⟨rfl, rfl⟩)))))

/-- **`twoW` is admitted by `AMD`'s clauses**: it restates the proposition of `twoW_amd`, and its
proof is `twoW_amd` (the check of `AMD`'s clauses, `amd_of_noHB`). The route through SC
consistency (`Cand.SCConsistent.amdConsistent` at `twoW_sc`) is the `example` after it. -/
theorem twoW_amd_of_sc : twoW.AMDConsistent :=
  twoW_amd

/-- `twoW_amd`'s proposition through SC consistency: `Cand.SCConsistent.amdConsistent` at
`twoW_sc`. -/
example : twoW.AMDConsistent :=
  twoW_sc.amdConsistent

/-- **`seq3` is SC-consistent**: its dependencies are empty. -/
theorem seq3_sc : seq3.toCand.SCConsistent :=
  (Interleaving.scConsistent_iff seq3_valid).2 ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩

/-- **`seq3` is admitted by `AMD`'s clauses** (`Cand.SCConsistent.amdConsistent` at `seq3_sc`). -/
theorem seq3_amd : seq3.toCand.AMDConsistent :=
  seq3_sc.amdConsistent

/-- **`StagedCert.ord` on `seq3` at `AMD`, a certificate-interface test on one trace**:
`genStaged`'s check passes on the candidate of `seq3` for the pair of its events 0 and 1 at the
byte 2 (program order, at the generic endpoint rule), so happens-before orders 0 before 1,
transitively, and not 1 before 0; the same certificate and pair as `genStaged_ord_seq3` at
`PTX95`. The step meaning
`AMD.hbMeaning` reads every step as happens-before and the program-order edge is supplied
explicitly, so this tests the certificate interface at `AMD` on one trace; it is not a portability
result, which needs a theorem derived from `AMD`'s laws for a family of programs. -/
theorem genStaged_ord_seq3_amd (L : Launch) :
    Relation.TransGen ((AMD (prog seq3.toCand) (obs _)).ord
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) (2 : ℕ))
        (0 : Fin 3) (1 : Fin 3) ∧
      ¬ Relation.TransGen ((AMD (prog seq3.toCand) (obs _)).ord
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) (2 : ℕ))
        (1 : Fin 3) (0 : Fin 3) :=
  have : D1Laws (AMD (prog seq3.toCand) (obs _)) genStaged.order.endpoints := AMD.d1Laws _
  StagedCert.ord genStaged (AMD.hbMeaning (prog seq3.toCand) (obs _))
    (fun _ _ h => by simp [genStaged] at h)
    (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L)
    seq3_amd (fun _ => ((2 : ℕ), (0 : Fin 3), (1 : Fin 3)))
    (fun _ => .cons (b := (1 : Fin 3))
      (.single (Or.inl ⟨(by decide : (0 : Fin 3) < 1), rfl⟩)) (.nil _))
    ()


/-! ## Coherence as an order and the litmus shapes

Each candidate below has one-byte events except `torn`, relaxed atomics (strong, no release or
acquire) except where named, and threads in their own CTAs. Without a release there is no
synchronization (`noSSO`), so happens-before, `AMD`'s and e656e2c3's, is program order (`hb_po`,
`oldHB_po`), and the five old clauses (`OldClauses`, frozen at 0d1ae7b8) ask only program order's
conditions (`old_of_relaxed`). -/

/-- A label at the byte `a`, `sz` bytes, of the kind `k` and qualifier `m` at scope `sc`, by the
thread `t` of the CTA `t` and the cluster `cl` (GPU 0). -/
def alab (k : Kind) (m : Sem) (sc : Scope) (t cl a sz : ℕ) : Label :=
  { kind := k, sem := m, scope := sc, thread := t, cta := t, cluster := cl, gpu := 0,
    proxy := none, addr := a, size := sz, bar := 0, phase := 0, mem := .device }

/-- **No synchronization without a releasing event**, for every candidate. -/
theorem noSSO {X : Cand} (h : ∀ a, ¬ (X.lab a).Releasing) (a b : X.E) : ¬ X.HsaSSO a b :=
  fun hs => h a hs.2.2.1

/-- **Without synchronization, 0d1ae7b8's happens-before is program order**, for every candidate
whose program order is transitive and that has no scoped synchronization. This is 0d1ae7b8's and
7ad91cf3's `hb_po`, over the frozen `Cand.HsaHBPo` (their `Cand.HsaHB`). -/
theorem hbPo_po {X : Cand} (hno : ∀ a b, ¬ X.HsaSSO a b)
    (htr : ∀ a b c, X.po a b → X.po b c → X.po a c) {a b : X.E} (h : X.HsaHBPo a b) :
    X.po a b := by
  induction h with
  | single h => exact h.resolve_right (hno _ _)
  | tail _ h ih => exact htr _ _ _ ih (h.resolve_right (hno _ _))

/-- **Without synchronization, happens-before is program order**, for every candidate whose program
order is transitive and that has neither a scoped synchronization nor one through a barrier: it is
0d1ae7b8's (`Cand.HsaHB.hbPo`), which is program order (`hbPo_po`). -/
theorem hb_po {X : Cand} (hno : ∀ a b, ¬ X.HsaSSO a b) (hbar : ∀ a b, ¬ X.HsaBarSync a b)
    (htr : ∀ a b c, X.po a b → X.po b c → X.po a c) {a b : X.E} (h : X.HsaHB a b) : X.po a b :=
  hbPo_po hno htr (h.hbPo hbar)

/-- **Without synchronization, e656e2c3's happens-before (`oldHB`) is program order**, for every
candidate whose program order is transitive and in which no pair synchronizes by `oldSSO`. -/
theorem oldHB_po {X : Cand} (hno : ∀ a b, ¬ oldSSO X a b)
    (htr : ∀ a b c, X.po a b → X.po b c → X.po a c) {a b : X.E} (h : oldHB X a b) :
    X.po a b := by
  induction h with
  | single h => exact h.resolve_right (hno _ _)
  | tail _ h ih => exact htr _ _ _ ih (h.resolve_right (hno _ _))

/-- **A well-formed candidate with no releasing event meets the five old clauses** when coherence
is total on overlapping writes and program order meets their conditions. -/
theorem old_of_relaxed {X : Cand} (hwf : X.WellFormed) (hco : X.CoTotal)
    (hrel : ∀ a, ¬ (X.lab a).Releasing) (h1 : ∀ w w', X.co w w' → ¬ X.po w' w)
    (h2 : ∀ r w ℓ, X.po r w → ¬ X.rf w r ℓ) (h3 : ∀ w r ℓ, X.po w r → ¬ X.ReadsBefore r w ℓ) :
    OldClauses X :=
  have hp : ∀ {a b}, X.HsaHB a b → X.po a b := fun h =>
    hb_po (noSSO hrel) (fun a _ hs => hrel a hs.2.1) hwf.2.2.2.2.2.2.1 h
  old_of_live ⟨hwf, hco, fun w w' hc hb => h1 w w' hc (hp hb),
    fun a hb => hwf.2.2.2.2.2.1 a (hp hb),
    fun r w ℓ hb => h2 r w ℓ (hp hb), fun w r ℓ hb => h3 w r ℓ (hp hb)⟩

/-- Well-formedness from its components, for a finite candidate with no Fence-SC order. -/
theorem wf_of {X : Cand} [Finite X.E]
    (h1 : ∀ w r ℓ, X.rf w r ℓ →
      (X.lab w).IsWrite ∧ (X.lab r).IsRead ∧ (X.lab w).Byte ℓ ∧ (X.lab r).Byte ℓ)
    (h2 : ∀ w w' r ℓ, X.rf w r ℓ → X.rf w' r ℓ → w = w')
    (h3 : ∀ w w', X.co w w' → (X.lab w).IsWrite ∧ (X.lab w').IsWrite)
    (hsc : ∀ a b, ¬ X.sc a b)
    (h5 : ∀ a b, X.po a b → (X.lab a).SameThread (X.lab b))
    (h6 : ∀ a, ¬ X.po a a) (h7 : ∀ a b c, X.po a b → X.po b c → X.po a c)
    (h8 : ∀ a b, (X.lab a).SameThread (X.lab b) → a = b ∨ X.po a b ∨ X.po b a) :
    X.WellFormed :=
  ⟨h1, h2, h3, fun a b h => absurd h (hsc a b), h5, h6, h7, fun _ => Set.toFinite _, h8⟩

/-- Coherence is total on overlapping writes, for one-byte events, when it relates every two
distinct writes of one address. -/
theorem coTotal_of {X : Cand} (hs : ∀ a, (X.lab a).size = 1)
    (h : ∀ w w', w ≠ w' → (X.lab w).IsWrite → (X.lab w').IsWrite →
      (X.lab w).addr = (X.lab w').addr → X.co w w' ∨ X.co w' w) : X.CoTotal := by
  rintro w w' hne hw hw' ⟨ℓ, ⟨-, a1, a2⟩, ⟨-, b1, b2⟩⟩
  have := hs w; have := hs w'
  exact h w w' hne hw hw' (by omega)

/-- Coherence is total on overlapping writes when it relates every two distinct writes. -/
theorem coTotal_of' {X : Cand}
    (h : ∀ w w', w ≠ w' → (X.lab w).IsWrite → (X.lab w').IsWrite → X.co w w' ∨ X.co w' w) :
    X.CoTotal :=
  fun w w' hne hw hw' _ => h w w' hne hw hw'

/-- A read from before a write, of one-byte events in a well-formed candidate, is a read and a
write of one address. -/
theorem rb_rw {X : Cand} (hwf : X.WellFormed) (hs : ∀ a, (X.lab a).size = 1) {r w : X.E} {ℓ : ℕ}
    (h : X.ReadsBefore r w ℓ) :
    (X.lab w).IsWrite ∧ (X.lab r).IsRead ∧ (X.lab w).addr = (X.lab r).addr := by
  obtain ⟨hw, ⟨-, a1, a2⟩, h⟩ := h
  have := hs w; have := hs r
  rcases h with ⟨w', hrf, -⟩ | ⟨hr, ⟨-, b1, b2⟩, -⟩
  · obtain ⟨-, hr, -, ⟨-, b1, b2⟩⟩ := hwf.1 w' r ℓ hrf
    exact ⟨hw, hr, by omega⟩
  · exact ⟨hw, hr, by omega⟩

/-- No read after a write in program order reads a byte of it from before it in coherence, for
one-byte events, when no write precedes a read of its address in program order. -/
theorem h3_of {X : Cand} (hwf : X.WellFormed) (hs : ∀ a, (X.lab a).size = 1)
    (h : ∀ w r, X.po w r →
      ¬ ((X.lab w).IsWrite ∧ (X.lab r).IsRead ∧ (X.lab w).addr = (X.lab r).addr)) :
    ∀ w r ℓ, X.po w r → ¬ X.ReadsBefore r w ℓ :=
  fun w r _ hpo hrb => h w r hpo (rb_rw hwf hs hrb)

/-- **Coherence is an order on the writes of each byte when it is empty.** -/
theorem coOrder_of_empty {X : Cand} (h : ∀ a b, ¬ X.co a b) : X.HsaCoOrder :=
  ⟨fun _ w _ => h w w, fun _ a b _ _ _ _ hab _ => absurd hab (h a b)⟩

/-- **The order of each byte has no cycle when a rank increases along it**, for one-byte events
and every relation `R` that contains happens-before: a step of the order of the byte `ℓ` joins two
events of the address `ℓ`, so it is a step of `R`, reads-from, coherence or a from-read at that
address. -/
theorem coLoc_of_rank {X : Cand} (hs : ∀ a, (X.lab a).size = 1) (R : X.E → X.E → Prop)
    (hR : ∀ a b, X.HsaHB a b → R a b) (f : X.E → ℕ)
    (h : ∀ a b, (X.lab a).addr = (X.lab b).addr →
      R a b ∨ X.rf a b (X.lab a).addr ∨ X.co a b ∨
        (a ≠ b ∧ (X.lab b).IsWrite ∧ ((∃ w, X.rf w a (X.lab a).addr ∧ X.co w b) ∨
          (X.lab a).IsRead ∧ ∀ w, ¬ X.rf w a (X.lab a).addr)) → f a < f b) :
    X.HsaCoLoc := by
  have hst : ∀ ℓ a b, X.HsaLocStep ℓ a b → f a < f b := by
    rintro ℓ a b ⟨⟨-, a1, a2⟩, ⟨-, b1, b2⟩, hab⟩
    have := hs a; have := hs b
    have ea : (X.lab a).addr = ℓ := by omega
    have eb : (X.lab b).addr = ℓ := by omega
    refine h a b (ea.trans eb.symm) ?_
    rw [ea]
    rcases hab with hab | hab | hab | ⟨hne, hw, -, hr | ⟨hr, -, hn⟩⟩
    · exact Or.inl (hR a b hab)
    · exact Or.inr (Or.inl hab)
    · exact Or.inr (Or.inr (Or.inl hab))
    · exact Or.inr (Or.inr (Or.inr ⟨hne, hw, Or.inl hr⟩))
    · exact Or.inr (Or.inr (Or.inr ⟨hne, hw, Or.inr ⟨hr, hn⟩⟩))
  intro ℓ a hc
  have key : ∀ {x y}, Relation.TransGen (X.HsaLocStep ℓ) x y → f x < f y := by
    intro x y hxy
    induction hxy with
    | single h' => exact hst ℓ _ _ h'
    | tail _ h' ih => exact lt_trans ih (hst ℓ _ _ h')
  exact lt_irrefl _ (key hc)

/-- **The per-byte order of program order, reads-from, coherence and from-reads has no cycle when a
rank increases along it**, for every candidate of one-byte events: a step of `Cand.HsaLocStepPo`
at the byte `ℓ` joins two events of the address `ℓ`, so it is a step of program order, reads-from,
coherence or a from-read at that address. This is 0d1ae7b8's `coLoc_of_rank`, whose `HsaCoLoc`
was this statement's conclusion over the relation that `Cand.HsaLocStepPo` keeps. -/
theorem coLocPo_of_rank {X : Cand} (hs : ∀ a, (X.lab a).size = 1) (f : X.E → ℕ)
    (h : ∀ a b, (X.lab a).addr = (X.lab b).addr →
      X.po a b ∨ X.rf a b (X.lab a).addr ∨ X.co a b ∨
        (a ≠ b ∧ (X.lab b).IsWrite ∧ ((∃ w, X.rf w a (X.lab a).addr ∧ X.co w b) ∨
          (X.lab a).IsRead ∧ ∀ w, ¬ X.rf w a (X.lab a).addr)) → f a < f b) :
    ∀ ℓ a, ¬ Relation.TransGen (X.HsaLocStepPo ℓ) a a := by
  have hst : ∀ ℓ a b, X.HsaLocStepPo ℓ a b → f a < f b := by
    rintro ℓ a b ⟨⟨-, a1, a2⟩, ⟨-, b1, b2⟩, hab⟩
    have := hs a; have := hs b
    have ea : (X.lab a).addr = ℓ := by omega
    have eb : (X.lab b).addr = ℓ := by omega
    refine h a b (ea.trans eb.symm) ?_
    rw [ea]
    rcases hab with hab | hab | hab | ⟨hne, hw, -, hr | ⟨hr, -, hn⟩⟩
    · exact Or.inl hab
    · exact Or.inr (Or.inl hab)
    · exact Or.inr (Or.inr (Or.inl hab))
    · exact Or.inr (Or.inr (Or.inr ⟨hne, hw, Or.inl hr⟩))
    · exact Or.inr (Or.inr (Or.inr ⟨hne, hw, Or.inr ⟨hr, hn⟩⟩))
  intro ℓ a hc
  have key : ∀ {x y}, Relation.TransGen (X.HsaLocStepPo ℓ) x y → f x < f y := by
    intro x y hxy
    induction hxy with
    | single h' => exact hst ℓ _ _ h'
    | tail _ h' ih => exact lt_trans ih (hst ℓ _ _ h')
  exact lt_irrefl _ (key hc)

/-- **Single-copy atomicity holds of one-byte events** in a well-formed candidate whose coherence
is irreflexive: a read of the one byte of a write does not read it from before that write. -/
theorem singleCopy_of_size_one {X : Cand} (hwf : X.WellFormed) (hirr : ∀ w, ¬ X.co w w)
    (hs : ∀ a, (X.lab a).size = 1) : X.HsaSingleCopy := by
  rintro r w - - - - - - ⟨ℓ, hrf⟩ ℓ' ⟨-, ⟨-, a1, a2⟩, h⟩
  obtain ⟨-, -, ⟨-, b1, b2⟩, -⟩ := hwf.1 w r ℓ hrf
  have := hs w
  obtain rfl : ℓ' = ℓ := by omega
  rcases h with ⟨w', hrf', hco⟩ | ⟨-, -, hn⟩
  · obtain rfl := hwf.2.1 w' w r ℓ' hrf' hrf
    exact hirr w' hco
  · exact hn w hrf

/-- Coherence both ways between two relaxed system-scope one-byte stores of the byte 0, by the
threads 0 and 1, with no program order or reads-from. -/
abbrev coBoth : Cand where
  E := Fin 2
  lab i := alab .write .relaxed .sys i.val 0 0 1
  po _ _ := False
  rf _ _ _ := False
  co a b := a ≠ b
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- CoRR: the thread 0 stores the byte 0 (event 0); the thread 1 loads it twice (1, then 2), the
first load reading the store and the second the initial value. -/
abbrev corr : Cand where
  E := Fin 3
  lab i := match i.val with
    | 0 => alab .write .relaxed .sys 0 0 0 1
    | _ => alab .read .relaxed .sys 1 0 0 1
  po a b := a = 1 ∧ b = 2
  rf w r ℓ := w = 0 ∧ r = 1 ∧ ℓ = 0
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- A torn atomic load: a relaxed four-byte store of the bytes 0-3 (event 0) and a relaxed
four-byte load of the same bytes (event 1) that reads the byte 0 from the store and the bytes 1-3
from the initial value. -/
abbrev torn : Cand where
  E := Fin 2
  lab i := match i.val with
    | 0 => alab .write .relaxed .sys 0 0 0 4
    | _ => alab .read .relaxed .sys 1 0 0 4
  po _ _ := False
  rf w r ℓ := w = 0 ∧ r = 1 ∧ ℓ = 0
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- CoWR: the thread 0 stores (0) and then loads (1), reading the store 2 of the thread 1, which
is before 0 in coherence. -/
abbrev cowr : Cand where
  E := Fin 3
  lab i := match i.val with
    | 0 => alab .write .relaxed .sys 0 0 0 1
    | 1 => alab .read .relaxed .sys 0 0 0 1
    | _ => alab .write .relaxed .sys 1 0 0 1
  po a b := a = 0 ∧ b = 1
  rf w r ℓ := w = 2 ∧ r = 1 ∧ ℓ = 0
  co a b := a = 2 ∧ b = 0
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- CoRW: the thread 0 loads (0), reading the store 2 of the thread 1, and then stores (1), before
2 in coherence. -/
abbrev corw : Cand where
  E := Fin 3
  lab i := match i.val with
    | 0 => alab .read .relaxed .sys 0 0 0 1
    | 1 => alab .write .relaxed .sys 0 0 0 1
    | _ => alab .write .relaxed .sys 1 0 0 1
  po a b := a = 0 ∧ b = 1
  rf w r ℓ := w = 2 ∧ r = 0 ∧ ℓ = 0
  co a b := a = 1 ∧ b = 2
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- CoWW: the thread 0 stores twice (0, then 1), the second before the first in coherence. -/
abbrev coww : Cand where
  E := Fin 2
  lab _ := alab .write .relaxed .sys 0 0 0 1
  po a b := a = 0 ∧ b = 1
  rf _ _ _ := False
  co a b := a = 1 ∧ b = 0
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- Relaxed message passing: the thread 0 stores the byte 0 (0) and then the byte 1 (1); the
thread 1 loads the byte 1 (2), reading 1, and then the byte 0 (3), reading the initial value. -/
abbrev mpR : Cand where
  E := Fin 4
  lab i := match i.val with
    | 0 => alab .write .relaxed .sys 0 0 0 1
    | 1 => alab .write .relaxed .sys 0 0 1 1
    | 2 => alab .read .relaxed .sys 1 0 1 1
    | _ => alab .read .relaxed .sys 1 0 0 1
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)
  rf w r ℓ := w = 1 ∧ r = 2 ∧ ℓ = 1
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- Relaxed store buffering, HSA §3.13.3.1's Dekker example: two threads of one work-group (the
threads 0 and 1 of CTA 0); the thread 0 stores the byte 0 (0) and then loads the byte 1 (1), the
thread 1 stores the byte 1 (2) and then loads the byte 0 (3), with relaxed system-scope atomics,
and both loads read the initial value. -/
abbrev sbR : Cand where
  E := Fin 4
  lab i := match i.val with
    | 0 => mlab .write .relaxed .sys 0 0 0
    | 1 => mlab .read .relaxed .sys 0 0 1
    | 2 => mlab .write .relaxed .sys 1 0 1
    | _ => mlab .read .relaxed .sys 1 0 0
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `coBoth` is well formed. -/
theorem coBoth_wf : coBoth.WellFormed :=
  wf_of (fun _ _ _ h => h.elim) (fun _ _ _ _ h => h.elim)
    (fun _ _ _ => ⟨Or.inl rfl, Or.inl rfl⟩) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by unfold Label.SameThread; decide)

/-- `corr` is well formed. -/
theorem corr_wf : corr.WellFormed :=
  wf_of (by rintro w r ℓ ⟨rfl, rfl, rfl⟩; exact ⟨Or.inl rfl, Or.inl rfl,
      ⟨Or.inr (Or.inl rfl), by decide, by decide⟩, ⟨Or.inl (Or.inl rfl), by decide, by decide⟩⟩)
    (by rintro w w' r ℓ ⟨rfl, -, -⟩ ⟨rfl, -, -⟩; rfl) (fun _ _ h => h.elim) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- `torn` is well formed. -/
theorem torn_wf : torn.WellFormed :=
  wf_of (by rintro w r ℓ ⟨rfl, rfl, rfl⟩; exact ⟨Or.inl rfl, Or.inl rfl,
      ⟨Or.inr (Or.inl rfl), by decide, by decide⟩, ⟨Or.inl (Or.inl rfl), by decide, by decide⟩⟩)
    (by rintro w w' r ℓ ⟨rfl, -, -⟩ ⟨rfl, -, -⟩; rfl) (fun _ _ h => h.elim) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- `corw` is well formed. -/
theorem corw_wf : corw.WellFormed :=
  wf_of (by rintro w r ℓ ⟨rfl, rfl, rfl⟩; exact ⟨Or.inl rfl, Or.inl rfl,
      ⟨Or.inr (Or.inl rfl), by decide, by decide⟩, ⟨Or.inl (Or.inl rfl), by decide, by decide⟩⟩)
    (by rintro w w' r ℓ ⟨rfl, -, -⟩ ⟨rfl, -, -⟩; rfl)
    (by rintro w w' ⟨rfl, rfl⟩; exact ⟨Or.inl rfl, Or.inl rfl⟩) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- `mpR` is well formed. -/
theorem mpR_wf : mpR.WellFormed :=
  wf_of (by rintro w r ℓ ⟨rfl, rfl, rfl⟩; exact ⟨Or.inl rfl, Or.inl rfl,
      ⟨Or.inr (Or.inl rfl), by decide, by decide⟩, ⟨Or.inl (Or.inl rfl), by decide, by decide⟩⟩)
    (by rintro w w' r ℓ ⟨rfl, -, -⟩ ⟨rfl, -, -⟩; rfl) (fun _ _ h => h.elim) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- `sbR` is well formed. -/
theorem sbR_wf : sbR.WellFormed :=
  wf_of (fun _ _ _ h => h.elim) (fun _ _ _ _ h => h.elim) (fun _ _ h => h.elim) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- **`coBoth` meets the five old clauses**: well formed, coherence relates its two writes (both
ways), and it has no program order or reads-from. -/
theorem coBoth_old : OldClauses coBoth :=
  old_of_live (old_of_noHB coBoth_wf (fun _ _ h _ _ _ => Or.inl h) (fun _ _ h => h)
    (fun _ _ _ h => h))

/-- **`AMD` refuses coherence both ways between two stores of one byte** (HSA §3.7: the coherent
order of a byte is an order): `co 0 1` and `co 1 0` on the byte 0 give `co 0 0` by transitivity
(`Cand.HsaCoOrder`), against irreflexivity. -/
theorem coBoth_not_amd : ¬ coBoth.AMDConsistent := by
  intro hX
  have b : ∀ i : Fin 2, (coBoth.lab i).Byte 0 :=
    fun _ => ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  exact hX.2.2.2.2.2.1.1 0 (0 : Fin 2) (b 0)
    (hX.2.2.2.2.2.1.2 0 (0 : Fin 2) (1 : Fin 2) (0 : Fin 2) (b 0) (b 1) (b 0) (by decide)
      (by decide))

/-- **`corr` meets the five old clauses**: no write precedes a read in program order, and no read
precedes the write it reads. -/
theorem corr_old : OldClauses corr :=
  old_of_relaxed corr_wf (coTotal_of (by decide) (by unfold Label.IsWrite; decide))
    (by unfold Label.Releasing; decide) (by decide)
    (by rintro r w ℓ hpo ⟨rfl, rfl, -⟩; revert hpo; decide)
    (h3_of corr_wf (by decide) (by unfold Label.IsWrite Label.IsRead; decide))

/-- **`AMD` refuses CoRR** (HSA §3.7: the coherent order is consistent with program order): on the
byte 0, the store 0 is read by the load 1 (reads-from), which precedes the load 2 in program
order, so in happens-before, which reads the initial value, before the store 0 (a from-read): a
cycle of the byte's order (`Cand.HsaCoLoc`). -/
theorem corr_not_amd : ¬ corr.AMDConsistent := by
  intro hX
  have b0 : (corr.lab (0 : Fin 3)).Byte 0 := ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  have b1 : (corr.lab (1 : Fin 3)).Byte 0 := ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  have b2 : (corr.lab (2 : Fin 3)).Byte 0 := ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  exact hX.2.2.2.2.2.2.1 0 (0 : Fin 3)
    (.head (b := (1 : Fin 3)) ⟨b0, b1, Or.inr (Or.inl ⟨rfl, rfl, rfl⟩)⟩
      (.head (b := (2 : Fin 3)) ⟨b1, b2, Or.inl (.single (Or.inl ⟨rfl, rfl⟩))⟩
        (.single ⟨b2, b0, Or.inr (Or.inr (Or.inr ⟨by decide, Or.inl rfl, b0,
          Or.inr ⟨Or.inl rfl, b2, fun _ h => absurd h.2.1 (by decide)⟩⟩))⟩)))

/-- **`torn` meets the five old clauses**: it has no program order and coherence is empty. -/
theorem torn_old : OldClauses torn :=
  old_of_relaxed torn_wf (coTotal_of' (by unfold Label.IsWrite; decide))
    (by unfold Label.Releasing; decide) (by decide) (fun _ _ _ h => h.elim)
    (fun _ _ _ h => h.elim)

/-- **`AMD` refuses a torn atomic load** (HSA §3.3.2: atomic loads and stores are single-copy
atomic): the relaxed load 1 of the bytes 0-3 reads the byte 0 from the relaxed store 0 of the same
naturally aligned bytes and the byte 1 from the initial value, before that store
(`Cand.HsaSingleCopy`). -/
theorem torn_not_amd : ¬ torn.AMDConsistent := fun hX =>
  hX.2.2.2.2.2.2.2 (1 : Fin 2) (0 : Fin 2) (Or.inl rfl) (Or.inl rfl) (fun h => Sem.noConfusion h)
    (fun h => Sem.noConfusion h) ⟨rfl, rfl⟩ rfl ⟨0, rfl, rfl, rfl⟩ 1
    ⟨Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩,
      Or.inr ⟨Or.inl rfl, ⟨Or.inl (Or.inl rfl), by decide, by decide⟩,
        fun _ h => absurd h.2.2 (by decide)⟩⟩

/-- **`AMD` refuses CoWR** (HSA §3.7 and §3.12.1): the load 1, after the store 0 in program order,
reads the store 2, before 0 in coherence (`Cand.HsaLoadValue`). -/
theorem cowr_not_amd : ¬ cowr.AMDConsistent := fun hX =>
  hX.2.2.2.2.1.2 (0 : Fin 3) (1 : Fin 3) 0 (.single (Or.inl ⟨rfl, rfl⟩))
    ⟨Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩, Or.inl ⟨2, ⟨rfl, rfl, rfl⟩, rfl, rfl⟩⟩

/-- **`corw` meets the five old clauses**: no write precedes a read in program order, and the load
0 does not read the store 1 after it. -/
theorem corw_old : OldClauses corw :=
  old_of_relaxed corw_wf (coTotal_of (by decide) (by unfold Label.IsWrite; decide))
    (by unfold Label.Releasing; decide) (by decide)
    (by rintro r w ℓ hpo ⟨rfl, rfl, -⟩; revert hpo; decide)
    (h3_of corw_wf (by decide) (by unfold Label.IsWrite Label.IsRead; decide))

/-- **`AMD` refuses CoRW** (HSA §3.7: the coherent order is consistent with program order): on the
byte 0, the store 2 is read by the load 0 (reads-from), which precedes the store 1 in program order,
so in happens-before, which is before 2 in coherence: a cycle of the byte's order (`Cand.HsaCoLoc`).
-/
theorem corw_not_amd : ¬ corw.AMDConsistent := by
  intro hX
  have b0 : (corw.lab (0 : Fin 3)).Byte 0 := ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  have b1 : (corw.lab (1 : Fin 3)).Byte 0 := ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  have b2 : (corw.lab (2 : Fin 3)).Byte 0 := ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  exact hX.2.2.2.2.2.2.1 0 (2 : Fin 3)
    (.head (b := (0 : Fin 3)) ⟨b2, b0, Or.inr (Or.inl ⟨rfl, rfl, rfl⟩)⟩
      (.head (b := (1 : Fin 3)) ⟨b0, b1, Or.inl (.single (Or.inl ⟨rfl, rfl⟩))⟩
        (.single ⟨b1, b2, Or.inr (Or.inr (Or.inl ⟨rfl, rfl⟩))⟩)))

/-- **`AMD` refuses CoWW** (HSA §3.12.1): the store 0 precedes the store 1 in program order, so in
happens-before, and follows it in coherence (`Cand.HsaHbCo`). -/
theorem coww_not_amd : ¬ coww.AMDConsistent := fun hX =>
  hX.2.2.1 (1 : Fin 2) (0 : Fin 2) ⟨rfl, rfl⟩ (.single (Or.inl ⟨rfl, rfl⟩))

/-- **`AMD` admits relaxed message passing** (HSA: relaxed atomics do not synchronize): it meets the
old clauses (`old_of_relaxed`), so e656e2c3's (`frozen_of_old`), and has no synchronization
(`amd_of_old_noSSO`), coherence is empty, each byte's order runs from the stale load to the store
of the byte 0 and from the store to the load of the byte 1, and its events are one byte each. -/
theorem mpR_amd : mpR.AMDConsistent :=
  have hno := noSSO (X := mpR) (by unfold Label.Releasing; decide)
  have hbar := Cand.noBarSync_of_noArrive (X := mpR) (by decide)
  amd_of_old_noSSO
    (frozen_of_old (old_of_relaxed mpR_wf (coTotal_of (by decide) (by unfold Label.IsWrite; decide))
      (by unfold Label.Releasing; decide) (by decide)
      (by rintro r w ℓ hpo ⟨rfl, rfl, -⟩; revert hpo; decide)
      (h3_of mpR_wf (by decide) (by unfold Label.IsWrite Label.IsRead; decide))))
    hno hbar (coOrder_of_empty fun _ _ h => h)
    (coLoc_of_rank (by decide) mpR.po (fun _ _ h => hb_po hno hbar mpR_wf.2.2.2.2.2.2.1 h)
      (fun i => (i.val + 1) % 2) (by unfold Label.IsWrite Label.IsRead; decide))
    (singleCopy_of_size_one mpR_wf (fun _ h => h) (by decide))

/-- **`AMD` admits relaxed store buffering** (HSA §3.13.3.1): it meets the old clauses
(`old_of_relaxed`), so e656e2c3's (`frozen_of_old`), and has no synchronization
(`amd_of_old_noSSO`), coherence is empty, each byte's order runs from its load to its store, and
its events are one byte each. -/
theorem sbR_amd : sbR.AMDConsistent :=
  have hno := noSSO (X := sbR) (by unfold Label.Releasing; decide)
  have hbar := Cand.noBarSync_of_noArrive (X := sbR) (by decide)
  amd_of_old_noSSO
    (frozen_of_old (old_of_relaxed sbR_wf (coTotal_of (by decide) (by unfold Label.IsWrite; decide))
      (by unfold Label.Releasing; decide) (by decide) (fun _ _ _ _ h => h)
      (h3_of sbR_wf (by decide) (by unfold Label.IsWrite Label.IsRead; decide))))
    hno hbar (coOrder_of_empty fun _ _ h => h)
    (coLoc_of_rank (by decide) sbR.po (fun _ _ h => hb_po hno hbar sbR_wf.2.2.2.2.2.2.1 h)
      (fun i => (i.val + 1) % 2) (by unfold Label.IsWrite Label.IsRead; decide))
    (singleCopy_of_size_one sbR_wf (fun _ h => h) (by decide))

/-- **`mpR`'s per-byte order of program order, reads-from, coherence and from-reads has no cycle**
(`coLocPo_of_rank`): along it the rank `(i + 1) % 2` of the event `i` increases. -/
theorem mpR_coLocPo : ∀ ℓ a, ¬ Relation.TransGen (mpR.HsaLocStepPo ℓ) a a :=
  coLocPo_of_rank (by decide) (fun i => (i.val + 1) % 2)
    (by unfold Label.IsWrite Label.IsRead; decide)

/-- **`sbR`'s per-byte order of program order, reads-from, coherence and from-reads has no cycle**
(`coLocPo_of_rank`): along it the rank `(i + 1) % 2` of the event `i` increases. -/
theorem sbR_coLocPo : ∀ ℓ a, ¬ Relation.TransGen (sbR.HsaLocStepPo ℓ) a a :=
  coLocPo_of_rank (by decide) (fun i => (i.val + 1) % 2)
    (by unfold Label.IsWrite Label.IsRead; decide)

/-- **Relaxed store buffering is not SC-consistent**: `0 →po 1 →fr 2 →po 3 →fr 0` is a cycle of SC
order. -/
theorem sbR_not_sc : ¬ sbR.SCConsistent := by
  intro h
  have s01 : sbR.SCStep (0 : Fin 4) (1 : Fin 4) := Or.inl (Or.inl ⟨rfl, rfl⟩)
  have s23 : sbR.SCStep (2 : Fin 4) (3 : Fin 4) := Or.inl (Or.inr ⟨rfl, rfl⟩)
  have s12 : sbR.SCStep (1 : Fin 4) (2 : Fin 4) := Cand.SCStep.com (Or.inr (Or.inr ⟨by decide, 1,
    Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩,
    Or.inr ⟨Or.inl rfl, ⟨Or.inl (Or.inl rfl), by decide, by decide⟩, fun _ h => h⟩⟩))
  have s30 : sbR.SCStep (3 : Fin 4) (0 : Fin 4) := Cand.SCStep.com (Or.inr (Or.inr ⟨by decide, 0,
    Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩,
    Or.inr ⟨Or.inl rfl, ⟨Or.inl (Or.inl rfl), by decide, by decide⟩, fun _ h => h⟩⟩))
  exact h.2.2.2.2 _ (.head s01 (.head s12 (.head s23 (.single s30))))

/-- **`AMD` and `SC` differ as models**, on a behaviour on which their texts disagree: relaxed store
buffering in one work-group, HSA §3.13.3.1's Dekker example ("a valid outcome ... is $s1 = $s2 =
0", with "no total, globally visible order (i.e., sequentially consistent order)"), is admitted
by `AMD`, and SC (R-SC-CAND: program order, reads-from, coherence and from-reads form no cycle)
refuses it. -/
theorem sbR_amd_not_sc : sbR.AMDConsistent ∧ ¬ sbR.SCConsistent :=
  ⟨sbR_amd, sbR_not_sc⟩

/-! ## Happens-before in the order of each byte

The cross-thread shapes of CoRR, CoRW, CoWR and CoWW: the one-byte locations `x` (the byte 0) and
`f` (the byte 1), initially zero, relaxed system-scope atomics but for a release and an acquire of
`f`, each thread in its own CTA. The acquire of `f` reads the release, and the second access to `x`
follows the acquire in program order, so the first access to `x` happens before the second. -/

/-- **Happens-before lies in every transitive relation that contains its steps**, for every
candidate. -/
theorem hb_sub {X : Cand} (R : X.E → X.E → Prop) (hs : ∀ a b, X.HsaStep a b → R a b)
    (ht : ∀ a b c, R a b → R b c → R a c) {a b : X.E} (h : X.HsaHB a b) : R a b := by
  induction h with
  | single h => exact hs _ _ h
  | tail _ h ih => exact ht _ _ _ ih (hs _ _ h)

/-- **Happens-before lies in every transitive relation that contains program order and the scoped
synchronization order**, for every candidate with no synchronization through a barrier
(`Cand.HsaStep.of_noBarSync`; `hb_sub`). -/
theorem hb_sub_po {X : Cand} (hbar : ∀ a b, ¬ X.HsaBarSync a b) (R : X.E → X.E → Prop)
    (hs : ∀ a b, X.po a b ∨ X.HsaSSO a b → R a b) (ht : ∀ a b c, R a b → R b c → R a c)
    {a b : X.E} (h : X.HsaHB a b) : R a b :=
  hb_sub R (fun a b h => hs a b (h.of_noBarSync hbar)) ht h

/-- **A read from before a write of one-byte events is at the write's address**, for every
candidate whose events are one byte each. -/
theorem rb_addr {X : Cand} (hs : ∀ a, (X.lab a).size = 1) {r w : X.E} {ℓ : ℕ}
    (h : X.ReadsBefore r w ℓ) : X.ReadsBefore r w (X.lab w).addr := by
  have e : ℓ = (X.lab w).addr := by
    obtain ⟨-, ⟨-, a1, a2⟩, -⟩ := h
    have := hs w
    omega
  exact e ▸ h

/-- Cross-thread CoRR: the thread 0 writes `x` (event 0); the thread 1 reads it (1), then
releases `f` (2); the thread 2 acquires `f` (3), reading the release, then reads `x` from the
initial value (4). -/
abbrev corrX : Cand where
  E := Fin 5
  lab i := match i.val with
    | 0 => alab .write .relaxed .sys 0 0 0 1
    | 1 => alab .read .relaxed .sys 1 0 0 1
    | 2 => alab .write .release .sys 1 0 1 1
    | 3 => alab .read .acquire .sys 2 0 1 1
    | _ => alab .read .relaxed .sys 2 0 0 1
  po a b := (a = 1 ∧ b = 2) ∨ (a = 3 ∧ b = 4)
  rf w r ℓ := (w = 0 ∧ r = 1 ∧ ℓ = 0) ∨ (w = 2 ∧ r = 3 ∧ ℓ = 1)
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

theorem corrX_wf : corrX.WellFormed :=
  wf_of (by
      rintro w r ℓ (⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩) <;>
        exact ⟨Or.inl rfl, Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩,
          ⟨Or.inl (Or.inl rfl), by decide, by decide⟩⟩)
    (by
      rintro w w' r ℓ (⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩) (⟨rfl, h, -⟩ | ⟨rfl, h, -⟩) <;>
        first | rfl | exact absurd h (by decide))
    (fun _ _ h => h.elim) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- The release 2 of `corrX` synchronizes with the acquire 3. -/
theorem corrX_sso : corrX.HsaSSO (2 : Fin 5) (3 : Fin 5) :=
  ⟨Or.inl rfl, fun h => Sem.noConfusion h, Or.inl rfl, Or.inl rfl, fun h => Sem.noConfusion h,
    Or.inl rfl, ⟨rfl, rfl⟩, ⟨trivial, trivial⟩, 1, Or.inl (Or.inr ⟨rfl, rfl, rfl⟩)⟩

/-- The first read 1 of `x` in `corrX` happens before the second, 4: program order, the
synchronization `corrX_sso`, program order. -/
theorem corrX_hb14 : corrX.HsaHB (1 : Fin 5) (4 : Fin 5) :=
  .head (Or.inl (Or.inl ⟨rfl, rfl⟩)) (.head (Or.inr (Or.inl corrX_sso))
    (.single (Or.inl (Or.inr ⟨rfl, rfl⟩))))

/-- **The cross-thread CoRR breaks the live per-byte clause** (`Cand.HsaCoLoc`): on the byte 0, the
store 0 is read by the load 1 (reads-from), which happens before the load 4 (`corrX_hb14`), which
reads the initial value, before the store 0 (a from-read): a cycle of the byte's order
(`Cand.HsaLocStep`). -/
theorem corrX_not_coLoc : ¬ corrX.HsaCoLoc := by
  intro hloc
  have b0 : (corrX.lab (0 : Fin 5)).Byte 0 := ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  have b1 : (corrX.lab (1 : Fin 5)).Byte 0 := ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  have b4 : (corrX.lab (4 : Fin 5)).Byte 0 := ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  exact hloc 0 (0 : Fin 5)
    (.head (b := (1 : Fin 5)) ⟨b0, b1, Or.inr (Or.inl (Or.inl ⟨rfl, rfl, rfl⟩))⟩
      (.head (b := (4 : Fin 5)) ⟨b1, b4, Or.inl corrX_hb14⟩
        (.single ⟨b4, b0, Or.inr (Or.inr (Or.inr ⟨by decide, Or.inl rfl, b0,
          Or.inr ⟨Or.inl rfl, b4, by
            rintro _ (⟨-, h, -⟩ | ⟨-, h, -⟩) <;> exact absurd h (by decide)⟩⟩))⟩)))

/-- **`AMD` refuses the cross-thread CoRR** (0d1ae7b8's clauses admit it, `corrX_amdPo`): it breaks
the per-byte clause `Cand.HsaCoLoc` (`corrX_not_coLoc`). -/
theorem corrX_not_amd : ¬ corrX.AMDConsistent := fun hX => corrX_not_coLoc hX.2.2.2.2.2.2.1

/-- **A step of the order of the byte 0 of `corr` is a path of SC order**
(`Cand.HsaLocStep.scOrd` at the reads-from step from the store 0 to the load 1). -/
theorem corr_locStep_scOrd : Relation.TransGen corr.SCStep (0 : Fin 3) (1 : Fin 3) :=
  Cand.HsaLocStep.scOrd (ℓ := 0)
    ⟨⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
      ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩, Or.inr (Or.inl ⟨rfl, rfl, rfl⟩)⟩

/-- **A step of the order of the byte 0 of `corrX` is a path of SC order**
(`Cand.HsaLocStep.scOrd` at the happens-before step `corrX_hb14` from the load 1 to the
load 4). -/
theorem corrX_locStep_scOrd : Relation.TransGen corrX.SCStep (1 : Fin 5) (4 : Fin 5) :=
  Cand.HsaLocStep.scOrd (ℓ := 0)
    ⟨⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
      ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩, Or.inl corrX_hb14⟩

/-- The program-order step of `corr` from the load 1 to the load 2, both of the byte 0, as a step
of `Cand.HsaLocStepPo`. -/
theorem corr_locStepPo12 : corr.HsaLocStepPo 0 (1 : Fin 3) (2 : Fin 3) :=
  ⟨⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
    ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩, Or.inl ⟨rfl, rfl⟩⟩

/-- The reads-from step of `corrX` from the store 0 to the load 1, both of the byte 0, as a step of
`Cand.HsaLocStepPo`. -/
theorem corrX_locStepPo01 : corrX.HsaLocStepPo 0 (0 : Fin 5) (1 : Fin 5) :=
  ⟨⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
    ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩, Or.inr (Or.inl (Or.inl ⟨rfl, rfl, rfl⟩))⟩

/-- **A step of `corr`'s per-byte order of program order, reads-from, coherence and from-reads is
one step of SC order** (`Cand.HsaLocStepPo.scStep` at the program-order step `corr_locStepPo12`). -/
theorem corr_locStepPo_scStep : corr.SCStep (1 : Fin 3) (2 : Fin 3) :=
  corr_locStepPo12.scStep

/-- **A step of `corrX`'s per-byte order of program order, reads-from, coherence and from-reads is
one step of SC order** (`Cand.HsaLocStepPo.scStep` at the reads-from step `corrX_locStepPo01`). -/
theorem corrX_locStepPo_scStep : corrX.SCStep (0 : Fin 5) (1 : Fin 5) :=
  corrX_locStepPo01.scStep

/-- **`corr`'s program-order step `corr_locStepPo12` is a step of the order of the byte 0**
(`Cand.HsaLocStepPo.locStep`: program order is happens-before). -/
theorem corr_locStepPo_locStep : corr.HsaLocStep 0 (1 : Fin 3) (2 : Fin 3) :=
  corr_locStepPo12.locStep

/-- **`corrX`'s reads-from step `corrX_locStepPo01` is a step of the order of the byte 0**
(`Cand.HsaLocStepPo.locStep`). -/
theorem corrX_locStepPo_locStep : corrX.HsaLocStep 0 (0 : Fin 5) (1 : Fin 5) :=
  corrX_locStepPo01.locStep

/-- Cross-thread CoRW: the thread 1 reads `x` from 4 (event 0), then releases `f` (1); the thread
2 acquires `f` (2), reading the release, then writes `x` (3), before 4 in coherence; the thread 0
writes `x` (4). -/
abbrev corwX : Cand where
  E := Fin 5
  lab i := match i.val with
    | 0 => alab .read .relaxed .sys 1 0 0 1
    | 1 => alab .write .release .sys 1 0 1 1
    | 2 => alab .read .acquire .sys 2 0 1 1
    | 3 => alab .write .relaxed .sys 2 0 0 1
    | _ => alab .write .relaxed .sys 0 0 0 1
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)
  rf w r ℓ := (w = 4 ∧ r = 0 ∧ ℓ = 0) ∨ (w = 1 ∧ r = 2 ∧ ℓ = 1)
  co a b := a = 3 ∧ b = 4
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

theorem corwX_wf : corwX.WellFormed :=
  wf_of (by
      rintro w r ℓ (⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩) <;>
        exact ⟨Or.inl rfl, Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩,
          ⟨Or.inl (Or.inl rfl), by decide, by decide⟩⟩)
    (by
      rintro w w' r ℓ (⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩) (⟨rfl, h, -⟩ | ⟨rfl, h, -⟩) <;>
        first | rfl | exact absurd h (by decide))
    (by rintro w w' ⟨rfl, rfl⟩; exact ⟨Or.inl rfl, Or.inl rfl⟩) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- The release 1 of `corwX` synchronizes with the acquire 2. -/
theorem corwX_sso : corwX.HsaSSO (1 : Fin 5) (2 : Fin 5) :=
  ⟨Or.inl rfl, fun h => Sem.noConfusion h, Or.inl rfl, Or.inl rfl, fun h => Sem.noConfusion h,
    Or.inl rfl, ⟨rfl, rfl⟩, ⟨trivial, trivial⟩, 1, Or.inl (Or.inr ⟨rfl, rfl, rfl⟩)⟩

/-- **`AMD` refuses the cross-thread CoRW** (it admitted it at 0d1ae7b8): on the byte 0, the load
0 reads the store 4 (reads-from), happens before the store 3 (program order, `corwX_sso`, program
order), which is before 4 in coherence: a cycle of the byte's order (`Cand.HsaCoLoc`). -/
theorem corwX_not_amd : ¬ corwX.AMDConsistent := by
  intro hX
  have b0 : (corwX.lab (0 : Fin 5)).Byte 0 := ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  have b3 : (corwX.lab (3 : Fin 5)).Byte 0 := ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  have b4 : (corwX.lab (4 : Fin 5)).Byte 0 := ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩
  exact hX.2.2.2.2.2.2.1 0 (4 : Fin 5)
    (.head (b := (0 : Fin 5)) ⟨b4, b0, Or.inr (Or.inl (Or.inl ⟨rfl, rfl, rfl⟩))⟩
      (.head (b := (3 : Fin 5)) ⟨b0, b3, Or.inl (.head (Or.inl (Or.inl ⟨rfl, rfl⟩))
        (.head (Or.inr (Or.inl corwX_sso)) (.single (Or.inl (Or.inr ⟨rfl, rfl⟩)))))⟩
        (.single ⟨b3, b4, Or.inr (Or.inr (Or.inl ⟨rfl, rfl⟩))⟩)))

/-- Cross-thread CoWR: the thread 1 writes `x` (event 0), then releases `f` (1); the thread 2
acquires `f` (2), reading the release, then reads `x` (3) from 4; the thread 0 writes `x` (4),
before 0 in coherence. -/
abbrev cowrX : Cand where
  E := Fin 5
  lab i := match i.val with
    | 0 => alab .write .relaxed .sys 1 0 0 1
    | 1 => alab .write .release .sys 1 0 1 1
    | 2 => alab .read .acquire .sys 2 0 1 1
    | 3 => alab .read .relaxed .sys 2 0 0 1
    | _ => alab .write .relaxed .sys 0 0 0 1
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)
  rf w r ℓ := (w = 1 ∧ r = 2 ∧ ℓ = 1) ∨ (w = 4 ∧ r = 3 ∧ ℓ = 0)
  co a b := a = 4 ∧ b = 0
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- The release 1 of `cowrX` synchronizes with the acquire 2. -/
theorem cowrX_sso : cowrX.HsaSSO (1 : Fin 5) (2 : Fin 5) :=
  ⟨Or.inl rfl, fun h => Sem.noConfusion h, Or.inl rfl, Or.inl rfl, fun h => Sem.noConfusion h,
    Or.inl rfl, ⟨rfl, rfl⟩, ⟨trivial, trivial⟩, 1, Or.inl (Or.inl ⟨rfl, rfl, rfl⟩)⟩

/-- **`AMD` refuses the cross-thread CoWR** (as at 0d1ae7b8): the store 0 happens before the load
3 (program order, `cowrX_sso`, program order), which reads the byte 0 from the store 4, before 0
in coherence (`Cand.HsaLoadValue`). -/
theorem cowrX_not_amd : ¬ cowrX.AMDConsistent := fun hX =>
  hX.2.2.2.2.1.2 (0 : Fin 5) (3 : Fin 5) 0
    (.head (Or.inl (Or.inl ⟨rfl, rfl⟩)) (.head (Or.inr (Or.inl cowrX_sso))
      (.single (Or.inl (Or.inr ⟨rfl, rfl⟩)))))
    ⟨Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩,
      Or.inl ⟨4, Or.inr ⟨rfl, rfl, rfl⟩, rfl, rfl⟩⟩

/-- Cross-thread CoWW: the thread 1 writes `x` (event 0), then releases `f` (1); the thread 2
acquires `f` (2), reading the release, then writes `x` (3), before 0 in coherence. -/
abbrev cowwX : Cand where
  E := Fin 4
  lab i := match i.val with
    | 0 => alab .write .relaxed .sys 1 0 0 1
    | 1 => alab .write .release .sys 1 0 1 1
    | 2 => alab .read .acquire .sys 2 0 1 1
    | _ => alab .write .relaxed .sys 2 0 0 1
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)
  rf w r ℓ := w = 1 ∧ r = 2 ∧ ℓ = 1
  co a b := a = 3 ∧ b = 0
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- The release 1 of `cowwX` synchronizes with the acquire 2. -/
theorem cowwX_sso : cowwX.HsaSSO (1 : Fin 4) (2 : Fin 4) :=
  ⟨Or.inl rfl, fun h => Sem.noConfusion h, Or.inl rfl, Or.inl rfl, fun h => Sem.noConfusion h,
    Or.inl rfl, ⟨rfl, rfl⟩, ⟨trivial, trivial⟩, 1, Or.inl ⟨rfl, rfl, rfl⟩⟩

/-- **`AMD` refuses the cross-thread CoWW** (as at 0d1ae7b8): the store 0 happens before the store
3 (program order, `cowwX_sso`, program order), which is before 0 in coherence
(`Cand.HsaHbCo`). -/
theorem cowwX_not_amd : ¬ cowwX.AMDConsistent := fun hX =>
  hX.2.2.1 (3 : Fin 4) (0 : Fin 4) ⟨rfl, rfl⟩
    (.head (Or.inl (Or.inl ⟨rfl, rfl⟩)) (.head (Or.inr (Or.inl cowwX_sso))
      (.single (Or.inl (Or.inr ⟨rfl, rfl⟩)))))

/-- Message passing through a flag: the thread 0 writes `x` weakly (event 0), then releases `f`
(1); the thread 1 acquires `f` (2), reading the release, then reads `x` weakly (3), reading the
new value 0. -/
abbrev mpF : Cand where
  E := Fin 4
  lab i := match i.val with
    | 0 => alab .write .weak .sys 0 0 0 1
    | 1 => alab .write .release .sys 0 0 1 1
    | 2 => alab .read .acquire .sys 1 0 1 1
    | _ => alab .read .weak .sys 1 0 0 1
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)
  rf w r ℓ := (w = 1 ∧ r = 2 ∧ ℓ = 1) ∨ (w = 0 ∧ r = 3 ∧ ℓ = 0)
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

theorem mpF_wf : mpF.WellFormed :=
  wf_of (by
      rintro w r ℓ (⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩) <;>
        exact ⟨Or.inl rfl, Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩,
          ⟨Or.inl (Or.inl rfl), by decide, by decide⟩⟩)
    (by
      rintro w w' r ℓ (⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩) (⟨rfl, h, -⟩ | ⟨rfl, h, -⟩) <;>
        first | rfl | exact absurd h (by decide))
    (fun _ _ h => h.elim) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- Happens-before in `mpF` increases the event number. -/
theorem mpF_hb {a b : Fin 4} (h : mpF.HsaHB a b) : a.val < b.val :=
  hb_sub_po (X := mpF) (Cand.noBarSync_of_noArrive (by decide)) (fun a b => a.val < b.val)
    (by
      rintro a b (h | ⟨-, -, -, -, -, -, -, -, ℓ, h | ⟨w, h, -⟩⟩)
      · rcases h with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ <;> decide
      · rcases h with ⟨rfl, rfl, -⟩ | ⟨rfl, rfl, -⟩ <;> decide
      · exact h.elim)
    (fun _ _ _ h1 h2 => lt_trans h1 h2) h

/-- **`AMD` admits message passing through a flag that reads the new value**: happens-before and
every step of the order of each byte increase the event number, coherence is empty, and the load
3 reads the store 0, which happens before it. This is the admission verdict; the applicability
verdict, no race of `AMD` and no unaligned atomic access, is `mpF_applies`. -/
theorem mpF_amd : mpF.AMDConsistent := by
  have key : ∀ w r : Fin 4, w.val < r.val → ¬ mpF.ReadsBefore r w (mpF.lab w).addr := by
    unfold Cand.ReadsBefore Cand.ReadsInit Label.Byte Label.IsMem Label.IsWrite Label.IsRead
    decide
  refine ⟨mpF_wf, coTotal_of (by decide) (by unfold Label.IsWrite; decide),
    fun _ _ h => h.elim, fun a h => absurd (mpF_hb h) (lt_irrefl _),
    ⟨?_, fun w r _ hb hrb => key w r (mpF_hb hb) (rb_addr (by decide) hrb)⟩,
    coOrder_of_empty fun _ _ h => h,
    coLoc_of_rank (by decide) (fun a b => a.val < b.val) (fun _ _ h => mpF_hb h)
      (fun i => i.val) (by unfold Label.IsWrite Label.IsRead; decide),
    singleCopy_of_size_one mpF_wf (fun _ h => h) (by decide)⟩
  rintro r w ℓ hb (⟨rfl, rfl, -⟩ | ⟨rfl, rfl, -⟩) <;> exact absurd (mpF_hb hb) (by decide)

/-- The cross-thread CoRR with the second load reading the new value: `corrX` with the load 4
reading the store 0. -/
abbrev corrXok : Cand where
  E := Fin 5
  lab i := match i.val with
    | 0 => alab .write .relaxed .sys 0 0 0 1
    | 1 => alab .read .relaxed .sys 1 0 0 1
    | 2 => alab .write .release .sys 1 0 1 1
    | 3 => alab .read .acquire .sys 2 0 1 1
    | _ => alab .read .relaxed .sys 2 0 0 1
  po a b := (a = 1 ∧ b = 2) ∨ (a = 3 ∧ b = 4)
  rf w r ℓ := (w = 0 ∧ r = 1 ∧ ℓ = 0) ∨ (w = 2 ∧ r = 3 ∧ ℓ = 1) ∨ (w = 0 ∧ r = 4 ∧ ℓ = 0)
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

theorem corrXok_wf : corrXok.WellFormed :=
  wf_of (by
      rintro w r ℓ (⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩) <;>
        exact ⟨Or.inl rfl, Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩,
          ⟨Or.inl (Or.inl rfl), by decide, by decide⟩⟩)
    (by
      rintro w w' r ℓ (⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩)
          (⟨rfl, h, -⟩ | ⟨rfl, h, -⟩ | ⟨rfl, h, -⟩) <;>
        first | rfl | exact absurd h (by decide))
    (fun _ _ h => h.elim) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- Happens-before in `corrXok` starts at the thread 1 and increases the event number. -/
theorem corrXok_hb {a b : Fin 5} (h : corrXok.HsaHB a b) : 1 ≤ a.val ∧ a.val < b.val :=
  hb_sub_po (X := corrXok) (Cand.noBarSync_of_noArrive (by decide))
      (fun a b => 1 ≤ a.val ∧ a.val < b.val)
    (by
      rintro a b (h | ⟨-, -, hrel, -, -, -, -, -, ℓ, h | ⟨w, h, -⟩⟩)
      · rcases h with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ <;> decide
      · rcases h with ⟨rfl, rfl, -⟩ | ⟨rfl, rfl, -⟩ | ⟨rfl, rfl, -⟩
        · exact absurd hrel (by unfold Label.Releasing; decide)
        · decide
        · exact absurd hrel (by unfold Label.Releasing; decide)
      · exact h.elim)
    (fun _ _ _ h1 h2 => ⟨h1.1, lt_trans h1.2 h2.2⟩) h

/-- **`AMD` admits the cross-thread CoRR whose second load reads the new value** (`corrXok`):
happens-before, reads-from and so every step of the order of each byte increase the event number
(every load reads from a store, so there is no from-read of the initial value), coherence is
empty, and the one load after a store in happens-before at its address, 3, reads it. -/
theorem corrXok_amd : corrXok.AMDConsistent := by
  have hs : ∀ a : Fin 5, (corrXok.lab a).size = 1 := by decide
  have hread : ∀ a : Fin 5, (corrXok.lab a).IsRead → ∃ w, corrXok.rf w a (corrXok.lab a).addr := by
    unfold Label.IsRead; decide
  have key : ∀ w r : Fin 5, 1 ≤ w.val ∧ w.val < r.val → (corrXok.lab w).IsWrite →
      (corrXok.lab r).IsRead → (corrXok.lab r).addr = (corrXok.lab w).addr →
      ∃ w', corrXok.rf w' r (corrXok.lab w).addr := by
    unfold Label.IsWrite Label.IsRead; decide
  refine ⟨corrXok_wf, coTotal_of hs (by unfold Label.IsWrite; decide),
    fun _ _ h => h.elim, fun a h => absurd (corrXok_hb h).2 (lt_irrefl _), ⟨?_, ?_⟩,
    coOrder_of_empty fun _ _ h => h,
    coLoc_of_rank hs (fun a b => 1 ≤ a.val ∧ a.val < b.val) (fun _ _ h => corrXok_hb h)
      (fun i => i.val) ?_,
    singleCopy_of_size_one corrXok_wf (fun _ h => h) hs⟩
  · rintro r w ℓ hb (⟨rfl, rfl, -⟩ | ⟨rfl, rfl, -⟩ | ⟨rfl, rfl, -⟩) <;>
      exact absurd (corrXok_hb hb) (by decide)
  · intro w r _ hb hrb
    obtain ⟨hw, -, ⟨_, -, hco⟩ | ⟨hr, ⟨-, b1, b2⟩, hn⟩⟩ := rb_addr hs hrb
    · exact hco
    · have := hs r
      obtain ⟨w', hw'⟩ := key w r (corrXok_hb hb) hw hr (by omega)
      exact hn w' hw'
  · rintro a b - (h | h | h | ⟨-, -, ⟨_, -, h⟩ | ⟨hr, hn⟩⟩)
    · exact h.2
    · rcases h with ⟨rfl, rfl, -⟩ | ⟨rfl, rfl, -⟩ | ⟨rfl, rfl, -⟩ <;> decide
    · exact h.elim
    · exact h.elim
    · obtain ⟨w, hw⟩ := hread a hr
      exact absurd hw (hn w)

/-! ## 0d1ae7b8's clauses, over program order

At 0d1ae7b8 the per-byte step `Cand.HsaLocStep` had program order where it now has happens-before:
it is the live `Cand.HsaLocStepPo`, so 0d1ae7b8's `HsaCoLoc` and `AMDConsistent` are
`Cand.HsaCoLocPo` and `Cand.AMDConsistentPo`. The live clauses imply them, and the cross-thread CoRR
`corrX` separates the two. -/

/-- Happens-before in `corrX` starts at the thread 1 and increases the event number. -/
theorem corrX_hb {a b : Fin 5} (h : corrX.HsaHB a b) : 1 ≤ a.val ∧ a.val < b.val :=
  hb_sub_po (X := corrX) (Cand.noBarSync_of_noArrive (by decide))
      (fun a b => 1 ≤ a.val ∧ a.val < b.val)
    (by
      rintro a b (h | ⟨-, -, hrel, -, -, -, -, -, ℓ, h | ⟨w, h, -⟩⟩)
      · rcases h with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ <;> decide
      · rcases h with ⟨rfl, rfl, -⟩ | ⟨rfl, rfl, -⟩
        · exact absurd hrel (by unfold Label.Releasing; decide)
        · decide
      · exact h.elim)
    (fun _ _ _ h1 h2 => ⟨h1.1, lt_trans h1.2 h2.2⟩) h

/-- **The cross-thread CoRR meets 0d1ae7b8's per-byte clause** (`Cand.HsaCoLocPo`,
`coLocPo_of_rank`): along program order, reads-from, coherence and from-reads of one byte the rank
1, 2, 0, 1, 0 of the events 0 to 4 increases (the happens-before step from the load 1 to the load
4, which closes the cycle of `corrX_not_coLoc`, is no step of it). -/
theorem corrX_coLocPo : corrX.HsaCoLocPo :=
  coLocPo_of_rank (by decide) (fun i => match i.val with | 0 => 1 | 1 => 2 | 3 => 1 | _ => 0)
    (by unfold Label.IsWrite Label.IsRead; decide)

/-- **0d1ae7b8's clauses admit the cross-thread CoRR** (`Cand.AMDConsistentPo`, by
`amd_of_old_po`): happens-before starts at the thread 1 and increases the event number
(`corrX_hb`), so it has no cycle and no load reads from a store after it; coherence is empty; the
one store before a load in happens-before at its address, 2, is read by it, 3; and the per-byte
order of program order has no cycle (`corrX_coLocPo`). -/
theorem corrX_amdPo : corrX.AMDConsistentPo := by
  have hs : ∀ a : Fin 5, (corrX.lab a).size = 1 := by decide
  have key : ∀ w r : Fin 5, 1 ≤ w.val ∧ w.val < r.val → (corrX.lab w).IsWrite →
      (corrX.lab r).IsRead → (corrX.lab r).addr = (corrX.lab w).addr →
      corrX.rf w r (corrX.lab w).addr := by
    unfold Label.IsWrite Label.IsRead; decide
  refine amd_of_old_po (old_of_live ⟨corrX_wf, coTotal_of hs (by unfold Label.IsWrite; decide),
      fun _ _ h => h.elim, fun a h => absurd (corrX_hb h).2 (lt_irrefl _), ⟨?_, ?_⟩⟩)
    (coOrder_of_empty fun _ _ h => h) corrX_coLocPo
    (singleCopy_of_size_one corrX_wf (fun _ h => h) hs)
  · rintro r w ℓ h (⟨rfl, rfl, -⟩ | ⟨rfl, rfl, -⟩) <;> exact absurd (corrX_hb h) (by decide)
  · intro w r _ h hrb
    obtain ⟨hw, -, ⟨_, -, hco⟩ | ⟨hr, ⟨-, b1, b2⟩, hn⟩⟩ := rb_addr hs hrb
    · exact hco
    · have := hs r
      exact hn w (key w r (corrX_hb h) hw hr (by omega))

/-- **0d1ae7b8's clauses admit relaxed message passing** (`amd_of_old_po`): `AMD`'s five old
clauses, coherence an order and single-copy atomicity (`mpR_amd`), and its per-byte order of
program order has no cycle (`mpR_coLocPo`). -/
theorem mpR_amdPo : mpR.AMDConsistentPo :=
  amd_of_old_po (old_of_live ⟨mpR_amd.1, mpR_amd.2.1, mpR_amd.2.2.1, mpR_amd.2.2.2.1,
      mpR_amd.2.2.2.2.1⟩)
    mpR_amd.2.2.2.2.2.1 mpR_coLocPo mpR_amd.2.2.2.2.2.2.2

/-- **`corrXok` meets 0d1ae7b8's per-byte clause** (`Cand.HsaCoLoc.coLocPo`): it meets the live
one (`corrXok_amd`). -/
theorem corrXok_coLocPo : corrXok.HsaCoLocPo :=
  Cand.HsaCoLoc.coLocPo corrXok_amd.2.2.2.2.2.2.1

/-- **Message passing through a flag meets 0d1ae7b8's per-byte clause**
(`Cand.HsaCoLoc.coLocPo`): it meets the live one (`mpF_amd`). -/
theorem mpF_coLocPo : mpF.HsaCoLocPo :=
  Cand.HsaCoLoc.coLocPo mpF_amd.2.2.2.2.2.2.1

/-- **0d1ae7b8's clauses admit `corrXok`** (`Cand.AMDConsistent.amdConsistentPo`): `AMD` admits it
(`corrXok_amd`). -/
theorem corrXok_amdPo : corrXok.AMDConsistentPo :=
  Cand.AMDConsistent.amdConsistentPo corrXok_amd

/-- **0d1ae7b8's clauses admit `twoW`** (`Cand.AMDConsistent.amdConsistentPo`): `AMD` admits it
(`twoW_amd`). -/
theorem twoW_amdPo : twoW.AMDConsistentPo :=
  Cand.AMDConsistent.amdConsistentPo twoW_amd

/-- **0d1ae7b8's per-byte clause does not imply the live one**: `corrX` meets `Cand.HsaCoLocPo`
(`corrX_coLocPo`) and not `Cand.HsaCoLoc` (`corrX_not_coLoc`), so the implication
`Cand.HsaCoLoc.coLocPo` does not reverse. -/
theorem coLocPo_not_coLoc : ¬ ∀ X : Cand, X.HsaCoLocPo → X.HsaCoLoc :=
  fun h => corrX_not_coLoc (h corrX corrX_coLocPo)

/-- **0d1ae7b8's clauses do not imply `AMD`'s**: `corrX` meets `Cand.AMDConsistentPo`
(`corrX_amdPo`) and not `Cand.AMDConsistent` (`corrX_not_amd`), so the implication
`Cand.AMDConsistent.amdConsistentPo` does not reverse: the conclusion of the live `amd_of_old`
says more of a candidate than that of 0d1ae7b8's `amd_of_old_po`. -/
theorem amdPo_not_amd : ¬ ∀ X : Cand, X.AMDConsistentPo → X.AMDConsistent :=
  fun h => corrX_not_amd (h corrX corrX_amdPo)

/-! ## e656e2c3's clauses, frozen

`FrozenClauses` is e656e2c3's `Cand.AMDConsistent`, stated with frozen copies of its predicates,
whose inclusion (`oldInclusive`) reads `.cluster` as cluster scope. `OldClauses`, the same five
clauses over 0d1ae7b8's predicates, implies it (`frozen_of_old`); the five over the live predicates
with the three added clauses give `AMD`'s (`amd_of_old`), and `FrozenClauses` with the three does
not (`amd_of_frozen_false`). -/

/-- Message passing across two clusters: the thread 0 of the cluster 0 writes `x` weakly (event 0),
then releases `f` at cluster scope (1); the thread 1 of the cluster 1 acquires `f` at cluster scope
(2), reading the release, then reads `x` weakly from the initial value (3); both on the GPU 0. -/
abbrev mcl : Cand where
  E := Fin 4
  lab i := match i.val with
    | 0 => alab .write .weak .cluster 0 0 0 1
    | 1 => alab .write .release .cluster 0 0 1 1
    | 2 => alab .read .acquire .cluster 1 1 1 1
    | _ => alab .read .weak .cluster 1 1 0 1
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)
  rf w r ℓ := w = 1 ∧ r = 2 ∧ ℓ = 1
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

theorem mcl_wf : mcl.WellFormed :=
  wf_of (by rintro w r ℓ ⟨rfl, rfl, rfl⟩; exact ⟨Or.inl rfl, Or.inl rfl,
      ⟨Or.inr (Or.inl rfl), by decide, by decide⟩, ⟨Or.inl (Or.inl rfl), by decide, by decide⟩⟩)
    (by rintro w w' r ℓ ⟨rfl, -, -⟩ ⟨rfl, -, -⟩; rfl) (fun _ _ h => h.elim) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- No pair of `mcl` synchronizes under e656e2c3's inclusion: the release and the acquire are in
two clusters, and cluster scope includes its own cluster only. -/
theorem mcl_no_oldSSO : ∀ a b : Fin 4, ¬ oldSSO mcl a b := by
  have ha : ∀ a : Fin 4, (mcl.lab a).Releasing → a = 1 := by unfold Label.Releasing; decide
  have hb : ∀ b : Fin 4, (mcl.lab b).Acquiring → b = 2 := by unfold Label.Acquiring; decide
  rintro a b ⟨-, -, hrel, -, -, hacq, -, ⟨hi, -⟩, -⟩
  obtain rfl := ha a hrel
  obtain rfl := hb b hacq
  have hc : (mcl.lab 1).gpu = (mcl.lab 2).gpu ∧ (mcl.lab 1).cluster = (mcl.lab 2).cluster := hi
  exact absurd hc.2 (by decide)

/-- **e656e2c3's clauses admit `mcl`**: without synchronization its happens-before is program
order (`oldHB_po`), and no write precedes a read of its address in program order. -/
theorem mcl_old : FrozenClauses mcl :=
  have hp : ∀ {a b : Fin 4}, oldHB mcl a b → mcl.po a b :=
    fun h => oldHB_po mcl_no_oldSSO (by decide) h
  ⟨mcl_wf, coTotal_of (by decide) (by unfold Label.IsWrite; decide), fun _ _ h => h.elim,
    fun a hb => mcl_wf.2.2.2.2.2.1 a (hp hb),
    ⟨by rintro r w ℓ hb ⟨rfl, rfl, -⟩; exact absurd (hp hb) (by decide),
      fun w r ℓ hb => h3_of mcl_wf (by decide) (by unfold Label.IsWrite Label.IsRead; decide)
        w r ℓ (hp hb)⟩⟩

/-- The cluster-scope release 1 of `mcl` synchronizes with the acquire 2 (`Cand.HsaSSO`, which
reads `.cluster` as agent scope; one GPU). -/
theorem mcl_sso : mcl.HsaSSO (1 : Fin 4) (2 : Fin 4) :=
  ⟨Or.inl rfl, fun h => Sem.noConfusion h, Or.inl rfl, Or.inl rfl, fun h => Sem.noConfusion h,
    Or.inl rfl, ⟨rfl, rfl⟩, ⟨rfl, rfl⟩, 1, Or.inl ⟨rfl, rfl, rfl⟩⟩

/-- **`AMD` refuses `mcl`**: the write 0 happens before the read 3 (program order, `mcl_sso`,
program order), which reads the byte 0 from the initial value (`Cand.HsaLoadValue`). -/
theorem mcl_not_amd : ¬ mcl.AMDConsistent := fun hX =>
  hX.2.2.2.2.1.2 (0 : Fin 4) (3 : Fin 4) 0
    (.head (Or.inl (Or.inl ⟨rfl, rfl⟩)) (.head (Or.inr (Or.inl mcl_sso))
      (.single (Or.inl (Or.inr ⟨rfl, rfl⟩)))))
    ⟨Or.inl rfl, ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
      Or.inr ⟨Or.inl rfl, ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
        fun _ h => absurd h.2.1 (by decide)⟩⟩

/-- Write-write across two clusters: `mcl` with the last event a weak write of the byte 2 by the
thread 1 of the cluster 1 (event 3), before the write 0 in coherence. That coherence edge joins
writes of the disjoint bytes 2 and 0, which `Cand.WellFormed` and `Cand.CoTotal` allow and no
hardware coherence order has (coherence orders the writes of one byte): `mclw` is a counterexample
about the predicates (`amd_of_frozen_false`), not an execution of a GPU. -/
abbrev mclw : Cand where
  E := Fin 4
  lab i := match i.val with
    | 0 => alab .write .weak .cluster 0 0 0 1
    | 1 => alab .write .release .cluster 0 0 1 1
    | 2 => alab .read .acquire .cluster 1 1 1 1
    | _ => alab .write .weak .cluster 1 1 2 1
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3)
  rf w r ℓ := w = 1 ∧ r = 2 ∧ ℓ = 1
  co a b := a = 3 ∧ b = 0
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

theorem mclw_wf : mclw.WellFormed :=
  wf_of (by rintro w r ℓ ⟨rfl, rfl, rfl⟩; exact ⟨Or.inl rfl, Or.inl rfl,
      ⟨Or.inr (Or.inl rfl), by decide, by decide⟩, ⟨Or.inl (Or.inl rfl), by decide, by decide⟩⟩)
    (by rintro w w' r ℓ ⟨rfl, -, -⟩ ⟨rfl, -, -⟩; rfl)
    (by rintro w w' ⟨rfl, rfl⟩; exact ⟨Or.inl rfl, Or.inl rfl⟩) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- No pair of `mclw` synchronizes under e656e2c3's inclusion, as in `mcl`. -/
theorem mclw_no_oldSSO : ∀ a b : Fin 4, ¬ oldSSO mclw a b := by
  have ha : ∀ a : Fin 4, (mclw.lab a).Releasing → a = 1 := by unfold Label.Releasing; decide
  have hb : ∀ b : Fin 4, (mclw.lab b).Acquiring → b = 2 := by unfold Label.Acquiring; decide
  rintro a b ⟨-, -, hrel, -, -, hacq, -, ⟨hi, -⟩, -⟩
  obtain rfl := ha a hrel
  obtain rfl := hb b hacq
  have hc : (mclw.lab 1).gpu = (mclw.lab 2).gpu ∧ (mclw.lab 1).cluster = (mclw.lab 2).cluster :=
    hi
  exact absurd hc.2 (by decide)

/-- **e656e2c3's clauses admit `mclw`**: without synchronization its happens-before is program
order (`oldHB_po`), which does not run from the write 0 to the write 3. -/
theorem mclw_old : FrozenClauses mclw :=
  have hp : ∀ {a b : Fin 4}, oldHB mclw a b → mclw.po a b :=
    fun h => oldHB_po mclw_no_oldSSO (by decide) h
  ⟨mclw_wf, coTotal_of (by decide) (by unfold Label.IsWrite; decide),
    by rintro w w' ⟨rfl, rfl⟩ hb; exact absurd (hp hb) (by decide),
    fun a hb => mclw_wf.2.2.2.2.2.1 a (hp hb),
    ⟨by rintro r w ℓ hb ⟨rfl, rfl, -⟩; exact absurd (hp hb) (by decide),
      fun w r ℓ hb => h3_of mclw_wf (by decide) (by unfold Label.IsWrite Label.IsRead; decide)
        w r ℓ (hp hb)⟩⟩

/-- The cluster-scope release 1 of `mclw` synchronizes with the acquire 2, as in `mcl`. -/
theorem mclw_sso : mclw.HsaSSO (1 : Fin 4) (2 : Fin 4) :=
  ⟨Or.inl rfl, fun h => Sem.noConfusion h, Or.inl rfl, Or.inl rfl, fun h => Sem.noConfusion h,
    Or.inl rfl, ⟨rfl, rfl⟩, ⟨rfl, rfl⟩, 1, Or.inl ⟨rfl, rfl, rfl⟩⟩

/-- Happens-before in `mclw` increases the event number. -/
theorem mclw_hb {a b : Fin 4} (h : mclw.HsaHB a b) : a.val < b.val :=
  hb_sub_po (X := mclw) (Cand.noBarSync_of_noArrive (by decide)) (fun a b => a.val < b.val)
    (by
      rintro a b (h | ⟨-, -, -, -, -, -, -, -, ℓ, ⟨rfl, rfl, -⟩ | ⟨w, ⟨rfl, rfl⟩, h⟩⟩)
      · rcases h with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ <;> decide
      · decide
      · exact absurd h.1 (by decide))
    (fun _ _ _ h1 h2 => lt_trans h1 h2) h

/-- `mclw`'s coherence, one pair, is an order on the writes of each byte. -/
theorem mclw_coOrder : mclw.HsaCoOrder :=
  ⟨by rintro _ w _ ⟨rfl, h⟩; exact absurd h (by decide),
    by rintro _ a b c - - - ⟨rfl, rfl⟩ ⟨h, -⟩; exact absurd h (by decide)⟩

/-- The order of each byte of `mclw` has no cycle: its steps at one address increase the event
number (the coherence pair joins two bytes). -/
theorem mclw_coLoc : mclw.HsaCoLoc :=
  coLoc_of_rank (by decide) (fun a b => a.val < b.val) (fun _ _ h => mclw_hb h) (fun i => i.val)
    (by unfold Label.IsWrite Label.IsRead; decide)

/-- Single-copy atomicity holds of `mclw`, whose events are one byte each. -/
theorem mclw_singleCopy : mclw.HsaSingleCopy :=
  singleCopy_of_size_one mclw_wf (by rintro w ⟨rfl, h⟩; exact absurd h (by decide)) (by decide)

/-- **`AMD` refuses `mclw`**: the write 0 happens before the write 3 (program order, `mclw_sso`,
program order), which is before 0 in coherence (`Cand.HsaHbCo`). -/
theorem mclw_not_amd : ¬ mclw.AMDConsistent := fun hX =>
  hX.2.2.1 (3 : Fin 4) (0 : Fin 4) ⟨rfl, rfl⟩
    (.head (Or.inl (Or.inl ⟨rfl, rfl⟩)) (.head (Or.inr (Or.inl mclw_sso))
      (.single (Or.inl (Or.inr ⟨rfl, rfl⟩)))))

/-- **`AMD`'s clauses do not follow from e656e2c3's five (`FrozenClauses`, over the frozen
predicates) and the three added ones**: `mclw` meets `FrozenClauses`, `Cand.HsaCoOrder`,
`Cand.HsaCoLoc` and `Cand.HsaSingleCopy` and is refused by `AMD`, whose inclusion supplies the
synchronization `mclw_sso`. The witness's coherence edge joins writes of disjoint bytes (`mclw`),
so this is about the predicates, not about a GPU execution. With no synchronization they do follow
(`amd_of_old_noSSO`); the five clauses over the live predicates and the three give `AMD`'s clauses
for every candidate (`amd_of_old`). -/
theorem amd_of_frozen_false :
    ¬ ∀ X : Cand, FrozenClauses X → X.HsaCoOrder → X.HsaCoLoc → X.HsaSingleCopy →
      X.AMDConsistent :=
  fun h => mclw_not_amd (h mclw mclw_old mclw_coOrder mclw_coLoc mclw_singleCopy)

/-- **Without synchronization, `mpR`'s happens-before is e656e2c3's** (`hb_old`). -/
theorem mpR_hb_old {a b : Fin 4} (h : mpR.HsaHB a b) : oldHB mpR a b :=
  hb_old (noSSO (by unfold Label.Releasing; decide)) (Cand.noBarSync_of_noArrive (by decide)) h

/-- **Without synchronization, `sbR`'s happens-before is e656e2c3's** (`hb_old`). -/
theorem sbR_hb_old {a b : Fin 4} (h : sbR.HsaHB a b) : oldHB sbR a b :=
  hb_old (noSSO (by unfold Label.Releasing; decide)) (Cand.noBarSync_of_noArrive (by decide)) h

/-- **`AMD`'s clauses imply e656e2c3's five**, for every candidate: they contain the five live
clauses, which imply the five old ones (`old_of_live`), which imply e656e2c3's (`frozen_of_old`).
The converse fails (`amd_of_frozen_false`). -/
theorem old_of_amd {X : Cand} (h : X.AMDConsistent) : FrozenClauses X :=
  frozen_of_old (old_of_live ⟨h.1, h.2.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2.1⟩)

/-- **`mpR` meets e656e2c3's five clauses** (`old_of_amd` at `mpR_amd`). -/
theorem mpR_old : FrozenClauses mpR := old_of_amd mpR_amd

/-- **`sbR` meets e656e2c3's five clauses** (`old_of_amd` at `sbR_amd`). -/
theorem sbR_old : FrozenClauses sbR := old_of_amd sbR_amd

/-! ## A race of `AMD` that is no HSA-race -/

/-- Two weak one-byte stores of the byte 0 by the threads 0 and 1, the store 0 before 1 in
coherence, with no load. -/
abbrev twoS : Cand where
  E := Fin 2
  lab i := alab .write .weak .cta i.val 0 0 1
  po _ _ := False
  rf _ _ _ := False
  co a b := a = 0 ∧ b = 1
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No event of `twoS` waits for another. -/
theorem twoS_noEdge : ∀ a b : twoS.E, ¬ twoS.PreservedRfBar a b := by
  rintro a b (⟨h, -⟩ | ⟨_, h⟩ | h | h | h)
  · exact h
  · exact h
  · exact Kind.noConfusion h.wait
  · exact h
  · exact h

/-- **Every event of a candidate in which no event waits for another is reached**, for every such
candidate: the singleton of the event is a cut. -/
theorem reached_of_noEdge {X : Cand} (h : ∀ a b, ¬ X.PreservedRfBar a b) (e : X.E) :
    Replay.Reached X.PreservedRfBar e :=
  ⟨{e}, ⟨Set.finite_singleton e, fun a b hab _ => absurd hab (h a b), fun x _ hx => by
    cases hx with
    | single h' => exact h _ _ h'
    | tail _ h' => exact h _ _ h'⟩, Set.mem_singleton e⟩

/-- **`AMD` has a race that HSA §3.12.4 does not count** (HSA-3.12.4-RACE, a reading): `twoS` has
no load, so no undefined load and no HSA-race, and its two unordered weak stores of the byte 0 are a
race of `AMD` (`Contract.Race`) at every launch. -/
theorem twoS_race_noLoad (L : Launch) :
    (∀ e : twoS.E, ¬ (twoS.lab e).IsRead) ∧
      (AMD (prog twoS) (obs _)).Race (⟨twoS, rfl⟩ : (ptxSpace (prog twoS) (obs _)).Exec L) :=
  ⟨by unfold Label.IsRead; decide,
    ⟨(0 : Fin 2), (1 : Fin 2), (0 : ℕ),
      ⟨⟨show (0 : Fin 2) ≠ 1 by decide, ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
        ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩, Or.inl (Or.inl rfl)⟩,
        reached_of_noEdge twoS_noEdge _, reached_of_noEdge twoS_noEdge _⟩,
      noHB (fun _ _ h => h) (fun _ _ _ h => h) _ _, noHB (fun _ _ h => h) (fun _ _ _ h => h) _ _,
      fun h => h.1 rfl⟩⟩

/-! ## Where `AMD` applies

`AMD` applies at a launch where no candidate its clauses admit has a race of `AMD` or an unaligned
atomic access (`AMDWellDefined`, HSA-3.12.5-UB and HSA-3.3.2-ALIGN): a condition the model imposes,
not HSA's definition of a defined execution (`karg_applies`). -/

/-- **No race of `AMD` among strong one-byte system-scope events**, for every candidate: two events
at one byte are at one address, so they access the same bytes, and system scope includes every
thread, so every conflicting pair is exempt (`Cand.HsaExempt`). -/
theorem noRace_of_sys {X : Cand} (hs : ∀ a, (X.lab a).size = 1) (hst : ∀ a, (X.lab a).Strong)
    (hsys : ∀ a, (X.lab a).scope = .sys) : ¬ X.HsaRace := by
  rintro ⟨a, b, ℓ, ⟨⟨-, ⟨-, ha1, ha2⟩, ⟨-, hb1, hb2⟩, -⟩, -, -⟩, -, -, hex⟩
  have hi : ∀ c d, (X.lab c).hsaNorm.Includes (X.lab d).hsaNorm := fun c d => by
    simp [Label.Includes, Label.hsaNorm, hsys c]
  have := hs a
  have := hs b
  exact hex ⟨hst a, hst b, ⟨by omega, (hs a).trans (hs b).symm⟩, hi a b, hi b a⟩

/-- **No unaligned atomic access among one-byte events**, for every candidate: every address is a
multiple of 1. -/
theorem aligned_of_size_one {X : Cand} (hs : ∀ a, (X.lab a).size = 1) : ¬ X.HsaUnaligned :=
  by rintro ⟨e, -, -, -, h⟩; exact h (by rw [hs e, Nat.mod_one])

/-- **`corrX` has no race of `AMD`** (`noRace_of_sys`): its events are strong one-byte
system-scope atomics. -/
theorem corrX_no_race : ¬ corrX.HsaRace :=
  noRace_of_sys (by decide) (by unfold Label.Strong; decide) (by decide)

/-- `twoS` is well formed. -/
theorem twoS_wf : twoS.WellFormed :=
  wf_of (fun _ _ _ h => h.elim) (fun _ _ _ _ h => h.elim)
    (by rintro w w' ⟨rfl, rfl⟩; exact ⟨Or.inl rfl, Or.inl rfl⟩) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- **`twoS` is admitted by `AMD`'s clauses**: it has no program order and no reads-from, and its
coherence, the one pair from the store 0 to the store 1, is total and increases the event
number. -/
theorem twoS_amd : twoS.AMDConsistent :=
  amd_of_noHB twoS_wf (coTotal_of (by decide) (by unfold Label.IsWrite; decide))
    ⟨by rintro _ w _ ⟨rfl, h⟩; exact absurd h (by decide),
      by rintro _ a b c - - - ⟨rfl, rfl⟩ ⟨h, -⟩; exact absurd h (by decide)⟩
    (coLoc_of_rank (by decide) (fun _ _ => False)
      (fun a b h => noHB (fun _ _ h => h) (fun _ _ _ h => h) a b h) (fun i => i.val)
      (by unfold Label.IsWrite Label.IsRead; decide))
    (fun _ _ h => h) (fun _ _ _ h => h)

/-- **`AMD` does not apply at any launch of `prog twoS`**: its one candidate is admitted by
`AMD`'s clauses (`twoS_amd`) and has a race of `AMD` (`twoS_race_noLoad`). -/
theorem twoS_not_applies (L : Launch) : ¬ (AMD (prog twoS) (obs _)).Applies L := fun h =>
  (AMD.applies_iff.1 h ⟨twoS, rfl⟩ twoS_amd).1 (twoS_race_noLoad L).2

/-- **`AMD`'s applicability premise is no consequence of `True`**: at every launch, it fails for
some program (`prog twoS`, `twoS_not_applies`), so `True.intro` does not discharge it. -/
theorem applies_not_trivial (L : Launch) :
    ¬ ∀ (P : Prog) (O : SpaceObs P), (AMD P O).Applies L :=
  fun h => twoS_not_applies L (h _ _)

/-- **`twoW` has no race of `AMD`**: no two of its events share a byte (`twoW_disjoint`). -/
theorem twoW_no_race : ¬ twoW.HsaRace :=
  by rintro ⟨a, b, ℓ, ⟨⟨hne, ha, hb, -⟩, -⟩, -⟩; exact hne (twoW_disjoint a b ℓ ha hb)

/-- **`AMD` applies at every launch of `twoWProg`**, for all observations: its one candidate,
`twoW`, has no race of `AMD` (`twoW_no_race`) and its events are one byte each. -/
theorem twoWProg_applies (O : SpaceObs twoWProg) (L : Launch) : (AMD twoWProg O).Applies L :=
  AMD.applies_iff.2 fun X _ => by
    obtain ⟨Y, hY⟩ := X
    change Y = twoW at hY
    subst hY
    exact ⟨twoW_no_race, aligned_of_size_one fun _ => rfl⟩

/-- **`AMD` applies at every launch of `prog corrXok`**: its one candidate has no race of `AMD`
(`noRace_of_sys`) and its events are one byte each. -/
theorem corrXok_applies (L : Launch) : (AMD (prog corrXok) (obs _)).Applies L :=
  fun Y (hY : Y = corrXok) _ => by
    subst hY
    exact ⟨noRace_of_sys (by decide) (by unfold Label.Strong; decide) (by decide),
      aligned_of_size_one (by decide)⟩

/-- **`AMD` applies at every launch of `prog corrX`, vacuously**: the program's one candidate, the
cross-thread CoRR `corrX`, is refused by `AMD`'s clauses (`corrX_not_amd`), and `AMDWellDefined`
asks only of the candidates the program supplies that the clauses admit; the proof uses that
refusal and nothing else. So `Applies` is a statement about the candidates `P.cands` lists, which
are given, not generated from a program semantics: it does not say that an input HSA calls
undefined is voided. -/
theorem corrX_applies_vacuous (L : Launch) : (AMD (prog corrX) (obs _)).Applies L :=
  fun Y (hY : Y = corrX) hc => by
    subst hY
    exact absurd hc corrX_not_amd

/-- A store and a load of disjoint bytes: the thread 0 stores the byte 1 (event 0) and the thread 1
loads the byte 0 (event 1), both weak and at work-group scope, with empty relations. The model has
no notion of kernel arguments, of their backing memory or of a dispatch, so this is how it sees an
update of one kernel argument before the dispatch completes and a load of another, the load that
HSA §3.3.3.1 makes undefined. -/
abbrev karg : Cand where
  E := Fin 2
  lab i := alab (if i.val = 0 then .write else .read) .weak .cta i.val 0 (1 - i.val) 1
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- The two events of `karg` access disjoint bytes: an event accesses one byte, `1 - i` for the
event `i`. -/
theorem karg_disjoint : ∀ (a b : Fin 2) (ℓ : ℕ), (karg.lab a).Byte ℓ → (karg.lab b).Byte ℓ → a = b := by
  rintro a b ℓ ⟨-, h₁, h₂⟩ ⟨-, h₃, h₄⟩
  apply Fin.ext
  change 1 - a.val ≤ ℓ at h₁
  change ℓ < 1 - a.val + 1 at h₂
  change 1 - b.val ≤ ℓ at h₃
  change ℓ < 1 - b.val + 1 at h₄
  have := a.isLt
  have := b.isLt
  omega

/-- **`karg` has no race of `AMD`**: a race needs two events that access one byte
(`karg_disjoint`). -/
theorem karg_no_race : ¬ karg.HsaRace := by
  rintro ⟨a, b, ℓ, ⟨⟨hne, ha, hb, -⟩, -⟩, -⟩
  exact hne (karg_disjoint a b ℓ ha hb)

/-- **`karg` is admitted by `AMD`'s clauses**: it has no program order, reads-from or coherence, so no
happens-before (`noHB`), and its events access disjoint bytes (`karg_disjoint`). -/
theorem karg_amd : karg.AMDConsistent :=
  amd_of_noHB
    (wf_of (fun _ _ _ h => h.elim) (fun _ _ _ _ h => h.elim) (fun _ _ h => h.elim)
      (fun _ _ h => h) (by decide) (by decide) (by decide) (by decide))
    (coTotal_of (fun _ => rfl) (by unfold Label.IsWrite; decide))
    (coOrder_of_disjoint karg_disjoint fun _ h => h)
    (coLoc_of_disjoint karg_disjoint (fun a => noHB (fun _ _ h => h) (fun _ _ _ h => h) a a)
      (fun _ _ h => h) fun _ h => h)
    (fun _ _ h => h) (fun _ _ _ h => h)

/-- **`AMD` applies at every launch of `prog karg`**, whose one candidate `AMD`'s clauses admit
(`karg_amd`): it has no race of `AMD` (`karg_no_race`) and no unaligned atomic access (its accesses are
one byte each, `aligned_of_size_one`). Read as an update of one kernel argument before the dispatch
completes and a load of another, its load is undefined in HSA (§3.3.3.1), an HSA-race, and makes
the execution undefined if its result is used as an address or a condition (§3.12.5), while `AMD`
applies and finds no race: HSA-3.12.4-RACE and HSA-3.12.5-UB are readings, not `stricter`. -/
theorem karg_applies (L : Launch) : (AMD (prog karg) (obs _)).Applies L :=
  fun Y (hY : Y = karg) _ => by
    subst hY
    exact ⟨karg_no_race, aligned_of_size_one fun _ => rfl⟩

/-- The release 1 of `mpF` synchronizes with the acquire 2. -/
theorem mpF_sso : mpF.HsaSSO (1 : Fin 4) (2 : Fin 4) :=
  ⟨Or.inl rfl, fun h => Sem.noConfusion h, Or.inl rfl, Or.inl rfl, fun h => Sem.noConfusion h,
    Or.inl rfl, ⟨rfl, rfl⟩, ⟨trivial, trivial⟩, 1, Or.inl (Or.inl ⟨rfl, rfl, rfl⟩)⟩

/-- The weak write 0 of `mpF` happens before the weak read 3: program order, the synchronization
`mpF_sso`, program order. -/
theorem mpF_hb03 : mpF.HsaHB (0 : Fin 4) (3 : Fin 4) :=
  .head (Or.inl (Or.inl ⟨rfl, rfl⟩)) (.head (Or.inr (Or.inl mpF_sso))
    (.single (Or.inl (Or.inr ⟨rfl, rfl⟩))))

/-- **`mpF` has no race of `AMD`**: two distinct events at one byte are the weak write 0 and the
weak read 3 of `x`, ordered by happens-before (`mpF_hb03`), or the release 1 and the acquire 2 of
`f`, ordered by the synchronization `mpF_sso`. -/
theorem mpF_no_race : ¬ mpF.HsaRace := by
  have hs : ∀ a : Fin 4, (mpF.lab a).size = 1 := by decide
  have key : ∀ a b : Fin 4, a ≠ b → (mpF.lab a).addr = (mpF.lab b).addr →
      (a = 0 ∧ b = 3) ∨ (a = 3 ∧ b = 0) ∨ (a = 1 ∧ b = 2) ∨ (a = 2 ∧ b = 1) := by decide
  rintro ⟨a, b, ℓ, ⟨⟨hne, ⟨-, a1, a2⟩, ⟨-, b1, b2⟩, -⟩, -, -⟩, hab, hba, -⟩
  have := hs a
  have := hs b
  rcases key a b hne (by omega) with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
  · exact hab mpF_hb03
  · exact hba mpF_hb03
  · exact hab (.single (Or.inr (Or.inl mpF_sso)))
  · exact hba (.single (Or.inr (Or.inl mpF_sso)))

/-- **`AMD` applies at every launch of `prog mpF`**: its one candidate has no race of `AMD`
(`mpF_no_race`) and its events are one byte each, so no atomic access is unaligned. With
`mpF_amd`, `mpF` has both verdicts: admitted, and its input applies. -/
theorem mpF_applies (L : Launch) : (AMD (prog mpF) (obs _)).Applies L :=
  fun Y (hY : Y = mpF) _ => by
    subst hY
    exact ⟨mpF_no_race, aligned_of_size_one (by decide)⟩

/-- **No execution of `twoWProg` has a race of `AMD`**, in the raw model or under hardware
admission, at every launch, observations and numeric interpretation
(`AMD.not_race_of_applies`). -/
theorem twoWProg_no_race (O : SpaceObs twoWProg) (N : NumRules) (L : Launch) :
    (∀ X ∈ (Ax (AMD twoWProg O) N).execs L, ¬ (AMD twoWProg O).Race X) ∧
      ∀ X ∈ (Hw (AMD twoWProg O) N).execs L, ¬ (AMD twoWProg O).Race X :=
  AMD.not_race_of_applies (twoWProg_applies O L)

/-- **No execution of `prog corrXok` has a race of `AMD`**, in the raw model or under hardware
admission, at every launch and numeric interpretation (`AMD.not_race_of_applies`). -/
theorem corrXok_no_race (N : NumRules) (L : Launch) :
    (∀ X ∈ (Ax (AMD (prog corrXok) (obs _)) N).execs L,
        ¬ (AMD (prog corrXok) (obs _)).Race X) ∧
      ∀ X ∈ (Hw (AMD (prog corrXok) (obs _)) N).execs L, ¬ (AMD (prog corrXok) (obs _)).Race X :=
  AMD.not_race_of_applies (corrXok_applies L)

/--
info: footprint of GPUCore.AMD.applies_iff: 16 clauses
  GPUCore.AMDWellDefined: HSA-3.12.5-UB (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.AMDConsistent: AMDGPU-MM-BASIS, R-AMD-CAND, HSA-3.7-COHERENT (mem), tiers {stated, reading}, status {active}
  GPUCore.PTX.Cand.BarSW: R-BAR-PHASE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.HsaBarSync: AMDGPU-BAR-SW, R-AMD-BAR-PART (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.HsaCoLoc: R-AMD-CO-LOC (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.HsaCoOrder: HSA-3.7-CO-ORDER (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaExempt: HSA-3.12.2-CONFLICT (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaHB: HSA-3.11-HB (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaHbAcyclic: HSA-3.11-ACYCLIC (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaHbCo: HSA-3.12.1-HB-CO (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaLoadValue: R-AMD-LOAD-VALUE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.HsaRace: HSA-3.12.4-RACE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.HsaSSO: HSA-3.9.1-SSO, R-AMD-CAND (mem), tiers {stated, reading}, status {active}
  GPUCore.PTX.Cand.HsaSingleCopy: HSA-3.3.2-SCA (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaUnaligned: HSA-3.3.2-ALIGN (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.ReadsInit: R-INIT-WRITE (mem), tiers {reading}, status {active}
-/
#guard_msgs in
#footprint GPUCore.AMD.applies_iff

/--
info: footprint of GPUCore.AMD.not_race_of_applies: 16 clauses
  GPUCore.AMDWellDefined: HSA-3.12.5-UB (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.AMDConsistent: AMDGPU-MM-BASIS, R-AMD-CAND, HSA-3.7-COHERENT (mem), tiers {stated, reading}, status {active}
  GPUCore.PTX.Cand.BarSW: R-BAR-PHASE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.HsaBarSync: AMDGPU-BAR-SW, R-AMD-BAR-PART (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.HsaCoLoc: R-AMD-CO-LOC (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.HsaCoOrder: HSA-3.7-CO-ORDER (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaExempt: HSA-3.12.2-CONFLICT (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaHB: HSA-3.11-HB (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaHbAcyclic: HSA-3.11-ACYCLIC (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaHbCo: HSA-3.12.1-HB-CO (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaLoadValue: R-AMD-LOAD-VALUE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.HsaRace: HSA-3.12.4-RACE (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.HsaSSO: HSA-3.9.1-SSO, R-AMD-CAND (mem), tiers {stated, reading}, status {active}
  GPUCore.PTX.Cand.HsaSingleCopy: HSA-3.3.2-SCA (mem), tiers {stated}, status {active}
  GPUCore.PTX.Cand.HsaUnaligned: HSA-3.3.2-ALIGN (mem), tiers {reading}, status {active}
  GPUCore.PTX.Cand.ReadsInit: R-INIT-WRITE (mem), tiers {reading}, status {active}
-/
#guard_msgs in
#footprint GPUCore.AMD.not_race_of_applies

/-- An unaligned atomic load: one strong four-byte relaxed system-scope load of the bytes 1 to 4
(the address 1, not a multiple of 4) by the thread 0. -/
abbrev unal : Cand where
  E := Fin 1
  lab _ := alab .read .relaxed .sys 0 0 1 4
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `unal` is well formed. -/
theorem unal_wf : unal.WellFormed :=
  wf_of (fun _ _ _ h => h.elim) (fun _ _ _ _ h => h.elim) (fun _ _ h => h.elim) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- **`unal` is admitted by `AMD`'s clauses**: it is one load, with no program order, reads-from
or coherence. -/
theorem unal_amd : unal.AMDConsistent :=
  amd_of_noHB unal_wf (coTotal_of' (by unfold Label.IsWrite; decide))
    (coOrder_of_empty fun _ _ h => h)
    (coLoc_of_disjoint (fun a b _ _ _ => Subsingleton.elim (α := Fin 1) a b)
      (fun a => noHB (fun _ _ h => h) (fun _ _ _ h => h) a a) (fun _ _ h => h) fun _ h => h)
    (fun _ _ h => h) (fun _ _ _ h => h)

/-- No event of `unal` waits for another. -/
theorem unal_noEdge : ∀ a b : unal.E, ¬ unal.PreservedRfBar a b := by
  rintro a b (⟨h, -⟩ | ⟨_, h⟩ | h | h | h)
  · exact h
  · exact h
  · exact Kind.noConfusion h.wait
  · exact h
  · exact h

/-- **`unal` has no race of `AMD`**: a race needs two events. -/
theorem unal_no_race : ¬ unal.HsaRace :=
  by rintro ⟨a, b, -, ⟨⟨hne, -⟩, -⟩, -⟩; exact hne (Subsingleton.elim (α := Fin 1) a b)

/-- **`unal` has an unaligned atomic access** (`Cand.HsaUnaligned`): its load is reached
(`reached_of_noEdge`), strong, and at the address 1, not a multiple of its size 4. -/
theorem unal_unaligned : unal.HsaUnaligned :=
  ⟨0, reached_of_noEdge unal_noEdge 0, Or.inl (Or.inl rfl), fun h => Sem.noConfusion h,
    by decide⟩

/-- **`AMD` does not apply at any launch of `prog unal`** (HSA-3.3.2-ALIGN): its one candidate is
admitted by `AMD`'s clauses (`unal_amd`) and has an unaligned atomic access (`unal_unaligned`),
though no race (`unal_no_race`). -/
theorem unal_not_applies (L : Launch) : ¬ (AMD (prog unal) (obs _)).Applies L :=
  fun h => (h unal rfl unal_amd).2 unal_unaligned

/-- **Every event of `unal` is reached** (`Cand.AllReached`): no event waits for another
(`unal_noEdge`). -/
theorem unal_allReached : unal.AllReached := reached_of_noEdge unal_noEdge

/-- **Every event of `twoS` is reached** (`Cand.AllReached`): no event waits for another
(`twoS_noEdge`). -/
theorem twoS_allReached : twoS.AllReached := reached_of_noEdge twoS_noEdge

/-- **`unal`'s unaligned atomic accesses are its strong misaligned accesses**
(`Cand.HsaUnaligned.iff_of_allReached` at `unal_allReached`). -/
theorem unal_unaligned_iff : unal.HsaUnaligned ↔
    ∃ e, (unal.lab e).IsMem ∧ (unal.lab e).Strong ∧ (unal.lab e).addr % (unal.lab e).size ≠ 0 :=
  Cand.HsaUnaligned.iff_of_allReached unal_allReached

/-- **`twoS`'s unaligned atomic accesses are its strong misaligned accesses**
(`Cand.HsaUnaligned.iff_of_allReached` at `twoS_allReached`): there are none, its stores being
weak. -/
theorem twoS_unaligned_iff : twoS.HsaUnaligned ↔
    ∃ e, (twoS.lab e).IsMem ∧ (twoS.lab e).Strong ∧ (twoS.lab e).addr % (twoS.lab e).size ≠ 0 :=
  Cand.HsaUnaligned.iff_of_allReached twoS_allReached

/-- `unal`'s load depending on itself: one strong four-byte relaxed system-scope load of the bytes
1 to 4 (the address 1, not a multiple of 4) by the thread 0, with a dependency of the load on
itself. -/
abbrev unalDep : Cand where
  E := Fin 1
  lab _ := alab .read .relaxed .sys 0 0 1 4
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := True
  sdep _ _ := False

/-- **`unalDep` is admitted by `AMD`'s clauses**: it is one load, with no program order,
reads-from or coherence; the dependency is no clause's. -/
theorem unalDep_amd : unalDep.AMDConsistent :=
  amd_of_noHB
    (wf_of (fun _ _ _ h => h.elim) (fun _ _ _ _ h => h.elim) (fun _ _ h => h.elim) (fun _ _ h => h)
      (by decide) (by decide) (by decide) (by decide))
    (coTotal_of' (by unfold Label.IsWrite; decide)) (coOrder_of_empty fun _ _ h => h)
    (coLoc_of_disjoint (fun a b _ _ _ => Subsingleton.elim (α := Fin 1) a b)
      (fun a => noHB (fun _ _ h => h) (fun _ _ _ h => h) a a) (fun _ _ h => h) fun _ h => h)
    (fun _ _ h => h) (fun _ _ _ h => h)

/-- **`unalDep`'s load is not reached**: its dependency on itself is an edge of
`Cand.PreservedRfBar` from the load to itself, a cycle. -/
theorem unalDep_not_reached (e : unalDep.E) : ¬ Replay.Reached unalDep.PreservedRfBar e :=
  Replay.not_reached_of_cycle (.single (Or.inr (Or.inr (Or.inr (Or.inl trivial)))))

/-- **Not every event of `unalDep` is reached** (`Cand.AllReached` fails): its load is not
(`unalDep_not_reached`). -/
theorem unalDep_not_allReached : ¬ unalDep.AllReached := fun h => unalDep_not_reached 0 (h 0)

/-- **`unalDep`'s load is a strong misaligned access**: strong, at the address 1, not a multiple of
its size 4. -/
theorem unalDep_misaligned : (unalDep.lab 0).IsMem ∧ (unalDep.lab 0).Strong ∧
    (unalDep.lab 0).addr % (unalDep.lab 0).size ≠ 0 :=
  ⟨Or.inl (Or.inl rfl), fun h => Sem.noConfusion h, by decide⟩

/-- **`unalDep` has no unaligned atomic access of the model** (`Cand.HsaUnaligned` counts reached
events, and its one event is not reached, `unalDep_not_reached`). -/
theorem unalDep_not_unaligned : ¬ unalDep.HsaUnaligned :=
  fun ⟨e, hr, _⟩ => unalDep_not_reached e hr

/-- **`AMD` applies at every launch of `prog unalDep`**, though its load is a strong misaligned
access (`unalDep_misaligned`): its one candidate is admitted (`unalDep_amd`), has no race of `AMD`
(a race needs two events) and no unaligned atomic access of the model (`unalDep_not_unaligned`).
So HSA-3.3.2-ALIGN's stricter direction needs its domain, `Cand.AllReached`
(`unalDep_not_allReached`). -/
theorem unalDep_applies (L : Launch) : (AMD (prog unalDep) (obs _)).Applies L :=
  fun Y (hY : Y = unalDep) _ => by
    subst hY
    exact ⟨by rintro ⟨a, b, -, ⟨⟨hne, -⟩, -⟩, -⟩; exact hne (Subsingleton.elim (α := Fin 1) a b),
      unalDep_not_unaligned⟩

/-! HSA-3.3.2-ALIGN's value names the domain of its direction: the entry is a reading (`dir`) of
the one §3.3.2 quote, and its gloss states the direction as stricter on the candidates whose events
are all reached (`Cand.AllReached`), the domain that `unalDep` is outside. -/

example : Registry.hsa_align.dir = "reading" := rfl
example : (match Registry.hsa_align.ev with | .reading [q] _ => q.sec | _ => "") = "3.3.2" := rfl
example : ∃ q, Registry.hsa_align.ev = .reading [q]
    "Stricter on the candidates whose events are all reached (Cand.AllReached), among those the program supplies that satisfy the clauses: there an unaligned atomic access (Cand.HsaUnaligned) is exactly a strong access at an address that is not a multiple of its size (Cand.HsaUnaligned.iff_of_allReached), and the model does not apply at a launch where such a candidate has one (AMDWellDefined), so it voids the whole input where HSA makes the one operation undefined; off that domain no direction is stated: the clause counts reached events only, so a candidate whose one unaligned atomic load waits for itself satisfies the clauses, has no unaligned access, and the model applies to it" :=
  ⟨_, rfl⟩

/-- One store and no load: one weak one-byte store of the byte 0 by the thread 0, as the model
sees an access of an address that another agent owns (HSA §3.3.5), the model having no ownership. -/
abbrev loneStore : Cand where
  E := Fin 1
  lab _ := alab .write .weak .cta 0 0 0 1
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **`loneStore` has no load.** -/
theorem loneStore_no_load : ∀ e : loneStore.E, ¬ (loneStore.lab e).IsRead := by
  unfold Label.IsRead; decide

/-- **`loneStore` is admitted by `AMD`'s clauses**: it is one store, with no program order,
reads-from or coherence. -/
theorem loneStore_amd : loneStore.AMDConsistent :=
  amd_of_noHB
    (wf_of (fun _ _ _ h => h.elim) (fun _ _ _ _ h => h.elim) (fun _ _ h => h.elim) (fun _ _ h => h)
      (by decide) (by decide) (by decide) (by decide))
    (coTotal_of' fun w w' hne => absurd (Subsingleton.elim (α := Fin 1) w w') hne)
    (coOrder_of_empty fun _ _ h => h)
    (coLoc_of_disjoint (fun a b _ _ _ => Subsingleton.elim (α := Fin 1) a b)
      (fun a => noHB (fun _ _ h => h) (fun _ _ _ h => h) a a) (fun _ _ h => h) fun _ h => h)
    (fun _ _ h => h) (fun _ _ _ h => h)

/-- **`AMD` applies at every launch of `prog loneStore`** (HSA-3.12.5-UB, a reading): its one
candidate, a store with no load (`loneStore_no_load`), is admitted (`loneStore_amd`), with no race
(a race needs two events) and no unaligned atomic access (one byte). HSA §3.3.5 makes the program
undefined when the store's address is owned by another agent, and the model has no ownership. -/
theorem loneStore_applies (L : Launch) : (AMD (prog loneStore) (obs _)).Applies L :=
  fun Y (hY : Y = loneStore) _ => by
    subst hY
    exact ⟨by rintro ⟨a, b, -, ⟨⟨hne, -⟩, -⟩, -⟩; exact hne (Subsingleton.elim (α := Fin 1) a b),
      aligned_of_size_one fun _ => rfl⟩

/-! ## The shared meaning of `noReadStale` and a law-parametric theorem at `AMD` and `PTX95`

`StaleSound C` says what `noReadStale` means for a contract over `ptxSpace` (a read ordered after
a write by `C.ord` does not read that write's byte from before it in coherence); `AMD` and `PTX95`
are its instances, from their meanings of the law. `staged_noReadStale` derives, for every contract
with D1's laws and `StaleSound` and every certificate with one-step witnesses, that the second event
of each checked pair does not read the pair's location from before the first; it is instantiated
at `AMD` on `seq3`, `fresh` and `mpF` and at `PTX95` on `seq3` and `fresh`. At `AMD`, whose order
is transitive (`Cand.HsaHB.of_transGen`), the one-step condition is dropped
(`amd_staged_noReadStale`, at `fresh` and at `mpF` with a three-step witness, `mp3Staged`). At
`PTX95` it is kept: causality order, and `PTX95`'s order among reached events, are not transitive
(`seq3_cause_not_trans` and `seq3_rcause_not_trans`, in GPUCoreTest/Portability.lean, at `seq3`),
so the condition cannot be dropped by transitivity. That witness's events are writes and its ends
share no byte, so it does not show that a no-stale theorem for a write and a read of one byte needs
one-step witnesses. -/

/-- **The shared meaning of `noReadStale`** for a contract `C` over `ptxSpace P O` with the
vocabulary `PTXVocab`: on every execution `X` that keeps `C`'s `noReadStale`, for every location
`ℓ` and events `w` and `r` with `w` before `r` in `C.ord X ℓ`, `r` does not read the byte `ℓ` of `w`
from before `w` in coherence (`PTX.Cand.ReadsBefore`). `C.Holds` may give the law any meaning; this
class ties it to the reads of the candidate, as `LawSound` ties `ordAcyclic` to `C.ord`. -/
class StaleSound {P : Prog} {O : SpaceObs P} (C : Contract (ptxSpace P O) PTXVocab) : Prop where
  /-- On an execution that keeps `noReadStale`, a read after a write in `C.ord` at `ℓ` does not
  read `ℓ` from before the write in coherence. -/
  stale : ∀ {L} (X : (ptxSpace P O).Exec L), C.Holds .noReadStale X →
    ∀ ℓ w r, C.ord X ℓ w r → ¬ X.1.ReadsBefore r w ℓ

/-- **`AMD`'s `noReadStale` has the shared meaning**, for every program and observations: `AMD`'s
law is that a read after a write in happens-before, `AMD`'s order, does not read from before the
write (`Cand.amdHolds`). -/
instance amd_staleSound {P : Prog} {O : SpaceObs P} : StaleSound (AMD P O) :=
  ⟨fun _ h ℓ w r hwr => h w r ℓ hwr⟩

/-- **`PTX95`'s `noReadStale` has the shared meaning**, for every program, observations and
option: `PTX95`'s law is over causality order (`Cand.holds`), and its order, causality order among
reached events, lies in it (`Cand.RCause.cause`). -/
instance ptx95_staleSound {P : Prog} {O : SpaceObs P} {o : PTXOptions} :
    StaleSound (PTX95 P O o) :=
  ⟨fun _ h ℓ w r hwr => h w r ℓ hwr.cause⟩

/-- **A checked certificate with one-step witnesses forbids stale reads at its pairs**, for every
contract `C` over `ptxSpace P O` with the vocabulary `PTXVocab`, certificate, meaning of steps,
raw-consistent execution and ends of the pairs: when `C` provides D1's laws at the endpoint rules
that `c` uses and the edge laws of its edge steps, `C`'s `noReadStale` has the shared meaning
(`StaleSound`), every witness of `c` is one step (`OrderCert.Direct`) and `c`'s check passes on
`X`, the second event of each pair does not read the pair's location from before the first event
in coherence (`PTX.Cand.ReadsBefore`). At `PTX95` the one-step condition cannot be dropped by the
transitivity of the order, which fails (`seq3_cause_not_trans`, `seq3_rcause_not_trans`); that
witness's events are writes and its ends share no byte, so it does not show that the condition is
needed for a write and a read of one byte. At `AMD` it is not needed (`amd_staged_noReadStale`). -/
theorem staged_noReadStale {P : Prog} {O : SpaceObs P} {C : Contract (ptxSpace P O) PTXVocab}
    [StaleSound C] {Pair : Type} (c : StagedCert PTXVocab Pair) (M : StepMeaning C)
    [h : D1Laws C c.order.endpoints]
    (he : ∀ p k, OrderStep.edge k ∈ c.order.witness p → Provides C (.edge k))
    (hd : c.order.Direct) {L : Launch} (X : (ptxSpace P O).Exec L) (hX : C.Consistent X)
    (ends : Pair → ℕ × X.1.E × X.1.E) (ho : c.Check M X ends) (p : Pair) :
    ¬ X.1.ReadsBefore (ends p).2.2 (ends p).2.1 (ends p).1 := by
  obtain ⟨s, hs⟩ := hd p
  have hl := (StagedCert.laws c (h := h) he X hX).1 p s
    (by rw [hs]; exact List.mem_singleton_self s)
  have hpath : OrderStep.Path (fun s => M.rel X s (ends p).1) (c.order.witness p) (ends p).2.1
      (ends p).2.2 := ho p
  rw [hs] at hpath
  cases hpath with
  | cons hr hn =>
    cases hn
    exact StaleSound.stale X (h.rs.holds X hX) _ _ _ (M.sound X s hl _ _ _ hr)

/-- **`staged_noReadStale` at `AMD` on `seq3`**: `genStaged`'s check passes on the candidate of
`seq3` for its events 0 and 1 at the byte 2 (program order is happens-before), so the event 1
does not read the byte 2 from before the event 0. -/
theorem seq3_noReadStale_amd (L : Launch) :
    ¬ (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L).1.ReadsBefore
      (1 : Fin 3) (0 : Fin 3) 2 :=
  have : D1Laws (AMD (prog seq3.toCand) (obs _)) genStaged.order.endpoints := AMD.d1Laws _
  staged_noReadStale genStaged (AMD.hbMeaning (prog seq3.toCand) (obs _))
    (fun _ _ h => by simp [genStaged] at h) (fun _ => ⟨_, rfl⟩)
    (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) seq3_amd
    (fun _ => ((2 : ℕ), (0 : Fin 3), (1 : Fin 3)))
    (fun _ => .cons (b := (1 : Fin 3))
      (.single (Or.inl ⟨(by decide : (0 : Fin 3) < 1), rfl⟩)) (.nil _))
    ()

/-- **`fresh`'s candidate is SC-consistent** (`Interleaving.scConsistent_iff`): it has no
dependency. -/
theorem fresh_sc : fresh.toCand.SCConsistent :=
  (Interleaving.scConsistent_iff fresh_valid).2 ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩

/-- **`fresh`'s candidate is admitted by `AMD`'s clauses** (`Cand.SCConsistent.amdConsistent` at
`fresh_sc`). -/
theorem fresh_amd : fresh.toCand.AMDConsistent :=
  fresh_sc.amdConsistent

/-- **`staged_noReadStale` at `AMD` on `fresh`**: `genStaged`'s check passes on the candidate of
`fresh` for its write and read at the byte 0 (program order is happens-before), so the read does
not read the byte 0 from before the write. `fresh_noReadStale_amd'` restates it as a one-line
corollary. -/
theorem fresh_noReadStale_amd (L : Launch) :
    ¬ (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L).1.ReadsBefore
      (1 : Fin 2) (0 : Fin 2) 0 :=
  have : D1Laws (AMD (prog fresh.toCand) (obs _)) genStaged.order.endpoints := AMD.d1Laws _
  staged_noReadStale genStaged (AMD.hbMeaning (prog fresh.toCand) (obs _))
    (fun _ _ h => by simp [genStaged] at h) (fun _ => ⟨_, rfl⟩)
    (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) fresh_amd
    (fun _ => ((0 : ℕ), (0 : Fin 2), (1 : Fin 2)))
    (fun _ => .cons (b := (1 : Fin 2))
      (.single (Or.inl ⟨(by decide : (0 : Fin 2) < 1), rfl⟩)) (.nil _))
    ()

/-- **`staged_noReadStale` at `AMD` on `mpF`, message passing across threads**: `genStaged`'s
check passes on `mpF` for its weak write 0 and weak read 3 of the byte 0, whose happens-before is
derived from the candidate (program order, the synchronization `mpF_sso`, program order:
`mpF_hb03`), so the read does not read the byte 0 from before the write. This theorem carries the
proof of the proposition; `mpF_noReadStale_amd3` (below) and GPUCoreTest/Portability.lean's
`mpF_noReadStale_of_mpN` restate it as one-line corollaries. The check alone, at every launch, is
Portability.lean's `mpF_genStaged_check_amd`. -/
theorem mpF_noReadStale_amd (L : Launch) :
    ¬ (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L).1.ReadsBefore
      (3 : Fin 4) (0 : Fin 4) 0 :=
  have : D1Laws (AMD (prog mpF) (obs _)) genStaged.order.endpoints := AMD.d1Laws _
  staged_noReadStale genStaged (AMD.hbMeaning (prog mpF) (obs _))
    (fun _ _ h => by simp [genStaged] at h) (fun _ => ⟨_, rfl⟩)
    (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L) mpF_amd
    (fun _ => ((0 : ℕ), (0 : Fin 4), (3 : Fin 4)))
    (fun _ => .cons (b := (3 : Fin 4)) mpF_hb03 (.nil _))
    ()

/-- **`staged_noReadStale` at `PTX95` on `seq3`, under every option `o`**: D1's laws at
`genStaged`'s endpoints (`PTX95.d1Laws`, `seq3`'s candidate being that of a valid interleaving),
the consistency of `seq3`'s candidate (`tsc_ptx95 o`, from its race freedom), `genStaged`'s check
through `PTX95.stepMeaning … o` for its events 0 and 1 at the byte 2 (the one-step witness:
reached events, program order, the generic endpoint rule; as in `genStaged_ord_seq3`), and from
them by `staged_noReadStale` the conclusion that the event 1 does not read the byte 2 from before
the event 0. `seq3_noReadStale_ptx95` is its conclusion at `PTXOptions.bot .generic .rfFr`. -/
theorem seq3_staged_ptx95 (o : PTXOptions) (L : Launch) :
    D1Laws (PTX95 (prog seq3.toCand) (obs _) o) genStaged.order.endpoints ∧
      (PTX95 (prog seq3.toCand) (obs _) o).Consistent
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L) ∧
      genStaged.Check (PTX95.stepMeaning (prog seq3.toCand) (obs _) o)
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L)
        (fun _ => ((2 : ℕ), (0 : Fin 3), (1 : Fin 3))) ∧
      ¬ (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L).1.ReadsBefore
        (1 : Fin 3) (0 : Fin 3) 2 :=
  have h : D1Laws (PTX95 (prog seq3.toCand) (obs _) o) genStaged.order.endpoints :=
    PTX95.d1Laws _ fun _ _ h => ⟨seq3, seq3_valid, h⟩
  have hX := tsc_ptx95 o seq3_valid (seq3_raceFree _ _)
  have ho : genStaged.Check (PTX95.stepMeaning (prog seq3.toCand) (obs _) o)
      (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L)
      (fun _ => ((2 : ℕ), (0 : Fin 3), (1 : Fin 3))) :=
    fun _ => .cons (b := (1 : Fin 3)) ⟨seq3.reached_of_noWait seq3_valid (by decide) _,
      seq3.reached_of_noWait seq3_valid (by decide) _,
      .single (.inl ⟨seq3.reached_of_noWait seq3_valid (by decide) _,
        seq3.reached_of_noWait seq3_valid (by decide) _, (by decide : (0 : Fin 3) < 1), rfl⟩),
      seq3_generic _⟩ (.nil _)
  ⟨h, hX, ho, staged_noReadStale genStaged _ (fun _ _ h => by simp [genStaged] at h)
    (fun _ => ⟨_, rfl⟩) _ hX _ ho ()⟩

/-- **`staged_noReadStale` at `PTX95` on `fresh`, under every option `o`**: the same four facts
for `fresh`'s write and read at the byte 0 (as in `genStaged_ord_fresh`; the one-step witness
also gives the byte both events touch, one view and the generic proxy of each), so the read does
not read the byte 0 from before the write. `fresh_noReadStale_ptx95` is its conclusion at
`PTXOptions.bot .generic .rfFr`. -/
theorem fresh_staged_ptx95 (o : PTXOptions) (L : Launch) :
    D1Laws (PTX95 (prog fresh.toCand) (obs _) o) genStaged.order.endpoints ∧
      (PTX95 (prog fresh.toCand) (obs _) o).Consistent
        (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) ∧
      genStaged.Check (PTX95.stepMeaning (prog fresh.toCand) (obs _) o)
        (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L)
        (fun _ => ((0 : ℕ), (0 : Fin 2), (1 : Fin 2))) ∧
      ¬ (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L).1.ReadsBefore
        (1 : Fin 2) (0 : Fin 2) 0 :=
  have h : D1Laws (PTX95 (prog fresh.toCand) (obs _) o) genStaged.order.endpoints :=
    PTX95.d1Laws _ fun _ _ h => ⟨fresh, fresh_valid, h⟩
  have hX := tsc_ptx95 o fresh_valid (fresh_raceFree _ _)
  have ho : genStaged.Check (PTX95.stepMeaning (prog fresh.toCand) (obs _) o)
      (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L)
      (fun _ => ((0 : ℕ), (0 : Fin 2), (1 : Fin 2))) :=
    fun _ => .cons (b := (1 : Fin 2)) ⟨fresh.reached_of_noWait fresh_valid (by decide) _,
      fresh.reached_of_noWait fresh_valid (by decide) _,
      .single (.inl ⟨fresh.reached_of_noWait fresh_valid (by decide) _,
        fresh.reached_of_noWait fresh_valid (by decide) _, (by decide : (0 : Fin 2) < 1), rfl⟩),
      ⟨0, wrRd_byte 0 (ℓ := 0) (by decide),
      wrRd_byte 1 (ℓ := 0) (by decide)⟩, rfl, Label.actsIn_generic _ _ (wrRd_isMem 0) (.inl rfl),
      Label.actsIn_generic _ _ (wrRd_isMem 1) (.inl rfl)⟩ (.nil _)
  ⟨h, hX, ho, staged_noReadStale genStaged _ (fun _ _ h => by simp [genStaged] at h)
    (fun _ => ⟨_, rfl⟩) _ hX _ ho ()⟩

/-- `seq3_staged_ptx95` and `fresh_staged_ptx95` at a second option, `PTXOptions.bot .notGeneric
.rfCoFr` (the fence-proxy reading and the causality shape both changed): `genStaged`'s check
through `PTX95.stepMeaning` at that option, on `seq3` and on `fresh`. -/
example (L : Launch) :
    genStaged.Check (PTX95.stepMeaning (prog seq3.toCand) (obs _) (.bot .notGeneric .rfCoFr))
        (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L)
        (fun _ => ((2 : ℕ), (0 : Fin 3), (1 : Fin 3))) ∧
      genStaged.Check (PTX95.stepMeaning (prog fresh.toCand) (obs _) (.bot .notGeneric .rfCoFr))
        (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L)
        (fun _ => ((0 : ℕ), (0 : Fin 2), (1 : Fin 2))) :=
  ⟨(seq3_staged_ptx95 _ L).2.2.1, (fresh_staged_ptx95 _ L).2.2.1⟩

/-- **`staged_noReadStale` at `PTX95` on `seq3`**: `genStaged`'s check passes on the candidate of
`seq3` for its events 0 and 1 at the byte 2, so the event 1 does not read the byte 2 from before
the event 0. The conclusion mentions no option, so the statement binds none (it is
`seq3_noReadStale_amd`'s proposition); the proof is `seq3_staged_ptx95`, the route at every
option, at `PTXOptions.bot .generic .rfFr`. -/
theorem seq3_noReadStale_ptx95 (L : Launch) :
    ¬ (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L).1.ReadsBefore
      (1 : Fin 3) (0 : Fin 3) 2 :=
  (seq3_staged_ptx95 (.bot .generic .rfFr) L).2.2.2

/-- **`staged_noReadStale` at `PTX95` on `fresh`**: `genStaged`'s check passes on the candidate of
`fresh` for its write and read at the byte 0, so the read does not read the byte 0 from before
the write. The conclusion mentions no option, so the statement binds none (it is
`fresh_noReadStale_amd`'s proposition); the proof is `fresh_staged_ptx95`, the route at every
option, at `PTXOptions.bot .generic .rfFr`. -/
theorem fresh_noReadStale_ptx95 (L : Launch) :
    ¬ (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L).1.ReadsBefore
      (1 : Fin 2) (0 : Fin 2) 0 :=
  (fresh_staged_ptx95 (.bot .generic .rfFr) L).2.2.2

/-- **At `AMD` a checked certificate forbids stale reads at its pairs with witnesses of any
length**, for every program, observations, certificate, meaning of steps, `AMD`-consistent
execution and ends of the pairs: when the edge laws of its edge steps hold and `c`'s check passes
on `X`, the second event of each pair does not read the pair's location from before the first.
`StagedCert.ord` orders each pair by the transitive closure of happens-before, which is
happens-before (`Cand.HsaHB.of_transGen`), so `staged_noReadStale`'s one-step condition
(`OrderCert.Direct`) is not needed at `AMD`. -/
theorem amd_staged_noReadStale {P : Prog} {O : SpaceObs P} {Pair : Type}
    (c : StagedCert PTXVocab Pair) (M : StepMeaning (AMD P O))
    (he : ∀ p k, OrderStep.edge k ∈ c.order.witness p → Provides (AMD P O) (.edge k))
    {L : Launch} (X : (ptxSpace P O).Exec L) (hX : (AMD P O).Consistent X)
    (ends : Pair → ℕ × X.1.E × X.1.E) (ho : c.Check M X ends) (p : Pair) :
    ¬ X.1.ReadsBefore (ends p).2.2 (ends p).2.1 (ends p).1 :=
  have : D1Laws (AMD P O) c.order.endpoints := AMD.d1Laws _
  StaleSound.stale X (AMD.provides_noReadStale.holds X hX) _ _ _
    (Cand.HsaHB.of_transGen (StagedCert.ord c M he X hX ends ho p).1)

/-- The certificate of `mpF`'s pair in three steps: one chain at the generic endpoint rule for
each of program order, synchronization and program order, for the one pair of `Unit`. -/
def mp3Staged : StagedCert PTXVocab Unit :=
  ⟨⟨fun _ => [.chain .generic, .chain .generic, .chain .generic], fun _ => List.cons_ne_nil _ _⟩⟩

/-- **`mp3Staged`'s witness is not one step** (`OrderCert.Direct` fails), so
`staged_noReadStale` does not take it. -/
theorem mp3Staged_not_direct : ¬ mp3Staged.order.Direct := fun h => by
  obtain ⟨s, hs⟩ := h ()
  simp [mp3Staged] at hs

/-- **The read 3 of `mpF` does not read the byte 0 from before the write 0**, at every launch: it
restates the proposition of `mpF_noReadStale_amd`, and its proof is `mpF_noReadStale_amd` (the
one-step witness of `genStaged` through `staged_noReadStale`). The route through
`amd_staged_noReadStale` with `mp3Staged`'s three-step witness (program order 0 to 1, the
synchronization `mpF_sso` 1 to 2, program order 2 to 3) is the `example` after
GPUCoreTest/Portability.lean's `mpF_mp3Staged_check_amd`, the check of that witness. -/
theorem mpF_noReadStale_amd3 (L : Launch) :
    ¬ (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L).1.ReadsBefore
      (3 : Fin 4) (0 : Fin 4) 0 :=
  mpF_noReadStale_amd L

/-- **The read of `fresh` does not read the byte 0 from before the write**, at every launch: it
restates the proposition of `fresh_noReadStale_amd`, and its proof is `fresh_noReadStale_amd`
(through `staged_noReadStale`). The route through `amd_staged_noReadStale` with the same one-step
witness is the `example` after it. -/
theorem fresh_noReadStale_amd' (L : Launch) :
    ¬ (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L).1.ReadsBefore
      (1 : Fin 2) (0 : Fin 2) 0 :=
  fresh_noReadStale_amd L

/-- `fresh_noReadStale_amd`'s proposition through `amd_staged_noReadStale`, with `genStaged`'s
one-step witness (program order from the write to the read). -/
example (L : Launch) :
    ¬ (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L).1.ReadsBefore
      (1 : Fin 2) (0 : Fin 2) 0 :=
  amd_staged_noReadStale genStaged (AMD.hbMeaning (prog fresh.toCand) (obs _))
    (fun _ _ h => by simp [genStaged] at h)
    (⟨fresh.toCand, rfl⟩ : (ptxSpace (prog fresh.toCand) (obs _)).Exec L) fresh_amd
    (fun _ => ((0 : ℕ), (0 : Fin 2), (1 : Fin 2)))
    (fun _ => .cons (b := (1 : Fin 2))
      (.single (Or.inl ⟨(by decide : (0 : Fin 2) < 1), rfl⟩)) (.nil _))
    ()

end GPUCore.Tests.AMDContract
