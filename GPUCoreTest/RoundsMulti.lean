module

public import GPUCoreTest.Rounds
public import GPUCoreTest.FragAMD

/-! # Round programs of several words of `z` bytes per worker and round (B301)

`mR z n k p q wa ra`: `n` workers and `k` rounds; in the round `r` the worker `i` writes the `z`
bytes of each of the `p` words at `wa r i 0`, ..., `wa r i (p - 1)`, in that order, and then reads
the `z` bytes of each of the `q` words at `ra r i 0`, ..., `ra r i (q - 1)`. `mQ md z n k p q wa ra
B`, its fragment program (`n` threads of one CTA, each round `mblk md z p q (wa r i) (ra r i)`: the
`p` weak `z`-byte stores of the bytes `(t + 1).toUInt8` (`t < z`, `(t + 1) % 256`), the barrier
`wsync md`, the `q` weak `z`-byte loads and the barrier; `B` bytes, all `0` at the start). The
word size `z` and the counts `p` and `q` are the same at every worker and round; the addresses are
any.

* GPUCoreTest/RoundsFrag.lean's `xR` and `xQ` are its instances at `z = 4` and `p = q = 1`, by
  proved equations there (`mR_one`, `mQ_one`; `mp_one` and `xT_eq` for the positions and the
  lockstep interleaving); their definitions are kept, and since round 191 each of
  their theorems with a theorem here is that theorem at this instance. The barrier `wsync`, the
  lockstep numbering `lockN`, the launch `ringL` and the other lemmas both use are declared here,
  moved from RoundsFrag and GPUCoreTest/RoundsWit.lean. Every round program `P` over `ℕ` whose
  `P.writes r i` and `P.reads r i` have the lengths `p` and `q` at every `r` and `i`, out of
  range included, is `mR` at `z = 1` (`mR_of_counts`). Where they have those lengths at the
  rounds below `P.rounds` and the workers below `P.workers` only, `mR` at `z = 1` has `P`'s
  writes and reads there (`mR_at`), and every candidate of its one-byte fragment program embeds
  `P` (`m_embed_of_counts`, through `embeds_agree`; round 191, B301). Where moreover `P`'s
  locations in range are below `B` and `P` has `DisjointWrites`, the lockstep candidate of that
  program is in `Frag.Cands`, allowed by every model, and embeds `P` (`m_counts_lin`); at `cP2`
  and `cP3`, whose counts out of range differ from those in range so that no count is the length
  at every `r` and `i`, it is (`m_counts_runs`).
* Every candidate (every `z`, `n`, `k`, `p`, `q`, `wa`, `ra` and `B`, `md` 1 or 2, every
  candidate in `Frag.Cands` of `mQ md z n k p q wa ra B`): it embeds `mR z n k p q wa ra` at the
  positions of its events (`m_embed`), each barrier goes to `Cand.BarSW` (`m_bar`) or, fenced, to
  `Cand.HsaBarSync` (`m_hsa`); where `mR z n k p q wa ra` has `Par.Rounds.DisjointWrites`, two
  conflicting events are ordered by `Cand.RfFree` and there is no PTX95 data race (`m_rfFree`,
  `m_noRace`), and the round value at every read (`XValue`) holds for the candidates the model
  allows, each theorem assuming it: those PTX95 allows (`m_ptx95_all`), the SC-consistent ones
  (`m_sc_all`) and those the HSA model allows (`m_hsa_all`). `m_disj` gives `DisjointWrites` from
  the words written in each round by distinct workers, or by one worker at distinct positions,
  being disjoint. Each of these is about the candidates there are; at `z = 0` there are none
  where some worker in some round has an access (`m_z0_noCands`).
