import MojoProof.Kernels.FootSum
import MojoProofTest.TritonFoot

/-!
# Triton's vector add with `other`: its footprint and its spec at three formats

Triton's add_other_kernel (tests/triton/gen.py), at tests/triton/vadd_other_f32.ll,
vadd_other_f16.ll and vadd_other_bf16.ll (`other32`, `other16` and `otherBf16`,
MojoProofTest/Triton.lean), loads `y` with `other=0` and `x` with `other=y` and stores `y + x`
where the offset is below `n`. The expansion of the first load's predicated inline assembly ends
in block 24, whose `phi` `%15` block 6's edge sets to the constant 0. Read on their edges
(`Kernel.edges`), the eight paths of each file give a footprint (`Kernel.footOf`): on the four
through block 6's edge, block 24's obligation `Cond.ok (.reg 15)` is that constant, which
`Kernel.oblOk` reads by `Kernel.wordR` (no other of its readers reads it). With the constant
replaced by `undef` or `poison` in the kernel (`constPhi`), the block checker gives block 6 a
summary whose edge entry for `%15` is that constant's node (`SState.phiOp`), so the kernel has its
paths; with block 6's entry for `%15` that constant's node (`constAt15`), `Kernel.wordR` reads no
word and `Kernel.oblOk` refuses the `bitcast` of `%15` (`reads15`).

Each file's footprint family by `mojo_foot`, on the paths' edges as `vadd128_foot`
(MojoProofTest/TritonFoot.lean): `other32_foot`, `other16_foot` and `otherBf16_foot`,
`Kernel.Safe` at every launch of the footprint's launch test, every arguments and memory of its
caller's side and every admission, with the witness at the count 0 (`.wit`), the tests at the
counts 4 and 128 (`other_foot_at4`, `other_foot_at128`) and the add's caller's sides at the count
4 (`other32_pre4`, `other16_pre4`, `otherBf16_pre4`, at the memory `otherMem`), each caller's side
by `mojo_pre`.

The spec at each file, by the vector add's route. Each file adds with one `fadd` at its own format
(`fadd float`, `fadd half`, `fadd bfloat` of the loads' `bitcast`s, no `fpext` or `fptrunc`). The
store's bytes are `Elem.map2` of `Model.add` at `y` and `x`, the IR's order (`fadd %16, %19`, the
floats of `%1`'s and `%0`'s elements): each of the eight paths of each file's `mojo_safe` paths is a
`Ret` to `Elem` after one more thread or one the run parts from (one `mojo_add_parts` command each,
MojoProof/Kernels/FootSum.lean; at `x, y` the command is refused, naming the store's order, a
`#guard_msgs`), which `Kernel.rets_of_bufs` makes `Kernel.Rets`. The kernel
theorems `other32_add`, `other16_add` and `otherBf16_add`, against TorchLean's `x + y` at the file's
format, are `Kernel.Foot.sound_add` at the file, with `vadd128_add`'s premises: the launch test with
at least `N` threads, the caller's side, the inputs as floats and no NaN in `x + y`. Their launches
are one row of blocks of 128 with at most `2 ^ 31 - 128` threads (`other32_shape`), one at each such
count (`other32_launch`, `other16_launch`, `otherBf16_launch`); every premise holds at the count 4
(`other32_add4`, `other_add4`) and at 128 (`other_add128`). No path or split is chosen by hand.
-/

namespace MojoProofTest.TritonOther

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Triton MojoProofTest.TritonFoot

/-- The paths of kernel `fn` of program `P` as `mojo_safe` and `mojo_foot` derive them (the block
checker's summaries `summarizeAt`, the paths from block 0 over their exits `kernelLoops`), each
read on its edges (`Kernel.edges`); `none` when a block has no summary or there are no such
paths. -/
def edgePaths (P : Program) (fn : Func) : Option (List (List (Nat × List Cond × Summary))) := do
  let sums ← fn.blocks.mapM fun b =>
    summarizeAt false P fn b.label (phiCount fn b.label) (fun σ tm => σ.exitAt fn b.label tm)
  let (ps, _, _) ← (kernelLoops fn (sums.map Summary.exit) []).toOption
  let tup (i : Nat) : Nat × List Cond × Summary :=
    ((fn.blocks.getD i default).label, (sums.getD i default).obls, sums.getD i default)
  return ps.map fun p => Kernel.edges fn (p.map tup)

/-- The three files' programs and kernels. -/
def others : List (Program × Func) :=
  [(other32.prog, other32.fn_0), (other16.prog, other16.fn_0), (otherBf16.prog, otherBf16.fn_0)]

-- Each file's eight paths, read on their edges, give a footprint: the buffers `%1` and `%0` read
-- and `%2` written, aligned to the element's bytes in the global space, and the count `%3`, a
-- 32-bit word below 2^31.
#guard others.all fun (P, fn) => ((edgePaths P fn).bind fun es =>
    (Kernel.footOf P fn es).map fun F =>
      (es.length, F.bufs.map fun e => (e.param, e.reads, e.writes, e.space),
        F.scalars.map fun c => (c.param, c.width, c.bound), F.maps)) ==
  some (8, [(1, true, false, 1), (0, true, false, 1), (2, false, true, 1)], [(3, 32, 2 ^ 31)], [])
#guard others.map (fun (P, fn) => ((edgePaths P fn).bind (Kernel.footOf P fn)).map
    (·.bufs.map (·.align))) == [some [4, 4, 4], some [2, 2, 2], some [2, 2, 2]]

/-- The obligations `Cond.ok x` of path `p` of kernel `fn` of program `P` that, at footprint
`F`'s scalars, words and buffers, `Kernel.oblOk` accepts by `Kernel.wordR` alone (not an integer
constant or `null`, no word `Kernel.wordWith` reads, not `Kernel.total`, not `Kernel.gepOk`),
each with its block's label. -/
def byWordR (P : Program) (fn : Func) (F : Kernel.Foot) (p : List (Nat × List Cond × Summary)) :
    List (Nat × Cond) :=
  let sc := F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn
  let bs := F.bufs.map (·.param)
  (List.range p.length).flatMap fun j => match p[j]? with
    | none => []
    | some (l, ds, S) =>
      let ctx := S :: ((p.take j).map (·.2.2)).reverse
      let only : Cond → Bool := fun
        | .ok x => !(x matches .int _ _) && !(x matches .null) &&
            (Kernel.wordWith P fn (p.length + 1) sc true 64 ctx x).isNone &&
            !Kernel.total P fn (p.length + 1) sc ctx x &&
            !Kernel.gepOk P fn (p.length + 1) sc bs ctx x &&
            (Kernel.wordR P fn (p.length + 1) sc 64 ctx x).isSome
        | _ => false
      ((S.obls ++ ds).filter only).map (l, ·)

