module

public import GPUCoreTest.FootprintToys

/-!
# `#footprint` on LANES.md A2's three toy theorems

The toys are in `GPUCoreTest/FootprintToys.lean`, another `module`, so their proofs and the body
of `toyPTX` are hidden here: `#footprint` reads the footprints that module computed when it was
written. Each output line is a clause with its identifiers, kinds, tier set and statuses.

The footprints of a module are computed when it is written, so a mark attached here to a
declaration of `GPUCoreTest/FootprintToys.lean` would be missed by every footprint that module
computed. `@[liveness_only]`, `@[clause]` and the linter's attributes therefore
reject a declaration of another module; the check after them shows the footprint unchanged.

Mutual inductive types: `MutA` has a constructor taking a `MutB`, and `MutB` one
taking a `MutA` and one taking the contradicted clause `MutualClause`. The four constants and
their constructors form one recursive component of the walk, so each has the clause in its
footprint whichever is walked first: `#footprint MutB MutA` walks `MutB` first, in one state, and
`#footprint MutA MutB` walks `MutA` first. A walk that cached `MutA`'s footprint before
finishing `MutB` would print no clause for `MutA` in the first order. A theorem over `MutA` alone
reaches the clause and is rejected by R2. GPUCoreTest/Release.lean repeats the tests over the
types of GPUCoreTest/ReleaseToys.lean, through the footprints that module exported.
-/

namespace GPUCore.Tests.Footprint

/--
info: footprint of GPUCore.Tests.Footprint.write_before_read: 3 clauses
  GPUCore.Tests.Footprint.ReadAfterWait: TOY-PO-READ (mem), tiers {stated}, status {active}
  GPUCore.Tests.Footprint.WaitAfterArrive: TOY-BAR-WAIT (mem), tiers {stated}, status {active}
  GPUCore.Tests.Footprint.WriteBeforeArrive: TOY-PO-WRITE (mem), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint write_before_read

/--
info: footprint of GPUCore.Tests.Footprint.toy_ptx_ordered: 3 clauses
  GPUCore.Tests.Footprint.BarPhase: TOY-R-BAR-PHASE (mem), tiers {reading, measured}, status {active}
  GPUCore.Tests.Footprint.ReadAfterWait: TOY-PO-READ (mem), tiers {stated}, status {active}
  GPUCore.Tests.Footprint.WriteBeforeArrive: TOY-PO-WRITE (mem), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint toy_ptx_ordered

/--
info: footprint of GPUCore.Tests.Footprint.launch_order_toy: 3 clauses
  GPUCore.Tests.Footprint.LaunchOrder: TOY-LAUNCH-ORDER (prog), tiers {denied}, status {active}
  GPUCore.Tests.Footprint.WaitAfterArrive: TOY-BAR-WAIT (mem), tiers {stated}, status {active}
  GPUCore.Tests.Footprint.WriteBeforeArrive: TOY-PO-WRITE (mem), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint launch_order_toy

/-! ## Marks on a declaration of another module are rejected -/

/--
error: liveness_only: GPUCore.Tests.Footprint.write_before_read is declared in the module GPUCoreTest.FootprintToys; the attribute may only be attached in the module that declares it
-/
#guard_msgs in
attribute [liveness_only] write_before_read

/--
error: clause: GPUCore.Tests.Footprint.write_before_read is declared in the module GPUCoreTest.FootprintToys; the attribute may only be attached in the module that declares it
-/
#guard_msgs in
attribute [clause launchOrderDenied] write_before_read

/--
error: stated_text: GPUCore.Tests.Footprint.launch_order_toy is declared in the module GPUCoreTest.FootprintToys; the attribute may only be attached in the module that declares it
-/
#guard_msgs in
attribute [stated_text] launch_order_toy

/--
info: footprint of GPUCore.Tests.Footprint.write_before_read: 3 clauses
  GPUCore.Tests.Footprint.ReadAfterWait: TOY-PO-READ (mem), tiers {stated}, status {active}
  GPUCore.Tests.Footprint.WaitAfterArrive: TOY-BAR-WAIT (mem), tiers {stated}, status {active}
  GPUCore.Tests.Footprint.WriteBeforeArrive: TOY-PO-WRITE (mem), tiers {stated}, status {active}
-/
#guard_msgs in
#footprint write_before_read

/-! ## Mutual inductive types -/

public section

/-- The toy document of the mutual tests, with a placeholder digest. The entries of a clause are
read when `@[clause]` is applied, so the document they name is declared here, where its body is
visible. -/
def mutualDoc : Doc :=
  { key := "ptx-isa", version := "9.5, page dated 2026-11-02", digest := "toy" }

/-- A toy entry of the mutual tests: stated, contradicted. -/
def mutualContradicted : Entry :=
  { id := "TOY-MUTUAL", kind := "mem",
    ev := .stated { doc := mutualDoc, sec := "toy", text := "toy" },
    status := .contradicted "a toy observation", dir := "equal" }

/-- A toy clause with the contradicted entry `mutualContradicted`. -/
@[clause mutualContradicted]
def MutualClause (n : Nat) : Prop := n = 0

mutual

/-- A toy type, mutual with `MutB`: a `MutA` holds a `MutB`. -/
inductive MutA where
  /-- A `MutA` from a `MutB`. -/
  | ofB (b : MutB)

/-- A toy type, mutual with `MutA`: a `MutB` holds a `MutA` or a proof of `MutualClause 0`. -/
inductive MutB where
  /-- A `MutB` from a `MutA`. -/
  | ofA (a : MutA)
  /-- A `MutB` from a proof of the clause. -/
  | ofClause (h : MutualClause 0)

end

/--
info: footprint of GPUCore.Tests.Footprint.MutB: 1 clause
  GPUCore.Tests.Footprint.MutualClause: TOY-MUTUAL (mem), tiers {stated}, status {contradicted}
---
info: footprint of GPUCore.Tests.Footprint.MutA: 1 clause
  GPUCore.Tests.Footprint.MutualClause: TOY-MUTUAL (mem), tiers {stated}, status {contradicted}
-/
#guard_msgs in
#footprint MutB MutA

/--
info: footprint of GPUCore.Tests.Footprint.MutA: 1 clause
  GPUCore.Tests.Footprint.MutualClause: TOY-MUTUAL (mem), tiers {stated}, status {contradicted}
---
info: footprint of GPUCore.Tests.Footprint.MutB: 1 clause
  GPUCore.Tests.Footprint.MutualClause: TOY-MUTUAL (mem), tiers {stated}, status {contradicted}
-/
#guard_msgs in
#footprint MutA MutB

/-- **Mutant.** A theorem over `MutA` alone, which reaches `MutualClause` through `MutB`. -/
@[stratum E]
theorem over_mutA (a : MutA) : a = a := rfl

/--
error: R2: GPUCore.Tests.Footprint.over_mutA reaches the clause GPUCore.Tests.Footprint.MutualClause, with the status {contradicted}
-/
#guard_msgs in
#lint_strata over_mutA

end

end GPUCore.Tests.Footprint
