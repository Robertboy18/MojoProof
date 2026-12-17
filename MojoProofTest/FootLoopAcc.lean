import MojoProof.Kernels.FootLoopAcc
import MojoProofTest.FootLoop

/-!
# Tests of a counted loop's access at its counter

MojoProof/Kernels/FootLoopAcc.lean, on the contract-off naive matrix product's file
(`MojoProofTest.Nightly.naiveOffNew`, its one loop read by `MojoProofTest.FootLoop.offChain`):

* the path into the loop: its two buffer bases (registers 11 and 12) are parameters 1 and 2
  (`Kernel.bufParam`), and its two stride terms (registers 26 and 37, each a 32-bit `mul` by 768)
  are bounded (`Kernel.idxUb`, 32 bits, not exact) by the one guard the path takes, a `select i1
  c, true, d` taken false, which the `or` rule reads (`Kernel.orGuards`);
* the round's two loads (`Kernel.accLoop`): both read at the path's bounds of the start
  registers, as the reads of parameters 1 and 2, and read at given bounds 1000 and 2000 of
  registers 26 and 37 as the reads of parameters 1 and 2 with extents `(1000 + trip) * 4` and
  `(2000 + trip) * 4` bytes (4032 and 8032 at `trip = 8`);
* a written round whose index is register 26 plus the counter times 3: read with extent
  `(1000 + 3 * (trip - 1) + 1) * 4` (4088 at `trip = 8`); the counter times itself: read with
  the product of the bounds (sound, `(1000 + 7 * 7 + 1) * 4`); refused: the counter shifted
  left (no rule reads `shl`) and register 26 with no bound;
* refused as the index may be `poison` (`Kernel.loopWord`, after `Kernel.loopUb` read them at
  64 bits): the same index through an `add nsw`, which the reader read before it asked the
  index's definedness, and register 26 pinned at 16 bits, not its 32; refused by `Kernel.loopUb`,
  which bounds no such operand: a constant in register 26's place; refused by `Kernel.loopWord`:
  a `zext` of the 64-bit counter to 32 bits, a cast that does not widen;
* `Kernel.accLoop_lt` at one concrete valuation (the counter 5, register 26 1000, `trip = 8`):
  every premise proved, and its conclusion gives the index's word 1015 below the count;
  `Kernel.accLoop_word` there: every value of the index is a 64-bit word;
* `Kernel.accLoop_cell` at that valuation with register 11 the pointer to offset 0 of block 1,
  at arguments and a memory of one 4088-byte block that meet a footprint's precondition
  (`cellPre`, by `Kernel.Foot.pre?_sound`): every premise proved, and its conclusion gives the
  `getelementptr`'s value, the pointer to byte offset 4060 of block 1, below the extent 4088;
* the same start with register 26 `poison` (`strVp`): the pin holds of it, the pins' words do
  not, and the index is `poison`;
* `Kernel.retHead_path` and `Kernel.retHead_exit` on a two-block round whose last block exits
  with `phi`s, as the file's round's does;
* `Kernel.lastWith_flag` on a path whose last block has an `fmul contract` product, and the
  premise needed: the product in the first block changes the next block's entry with the flag;
  `Kernel.accLoop_lt_with` at one valuation with the flag on; `Kernel.accLoop_node_with` with
  the flag on at a path of one block that records a product (`Kernel.flagAgrees_noProds` by
  `rfl`) and exits with `ret`, its conclusion the pointer at byte offset 4060: the theorem's
  `hx` asks that no block of the path exit with `phi`s, so on a round it applies to the path
  with its last block's exit made `ret` (`Kernel.retHead_exit`), not to the round's own last
  block, which exits into the header's `phi`s; and the contracted builds' rounds
  (`MojoProofTest.FootLoop.devChain`'s and `mmaChain`'s) have their products in the round's last
  block only, so the theorems at either flag apply to them and `Valuation.lastWith_noProds` does
  not.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

namespace MojoProofTest.FootLoopAcc

open MojoProofTest.FootLoop

/-- `off`'s program. -/
def offP : Program := Nightly.naiveOffNew.prog
/-- `off`'s kernel. -/
def offFn : Func := Nightly.naiveOffNew.fn_0

/-- `off`'s loop: header block 47 (`%46`), counter register 50 (`%47`), `Kernel.sTrip 5 32`
rounds. -/
def offLoop : Kernel.FootLoop := ⟨47, 50, Kernel.sTrip 5 32⟩

#guard (match loopIn offFn offChain with | .ok L => L == offLoop | .error _ => false)
#guard offFn.names[26]? == some "26" && offFn.names[37]? == some "37" &&
  offFn.names[50]? == some "47" && offFn.names[11]? == some "11" && offFn.names[12]? == some "12"

