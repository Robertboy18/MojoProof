import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.FootXor
import MojoProof.Kernels.Vadd
import MojoProofTest.SweepSafe
import MojoProofTest.FootGuard
import MojoProofTest.FootHalf

/-!
# The xor index and the conjunction guard read at kernels

`Kernel.xorIdx` and `Kernel.andParts` (MojoProof/Kernels/FootXor.lean) evaluated at eleven kernels
written by hand, not compiled, of tests/foot/half_copy.nvptx.ll's shape
(MojoProofTest/FootHalf.lean), and at bitonic_global_step
(tests/sweep/483e1348/test_argsort_bitonic_global_step_False_a4065c82.nvptx.ll, `bf` of
MojoProofTest/SweepSafe.lean), each at its paths (`n.paths`, which the entry check of
`mojo_foot` or `mojo_safe` adds: `Kernels.bitonicF_safe.paths`,
MojoProof/Kernels/BitonicFoot.lean). `xorAccs` gives `Kernel.xorIdx` of each
access's index, `parts` the conjuncts `Kernel.andParts` gives of the guards a path takes, and
`xorBounds` `Kernel.guardCount`'s reading of a guard (or conjunct) comparing a xor index.

* `dead` (tests/foot/xor_dead.nvptx.ll): thread `i` with `i < %2` copies the source's cell `i`,
  and computes `i ^ %2` and `(i ^ %2) < %2`, which nothing uses. `mojo_foot` proves it
  (`dead_safe`), and at each of its paths `Kernel.xorIdx` reads that node as the global index xor
  parameter 2 (an `i32`): the premises `hF` and `h` of `Kernel.xorIdx_eval` at one kernel.
  `Kernel.guardCount` reads the comparison as a bound of the xor index by parameter 2; at thread 1
  of `L23` with `%2 = 5` it is true, and `Kernel.xorGuard_lt` gives `1 ^ 5 < 5` (`dead_xor_lt`).
* `copy` (tests/foot/xor_copy.nvptx.ll): the source read at `p = i ^ %3` under bitonic's guard
  `select (p > i), (p < %2), false`. `mojo_foot` proves it (`copyFam`, its witness `copyFam.wit`):
  `Kernel.footOf` gives the source the partner parameter 3 (`Kernel.FootBuf`'s field `xor`) and
  the count `%2`, and the destination, written at the cell `i` under the guard's `p > i`, the same
  partner (`Kernel.xorQ`). The neighbour: a store of 0 to the destination's cell `i` before the
  guard's branch, refused: that store has no partner and the one under the guard has one, and
  `Kernel.addBuf` merges no two accesses of one buffer at different partners. The mutant: that
  store at the partner `p`, a race (threads `i` and `p` both write cell `i`), refused by
  `Kernel.pathAccs` (`Kernel.xorCnt` reads an access at a partner only under a guard `i < i ^ q`,
  which that block does not take). `Kernel.xorIdx` reads the read's index (parameter 3), not the
  write's (the
  global index); `Kernel.andParts` splits the guard into its two comparisons, and
  `Kernel.guardCount` reads the second as a bound of the xor index by parameter 2 (`p < %2`), and
  `Kernel.xorAbove` the first as the guard `i < i ^ %3` (none taken false). `xorCnts` gives
  `Kernel.xorCnt` of each access: the read at the partner 3 with the count `%2` and its scalar,
  and none under no guard or the guards taken the other way (a mutant). At
  thread 1 of `L23` with `%2 = %3 = 5` the select is true, and `Kernel.andParts_eval` gives the
  conjunct `p < %2` true there (`copy_bound_true`); `Kernel.xorCnt_eval` at the read gives the
  width 32 and the cell below its partner cell `1 ^ 5 = 4`, below 5 (`copy_xor_eval`).
* `blk` (tests/foot/xor_copy_blk.nvptx.ll), the neighbour: `copy` with the index the block's
  first cell xor `%3` (not the global index) and the select's false arm `true`:
  `Kernel.xorIdx` reads no index, `Kernel.andParts` no part and `Kernel.xorCnt` no access; the
  read is a bounded one, `%3` a `noundef` parameter and so a word (`Kernel.defArgs`), the xor's
  bound its operands' (`Kernel.xorHi`). `Kernel.footOf` accepts it, the source's extent
  `2199023253504 + %3 + 1` cells below `%3 < 2 ^ 31`, too large for `mojo_foot`'s witness.
* `andPartsAny`, `Kernel.andParts` at every false arm (a mutant): it splits `blk`'s select, which
  is true at a false condition and a false true arm (the `example`), so its parts need not hold
  where the guard does.
* `sel` (tests/foot/sel_copy.nvptx.ll): thread `i` copies the source's cell `i` under the guard
  `select (i > 0), (i < %2), false`, its branch behind a first on `i >= %2`. `mojo_foot` proves it
  (`selFam`): `Kernel.total` reads the select (its condition and arms defined comparisons) and
  `Kernel.condDef` the branch on it. At thread 1 of `L23` with `%2 = 5` the select is true
  (`sel_true`), and `Kernel.andParts_eval` gives both its conjuncts true in the entry
  (`sel_parts_true`), at a kernel `Kernel.footOf` accepts. The neighbour: the condition
  `trunc i to i1`, a word of width 1 that `Kernel.wordWith` reads, accepted. The mutant: the
  condition a comparison of `i + (2 ^ 63 - 1)` with `nsw`, `poison` past thread 0, which
  `Kernel.wordWith` does not read.
* `xb` (tests/foot/xor_branch.nvptx.ll): `dead` with its comparison `(i ^ %2) < %2` a branch's
  condition, under which the copy is. `mojo_foot` proves it (`xbFam`): `Kernel.wordWith` reads the
  `xor` of two defined words. The neighbour: the `xor` of `%3` through two casts (`trunc` to
  `i16`, then `sext`), which `Kernel.bitOpnd` does not read at the `xor`; the `trunc` reads `%3`,
  so `%3` is a footprint word (`Kernel.Foot.words`) and `Kernel.footOf` accepts it.
  The mutant: a `shl` by `%2` for the `xor`, `poison` when `%2` is 64 or more, which
  `Kernel.wordWith` does not read.
* `xg` (tests/foot/xor_guard.nvptx.ll): `xb` with the `xor` of the global index and `%3`, a
  parameter no access bounds, and the comparison `(i ^ %3) < %2` in the block after the first
  branch. `mojo_foot` proves it (`xgFam`): `Kernel.bitWords` makes parameter 3 a footprint word
  (`Kernel.Foot.words`), its argument a word of its width, so its `xor` is defined. `dead`'s `xor`
  reads parameter 2, already its accesses' scalar, and its footprint has no other scalar and no
  word. The neighbour: an
  `or` for the `xor`, which `Kernel.wordWith` reads, accepted; refused: an `or disjoint`,
  `poison` where the operands share a set bit, which `Kernel.wordWith` does not read. The mutant:
  the `xor` of `%2 + (2 ^ 63 - 1)` with `nsw`, `poison` at every thread that reaches the branch on
  its comparison, which `Kernel.wordWith` does not read.
* `ag` (tests/foot/and_guard.nvptx.ll): `xg` with the `and` of the global index and `%3` for the
  `xor`, and the comparison `(i & %3) == 0` (bitonic's test of the step's bit). `mojo_foot`
  proves it (`agFam`): `Kernel.bitWords` makes parameter 3 a footprint word and
  `Kernel.wordWith` reads the `and` of two defined words. The neighbour: an `or` for the `and`,
  accepted; refused: an `or disjoint`. The mutant: `xg`'s, the `and` of `%2 + (2 ^ 63 - 1)` with
  `nsw`.
