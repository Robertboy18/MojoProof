import MojoProof.Kernels.Apart

/-!
# Tests of the address check `Kernel.Apart`

Closed blocks at pointer widths 32 (`w32`), each test by `decide` on the check's functions and,
for a refusal, `Kernel.Apart.not_of_fits` or `Kernel.Apart.not_of_apart` for `Kernel.Apart`
itself; `Kernel.apartFail`'s text pinned with `#guard`:

* two one-byte shared blocks of one block of threads at (own, generic) addresses `(16, 272)` and
  `(32, 544)` share no byte but need two window bases (256 and 512) for one shared window:
  refused, by `Block.windows` only;
* a `2 ^ 31`-byte global block at address 1 ends below `2 ^ 32` but exceeds the largest signed
  32-bit index: refused, by `Block.sized` only;
* a global block in the shared window (generic `[256, 260)`, the window from 256 covering the
  shared block at 16) shares no byte with the shared block: refused, by `Block.windows` only;
* a block of the parameter space (101): refused, by `Block.known`;
* a one-byte block of space 0 at address 0 with a global block at 16, a one-byte global block at
  generic address 0, and a 4-byte shared block at own and generic address 0: refused, by
  `Block.nonnull` only; a global block of no bytes at 0, and a shared block at own address 0 and
  generic 256: accepted;
* two blocks of threads' one-byte shared blocks at the same addresses `(16, 272)`, one base:
  accepted (`Kernel.Apart`, by `Kernel.Apart.of_below`), and so is one block of threads' two
  shared blocks at one base;
* a shared block of no bytes at own address 53248 (base 4096, so its window from 4096 holds its
  generic address 57344) with a global block at 32768 inside that window: refused, by
  `Block.windows` only (`Block.span` covers the address of a block of no bytes); with the global
  block at 65536, past the window: accepted;
* a global block of no bytes at generic address 260, in the window from 256 of the shared block at
  16: refused, by `Block.windows` only (`Block.extent`: its address counts); at 4096: accepted;
* the two shared blocks at one base with a global block at 4096 set as block 2: accepted by
  `Kernel.Apart.insert`; with three bytes stored into the first and the second dead and
  read-only (the same keys): accepted by `Kernel.Apart.of_key`; as a memory, after thread 0 of
  an elementwise kernel put a data byte into the first (a memory of `Elem` from it): accepted by
  `Sym.Elem.apart`;
* `Kernel.SepChoice`: indices 0 and 1 at alignments 2 and 1 give one address; blocks of threads 0
  and 5 get, for the dynamic shared block and the first internal shared global, own addresses
  65536 and 131072 and window base `2 ^ 48` at alignment 1; `Kernel.unpair` is `Nat.unpair` at
  every index below 1000, and is not at `2 ^ 128 = Nat.pair 0 (2 ^ 64)`, a `byval` copy's index,
  where `Kernel.SepChoice` takes the shared form;
* the check implies the earlier ones: the one of 16642d6, which had only `Block.ends` as
  `Block.fits` and `Block.disjoint` as `Block.apart`, and the one of 8deffd1 (`apart_earlier`),
  with no `Block.nonnull` and a window that a block of no bytes needed no byte of, for every
  widths and blocks.

The last two and the `Kernel.unpair` comparison below 1000 cover what they state; each other
covers the one example it states.
-/

namespace MojoProofTest.ApartCheck

open MojoProof.Sem

/-- Pointer widths 32 in every address space. -/
def w32 : Nat → Nat := fun _ => 32

/-- A live writable block of space `s`, `n` bytes, owner `o`, own address `a` and generic
address `g`. -/
def blk (s n : Nat) (o : Owner) (a g : Nat) : Block :=
  { space := s, size := n, live := true, readOnly := false, owner := o, bytes := fun _ => .undef,
    addr := a, gaddr := g }

/-- The blocks of `bs`, numbered from 0. -/
def blocks (bs : List Block) : Nat → Option Block := fun i => bs[i]?

/-- No block from `bs`'s length on. -/
theorem blocks_none (bs : List Block) : ∀ c, bs.length ≤ c → blocks bs c = none :=
  fun _ h => List.getElem?_eq_none h

