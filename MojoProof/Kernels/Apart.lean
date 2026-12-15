import MojoProof.Core.RaceKey
import MojoProof.Kernels.Safe
import MojoProof.Sym.Exec
import MojoProof.Sym.LaneFrame
import MojoProof.Sym.Kernel

/-!
# The address check: `Kernel.Apart`

A run of the semantics is at one address choice: each block's addresses, in its own address space
and in the generic one, come from the choice (`Mem.alloc`: the choice times the alignment). A
machine places two objects that one thread can address at once at disjoint addresses, keeps every
object's size at most the largest signed index, places no object at the generic address 0 (the
null pointer of space 0), and reaches the shared, constant and local spaces through one window of
the generic space each, which holds the addresses of its blocks and of no other, so a run at a
choice that breaks one of these is no run of the machine. `Kernel.Apart` is the test of the
blocks' fields for these properties.

* `Owner.meets`: some thread can access a block of each of two owners. The PTX ISA (5.1, "State
  Spaces", Table 6) has global memory shared by all threads, shared memory per block of threads
  (CTA) and local memory private to each thread; so the pairs are every two blocks owned by all,
  two of one block of threads, two of one thread, and a block owned by all with any other. A
  block of threads and a thread meet too: a block's fields do not say which block of threads a
  thread is in (the launch does), so the test counts them as one.
* `Block.gen`: a block's address in the generic space, as `Mem.addr` reads it (its own address
  for a block of space 0). `windowSpace`: the PTX ISA (9.5, 6.4.1.1, "Generic Addressing") has
  the constant, parameter, local and shared spaces as windows of the generic space, each with one
  window base, and global memory as the rest. The semantics makes blocks of the generic space
  (0: `byval` copies, and `alloca`s at the layout's default), global memory (1), shared memory
  (3: `Grid.start`), and the layout's `alloca` space (local memory, 5, when the datalayout says
  `A5`); the test knows these and the constant space (4), and refuses every other
  (`knownSpace`), the parameter space (101) among them: the semantics makes no block of it and PTX
  places its window inside the global one.
* `Block.fits`: a block's range ends below `2 ^ w space` in its own space and below `2 ^ w 0` in
  the generic one (`Block.ends`: no block wraps around its space's end, as `placed` asks of a
  `byval` copy), its size is below `2 ^ (w - 1)` for both widths, so at most the largest signed
  index (`Block.sized`: LangRef, "Allocated Objects", bounds an object's size by the largest
  signed integer of the index type; the index width is the pointer width, as `Layout.parse`
  refuses a datalayout with another), its space is known, in a window with its generic address at
  least its own (`Block.known`), and a block of some bytes does not hold the generic address 0
  (`Block.nonnull`: LangRef, "Pointer Type", makes address 0 of space 0 dereference no object; a
  block of every space counts, as a shared block is reached through the generic space too).
* `Block.apart`: two blocks that some thread can access at once share no byte in their common
  space and none in the generic space (`Block.disjoint`; a block of no bytes shares no byte with
  any), and, whatever their owners, they are consistent with one window per space
  (`Block.windows`): two blocks of one window space have one window base (`Block.base`, the
  generic address less the own one), the generic ranges two window spaces' windows must cover
  (from the base, up to the end of the blocks' own ranges, `Block.span`, and past the own address
  of a block of no bytes, so a window holds the addresses of all its blocks) share no byte, and
  those share no byte with the generic range of any block of the generic or the global space, of
  one byte at its address for a block of no bytes (`Block.extent`): no block's address is in
  another space's window.
* `Kernel.Apart`: every block fits and every two at different numbers are apart. The blocks are
  then consistent with some placement of one window per space that covers its blocks' ranges and
  addresses: the test does not say that the hardware's windows are that large (a window's size,
  the state space's, is not in the model), that a global block's own address is its generic one,
  that a block of no bytes of space 0 or 1 is outside every other block of those spaces, nor that
  a machine would choose these addresses.
