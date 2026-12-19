import MojoProof.Bridge.JobFix
import MojoProofTest.BridgeBulk

/-!
# The per-job pseudo-thread reading at two copies in flight (B8581)

Tests of MojoProof/Bridge/AsyncJob.lean at `MojoProofTest.BridgeBulk.bulk2` (the bulk copy kernel
with two copies of 16 bytes to one shared array in flight at once, one wait after both), at its
logged final state, with the pseudo-thread map `pt j = 1000 + j` (injective, and off thread 0,
the kernel's one thread):

* `jobCheck`: the async interleaving `t` meets the async clauses; its relabelling `atJob pt t`
  meets the per-job clauses (`ClausesJ pt`, as `Bridge.clausesJ_atJob` proves of every
  interleaving with the clauses) but not the existing ones (`TxThread` fails: the converse of
  `clausesJ_atJob` does not hold); in `t`'s generic image the two landings' async writes are in
  program order (one thread), in the relabelled one they are not; and each pair in the relabelled
  program order is in `t`'s (`Bridge.po_atJob`).
* `jobPtCheck`: the same at the pseudo-threads `Bridge.jobPt t` (`threadBound t = 1`, past thread
  0): the per-job clauses hold, the existing ones fail, and no two async writes of two jobs are
  in the relabelled program order (`Bridge.po_atJobPt`).
* `raceCheck`: the per-job race check (`Bridge.WWOrd` of `atJob (jobPt t) t`) at the bulk copy
  kernel (`AsyncGrid.bulkK 16 16`, one copy: it passes, a concrete instance of the premise of
  `Sem.Kernel.ABulkOrdJ` at one state), at `bulk2` and at `bulkR` (the mbarrier object re-armed,
  a second copy of the same destination after the wait on phase 0). At `bulkR` the existing check
  passes (`BridgeBulk.bulkRCheck`) and the per-job one fails: `Bridge.JobRace` holds (the second
  landing's write is its job's first write, every event of its job is weak), so by
  `Bridge.not_wwFree_of_jobRace` the per-job image is not `Bridge.WWFree` at any option. Nothing
  in the per-job candidate orders a job after the wait its thread passed before issuing it.
* `fixCheck`: the per-job clauses and the race check of the fixed per-job image (`Bridge.WWOrdT`
  of `Bridge.fixJ t`, MojoProof/Bridge/JobFix.lean: the issue's arrive synchronizes with a wait of
  the job's pseudo-thread before its events) at the same three kernels: the clauses hold at all
  three, the one copy and `bulkR` pass the check (at `bulkR` the second landing is reached from
  the first through the first's complete-tx, the issuing thread's wait, the second issue's arrive
  and the second job's wait), and `bulk2` fails it (two copies of one destination in flight:
  nothing orders them). So the fixed per-job check
  holds at `bulkR`'s final state, a concrete instance of the premise of `Sem.Kernel.ABulkOrdF`
  at one state. `Bridge.IssueFence` holds at all three (each issue is a weak fence), so there the
  old check's pass at the one copy carries over (`Bridge.ordT_of_ordJ`).
* `g2sCheck`: a compiled kernel, tests/foot/bulk_g2s.nvptx.ll (tools/mojoc.sh at sm_100a), as
  compiled, with no edit: the call check accepts LLVM's promises on `llvm.nvvm.elect.sync` (B8821)
  and on the bulk copy's declaration (B7881, MojoProof/Sem/BulkStep.lean), and its one-thread
  final state passes every check above, the fixed per-job check included: the premise of
  `Sem.Kernel.ABulkOrdF` at one state of a compiled kernel, not at every state.
* `transferCheck`: a hand-built async interleaving, two copies of one destination in flight with
  the issuing thread's wait on the first copy's mbarrier between the two landings: it meets the
  async clauses, `Bridge.IssueFence` and `Bridge.WWOrd`, and its fixed image fails `Bridge.WWOrdT`,
  so `WWOrd` of `t` alone does not give the fixed check (B8822). This is one interleaving, not
  shown to be reachable at a kernel.

Six examples, decided by evaluation.
-/

namespace MojoProofTest.BridgeJob

open MojoProof MojoProof.Sem MojoProof.Bridge MojoProofTest.BridgeBulk

/-- The pseudo-thread of job `j`: thread `1000 + j`. -/
def pt (j : Nat) : Nat := 1000 + j

/-- The pairs `a < b` of async writes of two distinct jobs in `t` that `t`'s generic image orders
in program order (`Interleaving.toCand`'s `po`: trace order within one `Label.SameThread`). -/
def poJobPairs (t : GPUCore.PTX.AInterleaving) : Nat :=
  let ws := (List.finRange t.n).filter fun i =>
    (t.ev i).acc?.isSome && (t.toTrace.lab i).kind == .write
  (ws.flatMap fun a => ws.filter fun b =>
    decide (a < b) && (t.ev a).acc? != (t.ev b).acc? &&
      decide ((t.toTrace.lab a).SameThread (t.toTrace.lab b))).length

/-- Each pair in `u`'s program order is in `t`'s, for `u` and `t` of `n` events each. -/
def poInside (t : GPUCore.PTX.AInterleaving) : Bool :=
  let u := atJob pt t
  (List.finRange t.n).all fun a => (List.finRange t.n).all fun b =>
    !(decide (a < b) && decide ((u.toTrace.lab a).SameThread (u.toTrace.lab b))) ||
      decide ((t.toTrace.lab a).SameThread (t.toTrace.lab b))

/-- At `bulk2`'s final state: the async clauses of `t`, the per-job clauses and the existing ones
of `atJob pt t`, the program-ordered pairs of async writes of two jobs in `t` and in
`atJob pt t`, and the inclusion of the program orders. -/
def jobCheck : Bool × Bool × Bool × Nat × Nat × Bool :=
  match final bulk2 with
  | some (L, x) =>
    let t := ofBulk L x
    (decide t.Clauses, decide (ClausesJ pt (atJob pt t)), decide (atJob pt t).Clauses,
      poJobPairs t, poJobPairs (atJob pt t), poInside t)
  | none => (false, false, true, 0, 0, false)

#guard jobCheck == (true, true, false, 1, 0, true)

/-- At `bulk2`'s final state, with the pseudo-threads `jobPt t` (`Bridge.po_atJobPt`): the bound
past every thread of `t`, the per-job clauses and the existing ones of `atJob (jobPt t) t`, and
the program-ordered pairs of async writes of two jobs in it. -/
def jobPtCheck : Nat × Bool × Bool × Nat :=
  match final bulk2 with
  | some (L, x) =>
    let t := ofBulk L x
    let u := atJob (jobPt t) t
    (threadBound t, decide (ClausesJ (jobPt t) u), decide u.Clauses, poJobPairs u)
  | none => (0, false, true, 1)

#guard jobPtCheck == (1, true, false, 0)

/-- At the final state of `src`: the existing race check (`Bridge.WWOrd` of `t`), the per-job one
(of `atJob (jobPt t) t`) and `Bridge.JobRace t`. -/
def raceAt (src : String) : Bool × Bool × Bool :=
  match final src with
  | some (L, x) =>
    let t := ofBulk L x
    (decide (WWOrd t.toTrace), decide (WWOrd (atJob (jobPt t) t).toTrace), decide (JobRace t))
  | none => (false, true, false)

/-- `raceAt` at the bulk copy kernel, at `bulk2` and at `bulkR`. -/
def raceCheck : (Bool × Bool × Bool) × (Bool × Bool × Bool) × (Bool × Bool × Bool) :=
  (raceAt (AsyncGrid.bulkK 16 16), raceAt bulk2, raceAt bulkR)

#guard raceCheck == ((true, true, false), (false, false, true), (true, false, true))

/-- At the final state of `src`: the per-job clauses of the fixed per-job image (`ClausesJ` at
`jobPt t` of `Bridge.fixJ t`, as `Bridge.clausesJ_fixJ` proves) and its race check
(`Bridge.WWOrdT`, B8820), and `Bridge.IssueFence` of `t` (the premise of `Bridge.ordT_of_ordJ`). -/
def fixAt (src : String) : Bool × Bool × Bool :=
  match final src with
  | some (L, x) =>
    let t := ofBulk L x
    (decide (ClausesJ (jobPt t) (fixJ t)), decide (WWOrdT (fixJ t).toTrace),
      decide (IssueFence t))
  | none => (false, false, false)

/-- `fixAt` at the bulk copy kernel, at `bulk2` and at `bulkR`. -/
def fixCheck : (Bool × Bool × Bool) × (Bool × Bool × Bool) × (Bool × Bool × Bool) :=
  (fixAt (AsyncGrid.bulkK 16 16), fixAt bulk2, fixAt bulkR)

#guard fixCheck == ((true, true, true), (true, false, true), (true, true, true))

/-- tests/foot/bulk_g2s.nvptx.ll: the global-to-shared bulk copy kernel of tests/foot/bulk_g2s.mojo
(the upstream test's `kernel_bulk_g2s` at 4 floats: the elected lane of warp 0 inits an mbarrier,
expects 16 bytes, issues the copy and waits on phase 0; after a CTA barrier each thread stores its
float), compiled by tools/mojoc.sh at sm_100a with Mojo 1.3.0.dev2026111705. -/
def g2sText : String := include_str "../tests/foot/bulk_g2s.nvptx.ll"

/-- The logged final state of kernel text `src` on one thread, the source at the buffer and the
destination 32 bytes into it, or the fault's text. -/
def g2sFinal (src : String) : Except String (Launch × (AGrid × List AGrid.AItem)) := do
  let (_, L, _, g, ctx) ← startText src 1 fun b => match b with
    | .ptr p => [b, .ptr ⟨p.block, p.off + 32⟩]
    | _ => [b]
  match lrun L ctx AGrid.waitItems 400 (AGrid.init ⟨g, Objs.empty⟩, []) with
  | .ok x => pure (L, x)
  | .error e => throw (toString (repr e))

/-- The compiled kernel as compiled, with no edit: its final state logs the issue, the landing
and the wait, passes `check`, the race check of the generic image, the old per-job check, the
fixed image's clauses and check, and `IssueFence`. -/
def g2sCheck : List String × (Bool × Bool × Bool × Bool) × List Bool :=
  match g2sFinal g2sText with
  | .ok (L, x) =>
    let t := ofBulk L x
    (x.2.map itemKind, BridgeBulk.check L x, [decide (WWOrd t.toTrace),
      decide (WWOrd (atJob (jobPt t) t).toTrace), decide (ClausesJ (jobPt t) (fixJ t)),
      decide (WWOrdT (fixJ t).toTrace), decide (IssueFence t)])
  | .error _ => ([], (false, false, false, false), [])

#guard g2sCheck == (["issue", "land", "wait"], (true, true, true, true),
  [true, true, true, true, true])

/-- Two copies of 4 bytes to address 0, of jobs 0 and 1 on mbarriers 1 and 2, issued by thread 0
of CTA 0 (each issue a weak fence of its thread, as `insOf` labels it); the first lands and
completes on mbarrier 1, the thread waits on mbarrier 1 at phase 0, then the second lands and
completes. -/
def twoInFlight : GPUCore.PTX.AInterleaving :=
  let w : GPUCore.PTX.Label :=
    { barLabel .write 0 0 0 with proxy := some .async, size := 4 }
  ofEvs [.issue 0 1 (barLabel .fence 0 0 0), .issue 1 2 (barLabel .fence 0 0 0), .acc 0 w,
    .completeTx 0 1 4 w, .gen { barLabel .barWait 0 0 0 with bar := 1 }, .acc 1 w,
    .completeTx 1 2 4 w]

/-- **No transfer to the fixed check from `WWOrd` of `t` alone** (B8822), at `twoInFlight`: the
async clauses, `Bridge.IssueFence` and the generic image's race check `WWOrd` hold (the first
landing, its complete-tx's arrive, the thread's wait and the second landing are ordered: one
thread's program order and the mbarrier's synchronization), but the fixed image's check
`Bridge.WWOrdT` fails: there the second job's events are of its pseudo-thread, which starts at its
issue's wait, before the thread's wait on mbarrier 1, so nothing orders the second landing after
the first. -/
def transferCheck : Bool × Bool × Bool × Bool :=
  (decide twoInFlight.Clauses, decide (IssueFence twoInFlight),
    decide (WWOrd twoInFlight.toTrace), decide (WWOrdT (fixJ twoInFlight).toTrace))

#guard transferCheck == (true, true, true, false)

end MojoProofTest.BridgeJob
