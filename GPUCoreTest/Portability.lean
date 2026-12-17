module

public import GPUCoreTest.AMDContract
public import GPUCoreTest.CandOnly

/-!
# Portability tests: `n`-byte message passing at `AMD` and `PTX95`, and `PTX95`'s causality order

Tests of the law-parametric staged theorem `staged_noReadStale` (GPUCoreTest/AMDContract.lean) on
one family of programs at `AMD`, and of `PTX95`'s causality order, which is not transitive, so that
the theorem cannot drop its one-step condition there by transitivity. Section `MPN`
moved here from GPUCoreTest/AMDContract.lean in the namespace `GPUCore.Tests.AMDContract`, so the
moved names are unchanged.

* Message passing with `n` producer bytes and free payload sources (`mpNf s n src`, for every scope
  `s`, every `n` and every `src : ℕ → Bool`): thread 0 writes the bytes `0, …, n-1` weakly and
  releases the flag byte `n`; thread 1 acquires the flag byte, reading it from the release (fixed),
  and reads the bytes `0, …, n-1` weakly, the byte `i` from the write `i` when `src i` and from the
  initial value otherwise (the write `i` is the one write of the byte `i`). The program
  `mpNProg s n` supplies every member at every launch (`mpNProg_cands`).
* At system scope, for every `n`, every `src`, every program that supplies the member, every
  observation and every launch: an `AMD`-consistent member has no stale payload read
  (`mpNf_noReadStale_amd`, from `staged_noReadStale` with one pair per byte, `mpNStaged`, and the
  happens-before `mpNf_hb_sys`). So the members consistent with `AMD`'s clauses at system scope
  are exactly those whose payload reads all read from the producer writes (`mpNf_sys_amd_iff`); a
  member with a payload read of the initial value reads that byte from before its write
  (`mpNf_readsBefore`).
  This is one family, not every program.
* At system scope no member has a race of `AMD`, consistent or not (`mpNf_sys_no_race`), and every
  access is aligned, so `AMD` defines the program `mpNProg .sys n` at every launch
  (`mpNProg_sys_wellDefined`).
* The negative control at CTA scope: the two threads do not synchronize (`mpNf_cta_no_sso`,
  `mpNf_cta_not_hb`), every member is consistent with `AMD`'s clauses (`mpNf_cta_amd`), and a member
  whose payload read `i` reads the initial value is consistent with them and reads the byte `i`
  from before the write `i` (`mpNf_cta_stale`). Consistent is not defined: at CTA scope every
  member has races of `AMD` (`Cand.HsaRace`), the write `i` and the read `i + (n + 2)` for each
  `i < n` whatever the read's source (`mpNf_cta_race_at`), and the release `n` and the acquire
  `n + 1`, whose CTA scopes do not include each other (`mpNf_cta_flag_race_at`), so `AMD` leaves the
  program `mpNProg .cta n` undefined at every launch, for every `n` (`mpNProg_cta_not_wellDefined`).
  The control shows that the check's witness fails without synchronization, not a defined stale
  outcome.
* The one candidate with fixed sources, `mpNs s n`, is the member `mpNf s n (fun _ => true)` by
  definition (`mpNs_eq`): its theorems (`mpNs_amd`, `mpN_sso`, `mpN_hb`, `mpN_noReadStale_amd`,
  `mpNcta_no_sso`, `mpNcta_not_hb`, ...) are corollaries of the family's, with their statements
  unchanged. `mpN_noReadStale_amd` covers that one candidate only, the one candidate of
  `prog (mpNs .sys n)`, whose conclusion its reads-from alone gives (each payload read has a source
  and coherence is empty).
* GPUCoreTest/AMDContract.lean's `mpF` is the member `mpNs .sys 1` (`mpF_eq_mpNs`, an equation
  that does not hold by `rfl`, from the labels, program order and reads-from, `mpF_lab_eq_mpNs`,
  `mpF_po_iff_mpNs` and `mpF_rf_iff_mpNs`), so a read of `mpF` reads from before a write exactly
  when it does in `mpNs .sys 1` (`mpF_readsBefore_iff`), and `mpF_noReadStale_amd`'s proposition
  follows from `mpN_noReadStale_amd` at `n = 1` (the `example` after `mpF_noReadStale_of_mpN`,
  which restates that proposition and is proved by `mpF_noReadStale_amd`). `mpF`'s own theorems
  stay in that file.
* The certificate obligations, each stated alone: `mpNStaged n`'s check at `AMD` on every member
  at system scope, for every `n` and `src` (`mpNStaged_check_amd`, from which
  `mpNf_noReadStale_amd` follows), and at `mpF` the checks of `genStaged`'s one-step witness and
  `mp3Staged`'s three-step witness (`mpF_genStaged_check_amd`, `mpF_mp3Staged_check_amd`), with
  the no-stale routes through `staged_noReadStale` and `amd_staged_noReadStale` as `example`s.
* The family at `PTX95`, for every option: on a member that satisfies the causality axiom
  causality order increases the index of the event (`mpNf_cause_lt`), so `PTX95` provides
  `ordAcyclic`, and so D1's laws, for `mpNProg s n` at every scope and `n`
  (`mpNProg_ptx95_ordAcyclic`). At system scope `mpNStaged n`'s check passes at
  `PTX95.stepMeaning` on every member (`mpNStaged_check_ptx95`), so a `PTX95`-consistent member has
  no stale payload read (`mpNf_noReadStale_ptx95`, from `staged_noReadStale`). A member that
  satisfies the causality axiom's second clause satisfies every clause (`mpNf_allowed`), so the
  members `PTX95` allows at system scope are exactly those whose payload reads all read from the
  producer writes (`mpNf_sys_allowed_iff`), as at `AMD` (`mpNf_sys_amd_iff`). At CTA scope
  causality order is empty (`mpNf_cta_not_cause`), every member satisfies `PTX95`'s clauses
  (`Cand.Allowed`, `mpNf_cta_allowed`), and every member has a data race (`mpNf_cta_dataRace`): a
  stale payload read satisfies the clauses and races with its write (`mpNf_cta_stale_ptx95`, which
  names no observer). It is an execution only by `mpNf_cta_stale_mem_ax`: at every observer that
  admits each candidate all of whose events are replayed at `Cand.PreservedRfBar` (`obs`, and
  every observer with `SpaceObs.AdmitsReplayed`), the stale member is an execution of the raw
  model `Ax` and of hardware admission `Hw` of `PTX95` for the program, at every numeric rules
  and launch, with its stale read and a race of `PTX95` between the write and the read; at an
  observer that admits nothing it is no execution. `PTX95` applies to the program at every scope
  (`mpNProg_ptx95_applies`: no mixed-size race) and its races have defined outcomes, so at those
  observers the control is an execution of a program `PTX95` applies to, while `AMD` leaves the
  program undefined (`mpNProg_cta_not_wellDefined`).
* The family with the flag read free too (`mpNg s n src fl`, for every scope, `n`, payload sources
  `src` and flag source `fl`; the program `mpNgProg s n`): the acquire reads the flag byte from the
  release when `fl` and from the initial value otherwise, and at `fl = true` the member is
  `mpNf s n src` (`mpNg_true`). On a member that satisfies the causality axiom's second clause
  causality order increases the index of the event (`mpNg_cause_lt`), so `PTX95` provides
  `ordAcyclic` for `mpNgProg s n` (`mpNgProg_ptx95_ordAcyclic`). At system scope, when the flag
  read reads from the release (which forces `fl = true`, `mpNg_fl`), a member consistent with
  `AMD`'s clauses or with `PTX95`'s has no stale payload read (`mpNg_noReadStale_amd`,
  `mpNg_noReadStale_ptx95`, from `staged_noReadStale` with `mpNStaged`); the propositions are
  `mpNf_noReadStale_amd`'s and `mpNf_noReadStale_ptx95`'s at that member, the second at the
  program `mpNgProg .sys n`. A payload read of the initial value is stale whatever the flag read
  reads (`mpNg_readsBefore`). On the member whose flag read reads the initial value, at every
  scope, system scope included, a stale payload read is consistent with `AMD`'s clauses and with
  `PTX95`'s (`mpNg_false_stale`); it races with its write at `AMD` (`mpNg_false_race_at`), so
  `AMD` leaves `mpNgProg s n` undefined when `0 < n` (`mpNgProg_not_wellDefined`), and is in a
  data race with it at `PTX95` (`mpNg_false_racy_at`). `PTX95` applies to `mpNgProg s n`
  (`mpNgProg_ptx95_applies`), and at every observer that admits each candidate all of whose events
  are replayed at `Cand.PreservedRfBar` the member is an execution of `Ax` and `Hw` of `PTX95` for
  that program, with its stale read and its race (`mpNg_false_stale_mem_ax`).
* Causality order at `PTX95` is not transitive (`seq3_cause_not_trans`), and neither is `PTX95`'s
  own order, causality order among reached events (`seq3_rcause_not_trans`; every event of `seq3`
  is reached, `seq3_reached`): at `seq3`, under the shape `rf|fr` and every fence proxy reading, it
  relates the write 0 to the write 1 and the write 1 to the write 2, and not the write 0 to the
  write 2 (`seq3_cause_pairs`, `seq3_rcause_pairs`). So `staged_noReadStale` cannot drop its
  one-step condition (`OrderCert.Direct`) at `PTX95` by the transitivity of the order, as
  `amd_staged_noReadStale` drops it at `AMD`, whose order is transitive. The witness does not show
  that a no-stale theorem for a write and a read of one byte needs one-step witnesses: its three
  events are writes and its ends share no byte, so it is no stale read. Whether a `PTX95`-consistent
  candidate has a write and a read of one byte joined by a two-step path of `PTX95`'s order and not
  by one step, the read reading the byte from before the write, is open.
-/

@[expose] public section

namespace GPUCore.Tests.AMDContract

open PTX GPUCore.Tests.SCContract GPUCore.Tests.PTX95 GPUCore.Tests.Staged

/-! ## Message passing with `n` producer bytes, for every `n`

Thread 0 writes the bytes `0, …, n-1` weakly and then releases the byte `n`; thread 1 acquires the
byte `n` and then reads the bytes `0, …, n-1` weakly: in `mpNs`, each from thread 0's write; in
`mpNf`, each from thread 0's write or from the initial value, as the sources say; in `mpNg`, as in
`mpNf`, and the flag read from the release or the initial value, as the flag source says.
`mpNf`'s well-formedness (`mpNf_wf`), stale read (`mpNf_readsBefore`), reached events
(`mpNf_reached`) and ranks at `PTX95` are `mpNg`'s at the flag source `true`. -/

section MPN

/-- The kind of the event `i` of `mpNs s n`: the events `0, …, n` are writes, the rest reads. -/
def mpnKind (n i : ℕ) : Kind := if i ≤ n then .write else .read

/-- The semantics of the event `i` of `mpNs s n`: the event `n` releases, the event `n + 1`
acquires, every other event is weak. -/
def mpnSem (n i : ℕ) : Sem := if i = n then .release else if i = n + 1 then .acquire else .weak

/-- The thread (and CTA) of the event `i` of `mpNs s n`: 0 for the writes `0, …, n`, 1 for the
reads. -/
def mpnThread (n i : ℕ) : ℕ := if i ≤ n then 0 else 1

/-- The one-byte address of the event `i` of `mpNs s n`: the write `i ≤ n` and the acquire `n + 1`
access the byte `i` and `n`; the read `i ≥ n + 2` accesses the byte `i - (n + 2)`. -/
def mpnAddr (n i : ℕ) : ℕ := if i ≤ n then i else if i = n + 1 then n else i - (n + 2)

/-- **Message passing with `n` producer bytes at the scope `s`**: `2 n + 2` one-byte events; the
writes `0, …, n` of thread 0 in program order, the release being `n`; the acquire `n + 1` and the
weak reads `n + 2, …, 2 n + 1` of thread 1 in program order; the acquire reads the flag byte `n`
from the release and the read `i + (n + 2)` reads the byte `i` from the write `i`; no coherence. -/
abbrev mpNs (s : Scope) (n : ℕ) : Cand where
  E := Fin (2 * n + 2)
  lab i := alab (mpnKind n i.val) (mpnSem n i.val) s (mpnThread n i.val) 0 (mpnAddr n i.val) 1
  po a b := a.val < b.val ∧ (b.val ≤ n ∨ n + 1 ≤ a.val)
  rf w r ℓ := (w.val = n ∧ r.val = n + 1 ∧ ℓ = n) ∨
    (w.val < n ∧ r.val = w.val + (n + 2) ∧ ℓ = w.val)
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **Message passing with `n` producer bytes at the scope `s`, with the payload sources `src`**:
the events, labels and program order of `mpNs s n`; the acquire `n + 1` reads the flag byte `n`
from the release `n` (fixed); the read `i + (n + 2)` reads the byte `i` from the write `i` when
`src i` and from no write (the initial value) otherwise; no coherence (each byte has one write). -/
abbrev mpNf (s : Scope) (n : ℕ) (src : ℕ → Bool) : Cand where
  E := Fin (2 * n + 2)
  lab i := alab (mpnKind n i.val) (mpnSem n i.val) s (mpnThread n i.val) 0 (mpnAddr n i.val) 1
  po a b := a.val < b.val ∧ (b.val ≤ n ∨ n + 1 ≤ a.val)
  rf w r ℓ := (w.val = n ∧ r.val = n + 1 ∧ ℓ = n) ∨
    cond (src w.val) (w.val < n ∧ r.val = w.val + (n + 2) ∧ ℓ = w.val) False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **The program of the family**: at every launch it supplies every member `mpNf s n src`, one
for each choice `src` of the payload sources. -/
def mpNProg (s : Scope) (n : ℕ) : Prog := ⟨fun _ X => ∃ src, X = mpNf s n src⟩

variable {s : Scope} {n : ℕ} {src : ℕ → Bool}

/-- **`mpNs s n` is the member of the family whose payload reads all read from the producer
writes**, by definition, for every scope `s` and every `n`. -/
theorem mpNs_eq : mpNs s n = mpNf s n (fun _ => true) := rfl

/-- `mpNProg s n` supplies exactly the members of the family, at every launch. -/
theorem mpNProg_cands (s : Scope) (n : ℕ) (L : Launch) (X : Cand) :
    (mpNProg s n).cands L X ↔ ∃ src, X = mpNf s n src := Iff.rfl

/-- The reads-from of `mpNf s n src`: the flag edge from the release `n` to the acquire `n + 1`,
and the edge from the write `i < n` to the read `i + (n + 2)` of the byte `i` when `src i`. -/
theorem mpNf_rf {w r : (mpNf s n src).E} {ℓ : ℕ} :
    (mpNf s n src).rf w r ℓ ↔ (w.val = n ∧ r.val = n + 1 ∧ ℓ = n) ∨
      (src w.val = true ∧ w.val < n ∧ r.val = w.val + (n + 2) ∧ ℓ = w.val) := by
  show _ ∨ cond (src w.val) _ False ↔ _
  cases src w.val <;> simp

/-- The writes of `mpNf s n src` are exactly the events `i ≤ n`. -/
theorem mpNf_isWrite (i : (mpNf s n src).E) : ((mpNf s n src).lab i).IsWrite ↔ i.val ≤ n := by
  show mpnKind n i.val = .write ∨ mpnKind n i.val = .rmw ↔ _
  unfold mpnKind; split_ifs with h <;> simp <;> omega

/-- The reads of `mpNf s n src` are exactly the events `i > n`. -/
theorem mpNf_isRead (i : (mpNf s n src).E) : ((mpNf s n src).lab i).IsRead ↔ n < i.val := by
  show mpnKind n i.val = .read ∨ mpnKind n i.val = .rmw ↔ _
  unfold mpnKind; split_ifs with h <;> simp <;> omega

/-- Every event of `mpNf s n src` is a memory access. -/
theorem mpNf_isMem (i : (mpNf s n src).E) : ((mpNf s n src).lab i).IsMem := by
  by_cases h : i.val ≤ n
  · exact Or.inr ((mpNf_isWrite i).2 h)
  · exact Or.inl ((mpNf_isRead i).2 (by omega))

/-- The event `i` of `mpNf s n src` accesses exactly the byte `mpnAddr n i`. -/
theorem mpNf_byte (i : (mpNf s n src).E) (ℓ : ℕ) :
    ((mpNf s n src).lab i).Byte ℓ ↔ mpnAddr n i.val = ℓ := by
  show _ ∧ mpnAddr n i.val ≤ ℓ ∧ ℓ < mpnAddr n i.val + 1 ↔ _
  constructor
  · rintro ⟨-, h1, h2⟩; omega
  · rintro rfl; exact ⟨mpNf_isMem i, le_refl _, Nat.lt_succ_self _⟩

/-- Every event of `mpNf s n src` has the size 1. -/
theorem mpNf_size (i : (mpNf s n src).E) : ((mpNf s n src).lab i).size = 1 := rfl

/-- The writes of `mpNs s n` are exactly the events `i ≤ n`. -/
theorem mpNs_isWrite (i : (mpNs s n).E) : ((mpNs s n).lab i).IsWrite ↔ i.val ≤ n :=
  mpNf_isWrite (s := s) (n := n) (src := fun _ => true) i

/-- The reads of `mpNs s n` are exactly the events `i > n`. -/
theorem mpNs_isRead (i : (mpNs s n).E) : ((mpNs s n).lab i).IsRead ↔ n < i.val :=
  mpNf_isRead (s := s) (n := n) (src := fun _ => true) i

/-- Every event of `mpNs s n` is a memory access. -/
theorem mpNs_isMem (i : (mpNs s n).E) : ((mpNs s n).lab i).IsMem :=
  mpNf_isMem (s := s) (n := n) (src := fun _ => true) i

/-- The event `i` of `mpNs s n` accesses exactly the byte `mpnAddr n i`. -/
theorem mpNs_byte (i : (mpNs s n).E) (ℓ : ℕ) :
    ((mpNs s n).lab i).Byte ℓ ↔ mpnAddr n i.val = ℓ :=
  mpNf_byte (s := s) (n := n) (src := fun _ => true) i ℓ

/-- Every event of `mpNs s n` has the size 1. -/
theorem mpNs_size (i : (mpNs s n).E) : ((mpNs s n).lab i).size = 1 := rfl

/-- **Message passing with `n` producer bytes at the scope `s`, with the payload sources `src` and
the flag source `fl`**: the events, labels and program order of `mpNs s n`; the acquire `n + 1`
reads the flag byte `n` from the release `n` when `fl` and from no write (the initial value)
otherwise; the read `i + (n + 2)` reads the byte `i` from the write `i` when `src i` and from the
initial value otherwise; no coherence (each byte has one write). -/
abbrev mpNg (s : Scope) (n : ℕ) (src : ℕ → Bool) (fl : Bool) : Cand where
  E := Fin (2 * n + 2)
  lab i := alab (mpnKind n i.val) (mpnSem n i.val) s (mpnThread n i.val) 0 (mpnAddr n i.val) 1
  po a b := a.val < b.val ∧ (b.val ≤ n ∨ n + 1 ≤ a.val)
  rf w r ℓ := cond fl (w.val = n ∧ r.val = n + 1 ∧ ℓ = n) False ∨
    cond (src w.val) (w.val < n ∧ r.val = w.val + (n + 2) ∧ ℓ = w.val) False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **The member whose flag read reads from the release is `mpNf s n src`**, by definition, for
every scope `s`, `n` and sources `src`. -/
theorem mpNg_true : mpNg s n src true = mpNf s n src := rfl

/-- **The program of the family with the flag read free**: at every launch it supplies every member
`mpNg s n src fl`, one for each choice of the payload sources `src` and the flag source `fl`. -/
def mpNgProg (s : Scope) (n : ℕ) : Prog := ⟨fun _ X => ∃ src fl, X = mpNg s n src fl⟩

/-- `mpNgProg s n` supplies exactly the members of the family, at every launch. -/
theorem mpNgProg_cands (s : Scope) (n : ℕ) (L : Launch) (X : Cand) :
    (mpNgProg s n).cands L X ↔ ∃ src fl, X = mpNg s n src fl := Iff.rfl

/-- **No member of the families synchronizes through a barrier**: every event is a write or a read
(`mpnKind`), so none is an arrive (`Cand.noBarSync_of_noArrive`). -/
theorem mpNg_noBar {fl : Bool} : ∀ a b, ¬ (mpNg s n src fl).HsaBarSync a b :=
  Cand.noBarSync_of_noArrive fun e => by
    show mpnKind n e.val ≠ _; unfold mpnKind; split_ifs <;> decide

/-- The reads-from of `mpNg s n src fl`: the flag edge from the release `n` to the acquire `n + 1`
when `fl`, and the edge from the write `i < n` to the read `i + (n + 2)` of the byte `i` when
`src i`. -/
theorem mpNg_rf {fl : Bool} {w r : (mpNg s n src fl).E} {ℓ : ℕ} :
    (mpNg s n src fl).rf w r ℓ ↔ (fl = true ∧ w.val = n ∧ r.val = n + 1 ∧ ℓ = n) ∨
      (src w.val = true ∧ w.val < n ∧ r.val = w.val + (n + 2) ∧ ℓ = w.val) := by
  show cond fl _ False ∨ cond (src w.val) _ False ↔ _
  cases fl <;> cases src w.val <;> simp

