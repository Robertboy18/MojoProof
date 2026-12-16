import MojoProof.Sym.Ring
import MojoProof.Sym.RingAsync
import MojoProofTest.Async

/-!
# Tests of the ring invariant of pipelined loops

Concrete instances of `MojoProof.Sym.Ring`'s premises and conclusions for one ring, three stages
(the shape of a three-stage TMA pipeline): each iteration's producer issues
mbarrier.arrive.expect_tx of 4096 bytes on its stage's object (expecting one arrival) and the copy
completes the 4096 bytes. Seven iterations are run and decided, the parities the consumer waits on
are listed, and a wait at the other parity is shown to report the phase complete before its
producer ran (the bug the parity rule excludes), each decided by `decide`; `init_start`,
`round_arrives`, `runTo_inv`, `wait_pending`, `wait_done` and `owns_apart` are instantiated at the
ring, the last four for every number of iterations, every state at the invariant or every byte.

The cp.async ring (`MojoProof.Sym.RingAsync`) at three stages of 16 bytes, each iteration two
copies of 8 bytes, the second reading 4 bytes and zero-filling 4: `pipeline_reads` instantiated
for every iteration and every run (every completion choice), and the lazy run of five iterations
decided at a byte the zero fill writes and one an earlier iteration's copy wrote first.
-/

namespace MojoProofTest.Ring

open MojoProof.Sem MojoProof.Sym.Ring

/-- One iteration's operations on its stage's object. -/
def ops : List MbarState.MbarOp := [.arriveExpectTx 4096, .completeTx 4096]

/-- The premise `Round` holds for the operations (from `round_tx`). -/
theorem ops_round : Round 1 ops := round_tx (by decide)

/-- Three objects initialized by `mbarrier.init 1`. -/
def st0 : Nat → MbarState := fun _ => start 1 0

/-- Seven iterations run, and the three objects are at the phases `uses 3 s 7` (3, 2, 2). -/
example : ((runTo 3 (fun _ => ops) st0 7).map fun st => [st 0, st 1, st 2]) =
    some [start 1 3, start 1 2, start 1 2] := by decide

/-- The same from the general theorem, for every number of iterations. -/
example (n : Nat) : ∃ st, runTo 3 (fun _ => ops) st0 n = some st ∧ Inv 3 1 n st :=
  runTo_inv (k := 3) (by decide) (fun _ => ops_round) n

/-- The stages and parities of iterations 0 to 6 of a ring of three. -/
example : (List.range 7).map (fun j => (stage 3 j, parity 3 j)) =
    [(0, 0), (1, 0), (2, 0), (0, 1), (1, 1), (2, 1), (0, 0)] := by decide

/-- After iterations 0 to 3 (the producer of iteration 3 ran, that of 4 not), iteration 4's
wait at its parity is pending and iteration 3's is complete. -/
example : ((runTo 3 (fun _ => ops) st0 4).map fun st =>
    ((st (stage 3 4)).parityDone (parity 3 4), (st (stage 3 3)).parityDone (parity 3 3))) =
    some (false, true) := by decide

/-- The wrong parity: iteration 4 waiting on parity `1 - parity 3 4` would see its stage's
earlier phase as complete before its own producer ran. -/
example : ((runTo 3 (fun _ => ops) st0 4).map fun st =>
    (st (stage 3 4)).parityDone (1 - parity 3 4)) = some true := by decide

/-- Iterations 4 and 6 (two apart, fewer than three) own disjoint 4096-byte buffers. -/
example (x : Nat) : Owns 0 4096 (stage 3 4) x → ¬ Owns 0 4096 (stage 3 6) x :=
  owns_apart (by decide) (by decide)

/-- `mbarrier.init 1` is the start of phase 0 of one arrival (`init_start`). -/
example : MbarState.init 1 = some (start 1 0) := init_start (by decide) (by decide)

/-- 32 arrivals of 1 complete a phase of 32 (`round_arrives`): a stage whose consumers are the
32 threads of a warp, each calling `mbarrier.arrive`. -/
example : Round 32 (MbarState.arrives 32) := round_arrives (by decide)

