module

public import GPUCoreTest.RoundsMulti

/-! # A round program at candidates of its fragment program

GPUCore/RoundsInst.lean's round value theorems at candidates of `Frag.Cands` of an actual fragment
program, at two sizes, with four-byte accesses, and the control without the barriers.

* `wordR k`, the word exchange round program: two workers, `k` rounds; in the round `r` the
  worker `i` writes the four bytes of its word at `8 * r + 4 * i` and then reads the four bytes of
  the other worker's word. `wordQ md k`, its fragment program (two threads of one CTA): each round
  of the thread `i` is a four-byte store of `[1, 2, 3, 4]` at its word, the barrier `wsync md`, a
  four-byte load of the other word, and the barrier; `md = 1` the barrier is an arrive and a wait
  of the CTA barrier `0`, `md = 2` that pair between a workgroup-scope release fence and a
  workgroup-scope acquire fence (GPUCoreTest/FragAMD.lean's `fstagedP`), `md = 0` no barrier.
* `wf md k`: the map of `wordR k`'s events to the positions of `wordQ md k` in the lockstep
  numbering (`lock2`); the four byte writes of a round and worker go to its one four-byte store,
  the four byte reads to its one four-byte load (`wf_rd`, `wf_wr`, `word_wide`), and the arrives
  and waits to the arrives and waits (`md = 1`) or to the release and acquire fences (`md = 2`).
* Positive (`word_bar`, `wordQ 1 1` and `wordQ 1 2`; `word_hsa`, `wordQ 2 1` and `wordQ 2 2`):
  the lockstep candidate is in `Frag.Cands` (barrier labels of size 0, the exits included); it
  embeds `wordR k` at `wf` (`Par.Rounds.CandEmbeds`); it is SC-consistent, PTX95
  allows it at every option and the HSA model allows the fenced one; each barrier is `Cand.BarSW`
  (`md = 1`) or `Cand.HsaBarSync` between the fences (`md = 2`); and at all values that agree with
  its reads-from and its initial value it is race free and each byte the worker `i` reads in a
  round has the value the other worker's store of the round wrote there (`sc_round_value`,
  `ptx95_round_value`, `amd_round_value`). Each premise is decided at the two sizes.
