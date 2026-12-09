import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.Witness
import MojoProof.Kernels.BitonicFoot
import MojoProofTest.Kernel
import MojoProofTest.SymNaive
import MojoProofTest.SymSelect

/-!
# The spec-free mode on the sweep's bitonic step and on `vector_addition`

`mojo_safe` (MojoProof/Kernels/SafeCmd.lean) with no specification and no proof line:

* the two `bitonic_global_step` kernels of tests/sweep/483e1348/ (`True`, the ascending compare
  `sgt`, and `False`, `slt`), each safe for every launch, arguments and memory of its admission
  (`bitonicT.safe`, `bitonicF.safe`), and at one launch of 2 blocks of 4 threads on 8 cells at
  the separating choice `Kernel.SepChoice` (`bitonicT.safe_at`, `bitonicF.safe_at`), by the
  footprint's route (`Kernel.footOf` accepts both kernels' paths: `bitonicT.foot`,
  `bitonicF.foot`, the families `bitonicT.fam`, `bitonicF.fam`; no `apart` or `obs`); at the
  constant choice 0 the kernels are safe too (`bitonicZero.safe_at`, `bitonicF_safe_zero`): though
  that choice's blocks fail the address check (a buffer and a `byval` copy overlap,
  `Kernel.admitsApart` false), the footprint's route proves `True` there, deciding no admission;
