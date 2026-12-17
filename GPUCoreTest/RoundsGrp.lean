module

public import GPUCore.Rounds

/-! # Round programs with group barriers: the graph, two programs, and the control

Tests of GPUCore/Rounds.lean's `Par.Rounds.roundOrder_of_gembed` and `Par.Rounds.value_of_gembed`, the round value theorem for programs whose barriers are not all-worker.

* `gGraph P grp rf`: the execution graph of the round program `P` whose barrier at the time `t`
  joins only the workers of one group `grp t i` (`Par.Rounds.execGraph true rf` but for the
  synchronization edges and the waiting, from an arrival to a wait of the barrier only when the
  two workers have one group there). `ghb_mono`: its happens-before is in that of the program's
  graph with every barrier, so it completes (`lt_of_ghb`) and the last-write graph has the laws
  (`glaws_lastRf`). `ghb_grp`: when the groups are the same at every barrier, happens-before stays
  in a group.
* `gorder`, `gvalue` (every program with disjoint writes and every `grp` with the premises on the
  groups): the identity embeds `P` in `gGraph P grp rf`, so it is ordered in rounds and, at every
  reads-from with the laws, race free with the round value theorem (`roundOrder_of_gembed`,
  `value_of_gembed`).
* `grpR n`: `2 n + 1` workers, two rounds; in each round the worker `i` writes the location `i`
  and then reads the location `i + 1 - 2 (i % 2)`, its mate's (`i + 1` for an even `i`, `i - 1`
  for an odd one); the groups `pgrp` are the pairs `{2 k, 2 k + 1}` and the worker `2 n` alone
  (it takes no barrier, and reads the location `2 n + 1`, which no worker writes). At `n ≥ 1` no
  barrier is all-worker: `grpR_not_all`, the graph does not order the last worker's arrival
  before the first worker's wait, so `value_of_embed`'s barrier premise fails at the identity.
* Positive, every `n` (`grpR_value`): at every reads-from with the laws of `gGraph (grpR n) pgrp`,
  the read of a worker of a pair returns the value of its mate's write of the round, and the read
  of the worker `2 n` the initial value. `grpR_disjoint` and `grpR_lastRf_laws` (every `n`, shift
  197; at `n = 1` and `n = 2` only before): the writes are disjoint and the last-write graph has
  the laws, so `grpR_value` is about at least one graph at every `n`; at `n = 1` (three workers)
  and `n = 2` (five) the read of the worker `0` returns the worker `1`'s write (`grpR_mate`).
* Negative, every `n ≥ 1`: `cgrp` removes the barrier of the pair `{0, 1}`
  (the workers `0` and `1` each alone, every other pair kept). At it the graph whose reads-from is
  the last write for the reads of the workers from `2` on and none for those of `0` and `1`
  (`crf`) has the laws, and the read of the worker `0` need not return the worker `1`'s write
  (`grpR_stale`); with the pair's barrier (`pgrp`) that graph has not the laws
  (`grpR_crf_not_laws`). Both at `n = 1` and `n = 2` (`grpR_controls`).
* `example`s: round 196's `grpR_disjoint` and `grpR_lastRf_laws` at `n = 1` and `n = 2`; the
  statements of `Par.Rounds.hb_bar₁`, `Par.Rounds.hb_of_embed` and `Par.Rounds.eq_or_hb_of_embed`,
  deleted from GPUCore/Rounds.lean in round 196 (unused once `roundOrder` and
  `roundOrder_of_embed` were corollaries of `roundOrder_of_gembed`), the first with its proof, the
  other two `Par.Rounds.hb_map` at `G`'s happens-before and at equality or it.
-/

@[expose] public section

namespace GPUCore.Par.Rounds.GrpTest

/-! ## The graph of a program with group barriers -/

section Graph

variable {Loc : Type} (P : Rounds Loc)

