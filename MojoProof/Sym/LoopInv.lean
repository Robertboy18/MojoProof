import MojoProof.Sym.Loop

/-!
# Counted loops: the interval of a header's counter

`LoopInv.ofHeader fn h` reads a counted loop at header `h` of function `fn`: a `phi` of an integer
type `iW` whose incoming values are an integer constant (from one block) and a register `%nx`
(from another), the header's `%g = icmp slt iW %i, %b` and its terminator
`br i1 %g, label %body, label %exit`, and the step `%nx = add iW %i, c` with a constant `c > 0`,
or `%nx = select i1 %e, iW %i, iW %a` with `%e = icmp eq iW %i, %b` and `%a = add iW %i, c` (the
form Mojo's counted `for` writes: in the body `%i < %b`, so `%e` is false and `%nx` is `%a`); the
`phi`'s two incoming blocks are distinct and the header has exactly two incoming edges, one from
each (the blocks' terminators' targets counted with multiplicity: a latch
`br i1 %c, label %h, label %h` is two edges), the latch, the block the register `%nx` comes from,
ends with a branch to the header, and the latch is reached from `%body` and not from `%exit`
without entering the header (`Func.reachOut`). It gives the counter `%i`, its width, the start
`lo` (the constant's signed value at width `W`, the word execution gives it), `c` and the bound
`%b` (`LoopInv`), or `none`.

The interval, for every program, function, loop path and valuation:

* `LoopInv.AtRound L y j W`: at valuation `W`, the counter holds a word `x` of the loop's width
  whose signed value is `lo + j * c` and at most the larger of `lo` and `y + (c - 1)`, and the
  bound holds `y`.
* `LoopInv.RoundStep L R Q`: what a round `R` of the loop path does, at every valuation whose
  round premises `Q` hold: the guard is true (the counter's signed value is below the bound's:
  the path goes into the body), the counter steps by `c` and the bound is kept.
* `LoopInv.toInt_step`: below the bound `y`, with `y + c` at most `2 ^ (w - 1)`, the step adds
  `c` to the counter's signed value (no wrap); `LoopInv.fit_one`: at `c = 1` this holds for every
  `y`.
* `LoopInv.roundStep_eq`: `RoundStep` at one valuation (`Q` its equality) from the counter's and
  the bound's words before and after the round, premises a concrete valuation meets by
  evaluation.
* `LoopInv.rounds_iter`: for a bound value `y` with the premise
  `hfit : y.toInt + L.c ≤ 2 ^ (L.w - 1)` (the bound's signed value plus the step at most
  `2 ^ (w - 1)`), from `AtRound L y 0` at `V`, with `RoundStep` and the round's premises at the
  iterates `R^[j] V` for `j < n` only, each round `j < n` runs with the counter's signed value
  `lo + j * c` in the interval `lo ≤ i < y`, and `AtRound L y n` holds after them
  (`Round.of_inv`).
  Without `hfit` the conclusion fails: at width 8 from 126 with step 2 and the bound 127 the guard
  holds and the step wraps to -128, which is not at round 1 (`wrap8_not_round1`,
  MojoProofTest/LoopInv.lean). `LoopInv.rounds` is its case at `RoundStep` over every valuation with
  the round's premises, and the premises at every valuation at `AtRound`, which a loop path whose
  premises read registers besides the counter and the bound does not meet.
* `LoopInv.sound_loop_iter`: for a bound value `y` with `hfit`, a thread at the header with
  `AtRound L y 0` at its entry valuation `E`, with `RoundStep` and the round's premises at the
  iterates from `E`, steps to the header again with `AtRound L y n` (`Block.sound_loop_inv`);
  `LoopInv.sound_loop` is its case at the premises over every valuation, as `LoopInv.rounds`.
  `LoopInv.AtRound.step`, `LoopInv.rounds` and `LoopInv.sound_loop` take `hfit` too.

`RoundStep` is a premise: this module does not derive it from the summaries of the loop path. The
reader's result names the registers `RoundStep` is about. Tests: MojoProofTest/LoopInv.lean.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- A counted loop at a header: the counter `i`, a register of a `phi` of type `i<w>` taking the
constant `lo` from block `pre` and register `next` from block `latch`, its step `c`, the bound
register `b`, the guard register `g` (`icmp slt i<w> %i, %b`) and the guard's targets `body`
(true) and `exit` (false). -/
structure LoopInv where
  /-- The loop from its counter, width, start, blocks, next register, step, bound, guard and
  targets. -/
  mk ::
  /-- The counter, the header `phi`'s register. -/
  i : Nat
  /-- The counter's width. -/
  w : Nat
  /-- The counter's start: the signed value at width `w` of the `phi`'s constant. -/
  lo : Int
  /-- The block the start comes from. -/
  pre : Nat
  /-- The block the next value comes from. -/
  latch : Nat
  /-- The register of the next value. -/
  next : Nat
  /-- The step. -/
  c : Nat
  /-- The bound register. -/
  b : Nat
  /-- The guard register. -/
  g : Nat
  /-- The guard's target when it is true. -/
  body : Nat
  /-- The guard's target when it is false. -/
  exit : Nat
  deriving DecidableEq, Repr

/-- The instruction of function `fn` whose result is register `r`: the first statement of `fn`,
in block order, with result `r`; `none` when there is none. -/
def _root_.MojoProof.LLVM.Func.instOf (fn : Func) (r : Nat) : Option Inst :=
  ((fn.blocks.toList.flatMap (·.stmts.toList)).find? (·.res == some r)).map (·.inst)

/-- The step `c` when register `a` of function `fn` is `add i<w> %i, c` with a constant `c > 0`
(any flags); `none` otherwise. -/
def LoopInv.addStep (fn : Func) (w i a : Nat) : Option Nat :=
  match fn.instOf a with
  | some (.bin .add _ (.int w') (.loc i') (.int c)) =>
    if w' == w && i' == i && 0 < c then some c.toNat else none
  | _ => none

/-- The step of the counter `i` (of width `w`, below the bound `b` in the body) to register
`nx` of function `fn`: `LoopInv.addStep` of `nx`, or of `a` when `nx` is
`select i1 %e, i<w> %i, i<w> %a` with `%e = icmp eq i<w> %i, %b`; `none` otherwise. -/
def LoopInv.stepOf (fn : Func) (w i b nx : Nat) : Option Nat :=
  (LoopInv.addStep fn w i nx).orElse fun _ =>
  match fn.instOf nx with
  | some (.select _ ⟨.int 1, .loc e⟩ ⟨.int w₁, .loc i₁⟩ ⟨.int w₂, .loc a⟩) =>
    match fn.instOf e with
    | some (.icmp .eq (.int w₃) (.loc i₂) (.loc b₂)) =>
      if w₁ == w && w₂ == w && w₃ == w && i₁ == i && i₂ == i && b₂ == b then
        LoopInv.addStep fn w i a
      else none
    | _ => none
  | _ => none

/-- The labels reached from the labels `s` of function `fn` by at most `n` edges (each block's
terminator's targets, `succs`, at the first block of its label) that enter no block labeled
`h`; `s` itself is kept. -/
def _root_.MojoProof.LLVM.Func.reachOut (fn : Func) (h : Nat) : Nat → List Nat → List Nat
  | 0, s => s
  | n + 1, s => fn.reachOut h n (s ++ s.flatMap fun u =>
      ((((fn.blocks.find? (·.label == u)).map (MojoProof.Sym.succs ·.term)).getD []).filter
        (· != h))).eraseDups

/-- **The counted loop at header `h` of function `fn`**, or `none`: the first block labeled `h` ends
with `br i1 %g, label %body, label %exit`; its statement `%g` is `icmp slt i<w> %i, %b` with `%b`
not `%i`; its statement `%i` is `phi i<w>` with two incoming values, an integer constant `k` from
block `pre` and a register `%nx` from block `latch`, in either order; the step from `%i` to `%nx` is
`c` (`LoopInv.stepOf`: `add i<w> %i, c` with `c > 0`, directly or behind `select (icmp eq %i, %b),
%i, …`); `pre` and `latch` differ and the edges into `h` are exactly two, one from a block labeled
`pre` and one from a block labeled `latch` (each target `h` of each block's terminator, `succs`,
counted once per occurrence: a `br i1` whose two targets are both `h` gives two edges, so the
`phi`'s incoming blocks are the header's predecessors, each by one edge), and the first block
labeled `latch` ends with a branch to `h`; and, within as many edges as `fn` has blocks and entering
no block labeled `h` (`Func.reachOut`), `latch` is reached from `body` and not from `exit`. The
start `lo` is `k`'s signed value at width `w` (`(BitVec.ofInt w k).toInt`, the word `Sem.evalV`
gives the constant). -/
def LoopInv.ofHeader (fn : Func) (h : Nat) : Option LoopInv := do
  let blk ← fn.blocks.find? (·.label == h)
  let .condBr (.loc g) body exit := blk.term | none
  let some (Inst.icmp .slt (.int w) (.loc i) (.loc b)) := (blk.stmts.find? (·.res == some g)).map
    (·.inst) | none
  let some (Inst.phi (.int w') inc) := (blk.stmts.find? (·.res == some i)).map (·.inst) | none
  let (lo, pre, nx, latch) ← match inc with
    | [(.int lo, pre), (.loc nx, latch)] => some (lo, pre, nx, latch)
    | [(.loc nx, latch), (.int lo, pre)] => some (lo, pre, nx, latch)
    | _ => none
  if w' != w || b == i then none
  let preds := fn.blocks.toList.flatMap fun p =>
    ((succs p.term).filter (· == h)).map fun _ => p.label
  if pre == latch || preds.length != 2 || !preds.contains pre || !preds.contains latch then none
  if ((fn.blocks.find? (·.label == latch)).map fun p => (succs p.term).contains h) != some true then
    none
  let c ← LoopInv.stepOf fn w i b nx
  if !(fn.reachOut h fn.blocks.size [body]).contains latch ||
    (fn.reachOut h fn.blocks.size [exit]).contains latch then none
  pure ⟨i, w, (BitVec.ofInt w lo).toInt, pre, latch, nx, c, b, g, body, exit⟩

/-- At valuation `W`, round `j` of loop `L` with bound value `y`: the counter `L.i` holds a word
`x` of width `L.w` whose signed value is `L.lo + j * L.c` and at most the larger of `L.lo` and
`y + (L.c - 1)`, and the bound `L.b` holds `y`. -/
def LoopInv.AtRound (L : LoopInv) (y : BitVec L.w) (j : Nat) (W : Valuation) : Prop :=
  ∃ x : BitVec L.w, W.regs L.i = some (.bits L.w x) ∧ W.regs L.b = some (.bits L.w y) ∧
    x.toInt = L.lo + j * L.c ∧ x.toInt ≤ max L.lo (y.toInt + (L.c - 1 : Nat))

/-- What a round `R` does to loop `L`'s registers at every valuation `W` whose round premises
`Q` hold and whose counter and bound hold words `x` and `y` of width `L.w`: the guard is true
(`x`'s signed value is below `y`'s), and after the round the counter holds `x + c` and the bound
`y`. -/
def LoopInv.RoundStep (L : LoopInv) (R : Valuation → Valuation) (Q : Valuation → Prop) : Prop :=
  ∀ W (x y : BitVec L.w), W.regs L.i = some (.bits L.w x) → W.regs L.b = some (.bits L.w y) →
    Q W → x.toInt < y.toInt ∧ (R W).regs L.i = some (.bits L.w (x + BitVec.ofNat L.w L.c)) ∧
      (R W).regs L.b = some (.bits L.w y)

/-- **The step does not wrap below the bound**: for every width `w`, step `c` and words `x` and
`y` of width `w`, if `x`'s signed value is below `y`'s and `y + c` is at most `2 ^ (w - 1)`,
then the signed value of `x + c` is `x`'s plus `c`. -/
theorem LoopInv.toInt_step {w c : Nat} {x y : BitVec w} (hg : x.toInt < y.toInt)
    (hfit : y.toInt + c ≤ 2 ^ (w - 1)) : (x + BitVec.ofNat w c).toInt = x.toInt + c := by
  rcases w with _ | w
  · simp [BitVec.toInt_zero_length] at hg
  rw [BitVec.toInt_add, BitVec.toInt_ofNat', Int.add_bmod_bmod]
  have hl := BitVec.le_toInt x
  have hp : (2 : Int) ^ (w + 1) = 2 * 2 ^ w := by rw [Int.pow_succ]; omega
  simp only [Nat.add_sub_cancel] at hl hfit
  apply Int.bmod_eq_of_le_mul_two <;> push_cast <;> omega

/-- At step 1 every bound fits: for every width `w` and word `y` of width `w`, `y + 1` is at most
`2 ^ (w - 1)` (`BitVec.toInt_lt`). -/
theorem LoopInv.fit_one {w : Nat} (y : BitVec w) : y.toInt + (1 : Nat) ≤ 2 ^ (w - 1) := by
  have := BitVec.toInt_lt (x := y)
  push_cast
  omega

/-- A round keeps `AtRound`: for every loop `L`, bound value `y` with `y + L.c` at most
`2 ^ (L.w - 1)`, round `R` and premises `Q` with `L.RoundStep R Q`, and valuation `W` at round `j`
whose premises hold, `R W` is at round `j + 1`, and `W`'s counter is in the interval
`L.lo ≤ x < y` with signed value `L.lo + j * L.c`. -/
theorem LoopInv.AtRound.step {L : LoopInv} {y : BitVec L.w} {R : Valuation → Valuation}
    {Q : Valuation → Prop} (hS : L.RoundStep R Q) (hfit : y.toInt + L.c ≤ 2 ^ (L.w - 1)) {j : Nat}
    {W : Valuation} (hW : L.AtRound y j W) (hQ : Q W) :
    L.AtRound y (j + 1) (R W) ∧ ∃ x : BitVec L.w, W.regs L.i = some (.bits L.w x) ∧
      L.lo ≤ x.toInt ∧ x.toInt < y.toInt ∧ x.toInt = L.lo + j * L.c := by
  obtain ⟨x, hx, hy, hj, _⟩ := hW
  obtain ⟨hg, hx', hy'⟩ := hS W x y hx hy hQ
  have he := LoopInv.toInt_step hg hfit
  have hjc : (0 : Int) ≤ j * L.c := by positivity
  refine ⟨⟨x + BitVec.ofNat L.w L.c, hx', hy', ?_, ?_⟩, x, hx, by omega, hg, hj⟩
  · rw [he, hj]; push_cast; ring
  · rw [he]
    rcases Nat.eq_zero_or_pos L.c with h0 | h0
    · simp only [h0, Nat.zero_sub, Nat.cast_zero, Int.add_zero] at *; omega
    · have : ((L.c - 1 : Nat) : Int) = L.c - 1 := by omega
      rw [this]; omega

/-- **A round's step at one valuation**: for every loop `L`, round `R`, valuation `W₀` and words
`x₀` and `y₀` of width `L.w`, if at `W₀` the counter holds `x₀` and the bound `y₀`, `x₀`'s signed
value is below `y₀`'s, and at `R W₀` the counter holds `x₀ + L.c` and the bound `y₀`, then
`L.RoundStep R` holds at the premises `(· = W₀)`. -/
theorem LoopInv.roundStep_eq {L : LoopInv} {R : Valuation → Valuation} {W₀ : Valuation}
    {x₀ y₀ : BitVec L.w} (hx : W₀.regs L.i = some (.bits L.w x₀))
    (hy : W₀.regs L.b = some (.bits L.w y₀)) (hg : x₀.toInt < y₀.toInt)
    (hx' : (R W₀).regs L.i = some (.bits L.w (x₀ + BitVec.ofNat L.w L.c)))
    (hy' : (R W₀).regs L.b = some (.bits L.w y₀)) : L.RoundStep R (· = W₀) := by
  rintro W x y h1 h2 rfl
  obtain rfl := eq_of_heq (Val.bits.inj (Option.some.inj (h1.symm.trans hx))).2
  obtain rfl := eq_of_heq (Val.bits.inj (Option.some.inj (h2.symm.trans hy))).2
  exact ⟨hg, hx', hy'⟩

/-- **The interval at the iterates of a round**: for every flag `contract`, loop `L`, bound value
`y` with `y + L.c` at most `2 ^ (L.w - 1)`, loop path `(h, ds, S) :: B`, trip count `n` and
valuation `V` at round 0, if for every `j < n` the `j`-th iterate `R^[j] V` of the round
`R = Valuation.roundWith contract h S B` has the round's premises (`RoundWith contract`) and the
round steps `L`'s registers there (`L.RoundStep R` at the premises `(· = R^[j] V)`), then each
round `j < n` runs from its premises with the counter's signed value `L.lo + j * L.c` in
`L.lo ≤ i < y`, and the valuation after the `n` rounds is at round `n` (`Round.of_inv`). -/
theorem LoopInv.rounds_iter {contract : Bool} {h p : Nat} {ds : List Cond} {S : Summary}
    {B : List (Nat × List Cond × Summary)} (L : LoopInv) {y : BitVec L.w}
    (hfit : y.toInt + L.c ≤ 2 ^ (L.w - 1)) {n : Nat} {V : Valuation} (h0 : L.AtRound y 0 V)
    (hS : ∀ j < n, L.RoundStep (Valuation.roundWith contract h S B)
      (· = (Valuation.roundWith contract h S B)^[j] V))
    (hR : ∀ j < n, RoundWith contract h p ds S B ((Valuation.roundWith contract h S B)^[j] V)) :
    (∀ j < n, RoundWith contract h p ds S B ((Valuation.roundWith contract h S B)^[j] V) ∧
      ∃ x : BitVec L.w, ((Valuation.roundWith contract h S B)^[j] V).regs L.i =
        some (.bits L.w x) ∧ L.lo ≤ x.toInt ∧ x.toInt < y.toInt ∧ x.toInt = L.lo + j * L.c) ∧
      L.AtRound y n ((Valuation.roundWith contract h S B)^[n] V) := by
  have hI : ∀ k ≤ n, ∀ j < k, ∀ W,
      W = (Valuation.roundWith contract h S B)^[j] V ∧ L.AtRound y j W →
      RoundWith contract h p ds S B W ∧
        (Valuation.roundWith contract h S B W = (Valuation.roundWith contract h S B)^[j + 1] V ∧
          L.AtRound y (j + 1) (Valuation.roundWith contract h S B W)) := by
    rintro k hk j hj W ⟨rfl, hW⟩
    exact ⟨hR j (by omega), (Function.iterate_succ_apply' _ _ _).symm,
      (LoopInv.AtRound.step (hS j (by omega)) hfit hW rfl).1⟩
  refine ⟨fun j hj => ?_, (Round.of_inv
    (fun j W => W = (Valuation.roundWith contract h S B)^[j] V ∧ L.AtRound y j W) ⟨rfl, h0⟩
    (hI n (Nat.le_refl n))).2.2⟩
  have hj' := (Round.of_inv (n := j)
    (fun j W => W = (Valuation.roundWith contract h S B)^[j] V ∧ L.AtRound y j W) ⟨rfl, h0⟩
    (hI j (by omega))).2.2
  exact ⟨hR j hj, (LoopInv.AtRound.step (hS j hj) hfit hj' rfl).2⟩

/-- **The interval at every round, from an invariant, with or without `fmul contract`**: for
every loop `L`, bound value `y` with `y + L.c` at most `2 ^ (L.w - 1)`, loop path
`(h, ds, S) :: B` whose rounds step `L`'s registers (`L.RoundStep` of `Valuation.roundWith contract`
at the round premises `RoundWith contract`), trip count `n` and valuation `V` at round 0, if every
valuation at round `j < n` has the round's premises, then each round `j < n` runs from its
premises with the counter's signed value `L.lo + j * L.c` in `L.lo ≤ i < y`, and the valuation
after the `n` rounds is at round `n` (`Round.of_inv`, `LoopInv.rounds_iter`). The premise `hR`
ranges over every valuation at `AtRound`, the function, context and other registers included;
`LoopInv.rounds_iter` takes the premises at the iterates from `V` only. -/
theorem LoopInv.rounds {contract : Bool} {h p : Nat} {ds : List Cond} {S : Summary}
    {B : List (Nat × List Cond × Summary)} (L : LoopInv) {y : BitVec L.w}
    (hfit : y.toInt + L.c ≤ 2 ^ (L.w - 1))
    (hS : L.RoundStep (Valuation.roundWith contract h S B) (RoundWith contract h p ds S B))
    {n : Nat} {V : Valuation} (h0 : L.AtRound y 0 V)
    (hR : ∀ j < n, ∀ W, L.AtRound y j W → RoundWith contract h p ds S B W) :
    (∀ j < n, RoundWith contract h p ds S B ((Valuation.roundWith contract h S B)^[j] V) ∧
      ∃ x : BitVec L.w, ((Valuation.roundWith contract h S B)^[j] V).regs L.i =
        some (.bits L.w x) ∧ L.lo ≤ x.toInt ∧ x.toInt < y.toInt ∧ x.toInt = L.lo + j * L.c) ∧
      L.AtRound y n ((Valuation.roundWith contract h S B)^[n] V) := by
  have hW := (Round.of_inv (fun j W => L.AtRound y j W) h0 fun j hj W hW =>
    ⟨hR j hj W hW, (LoopInv.AtRound.step hS hfit hW (hR j hj W hW)).1⟩).1
  refine L.rounds_iter hfit h0 (fun j hj W x y hx hy hQ => hS W x y hx hy ?_) hW
  obtain rfl : W = _ := hQ
  exact hW j hj

/-- **A thread through a counted loop's rounds at their iterates, with or without `alloca` and
`fmul contract`**: for every flag, program, function, context of the program, loop `L`, bound
value `y` with `y + L.c` at most `2 ^ (L.w - 1)`, loop path `(h, ds, S) :: B` that
`coversPathAt alloca contract` accepts from position `p`, and trip count `n`: take a thread whose
innermost frame `f` is at block `h`'s position `p` with its entry valuation `E` at round 0. If
for every `j < n` the `j`-th iterate `R^[j] E` of the round `R = Valuation.roundWith contract h S
B` has the round's premises (`RoundWith contract`) and the round steps `L`'s registers there
(`L.RoundStep R` at the premises `(· = R^[j] E)`), then the thread steps to `h`'s position `p`
again, in a frame of the function with some blocks (none with the flag `alloca` off) in front of
`f`'s `alloca` blocks, exactly those the memory reached adds, and `f`'s caller's register, whose
entry valuation is `R^[n] E` and at round `n` (`Block.sound_loop_inv`). -/
theorem LoopInv.sound_loop_iter {alloca contract : Bool} {P : Program} {fn : Func} {c : Ctx}
    (hP : c.prog = P) {rest : List Frame} {h p : Nat} {ds : List Cond} {S : Summary}
    {B : List (Nat × List Cond × Summary)}
    (hc : coversPathAt alloca contract P fn p ((h, ds, S) :: B) = true) (L : LoopInv)
    {y : BitVec L.w} (hfit : y.toInt + L.c ≤ 2 ^ (L.w - 1)) (n : Nat) {t : Thread} {m : Mem}
    {f : Frame} (ht : t.frames = f :: rest) (hfn : f.fn = fn) (hl : f.label = h) (hp : f.pc = p)
    (h0 : L.AtRound y 0 (Valuation.entry c t.k m f))
    (hS : ∀ j < n, L.RoundStep (Valuation.roundWith contract h S B)
      (· = (Valuation.roundWith contract h S B)^[j] (Valuation.entry c t.k m f)))
    (hR : ∀ j < n, RoundWith contract h p ds S B
      ((Valuation.roundWith contract h S B)^[j] (Valuation.entry c t.k m f))) :
    ∃ t' m' f', Steps c t m t' m' ∧ t'.frames = f' :: rest ∧ f'.fn = fn ∧ f'.label = h ∧
      f'.pc = p ∧ (∃ bs, f'.allocas = (bif alloca then bs else []) ++ f.allocas ∧
        m.Adds (bif alloca then bs else []) m') ∧
      f'.dest = f.dest ∧ Valuation.entry c t'.k m' f' =
        (Valuation.roundWith contract h S B)^[n] (Valuation.entry c t.k m f) ∧
      L.AtRound y n (Valuation.entry c t'.k m' f') := by
  obtain ⟨t', m', f', hs, ht', hfn', hl', hp', hal, hde, hE, hA⟩ :=
    Block.sound_loop_inv hP hc
      (fun j W => W = (Valuation.roundWith contract h S B)^[j] (Valuation.entry c t.k m f) ∧
        L.AtRound y j W) n ht hfn hl hp ⟨rfl, h0⟩ fun j hj W ⟨hW, hA⟩ => by
      subst hW
      exact ⟨hR j hj, (Function.iterate_succ_apply' _ _ _).symm,
        (LoopInv.AtRound.step (hS j hj) hfit hA rfl).1⟩
  exact ⟨t', m', f', hs, ht', hfn', hl', hp', hal, hde, hE, hA⟩

/-- **A thread through a counted loop's rounds keeps the interval, with or without `alloca` and
`fmul contract`**: for every flag, program, function, context of the program, loop `L`, bound
value `y` with `y + L.c` at most `2 ^ (L.w - 1)`, loop path `(h, ds, S) :: B` that
`coversPathAt alloca contract` accepts from position `p` and whose rounds step `L`'s registers
(`L.RoundStep`), and trip count `n`: a thread whose innermost frame `f` is at block `h`'s position
`p` with its entry valuation at round 0, if every valuation at round `j < n` has the round's
premises, steps to `h`'s position `p` again, in a frame of the function with some blocks (none
with the flag `alloca` off) in front of `f`'s `alloca` blocks, exactly those the memory reached
adds, and `f`'s caller's register, whose entry valuation is at round `n`
(`Block.sound_loop_inv`). The premise `hR` ranges over every valuation at `AtRound`, as
`LoopInv.rounds`'s; `LoopInv.sound_loop_iter` takes the premises at the iterates only. -/
theorem LoopInv.sound_loop {alloca contract : Bool} {P : Program} {fn : Func} {c : Ctx}
    (hP : c.prog = P) {rest : List Frame} {h p : Nat} {ds : List Cond} {S : Summary}
    {B : List (Nat × List Cond × Summary)}
    (hc : coversPathAt alloca contract P fn p ((h, ds, S) :: B) = true) (L : LoopInv)
    {y : BitVec L.w} (hfit : y.toInt + L.c ≤ 2 ^ (L.w - 1))
    (hS : L.RoundStep (Valuation.roundWith contract h S B) (RoundWith contract h p ds S B))
    (n : Nat) {t : Thread} {m : Mem} {f : Frame}
    (ht : t.frames = f :: rest) (hfn : f.fn = fn) (hl : f.label = h) (hp : f.pc = p)
    (h0 : L.AtRound y 0 (Valuation.entry c t.k m f))
    (hR : ∀ j < n, ∀ W, L.AtRound y j W → RoundWith contract h p ds S B W) :
    ∃ t' m' f', Steps c t m t' m' ∧ t'.frames = f' :: rest ∧ f'.fn = fn ∧ f'.label = h ∧
      f'.pc = p ∧ (∃ bs, f'.allocas = (bif alloca then bs else []) ++ f.allocas ∧
        m.Adds (bif alloca then bs else []) m') ∧
      f'.dest = f.dest ∧ L.AtRound y n (Valuation.entry c t'.k m' f') :=
  Block.sound_loop_inv hP hc (fun j W => L.AtRound y j W) n ht hfn hl hp h0
    fun j hj W hW => ⟨hR j hj W hW, (LoopInv.AtRound.step hS hfit hW (hR j hj W hW)).1⟩

end MojoProof.Sym
