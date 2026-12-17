module

public import GPUCore.PTXAsync
public import GPUCoreTest.PTX95

/-!
# The async proxy over interleavings (B8400)

Tests of GPUCore/PTXAsync.lean.

* `bulk`: thread 0 issues a bulk copy (job 0, tracked by the mbarrier 3), the copy writes the
  bytes 0-3 through the async proxy and signals its complete-tx on the mbarrier 3, and thread 1 of
  the CTA waits at the mbarrier 3 and reads the bytes. It satisfies the async clauses
  (`bulk_clauses`, by `decide`), and its generic image has the complete-tx as an arrive at the
  barrier 3 (`bulk_label`).
* Its mutants, each refused by one clause (by `decide`): the complete-tx before the write
  (`txEarly`, `AInterleaving.TxLast`), the complete-tx on another mbarrier (`txOther`,
  `AInterleaving.TxMbar`), the write through the generic proxy (`accGeneric`,
  `AInterleaving.AccAsync`), the write with no issue (`noIssue`, `AInterleaving.Issued`) and the
  write of another thread (`accOther`, `AInterleaving.TxThread`).
* The PTX95 candidate as a corollary at `Tests.PTX95.rmw2` (two read-modify-writes): `ofTrace rmw2`
  is `Allowed` at the options `low` and `text`, by `AInterleaving.allowed_ofTrace` and by
  `AInterleaving.tsc`.
-/

public section

namespace GPUCore.Tests.PTXAsync

open PTX GPUCore.Tests.PTX95

/-- The label of a weak CTA-scope event of the kind `k` of the thread `t` of the CTA 0 (cluster 0,
GPU 0), naming the proxy `p`, on the bytes 0-3 of device memory, at the barrier 3 in phase 0. -/
@[expose] def lb (k : Kind) (t : ℕ) (p : Option Proxy := none) : Label :=
  { kind := k, sem := .weak, scope := .cta, thread := t, cta := 0, cluster := 0, gpu := 0,
    proxy := p, addr := 0, size := 4, bar := 3, phase := 0, mem := .device }

/-- An async interleaving of the events `es`, with no dependencies. -/
@[expose] def mk (es : List AEv) : AInterleaving := ⟨es.length, fun i => es[i], fun _ _ => False,
  fun _ _ => False⟩

/-- The bulk copy: issue, async write, complete-tx on the mbarrier 3, then thread 1's wait and
read. -/
@[expose] def bulkEvs (mb : ℕ := 3) (p : Option Proxy := some .async) (t : ℕ := 0) : List AEv :=
  [.issue 0 3 (lb .fence 0), .acc 0 (lb .write t p), .completeTx 0 mb 4 (lb .barArrive 0),
    .gen (lb .barWait 1), .gen (lb .read 1)]

/-- The bulk copy of the module docstring. -/
@[expose] def bulk : AInterleaving := mk (bulkEvs)

/-- `bulk` satisfies the async clauses. -/
theorem bulk_clauses : bulk.Clauses := by decide

/-- The complete-tx of `bulk` is an arrive at the barrier 3 of its generic image. -/
theorem bulk_label : (bulk.toTrace.lab ⟨2, by decide⟩).kind = .barArrive ∧
    (bulk.toTrace.lab ⟨2, by decide⟩).bar = 3 := ⟨rfl, rfl⟩

/-- The complete-tx before the write. -/
@[expose] def txEarly : AInterleaving :=
  mk [.issue 0 3 (lb .fence 0), .completeTx 0 3 4 (lb .barArrive 0),
    .acc 0 (lb .write 0 (some .async))]

/-- `txEarly` fails `AInterleaving.TxLast`. -/
theorem txEarly_not : ¬ txEarly.TxLast := by decide

/-- The complete-tx on the mbarrier 4. -/
@[expose] def txOther : AInterleaving := mk (bulkEvs (mb := 4))

/-- `txOther` fails `AInterleaving.TxMbar`. -/
theorem txOther_not : ¬ txOther.TxMbar := by decide

/-- The write through the generic proxy. -/
@[expose] def accGeneric : AInterleaving := mk (bulkEvs (p := some .generic))

/-- `accGeneric` fails `AInterleaving.AccAsync`. -/
theorem accGeneric_not : ¬ accGeneric.AccAsync := by decide

/-- The write with no issue. -/
@[expose] def noIssue : AInterleaving := mk ((bulkEvs).drop 1)

/-- `noIssue` fails `AInterleaving.Issued`. -/
theorem noIssue_not : ¬ noIssue.Issued := by decide

/-- The write of thread 1. -/
@[expose] def accOther : AInterleaving := mk (bulkEvs (t := 1))

/-- `accOther` fails `AInterleaving.TxThread`. -/
theorem accOther_not : ¬ accOther.TxThread := by decide

example : (AInterleaving.ofTrace rmw2).Allowed low :=
  (AInterleaving.allowed_ofTrace low rmw2).2 (tsc_ptx95 low rmw2_valid (rmw2_raceFree _ _))

example : (AInterleaving.ofTrace rmw2).Allowed text :=
  AInterleaving.tsc _ text ((AInterleaving.ofTrace rmw2).clauses_of_gen fun _ => ⟨_, rfl⟩)
    rmw2_valid (rmw2_raceFree _ _)

end GPUCore.Tests.PTXAsync
