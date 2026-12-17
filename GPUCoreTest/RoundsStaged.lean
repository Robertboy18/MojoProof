module

public import GPUCoreTest.RoundsBlock
public import TorchLean.CUDA.Kernel.Matmul.Staged

/-! # TorchLean's block programs with round-and-lane staged writes on the machine (F1, B301)

TorchLean's block semantics (`TorchLean.Kernel.Block.Program.runBlock`,
.lake/packages/TorchLean/TorchLean/CUDA/Kernel/Block.lean) runs a round as: every lane stages its
writes into shared storage (`Stage.run`, a function of the round and the thread index only, not of
the lane's state), the writes must be disjoint and inside the arrays (`DisjointWrites`, otherwise
the block is `undefined`), then every lane steps reading the storage the writes leave; that a
barrier publishes the writes is assumed there. This module states, for every block program whose
stage writes of the round `r` and lane `ℓ` are a list `W r ℓ` and whose steps read the shared keys
`rd r ℓ`, that every execution the GPU contracts allow gives each read the value TorchLean's
storage holds when the steps of its round read: the abstract machine's round value theorem
(GPUCoreTest/RoundsMulti.lean's `v_self_all`) at the contracts' instances, PTX95 and the HSA
model, not a theorem of its own about one GPU. TorchLean's two-round shared copy
(GPUCoreTest/RoundsBlock.lean's `copyB`) and its staged matrix product (`Matmul.Staged`) are
instances.

* The class (`BlkOk lanes rounds E sizes W rd`): `lanes` lanes, `rounds` rounds, shared arrays of
  the lengths `sizes`, each at most `E`; each round's writes `blkW lanes W r` (the lanes' `W r ℓ`
  in lane order) are TorchLean-disjoint, and each read key is inside its array. Its round program
  `blkR` writes and reads the byte `a * E + i` for the key `(a, i)` (`blkLoc`); its fragment
  program is `sQ md (blkR ..) (sizes.length * E)`. `blkS r` is TorchLean's storage before the
  round `r` from the starting storage `junk`.
* `blk_val`: at every candidate in `Frag.Cands` with the round value (`XValue`) at a map `f` that
  embeds `blkR`, at the candidate's own values (`rfVal` from its reads-from, a write's value the
  storage after its round, `blkWv`), each write carries the value TorchLean's stage writes, and
  each read of the round `r` returns `blkS (r + 1)` at its key, the storage the steps of the round
  `r` read (`BlkVal`).
* `blk_all`: `RunsAt` (every candidate PTX95 allows at every option, every SC-consistent one and
  every HSA-consistent one embeds `blkR` with each barrier synchronizing and `BlkVal`; no data
  race; a candidate every model allows at `ringL lanes`), by `v_self_all` and `s_lin_disj`.
* The copy: `copy_blkOk` and `copy_blk` (every `n`, `m ≥ n`, block, inputs).
* The staged matrix product: `mm_blkOk`, `mm_val` (each step read of the left operand returns
  `Matmul.Staged.leftOf`, of the right one `rightOf`, the values `round_eq`'s step consumes) and
  `mm_hw` (every problem `Matmul.Staged.Representable` allows, every block below the tile count,
  every reader `Checked` at the problem's needs: `runBlock_eq`, the stage writes, and `RunsAt`
  with `mm_val`); `mm_insts` at two problem shapes (TorchLean's staged product has one tile size,
  `tileSize = 64`, so the two instances differ in shape, tiles and rounds).
* `blk_stale`, `copy_blk_stale` (the negative control): with the barriers removed, the graph of
  `blkR` in which no read reads from a write has the laws when no lane reads a byte it writes, and
  at it a read returns the starting storage, not TorchLean's; at the copy, `n = 2`.
  `copy_blk_frag` is the control at the vendors' executions: `sQ 0` of the copy's
  class program at `n = 2` has candidates in `Frag.Cands` that PTX95 allows at every option
  (`linSep`) and that are HSA-consistent and SC-consistent (`linTr`), at which the lane `0`'s read
  returns the storage `junk` TorchLean starts from (one state), while TorchLean's storage after the
  round holds `xs 1` there.

What is modelled and what is TorchLean's (B301 part (b)): the round program models the memory
steps (each staged write, each step read of a shared key) and the barrier steps between them.
Frag has byte values and no arithmetic: which writes a lane stages (`W r ℓ`, keys and values) is
TorchLean's `Stage.run` (`run_stage` for the matrix product, `copy_stage` for the copy), and what
a step computes from what it reads is TorchLean's (`eval_step`, `runBlock_eq`). Not proved here:
launches of more than one block at once (each block is its own CTA at `ringL lanes`), a stage
that reads shared storage, and the matrix product's control (each of its lanes reads slots it
writes itself, so the graph without barriers and without reads-from has not the laws).
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-! ## The class: rounds of staged writes and step reads -/

/-- The byte of the shared key `(a, i)` at arrays of at most `E` slots: `a * E + i`. -/
def blkLoc (E : ℕ) (k : ℕ × UInt64) : ℕ := k.1 * E + k.2.toNat

/-- The shared key of the byte `ℓ` at arrays of at most `E` slots: `(ℓ / E, ℓ % E)`. -/
def blkKey (E ℓ : ℕ) : ℕ × UInt64 := (ℓ / E, (ℓ % E).toUInt64)

/-- A key whose slot is below `E` is the key of its byte. -/
theorem blkKey_loc {E : ℕ} {k : ℕ × UInt64} (hk : k.2.toNat < E) : blkKey E (blkLoc E k) = k := by
  obtain ⟨a, i⟩ := k
  have hE : 0 < E := Nat.lt_of_le_of_lt (Nat.zero_le _) hk
  unfold blkKey blkLoc
  rw [show a * E + i.toNat = i.toNat + a * E from Nat.add_comm _ _, Nat.add_mul_div_right _ _ hE,
    Nat.div_eq_of_lt hk, Nat.zero_add, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt hk]
  exact congrArg (Prod.mk a) UInt64.ofNat_toNat

/-- Keys whose slots are below `E` with one byte are equal. -/
theorem blkLoc_inj {E : ℕ} {k k' : ℕ × UInt64} (hk : k.2.toNat < E) (hk' : k'.2.toNat < E)
    (h : blkLoc E k = blkLoc E k') : k = k' := by
  rw [← blkKey_loc hk, ← blkKey_loc hk', h]

/-- The byte of a key in one of `N` arrays of at most `E` slots is below `N * E`. -/
theorem blkLoc_bound {E N : ℕ} {k : ℕ × UInt64} (h1 : k.1 < N) (h2 : k.2.toNat < E) :
    blkLoc E k < N * E := by
  unfold blkLoc
  have := Nat.mul_le_mul_right E (show k.1 + 1 ≤ N from h1)
  rw [Nat.add_mul, Nat.one_mul] at this
  omega

/-- The writes of the round `r`: the lanes' writes `W r ℓ`, in lane order, as `Program.round`
applies them. -/
def blkW {α : Type} (lanes : ℕ) (W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)) (r : ℕ) :
    List (TorchLean.Kernel.Block.Write α) :=
  ((List.range lanes).map (W r)).flatten

/-- A write of the round `r` is one of a lane's. -/
theorem blkW_mem {α : Type} {lanes : ℕ} {W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)}
    {r : ℕ} {w : TorchLean.Kernel.Block.Write α} :
    w ∈ blkW lanes W r ↔ ∃ i < lanes, w ∈ W r i := by
  unfold blkW
  rw [List.mem_flatten]
  constructor
  · rintro ⟨l, hl, hw⟩
    obtain ⟨i, hi, rfl⟩ := List.mem_map.1 hl
    exact ⟨i, List.mem_range.1 hi, hw⟩
  · rintro ⟨i, hi, hw⟩
    exact ⟨W r i, List.mem_map.2 ⟨i, List.mem_range.2 hi, rfl⟩, hw⟩

/-- **TorchLean's shared storage before the round `r`** from the starting storage `junk`: each
round applies its writes (`Program.round`). -/
def blkS {α : Type} (lanes : ℕ) (W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α))
    (junk : TorchLean.Kernel.Block.Shared α) : ℕ → TorchLean.Kernel.Block.Shared α
  | 0 => junk
  | r + 1 => TorchLean.Kernel.Block.apply (blkS lanes W junk r) (blkW lanes W r)

theorem blkS_succ {α : Type} (lanes : ℕ) (W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α))
    (junk : TorchLean.Kernel.Block.Shared α) (r : ℕ) :
    blkS lanes W junk (r + 1) = TorchLean.Kernel.Block.apply (blkS lanes W junk r) (blkW lanes W r) :=
  rfl

