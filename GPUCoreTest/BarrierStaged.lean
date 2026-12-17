module

public import GPUCoreTest.Portability

/-!
# Message passing behind a fenced CTA barrier, at `AMD` and `PTX95`

Tests of `AMD`'s barrier synchronization (`Cand.HsaBarSync`, AMDGPU-BAR-SW read through
R-AMD-BAR-PART) and of one law-parametric no-stale statement through both contracts.

* The family `barN n src`, for every `n` and payload sources `src`: thread 0 writes the bytes
  `0, …, n-1` weakly, then a release fence, then a barrier arrive; thread 1, of the same CTA,
  arrives at the same barrier and phase, waits, then an acquire fence, then reads the bytes
  `0, …, n-1` weakly, the byte `i` from the write `i` when `src i` and from the initial value
  otherwise. Thread 1 arrives before it waits (`bar.sync`), so no thread holds the wait at `PTX95`
  (`Cand.BarHold`) and every event is reached (`barN_reached`).
* The certificate `barStaged n` has one `edge barPhase` step per byte. `barN_noReadStale` is the
  law-parametric statement: for every contract over `ptxSpace` whose `noReadStale` has the shared
  meaning (`StaleSound`), with D1's laws and `edge barPhase`, and every meaning of steps, a
  consistent member on which the check passes has no stale payload read (`staged_noReadStale`).
  The check passes on every member through `AMD.hbMeaning` (the fences and the barrier give
  happens-before, `barN_hb`) and through `PTX95.stepMeaning … o` for every option
  (`barStaged_check_ptx95`: a base causality path across the barrier between two generic events of
  the byte). `AMD` has D1's laws (`AMD.d1Laws`); `PTX95` has them for `barNProg n`
  (`barNProg_ptx95_ordAcyclic`: on a member that satisfies the causality axiom causality order
  increases the index of the event, `barN_cause_lt`). So a member consistent with `AMD`'s clauses,
  or with `PTX95`'s, has no stale payload read (`barN_noReadStale_amd`, `barN_noReadStale_ptx95`),
  and a member with a payload read of the initial value is refused by both (`barN_stale_not_amd`,
  `barN_stale_not_ptx95`). `barMp`, the member with one byte read from the initial value, is the
  one-byte instance; the instances at two and three bytes are the `example`s after
  `barN_stale_not_ptx95`. This is one family, not every program.
* The fresh members, for every `n`: with every payload read from its producer write
  (`src i` for every `i < n`), `barN n src` is consistent with `AMD`'s clauses (`barN_amd`) and
  with `PTX95`'s under every option (`barN_ptx95`, from `barN_allowed`), and no member of the
  family has a race of `AMD` (`barN_no_race`: the fenced barrier orders each store before its
  load), so `AMD` defines the program `barNProg n` at every launch (`barNProg_wellDefined`). The
  `example` after `barNProg_wellDefined` is the one-byte instance.
* The negative control `barMpNoFence`, one candidate: `barMp` without its two fences. `AMD`'s
  clauses admit it with its stale load (`barMpNoFence_amd_stale`): barriers only synchronize
  execution, and with no fence there is no barrier synchronization (`barMpNoFence_noBarSync`).
  `PTX95`, whose barrier arrive and wait synchronize memory, refuses it under every option
  (`barMpNoFence_not_ptx95`, through the meaning of its `edge barPhase` step). The difference is
  in `AMD`'s raw clauses only: the store and the load race at `AMD` (`barMpNoFence_race`), so `AMD`
  leaves its singleton program undefined (`barMpNoFence_not_wellDefined`) and the two contracts
  differ on no defined execution of it.
* `mpNf_staged_amd` at a second observations, moved here from GPUCoreTest/Portability.lean with
  its type stated.
-/

@[expose] public section

namespace GPUCore.Tests.BarrierStaged

open PTX GPUCore.Tests.SCContract GPUCore.Tests.PTX95 GPUCore.Tests.Staged
  GPUCore.Tests.AMDContract

/-! ## Message passing with `n` producer bytes behind a fenced CTA barrier -/

section BarN

/-- The kind of the event `i` of `barN n src`: the writes `0, …, n-1`, the fences `n` and `n + 4`,
the arrives `n + 1` and `n + 2`, the wait `n + 3`, and the reads after it. -/
def barKind (n i : ℕ) : Kind :=
  if i < n then .write else if i = n ∨ i = n + 4 then .fence
  else if i = n + 1 ∨ i = n + 2 then .barArrive else if i = n + 3 then .barWait else .read

/-- The semantics of the event `i` of `barN n src`: the fence `n` releases, the fence `n + 4`
acquires, every other event is weak. -/
def barSem (n i : ℕ) : Sem := if i = n then .release else if i = n + 4 then .acquire else .weak

/-- The thread of the event `i` of `barN n src`: 0 for the events `0, …, n + 1`, 1 for the rest;
both threads are of the CTA 0. -/
def barThread (n i : ℕ) : ℕ := if i ≤ n + 1 then 0 else 1

/-- The one-byte address of the event `i` of `barN n src`: the write `i < n` accesses the byte `i`,
the read `i ≥ n + 5` the byte `i - (n + 5)`; the fences and barrier events carry the address `n`,
which no memory access of theirs reads. -/
def barAddr (n i : ℕ) : ℕ := if i < n then i else if n + 5 ≤ i then i - (n + 5) else n

/-- **Message passing with `n` producer bytes behind a fenced CTA barrier, with the payload sources
`src`**: `2 n + 5` events of the CTA 0 at CTA scope; thread 0's writes `0, …, n-1`, release fence
`n` and arrive `n + 1` in program order; thread 1's arrive `n + 2`, wait `n + 3`, acquire fence
`n + 4` and reads `n + 5, …, 2 n + 4` in program order; one barrier and phase; the read
`i + (n + 5)` reads the byte `i` from the write `i` when `src i` and from no write (the initial
value) otherwise; no coherence (each byte has one write). -/
abbrev barN (n : ℕ) (src : ℕ → Bool) : Cand where
  E := Fin (2 * n + 5)
  lab i := mlab (barKind n i.val) (barSem n i.val) .cta (barThread n i.val) 0 (barAddr n i.val)
  po a b := a.val < b.val ∧ (b.val ≤ n + 1 ∨ n + 2 ≤ a.val)
  rf w r ℓ := cond (src w.val) (w.val < n ∧ r.val = w.val + (n + 5) ∧ ℓ = w.val) False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **The program of the family**: at every launch it supplies every member `barN n src`, one for
each choice `src` of the payload sources. -/
def barNProg (n : ℕ) : Prog := ⟨fun _ X => ∃ src, X = barN n src⟩

/-- **`barMp`**: the member with one byte, read from the initial value. Thread 0 stores the byte 0,
then a release fence, then an arrive; thread 1, of the same CTA, arrives, waits, then an acquire
fence, then loads the byte 0. -/
abbrev barMp : Cand := barN 1 fun _ => false

variable {n : ℕ} {src : ℕ → Bool}

/-- The reads-from of `barN n src`: the edge from the write `i < n` to the read `i + (n + 5)` of
the byte `i` when `src i`. -/
theorem barN_rf {w r : (barN n src).E} {ℓ : ℕ} :
    (barN n src).rf w r ℓ ↔ src w.val = true ∧ w.val < n ∧ r.val = w.val + (n + 5) ∧ ℓ = w.val := by
  show cond (src w.val) _ False ↔ _
  cases src w.val <;> simp

/-- The arrives of `barN n src` are the events `n + 1` and `n + 2`. -/
theorem barKind_arrive {i : ℕ} (h : barKind n i = .barArrive) : i = n + 1 ∨ i = n + 2 := by
  unfold barKind at h; split_ifs at h; omega

