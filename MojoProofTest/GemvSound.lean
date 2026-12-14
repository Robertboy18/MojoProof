import MojoProofTest.GemvWarpWord
import MojoProof.Sym.SigKernel
import MojoProof.Tile.Words

/-!
# gemv_kernel's grid is sound, and its output rows are the kernel's rounded sums

MojoProofTest/GemvWarpRun.lean's `Lanes.grid_run_inv_any` has the warps of gemv_kernel (`gemv`,
MojoProofTest/SymLane.lean, gemv_kernel float32 `b79a852b`) run as one canonical run
(`CanonRun`) to a memory where each in-range warp's row word loads, and carries every invariant
of memories that each warp's run keeps. This file adds the trace: every event of the run is one
of `Ev`, and such a trace has no race and keeps the promise of `!invariant.load`. With the row
words' values (the section in `MojoProofTest.GemvDet`), gemv_kernel is sound at `sig` for the
rows' values at each oracle family (`GemvDet.kernel_det`, through Theorem 0 at `sig`,
`kernel_sound_sig` in MojoProof/Sym/SigKernel.lean), so it is sound against
`MojoProof.Core.Spec.matVec` (`kernel_sound_any`), and the start's grid is sound (`Grid.Sound`,
`grid_sound_any`).

* `Ev`: a lane's events, as gemv_kernel's IR has them (tests/corpus/gemv/, the `.ll` of
  `b79a852b`): the accesses of its own `alloca` slots (`%7`, `%8`, `%9`: stores at lines 29, 32
  and 37, loads at lines 39, 40, 43 and 44), its loads of the matrix and the vector (lines 98 and
  99, `!invariant.load`), and lane 0's store of its row's word (line 136, `store float %99, ptr
  %37`), which a warp whose row is `M` or more does not reach (line 56's branch to `%43`);
* `writer`, `racy_ev`: no race among such events (`racy_eq_false_of_writers`): a slot's bytes
  are its owner's (`Mem.fresh` numbers a thread's `alloca`s by its thread), the bytes of row `i`
  of the output are thread `32 i`'s, and the matrix and the vector are only read;
* `kept_ev`: such a trace keeps the promise (`kept_of_split`): the `!invariant.load`s read the
  matrix and the vector, which no event writes;
* `mem0_trace`, `ext_out`, `lanes_ext`, `out_ext`: a warp's run
  extends the trace by events of `Ev` (`Ext`) if each lane's run from its second `idx` shuffle
  (`%25`) to its next wait (`Lanes.mem2`) or its end (`Out.memE`) does: the `alloca`s log
  nothing, the butterfly shuffles change no memory, and the last phase (`GemvThread.out`) logs
  lane 0's store only;
* `slotEv_ev`, `out_events`, `lanes_events`: each lane does: a lane of a warp whose row is `M`
  or more, from `%25` to its end, accesses its own `alloca` slots only (`Out.memE_ext`), and a
  lane of a warp whose row is below `M`, from `%25` to `%78`'s first shuffle, accesses its own
  `alloca` slots and reads the matrix and the vector only (`Lanes.mem2_ext`);
* `rowsObs`, `RowsDot`, `RowsRule`, `starts`: the output rows (loaded by the `who` the start
  gives thread `32 i`), `grid_rows_any`' relation of them (each row its `warpDot` up to NaNs), the
  rule of `MojoProof.Core.Spec.matVec (MojoProof.Core.laneVecGrade 32 5 _)`, which rows that load as their
  `warpDot`s up to NaNs meet (`MojoProof.Tile.warpDot_matVec_holds`), and the launch's start on
  a memory closed for its arguments (`Grid.start_of_check`);
* in `namespace MojoProofTest.GemvDet`, the rows' values: `loopNums`, `shflStep`, `roundNum`,
  `laneSum`, `rowVal`, `RowsEq` (each lane `l` of row `i`'s warp sums every 32nd factor pair of
  row `i` from pair `l` from `+0`, `dotLoop true` at thread `32 i + l`'s oracle numbers, then
  the warp's five `shfl.sync.bfly` rounds add each lane's value and its partner's, each sum's NaN
  the thread's oracle number chooses, and lane 0's value is the row; the formats are
  parameters); `rowsEq_words`, `rowsEq_holds`, `rowsEq_rule`, `rowsEq_dot` (such rows are their
  `warpDot`s up to NaNs, so they meet the matrix-vector rule for every IEEE format, and
  `RowsDot` at the start); `bflyRoundsAt_congr_lt`, `thread_k`, `lo_eq`, `word_eq` (a warp's
  lane-0 word from the start is `rowVal`, by `word_sums`); `rows_eq_of_loads`, `grid_det_end`
  (at a one-dimensional launch whose warps' rows cover the matrix's rows, the warps' canonical
  run ends at a memory with no race, the promise kept and the output rows the rows' values:
  `Lanes.grid_run_inv_any` at the invariant "the trace since the start is of `Ev`", the rows at the
  same run's memory); `kernel_det` (gemv_kernel is sound at `sig` for `RowsEq` at every address
  choice and the oracle family `oracle`, the admission `ω.2 = oracle`: `CanonRun.start_done`,
  `Grid.not_bad`, `kernel_sound_sig`);
* `grid_sound_any`, `kernel_sound_any`: corollaries: on a caller's memory meeting `Mem.BytesIn`
  the start's grid is sound for `RowsDot` (`grid_det_end`, `CanonRun.start_sound`, `rowsEq_dot`);
  gemv_kernel is sound at `sig` at every address choice and oracle family (the admission `True`)
  for `RowsRule` (`kernel_det` at each choice's oracle family, `rowsEq_rule`); `grid_sound` and
  `kernel_sound` take the address choice below `2 ^ 60`;
* instances, every premise proved (`GemvThread.mem_caller`), no run evaluated: the example after
  `kernel_sound` (`grid_sound_any`, one warp, from `starts`) and `sound64` (two warps, `words`);
* `row_race`: why the launch is one-dimensional: at one block of 32 × 2 threads, two warps have
  row 0, and their lanes 0's stores at row 0 race.

`rowsObs`, `RowsDot` and `RowsRule` are the cases at gemv_kernel (binary32) of
MojoProof/Tile/Words.lean's `MojoProof.Tile.warpObs`, `MojoProof.Tile.WarpWords` and
`MojoProof.Tile.Loads`, which MojoProofTest/GevmSpec.lean also uses for gevm_kernel's columns.
The rows' values are in this file, not in MojoProofTest/GemvDet.lean, because `kernel_sound_any`
is their corollary and MojoProofTest/GemvObs.lean's witnesses, which MojoProofTest/GemvDet.lean
imports, use `kernel_sound_any`.

`Grid.sound_cells` (MojoProof/Sem/Shared.lean) is not used: its `racy_kept_of_cells` takes
every block other than the output cells read-only, and gemv_kernel writes its `alloca` slots.

Tests of one program, gemv_kernel float32 `b79a852b`.
-/

namespace MojoProofTest.GemvSound

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.SymLane
open MojoProofTest.GemvShfl MojoProofTest.GemvLoopBfly
open MojoProofTest.GemvWarpRun MojoProofTest.GemvWarpWord
open FloatLib.Floats.Formats.BinaryInterchange

/-- The events of gemv_kernel's lanes, for every number `N` (the warps' `next`), output block
`p0`, matrix and vector blocks `bA` and `bV` and row count `M`: an access with no `atomicrmw`
that is an access with no `!invariant.load` of a block from `N` on whose `Nat.unpair` of
`b - N` has the accessing thread first (its own `alloca` slot, `Mem.fresh`), a read of the
matrix's or the vector's block, or a 4-byte access with no `!invariant.load` at row `n / 32` of
`p0` by a thread `n` first in its warp (`n % 32 = 0`) with `n / 32 < M`. -/
def Ev (N p0 bA bV M : Nat) (e : Event) : Prop :=
  ∃ a, e = .access a ∧ a.atomic = none ∧
    ((N ≤ a.ptr.block ∧ (Nat.unpair (a.ptr.block - N)).1 = a.who.thread ∧
        a.invariant = false) ∨
      (a.write = false ∧ (a.ptr.block = bA ∨ a.ptr.block = bV)) ∨
      (a.ptr = ⟨p0, ((a.who.thread / 32 * 4 : Nat) : Int)⟩ ∧ a.len = 4 ∧
        a.who.thread % 32 = 0 ∧ a.who.thread / 32 < M ∧ a.invariant = false))

/-- The writer of byte `i` of block `b` in every phase, for every number `N` and output block
`p0`: for a block from `N` on, the thread first in `Nat.unpair (b - N)` (an `alloca` slot's
owner, `Mem.fresh`); in `p0`, the first thread `32 (i / 4)` of the warp of row `i / 4`; none
elsewhere. -/
def writer (N p0 : Nat) (_ : Nat) (b : Nat) (i : Int) : Option Nat :=
  if N ≤ b then some (Nat.unpair (b - N)).1 else if b = p0 then some (32 * (i.toNat / 4))
  else none