/-- The loads of a path's blocks, each read by `Kernel.accLoop` at fuel 40 in its block's context
(the summaries `pre` before the path and the path's blocks to it, the latest first), at the
statement's type, space, alignment and `!invariant.load` flag; a load at another statement
`none`. -/
def loads (P : Program) (fn : Func) (L : Kernel.FootLoop) (w : Nat) (bases : List (Nat × Nat))
    (pins : List (Nat × Kernel.IdxBnd)) (gs : List (List Summary × SVal × Bool))
    (pre : List Summary) : List (Nat × List Cond × Summary) → List (Option Kernel.FootBuf)
  | [] => []
  | (_, _, S) :: rest =>
    S.effs.filterMap (fun x => match x with
      | .load lbl pc p => match fn.stmtAt lbl pc with
        | some ⟨_, .load false t (.mk (.ptr sp) _) al, md⟩ =>
          some (Kernel.accLoop P fn 40 L w bases pins gs (S :: pre)
            (md.any (·.1 == "invariant.load")) t sp al p)
        | _ => some none
      | _ => none) ++ loads P fn L w bases pins gs (S :: pre) rest

/-- The round of a chain's first loop, from its header. -/
def roundOf (C : LoopChain) : List (Nat × List Cond × Summary) :=
  match C.loops with
  | L :: _ => (L.h, L.dh, L.H) :: L.B
  | [] => []

/-- The context of a chain's path into its loop followed by its header (the latest first): the
context at which a register the path into the loop sets is read. -/
def entryCtx (C : LoopChain) : List Summary :=
  match C.loops with
  | L :: _ => L.H :: (((C.l, C.ds, C.S) :: C.E).map (·.2.2)).reverse
  | [] => []

/-- The conditions the path into a chain's loop takes, to its header (`Kernel.guardsTo`). -/
def entryGs (C : LoopChain) : List (List Summary × SVal × Bool) :=
  match C.loops with
  | L :: _ => Kernel.guardsTo [] [] L.h ((C.l, C.ds, C.S) :: C.E)
  | [] => []

/-- The conditions a chain's round takes at its header, to its next block. -/
def roundGs (C : LoopChain) : List (List Summary × SVal × Bool) :=
  match C.loops with
  | L :: _ => Kernel.guardsTo [] [] ((L.B.head?.map (·.1)).getD L.h) [(L.h, L.dh, L.H)]
  | [] => []

/-- The bounds `Kernel.idxUb` gives the registers `rs` after the path into the loop. -/
def entryPins (P : Program) (fn : Func) (C : LoopChain) (rs : List Nat) :
    List (Nat × Kernel.IdxBnd) :=
  rs.filterMap fun r => (Kernel.idxUb P fn 40 (entryGs C) 64 (entryCtx C) (.reg r)).map (r, ·)

/-- The buffer parameters `Kernel.bufParam` reads the registers `rs` as after the path into the
loop. -/
def entryBases (P : Program) (fn : Func) (C : LoopChain) (rs : List Nat) : List (Nat × Nat) :=
  rs.filterMap fun r => (Kernel.bufParam P.layout fn 40 (entryCtx C) (.reg r)).map (r, ·)

/-- Arguments with parameter 5 (the number of rounds' word, `K`) the 32-bit word `k`. -/
def argsK (k : Nat) : List Val := List.replicate 5 (.bits 64 0) ++ [.bits 32 (BitVec.ofNat 32 k)]

#guard offLoop.trip.eval (argsK 8) == 8

/-- The given bound 1000 of a 32-bit start register. -/
def pin1000 : Kernel.IdxBnd := ⟨.const 1000, 32, false, []⟩
/-- The given bound 2000 of a 32-bit start register. -/
def pin2000 : Kernel.IdxBnd := ⟨.const 2000, 32, false, []⟩

/-- Each load's parameter, extent at `argsK 8`, alignment and `!invariant.load` flag. -/
def brief (o : Option Kernel.FootBuf) : Option (Nat × Nat × Nat × Bool) :=
  o.map fun e => (e.param, e.extent.eval (argsK 8), e.align, e.inv)

-- The path into the loop: the bases are parameters 1 and 2; the stride terms are 32-bit `mul`s
-- by 768, bounded by the path's one guard, an `or` (`select`) taken false (`Kernel.orGuards`).
#guard (match offChain with
  | .ok C => entryBases offP offFn C [11, 12, 26, 37] == [(11, 1), (12, 2)] &&
      (entryPins offP offFn C [26, 37]).map (fun p => (p.1, p.2.width, p.2.exact)) ==
        [(26, 32, false), (37, 32, false)] &&
      [26, 37].all (fun r => match Kernel.nodeOf 40 (entryCtx C) (.reg r) with
        | some (_, .bin .mul _ 32 _ (.int 32 768)) => true
        | _ => false) &&
      (match entryGs C with
        | [g] => (match Kernel.nodeOf 40 g.1 g.2.1 with
          | some (_, .select (.int 1) _ (.int 1 1) _) => !g.2.2
          | _ => false)
        | _ => false)
  | .error _ => false)

-- The round's two loads at the path's bounds of the start registers: parameters 1 and 2.
#guard (match offChain with
  | .ok C => (loads offP offFn offLoop 64 (entryBases offP offFn C [11, 12])
      (entryPins offP offFn C [26, 37]) (roundGs C) [] (roundOf C)).map brief ==
        [some (1, 32, 4, true), some (2, 32, 4, true)]
  | .error _ => false)

-- At given bounds 1000 and 2000 of registers 26 and 37: the reads of parameters 1 and 2, with
-- extents `(1000 + 8) * 4` and `(2000 + 8) * 4` at 8 rounds.
#guard (match offChain with
  | .ok C => (loads offP offFn offLoop 64 (entryBases offP offFn C [11, 12])
      [(26, pin1000), (37, pin2000)] (roundGs C) [] (roundOf C)).map brief ==
        [some (1, 4032, 4, true), some (2, 8032, 4, true)]
  | .error _ => false)

-- The round's last block exits into the header's `phi`s (so the reader reads at
-- `Kernel.retHead`); the round's blocks before it exit without `phi`s.
#guard (match offChain with
  | .ok C => (match (roundOf C).getLast? with
      | some (_, _, S) => (match S.exit with | .phi .. => true | _ => false)
      | none => false) &&
      (roundOf C).dropLast.all (fun b => match b.2.2.exit with | .phi .. => false | _ => true)
  | .error _ => false)