/-- The wait of `barN n src` is the event `n + 3`. -/
theorem barKind_wait {i : ℕ} (h : barKind n i = .barWait) : i = n + 3 := by
  unfold barKind at h; split_ifs at h; omega

/-- The arrive `n + 1` of thread 0 and the wait `n + 3` of thread 1 synchronize at `PTX95`
(`Cand.BarSW`): one barrier, phase and CTA. -/
theorem barN_barSW :
    (barN n src).BarSW (⟨n + 1, by omega⟩ : Fin (2 * n + 5)) ⟨n + 3, by omega⟩ :=
  ⟨show barKind n (n + 1) = .barArrive by unfold barKind; split_ifs <;> first | rfl | omega,
    show barKind n (n + 3) = .barWait by unfold barKind; split_ifs <;> first | rfl | omega,
    rfl, rfl, ⟨⟨rfl, rfl⟩, rfl⟩⟩

/-- **The barrier synchronization of `barN n src` at `AMD`** (`Cand.HsaBarSync`), for every `n`
and sources: the release fence `n` is followed in program order by the arrive `n + 1`, which
synchronizes with the wait `n + 3` (`barN_barSW`; the wait is not before the arrive in program
order, so `Cand.HsaBarPart`), followed in program order by the acquire fence
`n + 4`; the two fences have CTA scope in one CTA, so inclusive scopes. -/
theorem barN_sync :
    (barN n src).HsaBarSync (⟨n, by omega⟩ : Fin (2 * n + 5)) ⟨n + 4, by omega⟩ :=
  ⟨show barKind n n = .fence by unfold barKind; split_ifs <;> first | rfl | omega,
    Or.inl (show barSem n n = .release by simp [barSem]),
    show barKind n (n + 4) = .fence by unfold barKind; split_ifs <;> first | rfl | omega,
    Or.inl (show barSem n (n + 4) = .acquire by simp [barSem]),
    ⟨⟨⟨rfl, rfl⟩, rfl⟩, ⟨⟨rfl, rfl⟩, rfl⟩⟩, ⟨n + 1, by omega⟩, ⟨n + 3, by omega⟩,
    ⟨show n < n + 1 by omega, Or.inl (show n + 1 ≤ n + 1 by omega)⟩, barN_barSW.1,
    .single ⟨Or.inl barN_barSW.1, Or.inr barN_barSW.2.1,
      Or.inr ⟨barN_barSW, fun h => absurd h.1 (show ¬ n + 3 < n + 1 by omega)⟩⟩, barN_barSW.2.1,
    ⟨show n + 3 < n + 4 by omega, Or.inr (show n + 2 ≤ n + 3 by omega)⟩⟩

/-- **The write `i` happens before the read `i + (n + 5)`**, for every `n`, sources and `i < n`:
program order to the release fence, the barrier synchronization (`barN_sync`), and program order
from the acquire fence. -/
theorem barN_hb (i : Fin n) :
    (barN n src).HsaHB (⟨i.val, by omega⟩ : Fin (2 * n + 5)) ⟨i.val + (n + 5), by omega⟩ :=
  .tail (.tail (.single (Or.inl ⟨show i.val < n from i.isLt, Or.inl (show n ≤ n + 1 by omega)⟩))
    (Or.inr (Or.inr barN_sync)))
    (Or.inl ⟨show n + 4 < i.val + (n + 5) by omega, Or.inr (show n + 2 ≤ n + 4 by omega)⟩)

/-- The write `i < n` of `barN n src` writes the byte `i`. -/
theorem barN_write (i : Fin n) :
    ((barN n src).lab ⟨i.val, by omega⟩).IsWrite ∧
      ((barN n src).lab ⟨i.val, by omega⟩).Byte i.val := by
  have hw : barKind n i.val = .write := by simp [barKind, i.isLt]
  have ha : barAddr n i.val = i.val := by simp [barAddr, i.isLt]
  refine ⟨Or.inl hw, Or.inr (Or.inl hw), ?_, ?_⟩
  · show barAddr n i.val ≤ i.val; omega
  · show i.val < barAddr n i.val + 1; omega

/-- The read `i + (n + 5)` of `barN n src` reads the byte `i`. -/
theorem barN_read (i : Fin n) :
    ((barN n src).lab ⟨i.val + (n + 5), by omega⟩).IsRead ∧
      ((barN n src).lab ⟨i.val + (n + 5), by omega⟩).Byte i.val := by
  have hr : barKind n (i.val + (n + 5)) = .read := by
    unfold barKind; split_ifs <;> first | rfl | omega
  have ha : barAddr n (i.val + (n + 5)) = i.val := by
    unfold barAddr; split_ifs <;> omega
  refine ⟨Or.inl hr, Or.inl (Or.inl hr), ?_, ?_⟩
  · show barAddr n (i.val + (n + 5)) ≤ i.val; omega
  · show i.val < barAddr n (i.val + (n + 5)) + 1; omega

/-- **A payload read of the initial value is stale**, for every `n`, sources and `i < n` with
`src i` false: the read `i + (n + 5)` reads the byte `i` from before the write `i`. -/
theorem barN_readsBefore (i : Fin n) (hs : src i.val = false) :
    (barN n src).ReadsBefore (⟨i.val + (n + 5), by omega⟩ : Fin (2 * n + 5)) ⟨i.val, by omega⟩
      i.val :=
  ⟨(barN_write i).1, (barN_write i).2, Or.inr ⟨(barN_read i).1, (barN_read i).2, fun w h => by
    obtain ⟨h1, -, h2, -⟩ := barN_rf.1 h
    have e : w.val = i.val := by
      have h2' : i.val + (n + 5) = w.val + (n + 5) := h2
      omega
    rw [e, hs] at h1
    exact Bool.false_ne_true h1⟩⟩

/-- **The barrier waits of `barN n src` increase the index of the event** (for every `n`, sources
and edge of `Cand.BarNeeds`): the wait `n + 3` waits for the arrives `n + 1` and `n + 2` only, and
no thread holds it (`Cand.BarHold`: both threads arrive). -/
theorem barN_needs_lt {a b : (barN n src).E} (h : (barN n src).BarNeeds a b) : a.val < b.val := by
  rcases h with h | ⟨-, x, -, hun, -⟩
  · have ha := barKind_arrive (n := n) h.1
    have hb := barKind_wait (n := n) h.2.1
    show a.val < b.val
    omega
  · exfalso
    by_cases hx : x.val ≤ n + 1
    · refine hun ⟨⟨n + 1, by omega⟩, barN_barSW.1, ?_, rfl, rfl⟩
      show ((0 : ℕ), (0 : ℕ), (0 : ℕ), barThread n (n + 1)) =
        ((0 : ℕ), (0 : ℕ), (0 : ℕ), barThread n x.val)
      unfold barThread; split_ifs <;> first | rfl | omega
    · refine hun ⟨⟨n + 2, by omega⟩,
        show barKind n (n + 2) = .barArrive by unfold barKind; split_ifs <;> first | rfl | omega,
        ?_, rfl, rfl⟩
      show ((0 : ℕ), (0 : ℕ), (0 : ℕ), barThread n (n + 2)) =
        ((0 : ℕ), (0 : ℕ), (0 : ℕ), barThread n x.val)
      unfold barThread; split_ifs <;> first | rfl | omega

/-- **Every event of `barN n src` is reached** (`Replay.Reached` at `Cand.PreservedRfBar`), for
every `n`, sources and event: program order, reads-from and the barrier waits (`barN_needs_lt`)
increase the event's index, so `Cand.reached_of_order` applies at the index. -/
theorem barN_reached (e : (barN n src).E) : Replay.Reached (barN n src).PreservedRfBar e :=
  (barN n src).reached_of_order (fun e => e.val) (fun _ _ h => h.1)
    (fun w r ℓ h => by obtain ⟨-, h1, h2, -⟩ := barN_rf.1 h; omega) (fun _ _ => barN_needs_lt)
    (fun _ _ h => h.elim False.elim False.elim) (fun _ => Set.toFinite _) e