/-- **The execution graph of a round program with group barriers** at the reads-from `rf` (every
`rf`) and the groups `grp`: `Par.Rounds.execGraph true rf` but for the synchronization edges and
the waiting, which go from an arrival at a barrier to a wait on it (`Bar`) only when the two
workers have one group `grp t i` at it, `t` the time of the arrival. -/
def gGraph (grp : ℕ → ℕ → ℕ) (rf : P.Ev → P.Ev → Loc → Prop) : ExecGraph (arch Loc) where
  E := P.Ev
  worker a := (a.2.1 : ℕ)
  op := P.op
  space _ := ()
  rd a ℓ := P.rloc a = some ℓ
  wr a ℓ := P.wloc a = some ℓ
  rf := rf
  po a b := a.2.1 = b.2.1 ∧ P.Lt a b
  sync a b := P.Bar a b ∧ grp (P.time a) a.2.1 = grp (P.time a) b.2.1
  dep _ _ := False
  waitsFor a b := P.Bar a b ∧ grp (P.time a) a.2.1 = grp (P.time a) b.2.1
  cover _ _ := False

variable {P}

/-- The happens-before of the graph with group barriers is in that of the program's graph with
every barrier (for every program, groups and reads-from). -/
theorem ghb_mono {grp : ℕ → ℕ → ℕ} {rf : P.Ev → P.Ev → Loc → Prop} {a b : P.Ev}
    (h : (gGraph P grp rf).Hb a b) : (P.execGraph true rf).Hb a b := by
  have step : ∀ x y, (gGraph P grp rf).HbStep x y → (P.execGraph true rf).HbStep x y :=
    fun x y h => by
      rcases h with h | h | h
      exacts [.inl h, .inr (.inl ⟨rfl, h.1⟩), h.elim]
  induction h with
  | single h => exact .single (step _ _ h)
  | tail _ h ih => exact .tail ih (step _ _ h)

/-- Happens-before of the graph with group barriers goes forwards in `Lt`. -/
theorem lt_of_ghb {grp : ℕ → ℕ → ℕ} {rf : P.Ev → P.Ev → Loc → Prop} {a b : P.Ev}
    (h : (gGraph P grp rf).Hb a b) : P.Lt a b :=
  lt_of_hb (ghb_mono h)

/-- **Happens-before stays in a group** when every barrier has the groups `g` (for every
program, `g` and reads-from). -/
theorem ghb_grp {grp : ℕ → ℕ → ℕ} (g : ℕ → ℕ) (hg : ∀ t i, grp t i = g i)
    {rf : P.Ev → P.Ev → Loc → Prop} {a b : P.Ev} (h : (gGraph P grp rf).Hb a b) :
    g a.2.1 = g b.2.1 := by
  induction h with
  | single h =>
    rcases h with h | h | h
    exacts [by rw [h.1.1], (hg _ _).symm.trans (h.2.trans (hg _ _)), h.elim]
  | tail _ h ih =>
    rcases h with h | h | h
    exacts [by rw [ih, h.1.1], ih.trans ((hg _ _).symm.trans (h.2.trans (hg _ _))), h.elim]

/-- **The last-write graph with group barriers has the laws** (for every program with disjoint
writes and every groups): those of `Par.Rounds.laws_lastRf`, its happens-before being in that of
the program's graph with every barrier (`ghb_mono`). -/
theorem glaws_lastRf (grp : ℕ → ℕ → ℕ) (hD : P.DisjointWrites) :
    (gGraph P grp P.lastRf).Laws := by
  have hF := laws_lastRf hD
  refine ⟨fun w r ℓ h => hF.rfWf w r ℓ h, fun w r ℓ hH hw hr => ?_,
    fun w r ℓ h hH => hF.noFuture w r ℓ h (ghb_mono hH)⟩
  obtain ⟨h1, h2⟩ := hF.publishes w r ℓ (ghb_mono hH) hw hr
  exact ⟨h1, fun w₀ h₀ h₀' => h2 w₀ h₀ (ghb_mono h₀')⟩

