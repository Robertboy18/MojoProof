import MojoProof.Kernels.CumsumFoot
import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.FootProd
import MojoProof.Kernels.Vadd
import MojoProofTest.FootXor

/-!
# A footprint whose count is a product guard, end to end

A kernel written by hand, not compiled (tests/foot/prod_guard.nvptx.ll): thread `i`, the global
index `ctaid.x * ntid.x + tid.x` (node 9 of the entry), checks `icmp sge i64 i, %1 * %2 * %3`
(node 12; the product `mul i64 (mul i64 %1, %2), %3` of three `i64` word parameters, no `nuw` or
`nsw` flag, as in repeat_interleave's guard), and when the check is false loads the buffer's
`float` at cell `i`, adds it to itself and stores the sum back to cell `i`. No guard reads a
word or a literal count there (`Kernel.guardBound`), so `Kernel.guardCnt` reads the product
(`Kernel.guardProd`) and the buffer's extent is the product extent of parameters 1, 2 and 3
(`Kernel.prodExt`) times 4 bytes; the three are the footprint's scalars at 64 bits
(`Kernel.prodScalars`).

* `pgFam` (`mojo_foot`): `Kernel.Safe` at every launch of the footprint's launch test, every
  arguments and memory of its caller's side, every admission.
* `args6`, `mem6`: the words 2, 3 and 1 (product 6) and a writable buffer of 6 floats holding 0
  to 5; `pre6`: the caller's side there; `test_launch`: one block of 8 threads, valid, of the
  launch test, and the start accepting it; `safe6`: `pgFam` there.
* `prod_lt5`: `Kernel.guardProd_lt` at that launch, thread 5 and the valuation `prodV 5`, whose
  registers naming parameters hold `args6`'s values: the check is false there (5 is not at least
  6), so thread 5's cell, 5, is below the product's value 6 (both evaluated after it). At
  thread 6 the check is true (`prod_chk6`), the thread passing no access.
* `pre6_big`: with the words 2, 3 and 2 (product 12) the caller's side fails at `mem6`, the
  buffer's test (`Kernel.FootBuf.ok?` at `prodExt [1, 2, 3]` times 4 bytes) failing.
* `pre6_wrap`: with the words `2 ^ 32`, `2 ^ 32` and 1, whose product in 64 bits is 0
  (`wrap_zero`), the caller's side fails at `mem6`: the extent is the product of the arguments'
  numbers, `2 ^ 66` bytes, not of the words, while each argument passes its scalar's test.

One program (this hand-written IR), every launch; the callers are one launch, arguments and
memory each. The module imports MojoProof.Kernels.Vadd and MojoProof.Kernels.CumsumFoot and sets
`mojo_kernel.share`, so that the exit block is block 3 of `Kernels.cumsumClear`'s function
(`mojo_import`) and its summary `Kernels.vadd.b3` (`mojo_foot`), not definitions of the same
values again.
-/

namespace MojoProofTest.ProdFoot

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.FootGuard
open MojoProofTest.FootXor (noPhi_of_all)

set_option mojo_import.root "tests/foot" in
mojo_import "prod_guard.nvptx.ll" as pg

set_option mojo_kernel.share true in
mojo_foot pgFam := pg.prog pg.fn_0

-- The footprint: the one buffer read and written at the product of parameters 1, 2 and 3 times
-- 4 bytes; the three parameters its scalars at 64 bits. The paths: the check true (block 4 to
-- the exit) and false (through the access).
#guard pgFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes, e.xor)) ==
  [(0, .mul (Kernel.prodExt [1, 2, 3]) (.const 4), true, true, none)]
#guard pgFam.foot.scalars ==
  [{ param := 1, width := 64, bound := 2 ^ 63 }, { param := 2, width := 64, bound := 2 ^ 63 },
    { param := 3, width := 64, bound := 2 ^ 63 }]
