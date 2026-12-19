import MojoProof.Sem.Grid
import MojoProof.Sem.Mbarrier
import MojoProof.Sem.CountBar
import MojoProof.Sem.Elect
import MojoProof.LLVM.Asm
import MojoProof.Sem.NoRmw

/-!
# ObjGrid: the grid with its synchronization objects

`MojoProof.Sem.Grid` (MojoProof/Sem/Grid.lean) refuses every mbarrier operation, every named
barrier with a thread count, the cluster barrier and `elect.sync`: it holds no object whose state
they read. This module runs them, as an extension of the grid that keeps `Grid.fire`,
`Grid.advance` and every theorem about them as they are. An `OGrid` is a grid and its objects
(`Objs`):

* the mbarrier objects of each block of threads (CTA), by their 32-bit shared address, each as
  the `mbarrier.init` count and the list of operations since (`Objs.hist`), so that its state
  (`Objs.mbar`) is by definition `MbarState.run` of that list from `MbarState.init`
  (MojoProof/Sem/Mbarrier.lean): every theorem of that module about runs applies to every object
  of every run (`Objs.mbar_run`);
* the named barriers of each CTA (`Objs.cbar`) and the cluster barrier of each cluster
  (`Objs.clus`), each a `CountBar` (MojoProof/Sem/CountBar.lean), with the phase each thread that
  arrived waits to see completed (`Objs.bwait`, `Objs.cwait`);
* a log of the arrivals and completed waits, each with its thread, object and phase (`GridEv`),
  which no step reads: the events a memory model of these objects needs.

The steps (`OGrid.Step`, for a choice `pick` of the lane `elect.sync` elects):

* `OGrid.advance`: a running thread at an inline-assembly call of a recognized mbarrier form
  (`MojoProof.LLVM.AsmCall`) takes it here: a try-wait loop (`mbarTryWait`, `mbarTryWaitAcq`,
  `mbarTryWaitHint`) passes when the phase of its parity is complete (`MbarState.parityDone`) and
  otherwise takes no step, as the loop repeats the wait until it returns True (PTX ISA 9.5,
  section 9.7.15.16.19); one try-wait (`mbarTryWaitTest`) gives `parityDone` as its `i1` result
  (the wait "resumes execution when the specified phase completes OR before the phase completes
  following a system-dependent time limit": False is the time limit's result while the phase is
  incomplete); the predicated mbarrier.arrive.expect_tx (`mbarArriveExpectTx`) is an
  `arriveExpectTx` operation when its predicate operand is not zero (section 9.7.15.16.16). Every
  other step is `Grid.advance`'s.
* `OGrid.fire`: a thread that waits at a member of the mbarrier family (`Mbar`) completes it
  alone, on the object its pointer operand names (`mbarAt`): `mbarrier.init` (section
  9.7.15.16.12) makes the object, `mbarrier.arrive` (9.7.15.16.16) is an arrive-on of 1, and
  mbarrier.arrive.expect_tx an `arriveExpectTx`; `cp.async.mbarrier.arrive` (9.7.15.16.18),
  whose arrive-on waits for the thread's copies, is refused here and stepped by `AGrid.fire`
  (MojoProof/Sem/AsyncGrid.lean). The state an arrive returns, which PTX leaves opaque, is
  `undef`, so a use the semantics refuses at undef is refused (docs/TRUST.md, T39).
