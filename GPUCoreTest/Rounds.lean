module

public import GPUCore.Rounds
public import GPUCore.RoundsInst

/-! # Round programs: the swap program at every size, two sizes decided, and the control

Tests of GPUCore/Rounds.lean's round programs on the parallel machine, and of
GPUCore/RoundsInst.lean's `Par.Rounds.sc_round_value` at one abstract interleaving (not the
candidate of a fragment program: those, with the stale control, are in
GPUCoreTest/RoundsFrag.lean).

* `swap n`: `n` workers, two rounds; in each round the worker `i` writes the location `i` and then
  reads the location `n - 1 - i`, the mirrored worker's (the two-round shared copy).
* Positive, every `n`: `swap_value`, at every reads-from with the laws (with the barriers), the
  read of the worker `i` in a round returns the value of the mirrored worker's write of that
  round (`Par.Rounds.value`). `swap_disjoint` (by `decide`, at `n = 2` and `n = 4`): the writes
  are disjoint; `swap_lastRf_laws`: at both sizes the graph whose reads-from is the last write has
  the laws, so `swap_value` is about at least one graph there.
* Negative, every `n` at which no worker is its own mirror (`2 * i + 1 ≠ n`): `swap_stale`, with
  the barriers removed the graph in which no read reads from a write has the laws, and its reads
  return the initial value, not the mirrored worker's write (`Par.Rounds.laws_unsynced`); with the
  barriers that graph has not the laws (`swap_noRf_not_laws`, `Par.Rounds.not_laws_noRf`). Both at
  `n = 2` and `n = 4` (`swap_controls`).
* `swap_embed_value` (every `n` with disjoint writes): the identity embeds `swap n` in its
  last-write graph, so `Par.Rounds.value_of_embed`'s premises hold there; its conclusion gives
  race freedom and the mirrored read.
* `swap_sc_round_value`, an abstract-machine test: `Par.Rounds.sc_round_value` reached at the
  candidate of one hand-built PTX interleaving. `swapTr` lays out `swap 2`'s 24 events (by step,
  then worker; one-byte accesses, so `swapPos` is injective). Its candidate is SC-consistent
  (`swapTr_sc`), `swapPos` embeds `swap 2` in it (`swap_candEmbeds`, through `candEmbeds_of`,
  which GPUCoreTest/RoundsFrag.lean uses as well) and maps each barrier of `swap 2` into
  `Cand.BarSW` (`swap_barSW`). So the corollary's conclusion holds there: race freedom and the
  mirrored read. `swapTr` is not shown to be a candidate of a program (`Frag.Cands`); its labels
  are not FragProg's (its barriers have size 1 and it has no exit).
* An `example`: `Par.Rounds.value_of_embed` at an injective map with the program-order premise
  at every pair of steps (the statement before round 187) follows from the new one.
-/

@[expose] public section

namespace GPUCore.Par.Rounds.Test

/-- **The swap program** at `n` workers: two rounds; in each the worker `i` writes the location
`i`, then reads the location `n - 1 - i`. -/
def swap (n : ℕ) : Rounds ℕ where
  workers := n
  rounds := 2
  writes _ i := [i]
  reads _ i := [n - 1 - i]

/-- The write of the worker `i` in the round `r` of `swap n`. -/
def wrEv (n : ℕ) (r : Fin 2) (i : Fin n) : (swap n).Ev := ⟨r, i, .inl ⟨0, by simp [swap]⟩⟩

/-- The read of the worker `i` in the round `r` of `swap n`. -/
def rdEv (n : ℕ) (r : Fin 2) (i : Fin n) : (swap n).Ev :=
  ⟨r, i, .inr (.inr (.inr (.inl ⟨0, by simp [swap]⟩)))⟩

/-- **The writes of `swap n` are disjoint** at `n = 2` and `n = 4` (by `decide`). -/
theorem swap_disjoint : (swap 2).DisjointWrites ∧ (swap 4).DisjointWrites := by
  unfold DisjointWrites; decide

