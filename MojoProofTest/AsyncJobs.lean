import MojoProof.Sem.AsyncJobs
import MojoProofTest.AsyncEv

/-!
# Job numbers on a small run of asynchronous copies

Instances of MojoProof/Sem/AsyncJobs.lean, each about the one run it names, by one thread, with
copies of one byte:

* `run`: MojoProofTest/AsyncEv.lean's copies `c` and `c'` (jobs 0 and 1) in one group, job 1
  lands, then job 0, then `wait_group 0`: a valid recorded run (`run_valid`), whose abstraction is the run of `Async.Run`
  that lands `c'` and then `c` (`run_abs`); the wait covers jobs 0 and 1 (`run_covered`), and each
  landed before it (`run_landed`, from `NRun.wait_landed`).
* `covRun_recorded`: MojoProofTest/AsyncEv.lean's run of `Async.Run` (`covRun_run`) has a valid
  recorded run with its operations, landing `c` (from `Async.Run.recorded`).
-/

namespace MojoProofTest.AsyncJobs

open MojoProof MojoProof.Sem MojoProofTest.AsyncEv

/-- The labels before the wait: issue jobs 0 and 1, commit, land job 1, then job 0. -/
def pre : List ALbl := [.op (.copy c), .op (.copy c'), .op .commit, .land 1, .land 0]

/-- The run's last numbered state: both copies issued, nothing pending, job 1 and then job 0
landed. -/
def fin : NAsync := ⟨[c, c'], [], [], [1, 0]⟩

/-- The labels and the wait are a valid recorded run. -/
theorem run_valid : NRun NAsync.init (pre ++ [.op (.wait 0)]) fin :=
  .snoc (.snoc (.snoc (.snoc (.snoc (.snoc (.nil : NRun NAsync.init [] _) (.copy _ c))
    (.copy _ c')) (.commit _)) (.landGroup [c, c'] [] [] [] [0] [] 1 [])) (.landGroup [c, c'] [] [] [] [] [] 0 [1]))
    (.wait _ 0 (by decide))

/-- Its abstraction is a run of `Async.Run` of its operations that lands `c'` and then `c`. -/
theorem run_abs :
    Async.Run Async.init [.copy c, .copy c', .commit, .wait 0] ⟨[], [], [c', c]⟩ :=
  (run_valid.abs (by simp [NAsync.Issued, NAsync.jobs, NAsync.init])).1

/-- The wait covers jobs 0 and 1. -/
theorem run_covered : (AJobs.after ⟨[], [], []⟩ pre).covered 0 = [0, 1] := rfl

/-- Each job the wait covers landed before it. -/
theorem run_landed : ∀ k ∈ (AJobs.after ⟨[], [], []⟩ pre).covered 0, ALbl.land k ∈ pre :=
  NRun.wait_landed run_valid

/-- MojoProofTest/AsyncEv.lean's covered run has a valid recorded run with its operations,
landing `c`. -/
theorem covRun_recorded : ∃ ls N, NRun NAsync.init ls N ∧
    ls.filterMap ALbl.op? = [.copy c, .commit, .wait 0] ∧
    N.abs = ⟨[], [], [c]⟩ ∧
    (ls.filterMap ALbl.land?).map (NAsync.jobCopy N.issued) = [c] :=
  Async.Run.recorded covRun_run

end MojoProofTest.AsyncJobs