/-- One block of threads' shared blocks at `(16, 272)` and `(32, 544)`: two window bases. -/
def twoBases : List Block := [blk 3 1 (.cta 0) 16 272, blk 3 1 (.cta 0) 32 544]

example : (blk 3 1 (.cta 0) 16 272).disjoint (blk 3 1 (.cta 0) 32 544) = true := by decide
example : (blk 3 1 (.cta 0) 16 272).windows (blk 3 1 (.cta 0) 32 544) = false := by decide
example : Kernel.apartBelow w32 2 (blocks twoBases) = false := by decide
example : ¬ Kernel.Apart w32 (blocks twoBases) :=
  Kernel.Apart.not_of_apart (i := 0) (j := 1) (by decide) rfl rfl (by decide)
#guard Kernel.apartFail w32 2 (blocks twoBases) == some "block 0 (space 3, block of threads 0's, \
  1 bytes at 16, generic 272) and block 1 (space 3, block of threads 0's, 1 bytes at 32, generic \
  544) have two window bases, 256 and 512"

/-- A `2 ^ 31`-byte global block at address 1. -/
def big : Block := blk 1 (2 ^ 31) .all 1 1

example : big.ends w32 = true ∧ big.sized w32 = false := by decide
example : ¬ Kernel.Apart w32 (blocks [big]) :=
  Kernel.Apart.not_of_fits (i := 0) rfl (by decide)
#guard Kernel.apartFail w32 1 (blocks [big]) == some "block 0 (space 1, every thread's, \
  2147483648 bytes at 1, generic 1) is larger than the largest signed index of its address spaces"

/-- A shared block at `(16, 272)` and a global block at generic `[256, 260)`, inside the shared
window from 256. -/
def inWindow : List Block := [blk 3 1 (.cta 0) 16 272, blk 1 4 .all 256 256]

example : (blk 3 1 (.cta 0) 16 272).disjoint (blk 1 4 .all 256 256) = true := by decide
example : ¬ Kernel.Apart w32 (blocks inWindow) :=
  Kernel.Apart.not_of_apart (i := 0) (j := 1) (by decide) rfl rfl (by decide)
#guard Kernel.apartFail w32 2 (blocks inWindow) == some "block 1 (space 1, every thread's, 4 \
  bytes at 256, generic 256) is in the window of space 3 (from 256, at least 17 bytes) of block 0 \
  (space 3, block of threads 0's, 1 bytes at 16, generic 272)"

example : ¬ Kernel.Apart w32 (blocks [blk 101 4 .all 16 16]) :=
  Kernel.Apart.not_of_fits (i := 0) rfl (by decide)

/-- A global block at 16 and a one-byte block of thread 0 in space 0 at address 0. -/
def nullLocal : List Block := [blk 1 4 .all 16 16, blk 0 1 (.thread 0) 0 0]

example : ((blk 0 1 (.thread 0) 0 0).ends w32 && (blk 0 1 (.thread 0) 0 0).sized w32 &&
    (blk 0 1 (.thread 0) 0 0).known) = true ∧ (blk 0 1 (.thread 0) 0 0).nonnull = false := by
  decide
example : (blk 1 4 .all 16 16).apart (blk 0 1 (.thread 0) 0 0) = true := by decide
example : ¬ Kernel.Apart w32 (blocks nullLocal) :=
  Kernel.Apart.not_of_fits (i := 1) rfl (by decide)
#guard Kernel.apartFail w32 2 (blocks nullLocal) == some "block 1 (space 0, thread 0's, 1 bytes \
  at 0, generic 0) holds the generic address 0, the null pointer"

example : ¬ Kernel.Apart w32 (blocks [blk 1 1 .all 0 0]) :=
  Kernel.Apart.not_of_fits (i := 0) rfl (by decide)

/-- A 4-byte shared block at own and generic address 0: reached through the generic space at 0. -/
def nullShared : List Block := [blk 3 4 (.cta 0) 0 0]

example : ¬ Kernel.Apart w32 (blocks nullShared) :=
  Kernel.Apart.not_of_fits (i := 0) rfl (by decide)