/-- **The swap program's value theorem** (for every `n` with disjoint writes, every reads-from
with the laws, with the barriers, and values `rv`, `wv`, `init` as in `Par.ExecGraph.par_value`):
the read of the worker `i` in the round `r` returns the value of the write of the worker `j` in
the round `r`, `j` the mirror `n - 1 - i` of `i` (`Par.Rounds.value`: that write is of the latest
round up to `r` that writes the location). -/
theorem swap_value {n : ℕ} (hD : (swap n).DisjointWrites)
    {rf : (swap n).Ev → (swap n).Ev → ℕ → Prop} (hL : ((swap n).execGraph true rf).Laws) {V : Type}
    (rv wv : (swap n).Ev → ℕ → V) (init : ℕ → V)
    (hv : ∀ w r ℓ, rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, (swap n).rloc r = some ℓ → (∀ w, ¬ rf w r ℓ) → rv r ℓ = init ℓ) (r : Fin 2)
    (i j : Fin n) (hj : (j : ℕ) = n - 1 - i) :
    rv (rdEv n r i) (n - 1 - i) = wv (wrEv n r j) (n - 1 - i) :=
  (value hD hL rv wv init hv hi (r := rdEv n r i) (ℓ := n - 1 - i) rfl).1 (wrEv n r j)
    (by show some (j : ℕ) = _; rw [hj]) le_rfl fun _ _ h => h

/-- **The last-write graph of `swap n` has the laws** at `n = 2` and `n = 4`
(`Par.Rounds.laws_lastRf`). -/
theorem swap_lastRf_laws : ((swap 2).execGraph true (swap 2).lastRf).Laws ∧
    ((swap 4).execGraph true (swap 4).lastRf).Laws :=
  ⟨laws_lastRf swap_disjoint.1, laws_lastRf swap_disjoint.2⟩

/-- No worker of `swap n` reads a location it writes when no worker is its own mirror. -/
theorem swap_own {n : ℕ} (hn : ∀ i < n, n - 1 - i ≠ i) (a b : (swap n).Ev) (ℓ : ℕ)
    (ha : (swap n).wloc a = some ℓ) (hb : (swap n).rloc b = some ℓ) : a.2.1 ≠ b.2.1 := by
  rcases a with ⟨r, i, j | _ | _ | _ | _ | _⟩ <;> simp [wloc] at ha
  rcases b with ⟨r', i', _ | _ | _ | j' | _ | _⟩ <;> simp [rloc] at hb
  intro h
  have h' : i = i' := h
  subst h'
  simp [swap] at ha hb
  exact hn i i.2 (by omega)

/-- **The negative control at `swap n`** (for every `n` at which no worker is its own mirror,
round `r`, and workers `i` and `j`, `j` in particular the mirror of `i`, whose write
`swap_value` gives with the barriers): with the barriers removed, the graph in which no read
reads from a write has the laws, and at it the values that every read returns the initial value
`0` and every write writes `1` meet `par_value`'s premises while the read of `i` in the round `r`
does not return the value of `j`'s write of the round (a stale read). -/
theorem swap_stale {n : ℕ} (hn : ∀ i < n, n - 1 - i ≠ i) (r : Fin 2) (i j : Fin n) :
    ((swap n).execGraph false fun _ _ _ => False).Laws ∧
    ¬ ∀ (rv wv : (swap n).Ev → ℕ → ℕ) (init : ℕ → ℕ),
      (∀ w r ℓ, ((swap n).execGraph false fun _ _ _ => False).rf w r ℓ → rv r ℓ = wv w ℓ) →
      (∀ r ℓ, (swap n).rloc r = some ℓ →
        (∀ w, ¬ ((swap n).execGraph false fun _ _ _ => False).rf w r ℓ) → rv r ℓ = init ℓ) →
      rv (rdEv n r i) (n - 1 - i) = wv (wrEv n r j) (n - 1 - i) :=
  ⟨laws_unsynced (swap_own hn), fun h =>
    Nat.zero_ne_one (h (fun _ _ => 0) (fun _ _ => 1) (fun _ => 0) (fun _ _ _ h => h.elim)
      fun _ _ _ _ => rfl)⟩

/-- **With the barriers, no read of `swap n` reads from nothing** (for every `n` and worker `i`
with mirror `j`): the graph with the barriers in which no read reads from a write has not the
laws, `j`'s write in the round `0` being ordered before `i`'s read in it by the first barrier
(`Par.Rounds.not_laws_noRf`). -/
theorem swap_noRf_not_laws {n : ℕ} (i j : Fin n) (hj : (j : ℕ) = n - 1 - i) :
    ¬ ((swap n).execGraph true fun _ _ _ => False).Laws :=
  not_laws_noRf (w := wrEv n 0 j) (r := rdEv n 0 i) (ℓ := n - 1 - i)
    (by show some (j : ℕ) = _; rw [hj]) rfl le_rfl

