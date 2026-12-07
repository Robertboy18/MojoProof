import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.FootXor
import MojoProof.Kernels.Vadd
import MojoProofTest.SweepSafe
import MojoProofTest.FootGuard

/-!
# The xor index and the conjunction guard read at kernels

`Kernel.xorIdx` and `Kernel.andParts` (MojoProof/Kernels/FootXor.lean) evaluated at seven kernels
written by hand, not compiled, of tests/foot/half_copy.nvptx.ll's shape
(MojoProofTest/FootHalf.lean), and at bitonic_global_step
(tests/sweep/483e1348/test_argsort_bitonic_global_step_False_a4065c82.nvptx.ll, the import `bf`
of MojoProofTest/SweepSafe.lean), each at its paths (`n.paths`, which the entry check of
`mojo_foot` or `mojo_safe` adds: `bitonicF.paths` there). `xorAccs` gives `Kernel.xorIdx` of each
access's index, `parts` the conjuncts `Kernel.andParts` gives of the guards a path takes, and
`xorBounds` `Kernel.guardCount`'s reading of a guard (or conjunct) comparing a xor index.

* `dead` (tests/foot/xor_dead.nvptx.ll): thread `i` with `i < %2` copies the source's cell `i`,
  and computes `i ^ %2` and `(i ^ %2) < %2`, which nothing uses. `mojo_foot` proves it
  (`dead_safe`), and at each of its paths `Kernel.xorIdx` reads that node as the global index xor
  parameter 2 (an `i32`): the premises `hF` and `h` of `Kernel.xorIdx_eval` at one kernel.
  `Kernel.guardCount` reads the comparison as a bound of the xor index by parameter 2; at thread 1
  of `L23` with `%2 = 5` it is true, and `Kernel.xorGuard_lt` gives `1 ^ 5 < 5` (`dead_xor_lt`).
* `copy` (tests/foot/xor_copy.nvptx.ll): the source read at `p = i ^ %3` under bitonic's guard
  `select (p > i), (p < %2), false`. `Kernel.footOf` refuses it (`mojo_foot`, `#guard_msgs`): it
  reads no xor index. `Kernel.xorIdx` reads the read's index (parameter 3), not the write's (the
  global index); `Kernel.andParts` splits the guard into its two comparisons, and
  `Kernel.guardCount` reads the second as a bound of the xor index by parameter 2 (`p < %2`), and
  `Kernel.xorAbove` the first as the guard `i < i ^ %3` (none taken false). `xorCnts` gives
  `Kernel.xorCnt` of each access: the read at the partner 3 with the count `%2` and its scalar,
  and none under no guard or the guards taken the other way (a mutant). At
  thread 1 of `L23` with `%2 = %3 = 5` the select is true, and `Kernel.andParts_eval` gives the
  conjunct `p < %2` true there (`copy_bound_true`).
* `blk` (tests/foot/xor_copy_blk.nvptx.ll), the refused neighbour: `copy` with the index the
  block's first cell xor `%3` (not the global index) and the select's false arm `true`:
  `Kernel.xorIdx` reads no index, `Kernel.andParts` no part and `Kernel.xorCnt` no access.
* `andPartsAny`, `Kernel.andParts` at every false arm (a mutant): it splits `blk`'s select, which
  is true at a false condition and a false true arm (the `example`), so its parts need not hold
  where the guard does.
* `sel` (tests/foot/sel_copy.nvptx.ll): thread `i` copies the source's cell `i` under the guard
  `select (i > 0), (i < %2), false`, its branch behind a first on `i >= %2`. `mojo_foot` proves it
  (`selFam`): `Kernel.total` reads the select (its condition and arms defined comparisons) and
  `Kernel.condDef` the branch on it. At thread 1 of `L23` with `%2 = 5` the select is true
  (`sel_true`), and `Kernel.andParts_eval` gives both its conjuncts true in the entry
  (`sel_parts_true`), at a kernel `Kernel.footOf` accepts. The refused neighbour: the condition
  `trunc i to i1`, which `Kernel.condAtom` does not read. The mutant: the condition a comparison of
  `i + (2 ^ 63 - 1)` with `nsw`, `poison` past thread 0, which `Kernel.defd` does not read.
* `xb` (tests/foot/xor_branch.nvptx.ll): `dead` with its comparison `(i ^ %2) < %2` a branch's
  condition, under which the copy is. `mojo_foot` proves it (`xbFam`): `Kernel.defd` reads the
  `xor` of two defined words. The refused neighbour: the `xor` of `%3` through two casts (`trunc`
  to `i16`, then `sext`), which `Kernel.bitOpnd` does not read, so `%3` is no footprint scalar.
  The mutant: a `shl` by `%2` for the `xor`, `poison` when `%2` is 64 or more, which
  `Kernel.defd` does not read.
* `xg` (tests/foot/xor_guard.nvptx.ll): `xb` with the `xor` of the global index and `%3`, a
  parameter no access bounds, and the comparison `(i ^ %3) < %2` in the block after the first
  branch. `mojo_foot` proves it (`xgFam`): `Kernel.bitScalars` makes parameter 3 a footprint
  scalar, its argument a word below its sign bit, so its `xor` is defined. `dead`'s `xor` reads
  parameter 2, already its accesses' scalar, and its footprint has no other. The refused
  neighbour: an `or` for the `xor`, which `Kernel.defd` does not read. The mutant: the `xor` of
  `%2 + (2 ^ 63 - 1)` with `nsw`, `poison` at every thread that reaches the branch on its
  comparison, which `Kernel.defd` does not read.
