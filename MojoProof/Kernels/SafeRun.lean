import MojoProof.Core.RaceKey
import MojoProof.Kernels.Safe
import MojoProof.Sym.SchedWait

/-!
# The spec-free theorem by the grid's own run: kernels with collective calls

`Kernel.safe_of_walks` (MojoProof/Kernels/SafeCmd.lean) decides its admission by walking each
thread, in turn and in one frame, through a table of block summaries, so it has nothing to say of a
kernel whose threads wait at a collective call (a barrier, a warp shuffle, a vote, an `mbarrier`
wait): a thread there cannot go on until the other threads of its block or warp reach the call. The
admission here is decided by the semantics' own evaluator instead, `Grid.run`
(MojoProof/Sem/Grid.lean): each thread runs until it waits or returns, then every collective call
whose threads all wait completes (`Grid.fire`, the same model of each collective as every other
theorem of the library: a barrier is a sync point of its block of threads that logs
`Event.barrier`, which orders the accesses before it against those after it in the race check; a
shuffle delivers each lane its source lane's value; MojoProof/Sem/Grid.lean has each one), phase
after phase, with loops and collective calls inside them run as they come.

* `MojoProof.Sem.Kernel.admitsRun prog fn L args m fuel phases ch ω`: the launch starts at the
  choice `ch` and oracle `ω` (`Grid.start`), `Grid.run` with `fuel` steps per thread and phase and
  at most `phases` phases returns a grid (every thread has returned; no fault, no deadlock), and the
  trace of its memory has no data race (`MojoProof.Core.racyByKey` at `MojoProof.Sem.sig`, which
  is the core's `racy`, `MojoProof.Core.racyByKey_eq`) and keeps the promise of `!invariant.load`
  (`MojoProof.Core.kept`). A test decided by evaluation at one launch, arguments, memory, choice
  and oracle; false when the launch does not start, when the run faults, deadlocks or runs out of
  fuel or phases, so too little fuel loses the theorem and never gives a false one.
* `MojoProof.Sem.Kernel.safe_of_runs`: for every program, kernel, fuel, phases, launch, arguments
  and memory whose pointer bytes are known (`Mem.BytesIn`), the kernel is safe (`Kernel.Safe`) at
  the admission `Kernel.admitsRun … fuel phases` for the observation of the blocks: the run is a
  run of `Grid.Step`s to a done grid (`Grid.run_reach`, `Grid.run_done`), and Theorem 0
  (`Grid.start_done_sound`) makes the start's grid sound from that one run, for every schedule.
* `MojoProof.Sem.Kernel.runStores`: the same run writes memory (more write accesses in its trace
  than at the start), decided by evaluation; the sweep's witness search asks it of the launch it
  chose.

What it does not say: anything about a launch, choice or oracle the evaluation was not run at (no
family of launches, no footprint), and nothing about the output's value. It asks nothing of the
block checker: the summaries and the table check of the walk mode are not used, and a kernel the
checker refuses is covered too wherever its run passes. Nothing here is trusted; the collectives
are the semantics' (TRUST.md's entries for each), and the admission is decided by the kernel's
evaluation (`decide +kernel`). The tests are MojoProofTest/SafeRun.lean.
-/

namespace MojoProof.Sem

open MojoProof.LLVM

/-- **The admission of the spec-free mode by the grid's run**, for every program `prog`, kernel
`fn`, launch `L`, arguments `args`, memory `m`, fuel, number of phases, choice `ch` and oracle
`ω`: `Grid.start` at `ch` and `ω` gives grid `g` and contexts `c`, `Grid.run L c fuel phases g`
(each thread until it waits or returns, at most `fuel` steps per thread and phase, then the
collective calls that can complete, for at most `phases` phases) returns a grid `z`, and the trace
of `z`'s memory has no data race (`MojoProof.Core.racyByKey` at `sig`) and keeps the promise of
`!invariant.load` (`MojoProof.Core.kept` at `sig`); false when the start faults or the run stops
(a fault, a deadlock, out of fuel or of phases). Decided by evaluation at one launch, arguments,
memory, choice and oracle at a time; no closed form of the choices it admits. -/
def Kernel.admitsRun (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem)
    (fuel phases : Nat) (ch : Nat → Nat) (ω : Nat → Nat → Nat) : Bool :=
  match Grid.start prog fn L args m ch ω with
  | .ok (g, c) => match g.run L c fuel phases with
    | .ok z => !MojoProof.Core.racyByKey sig (z.mem.trace.map (Event.toCore L)).reverse &&
        MojoProof.Core.kept sig (z.mem.trace.map (Event.toCore L)).reverse
    | .error _ => false
  | .error _ => false

/-- **The grid's run writes memory**, for every program `prog`, kernel `fn`, launch `L`, arguments
`args`, memory `m`, fuel, number of phases, choice `ch` and oracle `ω`: `Grid.start` at `ch` and
`ω` gives grid `g` and contexts `c`, `Grid.run L c fuel phases g` returns a grid `z`, and `z`'s
memory trace holds more write accesses than `g`'s. A test decided by evaluation, as
`Kernel.admitsRun`; the sweep's witness search (scripts/SafeSweep.lean's `--search`) asks it of a
launch it chose, so that a launch at which no thread writes is not taken. It is about that one run,
not a statement about every schedule. -/
def Kernel.runStores (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem)
    (fuel phases : Nat) (ch : Nat → Nat) (ω : Nat → Nat → Nat) : Bool :=
  let writes (t : List Event) : Nat := t.countP fun
    | .access a => a.write
    | .barrier _ => false
  match Grid.start prog fn L args m ch ω with
  | .ok (g, c) => match g.run L c fuel phases with
    | .ok z => decide (writes g.mem.trace < writes z.mem.trace)
    | .error _ => false
  | .error _ => false