/-- **No race among gemv_kernel's lanes' events**, for every launch `L`, number `N`, blocks
`p0`, `bA` and `bV` below `N` with `bA` and `bV` not `p0`, row count `M` and trace `tr` with the
premises of `MojoProof.Core.racy_iff`: if every event of `tr` is one of `Ev`, `tr` has no data race
(`MojoProof.Core.racy` at `sig`). `racy_eq_false_of_writers` at `writer`, each thread its own tile: a
slot's bytes are its owner's, row `i`'s bytes of `p0` are thread `32 i`'s, and the matrix and the
vector are only read. -/
theorem racy_ev {L : Launch} {N p0 bA bV M : Nat} {tr : List Event} (hp : p0 < N)
    (hA : bA < N) (hV : bV < N) (hA0 : bA ≠ p0) (hV0 : bV ≠ p0)
    (he : ∀ e ∈ tr, Ev N p0 bA bV M e)
    (hU : ∀ a, Event.access a ∈ tr → a.who.thread < volume L.grid * volume L.block ∧
      a.who.cta = a.who.thread / volume L.block) (hs : Trace.Shaped tr.reverse) :
    MojoProof.Core.racy sig (tr.map (Event.toCore L)).reverse = false := by
  refine racy_eq_false_of_writers (W := writer N p0) (own := fun _ n => n) hU hs ?_
    (fun _ _ _ _ _ _ => rfl) (fun _ _ _ _ _ _ _ h => h)
  intro x hx i h1 h2
  obtain ⟨a, ha, -, hc⟩ := he _ (mem_phases hx)
  have e := Event.access.inj ha
  subst e
  rcases hc with ⟨hN, hu, -⟩ | ⟨hw, hb⟩ | ⟨hptr, hlen, h32, -, -⟩
  · left
    simp only [writer, hN, ↓reduceIte, hu]
  · right
    have h3 : ¬ N ≤ x.1.ptr.block := by omega
    have h4 : x.1.ptr.block ≠ p0 := by rcases hb with hb | hb <;> rw [hb] <;> assumption
    simp only [writer, h3, h4, ↓reduceIte, hw, and_self]
  · left
    have hb : x.1.ptr.block = p0 := by rw [hptr]
    have ho : x.1.ptr.off = ((x.1.who.thread / 32 * 4 : Nat) : Int) := by rw [hptr]
    rw [ho] at h1 h2
    rw [hlen] at h2
    have h3 : ¬ N ≤ p0 := by omega
    obtain ⟨q, rfl⟩ := Int.eq_ofNat_of_zero_le (by omega : (0 : Int) ≤ i)
    simp only [writer, hb, h3, ↓reduceIte, Int.toNat_natCast, Option.some.injEq]
    omega

/-- **gemv_kernel's lanes' events keep the promise of `!invariant.load`**, for every launch, number
`N`, blocks `bA` and `bV` below `N` and not `p0`, row count `M` and trace `tr`: if every event of
`tr` is one of `Ev`, `tr` keeps it (`MojoProof.Core.kept` at `sig`). `kept_of_split` at the blocks `p0`
and those from `N` on: the `!invariant.load`s are reads of `bA` and `bV`, and the accesses that
write are at `p0` and the slots. -/
theorem kept_ev {L : Launch} {N p0 bA bV M : Nat} {tr : List Event} (hA : bA < N) (hV : bV < N)
    (hA0 : bA ≠ p0) (hV0 : bV ≠ p0) (he : ∀ e ∈ tr, Ev N p0 bA bV M e) :
    MojoProof.Core.kept sig (tr.map (Event.toCore L)).reverse = true := by
  refine kept_of_split (W := fun b => b = p0 ∨ N ≤ b) (fun a ha hi => ?_) (fun a ha hw => ?_)
  · obtain ⟨a', ha', -, hc⟩ := he _ ha
    have e := Event.access.inj ha'
    subst e
    rcases hc with ⟨-, -, h⟩ | ⟨-, hb⟩ | ⟨-, -, -, -, h⟩
    · rw [h] at hi
      cases hi
    · rintro (h | h) <;> rcases hb with hb | hb <;> omega
    · rw [h] at hi
      cases hi
  · obtain ⟨a', ha', hat, hc⟩ := he _ ha
    have e := Event.access.inj ha'
    subst e
    rcases hc with ⟨h, -, -⟩ | ⟨hw', -⟩ | ⟨hptr, -⟩
    · exact .inr h
    · cases hi : a.invariant <;>
        simp [Access.kind, hat, hw', hi, MojoProof.Core.Kind.writes] at hw
    · exact .inl (by rw [hptr])

/-- For every warp of gemv_kernel, the lanes' `alloca`s keep the trace (`Mem.alloc_trace`). -/
theorem mem0_trace (w : Alloc) : ∀ j, (w.mem0 j).trace = w.m.trace
  | 0 => rfl
  | j + 1 => by
    simp only [Alloc.mem0, GemvEntryRun.slots, Mem.alloc_trace]
    exact mem0_trace w j

/-- **A thread's final memory logs its store only**: for every property `P` of events, layout
`l`, thread `who`, value, block numbers `p0`, `b7`, `b8`, `b9`, offset `o`, decidable `z` and
memory `my`: `GemvThread.out` extends `my`'s trace by events of `P` if the binary32 store of
`who` at offset `o` of `p0` is of `P` when `z` holds (`Ext.store`, MojoProof/Sym/SigKernel.lean;
the dead slots log nothing, `Mem.foldl_setLive_trace`). -/
theorem ext_out {P : Event → Prop} (l : Layout) (who : Who) (x : Val) (p0 b7 b8 b9 : Nat)
    (o : Int) (z : Prop) [Decidable z] (my : Mem)
    (hP : z → P (.access ⟨who, ⟨p0, o⟩, l.stored (.fp .float), true, none, false⟩)) :
    Ext P my (GemvThread.out l who x p0 b7 b8 b9 o z my) := by
  unfold GemvThread.out
  refine (fun m' (h : Ext P my m') => h.trans (Ext.of_trace (Mem.foldl_setLive_trace _ _ _))) _ ?_
  by_cases hz : z
  · simp only [hz, ↓reduceIte]
    exact Ext.store (hP hz)
  · simp only [hz, ↓reduceIte]
    exact Ext.refl _ _

/-- **An in-range warp's events**: gemv_kernel, for every warp `w` with its premises
(`Lanes.Pre`) whose first thread `k` is its context's thread, a multiple of 32 with row
`k / 32`, and every number `N`: if each lane's run from `%25`'s shuffle to `%78`'s first
(`Lanes.mem2`) extends the trace by events of `Ev`, the warp's run to `mem7 32` does: the
`alloca`s log nothing (`mem0_trace`), the butterfly shuffles change no memory (`mem7 0` is
`mem2 32`), and the last phase logs lane 0's store at row `k / 32` (`ext_out`, `lid_eq`). -/
theorem lanes_ext {bA bV N : Nat} {w : Lanes} (h : w.Pre bA bV)
    (hwk : (w.c w.k).who.thread = w.k) (hk : w.k % 32 = 0) (hr : w.r.val = w.k / 32)
    (h2 : ∀ j < 32, Ext (Ev N w.p0 bA bV w.M) (w.mem2 j) (w.mem2 (j + 1))) :
    Ext (Ev N w.p0 bA bV w.M) w.m (w.mem7 32) := by
  have e0 : Ext (Ev N w.p0 bA bV w.M) w.m (w.mem2 0) := Ext.of_trace (mem0_trace w.toAlloc 32)
  have e7 : ∀ j < 32, Ext (Ev N w.p0 bA bV w.M) (w.mem7 j) (w.mem7 (j + 1)) := by
    intro j hj
    refine ext_out gemv.prog.layout _ _ _ _ _ _ _ _ (w.mem7 j) fun hz => ?_
    have hj0 : j = 0 := (Lanes.lid_eq h hj).symm.trans hz
    subst hj0
    have hw : (w.c (w.k + 0)).who.thread = w.k := hwk
    refine ⟨_, rfl, rfl, .inr (.inr ⟨?_, rfl, ?_, ?_, rfl⟩)⟩
    · show (⟨w.p0, ((w.r.val * 4 : Nat) : Int)⟩ : Ptr) = ⟨w.p0, _⟩
      rw [hw, hr]
    · rw [hw]
      exact hk
    · rw [hw, ← hr]
      exact w.r.isLt
  exact (e0.trans (Ext.chain h2 32 le_rfl)).trans (Ext.chain e7 32 le_rfl)

/-- **An out-of-range warp's events**: gemv_kernel, for every warp `w` whose row is `M` or more
and every number `N`: if each lane's run from `%25`'s shuffle to its end (`Out.memE`) extends
the trace by events of `Ev`, the warp's run to `memE 32` does (the `alloca`s log nothing,
`mem0_trace`). -/
theorem out_ext {bA bV N : Nat} {w : Out}
    (hE : ∀ j < 32, Ext (Ev N w.p0 bA bV w.M) (w.memE j) (w.memE (j + 1))) :
    Ext (Ev N w.p0 bA bV w.M) w.m (w.memE 32) :=
  (Ext.of_trace (mem0_trace w.toAlloc 32)).trans (Ext.chain hE 32 le_rfl)

/-- **A slot access is one of `Ev`**, for every memory `m`, thread `who`, step numbers `k₀`,
`k₁`, `k₂`, blocks `p0`, `bA`, `bV`, row count `M` and event: an access of `SlotEv` at the
blocks `m.fresh who.thread kᵢ` is one of `Ev` at `m.next`: its block is from `next` on, and the
`Nat.unpair` of the block minus `next` has the accessing thread first (`Mem.fresh`). -/
theorem slotEv_ev {m : Mem} {who : Who} {k₀ k₁ k₂ p0 bA bV M : Nat} {e : Event}
    (h : GemvEntryRun.SlotEv who (m.fresh who.thread k₀) (m.fresh who.thread k₁)
      (m.fresh who.thread k₂) e) :
    Ev m.next p0 bA bV M e := by
  obtain ⟨a, rfl, hw, hat, hi, hb⟩ := h
  obtain ⟨k, hk⟩ : ∃ k, a.ptr.block = m.fresh who.thread k := by
    rcases hb with hb | hb | hb <;> exact ⟨_, hb⟩
  refine ⟨a, rfl, hat, .inl ⟨?_, ?_, hi⟩⟩
  · rw [hk, Mem.fresh]
    exact Nat.le_add_right _ _
  · rw [hk, Mem.fresh, Nat.add_sub_cancel_left, Nat.unpair_pair, hw]

