import MojoProof.Sem.Event
import MojoProof.Sem.Visible
import MojoProof.Sem.SigDef

/-!
# The async-aware memory model on small programs

Instances of the model of MojoProof/Sem/Event.lean and MojoProof/Sem/Visible.lean, each about the
one trace it names (no other program):

* `tma`: thread 0 stores a byte of global buffer 1, fences the proxies (`fence.proxy.async`) and
  issues a bulk copy (job 0, `cp.async.bulk`/TMA) of it to shared buffer 2 that completes on the
  mbarrier at byte 0 of shared buffer 3 (complete-tx, phase 0); thread 1's mbarrier.try_wait
  returns True for phase 0 and it loads the byte. `tma_reads`: at every initial memory and
  written bytes in which the copy writes the byte it read, every consistent execution has thread 1
  read thread 0's byte.
* `tmaNoWait`, its twin without the mbarrier.try_wait: racy, and the load may return every byte
  (`tmaNoWait_open`).
* `tmaNoFence`, its twin without the proxy fence: racy (the generic store and the async-proxy
  read of the copy are unordered).
* `tmaPrior`: thread 0 also stores a byte of buffer 4 before the issue, which thread 1 loads after
  the mbarrier.try_wait: racy, since the copy's complete-tx carries no earlier access of the issuing
  thread (PTX ISA 9.5, section 8.9.1.1).
* `cpWait`: the same through a non-bulk `cp.async` (generic proxy), cp.async.wait_all in thread
  0 and a `__syncthreads` of threads 0 and 1; `cpWait_reads` as `tma_reads`. Its twin `cpNoWait`
  without the wait is racy and leaves the load open (`cpNoWait_open`): the barrier alone does not
  publish the copy.
* `twoAdds`, at the grid's machine `sig`: two unordered `atomicrmw add` of one byte, which the
  grid's race check exempts. The check passes it, and the model leaves the second update's read
  open (`twoAdds_open`): the premise on exempt pairs of `Grid.consistent_sc` and
  `Synced.of_not_racy` is needed.
-/

namespace MojoProofTest.MemModel

open MojoProof MojoProof.Core MojoProof.Sem MojoProof.LLVM

/-- A one-byte access at offset 0 of buffer `b`, of kind `k`, through proxy `p`, by agent `w`. -/
def acc (w : AAgent) (b : Nat) (k : Kind RmwOp) (p : Sem.Proxy) : Ev :=
  .access ⟨w, b, 0, 1, k, p⟩

/-- The mbarrier at byte 0 of shared buffer 3. -/
def mb : SyncObj := .mbar 3 0

/-- The TMA program's events, with or without the proxy fence and the `try_wait`. -/
def tmaEvs (fence wait : Bool) : List Ev :=
  [acc (.thread 0) 1 .write .generic] ++ (if fence then [.proxyFence 0] else []) ++
  [.issue 0 0, acc (src 0) 1 .read .async, acc (dst 0) 2 .write .async, .land 0 true,
    .arrive (dst 0) mb 0] ++ (if wait then [.acquire 1 mb 0] else []) ++
  [acc (.thread 1) 2 .read .generic]

/-- The TMA program's core trace: the store at 0, the copy's read at 4 and write at 5, thread 1's
load at 10. -/
def tma : List asig.Event := Ev.trace (tmaEvs true true)

/-- The TMA program without the `try_wait`: thread 1's load is at 9. -/
def tmaNoWait : List asig.Event := Ev.trace (tmaEvs true false)

/-- The TMA program without the proxy fence. -/
def tmaNoFence : List asig.Event := Ev.trace (tmaEvs false true)

/-- The TMA program is race free and synced. -/
theorem tma_synced : Synced asig tma :=
  Synced.of_not_racy
    (fun h => by simp [← racy_iff, show racy asig tma = false by decide +kernel] at h)
    fun _ _ _ _ _ _ => rfl

/-- **Thread 1 reads the copied byte** (this trace only): at every initial bytes `m₀` and written
bytes `wr` at which thread 0 stores `x` and the copy writes the byte it read, every consistent
assignment of the bytes read has thread 1's load return `x`. -/
theorem tma_reads {m₀ : asig.Loc → asig.Byte} {wr rd : Nat → asig.Loc → asig.Byte} {x : MemByte}
    (hx : wr 0 (1, 0) = x) (hc : wr 5 (2, 0) = rd 4 (1, 0)) (h : Consistent asig tma m₀ wr rd) :
    rd 10 (2, 0) = x := by
  have hs := h.sc tma_synced
  have h10 : scVal asig tma m₀ wr 10 (2, 0) = wr 5 (2, 0) := by
    simp only [scVal, show lastW asig tma (2, 0) 10 = some 5 by decide +kernel]
  have h4 : scVal asig tma m₀ wr 4 (1, 0) = wr 0 (1, 0) := by
    simp only [scVal, show lastW asig tma (1, 0) 4 = some 0 by decide +kernel]
  rw [hs 10 (2, 0) (by decide +kernel), h10, hc, hs 4 (1, 0) (by decide +kernel), h4, hx]

/-- Without the `try_wait`, the trace is racy. -/
theorem tmaNoWait_racy : racy asig tmaNoWait = true := by decide +kernel

