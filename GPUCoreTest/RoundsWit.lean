module

public import GPUCoreTest.RoundsFrag

/-! # The lockstep witness of the round programs of four-byte words

GPUCoreTest/RoundsFrag.lean's round program of four-byte words `xR n k wa ra` and its fragment
program `xQ md n k wa ra B`, at the candidates of `Frag.Cands` and at the lockstep candidate
`xT md n k wa ra B` (`lockN`, at the launch `ringL n` of one CTA of `n` threads).

* Race freedom (every `n`, `k`, `wa`, `ra` and `B`, `md` 1 or 2, every launch and every candidate
  in `Frag.Cands` of `xQ md n k wa ra B`, where `xR n k wa ra` has `Par.Rounds.DisjointWrites`):
  two conflicting events are ordered by the rf-free order `Cand.RfFree` (`x_rfFree`: GPUCore's
  `Par.Rounds.roundOrder_of_embed` at `candGraph X X.RfFree`, `embed_rfFree`; a fenced barrier's
  `Cand.HsaBarSync` lies in it, `hsaBarSync_rfFree`), so the candidate has no PTX95 data race at
  any fence proxy and causality shape (`x_noRace`).
* The witness (part 2): at every `n`, `k`, `wa`, `ra` and `B` with `md` 1 or 2, words
  that are multiples of four below `B`, and `DisjointWrites` (the premise of `x_ptx95_all`,
  `x_sc_all` and `x_hsa_all`: distinct workers' writes disjoint within each round; a worker may
  write one word in several rounds), the lockstep candidate is in `Frag.Cands`, SC-consistent,
  allowed by the HSA model and by PTX95 at every option (`x_lin_disj`). `x_disj` gives
  `DisjointWrites` from words of distinct workers disjoint within each round (B301), and
  `x_lin_all` (its statement kept, words of distinct rounds or workers disjoint) is a
  corollary.
* The resident ring (`resWA`, `resRA n`, `4 * n` bytes: in every round the worker `i` writes the
  word at `4 * i` and reads the next worker's, at `4 * ((i + 1) % n)`): its lockstep candidate
  meets the witness at every `n` and `k` (`res_lin_all`); at `n ≥ 1` and `k ≥ 2` its writes do not
  meet `x_lin_all`'s premise (`res_repeats`); `res_runs` is its instance at `(n, k) = (2, 2)` and
  `(3, 3)`.
* The ring exchange (part 1): its address arithmetic (`ring_words`, `ring_wdisj`),
  and the lemmas `ring_inb`, `ring_placed`, `ring_sw_pos`, `ring_sw` and `ring_wd` with their
  statements at f47cb451, as the lemmas of `xQ` at the ring's words; `ring_lin_all` by them, with
  its instances `ring_runs` and `ring_runs_at` (moved from GPUCoreTest/RoundsFrag.lean,
  statements kept).
* The word exchange (B301, logs/s189/a/attic/word-lin): the lockstep candidate of `wordQ md k`
  at every `k` (`word_lin_all`, `x_lin_all` at `wordWA` and `wordRA`).
* The model premises (moved from GPUCoreTest/RoundsFrag.lean, statements kept):
  a candidate of `Frag.Cands` with a self-coherence edge on a write that accesses a byte is still
  one, and no model allows it (`selfCo_cands`; `selfCo_ring` at `ring_runs`' candidate of
  `ringQ 1 2 1`).

* Every round program over `ℕ` (B301, B363): `v_self_runs`, GPUCoreTest/
  RoundsMulti.lean's `v_self_all` at `sP2` (two workers, one round) and `sP3` (three workers, two
  rounds), whose counts differ in range; `swap_frag`, the swap program `Par.Rounds.Test.swap n`
  at every `n` at the lockstep candidate of its one-byte program `sQ md (swap n) n`, in
  `Frag.Cands`, SC-consistent at `md = 1` and HSA-consistent at `md = 2`, embedding it with each
  barrier synchronizing and the round value, its barrier labels those of `Frag.Cands` and not
  GPUCoreTest/Rounds.lean's `swapLab`.

`x_rfFree`, `x_noRace`, `x_disj` and `x_lin_disj` are GPUCoreTest/RoundsMulti.lean's
`m_rfFree`, `m_noRace`, `m_disj` and `m_lin_disj` at `z = 4` and `p = q = 1` (shift
191; `mR_one`, `mQ_one`, `xT_eq`), and `hsaBarSync_rfFree` and `embed_rfFree` are there since.