/-- **The events of a warp whose row is `M` or more**: gemv_kernel, for every warp `w` with its
premises (`Out.Pre`) and lane `j < 32`: lane `j`'s run from `%25`'s shuffle to its end extends
`memE j`'s trace by events of `Ev` at the warp's `next`, its accesses of its own `alloca` slots
(`Out.memE_ext`, `slotEv_ev`). -/
theorem out_events {bA bV : Nat} {w : Out} (h : w.Pre bA bV) {j : Nat} (hj : j < 32) :
    Ext (Ev w.m.next w.p0 bA bV w.M) (w.memE j) (w.memE (j + 1)) :=
  (Out.memE_ext h hj).mono fun _ he => slotEv_ev (m := w.m)
    (k₀ := (w.t (w.k + j)).k + 0) (k₁ := (w.t (w.k + j)).k + 1) (k₂ := (w.t (w.k + j)).k + 2) he

/-- **The events of a warp whose row is below `M`**: gemv_kernel, for every warp `w` with its
premises (`Lanes.Pre`) and lane `j < 32`: lane `j`'s run from `%25`'s shuffle to `%78`'s first
extends `mem2 j`'s trace by events of `Ev` at the warp's `next`, its accesses of its own `alloca`
slots and its reads of the matrix and the vector (`Lanes.mem2_ext`, `slotEv_ev`). -/
theorem lanes_events {bA bV : Nat} {w : Lanes} (h : w.Pre bA bV) {j : Nat} (hj : j < 32) :
    Ext (Ev w.m.next w.p0 bA bV w.M) (w.mem2 j) (w.mem2 (j + 1)) :=
  (Lanes.mem2_ext h hj).mono fun _ he => he.elim
    (fun he => slotEv_ev (m := w.m) (k₀ := (w.t (w.k + j)).k + 0)
      (k₁ := (w.t (w.k + j)).k + 1) (k₂ := (w.t (w.k + j)).k + 2) he)
    fun ⟨a, e, hw, hat, hb⟩ => ⟨a, e, hat, .inr (.inl ⟨hw, hb⟩)⟩

/-- The output rows of a memory, for every launch `L`, row count `M` and output block `p0`:
row `i`'s binary32 load at offset `4 i` of `p0` by thread `32 i` of `L`
(`⟨32 i, 32 i / volume L.block⟩`, the `who` the start gives it, `Grid.start_ctx`), for each
`i < M`: `MojoProof.Tile.warpObs` at gemv_kernel's layout and binary32, 4 bytes a word at that
layout (gemv IR line 136 stores row `i` from lane 0 of warp `i`, which is thread `32 i` at gemv's
launches, where 32 divides the block's `x` side). It reads only the blocks (`Mem.load_of_block`),
and names no start's contexts. -/
def rowsObs (L : Launch) (M p0 : Nat) (m : Mem) : Option (Fin M → Except Fault Val) :=
  MojoProof.Tile.warpObs gemv.prog.layout .float L M p0 m

/-- `grid_rows_any`' relation of the output rows, for every launch, grid, contexts, sizes, output
block, matrix and vector: each row `i < M` loads as a word that is row `i`'s
`MojoProof.Sem.warpDot true` at the loop oracle numbers of the warp from thread `32 i` up to
NaNs (`NaNEq`): `MojoProof.Tile.WarpWords` at the pairs `matVecPairs A v`. -/
def RowsDot (L : Launch) (g : Grid) (c : Nat → Ctx) (M K p0 : Nat)
    (A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K])
    (v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]) (f : Fin M → Except Fault Val) :
    Prop :=
  MojoProof.Tile.WarpWords .float true
    (fun i => lo (Lanes.ofStart L g c (32 * i.val) M K p0 A v i) i) (matVecPairs A v) f


/-- The matrix-vector rule's relation of the output rows, for every sizes `M`, `K`, width `bits`
and input words `I`: the rows load as binary32 words `W i` (`Val.ofFloat`) that meet the rule of
`MojoProof.Core.Spec.matVec (MojoProof.Core.laneVecGrade 32 5 fun n => ⌈n / 32⌉)` at size `(M, K)`, encoding
`MojoProof.Tile.matVecEnc FloatTy.float.fmt bits` and inputs `I` (`MojoProof.Core.FloatRule.Holds`):
`MojoProof.Tile.Loads` at that rule. It names no oracle. -/
def RowsRule {M : Nat} (K bits : Nat)
    (I : (MojoProof.Tile.matVecEnc FloatTy.float.fmt bits (M, K)).inp.Words)
    (f : Fin M → Except Fault Val) : Prop :=
  MojoProof.Tile.Loads .float
    ((MojoProof.Core.Spec.matVec (MojoProof.Core.laneVecGrade (2 ^ 5) 5 fun n => (n + 2 ^ 5 - 1) / 2 ^ 5)
        (MojoProof.Core.laneVecGrade_mono _ _ _)).rule.Holds (M, K)
        (MojoProof.Tile.matVecEnc FloatTy.float.fmt bits (M, K)) I) f

-- `rows_holds`' statement at f6df072, from `MojoProof.Tile.warpDot_matVec_holds` (its proof): rows
-- that load as their `warpDot`s up to NaNs meet `RowsRule`. `GemvDet.rowsEq_holds` grades the
-- runs' rows this way.
example (bits : Nat) {M K : Nat} {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]}
    {I : (MojoProof.Tile.matVecEnc FloatTy.float.fmt bits (M, K)).inp.Words}
    (hA : ∀ i j, I (.inl (i, j)) = TorchLean.Tensor.get2 A i j)
    (hv : ∀ j, I (.inr j) = v.getScalar j) {o : Fin M → Nat → Nat → Nat × Nat}
    {f : Fin M → Except Fault Val}
    (h : MojoProof.Tile.WarpWords .float true o (matVecPairs A v) f) : RowsRule K bits I f :=
  h.loads fun _ hW => MojoProof.Tile.warpDot_matVec_holds (σ := (M, K)) rfl bits true o A v hA hv hW

