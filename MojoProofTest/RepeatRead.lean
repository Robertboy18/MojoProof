import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.QrscfFoot
import MojoProofTest.FootGuard
import MojoProofTest.FootProd

/-!
# The remainder, condition and divisor reads at repeat_interleave

`Kernel.sremBnd`, `Kernel.idxCond` (MojoProof/Kernels/FootRead.lean) and `Kernel.binOkAt`
(MojoProof/Kernels/Foot.lean) evaluated at repeat_interleave (float32, 256 threads a block; the
sweep's file of 038f86d8, `riText`, MojoProofTest/FootProd.lean), along its path through block `%36`
(`textPaths`, MojoProofTest/FootGuard.lean), at the path's fuel, under the guard the entry's branch
takes to `%36` (`Kernel.taken`), with `Kernel.idxUb` at depth 63 for the operands' bounds. Block
`%36`'s instructions `%37` to `%79` are its nodes 0 to 42 in order, so `%n` is node `n - 37`
(`riNode`). The kernel's thread `i` (`%28`, 64 bits) checks `icmp sge i64 i, %5 * %4 * %6` and, when
it is false:

* `%39 = i - sdiv(i, %22) * %6`, `%22 = select (%6 == 0), 1, %6`: the signed remainder rule
  bounds it by `%6 - 1`, or by the global index's bound when `%6` is 0 (`riSrem`);
* `%54 = %51 - sdiv(%51, %16) * %4`, `%16 = select (%4 == 0), 1, %4`: by `%4 - 1`, or by
  `%51`'s bound when `%4` is 0;
* `%41 = and (xor (%6 < 0), (i < 0)), (%39 != 0)` and `%58 = and (xor (%4 < 0), (%51 < 0)),
  (%54 != 0)`: the condition rule reads both as false, first under `%6` (resp. `%4`) below the
  sign bit (`riCond`); `Kernel.condAtom` reads `%41` as a defined `i1` word (`riAtom`), so
  `Kernel.total` reads the `select` `%42` on it (`riTotal`); not `%58`, whose `%54` is of the
  division `%52`.

The divisions `%37 = sdiv i, %22`, `%52 = sdiv %51, %16` and `%62 = sdiv i, %19`
(`%19 = select (%17 == 0), 1, %17`) are defined by `Kernel.binOkAt` (`riDiv`): the divisor is a
`select` giving 1 when the word it divides by otherwise is 0 (`Kernel.divSel`), and
`Kernel.sAbs` bounds the dividend's magnitude below `2 ^ 63` (`riAbs`): the global index, and so
`%37`, by `2 ^ 42`, and `%51 = select (%6 == 0), 0, %50` with `%50 = %37 + ashr (xor i, %22), 63` by
`2 ^ 42 + 1`.

`Kernel.effAt` reads the store to `%29` (under the product guard, `Kernel.prodExt`) and the load
`%71` of the offset map at `%61` as accesses, at the extents the test's launch needs (and at the
rank-2 call's sizes, whose launch runs another specialization), and refuses the input's load
`%79`, whose index adds the map's loaded entry (`riAccs`). `Kernel.idxUbMaps` bounds that index
when the map's entries are below in_axis (`%3`, `Kernel.mapBnd`); `Kernel.idxUb`, at no map, does
not (`riMapCnt`). At that map too `Kernel.effAt` refuses `%79`: `Kernel.accOf` asks its index to
be a defined word read with no load (`Kernel.wordW`, `riIdxW`), and it adds the map's loaded
entry. `Kernel.Foot.pre?` decides the map's entries below in_axis at the test's memory, the map
`[0, 0, 2, 2, 2]`, and refuses a cell 3, at a footprint built by hand (`riPre`).

`divFam` (tests/foot/div_sel.nvptx.ll, written by hand): thread `i` with `i < %1` stores
`udiv(%1, d) + sdiv(i, d)` at `d = select (%1 == 0), 1, %1` to the destination's cell `i`;
`mojo_foot` proves it. The same kernel with the `select`'s arm 2 is accepted (no division by 2
is undefined); refused (`Kernel.footOf` gives `none`): the arm 0, `icmp ne` for `icmp eq`, and
the `select`'s other arm a second load of the cell the comparison loads (two loads, not one
operand); the `select` of the one load is accepted (`loadSel`). `remRead`, the kernel with a
second buffer read at the bounded index `i % d` (`urem`): accepted at `%1` `noundef`, a word at
the read (`Kernel.defArgs`); refused without the attribute, where `%1` may be `undef` or `poison`
at the launch. `divFam` sets `mojo_kernel.share`, so that its exit block is vector_addition's
(`Kernels.vadd.b3`, by MojoProof.Kernels.Vadd), not a definition of the same value again.

