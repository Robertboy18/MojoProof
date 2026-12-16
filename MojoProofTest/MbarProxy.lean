import MojoProofTest.MbarEv

/-!
# Async-proxy writes published through an mbarrier, and their racy twins

Instances of MojoProof/Sem/MbarEv.lean's proxy events, each about the one recorded run it names,
on MojoProofTest/MbarEv.lean's mbarrier `o` at offset 8 of shared buffer 1, initialized with one
expected arrival (`s₀`), with its read `rd` of shared bytes 0 to 3 by thread 1. Thread 0's
mbarrier.arrive.expect_tx of 4 bytes arrives and sets the phase's transaction count; an
async-proxy write of shared bytes 0 to 3 follows, then a complete-tx of 4 bytes, which completes
phase 0; thread 1's `mbarrier.try_wait.parity` with parity 0 observes
the flip, and thread 1 reads the bytes through the generic proxy. The race check orders an
async-proxy write before a generic-proxy read only through a proxy fence between them
(`MojoProof.Core.Ordered`).

* `bulk`: the write and the complete-tx are by job 0's writing side (`dst 0`), a bulk copy, whose
  completion brings its implicit async-to-generic proxy fence (`Ev.land 0 true`): no race
  (`bulk_not_racy`). `bulkNoWait`, without the wait: racy.
* `thr`: the write and the complete-tx (mbarrier.complete_tx) are thread 0's: no implicit fence,
  so the read races with the write although the phase orders them (`thr_racy`). `thrFence`: with
  thread 0's `fence.proxy.async` between the write and the complete-tx, no race
  (`thrFence_not_racy`).
-/

namespace MojoProofTest.MbarProxy

open MojoProof MojoProof.Core MojoProof.Sem MojoProofTest.MbarEv

/-- Job 0's async-proxy write of shared bytes 0 to 3. -/
def bw : AAccess := ⟨dst 0, 1, 0, 4, .write, .async⟩

/-- Thread 0's async-proxy write of shared bytes 0 to 3. -/
def tw : AAccess := ⟨.thread 0, 1, 0, 4, .write, .async⟩

/-- The bulk copy's run. -/
def bulk : List MLbl :=
  [.op (.thread 0) (.arriveExpectTx 4), .access bw, .op (dst 0) (.completeTx 4), .wait 1 0,
    .access rd]

/-- Its events: thread 0's release of phase 0, the write, the copy's landing (its proxy fence and
completion), the copy's release of phase 0, thread 1's acquire of it, the read. -/
theorem bulk_evs : mbarEvs o s₀ bulk = some [.arrive (.thread 0) o 0, .access bw, .land 0 true,
    .arrive (dst 0) o 0, .acquire 1 o 0, .access rd] := rfl

/-- The bulk copy's run has no race. -/
theorem bulk_not_racy : racy asig (Ev.trace [.arrive (.thread 0) o 0, .access bw, .land 0 true,
    .arrive (dst 0) o 0, .acquire 1 o 0, .access rd]) = false := by
  decide +kernel

/-- The bulk copy's run without the wait. -/
def bulkNoWait : List MLbl :=
  [.op (.thread 0) (.arriveExpectTx 4), .access bw, .op (dst 0) (.completeTx 4), .access rd]

/-- Its events. -/
theorem bulkNoWait_evs : mbarEvs o s₀ bulkNoWait = some [.arrive (.thread 0) o 0, .access bw,
    .land 0 true, .arrive (dst 0) o 0, .access rd] := rfl

/-- Without the wait the read races with the copy's write. -/
theorem bulkNoWait_racy : racy asig (Ev.trace [.arrive (.thread 0) o 0, .access bw, .land 0 true,
    .arrive (dst 0) o 0, .access rd]) = true := by
  decide +kernel

/-- Thread 0's run with no proxy fence. -/
def thr : List MLbl :=
  [.op (.thread 0) (.arriveExpectTx 4), .access tw, .op (.thread 0) (.completeTx 4), .wait 1 0,
    .access rd]

/-- Its events: the complete-tx of a thread is a release only. -/
theorem thr_evs : mbarEvs o s₀ thr = some [.arrive (.thread 0) o 0, .access tw,
    .arrive (.thread 0) o 0, .acquire 1 o 0, .access rd] := rfl

/-- The write happens before the read, at another proxy and with no fence: a race. -/
theorem thr_racy : racy asig (Ev.trace [.arrive (.thread 0) o 0, .access tw,
    .arrive (.thread 0) o 0, .acquire 1 o 0, .access rd]) = true := by
  decide +kernel

/-- Thread 0's run with its `fence.proxy.async` after the write. -/
def thrFence : List MLbl :=
  [.op (.thread 0) (.arriveExpectTx 4), .access tw, .fence 0, .op (.thread 0) (.completeTx 4),
    .wait 1 0, .access rd]

/-- Its events. -/
theorem thrFence_evs : mbarEvs o s₀ thrFence = some [.arrive (.thread 0) o 0, .access tw,
    .proxyFence 0, .arrive (.thread 0) o 0, .acquire 1 o 0, .access rd] := rfl

/-- With the fence the run has no race. -/
theorem thrFence_not_racy : racy asig (Ev.trace [.arrive (.thread 0) o 0, .access tw,
    .proxyFence 0, .arrive (.thread 0) o 0, .acquire 1 o 0, .access rd]) = false := by
  decide +kernel

end MojoProofTest.MbarProxy