/-- At the invariant of every `n`, iteration `n`'s wait at its parity is pending
(`wait_pending`), for every state at it. -/
example (n : Nat) (st : Nat → MbarState) (h : Inv 3 1 n st) :
    (st (stage 3 n)).parityDone (parity 3 n) = false :=
  wait_pending (by decide) h (Nat.le_refl _) (by omega)

/-- At the invariant of every `n + 1`, iteration `n`'s wait at its parity is complete
(`wait_done`), for every state at it. -/
example (n : Nat) (st : Nat → MbarState) (h : Inv 3 1 (n + 1) st) :
    (st (stage 3 n)).parityDone (parity 3 n) = true :=
  wait_done (by decide) h (by omega) (by omega)

/-- Iteration `i`'s copies in a three-stage cp.async pipeline: into stage `stage 3 i`'s 16 bytes
at `slot 0 16 (stage 3 i)`, 8 bytes from global `4096 + 16 i` and 8 bytes of which 4 come from
global `4096 + 16 i + 8` and 4 are zeros. -/
def cps (i : Nat) : List AsyncCopy :=
  [⟨slot 0 16 (stage 3 i), 4096 + 16 * i, 8, 8⟩,
    ⟨slot 0 16 (stage 3 i) + 8, 4096 + 16 * i + 8, 8, 4⟩]

/-- The copies of iteration `i` write only stage `stage 3 i`'s bytes. -/
theorem cps_own : ∀ i, ∀ c ∈ cps i, ∀ x, c.Writes x → Owns 0 16 (stage 3 i) x := by
  intro i c hc x hx
  simp only [cps, List.mem_cons, List.mem_nil_iff, or_false] at hc
  rcases hc with rfl | rfl <;> simp only [AsyncCopy.Writes, Owns] at hx ⊢ <;> omega

/-- The copies of each iteration are disjoint. -/
theorem cps_dis : ∀ i, (cps i).Pairwise AsyncCopy.Disjoint := by
  intro i
  simp [cps, AsyncCopy.Disjoint]

/-- In every run through iteration `n`'s `wait_group 2`, for every `n`, the first 8 bytes of its
stage hold the global bytes its first copy read (`pipeline_reads`). -/
example (n : Nat) (gm sm : Nat → UInt8) {t : Async} (o : Nat) (ho : o < 8)
    (h : Async.Run Async.init (pipeline 3 cps (n + 1)) t) :
    t.smem gm sm (slot 0 16 (stage 3 n) + o) = gm (4096 + 16 * n + o) := by
  have := pipeline_reads (k := 3) (by decide) cps_own cps_dis n gm sm
    (c := ⟨slot 0 16 (stage 3 n), 4096 + 16 * n, 8, 8⟩) (by simp [cps]) ho h
  simpa [ho] using this

/-- In every run through iteration `n`'s `wait_group 2`, bytes 12 to 15 of its stage are the
second copy's zero fill. -/
example (n : Nat) (gm sm : Nat → UInt8) {t : Async} (o : Nat) (h4 : 4 ≤ o) (ho : o < 8)
    (h : Async.Run Async.init (pipeline 3 cps (n + 1)) t) :
    t.smem gm sm (slot 0 16 (stage 3 n) + 8 + o) = 0 := by
  have := pipeline_reads (k := 3) (by decide) cps_own cps_dis n gm sm
    (c := ⟨slot 0 16 (stage 3 n) + 8, 4096 + 16 * n + 8, 8, 4⟩) (by simp [cps]) ho h
  simpa [Nat.not_lt.2 h4] using this

/-- The lazy run of five iterations (a run, `Async.Run.lazy`) at stage `stage 3 4 = 1`, the global
memory's byte `a` being `a % 256` (`MojoProofTest.Async.gm`): byte 4 of the stage is iteration 4's
global byte `4096 + 64 + 4` (`% 256` = 68), overwriting iteration 1's; byte 13 is a zero of the
fill. -/
example : let t := Async.init.lazyRun (pipeline 3 cps 5)
    (t.smem MojoProofTest.Async.gm (fun _ => 7) (slot 0 16 1 + 4),
      t.smem MojoProofTest.Async.gm (fun _ => 7) (slot 0 16 1 + 13)) = (68, 0) := by decide

end MojoProofTest.Ring