* `xc` (tests/foot/xor_cond.nvptx.ll): `ag` with its branch on `(%23 xor %22) xor true`, `%23`
  the comparison `i <u %3` and `%22` `ag`'s `(i & %3) == 0` (bitonic's `%39 = xor i1 %38, true`
  of `%38 = xor i1 %37, %23`, with `%37` a comparison of no loads). `mojo_foot` proves it
  (`xcFam`): `Kernel.condAtom` reads the `xor i1` of two comparisons of defined words, a word
  that `Kernel.wordWith` reads at width 1. The neighbour: an `or i1` for the inner `xor`,
  accepted; refused: an `or disjoint i1`, which `Kernel.wordWith` does not read. The mutant:
  `ag`'s, `%3`'s cast replaced by `%2 + (2 ^ 63 - 1)` with `nsw`, so the condition is `poison`.
* `ss` (tests/foot/select_store.nvptx.ll): thread `i` with `i < %1` stores `select (i == 0), %1, 7`
  to the destination's `i32` cell `i`. `mojo_foot` proves it (`ssFam`): `Kernel.wordW` reads the
  `select` of two defined words of width 32 on a defined word of width 1, the stored value
  `Kernel.defV` asks for. The accepted neighbour: the arm `%1 + 1` with no flag. The mutants: that
  arm with `nsw` (`poison` at `%1 = 2 ^ 31 - 1`), and the condition `%1 + 1 == 0` with `nsw`,
  each refused (`Kernel.wordW` reads no operation with flags).
* `swap` (tests/foot/xor_swap.nvptx.ll): under `copy`'s guard thread `i` loads the buffer's cells
  `i` and `p = i ^ %2`, then stores each at the other's cell. `mojo_foot` proves it (`swapFam`,
  its witness `swapFam.wit`): one buffer, read and written, with the partner parameter 2, each
  thread's elements its cell and its partner cell above it (`Kernel.pairIx`). The witness's
  count and partner are 0, so no thread of it passes the guard; a second case, the count 2, the
  partner 1 and a buffer holding `1.0` and `2.0` (`swapArgs2`, `swapMem2`), meets the premises
  (`swapPre2`, `swapSafe2` at one block of two threads), and the evaluator's run there
  (`swapRun2`) exchanges the two floats, thread 0 writing at byte 0 and at byte 4, its partner's
  cell.
* `cswap` (tests/foot/cmp_swap.nvptx.ll): `swap` at 64-bit words, the stores only when the cell's
  loaded word is above the partner's (`icmp sgt` of the two loads). `mojo_foot` proves it
  (`cswapFam`, its witness `cswapFam.wit`): `swap`'s buffer at 8-byte words, the compare of two
  loads from the entry memory a defined condition (`Kernel.loadW`) and the stored loaded words
  defined words (`Kernel.defV`). The partner's load after a store of the cell's loaded word
  (`SNode.loadAfter`, `Kernel.storesLoaded`) is accepted; the mutant, after a store of a
  constant, is refused at `Kernel.pathConds`.
* bitonic_global_step: `Kernel.footOf` accepts it; `Kernel.xorIdx` reads each of its reads and
  writes at the partner as the global index xor parameter 3 (`j`), and `Kernel.andParts` splits its
  guard into `p > i` and `p < n`, the second a bound by parameter 2 (`n`). In both compiled files
  (`False` and `True`, `bitonicNext`), `Kernel.xorCnt` reads the compare's read and the swap's
  store at the partner with the count `n`, at the access's space and size (`accSz`);
  `Kernel.pathAccs` accepts every path, `Kernel.addBuf` merges each buffer's accesses at the cell
  and at the partner into one buffer with partner 3, every check before the paths' passes and
  every path's conditions are defined; on the swap's path the indices' two loads after the
  input's stores (`SNode.loadAfter`), whose words the swap stores, are defined words of their
  width, not the input's stored words (`Kernel.storesLoaded`: those stores store loaded words),
  so `Kernel.pathObls` and `Kernel.pathStores` pass.
* Instances of `Kernel.xor_apart`, and a thread its guard `i < i ^ s` refuses; a thread's index
  and partner (`Kernel.pairIx`) at bitonic's `j = 256`, and `Kernel.Foot.Excl.of_pair` there.