* `ag` (tests/foot/and_guard.nvptx.ll): `xg` with the `and` of the global index and `%3` for the
  `xor`, and the comparison `(i & %3) == 0` (bitonic's test of the step's bit). `mojo_foot`
  proves it (`agFam`): `Kernel.bitScalars` makes parameter 3 a footprint scalar and
  `Kernel.defd` reads the `and` of two defined words. The refused neighbour: an `or` for the
  `and`. The mutant: `xg`'s, the `and` of `%2 + (2 ^ 63 - 1)` with `nsw`.
* `xc` (tests/foot/xor_cond.nvptx.ll): `ag` with its branch on `(%23 xor %22) xor true`, `%23`
  the comparison `i <u %3` and `%22` `ag`'s `(i & %3) == 0` (bitonic's `%39 = xor i1 %38, true`
  of `%38 = xor i1 %37, %23`, with `%37` a comparison of no loads). `mojo_foot` proves it
  (`xcFam`): `Kernel.condAtom` reads the `xor i1` of two defined words that `Kernel.wordW` reads
  at width 1, `Kernel.defd` and `Kernel.wordW` read comparisons. The refused neighbour: an `or i1`
  for the inner `xor`, which `Kernel.defd` does not read. The mutant: `ag`'s, `%3`'s cast
  replaced by `%2 + (2 ^ 63 - 1)` with `nsw`, so the condition is `poison`.
* `ss` (tests/foot/select_store.nvptx.ll): thread `i` with `i < %1` stores `select (i == 0), %1, 7`
  to the destination's `i32` cell `i`. `mojo_foot` proves it (`ssFam`): `Kernel.wordW` reads the
  `select` of two defined words of width 32 on a defined word of width 1, the stored value
  `Kernel.defV` asks for. The accepted neighbour: the arm `%1 + 1` with no flag. The mutants: that
  arm with `nsw` (`poison` at `%1 = 2 ^ 31 - 1`), and the condition `%1 + 1 == 0` with `nsw`,
  each refused (`Kernel.wordW` reads no operation with flags).
* bitonic_global_step: `Kernel.footOf` refuses it; `Kernel.xorIdx` reads each of its reads and
  writes at the partner as the global index xor parameter 3 (`j`), and `Kernel.andParts` splits its
  guard into `p > i` and `p < n`, the second a bound by parameter 2 (`n`).
* Instances of `Kernel.xor_apart`, and a thread its guard `i < i ^ s` refuses; a thread's index
  and partner (`Kernel.pairIx`) at bitonic's `j = 256`, and `Kernel.Foot.Excl.of_pair` there.

`Kernel.footOf` reads none of the partner readers (`Kernel.xorIdx`, `Kernel.andParts`,
`Kernel.xorAbove`, `Kernel.xorCnt`), though they are in its module. `Kernel.defd` reads the
`xor` or `and` of two defined words and no other binary node, and `Kernel.footOf` makes each
parameter a `xor` or an `and` reads, itself or through one cast (`Kernel.bitOpnd`), a footprint
scalar (`Kernel.bitScalars`). So it accepts a branch on a comparison of `i ^ s` or `i & s` for a
parameter `s` (`xb`, `xg`, `ag`) and refuses one through two casts; `dead`'s comparison is a
node no branch reads, which its `ok` check (`Kernel.total`) accepts. `Kernel.total` reads a
`select` whose condition
`Kernel.condAtom` reads and whose arms are defined words or ones it reads, and `Kernel.condDef` a
branch on a select of comparisons and `i1` constants; `copy` is refused at its xor index, `sel`
accepted. One program each (this IR), at one thread and one choice of parameters; the readers are
evaluated, not proved, here.
-/

namespace MojoProofTest.FootXor

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.Kernel (L23 mem5)

/-- `Kernel.xorIdx` of the index of each load and store of a path whose pointer `Kernel.nodeOf`
gives as a `gep`, in the `gep`'s context, for the summaries `pre` of the blocks before (the latest
first), in the order of `Kernel.pathAccs`. -/
def xorAccs (P : Program) (fn : Func) (fuel : Nat) :
    List Summary → List (Nat × List Cond × Summary) → List (Option (Nat × Nat))
  | _, [] => []
  | pre, (_, _, S) :: rest =>
    S.effs.filterMap (fun
      | .load _ _ p | .store _ _ _ p => match Kernel.nodeOf fuel (S :: pre) p with
        | some (c₁, .gep _ _ _ i) => some (Kernel.xorIdx P fn fuel c₁ i)
        | _ => none
      | _ => none) ++ xorAccs P fn fuel (S :: pre) rest

/-- `Kernel.xorIdx` of each node of each block of a path that it reads, in the block's context,
for the summaries `pre` of the blocks before (the latest first). -/
def xorNodes (P : Program) (fn : Func) (fuel : Nat) :
    List Summary → List (Nat × List Cond × Summary) → List (Nat × Nat)
  | _, [] => []
  | pre, (_, _, S) :: rest =>
    (List.range S.nodes.length).filterMap (fun i => Kernel.xorIdx P fn fuel (S :: pre) (.node i)) ++
      xorNodes P fn fuel (S :: pre) rest

/-- The guards a path takes, each with the context of its block and the value it is taken at
(`Kernel.taken`, as `Kernel.pathAccs` collects them), for the summaries `pre` of the blocks
before. -/
def guards : List Summary → List (Nat × List Cond × Summary) → List (List Summary × SVal × Bool)
  | _, [] => []
  | pre, (_, _, S) :: rest =>
    ((Kernel.taken S.exit (rest.head?.map (·.1))).map fun c => (S :: pre, c)).toList ++
      guards (S :: pre) rest

