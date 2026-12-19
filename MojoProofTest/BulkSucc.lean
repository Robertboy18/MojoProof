import MojoProof.Bridge.BulkSucc
import MojoProof.Bridge.JobFix
import MojoProof.Kernels.QrscfFoot
import MojoProof.LLVM.Quote
import MojoProof.Sem.TensorCoreDef
import MojoProofTest.SymSeg

/-!
# The closure check at the compiled bulk copy kernel

Tests of MojoProof/Bridge/BulkSucc.lean at tests/foot/bulk_g2s.nvptx.ll (the kernel of
`MojoProofTest.BridgeJob.g2sText`, imported here by `mojo_import` as `g2s`), started on one thread
with its source at a buffer of 64 bytes and its destination 32 bytes into it, address choice and
oracle 0 and the lowest lane elected (`Elect.low`):

* `g2sCheck`: `AGrid.startCloses` with the per-state part of `Kernel.ABulkOrdF` as its test
  (`g2sP`: `Bridge.WWOrdT` of the fixed per-job image of the logged state's async interleaving)
  passes at depth 40, by evaluation; the one logged run stops after 28 steps (`g2sDepth`);
* `g2s_closes`: the same check at depth 40, decided by the kernel (`decide +kernel`);
* `g2s_ordF`: so the launch starts and every state of every logged run from its start, at that
  address choice, oracle and elected lane, passes `WWOrdT` (`AGrid.startCloses_sound`): the
  per-state part of `Kernel.ABulkOrdF` at one start of a compiled kernel, at every reachable state.
-/

namespace MojoProofTest.BulkSucc

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Bridge Relation

set_option mojo_import.root "tests/foot" in
mojo_import "bulk_g2s.nvptx.ll" as g2s

/-- The memory with one buffer of 64 bytes in space 1 at address 0x100, and its block. -/
def g2sMem : Mem × Nat := ({} : Mem).alloc g2s.prog.layout 1 64 16 true false .all 0x100 0x100

/-- One block of one thread. -/
def g2sL : Launch := { launch2 1 1 1 1 with acc := gridAcc }

/-- The source at the buffer, the destination 32 bytes into it. -/
def g2sArgs : List Val := [.ptr ⟨g2sMem.2, 0⟩, .ptr ⟨g2sMem.2, 32⟩]

/-- The lowest lane elected. -/
def g2sPick : Nat → Nat → Nat := fun _ m => Elect.low m

/-- The per-state part of `Kernel.ABulkOrdF`: the fixed per-job image of the logged state's async
interleaving passes `Bridge.WWOrdT`. -/
def g2sP (x : AGrid × List AGrid.AItem) : Bool := decide (WWOrdT (fixJ (ofBulk g2sL x)).toTrace)

/-- The length of the longest path from `x` along `AGrid.lsuccs` at contexts `c`, to depth `k`. -/
def g2sLongest (c : Nat → Ctx) : Nat → AGrid × List AGrid.AItem → Nat
  | 0, _ => 0
  | k + 1, x => ((AGrid.lsuccs g2sL c g2sPick x).map fun y => g2sLongest c k y + 1).foldl max 0

/-- The length of the longest logged run from the start, along `AGrid.lsuccs`, to depth `k`. -/
def g2sDepth (k : Nat) : Nat :=
  match Grid.start g2s.prog g2s.fn_0 g2sL g2sArgs g2sMem.1 (fun _ => 0) (fun _ _ => 0) with
  | .ok (g, c) => g2sLongest c k (AGrid.init ⟨g, Objs.empty⟩, [])
  | .error _ => 0

#guard g2sDepth 40 == 28

/-- The closure check at depth 40, by evaluation. -/
def g2sCheck : Bool :=
  AGrid.startCloses g2s.prog g2s.fn_0 g2sL g2sArgs g2sMem.1 (fun _ => 0) (fun _ _ => 0) g2sPick
    g2sP 40

#guard g2sCheck

/-- **The closure check passes at the compiled bulk copy kernel**, at depth 40, decided by the
kernel. -/
theorem g2s_closes :
    AGrid.startCloses g2s.prog g2s.fn_0 g2sL g2sArgs g2sMem.1 (fun _ => 0) (fun _ _ => 0) g2sPick
      g2sP 40 = true := by
  decide +kernel

/-- **The compiled bulk copy kernel passes the fixed per-job race check at every logged state of
one start**: started on one thread at address choice and oracle 0, the launch starts and, with
the lowest lane elected, every state of every logged run from `AGrid.init` of its grid with no
objects and the empty log has a fixed per-job image that passes `Bridge.WWOrdT`
(`AGrid.startCloses_sound` at `g2s_closes`). -/
theorem g2s_ordF : ∃ g c, Grid.start g2s.prog g2s.fn_0 g2sL g2sArgs g2sMem.1 (fun _ => 0)
      (fun _ _ => 0) = .ok (g, c) ∧
    ∀ x, ReflTransGen (AGrid.LBStep g2sL c g2sPick) (AGrid.init ⟨g, Objs.empty⟩, []) x →
      WWOrdT (fixJ (ofBulk g2sL x)).toTrace :=
  let ⟨g, c, hs, h⟩ := AGrid.startCloses_sound g2s_closes
  ⟨g, c, hs, fun x hx => of_decide_eq_true (h x hx)⟩

end MojoProofTest.BulkSucc
