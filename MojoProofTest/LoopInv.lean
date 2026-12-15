import MojoProofTest.SymPhi
import MojoProofTest.SymNaive
import MojoProof.Sym.LoopInv

/-!
# The counted loop of the naive matrix product's header

`naive` (MojoProofTest/SymPhi.lean) is
tests/corpus/mgemm/g_matmul_kernel_naive_float32_float32_float32_True_16_16826c8c.nvptx.ll. Its
header `%46` (line 53) starts with `%47 = phi i64 [ 0, %45 ], [ %55, %52 ]` (line 54), its guard
is `%49 = icmp slt i64 %47, %16` (line 56) with `br i1 %49, label %50, label %51` (line 57), the
bound is `%16 = call i64 @llvm.smax.i64(i64 %15, i64 0)` (line 17), and the latch `%52` steps the
counter by `%53 = icmp eq i64 %47, %16`, `%54 = add i64 %47, 1` and
`%55 = select i1 %53, i64 %47, i64 %54` (lines 66 to 68).

* `naive_loop`: `LoopInv.ofHeader` reads the counter `%47` of width 64 from 0 (from `%45`), its
  next value `%55` (from `%52`), the step 1, the bound `%16`, the guard `%49` and its targets
  `%50` and `%51`.
* `naive_mul`: with `%54 = mul i64 %47, 1`, no step is read and the loop is refused.
* `naive_swap`: with the guard's targets swapped (`br i1 %49, label %51, label %50`), the latch
  `%52` is not reached from the true target `%51`, and the loop is refused.