/-- **The graph with group barriers is ordered in rounds** (for every program with disjoint
writes and every groups `grp` with the premises on the groups of `roundOrder_of_gembed`, and
every reads-from): `roundOrder_of_gembed` at the identity. -/
theorem gorder (grp : ℕ → ℕ → ℕ) (hD : P.DisjointWrites)
    (hloc₀ : ∀ x y : P.Ev, ∀ ℓ, P.wloc x = some ℓ → (P.wloc y = some ℓ ∨ P.rloc y = some ℓ) →
      (x.1 : ℕ) ≤ y.1 → grp (6 * x.1 + 1) x.2.1 = grp (6 * x.1 + 1) y.2.1)
    (hloc₁ : ∀ x y : P.Ev, ∀ ℓ, P.rloc x = some ℓ → P.wloc y = some ℓ → (x.1 : ℕ) < y.1 →
      grp (6 * x.1 + 4) x.2.1 = grp (6 * x.1 + 4) y.2.1)
    (rf : P.Ev → P.Ev → Loc → Prop) :
    (gGraph P grp rf).RoundOrder fun a => (a.1 : ℕ) :=
  roundOrder_of_gembed (G := gGraph P grp rf) (f := id) (rnd := fun a => (a.1 : ℕ)) grp hD
    hloc₀ hloc₁ (fun _ _ h => ⟨congrArg Sigma.fst h, congrArg P.phase h⟩) (fun _ => rfl)
    (fun a _ => ⟨fun h => ⟨a, rfl, h⟩, fun ⟨_, h, h'⟩ => by subst h; exact h'⟩)
    (fun a _ => ⟨fun h => ⟨a, rfl, h⟩, fun ⟨_, h, h'⟩ => by subst h; exact h'⟩)
    (fun x _ h h' _ => .single (.inl ⟨⟨h, h'⟩, op_ne_copy x⟩))
    fun _ _ h hg => .single (.inr (.inl ⟨h, hg⟩))

/-- **The round value theorem with group barriers, at the program's own graph** (for every
program with disjoint writes, every groups `grp` with the premises on the groups, every
reads-from with the laws of `gGraph P grp rf`, and values `rv`, `wv`, `init` as in
`Par.ExecGraph.par_value`): the graph is race free, and a read `r` of `ℓ` returns the value of
the write of `ℓ` in the latest round up to `r.1` that writes `ℓ`, and `init ℓ` when no round up
to `r.1` writes it. `value_of_gembed` at the identity. -/
theorem gvalue (grp : ℕ → ℕ → ℕ) (hD : P.DisjointWrites)
    (hloc₀ : ∀ x y : P.Ev, ∀ ℓ, P.wloc x = some ℓ → (P.wloc y = some ℓ ∨ P.rloc y = some ℓ) →
      (x.1 : ℕ) ≤ y.1 → grp (6 * x.1 + 1) x.2.1 = grp (6 * x.1 + 1) y.2.1)
    (hloc₁ : ∀ x y : P.Ev, ∀ ℓ, P.rloc x = some ℓ → P.wloc y = some ℓ → (x.1 : ℕ) < y.1 →
      grp (6 * x.1 + 4) x.2.1 = grp (6 * x.1 + 4) y.2.1)
    {rf : P.Ev → P.Ev → Loc → Prop} (hL : (gGraph P grp rf).Laws) {V : Type}
    (rv wv : P.Ev → Loc → V) (init : Loc → V) (hv : ∀ w r ℓ, rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, P.rloc r = some ℓ → (∀ w, ¬ rf w r ℓ) → rv r ℓ = init ℓ) {r : P.Ev} {ℓ : Loc}
    (hr : P.rloc r = some ℓ) :
    (gGraph P grp rf).RaceFree ∧
    (∀ w, P.wloc w = some ℓ → (w.1 : ℕ) ≤ r.1 →
      (∀ w', P.wloc w' = some ℓ → (w'.1 : ℕ) ≤ r.1 → (w'.1 : ℕ) ≤ w.1) → rv r ℓ = wv w ℓ) ∧
    ((∀ w, P.wloc w = some ℓ → (r.1 : ℕ) < w.1) → rv r ℓ = init ℓ) := by
  have : Finite (gGraph P grp rf).E := inferInstanceAs (Finite P.Ev)
  exact value_of_gembed (G := gGraph P grp rf) (f := id) grp hD hloc₀ hloc₁
    (fun _ _ h => ⟨congrArg Sigma.fst h, congrArg P.phase h⟩)
    (fun a _ => ⟨fun h => ⟨a, rfl, h⟩, fun ⟨_, h, h'⟩ => by subst h; exact h'⟩)
    (fun a _ => ⟨fun h => ⟨a, rfl, h⟩, fun ⟨_, h, h'⟩ => by subst h; exact h'⟩)
    (fun x _ h h' _ => .single (.inl ⟨⟨h, h'⟩, op_ne_copy x⟩))
    (fun _ _ h hg => .single (.inr (.inl ⟨h, hg⟩))) hL
    (fun a h => lt_irrefl a (lt_of_ghb h)) rv wv init hv hi hr