-- `Kernel.wordR` alone reads block 24's `Cond.ok (.reg 15)` (twice in its list) on the four paths
-- through block 6's edge to block 24, and no other obligation.
#guard others.all fun (P, fn) => ((edgePaths P fn).bind fun es =>
    (Kernel.footOf P fn es).map fun F => es.map fun p =>
      (p.take 2 |>.map (·.1), byWordR P fn F p)) ==
  some (List.replicate 4 ([6, 23], ([] : List (Nat × Cond))) ++
    List.replicate 4 ([6, 24], [(24, Cond.ok (.reg 15)), (24, Cond.ok (.reg 15))]))

/-- Kernel `fn` with each `phi`'s incoming constant `0` replaced by the constant `c`. -/
def constPhi (c : Value) (fn : Func) : Func :=
  { fn with blocks := fn.blocks.map fun b => { b with stmts := b.stmts.map fun st =>
      match st.inst with
      | .phi t inc =>
        { st with inst := .phi t (inc.map fun (v, l) => (if v == .int 0 then c else v, l)) }
      | _ => st } }

-- At `undef`: each `phi`'s incoming constant `0` replaced by `undef`.
example (fn : Func) : constPhi .undef fn = { fn with blocks := fn.blocks.map fun b =>
    { b with stmts := b.stmts.map fun st =>
      match st.inst with
      | .phi t inc =>
        { st with inst := .phi t (inc.map fun (v, l) => (if v == .int 0 then .undef else v, l)) }
      | _ => st } } := rfl

-- With the constant `undef` or `poison`, the mutant kernel differs from the file's, and the block
-- checker gives every block a summary (block 6's edge entry for `%15` is the `phi` operand's node
-- `SNode.constAt 24 0 0`, which the start state holds, `edgeConsts`, `SState.phiOp`), so the
-- kernel has its paths.
#guard others.all fun (P, fn) => [Value.undef, .poison].all fun c =>
  let g := constPhi c fn
  g != fn && (edgePaths P g).isSome && g.blocks.toList.all fun b => (summarizeAt false P g
    b.label (phiCount g b.label) (fun σ tm => σ.exitAt g b.label tm)).isSome

/-- Block 24's context on the f32 file's fifth path read on its edges (blocks 6, 24, 26, 27, 29,
30): its summary, then block 6's on its edge, which sets the `phi` `%15` to the constant `0`
(`Summary.edge`). -/
def ctx24 : List Summary :=
  match (edgePaths other32.prog other32.fn_0).bind (·[4]?) with
  | some (b6 :: b24 :: _) => [b24.2.2, b6.2.2]
  | _ => []

/-- Context `ctx` with its second block's entry for `%15` (block 6's, in `ctx24`) a node appended
to that block's table, `SNode.constAt 24 0 0`: the constant that is operand 0 of block 24's
statement 0, the `phi`'s value from block 6. Written by hand on the file's summaries, whose
block 6 has the constant `0` there; at the mutants the block checker puts the node at the head of
block 6's table (`edgeConsts`). -/
def constAt15 : List Summary → List Summary
  | S :: E :: pre =>
    let E' : Summary := { E with
      nodes := E.nodes ++ [.constAt 24 0 0]
      regs := E.regs.map fun (r, v) => (r, if r == 15 then .node E.nodes.length else v) }
    S :: E' :: pre
  | ctx => ctx

/-- What the f32 footprint's readers give of `%15` in the context `ctx` of block 24 of kernel
`fn`, at the fifth path's fuel and the footprint's scalars and buffers: the operand
`Kernel.resolve` gives, the node `Kernel.nodeOf` reads, the width `Kernel.wordR` reads, whether
`Kernel.total` accepts `%15`, and the obligations of block 24 that `Kernel.oblOk` refuses. -/
def reads15 (fn : Func) (ctx : List Summary) :
    Option (Option SVal) × Option SNode × Option Nat × Bool × List Cond :=
  let (P, fuel, sc, bs) := (other32.prog, 7, [3], [1, 0, 2])
  ((Kernel.resolve fuel ctx (.reg 15)).map (fun | .inr (_, v) => some v | .inl _ => none),
    (Kernel.nodeOf fuel ctx (.reg 15)).map (·.2), Kernel.wordR P fn fuel sc 64 ctx (.reg 15),
    Kernel.total P fn fuel sc ctx (.reg 15),
    (ctx.head?.map fun S =>
      S.obls.filter fun d => !Kernel.oblOk P fn fuel sc bs ctx S.effs d).getD [])

-- `Kernel.wordR` reads `%15` as the 32-bit constant 0 block 6's edge sets, and `Kernel.oblOk`
-- accepts every obligation of block 24 (`Cond.ok (.reg 15)` by `Kernel.wordR`). With block 6's
-- entry for `%15` the `phi`'s operand as a node and that operand `undef` or `poison`
-- (`constPhi`), `Kernel.resolve` gives that node and `Kernel.wordR` reads no word: `Cond.ok
-- (.reg 15)` passes by `Kernel.total` alone (the constant evaluates, all that `Cond.ok` asks), and
-- `Kernel.oblOk` refuses `Cond.ok (.node 0)`, the `bitcast` of `%15` to `float`, whose operand is
-- then no word.
#guard reads15 other32.fn_0 ctx24 == (some (some (.int 32 0)), none, some 32, false, [])
#guard [Value.undef, .poison].all fun c => ((constPhi c other32.fn_0).stmtAt 24 0).map (·.inst) ==
    some (.phi (.int 32) [(c, 6), (.loc 25, 23)]) &&
  reads15 (constPhi c other32.fn_0) (constAt15 ctx24) ==
    (some (some (.node 8)), some (.constAt 24 0 0), none, true, [.ok (.node 0)])

/-! The family of each file's footprint: `Kernel.Safe` at every launch of its launch test, every
arguments and memory of its caller's side and every admission (`mojo_foot`, which reads the paths
on their edges, as for `vadd128_foot`, MojoProofTest/TritonFoot.lean), with its witness at the
count 0 (`.wit`) and its test at the count 4. -/

