import MojoProof.Kernels.FootDec
import MojoProof.Kernels.Witness

/-!
# The caller's side at a memory whose blocks hold data bytes

`Kernel.Foot.pre?` reads the bytes of a memory in three of its conjuncts: the start's check of
the memory (`Mem.checkClosed`, through `Mem.namesBelow`, which reads every byte below the size of
every block below `next`), the data check of each read buffer (`Mem.dataBytes?`, every byte
below the extent) and the maps' test (`Kernel.mapsOk`, every byte of each map's block). Every
other conjunct reads only the blocks' sizes, spaces, flags and addresses. At a memory whose every
block holds a data byte (`.byte`) at exactly the positions below its size (`Mem.DataBelow`), with
`next` positive and no block 0, the first two are tests of numbers: `Kernel.Foot.pre?_of_data`
gives `pre?` with them so, for every footprint, function, layout, arguments and such memory; the
maps' test stays, and at a footprint with no map it is `true` (`Kernel.mapsOk_nil`). Every
memory `Witness.mem` gives is one (`Witness.mem_data`, `Witness.mem_pos`, `Witness.mem_zero`): its
blocks' bytes are their cells' little-endian bytes.

So `decide +kernel` of `pre?` at a witness memory, after this equation, reads no byte of it but
those of the maps' blocks. It still reads each block's size, which `Witness.mem` computes as the
cell width times the length of the block's list of cells: its cost grows with the number of
cells, not with the number of bytes.
`mojo_foot`'s witness (MojoProof/Kernels/FootCmd.lean) proves its caller's side this way, with
cells of one byte when its blocks total at most `2 ^ 16` bytes and one cell per block above.
These are statements about every memory meeting their premises and every memory of
`Witness.mem`.
-/

namespace MojoProof.Sem

open MojoProof.LLVM

/-- Every block of memory `m` holds a data byte (`.byte`) at exactly the positions below its
size. -/
def Mem.DataBelow (m : Mem) : Prop :=
  ∀ c b, m.blocks c = some b → ∀ i, (∃ x, b.bytes i = .byte x) ↔ i < b.size

/-- At a memory whose blocks hold data bytes below their sizes (`Mem.DataBelow`), no byte names
a block, so `Mem.namesBelow` tests only the argument values' pointers: for every such memory and
list of values. -/
theorem Mem.namesBelow_of_data {m : Mem} (h : m.DataBelow) (vs : List Val) :
    m.namesBelow vs = decide (Val.bounds vs ≤ m.next) := by
  unfold Mem.namesBelow
  rw [Bool.eq_iff_iff, Bool.and_eq_true]
  refine ⟨And.left, fun hv => ⟨hv, ?_⟩⟩
  rw [allBelow_eq_all, List.all_eq_true]
  intro c _
  split
  · rename_i b hb
    rw [allBelow_eq_all, List.all_eq_true]
    intro i hi
    obtain ⟨x, hx⟩ := (h c b hb i).2 (List.mem_range.1 hi)
    simp only [hx]
  · rfl

/-- At a memory whose blocks hold data bytes below their sizes (`Mem.DataBelow`), the data
check of `size` bytes of block `c` (`Mem.dataBytes?`) is that the block exists and has at least
`size` bytes: for every such memory, block number and size. -/
theorem Mem.dataBytes?_of_data {m : Mem} (h : m.DataBelow) (c size : Nat) :
    m.dataBytes? c size = (m.blocks c).any fun b => decide (size ≤ b.size) := by
  unfold Mem.dataBytes?
  cases hb : m.blocks c with
  | none => rfl
  | some b =>
    simp only [Option.any_some]
    rw [Bool.eq_iff_iff, allBelow_eq_all, List.all_eq_true, decide_eq_true_iff]
    constructor
    · intro ha
      refine Nat.le_of_not_lt fun hlt => ?_
      have hs := ha b.size (List.mem_range.2 hlt)
      split at hs
      · rename_i x hx
        exact Nat.lt_irrefl _ ((h c b hb _).1 ⟨x, hx⟩)
      · cases hs
    · intro hs i hi
      obtain ⟨x, hx⟩ := (h c b hb i).2 (Nat.lt_of_lt_of_le (List.mem_range.1 hi) hs)
      simp only [hx]