`Kernel.footOf` reads a load's or a store's index at a partner by `Kernel.xorCnt` (which reads
`Kernel.xorIdx`, `Kernel.andParts` and `Kernel.xorAbove`) when no guard bounds it. `Kernel.wordWith`
reads an operation with no flag on two defined words, `Kernel.binOkAt`'s, and `Kernel.footOf` makes
each parameter a `xor` or an `and` reads, itself or through one cast (`Kernel.bitOpnd`), and each
one an integer cast reads a footprint word (`Kernel.bitWords`; a scalar, `Kernel.bitScalars`, if
a buffer's partner). So it accepts a branch on a
comparison of `i ^ s` or `i & s` for a parameter `s` (`xb`, `xg`, `ag`), and one through two casts,
whose first cast reads `s`; `dead`'s comparison is a node no branch reads, which its `ok` check
(`Kernel.total`) accepts. `Kernel.total` reads a `select` whose condition `Kernel.condAtom` reads
and whose arms are defined words or ones it reads, and `Kernel.condDef` a branch on a select of
comparisons and `i1` constants; `copy` and `sel` are accepted. One program each (this IR), at one
thread and one choice of parameters; the readers are evaluated, not proved, here.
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

/-- The space and size of the load or store at position `pc` of block `l` of `fn`, read from its
statement (`Func.stmtAt`): its pointer operand's address space and the store size of its type in
`P`'s layout, as `Kernel.accOf` reads them; `none` at any other statement. -/
def accSz (P : Program) (fn : Func) (l pc : Nat) : Option (Nat × Nat) :=
  match fn.stmtAt l pc with
  | some ⟨_, .load _ t (.mk (.ptr sp) _) _, _⟩ => some (sp, P.layout.stored t)
  | some ⟨_, .store _ (.mk t _) (.mk (.ptr sp) _) _, _⟩ => some (sp, P.layout.stored t)
  | _ => none

/-- `Kernel.xorCnt` of the index of each load and store of a path whose pointer `Kernel.nodeOf`
gives as a `gep`, in the `gep`'s context, under `m` of the guards `gs` the path takes before the
access's block (`m = id`: those guards), at the access's space and size (`accSz`), for the
summaries `pre` of the blocks before (the latest first), in the order of `Kernel.pathAccs`. -/
def xorCnts (P : Program) (fn : Func) (fuel : Nat)
    (m : List (List Summary × SVal × Bool) → List (List Summary × SVal × Bool)) :
    List Summary → List (List Summary × SVal × Bool) → List (Nat × List Cond × Summary) →
      List (Option (Nat × Kernel.Extent × Option Kernel.FootScalar))
  | _, _, [] => []
  | pre, gs, (_, _, S) :: rest =>
    S.effs.filterMap (fun
      | .load l pc p | .store l pc _ p => match Kernel.nodeOf fuel (S :: pre) p with
        | some (c₁, .gep _ _ _ i) => some ((accSz P fn l pc).bind fun z =>
          Kernel.xorCnt P fn fuel (m gs) z.1 z.2 c₁ i)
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

mojo_foot copyFam := copy.prog copy.fn_0

-- `Kernel.footOf` accepts `copy` (`mojo_foot`, its witness `copyFam.wit`): the source read at the
-- partner `p = i ^ %3` (its field `xor` parameter 3) at `%2` cells, the count `p < %2` gives; the
-- destination written at the thread's cell `i`, `%2` cells, under the guard `p > i`, so with the
-- partner 3 too (`Kernel.xorQ`; at ac3e8c89 its field was `none`, an access at the cell carrying
-- no partner then); parameter 2 the accesses' scalar and parameter 3 the `xor`'s
-- (`Kernel.bitScalars`).
#guard copyFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes, e.xor)) ==
  [(0, .mul (.word 2) (.const 4), true, false, some 3),
    (1, .mul (.word 2) (.const 4), false, true, some 3)]
#guard copyFam.foot.scalars ==
  [{ param := 2, width := 32, bound := 2 ^ 31 }, { param := 3, width := 32, bound := 2 ^ 31 }]
example := copyFam.wit

-- The lemma footOf_xor_none of FootRun.lean at ac3e8c89 (no written buffer has a partner; its
-- 0b79b783 form asked it of every buffer) is retired: it is false since a store at a partner cell
-- and the partner of an access under a guard `i < i ^ q`, as `copy`'s destination shows.
example : ¬ ∀ {P : Program} {fn : Func} {paths : List (List (Nat × List Cond × Summary))}
    {F : Kernel.Foot}, Kernel.footOf P fn paths = some F →
      ∀ e ∈ F.bufs, e.writes = true → e.xor = none :=
  fun h => absurd (h copyFam.foot_eq) (by decide +kernel)

/-- The text `copy` is imported from. -/
def copyText : String := include_str "../tests/foot/xor_copy.nvptx.ll"

/-- The branch on the guard `select (p > i), (p < %2), false`. -/
def copyBr : String := "br i1 %22, label %25, label %29"

#guard (copyText.splitOn copyBr).length == 2

/-- Whether a text imports with paths the entry check accepts, of which `Kernel.footOf` gives a
footprint with `copyFam.foot`'s buffers, in some order, and its scalars. -/
def copyFoot (t : String) : Bool :=
  match MojoProofTest.FootGuard.textPaths t with
  | some (P, fn, ps) => coversEntryWith false P fn ps &&
    (Kernel.footOf P fn ps).any fun F : Kernel.Foot =>
      F.bufs.length == copyFam.foot.bufs.length && copyFam.foot.bufs.all F.bufs.contains &&
        F.scalars == copyFam.foot.scalars
  | none => false

/-- `copy` with a block `w` before the guard's branch, reached by every thread `i` with `i < %2`
and `p < %2`, that stores 0 to the destination's cell `ix`. -/
def copyW (ix : String) : String :=
  copyText.replace copyBr ("br i1 %20, label %w, label %29\n\nw:\n" ++
    s!"  %m = getelementptr inbounds float, ptr %8, i64 {ix}\n" ++
    "  store float 0.000000e+00, ptr %m, align 4\n  " ++ copyBr)

-- The control: the text's paths are `copyFam.paths`. The neighbour: `copyW` at the thread's cell
-- `%16`, race-free but refused: `Kernel.pathAccs` accepts each path, and `Kernel.addBuf` refuses
-- to merge the destination's store in `w` (no guard `i < i ^ %3`, no partner) with its store in
-- block 25 (partner 3), so `footOf` gives no footprint. The mutant: `copyW` at the partner `%19`,
-- where threads `i` and `p` both write the destination's cell `i` when `i < p < %2` (`p` in `w`,
-- `i` in block 25), a race. The entry check accepts its paths; `Kernel.xorCnt` reads an index at
-- a partner only under a guard `i < i ^ q` (`Kernel.xorAbove`), which `w` does not take, and no
-- guard bounds the index, so `Kernel.pathAccs` refuses the paths through `w`.
#guard match MojoProofTest.FootGuard.textPaths copyText with
  | some (_, _, ps) => ps == copyFam.paths
  | none => false
#guard copyFoot copyText
#guard !copyFoot (copyW "%16")
#guard match MojoProofTest.FootGuard.textPaths (copyW "%16") with
  | some (P, fn, ps) => coversEntryWith false P fn ps &&
    (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
      Kernel.pathAccs P fn (p.length + 1) [] [] [] p).any (fun accs =>
        (accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) []).isNone) &&
      (Kernel.footOf P fn ps).isNone
  | none => false