-- The spec-free safety theorem of the add with `other` at binary32, whose paths `mojo_part`
-- reads below; `other32_foot` shares its paths.
set_option mojo_kernel.share true in
mojo_safe other32_safe := other32.prog other32.fn_0

set_option mojo_kernel.share true in
mojo_foot other32_foot := other32.prog other32.fn_0

-- The spec-free safety theorems of the adds at binary16 and bfloat16, whose paths
-- `mojo_add_parts` reads below; `other16_foot` and `otherBf16_foot` share them.
set_option mojo_kernel.share true in
mojo_safe other16_safe := other16.prog other16.fn_0

set_option mojo_kernel.share true in
mojo_safe otherBf16_safe := otherBf16.prog otherBf16.fn_0

set_option mojo_kernel.share true in
mojo_foot other16_foot := other16.prog other16.fn_0

set_option mojo_kernel.share true in
mojo_foot otherBf16_foot := otherBf16.prog otherBf16.fn_0

/-- **The memory of `vadd128_args`' blocks at elements of `b` bytes** (`Witness.mem` at layout
`l`): `x` the four elements 1 to 4 and `y` the elements 5 to 8, read-only, the output four zero
elements, writable, and one zero byte, read-only, for each scratch pointer. -/
def otherMem (l : Layout) (b : Nat) : Mem :=
  Witness.mem l [(b, [1, 2, 3, 4]), (b, [5, 6, 7, 8]), (b, [0, 0, 0, 0]), (1, [0]), (1, [0])]
    [true, true, false, true, true]
-- At the vector add's layout and 4 bytes an element it is `vadd128_mem_ro`, by definition; both
-- names stay, as `vadd128_foot_at4` and `other_foot_at4` read one each.
example : otherMem vadd128.prog.layout 4 = vadd128_mem_ro := rfl

/-- **The caller's side at the count 4**, of each file's footprint at the arguments
`vadd128_args` (the count 4) and the memory `otherMem` at its element's bytes, by `mojo_pre`. -/
theorem other32_pre4 :
    other32_foot.foot.Pre other32.fn_0 other32.prog.layout vadd128_args
      (otherMem other32.prog.layout 4) := by mojo_pre
/-- **The caller's side at the count 4** of the binary16 file's footprint (`other16_foot`), at
`vadd128_args` and the memory `otherMem` at 2 bytes an element. -/
theorem other16_pre4 :
    other16_foot.foot.Pre other16.fn_0 other16.prog.layout vadd128_args
      (otherMem other16.prog.layout 2) := by mojo_pre
/-- **The caller's side at the count 4** of the bfloat16 file's footprint (`otherBf16_foot`), at
`vadd128_args` and the memory `otherMem` at 2 bytes an element. -/
theorem otherBf16_pre4 :
    otherBf16_foot.foot.Pre otherBf16.fn_0 otherBf16.prog.layout vadd128_args
      (otherMem otherBf16.prog.layout 2) := by mojo_pre

/-- **The families at the count 4**: each file's `mojo_foot` family at one block of 128
threads, the arguments `vadd128_args` and its memory `otherMem`, at every admission: the launch
test by `decide +kernel` and the caller's side by `other32_pre4`, `other16_pre4` and
`otherBf16_pre4`. Tests of the families at one launch, arguments and memory each, not kernel
theorems. -/
theorem other_foot_at4 {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} :
    Kernel.Safe other32.prog other32.fn_0 (launch2 1 1 128 1) vadd128_args
        (otherMem other32.prog.layout 4) adm (fun m => some m.blocks) ∧
      Kernel.Safe other16.prog other16.fn_0 (launch2 1 1 128 1) vadd128_args
        (otherMem other16.prog.layout 2) adm (fun m => some m.blocks) ∧
      Kernel.Safe otherBf16.prog otherBf16.fn_0 (launch2 1 1 128 1) vadd128_args
        (otherMem otherBf16.prog.layout 2) adm (fun m => some m.blocks) :=
  ⟨other32_foot (by decide +kernel) other32_pre4, other16_foot (by decide +kernel) other16_pre4,
    otherBf16_foot (by decide +kernel) otherBf16_pre4⟩

/-- **The premises of the families at the count 128**: each file's footprint's launch test at one
block of 128 threads, by `decide +kernel`, and its caller's side (`Kernel.Foot.Pre`) at the
arguments `vadd128_args128` (the count 128) and the memory `vadd128_mem128` at its element's
bytes, by `mojo_pre`, as `vadd128_wit128`. The premises only: it says nothing of the run. -/
theorem other_wit128 :
    (other32_foot.foot.launch (launch2 1 1 128 1) = true ∧
      other32_foot.foot.Pre other32.fn_0 other32.prog.layout vadd128_args128
        (vadd128_mem128 other32.prog.layout 4)) ∧
    (other16_foot.foot.launch (launch2 1 1 128 1) = true ∧
      other16_foot.foot.Pre other16.fn_0 other16.prog.layout vadd128_args128
        (vadd128_mem128 other16.prog.layout 2)) ∧
    (otherBf16_foot.foot.launch (launch2 1 1 128 1) = true ∧
      otherBf16_foot.foot.Pre otherBf16.fn_0 otherBf16.prog.layout vadd128_args128
        (vadd128_mem128 otherBf16.prog.layout 2)) :=
  ⟨⟨by decide +kernel, by mojo_pre⟩, ⟨by decide +kernel, by mojo_pre⟩,
    ⟨by decide +kernel, by mojo_pre⟩⟩

/-- **The families at the count 128**: each file's `mojo_foot` family at one block of 128
threads, the arguments `vadd128_args128` (the count 128) and the memory `vadd128_mem128` at its
element's bytes, at every admission (`other_wit128`). Tests of the families at one launch,
arguments and memory each, not kernel theorems. -/
theorem other_foot_at128 {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} :
    Kernel.Safe other32.prog other32.fn_0 (launch2 1 1 128 1) vadd128_args128
        (vadd128_mem128 other32.prog.layout 4) adm (fun m => some m.blocks) ∧
      Kernel.Safe other16.prog other16.fn_0 (launch2 1 1 128 1) vadd128_args128
        (vadd128_mem128 other16.prog.layout 2) adm (fun m => some m.blocks) ∧
      Kernel.Safe otherBf16.prog otherBf16.fn_0 (launch2 1 1 128 1) vadd128_args128
        (vadd128_mem128 otherBf16.prog.layout 2) adm (fun m => some m.blocks) :=
  ⟨other32_foot other_wit128.1.1 other_wit128.1.2, other16_foot other_wit128.2.1.1
    other_wit128.2.1.2, otherBf16_foot other_wit128.2.2.1 other_wit128.2.2.2⟩