/-- The writes of `barN n src` are exactly the events `i < n`. -/
theorem barN_isWrite (i : (barN n src).E) : ((barN n src).lab i).IsWrite ↔ i.val < n := by
  show barKind n i.val = .write ∨ barKind n i.val = .rmw ↔ _
  unfold barKind; split_ifs <;> simp <;> omega

/-- The reads of `barN n src` are exactly the events `i ≥ n + 5`. -/
theorem barN_isRead (i : (barN n src).E) : ((barN n src).lab i).IsRead ↔ n + 5 ≤ i.val := by
  show barKind n i.val = .read ∨ barKind n i.val = .rmw ↔ _
  unfold barKind; split_ifs <;> simp <;> omega

/-- The event `i` of `barN n src` accesses the byte `ℓ` exactly when it is a write or a read and
its address is `ℓ`. -/
theorem barN_byte (i : (barN n src).E) (ℓ : ℕ) :
    ((barN n src).lab i).Byte ℓ ↔ (i.val < n ∨ n + 5 ≤ i.val) ∧ barAddr n i.val = ℓ := by
  have hm : ((barN n src).lab i).IsMem ↔ i.val < n ∨ n + 5 ≤ i.val := by
    unfold Label.IsMem; rw [barN_isRead, barN_isWrite]; exact Or.comm
  show _ ∧ barAddr n i.val ≤ ℓ ∧ ℓ < barAddr n i.val + 1 ↔ _
  rw [hm]
  constructor
  · rintro ⟨h, h1, h2⟩; exact ⟨h, by omega⟩
  · rintro ⟨h, rfl⟩; exact ⟨h, le_refl _, Nat.lt_succ_self _⟩

/-- **The rank of observation order of `barN n src`**, for every `n`, sources and fence proxy
reading `fp`: observation order increases the index of the event, since its reads-from edges do. -/
theorem barN_obsOrd_lt {fp : FenceProxy} {w r : (barN n src).E}
    (h : (barN n src).ObsOrd fp w r) : w.val < r.val := by
  unfold Cand.ObsOrd at h
  induction h with
  | single h =>
    obtain ⟨-, ℓ, h⟩ := h
    obtain ⟨-, -, h2, -⟩ := barN_rf.1 h
    omega
  | tail _ h ih =>
    obtain ⟨-, ℓ, h⟩ := h
    obtain ⟨-, -, h2, -⟩ := barN_rf.1 h
    omega

/-- **The rank of base causality of `barN n src`**, for every `n`, sources and fence proxy reading
`fp`: base causality increases the index of the event. Program order does; the Fence-SC order is
empty; a barrier synchronization goes from an arrive `n + 1` or `n + 2` to the wait `n + 3`; and a
synchronizes-with edge of a release pattern goes from an event at or before its write, along
observation order (`barN_obsOrd_lt`), to an event at or after the read of an acquire pattern. -/
theorem barN_base_lt {fp : FenceProxy} {a b : (barN n src).E}
    (h : (barN n src).Base fp a b) : a.val < b.val := by
  have step : ∀ {a b : (barN n src).E},
      ((barN n src).po a b ∨ (barN n src).SW fp a b) → a.val < b.val := by
    rintro a b (h | ⟨-, -, h⟩ | h | ⟨w, r, ⟨-, -, -, hw⟩, ⟨-, -, -, hr⟩, ho, -⟩)
    · exact h.1
    · exact h.elim
    · have := barKind_arrive (n := n) h.1
      have := barKind_wait (n := n) h.2.1
      show a.val < b.val
      omega
    · have h1 : a.val ≤ w.val := by
        rcases hw with rfl | ⟨hp, -⟩
        exacts [le_refl _, le_of_lt hp.1]
      have h2 : r.val ≤ b.val := by
        rcases hr with rfl | ⟨hp, -⟩
        exacts [le_refl _, le_of_lt hp.1]
      have := barN_obsOrd_lt ho
      omega
  unfold Cand.Base at h
  induction h with
  | single h => exact step h
  | tail _ h ih => exact lt_trans ih (step h)