/-- **`mpNg s n src fl` is well formed**, for every scope `s`, `n`, payload sources `src` and flag
source `fl`. -/
theorem mpNg_wf {fl : Bool} : (mpNg s n src fl).WellFormed :=
  wf_of
    (by
      intro w r ℓ h
      rcases mpNg_rf.1 h with ⟨-, hw, hr, rfl⟩ | ⟨-, hw, hr, rfl⟩
      · refine ⟨(mpNf_isWrite (s := s) (src := src) w).2 (by omega),
          (mpNf_isRead (s := s) (src := src) r).2 (by omega),
          (mpNf_byte (s := s) (src := src) w _).2 ?_,
          (mpNf_byte (s := s) (src := src) r _).2 ?_⟩ <;> unfold mpnAddr <;> split_ifs <;> omega
      · refine ⟨(mpNf_isWrite (s := s) (src := src) w).2 (by omega),
          (mpNf_isRead (s := s) (src := src) r).2 (by omega),
          (mpNf_byte (s := s) (src := src) w _).2 ?_,
          (mpNf_byte (s := s) (src := src) r _).2 ?_⟩ <;> unfold mpnAddr <;> split_ifs <;> omega)
    (by
      intro w w' r ℓ h h'
      rcases mpNg_rf.1 h with ⟨-, h1, h2, h3⟩ | ⟨-, h1, h2, h3⟩ <;>
        rcases mpNg_rf.1 h' with ⟨-, h4, h5, h6⟩ | ⟨-, h4, h5, h6⟩ <;> exact Fin.ext (by omega))
    (fun _ _ h => h.elim) (fun _ _ h => h)
    (by
      rintro a b ⟨hab, h⟩
      show ((0 : ℕ), (0 : ℕ), mpnThread n a.val, mpnThread n a.val) =
        ((0 : ℕ), (0 : ℕ), mpnThread n b.val, mpnThread n b.val)
      unfold mpnThread; split_ifs <;> first | rfl | omega)
    (fun a h => lt_irrefl _ h.1)
    (by rintro a b c ⟨h1, h2⟩ ⟨h3, h4⟩; exact ⟨lt_trans h1 h3, by omega⟩)
    (by
      intro a b h
      unfold Label.SameThread at h
      have e : mpnThread n a.val = mpnThread n b.val :=
        congrArg (fun p : ℕ × ℕ × ℕ × ℕ => p.2.2.2) h
      unfold mpnThread at e
      rcases lt_trichotomy a.val b.val with h' | h' | h'
      · exact Or.inr (Or.inl ⟨h', by split_ifs at e <;> omega⟩)
      · exact Or.inl (Fin.ext h')
      · exact Or.inr (Or.inr ⟨h', by split_ifs at e <;> omega⟩))

/-- **`mpNf s n src` is well formed**, for every scope `s`, every `n` and every choice `src` of the
payload sources. -/
theorem mpNf_wf : (mpNf s n src).WellFormed :=
  mpNg_wf (s := s) (n := n) (src := src) (fl := true)

/-- **`mpNs s n` is well formed**, for every scope `s` and every `n`. -/
theorem mpNs_wf : (mpNs s n).WellFormed := mpNf_wf (s := s) (n := n) (src := fun _ => true)

/-- **The rank of `mpNf s n src`'s happens-before**, for every scope, `n` and sources: it increases
the index of the event, since program order and synchronization (reads-from) do, so
happens-before is acyclic. -/
theorem mpNf_hb {a b : (mpNf s n src).E} (h : (mpNf s n src).HsaHB a b) : a.val < b.val :=
  hb_sub_po (X := mpNf s n src) (mpNg_noBar (fl := true)) (fun a b => a.val < b.val)
    (by
      rintro a b (h | ⟨-, -, -, -, -, -, -, -, ℓ, h | ⟨w, h, -⟩⟩)
      · exact h.1
      · rcases mpNf_rf.1 h with ⟨h1, h2, -⟩ | ⟨-, h1, h2, -⟩ <;> omega
      · exact h.elim)
    (fun _ _ _ h1 h2 => lt_trans h1 h2) h

/-- **The rank of `mpNs s n`'s happens-before**: it increases the index of the event, since program
order and synchronization (reads-from) do, so happens-before is acyclic. -/
theorem mpNs_hb {a b : (mpNs s n).E} (h : (mpNs s n).HsaHB a b) : a.val < b.val :=
  mpNf_hb (s := s) (n := n) (src := fun _ => true) h

/-- No read of `mpNf s n src` reads its byte from the initial state when every payload read reads
from its producer write (`src i` for every `i < n`): each read has a write it reads from. -/
theorem mpNf_no_init (h : ∀ i < n, src i = true) (r : (mpNf s n src).E) (ℓ : ℕ) :
    ¬ (mpNf s n src).ReadsInit r ℓ := by
  rintro ⟨hr, hb, hn⟩
  have hr' := (mpNf_isRead r).1 hr
  have ha := (mpNf_byte r ℓ).1 hb
  have hlt := r.isLt
  unfold mpnAddr at ha
  by_cases h1 : r.val = n + 1
  · exact hn ⟨n, by omega⟩ (mpNf_rf.2 (Or.inl ⟨rfl, h1, by split_ifs at ha <;> omega⟩))
  · exact hn ⟨r.val - (n + 2), by omega⟩
      (mpNf_rf.2 (Or.inr ⟨h (r.val - (n + 2)) (by omega), (by omega : r.val - (n + 2) < n),
        (by omega : r.val = r.val - (n + 2) + (n + 2)),
        (by split_ifs at ha <;> omega : ℓ = r.val - (n + 2))⟩))

/-- No read of `mpNs s n` reads its byte from the initial state: each has a write it reads from. -/
theorem mpNs_no_init (r : (mpNs s n).E) (ℓ : ℕ) : ¬ (mpNs s n).ReadsInit r ℓ :=
  mpNf_no_init (s := s) (n := n) (src := fun _ => true) (fun _ _ => rfl) r ℓ

/-- **A member of the family with the flag read free is consistent with `AMD`'s clauses when a
rank orders its events of one byte along happens-before, reads-from and from-reads of the initial
value**, for every scope `s`, `n`, sources `src`, flag source `fl` and rank `rk` of the events'
indices: happens-before increases the index of the event (program order and synchronization, whose
reads-from does), which gives acyclicity and coherence; coherence is empty and two overlapping
writes are one event; a read that happens after a write of its byte does not read it from the
initial value (`hhb` and `hinit` would order the two both ways); and the per-byte clause from the
rank `rk` (`coLoc_of_rank`), which happens-before between events of one byte (`hhb`), reads-from
(`hrf`) and from-reads from a read of the initial value (`hinit`) increase. `mpNf_amd` (the rank
the index) and `mpNg_false_amd` (the rank `mpngRank`) are its corollaries. -/
theorem mpNg_amd {fl : Bool} (rk : ℕ → ℕ)
    (hhb : ∀ {a b : (mpNg s n src fl).E}, (mpNg s n src fl).HsaHB a b →
      mpnAddr n a.val = mpnAddr n b.val → rk a.val < rk b.val)
    (hrf : ∀ {a b : (mpNg s n src fl).E} {ℓ : ℕ}, (mpNg s n src fl).rf a b ℓ → rk a.val < rk b.val)
    (hinit : ∀ {a b : (mpNg s n src fl).E} {ℓ : ℕ}, (mpNg s n src fl).ReadsInit a ℓ →
      ((mpNg s n src fl).lab b).IsWrite → ((mpNg s n src fl).lab b).Byte ℓ → rk a.val < rk b.val) :
    (mpNg s n src fl).AMDConsistent := by
  have idx : ∀ {a b : (mpNg s n src fl).E}, (mpNg s n src fl).HsaHB a b → a.val < b.val :=
    fun h => hb_sub_po (X := mpNg s n src fl) mpNg_noBar (fun a b => a.val < b.val)
      (by
        rintro a b (h | ⟨-, -, -, -, -, -, -, -, ℓ, h | ⟨w, h, -⟩⟩)
        · exact h.1
        · rcases mpNg_rf.1 h with ⟨-, h1, h2, -⟩ | ⟨-, h1, h2, -⟩ <;> omega
        · exact h.elim)
      (fun _ _ _ h1 h2 => lt_trans h1 h2) h
  refine ⟨mpNg_wf, coTotal_of (fun _ => rfl) ?_, fun _ _ h => h.elim,
    fun a h => lt_irrefl _ (idx h), ⟨?_, ?_⟩,
    coOrder_of_empty fun _ _ h => h, ?_, singleCopy_of_size_one mpNg_wf (fun _ h => h) fun _ => rfl⟩
  · intro w w' hne hw hw' ha
    have h1 := (mpNf_isWrite (s := s) (src := src) w).1 hw
    have h2 := (mpNf_isWrite (s := s) (src := src) w').1 hw'
    change mpnAddr n w.val = mpnAddr n w'.val at ha
    unfold mpnAddr at ha
    exact absurd (Fin.ext (by split_ifs at ha; omega)) hne
  · rintro r w ℓ hb hrf
    have := idx hb
    rcases mpNg_rf.1 hrf with ⟨-, h1, h2, -⟩ | ⟨-, h1, h2, -⟩ <;> omega
  · rintro w r ℓ hb ⟨hW, hw, ⟨w', -, hc⟩ | hi⟩
    · exact hc
    · exact absurd (hhb hb (((mpNf_byte (s := s) (src := src) w ℓ).1 hw).trans
        ((mpNf_byte (s := s) (src := src) r ℓ).1 hi.2.1).symm)) (lt_asymm (hinit hi hW hw))
  · refine coLoc_of_rank (fun _ => rfl) (mpNg s n src fl).HsaHB (fun _ _ h => h)
      (fun e => rk e.val) ?_
    rintro a b he (h | h | h | ⟨-, hw, ⟨w, -, h⟩ | ⟨hr, hn⟩⟩)
    · exact hhb h he
    · exact hrf h
    · exact h.elim
    · exact h.elim
    · change mpnAddr n a.val = mpnAddr n b.val at he
      exact hinit ⟨hr, (mpNf_byte (s := s) (src := src) a _).2 rfl, hn⟩ hw
        ((mpNf_byte (s := s) (src := src) b _).2 he.symm)

/-- **`mpNf s n src` is consistent with `AMD`'s clauses when every payload read reads from its
producer write**, for every scope `s`, every `n` and every such `src`: `mpNg_amd` at the flag
source `true` (`mpNg_true`) and the rank the index of the event, which happens-before
(`mpNf_hb`) and reads-from increase, with no read of the initial value (`mpNf_no_init`); not by
evaluation. At CTA scope this is not a defined outcome: the member has races
(`mpNf_cta_race`). -/
theorem mpNf_amd (h : ∀ i < n, src i = true) : (mpNf s n src).AMDConsistent :=
  mpNg_amd (fl := true) (fun i => i) (fun hb _ => mpNf_hb hb)
    (fun hrf => by rcases mpNf_rf.1 hrf with ⟨h1, h2, -⟩ | ⟨-, h1, h2, -⟩ <;> (show _ < _; omega))
    (fun hi _ _ => absurd hi (mpNf_no_init h _ _))

/-- **`mpNs s n` is consistent with `AMD`'s clauses, for every scope `s` and every `n`**: the
acyclicity, coherence and per-byte clauses from the rank `mpNs_hb` (the index of the event), not by
evaluation. At CTA scope this is not a defined outcome: the candidate has races
(`mpNf_cta_race`). -/
theorem mpNs_amd : (mpNs s n).AMDConsistent :=
  mpNf_amd (s := s) (n := n) (src := fun _ => true) (fun _ _ => rfl)

/-- **The release `n` synchronizes with the acquire `n + 1` at system scope** (`Cand.HsaSSO`) in
`mpNf .sys n src`, for every `n` and sources: strong release and acquire of the flag byte,
inclusive scopes, and the acquire reads from the release. -/
theorem mpNf_sso (n : ℕ) (src : ℕ → Bool) :
    (mpNf .sys n src).HsaSSO (⟨n, by omega⟩ : Fin (2 * n + 2)) ⟨n + 1, by omega⟩ := by
  refine ⟨(mpNf_isWrite _).2 (le_refl n), ?_, ?_, (mpNf_isRead _).2 (Nat.lt_succ_self n), ?_, ?_,
    ⟨?_, rfl⟩, ⟨trivial, trivial⟩, n, Or.inl (Or.inl ⟨rfl, rfl, rfl⟩)⟩
  · show mpnSem n n ≠ .weak; simp [mpnSem]
  · show mpnSem n n = .release ∨ mpnSem n n = .acqRel ∨ mpnSem n n = .sc; simp [mpnSem]
  · show mpnSem n (n + 1) ≠ .weak; simp [mpnSem]
  · show mpnSem n (n + 1) = .acquire ∨ mpnSem n (n + 1) = .acqRel ∨ mpnSem n (n + 1) = .sc
    simp [mpnSem]
  · show mpnAddr n n = mpnAddr n (n + 1); simp [mpnAddr]

/-- **The release `n` synchronizes with the acquire `n + 1` at system scope** (`Cand.HsaSSO`), for
every `n`: strong release and acquire of the flag byte, inclusive scopes, and the acquire reads
from the release. -/
theorem mpN_sso (n : ℕ) :
    (mpNs .sys n).HsaSSO (⟨n, by omega⟩ : Fin (2 * n + 2)) ⟨n + 1, by omega⟩ :=
  mpNf_sso n (fun _ => true)

/-- **The write `i` happens before the read `i + (n + 2)` at system scope** in `mpNf .sys n src`,
for every `n`, sources and `i < n`: program order to the release, `mpNf_sso`, program order from
the acquire. -/
theorem mpNf_hb_sys (n : ℕ) (src : ℕ → Bool) (i : Fin n) :
    (mpNf .sys n src).HsaHB (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ⟨i.val + (n + 2), by omega⟩ := by
  have h1 : (mpNf .sys n src).HsaStep (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ⟨n, by omega⟩ :=
    Or.inl ⟨i.isLt, Or.inl (le_refl n)⟩
  have h3 : (mpNf .sys n src).HsaStep (⟨n + 1, by omega⟩ : Fin (2 * n + 2))
      ⟨i.val + (n + 2), by omega⟩ :=
    Or.inl ⟨(by omega : n + 1 < i.val + (n + 2)), Or.inr (le_refl (n + 1))⟩
  exact .head h1 (.head (Or.inr (Or.inl (mpNf_sso n src))) (.single h3))

/-- **The write `i` happens before the read `i + (n + 2)` at system scope**, for every `n` and
`i < n`: program order to the release, `mpN_sso`, program order from the acquire. -/
theorem mpN_hb (n : ℕ) (i : Fin n) :
    (mpNs .sys n).HsaHB (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ⟨i.val + (n + 2), by omega⟩ :=
  mpNf_hb_sys n (fun _ => true) i

/-- The certificate of `mpNs .sys n`: one pair per producer byte `i < n` (the write `i`, the read
`i + (n + 2)`, the byte `i`), each with the one-step witness of one chain at the generic endpoint
rule, as in `genStaged`. -/
def mpNStaged (n : ℕ) : StagedCert PTXVocab (Fin n) :=
  ⟨⟨fun _ => [.chain .generic], fun _ => List.cons_ne_nil _ _⟩⟩

/-- **`mpNStaged n`'s check passes at `AMD` on every member of the family at system scope, for
every `n`**: for every choice `src` of the payload sources, every program `P` that supplies
`mpNf .sys n src` at the launch `L` and every observations `O`, the one step of each pair `j < n`
(the write `j`, the read `j + (n + 2)`, the byte `j`), a chain at the generic endpoint rule, is
happens-before (`mpNf_hb_sys`), which is what `AMD.hbMeaning` reads a chain as. It needs no
consistency: the check passes at the members whose payload reads are stale too, which `AMD`'s
clauses refuse (`mpNf_sys_amd_iff`). -/
theorem mpNStaged_check_amd {P : Prog} {O : SpaceObs P} {L : Launch} (n : ℕ) (src : ℕ → Bool)
    (hP : P.cands L (mpNf .sys n src)) :
    (mpNStaged n).Check (AMD.hbMeaning P O) (⟨mpNf .sys n src, hP⟩ : (ptxSpace P O).Exec L)
      (fun j => (j.val, (⟨j.val, by omega⟩ : Fin (2 * n + 2)), ⟨j.val + (n + 2), by omega⟩)) :=
  fun j => .cons (mpNf_hb_sys n src j) (.nil _)

/-- **`staged_noReadStale` at `AMD` on every member of the message-passing family at system scope,
through every observations `O`**: for every `n`, sources `src`, program `P` that supplies
`mpNf .sys n src` at the launch `L` and observations `O`, when `AMD`'s clauses admit the member:
D1's laws of `AMD P O` at `mpNStaged n`'s endpoints (`AMD.d1Laws`), `mpNStaged n`'s check through
`AMD.hbMeaning P O` (`mpNStaged_check_amd`), and by `staged_noReadStale` that the read `i + (n + 2)`
does not read the byte `i` from before the write `i`, for every `i < n`. -/
theorem mpNf_staged_amd {P : Prog} (O : SpaceObs P) {L : Launch} (n : ℕ) (src : ℕ → Bool)
    (hP : P.cands L (mpNf .sys n src)) (hX : (mpNf .sys n src).AMDConsistent) :
    D1Laws (AMD P O) (mpNStaged n).order.endpoints ∧
      (mpNStaged n).Check (AMD.hbMeaning P O) (⟨mpNf .sys n src, hP⟩ : (ptxSpace P O).Exec L)
        (fun j => (j.val, (⟨j.val, by omega⟩ : Fin (2 * n + 2)), ⟨j.val + (n + 2), by omega⟩)) ∧
      ∀ i : Fin n, ¬ (⟨mpNf .sys n src, hP⟩ : (ptxSpace P O).Exec L).1.ReadsBefore
        (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2)) ⟨i.val, by omega⟩ i.val :=
  have h : D1Laws (AMD P O) (mpNStaged n).order.endpoints := AMD.d1Laws _
  ⟨h, mpNStaged_check_amd n src hP, staged_noReadStale (mpNStaged n) (AMD.hbMeaning P O)
    (fun _ _ h => by simp [mpNStaged] at h) (fun _ => ⟨_, rfl⟩)
    (⟨mpNf .sys n src, hP⟩ : (ptxSpace P O).Exec L) hX _ (mpNStaged_check_amd n src hP)⟩

/-- **`staged_noReadStale` at `AMD` on every member of the message-passing family at system scope,
for every `n`**: for every choice `src` of the payload sources, every program `P` that supplies
`mpNf .sys n src` at the launch `L` and every launch, when `AMD`'s clauses
admit the member, `mpNStaged n`'s check passes on it for every pair, from the derived happens-before
`mpNf_hb_sys` (`mpNStaged_check_amd`), so the read `i + (n + 2)` does not read the byte `i` from
before the write `i`, for every `i < n` (`mpNf_staged_amd` at `obs P`). It covers `mpNf .sys n`,
not every program; its program `mpNProg .sys n` is well defined (`mpNProg_sys_wellDefined`). -/
theorem mpNf_noReadStale_amd {P : Prog} {L : Launch} (n : ℕ) (src : ℕ → Bool)
    (hP : P.cands L (mpNf .sys n src)) (hX : (mpNf .sys n src).AMDConsistent) (i : Fin n) :
    ¬ (⟨mpNf .sys n src, hP⟩ : (ptxSpace P (obs P)).Exec L).1.ReadsBefore
      (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2)) ⟨i.val, by omega⟩ i.val :=
  (mpNf_staged_amd (obs P) n src hP hX).2.2 i

/-- **`staged_noReadStale` at `AMD` on the one candidate with fixed sources, `mpNs .sys n`, for
every `n`**, the one candidate of `prog (mpNs .sys n)`: `mpNf_noReadStale_amd` at the sources
`fun _ => true` (`mpNs_eq`), so at every launch the read `i + (n + 2)` does not read the byte `i`
from before the write `i`. It covers that one candidate only, whose reads-from alone gives the
conclusion (each payload read reads from its producer write and coherence is empty); for every
member of the family see `mpNf_noReadStale_amd`. -/
theorem mpN_noReadStale_amd (n : ℕ) (L : Launch) (i : Fin n) :
    ¬ (⟨mpNs .sys n, rfl⟩ : (ptxSpace (prog (mpNs .sys n)) (obs _)).Exec L).1.ReadsBefore
      (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2)) ⟨i.val, by omega⟩ i.val :=
  mpNf_noReadStale_amd (P := prog (mpNs .sys n)) (L := L) n (fun _ => true) rfl
    (mpNs_amd (s := .sys) (n := n)) i

/-- **The labels of `mpF` are those of `mpNs .sys 1`**, at each of the four events (`decide`). -/
theorem mpF_lab_eq_mpNs (i : Fin 4) : mpF.lab i = (mpNs .sys 1).lab i := by
  revert i
  decide

/-- **The program order of `mpF` is that of `mpNs .sys 1`**, at every two events (`decide`). -/
theorem mpF_po_iff_mpNs (a b : Fin 4) : mpF.po a b ↔ (mpNs .sys 1).po a b := by
  revert a b
  decide

/-- **The reads-from of `mpF` is that of `mpNs .sys 1`**, at every two events and every byte. -/
theorem mpF_rf_iff_mpNs (w r : Fin 4) (ℓ : ℕ) : mpF.rf w r ℓ ↔ (mpNs .sys 1).rf w r ℓ := by
  fin_cases w <;> fin_cases r <;> simp

/-- **`mpF` is the member `mpNs .sys 1` of the family**: GPUCoreTest/AMDContract.lean's message
passing through a flag has the events (`Fin 4`), labels (`mpF_lab_eq_mpNs`), program order
(`mpF_po_iff_mpNs`), reads-from (`mpF_rf_iff_mpNs`), coherence, Fence-SC order and dependencies
(all empty in both) of `mpNs .sys 1`. It is one equation between two candidates. The two are equal
but not by definition (`rfl` fails): `mpF` lists its labels and relations event by event and
`mpNs` computes them from the index. -/
theorem mpF_eq_mpNs : mpF = mpNs .sys 1 := by
  show (⟨Fin 4, mpF.lab, mpF.po, mpF.rf, fun _ _ => False, fun _ _ => False, fun _ _ => False,
      fun _ _ => False⟩ : Cand) = ⟨Fin 4, (mpNs .sys 1).lab, (mpNs .sys 1).po, (mpNs .sys 1).rf,
      fun _ _ => False, fun _ _ => False, fun _ _ => False, fun _ _ => False⟩
  rw [show mpF.lab = (mpNs .sys 1).lab from funext mpF_lab_eq_mpNs,
    show mpF.po = (mpNs .sys 1).po from
      funext fun a => funext fun b => propext (mpF_po_iff_mpNs a b),
    show mpF.rf = (mpNs .sys 1).rf from
      funext fun w => funext fun r => funext fun ℓ => propext (mpF_rf_iff_mpNs w r ℓ)]

/-- **A read of `mpF` reads a byte from before a write exactly when it does in `mpNs .sys 1`**,
for every two events `r`, `w` and byte `ℓ`: `ReadsBefore` reads the labels, reads-from and
coherence, which the two candidates share (`mpF_lab_eq_mpNs`, `mpF_rf_iff_mpNs`; coherence is
empty in both). -/
theorem mpF_readsBefore_iff (r w : Fin 4) (ℓ : ℕ) :
    mpF.ReadsBefore r w ℓ ↔ (mpNs .sys 1).ReadsBefore r w ℓ := by
  unfold Cand.ReadsBefore Cand.ReadsInit
  rw [show mpF.lab = (mpNs .sys 1).lab from funext mpF_lab_eq_mpNs,
    show mpF.rf = (mpNs .sys 1).rf from
      funext fun w => funext fun r => funext fun ℓ => propext (mpF_rf_iff_mpNs w r ℓ)]

/-- **The read 3 of `mpF` does not read the byte 0 from before the write 0**, at every launch: it
restates the proposition of GPUCoreTest/AMDContract.lean's `mpF_noReadStale_amd`, and its proof
is `mpF_noReadStale_amd` (the one-step witness of `genStaged` through `staged_noReadStale`). The
route through the family, `mpN_noReadStale_amd` at `n = 1` and `i = 0` with `mpF_readsBefore_iff`,
is the `example` after it. It covers the one candidate `mpF`. -/
theorem mpF_noReadStale_of_mpN (L : Launch) :
    ¬ (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L).1.ReadsBefore
      (3 : Fin 4) (0 : Fin 4) 0 :=
  mpF_noReadStale_amd L

/-- `mpF_noReadStale_amd`'s proposition through the family: `mpN_noReadStale_amd` at `n = 1` and
`i = 0`, through `mpF_readsBefore_iff`. -/
example (L : Launch) :
    ¬ (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L).1.ReadsBefore
      (3 : Fin 4) (0 : Fin 4) 0 :=
  fun h => mpN_noReadStale_amd 1 L ⟨0, by omega⟩ ((mpF_readsBefore_iff _ _ _).1 h)

/-- **A payload read of the initial value is stale**, at every scope, for every `n`, sources,
flag source and `i < n` with `src i` false: the read `i + (n + 2)` of `mpNg s n src fl` reads the
byte `i` from before the write `i` (`ReadsBefore`, by its initial-value case), whatever the flag
read reads. -/
theorem mpNg_readsBefore {fl : Bool} {i : Fin n} (hi : src i.val = false) :
    (mpNg s n src fl).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))
      ⟨i.val, by omega⟩ i.val := by
  refine ⟨(mpNf_isWrite (s := s) (src := src) (⟨i.val, by omega⟩ : Fin (2 * n + 2))).2
      (show i.val ≤ n by omega), (mpNf_byte (s := s) (src := src) _ _).2 ?_,
    Or.inr ⟨(mpNf_isRead (s := s) (src := src) (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))).2
      (show n < i.val + (n + 2) by omega), (mpNf_byte (s := s) (src := src) _ _).2 ?_, ?_⟩⟩
  · show mpnAddr n i.val = i.val
    unfold mpnAddr; split_ifs <;> omega
  · show mpnAddr n (i.val + (n + 2)) = i.val
    unfold mpnAddr; split_ifs <;> omega
  · intro w h
    rcases mpNg_rf.1 h with ⟨-, -, h2, -⟩ | ⟨hs, -, h2, -⟩
    · have h2' : i.val + (n + 2) = n + 1 := h2
      omega
    · have e : w.val = i.val := by
        have h2' : i.val + (n + 2) = w.val + (n + 2) := h2
        omega
      rw [e, hi] at hs
      exact absurd hs (by decide)

/-- **A payload read of the initial value is stale**, at every scope, for every `n`, sources and
`i < n` with `src i` false: the read `i + (n + 2)` reads the byte `i` from before the write `i`
(`ReadsBefore`, by its initial-value case: it has no reads-from source). -/
theorem mpNf_readsBefore {i : Fin n} (hi : src i.val = false) :
    (mpNf s n src).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2)) ⟨i.val, by omega⟩
      i.val :=
  mpNg_readsBefore (s := s) (n := n) (src := src) (fl := true) hi

/-- **At system scope the members consistent with `AMD`'s clauses are exactly those whose payload
reads all read from the producer writes**, for every `n` and sources: such a member is consistent
(`mpNf_amd`), and a member with a payload read `i` of the initial value is not, since the write `i`
happens before the
read `i + (n + 2)` (`mpNf_hb_sys`), which reads from before it (`mpNf_readsBefore`), against the
load-value clause. -/
theorem mpNf_sys_amd_iff (n : ℕ) (src : ℕ → Bool) :
    (mpNf .sys n src).AMDConsistent ↔ ∀ i < n, src i = true := by
  refine ⟨fun hX i hi => ?_, mpNf_amd⟩
  cases hs : src i
  · exact absurd (mpNf_readsBefore (s := .sys) (i := ⟨i, hi⟩) hs)
      (hX.2.2.2.2.1.2 _ _ _ (mpNf_hb_sys n src ⟨i, hi⟩))
  · rfl

/-- At CTA scope `mpNf .cta n src` has no synchronization, for every `n` and sources: its release
and acquire are in different CTAs, so the scopes are not inclusive. -/
theorem mpNf_cta_no_sso (a b : (mpNf .cta n src).E) : ¬ (mpNf .cta n src).HsaSSO a b := by
  rintro ⟨-, -, ha, -, -, hb, -, ⟨hi, -⟩, -⟩
  change mpnSem n a.val = .release ∨ mpnSem n a.val = .acqRel ∨ mpnSem n a.val = .sc at ha
  change mpnSem n b.val = .acquire ∨ mpnSem n b.val = .acqRel ∨ mpnSem n b.val = .sc at hb
  change ((0 : ℕ) = 0 ∧ (0 : ℕ) = 0) ∧ mpnThread n a.val = mpnThread n b.val at hi
  unfold mpnSem at ha hb
  unfold mpnThread at hi
  split_ifs at ha hb hi <;> simp_all

/-- At CTA scope `mpNs .cta n` has no synchronization: its release and acquire are in different
CTAs, so the scopes are not inclusive. -/
theorem mpNcta_no_sso (a b : (mpNs .cta n).E) : ¬ (mpNs .cta n).HsaSSO a b :=
  mpNf_cta_no_sso (n := n) (src := fun _ => true) a b

/-- **The write `i` does not happen before the read `i + (n + 2)` at CTA scope**, for every `n`,
sources and `i < n` (without synchronization happens-before is program order, `hb_po`, which does
not cross threads), so the check's witness of `mpNf_noReadStale_amd` fails there. -/
theorem mpNf_cta_not_hb (n : ℕ) (src : ℕ → Bool) (i : Fin n) :
    ¬ (mpNf .cta n src).HsaHB (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ⟨i.val + (n + 2), by omega⟩ :=
  fun h => by
    have := hb_po mpNf_cta_no_sso (mpNg_noBar (fl := true)) mpNf_wf.2.2.2.2.2.2.1 h
    obtain ⟨-, h | h⟩ := this
    · exact absurd h (by show ¬ i.val + (n + 2) ≤ n; omega)
    · exact absurd h (by show ¬ n + 1 ≤ i.val; have := i.isLt; omega)

/-- **The negative instance at CTA scope**, for every `n` and `i < n`: the write `i` does not
happen before the read `i + (n + 2)` in `mpNs .cta n` (without synchronization happens-before is
program order, `hb_po`, which does not cross threads), so the check's witness of
`mpN_noReadStale_amd` fails there. -/
theorem mpNcta_not_hb (n : ℕ) (i : Fin n) :
    ¬ (mpNs .cta n).HsaHB (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ⟨i.val + (n + 2), by omega⟩ :=
  mpNf_cta_not_hb n (fun _ => true) i

/-- Two events of `mpNf s n src` in program order access different bytes, for every scope, `n`
and sources: each thread accesses each byte once. -/
theorem mpNf_po_addr {a b : (mpNf s n src).E} (h : (mpNf s n src).po a b) :
    mpnAddr n a.val ≠ mpnAddr n b.val := by
  obtain ⟨hab, h⟩ := h
  have := b.isLt
  unfold mpnAddr; split_ifs <;> omega

/-- The rank of the per-byte clause of `mpNf .cta n src` at `AMD` and of SC per location of
`mpNf s n src` at `PTX95`, at the event `i`: 0 at a payload read `i ≥ n + 2` of the initial value
(`src (i - (n + 2))` false), `i + 1` at every other event. -/
def mpnRank (n : ℕ) (src : ℕ → Bool) (i : ℕ) : ℕ :=
  if n + 2 ≤ i ∧ src (i - (n + 2)) = false then 0 else i + 1

/-- The rank `mpnRank n src i` is `i + 1` off the payload reads of the initial value, for every `n`,
sources and `i`. -/
theorem mpnRank_of_src {i : ℕ} (h : i < n + 2 ∨ src (i - (n + 2)) = true) :
    mpnRank n src i = i + 1 := by
  unfold mpnRank
  refine ite_eq_right ?_
  rintro ⟨h1, h2⟩
  rcases h with h | h
  · omega
  · rw [h] at h2; exact absurd h2 (by decide)

/-- The rank `mpnRank n src i` is 0 at a payload read of the initial value, for every `n`, sources
and `i`. -/
theorem mpnRank_of_init {i : ℕ} (h : n + 2 ≤ i) (hs : src (i - (n + 2)) = false) :
    mpnRank n src i = 0 := by
  unfold mpnRank
  exact ite_eq_left ⟨h, hs⟩

/-- **The rank `mpnRank` increases along reads-from of `mpNf s n src`**, for every scope `s`, `n`,
sources `src` and byte `ℓ`: the flag edge from the release `n` to the acquire `n + 1`, and the edge
from a write `i < n` to the read `i + (n + 2)`, whose source `src i` holds, both from the rank
`i + 1` of their events. -/
theorem mpnRank_rf {a b : (mpNf s n src).E} {ℓ : ℕ} (h : (mpNf s n src).rf a b ℓ) :
    mpnRank n src a.val < mpnRank n src b.val := by
  rcases mpNf_rf.1 h with ⟨h1, h2, -⟩ | ⟨hs, h1, h2, -⟩
  · rw [mpnRank_of_src (i := a.val) (Or.inl (by omega)),
      mpnRank_of_src (i := b.val) (Or.inl (by omega))]
    omega
  · have e : b.val - (n + 2) = a.val := by omega
    rw [mpnRank_of_src (i := a.val) (Or.inl (by omega)),
      mpnRank_of_src (i := b.val) (Or.inr (by rw [e]; exact hs))]
    omega

/-- **The rank `mpnRank` puts a read of the initial value of `mpNf s n src` before every write of
its byte**, for every scope `s`, `n`, sources `src` and byte `ℓ`: a read `a` that reads `ℓ` from the
initial value (`Cand.ReadsInit`) is not the acquire, which reads from the release, so it is a
payload read `i + (n + 2)` with `src i` false, at the rank 0, and a write `b` of `ℓ` has the rank
`b + 1`. -/
theorem mpnRank_init {a b : (mpNf s n src).E} {ℓ : ℕ} (ha : (mpNf s n src).ReadsInit a ℓ)
    (hw : ((mpNf s n src).lab b).IsWrite) (hb : ((mpNf s n src).lab b).Byte ℓ) :
    mpnRank n src a.val < mpnRank n src b.val := by
  obtain ⟨hr, haℓ, hn⟩ := ha
  have hra := (mpNf_isRead a).1 hr
  have hwb := (mpNf_isWrite b).1 hw
  have ea := (mpNf_byte a ℓ).1 haℓ
  have eb := (mpNf_byte b ℓ).1 hb
  have hlt := a.isLt
  by_cases h1 : a.val = n + 1
  · exact absurd
      (mpNf_rf.2 (Or.inl ⟨rfl, h1, by unfold mpnAddr at ea; split_ifs at ea <;> omega⟩))
      (hn ⟨n, by omega⟩)
  · have e1 : mpnAddr n a.val = a.val - (n + 2) := by unfold mpnAddr; split_ifs <;> omega
    have e2 : mpnAddr n b.val = b.val := by unfold mpnAddr; split_ifs; omega
    have hs : src (a.val - (n + 2)) = false := by
      by_contra hs
      apply hn b
      refine mpNf_rf.2 (Or.inr ⟨?_, by omega, by omega, by omega⟩)
      have e3 : b.val = a.val - (n + 2) := by omega
      rw [e3]; simpa using hs
    rw [mpnRank_of_init (i := a.val) (by omega) hs,
      mpnRank_of_src (i := b.val) (Or.inl (by omega))]
    omega

/-- **At CTA scope every member of the family is consistent with `AMD`'s clauses**, for every `n`
and every choice `src` of the payload sources, a payload read of the initial value included:
without synchronization happens-before is program order (`hb_po`), which joins no two events of one
byte (`mpNf_po_addr`), so the load-value clause holds, and the per-byte clause from the rank
`mpnRank`, which puts a payload read of the initial value before the write of its byte. Consistent
is not defined: every member has races (`mpNf_cta_race`), so `AMD` leaves the program
`mpNProg .cta n` undefined at every launch (`mpNProg_cta_not_wellDefined`). -/
theorem mpNf_cta_amd (n : ℕ) (src : ℕ → Bool) : (mpNf .cta n src).AMDConsistent := by
  have hpo : ∀ {a b}, (mpNf .cta n src).HsaHB a b → (mpNf .cta n src).po a b :=
    fun h => hb_po mpNf_cta_no_sso (mpNg_noBar (fl := true)) mpNf_wf.2.2.2.2.2.2.1 h
  refine ⟨mpNf_wf, coTotal_of mpNf_size ?_, fun _ _ h => h.elim,
    fun a h => lt_irrefl _ (mpNf_hb h), ⟨?_, ?_⟩,
    coOrder_of_empty fun _ _ h => h, ?_, singleCopy_of_size_one mpNf_wf (fun _ h => h) mpNf_size⟩
  · intro w w' hne hw hw' ha
    have h1 := (mpNf_isWrite w).1 hw
    have h2 := (mpNf_isWrite w').1 hw'
    change mpnAddr n w.val = mpnAddr n w'.val at ha
    unfold mpnAddr at ha
    exact absurd (Fin.ext (by split_ifs at ha; omega)) hne
  · rintro r w ℓ hb hrf
    have := mpNf_hb hb
    rcases mpNf_rf.1 hrf with ⟨h1, h2, -⟩ | ⟨-, h1, h2, -⟩ <;> omega
  · rintro w r ℓ hb ⟨-, hw, hrb⟩
    rcases hrb with ⟨w', -, hc⟩ | ⟨-, hr, -⟩
    · exact hc
    · exact mpNf_po_addr (hpo hb) (((mpNf_byte w ℓ).1 hw).trans ((mpNf_byte r ℓ).1 hr).symm)
  · refine coLoc_of_rank mpNf_size (mpNf .cta n src).po (fun _ _ h => hpo h)
      (fun e => mpnRank n src e.val) ?_
    rintro a b he (h | hrf | h | ⟨-, hw, ⟨w, -, h⟩ | ⟨hr, hn⟩⟩)
    · exact absurd he (mpNf_po_addr h)
    · exact mpnRank_rf hrf
    · exact h.elim
    · exact h.elim
    · change mpnAddr n a.val = mpnAddr n b.val at he
      exact mpnRank_init ⟨hr, (mpNf_byte a _).2 rfl, hn⟩ hw ((mpNf_byte b _).2 he.symm)

/-- **The negative control at CTA scope: a stale payload read consistent with `AMD`'s clauses**,
for every `n`, sources and `i < n` with `src i` false: `mpNf .cta n src` is consistent with `AMD`'s
clauses (`mpNf_cta_amd`) and its read `i + (n + 2)` reads the byte `i` from before the write `i`
(`mpNf_readsBefore`). It is no defined outcome: the write `i` and that read race
(`mpNf_cta_race_at`), so `AMD` leaves the program `mpNProg .cta n`, which supplies the member,
undefined at every launch (`mpNProg_cta_not_wellDefined`). -/
theorem mpNf_cta_stale (n : ℕ) (src : ℕ → Bool) (i : Fin n) (hi : src i.val = false) :
    (mpNf .cta n src).AMDConsistent ∧
      (mpNf .cta n src).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))
        ⟨i.val, by omega⟩ i.val :=
  ⟨mpNf_cta_amd n src, mpNf_readsBefore hi⟩

/-- **Every event of `mpNg s n src fl` is reached** (`Replay.Reached` at `Cand.PreservedRfBar`),
for every scope `s`, `n`, sources `src`, flag source `fl` and event: as for `mpNf_reached`, program
order and reads-from increase the event's index and no event is a barrier wait. -/
theorem mpNg_reached {fl : Bool} (e : (mpNg s n src fl).E) :
    Replay.Reached (mpNg s n src fl).PreservedRfBar e :=
  (mpNg s n src fl).reached_of_order (fun e => e.val) (fun _ _ h => h.1)
    (fun w r ℓ h => by rcases mpNg_rf.1 h with ⟨-, h1, h2, -⟩ | ⟨-, h1, h2, -⟩ <;> omega)
    (fun _ b h => absurd h.wait (by
      show mpnKind n b.val ≠ .barWait
      unfold mpnKind; split_ifs <;> simp))
    (fun _ _ h => h.elim False.elim False.elim) (fun _ => Set.toFinite _) e

/-- **Every event of `mpNf s n src` is reached** (`Replay.Reached` at `Cand.PreservedRfBar`), for
every scope `s`, every `n`, every choice `src` of the payload sources and every event: program
order and reads-from increase the event's index and no event is a barrier wait, so
`Cand.reached_of_order` applies at the index. -/
theorem mpNf_reached (e : (mpNf s n src).E) : Replay.Reached (mpNf s n src).PreservedRfBar e :=
  mpNg_reached (s := s) (n := n) (src := src) (fl := true) e

/-- **At CTA scope the write `i` and the read `i + (n + 2)` race** (the body of `Cand.HsaRace` at
this pair and the byte `i`), for every `n`, every choice `src` of the payload sources and every
`i < n`: they conflict at the byte `i` (the write writes it), both are reached (`mpNf_reached`),
neither happens before the other (`mpNf_cta_not_hb`, and backwards the rank `mpNf_hb`) and the
write is weak, so they are not exempt. The source does not matter: the pair races whether the read
reads from the write (`src i`) or the initial value. -/
theorem mpNf_cta_race_at (n : ℕ) (src : ℕ → Bool) (i : Fin n) :
    ((mpNf .cta n src).Conflict (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ⟨i.val + (n + 2), by omega⟩
        i.val ∧
      Replay.Reached (mpNf .cta n src).PreservedRfBar (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ∧
      Replay.Reached (mpNf .cta n src).PreservedRfBar
        (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))) ∧
    ¬ (mpNf .cta n src).HsaHB (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ⟨i.val + (n + 2), by omega⟩ ∧
    ¬ (mpNf .cta n src).HsaHB (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2)) ⟨i.val, by omega⟩ ∧
    ¬ (mpNf .cta n src).HsaExempt (⟨i.val, by omega⟩ : Fin (2 * n + 2))
      ⟨i.val + (n + 2), by omega⟩ := by
  have hi := i.isLt
  refine ⟨⟨⟨Fin.ne_of_val_ne (by show i.val ≠ i.val + (n + 2); omega), (mpNf_byte _ _).2 ?_,
    (mpNf_byte _ _).2 ?_, Or.inl ((mpNf_isWrite _).2 (show i.val ≤ n by omega))⟩,
    mpNf_reached _, mpNf_reached _⟩, mpNf_cta_not_hb n src i,
    fun h => absurd (mpNf_hb h) (by show ¬ i.val + (n + 2) < i.val; omega), fun h => h.1 ?_⟩
  · show mpnAddr n i.val = i.val
    unfold mpnAddr; split_ifs <;> omega
  · show mpnAddr n (i.val + (n + 2)) = i.val
    unfold mpnAddr; split_ifs <;> omega
  · show mpnSem n i.val = .weak
    unfold mpnSem; split_ifs <;> first | rfl | omega

/-- **At CTA scope the release `n` and the acquire `n + 1` race** (the body of `Cand.HsaRace` at
this pair and the flag byte `n`), for every `n` and every choice `src` of the payload sources: they
conflict at the byte `n` (the release writes it), both are reached (`mpNf_reached`), the release
does not happen before the acquire (without synchronization happens-before is program order,
`hb_po`, which does not cross threads), the acquire not before the release (the rank `mpNf_hb`),
and they are strong but in different CTAs, so their scopes are not inclusive and they are not
exempt. -/
theorem mpNf_cta_flag_race_at (n : ℕ) (src : ℕ → Bool) :
    ((mpNf .cta n src).Conflict (⟨n, by omega⟩ : Fin (2 * n + 2)) ⟨n + 1, by omega⟩ n ∧
      Replay.Reached (mpNf .cta n src).PreservedRfBar (⟨n, by omega⟩ : Fin (2 * n + 2)) ∧
      Replay.Reached (mpNf .cta n src).PreservedRfBar (⟨n + 1, by omega⟩ : Fin (2 * n + 2))) ∧
    ¬ (mpNf .cta n src).HsaHB (⟨n, by omega⟩ : Fin (2 * n + 2)) ⟨n + 1, by omega⟩ ∧
    ¬ (mpNf .cta n src).HsaHB (⟨n + 1, by omega⟩ : Fin (2 * n + 2)) ⟨n, by omega⟩ ∧
    ¬ (mpNf .cta n src).HsaExempt (⟨n, by omega⟩ : Fin (2 * n + 2)) ⟨n + 1, by omega⟩ := by
  refine ⟨⟨⟨Fin.ne_of_val_ne (by show n ≠ n + 1; omega), (mpNf_byte _ _).2 ?_,
    (mpNf_byte _ _).2 ?_, Or.inl ((mpNf_isWrite _).2 (le_refl n))⟩, mpNf_reached _,
    mpNf_reached _⟩, fun h => ?_, fun h => absurd (mpNf_hb h) (by show ¬ n + 1 < n; omega),
    fun h => ?_⟩
  · show mpnAddr n n = n
    unfold mpnAddr; split_ifs <;> omega
  · show mpnAddr n (n + 1) = n
    unfold mpnAddr; split_ifs <;> omega
  · obtain ⟨-, h | h⟩ := hb_po mpNf_cta_no_sso (mpNg_noBar (fl := true)) mpNf_wf.2.2.2.2.2.2.1 h
    · exact absurd h (by show ¬ n + 1 ≤ n; omega)
    · exact absurd h (by show ¬ n + 1 ≤ n; omega)
  · obtain ⟨-, -, -, hi, -⟩ := h
    change ((0 : ℕ) = 0 ∧ (0 : ℕ) = 0) ∧ mpnThread n n = mpnThread n (n + 1) at hi
    have h2 := hi.2
    unfold mpnThread at h2
    split_ifs at h2 <;> omega

/-- **At CTA scope every member of the family has a race of `AMD`** (`Cand.HsaRace`), for every
`n`, `n = 0` included, and every choice `src` of the payload sources: the release `n` and the
acquire `n + 1` race (`mpNf_cta_flag_race_at`); when `0 < n` each payload pair races too
(`mpNf_cta_race_at`). -/
theorem mpNf_cta_race (n : ℕ) (src : ℕ → Bool) : (mpNf .cta n src).HsaRace :=
  ⟨_, _, _, mpNf_cta_flag_race_at n src⟩

/-- **`AMD` leaves the program `mpNProg .cta n` undefined at every launch**, for every `n` and
every launch `L`: its member `mpNf .cta n (fun _ => true)` is consistent with `AMD`'s clauses
(`mpNf_cta_amd`) and has a race (`mpNf_cta_race`), so `AMDWellDefined` fails. So the members that
`mpNf_cta_amd` and `mpNf_cta_stale` show consistent are no defined outcome. -/
theorem mpNProg_cta_not_wellDefined (n : ℕ) (L : Launch) : ¬ AMDWellDefined (mpNProg .cta n) L :=
  fun h => (h _ ⟨fun _ => true, rfl⟩ (mpNf_cta_amd n _)).1 (mpNf_cta_race n _)

/-- **At system scope no member of the family has a race of `AMD`**, for every `n` and every
choice `src` of the payload sources, consistent with `AMD`'s clauses or not: two conflicting events
share a byte, so they are the write `i` and the read `i + (n + 2)` for an `i < n`, ordered by
happens-before (`mpNf_hb_sys`), or the release `n` and the acquire `n + 1`, which synchronize
(`mpNf_sso`). -/
theorem mpNf_sys_no_race (n : ℕ) (src : ℕ → Bool) : ¬ (mpNf .sys n src).HsaRace := by
  rintro ⟨⟨a, ha'⟩, ⟨b, hb'⟩, ℓ, ⟨⟨hne, ha, hb, -⟩, -, -⟩, hab, hba, -⟩
  have ea := (mpNf_byte _ ℓ).1 ha
  have eb := (mpNf_byte _ ℓ).1 hb
  change mpnAddr n a = ℓ at ea
  change mpnAddr n b = ℓ at eb
  have hne' : a ≠ b := fun h => hne (Fin.ext h)
  by_cases h1 : a < n ∧ b = a + (n + 2)
  · obtain ⟨h1, rfl⟩ := h1
    exact hab (mpNf_hb_sys n src ⟨a, h1⟩)
  by_cases h2 : b < n ∧ a = b + (n + 2)
  · obtain ⟨h2, rfl⟩ := h2
    exact hba (mpNf_hb_sys n src ⟨b, h2⟩)
  by_cases h3 : a = n ∧ b = n + 1
  · obtain ⟨rfl, rfl⟩ := h3
    exact hab (.single (Or.inr (Or.inl (mpNf_sso _ src))))
  by_cases h4 : b = n ∧ a = n + 1
  · obtain ⟨rfl, rfl⟩ := h4
    exact hba (.single (Or.inr (Or.inl (mpNf_sso _ src))))
  unfold mpnAddr at ea eb
  split_ifs at ea eb <;> omega

/-- **`AMD` defines the program `mpNProg .sys n` at every launch** (`AMDWellDefined`), for every
`n` and every launch `L`: no member has a race (`mpNf_sys_no_race`) or an unaligned atomic (every
access has the size 1, `aligned_of_size_one`). -/
theorem mpNProg_sys_wellDefined (n : ℕ) (L : Launch) : AMDWellDefined (mpNProg .sys n) L := by
  rintro _ ⟨src, rfl⟩ -
  exact ⟨mpNf_sys_no_race n src, aligned_of_size_one mpNf_size⟩

/-! Instances: `mpNs_amd` at system scope with no producer byte and at CTA scope with three;
`mpN_hb` and `mpN_noReadStale_amd` at `n = 1` (`mpF`'s shape: the read 3 of the byte 0 after the
write 0, a four-event candidate) and at `n = 3`, `i = 2`; `mpNcta_not_hb` at `n = 1` and `n = 3`. -/

example : (mpNs .sys 0).AMDConsistent := mpNs_amd
example : (mpNs .cta 3).AMDConsistent := mpNs_amd
example : (mpNs .sys 1).HsaHB (0 : Fin 4) (3 : Fin 4) := mpN_hb 1 0
example : (mpNs .sys 3).HsaHB (2 : Fin 8) (7 : Fin 8) := mpN_hb 3 2
example (L : Launch) :
    ¬ (⟨mpNs .sys 1, rfl⟩ : (ptxSpace (prog (mpNs .sys 1)) (obs _)).Exec L).1.ReadsBefore
      (3 : Fin 4) (0 : Fin 4) 0 :=
  mpN_noReadStale_amd 1 L 0
example (L : Launch) :
    ¬ (⟨mpNs .sys 3, rfl⟩ : (ptxSpace (prog (mpNs .sys 3)) (obs _)).Exec L).1.ReadsBefore
      (7 : Fin 8) (2 : Fin 8) 2 :=
  mpN_noReadStale_amd 3 L 2
example : ¬ (mpNs .cta 1).HsaHB (0 : Fin 4) (3 : Fin 4) := mpNcta_not_hb 1 0
example : ¬ (mpNs .cta 3).HsaHB (2 : Fin 8) (7 : Fin 8) := mpNcta_not_hb 3 2

/-! Instances of `mpF`'s relation to `mpNs .sys 1`: the labels at the events 1 and 3, program
order from 0 to 1 and not from 1 to 2, reads-from of the byte 0 from 0 by 3 and not of the byte 1,
and the reads-before at the read 3 and the write 0 (byte 0) and at the read 2 and the write 1
(byte 1); and `mpF_noReadStale_of_mpN` at every launch. -/

example : mpF.lab 1 = (mpNs .sys 1).lab 1 := mpF_lab_eq_mpNs 1
example : mpF.lab 3 = (mpNs .sys 1).lab 3 := mpF_lab_eq_mpNs 3
example : mpF.po 0 1 ↔ (mpNs .sys 1).po 0 1 := mpF_po_iff_mpNs 0 1
example : mpF.po 1 2 ↔ (mpNs .sys 1).po 1 2 := mpF_po_iff_mpNs 1 2
example : mpF.rf 0 3 0 ↔ (mpNs .sys 1).rf 0 3 0 := mpF_rf_iff_mpNs 0 3 0
example : mpF.rf 0 3 1 ↔ (mpNs .sys 1).rf 0 3 1 := mpF_rf_iff_mpNs 0 3 1
example : mpF.ReadsBefore 3 0 0 ↔ (mpNs .sys 1).ReadsBefore 3 0 0 := mpF_readsBefore_iff 3 0 0
example : mpF.ReadsBefore 2 1 1 ↔ (mpNs .sys 1).ReadsBefore 2 1 1 := mpF_readsBefore_iff 2 1 1
example (L : Launch) :
    ¬ (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L).1.ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  mpF_noReadStale_of_mpN L

/-! Instances of the family, at `n = 1` and `n = 3`: `mpNProg_cands` (the program supplies a member
with a payload read of the initial value); `mpNf_wf`; `mpNf_amd` and `mpNf_hb_sys`;
`mpNf_noReadStale_amd` at members of `mpNProg .sys n` (with every source the producer write: at
`n = 3` sources that are not `mpNs`'s); `mpNStaged_check_amd` at members with a payload read of
the initial value (the check passes there too); `mpNf_sys_amd_iff` (a member with a payload read of
the initial value is refused at system scope); `mpNf_readsBefore`, `mpNf_cta_not_hb`, `mpNf_cta_amd`
and the negative control `mpNf_cta_stale`, at members of `mpNProg .cta n`. -/

example (L : Launch) : (mpNProg .cta 1).cands L (mpNf .cta 1 fun _ => false) := ⟨_, rfl⟩
example (L : Launch) : (mpNProg .sys 3).cands L (mpNf .sys 3 fun j => j != 2) := ⟨_, rfl⟩
example : (mpNf .cta 1 fun _ => false).WellFormed := mpNf_wf
example : (mpNf .sys 3 fun j => j != 2).WellFormed := mpNf_wf
example : (mpNf .gpu 1 fun _ => true).AMDConsistent := mpNf_amd fun _ _ => rfl
example : (mpNf .sys 3 fun j => decide (j < 3)).AMDConsistent :=
  mpNf_amd fun _ hi => decide_eq_true hi
example : (mpNf .sys 1 fun _ => false).HsaHB (0 : Fin 4) (3 : Fin 4) := mpNf_hb_sys 1 _ 0
example : (mpNf .sys 3 fun j => j != 2).HsaHB (2 : Fin 8) (7 : Fin 8) := mpNf_hb_sys 3 _ 2
example (L : Launch) :
    ¬ (⟨mpNf .sys 1 fun _ => true, _, rfl⟩ :
        (ptxSpace (mpNProg .sys 1) (obs _)).Exec L).1.ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  mpNf_noReadStale_amd (P := mpNProg .sys 1) 1 (fun _ => true) ⟨_, rfl⟩
    (mpNf_amd fun _ _ => rfl) 0
example (L : Launch) :
    ¬ (⟨mpNf .sys 3 fun j => decide (j < 3), _, rfl⟩ :
        (ptxSpace (mpNProg .sys 3) (obs _)).Exec L).1.ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 :=
  mpNf_noReadStale_amd (P := mpNProg .sys 3) 3 (fun j => decide (j < 3)) ⟨_, rfl⟩
    (mpNf_amd fun _ hi => decide_eq_true hi) 2
example (L : Launch) :
    (mpNStaged 1).Check (AMD.hbMeaning (mpNProg .sys 1) (obs _))
      (⟨mpNf .sys 1 fun _ => false, _, rfl⟩ : (ptxSpace (mpNProg .sys 1) (obs _)).Exec L)
      (fun j => (j.val, (⟨j.val, by omega⟩ : Fin (2 * 1 + 2)), ⟨j.val + (1 + 2), by omega⟩)) :=
  mpNStaged_check_amd (P := mpNProg .sys 1) (O := obs _) 1 (fun _ => false) ⟨_, rfl⟩
example (L : Launch) :
    (mpNStaged 3).Check (AMD.hbMeaning (mpNProg .sys 3) (obs _))
      (⟨mpNf .sys 3 fun j => j != 2, _, rfl⟩ : (ptxSpace (mpNProg .sys 3) (obs _)).Exec L)
      (fun j => (j.val, (⟨j.val, by omega⟩ : Fin (2 * 3 + 2)), ⟨j.val + (3 + 2), by omega⟩)) :=
  mpNStaged_check_amd (P := mpNProg .sys 3) (O := obs _) 3 (fun j => j != 2) ⟨_, rfl⟩
example : ¬ (mpNf .sys 1 fun _ => false).AMDConsistent :=
  fun h => absurd ((mpNf_sys_amd_iff 1 _).1 h 0 (by decide)) (by decide)
example : ¬ (mpNf .sys 3 fun j => j != 2).AMDConsistent :=
  fun h => absurd ((mpNf_sys_amd_iff 3 _).1 h 2 (by decide)) (by decide)
example : (mpNf .sys 1 fun _ => false).ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  mpNf_readsBefore (i := 0) rfl
example : (mpNf .cta 3 fun j => j != 2).ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 :=
  mpNf_readsBefore (i := 2) rfl
example : ¬ (mpNf .cta 1 fun _ => false).HsaHB (0 : Fin 4) (3 : Fin 4) := mpNf_cta_not_hb 1 _ 0
example : ¬ (mpNf .cta 3 fun j => j != 2).HsaHB (2 : Fin 8) (7 : Fin 8) := mpNf_cta_not_hb 3 _ 2
example : (mpNf .cta 1 fun _ => false).AMDConsistent := mpNf_cta_amd 1 _
example : (mpNf .cta 3 fun j => j != 2).AMDConsistent := mpNf_cta_amd 3 _
example (L : Launch) :
    (AMD (mpNProg .cta 1) (obs _)).Consistent
        (⟨mpNf .cta 1 fun _ => false, _, rfl⟩ : (ptxSpace (mpNProg .cta 1) (obs _)).Exec L) ∧
      (⟨mpNf .cta 1 fun _ => false, _, rfl⟩ :
        (ptxSpace (mpNProg .cta 1) (obs _)).Exec L).1.ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  mpNf_cta_stale 1 (fun _ => false) 0 rfl
example (L : Launch) :
    (AMD (mpNProg .cta 3) (obs _)).Consistent
        (⟨mpNf .cta 3 fun j => j != 2, _, rfl⟩ : (ptxSpace (mpNProg .cta 3) (obs _)).Exec L) ∧
      (⟨mpNf .cta 3 fun j => j != 2, _, rfl⟩ :
        (ptxSpace (mpNProg .cta 3) (obs _)).Exec L).1.ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 :=
  mpNf_cta_stale 3 (fun j => j != 2) 2 rfl

/-! Instances of the races and of well-definedness: `mpNf_reached` at `n = 1` and `n = 3`;
`mpNf_cta_race_at` at `n = 1` (both sources of the read) and `n = 3`, and from it
`¬ AMDWellDefined` of `mpNProg .cta n` at `n = 1` and `n = 3`; `mpNf_cta_flag_race_at` at `n = 0`
and `n = 3`; `mpNf_cta_race` and `mpNProg_cta_not_wellDefined` at `n = 0` and `n = 3`;
`mpNf_sys_no_race` and `mpNProg_sys_wellDefined` at `n = 1` and `n = 3` (the latter as `AMD`'s
`Applies`). -/

example : Replay.Reached (mpNf .cta 1 fun _ => false).PreservedRfBar (3 : Fin 4) := mpNf_reached _
example : Replay.Reached (mpNf .sys 3 fun j => j != 2).PreservedRfBar (7 : Fin 8) := mpNf_reached _
example : (mpNf .cta 1 fun _ => false).HsaRace := ⟨_, _, _, mpNf_cta_race_at 1 _ 0⟩
example : (mpNf .cta 1 fun _ => true).HsaRace := ⟨_, _, _, mpNf_cta_race_at 1 _ 0⟩
example : (mpNf .cta 3 fun j => j != 2).HsaRace := ⟨_, _, _, mpNf_cta_race_at 3 _ 2⟩
example (L : Launch) : ¬ AMDWellDefined (mpNProg .cta 1) L :=
  fun h => (h _ ⟨fun _ => false, rfl⟩ (mpNf_cta_amd 1 _)).1 ⟨_, _, _, mpNf_cta_race_at 1 _ 0⟩
example (L : Launch) : ¬ AMDWellDefined (mpNProg .cta 3) L :=
  fun h => (h _ ⟨fun j => j != 2, rfl⟩ (mpNf_cta_amd 3 _)).1 ⟨_, _, _, mpNf_cta_race_at 3 _ 2⟩
example : (mpNf .cta 0 fun _ => false).HsaRace := ⟨_, _, _, mpNf_cta_flag_race_at 0 _⟩
example : (mpNf .cta 3 fun _ => true).HsaRace := ⟨_, _, _, mpNf_cta_flag_race_at 3 _⟩
example : (mpNf .cta 0 fun _ => true).HsaRace := mpNf_cta_race 0 _
example : (mpNf .cta 3 fun j => j != 2).HsaRace := mpNf_cta_race 3 _
example (L : Launch) : ¬ AMDWellDefined (mpNProg .cta 0) L := mpNProg_cta_not_wellDefined 0 L
example (L : Launch) : ¬ AMDWellDefined (mpNProg .cta 3) L := mpNProg_cta_not_wellDefined 3 L
example : ¬ (mpNf .sys 1 fun _ => false).HsaRace := mpNf_sys_no_race 1 _
example : ¬ (mpNf .sys 3 fun j => j != 2).HsaRace := mpNf_sys_no_race 3 _
example (L : Launch) : AMDWellDefined (mpNProg .sys 1) L := mpNProg_sys_wellDefined 1 L
example (L : Launch) : (AMD (mpNProg .sys 3) (obs _)).Applies L := mpNProg_sys_wellDefined 3 L

end MPN

/-! ## The family at `PTX95`

`PTX95`'s causality order on the members `mpNf s n src`: base causality and observation order
increase the index of the event (`mpNf_base_lt`, `mpNf_obsOrd_lt`), and on a member that satisfies
the second clause of the causality axiom so does causality order (`mpNf_cause_lt`; the three are
`mpNg_base_lt`, `mpNg_obsOrd_lt` and `mpNg_cause_lt` at the flag source `true`), since its only
backward step, a from-reads step from a payload read of the initial value to the write of its byte,
ends at that read again, which the clause forbids. So `PTX95` provides `ordAcyclic` for the
program `mpNProg s n` at every scope (`mpNProg_ptx95_ordAcyclic`), and so D1's laws
(`PTX95.d1Laws_iff`), though its stale members are no valid interleaving's candidates and
`PTX95.d1Laws` does not apply. At system scope the write `i` precedes the read `i + (n + 2)` in
base causality among the reached events (`mpNf_sys_base_restrict`), which is the check of
`mpNStaged n` at `PTX95.stepMeaning` (`mpNStaged_check_ptx95`), so `staged_noReadStale` applies to
every member (`mpNf_noReadStale_ptx95`); and in causality order (`mpNf_sys_cause`), so a member
with a payload read of the initial value violates the causality axiom (`mpNf_sys_allowed_src`).
Every member that satisfies the axiom's second clause satisfies every clause of `PTX95`
(`mpNf_allowed`; SC per location from the rank `mpnRank`, `mpnRank_rf` and `mpnRank_init`), so at
system scope `PTX95` allows exactly the members whose payload reads all read from the producer
writes (`mpNf_sys_allowed_iff`). At CTA scope no event of thread 0 is morally strong with one of
thread 1 (`mpNf_cta_not_ms`), so causality order is empty (`mpNf_cta_not_cause`), every member
satisfies `PTX95`'s clauses (`Cand.Allowed`, `mpNf_cta_allowed`) and every member has a data race
(`mpNf_cta_dataRace`, `mpNf_cta_racy_at`): the stale payload read of a member satisfies the
clauses and races with its write (`mpNf_cta_stale_ptx95`, which names no observer). At every
observer that admits each candidate all of whose events are replayed at `Cand.PreservedRfBar`
(`obs`, and every observer with `SpaceObs.AdmitsReplayed`), the stale member is an execution of
`Ax` and `Hw` of `PTX95` for the program at every numeric rules and launch, with its stale read
and a race of `PTX95` between the write and the read (`mpNf_cta_stale_mem_ax`); at an observer
that admits nothing it is no execution. -/

section MPNPTX

variable {s : Scope} {n : ℕ} {src : ℕ → Bool} {fl : Bool}

/-- **The rank of observation order of `mpNg s n src fl`**, for every scope `s`, `n`, sources
`src`, flag source `fl` and fence proxy reading `fp`: observation order increases the index of the
event, since its reads-from edges do. -/
theorem mpNg_obsOrd_lt {fp : FenceProxy} {w r : (mpNg s n src fl).E}
    (h : (mpNg s n src fl).ObsOrd fp w r) : w.val < r.val := by
  unfold Cand.ObsOrd at h
  induction h with
  | single h =>
    obtain ⟨-, ℓ, h⟩ := h
    rcases mpNg_rf.1 h with ⟨-, h1, h2, -⟩ | ⟨-, h1, h2, -⟩ <;> omega
  | tail _ h ih =>
    obtain ⟨-, ℓ, h⟩ := h
    rcases mpNg_rf.1 h with ⟨-, h1, h2, -⟩ | ⟨-, h1, h2, -⟩ <;> omega

/-- **The rank of base causality of `mpNg s n src fl`**, for every scope `s`, `n`, sources `src`,
flag source `fl` and fence proxy reading `fp`: base causality increases the index of the event.
Program order does; the Fence-SC order is empty and no event is a barrier arrive; and a
synchronizes-with edge goes from an event at or before the write of a release pattern, along
observation order (`mpNg_obsOrd_lt`), to an event at or after the read of an acquire pattern. -/
theorem mpNg_base_lt {fp : FenceProxy} {a b : (mpNg s n src fl).E}
    (h : (mpNg s n src fl).Base fp a b) : a.val < b.val := by
  have step : ∀ {a b : (mpNg s n src fl).E},
      ((mpNg s n src fl).po a b ∨ (mpNg s n src fl).SW fp a b) → a.val < b.val := by
    rintro a b (h | ⟨-, -, h⟩ | ⟨h, -⟩ | ⟨w, r, ⟨-, -, -, hw⟩, ⟨-, -, -, hr⟩, ho, -⟩)
    · exact h.1
    · exact h.elim
    · exact absurd h (by show mpnKind n a.val ≠ .barArrive; unfold mpnKind; split_ifs <;> simp)
    · have h1 : a.val ≤ w.val := by
        rcases hw with rfl | ⟨hp, -⟩
        exacts [le_refl _, le_of_lt hp.1]
      have h2 : r.val ≤ b.val := by
        rcases hr with rfl | ⟨hp, -⟩
        exacts [le_refl _, le_of_lt hp.1]
      have := mpNg_obsOrd_lt ho
      omega
  unfold Cand.Base at h
  induction h with
  | single h => exact step h
  | tail _ h ih => exact lt_trans ih (step h)

/-- **The rank of causality order of `mpNg s n src fl`**, for every scope `s`, `n`, sources `src`,
flag source `fl`, fence proxy reading `fp` and shape `cs`, when the member satisfies the second
clause of `Cand.CausalityAx fp cs`: causality order increases the index of the event.
Proxy-preserved base causality and observation order do (`mpNg_base_lt`, `mpNg_obsOrd_lt`) and
coherence is empty; a from-reads step goes from a read of the initial value (a payload read
`i + (n + 2)` or, when `fl` is false, the flag read `n + 1`) to the write of its byte, and a
proxy-preserved base causality path from that write ends at an event of its byte after it, so at
that read, which the clause forbids. -/
theorem mpNg_cause_lt {fp : FenceProxy} {cs : CausalityShape}
    (hc : ∀ w r ℓ, (mpNg s n src fl).Cause fp cs w r → ¬ (mpNg s n src fl).ReadsBefore r w ℓ)
    {a b : (mpNg s n src fl).E} (h : (mpNg s n src fl).Cause fp cs a b) : a.val < b.val := by
  rcases h with h | ⟨z, hs, h⟩
  · exact mpNg_base_lt h.1
  have hzb := mpNg_base_lt h.1
  rcases hs with hs | ⟨-, ℓ, hs⟩ | ⟨-, hs⟩
  · exact lt_trans (mpNg_obsOrd_lt hs) hzb
  · have hrb := hs
    obtain ⟨hzw, hzℓ, ⟨_, _, hco⟩ | ⟨har, haℓ, -⟩⟩ := hs
    · exact hco.elim
    obtain ⟨ℓ', hzℓ', hbℓ'⟩ := h.2.1
    have ez := (mpNf_byte (s := s) (src := src) z ℓ).1 hzℓ
    have ez' := (mpNf_byte (s := s) (src := src) z ℓ').1 hzℓ'
    have eb := (mpNf_byte (s := s) (src := src) b ℓ').1 hbℓ'
    have ea := (mpNf_byte (s := s) (src := src) a ℓ).1 haℓ
    have hz := (mpNf_isWrite (s := s) (src := src) z).1 hzw
    have ha := (mpNf_isRead (s := s) (src := src) a).1 har
    have hlt := a.isLt
    have hblt := b.isLt
    have e : b = a := Fin.ext (by
      unfold mpnAddr at ez ez' eb ea
      split_ifs at ez ez' eb ea <;> omega)
    rw [e] at h
    exact absurd hrb (hc z a ℓ (.inl h))
  · exact hs.elim

/-- **The rank of observation order of `mpNf s n src`**, for every scope `s`, `n`, sources `src`
and fence proxy reading `fp`: observation order increases the index of the event, since its
reads-from edges do. -/
theorem mpNf_obsOrd_lt {fp : FenceProxy} {w r : (mpNf s n src).E}
    (h : (mpNf s n src).ObsOrd fp w r) : w.val < r.val :=
  mpNg_obsOrd_lt (s := s) (n := n) (src := src) (fl := true) h

/-- **The rank of base causality of `mpNf s n src`**, for every scope `s`, `n`, sources `src` and
fence proxy reading `fp`: base causality increases the index of the event. Program order does; the
Fence-SC order is empty and no event is a barrier arrive; and a synchronizes-with edge goes from an
event at or before the write of a release pattern, along observation order (`mpNf_obsOrd_lt`), to
an event at or after the read of an acquire pattern. -/
theorem mpNf_base_lt {fp : FenceProxy} {a b : (mpNf s n src).E}
    (h : (mpNf s n src).Base fp a b) : a.val < b.val :=
  mpNg_base_lt (s := s) (n := n) (src := src) (fl := true) h

/-- **The rank of causality order of `mpNf s n src`**, for every scope `s`, `n`, sources `src`,
fence proxy reading `fp` and shape `cs`, when the member satisfies the second clause of
`Cand.CausalityAx fp cs` (no read that a write precedes in causality order reads a byte of the
write from before it): causality order increases the index of the event. Proxy-preserved base
causality and observation order do (`mpNf_base_lt`, `mpNf_obsOrd_lt`) and coherence is empty; a
from-reads step goes from a payload read `i + (n + 2)` of the initial value to the write `i`, and a
proxy-preserved base causality path from the write ends at an event of the byte `i` after it, so at
that read, which the clause forbids. -/
theorem mpNf_cause_lt {fp : FenceProxy} {cs : CausalityShape}
    (hc : ∀ w r ℓ, (mpNf s n src).Cause fp cs w r → ¬ (mpNf s n src).ReadsBefore r w ℓ)
    {a b : (mpNf s n src).E} (h : (mpNf s n src).Cause fp cs a b) : a.val < b.val :=
  mpNg_cause_lt (s := s) (n := n) (src := src) (fl := true) hc h

/-- **What `PTX95` provides for a program it provides for every program whose candidates are
among that program's**, for every two programs `P` and `Q` with `P.cands L X → Q.cands L X` at
every launch `L` and candidate `X`, observations `O` of `P` and `O'` of `Q`, option `o` and law
`l`: `CandOnly.provides_of_sub` at `ptx95_candOnly o` (GPUCoreTest/CandOnly.lean). -/
theorem ptx95_provides_of_sub {P Q : Prog} (hPQ : ∀ L X, P.cands L X → Q.cands L X)
    (O : SpaceObs P) (O' : SpaceObs Q) (o : PTXOptions) (l : Law PTXVocab)
    (h : Provides (PTX95 Q O' o) l) : Provides (PTX95 P O o) l :=
  CandOnly.provides_of_sub (ptx95_candOnly o) hPQ O O' l h

/-- **`PTX95` provides `ordAcyclic` for the program of the family with the flag read free**, for
every scope `s`, every `n`, observations `O` and option `o`: every candidate of `mpNgProg s n` is a
member `mpNg s n src fl`, and on a consistent one causality order increases the index of the event
(`mpNg_cause_lt`, from the causality axiom), so it has no cycle. By `PTX95.d1Laws_iff` it gives
D1's laws of `PTX95 (mpNgProg s n) O o` at every set of endpoint rules. -/
theorem mpNgProg_ptx95_ordAcyclic (s : Scope) (n : ℕ) (O : SpaceObs (mpNgProg s n))
    (o : PTXOptions) : Provides (PTX95 (mpNgProg s n) O o) .ordAcyclic := by
  refine ⟨fun {L} X hX => ?_⟩
  obtain ⟨Y, src, fl, rfl⟩ := X
  have hA : (mpNg s n src fl).Allowed o := hX
  show ∀ a, ¬ Relation.TransGen ((mpNg s n src fl).Cause o.fenceProxy o.causality) a a
  intro a h
  have lt : ∀ {x y : (mpNg s n src fl).E},
      Relation.TransGen ((mpNg s n src fl).Cause o.fenceProxy o.causality) x y → x.val < y.val := by
    intro x y h
    induction h with
    | single h => exact mpNg_cause_lt hA.2.2.2.2.2.2.1.2 h
    | tail _ h ih => exact lt_trans ih (mpNg_cause_lt hA.2.2.2.2.2.2.1.2 h)
  exact lt_irrefl _ (lt h)

/-- **`PTX95` provides `ordAcyclic` for the program of the family**, for every scope `s`, every
`n`, observations `O` and option `o`: every candidate of `mpNProg s n` is a member
`mpNf s n src = mpNg s n src true` (`mpNg_true`), a candidate of `mpNgProg s n`, so it is
`mpNgProg_ptx95_ordAcyclic` passed to the smaller program (`ptx95_provides_of_sub`). By
`PTX95.d1Laws_iff` it gives D1's laws of `PTX95 (mpNProg s n) O o` at every set of endpoint rules.
`PTX95.d1Laws` does not: the members whose payload reads read the initial value are no valid
interleaving's candidates. -/
theorem mpNProg_ptx95_ordAcyclic (s : Scope) (n : ℕ) (O : SpaceObs (mpNProg s n))
    (o : PTXOptions) : Provides (PTX95 (mpNProg s n) O o) .ordAcyclic :=
  ptx95_provides_of_sub (P := mpNProg s n) (Q := mpNgProg s n) (fun _ _ ⟨src, h⟩ => ⟨src, true, h⟩)
    O (obs _) o _
    (mpNgProg_ptx95_ordAcyclic s n (obs _) o)

/-- **A member of the family with the flag read free that satisfies the second clause of the
causality axiom, with a rank that reads-from and from-reads of the initial value increase,
satisfies every clause of `PTX95`** (`Cand.Allowed`), for every scope `s`, `n`, sources `src`, flag
source `fl`, option `o` and rank `rk` of the events' indices: under the clause causality order
increases the index of the event (`mpNg_cause_lt`), which gives its first clause and coherence,
since two overlapping writes are one event; coherence order and the Fence-SC order are empty and
there is no `fence.sc` or read-modify-write; a read that reads a byte from a write reads no byte of
it from the initial value (one byte per event); dependencies are empty and reads-from increases the
index; and in SC per location program order joins no two overlapping events (`mpNf_po_addr`),
while reads-from (`hrf`) and from-reads from a read of the initial value (`hinit`) increase the
rank `rk`. `mpNf_allowed` (the rank `mpnRank`) and `mpNg_false_allowed` (the rank `mpngRank`) are
its corollaries. -/
theorem mpNg_allowed (o : PTXOptions) (rk : ℕ → ℕ)
    (hrf : ∀ {a b : (mpNg s n src fl).E} {ℓ : ℕ}, (mpNg s n src fl).rf a b ℓ → rk a.val < rk b.val)
    (hinit : ∀ {a b : (mpNg s n src fl).E} {ℓ : ℕ}, (mpNg s n src fl).ReadsInit a ℓ →
      ((mpNg s n src fl).lab b).IsWrite → ((mpNg s n src fl).lab b).Byte ℓ → rk a.val < rk b.val)
    (hc : ∀ w r ℓ, (mpNg s n src fl).Cause o.fenceProxy o.causality w r →
      ¬ (mpNg s n src fl).ReadsBefore r w ℓ) : (mpNg s n src fl).Allowed o := by
  have lt : ∀ {a b : (mpNg s n src fl).E},
      (mpNg s n src fl).Cause o.fenceProxy o.causality a b → a.val < b.val :=
    fun h => mpNg_cause_lt hc h
  have weq : ∀ w w' : (mpNg s n src fl).E, ((mpNg s n src fl).lab w).IsWrite →
      ((mpNg s n src fl).lab w').IsWrite →
      ((mpNg s n src fl).lab w).Overlap ((mpNg s n src fl).lab w') → w = w' := by
    rintro w w' hw hw' ⟨ℓ, h1, h2⟩
    have a1 := (mpNf_isWrite (s := s) (src := src) w).1 hw
    have a2 := (mpNf_isWrite (s := s) (src := src) w').1 hw'
    have ha : mpnAddr n w.val = mpnAddr n w'.val :=
      ((mpNf_byte (s := s) (src := src) w ℓ).1 h1).trans
        ((mpNf_byte (s := s) (src := src) w' ℓ).1 h2).symm
    unfold mpnAddr at ha
    exact Fin.ext (by split_ifs at ha; omega)
  have nfsc : ∀ f : (mpNg s n src fl).E, ¬ ((mpNg s n src fl).lab f).IsFenceSC := fun f h =>
    absurd h.1 (by show mpnKind n f.val ≠ .fence; unfold mpnKind; split_ifs <;> simp)
  have nrmw : ∀ a : (mpNg s n src fl).E, ((mpNg s n src fl).lab a).kind ≠ .rmw := fun a => by
    show mpnKind n a.val ≠ .rmw; unfold mpnKind; split_ifs <;> simp
  have acyc : ∀ (rk : (mpNg s n src fl).E → ℕ)
      (R : (mpNg s n src fl).E → (mpNg s n src fl).E → Prop),
      (∀ x y, R x y → rk x < rk y) → ∀ a, ¬ Relation.TransGen R a a := by
    intro rk R hR a h
    have : ∀ {x y}, Relation.TransGen R x y → rk x < rk y := by
      intro x y h
      induction h with
      | single h => exact hR _ _ h
      | tail _ h ih => exact lt_trans ih (hR _ _ h)
    exact lt_irrefl _ (this h)
  refine ⟨mpNg_wf, ⟨fun _ h => h, fun _ _ _ h => h.elim,
    fun w w' hne hw hw' hov _ => absurd (weq w w' hw hw' hov) hne, fun _ _ _ _ _ _ h => h⟩,
    fun w w' hw hw' hov h => absurd (lt h) (by rw [weq w w' hw hw' hov]; exact lt_irrefl _),
    ?_, fun a _ ha => absurd ha (nrmw a), fun _ a _ hp => absurd hp.2.1 (nrmw a),
    ⟨fun r w ℓ h hrf => ?_, hc⟩, fun _ => ?_, ?_,
    fun _ => ⟨fun _ h => h, fun _ _ _ h => h.elim, fun f _ _ hf => absurd hf (nfsc f)⟩, ?_⟩
  · rintro r w - - - ⟨⟨ℓ, hb, hrf⟩, ℓ', -, hb', ⟨w', -, h⟩ | ⟨-, -, hn⟩⟩
    · exact h
    · have e : ℓ' = ℓ := ((mpNf_byte (s := s) (src := src) w ℓ').1 hb').symm.trans
        ((mpNf_byte (s := s) (src := src) w ℓ).1 hb)
      exact hn w (by rw [e]; exact hrf)
  · have := lt h
    rcases mpNg_rf.1 hrf with ⟨-, h1, h2, -⟩ | ⟨-, h1, h2, -⟩ <;> omega
  · intro S _ hS a _
    refine acyc (fun e => rk e.val) _ ?_ a
    rintro x y ⟨hx, hy, h | ⟨ℓ, h⟩ | h | ⟨-, ℓ, hw, hb, ⟨w, -, h⟩ | hi⟩⟩
    · obtain ⟨ℓ, h1, h2⟩ := (hS x hx y hy (fun e => by subst e; exact lt_irrefl _ h.1)).2
      exact absurd (((mpNf_byte (s := s) (src := src) x ℓ).1 h1).trans
        ((mpNf_byte (s := s) (src := src) y ℓ).1 h2).symm) (mpNf_po_addr (s := s) (src := src) h)
    · exact hrf h
    · exact h.elim
    · exact h.elim
    · exact hinit hi hw hb
  · cases o.fenceSC with
    | absent => trivial
    | base => exact fun f _ hf => absurd hf (nfsc f)
    | full => exact fun f _ hf => absurd hf (nfsc f)
  · have nta : ∀ d, (mpNg s n src fl).NoThinAir d := fun d => by
      refine acyc (fun e => e.val) _ ?_
      rintro x y (h | ⟨ℓ, h⟩)
      · cases d
        · exact False.elim h
        · exact False.elim h
      · rcases mpNg_rf.1 h with ⟨-, h1, h2, -⟩ | ⟨-, h1, h2, -⟩ <;> omega
    cases o.nta with
    | absent => trivial
    | syntactic => exact nta .syn
    | semantic => exact nta .sem

/-- **A member of the family that satisfies the second clause of the causality axiom satisfies
every clause of `PTX95`** (`Cand.Allowed`), for every scope `s`, `n`, sources `src` and option `o`:
`mpNg_allowed` at the flag source `true` (`mpNg_true`) and the rank `mpnRank`, which reads-from
and from-reads of the initial value increase (`mpnRank_rf`, `mpnRank_init`). -/
theorem mpNf_allowed (o : PTXOptions)
    (hc : ∀ w r ℓ, (mpNf s n src).Cause o.fenceProxy o.causality w r →
      ¬ (mpNf s n src).ReadsBefore r w ℓ) : (mpNf s n src).Allowed o :=
  mpNg_allowed (fl := true) o (mpnRank n src) mpnRank_rf mpnRank_init hc

/-- **The write `j` precedes the read `j + (n + 2)` in base causality at system scope, among the
events of `p`**, for every `n`, sources `src`, fence proxy reading `fp`, set `p` that holds every
event, and `j < n`: in `mpNf .sys n src` restricted to `p` (`Cand.restrict`), program order from
the write to the release `n`, which synchronizes with the acquire `n + 1` (a release pattern at the
release, observation order along the flag's reads-from, an acquire pattern at the acquire, the two
strong and of system scope), and program order from the acquire to the read. At the reached events
(`mpNf_reached`) it is the step that `mpNStaged_check_ptx95` checks; `Cand.reorder_base` carries it
to the whole candidate (`mpNf_sys_cause`). -/
theorem mpNf_sys_base_restrict (fp : FenceProxy) (p : (mpNf .sys n src).E → Prop)
    (hp : ∀ e, p e) (j : Fin n) :
    ((mpNf .sys n src).restrict p).Base fp (⟨j.val, by omega⟩ : Fin (2 * n + 2))
      ⟨j.val + (n + 2), by omega⟩ := by
  have gen : ∀ e : Fin (2 * n + 2), ((mpNf .sys n src).lab e).actsIn fp = some .generic :=
    fun e => Label.actsIn_generic _ _ (mpNf_isMem e) (.inl rfl)
  have hn : ((mpNf .sys n src).lab ⟨n, by omega⟩).Strong := by
    show mpnSem n n ≠ .weak; simp [mpnSem]
  have hn1 : ((mpNf .sys n src).lab ⟨n + 1, by omega⟩).Strong := by
    show mpnSem n (n + 1) ≠ .weak; simp [mpnSem]
  have ms : (mpNf .sys n src).MS fp (⟨n, by omega⟩ : Fin (2 * n + 2)) ⟨n + 1, by omega⟩ := by
    refine ⟨.inr ⟨hn, hn1, trivial, trivial⟩, ?_, ?_, fun _ _ => ⟨?_, rfl⟩⟩
    · rw [gen]; simp
    · rw [gen, gen]
    · show mpnAddr n n = mpnAddr n (n + 1); simp [mpnAddr]
  have rel : ((mpNf .sys n src).lab ⟨n, by omega⟩).Releasing := by
    show mpnSem n n = .release ∨ mpnSem n n = .acqRel ∨ mpnSem n n = .sc; simp [mpnSem]
  have acq : ((mpNf .sys n src).lab ⟨n + 1, by omega⟩).Acquiring := by
    show mpnSem n (n + 1) = .acquire ∨ mpnSem n (n + 1) = .acqRel ∨ mpnSem n (n + 1) = .sc
    simp [mpnSem]
  have sw : ((mpNf .sys n src).restrict p).SW fp (⟨n, by omega⟩ : Fin (2 * n + 2))
      ⟨n + 1, by omega⟩ :=
    .inr (.inr ⟨⟨n, by omega⟩, ⟨n + 1, by omega⟩,
      ⟨(mpNf_isWrite (s := .sys) (src := src) ⟨n, by omega⟩).2 (le_refl n), hn, rel, .inl rfl⟩,
      ⟨(mpNf_isRead (s := .sys) (src := src) ⟨n + 1, by omega⟩).2 (Nat.lt_succ_self n), hn1, acq,
        .inl rfl⟩,
      .single ⟨ms, n, Or.inl ⟨rfl, rfl, rfl⟩⟩, ms⟩)
  exact .head (b := ⟨n, by omega⟩) (.inl ⟨hp _, hp _, j.isLt, Or.inl (le_refl n)⟩)
    (.head (b := ⟨n + 1, by omega⟩) (.inr sw)
      (.single (.inl ⟨hp _, hp _, (by omega : n + 1 < j.val + (n + 2)),
        Or.inr (le_refl (n + 1))⟩)))

/-- **The write `j` precedes the read `j + (n + 2)` in causality order at system scope**, for every
`n`, sources `src`, fence proxy reading `fp`, shape `cs` and `j < n`: the base causality path of
`mpNf_sys_base_restrict` in the whole candidate (`Cand.reorder_base`), between two generic events
of the byte `j` through one view, so in proxy-preserved base causality. -/
theorem mpNf_sys_cause (fp : FenceProxy) (cs : CausalityShape) (j : Fin n) :
    (mpNf .sys n src).Cause fp cs (⟨j.val, by omega⟩ : Fin (2 * n + 2))
      ⟨j.val + (n + 2), by omega⟩ :=
  .inl ⟨Cand.reorder_base (co' := (mpNf .sys n src).co) (fun _ _ h => h.2.2) (fun _ _ h => h.2.2)
      (mpNf_sys_base_restrict fp (fun _ => True) (fun _ => trivial) j),
    ⟨j.val,
      (mpNf_byte _ _).2 (by show mpnAddr n j.val = j.val; unfold mpnAddr; split_ifs <;> omega),
      (mpNf_byte _ _).2 (by
        show mpnAddr n (j.val + (n + 2)) = j.val; unfold mpnAddr; split_ifs <;> omega)⟩,
    .inl ⟨rfl, .inl ⟨Label.actsIn_generic _ _ (mpNf_isMem _) (.inl rfl),
      Label.actsIn_generic _ _ (mpNf_isMem _) (.inl rfl)⟩⟩⟩

/-- **At system scope a member that satisfies the causality axiom reads every payload byte from
its producer write**, for every option `o`, `n` and sources `src`: if `src i` is false for an
`i < n`, the write `i` precedes the read `i + (n + 2)` in causality order (`mpNf_sys_cause`) and
the read reads the byte `i` from before it (`mpNf_readsBefore`), against the second clause of
`Cand.CausalityAx`. So the members `PTX95` allows at system scope are among those with every
`src i` true (`mpNf_sys_allowed_iff` gives the converse). -/
theorem mpNf_sys_allowed_src (o : PTXOptions) (n : ℕ) (src : ℕ → Bool)
    (h : (mpNf .sys n src).Allowed o) : ∀ i < n, src i = true := by
  intro i hi
  cases hs : src i
  · exact absurd (mpNf_readsBefore (s := .sys) (i := ⟨i, hi⟩) hs)
      (h.2.2.2.2.2.2.1.2 _ _ _ (mpNf_sys_cause _ _ ⟨i, hi⟩))
  · rfl

/-- **At system scope the members `PTX95` allows are exactly those whose payload reads all read
from the producer writes**, for every option `o`, `n` and sources `src`: such a member reads no
byte from before a write (coherence is empty and no read reads the initial value, `mpNf_no_init`),
so it satisfies every clause (`mpNf_allowed`), and a member with a payload read of the initial
value violates the causality axiom (`mpNf_sys_allowed_src`). -/
theorem mpNf_sys_allowed_iff (o : PTXOptions) (n : ℕ) (src : ℕ → Bool) :
    (mpNf .sys n src).Allowed o ↔ ∀ i < n, src i = true :=
  ⟨mpNf_sys_allowed_src o n src, fun h => mpNf_allowed o fun _ r ℓ _ ⟨_, _, h'⟩ =>
    h'.elim (fun ⟨_, _, hc⟩ => hc) (mpNf_no_init h r ℓ)⟩

/-- **`mpNStaged n`'s check passes at `PTX95` on every member of the family at system scope**, for
every option `o`, `n`, sources `src`, program `P` that supplies `mpNf .sys n src` at the launch `L`
and observations `O`: the one step of each pair `j < n` (the write `j`, the read `j + (n + 2)`,
the byte `j`), a chain at the generic endpoint rule, holds in `PTX95.stepMeaning`: both ends are
reached (`mpNf_reached`), the write precedes the read in base causality of the candidate restricted
to its reached events (`mpNf_sys_base_restrict`), and the two are generic events of the byte `j`
through one view. It needs no consistency. -/
theorem mpNStaged_check_ptx95 {P : Prog} {O : SpaceObs P} {L : Launch} (o : PTXOptions) (n : ℕ)
    (src : ℕ → Bool) (hP : P.cands L (mpNf .sys n src)) :
    (mpNStaged n).Check (PTX95.stepMeaning P O o)
      (⟨mpNf .sys n src, hP⟩ : (ptxSpace P O).Exec L)
      (fun j => (j.val, (⟨j.val, by omega⟩ : Fin (2 * n + 2)), ⟨j.val + (n + 2), by omega⟩)) :=
  fun j => .cons (b := (⟨j.val + (n + 2), by omega⟩ : Fin (2 * n + 2)))
    ⟨mpNf_reached _, mpNf_reached _,
      mpNf_sys_base_restrict o.fenceProxy _ (fun e => mpNf_reached e) j,
      ⟨j.val, (mpNf_byte (s := .sys) (src := src) _ _).2 (by
          show mpnAddr n j.val = j.val; unfold mpnAddr; split_ifs <;> omega),
        (mpNf_byte (s := .sys) (src := src) _ _).2 (by
          show mpnAddr n (j.val + (n + 2)) = j.val; unfold mpnAddr; split_ifs <;> omega)⟩,
      rfl, Label.actsIn_generic _ _ (mpNf_isMem (s := .sys) (src := src) _) (.inl rfl),
      Label.actsIn_generic _ _ (mpNf_isMem (s := .sys) (src := src) _) (.inl rfl)⟩ (.nil _)

/-- **`staged_noReadStale` at `PTX95` on every member of the family at system scope**, for every
option `o`, `n`, sources `src`, observations `O` and launch `L`: on a `PTX95`-consistent execution
of `mpNProg .sys n` whose candidate is `mpNf .sys n src`, D1's laws hold (`PTX95.d1Laws_iff` at
`mpNProg_ptx95_ordAcyclic`) and `mpNStaged n`'s check passes (`mpNStaged_check_ptx95`), so the read
`i + (n + 2)` does not read the byte `i` from before the write `i`, for every `i < n`. -/
theorem mpNf_noReadStale_ptx95 (o : PTXOptions) (n : ℕ) (src : ℕ → Bool)
    {O : SpaceObs (mpNProg .sys n)} {L : Launch}
    (hX : (PTX95 (mpNProg .sys n) O o).Consistent
      (⟨mpNf .sys n src, (mpNProg_cands .sys n L _).2 ⟨src, rfl⟩⟩ :
        (ptxSpace (mpNProg .sys n) O).Exec L))
    (i : Fin n) :
    ¬ (mpNf .sys n src).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))
      ⟨i.val, by omega⟩ i.val :=
  have : D1Laws (PTX95 (mpNProg .sys n) O o) (mpNStaged n).order.endpoints :=
    (PTX95.d1Laws_iff _).2 (mpNProg_ptx95_ordAcyclic .sys n O o)
  staged_noReadStale (mpNStaged n) (PTX95.stepMeaning (mpNProg .sys n) O o)
    (fun _ _ h => by simp [mpNStaged] at h) (fun _ => ⟨_, rfl⟩)
    (⟨mpNf .sys n src, (mpNProg_cands .sys n L _).2 ⟨src, rfl⟩⟩ :
      (ptxSpace (mpNProg .sys n) O).Exec L) hX
    (fun j => (j.val, (⟨j.val, by omega⟩ : Fin (2 * n + 2)), ⟨j.val + (n + 2), by omega⟩))
    (mpNStaged_check_ptx95 o n src ((mpNProg_cands .sys n L _).2 ⟨src, rfl⟩)) i

/-- **At CTA scope no event of thread 0 is morally strong with an event of thread 1**, for every
`n`, sources `src` and fence proxy reading `fp`: an event `x ≤ n` and an event `y > n` are of
different threads, and their scopes, CTA scopes, do not include each other's threads, which are
in different CTAs. -/
theorem mpNf_cta_not_ms (fp : FenceProxy) {x y : (mpNf .cta n src).E} (hx : x.val ≤ n)
    (hy : n < y.val) : ¬ (mpNf .cta n src).MS fp x y := by
  rintro ⟨ht | ⟨-, -, hi, -⟩, -⟩
  · change ((0 : ℕ), (0 : ℕ), mpnThread n x.val, mpnThread n x.val) =
      ((0 : ℕ), (0 : ℕ), mpnThread n y.val, mpnThread n y.val) at ht
    have h3 := congrArg (fun p : ℕ × ℕ × ℕ × ℕ => p.2.2.2) ht
    simp only at h3
    unfold mpnThread at h3
    split_ifs at h3
    omega
  · change ((0 : ℕ) = 0 ∧ (0 : ℕ) = 0) ∧ mpnThread n x.val = mpnThread n y.val at hi
    have h3 := hi.2
    unfold mpnThread at h3
    split_ifs at h3
    omega

/-- **At CTA scope causality order of every member is empty**, for every `n`, sources `src`, fence
proxy reading `fp`, shape `cs` and events: a synchronizes-with edge joins an event of thread 0 to
one of thread 1 that are morally strong, and none is (`mpNf_cta_not_ms`), so base causality is
program order, which joins no two events of one byte (`mpNf_po_addr`); so proxy-preserved base
causality, which both cases of causality order end with, is empty. -/
theorem mpNf_cta_not_cause (fp : FenceProxy) (cs : CausalityShape) (a b : (mpNf .cta n src).E) :
    ¬ (mpNf .cta n src).Cause fp cs a b := by
  have step : ∀ {x y : (mpNf .cta n src).E},
      ((mpNf .cta n src).po x y ∨ (mpNf .cta n src).SW fp x y) → (mpNf .cta n src).po x y := by
    rintro x y (h | ⟨-, -, h⟩ | ⟨h, -⟩ | ⟨w, r, ⟨hw, -, -, hxw⟩, ⟨hr, -, -, hry⟩, -, hm⟩)
    · exact h
    · exact h.elim
    · exact absurd h (by show mpnKind n x.val ≠ .barArrive; unfold mpnKind; split_ifs <;> simp)
    · have h1 : x.val ≤ n := by
        have := (mpNf_isWrite w).1 hw
        rcases hxw with rfl | ⟨hp, -⟩
        · exact this
        · exact le_trans (le_of_lt hp.1) this
      have h2 : n < y.val := by
        have := (mpNf_isRead r).1 hr
        rcases hry with rfl | ⟨hp, -⟩
        · exact this
        · exact lt_trans this hp.1
      exact absurd hm (mpNf_cta_not_ms fp h1 h2)
  have basepo : ∀ {x y : (mpNf .cta n src).E}, (mpNf .cta n src).Base fp x y →
      (mpNf .cta n src).po x y := by
    intro x y hb
    unfold Cand.Base at hb
    induction hb with
    | single h => exact step h
    | tail _ h ih => exact mpNf_wf.2.2.2.2.2.2.1 _ _ _ ih (step h)
  have nopp : ∀ x y : (mpNf .cta n src).E, ¬ (mpNf .cta n src).PPBase fp x y := by
    rintro x y ⟨hb, ⟨ℓ, hx, hy⟩, -⟩
    exact mpNf_po_addr (basepo hb) (((mpNf_byte x ℓ).1 hx).trans ((mpNf_byte y ℓ).1 hy).symm)
  rintro (h | ⟨z, -, h⟩)
  exacts [nopp _ _ h, nopp _ _ h]

/-- **At CTA scope the write `i` and the read `i + (n + 2)` are in a data race**, for every `n`,
sources `src`, fence proxy reading `fp`, shape `cs` and `i < n`, whether the read reads from the
write (`src i`) or the initial value: they conflict at the byte `i`, causality order relates
neither to the other (`mpNf_cta_not_cause`) and they are not morally strong
(`mpNf_cta_not_ms`). -/
theorem mpNf_cta_racy_at (fp : FenceProxy) (cs : CausalityShape) (i : Fin n) :
    (mpNf .cta n src).Conflict (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ⟨i.val + (n + 2), by omega⟩
        i.val ∧
      (mpNf .cta n src).Racy fp cs (⟨i.val, by omega⟩ : Fin (2 * n + 2))
        ⟨i.val + (n + 2), by omega⟩ :=
  ⟨(mpNf_cta_race_at n src i).1.1, mpNf_cta_not_cause _ _ _ _, mpNf_cta_not_cause _ _ _ _,
    mpNf_cta_not_ms fp (show i.val ≤ n by omega) (show n < i.val + (n + 2) by omega)⟩

/-- **At CTA scope every member of the family has a data race** (`Cand.DataRace`), for every `n`,
`n = 0` included, sources `src`, fence proxy reading `fp` and shape `cs`: the release `n` and the
acquire `n + 1` conflict at the flag byte, causality order relates neither to the other
(`mpNf_cta_not_cause`) and they are not morally strong (`mpNf_cta_not_ms`); when `0 < n` each
payload pair is in a race too (`mpNf_cta_racy_at`). -/
theorem mpNf_cta_dataRace (fp : FenceProxy) (cs : CausalityShape) (n : ℕ) (src : ℕ → Bool) :
    (mpNf .cta n src).DataRace fp cs :=
  ⟨⟨n, by omega⟩, ⟨n + 1, by omega⟩, n, (mpNf_cta_flag_race_at n src).1.1,
    mpNf_cta_not_cause _ _ _ _, mpNf_cta_not_cause _ _ _ _,
    mpNf_cta_not_ms fp (show n ≤ n from le_refl n) (show n < n + 1 by omega)⟩

/-- **At CTA scope `PTX95` allows every member of the family**, for every option `o`, `n` and
sources `src`, a payload read of the initial value included: causality order is empty
(`mpNf_cta_not_cause`), so the second clause of the causality axiom holds and `mpNf_allowed`
applies. -/
theorem mpNf_cta_allowed (o : PTXOptions) (n : ℕ) (src : ℕ → Bool) :
    (mpNf .cta n src).Allowed o :=
  mpNf_allowed o fun _ _ _ h => absurd h (mpNf_cta_not_cause _ _ _ _)

/-- **The negative control at CTA scope at `PTX95`: a stale payload read that satisfies `PTX95`'s
clauses, in a data race**, for every option `o`, `n`, sources `src` and `i < n` with `src i` false:
`mpNf .cta n src` satisfies the clauses `Cand.Allowed o` (`mpNf_cta_allowed`), its read
`i + (n + 2)` reads the byte `i` from before the write `i` (`mpNf_readsBefore`), and the write and
the read are in a data race under the option's fence proxy reading and shape (`mpNf_cta_racy_at`).
The statement names no observations and no numeric rules, so it is no statement about the
executions of `Ax` or `Hw`, which are the candidates that also satisfy the observer's admission;
an observer may admit nothing. That the member is an execution of both, at every observer that
admits each candidate all of whose events are replayed at `Cand.PreservedRfBar`, is
`mpNf_cta_stale_mem_ax`. -/
theorem mpNf_cta_stale_ptx95 (o : PTXOptions) (n : ℕ) (src : ℕ → Bool) (i : Fin n)
    (hi : src i.val = false) :
    (mpNf .cta n src).Allowed o ∧
      (mpNf .cta n src).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))
        ⟨i.val, by omega⟩ i.val ∧
      (mpNf .cta n src).Racy o.fenceProxy o.causality (⟨i.val, by omega⟩ : Fin (2 * n + 2))
        ⟨i.val + (n + 2), by omega⟩ :=
  ⟨mpNf_cta_allowed o n src, mpNf_readsBefore hi, (mpNf_cta_racy_at _ _ i).2⟩

/-- **`PTX95` applies to the program of the family**, for every scope `s`, `n`, observations `O`,
option `o` and launch `L`: every event is a one-byte access, so two overlapping events access the
same bytes, no two overlap partially, and no candidate has a mixed-size race (`NoMixedRace`).
Applicability is all it states, for every observer: it does not make a candidate an execution of
`Ax` or `Hw`, which also asks the observer's admission. At CTA scope, where `PTX95`'s races have
defined outcomes (`outcome := .defined`), the stale members are executions of both, with their
race, at every observer that admits each candidate replayed at `Cand.PreservedRfBar`
(`mpNf_cta_stale_mem_ax`), while `AMD` leaves the program undefined
(`mpNProg_cta_not_wellDefined`). -/
theorem mpNProg_ptx95_applies (s : Scope) (n : ℕ) (O : SpaceObs (mpNProg s n)) (o : PTXOptions)
    (L : Launch) : (PTX95 (mpNProg s n) O o).Applies L := by
  show NoMixedRace (mpNProg s n) o L
  rintro X ⟨src, rfl⟩ ⟨a, b, ℓ, -, ⟨⟨ℓ', ha, hb⟩, hns⟩, -⟩
  exact hns ⟨((mpNf_byte a ℓ').1 ha).trans ((mpNf_byte b ℓ').1 hb).symm, rfl⟩

/-- **A stale payload read of a member of the family with the flag read free, in a race, is an
execution of `PTX95`'s raw model and of its hardware admission**, for every option `o`, scope `s`,
`n`, sources `src`, flag source `fl`, `i < n` with `src i` false, program `P` that supplies the
member at the launch `L`, observations `O` and numeric rules `N` such that `O` admits at `N` every
candidate of `P` at `L` all of whose events are replayed at `Cand.PreservedRfBar` (the premise
`hO`), when the member satisfies `PTX95`'s clauses (`hA`), `PTX95` applies to `P` at `L` (`happ`)
and the write `i` and the read `i + (n + 2)` conflict at the byte `i` and are in a data race
(`hr`): the member, as a candidate of `P`, is an execution of `Ax (PTX95 P O o) N` at `L` (the
clauses by `hA`, the admission by `hO` and `mpNg_reached`) and of `Hw (PTX95 P O o) N` at `L`
(`Ax_sub_Hw`, `PTX95.survivorsRaw`); `PTX95` applies at `L` (the premise, restated so that the
conclusion has the shape of its corollaries); the read `i + (n + 2)` reads the byte `i` from before
the write `i` (`mpNg_readsBefore`); and the pair conflicts, is reached and is related neither way
by causality order among reached events and not morally strong (`Cand.Racy.rRacy`), which is a race
of `PTX95` at that pair (`PTX95.race_iff`). `mpNf_cta_stale_mem_ax` and `mpNg_false_stale_mem_ax`
are its corollaries. -/
theorem mpNg_stale_mem_ax (o : PTXOptions) {P : Prog} (i : Fin n) (hi : src i.val = false)
    (O : SpaceObs P) (N : NumRules) (L : Launch) (hP : P.cands L (mpNg s n src fl))
    (hO : ∀ X : P.Candidate L, (∀ e, Replay.Reached X.1.PreservedRfBar e) → O.admissible N X)
    (hA : (mpNg s n src fl).Allowed o) (happ : (PTX95 P O o).Applies L)
    (hr : (mpNg s n src fl).Conflict (⟨i.val, by omega⟩ : Fin (2 * n + 2))
        ⟨i.val + (n + 2), by omega⟩ i.val ∧
      (mpNg s n src fl).Racy o.fenceProxy o.causality (⟨i.val, by omega⟩ : Fin (2 * n + 2))
        ⟨i.val + (n + 2), by omega⟩) :
    (⟨mpNg s n src fl, hP⟩ : (ptxSpace P O).Exec L) ∈ (Ax (PTX95 P O o) N).execs L ∧
      (⟨mpNg s n src fl, hP⟩ : (ptxSpace P O).Exec L) ∈ (Hw (PTX95 P O o) N).execs L ∧
      (PTX95 P O o).Applies L ∧
      (mpNg s n src fl).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))
        ⟨i.val, by omega⟩ i.val ∧
      ((mpNg s n src fl).Conflict (⟨i.val, by omega⟩ : Fin (2 * n + 2))
          ⟨i.val + (n + 2), by omega⟩ i.val ∧
        Replay.Reached (mpNg s n src fl).PreservedRfBar (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ∧
        Replay.Reached (mpNg s n src fl).PreservedRfBar
          (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))) ∧
      (mpNg s n src fl).RRacy o.fenceProxy o.causality (⟨i.val, by omega⟩ : Fin (2 * n + 2))
        ⟨i.val + (n + 2), by omega⟩ :=
  ⟨⟨hA, hO _ fun e => mpNg_reached e⟩,
    Ax_sub_Hw PTX95.survivorsRaw ⟨hA, hO _ fun e => mpNg_reached e⟩, happ, mpNg_readsBefore hi,
    ⟨hr.1, mpNg_reached _, mpNg_reached _⟩, hr.2.rRacy⟩

/-- **At CTA scope the stale member is an execution of `PTX95`'s raw model and of its hardware
admission, with its stale read and its race**, for every option `o`, `n`, sources `src`, `i < n`
with `src i` false, observations `O`, numeric rules `N` and launch `L` such that `O` admits at `N`
every candidate of `mpNProg .cta n` at `L` all of whose events are replayed at
`Cand.PreservedRfBar` (the named premise `hO`; `obs` has it, and so has every observer with
`SpaceObs.AdmitsReplayed`): `mpNg_stale_mem_ax` at the flag source `true` (`mpNg_true`), so
`mpNf .cta n src`, as a candidate of the program, is an execution of
`Ax (PTX95 (mpNProg .cta n) O o) N` at `L` (the clauses by `mpNf_cta_allowed`, the admission by
`hO` and `mpNf_reached`) and of `Hw (PTX95 (mpNProg .cta n) O o) N` at `L` (`Ax_sub_Hw`,
`PTX95.survivorsRaw`); `PTX95` applies at `L` (`mpNProg_ptx95_applies`); the read `i + (n + 2)`
reads the byte `i` from before the write `i` (`mpNf_readsBefore`); and the write and the read
conflict at the byte `i`, are both reached, and are related neither way by causality order among
reached events and not morally strong (`mpNf_cta_racy_at`), which is a race of `PTX95` at that
pair (`PTX95.race_iff`). Without `hO` there is no such conclusion: an observer that admits nothing
is a `SpaceObs` of the program, and at it no candidate is an execution of `Ax` or `Hw`. -/
theorem mpNf_cta_stale_mem_ax (o : PTXOptions) (n : ℕ) (src : ℕ → Bool) (i : Fin n)
    (hi : src i.val = false) (O : SpaceObs (mpNProg .cta n)) (N : NumRules) (L : Launch)
    (hO : ∀ X : (mpNProg .cta n).Candidate L,
      (∀ e, Replay.Reached X.1.PreservedRfBar e) → O.admissible N X) :
    (⟨mpNf .cta n src, (mpNProg_cands .cta n L _).2 ⟨src, rfl⟩⟩ :
        (ptxSpace (mpNProg .cta n) O).Exec L) ∈ (Ax (PTX95 (mpNProg .cta n) O o) N).execs L ∧
      (⟨mpNf .cta n src, (mpNProg_cands .cta n L _).2 ⟨src, rfl⟩⟩ :
        (ptxSpace (mpNProg .cta n) O).Exec L) ∈ (Hw (PTX95 (mpNProg .cta n) O o) N).execs L ∧
      (PTX95 (mpNProg .cta n) O o).Applies L ∧
      (mpNf .cta n src).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))
        ⟨i.val, by omega⟩ i.val ∧
      ((mpNf .cta n src).Conflict (⟨i.val, by omega⟩ : Fin (2 * n + 2))
          ⟨i.val + (n + 2), by omega⟩ i.val ∧
        Replay.Reached (mpNf .cta n src).PreservedRfBar (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ∧
        Replay.Reached (mpNf .cta n src).PreservedRfBar
          (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))) ∧
      (mpNf .cta n src).RRacy o.fenceProxy o.causality (⟨i.val, by omega⟩ : Fin (2 * n + 2))
        ⟨i.val + (n + 2), by omega⟩ :=
  mpNg_stale_mem_ax (fl := true) o i hi O N L ((mpNProg_cands .cta n L _).2 ⟨src, rfl⟩) hO
    (mpNf_cta_allowed o n src) (mpNProg_ptx95_applies .cta n O o L) (mpNf_cta_racy_at _ _ i)

example (fp : FenceProxy) : ¬ (mpNf .sys 1 fun _ => false).ObsOrd fp (3 : Fin 4) (0 : Fin 4) :=
  fun h => absurd (mpNf_obsOrd_lt h) (by decide)
example (fp : FenceProxy) : ¬ (mpNf .cta 3 fun j => j != 2).ObsOrd fp (7 : Fin 8) (2 : Fin 8) :=
  fun h => absurd (mpNf_obsOrd_lt h) (by decide)
example (fp : FenceProxy) : ¬ (mpNf .sys 1 fun _ => true).Base fp (3 : Fin 4) (0 : Fin 4) :=
  fun h => absurd (mpNf_base_lt h) (by decide)
example (fp : FenceProxy) : ¬ (mpNf .cta 3 fun j => j != 2).Base fp (5 : Fin 8) (4 : Fin 8) :=
  fun h => absurd (mpNf_base_lt h) (by decide)
example (o : PTXOptions) (h : (mpNf .sys 1 fun _ => true).Allowed o) :
    ¬ (mpNf .sys 1 fun _ => true).Cause o.fenceProxy o.causality (3 : Fin 4) (0 : Fin 4) :=
  fun hc => absurd (mpNf_cause_lt h.2.2.2.2.2.2.1.2 hc) (by decide)
example (o : PTXOptions) (h : (mpNf .sys 3 fun j => decide (j < 3)).Allowed o) :
    ¬ (mpNf .sys 3 fun j => decide (j < 3)).Cause o.fenceProxy o.causality
      (7 : Fin 8) (2 : Fin 8) :=
  fun hc => absurd (mpNf_cause_lt h.2.2.2.2.2.2.1.2 hc) (by decide)
example (O : SpaceObs (mpNProg .sys 1)) (o : PTXOptions) :
    Provides (PTX95 (mpNProg .sys 1) O o) .ordAcyclic :=
  mpNProg_ptx95_ordAcyclic .sys 1 O o
example (O : SpaceObs (mpNProg .cta 3)) (o : PTXOptions) (E : Set PTXVocab.EndpointRule) :
    D1Laws (PTX95 (mpNProg .cta 3) O o) E :=
  (PTX95.d1Laws_iff E).2 (mpNProg_ptx95_ordAcyclic .cta 3 O o)
example (fp : FenceProxy) :
    ((mpNf .sys 1 fun _ => false).restrict fun _ => True).Base fp (0 : Fin 4) (3 : Fin 4) :=
  mpNf_sys_base_restrict fp _ (fun _ => trivial) 0
example (fp : FenceProxy) :
    ((mpNf .sys 3 fun j => j != 2).restrict fun _ => True).Base fp (2 : Fin 8) (7 : Fin 8) :=
  mpNf_sys_base_restrict fp _ (fun _ => trivial) 2
example (fp : FenceProxy) (cs : CausalityShape) :
    (mpNf .sys 1 fun _ => false).Cause fp cs (0 : Fin 4) (3 : Fin 4) :=
  mpNf_sys_cause fp cs 0
example (fp : FenceProxy) (cs : CausalityShape) :
    (mpNf .sys 3 fun j => j != 2).Cause fp cs (2 : Fin 8) (7 : Fin 8) :=
  mpNf_sys_cause fp cs 2
example (o : PTXOptions) : ¬ (mpNf .sys 1 fun _ => false).Allowed o :=
  fun h => absurd (mpNf_sys_allowed_src o 1 _ h 0 (by decide)) (by decide)
example (o : PTXOptions) : ¬ (mpNf .sys 3 fun j => j != 2).Allowed o :=
  fun h => absurd (mpNf_sys_allowed_src o 3 _ h 2 (by decide)) (by decide)
example (L : Launch) (o : PTXOptions) :
    (mpNStaged 1).Check (PTX95.stepMeaning (mpNProg .sys 1) (obs _) o)
      (⟨mpNf .sys 1 fun _ => false, _, rfl⟩ : (ptxSpace (mpNProg .sys 1) (obs _)).Exec L)
      (fun j => (j.val, (⟨j.val, by omega⟩ : Fin (2 * 1 + 2)), ⟨j.val + (1 + 2), by omega⟩)) :=
  mpNStaged_check_ptx95 (P := mpNProg .sys 1) (O := obs _) o 1 (fun _ => false) ⟨_, rfl⟩
example (L : Launch) (o : PTXOptions) :
    (mpNStaged 3).Check (PTX95.stepMeaning (mpNProg .sys 3) (obs _) o)
      (⟨mpNf .sys 3 fun j => j != 2, _, rfl⟩ : (ptxSpace (mpNProg .sys 3) (obs _)).Exec L)
      (fun j => (j.val, (⟨j.val, by omega⟩ : Fin (2 * 3 + 2)), ⟨j.val + (3 + 2), by omega⟩)) :=
  mpNStaged_check_ptx95 (P := mpNProg .sys 3) (O := obs _) o 3 (fun j => j != 2) ⟨_, rfl⟩
example (o : PTXOptions) (O : SpaceObs (mpNProg .sys 1)) (L : Launch)
    (hX : (PTX95 (mpNProg .sys 1) O o).Consistent
      (⟨mpNf .sys 1 fun _ => true, (mpNProg_cands .sys 1 L _).2 ⟨_, rfl⟩⟩ :
        (ptxSpace (mpNProg .sys 1) O).Exec L)) :
    ¬ (mpNf .sys 1 fun _ => true).ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  mpNf_noReadStale_ptx95 o 1 _ hX 0
example (o : PTXOptions) (O : SpaceObs (mpNProg .sys 3)) (L : Launch)
    (hX : (PTX95 (mpNProg .sys 3) O o).Consistent
      (⟨mpNf .sys 3 fun j => decide (j < 3), (mpNProg_cands .sys 3 L _).2 ⟨_, rfl⟩⟩ :
        (ptxSpace (mpNProg .sys 3) O).Exec L)) :
    ¬ (mpNf .sys 3 fun j => decide (j < 3)).ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 :=
  mpNf_noReadStale_ptx95 o 3 _ hX 2
example (fp : FenceProxy) : ¬ (mpNf .cta 1 fun _ => false).MS fp (1 : Fin 4) (2 : Fin 4) :=
  mpNf_cta_not_ms fp (by decide) (by decide)
example (fp : FenceProxy) : ¬ (mpNf .cta 3 fun j => j != 2).MS fp (0 : Fin 8) (7 : Fin 8) :=
  mpNf_cta_not_ms fp (by decide) (by decide)
example (fp : FenceProxy) (cs : CausalityShape) :
    ¬ (mpNf .cta 1 fun _ => true).Cause fp cs (0 : Fin 4) (3 : Fin 4) :=
  mpNf_cta_not_cause fp cs _ _
example (fp : FenceProxy) (cs : CausalityShape) :
    ¬ (mpNf .cta 3 fun j => j != 2).Cause fp cs (3 : Fin 8) (4 : Fin 8) :=
  mpNf_cta_not_cause fp cs _ _
example (fp : FenceProxy) (cs : CausalityShape) :
    (mpNf .cta 1 fun _ => true).Racy fp cs (0 : Fin 4) (3 : Fin 4) :=
  (mpNf_cta_racy_at fp cs 0).2
example (fp : FenceProxy) (cs : CausalityShape) :
    (mpNf .cta 3 fun j => j != 2).Conflict (2 : Fin 8) (7 : Fin 8) 2 :=
  (mpNf_cta_racy_at fp cs 2).1
example (fp : FenceProxy) (cs : CausalityShape) : (mpNf .cta 0 fun _ => false).DataRace fp cs :=
  mpNf_cta_dataRace fp cs 0 _
example (fp : FenceProxy) (cs : CausalityShape) :
    (mpNf .cta 3 fun j => decide (j < 3)).DataRace fp cs :=
  mpNf_cta_dataRace fp cs 3 _

example : mpnRank 1 (fun _ => true) (1 : Fin 4).val < mpnRank 1 (fun _ => true) (2 : Fin 4).val :=
  mpnRank_rf (s := .sys) (ℓ := 1) (mpNf_rf.2 (Or.inl ⟨rfl, rfl, rfl⟩))
example :
    mpnRank 3 (fun j => j != 2) (1 : Fin 8).val < mpnRank 3 (fun j => j != 2) (6 : Fin 8).val :=
  mpnRank_rf (s := .cta) (ℓ := 1) (mpNf_rf.2 (Or.inr ⟨rfl, by decide, rfl, rfl⟩))
example : mpnRank 1 (fun _ => false) (3 : Fin 4).val < mpnRank 1 (fun _ => false) (0 : Fin 4).val :=
  mpnRank_init (s := .sys) ((mpNf_readsBefore (s := .sys) (i := (0 : Fin 1)) rfl).2.2.elim
    (fun ⟨_, _, h⟩ => h.elim) id) ((mpNf_isWrite _).2 (by decide)) ((mpNf_byte _ _).2 rfl)
example :
    mpnRank 3 (fun j => j != 2) (7 : Fin 8).val < mpnRank 3 (fun j => j != 2) (2 : Fin 8).val :=
  mpnRank_init (s := .cta) ((mpNf_readsBefore (s := .cta) (i := (2 : Fin 3)) rfl).2.2.elim
    (fun ⟨_, _, h⟩ => h.elim) id) ((mpNf_isWrite _).2 (by decide)) ((mpNf_byte _ _).2 rfl)
example (o : PTXOptions) : (mpNf .sys 1 fun _ => true).Allowed o :=
  mpNf_allowed o fun _ r ℓ _ ⟨_, _, h'⟩ =>
    h'.elim (fun ⟨_, _, hc⟩ => hc) (mpNf_no_init (fun _ _ => rfl) r ℓ)
example (o : PTXOptions) : (mpNf .cta 3 fun j => j != 2).Allowed o :=
  mpNf_allowed o fun _ _ _ h => absurd h (mpNf_cta_not_cause _ _ _ _)
example (o : PTXOptions) : (mpNf .sys 1 fun _ => true).Allowed o :=
  (mpNf_sys_allowed_iff o 1 _).2 fun _ _ => rfl
example (o : PTXOptions) : ¬ (mpNf .sys 3 fun j => j != 2).Allowed o :=
  fun h => absurd ((mpNf_sys_allowed_iff o 3 _).1 h 2 (by decide)) (by decide)
example (o : PTXOptions) : (mpNf .cta 1 fun _ => false).Allowed o := mpNf_cta_allowed o 1 _
example (o : PTXOptions) : (mpNf .cta 3 fun j => j != 2).Allowed o := mpNf_cta_allowed o 3 _
example (o : PTXOptions) :
    (mpNf .cta 1 fun _ => false).Allowed o ∧
      (mpNf .cta 1 fun _ => false).ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 ∧
      (mpNf .cta 1 fun _ => false).Racy o.fenceProxy o.causality (0 : Fin 4) (3 : Fin 4) :=
  mpNf_cta_stale_ptx95 o 1 _ 0 rfl
example (o : PTXOptions) :
    (mpNf .cta 3 fun j => j != 2).Allowed o ∧
      (mpNf .cta 3 fun j => j != 2).ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 ∧
      (mpNf .cta 3 fun j => j != 2).Racy o.fenceProxy o.causality (2 : Fin 8) (7 : Fin 8) :=
  mpNf_cta_stale_ptx95 o 3 _ 2 rfl
example (O : SpaceObs (mpNProg .cta 1)) (o : PTXOptions) (L : Launch) :
    (PTX95 (mpNProg .cta 1) O o).Applies L :=
  mpNProg_ptx95_applies .cta 1 O o L
example (O : SpaceObs (mpNProg .sys 3)) (o : PTXOptions) (L : Launch) :
    (PTX95 (mpNProg .sys 3) O o).Applies L :=
  mpNProg_ptx95_applies .sys 3 O o L
example (o : PTXOptions) (N : NumRules) (L : Launch) :
    (⟨mpNf .cta 1 fun _ => false, (mpNProg_cands .cta 1 L _).2 ⟨_, rfl⟩⟩ :
        (ptxSpace (mpNProg .cta 1) (obs _)).Exec L) ∈
        (Ax (PTX95 (mpNProg .cta 1) (obs _) o) N).execs L ∧
      (Ax (PTX95 (mpNProg .cta 1) (obs _) o) N).Race
        (⟨mpNf .cta 1 fun _ => false, (mpNProg_cands .cta 1 L _).2 ⟨_, rfl⟩⟩ :
          (ptxSpace (mpNProg .cta 1) (obs _)).Exec L) ∧
      (mpNf .cta 1 fun _ => false).ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  have h := mpNf_cta_stale_mem_ax o 1 _ 0 rfl (obs _) N L fun _ h => h
  ⟨h.1, (PTX95.race_iff _).2 ⟨_, _, _, h.2.2.2.2.1, h.2.2.2.2.2⟩, h.2.2.2.1⟩
example (o : PTXOptions) (O : SpaceObs (mpNProg .cta 3)) (hA : O.AdmitsReplayed) (N : NumRules)
    (L : Launch) :
    (⟨mpNf .cta 3 fun j => j != 2, (mpNProg_cands .cta 3 L _).2 ⟨_, rfl⟩⟩ :
        (ptxSpace (mpNProg .cta 3) O).Exec L) ∈ (Hw (PTX95 (mpNProg .cta 3) O o) N).execs L ∧
      (mpNf .cta 3 fun j => j != 2).ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 ∧
      (mpNf .cta 3 fun j => j != 2).RRacy o.fenceProxy o.causality (2 : Fin 8) (7 : Fin 8) :=
  have h := mpNf_cta_stale_mem_ax o 3 _ 2 rfl O N L fun X h =>
    hA N X fun e => (h e).mono fun _ _ => Cand.PreservedRfDep.le
  ⟨h.2.1, h.2.2.2.1, h.2.2.2.2.2⟩

end MPNPTX

/-! ## The family with the flag read free too

`mpNg s n src fl` (defined in the first section, with its well-formedness `mpNg_wf`, reads-from
`mpNg_rf`, reached events `mpNg_reached`, and its ranks at `PTX95` in the second) is `mpNf s n src`
with the flag read free as well: the acquire `n + 1` reads the flag byte `n` from the release `n`
when `fl` and from the initial value otherwise. At `fl = true` it is `mpNf s n src` by definition
(`mpNg_true`). Its program `mpNgProg s n` supplies every member, one for each choice of the payload
sources `src` and the flag source `fl`.

At system scope, when the flag read reads from the release (the premise `hfl`, which forces
`fl = true`, `mpNg_fl`), no payload read is stale, at `AMD` (`mpNg_noReadStale_amd`) and at `PTX95`
(`mpNg_noReadStale_ptx95`), both from `staged_noReadStale` with `mpNStaged`. At `AMD` the
proposition is `mpNf_noReadStale_amd`'s at the member, which already covers every program that
supplies it. At `PTX95` the program is `mpNgProg .sys n`, and the proposition is
`mpNf_noReadStale_ptx95`'s at the member, since `PTX95`'s consistency of a candidate does not
depend on the program. `staged_noReadStale` also applies at `mpNgProg .sys n` itself (an
`example`), whose members with the flag read of the initial value `mpNProg .sys n` does not supply:
D1's laws come from its own `ordAcyclic` (`mpNgProg_ptx95_ordAcyclic`), since on every member that
satisfies the second clause of the causality axiom causality order increases the index of the
event (`mpNg_cause_lt`): a backward from-reads step, from a payload read or the flag read of the
initial value to the write of its byte, ends at that read again, which the clause forbids. A
payload read of the initial value is stale whatever the flag read reads (`mpNg_readsBefore`).
Neither theorem holds without the premise `hfl`: on the member whose flag read reads the initial
value a stale payload read is consistent with both contracts' clauses (`mpNg_false_stale`), and
neither `AMD`'s happens-before nor `PTX95`'s causality order joins the write `i` to the read
`i + (n + 2)` (`mpNg_false_race_at`, `mpNg_false_racy_at`).

The member whose flag read reads the initial value, `mpNg s n src false`, has no synchronization at
`AMD` (`mpNg_false_no_sso`) and no synchronizes-with at `PTX95` (in the proof of
`mpNg_false_causalityAx2`), at every scope: the only acquire reads from no write. So a stale
payload read is consistent with `AMD`'s clauses and `PTX95`'s (`mpNg_false_stale`), the payload
write and read race at `AMD` (`mpNg_false_race_at`), which leaves `mpNgProg s n` undefined when
`0 < n` (`mpNgProg_not_wellDefined`), and they are in a data race at `PTX95`
(`mpNg_false_racy_at`). `PTX95` applies to `mpNgProg s n` (`mpNgProg_ptx95_applies`: no
mixed-size race), and at every observer that admits each candidate all of whose events are
replayed at `Cand.PreservedRfBar` the member is an execution of `Ax` and `Hw` of `PTX95` for the
program, with its stale read and that race (`mpNg_false_stale_mem_ax`); at an observer that admits
nothing it is no execution. -/

section MPNG

variable {s : Scope} {n : ℕ} {src : ℕ → Bool} {fl : Bool}

/-- **The flag read reads from the release only when `fl`**, for every scope `s`, `n`, sources
`src` and flag source `fl`: the one reads-from edge into the acquire `n + 1` is the flag edge. -/
theorem mpNg_fl (h : (mpNg s n src fl).rf (⟨n, by omega⟩ : Fin (2 * n + 2)) ⟨n + 1, by omega⟩ n) :
    fl = true :=
  (mpNg_rf.1 h).elim (·.1) fun h => absurd h.2.1 (lt_irrefl n)

/-- **`staged_noReadStale` at `AMD` on every member of the family with the flag read free at system
scope whose flag read reads from the release**, for every `n`, sources `src`, flag source `fl` and
program `P` that supplies `mpNg .sys n src fl` at the launch `L`: when the
acquire `n + 1` reads the flag byte `n` from the release `n` (the premise `hfl`) and `AMD`'s
clauses admit the member, the read `i + (n + 2)` does not read the byte `i` from before the write
`i`, for every `i < n`. The premise gives `fl = true` (`mpNg_fl`), where the member is
`mpNf .sys n src` (`mpNg_true`), and the conclusion is `mpNf_noReadStale_amd`'s (`mpNStaged n`'s
check by `mpNStaged_check_amd`) at `P`. -/
theorem mpNg_noReadStale_amd {P : Prog} {L : Launch} (n : ℕ) (src : ℕ → Bool)
    (fl : Bool)
    (hfl : (mpNg .sys n src fl).rf (⟨n, by omega⟩ : Fin (2 * n + 2)) ⟨n + 1, by omega⟩ n)
    (hP : P.cands L (mpNg .sys n src fl)) (hX : (mpNg .sys n src fl).AMDConsistent)
    (i : Fin n) :
    ¬ (mpNg .sys n src fl).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))
      ⟨i.val, by omega⟩ i.val := by
  obtain rfl := mpNg_fl hfl
  exact mpNf_noReadStale_amd n src hP hX i

/-- **`staged_noReadStale` at `PTX95` on every member of the family with the flag read free at
system scope whose flag read reads from the release**, for every option `o`, `n`, sources `src`,
flag source `fl`, observations `O` and launch `L`: on a `PTX95`-consistent execution of
`mpNgProg .sys n` whose candidate is `mpNg .sys n src fl` and whose acquire `n + 1` reads the flag
byte `n` from the release `n` (the premise `hfl`, so `fl = true`, `mpNg_fl`), the read
`i + (n + 2)` does not read the byte `i` from before the write `i`, for every `i < n`. The member
is then `mpNf .sys n src` (`mpNg_true`), and `PTX95`'s consistency of a candidate (`Cand.Allowed`)
does not depend on the program, so the conclusion is `mpNf_noReadStale_ptx95`'s at the observer
`obs`; `staged_noReadStale` also applies at `mpNgProg .sys n` itself, with D1's laws from
`mpNgProg_ptx95_ordAcyclic` (the `example` after it). -/
theorem mpNg_noReadStale_ptx95 (o : PTXOptions) (n : ℕ) (src : ℕ → Bool) (fl : Bool)
    (hfl : (mpNg .sys n src fl).rf (⟨n, by omega⟩ : Fin (2 * n + 2)) ⟨n + 1, by omega⟩ n)
    {O : SpaceObs (mpNgProg .sys n)} {L : Launch}
    (hX : (PTX95 (mpNgProg .sys n) O o).Consistent
      (⟨mpNg .sys n src fl, (mpNgProg_cands .sys n L _).2 ⟨src, fl, rfl⟩⟩ :
        (ptxSpace (mpNgProg .sys n) O).Exec L))
    (i : Fin n) :
    ¬ (mpNg .sys n src fl).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))
      ⟨i.val, by omega⟩ i.val := by
  obtain rfl := mpNg_fl hfl
  exact mpNf_noReadStale_ptx95 o n src (O := obs _) (L := L) hX i

