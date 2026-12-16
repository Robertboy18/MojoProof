import MojoProof.Core.Sig
import MojoProof.LLVM.Syntax
import MojoProof.Sem.Value
import Mathlib.Order.Fin.Basic

/-!
# The events of the async-aware memory model

The vocabulary of the execution model of docs/proofs/memory-model.md: the operations of the
asynchronous subset (mbarrier, `cp.async` and `cp.async.bulk`/TMA, `fence.proxy.async`, the
barriers, `elect.sync`, the votes and the atomics) as events (`Ev`), and each event's
synchronization in the core's terms (`Ev.core`): accesses, rendezvous, releases and acquires of
phases of synchronization objects (`SyncObj`), and proxy fences, by threads and by asynchronous
jobs, over the core machine `asig`. `MojoProof.Sem.Vis` (MojoProof/Sem/Visible.lean) says what a
read may return from these edges. The reading of PTX ISA 9.5 each constructor's docstring gives is
trusted (docs/TRUST.md, T13).

Definitions only; nothing is proved here.
* `Proxy`: the generic proxy and the async proxy (PTX 8.6).
* `SyncObj`: a CTA barrier, the cluster barrier, an mbarrier, the completion of a job, the issue
  of a job.
* `AAgent`, `src`, `dst`: a thread, or the reading or the writing side of a job.
* `asig`: the core machine of the model: threads and job sides numbered by `Nat`, the grid's bytes
  (`Nat × Int`, `MemByte`), `RmwOp` updates, the two proxies, the objects `SyncObj`, and no race
  exemption. It has no steps (`advance` and `fire` answer `none`): the model is about traces, and
  `trace` is the state itself.
* `Quiet`: the operations that add no edge.
* `Ev`, `Ev.core`, `Ev.trace`: the events and their core events, in order.
-/

namespace MojoProof.Sem

open MojoProof.LLVM

/-- The proxies of PTX ISA 9.5, section 8.6: the generic proxy of ordinary loads and stores (and
of non-bulk `cp.async`, a weak generic-proxy operation), and the async proxy of `cp.async.bulk`,
TMA and the other bulk operations. -/
inductive Proxy
  /-- The generic proxy. -/
  | generic
  /-- The async proxy. -/
  | async
  deriving DecidableEq, Repr, Inhabited

/-- The synchronization objects whose phases releases and acquires name. -/
inductive SyncObj
  /-- CTA barrier number `id` (`bar.sync`, `bar.arrive`, `barrier.cta`; `__syncthreads` is
  barrier `0`). -/
  | bar (id : Nat)
  /-- The cluster barrier (`barrier.cluster.arrive`, `barrier.cluster.wait`). -/
  | cluster
  /-- The mbarrier object at offset `off` of shared buffer `buf`. -/
  | mbar (buf : Nat) (off : Int)
  /-- The completion of asynchronous job `j`, which `cp.async.wait_group`, `cp.async.wait_all`
  and `cp.async.bulk.wait_group` wait for. -/
  | job (j : Nat)
  /-- The issue of asynchronous job `j` by its thread. -/
  | issue (j : Nat)
  deriving DecidableEq, Repr

