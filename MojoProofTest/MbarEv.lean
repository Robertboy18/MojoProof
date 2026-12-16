import MojoProof.Sem.MbarEv

/-!
# An mbarrier's completed phase as events, and its racy twin

Instances of MojoProof/Sem/MbarEv.lean, each about the one recorded run it names, on the
mbarrier at offset 8 of shared buffer 1, initialized with one expected arrival
(`MbarState.init 1`): job 0, a non-bulk `cp.async` (a generic-proxy copy), writes shared bytes 0
to 3, then its `cp.async.mbarrier.arrive.noinc` arrives on the mbarrier (by the job's writing side
`dst 0`), which completes phase 0.

* `done`: then thread 1's `mbarrier.try_wait.parity` with parity 0 observes the flip and thread 1
  reads bytes 0 to 3. `done_evs`: its events; `done_hb` (from `mbarEvs_hb`): the copy's write
  happens before the read; `done_not_racy`.
* `twin`: thread 1 reads the bytes without the wait. `twin_racy`: the write and the read race.
-/

namespace MojoProofTest.MbarEv

open MojoProof MojoProof.Core MojoProof.Sem

/-- The mbarrier object. -/
def o : SyncObj := .mbar 1 8

/-- The object after `mbarrier.init` with count 1. -/
def s₀ : MbarState := ⟨0, 1, 1, 0⟩

/-- `s₀` is the object `mbarrier.init` with count 1 gives. -/
theorem s₀_init : MbarState.init 1 = some s₀ := rfl

/-- Job 0's write of shared bytes 0 to 3. -/
def wr : AAccess := ⟨dst 0, 1, 0, 4, .write, .generic⟩

/-- Thread 1's read of shared bytes 0 to 3. -/
def rd : AAccess := ⟨.thread 1, 1, 0, 4, .read, .generic⟩

/-- The completed phase: the copy's write, its arrive-on, thread 1's wait on parity 0 and read. -/
def done : List MLbl := [.access wr, .op (dst 0) (.arrive 1), .wait 1 0, .access rd]

/-- Its events: the write, the release of phase 0, the acquire of phase 0, the read. -/
theorem done_evs : mbarEvs o s₀ done =
    some [.access wr, .arrive (dst 0) o 0, .acquire 1 o 0, .access rd] := rfl

/-- The write (0) happens before the read (3). -/
theorem done_hb : HB asig (Ev.trace [.access wr, .arrive (dst 0) o 0, .acquire 1 o 0, .access rd])
    0 3 :=
  mbarEvs_hb (fun _ h => by simp [o] at h) done_evs (i := 1) (k := 2) (ph := 0)
    (w := dst 0) rfl rfl (by decide) rfl rfl
    (by decide) rfl (by simp [Event.agents, rd])

/-- The completed phase has no race. -/
theorem done_not_racy :
    racy asig (Ev.trace [.access wr, .arrive (dst 0) o 0, .acquire 1 o 0, .access rd]) = false := by
  decide +kernel

/-- The twin: the read without the wait. -/
def twin : List MLbl := [.access wr, .op (dst 0) (.arrive 1), .access rd]

/-- The twin's events. -/
theorem twin_evs : mbarEvs o s₀ twin = some [.access wr, .arrive (dst 0) o 0, .access rd] := rfl

/-- The twin is racy: nothing orders the copy's write before the read. -/
theorem twin_racy : racy asig (Ev.trace [.access wr, .arrive (dst 0) o 0, .access rd]) = true := by
  decide +kernel

end MojoProofTest.MbarEv