/-- **gemv_kernel's launch starts** (test of gemv_kernel, for every launch, argument values
`p0`, `bA`, `bV` (pointers at offset 0), `M`, a word `%4` and `K`, memory closed for them,
address choice and oracle): `Grid.start` gives a grid and contexts. An instance of
`Grid.start_of_check` (MojoProof/Sym/SigKernel.lean), its `startCheck` and its launch check
(gemv_kernel has no launch limit) by `kernel_rfl`. -/
theorem starts (L : Launch) {m : Mem} {p0 bA bV M K : Nat} {x4 : BitVec 32}
    (hC : m.Closed [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M),
      .bits 32 x4, .bits 32 (BitVec.ofNat 32 K)]) (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    ∃ g c, Grid.start gemv.prog gemv.fn_0 L [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩,
      .bits 32 (BitVec.ofNat 32 M), .bits 32 x4, .bits 32 (BitVec.ofNat 32 K)] m ch oracle =
        .ok (g, c) :=
  Grid.start_of_check ch oracle hC (by kernel_rfl) (by kernel_rfl)

end MojoProofTest.GemvSound

namespace MojoProofTest.GemvDet

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.SymLane
open MojoProofTest.GemvLoop MojoProofTest.GemvShfl MojoProofTest.GemvLoopBfly
open MojoProofTest.GemvWarpRun MojoProofTest.GemvWarpWord MojoProofTest.GemvSound
open FloatLib.Floats.Formats.BinaryInterchange

section

variable {fmt : FloatFormat}

/-- The oracle numbers of thread `n`'s loop at round `j`, for every oracle family `oracle`: of
the `fmul` and the `fadd` of `%70` at steps `74 + 19 j` and `75 + 19 j` (`GemvLoop.oG` from the
start's step count 0, at statement 41 of `%6`), which choose the contraction. A test
definition. -/
def loopNums (oracle : Nat → Nat → Nat) (n j : Nat) : Nat × Nat :=
  (oracle n (Nat.pair (74 + 19 * j) 0), oracle n (Nat.pair (75 + 19 * j) 0))

/-- Lane `l`'s step count at `%78`'s first shuffle, from the start's step count 0, for every
column count `K` (`Lanes.n` at lane number `l`). A test definition. -/
def shflStep (K l : Nat) : Nat :=
  62 + 19 * ((K + 31 - l) / 32) + 15 * ((K + 31) / 32 - (K + 31 - l) / 32)

/-- The oracle number of lane `l`'s `fadd` in round `r` of row `i`'s warp, for every oracle
family, column count `K`, row `i`, round `r` and lane `l`: thread `32 i + l`'s oracle at step
`shflStep K l + 4 r + 3`, divided by 3 (`GemvWarpWord.lob`). A test definition. -/
def roundNum (oracle : Nat → Nat → Nat) (K i r l : Nat) : Nat :=
  oracle (32 * i + l) (Nat.pair (shflStep K l + (4 * r + 3)) 0) / 3

/-- Lane `l`'s sum of row `i`, for every format, oracle family, matrix `A` (`M × K`) and vector
`v` (length `K`): the contracted loop `dotLoop true` from `+0` over every 32nd factor pair of row
`i` from pair `l` (`stride 32 l (matVecPairs A v i)`), at thread `32 i + l`'s loop oracle numbers
(`loopNums`). A test definition. -/
def laneSum (oracle : Nat → Nat → Nat) {M K : Nat} (A : TorchLean.Tensor (Model fmt) [M, K])
    (v : TorchLean.Tensor (Model fmt) [K]) (i : Fin M) (l : Nat) : Model fmt :=
  dotLoop true (loopNums oracle (32 * i.val + l)) (Model.zero _ false)
    (stride 32 l (matVecPairs A v i))

/-- Row `i`'s value, for every format, oracle family, matrix `A` (`M × K`) and vector `v`: lane
0's value after the five butterfly rounds at offsets 16, 8, 4, 2, 1 (`bflyOffsets 5`) from the
lanes' sums (`laneSum`), round `r` at lane `l` `deliver (Model.add a b)` of its value `a` and its
partner's `b` at the oracle number `roundNum oracle K i r l`. A test definition. -/
def rowVal (oracle : Nat → Nat → Nat) {M K : Nat} (A : TorchLean.Tensor (Model fmt) [M, K])
    (v : TorchLean.Tensor (Model fmt) [K]) (i : Fin M) : Model fmt :=
  bflyRoundsAt (fun r l a b => deliver (Model.add a b) (roundNum oracle K i.val r l))
    (bflyOffsets 5) (laneSum oracle A v i) 0

end

/-- The output rows are the rows' values, for every float type `t`, oracle family, sizes,
matrix `A` and vector `v` of `t`'s words and loads `f`: each row `i` loads as
`Val.ofFloat t (rowVal oracle A v i)`. A test definition. -/
def RowsEq (t : FloatTy) (oracle : Nat → Nat → Nat) {M : Nat} (K : Nat)
    (A : TorchLean.Tensor (Model t.fmt) [M, K]) (v : TorchLean.Tensor (Model t.fmt) [K])
    (f : Fin M → Except Fault Val) : Prop :=
  ∀ i, f i = .ok (Val.ofFloat t (rowVal oracle A v i))

/-- **Rows that are the rows' values are their `warpDot`s up to NaNs** (test of gemv_kernel's
rows, for every float type `t`, oracle family, sizes, matrix `A` and vector `v` of `t`'s words and
loads `f` that are the rows' values): `f` meets `MojoProof.Tile.WarpWords t true` at the loop
oracle numbers `loopNums oracle (32 i + l)` of row `i`'s lanes and the pairs `matVecPairs A v`:
each row's value and its `MojoProof.Sem.warpDot true` are the same word or both NaNs
(`bflyDeliver_nanEq`). -/
theorem rowsEq_words {t : FloatTy} {oracle : Nat → Nat → Nat} {M K : Nat}
    {A : TorchLean.Tensor (Model t.fmt) [M, K]} {v : TorchLean.Tensor (Model t.fmt) [K]}
    {f : Fin M → Except Fault Val} (h : RowsEq t oracle K A v f) :
    MojoProof.Tile.WarpWords t true (fun i l => loopNums oracle (32 * i.val + l))
      (matVecPairs A v) f := fun i =>
  ⟨rowVal oracle A v i, h i, bflyDeliver_nanEq (fun r l => roundNum oracle K i.val r l)
    (bflyOffsets 5) (laneSum oracle A v i) 0⟩

/-- **Rows that are the rows' values meet the matrix-vector rule** (test of gemv_kernel's rows,
for every IEEE float type `t`, width `bits`, oracle family, sizes, matrix `A` and vector `v` of
`t`'s words, input words `I` that hold them and loads `f` that are the rows' values): `f` loads
as words that meet the rule of `MojoProof.Core.Spec.matVec` at `MojoProof.Core.laneVecGrade (2 ^ 5) 5`, the
error bound of the strided loops and the butterfly: `MojoProof.Tile.warpDot_matVec_holds` grades
the words `rowsEq_words` gives. -/
theorem rowsEq_holds {t : FloatTy} (ht : t.fmt.isIEEE = true) (bits : Nat)
    {oracle : Nat → Nat → Nat} {M K : Nat} {A : TorchLean.Tensor (Model t.fmt) [M, K]}
    {v : TorchLean.Tensor (Model t.fmt) [K]}
    {I : (MojoProof.Tile.matVecEnc t.fmt bits (M, K)).inp.Words}
    (hA : ∀ i j, I (.inl (i, j)) = TorchLean.Tensor.get2 A i j)
    (hv : ∀ j, I (.inr j) = v.getScalar j) {f : Fin M → Except Fault Val}
    (h : RowsEq t oracle K A v f) :
    MojoProof.Tile.Loads t
      ((MojoProof.Core.Spec.matVec (MojoProof.Core.laneVecGrade (2 ^ 5) 5 fun n => (n + 2 ^ 5 - 1) / 2 ^ 5)
        (MojoProof.Core.laneVecGrade_mono _ _ _)).rule.Holds (M, K)
        (MojoProof.Tile.matVecEnc t.fmt bits (M, K)) I) f :=
  (rowsEq_words h).loads fun _ hW =>
    MojoProof.Tile.warpDot_matVec_holds (σ := (M, K)) ht bits true _ A v hA hv hW

/-- **gemv_kernel's rows that are the rows' values meet `RowsRule`** (test of gemv_kernel, for
every width `bits`, oracle family, sizes, binary32 matrix `A` and vector `v`, input words `I`
that hold them and loads `f`): `rowsEq_holds` at `FloatTy.float`. -/
theorem rowsEq_rule (bits : Nat) {oracle : Nat → Nat → Nat} {M K : Nat}
    {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]}
    {I : (MojoProof.Tile.matVecEnc FloatTy.float.fmt bits (M, K)).inp.Words}
    (hA : ∀ i j, I (.inl (i, j)) = TorchLean.Tensor.get2 A i j)
    (hv : ∀ j, I (.inr j) = v.getScalar j) {f : Fin M → Except Fault Val}
    (h : RowsEq .float oracle K A v f) : RowsRule K bits I f :=
  rowsEq_holds rfl bits hA hv h

/-- **Butterfly rounds below `2 ^ e` read only the lanes below `2 ^ e`**, for every carrier,
width `e`, offsets `ms` below `2 ^ e`, combinations `F`, `F'` that agree at the lanes below
`2 ^ e` and values `v`, `v'` that agree there: at every lane `l < 2 ^ e`, `bflyRoundsAt F ms v l`
is `bflyRoundsAt F' ms v' l`. By induction on `ms`; a lane below `2 ^ e` has its partners
below `2 ^ e` (`Nat.xor_lt_two_pow`). -/
theorem bflyRoundsAt_congr_lt {β : Type} {e : Nat} : ∀ (ms : List Nat), (∀ m ∈ ms, m < 2 ^ e) →
    ∀ (F F' : Nat → Nat → β → β → β), (∀ r l a b, l < 2 ^ e → F r l a b = F' r l a b) →
    ∀ (v v' : Nat → β), (∀ l, l < 2 ^ e → v l = v' l) →
    ∀ l, l < 2 ^ e → bflyRoundsAt F ms v l = bflyRoundsAt F' ms v' l
  | [], _, _, _, _, _, _, hv, l, hl => hv l hl
  | m :: ms, hms, F, F', hF, v, v', hv, l, hl => by
    show bflyRoundsAt (fun r => F (r + 1)) ms (fun l => F 0 l (v l) (v (l ^^^ m))) l =
      bflyRoundsAt (fun r => F' (r + 1)) ms (fun l => F' 0 l (v' l) (v' (l ^^^ m))) l
    refine bflyRoundsAt_congr_lt ms (fun m' hm' => hms m' (List.mem_cons_of_mem _ hm')) _ _
      (fun r l a b hl => hF (r + 1) l a b hl) _ _ (fun l' hl' => ?_) l hl
    have hx : l' ^^^ m < 2 ^ e := Nat.xor_lt_two_pow hl' (hms m List.mem_cons_self)
    rw [hv l' hl', hv _ hx]
    exact hF 0 l' _ _ hl'

/-- **The start's threads have taken no step** (test of gemv_kernel, for every launch, arguments,
memory, address choice and oracle family whose start gives `(g, c)`, and thread `n`): thread
`n` of `g` (`Grid.thread`) has step count 0, by `Grid.start_thread` below the grid's size and
`Grid.thread`'s empty thread past it. -/
theorem thread_k {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hs : Grid.start gemv.prog gemv.fn_0 L args m ch oracle = .ok (g, c)) (n : Nat) :
    (Grid.thread g n).k = 0 := by
  by_cases hn : n < g.threads.size
  · obtain ⟨_, e, -⟩ := Grid.start_thread hs hn
    rw [e]
  · have e : g.threads[n]? = none := Array.getElem?_eq_none (Nat.le_of_not_lt hn)
    simp only [Grid.thread, e]

/-- **A warp's loop oracle numbers from the start** (test of gemv_kernel, for every launch,
arguments, memory, address choice and oracle family `oracle` whose start gives `(g, c)`, warp
from thread `k`, sizes, output block, matrix, vector, row `r` and lane `l`):
`GemvWarpWord.lo` of that warp at lane `l` is `loopNums oracle (k + l)`, by the start's contexts'
oracles (`Grid.start_ctx`) and step count 0 (`thread_k`). -/
theorem lo_eq {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hs : Grid.start gemv.prog gemv.fn_0 L args m ch oracle = .ok (g, c)) (k M K p0 : Nat)
    (A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K])
    (v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]) (r : Fin M) (l : Nat) :
    lo (Lanes.ofStart L g c k M K p0 A v r) r l = loopNums oracle (k + l) := by
  have ho : ∀ n, (c n).oracle = oracle n := fun n => (Grid.start_ctx hs n).2.2.2
  show oG (c (k + l)) ((Grid.thread g (k + l)).k + 41) = _
  rw [thread_k hs]
  funext j
  have e1 : 0 + 41 + 33 + 19 * j = 74 + 19 * j := by omega
  have e2 : 0 + 41 + 34 + 19 * j = 75 + 19 * j := by omega
  simp only [oG, loopNums, ho, e1, e2]

