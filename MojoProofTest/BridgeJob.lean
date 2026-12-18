import MojoProof.Bridge.AsyncJob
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

Two examples, decided by evaluation.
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

end MojoProofTest.BridgeJob