#guard !copyFoot (copyW "%19")
#guard match MojoProofTest.FootGuard.textPaths (copyW "%19") with
  | some (P, fn, ps) => coversEntryWith false P fn ps && ps.length == 4 &&
    (ps.filter fun (p : List (Nat × List Cond × Summary)) =>
      (Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isNone).length == 2 &&
      (Kernel.footOf P fn ps).isNone
  | none => false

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

/-- **The width `Kernel.xorCnt_eval` gives at `copy`'s read is 32**, a test of `xorCnt_eval` at
this one program, not a kernel theorem: `Kernel.xorIdx` reads the read's index (`%19 = xor i64 %16,
%18`, register 19 in the context of block 26, the read's) at parameter 3 and 32 bits at the fuel
`Kernel.footOf` reads the path at, by evaluation, and `xorCnt_eval` gives the width `xorIdx`
reads (`copy_xor_eval`). -/
theorem copy_idx_w {w : Nat}
    (h : Kernel.xorIdx copy.prog copy.fn_0 5 [copyFam.b2, copyFam.b1, copyFam.b0] (.reg 19) =
      some (3, w)) :
    w = 32 := by
  have h32 : Kernel.xorIdx copy.prog copy.fn_0 5 [copyFam.b2, copyFam.b1, copyFam.b0] (.reg 19) =
      some (3, 32) := by
    decide +kernel
  rw [h32] at h
  cases h
  rfl

/-- **The read's index at one thread and partner**, thread 1 of `L23` with `%2 = %3 = 5`: the
read's index (register 19) at the entry valuation of block 26, the read's, is the 64-bit word of
`1 ^ 5 = 4` (`copy_cell_xor`), the value `Kernel.xorCnt_eval` gives at the 32-bit word `cs = 5`
that the registers of parameter 3 hold, by evaluation. -/
theorem copy_idx_val :
    let V := (wordV copy.prog copy.fn_0 1 [(2, 5), (3, 5)]).lastWith false 4 copyFam.b0
      [(25, copyFam.b1.obls, copyFam.b1), (26, copyFam.b2.obls, copyFam.b2)]
    (SVal.reg 19).eval V.1 (vals V.1 copyFam.b2.nodes) = .ok (.bits 64 (BitVec.ofNat 64 4)) := by
  rfl

/-- Thread 1's cell xor the 32-bit word 5 is 4 at `L23`, a test of `Kernel.cellOf_none` at this
one program and launch, not a kernel theorem: the cell is the thread's number, `copy` having no
literal stride. -/
theorem copy_cell_xor : Kernel.cellOf copy.fn_0 L23 1 ^^^ (BitVec.ofNat 32 5).toNat = 4 := by
  rw [Kernel.cellOf_none (fn := copy.fn_0) L23 (by decide +kernel)]
  decide

/-- **`Kernel.xorCnt_eval` at `copy`'s read**, a test of the theorem at this one program, thread 1
of `L23` and the words `%2 = %3 = 5`, not a kernel theorem: at the read's index (register 19 of
block 26) under the conditions the path takes to block 26 (the entry's exit, node 18, taken
false; block 25's, register 22, taken true; each by evaluation), the theorem's width is 32
(`copy_idx_w`), and at the index's value there (`copy_idx_val`) its conclusion gives the thread's
cell below the partner cell, the cell xor 5, and that below 5. -/
theorem copy_xor_eval :
    Kernel.cellOf copy.fn_0 L23 1 < Kernel.cellOf copy.fn_0 L23 1 ^^^ (BitVec.ofNat 32 5).toNat ∧
      Kernel.cellOf copy.fn_0 L23 1 ^^^ (BitVec.ofNat 32 5).toNat < (BitVec.ofNat 32 5).toNat := by
  obtain ⟨-, w, hxi, h⟩ := Kernel.xorCnt_eval (fuel := 5)
    (V := wordV copy.prog copy.fn_0 1 [(2, 5), (3, 5)]) (l := 4) (ds := copyFam.b0.obls)
    (S := copyFam.b0)
    (qb := [(25, copyFam.b1.obls, copyFam.b1), (26, copyFam.b2.obls, copyFam.b2)])
    (ps₂ := [(25, copyFam.b1.obls, copyFam.b1), (26, copyFam.b2.obls, copyFam.b2)])
    (gs := [([copyFam.b0], .node 18, false), ([copyFam.b1, copyFam.b0], .reg 22, true)])
    (sp := 1) (size := 4) (idx := .reg 19) (q := 3) (cnt := .word 2)
    (sc := { param := 2, width := 32, bound := 2 ^ 31 }) copyFam.foot_eq (by decide +kernel)
    (by decide) (noPhi_of_all (by decide +kernel)) (List.prefix_refl _) rfl rfl rfl
    (by
      intro g hg
      simp only [List.mem_cons, List.mem_nil_iff, or_false] at hg
      rcases hg with rfl | rfl
      · exact ⟨[], List.nil_prefix, rfl, 1, 0#1, by rfl, rfl⟩
      · exact ⟨[(25, copyFam.b1.obls, copyFam.b1)], ⟨[_], rfl⟩, rfl, 1, 1#1, by rfl, rfl⟩)
    (by decide +kernel)
  obtain rfl := copy_idx_w hxi
  obtain ⟨-, h1, h2⟩ := h (BitVec.ofNat 32 5) (wordV_reg rfl) (by decide) (BitVec.ofNat 32 5)
    (wordV_reg rfl) (by decide) _ copy_idx_val
  exact ⟨h1, h2⟩

set_option mojo_import.root "tests/foot" in
mojo_import "xor_copy_blk.nvptx.ll" as blk

/-- error: mojo_foot: no witness of the footprint of blk.fn_0: its blocks at the witness's
arguments hold 8796093014020 bytes ([8796093014020, 0]), more than the witness's limit of 2 ^ 20
bytes, checked before any byte is built -/
#guard_msgs (whitespace := lax) in
mojo_foot blkFam := blk.prog blk.fn_0
mojo_kernel blkFam := blk.prog blk.fn_0 reads p0 := a0, p1 := a1 scalars p2 := a2, p3 := a3

-- `Kernel.pathAccs` reads every path: the copy's read, whose index (the block's first cell xor
-- `%3`) no guard bounds (`Kernel.guardCnt`) and is no partner (`Kernel.xorCnt`), is a bounded
-- read, the `noundef` parameter 3 a defined word (`Kernel.wordW` at `Kernel.defArgs`).
#guard blkFam.paths.map (fun p =>
    (Kernel.pathAccs blk.prog blk.fn_0 (p.length + 1) [] [] [] p).isSome) == [true, true, true]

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

-- The neighbour: the condition `trunc i to i1`, a defined `i1` that is no comparison, a word of
-- width 1 that `Kernel.wordWith` reads (`Kernel.condAtom`): `Kernel.pathConds` accepts the branch
-- on the select, and `footOf` gives a footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (selText.replace selCond "%18 = trunc i64 %15 to i1") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2] [] p) &&
      (Kernel.footOf P fn ps).isSome
  | none => false

-- The mutant: the condition `i + (2 ^ 63 - 1) > 0` with `nsw`, `poison` at every thread past 0,
-- where the select is `poison` and the branch on it undefined behavior. `Kernel.wordWith` reads
-- no operation with flags, so `Kernel.condDef` refuses the select and `Kernel.pathConds` the
-- branch, and `footOf` gives no footprint. (A select's arm `undef` or `poison` is outside the block
-- checker's fragment.)
#guard match MojoProofTest.FootGuard.textPaths (selText.replace selCond
    "%p = add nsw i64 %15, 9223372036854775807\n  %18 = icmp sgt i64 %p, 0") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome &&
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

-- The neighbour: the `xor` of `%3`, a parameter no access bounds, through two casts, which
-- `Kernel.bitOpnd` does not read at the `xor`; the `trunc` reads `%3` (`Kernel.castArgs`), so `%3`
-- is a footprint word (`Kernel.bitWords`). The path checker accepts its paths and
-- `Kernel.pathAccs` its accesses; `Kernel.pathConds` at the count's parameter alone refuses the
-- branch on the comparison, and `footOf` gives a footprint with `%3` among its words.
#guard match MojoProofTest.FootGuard.textPaths (xbText.replace xbXor
    "%t = trunc i32 %3 to i16\n  %s = sext i16 %t to i64\n  %18 = xor i64 %16, %s") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2] [] p) &&
      ((Kernel.footOf P fn ps).map fun F => F.words.any (·.1 == 3)) == some true
  | none => false

-- The mutant: `shl` by `%2` for the `xor`, `poison` when `%2` is 64 or more, so the branch on the
-- comparison undefined behavior there. `Kernel.wordWith` reads no shift by a parameter
-- (`Kernel.binOk`), so `Kernel.pathConds` refuses the branch, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (xbText.replace xbXor "%18 = shl i64 %16, %17") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

set_option mojo_import.root "tests/foot" in
mojo_import "xor_guard.nvptx.ll" as xg

mojo_foot xgFam := xg.prog xg.fn_0

-- `Kernel.footOf` accepts `xg` (`mojo_foot`): the source read and the destination written at `%2`
-- cells, parameter 2 the accesses' scalar, and parameter 3, the `xor`'s, a word of 32 bits
-- (`Kernel.bitWords`; no buffer has it as partner, so it is no scalar, `Kernel.bitScalars`).
#guard xgFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes)) ==
  [(0, .mul (.word 2) (.const 4), true, false), (1, .mul (.word 2) (.const 4), false, true)]
#guard xgFam.foot.scalars == [{ param := 2, width := 32, bound := 2 ^ 31 }]
#guard xgFam.foot.words == [(3, 32)]

-- `dead`'s `xor` reads parameter 2, its accesses' scalar: its footprint has no other scalar and
-- no word.
#guard dead_safe.foot.scalars == [{ param := 2, width := 32, bound := 2 ^ 31 }]
#guard dead_safe.foot.words == []

/-- The text `xg` is imported from. -/
def xgText : String := include_str "../tests/foot/xor_guard.nvptx.ll"

/-- The `xor` of the global index and `%3` (sign extended). -/
def xgXor : String := "%19 = xor i64 %16, %18"

#guard (xgText.splitOn xgXor).length == 2

-- The control: the text's paths are `xgFam.paths`, and `footOf` accepts them with `xgFam.foot`'s
-- buffers, scalars and words.
#guard match MojoProofTest.FootGuard.textPaths xgText with
  | some (P, fn, ps) => ps == xgFam.paths &&
    (Kernel.footOf P fn ps).map (fun F : Kernel.Foot => (F.bufs, F.scalars, F.words)) ==
      some (xgFam.foot.bufs, xgFam.foot.scalars, xgFam.foot.words)
  | none => false

-- With `range(i32 -2147483648, 0)` on `%3` (its sign bit set): `%3` is a footprint word, not a
-- scalar, so the witness's argument for it is `2 ^ 31`, the least word the attribute admits, and
-- `preWhy` names no conjunct of the caller's side there.
#guard (xgText.splitOn "i32 noundef %3)").length == 2
#guard match MojoProofTest.FootGuard.textPaths (xgText.replace "i32 noundef %3)"
    "i32 noundef range(i32 -2147483648, 0) %3)") with
  | some (P, fn, ps) => match Kernel.footOf P fn ps with
    | some F => F.words == [(3, 32)] && match footWitness F P.layout fn with
      | .ok (args, bufs, ro, al) => args[3]? == some (Witness.int 32 (2 ^ 31)) &&
        (preWhy F fn P.layout args (dataView (Witness.mem P.layout bufs ro al))).isNone
      | .error _ => false
    | none => false
  | none => false

-- The neighbour: an `or` for the `xor`, which `Kernel.wordWith` reads: `footOf` gives a
-- footprint with `%3` among its words (`xgCast` reads it, `Kernel.castArgs`).
#guard match MojoProofTest.FootGuard.textPaths (xgText.replace xgXor "%19 = or i64 %16, %18") with
  | some (P, fn, ps) =>
    ((Kernel.footOf P fn ps).map fun F => F.words.any (·.1 == 3)) == some true
  | none => false

-- The refused neighbour: an `or disjoint` for the `xor`, `poison` where the operands share a set
-- bit, which `Kernel.wordWith` does not read (an operation with a flag). The path checker
-- accepts its paths and `Kernel.pathAccs` its accesses; `Kernel.pathConds` refuses the branch on
-- the comparison, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (xgText.replace xgXor "%19 = or disjoint i64 %16, %18") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

/-- The cast of `%3` the `xor` reads. -/
def xgCast : String := "%18 = sext i32 %3 to i64"

#guard (xgText.splitOn xgCast).length == 2

-- The mutant: `%2 + (2 ^ 63 - 1)` with `nsw` for the cast, `poison` at every `%2 > 0`, so the
-- `xor` of it `poison` and the branch on its comparison undefined behavior at every thread that
-- reaches it (each has `i < %2`). `Kernel.bitWords` reads no `add` and `Kernel.wordWith` no
-- operation with flags, so `Kernel.pathConds` refuses the branch even at parameter 3, and
-- `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (xgText.replace xgCast "%18 = add nsw i64 %17, 9223372036854775807") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2, 3] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

