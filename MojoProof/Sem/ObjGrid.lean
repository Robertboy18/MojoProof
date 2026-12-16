import MojoProof.Sem.Grid
import MojoProof.Sem.Mbarrier
import MojoProof.Sem.CountBar
import MojoProof.Sem.Elect
import MojoProof.LLVM.Asm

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
  mbarrier.arrive.expect_tx an `arriveExpectTx`; `cp.async.mbarrier.arrive` (9.7.15.16.18) is
  its issue (`MbarState.MbarOp.cpIssue`) then its arrive-on, at once, since the thread has no
  `cp.async` in flight: the semantics runs no copy of `cp.async` (the inline-assembly copies are
  refused at `exec`), so "the completion of all prior cp.async operations initiated by the
  executing thread" has happened. The state an arrive returns, which PTX leaves opaque, is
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

Limits: no copy in flight (bulk copies and `cp.async` stay refused:
`MbarState.MbarOp.completeTx` is never an operation here), one CTA's objects only (no
`.shared::cluster` operand), no `mbarrier.inval`, and no memory ordering: the log records the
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
module docstring), with the choice `pick` of the elected lane; otherwise `Grid.fire`'s. -/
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
  let state : Option Val := if fn.ret == .void then none else some .undef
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
  | .mbarrier .cpArrive, [p] | .mbarrier .cpArriveNoinc, [p] => do
    let a ← mbarAt l g.mem (c n).who p
    let (o₁, _) ← o.mbarOp k a (.cpIssue (i matches .mbarrier .cpArriveNoinc))
    let (o₂, ph) ← o₁.mbarOp k a (.arrive 1)
    resume [n] (fun _ => none) (o₂.note n (.mbar k a) true ph)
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
took one. -/
def runThread (L : Launch) (c : Nat → Ctx) (n : Nat) : Nat → OGrid → Except Fault (OGrid × Bool)
  | 0, _ => throw (.unsupported "out of fuel")
  | fuel + 1, x => do
    match ← x.advance L c n with
    | some y => return ((← runThread L c n fuel y).1, true)
    | none => pure (x, false)

/-- Threads `ns` run in turn until each waits, blocks or returns; with whether one took a step. -/
def runAll (L : Launch) (c : Nat → Ctx) (fuel : Nat) :
    List Nat → OGrid → Except Fault (OGrid × Bool)
  | [], x => pure (x, false)
  | n :: ns, x => do
    let (y, b) ← runThread L c n fuel x
    let (z, b') ← runAll L c fuel ns y
    return (z, b || b')

/-- The collective calls threads `ns` wait at complete in turn, where they can; with whether one
did. -/
def fireAll (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) :
    List Nat → OGrid → Except Fault (OGrid × Bool)
  | [], x => pure (x, false)
  | n :: ns, x => do
    match ← x.fire L c pick n with
    | some y => return ((← fireAll L c pick ns y).1, true)
    | none => fireAll L c pick ns x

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
      Relation.ReflTransGen (Step L c pick) x y
  | 0, x, y, b, h => by simp [runThread] at h
  | fuel + 1, x, y, b, h => by
    simp only [runThread, bind, Except.bind] at h
    split at h
    · cases h
    · rename_i o ho
      cases o with
      | none => cases h; exact .refl
      | some x₁ =>
        simp only [pure, Except.pure] at h
        split at h
        · cases h
        · rename_i p hp
          cases h
          exact .head ⟨n, .inl ho⟩ (runThread_reach hp)

/-- What `OGrid.runAll` returns is reachable by `OGrid.Step`, for every launch, contexts,
choice, fuel, threads and state. -/
theorem runAll_reach {fuel : Nat} :
    ∀ {ns : List Nat} {x y : OGrid} {b : Bool}, runAll L c fuel ns x = .ok (y, b) →
      Relation.ReflTransGen (Step L c pick) x y
  | [], x, y, b, h => by cases h; exact .refl
  | n :: ns, x, y, b, h => by
    simp only [runAll, bind, Except.bind] at h
    split at h
    · cases h
    · rename_i p h₁
      split at h
      · cases h
      · rename_i q h₂
        cases h
        exact (runThread_reach h₁).trans (runAll_reach h₂)

/-- What `OGrid.fireAll` returns is reachable by `OGrid.Step`, for every launch, contexts,
choice, threads and state. -/
theorem fireAll_reach :
    ∀ {ns : List Nat} {x y : OGrid} {b : Bool}, fireAll L c pick ns x = .ok (y, b) →
      Relation.ReflTransGen (Step L c pick) x y
  | [], x, y, b, h => by cases h; exact .refl
  | n :: ns, x, y, b, h => by
    simp only [fireAll, bind, Except.bind] at h
    split at h
    · cases h
    · rename_i o ho
      cases o with
      | none => exact fireAll_reach h
      | some x₁ =>
        simp only [pure, Except.pure] at h
        split at h
        · cases h
        · rename_i p hp
          cases h
          exact .head ⟨n, .inr ho⟩ (fireAll_reach hp)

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

end MojoProof.Sem