`absFam` (tests/foot/sdiv_abs.nvptx.ll, written by hand): thread `i` with `i < %2` stores `s / d`
to the destination's cell `i`, at `s = select (%2 == 0), 0, i / e + ashr(xor(i, e), 63))` for
`e = select (%2 == 0), 1, %2`, `%51`'s shape, and `d = select (c == 0), 1, c` for `c` the
destination's cell `i`, which may be -1; `Kernel.sAbs` bounds `s` by `2 ^ 42 + 1`, and `mojo_foot`
proves the kernel. With the dividend `ashr x, 1` of the source's cell `i` (at most `2 ^ 62`) it is
accepted; refused: the dividend `ashr x, 0`, `x` itself, bounded by `2 ^ 63`, which divides the
smallest word by -1, undefined, for thread 0 of a launch with `%2 = 1`, the destination's cell 0
holding -1 and the source's the smallest word (`absShift`). The module imports
MojoProof/Kernels/QrscfFoot.lean so that `sdivAbs`'s exit block, the same term as the exit block
of that module's program (`Kernels.qrscfNk`, its block 3), is named, not defined again.
-/

namespace MojoProofTest.RepeatRead

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.FootGuard
open MojoProofTest.FootProd (riText)

/-- The program and function of text `t`, the fuel of its path through block `%36`, the
summaries of that path (block `%36`'s first) and the guards the entry's branch takes to it. -/
def riAtIn (t : String) :
    Option (Program × Func × Nat × List Summary × List (List Summary × SVal × Bool)) := do
  let (P, fn, ps) ← textPaths t
  let p ← ps.find? fun p => p.any (·.1 == 36)
  match p with
  | (_, _, S₀) :: (l, _, S) :: _ =>
    some (P, fn, p.length + 1, [S, S₀],
      ((Kernel.taken S₀.exit (some l)).map fun c => ([S₀], c)).toList)
  | _ => none

/-- `riAtIn` at repeat_interleave. -/
def riAt : Option (Program × Func × Nat × List Summary × List (List Summary × SVal × Bool)) :=
  riAtIn riText

/-- The node of instruction `%n` of block `%36` (node `n - 37`), with the summaries it is in. -/
def riNode (n : Nat) : Option (List Summary × SNode) := do
  let (_, _, fuel, ctx, _) ← riAt
  Kernel.nodeOf fuel ctx (.node (n - 37))

/-- `Kernel.sremBnd`'s bound of the `sub` `%n` of block `%36`. -/
def riSrem (n : Nat) : Option Kernel.IdxBnd := do
  let (P, fn, fuel, _, gs) ← riAt
  let (c, .bin .sub _ _ a b) ← riNode n | none
  Kernel.sremBnd fuel (Kernel.idxUb P fn fuel gs 63) c a b

/-- `Kernel.idxCond`'s reading of the condition `%n` of block `%36` as false. -/
def riCond (n : Nat) : Option (List (Kernel.Extent × Nat)) := do
  let (P, fn, fuel, ctx, gs) ← riAt
  Kernel.idxCond fuel (Kernel.idxUb P fn fuel gs 63) fuel ctx (.node (n - 37))

/-- `Kernel.binOkAt` at the binary operation `%n` of block `%36`. -/
def riDiv (n : Nat) : Option Bool := do
  let (P, fn, fuel, _, _) ← riAt
  let (c, .bin op _ w a b) ← riNode n | none
  some (Kernel.binOkAt P fn fuel c op w a b)

/-- `Kernel.sAbs`'s bound, in 64 bits and 8 steps, of the operand `%n` of block `%36`. -/
def riAbs (n : Nat) : Option Nat := do
  let (P, fn, fuel, ctx, _) ← riAt
  Kernel.sAbs P fn fuel 64 8 ctx (.node (n - 37))

/-- The global index's bound under the entry's check, `%5 * %4 * %6 - 1`. -/
def riGidx : Kernel.Extent := .sub (.mul (.mul (.word 5) (.word 4)) (.word 6)) (.const 1)

#guard (riSrem 39).map (·.hi) ==
  some (.ite0 (.word 6) riGidx (.sub (.word 6) (.const 1)))
#guard (riSrem 54).map (·.hi) ==
  some (.ite0 (.word 4)
    (.ite0 (.word 6) (.const 0) (.add (.div riGidx (.ite0 (.word 6) (.const 1) (.word 6)))
      (.const 0)))
    (.sub (.word 4) (.const 1)))
#guard (riCond 41).map (·.head?) == some (some (.word 6, 63))
#guard (riCond 58).map (·.head?) == some (some (.word 4, 63))
#guard [37, 52, 62].map riDiv == [some true, some true, some true]
#guard [37, 50, 51].map riAbs == [some (2 ^ 42), some (2 ^ 42 + 1), some (2 ^ 42 + 1)]

/-- `Kernel.condAtom` at the operand `%n` of block `%36` of text `t`, for the scalars `%3` to
`%6`. -/
def riAtom (t : String) (n : Nat) : Option Bool := do
  let (P, fn, fuel, ctx, _) ← riAtIn t
  some (Kernel.condAtom P fn fuel [3, 4, 5, 6] ctx (.node (n - 37)))

/-- `Kernel.total` at the node `%n` of block `%36`, for the scalars `%3` to `%6`. -/
def riTotal (n : Nat) : Option Bool := do
  let (P, fn, fuel, ctx, _) ← riAt
  some (Kernel.total P fn fuel [3, 4, 5, 6] ctx (.node (n - 37)))

-- `%41 = and i1 %31, %40` is a defined condition, so the `select` `%42` on it is defined;
-- `%58 = and i1 %56, %57` is not read (`%57` compares `%54`, of `%52`), nor `%59`; `%41` as
-- `or disjoint i1` (`poison` when both are 1) is not read.
#guard [41, 58].map (riAtom riText) == [some true, some false]
#guard [42, 59].map riTotal == [some true, some false]
#guard riAtom (riText.replace "%41 = and i1 %31, %40" "%41 = or disjoint i1 %31, %40") 41 ==
  some false

/-- The buffer parameter and extent of each effect of block `%36` that `Kernel.effAt` reads as an
access at the maps `maps` (no map by default; `none` for one it refuses), in order: the load `%71`
of the offset map, the load `%79` of the input, the store to `%29`. -/
def riAccs (maps : List (Nat × Kernel.Extent) := []) :
    Option (List (Option (Nat × Kernel.Extent))) := do
  let (P, fn, fuel, ctx, gs) ← riAt
  let S ← ctx.head?
  some (S.effs.map fun x => match Kernel.effAt P fn fuel maps ctx gs x with
    | some (some (e, _)) => some (e.param, e.extent)
    | _ => none)

/-- The arguments of the launch at `outer`, `in_axis`, `out_axis` and `inner` (`%5`, `%3`, `%4`
and `%6`), the buffers' arguments `poison` (an extent reads only words). -/
def riArgs (outer inAxis outAxis inner : Nat) : List Val :=
  [.poison, .poison, .poison, .bits 64 inAxis, .bits 64 outAxis, .bits 64 outer, .bits 64 inner]

-- The store to `%29` under the product guard `%5 * %4 * %6` (`Kernel.guardCnt`'s product
-- fallback, `Kernel.prodExt`) and the offset map's read at `%61`, the remainder by `%4`, are
-- accesses; the input's read at `%77`, which adds the map's entry `sext %71`, is not (no bound on a
-- loaded value). At outer 1, in_axis 3, out_axis 5, inner 1 and at outer 2, in_axis 2,
-- out_axis 3, inner 1: the map's 5 and 3 entries of 4 bytes, the output's 5 and 6 floats.
#guard (riAccs.map fun l => l.map fun o => o.map (·.1)) == some [some 2, none, some 1]
#guard (riAccs.map fun l => l.map fun o => o.map fun (_, e) =>
  (e.eval (riArgs 1 3 5 1), e.eval (riArgs 2 2 3 1))) == some [some (20, 12), none, some (20, 24)]