set_option mojo_import.root "tests/foot" in
mojo_import "and_guard.nvptx.ll" as ag

mojo_foot agFam := ag.prog ag.fn_0

-- `Kernel.footOf` accepts `ag` (`mojo_foot`): `xg`'s buffers, parameter 2 the accesses' scalar
-- and parameter 3, the `and`'s, a word of 32 bits (`Kernel.bitWords`).
#guard agFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes)) ==
  [(0, .mul (.word 2) (.const 4), true, false), (1, .mul (.word 2) (.const 4), false, true)]
#guard agFam.foot.scalars == [{ param := 2, width := 32, bound := 2 ^ 31 }]
#guard agFam.foot.words == [(3, 32)]

/-- The text `ag` is imported from. -/
def agText : String := include_str "../tests/foot/and_guard.nvptx.ll"

/-- The `and` of the global index and `%3` (sign extended). -/
def agAnd : String := "%19 = and i64 %16, %18"

#guard (agText.splitOn agAnd).length == 2
#guard (agText.splitOn xgCast).length == 2

-- The control: the text's paths are `agFam.paths`, and `footOf` accepts them with `agFam.foot`'s
-- buffers, scalars and words.
#guard match MojoProofTest.FootGuard.textPaths agText with
  | some (P, fn, ps) => ps == agFam.paths &&
    (Kernel.footOf P fn ps).map (fun F : Kernel.Foot => (F.bufs, F.scalars, F.words)) ==
      some (agFam.foot.bufs, agFam.foot.scalars, agFam.foot.words)
  | none => false

-- The neighbour: an `or` for the `and`, which `Kernel.wordWith` reads: `footOf` gives a
-- footprint with `%3` among its words.
#guard match MojoProofTest.FootGuard.textPaths (agText.replace agAnd "%19 = or i64 %16, %18") with
  | some (P, fn, ps) =>
    ((Kernel.footOf P fn ps).map fun F => F.words.any (·.1 == 3)) == some true
  | none => false

-- The refused neighbour: an `or disjoint` for the `and`, which `Kernel.wordWith` does not read.
-- The path checker accepts its paths and `Kernel.pathAccs` its accesses; `Kernel.pathConds`
-- refuses the branch on the comparison, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (agText.replace agAnd "%19 = or disjoint i64 %16, %18") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

-- The mutant: `%2 + (2 ^ 63 - 1)` with `nsw` for the cast, `poison` at every `%2 > 0`, so the
-- `and` of it `poison` and the branch on its comparison undefined behavior at every thread that
-- reaches it. `Kernel.wordWith` reads no operation with flags, so `Kernel.pathConds` refuses the
-- branch even at parameter 3, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (agText.replace xgCast "%18 = add nsw i64 %17, 9223372036854775807") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2, 3] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

set_option mojo_import.root "tests/foot" in
mojo_import "xor_cond.nvptx.ll" as xc

mojo_foot xcFam := xc.prog xc.fn_0

-- `Kernel.footOf` accepts `xc` (`mojo_foot`): `ag`'s buffers, scalars and words, its branch on
-- `(%23 xor %22) xor true`, the `xor i1` of two comparisons' `xor i1` and `true`
-- (`Kernel.condAtom`: `Kernel.wordWith` reads the `xor`s of comparisons at width 1), and
-- `Kernel.total` the `xor`s (`Kernel.wordW` reads each comparison at width 1).
#guard xcFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes)) ==
  [(0, .mul (.word 2) (.const 4), true, false), (1, .mul (.word 2) (.const 4), false, true)]
#guard xcFam.foot.scalars == [{ param := 2, width := 32, bound := 2 ^ 31 }]
#guard xcFam.foot.words == [(3, 32)]

/-- The text `xc` is imported from. -/
def xcText : String := include_str "../tests/foot/xor_cond.nvptx.ll"

/-- The `xor i1` of the two comparisons. -/
def xcXor : String := "%24 = xor i1 %23, %22"

#guard (xcText.splitOn xcXor).length == 2
#guard (xcText.splitOn xgCast).length == 2

-- The control: the text's paths are `xcFam.paths`, and `footOf` accepts them with `xcFam.foot`'s
-- buffers, scalars and words.
#guard match MojoProofTest.FootGuard.textPaths xcText with
  | some (P, fn, ps) => ps == xcFam.paths &&
    (Kernel.footOf P fn ps).map (fun F : Kernel.Foot => (F.bufs, F.scalars, F.words)) ==
      some (xcFam.foot.bufs, xcFam.foot.scalars, xcFam.foot.words)
  | none => false

-- An `i1` parameter `%flag` with `range(i1 1, 0)` (only `true`) that the outer `xor` reads in
-- place of `%22`: `%flag` is a footprint word of width 1, not a scalar, so the witness's argument
-- for it is `true` and `preWhy` names no conjunct of the caller's side there.
#guard (xcText.splitOn "i32 noundef %3)").length == 2
#guard match MojoProofTest.FootGuard.textPaths
    ((xcText.replace "i32 noundef %3)" "i32 noundef %3, i1 noundef range(i1 1, 0) %flag)").replace
      xcXor "%24 = xor i1 %23, %flag") with
  | some (P, fn, ps) => match Kernel.footOf P fn ps with
    | some F => F.words == [(3, 32), (4, 1)] && match footWitness F P.layout fn with
      | .ok (args, bufs, ro, al) => args[4]? == some (Witness.int 1 1) &&
        (preWhy F fn P.layout args (dataView (Witness.mem P.layout bufs ro al))).isNone
      | .error _ => false
    | none => false
  | none => false

