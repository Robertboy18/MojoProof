module

public import GPUCore.ProgressModels
public import GPUCore.Footprint

/-!
# Progress verdicts over generated runs

BUGS.md B136's first step: Stream.1 `Terminates` over every run that a small thread semantics
generates, and Stream.0 and the two-flag deadlock `Hangs` with generated witnesses, under
`cudaStated`, beside the table forms of GPUCoreTest/ProgressModels.lean.

* What it models: two device threads (agents `0` and `1`) and one flag, a word of device memory
  that starts `false`. Each thread runs one of two codes (`Role`): `producer`, store `true` to the
  flag, then exit; `consumer`, read the flag until a read returns `true`, then exit. Memory is
  sequentially consistent: a read returns the flag's current value. A run is a schedule
  `σ : ℕ → Option (Fin 2)`: `σ i = some a` is the `i`-th step, taken by `a`, and `σ i = none` ends
  the run (`Gen`: no step follows it). The state after `i` steps is `run p σ i`. A thread steps
  only before its exit (`Enabled`) and, in Stream.1, thread `1` only after thread `0` has exited
  (its dependency, §5.9.3.1). There are no kills, faults, races, barriers or blocking waits.
* `gen`: the execution space of the schedules; every component that the runs determine is read
  off them (started, done, infinite, launchable, the run's infiniteness and completion, its counted
  steps, the state at a prefix, a device step after it, whether a consumer reads the flag).
  `genObs`: the observations; the host's pending wait (`waiting`, HOST-WAIT: the host
  synchronizes once and waits until the run completes) and the kept dependencies (`depsKept`,
  which every generated run keeps, `gen_depsKept`) are read off the run. The rest are premises:
  the block relation, launch order and dispatch-and-ID order of each program, ENV-ALONE, HOST-CFP,
  that the host does not poll, the word classes of memory fairness, and `co ∪ fr` on the flag
  being prefix-finite (`coFrFinite := True`, which sequential consistency gives and which is not
  derived here). It is a semantics of its own, not `machineSpace` over GPUCore/Machine.lean's
  `ThreadSem`.
* `gen_complete_of_none`: for every program, a generated run that ends and is fair under
  `cudaStated genObs` is complete (the kick of the waiting host leaves no thread unfinished).
* `stream1_terminates_gen`: Stream.1 terminates under `cudaStated genObs` over every generated run
  (each thread takes at most two steps, so every run ends by step `4`).
  `device0_terminates_gen`: Device.0 terminates under `cudaStated genObs` over every generated run
  (a run that does not end never steps thread `1`, which thread fairness then contradicts; memory
  fairness is not used, since memory is sequentially consistent). `stream0_hangs_gen` and
  `twoFlag_hangs_gen`: Stream.0 and the two-flag deadlock hang under `cudaStated genObs`, each with
  a generated run as witness. `gen_terminates_iff`: of the four programs, exactly Device.0 and
  Stream.1 terminate under `cudaStated genObs` over generated runs.
* REDESIGN.md 6.1's design tests 2 and 3, with generated runs: `oneStep_not_fair_gen` and
  `oneStep_hangs_vulkan_gen` (a thread that takes one step and is never scheduled again is unfair
  under `cudaStated` and a fair hang under `vulkanModel`); `ctaKick_maximal_gen`,
  `ctaKick_not_fair_gen` and `ctaNoHost_hangs_gen` (a completed thread and an unstarted thread of
  another grid: maximal, unfair under a waiting host, a fair hang under `genObsNoHost`, whose host
  has no pending call). `noHost_empty_hangs`: for every program, the run with no step is a fair
  hang under `cudaStated genObsNoHost`, API.3's shape (the host's spin itself is not modeled).
  Design tests 1 (the spinner: `stream0_hangs_gen` is its form), 4 at every PTX option, 5 (kills)
  and 6 (barriers) are not here: the semantics has no clusters apart from grids, no PTX options,
  no kills and no barriers.
* Stale reads: `wgen`, `wObs` and `wSem` are the same programs over weak runs, in which each step
  also says whether a read in it returns the flag's current value or its initial `false`, except
  that a thread with a dependency reads the current value (`WGen`: the stream order makes the
  store happen before its reads); there `co ∪ fr` on the flag being prefix-finite is read off the
  run (`wgen.coFrFinite`: once a store has happened, only finitely many reads return `false`).
  `wstream1_terminates`: Stream.1 terminates under `cudaStated wObs` over every generated weak run,
  without memory fairness (`wgen_stream1`). `wdevice0_terminates`: Device.0 terminates
  under `cudaStated wObs` over every generated weak run, by memory fairness (the flag is a
  same-block device-scope atomic once thread `1`, its producer, has stepped: the same-block rule
  asks a store). `s0Miss_hangs_w`: Stream.0 hangs with the generated stale-read
  witness `s0MissRun`, whose `co ∪ fr` is not prefix-finite (`s0Miss_not_coFrFinite`) and is not
  made fair. `wtwoFlag_hangs`: the two-flag deadlock hangs with a generated weak witness.
  `wgen_terminates_iff`: over weak runs too, exactly Device.0 and Stream.1 terminate. Memory is
  still one flag: there are no fences, scopes or PTX options.
-/

@[expose] public section

namespace GPUCore.Tests.Generated

/-- The programs: Execution.Model.Device.0, Stream.0 and Stream.1 of CUDA §5.9, and REDESIGN.md
6.1's two-flag deadlock. -/
inductive Prog
  | device0 | stream0 | stream1 | twoFlag
  deriving DecidableEq

/-- A thread's code: `producer`, store `true` to the flag and exit; `consumer`, read the flag until
a read returns `true`, then exit. -/
inductive Role
  | producer | consumer
  deriving DecidableEq

/-- The code of each thread: in Device.0 thread `0` consumes and thread `1` produces; in Stream.0
and Stream.1 thread `0` produces and thread `1` consumes; in the two-flag deadlock both consume (the
one flag stands for the test's two flags, which nothing writes). -/
def role : Prog → Fin 2 → Role
  | .device0, a => if a = 0 then .consumer else .producer
  | .twoFlag, _ => .consumer
  | .stream0, a => if a = 0 then .producer else .consumer
  | .stream1, a => if a = 0 then .producer else .consumer

/-- The dependencies (§5.9.3.1): in Stream.1, whose two grids are in one stream, thread `1` may
not start until thread `0` is done; no other thread has one. -/
abbrev deps (p : Prog) (a b : Fin 2) : Prop := p = .stream1 ∧ a = 1 ∧ b = 0

/-- The machine state: each thread's program counter (`0`: at its first instruction, the store or
the read; `1`: at its exit; `2`: exited) and the flag's value. -/
structure St where
  /-- The program counters. -/
  pc : Fin 2 → ℕ
  /-- The flag. -/
  flag : Bool

/-- The initial state: both threads at their first instruction, the flag `false`. -/
def St.init : St := ⟨fun _ => 0, false⟩

/-- The program counters of `s` with thread `a`'s set to `v`. -/
def St.set (s : St) (a : Fin 2) (v : ℕ) : Fin 2 → ℕ := fun b => if b = a then v else s.pc b

/-- One step of thread `a` of `p` from `s`: at its first instruction, a producer stores `true` and
moves to its exit, and a consumer reads the flag and moves to its exit when it reads `true` (and
stays otherwise); at its exit, a thread exits. -/
def step (p : Prog) (a : Fin 2) (s : St) : St :=
  if s.pc a = 0 then
    match role p a with
    | .producer => ⟨s.set a 1, true⟩
    | .consumer => if s.flag then ⟨s.set a 1, s.flag⟩ else s
  else ⟨s.set a 2, s.flag⟩

/-- Thread `a` of `p` may step from `s`: it has not exited, and every thread it depends on has. -/
def Enabled (p : Prog) (a : Fin 2) (s : St) : Prop :=
  s.pc a < 2 ∧ ∀ b, deps p a b → s.pc b = 2

/-- The state of `p` after the first `i` entries of the schedule `σ`: each `some a` is a step of
`a`, each `none` none. -/
def run (p : Prog) (σ : ℕ → Option (Fin 2)) : ℕ → St
  | 0 => .init
  | i + 1 => match σ i with
    | none => run p σ i
    | some a => step p a (run p σ i)

/-- **The generated runs of `p`**: the schedules `σ` in which no step follows a `none` (a run is
finite exactly when it ends with `none`) and every step is of an enabled thread. -/
def Gen (p : Prog) (σ : ℕ → Option (Fin 2)) : Prop :=
  (∀ i, σ i = none → σ (i + 1) = none) ∧ ∀ i a, σ i = some a → Enabled p a (run p σ i)

/-- **The execution space of the generated runs.** Its launches are the programs, its agents the
two device threads, and every launch's executions the schedules (`Gen` picks the generated ones).
A thread has started when it has a step, is done when it has exited by some step, is infinite when
it has infinitely many steps, and is launchable when it has not started and every thread it
depends on is done; the run is infinite when no entry is `none`, complete when both threads are
done, and its counted steps are its steps. A prefix is a number of steps `i`; at it, a thread is
runnable when it has a step among the first `i` and has not exited after them, and launchable
when it has none and every thread it depends on has exited; a device step after it is a step at
or after `i`. The one word is the flag, on device memory, of the class of its program, awaited
when a consumer reads it. No thread is blocked, no run is killed, mixed-size or faulting, every
run keeps frozen reads and is numerically admissible (audit GPU-05's rest: `gen` is no
`machineSpace`, and a schedule has no float event for a decoding to judge, so it still admits every
run), and `co ∪ fr` on the flag is prefix-finite
(sequential consistency, not derived). It keeps no events, so it has no same-block hand-off
(`ExecSpace.Exec.BlockHandoff`, R107-M2), and `genObs` takes no class to be a same-block atomic:
memory fairness asks nothing of a run of `gen`, whose `co ∪ fr` is prefix-finite. -/
noncomputable abbrev gen : ExecSpace where
  Launch := Prog
  Agent := Fin 2
  Exec _ := ℕ → Option (Fin 2)
  started σ a := ∃ i, σ i = some a
  done {p} σ a := ∃ i, (run p σ i).pc a = 2
  infinite σ a := {i | σ i = some a}.Infinite
  blocked _ _ := False
  launchable {p} σ a := (¬ ∃ i, σ i = some a) ∧ ∀ b, deps p a b → ∃ i, (run p σ i).pc b = 2
  infiniteRun σ := ∀ i, σ i ≠ none
  killed _ := False
  complete {p} σ := ∀ a, ∃ i, (run p σ i).pc a = 2
  mixedSize _ := False
  frozenKept _ := True
  fault _ _ := False
  countedSteps σ := {i | σ i ≠ none}.encard
  resClosed _ := True
  Prefix _ := ℕ
  prefixRunnable {p σ} i a := (∃ j < i, σ j = some a) ∧ (run p σ i).pc a ≠ 2
  prefixLaunchable {p σ} i a := (¬ ∃ j < i, σ j = some a) ∧ ∀ b, deps p a b → (run p σ i).pc b = 2
  device _ := True
  deviceStepAfter {_ σ} i := ∃ j, i ≤ j ∧ σ j ≠ none
  Word := Unit
  WordClass := Prog
  awaited {p} σ _ := ∃ i a, σ i = some a ∧ role p a = .consumer ∧ (run p σ i).pc a = 0
  memKind _ _ := .device
  wordClass {p} _ _ := p
  coFrFinite _ _ := True
  admissible _ _ := True
  Ev _ := Empty
  Loc := Unit
  Conflict _ _ _ _ := False
  PartialOverlap _ _ _ := False
  evAgent _ := none
  evReached _ := False
  evStores _ _ := False
  evAwaits _ _ := False
  sameBlock _ _ _ := False