example (o : PTXOptions) (n : ℕ) (src : ℕ → Bool) {O : SpaceObs (mpNgProg .sys n)} {L : Launch}
    (hX : (PTX95 (mpNgProg .sys n) O o).Consistent
      (⟨mpNg .sys n src true, (mpNgProg_cands .sys n L _).2 ⟨src, true, rfl⟩⟩ :
        (ptxSpace (mpNgProg .sys n) O).Exec L)) (i : Fin n) :
    ¬ (mpNg .sys n src true).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))
      ⟨i.val, by omega⟩ i.val :=
  have : D1Laws (PTX95 (mpNgProg .sys n) O o) (mpNStaged n).order.endpoints :=
    (PTX95.d1Laws_iff _).2 (mpNgProg_ptx95_ordAcyclic .sys n O o)
  staged_noReadStale (mpNStaged n) (PTX95.stepMeaning (mpNgProg .sys n) O o)
    (fun _ _ h => by simp [mpNStaged] at h) (fun _ => ⟨_, rfl⟩)
    (⟨mpNg .sys n src true, (mpNgProg_cands .sys n L _).2 ⟨src, true, rfl⟩⟩ :
      (ptxSpace (mpNgProg .sys n) O).Exec L) hX
    (fun j => (j.val, (⟨j.val, by omega⟩ : Fin (2 * n + 2)), ⟨j.val + (n + 2), by omega⟩))
    (mpNStaged_check_ptx95 o n src ((mpNgProg_cands .sys n L _).2 ⟨src, true, rfl⟩)) i