/-- **A key no round writes keeps its value**: when no round from `a` to `a + d - 1` writes the key
`(ka, ki)`, the storage before the round `a + d` holds there what it held before the round `a`. -/
theorem blkS_keep {α : Type} {lanes : ℕ} {W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)}
    {junk : TorchLean.Kernel.Block.Shared α} {ka : ℕ} {ki : UInt64} {a : ℕ} :
    ∀ d, (∀ r, a ≤ r → r < a + d → ∀ w ∈ blkW lanes W r, (w.1, w.2.1) ≠ (ka, ki)) →
      blkS lanes W junk (a + d) ka ki = blkS lanes W junk a ka ki
  | 0, _ => rfl
  | d + 1, h => by
    rw [show a + (d + 1) = a + d + 1 from rfl, blkS_succ,
      TorchLean.Kernel.Block.apply_other _ _ (h (a + d) (Nat.le_add_right a d) (by omega)),
      blkS_keep d fun r h1 h2 => h r h1 (by omega)]

/-- **The round program of the class**: `lanes` workers, `rounds` rounds; the worker `ℓ` writes in
the round `r` the bytes of the keys of `W r ℓ` and reads those of `rd r ℓ`, in order. -/
def blkR {α : Type} (lanes rounds E : ℕ) (W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α))
    (rd : ℕ → ℕ → List (ℕ × UInt64)) : Rounds ℕ where
  workers := lanes
  rounds := rounds
  writes r i := (W r i).map fun w => blkLoc E (w.1, w.2.1)
  reads r i := (rd r i).map (blkLoc E)

/-- **The class** (`lanes` lanes, `rounds` rounds, arrays of the lengths `sizes`, each at most `E`,
stage writes `W` and step read keys `rd`): each round's writes are disjoint and inside their arrays
(`Block.DisjointWrites`, as `Program.round` requires), and each read key is inside its array (as
`Block.reader` requires). -/
structure BlkOk {α : Type} (lanes rounds E : ℕ) (sizes : List ℕ)
    (W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)) (rd : ℕ → ℕ → List (ℕ × UInt64)) :
    Prop where
  disj : ∀ r < rounds, TorchLean.Kernel.Block.DisjointWrites sizes (blkW lanes W r)
  size : ∀ n ∈ sizes, n ≤ E
  reads : ∀ r < rounds, ∀ i < lanes, ∀ k ∈ rd r i, ∃ n, sizes[k.1]? = some n ∧ k.2.toNat < n

/-- A key inside an array of at most `E` slots has its array below the array count and its slot
below `E`. -/
theorem blk_key_lt {sizes : List ℕ} {E a : ℕ} {i : UInt64} (hE : ∀ n ∈ sizes, n ≤ E)
    (h : ∃ n, sizes[a]? = some n ∧ i.toNat < n) : a < sizes.length ∧ i.toNat < E := by
  obtain ⟨n, hn, hlt⟩ := h
  obtain ⟨ha, -⟩ := List.getElem?_eq_some_iff.1 hn
  exact ⟨ha, Nat.lt_of_lt_of_le hlt (hE n (List.mem_of_getElem? hn))⟩

/-- A write of a lane in a round is an event of `blkR` of that round writing the byte of its key. -/
theorem blkR_ev {α : Type} {lanes rounds E : ℕ} {W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)}
    {rd : ℕ → ℕ → List (ℕ × UInt64)} {r i : ℕ} (hr : r < rounds) (hi : i < lanes)
    {w : TorchLean.Kernel.Block.Write α} (hw : w ∈ W r i) :
    ∃ x : (blkR lanes rounds E W rd).Ev, (x.1 : ℕ) = r ∧
      (blkR lanes rounds E W rd).wloc x = some (blkLoc E (w.1, w.2.1)) := by
  obtain ⟨j, hj, rfl⟩ := List.getElem_of_mem hw
  exact ⟨⟨⟨r, hr⟩, ⟨i, hi⟩, .inl ⟨j, by simpa [blkR] using hj⟩⟩, rfl, by simp [wloc, blkR]⟩

/-- A write event of `blkR` writes the byte of the key of one of its lane's writes in its round. -/
theorem blkR_wloc {α : Type} {lanes rounds E : ℕ}
    {W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)} {rd : ℕ → ℕ → List (ℕ × UInt64)}
    {x : (blkR lanes rounds E W rd).Ev} {ℓ : ℕ} (hx : (blkR lanes rounds E W rd).wloc x = some ℓ) :
    ∃ w ∈ W x.1 x.2.1, blkLoc E (w.1, w.2.1) = ℓ := by
  rcases x with ⟨r, i, j | _ | _ | _ | _ | _⟩ <;> simp [wloc] at hx
  have hj : (j : ℕ) < (W r i).length := by simpa [blkR] using j.2
  refine ⟨(W r i)[(j : ℕ)], List.getElem_mem hj, ?_⟩
  subst hx
  simp [blkR]

/-- A read event of `blkR` reads the byte of one of its lane's read keys in its round. -/
theorem blkR_rloc {α : Type} {lanes rounds E : ℕ}
    {W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)} {rd : ℕ → ℕ → List (ℕ × UInt64)}
    {y : (blkR lanes rounds E W rd).Ev} {ℓ : ℕ} (hy : (blkR lanes rounds E W rd).rloc y = some ℓ) :
    ∃ k ∈ rd y.1 y.2.1, blkLoc E k = ℓ := by
  rcases y with ⟨r, i, _ | _ | _ | j | _ | _⟩ <;> simp [rloc] at hy
  have hj : (j : ℕ) < (rd r i).length := by simpa [blkR] using j.2
  refine ⟨(rd r i)[(j : ℕ)], List.getElem_mem hj, ?_⟩
  subst hy
  simp [blkR]

/-- **The round program of a class member has disjoint writes** (`Par.Rounds.DisjointWrites`):
TorchLean's disjoint keys inside the arrays give distinct bytes. -/
theorem blkR_disj {α : Type} {lanes rounds E : ℕ} {sizes : List ℕ}
    {W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)} {rd : ℕ → ℕ → List (ℕ × UInt64)}
    (h : BlkOk lanes rounds E sizes W rd) : (blkR lanes rounds E W rd).DisjointWrites := by
  intro r hr
  have heq : (List.range (blkR lanes rounds E W rd).workers).flatMap
      ((blkR lanes rounds E W rd).writes r) =
      ((blkW lanes W r).map fun w => (w.1, w.2.1)).map (blkLoc E) := by
    simp only [blkR, blkW, List.map_flatten, List.map_map, List.flatMap_def, Function.comp_def]
  rw [heq]
  refine List.Nodup.map_on (fun k hk1 k' hk2 he => ?_) (h.disj r hr).1
  obtain ⟨w, hw, rfl⟩ := List.mem_map.1 hk1
  obtain ⟨w', hw', rfl⟩ := List.mem_map.1 hk2
  exact blkLoc_inj (blk_key_lt h.size ((h.disj r hr).2 w hw)).2
    (blk_key_lt h.size ((h.disj r hr).2 w' hw')).2 he

/-- **The bytes of a class member are below `sizes.length * E`** (`s_lin_disj`'s bound). -/
theorem blkR_bounds {α : Type} {lanes rounds E : ℕ} {sizes : List ℕ}
    {W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)} {rd : ℕ → ℕ → List (ℕ × UInt64)}
    (h : BlkOk lanes rounds E sizes W rd) :
    ∀ r < (blkR lanes rounds E W rd).rounds, ∀ i < (blkR lanes rounds E W rd).workers,
      (∀ ℓ ∈ (blkR lanes rounds E W rd).writes r i, ℓ < sizes.length * E) ∧
        ∀ ℓ ∈ (blkR lanes rounds E W rd).reads r i, ℓ < sizes.length * E := by
  intro r hr i hi
  refine ⟨fun ℓ hℓ => ?_, fun ℓ hℓ => ?_⟩
  · obtain ⟨w, hw, rfl⟩ := List.mem_map.1 hℓ
    have := blk_key_lt h.size ((h.disj r hr).2 w (blkW_mem.2 ⟨i, hi, hw⟩))
    exact blkLoc_bound this.1 this.2
  · obtain ⟨k, hk, rfl⟩ := List.mem_map.1 hℓ
    have := blk_key_lt h.size (h.reads r hr i hi k hk)
    exact blkLoc_bound this.1 this.2

/-! ## The values at a candidate -/

/-- The storage `S` at the byte `ℓ`: at its key. -/
def blkAt {α : Type} (S : TorchLean.Kernel.Block.Shared α) (E ℓ : ℕ) : α :=
  S (blkKey E ℓ).1 (blkKey E ℓ).2

/-- **The value of a candidate's write** (at the map `f` of a round program's events into the
candidate): the event `e` that is the image of a write of the byte `ℓ` in the round `r` writes
TorchLean's storage after the round `r` at the byte's key; any other event the starting storage. -/
noncomputable def blkWv {α : Type} (lanes E : ℕ) (W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α))
    (junk : TorchLean.Kernel.Block.Shared α) {P : Rounds ℕ} {X : PTX.Cand} (f : P.Ev → X.E)
    (e : X.E) (ℓ : ℕ) : α :=
  open Classical in
  if h : ∃ x, f x = e ∧ P.wloc x = some ℓ then blkAt (blkS lanes W junk ((h.choose.1 : ℕ) + 1)) E ℓ
  else blkAt junk E ℓ