/-- **The rank of causality order of `barN n src`**, for every `n`, sources, fence proxy reading
`fp` and shape `cs`, when the member satisfies the second clause of `Cand.CausalityAx fp cs`:
causality order increases the index of the event. Proxy-preserved base causality and observation
order do (`barN_base_lt`, `barN_obsOrd_lt`) and coherence is empty; a from-reads step goes from a
payload read of the initial value to the write of its byte, and a proxy-preserved base causality
path from that write ends at an event of its byte after it, so at that read, which the clause
forbids. -/
theorem barN_cause_lt {fp : FenceProxy} {cs : CausalityShape}
    (hc : ∀ w r ℓ, (barN n src).Cause fp cs w r → ¬ (barN n src).ReadsBefore r w ℓ)
    {a b : (barN n src).E} (h : (barN n src).Cause fp cs a b) : a.val < b.val := by
  rcases h with h | ⟨z, hs, h⟩
  · exact barN_base_lt h.1
  have hzb := barN_base_lt h.1
  rcases hs with hs | ⟨-, ℓ, hs⟩ | ⟨-, hs⟩
  · exact lt_trans (barN_obsOrd_lt hs) hzb
  · have hrb := hs
    obtain ⟨hzw, hzℓ, ⟨_, _, hco⟩ | ⟨har, haℓ, -⟩⟩ := hs
    · exact hco.elim
    obtain ⟨ℓ', hzℓ', hbℓ'⟩ := h.2.1
    have ez := (barN_byte z ℓ).1 hzℓ
    have ez' := (barN_byte z ℓ').1 hzℓ'
    have eb := (barN_byte b ℓ').1 hbℓ'
    have ea := (barN_byte a ℓ).1 haℓ
    have hz := (barN_isWrite z).1 hzw
    have ha := (barN_isRead a).1 har
    have e : b = a := Fin.ext (by
      unfold barAddr at ez ez' eb ea
      split_ifs at ez ez' eb ea <;> omega)
    rw [e] at h
    exact absurd hrb (hc z a ℓ (.inl h))
  · exact hs.elim

/-- **`PTX95` provides `ordAcyclic` for the program of the family**, for every `n`, observations
`O` and option `o`: every candidate of `barNProg n` is a member `barN n src`, and on a consistent
one causality order increases the index of the event (`barN_cause_lt`, from the causality axiom),
so it has no cycle. By `PTX95.d1Laws_iff` it gives D1's laws of `PTX95 (barNProg n) O o` at every
set of endpoint rules. -/
theorem barNProg_ptx95_ordAcyclic (n : ℕ) (O : SpaceObs (barNProg n)) (o : PTXOptions) :
    Provides (PTX95 (barNProg n) O o) .ordAcyclic := by
  refine ⟨fun {L} X hX => ?_⟩
  obtain ⟨Y, src, rfl⟩ := X
  have hA : (barN n src).Allowed o := hX
  show ∀ a, ¬ Relation.TransGen ((barN n src).Cause o.fenceProxy o.causality) a a
  intro a h
  have lt : ∀ {x y : (barN n src).E},
      Relation.TransGen ((barN n src).Cause o.fenceProxy o.causality) x y → x.val < y.val := by
    intro x y h
    induction h with
    | single h => exact barN_cause_lt hA.2.2.2.2.2.2.1.2 h
    | tail _ h ih => exact lt_trans ih (barN_cause_lt hA.2.2.2.2.2.2.1.2 h)
  exact lt_irrefl _ (lt h)

/-- **The barrier certificate of `barN n src`**: for each byte `j < n`, one `edge barPhase` step
from the write `j` to the read `j + (n + 5)`. -/
def barStaged (n : ℕ) : StagedCert PTXVocab (Fin n) :=
  ⟨⟨fun _ => [.edge .barPhase], fun _ => List.cons_ne_nil _ _⟩⟩

/-- The ends of `barStaged n`'s pairs on `barN n src`: the byte `j`, the write `j` and the read
`j + (n + 5)`. -/
def barEnds (n : ℕ) (j : Fin n) : ℕ × Fin (2 * n + 5) × Fin (2 * n + 5) :=
  (j.val, ⟨j.val, by omega⟩, ⟨j.val + (n + 5), by omega⟩)

/-- **The no-stale theorem of the family, for every contract**: for every contract `C` over
`ptxSpace P O` whose `noReadStale` has the shared meaning, with D1's laws at `barStaged n`'s
endpoint rules and the law `edge barPhase`, every meaning of steps `M`, `n`, sources `src` and
program `P` that supplies `barN n src` at the launch `L`, when the member is consistent under `C`
and `barStaged n`'s check passes on it through `M`, the read `i + (n + 5)` does not read the byte
`i` from before the write `i`, for every `i < n` (`staged_noReadStale`). -/
theorem barN_noReadStale {P : Prog} {O : SpaceObs P} {C : Contract (ptxSpace P O) PTXVocab}
    (n : ℕ) [StaleSound C] [D1Laws C (barStaged n).order.endpoints]
    [hb : Provides C (.edge .barPhase)] (M : StepMeaning C) {L : Launch} (src : ℕ → Bool)
    (hP : P.cands L (barN n src))
    (hX : C.Consistent (⟨barN n src, hP⟩ : (ptxSpace P O).Exec L))
    (ho : (barStaged n).Check M (⟨barN n src, hP⟩ : (ptxSpace P O).Exec L) (barEnds n))
    (i : Fin n) :
    ¬ (barN n src).ReadsBefore (⟨i.val + (n + 5), by omega⟩ : Fin (2 * n + 5)) ⟨i.val, by omega⟩
      i.val :=
  staged_noReadStale (barStaged n) M
    (fun _ k hk => by simp [barStaged] at hk; subst hk; exact hb)
    (fun _ => ⟨_, rfl⟩) _ hX (barEnds n) ho i

/-- **`barStaged n`'s check passes at `AMD` on every member**, for every `n`, sources, program `P`
that supplies `barN n src` at the launch `L` and observations `O`. It takes the endpoint
happens-before as given: `AMD.hbMeaning` reads every step, `edge barPhase` included, as
happens-before between its two ends, so the check of the one step of each pair is the proof
`barN_hb` that the write happens before the read, proved outside the certificate (program order,
the barrier synchronization `barN_sync` and program order). Nothing here derives that edge from
the certificate's step; the step names the law, and `barN_hb` is the edge. -/
theorem barStaged_check_amd {P : Prog} {O : SpaceObs P} {L : Launch} (n : ℕ) (src : ℕ → Bool)
    (hP : P.cands L (barN n src)) :
    (barStaged n).Check (AMD.hbMeaning P O) (⟨barN n src, hP⟩ : (ptxSpace P O).Exec L)
      (barEnds n) :=
  fun j => .cons (barN_hb j) (.nil _)

/-- **`barStaged n`'s check passes at `PTX95` on every member, under every option `o`**, for every
`n`, sources, program `P` that supplies `barN n src` at the launch `L` and observations `O`: both
ends of each pair are reached (`barN_reached`), a base causality path of the candidate restricted
to its reached events crosses the barrier (`Cand.AcrossBar`: program order to the arrive `n + 1`,
its synchronization with the wait `n + 3`, `barN_barSW`, and program order to the read), and the
write and the read are generic events of the byte `j` through one view. -/
theorem barStaged_check_ptx95 {P : Prog} {O : SpaceObs P} {L : Launch} (o : PTXOptions) (n : ℕ)
    (src : ℕ → Bool) (hP : P.cands L (barN n src)) :
    (barStaged n).Check (PTX95.stepMeaning P O o) (⟨barN n src, hP⟩ : (ptxSpace P O).Exec L)
      (barEnds n) :=
  fun j => .cons (b := (⟨j.val + (n + 5), by omega⟩ : Fin (2 * n + 5)))
    ⟨barN_reached (src := src) _, barN_reached (src := src) _,
      ⟨⟨n + 1, by omega⟩, ⟨n + 3, by omega⟩, barN_barSW (src := src),
        Or.inr (.single (.inl ⟨barN_reached (src := src) _, barN_reached (src := src) _,
          show j.val < n + 1 by omega, Or.inl (show n + 1 ≤ n + 1 by omega)⟩)),
        Or.inr (.single (.inl ⟨barN_reached (src := src) _, barN_reached (src := src) _,
          show n + 3 < j.val + (n + 5) by omega, Or.inr (show n + 2 ≤ n + 3 by omega)⟩))⟩,
      .generic, ⟨j.val, (barN_write (src := src) j).2, (barN_read (src := src) j).2⟩, rfl,
      Label.actsIn_generic _ _ (Or.inr (barN_write (src := src) j).1) (.inl rfl),
      Label.actsIn_generic _ _ (Or.inl (barN_read (src := src) j).1) (.inl rfl)⟩ (.nil _)

/-- A launch of one CTA of one thread at the device 0, for the theorems below whose conclusions
mention no launch. -/
def barL : Launch :=
  { device := 0, grid := Dim3.one, block := Dim3.one, cooperative := false, domain := 0,
    partition := .device, resources := ⟨0, 0, 0⟩, wave := 32, amd := none, stream := 0,
    deps := [] }

/-- **`barN_noReadStale` at `AMD`, for every `n`**: for every sources `src`, a member consistent
with `AMD`'s clauses has no stale payload read: the read `i + (n + 5)` does not read the byte `i`
from before the write `i`, for every `i < n` (`AMD.d1Laws`, `barStaged_check_amd`, at
`barNProg n`, `obs` and `barL`; `AMD`'s consistency reads the candidate only). -/
theorem barN_noReadStale_amd (n : ℕ) (src : ℕ → Bool) (hX : (barN n src).AMDConsistent)
    (i : Fin n) :
    ¬ (barN n src).ReadsBefore (⟨i.val + (n + 5), by omega⟩ : Fin (2 * n + 5)) ⟨i.val, by omega⟩
      i.val :=
  have : D1Laws (AMD (barNProg n) (obs _)) (barStaged n).order.endpoints := AMD.d1Laws _
  barN_noReadStale (O := obs (barNProg n)) (L := barL) n (AMD.hbMeaning _ _) src ⟨src, rfl⟩ hX
    (barStaged_check_amd n src _) i

/-- **`barN_noReadStale` at `PTX95`, for every option `o` and every `n`**: for every observations
`O`, launch `L` and sources `src`, a member consistent with the clauses of `PTX95 (barNProg n) O o`
has no stale payload read (`barNProg_ptx95_ordAcyclic` with `PTX95.d1Laws_iff`,
`barStaged_check_ptx95`). -/
theorem barN_noReadStale_ptx95 (n : ℕ) (O : SpaceObs (barNProg n)) (o : PTXOptions) {L : Launch}
    (src : ℕ → Bool)
    (hX : (PTX95 (barNProg n) O o).Consistent
      (⟨barN n src, ⟨src, rfl⟩⟩ : (ptxSpace (barNProg n) O).Exec L)) (i : Fin n) :
    ¬ (barN n src).ReadsBefore (⟨i.val + (n + 5), by omega⟩ : Fin (2 * n + 5)) ⟨i.val, by omega⟩
      i.val :=
  have : D1Laws (PTX95 (barNProg n) O o) (barStaged n).order.endpoints :=
    (PTX95.d1Laws_iff _).2 (barNProg_ptx95_ordAcyclic n O o)
  barN_noReadStale n (PTX95.stepMeaning _ O o) src ⟨src, rfl⟩ hX
    (barStaged_check_ptx95 o n src _) i

/-- **`AMD` refuses every member with a payload read of the initial value**, for every `n`, sources
`src` and `i < n` with `src i` false: such a member reads the byte `i` from before the write `i`
(`barN_readsBefore`), which `barN_noReadStale_amd` excludes on a consistent member. -/
theorem barN_stale_not_amd (n : ℕ) (src : ℕ → Bool) (i : Fin n) (hs : src i.val = false) :
    ¬ (barN n src).AMDConsistent := fun hX =>
  barN_noReadStale_amd n src hX i (barN_readsBefore i hs)

/-- **`PTX95` refuses every member with a payload read of the initial value**, for every option
`o`, `n`, sources `src` with `src i` false for an `i < n`, observations `O` and launch `L`
(`barN_readsBefore`, `barN_noReadStale_ptx95`). -/
theorem barN_stale_not_ptx95 (o : PTXOptions) (n : ℕ) (src : ℕ → Bool) (i : Fin n)
    (hs : src i.val = false) (O : SpaceObs (barNProg n)) (L : Launch) :
    ¬ (PTX95 (barNProg n) O o).Consistent
      (⟨barN n src, ⟨src, rfl⟩⟩ : (ptxSpace (barNProg n) O).Exec L) := fun hX =>
  barN_noReadStale_ptx95 n O o src hX i (barN_readsBefore i hs)

/-- `barMp`'s stale load is refused at `AMD`: `barN_stale_not_amd` at one byte. -/
example : ¬ barMp.AMDConsistent := barN_stale_not_amd 1 _ 0 rfl

/-- `barN_stale_not_amd` at two bytes, the second read from the initial value. -/
example : ¬ (barN 2 fun i => decide (i = 0)).AMDConsistent := barN_stale_not_amd 2 _ 1 rfl

/-- `barMp`'s stale load is refused at `PTX95`, under every option: `barN_stale_not_ptx95` at one
byte. -/
example (o : PTXOptions) (O : SpaceObs (barNProg 1)) (L : Launch) :
    ¬ (PTX95 (barNProg 1) O o).Consistent
      (⟨barMp, ⟨_, rfl⟩⟩ : (ptxSpace (barNProg 1) O).Exec L) :=
  barN_stale_not_ptx95 o 1 _ 0 rfl O L

/-- `barN_stale_not_ptx95` at two bytes, the second read from the initial value. -/
example (o : PTXOptions) (O : SpaceObs (barNProg 2)) (L : Launch) :
    ¬ (PTX95 (barNProg 2) O o).Consistent
      (⟨barN 2 fun i => decide (i = 0), ⟨_, rfl⟩⟩ : (ptxSpace (barNProg 2) O).Exec L) :=
  barN_stale_not_ptx95 o 2 _ 1 rfl O L

/-- `barN_noReadStale_amd` and `barN_noReadStale_ptx95` at three bytes, every payload read free. -/
example (src : ℕ → Bool) (O : SpaceObs (barNProg 3)) (o : PTXOptions) (L : Launch) (i : Fin 3) :
    ((barN 3 src).AMDConsistent →
      ¬ (barN 3 src).ReadsBefore (⟨i.val + 8, by omega⟩ : Fin 11) ⟨i.val, by omega⟩ i.val) ∧
    ((PTX95 (barNProg 3) O o).Consistent
        (⟨barN 3 src, ⟨src, rfl⟩⟩ : (ptxSpace (barNProg 3) O).Exec L) →
      ¬ (barN 3 src).ReadsBefore (⟨i.val + 8, by omega⟩ : Fin 11) ⟨i.val, by omega⟩ i.val) :=
  ⟨fun hX => barN_noReadStale_amd 3 src hX i,
    fun hX => barN_noReadStale_ptx95 3 O o src hX i⟩

/-! ### The fresh members: every payload read from its producer write -/

/-- **`barN n src` is well formed**, for every `n` and sources `src`: each reads-from edge joins
the write `i < n` to the read `i + (n + 5)` of the byte `i`, a read reads from one write, there is
no coherence or SC order, and program order is a strict order that relates exactly the distinct
events of one thread (`0, …, n + 1` and `n + 2, …, 2 n + 4`). -/
theorem barN_wf : (barN n src).WellFormed :=
  wf_of
    (fun w r ℓ h => by
      obtain ⟨-, h1, h2, rfl⟩ := barN_rf.1 h
      refine ⟨(barN_isWrite w).2 h1, (barN_isRead r).2 (by omega),
        (barN_byte w _).2 ⟨Or.inl h1, ?_⟩, (barN_byte r _).2 ⟨Or.inr (by omega), ?_⟩⟩ <;>
        unfold barAddr <;> split_ifs <;> omega)
    (fun w w' r ℓ h h' => by
      obtain ⟨-, -, h1, -⟩ := barN_rf.1 h
      obtain ⟨-, -, h2, -⟩ := barN_rf.1 h'
      exact Fin.ext (by omega))
    (fun _ _ h => h.elim) (fun _ _ h => h)
    (by
      rintro a b ⟨hab, h⟩
      show ((0 : ℕ), (0 : ℕ), (0 : ℕ), barThread n a.val) =
        ((0 : ℕ), (0 : ℕ), (0 : ℕ), barThread n b.val)
      unfold barThread; split_ifs <;> first | rfl | omega)
    (fun a h => lt_irrefl _ h.1)
    (by rintro a b c ⟨h1, h2⟩ ⟨h3, h4⟩; exact ⟨lt_trans h1 h3, by omega⟩)
    (by
      intro a b h
      have e : barThread n a.val = barThread n b.val :=
        congrArg (fun p : ℕ × ℕ × ℕ × ℕ => p.2.2.2) h
      unfold barThread at e
      rcases lt_trichotomy a.val b.val with h' | h' | h'
      · exact Or.inr (Or.inl ⟨h', by split_ifs at e <;> omega⟩)
      · exact Or.inl (Fin.ext h')
      · exact Or.inr (Or.inr ⟨h', by split_ifs at e <;> omega⟩))

/-- **The rank of `barN n src`'s happens-before**, for every `n` and sources: it increases the
index of the event. Program order and reads-from do (a scoped synchronization is a reads-from
edge here, as coherence is empty), and a barrier synchronization goes from an event before an
arrive (`n + 1` or `n + 2`, `barKind_arrive`) to an event after the wait `n + 3`
(`barKind_wait`). -/
theorem barN_hb_lt {a b : (barN n src).E} (h : (barN n src).HsaHB a b) : a.val < b.val :=
  hb_sub (X := barN n src) (fun a b => a.val < b.val)
    (by
      rintro a b (h | ⟨-, -, -, -, -, -, -, -, ℓ, h | ⟨w, h, -⟩⟩ |
        ⟨-, -, -, -, -, A, W, hA, hk, -, hw, hW⟩)
      · exact h.1
      · obtain ⟨-, -, h2, -⟩ := barN_rf.1 h
        show a.val < b.val
        omega
      · exact h.elim
      · have e1 := barKind_arrive (n := n) hk
        have e2 := barKind_wait (n := n) hw
        have e3 := hA.1
        have e4 := hW.1
        show a.val < b.val
        omega)
    (fun _ _ _ h1 h2 => lt_trans h1 h2) h

/-- No read of `barN n src` reads its byte from the initial value when every payload read reads
from its producer write (`src i` for every `i < n`): the read `i + (n + 5)` reads from the
write `i`. -/
theorem barN_no_init (hsrc : ∀ i < n, src i = true) (r : (barN n src).E) (ℓ : ℕ) :
    ¬ (barN n src).ReadsInit r ℓ := by
  rintro ⟨hr, hb, hn⟩
  have hr' := (barN_isRead r).1 hr
  have ha := ((barN_byte r ℓ).1 hb).2
  have hlt := r.isLt
  unfold barAddr at ha
  exact hn ⟨r.val - (n + 5), by omega⟩ (barN_rf.2 ⟨hsrc (r.val - (n + 5)) (by omega),
    (by omega : r.val - (n + 5) < n), (by omega : r.val = r.val - (n + 5) + (n + 5)),
    (by split_ifs at ha <;> omega : ℓ = r.val - (n + 5))⟩)

/-- **The fresh members of the family are consistent with `AMD`'s clauses**, for every `n` and
sources `src` with every payload read from its producer write (`src i` for every `i < n`): the
acyclicity, coherence and per-byte clauses from the rank of happens-before (`barN_hb_lt`, the
index of the event), which reads-from also increases; coherence is empty and two writes of one
address are one event; no read reads the initial value (`barN_no_init`); not by evaluation. -/
theorem barN_amd (hsrc : ∀ i < n, src i = true) : (barN n src).AMDConsistent := by
  refine ⟨barN_wf, coTotal_of (fun _ => rfl) ?_, fun _ _ h => h.elim,
    fun a h => lt_irrefl _ (barN_hb_lt h), ⟨?_, ?_⟩, coOrder_of_empty fun _ _ h => h, ?_,
    singleCopy_of_size_one barN_wf (fun _ h => h) fun _ => rfl⟩
  · intro w w' hne hw hw' ha
    have h1 := (barN_isWrite w).1 hw
    have h2 := (barN_isWrite w').1 hw'
    change barAddr n w.val = barAddr n w'.val at ha
    unfold barAddr at ha
    exact absurd (Fin.ext (by split_ifs at ha; omega)) hne
  · rintro r w ℓ hb hrf
    have := barN_hb_lt hb
    obtain ⟨-, -, h2, -⟩ := barN_rf.1 hrf
    omega
  · rintro w r ℓ - ⟨-, -, ⟨w', -, hc⟩ | hi⟩
    · exact hc
    · exact barN_no_init hsrc r ℓ hi
  · refine coLoc_of_rank (fun _ => rfl) (barN n src).HsaHB (fun _ _ h => h) (fun e => e.val) ?_
    rintro a b - (h | h | h | ⟨-, -, ⟨w, -, h⟩ | ⟨hr, hn⟩⟩)
    · exact barN_hb_lt h
    · obtain ⟨-, -, h2, -⟩ := barN_rf.1 h
      show a.val < b.val
      omega
    · exact h.elim
    · exact h.elim
    · exact (barN_no_init hsrc a (barAddr n a.val)
        ⟨hr, (barN_byte a _).2 ⟨Or.inr ((barN_isRead a).1 hr), rfl⟩, hn⟩).elim

/-- Program order of `barN n src` joins no two events of one byte: two memory events of one
thread are two writes or two reads, of distinct bytes. -/
theorem barN_po_byte {a b : (barN n src).E} {ℓ : ℕ} (h : (barN n src).po a b)
    (ha : ((barN n src).lab a).Byte ℓ) (hb : ((barN n src).lab b).Byte ℓ) : False := by
  obtain ⟨m1, e1⟩ := (barN_byte a ℓ).1 ha
  obtain ⟨m2, e2⟩ := (barN_byte b ℓ).1 hb
  obtain ⟨h1, h2⟩ := h
  unfold barAddr at e1 e2
  split_ifs at e1 e2 <;> omega

/-- **The fresh members of the family satisfy every clause of `PTX95`, under every option `o`**
(`Cand.Allowed`), for every `n` and sources `src` with every payload read from its producer write:
no read reads a byte from before a write (coherence is empty and no read reads the initial value,
`barN_no_init`), so causality order increases the index of the event (`barN_cause_lt`), which
gives the causality axiom's first clause and coherence, since two overlapping writes are one
event; coherence and the SC order are empty and there is no `fence.sc` or read-modify-write (the
fences release and acquire); dependencies are empty and reads-from increases the index; and in SC
per location program order joins no two events of one byte (`barN_po_byte`). -/
theorem barN_allowed (o : PTXOptions) (hsrc : ∀ i < n, src i = true) :
    (barN n src).Allowed o := by
  have hc : ∀ w r ℓ, (barN n src).Cause o.fenceProxy o.causality w r →
      ¬ (barN n src).ReadsBefore r w ℓ := fun _ r ℓ _ ⟨_, _, h'⟩ =>
    h'.elim (fun ⟨_, _, hco⟩ => hco) (barN_no_init hsrc r ℓ)
  have lt : ∀ {a b : (barN n src).E},
      (barN n src).Cause o.fenceProxy o.causality a b → a.val < b.val :=
    fun h => barN_cause_lt hc h
  have weq : ∀ w w' : (barN n src).E, ((barN n src).lab w).IsWrite →
      ((barN n src).lab w').IsWrite →
      ((barN n src).lab w).Overlap ((barN n src).lab w') → w = w' := by
    rintro w w' hw hw' ⟨ℓ, h1, h2⟩
    have a1 := (barN_isWrite w).1 hw
    have a2 := (barN_isWrite w').1 hw'
    have ha : barAddr n w.val = barAddr n w'.val :=
      ((barN_byte w ℓ).1 h1).2.trans ((barN_byte w' ℓ).1 h2).2.symm
    unfold barAddr at ha
    exact Fin.ext (by split_ifs at ha; omega)
  have nfsc : ∀ f : (barN n src).E, ¬ ((barN n src).lab f).IsFenceSC := fun f h =>
    absurd h.2 (by show barSem n f.val ≠ .sc; unfold barSem; split_ifs <;> simp)
  have nrmw : ∀ a : (barN n src).E, ((barN n src).lab a).kind ≠ .rmw := fun a => by
    show barKind n a.val ≠ .rmw; unfold barKind; split_ifs <;> simp
  have acyc : ∀ (rk : (barN n src).E → ℕ) (R : (barN n src).E → (barN n src).E → Prop),
      (∀ x y, R x y → rk x < rk y) → ∀ a, ¬ Relation.TransGen R a a := by
    intro rk R hR a h
    have : ∀ {x y}, Relation.TransGen R x y → rk x < rk y := by
      intro x y h
      induction h with
      | single h => exact hR _ _ h
      | tail _ h ih => exact lt_trans ih (hR _ _ h)
    exact lt_irrefl _ (this h)
  refine ⟨barN_wf, ⟨fun _ h => h, fun _ _ _ h => h.elim,
    fun w w' hne hw hw' hov _ => absurd (weq w w' hw hw' hov) hne, fun _ _ _ _ _ _ h => h⟩,
    fun w w' hw hw' hov h => absurd (lt h) (by rw [weq w w' hw hw' hov]; exact lt_irrefl _),
    ?_, fun a _ ha => absurd ha (nrmw a), fun _ a _ hp => absurd hp.2.1 (nrmw a),
    ⟨fun r w ℓ h hrf => ?_, hc⟩, fun _ => ?_, ?_,
    fun _ => ⟨fun _ h => h, fun _ _ _ h => h.elim, fun f _ _ hf => absurd hf (nfsc f)⟩, ?_⟩
  · rintro r w - - - ⟨⟨ℓ, hb, hrf⟩, ℓ', -, hb', ⟨w', -, h⟩ | ⟨-, -, hn⟩⟩
    · exact h
    · have e : ℓ' = ℓ := ((barN_byte w ℓ').1 hb').2.symm.trans ((barN_byte w ℓ).1 hb).2
      exact hn w (by rw [e]; exact hrf)
  · have := lt h
    obtain ⟨-, -, h2, -⟩ := barN_rf.1 hrf
    omega
  · intro S _ hS a _
    refine acyc (fun e => e.val) _ ?_ a
    rintro x y ⟨hx, hy, h | ⟨ℓ, h⟩ | h | ⟨-, ℓ, hw, hb, ⟨w, -, h⟩ | hi⟩⟩
    · obtain ⟨ℓ, h1, h2⟩ := (hS x hx y hy (fun e => by subst e; exact lt_irrefl _ h.1)).2
      exact (barN_po_byte h h1 h2).elim
    · obtain ⟨-, -, h2, -⟩ := barN_rf.1 h
      show x.val < y.val
      omega
    · exact h.elim
    · exact h.elim
    · exact absurd hi (barN_no_init hsrc _ _)
  · cases o.fenceSC with
    | absent => trivial
    | base => exact fun f _ hf => absurd hf (nfsc f)
    | full => exact fun f _ hf => absurd hf (nfsc f)
  · have nta : ∀ d, (barN n src).NoThinAir d := fun d => by
      refine acyc (fun e => e.val) _ ?_
      rintro x y (h | ⟨ℓ, h⟩)
      · cases d
        · exact False.elim h
        · exact False.elim h
      · obtain ⟨-, -, h2, -⟩ := barN_rf.1 h
        show x.val < y.val
        omega
    cases o.nta with
    | absent => trivial
    | syntactic => exact nta .syn
    | semantic => exact nta .sem

/-- **The fresh members of the family are consistent with `PTX95`'s clauses, under every option
`o`**, for every `n`, sources `src` with every payload read from its producer write, observations
`O` and launch `L` (`barN_allowed`). -/
theorem barN_ptx95 (o : PTXOptions) (n : ℕ) (src : ℕ → Bool) (hsrc : ∀ i < n, src i = true)
    (O : SpaceObs (barNProg n)) (L : Launch) :
    (PTX95 (barNProg n) O o).Consistent
      (⟨barN n src, ⟨src, rfl⟩⟩ : (ptxSpace (barNProg n) O).Exec L) :=
  barN_allowed o hsrc

/-- **No member of the family has a race of `AMD`**, for every `n` and sources `src`, consistent
or not: two conflicting events share a byte and one writes, so they are the write `i` and the
read `i + (n + 5)` for an `i < n` (the fences and barrier events access no byte, two writes or two
reads of one byte are one event), which the fenced barrier orders (`barN_hb`). -/
theorem barN_no_race (n : ℕ) (src : ℕ → Bool) : ¬ (barN n src).HsaRace := by
  rintro ⟨⟨a, ha'⟩, ⟨b, hb'⟩, ℓ, ⟨⟨hne, ha, hb, hw⟩, -, -⟩, hab, hba, -⟩
  have ma : a < n ∨ n + 5 ≤ a := ((barN_byte _ ℓ).1 ha).1
  have mb : b < n ∨ n + 5 ≤ b := ((barN_byte _ ℓ).1 hb).1
  have ea : barAddr n a = ℓ := ((barN_byte _ ℓ).1 ha).2
  have eb : barAddr n b = ℓ := ((barN_byte _ ℓ).1 hb).2
  have hw' : a < n ∨ b < n := hw.imp (barN_isWrite _).1 (barN_isWrite _).1
  have hne' : a ≠ b := fun h => hne (Fin.ext h)
  by_cases h1 : a < n ∧ b = a + (n + 5)
  · obtain ⟨h1, rfl⟩ := h1
    exact hab (barN_hb ⟨a, h1⟩)
  by_cases h2 : b < n ∧ a = b + (n + 5)
  · obtain ⟨h2, rfl⟩ := h2
    exact hba (barN_hb ⟨b, h2⟩)
  unfold barAddr at ea eb
  split_ifs at ea eb <;> omega

/-- **`AMD` defines the program of the family at every launch** (`AMDWellDefined`), for every `n`
and launch `L`: no member has a race (`barN_no_race`) or an unaligned atomic (every access has the
size 1, `aligned_of_size_one`). -/
theorem barNProg_wellDefined (n : ℕ) (L : Launch) : AMDWellDefined (barNProg n) L := by
  rintro _ ⟨src, rfl⟩ -
  exact ⟨barN_no_race n src, aligned_of_size_one fun _ => rfl⟩

/-- The fresh member with one payload byte, read from its producer write: consistent with `AMD`'s
clauses and with `PTX95`'s under every option, of a program `AMD` defines (`barN_amd`,
`barN_ptx95`, `barNProg_wellDefined` at `n = 1`). -/
example (o : PTXOptions) (O : SpaceObs (barNProg 1)) (L : Launch) :
    (barN 1 fun _ => true).AMDConsistent ∧
      (PTX95 (barNProg 1) O o).Consistent
        (⟨barN 1 fun _ => true, ⟨_, rfl⟩⟩ : (ptxSpace (barNProg 1) O).Exec L) ∧
      AMDWellDefined (barNProg 1) L :=
  ⟨barN_amd fun _ _ => rfl, barN_ptx95 o 1 _ (fun _ _ => rfl) O L, barNProg_wellDefined 1 L⟩

end BarN

/-! ## The negative control: the barrier without its fences -/

section NoFence

/-- **`barMp` without its fences**: thread 0 stores the byte 0 weakly and then arrives; thread 1,
of the same CTA, arrives, waits and then loads the byte 0 weakly, from the initial value; one
barrier and phase; no coherence. -/
abbrev barMpNoFence : Cand where
  E := Fin 5
  lab i := match i.val with
    | 0 => mlab .write .weak .cta 0 0 0
    | 1 => mlab .barArrive .weak .cta 0 0 1
    | 2 => mlab .barArrive .weak .cta 1 0 1
    | 3 => mlab .barWait .weak .cta 1 0 1
    | _ => mlab .read .weak .cta 1 0 0
  po a b := (a = 0 ∧ b = 1) ∨ (a = 2 ∧ b = 3) ∨ (a = 2 ∧ b = 4) ∨ (a = 3 ∧ b = 4)
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- `barMpNoFence` is well formed. -/
theorem barMpNoFence_wf : barMpNoFence.WellFormed :=
  wf_of (fun _ _ _ h => h.elim) (fun _ _ _ _ h => h.elim) (fun _ _ h => h.elim) (fun _ _ h => h)
    (by decide) (by decide) (by decide) (by decide)

/-- **`barMpNoFence` has no barrier synchronization at `AMD`**: it has no fence, so no fence pair
around its barrier (`Cand.HsaBarSync`; barriers only synchronize execution). -/
theorem barMpNoFence_noBarSync (a b : Fin 5) : ¬ barMpNoFence.HsaBarSync a b := fun h =>
  (by decide : ∀ a : Fin 5, (barMpNoFence.lab a).kind ≠ .fence) a h.1

/-- **`barMpNoFence`'s happens-before is its program order**: it has no release (`noSSO`) and no
barrier synchronization (`barMpNoFence_noBarSync`), and its program order is transitive. -/
theorem barMpNoFence_hb {a b : Fin 5} (h : barMpNoFence.HsaHB a b) : barMpNoFence.po a b :=
  hb_po (noSSO (by unfold Label.Releasing; decide)) barMpNoFence_noBarSync (by decide) h

/-- The stale load: the load 4 reads the byte 0 from before the store 0. -/
theorem barMpNoFence_stale : barMpNoFence.ReadsBefore (4 : Fin 5) (0 : Fin 5) 0 :=
  ⟨Or.inl rfl, ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
    Or.inr ⟨Or.inl rfl, ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩, fun _ h => h⟩⟩

/-- **`AMD`'s clauses admit `barMpNoFence` with its stale load**: happens-before is program order
(`barMpNoFence_hb`), which joins the store to no load, so the load may read the initial value;
coherence is empty and every event has the size 1. These are `AMD`'s raw clauses: the execution is
not a defined one, as the store and the load race (`barMpNoFence_race`,
`barMpNoFence_not_wellDefined`). -/
theorem barMpNoFence_amd_stale :
    barMpNoFence.AMDConsistent ∧ barMpNoFence.ReadsBefore (4 : Fin 5) (0 : Fin 5) 0 := by
  have key : ∀ w r : Fin 5, barMpNoFence.po w r →
      ¬ barMpNoFence.ReadsBefore r w (barMpNoFence.lab w).addr := by
    unfold Cand.ReadsBefore Cand.ReadsInit Label.Byte Label.IsMem Label.IsWrite Label.IsRead
    decide
  refine ⟨⟨barMpNoFence_wf, coTotal_of (by decide) (by unfold Label.IsWrite; decide),
    fun _ _ h => h.elim,
    fun a h => (by decide : ∀ a : Fin 5, ¬ barMpNoFence.po a a) a (barMpNoFence_hb h),
    ⟨fun _ _ _ _ h => h.elim,
      fun w r _ hb hrb => key w r (barMpNoFence_hb hb) (rb_addr (by decide) hrb)⟩,
    coOrder_of_empty fun _ _ h => h,
    coLoc_of_rank (by decide) barMpNoFence.po (fun _ _ h => barMpNoFence_hb h)
      (fun i => (i.val + 1) % 5) (by unfold Label.IsWrite Label.IsRead; decide),
    singleCopy_of_size_one barMpNoFence_wf (fun _ h => h) (by decide)⟩, barMpNoFence_stale⟩

/-- **Every event of `barMpNoFence` is reached**: program order increases the index, there is no
reads-from or dependency, and the wait 3 waits for the arrives 1 and 2 only. -/
theorem barMpNoFence_reached (e : Fin 5) : Replay.Reached barMpNoFence.PreservedRfBar e :=
  barMpNoFence.reached_of_order (fun e => e.val) (by decide) (fun _ _ _ h => h.elim)
    (by
      unfold Cand.BarNeeds Cand.BarSW Cand.BarHold Cand.Unarrived Label.SameCta Label.SameCluster
        Label.tid
      decide)
    (fun _ _ h => h.elim False.elim False.elim) (fun _ => Set.toFinite _) e

/-- **`PTX95` refuses `barMpNoFence`, under every option, observations and launch**: the store and
the load are generic events of the byte 0, both reached, joined by program order, the arrive 1's
synchronization with the wait 3 and program order (`Cand.AcrossBar`), which is the meaning of the
step `edge barPhase` at `PTX95.stepMeaning`; so causality order joins them
(`PTX95.provides_barPhase`), and a consistent execution has no stale load there
(`PTX95.provides_noReadStale`), while `barMpNoFence` has one (`barMpNoFence_stale`). At `PTX95` the
barrier synchronizes memory; at `AMD` it does not without the fences (`barMpNoFence_amd_stale`). -/
theorem barMpNoFence_not_ptx95 (o : PTXOptions) (O : SpaceObs (prog barMpNoFence)) (L : Launch) :
    ¬ (PTX95 (prog barMpNoFence) O o).Consistent
      (⟨barMpNoFence, rfl⟩ : (ptxSpace (prog barMpNoFence) O).Exec L) := fun hX =>
  have hs : barMpNoFence.BarSW (1 : Fin 5) (3 : Fin 5) := by
    unfold Cand.BarSW Label.SameCta Label.SameCluster; decide
  StaleSound.stale _ (PTX95.provides_noReadStale.holds _ hX) (0 : ℕ) (0 : Fin 5) (4 : Fin 5)
    ((PTX95.stepMeaning (prog barMpNoFence) O o).sound _ (.edge .barPhase)
      (PTX95.provides_barPhase.holds _ hX) (0 : ℕ) (0 : Fin 5) (4 : Fin 5)
      ⟨barMpNoFence_reached _, barMpNoFence_reached _,
        ⟨(1 : Fin 5), (3 : Fin 5), hs, Or.inr (.single (.inl ⟨barMpNoFence_reached _,
            barMpNoFence_reached _, Or.inl ⟨rfl, rfl⟩⟩)),
          Or.inr (.single (.inl ⟨barMpNoFence_reached _, barMpNoFence_reached _,
            Or.inr (Or.inr (Or.inr ⟨rfl, rfl⟩))⟩))⟩,
        .generic, ⟨0, barMpNoFence_stale.2.1, Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
        rfl,
        Label.actsIn_generic _ _ (Or.inr (Or.inl rfl)) (.inl rfl),
        Label.actsIn_generic _ _ (Or.inl (Or.inl rfl)) (.inl rfl)⟩)
    barMpNoFence_stale

/-- **`barMpNoFence` has a race of `AMD`**: the store 0 and the load 4 conflict at the byte 0,
both are reached (`barMpNoFence_reached`), happens-before is program order
(`barMpNoFence_hb`), which joins them neither way, and the two are weak, so not exempt. -/
theorem barMpNoFence_race : barMpNoFence.HsaRace :=
  ⟨(0 : Fin 5), (4 : Fin 5), 0,
    ⟨⟨by decide, ⟨Or.inr (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩,
      ⟨Or.inl (Or.inl rfl), le_refl 0, Nat.zero_lt_one⟩, Or.inl (Or.inl rfl)⟩,
      barMpNoFence_reached _, barMpNoFence_reached _⟩,
    fun h => absurd (barMpNoFence_hb h) (by decide),
    fun h => absurd (barMpNoFence_hb h) (by decide),
    fun h => h.1 rfl⟩

/-- **`AMD` leaves the singleton program of `barMpNoFence` undefined at every launch**
(`¬ AMDWellDefined`): the candidate is consistent with `AMD`'s clauses
(`barMpNoFence_amd_stale`) and has a race (`barMpNoFence_race`). So `AMD` and `PTX95` differ on
`barMpNoFence` in `AMD`'s raw clauses only: on the defined executions there is no difference, as
`AMD` defines none of this program. -/
theorem barMpNoFence_not_wellDefined (L : Launch) : ¬ AMDWellDefined (prog barMpNoFence) L :=
  fun h => (h _ rfl barMpNoFence_amd_stale.1).1 barMpNoFence_race

end NoFence

/-! ## `mpNf_staged_amd` at a second observations -/

/-- `mpNf_staged_amd` at a second observations (none complete), at `mpNProg .sys 1`'s member whose
payload read reads from the write: D1's laws, the check, and no stale payload read. -/
example (L : Launch) :
    D1Laws (AMD (mpNProg .sys 1) { obs _ with complete := fun _ => False })
        (mpNStaged 1).order.endpoints ∧
      (mpNStaged 1).Check (AMD.hbMeaning (mpNProg .sys 1) { obs _ with complete := fun _ => False })
        (⟨mpNf .sys 1 fun _ => true, ⟨_, rfl⟩⟩ :
          (ptxSpace (mpNProg .sys 1) { obs _ with complete := fun _ => False }).Exec L)
        (fun j => (j.val, (⟨j.val, by omega⟩ : Fin (2 * 1 + 2)), ⟨j.val + (1 + 2), by omega⟩)) ∧
      ∀ i : Fin 1, ¬ (⟨mpNf .sys 1 fun _ => true, ⟨_, rfl⟩⟩ :
          (ptxSpace (mpNProg .sys 1) { obs _ with complete := fun _ => False }).Exec L).1.ReadsBefore
        (⟨i.val + (1 + 2), by omega⟩ : Fin (2 * 1 + 2)) ⟨i.val, by omega⟩ i.val :=
  mpNf_staged_amd (P := mpNProg .sys 1) { obs _ with complete := fun _ => False } (L := L) 1
    (fun _ => true) ⟨_, rfl⟩ (mpNf_amd fun _ _ => rfl)

end GPUCore.Tests.BarrierStaged