end Graph

/-! ## Pairs and a lone worker -/

/-- **The pair program** at `2 n + 1` workers: two rounds; in each the worker `i` writes the
location `i`, then reads the location `i + 1 - 2 (i % 2)` (its mate's: `i + 1` for an even `i`,
`i - 1` for an odd one; for the worker `2 n`, the location `2 n + 1`, which no worker writes). -/
def grpR (n : ℕ) : Rounds ℕ where
  workers := 2 * n + 1
  rounds := 2
  writes _ i := [i]
  reads _ i := [i + 1 - 2 * (i % 2)]

/-- The groups of `grpR n`: the pairs `{2 k, 2 k + 1}`, the worker `2 n` alone, at every
barrier. -/
def pgrp (_ i : ℕ) : ℕ := i / 2

/-- The write of the worker `i` in the round `r` of `grpR n`. -/
def gWr (n : ℕ) (r : Fin 2) (i : Fin (2 * n + 1)) : (grpR n).Ev :=
  ⟨r, i, .inl ⟨0, by simp [grpR]⟩⟩

/-- The read of the worker `i` in the round `r` of `grpR n`. -/
def gRd (n : ℕ) (r : Fin 2) (i : Fin (2 * n + 1)) : (grpR n).Ev :=
  ⟨r, i, .inr (.inr (.inr (.inl ⟨0, by simp [grpR]⟩)))⟩