/-- The observations of the generated runs: the two threads are in one block in Device.0 and in
different ones elsewhere; in Stream.0, thread `0`'s block comes first in launch order; the host
synchronizes once and waits until the run completes, so a call is pending at every prefix of a run
that never completes (HOST-WAIT, read off the run), and it does not poll; no other process runs;
HOST-CFP holds; the dependencies are `deps`, and a run keeps them when every step of a thread comes
after the exit of each thread it depends on (read off the run); where the threads are in different
work-groups, thread `0`'s comes first in dispatch-and-ID order, and no launch is dispatched in
reverse; no class is taken to be a same-block atomic (`blockAtomic`: `co ∪ fr` on the flag is
prefix-finite in every run, `gen.coFrFinite`, so memory fairness asks nothing here, and the
same-block rule asks a same-block hand-off on the events, `blockAtomic_meets`, which `gen`, with
no events, lacks; R107-M2; `wObs` reads the same-block rule); no word is cross-proxy or special,
and none is taken to meet R-MEMFAIR-XCTA's condition (`xctaWord` is false: these observations
read no cross-CTA memory fairness). Its CTA, store and waiter observations (`sameCta`,
`xctaStore`, `waiter`) are `False`. -/
abbrev genObs : CudaObs gen where
  group p _ _ := p = .device0
  group_equivalence _ := equivalence_eq_or (fun h => h) fun h _ => h
  before p a b := p = .stream0 ∧ a = 0 ∧ b = 1
  waiting {p} σ _ := ¬ ∀ a, ∃ i, (run p σ i).pc a = 2
  polling _ _ := False
  alone _ := True
  hostCFP _ := True
  depsKept {p} σ := ∀ i a b, σ i = some a → deps p a b → (run p σ i).pc b = 2
  deps := deps
  idLt p a b := p ≠ .device0 ∧ a = 0 ∧ b = 1
  reverseDispatch _ := False
  blockAtomic _ := False
  crossProxy _ := False
  special _ := False
  sameCta _ _ _ := False
  xctaStore _ _ _ := False
  waiter _ _ _ := False
  xctaWord _ := False
  xctaWord_meets _ _ _ h := False.elim h
  automatic _ _ := False
  xctaWord_static _ _ _ h := False.elim h
  blockAtomic_static _ _ _ _ h := False.elim h
  blockAtomic_meets _ _ _ h := False.elim h

/-- The generated semantics: the executions of `p` are its generated runs (`Gen p`); no race; no
stated rule for any operation key (binary32, `.unspecified`). -/
abbrev genSem : Semantics gen :=
  { execs := fun p => {σ | Gen p σ}, Race := fun _ => False,
    rule := fun _ =>
      ⟨FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32, .unspecified⟩ }

/-- The specification of the program `p`: it admits `p` alone, its postcondition is `True`, not
every wait blocks, and the step bound is `0`, which U reads only when every wait blocks. -/
abbrev genSpec (p : Prog) : Spec gen :=
  { admits := {L | L = p}, Meets := fun _ _ => True, blockingOnly := False, bound := fun _ => 0 }

/-! ## Facts of every generated run -/

/-- **Every generated run keeps its dependencies** (for every program and generated run): each
step of a thread comes after the exit of every thread it depends on. -/
theorem gen_depsKept {p : Prog} {σ : ℕ → Option (Fin 2)} (h : Gen p σ) :
    genObs.depsKept (L := p) σ :=
  fun i a b hi hd => (h.2 i a hi).2 b hd

/-- **A generated run stays ended** (for every program and generated run): after a `none`, every
later entry is `none`. -/
theorem Gen.none_of_le {p : Prog} {σ : ℕ → Option (Fin 2)} (h : Gen p σ) {i : ℕ}
    (hi : σ i = none) : ∀ k, i ≤ k → σ k = none := by
  intro k hk
  induction k, hk using Nat.le_induction with
  | base => exact hi
  | succ k _ ih => exact h.1 k ih

/-- **A step leaves the other thread's program counter** (for every program, thread, state and other
thread `b`). -/
theorem step_pc_ne (p : Prog) {a b : Fin 2} (h : b ≠ a) (s : St) :
    (step p a s).pc b = s.pc b := by
  unfold step
  split <;> (try split) <;> (try split) <;> simp [St.set, h]

/-- **A step keeps a `true` flag** (for every program, thread and state): nothing stores `false`. -/
theorem step_flag (p : Prog) (a : Fin 2) {s : St} (h : s.flag = true) :
    (step p a s).flag = true := by
  unfold step
  split <;> (try split) <;> simp [h]

/-- **A thread that never steps stays at its first instruction** (for every program, schedule and
thread `b` without a step in it). -/
theorem run_pc_of_never {p : Prog} {σ : ℕ → Option (Fin 2)} {b : Fin 2}
    (hb : ∀ k, σ k ≠ some b) : ∀ i, (run p σ i).pc b = 0
  | 0 => rfl
  | i + 1 => by
    rcases hσ : σ i with _ | a
    · simp only [run, hσ]
      exact run_pc_of_never hb i
    · have hab : b ≠ a := fun e => hb i (by rw [hσ, e])
      simp only [run, hσ]
      rw [step_pc_ne p hab]
      exact run_pc_of_never hb i

/-- **A kick-fair run that ends is complete** (for every program and every generated run with an
entry `σ N = none`): a generated run of `p` that is kick-fair under `cudaStated genObs` has both
threads exited by step `N`. If it had not, the host would be waiting at the prefix of `N` steps, so
the kick would ask for a device step at or after `N` whenever a thread is runnable or launchable
there, and there is none (`Gen.none_of_le`); so thread `0`, which depends on no thread, has exited
by step `N`, and then thread `1`, whose only possible dependency is thread `0`, has too. The kick
reads only `genObs`'s host observations, not its co-progress relation. -/
theorem gen_complete_of_kick {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ)
    (hkf : (cudaStated genObs).KickFair (L := p) σ) {N : ℕ} (hN : σ N = none) :
    gen.complete (L := p) σ := by
  by_contra hc
  have hk := hkf N ⟨trivial, .inl hc⟩
  have hn : ∀ a, ¬ (gen.prefixRunnable (L := p) (X := σ) N a ∨
      gen.prefixLaunchable (L := p) (X := σ) N a) := fun a ha => by
    obtain ⟨j, hj, hj'⟩ := hk ⟨a, trivial, ha⟩
    exact hj' (hg.none_of_le hN j hj)
  have hdone : ∀ a, (∀ b, deps p a b → (run p σ N).pc b = 2) → (run p σ N).pc a = 2 :=
    fun a hd => by
      by_contra ha
      by_cases hs : ∃ j < N, σ j = some a
      · exact hn a (.inl ⟨hs, ha⟩)
      · exact hn a (.inr ⟨hs, hd⟩)
  have h0 : (run p σ N).pc 0 = 2 := hdone 0 fun b ⟨_, h, _⟩ => absurd h (by decide)
  have h1 : (run p σ N).pc 1 = 2 := hdone 1 fun b ⟨_, _, hb⟩ => hb ▸ h0
  exact hc fun a => ⟨N, by fin_cases a; exacts [h0, h1]⟩

/-- **A fair run that ends is complete** (for every program and every generated run with an entry
`σ N = none`): `gen_complete_of_kick` from the kick fairness of a run fair under
`cudaStated genObs`. -/
theorem gen_complete_of_none {p : Prog} {σ : ℕ → Option (Fin 2)} (hg : Gen p σ)
    (hf : (cudaStated genObs).Fair (L := p) σ) {N : ℕ} (hN : σ N = none) :
    gen.complete (L := p) σ :=
  gen_complete_of_kick hg (hf.2 id).2.1 hN

/-- **A step of Stream.1** (for every enabled thread and every state whose flag is `true` once
thread `0` has left its first instruction and whose program counters are at most `2`): the step
keeps these three facts and adds one to the sum of the program counters (thread `1` steps only after
thread `0` has exited, so its read returns `true`). -/
theorem stream1_step {s : St} {a : Fin 2} (he : Enabled .stream1 a s)
    (hf : s.pc 0 ≠ 0 → s.flag = true) (h0 : s.pc 0 ≤ 2) (h1 : s.pc 1 ≤ 2) :
    ((step .stream1 a s).pc 0 ≠ 0 → (step .stream1 a s).flag = true) ∧
      (step .stream1 a s).pc 0 ≤ 2 ∧ (step .stream1 a s).pc 1 ≤ 2 ∧
      (step .stream1 a s).pc 0 + (step .stream1 a s).pc 1 = s.pc 0 + s.pc 1 + 1 := by
  obtain ⟨pc, fl⟩ := s
  obtain ⟨he1, he2⟩ := he
  dsimp only at hf h0 h1 he1 he2
  obtain rfl | rfl : a = 0 ∨ a = 1 := (by decide : ∀ a : Fin 2, a = 0 ∨ a = 1) a
  · by_cases hp : pc 0 = 0
    · simp [step, role, St.set, hp]; omega
    · have hfl : fl = true := hf hp
      simp [step, St.set, hp, hfl]; omega
  · have h02 : pc 0 = 2 := he2 0 ⟨rfl, rfl, rfl⟩
    have hfl : fl = true := hf (by simp [h02])
    by_cases hp : pc 1 = 0
    · simp [step, role, St.set, hp, hfl, h02]
    · simp [step, St.set, hp, hfl, h02]; omega

/-- **Stream.1's invariant** (for every generated run of Stream.1, at every step count `i`): once
thread `0` has left its first instruction the flag is `true`; both program counters are at most
`2`; and if the first `i` entries are all steps, the program counters sum to `i`. -/
theorem stream1_inv {σ : ℕ → Option (Fin 2)} (h : Gen .stream1 σ) :
    ∀ i, ((run .stream1 σ i).pc 0 ≠ 0 → (run .stream1 σ i).flag = true) ∧
      (run .stream1 σ i).pc 0 ≤ 2 ∧ (run .stream1 σ i).pc 1 ≤ 2 ∧
      ((∀ j < i, σ j ≠ none) → (run .stream1 σ i).pc 0 + (run .stream1 σ i).pc 1 = i)
  | 0 => ⟨fun h => absurd rfl h, Nat.zero_le _, Nat.zero_le _, fun _ => rfl⟩
  | i + 1 => by
    obtain ⟨hf, h0, h1, hs⟩ := stream1_inv h i
    rcases hσ : σ i with _ | a
    · simp only [run, hσ]
      exact ⟨hf, h0, h1, fun H => absurd hσ (H i (by omega))⟩
    · obtain ⟨g1, g2, g3, g4⟩ := stream1_step (h.2 i a hσ) hf h0 h1
      simp only [run, hσ]
      exact ⟨g1, g2, g3, fun H => by rw [g4, hs fun j hj => H j (by omega)]⟩