/-- **The controls at two sizes** (`n = 2` and `n = 4`, by `decide` for the mirrors): without the
barriers the no-reads-from graph has the laws, with them it has not. -/
theorem swap_controls :
    ((swap 2).execGraph false fun _ _ _ => False).Laws ∧
      ¬ ((swap 2).execGraph true fun _ _ _ => False).Laws ∧
    ((swap 4).execGraph false fun _ _ _ => False).Laws ∧
      ¬ ((swap 4).execGraph true fun _ _ _ => False).Laws :=
  ⟨(swap_stale (by decide) 0 0 1).1, swap_noRf_not_laws 0 1 rfl,
    (swap_stale (by decide) 0 0 3).1, swap_noRf_not_laws 0 3 rfl⟩

/-- **`value_of_embed` at the identity** (for every `n` with disjoint writes, values `rv`, `wv`,
`init` as in `par_value` at the last-write graph, round `r`, and workers `i` and `j`, `j` the
mirror of `i`): the identity embeds `swap n` in its last-write graph (`Par.Rounds.laws_lastRf`),
which is race free, and the read of `i` in the round `r` returns the value of `j`'s write of the
round. -/
theorem swap_embed_value {n : ℕ} (hD : (swap n).DisjointWrites) {V : Type}
    (rv wv : (swap n).Ev → ℕ → V) (init : ℕ → V)
    (hv : ∀ w r ℓ, (swap n).lastRf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, (swap n).rloc r = some ℓ → (∀ w, ¬ (swap n).lastRf w r ℓ) → rv r ℓ = init ℓ)
    (r : Fin 2) (i j : Fin n) (hj : (j : ℕ) = n - 1 - i) :
    ((swap n).execGraph true (swap n).lastRf).RaceFree ∧
      rv (rdEv n r i) (n - 1 - i) = wv (wrEv n r j) (n - 1 - i) := by
  have : Finite ((swap n).execGraph true (swap n).lastRf).E := inferInstanceAs (Finite (swap n).Ev)
  have h := value_of_embed (G := (swap n).execGraph true (swap n).lastRf) (f := id) hD
    (fun _ _ h => ⟨congrArg Sigma.fst h, congrArg (swap n).phase h⟩)
    (fun a _ => ⟨fun h => ⟨a, rfl, h⟩, fun ⟨_, h, h'⟩ => by subst h; exact h'⟩)
    (fun a _ => ⟨fun h => ⟨a, rfl, h⟩, fun ⟨_, h, h'⟩ => by subst h; exact h'⟩)
    (fun x _ h h' _ => .single (.inl ⟨⟨h, h'⟩, op_ne_copy x⟩))
    (fun _ _ h => .single (.inr (.inl ⟨rfl, h⟩))) (laws_lastRf hD)
    (fun a h => lt_irrefl a (lt_of_hb h)) rv wv init hv hi (y := rdEv n r i)
    (ℓ := (n - 1 - i : ℕ)) rfl
  exact ⟨h.1, h.2.1 (wrEv n r j) (by show some (j : ℕ) = _; exact congrArg some hj) le_rfl
    fun _ _ h => h⟩

/-! ## `sc_round_value` at a concrete candidate of `swap 2` -/

/-- The label of the position `p` of `swapTr`: the step `p % 12 / 2` (write, arrive, wait, read,
arrive, wait) of the worker `p % 2` (its thread) in the round `p / 12`. The write is of the byte
`p % 2` and the read of the byte `1 - p % 2`, one byte each, weak, CTA scope, device memory; the
arrives and waits are of the barrier 0 in the phase `2 * (p / 12)` (the first pair of a round) or
`2 * (p / 12) + 1` (the second). -/
def swapLab (p : Fin 24) : PTX.Label :=
  { kind := if (p : ℕ) % 12 / 2 = 0 then .write else if (p : ℕ) % 12 / 2 = 3 then .read
      else if (p : ℕ) % 12 / 2 % 3 = 1 then .barArrive else .barWait
    sem := .weak, scope := .cta, thread := (p : ℕ) % 2, cta := 0, cluster := 0, gpu := 0,
    proxy := none, addr := if (p : ℕ) % 12 / 2 = 0 then (p : ℕ) % 2 else 1 - (p : ℕ) % 2,
    size := 1, bar := 0, phase := 2 * ((p : ℕ) / 12) + (p : ℕ) % 12 / 2 / 3, mem := .device }

