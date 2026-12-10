import MojoProof.Kernels.FootLoopAcc
import MojoProofTest.FootLoop

/-!
# Tests of a counted loop's access at its counter

MojoProof/Kernels/FootLoopAcc.lean, on the contract-off naive matrix product's file
(`MojoProofTest.Nightly.naiveOffNew`, its one loop read by `MojoProofTest.FootLoop.offChain`):

* the path into the loop: its two buffer bases (registers 11 and 12) are parameters 1 and 2
  (`Kernel.bufParam`), and its two stride terms (registers 26 and 37, each a 32-bit `mul` by 768)
  have no bound (`Kernel.idxUb` refuses them: the one guard the path takes is a `select i1 c,
  true, d` taken false, an `or`, which no guard rule reads);
* the round's two loads (`Kernel.accLoop`): refused at the file's bounds of the start registers
  (none), and read at given bounds 1000 and 2000 of registers 26 and 37 as the reads of
  parameters 1 and 2 with extents `(1000 + trip) * 4` and `(2000 + trip) * 4` bytes (4032 and
  8032 at `trip = 8`);
* a written round whose index is register 26 plus the counter times 3: read with extent
  `(1000 + 3 * (trip - 1) + 1) * 4` (4088 at `trip = 8`); the counter times itself: read with
  the product of the bounds (sound, `(1000 + 7 * 7 + 1) * 4`); refused: the counter shifted
  left (no rule reads `shl`) and register 26 with no bound;
* `Kernel.accLoop_lt` at one concrete valuation (the counter 5, register 26 1000, `trip = 8`):
  every premise proved, and its conclusion gives the index's word 1015 below the count;
* `Kernel.retHead_path` and `Kernel.retHead_exit` on a two-block round whose last block exits
  with `phi`s, as the file's round's does.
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
-- by 768 with no bound, the path's one guard a `select` taken false.
#guard (match offChain with
  | .ok C => entryBases offP offFn C [11, 12, 26, 37] == [(11, 1), (12, 2)] &&
      entryPins offP offFn C [26, 37] == [] &&
      [26, 37].all (fun r => match Kernel.nodeOf 40 (entryCtx C) (.reg r) with
        | some (_, .bin .mul _ 32 _ (.int 32 768)) => true
        | _ => false) &&
      (match entryGs C with
        | [g] => (match Kernel.nodeOf 40 g.1 g.2.1 with
          | some (_, .select (.int 1) _ (.int 1 1) _) => !g.2.2
          | _ => false)
        | _ => false)
  | .error _ => false)

-- The round's two loads: refused at the file's bounds of the start registers (none).
#guard (match offChain with
  | .ok C => (loads offP offFn offLoop 64 (entryBases offP offFn C [11, 12])
      (entryPins offP offFn C [26, 37]) (roundGs C) [] (roundOf C)).map brief == [none, none]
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

end MojoProofTest.FootLoopAcc