/-- An agent of the model: thread `t`, or a side of asynchronous job `j`: `(j, false)` its reads
(`src`), `(j, true)` its writes and its completion (`dst`). The two sides are two agents so that
the issue orders the thread's earlier accesses before the job's reads only, and the completion
does not carry them (PTX ISA 9.5, section 8.9.1.1: the complete-tx of a `cp.async.bulk` "does not
transitively establish ordering with respect to prior instructions from the issuing thread"). -/
abbrev AAgent := MojoProof.Core.Agent Nat (Nat × Bool)

/-- The reading side of job `j`. -/
def src (j : Nat) : AAgent := .job (j, false)

/-- The writing and completing side of job `j`. -/
def dst (j : Nat) : AAgent := .job (j, true)

/-- An access of the model: its agent, buffer, offset, length, kind (an update names its
`RmwOp`) and proxy. -/
abbrev AAccess := MojoProof.Core.Access AAgent Nat RmwOp Proxy

/-- A core event of the model. -/
abbrev AEvent := MojoProof.Core.Event AAgent Nat RmwOp Proxy SyncObj

/-- **The core machine of the model.** Threads and the sides of jobs are numbers, a byte is a byte
of a grid buffer (`(buf, off)`, holding a `MemByte`), updates are `RmwOp`s, the proxies are
`Proxy`'s and the objects `SyncObj`'s; no pair of accesses is exempt from the race check, so two
unordered updates race. It has one level and no steps: a state is a trace (`trace` is the
identity) and `advance` and `fire` answer `none`, since the model is about traces
(MojoProof/Sem/Visible.lean), not about a scheduler. -/
@[reducible] def asig : MojoProof.Core.Sig where
  Launch := Unit
  Tid := Nat
  Job := Nat × Bool
  threads _ := []
  Level := Fin 1
  Gid := Unit
  group _ _ _ := ()
  levelOf _ := 0
  members _ _ := []
  Space := Unit
  home _ := 0
  Loc := Nat × Int
  space _ := ()
  Byte := MemByte
  Buf := Nat
  place b i := (b, i)
  placeInj := some ⟨fun h => Prod.mk.inj h⟩
  Meta := Unit
  Bytes := Unit
  byteAt _ _ := none
  metaAt _ _ := none
  Op := RmwOp
  commutes _ := false
  combine _ _ _ := none
  Proxy := Proxy
  exempt _ _ := false
  Obj := SyncObj
  Prog := Unit
  Val := Unit
  Mem := Unit
  memBytes _ := ()
  Choice := Unit
  FloatSite := Unit
  site _ _ := 0
  State := List AEvent
  Thread := Unit
  Site := Unit
  Call := Unit
  CollKind := Unit
  kindOf _ := ()
  operandsOf _ := []
  siteOf _ := none
  level _ := 0
  orders _ := false
  Fault := Unit
  launchOf _ := ()
  status _ _ := .done
  jobs _ := []
  landed _ _ := false
  bytes _ := ()
  trace s := s
  pending _ _ := []
  firePending _ _ := []
  reads _ _ := []
  resume k _ := k
  start _ _ _ _ _ := .ok []
  advance _ _ := .ok none
  fire _ _ := .ok none
  Same s s' := s = s'
  Agree s _ s' := s = s'
  Delta := Unit
  apply s _ _ := s
  Closed _ _ := True
  ArgsOk _ _ _ := True
  StartOk _ _ := True
  ValidLaunch _ := True
  launchCells _ := []
  endLaunch m _ := m

/-- The operations that add no edge: PTX ISA 9.5 orders no memory by them, or the model does not
use the order they give. -/
inductive Quiet
  /-- `mbarrier.init`: sets the mbarrier's counts (section 9.7.15.16.12). -/
  | init
  /-- `mbarrier.expect_tx`: raises the pending transaction count; no release semantics. -/
  | expectTx
  /-- `mbarrier.try_wait` or `test_wait` returning False: the phase has not completed, so no
  acquire happens (section 9.7.15.16.19). -/
  | waitFails
  /-- `elect.sync`: picks one lane; no memory ordering (section 9.7.15.15). -/
  | elect
  /-- A vote (`vote.sync`, `__ballot_sync`) or a shuffle: no memory ordering. -/
  | vote
  /-- A `.relaxed` `mbarrier.arrive`, `mbarrier.try_wait` or `barrier.cluster.arrive`: no
  release or acquire semantics (sections 9.7.15.16.16, 9.7.15.16.19, 9.7.15.3). -/
  | relaxed
  /-- `fence.sc`, `fence.acq_rel` or `membar` without an observing flag: alone it creates no
  synchronizes-with edge; the edge between morally strong accesses it would give is not
  modeled (conservative: fewer edges, more races). -/
  | fence
  deriving DecidableEq, Repr

/-- The events of the model, each with the PTX ISA 9.5 section its edges read. -/
inductive Ev
  /-- An access: a load, a store or an atomic update (`atom`, `red`, `atomicrmw`) through a
  proxy. An atomic's ordering adds no edge (conservative). -/
  | access (a : AAccess)
  /-- Thread `t` issues asynchronous job `j` (`cp.async`, `cp.async.bulk`, a TMA copy): the
  job's reads (`src j`) are ordered after the thread's earlier operations (section 8.9.1.1), as a
  rendezvous of the thread and `src j`. The job's writes (`dst j`) are not ordered after them
  (conservative: an earlier read of the thread races with the copy's write of the same byte), so
  the job's completion carries no earlier access of the thread. -/
  | issue (t j : Nat)
  /-- Job `j`'s copy has landed, by its writing side `dst j`: for a bulk copy (`bulk`, async
  proxy) the implicit generic-async proxy fence of its completion (section 9.7.10.28.2: "The
  completion of a cp{.reduce}.async.bulk operation is followed by an implicit generic-async
  proxy fence"), then the release of the job's completion. -/
  | land (j : Nat) (bulk : Bool)
  /-- Thread `t` waits for the completion of jobs `js` (`cp.async.wait_group`,
  `cp.async.wait_all`, `cp.async.bulk.wait_group`): an acquire of each (sections 9.7.10.28.3.3
  and 9.7.10.28.6.2: the writes of a cp.async become visible after the wait). -/
  | waitJobs (t : Nat) (js : List Nat)
  /-- Agent `w` releases phase `ph` of object `o`: `mbarrier.arrive` (and `arrive.expect_tx`,
  release at CTA scope), a job's complete-tx on an mbarrier by `dst j` (release at cluster
  scope), `bar.arrive`, `barrier.cluster.arrive`. -/
  | arrive (w : AAgent) (o : SyncObj) (ph : Nat)
  /-- Thread `t` acquires phase `ph` of object `o`: `mbarrier.try_wait` or `test_wait` returning
  True for the phase of parity `ph % 2` (section 9.7.15.16.19: the accesses before the arrives of
  the completed phase become visible), `barrier.cluster.wait`, the waiting side of `bar.sync`
  after `bar.arrive` (section 8.9.4). -/
  | acquire (t : Nat) (o : SyncObj) (ph : Nat)
  /-- `cp.async.mbarrier.arrive` as job `a` (by `dst a`): the arrive-on is ordered after the
  memory operations of the thread's prior cp.async jobs `js` and no other instruction of the thread
  (section 8.9.1.1), so `dst a` acquires each job's completion, then releases phase `ph` of
  mbarrier `o`. -/
  | cpArrive (a : Nat) (js : List Nat) (o : SyncObj) (ph : Nat)
  /-- A barrier completion of threads `ts` at object `o` (`bar.sync`, `barrier.sync`,
  `__syncthreads` with every participant): a rendezvous (section 8.9.4). -/
  | bar (o : SyncObj) (ts : List Nat)
  /-- Thread `t`'s `fence.proxy.async`: a bi-directional proxy fence between the generic and the
  async proxy (section 9.7.15.4). -/
  | proxyFence (t : Nat)
  /-- Agent `w`'s operation that adds no edge (`Quiet`). -/
  | quiet (w : AAgent) (k : Quiet)

/-- The core events of an event, in order. -/
def Ev.core : Ev → List AEvent
  | .access a => [.access a]
  | .issue t j => [.sync (.issue j) [.thread t, src j]]
  | .land j bulk =>
    (if bulk then [.fence (dst j) .async .generic] else []) ++ [.rel (dst j) (.job j) 0]
  | .waitJobs t js => js.map fun j => .acq (.thread t) (.job j) 0
  | .arrive w o ph => [.rel w o ph]
  | .acquire t o ph => [.acq (.thread t) o ph]
  | .cpArrive a js o ph => js.map (fun j => .acq (dst a) (.job j) 0) ++ [.rel (dst a) o ph]
  | .bar o ts => [.sync o (ts.map .thread)]
  | .proxyFence t => [.fence (.thread t) .generic .async, .fence (.thread t) .async .generic]
  | .quiet _ _ => []

/-- The core trace of a list of events, oldest first. -/
def Ev.trace (es : List Ev) : List asig.Event :=
  es.flatMap Ev.core

end MojoProof.Sem