/-- **The writes of `grpR n` are disjoint** (for every `n`): in each round the worker `i` writes
the location `i` alone, so the writes in worker order are `0, 1, …, 2 n`. -/
theorem grpR_disjoint (n : ℕ) : (grpR n).DisjointWrites := fun _ _ => by
  show ((List.range (2 * n + 1)).flatMap fun i => [i]).Nodup
  rw [List.flatMap_singleton']
  exact List.nodup_range

/-- A write of `grpR n` is of the location of its worker (for every `n`). -/
theorem grpR_wloc {n : ℕ} {x : (grpR n).Ev} {ℓ : ℕ} (h : (grpR n).wloc x = some ℓ) :
    (x.2.1 : ℕ) = ℓ := by
  rcases x with ⟨_, i, j | _ | _ | _ | _ | _⟩ <;> simp [wloc] at h
  simp [grpR] at h
  omega

/-- A read of `grpR n` is of the location of its worker's mate (for every `n`). -/
theorem grpR_rloc {n : ℕ} {x : (grpR n).Ev} {ℓ : ℕ} (h : (grpR n).rloc x = some ℓ) :
    (x.2.1 : ℕ) + 1 - 2 * ((x.2.1 : ℕ) % 2) = ℓ := by
  rcases x with ⟨_, i, _ | _ | _ | j | _ | _⟩ <;> simp [rloc] at h
  simp [grpR] at h
  omega

/-- The accesses of a location in `grpR n` are of one pair (for every `n`). -/
theorem grpR_pair {n : ℕ} {x y : (grpR n).Ev} {ℓ : ℕ} (hx : (grpR n).wloc x = some ℓ)
    (hy : (grpR n).wloc y = some ℓ ∨ (grpR n).rloc y = some ℓ) :
    (x.2.1 : ℕ) / 2 = (y.2.1 : ℕ) / 2 := by
  have h1 := grpR_wloc hx
  rcases hy with hy | hy
  · have h2 := grpR_wloc hy
    omega
  · have h2 := grpR_rloc hy
    omega

/-- The first premise on the groups at `grpR n` and `pgrp` (for every `n`). -/
theorem grpR_loc₀ (n : ℕ) : ∀ x y : (grpR n).Ev, ∀ ℓ, (grpR n).wloc x = some ℓ →
    ((grpR n).wloc y = some ℓ ∨ (grpR n).rloc y = some ℓ) →
    (x.1 : ℕ) ≤ y.1 → pgrp (6 * x.1 + 1) x.2.1 = pgrp (6 * x.1 + 1) y.2.1 :=
  fun _ _ _ hx hy _ => grpR_pair hx hy

/-- The second premise on the groups at `grpR n` and `pgrp` (for every `n`). -/
theorem grpR_loc₁ (n : ℕ) : ∀ x y : (grpR n).Ev, ∀ ℓ, (grpR n).rloc x = some ℓ →
    (grpR n).wloc y = some ℓ → (x.1 : ℕ) < y.1 →
    pgrp (6 * x.1 + 4) x.2.1 = pgrp (6 * x.1 + 4) y.2.1 :=
  fun _ _ _ hx hy _ => (grpR_pair hy (.inr hx)).symm

/-- **The pair program's value theorem** (for every `n`, every reads-from
with the laws of the graph with the pairs' barriers, and values `rv`, `wv`, `init` as in
`par_value`): the read of the worker `i` in the round `r` returns the value of the write of the
worker `j` in the round `r` when `j` is the mate `i + 1 - 2 (i % 2)` (`gvalue`), and the initial
value when no worker is (the worker `2 n`). -/
theorem grpR_value {n : ℕ} {rf : (grpR n).Ev → (grpR n).Ev → ℕ → Prop}
    (hL : (gGraph (grpR n) pgrp rf).Laws)
    {V : Type} (rv wv : (grpR n).Ev → ℕ → V) (init : ℕ → V)
    (hv : ∀ w r ℓ, rf w r ℓ → rv r ℓ = wv w ℓ)
    (hi : ∀ r ℓ, (grpR n).rloc r = some ℓ → (∀ w, ¬ rf w r ℓ) → rv r ℓ = init ℓ) (r : Fin 2)
    (i : Fin (2 * n + 1)) :
    (∀ j : Fin (2 * n + 1), (j : ℕ) = (i : ℕ) + 1 - 2 * ((i : ℕ) % 2) →
      rv (gRd n r i) ((i : ℕ) + 1 - 2 * ((i : ℕ) % 2)) =
        wv (gWr n r j) ((i : ℕ) + 1 - 2 * ((i : ℕ) % 2))) ∧
    ((i : ℕ) = 2 * n →
      rv (gRd n r i) ((i : ℕ) + 1 - 2 * ((i : ℕ) % 2)) =
        init ((i : ℕ) + 1 - 2 * ((i : ℕ) % 2))) := by
  have h := gvalue pgrp (grpR_disjoint n) (grpR_loc₀ n) (grpR_loc₁ n) hL rv wv init hv hi
    (r := gRd n r i) (ℓ := (i : ℕ) + 1 - 2 * ((i : ℕ) % 2)) rfl
  refine ⟨fun j hj => h.2.1 (gWr n r j) (by show some (j : ℕ) = _; rw [hj]) le_rfl
    fun _ _ h => h, fun hi2 => h.2.2 fun w hw => ?_⟩
  have h1 := grpR_wloc hw
  have hk : (w.2.1 : ℕ) < 2 * n + 1 := w.2.1.isLt
  omega

/-- **The last-write graph of `grpR n` with the pairs' barriers has the laws** (for every `n`;
`glaws_lastRf` at `grpR_disjoint`). -/
theorem grpR_lastRf_laws (n : ℕ) : (gGraph (grpR n) pgrp (grpR n).lastRf).Laws :=
  glaws_lastRf pgrp (grpR_disjoint n)

