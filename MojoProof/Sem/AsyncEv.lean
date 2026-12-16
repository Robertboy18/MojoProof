import MojoProof.Core.Race
import MojoProof.Sem.Event
import MojoProof.Sem.Async

/-!
# A thread's asynchronous copies as events of the memory model

The step machine of MojoProof/Sem/Async.lean (`Async.Step`, `Async.Run`) records which operations
a thread issues and when each copy lands, but not which copy is which: two equal copies are one
value of `AsyncCopy`. A recorded run (`ALbl`) names each copy by its job number, its issue order
from `0`, and `asyncEvs` gives its events (MojoProof/Sem/Event.lean): `cp.async` issues the job, a
landing is the job's read of global buffer `0`, its write of shared buffer `1` and the release of
its completion, and `wait_group n` acquires the completion of the jobs of the groups other than
the `n` most recent (`AJobs.covered`), those `Async.Step.wait` needs to have landed.

* `ALbl`, `AJobs`, `AJobs.step`, `asyncEvs`: a recorded run and its events.
* `land_wait_hb`: for every trace of the model, every job `j` and every thread `t`, an access by
  the writing side of `j` before the release of `j`'s completion, an acquire of it by `t` after
  the release, and a later event of `t`: the access happens before that event (three edges).
  `Ev.core` puts the release in `.land j _` and the acquire in `.waitJobs t js` for `j ∈ js`.

What is not here: that every run of `Async.Run` has a recorded run with the same operations and
landings, in the same order. `Async.Run` is a proposition over values of `AsyncCopy`, so it names
no job and cannot be mapped to a list of events; the correspondence needs job numbers in
`Async`'s state, which Async.lean (not this module's) does not carry. The instances in
MojoProofTest/AsyncEv.lean are about the recorded runs they name.
-/

namespace MojoProof.Sem

open MojoProof.Core Relation

/-- One step of a recorded run of a thread's asynchronous copies: an operation, or job `k` (the
`k`-th copy issued, from `0`) landing. -/
inductive ALbl
  /-- The operation `o`. -/
  | op (o : AsyncOp)
  /-- Job `k` lands. -/
  | land (k : Nat)

/-- The jobs of a recorded run so far: the copies issued, in order (job `k` is the `k`-th), the
jobs issued since the last commit, and the jobs of the pending groups, oldest group first. -/
structure AJobs where
  /-- Builds the record from its three lists. -/
  mk ::
  /-- The copies issued, job `k` at index `k`. -/
  issued : List AsyncCopy
  /-- The jobs issued since the last commit. -/
  pending : List Nat
  /-- The jobs of the committed groups not yet waited for, oldest first. -/
  groups : List (List Nat)

/-- The jobs that `wait_group n` waits for: those of the groups other than the `n` most recent. -/
def AJobs.covered (s : AJobs) (n : Nat) : List Nat :=
  (s.groups.take (s.groups.length - n)).flatten

/-- One step of thread `t`'s recorded run: the record after it and its events. A copy issues the
next job; a commit closes the pending jobs into the newest group; `wait_group n` acquires the
completion of the covered jobs and drops their groups; job `k` landing reads its source bytes
from global buffer `0` (by `src k`), writes its destination bytes of shared buffer `1` (by
`dst k`) and releases its completion (no event for a job not issued). -/
def AJobs.step (t : Nat) (s : AJobs) : ALbl → AJobs × List Ev
  | .op (.copy c) =>
    ({ s with issued := s.issued ++ [c], pending := s.pending ++ [s.issued.length] },
      [.issue t s.issued.length])
  | .op .commit => ({ s with pending := [], groups := s.groups ++ [s.pending] }, [])
  | .op (.wait n) =>
    ({ s with groups := s.groups.drop (s.groups.length - n) }, [.waitJobs t (s.covered n)])
  | .land k =>
    (s, match s.issued[k]? with
      | some c =>
        [.access ⟨src k, 0, c.src, c.srcSize, .read, .generic⟩,
          .access ⟨dst k, 1, c.dst, c.size, .write, .generic⟩, .land k false]
      | none => [])

/-- The events of thread `t`'s recorded run `ls` from the record `s`, in order. -/
def asyncEvs (t : Nat) (s : AJobs) : List ALbl → List Ev
  | [] => []
  | l :: ls => (s.step t l).2 ++ asyncEvs t (s.step t l).1 ls

/-- **A covered copy happens before the waiting thread's later events**, for every trace of the
model, job `j`, thread `t` and positions `w < i < k < l`: an access by `dst j` at `w`, the release
of `j`'s completion at `i` (`.land j _`), its acquire by thread `t` at `k` (`.waitJobs t js` with
`j ∈ js`) and an event of `t` at `l`. -/
theorem land_wait_hb {tr : List asig.Event} {j t w i k l : Nat} {a : AAccess} {e : AEvent}
    (hwi : w < i) (hik : i < k) (hkl : k < l) (hw : tr[w]? = some (.access a))
    (ha : a.who = dst j) (hi : tr[i]? = some (.rel (dst j) (.job j) 0))
    (hk : tr[k]? = some (.acq (.thread t) (.job j) 0))
    (hl : tr[l]? = some e) (he : .thread t ∈ e.agents) : HB asig tr w l := by
  have e1 : edge asig tr w i = true := by
    simp [edge, hwi, hw, hi, Core.Event.agents, ha]
  have e2 : edge asig tr i k = true := by
    simp [edge, hik, hi, hk, Core.Event.relAcq]
  have e3 : edge asig tr k l = true := by
    simp only [edge, hkl, hk, hl, decide_true, Bool.true_and, Option.any_some]
    exact Bool.or_eq_true_iff.2 (.inl (List.any_eq_true.2
      ⟨.thread t, List.mem_singleton_self _, decide_eq_true he⟩))
  exact .tail (.tail (.single e1) e2) e3

end MojoProof.Sem