/-- **Every generated run of Stream.1 ends by step `4`**: each thread takes at most two steps. -/
theorem stream1_none {σ : ℕ → Option (Fin 2)} (h : Gen .stream1 σ) :
    ∀ i, 4 ≤ i → σ i = none := by
  have h4 : σ 4 = none := by
    by_contra hne
    have hall : ∀ j < 5, σ j ≠ none := fun j hj hj' =>
      hne (h.none_of_le hj' 4 (by omega))
    obtain ⟨-, h0, h1, hs⟩ := stream1_inv h 5
    have := hs hall
    omega
  exact h.none_of_le h4

/-! ## The verdicts -/

/-- **Stream.1 terminates under `cudaStated` over every generated run** (one program, every run
the semantics generates): every maximal run of Stream.1 that is fair under `cudaStated genObs` is
complete. Every run ends by step `4` (`stream1_none`), and a fair run that ends is complete
(`gen_complete_of_none`). -/
theorem stream1_terminates_gen : Terminates genSem (genSpec .stream1) (cudaStated genObs) := by
  refine ⟨trivial, ?_⟩
  rintro L rfl σ hg - hf
  have hg : Gen .stream1 σ := hg
  exact gen_complete_of_none hg hf (stream1_none hg 4 le_rfl)

/-- **A step of Device.0** (for every enabled thread and every state whose program counters are at
most `2` and whose flag is `true` once thread `1`, the producer, has left its store): the step
keeps these facts; a step of thread `1` leaves the flag `true`; and from a `true` flag the step adds
one to the sum of the program counters (thread `0`'s read returns `true`). -/
theorem device0_step {s : St} {a : Fin 2} (he : Enabled .device0 a s) (h0 : s.pc 0 ≤ 2)
    (h1 : s.pc 1 ≤ 2) (hf : s.pc 1 ≠ 0 → s.flag = true) :
    (step .device0 a s).pc 0 ≤ 2 ∧ (step .device0 a s).pc 1 ≤ 2 ∧
      ((step .device0 a s).pc 1 ≠ 0 → (step .device0 a s).flag = true) ∧
      (a = 1 → (step .device0 a s).flag = true) ∧
      (s.flag = true →
        (step .device0 a s).pc 0 + (step .device0 a s).pc 1 = s.pc 0 + s.pc 1 + 1) := by
  obtain ⟨pc, fl⟩ := s
  obtain ⟨he1, -⟩ := he
  dsimp only at h0 h1 hf he1
  obtain rfl | rfl : a = 0 ∨ a = 1 := (by decide : ∀ a : Fin 2, a = 0 ∨ a = 1) a
  · cases fl <;> by_cases hp : pc 0 = 0 <;> simp [step, role, St.set, hp] at hf ⊢ <;> omega
  · cases fl <;> by_cases hp : pc 1 = 0 <;> simp [step, role, St.set, hp] at hf ⊢ <;> omega

/-- **Device.0's invariant** (for every generated run of Device.0, at every step count `i`): both
program counters are at most `2`, and the flag is `true` once thread `1` has left its store. -/
theorem device0_inv {σ : ℕ → Option (Fin 2)} (h : Gen .device0 σ) :
    ∀ i, (run .device0 σ i).pc 0 ≤ 2 ∧ (run .device0 σ i).pc 1 ≤ 2 ∧
      ((run .device0 σ i).pc 1 ≠ 0 → (run .device0 σ i).flag = true)
  | 0 => ⟨Nat.zero_le _, Nat.zero_le _, fun h => absurd rfl h⟩
  | i + 1 => by
    obtain ⟨h0, h1, hf⟩ := device0_inv h i
    rcases hσ : σ i with _ | a
    · simp only [run, hσ]
      exact ⟨h0, h1, hf⟩
    · obtain ⟨g0, g1, gf, -, -⟩ := device0_step (h.2 i a hσ) h0 h1 hf
      simp only [run, hσ]
      exact ⟨g0, g1, gf⟩

/-- **After a `true` flag, every step of an unending Device.0 run moves a thread forward** (for
every generated run of Device.0 without a `none` and every step count `i` at which the flag is
`true`): `k` steps later the flag is still `true` and the program counters sum to `k` more. -/
theorem device0_flag_run {σ : ℕ → Option (Fin 2)} (h : Gen .device0 σ) (hinf : ∀ i, σ i ≠ none)
    {i : ℕ} (hfl : (run .device0 σ i).flag = true) :
    ∀ k, (run .device0 σ (i + k)).flag = true ∧
      (run .device0 σ (i + k)).pc 0 + (run .device0 σ (i + k)).pc 1 =
        (run .device0 σ i).pc 0 + (run .device0 σ i).pc 1 + k
  | 0 => ⟨hfl, rfl⟩
  | k + 1 => by
    obtain ⟨hf', hs⟩ := device0_flag_run h hinf hfl k
    obtain ⟨a, ha⟩ := Option.ne_none_iff_exists'.mp (hinf (i + k))
    obtain ⟨h0, h1, hf⟩ := device0_inv h (i + k)
    obtain ⟨-, -, -, -, gs⟩ := device0_step (h.2 _ a ha) h0 h1 hf
    have e : run .device0 σ (i + (k + 1)) = step .device0 a (run .device0 σ (i + k)) := by
      show run .device0 σ (i + k + 1) = _
      simp only [run, ha]
    rw [e]
    exact ⟨step_flag _ _ hf', by rw [gs hf', hs]; omega⟩

/-- **In an unending Device.0 run, thread `1` never steps** (for every generated run of Device.0
without a `none`): after a step of thread `1` the flag is `true`, and then five more steps would
take the program counters, each at most `2`, to a sum of at least `5`. -/
theorem device0_no_producer {σ : ℕ → Option (Fin 2)} (h : Gen .device0 σ)
    (hinf : ∀ i, σ i ≠ none) (k : ℕ) : σ k ≠ some 1 := by
  intro hk
  obtain ⟨h0, h1, hf⟩ := device0_inv h k
  obtain ⟨-, -, -, g1, -⟩ := device0_step (h.2 k 1 hk) h0 h1 hf
  have hfl : (run .device0 σ (k + 1)).flag = true := by
    simp only [run, hk]
    exact g1 rfl
  obtain ⟨-, hs⟩ := device0_flag_run h hinf hfl 5
  obtain ⟨h0', h1', -⟩ := device0_inv h (k + 1 + 5)
  omega

/-- **Device.0 terminates under `cudaStated` over every generated run** (one program, every run the
semantics generates): every maximal run of Device.0 that is fair under `cudaStated genObs` is
complete. A run that ends is complete (`gen_complete_of_none`). A run that does not end has no step
of thread `1` (`device0_no_producer`), so its first step is thread `0`'s; then thread `0` has
started, so thread `1`, of the same block, is guaranteed (CUDA §5.9.2), and thread fairness asks
that it be infinite, done or blocked, and it is none of these (`run_pc_of_never`). Memory fairness
is not used: memory is sequentially consistent here, so thread `0`'s read after thread `1`'s store
returns `true`. -/
theorem device0_terminates_gen : Terminates genSem (genSpec .device0) (cudaStated genObs) := by
  refine ⟨trivial, ?_⟩
  rintro L rfl σ hg - hf
  have hg : Gen .device0 σ := hg
  by_cases hinf : ∀ i, σ i ≠ none
  · exfalso
    have hnever := device0_no_producer hg hinf
    have h0 : σ 0 = some 0 := by
      obtain ⟨a, ha⟩ := Option.ne_none_iff_exists'.mp (hinf 0)
      have ha1 : a ≠ 1 := fun e => hnever 0 (by rw [ha, e])
      exact ha.trans (congrArg some ((by decide : ∀ a : Fin 2, a ≠ 1 → a = 0) a ha1))
    rcases (hf.2 id).1 1 ⟨trivial, 0, (⟨0, h0⟩ : ∃ i, σ i = some 0), trivial, .inr rfl⟩ with
      hi | ⟨i, hi⟩ | hb
    · exact hi (Set.finite_empty.subset fun k hk => absurd hk (hnever k))
    · rw [run_pc_of_never hnever] at hi
      exact absurd hi (by decide)
    · exact hb
  · obtain ⟨N, hN⟩ := Classical.not_forall.mp hinf
    exact gen_complete_of_none hg hf (not_not.mp hN)

/-- The schedule of `s0Hang`'s generated form: thread `1` steps forever, thread `0` never. -/
def s0Hang : ℕ → Option (Fin 2) := fun _ => some 1

/-- In `s0Hang`, Stream.0's state never changes: thread `1` reads `false` at every step. -/
theorem run_s0Hang : ∀ i, run .stream0 s0Hang i = .init
  | 0 => rfl
  | i + 1 => by simp only [run, s0Hang, run_s0Hang i]; rfl

/-- **Stream.0 hangs under `cudaStated` with a generated witness** (one example): `s0Hang`, in which
thread `1` spins forever on thread `0`'s flag and thread `0`, of another grid, never starts, is a
generated run of Stream.0, maximal (infinite), fair under `cudaStated genObs` (only thread `1` is
guaranteed and it is infinite; it steps after every prefix; no word of Stream.0 is made fair),
neither complete nor killed. -/
theorem stream0_hangs_gen : Hangs genSem (genSpec .stream0) (cudaStated genObs) := by
  refine ⟨.stream0, rfl, s0Hang, ⟨fun _ h => absurd h (by simp [s0Hang]), fun i a h => ?_⟩,
    .inl fun _ => by simp [s0Hang], ⟨fun h => h.elim, fun _ => ⟨?_, ?_, fun h => absurd h
      (by decide), fun _ _ _ => trivial, trivial, fun i a b _ hd => absurd hd.1 (by decide)⟩⟩,
    fun hc => ?_, id⟩
  · rw [run_s0Hang]
    exact ⟨by simp [St.init], fun b hd => absurd hd.1 (by decide)⟩
  · rintro a ⟨-, b, ⟨i, hb⟩, -, hba⟩
    rcases hba with rfl | hg
    · refine .inl ?_
      have : b = 1 := by simpa [s0Hang] using hb.symm
      subst this
      simpa [s0Hang] using Set.infinite_univ (α := ℕ)
    · exact absurd (show Prog.stream0 = Prog.device0 from hg) (by decide)
  · exact fun P _ _ => ⟨P, le_rfl, by simp [s0Hang]⟩
  · obtain ⟨i, hi⟩ := hc 0
    rw [run_s0Hang] at hi
    exact absurd hi (by simp [St.init])

/-- The schedule of the two-flag deadlock's generated form: the threads alternate, thread `0` at
the even steps and thread `1` at the odd ones, forever. -/
def twoFlagRun : ℕ → Option (Fin 2) := fun i => some ⟨i % 2, Nat.mod_lt _ (by decide)⟩

/-- **The two-flag deadlock never changes state** (for every schedule of the two-flag program):
each step is a read of the flag, which nothing writes, so it returns `false`. -/
theorem run_twoFlag_init (σ : ℕ → Option (Fin 2)) : ∀ i, run .twoFlag σ i = .init
  | 0 => rfl
  | i + 1 => by
    rcases hσ : σ i with _ | a
    · simp only [run, hσ]
      exact run_twoFlag_init σ i
    · simp only [run, hσ, run_twoFlag_init σ i]
      fin_cases a <;> rfl

/-- **No run of the two-flag deadlock completes** (for every schedule of the two-flag program):
thread `0` stays at its read. -/
theorem twoFlag_not_complete (σ : ℕ → Option (Fin 2)) : ¬ gen.complete (L := Prog.twoFlag) σ :=
  fun hc => by
    obtain ⟨i, hi⟩ := hc 0
    rw [run_twoFlag_init] at hi
    exact absurd hi (by simp [St.init])

/-- In `twoFlagRun`, the two-flag deadlock's state never changes (`run_twoFlag_init`). -/
theorem run_twoFlag : ∀ i, run .twoFlag twoFlagRun i = .init :=
  run_twoFlag_init twoFlagRun

/-- **The two-flag deadlock hangs under `cudaStated` with a generated witness** (one example):
`twoFlagRun`, in which both threads spin forever on a flag that nothing writes, is a generated run
of the two-flag program, maximal (infinite), fair under `cudaStated genObs` (both threads are
infinite, a device thread steps after every prefix, and no word of the program is made fair),
neither complete nor killed. The design test's "at every option" is not checked: the semantics
has no PTX options. -/
theorem twoFlag_hangs_gen : Hangs genSem (genSpec .twoFlag) (cudaStated genObs) := by
  refine ⟨.twoFlag, rfl, twoFlagRun, ⟨fun _ h => absurd h (by simp [twoFlagRun]),
    fun i a h => ?_⟩, .inl fun _ => by simp [twoFlagRun], ⟨fun h => h.elim, fun _ =>
      ⟨?_, ?_, fun h => absurd h (by decide), fun _ _ _ => trivial, trivial,
        fun i a b _ hd => absurd hd.1 (by decide)⟩⟩, fun hc => ?_, id⟩
  · rw [run_twoFlag]
    exact ⟨by simp [St.init], fun b hd => absurd hd.1 (by decide)⟩
  · intro a _
    refine .inl (Set.infinite_of_forall_exists_gt fun n => ⟨2 * n + 2 + a.val, ?_, by omega⟩)
    change twoFlagRun (2 * n + 2 + a.val) = some a
    simp only [twoFlagRun, Option.some.injEq]
    exact Fin.ext (by have := a.isLt; simp only; omega)
  · exact fun P _ _ => ⟨P, le_rfl, by simp [twoFlagRun]⟩
  · exact twoFlag_not_complete _ hc

/-- `Hangs.not_terminates` at the generated Stream.0: Stream.0 does not terminate under
`cudaStated genObs`. -/
example : ¬ Terminates genSem (genSpec .stream0) (cudaStated genObs) :=
  stream0_hangs_gen.not_terminates

/-- `cudaStated_le_launchOrder` at the generated Stream.1: Stream.1 terminates under
`launchOrder genObs` over every generated run. -/
example : Terminates genSem (genSpec .stream1) (launchOrder genObs) :=
  Terminates.mono (cudaStated_le_launchOrder genObs) stream1_terminates_gen

/-! ## REDESIGN.md 6.1's design tests 2 and 3, and API.3's shape, over generated runs -/

/-- The schedule of design test 2 on the two-flag program: thread `0` takes one step (a read that
returns `false`) and is never scheduled again; thread `1` steps at every later entry. -/
def oneStepRun : ℕ → Option (Fin 2) := fun i => if i = 0 then some 0 else some 1

/-- `oneStepRun` is a generated run of the two-flag program. -/
theorem oneStepRun_gen : Gen .twoFlag oneStepRun := by
  refine ⟨fun i h => absurd h (by unfold oneStepRun; split_ifs <;> simp), fun i a _ => ?_⟩
  rw [run_twoFlag_init]
  exact ⟨by simp [St.init], fun b hd => absurd hd.1 (by decide)⟩

/-- **Starvation after one step is unfair under `cudaStated`** (design test 2, one example):
`oneStepRun` is not fair under `cudaStated genObs`: thread `0` has started, so it is guaranteed,
and it is neither infinite (one step) nor done nor blocked. -/
theorem oneStep_not_fair_gen : ¬ (cudaStated genObs).Fair (L := Prog.twoFlag) oneStepRun := by
  intro hf
  rcases (hf.2 id).1 0 ⟨trivial, 0, (⟨0, by simp [oneStepRun]⟩ : ∃ i, oneStepRun i = some 0),
    trivial, .inl rfl⟩ with hi | ⟨i, hi⟩ | hb
  · refine hi ((Set.finite_singleton 0).subset fun k hk => ?_)
    change oneStepRun k = some 0 at hk
    by_contra hne
    simp [oneStepRun, Set.mem_singleton_iff.not.mp hne] at hk
  · rw [run_twoFlag_init] at hi
    exact absurd hi (by simp [St.init])
  · exact hb

/-- **Starvation after one step is a fair hang under `vulkanModel`** (design test 2, one example):
`oneStepRun` is a generated run of the two-flag program, maximal (infinite), fair under
`vulkanModel` (no agent is guaranteed, there is no kick or memory fairness, and minimal progress
holds of an infinite run), neither complete nor killed. -/
theorem oneStep_hangs_vulkan_gen : Hangs genSem (genSpec .twoFlag) vulkanModel :=
  ⟨.twoFlag, rfl, oneStepRun, oneStepRun_gen,
    .inl fun i => by unfold oneStepRun; split_ifs <;> simp,
    ⟨fun h => (h : False).elim, fun _ => ⟨fun _ h => (h : False).elim,
      fun _ h => (h : False).elim, fun _ => .inl fun i => by unfold oneStepRun; split_ifs <;> simp,
      fun _ _ h => (h : False).elim, trivial⟩⟩,
    twoFlag_not_complete _, id⟩

/-- The schedule of design test 3 on Stream.0: thread `0` stores and exits in two steps, and the
run ends; thread `1`, of the other grid, never starts. -/
def ctaRun : ℕ → Option (Fin 2) := fun i => if i < 2 then some 0 else none

/-- Thread `1` has no step in `ctaRun`. -/
theorem ctaRun_never1 : ∀ k, ctaRun k ≠ some 1 := fun k => by
  unfold ctaRun
  split_ifs <;> simp

/-- `ctaRun` is a generated run of Stream.0. -/
theorem ctaRun_gen : Gen .stream0 ctaRun := by
  refine ⟨fun i h => ?_, fun i a h => ?_⟩
  · have hi : ¬ i < 2 := fun hi => by simp [ctaRun, hi] at h
    simp [ctaRun]
    omega
  · have hi : i < 2 := by
      by_contra hne
      simp [ctaRun, hne] at h
    have h0 : ctaRun i = some 0 := by simp [ctaRun, hi]
    obtain rfl : a = 0 := Option.some.inj (h.symm.trans h0)
    refine ⟨?_, fun b hd => absurd hd.1 (by decide)⟩
    rcases (by omega : i = 0 ∨ i = 1) with rfl | rfl <;> decide

/-- **The completed-CTA kick, maximal** (design test 3, one example): `ctaRun` is maximal: it is
finite and no thread is runnable (thread `0` has exited and thread `1` has not started). -/
theorem ctaKick_maximal_gen : ExecSpace.Exec.Maximal (S := gen) (L := Prog.stream0) ctaRun := by
  refine .inr (.inr fun a hr => ?_)
  obtain ⟨⟨i, hi⟩, -, hd, -⟩ := hr
  have hi2 : i < 2 := by
    by_contra hne
    simp [ctaRun, hne] at hi
  obtain rfl : a = 0 := Option.some.inj (hi.symm.trans (by simp [ctaRun, hi2]))
  exact hd (⟨2, by decide⟩ : ∃ i, (run .stream0 ctaRun i).pc 0 = 2)

/-- **The completed-CTA kick under a waiting host is no `Hangs` witness** (design test 3, one
example): `ctaRun` is not fair under `cudaStated genObs`: it ends, so a fair `ctaRun` would be
complete (`gen_complete_of_none`), and thread `1` never exits. -/
theorem ctaKick_not_fair_gen : ¬ (cudaStated genObs).Fair (L := Prog.stream0) ctaRun := fun hf => by
  obtain ⟨i, hi⟩ := gen_complete_of_none ctaRun_gen hf (N := 2) (by decide) 1
  rw [run_pc_of_never ctaRun_never1] at hi
  exact absurd hi (by decide)

/-- The observations `genObs` with a host that makes no synchronizing call, or makes one that
returns (a query): no call is pending at any prefix, so HOST-WAIT holds nowhere. -/
abbrev genObsNoHost : CudaObs gen := { genObs with waiting := fun _ _ => False }

/-- **The completed-CTA kick without a host call is a fair hang** (design test 3, one example):
`ctaRun` is a generated run of Stream.0, maximal, fair under `cudaStated genObsNoHost` (thread `0`,
the only guaranteed thread, has exited, and no kick is in force), neither complete nor killed. -/
theorem ctaNoHost_hangs_gen : Hangs genSem (genSpec .stream0) (cudaStated genObsNoHost) := by
  refine ⟨.stream0, rfl, ctaRun, ctaRun_gen, ctaKick_maximal_gen, ⟨fun h => (h : False).elim,
    fun _ => ⟨?_, fun _ hk _ => ?_, fun h => absurd h (by decide), fun _ _ _ => trivial, trivial,
      gen_depsKept ctaRun_gen⟩⟩, fun hc => ?_, id⟩
  · rintro a ⟨-, b, ⟨i, hb⟩, -, hba⟩
    have hi2 : i < 2 := by
      by_contra hne
      simp [ctaRun, hne] at hb
    obtain rfl : b = 0 := Option.some.inj (hb.symm.trans (by simp [ctaRun, hi2]))
    rcases hba with rfl | hg
    · exact .inr (.inl (⟨2, by decide⟩ : ∃ i, (run .stream0 ctaRun i).pc 0 = 2))
    · exact absurd (show Prog.stream0 = Prog.device0 from hg) (by decide)
  · obtain ⟨-, h | h⟩ := hk <;> exact (h : False).elim
  · obtain ⟨i, hi⟩ := hc 1
    rw [run_pc_of_never ctaRun_never1] at hi
    exact absurd hi (by decide)

/-- **API.3's shape: with no pending host call, the empty run is a fair hang** (for every program):
the schedule with no step is a generated run of `p`, maximal (no thread has started, so none is
runnable), fair under `cudaStated genObsNoHost` (nothing is guaranteed before a thread starts, and
no kick is in force), neither complete nor killed. The host's spin of API.3 is not a step of this
semantics: the host is not modeled, only the absence of its pending call. -/
theorem noHost_empty_hangs (p : Prog) : Hangs genSem (genSpec p) (cudaStated genObsNoHost) := by
  refine ⟨p, rfl, fun _ => none, ⟨fun _ _ => rfl, fun _ _ h => by simp at h⟩,
    .inr (.inr fun a hr => ?_), ⟨fun h => (h : False).elim, fun _ => ⟨?_, fun _ hk _ => ?_,
      fun h => absurd h (by decide), fun _ _ _ => trivial, trivial, fun _ _ _ h _ => by simp at h⟩⟩,
    fun hc => ?_, id⟩
  · obtain ⟨⟨i, hi⟩, -⟩ := hr
    simp at hi
  · rintro a ⟨-, b, ⟨i, hb⟩, -, -⟩
    simp at hb
  · obtain ⟨-, h | h⟩ := hk <;> exact (h : False).elim
  · obtain ⟨i, hi⟩ := hc 0
    rw [run_pc_of_never fun _ => by simp] at hi
    exact absurd hi (by decide)

/-- `noHost_empty_hangs` at Device.0: without a pending host call, Device.0 does not terminate under
`cudaStated` (it does with one, `device0_terminates_gen`). -/
example : ¬ Terminates genSem (genSpec .device0) (cudaStated genObsNoHost) :=
  (noHost_empty_hangs .device0).not_terminates

/-- `noHost_empty_hangs` at Stream.1. -/
example : Hangs genSem (genSpec .stream1) (cudaStated genObsNoHost) :=
  noHost_empty_hangs .stream1

/-- `twoFlag_not_complete` at `oneStepRun`. -/
example : ¬ gen.complete (L := Prog.twoFlag) oneStepRun := twoFlag_not_complete _

/-- `run_pc_of_never` at `s0Hang`: thread `0` of Stream.0, which never steps, stays at its store. -/
example : ∀ i, (run .stream0 s0Hang i).pc 0 = 0 :=
  run_pc_of_never fun k => by simp [s0Hang]

/-- `run_pc_of_never` at the empty schedule of Device.0: thread `1` stays at its store. -/
example : ∀ i, (run .device0 (fun _ => none) i).pc 1 = 0 :=
  run_pc_of_never fun _ => by simp

/-! ## Stale reads: memory fairness read off the run

A weak run adds to each step whether a read in it returns the flag's current value or its initial
`false` (a stale read). Then `co ∪ fr` on the flag being prefix-finite is read off the run
(`wgen.coFrFinite`): when a store has happened, only finitely many reads return `false`, each of
which is `fr`-before the store; and Device.0's termination uses memory fairness. -/

/-- One step of thread `a` of `p` from `s` in which a read returns the flag's current value when
`f` is `true` and `false` when `f` is `false`: as `step`, except that a consumer reads
`s.flag && f`. -/
def wstep (p : Prog) (a : Fin 2) (f : Bool) (s : St) : St :=
  if s.pc a = 0 then
    match role p a with
    | .producer => ⟨s.set a 1, true⟩
    | .consumer => if s.flag && f then ⟨s.set a 1, s.flag⟩ else s
  else ⟨s.set a 2, s.flag⟩

/-- The state of `p` after the first `i` entries of the weak schedule `τ`: each `some (a, f)` is a
step of `a` whose read, if any, returns the current value when `f` is `true`; each `none` none. -/
def wrun (p : Prog) (τ : ℕ → Option (Fin 2 × Bool)) : ℕ → St
  | 0 => .init
  | i + 1 => match τ i with
    | none => wrun p τ i
    | some (a, f) => wstep p a f (wrun p τ i)

/-- **The generated weak runs of `p`**: the weak schedules in which no step follows a `none`,
every step is of an enabled thread, and a step of a thread that depends on another reads the
current value (the stream order makes the other thread's store happen before the read). -/
def WGen (p : Prog) (τ : ℕ → Option (Fin 2 × Bool)) : Prop :=
  (∀ i, τ i = none → τ (i + 1) = none) ∧
    ∀ i a f, τ i = some (a, f) → Enabled p a (wrun p τ i) ∧ ∀ b, deps p a b → f = true

/-- The `i`-th entry of `τ` is a read of the flag that returns `false`: a step of a consumer at
its read that does not return `true` (stale, or before any store). -/
def IsInitRead (p : Prog) (τ : ℕ → Option (Fin 2 × Bool)) (i : ℕ) : Prop :=
  ∃ a f, τ i = some (a, f) ∧ role p a = .consumer ∧ (wrun p τ i).pc a = 0 ∧
    ¬ (f = true ∧ (wrun p τ i).flag = true)

/-- **A weak step leaves the other thread's program counter** (for every program, thread, read
outcome, state and other thread `b`). -/
theorem wstep_pc_ne (p : Prog) {a b : Fin 2} (h : b ≠ a) (f : Bool) (s : St) :
    (wstep p a f s).pc b = s.pc b := by
  unfold wstep
  split <;> (try split) <;> (try split) <;> simp [St.set, h]

/-- **A thread that has not stepped is at its first instruction** (for every program, weak
schedule, thread `b` and number `n` of entries without a step of `b`): after each `i ≤ n` entries,
`b`'s program counter is `0`. -/
theorem wrun_pc_of_before {p : Prog} {τ : ℕ → Option (Fin 2 × Bool)} {b : Fin 2} {n : ℕ}
    (hb : ∀ k < n, ∀ f, τ k ≠ some (b, f)) : ∀ i ≤ n, (wrun p τ i).pc b = 0
  | 0, _ => rfl
  | i + 1, hi => by
    rcases hτ : τ i with _ | ⟨a, f⟩
    · simp only [wrun, hτ]
      exact wrun_pc_of_before hb i (by omega)
    · have hab : b ≠ a := fun e => hb i (by omega) f (by rw [hτ, e])
      simp only [wrun, hτ]
      rw [wstep_pc_ne p hab]
      exact wrun_pc_of_before hb i (by omega)

/-- **A thread that never steps stays at its first instruction** (for every program, weak
schedule and thread `b` without a step in it), `wrun_pc_of_before` at every `n`. -/
theorem wrun_pc_of_never {p : Prog} {τ : ℕ → Option (Fin 2 × Bool)} {b : Fin 2}
    (hb : ∀ k f, τ k ≠ some (b, f)) (i : ℕ) : (wrun p τ i).pc b = 0 :=
  wrun_pc_of_before (n := i) (fun k _ f => hb k f) i le_rfl

/-- **A thread that steps has a step at its first instruction** (for every program, weak schedule
and thread `b` with a step): its first step finds it at program counter `0`. -/
theorem exists_step_pc_zero {p : Prog} {τ : ℕ → Option (Fin 2 × Bool)} {b : Fin 2}
    (h : ∃ i f, τ i = some (b, f)) : ∃ i f, τ i = some (b, f) ∧ (wrun p τ i).pc b = 0 := by
  classical
  obtain ⟨f, hf⟩ := Nat.find_spec h
  exact ⟨Nat.find h, f, hf,
    wrun_pc_of_before (fun k hk g hg => Nat.find_min h hk ⟨g, hg⟩) _ le_rfl⟩

/-- **The execution space of the generated weak runs**: as `gen`, over weak schedules, except that
`co ∪ fr` on the flag is prefix-finite exactly when, if the flag is ever `true` (a store has
happened), only finitely many reads return `false` (each is `fr`-before the store; with no store
`co ∪ fr` is empty), and the class of the flag is its program together with whether thread `1`
has stepped (Device.0's producer, whose store the same-block rule asks, `wObs`). Its
events are the steps of the schedule (R107-M2: before, none), each reached, of the thread that
takes it; a producer's step at its first instruction stores the flag and a consumer's step at its
read reads it, by device-scope atomics (the flag is the guide's atomic object); the launch places
the two threads of Device.0 in one CTA. As `gen`, it admits every run numerically (audit GPU-05's
rest: its steps are accesses and exits, with no float event for a decoding to judge). -/
noncomputable abbrev wgen : ExecSpace where
  Launch := Prog
  Agent := Fin 2
  Exec _ := ℕ → Option (Fin 2 × Bool)
  started τ a := ∃ i f, τ i = some (a, f)
  done {p} τ a := ∃ i, (wrun p τ i).pc a = 2
  infinite τ a := {i | ∃ f, τ i = some (a, f)}.Infinite
  blocked _ _ := False
  launchable {p} τ a := (¬ ∃ i f, τ i = some (a, f)) ∧ ∀ b, deps p a b → ∃ i, (wrun p τ i).pc b = 2
  infiniteRun τ := ∀ i, τ i ≠ none
  killed _ := False
  complete {p} τ := ∀ a, ∃ i, (wrun p τ i).pc a = 2
  mixedSize _ := False
  frozenKept _ := True
  fault _ _ := False
  countedSteps τ := {i | τ i ≠ none}.encard
  resClosed _ := True
  Prefix _ := ℕ
  prefixRunnable {p τ} i a := (∃ j < i, ∃ f, τ j = some (a, f)) ∧ (wrun p τ i).pc a ≠ 2
  prefixLaunchable {p τ} i a :=
    (¬ ∃ j < i, ∃ f, τ j = some (a, f)) ∧ ∀ b, deps p a b → (wrun p τ i).pc b = 2
  device _ := True
  deviceStepAfter {_ τ} i := ∃ j, i ≤ j ∧ τ j ≠ none
  Word := Unit
  WordClass := Prog × Prop
  awaited {p} τ _ := ∃ i a f, τ i = some (a, f) ∧ role p a = .consumer ∧ (wrun p τ i).pc a = 0
  memKind _ _ := .device
  wordClass {p} τ _ := (p, ∃ i f, τ i = some (1, f))
  coFrFinite {p} τ _ := (∃ i, (wrun p τ i).flag = true) → {i | IsInitRead p τ i}.Finite
  admissible _ _ := True
  Ev τ := {i // τ i ≠ none}
  Loc := Unit
  Conflict _ _ _ _ := False
  PartialOverlap _ _ _ := False
  evAgent {_ τ} e := (τ e.1).map Prod.fst
  evReached _ := True
  evStores {p τ} e _ := ∃ a f, τ e.1 = some (a, f) ∧ role p a = .producer ∧ (wrun p τ e.1).pc a = 0
  evAwaits {p τ} e _ := ∃ a f, τ e.1 = some (a, f) ∧ role p a = .consumer ∧ (wrun p τ e.1).pc a = 0
  sameBlock p _ _ := p = .device0

/-- The observations of the generated weak runs: those of `genObs`, read off the weak run (no
word is taken to meet R-MEMFAIR-XCTA's condition), except that the flag of Device.0 is a
same-block device-scope atomic on a non-automatic object once thread `1` has stepped
(`blockAtomic`), whose hand-off `blockAtomic_meets` finds on `wgen`'s events
(R107-M2): thread `1`'s first step, its store (`exists_step_pc_zero`), and the awaiting read. The
two threads are in one CTA in Device.0 (`sameCta`). Its cross-CTA store and waiter observations
(`xctaStore`, `waiter`), which R-MEMFAIR-XCTA alone reads, are `False`. -/
abbrev wObs : CudaObs wgen where
  group p _ _ := p = .device0
  group_equivalence _ := equivalence_eq_or (fun h => h) fun h _ => h
  before p a b := p = .stream0 ∧ a = 0 ∧ b = 1
  waiting {p} τ _ := ¬ ∀ a, ∃ i, (wrun p τ i).pc a = 2
  polling _ _ := False
  alone _ := True
  hostCFP _ := True
  depsKept {p} τ := ∀ i a f b, τ i = some (a, f) → deps p a b → (wrun p τ i).pc b = 2
  deps := deps
  idLt p a b := p ≠ .device0 ∧ a = 0 ∧ b = 1
  reverseDispatch _ := False
  blockAtomic c := c.1 = .device0 ∧ c.2
  crossProxy _ := False
  special _ := False
  sameCta p _ _ := p = .device0
  xctaStore _ _ _ := False
  waiter _ _ _ := False
  xctaWord _ := False
  xctaWord_meets _ _ _ h := False.elim h
  automatic _ _ := False
  xctaWord_static _ _ _ h := False.elim h
  blockAtomic_static _ _ _ _ h := h
  blockAtomic_meets {p} τ _ hx hb := by
    obtain ⟨i, a, f, hi, hr, hp⟩ := hx
    obtain ⟨hp0, h1⟩ := hb
    have hp0 : p = .device0 := hp0
    subst hp0
    obtain ⟨j, g, hj, hj0⟩ := exists_step_pc_zero (p := .device0) h1
    exact ⟨⟨j, by simp [hj]⟩, ⟨i, by simp [hi]⟩, 1, a, trivial, trivial, by simp [hj],
      by simp [hi], trivial, trivial, ⟨1, g, hj, rfl, hj0⟩, ⟨a, f, hi, hr, hp⟩, rfl⟩

/-- The generated weak semantics: the executions of `p` are its generated weak runs. -/
abbrev wSem : Semantics wgen :=
  { execs := fun p => {τ | WGen p τ}, Race := fun _ => False,
    rule := fun _ =>
      ⟨FloatLib.Floats.Formats.BinaryInterchange.FloatFormat.binary32, .unspecified⟩ }

/-- The specification of the program `p` over weak runs, as `genSpec p`. -/
abbrev wSpec (p : Prog) : Spec wgen :=
  { admits := {L | L = p}, Meets := fun _ _ => True, blockingOnly := False, bound := fun _ => 0 }

/-- **A generated weak run stays ended** (for every program and generated weak run). -/
theorem WGen.none_of_le {p : Prog} {τ : ℕ → Option (Fin 2 × Bool)} (h : WGen p τ) {i : ℕ}
    (hi : τ i = none) : ∀ k, i ≤ k → τ k = none := by
  intro k hk
  induction k, hk using Nat.le_induction with
  | base => exact hi
  | succ k _ ih => exact h.1 k ih

/-- **The state after a step** (for every program, weak schedule and entry `τ i = some (a, f)`):
the state after `i + 1` entries is `wstep p a f` of the state after `i`. -/
theorem wrun_some {p : Prog} {τ : ℕ → Option (Fin 2 × Bool)} {i : ℕ} {a : Fin 2} {f : Bool}
    (h : τ i = some (a, f)) : wrun p τ (i + 1) = wstep p a f (wrun p τ i) := by
  simp only [wrun, h]

/-- **A weak step keeps a `true` flag** (for every program, thread, read outcome and state). -/
theorem wstep_flag (p : Prog) (a : Fin 2) (f : Bool) {s : St} (h : s.flag = true) :
    (wstep p a f s).flag = true := by
  unfold wstep
  split <;> (try split) <;> (try split) <;> simp [h]

/-- **A `true` flag stays `true`** (for every program, weak schedule and step count `i`). -/
theorem wrun_flag_mono (p : Prog) (τ : ℕ → Option (Fin 2 × Bool)) {i : ℕ}
    (h : (wrun p τ i).flag = true) : ∀ j, (wrun p τ (i + j)).flag = true
  | 0 => h
  | j + 1 => by
    show (wrun p τ (i + j + 1)).flag = true
    rcases hτ : τ (i + j) with _ | ⟨a, f⟩
    · simp only [wrun, hτ]
      exact wrun_flag_mono p τ h j
    · simp only [wrun, hτ]
      exact wstep_flag p a f (wrun_flag_mono p τ h j)

/-- **A fair weak run that ends is complete** (for every program and every generated weak run
with an entry `τ N = none`), as `gen_complete_of_none`. -/
theorem wgen_complete_of_none {p : Prog} {τ : ℕ → Option (Fin 2 × Bool)} (hg : WGen p τ)
    (hf : (cudaStated wObs).Fair (L := p) τ) {N : ℕ} (hN : τ N = none) :
    wgen.complete (L := p) τ := by
  by_contra hc
  have hk := (hf.2 id).2.1 N ⟨trivial, .inl hc⟩
  have hn : ∀ a, ¬ (wgen.prefixRunnable (L := p) (X := τ) N a ∨
      wgen.prefixLaunchable (L := p) (X := τ) N a) := fun a ha => by
    obtain ⟨j, hj, hj'⟩ := hk ⟨a, trivial, ha⟩
    exact hj' (hg.none_of_le hN j hj)
  have hdone : ∀ a, (∀ b, deps p a b → (wrun p τ N).pc b = 2) → (wrun p τ N).pc a = 2 :=
    fun a hd => by
      by_contra ha
      by_cases hs : ∃ j < N, ∃ f, τ j = some (a, f)
      · exact hn a (.inl ⟨hs, ha⟩)
      · exact hn a (.inr ⟨hs, hd⟩)
  have h0 : (wrun p τ N).pc 0 = 2 := hdone 0 fun b ⟨_, h, _⟩ => absurd h (by decide)
  have h1 : (wrun p τ N).pc 1 = 2 := hdone 1 fun b ⟨_, _, hb⟩ => hb ▸ h0
  exact hc fun a => ⟨N, by fin_cases a; exacts [h0, h1]⟩

/-- **A weak step of Device.0** (for every enabled thread, read outcome `f` and state whose program
counters are at most `2` and whose flag is `true` once thread `1` has left its store): the step
keeps these facts; a step of thread `1` leaves the flag `true`; and from a `true` flag, unless the
step is thread `0`'s read with a stale outcome, it adds one to the sum of the program counters. -/
theorem wdevice0_step {s : St} {a : Fin 2} {f : Bool} (he : Enabled .device0 a s)
    (h0 : s.pc 0 ≤ 2) (h1 : s.pc 1 ≤ 2) (hf : s.pc 1 ≠ 0 → s.flag = true) :
    (wstep .device0 a f s).pc 0 ≤ 2 ∧ (wstep .device0 a f s).pc 1 ≤ 2 ∧
      ((wstep .device0 a f s).pc 1 ≠ 0 → (wstep .device0 a f s).flag = true) ∧
      (a = 1 → (wstep .device0 a f s).flag = true) ∧
      (s.flag = true → (a = 0 → s.pc 0 = 0 → f = true) →
        (wstep .device0 a f s).pc 0 + (wstep .device0 a f s).pc 1 = s.pc 0 + s.pc 1 + 1) := by
  obtain ⟨pc, fl⟩ := s
  obtain ⟨he1, -⟩ := he
  dsimp only at h0 h1 hf he1
  obtain rfl | rfl : a = 0 ∨ a = 1 := (by decide : ∀ a : Fin 2, a = 0 ∨ a = 1) a
  · cases fl <;> cases f <;> by_cases hp : pc 0 = 0 <;>
      simp [wstep, role, St.set, hp] at hf ⊢ <;> omega
  · cases fl <;> cases f <;> by_cases hp : pc 1 = 0 <;>
      simp [wstep, role, St.set, hp] at hf ⊢ <;> omega

/-- **Device.0's invariant over weak runs** (for every generated weak run of Device.0, at every
step count): both program counters are at most `2`, and the flag is `true` once thread `1` has
left its store. -/
theorem wdevice0_inv {τ : ℕ → Option (Fin 2 × Bool)} (h : WGen .device0 τ) :
    ∀ i, (wrun .device0 τ i).pc 0 ≤ 2 ∧ (wrun .device0 τ i).pc 1 ≤ 2 ∧
      ((wrun .device0 τ i).pc 1 ≠ 0 → (wrun .device0 τ i).flag = true)
  | 0 => ⟨Nat.zero_le _, Nat.zero_le _, fun h => absurd rfl h⟩
  | i + 1 => by
    obtain ⟨h0, h1, hf⟩ := wdevice0_inv h i
    rcases hτ : τ i with _ | ⟨a, f⟩
    · simp only [wrun, hτ]
      exact ⟨h0, h1, hf⟩
    · obtain ⟨g0, g1, gf, -, -⟩ := wdevice0_step (f := f) (h.2 i a f hτ).1 h0 h1 hf
      simp only [wrun, hτ]
      exact ⟨g0, g1, gf⟩

/-- **After a `true` flag and the last read of `false`, every step of an unending weak Device.0 run
moves a thread forward** (for every generated weak run of Device.0 without a `none` and every step
count `i` at which the flag is `true` and after which no read returns `false`): `k` steps later the
program counters sum to `k` more. -/
theorem wdevice0_flag_run {τ : ℕ → Option (Fin 2 × Bool)} (h : WGen .device0 τ)
    (hinf : ∀ i, τ i ≠ none) {i : ℕ} (hfl : (wrun .device0 τ i).flag = true)
    (hb : ∀ j, i ≤ j → ¬ IsInitRead .device0 τ j) :
    ∀ k, (wrun .device0 τ (i + k)).pc 0 + (wrun .device0 τ (i + k)).pc 1 =
        (wrun .device0 τ i).pc 0 + (wrun .device0 τ i).pc 1 + k
  | 0 => rfl
  | k + 1 => by
    have hs := wdevice0_flag_run h hinf hfl hb k
    obtain ⟨⟨a, f⟩, ha⟩ := Option.ne_none_iff_exists'.mp (hinf (i + k))
    obtain ⟨h0, h1, hf⟩ := wdevice0_inv h (i + k)
    obtain ⟨-, -, -, -, gs⟩ := wdevice0_step (f := f) (h.2 _ a f ha).1 h0 h1 hf
    have hc : a = 0 → (wrun .device0 τ (i + k)).pc 0 = 0 → f = true := by
      rintro rfl hp
      by_contra hf'
      exact hb (i + k) (by omega) ⟨0, f, ha, rfl, hp, fun h => hf' h.1⟩
    have e : wrun .device0 τ (i + (k + 1)) = wstep .device0 a f (wrun .device0 τ (i + k)) := by
      show wrun .device0 τ (i + k + 1) = _
      simp only [wrun, ha]
    rw [e, gs (wrun_flag_mono _ τ hfl k) hc, hs]
    omega

/-- **Device.0 terminates under `cudaStated` over every generated weak run** (one program, every
weak run the semantics generates): every maximal weak run of Device.0 that is fair under
`cudaStated wObs` is complete. A run that ends is complete (`wgen_complete_of_none`). In a run
that does not end, if thread `1` never steps, thread fairness of the same-block guarantee is
contradicted as in `device0_terminates_gen`; if it steps, the flag is `true` from then on, and
memory fairness (the flag is a same-block device-scope atomic of Device.0 once thread `1` has
stepped, `wObs`) leaves only finitely many
reads returning `false`, so after them every step moves a thread forward, and five steps would
take the program counters, each at most `2`, to a sum of at least `5`. -/
theorem wdevice0_terminates : Terminates wSem (wSpec .device0) (cudaStated wObs) := by
  refine ⟨trivial, ?_⟩
  rintro L rfl τ hg - hf
  have hg : WGen .device0 τ := hg
  by_cases hinf : ∀ i, τ i ≠ none
  · exfalso
    by_cases h1 : ∃ k f, τ k = some (1, f)
    · obtain ⟨k, f, hk⟩ := h1
      obtain ⟨h0, h1', hf'⟩ := wdevice0_inv hg k
      obtain ⟨-, -, -, g1, -⟩ := wdevice0_step (f := f) (hg.2 k 1 f hk).1 h0 h1' hf'
      have hfl : (wrun .device0 τ (k + 1)).flag = true := by
        simp only [wrun, hk]
        exact g1 rfl
      have hfin : {i | IsInitRead .device0 τ i}.Finite := by
        by_cases haw : wgen.awaited (L := Prog.device0) τ ()
        · exact (hf.2 id).2.2.2.1 () haw (.inl ⟨rfl, k, f, hk⟩) ⟨k + 1, hfl⟩
        · refine Set.finite_empty.subset fun i hi => ?_
          obtain ⟨a, f, ha, hr, hp, -⟩ := hi
          exact (haw ⟨i, a, f, ha, hr, hp⟩).elim
      obtain ⟨M, hM⟩ := hfin.bddAbove
      have hb : ∀ j, k + 1 + (M + 1) ≤ j → ¬ IsInitRead .device0 τ j := fun j hj hj' => by
        have := hM hj'
        omega
      have hs := wdevice0_flag_run hg hinf (wrun_flag_mono _ τ hfl (M + 1)) hb 5
      obtain ⟨h0', h1'', -⟩ := wdevice0_inv hg (k + 1 + (M + 1) + 5)
      omega
    · have hnever : ∀ k f, τ k ≠ some (1, f) := fun k f hk => h1 ⟨k, f, hk⟩
      obtain ⟨⟨a, f⟩, ha⟩ := Option.ne_none_iff_exists'.mp (hinf 0)
      have ha1 : a ≠ 1 := fun e => hnever 0 f (by rw [ha, e])
      obtain rfl : a = 0 := (by decide : ∀ a : Fin 2, a ≠ 1 → a = 0) a ha1
      rcases (hf.2 id).1 1 ⟨trivial, 0, (⟨0, f, ha⟩ : ∃ i f, τ i = some (0, f)), trivial, .inr rfl⟩ with
        hi | ⟨i, hi⟩ | hb
      · refine hi (Set.finite_empty.subset fun k hk => ?_)
        obtain ⟨f, hf⟩ := hk
        exact (hnever k f hf).elim
      · rw [wrun_pc_of_never hnever] at hi
        exact absurd hi (by decide)
      · exact hb
  · obtain ⟨N, hN⟩ := Classical.not_forall.mp hinf
    exact wgen_complete_of_none hg hf (not_not.mp hN)

/-- The weak schedule of `s0Miss`'s generated form: thread `0` stores and exits in two steps, then
thread `1` reads forever and every read is stale. -/
def s0MissRun (i : ℕ) : Option (Fin 2 × Bool) := if i < 2 then some (0, true) else some (1, false)

/-- In `s0MissRun`, from step `2` on, thread `0` has exited, thread `1` is at its read, and the
flag is `true`. -/
theorem wrun_s0Miss : ∀ j, (wrun .stream0 s0MissRun (j + 2)).pc 0 = 2 ∧
    (wrun .stream0 s0MissRun (j + 2)).pc 1 = 0 ∧ (wrun .stream0 s0MissRun (j + 2)).flag = true
  | 0 => by decide
  | j + 1 => by
    obtain ⟨h0, h1, hf⟩ := wrun_s0Miss j
    rw [show j + 1 + 2 = j + 2 + 1 by omega,
      wrun_some (show s0MissRun (j + 2) = some (1, false) by simp [s0MissRun])]
    generalize wrun .stream0 s0MissRun (j + 2) = s at h0 h1 hf
    simp [wstep, role, h0, h1, hf]

/-- In `s0MissRun`, thread `1` never leaves its read. -/
theorem s0Miss_pc1 : ∀ i, (wrun .stream0 s0MissRun i).pc 1 = 0
  | 0 => rfl
  | 1 => by decide
  | j + 2 => (wrun_s0Miss j).2.1

/-- `s0MissRun` is a generated weak run of Stream.0. -/
theorem s0MissRun_gen : WGen .stream0 s0MissRun := by
  refine ⟨fun i h => absurd h (by unfold s0MissRun; split_ifs <;> simp), fun i a f h => ?_⟩
  by_cases hi : i < 2
  · have e : s0MissRun i = some (0, true) := by rw [s0MissRun, ite_eq_left hi]
    obtain rfl : a = 0 := congrArg Prod.fst (Option.some.inj (h.symm.trans e))
    refine ⟨⟨?_, fun b hd => absurd hd.1 (by decide)⟩, fun b hd => absurd hd.1 (by decide)⟩
    rcases (by omega : i = 0 ∨ i = 1) with rfl | rfl <;> decide
  · obtain ⟨j, rfl⟩ : ∃ j, i = j + 2 := ⟨i - 2, by omega⟩
    have e : s0MissRun (j + 2) = some (1, false) := by rw [s0MissRun, ite_eq_right hi]
    obtain rfl : a = 1 := congrArg Prod.fst (Option.some.inj (h.symm.trans e))
    exact ⟨⟨by rw [(wrun_s0Miss j).2.1]; decide, fun b hd => absurd hd.1 (by decide)⟩,
      fun b hd => absurd hd.1 (by decide)⟩

/-- **`co ∪ fr` is not prefix-finite in `s0MissRun`** (one example), as read off the run: the flag
is `true` from step `2` on, and every later read returns `false`. -/
theorem s0Miss_not_coFrFinite : ¬ wgen.coFrFinite (L := Prog.stream0) s0MissRun () := by
  intro h
  refine (h ⟨2, (wrun_s0Miss 0).2.2⟩).not_infinite
    (Set.infinite_of_forall_exists_gt fun n => ⟨n + 2, ?_, by omega⟩)
  show IsInitRead .stream0 s0MissRun (n + 2)
  refine ⟨1, false, by rw [s0MissRun, ite_eq_right (by omega)], by decide, (wrun_s0Miss n).2.1, ?_⟩
  exact fun h => absurd h.1 (by decide)

/-- **Stream.0 hangs under `cudaStated` with a generated stale-read witness** (one example):
`s0MissRun`, in which thread `0` stores and exits and thread `1`, of another grid, reads `false`
forever, is a generated weak run of Stream.0, maximal (infinite), fair under `cudaStated wObs`
(thread `0` is done and thread `1` infinite; a device thread steps after every prefix; the flag of
Stream.0 is not made fair, so `s0Miss_not_coFrFinite` is allowed), neither complete nor
killed. -/
theorem s0Miss_hangs_w : Hangs wSem (wSpec .stream0) (cudaStated wObs) := by
  refine ⟨.stream0, rfl, s0MissRun, s0MissRun_gen, .inl fun i => ?_, ⟨fun h => (h : False).elim,
    fun _ => ⟨?_, fun P _ _ => ⟨P, le_rfl, ?_⟩, fun h => absurd h (by decide), fun _ _ h => ?_,
      trivial, fun i a f b _ hd => absurd hd.1 (by decide)⟩⟩, fun hc => ?_, id⟩
  · unfold s0MissRun
    split_ifs <;> simp
  · rintro a ⟨-, b, ⟨i, f, hb⟩, -, hba⟩
    rcases hba with rfl | hg
    · by_cases hi : i < 2
      · have e : s0MissRun i = some (0, true) := by rw [s0MissRun, ite_eq_left hi]
        obtain rfl : b = 0 := congrArg Prod.fst (Option.some.inj (hb.symm.trans e))
        exact .inr (.inl (⟨2, (wrun_s0Miss 0).1⟩ : ∃ i, (wrun .stream0 s0MissRun i).pc 0 = 2))
      · have e : s0MissRun i = some (1, false) := by rw [s0MissRun, ite_eq_right hi]
        obtain rfl : b = 1 := congrArg Prod.fst (Option.some.inj (hb.symm.trans e))
        refine .inl (Set.infinite_of_forall_exists_gt fun n => ⟨n + 2, ?_, by omega⟩)
        show ∃ f, s0MissRun (n + 2) = some (1, f)
        exact ⟨false, by rw [s0MissRun, ite_eq_right (by omega)]⟩
    · exact absurd (show Prog.stream0 = Prog.device0 from hg) (by decide)
  · unfold s0MissRun
    split_ifs <;> simp
  · rcases h with h | h
    · exact absurd (show Prog.stream0 = Prog.device0 from h.1) (by decide)
    · exact (h : False).elim
  · obtain ⟨i, hi⟩ := hc 1
    rw [s0Miss_pc1] at hi
    exact absurd hi (by decide)

/-- `Hangs.not_terminates` at the weak Stream.0. -/
example : ¬ Terminates wSem (wSpec .stream0) (cudaStated wObs) :=
  s0Miss_hangs_w.not_terminates

/-- `wrun_pc_of_never` at the empty weak schedule of Stream.1. -/
example : ∀ i, (wrun .stream1 (fun _ => none) i).pc 1 = 0 :=
  wrun_pc_of_never fun _ _ => by simp

/-- `wrun_pc_of_never` at `s0MissRun`'s first two steps' thread `0`, seen from thread `1`'s side:
the schedule `fun _ => some (0, true)` never steps thread `1`. -/
example : ∀ i, (wrun .stream0 (fun _ => some (0, true)) i).pc 1 = 0 :=
  wrun_pc_of_never fun _ _ => by simp

/-- **A weak step that reads the current value is a step** (for every program, thread, state
and read outcome `f` that is `true` when thread `a` consumes). -/
theorem wstep_eq_step {p : Prog} {a : Fin 2} {f : Bool} (s : St)
    (hf : role p a = .consumer → f = true) : wstep p a f s = step p a s := by
  unfold wstep step
  by_cases h0 : s.pc a = 0
  · simp only [h0, ↓reduceIte]
    cases hr : role p a
    · rfl
    · simp [hf hr]
  · simp [h0]

/-- **A generated weak run of Stream.1 is a generated run** (for every generated weak run `τ` of
Stream.1): every read in it is by thread `1`, which depends on thread `0` and so reads the current
value; so dropping the read outcomes gives a generated run with the same states. -/
theorem wgen_stream1 {τ : ℕ → Option (Fin 2 × Bool)} (hg : WGen .stream1 τ) :
    Gen .stream1 (fun k => (τ k).map Prod.fst) ∧
      ∀ i, wrun .stream1 τ i = run .stream1 (fun k => (τ k).map Prod.fst) i := by
  have hc : ∀ k a f, τ k = some (a, f) → role .stream1 a = .consumer → f = true := by
    intro k a f hk hr
    have ha : a = 1 := by
      revert hr
      fin_cases a <;> simp [role]
    exact (hg.2 k a f hk).2 0 ⟨rfl, ha, rfl⟩
  have he : ∀ i, wrun .stream1 τ i = run .stream1 (fun k => (τ k).map Prod.fst) i := by
    intro i
    induction i with
    | zero => rfl
    | succ i ih =>
      rcases hτ : τ i with _ | ⟨a, f⟩
      · simp only [wrun, run, hτ, Option.map_none]
        exact ih
      · simp only [wrun, run, hτ, Option.map_some]
        rw [wstep_eq_step _ (hc i a f hτ), ih]
  refine ⟨⟨fun i h => ?_, fun i a h => ?_⟩, he⟩
  · rcases hτ : τ i with _ | ⟨b, f⟩
    · simp [hg.1 i hτ]
    · simp [hτ] at h
  · rcases hτ : τ i with _ | ⟨b, f⟩
    · simp [hτ] at h
    · simp only [hτ, Option.map_some, Option.some.injEq] at h
      subst h
      rw [← he]
      exact (hg.2 i b f hτ).1

/-- **Stream.1 terminates under `cudaStated` over every generated weak run** (one program, every
weak run the semantics generates): thread `1` reads the current value, since thread `0`'s store
happens before its reads, so every weak run of Stream.1 ends by step `4` (`wgen_stream1`,
`stream1_none`), and a fair weak run that ends is complete (`wgen_complete_of_none`). Memory
fairness is not used. -/
theorem wstream1_terminates : Terminates wSem (wSpec .stream1) (cudaStated wObs) := by
  refine ⟨trivial, ?_⟩
  rintro L rfl τ hg - hf
  have hg : WGen .stream1 τ := hg
  have h4 := stream1_none (wgen_stream1 hg).1 4 le_rfl
  refine wgen_complete_of_none hg hf (N := 4) ?_
  rcases h : τ 4 with _ | ⟨a, f⟩
  · rfl
  · simp [h] at h4

/-- `wstep_eq_step` at Device.0's producer, thread `1`, whose step reads nothing. -/
example (s : St) : wstep .device0 1 false s = step .device0 1 s :=
  wstep_eq_step s fun h => absurd h (by decide)

/-- `wstep_eq_step` at Stream.0's consumer, thread `1`, with a read that returns the current
value. -/
example (s : St) : wstep .stream0 1 true s = step .stream0 1 s := wstep_eq_step s fun _ => rfl

/-- `wgen_stream1` at the empty weak schedule of Stream.1. -/
example (hg : WGen .stream1 fun _ => none) : Gen .stream1 fun _ => none :=
  (wgen_stream1 hg).1

/-- `cudaStated_le_launchOrder` at the weak Stream.1: Stream.1 terminates under
`launchOrder wObs` over every generated weak run. -/
example : Terminates wSem (wSpec .stream1) (launchOrder wObs) :=
  Terminates.mono (cudaStated_le_launchOrder wObs) wstream1_terminates

/-- The weak schedule of the two-flag deadlock: `twoFlagRun`, each read returning the current
value. -/
def wTwoFlagRun : ℕ → Option (Fin 2 × Bool) :=
  fun i => some (⟨i % 2, Nat.mod_lt _ (by decide)⟩, true)

/-- **The two-flag deadlock never changes state over weak runs** (for every weak schedule of the
two-flag program): both threads stay at their reads and the flag stays `false`. -/
theorem wrun_twoFlag_init (τ : ℕ → Option (Fin 2 × Bool)) : ∀ i, wrun .twoFlag τ i = .init
  | 0 => rfl
  | i + 1 => by
    rcases hτ : τ i with _ | ⟨a, f⟩
    · simp only [wrun, hτ]
      exact wrun_twoFlag_init τ i
    · simp only [wrun, hτ, wrun_twoFlag_init τ i]
      fin_cases a <;> cases f <;> rfl

/-- **The two-flag deadlock hangs under `cudaStated` with a generated weak witness** (one
example): `wTwoFlagRun` is a generated weak run of the two-flag program, maximal (infinite), fair
under `cudaStated wObs` (both threads infinite, a device thread steps after every prefix, the
program's flag not made fair), neither complete nor killed. -/
theorem wtwoFlag_hangs : Hangs wSem (wSpec .twoFlag) (cudaStated wObs) := by
  refine ⟨.twoFlag, rfl, wTwoFlagRun, ⟨fun _ h => absurd h (by simp [wTwoFlagRun]),
    fun i a f _ => ?_⟩, .inl fun _ => by simp [wTwoFlagRun], ⟨fun h => (h : False).elim,
      fun _ => ⟨?_, fun P _ _ => ⟨P, le_rfl, by simp [wTwoFlagRun]⟩,
        fun h => absurd h (by decide), fun _ _ h => ?_, trivial,
          fun i a f b _ hd => absurd hd.1 (by decide)⟩⟩, fun hc => ?_, id⟩
  · rw [wrun_twoFlag_init]
    exact ⟨⟨by simp [St.init], fun b hd => absurd hd.1 (by decide)⟩,
      fun b hd => absurd hd.1 (by decide)⟩
  · intro a _
    refine .inl (Set.infinite_of_forall_exists_gt fun n => ⟨2 * n + 2 + a.val, ?_, by omega⟩)
    show ∃ f, wTwoFlagRun (2 * n + 2 + a.val) = some (a, f)
    refine ⟨true, ?_⟩
    simp only [wTwoFlagRun, Option.some.injEq, Prod.mk.injEq, and_true]
    exact Fin.ext (by have := a.isLt; simp only; omega)
  · rcases h with h | h
    · exact absurd (show Prog.twoFlag = Prog.device0 from h.1) (by decide)
    · exact (h : False).elim
  · obtain ⟨i, hi⟩ := hc 0
    rw [wrun_twoFlag_init] at hi
    exact absurd hi (by simp [St.init])

/-- **The verdict of every program over generated weak runs** (for every program `p` of the
four): as over sequentially consistent runs (`gen_terminates_iff`), `p` terminates under
`cudaStated wObs` over every generated weak run exactly when it is Device.0 or Stream.1. -/
theorem wgen_terminates_iff (p : Prog) :
    Terminates wSem (wSpec p) (cudaStated wObs) ↔ p = .device0 ∨ p = .stream1 := by
  cases p
  · exact iff_of_true wdevice0_terminates (.inl rfl)
  · exact iff_of_false s0Miss_hangs_w.not_terminates (by decide)
  · exact iff_of_true wstream1_terminates (.inr rfl)
  · exact iff_of_false wtwoFlag_hangs.not_terminates (by decide)

/-- `wgen_terminates_iff` at Device.0, read from right to left. -/
example : Terminates wSem (wSpec .device0) (cudaStated wObs) :=
  (wgen_terminates_iff .device0).mpr (.inl rfl)

/-- `wgen_terminates_iff` at Stream.0, read from left to right. -/
example : ¬ Terminates wSem (wSpec .stream0) (cudaStated wObs) :=
  fun h => absurd ((wgen_terminates_iff .stream0).mp h) (by decide)

/-- `wrun_twoFlag_init` at the empty weak schedule. -/
example : wrun .twoFlag (fun _ => none) 7 = .init := wrun_twoFlag_init _ 7

/-! ## Every program's verdict over generated runs -/

/-- **The verdict of every program over generated runs** (for every program `p` of the four):
`p` terminates under `cudaStated genObs` over every generated sequentially consistent run exactly
when it is Device.0 or Stream.1; Stream.0 and the two-flag program have generated `Hangs`
witnesses. -/
theorem gen_terminates_iff (p : Prog) :
    Terminates genSem (genSpec p) (cudaStated genObs) ↔ p = .device0 ∨ p = .stream1 := by
  cases p
  · exact iff_of_true device0_terminates_gen (.inl rfl)
  · exact iff_of_false stream0_hangs_gen.not_terminates (by decide)
  · exact iff_of_true stream1_terminates_gen (.inr rfl)
  · exact iff_of_false twoFlag_hangs_gen.not_terminates (by decide)

/-- `gen_terminates_iff` at Stream.1, read from right to left. -/
example : Terminates genSem (genSpec .stream1) (cudaStated genObs) :=
  (gen_terminates_iff .stream1).mpr (.inr rfl)

/-- `gen_terminates_iff` at the two-flag program, read from left to right. -/
example : ¬ Terminates genSem (genSpec .twoFlag) (cudaStated genObs) :=
  fun h => absurd ((gen_terminates_iff .twoFlag).mp h) (by decide)

/-- `gen_depsKept` at the two-flag run `oneStepRun`. -/
example : genObs.depsKept (L := Prog.twoFlag) oneStepRun := gen_depsKept oneStepRun_gen

/-- `Gen.none_of_le` at `ctaRun`, which ends at step `2`. -/
example : ctaRun 5 = none := ctaRun_gen.none_of_le (i := 2) (by simp [ctaRun]) 5 (by omega)

/-- `wrun_some` at `s0MissRun`'s first step, thread `0`'s store. -/
example : wrun .stream0 s0MissRun 1 = wstep .stream0 0 true (wrun .stream0 s0MissRun 0) :=
  wrun_some (by simp [s0MissRun])

/-- `WGen.none_of_le` at the empty weak schedule of Device.0. -/
example (hg : WGen .device0 fun _ => none) :
    (fun _ : ℕ => (none : Option (Fin 2 × Bool))) 3 = none :=
  hg.none_of_le (i := 0) rfl 3 (by omega)

/-- `step_pc_ne` at Stream.0: a step of thread `0` leaves thread `1`'s program counter. -/
example (s : St) : (step .stream0 0 s).pc 1 = s.pc 1 := step_pc_ne _ (by decide) s

/-- `step_flag` at Device.0: a step of thread `0` keeps a set flag. -/
example {s : St} (h : s.flag = true) : (step .device0 0 s).flag = true := step_flag _ _ h

/-- `wstep_pc_ne` at the two-flag program: a weak step of thread `1` that reads `false` leaves
thread `0`'s program counter. -/
example (s : St) : (wstep .twoFlag 1 false s).pc 0 = s.pc 0 := wstep_pc_ne _ (by decide) false s

/-- `wstep_flag` at Stream.0: a weak step of thread `1` that reads `false` keeps a set flag. -/
example {s : St} (h : s.flag = true) : (wstep .stream0 1 false s).flag = true :=
  wstep_flag _ _ _ h

/-- `stream1_step` at thread `1`: an enabled step of thread `1` of Stream.1 adds one to the sum
of the program counters. -/
example {s : St} (he : Enabled .stream1 1 s) (hf : s.pc 0 ≠ 0 → s.flag = true) (h0 : s.pc 0 ≤ 2)
    (h1 : s.pc 1 ≤ 2) :
    (step .stream1 1 s).pc 0 + (step .stream1 1 s).pc 1 = s.pc 0 + s.pc 1 + 1 :=
  (stream1_step he hf h0 h1).2.2.2

/-- `device0_no_producer` at step `0`: an infinite generated run of Device.0 does not start with
a step of thread `1`. -/
example {σ : ℕ → Option (Fin 2)} (h : Gen .device0 σ) (hinf : ∀ i, σ i ≠ none) : σ 0 ≠ some 1 :=
  device0_no_producer h hinf 0

/-! ## Footprints -/

/--
info: footprint of GPUCore.Tests.Generated.device0_terminates_gen: 5 clauses
  GPUCore.CudaEnvHolds: CUDA-5.9.1-HOST-CFP, CUDA-5.9.3.1-DEPS (prog), tiers {stated}, status {active}
  GPUCore.CudaGuaranteed: CUDA-5.9.2-RES-CLUSTER, CUDA-5.9.2-OTHER-CLUSTERS (prog), tiers {stated}, status {active}
  GPUCore.CudaKick: CUDA-5.9.3-RES-KICK, CUDA-5.9.3-HOST-POLL, CUDA-5.9.3-ENV-ALONE, R-KICK-ENABLED (prog), tiers {stated, reading}, status {active}
  GPUCore.CudaMemFair: CUDA-5.9.2-Execution.Model.Device.0, PTX-8.6.1-CROSS-PROXY (mem, prog), tiers {stated, example}, status {active}
  GPUCore.cudaMinimal: CUDA-5.9.3-Execution.Model.API.2 (prog), tiers {example}, status {active}
  liveness-only: GPUCore.Admission, GPUCore.EnvPremises, GPUCore.ProgressModel, GPUCore.cudaStated
-/
#guard_msgs in
#footprint device0_terminates_gen

/--
info: footprint of GPUCore.Tests.Generated.stream1_terminates_gen: 5 clauses
  GPUCore.CudaEnvHolds: CUDA-5.9.1-HOST-CFP, CUDA-5.9.3.1-DEPS (prog), tiers {stated}, status {active}
  GPUCore.CudaGuaranteed: CUDA-5.9.2-RES-CLUSTER, CUDA-5.9.2-OTHER-CLUSTERS (prog), tiers {stated}, status {active}
  GPUCore.CudaKick: CUDA-5.9.3-RES-KICK, CUDA-5.9.3-HOST-POLL, CUDA-5.9.3-ENV-ALONE, R-KICK-ENABLED (prog), tiers {stated, reading}, status {active}
  GPUCore.CudaMemFair: CUDA-5.9.2-Execution.Model.Device.0, PTX-8.6.1-CROSS-PROXY (mem, prog), tiers {stated, example}, status {active}
  GPUCore.cudaMinimal: CUDA-5.9.3-Execution.Model.API.2 (prog), tiers {example}, status {active}
  liveness-only: GPUCore.Admission, GPUCore.EnvPremises, GPUCore.ProgressModel, GPUCore.cudaStated
-/
#guard_msgs in
#footprint stream1_terminates_gen

/--
info: footprint of GPUCore.Tests.Generated.stream0_hangs_gen: 5 clauses
  GPUCore.CudaEnvHolds: CUDA-5.9.1-HOST-CFP, CUDA-5.9.3.1-DEPS (prog), tiers {stated}, status {active}
  GPUCore.CudaGuaranteed: CUDA-5.9.2-RES-CLUSTER, CUDA-5.9.2-OTHER-CLUSTERS (prog), tiers {stated}, status {active}
  GPUCore.CudaKick: CUDA-5.9.3-RES-KICK, CUDA-5.9.3-HOST-POLL, CUDA-5.9.3-ENV-ALONE, R-KICK-ENABLED (prog), tiers {stated, reading}, status {active}
  GPUCore.CudaMemFair: CUDA-5.9.2-Execution.Model.Device.0, PTX-8.6.1-CROSS-PROXY (mem, prog), tiers {stated, example}, status {active}
  GPUCore.cudaMinimal: CUDA-5.9.3-Execution.Model.API.2 (prog), tiers {example}, status {active}
  liveness-only: GPUCore.Admission, GPUCore.EnvPremises, GPUCore.ProgressModel, GPUCore.cudaStated
-/
#guard_msgs in
#footprint stream0_hangs_gen

/--
info: footprint of GPUCore.Tests.Generated.wdevice0_terminates: 5 clauses
  GPUCore.CudaEnvHolds: CUDA-5.9.1-HOST-CFP, CUDA-5.9.3.1-DEPS (prog), tiers {stated}, status {active}
  GPUCore.CudaGuaranteed: CUDA-5.9.2-RES-CLUSTER, CUDA-5.9.2-OTHER-CLUSTERS (prog), tiers {stated}, status {active}
  GPUCore.CudaKick: CUDA-5.9.3-RES-KICK, CUDA-5.9.3-HOST-POLL, CUDA-5.9.3-ENV-ALONE, R-KICK-ENABLED (prog), tiers {stated, reading}, status {active}
  GPUCore.CudaMemFair: CUDA-5.9.2-Execution.Model.Device.0, PTX-8.6.1-CROSS-PROXY (mem, prog), tiers {stated, example}, status {active}
  GPUCore.cudaMinimal: CUDA-5.9.3-Execution.Model.API.2 (prog), tiers {example}, status {active}
  liveness-only: GPUCore.Admission, GPUCore.EnvPremises, GPUCore.ProgressModel, GPUCore.cudaStated
-/
#guard_msgs in
#footprint wdevice0_terminates

/--
info: footprint of GPUCore.Tests.Generated.s0Miss_hangs_w: 5 clauses
  GPUCore.CudaEnvHolds: CUDA-5.9.1-HOST-CFP, CUDA-5.9.3.1-DEPS (prog), tiers {stated}, status {active}
  GPUCore.CudaGuaranteed: CUDA-5.9.2-RES-CLUSTER, CUDA-5.9.2-OTHER-CLUSTERS (prog), tiers {stated}, status {active}
  GPUCore.CudaKick: CUDA-5.9.3-RES-KICK, CUDA-5.9.3-HOST-POLL, CUDA-5.9.3-ENV-ALONE, R-KICK-ENABLED (prog), tiers {stated, reading}, status {active}
  GPUCore.CudaMemFair: CUDA-5.9.2-Execution.Model.Device.0, PTX-8.6.1-CROSS-PROXY (mem, prog), tiers {stated, example}, status {active}
  GPUCore.cudaMinimal: CUDA-5.9.3-Execution.Model.API.2 (prog), tiers {example}, status {active}
  liveness-only: GPUCore.Admission, GPUCore.EnvPremises, GPUCore.ProgressModel, GPUCore.cudaStated
-/
#guard_msgs in
#footprint s0Miss_hangs_w

end GPUCore.Tests.Generated