* A named barrier with a thread count (`Bar.sync`, `Bar.arrive`, `.aligned` only) is one arrival
  of weight 32 per warp toward its count (section 9.7.15.1: "the arrival count is incremented by
  the warp size (not the number of active threads in the warp)"), made when every lane of the warp
  inside its block of threads waits at it with the same barrier number and count at one site;
  `barrier.cta.arrive` resumes the lanes then, `barrier.cta.sync` when the barrier's phase
  completes ("Different warps may execute different forms of the barrier{.cta} instruction using
  the same barrier name and thread count").
* The cluster barrier (`Bar.clusterArrive`, `Bar.clusterWait`, section 9.7.15.3) is one arrival
  per thread toward the count of the threads of its cluster: `barrier.cluster.arrive` arrives and
  resumes, `barrier.cluster.wait` resumes when the phase of its thread's arrival has completed
  ("When all non-exited threads in the cluster have executed barrier.cluster.arrive, the barrier
  completes").
* `elect.sync` with the full member mask (`WarpOp.elect`, section 9.7.15.15) resumes the lanes of
  the warp inside its block of threads, all waiting at it at one site, with `{i32, i1}`: the lane
  `pick w mask` (`w` the warp's first thread), and whether it is the lane's own (`Elect.res`).
  PTX's "the same leader thread is elected for the same membermask every time" is the choice's
  being a function; it must be a lane that takes part.
* Every other collective is `Grid.fire`'s, but a block barrier at a barrier number with arrivals
  of a named barrier pending (or waited on by a thread of a named barrier), which this module
  refuses: section 9.7.15.1's barriers share their numbers, and the grid's block barrier does not
  read the count.

Refusals (unsupported, this library's): an mbarrier operand that is not a pointer to 8 bytes,
8-aligned, inside a live block of the shared space (address space 3) the thread may access, or
whose address is not that of an object `mbarrier.init` made (or is, at an `mbarrier.init`); a
named barrier not `.aligned`, with count 0 at a sync, or reached by a warp one of whose lanes has
returned or waits at another collective; a cluster barrier in a cluster one of whose threads has
returned, a second arrive before its wait, a wait with no arrive before it; an arrival that
`CountBar.step` refuses (another count than the phase's, past the count). Undefined behavior: an
mbarrier count outside Table 43's ranges (`MbarState.init`, `MbarState.step` give `none`), and the
named barrier's cases `barFault` gives as undefined behavior.

The evaluator `OGrid.run` runs the threads, then the collectives, phase by phase, as `Grid.run`
does; a phase in which no thread takes a step and no collective completes is a deadlock
(undefined behavior, as in `Grid.run`). `OGrid.run_reach`: every state it returns is reachable by
`OGrid.Step`, for every launch, contexts, choice and grid.

Programs without object operations (`Program.noObj`, decidable: no intrinsic of the mbarrier
family but the init fence (`Mbar.fenceInit`), no barrier or `elect.sync` intrinsic, no
recognized inline assembly but the two `cp.async` copies) run in `OGrid` exactly as in `Grid`,
for every launch, contexts and choice: `OGrid.step_plain` (a step from idle objects is a
`Grid.Step` that keeps the objects), `OGrid.reach_plain` and `OGrid.start_reach` (from
`Grid.start`, the reachable states are `Grid`'s with the objects unchanged, and each one's
`advance` and `fire`, faults included, are `Grid`'s: `OGrid.Lifts`).

Limits: no copy in flight (`cp.async` and the bulk copy to `.shared::cta` run in `AGrid`,
MojoProof/Sem/AsyncGrid.lean: `MbarState.MbarOp.completeTx` is never an operation here), one
CTA's objects only (no `.shared::cluster` operand), no `mbarrier.inval`, and no memory ordering: the log records the
order of the arrivals and waits, which the race check (MojoProof/Sem/Race.lean) does not read, so
a run that only these objects order is a race there, stricter than PTX, never weaker.
-/

namespace MojoProof.Sem

open LLVM

/-- A synchronization object: the mbarrier object of a CTA at a shared address, the named barrier
of a CTA by its number, or the cluster barrier of a cluster by its coordinates; the memory
model's `SyncObj` (MojoProof/Sem/Event.lean) names the same objects inside one CTA. -/
inductive GridObj
  /-- The mbarrier object of CTA `cta` at shared address `addr`. -/
  | mbar (cta addr : Nat)
  /-- Named barrier `id` of CTA `cta`. -/
  | bar (cta id : Nat)
  /-- The cluster barrier of the cluster at coordinates `key`. -/
  | cluster (key : Nat × Nat × Nat)
  deriving DecidableEq, Repr

/-- An arrival at a synchronization object (`arrive`) or a completed wait on it, by thread `who`,
in phase `phase` (the phase arrived in, or the phase whose completion the wait saw). -/
structure GridEv where
  /-- Builds an event from its thread, object, kind and phase. -/
  mk ::
  /-- The thread. -/
  who : Nat
  /-- The object. -/
  obj : GridObj
  /-- An arrival when true, a completed wait when false. -/
  arrive : Bool
  /-- The phase. -/
  phase : Nat
  deriving DecidableEq, Repr

/-- The synchronization objects of a grid. -/
structure Objs where
  /-- Builds the objects from their parts. -/
  mk ::
  /-- The mbarrier object of a CTA at a shared address: its `mbarrier.init` count and the
  operations on it since, in order; `none` before its `mbarrier.init`. -/
  hist : Nat → Nat → Option (Nat × List MbarState.MbarOp)
  /-- The named barrier of a CTA by its number. -/
  cbar : Nat → Nat → CountBar
  /-- The cluster barrier of a cluster by its coordinates. -/
  clus : Nat × Nat × Nat → CountBar
  /-- The phase of its named barrier a thread arrived in and waits to see completed. -/
  bwait : Nat → Option Nat
  /-- The phase of its cluster barrier a thread arrived in and has not waited on. -/
  cwait : Nat → Option Nat
  /-- The arrivals and completed waits, the newest first; no step reads it. -/
  log : List GridEv

namespace Objs

/-- No object: every barrier at phase 0 with no arrival, no mbarrier object. -/
def empty : Objs := ⟨fun _ _ => none, fun _ _ => ⟨0, none⟩, fun _ => ⟨0, none⟩, fun _ => none,
  fun _ => none, []⟩

/-- The state of the mbarrier object of CTA `k` at address `a`: `MbarState.run` of its
operations from `MbarState.init` of its count. -/
def mbar (o : Objs) (k a : Nat) : Option MbarState :=
  (o.hist k a).bind fun (n, ops) => (MbarState.init n).bind (MbarState.run ops)

/-- **Every mbarrier object is a run of the model from an `mbarrier.init`**, for all objects:
its state is `MbarState.run` of its operations from the state `MbarState.init` gives its count;
so `MbarState.wait_after_arrivals`, `MbarState.wait_after_tx` and the other theorems about runs
of MojoProof/Sem/Mbarrier.lean hold of it. -/
theorem mbar_run {o : Objs} {k a : Nat} {s : MbarState} (h : o.mbar k a = some s) :
    ∃ n ops s₀, o.hist k a = some (n, ops) ∧ MbarState.init n = some s₀ ∧
      MbarState.run ops s₀ = some s := by
  unfold mbar at h
  obtain ⟨⟨n, ops⟩, hx, hf⟩ := Option.bind_eq_some_iff.mp h
  obtain ⟨s₀, hi, hr⟩ := Option.bind_eq_some_iff.mp hf
  exact ⟨n, ops, s₀, hx, hi, hr⟩

/-- **Every mbarrier object is valid**, for all objects: its counts are in Table 43's ranges
(`MbarState.Valid`). -/
theorem mbar_valid {o : Objs} {k a : Nat} {s : MbarState} (h : o.mbar k a = some s) :
    s.Valid := by
  obtain ⟨_, ops, s₀, -, hi, hr⟩ := mbar_run h
  have hv := (MbarState.init_valid hi).1
  clear hi h
  induction ops generalizing s₀ with
  | nil => cases hr; exact hv
  | cons op ops ih =>
    simp only [MbarState.run, Option.bind_eq_some_iff] at hr
    obtain ⟨s₁, h₁, h₂⟩ := hr
    exact ih s₁ h₂ (MbarState.step_valid hv h₁)

/-- Operation `op` on the mbarrier object of CTA `k` at address `a`, appended to its operations;
unsupported when no `mbarrier.init` made it, undefined behavior when `MbarState.step` gives
`none` (a count outside Table 43's ranges). With the phase the object was in. -/
def mbarOp (o : Objs) (k a : Nat) (op : MbarState.MbarOp) : Except Fault (Objs × Nat) := do
  let some (n, ops) := o.hist k a
    | throw (.unsupported "mbarrier operation on an address no mbarrier.init of the block of \
        threads made an object at")
  let some s := o.mbar k a | throw (.unsupported "mbarrier object with no state")
  let some _ := MbarState.step op s
    | throw (.ub "mbarrier operation taking a count outside the ranges of PTX ISA 9.5 Table 43")
  return ({ o with hist := fun k' a' => if k' = k ∧ a' = a then some (n, ops ++ [op])
                                         else o.hist k' a' }, s.phase)

/-- **An operation appends to the object's history and to nothing else**, for every objects,
object and operation. -/
theorem mbarOp_hist {o o' : Objs} {k a ph : Nat} {op : MbarState.MbarOp}
    (h : o.mbarOp k a op = .ok (o', ph)) :
    ∃ n ops, o.hist k a = some (n, ops) ∧ o'.hist k a = some (n, ops ++ [op]) ∧
      (∀ k' a', ¬(k' = k ∧ a' = a) → o'.hist k' a' = o.hist k' a') := by
  unfold mbarOp at h
  cases hh : o.hist k a with
  | none => simp [hh, throw, throwThe, MonadExceptOf.throw] at h
  | some p =>
    obtain ⟨n, ops⟩ := p
    refine ⟨n, ops, rfl, ?_⟩
    cases hm : o.mbar k a with
    | none => simp [hh, hm, throw, throwThe, MonadExceptOf.throw] at h
    | some s =>
      cases hs : MbarState.step op s with
      | none => simp [hh, hm, hs, throw, throwThe, MonadExceptOf.throw] at h
      | some _ =>
        simp only [hh, hm, hs, pure, Except.pure, Except.ok.injEq,
          Prod.mk.injEq] at h
        obtain ⟨rfl, -⟩ := h
        exact ⟨by simp, fun k' a' hne => by simp [hne]⟩

/-- The arrival of thread `n` at object `x` in phase `p`, logged. -/
def note (o : Objs) (n : Nat) (x : GridObj) (arrive : Bool) (p : Nat) : Objs :=
  { o with log := ⟨n, x, arrive, p⟩ :: o.log }

end Objs

/-- A grid and its synchronization objects. -/
structure OGrid where
  /-- Builds the pair. -/
  mk ::
  /-- The grid. -/
  g : Grid
  /-- Its objects. -/
  o : Objs

/-- The shared address of the mbarrier object pointer `p` names for thread `w` in memory `m`: a
pointer to 8 bytes, at an address that is a multiple of 8, inside a live block of address space 3
that admits `w`; unsupported otherwise (the object is "a 64-bit opaque object" in shared memory,
PTX ISA 9.5 section 9.7.15.16.3, which this library does not read as bytes; docs/TRUST.md,
T39). -/
def mbarAt (l : Layout) (m : Mem) (w : Who) (p : Val) : Except Fault Nat := do
  let .ptr q := p | throw (.unsupported "mbarrier operand that is not a pointer")
  let some b := m.block q | throw (.unsupported "mbarrier operand that points to no block")
  unless b.space = 3 ∧ b.live ∧ b.owner.admits w ∧ 0 ≤ q.off ∧ q.off + 8 ≤ b.size do
    throw (.unsupported "mbarrier operand outside a live shared block the thread may access")
  let a ← m.addr l 3 q
  unless a % 8 = 0 do throw (.unsupported "mbarrier operand not a multiple of 8")
  return a

/-- The coordinates of the cluster of thread `n` under launch `L`: its block's coordinates in the
grid, each divided by the cluster's extent. -/
def clusterKey (L : Launch) (n : Nat) : Nat × Nat × Nat :=
  let c := coord L.grid (n / volume L.block)
  (c .x / L.cluster .x, c .y / L.cluster .y, c .z / L.cluster .z)

/-- The inline-assembly call thread `t` is at, when it is a form the importer recognizes
(`AsmCall.ofText?`), with its operands. -/
def Thread.asmAt (t : Thread) : Option (AsmCall × List TValue) :=
  match t.frames with
  | f :: _ => do
    let b ← f.fn.blocks.find? (·.label == f.label)
    let st ← b.stmts[f.pc]?
    match st.inst with
    | .call _ _ (.asm se tp k) args => (AsmCall.ofText? se tp k).map (·, args.map (·.1))
    | _ => none
  | [] => none

/-! ### Evaluator loops, for every state type

`Steps.thread`, `Steps.seq` and `Steps.each` are the loops of the evaluators `OGrid.run` and
`AGrid.run` (MojoProof/Sem/AsyncGrid.lean), stated once for every state type and partial step
function, with what each returns reachable by any relation the steps it takes are in. -/

namespace Steps

open Relation

variable {α : Type} {R : α → α → Prop}

/-- Takes steps `f` from `x` until there is none, for at most `fuel` steps (more is a fault:
out of fuel); with whether it took one. -/
def thread (f : α → Except Fault (Option α)) : Nat → α → Except Fault (α × Bool)
  | 0, _ => throw (.unsupported "out of fuel")
  | fuel + 1, x => do
    match ← f x with
    | some y => return ((← thread f fuel y).1, true)
    | none => pure (x, false)

/-- Runs `g n` for each `n` of `ns` in turn; with whether one of them took a step. -/
def seq (g : Nat → α → Except Fault (α × Bool)) : List Nat → α → Except Fault (α × Bool)
  | [], x => pure (x, false)
  | n :: ns, x => do
    let (y, b) ← g n x
    let (z, b') ← seq g ns y
    return (z, b || b')

/-- Takes the step `f n`, where there is one, for each `n` of `ns` in turn; with whether one was
taken. -/
def each (f : Nat → α → Except Fault (Option α)) : List Nat → α → Except Fault (α × Bool)
  | [], x => pure (x, false)
  | n :: ns, x => do
    match ← f n x with
    | some y => return ((← each f ns y).1, true)
    | none => each f ns x

/-- What `Steps.thread` returns is reachable by `R` when each step is in `R`, for every state
type, relation, step function, fuel and state. -/
theorem thread_reach {f : α → Except Fault (Option α)} (hf : ∀ x y, f x = .ok (some y) → R x y) :
    ∀ {fuel : Nat} {x y : α} {b : Bool}, thread f fuel x = .ok (y, b) → ReflTransGen R x y
  | 0, x, y, b, h => by simp [thread] at h
  | fuel + 1, x, y, b, h => by
    simp only [thread, bind, Except.bind] at h
    split at h
    · cases h
    · rename_i o ho
      cases o with
      | none => cases h; exact .refl
      | some x₁ =>
        simp only [pure, Except.pure] at h; split at h
        · cases h
        · rename_i p hp; cases h; exact .head (hf _ _ ho) (thread_reach hf hp)

/-- What `Steps.seq` returns is reachable by `R` when what each `g n` returns is, for every state
type, relation, function, list and state. -/
theorem seq_reach {g : Nat → α → Except Fault (α × Bool)}
    (hg : ∀ n x y b, g n x = .ok (y, b) → ReflTransGen R x y) :
    ∀ {ns : List Nat} {x y : α} {b : Bool}, seq g ns x = .ok (y, b) → ReflTransGen R x y
  | [], x, y, b, h => by cases h; exact .refl
  | n :: ns, x, y, b, h => by
    simp only [seq, bind, Except.bind] at h
    split at h
    · cases h
    · rename_i p h₁; split at h
      · cases h
      · rename_i q h₂; cases h; exact (hg _ _ _ _ h₁).trans (seq_reach hg h₂)

/-- What `Steps.each` returns is reachable by `R` when each step is in `R`, for every state type,
relation, step function, list and state. -/
theorem each_reach {f : Nat → α → Except Fault (Option α)}
    (hf : ∀ n x y, f n x = .ok (some y) → R x y) :
    ∀ {ns : List Nat} {x y : α} {b : Bool}, each f ns x = .ok (y, b) → ReflTransGen R x y
  | [], x, y, b, h => by cases h; exact .refl
  | n :: ns, x, y, b, h => by
    simp only [each, bind, Except.bind] at h
    split at h
    · cases h
    · rename_i o ho
      cases o with
      | none => exact each_reach hf h
      | some x₁ =>
        simp only [pure, Except.pure] at h; split at h
        · cases h
        · rename_i p hp; cases h; exact .head (hf _ _ _ ho) (each_reach hf hp)

end Steps

namespace OGrid

/-- Thread `n` past its inline-assembly call with result `v`, and objects `o`. -/
def pass (x : OGrid) (n : Nat) (t : Thread) (v : Option Val) (o : Objs) : OGrid :=
  ⟨{ x.g with threads := x.g.threads.set! n (.run (t.resume v)) }, o⟩

/-- One step of thread `n`: at an mbarrier form of inline assembly, the step this module gives it
(the module docstring); otherwise `Grid.advance`. `none` when the thread does not run or waits at
a try-wait loop whose phase is incomplete. -/
def advance (L : Launch) (c : Nat → Ctx) (x : OGrid) (n : Nat) : Except Fault (Option OGrid) := do
  let other : Except Fault (Option OGrid) := do
    return (← x.g.advance c n).map (⟨·, x.o⟩)
  let some (.run t) := x.g.threads[n]? | other
  let some (a, tvs) := t.asmAt | other
  let some f := t.frames.head? | other
  let k := n / volume L.block
  let word (v : Val) : Except Fault Nat := match v.word? with
    | some w => pure w
    | none => throw (.unsupported "mbarrier operand of inline assembly not defined")
  let state (ad : Nat) : Except Fault MbarState := match x.o.mbar k ad with
    | some s => pure s
    | none => throw (.unsupported "mbarrier wait on an address no mbarrier.init of the block of \
        threads made an object at")
  match a with
  | .mbarTryWait | .mbarTryWaitAcq | .mbarTryWaitHint => do
    let vs ← tvs.mapM (evalTV ((c n).scope x.g.mem f t.k))
    let (ad :: p :: _) := vs | throw (.unsupported "try-wait with ill-typed operands")
    let ad ← word ad
    let p ← word p
    let s ← state ad
    if s.parityDone p then return some (x.pass n t none (x.o.note n (.mbar k ad) false p))
    else return none
  | .mbarTryWaitTest => do
    let vs ← tvs.mapM (evalTV ((c n).scope x.g.mem f t.k))
    let [ad, p] := vs | throw (.unsupported "try-wait with ill-typed operands")
    let ad ← word ad
    let p ← word p
    let s ← state ad
    let o := if s.parityDone p then x.o.note n (.mbar k ad) false p else x.o
    return some (x.pass n t (some (.ofBool (s.parityDone p))) o)
  | .mbarArriveExpectTx => do
    let vs ← tvs.mapM (evalTV ((c n).scope x.g.mem f t.k))
    let [ad, tx, pr] := vs | throw (.unsupported "arrive with ill-typed operands")
    let ad ← word ad
    let tx ← word tx
    if (← word pr) = 0 then return some (x.pass n t none x.o)
    let (o, ph) ← x.o.mbarOp k ad (.arriveExpectTx tx)
    return some (x.pass n t none (o.note n (.mbar k ad) true ph))
  | .cpAsyncCg | .cpAsyncCgSrc => other

/-- The lanes of thread `n`'s warp inside its block of threads (of `size` threads), as numbers
from the warp's first thread. -/
def lanesOf (size n : Nat) : List Nat :=
  (List.range 32).filter fun j => n % size - n % size % 32 + j < size

/-- The collective call thread `n` waits at, completed where this module gives it a meaning (the
module docstring), with the choice `pick` of the elected lane; otherwise `Grid.fire`'s. The
callee's result type is tested with `matches` (which the kernel reduces), not the derived
`BEq Ty` (which it does not: `Ty.same`), so a closure check over these steps is decided by the
kernel (MojoProofTest/BulkSucc.lean). -/
def fire (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) (x : OGrid) (n : Nat) :
    Except Fault (Option OGrid) := do
  let g := x.g
  let o := x.o
  let some (.wait t i args fn) := g.threads[n]? | return none
  let l := (c n).prog.layout
  let size := volume L.block
  let k := n / size
  let base := n - n % size % 32
  let lanes := lanesOf size n
  let resume (ns : List Nat) (v : Nat → Option Val) (o : Objs) : Except Fault (Option OGrid) := do
    return some ⟨{ g with threads := ← resumeAll l g.mem g.threads ns v }, o⟩
  let state : Option Val := if fn.ret matches .void then none else some .undef
  match i, args with
  | .mbarrier .init, [p, cnt, _] => do
    let a ← mbarAt l g.mem (c n).who p
    if (o.hist k a).isSome then
      throw (.unsupported "mbarrier.init of an object already made (no mbarrier.inval)")
    let some cn := cnt.word? | throw (.unsupported "mbarrier.init count not defined")
    if (MbarState.init cn).isNone then
      throw (.ub "mbarrier.init count outside 1 to 2^20 - 1 (PTX ISA 9.5 section 9.7.15.16.12)")
    resume [n] (fun _ => none)
      { o with hist := fun k' a' => if k' = k ∧ a' = a then some (cn, []) else o.hist k' a' }
  | .mbarrier .arrive, [p] => do
    let a ← mbarAt l g.mem (c n).who p
    let (o', ph) ← o.mbarOp k a (.arrive 1)
    resume [n] (fun _ => state) (o'.note n (.mbar k a) true ph)
  | .mbarrier .arriveExpectTx, [p, tx] => do
    let a ← mbarAt l g.mem (c n).who p
    let some tx := tx.word? | throw (.unsupported "mbarrier.arrive.expect_tx count not defined")
    let (o', ph) ← o.mbarOp k a (.arriveExpectTx tx)
    resume [n] (fun _ => state) (o'.note n (.mbar k a) true ph)
  | .bar b, [xv, kv] => do
    unless b matches .sync true | .arrive true do
      throw (.unsupported "named barrier that is not .aligned (this library counts the \
          arrivals of whole warps at one instruction)")
    let some id := xv.word? | throw (barFault size b args)
    let some cnt := kv.word? | throw (barFault size b args)
    if 16 ≤ id ∨ cnt % 32 ≠ 0 ∨ (cnt = 0 ∧ b matches .arrive _) then throw (barFault size b args)
    if cnt = 0 then throw (.unsupported "barrier.cta.sync with thread count 0")
    let here : List Bool ← lanes.mapM fun j => match g.threads[base + j]? with
      | some (Status.wait t' (.bar b') [x', k'] _) =>
        if b' = b ∧ x'.word? = some id ∧ k'.word? = some cnt ∧ t'.at = t.at then pure true
        else throw (.unsupported "lanes of a warp at different collectives")
      | some (Status.wait ..) => throw (.unsupported "lanes of a warp at different collectives")
      | some .done => throw (.unsupported "named barrier in a warp with a returned lane")
      | _ => pure false
    unless here.all (·) do return none
    if ((List.range size).map (k * size + ·)).any fun m => match g.threads[m]? with
        | some (Status.wait _ .barrier [x'] _) => x'.word? = some id
        | _ => false then
      throw (.unsupported "block barrier and named barrier with a thread count at one barrier \
        number")
    let ws := lanes.map (base + ·)
    let obj := GridObj.bar k id
    let release (o : Objs) (p : Nat) : Except Fault (Option OGrid) :=
      resume ws (fun _ => none)
        { (o.note n obj false p) with bwait := fun m => if m ∈ ws then none else o.bwait m }
    match o.bwait n with
    | some p => if p < (o.cbar k id).phase then release o p else return none
    | none =>
      let s := o.cbar k id
      let some s' := CountBar.step 32 cnt s
        | throw (.unsupported "named barrier arrival at another thread count than its phase's, \
            or past its count")
      let o₁ := { (o.note n obj true s.phase) with
                  cbar := fun k' i' => if k' = k ∧ i' = id then s' else o.cbar k' i' }
      if b matches .arrive _ then resume ws (fun _ => none) o₁
      else if s.phase < s'.phase then release o₁ s.phase
      else return some ⟨g, { o₁ with bwait := fun m => if m ∈ ws then some s.phase
                                                         else o.bwait m }⟩
  | .bar (.clusterArrive _ _), [] | .bar (.clusterWait _), [] => do
    let key := clusterKey L n
    let members := (List.range g.threads.size).filter (clusterKey L · = key)
    if members.any fun m => g.threads[m]? matches some .done then
      throw (.unsupported "cluster barrier in a cluster with a returned thread")
    let obj := GridObj.cluster key
    match i, o.cwait n with
    | .bar (.clusterArrive _ _), none =>
      let s := o.clus key
      let some s' := CountBar.step 1 members.length s
        | throw (.unsupported "cluster barrier arrival past its count")
      resume [n] (fun _ => none)
        { (o.note n obj true s.phase) with
          clus := fun k' => if k' = key then s' else o.clus k',
          cwait := fun m => if m = n then some s.phase else o.cwait m }
    | .bar (.clusterArrive _ _), some _ =>
      throw (.unsupported "barrier.cluster.arrive before the wait of the thread's last arrive")
    | _, some p =>
      if p < (o.clus key).phase then
        resume [n] (fun _ => none)
          { (o.note n obj false p) with cwait := fun m => if m = n then none else o.cwait m }
      else return none
    | _, none =>
      throw (.unsupported "barrier.cluster.wait with no barrier.cluster.arrive before it")
  | .warp .elect, [msk] => do
    let some mask := msk.word? | throw (.ub "warp barrier or vote member mask not defined")
    unless mask = 2 ^ 32 - 1 do throw (.unsupported "elect.sync with a partial member mask")
    let parts : List (Option Nat) ← lanes.mapM fun j => match g.threads[base + j]? with
      | some (Status.wait t' (.warp .elect) [msk'] _) =>
        if msk'.word? = some mask ∧ t'.at = t.at then pure (some j)
        else throw (.unsupported "lanes of a warp at different collectives")
      | some (Status.wait ..) => throw (.unsupported "lanes of a warp at different collectives")
      | some .done => throw (.unsupported "elect.sync in a warp with a returned lane")
      | _ => pure none
    let some js := parts.mapM id | return none
    let ld := pick base mask
    unless ld ∈ js do throw (.unsupported "elect.sync whose chosen lane does not take part")
    resume (js.map (base + ·)) (fun m =>
      let r := Elect.res (pick base) mask (m - base)
      some (.agg [.bits 32 (BitVec.ofNat 32 r.1), .ofBool r.2])) o
  | .barrier, [xv] => do
    if xv.word?.any fun id => (o.cbar k id).cur.isSome then
      throw (.unsupported "block barrier at a barrier number with named-barrier arrivals pending")
    return (← g.fire L c n).map (⟨·, o⟩)
  | _, _ => return (← g.fire L c n).map (⟨·, o⟩)

/-- One step of a grid with its objects, for launch `L`, contexts `c` and the choice `pick` of
the lane `elect.sync` elects: a thread's step (`OGrid.advance`) or the completion of a collective
call (`OGrid.fire`). -/
def Step (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) (x y : OGrid) : Prop :=
  ∃ n, x.advance L c n = .ok (some y) ∨ x.fire L c pick n = .ok (some y)

/-- Thread `n` runs until it waits, blocks or returns, for at most `fuel` steps; with whether it
took one (`Steps.thread` of its `OGrid.advance`). -/
def runThread (L : Launch) (c : Nat → Ctx) (n : Nat) : Nat → OGrid → Except Fault (OGrid × Bool) :=
  Steps.thread (·.advance L c n)

/-- Threads `ns` run in turn until each waits, blocks or returns; with whether one took a step
(`Steps.seq` of `OGrid.runThread`). -/
def runAll (L : Launch) (c : Nat → Ctx) (fuel : Nat) :
    List Nat → OGrid → Except Fault (OGrid × Bool) :=
  Steps.seq (runThread L c · fuel)

/-- The collective calls threads `ns` wait at complete in turn, where they can; with whether one
did (`Steps.each` of `OGrid.fire`). -/
def fireAll (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) :
    List Nat → OGrid → Except Fault (OGrid × Bool) :=
  Steps.each (fun n x => x.fire L c pick n)

/-- The evaluator: at most `phases` phases with at most `fuel` steps per thread and phase; a
phase in which no thread steps and no collective completes, with a thread that has not returned,
is a deadlock. -/
def run (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) (fuel : Nat) :
    Nat → OGrid → Except Fault OGrid
  | 0, _ => throw (.unsupported "out of phases")
  | phases + 1, x =>
    if x.g.threads.all (· matches .done) then pure x
    else do
      let ns := List.range x.g.threads.size
      let (y, b) ← runAll L c fuel ns x
      let (z, b') ← fireAll L c pick ns y
      if b || b' then run L c pick fuel phases z
      else if z.g.threads.all (· matches .done) then pure z
      else throw (.ub "deadlock: no thread runs and no collective call completes")

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- What `OGrid.runThread` returns is reachable by `OGrid.Step`, for every launch, contexts,
choice, thread, fuel and state. -/
theorem runThread_reach {n : Nat} :
    ∀ {fuel : Nat} {x y : OGrid} {b : Bool}, runThread L c n fuel x = .ok (y, b) →
      Relation.ReflTransGen (Step L c pick) x y :=
  Steps.thread_reach fun _ _ h => ⟨n, .inl h⟩

/-- What `OGrid.runAll` returns is reachable by `OGrid.Step`, for every launch, contexts,
choice, fuel, threads and state. -/
theorem runAll_reach {fuel : Nat} :
    ∀ {ns : List Nat} {x y : OGrid} {b : Bool}, runAll L c fuel ns x = .ok (y, b) →
      Relation.ReflTransGen (Step L c pick) x y :=
  Steps.seq_reach fun _ _ _ _ h => runThread_reach h

/-- What `OGrid.fireAll` returns is reachable by `OGrid.Step`, for every launch, contexts,
choice, threads and state. -/
theorem fireAll_reach :
    ∀ {ns : List Nat} {x y : OGrid} {b : Bool}, fireAll L c pick ns x = .ok (y, b) →
      Relation.ReflTransGen (Step L c pick) x y :=
  Steps.each_reach fun n _ _ h => ⟨n, .inr h⟩

/-- **Every state the evaluator reaches is reachable by steps**, for every launch, contexts,
choice of the elected lane, fuel, phases and state. -/
theorem run_reach {fuel : Nat} :
    ∀ {phases : Nat} {x y : OGrid}, run L c pick fuel phases x = .ok y →
      Relation.ReflTransGen (Step L c pick) x y
  | 0, x, y, h => by simp [run] at h
  | phases + 1, x, y, h => by
    simp only [run] at h
    split at h
    · cases h; exact .refl
    · simp only [bind, Except.bind] at h
      split at h
      · cases h
      · rename_i p h₁
        split at h
        · cases h
        · rename_i q h₂
          have hr := (runAll_reach (pick := pick) h₁).trans (fireAll_reach h₂)
          split at h
          · exact hr.trans (run_reach h)
          · split at h
            · cases h; exact hr
            · cases h

end OGrid

/-! ## Programs without object operations

A program none of whose intrinsics is one `OGrid.fire` steps itself (`Intrinsic.objOp`) and none
of whose functions has an inline-assembly form `OGrid.advance` steps itself (`AsmCall.objOp`)
runs on `OGrid` exactly as on `Grid`, with its objects untouched: `OGrid.advance_plain` and
`OGrid.fire_plain` (every grid whose threads meet the conditions, every launch, contexts and
choice: the results are `Grid.advance`'s and `Grid.fire`'s, faults included), `OGrid.step_plain`
(the steps are `Grid.Step`'s with the same objects), `OGrid.reach_plain` and `OGrid.start_reach`
(every grid a start of such a program reaches, from every objects with no named-barrier arrival
pending: the reachable states of `OGrid.Step` are the grids `Grid.Step` reaches, with those
objects). -/

/-- Intrinsic `i` is one whose waiting thread `OGrid.fire` completes itself: a member of the
mbarrier family other than the init fence (`Mbar.fenceInit`), a barrier of `Bar`, or
`elect.sync`. -/
def _root_.MojoProof.LLVM.Intrinsic.objOp : Intrinsic → Bool
  | .mbarrier m => m != .fenceInit
  | .bar _ | .warp .elect => true
  | _ => false

/-- Inline-assembly form `a` is one `OGrid.advance` steps itself: every form but the `cp.async`
copies. -/
def _root_.MojoProof.LLVM.AsmCall.objOp : AsmCall → Bool
  | .cpAsyncCg | .cpAsyncCgSrc => false
  | _ => true

/-- Statement `st` is no inline-assembly call of a form `OGrid.advance` steps itself. -/
def _root_.MojoProof.LLVM.Stmt.noObj (st : Stmt) : Bool :=
  match st.inst with
  | .call _ _ (.asm se tp k) _ => !((AsmCall.ofText? se tp k).any AsmCall.objOp)
  | _ => true

/-- No statement of function `fn` is an inline-assembly call `OGrid.advance` steps itself. -/
def _root_.MojoProof.LLVM.Func.noObj (fn : Func) : Bool :=
  fn.blocks.all fun b => b.stmts.all Stmt.noObj

/-- Program `P` has no object operation: no intrinsic of it is an `Intrinsic.objOp` and no
function of its module has an `AsmCall.objOp` statement (`Func.noObj`). -/
def _root_.MojoProof.LLVM.Program.noObj (P : Program) : Bool :=
  P.intrinsics.all (fun p => !p.2.objOp) && P.module.funcs.all Func.noObj

/-- No named barrier of the objects has an arrival pending. -/
def Objs.Idle (o : Objs) : Prop := ∀ k id, (o.cbar k id).cur = none

/-- `Objs.empty` has no arrival pending. -/
theorem Objs.empty_idle : Objs.empty.Idle := fun _ _ => rfl

/-- **The start's threads run functions of the program**, for every predicate `p` all functions of
the program's module have, kernel, launch, arguments, memory, choice and oracle. -/
theorem Grid.start_fnsAll {p : Func → Bool} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (h : Grid.start prog fn L args m ch ω = .ok (g, c))
    (hP : prog.module.funcs.all p = true) : g.FnsAll p := by
  intro j s hs
  obtain ⟨-, f', as, t, he, ht, rfl⟩ := Grid.start_run h j s hs
  have hf' : p f' = true :=
    Array.all_eq_true'.1 hP _ (Array.mem_of_find?_eq_some (Program.entry_find he).1)
  intro fn hfn
  unfold Thread.start at ht
  split at ht
  · cases ht
    simp only [Status.fns, List.map_cons, List.map_nil, List.mem_singleton] at hfn
    exact hfn ▸ hf'
  · cases ht

/-- **Every grid a grid reaches runs functions with `p`** when it does, for every predicate `p`,
launch and contexts whose modules' functions all have `p` (`Grid.Step.fnsAll` along the steps). -/
theorem Grid.reach_fnsAll {p : Func → Bool} {L : Launch} {c : Nat → Ctx}
    (hc : ∀ n, ∀ fn ∈ (c n).prog.module.funcs, p fn = true) {g g' : Grid}
    (h : Relation.ReflTransGen (Grid.Step L c) g g') (hg : g.FnsAll p) : g'.FnsAll p := by
  induction h with
  | refl => exact hg
  | tail _ hs ih => exact hs.fnsAll hc ih

/-- A thread whose frames' functions have `Func.noObj` is at no inline-assembly form
`OGrid.advance` steps itself. -/
theorem Thread.asmAt_plain {t : Thread} {a : AsmCall} {tvs : List TValue}
    (hf : ∀ fn ∈ t.frames.map (·.fn), fn.noObj = true) (h : t.asmAt = some (a, tvs)) :
    a.objOp = false := by
  unfold Thread.asmAt at h
  split at h
  · rename_i f rest hfr
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨b, hb, st, hst, hm⟩ := h
    have hfn := hf f.fn (by simp [hfr])
    have hs : st.noObj = true :=
      Array.all_eq_true'.1 (Array.all_eq_true'.1 hfn b (Array.mem_of_find?_eq_some hb)) st
        (Array.mem_of_getElem? hst)
    unfold Stmt.noObj at hs
    split at hm
    · rename_i se tp k args hi
      rw [hi] at hs
      obtain ⟨a', ha', he⟩ := Option.map_eq_some_iff.1 hm
      cases he
      simpa [ha'] using hs
    · cases hm
  · cases h

namespace OGrid

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- A grid's result with objects `o`. -/
abbrev lift (r : Except Fault (Option Grid)) (o : Objs) : Except Fault (Option OGrid) :=
  do return (← r).map (⟨·, o⟩)

/-- A result `r` of a step with objects is the grid result `r'` with objects `o`: it succeeds
with a state exactly when `r'` succeeds with that state's grid and the state's objects are `o`,
it succeeds with no step exactly when `r'` does, and it faults exactly when `r'` does, with the
same fault. -/
def Lifts (r : Except Fault (Option OGrid)) (r' : Except Fault (Option Grid)) (o : Objs) : Prop :=
  (∀ y, r = .ok (some y) ↔ r' = .ok (some y.g) ∧ y.o = o) ∧ (r = .ok none ↔ r' = .ok none) ∧
    ∀ e, r = .error e ↔ r' = .error e

/-- `lift r o` is `r` with objects `o`, for every grid result and objects. -/
theorem lifts_lift {r : Except Fault (Option Grid)} {o : Objs} : Lifts (lift r o) r o := by
  refine ⟨fun ⟨g', o'⟩ => ?_, ?_, fun e => ?_⟩
  · rcases r with e | _ | g <;> simp [lift, bind, Except.bind, pure, Except.pure]
    exact fun _ => eq_comm
  all_goals rcases r with e' | _ | g <;> simp [lift, bind, Except.bind, pure, Except.pure]

/-- **A thread at no object form steps as in `Grid`**, for every launch, contexts, state and
thread: when thread `n` runs at no inline-assembly form `OGrid.advance` steps itself, its step is
`Grid.advance`'s with the same objects (`Lifts`), faults included. -/
theorem advance_plain {x : OGrid} {n : Nat}
    (h : ∀ t, x.g.threads[n]? = some (.run t) → ∀ a tvs, t.asmAt = some (a, tvs) →
      a.objOp = false) :
    Lifts (x.advance L c n) (x.g.advance c n) x.o := by
  suffices e : x.advance L c n = lift (x.g.advance c n) x.o from e ▸ lifts_lift
  unfold advance
  dsimp only
  rcases hn : x.g.threads[n]? with _ | s
  · rfl
  · rcases s with t | _ | _
    · dsimp only
      rcases ha : t.asmAt with _ | ⟨a, tvs⟩
      · rfl
      · have hp := h t hn a tvs ha
        dsimp only
        rcases hf : t.frames.head? with _ | f
        · rfl
        · cases a <;> simp [AsmCall.objOp] at hp <;> rfl
    · rfl
    · rfl

/-- **A thread at no object operation fires as in `Grid`**, for every launch, contexts, choice,
state and thread: when thread `n` waits at no `Intrinsic.objOp` and no named barrier has an
arrival pending, its fire is `Grid.fire`'s with the same objects (`Lifts`), faults included. -/
theorem fire_plain {x : OGrid} {n : Nat}
    (h : ∀ t i args fn, x.g.threads[n]? = some (.wait t i args fn) → i.objOp = false)
    (ho : x.o.Idle) :
    Lifts (x.fire L c pick n) (x.g.fire L c n) x.o := by
  suffices e : x.fire L c pick n = lift (x.g.fire L c n) x.o from e ▸ lifts_lift
  unfold fire
  dsimp only
  rcases hn : x.g.threads[n]? with _ | s
  · simp [Grid.fire, hn, lift, bind, Except.bind, pure, Except.pure]
  · rcases s with t | ⟨t, i, args, fn⟩ | _
    · simp [Grid.fire, hn, lift, bind, Except.bind, pure, Except.pure]
    · have hi := h t i args fn hn
      dsimp only
      split
      all_goals first
        | (simp [Intrinsic.objOp] at hi; done)
        | rfl
        | simp [show ∀ k id, (x.o.cbar k id).cur = none from ho, lift]
    · simp [Grid.fire, hn, lift, bind, Except.bind, pure, Except.pure]

/-- The conditions of `advance_plain` and `fire_plain` at a grid whose threads run functions
with `Func.noObj` and wait at their calls (`Grid.AtCalls`), under contexts whose programs have
`Program.noObj`. -/
theorem plain_of {g : Grid} (hc : ∀ n, (c n).prog.noObj = true) (hg : g.FnsAll Func.noObj)
    (ha : g.AtCalls c) (n : Nat) :
    (∀ t, g.threads[n]? = some (.run t) → ∀ a tvs, t.asmAt = some (a, tvs) →
      a.objOp = false) ∧
    (∀ t i args fn, g.threads[n]? = some (.wait t i args fn) → i.objOp = false) := by
  refine ⟨fun t ht a tvs h => Thread.asmAt_plain (hg n _ ht) h, fun t i args fn ht => ?_⟩
  obtain ⟨-, -, -, -, -, -, gn, -, -, -, -, -, -, -, hl⟩ := ha n _ ht
  have hP := hc n
  simp only [Program.noObj, Bool.and_eq_true, List.all_eq_true] at hP
  obtain ⟨l₁, l₂, e, -⟩ := List.lookup_eq_some_iff.1 hl
  have hm : (gn, i) ∈ (c n).prog.intrinsics := by
    rw [e]
    exact List.mem_append_right _ List.mem_cons_self
  simpa only [Bool.not_eq_true'] using hP.1 _ hm

/-- **The steps of a grid at no object operation are `Grid.Step`'s**, for every launch, choice,
contexts whose programs have `Program.noObj`, and state whose threads run functions with
`Func.noObj`, wait at their calls and whose objects have no named-barrier arrival pending: a step
to `y` is a `Grid.Step` to `y.g` that keeps the objects, and every such grid step is a step. -/
theorem step_plain {x y : OGrid} (hc : ∀ n, (c n).prog.noObj = true)
    (hg : x.g.FnsAll Func.noObj) (ha : x.g.AtCalls c) (ho : x.o.Idle) :
    Step L c pick x y ↔ Grid.Step L c x.g y.g ∧ y.o = x.o := by
  constructor
  · rintro ⟨n, h | h⟩
    · obtain ⟨h, e⟩ := ((advance_plain (plain_of hc hg ha n).1).1 y).1 h
      exact ⟨⟨n, .inl h⟩, e⟩
    · obtain ⟨h, e⟩ := ((fire_plain (plain_of hc hg ha n).2 ho).1 y).1 h
      exact ⟨⟨n, .inr h⟩, e⟩
  · rintro ⟨⟨n, h | h⟩, e⟩
    · exact ⟨n, .inl (((advance_plain (plain_of hc hg ha n).1).1 y).2 ⟨h, e⟩)⟩
    · exact ⟨n, .inr (((fire_plain (plain_of hc hg ha n).2 ho).1 y).2 ⟨h, e⟩)⟩

/-- The functions of contexts whose programs have `Program.noObj` have `Func.noObj`. -/
theorem fns_of (hc : ∀ n, (c n).prog.noObj = true) :
    ∀ n, ∀ fn ∈ (c n).prog.module.funcs, fn.noObj = true := fun n fn hfn => by
  have := hc n
  simp only [Program.noObj, Bool.and_eq_true, Array.all_eq_true_iff_forall_mem] at this
  exact this.2 fn hfn

/-- **A grid at no object operation reaches on `OGrid` what it reaches on `Grid`**, for every
launch, choice, contexts whose programs have `Program.noObj`, grid whose threads run functions
with `Func.noObj` and wait at their calls, and objects with no named-barrier arrival pending: the
states `OGrid.Step` reaches from `⟨g, o⟩` are the grids `Grid.Step` reaches from `g`, each with
the objects `o`. -/
theorem reach_plain {g : Grid} {o : Objs} {y : OGrid} (hc : ∀ n, (c n).prog.noObj = true)
    (hg : g.FnsAll Func.noObj) (ha : g.AtCalls c) (ho : o.Idle) :
    Relation.ReflTransGen (Step L c pick) ⟨g, o⟩ y ↔
      Relation.ReflTransGen (Grid.Step L c) g y.g ∧ y.o = o := by
  have inv : ∀ {g'}, Relation.ReflTransGen (Grid.Step L c) g g' →
      g'.FnsAll Func.noObj ∧ g'.AtCalls c := fun hr =>
    ⟨Grid.reach_fnsAll (fns_of hc) hr hg, Grid.reach_atCalls hr ha⟩
  constructor
  · intro h
    induction h with
    | refl => exact ⟨.refl, rfl⟩
    | tail _ hs ih =>
      obtain ⟨hr, e⟩ := ih
      obtain ⟨hf, hac⟩ := inv hr
      obtain ⟨hs', e'⟩ := (step_plain hc hf hac (e ▸ ho)).1 hs
      exact ⟨hr.tail hs', e'.trans e⟩
  · rintro ⟨h, e⟩
    obtain ⟨g', o'⟩ := y
    simp only at h e
    subst e
    induction h with
    | refl => exact .refl
    | tail hr hs ih =>
      obtain ⟨hf, hac⟩ := inv hr
      exact ih.tail ((step_plain (x := ⟨_, o'⟩) (y := ⟨_, o'⟩) hc hf hac ho).2 ⟨hs, rfl⟩)

/-- **A start of a program without object operations runs on `OGrid` as on `Grid`**, for every
program with `Program.noObj`, kernel, launch, arguments, memory, address choice, oracle, choice of
the elected lane, and objects with no named-barrier arrival pending (`Objs.empty` among them):
the states `OGrid.Step` reaches from the start's grid with those objects are the grids
`Grid.Step` reaches, with the same objects, and at each of them every thread's step and fire is
`Grid.advance`'s and `Grid.fire`'s, faults included. So `Grid.Safe` and every other property of
the reachable grids of `Grid.Step` is the same property of the reachable states of `OGrid`. -/
theorem start_reach {prog : Program} {fn : Func} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid} {o : Objs} {y : OGrid}
    (h : Grid.start prog fn L args m ch ω = .ok (g, c)) (hP : prog.noObj = true)
    (ho : o.Idle) (hy : Relation.ReflTransGen (Step L c pick) ⟨g, o⟩ y) :
    Relation.ReflTransGen (Grid.Step L c) g y.g ∧ y.o = o ∧
      ∀ n, Lifts (y.advance L c n) (y.g.advance c n) y.o ∧
        Lifts (y.fire L c pick n) (y.g.fire L c n) y.o := by
  have hc : ∀ n, (c n).prog.noObj = true := fun n => (Grid.start_ctx h n).1 ▸ hP
  have hg : g.FnsAll Func.noObj := Grid.start_fnsAll h (by
    simp only [Program.noObj, Bool.and_eq_true] at hP; exact hP.2)
  have ha := Grid.start_atCalls h c
  obtain ⟨hr, e⟩ := (reach_plain hc hg ha ho).1 hy
  have hf : y.g.FnsAll Func.noObj := Grid.reach_fnsAll (fns_of hc) hr hg
  have hac := Grid.reach_atCalls hr ha
  refine ⟨hr, e, fun n => ⟨advance_plain (plain_of hc hf hac n).1,
    fire_plain (plain_of hc hf hac n).2 (e ▸ ho)⟩⟩

end OGrid

end MojoProof.Sem