-- The neighbour: an `or i1` for the comparisons' `xor`, which `Kernel.wordWith` reads at width 1:
-- `footOf` gives a footprint.
#guard match MojoProofTest.FootGuard.textPaths (xcText.replace xcXor "%24 = or i1 %23, %22") with
  | some (P, fn, ps) => (Kernel.footOf P fn ps).isSome
  | none => false

-- The refused neighbour: an `or disjoint i1` for the comparisons' `xor`, `poison` when both are
-- true, which `Kernel.wordWith` does not read, so `Kernel.condAtom` does not read the outer `xor`
-- of it: `Kernel.pathConds` refuses the branch, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (xcText.replace xcXor "%24 = or disjoint i1 %23, %22") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2, 3] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

-- The mutant: `%2 + (2 ^ 63 - 1)` with `nsw` for `%3`'s cast, `poison` at every `%2 > 0`, so both
-- comparisons, their `xor` and the branch's condition are `poison` and the branch is undefined
-- behavior at every thread that reaches it. `Kernel.wordWith` reads no operation with flags, so
-- `Kernel.pathConds` refuses the branch, and `footOf` gives no footprint.
#guard match MojoProofTest.FootGuard.textPaths
    (xcText.replace xgCast "%18 = add nsw i64 %17, 9223372036854775807") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps &&
      (ps.mapM fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome &&
      !(ps.all fun (p : List (Nat × List Cond × Summary)) =>
        Kernel.pathConds P fn (p.length + 1) [2, 3] [] p) &&
      (Kernel.footOf P fn ps).isNone
  | none => false

-- `Kernel.footOf` accepts bitonic_global_step (`False`) at its paths. On the swap's path, each
-- access at the partner `p = i ^ j` (the input's two loads twice, its two stores, the indices'
-- load and store at `p`) reads parameter 3; the guard splits into `p > i` and `p < n` (parameter
-- 2), on both paths through the compare.
#guard (Kernel.footOf SweepSafe.bf.prog SweepSafe.bf.fn_0 Kernels.bitonicF_safe.paths).isSome
#guard Kernels.bitonicF_safe.paths.map
    (fun p => xorAccs SweepSafe.bf.prog SweepSafe.bf.fn_0 (p.length + 1) [] p) ==
  [[], [none, some (3, 32), none, some (3, 32), some (3, 32), none, none, some (3, 32),
    some (3, 32), none], [none, some (3, 32)], []]
#guard Kernels.bitonicF_safe.paths.map
    (fun p => xorBounds SweepSafe.bf.prog SweepSafe.bf.fn_0 p (parts Kernel.andParts p)) ==
  [[], [((3, 32), none), ((3, 32), some (2, 32))], [((3, 32), none), ((3, 32), some (2, 32))], []]

/-- The block, position and kind (`true`: a store) of the first effect of a path that
`Kernel.effAcc` refuses, under the guards `gs` the path takes before the effect's block (as
`Kernel.pathAccs` collects them), for the summaries `pre` of the blocks before (the latest first);
`none`: it refuses none. -/
def firstRefused (P : Program) (fn : Func) (fuel : Nat) :
    List Summary → List (List Summary × SVal × Bool) → List (Nat × List Cond × Summary) →
      Option (Nat × Nat × Bool)
  | _, _, [] => none
  | pre, gs, (_, _, S) :: rest =>
    match S.effs.find? (fun e => (Kernel.effAcc P fn fuel [] (S :: pre) gs e).isNone) with
    | some (.load l pc _) => some (l, pc, false)
    | some (.store l pc _ _) => some (l, pc, true)
    | some (.alloca l pc _ _) | some (.live l pc _ _) => some (l, pc, false)
    | none => firstRefused P fn fuel (S :: pre)
        (gs ++ ((Kernel.taken S.exit (rest.head?.map (·.1))).map fun c => (S :: pre, c)).toList)
        rest

/-- For the first load or store of a path at position `pc` of block `l` whose pointer
`Kernel.nodeOf` gives as a `gep`: the `gep`'s index and `Kernel.xorCnt` of it, in the `gep`'s
context, under the guards `gs` the path takes before the access's block, at the access's space
and size (`accSz`), for the summaries `pre` of the blocks before (the latest first). -/
def xorAt (P : Program) (fn : Func) (fuel l pc : Nat) :
    List Summary → List (List Summary × SVal × Bool) → List (Nat × List Cond × Summary) →
      Option (SVal × Option (Nat × Kernel.Extent × Option Kernel.FootScalar))
  | _, _, [] => none
  | pre, gs, (_, _, S) :: rest =>
    match S.effs.findSome? (fun
      | .load l' pc' p | .store l' pc' _ p => if l' == l && pc' == pc then some p else none
      | _ => none) with
    | some p => match Kernel.nodeOf fuel (S :: pre) p with
      | some (c₁, .gep _ _ _ i) => some (i, (accSz P fn l pc).bind fun z =>
        Kernel.xorCnt P fn fuel gs z.1 z.2 c₁ i)
      | _ => none
    | none => xorAt P fn fuel l pc (S :: pre)
        (gs ++ ((Kernel.taken S.exit (rest.head?.map (·.1))).map fun c => (S :: pre, c)).toList)
        rest

/-- The buffers `Kernel.footOf` merges (`Kernel.addBuf`) from the accesses of the paths `ps` of
`fn` (of `P`), the parameters of its scalars (the accesses', then `Kernel.bitScalars`', the
partners', then `Kernel.prodScalars`') and those of its words (`Kernel.bitWords`' that are no
scalar's), as `footOf` computes them before its checks of the conditions; `none` where
`Kernel.pathAccs` or the merge refuses. -/
def footParts (P : Program) (fn : Func) (ps : List (List (Nat × List Cond × Summary))) :
    Option (List Kernel.FootBuf × List Nat × List Nat) := do
  let accs ← ps.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] [] p
  let bufs ← accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) []
  let s₀ := (accs.flatten.filterMap (·.2)).eraseDups
  let s₁ := s₀ ++ Kernel.bitScalars fn ps s₀ bufs
  let scalars := s₁ ++ Kernel.prodScalars fn bufs s₁
  pure (bufs, scalars.map (·.param),
    ((Kernel.bitWords fn ps s₀).filter fun qw => !scalars.any (·.param == qw.1)).map (·.1))

/-- The obligations of the blocks of a path that `Kernel.oblOk` refuses (each with its block's
label), at scalars `sc` and buffers `bs`, for the summaries `pre` of the blocks before (the latest
first), as `Kernel.pathObls` checks them. -/
def oblsRefused (P : Program) (fn : Func) (fuel : Nat) (sc bs : List Nat) :
    List Summary → List (Nat × List Cond × Summary) → List (Nat × Cond)
  | _, [] => []
  | pre, (l, ds, S) :: rest =>
    ((S.obls ++ ds).filter (fun c => !Kernel.oblOk P fn fuel sc bs (S :: pre) S.effs c)).map
      (l, ·) ++ oblsRefused P fn fuel sc bs (S :: pre) rest