/-! The spec at vadd_other_f32.ll: its paths' facts by `mojo_part`, `Kernel.Rets`, the launches
and the kernel theorem against TorchLean's `x + y`. -/

section

open FloatLib.Floats.Formats.BinaryInterchange

-- The vectors of `other32_parts`: `x` in `%0`'s block, `y` in `%1`'s.
variable {N : Nat} {x y : TorchLean.Tensor (Model (FloatTy.fmt .float)) [N]}

-- `mojo_part` leaves open the store's bytes, as at `vadd128_parts`, with `y`'s element first.
#guard_msgs (drop info) in
/-- **Each path of the add with `other` returns to `Elem` after one more thread, or the run parts
from it**, at each thread (by `mojo_part`, which splits at `k < xn` and leaves open the store's
bytes; those by `Valuation.into_k`, the thread's index `Launch.oneDim_thread` and `Elem.map2`'s
first case; the command `mojo_add_parts`, MojoProof/Kernels/FootSum.lean): for every valid launch
with one dimension, blocks of 128 threads and at most `2 ^ 31` threads, distinct blocks `xa`, `xb`,
`xo`, count `xn ≤ N` below `2 ^ 31`, vectors `x`, `y` of binary32 floats, thread `k` of the launch,
context of the program with thread `k`'s registers, identity and oracle `ω k`, memories `m₀`, `m`
and frame of the kernel whose `%0` to `%2` point to `xa`, `xb`, `xo` and whose `%3` is `xn`, on
which `xa`, `xb` are read-only and `xo` a writable buffer of `xn` words, 4-aligned, each with its
address plus `xn * 4` at most `2 ^ 64`, and `xa`, `xb` hold `x`, `y` as the words of their floats,
and `m` of `Elem` after `k` threads from `m₀` for the bytes `Elem.map2` of `Model.add` at `y` and
`x` (the store's `y + x`) and block 27's oracle number: each path of `other32_safe.paths` is a `Ret`
to `Elem` after `k + 1` threads or one the run parts from (`Kernel.Parts`), the premise of
`Kernel.rets_of_bufs` at one thread. -/
mojo_add_parts other32_parts := other32_safe.paths, other32.prog, other32.fn_0, .float, 32, 4,
  Nat.pair 18 0, 128, 7, y, x

-- At `x, y`, not the store's order, the command is refused before its theorem (no declaration),
-- naming the store's block and order (`Kernel.addOrderMsg`).
/--
error: mojo_add_parts: the store at block 29 stores y + x (the fadd of the elements loaded from
%1 and %0), not x + y
-/
#guard_msgs (whitespace := lax) in
mojo_add_parts other32_xy := other32_safe.paths, other32.prog, other32.fn_0, .float, 32, 4,
  Nat.pair 18 0, 128, 7, x, y

-- The same at binary16 and bfloat16: words of 16 bits, elements of 2 bytes, `fadd half` and
-- `fadd bfloat` at block 27's oracle number.
#guard_msgs (drop info) in
/-- **Each path of the add with `other` at binary16 returns to `Elem` after one more thread, or
the run parts from it**: `other32_parts`' statement (`mojo_add_parts`) at `other16_safe.paths`,
binary16 floats (`.half`) as words of 16 bits, elements of 2 bytes, 2-aligned, and block 27's
oracle number. -/
mojo_add_parts other16_parts := other16_safe.paths, other16.prog, other16.fn_0, .half, 16, 2,
  Nat.pair 18 0, 128, 7, y, x

#guard_msgs (drop info) in
/-- **Each path of the add with `other` at bfloat16 returns to `Elem` after one more thread, or
the run parts from it**: `other32_parts`' statement (`mojo_add_parts`) at `otherBf16_safe.paths`,
bfloat16 floats (`.bfloat`) as words of 16 bits, elements of 2 bytes, 2-aligned, and block 27's
oracle number. -/
mojo_add_parts otherBf16_parts := otherBf16_safe.paths, otherBf16.prog, otherBf16.fn_0, .bfloat,
  16, 2, Nat.pair 18 0, 128, 7, y, x

-- `Kernel.Rets` at a caller's memory with the buffers, their contents and their fits, the step
-- `Kernel.Foot.sound_add` takes inside: `Kernel.rets_of_bufs` at `other32_parts`.
example {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) (hB : L.block .x = 128)
    (hvol : volume L.grid * volume L.block ≤ 2 ^ 31) {xa xb xo : Nat} {v₄ v₅ : Val}
    (hne : xa ≠ xb ∧ xa ≠ xo ∧ xb ≠ xo) (h31 : N < 2 ^ 31) {m : Mem}
    (hA : m.Buffer xa (N * 4) 4 false) (hB' : m.Buffer xb (N * 4) 4 false)
    (hO : m.Buffer xo (N * 4) 4 true)
    (hx : m.Holds other32.prog.layout xa (.int 32) (Val.ofFloat .float)
      (rowMajor other32.prog.layout (.int 32) 0) x)
    (hy : m.Holds other32.prog.layout xb (.int 32) (Val.ofFloat .float)
      (rowMajor other32.prog.layout (.int 32) 0) y)
    (hGa : ∃ blk, m.blocks xa = some blk ∧ blk.addr + N * 4 ≤ 2 ^ (other32.prog.layout.ptr 1).1)
    (hGb : ∃ blk, m.blocks xb = some blk ∧ blk.addr + N * 4 ≤ 2 ^ (other32.prog.layout.ptr 1).1)
    (hGo : ∃ blk, m.blocks xo = some blk ∧ blk.addr + N * 4 ≤ 2 ^ (other32.prog.layout.ptr 1).1)
    (ω : Nat → Nat → Nat) :
    Kernel.Rets other32.prog other32.fn_0 L
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m xo 4
      (fun i => 4 * i)
      (Elem.map2 other32.prog.layout .float Model.add (fun k => ω k (Nat.pair 18 0) / 3) y x N)
      other32_safe.paths ω :=
  Kernel.rets_of_bufs (by decide +kernel) hne.2.1 hne.2.2 hA hB' hO hx hy hGa hGb hGo
    fun _ hk _ hcp hce hcw hco _ _ _ hf hargs hA' hB'' hO' hx' hy' hGa' hGb' hGo' hE =>
      other32_parts hL hg hb hB hvol hne (Nat.le_refl N) h31 hk hcp hce hcw hco hf (hargs 0 _ rfl)
        (hargs 1 _ rfl) (hargs 2 _ rfl) (hargs 3 _ rfl) hA' hB'' hO' hx' hy' hGa' hGb' hGo' hE

end

-- The add's check against its module and its parameters' names and attributes, which
-- `Kernel.Foot.sound_add` takes by evaluation (`hchk`, `hn`, `hbv`).
example : other32.fn_0.check other32.prog.module = .ok () := by
  have h : (other32.fn_0.check other32.prog.module).toBool = true := by decide +kernel
  revert h
  cases other32.fn_0.check other32.prog.module with
  | ok u => intro _; rfl
  | error _ => intro h; cases h

example : (∀ j (p : Param), other32.fn_0.params[j]? = some p → p.name = some j) ∧
    ∀ p ∈ other32.fn_0.params, p.byval? = none := by
  refine ⟨fun j p h => ?_, by decide +kernel⟩
  have hall : (List.range other32.fn_0.params.length).all
      (fun j => (other32.fn_0.params[j]?.bind Param.name) == some j) = true := by
    decide +kernel
  have := List.all_eq_true.1 hall j (List.mem_range.2 (List.getElem?_eq_some_iff.1 h).1)
  rw [h] at this
  simpa using this

/-- **The launches of the add with `other`'s launch test**: every launch `L` that passes
`other32_foot`'s launch test is valid (`Launch.Valid`), has one row of blocks of 128 threads and
at most `2 ^ 31 - 128` threads: `Kernel.Foot.req_shape` at the stride 128 and the
`"nvvm.reqntid"` `128`, as `vadd128_shape`. -/
theorem other32_shape {L : Launch} (hF : other32_foot.foot.launch L = true) :
    L.Valid ∧ (L.grid .y = 1 ∧ L.grid .z = 1) ∧ (L.block .y = 1 ∧ L.block .z = 1) ∧
      L.block .x = 128 ∧ volume L.grid * volume L.block ≤ 2 ^ 31 - 128 :=
  Kernel.Foot.req_shape other32_foot.foot_eq hF (by decide +kernel) rfl rfl rfl (by decide +kernel)
    (by decide)

/-- **A launch of the add with `other` at every count up to `2 ^ 31 - 128`**: for every `N` at
most `2 ^ 31 - 128`, the launch of one row of `max 1 ⌈N / 128⌉` blocks of 128 threads passes
`other32_foot`'s launch test and has at least `N` threads, the launch premises of `other32_add`
at that count: `Kernel.Foot.req_launch` at the stride 128 and the `"nvvm.reqntid"` `128`, as
`vadd128_launch`. -/
theorem other32_launch {N : Nat} (hN : N ≤ 2 ^ 31 - 128) :
    other32_foot.foot.launch (launch2 (max 1 ((N + 127) / 128)) 1 128 1) = true ∧
      N ≤ volume (launch2 (max 1 ((N + 127) / 128)) 1 128 1).grid *
        volume (launch2 (max 1 ((N + 127) / 128)) 1 128 1).block :=
  Kernel.Foot.req_launch (C := 128) other32_foot.foot_eq (by decide +kernel) (by decide +kernel)
    rfl rfl rfl (by decide +kernel) (by decide) hN

/-- **A launch of the add with `other` at binary16 at every count up to `2 ^ 31 - 128`**:
`other32_launch` at `other16_foot`, the launch premises of `other16_add` at every such count, by
`Kernel.Foot.req_launch` at the file's stride 128 and `"nvvm.reqntid"` `128`. -/
theorem other16_launch {N : Nat} (hN : N ≤ 2 ^ 31 - 128) :
    other16_foot.foot.launch (launch2 (max 1 ((N + 127) / 128)) 1 128 1) = true ∧
      N ≤ volume (launch2 (max 1 ((N + 127) / 128)) 1 128 1).grid *
        volume (launch2 (max 1 ((N + 127) / 128)) 1 128 1).block :=
  Kernel.Foot.req_launch (C := 128) other16_foot.foot_eq (by decide +kernel) (by decide +kernel)
    rfl rfl rfl (by decide +kernel) (by decide) hN

/-- **A launch of the add with `other` at bfloat16 at every count up to `2 ^ 31 - 128`**:
`other32_launch` at `otherBf16_foot`, the launch premises of `otherBf16_add` at every such count,
by `Kernel.Foot.req_launch` at the file's stride 128 and `"nvvm.reqntid"` `128`. -/
theorem otherBf16_launch {N : Nat} (hN : N ≤ 2 ^ 31 - 128) :
    otherBf16_foot.foot.launch (launch2 (max 1 ((N + 127) / 128)) 1 128 1) = true ∧
      N ≤ volume (launch2 (max 1 ((N + 127) / 128)) 1 128 1).grid *
        volume (launch2 (max 1 ((N + 127) / 128)) 1 128 1).block :=
  Kernel.Foot.req_launch (C := 128) otherBf16_foot.foot_eq (by decide +kernel) (by decide +kernel)
    rfl rfl rfl (by decide +kernel) (by decide) hN

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorem of the add with `other`**, against TorchLean's `x + y`: at the Triton
kernel `other32` of `ptr addrspace(1)` blocks `xa` (`x`), `xb` (`y`), `xo`, the count `N` and the
last two pointers `v₄`, `v₅`. For every launch `L` that passes `other32_foot`'s launch test with
at least `N` threads, every caller's memory `m` of `other32_foot`'s caller's side
(`Kernel.Foot.Pre`) whose blocks `xa` and `xb` hold the floats `x` and `y` row-major (`Mem.Holds`
at `.fp`), no NaN in `x + y` and every oracle `ω`: the kernel is sound at every address choice
and `ω` (`Kernel.Sound`) for the observation of block `xo` as a tensor at the offsets `4 * i`,
the observed tensor TorchLean's sum of the tensors `m` holds in blocks `xa` and `xb`. The
premises and launches are `vadd128_add`'s (`other32_shape`, `other32_launch`). The store is
`y + x`: `Kernel.Foot.sound_add` at `other32_parts` (`Kernel.sound_ptrs_add` at
`Kernel.rets_of_bufs`, each element's `y + x` the `x + y` by FloatLib's
`Model.add_comm_of_not_isNaN`), every fact of the kernel by evaluation. -/
theorem other32_add {N : Nat} {x y : TorchLean.Tensor (Model (FloatTy.fmt .float)) [N]}
    {L : Launch} (hF : other32_foot.foot.launch L = true)
    (hN : N ≤ volume L.grid * volume L.block) {xa xb xo : Nat} {v₄ v₅ : Val} {m : Mem}
    (hP : other32_foot.foot.Pre other32.fn_0 other32.prog.layout
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m)
    (hx : m.Holds other32.prog.layout xa (.fp .float) (Val.ofFloat .float)
      (rowMajor other32.prog.layout (.fp .float) 0) x)
    (hy : m.Holds other32.prog.layout xb (.fp .float) (Val.ofFloat .float)
      (rowMajor other32.prog.layout (.fp .float) 0) y)
    (hnan : ∀ i, (x i + y i).isNaN = false) (ω : Nat → Nat → Nat) :
    Kernel.Sound other32.prog other32.fn_0 L
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m
      (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor other32.prog.layout xo (.fp .float) (Val.ofFloat .float)
        (fun i : TorchLean.Shape.Coord [N] => 4 * i.1.val))
      (fun t => ∃ u v, m.tensor other32.prog.layout xa (.fp .float) (Val.ofFloat .float)
          (rowMajor other32.prog.layout (.fp .float) 0) = some u ∧
        m.tensor other32.prog.layout xb (.fp .float) (Val.ofFloat .float)
          (rowMajor other32.prog.layout (.fp .float) 0) = some v ∧ t = u + v) :=
  Kernel.Foot.sound_add other32_foot.foot_eq other32_safe.covers other32_parts hF hN hP hx hy hnan ω

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorem of the add with `other` at binary16**, against TorchLean's `x + y` of
binary16 floats (`FloatTy.fmt .half`): `other32_add`'s statement at `other16` and
`other16_foot`, the floats at `.fp .half` and the output's offsets `2 * i`, by
`Kernel.Foot.sound_add` at `other16_parts`. The file adds with `fadd half` (no `fpext` or
`fptrunc`), so the sum is FloatLib's binary16 addition, TorchLean's `+` at the format. -/
theorem other16_add {N : Nat} {x y : TorchLean.Tensor (Model (FloatTy.fmt .half)) [N]}
    {L : Launch} (hF : other16_foot.foot.launch L = true)
    (hN : N ≤ volume L.grid * volume L.block) {xa xb xo : Nat} {v₄ v₅ : Val} {m : Mem}
    (hP : other16_foot.foot.Pre other16.fn_0 other16.prog.layout
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m)
    (hx : m.Holds other16.prog.layout xa (.fp .half) (Val.ofFloat .half)
      (rowMajor other16.prog.layout (.fp .half) 0) x)
    (hy : m.Holds other16.prog.layout xb (.fp .half) (Val.ofFloat .half)
      (rowMajor other16.prog.layout (.fp .half) 0) y)
    (hnan : ∀ i, (x i + y i).isNaN = false) (ω : Nat → Nat → Nat) :
    Kernel.Sound other16.prog other16.fn_0 L
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m
      (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor other16.prog.layout xo (.fp .half) (Val.ofFloat .half)
        (fun i : TorchLean.Shape.Coord [N] => 2 * i.1.val))
      (fun t => ∃ u v, m.tensor other16.prog.layout xa (.fp .half) (Val.ofFloat .half)
          (rowMajor other16.prog.layout (.fp .half) 0) = some u ∧
        m.tensor other16.prog.layout xb (.fp .half) (Val.ofFloat .half)
          (rowMajor other16.prog.layout (.fp .half) 0) = some v ∧ t = u + v) :=
  Kernel.Foot.sound_add other16_foot.foot_eq other16_safe.covers other16_parts hF hN hP hx hy hnan ω

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorem of the add with `other` at bfloat16**, against TorchLean's `x + y` of
bfloat16 floats (`FloatTy.fmt .bfloat`): `other32_add`'s statement at `otherBf16` and
`otherBf16_foot`, the floats at `.fp .bfloat` and the output's offsets `2 * i`, by
`Kernel.Foot.sound_add` at `otherBf16_parts`. The file adds with `fadd bfloat` (no `fpext` or
`fptrunc`), so the sum is FloatLib's bfloat16 addition, TorchLean's `+` at the format. -/
theorem otherBf16_add {N : Nat} {x y : TorchLean.Tensor (Model (FloatTy.fmt .bfloat)) [N]}
    {L : Launch} (hF : otherBf16_foot.foot.launch L = true)
    (hN : N ≤ volume L.grid * volume L.block) {xa xb xo : Nat} {v₄ v₅ : Val} {m : Mem}
    (hP : otherBf16_foot.foot.Pre otherBf16.fn_0 otherBf16.prog.layout
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m)
    (hx : m.Holds otherBf16.prog.layout xa (.fp .bfloat) (Val.ofFloat .bfloat)
      (rowMajor otherBf16.prog.layout (.fp .bfloat) 0) x)
    (hy : m.Holds otherBf16.prog.layout xb (.fp .bfloat) (Val.ofFloat .bfloat)
      (rowMajor otherBf16.prog.layout (.fp .bfloat) 0) y)
    (hnan : ∀ i, (x i + y i).isNaN = false) (ω : Nat → Nat → Nat) :
    Kernel.Sound otherBf16.prog otherBf16.fn_0 L
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m
      (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor otherBf16.prog.layout xo (.fp .bfloat) (Val.ofFloat .bfloat)
        (fun i : TorchLean.Shape.Coord [N] => 2 * i.1.val))
      (fun t => ∃ u v, m.tensor otherBf16.prog.layout xa (.fp .bfloat) (Val.ofFloat .bfloat)
          (rowMajor otherBf16.prog.layout (.fp .bfloat) 0) = some u ∧
        m.tensor otherBf16.prog.layout xb (.fp .bfloat) (Val.ofFloat .bfloat)
          (rowMajor otherBf16.prog.layout (.fp .bfloat) 0) = some v ∧ t = u + v) :=
  Kernel.Foot.sound_add otherBf16_foot.foot_eq otherBf16_safe.covers otherBf16_parts hF hN hP hx hy
    hnan ω

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorem of the add with `other` at the count 4, every oracle**: `other32_add` at
one block of 128 threads (`launch2 1 1 128 1`), the arguments `vadd128_args`, the memory
`otherMem` at 4 bytes and the vectors `vadd128_in4 1` and `vadd128_in4 5` (the floats of the
words 1 to 4 and 5 to 8, read as floats in blocks 1 and 2): for every oracle `ω`, the kernel is
sound for the observation of block 3 as a tensor, the observed tensor the sum of the tensors the
memory holds in the blocks `a` and `b` of arguments 0 and 1 (bound in the statement). The
caller's side by `other32_pre4`, the rest by `rfl`, `decide` and `decide +kernel`, as
`vadd128_add4`. -/
theorem other32_add4 (ω : Nat → Nat → Nat) :
    Kernel.Sound other32.prog other32.fn_0 (launch2 1 1 128 1) vadd128_args
      (otherMem other32.prog.layout 4) (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor other32.prog.layout 3 (.fp .float) (Val.ofFloat .float)
        (fun i : TorchLean.Shape.Coord [4] => 4 * i.1.val))
      (fun t => ∃ a b u v, vadd128_args[0]? = some (.ptr ⟨a, 0⟩) ∧
        vadd128_args[1]? = some (.ptr ⟨b, 0⟩) ∧
        (otherMem other32.prog.layout 4).tensor other32.prog.layout a (.fp .float)
          (Val.ofFloat .float) (rowMajor (s := [4]) other32.prog.layout (.fp .float) 0) = some u ∧
        (otherMem other32.prog.layout 4).tensor other32.prog.layout b (.fp .float)
          (Val.ofFloat .float) (rowMajor (s := [4]) other32.prog.layout (.fp .float) 0) = some v ∧
        t = u + v) := by
  have hnan : ∀ i, (vadd128_in4 (F := FloatTy.fmt .float) 1 i + vadd128_in4 5 i).isNaN = false := by
    intro i
    rcases i with ⟨⟨k, hk⟩, u⟩
    simp only [vadd128_in4, TorchLean.Tensor.get_ofCoordFn]
    interval_cases k <;> decide +kernel
  have hS := other32_add (L := launch2 1 1 128 1) (xa := 1) (xb := 2) (xo := 3) (N := 4)
    (v₄ := Witness.ptr 4) (v₅ := Witness.ptr 5) (by decide +kernel) (by decide) other32_pre4
    ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩ ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
    hnan ω
  have hS' := hS.map (f := some) (R' := fun t => ∃ a b u v, vadd128_args[0]? = some (.ptr ⟨a, 0⟩) ∧
        vadd128_args[1]? = some (.ptr ⟨b, 0⟩) ∧
        (otherMem other32.prog.layout 4).tensor other32.prog.layout a (.fp .float)
          (Val.ofFloat .float) (rowMajor (s := [4]) other32.prog.layout (.fp .float) 0) = some u ∧
        (otherMem other32.prog.layout 4).tensor other32.prog.layout b (.fp .float)
          (Val.ofFloat .float) (rowMajor (s := [4]) other32.prog.layout (.fp .float) 0) = some v ∧
        t = u + v)
    fun t ⟨u, v, hu, hv, ht⟩ => ⟨t, rfl, 1, 2, u, v, rfl, rfl, hu, hv, ht⟩
  simp only [Option.bind_fun_some] at hS'
  exact hS'

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorems of the adds with `other` at binary16 and bfloat16 at the count 4, every
oracle**: `other16_add` and `otherBf16_add` at one block of 128 threads (`launch2 1 1 128 1`), the
arguments `vadd128_args`, the memory `otherMem` at 2 bytes and the vectors `vadd128_in4 1` and
`vadd128_in4 5` (the floats of the words 1 to 4 and 5 to 8, in blocks 1 and 2): for every oracle
`ω`, each kernel is sound for the observation of block 3 as a tensor at the offsets `2 * i`, the
observed tensor the sum of the tensors the memory holds in blocks 1 and 2. The caller's sides by
`other16_pre4` and `otherBf16_pre4`, no NaN in the four sums by evaluation, the rest by `decide`
and `decide +kernel`, as `other32_add4`. -/
theorem other_add4 (ω : Nat → Nat → Nat) :
    Kernel.Sound other16.prog other16.fn_0 (launch2 1 1 128 1) vadd128_args
      (otherMem other16.prog.layout 2) (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor other16.prog.layout 3 (.fp .half) (Val.ofFloat .half)
        (fun i : TorchLean.Shape.Coord [4] => 2 * i.1.val))
      (fun t => ∃ u v, (otherMem other16.prog.layout 2).tensor other16.prog.layout 1 (.fp .half)
          (Val.ofFloat .half) (rowMajor (s := [4]) other16.prog.layout (.fp .half) 0) = some u ∧
        (otherMem other16.prog.layout 2).tensor other16.prog.layout 2 (.fp .half)
          (Val.ofFloat .half) (rowMajor (s := [4]) other16.prog.layout (.fp .half) 0) = some v ∧
        t = u + v) ∧
    Kernel.Sound otherBf16.prog otherBf16.fn_0 (launch2 1 1 128 1) vadd128_args
      (otherMem otherBf16.prog.layout 2) (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor otherBf16.prog.layout 3 (.fp .bfloat) (Val.ofFloat .bfloat)
        (fun i : TorchLean.Shape.Coord [4] => 2 * i.1.val))
      (fun t => ∃ u v, (otherMem otherBf16.prog.layout 2).tensor otherBf16.prog.layout 1
          (.fp .bfloat) (Val.ofFloat .bfloat)
          (rowMajor (s := [4]) otherBf16.prog.layout (.fp .bfloat) 0) = some u ∧
        (otherMem otherBf16.prog.layout 2).tensor otherBf16.prog.layout 2 (.fp .bfloat)
          (Val.ofFloat .bfloat) (rowMajor (s := [4]) otherBf16.prog.layout (.fp .bfloat) 0) =
            some v ∧
        t = u + v) := by
  refine ⟨other16_add (L := launch2 1 1 128 1) (xa := 1) (xb := 2) (xo := 3) (N := 4)
      (v₄ := Witness.ptr 4) (v₅ := Witness.ptr 5) (x := vadd128_in4 1) (y := vadd128_in4 5)
      (by decide +kernel) (by decide) other16_pre4 ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
      ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩ ?_ ω,
    otherBf16_add (L := launch2 1 1 128 1) (xa := 1) (xb := 2) (xo := 3) (N := 4)
      (v₄ := Witness.ptr 4) (v₅ := Witness.ptr 5) (x := vadd128_in4 1) (y := vadd128_in4 5)
      (by decide +kernel) (by decide) otherBf16_pre4
      ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
      ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩ ?_ ω⟩
  all_goals
    rintro ⟨⟨k, hk⟩, u⟩
    simp only [vadd128_in4, TorchLean.Tensor.get_ofCoordFn]
    interval_cases k <;> decide +kernel

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorems of the adds with `other` at the count 128, every oracle**:
`other32_add`, `other16_add` and `otherBf16_add` at one block of 128 threads (`launch2 1 1 128
1`), the arguments `vadd128_args128` and the memory `vadd128_mem128` at the element's bytes (the
launch tests and the caller's sides `other_wit128`), the vectors the floats at the file's format
of the words 0 to 127 and 128 to 255 that blocks 1 and 2 hold, no sum of which is a NaN (`decide
+kernel`): for every oracle `ω`, each kernel is sound for the observation of block 3 as a tensor
of 128 floats, the observed tensor the sum of the tensors the memory holds in blocks 1 and 2. The
count is above each of the 128 thread numbers, so every thread loads and stores. Tests of the
three theorems at one launch, arguments and memory each, as `vadd128_add128`, not kernel
theorems. -/
theorem other_add128 (ω : Nat → Nat → Nat) :
    Kernel.Sound other32.prog other32.fn_0 (launch2 1 1 128 1) vadd128_args128
      (vadd128_mem128 other32.prog.layout 4) (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor other32.prog.layout 3 (.fp .float) (Val.ofFloat .float)
        (fun i : TorchLean.Shape.Coord [128] => 4 * i.1.val))
      (fun t => ∃ u v, (vadd128_mem128 other32.prog.layout 4).tensor other32.prog.layout 1
          (.fp .float) (Val.ofFloat .float)
          (rowMajor (s := [128]) other32.prog.layout (.fp .float) 0) = some u ∧
        (vadd128_mem128 other32.prog.layout 4).tensor other32.prog.layout 2 (.fp .float)
          (Val.ofFloat .float) (rowMajor (s := [128]) other32.prog.layout (.fp .float) 0) = some v ∧
        t = u + v) ∧
    Kernel.Sound other16.prog other16.fn_0 (launch2 1 1 128 1) vadd128_args128
      (vadd128_mem128 other16.prog.layout 2) (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor other16.prog.layout 3 (.fp .half) (Val.ofFloat .half)
        (fun i : TorchLean.Shape.Coord [128] => 2 * i.1.val))
      (fun t => ∃ u v, (vadd128_mem128 other16.prog.layout 2).tensor other16.prog.layout 1
          (.fp .half) (Val.ofFloat .half)
          (rowMajor (s := [128]) other16.prog.layout (.fp .half) 0) = some u ∧
        (vadd128_mem128 other16.prog.layout 2).tensor other16.prog.layout 2 (.fp .half)
          (Val.ofFloat .half) (rowMajor (s := [128]) other16.prog.layout (.fp .half) 0) = some v ∧
        t = u + v) ∧
    Kernel.Sound otherBf16.prog otherBf16.fn_0 (launch2 1 1 128 1) vadd128_args128
      (vadd128_mem128 otherBf16.prog.layout 2) (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor otherBf16.prog.layout 3 (.fp .bfloat) (Val.ofFloat .bfloat)
        (fun i : TorchLean.Shape.Coord [128] => 2 * i.1.val))
      (fun t => ∃ u v, (vadd128_mem128 otherBf16.prog.layout 2).tensor otherBf16.prog.layout 1
          (.fp .bfloat) (Val.ofFloat .bfloat)
          (rowMajor (s := [128]) otherBf16.prog.layout (.fp .bfloat) 0) = some u ∧
        (vadd128_mem128 otherBf16.prog.layout 2).tensor otherBf16.prog.layout 2 (.fp .bfloat)
          (Val.ofFloat .bfloat) (rowMajor (s := [128]) otherBf16.prog.layout (.fp .bfloat) 0) =
            some v ∧
        t = u + v) := by
  have h32 : ∀ k : Fin 128, (Model.ofBits (fmt := FloatTy.fmt .float) (BitVec.ofNat _ k.val) +
      Model.ofBits (BitVec.ofNat _ (k.val + 128))).isNaN = false := by decide +kernel
  have h16 : ∀ k : Fin 128, (Model.ofBits (fmt := FloatTy.fmt .half) (BitVec.ofNat _ k.val) +
      Model.ofBits (BitVec.ofNat _ (k.val + 128))).isNaN = false := by decide +kernel
  have hbf : ∀ k : Fin 128, (Model.ofBits (fmt := FloatTy.fmt .bfloat) (BitVec.ofNat _ k.val) +
      Model.ofBits (BitVec.ofNat _ (k.val + 128))).isNaN = false := by decide +kernel
  exact ⟨other32_add (N := 128) (xa := 1) (xb := 2) (xo := 3) (v₄ := Witness.ptr 4)
      (v₅ := Witness.ptr 5) (x := .ofCoordFn fun i => Model.ofBits (BitVec.ofNat _ i.1.val))
      (y := .ofCoordFn fun i => Model.ofBits (BitVec.ofNat _ (i.1.val + 128)))
      other_wit128.1.1 (by decide) other_wit128.1.2
      ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
      ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
      (fun i => by simp only [TorchLean.Tensor.get_ofCoordFn]; exact h32 i.1) ω,
    other16_add (N := 128) (xa := 1) (xb := 2) (xo := 3) (v₄ := Witness.ptr 4)
      (v₅ := Witness.ptr 5) (x := .ofCoordFn fun i => Model.ofBits (BitVec.ofNat _ i.1.val))
      (y := .ofCoordFn fun i => Model.ofBits (BitVec.ofNat _ (i.1.val + 128)))
      other_wit128.2.1.1 (by decide) other_wit128.2.1.2
      ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
      ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
      (fun i => by simp only [TorchLean.Tensor.get_ofCoordFn]; exact h16 i.1) ω,
    otherBf16_add (N := 128) (xa := 1) (xb := 2) (xo := 3) (v₄ := Witness.ptr 4)
      (v₅ := Witness.ptr 5) (x := .ofCoordFn fun i => Model.ofBits (BitVec.ofNat _ i.1.val))
      (y := .ofCoordFn fun i => Model.ofBits (BitVec.ofNat _ (i.1.val + 128)))
      other_wit128.2.2.1 (by decide) other_wit128.2.2.2
      ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
      ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
      (fun i => by simp only [TorchLean.Tensor.get_ofCoordFn]; exact hbf i.1) ω⟩

end MojoProofTest.TritonOther