/-- The input's extent in bytes that its load `%79` needs: `Kernel.idxCnt` of
`Kernel.idxUbMaps`'s bound on the index `%77` at depth 64, at the maps `maps` (each a buffer
parameter and an extent its loaded entries are below), times 4 bytes a float. An extent, not the
bytes `%79` reads: `%79` is one 4-byte `load float` (line 83 of `riText`). -/
def riMapCnt (maps : List (Nat × Kernel.Extent)) (t : String := riText) :
    Option Kernel.Extent := do
  let (P, fn, fuel, ctx, gs) ← riAtIn t
  let (c, .gep _ _ _ idx) ← Kernel.nodeOf fuel ctx (.node (78 - 37)) | none
  let B ← Kernel.idxUbMaps P fn fuel maps gs 64 c idx
  some (.mul (Kernel.idxCnt B) (.const 4))

-- At no map (`Kernel.idxUb`) the index `%77` has no bound. With the map's entries below `in_axis`
-- (buffer 2 below `%3`), `Kernel.mapBnd` bounds the load `%71` by `%3 - 1`, and the input's
-- extent that `%79` needs is 12 and 16 bytes at the two sizes above (3 and 4 floats).
#guard (riMapCnt []).isNone
#guard (riMapCnt [(2, .word 3)]).map (fun e => (e.eval (riArgs 1 3 5 1), e.eval (riArgs 2 2 3 1)))
  == some (12, 16)