/-- At a memory whose blocks hold data bytes below their sizes (`Mem.DataBelow`), with `next`
positive and no block 0, the start's check of the memory (`Mem.checkClosed`) passes exactly when
every pointer of the values `vs` names a number below `next`: for every such memory and list of
values. -/
theorem Mem.checkClosed_of_data {m : Mem} (h : m.DataBelow) (hp : 0 < m.next)
    (h0 : m.blocks 0 = none) (vs : List Val) :
    (m.checkClosed vs).toBool = decide (Val.bounds vs ≤ m.next) := by
  have hc : ¬(m.next = 0 ∨ (m.blocks 0).isSome) := by
    rw [h0]; simp only [Option.isSome_none, Bool.false_eq_true, or_false]; omega
  rw [Mem.checkClosed, ite_eq_right_of_eq_false _ _ (eq_false hc), Mem.namesBelow_of_data h]
  by_cases hv : Val.bounds vs ≤ m.next
  · rw [decide_eq_true hv]; rfl
  · rw [decide_eq_false hv]; rfl

/-- **The caller's side at a memory of data bytes, reading no byte but the maps' cells**: for
every footprint `F`, function, layout, arguments and memory `m` whose blocks hold data bytes below
their sizes (`Mem.DataBelow`), with `next` positive and no block 0, `Kernel.Foot.pre?` is its
definition with the memory's check (`Mem.checkClosed`) replaced by the arguments' pointers' bound
(`Mem.checkClosed_of_data`) and each read buffer's data check (`Mem.dataBytes?`) by its block's
size (`Mem.dataBytes?_of_data`); its third conjunct from the end, the maps' test
(`Kernel.mapsOk`), reads the maps' blocks' bytes, and is `true` at a footprint with no map
(`Kernel.mapsOk_nil`); the last two, the words' test (`Kernel.wordsAt`) and the bounds' test
(`Kernel.belowAt`), read the arguments alone. -/
theorem Kernel.Foot.pre?_of_data (F : Kernel.Foot) (fn : Func) (l : Layout) (args : List Val)
    {m : Mem} (h : m.DataBelow) (hp : 0 < m.next) (h0 : m.blocks 0 = none) :
    F.pre? fn l args m =
      (decide (Val.bounds args ≤ m.next) && args.length == fn.params.length &&
        (fn.checkArgs l m args).toBool && Kernel.byvalOk l fn args && Kernel.attrsOk l fn args m &&
        fn.byvalPlaced l args &&
        F.bufs.all (fun e => match Kernel.argBlock fn args e.param with
          | some c => m.buffer? c (e.extent.eval args) e.align e.writes &&
              m.fits? l c (e.extent.eval args) &&
              (!e.reads || (m.blocks c).any fun b => decide (e.extent.eval args ≤ b.size)) &&
              decide (e.extent.eval args < 2 ^ ((l.ptr e.space).1 - 1)) &&
              m.fitsIn? l c e.space (e.extent.eval args)
          | none => false) &&
        decide (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup &&
        F.scalars.all (·.ok? args) && Kernel.intsAt fn args F.factors &&
        Kernel.mapsOk l fn args m F.maps && Kernel.wordsAt args F.words &&
        Kernel.belowAt args F.below) := by
  simp only [Kernel.Foot.pre?, Kernel.FootBuf.ok?, Mem.checkClosed_of_data h hp h0,
    Mem.dataBytes?_of_data h]
  rfl

-- `Kernel.Foot.pre?_of_data` at 8553d32d (its right side without the bounds' test):
-- it holds at a footprint with no bound (`Kernel.belowAt_nil`), and not at one whose bound's
-- extent is above its number.
example (F : Kernel.Foot) (hb : F.below = []) (fn : Func) (l : Layout) (args : List Val)
    {m : Mem} (h : m.DataBelow) (hp : 0 < m.next) (h0 : m.blocks 0 = none) :
    F.pre? fn l args m =
      (decide (Val.bounds args ≤ m.next) && args.length == fn.params.length &&
        (fn.checkArgs l m args).toBool && Kernel.byvalOk l fn args && Kernel.attrsOk l fn args m &&
        fn.byvalPlaced l args &&
        F.bufs.all (fun e => match Kernel.argBlock fn args e.param with
          | some c => m.buffer? c (e.extent.eval args) e.align e.writes &&
              m.fits? l c (e.extent.eval args) &&
              (!e.reads || (m.blocks c).any fun b => decide (e.extent.eval args ≤ b.size)) &&
              decide (e.extent.eval args < 2 ^ ((l.ptr e.space).1 - 1)) &&
              m.fitsIn? l c e.space (e.extent.eval args)
          | none => false) &&
        decide (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup &&
        F.scalars.all (·.ok? args) && Kernel.intsAt fn args F.factors &&
        Kernel.mapsOk l fn args m F.maps && Kernel.wordsAt args F.words) := by
  rw [Kernel.Foot.pre?_of_data F fn l args h hp h0, hb, Kernel.belowAt_nil, Bool.and_true]

-- `Kernel.Foot.pre?_of_data` at 86946cd7 (its right side without the words' test): it holds at a
-- footprint with no word (`Kernel.wordsAt_nil`) and no bound (`Kernel.belowAt_nil`), and not at
-- one whose word's argument is not a word of its width.
example (F : Kernel.Foot) (hw : F.words = []) (hb : F.below = []) (fn : Func) (l : Layout)
    (args : List Val) {m : Mem} (h : m.DataBelow) (hp : 0 < m.next) (h0 : m.blocks 0 = none) :
    F.pre? fn l args m =
      (decide (Val.bounds args ≤ m.next) && args.length == fn.params.length &&
        (fn.checkArgs l m args).toBool && Kernel.byvalOk l fn args && Kernel.attrsOk l fn args m &&
        fn.byvalPlaced l args &&
        F.bufs.all (fun e => match Kernel.argBlock fn args e.param with
          | some c => m.buffer? c (e.extent.eval args) e.align e.writes &&
              m.fits? l c (e.extent.eval args) &&
              (!e.reads || (m.blocks c).any fun b => decide (e.extent.eval args ≤ b.size)) &&
              decide (e.extent.eval args < 2 ^ ((l.ptr e.space).1 - 1)) &&
              m.fitsIn? l c e.space (e.extent.eval args)
          | none => false) &&
        decide (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup &&
        F.scalars.all (·.ok? args) && Kernel.intsAt fn args F.factors &&
        Kernel.mapsOk l fn args m F.maps) := by
  rw [Kernel.Foot.pre?_of_data F fn l args h hp h0, hw, hb, Kernel.wordsAt_nil, Kernel.belowAt_nil,
    Bool.and_true, Bool.and_true]

-- `Kernel.Foot.pre?_of_data` at a3d5abb3 (its right side without the maps' test): it holds at a
-- footprint with no map (`Kernel.mapsOk_nil`), no word (`Kernel.wordsAt_nil`) and no bound
-- (`Kernel.belowAt_nil`), and not at one whose map's block has a cell at or above the map's extent.
example (F : Kernel.Foot) (hm : F.maps = []) (hw : F.words = []) (hb : F.below = []) (fn : Func)
    (l : Layout) (args : List Val) {m : Mem} (h : m.DataBelow) (hp : 0 < m.next)
    (h0 : m.blocks 0 = none) :
    F.pre? fn l args m =
      (decide (Val.bounds args ≤ m.next) && args.length == fn.params.length &&
        (fn.checkArgs l m args).toBool && Kernel.byvalOk l fn args && Kernel.attrsOk l fn args m &&
        fn.byvalPlaced l args &&
        F.bufs.all (fun e => match Kernel.argBlock fn args e.param with
          | some c => m.buffer? c (e.extent.eval args) e.align e.writes &&
              m.fits? l c (e.extent.eval args) &&
              (!e.reads || (m.blocks c).any fun b => decide (e.extent.eval args ≤ b.size)) &&
              decide (e.extent.eval args < 2 ^ ((l.ptr e.space).1 - 1)) &&
              m.fitsIn? l c e.space (e.extent.eval args)
          | none => false) &&
        decide (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup &&
        F.scalars.all (·.ok? args) && Kernel.intsAt fn args F.factors) := by
  rw [Kernel.Foot.pre?_of_data F fn l args h hp h0, hm, hw, hb, Kernel.mapsOk_nil,
    Kernel.wordsAt_nil, Kernel.belowAt_nil, Bool.and_true, Bool.and_true, Bool.and_true]

namespace Witness

/-- The little-endian bytes of cells `xs` of `w` bytes each hold a data byte at exactly the
positions below `w * xs.length`, for every width, list of cells and position. -/
theorem leBytes_data (w : Nat) (xs : List Nat) (i : Nat) :
    (∃ x, (xs.flatMap (leBytes w)).getD i .undef = .byte x) ↔ i < w * xs.length := by
  have hlen : (xs.flatMap (leBytes w)).length = w * xs.length := by
    induction xs with
    | nil => simp
    | cons x xs ih => simp [List.flatMap_cons, leBytes, ih, Nat.mul_succ, Nat.add_comm]
  rw [← hlen, List.getD_eq_getElem?_getD]
  constructor
  · intro ⟨x, hx⟩
    refine Nat.lt_of_not_le fun hle => ?_
    rw [List.getElem?_eq_none hle] at hx
    cases hx
  · intro hi
    rw [List.getElem?_eq_getElem hi]
    have hm := List.getElem_mem hi
    simp only [List.mem_flatMap, leBytes, List.mem_map] at hm
    obtain ⟨_, _, j, _, hj⟩ := hm
    exact ⟨_, by rw [Option.getD_some, ← hj]⟩

/-- `allocAll` keeps `Mem.DataBelow`, for every layout, memory, address, list of buffers, list
of read-only flags and list of slot counts. -/
theorem allocAll_data {l : Layout} :
    ∀ {m : Mem} (a : Nat) (bs : List (Nat × List Nat)) (ro : List Bool) (al : List Nat),
      m.DataBelow → (allocAll l m a bs ro al).DataBelow
  | _, _, [], _, _, h => h
  | m, _, (w, xs) :: bs, _, _, h => by
    refine allocAll_data _ bs _ _ fun c b hc i => ?_
    simp only [Mem.alloc, Mem.set] at hc
    split at hc
    · cases hc
      simp only [ByteTree.bytesOf_eq]
      exact leBytes_data w xs i
    · exact h c b hc i

/-- `allocAll` adds one block number per buffer to `next`, for every layout, memory, address,
list of buffers, list of read-only flags and list of slot counts. -/
theorem allocAll_next {l : Layout} :
    ∀ {m : Mem} (a : Nat) (bs : List (Nat × List Nat)) (ro : List Bool) (al : List Nat),
      (allocAll l m a bs ro al).next = m.next + bs.length
  | _, _, [], _, _ => rfl
  | m, _, (w, xs) :: bs, _, _ => by
    rw [allocAll, allocAll_next]
    simp only [Mem.alloc, Mem.set, List.length_cons]
    omega

/-- `allocAll` on a memory with `next` positive and no block 0 adds no block 0, for every
layout, memory, address, list of buffers, list of read-only flags and list of slot counts. -/
theorem allocAll_zero {l : Layout} :
    ∀ {m : Mem} (a : Nat) (bs : List (Nat × List Nat)) (ro : List Bool) (al : List Nat),
      0 < m.next → m.blocks 0 = none → (allocAll l m a bs ro al).blocks 0 = none
  | _, _, [], _, _, _, h => h
  | m, _, (w, xs) :: bs, _, _, hp, h => by
    refine allocAll_zero _ bs _ _ (by simp only [Mem.alloc, Mem.set]; omega) ?_
    simp only [Mem.alloc, Mem.set]
    rw [ite_eq_right_of_eq_false _ _ (eq_false (Nat.ne_of_lt hp)), h]

/-- **The memory of any list of buffers holds data bytes below its blocks' sizes**
(`Mem.DataBelow`), for every layout, list of buffers, list of read-only flags and list of slot
counts. -/
theorem mem_data (l : Layout) (bs : List (Nat × List Nat)) {ro : List Bool} {al : List Nat} :
    (mem l bs ro al).DataBelow :=
  allocAll_data _ bs ro al fun _ _ h => by cases h

/-- The memory of a list of buffers has `next` one more than the number of buffers, for every
layout, list of buffers, list of read-only flags and list of slot counts. -/
theorem mem_next (l : Layout) (bs : List (Nat × List Nat)) {ro : List Bool} {al : List Nat} :
    (mem l bs ro al).next = bs.length + 1 := by
  rw [mem, allocAll_next, Nat.add_comm]

/-- The memory of a list of buffers has `next` positive (`mem_next`), for every layout, list of
buffers, list of read-only flags and list of slot counts. -/
theorem mem_pos (l : Layout) (bs : List (Nat × List Nat)) {ro : List Bool} {al : List Nat} :
    0 < (mem l bs ro al).next := by
  rw [mem_next]; omega

/-- The memory of a list of buffers has no block 0, for every layout, list of buffers, list of
read-only flags and list of slot counts. -/
theorem mem_zero (l : Layout) (bs : List (Nat × List Nat)) {ro : List Bool} {al : List Nat} :
    (mem l bs ro al).blocks 0 = none :=
  allocAll_zero _ bs ro al Nat.one_pos rfl

end Witness

end MojoProof.Sem