#guard Kernel.apartFail w32 1 (blocks nullShared) == some "block 0 (space 3, block of threads \
  0's, 4 bytes at 0, generic 0) holds the generic address 0, the null pointer"

-- The twins: a global block of no bytes at 0 holds no byte, and a shared block's own address 0 is
-- not the generic null pointer.
example : Kernel.Apart w32 (blocks [blk 1 0 .all 0 0]) :=
  Kernel.Apart.of_below (n := 1) (by decide) (blocks_none [blk 1 0 .all 0 0])
example : Kernel.Apart w32 (blocks [blk 3 4 (.cta 0) 0 256]) :=
  Kernel.Apart.of_below (n := 1) (by decide) (blocks_none [blk 3 4 (.cta 0) 0 256])

/-- Two blocks of threads' shared blocks at the same addresses, one base. -/
def twoCtas : List Block := [blk 3 1 (.cta 0) 16 272, blk 3 1 (.cta 1) 16 272]

example : Kernel.Apart w32 (blocks twoCtas) :=
  Kernel.Apart.of_below (n := twoCtas.length) (by decide) (blocks_none _)

/-- One block of threads' two shared blocks at `(16, 272)` and `(32, 288)`: one base, 256. -/
def oneBase : List Block := [blk 3 1 (.cta 0) 16 272, blk 3 1 (.cta 0) 32 288]

example : Kernel.Apart w32 (blocks oneBase) :=
  Kernel.Apart.of_below (n := oneBase.length) (by decide) (blocks_none _)

/-- `oneBase` with a 4-byte global block at 4096 as block 2, outside the shared window (from 256,
33 bytes): accepted by `Kernel.Apart.insert`, from `oneBase`'s check, the new block's fit and its
pairs with the two shared blocks. -/
example : Kernel.Apart w32
    (fun c => if c = 2 then some (blk 1 4 .all 4096 4096) else blocks oneBase c) :=
  Kernel.Apart.insert (Kernel.Apart.of_below (n := oneBase.length) (by decide) (blocks_none _))
    (by decide) fun i a h => by
      rcases i with _ | _ | i <;> simp [blocks, oneBase] at h <;> subst h <;> decide

/-- A shared block of no bytes far up its window (own address 53248, base 4096, so the window from
4096 holds its generic address 57344), and a global block at 32768, inside that window: block of
threads 1's dynamic shared block at the separating choice of 8deffd1, with thread 0's first
`byval` copy at alignment 8. -/
def emptyShared : List Block := [blk 3 0 (.cta 1) 53248 57344, blk 1 16 .all 32768 32768]

example : (blk 3 0 (.cta 1) 53248 57344).disjoint (blk 1 16 .all 32768 32768) = true := by decide
example : ¬ Kernel.Apart w32 (blocks emptyShared) :=
  Kernel.Apart.not_of_apart (i := 0) (j := 1) (by decide) rfl rfl (by decide)