/-- **Rows that are the rows' values meet `GemvSound.RowsDot`** (test of gemv_kernel, for every
launch, arguments, memory, address choice and oracle family `oracle` whose start gives `(g, c)`,
sizes, output block, matrix, vector and loads `f`): `RowsEq .float oracle K A v f` gives
`RowsDot L g c M K p0 A v f`: `rowsEq_words` at the start's loop oracle numbers (`lo_eq`). The
converse does not hold: `RowsDot` gives each row only up to NaNs. -/
theorem rowsEq_dot {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hs : Grid.start gemv.prog gemv.fn_0 L args m ch oracle = .ok (g, c)) {M K p0 : Nat}
    {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]} {f : Fin M → Except Fault Val}
    (h : RowsEq .float oracle K A v f) : RowsDot L g c M K p0 A v f := fun i => by
  obtain ⟨x, h1, h2⟩ := rowsEq_words h i
  refine ⟨x, h1, ?_⟩
  have e : lo (Lanes.ofStart L g c (32 * i.val) M K p0 A v i) i =
      fun l => loopNums oracle (32 * i.val + l) := funext (lo_eq hs _ M K p0 A v i)
  show NaNEq x (warpDot true (lo (Lanes.ofStart L g c (32 * i.val) M K p0 A v i) i)
    (matVecPairs A v i))
  rw [e]
  exact h2

/-- **A warp's lane-0 word from the start is its row's value** (test of gemv_kernel, for every
launch, arguments, memory, address choice and oracle family `oracle` whose start gives
`(g, c)`, sizes, output block, matrix, vector and row `i` whose warp from thread `32 i` meets
`Lanes.Pre`): `Lanes.word 0` of that warp is `rowVal oracle A v i`. By `word_sums`, with each
lane's contexts' oracle `oracle (32 i + l)` (`Grid.start_ctx`), step count 0 (`thread_k`), loop
oracle numbers (`lo_eq`) and lane number `l` (`Lanes.lid_eq`), and `bflyRoundsAt_congr_lt` at the
32 lanes. -/
theorem word_eq {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hs : Grid.start gemv.prog gemv.fn_0 L args m ch oracle = .ok (g, c))
    {M K p0 bA bV : Nat} {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]} {i : Fin M}
    (hpre : (Lanes.ofStart L g c (32 * i.val) M K p0 A v i).Pre bA bV) :
    (Lanes.ofStart L g c (32 * i.val) M K p0 A v i).word 0 = rowVal oracle A v i := by
  have ho : ∀ n, (c n).oracle = oracle n := fun n => (Grid.start_ctx hs n).2.2.2
  have hn : ∀ l < 32, (Lanes.ofStart L g c (32 * i.val) M K p0 A v i).n l = shflStep K l := by
    intro l hl
    rw [Lanes.n, Lanes.lid_eq hpre hl]
    show (Grid.thread g (32 * i.val + l)).k + 41 + 21 + 19 * ((K + 31 - l) / 32) +
      15 * ((K + 31) / 32 - (K + 31 - l) / 32) = _
    rw [thread_k hs]
    unfold shflStep
    omega
  have hx : ∀ l, sums (Lanes.ofStart L g c (32 * i.val) M K p0 A v i) l =
      laneSum oracle A v i l := by
    intro l
    show dotLoop true (lo (Lanes.ofStart L g c (32 * i.val) M K p0 A v i) i l) _ _ = _
    rw [lo_eq hs]
    rfl
  unfold rowVal
  refine (word_sums _ hpre).trans
    (bflyRoundsAt_congr_lt (e := 5) _ (by decide) _ _ (fun r l a b hl => ?_) _ _
      (fun l _ => hx l) 0 (by decide))
  show deliver (Model.add a b)
      ((c (32 * i.val + l)).oracle (Nat.pair (_ + (4 * r + 3)) 0) / 3) =
    deliver (Model.add a b) (oracle (32 * i.val + l) (Nat.pair (shflStep K l + (4 * r + 3)) 0) / 3)
  rw [ho, hn l hl]