/-- **Without the `try_wait` the load is open** (this trace only): at every initial and written
bytes, for every byte `y` some consistent assignment has thread 1's load return `y`. -/
theorem tmaNoWait_open (m₀ : asig.Loc → asig.Byte) (wr : Nat → asig.Loc → asig.Byte)
    (y : MemByte) : ∃ rd, Consistent asig tmaNoWait m₀ wr rd ∧ rd 9 (2, 0) = y := by
  obtain ⟨rd, h, hy, -⟩ := exists_consistent_of_race (S := asig) (tr := tmaNoWait) (m₀ := m₀)
    (wr := wr) (i := 5) (j := 9) (ℓ := (2, 0)) (by decide) (by decide +kernel)
    (fun h => absurd (vis_iff.2 h) (by decide +kernel)) (fun h => absurd h.lt (by decide)) y
  exact ⟨rd, h, hy⟩

/-- Without the proxy fence, the trace is racy. -/
theorem tmaNoFence_racy : racy asig tmaNoFence = true := by decide +kernel

/-- The TMA program with a second store of thread 0, to buffer 4 before the issue, that thread 1
loads after its `try_wait`. -/
def tmaPrior : List asig.Event :=
  Ev.trace (acc (.thread 0) 4 .write .generic :: tmaEvs true true ++
    [acc (.thread 1) 4 .read .generic])

/-- The completion does not carry the issuing thread's earlier store: the trace is racy. -/
theorem tmaPrior_racy : racy asig tmaPrior = true := by decide +kernel

/-- The `cp.async` program's events, with or without the `cp.async.wait_all`. -/
def cpEvs (wait : Bool) : List Ev :=
  [acc (.thread 0) 1 .write .generic, .issue 0 0, acc (src 0) 1 .read .generic,
    acc (dst 0) 2 .write .generic, .land 0 false] ++ (if wait then [.waitJobs 0 [0]] else []) ++
  [.bar (.bar 0) [0, 1], acc (.thread 1) 2 .read .generic]

/-- The `cp.async` program's core trace: the store at 0, the copy's read at 2 and write at 3,
thread 1's load at 7. -/
def cpWait : List asig.Event := Ev.trace (cpEvs true)

/-- The `cp.async` program without the wait: thread 1's load is at 6. -/
def cpNoWait : List asig.Event := Ev.trace (cpEvs false)

/-- **Thread 1 reads the copied byte** after `cp.async.wait_all` and a barrier (this trace only),
as `tma_reads`. -/
theorem cpWait_reads {m₀ : asig.Loc → asig.Byte} {wr rd : Nat → asig.Loc → asig.Byte}
    {x : MemByte} (hx : wr 0 (1, 0) = x) (hc : wr 3 (2, 0) = rd 2 (1, 0))
    (h : Consistent asig cpWait m₀ wr rd) : rd 7 (2, 0) = x := by
  have hs := h.sc (Synced.of_not_racy
    (fun h => by simp [← racy_iff, show racy asig cpWait = false by decide +kernel] at h)
    fun _ _ _ _ _ _ => rfl)
  have h7 : scVal asig cpWait m₀ wr 7 (2, 0) = wr 3 (2, 0) := by
    simp only [scVal, show lastW asig cpWait (2, 0) 7 = some 3 by decide +kernel]
  have h2 : scVal asig cpWait m₀ wr 2 (1, 0) = wr 0 (1, 0) := by
    simp only [scVal, show lastW asig cpWait (1, 0) 2 = some 0 by decide +kernel]
  rw [hs 7 (2, 0) (by decide +kernel), h7, hc, hs 2 (1, 0) (by decide +kernel), h2, hx]

/-- **Without the wait the load is open** (this trace only), though a barrier orders the two
threads: for every byte `y` some consistent assignment has thread 1's load return `y`. -/
theorem cpNoWait_open (m₀ : asig.Loc → asig.Byte) (wr : Nat → asig.Loc → asig.Byte)
    (y : MemByte) : ∃ rd, Consistent asig cpNoWait m₀ wr rd ∧ rd 6 (2, 0) = y := by
  obtain ⟨rd, h, hy, -⟩ := exists_consistent_of_race (S := asig) (tr := cpNoWait) (m₀ := m₀)
    (wr := wr) (i := 3) (j := 6) (ℓ := (2, 0)) (by decide) (by decide +kernel)
    (fun h => absurd (vis_iff.2 h) (by decide +kernel)) (fun h => absurd h.lt (by decide)) y
  exact ⟨rd, h, hy⟩

/-- Two unordered `atomicrmw add` of byte 0 of buffer 1 by threads 0 and 1, at the grid's
machine. -/
def twoAdds : List sig.Event :=
  [.access ⟨.thread 0, 1, 0, 1, .rmw .add, ()⟩, .access ⟨.thread 1, 1, 0, 1, .rmw .add, ()⟩]

/-- The grid's race check passes the two updates (they are exempt). -/
theorem twoAdds_not_racy : racy sig twoAdds = false := by decide +kernel

/-- **An exempt pair leaves the read open** (this trace only): for every byte `y` some
consistent assignment has the second update read `y`. -/
theorem twoAdds_open (m₀ : sig.Loc → sig.Byte) (wr : Nat → sig.Loc → sig.Byte) (y : MemByte) :
    ∃ rd, Consistent sig twoAdds m₀ wr rd ∧ rd 1 (1, 0) = y := by
  obtain ⟨rd, h, hy, -⟩ := exists_consistent_of_race (S := sig) (tr := twoAdds) (m₀ := m₀)
    (wr := wr) (i := 0) (j := 1) (ℓ := (1, 0)) (by decide) (by decide +kernel)
    (fun h => absurd (vis_iff.2 h) (by decide +kernel)) (fun h => absurd h.lt (by decide)) y
  exact ⟨rd, h, hy⟩

end MojoProofTest.MemModel
