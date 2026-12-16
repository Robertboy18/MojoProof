import MojoProof.Sem.AsyncEv
import MojoProof.Sem.Visible

/-!
# Recorded runs of asynchronous copies as events, on two small runs

Instances of MojoProof/Sem/AsyncEv.lean, each about the one recorded run it names (no other
program), by thread `0`, with copies of one byte:

* `covRun`: copy `c` (global byte 0 to shared byte 0), commit, `c` lands, `wait_group 0` (the
  commit and the wait are `Async.waitAll`, cp.async.wait_all), and
  then thread 0 loads shared byte 0. `covRun_run`: its operations and landing are a run of
  `Async.Run`. `covRun_hb` (from `land_wait_hb`): the copy's write happens before the load;
  `covRun_not_racy`.
* `uncovRun`, its twin: copies `c` and `c'` (global byte 1 to shared byte 1) in two groups, both
  land, `wait_group 1`, and then thread 0 loads shared byte 1, which `c'` wrote.
  `uncovRun_run`: a run of `Async.Run`; `uncovRun_covered`: the wait acquires job 0 only, and the
  trace is racy (`uncovRun_racy`): `c'` landed before the wait in this run, but the wait does not
  order it.
-/

namespace MojoProofTest.AsyncEv

open MojoProof MojoProof.Core MojoProof.Sem

/-- The copy of global byte 0 to shared byte 0. -/
def c : AsyncCopy := ⟨0, 0, 1, 1⟩

/-- The copy of global byte 1 to shared byte 1. -/
def c' : AsyncCopy := ⟨1, 1, 1, 1⟩

/-- Thread 0's load of shared byte `x`. -/
def load (x : Int) : Ev := .access ⟨.thread 0, 1, x, 1, .read, .generic⟩

/-- The empty record. -/
def r₀ : AJobs := ⟨[], [], []⟩

/-- The covered run's core trace: the issue at 0, the copy's read at 1 and write at 2, the
release of its completion at 3, the wait's acquire at 4, the load at 5. -/
def covRun : List asig.Event :=
  Ev.trace (asyncEvs 0 r₀ [.op (.copy c), .op .commit, .land 0, .op (.wait 0)] ++ [load 0])

/-- The covered run's operations and landing are a run of the step machine. -/
theorem covRun_run : Async.Run Async.init [.copy c, .commit, .wait 0] ⟨[], [], [c]⟩ :=
  .op (.land (.op (.op .nil (.copy _ c)) (.commit _)) (.landGroup [] [] [] [] [] c []))
    (.wait _ 0 (by decide))

/-- The covered copy's write (2) happens before thread 0's load (5). -/
theorem covRun_hb : HB asig covRun 2 5 :=
  land_wait_hb (j := 0) (t := 0) (i := 3) (k := 4) (a := ⟨dst 0, 1, 0, 1, .write, .generic⟩)
    (e := .access ⟨.thread 0, 1, 0, 1, .read, .generic⟩) (by decide)
    (by decide) (by decide) (by decide +kernel) rfl (by decide +kernel) (by decide +kernel)
    (by decide +kernel) (by simp [Event.agents])

/-- The covered run with the load has no race. -/
theorem covRun_not_racy : racy asig covRun = false := by decide +kernel

/-- The twin's core trace: copy `c'`'s write at 6, the wait's acquire of job 0 at 8 and the load
at 9. -/
def uncovRun : List asig.Event :=
  Ev.trace (asyncEvs 0 r₀
    [.op (.copy c), .op .commit, .op (.copy c'), .op .commit, .land 0, .land 1, .op (.wait 1)] ++
    [load 1])

/-- The twin's operations and landings are a run of the step machine. -/
theorem uncovRun_run :
    Async.Run Async.init [.copy c, .commit, .copy c', .commit, .wait 1] ⟨[], [[]], [c, c']⟩ :=
  .op (.land (.land (.op (.op (.op (.op (.nil : Async.Run Async.init [] _) (.copy _ c))
    (.commit _)) (.copy _ c')) (.commit _))
    (.landGroup [] [] [[c']] [] [] c [])) (.landGroup [] [[]] [] [] [] c' [c]))
    (.wait _ 1 (by decide))

/-- The twin's `wait_group 1` acquires the completion of job 0 only. -/
theorem uncovRun_covered :
    (asyncEvs 0 r₀ [.op (.copy c), .op .commit, .op (.copy c'), .op .commit, .land 0, .land 1,
      .op (.wait 1)]).getLast? = some (.waitJobs 0 [0]) := rfl

/-- The twin is racy: nothing orders copy `c'`'s write before the load. -/
theorem uncovRun_racy : racy asig uncovRun = true := by decide +kernel

end MojoProofTest.AsyncEv
