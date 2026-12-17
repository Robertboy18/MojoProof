import MojoProof.Bridge.AMD
import MojoProofTest.ElemSep
import MojoProofTest.Confluence

/-!
# The AMD bridge at `vector_addition`, on a barrier-ordered hand trace and on its mutant

* `vadd_hsa`: for every valid launch whose grid and block have side 1 in `y` and `z`, alignment
  that 4 divides, caller's memory of `Map2.Pre`, address choice and oracle, the start of
  `vector_addition` succeeds and every grid reachable from it maps (`Bridge.ofGridA`) to an
  `AMDConsistent` candidate with no HSA race (`Bridge.kernel_hsa` at `Kernels.vadd.correct`). It
  covers this one kernel at every launch and input that meet `vadd.correct`'s premises.
* `barrier_hsa`: one block of 2 threads; thread 0 writes 4 bytes, the block's barrier completes,
  thread 1 reads the same 4 bytes. The core's `racy` is false on it (by evaluation), so its AMD
  event map is `AMDConsistent` with no HSA race (`Bridge.trace_hsa`): the write reaches the read
  through the release fence, the barrier and the acquire fence. For this trace only.
* `barrier_n`: that map has 10 events (the write, per thread a release fence, an arrive, a wait and
  an acquire fence, the read), by evaluation.
* `atomics_hsa`: two threads' `atomicrmw add` of one address with no barrier: not racy (by
  evaluation), so the AMD event map has no HSA race (the two strong accesses of the same bytes
  are exempt) and no unaligned atomic (`Bridge.not_unaligned`). For this trace only.
* `mutant_racy`: the same trace without the barrier is racy (the core's `racy` is true, by
  evaluation, also under `#guard`), so `Bridge.trace_hsa` does not apply and no barrier orders
  the two accesses.
-/

namespace MojoProofTest.BridgeAMD

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Kernel
open MojoProofTest.ElemSep FloatLib.Floats.Formats.BinaryInterchange