/-- A PTX interleaving of 24 events labelled by `lab`, with no dependency. -/
def swapTrOf (lab : Fin 24 → PTX.Label) : PTX.Interleaving where
  n := 24
  lab := lab
  dep _ _ := False
  sdep _ _ := False

/-- **`swap 2` as a PTX interleaving**: its 24 events in the order of step, then worker (the
position of the step `k` of the worker `i` in the round `r` is `12 * r + 2 * k + i`), labelled by
`swapLab`, with no dependency. -/
def swapTr : PTX.Interleaving := swapTrOf swapLab

/-- `swapTr` is valid: it has no dependency, and every arrive precedes in it each wait of its
barrier and phase (by `decide`). -/
theorem swapTr_valid : swapTr.Valid := by
  refine ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, ?_⟩
  intro a b h
  obtain ⟨h₁, h₂, -, h₄, -⟩ := h
  revert a b
  decide

/-- **`swapTr`'s candidate is SC-consistent** (`PTX.Interleaving.scConsistent_iff`): it has no
dependency. -/
theorem swapTr_sc : swapTr.toCand.SCConsistent :=
  (PTX.Interleaving.scConsistent_iff swapTr_valid).2 ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩

/-- The events of `swap 2` are finitely many (named, so that `decide` over them finds it). -/
instance swapFintype : Fintype (swap 2).Ev := inferInstance

/-- Equality of events of `swap 2` is decidable (named, as `swapFintype`). -/
instance swapDecEq : DecidableEq (swap 2).Ev := inferInstance

/-- The memory operations of `swapTr` access only the bytes 0 and 1 (by `decide`). -/
theorem swapLab_bytes : ∀ a : Fin 24, (swapLab a).addr + (swapLab a).size ≤ 2 := by decide

/-- The reads and writes of `swap 2` are of the locations 0 and 1 (by `decide`). -/
theorem swap_locs : ∀ x : (swap 2).Ev,
    ((swap 2).rloc x).getD 0 < 2 ∧ ((swap 2).wloc x).getD 0 < 2 := by decide

/-- The positions of `swap 2`'s events are below 24 (by `decide`). -/
theorem swapPos_lt : ∀ x : (swap 2).Ev, 2 * (swap 2).time x + (x.2.1 : ℕ) < 24 := by decide

/-- The position in `swapTr` of an event of `swap 2`: `2 * time + worker`. -/
def swapPos (x : (swap 2).Ev) : Fin 24 := ⟨2 * (swap 2).time x + (x.2.1 : ℕ), swapPos_lt x⟩

/-- The reads of `swapTr` of the bytes 0 and 1 are the images under `swapPos` of the reads of
`swap 2` of them (by `decide`). -/
theorem swap_rd : ∀ a : Fin 24, ∀ m : Fin 2, (swapLab a).IsRead ∧ (swapLab a).Byte m ↔
    ∃ x, swapPos x = a ∧ (swap 2).rloc x = some (m : ℕ) := by
  simp only [PTX.Label.IsRead, PTX.Label.IsWrite, PTX.Label.IsMem, PTX.Label.Byte]; decide

/-- The writes of `swapTr` of the bytes 0 and 1 are the images under `swapPos` of the writes of
`swap 2` of them (by `decide`). -/
theorem swap_wr : ∀ a : Fin 24, ∀ m : Fin 2, (swapLab a).IsWrite ∧ (swapLab a).Byte m ↔
    ∃ x, swapPos x = a ∧ (swap 2).wloc x = some (m : ℕ) := by
  simp only [PTX.Label.IsRead, PTX.Label.IsWrite, PTX.Label.IsMem, PTX.Label.Byte]; decide