example : mpNg .sys 1 (fun _ => false) true = mpNf .sys 1 fun _ => false := mpNg_true
example : mpNg .cta 3 (fun j => j != 2) true = mpNf .cta 3 fun j => j != 2 := mpNg_true
example (L : Launch) : (mpNgProg .sys 1).cands L (mpNg .sys 1 (fun _ => true) false) :=
  (mpNgProg_cands .sys 1 L _).2 ⟨_, _, rfl⟩
example (L : Launch) : (mpNgProg .cta 3).cands L (mpNg .cta 3 (fun j => j != 2) true) :=
  (mpNgProg_cands .cta 3 L _).2 ⟨_, _, rfl⟩
example : (mpNg .sys 1 (fun _ => true) false).rf (0 : Fin 4) (3 : Fin 4) 0 :=
  mpNg_rf.2 (Or.inr ⟨rfl, by decide, rfl, rfl⟩)
example : (mpNg .cta 3 (fun j => j != 2) true).rf (3 : Fin 8) (4 : Fin 8) 3 :=
  mpNg_rf.2 (Or.inl ⟨rfl, rfl, rfl, rfl⟩)
example (fl : Bool) (h : (mpNg .sys 1 (fun _ => false) fl).rf (1 : Fin 4) (2 : Fin 4) 1) :
    fl = true :=
  mpNg_fl h