#guard pgFam.paths.map (·.map (·.1)) == [[4, 18], [4, 19, 18]]
-- The product factors, of which the field `ints` asks a word (`Kernel.Foot.factors`).
#guard pgFam.foot.factors == [1, 2, 3]
example := pgFam.wit

/-- The arguments: the buffer at block 1 (`MojoProofTest.FootHalf.buf`) and the `i64` words 2, 3
and 1. -/
def args6 : List Val :=
  [MojoProofTest.FootHalf.buf 1, Witness.int 64 2, Witness.int 64 3, Witness.int 64 1]

/-- The caller's memory: a writable buffer of 6 cells of 4 bytes holding 0 to 5 (24 bytes), block
1 (`Witness.mem`). -/
def mem6 : Mem := Witness.mem pg.prog.layout [(4, List.range 6)] [false]

/-- **A caller of the footprint**: `args6` and `mem6` meet every field of `pgFam.foot.Pre`:
`Kernel.Foot.pre?_sound` at the test `pre?`, evaluated by the kernel. -/
theorem pre6 : pgFam.foot.Pre pg.fn_0 pg.prog.layout args6 mem6 :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel)

/-- **The launch**: one block of 8 threads is valid and passes the footprint's launch test, and
the start accepts it with `args6` and `mem6` (`Kernel.Foot.Pre.start` at `pre6`, for every address
choice `ch` and oracle; the module has no global). -/
theorem test_launch (ch : Nat → Nat) (oracle : Nat → Nat → Nat) :
    (launch2 1 1 8 1).Valid ∧ pgFam.foot.launch (launch2 1 1 8 1) = true ∧
      ∃ g c, Grid.start pg.prog pg.fn_0 (launch2 1 1 8 1) args6 mem6 ch oracle = .ok (g, c) :=
  have hL : pgFam.foot.launch (launch2 1 1 8 1) = true := by decide +kernel
  ⟨launch2_valid (by decide), hL,
    Kernel.Foot.Pre.start pgFam.foot_eq hL pre6 rfl
      (fun g hg => by rw [show pg.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch oracle⟩

/-- **`pgFam` has a caller**: at `test_launch`'s launch, `args6` and `mem6` (`pre6`), at every
admission. A test at this one launch, arguments and memory. -/
theorem safe6 (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe pg.prog pg.fn_0 (launch2 1 1 8 1) args6 mem6 adm (fun m => some m.blocks) :=
  pgFam (test_launch id (fun _ _ => 0)).2.1 pre6

/-- The valuation of `pg`'s function at thread `n` of `launch2 1 1 8 1` and memory `mem6`, whose
registers naming parameter `q` (`Kernel.paramOf`) hold `args6`'s value `q`, and no other register
a value. -/
def prodV (n : Nat) : Valuation :=
  ⟨⟨pg.prog, fun _ => none, (launch2 1 1 8 1).env n, ⟨n, n / 8⟩, id, id⟩, pg.fn_0, 0, mem6,
    fun r => (Kernel.paramOf pg.fn_0 r).bind fun q => args6[q]?, fun _ => none⟩

/-- **`Kernel.guardProd_lt` at `pg`**, thread 5 of `launch2 1 1 8 1` with `args6`: the check
`i ≥ %1 * %2 * %3` (node 12 of the entry) is false there, and `Kernel.guardProd` reads it as a
bound by the product of parameters 1, 2 and 3 at 64 bits of the global index (node 9), so the
thread's cell is below the product extent's value at `args6`. Each premise by evaluation, `hr` by
`prodV`'s registers. -/
theorem prod_lt5 :
    Kernel.cellOf pg.fn_0 (launch2 1 1 8 1) 5 < (Kernel.prodExt [1, 2, 3]).eval args6 :=
  Kernel.guardProd_lt (fuel := 4) (V := prodV 5) (l := 4) (ds := pgFam.b0.obls) (S := pgFam.b0)
    (ps := []) (ps₁ := []) (ps₂ := []) (y := .node 9) (k := .inr (1, .node 9)) (c := .node 12)
    (pol := false) (qs := [1, 2, 3]) (w₀ := 64) pgFam.foot_eq (by decide +kernel) (by decide)
    (noPhi_of_all (by decide +kernel)) List.nil_prefix List.nil_prefix rfl rfl rfl
    (by decide +kernel) (by decide +kernel) (by decide +kernel) (by rfl) fun q hq => by
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl | rfl <;>
        exact ⟨_, rfl, fun r hr => by simp only [prodV, hr, Option.bind_some]; rfl⟩

-- What `prod_lt5` says, evaluated: thread 5's cell is 5 and the product's value 6.
example : Kernel.cellOf pg.fn_0 (launch2 1 1 8 1) 5 = 5 ∧
    (Kernel.prodExt [1, 2, 3]).eval args6 = 6 := by decide +kernel

/-- **At thread 6 the check is true**: there `i ≥ %1 * %2 * %3` (node 12) holds (6 is at least
6), so the path through the access is not thread 6's. By reduction (`rfl`). -/
theorem prod_chk6 : (SVal.node 12).eval ((prodV 6).lastWith false 4 pgFam.b0 []).1
    (vals ((prodV 6).lastWith false 4 pgFam.b0 []).1
      ((prodV 6).lastWith false 4 pgFam.b0 []).2.2.nodes) = .ok (Val.ofBool true) := by
  rfl

/-- **The extent is the product's**: with the words 2, 3 and 2 (product 12) the buffer's test
(`Kernel.FootBuf.ok?` at 12 cells of 4 bytes) and so the test of the caller's side fail at
`mem6`'s 6 floats. -/
theorem pre6_big :
    (pgFam.foot.bufs.all fun e => e.ok? pg.fn_0 pg.prog.layout
      [MojoProofTest.FootHalf.buf 1, Witness.int 64 2, Witness.int 64 3, Witness.int 64 2]
      mem6) = false ∧
    pgFam.foot.pre? pg.fn_0 pg.prog.layout
      [MojoProofTest.FootHalf.buf 1, Witness.int 64 2, Witness.int 64 3, Witness.int 64 2]
      mem6 = false := by
  decide +kernel

/-- The words `2 ^ 32`, `2 ^ 32` and 1: their product in 64 bits wraps to 0. -/
theorem wrap_zero :
    BitVec.ofNat 64 (2 ^ 32) * BitVec.ofNat 64 (2 ^ 32) * BitVec.ofNat 64 1 = 0 := by decide

/-- **A wrapping product is refused**: with the words `2 ^ 32`, `2 ^ 32` and 1 each argument
passes its scalar's test (below `2 ^ 63`), and the buffer's test fails at the extent
`2 ^ 32 * 2 ^ 32 * 1 * 4 = 2 ^ 66` bytes (`Kernel.Extent.eval` of the arguments' numbers, not of
their wrapped word product 0), so the test of the caller's side fails at `mem6`. -/
theorem pre6_wrap :
    (pgFam.foot.scalars.all fun s => s.ok?
      [MojoProofTest.FootHalf.buf 1, Witness.int 64 (2 ^ 32), Witness.int 64 (2 ^ 32),
        Witness.int 64 1]) = true ∧
    (pgFam.foot.bufs.map fun e => e.extent.eval
      [MojoProofTest.FootHalf.buf 1, Witness.int 64 (2 ^ 32), Witness.int 64 (2 ^ 32),
        Witness.int 64 1]) = [2 ^ 66] ∧
    pgFam.foot.pre? pg.fn_0 pg.prog.layout
      [MojoProofTest.FootHalf.buf 1, Witness.int 64 (2 ^ 32), Witness.int 64 (2 ^ 32),
        Witness.int 64 1] mem6 = false := by
  decide +kernel

end MojoProofTest.ProdFoot