/-- What `Kernel.footOf` reads of a compiled bitonic_global_step `fn` (of `P`) at its paths `ps`
(the importer's labels: the text's block 34 is 35, its block 40 is 42), each check in
`Kernel.footOf`'s order. The compare's read of the input at the partner (block 35, position 1,
`%36 = load i64, ptr %27`, the index node 19, `%25 = xor i64 %20, %11`) has `Kernel.xorCnt`'s
partner, parameter 3 (`j`), its count `%2` (`n`, by `%28 = icmp slt i64 %25, %10` and
`%10 = sext i32 %2 to i64`) and that count's scalar (32 bits, below `2 ^ 31`), at the load's space
and size (`accSz`: generic, 8 bytes), as the swap's first store at the partner (block 42, position
2, `store i64 %41, ptr %27`) has. `Kernel.footOf`'s checks of the parameters pass,
`Kernel.effAcc` takes every effect of every path (`Kernel.pathAccs`), and `Kernel.addBuf` merges
each buffer's accesses at the cell and at the partner, the input and the indices, read and
written, each with the partner 3 (`Kernel.xorQ` at the cell under the guard `p > i`), each
written one's extent a guard's (`Kernel.guardExt`) and each extent below its space's bound
(`Kernel.Extent.fits`); the scalars are parameter 2 (`n`, the count's) and 3 (`j`, the `xor`'s
and each buffer's partner; `Kernel.bitScalars`), the words parameter 4 (`k`, the `and`'s;
`Kernel.bitWords`), each partner a scalar, no written buffer loaded with `!invariant.load` and no
scalar `byval`. Every path's conditions are defined (`Kernel.pathConds` at the scalars' and the
words' parameters): block 35's branch on `%39 = xor i1 %38, true`, `%38 = xor i1 %37, %23`,
with `%37 = icmp slt i64 %35, %36` a comparison of two loads of the input from the entry memory
(`SNode.load`, read by `Kernel.loadW`). Every path's obligations hold (`Kernel.pathObls`) and so
do its stores' (`Kernel.pathStores`): on the path through the swap (index 1), at block 42, the
nodes 2 and 3, `%43 = load i64, ptr %21` and `%44 = load i64, ptr %26`, are the loads of the
indices after the block's two stores to the input (`SNode.loadAfter`), which store the block's
two loaded words of the input (`Kernel.storesLoaded`), so `Kernel.loadW` reads them as words; and
`Kernel.footOf` accepts the paths. -/
def bitonicNext (P : Program) (fn : Func) (ps : List (List (Nat × List Cond × Summary))) : Bool :=
  let cnt := some (3, Kernel.Extent.word 2, some { param := 2, width := 32, bound := 2 ^ 31 })
  ps.map (·.map (·.1)) == [[5, 32, 34], [5, 33, 35, 42, 48, 49, 34], [5, 33, 35, 43, 48, 49, 34],
      [5, 33, 36, 49, 34]] &&
    (ps[2]?.bind fun p => xorAt P fn (p.length + 1) 35 1 [] [] p) == some (.node 19, cnt) &&
    (ps[1]?.bind fun p => (xorAt P fn (p.length + 1) 42 2 [] [] p).map (·.2)) == some cnt &&
    fn.params.all Kernel.byvalOne && fn.byvalPlaced P.layout (fn.params.map fun _ => .undef) &&
    (Kernel.fnStride fn).all (fun C => decide (C < 2 ^ 31)) &&
    ps.map (fun p => firstRefused P fn (p.length + 1) [] [] p) == [none, none, none, none] &&
    ps.all (fun p => (Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isSome) &&
    (footParts P fn ps).any (fun (bufs, sc, ws) =>
      bufs.map (fun e => (e.param, e.reads, e.writes, e.xor)) ==
          [(1, true, true, some 3), (0, true, true, some 3)] && sc == [2, 3] && ws == [4] &&
        (bufs.all fun e => !e.writes || Kernel.guardExt e.extent) &&
        (bufs.all fun e => e.extent.fits P.layout e.space) &&
        (bufs.all fun e => e.xor.all fun q => sc.contains q) &&
        (bufs.all fun e => !(e.inv && e.writes)) &&
        (sc.all fun q => fn.params[q]?.any (·.byval?.isNone)) &&
        ps.map (fun p => Kernel.pathConds P fn (p.length + 1) (sc ++ ws) [] p) ==
          [true, true, true, true] &&
        ps.map (fun p =>
            Kernel.pathObls P fn (p.length + 1) (sc ++ ws) (bufs.map (·.param)) [] p) ==
          [true, true, true, true] &&
        ps.map (fun p => oblsRefused P fn (p.length + 1) (sc ++ ws) (bufs.map (·.param)) [] p) ==
          [[], [], [], []] &&
        ps.map (fun p => Kernel.pathStores P fn (p.length + 1) (sc ++ ws) [] p) ==
          [true, true, true, true]) &&
    (ps[1]?.bind fun p => p[3]?).any (fun (_, _, S) =>
      (S.nodes.take 4).map (fun
        | .load .. => 0
        | .loadAfter .. => 1
        | _ => 2) == [0, 0, 1, 1]) &&
    (Kernel.footOf P fn ps).isSome

-- Both compiled files, `False` and `True`: the read at the partner and its count, the merge, the
-- checks before the paths', the obligations of the loads after the stores, and the footprint.
#guard bitonicNext SweepSafe.bf.prog SweepSafe.bf.fn_0 Kernels.bitonicF_safe.paths
#guard bitonicNext SweepSafe.bt.prog SweepSafe.bt.fn_0 Kernels.bitonicT_safe.paths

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

-- `swap` comes last: `mojo_kernel.share` would give a later family a block of its as `swapFam`'s
-- (`sel`'s branch block is the swap's block 21).
set_option mojo_import.root "tests/foot" in
mojo_import "xor_swap.nvptx.ll" as swap

mojo_foot swapFam := swap.prog swap.fn_0

-- `Kernel.footOf` accepts `swap` (`mojo_foot`, its witness `swapFam.wit`): one buffer, read and
-- written at the thread's cell `i` (under the guard `p > i`, `Kernel.xorQ`) and at the partner
-- `p = i ^ %2` (`Kernel.xorCnt`), so with the partner parameter 2, `%1` cells (`i < %1` and
-- `p < %1`); parameter 1 the accesses' scalar and parameter 2 the `xor`'s (`Kernel.bitScalars`).
-- Each thread's elements are its cell and its partner cell above it (`Kernel.pairIx`), and
-- `Kernel.Foot.Excl.of_pair` makes each element one thread's.
#guard swapFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes, e.xor)) ==
  [(0, .mul (.word 1) (.const 4), true, true, some 2)]
#guard swapFam.foot.scalars.map (·.param) == [1, 2]
example := swapFam.wit

-- On the path through the swap, `Kernel.xorCnt` reads the second load and the second store at
-- the partner (parameter 2, the count `%1`), at the accesses' space and size (`accSz`: generic,
-- 4 bytes); the first load and the first store, at the cell, are no xor index.
#guard swapFam.paths.map (fun p => xorCnts swap.prog swap.fn_0 (p.length + 1) id [] [] p) ==
  [[], [none, some (2, .word 1, some { param := 1, width := 32, bound := 2 ^ 31 }), none,
    some (2, .word 1, some { param := 1, width := 32, bound := 2 ^ 31 })], []]

/-- A second case of `swap`, beside the witness's least scalars (the count 0 and the partner 0,
at which no thread passes the guard): the buffer at block 1 (`MojoProofTest.FootHalf.buf`), the
count 2 and the partner 1. -/
def swapArgs2 : List Val := [MojoProofTest.FootHalf.buf 1, Witness.int 32 2, Witness.int 32 1]

