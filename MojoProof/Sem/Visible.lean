import MojoProof.Core.Race

/-!
# Visibility: what a read may return, from the synchronization edges

The execution model's value layer (docs/proofs/memory-model.md), for every machine of the core
(`MojoProof.Core.Sig`) and every trace of its events. A trace (oldest first) is an execution: its
accesses, its rendezvous, the releases and acquires of phases of synchronization objects, and its
proxy fences, by threads and by asynchronous jobs (the core's `Agent`). The happens-before of the
trace is the core's (`MojoProof.Core.HB`: program order of each agent, a rendezvous on the program
order of every member, and an edge from each release of a phase to each later acquire of it), and
a write is visible to an access exactly when the core's `Ordered` orders them at their proxies:
through happens-before at one proxy, or through happens-before to a proxy fence from the writer's
proxy to the reader's and on from the fence (`Vis`). This is PTX ISA 9.5's causality order,
section 8.9.5, restricted to the synchronization the events record (docs/TRUST.md, T13).

Values are given by position: `wr i ℓ` is the byte the access at position `i` writes at byte `ℓ`,
`rd j ℓ` the byte the access at position `j` reads there, and `m₀ ℓ` the byte before the trace.

Definitions:
* `writesAt`, `readsAt`, `touchesAt`: the access at a position writes (a write or an update),
  reads (every kind but a write) or accesses a byte.
* `Vis`, `vis`: the access at `i` is visible at the access at `j`, and its decider.
* `Sees tr m₀ wr j ℓ x`: the read at `j` of byte `ℓ` may return `x`: any byte when a write of `ℓ`
  at another position is ordered neither way with it (a race, LangRef's `undef` for a racing
  non-atomic load); else the byte of a visible write that no visible write after it hides; else,
  with no write of `ℓ` visible, `m₀ ℓ`.
* `Consistent tr m₀ wr rd`: every read returns a byte it may return (`Sees`).
* `lastW`, `scVal`, `SC`: the last write of a byte before a position, the byte it wrote (`m₀`'s
  without one), and sequential consistency: every read returns `scVal`, the last store of the
  interleaving, as `MojoProof.Sem.Grid.Step`'s one memory gives it.
* `Synced tr`: every two accesses that share a byte, one of which writes, are ordered (`Ordered`),
  so every conflicting pair is ordered by program order or by synchronization edges.

Proved, for every machine, trace, initial bytes and written bytes:
* `Vis.lt`: visibility goes forward; `vis_iff`: `vis` decides `Vis`.
* `sees_scVal`, `SC.consistent`: the sequentially consistent byte is always one a read may return,
  so every sequentially consistent execution is consistent (`consistent_scVal`: a consistent
  assignment exists, so no statement about every consistent assignment is vacuous).
* `Synced.of_not_racy`: a trace with no race in the core's sense (`MojoProof.Core.Racy`) and no
  pair the machine exempts is synced.
* `Consistent.sc` (DRF-SC): in a synced trace every consistent assignment is the sequentially
  consistent one, at every read; `Consistent.unique`, its corollary: two consistent assignments
  agree at every read, so a run whose conflicting accesses are all ordered by synchronization
  edges has one result.
* `exists_consistent_of_race`: when a write of a byte and a read of it are ordered neither way,
  every byte is the read's value under some consistent assignment.