/-- At an embedding, the image of a write of `ℓ` in the round `r` has the storage after the round
`r` (the fiber of the image is in one round). -/
theorem blkWv_at {α : Type} {lanes E : ℕ} {W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)}
    {junk : TorchLean.Kernel.Block.Shared α} {P : Rounds ℕ} {X : PTX.Cand} {f : P.Ev → X.E}
    (hf : CandEmbeds P X f) {x : P.Ev} {ℓ : ℕ} (hx : P.wloc x = some ℓ) :
    blkWv lanes E W junk f (f x) ℓ = blkAt (blkS lanes W junk ((x.1 : ℕ) + 1)) E ℓ := by
  have he : ∃ x', f x' = f x ∧ P.wloc x' = some ℓ := ⟨x, rfl, hx⟩
  have hr : he.choose.1 = x.1 := (hf.fiber _ _ he.choose_spec.1).1
  unfold blkWv
  rw [dite_eq_left he]
  exact congrArg (fun r : Fin P.rounds => blkAt (blkS lanes W junk ((r : ℕ) + 1)) E ℓ) hr

/-- **The values of a class member at a candidate** (`lanes`, `rounds`, `E`, stage writes `W`,
read keys `rd`, starting storage `junk`, candidate `X` and map `f`): at the values `blkWv`, the
image of each write event carries the value of the lane's TorchLean write it models; and the image
of each read of the round `r` returns, at the candidate's own values (`rfVal` of its reads-from,
`blkWv` at the writes, the starting storage at none), TorchLean's storage `blkS (r + 1)` at the
read's key, the storage the steps of the round `r` read. -/
def BlkVal {α : Type} (lanes rounds E : ℕ) (W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α))
    (rd : ℕ → ℕ → List (ℕ × UInt64)) (junk : TorchLean.Kernel.Block.Shared α) (X : PTX.Cand)
    (f : (blkR lanes rounds E W rd).Ev → X.E) : Prop :=
  (∀ x ℓ, (blkR lanes rounds E W rd).wloc x = some ℓ →
    ∃ w ∈ W x.1 x.2.1, blkLoc E (w.1, w.2.1) = ℓ ∧ blkWv lanes E W junk f (f x) ℓ = w.2.2) ∧
  ∀ y ℓ, (blkR lanes rounds E W rd).rloc y = some ℓ →
    rfVal X (blkWv lanes E W junk f) (fun ℓ => blkAt junk E ℓ) (f y) ℓ =
      blkAt (blkS lanes W junk ((y.1 : ℕ) + 1)) E ℓ

