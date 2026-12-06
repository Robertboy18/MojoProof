import MojoProof.Kernels.Apart

/-!
# The memory of a launch's buffers, and its two premises

The sweep's spec-free attempt (docs/proofs/safe.md) checks a kernel at one launch, arguments
and memory (`mojo_safe n := P fn at L args m ch ω hm hf`, MojoProof/Kernels/SafeCmd.lean),
whose memory premises are `Mem.BytesIn` (its pointer bytes name known blocks) and
`Mem.FreeAbove` (no block from its `next` on). This module builds that memory from any list of
buffers and proves both premises once, for every layout and every list of buffers, so the
generated theorems of the sweep's witnesses (scripts/sweep_witness.py) use these lemmas and no
per-kernel proof:

* `Witness.mem l bs ro`: one global (space 1), live block per buffer `(w, xs)` of `bs`, in
  order, at the next block numbers from the empty memory's (so the `i`-th buffer is block `i + 1`),
  each holding the cells `xs` as `w`-byte little-endian data (`leBytes`), at 16-byte aligned
  addresses from 16, each block after the one before it (`Witness.allocAll`), read-only when its
  flag in `ro` is `true` and writable otherwise (a buffer with no flag is writable; `ro := []`,
  the default, makes every block writable); for two writable buffers it is
  MojoProofTest/SweepSafe.lean's `memRW`;
* `Witness.mem_bytesIn`: `(Witness.mem l bs ro).BytesIn (Witness.mem l bs ro).Known`, for every
  layout, list of buffers and list of flags (the memory holds data bytes only, no pointer byte);
* `Witness.mem_free`: `(Witness.mem l bs ro).FreeAbove`, for every layout, list of buffers and
  list of flags.

The arguments are values (`Val`) the generator writes from the kernel's parameter types (a
`byval` struct of a pointer and `i64`s: the buffer's block and the layout's runtime dimensions;
a pointer; an integer); `Witness.ptr` and `Witness.int` are their two leaves. Nothing here is
about one kernel or one launch.
-/

namespace MojoProof.Sem.Witness

open MojoProof.LLVM

/-- A pointer to offset 0 of block `b`: a buffer's address. -/
def ptr (b : Nat) : Val := .ptr ⟨b, 0⟩

/-- An integer argument of `w` bits holding `v` (wrapped to `w` bits). -/
def int (w v : Nat) : Val := .bits w (BitVec.ofNat w v)

/-- The buffers `bs` (each `(w, xs)`: `w` bytes a cell, cells `xs`) allocated in turn on `m`, at
the next block numbers, as global (space 1), live blocks owned by every thread, each read-only
when its flag (the head of `ro`, `false` when `ro` is empty; the next buffer takes `ro`'s tail)
is `true`, the first at the 16-byte aligned address `16 * a` and each next one at the first such
address after the one before it. -/
def allocAll (l : Layout) : Mem → Nat → List (Nat × List Nat) → List Bool → Mem
  | m, _, [], _ => m
  | m, a, (w, xs) :: bs, ro =>
    allocAll l
      (m.alloc l 1 (w * xs.length) 16 true (ro.headD false) .all a a (xs.flatMap (leBytes w))).1
      (a + (w * xs.length + 15) / 16) bs ro.tail

/-- **The memory of a launch's buffers**: `allocAll` from the empty memory at address 16, so the
`i`-th buffer of `bs` is block `i + 1`, read-only when `ro`'s `i`-th flag is `true` (every block
writable at the default `ro := []`). -/
def mem (l : Layout) (bs : List (Nat × List Nat)) (ro : List Bool := []) : Mem :=
  allocAll l {} 1 bs ro

/-- Little-endian data cells hold no pointer byte. -/
theorem leBytes_noPtr (w : Nat) (xs : List Nat) (S : Nat → Prop) :
    ∀ p j, MemByte.ptr p j ∈ xs.flatMap (leBytes w) → S p.block := by
  intro p j h
  simp [leBytes] at h

/-- `allocAll` keeps `Mem.BytesIn S`, for every set `S`, layout, memory, address, list of
buffers and list of flags. -/
theorem allocAll_bytesIn {l : Layout} {S : Nat → Prop} :
    ∀ {m : Mem} (a : Nat) (bs : List (Nat × List Nat)) (ro : List Bool), m.BytesIn S →
      (allocAll l m a bs ro).BytesIn S
  | _, _, [], _, h => h
  | _, _, (w, xs) :: bs, _, h =>
    allocAll_bytesIn _ bs _
      (Mem.alloc_bytesIn h (leBytes_noPtr w xs S) l _ _ _ _ _ _ _ _ none)

/-- `allocAll` keeps `Mem.FreeAbove`, for every layout, memory, address, list of buffers and
list of flags. -/
theorem allocAll_free {l : Layout} :
    ∀ {m : Mem} (a : Nat) (bs : List (Nat × List Nat)) (ro : List Bool), m.FreeAbove →
      (allocAll l m a bs ro).FreeAbove
  | _, _, [], _, h => h
  | _, _, _ :: bs, _, h =>
    allocAll_free _ bs _ (Mem.alloc_freeAbove h _ _ _ _ _ _ _ _ _)

/-- **The memory of any list of buffers has its pointer bytes known** (`Mem.BytesIn` at its own
`Mem.Known`), for every layout, list of buffers and list of flags `ro` (implicit, so
`mem_bytesIn _ _` takes it from the memory it is about): `mojo_safe … at`'s `hm`. -/
theorem mem_bytesIn (l : Layout) (bs : List (Nat × List Nat)) {ro : List Bool} :
    (mem l bs ro).BytesIn (mem l bs ro).Known :=
  allocAll_bytesIn _ bs ro (fun _ _ _ _ _ h => by cases h)

/-- **The memory of any list of buffers has no block from its `next` on** (`Mem.FreeAbove`),
for every layout, list of buffers and list of flags `ro` (implicit): `mojo_safe … at`'s `hf`. -/
theorem mem_free (l : Layout) (bs : List (Nat × List Nat)) {ro : List Bool} :
    (mem l bs ro).FreeAbove :=
  allocAll_free _ bs ro Mem.empty_freeAbove

end MojoProof.Sem.Witness