example : ¬ (mpNg .sys 3 (fun _ => true) false).rf (3 : Fin 8) (4 : Fin 8) 3 :=
  fun h => absurd (mpNg_fl h) (by decide)
example : (mpNg .sys 1 (fun _ => false) false).ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  mpNg_readsBefore (i := (0 : Fin 1)) rfl
example : (mpNg .sys 3 (fun j => j != 2) true).ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 :=
  mpNg_readsBefore (i := (2 : Fin 3)) rfl
example (fp : FenceProxy) :
    ¬ (mpNg .sys 1 (fun _ => false) false).ObsOrd fp (3 : Fin 4) (0 : Fin 4) :=
  fun h => absurd (mpNg_obsOrd_lt h) (by decide)
example (fp : FenceProxy) :
    ¬ (mpNg .cta 3 (fun j => j != 2) false).ObsOrd fp (7 : Fin 8) (2 : Fin 8) :=
  fun h => absurd (mpNg_obsOrd_lt h) (by decide)
example (fp : FenceProxy) :
    ¬ (mpNg .sys 1 (fun _ => true) false).Base fp (2 : Fin 4) (1 : Fin 4) :=
  fun h => absurd (mpNg_base_lt h) (by decide)
example (fp : FenceProxy) :
    ¬ (mpNg .sys 3 (fun j => j != 2) false).Base fp (5 : Fin 8) (4 : Fin 8) :=
  fun h => absurd (mpNg_base_lt h) (by decide)