Not modeled here: atomicity of read-modify-writes (two updates the machine exempts may each read
the byte before the other's write), coherence order between unordered writes, and the value a
write writes as a function of what its thread read (the trace fixes `wr`; a program whose writes
depend on its reads gives one trace per schedule, and these theorems are about each).
-/

namespace MojoProof.Sem

open MojoProof.Core

variable (S : Sig)

/-- The access at position `i` of trace `tr` writes byte `ℓ`: a write or an update (the core's
`Kind.writes`) of which `ℓ` is a byte (`Access.locs`). -/
def writesAt (tr : List S.Event) (i : Nat) (ℓ : S.Loc) : Bool :=
  match tr[i]? with
  | some (.access a) => a.kind.writes && decide (ℓ ∈ a.locs S)
  | _ => false

/-- The access at position `j` of trace `tr` reads byte `ℓ`: an access of every kind but a write
(a read, a frozen read, an update) of which `ℓ` is a byte. -/
def readsAt (tr : List S.Event) (j : Nat) (ℓ : S.Loc) : Bool :=
  match tr[j]? with
  | some (.access a) => (match a.kind with | .write => false | _ => true) && decide (ℓ ∈ a.locs S)
  | _ => false

/-- Position `j` of trace `tr` is an access of which `ℓ` is a byte. -/
def touchesAt (tr : List S.Event) (j : Nat) (ℓ : S.Loc) : Prop :=
  ∃ b, tr[j]? = some (.access b) ∧ ℓ ∈ b.locs S

/-- The access at position `i` of trace `tr` is visible at the access at position `j`: the core's
`Ordered` orders them at their proxies (happens-before at one proxy, or through a proxy fence
from the first's proxy to the second's). -/
def Vis (tr : List S.Event) (i j : Nat) : Prop :=
  ∃ a b, tr[i]? = some (.access a) ∧ tr[j]? = some (.access b) ∧ Ordered S tr a.proxy b.proxy i j

/-- Whether the access at position `i` of trace `tr` is visible at the access at position `j`:
the core's `ordered` at their proxies. -/
def vis (tr : List S.Event) (i j : Nat) : Bool :=
  match tr[i]?, tr[j]? with
  | some (.access a), some (.access b) => ordered S tr a.proxy b.proxy i j
  | _, _ => false

/-- The read at position `j` of byte `ℓ` may return `x`, from bytes `m₀` before the trace and
the bytes `wr` its writes write: any `x` when a write of `ℓ` at another position is not ordered
with it either way (a race); else the byte of a write of `ℓ` visible at `j` that no write of `ℓ`
visible at `j` and after it hides; else, when no write of `ℓ` is visible at `j`, `m₀ ℓ`. -/
def Sees (tr : List S.Event) (m₀ : S.Loc → S.Byte) (wr : Nat → S.Loc → S.Byte) (j : Nat)
    (ℓ : S.Loc) (x : S.Byte) : Prop :=
  (∃ i, i ≠ j ∧ writesAt S tr i ℓ ∧ ¬ Vis S tr i j ∧ ¬ Vis S tr j i) ∨
  (∃ i, writesAt S tr i ℓ ∧ Vis S tr i j ∧ wr i ℓ = x ∧
    ∀ k, writesAt S tr k ℓ → Vis S tr i k → ¬ Vis S tr k j) ∨
  ((∀ i, writesAt S tr i ℓ → ¬ Vis S tr i j) ∧ x = m₀ ℓ)

/-- The bytes `rd` read are consistent with trace `tr`, the bytes `m₀` before it and the bytes
`wr` its writes write: every read at every byte returns a byte it may return (`Sees`). -/
def Consistent (tr : List S.Event) (m₀ : S.Loc → S.Byte) (wr rd : Nat → S.Loc → S.Byte) :
    Prop :=
  ∀ j ℓ, readsAt S tr j ℓ → Sees S tr m₀ wr j ℓ (rd j ℓ)

/-- The last position before `j` whose access writes byte `ℓ`, if any. -/
def lastW (tr : List S.Event) (ℓ : S.Loc) : Nat → Option Nat
  | 0 => none
  | j + 1 => if writesAt S tr j ℓ then some j else lastW tr ℓ j

/-- The byte a read at position `j` of byte `ℓ` returns under sequential consistency: that of
the last write of `ℓ` before `j` (`lastW`), or `m₀ ℓ` without one. -/
def scVal (tr : List S.Event) (m₀ : S.Loc → S.Byte) (wr : Nat → S.Loc → S.Byte) (j : Nat)
    (ℓ : S.Loc) : S.Byte :=
  match lastW S tr ℓ j with
  | some i => wr i ℓ
  | none => m₀ ℓ

/-- Sequential consistency of the bytes `rd` read: every read returns the byte of the last write
before it in the trace's order (`scVal`), the reading of `MojoProof.Sem.Grid.Step`'s one memory. -/
def SC (tr : List S.Event) (m₀ : S.Loc → S.Byte) (wr rd : Nat → S.Loc → S.Byte) : Prop :=
  ∀ j ℓ, readsAt S tr j ℓ → rd j ℓ = scVal S tr m₀ wr j ℓ

/-- Trace `tr` is synced: every two accesses at positions `i < j` that share a byte, one of
which writes, are ordered at their proxies (`Ordered`): by program order or by synchronization
edges, through a proxy fence across proxies. -/
def Synced (tr : List S.Event) : Prop :=
  ∀ i j a b, i < j → tr[i]? = some (.access a) → tr[j]? = some (.access b) →
    (∃ ℓ ∈ a.locs S, ℓ ∈ b.locs S) → (a.kind.writes = true ∨ b.kind.writes = true) →
    Ordered S tr a.proxy b.proxy i j

variable {S}

/-- Visibility goes forward, for every machine and trace. -/
theorem Vis.lt {tr : List S.Event} {i j : Nat} (h : Vis S tr i j) : i < j := by
  obtain ⟨a, b, -, -, ho⟩ := h
  rcases ho with ⟨-, ho⟩ | ⟨k, w, -, h₁, h₂⟩
  · exact (HB.lt S ho).1
  · exact Nat.lt_trans (HB.lt S h₁).1 (HB.lt S h₂).1

/-- `vis` decides `Vis`, on every machine, trace and pair of positions. -/
theorem vis_iff {tr : List S.Event} {i j : Nat} : vis S tr i j = true ↔ Vis S tr i j := by
  unfold vis Vis
  rcases tr[i]? with _ | (a | _ | _ | _ | _) <;> rcases tr[j]? with _ | (b | _ | _ | _ | _) <;>
    simp [ordered_iff]

/-- A position that writes a byte accesses it. -/
theorem touchesAt_of_writesAt {tr : List S.Event} {i : Nat} {ℓ : S.Loc}
    (h : writesAt S tr i ℓ = true) : touchesAt S tr i ℓ := by
  unfold writesAt at h
  split at h
  · rename_i a ha
    simp only [Bool.and_eq_true, decide_eq_true_eq] at h
    exact ⟨a, ha, h.2⟩
  · exact absurd h Bool.false_ne_true

/-- A position that reads a byte accesses it. -/
theorem touchesAt_of_readsAt {tr : List S.Event} {j : Nat} {ℓ : S.Loc}
    (h : readsAt S tr j ℓ = true) : touchesAt S tr j ℓ := by
  unfold readsAt at h
  split at h
  · rename_i a ha
    simp only [Bool.and_eq_true, decide_eq_true_eq] at h
    exact ⟨a, ha, h.2⟩
  · exact absurd h Bool.false_ne_true

/-- `lastW` gives a position before `j` that writes `ℓ`, after which no position before `j`
does. -/
theorem lastW_some {tr : List S.Event} {ℓ : S.Loc} :
    ∀ {j i : Nat}, lastW S tr ℓ j = some i →
      i < j ∧ writesAt S tr i ℓ = true ∧ ∀ k, i < k → k < j → writesAt S tr k ℓ = false
  | 0, _, h => nomatch h
  | j + 1, i, h => by
    unfold lastW at h
    by_cases hw : writesAt S tr j ℓ = true
    · simp only [hw, ↓reduceIte] at h
      cases h
      exact ⟨Nat.lt_succ_self _, hw, fun k hk hk' => absurd hk' (by omega)⟩
    · simp only [hw, Bool.false_eq_true, ↓reduceIte] at h
      obtain ⟨h₁, h₂, h₃⟩ := lastW_some h
      refine ⟨Nat.lt_succ_of_lt h₁, h₂, fun k hk hk' => ?_⟩
      rcases Nat.lt_succ_iff_lt_or_eq.1 hk' with hk' | rfl
      · exact h₃ k hk hk'
      · exact Bool.eq_false_iff.2 hw

/-- Without a `lastW`, no position before `j` writes `ℓ`. -/
theorem lastW_none {tr : List S.Event} {ℓ : S.Loc} :
    ∀ {j : Nat}, lastW S tr ℓ j = none → ∀ i, i < j → writesAt S tr i ℓ = false
  | 0, _, _, hi => absurd hi (Nat.not_lt_zero _)
  | j + 1, h, i, hi => by
    unfold lastW at h
    by_cases hw : writesAt S tr j ℓ = true
    · simp only [hw, ↓reduceIte] at h
      cases h
    · simp only [hw, Bool.false_eq_true, ↓reduceIte] at h
      rcases Nat.lt_succ_iff_lt_or_eq.1 hi with hi | rfl
      · exact lastW_none h i hi
      · exact Bool.eq_false_iff.2 hw

/-- A position before `j` that writes `ℓ`, with no position between it and `j` writing `ℓ`, is
`lastW`'s. -/
theorem lastW_eq {tr : List S.Event} {ℓ : S.Loc} {i j : Nat} (hij : i < j)
    (hi : writesAt S tr i ℓ = true) (hk : ∀ k, i < k → k < j → writesAt S tr k ℓ = false) :
    lastW S tr ℓ j = some i := by
  rcases h : lastW S tr ℓ j with _ | i'
  · exact absurd (lastW_none h i hij) (by simp [hi])
  · obtain ⟨h₁, h₂, h₃⟩ := lastW_some h
    rcases Nat.lt_trichotomy i i' with hl | rfl | hl
    · exact absurd (hk i' hl h₁) (by simp [h₂])
    · rfl
    · exact absurd (h₃ i hl hij) (by simp [hi])

/-- **The sequentially consistent byte is one a read may return**, at every position and byte, for
every machine, trace, initial bytes and written bytes. -/
theorem sees_scVal (tr : List S.Event) (m₀ : S.Loc → S.Byte) (wr : Nat → S.Loc → S.Byte)
    (j : Nat) (ℓ : S.Loc) : Sees S tr m₀ wr j ℓ (scVal S tr m₀ wr j ℓ) := by
  unfold scVal
  rcases h : lastW S tr ℓ j with _ | i
  · exact Or.inr (Or.inr ⟨fun i hi hv => by
      simp [lastW_none h i (Vis.lt hv)] at hi, rfl⟩)
  · obtain ⟨hij, hi, hk⟩ := lastW_some h
    by_cases hv : Vis S tr i j
    · refine Or.inr (Or.inl ⟨i, hi, hv, rfl, fun k hkw hik hkj => ?_⟩)
      simp [hk k (Vis.lt hik) (Vis.lt hkj)] at hkw
    · exact Or.inl ⟨i, Nat.ne_of_lt hij, hi, hv, fun h' => absurd (Vis.lt h') (by omega)⟩

/-- **Sequential consistency is consistent**: every sequentially consistent assignment of the
bytes read is consistent, for every machine, trace, initial bytes and written bytes. -/
theorem SC.consistent {tr : List S.Event} {m₀ : S.Loc → S.Byte} {wr rd : Nat → S.Loc → S.Byte}
    (h : SC S tr m₀ wr rd) : Consistent S tr m₀ wr rd := fun j ℓ hr =>
  (h j ℓ hr) ▸ sees_scVal tr m₀ wr j ℓ

/-- The sequentially consistent assignment `scVal` is consistent, for every machine, trace,
initial bytes and written bytes: every trace has a consistent assignment. -/
theorem consistent_scVal (tr : List S.Event) (m₀ : S.Loc → S.Byte) (wr : Nat → S.Loc → S.Byte) :
    Consistent S tr m₀ wr (scVal S tr m₀ wr) :=
  SC.consistent fun _ _ _ => rfl

/-- **A race leaves the read open.** When a write of byte `ℓ` at position `i` and the read at
position `j ≠ i` are ordered neither way (`Vis`), then for every byte `x` some consistent
assignment reads `x` there and the sequentially consistent byte at every other read and byte, for
every machine, trace, initial bytes and written bytes. -/
theorem exists_consistent_of_race {tr : List S.Event} {m₀ : S.Loc → S.Byte}
    {wr : Nat → S.Loc → S.Byte} {i j : Nat} {ℓ : S.Loc} (hij : i ≠ j)
    (hw : writesAt S tr i ℓ = true) (h₁ : ¬ Vis S tr i j) (h₂ : ¬ Vis S tr j i) (x : S.Byte) :
    ∃ rd, Consistent S tr m₀ wr rd ∧ rd j ℓ = x ∧
      ∀ j' ℓ', ¬ (j' = j ∧ ℓ' = ℓ) → rd j' ℓ' = scVal S tr m₀ wr j' ℓ' := by
  refine ⟨fun j' ℓ' => if j' = j ∧ ℓ' = ℓ then x else scVal S tr m₀ wr j' ℓ', ?_, by simp,
    fun j' ℓ' h => by simp only [h, ↓reduceIte]⟩
  intro j' ℓ' _
  by_cases h : j' = j ∧ ℓ' = ℓ
  · obtain ⟨rfl, rfl⟩ := h
    simp only [and_self, ↓reduceIte]
    exact Or.inl ⟨i, hij, hw, h₁, h₂⟩
  · simp only [h, ↓reduceIte]
    exact sees_scVal tr m₀ wr j' ℓ'

/-- **No race, no exemption: synced.** A trace with no data race in the core's sense
(`MojoProof.Core.Racy`) whose accesses the machine exempts from the race check in no pair is
synced, for every machine and trace. -/
theorem Synced.of_not_racy {tr : List S.Event} (h : ¬ Racy S tr)
    (hx : ∀ (i j : Nat) (a b : S.Access), tr[i]? = some (Event.access a) →
      tr[j]? = some (Event.access b) → S.exempt a b = false) :
    Synced S tr := by
  intro i j a b hij ha hb hl hw
  by_contra ho
  refine h ⟨i, j, a, b, hij, ha, hb, ?_, ho⟩
  obtain ⟨ℓ, h₁, h₂⟩ := hl
  simp only [Access.conflict, hx i j a b ha hb, Bool.not_false, Bool.and_true, Bool.and_eq_true,
    List.any_eq_true, decide_eq_true_eq, Bool.or_eq_true]
  exact ⟨⟨ℓ, h₁, h₂⟩, hw⟩

/-- In a synced trace, an access at `i` is visible at a later access at `j` of a common byte when
one of them writes it. -/
theorem Synced.vis {tr : List S.Event} (hs : Synced S tr) {i j : Nat} {ℓ : S.Loc} (hij : i < j)
    (hi : touchesAt S tr i ℓ) (hj : touchesAt S tr j ℓ)
    (hw : writesAt S tr i ℓ = true ∨ writesAt S tr j ℓ = true) : Vis S tr i j := by
  obtain ⟨a, ha, hla⟩ := hi
  obtain ⟨b, hb, hlb⟩ := hj
  refine ⟨a, b, ha, hb, hs i j a b hij ha hb ⟨ℓ, hla, hlb⟩ ?_⟩
  rcases hw with hw | hw
  · simp only [writesAt, ha, Bool.and_eq_true] at hw
    exact Or.inl hw.1
  · simp only [writesAt, hb, Bool.and_eq_true] at hw
    exact Or.inr hw.1

/-- **DRF-SC.** In a synced trace (every two conflicting accesses ordered by program order or
synchronization edges), every consistent assignment of the bytes read is the sequentially
consistent one, for every machine, trace, initial bytes and written bytes. -/
theorem Consistent.sc {tr : List S.Event} {m₀ : S.Loc → S.Byte} {wr rd : Nat → S.Loc → S.Byte}
    (hs : Synced S tr) (h : Consistent S tr m₀ wr rd) : SC S tr m₀ wr rd := by
  intro j ℓ hr
  have hj := touchesAt_of_readsAt hr
  rcases h j ℓ hr with ⟨i, hij, hi, hn₁, hn₂⟩ | ⟨i, hi, hv, hx, hk⟩ | ⟨hn, hx⟩
  · rcases Nat.lt_or_gt_of_ne hij with hl | hl
    · exact absurd (hs.vis hl (touchesAt_of_writesAt hi) hj (Or.inl hi)) hn₁
    · exact absurd (hs.vis hl hj (touchesAt_of_writesAt hi) (Or.inr hi)) hn₂
  · have hl : lastW S tr ℓ j = some i := by
      refine lastW_eq (Vis.lt hv) hi fun k hik hkj => ?_
      by_contra hkw
      have hkw : writesAt S tr k ℓ = true := by simpa using hkw
      exact hk k hkw (hs.vis hik (touchesAt_of_writesAt hi) (touchesAt_of_writesAt hkw)
        (Or.inl hi)) (hs.vis hkj (touchesAt_of_writesAt hkw) hj (Or.inl hkw))
    simp only [scVal, hl, hx]
  · have hl : lastW S tr ℓ j = none := by
      rcases h' : lastW S tr ℓ j with _ | i
      · rfl
      · obtain ⟨hij, hi, -⟩ := lastW_some h'
        exact absurd (hs.vis hij (touchesAt_of_writesAt hi) hj (Or.inl hi)) (hn i hi)
    simp only [scVal, hl, hx]

/-- **One result.** In a synced trace two consistent assignments of the bytes read agree at every
read, for every machine, trace, initial bytes and written bytes. -/
theorem Consistent.unique {tr : List S.Event} {m₀ : S.Loc → S.Byte}
    {wr rd rd' : Nat → S.Loc → S.Byte}
    (hs : Synced S tr) (h : Consistent S tr m₀ wr rd) (h' : Consistent S tr m₀ wr rd') {j : Nat}
    {ℓ : S.Loc} (hr : readsAt S tr j ℓ = true) : rd j ℓ = rd' j ℓ :=
  (h.sc hs j ℓ hr).trans (h'.sc hs j ℓ hr).symm

end MojoProof.Sem