* Negative (`word_stale`, `wordQ 0 1` and `wordQ 0 2`, the program without the barriers and
  fences): a candidate in `Frag.Cands`, SC-consistent, allowed by PTX95 at every option and by the
  HSA model, in which the thread 1's load of the last round reads its four bytes from no write
  (the initial value), though the thread 0's store of that round writes them (`lin_first`,
  `lin_readsInit`). It removes the barriers. The abstract control `swapNB_stale` (an SC
  candidate of `Par.Rounds.Test.swap 2`'s events, not of a fragment program) removes only the
  barrier synchronization: it embeds the round program, arrives and waits included, has no
  barrier edge between the workers, and has a stale read.

* Every candidate (B301, two workers, every round count `k ≥ 1`): every candidate in
  `Frag.Cands` of `wordQ 1 k` or `wordQ 2 k` embeds `wordR k` at the positions of its events and
  has the barrier edges, and the round value holds for the candidates the model allows, each
  theorem assuming it: those PTX95 allows (`word_ptx95_all`), the SC-consistent ones
  (`word_sc_all`) and those the HSA model allows (`word_hsa_all`), each the theorem of `xR` below
  at the word addresses `wordWA` and `wordRA`, with `WordValue` by `wordValue_of`. Base causality
  order is irreflexive at every candidate in `Frag.Cands` of `wordQ 1 k` (`word_base_irrefl`):
  the corollary of GPUCore/ParInst.lean's `cands_base_irrefl` at
  `x_prog 1 2 k wordWA wordRA (8 * k)`.

* Base causality at other programs (`dl_base_refl`, one example): irreflexivity is not a
  consequence of `Frag.Cands` and `Cand.Allowed`. The two-barrier deadlock `crP`
  (GPUCoreTest/Frag.lean, audit 174 H2's crossed program, no candidate of which terminates:
  `cr_not_terminates`) is supported, and its lockstep candidate is in `Frag.Cands`, allowed by
  PTX95 at every option, with a cycle in base causality order through `Cand.BarSW` and program
  order.

* Every round program of four-byte words (B301): `xR n k wa ra`, `n` workers and `k`
  rounds; in the round `r` the worker `i` writes the four bytes at `wa r i` and then reads the four
  bytes at `ra r i`. `xQ md n k wa ra B`, its fragment program (`n` threads of one CTA, each round
  `xblk md (wa r i) (ra r i)`: a four-byte store, the barrier `wsync md`, a four-byte load and the
  barrier; `B` bytes, all `0` at the start). At every `n`, `k`, `wa` and `ra` and every `B`, every
  candidate in `Frag.Cands` of `xQ 1 n k wa ra B` or `xQ 2 n k wa ra B` embeds `xR n k wa ra` at
  the positions of its events (`x_embed`), and each barrier goes to `Cand.BarSW` (`x_bar`) or,
  fenced, to `Cand.HsaBarSync` (`x_hsa`); where the writes of `xR n k wa ra` are disjoint, the
  round value at every read (`XValue`) holds for the candidates the model allows, each theorem
  assuming it: those PTX95 allows (`x_ptx95_all`), the SC-consistent ones (`x_sc_all`) and those
  the HSA model allows (`x_hsa_all`). The ring exchange (`ringWA n`, `ringRA n`, `4 * n * k`
  bytes) and the word exchange (`wordWA`, `wordRA`, `8 * k` bytes) are instances by definition:
  `ringR n k`, `ringQ md n k`, `wordR k` and `wordQ md k` are those `xR` and `xQ`. The word
  exchange keeps round 187's definitions. The lockstep candidate of `xQ md n k wa
  ra B` (`md` 1 or 2) is in `Frag.Cands`, SC-consistent and allowed by HSA and PTX95 if its words
  are multiples of four below `B` and `xR n k wa ra` has `DisjointWrites`
  (GPUCoreTest/RoundsWit.lean's `x_lin_disj`; `x_lin_all`, distinct rounds or workers writing
  disjoint words, is its corollary).

* Every worker count (B301): `ringR n k`, the ring exchange round program, `n`
  workers and `k` rounds; in the round `r` the worker `i` writes the four bytes of its word at
  `4 * (n * r + i)` and then reads the four bytes of the next worker's, at
  `4 * (n * r + (i + 1) % n)`. `ringQ md n k`, its fragment program (`n` threads of one CTA, each
  round `rblock md n i r`: a four-byte store of its word, the barrier `wsync md`, a four-byte load
  of the next worker's word, and the barrier). Every candidate in `Frag.Cands` of
  `ringQ 1 n k` or `ringQ 2 n k` embeds `ringR n k` at the positions of its events
  (`ring_embed`), and each barrier goes to `Cand.BarSW` (`ring_bar`) or, fenced, to
  `Cand.HsaBarSync` (`ring_hsa`); the round value holds for the candidates the model allows, each
  theorem assuming it, at every `n ≥ 1` and `k ≥ 1`: those PTX95 allows (`ring_ptx95_all`, base
  causality irreflexive by `cands_base_irrefl` at `ring_prog`), the SC-consistent ones
  (`ring_sc_all`) and those the HSA model allows (`ring_hsa_all`). At every `n` and `k` the
  lockstep candidates of `ringQ 1 n k` and `ringQ 2 n k` (`lockN`, at the launch `ringL n` of one
  CTA of `n` threads) are in `Frag.Cands`, SC-consistent, allowed by the HSA model and allowed by
  PTX95 at every option (GPUCoreTest/RoundsWit.lean's `ring_lin_all`), so at
  `n ≥ 1` and `k ≥ 1` they meet these premises; `ring_runs` (`n = 2` and `n = 3`, one round) and
  `ring_runs_at` (`(n, k) = (3, 2)` and `(4, 3)`) are its instances. The ring's theorems are those
  of `xR` at `ringWA n` and `ringRA n`, with `RingValue` by `ringValue_of`.

* The model premises (GPUCoreTest/RoundsWit.lean's `selfCo_cands`, every program,
  candidate and write that accesses a byte): a candidate of `Frag.Cands` with a self-coherence
  edge on a write that accesses a byte is still one, and no model allows it (`selfCo_ring`: at
  `ring_runs`' candidate of `ringQ 1 2 1`).

The theorems of `xR` and `xQ` are proved once, at every word size and count, in
GPUCoreTest/RoundsMulti.lean, which this module imports: `xR` and `xQ`
are its `mR` and `mQ` at `z = 4` and `p = q = 1` (`mR_one`, `mQ_one`; `mp_one` for the positions of
the events, `xT_eq` for the lockstep interleaving), and `x_embed`, `x_bar`, `x_hsa`, `x_prog`,
`x_ptx95_all`, `x_sc_all`, `x_hsa_all`, `x_inb`, `x_placed`, `x_sw_pos`, `x_sw` and the lemmas of
`xQ` they use are the `m` theorems there at that instance; the ring's and the word exchange's
theorems are these at their words. Other barriers are not proved here (B301's rest).
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-! ## The round programs and their fragment programs

The ring exchange `ringR n k` comes first, then the word exchange `wordR k` (round 187's
definition), then `xR`, the round programs of four-byte words, and its fragment
program `xQ`, of which the ring's and the word exchange's fragment programs `ringQ md n k` and
`wordQ md k`, after it, are instances by definition. -/

/-- **The ring exchange round program** at `n` workers and `k` rounds: in the round `r` the worker
`i` writes the four bytes of its word at `4 * (n * r + i)`, then reads the four bytes of the next
worker's word, at `4 * (n * r + (i + 1) % n)`. -/
def ringR (n k : ℕ) : Rounds ℕ where
  workers := n
  rounds := k
  writes r i := List.range' (4 * (n * r + i)) 4
  reads r i := List.range' (4 * (n * r + (i + 1) % n)) 4

/-- The write of the byte `j` of the worker `i`'s word in the round `r` of `ringR n k`. -/
def rwrE {n k : ℕ} (r : Fin k) (i : Fin n) (j : Fin 4) : (ringR n k).Ev :=
  ⟨r, i, .inl ⟨j, by simp [ringR]⟩⟩

/-- The read of the byte `j` of the next worker's word by the worker `i` in the round `r` of
`ringR n k`. -/
def rrdE {n k : ℕ} (r : Fin k) (i : Fin n) (j : Fin 4) : (ringR n k).Ev :=
  ⟨r, i, .inr (.inr (.inr (.inl ⟨j, by simp [ringR]⟩)))⟩

/-- The next worker of the ring. -/
def rnext {n : ℕ} (i : Fin n) : Fin n := ⟨(i + 1) % n, Nat.mod_lt _ (Nat.zero_lt_of_lt i.isLt)⟩

/-- The read `rrdE r i j` reads the byte `j` of the next worker's word. -/
theorem rloc_rrdE {n k : ℕ} (r : Fin k) (i : Fin n) (j : Fin 4) :
    (ringR n k).rloc (rrdE r i j) = some (4 * (n * (r : ℕ) + ((i : ℕ) + 1) % n) + (j : ℕ)) := by
  simp [Rounds.rloc, rrdE, ringR]

/-- The write `rwrE r i j` writes the byte `j` of the worker `i`'s word. -/
theorem wloc_rwrE {n k : ℕ} (r : Fin k) (i : Fin n) (j : Fin 4) :
    (ringR n k).wloc (rwrE r i j) = some (4 * (n * (r : ℕ) + (i : ℕ)) + (j : ℕ)) := by
  simp [Rounds.wloc, rwrE, ringR]

/-- The writes of `ringR n k` are disjoint (every `n` and `k`). -/
theorem rdisj (n k : ℕ) : (ringR n k).DisjointWrites := by
  intro r _
  show ((List.range n).flatMap fun i => List.range' (4 * (n * r + i)) 4).Nodup
  rw [List.nodup_flatMap]
  refine ⟨fun i _ => List.nodup_range', (List.pairwise_lt_range (n := n)).imp fun h a ha hb => ?_⟩
  simp only [List.mem_range'_1] at ha hb
  omega

/-- **The round value of `ringR n k` at a candidate** `X` with the map `f` and the synchronization
edges `s`: at all values `rv`, `wv`, `init` that agree with `X`'s reads-from and, where a read has
none, with the initial value, `candGraph X s` is race free and the image of the read of each byte
of the next worker's word in each round returns the value of the image of that worker's write of
the byte in the round. -/
def RingValue {n k : ℕ} (X : PTX.Cand) (f : (ringR n k).Ev → X.E) (s : X.E → X.E → Prop) :
    Prop :=
  ∀ (V : Type) (rv wv : X.E → ℕ → V) (init : ℕ → V), (∀ w r ℓ, X.rf w r ℓ → rv r ℓ = wv w ℓ) →
    (∀ r ℓ, (X.lab r).IsRead ∧ (X.lab r).Byte ℓ → (∀ w, ¬ X.rf w r ℓ) → rv r ℓ = init ℓ) →
    (candGraph X s).RaceFree ∧ ∀ (r : Fin k) (i : Fin n) (j : Fin 4),
      rv (f (rrdE r i j)) (4 * (n * (r : ℕ) + ((i : ℕ) + 1) % n) + (j : ℕ)) =
        wv (f (rwrE r (rnext i) j)) (4 * (n * (r : ℕ) + ((i : ℕ) + 1) % n) + (j : ℕ))

/-- `RingValue` from a round value theorem's conclusion at each read (every candidate, map and
synchronization edges, at least one worker and one round). -/
theorem ringValue_of {n k : ℕ} (hn : 0 < n) (hk : 0 < k) {X : PTX.Cand}
    {f : (ringR n k).Ev → X.E} {s : X.E → X.E → Prop}
    (h : ∀ (V : Type) (rv wv : X.E → ℕ → V) (init : ℕ → V),
      (∀ w r ℓ, X.rf w r ℓ → rv r ℓ = wv w ℓ) →
      (∀ r ℓ, (X.lab r).IsRead ∧ (X.lab r).Byte ℓ → (∀ w, ¬ X.rf w r ℓ) → rv r ℓ = init ℓ) →
      ∀ (y : (ringR n k).Ev) (ℓ : ℕ), (ringR n k).rloc y = some ℓ →
        (candGraph X s).RaceFree ∧ RoundValue f rv wv init y ℓ) :
    RingValue X f s := fun V rv wv init hv hi =>
  ⟨(h V rv wv init hv hi _ _ (rloc_rrdE ⟨0, hk⟩ ⟨0, hn⟩ 0)).1, fun r i j =>
    (h V rv wv init hv hi _ _ (rloc_rrdE r i j)).2.1 (rwrE r (rnext i) j) (wloc_rwrE r (rnext i) j)
      le_rfl fun _ _ h => h⟩

/-- **The word exchange round program** at `k` rounds: two workers; in the round `r` the worker
`i` writes the four bytes of its word at `8 * r + 4 * i`, then reads the four bytes of the other
worker's word, at `8 * r + 4 * (1 - i)`. -/
def wordR (k : ℕ) : Rounds ℕ where
  workers := 2
  rounds := k
  writes r i := List.range' (8 * r + 4 * i) 4
  reads r i := List.range' (8 * r + 4 * (1 - i)) 4

/-- The events of `wordR k` are finitely many (named, so that `decide` over them finds it). -/
instance wordFintype (k : ℕ) : Fintype (wordR k).Ev := inferInstance

/-- The write of the byte `j` of the worker `i`'s word in the round `r` of `wordR k`. -/
def wrE {k : ℕ} (r : Fin k) (i : Fin 2) (j : Fin 4) : (wordR k).Ev :=
  ⟨r, i, .inl ⟨j, by simp [wordR]⟩⟩

/-- The read of the byte `j` of the other worker's word by the worker `i` in the round `r` of
`wordR k`. -/
def rdE {k : ℕ} (r : Fin k) (i : Fin 2) (j : Fin 4) : (wordR k).Ev :=
  ⟨r, i, .inr (.inr (.inr (.inl ⟨j, by simp [wordR]⟩)))⟩

/-- The other worker of `wordR k`. -/
def mir (i : Fin 2) : Fin 2 := ⟨1 - i, by omega⟩

/-- The read `rdE r i j` reads the byte `j` of the other worker's word. -/
theorem rloc_rdE {k : ℕ} (r : Fin k) (i : Fin 2) (j : Fin 4) :
    (wordR k).rloc (rdE r i j) = some (8 * (r : ℕ) + 4 * (1 - (i : ℕ)) + (j : ℕ)) := by
  simp [Rounds.rloc, rdE, wordR]

/-- The write `wrE r i j` writes the byte `j` of the worker `i`'s word. -/
theorem wloc_wrE {k : ℕ} (r : Fin k) (i : Fin 2) (j : Fin 4) :
    (wordR k).wloc (wrE r i j) = some (8 * (r : ℕ) + 4 * (i : ℕ) + (j : ℕ)) := by
  simp [Rounds.wloc, wrE, wordR]

/-- **A round program of four-byte words** at `n` workers, `k` rounds and the word addresses `wa`
and `ra`: in the round `r` the worker `i` writes the four bytes at `wa r i`, then reads the four
bytes at `ra r i`. `ringR n k` is `xR n k (ringWA n) (ringRA n)` and `wordR k` is
`xR 2 k wordWA wordRA`, each by definition. -/
def xR (n k : ℕ) (wa ra : ℕ → ℕ → ℕ) : Rounds ℕ where
  workers := n
  rounds := k
  writes r i := List.range' (wa r i) 4
  reads r i := List.range' (ra r i) 4

/-- The word the worker `i` of the ring writes in the round `r`. -/
abbrev ringWA (n r i : ℕ) : ℕ := 4 * (n * r + i)

/-- The word the worker `i` of the ring reads in the round `r`: the next worker's. -/
abbrev ringRA (n r i : ℕ) : ℕ := 4 * (n * r + (i + 1) % n)

/-- The word the worker `i` of the word exchange writes in the round `r`. -/
abbrev wordWA (r i : ℕ) : ℕ := 8 * r + 4 * i

/-- The word the worker `i` of the word exchange reads in the round `r`: the other worker's. -/
abbrev wordRA (r i : ℕ) : ℕ := 8 * r + 4 * (1 - i)

/-- A round of the fragment program of `xR`: the weak four-byte store of `[1, 2, 3, 4]` at `a`,
the barrier `wsync md`, the weak four-byte load of `b` into the register `1`, and the barrier
again. -/
def xblk (md a b : ℕ) : List Instr :=
  .st a 4 (.imm [1, 2, 3, 4]) .weak .cta :: wsync md ++ .ld 1 b 4 .weak .cta :: wsync md

/-- **The fragment program of `xR n k wa ra`** with the barrier `wsync md` and `B` bytes: `n`
threads of one CTA, the thread `i` the rounds `xblk md (wa r i) (ra r i)` for `r < k`, the bytes
all `0` at the start. `ringQ md n k` is `xQ md n k (ringWA n) (ringRA n) (4 * n * k)` and
`wordQ md k` is `xQ md 2 k wordWA wordRA (8 * k)`, each by definition. -/
def xQ (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B : ℕ) : Litmus :=
  { threads := (List.range n).map fun i =>
      (List.range k).flatMap fun r => xblk md (wa r i) (ra r i),
    pos := fun t => (0, 0, 0, t), init := fun _ => 0, bytes := B }

/-- **`xR n k wa ra` is `mR` at one four-byte word written and one read** (every `n`, `k`, `wa` and
`ra`). -/
theorem mR_one (n k : ℕ) (wa ra : ℕ → ℕ → ℕ) :
    mR 4 n k 1 1 (fun r i _ => wa r i) (fun r i _ => ra r i) = xR n k wa ra := by
  unfold mR xR
  congr 1

/-- **`xQ md n k wa ra B` is `mQ` at one four-byte word written and one read** (every `md`, `n`,
`ra` and `B`). -/
theorem mQ_one (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B : ℕ) :
    mQ md 4 n k 1 1 (fun r i _ => wa r i) (fun r i _ => ra r i) B = xQ md n k wa ra B := by
  have h4 : ((List.range 4).map fun t => (t + 1).toUInt8) = [1, 2, 3, 4] := by decide
  simp only [mQ, xQ, mblk, xblk, mst, mld, h4, List.range_one, List.map_cons, List.map_nil,
    List.cons_append, List.nil_append]

/-- A round of `xQ` has `2 * s + 2` instructions, `s` the length of the barrier. -/
theorem xblk_len (md a b : ℕ) : (xblk md a b).length = 2 * (wsync md).length + 2 := by
  simp only [xblk, List.length_cons, List.length_append]
  omega

/-- The thread `a < n` of `xQ md n k wa ra B` runs its rounds. -/
theorem xinstrs {md n k a : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (ha : a < n) :
    (xQ md n k wa ra B).instrs a = (List.range k).flatMap fun r => xblk md (wa r a) (ra r a) := by
  simp [Litmus.instrs, xQ, List.getD_eq_getElem?_getD, List.getElem?_range ha]

/-- `xQ md n k wa ra B` has `n` threads. -/
theorem xthreads (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B : ℕ) :
    (xQ md n k wa ra B).threads.length = n := by
  simp [xQ]

/-- Each thread of `xQ md n k wa ra B` has `k` rounds of `2 * s + 2` instructions. -/
theorem xlen (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B : ℕ) :
    ∀ a < n, ((xQ md n k wa ra B).instrs a).length = k * (2 * (wsync md).length + 2) :=
  fun a ha => by
    rw [xinstrs ha, blocks_length (fun r => xblk md (wa r a) (ra r a)) (fun r => xblk_len md _ _) k]

/-- The position `j` of the thread `a < n` of `xQ md n k wa ra B`. -/
def xpos (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B a j : ℕ) (ha : a < n)
    (hj : j ≤ k * (2 * (wsync md).length + 2)) : InstrPos (xQ md n k wa ra B) :=
  ⟨(a, j), show a < _ ∧ j ≤ _ by rw [xthreads, xlen md n k wa ra B a ha]; exact ⟨ha, hj⟩⟩

/-- The round `r` of the thread `i` of the ring's fragment program: the weak four-byte store of
`[1, 2, 3, 4]` at `4 * (n * r + i)`, the barrier `wsync md`, the weak four-byte load of
`4 * (n * r + (i + 1) % n)` into the register `1`, and the barrier again. -/
def rblock (md n i r : ℕ) : List Instr :=
  .st (4 * (n * r + i)) 4 (.imm [1, 2, 3, 4]) .weak .cta :: wsync md ++
    .ld 1 (4 * (n * r + (i + 1) % n)) 4 .weak .cta :: wsync md

/-- **The fragment program of `ringR n k`** with the barrier `wsync md`: `n` threads of one CTA,
the thread `i` the rounds `rblock md n i r` for `r < k`, the `4 * n * k` bytes all `0` at the
start. -/
def ringQ (md n k : ℕ) : Litmus :=
  { threads := (List.range n).map fun i => (List.range k).flatMap (rblock md n i),
    pos := fun t => (0, 0, 0, t), init := fun _ => 0, bytes := 4 * n * k }

/-- A round has `2 * s + 2` instructions, `s` the length of the barrier. -/
theorem rblock_len (md n i r : ℕ) : (rblock md n i r).length = 2 * (wsync md).length + 2 :=
  xblk_len md (4 * (n * r + i)) (4 * (n * r + (i + 1) % n))

/-- The thread `a < n` of `ringQ md n k` runs its rounds. -/
theorem rinstrs {md n k a : ℕ} (ha : a < n) :
    (ringQ md n k).instrs a = (List.range k).flatMap (rblock md n a) :=
  xinstrs (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k) ha

/-- `ringQ md n k` has `n` threads. -/
theorem rthreads (md n k : ℕ) : (ringQ md n k).threads.length = n :=
  xthreads md n k (ringWA n) (ringRA n) (4 * n * k)

/-- Each thread of `ringQ md n k` has `k` rounds of `2 * s + 2` instructions. -/
theorem rlen (md n k : ℕ) :
    ∀ a < n, ((ringQ md n k).instrs a).length = k * (2 * (wsync md).length + 2) :=
  xlen md n k (ringWA n) (ringRA n) (4 * n * k)

/-- The position `j` of the thread `a < n` of `ringQ md n k`. -/
def rpos (md n k a j : ℕ) (ha : a < n) (hj : j ≤ k * (2 * (wsync md).length + 2)) :
    InstrPos (ringQ md n k) :=
  ⟨(a, j), show a < _ ∧ j ≤ _ by rw [rthreads, rlen md n k a ha]; exact ⟨ha, hj⟩⟩

/-- The round `r` of the thread `i`: the weak four-byte store of `[1, 2, 3, 4]` at `8 * r + 4 * i`,
the barrier `wsync md`, the weak four-byte load of `8 * r + 4 * (1 - i)` into the register `1`, and
the barrier again. -/
def wblock (md i r : ℕ) : List Instr :=
  .st (8 * r + 4 * i) 4 (.imm [1, 2, 3, 4]) .weak .cta :: wsync md ++
    .ld 1 (8 * r + 4 * (1 - i)) 4 .weak .cta :: wsync md

/-- **The fragment program of `wordR k`** with the barrier `wsync md`: two threads of one CTA,
the thread `i` the rounds `wblock md i r` for `r < k`, the `8 * k` bytes all `0` at the start. -/
def wordQ (md k : ℕ) : Litmus :=
  { threads := (List.range 2).map fun i => (List.range k).flatMap (wblock md i),
    pos := fun t => (0, 0, 0, t), init := fun _ => 0, bytes := 8 * k }

/-- `wordQ md k` has two threads. -/
theorem wthreads (md k : ℕ) : (wordQ md k).threads.length = 2 := by simp [wordQ]

/-- Each thread of `wordQ md k` has `k` rounds of `2 * s + 2` instructions. -/
theorem wlen (md k : ℕ) :
    ∀ a < 2, ((wordQ md k).instrs a).length = k * (2 * (wsync md).length + 2) :=
  xlen md 2 k wordWA wordRA (8 * k)

/-- The position `j` of the thread `a < 2` of `wordQ md k`. -/
def wpos (md k a j : ℕ) (ha : a < 2) (hj : j ≤ k * (2 * (wsync md).length + 2)) :
    InstrPos (wordQ md k) :=
  ⟨(a, j), show a < _ ∧ j ≤ _ by rw [wthreads, wlen md k a ha]; exact ⟨ha, hj⟩⟩

/-- The lockstep numbering of the positions of `wordQ md k` (`lock2`). -/
abbrev wE (md k : ℕ) :
    InstrPos (wordQ md k) ≃ Fin (2 * (k * (2 * (wsync md).length + 2) + 1)) :=
  (lock2 (wordQ md k) (wthreads md k) (wlen md k)).symm

/-- The lockstep interleaving of `wordQ md k`, with the dependencies of `Frag.Cands` (`linTr`). -/
abbrev wT (md k : ℕ) : PTX.Interleaving := linTr (wordQ md k) (wE md k)

/-- The label of the lockstep image of a position is the position's. -/
theorem wT_lab (md k : ℕ) (p : InstrPos (wordQ md k)) :
    (wT md k).lab (wE md k p) = posLabel (wordQ md k) p :=
  congrArg (posLabel (wordQ md k)) ((wE md k).symm_apply_apply p)

/-- The lockstep candidate of `wordQ md k` is in `Frag.Cands` at `lbL` when the program is placed
and in bounds (`lin_cands`). -/
theorem wcands {md k : ℕ} (hB : (wordQ md k).InBounds) (hP : (wordQ md k).Placed lbL) :
    Cands (wordQ md k) lbL (wT md k).toCand :=
  lin_cands hP hB _ (lock2_po _ (wthreads md k) (wlen md k))

/-! ## The embedding -/

/-- The offset in a round of the fragment program of the instruction that each phase of a round of
`wordR k` goes to, `s` the length of the barrier: the store, the first barrier's arrive (or release
fence), its wait (or acquire fence), the load, the second barrier's arrive (or release fence) and
its wait (or acquire fence). -/
def woff (s : ℕ) : ℕ → ℕ
  | 0 => 0
  | 1 => 1
  | 2 => s
  | 3 => s + 1
  | 4 => s + 2
  | _ => 2 * s + 1

/-- The offsets are at most the length of a round. -/
theorem woff_le (s p : ℕ) : woff s p ≤ 2 * s + 2 := by
  unfold woff
  split <;> omega

/-- **The map of `wordR k`'s events to the lockstep interleaving of `wordQ md k`**: the event of
the phase `p` of the worker `i` in the round `r` goes to the instruction `woff s p` of the round
`r` of the thread `i` (`s` the length of `wsync md`), numbered `2 * (r * S + woff s p) + i` by
`lock2` (`S` the length of a round). -/
def wf (md k : ℕ) (x : (wordR k).Ev) : Fin (wT md k).n :=
  ⟨2 * ((x.1 : ℕ) * (2 * (wsync md).length + 2) +
      woff (wsync md).length ((wordR k).phase x)) + x.2.1, by
    have h1 : ((x.1 : ℕ) + 1) * (2 * (wsync md).length + 2) ≤
        k * (2 * (wsync md).length + 2) := Nat.mul_le_mul_right _ x.1.isLt
    have h2 := woff_le (wsync md).length ((wordR k).phase x)
    have h3 : (x.2.1 : ℕ) < 2 := x.2.1.isLt
    rw [add_mul, one_mul] at h1
    show _ < 2 * (k * (2 * (wsync md).length + 2) + 1)
    omega⟩

/-- **The four byte reads of a load have one image** (every `md`, `k`, round, worker and bytes):
`wf` does not read the byte. -/
theorem wf_rd (md k : ℕ) (r : Fin k) (i : Fin 2) (j j' : Fin 4) :
    wf md k (rdE r i j) = wf md k (rdE r i j') := rfl

/-- **The four byte writes of a store have one image** (every `md`, `k`, round, worker and
bytes). -/
theorem wf_wr (md k : ℕ) (r : Fin k) (i : Fin 2) (j j' : Fin 4) :
    wf md k (wrE r i j) = wf md k (wrE r i j') := rfl

/-- The images of a round's byte reads and byte writes are four-byte accesses. -/
def WordWide (md k : ℕ) : Prop :=
  ∀ (r : Fin k) (i : Fin 2) (j : Fin 4),
    ((wT md k).lab (wf md k (rdE r i j))).kind = .read ∧
      ((wT md k).lab (wf md k (rdE r i j))).size = 4 ∧
      ((wT md k).lab (wf md k (wrE r i j))).kind = .write ∧
      ((wT md k).lab (wf md k (wrE r i j))).size = 4

/-- **The accesses of the fragment programs are four-byte** (`wordQ 1 1`, `wordQ 1 2`, `wordQ 2 1`
and `wordQ 2 2`, by `decide`): the image of each byte read is a four-byte load and that of each
byte write a four-byte store, so `wf` is not injective. -/
theorem word_wide : WordWide 1 1 ∧ WordWide 1 2 ∧ WordWide 2 1 ∧ WordWide 2 2 := by
  refine ⟨?_, ?_, ?_, ?_⟩ <;> (unfold WordWide; decide +kernel)

/-- **The lockstep candidate embeds `wordR k` at `wf`** (`Par.Rounds.CandEmbeds`; every `md` and
`k`, from facts about the bytes below `8 * k`, each decided at the sizes below;
`Par.Rounds.Test.candEmbeds_of`): each fiber of `wf` is of one round, worker and phase; the reads
and writes of the candidate of each byte are the images of `wordR k`'s, in both directions; the
candidate and `wordR k` access no other byte; and two steps of a worker in order with distinct
images are in program order. -/
theorem wemb {md k : ℕ}
    (hfib : ∀ x y : (wordR k).Ev, wf md k x = wf md k y →
      x.1 = y.1 ∧ x.2.1 = y.2.1 ∧ (wordR k).phase x = (wordR k).phase y)
    (hrd : ∀ (a : Fin (wT md k).n) (m : Fin (8 * k)),
      ((wT md k).lab a).IsRead ∧ ((wT md k).lab a).Byte m →
        ∃ x, wf md k x = a ∧ (wordR k).rloc x = some (m : ℕ))
    (hrd' : ∀ (x : (wordR k).Ev) (m : Fin (8 * k)), (wordR k).rloc x = some (m : ℕ) →
      ((wT md k).lab (wf md k x)).IsRead ∧ ((wT md k).lab (wf md k x)).Byte m)
    (hwr : ∀ (a : Fin (wT md k).n) (m : Fin (8 * k)),
      ((wT md k).lab a).IsWrite ∧ ((wT md k).lab a).Byte m →
        ∃ x, wf md k x = a ∧ (wordR k).wloc x = some (m : ℕ))
    (hwr' : ∀ (x : (wordR k).Ev) (m : Fin (8 * k)), (wordR k).wloc x = some (m : ℕ) →
      ((wT md k).lab (wf md k x)).IsWrite ∧ ((wT md k).lab (wf md k x)).Byte m)
    (hb : ∀ a : Fin (wT md k).n, ((wT md k).lab a).addr + ((wT md k).lab a).size ≤ 8 * k)
    (hloc : ∀ x : (wordR k).Ev,
      ((wordR k).rloc x).getD 0 < 8 * k ∧ ((wordR k).wloc x).getD 0 < 8 * k)
    (hpo : ∀ x y : (wordR k).Ev, x.2.1 = y.2.1 →
      (wordR k).time x < (wordR k).time y ∨
        (wordR k).time x = (wordR k).time y ∧ (wordR k).idx x < (wordR k).idx y →
      wf md k x ≠ wf md k y →
      wf md k x < wf md k y ∧ ((wT md k).lab (wf md k x)).SameThread ((wT md k).lab (wf md k y))) :
    CandEmbeds (wordR k) (wT md k).toCand (wf md k) :=
  GPUCore.Par.Rounds.Test.candEmbeds_of (X := (wT md k).toCand) (8 * k) hfib
    (fun a m => ⟨hrd a m, fun ⟨x, hx, hm⟩ => hx ▸ hrd' x m hm⟩)
    (fun a m => ⟨hwr a m, fun ⟨x, hx, hm⟩ => hx ▸ hwr' x m hm⟩) hb hloc
    (fun x y h h' hne => hpo x y h h' hne)

/-! ## The round values -/

/-- **The round value of `wordR k` at a candidate** `X` with the map `f` and the synchronization
edges `s`: at all values `rv`, `wv`, `init` that agree with `X`'s reads-from and, where a read has
none, with the initial value, `candGraph X s` is race free and the image of the read of each byte
of the other worker's word in each round returns the value of the image of that worker's write of
the byte in the round. -/
def WordValue {k : ℕ} (X : PTX.Cand) (f : (wordR k).Ev → X.E) (s : X.E → X.E → Prop) : Prop :=
  ∀ (V : Type) (rv wv : X.E → ℕ → V) (init : ℕ → V), (∀ w r ℓ, X.rf w r ℓ → rv r ℓ = wv w ℓ) →
    (∀ r ℓ, (X.lab r).IsRead ∧ (X.lab r).Byte ℓ → (∀ w, ¬ X.rf w r ℓ) → rv r ℓ = init ℓ) →
    (candGraph X s).RaceFree ∧ ∀ (r : Fin k) (i : Fin 2) (j : Fin 4),
      rv (f (rdE r i j)) (8 * (r : ℕ) + 4 * (1 - (i : ℕ)) + (j : ℕ)) =
        wv (f (wrE r (mir i) j)) (8 * (r : ℕ) + 4 * (1 - (i : ℕ)) + (j : ℕ))

/-- `WordValue` from a round value theorem's conclusion at each read (every candidate, map and
synchronization edges, at least one round). -/
theorem wordValue_of {k : ℕ} (hk : 0 < k) {X : PTX.Cand} {f : (wordR k).Ev → X.E}
    {s : X.E → X.E → Prop}
    (h : ∀ (V : Type) (rv wv : X.E → ℕ → V) (init : ℕ → V),
      (∀ w r ℓ, X.rf w r ℓ → rv r ℓ = wv w ℓ) →
      (∀ r ℓ, (X.lab r).IsRead ∧ (X.lab r).Byte ℓ → (∀ w, ¬ X.rf w r ℓ) → rv r ℓ = init ℓ) →
      ∀ (y : (wordR k).Ev) (ℓ : ℕ), (wordR k).rloc y = some ℓ →
        (candGraph X s).RaceFree ∧ RoundValue f rv wv init y ℓ) :
    WordValue X f s := fun V rv wv init hv hi =>
  ⟨(h V rv wv init hv hi _ _ (rloc_rdE ⟨0, hk⟩ 0 0)).1, fun r i j =>
    (h V rv wv init hv hi _ _ (rloc_rdE r i j)).2.1 (wrE r (mir i) j) (wloc_wrE r (mir i) j)
      le_rfl fun _ _ h => h⟩

/-- **`WordValue` is `RingValue` at two workers** (every round count, candidate, map and
synchronization edges): the other worker `mir i` is the next one, `rnext i`, and the word it
writes, at `8 * r + 4 * (1 - i)`, is at `4 * (2 * r + (i + 1) % 2)`. -/
theorem wordValue_ring {k : ℕ} {X : PTX.Cand} {f : (wordR k).Ev → X.E} {s : X.E → X.E → Prop}
    (h : RingValue (n := 2) (k := k) X f s) : WordValue X f s := fun V rv wv init hv hi =>
  ⟨(h V rv wv init hv hi).1, fun r i j => by
    have hi2 := i.isLt
    have e : 8 * (r : ℕ) + 4 * (1 - (i : ℕ)) + (j : ℕ) =
        4 * (2 * (r : ℕ) + ((i : ℕ) + 1) % 2) + (j : ℕ) := by omega
    have hm : mir i = rnext i := Fin.ext (show 1 - (i : ℕ) = ((i : ℕ) + 1) % 2 by omega)
    rw [e, hm]
    exact (h V rv wv init hv hi).2 r i j⟩

/-- **The barrier program at SC and PTX95**: the lockstep candidate of `wordQ 1 k` is in
`Frag.Cands`, embeds `wordR k` at `wf 1 k`, is SC-consistent with `WordValue` at SC's
synchronization edges, and at every option PTX95 allows it, with `WordValue` at `Cand.SW`. -/
def WordBar (k : ℕ) : Prop :=
  Cands (wordQ 1 k) lbL (wT 1 k).toCand ∧ CandEmbeds (wordR k) (wT 1 k).toCand (wf 1 k) ∧
    (wT 1 k).toCand.SCConsistent ∧
    WordValue (wT 1 k).toCand (wf 1 k) (fun a b =>
      (wT 1 k).toCand.Com a b ∨ (wT 1 k).toCand.BarSW a b ∨ (wT 1 k).toCand.sc a b) ∧
    ∀ o : PTXOptions, (wT 1 k).toCand.Allowed o ∧
      WordValue (wT 1 k).toCand (wf 1 k) ((wT 1 k).toCand.SW o.fenceProxy)

/-- **`WordBar k` from facts decided at `k`** (every `k ≥ 1` at which the program is placed and in
bounds, every arrive of the lockstep interleaving precedes each wait of its barrier and phase,
`wf 1 k` embeds `wordR k`, sends each barrier to `Cand.BarSW`, the writes of `wordR k` are
disjoint and two distinct writes of the interleaving access disjoint bytes): the interleaving is
valid, so its candidate is SC-consistent (`scConsistent_iff`) and PTX95 allows it (`tsc_ww`: no
two writes conflict); its labels are of one view and the generic proxy (`posLabel_ev`) and its
base causality order is irreflexive (`base_lt`); `sc_round_value` and `ptx95_round_value`. -/
theorem wbar_of {k : ℕ} (hk : 0 < k) (hB : (wordQ 1 k).InBounds) (hP : (wordQ 1 k).Placed lbL)
    (hsw : ∀ a b : Fin (wT 1 k).n, (wT 1 k).toCand.BarSW a b → a < b)
    (hE : CandEmbeds (wordR k) (wT 1 k).toCand (wf 1 k))
    (hbar : ∀ x y, (wordR k).Bar x y → (wT 1 k).toCand.BarSW (wf 1 k x) (wf 1 k y))
    (hD : (wordR k).DisjointWrites)
    (hwd : ∀ a b : Fin (wT 1 k).n, ((wT 1 k).lab a).IsWrite → ((wT 1 k).lab b).IsWrite → a ≠ b →
      ((wT 1 k).lab a).addr + ((wT 1 k).lab a).size ≤ ((wT 1 k).lab b).addr ∨
        ((wT 1 k).lab b).addr + ((wT 1 k).lab b).size ≤ ((wT 1 k).lab a).addr) :
    WordBar k := by
  have hv : (wT 1 k).Valid := ⟨fun _ _ h => h.1.1, fun _ _ h => h.1.1, hsw⟩
  have hX : (wT 1 k).toCand.SCConsistent :=
    (PTX.Interleaving.scConsistent_iff hv).2 ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩
  have hA : ∀ o, (wT 1 k).toCand.Allowed o := fun o =>
    tsc_ww o hv fun w w' ℓ hw hw' hc _ => by
      obtain ⟨hne, hb, hb', -⟩ := hc
      have h1 : ((wT 1 k).lab w).addr ≤ ℓ := hb.2.1
      have h2 : ℓ < ((wT 1 k).lab w).addr + ((wT 1 k).lab w).size := hb.2.2
      have h3 : ((wT 1 k).lab w').addr ≤ ℓ := hb'.2.1
      have h4 : ℓ < ((wT 1 k).lab w').addr + ((wT 1 k).lab w').size := hb'.2.2
      rcases hwd w w' hw hw' hne with h | h <;> omega
  have hvw : ∀ a b, ((wT 1 k).toCand.lab a).view = ((wT 1 k).toCand.lab b).view := fun a b => by
    obtain ⟨_, h⟩ := posLabel_ev (wordQ 1 k) ((wE 1 k).symm a)
    obtain ⟨_, h'⟩ := posLabel_ev (wordQ 1 k) ((wE 1 k).symm b)
    show (posLabel _ _).view = (posLabel _ _).view
    rw [h, h', evLabel_view, evLabel_view]
  have hg : ∀ a, ((wT 1 k).toCand.lab a).Generic := fun a => by
    obtain ⟨_, h⟩ := posLabel_ev (wordQ 1 k) ((wE 1 k).symm a)
    show (posLabel _ _).Generic
    rw [h]
    exact evLabel_generic _ _
  refine ⟨wcands hB hP, hE, hX, wordValue_of hk fun V rv wv init hrv hi y ℓ hy =>
    sc_round_value hD hX hE hbar rv wv init hrv hi hy, fun o => ⟨hA o, ?_⟩⟩
  exact wordValue_of hk fun V rv wv init hrv hi y ℓ hy =>
    ptx95_round_value hD (hA o) hvw hg (fun _ _ _ h => ne_of_lt h.1)
      (fun _ h => (PTX.Interleaving.base_lt hv o.fenceProxy h).ne rfl) hE hbar rv wv init hrv hi
      hy

/-- The conditions of `Cand.HsaBarSync` from the release fence `F` to the acquire fence `G`
through the arrive `A`, the next instruction of `F`'s thread, and the wait `W`, the instruction
before `G` in its thread, all decidable: the fences' kinds, semantics and CTA scope, one CTA, `A`
after `F` and `G` after `W` in program order, and `A` before `W` in program order or of one
barrier, phase and CTA with `W` not before `A` (`Cand.HsaBarPart`). -/
def SyncAt (T : PTX.Interleaving) (F A W G : Fin T.n) : Prop :=
  (A : ℕ) = (F : ℕ) + 2 ∧ (W : ℕ) + 2 = (G : ℕ) ∧
  (T.lab F).kind = .fence ∧ (T.lab F).sem = .release ∧ (T.lab F).scope = .cta ∧
  (T.lab G).kind = .fence ∧ (T.lab G).sem = .acquire ∧ (T.lab G).scope = .cta ∧
  (T.lab F).gpu = (T.lab G).gpu ∧ (T.lab F).cluster = (T.lab G).cluster ∧
  (T.lab F).cta = (T.lab G).cta ∧ (F < A ∧ (T.lab F).SameThread (T.lab A)) ∧
  (T.lab A).kind = .barArrive ∧ (T.lab W).kind = .barWait ∧
  ((A < W ∧ (T.lab A).SameThread (T.lab W)) ∨
    ((T.lab A).bar = (T.lab W).bar ∧ (T.lab A).phase = (T.lab W).phase ∧
      (T.lab A).gpu = (T.lab W).gpu ∧ (T.lab A).cluster = (T.lab W).cluster ∧
      (T.lab A).cta = (T.lab W).cta ∧ ¬ (W < A ∧ (T.lab W).SameThread (T.lab A)))) ∧
  (W < G ∧ (T.lab W).SameThread (T.lab G))

/-- `SyncAt` is decidable (so that `decide` over the barriers of `wordR k` finds one instance). -/
instance syncAtDecidable (T : PTX.Interleaving) (F A W G : Fin T.n) :
    Decidable (SyncAt T F A W G) := by
  unfold SyncAt
  infer_instance

/-- **`SyncAt` gives barrier synchronization** (AMDGPU-BAR-SW, `Cand.HsaBarSync`; every
interleaving): the fences are a release and an acquire of CTA scope in one CTA, so their scopes
are inclusive (`Cand.HsaInclusive`), and the arrive and the wait execute one before the other
(`Cand.HsaBarExec`, one step). -/
theorem hsa_of {T : PTX.Interleaving} {F A W G : Fin T.n} (h : SyncAt T F A W G) :
    T.toCand.HsaBarSync F G := by
  obtain ⟨-, -, kF, sF, cF, kG, sG, cG, gg, cl, ct, hFA, kA, kW, hAW, hWG⟩ := h
  refine ⟨kF, .inl sF, kG, .inl sG, ⟨?_, ?_⟩, A, W, hFA, kA,
    .single ⟨.inl kA, .inr kW, ?_⟩, kW, hWG⟩
  · show (T.lab F).hsaNorm.Includes (T.lab G).hsaNorm
    simp [PTX.Label.hsaNorm, PTX.Label.Includes, PTX.Label.SameCta, PTX.Label.SameCluster, cF,
      gg, cl, ct]
  · show (T.lab G).hsaNorm.Includes (T.lab F).hsaNorm
    simp [PTX.Label.hsaNorm, PTX.Label.Includes, PTX.Label.SameCta, PTX.Label.SameCluster, cG,
      gg, cl, ct]
  · rcases hAW with h | ⟨hb, hp, hgp, hcl, hct, hn⟩
    · exact .inl h
    · exact .inr ⟨⟨kA, kW, hb, hp, ⟨hgp, hcl⟩, hct⟩, hn⟩

/-- **The fenced barrier program at the HSA model**: the lockstep candidate of `wordQ 2 k` is in
`Frag.Cands`, embeds `wordR k` at `wf 2 k` (the arrives and waits of `wordR k` to the release and
acquire fences), the HSA model allows it, each barrier of `wordR k` goes to `Cand.HsaBarSync`, and
`WordValue` holds at the HSA model's synchronization edges. -/
def WordHSA (k : ℕ) : Prop :=
  Cands (wordQ 2 k) lbL (wT 2 k).toCand ∧ CandEmbeds (wordR k) (wT 2 k).toCand (wf 2 k) ∧
    (wT 2 k).toCand.AMDConsistent ∧
    (∀ x y, (wordR k).Bar x y → (wT 2 k).toCand.HsaBarSync (wf 2 k x) (wf 2 k y)) ∧
    WordValue (wT 2 k).toCand (wf 2 k) fun a b =>
      (wT 2 k).toCand.HsaSSO a b ∨ (wT 2 k).toCand.HsaBarSync a b

/-- **`WordHSA k` from facts decided at `k`** (every `k ≥ 1` at which the program is placed and in
bounds, every arrive of the lockstep interleaving precedes each wait of its barrier and phase,
`wf 2 k` embeds `wordR k`, `SyncAt` holds at the images of each barrier with some arrive and wait,
and the writes of `wordR k` are disjoint): the candidate is SC-consistent, so the HSA model allows
it (`SCConsistent.amdConsistent`); `hsa_of` and `amd_round_value`. -/
theorem whsa_of {k : ℕ} (hk : 0 < k) (hB : (wordQ 2 k).InBounds) (hP : (wordQ 2 k).Placed lbL)
    (hsw : ∀ a b : Fin (wT 2 k).n, (wT 2 k).toCand.BarSW a b → a < b)
    (hE : CandEmbeds (wordR k) (wT 2 k).toCand (wf 2 k))
    (hsync : ∀ x y, (wordR k).Bar x y → ∃ A W, SyncAt (wT 2 k) (wf 2 k x) A W (wf 2 k y))
    (hD : (wordR k).DisjointWrites) : WordHSA k := by
  have hv : (wT 2 k).Valid := ⟨fun _ _ h => h.1.1, fun _ _ h => h.1.1, hsw⟩
  have hX : (wT 2 k).toCand.AMDConsistent := ((PTX.Interleaving.scConsistent_iff hv).2
    ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩).amdConsistent
  have hbar : ∀ x y, (wordR k).Bar x y → (wT 2 k).toCand.HsaBarSync (wf 2 k x) (wf 2 k y) :=
    fun x y h => by
      obtain ⟨A, W, hs⟩ := hsync x y h
      exact hsa_of hs
  exact ⟨wcands hB hP, hE, hX, hbar, wordValue_of hk fun V rv wv init hrv hi y ℓ hy =>
    amd_round_value hD hX (fun _ _ _ h => ne_of_lt h.1) hE hbar rv wv init hrv hi hy⟩

/-- **The round value of the word exchange program at SC and PTX95** (two
examples, `wordQ 1 1` and `wordQ 1 2` at `lbL`, each premise of `wbar_of` decided): at the
lockstep candidate of the fragment program, in `Frag.Cands`, `wf` embeds `wordR k` with each
four-byte access the image of four byte accesses; the candidate is SC-consistent, PTX95 allows it
at every option, and at all values that agree with its reads-from and initial value it is race
free and each byte the worker `i` loads in the round `r` has the value the other worker's
four-byte store of the round wrote (`sc_round_value`, `ptx95_round_value`). -/
theorem word_bar : WordBar 1 ∧ WordBar 2 := by
  constructor
  · refine wbar_of (k := 1) (by norm_num) (by decide +kernel) (by decide +kernel) ?_ ?_ ?_ ?_ ?_
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · refine wemb (by decide +kernel) ?_ ?_ ?_ ?_ (by decide +kernel) (by decide +kernel)
        (by decide +kernel) <;>
      simp only [PTX.Label.IsRead, PTX.Label.IsWrite, PTX.Label.IsMem, PTX.Label.Byte] <;>
      decide +kernel
    · unfold Rounds.Bar PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · unfold Rounds.DisjointWrites
      decide +kernel
    · simp only [PTX.Label.IsWrite]
      decide +kernel
  · refine wbar_of (k := 2) (by norm_num) (by decide +kernel) (by decide +kernel) ?_ ?_ ?_ ?_ ?_
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · refine wemb (by decide +kernel) ?_ ?_ ?_ ?_ (by decide +kernel) (by decide +kernel)
        (by decide +kernel) <;>
      simp only [PTX.Label.IsRead, PTX.Label.IsWrite, PTX.Label.IsMem, PTX.Label.Byte] <;>
      decide +kernel
    · unfold Rounds.Bar PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · unfold Rounds.DisjointWrites
      decide +kernel
    · simp only [PTX.Label.IsWrite]
      decide +kernel

/-- **The round value of the fenced word exchange program at the HSA model** (two
examples, `wordQ 2 1` and `wordQ 2 2` at `lbL`, each premise of `whsa_of` decided): at the
lockstep candidate of the fragment program with each barrier between a workgroup-scope release
fence and a workgroup-scope acquire fence, in `Frag.Cands`, `wf` embeds `wordR k` (the arrives and
waits of `wordR k` to the fences); the HSA model allows the candidate, each barrier of `wordR k`
goes to `Cand.HsaBarSync` from the release fence to the acquire fence, and at all values that
agree with its reads-from and initial value it is race free and each byte the worker `i` loads in
the round `r` has the value the other worker's store of the round wrote (`amd_round_value`). -/
theorem word_hsa : WordHSA 1 ∧ WordHSA 2 := by
  constructor
  · refine whsa_of (k := 1) (by norm_num) (by decide +kernel) (by decide +kernel) ?_ ?_ ?_ ?_
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · refine wemb (by decide +kernel) ?_ ?_ ?_ ?_ (by decide +kernel) (by decide +kernel)
        (by decide +kernel) <;>
      simp only [PTX.Label.IsRead, PTX.Label.IsWrite, PTX.Label.IsMem, PTX.Label.Byte] <;>
      decide +kernel
    · unfold Rounds.Bar
      decide +kernel
    · unfold Rounds.DisjointWrites
      decide +kernel
  · refine whsa_of (k := 2) (by norm_num) (by decide +kernel) (by decide +kernel) ?_ ?_ ?_ ?_
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
      decide +kernel
    · refine wemb (by decide +kernel) ?_ ?_ ?_ ?_ (by decide +kernel) (by decide +kernel)
        (by decide +kernel) <;>
      simp only [PTX.Label.IsRead, PTX.Label.IsWrite, PTX.Label.IsMem, PTX.Label.Byte] <;>
      decide +kernel
    · unfold Rounds.Bar
      decide +kernel
    · unfold Rounds.DisjointWrites
      decide +kernel

/-! ## The control: the program without its barriers -/

/-- **The program without its barriers has a stale read**: a numbering `e` of the positions of
`wordQ 0 k` whose candidate is in `Frag.Cands`, SC-consistent, allowed by PTX95 at every option
and by the HSA model, at which the load `p` (the thread 1's of the last round, `k - 1`, of the
four bytes at `8 * (k - 1)`) reads each of its bytes from no write, so returns the initial value at
all values that agree with the initial value where a read has no write, though the store `q` (the
thread 0's of that round) writes those bytes: the round value of `wordR k` there is `q`'s. -/
def WordStale (k : ℕ) : Prop :=
  ∃ (n : ℕ) (e : InstrPos (wordQ 0 k) ≃ Fin n) (p q : InstrPos (wordQ 0 k)),
    Cands (wordQ 0 k) lbL (linTr (wordQ 0 k) e).toCand ∧
    (∀ o, (linTr (wordQ 0 k) e).toCand.Allowed o) ∧
    (linTr (wordQ 0 k) e).toCand.AMDConsistent ∧ (linTr (wordQ 0 k) e).toCand.SCConsistent ∧
    p.1 = (1, 2 * k - 1) ∧ ((posLabel (wordQ 0 k) p).IsRead ∧
      (posLabel (wordQ 0 k) p).addr = 8 * (k - 1) ∧ (posLabel (wordQ 0 k) p).size = 4) ∧
    q.1 = (0, 2 * k - 2) ∧ ((posLabel (wordQ 0 k) q).IsWrite ∧
      (posLabel (wordQ 0 k) q).addr = 8 * (k - 1) ∧ (posLabel (wordQ 0 k) q).size = 4) ∧
    ∀ ℓ, (posLabel (wordQ 0 k) p).Byte ℓ → (linTr (wordQ 0 k) e).toCand.ReadsInit (e p) ℓ ∧
      ∀ (V : Type) (rv : Fin n → ℕ → V) (init : ℕ → V),
        (∀ r ℓ, ((linTr (wordQ 0 k) e).lab r).IsRead ∧ ((linTr (wordQ 0 k) e).lab r).Byte ℓ →
          (∀ w, ¬ (linTr (wordQ 0 k) e).toCand.rf w r ℓ) → rv r ℓ = init ℓ) →
        rv (e p) ℓ = init ℓ

/-- **`WordStale k` from facts decided at `k`** (every `k ≥ 1` at which `wordQ 0 k` is placed and
in bounds, its labels are weak accesses or exits, two distinct writes of the lockstep
interleaving access disjoint bytes, the thread 1's positions before `p` write no byte of `p`'s
word, and `p` and `q` are the load and the store): a numbering with `p` before every position of
the thread 0 (`lin_first`), whose candidate PTX95 allows (`weak_allowed`) and the HSA model allows
(`weak_amd`), and at which `p` reads from no write (`lin_readsInit`). -/
theorem wstale_of {k : ℕ} (hk : 0 < k) (hB : (wordQ 0 k).InBounds)
    (hP : (wordQ 0 k).Placed lbL)
    (hw : ∀ a : Fin (wT 0 k).n, ((wT 0 k).lab a).sem = .weak ∧
      (((wT 0 k).lab a).kind = .read ∨ ((wT 0 k).lab a).kind = .write ∨
        ((wT 0 k).lab a).kind = .exit))
    (hwd : ∀ a b : Fin (wT 0 k).n, ((wT 0 k).lab a).IsWrite → ((wT 0 k).lab b).IsWrite → a ≠ b →
      ((wT 0 k).lab a).addr + ((wT 0 k).lab a).size ≤ ((wT 0 k).lab b).addr ∨
        ((wT 0 k).lab b).addr + ((wT 0 k).lab b).size ≤ ((wT 0 k).lab a).addr)
    (hnw : ∀ a : Fin (wT 0 k).n, ((wE 0 k).symm a).1.1 = 1 → ((wE 0 k).symm a).1.2 < 2 * k - 1 →
      ((wT 0 k).lab a).IsWrite → ((wT 0 k).lab a).addr + ((wT 0 k).lab a).size ≤ 8 * (k - 1) ∨
        8 * (k - 1) + 4 ≤ ((wT 0 k).lab a).addr)
    (hld : ∀ a : Fin (wT 0 k).n, ((wE 0 k).symm a).1 = (1, 2 * k - 1) →
      ((wT 0 k).lab a).IsRead ∧ ((wT 0 k).lab a).addr = 8 * (k - 1) ∧ ((wT 0 k).lab a).size = 4)
    (hst : ∀ a : Fin (wT 0 k).n, ((wE 0 k).symm a).1 = (0, 2 * k - 2) →
      ((wT 0 k).lab a).IsWrite ∧ ((wT 0 k).lab a).addr = 8 * (k - 1) ∧
        ((wT 0 k).lab a).size = 4) :
    WordStale k := by
  have hj : ∀ j < 2 * k, j ≤ k * (2 * (wsync 0).length + 2) := fun j hj => by
    show j ≤ k * (2 * 0 + 2)
    omega
  have hW : AllWeak (wordQ 0 k) := fun x => by
    have := hw (wE 0 k x)
    rwa [wT_lab] at this
  have hWD : WriteDisjoint (wordQ 0 k) := fun x y ℓ hx hy hbx hby => by
    by_contra hne
    have h := hwd (wE 0 k x) (wE 0 k y) (by rw [wT_lab]; exact hx) (by rw [wT_lab]; exact hy)
      ((wE 0 k).injective.ne hne)
    simp only [wT_lab] at h
    obtain ⟨-, h1, h2⟩ := hbx
    obtain ⟨-, h3, h4⟩ := hby
    omega
  let p := wpos 0 k 1 (2 * k - 1) (by norm_num) (hj _ (by omega))
  let q := wpos 0 k 0 (2 * k - 2) (by norm_num) (hj _ (by omega))
  have hpl := hld (wE 0 k p) ((congrArg Subtype.val ((wE 0 k).symm_apply_apply p)).trans rfl)
  have hql := hst (wE 0 k q) ((congrArg Subtype.val ((wE 0 k).symm_apply_apply q)).trans rfl)
  simp only [wT_lab] at hpl hql
  obtain ⟨n, e, he, hfirst⟩ := lin_first (wordQ 0 k) p
  refine ⟨n, e, p, q, lin_cands hP hB e he, weak_allowed hW hWD e, weak_amd hW e,
    (PTX.Interleaving.scConsistent_iff (weak_valid hW e)).2
      ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩, rfl, hpl, rfl, hql, fun ℓ hℓ => ?_⟩
  obtain ⟨hpr, hpa, hps⟩ := hpl
  obtain ⟨-, hℓ1, hℓ2⟩ := hℓ
  have hr := (lin_readsInit (ℓ := ℓ) e he hfirst hpr ⟨Or.inl hpr, hℓ1, hℓ2⟩
    fun x hx hxw hxb => by
      have h := hnw (wE 0 k x) (by rw [Equiv.symm_apply_apply]; exact hx.1)
        (by rw [Equiv.symm_apply_apply]; exact hx.2) (by rw [wT_lab]; exact hxw)
      rw [wT_lab] at h
      obtain ⟨-, h1, h2⟩ := hxb
      omega).1
  exact ⟨hr, fun V rv init hi => hi (e p) ℓ ⟨hr.1, hr.2.1⟩ hr.2.2⟩

/-- **The control: without the barriers the round value fails** (two examples,
`wordQ 0 1` and `wordQ 0 2` at `lbL`, each premise of `wstale_of` decided): the program of
`word_bar` and `word_hsa` with its barriers and fences removed has a candidate in `Frag.Cands`,
SC-consistent and allowed by PTX95 at every option and by the HSA model, at which the thread 1's
four-byte load of the last round (the first at `k = 1`, the second at `k = 2`) returns the initial
value of each of its bytes, though the thread 0's four-byte store of that round writes them and
`wordR k`'s round value is that store's. What this control removes is the barriers of the
program: `wordQ 0 k` has no instruction for the arrives and waits of `wordR k`. `swapNB_stale`
below keeps them and an embedding and removes only the barrier synchronization. -/
theorem word_stale : WordStale 1 ∧ WordStale 2 := by
  constructor
  · refine wstale_of (k := 1) (by norm_num) (by decide +kernel) (by decide +kernel)
      (by decide +kernel) ?_ ?_ ?_ ?_ <;>
    simp only [PTX.Label.IsRead, PTX.Label.IsWrite] <;> decide +kernel
  · refine wstale_of (k := 2) (by norm_num) (by decide +kernel) (by decide +kernel)
      (by decide +kernel) ?_ ?_ ?_ ?_ <;>
    simp only [PTX.Label.IsRead, PTX.Label.IsWrite] <;> decide +kernel

/-! ## The abstract control: the embedding kept, the barrier synchronization removed

`word_stale` removes the barriers from the program. The control below (it was
GPUCoreTest/Rounds.lean's before round 187) keeps the round program's arrives and waits and a
candidate that embeds it, and removes only the barrier synchronization between the workers. It is
an abstract SC candidate, a PTX interleaving of the events of `Par.Rounds.Test.swap 2`, not a
candidate of a fragment program (its names, in `Par.Rounds.Test`, are those of aebe1c96): at
`wordQ 1 k` every candidate in `Frag.Cands` has the barrier synchronization (`x_bar` at the word
addresses), so no candidate of that program can remove it. -/

end GPUCore.Par.Rounds.FragTest

/- The control keeps the names of aebe1c96's GPUCoreTest/Rounds.lean, in its namespace. -/
namespace GPUCore.Par.Rounds.Test

/-- The label of the position `p` of `swapTrNB`: the step `p % 6` of the worker `p % 12 / 6` in
the round `p / 12`, labelled as in `swapLab` except that the arrives and waits of a worker are of
its own barrier, the barrier `p % 12 / 6`, so that no barrier joins the two workers. -/
def swapLabNB (p : Fin 24) : PTX.Label :=
  { kind := if (p : ℕ) % 6 = 0 then .write else if (p : ℕ) % 6 = 3 then .read
      else if (p : ℕ) % 6 % 3 = 1 then .barArrive else .barWait
    sem := .weak, scope := .cta, thread := (p : ℕ) % 12 / 6, cta := 0, cluster := 0, gpu := 0,
    proxy := none, addr := if (p : ℕ) % 6 = 0 then (p : ℕ) % 12 / 6 else 1 - (p : ℕ) % 12 / 6,
    size := 1, bar := (p : ℕ) % 12 / 6, phase := 2 * ((p : ℕ) / 12) + (p : ℕ) % 6 / 3,
    mem := .device }

/-- **`swap 2` as a PTX interleaving without a barrier between the workers**: in each round the
six steps of the worker 0, then those of the worker 1 (the position of the step `k` of the worker
`i` in the round `r` is `12 * r + 6 * i + k`), labelled by `swapLabNB`, with no dependency. -/
def swapTrNB : PTX.Interleaving := swapTrOf swapLabNB

/-- The positions in `swapTrNB` of `swap 2`'s events are below 24 (by `decide`). -/
theorem swapPosNB_lt :
    ∀ x : (swap 2).Ev, 12 * (x.1 : ℕ) + 6 * (x.2.1 : ℕ) + (swap 2).phase x < 24 := by
  decide

/-- The position in `swapTrNB` of an event of `swap 2`: `12 * round + 6 * worker + step`. -/
def swapPosNB (x : (swap 2).Ev) : Fin 24 :=
  ⟨12 * (x.1 : ℕ) + 6 * (x.2.1 : ℕ) + (swap 2).phase x, swapPosNB_lt x⟩

/-- `swapTrNB`'s reads of the bytes 0 and 1 are the images under `swapPosNB` of `swap 2`'s
(by `decide`). -/
theorem swapNB_rd : ∀ a : Fin 24, ∀ m : Fin 2, (swapLabNB a).IsRead ∧ (swapLabNB a).Byte m ↔
    ∃ x, swapPosNB x = a ∧ (swap 2).rloc x = some (m : ℕ) := by
  simp only [PTX.Label.IsRead, PTX.Label.IsWrite, PTX.Label.IsMem, PTX.Label.Byte]; decide

/-- `swapTrNB`'s writes of the bytes 0 and 1 are the images under `swapPosNB` of `swap 2`'s
(by `decide`). -/
theorem swapNB_wr : ∀ a : Fin 24, ∀ m : Fin 2, (swapLabNB a).IsWrite ∧ (swapLabNB a).Byte m ↔
    ∃ x, swapPosNB x = a ∧ (swap 2).wloc x = some (m : ℕ) := by
  simp only [PTX.Label.IsRead, PTX.Label.IsWrite, PTX.Label.IsMem, PTX.Label.Byte]; decide

/-- **The abstract control: the embedding kept, the barrier synchronization removed** (values in
`ℕ`; an abstract SC candidate of `swap 2`'s events, not a run or a candidate of a fragment
program): `swapTrNB`'s candidate is SC-consistent, and `swapPosNB` embeds `swap 2` in it
(`Par.Rounds.CandEmbeds`, by `candEmbeds_of`), its arrives and waits included, but the first
arrive of the worker 0 and the first wait of the worker 1 are not barrier synchronization in it
(`Cand.BarSW`: each worker's arrives and waits are of its own barrier), so `sc_round_value`'s
barrier premise fails; and its conclusion fails: at the values that a read with a last write
returns `1`, a read with none the initial value `0`, and every write `1`, which agree with the
candidate's reads-from and initial value, the read of the worker 0 in the round 0 does not return
the value of the worker 1's write of the round (a stale read, of the initial value). What this
control removes is barrier synchronization alone; `word_stale` removes the barriers. -/
theorem swapNB_stale :
    swapTrNB.toCand.SCConsistent ∧ CandEmbeds (swap 2) swapTrNB.toCand swapPosNB ∧
      ¬ (∀ x y, (swap 2).Bar x y → swapTrNB.toCand.BarSW (swapPosNB x) (swapPosNB y)) ∧
      ¬ ∀ (rv wv : Fin 24 → ℕ → ℕ) (init : ℕ → ℕ),
        (∀ w r ℓ, swapTrNB.LastWrite w r ℓ → rv r ℓ = wv w ℓ) →
        (∀ r ℓ, (swapLabNB r).IsRead ∧ (swapLabNB r).Byte ℓ →
          (∀ w, ¬ swapTrNB.LastWrite w r ℓ) → rv r ℓ = init ℓ) →
        rv (swapPosNB (rdEv 2 0 0)) 1 = wv (swapPosNB (wrEv 2 0 1)) 1 := by
  classical
  have hv : swapTrNB.Valid := by
    refine ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, ?_⟩
    intro a b h
    obtain ⟨h₁, h₂, h₃, h₄, -⟩ := h
    revert a b
    decide
  refine ⟨(PTX.Interleaving.scConsistent_iff hv).2 ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩,
    candEmbeds_of (X := swapTrNB.toCand) 2
      (fun x y h => by
        obtain rfl := (by decide : ∀ x y : (swap 2).Ev, swapPosNB x = swapPosNB y → x = y) x y h
        exact ⟨rfl, rfl, rfl⟩)
      swapNB_rd swapNB_wr (by decide : ∀ a : Fin 24, (swapLabNB a).addr + (swapLabNB a).size ≤ 2)
      swap_locs
      (fun x y h h' _ => (by decide : ∀ x y : (swap 2).Ev, x.2.1 = y.2.1 →
        (swap 2).time x < (swap 2).time y ∨
          (swap 2).time x = (swap 2).time y ∧ (swap 2).idx x < (swap 2).idx y →
        swapPosNB x < swapPosNB y ∧
          (swapLabNB (swapPosNB x)).SameThread (swapLabNB (swapPosNB y))) x y h h'),
    fun h => ?_, fun h => ?_⟩
  · have h' := h ⟨(0 : Fin 2), (0 : Fin 2), .inr (.inl ())⟩
      ⟨(0 : Fin 2), (1 : Fin 2), .inr (.inr (.inl ()))⟩ (by unfold Bar; decide)
    exact absurd h'.2.2.1 (by decide)
  · have h' := h (fun r ℓ => if ∃ w, swapTrNB.LastWrite w r ℓ then 1 else 0) (fun _ _ => 1)
      (fun _ => 0) (fun w _ _ hw => ite_eq_left ⟨w, hw⟩)
      (fun _ _ _ hn => ite_eq_right fun ⟨w, hw⟩ => hn w hw)
    have hn : ¬ ∃ w, swapTrNB.LastWrite w (swapPosNB (rdEv 2 0 0)) 1 := by
      rintro ⟨w, hw, hw₁, hw₂, -⟩
      have h₀ : ∀ w : Fin 24, w < swapPosNB (rdEv 2 0 0) →
          ¬ ((swapLabNB w).IsWrite ∧ (swapLabNB w).Byte 1) := by
        simp only [PTX.Label.IsRead, PTX.Label.IsWrite, PTX.Label.IsMem, PTX.Label.Byte]; decide
      exact h₀ w hw ⟨hw₁, hw₂⟩
    exact Nat.zero_ne_one ((ite_eq_right hn).symm.trans h')

end GPUCore.Par.Rounds.Test

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-! ## Lemmas for every candidate (B301)

The theorems above decide their premises at one candidate of each of four programs. The sections
below prove them at every candidate of `Frag.Cands` of `xQ 1 n k wa ra B` and `xQ 2 n k wa ra B`,
so of `ringQ 1 n k`, `ringQ 2 n k`, `wordQ 1 k` and `wordQ 2 k`; the lemmas here are a barrier and
the offsets of the phases. -/

/-- The CTA barrier. -/
theorem wsync_one : wsync 1 = [.arrive 0, .wait 0] := rfl

/-- The offsets of the phases, at each phase. -/
theorem woff_vals (s : ℕ) : woff s 0 = 0 ∧ woff s 1 = 1 ∧ woff s 2 = s ∧ woff s 3 = s + 1 ∧
    woff s 4 = s + 2 ∧ woff s 5 = 2 * s + 1 := ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

/-! ## Base causality at the candidates PTX95 allows: the deadlock

The round-2 item of round 187 asked for a general lemma beside `ptx95_base_irrefl`
(GPUCore/ParInst.lean): base causality order irreflexive at every candidate in `Frag.Cands`
that PTX95 allows, so that `word_ptx95_all` could drop its premise `hirr`. It is false: two
threads that take two barriers in opposite orders deadlock, and the lockstep candidate of that
program is in `Frag.Cands`, allowed at every option, and has a cycle in base causality through
`Cand.BarSW` and program order (`dl_base_refl`, at audit 174 H2's crossed program `crP`).
`ptx95_base_irrefl` excludes it by its premise `Frag.Terminates`, which no candidate of `crP`
meets (`cr_not_terminates`). `word_ptx95_all` dropped `hirr` by `word_base_irrefl`, since shift
188 the corollary of GPUCore/ParInst.lean's `cands_base_irrefl`, whose premises are on the
program: paired, weak stores only, no `fence.sc`, and the same barrier operations in every thread
(`Litmus.SameBars`), the one that `crP` fails (`cr_prog`). -/

/-- **A well-formed candidate with no memory access, no `fence.sc` and no dependency is allowed
by PTX95 at every option** (every candidate with these premises): each clause past
well-formedness constrains reads, writes, read-modify-writes, `fence.sc` operations,
dependencies or reads-from, coherence and the Fence-SC order, the last three empty by
well-formedness. -/
theorem allowed_of_noMem {X : PTX.Cand} (hWF : X.WellFormed) (hr : ∀ a, ¬ (X.lab a).IsRead)
    (hw : ∀ a, ¬ (X.lab a).IsWrite) (hf : ∀ a, ¬ (X.lab a).IsFenceSC)
    (hd : ∀ a b, ¬ X.dep a b) (hsd : ∀ a b, ¬ X.sdep a b) (o : PTXOptions) : X.Allowed o := by
  have hrf : ∀ w r ℓ, ¬ X.rf w r ℓ := fun w _ _ h => hw w (hWF.1 _ _ _ h).1
  have hco : ∀ a b, ¬ X.co a b := fun a _ h => hw a (hWF.2.2.1 _ _ h).1
  have hsc : ∀ a b, ¬ X.sc a b := fun a _ h => hf a (hWF.2.2.2.1 _ _ h).1
  have hnta : ∀ d, X.NoThinAir d := fun d a h => by
    obtain ⟨b, hb, -⟩ := Relation.TransGen.head'_iff.1 h
    rcases hb with hb | ⟨ℓ, hb⟩
    · cases d
      · exact hd _ _ hb
      · exact hsd _ _ hb
    · exact hrf _ _ _ hb
  refine ⟨hWF, ⟨fun w => hco w w, fun a b _ h => (hco a b h).elim,
    fun w _ _ h => (hw w h).elim, fun w _ h => (hw w h).elim⟩,
    fun w _ h => (hw w h).elim, fun r _ h => (hr r h).elim,
    fun a _ h => (hr a (Or.inr h)).elim, fun _ a _ h => (hr a (Or.inr h.2.1)).elim,
    ⟨fun _ _ _ _ h => hrf _ _ _ h, fun w _ _ _ h => hw w h.1⟩,
    fun _ _ hs _ a ha _ => ?_, ?_, fun _ => ⟨fun f => hsc f f, fun a b _ h => (hsc a b h).elim,
      fun f _ _ h => (hf f h).elim⟩, ?_⟩
  · rcases hs a ha with h | h
    · exact hr a h
    · exact hw a h
  · cases o.fenceSC
    · trivial
    · intro f _ h
      exact (hf f h).elim
    · intro f _ h
      exact (hf f h).elim
  · cases o.nta
    · trivial
    · exact hnta .syn
    · exact hnta .sem

/-- `crP` (GPUCoreTest/Frag.lean, audit 174 H2's crossed program) has two threads. -/
theorem dthreads : crP.threads.length = 2 := rfl

/-- Each thread of `crP` has four instructions. -/
theorem dlen : ∀ a < 2, (crP.instrs a).length = 4 := by decide +kernel

/-- The lockstep numbering of the positions of `crP` (`lock2`). -/
abbrev dE : InstrPos crP ≃ Fin (2 * (4 + 1)) := (lock2 crP dthreads dlen).symm

/-- The lockstep interleaving of `crP`, with the dependencies of `Frag.Cands` (`linTr`). -/
abbrev dT : PTX.Interleaving := linTr crP dE

/-- The event `i` of the lockstep candidate of `crP`: the position `i / 2` of the thread
`i % 2`. -/
abbrev dv (i : Fin 10) : dT.toCand.E := i

/-- Each event of the lockstep candidate of `crP` is an arrive, a wait or an exit. -/
theorem dl_kind : ∀ a : dT.toCand.E, (dT.toCand.lab a).kind = .barArrive ∨
    (dT.toCand.lab a).kind = .barWait ∨ (dT.toCand.lab a).kind = .exit := by
  decide +kernel

/-- No event of the lockstep candidate of `crP` reads, writes or is a `fence.sc`. -/
theorem dl_noMem (a : dT.toCand.E) : ¬ (dT.toCand.lab a).IsRead ∧
    ¬ (dT.toCand.lab a).IsWrite ∧ ¬ (dT.toCand.lab a).IsFenceSC := by
  unfold PTX.Label.IsRead PTX.Label.IsWrite PTX.Label.IsFenceSC
  rcases dl_kind a with h | h | h <;> rw [h] <;> simp

/-- `crP` has no load. -/
theorem dl_noLd (t pc r addr size : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (crP.instrs t)[pc]? ≠ some (.ld r addr size s sc) := by
  rcases t with _ | _ | t <;> rcases pc with _ | _ | _ | _ | pc <;>
    simp [Litmus.instrs, crP]

/-- The lockstep candidate of `crP` has no dependency (`linDep` needs a load). -/
theorem dl_noDep (i j : dT.toCand.E) : ¬ dT.toCand.dep i j := by
  rintro ⟨-, r, ⟨addr, size, s, sc, h⟩, -⟩
  exact dl_noLd _ _ r addr size s sc h

/-- The steps of the cycle: the thread 1's arrive at the barrier `0` (`dv 5`) synchronizes with
the thread 0's wait on it (`dv 2`), which precedes in program order the thread 0's arrive at the
barrier `1` (`dv 4`), which synchronizes with the thread 1's wait on it (`dv 3`), which precedes
the thread 1's arrive at the barrier `0` in program order; every phase is `0`. -/
theorem dl_steps : dT.toCand.BarSW (dv 5) (dv 2) ∧ dT.toCand.po (dv 2) (dv 4) ∧
    dT.toCand.BarSW (dv 4) (dv 3) ∧ dT.toCand.po (dv 3) (dv 5) := by
  refine ⟨⟨?_, ?_, ?_, ?_, ⟨?_, ?_⟩, ?_⟩, ⟨?_, ?_⟩, ⟨?_, ?_, ?_, ?_, ⟨?_, ?_⟩, ?_⟩, ⟨?_, ?_⟩⟩ <;>
    decide +kernel

/-- **`crP` meets every premise of `cands_base_irrefl` but `Litmus.SameBars`** (one program): it
is paired, stores only weakly (it has no store) and has no `fence.sc`, and its two threads take
the barriers `0` and `1` in opposite orders. -/
theorem cr_prog : crP.Paired ∧ crP.WeakStores ∧ crP.NoFenceSC ∧ ¬ crP.SameBars := by decide

/-- **Base causality order is not irreflexive at every candidate in `Frag.Cands` that PTX95
allows** (the counterexample to the general lemma the round 187 round-2 item asked for; one
example, `crP` at `lbL`, and every fence proxy): `crP` is supported, the candidate of its lockstep
numbering (`lin_cands`) is in `Frag.Cands` at `lbL` and allowed at every option
(`allowed_of_noMem`), and its event `dv 5`, the thread 1's arrive at the barrier `0`, precedes
itself in base causality order (`dl_steps`). So irreflexivity is not a consequence of
`Frag.Cands` and `Cand.Allowed` at every program; `cands_base_irrefl` proves it from
`Frag.Cands`' labels and program order at every program that is paired, stores only weakly, has
no `fence.sc` and whose threads take the same barrier operations (`crP` fails only the last,
`cr_prog`), and `ptx95_base_irrefl` at a run that terminates and has no `fence.sc`. -/
theorem dl_base_refl : crP.Supported ∧ Cands crP lbL dT.toCand ∧ (∀ o, dT.toCand.Allowed o) ∧
    ∀ fp, dT.toCand.Base fp (dv 5) (dv 5) := by
  obtain ⟨h52, h24, h43, h35⟩ := dl_steps
  refine ⟨crP_supported, lin_cands crP_placed crP_supported.1 _ (lock2_po _ dthreads dlen),
    allowed_of_noMem dT.wellFormed (fun a => (dl_noMem a).1) (fun a => (dl_noMem a).2.1)
      (fun a => (dl_noMem a).2.2) dl_noDep dl_noDep, fun fp => ?_⟩
  unfold PTX.Cand.Base
  exact Relation.TransGen.tail (Relation.TransGen.tail (Relation.TransGen.tail
    (Relation.TransGen.single (Or.inr (Or.inr (Or.inl h52)))) (Or.inl h24))
    (Or.inr (Or.inr (Or.inl h43)))) (Or.inl h35)

/-! ## Every round program of four-byte words (B301)

`xR n k wa ra` is a round program of `n` workers and `k` rounds in which each worker writes one
four-byte word and reads one four-byte word in each round, at any addresses `wa r i` and `ra r i`;
`xQ md n k wa ra B` is its fragment program. The ring exchange (`ringWA`, `ringRA`) and the word
exchange (`wordWA`, `wordRA`) are instances, by definition, and their lemmas below and the rule 1
examples at the end of the file are these at the instances. Each theorem of `xR` and `xQ` below
with a theorem of `mR` and `mQ` in GPUCoreTest/RoundsMulti.lean is that theorem at `z = 4` and
`p = q = 1`. -/

/-- The write of the byte `j` of the worker `i`'s word in the round `r` of `xR n k wa ra`. -/
def xwrE {n k : ℕ} {wa ra : ℕ → ℕ → ℕ} (r : Fin k) (i : Fin n) (j : Fin 4) : (xR n k wa ra).Ev :=
  ⟨r, i, .inl ⟨j, by simp [xR]⟩⟩

/-- The read of the byte `j` of the word the worker `i` reads in the round `r` of
`xR n k wa ra`. -/
def xrdE {n k : ℕ} {wa ra : ℕ → ℕ → ℕ} (r : Fin k) (i : Fin n) (j : Fin 4) : (xR n k wa ra).Ev :=
  ⟨r, i, .inr (.inr (.inr (.inl ⟨j, by simp [xR]⟩)))⟩

/-- The instruction `q * S + o` of the thread `a < n` of `xQ md n k wa ra B` is the instruction `o`
of its round `q` (`S` the length of a round). -/
theorem xget {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B a q o : ℕ} (ha : a < n) (hq : q < k)
    (ho : o < 2 * (wsync md).length + 2) :
    ((xQ md n k wa ra B).instrs a)[q * (2 * (wsync md).length + 2) + o]? =
      (xblk md (wa q a) (ra q a))[o]? := by
  have h := mget (md := md) (z := 4) (n := n) (k := k) (p := 1) (q := 1)
    (wa := fun r i _ => wa r i) (ra := fun r i _ => ra r i) (B := B) (o := o) ha hq (by omega)
  rwa [show 1 + 1 + 2 * (wsync md).length = 2 * (wsync md).length + 2 by omega] at h

/-- An instruction of the thread `a` of `xQ md n k wa ra B` is the instruction `o` of a round
`q`. -/
theorem xsplit {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (p : InstrPos (xQ md n k wa ra B))
    {i : Instr} (h : ((xQ md n k wa ra B).instrs p.1.1)[p.1.2]? = some i) :
    ∃ q o, p.1.1 < n ∧ q < k ∧ o < 2 * (wsync md).length + 2 ∧
      p.1.2 = q * (2 * (wsync md).length + 2) + o ∧
        (xblk md (wa q p.1.1) (ra q p.1.1))[o]? = some i := by
  have h' := msplit (md := md) (z := 4) (n := n) (k := k) (p := 1) (q := 1)
    (wa := fun r i _ => wa r i) (ra := fun r i _ => ra r i) (B := B) p h
  rwa [show 1 + 1 + 2 * (wsync md).length = 2 * (wsync md).length + 2 by omega] at h'

/-- The one load of a round `xblk md a b` (`md` 1 or 2) is at the offset `s + 1`, of the word at
`b`. -/
theorem xblk_ld {md a b o reg c sz : ℕ} {sm : PTX.Sem} {sc : PTX.Scope}
    (hmd : md = 1 ∨ md = 2) (h : (xblk md a b)[o]? = some (.ld reg c sz sm sc)) :
    o = (wsync md).length + 1 ∧ c = b ∧ sz = 4 := by
  rcases hmd with _ | _ <;>
  ( obtain ⟨d, hd, h1, h2, h3⟩ := mblk_ld (md := md) (z := 4) (p := 1) (q := 1)
      (a := fun _ => a) (b := fun _ => b) h
    exact ⟨by omega, h2, h3⟩)

/-- The one store of a round `xblk md a b` (`md` 1 or 2) is at the offset `0`, of the word at
`a`. -/
theorem xblk_st {md a b o c sz : ℕ} {src : Src} {sm : PTX.Sem} {sc : PTX.Scope}
    (hmd : md = 1 ∨ md = 2) (h : (xblk md a b)[o]? = some (.st c sz src sm sc)) :
    o = 0 ∧ c = a ∧ sz = 4 := by
  rcases hmd with _ | _ <;>
  ( obtain ⟨h1, h2, h3⟩ := mblk_st (md := md) (z := 4) (p := 1) (q := 1) (a := fun _ => a)
      (b := fun _ => b) h
    exact ⟨by omega, h2, h3⟩)

/-- The load of a round `xblk md a b`. -/
theorem xblk_at_ld {md a b : ℕ} (hmd : md = 1 ∨ md = 2) :
    (xblk md a b)[(wsync md).length + 1]? = some (.ld 1 b 4 .weak .cta) := by
  rcases hmd with _ | _ <;>
  ( rw [show (wsync md).length + 1 = 1 + (wsync md).length + 0 by omega]
    exact mblk_ld_at (md := md) (z := 4) (p := 1) (q := 1) (a := fun _ => a)
      (b := fun _ => b) Nat.one_pos)

/-- The phases of `xR n k wa ra` are below `6`. -/
theorem xphase_lt {n k : ℕ} {wa ra : ℕ → ℕ → ℕ} (x : (xR n k wa ra).Ev) :
    (xR n k wa ra).phase x < 6 := by
  rcases x with ⟨_, _, _ | _ | _ | _ | _ | _⟩ <;> simp [Rounds.phase]

/-- **The position of an event of `xR n k wa ra` in `xQ md n k wa ra B`**: the phase `p` of the
worker `i` in the round `r` at the instruction `woff s p` of the round `r` of the thread `i`. -/
def xp (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B : ℕ) (x : (xR n k wa ra).Ev) :
    InstrPos (xQ md n k wa ra B) :=
  xpos md n k wa ra B x.2.1 ((x.1 : ℕ) * (2 * (wsync md).length + 2) +
      woff (wsync md).length ((xR n k wa ra).phase x)) x.2.1.isLt (by
    have h1 : ((x.1 : ℕ) + 1) * (2 * (wsync md).length + 2) ≤
        k * (2 * (wsync md).length + 2) := Nat.mul_le_mul_right _ x.1.isLt
    have h2 := woff_le (wsync md).length ((xR n k wa ra).phase x)
    rw [add_mul, one_mul] at h1
    omega)

/-- **`xp md n k wa ra B` is `mp` at one four-byte word written and one read** (every `md`, `n`,
`k`, `wa`, `ra` and `B`; `mR_one`, `mQ_one`): the offset `moff` of each phase is `woff`'s. -/
theorem mp_one (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B : ℕ) :
    mp md 4 n k 1 1 (fun r i _ => wa r i) (fun r i _ => ra r i) B = xp md n k wa ra B := by
  funext x
  refine Subtype.ext (Prod.ext rfl ?_)
  show (x.1 : ℕ) * (1 + 1 + 2 * (wsync md).length) + moff (wsync md).length x =
    (x.1 : ℕ) * (2 * (wsync md).length + 2) + woff (wsync md).length
      ((mR 4 n k 1 1 (fun r i _ => wa r i) (fun r i _ => ra r i)).phase x)
  obtain ⟨w0, w1, w2, w3, w4, w5⟩ := woff_vals (wsync md).length
  rw [show 1 + 1 + 2 * (wsync md).length = 2 * (wsync md).length + 2 by omega]
  rcases moff_ph (wsync md).length x with ⟨h, -, h2⟩ | ⟨h, h1⟩ | ⟨h, h1⟩ | ⟨h, -, h2, h3⟩ |
    ⟨h, h1⟩ | ⟨h, h1⟩ <;> rw [h] <;> omega

/-- **Every candidate of `xQ md n k wa ra B` embeds `xR n k wa ra`** (`Par.Rounds.CandEmbeds`;
every `n`, `k`, word addresses `wa` and `ra`, byte count `B`, `md` 1 or 2, and candidate whose
labels and program order are those of `Frag.Cands`, at the positions `pos`): at
`pos.symm ∘ xp md n k wa ra B`, each fiber is of one round, worker and phase; the reads and
writes of the candidate are the images of `xR n k wa ra`'s, at their bytes; and two steps of a
worker in order with distinct images are in program order (`m_embed` at `z = 4` and `p = q = 1`:
`mR_one`, `mQ_one`, `mp_one`). -/
theorem x_embed {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2) {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (xQ md n k wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (xQ md n k wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) :
    CandEmbeds (xR n k wa ra) X fun x => pos.symm (xp md n k wa ra B x) := by
  rw [← mp_one]
  exact m_embed (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) hmd pos hlab hpo

/-- The label of an arrive of `xQ md n k wa ra B` in a candidate: its kind, barrier and phase, at
the GPU, cluster and CTA `0`. -/
theorem xl_arrive {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    {pos : X.E ≃ InstrPos (xQ md n k wa ra B)}
    (hlab : ∀ e, X.lab e = posLabel (xQ md n k wa ra B) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((xQ md n k wa ra B).instrs l)[j]? = some (.arrive id)) :
    (X.lab e).kind = .barArrive ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = arrivePhase ((xQ md n k wa ra B).instrs l) id j ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  ml_arrive (md := md) (z := 4) (n := n) (k := k) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) (B := B)
    hlab h1 h2 h

/-- The label of a wait of `xQ md n k wa ra B` in a candidate. -/
theorem xl_wait {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    {pos : X.E ≃ InstrPos (xQ md n k wa ra B)}
    (hlab : ∀ e, X.lab e = posLabel (xQ md n k wa ra B) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((xQ md n k wa ra B).instrs l)[j]? = some (.wait id)) :
    (X.lab e).kind = .barWait ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = waitedPhase ((xQ md n k wa ra B).instrs l) id j ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  ml_wait (md := md) (z := 4) (n := n) (k := k) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) (B := B)
    hlab h1 h2 h

/-- The label of a fence of `xQ md n k wa ra B` in a candidate. -/
theorem xl_fence {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    {pos : X.E ≃ InstrPos (xQ md n k wa ra B)}
    (hlab : ∀ e, X.lab e = posLabel (xQ md n k wa ra B) (pos e)) {e : X.E} {l j : ℕ}
    {s : PTX.Sem} {sc : PTX.Scope} (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((xQ md n k wa ra B).instrs l)[j]? = some (.fence s sc)) :
    (X.lab e).kind = .fence ∧ (X.lab e).sem = s ∧ (X.lab e).scope = sc ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  ml_fence (md := md) (z := 4) (n := n) (k := k) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) (B := B)
    hlab h1 h2 h

/-- The threads of `xQ md n k wa ra B` count the arrives at a barrier alike at each position. -/
theorem xphase_eq (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B a a' id j : ℕ) (ha : a < n)
    (ha' : a' < n) :
    arrivePhase ((xQ md n k wa ra B).instrs a) id j =
      arrivePhase ((xQ md n k wa ra B).instrs a') id j :=
  mphase_eq md 4 n k 1 1 (fun r i _ => wa r i) (fun r i _ => ra r i) B a a' id j ha ha'

/-- **Each barrier of `xR n k wa ra` goes to `Cand.BarSW` at every candidate of
`xQ 1 n k wa ra B`** (every `n`, `k`, `wa`, `ra`, `B` and candidate with `Frag.Cands`' labels at
the positions `pos`): the image of the arrival is the arrive of the thread of its worker, the
image of the wait the wait of the waiting worker's thread, of one barrier, CTA and phase
(`xphase_eq`). -/
theorem x_bar {n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (xQ 1 n k wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (xQ 1 n k wa ra B) (pos e)) (x y : (xR n k wa ra).Ev)
    (h : (xR n k wa ra).Bar x y) :
    X.BarSW (pos.symm (xp 1 n k wa ra B x)) (pos.symm (xp 1 n k wa ra B y)) := by
  rw [← mp_one]
  exact m_bar (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) pos hlab x y h

/-- **A fenced barrier of `xQ 2 n k wa ra B` synchronizes** (AMDGPU-BAR-SW, `Cand.HsaBarSync`;
every candidate with `Frag.Cands`' labels and program order): the release fence at `q * 10 + o`
of the thread `m` (`o` is 1 or 6) and the acquire fence at `q * 10 + o + 3` of the thread `m'`,
through `m`'s arrive and `m'`'s wait of one phase (`xphase_eq`). -/
theorem xsync2 {n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (xQ 2 n k wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (xQ 2 n k wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {m m' q o : ℕ} (hm : m < n) (hm' : m' < n) (hq : q < k) (ho : o = 1 ∨ o = 6)
    {F G : X.E} (hF1 : (pos F).1.1 = m) (hF2 : (pos F).1.2 = q * 10 + o)
    (hG1 : (pos G).1.1 = m') (hG2 : (pos G).1.2 = q * 10 + o + 3) : X.HsaBarSync F G :=
  msync2 (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) pos hlab hpo hm hm' hq (c := o)
    (by rcases ho with rfl | rfl <;> decide)
    (fun a b d hd => by
      rcases ho with rfl | rfl <;> change d < 4 at hd <;> interval_cases d <;> rfl)
    hF1 hF2 hG1 hG2

/-- **Each barrier of `xR n k wa ra` goes to `Cand.HsaBarSync` at every candidate of
`xQ 2 n k wa ra B`** (every `n`, `k`, `wa`, `ra`, `B` and candidate with `Frag.Cands`' labels and
program order at the positions `pos`): the image of the arrival is the release fence before the
arrive of its worker's thread, the image of the wait the acquire fence after the wait of the
waiting worker's thread (`xsync2`). -/
theorem x_hsa {n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (xQ 2 n k wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (xQ 2 n k wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    (x y : (xR n k wa ra).Ev) (h : (xR n k wa ra).Bar x y) :
    X.HsaBarSync (pos.symm (xp 2 n k wa ra B x)) (pos.symm (xp 2 n k wa ra B y)) := by
  rw [← mp_one]
  exact m_hsa (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) pos hlab hpo x y h

/-- A round `xblk md a b` closes the barrier it opens (every `md`, word addresses and rest
`l`). -/
theorem xblk_paired (md a b : ℕ) (l : List Instr) :
    pairedFrom (xblk md a b ++ l) [] = pairedFrom l [] :=
  mblk_paired md 4 1 1 (fun _ => a) (fun _ => b) l

/-- The instructions of a round `xblk md a b` store weakly and are no `fence.sc`. -/
theorem xblk_mem {md a b : ℕ} {ins : Instr} (h : ins ∈ xblk md a b) :
    ins.weakSt = true ∧ ins.scFence = false :=
  mblk_mem (z := 4) (p := 1) (q := 1) (a := fun _ => a) (b := fun _ => b) h

/-- A thread of `xQ md n k wa ra B` is the rounds of a worker. -/
theorem xmem {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} {t : List Instr}
    (h : t ∈ (xQ md n k wa ra B).threads) :
    ∃ i, t = (List.range k).flatMap fun r => xblk md (wa r i) (ra r i) :=
  mmem (md := md) (z := 4) (n := n) (k := k) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) (B := B) h

/-- The barrier operations of a thread of `xQ md n k wa ra B` are those of its rounds' barriers,
the same at every worker. -/
theorem xbars (md k : ℕ) (wa ra : ℕ → ℕ → ℕ) (i : ℕ) :
    ((List.range k).flatMap fun r => xblk md (wa r i) (ra r i)).filter Instr.isBar =
      (List.range k).flatMap fun _ => (wsync md ++ wsync md).filter Instr.isBar :=
  mbars md 4 k 1 1 (fun r i _ => wa r i) (fun r i _ => ra r i) i

/-- **`xQ md n k wa ra B` meets the premises of `cands_base_irrefl`** (every `md`, `n`, `k`, `wa`,
`ra` and `B`): its threads are paired, store only weakly, have no `fence.sc` and take the same
barrier operations. -/
theorem x_prog (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B : ℕ) : (xQ md n k wa ra B).Paired ∧
    (xQ md n k wa ra B).WeakStores ∧ (xQ md n k wa ra B).NoFenceSC ∧
      (xQ md n k wa ra B).SameBars :=
  m_prog md 4 n k 1 1 (fun r i _ => wa r i) (fun r i _ => ra r i) B

/-- **The round value of `xR n k wa ra` at every candidate PTX95 allows** (B301; every `n`, `k`,
word addresses `wa` and `ra` at which the writes of `xR n k wa ra` are disjoint, byte count `B`,
launch `L`, candidate `X` of `Frag.Cands` of `xQ 1 n k wa ra B` at `L`, and option `o` at which
PTX95 allows `X`): `X` embeds `xR n k wa ra` at the positions of its events (`x_embed`), each
barrier goes to `Cand.BarSW` (`x_bar`), and `XValue` holds at `Cand.SW` (`ptx95_round_value`,
base causality irreflexive by `cands_base_irrefl` at `x_prog`). -/
theorem x_ptx95_all {n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (hD : (xR n k wa ra).DisjointWrites)
    {L : Launch} {X : PTX.Cand} (hC : Cands (xQ 1 n k wa ra B) L X) {o : PTXOptions}
    (hA : X.Allowed o) :
    ∃ f, CandEmbeds (xR n k wa ra) X f ∧ (∀ x y, (xR n k wa ra).Bar x y → X.BarSW (f x) (f y)) ∧
      XValue X f (X.SW o.fenceProxy) :=
  m_ptx95_all (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) hD hC hA

/-- **The round value of `xR n k wa ra` at every SC-consistent candidate** (B301; every `n`, `k`,
`wa` and `ra` with disjoint writes, `B`, launch `L` and SC-consistent candidate `X` of `Frag.Cands`
of `xQ 1 n k wa ra B` at `L`): `X` embeds `xR n k wa ra` (`x_embed`), each barrier goes to
`Cand.BarSW` (`x_bar`), and `XValue` holds at SC's synchronization edges (`sc_round_value`). -/
theorem x_sc_all {n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (hD : (xR n k wa ra).DisjointWrites)
    {L : Launch} {X : PTX.Cand} (hC : Cands (xQ 1 n k wa ra B) L X) (hX : X.SCConsistent) :
    ∃ f, CandEmbeds (xR n k wa ra) X f ∧ (∀ x y, (xR n k wa ra).Bar x y → X.BarSW (f x) (f y)) ∧
      XValue X f fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b :=
  m_sc_all (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) hD hC hX

/-- **The round value of `xR n k wa ra` at every candidate the HSA model allows** (B301; every `n`,
`k`, `wa` and `ra` with disjoint writes, `B`, launch `L` and HSA-consistent candidate `X` of
`Frag.Cands` of `xQ 2 n k wa ra B` at `L`): `X` embeds `xR n k wa ra` (`x_embed`), each barrier
goes to `Cand.HsaBarSync` from the release fence to the acquire fence (`x_hsa`), and `XValue`
holds at the HSA model's synchronization edges (`amd_round_value`). -/
theorem x_hsa_all {n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (hD : (xR n k wa ra).DisjointWrites)
    {L : Launch} {X : PTX.Cand} (hC : Cands (xQ 2 n k wa ra B) L X) (hX : X.AMDConsistent) :
    ∃ f, CandEmbeds (xR n k wa ra) X f ∧
      (∀ x y, (xR n k wa ra).Bar x y → X.HsaBarSync (f x) (f y)) ∧
      XValue X f fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b :=
  m_hsa_all (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) hD hC hX

/-! ## The ring exchange: every worker count (B301) -/

/-- The instruction `q * S + o` of the thread `a < n` of `ringQ md n k` is the instruction `o` of
its round `q` (`S` the length of a round). -/
theorem rget {md n k a q o : ℕ} (ha : a < n) (hq : q < k) (ho : o < 2 * (wsync md).length + 2) :
    ((ringQ md n k).instrs a)[q * (2 * (wsync md).length + 2) + o]? = (rblock md n a q)[o]? :=
  xget (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k) ha hq ho

/-- An instruction of the thread `a` of `ringQ md n k` is the instruction `o` of a round `q`. -/
theorem rsplit {md n k : ℕ} (p : InstrPos (ringQ md n k)) {i : Instr}
    (h : ((ringQ md n k).instrs p.1.1)[p.1.2]? = some i) :
    ∃ q o, p.1.1 < n ∧ q < k ∧ o < 2 * (wsync md).length + 2 ∧
      p.1.2 = q * (2 * (wsync md).length + 2) + o ∧ (rblock md n p.1.1 q)[o]? = some i :=
  xsplit (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k) p h

/-- The one load of a round of `ringQ md n k` (`md` 1 or 2) is at the offset `s + 1`, of the next
worker's word. -/
theorem rblock_ld {md n i r o reg a sz : ℕ} {sm : PTX.Sem} {sc : PTX.Scope}
    (hmd : md = 1 ∨ md = 2) (h : (rblock md n i r)[o]? = some (.ld reg a sz sm sc)) :
    o = (wsync md).length + 1 ∧ a = 4 * (n * r + (i + 1) % n) ∧ sz = 4 :=
  xblk_ld (a := 4 * (n * r + i)) (b := 4 * (n * r + (i + 1) % n)) hmd h

/-- The one store of a round of `ringQ md n k` (`md` 1 or 2) is at the offset `0`, of the
worker's word. -/
theorem rblock_st {md n i r o a sz : ℕ} {src : Src} {sm : PTX.Sem} {sc : PTX.Scope}
    (hmd : md = 1 ∨ md = 2) (h : (rblock md n i r)[o]? = some (.st a sz src sm sc)) :
    o = 0 ∧ a = 4 * (n * r + i) ∧ sz = 4 :=
  xblk_st (a := 4 * (n * r + i)) (b := 4 * (n * r + (i + 1) % n)) hmd h

/-- The load of a round. -/
theorem rblock_at_ld {md n i r : ℕ} (hmd : md = 1 ∨ md = 2) :
    (rblock md n i r)[(wsync md).length + 1]? =
      some (.ld 1 (4 * (n * r + (i + 1) % n)) 4 .weak .cta) :=
  xblk_at_ld (a := 4 * (n * r + i)) (b := 4 * (n * r + (i + 1) % n)) hmd

/-- The phases are below `6`. -/
theorem rphase_lt {n k : ℕ} (x : (ringR n k).Ev) : (ringR n k).phase x < 6 :=
  xphase_lt (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) x

/-- **The position of an event of `ringR n k` in `ringQ md n k`**: the phase `p` of the worker `i`
in the round `r` at the instruction `woff s p` of the round `r` of the thread `i`. -/
def rp (md n k : ℕ) (x : (ringR n k).Ev) : InstrPos (ringQ md n k) :=
  rpos md n k x.2.1 ((x.1 : ℕ) * (2 * (wsync md).length + 2) +
      woff (wsync md).length ((ringR n k).phase x)) x.2.1.isLt (by
    have h1 : ((x.1 : ℕ) + 1) * (2 * (wsync md).length + 2) ≤
        k * (2 * (wsync md).length + 2) := Nat.mul_le_mul_right _ x.1.isLt
    have h2 := woff_le (wsync md).length ((ringR n k).phase x)
    rw [add_mul, one_mul] at h1
    omega)

/-- **Every candidate of `ringQ md n k` embeds `ringR n k`** (`Par.Rounds.CandEmbeds`; every
worker count `n`, round count `k`, `md` 1 or 2, and candidate whose labels and program order are
those of `Frag.Cands`, at the positions `pos`): at `pos.symm ∘ rp md n k`, each fiber is of one
round, worker and phase; the reads and writes of the candidate are the images of `ringR n k`'s, at
their bytes (each load and store of a round is at its offset, `rblock_ld`, `rblock_st`); and two
steps of a worker in order with distinct images are in program order (`x_embed`). -/
theorem ring_embed {md n k : ℕ} (hmd : md = 1 ∨ md = 2) {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (ringQ md n k)) (hlab : ∀ e, X.lab e = posLabel (ringQ md n k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) :
    CandEmbeds (ringR n k) X fun x => pos.symm (rp md n k x) :=
  x_embed (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k)
    hmd pos hlab hpo

/-- The label of a barrier operation or fence of `ringQ md n k` in a candidate: its kind,
barrier, phase, qualifier and scope, at the GPU, cluster and CTA `0`. -/
theorem rl_arrive {md n k : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (ringQ md n k)}
    (hlab : ∀ e, X.lab e = posLabel (ringQ md n k) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((ringQ md n k).instrs l)[j]? = some (.arrive id)) :
    (X.lab e).kind = .barArrive ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = arrivePhase ((ringQ md n k).instrs l) id j ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  xl_arrive (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k)
    hlab h1 h2 h

/-- The label of a wait of `ringQ md n k` in a candidate. -/
theorem rl_wait {md n k : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (ringQ md n k)}
    (hlab : ∀ e, X.lab e = posLabel (ringQ md n k) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((ringQ md n k).instrs l)[j]? = some (.wait id)) :
    (X.lab e).kind = .barWait ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = waitedPhase ((ringQ md n k).instrs l) id j ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  xl_wait (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k)
    hlab h1 h2 h

/-- The label of a fence of `ringQ md n k` in a candidate. -/
theorem rl_fence {md n k : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (ringQ md n k)}
    (hlab : ∀ e, X.lab e = posLabel (ringQ md n k) (pos e)) {e : X.E} {l j : ℕ} {s : PTX.Sem}
    {sc : PTX.Scope} (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((ringQ md n k).instrs l)[j]? = some (.fence s sc)) :
    (X.lab e).kind = .fence ∧ (X.lab e).sem = s ∧ (X.lab e).scope = sc ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  xl_fence (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k)
    hlab h1 h2 h

/-- The threads of `ringQ md n k` count the arrives at a barrier alike at each position. -/
theorem rphase_eq (md n k a a' id j : ℕ) (ha : a < n) (ha' : a' < n) :
    arrivePhase ((ringQ md n k).instrs a) id j = arrivePhase ((ringQ md n k).instrs a') id j :=
  xphase_eq md n k (ringWA n) (ringRA n) (4 * n * k) a a' id j ha ha'

/-- **Each barrier of `ringR n k` goes to `Cand.BarSW` at every candidate of `ringQ 1 n k`**
(every `n`, `k` and candidate with `Frag.Cands`' labels at the positions `pos`): the image of the
arrival is the arrive of the thread of its worker, the image of the wait the wait of the waiting
worker's thread, of one barrier, CTA and phase (`rphase_eq`). -/
theorem ring_bar {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (ringQ 1 n k))
    (hlab : ∀ e, X.lab e = posLabel (ringQ 1 n k) (pos e)) (x y : (ringR n k).Ev)
    (h : (ringR n k).Bar x y) : X.BarSW (pos.symm (rp 1 n k x)) (pos.symm (rp 1 n k y)) :=
  x_bar (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k) pos hlab x y h

/-- **A fenced barrier of `ringQ 2 n k` synchronizes** (AMDGPU-BAR-SW, `Cand.HsaBarSync`; every
candidate with `Frag.Cands`' labels and program order): the release fence at `q * 10 + o` of the
thread `m` (`o` is 1 or 6) and the acquire fence at `q * 10 + o + 3` of the thread `m'`, through
`m`'s arrive and `m'`'s wait of one phase (`rphase_eq`). -/
theorem rsync2 {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (ringQ 2 n k))
    (hlab : ∀ e, X.lab e = posLabel (ringQ 2 n k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {m m' q o : ℕ} (hm : m < n) (hm' : m' < n) (hq : q < k) (ho : o = 1 ∨ o = 6)
    {F G : X.E} (hF1 : (pos F).1.1 = m) (hF2 : (pos F).1.2 = q * 10 + o)
    (hG1 : (pos G).1.1 = m') (hG2 : (pos G).1.2 = q * 10 + o + 3) : X.HsaBarSync F G :=
  xsync2 (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k)
    pos hlab hpo hm hm' hq ho hF1 hF2
    hG1 hG2

/-- **Each barrier of `ringR n k` goes to `Cand.HsaBarSync` at every candidate of `ringQ 2 n k`**
(every `n`, `k` and candidate with `Frag.Cands`' labels and program order at the positions
`pos`): the image of the arrival is the release fence before the arrive of its worker's thread,
the image of the wait the acquire fence after the wait of the waiting worker's thread
(`rsync2`). -/
theorem ring_hsa {n k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (ringQ 2 n k))
    (hlab : ∀ e, X.lab e = posLabel (ringQ 2 n k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    (x y : (ringR n k).Ev) (h : (ringR n k).Bar x y) :
    X.HsaBarSync (pos.symm (rp 2 n k x)) (pos.symm (rp 2 n k y)) :=
  x_hsa (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k) pos hlab hpo x y h

/-- A round of `ringQ md n k` closes the barrier it opens (every `md`, `n`, worker, round and rest
`l`). -/
theorem rblock_paired (md n i r : ℕ) (l : List Instr) :
    pairedFrom (rblock md n i r ++ l) [] = pairedFrom l [] :=
  xblk_paired md (4 * (n * r + i)) (4 * (n * r + (i + 1) % n)) l

/-- The instructions of a round of `ringQ md n k` store weakly and are no `fence.sc`. -/
theorem rblock_mem {md n i r : ℕ} {ins : Instr} (h : ins ∈ rblock md n i r) :
    ins.weakSt = true ∧ ins.scFence = false :=
  xblk_mem (md := md) (a := 4 * (n * r + i)) (b := 4 * (n * r + (i + 1) % n)) h

/-- A thread of `ringQ md n k` is the rounds of a worker. -/
theorem rmem {md n k : ℕ} {t : List Instr} (h : t ∈ (ringQ md n k).threads) :
    ∃ i, t = (List.range k).flatMap (rblock md n i) :=
  xmem (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k) h

/-- The barrier operations of a thread of `ringQ md n k` are those of its rounds' barriers, the
same at every worker. -/
theorem rbars (md n k i : ℕ) : ((List.range k).flatMap (rblock md n i)).filter Instr.isBar =
    (List.range k).flatMap fun _ => (wsync md ++ wsync md).filter Instr.isBar :=
  xbars md k (ringWA n) (ringRA n) i

/-- **`ringQ md n k` meets the premises of `cands_base_irrefl`** (every `md`, `n` and `k`): its
threads are paired, store only weakly, have no `fence.sc` and take the same barrier
operations. -/
theorem ring_prog (md n k : ℕ) : (ringQ md n k).Paired ∧ (ringQ md n k).WeakStores ∧
    (ringQ md n k).NoFenceSC ∧ (ringQ md n k).SameBars :=
  x_prog md n k (ringWA n) (ringRA n) (4 * n * k)

/-! ## The ring's round values -/

/-- **The round value of the ring exchange program at every candidate PTX95 allows** (B301; every
worker count `n ≥ 1`, round count `k ≥ 1`, launch `L`, candidate `X` of `Frag.Cands` of
`ringQ 1 n k` at `L`, and option `o` at which PTX95 allows `X`): `X` embeds `ringR n k` at the
positions of its events (`ring_embed`), each barrier of `ringR n k` goes to `Cand.BarSW`
(`ring_bar`), and, PTX95 allowing `X`, at all values that agree with its reads-from and initial
value `candGraph X (X.SW _)` is race free and each byte the worker `i` loads in the round `r` has
the value the next worker's store of the round wrote (`ptx95_round_value`, whose premise that base
causality order is irreflexive is `cands_base_irrefl` at `ring_prog 1 n k`). -/
theorem ring_ptx95_all {n k : ℕ} (hn : 0 < n) (hk : 0 < k) {L : Launch} {X : PTX.Cand}
    (hC : Cands (ringQ 1 n k) L X) {o : PTXOptions} (hA : X.Allowed o) :
    ∃ f, CandEmbeds (ringR n k) X f ∧ (∀ x y, (ringR n k).Bar x y → X.BarSW (f x) (f y)) ∧
      RingValue X f (X.SW o.fenceProxy) := by
  obtain ⟨f, hE, hbar, hv⟩ := x_ptx95_all (n := n) (k := k) (wa := ringWA n)
    (ra := ringRA n) (B := 4 * n * k) (rdisj n k) hC hA
  exact ⟨f, hE, hbar, ringValue_of hn hk hv⟩

/-- **The round value of the ring exchange program at every SC-consistent candidate** (B301; every
`n ≥ 1`, `k ≥ 1`, launch `L` and SC-consistent candidate `X` of `Frag.Cands` of `ringQ 1 n k` at
`L`): `X` embeds `ringR n k` (`ring_embed`), each barrier of `ringR n k` goes to `Cand.BarSW`
(`ring_bar`), and, `X` being SC-consistent, at all values that agree with its reads-from and
initial value the graph is race free and each byte the worker `i` loads in the round `r` has the
value the next worker's store of the round wrote (`sc_round_value`). -/
theorem ring_sc_all {n k : ℕ} (hn : 0 < n) (hk : 0 < k) {L : Launch} {X : PTX.Cand}
    (hC : Cands (ringQ 1 n k) L X) (hX : X.SCConsistent) :
    ∃ f, CandEmbeds (ringR n k) X f ∧ (∀ x y, (ringR n k).Bar x y → X.BarSW (f x) (f y)) ∧
      RingValue X f fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b := by
  obtain ⟨f, hE, hbar, hv⟩ := x_sc_all (n := n) (k := k) (wa := ringWA n)
    (ra := ringRA n) (B := 4 * n * k) (rdisj n k) hC hX
  exact ⟨f, hE, hbar, ringValue_of hn hk hv⟩

/-- **The round value of the fenced ring exchange program at every candidate the HSA model allows**
(B301; every `n ≥ 1`, `k ≥ 1`, launch `L` and HSA-consistent candidate `X` of `Frag.Cands` of
`ringQ 2 n k` at `L`): `X` embeds `ringR n k` (`ring_embed`), each barrier of `ringR n k` goes to
`Cand.HsaBarSync` from the release fence to the acquire fence (`ring_hsa`), and, the HSA model
allowing `X`, at all values that agree with its reads-from and initial value the graph is race
free and each byte the worker `i` loads in the round `r` has the value the next worker's store of
the round wrote (`amd_round_value`). -/
theorem ring_hsa_all {n k : ℕ} (hn : 0 < n) (hk : 0 < k) {L : Launch} {X : PTX.Cand}
    (hC : Cands (ringQ 2 n k) L X) (hX : X.AMDConsistent) :
    ∃ f, CandEmbeds (ringR n k) X f ∧ (∀ x y, (ringR n k).Bar x y → X.HsaBarSync (f x) (f y)) ∧
      RingValue X f fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b := by
  obtain ⟨f, hE, hbar, hv⟩ := x_hsa_all (n := n) (k := k) (wa := ringWA n)
    (ra := ringRA n) (B := 4 * n * k) (rdisj n k) hC hX
  exact ⟨f, hE, hbar, ringValue_of hn hk hv⟩

/-! ## The word exchange at every candidate

`wordR k` is `xR 2 k wordWA wordRA` and `wordQ md k` is `xQ md 2 k wordWA wordRA (8 * k)` by
definition, so the theorems of the word exchange at every candidate are those of `xR` at the word
addresses, with `WordValue` by `wordValue_of`. -/

/-- The writes of `wordR k` are disjoint (every `k`). -/
theorem wdisj (k : ℕ) : (wordR k).DisjointWrites := by
  intro r _
  show ((List.range 2).flatMap fun i => List.range' (8 * r + 4 * i) 4).Nodup
  simp only [show List.range 2 = [0, 1] from rfl, List.flatMap_cons, List.flatMap_nil,
    List.append_nil, List.nodup_append]
  refine ⟨List.nodup_range', List.nodup_range', fun a ha b hb => ?_⟩
  simp only [List.mem_range'_1] at ha hb
  omega

/-- **The position of an event of `wordR k` in `wordQ md k`**: the phase `p` of the worker `i` in
the round `r` at the instruction `woff s p` of the round `r` of the thread `i`. -/
def wp (md k : ℕ) (x : (wordR k).Ev) : InstrPos (wordQ md k) :=
  wpos md k x.2.1 ((x.1 : ℕ) * (2 * (wsync md).length + 2) +
      woff (wsync md).length ((wordR k).phase x)) x.2.1.isLt (by
    have h1 : ((x.1 : ℕ) + 1) * (2 * (wsync md).length + 2) ≤
        k * (2 * (wsync md).length + 2) := Nat.mul_le_mul_right _ x.1.isLt
    have h2 := woff_le (wsync md).length ((wordR k).phase x)
    rw [add_mul, one_mul] at h1
    omega)

/-- The one load of a round of `wordQ md k` (`md` 1 or 2) is at the offset `s + 1`, of the other
worker's word. -/
theorem wblock_ld {md i r o reg a sz : ℕ} {sm : PTX.Sem} {sc : PTX.Scope} (hmd : md = 1 ∨ md = 2)
    (h : (wblock md i r)[o]? = some (.ld reg a sz sm sc)) :
    o = (wsync md).length + 1 ∧ a = 8 * r + 4 * (1 - i) ∧ sz = 4 :=
  xblk_ld (a := 8 * r + 4 * i) (b := 8 * r + 4 * (1 - i)) hmd h

/-- The load of a round. -/
theorem wblock_at_ld {md i r : ℕ} (hmd : md = 1 ∨ md = 2) :
    (wblock md i r)[(wsync md).length + 1]? = some (.ld 1 (8 * r + 4 * (1 - i)) 4 .weak .cta) :=
  xblk_at_ld (a := 8 * r + 4 * i) (b := 8 * r + 4 * (1 - i)) hmd

/-- **The labels of `wordQ 1 k`** (every `k` and position): a weak store, a load, an exit, an
arrive at the barrier `0`, or a wait on it right after an arrive at it in its thread. -/
theorem wq1_label {k : ℕ} (p : InstrPos (wordQ 1 k)) :
    ((posLabel (wordQ 1 k) p).kind = .write ∧ (posLabel (wordQ 1 k) p).sem = .weak) ∨
    (posLabel (wordQ 1 k) p).kind = .read ∨ (posLabel (wordQ 1 k) p).kind = .exit ∨
    ((posLabel (wordQ 1 k) p).kind = .barArrive ∧
      ((wordQ 1 k).instrs p.1.1)[p.1.2]? = some (.arrive 0)) ∨
    ((posLabel (wordQ 1 k) p).kind = .barWait ∧
      ((wordQ 1 k).instrs p.1.1)[p.1.2]? = some (.wait 0) ∧ 0 < p.1.2 ∧
      ((wordQ 1 k).instrs p.1.1)[p.1.2 - 1]? = some (.arrive 0)) := by
  rcases Option.eq_none_or_eq_some (((wordQ 1 k).instrs p.1.1)[p.1.2]?) with h | ⟨i, h⟩
  · exact .inr (.inr (.inl (posLabel_exit h).1))
  obtain ⟨q, o, ha, hq, ho, hj, hi⟩ :=
    xsplit (md := 1) (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) p h
  change o < 6 at ho
  replace hj : p.1.2 = q * 6 + o := hj
  have hA : ∀ o', o' < 6 → (xblk 1 (wordWA q p.1.1) (wordRA q p.1.1))[o']? = some (.arrive 0) →
      ((wordQ 1 k).instrs p.1.1)[q * 6 + o']? = some (.arrive 0) :=
    fun o' ho' h' => (xget (md := 1) (n := 2) (k := k) (wa := wordWA) (ra := wordRA)
      (B := 8 * k) ha hq ho').trans h'
  interval_cases o <;> simp [xblk, wsync_one] at hi <;> subst hi
  · exact .inl ⟨(posLabel_st h).1, (posLabel_st h).2.1⟩
  · exact .inr (.inr (.inr (.inl ⟨(by simp only [posLabel, h]; rfl), h⟩)))
  · refine .inr (.inr (.inr (.inr ⟨(by simp only [posLabel, h]; rfl), h, by omega, ?_⟩)))
    rw [show p.1.2 - 1 = q * 6 + 1 by omega]
    exact hA 1 (by norm_num) rfl
  · exact .inr (.inl (posLabel_ld h).1)
  · exact .inr (.inr (.inr (.inl ⟨(by simp only [posLabel, h]; rfl), h⟩)))
  · refine .inr (.inr (.inr (.inr ⟨(by simp only [posLabel, h]; rfl), h, by omega, ?_⟩)))
    rw [show p.1.2 - 1 = q * 6 + 4 by omega]
    exact hA 4 (by norm_num) rfl

/-- **Base causality order is irreflexive at every candidate of `wordQ 1 k`** (every `k`, fence
proxy and candidate with `Frag.Cands`' labels and program order at the positions `pos`; no
contract premise): `cands_base_irrefl` at `x_prog 1 2 k wordWA wordRA (8 * k)` (B365; round 188
read it at `ring_prog 1 2 k`, round 187's round 2 proved it from `wq1_label`). `dl_base_refl` is a
program at which it fails. -/
theorem word_base_irrefl {k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (wordQ 1 k))
    (hlab : ∀ e, X.lab e = posLabel (wordQ 1 k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    (fp : FenceProxy) (a : X.E) : ¬ X.Base fp a a :=
  cands_base_irrefl (x_prog 1 2 k wordWA wordRA (8 * k)).1 (x_prog 1 2 k wordWA wordRA (8 * k)).2.1
    (x_prog 1 2 k wordWA wordRA (8 * k)).2.2.1 (x_prog 1 2 k wordWA wordRA (8 * k)).2.2.2 pos hlab
    hpo fp a

/-- **The round value of the word exchange program at every candidate PTX95 allows** (B301; every
round count `k ≥ 1`, launch `L`, candidate `X` of `Frag.Cands` of `wordQ 1 k` at `L`, and option
`o` at which PTX95 allows `X`): `X` embeds `wordR k` at the positions of its events, each barrier
of `wordR k` goes to `Cand.BarSW`, and, PTX95 allowing `X`, at all
values that agree with its reads-from and initial value `candGraph X (X.SW _)` is race free and
each byte the worker `i` loads in the round `r` has the value the other worker's store of the
round wrote (`ptx95_round_value`, whose premise that base causality order is irreflexive is
`word_base_irrefl`). Until round 187's round 2 that premise was `hirr` here; it does not follow
from `Frag.Cands` and `Cand.Allowed` at every program (`dl_base_refl`). It is `x_ptx95_all` at
`wordWA` and `wordRA`, with `WordValue` by `wordValue_of`. -/
theorem word_ptx95_all {k : ℕ} (hk : 0 < k) {L : Launch} {X : PTX.Cand}
    (hC : Cands (wordQ 1 k) L X) {o : PTXOptions} (hA : X.Allowed o) :
    ∃ f, CandEmbeds (wordR k) X f ∧ (∀ x y, (wordR k).Bar x y → X.BarSW (f x) (f y)) ∧
      WordValue X f (X.SW o.fenceProxy) := by
  obtain ⟨f, hE, hbar, hv⟩ := x_ptx95_all (n := 2) (k := k) (wa := wordWA) (ra := wordRA)
    (B := 8 * k) (wdisj k) hC hA
  exact ⟨f, hE, hbar, wordValue_of hk hv⟩

/-- **The round value of the word exchange program at every SC-consistent candidate** (B301; every
`k ≥ 1`, launch `L` and SC-consistent candidate `X` of `Frag.Cands` of `wordQ 1 k` at `L`): `X`
embeds `wordR k` at the positions of its events, each barrier of `wordR k` goes to
`Cand.BarSW`, and, `X` being SC-consistent, at all values that agree with its
reads-from and initial value the graph is race free and each byte the worker `i` loads in the
round `r` has the value the other worker's store of the round wrote (`sc_round_value`). It is
`x_sc_all` at `wordWA` and `wordRA`, with `WordValue` by `wordValue_of`. -/
theorem word_sc_all {k : ℕ} (hk : 0 < k) {L : Launch} {X : PTX.Cand}
    (hC : Cands (wordQ 1 k) L X) (hX : X.SCConsistent) :
    ∃ f, CandEmbeds (wordR k) X f ∧ (∀ x y, (wordR k).Bar x y → X.BarSW (f x) (f y)) ∧
      WordValue X f fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b := by
  obtain ⟨f, hE, hbar, hv⟩ := x_sc_all (n := 2) (k := k) (wa := wordWA) (ra := wordRA)
    (B := 8 * k) (wdisj k) hC hX
  exact ⟨f, hE, hbar, wordValue_of hk hv⟩

/-- **The round value of the fenced word exchange program at every candidate the HSA model allows**
(B301; every `k ≥ 1`, launch `L` and HSA-consistent candidate `X` of `Frag.Cands` of `wordQ 2 k`
at `L`): `X` embeds `wordR k`, each barrier of `wordR k` goes to `Cand.HsaBarSync` from
the release fence to the acquire fence, and, the HSA model allowing `X`, at all
values that agree with its reads-from and initial value the graph is race free and each byte the
worker `i` loads in the round `r` has the value the other worker's store of the round wrote
(`amd_round_value`). It is `x_hsa_all` at `wordWA` and `wordRA`, with `WordValue` by
`wordValue_of`. -/
theorem word_hsa_all {k : ℕ} (hk : 0 < k) {L : Launch} {X : PTX.Cand}
    (hC : Cands (wordQ 2 k) L X) (hX : X.AMDConsistent) :
    ∃ f, CandEmbeds (wordR k) X f ∧ (∀ x y, (wordR k).Bar x y → X.HsaBarSync (f x) (f y)) ∧
      WordValue X f fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b := by
  obtain ⟨f, hE, hbar, hv⟩ := x_hsa_all (n := 2) (k := k) (wa := wordWA) (ra := wordRA)
    (B := 8 * k) (wdisj k) hC hX
  exact ⟨f, hE, hbar, wordValue_of hk hv⟩

/-! ## Runs of the ring at every size -/

/-- The lockstep interleaving of `xQ md n k wa ra B` (`lockN`, `linTr`). -/
def xT (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B : ℕ) : PTX.Interleaving :=
  linTr (xQ md n k wa ra B)
    (lockN (xQ md n k wa ra B) (xthreads md n k wa ra B) (xlen md n k wa ra B)).symm

/-- The lockstep interleaving does not depend on the proof of the thread length (every program
`P` of `N` threads and lengths `m = m'`). -/
theorem lockN_congr (P : Litmus) {N m m' : ℕ} (hl : P.threads.length = N) (hm : m = m')
    (hP : ∀ a < N, (P.instrs a).length = m) (hP' : ∀ a < N, (P.instrs a).length = m') :
    linTr P (lockN P hl hP).symm = linTr P (lockN P hl hP').symm := by
  subst hm
  rfl

/-- **`xT md n k wa ra B` is `mT` at one four-byte word written and one read** (every `md`, `n`,
`k`, `wa`, `ra` and `B`; `mQ_one`, `lockN_congr`). -/
theorem xT_eq (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B : ℕ) :
    xT md n k wa ra B = mT md 4 n k 1 1 (fun r i _ => wa r i) (fun r i _ => ra r i) B :=
  lockN_congr (xQ md n k wa ra B) (xthreads md n k wa ra B) (by ring) (xlen md n k wa ra B)
    (mlen md 4 n k 1 1 (fun r i _ => wa r i) (fun r i _ => ra r i) B)

/-- **The lockstep candidate of `xQ md n k wa ra B` is a candidate every model allows** (every
`md`, `n`, `k`, `wa`, `ra` and `B` at which the program is in bounds and placed at `ringL n`,
every arrive of the interleaving precedes each wait of its barrier and phase, and two distinct
writes access disjoint bytes): it is in `Frag.Cands`, SC-consistent, allowed by the HSA model and
by PTX95 at every option (`lin_cands`, `lockN_po`, `scConsistent_iff`, `tsc_ww`). -/
theorem x_lin {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (hB : (xQ md n k wa ra B).InBounds)
    (hP : (xQ md n k wa ra B).Placed (ringL n))
    (hsw : ∀ a b : Fin (xT md n k wa ra B).n, (xT md n k wa ra B).toCand.BarSW a b → a < b)
    (hwd : ∀ a b : Fin (xT md n k wa ra B).n, ((xT md n k wa ra B).lab a).IsWrite →
      ((xT md n k wa ra B).lab b).IsWrite → a ≠ b →
      ((xT md n k wa ra B).lab a).addr + ((xT md n k wa ra B).lab a).size ≤
          ((xT md n k wa ra B).lab b).addr ∨
        ((xT md n k wa ra B).lab b).addr + ((xT md n k wa ra B).lab b).size ≤
          ((xT md n k wa ra B).lab a).addr) :
    Cands (xQ md n k wa ra B) (ringL n) (xT md n k wa ra B).toCand ∧
      (xT md n k wa ra B).toCand.SCConsistent ∧ (xT md n k wa ra B).toCand.AMDConsistent ∧
      ∀ o, (xT md n k wa ra B).toCand.Allowed o := by
  have hv : (xT md n k wa ra B).Valid := ⟨fun _ _ h => h.1.1, fun _ _ h => h.1.1, hsw⟩
  have hX : (xT md n k wa ra B).toCand.SCConsistent :=
    (PTX.Interleaving.scConsistent_iff hv).2 ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩
  refine ⟨lin_cands hP hB _ (lockN_po _ (xthreads md n k wa ra B) (xlen md n k wa ra B)), hX,
    hX.amdConsistent, fun o => tsc_ww o hv fun w w' ℓ hw hw' hc _ => ?_⟩
  obtain ⟨hne, hb, hb', -⟩ := hc
  have h1 : ((xT md n k wa ra B).lab w).addr ≤ ℓ := hb.2.1
  have h2 : ℓ < ((xT md n k wa ra B).lab w).addr + ((xT md n k wa ra B).lab w).size := hb.2.2
  have h3 : ((xT md n k wa ra B).lab w').addr ≤ ℓ := hb'.2.1
  have h4 : ℓ < ((xT md n k wa ra B).lab w').addr + ((xT md n k wa ra B).lab w').size := hb'.2.2
  rcases hwd w w' hw hw' hne with h | h <;> omega

/-- The lockstep interleaving of `ringQ md n k` (`lockN`, `linTr`). -/
def rT (md n k : ℕ) : PTX.Interleaving :=
  linTr (ringQ md n k) (lockN (ringQ md n k) (rthreads md n k) (rlen md n k)).symm

/-- **The lockstep candidate of `ringQ md n k` is a candidate every model allows** under the
premises of `x_lin`, of which this is the instance at the ring's words. -/
theorem ring_lin {md n k : ℕ} (hB : (ringQ md n k).InBounds)
    (hP : (ringQ md n k).Placed (ringL n))
    (hsw : ∀ a b : Fin (rT md n k).n, (rT md n k).toCand.BarSW a b → a < b)
    (hwd : ∀ a b : Fin (rT md n k).n, ((rT md n k).lab a).IsWrite →
      ((rT md n k).lab b).IsWrite → a ≠ b →
      ((rT md n k).lab a).addr + ((rT md n k).lab a).size ≤ ((rT md n k).lab b).addr ∨
        ((rT md n k).lab b).addr + ((rT md n k).lab b).size ≤ ((rT md n k).lab a).addr) :
    Cands (ringQ md n k) (ringL n) (rT md n k).toCand ∧ (rT md n k).toCand.SCConsistent ∧
      (rT md n k).toCand.AMDConsistent ∧ ∀ o, (rT md n k).toCand.Allowed o :=
  x_lin (md := md) (n := n) (k := k) (wa := ringWA n) (ra := ringRA n) (B := 4 * n * k) hB hP hsw
    hwd

/-- A position whose label is a write is a store, at the label's address and size (for every
program and position). -/
theorem posLabel_wr {P : Litmus} {p : InstrPos P} (hw : (posLabel P p).IsWrite) :
    ∃ addr size src s sc, (P.instrs p.1.1)[p.1.2]? = some (.st addr size src s sc) ∧
      (posLabel P p).addr = addr ∧ (posLabel P p).size = size := by
  rcases hi : (P.instrs p.1.1)[p.1.2]? with _ | i
  · simp [PTX.Label.IsWrite, (posLabel_exit hi).1] at hw
  · cases i
    case st addr size src s sc =>
      obtain ⟨-, -, h1, h2⟩ := posLabel_st hi
      exact ⟨addr, size, src, s, sc, rfl, h1, h2⟩
    case ld r a sz s sc => simp [PTX.Label.IsWrite, (posLabel_ld hi).1] at hw
    all_goals
      revert hw
      simp [posLabel, hi, evLabel, request, PTX.Label.IsWrite]

/-- **`xQ md n k wa ra B` is in bounds** (every `md`, `n`, `k`, `wa`, `ra` and `B` such that each
word `wa r i` and `ra r i` of a round `r < k` and a worker `i < n` is a multiple of four whose
four bytes are below `B`): each store and load accesses such a word. -/
theorem x_inb {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ}
    (hB : ∀ r < k, ∀ i < n, wa r i % 4 = 0 ∧ wa r i + 4 ≤ B ∧ ra r i % 4 = 0 ∧ ra r i + 4 ≤ B) :
    (xQ md n k wa ra B).InBounds :=
  m_inb (md := md) (z := 4) (n := n) (k := k) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) (B := B)
    (by norm_num) fun r hr i hi =>
      ⟨fun _ _ => ⟨(hB r hr i hi).1, (hB r hr i hi).2.1⟩, fun _ _ => (hB r hr i hi).2.2⟩

/-- **`xQ md n k wa ra B` is placed at `ringL n`** (every `md`, `n`, `k`, `wa`, `ra` and `B`): its
`n` threads are the launch's, each of the CTA `0`, the cluster `0` and the device `0`. -/
theorem x_placed (md n k : ℕ) (wa ra : ℕ → ℕ → ℕ) (B : ℕ) :
    (xQ md n k wa ra B).Placed (ringL n) :=
  m_placed md 4 n k 1 1 (fun r i _ => wa r i) (fun r i _ => ra r i) B

/-- **A wait of `xQ md n k wa ra B` comes after each arrive of its barrier and phase** (every
`md`, `n`, `k`, `wa`, `ra`, `B`, `p` and `q`, labelled an arrive and a wait of one barrier and
phase): the wait's position in its thread is the later (`paired_wait`, `xphase_eq`). -/
theorem x_sw_pos {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (p q : InstrPos (xQ md n k wa ra B))
    (ha : (posLabel (xQ md n k wa ra B) p).kind = .barArrive)
    (hb : (posLabel (xQ md n k wa ra B) q).kind = .barWait)
    (hbar : (posLabel (xQ md n k wa ra B) p).bar = (posLabel (xQ md n k wa ra B) q).bar)
    (hph : (posLabel (xQ md n k wa ra B) p).phase = (posLabel (xQ md n k wa ra B) q).phase) :
    p.1.2 < q.1.2 :=
  m_sw_pos (md := md) (z := 4) (n := n) (k := k) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) (B := B)
    p q ha hb hbar hph

/-- **Each `Cand.BarSW` edge of the lockstep interleaving of `xQ md n k wa ra B` goes forward**
(every `md`, `n`, `k`, `wa`, `ra` and `B`; `lockN`, `x_sw_pos`). -/
theorem x_sw {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (a b : Fin (xT md n k wa ra B).n)
    (h : (xT md n k wa ra B).toCand.BarSW a b) : a < b := by
  revert a b h
  rw [xT_eq]
  exact m_sw

/-- **Two distinct writes of `xQ md n k wa ra B` access disjoint bytes** (`md` 1 or 2, every `n`,
`k`, `wa`, `ra` and `B` at which the words `wa r i` written by distinct rounds `r < k` or workers
`i < n` are disjoint, and distinct positions labelled writes): each is the store of the word
`wa r i` of a round `r` of a thread `i` (`xsplit`, `xblk_st`), one per round and thread. -/
theorem x_wd {md n k : ℕ} {wa ra : ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2)
    (hW : ∀ r < k, ∀ r' < k, ∀ i < n, ∀ i' < n, (r, i) ≠ (r', i') →
      wa r i + 4 ≤ wa r' i' ∨ wa r' i' + 4 ≤ wa r i)
    {p q : InstrPos (xQ md n k wa ra B)} (hp : (posLabel (xQ md n k wa ra B) p).IsWrite)
    (hq : (posLabel (xQ md n k wa ra B) q).IsWrite) (hne : p ≠ q) :
    (posLabel (xQ md n k wa ra B) p).addr + (posLabel (xQ md n k wa ra B) p).size ≤
        (posLabel (xQ md n k wa ra B) q).addr ∨
      (posLabel (xQ md n k wa ra B) q).addr + (posLabel (xQ md n k wa ra B) q).size ≤
        (posLabel (xQ md n k wa ra B) p).addr := by
  obtain ⟨a1, s1, src1, m1, c1, h1, ha1, hs1⟩ := posLabel_wr hp
  obtain ⟨a2, s2, src2, m2, c2, h2, ha2, hs2⟩ := posLabel_wr hq
  obtain ⟨q1, o1, ht1, hq1, -, hj1, hb1⟩ := xsplit p h1
  obtain ⟨q2, o2, ht2, hq2, -, hj2, hb2⟩ := xsplit q h2
  obtain ⟨rfl, rfl, rfl⟩ := xblk_st hmd hb1
  obtain ⟨rfl, rfl, rfl⟩ := xblk_st hmd hb2
  rw [ha1, hs1, ha2, hs2]
  refine hW q1 hq1 q2 hq2 p.1.1 ht1 q.1.1 ht2 fun h => hne ?_
  simp only [Prod.mk.injEq] at h
  obtain ⟨rfl, hi⟩ := h
  exact Subtype.ext (Prod.ext_iff.2 ⟨hi, hj1.trans hj2.symm⟩)

/-! ## The word exchange's deleted lemmas (rule 1)

Each example below is the statement of a lemma of the word exchange at 5273f7ef (or, for
`wblock_paired`, `wblock_mem`, `wmem`, `wbars` and `wq_prog`, at eab257d9), with its name in the
comment before it, proved by the lemma of `xR` and `xQ` at the word addresses `wordWA` and
`wordRA`, of which `wordR k` and `wordQ md k` are instances by definition. The other lemmas of the
word exchange (`wblock_ld`, `wblock_at_ld`, `wdisj`, `wlen`, `wordValue_of`, `wp`, `wpos`,
`wthreads`, and the definitions) keep their names and statements above. -/

-- `wblock_len`
example (md i r : ℕ) : (wblock md i r).length = 2 * (wsync md).length + 2 :=
  xblk_len md (8 * r + 4 * i) (8 * r + 4 * (1 - i))

-- `winstrs`
example {md k a : ℕ} (ha : a < 2) :
    (wordQ md k).instrs a = (List.range k).flatMap (wblock md a) :=
  xinstrs (md := md) (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) ha

-- `wget`
example {md k a q o : ℕ} (ha : a < 2) (hq : q < k) (ho : o < 2 * (wsync md).length + 2) :
    ((wordQ md k).instrs a)[q * (2 * (wsync md).length + 2) + o]? = (wblock md a q)[o]? :=
  xget (md := md) (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) ha hq ho

-- `wsplit`
example {md k : ℕ} (p : InstrPos (wordQ md k)) {i : Instr}
    (h : ((wordQ md k).instrs p.1.1)[p.1.2]? = some i) :
    ∃ q o, p.1.1 < 2 ∧ q < k ∧ o < 2 * (wsync md).length + 2 ∧
      p.1.2 = q * (2 * (wsync md).length + 2) + o ∧ (wblock md p.1.1 q)[o]? = some i :=
  xsplit (md := md) (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) p h

-- `wblock_st`
example {md i r o a sz : ℕ} {src : Src} {sm : PTX.Sem} {sc : PTX.Scope}
    (hmd : md = 1 ∨ md = 2) (h : (wblock md i r)[o]? = some (.st a sz src sm sc)) :
    o = 0 ∧ a = 8 * r + 4 * i ∧ sz = 4 :=
  xblk_st (a := 8 * r + 4 * i) (b := 8 * r + 4 * (1 - i)) hmd h

-- `wphase_lt`
example {k : ℕ} (x : (wordR k).Ev) : (wordR k).phase x < 6 :=
  xphase_lt (n := 2) (k := k) (wa := wordWA) (ra := wordRA) x

-- `wembed`
example {md k : ℕ} (hmd : md = 1 ∨ md = 2) {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (wordQ md k)) (hlab : ∀ e, X.lab e = posLabel (wordQ md k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) :
    CandEmbeds (wordR k) X fun x => pos.symm (wp md k x) :=
  x_embed (md := md) (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) hmd pos hlab hpo

-- `wl_arrive`
example {md k : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (wordQ md k)}
    (hlab : ∀ e, X.lab e = posLabel (wordQ md k) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((wordQ md k).instrs l)[j]? = some (.arrive id)) :
    (X.lab e).kind = .barArrive ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = arrivePhase ((wordQ md k).instrs l) id j ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  xl_arrive (md := md) (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) hlab h1 h2 h

-- `wl_wait`
example {md k : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (wordQ md k)}
    (hlab : ∀ e, X.lab e = posLabel (wordQ md k) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((wordQ md k).instrs l)[j]? = some (.wait id)) :
    (X.lab e).kind = .barWait ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = waitedPhase ((wordQ md k).instrs l) id j ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  xl_wait (md := md) (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) hlab h1 h2 h

-- `wl_fence`
example {md k : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (wordQ md k)}
    (hlab : ∀ e, X.lab e = posLabel (wordQ md k) (pos e)) {e : X.E} {l j : ℕ} {s : PTX.Sem}
    {sc : PTX.Scope} (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((wordQ md k).instrs l)[j]? = some (.fence s sc)) :
    (X.lab e).kind = .fence ∧ (X.lab e).sem = s ∧ (X.lab e).scope = sc ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  xl_fence (md := md) (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) hlab h1 h2 h

-- `wphase_eq`
example (md k a a' id j : ℕ) (ha : a < 2) (ha' : a' < 2) :
    arrivePhase ((wordQ md k).instrs a) id j = arrivePhase ((wordQ md k).instrs a') id j :=
  xphase_eq md 2 k wordWA wordRA (8 * k) a a' id j ha ha'

-- `wbar_all`
example {k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (wordQ 1 k))
    (hlab : ∀ e, X.lab e = posLabel (wordQ 1 k) (pos e)) (x y : (wordR k).Ev)
    (h : (wordR k).Bar x y) : X.BarSW (pos.symm (wp 1 k x)) (pos.symm (wp 1 k y)) :=
  x_bar (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) pos hlab x y h

-- `wsync2`
example {k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (wordQ 2 k))
    (hlab : ∀ e, X.lab e = posLabel (wordQ 2 k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {m m' q o : ℕ} (hm : m < 2) (hm' : m' < 2) (hq : q < k) (ho : o = 1 ∨ o = 6)
    {F G : X.E} (hF1 : (pos F).1.1 = m) (hF2 : (pos F).1.2 = q * 10 + o)
    (hG1 : (pos G).1.1 = m') (hG2 : (pos G).1.2 = q * 10 + o + 3) : X.HsaBarSync F G :=
  xsync2 (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) pos hlab hpo hm hm' hq ho
    hF1 hF2
    hG1 hG2

-- `whsa_all`
example {k : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (wordQ 2 k))
    (hlab : ∀ e, X.lab e = posLabel (wordQ 2 k) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    (x y : (wordR k).Ev) (h : (wordR k).Bar x y) :
    X.HsaBarSync (pos.symm (wp 2 k x)) (pos.symm (wp 2 k y)) :=
  x_hsa (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) pos hlab hpo x y h

-- `wblock_paired`
example (md i r : ℕ) (l : List Instr) :
    pairedFrom (wblock md i r ++ l) [] = pairedFrom l [] :=
  xblk_paired md (8 * r + 4 * i) (8 * r + 4 * (1 - i)) l

-- `wblock_mem`
example {md i r : ℕ} {ins : Instr} (h : ins ∈ wblock md i r) :
    ins.weakSt = true ∧ ins.scFence = false :=
  xblk_mem (md := md) (a := 8 * r + 4 * i) (b := 8 * r + 4 * (1 - i)) h

-- `wmem`
example {md k : ℕ} {t : List Instr} (h : t ∈ (wordQ md k).threads) :
    ∃ i, t = (List.range k).flatMap (wblock md i) :=
  xmem (md := md) (n := 2) (k := k) (wa := wordWA) (ra := wordRA) (B := 8 * k) h

-- `wbars`
example (md k i : ℕ) : ((List.range k).flatMap (wblock md i)).filter Instr.isBar =
    (List.range k).flatMap fun _ => (wsync md ++ wsync md).filter Instr.isBar :=
  xbars md k wordWA wordRA i

-- `wq_prog`
example (md k : ℕ) : (wordQ md k).Paired ∧ (wordQ md k).WeakStores ∧
    (wordQ md k).NoFenceSC ∧ (wordQ md k).SameBars :=
  x_prog md 2 k wordWA wordRA (8 * k)


/-! ## The deleted lemmas of the `x` family (rule 1)

Each example below is the statement of a lemma at e00de2df that only the proofs of `x_embed`,
`xblk_ld` and `xblk_st` used, with its name in the comment before it; since round 191 these three
are corollaries of `m_embed`, `mblk_ld` and `mblk_st` (GPUCoreTest/RoundsMulti.lean). The
events `xwrE` and `xrdE` are kept for the statements of `wloc_xwrE` and `rloc_xrdE`. -/

-- `wsync_two`
example : wsync 2 = [.fence .release .cta, .arrive 0, .wait 0, .fence .acquire .cta] := rfl

-- `woff_lt`
example {s : ℕ} (hs : 1 ≤ s) (p : ℕ) : woff s p < 2 * s + 2 := by
  unfold woff
  split <;> omega

-- `woff_mono`
example {s p p' : ℕ} (hs : 2 ≤ s) (hp' : p' < 6) (h : p < p') : woff s p < woff s p' := by
  obtain ⟨h0, h1, h2, h3, h4, h5⟩ := woff_vals s
  interval_cases p' <;> interval_cases p <;> simp only [h0, h1, h2, h3, h4, h5] <;> omega

-- `woff_inj`
example {s p p' : ℕ} (hs : 2 ≤ s) (hp : p < 6) (hp' : p' < 6)
    (h : woff s p = woff s p') : p = p' := by
  obtain ⟨h0, h1, h2, h3, h4, h5⟩ := woff_vals s
  interval_cases p <;> interval_cases p' <;> simp only [h0, h1, h2, h3, h4, h5] at h <;> omega

-- `rloc_xrdE`: the read `xrdE r i j` reads the byte `j` of the word at `ra r i`
example {n k : ℕ} {wa ra : ℕ → ℕ → ℕ} (r : Fin k) (i : Fin n) (j : Fin 4) :
    (xR n k wa ra).rloc (xrdE r i j) = some (ra (r : ℕ) (i : ℕ) + (j : ℕ)) := by
  have h := rloc_mrdE (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) r i j (by omega)
  rwa [Nat.mod_eq_of_lt j.isLt] at h

-- `wloc_xwrE`: the write `xwrE r i j` writes the byte `j` of the word at `wa r i`
example {n k : ℕ} {wa ra : ℕ → ℕ → ℕ} (r : Fin k) (i : Fin n) (j : Fin 4) :
    (xR n k wa ra).wloc (xwrE r i j) = some (wa (r : ℕ) (i : ℕ) + (j : ℕ)) := by
  have h := wloc_mwrE (z := 4) (p := 1) (q := 1) (wa := fun r i _ => wa r i)
    (ra := fun r i _ => ra r i) r i j (by omega)
  rwa [Nat.mod_eq_of_lt j.isLt] at h

end GPUCore.Par.Rounds.FragTest