/-- **The rows from the warps' loads are the rows' values** (test of gemv_kernel, at
`GemvWarpWord.rows_of_loads_any`' premises): for every row `i < M`, the output word at row `i` of
`m'` loads as `rowVal oracle A v i`. As `rows_of_loads_any`, with `word_eq` for
`word_warpDot_nanEq`. -/
theorem rows_eq_of_loads {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hs : Grid.start gemv.prog gemv.fn_0 L args m ch oracle = .ok (g, c))
    {M K p0 bA bV : Nat} {x4 : Val}
    (ha : args = [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M), x4,
      .bits 32 (BitVec.ofNat 32 K)])
    (hL : L.Valid) (hx : 32 ∣ L.block .x) (hby : L.block .y = 1) (hbz : L.block .z = 1)
    (hgy : L.grid .y = 1) (hgz : L.grid .z = 1)
    (hM : M < 2 ^ 31) (hK : K < 2 ^ 31) (hMK : M * K < 2 ^ 61)
    (hMx : M ≤ L.block .x / 32 * L.grid .x)
    {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]} (hm : m.FreeAbove)
    (hb0 : m.Buffer p0 (M * 4) 4 true) (hf0 : m.Fits gemv.prog.layout p0 (M * 4))
    (hbA : m.Buffer bA (M * K * 4) 4 false) (hbV : m.Buffer bV (K * 4) 4 false)
    (hfA : m.Fits gemv.prog.layout bA (M * K * 4)) (hfV : m.Fits gemv.prog.layout bV (K * 4))
    (hA : m.Holds gemv.prog.layout bA (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) A)
    (hV : m.Holds gemv.prog.layout bV (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) v) {m' : Mem}
    (hl : ∀ k ∈ warps L g.threads.size, ∀ r : Fin M, r.val = GemvShfl.row (L.env k) →
      m'.load gemv.prog.layout (c k).who 0 (.fp .float) ⟨p0, ((r.val * 4 : Nat) : Int)⟩
        (some 4) = .ok (Val.ofFloat .float ((Lanes.ofStart L g c k M K p0 A v r).word 0))) :
    ∀ i : Fin M, m'.load gemv.prog.layout (c (32 * i.val)).who 0 (.fp .float)
        ⟨p0, ((i.val * 4 : Nat) : Int)⟩ (some 4) =
      .ok (Val.ofFloat .float (rowVal oracle A v i)) := by
  intro i
  have hv : volume L.block = L.block .x := by simp only [volume, hby, hbz, Nat.mul_one]
  have hgv : volume L.grid = L.grid .x := by simp only [volume, hgy, hgz, Nat.mul_one]
  have h32 : 32 ∣ volume L.block := hv ▸ hx
  have hN : g.threads.size = volume L.grid * volume L.block := Grid.start_size hs
  have hlt : 32 * i.val < volume L.grid * volume L.block := by
    have hi : i.val < L.block .x / 32 * L.grid .x := Nat.lt_of_lt_of_le i.isLt hMx
    have e : volume L.grid * volume L.block = 32 * (L.block .x / 32 * L.grid .x) := by
      rw [hgv, hv, Nat.mul_comm (L.grid .x), ← Nat.mul_assoc, Nat.mul_div_cancel' hx]
    rw [e]
    omega
  have hk : 32 * i.val ∈ warps L g.threads.size := by
    rw [warps, List.mem_filter, List.mem_range, decide_eq_true_eq, hN,
      Nat.mod_mod_of_dvd _ h32]
    exact ⟨hlt, by omega⟩
  have hri : i.val = GemvShfl.row (L.env (32 * i.val)) := by
    rw [row_eq hL hby hbz hgy hgz hlt]
    omega
  have hpre := Lanes.Pre.of_warps_any hs ha hL h32 hM hK hMK hm hb0 hf0 hbA hbV hfA hfV hA hV
    hk hri
  rw [hl _ hk i hri, word_eq hs hpre]

/-- **gemv_kernel's grid runs to a sound end with the rows' values**: gemv_kernel, for every valid
launch `L` whose blocks and grid are one-dimensional (`y` and `z` sizes 1), whose block's `x` size
32 divides and whose warps' rows cover the matrix's rows (`M ≤ L.block .x / 32 · L.grid .x`),
argument values `p0`, `bA`, `bV` (pointers at offset 0), `M`, any `%4` and `K`, caller's memory `m`
with no block from `next` on, address choice and oracle family `oracle` whose start gives `(g, c)`,
with `grid_rows_any`' bounds and buffers: the grid's warps have a canonical run (`CanonRun`) to a
memory whose trace has no data race (`MojoProof.Core.racy` at `sig`, under
`MojoProof.Core.racy_iff`'s premises) and keeps the promise of `!invariant.load`
(`MojoProof.Core.kept`), and whose output rows (`rowsObs`) are the rows' values at `oracle`
(`RowsEq`). By `Lanes.grid_run_inv_any` with the invariant "`next` is `g`'s and the trace since the
start is of `Ev`" (`lanes_ext` by `lanes_events`; `out_ext` by `out_events`), `racy_ev`, `kept_ev`
and `rows_eq_of_loads` at the same run's end memory. -/
theorem grid_det_end {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hs : Grid.start gemv.prog gemv.fn_0 L args m ch oracle = .ok (g, c))
    {M K p0 bA bV : Nat} {x4 : Val}
    (ha : args = [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M), x4,
      .bits 32 (BitVec.ofNat 32 K)])
    (hL : L.Valid) (hx : 32 ∣ L.block .x) (hby : L.block .y = 1) (hbz : L.block .z = 1)
    (hgy : L.grid .y = 1) (hgz : L.grid .z = 1)
    (hM : M < 2 ^ 31) (hK : K < 2 ^ 31) (hMK : M * K < 2 ^ 61)
    (hMx : M ≤ L.block .x / 32 * L.grid .x)
    {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]} (hm : m.FreeAbove)
    (hb0 : m.Buffer p0 (M * 4) 4 true) (hf0 : m.Fits gemv.prog.layout p0 (M * 4))
    (hbA : m.Buffer bA (M * K * 4) 4 false) (hbV : m.Buffer bV (K * 4) 4 false)
    (hfA : m.Fits gemv.prog.layout bA (M * K * 4)) (hfV : m.Fits gemv.prog.layout bV (K * 4))
    (hA : m.Holds gemv.prog.layout bA (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) A)
    (hV : m.Holds gemv.prog.layout bV (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) v) :
    ∃ Es m', CanonRun L c (Grid.thread g) (warps L g.threads.size) g.mem Es m' ∧
      ((∀ a, Event.access a ∈ m'.trace → a.who.thread < volume L.grid * volume L.block ∧
        a.who.cta = a.who.thread / volume L.block) → Trace.Shaped m'.trace.reverse →
        MojoProof.Core.racy sig (m'.trace.map (Event.toCore L)).reverse = false) ∧
      MojoProof.Core.kept sig (m'.trace.map (Event.toCore L)).reverse = true ∧
      ∃ f, rowsObs L M p0 m' = some f ∧ RowsEq .float oracle K A v f := by
  have hv : volume L.block = L.block .x := by simp only [volume, hby, hbz, Nat.mul_one]
  have h32 : 32 ∣ volume L.block := hv ▸ hx
  have hN : g.threads.size = volume L.grid * volume L.block := Grid.start_size hs
  have h32N : 32 ∣ g.threads.size := hN ▸ Nat.dvd_mul_left_of_dvd h32 _
  have hrow : ∀ k ∈ warps L g.threads.size, row (L.env k) = k / 32 := fun k hk =>
    row_eq hL hby hbz hgy hgz (hN ▸ (by have := (warps_mem h32 h32N hk).2.2; omega))
  have hwho : ∀ k, (c k).who.thread = k := fun k => by rw [(Grid.start_ctx hs k).2.1]
  have hfree := Grid.start_free hs gemv_globals hm
  have hnx : ∀ {q : Nat} {x : Sem.Block}, m.blocks q = some x → q < g.mem.next := by
    intro q x hx
    by_contra hq
    have h1 := hfree q (by omega)
    rw [Grid.start_blocks hs hx] at h1
    cases h1
  have hro : ∀ {q size al : Nat}, m.Buffer q size al false → q ≠ p0 := fun hq =>
    Mem.Buffer.ne hq hb0
  have hp0 : p0 < g.mem.next := let ⟨_, hx, _⟩ := hb0; hnx hx
  have hA' : bA < g.mem.next := let ⟨_, hx, _⟩ := hbA; hnx hx
  have hV' : bV < g.mem.next := let ⟨_, hx, _⟩ := hbV; hnx hx
  obtain ⟨Es, m', hc, ⟨-, E, hE, hP⟩, hl⟩ := Lanes.grid_run_inv_any hs ha hL hx hby hbz hgy hgz
    hM hK hMK hm hb0 hf0 hbA hbV hfA hfV hA hV
    (fun m₁ => m₁.next = g.mem.next ∧ Ext (Ev g.mem.next p0 bA bV M) g.mem m₁)
    ⟨rfl, Ext.refl _ _⟩
    (fun k hk r m₁ hr h ⟨hn, hx⟩ => by
      have e : Ext (Ev m₁.next p0 bA bV M) m₁
          ((⟨⟨k, c, Grid.thread g, m₁⟩, L, M, K, p0, A, v, r⟩ : Lanes).mem7 32) :=
        lanes_ext h (hwho k) (warps_mem h32 h32N hk).2.1 (hr.trans (hrow k hk))
          fun _ hj => lanes_events h hj
      rw [hn] at e
      exact ⟨(Lanes.warp_frame h).1.trans hn, hx.trans e⟩)
    (fun k _ m₁ _ h ⟨hn, hx⟩ => by
      have e : Ext (Ev m₁.next p0 bA bV M) m₁
          ((⟨⟨k, c, Grid.thread g, m₁⟩, L, M, K, p0⟩ : Out).memE 32) :=
        out_ext fun _ hj => out_events h hj
      rw [hn] at e
      exact ⟨(Out.warp_frame h).1.trans hn, hx.trans e⟩)
  rw [Grid.start_trace hs, List.append_nil] at hE
  have he : ∀ e ∈ m'.trace, Ev g.mem.next p0 bA bV M e := fun e he => hP e (hE ▸ he)
  refine ⟨Es, m', hc, fun hU hS => racy_ev hp0 hA' hV' (hro hbA) (hro hbV) he hU hS,
    kept_ev hA' hV' (hro hbA) (hro hbV) he, _, rfl, fun i => ?_⟩
  have h1 := rows_eq_of_loads hs ha hL hx hby hbz hgy hgz hM hK hMK hMx hm hb0 hf0
    hbA hbV hfA hfV hA hV hl i
  rw [(Grid.start_ctx hs _).2.1] at h1
  exact h1

/-- **gemv_kernel's output rows are the rows' values** (test of gemv_kernel, at
`GemvSound.kernel_sound`'s premises but the input words, and every oracle family `oracle`): for
every valid launch `L` whose blocks and grid are one-dimensional, whose block's `x` size 32
divides and whose warps' rows cover the matrix's rows, and every caller's memory closed for the
arguments with `kernel_sound`'s buffers and holds, gemv_kernel is sound at `sig`
(`MojoProof.Core.Kernel.Sound`) at every address choice and the oracle family `oracle` (the admission
`ω.2 = oracle`), for the output rows (`rowsObs`) and the relation `RowsEq .float oracle K A v`:
each output row `i` loads as `rowVal oracle A v i`. At each choice the launch starts (`starts`),
`grid_det_end` gives the run, `CanonRun.start_done` its done grid, not bad by `Grid.not_bad`, and
Theorem 0 at `sig` the soundness (an instance of `kernel_sound_sig`, MojoProof/Sym/SigKernel.lean,
by `MojoProof.Core.Sound.of_one_run`). -/
theorem kernel_det {L : Launch} {m : Mem} {M K p0 bA bV : Nat} {x4 : BitVec 32}
    (hC : m.Closed [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M),
      .bits 32 x4, .bits 32 (BitVec.ofNat 32 K)])
    (hL : L.Valid) (hx : 32 ∣ L.block .x) (hby : L.block .y = 1) (hbz : L.block .z = 1)
    (hgy : L.grid .y = 1) (hgz : L.grid .z = 1)
    (hM : M < 2 ^ 31) (hK : K < 2 ^ 31) (hMK : M * K < 2 ^ 61)
    (hMx : M ≤ L.block .x / 32 * L.grid .x)
    {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]}
    (hb0 : m.Buffer p0 (M * 4) 4 true) (hf0 : m.Fits gemv.prog.layout p0 (M * 4))
    (hbA : m.Buffer bA (M * K * 4) 4 false) (hbV : m.Buffer bV (K * 4) 4 false)
    (hfA : m.Fits gemv.prog.layout bA (M * K * 4)) (hfV : m.Fits gemv.prog.layout bV (K * 4))
    (hA : m.Holds gemv.prog.layout bA (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) A)
    (hV : m.Holds gemv.prog.layout bV (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) v) (oracle : Nat → Nat → Nat) :
    MojoProof.Core.Kernel.Sound sig (gemv.prog, gemv.fn_0) L [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩,
      .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M), .bits 32 x4, .bits 32 (BitVec.ofNat 32 K)] m
      (fun ω => ω.2 = oracle) (fun b => rowsObs L M p0 { blocks := b })
      (RowsEq .float oracle K A v) := by
  refine kernel_sound_sig hC.bytesIn
    (fun m₁ m₂ hb => congrArg some (funext fun _ => Mem.load_of_block (congrFun hb _) _ _ _ _))
    (fun ω _ => starts L hC ω.1 ω.2) fun ω g c hω hs => ?_
  obtain ⟨_, _, hc, hr, hk, f, hy, hR⟩ := grid_det_end hs rfl hL hx hby hbz hgy hgz hM hK hMK hMx
    hC.above hb0 hf0 hbA hbV hfA hfV hA hV
  obtain ⟨z, ⟨_, hp⟩, hd, rfl⟩ := CanonRun.start_done hs hL.volume_pos hc
  have hreach := MojoProof.Core.Path.exists_iff.1 ⟨_, hp⟩
  have hfits := Grid.start_reach_fits hs hreach
  exact ⟨z, hreach, hd, Grid.not_bad hs hreach hd (hr hfits.trace hfits.2) hk, f, hy, hω ▸ hR⟩

end MojoProofTest.GemvDet

namespace MojoProofTest.GemvSound

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.SymLane
open MojoProofTest.GemvShfl MojoProofTest.GemvLoopBfly
open MojoProofTest.GemvWarpRun MojoProofTest.GemvWarpWord
open FloatLib.Floats.Formats.BinaryInterchange
open MojoProofTest.GemvDet

-- `grid_end`'s statement at 380a6f0, from `GemvDet.grid_det_end` and `GemvDet.rowsEq_dot`:
-- `grid_end` is deleted, superseded by `grid_det_end` (its statement at f709d3c, with the
-- premise `hch`, follows from this one).
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hs : Grid.start gemv.prog gemv.fn_0 L args m ch oracle = .ok (g, c))
    {M K p0 bA bV : Nat} {x4 : Val}
    (ha : args = [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M), x4,
      .bits 32 (BitVec.ofNat 32 K)])
    (hL : L.Valid) (hx : 32 ∣ L.block .x) (hby : L.block .y = 1) (hbz : L.block .z = 1)
    (hgy : L.grid .y = 1) (hgz : L.grid .z = 1)
    (hM : M < 2 ^ 31) (hK : K < 2 ^ 31) (hMK : M * K < 2 ^ 61)
    (hMx : M ≤ L.block .x / 32 * L.grid .x)
    {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]} (hm : m.FreeAbove)
    (hb0 : m.Buffer p0 (M * 4) 4 true) (hf0 : m.Fits gemv.prog.layout p0 (M * 4))
    (hbA : m.Buffer bA (M * K * 4) 4 false) (hbV : m.Buffer bV (K * 4) 4 false)
    (hfA : m.Fits gemv.prog.layout bA (M * K * 4)) (hfV : m.Fits gemv.prog.layout bV (K * 4))
    (hA : m.Holds gemv.prog.layout bA (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) A)
    (hV : m.Holds gemv.prog.layout bV (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) v) :
    ∃ Es m', CanonRun L c (Grid.thread g) (warps L g.threads.size) g.mem Es m' ∧
      ((∀ a, Event.access a ∈ m'.trace → a.who.thread < volume L.grid * volume L.block ∧
        a.who.cta = a.who.thread / volume L.block) → Trace.Shaped m'.trace.reverse →
        MojoProof.Core.racy sig (m'.trace.map (Event.toCore L)).reverse = false) ∧
      MojoProof.Core.kept sig (m'.trace.map (Event.toCore L)).reverse = true ∧
      ∃ f, rowsObs L M p0 m' = some f ∧ RowsDot L g c M K p0 A v f := by
  obtain ⟨Es, m', hc, hr, hk, f, hy, hR⟩ := grid_det_end hs ha hL hx hby hbz hgy hgz hM hK hMK
    hMx hm hb0 hf0 hbA hbV hfA hfV hA hV
  exact ⟨Es, m', hc, hr, hk, f, hy, rowsEq_dot hs hR⟩

/-- **gemv_kernel's grid is sound**: gemv_kernel, for every valid launch `L` whose blocks and grid
are one-dimensional (`y` and `z` sizes 1), whose block's `x` size 32 divides and whose warps' rows
cover the matrix's rows (`M ≤ L.block .x / 32 · L.grid .x`), argument values `p0`, `bA`, `bV`
(pointers at offset 0), `M`, any `%4` and `K`, caller's memory `m` meeting `Mem.BytesIn` with no
block from `next` on, address choice and oracle whose start gives `(g, c)`, with
`grid_rows_any`' bounds and buffers: the start's grid is sound (`Grid.Sound`) for the output rows
(`rowsObs`) and `grid_rows_any`' relation (`RowsDot`). `GemvDet.grid_det_end`'s run, through
`CanonRun.start_sound`, with its rows' values as `RowsDot` (`GemvDet.rowsEq_dot`). -/
theorem grid_sound_any {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hs : Grid.start gemv.prog gemv.fn_0 L args m ch oracle = .ok (g, c))
    (hbi : m.BytesIn m.Known) {M K p0 bA bV : Nat} {x4 : Val}
    (ha : args = [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M), x4,
      .bits 32 (BitVec.ofNat 32 K)])
    (hL : L.Valid) (hx : 32 ∣ L.block .x) (hby : L.block .y = 1) (hbz : L.block .z = 1)
    (hgy : L.grid .y = 1) (hgz : L.grid .z = 1)
    (hM : M < 2 ^ 31) (hK : K < 2 ^ 31) (hMK : M * K < 2 ^ 61)
    (hMx : M ≤ L.block .x / 32 * L.grid .x)
    {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]} (hm : m.FreeAbove)
    (hb0 : m.Buffer p0 (M * 4) 4 true) (hf0 : m.Fits gemv.prog.layout p0 (M * 4))
    (hbA : m.Buffer bA (M * K * 4) 4 false) (hbV : m.Buffer bV (K * 4) 4 false)
    (hfA : m.Fits gemv.prog.layout bA (M * K * 4)) (hfV : m.Fits gemv.prog.layout bV (K * 4))
    (hA : m.Holds gemv.prog.layout bA (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) A)
    (hV : m.Holds gemv.prog.layout bV (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) v) :
    Grid.Sound L c g (rowsObs L M p0) (RowsDot L g c M K p0 A v) := by
  obtain ⟨_, _, hc, hr, hk, _, hy, hR⟩ := grid_det_end hs ha hL hx hby hbz hgy hgz hM hK hMK
    hMx hm hb0 hf0 hbA hbV hfA hfV hA hV
  exact CanonRun.start_sound hs hbi
    (fun m₁ m₂ hb => congrArg some (funext fun _ => Mem.load_of_block (congrFun hb _) _ _ _ _))
    hL.volume_pos hc hr hk hy (rowsEq_dot hs hR)

/-- **gemv_kernel's grid is sound at an address choice below `2 ^ 60`**: `grid_sound_any` with
the premise `_hch`, which it does not use. -/
theorem grid_sound {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hs : Grid.start gemv.prog gemv.fn_0 L args m ch oracle = .ok (g, c))
    (hbi : m.BytesIn m.Known) {M K p0 bA bV : Nat} {x4 : Val}
    (ha : args = [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M), x4,
      .bits 32 (BitVec.ofNat 32 K)])
    (hL : L.Valid) (hx : 32 ∣ L.block .x) (hby : L.block .y = 1) (hbz : L.block .z = 1)
    (hgy : L.grid .y = 1) (hgz : L.grid .z = 1) (_hch : ∀ q, ch q < 2 ^ 60)
    (hM : M < 2 ^ 31) (hK : K < 2 ^ 31) (hMK : M * K < 2 ^ 61)
    (hMx : M ≤ L.block .x / 32 * L.grid .x)
    {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]} (hm : m.FreeAbove)
    (hb0 : m.Buffer p0 (M * 4) 4 true) (hf0 : m.Fits gemv.prog.layout p0 (M * 4))
    (hbA : m.Buffer bA (M * K * 4) 4 false) (hbV : m.Buffer bV (K * 4) 4 false)
    (hfA : m.Fits gemv.prog.layout bA (M * K * 4)) (hfV : m.Fits gemv.prog.layout bV (K * 4))
    (hA : m.Holds gemv.prog.layout bA (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) A)
    (hV : m.Holds gemv.prog.layout bV (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) v) :
    Grid.Sound L c g (rowsObs L M p0) (RowsDot L g c M K p0 A v) :=
  grid_sound_any hs hbi ha hL hx hby hbz hgy hgz hM hK hMK hMx hm hb0 hf0 hbA hbV hfA hfV hA hV