/-- **The spec-free theorem from the grid's run, with collective calls and loops.** For every
program `prog`, kernel `fn`, fuel, number of phases, launch `L`, arguments `args` and memory `m`
whose pointer bytes are known (`Mem.BytesIn`), the kernel is safe (`Kernel.Safe`) at the
admission `Kernel.admitsRun prog fn L args m fuel phases` for the observation of the blocks: at
every choice and oracle at which the grid's run passes, the launch starts, no reachable grid
faults, races or breaks the promise of `!invariant.load`, none deadlocks at a collective call,
every execution ends, and every schedule ends with the same blocks. The run returned by `Grid.run`
is reached by `Grid.Step`s (`Grid.run_reach`) and is done (`Grid.run_done`); Theorem 0 at that
one run (`Grid.start_done_sound`) gives the rest. No loop invariant and no block summary is
asked: the run unrolls each thread's loops, and completes its collective calls, at the one choice
and oracle the admission is decided at. -/
theorem Kernel.safe_of_runs {prog : Program} {fn : Func} (fuel phases : Nat) (L : Launch)
    (args : List Val) (m : Mem) (hm : m.BytesIn m.Known) :
    Kernel.Safe prog fn L args m
      (fun ch ω => Kernel.admitsRun prog fn L args m fuel phases ch ω = true)
      (fun m => some m.blocks) := by
  intro ch ω ha
  unfold Kernel.admitsRun at ha
  split at ha
  · rename_i g c hs
    split at ha
    · rename_i z hz
      simp only [Bool.and_eq_true, Bool.not_eq_true', MojoProof.Core.racyByKey_eq] at ha
      obtain ⟨_, hp⟩ := MojoProof.Core.Path.exists_iff.2 (Grid.run_reach hz)
      exact ⟨g, c, hs, MojoProof.Sym.Grid.start_done_sound hs hm (fun _ _ h => congrArg some h) hp
        (Grid.run_done hz) (fun _ _ => ha.1) ha.2 rfl trivial⟩
    · cases ha
  · cases ha

end MojoProof.Sem
