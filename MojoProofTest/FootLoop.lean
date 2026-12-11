import MojoProof.Kernels.FootLoop
import MojoProof.Kernels.RepeatFoot
import MojoProofTest.Nightly
import MojoProofTest.SymInfo

/-!
# Tests of the counted loop's reader

`Sym.Kernel.chainOf`, `Sym.Kernel.loopOfChain` and `Sym.Kernel.loopOf`
(MojoProof/Kernels/FootLoop.lean) on three builds of
the naive matrix product's kernel, imported by the modules this one imports: `nc`, the build
without `fmul contract` (tests/corpus/mgemm_nocontract/, MojoProofTest/SymInfo.lean), whose round
is `%46 → %50 → %52`; `off`, the newer build without it
(tests/corpus/mgemm_nocontract_dev2026112705/, `Nightly.naiveOffNew`), and `dev`, the newer
contracted build (tests/corpus/mgemm_dev2026112705/, `Nightly.naiveNew`), whose round is
`%46 → %50`, `dev`'s blocks summarized only with `fmul contract` in the fragment. In each the
counter is `%47` (`phi i64 [0, %45], [%53 or %55, latch]`), the bound
`%16 = llvm.smax.i64(sext %5, 0)` and the step `select (icmp eq %47, %16), %47, %47 + 1`, so the
number of rounds is `Kernel.sTrip 5 32`, of the sixth parameter, the inner dimension `K`. And
`mma`, layout_mma's matmul_naive (tests/corpus/mma/, imported here; two of its blocks are
`Kernels.repeatEmit`'s, which `mojo_import` names, not defines again), whose counter `%39` runs
below the literal 8, its step `select (icmp eq %39, 8), %39, %39 + 1`: the literal is read at
the header and again in the round (`Kernel.keyIs`). The refusals: the contracted build without
`fmul contract`, `nc`'s chain with its header's exit made `ret`, `nc`'s chain with its round's
register entries dropped, and `nc`'s chain with them moved into its path into the loop (a value
the round does not set). The chain tied to the function: `bumped`, `nc` with its latch's
`add %47, 1` made `add %47, 2`, is refused by `Kernel.loopOf` (the step is no longer 1), while
`Kernel.loopOfChain` at `bumped` and `nc`'s chain still reads `nc`'s loop (the chain's step).
The bound's cast: `offZ`, `off` with `K` an `i64` and the bound's `sext` of it made its `zext`
to `i64`, a cast that does not widen, is refused (the header compares `K` signed, so `K = 2 ^ 63`
gives no round, while `K`'s unsigned value is `2 ^ 63`). And `Kernel.sTrip_eval` at a nonnegative
and a negative word.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

namespace MojoProofTest.FootLoop

open MojoProofTest.SymInfo.mgemm_nocontract in
/-- `nc`'s kernel. -/
def nc : Func := g_matmul_kernel_naive_float32_float32_float32_True_16_16826c8c.fn_0

open MojoProofTest.SymInfo.mgemm_nocontract in
/-- The chain of `nc`'s one loop, without `fmul contract` (`Kernel.chainOf`). -/
def ncChain : Except String LoopChain :=
  Kernel.chainOf g_matmul_kernel_naive_float32_float32_float32_True_16_16826c8c.prog nc false

/-- The chain of `off`'s one loop, without `fmul contract` (`Kernel.chainOf`). -/
def offChain : Except String LoopChain :=
  Kernel.chainOf Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 false

/-- The chain of `dev`'s one loop, with `fmul contract` (`Kernel.chainOf`). -/
def devChain : Except String LoopChain :=
  Kernel.chainOf Nightly.naiveNew.prog Nightly.naiveNew.fn_0 true

/-- The counted loop read off a chain and `fn` (`Kernel.loopOfChain`), the chain's error passed
on. -/
def loopIn (fn : Func) (C : Except String LoopChain) : Except String Kernel.FootLoop :=
  C.bind (Kernel.loopOfChain fn)

/-- The counted loop of kernel `fn` of program `P` (`Kernel.loopOf`), without its chain. -/
def loopFor (P : Program) (fn : Func) (contract : Bool) : Except String Kernel.FootLoop :=
  (Kernel.loopOf P fn contract).map (·.2)

/-- Whether a result of the reader is `.ok` of a loop whose header and counter `fn` names `h`
and `c` and whose number of rounds is `T`. -/
def isLoop (fn : Func) (h c : String) (T : Kernel.Extent) : Except String Kernel.FootLoop → Bool
  | .ok l => fn.names[l.head]? == some h && fn.names[l.ctr]? == some c && l.trip == T
  | .error _ => false

/-- The error of a result, `""` when it is `.ok`. -/
def errOf {α : Type} : Except String α → String
  | .ok _ => ""
  | .error e => e

open MojoProofTest.SymInfo.mgemm_nocontract in
/-- `nc`'s program. -/
def ncProg : Program := g_matmul_kernel_naive_float32_float32_float32_True_16_16826c8c.prog

#guard isLoop nc "46" "47" (Kernel.sTrip 5 32) (loopIn nc ncChain)
#guard isLoop Nightly.naiveOffNew.fn_0 "46" "47" (Kernel.sTrip 5 32)
  (loopIn Nightly.naiveOffNew.fn_0 offChain)
#guard isLoop Nightly.naiveNew.fn_0 "46" "47" (Kernel.sTrip 5 32)
  (loopIn Nightly.naiveNew.fn_0 devChain)
#guard isLoop nc "46" "47" (Kernel.sTrip 5 32) (loopFor ncProg nc false)
#guard isLoop Nightly.naiveOffNew.fn_0 "46" "47" (Kernel.sTrip 5 32)
  (loopFor Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 false)
#guard isLoop Nightly.naiveNew.fn_0 "46" "47" (Kernel.sTrip 5 32)
  (loopFor Nightly.naiveNew.prog Nightly.naiveNew.fn_0 true)

/-- `fn` with each `add` of register `r` and the literal 1 made `add` of `r` and 2. -/
def bump (fn : Func) (r : Nat) : Func :=
  { fn with blocks := fn.blocks.map fun b => { b with stmts := b.stmts.map fun s =>
      match s.inst with
      | .bin .add fl t (.loc x) (.int v) =>
        if x == r && v == 1 then { s with inst := .bin .add fl t (.loc x) (.int 2) } else s
      | _ => s } }

/-- `nc` with its latch's `%54 = add i64 %47, 1` made `add i64 %47, 2` (`%47` is register 50). -/
def bumped : Func := bump nc 50

-- one statement changed: the latch's increment
#guard nc.names[50]? == some "47"
#guard ((nc.blocks.toList.zip bumped.blocks.toList).flatMap fun (b, b') =>
  (b.stmts.toList.zip b'.stmts.toList).filter fun (x, y) => x != y).length == 1
-- the reader off `nc`'s chain reads `nc`'s step at `bumped` and gives `nc`'s loop
#guard isLoop bumped "46" "47" (Kernel.sTrip 5 32) (loopIn bumped ncChain)
-- `Kernel.loopOf` reads `bumped`'s own chain and refuses it
#guard errOf (Kernel.loopOf ncProg bumped false) == "the counter's step is not 1"

/-- `fn` with its parameter `q` made `i<w>` and each `sext` of that parameter's local made a `zext`
of it from `i<w>`, to the same type (a mutant). -/
def zextParam (fn : Func) (q w : Nat) : Func :=
  match fn.params[q]? with
  | some p => match p.name with
    | some x =>
      { fn with
        params := fn.params.set q { p with ty := .int w }
        blocks := fn.blocks.map fun b => { b with stmts := b.stmts.map fun s =>
          match s.inst with
          | .cast .sext (.mk _ (.loc y)) t =>
            if y == x then { s with inst := .cast .zext (.mk (.int w) (.loc y)) t } else s
          | _ => s } }
    | none => fn
  | none => fn

/-- `off` with its sixth parameter `K` an `i64` and its bound's `%15 = sext i32 %5 to i64` made
`zext i64 %5 to i64`, a `zext` that does not widen (LLVM's verifier refuses one). -/
def offZ : Func := zextParam Nightly.naiveOffNew.fn_0 5 64

-- one statement changed, and the parameter's type
#guard ((Nightly.naiveOffNew.fn_0.blocks.toList.zip offZ.blocks.toList).flatMap fun (b, b') =>
  (b.stmts.toList.zip b'.stmts.toList).filter fun (x, y) => x != y).length == 1
#guard offZ.params[5]?.map (·.ty) == some (.int 64)
-- `Kernel.loopOf` refuses the bound: the header compares the counter with `K` signed at 64 bits,
-- so at `K = 2 ^ 63` the loop runs no round, while `K`'s unsigned value (`.word 5`) is `2 ^ 63`
#guard errOf (Kernel.loopOf Nightly.naiveOffNew.prog offZ false) ==
  "the bound is no word parameter, its sext or zext to a wider word, llvm.smax of one and 0, or a \
    literal"
#guard (BitVec.ofNat 64 (2 ^ 63)).toInt.toNat == 0 &&
  (Kernel.Extent.word 0).eval [.bits 64 (BitVec.ofNat 64 (2 ^ 63))] == 2 ^ 63

mojo_import "mma/m_test_layout_mma_matmul_naive_LI6A6AcB_0d29cd3b1941bac1.nvptx.ll" as mma

/-- The chain of `mma`'s one loop, with `fmul contract` (`Kernel.chainOf`). -/
def mmaChain : Except String LoopChain :=
  Kernel.chainOf mma.prog mma.fn_0 true

-- the bound a literal: 8 rounds
#guard isLoop mma.fn_0 "38" "39" (.const 8) (loopIn mma.fn_0 mmaChain)
#guard isLoop mma.fn_0 "38" "39" (.const 8) (loopFor mma.prog mma.fn_0 true)

/-- The chain of `dev`'s loop without `fmul contract` (`Kernel.chainOf`). -/
def devPlain : Except String LoopChain :=
  Kernel.chainOf Nightly.naiveNew.prog Nightly.naiveNew.fn_0 false

-- the contracted build's blocks are summarized only with `fmul contract`
#guard (errOf devPlain).startsWith "block "

/-- `C` with its loop's header's exit `x`. -/
def withExit (x : Exit) (C : LoopChain) : LoopChain :=
  { C with loops := C.loops.map fun L => { L with H := { L.H with exit := x } } }

/-- `C` with its loop's round's blocks' register entries `regs` changed by `f`. -/
def withRegs (f : List (Nat × SVal) → List (Nat × SVal)) (C : LoopChain) : LoopChain :=
  { C with loops := C.loops.map fun L =>
      { L with B := L.B.map fun e => (e.1, e.2.1, { e.2.2 with regs := f e.2.2.regs }) } }

#guard errOf (loopIn nc (ncChain.map (withExit .ret))) ==
  "the header's exit is no conditional branch"

-- the round's register entries dropped: its last block does not set the counter's next value
#guard errOf (loopIn nc (ncChain.map (withRegs fun _ => []))) ==
  "the round's last block does not set the counter's next value"

/-- `C` with its loop's round's register entries moved into each block of its path into the
loop. -/
def regsIn (C : LoopChain) : LoopChain :=
  let rs := C.loops.flatMap fun L => L.B.flatMap (·.2.2.regs)
  { withRegs (fun _ => []) C with
    E := C.E.map fun e => (e.1, e.2.1, { e.2.2 with regs := e.2.2.regs ++ rs }) }

-- the counter's next value set before the loop, not by the round
#guard errOf (loopIn nc (ncChain.map regsIn)) ==
  "the round's last block does not set the counter's next value"

/-- `Kernel.sTrip_eval` at a nonnegative word: 768 rounds. -/
theorem trip_pos : (Kernel.sTrip 0 32).eval [.bits 32 768] = 768 :=
  (Kernel.sTrip_eval (x := 768) rfl).trans (by decide)

/-- `Kernel.sTrip_eval` at a negative word: no round. -/
theorem trip_neg : (Kernel.sTrip 0 32).eval [.bits 32 (-2)] = 0 :=
  (Kernel.sTrip_eval (x := -2) rfl).trans (by decide)

end MojoProofTest.FootLoop