#guard Kernel.apartFail w32 2 (blocks emptyShared) == some "block 1 (space 1, every thread's, 16 \
  bytes at 32768, generic 32768) is in the window of space 3 (from 4096, at least 53249 bytes) of \
  block 0 (space 3, block of threads 1's, 0 bytes at 53248, generic 57344)"

/-- `emptyShared`'s twin: the global block at 65536, past the window (from 4096, 53249 bytes). -/
def emptyBelow : List Block := [blk 3 0 (.cta 1) 53248 57344, blk 1 16 .all 65536 65536]

example : Kernel.Apart w32 (blocks emptyBelow) :=
  Kernel.Apart.of_below (n := emptyBelow.length) (by decide) (blocks_none _)

/-- A global block of no bytes at generic address 260, in the window from 256 (17 bytes) of the
shared block at `(16, 272)`. -/
def emptyGlobal : List Block := [blk 3 1 (.cta 0) 16 272, blk 1 0 .all 260 260]

example : ¬ Kernel.Apart w32 (blocks emptyGlobal) :=
  Kernel.Apart.not_of_apart (i := 0) (j := 1) (by decide) rfl rfl (by decide)
#guard Kernel.apartFail w32 2 (blocks emptyGlobal) == some "block 1 (space 1, every thread's, 0 \
  bytes at 260, generic 260) is in the window of space 3 (from 256, at least 17 bytes) of block 0 \
  (space 3, block of threads 0's, 1 bytes at 16, generic 272)"
example : Kernel.Apart w32 (blocks [blk 3 1 (.cta 0) 16 272, blk 1 0 .all 4096 4096]) :=
  Kernel.Apart.of_below (n := 2) (by decide)
    (blocks_none [blk 3 1 (.cta 0) 16 272, blk 1 0 .all 4096 4096])

/-- `Kernel.SepChoice` across alignments: index 0 at alignment 2 is index 1 at alignment 1. -/
example : Kernel.SepChoice 0 * 2 = Kernel.SepChoice 1 * 1 := by decide +kernel

/-- `Kernel.SepChoice` at blocks of threads 0 and 5's shared memory (`Grid.start`: indices
`Nat.pair (b + 2) x`), alignment 1: the dynamic block's own address (index `x = 0`) is 65536 and
the first internal global's (`x = 2`) 131072, each with generic address (`x = 1`, `x = 3`) at
window base `2 ^ 48` above it. -/
example : ∀ b ∈ [0, 5], Kernel.SepChoice (Nat.pair (b + 2) 0) = 65536 ∧
    Kernel.SepChoice (Nat.pair (b + 2) 1) - Kernel.SepChoice (Nat.pair (b + 2) 0) = 2 ^ 48 ∧
    Kernel.SepChoice (Nat.pair (b + 2) 2) = 131072 ∧
    Kernel.SepChoice (Nat.pair (b + 2) 3) - Kernel.SepChoice (Nat.pair (b + 2) 2) = 2 ^ 48 := by
  decide +kernel

-- `Kernel.unpair` is `Nat.unpair` at every index below 1000 (by evaluation).
#guard (List.range 1000).all fun i => Kernel.unpair i == Nat.unpair i

-- `Kernel.Apart` of 16642d6, its `Block.fits` and `Block.apart` bodies inlined, from the check
example {w : Nat → Nat} {bs : Nat → Option Block} (h : Kernel.Apart w bs) :
    (∀ i a, bs i = some a →
      (decide (a.addr + a.size < 2 ^ w a.space) && decide (a.gen + a.size < 2 ^ w 0)) = true) ∧
    ∀ i j a b, i ≠ j → bs i = some a → bs j = some b →
      (!a.owner.meets b.owner ||
        ((a.space != b.space || rangesApart a.addr a.size b.addr b.size) &&
          rangesApart a.gen a.size b.gen b.size)) = true :=
  ⟨fun i a hi => by
    have := h.1 i a hi
    simp only [Block.fits, Block.ends, Bool.and_eq_true] at this ⊢
    exact this.1.1.1,
   fun i j a b hij hi hj => by
    have := h.2 i j a b hij hi hj
    simp only [Block.apart, Block.disjoint, Bool.and_eq_true] at this
    exact this.1⟩

/-- **The check implies the one of 8deffd1**, for every widths `w` and blocks `bs`: that check's
`Block.fits`, `Block.windows` and `Block.span` bodies inlined, with no `Block.nonnull` and a window
that a block of no bytes needed no byte of. -/
theorem apart_earlier {w : Nat → Nat} {bs : Nat → Option Block} (h : Kernel.Apart w bs) :
    (∀ i a, bs i = some a → (a.ends w && a.sized w && a.known) = true) ∧
    ∀ i j a b, i ≠ j → bs i = some a → bs j = some b →
      (a.disjoint b && match windowSpace a.space, windowSpace b.space with
        | true, true =>
          if a.space == b.space then a.base == b.base
          else rangesApart a.base (if a.size = 0 then 0 else a.addr + a.size) b.base
            (if b.size = 0 then 0 else b.addr + b.size)
        | true, false =>
          rangesApart a.base (if a.size = 0 then 0 else a.addr + a.size) b.gen b.size
        | false, true =>
          rangesApart a.gen a.size b.base (if b.size = 0 then 0 else b.addr + b.size)
        | false, false => true) = true := by
  have sp : ∀ c : Block, (if c.size = 0 then 0 else c.addr + c.size) ≤ c.span := fun c => by
    unfold Block.span Block.extent; split <;> omega
  have ex : ∀ c : Block, c.size ≤ c.extent := fun c => Nat.le_max_left _ _
  refine ⟨fun i a hi => ?_, fun i j a b hij hi hj => ?_⟩
  · have := h.1 i a hi
    simp only [Block.fits, Bool.and_eq_true] at this ⊢
    exact this.1
  · have := h.2 i j a b hij hi hj
    simp only [Block.apart, Bool.and_eq_true] at this ⊢
    refine ⟨this.1, ?_⟩
    have hw := this.2
    unfold Block.windows at hw
    cases ha : windowSpace a.space <;> cases hb : windowSpace b.space <;>
      simp only [ha, hb] at hw ⊢
    · exact rangesApart_mono (ex a) (sp b) hw
    · exact rangesApart_mono (sp a) (ex b) hw
    · split at hw <;> split
      · exact hw
      · contradiction
      · contradiction
      · exact rangesApart_mono (sp a) (sp b) hw