/-- **`vector_addition`'s runs have no HSA race under the fenced AMD event map**, at every launch
and input that meet `Kernels.vadd.correct`'s premises, every address choice `ch` and the oracle
`ω` (`Bridge.kernel_hsa` at `vadd.correct`). -/
theorem vadd_hsa {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat} (ch : Nat → Nat) :
    ∃ g₀ c, Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L
        (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m ch ω = .ok (g₀, c) ∧
      ∀ g, Relation.ReflTransGen (Grid.Step L c) g₀ g →
        (Bridge.ofGridA L g).toCand.AMDConsistent ∧ ¬ (Bridge.ofGridA L g).toCand.HsaRace :=
  (Bridge.kernel_hsa (Kernels.vadd.correct hL hg hb hal hP) rfl).imp fun _ =>
    .imp fun _ h => ⟨h.1, fun g hg => (h.2 g hg).1⟩

/-- Thread 0's 4-byte write at block 1, offset 0. -/
def wB : Access := ⟨⟨0, 0⟩, ⟨1, 0⟩, 4, true, none, false⟩

/-- Thread 1's 4-byte read at block 1, offset 0. -/
def rB : Access := ⟨⟨1, 0⟩, ⟨1, 0⟩, 4, false, none, false⟩

/-- The barrier-ordered trace, newest first: thread 0's write, block 0's barrier, thread 1's
read. -/
def trB : List Event := [.access rB, .barrier 0, .access wB]

/-- The mutant of `trB` with no barrier, newest first: thread 0's write, thread 1's read. -/
def trM : List Event := [.access rB, .access wB]

/-- `trB`'s accesses are of threads of `Confluence.two`, each in its block. -/
theorem trB_fits (a : Access) (ha : Event.access a ∈ trB) :
    a.who.thread < volume Confluence.two.grid * volume Confluence.two.block ∧
      a.who.cta = a.who.thread / volume Confluence.two.block := by
  simp only [trB, List.mem_cons, List.not_mem_nil, or_false, Event.access.injEq,
    reduceCtorEq, false_or] at ha
  rcases ha with rfl | rfl <;> decide

/-- The accesses of `trB`, oldest first, are `wB` and `rB`. -/
theorem trB_acc {a : Access} (ha : Event.access a ∈ trB.reverse) : a = wB ∨ a = rB := by
  simp only [trB, List.reverse_cons, List.reverse_nil, List.nil_append, List.cons_append,
    List.mem_cons, List.not_mem_nil, or_false, Event.access.injEq, reduceCtorEq, false_or] at ha
  exact ha

/-- `trB`, oldest first, is shaped: it has no invariant access and no `atomicrmw`. -/
theorem trB_shaped : Trace.Shaped trB.reverse :=
  ⟨fun a ha hi => by rcases trB_acc ha with rfl | rfl <;> simp [wB, rB] at hi,
    fun _ a hp hat _ => by
      rcases trB_acc (List.mem_of_getElem? hp) with rfl | rfl <;> simp [wB, rB] at hat⟩

/-- The core's `racy` is false on `trB`, by evaluation: the barrier orders the write before the
read. -/
theorem trB_not_racy :
    MojoProof.Core.racy Sem.sig (trB.map (Event.toCore Confluence.two)).reverse = false := by
  decide +kernel

/-- **The barrier-ordered hand trace has no HSA race under the fenced AMD event map**: the
candidate of `Bridge.ofTraceA` at `Confluence.two`'s block size and `trB`, oldest first, is
`AMDConsistent` with no HSA race (`Bridge.trace_hsa`). For this trace only. -/
theorem barrier_hsa :
    (Bridge.ofTraceA (volume Confluence.two.block) trB.reverse).toCand.AMDConsistent ∧
      ¬ (Bridge.ofTraceA (volume Confluence.two.block) trB.reverse).toCand.HsaRace :=
  Bridge.trace_hsa trB_fits trB_shaped trB_not_racy

/-- **The fenced map of `trB` has 10 events**: the write, per thread of the block a release fence,
an arrive, a wait and an acquire fence, and the read, by evaluation. -/
theorem barrier_n : (Bridge.ofTraceA (volume Confluence.two.block) trB.reverse).n = 10 := by
  decide +kernel

/-- **The mutant with no barrier is racy**: the core's `racy` is true on `trM`, by evaluation, so
`Bridge.trace_hsa` does not apply to it. -/
theorem mutant_racy :
    MojoProof.Core.racy Sem.sig (trM.map (Event.toCore Confluence.two)).reverse = true := by
  decide +kernel

/-- Thread `t`'s `atomicrmw add` of 4 bytes at block 1, offset 0: its read half (`w = false`) or
its write half (`w = true`). -/
def ad (t : Nat) (w : Bool) : Access := ⟨⟨t, 0⟩, ⟨1, 0⟩, 4, w, some .add, false⟩

/-- Two threads' `atomicrmw add` at one address with no barrier, newest first: thread 0's read and
write halves, then thread 1's. -/
def trA : List Event :=
  [.access (ad 1 true), .access (ad 1 false), .access (ad 0 true), .access (ad 0 false)]

/-- The accesses of `trA`, oldest first, are halves of `ad 0` and `ad 1`. -/
theorem trA_acc {a : Access} (ha : Event.access a ∈ trA.reverse) :
    ∃ t w, a = ad t w ∧ (t = 0 ∨ t = 1) := by
  simp only [trA, List.reverse_cons, List.reverse_nil, List.nil_append, List.cons_append,
    List.mem_cons, List.not_mem_nil, or_false, Event.access.injEq] at ha
  rcases ha with rfl | rfl | rfl | rfl <;> exact ⟨_, _, rfl, by simp⟩

/-- `trA`, oldest first, is shaped: each `atomicrmw`'s read half is followed by its write half. -/
theorem trA_shaped : Trace.Shaped trA.reverse := by
  refine ⟨fun a ha hi => ?_, fun p a hp _ hw => ?_⟩
  · obtain ⟨t, w, rfl, -⟩ := trA_acc ha
    simp [ad] at hi
  · rcases p with _ | _ | _ | _ | p <;>
      simp [trA, ad] at hp ⊢ <;> subst hp <;> simp_all

/-- **Two commuting atomics have no HSA race and are aligned under the fenced AMD event map**: the
core's `racy` is false on `trA` (two `atomicrmw add` of one address, no barrier; by evaluation),
so the candidate of `Bridge.ofTraceA` at `Confluence.two`'s block size and `trA`, oldest first, is
`AMDConsistent` with no HSA race (`Bridge.trace_hsa`, through the exempt pair of two strong
accesses of the same bytes) and no unaligned atomic (`Bridge.not_unaligned`). For this trace
only. -/
theorem atomics_hsa :
    (Bridge.ofTraceA (volume Confluence.two.block) trA.reverse).toCand.AMDConsistent ∧
      ¬ (Bridge.ofTraceA (volume Confluence.two.block) trA.reverse).toCand.HsaRace ∧
      ¬ (Bridge.ofTraceA (volume Confluence.two.block) trA.reverse).toCand.HsaUnaligned :=
  have h := Bridge.trace_hsa (L := Confluence.two) (tr := trA)
    (fun a ha => by
      obtain ⟨t, w, rfl, ht⟩ := trA_acc (List.mem_reverse.2 ha)
      rcases ht with rfl | rfl <;> decide +revert)
    trA_shaped (by decide +kernel)
  ⟨h.1, h.2, Bridge.not_unaligned fun a ha _ => by
    obtain ⟨t, w, rfl, -⟩ := trA_acc ha
    exact ⟨by simp [ad], by simp [ad]⟩⟩

#guard MojoProof.Core.racy Sem.sig (trM.map (Event.toCore Confluence.two)).reverse
#guard !MojoProof.Core.racy Sem.sig (trB.map (Event.toCore Confluence.two)).reverse

end MojoProofTest.BridgeAMD