#guard (match offFn.stmtAt 49 7, offFn.stmtAt 49 6 with
  | some ⟨_, .load false t (.mk (.ptr 0) _) (some 4), _⟩,
    some ⟨_, .gep _ s (.mk (.ptr 0) (.loc 11)) [_], _⟩ => t == Ty.fp .float && s == Ty.fp .float
  | _, _ => false)

/-- A written round's one block: the counter (register 50) truncated to 32 bits, `op` with `b`,
plus register 26, sign-extended to 64 bits, the index of `getelementptr` 6 of block 49 on
register 11, loaded by load 7 of block 49; it returns. -/
def strS (op : BinOp) (b : SVal) : Summary :=
  { (default : Summary) with
    nodes := [.cast .trunc 32 (.reg 50), .bin op {} 32 (.node 0) b,
      .bin .add {} 32 (.reg 26) (.node 1), .cast .sext 64 (.node 2), .gep 49 6 (.reg 11) (.node 3)]
    effs := [.load 49 7 (.node 4)]
    exit := .ret }

/-- `Kernel.accLoop` on `off`'s loop at the block `S` alone, register 11 the base of parameter
1, the pins `pins` and no guard. -/
def acc (pins : List (Nat × Kernel.IdxBnd)) (S : Summary) : Option Kernel.FootBuf :=
  Kernel.accLoop offP offFn 40 offLoop 64 [(11, 1)] pins [] [S] true (.fp .float) 0 (some 4)
    (.node 4)

-- The counter times 3: `(1000 + 3 * 7 + 1) * 4` at 8 rounds.
#guard brief (acc [(26, pin1000)] (strS .mul (.int 32 3))) == some (1, 4088, 4, true)
-- The counter times itself: the product of the bounds, `(1000 + 7 * 7 + 1) * 4`.
#guard brief (acc [(26, pin1000)] (strS .mul (.node 0))) == some (1, 4200, 4, true)
-- Refused: the counter shifted left (no rule of `Kernel.idxNode` reads `shl`).
#guard (acc [(26, pin1000)] (strS .shl (.int 32 1))).isNone
-- Refused: register 26 with no bound.
#guard (acc [] (strS .mul (.int 32 3))).isNone

/-- `strS .mul (.int 32 3)` with its `add` marked `nsw` (`poison` on a signed overflow). -/
def strF : Summary :=
  { (default : Summary) with
    nodes := [.cast .trunc 32 (.reg 50), .bin .mul {} 32 (.node 0) (.int 32 3),
      .bin .add { nsw := true } 32 (.reg 26) (.node 1), .cast .sext 64 (.node 2),
      .gep 49 6 (.reg 11) (.node 3)]
    effs := [.load 49 7 (.node 4)]
    exit := .ret }

/-- `strS .mul (.int 32 3)` with a constant of statement 0 of block 49 (`SNode.constAt`, the
summary of a `poison` operand) in register 26's place: its `getelementptr` is node 5. -/
def strC : Summary :=
  { (default : Summary) with
    nodes := [.cast .trunc 32 (.reg 50), .bin .mul {} 32 (.node 0) (.int 32 3), .constAt 49 2 0,
      .bin .add {} 32 (.node 2) (.node 1), .cast .sext 64 (.node 3),
      .gep 49 6 (.reg 11) (.node 4)]
    effs := [.load 49 7 (.node 5)]
    exit := .ret }

-- Refused, as the index may be `poison` (`Kernel.loopWord`): through an `add nsw` (read, before
-- the reader asked the index's definedness, as the counter times 3 is: `(1, 4088, 4, true)`),
-- and with register 26 pinned at 16 bits, not its 32. Refused by `Kernel.loopUb`, which bounds
-- no such operand: a constant in register 26's place.
#guard (acc [(26, pin1000)] strF).isNone
#guard (Kernel.accLoop offP offFn 40 offLoop 64 [(11, 1)] [(26, pin1000)] [] [strC] true
  (.fp .float) 0 (some 4) (.node 5)).isNone
#guard (acc [(26, ⟨.const 1000, 16, false, []⟩)] (strS .mul (.int 32 3))).isNone

/-- `strS .mul (.int 32 3)` with its first node a `zext` of the 64-bit counter to 32 bits, a cast
that does not widen, which the LangRef does not define ("'zext' Instruction", Arguments). -/
def strZ : Summary :=
  { (default : Summary) with
    nodes := [.cast .zext 32 (.reg 50), .bin .mul {} 32 (.node 0) (.int 32 3),
      .bin .add {} 32 (.reg 26) (.node 1), .cast .sext 64 (.node 2), .gep 49 6 (.reg 11) (.node 3)]
    effs := [.load 49 7 (.node 4)]
    exit := .ret }

-- Refused by `Kernel.loopWord`: the `zext` from 64 to 32 bits (the counter's `trunc` there and
-- the `sext` from 32 to 64 bits are read, as above).
#guard (acc [(26, pin1000)] strZ).isNone

-- Which check refuses each: `Kernel.loopUb`'s width at the `getelementptr`'s index, 64 for the
-- `add nsw` and the 16-bit pin (so `Kernel.loopWord` refuses them), none for the constant.
#guard
  let ub (pins : List (Nat × Kernel.IdxBnd)) (S : Summary) (p : SVal) : Option Nat :=
    match Kernel.gepOf offP offFn 40 (Kernel.retHead [S]) (.fp .float) 0 (some 4) p with
    | some (ctx₁, _, _, _, idx, _, _, _) =>
      (Kernel.loopUb offP offFn 40 ((offLoop.ctr, Kernel.ctrBnd offLoop 64) :: pins) [] 64 ctx₁
        idx).map (·.width)
    | none => none
  ub [(26, pin1000)] strF (.node 4) == some 64 && ub [(26, pin1000)] strC (.node 5) == none &&
    ub [(26, ⟨.const 1000, 16, false, []⟩)] (strS .mul (.int 32 3)) (.node 4) == some 64