/-- **The round value gives `BlkVal`** (every class member, starting storage, candidate `X` with at
most one source per byte, map `f` at which `X` embeds `blkR`, synchronization `s` with `XValue`):
the write values by `Block.apply_get`; at a read of the key `k` in the round `r`, `XValue` at the
values `rfVal X (blkWv ..) junk` gives the value of the image of the write of `k` in the latest
round `r' ≤ r` that writes it (`Nat.findGreatest`), the storage after `r'`, which no round from
`r' + 1` to `r` changes at `k` (`blkS_keep`), or the starting value when no round up to `r` writes
`k`. -/
theorem blk_val {α : Type} {lanes rounds E : ℕ} {sizes : List ℕ}
    {W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)} {rd : ℕ → ℕ → List (ℕ × UInt64)}
    (h : BlkOk lanes rounds E sizes W rd) (junk : TorchLean.Kernel.Block.Shared α) {X : PTX.Cand}
    {f : (blkR lanes rounds E W rd).Ev → X.E} {s : X.E → X.E → Prop}
    (hf : CandEmbeds (blkR lanes rounds E W rd) X f)
    (hu : ∀ w w' e ℓ, X.rf w e ℓ → X.rf w' e ℓ → w = w') (hv : XValue X f s) :
    BlkVal lanes rounds E W rd junk X f := by
  classical
  refine ⟨fun x ℓ hx => ?_, fun y ℓ hy => ?_⟩
  · obtain ⟨w, hw, hl⟩ := blkR_wloc hx
    refine ⟨w, hw, hl, ?_⟩
    have hr : (x.1 : ℕ) < rounds := x.1.2
    have hi : (x.2.1 : ℕ) < lanes := x.2.1.2
    have hmem : w ∈ blkW lanes W x.1 := blkW_mem.2 ⟨x.2.1, hi, hw⟩
    have hk := blk_key_lt h.size ((h.disj x.1 hr).2 w hmem)
    rw [blkWv_at hf hx, ← hl]
    simp only [blkAt, blkKey_loc (k := (w.1, w.2.1)) hk.2]
    rw [blkS_succ]
    exact TorchLean.Kernel.Block.apply_get (h.disj x.1 hr).1 _ hmem
  · obtain ⟨k, hk, rfl⟩ := blkR_rloc hy
    have hyr : (y.1 : ℕ) < rounds := y.1.2
    have hkE := (blk_key_lt h.size (h.reads y.1 hyr y.2.1 y.2.1.2 k hk)).2
    have hv' := (hv α (rfVal X (blkWv lanes E W junk f) fun ℓ => blkAt junk E ℓ)
      (blkWv lanes E W junk f) (fun ℓ => blkAt junk E ℓ) (fun _ _ _ hw => rfVal_rf hu hw)
      (fun _ _ _ hn => rfVal_none hn) y (blkLoc E k) hy).2
    -- a write of a lane's key `k` in a round up to `y`'s is an event of `blkR` writing its byte
    have hev : ∀ r' : ℕ, r' ≤ (y.1 : ℕ) → ∀ w ∈ blkW lanes W r', (w.1, w.2.1) = (k.1, k.2) →
        ∃ x : (blkR lanes rounds E W rd).Ev, (x.1 : ℕ) = r' ∧
          (blkR lanes rounds E W rd).wloc x = some (blkLoc E k) := by
      intro r' hr' w hw hkw
      obtain ⟨i', hi', hw'⟩ := blkW_mem.1 hw
      obtain ⟨x', hx'1, hx'2⟩ := blkR_ev (E := E) (rd := rd) (show r' < rounds by omega) hi' hw'
      refine ⟨x', hx'1, ?_⟩
      rw [hx'2, hkw]
    by_cases hex : ∃ x : (blkR lanes rounds E W rd).Ev,
        (blkR lanes rounds E W rd).wloc x = some (blkLoc E k) ∧ (x.1 : ℕ) ≤ y.1
    · obtain ⟨x0, hx0, hle0⟩ := hex
      have hQ := Nat.findGreatest_spec (P := fun r' => ∃ x : (blkR lanes rounds E W rd).Ev,
        (blkR lanes rounds E W rd).wloc x = some (blkLoc E k) ∧ (x.1 : ℕ) = r') hle0 ⟨x0, hx0, rfl⟩
      obtain ⟨x, hx, hxr⟩ := hQ
      have hmax : ∀ x' : (blkR lanes rounds E W rd).Ev,
          (blkR lanes rounds E W rd).wloc x' = some (blkLoc E k) → (x'.1 : ℕ) ≤ y.1 →
            (x'.1 : ℕ) ≤ x.1 := fun x' h1 h2 => by
        rw [hxr]; exact Nat.le_findGreatest h2 ⟨x', h1, rfl⟩
      have hxle : (x.1 : ℕ) ≤ y.1 := by rw [hxr]; exact Nat.findGreatest_le _
      rw [hv'.1 x hx hxle hmax, blkWv_at hf hx]
      simp only [blkAt, blkKey_loc hkE]
      obtain ⟨d, hd⟩ := Nat.exists_eq_add_of_le hxle
      have hkeep := blkS_keep (lanes := lanes) (W := W) (junk := junk) (ka := k.1) (ki := k.2)
        (a := (x.1 : ℕ) + 1) d fun r' h1 h2 w hw hkw => by
          obtain ⟨x', hx'1, hx'2⟩ := hev r' (by omega) w hw hkw
          have := hmax x' hx'2 (by omega)
          omega
      rw [show (y.1 : ℕ) + 1 = (x.1 : ℕ) + 1 + d by omega, hkeep]
    · have hnone : ∀ x : (blkR lanes rounds E W rd).Ev,
          (blkR lanes rounds E W rd).wloc x = some (blkLoc E k) → (y.1 : ℕ) < x.1 :=
        fun x hx => Nat.lt_of_not_le fun hle => hex ⟨x, hx, hle⟩
      rw [hv'.2 hnone]
      simp only [blkAt, blkKey_loc hkE]
      have hkeep := blkS_keep (lanes := lanes) (W := W) (junk := junk) (ka := k.1) (ki := k.2)
        (a := 0) ((y.1 : ℕ) + 1) fun r' _ h2 w hw hkw => by
          obtain ⟨x', hx'1, hx'2⟩ := hev r' (by omega) w hw hkw
          have := hnone x' hx'2
          omega
      rw [Nat.zero_add] at hkeep
      exact hkeep.symm

/-! ## The class on every execution the contracts allow -/

/-- **A round program on every execution the contracts allow, with the property `Q`** (round
program `P` over bytes, `B` bytes): every candidate in `Frag.Cands` of `sQ 1 P B` at every launch
that PTX95 allows at an option `o`, or that is SC-consistent, embeds `P` by some `f` with each
barrier of `P` a `Cand.BarSW` edge and `Q X f`; every HSA-consistent candidate of `sQ 2 P B`
likewise with each barrier a `Cand.HsaBarSync` edge; no candidate of `sQ 1 P B` or `sQ 2 P B` has
a data race; and for `md` 1 and 2 a candidate of `sQ md P B` at the launch `ringL P.workers` that
is SC-consistent, HSA-consistent and allowed by PTX95 at every option embeds `P`. -/
def RunsAt (P : Rounds ℕ) (B : ℕ) (Q : ∀ X : PTX.Cand, (P.Ev → X.E) → Prop) : Prop :=
  (∀ L X, Cands (sQ 1 P B) L X → ∀ o, X.Allowed o →
    ∃ f, CandEmbeds P X f ∧ (∀ x y, P.Bar x y → X.BarSW (f x) (f y)) ∧ Q X f) ∧
  (∀ L X, Cands (sQ 1 P B) L X → X.SCConsistent →
    ∃ f, CandEmbeds P X f ∧ (∀ x y, P.Bar x y → X.BarSW (f x) (f y)) ∧ Q X f) ∧
  (∀ L X, Cands (sQ 2 P B) L X → X.AMDConsistent →
    ∃ f, CandEmbeds P X f ∧ (∀ x y, P.Bar x y → X.HsaBarSync (f x) (f y)) ∧ Q X f) ∧
  (∀ md, (md = 1 ∨ md = 2) → ∀ L X, Cands (sQ md P B) L X → ∀ fp cs, ¬ X.DataRace fp cs) ∧
  ∀ md, (md = 1 ∨ md = 2) → ∃ X : PTX.Cand, Cands (sQ md P B) (ringL P.workers) X ∧
    X.SCConsistent ∧ X.AMDConsistent ∧ (∀ o, X.Allowed o) ∧ ∃ f, CandEmbeds P X f

/-- `RunsAt` with a weaker property. -/
theorem runsAt_mono {P : Rounds ℕ} {B : ℕ} {Q Q' : ∀ X : PTX.Cand, (P.Ev → X.E) → Prop}
    (h : RunsAt P B Q) (hQ : ∀ X f, CandEmbeds P X f → Q X f → Q' X f) : RunsAt P B Q' := by
  obtain ⟨h1, h2, h3, h4, h5⟩ := h
  refine ⟨fun L X hC o hA => ?_, fun L X hC hX => ?_, fun L X hC hX => ?_, h4, h5⟩
  · obtain ⟨f, hf, hb, hq⟩ := h1 L X hC o hA
    exact ⟨f, hf, hb, hQ X f hf hq⟩
  · obtain ⟨f, hf, hb, hq⟩ := h2 L X hC hX
    exact ⟨f, hf, hb, hQ X f hf hq⟩
  · obtain ⟨f, hf, hb, hq⟩ := h3 L X hC hX
    exact ⟨f, hf, hb, hQ X f hf hq⟩

/-- **The class on every execution the contracts allow** (B301; every class member and starting
storage): `RunsAt` of `blkR` at `sizes.length * E` bytes with `BlkVal`, by `v_self_all` (the
round value theorem at PTX95, SC and the HSA model, and no data race), `blk_val`, and `s_lin_disj`
for a candidate every model allows. -/
theorem blk_all {α : Type} {lanes rounds E : ℕ} {sizes : List ℕ}
    {W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)} {rd : ℕ → ℕ → List (ℕ × UInt64)}
    (h : BlkOk lanes rounds E sizes W rd) (junk : TorchLean.Kernel.Block.Shared α) :
    RunsAt (blkR lanes rounds E W rd) (sizes.length * E) (BlkVal lanes rounds E W rd junk) := by
  have hD := blkR_disj h
  have hv := v_self_all (blkR lanes rounds E W rd) (B := sizes.length * E) hD
  refine ⟨fun L X hC o hA => ?_, fun L X hC hX => ?_, fun L X hC hX => ?_, hv.2.2.2,
    fun md hmd => ?_⟩
  · obtain ⟨f, hf, hb, hx⟩ := hv.1 L X hC o hA
    exact ⟨f, hf, hb, blk_val h junk hf (cands_rf_uniq hC) hx⟩
  · obtain ⟨f, hf, hb, hx⟩ := hv.2.1 L X hC hX
    exact ⟨f, hf, hb, blk_val h junk hf (cands_rf_uniq hC) hx⟩
  · obtain ⟨f, hf, hb, hx⟩ := hv.2.2.1 L X hC hX
    exact ⟨f, hf, hb, blk_val h junk hf (cands_rf_uniq hC) hx⟩
  · obtain ⟨X, hC, hS, hA, hO, -, hE⟩ :=
      s_lin_disj (blkR lanes rounds E W rd) (B := sizes.length * E) hmd (blkR_bounds h) hD
    exact ⟨X, hC, hS, hA, hO, hE⟩

/-! ## The negative control -/

/-- **Without the barriers a read returns the starting storage** (every class member in which no
lane reads a byte it writes, starting storage, and read `y` of the byte `ℓ`): the graph of `blkR`
without barriers in which no read reads from a write has the laws (`Par.Rounds.laws_unsynced`),
and at it every value assignment meeting `par_value`'s premise for reads from no write, at the
starting storage, gives `y` the starting value; so `y` does not return TorchLean's storage of its
round wherever that differs from the starting storage. -/
theorem blk_stale {α : Type} {lanes rounds E : ℕ}
    {W : ℕ → ℕ → List (TorchLean.Kernel.Block.Write α)} {rd : ℕ → ℕ → List (ℕ × UInt64)}
    (hown : ∀ a b : (blkR lanes rounds E W rd).Ev, ∀ ℓ, (blkR lanes rounds E W rd).wloc a = some ℓ →
      (blkR lanes rounds E W rd).rloc b = some ℓ → a.2.1 ≠ b.2.1)
    (junk : TorchLean.Kernel.Block.Shared α) {y : (blkR lanes rounds E W rd).Ev} {ℓ : ℕ}
    (hy : (blkR lanes rounds E W rd).rloc y = some ℓ)
    (hne : blkAt (blkS lanes W junk ((y.1 : ℕ) + 1)) E ℓ ≠ blkAt junk E ℓ) :
    ((blkR lanes rounds E W rd).execGraph false fun _ _ _ => False).Laws ∧
    ∀ rv : (blkR lanes rounds E W rd).Ev → ℕ → α,
      (∀ r ℓ, (blkR lanes rounds E W rd).rloc r = some ℓ →
        (∀ w, ¬ ((blkR lanes rounds E W rd).execGraph false fun _ _ _ => False).rf w r ℓ) →
          rv r ℓ = blkAt junk E ℓ) →
      rv y ℓ ≠ blkAt (blkS lanes W junk ((y.1 : ℕ) + 1)) E ℓ :=
  ⟨laws_unsynced hown, fun _ hrv he => hne (he.symm.trans (hrv y ℓ hy fun _ h => h))⟩

/-! ## The copy as a class member -/

/-- The copy's stage writes: the lane `ℓ` writes its input `xs ℓ` into the slot `ℓ` of the array
`0`, in each round (`copy_stage`). -/
def copyW {α : Type} (xs : ℕ → α) (_ ℓ : ℕ) : List (TorchLean.Kernel.Block.Write α) :=
  [((0 : ℕ), ℓ.toUInt64, xs ℓ)]

/-- The copy's step reads: the lane `ℓ` reads the slot `n - 1 - ℓ` of the array `0` (`copy_step`). -/
def copyRd (n : ℕ) (_ ℓ : ℕ) : List (ℕ × UInt64) := [((0 : ℕ), (n - 1 - ℓ).toUInt64)]

/-- **The copy is a class member** (every `n < 2 ^ 64`, `m ≥ n` and inputs `xs`): `n` lanes, two
rounds, one array of `m` slots. -/
theorem copy_blkOk {α : Type} {n m : ℕ} (hm : n ≤ m) (h2 : n < 2 ^ 64) (xs : ℕ → α) :
    BlkOk n 2 m [m] (copyW xs) (copyRd n) where
  disj _ _ := copy_disjoint hm h2 xs
  size _ h := (List.mem_singleton.1 h).le
  reads _ _ ℓ hℓ k hk := by
    rw [copyRd, List.mem_singleton] at hk
    subst hk
    refine ⟨m, rfl, ?_⟩
    show (n - 1 - ℓ).toUInt64.toNat < m
    rw [TorchLean.Nat.toNat_toUInt64_of_lt (by omega)]
    omega

/-- The copy's storage after a round holds the input `xs i` in the slot `i < n`. -/
theorem copy_blkS {α : Type} {n m : ℕ} (hm : n ≤ m) (h2 : n < 2 ^ 64) (xs : ℕ → α)
    (junk : TorchLean.Kernel.Block.Shared α) (r : ℕ) {i : ℕ} (hi : i < n) :
    blkS n (copyW xs) junk (r + 1) 0 i.toUInt64 = xs i := by
  rw [blkS_succ]
  have hw : ((0 : ℕ), i.toUInt64, xs i) ∈ blkW n (copyW xs) r :=
    blkW_mem.2 ⟨i, hi, List.mem_singleton_self _⟩
  exact TorchLean.Kernel.Block.apply_get (copy_disjoint hm h2 xs).1 _ hw

/-- **TorchLean's two-round shared copy as a class member** (every `n`, `m ≥ n`, block `b` with
`(b + 1) * n < 2 ^ 64`, arithmetic, reader whose input `0` at the block's thread indices is `xs`,
and storage): the stage of the lane `ℓ` in each round writes `copyW xs r ℓ` (TorchLean's
`Stage.run`), and `blk_all`: `RunsAt` with `BlkVal` at `copyW xs` and `copyRd n`. -/
theorem copy_blk {α : Type} (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    {xs : ℕ → α} (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared α) :
    (∀ r ℓ, ℓ < n → (copyB α n m).stage.run A read r.toUInt64 (TorchLean.Kernel.Block.thread n b ℓ) =
      .ok (copyW xs r ℓ)) ∧
    RunsAt (blkR n 2 m (copyW xs) (copyRd n)) ([m].length * m)
      (BlkVal n 2 m (copyW xs) (copyRd n) junk) :=
  have h2 : n < 2 ^ 64 := Nat.lt_of_le_of_lt (Nat.le_mul_of_pos_left n (Nat.succ_pos b)) h64
  ⟨fun r ℓ hℓ => copy_stage A read hℓ h64 (hx ℓ hℓ) r, blk_all (copy_blkOk hm h2 xs) junk⟩

/-- **The control at the copy, `n = 2`** (every `m ≥ 2`, inputs `1`, starting storage `0`): with
the barriers removed the graph of the copy's class program without reads-from has the laws, and
the read of the lane `0` in the round `0` (of the slot `1`) returns the starting `0`, not the `1`
of TorchLean's storage after the round. -/
theorem copy_blk_stale {m : ℕ} (hm : 2 ≤ m) :
    ∃ y : (blkR 2 2 m (copyW fun _ => (1 : ℕ)) (copyRd 2)).Ev,
      (blkR 2 2 m (copyW fun _ => (1 : ℕ)) (copyRd 2)).rloc y = some 1 ∧
      ((blkR 2 2 m (copyW fun _ => (1 : ℕ)) (copyRd 2)).execGraph false fun _ _ _ => False).Laws ∧
      ∀ rv : (blkR 2 2 m (copyW fun _ => (1 : ℕ)) (copyRd 2)).Ev → ℕ → ℕ,
        (∀ r ℓ, (blkR 2 2 m (copyW fun _ => (1 : ℕ)) (copyRd 2)).rloc r = some ℓ →
          (∀ w, ¬ ((blkR 2 2 m (copyW fun _ => (1 : ℕ)) (copyRd 2)).execGraph false
            fun _ _ _ => False).rf w r ℓ) → rv r ℓ = blkAt (fun _ _ => 0) m ℓ) →
        rv y 1 ≠ blkAt (blkS 2 (copyW fun _ => (1 : ℕ)) (fun _ _ => 0) ((y.1 : ℕ) + 1)) m 1 := by
  have hown : ∀ a b : (blkR 2 2 m (copyW fun _ => (1 : ℕ)) (copyRd 2)).Ev, ∀ ℓ,
      (blkR 2 2 m (copyW fun _ => (1 : ℕ)) (copyRd 2)).wloc a = some ℓ →
      (blkR 2 2 m (copyW fun _ => (1 : ℕ)) (copyRd 2)).rloc b = some ℓ → a.2.1 ≠ b.2.1 := by
    intro a b ℓ ha hb hab
    obtain ⟨w, hw, hl⟩ := blkR_wloc ha
    obtain ⟨k, hk, hk'⟩ := blkR_rloc hb
    rw [copyW, List.mem_singleton] at hw
    rw [copyRd, List.mem_singleton] at hk
    subst hw hk
    have ha2 : (a.2.1 : ℕ) < 2 := a.2.1.2
    have hb2 : (b.2.1 : ℕ) < 2 := b.2.1.2
    rw [← hk'] at hl
    unfold blkLoc at hl
    simp only [Nat.zero_mul, Nat.zero_add] at hl
    rw [TorchLean.Nat.toNat_toUInt64_of_lt (by omega),
      TorchLean.Nat.toNat_toUInt64_of_lt (by omega)] at hl
    rw [hab] at hl
    omega
  have h1 : ((1 : ℕ).toUInt64).toNat = 1 := TorchLean.Nat.toNat_toUInt64_of_lt (by norm_num)
  have hl1 : blkLoc m ((0 : ℕ), (1 : ℕ).toUInt64) = 1 := by
    show 0 * m + ((1 : ℕ).toUInt64).toNat = 1
    rw [h1, Nat.zero_mul]
  have hy : (blkR 2 2 m (copyW fun _ => (1 : ℕ)) (copyRd 2)).rloc
      ⟨⟨0, by show 0 < 2; decide⟩, ⟨0, by show 0 < 2; decide⟩,
        .inr (.inr (.inr (.inl ⟨0, by simp [blkR, copyRd]⟩)))⟩ = some 1 :=
    @Eq.trans _ _ (some (blkLoc m ((0 : ℕ), (1 : ℕ).toUInt64))) _ rfl (congrArg some hl1)
  have hk1 : blkKey m 1 = ((0 : ℕ), (1 : ℕ).toUInt64) := by
    have := blkKey_loc (E := m) (k := ((0 : ℕ), (1 : ℕ).toUInt64)) (by
      show ((1 : ℕ).toUInt64).toNat < m
      rw [h1]; omega)
    rwa [hl1] at this
  have hv := copy_blkS (n := 2) (m := m) hm (by norm_num) (fun _ => (1 : ℕ)) (fun _ _ => 0) 0
    (i := 1) (by norm_num)
  refine ⟨_, hy, blk_stale hown (fun _ _ => 0) hy ?_⟩
  show blkAt (blkS 2 (copyW fun _ => (1 : ℕ)) (fun _ _ => 0) (0 + 1)) m 1 ≠
    blkAt (fun _ _ => 0) m 1
  unfold blkAt
  rw [hk1]
  exact fun he => Nat.one_ne_zero (hv.symm.trans he)

/-- **The copy's class program without its barriers, at the vendors' executions** (every `m ≥ 2`, inputs `xs` and starting storage `junk`): `sQ 0` of the copy's class program at
`n = 2` has a numbering `e` of its positions at which the load `p` of the lane `0` in the round `0`
(of the slot `1`, byte `1`) reads from no write, both in `linSep _ e`, which PTX95 allows at every
option, and in the candidate of `e`, HSA-consistent and SC-consistent, each in `Frag.Cands` at
`ringL 2`; so at `BlkVal`'s values, whose initial values are the starting storage `junk` (one
state), that read returns `junk 0 1`, while TorchLean's storage after the round holds `xs 1` there
(`s0_stale`, `rfVal_none`, `copy_blkS`). -/
theorem copy_blk_frag {α : Type} {m : ℕ} (hm : 2 ≤ m) (xs : ℕ → α)
    (junk : TorchLean.Kernel.Block.Shared α) :
    ∃ (N : ℕ) (e : InstrPos (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) ≃ Fin N)
      (p : InstrPos (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m))),
      p.1 = (0, 1) ∧
      Cands (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) (ringL 2) (linSep _ e) ∧
      (∀ o, (linSep _ e).Allowed o) ∧
      Cands (sQ 0 (blkR 2 2 m (copyW xs) (copyRd 2)) ([m].length * m)) (ringL 2)
        (linTr _ e).toCand ∧ (linTr _ e).toCand.AMDConsistent ∧
      (linTr _ e).toCand.SCConsistent ∧
      (∀ wv, rfVal (linSep _ e) wv (fun ℓ => blkAt junk m ℓ) (e p) 1 = junk 0 (1 : ℕ).toUInt64) ∧
      (∀ wv, rfVal (linTr _ e).toCand wv (fun ℓ => blkAt junk m ℓ) (e p) 1 =
        junk 0 (1 : ℕ).toUInt64) ∧
      blkAt (blkS 2 (copyW xs) junk 1) m 1 = xs 1 := by
  have hP := copy_blkOk (n := 2) hm (by norm_num) xs
  have hB := s_inb 0 _ (blkR_bounds hP)
  have hl1 : blkLoc m ((0 : ℕ), (1 : ℕ).toUInt64) = 1 := by
    show 0 * m + ((1 : ℕ).toUInt64).toNat = 1
    rw [TorchLean.Nat.toNat_toUInt64_of_lt (by norm_num), Nat.zero_mul]
  have hl0 : blkLoc m ((0 : ℕ), (0 : ℕ).toUInt64) = 0 := by
    show 0 * m + ((0 : ℕ).toUInt64).toNat = 0
    rw [TorchLean.Nat.toNat_toUInt64_of_lt (by norm_num), Nat.zero_mul]
  have hr1 : ((blkR 2 2 m (copyW xs) (copyRd 2)).reads 0 0).getD 0 0 = 1 := hl1
  obtain ⟨N, e, p, hp, h1, h2, h3, h4, h5, h6, h7⟩ :=
    s0_stale (blkR 2 2 m (copyW xs) (copyRd 2)) hB (r := 0) (i := 0) (j := 0) Nat.two_pos
      Nat.two_pos (by simp [blkR, copyRd]) fun r' hr' h => by
        obtain rfl : r' = 0 := by omega
        rw [hr1] at h
        change 1 ∈ [blkLoc m ((0 : ℕ), (0 : ℕ).toUInt64)] at h
        rw [List.mem_singleton, hl0] at h
        exact absurd h (by norm_num)
  rw [hr1] at h3 h7
  have hk1 : blkKey m 1 = ((0 : ℕ), (1 : ℕ).toUInt64) := by
    have := blkKey_loc (E := m) (k := ((0 : ℕ), (1 : ℕ).toUInt64)) (by
      show ((1 : ℕ).toUInt64).toNat < m
      rw [TorchLean.Nat.toNat_toUInt64_of_lt (by norm_num)]
      omega)
    rwa [hl1] at this
  have hj : ∀ S : TorchLean.Kernel.Block.Shared α, blkAt S m 1 = S 0 (1 : ℕ).toUInt64 :=
    fun S => by unfold blkAt; rw [hk1]
  refine ⟨N, e, p, ?_, h1, h2, h4, h5, h6, fun wv => ?_, fun wv => ?_, ?_⟩
  · rw [hp]
    rfl
  · rw [rfVal_none h3.2.2, hj]
  · rw [rfVal_none h7.2.2, hj]
  · rw [hj]
    exact copy_blkS (n := 2) hm (by norm_num) xs junk 0 (i := 1) (by norm_num)

/-! ## TorchLean's staged matrix product as a class member -/

/-- The staged product's stage writes: the lane `ℓ` of the block `b` writes in the round `ρ` its
16 values `Matmul.Staged.writesOf` (8 of the left operand into the array `0`, 8 of the right one
into the array `1`). -/
def mmW {α : Type} (s : TorchLean.Kernel.Matmul.Problem) (load : ℕ → UInt64 → α) (b : ℕ)
    (ρ ℓ : ℕ) : List (TorchLean.Kernel.Block.Write α) :=
  TorchLean.Kernel.Matmul.Staged.writesOf s load b ℓ ρ

/-- The staged product's step reads: the lane `ℓ` reads in the round `ρ`, at each term
`t < terms s ρ`, the slots `rowSlot ℓ i + t` of the array `0` and `colSlot ℓ j + t` of the array
`1`, `i, j < 4` (the reads `Matmul.Staged.reads_apply_blockWrites` names, which `eval_step`
consumes; their order on the machine is ours). -/
def mmRd (s : TorchLean.Kernel.Matmul.Problem) (ρ ℓ : ℕ) : List (ℕ × UInt64) :=
  (List.range (TorchLean.Kernel.Matmul.Staged.terms s ρ)).flatMap fun t =>
    ((List.range 4).map fun i => ((0 : ℕ), (TorchLean.Kernel.Matmul.Staged.rowSlot ℓ i + t).toUInt64)) ++
      (List.range 4).map fun j => ((1 : ℕ), (TorchLean.Kernel.Matmul.Staged.colSlot ℓ j + t).toUInt64)

/-- A round's terms are at most 32. -/
theorem mm_terms_lt {s : TorchLean.Kernel.Matmul.Problem} {ρ t : ℕ}
    (ht : t < TorchLean.Kernel.Matmul.Staged.terms s ρ) : t < 32 := by
  unfold TorchLean.Kernel.Matmul.Staged.terms TorchLean.Kernel.Matmul.Staged.width at ht
  split at ht <;> omega

/-- **TorchLean's staged matrix product is a class member** (every problem `s`, operand values
`load` and block `b`): 256 lanes, `rounds s` rounds, two arrays of `extent` slots
(`disjointWrites_blockWrites`), each read slot below `64 * 33`. -/
theorem mm_blkOk {α : Type} (s : TorchLean.Kernel.Matmul.Problem) (load : ℕ → UInt64 → α) (b : ℕ) :
    BlkOk TorchLean.Kernel.Matmul.Staged.lanes (TorchLean.Kernel.Matmul.Staged.rounds s)
      TorchLean.Kernel.Matmul.Staged.extent
      [TorchLean.Kernel.Matmul.Staged.extent, TorchLean.Kernel.Matmul.Staged.extent]
      (mmW s load b) (mmRd s) where
  disj ρ _ := TorchLean.Kernel.Matmul.Staged.disjointWrites_blockWrites (s := s) load b ρ
  size n h := by
    simp at h
    omega
  reads ρ _ ℓ hℓ k hk := by
    obtain ⟨t, ht, hk⟩ := List.mem_flatMap.1 hk
    have ht' := mm_terms_lt (List.mem_range.1 ht)
    have hℓ' : ℓ < 256 := hℓ
    rcases List.mem_append.1 hk with hk | hk
    · obtain ⟨i, hi, rfl⟩ := List.mem_map.1 hk
      have hi' := List.mem_range.1 hi
      have hlt : TorchLean.Kernel.Matmul.Staged.rowSlot ℓ i + t < 2112 := by
        unfold TorchLean.Kernel.Matmul.Staged.rowSlot TorchLean.Kernel.Matmul.Staged.stride
        omega
      refine ⟨TorchLean.Kernel.Matmul.Staged.extent, rfl, ?_⟩
      show (TorchLean.Kernel.Matmul.Staged.rowSlot ℓ i + t).toUInt64.toNat < 64 * 33
      rw [TorchLean.Nat.toNat_toUInt64_of_lt (by omega)]
      omega
    · obtain ⟨j, hj, rfl⟩ := List.mem_map.1 hk
      have hj' := List.mem_range.1 hj
      have hlt : TorchLean.Kernel.Matmul.Staged.colSlot ℓ j + t < 2112 := by
        unfold TorchLean.Kernel.Matmul.Staged.colSlot TorchLean.Kernel.Matmul.Staged.stride
        omega
      refine ⟨TorchLean.Kernel.Matmul.Staged.extent, rfl, ?_⟩
      show (TorchLean.Kernel.Matmul.Staged.colSlot ℓ j + t).toUInt64.toNat < 64 * 33
      rw [TorchLean.Nat.toNat_toUInt64_of_lt (by omega)]
      omega

/-- **The staged product's reads at a candidate** (problem `s`, operand values `load`, block `b`,
starting storage `junk`, candidate `X`, map `f`): at the candidate's own values, the image of the
read of the lane `ℓ` in the round `ρ` of the slot `rowSlot ℓ i + t` of the array `0`, at a term
`t < terms s ρ`, returns `leftOf s load b ℓ i (ρ * 32 + t)`, and that of the slot
`colSlot ℓ j + t` of the array `1` returns `rightOf s load b ℓ j (ρ * 32 + t)`: the operand values
TorchLean's step of the round sums (`round_eq`, `eval_step`). -/
def MmVal {α : Type} (s : TorchLean.Kernel.Matmul.Problem) (load : ℕ → UInt64 → α) (b : ℕ)
    (junk : TorchLean.Kernel.Block.Shared α) (X : PTX.Cand)
    (f : (blkR TorchLean.Kernel.Matmul.Staged.lanes (TorchLean.Kernel.Matmul.Staged.rounds s)
      TorchLean.Kernel.Matmul.Staged.extent (mmW s load b) (mmRd s)).Ev → X.E) : Prop :=
  ∀ y (i : Fin TorchLean.Kernel.Matmul.Staged.laneTile.rows) t,
    t < TorchLean.Kernel.Matmul.Staged.terms s y.1 →
    ((blkR TorchLean.Kernel.Matmul.Staged.lanes (TorchLean.Kernel.Matmul.Staged.rounds s)
      TorchLean.Kernel.Matmul.Staged.extent (mmW s load b) (mmRd s)).rloc y =
        some (blkLoc TorchLean.Kernel.Matmul.Staged.extent
          ((0 : ℕ), (TorchLean.Kernel.Matmul.Staged.rowSlot y.2.1 i + t).toUInt64)) →
      rfVal X (blkWv TorchLean.Kernel.Matmul.Staged.lanes TorchLean.Kernel.Matmul.Staged.extent
          (mmW s load b) junk f) (fun ℓ => blkAt junk TorchLean.Kernel.Matmul.Staged.extent ℓ)
        (f y) (blkLoc TorchLean.Kernel.Matmul.Staged.extent
          ((0 : ℕ), (TorchLean.Kernel.Matmul.Staged.rowSlot y.2.1 i + t).toUInt64)) =
        TorchLean.Kernel.Matmul.Staged.leftOf s load b y.2.1 i
          (y.1 * TorchLean.Kernel.Matmul.Staged.width + t)) ∧
    ∀ (j : Fin TorchLean.Kernel.Matmul.Staged.laneTile.cols),
    ((blkR TorchLean.Kernel.Matmul.Staged.lanes (TorchLean.Kernel.Matmul.Staged.rounds s)
      TorchLean.Kernel.Matmul.Staged.extent (mmW s load b) (mmRd s)).rloc y =
        some (blkLoc TorchLean.Kernel.Matmul.Staged.extent
          ((1 : ℕ), (TorchLean.Kernel.Matmul.Staged.colSlot y.2.1 j + t).toUInt64)) →
      rfVal X (blkWv TorchLean.Kernel.Matmul.Staged.lanes TorchLean.Kernel.Matmul.Staged.extent
          (mmW s load b) junk f) (fun ℓ => blkAt junk TorchLean.Kernel.Matmul.Staged.extent ℓ)
        (f y) (blkLoc TorchLean.Kernel.Matmul.Staged.extent
          ((1 : ℕ), (TorchLean.Kernel.Matmul.Staged.colSlot y.2.1 j + t).toUInt64)) =
        TorchLean.Kernel.Matmul.Staged.rightOf s load b y.2.1 j
          (y.1 * TorchLean.Kernel.Matmul.Staged.width + t))

/-- **`BlkVal` gives `MmVal`** (every problem, operand values, block, storage, candidate and map):
the storage after the round `ρ`'s writes at the read slot is the operand value by TorchLean's
`reads_apply_blockWrites` (through `Block.reader`, at any reader). -/
theorem mm_val {α : Type} (read : TorchLean.Kernel.Reader α) (start : Bool)
    {s : TorchLean.Kernel.Matmul.Problem} {load : ℕ → UInt64 → α} {b : ℕ}
    {junk : TorchLean.Kernel.Block.Shared α} {X : PTX.Cand}
    {f : (blkR TorchLean.Kernel.Matmul.Staged.lanes (TorchLean.Kernel.Matmul.Staged.rounds s)
      TorchLean.Kernel.Matmul.Staged.extent (mmW s load b) (mmRd s)).Ev → X.E}
    (h : BlkVal TorchLean.Kernel.Matmul.Staged.lanes (TorchLean.Kernel.Matmul.Staged.rounds s)
      TorchLean.Kernel.Matmul.Staged.extent (mmW s load b) (mmRd s) junk X f) :
    MmVal s load b junk X f := by
  intro y i t ht
  have hℓ : (y.2.1 : ℕ) < TorchLean.Kernel.Matmul.Staged.lanes := y.2.1.2
  have hρ : (y.1 : ℕ) < TorchLean.Kernel.Matmul.Staged.rounds s := y.1.2
  have ht' := mm_terms_lt ht
  have hℓ' : (y.2.1 : ℕ) < 256 := hℓ
  obtain ⟨hl, hr⟩ := TorchLean.Kernel.Matmul.Staged.reads_apply_blockWrites read (start := start)
    (load := load) (b := b) hℓ hρ (blkS TorchLean.Kernel.Matmul.Staged.lanes (mmW s load b) junk y.1)
  -- the reader at an in-bounds slot of a shared array returns the storage there
  have hread : ∀ (a : ℕ) (x : UInt64) (v : α), a < 2 → x.toNat < 2112 →
      TorchLean.Kernel.Block.reader read (s.need start).size
        [TorchLean.Kernel.Matmul.Staged.extent, TorchLean.Kernel.Matmul.Staged.extent]
        (TorchLean.Kernel.Block.apply
          (blkS TorchLean.Kernel.Matmul.Staged.lanes (mmW s load b) junk y.1)
          (TorchLean.Kernel.Matmul.Staged.blockWrites s load b y.1))
        ((s.need start).size + a) x = .ok v →
      TorchLean.Kernel.Block.apply
        (blkS TorchLean.Kernel.Matmul.Staged.lanes (mmW s load b) junk y.1)
        (TorchLean.Kernel.Matmul.Staged.blockWrites s load b y.1) a x = v := by
    intro a x v ha hx hv
    have hs : [TorchLean.Kernel.Matmul.Staged.extent, TorchLean.Kernel.Matmul.Staged.extent][a]? =
        some TorchLean.Kernel.Matmul.Staged.extent := by
      rcases (show a = 0 ∨ a = 1 by omega) with rfl | rfl <;> rfl
    have hx' : x.toNat < TorchLean.Kernel.Matmul.Staged.extent := hx
    simp only [TorchLean.Kernel.Block.reader, show ¬ (s.need start).size + a < (s.need start).size by
      omega, ↓reduceIte, Nat.add_sub_cancel_left, hs, hx', Except.ok.injEq] at hv
    exact hv
  have hi4 : (i : ℕ) < 4 := i.isLt
  refine ⟨fun hy => ?_, fun j hy => ?_⟩
  · have hlt : TorchLean.Kernel.Matmul.Staged.rowSlot y.2.1 i + t < 2112 := by
      unfold TorchLean.Kernel.Matmul.Staged.rowSlot TorchLean.Kernel.Matmul.Staged.stride
      omega
    have hn : (TorchLean.Kernel.Matmul.Staged.rowSlot y.2.1 i + t).toUInt64.toNat < 2112 := by
      rw [TorchLean.Nat.toNat_toUInt64_of_lt (by omega)]; exact hlt
    rw [h.2 y _ hy]
    simp only [blkAt, blkKey_loc (E := TorchLean.Kernel.Matmul.Staged.extent)
      (k := ((0 : ℕ), (TorchLean.Kernel.Matmul.Staged.rowSlot y.2.1 i + t).toUInt64)) hn]
    rw [blkS_succ]
    exact hread 0 _ _ (by decide) hn (hl i t ht)
  · have hj4 : (j : ℕ) < 4 := j.isLt
    have hlt : TorchLean.Kernel.Matmul.Staged.colSlot y.2.1 j + t < 2112 := by
      unfold TorchLean.Kernel.Matmul.Staged.colSlot TorchLean.Kernel.Matmul.Staged.stride
      omega
    have hn : (TorchLean.Kernel.Matmul.Staged.colSlot y.2.1 j + t).toUInt64.toNat < 2112 := by
      rw [TorchLean.Nat.toNat_toUInt64_of_lt (by omega)]; exact hlt
    rw [h.2 y _ hy]
    simp only [blkAt, blkKey_loc (E := TorchLean.Kernel.Matmul.Staged.extent)
      (k := ((1 : ℕ), (TorchLean.Kernel.Matmul.Staged.colSlot y.2.1 j + t).toUInt64)) hn]
    rw [blkS_succ]
    exact hread 1 _ _ (by decide) hn (hr j t ht)

/-- **`Block.runBlock_hw` for TorchLean's staged matrix product** (F1; every problem `s` that
`Matmul.Staged.Representable` allows, every arithmetic `A`, every reader `Checked` at the
problem's needs with values `load`, every `zero`, `start`, block `b` below the tile count and
starting storage `junk`): TorchLean's `runBlock` stores `entryAt` at each valid output index
(`runBlock_eq`, TorchLean's); the stage of each lane in each round writes `mmW s load b` (TorchLean's
`run_stage`); and `RunsAt`: on every execution PTX95 allows (every option), every SC-consistent one
and every one the HSA model allows, of every candidate in `Frag.Cands` of the product's fragment
program at every launch, the writes carry TorchLean's staged values and each step read returns
the operand value TorchLean's step sums (`BlkVal`, `MmVal`); no candidate has a data race; and a
candidate every model allows exists at `ringL 256`. The machine's round value theorem at the
contracts' instances (`blk_all`, `mm_val`), not a theorem of its own about one GPU. -/
theorem mm_hw {α : Type} (A : TorchLean.Kernel.Arithmetic α) (read : TorchLean.Kernel.Reader α)
    {s : TorchLean.Kernel.Matmul.Problem} (h : TorchLean.Kernel.Matmul.Staged.Representable s)
    (zero : α) (start : Bool) {size : ℕ → UInt64} {load : ℕ → UInt64 → α}
    (hReads : read.Checked (s.need start) size load) {b : ℕ}
    (hb : b < TorchLean.Kernel.Matmul.tiles s TorchLean.Kernel.Matmul.Staged.blockTile)
    (junk : TorchLean.Kernel.Block.Shared α) :
    (TorchLean.Kernel.Matmul.Staged.program s zero start).runBlock A read b junk =
      pure ((List.range TorchLean.Kernel.Matmul.Staged.lanes).map fun ℓ =>
        (List.finRange TorchLean.Kernel.Matmul.Staged.laneTile.slots).filterMap fun σ =>
          if TorchLean.Kernel.Matmul.Staged.valid s b ℓ σ then
            some ((TorchLean.Kernel.Matmul.Staged.outputIndex s b ℓ σ).toUInt64,
              TorchLean.Kernel.Matmul.entryAt A zero s start load
                (TorchLean.Kernel.Matmul.Staged.outputIndex s b ℓ σ))
          else none).flatten ∧
    (∀ ρ < TorchLean.Kernel.Matmul.Staged.rounds s, ∀ ℓ < TorchLean.Kernel.Matmul.Staged.lanes,
      (TorchLean.Kernel.Matmul.Staged.stage s).run A read ρ.toUInt64
        (TorchLean.Kernel.Block.thread TorchLean.Kernel.Matmul.Staged.lanes b ℓ) =
          .ok (mmW s load b ρ ℓ)) ∧
    RunsAt (blkR TorchLean.Kernel.Matmul.Staged.lanes (TorchLean.Kernel.Matmul.Staged.rounds s)
        TorchLean.Kernel.Matmul.Staged.extent (mmW s load b) (mmRd s))
      ([TorchLean.Kernel.Matmul.Staged.extent, TorchLean.Kernel.Matmul.Staged.extent].length *
        TorchLean.Kernel.Matmul.Staged.extent)
      (fun X f => BlkVal TorchLean.Kernel.Matmul.Staged.lanes (TorchLean.Kernel.Matmul.Staged.rounds s)
        TorchLean.Kernel.Matmul.Staged.extent (mmW s load b) (mmRd s) junk X f ∧
          MmVal s load b junk X f) :=
  ⟨TorchLean.Kernel.Matmul.Staged.runBlock_eq A read h zero start hReads hb junk,
    fun _ hρ _ hℓ => TorchLean.Kernel.Matmul.Staged.run_stage A read h hReads hb hℓ hρ,
    runsAt_mono (blk_all (mm_blkOk s load b) junk) fun _ _ _ hv => ⟨hv, mm_val read start hv⟩⟩

/-- The first instance's problem: one `64 × 32` by `32 × 64` product, one tile, one round. -/
def mmS1 : TorchLean.Kernel.Matmul.Problem := TorchLean.Kernel.Matmul.Problem.batched 1 64 32 64 false false

/-- The second instance's problem: two `100 × 40` by `40 × 70` products, the left operands
transposed, eight tiles, two rounds (the second of 8 terms). -/
def mmS2 : TorchLean.Kernel.Matmul.Problem := TorchLean.Kernel.Matmul.Problem.batched 2 100 40 70 true false

/-- **`mm_hw` at two problem shapes** (every arithmetic, `zero`, `start`, reader `Checked` at the
problem's needs, block below the tile count, and storage): `mmS1` (one tile, one round of 32 terms)
and `mmS2` (eight tiles, rounds of 32 and 8 terms), `Representable` by `decide`; their round
counts by `decide`. TorchLean's staged product has the one tile size `tileSize = 64`. -/
theorem mm_insts {α : Type} (A : TorchLean.Kernel.Arithmetic α) (read : TorchLean.Kernel.Reader α)
    (zero : α) (start : Bool) {size : ℕ → UInt64} {load : ℕ → UInt64 → α}
    (junk : TorchLean.Kernel.Block.Shared α) :
    TorchLean.Kernel.Matmul.Staged.rounds mmS1 = 1 ∧ TorchLean.Kernel.Matmul.Staged.rounds mmS2 = 2 ∧
    TorchLean.Kernel.Matmul.tiles mmS1 TorchLean.Kernel.Matmul.Staged.blockTile = 1 ∧
    TorchLean.Kernel.Matmul.tiles mmS2 TorchLean.Kernel.Matmul.Staged.blockTile = 8 ∧
    (read.Checked (mmS1.need start) size load → ∀ b < 1,
      RunsAt (blkR TorchLean.Kernel.Matmul.Staged.lanes (TorchLean.Kernel.Matmul.Staged.rounds mmS1)
          TorchLean.Kernel.Matmul.Staged.extent (mmW mmS1 load b) (mmRd mmS1))
        ([TorchLean.Kernel.Matmul.Staged.extent, TorchLean.Kernel.Matmul.Staged.extent].length *
          TorchLean.Kernel.Matmul.Staged.extent)
        (fun X f => BlkVal TorchLean.Kernel.Matmul.Staged.lanes
          (TorchLean.Kernel.Matmul.Staged.rounds mmS1) TorchLean.Kernel.Matmul.Staged.extent
          (mmW mmS1 load b) (mmRd mmS1) junk X f ∧ MmVal mmS1 load b junk X f)) ∧
    (read.Checked (mmS2.need start) size load → ∀ b < 8,
      RunsAt (blkR TorchLean.Kernel.Matmul.Staged.lanes (TorchLean.Kernel.Matmul.Staged.rounds mmS2)
          TorchLean.Kernel.Matmul.Staged.extent (mmW mmS2 load b) (mmRd mmS2))
        ([TorchLean.Kernel.Matmul.Staged.extent, TorchLean.Kernel.Matmul.Staged.extent].length *
          TorchLean.Kernel.Matmul.Staged.extent)
        (fun X f => BlkVal TorchLean.Kernel.Matmul.Staged.lanes
          (TorchLean.Kernel.Matmul.Staged.rounds mmS2) TorchLean.Kernel.Matmul.Staged.extent
          (mmW mmS2 load b) (mmRd mmS2) junk X f ∧ MmVal mmS2 load b junk X f)) := by
  have h1 : TorchLean.Kernel.Matmul.Staged.Representable mmS1 := by decide
  have h2 : TorchLean.Kernel.Matmul.Staged.Representable mmS2 := by decide
  have t1 : TorchLean.Kernel.Matmul.tiles mmS1 TorchLean.Kernel.Matmul.Staged.blockTile = 1 := by
    decide
  have t2 : TorchLean.Kernel.Matmul.tiles mmS2 TorchLean.Kernel.Matmul.Staged.blockTile = 8 := by
    decide
  refine ⟨by decide, by decide, t1, t2, fun hR b hb => ?_, fun hR b hb => ?_⟩
  · exact (mm_hw A read h1 zero start hR (b := b) (by omega) junk).2.2
  · exact (mm_hw A read h2 zero start hR (b := b) (by omega) junk).2.2

/-- The checked reader of inputs of lengths `size` and contents `load`: a read at or past an
input's length fails with TorchLean's bounds error. -/
def ckRead {α : Type} (size : ℕ → UInt64) (load : ℕ → UInt64 → α) :
    TorchLean.Kernel.Reader α :=
  fun op i => if i ≥ size op then .error (.bounds op i (size op).toNat) else .ok (load op i)

/-- **`mm_hw`'s reader premise is met** (every `need` and contents `load`): `ckRead` at the
lengths `need[op]?.getD 0` is `Reader.Checked need` at those lengths, so `mm_insts`' readers
exist at `mmS1` and `mmS2` for every `start` and `load`. -/
theorem ckRead_checked {α : Type} (need : Array UInt64) (load : ℕ → UInt64 → α) :
    (ckRead (fun op => need[op]?.getD 0) load).Checked need (fun op => need[op]?.getD 0) load :=
  fun _ _ h => ⟨by simp [h], fun _ => rfl⟩

end GPUCore.Par.Rounds.FragTest