/-- **A cross-worker read at both sizes** (`n = 1` and `n = 2`, each round `r`, values as in
`par_value` at the last-write graph with the pairs' barriers, which has the laws): the read of
the worker `0` returns the value of the worker `1`'s write of the round (`grpR_value`). -/
theorem grpR_mate {V : Type} (r : Fin 2) :
    (∀ (rv wv : (grpR 1).Ev → ℕ → V) (init : ℕ → V),
      (∀ w r ℓ, (grpR 1).lastRf w r ℓ → rv r ℓ = wv w ℓ) →
      (∀ r ℓ, (grpR 1).rloc r = some ℓ → (∀ w, ¬ (grpR 1).lastRf w r ℓ) → rv r ℓ = init ℓ) →
      rv (gRd 1 r 0) 1 = wv (gWr 1 r 1) 1) ∧
    (∀ (rv wv : (grpR 2).Ev → ℕ → V) (init : ℕ → V),
      (∀ w r ℓ, (grpR 2).lastRf w r ℓ → rv r ℓ = wv w ℓ) →
      (∀ r ℓ, (grpR 2).rloc r = some ℓ → (∀ w, ¬ (grpR 2).lastRf w r ℓ) → rv r ℓ = init ℓ) →
      rv (gRd 2 r 0) 1 = wv (gWr 2 r 1) 1) :=
  ⟨fun rv wv init hv hi =>
    (grpR_value (grpR_lastRf_laws 1) rv wv init hv hi r 0).1 1 rfl,
   fun rv wv init hv hi => (grpR_value (grpR_lastRf_laws 2) rv wv init hv hi r 0).1 1 rfl⟩

/-- **No barrier of `grpR n` is all-worker** (for every `n ≥ 1` and reads-from): the graph with
the pairs' barriers does not order the arrival of the worker `2 n` at the first barrier of the
round `0` before the wait of the worker `0` on it, so `value_of_embed`'s premise that every
barrier is in happens-before fails at the identity (`ghb_grp`: `0 / 2 ≠ 2 n / 2`). -/
theorem grpR_not_all {n : ℕ} (hn : 1 ≤ n) (rf : (grpR n).Ev → (grpR n).Ev → ℕ → Prop) :
    ¬ ∀ x y, (grpR n).Bar x y → (gGraph (grpR n) pgrp rf).Hb x y := by
  intro h
  have := ghb_grp (grp := pgrp) (pgrp 0) (fun _ _ => rfl)
    (h ⟨(0 : Fin 2), ⟨2 * n, by simp [grpR]⟩, .inr (.inl ())⟩
      ⟨(0 : Fin 2), ⟨0, by simp [grpR]⟩, .inr (.inr (.inl ()))⟩
      ⟨rfl, by simp [phase], by simp [phase]⟩)
  have h' : 2 * n / 2 = 0 / 2 := this
  omega

/-! ## The control: the pair `{0, 1}` without its barrier -/

/-- The groups without the barrier of the pair `{0, 1}`: the workers `0` and `1` each alone, the
other pairs and the worker `2 n` as in `pgrp`. -/
def cgrp (_ i : ℕ) : ℕ := if i < 2 then i else i / 2 + 2

/-- The reads-from of the control: the last write (`lastRf`) for the reads of the workers from
`2` on, none for those of the workers `0` and `1`. -/
def crf (n : ℕ) (w r : (grpR n).Ev) (ℓ : ℕ) : Prop := (grpR n).lastRf w r ℓ ∧ 2 ≤ (r.2.1 : ℕ)

/-- **Without the pair's barrier the control graph has the laws** (for every `n`): its reads-from
is in the last write's, so `laws_lastRf` gives every law but the publishing law at the reads of
the workers `0` and `1`; at those no write of their location happens before them,
happens-before staying in a group (`ghb_grp`) and the worker `0` or `1` being alone and reading
its mate's location, not its own. -/
theorem grpR_crf_laws (n : ℕ) : (gGraph (grpR n) cgrp (crf n)).Laws := by
  have hF := laws_lastRf (grpR_disjoint n)
  refine ⟨fun w r ℓ h => hF.rfWf w r ℓ h.1, fun w r ℓ hH hw hr => ?_,
    fun w r ℓ h hH => hF.noFuture w r ℓ h.1 (ghb_mono hH)⟩
  by_cases h2 : 2 ≤ (r.2.1 : ℕ)
  · obtain ⟨⟨w₀, h₀⟩, h'⟩ := hF.publishes w r ℓ (ghb_mono hH) hw hr
    exact ⟨⟨w₀, h₀, h2⟩, fun w₁ h₁ hH₁ => h' w₁ h₁.1 (ghb_mono hH₁)⟩
  · exfalso
    have h1 := grpR_wloc (show (grpR n).wloc w = some ℓ from hw)
    have h3 := grpR_rloc (show (grpR n).rloc r = some ℓ from hr)
    have hg : cgrp 0 w.2.1 = cgrp 0 r.2.1 := ghb_grp (grp := cgrp) (cgrp 0) (fun _ _ => rfl) hH
    unfold cgrp at hg
    split_ifs at hg <;> omega

/-- **The negative control at `grpR n`** (for every `n ≥ 1` and round `r`):
without the barrier of the pair `{0, 1}` the graph with the reads-from `crf` has the laws, and at
it the values that a read with a write to read from returns `1`, one with none the initial value
`0`, and every write writes `1` meet `par_value`'s premises while the read of the worker `0` in
the round `r` does not return the value of the worker `1`'s write of the round (a stale read),
which `grpR_value` gives with the barrier. -/
theorem grpR_stale {n : ℕ} (hn : 1 ≤ n) (r : Fin 2) :
    (gGraph (grpR n) cgrp (crf n)).Laws ∧
    ¬ ∀ (rv wv : (grpR n).Ev → ℕ → ℕ) (init : ℕ → ℕ),
      (∀ w r ℓ, (gGraph (grpR n) cgrp (crf n)).rf w r ℓ → rv r ℓ = wv w ℓ) →
      (∀ r ℓ, (grpR n).rloc r = some ℓ →
        (∀ w, ¬ (gGraph (grpR n) cgrp (crf n)).rf w r ℓ) → rv r ℓ = init ℓ) →
      rv (gRd n r ⟨0, by omega⟩) 1 = wv (gWr n r ⟨1, by omega⟩) 1 := by
  refine ⟨grpR_crf_laws n, fun h => ?_⟩
  classical
  have h0 := h (fun r ℓ => if ∃ w, crf n w r ℓ then 1 else 0) (fun _ _ => 1) (fun _ => 0)
    (fun w r ℓ hw => ite_eq_left ⟨w, hw⟩) fun r ℓ _ hn => ite_eq_right fun ⟨w, hw⟩ => hn w hw
  have hno : ¬ ∃ w, crf n w (gRd n r ⟨0, by omega⟩) 1 := fun ⟨_, _, h2⟩ =>
    absurd h2 (by show ¬ 2 ≤ 0; omega)
  have h1 : (if ∃ w, crf n w (gRd n r ⟨0, by omega⟩) 1 then 1 else 0) = 1 := h0
  rw [ite_eq_right hno] at h1
  exact Nat.zero_ne_one h1

/-- **With the pair's barrier the control's reads-from has not the laws** (for every `n ≥ 1`):
in the graph with the pairs' barriers the worker `1`'s write in the round `0` happens before the
worker `0`'s read of its location (`gorder`), which `crf` gives no write to read from. -/
theorem grpR_crf_not_laws {n : ℕ} (hn : 1 ≤ n) :
    ¬ (gGraph (grpR n) pgrp (crf n)).Laws := by
  intro hL
  have hH := (gorder pgrp (grpR_disjoint n) (grpR_loc₀ n) (grpR_loc₁ n) (crf n)).wr_hb_rd
    (gWr n 0 ⟨1, by omega⟩) (gRd n 0 ⟨0, by omega⟩) (1 : ℕ) rfl rfl le_rfl
  obtain ⟨⟨_, _, h2⟩, -⟩ := hL.publishes _ _ (1 : ℕ) hH rfl rfl
  exact absurd h2 (by show ¬ 2 ≤ 0; omega)

/-- **The controls at two sizes** (`n = 1` and `n = 2`): without the pair's barrier the control
graph has the laws, with it it has not. -/
theorem grpR_controls :
    (gGraph (grpR 1) cgrp (crf 1)).Laws ∧ ¬ (gGraph (grpR 1) pgrp (crf 1)).Laws ∧
    (gGraph (grpR 2) cgrp (crf 2)).Laws ∧ ¬ (gGraph (grpR 2) pgrp (crf 2)).Laws :=
  ⟨grpR_crf_laws 1, grpR_crf_not_laws le_rfl, grpR_crf_laws 2, grpR_crf_not_laws (by omega)⟩

/-! ## The statements of round 196 at two sizes -/

/-- `grpR_disjoint` of round 196, at `n = 1` and `n = 2`: `grpR_disjoint` at both. -/
example : (grpR 1).DisjointWrites ∧ (grpR 2).DisjointWrites := ⟨grpR_disjoint 1, grpR_disjoint 2⟩

/-- `grpR_lastRf_laws` of round 196, at `n = 1` and `n = 2`: `grpR_lastRf_laws` at both. -/
example : (gGraph (grpR 1) pgrp (grpR 1).lastRf).Laws ∧
    (gGraph (grpR 2) pgrp (grpR 2).lastRf).Laws :=
  ⟨grpR_lastRf_laws 1, grpR_lastRf_laws 2⟩

/-! ## The statements deleted from GPUCore/Rounds.lean in round 196 -/

section Deleted

variable {Loc : Type} {P : Rounds Loc}

/-- `Par.Rounds.hb_bar₁` (deleted in round 196): the second barrier of the round `ρ` orders
every event before it in time before every event after it. -/
example {rf : P.Ev → P.Ev → Loc → Prop} {a b : P.Ev} (ρ : Fin P.rounds)
    (ha : P.time a < 6 * ρ + 4) (hb : 6 * ρ + 5 < P.time b) : (P.execGraph true rf).Hb a b :=
  hb_of_bar (ar := ⟨ρ, a.2.1, .inr (.inr (.inr (.inr (.inl ()))))⟩)
    (wt := ⟨ρ, b.2.1, .inr (.inr (.inr (.inr (.inr ()))))⟩) rfl
    (.inl ha) ⟨rfl, by simp [phase], by simp [phase]⟩ rfl (.inl hb)

end Deleted

section DeletedEmbed

variable {A : Arch} {P : Rounds A.Loc} {G : ExecGraph A}

/-- `Par.Rounds.hb_of_embed` (deleted in round 196): happens-before goes along a map that keeps
program order and the barriers. `hb_map` at `G`'s happens-before. -/
example {f : P.Ev → G.E} {rf : P.Ev → P.Ev → A.Loc → Prop}
    (hpo : ∀ x y, x.2.1 = y.2.1 → P.Lt x y → G.Hb (f x) (f y))
    (hbar : ∀ x y, P.Bar x y → G.Hb (f x) (f y)) {x y : P.Ev} (h : (P.execGraph true rf).Hb x y) :
    G.Hb (f x) (f y) :=
  hb_map (S := G.Hb) (fun _ _ _ => Relation.TransGen.trans) hpo hbar h

/-- `Par.Rounds.eq_or_hb_of_embed` (deleted in round 196): happens-before goes along a map that
keeps program order at distinct images and the barriers. `hb_map` at equality or `G`'s
happens-before. -/
example {f : P.Ev → G.E} {rf : P.Ev → P.Ev → A.Loc → Prop}
    (hpo : ∀ x y, x.2.1 = y.2.1 → P.Lt x y → f x ≠ f y → G.Hb (f x) (f y))
    (hbar : ∀ x y, P.Bar x y → G.Hb (f x) (f y)) {x y : P.Ev} (h : (P.execGraph true rf).Hb x y) :
    f x = f y ∨ G.Hb (f x) (f y) :=
  hb_map (S := fun a b => a = b ∨ G.Hb a b) (fun _ _ _ h h' => by
      rcases h with rfl | h <;> rcases h' with rfl | h'
      exacts [.inl rfl, .inr h', .inr h, .inr (h.trans h')])
    (fun x y h h' => (em (f x = f y)).imp_right (hpo x y h h')) (fun x y h => .inr (hbar x y h)) h

end DeletedEmbed

end GPUCore.Par.Rounds.GrpTest