* `Kernel.apartBelow`: the test on the blocks numbered below `n`, decided by evaluation of a
  sort; `Kernel.apartBelow_iff`: it holds exactly when each of those blocks fits and every two
  at different numbers are apart, for every widths, bound and blocks; `Kernel.Apart.of_below`:
  with no block from `n` on it gives `Kernel.Apart`. Two blocks are not apart only when
  their ranges of one kind share a byte (`Block.range`: own, generic, and a window's or a
  generic address's; `Block.range_of_apart`) or they are of one window space with two bases; so
  each kind's ranges, sorted by start (`MojoProof.Core.keySort`), are compared each with the next ones
  that start before its end (`sweepAll`, `sweepAll_sound`, `sweepAll_complete`), the blocks of
  each pair so found by `Block.apart` both ways (`Block.pairOk`), and each window space's blocks
  with its first block. With `n` blocks the sort makes about `n·log n` comparisons of numbers;
  the sweep compares each range with every next one that starts before its end and tests the
  pair for each (`List.takeWhile`, then `List.all`): about `n` comparisons when few ranges meet,
  and up to `n·(n-1)/2` comparisons and tests in the worst case, which blocks that are apart
  reach: the kind-2 ranges of the blocks of one shared window all start at the window's base
  (`Block.range`), so each meets every later one, and each such pair is tested. The cost is not
  in `Kernel.apartBelow_iff`, which holds whatever it is.
  `Kernel.Apart.insert`: a block that fits and is apart from every block keeps `Kernel.Apart`
  when it is set at a number (the step of an induction over an allocator's allocations).
  `Block.key`, `Block.key_tests`, `Kernel.Apart.of_key`: the test reads a block's space, size,
  addresses and owner only, so blocks of the same keys pass it together (a store or a change of
  liveness keeps it); `Sym.Elem.put_key`, `Sym.Elem.apart`: every memory of `Elem` (an
  elementwise kernel's memory after its threads' puts) passes it when its start memory does.
  `Kernel.apartFail` names the first block or pair that fails and the check (`Owner.text`).
* `Kernel.SepChoice`: the separating choice, defined once for every launch. At an index of a
  block of threads' shared memory (`Nat.pair (b + 2) x`, `Grid.start`; decoded by `Kernel.unpair`)
  it gives shared block `x / 2` the own address `(x / 2 + 1) * 2 ^ 16` and the generic address
  `2 ^ 48` above it, in units of the alignment, so the shared window is from `2 ^ 48` times the
  alignment; every other index `i` (the `byval` copies' and the `alloca`s') it gives
  `(i + 1) * 2 ^ 12`, so two such blocks at one alignment are at least `4096` times the alignment
  apart unless an address wraps. At two alignments it can fail (two shared blocks of different
  alignments get two window bases), and the test decides it.
* `Launch.valid` and `Launch.Valid.of_valid`: `Launch.Valid` as a test, decided by evaluation at
  every closed launch.
* `Mem.empty_freeAbove`, `Mem.alloc_freeAbove`: the empty memory, and an allocation at the next
  number from a memory with no block from its `next` on, have no block from `next` on.
* `Sym.noAlloca`, `Sym.Kernel.mems_shape`: when no summary of the paths has an `alloca`'s effect,
  the memory the threads leave in turn (`Sym.Kernel.mems`) has a block at a number exactly when
  the start's memory has one, at the same shape (`Mem.SameShape`, `SEff.run_shape`).
* `Kernel.admitsApart`, `Kernel.sound_apart`, `Kernel.obs_apart` and `Kernel.apart_of_obs`: the
  admission of the spec-free mode with the test on the blocks the threads leave in turn; for
  every flag `contract` (`fmul contract` in the fragment), program, kernel, list of paths that
  `coversEntryWith contract` accepts, launch, arguments, memory with
  known pointer bytes and no block from its `next` on, choice and oracle at which it holds, every
  complete run at that choice and oracle is observed with blocks that are `Kernel.Apart`
  (`Sym.Kernel.sound_eval`), and one exists. Every block a run makes is in its final memory, dead
  ones included (no step removes a block or changes its addresses), so the test of all blocks of
  that memory covers every two blocks that are ever live at once. The admission's race test is
  `MojoProof.Core.racyByKey`, which compares only the accesses whose ranges of byte numbers
  (`MojoProof.Core.Sig.key`) meet and equals `MojoProof.Core.racy` on every trace (`MojoProof.Core.racyByKey_eq`,
  which `Kernel.sound_apart` rewrites by). `Kernel.apartWhy` is the admission's first failure as
  text.

Not proved here: that some choice passes the test at every launch, nor the test for a kernel
with an `alloca` or a loop (the spec-free mode has neither), nor that `Kernel.unpair` is
`Nat.unpair` (the tests compare them at indices below 1000).
-/
namespace MojoProof.Sem

open MojoProof.LLVM

/-- **Some thread can access blocks of owners `o` and `o'`**: one of them is every thread's, they
are one block of threads' or one thread's, or one is a block of threads' and the other a thread's
(the fields do not say whether the thread is in that block of threads, so the test counts it). -/
def Owner.meets : Owner → Owner → Bool
  | .all, _ => true
  | _, .all => true
  | .cta b, .cta b' => b == b'
  | .thread n, .thread n' => n == n'
  | .cta _, .thread _ => true
  | .thread _, .cta _ => true

/-- The block's address in the generic address space as `Mem.addr` reads it: its own address for
a block of space 0, its generic address otherwise. -/
def Block.gen (b : Block) : Nat := if b.space = 0 then b.addr else b.gaddr

/-- Address space `s` is a window of the generic space with one window base (PTX ISA 9.5,
6.4.1.1, "Generic Addressing"): shared (3), constant (4) or local (5). The generic space (0) and
global memory (1, the generic space outside the windows) are not windows. -/
def windowSpace (s : Nat) : Bool := s == 3 || s == 4 || s == 5

/-- The test knows address space `s`: generic (0), global (1) or a window (`windowSpace`). Every
other space is refused, the parameter space (101) among them: the semantics makes no block of it
(kernel arguments are values, and `byval` copies are blocks of space 0), and PTX places its
window inside the global one, which the test does not model. -/
def knownSpace (s : Nat) : Bool := s == 0 || s == 1 || windowSpace s

/-- Block `b`'s window base: its generic address less its own. -/
def Block.base (b : Block) : Nat := b.gaddr - b.addr

/-- The bytes a block needs from its generic address, so that the bytes hold its address: its
size, and one for a block of no bytes. -/
def Block.extent (b : Block) : Nat := max b.size 1

/-- The bytes of its window, from the window base, that block `b` of a window space needs: up to
its own range's end, and past its own address for a block of no bytes (`Block.extent`), so the
window holds its address. -/
def Block.span (b : Block) : Nat := b.addr + b.extent

/-- The byte ranges from `x` of `n` bytes and from `y` of `k` bytes share no byte: one is empty, or
one ends at or before the other starts. -/
def rangesApart (x n y k : Nat) : Bool :=
  n == 0 || k == 0 || decide (x + n ≤ y) || decide (y + k ≤ x)

/-- **Shorter ranges from the same starts stay apart**, for every starts and lengths: ranges from
`x` of `n` bytes and from `y` of `k` bytes share no byte when those of `n' ≥ n` and `k' ≥ k`
bytes share none. -/
theorem rangesApart_mono {x n y k n' k' : Nat} (hn : n ≤ n') (hk : k ≤ k')
    (h : rangesApart x n' y k' = true) : rangesApart x n y k = true := by
  simp only [rangesApart, Bool.or_eq_true, beq_iff_eq, decide_eq_true_eq] at h ⊢
  omega

/-- Block `b`'s range ends below `2 ^ w b.space` in its own space and below `2 ^ w 0` in the
generic space, for pointer widths `w` (by address space): no block wraps around its space's end. -/
def Block.ends (w : Nat → Nat) (b : Block) : Bool :=
  decide (b.addr + b.size < 2 ^ w b.space) && decide (b.gen + b.size < 2 ^ w 0)

/-- Block `b`'s size is at most the largest signed integer of the index type of its space and of
the generic space, for index widths `w`: below `2 ^ (w b.space - 1)` and `2 ^ (w 0 - 1)` (LangRef,
"Allocated Objects"). The index width is the pointer width: `Layout.parse` reads a pointer
specification's index-size field and refuses one other than the pointer size, so `Layout.ptr`'s
size is both. -/
def Block.sized (w : Nat → Nat) (b : Block) : Bool :=
  decide (b.size < 2 ^ (w b.space - 1)) && decide (b.size < 2 ^ (w 0 - 1))

/-- Block `b`'s space is one the test knows (`knownSpace`), and in a window its generic address is
at least its own (its window base, `Block.base`, is a base). -/
def Block.known (b : Block) : Bool :=
  knownSpace b.space && (!windowSpace b.space || decide (b.addr ≤ b.gaddr))

/-- Block `b` holds no byte at the generic address 0: it has no bytes, or its generic address
(`Block.gen`: its own for a block of space 0) is not 0, so its generic range, which does not wrap
when `Block.ends` holds, starts above 0. LangRef, "Pointer Type", makes the null pointer of
address space 0 dereference no object; a block of every space counts, as a shared, constant or
local block is reached through the generic space too. A block's own address 0 in another space
is allowed. -/
def Block.nonnull (b : Block) : Bool := b.size == 0 || b.gen != 0

/-- Block `b` passes the checks of one block for pointer widths `w`: it ends below its spaces'
ends (`Block.ends`), its size is at most the largest signed index (`Block.sized`), its space is
known with a window base (`Block.known`), and it holds no byte at the generic address 0
(`Block.nonnull`). -/
def Block.fits (w : Nat → Nat) (b : Block) : Bool :=
  b.ends w && b.sized w && b.known && b.nonnull

/-- Blocks `a` and `b` share no byte where one thread can access both: no thread can
(`Owner.meets`), or their ranges share no byte in their own space when it is one space, and none
in the generic space (`Block.gen`). -/
def Block.disjoint (a b : Block) : Bool :=
  !a.owner.meets b.owner ||
    ((a.space != b.space || rangesApart a.addr a.size b.addr b.size) &&
      rangesApart a.gen a.size b.gen b.size)

/-- Blocks `a` and `b` are consistent with one window per space, whatever their owners (a space's
window is the device's: two blocks of threads' shared blocks may share addresses, not bases). A
window must cover, from its base, its blocks' own ranges and addresses: block `b` of a window
space needs the generic range from `b.base` of `b.span` bytes (up to its own range's end, and
past its own address for a block of no bytes). Two blocks of one window space have one window
base (`Block.base`); those ranges of two blocks of two window spaces share no byte; and such a
range shares no byte with the generic range of a block of space 0 or 1 from its address
(`Block.gen`) of `Block.extent` bytes (one for a block of no bytes): no block's address is in a
window of another space. -/
def Block.windows (a b : Block) : Bool :=
  match windowSpace a.space, windowSpace b.space with
  | true, true =>
    if a.space == b.space then a.base == b.base
    else rangesApart a.base a.span b.base b.span
  | true, false => rangesApart a.base a.span b.gen b.extent
  | false, true => rangesApart a.gen a.extent b.base b.span
  | false, false => true

/-- Blocks `a` and `b` are apart: they share no byte where one thread can access both
(`Block.disjoint`), and they are consistent with one window per space (`Block.windows`). -/
def Block.apart (a b : Block) : Bool := a.disjoint b && a.windows b

/-- **The address check** of blocks `bs` for pointer widths `w`: every block fits (`Block.fits`:
it ends below its spaces' ends, its size is at most the largest signed index, its space is known
with a window base, and it holds no byte at the generic address 0), and every two blocks at
different numbers are apart (`Block.apart`: no byte in common where one thread can access both,
and one window per space). So the blocks are consistent with some placement of one window per
space that covers its blocks' ranges and addresses, the windows apart from each other and from
the ranges and addresses of every block of the generic and global spaces. It does not say that
the hardware's windows are that large (a window's size, the state space's, is not in the model),
that a global block's own address is its generic one, that a block of no bytes of space 0 or 1
is outside every other block of those spaces, nor that a machine would choose these
addresses. -/
def Kernel.Apart (w : Nat → Nat) (bs : Nat → Option Block) : Prop :=
  (∀ i a, bs i = some a → a.fits w = true) ∧
    ∀ i j a b, i ≠ j → bs i = some a → bs j = some b → a.apart b = true

/-- **A block that does not fit refutes `Apart`**, for every widths, blocks and number. -/
theorem Kernel.Apart.not_of_fits {w : Nat → Nat} {bs : Nat → Option Block} {i : Nat} {a : Block}
    (hi : bs i = some a) (h : a.fits w = false) : ¬ Kernel.Apart w bs :=
  fun hA => by simp [hA.1 i a hi] at h

/-- **Two blocks that are not apart refute `Apart`**, for every widths, blocks and two numbers. -/
theorem Kernel.Apart.not_of_apart {w : Nat → Nat} {bs : Nat → Option Block} {i j : Nat}
    {a b : Block} (hij : i ≠ j) (hi : bs i = some a) (hj : bs j = some b)
    (h : a.apart b = false) : ¬ Kernel.Apart w bs :=
  fun hA => by simp [hA.2 i j a b hij hi hj] at h

section sweep

variable {α : Type} (r : α → Nat × Nat)

/-- Whether test `t` holds of every two elements of list `l` whose ranges (`r`: start and length)
may share a byte, the first before the second, for every ranges, test and list sorted by start:
each element is tested against the next elements that start before its end (`List.takeWhile`). -/
def sweepAll (t : α → α → Bool) : List α → Bool
  | [] => true
  | x :: xs => (xs.takeWhile fun y => (r y).1 ≤ (r x).1 + (r x).2 - 1).all (t x) && sweepAll t xs

/-- `sweepAll` tests every two elements, the first before the second, whose ranges share a byte
(`rangesApart` false), for every ranges, test and list sorted by start. -/
theorem sweepAll_sound (t : α → α → Bool) :
    ∀ {l : List α}, l.Pairwise (fun a b => (r a).1 ≤ (r b).1) → sweepAll r t l = true →
      ∀ x y, List.Sublist [x, y] l → rangesApart (r x).1 (r x).2 (r y).1 (r y).2 = false →
        t x y = true
  | [], _, _, x, y, hs, _ => by simp at hs
  | z :: zs, h, ht, x, y, hs, hr => by
    rw [List.pairwise_cons] at h
    simp only [sweepAll, Bool.and_eq_true, List.all_eq_true] at ht
    rcases List.sublist_cons_iff.1 hs with hs | ⟨q, hq, hy⟩
    · exact sweepAll_sound t h.2 ht.2 x y hs hr
    · obtain ⟨rfl, rfl⟩ := List.cons_eq_cons.1 hq
      have hy' := List.singleton_sublist.1 hy
      refine ht.1 y ((MojoProof.Core.mem_takeWhile_key (fun e => (r e).1) ?_ h.2).2 hy')
      have := h.1 y hy'
      simp only [rangesApart, Bool.or_eq_false_iff, beq_eq_false_iff_ne, decide_eq_false_iff_not]
        at hr
      omega

/-- `sweepAll` holds when the test holds of every two elements, the first before the second, for
every ranges, test and list. -/
theorem sweepAll_complete (t : α → α → Bool) :
    ∀ {l : List α}, (∀ x y, List.Sublist [x, y] l → t x y = true) → sweepAll r t l = true
  | [], _ => rfl
  | z :: zs, h => by
    simp only [sweepAll, Bool.and_eq_true, List.all_eq_true]
    refine ⟨fun y hy => h z y (List.cons_sublist_cons.2 (List.singleton_sublist.2
      ((List.takeWhile_sublist _).subset hy))), sweepAll_complete t fun x y hs => h x y (hs.cons z)⟩

end sweep

/-- Two ranges share no byte in either order, for every starts and lengths. -/
theorem rangesApart_comm (x n y k : Nat) : rangesApart x n y k = rangesApart y k x n := by
  simp only [rangesApart]
  cases n == 0 <;> cases k == 0 <;> cases decide (x + n ≤ y) <;> cases decide (y + k ≤ x) <;> rfl

/-- The byte ranges of block `b` that the address check compares (`Block.apart`), each a start and
a length, by kind: its own range (`0`), its generic range (`1`, `Block.gen`), and (`2`) its
window's range from its base (`Block.span` bytes) for a block of a window space, its generic
address's (`Block.extent` bytes) for another. -/
def Block.range (b : Block) : Nat → Nat × Nat
  | 0 => (b.addr, b.size)
  | 1 => (b.gen, b.size)
  | _ => if windowSpace b.space then (b.base, b.span) else (b.gen, b.extent)

/-- **Two blocks not apart share a byte of their ranges of one kind, or a window space with two
bases**, for every two blocks: `Block.apart` is false only when the ranges of one kind `k < 3` of
the two (`Block.range`) share a byte, or when the two are of one window space with different
window bases. -/
theorem Block.range_of_apart {a b : Block} (h : a.apart b = false) :
    (∃ k < 3, rangesApart (a.range k).1 (a.range k).2 (b.range k).1 (b.range k).2 = false) ∨
      (windowSpace a.space = true ∧ a.space = b.space ∧ a.base ≠ b.base) := by
  simp only [Block.apart, Bool.and_eq_false_iff] at h
  rcases h with h | h
  · simp only [Block.disjoint, Bool.or_eq_false_iff, Bool.not_eq_false', Bool.and_eq_false_iff,
      bne_eq_false_iff_eq] at h
    rcases h.2 with ⟨-, h⟩ | h
    · exact .inl ⟨0, by omega, h⟩
    · exact .inl ⟨1, by omega, h⟩
  · unfold Block.windows at h
    cases ha : windowSpace a.space <;> cases hb : windowSpace b.space <;> simp only [ha, hb] at h
    · cases h
    · exact .inl ⟨2, by omega, by simpa [Block.range, ha, hb] using h⟩
    · exact .inl ⟨2, by omega, by simpa [Block.range, ha, hb] using h⟩
    · by_cases hs : a.space = b.space
      · simp only [hs, beq_self_eq_true, ↓reduceIte, beq_eq_false_iff_ne] at h
        exact .inr ⟨rfl, hs, h⟩
      · have hs' : (a.space == b.space) = false := by simpa using hs
        simp only [hs', Bool.false_eq_true, ↓reduceIte] at h
        exact .inl ⟨2, by omega, by simpa [Block.range, ha, hb] using h⟩

/-- **Two apart blocks of one window space have one window base**, for every two blocks. -/
theorem Block.base_of_apart {a b : Block} (hw : windowSpace a.space = true)
    (hs : a.space = b.space) (h : a.apart b = true) : a.base = b.base := by
  simp only [Block.apart, Bool.and_eq_true, Block.windows, hw, ← hs, beq_self_eq_true,
    ↓reduceIte, beq_iff_eq] at h
  exact h.2

/-- The blocks of `bs` numbered below `n`, each with its number, in order. -/
def Kernel.blocksBelow (n : Nat) (bs : Nat → Option Block) : List (Nat × Block) :=
  (List.range n).filterMap fun i => (bs i).map (i, ·)

/-- The entries of `Kernel.blocksBelow` are the blocks of `bs` below `n` with their numbers, for
every bound and blocks. -/
@[simp] theorem Kernel.mem_blocksBelow {n : Nat} {bs : Nat → Option Block} {i : Nat}
    {a : Block} : (i, a) ∈ Kernel.blocksBelow n bs ↔ i < n ∧ bs i = some a := by
  simp only [Kernel.blocksBelow, List.mem_filterMap, List.mem_range, Option.map_eq_some_iff,
    Prod.mk.injEq]
  constructor
  · rintro ⟨i', hi, a', ha, rfl, rfl⟩
    exact ⟨hi, ha⟩
  · rintro ⟨hi, ha⟩
    exact ⟨i, hi, a, ha, rfl, rfl⟩

/-- Two numbered blocks pass the test of a pair: they are one number, or they are apart both ways
(`Block.apart`). -/
def Block.pairOk (x y : Nat × Block) : Bool := x.1 == y.1 || (x.2.apart y.2 && y.2.apart x.2)

/-- **The address check, by sorting**, of the blocks of `bs` numbered below `n`, for pointer widths
`w`: each block fits (`Block.fits`); in each window space, each block and the space's first block
pass `Block.pairOk`; and for each kind of range (`Block.range`), the blocks' ranges of that kind,
each with its block, sorted by start (`MojoProof.Core.keySort`), each range and the next ones that start
before its end (`sweepAll`) pass the test of their blocks (`Block.pairOk`). It is `Apart`'s test
on the blocks numbered below `n` (`Kernel.apartBelow_iff`). -/
def Kernel.apartBelow (w : Nat → Nat) (n : Nat) (bs : Nat → Option Block) : Bool :=
  let B := Kernel.blocksBelow n bs
  B.all (fun x => x.2.fits w) &&
    ([3, 4, 5].all fun s => match B.find? (·.2.space == s) with
      | none => true
      | some f => B.all fun x => x.2.space != s || Block.pairOk x f) &&
    [0, 1, 2].all fun k =>
      sweepAll (fun e : (Nat × Nat) × (Nat × Block) => e.1) (fun e e' => Block.pairOk e.2 e'.2)
        (MojoProof.Core.keySort (fun e => e.1.1) (B.map fun x => (x.2.range k, x)))

/-- **The address check by sorting is `Apart`'s test of every two blocks below `n`**: each fits,
and every two at different numbers are apart, for every widths, bound and blocks. -/
theorem Kernel.apartBelow_iff {w : Nat → Nat} {n : Nat} {bs : Nat → Option Block} :
    Kernel.apartBelow w n bs = true ↔
      (∀ i a, i < n → bs i = some a → a.fits w = true) ∧
        ∀ i j a b, i < n → j < n → i ≠ j → bs i = some a → bs j = some b → a.apart b = true := by
  have hE : ∀ {k : Nat} {p : Nat × Nat} {i : Nat} {a : Block}, (p, (i, a)) ∈
      MojoProof.Core.keySort (fun e : (Nat × Nat) × (Nat × Block) => e.1.1)
        ((Kernel.blocksBelow n bs).map fun x => (x.2.range k, x)) ↔
        p = a.range k ∧ i < n ∧ bs i = some a := by
    intro k p i a
    simp only [MojoProof.Core.mem_keySort, List.mem_map, Prod.mk.injEq]
    constructor
    · rintro ⟨⟨i', a'⟩, hx, rfl, rfl, rfl⟩
      exact ⟨rfl, Kernel.mem_blocksBelow.1 hx⟩
    · rintro ⟨rfl, hx⟩
      exact ⟨(i, a), Kernel.mem_blocksBelow.2 hx, rfl, rfl⟩
  simp only [Kernel.apartBelow, Bool.and_eq_true, List.all_eq_true]
  constructor
  · rintro ⟨⟨hf, hw⟩, hs⟩
    refine ⟨fun i a hi ha => hf (i, a) (Kernel.mem_blocksBelow.2 ⟨hi, ha⟩), ?_⟩
    intro i j a b hi hj hij ha hb
    cases hab : a.apart b
    · exfalso
      have hpair : ∀ (x y : (Nat × Nat) × (Nat × Block)), x.2.1 ≠ y.2.1 →
          Block.pairOk x.2 y.2 = true → x.2.2.apart y.2.2 = true ∧ y.2.2.apart x.2.2 := by
        intro x y hxy h
        simpa [Block.pairOk, hxy] using h
      rcases Block.range_of_apart hab with ⟨k, hk, hr⟩ | ⟨hws, hsp, hbase⟩
      · have hs := hs k (by simp only [List.mem_cons, List.not_mem_nil, or_false]; omega)
        have hx := (hE (k := k)).2 ⟨rfl, hi, ha⟩
        have hy := (hE (k := k)).2 ⟨rfl, hj, hb⟩
        have hne : (a.range k, (i, a)) ≠ (b.range k, (j, b)) := fun h => hij (congrArg (·.2.1) h)
        rcases MojoProof.Core.sublist_pair hne hx hy with h | h
        · have := hpair _ _ hij
            (sweepAll_sound (fun e : (Nat × Nat) × (Nat × Block) => e.1) _
              (MojoProof.Core.pairwise_keySort _ _) hs _ _ h hr)
          simp [this.1] at hab
        · rw [rangesApart_comm] at hr
          have := hpair _ _ (Ne.symm hij)
            (sweepAll_sound (fun e : (Nat × Nat) × (Nat × Block) => e.1) _
              (MojoProof.Core.pairwise_keySort _ _) hs _ _ h hr)
          simp [this.2] at hab
      · have hs3 : a.space ∈ [3, 4, 5] := by
          simp only [windowSpace, Bool.or_eq_true, beq_iff_eq] at hws
          simp only [List.mem_cons, List.not_mem_nil, or_false]
          omega
        have hw' := hw a.space hs3
        cases hfind : (Kernel.blocksBelow n bs).find? (·.2.space == a.space) with
        | none =>
          rw [List.find?_eq_none] at hfind
          exact absurd (by simp) (hfind (i, a) (Kernel.mem_blocksBelow.2 ⟨hi, ha⟩))
        | some f =>
          rw [hfind] at hw'
          simp only [List.all_eq_true] at hw'
          have hfm := List.mem_of_find?_eq_some hfind
          have hfs : f.2.space = a.space := by simpa using List.find?_some hfind
          obtain ⟨fi, fb⟩ := f
          have hfb := (Kernel.mem_blocksBelow.1 hfm).2
          have base : ∀ k c, (k, c) ∈ Kernel.blocksBelow n bs → c.space = a.space →
              c.base = fb.base := by
            intro k c hk hc
            have := hw' (k, c) hk
            simp only [hc, bne_self_eq_false, Bool.false_or, Block.pairOk, Bool.or_eq_true,
              beq_iff_eq, Bool.and_eq_true] at this
            rcases this with rfl | ⟨h1, -⟩
            · rw [(Kernel.mem_blocksBelow.1 hk).2] at hfb
              cases hfb
              rfl
            · exact Block.base_of_apart (hc ▸ hws) (hc.trans hfs.symm) h1
          exact hbase ((base i a (Kernel.mem_blocksBelow.2 ⟨hi, ha⟩) rfl).trans
            (base j b (Kernel.mem_blocksBelow.2 ⟨hj, hb⟩) hsp.symm).symm)
    · rfl
  · rintro ⟨hf, hp⟩
    have hok : ∀ x y : Nat × Block, x ∈ Kernel.blocksBelow n bs → y ∈ Kernel.blocksBelow n bs →
        Block.pairOk x y = true := by
      rintro ⟨i, a⟩ ⟨j, b⟩ hx hy
      obtain ⟨hi, ha⟩ := Kernel.mem_blocksBelow.1 hx
      obtain ⟨hj, hb⟩ := Kernel.mem_blocksBelow.1 hy
      by_cases hij : i = j
      · simp [Block.pairOk, hij]
      · simp [Block.pairOk, hp i j a b hi hj hij ha hb,
          hp j i b a hj hi (Ne.symm hij) hb ha]
    refine ⟨⟨fun x hx => ?_, fun s _ => ?_⟩, ?_⟩
    · obtain ⟨i, a⟩ := x
      exact hf i a (Kernel.mem_blocksBelow.1 hx).1 (Kernel.mem_blocksBelow.1 hx).2
    · split
      · rfl
      · rename_i f hfind
        simp only [List.all_eq_true]
        intro x hx
        simp [hok x f hx (List.mem_of_find?_eq_some hfind)]
    · intro k _
      refine sweepAll_complete _ _ fun x y hs => ?_
      obtain ⟨p, i, a⟩ := x
      obtain ⟨q, j, b⟩ := y
      have hx := (hE.1 (hs.subset (by simp : ((p, (i, a)) : (Nat × Nat) × (Nat × Block)) ∈
        [(p, (i, a)), (q, (j, b))]))).2
      have hy := (hE.1 (hs.subset (by simp : ((q, (j, b)) : (Nat × Nat) × (Nat × Block)) ∈
        [(p, (i, a)), (q, (j, b))]))).2
      exact hok _ _ (Kernel.mem_blocksBelow.2 hx) (Kernel.mem_blocksBelow.2 hy)

/-- **The test below `n` gives `Apart`** for every widths, bound `n` and blocks `bs` with no block
from `n` on. -/
theorem Kernel.Apart.of_below {w : Nat → Nat} {n : Nat} {bs : Nat → Option Block}
    (h : Kernel.apartBelow w n bs = true) (hn : ∀ c, n ≤ c → bs c = none) : Kernel.Apart w bs := by
  have lt : ∀ {i a}, bs i = some a → i < n := fun {i a} hi =>
    Nat.lt_of_not_le fun hc => by rw [hn i hc] at hi; cases hi
  obtain ⟨hf, hp⟩ := Kernel.apartBelow_iff.1 h
  exact ⟨fun i a hi => hf i a (lt hi) hi,
    fun i j a b hij hi hj => hp i j a b (lt hi) (lt hj) hij hi hj⟩

/-- The owner of a block as text. -/
def Owner.text : Owner → String
  | .all => "every thread's"
  | .cta b => s!"block of threads {b}'s"
  | .thread n => s!"thread {n}'s"

/-- The first block below `n` that does not fit, or the first two block numbers below `n` whose
blocks are not apart, as text with their spaces, owners (`Owner.text`), sizes and addresses, and
the check that fails: the end (`Block.ends`), the size (`Block.sized`), the space or its window
base (`Block.known`), the generic address 0 (`Block.nonnull`), the overlap one thread can access
(`Block.disjoint`), two window bases of one space, or a window's range over another's or over a
block outside the windows or its address (`Block.windows`); `none` when `apartBelow`'s test
holds. -/
def Kernel.apartFail (w : Nat → Nat) (n : Nat) (bs : Nat → Option Block) : Option String :=
  let text (i : Nat) (a : Block) : String :=
    s!"block {i} (space {a.space}, {a.owner.text}, {a.size} bytes at {a.addr}, generic {a.gen})"
  let win (a : Block) : String :=
    s!"the window of space {a.space} (from {a.base}, at least {a.span} bytes)"
  (List.range n).findSome? fun i => match bs i with
    | none => none
    | some a =>
      if !a.ends w then some s!"{text i a} does not fit in its address spaces" else
      if !a.sized w then
        some s!"{text i a} is larger than the largest signed index of its address spaces" else
      if !knownSpace a.space then some s!"{text i a} is in an address space the test does not know"
      else if !a.known then some s!"{text i a} has a generic address below its own" else
      if !a.nonnull then some s!"{text i a} holds the generic address 0, the null pointer" else
      (List.range n).findSome? fun j => if i == j then none else match bs j with
        | none => none
        | some b =>
          if !a.disjoint b then
            some s!"{text i a} and {text j b} overlap, and one thread can access both"
          else if a.windows b then none
          else if a.space == b.space then
            some s!"{text i a} and {text j b} have two window bases, {a.base} and {b.base}"
          else if windowSpace a.space && windowSpace b.space then
            some s!"{text i a} and {text j b}: {win a} and {win b} overlap"
          else if windowSpace a.space then some s!"{text j b} is in {win a} of {text i a}"
          else some s!"{text i a} is in {win b} of {text j b}"

/-- The checks of `Launch.Valid` on side `d`: the grid's and the block's sides are positive and
at most `maxGrid d` and `maxBlock d`, and the cluster's side is positive and divides the grid's. -/
def Launch.sideOk (L : Launch) (d : Dim) : Bool :=
  decide (0 < L.grid d ∧ L.grid d ≤ Launch.maxGrid d ∧ 0 < L.block d ∧
    L.block d ≤ Launch.maxBlock d ∧ 0 < L.cluster d ∧ L.grid d % L.cluster d = 0)

/-- `Launch.Valid` as a test: every side passes `Launch.sideOk`, a block has at most 1024
threads and a cluster at most 256 blocks. -/
def Launch.valid (L : Launch) : Bool :=
  L.sideOk .x && L.sideOk .y && L.sideOk .z && decide (volume L.block ≤ 1024) &&
    decide (volume L.cluster ≤ 256)

/-- **A launch that passes the test is valid**, for every launch: at a closed launch `by decide`
proves the premise. -/
theorem Launch.Valid.of_valid {L : Launch} (h : L.valid = true) : L.Valid := by
  simp only [Launch.valid, Bool.and_eq_true, decide_eq_true_eq] at h
  obtain ⟨⟨⟨⟨hx, hy⟩, hz⟩, ht⟩, hc⟩ := h
  have hd : ∀ d, 0 < L.grid d ∧ L.grid d ≤ Launch.maxGrid d ∧ 0 < L.block d ∧
      L.block d ≤ Launch.maxBlock d ∧ 0 < L.cluster d ∧ L.grid d % L.cluster d = 0 := fun d =>
    of_decide_eq_true (by cases d <;> assumption)
  exact ⟨fun d => (hd d).1, fun d => (hd d).2.1, fun d => (hd d).2.2.1, fun d => (hd d).2.2.2.1,
    ht, fun d => (hd d).2.2.2.2.1, fun d => Nat.dvd_of_mod_eq_zero (hd d).2.2.2.2.2, hc⟩

/-- The empty memory has no block from its `next` on. -/
theorem Mem.empty_freeAbove : ({} : Mem).FreeAbove := fun _ _ => rfl

/-- **An allocation at the next number keeps `Mem.FreeAbove`**, for every layout, memory with no
block from its `next` on, space, size, alignment, liveness, owner, addresses and initial bytes. -/
theorem Mem.alloc_freeAbove {l : Layout} {m : Mem} (h : m.FreeAbove) (space size align : Nat)
    (live readOnly : Bool) (owner : Owner) (addr gaddr : Nat) (init : List MemByte) :
    (m.alloc l space size align live readOnly owner addr gaddr init).1.FreeAbove := by
  intro c hc
  simp only [Mem.alloc, Mem.set] at hc ⊢
  have hne : c ≠ m.next := by omega
  simp only [hne, ↓reduceIte]
  exact h c (by omega)

/-- From `s`, bit `j` added for `j` from `k - 1` down to 0 when the square of the sum stays at most
`n`: from `s = 0`, the integer square root of `n` (the largest `s` with `s * s ≤ n`) when that is
below `2 ^ k`. Structural in `k`, so the kernel evaluates it. -/
def Kernel.sqrtBits (n : Nat) : Nat → Nat → Nat
  | 0, s => s
  | k + 1, s =>
    if (s + 2 ^ k) * (s + 2 ^ k) ≤ n then Kernel.sqrtBits n k (s + 2 ^ k) else Kernel.sqrtBits n k s

/-- `Nat.unpair` with the square root by 64 bits (`Kernel.sqrtBits n 64 0`), so the kernel evaluates
it: the pair whose `Nat.pair` is `n`, for `n` below `2 ^ 128` (the tests compare it with
`Nat.unpair` at indices below 1000; not proved here). From `2 ^ 128` on the root is cut at `2 ^ 64 -
1` and the pair is not `Nat.unpair`'s: at `2 ^ 128 = Nat.pair 0 (2 ^ 64)` it is `(2 ^ 64 - 1, 2 ^
64)`, whose `Nat.pair` is `2 ^ 128 + 2 ^ 64 - 1`. -/
def Kernel.unpair (n : Nat) : Nat × Nat :=
  let s := Kernel.sqrtBits n 64 0
  if n - s * s < s then (n - s * s, s) else (s, n - s * s - s)

/-- **The separating choice**, defined once for every launch. `Grid.start` reads block of threads
`b`'s shared memory at indices `Nat.pair (b + 2) x` (the dynamic block's own and generic addresses
at `x = 0, 1`, the `i`-th internal shared global's at `2 i + 2, 2 i + 3`): at such an index below `2
^ 128` (read by `Kernel.unpair`, which is `Nat.unpair` there) the choice is `(x / 2 + 1) * 2 ^ 16`,
plus `2 ^ 48` for odd `x`, so at one alignment `al` every shared block has window base `2 ^ 48 *
al`, own addresses `65536 * al` apart and its window from `2 ^ 48 * al`. Every other index `i` below
`2 ^ 128` (the `byval` copies', `Nat.pair 0 _`, and the `alloca`s', `Nat.pair 1 _`) gets `(i + 1) *
2 ^ 12`: at one alignment the addresses `Mem.alloc` makes from two of them differ by at least
`4096 * al` unless one wraps around its space's end. From `2 ^ 128` on, `Kernel.unpair` is not
`Nat.unpair`, and an index may take the other branch: `Nat.pair 0 (2 ^ 64) = 2 ^ 128`, a `byval`
copy's index, gets the shared form `(2 ^ 63 + 1) * 2 ^ 16` (`Kernel.unpair` gives `(2 ^ 64 - 1, 2 ^
64)`). At two alignments two addresses may be equal (indices 0 and 1 at alignments 2 and 1 both give
8192), and two shared blocks of two alignments get two window bases, so the test decides each run (a
run whose check passes is checked at the addresses this choice gives, at every index). -/
def Kernel.SepChoice : Nat → Nat := fun i =>
  match Kernel.unpair i with
  | (_ + 2, x) => (x / 2 + 1) * 2 ^ 16 + if x % 2 = 0 then 0 else 2 ^ 48
  | _ => (i + 1) * 2 ^ 12

/-- The shared globals `Grid.start` allocates without an error of its own: every global is in
address space 3 and has no initializer and is not `constant`, or is initialized with `undef`
(the premise of `Sym.Grid.start_free`), as a test. -/
def _root_.MojoProof.LLVM.Program.sharedGlobals (prog : Program) : Bool :=
  prog.module.globals.toList.all fun g => g.addrSpace == 3 && match g.init with
    | none => !g.isConst
    | some .undef => true
    | some _ => false

/-- `Program.sharedGlobals` gives `Sym.Grid.start_free`'s premise, for every program. -/
theorem _root_.MojoProof.LLVM.Program.sharedGlobals_spec {prog : Program}
    (h : prog.sharedGlobals = true) :
    ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef) := by
  intro g hg
  have := List.all_eq_true.1 h g hg
  simp only [Bool.and_eq_true, beq_iff_eq] at this
  refine ⟨this.1, ?_⟩
  obtain ⟨-, h2⟩ := this
  revert h2
  cases g.init with
  | none => simp
  | some v => cases v <;> simp

end MojoProof.Sem

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- No summary of a path of `paths` has an `alloca`'s effect (`SEff.allocates`), as a test. -/
def noAlloca (paths : List (List (Nat × List Cond × Summary))) : Bool :=
  paths.all fun ps => ps.all fun x => !SEff.allocates x.2.2.effs

/-- `Mem.SameShape` at every number is transitive, for every three memories. -/
theorem Mem.SameShape.trans' {m₁ m₂ m₃ : Mem} (h₁ : m₁.SameShape (fun _ => True) m₂)
    (h₂ : m₂.SameShape (fun _ => True) m₃) : m₁.SameShape (fun _ => True) m₃ :=
  fun b hb => (h₁ b hb).trans (h₂ b hb)

/-- The memory after a block whose effects have no `alloca`'s has the entry memory's shape at
every number (`SEff.run_shape`; the entry memory itself when the effects fault), for every
valuation and summary. -/
theorem Valuation.after_shape {V : Valuation} {S : Summary} (h : SEff.allocates S.effs = false) :
    V.mem.SameShape (fun _ => True) (V.after S).mem := by
  show V.mem.SameShape _ ((SEff.run V (vals V S.nodes) S.effs).toOption.getD V.mem)
  cases hr : SEff.run V (vals V S.nodes) S.effs with
  | error => exact fun _ _ => rfl
  | ok m => exact SEff.run_shape hr _ (by simp [SEff.blocks_eq_nil h])

/-- Along a path whose summaries have no `alloca`'s effects, the last block's entry memory has
the first block's entry memory's shape at every number, and the last block's summary has no
`alloca`'s effect either, for every flag, valuation, label, summary and path. -/
theorem Valuation.lastWith_shape (contract : Bool) : ∀ (V : Valuation) (l : Nat) (S : Summary)
    (ps : List (Nat × List Cond × Summary)), SEff.allocates S.effs = false →
    (∀ x ∈ ps, SEff.allocates x.2.2.effs = false) →
    V.mem.SameShape (fun _ => True) (V.lastWith contract l S ps).1.mem ∧
      SEff.allocates (V.lastWith contract l S ps).2.2.effs = false
  | V, _, _, [], hS, _ => ⟨fun _ _ => rfl, hS⟩
  | V, l, S, (l', ds, S') :: ps, hS, hps => by
    obtain ⟨h₁, h₂⟩ := Valuation.lastWith_shape contract (V.intoWith contract l S) l' S' ps
      (hps _ List.mem_cons_self) (fun x hx => hps x (List.mem_cons_of_mem _ hx))
    rw [Valuation.intoWith_mem] at h₁
    exact ⟨Mem.SameShape.trans' (Valuation.after_shape hS) h₁, h₂⟩

/-- The memory the last block of a path whose summaries have no `alloca`'s effects leaves
(`Ret.out contract`) has the entry memory's shape at every number, for every flag and valuation
`V` whose memory is the default memory `d`. -/
theorem Ret.out_shape {contract : Bool} {V : Valuation} {d : Mem} (hV : V.mem = d) :
    ∀ {ps : List (Nat × List Cond × Summary)}, (∀ x ∈ ps, SEff.allocates x.2.2.effs = false) →
      d.SameShape (fun _ => True) (Ret.out contract V d ps)
  | [], _ => fun _ _ => rfl
  | (l, ds, S) :: ps, h => by
    obtain ⟨h₁, h₂⟩ := Valuation.lastWith_shape contract V l S ps (h _ List.mem_cons_self)
      (fun x hx => h x (List.mem_cons_of_mem _ hx))
    simp only [Ret.out]
    split
    · rename_i me hme
      subst hV
      exact Mem.SameShape.trans' h₁ (SEff.run_shape hme _ (by simp [SEff.blocks_eq_nil h₂]))
    · exact fun _ _ => rfl

/-- **With no `alloca`'s effects, the threads keep the start's blocks' shapes**: for every flag,
grid `g`, contexts and paths with `noAlloca`, the memory threads `0` to `k - 1` leave in turn
(`Kernel.mems contract`) has `g`'s memory's shape at every number, a number with no block
included. -/
theorem Kernel.mems_shape {contract : Bool} {g : Grid} {c : Nat → Ctx}
    {paths : List (List (Nat × List Cond × Summary))} (hn : noAlloca paths = true) :
    ∀ k, g.mem.SameShape (fun _ => True) (Kernel.mems contract g c paths k)
  | 0 => fun _ _ => rfl
  | k + 1 => by
    have ih := Kernel.mems_shape (contract := contract) (g := g) (c := c) hn k
    simp only [Kernel.mems, Kernel.turns, Kernel.turn]
    split
    · rename_i f _
      refine Mem.SameShape.trans' ih
        (Ret.out_shape (V := Valuation.entry (c k) 0 (Kernel.turns contract g c paths k).1 f) rfl
          fun x hx => ?_)
      unfold Ret.pick at hx
      cases hp : paths.find? (Ret.check contract
          (Valuation.entry (c k) 0 (Kernel.turns contract g c paths k).1 f)) with
      | none => simp [hp] at hx
      | some ps =>
        simp only [hp, Option.getD_some] at hx
        have := List.all_eq_true.1 (List.all_eq_true.1 hn ps (List.mem_of_find?_eq_some hp)) x hx
        simpa using this
    · exact ih

/-- The memory the threads leave in turn has no block from the start memory's `next` on, for
every flag, grid whose memory has none (`Mem.FreeAbove`), contexts, paths with `noAlloca` and
number of threads (`Kernel.mems_shape`). -/
theorem Kernel.mems_free {contract : Bool} {g : Grid} {c : Nat → Ctx}
    {paths : List (List (Nat × List Cond × Summary))} (hn : noAlloca paths = true)
    (hg : g.mem.FreeAbove) (k : Nat) :
    ∀ b, g.mem.next ≤ b → (Kernel.mems contract g c paths k).blocks b = none := by
  intro b hb
  have := Kernel.mems_shape (contract := contract) (g := g) (c := c) hn k b trivial
  rw [hg b hb] at this
  exact Option.map_eq_none_iff.1 this.symm

end MojoProof.Sym

namespace MojoProof.Sem

open MojoProof.LLVM

/-- The admission of the spec-free mode with the address check, as a test, with or without
`fmul contract` (the flag `contract`): every global is a shared one `Grid.start` allocates
(`Program.sharedGlobals`), no summary of `paths` has an `alloca`'s effect (`Sym.noAlloca`), the
start at choice `ch` and oracle `ω` succeeds with grid `g` and contexts `c`, every thread has a
path that `Ret.check contract` accepts (`Sym.Kernel.check contract`), the trace of the memory the
threads leave in turn (`Sym.Kernel.mems contract`) has no data race (`MojoProof.Core.racy`, decided by
access and range of keys: `MojoProof.Core.racyByKey`, equal to it on every trace,
`MojoProof.Core.racyByKey_eq`) and keeps the promise of `!invariant.load`, and that memory's blocks
below the start memory's `next` pass `apartBelow` at the program's pointer widths
(`Kernel.Apart`'s checks); false when the start faults. -/
def Kernel.admitsApart (contract : Bool) (prog : Program) (fn : Func) (L : Launch)
    (args : List Val) (m : Mem)
    (paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary)))
    (ch : Nat → Nat) (ω : Nat → Nat → Nat) : Bool :=
  prog.sharedGlobals && MojoProof.Sym.noAlloca paths && match Grid.start prog fn L args m ch ω with
  | .ok (g, c) => MojoProof.Sym.Kernel.check contract g c paths &&
      !MojoProof.Core.racyByKey sig
        ((MojoProof.Sym.Kernel.mems contract g c paths g.threads.size).trace.map
          (Event.toCore L)).reverse &&
      MojoProof.Core.kept sig ((MojoProof.Sym.Kernel.mems contract g c paths g.threads.size).trace.map
        (Event.toCore L)).reverse &&
      Kernel.apartBelow (fun a => (prog.layout.ptr a).1) g.mem.next
        (MojoProof.Sym.Kernel.mems contract g c paths g.threads.size).blocks
  | .error _ => false

/-- **Every observed run passes the address check.** For every flag `contract`, program `prog`,
kernel `fn` that is the module's kernel definition of its name (`Program.entry`, by `mojo_entry`
at a concrete module), list of paths that `coversEntryWith contract` accepts (`coversEntry` at
`contract := false`, the `example` after it), launch `L`, arguments `args`, memory `m` whose
pointer bytes are known (`Mem.BytesIn`) and with no block from its `next` on (`Mem.FreeAbove`),
choice `ch` and oracle `ω` at which `Kernel.admitsApart contract` holds: the kernel is sound at
that one choice and oracle for the observation of the blocks and the relation `Kernel.Apart` at
the program's pointer widths (`Sym.Kernel.sound_eval`; the memory the threads leave in turn has
no block from the start memory's `next` on, `Sym.Kernel.mems_free`, `Sym.Grid.start_free`): the
run's blocks share no byte where one thread can access two, have sizes at most the largest signed
index, hold no byte at the generic address 0, and are consistent with some placement of one
window per space that covers its blocks' ranges and addresses; not that the hardware's windows
are that large, nor that a machine would choose these addresses. -/
theorem Kernel.sound_apart {contract : Bool} {prog : Program} {fn : Func}
    {paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary))}
    (hc : MojoProof.Sym.coversEntryWith contract prog fn paths = true) {L : Launch}
    {args : List Val} {m : Mem} (hm : m.BytesIn m.Known) (hf : m.FreeAbove) {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} (ha : Kernel.admitsApart contract prog fn L args m paths ch ω = true)
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    Kernel.Sound prog fn L args m (fun ch' ω' => ch' = ch ∧ ω' = ω) (fun m => some m.blocks)
      (Kernel.Apart (fun a => (prog.layout.ptr a).1)) := by
  unfold Kernel.admitsApart at ha
  simp only [Bool.and_eq_true] at ha
  obtain ⟨⟨hg, hn⟩, ha⟩ := ha
  split at ha
  · rename_i g c hs
    simp only [Bool.and_eq_true, Bool.not_eq_true'] at ha
    obtain ⟨⟨⟨hk, hr⟩, hp⟩, hA⟩ := ha
    rw [MojoProof.Core.racyByKey_eq] at hr
    have hfree :=
      MojoProof.Sym.Grid.start_free hs (MojoProof.LLVM.Program.sharedGlobals_spec hg) hf
    exact MojoProof.Sym.Kernel.sound_eval hc hm hs (fun _ _ h => congrArg some h) hk
      ⟨hr, hp⟩ (R := Kernel.Apart (fun a => (prog.layout.ptr a).1))
      ⟨_, rfl, Kernel.Apart.of_below hA (MojoProof.Sym.Kernel.mems_free hn hfree _)⟩ hfn
  · cases ha

-- `Kernel.sound_apart` at f709d3c, without the flag (`coversEntry`): the theorem's statement at
-- `contract := false`.
example {prog : Program} {fn : Func}
    {paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary))}
    (hc : MojoProof.Sym.coversEntry prog fn paths = true) {L : Launch} {args : List Val}
    {m : Mem} (hm : m.BytesIn m.Known) (hf : m.FreeAbove) {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} (ha : Kernel.admitsApart false prog fn L args m paths ch ω = true)
    (hfn : prog.entry fn.name = some fn) :
    Kernel.Sound prog fn L args m (fun ch' ω' => ch' = ch ∧ ω' = ω) (fun m => some m.blocks)
      (Kernel.Apart (fun a => (prog.layout.ptr a).1)) :=
  Kernel.sound_apart hc hm hf ha hfn

/-- **An observed run that passes the address check**, for every flag `contract`, program,
kernel, paths that `coversEntryWith contract` accepts, launch, arguments, memory with known
pointer bytes and no block from its `next` on, choice `ch` and oracle `ω` at which
`Kernel.admitsApart contract` holds: some complete run of
`fn` at `ch` and `ω` is observed (`Kernel.Obs`, the blocks) with blocks that are `Kernel.Apart`
at the program's pointer widths (`Kernel.Sound.exists_obs` at `Kernel.sound_apart`). -/
theorem Kernel.obs_apart {contract : Bool} {prog : Program} {fn : Func}
    {paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary))}
    (hc : MojoProof.Sym.coversEntryWith contract prog fn paths = true) {L : Launch}
    {args : List Val} {m : Mem} (hm : m.BytesIn m.Known) (hf : m.FreeAbove) {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} (ha : Kernel.admitsApart contract prog fn L args m paths ch ω = true)
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    ∃ y, MojoProof.Sym.Kernel.Obs prog fn L args m (fun m => some m.blocks) ch ω y ∧
      Kernel.Apart (fun a => (prog.layout.ptr a).1) y :=
  Kernel.Sound.exists_obs (Kernel.sound_apart hc hm hf ha hfn) ⟨rfl, rfl⟩

-- `Kernel.obs_apart` at f709d3c, without the flag (`coversEntry`): the theorem's statement at
-- `contract := false`.
example {prog : Program} {fn : Func}
    {paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary))}
    (hc : MojoProof.Sym.coversEntry prog fn paths = true) {L : Launch} {args : List Val}
    {m : Mem} (hm : m.BytesIn m.Known) (hf : m.FreeAbove) {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} (ha : Kernel.admitsApart false prog fn L args m paths ch ω = true)
    (hfn : prog.entry fn.name = some fn) :
    ∃ y, MojoProof.Sym.Kernel.Obs prog fn L args m (fun m => some m.blocks) ch ω y ∧
      Kernel.Apart (fun a => (prog.layout.ptr a).1) y :=
  Kernel.obs_apart hc hm hf ha hfn

/-- **The address check of any observed run**, for every flag `contract`, program, kernel, paths
that `coversEntryWith contract` accepts, launch, arguments, memory with known pointer bytes and
no block from its `next` on, choice `ch` and oracle `ω` at which `Kernel.admitsApart contract`
holds, and blocks `y` of a
complete run at `ch` and `ω` (`Kernel.Obs`): `y` is `Kernel.Apart` at the program's pointer
widths (`Kernel.Sound.obs` at `Kernel.sound_apart`). It adds the test to a witness of another
relation at that choice and oracle. -/
theorem Kernel.apart_of_obs {contract : Bool} {prog : Program} {fn : Func}
    {paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary))}
    (hc : MojoProof.Sym.coversEntryWith contract prog fn paths = true) {L : Launch}
    {args : List Val} {m : Mem} (hm : m.BytesIn m.Known) (hf : m.FreeAbove) {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} (ha : Kernel.admitsApart contract prog fn L args m paths ch ω = true)
    {y : Nat → Option Block}
    (hy : MojoProof.Sym.Kernel.Obs prog fn L args m (fun m => some m.blocks) ch ω y)
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    Kernel.Apart (fun a => (prog.layout.ptr a).1) y :=
  MojoProof.Sym.Kernel.Sound.obs (Kernel.sound_apart hc hm hf ha hfn) ⟨rfl, rfl⟩ hy

-- `Kernel.apart_of_obs` at f709d3c, without the flag (`coversEntry`): the theorem's statement at
-- `contract := false`.
example {prog : Program} {fn : Func}
    {paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary))}
    (hc : MojoProof.Sym.coversEntry prog fn paths = true) {L : Launch} {args : List Val}
    {m : Mem} (hm : m.BytesIn m.Known) (hf : m.FreeAbove) {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} (ha : Kernel.admitsApart false prog fn L args m paths ch ω = true)
    {y : Nat → Option Block}
    (hy : MojoProof.Sym.Kernel.Obs prog fn L args m (fun m => some m.blocks) ch ω y)
    (hfn : prog.entry fn.name = some fn) :
    Kernel.Apart (fun a => (prog.layout.ptr a).1) y :=
  Kernel.apart_of_obs hc hm hf ha hy hfn

/-- **A block apart from every block keeps the check**: for every widths `w`, blocks `bs` that
pass `Kernel.Apart`, number `n` and block `b` that fits (`Block.fits`), if `b` and every block of
`bs` are apart both ways (`Block.apart`), then `bs` with `b` at `n` (as `Mem.set` and
`Mem.alloc` at `n` give it) passes `Kernel.Apart`. A block `bs` had at `n` is replaced, so the
premise is asked of it too. -/
theorem Kernel.Apart.insert {w : Nat → Nat} {bs : Nat → Option Block} {n : Nat} {b : Block}
    (hA : Kernel.Apart w bs) (hb : b.fits w = true)
    (hab : ∀ i a, bs i = some a → a.apart b = true ∧ b.apart a = true) :
    Kernel.Apart w (fun c => if c = n then some b else bs c) := by
  refine ⟨fun i a hi => ?_, fun i j a a' hij hi hj => ?_⟩
  · dsimp only at hi
    by_cases h : i = n
    · rw [ite_eq_left h, Option.some.injEq] at hi
      exact hi ▸ hb
    · rw [ite_eq_right h] at hi
      exact hA.1 i a hi
  · dsimp only at hi hj
    by_cases h1 : i = n <;> by_cases h2 : j = n
    · exact absurd (h1.trans h2.symm) hij
    · rw [ite_eq_left h1, Option.some.injEq] at hi
      rw [ite_eq_right h2] at hj
      exact hi ▸ (hab j a' hj).2
    · rw [ite_eq_right h1] at hi
      rw [ite_eq_left h2, Option.some.injEq] at hj
      exact hj ▸ (hab i a hi).1
    · rw [ite_eq_right h1] at hi
      rw [ite_eq_right h2] at hj
      exact hA.2 i j a a' hij hi hj

/-- The fields of a block the address check reads: its shape (`Block.shape`: space, size, own
and generic address) and its owner. -/
def Block.key (b : Block) : (Nat × Nat × Nat × Nat) × Owner := (b.shape, b.owner)

/-- **Blocks of one key pass the same tests**, for every widths `w` and blocks `a`, `a'` with the
same space, size, addresses and owner (`Block.key`): `a` fits exactly when `a'` does, and for
every block `b`, `a` and `b` are apart (both ways) exactly when `a'` and `b` are. -/
theorem Block.key_tests {w : Nat → Nat} {a a' : Block} (h : a.key = a'.key) :
    a.fits w = a'.fits w ∧ ∀ b, a.apart b = a'.apart b ∧ b.apart a = b.apart a' := by
  obtain ⟨_, _, _, _, _, _, _, _⟩ := a
  obtain ⟨_, _, _, _, _, _, _, _⟩ := a'
  simp only [Block.key, Block.shape, Prod.mk.injEq] at h
  obtain ⟨⟨rfl, rfl, rfl, rfl⟩, rfl⟩ := h
  exact ⟨rfl, fun _ => ⟨rfl, rfl⟩⟩

/-- **The check reads only the blocks' keys**: for every widths `w` and blocks `bs` and `bs'`
with, at every number, blocks of one key (`Block.key`: space, size, addresses and owner) or none
at both, `bs'` passes `Kernel.Apart` when `bs` does. So a change of a block's bytes, liveness or
read-only flag (a store, `Block.put`, `Mem.setLive`) keeps the check. -/
theorem Kernel.Apart.of_key {w : Nat → Nat} {bs bs' : Nat → Option Block}
    (h : ∀ i, (bs' i).map Block.key = (bs i).map Block.key) (hA : Kernel.Apart w bs) :
    Kernel.Apart w bs' := by
  have get : ∀ {i a}, bs' i = some a → ∃ a', bs i = some a' ∧ a.key = a'.key := by
    intro i a hi
    have e := h i
    rw [hi] at e
    cases hb : bs i with
    | none => rw [hb] at e; cases e
    | some a' => rw [hb] at e; exact ⟨a', rfl, Option.some.inj e⟩
  refine ⟨fun i a hi => ?_, fun i j a b hij hi hj => ?_⟩
  · obtain ⟨a', ha', e⟩ := get hi
    rw [(Block.key_tests e).1]
    exact hA.1 i a' ha'
  · obtain ⟨a', ha', ea⟩ := get hi
    obtain ⟨b', hb', eb⟩ := get hj
    rw [((Block.key_tests (w := w) ea).2 b).1, ((Block.key_tests (w := w) eb).2 a').2]
    exact hA.2 i j a' b' hij ha' hb'

end MojoProof.Sem

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- The first part of `MojoProof.Sem.Kernel.admitsApart` beyond `MojoProof.Sem.Kernel.admits`
that does not hold, as text, or `none` when it holds: a global that `Grid.start` does not
allocate as shared (`Program.sharedGlobals`), a path's `alloca` (`noAlloca`), the start's fault,
or the first block, or pair of blocks, of the memory the threads leave in turn that fails the
address check (`Kernel.apartFail` below the start memory's `next`), with the check that fails: a
block's end, its size above the largest signed index, its space or window base, its bytes at the
generic address 0, an overlap one thread can access, two window bases of one space, or a window's
range over another window's or over a block of the generic or global space or its address. With
or without `fmul contract` (the flag `contract`, `Kernel.mems contract`). It tests that memory
tabulated (`Mem.compact`) by sorting (`Kernel.apartBelow`), the admission's test, and names the
failure by `Kernel.apartFail` only when that test fails. -/
def Kernel.apartWhy (contract : Bool) (prog : Program) (fn : Func) (L : Launch)
    (args : List Val) (m : Mem)
    (paths : List (List (Nat × List Cond × Summary))) (ch : Nat → Nat) (ω : Nat → Nat → Nat) :
    Option String :=
  if !prog.sharedGlobals then
    some "a global is not one of address space 3 without an initializer (Program.sharedGlobals)"
  else if !noAlloca paths then some "a path's summary has an alloca's effect (noAlloca)"
  else match Grid.start prog fn L args m ch ω with
    | .error _ => some "the start faults"
    | .ok (g, c) =>
      let bs := (Kernel.mems contract g c paths g.threads.size).compact.blocks
      if MojoProof.Sem.Kernel.apartBelow (fun a => (prog.layout.ptr a).1) g.mem.next bs then none
      else MojoProof.Sem.Kernel.apartFail (fun a => (prog.layout.ptr a).1) g.mem.next bs

/-- **The puts of an elementwise kernel keep a block's key**, for every cells, bytes, number of
threads and block: `Elem.put` changes bytes only (`Block.put`). -/
theorem Elem.put_key (cell : Nat → Nat) (bs : Nat → Option (List MemByte)) (k : Nat)
    (x : MojoProof.Sem.Block) : (Elem.put cell bs k x).key = x.key := by
  induction k with
  | zero => rfl
  | succ k ih =>
    rw [Elem.put_succ]
    cases bs k with
    | none => exact ih
    | some b => exact ih

/-- **Every memory of `Elem` keeps the check of its start**: for every widths `w`, memories `m₀`
and `m`, output block, cell width, cells, bytes and number of threads with `Elem m₀ out w' cell bs
k m` (block `out` is `m₀`'s with the threads' bytes put, every other block is `m₀`'s), `m`'s
blocks pass `Kernel.Apart` when `m₀`'s do (`Elem.put_key`, `Kernel.Apart.of_key`). So a kernel
theorem whose last memory is of `Elem` from the start's memory gives the check of the run's
blocks from the check of the start's, which `Kernel.apartBelow` decides by evaluation. -/
theorem Elem.apart {w : Nat → Nat} {m₀ m : Mem} {out w' : Nat} {cell : Nat → Nat}
    {bs : Nat → Option (List MemByte)} {k : Nat} (h : Elem m₀ out w' cell bs k m)
    (hA : MojoProof.Sem.Kernel.Apart w m₀.blocks) : MojoProof.Sem.Kernel.Apart w m.blocks := by
  refine MojoProof.Sem.Kernel.Apart.of_key (fun i => ?_) hA
  by_cases hi : i = out
  · subst hi
    rw [h.cells]
    cases m₀.blocks i with
    | none => rfl
    | some x => exact congrArg some (Elem.put_key cell bs k x)
  · rw [h.rest i hi]

end MojoProof.Sym