/-- The widths `Kernel.wordW` (no load read) and `Kernel.wordWith` with loads read give the index of
the input's read `%79` (the operand of `%78`), at the `noundef` integer parameters
(`Kernel.defArgs`), the reading `Kernel.accOf` asks of a read at a bounded index. -/
def riIdxW : Option (Option Nat × Option Nat) := do
  let (P, fn, fuel, ctx, _) ← riAt
  let (c, .gep _ _ _ idx) ← Kernel.nodeOf fuel ctx (.node (78 - 37)) | none
  some (Kernel.wordW P fn fuel (Kernel.defArgs fn) 64 c idx,
    Kernel.wordWith P fn fuel (Kernel.defArgs fn) true 64 c idx)

-- At the map too the input's read `%79` is refused, though `Kernel.idxUbMaps` bounds its index:
-- `Kernel.accOf` asks the index to be a defined word read with no load (`Kernel.wordW`), and it
-- adds the map's loaded entry `%72 = sext i32 %71`; with loads read it is a word of 64 bits. So
-- `Kernel.footOf` gives repeat_interleave's emit kernel no footprint at any of its maps.
#guard (riAccs [(2, .word 3)]).map (fun l => l.map fun o => o.map (·.1)) ==
  some [some 2, none, some 1]
#guard riIdxW == some (none, some 64)