/-- A writable buffer of the two floats `1.0` and `2.0` (the words `0x3f800000` and
`0x40000000`, 8 bytes), block 1 (`Witness.mem`). -/
def swapMem2 : Mem := Witness.mem swap.prog.layout [(4, [0x3f800000, 0x40000000])] [false]

/-- `swapArgs2` and `swapMem2` meet every field of `swapFam.foot.Pre`: `Kernel.Foot.pre?_sound`
at the test `pre?`, evaluated by the kernel. -/
theorem swapPre2 : swapFam.foot.Pre swap.fn_0 swap.prog.layout swapArgs2 swapMem2 :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel)

/-- **`swapFam` at a launch whose thread writes at its partner**: `Kernel.Safe` at one block of
two threads, `swapArgs2` and `swapMem2` (`swapPre2`), at every admission. Thread 0 passes the
guard (its partner `0 ^ 1 = 1` is above it and below the count), thread 1 does not (its partner
0 is below it). A test at this one launch, arguments and memory. -/
theorem swapSafe2 (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe swap.prog swap.fn_0 (launch2 1 1 2 1) swapArgs2 swapMem2 adm
      (fun m => some m.blocks) :=
  swapFam (by decide +kernel) swapPre2

/-- The evaluator's run of `swap` at `swapSafe2`'s launch, arguments and memory (the address
choice `fun _ => 0`, the oracle `fun _ _ => 0`, 100 steps a thread, 4 phases): block 1's bytes 0
to 7 after it, and its writes, newest first, as (thread, block, offset, bytes); `none` if the
start or the run stops. -/
def swapRun2 : Option (List MemByte × List (Nat × Nat × Int × Nat)) :=
  match Grid.start swap.prog swap.fn_0 (launch2 1 1 2 1) swapArgs2 swapMem2 (fun _ => 0)
      (fun _ _ => 0) with
  | .ok (g, c) => match g.run (launch2 1 1 2 1) c 100 4 with
    | .ok g => (g.mem.blocks 1).map fun b => ((List.range 8).map b.bytes,
        g.mem.trace.filterMap fun
          | .access a => if a.write then some (a.who.thread, a.ptr.block, a.ptr.off, a.len)
            else none
          | .barrier _ => none)
    | .error _ => none
  | .error _ => none

-- The run exchanges the two floats: thread 0 writes `2.0` at byte 0 (its cell) and `1.0` at byte
-- 4 (its partner's cell, the write `swapFam`'s partner accesses cover), and no other write is
-- made (thread 1 does not pass the guard).
#guard swapRun2 == some (leBytes 4 0x40000000 ++ leBytes 4 0x3f800000, [(0, 1, 4, 4), (0, 1, 0, 4)])

-- `cswap` is `swap` with 64-bit words and a compare of the two loaded words before the stores
-- (bitonic_global_step's shape).
set_option mojo_import.root "tests/foot" in
mojo_import "cmp_swap.nvptx.ll" as cswap

mojo_foot cswapFam := cswap.prog cswap.fn_0

-- `Kernel.footOf` accepts `cswap` (`mojo_foot`, its witness `cswapFam.wit`): `swap`'s buffer at
-- 8-byte words, read and written at the cell and at the partner (parameter 2), and its scalars 1
-- and 2. The branch on `%27 = icmp sgt i64 %24, %26` compares two loads of the buffer from the
-- entry memory (`Kernel.loadW`), and the swap stores those loaded words (`Kernel.defV`).
#guard cswapFam.foot.bufs.map (fun e => (e.param, e.extent, e.reads, e.writes, e.xor)) ==
  [(0, .mul (.word 1) (.const 8), true, true, some 2)]
#guard cswapFam.foot.scalars.map (·.param) == [1, 2]
example := cswapFam.wit

/-- `cswap`'s buffers, and its scalars' and words' parameters, as `Kernel.footOf` merges them
(`footParts`). -/
def cswapParts : List Kernel.FootBuf × List Nat :=
  ((footParts cswap.prog cswap.fn_0 cswapFam.paths).map fun (bs, sc, ws) => (bs, sc ++ ws)).getD
    ([], [])

-- `Kernel.pathAccs` takes every path; the loads and stores at the partner are `Kernel.xorCnt`'s
-- (parameter 2, the count `%1`).
#guard cswapFam.paths.all fun p =>
  (Kernel.pathAccs cswap.prog cswap.fn_0 (p.length + 1) [] [] [] p).isSome
#guard cswapParts.1 == cswapFam.foot.bufs
#guard cswapParts.2 == [1, 2]
#guard cswapFam.paths.map (fun p => xorCnts cswap.prog cswap.fn_0 (p.length + 1) id [] [] p) ==
  [[], [none, some (2, .word 1, some { param := 1, width := 32, bound := 2 ^ 31 }), none,
    some (2, .word 1, some { param := 1, width := 32, bound := 2 ^ 31 })],
    [none, some (2, .word 1, some { param := 1, width := 32, bound := 2 ^ 31 })], []]

-- Each path's conditions (`Kernel.pathConds`), obligations (`Kernel.pathObls`) and stored values
-- (`Kernel.pathStores`) are defined, the paths through the compare (indices 1, the swap, and 2,
-- no swap) among them.
#guard cswapFam.paths.map (fun p =>
    (Kernel.pathConds cswap.prog cswap.fn_0 (p.length + 1) cswapParts.2 [] p,
      Kernel.pathObls cswap.prog cswap.fn_0 (p.length + 1) cswapParts.2
        (cswapParts.1.map (·.param)) [] p,
      Kernel.pathStores cswap.prog cswap.fn_0 (p.length + 1) cswapParts.2 [] p)) ==
  [(true, true, true), (true, true, true), (true, true, true), (true, true, true)]

/-- The text `cswap` is imported from. -/
def cswapText : String := include_str "../tests/foot/cmp_swap.nvptx.ll"

/-- The compare's second load, of the cell at the partner. -/
def cswapLd : String := "%26 = load i64, ptr %25, align 8"

#guard (cswapText.splitOn cswapLd).length == 2

/-- `Kernel.pathConds` of each path of a text at the scalars `[1, 2]`, and whether
`Kernel.footOf` gives a footprint. -/
def cswapConds (t : String) : Option (List Bool × Bool) :=
  (MojoProofTest.FootGuard.textPaths t).map fun (P, fn, ps) =>
    (ps.map fun p => Kernel.pathConds P fn (p.length + 1) [1, 2] [] p,
      (Kernel.footOf P fn ps).isSome)

-- The control, accepted; the compare on a word loaded after a store of its block
-- (`SNode.loadAfter`): with the cell at `i` written with `%24`, the cell's loaded word, before the
-- partner's load, accepted too (`Kernel.loadW` reads a load after stores of loaded words,
-- `Kernel.storesLoaded`); the mutant, the cell written with the constant 7 there, refused at
-- `Kernel.pathConds` on the paths through the compare (a constant is no loaded word).
#guard cswapConds cswapText == some ([true, true, true, true], true)
#guard cswapConds (cswapText.replace cswapLd
    ("store i64 %24, ptr %23, align 8\n  " ++ cswapLd)) ==
  some ([true, true, true, true], true)
#guard cswapConds (cswapText.replace cswapLd
    ("store i64 7, ptr %23, align 8\n  " ++ cswapLd)) ==
  some ([true, false, false, true], false)

end MojoProofTest.FootXor