/-- The conjuncts that `split` (`Kernel.andParts` or a mutant) gives of the guards of path `p`. -/
def parts (split : Nat → List Summary × SVal × Bool → List (List Summary × SVal × Bool))
    (p : List (Nat × List Cond × Summary)) : List (List Summary × SVal × Bool) :=
  (guards [] p).flatMap (split (p.length + 1))

/-- For each guard `g` of `gs` at path `p` that `Kernel.nodeOf` gives as an `icmp` whose first
operand `Kernel.xorIdx` reads, that reading and `Kernel.guardCount` of `g` at that operand's key
(`Kernel.keyOf`). -/
def xorBounds (P : Program) (fn : Func) (p : List (Nat × List Cond × Summary))
    (gs : List (List Summary × SVal × Bool)) : List ((Nat × Nat) × Option (Nat × Nat)) :=
  let fuel := p.length + 1
  gs.filterMap fun g => match Kernel.nodeOf fuel g.1 g.2.1 with
    | some (c₁, .icmp _ _ x _) => match Kernel.xorIdx P fn fuel c₁ x, Kernel.keyOf fuel c₁ x with
      | some qw, some k => some (qw, Kernel.guardCount fn fuel k g)
      | _, _ => none
    | _ => none

/-- `Kernel.xorCnt` of the index of each load and store of a path whose pointer `Kernel.nodeOf`
gives as a `gep`, in the `gep`'s context, under `m` of the guards `gs` the path takes before the
access's block (`m = id`: those guards), in space 1 at size 4, for the summaries `pre` of the
blocks before (the latest first), in the order of `Kernel.pathAccs`. -/
def xorCnts (P : Program) (fn : Func) (fuel : Nat)
    (m : List (List Summary × SVal × Bool) → List (List Summary × SVal × Bool)) :
    List Summary → List (List Summary × SVal × Bool) → List (Nat × List Cond × Summary) →
      List (Option (Nat × Kernel.Extent × Option Kernel.FootScalar))
  | _, _, [] => []
  | pre, gs, (_, _, S) :: rest =>
    S.effs.filterMap (fun
      | .load _ _ p | .store _ _ _ p => match Kernel.nodeOf fuel (S :: pre) p with
        | some (c₁, .gep _ _ _ i) => some (Kernel.xorCnt P fn fuel (m gs) 1 4 c₁ i)
        | _ => none
      | _ => none) ++
      xorCnts P fn fuel m (S :: pre)
        (gs ++ ((Kernel.taken S.exit (rest.head?.map (·.1))).map fun c => (S :: pre, c)).toList)
        rest

set_option mojo_kernel.share true

set_option mojo_import.root "tests/foot" in
mojo_import "xor_dead.nvptx.ll" as dead

mojo_foot dead_safe := dead.prog dead.fn_0

-- `Kernel.footOf` accepts `dead`, and at each of its paths `Kernel.xorIdx` reads the entry's
-- `i ^ %2` (parameter 2, 32 bits).
example : Kernel.footOf dead.prog dead.fn_0 dead_safe.paths = some dead_safe.foot :=
  dead_safe.foot_eq
#guard dead_safe.paths.map (fun p => xorNodes dead.prog dead.fn_0 (p.length + 1) [] p) ==
  [[(2, 32)], [(2, 32)]]

/-- The valuation of function `fn` of `P` at thread `n` of `L23` (`launch2 2 1 3 1`) and memory
`mem5`, whose registers naming parameter `q` (`Kernel.paramOf`) hold the `i32` word `c` for each
`(q, c)` of `ws`, and no other register a value. -/
def wordV (P : Program) (fn : Func) (n : Nat) (ws : List (Nat × Nat)) : Valuation :=
  ⟨⟨P, fun _ => none, L23.env n, ⟨n, n / 3⟩, id, id⟩, fn, 0, mem5,
    fun r => (Kernel.paramOf fn r).bind fun q =>
      (ws.lookup q).map fun c => Val.bits 32 (BitVec.ofNat 32 c), fun _ => none⟩

/-- In `wordV P fn n ws`, the registers naming a parameter `q` with `(q, c)` first in `ws` hold
the word `c`. -/
theorem wordV_reg {P : Program} {fn : Func} {n : Nat} {ws : List (Nat × Nat)} {q c : Nat}
    (h : ws.lookup q = some c) (r : Nat) (hr : Kernel.paramOf fn r = some q) :
    (wordV P fn n ws).regs r = some (.bits 32 (BitVec.ofNat 32 c)) := by
  simp [wordV, hr, h]

/-- Blocks whose exits each test as no `phi` exit without `phi`s, for every list of blocks. -/
theorem noPhi_of_all {ps : List (Nat × List Cond × Summary)}
    (h : ps.all (fun b => !(b.2.2.exit matches .phi ..)) = true) :
    ∀ b ∈ ps, ∀ x d e, b.2.2.exit ≠ .phi x d e := by
  intro b hb x d e he
  simpa [he] using List.all_eq_true.1 h b hb