example (o : PTXOptions) (h : (mpNg .sys 1 (fun _ => false) false).Allowed o) :
    ¬ (mpNg .sys 1 (fun _ => false) false).Cause o.fenceProxy o.causality (2 : Fin 4) (1 : Fin 4) :=
  fun hc => absurd (mpNg_cause_lt h.2.2.2.2.2.2.1.2 hc) (by decide)
example (o : PTXOptions) (h : (mpNg .sys 3 (fun j => j != 2) false).Allowed o) :
    ¬ (mpNg .sys 3 (fun j => j != 2) false).Cause o.fenceProxy o.causality
      (7 : Fin 8) (2 : Fin 8) :=
  fun hc => absurd (mpNg_cause_lt h.2.2.2.2.2.2.1.2 hc) (by decide)
example (O : SpaceObs (mpNgProg .sys 1)) (o : PTXOptions) :
    Provides (PTX95 (mpNgProg .sys 1) O o) .ordAcyclic :=
  mpNgProg_ptx95_ordAcyclic .sys 1 O o
example (O : SpaceObs (mpNgProg .sys 3)) (o : PTXOptions) (E : Set PTXVocab.EndpointRule) :
    D1Laws (PTX95 (mpNgProg .sys 3) O o) E :=
  (PTX95.d1Laws_iff E).2 (mpNgProg_ptx95_ordAcyclic .sys 3 O o)