/-- **A candidate embeds a round program, from facts about the bytes below `B`** (for every round
program `P` over bytes, candidate `X`, map `f` and bound `B`; `Par.Rounds.CandEmbeds`): each fiber
of `f` is of one round, one worker and one phase; the reads and writes of `X` of each byte below
`B` are the images under `f` of the reads and writes of `P` of it; `X` and `P` access no other
byte; and two steps of a worker in order with distinct images are in `X`'s program order. -/
theorem candEmbeds_of {P : Rounds ℕ} {X : PTX.Cand} {f : P.Ev → X.E} (B : ℕ)
    (hfib : ∀ x y, f x = f y → x.1 = y.1 ∧ x.2.1 = y.2.1 ∧ P.phase x = P.phase y)
    (hrd : ∀ a, ∀ m : Fin B, (X.lab a).IsRead ∧ (X.lab a).Byte m ↔
      ∃ x, f x = a ∧ P.rloc x = some (m : ℕ))
    (hwr : ∀ a, ∀ m : Fin B, (X.lab a).IsWrite ∧ (X.lab a).Byte m ↔
      ∃ x, f x = a ∧ P.wloc x = some (m : ℕ))
    (hb : ∀ a, (X.lab a).addr + (X.lab a).size ≤ B)
    (hloc : ∀ x : P.Ev, (P.rloc x).getD 0 < B ∧ (P.wloc x).getD 0 < B)
    (hpo : ∀ x y : P.Ev, x.2.1 = y.2.1 → P.Lt x y → f x ≠ f y → X.po (f x) (f y)) :
    CandEmbeds P X f where
  fiber := hfib
  rd a ℓ := by
    rcases lt_or_ge ℓ B with hℓ | hℓ
    · obtain ⟨m, rfl⟩ : ∃ m : Fin B, (m : ℕ) = ℓ := ⟨⟨ℓ, hℓ⟩, rfl⟩
      exact hrd a m
    · refine iff_of_false (fun h => ?_) (fun ⟨x, _, hx⟩ => ?_)
      · have h₁ : ℓ < (X.lab a).addr + (X.lab a).size := h.2.2.2
        have h₂ := hb a
        omega
      · have h₁ := (hloc x).1
        rw [hx, Option.getD_some] at h₁
        omega
  wr a ℓ := by
    rcases lt_or_ge ℓ B with hℓ | hℓ
    · obtain ⟨m, rfl⟩ : ∃ m : Fin B, (m : ℕ) = ℓ := ⟨⟨ℓ, hℓ⟩, rfl⟩
      exact hwr a m
    · refine iff_of_false (fun h => ?_) (fun ⟨x, _, hx⟩ => ?_)
      · have h₁ : ℓ < (X.lab a).addr + (X.lab a).size := h.2.2.2
        have h₂ := hb a
        omega
      · have h₁ := (hloc x).2
        rw [hx, Option.getD_some] at h₁
        omega
  po := hpo

/-- **`swapPos` embeds `swap 2` in `swapTr`'s candidate** (`Par.Rounds.CandEmbeds`, by
`candEmbeds_of` at the bound 2): it is injective, so each fiber is one event, the reads and
writes of the candidate at a byte are the images of the reads and writes of `swap 2` at that
byte, and worker order maps into program order (each by `decide`). -/
theorem swap_candEmbeds : CandEmbeds (swap 2) swapTr.toCand swapPos :=
  candEmbeds_of (X := swapTr.toCand) 2
    (fun x y h => by
      obtain rfl := (by decide : ∀ x y : (swap 2).Ev, swapPos x = swapPos y → x = y) x y h
      exact ⟨rfl, rfl, rfl⟩)
    swap_rd swap_wr swapLab_bytes swap_locs
    (fun x y h h' _ => (by decide : ∀ x y : (swap 2).Ev, x.2.1 = y.2.1 →
      (swap 2).time x < (swap 2).time y ∨
        (swap 2).time x = (swap 2).time y ∧ (swap 2).idx x < (swap 2).idx y →
      swapPos x < swapPos y ∧ (swapLab (swapPos x)).SameThread (swapLab (swapPos y))) x y h h')

/-- **The barriers of `swap 2` are barrier synchronization in `swapTr`'s candidate** (`Cand.BarSW`,
R-BAR-PHASE): an arrive of a round and the wait after it, of either worker, are of the barrier 0,
one phase and one CTA (by `decide`). -/
theorem swap_barSW (x y : (swap 2).Ev) (h : (swap 2).Bar x y) :
    swapTr.toCand.BarSW (swapPos x) (swapPos y) := by
  have h' : ∀ x y : (swap 2).Ev, x.1 = y.1 → (swap 2).phase x % 3 = 1 →
      (swap 2).phase y = (swap 2).phase x + 1 →
      (swapLab (swapPos x)).kind = .barArrive ∧ (swapLab (swapPos y)).kind = .barWait ∧
        (swapLab (swapPos x)).bar = (swapLab (swapPos y)).bar ∧
        (swapLab (swapPos x)).phase = (swapLab (swapPos y)).phase ∧
        (swapLab (swapPos x)).gpu = (swapLab (swapPos y)).gpu ∧
        (swapLab (swapPos x)).cluster = (swapLab (swapPos y)).cluster ∧
        (swapLab (swapPos x)).cta = (swapLab (swapPos y)).cta := by decide
  obtain ⟨h₁, h₂, h₃, h₄, h₅, h₆, h₇⟩ := h' x y h.1 h.2.1 h.2.2
  exact ⟨h₁, h₂, h₃, h₄, ⟨h₅, h₆⟩, h₇⟩