/-- **`Kernel.xorGuard_lt` at `dead`**, thread 1 of `L23` with `%2 = 5`: the comparison
`(i ^ %2) < %2` (node 14 of the entry), which nothing uses, is true there (`1 ^ 5 = 4`), and
`Kernel.guardCount` reads it as a bound by parameter 2 of the xor index `i ^ %2` (node 13), so the
thread's cell xor 5 is below 5. -/
theorem dead_xor_lt : Kernel.cellOf dead.fn_0 L23 1 ^^^ 5 < 5 :=
  Kernel.xorGuard_lt (fuel := 2) (V := wordV dead.prog dead.fn_0 1 [(2, 5)]) (l := 3)
    (ds := dead_safe.b0.obls) (S := dead_safe.b0) (ps := []) (ps₁ := []) (ps₂ := [])
    (y := .node 13) (q' := 2) (w' := 32) (cs := BitVec.ofNat 32 5) (k := .inr (1, .node 13))
    (c := .node 14) (pol := true) (q := 2) (w := 32) (cv := BitVec.ofNat 32 5) dead_safe.foot_eq
    (by decide +kernel) (by decide) (noPhi_of_all (by decide +kernel)) List.nil_prefix
    List.nil_prefix rfl rfl rfl (by decide +kernel) (wordV_reg rfl) (by decide) (by decide +kernel)
    (by decide +kernel) (by rfl) (wordV_reg rfl) (by decide)

set_option mojo_import.root "tests/foot" in
mojo_import "xor_copy.nvptx.ll" as copy

/-- error: mojo_foot: Kernel.footOf gives no footprint of the paths
MojoProofTest.FootXor.copyFam.paths of copy.fn_0 -/
#guard_msgs (whitespace := lax) in
mojo_foot copyFam := copy.prog copy.fn_0

-- The read at `p` (parameter 3), not the write at `i`; on the path through the copy the guard's
-- two conjuncts, `p > i` (no count) and `p < %2` (parameter 2).
#guard copyFam.paths.map (fun p => xorAccs copy.prog copy.fn_0 (p.length + 1) [] p) ==
  [[], [some (3, 32), none], []]
#guard copyFam.paths.map (fun p => xorBounds copy.prog copy.fn_0 p (parts Kernel.andParts p)) ==
  [[], [((3, 32), none), ((3, 32), some (2, 32))], []]

-- `Kernel.xorAbove` reads the first conjunct, `p > i` (`icmp sgt` with the xor first), as the
-- guard `i < i ^ %3` (parameter 3, 32 bits), and the second, `p < %2`, as none; taken false, the
-- first is none too (`p ≤ i`).
#guard copyFam.paths.map (fun p =>
    (parts Kernel.andParts p).map (Kernel.xorAbove copy.prog copy.fn_0 (p.length + 1))) ==
  [[], [some (3, 32), none], []]
#guard copyFam.paths.map (fun p => (parts Kernel.andParts p).map fun g =>
    Kernel.xorAbove copy.prog copy.fn_0 (p.length + 1) (g.1, g.2.1, false)) ==
  [[], [none, none], []]

-- `Kernel.xorCnt` reads the read's index at the partner, parameter 3, under `p > i`, with the
-- count `%2` that `p < %2` gives and its scalar (32 bits, below `2 ^ 31`); the write's index is
-- no xor index. Under no guard, or the select taken false (a mutant: the thread above its
-- partner, no conjunct), it reads none.
#guard copyFam.paths.map (fun p => xorCnts copy.prog copy.fn_0 (p.length + 1) id [] [] p) ==
  [[], [some (3, .word 2, some { param := 2, width := 32, bound := 2 ^ 31 }), none], []]
#guard copyFam.paths.map (fun p => xorCnts copy.prog copy.fn_0 (p.length + 1) (fun _ => []) [] []
  p) == [[], [none, none], []]
#guard copyFam.paths.map (fun p => xorCnts copy.prog copy.fn_0 (p.length + 1)
  (List.map fun g => (g.1, g.2.1, !g.2.2)) [] [] p) == [[], [none, none], []]