* Word sizes and counts that depend on the round and the worker (B301):
  `vR z n k p q wa ra` and its fragment program `vQ md z n k p q wa ra B` take `z`, `p` and `q` as
  functions of the round and the worker. Every candidate in `Frag.Cands` of `vQ` embeds `vR`
  (`v_embed`), each barrier goes to `Cand.BarSW` (`v_bar`) or, fenced, to `Cand.HsaBarSync`
  (`v_hsa`); with `DisjointWrites` (`v_disj`) there are `v_rfFree`, `v_noRace`, `v_ptx95_all`,
  `v_sc_all` and `v_hsa_all`. At constant `z`, `p` and `q`, `vR` and `vQ` are `mR` and `mQ` by
  definition, and each `m` theorem of the bullet above, `m_embed` and `m_prog` is its `v` theorem
  there, the statement unchanged; `v_inb` and `v_placed` give the premises of `Frag.Cands` with
  `m_inb` and `m_placed` at constant `z`, `p` and `q`. The instances `v_instA` (two
  workers and two rounds, the counts differing between the workers and between the rounds) and
  `v_instBa` (three workers, the word sizes and the counts differing between the workers, at the
  aligned bases `waV`; round 193's `v_instB`, renamed in round 194) apply them; GPUCoreTest/RoundsVar.lean exhibits at each a
  candidate in `Frag.Cands` that every model allows (`v_lin_disj`, `v_runs`), the
  witness below being the lockstep one at constant counts. Every round program `P` over `ℕ`,
  whatever its counts, is `vR` at one-byte words with its own counts and locations (`vR_self`,
  `sR P = P`), so every candidate of its one-byte fragment program `sQ md P B` embeds it
  (`v_embed_self`) and, with `DisjointWrites`, has the round value and no data race
  (`v_self_all`; GPUCoreTest/RoundsWit.lean's `v_self_runs` at `sP2` and `sP3`, whose counts
  differ in range, and `swap_frag`, the swap program at every worker count, B363).
* The witness: the lockstep candidate of `mQ md z n k p q wa ra B` (`md` 1 or 2, at the launch
  `ringL n`) is in `Frag.Cands`, SC-consistent and allowed by the HSA model and by PTX95 at every
  option where `0 < z`, its words are multiples of `z` below `B` and `mR z n k p q wa ra` has
  `DisjointWrites` (`m_lin_disj`). The premise `0 < z` is needed: at `z = 0`, where some worker
  in some round has a store or a load (`0 < n`, `0 < k`, and `0 < p` or `0 < q`), `Frag.Cands` is
  empty, since a store or a load of `0` bytes is not in bounds (`m_z0_not_inb`, `m_z0_noCands`;
  instances `m_z0_runs`). At `z = 0` with `n = 0`, `k = 0` or `p = q = 0` the program has no
  access, and no witness is proved there.
* Instances (`m_runs`): two workers, two rounds, two four-byte words written and two read per
  worker and round (`wa2`, `ra2`, 32 bytes), and three workers, one round, one byte written and
  two read (`wa1`, `ra1`, 3 bytes). The control (`m_overlap`): two four-byte words of one worker
  that overlap (`waO`), at which `DisjointWrites` fails.

Not proved here: the lockstep candidate where the word sizes or the counts differ between workers
or rounds (`lockN` takes threads of one length; logs/s192/a/attic/nonuniform2/README.md); a
candidate there that every model allows is GPUCoreTest/RoundsVar.lean's `v_lin_disj` (shift
193). Other barriers and other launches (B301's rest).
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-! ## The barrier, the lockstep numbering and the lemmas the round programs share

Moved from GPUCoreTest/RoundsFrag.lean and GPUCoreTest/RoundsWit.lean (names,
namespace and statements kept), so that the `m` family comes before the `x` family. -/

/-- The barrier of the fragment program: none (`0`), an arrive and a wait of the CTA barrier `0`
(`1`), or that pair between a workgroup-scope release fence and a workgroup-scope acquire fence
(`2`, as the AMDGPU memory model lowers a workgroup barrier, GPUCoreTest/FragAMD.lean's
`fstage`). -/
def wsync : ℕ → List Instr
  | 0 => []
  | 1 => [.arrive 0, .wait 0]
  | _ => [.fence .release .cta, .arrive 0, .wait 0, .fence .acquire .cta]

/-- Blocks of `S` numbers are ordered by their index. -/
theorem blk_lt {S q q' o o' : ℕ} (ho : o < S) (h : q < q') : q * S + o < q' * S + o' := by
  have : (q + 1) * S ≤ q' * S := Nat.mul_le_mul_right S h
  rw [Nat.add_mul, Nat.one_mul] at this
  omega

/-- The labels of a candidate of `Frag.Cands` are of one view and the generic proxy. -/
theorem cands_view {P : Litmus} {X : PTX.Cand} (pos : X.E ≃ InstrPos P)
    (hlab : ∀ e, X.lab e = posLabel P (pos e)) :
    (∀ a b, (X.lab a).view = (X.lab b).view) ∧ ∀ a, (X.lab a).Generic := by
  refine ⟨fun a b => ?_, fun a => ?_⟩
  · obtain ⟨_, h⟩ := posLabel_ev P (pos a)
    obtain ⟨_, h'⟩ := posLabel_ev P (pos b)
    rw [hlab, hlab, h, h', evLabel_view, evLabel_view]
  · obtain ⟨_, h⟩ := posLabel_ev P (pos a)
    rw [hlab, h]
    exact evLabel_generic _ _

/-- The arrive count grows with the position (every instruction list, barrier and positions;
`Frag.filter_take_le`). -/
theorem arrivePhase_mono (is : List Instr) (id : ℕ) {a b : ℕ} (h : a ≤ b) :
    arrivePhase is id a ≤ arrivePhase is id b :=
  filter_take_le _ is h

/-- Rounds that each close the barriers they open are paired (every list of rounds). -/
theorem blocks_paired {f : ℕ → List Instr} (h : ∀ r l, pairedFrom (f r ++ l) [] = pairedFrom l [])
    (rs : List ℕ) : pairedFrom (rs.flatMap f) [] = true := by
  induction rs with
  | nil => simp [pairedFrom]
  | cons r rs ih => rw [List.flatMap_cons, h, ih]

/-- **The round value of a round program `R` at a candidate** `X` with the map `f` and the
synchronization edges `s`, at every read: at all values `rv`, `wv`, `init` that agree with `X`'s
reads-from and, where a read has none, with the initial value, `candGraph X s` is race free and
each read `y` of `R` of a byte `ℓ` has `Par.Rounds.RoundValue` there (the conclusion of
GPUCore/RoundsInst.lean's round value theorems at every read). -/
def XValue {R : Rounds ℕ} (X : PTX.Cand) (f : R.Ev → X.E) (s : X.E → X.E → Prop) : Prop :=
  ∀ (V : Type) (rv wv : X.E → ℕ → V) (init : ℕ → V),
    (∀ w r ℓ, X.rf w r ℓ → rv r ℓ = wv w ℓ) →
    (∀ r ℓ, (X.lab r).IsRead ∧ (X.lab r).Byte ℓ → (∀ w, ¬ X.rf w r ℓ) → rv r ℓ = init ℓ) →
    ∀ (y : R.Ev) (ℓ : ℕ), R.rloc y = some ℓ →
      (candGraph X s).RaceFree ∧ RoundValue f rv wv init y ℓ

/-- The positions of a program of `N` threads of `m` instructions each, numbered in lockstep: the
position `j` of the thread `a` is `N * j + a` (for every `N` and such program; `lock2` at
`N = 2`). -/
def lockN (P : Litmus) {N : ℕ} (hl : P.threads.length = N) {m : ℕ}
    (hP : ∀ a < N, (P.instrs a).length = m) : Fin (N * (m + 1)) ≃ InstrPos P where
  toFun i := ⟨(i.val % N, i.val / N), by
    have hi := i.isLt
    have hN : 0 < N := Nat.pos_of_ne_zero fun h => by subst h; simp at hi
    have h1 : i.val % N < N := Nat.mod_lt _ hN
    have h2 : (P.instrs (i.val % N)).length = m := hP _ h1
    show i.val % N < P.threads.length ∧ i.val / N ≤ (P.instrs (i.val % N)).length
    refine ⟨hl ▸ h1, ?_⟩
    rw [h2]
    exact Nat.lt_succ_iff.1 ((Nat.div_lt_iff_lt_mul hN).2 (lt_of_lt_of_eq hi (Nat.mul_comm _ _)))⟩
  invFun p := ⟨N * p.1.2 + p.1.1, by
    have h1 : p.1.1 < N := hl ▸ p.2.1
    have h2 : p.1.2 ≤ m := hP _ h1 ▸ p.2.2
    calc N * p.1.2 + p.1.1 < N * p.1.2 + N := by omega
      _ = N * (p.1.2 + 1) := by ring
      _ ≤ N * (m + 1) := Nat.mul_le_mul_left _ (by omega)⟩
  left_inv i := Fin.ext (show N * (i.val / N) + i.val % N = i.val from Nat.div_add_mod _ _)
  right_inv p := by
    have h1 : p.1.1 < N := hl ▸ p.2.1
    have hN : 0 < N := by omega
    apply Subtype.ext
    apply Prod.ext
    · show (N * p.1.2 + p.1.1) % N = p.1.1
      rw [Nat.add_comm, Nat.add_mul_mod_self_left]
      exact Nat.mod_eq_of_lt h1
    · show (N * p.1.2 + p.1.1) / N = p.1.2
      rw [Nat.add_comm, Nat.add_mul_div_left _ _ hN, Nat.div_eq_of_lt h1, Nat.zero_add]

/-- The lockstep numbering extends program order (for every `N` and program of `N` threads of `m`
instructions each). -/
theorem lockN_po (P : Litmus) {N : ℕ} (hl : P.threads.length = N) {m : ℕ}
    (hP : ∀ a < N, (P.instrs a).length = m) (p q : InstrPos P) (h : PosPo P p q) :
    (lockN P hl hP).symm p < (lockN P hl hP).symm q := by
  obtain ⟨h1, h2⟩ := h
  have hN : 0 < N := by
    have := p.2.1
    omega
  have h3 : N * p.1.2 < N * q.1.2 := mul_lt_mul_of_pos_left h2 hN
  show N * p.1.2 + p.1.1 < N * q.1.2 + q.1.1
  omega

/-- A launch of one CTA of `n` threads at the device 0 (`lbL` at `n = 2`). -/
def ringL (n : ℕ) : Launch := { lbL with block := ⟨n, 1, 1⟩ }

/-- **A fenced barrier's synchronization lies in the rf-free order** (every candidate `X` and
events `a`, `b`): `Cand.HsaBarSync a b` is a program-order edge from `a` to an arrive, a path of
program order and `Cand.BarSW` edges (`Cand.HsaBarExec`, `Cand.HsaBarPart`) to a wait, and a
program-order edge to `b`. -/
theorem hsaBarSync_rfFree {X : PTX.Cand} {a b : X.E} (h : X.HsaBarSync a b) : X.RfFree a b := by
  obtain ⟨-, -, -, -, -, A, W, hA, -, hAW, -, hW⟩ := h
  have hex : ∀ {x y : X.E}, X.HsaBarExec x y → X.RfFree x y := fun h => by
    induction h with
    | single h => exact .single (h.2.2.imp id fun h => h.1)
    | tail _ h ih => exact ih.tail (h.2.2.imp id fun h => h.1)
  exact (Relation.TransGen.head (.inl hA) (hex hAW)).tail (.inl hW)

/-- **Conflicting events of a candidate that embeds a round program with disjoint writes are
ordered by the rf-free order** (every round program `P` over bytes with `DisjointWrites`,
candidate `X`, map `f` at which `X` embeds `P`, `CandEmbeds`, sending each arrival at a barrier
and wait at it to an rf-free edge, and every conflict `a`, `b` at `ℓ`):
`Par.Rounds.roundOrder_of_embed` at `candGraph X X.RfFree`, whose happens-before lies in the
rf-free order. -/
theorem embed_rfFree {P : Rounds ℕ} (hD : P.DisjointWrites) {X : PTX.Cand} {f : P.Ev → X.E}
    (hE : CandEmbeds P X f) (hbar : ∀ x y, P.Bar x y → X.RfFree (f x) (f y)) {a b : X.E}
    {ℓ : ℕ} (hc : X.Conflict a b ℓ) : X.RfFree a b ∨ X.RfFree b a := by
  have hO := roundOrder_of_embed (G := candGraph X X.RfFree) hD
    (fun x y h => ⟨(hE.fiber x y h).1, (hE.fiber x y h).2.2⟩) hE.rd hE.wr
    (fun x y h h' hne => .single (.inl ⟨hE.po x y h h' hne, kindOp_ne_copy _⟩))
    fun x y h => .single (.inr (.inl (hbar x y h)))
  have hrf : ∀ {a b}, (candGraph X X.RfFree).Hb a b → X.RfFree a b := fun h => by
    have h' := candGraph_hb.1 h
    clear h
    induction h' with
    | single h => exact h.elim (fun h => .single (.inl h)) id
    | tail _ h ih => exact h.elim (fun h => ih.tail (.inl h)) ih.trans
  obtain ⟨hne, ha, hb, hw⟩ := hc
  exact (hO.raceFree a b ℓ ⟨hne, ha.1.imp (fun h => ⟨h, ha⟩) (fun h => ⟨h, ha⟩),
    hb.1.imp (fun h => ⟨h, hb⟩) (fun h => ⟨h, hb⟩),
    hw.imp (fun h => ⟨h, ha⟩) (fun h => ⟨h, hb⟩)⟩).imp hrf hrf

/-! ## The round program and its fragment program -/

/-- **A round program of `p` written and `q` read words of `z` bytes per worker and round** at
`n` workers, `k` rounds and the word addresses `wa` and `ra`: in the round `r` the worker `i`
writes the `z` bytes at each `wa r i j` (`j < p`, in order of `j`), then reads the `z` bytes at
each `ra r i j` (`j < q`, in order of `j`); its write `t < z * p` is of the byte
`wa r i (t / z) + t % z`, its read `t < z * q` of the byte `ra r i (t / z) + t % z`. -/
def mR (z n k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) : Rounds ℕ where
  workers := n
  rounds := k
  writes r i := (List.range (z * p)).map fun t => wa r i (t / z) + t % z
  reads r i := (List.range (z * q)).map fun t => ra r i (t / z) + t % z

/-- A list over `ℕ` is the map of its one-byte words over the range of its length: the location
`t / 1 + t % 1`, that is `t`, at each index `t` (every `l`). -/
theorem range_getD (l : List ℕ) :
    ((List.range (1 * l.length)).map fun t => l.getD (t / 1) 0 + t % 1) = l := by
  simp only [Nat.one_mul, Nat.div_one, Nat.mod_one, Nat.add_zero]
  refine List.ext_getElem (by simp) fun t _ h2 => ?_
  simp [List.getD_eq_getElem?_getD, h2]

/-- **`mR` at one-byte words has the writes and the reads of a round program `P` over `ℕ` at every
round `r` and worker `i` where they have the lengths `p` and `q`** (every `P`, `p`, `q`, `r` and
`i`, below `P.rounds` and `P.workers` or not; B301): its word `j` of the worker `i` in the round
`r` is `P`'s location `j` there. -/
theorem mR_at (P : Rounds ℕ) {p q r i : ℕ} :
    ((P.writes r i).length = p → (mR 1 P.workers P.rounds p q
      (fun r i j => (P.writes r i).getD j 0) (fun r i j => (P.reads r i).getD j 0)).writes r i =
        P.writes r i) ∧
    ((P.reads r i).length = q → (mR 1 P.workers P.rounds p q
      (fun r i j => (P.writes r i).getD j 0) (fun r i j => (P.reads r i).getD j 0)).reads r i =
        P.reads r i) :=
  ⟨fun h => by subst h; exact range_getD _, fun h => by subst h; exact range_getD _⟩

/-- **Every round program over `ℕ` whose workers each write `p` and read `q` locations in every
round is `mR` at one-byte words** (every `P`, `p` and `q` such that `(P.writes r i).length = p`
and `(P.reads r i).length = q` at every `r` and `i`): its word `j` of the worker `i` in the round
`r` is its location `j` (`mR_at` at every `r` and `i`). -/
theorem mR_of_counts (P : Rounds ℕ) {p q : ℕ} (hw : ∀ r i, (P.writes r i).length = p)
    (hr : ∀ r i, (P.reads r i).length = q) :
    mR 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
      (fun r i j => (P.reads r i).getD j 0) = P :=
  congrArg₂ (Rounds.mk P.workers P.rounds)
    (funext fun r => funext fun i => (mR_at P (q := q)).1 (hw r i))
    (funext fun r => funext fun i => (mR_at P (p := p)).2 (hr r i))

/-- The store of the word `j` of a round of `mQ`: the weak `z`-byte store at `a j` of the bytes
`(t + 1).toUInt8` for `t < z`, that is `(t + 1) % 256`, so that from `z = 256` on the byte `255`
is `0` and the bytes repeat every 256 (`[1, 2, 3, 4]` at `z = 4`). -/
def mst (z : ℕ) (a : ℕ → ℕ) (j : ℕ) : Instr :=
  .st (a j) z (.imm ((List.range z).map fun t => (t + 1).toUInt8)) .weak .cta

/-- The load of the word `j` of a round of `mQ`: the weak `z`-byte load of `b j` into the
register `1`. -/
def mld (z : ℕ) (b : ℕ → ℕ) (j : ℕ) : Instr := .ld 1 (b j) z .weak .cta

/-- A round of the fragment program of `mR`: the stores of the words `a 0`, ..., `a (p - 1)`, the
barrier `wsync md`, the loads of the words `b 0`, ..., `b (q - 1)`, and the barrier again. -/
def mblk (md z p q : ℕ) (a b : ℕ → ℕ) : List Instr :=
  (List.range p).map (mst z a) ++ (wsync md ++ ((List.range q).map (mld z b) ++ wsync md))

/-- **The fragment program of `mR z n k p q wa ra`** with the barrier `wsync md` and `B` bytes: `n`
threads of one CTA, the thread `i` the rounds `mblk md z p q (wa r i) (ra r i)` for `r < k`, the
bytes all `0` at the start. -/
def mQ (md z n k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) : Litmus :=
  { threads := (List.range n).map fun i =>
      (List.range k).flatMap fun r => mblk md z p q (wa r i) (ra r i),
    pos := fun t => (0, 0, 0, t), init := fun _ => 0, bytes := B }

/-- A round of `mQ` has `p + q + 2 * s` instructions, `s` the length of the barrier. -/
theorem mblk_len (md z p q : ℕ) (a b : ℕ → ℕ) :
    (mblk md z p q a b).length = p + q + 2 * (wsync md).length := by
  simp only [mblk, List.length_append, List.length_map, List.length_range]
  omega

/-- The thread `a < n` of `mQ md z n k p q wa ra B` runs its rounds. -/
theorem minstrs {md z n k p q a : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} (ha : a < n) :
    (mQ md z n k p q wa ra B).instrs a =
      (List.range k).flatMap fun r => mblk md z p q (wa r a) (ra r a) := by
  simp [Litmus.instrs, mQ, List.getD_eq_getElem?_getD, List.getElem?_range ha]

/-- `mQ md z n k p q wa ra B` has `n` threads. -/
theorem mthreads (md z n k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) :
    (mQ md z n k p q wa ra B).threads.length = n := by
  simp [mQ]

/-- Each thread of `mQ md z n k p q wa ra B` has `k` rounds of `p + q + 2 * s` instructions. -/
theorem mlen (md z n k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) :
    ∀ a < n, ((mQ md z n k p q wa ra B).instrs a).length = k * (p + q + 2 * (wsync md).length) :=
  fun a ha => by
    rw [minstrs ha, blocks_length (fun r => mblk md z p q (wa r a) (ra r a))
      (fun r => mblk_len md z p q _ _) k]

/-- The position `j` of the thread `a < n` of `mQ md z n k p q wa ra B`. -/
def mpos (md z n k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B a j : ℕ) (ha : a < n)
    (hj : j ≤ k * (p + q + 2 * (wsync md).length)) : InstrPos (mQ md z n k p q wa ra B) :=
  ⟨(a, j), show a < _ ∧ j ≤ _ by rw [mthreads, mlen md z n k p q wa ra B a ha]; exact ⟨ha, hj⟩⟩

/-- The instruction `r * S + o` of the thread `a < n` of `mQ md z n k p q wa ra B` is the
instruction `o` of its round `r` (`S` the length of a round). -/
theorem mget {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B a r o : ℕ} (ha : a < n) (hr : r < k)
    (ho : o < p + q + 2 * (wsync md).length) :
    ((mQ md z n k p q wa ra B).instrs a)[r * (p + q + 2 * (wsync md).length) + o]? =
      (mblk md z p q (wa r a) (ra r a))[o]? := by
  rw [minstrs ha]
  have := blocks_get (fun r => mblk md z p q (wa r a) (ra r a)) (fun r => mblk_len md z p q _ _) []
    hr ho
  rwa [List.append_nil] at this

/-- An instruction of the thread `a` of `mQ md z n k p q wa ra B` is the instruction `o` of a round
`r`. -/
theorem msplit {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    (x : InstrPos (mQ md z n k p q wa ra B)) {i : Instr}
    (h : ((mQ md z n k p q wa ra B).instrs x.1.1)[x.1.2]? = some i) :
    ∃ r o, x.1.1 < n ∧ r < k ∧ o < p + q + 2 * (wsync md).length ∧
      x.1.2 = r * (p + q + 2 * (wsync md).length) + o ∧
        (mblk md z p q (wa r x.1.1) (ra r x.1.1))[o]? = some i := by
  have ha : x.1.1 < n := lt_of_lt_of_eq x.2.1 (mthreads md z n k p q wa ra B)
  have hj : x.1.2 < k * (p + q + 2 * (wsync md).length) := by
    by_contra hc
    rw [List.getElem?_eq_none (by rw [mlen md z n k p q wa ra B _ ha]; omega)] at h
    cases h
  have hS : 0 < p + q + 2 * (wsync md).length := Nat.pos_of_ne_zero fun h0 => by
    rw [h0, Nat.mul_zero] at hj
    omega
  have hq := (Nat.div_lt_iff_lt_mul hS).2 hj
  have ho := Nat.mod_lt x.1.2 hS
  have he : x.1.2 = x.1.2 / (p + q + 2 * (wsync md).length) * (p + q + 2 * (wsync md).length) +
      x.1.2 % (p + q + 2 * (wsync md).length) := (Nat.div_add_mod' _ _).symm
  refine ⟨_, _, ha, hq, ho, he, ?_⟩
  rw [← mget ha hq ho, ← he]
  exact h

/-! ## The instructions of a round -/

/-- The store of the word `d < p` of a round is at the offset `d`. -/
theorem mblk_st_at {md z p q d : ℕ} {a b : ℕ → ℕ} (hd : d < p) :
    (mblk md z p q a b)[d]? = some (mst z a d) := by
  rw [mblk, List.getElem?_append_left (by simpa using hd)]
  simp [hd]

/-- The first barrier of a round is at the offsets `p` to `p + s - 1`. -/
theorem mblk_bar1 {md z p q d : ℕ} {a b : ℕ → ℕ} (hd : d < (wsync md).length) :
    (mblk md z p q a b)[p + d]? = (wsync md)[d]? := by
  rw [mblk, List.getElem?_append_right (by simp), List.length_map, List.length_range,
    Nat.add_sub_cancel_left, List.getElem?_append_left hd]

/-- The load of the word `d < q` of a round is at the offset `p + s + d`. -/
theorem mblk_ld_at {md z p q d : ℕ} {a b : ℕ → ℕ} (hd : d < q) :
    (mblk md z p q a b)[p + (wsync md).length + d]? = some (mld z b d) := by
  rw [mblk, List.getElem?_append_right (by simp only [List.length_map, List.length_range]; omega),
    List.length_map, List.length_range,
    Nat.add_assoc, Nat.add_sub_cancel_left, List.getElem?_append_right (by omega),
    Nat.add_sub_cancel_left, List.getElem?_append_left (by simpa using hd)]
  simp [hd]

/-- The second barrier of a round is at the offsets `p + s + q` to `p + s + q + s - 1`. -/
theorem mblk_bar2 {md z p q d : ℕ} {a b : ℕ → ℕ} (hd : d < (wsync md).length) :
    (mblk md z p q a b)[p + (wsync md).length + q + d]? = (wsync md)[d]? := by
  rw [mblk, List.getElem?_append_right (by simp; omega), List.length_map, List.length_range,
    show p + (wsync md).length + q + d - p = (wsync md).length + (q + d) by omega,
    List.getElem?_append_right (by omega), Nat.add_sub_cancel_left,
    List.getElem?_append_right (by simp), List.length_map, List.length_range,
    Nat.add_sub_cancel_left]

/-- The barrier has no load. -/
theorem wsync_ld {md d reg c sz : ℕ} {sm : PTX.Sem} {sc : PTX.Scope}
    (h : (wsync md)[d]? = some (.ld reg c sz sm sc)) : False := by
  have := List.mem_of_getElem? h
  rcases md with _ | _ | md <;> simp [wsync] at this

/-- The barrier has no store. -/
theorem wsync_st {md d c sz : ℕ} {src : Src} {sm : PTX.Sem} {sc : PTX.Scope}
    (h : (wsync md)[d]? = some (.st c sz src sm sc)) : False := by
  have := List.mem_of_getElem? h
  rcases md with _ | _ | md <;> simp [wsync] at this

/-- **The loads of a round `mblk md z p q a b`** are at the offsets `p + s + d`, `d < q`, of the
words at `b d` (every `md`, `z`, `p`, `q`, `a` and `b`). -/
theorem mblk_ld {md z p q o reg c sz : ℕ} {a b : ℕ → ℕ} {sm : PTX.Sem} {sc : PTX.Scope}
    (h : (mblk md z p q a b)[o]? = some (.ld reg c sz sm sc)) :
    ∃ d, d < q ∧ o = p + (wsync md).length + d ∧ c = b d ∧ sz = z := by
  unfold mblk at h
  rcases Nat.lt_or_ge o p with h1 | h1
  · rw [List.getElem?_append_left (by simpa using h1)] at h
    simp [h1, mst] at h
  rw [List.getElem?_append_right (by simpa using h1), List.length_map, List.length_range] at h
  rcases Nat.lt_or_ge (o - p) (wsync md).length with h2 | h2
  · rw [List.getElem?_append_left h2] at h
    exact (wsync_ld h).elim
  rw [List.getElem?_append_right h2] at h
  rcases Nat.lt_or_ge (o - p - (wsync md).length) q with h3 | h3
  · rw [List.getElem?_append_left (by simpa using h3)] at h
    simp only [List.getElem?_map, List.getElem?_range h3, Option.map_some, mld,
      Option.some.injEq, Instr.ld.injEq] at h
    obtain ⟨-, h4, h5, -⟩ := h
    exact ⟨_, h3, by omega, h4.symm, h5.symm⟩
  · rw [List.getElem?_append_right (by simpa using h3), List.length_map, List.length_range] at h
    exact (wsync_ld h).elim

/-- **The stores of a round `mblk md z p q a b`** are at the offsets `d < p`, of the words at `a d`
(every `md`, `z`, `p`, `q`, `a` and `b`). -/
theorem mblk_st {md z p q o c sz : ℕ} {a b : ℕ → ℕ} {src : Src} {sm : PTX.Sem} {sc : PTX.Scope}
    (h : (mblk md z p q a b)[o]? = some (.st c sz src sm sc)) :
    o < p ∧ c = a o ∧ sz = z := by
  unfold mblk at h
  rcases Nat.lt_or_ge o p with h1 | h1
  · rw [List.getElem?_append_left (by simpa using h1)] at h
    simp only [List.getElem?_map, List.getElem?_range h1, Option.map_some, mst,
      Option.some.injEq, Instr.st.injEq] at h
    obtain ⟨h4, h5, -⟩ := h
    exact ⟨h1, h4.symm, h5.symm⟩
  rw [List.getElem?_append_right (by simpa using h1), List.length_map, List.length_range] at h
  rcases Nat.lt_or_ge (o - p) (wsync md).length with h2 | h2
  · rw [List.getElem?_append_left h2] at h
    exact (wsync_st h).elim
  rw [List.getElem?_append_right h2] at h
  rcases Nat.lt_or_ge (o - p - (wsync md).length) q with h3 | h3
  · rw [List.getElem?_append_left (by simpa using h3)] at h
    simp [h3, mld] at h
  · rw [List.getElem?_append_right (by simpa using h3), List.length_map, List.length_range] at h
    exact (wsync_st h).elim

/-! ## The embedding -/

/-- A number below `z * p` makes `z` positive. -/
theorem mz_pos {z p t : ℕ} (h : t < z * p) : 0 < z :=
  Nat.pos_of_ne_zero fun h0 => by
    rw [h0, Nat.zero_mul] at h
    exact Nat.not_lt_zero _ h

/-- The writes of a worker in a round of `mR z n k p q wa ra` are below `z * p`. -/
theorem mwr_lt {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {r i : ℕ}
    (j : Fin ((mR z n k p q wa ra).writes r i).length) : (j : ℕ) < z * p := by
  simpa [mR] using j.isLt

/-- The reads of a worker in a round of `mR z n k p q wa ra` are below `z * q`. -/
theorem mrd_lt {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {r i : ℕ}
    (j : Fin ((mR z n k p q wa ra).reads r i).length) : (j : ℕ) < z * q := by
  simpa [mR] using j.isLt

/-- The write `t` of the worker `i` in the round `r` of `mR z n k p q wa ra`. -/
def mwrE {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (r : Fin k) (i : Fin n) (t : ℕ) (ht : t < z * p) :
    (mR z n k p q wa ra).Ev :=
  ⟨r, i, .inl ⟨t, by simpa [mR] using ht⟩⟩

/-- The read `t` of the worker `i` in the round `r` of `mR z n k p q wa ra`. -/
def mrdE {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (r : Fin k) (i : Fin n) (t : ℕ) (ht : t < z * q) :
    (mR z n k p q wa ra).Ev :=
  ⟨r, i, .inr (.inr (.inr (.inl ⟨t, by simpa [mR] using ht⟩)))⟩

/-- The write `t` writes the byte `t % z` of the word at `wa r i (t / z)`. -/
theorem wloc_mwrE {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (r : Fin k) (i : Fin n) (t : ℕ)
    (ht : t < z * p) :
    (mR z n k p q wa ra).wloc (mwrE r i t ht) = some (wa r i (t / z) + t % z) := by
  simp [Rounds.wloc, mwrE, mR]

/-- The read `t` reads the byte `t % z` of the word at `ra r i (t / z)`. -/
theorem rloc_mrdE {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (r : Fin k) (i : Fin n) (t : ℕ)
    (ht : t < z * q) :
    (mR z n k p q wa ra).rloc (mrdE r i t ht) = some (ra r i (t / z) + t % z) := by
  simp [Rounds.rloc, mrdE, mR]

/-- **The offset in a round of `mQ` of the instruction an event of `mR z n k p q wa ra` goes to**,
`s` the length of the barrier: the write `t` to the store of its word, `t / z`; the first
barrier's arrival to `p` (its arrive, or its release fence) and its wait to `p + s - 1` (its wait,
or its acquire fence); the read `t` to the load of its word, `p + s + t / z`; the second
barrier's arrival and wait to `p + s + q` and `p + s + q + s - 1`. -/
def moff {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (s : ℕ) : (mR z n k p q wa ra).Ev → ℕ
  | ⟨_, _, .inl j⟩ => (j : ℕ) / z
  | ⟨_, _, .inr (.inl _)⟩ => p
  | ⟨_, _, .inr (.inr (.inl _))⟩ => p + s - 1
  | ⟨_, _, .inr (.inr (.inr (.inl j)))⟩ => p + s + (j : ℕ) / z
  | ⟨_, _, .inr (.inr (.inr (.inr (.inl _))))⟩ => p + s + q
  | ⟨_, _, .inr (.inr (.inr (.inr (.inr _))))⟩ => p + s + q + s - 1

/-- The offset of each phase (every `s` and event). -/
theorem moff_ph {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (s : ℕ) (x : (mR z n k p q wa ra).Ev) :
    ((mR z n k p q wa ra).phase x = 0 ∧ moff s x = (mR z n k p q wa ra).idx x / z ∧
        moff s x < p) ∨
      ((mR z n k p q wa ra).phase x = 1 ∧ moff s x = p) ∨
      ((mR z n k p q wa ra).phase x = 2 ∧ moff s x = p + s - 1) ∨
      ((mR z n k p q wa ra).phase x = 3 ∧ moff s x = p + s + (mR z n k p q wa ra).idx x / z ∧
        p + s ≤ moff s x ∧ moff s x < p + s + q) ∨
      ((mR z n k p q wa ra).phase x = 4 ∧ moff s x = p + s + q) ∨
      ((mR z n k p q wa ra).phase x = 5 ∧ moff s x = p + s + q + s - 1) := by
  rcases x with ⟨r, i, j | u | u | j | u | u⟩
  · exact .inl ⟨rfl, rfl, Nat.div_lt_of_lt_mul (mwr_lt j)⟩
  · exact .inr (.inl ⟨rfl, rfl⟩)
  · exact .inr (.inr (.inl ⟨rfl, rfl⟩))
  · exact .inr (.inr (.inr (.inl ⟨rfl, rfl, Nat.le_add_right _ _,
      Nat.add_lt_add_left (Nat.div_lt_of_lt_mul (mrd_lt j)) _⟩)))
  · exact .inr (.inr (.inr (.inr (.inl ⟨rfl, rfl⟩))))
  · exact .inr (.inr (.inr (.inr (.inr ⟨rfl, rfl⟩))))

/-- The offsets are at most the length of a round. -/
theorem moff_le {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (s : ℕ) (x : (mR z n k p q wa ra).Ev) :
    moff s x ≤ p + q + 2 * s := by
  have := moff_ph s x
  omega

/-- **The position of an event of `mR z n k p q wa ra` in `mQ md z n k p q wa ra B`**: the event `x`
of the worker `i` in the round `r` at the instruction `moff s x` of the round `r` of the thread
`i`. -/
def mp (md z n k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) (x : (mR z n k p q wa ra).Ev) :
    InstrPos (mQ md z n k p q wa ra B) :=
  mpos md z n k p q wa ra B x.2.1 ((x.1 : ℕ) * (p + q + 2 * (wsync md).length) +
      moff (wsync md).length x) x.2.1.isLt (by
    have h1 : ((x.1 : ℕ) + 1) * (p + q + 2 * (wsync md).length) ≤
        k * (p + q + 2 * (wsync md).length) := Nat.mul_le_mul_right _ x.1.isLt
    have h2 := moff_le (wsync md).length x
    rw [add_mul, one_mul] at h1
    omega)

/-! ## Round programs whose counts and word size depend on the round and the worker (B301)

`vR z n k p q wa ra` is `mR` with the word size `z r i` and the counts `p r i` and `q r i` of the
worker `i` in the round `r`, and `vQ` its fragment program, whose rounds and threads may be of
different lengths. At constant `z`, `p` and `q` they are `mR` and `mQ` (by definition), and the
`m` theorems of the embedding, the barriers, the premises, the round value and the races are the
`v` theorems there. -/

/-- The blocks before the block `r + 1` are those before `r` and the block `r` (every `g`). -/
theorem bl_succ {α : Type} (g : ℕ → List α) (r : ℕ) :
    (List.range (r + 1)).flatMap g = (List.range r).flatMap g ++ g r := by
  rw [List.range_succ, List.flatMap_append, List.flatMap_singleton]

/-- The start of a block grows with its index (every `g`). -/
theorem bl_le {α : Type} (g : ℕ → List α) {r r' : ℕ} (h : r ≤ r') :
    ((List.range r).flatMap g).length ≤ ((List.range r').flatMap g).length := by
  obtain ⟨d, rfl⟩ := Nat.exists_eq_add_of_le h
  clear h
  induction d with
  | zero => exact le_rfl
  | succ d ih =>
    rw [← Nat.add_assoc, bl_succ, List.length_append]
    exact le_trans ih (Nat.le_add_right _ _)

/-- A block ends before the start of every later block (every `g`). -/
theorem bl_lt {α : Type} (g : ℕ → List α) {r r' : ℕ} (h : r < r') :
    ((List.range r).flatMap g).length + (g r).length ≤ ((List.range r').flatMap g).length := by
  have := bl_le g (show r + 1 ≤ r' from h)
  rwa [bl_succ, List.length_append] at this

/-- The element `o` of the block `r < K` (every `g`). -/
theorem bl_get {α : Type} (g : ℕ → List α) {K r o : ℕ} (hr : r < K) (ho : o < (g r).length) :
    ((List.range K).flatMap g)[((List.range r).flatMap g).length + o]? = (g r)[o]? := by
  induction K with
  | zero => exact absurd hr (Nat.not_lt_zero _)
  | succ K ih =>
    rw [bl_succ]
    rcases Nat.lt_or_ge r K with h | h
    · rw [List.getElem?_append_left (by have := bl_lt g h; omega)]
      exact ih h
    · have e : r = K := by omega
      cases e
      rw [List.getElem?_append_right (Nat.le_add_right _ _), Nat.add_sub_cancel_left]

/-- Every position of the blocks below `K` is in a block (every `g`). -/
theorem bl_split {α : Type} (g : ℕ → List α) {K j : ℕ}
    (hj : j < ((List.range K).flatMap g).length) :
    ∃ r o, r < K ∧ o < (g r).length ∧ j = ((List.range r).flatMap g).length + o := by
  induction K with
  | zero => simp at hj
  | succ K ih =>
    rw [bl_succ, List.length_append] at hj
    rcases Nat.lt_or_ge j ((List.range K).flatMap g).length with h | h
    · obtain ⟨r, o, h1, h2, h3⟩ := ih h
      exact ⟨r, o, by omega, h2, h3⟩
    · exact ⟨K, j - ((List.range K).flatMap g).length, Nat.lt_succ_self K, by omega, by omega⟩

/-- The block and the offset of a position are unique (every `g`). -/
theorem bl_inj {α : Type} (g : ℕ → List α) {r r' o o' : ℕ} (ho : o < (g r).length)
    (ho' : o' < (g r').length)
    (h : ((List.range r).flatMap g).length + o = ((List.range r').flatMap g).length + o') :
    r = r' ∧ o = o' := by
  rcases lt_trichotomy r r' with hr | rfl | hr
  · have := bl_lt g hr
    omega
  · exact ⟨rfl, by omega⟩
  · have := bl_lt g hr
    omega

/-- The first `c` elements of the block `r < K` after the blocks before it (every `g`). -/
theorem bl_take {α : Type} (g : ℕ → List α) {K r c : ℕ} (hr : r < K) (hc : c ≤ (g r).length) :
    ((List.range K).flatMap g).take (((List.range r).flatMap g).length + c) =
      (List.range r).flatMap g ++ (g r).take c := by
  induction K with
  | zero => exact absurd hr (Nat.not_lt_zero _)
  | succ K ih =>
    rw [bl_succ]
    rcases Nat.lt_or_ge r K with h | h
    · rw [List.take_append_of_le_length (by have := bl_lt g h; omega)]
      exact ih h
    · have e : r = K := by omega
      cases e
      rw [List.take_append, List.take_of_length_le (by omega), Nat.add_sub_cancel_left]

/-- **A round program of `p r i` written and `q r i` read words of `z r i` bytes of the worker `i`
in the round `r`** at `n` workers, `k` rounds and the word addresses `wa` and `ra`: `mR` with the
word size and the counts of each round and worker (`mR z n k p q wa ra` at constant `z`, `p` and
`q`); its write `t < z r i * p r i` of the worker `i` in the round `r` is of the byte
`wa r i (t / z r i) + t % z r i`, its read `t < z r i * q r i` of
`ra r i (t / z r i) + t % z r i`. -/
def vR (z : ℕ → ℕ → ℕ) (n k : ℕ) (p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) : Rounds ℕ where
  workers := n
  rounds := k
  writes r i := (List.range (z r i * p r i)).map fun t => wa r i (t / z r i) + t % z r i
  reads r i := (List.range (z r i * q r i)).map fun t => ra r i (t / z r i) + t % z r i

/-- The round `r` of the thread `a` of `vQ`: `mblk` at the word size, the counts and the addresses
of the worker `a` in the round `r`. -/
def vb (md : ℕ) (z p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (a r : ℕ) : List Instr :=
  mblk md (z r a) (p r a) (q r a) (wa r a) (ra r a)

/-- **The fragment program of `vR z n k p q wa ra`** with the barrier `wsync md` and `B` bytes: `n`
threads of one CTA, the thread `i` the rounds `vb md z p q wa ra i r` for `r < k`, the bytes all
`0` at the start (`mQ md z n k p q wa ra B` at constant `z`, `p` and `q`). -/
def vQ (md : ℕ) (z : ℕ → ℕ → ℕ) (n k : ℕ) (p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) :
    Litmus :=
  { threads := (List.range n).map fun i => (List.range k).flatMap (vb md z p q wa ra i),
    pos := fun t => (0, 0, 0, t), init := fun _ => 0, bytes := B }

/-- The start in the thread `a` of `vQ` of its round `r`: the length of its rounds before `r`. -/
def vst (md : ℕ) (z p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (a r : ℕ) : ℕ :=
  ((List.range r).flatMap (vb md z p q wa ra a)).length

/-- The thread `a < n` of `vQ md z n k p q wa ra B` runs its rounds. -/
theorem vinstrs {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B a : ℕ} (ha : a < n) :
    (vQ md z n k p q wa ra B).instrs a = (List.range k).flatMap (vb md z p q wa ra a) := by
  simp [Litmus.instrs, vQ, List.getD_eq_getElem?_getD, List.getElem?_range ha]

/-- `vQ md z n k p q wa ra B` has `n` threads. -/
theorem vthreads (md : ℕ) (z : ℕ → ℕ → ℕ) (n k : ℕ) (p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ)
    (B : ℕ) : (vQ md z n k p q wa ra B).threads.length = n := by
  simp [vQ]

/-- The round `r` of the thread `a` of `vQ` has `p r a + q r a + 2 * s` instructions. -/
theorem vb_len (md : ℕ) (z p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (a r : ℕ) :
    (vb md z p q wa ra a r).length = p r a + q r a + 2 * (wsync md).length :=
  mblk_len md _ _ _ _ _

/-- The thread `a < n` of `vQ md z n k p q wa ra B` has `vst md z p q wa ra a k` instructions. -/
theorem vlen {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B a : ℕ} (ha : a < n) :
    ((vQ md z n k p q wa ra B).instrs a).length = vst md z p q wa ra a k := by
  rw [vinstrs ha]
  rfl

/-- The position `j` of the thread `a < n` of `vQ md z n k p q wa ra B`. -/
def vpos (md : ℕ) (z : ℕ → ℕ → ℕ) (n k : ℕ) (p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ)
    (B a j : ℕ) (ha : a < n) (hj : j ≤ vst md z p q wa ra a k) :
    InstrPos (vQ md z n k p q wa ra B) :=
  ⟨(a, j), show a < _ ∧ j ≤ _ by rw [vthreads, vlen ha]; exact ⟨ha, hj⟩⟩

/-- The instruction `vst md z p q wa ra a r + o` of the thread `a < n` of `vQ md z n k p q wa ra B`
is the instruction `o` of its round `r < k`. -/
theorem vget {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B a r o : ℕ} (ha : a < n) (hr : r < k) (ho : o < p r a + q r a + 2 * (wsync md).length) :
    ((vQ md z n k p q wa ra B).instrs a)[vst md z p q wa ra a r + o]? =
      (mblk md (z r a) (p r a) (q r a) (wa r a) (ra r a))[o]? := by
  rw [vinstrs ha]
  exact bl_get (vb md z p q wa ra a) hr (by rwa [vb_len])

/-- An instruction of the thread `a` of `vQ md z n k p q wa ra B` is the instruction `o` of a
round `r`. -/
theorem vsplit {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B : ℕ} (x : InstrPos (vQ md z n k p q wa ra B)) {i : Instr}
    (h : ((vQ md z n k p q wa ra B).instrs x.1.1)[x.1.2]? = some i) :
    ∃ r o, x.1.1 < n ∧ r < k ∧ o < p r x.1.1 + q r x.1.1 + 2 * (wsync md).length ∧
      x.1.2 = vst md z p q wa ra x.1.1 r + o ∧
        (mblk md (z r x.1.1) (p r x.1.1) (q r x.1.1) (wa r x.1.1) (ra r x.1.1))[o]? = some i := by
  have ha : x.1.1 < n := lt_of_lt_of_eq x.2.1 (vthreads md z n k p q wa ra B)
  have hj : x.1.2 < vst md z p q wa ra x.1.1 k := by
    by_contra hc
    rw [List.getElem?_eq_none (by rw [vlen ha]; omega)] at h
    cases h
  obtain ⟨r, o, hr, ho, he⟩ := bl_split (vb md z p q wa ra x.1.1) hj
  change x.1.2 = vst md z p q wa ra x.1.1 r + o at he
  rw [vb_len] at ho
  refine ⟨r, o, ha, hr, ho, he, ?_⟩
  rw [← vget ha hr ho, ← he]
  exact h

/-- The round `r < k` of the thread `a` of `vQ` ends before the start of its round `k`. -/
theorem vst_lt (md : ℕ) (z p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) {a r k : ℕ} (hr : r < k) :
    vst md z p q wa ra a r + (p r a + q r a + 2 * (wsync md).length) ≤ vst md z p q wa ra a k := by
  have := bl_lt (vb md z p q wa ra a) hr
  rw [vb_len] at this
  exact this

/-- At constant `z`, `p` and `q` the round `r` starts at `r * (p + q + 2 * s)`. -/
theorem vst_const (md z p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (a r : ℕ) :
    vst md (fun _ _ => z) (fun _ _ => p) (fun _ _ => q) wa ra a r =
      r * (p + q + 2 * (wsync md).length) :=
  blocks_length (vb md (fun _ _ => z) (fun _ _ => p) (fun _ _ => q) wa ra a)
    (fun _ => mblk_len md z p q _ _) r

/-- The writes of the worker `i` in the round `r` of `vR z n k p q wa ra` are below
`z r i * p r i`. -/
theorem vwr_lt {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {r i : ℕ}
    (j : Fin ((vR z n k p q wa ra).writes r i).length) : (j : ℕ) < z r i * p r i := by
  simpa [vR] using j.isLt

/-- The reads of the worker `i` in the round `r` of `vR z n k p q wa ra` are below
`z r i * q r i`. -/
theorem vrd_lt {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {r i : ℕ}
    (j : Fin ((vR z n k p q wa ra).reads r i).length) : (j : ℕ) < z r i * q r i := by
  simpa [vR] using j.isLt

/-- The write `t` of the worker `i` in the round `r` of `vR z n k p q wa ra`. -/
def vwrE {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (r : Fin k)
    (i : Fin n) (t : ℕ) (ht : t < z r i * p r i) : (vR z n k p q wa ra).Ev :=
  ⟨r, i, .inl ⟨t, by simpa [vR] using ht⟩⟩

/-- The read `t` of the worker `i` in the round `r` of `vR z n k p q wa ra`. -/
def vrdE {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (r : Fin k)
    (i : Fin n) (t : ℕ) (ht : t < z r i * q r i) : (vR z n k p q wa ra).Ev :=
  ⟨r, i, .inr (.inr (.inr (.inl ⟨t, by simpa [vR] using ht⟩)))⟩

/-- The write `t` writes the byte `t % z r i` of the word at `wa r i (t / z r i)`. -/
theorem wloc_vwrE {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    (r : Fin k) (i : Fin n) (t : ℕ) (ht : t < z r i * p r i) :
    (vR z n k p q wa ra).wloc (vwrE r i t ht) = some (wa r i (t / z r i) + t % z r i) := by
  simp [Rounds.wloc, vwrE, vR]

/-- The read `t` reads the byte `t % z r i` of the word at `ra r i (t / z r i)`. -/
theorem rloc_vrdE {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    (r : Fin k) (i : Fin n) (t : ℕ) (ht : t < z r i * q r i) :
    (vR z n k p q wa ra).rloc (vrdE r i t ht) = some (ra r i (t / z r i) + t % z r i) := by
  simp [Rounds.rloc, vrdE, vR]

/-- **The offset in its round of `vQ` of the instruction an event of `vR z n k p q wa ra` goes
to**, `moff` at the word size and the counts of the event's round `r` and worker `i`: the write
`t` to `t / z r i`; the first barrier to `p r i` and `p r i + s - 1`; the read `t` to
`p r i + s + t / z r i`; the second barrier to `p r i + s + q r i` and
`p r i + s + q r i + s - 1`. -/
def voff {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (s : ℕ) :
    (vR z n k p q wa ra).Ev → ℕ
  | ⟨r, i, .inl j⟩ => (j : ℕ) / z r i
  | ⟨r, i, .inr (.inl _)⟩ => p r i
  | ⟨r, i, .inr (.inr (.inl _))⟩ => p r i + s - 1
  | ⟨r, i, .inr (.inr (.inr (.inl j)))⟩ => p r i + s + (j : ℕ) / z r i
  | ⟨r, i, .inr (.inr (.inr (.inr (.inl _))))⟩ => p r i + s + q r i
  | ⟨r, i, .inr (.inr (.inr (.inr (.inr _))))⟩ => p r i + s + q r i + s - 1

/-- The offset of each phase (every `s` and event). -/
theorem voff_ph {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (s : ℕ)
    (r : Fin k) (i : Fin n) (u : (vR z n k p q wa ra).Steps r i) :
    ((vR z n k p q wa ra).phase ⟨r, i, u⟩ = 0 ∧
        voff s (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) =
          (vR z n k p q wa ra).idx ⟨r, i, u⟩ / z r i ∧
        voff s (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) < p r i) ∨
      ((vR z n k p q wa ra).phase ⟨r, i, u⟩ = 1 ∧
        voff s (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) = p r i) ∨
      ((vR z n k p q wa ra).phase ⟨r, i, u⟩ = 2 ∧
        voff s (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) = p r i + s - 1) ∨
      ((vR z n k p q wa ra).phase ⟨r, i, u⟩ = 3 ∧
        voff s (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) =
          p r i + s + (vR z n k p q wa ra).idx ⟨r, i, u⟩ / z r i ∧
        p r i + s ≤ voff s (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) ∧
        voff s (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) < p r i + s + q r i) ∨
      ((vR z n k p q wa ra).phase ⟨r, i, u⟩ = 4 ∧
        voff s (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) = p r i + s + q r i) ∨
      ((vR z n k p q wa ra).phase ⟨r, i, u⟩ = 5 ∧
        voff s (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) = p r i + s + q r i + s - 1) := by
  rcases u with j | u | u | j | u | u
  · exact .inl ⟨rfl, rfl, Nat.div_lt_of_lt_mul (vwr_lt j)⟩
  · exact .inr (.inl ⟨rfl, rfl⟩)
  · exact .inr (.inr (.inl ⟨rfl, rfl⟩))
  · exact .inr (.inr (.inr (.inl ⟨rfl, rfl, Nat.le_add_right _ _,
      Nat.add_lt_add_left (Nat.div_lt_of_lt_mul (vrd_lt j)) _⟩)))
  · exact .inr (.inr (.inr (.inr (.inl ⟨rfl, rfl⟩))))
  · exact .inr (.inr (.inr (.inr (.inr ⟨rfl, rfl⟩))))

/-- The offsets are at most the length of their round. -/
theorem voff_le {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} (s : ℕ)
    (r : Fin k) (i : Fin n) (u : (vR z n k p q wa ra).Steps r i) :
    voff s (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) ≤ p r i + q r i + 2 * s := by
  have := voff_ph s r i u
  omega

/-- The offsets are below the length of their round when the barrier has an instruction. -/
theorem voff_lt {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {s : ℕ}
    (hs : 1 ≤ s) (r : Fin k) (i : Fin n) (u : (vR z n k p q wa ra).Steps r i) :
    voff s (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) < p r i + q r i + 2 * s := by
  have := voff_ph s r i u
  omega

/-- **The position of an event of `vR z n k p q wa ra` in `vQ md z n k p q wa ra B`**: the event
`x` of the worker `i` in the round `r` at the instruction `voff s x` of the round `r` of the
thread `i`. -/
def vp (md : ℕ) (z : ℕ → ℕ → ℕ) (n k : ℕ) (p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ)
    (x : (vR z n k p q wa ra).Ev) : InstrPos (vQ md z n k p q wa ra B) :=
  vpos md z n k p q wa ra B x.2.1 (vst md z p q wa ra x.2.1 x.1 + voff (wsync md).length x)
    x.2.1.isLt (by
      obtain ⟨r, i, u⟩ := x
      exact le_trans (Nat.add_le_add_left (voff_le (wsync md).length r i u) _)
        (vst_lt md z p q wa ra (a := i) r.isLt))

/-- The thread of the position of an event. -/
theorem vp_fst (md : ℕ) (z : ℕ → ℕ → ℕ) (n k : ℕ) (p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ)
    (B : ℕ) (r : Fin k) (i : Fin n) (u : (vR z n k p q wa ra).Steps r i) :
    (vp md z n k p q wa ra B ⟨r, i, u⟩).1.1 = i := rfl

/-- The instruction of the position of an event. -/
theorem vp_snd (md : ℕ) (z : ℕ → ℕ → ℕ) (n k : ℕ) (p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ)
    (B : ℕ) (r : Fin k) (i : Fin n) (u : (vR z n k p q wa ra).Steps r i) :
    (vp md z n k p q wa ra B ⟨r, i, u⟩).1.2 =
      vst md z p q wa ra i r + voff (wsync md).length (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) :=
  rfl

/-- At constant `z`, `p` and `q`, `vp` is `mp`. -/
theorem vp_eq (md z n k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) :
    vp md (fun _ _ => z) n k (fun _ _ => p) (fun _ _ => q) wa ra B = mp md z n k p q wa ra B := by
  funext x
  refine Subtype.ext (Prod.ext_iff.2 ⟨rfl, ?_⟩)
  have e : voff (wsync md).length x =
      moff (z := z) (n := n) (k := k) (p := p) (q := q) (wa := wa) (ra := ra)
        (wsync md).length x := by
    obtain ⟨r, i, u⟩ := x
    rcases u with j | u | u | j | u | u <;> rfl
  exact congrArg₂ (· + ·) (vst_const md z p q wa ra x.2.1 x.1) e

/-- **Every candidate of `vQ md z n k p q wa ra B` embeds `vR z n k p q wa ra`**
(`Par.Rounds.CandEmbeds`; every word size `z`, `n`, `k`, counts `p` and `q` of each round and
worker, word addresses `wa` and `ra`, byte count `B`, `md` 1 or 2, and candidate whose labels and
program order are those of `Frag.Cands`, at the positions `pos`; B301): at
`pos.symm ∘ vp md z n k p q wa ra B`, each fiber is of one round, worker and phase; the reads and
writes of the candidate are the images of `vR z n k p q wa ra`'s, at their bytes; and two steps
of a worker in order with distinct images are in program order (`voff_ph`). -/
theorem v_embed {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B : ℕ} (hmd : md = 1 ∨ md = 2) {X : PTX.Cand} (pos : X.E ≃ InstrPos (vQ md z n k p q wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (vQ md z n k p q wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) :
    CandEmbeds (vR z n k p q wa ra) X fun x => pos.symm (vp md z n k p q wa ra B x) := by
  have hs : 2 ≤ (wsync md).length := by rcases hmd with rfl | rfl <;> decide
  refine ⟨fun x y h => ?_, fun a ℓ => ⟨?_, ?_⟩, fun a ℓ => ⟨?_, ?_⟩, fun x y hxy hlt hne => ?_⟩
  · rcases x with ⟨rx, ix, sx⟩
    rcases y with ⟨ry, iy, sy⟩
    change Fin k at rx ry
    change Fin n at ix iy
    obtain ⟨h1, h2⟩ := Prod.ext_iff.1 (congrArg Subtype.val (pos.symm.injective h))
    rw [vp_fst, vp_fst] at h1
    rw [vp_snd, vp_snd] at h2
    have e1 : ix = iy := Fin.ext h1
    cases e1
    obtain ⟨h3, h4⟩ := bl_inj (vb md z p q wa ra ix)
      (by rw [vb_len]; exact voff_lt (by omega) rx ix sx)
      (by rw [vb_len]; exact voff_lt (by omega) ry ix sy) h2
    have e2 : rx = ry := Fin.ext h3
    cases e2
    have px := voff_ph (wsync md).length rx ix sx
    have py := voff_ph (wsync md).length rx ix sy
    exact ⟨rfl, rfl, by omega⟩
  · rintro ⟨hr, hb⟩
    rw [hlab] at hr hb
    rcases lab_acc hb with ⟨reg, ad, sz, sm, sc, hi, -, h1, h2⟩ |
      ⟨ad, sz, src, sm, sc, hi, -, -, -⟩
    · obtain ⟨r, o, ha, hr', ho, he, hb'⟩ := vsplit (pos a) hi
      obtain ⟨d, hd, rfl, rfl, hsz⟩ := mblk_ld hb'
      have hel : ℓ - ra r (pos a).1.1 d < z r (pos a).1.1 := by omega
      have hz : 0 < z r (pos a).1.1 := by omega
      have h4 : (z r (pos a).1.1 * d + (ℓ - ra r (pos a).1.1 d)) / z r (pos a).1.1 = d := by
        rw [Nat.mul_add_div hz, Nat.div_eq_of_lt hel, Nat.add_zero]
      have h5 : (z r (pos a).1.1 * d + (ℓ - ra r (pos a).1.1 d)) % z r (pos a).1.1 =
          ℓ - ra r (pos a).1.1 d := by
        rw [Nat.mul_add_mod, Nat.mod_eq_of_lt hel]
      have hq : z r (pos a).1.1 * d + z r (pos a).1.1 ≤ z r (pos a).1.1 * q r (pos a).1.1 :=
        Nat.mul_succ (z r (pos a).1.1) d ▸ Nat.mul_le_mul_left (z r (pos a).1.1) hd
      refine ⟨vrdE ⟨r, hr'⟩ ⟨(pos a).1.1, ha⟩ (z r (pos a).1.1 * d + (ℓ - ra r (pos a).1.1 d))
        (by show _ < z r (pos a).1.1 * q r (pos a).1.1; omega), ?_, ?_⟩
      · rw [Equiv.symm_apply_eq]
        refine Subtype.ext (Prod.ext_iff.2 ⟨rfl, ?_⟩)
        refine (show _ = vst md z p q wa ra (pos a).1.1 r + (p r (pos a).1.1 + (wsync md).length +
          (z r (pos a).1.1 * d + (ℓ - ra r (pos a).1.1 d)) / z r (pos a).1.1) from rfl).trans ?_
        rw [h4, he]
      · rw [rloc_vrdE, Option.some.injEq]
        show ra r (pos a).1.1 ((z r (pos a).1.1 * d + (ℓ - ra r (pos a).1.1 d)) / z r (pos a).1.1) +
          (z r (pos a).1.1 * d + (ℓ - ra r (pos a).1.1 d)) % z r (pos a).1.1 = ℓ
        rw [h4, h5]
        omega
    · simp [PTX.Label.IsRead, (posLabel_st hi).1] at hr
  · rintro ⟨x, rfl, hx⟩
    rw [hlab, Equiv.apply_symm_apply]
    rcases x with ⟨r, i, j | u | u | j | u | u⟩
    · simp [Rounds.rloc] at hx
    · simp [Rounds.rloc] at hx
    · simp [Rounds.rloc] at hx
    · have hj := vrd_lt j
      have hjq : (j : ℕ) / z r i < q r i := Nat.div_lt_of_lt_mul hj
      have hjz : (j : ℕ) % z r i < z r i := Nat.mod_lt _ (mz_pos hj)
      have hl : (vR z n k p q wa ra).rloc ⟨r, i, .inr (.inr (.inr (.inl j)))⟩ =
          some (ra r i ((j : ℕ) / z r i) + (j : ℕ) % z r i) := rloc_vrdE r i j hj
      rw [hl, Option.some.injEq] at hx
      subst hx
      have hi : ((vQ md z n k p q wa ra B).instrs (i : ℕ))[vst md z p q wa ra i r +
          (p r i + (wsync md).length + (j : ℕ) / z r i)]? =
            some (.ld 1 (ra r i ((j : ℕ) / z r i)) (z r i) .weak .cta) := by
        rw [vget (show (i : ℕ) < n from i.isLt) (show (r : ℕ) < k from r.isLt) (by omega),
          mblk_ld_at (by omega)]
        rfl
      obtain ⟨hk, -, ha, hsz⟩ :=
        posLabel_ld (p := vp md z n k p q wa ra B ⟨r, i, .inr (.inr (.inr (.inl j)))⟩) hi
      exact ⟨Or.inl hk, Or.inl (Or.inl hk), by omega, by omega⟩
    · simp [Rounds.rloc] at hx
    · simp [Rounds.rloc] at hx
  · rintro ⟨hw, hb⟩
    rw [hlab] at hw hb
    rcases lab_acc hb with ⟨reg, ad, sz, sm, sc, hi, hnw, -, -⟩ |
      ⟨ad, sz, src, sm, sc, hi, -, h1, h2⟩
    · exact absurd hw hnw
    · obtain ⟨r, o, ha, hr', ho, he, hb'⟩ := vsplit (pos a) hi
      obtain ⟨hop, rfl, hsz⟩ := mblk_st hb'
      have hel : ℓ - wa r (pos a).1.1 o < z r (pos a).1.1 := by omega
      have hz : 0 < z r (pos a).1.1 := by omega
      have h4 : (z r (pos a).1.1 * o + (ℓ - wa r (pos a).1.1 o)) / z r (pos a).1.1 = o := by
        rw [Nat.mul_add_div hz, Nat.div_eq_of_lt hel, Nat.add_zero]
      have h5 : (z r (pos a).1.1 * o + (ℓ - wa r (pos a).1.1 o)) % z r (pos a).1.1 =
          ℓ - wa r (pos a).1.1 o := by
        rw [Nat.mul_add_mod, Nat.mod_eq_of_lt hel]
      have hq : z r (pos a).1.1 * o + z r (pos a).1.1 ≤ z r (pos a).1.1 * p r (pos a).1.1 :=
        Nat.mul_succ (z r (pos a).1.1) o ▸ Nat.mul_le_mul_left (z r (pos a).1.1) hop
      refine ⟨vwrE ⟨r, hr'⟩ ⟨(pos a).1.1, ha⟩ (z r (pos a).1.1 * o + (ℓ - wa r (pos a).1.1 o))
        (by show _ < z r (pos a).1.1 * p r (pos a).1.1; omega), ?_, ?_⟩
      · rw [Equiv.symm_apply_eq]
        refine Subtype.ext (Prod.ext_iff.2 ⟨rfl, ?_⟩)
        refine (show _ = vst md z p q wa ra (pos a).1.1 r +
          (z r (pos a).1.1 * o + (ℓ - wa r (pos a).1.1 o)) / z r (pos a).1.1 from rfl).trans ?_
        rw [h4, he]
      · rw [wloc_vwrE, Option.some.injEq]
        show wa r (pos a).1.1 ((z r (pos a).1.1 * o + (ℓ - wa r (pos a).1.1 o)) / z r (pos a).1.1) +
          (z r (pos a).1.1 * o + (ℓ - wa r (pos a).1.1 o)) % z r (pos a).1.1 = ℓ
        rw [h4, h5]
        omega
  · rintro ⟨x, rfl, hx⟩
    rw [hlab, Equiv.apply_symm_apply]
    rcases x with ⟨r, i, j | u | u | j | u | u⟩
    · have hj := vwr_lt j
      have hjp : (j : ℕ) / z r i < p r i := Nat.div_lt_of_lt_mul hj
      have hjz : (j : ℕ) % z r i < z r i := Nat.mod_lt _ (mz_pos hj)
      have hl : (vR z n k p q wa ra).wloc ⟨r, i, .inl j⟩ =
          some (wa r i ((j : ℕ) / z r i) + (j : ℕ) % z r i) := wloc_vwrE r i j hj
      rw [hl, Option.some.injEq] at hx
      subst hx
      have hi : ((vQ md z n k p q wa ra B).instrs (i : ℕ))[vst md z p q wa ra i r +
          (j : ℕ) / z r i]? =
            some (.st (wa r i ((j : ℕ) / z r i)) (z r i)
              (.imm ((List.range (z r i)).map fun t => (t + 1).toUInt8)) .weak .cta) := by
        rw [vget (show (i : ℕ) < n from i.isLt) (show (r : ℕ) < k from r.isLt) (by omega),
          mblk_st_at (by omega)]
        rfl
      obtain ⟨hk, -, ha, hsz⟩ := posLabel_st (p := vp md z n k p q wa ra B ⟨r, i, .inl j⟩) hi
      exact ⟨Or.inl hk, Or.inr (Or.inl hk), by omega, by omega⟩
    all_goals simp [Rounds.wloc] at hx
  · rw [hpo, Equiv.apply_symm_apply, Equiv.apply_symm_apply]
    rcases x with ⟨rx, ix, sx⟩
    rcases y with ⟨ry, iy, sy⟩
    change Fin k at rx ry
    change Fin n at ix iy
    change ix = iy at hxy
    cases hxy
    rw [vp_fst, vp_fst, vp_snd, vp_snd]
    refine ⟨rfl, ?_⟩
    have px := voff_ph (wsync md).length rx ix sx
    have py := voff_ph (wsync md).length ry ix sy
    rcases hlt with h | ⟨h, h'⟩
    · replace h : 6 * (rx : ℕ) + (vR z n k p q wa ra).phase ⟨rx, ix, sx⟩ <
          6 * (ry : ℕ) + (vR z n k p q wa ra).phase ⟨ry, ix, sy⟩ := h
      rcases Nat.lt_or_ge (rx : ℕ) ry with h1 | h1
      · have := vst_lt md z p q wa ra (a := ix) h1
        have := voff_lt (by omega : 1 ≤ (wsync md).length) rx ix sx
        omega
      · have e2 : rx = ry := Fin.ext (by omega)
        cases e2
        omega
    · replace h : 6 * (rx : ℕ) + (vR z n k p q wa ra).phase ⟨rx, ix, sx⟩ =
          6 * (ry : ℕ) + (vR z n k p q wa ra).phase ⟨ry, ix, sy⟩ := h
      have e2 : rx = ry := Fin.ext (by omega)
      cases e2
      have hdv : (vR z n k p q wa ra).idx ⟨rx, ix, sx⟩ / z rx ix ≤
          (vR z n k p q wa ra).idx ⟨rx, ix, sy⟩ / z rx ix :=
        Nat.div_le_div_right (Nat.le_of_lt h')
      have h3 : voff (wsync md).length (⟨rx, ix, sx⟩ : (vR z n k p q wa ra).Ev) ≤
          voff (wsync md).length (⟨rx, ix, sy⟩ : (vR z n k p q wa ra).Ev) := by
        omega
      rcases Nat.lt_or_eq_of_le h3 with h4 | e
      · omega
      · exact (hne (congrArg pos.symm (Subtype.ext (Prod.ext_iff.2 ⟨rfl,
          congrArg (vst md z p q wa ra ix rx + ·) e⟩)))).elim

/-- **Every candidate of `mQ md z n k p q wa ra B` embeds `mR z n k p q wa ra`**
(`Par.Rounds.CandEmbeds`; every `z`, `n`, `k`, `p`, `q`, word addresses `wa` and `ra`, byte
count `B`, `md` 1 or 2, and candidate whose labels and program order are those of `Frag.Cands`,
at the positions `pos`): at `pos.symm ∘ mp md z n k p q wa ra B`, each fiber is of one round,
worker and phase (the `z` writes or reads of a word go to its store or load); the reads and writes
of the candidate are the images of `mR z n k p q wa ra`'s, at their bytes (`mblk_ld`, `mblk_st`);
and two steps of a worker in order with distinct images are in program order (`moff_ph`).
`v_embed` at constant `z`, `p` and `q` (since round 192). -/
theorem m_embed {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2)
    {X : PTX.Cand} (pos : X.E ≃ InstrPos (mQ md z n k p q wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (mQ md z n k p q wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) :
    CandEmbeds (mR z n k p q wa ra) X fun x => pos.symm (mp md z n k p q wa ra B x) := by
  have h := v_embed (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p) (q := fun _ _ => q)
    (wa := wa) (ra := ra) (B := B) hmd pos hlab hpo
  rwa [vp_eq] at h

/-- **The events of a round program `P` as the events of the round program of its workers and
rounds with the writes `w` and the reads `rd`**, which are `P`'s at every round below `P.rounds`
and worker below `P.workers` (every `P`, `w` and `rd`; out of range they may differ): each event
at its round, worker and step, the positions of a write and a read cast along those lists. -/
def evAgree (P : Rounds ℕ) {w rd : ℕ → ℕ → List ℕ}
    (hw : ∀ r < P.rounds, ∀ i < P.workers, w r i = P.writes r i)
    (hr : ∀ r < P.rounds, ∀ i < P.workers, rd r i = P.reads r i) (x : P.Ev) :
    (Rounds.mk P.workers P.rounds w rd).Ev :=
  ⟨x.1, x.2.1, Sum.map (Fin.cast (congrArg List.length (hw _ x.1.isLt _ x.2.1.isLt)).symm)
    (Sum.map id (Sum.map id (Sum.map
      (Fin.cast (congrArg List.length (hr _ x.1.isLt _ x.2.1.isLt)).symm) id))) x.2.2⟩

/-- **A candidate that embeds a round program embeds every round program of its workers and
rounds with its writes and reads in range** (every `P`, `w`, `rd`, candidate `X` and map `f`
at which `X` embeds the round program of `P`'s workers and rounds and the writes `w` and reads
`rd`, `w` and `rd` `P`'s at every round below `P.rounds` and worker below `P.workers`; B301): `X`
embeds `P` at `f ∘ evAgree P hw hr`. Out of range neither program has an event. -/
theorem embeds_agree {P : Rounds ℕ} {w rd : ℕ → ℕ → List ℕ}
    (hw : ∀ r < P.rounds, ∀ i < P.workers, w r i = P.writes r i)
    (hr : ∀ r < P.rounds, ∀ i < P.workers, rd r i = P.reads r i) {X : PTX.Cand}
    {f : (Rounds.mk P.workers P.rounds w rd).Ev → X.E}
    (h : CandEmbeds (Rounds.mk P.workers P.rounds w rd) X f) :
    CandEmbeds P X (f ∘ evAgree P hw hr) := by
  have key : ∀ (l l' : List ℕ) (e : l = l') (j : Fin l'.length),
      l[Fin.cast (congrArg List.length e).symm j] = l'[j] := by
    rintro l _ rfl j
    rfl
  have hph : ∀ x, (Rounds.mk P.workers P.rounds w rd).phase (evAgree P hw hr x) = P.phase x := by
    rintro ⟨_, _, _ | ⟨⟩ | ⟨⟩ | _ | ⟨⟩ | ⟨⟩⟩ <;> rfl
  have hidx : ∀ x, (Rounds.mk P.workers P.rounds w rd).idx (evAgree P hw hr x) = P.idx x := by
    rintro ⟨_, _, _ | ⟨⟩ | ⟨⟩ | _ | ⟨⟩ | ⟨⟩⟩ <;> rfl
  have hwl : ∀ x, (Rounds.mk P.workers P.rounds w rd).wloc (evAgree P hw hr x) = P.wloc x := by
    rintro ⟨r, i, j | ⟨⟩ | ⟨⟩ | _ | ⟨⟩ | ⟨⟩⟩
    · exact congrArg some (key _ _ (hw _ r.isLt _ i.isLt) j)
    all_goals rfl
  have hrl : ∀ x, (Rounds.mk P.workers P.rounds w rd).rloc (evAgree P hw hr x) = P.rloc x := by
    rintro ⟨r, i, _ | ⟨⟩ | ⟨⟩ | j | ⟨⟩ | ⟨⟩⟩
    · rfl
    · rfl
    · rfl
    · exact congrArg some (key _ _ (hr _ r.isLt _ i.isLt) j)
    all_goals rfl
  have hsurj : ∀ x, ∃ y, evAgree P hw hr y = x := by
    rintro ⟨r, i, j | ⟨⟩ | ⟨⟩ | j | ⟨⟩ | ⟨⟩⟩
    · exact ⟨⟨r, i, .inl (Fin.cast (congrArg List.length (hw _ r.isLt _ i.isLt)) j)⟩, rfl⟩
    · exact ⟨⟨r, i, .inr (.inl ())⟩, rfl⟩
    · exact ⟨⟨r, i, .inr (.inr (.inl ()))⟩, rfl⟩
    · exact ⟨⟨r, i, .inr (.inr (.inr (.inl (Fin.cast (congrArg List.length
        (hr _ r.isLt _ i.isLt)) j))))⟩, rfl⟩
    · exact ⟨⟨r, i, .inr (.inr (.inr (.inr (.inl ()))))⟩, rfl⟩
    · exact ⟨⟨r, i, .inr (.inr (.inr (.inr (.inr ()))))⟩, rfl⟩
  refine ⟨fun x y hxy => ?_, fun a ℓ => ?_, fun a ℓ => ?_, fun x y hxy hl hne => ?_⟩
  · obtain ⟨h1, h2, h3⟩ := h.fiber (evAgree P hw hr x) (evAgree P hw hr y) hxy
    exact ⟨h1, h2, by rwa [hph, hph] at h3⟩
  · refine (h.rd a ℓ).trans ⟨fun ⟨x, hx, hl⟩ => ?_, fun ⟨x, hx, hl⟩ =>
      ⟨evAgree P hw hr x, hx, (hrl x).trans hl⟩⟩
    obtain ⟨y, rfl⟩ := hsurj x
    exact ⟨y, hx, (hrl y).symm.trans hl⟩
  · refine (h.wr a ℓ).trans ⟨fun ⟨x, hx, hl⟩ => ?_, fun ⟨x, hx, hl⟩ =>
      ⟨evAgree P hw hr x, hx, (hwl x).trans hl⟩⟩
    obtain ⟨y, rfl⟩ := hsurj x
    exact ⟨y, hx, (hwl y).symm.trans hl⟩
  · refine h.po (evAgree P hw hr x) (evAgree P hw hr y) hxy ?_ hne
    unfold Rounds.Lt Rounds.time at hl ⊢
    rwa [hph, hph, hidx, hidx]

/-- **Every candidate of the one-byte fragment program of a round program over `ℕ` with the same
counts at every worker and round embeds it** (B301, `Rounds.embed_of_run` at this class; every
`P : Rounds ℕ`, `p` and `q` such that `(P.writes r i).length = p` and `(P.reads r i).length = q`
at every `r < P.rounds` and `i < P.workers`, any lengths out of range, `md` 1 or 2, byte count
`B`, and candidate whose labels and program order are those of `Frag.Cands` of
`mQ md 1 P.workers P.rounds p q wa ra B` at the positions `pos`, `wa r i j` and `ra r i j` the
locations `j` of `P.writes r i` and `P.reads r i`): `m_embed` at `mR_at`, through
`embeds_agree` (since round 191 with the counts in range only; the statement with the counts at
every `r` and `i` an example at the end of the file; applied at `cP2` and `cP3`, whose counts
differ out of range, by `m_counts_lin` and `m_counts_runs`). -/
theorem m_embed_of_counts (P : Rounds ℕ) {p q : ℕ}
    (hw : ∀ r < P.rounds, ∀ i < P.workers, (P.writes r i).length = p)
    (hr : ∀ r < P.rounds, ∀ i < P.workers, (P.reads r i).length = q) {md B : ℕ}
    (hmd : md = 1 ∨ md = 2) {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (mQ md 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
      (fun r i j => (P.reads r i).getD j 0) B))
    (hlab : ∀ e, X.lab e = posLabel (mQ md 1 P.workers P.rounds p q
      (fun r i j => (P.writes r i).getD j 0) (fun r i j => (P.reads r i).getD j 0) B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) :
    ∃ f, CandEmbeds P X f :=
  ⟨_, embeds_agree (w := (mR 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
      (fun r i j => (P.reads r i).getD j 0)).writes)
    (rd := (mR 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
      (fun r i j => (P.reads r i).getD j 0)).reads)
    (fun r hr' i hi => (mR_at P (q := q)).1 (hw r hr' i hi))
    (fun r hr' i hi => (mR_at P (p := p)).2 (hr r hr' i hi)) (m_embed hmd pos hlab hpo)⟩

/-! ## The barriers -/

/-- The stores of a round are no barrier operations. -/
theorem mst_bar (z : ℕ) (a : ℕ → ℕ) (p : ℕ) :
    ∀ i ∈ (List.range p).map (mst z a), i.isBar = false := by
  simp [mst, Instr.isBar]

/-- The loads of a round are no barrier operations. -/
theorem mld_bar (z : ℕ) (b : ℕ → ℕ) (q : ℕ) :
    ∀ i ∈ (List.range q).map (mld z b), i.isBar = false := by
  simp [mld, Instr.isBar]

/-- Instructions none of which is a barrier operation have no arrive (every barrier `id`). -/
theorem nobar_arr {L : List Instr} (h : ∀ i ∈ L, i.isBar = false) (id : ℕ) :
    L.filter (· == .arrive id) = [] :=
  List.filter_eq_nil_iff.2 fun i hi => by
    have := h i hi
    clear h hi
    cases i <;> simp_all [Instr.isBar]

/-- The arrives of a round before the offset `p + d` in its first barrier are those of the
barrier's first `d` instructions (every `md`, `z`, `p`, `q`, word addresses, barrier `id` and
`d` at most the length of the barrier). -/
theorem mblk_ph1 (md z p q : ℕ) (a b : ℕ → ℕ) (id : ℕ) {c d : ℕ} (hd : d ≤ (wsync md).length)
    (hc : c = p + d) : arrivePhase (mblk md z p q a b) id c = arrivePhase (wsync md) id d := by
  subst hc
  unfold arrivePhase
  rw [mblk, List.take_append,
    List.take_of_length_le (by simp only [List.length_map, List.length_range]; omega),
    List.length_map, List.length_range, Nat.add_sub_cancel_left, List.take_append_of_le_length hd,
    List.filter_append, nobar_arr (mst_bar z a p), List.nil_append]

/-- The arrives of a round before the offset `p + s + q + d` in its second barrier are those of
the first barrier and of the second barrier's first `d` instructions (every `md`, `z`, `p`, `q`,
word addresses, barrier `id` and `d` at most the length `s` of the barrier). -/
theorem mblk_ph2 (md z p q : ℕ) (a b : ℕ → ℕ) (id : ℕ) {c d : ℕ} (hd : d ≤ (wsync md).length)
    (hc : c = p + (wsync md).length + q + d) :
    arrivePhase (mblk md z p q a b) id c =
      ((wsync md).filter (· == .arrive id)).length + arrivePhase (wsync md) id d := by
  subst hc
  unfold arrivePhase
  rw [mblk, List.take_append,
    List.take_of_length_le (by simp only [List.length_map, List.length_range]; omega),
    List.length_map, List.length_range,
    show p + (wsync md).length + q + d - p = (wsync md).length + (q + d) by omega,
    List.take_append, List.take_of_length_le (by omega), Nat.add_sub_cancel_left, List.take_append,
    List.take_of_length_le (by simp only [List.length_map, List.length_range]; omega),
    List.length_map, List.length_range, Nat.add_sub_cancel_left, List.filter_append,
    List.filter_append, List.filter_append, nobar_arr (mst_bar z a p), nobar_arr (mld_bar z b q),
    List.nil_append, List.nil_append, List.length_append]

/-- The arrives of a round are those of its two barriers (every `md`, `z`, `p`, `q`, word
addresses and barrier `id`). -/
theorem mblk_arr (md z p q : ℕ) (a b : ℕ → ℕ) (id : ℕ) :
    (mblk md z p q a b).filter (· == .arrive id) =
      (wsync md ++ wsync md).filter (· == .arrive id) := by
  simp only [mblk, List.filter_append, nobar_arr (mst_bar z a p), nobar_arr (mld_bar z b q),
    List.nil_append]

/-- Rounds of one word size and counts count the arrives alike at each offset (every word
addresses `a`, `b`, `a'` and `b'`). -/
theorem mblk_ph_eq (md z p q : ℕ) (a b a' b' : ℕ → ℕ) (id c : ℕ) :
    arrivePhase (mblk md z p q a b) id c = arrivePhase (mblk md z p q a' b') id c := by
  rw [arrivePhase_erase, arrivePhase_erase (mblk md z p q a' b')]
  congr 1
  simp only [mblk, List.map_append, List.map_map]
  rfl

/-- **The arrives of a thread of `vQ` before the offset `c` of its round `r`** (every `md`, `z`,
`n`, `k`, `p`, `q`, `wa`, `ra`, `B`, barrier `id`, thread `a < n`, round `r < k` and `c` at most
the length of the round): the `r` rounds before it, each with the arrives of its two barriers,
and the arrives of the round before `c`. -/
theorem vphase (md : ℕ) (z : ℕ → ℕ → ℕ) (n k : ℕ) (p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ)
    (B id : ℕ) {a r c : ℕ} (ha : a < n) (hr : r < k)
    (hc : c ≤ p r a + q r a + 2 * (wsync md).length) :
    arrivePhase ((vQ md z n k p q wa ra B).instrs a) id (vst md z p q wa ra a r + c) =
      r * ((wsync md ++ wsync md).filter (· == .arrive id)).length +
        arrivePhase (mblk md (z r a) (p r a) (q r a) (wa r a) (ra r a)) id c := by
  unfold arrivePhase
  rw [vinstrs ha, vst, bl_take (vb md z p q wa ra a) hr (by rwa [vb_len]), List.filter_append,
    List.length_append, List.filter_flatMap,
    blocks_length (fun b => (vb md z p q wa ra a b).filter (· == .arrive id))
      (fun b => congrArg List.length (mblk_arr md _ _ _ _ _ id)) r]
  rfl

/-- The label of an arrive of `vQ md z n k p q wa ra B` in a candidate: its kind, barrier and phase,
at the GPU, cluster and CTA `0`. -/
theorem vl_arrive {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (vQ md z n k p q wa ra B)}
    (hlab : ∀ e, X.lab e = posLabel (vQ md z n k p q wa ra B) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((vQ md z n k p q wa ra B).instrs l)[j]? = some (.arrive id)) :
    (X.lab e).kind = .barArrive ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = arrivePhase ((vQ md z n k p q wa ra B).instrs l) id j ∧
      (X.lab e).gpu = 0 ∧ (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 := by
  rw [hlab]
  subst h1 h2
  simp only [posLabel, h]
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

/-- The label of a wait of `vQ md z n k p q wa ra B` in a candidate. -/
theorem vl_wait {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (vQ md z n k p q wa ra B)}
    (hlab : ∀ e, X.lab e = posLabel (vQ md z n k p q wa ra B) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((vQ md z n k p q wa ra B).instrs l)[j]? = some (.wait id)) :
    (X.lab e).kind = .barWait ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = waitedPhase ((vQ md z n k p q wa ra B).instrs l) id j ∧
      (X.lab e).gpu = 0 ∧ (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 := by
  rw [hlab]
  subst h1 h2
  simp only [posLabel, h]
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

/-- The label of a fence of `vQ md z n k p q wa ra B` in a candidate. -/
theorem vl_fence {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B : ℕ} {X : PTX.Cand} {pos : X.E ≃ InstrPos (vQ md z n k p q wa ra B)}
    (hlab : ∀ e, X.lab e = posLabel (vQ md z n k p q wa ra B) (pos e)) {e : X.E} {l j : ℕ}
    {s : PTX.Sem} {sc : PTX.Scope} (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((vQ md z n k p q wa ra B).instrs l)[j]? = some (.fence s sc)) :
    (X.lab e).kind = .fence ∧ (X.lab e).sem = s ∧ (X.lab e).scope = sc ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 := by
  rw [hlab]
  subst h1 h2
  simp only [posLabel, h]
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

/-- The label of an arrive of `mQ md z n k p q wa ra B` in a candidate: its kind, barrier and phase,
at the GPU, cluster and CTA `0` (`vl_arrive` at constant `z`, `p` and `q`). -/
theorem ml_arrive {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    {pos : X.E ≃ InstrPos (mQ md z n k p q wa ra B)}
    (hlab : ∀ e, X.lab e = posLabel (mQ md z n k p q wa ra B) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((mQ md z n k p q wa ra B).instrs l)[j]? = some (.arrive id)) :
    (X.lab e).kind = .barArrive ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = arrivePhase ((mQ md z n k p q wa ra B).instrs l) id j ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  vl_arrive (md := md) (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p)
    (q := fun _ _ => q) (wa := wa) (ra := ra) (B := B) hlab h1 h2 h

/-- The label of a wait of `mQ md z n k p q wa ra B` in a candidate (`vl_wait` at constant `z`,
`p` and `q`). -/
theorem ml_wait {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    {pos : X.E ≃ InstrPos (mQ md z n k p q wa ra B)}
    (hlab : ∀ e, X.lab e = posLabel (mQ md z n k p q wa ra B) (pos e)) {e : X.E} {l j id : ℕ}
    (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((mQ md z n k p q wa ra B).instrs l)[j]? = some (.wait id)) :
    (X.lab e).kind = .barWait ∧ (X.lab e).bar = id ∧
      (X.lab e).phase = waitedPhase ((mQ md z n k p q wa ra B).instrs l) id j ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  vl_wait (md := md) (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p)
    (q := fun _ _ => q) (wa := wa) (ra := ra) (B := B) hlab h1 h2 h

/-- The label of a fence of `mQ md z n k p q wa ra B` in a candidate (`vl_fence` at constant `z`,
`p` and `q`). -/
theorem ml_fence {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    {pos : X.E ≃ InstrPos (mQ md z n k p q wa ra B)}
    (hlab : ∀ e, X.lab e = posLabel (mQ md z n k p q wa ra B) (pos e)) {e : X.E} {l j : ℕ}
    {s : PTX.Sem} {sc : PTX.Scope} (h1 : (pos e).1.1 = l) (h2 : (pos e).1.2 = j)
    (h : ((mQ md z n k p q wa ra B).instrs l)[j]? = some (.fence s sc)) :
    (X.lab e).kind = .fence ∧ (X.lab e).sem = s ∧ (X.lab e).scope = sc ∧ (X.lab e).gpu = 0 ∧
      (X.lab e).cluster = 0 ∧ (X.lab e).cta = 0 :=
  vl_fence (md := md) (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p)
    (q := fun _ _ => q) (wa := wa) (ra := ra) (B := B) hlab h1 h2 h

/-- The threads of `mQ md z n k p q wa ra B` count the arrives at a barrier alike at each
position. -/
theorem mphase_eq (md z n k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B a a' id j : ℕ) (ha : a < n)
    (ha' : a' < n) :
    arrivePhase ((mQ md z n k p q wa ra B).instrs a) id j =
      arrivePhase ((mQ md z n k p q wa ra B).instrs a') id j := by
  have he : ∀ l, l < n → ((mQ md z n k p q wa ra B).instrs l).map eraseAcc =
      ((mQ md z n k p q wa ra B).instrs 0).map eraseAcc := fun l hl => by
    rw [minstrs hl, minstrs (show 0 < n by omega)]
    simp only [List.map_flatMap, mblk, List.map_append, List.map_map]
    rfl
  rw [arrivePhase_erase, he a ha, ← he a' ha', ← arrivePhase_erase]

/-- **Each barrier of `vR z n k p q wa ra` goes to `Cand.BarSW` at every candidate of
`vQ 1 z n k p q wa ra B`** (B301; every word size `z`, `n`, `k`, counts `p` and `q` of each round
and worker, `wa`, `ra`, `B` and candidate with `Frag.Cands`' labels at the positions `pos`): the
image of the arrival is the arrive of the thread of its worker, the image of the wait the wait of
the waiting worker's thread, of one barrier, CTA and phase, the threads having arrived at the
barrier once in each round before (`vphase`). -/
theorem v_bar {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    {X : PTX.Cand} (pos : X.E ≃ InstrPos (vQ 1 z n k p q wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (vQ 1 z n k p q wa ra B) (pos e))
    (x y : (vR z n k p q wa ra).Ev) (h : (vR z n k p q wa ra).Bar x y) :
    X.BarSW (pos.symm (vp 1 z n k p q wa ra B x)) (pos.symm (vp 1 z n k p q wa ra B y)) := by
  rcases x with ⟨r, i, u⟩
  rcases y with ⟨r', i', u'⟩
  change Fin k at r r'
  change Fin n at i i'
  obtain ⟨hr, hx, hy⟩ := h
  change r = r' at hr
  subst r'
  have hw : (wsync 1).length = 2 := rfl
  have px := voff_ph (wsync 1).length r i u
  have py := voff_ph (wsync 1).length r i' u'
  obtain ⟨c, c', hcx, hcy, hbx, hby, hcl, hcl', hcnt⟩ : ∃ c c',
      voff (wsync 1).length (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) = c ∧
      voff (wsync 1).length (⟨r, i', u'⟩ : (vR z n k p q wa ra).Ev) = c' + 1 ∧
      (∀ d, d < (wsync 1).length →
        (mblk 1 (z r i) (p r i) (q r i) (wa r i) (ra r i))[c + d]? = (wsync 1)[d]?) ∧
      (∀ d, d < (wsync 1).length →
        (mblk 1 (z r i') (p r i') (q r i') (wa r i') (ra r i'))[c' + d]? = (wsync 1)[d]?) ∧
      c + 2 ≤ p r i + q r i + 2 * (wsync 1).length ∧
      c' + 2 ≤ p r i' + q r i' + 2 * (wsync 1).length ∧
      arrivePhase (mblk 1 (z r i) (p r i) (q r i) (wa r i) (ra r i)) 0 c =
        arrivePhase (mblk 1 (z r i') (p r i') (q r i') (wa r i') (ra r i')) 0 c' := by
    rcases (by omega : (vR z n k p q wa ra).phase ⟨r, i, u⟩ = 1 ∨
        (vR z n k p q wa ra).phase ⟨r, i, u⟩ = 4) with h | h
    · exact ⟨p r i, p r i', by omega, by omega, fun d hd => mblk_bar1 hd,
        fun d hd => mblk_bar1 hd, by omega, by omega,
        (mblk_ph1 1 (z r i) (p r i) (q r i) (wa r i) (ra r i) 0 (Nat.zero_le _)
          (Nat.add_zero _).symm).trans
          (mblk_ph1 1 (z r i') (p r i') (q r i') (wa r i') (ra r i') 0 (Nat.zero_le _)
            (Nat.add_zero _).symm).symm⟩
    · exact ⟨p r i + (wsync 1).length + q r i, p r i' + (wsync 1).length + q r i', by omega,
        by omega, fun d hd => mblk_bar2 hd, fun d hd => mblk_bar2 hd, by omega, by omega,
        (mblk_ph2 1 (z r i) (p r i) (q r i) (wa r i) (ra r i) 0 (Nat.zero_le _)
          (Nat.add_zero _).symm).trans
          (mblk_ph2 1 (z r i') (p r i') (q r i') (wa r i') (ra r i') 0 (Nat.zero_le _)
            (Nat.add_zero _).symm).symm⟩
  have hi := i.isLt
  have hi' := i'.isLt
  have hrk := r.isLt
  have gx : ∀ d, d < (wsync 1).length →
      ((vQ 1 z n k p q wa ra B).instrs i)[vst 1 z p q wa ra i r + (c + d)]? = (wsync 1)[d]? :=
    fun d hd => (vget hi hrk (by omega)).trans (hbx d hd)
  have gy : ∀ d, d < (wsync 1).length →
      ((vQ 1 z n k p q wa ra B).instrs i')[vst 1 z p q wa ra i' r + (c' + d)]? = (wsync 1)[d]? :=
    fun d hd => (vget hi' hrk (by omega)).trans (hby d hd)
  have iA : ((vQ 1 z n k p q wa ra B).instrs i)[vst 1 z p q wa ra i r + c]? = some (.arrive 0) :=
    gx 0 (by decide)
  have iA' : ((vQ 1 z n k p q wa ra B).instrs i')[vst 1 z p q wa ra i' r + c']? =
      some (.arrive 0) := gy 0 (by decide)
  have iW : ((vQ 1 z n k p q wa ra B).instrs i')[vst 1 z p q wa ra i' r + (c' + 1)]? =
      some (.wait 0) := gy 1 (by decide)
  obtain ⟨kA, bA, pA, gA, clA, tA⟩ := vl_arrive hlab
    (e := pos.symm (vp 1 z n k p q wa ra B ⟨r, i, u⟩)) (by rw [Equiv.apply_symm_apply, vp_fst])
    (by rw [Equiv.apply_symm_apply, vp_snd, hcx]) iA
  obtain ⟨kW, bW, pW, gW, clW, tW⟩ := vl_wait hlab
    (e := pos.symm (vp 1 z n k p q wa ra B ⟨r, i', u'⟩)) (by rw [Equiv.apply_symm_apply, vp_fst])
    (by rw [Equiv.apply_symm_apply, vp_snd, hcy]) iW
  have hph : (X.lab (pos.symm (vp 1 z n k p q wa ra B ⟨r, i, u⟩))).phase =
      (X.lab (pos.symm (vp 1 z n k p q wa ra B ⟨r, i', u'⟩))).phase := by
    rw [pA, pW, waitedPhase, ← Nat.add_assoc, arrivePhase_succ iA', Nat.add_sub_cancel,
      vphase 1 z n k p q wa ra B 0 hi hrk (by omega),
      vphase 1 z n k p q wa ra B 0 hi' hrk (by omega), hcnt]
  exact ⟨kA, kW, bA.trans bW.symm, hph, ⟨gA.trans gW.symm, clA.trans clW.symm⟩, tA.trans tW.symm⟩

/-- **Each barrier of `mR z n k p q wa ra` goes to `Cand.BarSW` at every candidate of
`mQ 1 z n k p q wa ra B`** (every `z`, `n`, `k`, `p`, `q`, `wa`, `ra`, `B` and candidate with
`Frag.Cands`' labels at the positions `pos`): the image of the arrival is the arrive of the thread
of its worker, the image of the wait the wait of the waiting worker's thread, of one barrier, CTA
and phase. `v_bar` at constant `z`, `p` and `q` (since round 192). -/
theorem m_bar {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (mQ 1 z n k p q wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (mQ 1 z n k p q wa ra B) (pos e))
    (x y : (mR z n k p q wa ra).Ev) (h : (mR z n k p q wa ra).Bar x y) :
    X.BarSW (pos.symm (mp 1 z n k p q wa ra B x)) (pos.symm (mp 1 z n k p q wa ra B y)) := by
  have e := v_bar (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p) (q := fun _ _ => q)
    (wa := wa) (ra := ra) (B := B) pos hlab x y h
  rwa [vp_eq] at e

/-- **A fenced barrier of `vQ 2 z n k p q wa ra B` synchronizes** (AMDGPU-BAR-SW,
`Cand.HsaBarSync`; B301; every candidate with `Frag.Cands`' labels and program order): at a
barrier of the round `r` at the offsets `c` of the thread `m` and `c'` of the thread `m'` (`hb`,
`hb'`; `c ≤ c'` when the threads are one), the release fence at `vst … m r + c` of `m` and the
acquire fence at `vst … m' r + c' + 3` of `m'`, through `m`'s arrive and `m'`'s wait of one phase
(`hph` and `vphase`). -/
theorem vsync2 {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    {X : PTX.Cand} (pos : X.E ≃ InstrPos (vQ 2 z n k p q wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (vQ 2 z n k p q wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {m m' r c c' : ℕ} (hm : m < n) (hm' : m' < n) (hr : r < k)
    (hc : c + (wsync 2).length ≤ p r m + q r m + 2 * (wsync 2).length)
    (hc' : c' + (wsync 2).length ≤ p r m' + q r m' + 2 * (wsync 2).length)
    (hb : ∀ d, d < (wsync 2).length →
      (mblk 2 (z r m) (p r m) (q r m) (wa r m) (ra r m))[c + d]? = (wsync 2)[d]?)
    (hb' : ∀ d, d < (wsync 2).length →
      (mblk 2 (z r m') (p r m') (q r m') (wa r m') (ra r m'))[c' + d]? = (wsync 2)[d]?)
    (hph : arrivePhase (mblk 2 (z r m) (p r m) (q r m) (wa r m) (ra r m)) 0 (c + 1) =
      arrivePhase (mblk 2 (z r m') (p r m') (q r m') (wa r m') (ra r m')) 0 (c' + 1))
    (hcc : m = m' → c ≤ c') {F G : X.E} (hF1 : (pos F).1.1 = m)
    (hF2 : (pos F).1.2 = vst 2 z p q wa ra m r + c) (hG1 : (pos G).1.1 = m')
    (hG2 : (pos G).1.2 = vst 2 z p q wa ra m' r + c' + 3) : X.HsaBarSync F G := by
  have hw : (wsync 2).length = 4 := rfl
  have g : ∀ d, d < 4 →
      ((vQ 2 z n k p q wa ra B).instrs m)[vst 2 z p q wa ra m r + c + d]? = (wsync 2)[d]? :=
    fun d hd => by
      rw [Nat.add_assoc]
      exact (vget hm hr (by omega)).trans (hb d (by omega))
  have g' : ∀ d, d < 4 →
      ((vQ 2 z n k p q wa ra B).instrs m')[vst 2 z p q wa ra m' r + c' + d]? = (wsync 2)[d]? :=
    fun d hd => by
      rw [Nat.add_assoc]
      exact (vget hm' hr (by omega)).trans (hb' d (by omega))
  have iF : ((vQ 2 z n k p q wa ra B).instrs m)[vst 2 z p q wa ra m r + c]? =
      some (.fence .release .cta) := g 0 (by norm_num)
  have iA : ((vQ 2 z n k p q wa ra B).instrs m)[vst 2 z p q wa ra m r + c + 1]? =
      some (.arrive 0) := g 1 (by norm_num)
  have iA' : ((vQ 2 z n k p q wa ra B).instrs m')[vst 2 z p q wa ra m' r + c' + 1]? =
      some (.arrive 0) := g' 1 (by norm_num)
  have iW : ((vQ 2 z n k p q wa ra B).instrs m')[vst 2 z p q wa ra m' r + c' + 2]? =
      some (.wait 0) := g' 2 (by norm_num)
  have iG : ((vQ 2 z n k p q wa ra B).instrs m')[vst 2 z p q wa ra m' r + c' + 3]? =
      some (.fence .acquire .cta) := g' 3 (by norm_num)
  have hk := vst_lt 2 z p q wa ra (a := m) hr
  have hk' := vst_lt 2 z p q wa ra (a := m') hr
  have hj1 : vst 2 z p q wa ra m r + c + 1 ≤ vst 2 z p q wa ra m k := by omega
  have hj2 : vst 2 z p q wa ra m' r + c' + 2 ≤ vst 2 z p q wa ra m' k := by omega
  obtain ⟨A, eA1, eA2⟩ : ∃ A : X.E, (pos A).1.1 = m ∧
      (pos A).1.2 = vst 2 z p q wa ra m r + c + 1 :=
    ⟨pos.symm (vpos 2 z n k p q wa ra B m _ hm hj1), by simp [vpos], by simp [vpos]⟩
  obtain ⟨W, eW1, eW2⟩ : ∃ W : X.E, (pos W).1.1 = m' ∧
      (pos W).1.2 = vst 2 z p q wa ra m' r + c' + 2 :=
    ⟨pos.symm (vpos 2 z n k p q wa ra B m' _ hm' hj2), by simp [vpos], by simp [vpos]⟩
  obtain ⟨kF, sF, cF, gF, clF, tF⟩ := vl_fence hlab hF1 hF2 iF
  obtain ⟨kG, sG, cG, gG, clG, tG⟩ := vl_fence hlab hG1 hG2 iG
  obtain ⟨kA, bA, pA, gA, clA, tA⟩ := vl_arrive hlab eA1 eA2 iA
  obtain ⟨kW, bW, pW, gW, clW, tW⟩ := vl_wait hlab eW1 eW2 iW
  have hph' : (X.lab A).phase = (X.lab W).phase := by
    rw [pA, pW, waitedPhase, show vst 2 z p q wa ra m' r + c' + 2 =
      vst 2 z p q wa ra m' r + c' + 1 + 1 by omega, arrivePhase_succ iA', Nat.add_sub_cancel,
      Nat.add_assoc, Nat.add_assoc, vphase 2 z n k p q wa ra B 0 hm hr (by omega),
      vphase 2 z n k p q wa ra B 0 hm' hr (by omega), hph]
  refine ⟨kF, .inl sF, kG, .inl sG, ⟨?_, ?_⟩, A, W, (hpo F A).2 ⟨by omega, by omega⟩, kA,
    .single ⟨.inl kA, .inr kW, .inr ⟨⟨kA, kW, bA.trans bW.symm, hph',
      ⟨gA.trans gW.symm, clA.trans clW.symm⟩, tA.trans tW.symm⟩,
      fun h => by
        obtain ⟨h1, h2⟩ := (hpo W A).1 h
        rw [eW1, eA1] at h1
        subst h1
        have := hcc rfl
        omega⟩⟩, kW,
    (hpo W G).2 ⟨by omega, by omega⟩⟩
  all_goals simp [PTX.Label.hsaNorm, PTX.Label.Includes, PTX.Label.SameCta,
    PTX.Label.SameCluster, cF, cG, gF, gG, clF, clG, tF, tG]

/-- **A fenced barrier of `mQ 2 z n k p q wa ra B` synchronizes** (AMDGPU-BAR-SW,
`Cand.HsaBarSync`; every candidate with `Frag.Cands`' labels and program order): at a barrier of
the round `r` at the offset `c` of every round (`hb`), the release fence at `r * S + c` of the
thread `m` and the acquire fence at `r * S + c + 3` of the thread `m'` (`S` the length of a
round), through `m`'s arrive and `m'`'s wait of one phase. `vsync2` at constant `z`, `p` and `q`
(since round 192). -/
theorem msync2 {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (mQ 2 z n k p q wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (mQ 2 z n k p q wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {m m' r c : ℕ} (hm : m < n) (hm' : m' < n) (hr : r < k)
    (hc : c + (wsync 2).length ≤ p + q + 2 * (wsync 2).length)
    (hb : ∀ a b d, d < (wsync 2).length → (mblk 2 z p q a b)[c + d]? = (wsync 2)[d]?)
    {F G : X.E} (hF1 : (pos F).1.1 = m)
    (hF2 : (pos F).1.2 = r * (p + q + 2 * (wsync 2).length) + c) (hG1 : (pos G).1.1 = m')
    (hG2 : (pos G).1.2 = r * (p + q + 2 * (wsync 2).length) + c + 3) : X.HsaBarSync F G :=
  vsync2 (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p) (q := fun _ _ => q)
    (wa := wa) (ra := ra) (B := B) pos hlab hpo hm hm' hr hc hc (hb _ _) (hb _ _)
    (mblk_ph_eq 2 z p q _ _ _ _ 0 _) (fun _ => le_rfl) hF1 (by rw [vst_const]; exact hF2) hG1
    (by rw [vst_const]; exact hG2)

/-- **Each barrier of `vR z n k p q wa ra` goes to `Cand.HsaBarSync` at every candidate of
`vQ 2 z n k p q wa ra B`** (B301; every word size `z`, `n`, `k`, counts `p` and `q` of each round
and worker, `wa`, `ra`, `B` and candidate with `Frag.Cands`' labels and program order at the
positions `pos`): the image of the arrival is the release fence before the arrive of its worker's
thread, the image of the wait the acquire fence after the wait of the waiting worker's thread
(`vsync2`). -/
theorem v_hsa {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    {X : PTX.Cand} (pos : X.E ≃ InstrPos (vQ 2 z n k p q wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (vQ 2 z n k p q wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    (x y : (vR z n k p q wa ra).Ev) (h : (vR z n k p q wa ra).Bar x y) :
    X.HsaBarSync (pos.symm (vp 2 z n k p q wa ra B x)) (pos.symm (vp 2 z n k p q wa ra B y)) := by
  rcases x with ⟨r, i, u⟩
  rcases y with ⟨r', i', u'⟩
  change Fin k at r r'
  change Fin n at i i'
  obtain ⟨hr, hx, hy⟩ := h
  change r = r' at hr
  subst r'
  have hw : (wsync 2).length = 4 := rfl
  have px := voff_ph (wsync 2).length r i u
  have py := voff_ph (wsync 2).length r i' u'
  obtain ⟨c, c', hcx, hcy, hb, hb', hc, hc', hph, hcc⟩ : ∃ c c',
      voff (wsync 2).length (⟨r, i, u⟩ : (vR z n k p q wa ra).Ev) = c ∧
      voff (wsync 2).length (⟨r, i', u'⟩ : (vR z n k p q wa ra).Ev) = c' + 3 ∧
      (∀ d, d < (wsync 2).length →
        (mblk 2 (z r i) (p r i) (q r i) (wa r i) (ra r i))[c + d]? = (wsync 2)[d]?) ∧
      (∀ d, d < (wsync 2).length →
        (mblk 2 (z r i') (p r i') (q r i') (wa r i') (ra r i'))[c' + d]? = (wsync 2)[d]?) ∧
      c + (wsync 2).length ≤ p r i + q r i + 2 * (wsync 2).length ∧
      c' + (wsync 2).length ≤ p r i' + q r i' + 2 * (wsync 2).length ∧
      arrivePhase (mblk 2 (z r i) (p r i) (q r i) (wa r i) (ra r i)) 0 (c + 1) =
        arrivePhase (mblk 2 (z r i') (p r i') (q r i') (wa r i') (ra r i')) 0 (c' + 1) ∧
      ((i : ℕ) = (i' : ℕ) → c ≤ c') := by
    rcases (by omega : (vR z n k p q wa ra).phase ⟨r, i, u⟩ = 1 ∨
        (vR z n k p q wa ra).phase ⟨r, i, u⟩ = 4) with h | h
    · exact ⟨p r i, p r i', by omega, by omega, fun d hd => mblk_bar1 hd,
        fun d hd => mblk_bar1 hd, by omega, by omega,
        (mblk_ph1 2 (z r i) (p r i) (q r i) (wa r i) (ra r i) 0 (d := 1) (by decide) rfl).trans
          (mblk_ph1 2 (z r i') (p r i') (q r i') (wa r i') (ra r i') 0 (d := 1) (by decide)
            rfl).symm,
        fun e => le_of_eq (by rw [e])⟩
    · exact ⟨p r i + (wsync 2).length + q r i, p r i' + (wsync 2).length + q r i', by omega,
        by omega, fun d hd => mblk_bar2 hd, fun d hd => mblk_bar2 hd, by omega, by omega,
        (mblk_ph2 2 (z r i) (p r i) (q r i) (wa r i) (ra r i) 0 (d := 1) (by decide) rfl).trans
          (mblk_ph2 2 (z r i') (p r i') (q r i') (wa r i') (ra r i') 0 (d := 1) (by decide)
            rfl).symm,
        fun e => le_of_eq (by rw [e])⟩
  refine vsync2 pos hlab hpo i.isLt i'.isLt r.isLt hc hc' hb hb' hph hcc
    (by rw [Equiv.apply_symm_apply, vp_fst]) (by rw [Equiv.apply_symm_apply, vp_snd, hcx])
    (by rw [Equiv.apply_symm_apply, vp_fst])
    (by rw [Equiv.apply_symm_apply, vp_snd, hcy, Nat.add_assoc])

/-- **Each barrier of `mR z n k p q wa ra` goes to `Cand.HsaBarSync` at every candidate of
`mQ 2 z n k p q wa ra B`** (every `z`, `n`, `k`, `p`, `q`, `wa`, `ra`, `B` and candidate with
`Frag.Cands`' labels and program order at the positions `pos`): the image of the arrival is the
release fence before the arrive of its worker's thread, the image of the wait the acquire fence
after the wait of the waiting worker's thread. `v_hsa` at constant `z`, `p` and `q` (since
round 192). -/
theorem m_hsa {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (mQ 2 z n k p q wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (mQ 2 z n k p q wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    (x y : (mR z n k p q wa ra).Ev) (h : (mR z n k p q wa ra).Bar x y) :
    X.HsaBarSync (pos.symm (mp 2 z n k p q wa ra B x)) (pos.symm (mp 2 z n k p q wa ra B y)) := by
  have e := v_hsa (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p) (q := fun _ _ => q)
    (wa := wa) (ra := ra) (B := B) pos hlab hpo x y h
  rwa [vp_eq] at e

/-! ## The premises of the value theorems -/

/-- Instructions none of which is an arrive or a wait leave `pairedFrom` alike (every such list,
rest and open barriers). -/
theorem macc_paired {L : List Instr} (h : ∀ i ∈ L, i.isBar = false) (l : List Instr)
    (o : List ℕ) : pairedFrom (L ++ l) o = pairedFrom l o := by
  induction L with
  | nil => rfl
  | cons i L ih =>
    rw [List.cons_append, ← ih fun j hj => h j (List.mem_cons_of_mem _ hj)]
    have hi := h i List.mem_cons_self
    cases i <;> first | rfl | simp [Instr.isBar] at hi

/-- A round `mblk md z p q a b` closes the barrier it opens (every `md`, `z`, `p`, `q`, word
addresses and rest `l`). -/
theorem mblk_paired (md z p q : ℕ) (a b : ℕ → ℕ) (l : List Instr) :
    pairedFrom (mblk md z p q a b ++ l) [] = pairedFrom l [] := by
  simp only [mblk, List.append_assoc]
  rw [macc_paired (mst_bar z a p)]
  rcases md with _ | _ | md <;> simp [wsync, pairedFrom, macc_paired (mld_bar z b q)]

/-- The instructions of a round `mblk md z p q a b` store weakly and are no `fence.sc`. -/
theorem mblk_mem {md z p q : ℕ} {a b : ℕ → ℕ} {ins : Instr} (h : ins ∈ mblk md z p q a b) :
    ins.weakSt = true ∧ ins.scFence = false := by
  have hs : ∀ ins ∈ wsync md, ins.weakSt = true ∧ ins.scFence = false := by
    rcases md with _ | _ | md
    · decide
    · decide
    · exact (by decide : ∀ ins ∈ wsync 2, ins.weakSt = true ∧ ins.scFence = false)
  simp only [mblk, List.mem_append, List.mem_map] at h
  rcases h with ⟨j, -, rfl⟩ | h | ⟨j, -, rfl⟩ | h
  · exact ⟨rfl, rfl⟩
  · exact hs _ h
  · exact ⟨rfl, rfl⟩
  · exact hs _ h

/-- A thread of `vQ md z n k p q wa ra B` is the rounds of a worker. -/
theorem vmem {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B : ℕ} {t : List Instr} (h : t ∈ (vQ md z n k p q wa ra B).threads) :
    ∃ i, t = (List.range k).flatMap (vb md z p q wa ra i) := by
  simp only [vQ, List.mem_map] at h
  obtain ⟨i, -, rfl⟩ := h
  exact ⟨i, rfl⟩

/-- A thread of `mQ md z n k p q wa ra B` is the rounds of a worker (`vmem` at constant `z`, `p`
and `q`). -/
theorem mmem {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} {t : List Instr}
    (h : t ∈ (mQ md z n k p q wa ra B).threads) :
    ∃ i, t = (List.range k).flatMap fun r => mblk md z p q (wa r i) (ra r i) :=
  vmem (z := fun _ _ => z) (p := fun _ _ => p) (q := fun _ _ => q) h

/-- The barrier operations of a thread of `vQ md z n k p q wa ra B` are those of its rounds'
barriers, the same at every worker. -/
theorem vbars (md : ℕ) (z p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (k i : ℕ) :
    ((List.range k).flatMap (vb md z p q wa ra i)).filter Instr.isBar =
      (List.range k).flatMap fun _ => (wsync md ++ wsync md).filter Instr.isBar := by
  simp only [List.filter_flatMap]
  congr 1
  funext r
  have h1 : ((List.range (p r i)).map (mst (z r i) (wa r i))).filter Instr.isBar = [] :=
    List.filter_eq_nil_iff.2 fun j hj => by simp [mst_bar (z r i) _ (p r i) j hj]
  have h2 : ((List.range (q r i)).map (mld (z r i) (ra r i))).filter Instr.isBar = [] :=
    List.filter_eq_nil_iff.2 fun j hj => by simp [mld_bar (z r i) _ (q r i) j hj]
  rw [vb, mblk, List.filter_append, List.filter_append, List.filter_append, h1, h2, List.nil_append,
    List.nil_append, List.filter_append]

/-- The barrier operations of a thread of `mQ md z n k p q wa ra B` are those of its rounds'
barriers, the same at every worker (`vbars` at constant `z`, `p` and `q`). -/
theorem mbars (md z k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (i : ℕ) :
    ((List.range k).flatMap fun r => mblk md z p q (wa r i) (ra r i)).filter Instr.isBar =
      (List.range k).flatMap fun _ => (wsync md ++ wsync md).filter Instr.isBar :=
  vbars md (fun _ _ => z) (fun _ _ => p) (fun _ _ => q) wa ra k i

/-- **`vQ md z n k p q wa ra B` meets the premises of `cands_base_irrefl`** (B301; every `md`, word
size `z`, `n`, `k`, counts `p` and `q` of each round and worker, `wa`, `ra` and `B`): its threads
are paired, store only weakly, have no `fence.sc` and take the same barrier operations. -/
theorem v_prog (md : ℕ) (z : ℕ → ℕ → ℕ) (n k : ℕ) (p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ)
    (B : ℕ) :
    (vQ md z n k p q wa ra B).Paired ∧ (vQ md z n k p q wa ra B).WeakStores ∧
      (vQ md z n k p q wa ra B).NoFenceSC ∧ (vQ md z n k p q wa ra B).SameBars := by
  refine ⟨fun t ht => ?_, fun t ht ins hi => ?_, fun t ht ins hi => ?_, fun t ht t' ht' => ?_⟩
  · obtain ⟨i, rfl⟩ := vmem ht
    exact blocks_paired (f := vb md z p q wa ra i) (fun r l => mblk_paired md _ _ _ _ _ l) _
  · obtain ⟨i, rfl⟩ := vmem ht
    obtain ⟨r, -, hr⟩ := List.mem_flatMap.1 hi
    exact (mblk_mem hr).1
  · obtain ⟨i, rfl⟩ := vmem ht
    obtain ⟨r, -, hr⟩ := List.mem_flatMap.1 hi
    exact (mblk_mem hr).2
  · obtain ⟨i, rfl⟩ := vmem ht
    obtain ⟨i', rfl⟩ := vmem ht'
    rw [vbars md z p q wa ra k i, vbars md z p q wa ra k i']

/-- **`mQ md z n k p q wa ra B` meets the premises of `cands_base_irrefl`** (every `md`, `z`, `n`,
`k`, `p`, `q`, `wa`, `ra` and `B`): its threads are paired, store only weakly, have no
`fence.sc` and take the same barrier operations. `v_prog` at constant `z`, `p` and `q` (since
round 192). -/
theorem m_prog (md z n k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) :
    (mQ md z n k p q wa ra B).Paired ∧ (mQ md z n k p q wa ra B).WeakStores ∧
      (mQ md z n k p q wa ra B).NoFenceSC ∧ (mQ md z n k p q wa ra B).SameBars :=
  v_prog md (fun _ _ => z) n k (fun _ _ => p) (fun _ _ => q) wa ra B

/-! ## The round value at every candidate a model allows -/

/-- **The round value of `vR z n k p q wa ra` at every candidate PTX95 allows** (B301; every word
size `z`, `n`, `k`, counts `p` and `q` of each round and worker, word addresses `wa` and `ra` at
which the writes of `vR z n k p q wa ra` are disjoint, byte count `B`, launch `L`, candidate `X`
of `Frag.Cands` of `vQ 1 z n k p q wa ra B` at `L`, and option `o` at which PTX95 allows `X`): `X`
embeds `vR z n k p q wa ra` at the positions of its events (`v_embed`), each barrier goes to
`Cand.BarSW` (`v_bar`), and `XValue` holds at `Cand.SW` (`ptx95_round_value`, base causality
irreflexive by `cands_base_irrefl` at `v_prog`). -/
theorem v_ptx95_all {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    (hD : (vR z n k p q wa ra).DisjointWrites) {L : Launch} {X : PTX.Cand}
    (hC : Cands (vQ 1 z n k p q wa ra B) L X) {o : PTXOptions} (hA : X.Allowed o) :
    ∃ f, CandEmbeds (vR z n k p q wa ra) X f ∧
      (∀ x y, (vR z n k p q wa ra).Bar x y → X.BarSW (f x) (f y)) ∧
      XValue X f (X.SW o.fenceProxy) := by
  obtain ⟨-, -, pos, hlab, hpo, hrf, -⟩ := hC
  have := pos_finite (vQ 1 z n k p q wa ra B)
  have : Finite X.E := Finite.of_equiv _ pos.symm
  obtain ⟨hvw, hg⟩ := cands_view pos hlab
  obtain ⟨hP, hW, hF, hS⟩ := v_prog 1 z n k p q wa ra B
  have hE := v_embed (.inl rfl) pos hlab hpo
  have hbar := v_bar pos hlab
  exact ⟨_, hE, hbar, fun V rv wv init hrv hi y ℓ hy =>
    ptx95_round_value hD hA hvw hg (fun w r ℓ h => (hrf w r ℓ h).2.2.2.2.1)
      (cands_base_irrefl hP hW hF hS pos hlab hpo _) hE hbar rv wv init hrv hi hy⟩

/-- **The round value of `mR z n k p q wa ra` at every candidate PTX95 allows** (B301; every `z`,
`n`, `k`, `p`, `q`, word addresses `wa` and `ra` at which the writes of `mR z n k p q wa ra` are
disjoint, byte count `B`, launch `L`, candidate `X` of `Frag.Cands` of `mQ 1 z n k p q wa ra B` at
`L`, and option `o` at which PTX95 allows `X`): `X` embeds `mR z n k p q wa ra` at the positions of
its events (`m_embed`), each barrier goes to `Cand.BarSW` (`m_bar`), and `XValue` holds at
`Cand.SW` (`ptx95_round_value`, base causality irreflexive by `cands_base_irrefl` at
`m_prog`).
`v_ptx95_all` at constant `z`, `p` and `q` (since round 192). -/
theorem m_ptx95_all {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    (hD : (mR z n k p q wa ra).DisjointWrites) {L : Launch} {X : PTX.Cand}
    (hC : Cands (mQ 1 z n k p q wa ra B) L X) {o : PTXOptions} (hA : X.Allowed o) :
    ∃ f, CandEmbeds (mR z n k p q wa ra) X f ∧
      (∀ x y, (mR z n k p q wa ra).Bar x y → X.BarSW (f x) (f y)) ∧
      XValue X f (X.SW o.fenceProxy) :=
  v_ptx95_all (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p) (q := fun _ _ => q)
    (wa := wa) (ra := ra) (B := B) hD hC hA

/-- **The round value of `vR z n k p q wa ra` at every SC-consistent candidate** (B301; every word
size `z`, `n`, `k`, counts `p` and `q` of each round and worker, `wa` and `ra` with disjoint
writes, `B`, launch `L` and SC-consistent candidate `X` of `Frag.Cands` of
`vQ 1 z n k p q wa ra B` at `L`): `X` embeds `vR z n k p q wa ra` (`v_embed`), each barrier goes
to `Cand.BarSW` (`v_bar`), and `XValue` holds at SC's synchronization edges
(`sc_round_value`). -/
theorem v_sc_all {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    (hD : (vR z n k p q wa ra).DisjointWrites) {L : Launch} {X : PTX.Cand}
    (hC : Cands (vQ 1 z n k p q wa ra B) L X) (hX : X.SCConsistent) :
    ∃ f, CandEmbeds (vR z n k p q wa ra) X f ∧
      (∀ x y, (vR z n k p q wa ra).Bar x y → X.BarSW (f x) (f y)) ∧
      XValue X f fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b := by
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := hC
  have := pos_finite (vQ 1 z n k p q wa ra B)
  have : Finite X.E := Finite.of_equiv _ pos.symm
  have hE := v_embed (.inl rfl) pos hlab hpo
  have hbar := v_bar pos hlab
  exact ⟨_, hE, hbar, fun V rv wv init hrv hi y ℓ hy =>
    sc_round_value hD hX hE hbar rv wv init hrv hi hy⟩

/-- **The round value of `mR z n k p q wa ra` at every SC-consistent candidate** (B301; every `z`,
`n`, `k`, `p`, `q`, `wa` and `ra` with disjoint writes, `B`, launch `L` and SC-consistent
candidate `X` of `Frag.Cands` of `mQ 1 z n k p q wa ra B` at `L`): `X` embeds `mR z n k p q wa ra`
(`m_embed`), each barrier goes to `Cand.BarSW` (`m_bar`), and `XValue` holds at SC's
synchronization edges (`sc_round_value`).
`v_sc_all` at constant `z`, `p` and `q` (since round 192). -/
theorem m_sc_all {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    (hD : (mR z n k p q wa ra).DisjointWrites) {L : Launch} {X : PTX.Cand}
    (hC : Cands (mQ 1 z n k p q wa ra B) L X) (hX : X.SCConsistent) :
    ∃ f, CandEmbeds (mR z n k p q wa ra) X f ∧
      (∀ x y, (mR z n k p q wa ra).Bar x y → X.BarSW (f x) (f y)) ∧
      XValue X f fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b :=
  v_sc_all (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p) (q := fun _ _ => q)
    (wa := wa) (ra := ra) (B := B) hD hC hX

/-- **The round value of `vR z n k p q wa ra` at every candidate the HSA model allows** (B301;
every word size `z`, `n`, `k`, counts `p` and `q` of each round and worker, `wa` and `ra` with
disjoint writes, `B`, launch `L` and HSA-consistent candidate `X` of `Frag.Cands` of
`vQ 2 z n k p q wa ra B` at `L`): `X` embeds `vR z n k p q wa ra` (`v_embed`), each barrier goes
to `Cand.HsaBarSync` from the release fence to the acquire fence (`v_hsa`), and `XValue` holds at
the HSA model's synchronization edges (`amd_round_value`). -/
theorem v_hsa_all {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    (hD : (vR z n k p q wa ra).DisjointWrites) {L : Launch} {X : PTX.Cand}
    (hC : Cands (vQ 2 z n k p q wa ra B) L X) (hX : X.AMDConsistent) :
    ∃ f, CandEmbeds (vR z n k p q wa ra) X f ∧
      (∀ x y, (vR z n k p q wa ra).Bar x y → X.HsaBarSync (f x) (f y)) ∧
      XValue X f fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b := by
  obtain ⟨-, -, pos, hlab, hpo, hrf, -⟩ := hC
  have := pos_finite (vQ 2 z n k p q wa ra B)
  have : Finite X.E := Finite.of_equiv _ pos.symm
  have hE := v_embed (.inr rfl) pos hlab hpo
  have hbar := v_hsa pos hlab hpo
  exact ⟨_, hE, hbar, fun V rv wv init hrv hi y ℓ hy =>
    amd_round_value hD hX (fun w r ℓ h => (hrf w r ℓ h).2.2.2.2.1) hE hbar rv wv init hrv hi hy⟩

/-- **The round value of `mR z n k p q wa ra` at every candidate the HSA model allows** (B301; every
`n`, `k`, `p`, `q`, `wa` and `ra` with disjoint writes, `B`, launch `L` and HSA-consistent
candidate `X` of `Frag.Cands` of `mQ 2 z n k p q wa ra B` at `L`): `X` embeds `mR z n k p q wa ra`
(`m_embed`), each barrier goes to `Cand.HsaBarSync` from the release fence to the acquire fence
(`m_hsa`), and `XValue` holds at the HSA model's synchronization edges (`amd_round_value`).
`v_hsa_all` at constant `z`, `p` and `q` (since round 192). -/
theorem m_hsa_all {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    (hD : (mR z n k p q wa ra).DisjointWrites) {L : Launch} {X : PTX.Cand}
    (hC : Cands (mQ 2 z n k p q wa ra B) L X) (hX : X.AMDConsistent) :
    ∃ f, CandEmbeds (mR z n k p q wa ra) X f ∧
      (∀ x y, (mR z n k p q wa ra).Bar x y → X.HsaBarSync (f x) (f y)) ∧
      XValue X f fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b :=
  v_hsa_all (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p) (q := fun _ _ => q)
    (wa := wa) (ra := ra) (B := B) hD hC hX

/-! ## No data race -/

/-- **Conflicting events of a candidate of `vQ md z n k p q wa ra B` are ordered by the rf-free
order** (B301; `md` 1 or 2, every word size `z`, `n`, `k`, counts `p` and `q` of each round and
worker, `wa`, `ra` and `B` at which `vR z n k p q wa ra` has `DisjointWrites`, and every candidate
whose labels and program order are those of `Frag.Cands`, at the positions `pos`): `embed_rfFree`
at `v_embed`, each barrier `Cand.BarSW` (`v_bar`) or, fenced, `Cand.HsaBarSync` (`v_hsa`,
`hsaBarSync_rfFree`). -/
theorem v_rfFree {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B : ℕ} (hmd : md = 1 ∨ md = 2) (hD : (vR z n k p q wa ra).DisjointWrites) {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (vQ md z n k p q wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (vQ md z n k p q wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {a b : X.E} {ℓ : ℕ} (hc : X.Conflict a b ℓ) : X.RfFree a b ∨ X.RfFree b a := by
  refine embed_rfFree hD (v_embed hmd pos hlab hpo) (fun x y h => ?_) hc
  rcases hmd with rfl | rfl
  · exact .single (.inr (v_bar pos hlab x y h))
  · exact hsaBarSync_rfFree (v_hsa pos hlab hpo x y h)

/-- **Conflicting events of a candidate of `mQ md z n k p q wa ra B` are ordered by the rf-free
order** (`md` 1 or 2, every `z`, `n`, `k`, `p`, `q`, `wa`, `ra` and `B` at which
`mR z n k p q wa ra` has `DisjointWrites`, and every candidate whose labels and program order are
those of `Frag.Cands`, at
the positions `pos`): `embed_rfFree` at `m_embed`, each barrier `Cand.BarSW` (`m_bar`) or, fenced,
`Cand.HsaBarSync` (`m_hsa`, `hsaBarSync_rfFree`).
`v_rfFree` at constant `z`, `p` and `q` (since round 192). -/
theorem m_rfFree {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2)
    (hD : (mR z n k p q wa ra).DisjointWrites) {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (mQ md z n k p q wa ra B))
    (hlab : ∀ e, X.lab e = posLabel (mQ md z n k p q wa ra B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    {a b : X.E} {ℓ : ℕ} (hc : X.Conflict a b ℓ) : X.RfFree a b ∨ X.RfFree b a :=
  v_rfFree (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p) (q := fun _ _ => q)
    (wa := wa) (ra := ra) (B := B) hmd hD pos hlab hpo hc

/-- **Every candidate of `vQ md z n k p q wa ra B` with disjoint writes has no PTX95 data race**
(B301; `md` 1 or 2, every word size `z`, `n`, `k`, counts `p` and `q` of each round and worker,
`wa`, `ra` and `B` at which `vR z n k p q wa ra` has `DisjointWrites`, every launch `L`, candidate
`X` in `Frag.Cands`, fence proxy `fp` and causality shape `cs`): two conflicting events are
rf-free ordered (`v_rfFree`), so ordered by causality order (`Cand.cause_of_rfFree`,
`cands_view`). -/
theorem v_noRace {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B : ℕ} (hmd : md = 1 ∨ md = 2) (hD : (vR z n k p q wa ra).DisjointWrites) {L : Launch}
    {X : PTX.Cand} (hC : Cands (vQ md z n k p q wa ra B) L X) (fp : FenceProxy)
    (cs : CausalityShape) : ¬ X.DataRace fp cs := by
  rintro ⟨a, b, ℓ, hc, hr⟩
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := hC
  obtain ⟨hv, hg⟩ := cands_view pos hlab
  rcases v_rfFree hmd hD pos hlab hpo hc with h | h
  · exact hr.1 (X.cause_of_rfFree fp cs ⟨ℓ, hc.2.1, hc.2.2.1⟩ (hv a b) (hg a) (hg b) h)
  · exact hr.2.1 (X.cause_of_rfFree fp cs ⟨ℓ, hc.2.2.1, hc.2.1⟩ (hv b a) (hg b) (hg a) h)

/-- **Every candidate of `mQ md z n k p q wa ra B` with disjoint writes has no PTX95 data race**
(`md` 1 or 2, every `z`, `n`, `k`, `p`, `q`, `wa`, `ra` and `B` at which `mR z n k p q wa ra` has
`DisjointWrites`, every launch `L`, candidate `X` in `Frag.Cands`, fence proxy `fp` and causality
shape `cs`): two conflicting events are rf-free ordered (`m_rfFree`), so ordered by causality
order (`Cand.cause_of_rfFree`, `cands_view`).
`v_noRace` at constant `z`, `p` and `q` (since round 192). -/
theorem m_noRace {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2)
    (hD : (mR z n k p q wa ra).DisjointWrites) {L : Launch} {X : PTX.Cand}
    (hC : Cands (mQ md z n k p q wa ra B) L X) (fp : FenceProxy) (cs : CausalityShape) :
    ¬ X.DataRace fp cs :=
  v_noRace (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p) (q := fun _ _ => q)
    (wa := wa) (ra := ra) (B := B) hmd hD hC fp cs

/-- **`DisjointWrites` of `vR z n k p q wa ra` from its words** (B301; every word size `z`, `n`,
`k`, counts `p` and `q` of each round and worker, `wa` and `ra` such that in each round `r < k`
the words `wa r i j` of `z r i` bytes and `wa r i' j'` of `z r i'` bytes (`i, i' < n`,
`j < p r i`, `j' < p r i'`) at distinct pairs `(i, j)` and `(i', j')` are disjoint): in each round
the writes of the workers, the bytes of each word, are distinct. Words of distinct rounds are not
constrained. -/
theorem v_disj {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    (hW : ∀ r < k, ∀ i < n, ∀ i' < n, ∀ j < p r i, ∀ j' < p r i', (i, j) ≠ (i', j') →
      wa r i j + z r i ≤ wa r i' j' ∨ wa r i' j' + z r i' ≤ wa r i j) :
    (vR z n k p q wa ra).DisjointWrites := by
  intro r hr
  have hr' : r < k := hr
  show ((List.range n).flatMap fun i =>
    (List.range (z r i * p r i)).map fun t => wa r i (t / z r i) + t % z r i).Nodup
  rw [List.nodup_flatMap]
  refine ⟨fun i hi => List.Nodup.map_on (fun t ht t' ht' he => ?_) List.nodup_range,
    (List.pairwise_lt_range (n := n)).imp_of_mem fun {i i'} hi hi' h => ?_⟩
  · simp only [List.mem_range] at hi ht ht'
    have m1 := Nat.mod_lt t (mz_pos ht)
    have m2 := Nat.mod_lt t' (mz_pos ht)
    by_cases h4 : t / z r i = t' / z r i
    · have e1 := Nat.div_add_mod t (z r i)
      have e2 := Nat.div_add_mod t' (z r i)
      rw [h4] at he e1
      omega
    · rcases hW r hr' i hi i hi (t / z r i) (Nat.div_lt_of_lt_mul ht) (t' / z r i)
        (Nat.div_lt_of_lt_mul ht') (fun h => h4 (congrArg Prod.snd h)) with h' | h' <;> omega
  · intro a ha hb
    simp only [List.mem_range] at hi hi'
    simp only [List.mem_map, List.mem_range] at ha hb
    obtain ⟨t, ht, rfl⟩ := ha
    obtain ⟨t', ht', he⟩ := hb
    have m1 := Nat.mod_lt t (mz_pos ht)
    have m2 := Nat.mod_lt t' (mz_pos ht')
    rcases hW r hr' i hi i' hi' (t / z r i) (Nat.div_lt_of_lt_mul ht) (t' / z r i')
      (Nat.div_lt_of_lt_mul ht') (fun h' => Nat.ne_of_lt h (congrArg Prod.fst h')) with
      h' | h' <;> omega

/-- **`DisjointWrites` of `mR z n k p q wa ra` from its words** (B301; every `z`, `n`, `k`, `p`,
`q`, `wa` and `ra` such that in each round `r < k` the words `wa r i j` and `wa r i' j'`
(`i, i' < n`, `j, j' < p`) at distinct pairs `(i, j)` and `(i', j')` are disjoint): in each round
the writes of the workers, the `z` bytes of each word, are distinct. Words of distinct rounds are
not constrained.
`v_disj` at constant `z`, `p` and `q` (since round 192). -/
theorem m_disj {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    (hW : ∀ r < k, ∀ i < n, ∀ i' < n, ∀ j < p, ∀ j' < p, (i, j) ≠ (i', j') →
      wa r i j + z ≤ wa r i' j' ∨ wa r i' j' + z ≤ wa r i j) :
    (mR z n k p q wa ra).DisjointWrites :=
  v_disj (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p) (q := fun _ _ => q)
    (wa := wa) (ra := ra) hW

/-! ## The witness: the lockstep candidate -/

/-- The lockstep interleaving of `mQ md z n k p q wa ra B` (`lockN`, `linTr`). -/
def mT (md z n k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) : PTX.Interleaving :=
  linTr (mQ md z n k p q wa ra B)
    (lockN (mQ md z n k p q wa ra B) (mthreads md z n k p q wa ra B)
      (mlen md z n k p q wa ra B)).symm

/-- **`vQ md z n k p q wa ra B` is in bounds** (every `md`, `z`, `n`, `k`, `p`, `q`, `wa`, `ra` and
`B` such that, at each round `r < k` and worker `i < n`, `0 < z r i` and each word `wa r i j`
(`j < p r i`) and `ra r i j` (`j < q r i`) is a multiple of `z r i` whose `z r i` bytes are below
`B`): each store and load accesses such a word. -/
theorem v_inb {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B : ℕ} (hB : ∀ r < k, ∀ i < n, 0 < z r i ∧
      (∀ j < p r i, wa r i j % z r i = 0 ∧ wa r i j + z r i ≤ B) ∧
      ∀ j < q r i, ra r i j % z r i = 0 ∧ ra r i j + z r i ≤ B) :
    (vQ md z n k p q wa ra B).InBounds := by
  have hs : ∀ ins ∈ wsync md, (vQ md z n k p q wa ra B).InBoundsInstr ins := by
    rcases md with _ | _ | md
    · intro ins h
      change ins ∈ ([] : List Instr) at h
      simp at h
    · intro ins h
      change ins ∈ [.arrive 0, .wait 0] at h
      simp only [List.mem_cons, List.mem_nil_iff, or_false] at h
      rcases h with rfl | rfl <;> exact trivial
    · intro ins h
      change ins ∈ [.fence .release .cta, .arrive 0, .wait 0, .fence .acquire .cta] at h
      simp only [List.mem_cons, List.mem_nil_iff, or_false] at h
      rcases h with rfl | rfl | rfl | rfl <;> exact trivial
  unfold Litmus.InBounds
  intro t ht i hi
  simp only [vQ, List.mem_map, List.mem_range] at ht
  obtain ⟨a, ha, rfl⟩ := ht
  simp only [List.mem_flatMap, List.mem_range] at hi
  obtain ⟨r, hr, hi⟩ := hi
  obtain ⟨hz, h1, h2⟩ := hB r hr a ha
  simp only [vb, mblk, List.mem_append, List.mem_map, List.mem_range] at hi
  rcases hi with ⟨j, hj, rfl⟩ | hi | ⟨j, hj, rfl⟩ | hi
  · show 1 ≤ z r a ∧ wa r a j + z r a ≤ B ∧ wa r a j % z r a = 0
    exact ⟨hz, (h1 j hj).2, (h1 j hj).1⟩
  · exact hs i hi
  · show 1 ≤ z r a ∧ ra r a j + z r a ≤ B ∧ ra r a j % z r a = 0
    exact ⟨hz, (h2 j hj).2, (h2 j hj).1⟩
  · exact hs i hi

/-- **`mQ md z n k p q wa ra B` is in bounds** (every `md`, `z`, `n`, `k`, `p`, `q`, `wa`, `ra` and
`B` such that `0 < z` and each word `wa r i j` (`j < p`) and `ra r i j` (`j < q`) of a round
`r < k` and a worker `i < n` is a multiple of `z` whose `z` bytes are below `B`): `v_inb` at
constant `z`, `p` and `q` (since round 193). -/
theorem m_inb {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} (hz : 0 < z)
    (hB : ∀ r < k, ∀ i < n, (∀ j < p, wa r i j % z = 0 ∧ wa r i j + z ≤ B) ∧
      ∀ j < q, ra r i j % z = 0 ∧ ra r i j + z ≤ B) :
    (mQ md z n k p q wa ra B).InBounds :=
  v_inb (md := md) (z := fun _ _ => z) (n := n) (k := k) (p := fun _ _ => p) (q := fun _ _ => q)
    (wa := wa) (ra := ra) (B := B) fun r hr i hi => ⟨hz, hB r hr i hi⟩

/-- **`vQ md z n k p q wa ra B` is placed at `ringL n`** (every `md`, `z`, `n`, `k`, `p`, `q`, `wa`,
`ra` and `B`): its `n` threads are the launch's, each of the CTA `0`, the cluster `0` and the device
`0`. -/
theorem v_placed (md : ℕ) (z : ℕ → ℕ → ℕ) (n k : ℕ) (p q : ℕ → ℕ → ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ)
    (B : ℕ) : (vQ md z n k p q wa ra B).Placed (ringL n) := by
  have hv : (ringL n).grid.volume * (ringL n).block.volume = n := by
    show 1 * 1 * 1 * (n * 1 * 1) = n
    omega
  unfold Litmus.Placed
  refine ⟨fun a ha => ?_, le_of_eq (hv.trans (vthreads md z n k p q wa ra B).symm)⟩
  rw [vthreads] at ha
  have hc : (ringL n).cta a = 0 := by
    show a / (n * 1 * 1) = 0
    rw [Nat.mul_one, Nat.mul_one]
    exact Nat.div_eq_of_lt ha
  have hi : (ringL n).clusterIndex a = 0 := by
    have hg : (ringL n).grid = Dim3.one := rfl
    have hk : (ringL n).cluster = Dim3.one := rfl
    simp [Launch.clusterIndex, Launch.clusterOf, hc, hg, hk, Dim3.div_one, Dim3.coords,
      Dim3.linear]
  refine ⟨show a < (ringL n).grid.volume * (ringL n).block.volume by rw [hv]; exact ha, ?_⟩
  show (0, 0, 0, a) = ((ringL n).device, (ringL n).clusterIndex a, (ringL n).cta a, a)
  rw [hi, hc]
  rfl

/-- **`mQ md z n k p q wa ra B` is placed at `ringL n`** (every `md`, `z`, `n`, `k`, `p`, `q`, `wa`,
`ra` and `B`): `v_placed` at constant `z`, `p` and `q` (since round 193). -/
theorem m_placed (md z n k p q : ℕ) (wa ra : ℕ → ℕ → ℕ → ℕ) (B : ℕ) :
    (mQ md z n k p q wa ra B).Placed (ringL n) :=
  v_placed md (fun _ _ => z) n k (fun _ _ => p) (fun _ _ => q) wa ra B

/-- **A wait of `mQ md z n k p q wa ra B` comes after each arrive of its barrier and phase** (every
`md`, `n`, `k`, `p`, `q`, `wa`, `ra` and `B`, and positions `x` and `y` labelled an arrive and a
wait of one barrier and phase): the wait's position in its thread is the later (`paired_wait`,
`mphase_eq`). -/
theorem m_sw_pos {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    (x y : InstrPos (mQ md z n k p q wa ra B))
    (ha : (posLabel (mQ md z n k p q wa ra B) x).kind = .barArrive)
    (hb : (posLabel (mQ md z n k p q wa ra B) y).kind = .barWait)
    (hbar : (posLabel (mQ md z n k p q wa ra B) x).bar = (posLabel (mQ md z n k p q wa ra B) y).bar)
    (hph : (posLabel (mQ md z n k p q wa ra B) x).phase =
      (posLabel (mQ md z n k p q wa ra B) y).phase) :
    x.1.2 < y.1.2 := by
  obtain ⟨-, pa⟩ := (posLabel_instr x).2.2.1 ha
  obtain ⟨ib, pb⟩ := (posLabel_instr y).2.2.2 hb
  rw [hbar] at pa
  rw [pa, pb, waitedPhase] at hph
  have hp1 : x.1.1 < n := lt_of_lt_of_eq x.2.1 (mthreads md z n k p q wa ra B)
  have hq1 : y.1.1 < n := lt_of_lt_of_eq y.2.1 (mthreads md z n k p q wa ra B)
  have hpair : pairedFrom ((mQ md z n k p q wa ra B).instrs y.1.1) [] = true := by
    rw [minstrs hq1]
    exact blocks_paired (f := fun r => mblk md z p q (wa r y.1.1) (ra r y.1.1))
      (fun r l => mblk_paired md z p q _ _ l) _
  rcases paired_wait hpair ib with h0 | h0
  · simp at h0
  rw [mphase_eq md z n k p q wa ra B y.1.1 x.1.1 (posLabel (mQ md z n k p q wa ra B) y).bar y.1.2
    hq1 hp1] at h0 hph
  rcases Nat.lt_or_ge x.1.2 y.1.2 with h | hle
  · exact h
  · have hm := arrivePhase_mono ((mQ md z n k p q wa ra B).instrs x.1.1)
      (posLabel (mQ md z n k p q wa ra B) y).bar hle
    omega

/-- **Each `Cand.BarSW` edge of the lockstep interleaving of `mQ md z n k p q wa ra B` goes
forward** (every `md`, `z`, `n`, `k`, `p`, `q`, `wa`, `ra` and `B`; `lockN`, `m_sw_pos`). -/
theorem m_sw {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ}
    (a b : Fin (mT md z n k p q wa ra B).n) (h : (mT md z n k p q wa ra B).toCand.BarSW a b) :
    a < b := by
  obtain ⟨h1, h2, h3, h4, -⟩ := h
  show a.val < b.val
  exact Nat.lt_of_div_lt_div (c := n) (m_sw_pos
    (lockN (mQ md z n k p q wa ra B) (mthreads md z n k p q wa ra B) (mlen md z n k p q wa ra B) a)
    (lockN (mQ md z n k p q wa ra B) (mthreads md z n k p q wa ra B) (mlen md z n k p q wa ra B) b)
    h1 h2 h3 h4)

/-- **The lockstep candidate of every round program of `p` written and `q` read `z`-byte words
per worker and round with disjoint writes is a candidate every model allows** (B301; `md` 1 or 2,
every `z`, `n`, `k`, `p`, `q`, `wa`, `ra` and `B` such that each word `wa r i j` (`j < p`) and
`ra r i j` (`j < q`) of a round `r < k` and a worker `i < n` is a multiple of `z` whose `z`
bytes are below `B`, `0 < z`, and `mR z n k p q wa ra` has `DisjointWrites`, the premise of the
value theorems `m_ptx95_all`, `m_sc_all` and `m_hsa_all`; at the launch `ringL n`): it is in
`Frag.Cands` (`m_inb`, `m_placed`, `lin_cands`), SC-consistent (`m_sw`), allowed by the HSA model,
and allowed by PTX95 at every option, since no candidate of `Frag.Cands` with disjoint writes has
a data race (`m_noRace`, `tsc_ww`). -/
theorem m_lin_disj {md z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} (hmd : md = 1 ∨ md = 2)
    (hz : 0 < z) (hB : ∀ r < k, ∀ i < n, (∀ j < p, wa r i j % z = 0 ∧ wa r i j + z ≤ B) ∧
      ∀ j < q, ra r i j % z = 0 ∧ ra r i j + z ≤ B)
    (hD : (mR z n k p q wa ra).DisjointWrites) :
    Cands (mQ md z n k p q wa ra B) (ringL n) (mT md z n k p q wa ra B).toCand ∧
      (mT md z n k p q wa ra B).toCand.SCConsistent ∧
      (mT md z n k p q wa ra B).toCand.AMDConsistent ∧
      ∀ o, (mT md z n k p q wa ra B).toCand.Allowed o := by
  have hv : (mT md z n k p q wa ra B).Valid := ⟨fun _ _ h => h.1.1, fun _ _ h => h.1.1, m_sw⟩
  have hX : (mT md z n k p q wa ra B).toCand.SCConsistent :=
    (PTX.Interleaving.scConsistent_iff hv).2 ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩
  have hC : Cands (mQ md z n k p q wa ra B) (ringL n) (mT md z n k p q wa ra B).toCand :=
    lin_cands (m_placed md z n k p q wa ra B) (m_inb hz hB) _
      (lockN_po _ (mthreads md z n k p q wa ra B) (mlen md z n k p q wa ra B))
  exact ⟨hC, hX, hX.amdConsistent, fun o => tsc_ww o hv fun w w' ℓ _ _ hc hr =>
    m_noRace hmd hD hC o.fenceProxy o.causality ⟨w, w', ℓ, hc, hr⟩⟩

/-- **At `z = 0` the fragment program of a round program with an access is not in bounds** (every
`md`, `n`, `k`, `p`, `q`, `wa`, `ra` and `B` with `0 < n`, `0 < k`, and `0 < p` or `0 < q`): the thread `0` in the round `0` stores (`mst`) or loads (`mld`) a word of `0`
bytes, and `Litmus.InBoundsInstr` asks `1 ≤ size`. -/
theorem m_z0_not_inb {md n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} (hn : 0 < n) (hk : 0 < k)
    (hpq : 0 < p ∨ 0 < q) : ¬ (mQ md 0 n k p q wa ra B).InBounds := by
  intro h
  have ht : ((List.range k).flatMap fun r => mblk md 0 p q (wa r 0) (ra r 0)) ∈
      (mQ md 0 n k p q wa ra B).threads := List.mem_map.2 ⟨0, List.mem_range.2 hn, rfl⟩
  rcases hpq with hp | hq
  · have h0 := h _ ht _ (List.mem_flatMap.2 ⟨0, List.mem_range.2 hk, List.mem_of_getElem?
      (mblk_st_at (z := 0) (q := q) (a := wa 0 0) (b := ra 0 0) (md := md) hp)⟩)
    simp [Litmus.InBoundsInstr, mst] at h0
  · have h0 := h _ ht _ (List.mem_flatMap.2 ⟨0, List.mem_range.2 hk, List.mem_of_getElem?
      (mblk_ld_at (z := 0) (p := p) (a := wa 0 0) (b := ra 0 0) (md := md) hq)⟩)
    simp [Litmus.InBoundsInstr, mld] at h0

/-- **At `z = 0` there is no witness: `Frag.Cands` of the fragment program of a round program with
an access is empty** (every `md`, `n`, `k`, `p`, `q`, `wa`, `ra`, `B`, launch `L` and candidate
`X` with `0 < n`, `0 < k`, and `0 < p` or `0 < q`): `Frag.Cands` asks
`Litmus.InBounds` (`m_z0_not_inb`). So `m_lin_disj` needs its premise `0 < z`, and the theorems
of every candidate (`m_embed`, `m_bar`, `m_hsa`, `m_ptx95_all`, `m_sc_all`, `m_hsa_all`,
`m_rfFree`, `m_noRace`) apply at `z = 0` to no candidate. -/
theorem m_z0_noCands {md n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {B : ℕ} (hn : 0 < n) (hk : 0 < k)
    (hpq : 0 < p ∨ 0 < q) (L : Launch) (X : PTX.Cand) : ¬ Cands (mQ md 0 n k p q wa ra B) L X :=
  fun h => m_z0_not_inb hn hk hpq h.2.1

/-! ## Instances and a control -/

/-- The words the worker `i` of the two-worker instance writes in the round `r`:
`16 * r + 8 * i` and `16 * r + 8 * i + 4`. -/
abbrev wa2 : ℕ → ℕ → ℕ → ℕ := fun r i j => 16 * r + 8 * i + 4 * j

/-- The words the worker `i` of the two-worker instance reads in the round `r`: the other
worker's two. -/
abbrev ra2 : ℕ → ℕ → ℕ → ℕ := fun r i j => 16 * r + 8 * (1 - i) + 4 * j

/-- The byte the worker `i` of the three-worker instance writes in the round `r`: `3 * r + i`. -/
abbrev wa1 : ℕ → ℕ → ℕ → ℕ := fun r i _ => 3 * r + i

/-- The bytes the worker `i` of the three-worker instance reads in the round `r`: the next two
workers'. -/
abbrev ra1 : ℕ → ℕ → ℕ → ℕ := fun r i j => 3 * r + (i + 1 + j) % 3

/-- **Two instances of different sizes have runs** (`m_lin_disj` at `ringL n`, with
`DisjointWrites` from `m_disj`): two workers, two rounds, two four-byte words written and two
read per worker and round (`wa2`, `ra2`, 32 bytes), and three workers, one round, one byte written
and two read (`wa1`, `ra1`, 3 bytes). The lockstep candidates of `mQ 1` at both are in `Frag.Cands`,
SC-consistent and allowed by PTX95 at every option, and those of `mQ 2` are in `Frag.Cands` and
allowed by the HSA model, so `m_ptx95_all`, `m_sc_all` and `m_hsa_all` each have a candidate that
meets their premises at both. -/
theorem m_runs :
    (Cands (mQ 1 4 2 2 2 2 wa2 ra2 32) (ringL 2) (mT 1 4 2 2 2 2 wa2 ra2 32).toCand ∧
      (mT 1 4 2 2 2 2 wa2 ra2 32).toCand.SCConsistent ∧
      ∀ o, (mT 1 4 2 2 2 2 wa2 ra2 32).toCand.Allowed o) ∧
    (Cands (mQ 1 1 3 1 1 2 wa1 ra1 3) (ringL 3) (mT 1 1 3 1 1 2 wa1 ra1 3).toCand ∧
      (mT 1 1 3 1 1 2 wa1 ra1 3).toCand.SCConsistent ∧
      ∀ o, (mT 1 1 3 1 1 2 wa1 ra1 3).toCand.Allowed o) ∧
    (Cands (mQ 2 4 2 2 2 2 wa2 ra2 32) (ringL 2) (mT 2 4 2 2 2 2 wa2 ra2 32).toCand ∧
      (mT 2 4 2 2 2 2 wa2 ra2 32).toCand.AMDConsistent) ∧
    (Cands (mQ 2 1 3 1 1 2 wa1 ra1 3) (ringL 3) (mT 2 1 3 1 1 2 wa1 ra1 3).toCand ∧
      (mT 2 1 3 1 1 2 wa1 ra1 3).toCand.AMDConsistent) := by
  have h2 : (mR 4 2 2 2 2 wa2 ra2).DisjointWrites := m_disj fun r _ i _ i' _ j _ j' _ h => by
    simp only [ne_eq, Prod.mk.injEq, not_and_or] at h
    show 16 * r + 8 * i + 4 * j + 4 ≤ 16 * r + 8 * i' + 4 * j' ∨
      16 * r + 8 * i' + 4 * j' + 4 ≤ 16 * r + 8 * i + 4 * j
    omega
  have h3 : (mR 1 3 1 1 2 wa1 ra1).DisjointWrites := m_disj fun r _ i _ i' _ j hj j' hj' h => by
    simp only [ne_eq, Prod.mk.injEq, not_and_or] at h
    show 3 * r + i + 1 ≤ 3 * r + i' ∨ 3 * r + i' + 1 ≤ 3 * r + i
    omega
  have b2 : ∀ r < 2, ∀ i < 2, (∀ j < 2, wa2 r i j % 4 = 0 ∧ wa2 r i j + 4 ≤ 32) ∧
      ∀ j < 2, ra2 r i j % 4 = 0 ∧ ra2 r i j + 4 ≤ 32 := by decide
  have b3 : ∀ r < 1, ∀ i < 3, (∀ j < 1, wa1 r i j % 1 = 0 ∧ wa1 r i j + 1 ≤ 3) ∧
      ∀ j < 2, ra1 r i j % 1 = 0 ∧ ra1 r i j + 1 ≤ 3 := by decide
  obtain ⟨c1, x1, -, p1⟩ := m_lin_disj (md := 1) (B := 32) (.inl rfl) (by decide) b2 h2
  obtain ⟨c2, x2, -, p2⟩ := m_lin_disj (md := 1) (B := 3) (.inl rfl) Nat.one_pos b3 h3
  obtain ⟨c3, -, a3, -⟩ := m_lin_disj (md := 2) (B := 32) (.inr rfl) (by decide) b2 h2
  obtain ⟨c4, -, a4, -⟩ := m_lin_disj (md := 2) (B := 3) (.inr rfl) Nat.one_pos b3 h3
  exact ⟨⟨c1, x1, p1⟩, ⟨c2, x2, p2⟩, ⟨c3, a3⟩, ⟨c4, a4⟩⟩

/-- The words of the control: the worker `i` writes `4 * i + 2 * j` for its word `j`, so its two
words overlap at two bytes. -/
abbrev waO : ℕ → ℕ → ℕ → ℕ := fun _ i j => 4 * i + 2 * j

/-- **The control: where two words of one worker overlap, `DisjointWrites` fails** (one worker,
one round, two four-byte words written at `0` and `2`, one read at any `ra`): the bytes `2` and
`3` are written twice in the round, so neither `m_disj`'s premise nor the value theorems' and
`m_lin_disj`'s premise `DisjointWrites` holds. -/
theorem m_overlap (ra : ℕ → ℕ → ℕ → ℕ) : ¬ (mR 4 1 1 2 1 waO ra).DisjointWrites := fun h => by
  have h0 := h 0 Nat.one_pos
  revert h0
  show ¬ ((List.range 1).flatMap fun i =>
    (List.range (4 * 2)).map fun t => waO 0 i (t / 4) + t % 4).Nodup
  decide

/-- **`m_z0_noCands` at the sizes of `m_runs`, at `z = 0`**: two workers, two rounds, two words
written and two read per worker and round (`wa2`, `ra2`, 32 bytes, CTA barriers), and three
workers, one round, one word written and two read (`wa1`, `ra1`, 3 bytes, fenced barriers): no
launch and no candidate is in `Frag.Cands`. -/
theorem m_z0_runs : (∀ L X, ¬ Cands (mQ 1 0 2 2 2 2 wa2 ra2 32) L X) ∧
    ∀ L X, ¬ Cands (mQ 2 0 3 1 1 2 wa1 ra1 3) L X :=
  ⟨m_z0_noCands (by norm_num) (by norm_num) (.inl (by norm_num)),
    m_z0_noCands (by norm_num) (by norm_num) (.inl (by norm_num))⟩

/-! ## Instances whose counts and word size depend on the round and the worker (B301)

The `v` theorems at two round programs of different sizes whose counts, and at the second the
word sizes, differ between workers or rounds. The value and race conclusions below are over every
candidate there is; GPUCoreTest/RoundsVar.lean's `v_runs` exhibits at each a candidate in
`Frag.Cands` that every model allows (`v_lin_disj`), the lockstep witness `m_lin_disj` being at
constant counts only. -/

/-- The word size of the first instance: one byte. -/
abbrev zA : ℕ → ℕ → ℕ := fun _ _ => 1

/-- The words the worker `i` of the first instance writes in every round: `i + 1` of them. -/
abbrev pA : ℕ → ℕ → ℕ := fun _ i => i + 1

/-- The words every worker of the first instance reads in the round `r`: `r + 1` of them. -/
abbrev qA : ℕ → ℕ → ℕ := fun r _ => r + 1

/-- The word `j` the worker `i` of the first instance writes: the byte `2 * i + j`. -/
abbrev waA : ℕ → ℕ → ℕ → ℕ := fun _ i j => 2 * i + j

/-- The word `j` the worker `i` of the first instance reads: the byte `2 * (1 - i) + j`, the other
worker's. -/
abbrev raA : ℕ → ℕ → ℕ → ℕ := fun _ i j => 2 * (1 - i) + j

/-- The word size of the worker `i` of the second instance: `i + 1` bytes. -/
abbrev zB : ℕ → ℕ → ℕ := fun _ i => i + 1

/-- The words the worker `i` of the second instance reads: `i` of them. -/
abbrev qB : ℕ → ℕ → ℕ := fun _ i => i

/-- The word the worker `i` of round 192's second instance writes: at `3 * i`, so that the
two-byte word of the worker `1` at the byte `3` is not aligned (GPUCoreTest/RoundsVar.lean's
`v_misaligned_noCands`). -/
abbrev waB : ℕ → ℕ → ℕ → ℕ := fun _ i _ => 3 * i

/-- The word `j` the worker `i` of the second instance reads: at `3 * j`. -/
abbrev raB : ℕ → ℕ → ℕ → ℕ := fun _ _ j => 3 * j

/-- The word the worker `i` of the second instance writes (since round 193): at `i * (i + 1)`, the
bytes `0`, `2` and `6`, each a multiple of the worker's word size `i + 1`. -/
abbrev waV : ℕ → ℕ → ℕ → ℕ := fun _ i _ => i * (i + 1)

/-- **The `v` theorems at two workers and two rounds whose counts differ** (`zA`, `pA`, `qA`, `waA`,
`raA`, 4 bytes): the worker `i` writes `i + 1` one-byte words in every round (bytes `0`, and `2`
and `3`), every worker reads `r + 1` in the round `r`. The writes are disjoint (`v_disj`), so every
candidate of `Frag.Cands` of `vQ 1` that PTX95 allows or that is SC-consistent, and every
HSA-consistent candidate of `vQ 2`, embeds `vR zA 2 2 pA qA waA raA` with each barrier
synchronizing and the round value (`v_ptx95_all`, `v_sc_all`, `v_hsa_all`), and no candidate of
either has a data race (`v_noRace`). GPUCoreTest/RoundsVar.lean's `v_runs` exhibits a candidate
at `ringL 2` that every model allows. -/
theorem v_instA :
    pA 0 0 ≠ pA 0 1 ∧ qA 0 0 ≠ qA 1 0 ∧ (vR zA 2 2 pA qA waA raA).DisjointWrites ∧
    (∀ L X, Cands (vQ 1 zA 2 2 pA qA waA raA 4) L X → ∀ o, X.Allowed o →
      ∃ f, CandEmbeds (vR zA 2 2 pA qA waA raA) X f ∧
        (∀ x y, (vR zA 2 2 pA qA waA raA).Bar x y → X.BarSW (f x) (f y)) ∧
        XValue X f (X.SW o.fenceProxy)) ∧
    (∀ L X, Cands (vQ 1 zA 2 2 pA qA waA raA 4) L X → X.SCConsistent →
      ∃ f, CandEmbeds (vR zA 2 2 pA qA waA raA) X f ∧
        (∀ x y, (vR zA 2 2 pA qA waA raA).Bar x y → X.BarSW (f x) (f y)) ∧
        XValue X f fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b) ∧
    (∀ L X, Cands (vQ 2 zA 2 2 pA qA waA raA 4) L X → X.AMDConsistent →
      ∃ f, CandEmbeds (vR zA 2 2 pA qA waA raA) X f ∧
        (∀ x y, (vR zA 2 2 pA qA waA raA).Bar x y → X.HsaBarSync (f x) (f y)) ∧
        XValue X f fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b) ∧
    ∀ md, (md = 1 ∨ md = 2) → ∀ L X, Cands (vQ md zA 2 2 pA qA waA raA 4) L X →
      ∀ fp cs, ¬ X.DataRace fp cs := by
  have hD : (vR zA 2 2 pA qA waA raA).DisjointWrites :=
    v_disj fun r _ i hi i' hi' j hj j' hj' h => by
      simp only [ne_eq, Prod.mk.injEq, not_and_or] at h
      have h1 : j < i + 1 := hj
      have h2 : j' < i' + 1 := hj'
      show 2 * i + j + 1 ≤ 2 * i' + j' ∨ 2 * i' + j' + 1 ≤ 2 * i + j
      omega
  exact ⟨by decide, by decide, hD, fun L X hC o hA => v_ptx95_all hD hC hA,
    fun L X hC hX => v_sc_all hD hC hX, fun L X hC hX => v_hsa_all hD hC hX,
    fun md hmd L X hC fp cs => v_noRace hmd hD hC fp cs⟩

/-- **The `v` theorems at three workers and one round whose word sizes and counts differ** (`zB`,
one written word, `qB`, `waV`, `raB`, 9 bytes; since round 193 at `waV`): the worker `i` writes one
word of `i + 1` bytes at `i * (i + 1)` (bytes `0`, `2` and `3`, `6` to `8`) and reads `i` words of
`i + 1` bytes at `0` and `3`, every word aligned and below 9. The writes are disjoint, so the
conclusions of `v_ptx95_all`, `v_sc_all`, `v_hsa_all` and `v_noRace` hold at every candidate of
`vQ 1` and `vQ 2` as in `v_instA`; GPUCoreTest/RoundsVar.lean's `v_runs` exhibits one at
`ringL 3` that every model allows. Round 193 stated this as `v_instB`; since round 194 `v_instB` is again round 192's statement at the misaligned `waB`, which holds by vacuity
(GPUCoreTest/RoundsVar.lean's `v_instB` and `v_misaligned_noCands`). -/
theorem v_instBa :
    zB 0 0 ≠ zB 0 1 ∧ qB 0 0 ≠ qB 0 1 ∧
    (vR zB 3 1 (fun _ _ => 1) qB waV raB).DisjointWrites ∧
    (∀ L X, Cands (vQ 1 zB 3 1 (fun _ _ => 1) qB waV raB 9) L X → ∀ o, X.Allowed o →
      ∃ f, CandEmbeds (vR zB 3 1 (fun _ _ => 1) qB waV raB) X f ∧
        (∀ x y, (vR zB 3 1 (fun _ _ => 1) qB waV raB).Bar x y → X.BarSW (f x) (f y)) ∧
        XValue X f (X.SW o.fenceProxy)) ∧
    (∀ L X, Cands (vQ 1 zB 3 1 (fun _ _ => 1) qB waV raB 9) L X → X.SCConsistent →
      ∃ f, CandEmbeds (vR zB 3 1 (fun _ _ => 1) qB waV raB) X f ∧
        (∀ x y, (vR zB 3 1 (fun _ _ => 1) qB waV raB).Bar x y → X.BarSW (f x) (f y)) ∧
        XValue X f fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b) ∧
    (∀ L X, Cands (vQ 2 zB 3 1 (fun _ _ => 1) qB waV raB 9) L X → X.AMDConsistent →
      ∃ f, CandEmbeds (vR zB 3 1 (fun _ _ => 1) qB waV raB) X f ∧
        (∀ x y, (vR zB 3 1 (fun _ _ => 1) qB waV raB).Bar x y → X.HsaBarSync (f x) (f y)) ∧
        XValue X f fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b) ∧
    ∀ md, (md = 1 ∨ md = 2) → ∀ L X, Cands (vQ md zB 3 1 (fun _ _ => 1) qB waV raB 9) L X →
      ∀ fp cs, ¬ X.DataRace fp cs := by
  have hD : (vR zB 3 1 (fun _ _ => 1) qB waV raB).DisjointWrites := show ∀ r < 1,
    ((List.range 3).flatMap ((vR zB 3 1 (fun _ _ => 1) qB waV raB).writes r)).Nodup by decide
  exact ⟨by decide, by decide, hD, fun L X hC o hA => v_ptx95_all hD hC hA,
    fun L X hC hX => v_sc_all hD hC hX, fun L X hC hX => v_hsa_all hD hC hX,
    fun md hmd L X hC fp cs => v_noRace hmd hD hC fp cs⟩

/-! ## Every round program over `ℕ` (B301) -/

/-- The round program `vR` at one-byte words with the counts and the locations of a round program
`P` over `ℕ`: the worker `i` writes `(P.writes r i).length` and reads `(P.reads r i).length` words
in the round `r`, its word `j` there `P`'s location `j`. -/
abbrev sR (P : Rounds ℕ) : Rounds ℕ :=
  vR (fun _ _ => 1) P.workers P.rounds (fun r i => (P.writes r i).length)
    (fun r i => (P.reads r i).length) (fun r i j => (P.writes r i).getD j 0)
    (fun r i j => (P.reads r i).getD j 0)

/-- The fragment program `vQ md` of `sR P` with `B` bytes. -/
abbrev sQ (md : ℕ) (P : Rounds ℕ) (B : ℕ) : Litmus :=
  vQ md (fun _ _ => 1) P.workers P.rounds (fun r i => (P.writes r i).length)
    (fun r i => (P.reads r i).length) (fun r i j => (P.writes r i).getD j 0)
    (fun r i j => (P.reads r i).getD j 0) B

/-- **Every round program over `ℕ` is `vR` at one-byte words with its own counts** (every `P`, no
premise on the counts at any round or worker): `sR P = P`, by `range_getD` at each `P.writes r i`
and `P.reads r i`. -/
theorem vR_self (P : Rounds ℕ) : sR P = P :=
  congrArg₂ (Rounds.mk P.workers P.rounds)
    (funext fun r => funext fun i => range_getD (P.writes r i))
    (funext fun r => funext fun i => range_getD (P.reads r i))

/-- **Every candidate of the one-byte fragment program of every round program over `ℕ` embeds it**
(B301; every `P : Rounds ℕ`, whatever its counts at each round and worker, `md` 1 or 2, byte count
`B`, and candidate whose labels and program order are those of `Frag.Cands` of `sQ md P B` at the
positions `pos`): `v_embed` at `vR_self`. -/
theorem v_embed_self (P : Rounds ℕ) {md B : ℕ} (hmd : md = 1 ∨ md = 2) {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (sQ md P B)) (hlab : ∀ e, X.lab e = posLabel (sQ md P B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) :
    ∃ f, CandEmbeds P X f := by
  rw [← vR_self P]
  exact ⟨_, v_embed hmd pos hlab hpo⟩

/-- **The round value and race freedom at every candidate of the one-byte fragment program of every
round program over `ℕ` with disjoint writes** (B301; every `P : Rounds ℕ` with `DisjointWrites`,
whatever its counts, and `B`): every candidate in `Frag.Cands` of `sQ 1 P B` that PTX95 allows or
that is SC-consistent, and every HSA-consistent candidate of `sQ 2 P B`, embeds `P` with each
barrier synchronizing and the round value, and no candidate of `sQ 1 P B` or `sQ 2 P B` has a data
race: `v_ptx95_all`, `v_sc_all`, `v_hsa_all` and `v_noRace` at `vR_self`. A candidate that every
model allows, whatever the counts, is GPUCoreTest/RoundsVar.lean's `s_lin_disj`. -/
theorem v_self_all (P : Rounds ℕ) {B : ℕ} (hD : P.DisjointWrites) :
    (∀ L X, Cands (sQ 1 P B) L X → ∀ o, X.Allowed o →
      ∃ f, CandEmbeds P X f ∧ (∀ x y, P.Bar x y → X.BarSW (f x) (f y)) ∧
        XValue X f (X.SW o.fenceProxy)) ∧
    (∀ L X, Cands (sQ 1 P B) L X → X.SCConsistent →
      ∃ f, CandEmbeds P X f ∧ (∀ x y, P.Bar x y → X.BarSW (f x) (f y)) ∧
        XValue X f fun a b => X.Com a b ∨ X.BarSW a b ∨ X.sc a b) ∧
    (∀ L X, Cands (sQ 2 P B) L X → X.AMDConsistent →
      ∃ f, CandEmbeds P X f ∧ (∀ x y, P.Bar x y → X.HsaBarSync (f x) (f y)) ∧
        XValue X f fun a b => X.HsaSSO a b ∨ X.HsaBarSync a b) ∧
    ∀ md, (md = 1 ∨ md = 2) → ∀ L X, Cands (sQ md P B) L X → ∀ fp cs, ¬ X.DataRace fp cs := by
  rw [← vR_self P] at hD
  refine ⟨fun L X hC o hA => ?_, fun L X hC hX => ?_, fun L X hC hX => ?_,
    fun md hmd L X hC fp cs => v_noRace hmd hD hC fp cs⟩
  · rw [← vR_self P]
    exact v_ptx95_all hD hC hA
  · rw [← vR_self P]
    exact v_sc_all hD hC hX
  · rw [← vR_self P]
    exact v_hsa_all hD hC hX

/-! ## Round programs with the counts in range only -/

/-- **The lockstep candidate of the one-byte fragment program of a round program over `ℕ` with the
counts `p` and `q` in range, its locations there below `B` and disjoint writes is in `Frag.Cands`,
allowed by every model, and embeds the round program** (every `P : Rounds ℕ`, `p`,
`q`, `B` and `md` 1 or 2 such that `(P.writes r i).length = p`, `(P.reads r i).length = q` and
each location of `P.writes r i` and `P.reads r i` is below `B` at every `r < P.rounds` and
`i < P.workers`, any lists out of range, and `P` has `DisjointWrites`; at the launch
`ringL P.workers`): `m_lin_disj` at `z = 1` (the round program `mR` at `z = 1` has `P`'s writes
in range, `mR_at`) and `m_embed_of_counts` at that candidate. -/
theorem m_counts_lin (P : Rounds ℕ) {p q B md : ℕ} (hmd : md = 1 ∨ md = 2)
    (hw : ∀ r < P.rounds, ∀ i < P.workers, (P.writes r i).length = p)
    (hr : ∀ r < P.rounds, ∀ i < P.workers, (P.reads r i).length = q)
    (hB : ∀ r < P.rounds, ∀ i < P.workers, (∀ ℓ ∈ P.writes r i, ℓ < B) ∧ ∀ ℓ ∈ P.reads r i, ℓ < B)
    (hD : P.DisjointWrites) :
    Cands (mQ md 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
        (fun r i j => (P.reads r i).getD j 0) B) (ringL P.workers)
        (mT md 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
          (fun r i j => (P.reads r i).getD j 0) B).toCand ∧
      (mT md 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
        (fun r i j => (P.reads r i).getD j 0) B).toCand.SCConsistent ∧
      (mT md 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
        (fun r i j => (P.reads r i).getD j 0) B).toCand.AMDConsistent ∧
      (∀ o, (mT md 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
        (fun r i j => (P.reads r i).getD j 0) B).toCand.Allowed o) ∧
      ∃ f, CandEmbeds P (mT md 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
        (fun r i j => (P.reads r i).getD j 0) B).toCand f := by
  have hB' : ∀ r < P.rounds, ∀ i < P.workers,
      (∀ j < p, (P.writes r i).getD j 0 % 1 = 0 ∧ (P.writes r i).getD j 0 + 1 ≤ B) ∧
        ∀ j < q, (P.reads r i).getD j 0 % 1 = 0 ∧ (P.reads r i).getD j 0 + 1 ≤ B :=
    fun r hr' i hi => ⟨fun j hj => ⟨Nat.mod_one _, by
        rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem (by rw [hw r hr' i hi]; exact hj),
          Option.getD_some]
        exact (hB r hr' i hi).1 _ (List.getElem_mem _)⟩,
      fun j hj => ⟨Nat.mod_one _, by
        rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem (by rw [hr r hr' i hi]; exact hj),
          Option.getD_some]
        exact (hB r hr' i hi).2 _ (List.getElem_mem _)⟩⟩
  have hD' : (mR 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
      (fun r i j => (P.reads r i).getD j 0)).DisjointWrites := fun r hr' => by
    show ((List.range P.workers).flatMap ((mR 1 P.workers P.rounds p q
      (fun r i j => (P.writes r i).getD j 0) (fun r i j => (P.reads r i).getD j 0)).writes r)).Nodup
    rw [List.flatMap_congr fun i hi => (mR_at P (q := q)).1 (hw r hr' i (List.mem_range.1 hi))]
    exact hD r hr'
  obtain ⟨hC, hX, hA, hO⟩ := m_lin_disj hmd Nat.one_pos hB' hD'
  refine ⟨hC, hX, hA, hO, ?_⟩
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := hC
  exact m_embed_of_counts P hw hr hmd pos hlab hpo

/-- The two-worker instance of `m_counts_runs`: two rounds; in the round `r < 2` the worker `i < 2`
writes the byte `2 * r + i` and reads the other worker's, `2 * r + (1 - i)`; out of range the
lists are empty. -/
def cP2 : Rounds ℕ where
  workers := 2
  rounds := 2
  writes r i := if r < 2 ∧ i < 2 then [2 * r + i] else []
  reads r i := if r < 2 ∧ i < 2 then [2 * r + (1 - i)] else []

/-- The three-worker instance of `m_counts_runs`: one round; in it the worker `i < 3` writes the
byte `i` and reads the next two workers', `(i + 1) % 3` and `(i + 2) % 3`; out of range each
worker writes two bytes and reads one. -/
def cP3 : Rounds ℕ where
  workers := 3
  rounds := 1
  writes r i := if r < 1 ∧ i < 3 then [i] else [0, 1]
  reads r i := if r < 1 ∧ i < 3 then [(i + 1) % 3, (i + 2) % 3] else [0]

/-- **Two round programs of different sizes whose counts are the same in range only have a
candidate in `Frag.Cands` that embeds them** (`m_counts_lin`): `cP2` (two workers,
two rounds, one byte written and one read in range, none out of range, 4 bytes) and `cP3` (three
workers, one round, one byte written and two read in range, two written and one read out of
range, 3 bytes). At each, no count `p` is the length of every `writes r i`, so the statement of
`m_embed_of_counts` before round 191 (the example at the end of the file) does not apply, and at
`md` 1 and 2 the lockstep candidate of the one-byte program is in `Frag.Cands`, SC-consistent,
allowed by the HSA model and by PTX95 at every option, and embeds the round program. -/
theorem m_counts_runs :
    ((∀ p, ¬ ∀ r i, (cP2.writes r i).length = p) ∧ ∀ md, md = 1 ∨ md = 2 → ∃ X : PTX.Cand,
      Cands (mQ md 1 2 2 1 1 (fun r i j => (cP2.writes r i).getD j 0)
        (fun r i j => (cP2.reads r i).getD j 0) 4) (ringL 2) X ∧ X.SCConsistent ∧
      X.AMDConsistent ∧ (∀ o, X.Allowed o) ∧ ∃ f, CandEmbeds cP2 X f) ∧
    ((∀ p, ¬ ∀ r i, (cP3.writes r i).length = p) ∧ ∀ md, md = 1 ∨ md = 2 → ∃ X : PTX.Cand,
      Cands (mQ md 1 3 1 1 2 (fun r i j => (cP3.writes r i).getD j 0)
        (fun r i j => (cP3.reads r i).getD j 0) 3) (ringL 3) X ∧ X.SCConsistent ∧
      X.AMDConsistent ∧ (∀ o, X.Allowed o) ∧ ∃ f, CandEmbeds cP3 X f) :=
  ⟨⟨fun p h => absurd ((h 0 0).trans (h 2 0).symm) (by decide), fun md hmd =>
      ⟨_, m_counts_lin cP2 (p := 1) (q := 1) (B := 4) hmd (by decide) (by decide) (by decide)
        (show ∀ r < 2, ((List.range 2).flatMap (cP2.writes r)).Nodup by decide)⟩⟩,
    ⟨fun p h => absurd ((h 0 0).trans (h 1 0).symm) (by decide), fun md hmd =>
      ⟨_, m_counts_lin cP3 (p := 1) (q := 2) (B := 3) hmd (by decide) (by decide) (by decide)
        (show ∀ r < 1, ((List.range 3).flatMap (cP3.writes r)).Nodup by decide)⟩⟩⟩

/-! ## The statement of `m_embed_of_counts` before round 191 (B301) -/

-- `m_embed_of_counts` with the counts at every `r` and `i`
example (P : Rounds ℕ) {p q : ℕ} (hw : ∀ r i, (P.writes r i).length = p)
    (hr : ∀ r i, (P.reads r i).length = q) {md B : ℕ} (hmd : md = 1 ∨ md = 2) {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (mQ md 1 P.workers P.rounds p q (fun r i j => (P.writes r i).getD j 0)
      (fun r i j => (P.reads r i).getD j 0) B))
    (hlab : ∀ e, X.lab e = posLabel (mQ md 1 P.workers P.rounds p q
      (fun r i j => (P.writes r i).getD j 0) (fun r i j => (P.reads r i).getD j 0) B) (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) :
    ∃ f, CandEmbeds P X f :=
  m_embed_of_counts P (fun r _ i _ => hw r i) (fun r _ i _ => hr r i) hmd pos hlab hpo

/-! ## `blk_inj` and `moff_lt`, deleted in round 192

The proof of `m_embed` used them; since round 192 `m_embed` is `v_embed` at constant counts,
whose proof uses `bl_inj` instead, and they had no other use. Their statements of 4de5a16c, since
round 193 as `bl_inj` at rounds of `S` instructions (`blocks_length`) and `voff_lt` at constant
counts. -/

-- `blk_inj`: the block and offset of a number are unique
example {S q q' o o' : ℕ} (ho : o < S) (ho' : o' < S) (h : q * S + o = q' * S + o') :
    q = q' ∧ o = o' :=
  have e := blocks_length (fun _ => List.replicate S (Instr.arrive 0))
    fun _ => List.length_replicate
  bl_inj (fun _ => List.replicate S (Instr.arrive 0)) (by simpa using ho) (by simpa using ho')
    (by rw [e, e]; exact h)

-- `moff_lt`: the offsets are below the length of a round when the barrier has an instruction
example {z n k p q : ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ} {s : ℕ} (hs : 1 ≤ s)
    (x : (mR z n k p q wa ra).Ev) : moff s x < p + q + 2 * s :=
  lt_of_eq_of_lt (by rcases x with ⟨r, i, j | u | u | j | u | u⟩ <;> rfl)
    (voff_lt (z := fun _ _ => z) (p := fun _ _ => p) (q := fun _ _ => q) (wa := wa) (ra := ra) hs
      x.1 x.2.1 x.2.2)

end GPUCore.Par.Rounds.FragTest