/-- **`sc_round_value` at `swapTr`'s candidate** (for all values `rv`, `wv`, `init` that agree with
its reads-from, the last write before the read in trace order, and with the initial value where a
read has none; round `r`, workers `i` and `j`, `j` the mirror `1 - i` of `i`): its premises hold at
`swapPos` (`swapTr_sc`, `swap_candEmbeds`, `swap_barSW`), so the candidate is race free under SC
order's synchronization (`Com`, `BarSW` or the Fence-SC order), and the read of `i` in the round
`r` returns the value of `j`'s write of the round. -/
theorem swap_sc_round_value {V : Type} (rv wv : Fin 24 → ℕ → V) (init : ℕ → V)
    (hv : ∀ w r ℓ, swapTr.LastWrite w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, (swapLab r).IsRead ∧ (swapLab r).Byte ℓ → (∀ w, ¬ swapTr.LastWrite w r ℓ) →
      rv r ℓ = init ℓ)
    (r : Fin 2) (i j : Fin 2) (hj : (j : ℕ) = 2 - 1 - i) :
    (candGraph swapTr.toCand fun a b =>
        swapTr.toCand.Com a b ∨ swapTr.toCand.BarSW a b ∨ swapTr.toCand.sc a b).RaceFree ∧
      rv (swapPos (rdEv 2 r i)) (2 - 1 - i) = wv (swapPos (wrEv 2 r j)) (2 - 1 - i) := by
  have h := sc_round_value (X := swapTr.toCand) swap_disjoint.1 swapTr_sc swap_candEmbeds
    swap_barSW rv wv init hv hi (y := rdEv 2 r i) (ℓ := (2 - 1 - i : ℕ)) rfl
  exact ⟨h.1, h.2.1 (wrEv 2 r j) (by show some (j : ℕ) = _; exact congrArg some hj) le_rfl
    fun _ _ h => h⟩

/-! ## The old embedding is the new one at an injective map -/

section

variable {A : Arch} {P : Rounds A.Loc} {G : ExecGraph A}

/-- **`value_of_embed` at an injective map** (the form before round 187, at which
a multibyte access cannot embed): an injective `f` has fibers of one event, and two steps of a
worker in order have distinct images. -/
example (hD : P.DisjointWrites) {f : P.Ev → G.E} (hf : Function.Injective f)
    (hrd : ∀ a ℓ, G.rd a ℓ ↔ ∃ x, f x = a ∧ P.rloc x = some ℓ)
    (hwr : ∀ a ℓ, G.wr a ℓ ↔ ∃ x, f x = a ∧ P.wloc x = some ℓ)
    (hpo : ∀ x y, x.2.1 = y.2.1 → P.Lt x y → G.Hb (f x) (f y))
    (hbar : ∀ x y, P.Bar x y → G.Hb (f x) (f y)) (hL : G.Laws) [Finite G.E]
    (hcyc : ∀ a, ¬ G.Hb a a) {V : Type} (rv wv : G.E → A.Loc → V) (init : A.Loc → V)
    (hv : ∀ w r ℓ, G.rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, G.rd r ℓ → (∀ w, ¬ G.rf w r ℓ) → rv r ℓ = init ℓ) {y : P.Ev} {ℓ : A.Loc}
    (hy : P.rloc y = some ℓ) :
    G.RaceFree ∧
    (∀ x, P.wloc x = some ℓ → (x.1 : ℕ) ≤ y.1 →
      (∀ x', P.wloc x' = some ℓ → (x'.1 : ℕ) ≤ y.1 → (x'.1 : ℕ) ≤ x.1) →
        rv (f y) ℓ = wv (f x) ℓ) ∧
    ((∀ x, P.wloc x = some ℓ → (y.1 : ℕ) < x.1) → rv (f y) ℓ = init ℓ) :=
  value_of_embed hD (fun x y h => by rw [hf h]; exact ⟨rfl, rfl⟩) hrd hwr
    (fun x y h h' _ => hpo x y h h') hbar hL hcyc rv wv init hv hi hy

end

end GPUCore.Par.Rounds.Test