/-- `Kernel.unpair` past its bound: at `Nat.pair 0 (2 ^ 64) = 2 ^ 128`, a `byval` copy's index
(`Nat.pair 0 _`), the root is cut at `2 ^ 64 - 1` and it gives `(2 ^ 64 - 1, 2 ^ 64)`, so
`Kernel.SepChoice` takes the shared form there, `(2 ^ 63 + 1) * 2 ^ 16`, and not the by-value form
`(2 ^ 128 + 1) * 2 ^ 12`. -/
example : Nat.pair 0 (2 ^ 64) = 2 ^ 128 ∧ Kernel.unpair (2 ^ 128) = (2 ^ 64 - 1, 2 ^ 64) ∧
    Kernel.SepChoice (Nat.pair 0 (2 ^ 64)) = (2 ^ 63 + 1) * 2 ^ 16 := by
  decide +kernel

-- `Nat.unpair` at that index is `(0, 2 ^ 64)`, which `Kernel.unpair` is not (by evaluation).
#guard Nat.unpair (2 ^ 128) == (0, 2 ^ 64) && Kernel.unpair (2 ^ 128) != Nat.unpair (2 ^ 128)

/-- `oneBase` with three poison bytes stored into block 0 (`Block.put`) and block 1 dead and
read-only: the same keys at every number, so accepted by `Kernel.Apart.of_key` from `oneBase`'s
check. -/
example : Kernel.Apart w32 (blocks [(blk 3 1 (.cta 0) 16 272).put 0 [.poison, .poison, .poison],
    { blk 3 1 (.cta 0) 32 288 with live := false, readOnly := true }]) :=
  Kernel.Apart.of_key (bs := blocks oneBase) (fun i => match i with
      | 0 => rfl
      | 1 => rfl
      | _ + 2 => rfl)
    (Kernel.Apart.of_below (n := oneBase.length) (by decide) (blocks_none _))

/-- `oneBase` as a memory with an empty trace. -/
def oneMem : Mem := { blocks := blocks oneBase }

/-- `oneMem` after thread 0 of an elementwise kernel put the data byte 7 at offset 0 of block 0
(cell 0 for every thread). -/
def oneMem' : Mem :=
  { blocks := fun c => if c = 0 then
      (blocks oneBase 0).map (MojoProof.Sym.Elem.put (fun _ => 0) (fun _ => some [.byte 7]) 1)
    else blocks oneBase c }

/-- `oneMem'` is a memory of `Elem` from `oneMem` (one thread, output block 0, cell width 1), so
its blocks pass the check by `Sym.Elem.apart` from `oneBase`'s. -/
theorem elem_apart : Kernel.Apart w32 oneMem'.blocks :=
  MojoProof.Sym.Elem.apart (m₀ := oneMem) (out := 0) (w' := 1) (cell := fun _ => 0)
    (bs := fun _ => some [.byte 7]) (k := 1)
    { cells := rfl
      rest := fun _ h => by simp only [oneMem', oneMem, ite_eq_right h]
      owned := by intro _ h; cases h }
    (Kernel.Apart.of_below (n := oneBase.length) (by decide) (blocks_none _))

end MojoProofTest.ApartCheck