/-- **gemv_kernel is sound against the matrix-vector spec**: gemv_kernel, for every valid launch `L`
whose blocks and grid are one-dimensional (`y` and `z` sizes 1), whose block's `x` size 32 divides
and whose warps' rows cover the matrix's rows (`M ≤ L.block .x / 32 · L.grid .x`), argument values
`p0`, `bA`, `bV` (pointers at offset 0), `M`, a word `%4` and `K`, caller's memory `m` closed for
them (`Mem.Closed`) with `grid_rows_any`' bounds and buffers holding `A` and `v`, width `bits` and
input words `I` that hold `A` and `v`: the kernel is sound at `sig` (`MojoProof.Core.Kernel.Sound`)
at every address choice and oracle family (the admission `True`), for the output rows (`rowsObs`)
and the rule of `MojoProof.Core.Spec.matVec (MojoProof.Core.laneVecGrade 32 5 fun n => ⌈n / 32⌉)`
(`RowsRule`). A corollary of `GemvDet.kernel_det`: at each choice `ω`, `kernel_det` at its oracle
family `ω.2` gives the run, whose rows are the rows' values (`RowsEq`), so they meet `RowsRule`
(`GemvDet.rowsEq_rule`). -/
theorem kernel_sound_any {L : Launch} {m : Mem} {M K p0 bA bV : Nat} {x4 : BitVec 32}
    (hC : m.Closed [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M),
      .bits 32 x4, .bits 32 (BitVec.ofNat 32 K)])
    (hL : L.Valid) (hx : 32 ∣ L.block .x) (hby : L.block .y = 1) (hbz : L.block .z = 1)
    (hgy : L.grid .y = 1) (hgz : L.grid .z = 1)
    (hM : M < 2 ^ 31) (hK : K < 2 ^ 31) (hMK : M * K < 2 ^ 61)
    (hMx : M ≤ L.block .x / 32 * L.grid .x)
    {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]}
    (hb0 : m.Buffer p0 (M * 4) 4 true) (hf0 : m.Fits gemv.prog.layout p0 (M * 4))
    (hbA : m.Buffer bA (M * K * 4) 4 false) (hbV : m.Buffer bV (K * 4) 4 false)
    (hfA : m.Fits gemv.prog.layout bA (M * K * 4)) (hfV : m.Fits gemv.prog.layout bV (K * 4))
    (hA : m.Holds gemv.prog.layout bA (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) A)
    (hV : m.Holds gemv.prog.layout bV (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) v)
    (bits : Nat) (I : (MojoProof.Tile.matVecEnc FloatTy.float.fmt bits (M, K)).inp.Words)
    (hIA : ∀ i j, I (.inl (i, j)) = TorchLean.Tensor.get2 A i j)
    (hIv : ∀ j, I (.inr j) = v.getScalar j) :
    MojoProof.Core.Kernel.Sound sig (gemv.prog, gemv.fn_0) L [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩,
      .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M), .bits 32 x4, .bits 32 (BitVec.ofNat 32 K)] m
      (fun _ => True) (fun b => rowsObs L M p0 { blocks := b })
      (RowsRule K bits I) := fun ω _ => by
  obtain ⟨s₀, hs, hS⟩ := kernel_det hC hL hx hby hbz hgy hgz hM hK hMK hMx hb0 hf0 hbA hbV hfA
    hfV hA hV ω.2 ω rfl
  exact ⟨s₀, hs, ⟨hS.toClean, hS.determinate, fun s hr hd =>
    (hS.post s hr hd).imp fun _ h => ⟨h.1, rowsEq_rule bits hIA hIv h.2⟩⟩⟩