* `vector_addition` (`Kernels.vadd`, whose `covers` the command reuses), at the launch and
  oracle of `MojoProofTest.Kernel.kernel22` and its memory with the inputs writable (`mem0w`, so
  the command runs the admission, not the footprint's route) at the separating choice (`vaddS`);
  at `kernel22`'s choice 0 the mode's safety (`vadd_safe_zero`) is `Kernel.Safe.of_sound
  kernel22` (the cross-check, `rfl`), and the command refuses it at `mem0w` (two `byval` copies
  of thread 0 at one address);
* the twins: the bitonic step with its value buffer shorter than the count (a load out of
  bounds) and `vector_addition` with its output one cell after its first input (a data race),
  each refused with the first obligation left named, and its admission false;
* `Launch.Valid.of_valid` at a launch of `2 × 3 × 4` blocks of `8 × 4 × 2` threads, and the
  test false at a block 65 threads deep and at one of `16 × 16 × 8` threads;
* the flag `contract` (`fmul contract` in the fragment): no kernel of tests/corpus or tests/sweep
  has an `fmul contract` and no loop (the naive matmul kernels' products are in their `k` loop,
  tiled_matmul's blocks after its barrier calls are refused), so `mojo_safe … contract` is tested
  by the naive matmul kernel's two refusals at the end: without the flag its block with
  the `fmul contract` is outside the fragment, with it the checker accepts that block and stops at
  the loop, which has no clause;
* the mode by walks (`mojo_safe … walk F`) at that kernel with the flag (`naiveT`): the block
  checker accepts the table of every block's summary from after its `phi`s (`naiveT.table`), so
  the kernel is safe for every launch, arguments and memory whose threads' walks of at most 18
  blocks pass the admission (`naiveT.safe`); no launch is evaluated here
  (MojoProofTest/NaiveWalk.lean evaluates one, reusing `naiveT.table` and `naiveT.safe`).

With `mojo_kernel.share`, a block whose summary an imported definition has is that definition
(the bitonic blocks' summaries of MojoProof/Kernels/BitonicFoot.lean's `bitonicF_safe` and
`bitonicT_safe`, whose programs `bt` and `bf` name, and `MojoProof.Kernels.vadd.b3`, `naiveT`'s
entry block `MojoProofTest.SymSelect.entry`). They cover these kernels
at these launches; the `safe` theorems cover every launch, arguments and memory of the admission.
-/

namespace MojoProofTest.SweepSafe

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Kernel MojoProofTest.SymRun
open MojoProofTest.Start

/-- The program of `bitonic_global_step` (`True`), the library's `Kernels.bitonicT.prog`
(MojoProof/Kernels/BitonicFoot.lean's `mojo_import`), named here, not imported again. -/
def bt.prog : Program := Kernels.bitonicT.prog

/-- Its kernel, the library's `Kernels.bitonicT.fn_0`. -/
def bt.fn_0 : Func := Kernels.bitonicT.fn_0

/-- The program of `bitonic_global_step` (`False`), the library's `Kernels.bitonicF.prog`. -/
def bf.prog : Program := Kernels.bitonicF.prog

/-- Its kernel, the library's `Kernels.bitonicF.fn_0`. -/
def bf.fn_0 : Func := Kernels.bitonicF.fn_0

/-- A buffer struct `{ ptr, { { i64 }, { {} } } }` (the bitonic step's parameters): the pointer to
offset 0 of block `b`, and the length `n`. -/
def bufL (b n : Nat) : Val :=
  .agg [.ptr ⟨b, 0⟩, .agg [.agg [.bits 64 (BitVec.ofNat 64 n)], .agg [.agg []]]]

/-- Two global writable blocks of `w`-byte little-endian cells, at layout `l`: block 1 holds `a`
at address 16, block 2 holds `b` after it (16-byte aligned). -/
def memRW (l : Layout) (w : Nat) (a b : List Nat) : Mem :=
  let p := 1 + (w * a.length + 15) / 16
  let m₁ := (({} : Mem).alloc l 1 (w * a.length) 16 true false .all 1 1
    (a.flatMap (leBytes w))).1
  (m₁.alloc l 1 (w * b.length) 16 true false .all p p (b.flatMap (leBytes w))).1

/-- `memRW l w a b` has no pointer byte, so its pointer bytes are known (`Mem.BytesIn`), for
every layout, width and contents. -/
theorem memRW_bytesIn (l : Layout) (w : Nat) (a b : List Nat) :
    (memRW l w a b).BytesIn (memRW l w a b).Known := by
  have h0 : ({} : Mem).BytesIn (memRW l w a b).Known := fun _ _ _ _ _ h => by cases h
  have hA : ∀ (xs : List Nat) p j, MemByte.ptr p j ∈ xs.flatMap (leBytes w) →
      (memRW l w a b).Known p.block := by
    intro xs p j h
    simp [leBytes] at h
  exact Mem.alloc_bytesIn (Mem.alloc_bytesIn h0 (hA a) _ _ _ _ _ _ _ _ _ _) (hA b)
    _ _ _ _ _ _ _ _ _ _

/-- `memRW l w a b` has no block from its `next` on (`Mem.alloc_freeAbove`), for every layout,
width and contents. -/
theorem memRW_free (l : Layout) (w : Nat) (a b : List Nat) : (memRW l w a b).FreeAbove :=
  Mem.alloc_freeAbove (Mem.alloc_freeAbove Mem.empty_freeAbove _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _

/-- The bitonic step's arguments: the indices in block 1 and the values in block 2, of length
`len`, the count `n`, the partner distance `j` and the run length `k`. -/
def argsB (len n j k : Nat) : List Val :=
  [bufL 1 len, bufL 2 len, .bits 32 (BitVec.ofNat 32 n), .bits 32 (BitVec.ofNat 32 j),
    .bits 32 (BitVec.ofNat 32 k)]

/-- The indices 0 to 7 and eight values. -/
def memB : Mem := memRW bt.prog.layout 8 (List.range 8) [5, 3, 8, 1, 9, 2, 7, 4]

set_option mojo_kernel.share true in
mojo_safe bitonicT := bt.prog bt.fn_0
  at (launch2 2 1 4 1) (argsB 8 8 1 2) memB Kernel.SepChoice ω₀ (memRW_bytesIn _ _ _ _)
    (memRW_free _ _ _ _)

set_option mojo_kernel.share true in
mojo_safe bitonicF := bf.prog bf.fn_0
  at (launch2 2 1 4 1) (argsB 8 8 1 2) memB Kernel.SepChoice ω₀ (memRW_bytesIn _ _ _ _)
    (memRW_free _ _ _ _)

-- At the constant choice 0 the value buffer (block 1, 64 bytes at 16) and thread 0's copy of its
-- first argument (block 5, 16 bytes at 8) share bytes 16 to 23, so the address check fails (the
-- test below); the footprint's route decides no admission and proves the kernel safe there
-- (`bitonicZero.safe_at`, `bitonicZero.fam`; its footprint `bitonicT.foot`'s).
set_option mojo_kernel.share true in
mojo_safe bitonicZero := bt.prog bt.fn_0
  at (launch2 2 1 4 1) (argsB 8 8 1 2) memB ch₀ ω₀ (memRW_bytesIn _ _ _ _) (memRW_free _ _ _ _)

/-- **`bitonic_global_step` (`True`) is safe at the constant choice 0**, by the family
`Kernels.bitonicT_safe` (every admission) at this launch, arguments and memory, its caller's side
by `Kernel.Foot.pre?_sound`: the statement of `bitonicZero.safe_at`. -/
example : Kernel.Safe bt.prog bt.fn_0 (launch2 2 1 4 1) (argsB 8 8 1 2) memB
    (fun ch' ω' => ch' = ch₀ ∧ ω' = ω₀) (fun m => some m.blocks) :=
  Kernels.bitonicT_safe (by decide +kernel)
    (Kernel.Foot.pre?_sound (memRW_free _ _ _ _) (by decide +kernel))

unseal Array.anyM.loop in
/-- The same statement by the admission route (`bitonicT.safe` at `bitonicT.safe_at`'s launch,
arguments and memory, the admission at `ch₀` and `ω₀` by `decide +kernel`): a test of the admission
at one launch at a choice whose addresses fail the address check. -/
example : Kernel.Safe bt.prog bt.fn_0 (launch2 2 1 4 1) (argsB 8 8 1 2) memB
    (fun ch' ω' => ch' = ch₀ ∧ ω' = ω₀) (fun m => some m.blocks) :=
  Kernel.Safe.narrow (bitonicT.safe _ _ _ (memRW_bytesIn _ _ _ _))
    (fun _ _ ⟨h1, h2⟩ => by subst h1 h2; decide +kernel)

/-- **`bitonic_global_step` (`False`) is safe at the constant choice 0**, by the family
`Kernels.bitonicF_safe` (every admission) at `bitonicF.safe_at`'s launch, arguments and memory,
its caller's side by `Kernel.Foot.pre?_sound`: one launch at a choice whose addresses fail the
address check. -/
theorem bitonicF_safe_zero : Kernel.Safe bf.prog bf.fn_0 (launch2 2 1 4 1) (argsB 8 8 1 2) memB
    (fun ch' ω' => ch' = ch₀ ∧ ω' = ω₀) (fun m => some m.blocks) :=
  Kernels.bitonicF_safe (by decide +kernel)
    (Kernel.Foot.pre?_sound (memRW_free _ _ _ _) (by decide +kernel))

unseal Array.anyM.loop in
/-- `bitonicF_safe_zero`'s statement by the admission route (`bitonicF.safe`, the admission at
`ch₀` and `ω₀` by `decide +kernel`): a test of the admission at this launch. -/
example : Kernel.Safe bf.prog bf.fn_0 (launch2 2 1 4 1) (argsB 8 8 1 2) memB
    (fun ch' ω' => ch' = ch₀ ∧ ω' = ω₀) (fun m => some m.blocks) :=
  Kernel.Safe.narrow (bitonicF.safe _ _ _ (memRW_bytesIn _ _ _ _))
    (fun _ _ ⟨h1, h2⟩ => by subst h1 h2; decide +kernel)

/-- **A witness at the constant choice 0** of `bitonic_global_step` (`True`): the launch is
valid, and some complete run at `ch₀` and `ω₀` is observed (`Kernel.Sound.exists_obs` at
`bitonicZero.safe_at`); its blocks fail the address check (the test below). -/
theorem bitonicT_obs_zero : Launch.Valid (launch2 2 1 4 1) ∧ ∃ y, Kernel.Obs bt.prog bt.fn_0
    (launch2 2 1 4 1) (argsB 8 8 1 2) memB (fun m => some m.blocks) ch₀ ω₀ y ∧ True :=
  ⟨Launch.Valid.of_valid (by decide), Kernel.Sound.exists_obs bitonicZero.safe_at ⟨rfl, rfl⟩⟩

/-- **A witness at the constant choice 0** of `bitonic_global_step` (`False`): the launch is
valid, and some complete run at `ch₀` and `ω₀` is observed (`Kernel.Sound.exists_obs` at
`bitonicF_safe_zero`); its blocks fail the address check (as `bitonicT`'s, the test below). -/
theorem bitonicF_obs_zero : Launch.Valid (launch2 2 1 4 1) ∧ ∃ y, Kernel.Obs bf.prog bf.fn_0
    (launch2 2 1 4 1) (argsB 8 8 1 2) memB (fun m => some m.blocks) ch₀ ω₀ y ∧ True :=
  ⟨Launch.Valid.of_valid (by decide), Kernel.Sound.exists_obs bitonicF_safe_zero ⟨rfl, rfl⟩⟩

unseal Array.anyM.loop in
-- The test at the constant choice 0 is false.
example : Kernel.admitsApart false bt.prog bt.fn_0 (launch2 2 1 4 1) (argsB 8 8 1 2) memB
    Kernels.bitonicT_safe.paths ch₀ ω₀ = false := by
  decide +kernel

unseal Array.anyM.loop in
/-- At `bitonicZero.safe_at`'s launch, arguments, memory, choice and oracle, `Kernel.firstFail`
names no obligation (a test of one launch). -/
theorem bitonicT_firstFail :
    Kernel.firstFail false bt.prog bt.fn_0 (launch2 2 1 4 1) (argsB 8 8 1 2) memB
      Kernels.bitonicT_safe.paths ch₀ ω₀ = none := by
  decide +kernel

/-- The twin's memory: eight indices, but four values. -/
def memShort : Mem := memRW bt.prog.layout 8 (List.range 8) [5, 3, 8, 1]

-- At partner distance 4, thread 0 loads value 4, past the four values.
example : ¬ Kernel.Admits false bt.prog bt.fn_0 (launch2 2 1 4 1) (argsB 8 8 4 8) memShort
    Kernels.bitonicT_safe.paths ch₀ ω₀ := by
  decide +kernel

/--
error: mojo_safe: the admission does not hold at (launch2 2 1 4 1): thread 0: block %34:
obligation 0 of 7 (a branch condition evaluates to a word) does not hold: undefined behavior:
access out of bounds (bt.fn_0)
-/
#guard_msgs (whitespace := lax) in
mojo_safe bitonicShort := bt.prog bt.fn_0
  at (launch2 2 1 4 1) (argsB 8 8 4 8) memShort ch₀ ω₀ (memRW_bytesIn _ _ _ _)
    (memRW_free _ _ _ _)

/-- `mem0` has no block from its `next` on (`Mem.alloc_freeAbove`). -/
theorem mem0_free : mem0.FreeAbove :=
  Mem.alloc_freeAbove (Mem.alloc_freeAbove (Mem.alloc_freeAbove Mem.empty_freeAbove
    _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _

/-- `mem0`'s blocks with the inputs writable (`Witness.mem`: the inputs' words at addresses 16
and 32, the output's four words, zero, at 48): the command's footprint route asks a buffer the
kernel only reads to be a read-only block (`Mem.Buffer`), so at this memory the command runs the
admission and adds `n.apart` and `n.obs` (`mem0` itself is on the route,
MojoProofTest/SafeRoute.lean). -/
def mem0w : Mem :=
  Witness.mem Kernels.vadd.prog.layout [(4, inA), (4, inB), (4, List.replicate 4 0)]

mojo_safe vaddS := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 2 1 2 1) args3 mem0w Kernel.SepChoice ω₀ (Witness.mem_bytesIn _ _)
    (Witness.mem_free _ _)

unseal Array.anyM.loop in
/-- **`vector_addition` is safe at `kernel22`'s choice 0** in the spec-free mode
(`Kernel.safe_of_admits` at `Kernels.vadd.covers`, the admission at `ch₀` and `ω₀` by
`decide +kernel`): a test of one launch at a choice whose addresses fail the address check. -/
theorem vadd_safe_zero : Kernel.Safe Kernels.vadd.prog Kernels.vadd.fn_0 (launch2 2 1 2 1) args3
    mem0 (fun ch' ω' => ch' = ch₀ ∧ ω' = ω₀) (fun m => some m.blocks) :=
  Kernel.Safe.narrow (Kernel.safe_of_admits Kernels.vadd.covers _ _ _ mem0_bytesIn)
    (fun _ _ ⟨h1, h2⟩ => by subst h1 h2; decide +kernel)

-- The cross-check: at `kernel22`'s launch, arguments, memory, choice and oracle, the mode's
-- theorem is the spec-free weakening of the kernel theorem.
example : vadd_safe_zero = Kernel.Safe.of_sound kernel22 := rfl

/--
error: mojo_safe: the addresses at the choice ch₀ fail the address check at (launch2 2 1 2 1):
block 6 (space 0, thread 0's, 8 bytes at 8, generic 8) and block 7 (space 0, thread 0's, 8 bytes
at 8, generic 8) overlap, and one thread can access both (Kernels.vadd.fn_0)
-/
#guard_msgs (whitespace := lax) in
mojo_safe vaddZero := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 2 1 2 1) args3 mem0w ch₀ ω₀ (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)

/-- `vector_addition`'s arguments with the output one cell (4 bytes) after the first input's
start, in block 1, and the count 3. -/
def argsRace : List Val :=
  [buf 1, buf 2, .agg [.ptr ⟨1, 4⟩, .agg [.agg [.agg []], .agg [.agg []]]],
    .bits 32 (BitVec.ofNat 32 3)]

/-- The race twin's memory: the two inputs of `mem0`, both writable. -/
def memRace : Mem := memRW Kernels.vadd.prog.layout 4 inA inB

-- Thread 0 stores cell 1 of block 1, which thread 1 loads.
example : ¬ Kernel.Admits false Kernels.vadd.prog Kernels.vadd.fn_0 (launch2 2 1 2 1) argsRace
    memRace Kernels.vadd.paths ch₀ ω₀ := by
  decide +kernel

/--
error: mojo_safe: the admission does not hold at (launch2 2 1 2 1): race freedom: the trace of
the threads, run in turn, has a data race (MojoProof.Core.racy) (Kernels.vadd.fn_0)
-/
#guard_msgs (whitespace := lax) in
mojo_safe vaddRace := Kernels.vadd.prog Kernels.vadd.fn_0
  at (launch2 2 1 2 1) argsRace memRace ch₀ ω₀ (memRW_bytesIn _ _ _ _) (memRW_free _ _ _ _)

/-- A launch of `2 × 3 × 4` blocks of `8 × 4 × 2` threads (64 a block). -/
def launch3 : Launch where
  grid := fun | .x => 2 | .y => 3 | .z => 4
  block := fun | .x => 8 | .y => 4 | .z => 2

-- Every closed launch's validity by evaluation, here one with a third side.
example : launch3.Valid := Launch.Valid.of_valid (by decide)

-- A block 65 threads deep (PTX's `%ntid.z` is at most 64) fails the test, and is not valid.
example : ({ launch3 with block := fun | .x => 1 | .y => 1 | .z => 65 } : Launch).valid = false :=
  by decide
example : ¬ ({ launch3 with block := fun | .x => 1 | .y => 1 | .z => 65 } : Launch).Valid :=
  fun h => absurd (h.block_le .z) (by decide)

-- A block of `16 × 16 × 8` threads has every side within its maximum but 2048 threads.
example : ({ launch3 with block := fun | .x => 16 | .y => 16 | .z => 8 } : Launch).valid = false :=
  by decide
example : ¬ ({ launch3 with block := fun | .x => 16 | .y => 16 | .z => 8 } : Launch).Valid :=
  fun h => absurd h.threads (by decide)

/--
error: mojo_safe: mojo_kernel reads p0 := a0, p1 := a1, p2 := a2 scalars p3 := a3, p4 := a4,
p5 := a5: mojo_kernel: block %52 (block 6 of SymPhi.naive.fn_0 ) is outside the checker's
fragment (SymPhi.naive.fn_0)
-/
#guard_msgs (whitespace := lax) in
mojo_safe naiveOff := SymPhi.naive.prog SymPhi.naive.fn_0

/--
error: mojo_safe: mojo_kernel reads p0 := a0, p1 := a1, p2 := a2 scalars p3 := a3, p4 := a4,
p5 := a5 contract: mojo_kernel: loop at block %46 (block 3 of SymPhi.naive.fn_0 ) with no loop
clause; give its precondition, invariant, trip count and postcondition by loop 3 := pre inv
trips post (SymPhi.naive.fn_0)
-/
#guard_msgs (whitespace := lax) in
set_option mojo_kernel.share true in
mojo_safe naiveOn := SymPhi.naive.prog SymPhi.naive.fn_0 contract

-- The mode by walks at the naive matmul kernel, with the flag: the table and the safety at every
-- launch whose walks of at most 18 blocks pass the admission.
set_option mojo_kernel.share true in
mojo_safe naiveT := SymPhi.naive.prog SymPhi.naive.fn_0 contract walk 18

end MojoProofTest.SweepSafe