-- `ptx95_provides_of_sub` at a second pair: the members whose flag read reads the initial value.
example (O : SpaceObs ⟨fun _ X => ∃ src, X = mpNg .sys 3 src false⟩) (o : PTXOptions) :
    Provides (PTX95 ⟨fun _ X => ∃ src, X = mpNg .sys 3 src false⟩ O o) .ordAcyclic :=
  ptx95_provides_of_sub (P := ⟨fun _ X => ∃ src, X = mpNg .sys 3 src false⟩)
    (Q := mpNgProg .sys 3) (fun _ _ ⟨src, h⟩ => ⟨src, false, h⟩) O (obs _) o _
    (mpNgProg_ptx95_ordAcyclic .sys 3 (obs _) o)
example (L : Launch) (hX : (mpNg .sys 1 (fun _ => true) true).AMDConsistent) :
    ¬ (mpNg .sys 1 (fun _ => true) true).ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  mpNg_noReadStale_amd (P := mpNgProg .sys 1) (L := L) 1 _ true
    (mpNg_rf.2 (Or.inl ⟨rfl, rfl, rfl, rfl⟩)) ⟨_, _, rfl⟩ hX 0
example (L : Launch) (hX : (mpNg .sys 3 (fun j => decide (j < 3)) true).AMDConsistent) :
    ¬ (mpNg .sys 3 (fun j => decide (j < 3)) true).ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 :=
  mpNg_noReadStale_amd (P := mpNgProg .sys 3) (L := L) 3 _ true
    (mpNg_rf.2 (Or.inl ⟨rfl, rfl, rfl, rfl⟩)) ⟨_, _, rfl⟩ hX 2
example (o : PTXOptions) (O : SpaceObs (mpNgProg .sys 1)) (L : Launch)
    (hX : (PTX95 (mpNgProg .sys 1) O o).Consistent
      (⟨mpNg .sys 1 (fun _ => true) true, (mpNgProg_cands .sys 1 L _).2 ⟨_, _, rfl⟩⟩ :
        (ptxSpace (mpNgProg .sys 1) O).Exec L)) :
    ¬ (mpNg .sys 1 (fun _ => true) true).ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  mpNg_noReadStale_ptx95 o 1 _ true (mpNg_rf.2 (Or.inl ⟨rfl, rfl, rfl, rfl⟩)) hX 0
example (o : PTXOptions) (O : SpaceObs (mpNgProg .sys 3)) (L : Launch)
    (hX : (PTX95 (mpNgProg .sys 3) O o).Consistent
      (⟨mpNg .sys 3 (fun j => decide (j < 3)) true, (mpNgProg_cands .sys 3 L _).2 ⟨_, _, rfl⟩⟩ :
        (ptxSpace (mpNgProg .sys 3) O).Exec L)) :
    ¬ (mpNg .sys 3 (fun j => decide (j < 3)) true).ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 :=
  mpNg_noReadStale_ptx95 o 3 _ true (mpNg_rf.2 (Or.inl ⟨rfl, rfl, rfl, rfl⟩)) hX 2

/-- The rank of the per-byte clause at `AMD` and of SC per location at `PTX95` of the member
`mpNg s n src false`, whose flag read reads the initial value, at the event `i`: 0 at the flag read
`n + 1` and at a payload read `i ≥ n + 2` of the initial value, `i + 1` at every other event. -/
def mpngRank (n : ℕ) (src : ℕ → Bool) (i : ℕ) : ℕ := if i = n + 1 then 0 else mpnRank n src i

/-- **The rank `mpngRank` increases along reads-from of `mpNg s n src false`**, for every scope
`s`, `n`, sources `src` and byte `ℓ`: its one kind of edge, from a write `i < n` to the read
`i + (n + 2)` whose source `src i` holds, goes from the rank `i + 1` to the rank
`i + (n + 2) + 1`. -/
theorem mpngRank_rf {a b : (mpNg s n src false).E} {ℓ : ℕ} (h : (mpNg s n src false).rf a b ℓ) :
    mpngRank n src a.val < mpngRank n src b.val := by
  rcases mpNg_rf.1 h with ⟨h0, -⟩ | ⟨hs, h1, h2, -⟩
  · exact absurd h0 (by decide)
  · have e : b.val - (n + 2) = a.val := by omega
    unfold mpngRank
    rw [ite_eq_right (show ¬ a.val = n + 1 by omega), ite_eq_right (show ¬ b.val = n + 1 by omega),
      mpnRank_of_src (i := a.val) (Or.inl (by omega)),
      mpnRank_of_src (i := b.val) (Or.inr (by rw [e]; exact hs))]
    omega

/-- **The rank `mpngRank` puts a read of the initial value of `mpNg s n src false` before every
write of its byte**, for every scope `s`, `n`, sources `src` and byte `ℓ`: such a read is the flag
read `n + 1` or a payload read `i + (n + 2)` with `src i` false, both at the rank 0, and a write `b`
has the rank `b + 1`. -/
theorem mpngRank_init {a b : (mpNg s n src false).E} {ℓ : ℕ}
    (ha : (mpNg s n src false).ReadsInit a ℓ) (hw : ((mpNg s n src false).lab b).IsWrite)
    (hb : ((mpNg s n src false).lab b).Byte ℓ) :
    mpngRank n src a.val < mpngRank n src b.val := by
  obtain ⟨hr, haℓ, hn⟩ := ha
  have hra := (mpNf_isRead (s := s) (src := src) a).1 hr
  have hwb := (mpNf_isWrite (s := s) (src := src) b).1 hw
  have ea := (mpNf_byte (s := s) (src := src) a ℓ).1 haℓ
  have eb := (mpNf_byte (s := s) (src := src) b ℓ).1 hb
  have hlt := a.isLt
  have rb : mpngRank n src b.val = b.val + 1 := by
    unfold mpngRank
    rw [ite_eq_right (show ¬ b.val = n + 1 by omega)]
    exact mpnRank_of_src (Or.inl (by omega))
  rw [rb]
  by_cases h1 : a.val = n + 1
  · unfold mpngRank
    rw [ite_eq_left h1]
    omega
  · have e1 : mpnAddr n a.val = a.val - (n + 2) := by unfold mpnAddr; split_ifs <;> omega
    have e2 : mpnAddr n b.val = b.val := by unfold mpnAddr; split_ifs; omega
    have hs : src (a.val - (n + 2)) = false := by
      by_contra hs
      apply hn b
      refine mpNg_rf.2 (Or.inr ⟨?_, by omega, by omega, by omega⟩)
      have e3 : b.val = a.val - (n + 2) := by omega
      rw [e3]; simpa using hs
    unfold mpngRank
    rw [ite_eq_right h1, mpnRank_of_init (i := a.val) (by omega) hs]
    omega

/-- **The member whose flag read reads the initial value has no synchronization**
(`Cand.HsaSSO`), at every scope `s`, for every `n` and sources `src`: the read of a synchronization
acquires, so it is the flag read `n + 1`, which reads from no write. -/
theorem mpNg_false_no_sso (a b : (mpNg s n src false).E) : ¬ (mpNg s n src false).HsaSSO a b := by
  rintro ⟨-, -, -, -, -, hb, -, -, ℓ, h | ⟨w, h, -⟩⟩
  · change mpnSem n b.val = .acquire ∨ mpnSem n b.val = .acqRel ∨ mpnSem n b.val = .sc at hb
    rcases mpNg_rf.1 h with ⟨h0, -⟩ | ⟨-, h1, h2, -⟩
    · exact absurd h0 (by decide)
    · unfold mpnSem at hb
      split_ifs at hb <;> first | omega | simp at hb
  · exact h.elim

/-- **The member whose flag read reads the initial value is consistent with `AMD`'s clauses**, at
every scope `s`, for every `n` and sources `src`, a payload read of the initial value included:
`mpNg_amd` at the flag source `false` and the rank `mpngRank` (`mpngRank_rf`, `mpngRank_init`). No
read reads from the release, so there is no synchronization (`Cand.HsaSSO`) and happens-before is
program order (`hb_po`), which joins no two events of one byte (`mpNf_po_addr`). -/
theorem mpNg_false_amd (s : Scope) (n : ℕ) (src : ℕ → Bool) :
    (mpNg s n src false).AMDConsistent :=
  mpNg_amd (mpngRank n src) (fun hb he => absurd he (mpNf_po_addr (s := s) (src := src)
    (hb_po mpNg_false_no_sso mpNg_noBar mpNg_wf.2.2.2.2.2.2.1 hb))) mpngRank_rf mpngRank_init

/-- **The second clause of the causality axiom holds on the member whose flag read reads the
initial value**, at every scope `s`, for every `n`, sources `src`, fence proxy reading `fp` and
shape `cs`: no read that a write precedes in causality order reads a byte of the write from before
it. No read reads from the release, so there is no synchronizes-with edge (the read of an acquire
pattern is strong, so it is the flag read, which has no reads-from source) and base causality is
program order, which does not go from a write to a read; observation order is one reads-from edge
from a write `i < n` to the read `i + (n + 2)`, and program order from that read reaches no later
event of the byte `i`; a write takes no from-reads step; and coherence is empty. -/
theorem mpNg_false_causalityAx2 {fp : FenceProxy} {cs : CausalityShape}
    (w r : (mpNg s n src false).E) (ℓ : ℕ) (h : (mpNg s n src false).Cause fp cs w r) :
    ¬ (mpNg s n src false).ReadsBefore r w ℓ := by
  have nsw : ∀ a b : (mpNg s n src false).E, ¬ (mpNg s n src false).SW fp a b := by
    rintro a b (⟨-, -, h⟩ | ⟨h, -⟩ | ⟨x, y, -, ⟨hy, hst, -, -⟩, ho, -⟩)
    · exact h
    · exact absurd h (by show mpnKind n a.val ≠ .barArrive; unfold mpnKind; split_ifs <;> simp)
    · have hy' := (mpNf_isRead (s := s) (src := src) y).1 hy
      obtain ⟨z, ℓ, hz⟩ : ∃ z ℓ, (mpNg s n src false).rf z y ℓ := by
        unfold Cand.ObsOrd at ho
        cases ho with
        | single h => exact ⟨_, h.2⟩
        | tail _ h => exact ⟨_, h.2⟩
      change mpnSem n y.val ≠ .weak at hst
      rcases mpNg_rf.1 hz with ⟨h0, -⟩ | ⟨-, h1, h2, -⟩
      · exact absurd h0 (by decide)
      · unfold mpnSem at hst
        split_ifs at hst <;> first | omega | exact hst rfl
  have bpo : ∀ {a b : (mpNg s n src false).E}, (mpNg s n src false).Base fp a b →
      (mpNg s n src false).po a b := by
    intro a b h
    unfold Cand.Base at h
    induction h with
    | single h => exact h.resolve_right (nsw _ _)
    | tail _ h ih =>
      have h' := h.resolve_right (nsw _ _)
      obtain ⟨a1, a2⟩ := ih
      obtain ⟨b1, b2⟩ := h'
      exact ⟨lt_trans a1 b1, by omega⟩
  have orf : ∀ {x y : (mpNg s n src false).E}, (mpNg s n src false).ObsOrd fp x y →
      ∃ ℓ, (mpNg s n src false).rf x y ℓ := by
    intro x y h
    unfold Cand.ObsOrd at h
    induction h with
    | single h => exact h.2
    | tail _ h ih =>
      obtain ⟨ℓ1, h1⟩ := ih
      obtain ⟨-, ℓ2, h2⟩ := h
      rcases mpNg_rf.1 h1 with ⟨h0, -⟩ | ⟨-, a1, a2, -⟩ <;>
        rcases mpNg_rf.1 h2 with ⟨h0', -⟩ | ⟨-, b1, b2, -⟩ <;>
        first | exact absurd h0 (by decide) | exact absurd h0' (by decide) | omega
  rintro ⟨hw, hwℓ, ⟨_, _, hco⟩ | ⟨hr, hrℓ, -⟩⟩
  · exact hco
  have hw' := (mpNf_isWrite (s := s) (src := src) w).1 hw
  have hr' := (mpNf_isRead (s := s) (src := src) r).1 hr
  have ew := (mpNf_byte (s := s) (src := src) w ℓ).1 hwℓ
  have er := (mpNf_byte (s := s) (src := src) r ℓ).1 hrℓ
  have hlt := r.isLt
  rcases h with h | ⟨z, hs, h⟩
  · obtain ⟨h1, h2⟩ := bpo h.1
    omega
  obtain ⟨hz1, hz2⟩ := bpo h.1
  rcases hs with hs | ⟨-, ℓ', hs⟩ | ⟨-, hs⟩
  · obtain ⟨ℓ', hx⟩ := orf hs
    rcases mpNg_rf.1 hx with ⟨h0, -⟩ | ⟨-, h1, h2, -⟩
    · exact absurd h0 (by decide)
    · unfold mpnAddr at ew er
      split_ifs at ew er <;> omega
  · obtain ⟨-, -, ⟨_, _, hco⟩ | ⟨hwr, -, -⟩⟩ := hs
    · exact hco
    · have := (mpNf_isRead (s := s) (src := src) w).1 hwr
      omega
  · exact hs

/-- **The member whose flag read reads the initial value satisfies every clause of `PTX95`**
(`Cand.Allowed`), at every scope `s`, for every `n`, sources `src` and option `o`, a payload read
of the initial value included: `mpNg_allowed` at the flag source `false`, with the second clause
of the causality axiom (`mpNg_false_causalityAx2`) and the rank `mpngRank`, which reads-from and
from-reads of the initial value increase (`mpngRank_rf`, `mpngRank_init`). -/
theorem mpNg_false_allowed (o : PTXOptions) (s : Scope) (n : ℕ) (src : ℕ → Bool) :
    (mpNg s n src false).Allowed o :=
  mpNg_allowed o (mpngRank n src) mpngRank_rf mpngRank_init fun w r ℓ h =>
    mpNg_false_causalityAx2 w r ℓ h

/-- **A stale payload read on the member whose flag read reads the initial value is consistent
with both contracts' clauses**, at every scope `s` (system scope included), for every `n`,
sources `src`, option `o` and `i < n` with `src i` false: `mpNg s n src false` is consistent with
`AMD`'s clauses (`mpNg_false_amd`) and satisfies every clause of `PTX95` (`Cand.Allowed`,
`mpNg_false_allowed`), and its read `i + (n + 2)` reads the byte `i` from before the write `i`
(`mpNg_readsBefore`). It states consistency only; the races of the pair are `mpNg_false_race_at`
(`AMD`) and `mpNg_false_racy_at` (`PTX95`), and the member's membership in `PTX95`'s executions,
at the observers that admit it, is `mpNg_false_stale_mem_ax`. -/
theorem mpNg_false_stale (o : PTXOptions) (s : Scope) (n : ℕ) (src : ℕ → Bool) (i : Fin n)
    (hi : src i.val = false) :
    (mpNg s n src false).AMDConsistent ∧ (mpNg s n src false).Allowed o ∧
      (mpNg s n src false).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))
        ⟨i.val, by omega⟩ i.val :=
  ⟨mpNg_false_amd s n src, mpNg_false_allowed o s n src, mpNg_readsBefore hi⟩

/-- **On the member whose flag read reads the initial value the write `i` and the read
`i + (n + 2)` race at `AMD`** (the body of `Cand.HsaRace` at this pair and the byte `i`), at every
scope `s`, system scope included, for every `n`, sources `src` and `i < n`, whatever the read's
source: they conflict at the byte `i`, both are reached (`mpNg_reached`), neither happens before
the other (happens-before is program order, `hb_po` with `mpNg_false_no_sso`, which does not
cross threads) and the write is weak, so they are not exempt. -/
theorem mpNg_false_race_at (s : Scope) (n : ℕ) (src : ℕ → Bool) (i : Fin n) :
    ((mpNg s n src false).Conflict (⟨i.val, by omega⟩ : Fin (2 * n + 2))
        ⟨i.val + (n + 2), by omega⟩ i.val ∧
      Replay.Reached (mpNg s n src false).PreservedRfBar (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ∧
      Replay.Reached (mpNg s n src false).PreservedRfBar
        (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))) ∧
    ¬ (mpNg s n src false).HsaHB (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ⟨i.val + (n + 2), by omega⟩ ∧
    ¬ (mpNg s n src false).HsaHB (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2)) ⟨i.val, by omega⟩ ∧
    ¬ (mpNg s n src false).HsaExempt (⟨i.val, by omega⟩ : Fin (2 * n + 2))
      ⟨i.val + (n + 2), by omega⟩ := by
  have hi := i.isLt
  have hpo : ∀ {a b}, (mpNg s n src false).HsaHB a b → (mpNg s n src false).po a b :=
    fun h => hb_po mpNg_false_no_sso mpNg_noBar mpNg_wf.2.2.2.2.2.2.1 h
  refine ⟨⟨⟨Fin.ne_of_val_ne (by show i.val ≠ i.val + (n + 2); omega),
    (mpNf_byte (s := s) (src := src) (⟨i.val, by omega⟩ : Fin (2 * n + 2)) _).2 ?_,
    (mpNf_byte (s := s) (src := src) (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2)) _).2 ?_,
    Or.inl ((mpNf_isWrite (s := s) (src := src) (⟨i.val, by omega⟩ : Fin (2 * n + 2))).2
      (show i.val ≤ n by omega))⟩, mpNg_reached _, mpNg_reached _⟩,
    fun h => ?_, fun h => ?_, fun h => h.1 ?_⟩
  · show mpnAddr n i.val = i.val
    unfold mpnAddr; split_ifs <;> omega
  · show mpnAddr n (i.val + (n + 2)) = i.val
    unfold mpnAddr; split_ifs <;> omega
  · obtain ⟨-, h | h⟩ := hpo h
    · exact absurd h (by show ¬ i.val + (n + 2) ≤ n; omega)
    · exact absurd h (by show ¬ n + 1 ≤ i.val; omega)
  · exact absurd (hpo h).1 (by show ¬ i.val + (n + 2) < i.val; omega)
  · show mpnSem n i.val = .weak
    unfold mpnSem; split_ifs <;> first | rfl | omega

/-- **`AMD` leaves the program of the family with the flag read free undefined when `0 < n`**, at
every scope `s`, system scope included, for every `n > 0` and launch `L`: its member
`mpNg s n (fun _ => true) false` is consistent with `AMD`'s clauses (`mpNg_false_amd`) and has a
race, the write 0 and the read `n + 2` (`mpNg_false_race_at`), so `AMDWellDefined` fails. At
system scope `AMD` defines `mpNProg .sys n` (`mpNProg_sys_wellDefined`), whose flag read reads from
the release. -/
theorem mpNgProg_not_wellDefined (s : Scope) (n : ℕ) (hn : 0 < n) (L : Launch) :
    ¬ AMDWellDefined (mpNgProg s n) L :=
  fun h => (h _ ⟨fun _ => true, false, rfl⟩ (mpNg_false_amd s n _)).1
    ⟨_, _, _, mpNg_false_race_at s n _ ⟨0, hn⟩⟩

