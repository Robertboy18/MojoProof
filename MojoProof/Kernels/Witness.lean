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

* `Witness.mem l bs ro al`: one global (space 1), live block per buffer `(w, xs)` of `bs`, in
  order, at the next block numbers from the empty memory's (so the `i`-th buffer is block `i + 1`),
  each holding the cells `xs` as `w`-byte little-endian data (`leBytes`), at 16-byte aligned
  addresses from 16, each block after the one before it (`Witness.allocAll`), its address a
  multiple of 16 times its entry in `al` when that entry is positive and the address is below
  the pointer width's bound (an entry 0 rounds nothing up, and an address is taken modulo
  `2 ^` the pointer width; a buffer with no entry, and every buffer at the default `al := []`,
  at the first 16-byte aligned address after the one before it), read-only when its
  flag in `ro` is `true` and writable otherwise (a buffer with no flag is writable; `ro := []`,
  the default, makes every block writable); for two writable buffers it is
  MojoProofTest/SweepSafe.lean's `memRW`;
* `Witness.mem_bytesIn`: `(Witness.mem l bs ro al).BytesIn (Witness.mem l bs ro al).Known`, for
  every layout, list of buffers, list of flags and list of slot counts (the memory holds data
  bytes only, no pointer byte);
* `Witness.mem_free`: `(Witness.mem l bs ro al).FreeAbove`, for every layout, list of buffers,
  list of flags and list of slot counts.

MojoProof/Kernels/WitnessPre.lean proves, for the same memories, that their blocks hold data
bytes exactly below their sizes, so that the caller's side `Kernel.Foot.pre?` there reads no byte
but the maps' cells.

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
is `true`, at addresses in 16-byte slots: the first at the slot `a` rounded up to a multiple of
its slot count (the head of `al`, 1 when `al` is empty; the next buffer takes `al`'s tail; a
slot count 0 rounds nothing up, `Layout.roundUp`), the address 16 times that modulo `2 ^` the
pointer width of space 1 (`Mem.alloc`), and each next one from the first slot after the one
before it. So a buffer's address is a multiple of 16 times its slot count when that count is
positive and 16 times the slot is below that bound. With `al := []` each buffer is at the first
16-byte aligned address after the one before it. -/
def allocAll (l : Layout) : Mem → Nat → List (Nat × List Nat) → List Bool → List Nat → Mem
  | m, _, [], _, _ => m
  | m, a, (w, xs) :: bs, ro, al =>
    let s := Layout.roundUp a (al.headD 1)
    allocAll l
      (m.alloc l 1 (w * xs.length) 16 true (ro.headD false) .all s s (xs.flatMap (leBytes w))).1
      (s + (w * xs.length + 15) / 16) bs ro.tail al.tail

/-- **The memory of a launch's buffers**: `allocAll` from the empty memory at address 16, so the
`i`-th buffer of `bs` is block `i + 1`, read-only when `ro`'s `i`-th flag is `true` (every block
writable at the default `ro := []`), its address a multiple of 16 times `al`'s `i`-th entry
when that entry is positive and the address does not wrap at the pointer width (`allocAll`; a
multiple of 16 at the default `al := []`). -/
def mem (l : Layout) (bs : List (Nat × List Nat)) (ro : List Bool := []) (al : List Nat := []) :
    Mem :=
  allocAll l {} 1 bs ro al

/-- Little-endian data cells hold no pointer byte. -/
theorem leBytes_noPtr (w : Nat) (xs : List Nat) (S : Nat → Prop) :
    ∀ p j, MemByte.ptr p j ∈ xs.flatMap (leBytes w) → S p.block := by
  intro p j h
  simp [leBytes] at h

/-- `allocAll` keeps `Mem.BytesIn S`, for every set `S`, layout, memory, address, list of
buffers, list of flags and list of slot counts. -/
theorem allocAll_bytesIn {l : Layout} {S : Nat → Prop} :
    ∀ {m : Mem} (a : Nat) (bs : List (Nat × List Nat)) (ro : List Bool) (al : List Nat),
      m.BytesIn S → (allocAll l m a bs ro al).BytesIn S
  | _, _, [], _, _, h => h
  | _, _, (w, xs) :: bs, _, _, h =>
    allocAll_bytesIn _ bs _ _
      (Mem.alloc_bytesIn h (leBytes_noPtr w xs S) l _ _ _ _ _ _ _ _ none)

/-- `allocAll` keeps `Mem.FreeAbove`, for every layout, memory, address, list of buffers, list
of flags and list of slot counts. -/
theorem allocAll_free {l : Layout} :
    ∀ {m : Mem} (a : Nat) (bs : List (Nat × List Nat)) (ro : List Bool) (al : List Nat),
      m.FreeAbove → (allocAll l m a bs ro al).FreeAbove
  | _, _, [], _, _, h => h
  | _, _, _ :: bs, _, _, h =>
    allocAll_free _ bs _ _ (Mem.alloc_freeAbove h _ _ _ _ _ _ _ _ _)

/-- **The memory of any list of buffers has its pointer bytes known** (`Mem.BytesIn` at its own
`Mem.Known`), for every layout, list of buffers, list of flags `ro` and list of slot counts `al`
(both implicit, so `mem_bytesIn _ _` takes them from the memory it is about): `mojo_safe … at`'s
`hm`. -/
theorem mem_bytesIn (l : Layout) (bs : List (Nat × List Nat)) {ro : List Bool} {al : List Nat} :
    (mem l bs ro al).BytesIn (mem l bs ro al).Known :=
  allocAll_bytesIn _ bs ro al (fun _ _ _ _ _ h => by cases h)

/-- **The memory of any list of buffers has no block from its `next` on** (`Mem.FreeAbove`),
for every layout, list of buffers, list of flags `ro` and list of slot counts `al` (both
implicit): `mojo_safe … at`'s `hf`. -/
theorem mem_free (l : Layout) (bs : List (Nat × List Nat)) {ro : List Bool} {al : List Nat} :
    (mem l bs ro al).FreeAbove :=
  allocAll_free _ bs ro al Mem.empty_freeAbove

end MojoProof.Sem.Witness