* `loop8_loop`, `loop8_round0`: a loop of width 8 read from text (`loop8Text`: a preheader,
  the header's `phi i8`, `icmp slt i8` against an `i8` parameter, the body's `add i8`, every
  operand `i8`, which the importer's check accepts) with the start written `255` and written `-1`
  is read with the same start `-1`, the signed value of the word `255#8`; the thread's step from
  the preheader into the header gives the counter that word, and round 0 holds there.
* `dup_latch`: the naive kernel's function with its latch `%52` ending in
  `br i1 true, label %46, label %46` is refused: the header has three incoming edges.
* `naive_rounds`: `LoopInv.rounds` at this loop, at step 1, where every bound fits
  (`LoopInv.fit_one`).
* `naive_thread`: `LoopInv.sound_loop` at this loop: a thread at `%46` steps to `%46` again with
  the counter at round `n`.

Both take the round's premises at every valuation at `AtRound` (`hR`), which the loop path
`%46 → %50 → %52` does not meet: its latch loads through `%11` and `%12`, which `AtRound` does not
fix. At the iterates of one thread (`LoopInv.rounds_iter`, `LoopInv.sound_loop_iter`):

* `frameK K`: `SymNaive.frameL` (the frame at `%46`'s position 2 with `%47 = 0`, the accumulator
  `0.0`, the row and column offsets 0 and the inputs and output at `SymRun.mem0`'s blocks) with
  the bound `%16 = K`.
* `naive_iter_facts`: for every `K ≤ 4` (`mem0`'s inputs hold four cells) and round `j < K` of
  `SymNaive.naiveL`'s loop path with `fmul contract`, the round's premises hold at the `j`-th
  iterate from `frameK K`'s entry valuation, where the counter holds `j` and the bound `K`, and
  after the round the counter holds `j + 1` and the bound `K` (`decide +kernel`).
* `naive_interval`: for every `K ≤ 4`, the thread of the one frame `frameK K` steps through `K`
  rounds back to `%46`'s position 2 at round `K` of `naiveInv`, and at each round `j < K` the
  counter's signed value is `j` in `0 ≤ j < K` (`LoopInv.sound_loop_iter`,
  `LoopInv.rounds_iter`, `LoopInv.roundStep_eq`, `SymNaive.naiveL_covers`), with no premise.
  This covers one program, one context, one memory and the bounds `K ≤ 4`.
-/

namespace MojoProofTest.LoopInv

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.SymPhi MojoProofTest.SymRun

/-- The naive kernel's counted loop at `%46`, as `LoopInv.ofHeader` reads it. -/
def naiveInv : LoopInv :=
  ⟨idx "47", 64, 0, naive.fn_0.b_2.label, naive.fn_0.b_6.label, idx "55", 1, idx "16", idx "49",
    naive.fn_0.b_4.label, naive.fn_0.b_5.label⟩

/-- **The naive kernel's header `%46` is a counted loop**: the counter `%47 : i64` from 0, its
next value `%55` from `%52`, the step 1, the bound `%16` and the guard `%49`, true to `%50` and
false to `%51`. -/
theorem naive_loop : LoopInv.ofHeader naive.fn_0 naive.fn_0.b_3.label = some naiveInv := by
  decide +kernel

/-- The naive kernel's function with `%54 = add i64 %47, 1` replaced by `mul i64 %47, 1`. -/
def mulFn : Func :=
  { naive.fn_0 with blocks := naive.fn_0.blocks.map fun b =>
      { b with stmts := b.stmts.map fun s =>
          if s.res == some (idx "54") then
            { s with inst := .bin .mul {} (.int 64) (.loc (idx "47")) (.int 1) }
          else s } }

/-- **A `mul` step is refused**: with `%54 = mul i64 %47, 1`, `LoopInv.ofHeader` reads no counted
loop at `%46`. -/
theorem naive_mul : LoopInv.ofHeader mulFn naive.fn_0.b_3.label = none := by
  decide +kernel

/-- The naive kernel's function with the guard's targets swapped: `%46` ends with
`br i1 %49, label %51, label %50`. -/
def swapFn : Func :=
  { naive.fn_0 with blocks := naive.fn_0.blocks.map fun b =>
      if b.label == naive.fn_0.b_3.label then
        { b with term := match b.term with
          | .condBr g d e => .condBr g e d
          | t => t }
      else b }

/-- **Swapped targets are refused**: with `%46`'s guard true to `%51` and false to `%50`, the latch
`%52` is reached from `%50` and not from `%51` (`Func.reachOut`), so `LoopInv.ofHeader` reads no
counted loop at `%46`. -/
theorem naive_swap : LoopInv.ofHeader swapFn naive.fn_0.b_3.label = none := by
  decide +kernel

/-- The naive kernel's function with the latch `%52`'s terminator `br label %46` replaced by
`ret void`. -/
def retFn : Func :=
  { naive.fn_0 with blocks := naive.fn_0.blocks.map fun b =>
      if b.label == naive.fn_0.b_6.label then { b with term := .ret none } else b }

/-- **A latch that does not branch to the header is refused**: with `%52` ending in `ret void`,
the header `%46`'s one predecessor is `%45`, not the `phi`'s two incoming blocks `%45` and `%52`,
so `LoopInv.ofHeader` reads no counted loop at `%46` (`%52` is still reached from `%50` and not
from `%51`). -/
theorem naive_ret : LoopInv.ofHeader retFn naive.fn_0.b_3.label = none := by
  decide +kernel

/-- The naive kernel's function with the latch `%52`'s terminator `br label %46` replaced by
`br i1 true, label %46, label %46`, as a raw `Func`: the file's text with that latch parses, but
`Module.check` refuses it (the header's `phi` has one pair for `%52`, which branches to it twice),
and `LoopInv.ofHeader` reads functions built otherwise too. -/
def dupFn : Func :=
  { naive.fn_0 with blocks := naive.fn_0.blocks.map fun b =>
      if b.label == naive.fn_0.b_6.label then
        { b with term := .condBr (.int 1) naive.fn_0.b_3.label naive.fn_0.b_3.label }
      else b }

/-- **A latch with two edges into the header is refused**: with `%52` ending in
`br i1 true, label %46, label %46`, the header `%46` has three incoming edges (one from `%45`, two
from `%52`), not one from each of the `phi`'s incoming blocks, so `LoopInv.ofHeader` reads no
counted loop at `%46` (the labels of its predecessors are still `%45` and `%52`, `%52` still
branches to `%46` and is reached from `%50` and not from `%51`). -/
theorem dup_latch : LoopInv.ofHeader dupFn naive.fn_0.b_3.label = none := by
  decide +kernel

/-- The naive kernel's file. -/
def naivePath : String :=
  "tests/corpus/mgemm/g_matmul_kernel_naive_float32_float32_float32_True_16_16826c8c.nvptx.ll"

/-- Whether `LoopInv.ofHeader` reads a counted loop at the fourth block (`%46`) of the kernel of
the module text `t` (parsed, `LLVM.parse`), or the parse error. -/
def headerOf (t : String) : String :=
  match parse t.toUTF8 with
  | .error e => e
  | .ok m => match m.funcs.find? (!·.blocks.isEmpty) with
    | none => "no definition"
    | some fn => match fn.blocks[3]? with
      | none => "no fourth block"
      | some b => if (LoopInv.ofHeader fn b.label).isSome then "a counted loop" else "none"

-- A mutation of the file's text: the latch's `br label %46` (line 80, after `%66`)
-- replaced by `ret void` by `String.replace`, the one place it changes; `LoopInv.ofHeader` reads
-- no counted loop there, and reads one in the file itself
/--
info: 1
none
a counted loop
-/
#guard_msgs in
#eval show IO Unit from do
  let t ← IO.FS.readFile naivePath
  let br := "%66 = fadd contract float %48, %65\n  br label %46"
  IO.println ((t.splitOn br).length - 1)
  IO.println (headerOf (t.replace br "%66 = fadd contract float %48, %65\n  ret void"))
  IO.println (headerOf t)

/-- The LLVM text of a kernel `@k8` with a counted loop of width 8 whose start is written `k`: the
entry block `%1` (the preheader) branches to the header `%2`, which starts with
`%3 = phi i8 [ k, %1 ], [ %6, %5 ]`, compares `%4 = icmp slt i8 %3, %0` against the parameter
`%0 : i8` and branches to the body `%5` or the exit `%7`; `%5` steps `%6 = add i8 %3, 1` and
branches back to `%2`; `%7` is `ret void`. Every operand of the loop is an `i8`. -/
def loop8Text (k : String) : String := Target.nvptx.layoutLine ++
  "define ptx_kernel void @k8(i8 %0) {\n  br label %2\n\n2:\n  %3 = phi i8 [ " ++ k ++
  ", %1 ], [ %6, %5 ]\n  %4 = icmp slt i8 %3, %0\n  br i1 %4, label %5, label %7\n\n5:\n" ++
  "  %6 = add i8 %3, 1\n  br label %2\n\n7:\n  ret void\n}\n"

/-- The function `MojoProof.LLVM.parse` reads from `loop8Text`, with the start the constant `k`
(the `#guard` below checks it at `255` and `-1`), with the parser's ids: the parameter `%0` is 0,
the labels `%1`, `%2`, `%5` and `%7` are 1, 2, 4 and 7, and the registers `%3`, `%4` and `%6` are
5, 6 and 3. -/
def fn8 (k : Int) : Func :=
  { linkage := [], cconv := some "ptx_kernel", retAttrs := [], ret := .void, name := "k8",
    params := [⟨.int 8, [], some 0⟩], group := none,
    names := #["0", "1", "2", "6", "5", "3", "4", "7"],
    blocks := #[⟨1, #[], .br 2⟩,
      ⟨2, #[⟨some 5, .phi (.int 8) [(.int k, 1), (.loc 3, 4)], []⟩,
        ⟨some 6, .icmp .slt (.int 8) (.loc 5) (.loc 0), []⟩], .condBr (.loc 6) 4 7⟩,
      ⟨4, #[⟨some 3, .bin .add {} (.int 8) (.loc 5) (.int 1), []⟩], .br 2⟩,
      ⟨7, #[], .ret none⟩] }

-- the parser reads `fn8 255` and `fn8 (-1)` from the two spellings, and the importer's check
-- (`Module.check`) accepts both modules
#guard [("255", 255), ("-1", -1)].all fun (t, k) =>
  ((parse (loop8Text t).toUTF8).toOption.bind (·.funcs[0]?)) == some (fn8 k) &&
    ((parse (loop8Text t).toUTF8).toOption.bind fun m => (m.check "").toOption).isSome

/-- The counted loop of `fn8` at `%2`: the counter `%3` of width 8 from `-1` (from `%1`), its next
value `%6` (from `%5`), the step 1, the bound `%0`, the guard `%4` and its targets `%5` and
`%7`, at the parser's ids. -/
def inv8 : LoopInv := ⟨5, 8, -1, 1, 4, 3, 1, 0, 6, 4, 7⟩

/-- **The start at its width**: the counter `%3 : i8` of the loop read from text, written with the
start `255` and with `-1` (`fn8 255` and `fn8 (-1)`), is read as one loop, `inv8`, with the start
`-1`, the signed value of the word `255#8` both give. -/
theorem loop8_loop : LoopInv.ofHeader (fn8 255) 2 = some inv8 ∧
    LoopInv.ofHeader (fn8 (-1)) 2 = some inv8 := by
  decide +kernel

/-- The frame of `fn8 k` at the end of its preheader `%1` (position 0, before its `br label %2`),
with the bound `%0` holding `3#8` and no other register set. -/
def frame8 (k : Int) : Frame :=
  ⟨fn8 k, 1, 0, fun r => if r = 0 then some (.bits 8 3#8) else none, fun _ => none, [], none, [],
    [], []⟩

/-- **Round 0 at the word `255#8`, entered from the preheader**: for both spellings `255` and `-1`
of the start (`fn8 255` and `fn8 (-1)`), under `ctxN` on `mem0` (a `br`'s step reads no part of
the context's program), the thread of the one frame `frame8 k` steps once, by the
preheader's `br label %2`, to a frame of `fn8 k` at the header `%2` after its `phi` (position 1)
whose entry valuation is at round 0 of `inv8` with the bound `3#8`: the `phi` gives the counter
`%3` the word `255#8`, whose signed value `-1` is the start. -/
theorem loop8_round0 : ∀ k ∈ ([255, -1] : List Int), ∃ t', step ctxN ⟨[frame8 k], 0⟩ mem0 =
    .ok (.next t' mem0) ∧ ∃ f', t'.frames = [f'] ∧ f'.label = 2 ∧ f'.pc = 1 ∧
      inv8.AtRound (3#8) 0 (Valuation.entry ctxN t'.k mem0 f') := by
  simp only [List.mem_cons, List.not_mem_nil, or_false]
  rintro k (rfl | rfl) <;>
    exact ⟨_, rfl, _, rfl, rfl, rfl, 255#8, rfl, rfl, by decide, by decide⟩

/-- A counted loop at width 8 from 126 with step 2, its counter register 0 and its bound
register 1. -/
def wrap8 : LoopInv := ⟨0, 8, 126, 0, 0, 0, 2, 1, 0, 0, 0⟩

/-- **The step wraps where the bound does not fit**, by `decide`: at width 8 the guard holds at
round 0 of `wrap8` (126 is below the signed bound 127), the counter's next word `126 + 2` is
-128, not `126 + 1 * 2`, and `rounds_iter`'s premise `hfit` (`y + c ≤ 2 ^ (w - 1)`: 129 ≤ 128)
fails. -/
theorem wrap8_words : (126#8).toInt < (127#8).toInt ∧ (126#8 + BitVec.ofNat 8 2).toInt = -128 ∧
    (126#8 + BitVec.ofNat 8 2).toInt ≠ wrap8.lo + 1 * wrap8.c ∧
    ¬ (127#8).toInt + (wrap8.c : Int) ≤ 2 ^ (wrap8.w - 1) := by
  decide

/-- **Without `hfit` the interval's conclusion fails**: for every valuation whose counter holds
the word one round of `wrap8` steps it to, `126 + 2 = -128` (the guard true below the bound 127,
`wrap8_words`), that valuation is not at round 1 (`AtRound` asks the signed value
`126 + 1 * 2 = 128`), the conclusion `LoopInv.rounds_iter` and `LoopInv.AtRound.step` give with
their premise `hfit`. -/
theorem wrap8_not_round1 (W : Valuation)
    (hx : W.regs 0 = some (.bits 8 (126#8 + BitVec.ofNat 8 2))) : ¬ wrap8.AtRound (127#8) 1 W := by
  rintro ⟨x, h1, -, h2, -⟩
  have e : x = 126#8 + BitVec.ofNat 8 2 :=
    eq_of_heq (Val.bits.inj (Option.some.inj (h1.symm.trans hx))).2
  subst e
  revert h2
  decide

/-- **The interval at the naive loop's rounds**: for every loop path `(h, ds, S) :: B` whose
rounds step the counter `%47` by 1 and keep the bound `%16` (`naiveInv.RoundStep`), every bound
value `y`, trip count `n` and valuation `V` with `%47 = 0` and `%16 = y`, if every valuation at
round `j < n` has the round's premises, each round `j < n` runs with `%47`'s signed value `j` in
`0 ≤ j < y` (`LoopInv.rounds`, `LoopInv.fit_one`). The premise `hR` is over every valuation at
`AtRound`; `naive_interval` meets the premises at the iterates instead. -/
theorem naive_rounds {contract : Bool} {h p : Nat} {ds : List Cond} {S : Summary}
    {B : List (Nat × List Cond × Summary)} {y : BitVec 64}
    (hS : naiveInv.RoundStep (Valuation.roundWith contract h S B) (RoundWith contract h p ds S B))
    {n : Nat} {V : Valuation} (h0 : naiveInv.AtRound y 0 V)
    (hR : ∀ j < n, ∀ W, naiveInv.AtRound y j W → RoundWith contract h p ds S B W) :
    ∀ j < n, ∃ x : BitVec 64, ((Valuation.roundWith contract h S B)^[j] V).regs (idx "47") =
      some (.bits 64 x) ∧ 0 ≤ x.toInt ∧ x.toInt < y.toInt ∧ x.toInt = j := by
  intro j hj
  obtain ⟨x, hx, hl, hy, he⟩ := ((naiveInv.rounds (LoopInv.fit_one y) hS h0 hR).1 j hj).2
  exact ⟨x, hx, hl, hy, by simpa [naiveInv] using he⟩

/-- **A thread through the naive loop's rounds**: for every flag, context of `naive`'s program,
loop path `(%46, ds, S) :: B` that `coversPathAt alloca contract` accepts from position `p` and
whose rounds step the counter `%47` by 1 and keep the bound `%16` (`naiveInv.RoundStep`), bound
value `y` and trip count `n`, a thread whose innermost frame `f` is at `%46`'s position `p` in
`naive`'s function with `%47 = 0` and `%16 = y` at its entry valuation, if every valuation at
round `j < n` has the round's premises, steps to `%46` again in a frame in front of `f`'s caller
frames whose entry valuation has `%47`'s signed value `n` and `%16 = y` (`LoopInv.sound_loop`,
`LoopInv.fit_one`). The premise `hR` is over every valuation at `AtRound`, as `naive_rounds`'s. -/
theorem naive_thread {alloca contract : Bool} {c : Ctx} (hP : c.prog = naive.prog)
    {rest : List Frame} {p : Nat} {ds : List Cond} {S : Summary}
    {B : List (Nat × List Cond × Summary)}
    (hc : coversPathAt alloca contract naive.prog naive.fn_0 p
      ((naive.fn_0.b_3.label, ds, S) :: B) = true) {y : BitVec 64}
    (hS : naiveInv.RoundStep (Valuation.roundWith contract naive.fn_0.b_3.label S B)
      (RoundWith contract naive.fn_0.b_3.label p ds S B))
    (n : Nat) {t : Thread} {m : Mem} {f : Frame} (ht : t.frames = f :: rest)
    (hfn : f.fn = naive.fn_0) (hl : f.label = naive.fn_0.b_3.label) (hp : f.pc = p)
    (h0 : naiveInv.AtRound y 0 (Valuation.entry c t.k m f))
    (hR : ∀ j < n, ∀ W, naiveInv.AtRound y j W →
      RoundWith contract naive.fn_0.b_3.label p ds S B W) :
    ∃ t' m' f', Steps c t m t' m' ∧ t'.frames = f' :: rest ∧
      f'.label = naive.fn_0.b_3.label ∧ naiveInv.AtRound y n (Valuation.entry c t'.k m' f') := by
  obtain ⟨t', m', f', hs, ht', -, hl', -, -, -, hV⟩ :=
    LoopInv.sound_loop hP hc naiveInv (LoopInv.fit_one y) hS n ht hfn hl hp h0 hR
  exact ⟨t', m', f', hs, ht', hl', hV⟩

open MojoProofTest.SymNaive in
/-- `SymNaive.frameL` with the bound `%16 = K`: a frame of `naive` at `%46`'s position 2 with the
counter `%47 = 0`, the accumulator `%48 = 0.0`, the offsets `%26 = %37 = 0`, the inputs `%11` and
`%12` at `mem0`'s blocks 1 and 2 and the output `%40` at block 3. -/
def frameK (K : Nat) : Frame :=
  { frameL with regs := fun r => if r = idx "16" then some (.bits 64 (BitVec.ofNat 64 K))
      else frameL.regs r }

open MojoProofTest.SymNaive in
/-- **The rounds' premises and steps at the iterates**, by evaluation: for every `K ≤ 4` (`mem0`'s
inputs hold four cells), under `ctxN` on `mem0`, `frameK K`'s entry valuation holds the counter
`0` and the bound `K`, and at the `j`-th iterate of `naiveL`'s round with `fmul contract`
(`Valuation.roundWith true`) for every `j < K` the round's premises hold (`RoundWith true`), the
counter holds `j`, below `K`, and the bound `K`, and after the round the counter holds `j + 1`
and the bound `K`. -/
theorem naive_iter_facts : ∀ K < 5,
    (Valuation.entry ctxN 0 mem0 (frameK K)).regs naiveInv.i = some (.bits naiveInv.w 0) ∧
    (Valuation.entry ctxN 0 mem0 (frameK K)).regs naiveInv.b =
      some (.bits naiveInv.w (BitVec.ofNat 64 K)) ∧
    ∀ j < K,
      RoundWith true naiveL.h naiveL.p naiveL.dh naiveL.H naiveL.B
        ((Valuation.roundWith true naiveL.h naiveL.H naiveL.B)^[j]
          (Valuation.entry ctxN 0 mem0 (frameK K))) ∧
      ((Valuation.roundWith true naiveL.h naiveL.H naiveL.B)^[j]
          (Valuation.entry ctxN 0 mem0 (frameK K))).regs naiveInv.i =
        some (.bits naiveInv.w (BitVec.ofNat 64 j)) ∧
      ((Valuation.roundWith true naiveL.h naiveL.H naiveL.B)^[j]
          (Valuation.entry ctxN 0 mem0 (frameK K))).regs naiveInv.b =
        some (.bits naiveInv.w (BitVec.ofNat 64 K)) ∧
      (BitVec.ofNat 64 j).toInt < (BitVec.ofNat 64 K).toInt ∧
      (Valuation.roundWith true naiveL.h naiveL.H naiveL.B
          ((Valuation.roundWith true naiveL.h naiveL.H naiveL.B)^[j]
            (Valuation.entry ctxN 0 mem0 (frameK K)))).regs naiveInv.i =
        some (.bits naiveInv.w (BitVec.ofNat 64 j + BitVec.ofNat 64 naiveInv.c)) ∧
      (Valuation.roundWith true naiveL.h naiveL.H naiveL.B
          ((Valuation.roundWith true naiveL.h naiveL.H naiveL.B)^[j]
            (Valuation.entry ctxN 0 mem0 (frameK K)))).regs naiveInv.b =
        some (.bits naiveInv.w (BitVec.ofNat 64 K)) := by
  decide +kernel

open MojoProofTest.SymNaive in
/-- **The naive loop's interval at an actual run**: for every bound `K ≤ 4`, under `ctxN` on
`mem0`, the thread of the one frame `frameK K` steps through `K` rounds of `naiveL`'s loop path
`%46 → %50 → %52` with `fmul contract` back to a frame of `naive`'s function at `%46`'s position
2 whose entry valuation is at round `K` of `naiveInv` (the counter's signed value `K`, the bound
`K`), and at each round `j < K` the counter's signed value at the round's iterate is `j`, in
`0 ≤ j < K` (`LoopInv.sound_loop_iter` and `LoopInv.rounds_iter` with `naive_iter_facts`,
`LoopInv.roundStep_eq` and `SymNaive.naiveL_covers`). -/
theorem naive_interval (K : Nat) (hK : K ≤ 4) :
    (∃ t' m' f', Steps ctxN ⟨[frameK K], 0⟩ mem0 t' m' ∧ t'.frames = [f'] ∧
      f'.fn = naive.fn_0 ∧ f'.label = naive.fn_0.b_3.label ∧ f'.pc = 2 ∧
      naiveInv.AtRound (BitVec.ofNat 64 K) K (Valuation.entry ctxN t'.k m' f')) ∧
    ∀ j < K, ∃ x : BitVec 64, ((Valuation.roundWith true naiveL.h naiveL.H naiveL.B)^[j]
        (Valuation.entry ctxN 0 mem0 (frameK K))).regs (idx "47") = some (.bits 64 x) ∧
      0 ≤ x.toInt ∧ x.toInt < (BitVec.ofNat 64 K).toInt ∧ x.toInt = j := by
  obtain ⟨hi, hb, hit⟩ := naive_iter_facts K (by omega)
  have h0 : naiveInv.AtRound (BitVec.ofNat 64 K) 0 (Valuation.entry ctxN 0 mem0 (frameK K)) :=
    ⟨0, hi, hb, by decide, le_max_of_le_left (by decide)⟩
  have hS : ∀ j < K, naiveInv.RoundStep (Valuation.roundWith true naiveL.h naiveL.H naiveL.B)
      (· = (Valuation.roundWith true naiveL.h naiveL.H naiveL.B)^[j]
        (Valuation.entry ctxN 0 mem0 (frameK K))) := fun j hj =>
    have ⟨_, h1, h2, h3, h4, h5⟩ := hit j hj
    LoopInv.roundStep_eq h1 h2 h3 h4 h5
  have hR := fun j (hj : j < K) => (hit j hj).1
  obtain ⟨t', m', f', hs, ht', hfn, hl, hp, -, -, -, hA⟩ :=
    LoopInv.sound_loop_iter (contract := true) (c := ctxN) (t := ⟨[frameK K], 0⟩) (m := mem0)
      rfl naiveL_covers.2.1 naiveInv (LoopInv.fit_one _) K rfl rfl rfl rfl h0 hS hR
  refine ⟨⟨t', m', f', hs, ht', hfn, hl, hp, hA⟩, fun j hj' => ?_⟩
  obtain ⟨x, hx, hl, hy, he⟩ :=
    ((naiveInv.rounds_iter (LoopInv.fit_one _) h0 hS hR).1 j hj').2
  exact ⟨x, hx, hl, hy, by simpa [naiveInv] using he⟩

end MojoProofTest.LoopInv
