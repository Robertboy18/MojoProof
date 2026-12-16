import MojoProof.Sem.Visible
import MojoProof.Sem.Spec

/-!
# Sequential consistency of the grid as a corollary of the memory model

The grid machine (`MojoProof.Sem.Grid.Step`) has no asynchronous operation: its core events
(`Event.toCore`, at the core machine `sig`) are accesses of the one proxy and rendezvous of the
barriers of a block. Its one memory gives each load the byte of the last store of the
interleaving, which is `MojoProof.Sem.SC` of the trace (a reading, docs/TRUST.md, T13). This
module relates that reading to the memory model of MojoProof/Sem/Visible.lean, at every grid
reachable from every start, for every launch and contexts:

* `Grid.consistent_sc`: in every reachable grid of a race-free start (`Grid.RaceFree`) whose trace
  has no pair of accesses the race check exempts (two updates by one commuting operation on the
  same bytes, `sigExempt`), every assignment of the bytes read that the model allows is the
  sequentially consistent one, the grid's. The other way, that the grid's sequentially
  consistent bytes are allowed, holds at every trace with no premise
  (`MojoProof.Sem.SC.consistent`). So at such grids the model's results are exactly the grid's.

The premise on exempt pairs is needed: MojoProofTest/MemModel.lean gives a trace that the race
check passes, of two such updates, at which the model allows two bytes for one read.
-/

namespace MojoProof.Sem

open MojoProof.Core Relation

/-- **The grid is the model's SC case.** At every grid `g` reachable from a race-free start `g₀`
(every launch `L` and contexts `c`) whose trace has no pair of accesses exempt from the race
check, every assignment `rd` of the bytes read that the memory model allows, from every initial
bytes `m₀` and written bytes `wr`, is the sequentially consistent one (`SC`). -/
theorem Grid.consistent_sc {L : Launch} {c : Nat → Ctx} {g₀ g : Grid}
    (hr : Grid.RaceFree L c g₀) (hg : ReflTransGen (Grid.Step L c) g₀ g)
    (hx : ∀ (i j : Nat) (a b : sig.Access),
      (g.mem.trace.map (Event.toCore L)).reverse[i]? = some (MojoProof.Core.Event.access a) →
      (g.mem.trace.map (Event.toCore L)).reverse[j]? = some (MojoProof.Core.Event.access b) →
      sig.exempt a b = false)
    {m₀ : sig.Loc → sig.Byte} {wr rd : Nat → sig.Loc → sig.Byte}
    (h : Consistent sig (g.mem.trace.map (Event.toCore L)).reverse m₀ wr rd) :
    SC sig (g.mem.trace.map (Event.toCore L)).reverse m₀ wr rd :=
  h.sc (Synced.of_not_racy (fun hc => by simp [← racy_iff, hr g hg] at hc) hx)

end MojoProof.Sem