/-- **gemv_kernel is sound against the matrix-vector spec at the address choices below
`2 ^ 60`**: `kernel_sound_any` at the admission `fun ω => ∀ q, ω.1 q < 2 ^ 60`. -/
theorem kernel_sound {L : Launch} {m : Mem} {M K p0 bA bV : Nat} {x4 : BitVec 32}
    (hC : m.Closed [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M),
      .bits 32 x4, .bits 32 (BitVec.ofNat 32 K)])
    (hL : L.Valid) (hx : 32 ∣ L.block .x) (hby : L.block .y = 1) (hbz : L.block .z = 1)
    (hgy : L.grid .y = 1) (hgz : L.grid .z = 1)
    (hM : M < 2 ^ 31) (hK : K < 2 ^ 31) (hMK : M * K < 2 ^ 61)
    (hMx : M ≤ L.block .x / 32 * L.grid .x)
    {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]}
    (hb0 : m.Buffer p0 (M * 4) 4 true) (hf0 : m.Fits gemv.prog.layout p0 (M * 4))
    (hbA : m.Buffer bA (M * K * 4) 4 false) (hbV : m.Buffer bV (K * 4) 4 false)
    (hfA : m.Fits gemv.prog.layout bA (M * K * 4)) (hfV : m.Fits gemv.prog.layout bV (K * 4))
    (hA : m.Holds gemv.prog.layout bA (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) A)
    (hV : m.Holds gemv.prog.layout bV (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) v)
    (bits : Nat) (I : (MojoProof.Tile.matVecEnc FloatTy.float.fmt bits (M, K)).inp.Words)
    (hIA : ∀ i j, I (.inl (i, j)) = TorchLean.Tensor.get2 A i j)
    (hIv : ∀ j, I (.inr j) = v.getScalar j) :
    MojoProof.Core.Kernel.Sound sig (gemv.prog, gemv.fn_0) L [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩,
      .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M), .bits 32 x4, .bits 32 (BitVec.ofNat 32 K)] m
      (fun ω => ∀ q, ω.1 q < 2 ^ 60) (fun b => rowsObs L M p0 { blocks := b })
      (RowsRule K bits I) :=
  fun ω _ => kernel_sound_any hC hL hx hby hbz hgy hgz hM hK hMK hMx hb0 hf0 hbA hbV hfA hfV hA hV
    bits I hIA hIv ω trivial

/-- Test: `grid_sound_any` at one block of 32 threads (`launch2 1 1 32 1`), `M = 1`, `K = 4`, the
memory `GemvThread.m3` (`GemvThread.mem` at the matrix `GemvThread.A3` and the vector
`GemvThread.v3`: the output at block 3, the matrix and vector at blocks 1 and 2), `%4 = 0`, every
address choice and every oracle: the launch starts (`starts`), and the start's
grid is sound for row 0 of the output and its row's `warpDot` up to NaNs, every other premise
from `GemvThread.m3_caller` (`m.BytesIn m.Known` by `Mem.Closed.bytesIn`, no block from `next`
on by `Mem.Closed.above`). -/
example {ch : Nat → Nat} (oracle : Nat → Nat → Nat) :
    ∃ g c, Grid.start gemv.prog gemv.fn_0 (launch2 1 1 32 1) [.ptr ⟨3, 0⟩, .ptr ⟨1, 0⟩,
      .ptr ⟨2, 0⟩, .bits 32 (BitVec.ofNat 32 1), .bits 32 0, .bits 32 (BitVec.ofNat 32 4)]
        GemvThread.m3 ch oracle = .ok (g, c) ∧
      Grid.Sound (launch2 1 1 32 1) c g (rowsObs (launch2 1 1 32 1) 1 3)
        (RowsDot (launch2 1 1 32 1) g c 1 4 3 GemvThread.A3 GemvThread.v3) :=
  have h := GemvThread.m3_caller
  have ⟨g, c, hs⟩ := starts _ (h.closed 0) ch oracle
  ⟨g, c, hs, grid_sound_any hs (h.closed 0).bytesIn rfl (launch2_valid (by decide)) (by decide) rfl
    rfl rfl rfl (by decide) (by decide) (by decide) (by decide) (h.closed 0).above h.hb0 h.hf0
    h.hbA h.hbV h.hfA h.hfV h.hA h.hV⟩

/-- The input words of `MojoProof.Tile.matVecEnc` at size `(M, K)` read from a matrix `A`
(`M × K`) and a vector `v` (length `K`) of binary32 words, for every sizes and width `bits`:
entry `(i, j)` of `A` at input `(i, j)` and entry `j` of `v` at input `j`, so that
`kernel_sound_any`'s premises `hIA` and `hIv` hold by `rfl`. A test definition. -/
def words {M K : Nat} (bits : Nat) (A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K])
    (v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]) :
    (MojoProof.Tile.matVecEnc FloatTy.float.fmt bits (M, K)).inp.Words :=
  Sum.elim (fun ij => TorchLean.Tensor.get2 A ij.1 ij.2) v.getScalar

/-- **Test: `kernel_sound_any` with every premise proved, at two output warps**: gemv_kernel at one
block of 64 threads (`launch2 1 1 64 1`: two warps, rows 0 and 1), `M = 2`, `K = 4`, the memory
`GemvWarpRun.n3` (`GemvThread.mem` at the `2 × 4` matrix of ones `GemvWarpRun.A24` and the vector
of twos `GemvThread.v3`: the output at block 3, the matrix and vector at blocks 1 and 2), `%4 = 0`,
width 32 and the input words `words 32 A24 v3`: gemv_kernel is sound at `sig` at every address
choice and oracle family (the admission `True`), for the output rows (`rowsObs`) and `RowsRule`.
The memory premises by `GemvWarpRun.n3_caller` (`GemvThread.mem_caller`), the launch's by
`launch2_valid`, `decide` on numerals and `rfl`, `hIA` and `hIv` by `rfl`; no run is evaluated.
-/
theorem sound64 :
    MojoProof.Core.Kernel.Sound sig (gemv.prog, gemv.fn_0) (launch2 1 1 64 1) [.ptr ⟨3, 0⟩,
      .ptr ⟨1, 0⟩, .ptr ⟨2, 0⟩, .bits 32 (BitVec.ofNat 32 2), .bits 32 0,
      .bits 32 (BitVec.ofNat 32 4)] n3 (fun _ => True)
      (fun b => rowsObs (launch2 1 1 64 1) 2 3 { blocks := b })
      (RowsRule 4 32 (words 32 A24 GemvThread.v3)) :=
  kernel_sound_any (n3_caller.closed 0) (launch2_valid (by decide)) (by decide) rfl rfl rfl rfl
    (by decide) (by decide) (by decide) (by decide) n3_caller.hb0 n3_caller.hf0 n3_caller.hbA
    n3_caller.hbV n3_caller.hfA n3_caller.hfV n3_caller.hA n3_caller.hV 32 _ (fun _ _ => rfl)
    fun _ => rfl

-- `sound64`'s statement at f709d3c, from it: at the admission "address choice below `2 ^ 60`",
-- where it now has `True`.
example :
    MojoProof.Core.Kernel.Sound sig (gemv.prog, gemv.fn_0) (launch2 1 1 64 1) [.ptr ⟨3, 0⟩,
      .ptr ⟨1, 0⟩, .ptr ⟨2, 0⟩, .bits 32 (BitVec.ofNat 32 2), .bits 32 0,
      .bits 32 (BitVec.ofNat 32 4)] n3 (fun ω => ∀ q, ω.1 q < 2 ^ 60)
      (fun b => rowsObs (launch2 1 1 64 1) 2 3 { blocks := b })
      (RowsRule 4 32 (words 32 A24 GemvThread.v3)) :=
  fun ω _ => sound64 ω trivial

/-- **Two warps of one row at a two-dimensional block** (test of gemv_kernel's row, at one block of
32 × 2 threads, `launch2 1 1 32 2`, the output at block 3): threads 0 and 32, the first threads of
its two warps, both have row 0 (`row`: gemv IR lines 13-21 read only `.x` registers), and lane 0's
stores at row 0 (IR line 136: 4 bytes at offset `4 · row` of the output) by the two of them make a
racy trace (`MojoProof.Core.racy` at `sig`, by evaluation), while thread 32's store at row 1 (offset 4),
its row at one block of 64 threads, would not. No theorem states that a run of gemv_kernel at this
launch reaches both stores; `kernel_sound_any`'s `y = z = 1` premises exclude the launch. -/
theorem row_race : row ((launch2 1 1 32 2).env 0) = 0 ∧ row ((launch2 1 1 32 2).env 32) = 0 ∧
    MojoProof.Core.racy sig ([Event.access ⟨⟨32, 0⟩, ⟨3, 0⟩, 4, true, none, false⟩,
      .access ⟨⟨0, 0⟩, ⟨3, 0⟩, 4, true, none, false⟩].map
        (Event.toCore (launch2 1 1 32 2))).reverse = true ∧
    MojoProof.Core.racy sig ([Event.access ⟨⟨32, 0⟩, ⟨3, 4⟩, 4, true, none, false⟩,
      .access ⟨⟨0, 0⟩, ⟨3, 0⟩, 4, true, none, false⟩].map
        (Event.toCore (launch2 1 1 32 2))).reverse = false := by
  decide +kernel

end MojoProofTest.GemvSound