Not proved here: other launches and other barriers (B301's rest). A candidate other than the
lockstep one, that every model allows, where the counts differ in range is in
GPUCoreTest/RoundsVar.lean (`s_lin_disj`, `s_runs` at `sP2` and `sP3`).
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-! ## Race freedom at every candidate of `xQ` with disjoint writes -/

/-- **Conflicting events of a candidate of `xQ md n k wa ra B` are ordered by the rf-free order**
(`md` 1 or 2, every `n`, `k`, `wa`, `ra` and `B` at which `xR n k wa ra` has `DisjointWrites`,
and every candidate whose labels and program order are those of `Frag.Cands`, at the positions
`pos`): `embed_rfFree` at `x_embed`, each barrier `Cand.BarSW` (`x_bar`) or, fenced,
`Cand.HsaBarSync` (`x_hsa`, `hsaBarSync_rfFree`). -/
theorem x_rfFree {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2)
    (hD : (xR n k wa ra).DisjointWrites) {X : PTX.Cand} (pos : X.E ≃ InstrPos (xQ md n k wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (xQ md n k wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {a b : X.E} {ℓ : ℕ} (hc : X.Conflict a b ℓ) : X.RfFree a b ∨ X.RfFree b a :=
  m_rfFree (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) hmd hD pos hlab hpo hc

/-- **Every candidate of `xQ md n k wa ra B` with disjoint writes has no PTX95 data race**
(`md` 1 or 2, every `n`, `k`, `wa`, `ra` and `B` at which `xR n k wa ra` has `DisjointWrites`,
every launch `L`, candidate `X` in `Frag.Cands`, fence proxy `fp` and causality shape `cs`): two
conflicting events are rf-free ordered (`x_rfFree`), so ordered by causality order
(`Cand.cause_of_rfFree`: `Frag.Cands`' labels are of one view and the generic proxy,
`cands_view`). -/
theorem x_noRace {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2)
    (hD : (xR n k wa ra).DisjointWrites) {L : Launch} {X : PTX.Cand}
    (hC : Cands (xQ md n k wa ra B) L X) (fp : FenceProxy) (cs : CausalityShape) :
    ¬ X.DataRace fp cs :=
  m_noRace (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) hmd hD hC fp cs

/-! ## The witness -/

/-- **`DisjointWrites` of `xR n k wa ra` from its words** (B301; every `n`, `k`, `wa` and `ra`
such that in each round `r < k` the words `wa r i` and `wa r i'` of distinct workers `i, i' < n`
are disjoint): in each round the writes of the workers, the four bytes at each `wa r i`, are
distinct. Words of distinct rounds are not constrained. -/
theorem x_disj {n k : ℕ} {wa ra : ℕ → ℕ → ℕ}
    (hW : ∀ r < k, ∀ i < n, ∀ i' < n, i ≠ i' → wa r i + 4 ≤ wa r i' ∨ wa r i' + 4 ≤ wa r i) :
    (xR n k wa ra).DisjointWrites :=
  m_disj (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i) (ra := fun r i _ => ra r i)
    fun r hr i hi i' hi' j hj j' hj' h =>
      hW r hr i hi i' hi' fun e => h (Prod.ext e (show j = j' by omega))

/-- **The lockstep candidate of every round program of four-byte words with disjoint writes is a
candidate every model allows** (`md` 1 or 2, every `n`, `k`, `wa`, `ra` and `B`
such that each word `wa r i` and `ra r i` of a round `r < k` and a worker `i < n` is a multiple of
four whose four bytes are below `B`, and `xR n k wa ra` has `DisjointWrites`, the premise of the
value theorems `x_ptx95_all`, `x_sc_all` and `x_hsa_all`; at the launch `ringL n`): it is in
`Frag.Cands` (`x_inb`, `x_placed`, `lin_cands`), SC-consistent (`x_sw`), allowed by the HSA model,
and allowed by PTX95 at every option, since no candidate of `Frag.Cands` with disjoint writes has
a data race (`x_noRace`, `tsc_ww`). -/
theorem x_lin_disj {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2)
    (hB : ∀ r < k, ∀ i < n, wa r i % 4 = 0 ∧ wa r i + 4 ≤ B ∧ ra r i % 4 = 0 ∧ ra r i + 4 ≤ B)
    (hD : (xR n k wa ra).DisjointWrites) :
    Cands (xQ md n k wa ra B) (ringL n) (xT md n k wa ra B).toCand ∧
      (xT md n k wa ra B).toCand.SCConsistent ∧ (xT md n k wa ra B).toCand.AMDConsistent ∧
      ∀ o, (xT md n k wa ra B).toCand.Allowed o := by
  rw [xT_eq]
  exact m_lin_disj (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) hmd (by norm_num)
    (fun r hr i hi => ⟨fun _ _ => ⟨(hB r hr i hi).1, (hB r hr i hi).2.1⟩,
      fun _ _ => (hB r hr i hi).2.2⟩) hD

/-- **The lockstep candidate of every round program of four-byte words whose distinct rounds or
workers write disjoint words is a candidate every model allows** (B301; `md` 1 or 2,
every `n`, `k`, `wa`, `ra` and `B` such that each word `wa r i` and `ra r i` of a round `r < k`
and a worker `i < n` is a multiple of four whose four bytes are below `B`, and the words written
by distinct rounds or workers are disjoint; at the launch `ringL n`): it is in `Frag.Cands`,
SC-consistent, allowed by the HSA model and by PTX95 at every option. The corollary of
`x_lin_disj` at `x_disj`: the premise `hW` is stronger than `DisjointWrites` (a worker that writes
one word in two rounds meets `DisjointWrites` and not `hW`, `res_repeats`). -/
theorem x_lin_all {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2)
    (hB : ∀ r < k, ∀ i < n, wa r i % 4 = 0 ∧ wa r i + 4 ≤ B ∧ ra r i % 4 = 0 ∧ ra r i + 4 ≤ B)
    (hW : ∀ r < k, ∀ r' < k, ∀ i < n, ∀ i' < n, (r, i) ≠ (r', i') →
      wa r i + 4 ≤ wa r' i' ∨ wa r' i' + 4 ≤ wa r i) :
    Cands (xQ md n k wa ra B) (ringL n) (xT md n k wa ra B).toCand ∧
      (xT md n k wa ra B).toCand.SCConsistent ∧ (xT md n k wa ra B).toCand.AMDConsistent ∧
      ∀ o, (xT md n k wa ra B).toCand.Allowed o :=
  x_lin_disj hmd hB (x_disj fun r hr i hi i' hi' h =>
    hW r hr r hr i hi i' hi' fun h' => h (congrArg Prod.snd h'))

/-! ## The resident ring: one word per worker in every round -/

/-- The word the worker `i` of the resident ring writes in every round: `4 * i`. -/
abbrev resWA : ℕ → ℕ → ℕ := fun _ i => 4 * i

/-- The word the worker `i` of the resident ring reads in every round: the next worker's. -/
abbrev resRA (n : ℕ) : ℕ → ℕ → ℕ := fun _ i => 4 * ((i + 1) % n)

/-- **The lockstep candidate of the resident ring is a candidate every model allows, at every
size** (`md` 1 or 2, every `n` and `k`, `4 * n` bytes, at `ringL n`): `x_lin_disj` at the words
`resWA` and `resRA n`, which are multiples of four below `4 * n`, those of distinct workers
disjoint (`x_disj`); each worker writes its word in every round. -/
theorem res_lin_all {md n k : ℕ} (hmd : md = 1 ∨ md = 2) :
    Cands (xQ md n k resWA (resRA n) (4 * n)) (ringL n) (xT md n k resWA (resRA n) (4 * n)).toCand ∧
      (xT md n k resWA (resRA n) (4 * n)).toCand.SCConsistent ∧
      (xT md n k resWA (resRA n) (4 * n)).toCand.AMDConsistent ∧
      ∀ o, (xT md n k resWA (resRA n) (4 * n)).toCand.Allowed o := by
  refine x_lin_disj hmd (fun _ _ i hi => ?_) (x_disj fun _ _ i _ i' _ h => ?_)
  · have hm : (i + 1) % n < n := Nat.mod_lt _ (by omega)
    show 4 * i % 4 = 0 ∧ 4 * i + 4 ≤ 4 * n ∧ 4 * ((i + 1) % n) % 4 = 0 ∧
      4 * ((i + 1) % n) + 4 ≤ 4 * n
    generalize (i + 1) % n = c at hm ⊢
    omega
  · show 4 * i + 4 ≤ 4 * i' ∨ 4 * i' + 4 ≤ 4 * i
    omega

/-- **The resident ring's writes do not meet `x_lin_all`'s premise** (every `n ≥ 1` and `k ≥ 2`):
the worker `0` writes the word `0` in the rounds `0` and `1`. -/
theorem res_repeats {n k : ℕ} (hn : 0 < n) (hk : 2 ≤ k) :
    ¬ ∀ r < k, ∀ r' < k, ∀ i < n, ∀ i' < n, (r, i) ≠ (r', i') →
      resWA r i + 4 ≤ resWA r' i' ∨ resWA r' i' + 4 ≤ resWA r i := fun h =>
  absurd (h 0 (by omega) 1 (by omega) 0 hn 0 hn (by decide)) (by decide)

/-- **The resident ring has runs at two workers and two rounds and at three workers and three
rounds** (`res_lin_all` at `(n, k) = (2, 2)` and `(3, 3)`, at `ringL n`; at both, each worker
writes its word in every round, `res_repeats`): the lockstep candidates of
`xQ 1 n k resWA (resRA n) (4 * n)` are in `Frag.Cands`, SC-consistent and allowed by PTX95 at
every option, and those of `xQ 2 n k resWA (resRA n) (4 * n)` are in `Frag.Cands` and allowed by
the HSA model. -/
theorem res_runs :
    (Cands (xQ 1 2 2 resWA (resRA 2) 8) (ringL 2) (xT 1 2 2 resWA (resRA 2) 8).toCand ∧
      (xT 1 2 2 resWA (resRA 2) 8).toCand.SCConsistent ∧
      ∀ o, (xT 1 2 2 resWA (resRA 2) 8).toCand.Allowed o) ∧
    (Cands (xQ 1 3 3 resWA (resRA 3) 12) (ringL 3) (xT 1 3 3 resWA (resRA 3) 12).toCand ∧
      (xT 1 3 3 resWA (resRA 3) 12).toCand.SCConsistent ∧
      ∀ o, (xT 1 3 3 resWA (resRA 3) 12).toCand.Allowed o) ∧
    (Cands (xQ 2 2 2 resWA (resRA 2) 8) (ringL 2) (xT 2 2 2 resWA (resRA 2) 8).toCand ∧
      (xT 2 2 2 resWA (resRA 2) 8).toCand.AMDConsistent) ∧
    (Cands (xQ 2 3 3 resWA (resRA 3) 12) (ringL 3) (xT 2 3 3 resWA (resRA 3) 12).toCand ∧
      (xT 2 3 3 resWA (resRA 3) 12).toCand.AMDConsistent) := by
  obtain ⟨c1, x1, -, p1⟩ := res_lin_all (md := 1) (n := 2) (k := 2) (.inl rfl)
  obtain ⟨c2, x2, -, p2⟩ := res_lin_all (md := 1) (n := 3) (k := 3) (.inl rfl)
  obtain ⟨c3, -, a3, -⟩ := res_lin_all (md := 2) (n := 2) (k := 2) (.inr rfl)
  obtain ⟨c4, -, a4, -⟩ := res_lin_all (md := 2) (n := 3) (k := 3) (.inr rfl)
  exact ⟨⟨c1, x1, p1⟩, ⟨c2, x2, p2⟩, ⟨c3, a3⟩, ⟨c4, a4⟩⟩

/-! ## The ring exchange (part 1)

The ring's address arithmetic, then the lemmas of the ring exchange at f47cb451 with their
statements, each the lemma of `xQ` at the words `ringWA n` and `ringRA n` and `4 * n * k` bytes
(`ringQ md n k` and `rT md n k` are `xQ` and `xT` there by definition). -/

/-- **The ring's words are in bounds** (every `n`, `k`, round `r < k` and worker `i < n`): the
words `ringWA n r i` and `ringRA n r i` are multiples of four whose four bytes are below
`4 * n * k`. -/
theorem ring_words {n k r i : ℕ} (hr : r < k) (hi : i < n) :
    ringWA n r i % 4 = 0 ∧ ringWA n r i + 4 ≤ 4 * n * k ∧ ringRA n r i % 4 = 0 ∧
      ringRA n r i + 4 ≤ 4 * n * k := by
  have hm : (i + 1) % n < n := Nat.mod_lt _ (by omega)
  have h1 : r * n + i < k * n + 0 := blk_lt hi hr
  have h2 : r * n + (i + 1) % n < k * n + 0 := blk_lt hm hr
  have hb : 4 * n * k = 4 * (k * n) := by rw [Nat.mul_assoc, Nat.mul_comm n k]
  show 4 * (n * r + i) % 4 = 0 ∧ 4 * (n * r + i) + 4 ≤ 4 * n * k ∧
    4 * (n * r + (i + 1) % n) % 4 = 0 ∧ 4 * (n * r + (i + 1) % n) + 4 ≤ 4 * n * k
  rw [hb, Nat.mul_comm n r]
  generalize (i + 1) % n = c at hm h2 ⊢
  exact ⟨Nat.mul_mod_right _ _, by omega, Nat.mul_mod_right _ _, by omega⟩

/-- **The ring's words of distinct rounds or workers are disjoint** (every `n`, rounds `r`, `r'`
and workers `i, i' < n` with `(r, i) ≠ (r', i')`): the words `n * r + i` and `n * r' + i'` are
distinct. -/
theorem ring_wdisj (n : ℕ) {r r' i i' : ℕ} (hi : i < n) (hi' : i' < n)
    (hne : (r, i) ≠ (r', i')) :
    ringWA n r i + 4 ≤ ringWA n r' i' ∨ ringWA n r' i' + 4 ≤ ringWA n r i := by
  show 4 * (n * r + i) + 4 ≤ 4 * (n * r' + i') ∨ 4 * (n * r' + i') + 4 ≤ 4 * (n * r + i)
  rw [Nat.mul_comm n r, Nat.mul_comm n r']
  rcases Nat.lt_trichotomy r r' with h | rfl | h
  · have : r * n + i < r' * n + i' := blk_lt hi h
    omega
  · have : i ≠ i' := fun h => hne (by rw [h])
    omega
  · have : r' * n + i' < r * n + i := blk_lt hi' h
    omega

/-- **`ringQ md n k` is in bounds** (every `md`, `n` and `k`): `x_inb` at the ring's words, which
are multiples of four below `4 * n * k` (`ring_words`). -/
theorem ring_inb (md n k : ℕ) : (ringQ md n k).InBounds :=
  x_inb (md := md) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k) fun _ hr _ hi =>
    ring_words hr hi

/-- **`ringQ md n k` is placed at `ringL n`** (every `md`, `n` and `k`): `x_placed` at the ring's
words. -/
theorem ring_placed (md n k : ℕ) : (ringQ md n k).Placed (ringL n) :=
  x_placed md n k (ringWA n) (ringRA n) (4 * n * k)

/-- **A wait of `ringQ md n k` comes after each arrive of its barrier and phase** (every `md`, `n`,
`k` and positions `p`, `q` labelled an arrive and a wait of one barrier and phase): the position
of the wait is later in its thread than the arrive's in its own (`x_sw_pos` at the ring's
words). -/
theorem ring_sw_pos {md n k : ℕ} (p q : InstrPos (ringQ md n k))
    (ha : (posLabel (ringQ md n k) p).kind = .barArrive)
    (hb : (posLabel (ringQ md n k) q).kind = .barWait)
    (hbar : (posLabel (ringQ md n k) p).bar = (posLabel (ringQ md n k) q).bar)
    (hph : (posLabel (ringQ md n k) p).phase = (posLabel (ringQ md n k) q).phase) :
    p.1.2 < q.1.2 :=
  x_sw_pos (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k) p q
    ha hb hbar hph

/-- **Each `Cand.BarSW` edge of the lockstep interleaving of `ringQ md n k` goes forward** (every
`md`, `n` and `k`; `x_sw` at the ring's words). -/
theorem ring_sw {md n k : ℕ} (a b : Fin (rT md n k).n) (h : (rT md n k).toCand.BarSW a b) :
    a < b :=
  x_sw (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k) a b h

/-- **Two distinct writes of `ringQ md n k` access disjoint bytes** (`md` 1 or 2, every `n`, `k`
and distinct positions labelled writes): `x_wd` at the ring's words, whose words of distinct
rounds or workers are disjoint (`ring_wdisj`). -/
theorem ring_wd {md n k : ℕ} (hmd : md = 1 ∨ md = 2) {p q : InstrPos (ringQ md n k)}
    (hp : (posLabel (ringQ md n k) p).IsWrite) (hq : (posLabel (ringQ md n k) q).IsWrite)
    (hne : p ≠ q) :
    (posLabel (ringQ md n k) p).addr + (posLabel (ringQ md n k) p).size ≤
        (posLabel (ringQ md n k) q).addr ∨
      (posLabel (ringQ md n k) q).addr + (posLabel (ringQ md n k) q).size ≤
        (posLabel (ringQ md n k) p).addr :=
  x_wd (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k) hmd
    (fun _ _ _ _ _ hi _ hi' => ring_wdisj n hi hi') hp hq hne

/-- **The lockstep candidate of `ringQ md n k` is a candidate every model allows, at every size**
(`md` 1 or 2, every `n` and `k`, at the launch `ringL n`): it is in `Frag.Cands`, SC-consistent,
allowed by the HSA model and by PTX95 at every option (`ring_lin` at `ring_inb`, `ring_placed`,
`ring_sw` and `ring_wd`), so at `n ≥ 1` and `k ≥ 1` it meets the premises of `ring_ptx95_all`,
`ring_sc_all` (`md = 1`) and `ring_hsa_all` (`md = 2`). -/
theorem ring_lin_all {md n k : ℕ} (hmd : md = 1 ∨ md = 2) :
    Cands (ringQ md n k) (ringL n) (rT md n k).toCand ∧ (rT md n k).toCand.SCConsistent ∧
      (rT md n k).toCand.AMDConsistent ∧ ∀ o, (rT md n k).toCand.Allowed o :=
  ring_lin (ring_inb md n k) (ring_placed md n k) ring_sw fun a b ha hb hne =>
    ring_wd hmd (p := lockN (ringQ md n k) (rthreads md n k) (rlen md n k) a)
      (q := lockN (ringQ md n k) (rthreads md n k) (rlen md n k) b) ha hb
      fun h => hne ((lockN (ringQ md n k) (rthreads md n k) (rlen md n k)).injective h)

/-- **The lockstep candidate of the word exchange program is a candidate every model allows, at
every round count** (`md` 1 or 2 and every `k`, at the launch `ringL 2` of one CTA of two
threads): `x_lin_all` at the words `wordWA` and `wordRA`, `8 * r + 4 * i` and
`8 * r + 4 * (1 - i)`, multiples of four below `8 * k`, the word that the worker `i < 2` writes in
the round `r` differing for distinct rounds or workers. So it is in `Frag.Cands`, SC-consistent,
allowed by the HSA model and allowed by PTX95 at every option, and at `k ≥ 1` it meets the
premises of `word_ptx95_all` and `word_sc_all` (`md = 1`) and of `word_hsa_all` (`md = 2`). -/
theorem word_lin_all {md k : ℕ} (hmd : md = 1 ∨ md = 2) :
    Cands (wordQ md k) (ringL 2) (xT md 2 k wordWA wordRA (8 * k)).toCand ∧
      (xT md 2 k wordWA wordRA (8 * k)).toCand.SCConsistent ∧
      (xT md 2 k wordWA wordRA (8 * k)).toCand.AMDConsistent ∧
      ∀ o, (xT md 2 k wordWA wordRA (8 * k)).toCand.Allowed o := by
  refine x_lin_all (md := md) (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) hmd
    (fun r hr i hi => ?_) fun r _ r' _ i hi i' hi' hne => ?_
  · show (8 * r + 4 * i) % 4 = 0 ∧ 8 * r + 4 * i + 4 ≤ 8 * k ∧ (8 * r + 4 * (1 - i)) % 4 = 0 ∧
      8 * r + 4 * (1 - i) + 4 ≤ 8 * k
    refine ⟨by omega, by omega, by omega, by omega⟩
  · show 8 * r + 4 * i + 4 ≤ 8 * r' + 4 * i' ∨ 8 * r' + 4 * i' + 4 ≤ 8 * r + 4 * i
    rcases Nat.lt_trichotomy r r' with h | rfl | h
    · omega
    · have : i ≠ i' := fun h => hne (by rw [h])
      omega
    · omega

/-- **The ring exchange program has runs at two and three workers** (`ring_lin_all` at `n = 2`
and `n = 3`, one round, at `ringL n`; round 188 decided each premise of `ring_lin` here): the
lockstep candidate of `ringQ 1 n 1` is in `Frag.Cands`, SC-consistent and allowed by PTX95 at
every option, and that of `ringQ 2 n 1` is in `Frag.Cands` and allowed by the HSA model, so each
of `ring_ptx95_all`, `ring_sc_all` and `ring_hsa_all` has a candidate that meets its premises at
both sizes, where each worker reads the word of another worker's thread. -/
theorem ring_runs :
    (Cands (ringQ 1 2 1) (ringL 2) (rT 1 2 1).toCand ∧ (rT 1 2 1).toCand.SCConsistent ∧
      ∀ o, (rT 1 2 1).toCand.Allowed o) ∧
    (Cands (ringQ 1 3 1) (ringL 3) (rT 1 3 1).toCand ∧ (rT 1 3 1).toCand.SCConsistent ∧
      ∀ o, (rT 1 3 1).toCand.Allowed o) ∧
    (Cands (ringQ 2 2 1) (ringL 2) (rT 2 2 1).toCand ∧ (rT 2 2 1).toCand.AMDConsistent) ∧
    (Cands (ringQ 2 3 1) (ringL 3) (rT 2 3 1).toCand ∧ (rT 2 3 1).toCand.AMDConsistent) := by
  obtain ⟨c12, x12, -, p12⟩ := ring_lin_all (md := 1) (n := 2) (k := 1) (.inl rfl)
  obtain ⟨c13, x13, -, p13⟩ := ring_lin_all (md := 1) (n := 3) (k := 1) (.inl rfl)
  obtain ⟨c22, -, a22, -⟩ := ring_lin_all (md := 2) (n := 2) (k := 1) (.inr rfl)
  obtain ⟨c23, -, a23, -⟩ := ring_lin_all (md := 2) (n := 3) (k := 1) (.inr rfl)
  exact ⟨⟨c12, x12, p12⟩, ⟨c13, x13, p13⟩, ⟨c22, a22⟩, ⟨c23, a23⟩⟩

/-- **The ring exchange program has runs at three workers and two rounds and at four workers and
three rounds** (`ring_lin_all` at `(n, k) = (3, 2)` and `(4, 3)`, at `ringL n`): the lockstep
candidates of `ringQ 1 3 2` and `ringQ 1 4 3` are in `Frag.Cands`, SC-consistent and allowed by
PTX95 at every option, and those of `ringQ 2 3 2` and `ringQ 2 4 3` are in `Frag.Cands` and
allowed by the HSA model. -/
theorem ring_runs_at :
    (Cands (ringQ 1 3 2) (ringL 3) (rT 1 3 2).toCand ∧ (rT 1 3 2).toCand.SCConsistent ∧
      ∀ o, (rT 1 3 2).toCand.Allowed o) ∧
    (Cands (ringQ 1 4 3) (ringL 4) (rT 1 4 3).toCand ∧ (rT 1 4 3).toCand.SCConsistent ∧
      ∀ o, (rT 1 4 3).toCand.Allowed o) ∧
    (Cands (ringQ 2 3 2) (ringL 3) (rT 2 3 2).toCand ∧ (rT 2 3 2).toCand.AMDConsistent) ∧
    (Cands (ringQ 2 4 3) (ringL 4) (rT 2 4 3).toCand ∧ (rT 2 4 3).toCand.AMDConsistent) := by
  obtain ⟨c1, x1, -, p1⟩ := ring_lin_all (md := 1) (n := 3) (k := 2) (.inl rfl)
  obtain ⟨c2, x2, -, p2⟩ := ring_lin_all (md := 1) (n := 4) (k := 3) (.inl rfl)
  obtain ⟨c3, -, a3, -⟩ := ring_lin_all (md := 2) (n := 3) (k := 2) (.inr rfl)
  obtain ⟨c4, -, a4, -⟩ := ring_lin_all (md := 2) (n := 4) (k := 3) (.inr rfl)
  exact ⟨⟨c1, x1, p1⟩, ⟨c2, x2, p2⟩, ⟨c3, a3⟩, ⟨c4, a4⟩⟩

/-! ## A candidate of `Frag.Cands` that no model allows -/

/-- `X` with the self-coherence edge `co w w` added at the event `w`. -/
def selfCo (X : PTX.Cand) (w : X.E) : PTX.Cand :=
  { X with co := fun a b => X.co a b ∨ (a = w ∧ b = w) }

/-- **The vendor premises are not met by every candidate of `Frag.Cands`** (every
program `P`, launch `L`, candidate `X` of `Frag.Cands P L` and write `w` of `X` that accesses a
byte `ℓ`): `selfCo X w` is a candidate of `Frag.Cands P L` (its coherence still relates only
writes), PTX95 allows it at no option (`Cand.CoDef`: coherence is irreflexive), it is not
SC-consistent (`co w w` is a `Cand.SCStep` cycle) and the HSA model does not allow it
(`Cand.HsaCoOrder`). So `ring_ptx95_all`, `ring_sc_all`, `ring_hsa_all` and the word theorems
assume their model's premise; `selfCo_ring` is an instance. -/
theorem selfCo_cands {P : Litmus} {L : Launch} {X : PTX.Cand} (hC : Cands P L X) {w : X.E}
    {ℓ : ℕ} (hw : (X.lab w).IsWrite) (hb : (X.lab w).Byte ℓ) :
    Cands P L (selfCo X w) ∧ (∀ o, ¬ (selfCo X w).Allowed o) ∧ ¬ (selfCo X w).SCConsistent ∧
      ¬ (selfCo X w).AMDConsistent := by
  obtain ⟨h1, h2, pos, hlab, hpo, hrf, hrf1, hco, hdep, hdep2⟩ := hC
  have hww : (selfCo X w).co w w := Or.inr ⟨rfl, rfl⟩
  refine ⟨⟨h1, h2, pos, hlab, hpo, hrf, hrf1, fun a b h => ?_, hdep, hdep2⟩,
    fun o h => h.2.1.1 w hww,
    fun h => h.2.2.2.2 w (.single (Or.inr (Or.inl (Or.inr (Or.inl hww))))),
    fun h => h.2.2.2.2.2.1.1 ℓ w hb hww⟩
  rcases h with h | ⟨ha, hb'⟩
  · exact hco a b h
  · rw [ha, hb']
    exact ⟨hw, hw⟩

/-- The event `0` of the lockstep candidate of `ringQ 1 2 1`: the store of the worker `0`. -/
def rw0 : Fin (rT 1 2 1).n := ⟨0, by decide +kernel⟩

/-- **An instance of `selfCo_cands`** (the lockstep candidate of `ring_runs` at `n = 2`, one round,
and its event `0`, the store of the worker `0`): its self-coherence candidate is in `Frag.Cands`
of `ringQ 1 2 1` at `ringL 2`, PTX95 allows it at no option, it is not SC-consistent and the HSA
model does not allow it, while `ring_runs` shows that the candidate without the edge is allowed by
PTX95 at every option and SC-consistent. -/
theorem selfCo_ring :
    Cands (ringQ 1 2 1) (ringL 2) (selfCo (rT 1 2 1).toCand rw0) ∧
      (∀ o, ¬ (selfCo (rT 1 2 1).toCand rw0).Allowed o) ∧
      ¬ (selfCo (rT 1 2 1).toCand rw0).SCConsistent ∧
      ¬ (selfCo (rT 1 2 1).toCand rw0).AMDConsistent :=
  selfCo_cands ring_runs.1.1 (ℓ := 0)
    (by simp only [PTX.Label.IsWrite]; decide +kernel)
    (by simp only [PTX.Label.Byte, PTX.Label.IsMem, PTX.Label.IsRead, PTX.Label.IsWrite]
        decide +kernel)

/-! ## Instances of `v_self_all` (B301, B363)

Round programs over `ℕ` whose counts differ in range, and the swap program at every worker count,
at GPUCoreTest/RoundsMulti.lean's `sQ` and `v_self_all`, with the witness `m_counts_lin` where
the counts are the same in range (and GPUCoreTest/RoundsVar.lean's `s_lin_disj` at every
counts). -/

/-- The two-worker instance of `v_self_runs`: one round; the worker `0` writes the byte `0` and
reads `2` and `3`, the worker `1` writes `2` and `3` and reads `0`. -/
def sP2 : Rounds ℕ where
  workers := 2
  rounds := 1
  writes _ i := if i = 0 then [0] else [2, 3]
  reads _ i := if i = 0 then [2, 3] else [0]

/-- The three-worker instance of `v_self_runs`: two rounds; in the round `r` the worker `i` writes
the `i + r` bytes from `4 * i` and reads the `2 - i` bytes from `4 * ((i + 1) % 3)`, the next
worker's. -/
def sP3 : Rounds ℕ where
  workers := 3
  rounds := 2
  writes r i := (List.range (i + r)).map fun j => 4 * i + j
  reads _ i := (List.range (2 - i)).map fun j => 4 * ((i + 1) % 3) + j

/-- **`v_self_all` at two round programs of different sizes whose counts differ in range**: `sP2`
(two workers, one round, the workers writing one and two bytes and reading two and one, 4 bytes)
and `sP3` (three workers, two rounds, the worker `i` writing `i + r` bytes in the round `r` and
reading `2 - i`, 12 bytes), each with `DisjointWrites`. GPUCoreTest/RoundsVar.lean's `s_runs`
exhibits at each a candidate that every model allows. -/
theorem v_self_runs :
    ((sP2.writes 0 0).length ≠ (sP2.writes 0 1).length ∧
      (sP2.reads 0 0).length ≠ (sP2.reads 0 1).length ∧
      (∀ L X, Cands (sQ 1 sP2 4) L X → ∀ o, X.Allowed o →
        ∃ f, CandEmbeds sP2 X f ∧ (∀ x y, sP2.Bar x y → X.BarSW (f x) (f y)) ∧
          XValue X f (X.SW o.fenceProxy)) ∧
      ∀ md, (md = 1 ∨ md = 2) → ∀ L X, Cands (sQ md sP2 4) L X → ∀ fp cs, ¬ X.DataRace fp cs) ∧
    ((sP3.writes 0 1).length ≠ (sP3.writes 1 1).length ∧
      (sP3.writes 0 0).length ≠ (sP3.writes 0 2).length ∧
      (∀ L X, Cands (sQ 1 sP3 12) L X → ∀ o, X.Allowed o →
        ∃ f, CandEmbeds sP3 X f ∧ (∀ x y, sP3.Bar x y → X.BarSW (f x) (f y)) ∧
          XValue X f (X.SW o.fenceProxy)) ∧
      ∀ md, (md = 1 ∨ md = 2) → ∀ L X, Cands (sQ md sP3 12) L X → ∀ fp cs, ¬ X.DataRace fp cs) :=
  have h2 := v_self_all sP2 (B := 4) (show ∀ r < 1, ((List.range 2).flatMap (sP2.writes r)).Nodup
    by decide)
  have h3 := v_self_all sP3 (B := 12) (show ∀ r < 2, ((List.range 3).flatMap (sP3.writes r)).Nodup
    by decide)
  ⟨⟨by decide, by decide, h2.1, h2.2.2.2⟩, ⟨by decide, by decide, h3.1, h3.2.2.2⟩⟩

/-- **The swap program at every worker count at a candidate of `Frag.Cands` of its fragment
program, the barrier labels those `Frag.Cands` fixes** (B363; every `n`; GPUCoreTest/
Rounds.lean's `swap_sc_round_value` takes `swapLab`'s hand labels): the lockstep candidate of the
one-byte program `sQ 1 (swap n) n` at `ringL n` is in `Frag.Cands` and SC-consistent, and that of
`sQ 2 (swap n) n` HSA-consistent (`m_counts_lin` at the counts 1 and 1); each embeds `swap n`
with each barrier `Cand.BarSW`, or fenced `Cand.HsaBarSync`, and the round value at every read
(`v_self_all`). -/
theorem swap_frag (n : ℕ) :
    (∃ X : PTX.Cand, Cands (sQ 1 (Par.Rounds.Test.swap n) n) (ringL n) X ∧ X.SCConsistent ∧
      ∃ f, CandEmbeds (Par.Rounds.Test.swap n) X f ∧
        (∀ x y, (Par.Rounds.Test.swap n).Bar x y → X.BarSW (f x) (f y)) ∧
        XValue X f fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b) ∧
    (∃ X : PTX.Cand, Cands (sQ 2 (Par.Rounds.Test.swap n) n) (ringL n) X ∧ X.AMDConsistent ∧
      ∃ f, CandEmbeds (Par.Rounds.Test.swap n) X f ∧
        (∀ x y, (Par.Rounds.Test.swap n).Bar x y → X.HsaBarSync (f x) (f y)) ∧
        XValue X f fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b) := by
  have hD : (Par.Rounds.Test.swap n).DisjointWrites := fun r _ => by
    show ((List.range n).flatMap fun i => [i]).Nodup
    rw [List.flatMap_singleton']
    exact List.nodup_range
  have hB : ∀ r < (Par.Rounds.Test.swap n).rounds, ∀ i < (Par.Rounds.Test.swap n).workers,
      (∀ ℓ ∈ (Par.Rounds.Test.swap n).writes r i, ℓ < n) ∧
        ∀ ℓ ∈ (Par.Rounds.Test.swap n).reads r i, ℓ < n := fun r _ i hi => by
    change i < n at hi
    refine ⟨fun ℓ h => ?_, fun ℓ h => ?_⟩
    · change ℓ ∈ [i] at h
      rw [List.mem_singleton] at h
      omega
    · change ℓ ∈ [n - 1 - i] at h
      rw [List.mem_singleton] at h
      omega
  have h := v_self_all (Par.Rounds.Test.swap n) (B := n) hD
  obtain ⟨hC1, hX1, -, -, -⟩ := m_counts_lin (Par.Rounds.Test.swap n) (p := 1) (q := 1)
    (md := 1) (Or.inl rfl) (fun _ _ _ _ => rfl) (fun _ _ _ _ => rfl) hB hD
  obtain ⟨hC2, -, hX2, -, -⟩ := m_counts_lin (Par.Rounds.Test.swap n) (p := 1) (q := 1)
    (md := 2) (Or.inr rfl) (fun _ _ _ _ => rfl) (fun _ _ _ _ => rfl) hB hD
  exact ⟨⟨_, hC1, hX1, h.2.1 _ _ hC1 hX1⟩, ⟨_, hC2, hX2, h.2.2.1 _ _ hC2 hX2⟩⟩

end GPUCore.Par.Rounds.FragTest