/-- `riText` with the map's load `%71` an `i64`, its `sext` an `add` of 0. -/
def riText64 : String :=
  (riText.replace "%71 = load i32" "%71 = load i64").replace "%72 = sext i32 %71 to i64"
    "%72 = add i64 %71, 0"

-- The map rule bounds only a load of an `i32`, the width of a map's entries: at `riText64` the
-- load `%71` is a node of the path and `%77` has no bound at the same map.
#guard ((riAtIn riText64).bind fun (_, _, fuel, ctx, _) =>
  Kernel.nodeOf fuel ctx (.node (71 - 37))).any fun
    | (_, .load ..) => true
    | _ => false
#guard (riMapCnt [(2, .word 3)] riText64).isNone

/-- The arguments of the test's launch (MojoProofTest/RepeatEmit.lean's) at in_axis `inAxis`:
the input, the output and the map in blocks 1, 2 and 3, out_axis 5, outer 1 and inner 1. -/
def riCall (inAxis : Nat) : List Val :=
  [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
    .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
    .agg [Witness.ptr 3, .agg [.agg [Witness.int 64 5], .agg [.agg []]]],
    Witness.int 64 inAxis, Witness.int 64 5, Witness.int 64 1, Witness.int 64 1]

/-- `Kernel.Foot.pre?` and its first failing conjunct (`preWhy`) at the test's launch's arguments
(`riCall`) and memory (`Witness.mem`: the input's three floats, the output's five cells and the
map's cells `map`), of the footprint with no buffer and no scalar whose one map is buffer 2 below
in_axis (`%3`). A footprint built by hand: its map is the parameter of none of its buffers, so it
meets neither `Kernel.Foot.load_maps`' premise `hro` nor, by `Kernel.footOf_maps_ro`, its `hF` at
any paths. It is here because it is the one test of `Kernel.Foot.pre?`'s map conjunct
(`Kernel.mapsOk`) and of `preWhy`'s line for it: no footprint `Kernel.footOf` gives in the tests
has a map (this kernel gets none at its map: `riAccs` at the map, above). -/
def riPre (inAxis : Nat) (map : List Nat) : Option (Bool × Option String) := do
  let (P, fn, _) ← riAt
  let F : Kernel.Foot :=
    { bufs := [], scalars := [], launch := fun _ => true, maps := [(2, .word 3)] }
  let m := Witness.mem P.layout
    [(4, [1092616192, 1101004800, 1106247680]), (4, List.replicate 5 0), (4, map)]
  some (F.pre? fn P.layout (riCall inAxis) m, preWhy F fn P.layout (riCall inAxis) m)

-- The map's test (`Kernel.mapsOk`, the field `maps`): at the test's map `[0, 0, 2, 2, 2]` and
-- in_axis 3 it passes; with a cell 3 at in_axis 3, or at in_axis 2, it fails, and `preWhy` names
-- the map.
#guard riPre 3 [0, 0, 2, 2, 2] == some (true, none)
#guard [riPre 3 [0, 0, 3, 2, 2], riPre 2 [0, 0, 2, 2, 2]].all fun
  | some (false, some w) => w.startsWith "the map of parameter a2"
  | _ => false

/-- tests/foot/div_sel.nvptx.ll. -/
def divText : String := include_str "../tests/foot/div_sel.nvptx.ll"

set_option mojo_import.root "tests/foot" in
mojo_import "div_sel.nvptx.ll" as divSel

set_option mojo_kernel.share true in
mojo_foot divFam := divSel.prog divSel.fn_0

-- `Kernel.footOf` accepts `div_sel`: the destination (parameter 0) written, the count `%1`.
#guard divFam.foot.bufs.map (fun e => (e.param, e.reads, e.writes)) == [(0, false, true)]
#guard divFam.foot.scalars.map (·.param) == [1]

/-- Whether `Kernel.footOf` accepts the text at its paths. -/
def accepts (text : String) : Bool :=
  (textPaths text).any fun (P, fn, ps) => (Kernel.footOf P fn ps).isSome

/-- div_sel's divisor `select`. -/
def divSelect : String := "%16 = select i1 %15, i64 1, i64 %1"

#guard accepts divText
#guard accepts (divText.replace divSelect "%16 = select i1 %15, i64 2, i64 %1")
#guard !accepts (divText.replace divSelect "%16 = select i1 %15, i64 0, i64 %1")
#guard !accepts (divText.replace "%15 = icmp eq i64 %1, 0" "%15 = icmp ne i64 %1, 0")

/-- div_sel with its divisor `select (%w == 0), 1, x` of a load `%w` of the destination's cell
`i`, at `x` the text `x`. -/
def loadSel (x : String) : String :=
  divText.replace "%15 = icmp eq i64 %1, 0\n  %16 = select i1 %15, i64 1, i64 %1"
    ("%v = getelementptr inbounds i64, ptr %4, i64 %12\n  %w = load i64, ptr %v, align 8\n  " ++
      "%x = load i64, ptr %v, align 8\n  %15 = icmp eq i64 %w, 0\n  " ++
      "%16 = select i1 %15, i64 1, i64 " ++ x)

#guard accepts (loadSel "%w")
#guard !accepts (loadSel "%x")

/-- div_sel with a second buffer `%src` read at `i % d`, the value stored at the destination's
cell `i` its cell's, at the attributes `a` of the parameter `%1`. -/
def remRead (a : String) : String :=
  ((divText.replace "i64 noundef %1) #0 {"
      ("i64 " ++ a ++ "%1, ptr noundef nonnull readonly byval({ ptr, { { i64 }, { {} } } }) " ++
        "%src) #0 {")).replace "%4 = extractvalue { ptr, { { i64 }, { {} } } } %3, 0\n"
      ("%4 = extractvalue { ptr, { { i64 }, { {} } } } %3, 0\n" ++
        "  %s0 = load { ptr, { { i64 }, { {} } } }, ptr %src, align 8\n" ++
        "  %s1 = extractvalue { ptr, { { i64 }, { {} } } } %s0, 0\n")).replace
    "%19 = add i64 %17, %18"
    ("%r = urem i64 %12, %16\n  %sp = getelementptr inbounds i64, ptr %s1, i64 %r\n" ++
      "  %sv = load i64, ptr %sp, align 8\n  %19 = add i64 %17, %sv")

#guard (textPaths (remRead "noundef ")).map (fun (_, fn, _) => Kernel.defArgs fn) == some [1]
#guard accepts (remRead "noundef ")
#guard !accepts (remRead "")

/-- tests/foot/sdiv_abs.nvptx.ll. -/
def absText : String := include_str "../tests/foot/sdiv_abs.nvptx.ll"

set_option mojo_import.root "tests/foot" in
mojo_import "sdiv_abs.nvptx.ll" as sdivAbs

set_option mojo_kernel.share true in
mojo_foot absFam := sdivAbs.prog sdivAbs.fn_0

-- The destination (parameter 0) read and written, the source (parameter 1) read, the count `%2`.
#guard absFam.foot.bufs.map (fun e => (e.param, e.reads, e.writes)) ==
  [(0, true, true), (1, true, false)]
#guard absFam.foot.scalars.map (·.param) == [2]

/-- sdiv_abs with the dividend of its last division `ashr x, k`, `x` the source's cell `i`. -/
def absShift (k : Nat) : String :=
  absText.replace "%31 = sdiv i64 %24, %28"
    ("%x = ashr i64 %30, " ++ toString k ++ "\n  %31 = sdiv i64 %x, %28")

#guard accepts absText
#guard accepts (absShift 1)
#guard !accepts (absShift 0)

end MojoProofTest.RepeatRead