/-- **On the member whose flag read reads the initial value a stale payload read is in a data race
with its write at `PTX95`**, at every scope `s`, system scope included, for every fence proxy
reading `fp`, shape `cs`, `n`, sources `src` and `i < n` with `src i` false: the write `i` and the
read `i + (n + 2)` conflict at the byte `i` (`mpNg_false_race_at`); causality order does not relate
the write to the read, which reads the byte from before it (`mpNg_readsBefore`, against
`mpNg_false_causalityAx2`), nor the read to the write, since it increases the index of the event
(`mpNg_cause_lt`); and they are not morally strong (different threads, and the write is weak). -/
theorem mpNg_false_racy_at (fp : FenceProxy) (cs : CausalityShape) (s : Scope) (n : ℕ)
    (src : ℕ → Bool) (i : Fin n) (hi : src i.val = false) :
    (mpNg s n src false).Conflict (⟨i.val, by omega⟩ : Fin (2 * n + 2))
        ⟨i.val + (n + 2), by omega⟩ i.val ∧
      (mpNg s n src false).Racy fp cs (⟨i.val, by omega⟩ : Fin (2 * n + 2))
        ⟨i.val + (n + 2), by omega⟩ := by
  have hlt := i.isLt
  refine ⟨(mpNg_false_race_at s n src i).1.1,
    fun h => mpNg_false_causalityAx2 _ _ _ h (mpNg_readsBefore hi),
    fun h => absurd (mpNg_cause_lt (fun w r ℓ => mpNg_false_causalityAx2 w r ℓ) h)
      (by show ¬ i.val + (n + 2) < i.val; omega), ?_⟩
  rintro ⟨ht | ⟨hst, -⟩, -⟩
  · change ((0 : ℕ), (0 : ℕ), mpnThread n i.val, mpnThread n i.val) =
      ((0 : ℕ), (0 : ℕ), mpnThread n (i.val + (n + 2)), mpnThread n (i.val + (n + 2))) at ht
    have h3 := congrArg (fun p : ℕ × ℕ × ℕ × ℕ => p.2.2.2) ht
    simp only at h3
    unfold mpnThread at h3
    split_ifs at h3 <;> omega
  · exact hst (by show mpnSem n i.val = .weak; unfold mpnSem; split_ifs <;> first | rfl | omega)

/-- **`PTX95` applies to the program of the family with the flag read free**, for every scope `s`,
`n`, observations `O`, option `o` and launch `L`: every event is a one-byte access, so no member
has a mixed-size race (`NoMixedRace`). Applicability is all it states: it does not make a member an
execution of `Ax` or `Hw`, which also asks the observer's admission. -/
theorem mpNgProg_ptx95_applies (s : Scope) (n : ℕ) (O : SpaceObs (mpNgProg s n)) (o : PTXOptions)
    (L : Launch) : (PTX95 (mpNgProg s n) O o).Applies L := by
  show NoMixedRace (mpNgProg s n) o L
  rintro X ⟨src, fl, rfl⟩ ⟨a, b, ℓ, -, ⟨⟨ℓ', ha, hb⟩, hns⟩, -⟩
  exact hns ⟨((mpNf_byte (s := s) (src := src) a ℓ').1 ha).trans
    ((mpNf_byte (s := s) (src := src) b ℓ').1 hb).symm, rfl⟩

/-- **On the member whose flag read reads the initial value a stale payload read is an execution
of `PTX95`'s raw model and of its hardware admission, with its race**, at every scope `s`, system
scope included, for every option `o`, `n`, sources `src`, `i < n` with `src i` false, observations
`O`, numeric rules `N` and launch `L` such that `O` admits at `N` every candidate of `mpNgProg s n`
at `L` all of whose events are replayed at `Cand.PreservedRfBar` (the named premise `hO`; `obs`
has it, and so has every observer with `SpaceObs.AdmitsReplayed`): `mpNg_stale_mem_ax` at the flag
source `false`, so `mpNg s n src false`, as a candidate of the program, is an execution of
`Ax (PTX95 (mpNgProg s n) O o) N` at `L` (the clauses by `mpNg_false_allowed`, the admission by
`hO` and `mpNg_reached`) and of `Hw (PTX95 (mpNgProg s n) O o) N` at `L` (`Ax_sub_Hw`,
`PTX95.survivorsRaw`); `PTX95` applies at `L` (`mpNgProg_ptx95_applies`); the read `i + (n + 2)`
reads the byte `i` from before the write `i` (`mpNg_readsBefore`); and the write and the read
conflict at the byte `i`, are both reached, and are related neither way by causality order among
reached events and not morally strong (`mpNg_false_racy_at`), which is a race of `PTX95` at that
pair (`PTX95.race_iff`). Without `hO` there is no such conclusion: at an observer that admits
nothing the member is no execution. -/
theorem mpNg_false_stale_mem_ax (o : PTXOptions) (s : Scope) (n : ℕ) (src : ℕ → Bool) (i : Fin n)
    (hi : src i.val = false) (O : SpaceObs (mpNgProg s n)) (N : NumRules) (L : Launch)
    (hO : ∀ X : (mpNgProg s n).Candidate L,
      (∀ e, Replay.Reached X.1.PreservedRfBar e) → O.admissible N X) :
    (⟨mpNg s n src false, (mpNgProg_cands s n L _).2 ⟨src, false, rfl⟩⟩ :
        (ptxSpace (mpNgProg s n) O).Exec L) ∈ (Ax (PTX95 (mpNgProg s n) O o) N).execs L ∧
      (⟨mpNg s n src false, (mpNgProg_cands s n L _).2 ⟨src, false, rfl⟩⟩ :
        (ptxSpace (mpNgProg s n) O).Exec L) ∈ (Hw (PTX95 (mpNgProg s n) O o) N).execs L ∧
      (PTX95 (mpNgProg s n) O o).Applies L ∧
      (mpNg s n src false).ReadsBefore (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))
        ⟨i.val, by omega⟩ i.val ∧
      ((mpNg s n src false).Conflict (⟨i.val, by omega⟩ : Fin (2 * n + 2))
          ⟨i.val + (n + 2), by omega⟩ i.val ∧
        Replay.Reached (mpNg s n src false).PreservedRfBar (⟨i.val, by omega⟩ : Fin (2 * n + 2)) ∧
        Replay.Reached (mpNg s n src false).PreservedRfBar
          (⟨i.val + (n + 2), by omega⟩ : Fin (2 * n + 2))) ∧
      (mpNg s n src false).RRacy o.fenceProxy o.causality (⟨i.val, by omega⟩ : Fin (2 * n + 2))
        ⟨i.val + (n + 2), by omega⟩ :=
  mpNg_stale_mem_ax o i hi O N L ((mpNgProg_cands s n L _).2 ⟨src, false, rfl⟩) hO
    (mpNg_false_allowed o s n src) (mpNgProg_ptx95_applies s n O o L)
    (mpNg_false_racy_at _ _ s n src i hi)

example : (mpNg .sys 1 (fun _ => false) false).WellFormed := mpNg_wf
example : (mpNg .cta 3 (fun j => j != 2) true).WellFormed := mpNg_wf
example : mpngRank 1 (fun _ => false) 2 = 0 := rfl
example : mpngRank 3 (fun j => j != 2) 7 = 0 ∧ mpngRank 3 (fun j => j != 2) 6 = 7 := ⟨rfl, rfl⟩
example (h : (mpNg .sys 1 (fun _ => true) false).rf (0 : Fin 4) (3 : Fin 4) 0) :
    mpngRank 1 (fun _ => true) 0 < mpngRank 1 (fun _ => true) 3 :=
  mpngRank_rf h
example (h : (mpNg .sys 3 (fun j => j != 2) false).rf (1 : Fin 8) (6 : Fin 8) 1) :
    mpngRank 3 (fun j => j != 2) 1 < mpngRank 3 (fun j => j != 2) 6 :=
  mpngRank_rf h
example (ha : (mpNg .sys 1 (fun _ => true) false).ReadsInit (2 : Fin 4) 1)
    (hw : ((mpNg .sys 1 (fun _ => true) false).lab (1 : Fin 4)).IsWrite)
    (hb : ((mpNg .sys 1 (fun _ => true) false).lab (1 : Fin 4)).Byte 1) :
    mpngRank 1 (fun _ => true) 2 < mpngRank 1 (fun _ => true) 1 :=
  mpngRank_init ha hw hb
example (ha : (mpNg .sys 3 (fun j => j != 2) false).ReadsInit (7 : Fin 8) 2)
    (hw : ((mpNg .sys 3 (fun j => j != 2) false).lab (2 : Fin 8)).IsWrite)
    (hb : ((mpNg .sys 3 (fun j => j != 2) false).lab (2 : Fin 8)).Byte 2) :
    mpngRank 3 (fun j => j != 2) 7 < mpngRank 3 (fun j => j != 2) 2 :=
  mpngRank_init ha hw hb
example : (mpNg .sys 1 (fun _ => false) false).AMDConsistent := mpNg_false_amd .sys 1 _
example : (mpNg .sys 3 (fun j => j != 2) false).AMDConsistent := mpNg_false_amd .sys 3 _
example (fp : FenceProxy) (cs : CausalityShape)
    (h : (mpNg .sys 1 (fun _ => false) false).Cause fp cs (0 : Fin 4) (3 : Fin 4)) :
    ¬ (mpNg .sys 1 (fun _ => false) false).ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  mpNg_false_causalityAx2 _ _ _ h
example (fp : FenceProxy) (cs : CausalityShape)
    (h : (mpNg .sys 3 (fun j => j != 2) false).Cause fp cs (2 : Fin 8) (7 : Fin 8)) :
    ¬ (mpNg .sys 3 (fun j => j != 2) false).ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 :=
  mpNg_false_causalityAx2 _ _ _ h
example (o : PTXOptions) : (mpNg .sys 1 (fun _ => false) false).Allowed o :=
  mpNg_false_allowed o .sys 1 _
example (o : PTXOptions) : (mpNg .sys 3 (fun j => j != 2) false).Allowed o :=
  mpNg_false_allowed o .sys 3 _
example (o : PTXOptions) :
    (mpNg .sys 1 (fun _ => false) false).AMDConsistent ∧
      (mpNg .sys 1 (fun _ => false) false).Allowed o ∧
      (mpNg .sys 1 (fun _ => false) false).ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  mpNg_false_stale o .sys 1 _ (0 : Fin 1) rfl
example (o : PTXOptions) :
    (mpNg .sys 3 (fun j => j != 2) false).AMDConsistent ∧
      (mpNg .sys 3 (fun j => j != 2) false).Allowed o ∧
      (mpNg .sys 3 (fun j => j != 2) false).ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 :=
  mpNg_false_stale o .sys 3 _ (2 : Fin 3) rfl

example (a b : (mpNg .sys 1 (fun _ => true) false).E) :
    ¬ (mpNg .sys 1 (fun _ => true) false).HsaSSO a b :=
  mpNg_false_no_sso a b
example (a b : (mpNg .sys 3 (fun j => j != 2) false).E) :
    ¬ (mpNg .sys 3 (fun j => j != 2) false).HsaSSO a b :=
  mpNg_false_no_sso a b
example : Replay.Reached (mpNg .sys 1 (fun _ => false) false).PreservedRfBar (2 : Fin 4) :=
  mpNg_reached _
example : Replay.Reached (mpNg .cta 3 (fun j => j != 2) true).PreservedRfBar (7 : Fin 8) :=
  mpNg_reached _
example : (mpNg .sys 1 (fun _ => true) false).HsaRace :=
  ⟨_, _, _, mpNg_false_race_at .sys 1 _ (0 : Fin 1)⟩
example : ¬ (mpNg .sys 3 (fun j => j != 2) false).HsaHB (2 : Fin 8) (7 : Fin 8) :=
  (mpNg_false_race_at .sys 3 _ (2 : Fin 3)).2.1
example (L : Launch) : ¬ AMDWellDefined (mpNgProg .sys 1) L :=
  mpNgProg_not_wellDefined .sys 1 (by decide) L
example (L : Launch) : ¬ AMDWellDefined (mpNgProg .sys 3) L :=
  mpNgProg_not_wellDefined .sys 3 (by decide) L
example (fp : FenceProxy) (cs : CausalityShape) :
    (mpNg .sys 1 (fun _ => false) false).DataRace fp cs :=
  ⟨_, _, _, mpNg_false_racy_at fp cs .sys 1 _ (0 : Fin 1) rfl⟩
example (fp : FenceProxy) (cs : CausalityShape) :
    (mpNg .sys 3 (fun j => j != 2) false).Racy fp cs (2 : Fin 8) (7 : Fin 8) :=
  (mpNg_false_racy_at fp cs .sys 3 _ (2 : Fin 3) rfl).2

example (O : SpaceObs (mpNgProg .sys 1)) (o : PTXOptions) (L : Launch) :
    (PTX95 (mpNgProg .sys 1) O o).Applies L :=
  mpNgProg_ptx95_applies .sys 1 O o L
example (O : SpaceObs (mpNgProg .cta 3)) (o : PTXOptions) (L : Launch) :
    (PTX95 (mpNgProg .cta 3) O o).Applies L :=
  mpNgProg_ptx95_applies .cta 3 O o L
example (o : PTXOptions) (N : NumRules) (L : Launch) :
    (⟨mpNg .sys 1 (fun _ => false) false, (mpNgProg_cands .sys 1 L _).2 ⟨_, false, rfl⟩⟩ :
        (ptxSpace (mpNgProg .sys 1) (obs _)).Exec L) ∈
        (Ax (PTX95 (mpNgProg .sys 1) (obs _) o) N).execs L ∧
      (Ax (PTX95 (mpNgProg .sys 1) (obs _) o) N).Race
        (⟨mpNg .sys 1 (fun _ => false) false, (mpNgProg_cands .sys 1 L _).2 ⟨_, false, rfl⟩⟩ :
          (ptxSpace (mpNgProg .sys 1) (obs _)).Exec L) ∧
      (mpNg .sys 1 (fun _ => false) false).ReadsBefore (3 : Fin 4) (0 : Fin 4) 0 :=
  have h := mpNg_false_stale_mem_ax o .sys 1 _ 0 rfl (obs _) N L fun _ h => h
  ⟨h.1, (PTX95.race_iff _).2 ⟨_, _, _, h.2.2.2.2.1, h.2.2.2.2.2⟩, h.2.2.2.1⟩
example (o : PTXOptions) (O : SpaceObs (mpNgProg .sys 3)) (hA : O.AdmitsReplayed) (N : NumRules)
    (L : Launch) :
    (⟨mpNg .sys 3 (fun j => j != 2) false, (mpNgProg_cands .sys 3 L _).2 ⟨_, false, rfl⟩⟩ :
        (ptxSpace (mpNgProg .sys 3) O).Exec L) ∈ (Hw (PTX95 (mpNgProg .sys 3) O o) N).execs L ∧
      (mpNg .sys 3 (fun j => j != 2) false).ReadsBefore (7 : Fin 8) (2 : Fin 8) 2 :=
  have h := mpNg_false_stale_mem_ax o .sys 3 _ 2 rfl O N L fun X h =>
    hA N X fun e => (h e).mono fun _ _ => Cand.PreservedRfDep.le
  ⟨h.2.1, h.2.2.2.1⟩

end MPNG

/-! ## The certificate obligations at `mpF`

The checks of the two certificates of GPUCoreTest/AMDContract.lean's no-stale theorems at `mpF`,
each stated alone: `genStaged`'s one-step witness and `mp3Staged`'s three-step witness. The no-stale
proposition at `mpF` itself is `mpF_noReadStale_amd`'s, which `mpF_noReadStale_amd3` and
`mpF_noReadStale_of_mpN` restate. -/

/-- **`genStaged`'s check passes on `mpF` at `AMD`**, at every launch: for the one pair (the weak
write 0, the weak read 3, the byte 0) its one step, a chain at the generic endpoint rule, is
happens-before under `AMD.hbMeaning`, derived from the candidate (`mpF_hb03`: program order, the
synchronization `mpF_sso`, program order). -/
theorem mpF_genStaged_check_amd (L : Launch) :
    genStaged.Check (AMD.hbMeaning (prog mpF) (obs _))
      (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L)
      (fun _ => ((0 : ℕ), (0 : Fin 4), (3 : Fin 4))) :=
  fun _ => .cons (b := (3 : Fin 4)) mpF_hb03 (.nil _)

/-- **`mp3Staged`'s check passes on `mpF` at `AMD`**, at every launch: for the one pair (the weak
write 0, the weak read 3, the byte 0) its three steps, each a chain at the generic endpoint rule,
are happens-before under `AMD.hbMeaning`: program order 0 to 1, the synchronization `mpF_sso` 1 to
2, program order 2 to 3. The witness is not one step (`mp3Staged_not_direct`). -/
theorem mpF_mp3Staged_check_amd (L : Launch) :
    mp3Staged.Check (AMD.hbMeaning (prog mpF) (obs _))
      (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L)
      (fun _ => ((0 : ℕ), (0 : Fin 4), (3 : Fin 4))) :=
  fun _ => .cons (b := (1 : Fin 4)) (.single (Or.inl (Or.inl ⟨rfl, rfl⟩)))
    (.cons (b := (2 : Fin 4)) (.single (Or.inr (Or.inl mpF_sso)))
      (.cons (b := (3 : Fin 4)) (.single (Or.inl (Or.inr ⟨rfl, rfl⟩))) (.nil _)))

/-- `mpF_noReadStale_amd`'s proposition through `amd_staged_noReadStale` with `mp3Staged`'s
three-step witness (`mpF_mp3Staged_check_amd`). -/
example (L : Launch) :
    ¬ (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L).1.ReadsBefore
      (3 : Fin 4) (0 : Fin 4) 0 :=
  amd_staged_noReadStale mp3Staged (AMD.hbMeaning (prog mpF) (obs _))
    (fun _ _ h => by simp [mp3Staged] at h)
    (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L) mpF_amd
    (fun _ => ((0 : ℕ), (0 : Fin 4), (3 : Fin 4))) (mpF_mp3Staged_check_amd L) ()

/-- `mpF_noReadStale_amd`'s proposition through `staged_noReadStale` with `genStaged`'s one-step
witness (`mpF_genStaged_check_amd`), the route of `mpF_noReadStale_amd`'s own proof. -/
example (L : Launch) :
    ¬ (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L).1.ReadsBefore
      (3 : Fin 4) (0 : Fin 4) 0 :=
  have : D1Laws (AMD (prog mpF) (obs _)) genStaged.order.endpoints := AMD.d1Laws _
  staged_noReadStale genStaged (AMD.hbMeaning (prog mpF) (obs _))
    (fun _ _ h => by simp [genStaged] at h) (fun _ => ⟨_, rfl⟩)
    (⟨mpF, rfl⟩ : (ptxSpace (prog mpF) (obs _)).Exec L) mpF_amd
    (fun _ => ((0 : ℕ), (0 : Fin 4), (3 : Fin 4))) (mpF_genStaged_check_amd L) ()

/-! ## Causality order at `PTX95` is not transitive -/

/-- No event of `seq3` (GPUCoreTest/PTX95.lean) is a read: its three events are writes. -/
theorem seq3_not_read (z : Fin 3) : ¬ (seq3.lab z).IsRead := by
  rintro (h | h) <;> exact Kind.noConfusion h

/-- **Causality order relates the pairs (0, 1) and (1, 2) of `seq3` and not (0, 2)**, under the
shape `rf|fr` and every fence proxy reading `fp`: the writes 0 (bytes 0-3) and 1 (bytes 2-5), and
1 and 2 (bytes 4-7), overlap and are in program order (`seq3_cause`); the writes 0 and 2 share no
byte, so no proxy-preserved base causality joins them, and no observation order or from-read
starts at the write 0, since `seq3` has no read, and the shape `rf|fr` has no coherence step. -/
theorem seq3_cause_pairs (fp : FenceProxy) :
    seq3.toCand.Cause fp .rfFr (0 : Fin 3) (1 : Fin 3) ∧
      seq3.toCand.Cause fp .rfFr (1 : Fin 3) (2 : Fin 3) ∧
      ¬ seq3.toCand.Cause fp .rfFr (0 : Fin 3) (2 : Fin 3) := by
  refine ⟨seq3_cause fp .rfFr (a := 0) (b := 1) (by decide)
      ⟨2, ⟨.inr (.inl rfl), by decide, by decide⟩, ⟨.inr (.inl rfl), by decide, by decide⟩⟩,
    seq3_cause fp .rfFr (a := 1) (b := 2) (by decide)
      ⟨4, ⟨.inr (.inl rfl), by decide, by decide⟩, ⟨.inr (.inl rfl), by decide, by decide⟩⟩, ?_⟩
  rintro (⟨-, ⟨ℓ, ⟨-, -, h0⟩, ⟨-, h2, -⟩⟩, -⟩ | ⟨z, hs | hs | hs, -⟩)
  · change ℓ < 2 * 0 + 4 at h0
    change 2 * 2 ≤ ℓ at h2
    omega
  · obtain ⟨c, -, -, ℓ, -, -, -, hr, -⟩ := Relation.TransGen.tail'_iff.1 hs
    exact seq3_not_read z hr
  · obtain ⟨-, ℓ, -, -, ⟨w', ⟨-, -, -, hr, -⟩, -⟩ | ⟨hr, -⟩⟩ := hs
    · exact seq3_not_read 0 hr
    · exact seq3_not_read 0 hr
  · obtain ⟨h, -⟩ := hs
    cases h

/-- **Causality order is not transitive at `PTX95`**: the negation of the transitivity law of
`Cand.Cause` at the candidate of `seq3`, under the shape `rf|fr` and every fence proxy reading
`fp`, with the witness `seq3_cause_pairs` (the writes 0, 1 and 2). So `staged_noReadStale`'s
one-step condition (`OrderCert.Direct`) cannot be dropped at `PTX95` by the transitivity of
causality order. The witness does not show the condition needed for a no-stale theorem about a
write and a read of one byte: its three events are writes (`seq3_not_read`) and its ends share no
byte. -/
theorem seq3_cause_not_trans (fp : FenceProxy) :
    ¬ ∀ a b c : seq3.toCand.E, seq3.toCand.Cause fp .rfFr a b →
      seq3.toCand.Cause fp .rfFr b c → seq3.toCand.Cause fp .rfFr a c :=
  fun ht => (seq3_cause_pairs fp).2.2 (ht _ _ _ (seq3_cause_pairs fp).1 (seq3_cause_pairs fp).2.1)

/-- **Every event of `seq3` is reached** (`Replay.Reached` at `Cand.PreservedRfBar`): the
interleaving is valid (`seq3_valid`) and has no barrier wait (`Interleaving.reached_of_noWait`). -/
theorem seq3_reached (e : seq3.toCand.E) : Replay.Reached seq3.toCand.PreservedRfBar e :=
  seq3.reached_of_noWait seq3_valid (fun _ h => Kind.noConfusion h) e

/-- **`PTX95`'s order relates the pairs (0, 1) and (1, 2) of `seq3` and not (0, 2)**, under the
shape `rf|fr` and every fence proxy reading `fp`: causality order among reached events
(`Cand.RCause`, `PTX95`'s order) is causality order at `seq3`, every event of which is reached
(`seq3_reached`, `Cand.rcause_iff_of_reached`), so `seq3_cause_pairs` carries over. -/
theorem seq3_rcause_pairs (fp : FenceProxy) :
    seq3.toCand.RCause fp .rfFr (0 : Fin 3) (1 : Fin 3) ∧
      seq3.toCand.RCause fp .rfFr (1 : Fin 3) (2 : Fin 3) ∧
      ¬ seq3.toCand.RCause fp .rfFr (0 : Fin 3) (2 : Fin 3) :=
  ⟨(Cand.rcause_iff_of_reached seq3_reached).2 (seq3_cause_pairs fp).1,
    (Cand.rcause_iff_of_reached seq3_reached).2 (seq3_cause_pairs fp).2.1,
    fun h => (seq3_cause_pairs fp).2.2 ((Cand.rcause_iff_of_reached seq3_reached).1 h)⟩

/-- **`PTX95`'s order is not transitive**: the negation of the transitivity law of `Cand.RCause` at
the candidate of `seq3`, under the shape `rf|fr` and every fence proxy reading `fp`, with the
witness `seq3_rcause_pairs`. It rules out a proof by the transitivity of the order only: the three
events are writes and the ends share no byte, so it is no stale read. -/
theorem seq3_rcause_not_trans (fp : FenceProxy) :
    ¬ ∀ a b c : seq3.toCand.E, seq3.toCand.RCause fp .rfFr a b →
      seq3.toCand.RCause fp .rfFr b c → seq3.toCand.RCause fp .rfFr a c :=
  fun ht => (seq3_rcause_pairs fp).2.2
    (ht _ _ _ (seq3_rcause_pairs fp).1 (seq3_rcause_pairs fp).2.1)

/-! Instances: `seq3_cause_not_trans` and `seq3_rcause_not_trans` under the generic and the
non-generic fence proxy readings. -/

example : ¬ ∀ a b c : seq3.toCand.E, seq3.toCand.Cause .generic .rfFr a b →
    seq3.toCand.Cause .generic .rfFr b c → seq3.toCand.Cause .generic .rfFr a c :=
  seq3_cause_not_trans .generic
example : ¬ ∀ a b c : seq3.toCand.E, seq3.toCand.Cause .notGeneric .rfFr a b →
    seq3.toCand.Cause .notGeneric .rfFr b c → seq3.toCand.Cause .notGeneric .rfFr a c :=
  seq3_cause_not_trans .notGeneric
example : ¬ ∀ a b c : seq3.toCand.E, seq3.toCand.RCause .generic .rfFr a b →
    seq3.toCand.RCause .generic .rfFr b c → seq3.toCand.RCause .generic .rfFr a c :=
  seq3_rcause_not_trans .generic
example : ¬ ∀ a b c : seq3.toCand.E, seq3.toCand.RCause .notGeneric .rfFr a b →
    seq3.toCand.RCause .notGeneric .rfFr b c → seq3.toCand.RCause .notGeneric .rfFr a c :=
  seq3_rcause_not_trans .notGeneric

end GPUCore.Tests.AMDContract