/-- The access of the counter times 3. -/
def strE : Kernel.FootBuf :=
  match acc [(26, pin1000)] (strS .mul (.int 32 3)) with
  | some e => e
  | none => ⟨0, .const 0, 1, false, false, 0, false, none⟩

/-- The reader gives `strE` at the counter times 3. By evaluation. -/
theorem str_acc : acc [(26, pin1000)] (strS .mul (.int 32 3)) = some strE := by decide +kernel

/-- A start valuation of the written round: the counter (register 50) is 5 and register 26 is
1000, at `off`'s program and kernel; no other register has a value. -/
def strV : Valuation :=
  ⟨⟨offP, fun _ => none, ⟨fun _ _ => 0, 0⟩, ⟨0, 0⟩, id, id⟩, offFn, 0, {},
    fun r => if r = 50 then some (.bits 64 5) else if r = 26 then some (.bits 32 1000) else none,
    fun _ => none⟩

/-- **`Kernel.accLoop_lt` at one valuation**: at `strV` (the counter 5 below 8 rounds, register 26
1000 within its bound), every premise holds, and the index of the round's `getelementptr`, the
64-bit word `1000 + 3 * 5 = 1015`, is below the access's count. A test of the general theorem
at one valuation, not a kernel theorem. -/
theorem str_lt : ∃ cnt, strE.extent = .mul cnt (.const 4) ∧ 1015 < cnt.eval (argsK 8) := by
  have hreg : ∀ r q w, Kernel.paramOf offFn r = some q →
      (offFn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), strV.regs r = some (.bits w' b) →
        (argsK 8)[q]? = some (.bits w' b) ∧ w' = w := by
    intro r q w hq _ w' b hr
    have h50 : Kernel.paramOf offFn 50 = none := by decide +kernel
    have h26 : Kernel.paramOf offFn 26 = none := by decide +kernel
    simp only [strV] at hr
    split_ifs at hr with h1 h2
    · subst h1; rw [h50] at hq; cases hq
    · subst h2; rw [h26] at hq; cases hq
  have hpin : ∀ r B, [(26, pin1000)].lookup r = some B → ∀ u, strV.regs r = some u →
      B.Ok (argsK 8) → B.Holds (argsK 8) u := by
    intro r B hl u hu _
    by_cases h : r = 26
    · subst h
      simp only [List.lookup, beq_self_eq_true, Option.some.injEq] at hl
      subst hl
      simp only [strV] at hu
      cases hu
      intro w b h
      cases h
      exact ⟨rfl, by decide, fun h => by cases h⟩
    · have hne : (r == 26) = false := beq_eq_false_iff_ne.2 h
      simp [List.lookup, hne] at hl
  obtain ⟨ctx₁, glbl, gpc, base, idx, cnt, res, fl, src, pv, ix, md, hn, hst, hex, -, -, -, hidx⟩ :=
    Kernel.accLoop_lt (V := strV) (l := 49) (ds := []) (S := strS .mul (.int 32 3)) (ps := [])
      (args := argsK 8) str_acc
      (by
        intro b hb x d e
        rw [List.mem_singleton] at hb
        subst hb
        intro h
        cases h)
      rfl rfl hreg (by simp) hpin (i := 5) (by decide +kernel) (by decide +kernel)
      (by decide +kernel)
  have hnd : Kernel.nodeOf 40 (Kernel.retHead [strS .mul (.int 32 3)]) (.node 4) =
      some ([strS .mul (.int 32 3)], .gep 49 6 (.reg 11) (.node 3)) := by decide +kernel
  rw [hnd, Option.some.injEq, Prod.mk.injEq, SNode.gep.injEq] at hn
  obtain ⟨rfl, rfl, rfl, rfl, rfl⟩ := hn
  have hs : (match offFn.stmtAt 49 6 with
      | some ⟨_, .gep _ s _ _, _⟩ => s
      | _ => .int 1) = Ty.fp .float := by decide +kernel
  rw [hst] at hs
  dsimp only at hs
  subst hs
  have hsz : offP.layout.size (.fp .float) = 4 := by decide +kernel
  rw [hsz] at hex
  have hv : (SVal.node 3).eval (strV.lastWith false 49 (strS .mul (.int 32 3)) []).1
      (vals (strV.lastWith false 49 (strS .mul (.int 32 3)) []).1
        (strV.lastWith false 49 (strS .mul (.int 32 3)) []).2.2.nodes) =
          .ok (.bits 64 (BitVec.ofNat 64 1015)) := by rfl
  obtain ⟨-, hlt⟩ := hidx [] (List.prefix_refl _) rfl 64 _ hv
  exact ⟨cnt, hex, by simpa using hlt⟩

/-- **`Kernel.accLoop_word` at one valuation**: at `strV` the counter's register holds a 64-bit
word and register 26 a 32-bit word, the widths of the counter and of `pin1000`, so every value of
the index of the round's `getelementptr` (node 3) is a 64-bit word. A test of the general theorem
at one valuation, not a kernel theorem. -/
theorem str_word : ∀ x, (SVal.node 3).eval (strV.lastWith false 49 (strS .mul (.int 32 3)) []).1
    (vals (strV.lastWith false 49 (strS .mul (.int 32 3)) []).1
      (strV.lastWith false 49 (strS .mul (.int 32 3)) []).2.2.nodes) = .ok x →
    ∃ b : BitVec 64, x = .bits 64 b := by
  intro x hv
  have hpw : ∀ r B, [(26, pin1000)].lookup r = some B → ∀ u, strV.regs r = some u →
      ∃ b : BitVec B.width, u = .bits B.width b := by
    intro r B hl u hu
    by_cases h : r = 26
    · subst h
      simp only [List.lookup, beq_self_eq_true, Option.some.injEq] at hl
      subst hl
      simp only [strV] at hu
      cases hu
      exact ⟨_, rfl⟩
    · have hne : (r == 26) = false := beq_eq_false_iff_ne.2 h
      simp [List.lookup, hne] at hl
  have hnd : Kernel.nodeOf 40 (Kernel.retHead [strS .mul (.int 32 3)]) (.node 4) =
      some ([strS .mul (.int 32 3)], .gep 49 6 (.reg 11) (.node 3)) := by decide +kernel
  exact Kernel.accLoop_word (V := strV) (l := 49) (ds := []) (S := strS .mul (.int 32 3))
    (ps := []) str_acc
    (by
      intro b hb x d e
      rw [List.mem_singleton] at hb
      subst hb
      intro h
      cases h)
    (i := 5) (by decide +kernel) hpw hnd (List.prefix_refl _) rfl hv

/-- `strV` with register 26 `poison`. -/
def strVp : Valuation :=
  ⟨⟨offP, fun _ => none, ⟨fun _ _ => 0, 0⟩, ⟨0, 0⟩, id, id⟩, offFn, 0, {},
    fun r => if r = 50 then some (.bits 64 5) else if r = 26 then some .poison else none,
    fun _ => none⟩

/-- **A round's start with register 26 `poison`**: at `strVp`, `pin1000` holds of register 26's
value (a bound asks nothing of a value that is no word), so `Kernel.accLoop_lt`'s premise `hpin`
is met; `Kernel.accLoop_word`'s premise that the pins' registers hold words is not; and the index
of the round's `getelementptr` is `poison` there, no word, of which the conclusions of
`Kernel.accLoop_lt` and `Kernel.accLoop_node` (at an index evaluated to a word) say nothing. -/
theorem strVp_poison : pin1000.Holds (argsK 8) .poison ∧
    ¬ (∀ r B, [(26, pin1000)].lookup r = some B → ∀ u, strVp.regs r = some u →
      ∃ b : BitVec B.width, u = .bits B.width b) ∧
    (SVal.node 3).eval (strVp.lastWith false 49 (strS .mul (.int 32 3)) []).1
      (vals (strVp.lastWith false 49 (strS .mul (.int 32 3)) []).1
        (strVp.lastWith false 49 (strS .mul (.int 32 3)) []).2.2.nodes) = .ok .poison := by
  refine ⟨fun _ _ h => (by cases h), fun h => ?_, (by rfl)⟩
  obtain ⟨b, hb⟩ := h 26 pin1000 rfl .poison rfl
  cases hb

/-- A block exiting into a header's `phi`s at the condition `x`, from `d` or `e`. -/
def phiS (x : SVal) (d e : Nat) : Summary := { (default : Summary) with exit := .phi x d e }

/-- A two-block round: `strS`'s block (block 49) followed by block 50, `S'`. -/
def twoRound (S' : Summary) : List (Nat × List Cond × Summary) :=
  (49, [], strS .mul (.int 32 3)) :: ([] ++ [(50, [], S')])

/-- **`Kernel.retHead_path` and `Kernel.retHead_exit` at a two-block round**, for every
valuation and every `phi` exit of its last block: `Kernel.retHead` of the round's context is the
context of the round with that exit made `ret`, and no block of that round exits with `phi`s. -/
example (V : Valuation) (x : SVal) (d e : Nat) :
    Kernel.retHead (((twoRound (phiS x d e)).map (·.2.2)).reverse) =
      ((twoRound { phiS x d e with exit := .ret }).map (·.2.2)).reverse ∧
    (∀ b ∈ twoRound { phiS x d e with exit := .ret }, ∀ x d e, b.2.2.exit ≠ .phi x d e) :=
  ⟨(Kernel.retHead_path V 49 [] _ [] 50 [] _).1,
    Kernel.retHead_exit 50 [] _ (by
      intro b hb x d e
      rw [List.mem_singleton] at hb
      subst hb
      exact Exit.noConfusion)⟩

/-- A block that sets register 60 to an `fmul contract` product of the 32-bit words 1 and 2 (the
operands `Valuation.afterWith true` reads for it) and returns. -/
def prodS : Summary :=
  { (default : Summary) with
    nodes := [.fbin .fmul { contract := true } .float 1 (.int 32 1) (.int 32 2)]
    regs := [(60, .node 0)]
    exit := .ret }

-- `prodS` records a product and `strS .mul (.int 32 3)` none: on the path of `strS`'s block and
-- then `prodS`'s, `Kernel.lastWith_flag` applies and `Valuation.lastWith_noProds`, which asks
-- it of every block, does not.
#guard !prodS.noProds && (strS .mul (.int 32 3)).noProds &&
  pathNoProds ([(50, [], prodS)] : List (Nat × List Cond × Summary)).dropLast &&
  !pathNoProds [(50, [], prodS)]

/-- **`Kernel.lastWith_flag` at one path**: block 49 (`strS .mul (.int 32 3)`) and then block 50
(`prodS`, with a product), from every valuation: the last block's entry is the same with and
without the flag. A test of the general theorem at one path. -/
theorem prod_last (V : Valuation) :
    V.lastWith true 49 (strS .mul (.int 32 3)) [(50, [], prodS)] =
      V.lastWith false 49 (strS .mul (.int 32 3)) [(50, [], prodS)] :=
  Kernel.lastWith_flag (ds := []) (by decide) (List.prefix_refl _) true

/-- **The premise of `Kernel.lastWith_flag` is needed**: with `prodS`'s block first, at `strV`,
the next block's entry has register 60's operands with the flag (the product's) and none
without it. -/
theorem prod_first :
    ((strV.lastWith true 50 prodS [(49, [], strS .mul (.int 32 3))]).1.prods 60).isSome = true ∧
      (strV.lastWith false 50 prodS [(49, [], strS .mul (.int 32 3))]).1.prods 60 = none :=
  ⟨by decide +kernel, by decide +kernel⟩

/-- **`Kernel.accLoop_lt_with` at one valuation, with the flag on**: at `strV`, on the path of
the written round's block and then `prodS`'s (a product in the last block), every premise
holds, and the index of the round's `getelementptr`, the 64-bit word `1000 + 3 * 5 = 1015` at
the entry with the flag, is below the access's count. A test of the general theorem at one
valuation, not a kernel theorem. -/
example : ∃ cnt, strE.extent = .mul cnt (.const 4) ∧ 1015 < cnt.eval (argsK 8) := by
  have hreg : ∀ r q w, Kernel.paramOf offFn r = some q →
      (offFn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), strV.regs r = some (.bits w' b) →
        (argsK 8)[q]? = some (.bits w' b) ∧ w' = w := by
    intro r q w hq _ w' b hr
    have h50 : Kernel.paramOf offFn 50 = none := by decide +kernel
    have h26 : Kernel.paramOf offFn 26 = none := by decide +kernel
    simp only [strV] at hr
    split_ifs at hr with h1 h2
    · subst h1; rw [h50] at hq; cases hq
    · subst h2; rw [h26] at hq; cases hq
  have hpin : ∀ r B, [(26, pin1000)].lookup r = some B → ∀ u, strV.regs r = some u →
      B.Ok (argsK 8) → B.Holds (argsK 8) u := by
    intro r B hl u hu _
    by_cases h : r = 26
    · subst h
      simp only [List.lookup, beq_self_eq_true, Option.some.injEq] at hl
      subst hl
      simp only [strV] at hu
      cases hu
      intro w b h
      cases h
      exact ⟨rfl, by decide, fun h => by cases h⟩
    · have hne : (r == 26) = false := beq_eq_false_iff_ne.2 h
      simp [List.lookup, hne] at hl
  obtain ⟨ctx₁, glbl, gpc, base, idx, cnt, res, fl, src, pv, ix, md, hn, hst, hex, -, -, -, hidx⟩ :=
    Kernel.accLoop_lt_with (V := strV) (l := 49) (ds := []) (S := strS .mul (.int 32 3))
      (ps := [(50, [], prodS)]) (args := argsK 8) str_acc true
      (Kernel.flagAgrees_noProds (ds := []) (by decide))
      (by
        intro b hb x d e
        simp only [List.mem_cons, List.not_mem_nil, or_false] at hb
        rcases hb with rfl | rfl <;> intro h <;> cases h)
      rfl rfl hreg (by simp) hpin (i := 5) (by decide +kernel) (by decide +kernel)
      (by decide +kernel)
  have hnd : Kernel.nodeOf 40 (Kernel.retHead [strS .mul (.int 32 3)]) (.node 4) =
      some ([strS .mul (.int 32 3)], .gep 49 6 (.reg 11) (.node 3)) := by decide +kernel
  rw [hnd, Option.some.injEq, Prod.mk.injEq, SNode.gep.injEq] at hn
  obtain ⟨rfl, rfl, rfl, rfl, rfl⟩ := hn
  have hs : (match offFn.stmtAt 49 6 with
      | some ⟨_, .gep _ s _ _, _⟩ => s
      | _ => .int 1) = Ty.fp .float := by decide +kernel
  rw [hst] at hs
  dsimp only at hs
  subst hs
  have hsz : offP.layout.size (.fp .float) = 4 := by decide +kernel
  rw [hsz] at hex
  have hv : (SVal.node 3).eval (strV.lastWith true 49 (strS .mul (.int 32 3)) []).1
      (vals (strV.lastWith true 49 (strS .mul (.int 32 3)) []).1
        (strV.lastWith true 49 (strS .mul (.int 32 3)) []).2.2.nodes) =
          .ok (.bits 64 (BitVec.ofNat 64 1015)) := by rfl
  obtain ⟨-, hlt⟩ := hidx [] (List.nil_prefix) rfl 64 _ hv
  exact ⟨cnt, hex, by simpa using hlt⟩

/-- Whether each loop of a chain has every block of its round (its header first) but the last
with no `fmul contract` product (`Kernel.lastWith_flag`'s premise on the round) and a product in
a block of its round (so `Valuation.lastWith_noProds`'s premise fails); `false` on an error. -/
def flagScope : Except String LoopChain → Bool
  | .ok C => C.loops.all fun L =>
    pathNoProds ((L.h, L.dh, L.H) :: L.B).dropLast && !pathNoProds L.B
  | .error _ => false

-- the contracted builds' rounds (`dev`'s, `mma`'s): products in the round's last block only
#guard flagScope devChain && flagScope mmaChain

/-- A `LayoutTensor` argument of `off`'s first three parameters (each `byval` of a struct whose
first field is a pointer and whose other fields are empty structs): the pointer to offset 0 of
block 1. -/
def cellTen : Val :=
  .agg [.ptr ⟨1, 0⟩, .agg [.agg [.agg [], .agg []], .agg [.agg [], .agg []]]]

/-- Arguments of `off`: its three tensors at block 1, its two 32-bit words 0 and the number of
rounds' word 8. -/
def cellArgs : List Val := [cellTen, cellTen, cellTen, .bits 32 0, .bits 32 0, .bits 32 8]

/-- A caller's memory: block 1, a live read-only global block (space 1) of 4088 data bytes 0 at
alignment 4, at address `1024 * 4` in space 1 and in the generic space. -/
def cellMem : Mem :=
  (({} : Mem).alloc offP.layout 1 4088 4 true true .all 1024 1024
    (List.replicate 4088 (.byte 0))).1

/-- A footprint of `strE` alone: no scalar, every launch, no map. -/
def cellF : Kernel.Foot := { bufs := [strE], scalars := [], launch := fun _ => true, maps := [] }

/-- **A caller of `cellF`**: `cellArgs` and `cellMem` meet every field of `Kernel.Foot.Pre`, by
`Kernel.Foot.pre?_sound` at the test `pre?` evaluated and `cellMem`'s `Mem.FreeAbove`. -/
theorem cellPre : cellF.Pre offFn offP.layout cellArgs cellMem :=
  Kernel.Foot.pre?_sound (Mem.alloc_freeAbove Mem.empty_freeAbove _ _ _ _ _ _ _ _ _)
    (by decide +kernel)

/-- `strV` at `cellMem`, with register 11 (the `getelementptr`'s base) the pointer to offset 0
of block 1, the block `cellArgs`'s parameter 1 names. -/
def strVc : Valuation :=
  { strV with mem := cellMem, regs := fun r => if r = 11 then some (.ptr ⟨1, 0⟩) else strV.regs r }

/-- The premise `hreg` at `strVc` and `cellArgs`: no register of `strVc` with a word is a
parameter's. -/
theorem strVc_reg : ∀ r q w, Kernel.paramOf offFn r = some q →
    (offFn.params[q]?.map (·.ty)) = some (.int w) →
    ∀ w' (b : BitVec w'), strVc.regs r = some (.bits w' b) →
      cellArgs[q]? = some (.bits w' b) ∧ w' = w := by
  intro r q w hq _ w' b hr
  have h50 : Kernel.paramOf offFn 50 = none := by decide +kernel
  have h26 : Kernel.paramOf offFn 26 = none := by decide +kernel
  simp only [strVc, strV] at hr
  split_ifs at hr with h1 h2 h3 <;> first
    | (subst h2; rw [h50] at hq; cases hq)
    | (subst h3; rw [h26] at hq; cases hq)
    | cases hr

/-- The premises `hpin` and `hpw` at `strVc` and `cellArgs`: register 26 holds the 32-bit word
1000, which `pin1000` bounds. -/
theorem strVc_pin : (∀ r B, [(26, pin1000)].lookup r = some B → ∀ u, strVc.regs r = some u →
      B.Ok cellArgs → B.Holds cellArgs u) ∧
    (∀ r B, [(26, pin1000)].lookup r = some B → ∀ u, strVc.regs r = some u →
      ∃ b : BitVec B.width, u = .bits B.width b) := by
  have hl : ∀ r B, [(26, pin1000)].lookup r = some B → ∀ u, strVc.regs r = some u →
      B = pin1000 ∧ u = .bits 32 1000 := by
    intro r B hl u hu
    by_cases h : r = 26
    · subst h
      simp only [List.lookup, beq_self_eq_true, Option.some.injEq] at hl
      simp only [strVc, strV] at hu
      cases hu
      exact ⟨hl.symm, rfl⟩
    · have hne : (r == 26) = false := beq_eq_false_iff_ne.2 h
      simp [List.lookup, hne] at hl
  refine ⟨fun r B hB u hu _ => ?_, fun r B hB u hu => ?_⟩
  · obtain ⟨rfl, rfl⟩ := hl r B hB u hu
    intro w b h
    cases h
    exact ⟨rfl, by decide, fun h => by cases h⟩
  · obtain ⟨rfl, rfl⟩ := hl r B hB u hu
    exact ⟨_, rfl⟩

/-- **`Kernel.accLoop_cell`'s pointer at one valuation**: at `strVc` (the counter 5, register 26
1000, register 11 the pointer to offset 0 of block 1), `cellArgs` and `cellMem`, every premise
holds, the index of the round's `getelementptr` is the 64-bit word 1015, and the theorem's
conclusion gives the node's value: the pointer to byte offset `1015 * 4 = 4060` of block 1, below
the access's extent (4088 at 8 rounds). A test of the general theorem at one valuation, not a
kernel theorem. -/
theorem cell_ptr :
    (SNode.gep 49 6 (.reg 11) (.node 3)).eval (strVc.lastWith false 49 (strS .mul (.int 32 3)) []).1
      (vals (strVc.lastWith false 49 (strS .mul (.int 32 3)) []).1
        (strVc.lastWith false 49 (strS .mul (.int 32 3)) []).2.2.nodes) = .ok (.ptr ⟨1, 4060⟩) ∧
      4060 < strE.extent.eval cellArgs := by
  obtain ⟨c, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hc, hn, hst, hcell⟩ :=
    Kernel.accLoop_cell (V := strVc) (l := 49) (ds := []) (S := strS .mul (.int 32 3)) (ps := [])
      (args := cellArgs) str_acc
      (by
        intro b hb x d e
        rw [List.mem_singleton] at hb
        subst hb
        intro h
        cases h)
      rfl rfl strVc_reg (by simp) strVc_pin.1 strVc_pin.2 (i := 5) (by decide +kernel)
      (by decide +kernel) cellPre (List.mem_singleton_self _) (.refl _)
  have hb : Kernel.argBlock offFn cellArgs strE.param = some 1 := by decide +kernel
  rw [hb, Option.some.injEq] at hc
  subst hc
  have hnd : Kernel.nodeOf 40 (Kernel.retHead [strS .mul (.int 32 3)]) (.node 4) =
      some ([strS .mul (.int 32 3)], .gep 49 6 (.reg 11) (.node 3)) := by decide +kernel
  rw [hnd, Option.some.injEq, Prod.mk.injEq, SNode.gep.injEq] at hn
  obtain ⟨rfl, rfl, rfl, rfl, rfl⟩ := hn
  have hs : (match offFn.stmtAt 49 6 with
      | some ⟨_, .gep _ s _ _, _⟩ => s
      | _ => .int 1) = Ty.fp .float := by decide +kernel
  rw [hst] at hs
  dsimp only at hs
  subst hs
  have hsz : offP.layout.size (.fp .float) = 4 := by decide +kernel
  have hv : (SVal.node 3).eval (strVc.lastWith false 49 (strS .mul (.int 32 3)) []).1
      (vals (strVc.lastWith false 49 (strS .mul (.int 32 3)) []).1
        (strVc.lastWith false 49 (strS .mul (.int 32 3)) []).2.2.nodes) =
          .ok (.bits 64 (BitVec.ofNat 64 1015)) := by rfl
  obtain ⟨b, hbx, hlt, hgep⟩ := hcell [] (List.prefix_refl _) rfl _ hv
  cases hbx
  rw [hsz] at hlt hgep
  exact ⟨hgep rfl (fun _ _ => rfl), hlt⟩

/-- info: 'MojoProofTest.FootLoopAcc.cell_ptr' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms cell_ptr

/-- `strS .mul (.int 32 3)` with an `fmul contract` product of the 32-bit words 1 and 2 after its
`getelementptr` (node 5), which sets register 60: a block that records a product. -/
def strP : Summary :=
  { strS .mul (.int 32 3) with
    nodes := (strS .mul (.int 32 3)).nodes ++
      [.fbin .fmul { contract := true } .float 1 (.int 32 1) (.int 32 2)]
    regs := [(60, .node 5)] }

/-- The reader gives `strE` at `strP` too. By evaluation. -/
theorem strP_acc : acc [(26, pin1000)] strP = some strE := by decide +kernel

-- `strP` records a product: on the path of its block alone the premise of
-- `Kernel.flagAgrees_noProds` holds (no block before the last), and the premise the theorem had
-- of the path's first block does not.
#guard !strP.noProds && pathNoProds ([(49, [], strP)] : List (Nat × List Cond × Summary)).dropLast

/-- **`Kernel.accLoop_node_with` at one valuation, with the flag on, on a path of one block with
a product**: at `strVc`, `cellArgs` and `cellMem`, on the path of `strP`'s block alone (which
exits with `ret`, so the premise `hx` holds), every premise holds (the path's premise by `rfl`),
and the theorem's conclusion at the entry with the flag gives the `getelementptr`'s value: the
pointer to byte offset 4060 of block 1, below the access's extent. A test of the general theorem
at one valuation, not a kernel theorem. -/
theorem prod_one :
    (SNode.gep 49 6 (.reg 11) (.node 3)).eval (strVc.lastWith true 49 strP []).1
      (vals (strVc.lastWith true 49 strP []).1 (strVc.lastWith true 49 strP []).2.2.nodes) =
        .ok (.ptr ⟨1, 4060⟩) ∧ 4060 < strE.extent.eval cellArgs := by
  obtain ⟨c, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hc, hn, hst, hq⟩ :=
    Kernel.accLoop_node_with (V := strVc) (l := 49) (ds := []) (S := strP) (ps := [])
      (args := cellArgs) strP_acc true (Kernel.flagAgrees_noProds (ds := []) rfl)
      (by
        intro b hb x d e
        rw [List.mem_singleton] at hb
        subst hb
        intro h
        cases h)
      rfl rfl strVc_reg (by simp) strVc_pin.1 (i := 5) (by decide +kernel) (by decide +kernel)
      cellPre (List.mem_singleton_self _)
  have hb : Kernel.argBlock offFn cellArgs strE.param = some 1 := by decide +kernel
  rw [hb, Option.some.injEq] at hc
  subst hc
  have hnd : Kernel.nodeOf 40 (Kernel.retHead [strP]) (.node 4) =
      some ([strP], .gep 49 6 (.reg 11) (.node 3)) := by decide +kernel
  rw [hnd, Option.some.injEq, Prod.mk.injEq, SNode.gep.injEq] at hn
  obtain ⟨rfl, rfl, rfl, rfl, rfl⟩ := hn
  have hs : (match offFn.stmtAt 49 6 with
      | some ⟨_, .gep _ s _ _, _⟩ => s
      | _ => .int 1) = Ty.fp .float := by decide +kernel
  rw [hst] at hs
  dsimp only at hs
  subst hs
  have hsz : offP.layout.size (.fp .float) = 4 := by decide +kernel
  have hv : (SVal.node 3).eval (strVc.lastWith true 49 strP []).1
      (vals (strVc.lastWith true 49 strP []).1 (strVc.lastWith true 49 strP []).2.2.nodes) =
        .ok (.bits 64 (BitVec.ofNat 64 1015)) := by rfl
  obtain ⟨-, hlt, hgep⟩ := hq [] (List.prefix_refl _) rfl 64 _ hv
  rw [hsz] at hlt hgep
  exact ⟨hgep rfl (fun _ _ => rfl), hlt⟩

/-- info: 'MojoProofTest.FootLoopAcc.prod_one' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms prod_one

end MojoProofTest.FootLoopAcc