-- `Kernel.idxGt_lt` at `icmp sgt 5, 3` (8 bits) taken true: 3 is below 5.
example : (3#8).toNat < (5#8).toNat :=
  Kernel.idxGt_lt (p := .sgt) (pol := true) (s := true) rfl (by decide) fun _ => by decide

/-- At thread 1 of `L23` with `%2 = %3 = 5`, the select `select (p > i), (p < %2), false` that
block 25 branches on (register 22) is true (`p = 1 ^ 5 = 4`), by evaluation. -/
theorem copy_sel_true :
    let V := (wordV copy.prog copy.fn_0 1 [(2, 5), (3, 5)]).lastWith false 4 copyFam.b0
      [(25, copyFam.b1.obls, copyFam.b1)]
    (SVal.reg 22).eval V.1 (vals V.1 copyFam.b1.nodes) = .ok (Val.ofBool true) := by
  rfl

/-- **`Kernel.andParts_eval` at `copy`**, thread 1 of `L23` with `%2 = %3 = 5`: the select that
block 25 branches on is true there (`copy_sel_true`), so its conjunct `p < %2` (node 15 of the
entry) is true in the entry. -/
theorem copy_bound_true :
    (SVal.node 15).eval (wordV copy.prog copy.fn_0 1 [(2, 5), (3, 5)])
      (vals (wordV copy.prog copy.fn_0 1 [(2, 5), (3, 5)]) copyFam.b0.nodes) =
        .ok (Val.ofBool true) := by
  obtain ⟨qs, -, h1, -, h⟩ := Kernel.andParts_eval (fuel := 3) (l := 4) (ds := copyFam.b0.obls)
    (S := copyFam.b0) (ps := [(25, copyFam.b1.obls, copyFam.b1)]) (v := .reg 22) (pol := true)
    (g := ([copyFam.b0], .node 15, true)) (noPhi_of_all (by decide +kernel)) copy_sel_true
    (List.mem_cons_of_mem _ (List.mem_singleton_self _))
  obtain rfl : qs = [] := by simpa using congrArg List.length h1
  exact h

set_option mojo_import.root "tests/foot" in
mojo_import "xor_copy_blk.nvptx.ll" as blk

/-- error: mojo_foot: Kernel.footOf gives no footprint of the paths
MojoProofTest.FootXor.blkFam.paths of blk.fn_0 -/
#guard_msgs (whitespace := lax) in
mojo_foot blkFam := blk.prog blk.fn_0

-- The block's first cell xor `%3` is no xor index, and a select whose false arm is `true` no
-- conjunction.
#guard blkFam.paths.map (fun p => xorAccs blk.prog blk.fn_0 (p.length + 1) [] p) ==
  [[], [none, none], []]
#guard blkFam.paths.map (fun p => (parts Kernel.andParts p).length) == [0, 0, 0]
#guard blkFam.paths.map (fun p => xorCnts blk.prog blk.fn_0 (p.length + 1) id [] [] p) ==
  [[], [none, none], []]

/-- `Kernel.andParts` splitting `select c, a, b` at every false arm `b`, a mutant. -/
def andPartsAny (fuel : Nat) (g : List Summary × SVal × Bool) :
    List (List Summary × SVal × Bool) :=
  if g.2.2 then
    match Kernel.nodeOf fuel g.1 g.2.1 with
    | some (ctx₁, .select _ c a _) =>
      (match Kernel.nodeOf fuel ctx₁ c with
        | some (_, .icmp ..) => [(ctx₁, c, true)]
        | _ => []) ++ [(ctx₁, a, true)]
    | _ => []
  else []

-- The mutant splits `blk`'s select; but `select c, a, true` is true at `c` and `a` false, so
-- `Kernel.andParts_eval` fails for it.
#guard blkFam.paths.map (fun p => (parts andPartsAny p).length) == [0, 2, 0]
example : selectV (.int 1) (Val.ofBool false) (Val.ofBool false) (Val.ofBool true) =
    .ok (Val.ofBool true) := rfl

set_option mojo_import.root "tests/foot" in
mojo_import "sel_copy.nvptx.ll" as sel

mojo_foot selFam := sel.prog sel.fn_0

-- `Kernel.footOf` accepts `sel` (`mojo_foot`): the source read and the destination written at
-- `%2` cells, parameter 2 its scalar. On the path through the copy the guard splits into its two
-- comparisons, `i > 0` (node 14 of the entry) and `i < %2` (node 13).
#guard selFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes)) ==
  [(0, .mul (.word 2) (.const 4), true, false), (1, .mul (.word 2) (.const 4), false, true)]
#guard selFam.foot.scalars == [{ param := 2, width := 32, bound := 2 ^ 31 }]
#guard selFam.paths.map (fun p => (parts Kernel.andParts p).map (·.2)) ==
  [[], [(.node 14, true), (.node 13, true)], []]

/-- At thread 1 of `L23` with `%2 = 5`, the select `select (i > 0), (i < %2), false` that block 21
branches on (register 19) is true, by evaluation. -/
theorem sel_true :
    let V := (wordV sel.prog sel.fn_0 1 [(2, 5)]).lastWith false 3 selFam.b0
      [(22, selFam.b1.obls, selFam.b1)]
    (SVal.reg 19).eval V.1 (vals V.1 selFam.b1.nodes) = .ok (Val.ofBool true) := by
  rfl

/-- **`Kernel.andParts_eval` at a kernel `Kernel.footOf` accepts**, `sel` at thread 1 of `L23` with
`%2 = 5`: the select that block 21 branches on is true there (`sel_true`), so both its conjuncts,
`i > 0` (node 14 of the entry) and `i < %2` (node 13), are true in the entry. -/
theorem sel_parts_true :
    (SVal.node 14).eval (wordV sel.prog sel.fn_0 1 [(2, 5)])
        (vals (wordV sel.prog sel.fn_0 1 [(2, 5)]) selFam.b0.nodes) = .ok (Val.ofBool true) ∧
      (SVal.node 13).eval (wordV sel.prog sel.fn_0 1 [(2, 5)])
        (vals (wordV sel.prog sel.fn_0 1 [(2, 5)]) selFam.b0.nodes) = .ok (Val.ofBool true) := by
  obtain ⟨qs, -, h1, -, h⟩ := Kernel.andParts_eval (fuel := 3) (l := 3) (ds := selFam.b0.obls)
    (S := selFam.b0) (ps := [(22, selFam.b1.obls, selFam.b1)]) (v := .reg 19) (pol := true)
    (g := ([selFam.b0], .node 14, true)) (noPhi_of_all (by decide +kernel)) sel_true
    List.mem_cons_self
  obtain rfl : qs = [] := by simpa using congrArg List.length h1
  obtain ⟨qs', -, h1', -, h'⟩ := Kernel.andParts_eval (fuel := 3) (l := 3)
    (ds := selFam.b0.obls) (S := selFam.b0) (ps := [(22, selFam.b1.obls, selFam.b1)])
    (v := .reg 19) (pol := true) (g := ([selFam.b0], .node 13, true))
    (noPhi_of_all (by decide +kernel)) sel_true (List.mem_cons_of_mem _ (List.mem_singleton_self _))
  obtain rfl : qs' = [] := by simpa using congrArg List.length h1'
  exact ⟨h, h'⟩

/-- The text `sel` is imported from. -/
def selText : String := include_str "../tests/foot/sel_copy.nvptx.ll"

/-- The select's condition, `i > 0`. -/
def selCond : String := "%18 = icmp sgt i64 %15, 0"

#guard (selText.splitOn selCond).length == 2

-- The control: the text's paths are `selFam.paths`, and `footOf` accepts them with
-- `selFam.foot`'s buffers.
#guard match MojoProofTest.FootGuard.textPaths selText with
  | some (P, fn, ps) => ps == selFam.paths &&
    (Kernel.footOf P fn ps).map (fun F : Kernel.Foot => F.bufs) == some selFam.foot.bufs
  | none => false

-- The refused neighbour: the condition `trunc i to i1`, a defined `i1` that is no comparison. The
-- path checker accepts its paths and `Kernel.pathAccs` its accesses; `Kernel.condAtom` reads no
-- `trunc`, so `Kernel.condDef` refuses the select and `Kernel.pathConds` the branch on it, and
-- `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (selText.replace selCond "%18 = trunc i64 %15 to i1") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

-- The mutant: the condition `i + (2 ^ 63 - 1) > 0` with `nsw`, `poison` at every thread past 0,
-- where the select is `poison` and the branch on it undefined behavior. `Kernel.defd` reads no
-- operation with flags, so `Kernel.condDef` refuses the select and `Kernel.pathConds` the branch,
-- and `footOf` gives no footprint. (A select's arm `undef` or `poison` is outside the block
-- checker's fragment.)
#guard match MojoProofTest.FootGuard.textPaths (selText.replace selCond
    "%p = add nsw i64 %15, 9223372036854775807\n  %18 = icmp sgt i64 %p, 0") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

set_option mojo_import.root "tests/foot" in
mojo_import "xor_branch.nvptx.ll" as xb

mojo_foot xbFam := xb.prog xb.fn_0

-- `Kernel.footOf` accepts `xb` (`mojo_foot`): the source read and the destination written at
-- `%2` cells, parameter 2 its scalar; the branch on `(i ^ %2) < %2` is on a defined comparison.
#guard xbFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes)) ==
  [(0, .mul (.word 2) (.const 4), true, false), (1, .mul (.word 2) (.const 4), false, true)]
#guard xbFam.foot.scalars == [{ param := 2, width := 32, bound := 2 ^ 31 }]

/-- The text `xb` is imported from. -/
def xbText : String := include_str "../tests/foot/xor_branch.nvptx.ll"

/-- The `xor` of the global index and `%2`. -/
def xbXor : String := "%18 = xor i64 %16, %17"

#guard (xbText.splitOn xbXor).length == 2

-- The control: the text's paths are `xbFam.paths`, and `footOf` accepts them with `xbFam.foot`'s
-- buffers.
#guard match MojoProofTest.FootGuard.textPaths xbText with
  | some (P, fn, ps) => ps == xbFam.paths &&
    (Kernel.footOf P fn ps).map (fun F : Kernel.Foot => F.bufs) == some xbFam.foot.bufs
  | none => false

-- The refused neighbour: the `xor` of `%3`, a parameter no access bounds, through two casts, which
-- `Kernel.bitOpnd` does not read (so no footprint scalar, not known to be a word). The path checker
-- accepts its paths and `Kernel.pathAccs` its accesses; `Kernel.pathConds` refuses the branch on
-- the comparison, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths (xbText.replace xbXor
    "%t = trunc i32 %3 to i16\n  %s = sext i16 %t to i64\n  %18 = xor i64 %16, %s") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

-- The mutant: `shl` by `%2` for the `xor`, `poison` when `%2` is 64 or more, so the branch on the
-- comparison undefined behavior there. `Kernel.defd` reads no shift, so `Kernel.pathConds` refuses
-- the branch, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (xbText.replace xbXor "%18 = shl i64 %16, %17") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

set_option mojo_import.root "tests/foot" in
mojo_import "xor_guard.nvptx.ll" as xg

mojo_foot xgFam := xg.prog xg.fn_0

-- `Kernel.footOf` accepts `xg` (`mojo_foot`): the source read and the destination written at `%2`
-- cells, parameter 2 the accesses' scalar and parameter 3 the `xor`'s (`Kernel.bitScalars`, its
-- bound the sign bit of its width).
#guard xgFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes)) ==
  [(0, .mul (.word 2) (.const 4), true, false), (1, .mul (.word 2) (.const 4), false, true)]
#guard xgFam.foot.scalars ==
  [{ param := 2, width := 32, bound := 2 ^ 31 }, { param := 3, width := 32, bound := 2 ^ 31 }]

-- `dead`'s `xor` reads parameter 2, its accesses' scalar: its footprint has no other scalar.
#guard dead_safe.foot.scalars == [{ param := 2, width := 32, bound := 2 ^ 31 }]

/-- The text `xg` is imported from. -/
def xgText : String := include_str "../tests/foot/xor_guard.nvptx.ll"

/-- The `xor` of the global index and `%3` (sign extended). -/
def xgXor : String := "%19 = xor i64 %16, %18"

#guard (xgText.splitOn xgXor).length == 2

-- The control: the text's paths are `xgFam.paths`, and `footOf` accepts them with `xgFam.foot`'s
-- buffers and scalars.
#guard match MojoProofTest.FootGuard.textPaths xgText with
  | some (P, fn, ps) => ps == xgFam.paths &&
    (Kernel.footOf P fn ps).map (fun F : Kernel.Foot => (F.bufs, F.scalars)) ==
      some (xgFam.foot.bufs, xgFam.foot.scalars)
  | none => false

-- The refused neighbour: an `or` for the `xor`. `Kernel.bitScalars` reads `xor` and `and` nodes
-- only, so `%3` is no footprint scalar, and `Kernel.defd` reads no `or`. The path checker
-- accepts its paths and `Kernel.pathAccs` its accesses; `Kernel.pathConds` refuses the branch on
-- the comparison, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths (xgText.replace xgXor "%19 = or i64 %16, %18") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

/-- The cast of `%3` the `xor` reads. -/
def xgCast : String := "%18 = sext i32 %3 to i64"

#guard (xgText.splitOn xgCast).length == 2

-- The mutant: `%2 + (2 ^ 63 - 1)` with `nsw` for the cast, `poison` at every `%2 > 0`, so the
-- `xor` of it `poison` and the branch on its comparison undefined behavior at every thread that
-- reaches it (each has `i < %2`). `Kernel.bitScalars` reads no `add` and `Kernel.defd` no
-- operation with flags, so `Kernel.pathConds` refuses the branch even with parameter 3 a scalar,
-- and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (xgText.replace xgCast "%18 = add nsw i64 %17, 9223372036854775807") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2, 3] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

set_option mojo_import.root "tests/foot" in
mojo_import "and_guard.nvptx.ll" as ag

mojo_foot agFam := ag.prog ag.fn_0

-- `Kernel.footOf` accepts `ag` (`mojo_foot`): `xg`'s buffers, parameter 2 the accesses' scalar
-- and parameter 3 the `and`'s (`Kernel.bitScalars`, its bound the sign bit of its width).
#guard agFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes)) ==
  [(0, .mul (.word 2) (.const 4), true, false), (1, .mul (.word 2) (.const 4), false, true)]
#guard agFam.foot.scalars ==
  [{ param := 2, width := 32, bound := 2 ^ 31 }, { param := 3, width := 32, bound := 2 ^ 31 }]

/-- The text `ag` is imported from. -/
def agText : String := include_str "../tests/foot/and_guard.nvptx.ll"

/-- The `and` of the global index and `%3` (sign extended). -/
def agAnd : String := "%19 = and i64 %16, %18"

#guard (agText.splitOn agAnd).length == 2
#guard (agText.splitOn xgCast).length == 2

-- The control: the text's paths are `agFam.paths`, and `footOf` accepts them with `agFam.foot`'s
-- buffers and scalars.
#guard match MojoProofTest.FootGuard.textPaths agText with
  | some (P, fn, ps) => ps == agFam.paths &&
    (Kernel.footOf P fn ps).map (fun F : Kernel.Foot => (F.bufs, F.scalars)) ==
      some (agFam.foot.bufs, agFam.foot.scalars)
  | none => false

-- The refused neighbour: an `or` for the `and`, which neither `Kernel.bitScalars` nor
-- `Kernel.defd` reads. The path checker accepts its paths and `Kernel.pathAccs` its accesses;
-- `Kernel.pathConds` refuses the branch on the comparison, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths (agText.replace agAnd "%19 = or i64 %16, %18") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

-- The mutant: `%2 + (2 ^ 63 - 1)` with `nsw` for the cast, `poison` at every `%2 > 0`, so the
-- `and` of it `poison` and the branch on its comparison undefined behavior at every thread that
-- reaches it. `Kernel.defd` reads no operation with flags, so `Kernel.pathConds` refuses the
-- branch even with parameter 3 a scalar, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (agText.replace xgCast "%18 = add nsw i64 %17, 9223372036854775807") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2, 3] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

set_option mojo_import.root "tests/foot" in
mojo_import "xor_cond.nvptx.ll" as xc

mojo_foot xcFam := xc.prog xc.fn_0

-- `Kernel.footOf` accepts `xc` (`mojo_foot`): `ag`'s buffers and scalars, its branch on
-- `(%23 xor %22) xor true`, the `xor i1` of two comparisons' `xor i1` and `true`
-- (`Kernel.condAtom`: `Kernel.defd` reads the comparisons and `Kernel.wordW` the `xor`s at width
-- 1), and `Kernel.total` the `xor`s (`Kernel.wordW` reads each comparison at width 1).
#guard xcFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes)) ==
  [(0, .mul (.word 2) (.const 4), true, false), (1, .mul (.word 2) (.const 4), false, true)]
#guard xcFam.foot.scalars ==
  [{ param := 2, width := 32, bound := 2 ^ 31 }, { param := 3, width := 32, bound := 2 ^ 31 }]

/-- The text `xc` is imported from. -/
def xcText : String := include_str "../tests/foot/xor_cond.nvptx.ll"

/-- The `xor i1` of the two comparisons. -/
def xcXor : String := "%24 = xor i1 %23, %22"

#guard (xcText.splitOn xcXor).length == 2
#guard (xcText.splitOn xgCast).length == 2

-- The control: the text's paths are `xcFam.paths`, and `footOf` accepts them with `xcFam.foot`'s
-- buffers and scalars.
#guard match MojoProofTest.FootGuard.textPaths xcText with
  | some (P, fn, ps) => ps == xcFam.paths &&
    (Kernel.footOf P fn ps).map (fun F : Kernel.Foot => (F.bufs, F.scalars)) ==
      some (xcFam.foot.bufs, xcFam.foot.scalars)
  | none => false

-- The refused neighbour: an `or i1` for the comparisons' `xor`. `Kernel.defd` reads the `xor` and
-- the `and` of two defined words and no `or`, so `Kernel.condAtom` does not read the outer `xor`
-- of it: `Kernel.pathConds` refuses the branch, and `footOf` gives no footprint (on words an `or`
-- is a word too: the limit is the reader's, not a fault).
#guard match MojoProofTest.FootGuard.textPaths (xcText.replace xcXor "%24 = or i1 %23, %22") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2, 3] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

-- The mutant: `%2 + (2 ^ 63 - 1)` with `nsw` for `%3`'s cast, `poison` at every `%2 > 0`, so both
-- comparisons, their `xor` and the branch's condition are `poison` and the branch is undefined
-- behavior at every thread that reaches it. `Kernel.defd` reads no operation with flags, so
-- `Kernel.pathConds` refuses the branch, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (xcText.replace xgCast "%18 = add nsw i64 %17, 9223372036854775807") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2, 3] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

-- `Kernel.footOf` refuses bitonic_global_step (`False`) at its paths. On the swap's path, each
-- access at the partner `p = i ^ j` (the input's two loads twice, its two stores, the indices'
-- load and store at `p`) reads parameter 3; the guard splits into `p > i` and `p < n` (parameter
-- 2), on both paths through the compare.
#guard (Kernel.footOf SweepSafe.bf.prog SweepSafe.bf.fn_0 SweepSafe.bitonicF.paths).isNone
#guard SweepSafe.bitonicF.paths.map
    (fun p => xorAccs SweepSafe.bf.prog SweepSafe.bf.fn_0 (p.length + 1) [] p) ==
  [[], [none, some (3, 32), none, some (3, 32), some (3, 32), none, none, some (3, 32),
    some (3, 32), none], [none, some (3, 32)], []]
#guard SweepSafe.bitonicF.paths.map
    (fun p => xorBounds SweepSafe.bf.prog SweepSafe.bf.fn_0 p (parts Kernel.andParts p)) ==
  [[], [((3, 32), none), ((3, 32), some (2, 32))], [((3, 32), none), ((3, 32), some (2, 32))], []]

-- `Kernel.xor_apart` at `s = 1` (threads 4 and 6) and at bitonic's `j = 256` (threads 0 and 1);
-- the guard `i < i ^ s` refuses thread 256 at `j = 256` (its partner is 0).
example : (4 : Nat) ≠ 6 ^^^ 1 ∧ 4 ^^^ 1 ≠ 6 ∧ 4 ^^^ 1 ≠ 6 ^^^ 1 :=
  Kernel.xor_apart (by decide) (by decide) (by decide)
example : (0 : Nat) ≠ 1 ^^^ 256 ∧ 0 ^^^ 256 ≠ 1 ∧ 0 ^^^ 256 ≠ 1 ^^^ 256 :=
  Kernel.xor_apart (by decide) (by decide) (by decide)
#guard !decide ((256 : Nat) < 256 ^^^ 256)

-- `Kernel.pairIx` at the thread's number and bitonic's partner `j = 256` at every buffer: thread
-- 3's elements are 3 and 259, thread 259 (its partner 3 below it) has none, and
-- `Kernel.Foot.Excl.of_pair` makes each element one thread's at every footprint.
example (b : Kernel.FootBuf) : Kernel.pairIx (fun _ t => t) (fun _ => some 256) b 3 259 := by
  simp only [Kernel.pairIx]
  decide
example (b : Kernel.FootBuf) (j : Nat) :
    ¬ Kernel.pairIx (fun _ t => t) (fun _ => some 256) b 259 j := by
  simp only [Kernel.pairIx]
  exact fun h => absurd h.1 (by decide)
example (F : Kernel.Foot) :
    Kernel.Foot.Excl F (Kernel.pairIx (fun _ t => t) fun _ => some 256) :=
  Kernel.Foot.Excl.of_pair fun _ _ _ _ _ h => h

set_option mojo_import.root "tests/foot" in
mojo_import "select_store.nvptx.ll" as ss

mojo_foot ssFam := ss.prog ss.fn_0

-- `Kernel.footOf` accepts `ss` (`mojo_foot`): the destination written at `%1` cells of 4 bytes,
-- parameter 1 its scalar; the stored `%17 = select i1 %16, i32 %1, i32 7` a defined word.
#guard ssFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes)) ==
  [(0, .mul (.word 1) (.const 4), false, true)]
#guard ssFam.foot.scalars == [{ param := 1, width := 32, bound := 2 ^ 31 }]

/-- The text `ss` is imported from. -/
def ssText : String := include_str "../tests/foot/select_store.nvptx.ll"

/-- The stored `select`. -/
def ssSel : String := "%17 = select i1 %16, i32 %1, i32 7"

#guard (ssText.splitOn ssSel).length == 2

/-- Whether a text imports with paths of which `Kernel.footOf` gives a footprint with `ssFam.foot`'s
buffers and scalars. -/
def ssFoot (t : String) : Bool :=
  match MojoProofTest.FootGuard.textPaths t with
  | some (P, fn, ps) => (Kernel.footOf P fn ps).map (fun F : Kernel.Foot => (F.bufs, F.scalars)) ==
      some (ssFam.foot.bufs, ssFam.foot.scalars)
  | none => false

-- The control; the neighbour, the arm `%1 + 1` with no flag, accepted; the mutants, that arm with
-- `nsw` and the condition `%1 + 1 == 0` with `nsw`, refused.
#guard ssFoot ssText
#guard ssFoot (ssText.replace ssSel "%v = add i32 %1, 1\n  %17 = select i1 %16, i32 %v, i32 7")
#guard !ssFoot
  (ssText.replace ssSel "%v = add nsw i32 %1, 1\n  %17 = select i1 %16, i32 %v, i32 7")
#guard !ssFoot (ssText.replace ssSel
  "%v = add nsw i32 %1, 1\n  %c = icmp eq i32 %v, 0\n  %17 = select i1 %c, i32 %1, i32 7")

end MojoProofTest.FootXor
