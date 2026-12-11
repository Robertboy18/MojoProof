import MojoProof.Kernels.FootLoopJoin
import MojoProof.Kernels.FootRun
import MojoProofTest.FootTrip
import MojoProofTest.GemvLoop

/-!
# Tests of the counter and the pins at a counted loop's heads

MojoProof/Kernels/FootLoopJoin.lean at the contract-off naive matrix product's newer build
(`MojoProofTest.Nightly.naiveOffNew`, the build `off`), thread 0 of its launch on one thread at
`NaiveThread.argsN` (`K = 2`, the fixtures of MojoProofTest/FootLoopEval.lean and
MojoProofTest/FootTrip.lean). The path into the loop is block `%6` then block `%45`, whose exit
enters the header `%46` with `phi`s; the round is the header then block `%50`, whose exit goes back
to the header.

* `pinsO`: the pins `Kernel.idxUb` reads of registers 26 and 37 (`%26` and `%37`, the stride terms,
  each a 32-bit `mul` by 768) on the path with its last exit made `ret`, at the one guard the path
  takes (`Kernel.guardsTo`, read by the `or` rule): both 32 bits, not exact.
* `off_flag`: no block of the path but its last records an `fmul contract` product, so the flag
  agrees with the flag off on the path at either flag (`Kernel.flagAgrees_noProds`).
* `off_back_edge`: the round's edge leaves block `%50` (block 49) and enters the header `%46`
  (block 47), at the head of round 0.
* `off_pins_round`: `Kernel.loop_pins` at `n = 1`, every premise proved: at the head after one
  round the counter `%47` holds the word 1 and both pins' registers satisfy their pins and hold
  32-bit words; `off_head_regs`: both registers have values there.
* `hw_at`: both pins' words at the loop's entry from `Kernel.pins_hw`, at the footprint
  `Kernel.footOf` gives of no path and `Launch.one`, at every valuation of thread 0 (`hwO` and
  `hwR`); `off_word37`: `Kernel.wordWith` reads register 37 (built from the `y` special
  registers, `Kernel.sregOf`) at 32 bits. `hg_at`: the guard the path takes, at every valuation
  whose first block exits to the last (`hgO` and `hgR`).
* `offR_hr`: each round's guard, body edges, back edge and phis at the heads after zero and one
  rounds (the trip count at `argsN` is `K = 2`, `offR_trip`); `offR_R1`: `Kernel.loopOf_round` at
  `n = 1`; `offR_rounds`: `Kernel.loopOf_rounds`, both rounds; at the trip count the header
  leaves (`Kernel.loopOf_counter_args` at `n = 2`); `offX_dest`: `Kernel.loopOf_exit` at the head
  after both rounds, the header's exit going to the first block of the path out, its premises
  `ho` and `hon` decided (`offX_two`: the path out has two blocks after the header).
* `off_retLs`: `Kernel.loopOf_retLs` with the predicate on memories and the invariant both
  `True`: thread 0 at `memR` runs from its entry through both rounds to `ret` (`RetLsWith
  false`), the path out's first edge from `offX_dest`. A test of the theorem's plumbing, not of an
  invariant's step or of the memory the run leaves. A mutant: from the head after one round the
  path out is no `RetWith` (the header enters the round again).
* `off_cell_round`: `Kernel.accLoop_cell_ofRound` at `n = 1` and the round's first load `eR`
  (parameter 1), every premise proved (round 0 from `offR_rounds`, round 1's `offR_R1`), the run and
  the caller's precondition (`footR_pre`) at one memory `memR` (`NaiveThread.memN` with its input
  blocks read-only; the run `runR` beside `FootLoopEval.runO`): at the round from the head after
  one round (`V₁R`), the load's pointer is a one-index `getelementptr` whose index evaluates to a
  64-bit word with offset below `eR`'s extent at `argsN`, and whose value is the pointer into
  parameter 1's block at that offset. A mutant: round 2's premises fail (the header leaves).
* `footRB`: `footR` with the naive matrix product's bounds in the field `below` (`n ≤ 50257`,
  `K ≤ 768`, `m * 50257 < 2 ^ 31`); `footRB_below`: the bounds, and `m * 768 < 2 ^ 31` and
  `n * 768 < 2 ^ 31`, from every caller's precondition; `footRB_pre` and `argsN_below`: at
  `argsN` and `memR`; a mutant bound `K ≤ 1` fails `pre?` there.
* `loopA_dests`, `gemv_edge62`: `Sym.WalkWith.dests_last` on a round of four blocks after the
  header, gemv_kernel's loop through `%70` (MojoProofTest/GemvLoop.lean's `loopA`): the premise
  `hdB` of `Kernel.accLoop_cell_round` from the round's premises, and its edge from `%58` to
  `%60` at the premises of `GemvLoop.roundA_inv`. `off`'s round has one block after the header,
  where `hdB` asks nothing, so `off_cell_round` tests `hRn` and not its edges.
* `gemv_loopOf`: `Kernel.loopOf` refuses gemv_kernel (its block 6 is outside the checker's
  fragment), so `Kernel.loopOf_round` has no instance at `loopA`.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootLoopEval MojoProofTest.FootTrip

namespace MojoProofTest.FootLoopJoin

/-- `off`'s program (a notation, not a second definition of `Nightly.naiveOffNew.prog`). -/
local notation "offP" => Nightly.naiveOffNew.prog
/-- `off`'s kernel (a notation for `Nightly.naiveOffNew.fn_0`). -/
local notation "offFn" => Nightly.naiveOffNew.fn_0

/-- The last block of the path into `off`'s loop (block 45, `%45`). -/
def entL : Nat × List Cond × Summary := (offCF.1.E.getLast?).getD (0, [], default)

/-- The path into the loop is its first block then `entL` (the kernel decides it). -/
theorem off_C : offCF.1.E = [] ++ [(entL.1, entL.2.1, entL.2.2)] := by decide +kernel

/-- The context of the path into the loop, the latest first. -/
def ctxO : List Summary :=
  (((offCF.1.l, offCF.1.ds, offCF.1.S) :: ([] ++ [(entL.1, entL.2.1, entL.2.2)])).map
    (·.2.2)).reverse

/-- The guards the path takes to its last block (`Kernel.guardsTo`). -/
def gsO : List (List Summary × SVal × Bool) :=
  Kernel.guardsTo [] [] entL.1 [(offCF.1.l, offCF.1.ds, offCF.1.S)]

/-- The bound `Kernel.idxUb` reads of the operand the path's last block leaves in register `r`,
on the path with its last exit made `ret`. -/
def pinOf (r : Nat) : Option Kernel.IdxBnd :=
  Kernel.idxUb offP offFn 40 gsO 64 (Kernel.retHead ctxO) (Kernel.regOut entL.2.2 r)

/-- The pins of registers 26 and 37. -/
def pinsO : List (Nat × Kernel.IdxBnd) := [26, 37].filterMap fun r => (pinOf r).map (r, ·)

-- Both stride terms are pinned, at 32 bits, not exact; the one guard is taken false.
#guard pinsO.map (fun p => (p.1, p.2.width, p.2.exact)) == [(26, 32, false), (37, 32, false)]
#guard gsO.map (fun g => (g.1.length, g.2.2)) == [(1, false)]

/-- A property of every pair of a list holds of the pair `List.lookup` finds (`lookup_all` reads
the value alone): `List.lookup_eq_some_iff`. -/
theorem lookup_pair {α : Type} {p : Nat × α → Bool} {pins : List (Nat × α)} {r : Nat} {b : α}
    (ha : pins.all p = true) (hl : pins.lookup r = some b) : p (r, b) = true := by
  obtain ⟨l₁, l₂, rfl, -⟩ := List.lookup_eq_some_iff.1 hl
  exact List.all_eq_true.1 ha _ (by simp)

-- A value whose width test accepts `w` is a word of `w` bits (the test inlined).
example {w : Nat} {v : Except Fault Val}
    (h : (match v with | .ok (.bits w' _) => w' == w | _ => false) = true) :
    ∃ b : BitVec w, v = .ok (.bits w b) := by
  split at h
  · rename_i w' b
    obtain rfl : w' = w := beq_iff_eq.1 h
    exact ⟨b, rfl⟩
  · cases h

/-- The premise `hpe`: each pin is `Kernel.idxUb`'s bound of its operand. -/
theorem hpeO : ∀ r B, pinsO.lookup r = some B → Kernel.idxUb offP offFn 40 gsO 64
    (Kernel.retHead ctxO) (Kernel.regOut entL.2.2 r) = some B := fun _ _ hl =>
  of_decide_eq_true (lookup_pair (p := fun q => decide (pinOf q.1 = some q.2))
    (by decide +kernel) hl)

/-- **The pins' words from the reader at every valuation of `off`'s thread 0**: for every
valuation `V` of `off`'s program (`hP`) and kernel (`hfn`) in the environment of thread 0 of the
launch on one thread (`hE`), each pin's operand is a word of the pin's width at the last block's
entry. `Kernel.pins_hw` at the footprint `Kernel.footOf` gives `off` of no path, which admits
`Launch.one`, thread 0, no parameter's word asked, the path's blocks ordered, no loads asked, and
`Kernel.wordWith` reading both pins' operands (`%26` and `%37`) at 32 bits (the kernel decides
each). -/
theorem hw_at {V : Valuation} (hP : V.ctx.prog = offP) (hfn : V.fn = offFn)
    (hE : V.ctx.env = Launch.one.env 0) : ∀ r B, pinsO.lookup r = some B → ∃ b : BitVec B.width,
    (Kernel.regOut entL.2.2 r).eval
      (V.lastWith false offCF.1.l offCF.1.S ([] ++ [(entL.1, entL.2.1, entL.2.2)])).1
      (vals (V.lastWith false offCF.1.l offCF.1.S ([] ++ [(entL.1, entL.2.1, entL.2.2)])).1
        entL.2.2.nodes) = .ok (.bits B.width b) := by
  have hl : ((Kernel.footOf offP offFn []).map (·.launch Launch.one)) = some true := by
    decide +kernel
  match hF : Kernel.footOf offP offFn [] with
  | none => rw [hF] at hl; cases hl
  | some F =>
    rw [hF] at hl
    have ho : ∀ b ∈ (offCF.1.l, offCF.1.ds, offCF.1.S) :: ([] ++ [(entL.1, entL.2.1, entL.2.2)]),
        Kernel.ordered b.2.2 = true :=
      List.all_eq_true.1 (by decide +kernel)
    exact Kernel.pins_hw (L := Launch.one) (n := 0) (fuel := 40) (sc := []) (ld := false) hF
      (Option.some.inj hl) (by decide) (fun _ _ _ _ h => by simp at h) hP hfn hE 64
      (fun b hb x d e => Kernel.flat_dropLast off_E b (by rw [off_C]; simpa using hb) x d e) ho
      (fun h => absurd h Bool.false_ne_true)
      (fun _ _ hl => of_decide_eq_true (lookup_pair (p := fun q : Nat × Kernel.IdxBnd => decide
        (Kernel.wordWith offP offFn 40 [] false 64 (Kernel.retHead ctxO)
          (Kernel.regOut entL.2.2 q.1) = some q.2.width)) (by decide +kernel) hl))

/-- The premise `hw` at thread 0: each pin's operand is a word of the pin's width at the last
block's entry (`hw_at` at `VO`). -/
theorem hwO : ∀ r B, pinsO.lookup r = some B → ∃ b : BitVec B.width,
    (Kernel.regOut entL.2.2 r).eval
      (VO.lastWith false offCF.1.l offCF.1.S ([] ++ [(entL.1, entL.2.1, entL.2.2)])).1
      (vals (VO.lastWith false offCF.1.l offCF.1.S ([] ++ [(entL.1, entL.2.1, entL.2.2)])).1
        entL.2.2.nodes) = .ok (.bits B.width b) :=
  hw_at rfl rfl rfl

/-- **The guard the path into the loop takes, at every valuation whose first block exits to the
last**: for every valuation `V` at which the exit of the path's first block goes to its last
block (`hd`), the guard the path takes (`gsO`) is a word whose bit 0 is its polarity at the first
block (`Kernel.guardsTo_hg`). -/
theorem hg_at {V : Valuation}
    (hd : offCF.1.S.exit.dest V (vals V offCF.1.S.nodes) = some entL.1) : ∀ g ∈ gsO, ∃ ps₁,
    ps₁ <+: [] ++ [(entL.1, entL.2.1, { entL.2.2 with exit := .ret })] ∧
    g.1 = (((offCF.1.l, offCF.1.ds, offCF.1.S) :: ps₁).map (·.2.2)).reverse ∧
    ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false offCF.1.l offCF.1.S ps₁).1
      (vals (V.lastWith false offCF.1.l offCF.1.S ps₁).1
        (V.lastWith false offCF.1.l offCF.1.S ps₁).2.2.nodes) = .ok (.bits w c) ∧
      c.getLsbD 0 = g.2.2 := by
  unfold gsO
  refine Kernel.guardsTo_hg (V := V) (ds := offCF.1.ds) (fun qs y h => ?_) rfl
  match qs, h with
  | [], h =>
    obtain ⟨rfl, -⟩ := List.cons_prefix_cons.1 h
    exact hd
  | _ :: _, h => exact absurd h.length_le (by simp)

/-- The premise `hg` at thread 0: `hg_at` at `VO` (the first block's exit goes to the last
block, the kernel decides it). -/
theorem hgO : ∀ g ∈ gsO, ∃ ps₁,
    ps₁ <+: [] ++ [(entL.1, entL.2.1, { entL.2.2 with exit := .ret })] ∧
    g.1 = (((offCF.1.l, offCF.1.ds, offCF.1.S) :: ps₁).map (·.2.2)).reverse ∧
    ∃ w, ∃ c : BitVec w, g.2.1.eval (VO.lastWith false offCF.1.l offCF.1.S ps₁).1
      (vals (VO.lastWith false offCF.1.l offCF.1.S ps₁).1
        (VO.lastWith false offCF.1.l offCF.1.S ps₁).2.2.nodes) = .ok (.bits w c) ∧
      c.getLsbD 0 = g.2.2 :=
  hg_at (by decide +kernel)

/-- **The flag agrees on `off`'s path into its loop at either flag**: no block of the path but
its last records an `fmul contract` product (`pathNoProds` of its `dropLast`, the kernel decides
it), so `Kernel.flagAgrees_noProds`. -/
theorem off_flag (c : Bool) : Kernel.FlagAgrees c VO offCF.1.l offCF.1.S offCF.1.E :=
  Kernel.flagAgrees_noProds (ds := offCF.1.ds) (by decide +kernel)

/-- The rounds keep both pins' registers (the kernel decides it). -/
theorem hkO : Kernel.pinsKept offFn offL.H offL.B pinsO = true := by decide +kernel

/-- **The round's back edge at the head of round 0**: the round `offL.H :: offL.B` from `V₀O`
(`off_R0`, an `EdgeWith` from the header to the header) has its last block `%50` (block 49), whose
exit goes to the header `%46` (block 47, `offL.h`). -/
theorem off_back_edge : offL.h = 47 ∧ (offFn).names[47]? = some "46" ∧
    (V₀O.lastWith false offL.h offL.H offL.B).2.1 = 49 ∧ (offFn).names[49]? = some "50" ∧
    (V₀O.lastWith false offL.h offL.H offL.B).2.2.exit.dest
      (V₀O.lastWith false offL.h offL.H offL.B).1
      (vals (V₀O.lastWith false offL.h offL.H offL.B).1
        (V₀O.lastWith false offL.h offL.H offL.B).2.2.nodes) = some offL.h := by
  have he := off_R0.1
  unfold RoundWith EdgeWith at he
  exact ⟨by decide +kernel, by decide +kernel, by decide +kernel, by decide +kernel, he.2.1⟩

/-- **The join at `off`'s launch, after one round**: `Kernel.loop_pins` at thread 0 of the launch
on one thread at `NaiveThread.argsN`, `n = 1`, the pins `pinsO`, every premise proved (`off_loopOf`,
`off_loops`, `off_B`, `off_E`, `off_A`, `off_in`, `off_R0` for the round over the back edge of
`off_back_edge`, `off_C`, `hgO`, `hpeO`, `hwO`, `off_flag`, `hkO`): at the head after one round
(the second head, reached over the edge from block `%50` into the header `%46`) the counter `%47`
holds the word 1 of 64 bits, and each pin's register (26 and 37), if it holds a value,
satisfies its pin under its obligations and holds a word of its width; that both hold values is
`off_head_regs`. -/
theorem off_pins_round :
    ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀O).regs offCF.2.ctr =
      some (.bits 64 (BitVec.ofNat 64 1)) ∧
    (∀ r B, pinsO.lookup r = some B → ∀ u,
      ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀O).regs r = some u →
        B.Ok NaiveThread.argsN → B.Holds NaiveThread.argsN u) ∧
    (∀ r B, pinsO.lookup r = some B → ∀ u,
      ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀O).regs r = some u →
        ∃ b : BitVec B.width, u = .bits B.width b) := by
  have h := Kernel.loop_pins off_loopOf off_loops rfl rfl off_B off_E off_A off_in.1 off_in.2 1
    (fun i hi => by
      obtain rfl : i = 0 := by omega
      exact off_R0)
    off_C hgO hpeO hwO (off_flag false) hkO
  exact ⟨h.1.2.2.1, h.2.1, h.2.2⟩

/-- Both pins' registers have values at the head after one round (the kernel evaluates them), so
`off_pins_round`'s pins speak of values. -/
theorem off_head_regs :
    (((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀O).regs 26).isSome = true ∧
    (((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀O).regs 37).isSome = true := by
  decide +kernel

-- Register 26's word alone at `VO`, the pin list filtered to register 26: from `hwO`, each pin
-- of the filtered list being a pin of `pinsO` (the kernel decides it).
example : ∀ r B, (pinsO.filter (·.1 == 26)).lookup r = some B → ∃ b : BitVec B.width,
    (Kernel.regOut entL.2.2 r).eval
      (VO.lastWith false offCF.1.l offCF.1.S ([] ++ [(entL.1, entL.2.1, entL.2.2)])).1
      (vals (VO.lastWith false offCF.1.l offCF.1.S ([] ++ [(entL.1, entL.2.1, entL.2.2)])).1
        entL.2.2.nodes) = .ok (.bits B.width b) := fun r B hl =>
  hwO r B (of_decide_eq_true (lookup_pair (p := fun q : Nat × Kernel.IdxBnd =>
    decide (pinsO.lookup q.1 = some q.2)) (by decide +kernel) hl))

/-- **`Kernel.wordWith` reads register 37's operand at 32 bits** (`%37`, from `ctaid.y`, `ntid.y`
and `tid.y`, the special registers `Kernel.sregOf` reads at `y`), as `hw_at` uses (the kernel
decides it). -/
theorem off_word37 : Kernel.wordWith offP offFn 40 [] false 64 (Kernel.retHead ctxO)
    (Kernel.regOut entL.2.2 37) = some 32 := by decide +kernel

/-- The round's last block (block 49, `%50`). -/
def rB : Nat × List Cond × Summary := (offL.B.head?).getD (0, [], default)

/-- The round from the head after one round, its last exit made `ret` (the cell's path). -/
def rq : List (Nat × List Cond × Summary) := [(rB.1, rB.2.1, { rB.2.2 with exit := .ret })]

/-- The guard the round takes at the header, to block 49 (`Kernel.guardsTo`). -/
def gsR : List (List Summary × SVal × Bool) :=
  Kernel.guardsTo [] [] rB.1 [(offL.h, offL.dh, offL.H)]

/-- The context of the round's last block, the latest first. -/
def ctxR : List Summary := [rB.2.2, offL.H]

/-- The buffers the path into the loop leaves in registers 11 and 12 (parameters 1 and 2). -/
def basesO : List (Nat × Nat) := [(11, 1), (12, 2)]

/-- The round's first load (statement 7 of block 49, a `float` at alignment 4 marked
`!invariant.load`), read by `Kernel.accLoop` at the pins `pinsO`. -/
def eR : Kernel.FootBuf :=
  (Kernel.accLoop offP offFn 40 offCF.2 64 basesO pinsO gsR ctxR true (.fp .float) 0 (some 4)
    (.node 6)).get (by decide +kernel)

/-- `Kernel.accLoop` reads the round's first load as `eR`. -/
theorem off_acc : Kernel.accLoop offP offFn 40 offCF.2 64 basesO pinsO gsR ctxR true (.fp .float)
    0 (some 4) (.node 6) = some eR := (Option.some_get _).symm

/-- A footprint of `eR` alone: no scalar, every launch, no map. -/
def footR : Kernel.Foot := { bufs := [eR], scalars := [], launch := fun _ => true, maps := [] }

/-- The caller's memory of the run and of `footR`'s precondition: `NaiveThread.memN`'s three
blocks (block 1 `C`, one float, writable; blocks 2 and 3 `A` and `B`, two floats each), with
blocks 2 and 3 read-only. `memN`'s block 2 fails `Mem.buffer?` at `eR` only in its writability:
`eR` is a read, and `Mem.buffer?` asks a read-only block of an access that does not write. -/
def memR : Mem :=
  let l := SymPhi.naive.prog.layout
  let m := (({} : Mem).alloc l 1 4 16 true false .all 0x10000 0x10000).1
  let m := (m.alloc l 1 8 16 true true .all 0x100 0x100
    (NaiveThread.word (NaiveRun.aw 0 0) ++ NaiveThread.word (NaiveRun.aw 0 1))).1
  (m.alloc l 1 8 16 true true .all 0x200 0x200
    (NaiveThread.word (NaiveRun.bw 0 0) ++ NaiveThread.word (NaiveRun.bw 0 1))).1

-- `memN`'s block 2 meets `Mem.buffer?` at `eR`'s extent (8 bytes) and alignment as a written
-- block, not as a read one; `memR`'s blocks have `memN`'s shapes, blocks 2 and 3 read-only.
#guard (eR.extent.eval NaiveThread.argsN, eR.writes,
  NaiveThread.memN.buffer? 2 (eR.extent.eval NaiveThread.argsN) eR.align true,
  NaiveThread.memN.buffer? 2 (eR.extent.eval NaiveThread.argsN) eR.align false) ==
    (8, false, true, false)
#guard [1, 2, 3].map (fun b => (memR.blocks b).map Block.shape) ==
  [1, 2, 3].map (fun b => (NaiveThread.memN.blocks b).map Block.shape)
#guard [1, 2, 3].map (fun b => (memR.blocks b).map (·.readOnly)) == [false, true, true].map some

/-- **A caller of `footR`**: `NaiveThread.argsN` and `memR` meet every field of
`Kernel.Foot.Pre`, by `Kernel.Foot.pre?_sound` at the test `pre?` evaluated and `memR`'s
`Mem.FreeAbove` (three allocations from the empty memory). -/
theorem footR_pre : footR.Pre offFn (offP).layout NaiveThread.argsN memR :=
  Kernel.Foot.pre?_sound (Mem.alloc_freeAbove (Mem.alloc_freeAbove (Mem.alloc_freeAbove
    Mem.empty_freeAbove _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _)
    (by decide +kernel)

/-- `footR` with the naive matrix product's bounds on its word arguments `m`, `n` and `K`
(arguments 3, 4 and 5): `n` at most 50,257, `K` at most 768 and `m * 50257` at most `2 ^ 31 - 1`. -/
def footRB : Kernel.Foot :=
  { footR with
    below := [(.word 4, 50257), (.word 5, 768), (.mul (.word 3) (.const 50257), 2 ^ 31 - 1)] }

/-- **The naive matrix product's bounds from the caller's precondition**, for every function,
layout, arguments and memory meeting `footRB`'s `Kernel.Foot.Pre`: with `m`, `n` and `K` the
unsigned values of word arguments 3, 4 and 5 (`Kernel.wordArg`), `K ≤ 768`, `m * 50257 < 2 ^ 31`
and `n ≤ 50257` (the loop plan's bounds), and `m * 768 < 2 ^ 31` and
`n * 768 < 2 ^ 31` (`OblMatmul.naive_rounds`'s `hm` and `hn`). From the field `below`. -/
theorem footRB_below {fn : Func} {l : Layout} {args : List Val} {m : Mem}
    (h : footRB.Pre fn l args m) :
    Kernel.wordArg args 5 ≤ 768 ∧ Kernel.wordArg args 3 * 50257 < 2 ^ 31 ∧
      Kernel.wordArg args 4 ≤ 50257 ∧ Kernel.wordArg args 3 * 768 < 2 ^ 31 ∧
      Kernel.wordArg args 4 * 768 < 2 ^ 31 := by
  have hn : Kernel.wordArg args 4 ≤ 50257 := h.below (.word 4) 50257 (.head _)
  have hK : Kernel.wordArg args 5 ≤ 768 := h.below (.word 5) 768 (.tail _ (.head _))
  have hm : Kernel.wordArg args 3 * 50257 ≤ 2 ^ 31 - 1 :=
    h.below (.mul (.word 3) (.const 50257)) (2 ^ 31 - 1) (.tail _ (.tail _ (.head _)))
  omega

/-- **A caller of `footRB`**: `NaiveThread.argsN` (`m = 1`, `n = 1`, `K = 2`) and `memR` meet
every field of `Kernel.Foot.Pre`, the bounds included, by `Kernel.Foot.pre?_sound` as at
`footR_pre`. -/
theorem footRB_pre : footRB.Pre offFn (offP).layout NaiveThread.argsN memR :=
  Kernel.Foot.pre?_sound (Mem.alloc_freeAbove (Mem.alloc_freeAbove (Mem.alloc_freeAbove
    Mem.empty_freeAbove _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _)
    (by decide +kernel)

/-- **The bounds at the launch's arguments**: `footRB_below` at `footRB_pre`. -/
theorem argsN_below :
    Kernel.wordArg NaiveThread.argsN 5 ≤ 768 ∧ Kernel.wordArg NaiveThread.argsN 3 * 50257 < 2 ^ 31 ∧
      Kernel.wordArg NaiveThread.argsN 4 ≤ 50257 ∧
      Kernel.wordArg NaiveThread.argsN 3 * 768 < 2 ^ 31 ∧
      Kernel.wordArg NaiveThread.argsN 4 * 768 < 2 ^ 31 :=
  footRB_below footRB_pre

-- A mutant bound fails the test: `K = 2` at `argsN` is above 1, and `footR` with that bound fails
-- `pre?` at `argsN` and `memR`, which `footR` passes.
#guard !({ footR with below := [(.word 5, 1)] } : Kernel.Foot).pre? offFn (offP).layout
  NaiveThread.argsN memR && footR.pre? offFn (offP).layout NaiveThread.argsN memR

/-- The start's grid and contexts of `off`'s kernel on one thread (`Launch.one`) at
`NaiveThread.argsN` and `memR`, the address choice 0 and the oracle 0 (the empty grid if it
faults): `FootLoopEval.runO` at `memR`. -/
def runR : Grid × (Nat → Ctx) :=
  match Grid.start offP offFn Launch.one NaiveThread.argsN memR (fun _ => 0) (fun _ _ => 0) with
  | .ok r => r
  | .error _ => (⟨#[], {}⟩, fun _ => SymRun.ctx0)

-- The launch starts at `memR`.
#guard (Grid.start offP offFn Launch.one NaiveThread.argsN memR (fun _ => 0)
  (fun _ _ => 0)).toBool

/-- Thread 0's entry valuation at `memR`: context `runR.2 0`, step count 0, the start's memory
and thread 0's frame (`FootLoopEval.VO` at `memR`). -/
def VR : Valuation :=
  Valuation.entry (runR.2 0) 0 runR.1.mem (((Grid.thread runR.1 0).frames.head?).getD
    ⟨offFn, 0, 0, fun _ => none, fun _ => none, [], none, [], [], []⟩)

/-- Thread 0's head of round 0 at `memR`, after the path into the loop. -/
def V₀R : Valuation := Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E VR

/-- Thread 0's head after one round at `memR`. -/
def V₁R : Valuation := (Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀R

/-- Whether a result is the value `x`. -/
def okIs (x : Val) : Except Fault Val → Bool
  | .ok y => decide (y = x)
  | .error _ => false

/-- A result `okIs x` accepts is `x`. -/
theorem okIs_sound {x : Val} {v : Except Fault Val} (h : okIs x v = true) : v = .ok x := by
  unfold okIs at h
  split at h
  · rw [of_decide_eq_true h]
  · cases h

-- An exit that its test finds not `phi` is not `phi`.
example {S : Summary} (h : (match S.exit with | .phi .. => false | _ => true) = true) :
    ∀ x d e, S.exit ≠ .phi x d e := by
  intro x d e he
  rw [he] at h
  cases h

/-- The premise `hB` at thread 0 at `memR`: `FootLoopEval.off_B` at `V₀R` (the kernel decides
it). -/
theorem offR_B : Kernel.BoundAt offL.H V₀R 64 2 :=
  ⟨.node 0, 49, 54, 0, .slt, .reg 50, .reg 16, .inl (by decide +kernel), rfl, by decide +kernel,
    by decide +kernel⟩

/-- The premise `hA` at thread 0 at `memR`: each integer parameter's register holds its argument
(`hA_of`, the kernel decides `argsHeld`). -/
theorem offR_A : ∀ r q w, Kernel.paramOf offFn r = some q →
    ((offFn).params[q]?.map (·.ty)) = some (.int w) →
    ∃ x : BitVec w, NaiveThread.argsN[q]? = some (.bits w x) ∧ VR.regs r = some (.bits w x) :=
  hA_of (by decide +kernel)

/-- The premises `hin` and `hpin` at thread 0 at `memR`: `FootLoopEval.off_in` at `VR`. -/
theorem offR_in : EdgeWith false offL.h offL.p VR offCF.1.l offCF.1.ds offCF.1.S offCF.1.E ∧
    Kernel.PhisOn false offFn offL.h VR offCF.1.l offCF.1.S offCF.1.E :=
  ⟨by decide +kernel, phisOn_of (by decide +kernel)⟩

/-- The premises of round 0 at thread 0 at `memR`: `FootLoopEval.off_R0` at `V₀R`. -/
theorem offR_R0 : RoundWith false offL.h offL.p offL.dh offL.H offL.B V₀R ∧
    Kernel.PhisOn false offFn offL.h V₀R offL.h offL.H offL.B :=
  ⟨by decide +kernel, phisOn_of (by decide +kernel)⟩

/-- `off`'s loop has one block after the header, so the only prefix `qs` of its body followed by a
block is the empty one. -/
theorem offR_one {qs : List (Nat × List Cond × Summary)} {y : Nat × List Cond × Summary}
    (hq : qs ++ [y] <+: offL.B) : qs = [] := by
  have h1 : offL.B.length = 1 := by decide +kernel
  have h := hq.length_le
  rw [List.length_append, List.length_singleton, h1] at h
  exact List.eq_nil_of_length_eq_zero (by omega)

/-- The trip count of `off`'s loop at `argsN` is `K = 2` (the kernel decides it). -/
theorem offR_trip : offCF.2.trip.eval NaiveThread.argsN = 2 := by decide +kernel

/-- **Each round's own premises at thread 0 at `memR`** (`Kernel.loopOf_rounds`' `hr`): at the
head after `n` rounds for `n` below the trip count (`n = 0` and `n = 1`, `offR_trip`), the
round's guard holds, its body asks no edge (one block, `offR_one`), its last block exits to the
header at position `offL.p`, and the header's phis evaluate on that edge (the kernel decides
each). -/
theorem offR_hr : ∀ n < offCF.2.trip.eval NaiveThread.argsN, ∀ V',
    V' = (Valuation.roundWith false offL.h offL.H offL.B)^[n] V₀R →
    PathGuard false V' ((offL.h, offL.dh, offL.H) :: offL.B) ∧
    (∀ qs y, qs ++ [y] <+: offL.B → qs ≠ [] →
      (V'.lastWith false offL.h offL.H qs).2.2.exit.dest (V'.lastWith false offL.h offL.H qs).1
        (vals (V'.lastWith false offL.h offL.H qs).1
          (V'.lastWith false offL.h offL.H qs).2.2.nodes) = some y.1) ∧
    ((V'.lastWith false offL.h offL.H offL.B).2.2.exit.dest
        (V'.lastWith false offL.h offL.H offL.B).1
        (vals (V'.lastWith false offL.h offL.H offL.B).1
          (V'.lastWith false offL.h offL.H offL.B).2.2.nodes) = some offL.h ∧
      (V'.lastWith false offL.h offL.H offL.B).2.2.exit.pc V'.fn offL.h = offL.p) ∧
    Kernel.PhisOn false offFn offL.h V' offL.h offL.H offL.B := fun n hn V' hV => by
  subst hV
  rw [offR_trip] at hn
  obtain rfl | rfl : n = 0 ∨ n = 1 := by omega
  all_goals exact ⟨by decide +kernel, fun _ _ hq hne => absurd (offR_one hq) hne,
    by decide +kernel, phisOn_of (by decide +kernel)⟩

/-- **The premises of round 1 at thread 0 at `memR`**: `RoundWith` at `V₁R`, the head after one
round: `Kernel.loopOf_round` at `n = 1` (`1 < K = 2`, so the header enters the round again), round
0's premises `offR_R0`, and round 1's guard, body edges and back edge from `offR_hr`. The premise
`hRn` of `Kernel.accLoop_cell_ofRound` at `n = 1`. -/
theorem offR_R1 : RoundWith false offL.h offL.p offL.dh offL.H offL.B V₁R :=
  have h := offR_hr 1 (by rw [offR_trip]; omega) V₁R rfl
  Kernel.loopOf_round off_loopOf off_loops rfl offR_B off_E offR_A offR_in.1 offR_in.2 1
    (fun i hi => by obtain rfl : i = 0 := (by omega); exact offR_R0) (by decide +kernel) rfl
    h.1 h.2.1 h.2.2.1

-- A mutant round: at the head after two rounds (`2 = K`, the trip) the header leaves the loop, so
-- the round's premises fail there (the kernel decides it).
example : ¬ RoundWith false offL.h offL.p offL.dh offL.H offL.B
    ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₁R) := by decide +kernel

/-- **Every round below the trip count at thread 0 at `memR`**: `Kernel.loopOf_rounds` at
`offR_hr`: rounds 0 and 1 are `RoundWith` from their heads, with the header's phis evaluating on
each round's back edge. -/
theorem offR_rounds : ∀ n < offCF.2.trip.eval NaiveThread.argsN,
    RoundWith false offL.h offL.p offL.dh offL.H offL.B
      ((Valuation.roundWith false offL.h offL.H offL.B)^[n] V₀R) ∧
    Kernel.PhisOn false offFn offL.h ((Valuation.roundWith false offL.h offL.H offL.B)^[n] V₀R)
      offL.h offL.H offL.B :=
  Kernel.loopOf_rounds off_loopOf off_loops rfl offR_B off_E offR_A offR_in.1 offR_in.2 offR_hr

-- At the trip count the header leaves: `Kernel.loopOf_counter_args` at `n = 2`, its `hR` from
-- `offR_rounds`, says the header's edge into the body would put 2 below the trip count 2.
example : ¬ offL.H.exit.dest ((Valuation.roundWith false offL.h offL.H offL.B)^[2] V₀R)
      (vals ((Valuation.roundWith false offL.h offL.H offL.B)^[2] V₀R) offL.H.nodes) =
    some ((offL.B.head?.map (·.1)).getD offL.h) := fun h => by
  have := ((Kernel.loopOf_counter_args off_loopOf off_loops rfl offR_B off_E offR_A offR_in.1
    offR_in.2 2 fun i hi => offR_rounds i (by rw [offR_trip]; exact hi)).2.2.2.1 h)
  rw [offR_trip] at this
  omega

/-- `off`'s path out of the loop has two blocks after the header, and the first one's label is a
successor of the header's exit other than the round's block after the header (the kernel decides
it): `Kernel.loopOf_exit`'s `ho` and `hon` at `off`, at the path out's first label. -/
theorem offX_two : offL.X.length = 2 ∧ (offL.X.head?.map (·.1)).getD 0 ∈ offL.H.exit.succs ∧
    (offL.X.head?.map (·.1)).getD 0 ≠ (offL.B.head?.map (·.1)).getD offL.h := by decide +kernel

/-- **The header's exit at the trip count at thread 0 at `memR`**: `Kernel.loopOf_exit` at the
head after the trip count's two rounds, its `hR` from `offR_rounds` and its `ho` and `hon` from
`offX_two`: the header's exit goes to the first block of the loop's path out. -/
theorem offX_dest : offL.H.exit.dest ((Valuation.roundWith false offL.h offL.H offL.B)^[2] V₀R)
      (vals ((Valuation.roundWith false offL.h offL.H offL.B)^[2] V₀R) offL.H.nodes) =
    some ((offL.X.head?.map (·.1)).getD 0) :=
  Kernel.loopOf_exit off_loopOf off_loops rfl offR_B off_E offR_A offR_in.1 offR_in.2 offR_rounds
    (by rw [offR_trip]; rfl) offX_two.2.1 offX_two.2.2

/-- The edge from the first block of `off`'s path out to its second, at the head after the trip
count's two rounds at thread 0 at `memR` (the kernel decides it). -/
theorem offX_edge :
    (((Valuation.roundWith false offL.h offL.H offL.B)^[2] V₀R).lastWith false offL.h offL.H
      (offL.X.take 1)).2.2.exit.dest
      (((Valuation.roundWith false offL.h offL.H offL.B)^[2] V₀R).lastWith false offL.h offL.H
        (offL.X.take 1)).1
      (vals (((Valuation.roundWith false offL.h offL.H offL.B)^[2] V₀R).lastWith false offL.h
          offL.H (offL.X.take 1)).1
        (((Valuation.roundWith false offL.h offL.H offL.B)^[2] V₀R).lastWith false offL.h offL.H
          (offL.X.take 1)).2.2.nodes) =
      some ((offL.X[1]?.map (·.1)).getD 0) := by decide +kernel

/-- **Thread 0 at `memR` runs through `off`'s loop to `ret`, with no predicate on the memory and
no invariant**: `Kernel.loopOf_retLs` at `offR_hr`, with `Q` and `I` both `True`. So it tests the
theorem's plumbing: the path into the loop and its edge, both rounds' `RoundWith` (from
`Kernel.loopOf_rounds`), and from the head after the trip count's two rounds the path out a
`RetWith false` with some memory: its first edge from `Kernel.loopOf_exit` (`offX_dest`), and
its guard, its second edge (`offX_edge`), its `ret` and its last block's effects running without
a fault decided by the kernel. It says nothing of the memory the run leaves (`Q = True`) and has
no invariant's step (`hI` is `trivial`). For this program, launch, memory and oracle only. -/
theorem off_retLs : RetLsWith false (fun _ => True) offCF.1.loops VR offCF.1.l offCF.1.ds
    offCF.1.S offCF.1.E :=
  Kernel.loopOf_retLs (I := fun _ _ => True) off_loopOf off_loops rfl offR_B off_E offR_A
    offR_in.1 offR_in.2 offR_hr trivial (fun _ _ _ _ _ => trivial) fun V' hV _ => by
      subst hV
      rw [offR_trip]
      refine ⟨WalkWith.of_guard (by decide +kernel) fun qs y hq => ?_, by decide +kernel, ?_⟩
      · obtain ⟨t, ht⟩ := hq
        match qs, ht with
        | [], ht =>
          have hy : (offL.X.head?.map (·.1)).getD 0 = y.1 := by rw [← ht]; rfl
          show offL.H.exit.dest _ (vals _ offL.H.nodes) = some y.1
          rw [← hy]
          exact offX_dest
        | [q], ht =>
          have hy : offL.X.take 1 = [q] ∧ (offL.X[1]?.map (·.1)).getD 0 = y.1 := by
            rw [← ht]; exact ⟨rfl, rfl⟩
          rw [← hy.1, ← hy.2]
          exact offX_edge
        | _ :: _ :: _, ht =>
          have hl := congrArg List.length ht
          rw [offX_two.1] at hl
          simp only [List.length_append, List.length_cons] at hl
          omega
      · have key : ∀ e : Except Fault Mem, e.toBool = true → ∃ me, e = .ok me ∧ True
          | .ok me, _ => ⟨me, rfl, trivial⟩
          | .error _, h => by simp [Except.toBool] at h
        exact key _ (by decide +kernel)

-- A mutant head: from the head after one round (`1 < K = 2`) the header enters the round again,
-- so the path out is no `RetWith false` there: `off_retLs`' `hX` read at a head before the trip
-- count fails (the kernel decides that its walk fails).
example : ¬ RetWith false ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀R)
    (fun _ => True) ((offL.h, offL.dh, offL.H) :: offL.X) := fun h => by
  have hw : ¬ WalkWith false ((Valuation.roundWith false offL.h offL.H offL.B)^[1] V₀R)
      ((offL.h, offL.dh, offL.H) :: offL.X) := by decide +kernel
  exact hw h.1

/-- The premise `hw` at thread 0 at `memR`: `hw_at` at `VR`. -/
theorem hwR : ∀ r B, pinsO.lookup r = some B → ∃ b : BitVec B.width,
    (Kernel.regOut entL.2.2 r).eval
      (VR.lastWith false offCF.1.l offCF.1.S ([] ++ [(entL.1, entL.2.1, entL.2.2)])).1
      (vals (VR.lastWith false offCF.1.l offCF.1.S ([] ++ [(entL.1, entL.2.1, entL.2.2)])).1
        entL.2.2.nodes) = .ok (.bits B.width b) :=
  hw_at rfl rfl rfl

/-- The premise `hg` at thread 0 at `memR`: `hg_at` at `VR` (the first block's exit goes to the
last block, the kernel decides it). -/
theorem hgR : ∀ g ∈ gsO, ∃ ps₁,
    ps₁ <+: [] ++ [(entL.1, entL.2.1, { entL.2.2 with exit := .ret })] ∧
    g.1 = (((offCF.1.l, offCF.1.ds, offCF.1.S) :: ps₁).map (·.2.2)).reverse ∧
    ∃ w, ∃ c : BitVec w, g.2.1.eval (VR.lastWith false offCF.1.l offCF.1.S ps₁).1
      (vals (VR.lastWith false offCF.1.l offCF.1.S ps₁).1
        (VR.lastWith false offCF.1.l offCF.1.S ps₁).2.2.nodes) = .ok (.bits w c) ∧
      c.getLsbD 0 = g.2.2 :=
  hg_at (by decide +kernel)

/-- The flag agrees on the path into the loop at `memR` (`off_flag` at `VR`). -/
theorem offR_flag : Kernel.FlagAgrees false VR offCF.1.l offCF.1.S offCF.1.E :=
  Kernel.flagAgrees_noProds (ds := offCF.1.ds) (by decide +kernel)

/-- **The load's pointer at the round's last block from `V₁R`, evaluated**: node 6 of the round's
last block is a `getelementptr` on `float` in the context `ctxR`'s path, its index the 64-bit
word 1 and its base the pointer to block 2 (`A`) at offset 0 (the kernel decides it). -/
private theorem offR_gep : ∃ ctx₁ glbl gpc base idx,
    Kernel.nodeOf 40 (Kernel.retHead ctxR) (.node 6) = some (ctx₁, .gep glbl gpc base idx) ∧
    ctx₁ = (((offL.h, offL.dh, offL.H) :: rq).map (·.2.2)).reverse ∧
    (match (offFn).stmtAt glbl gpc with
      | some ⟨_, .gep _ s _ _, _⟩ => s
      | _ => .int 1) = Ty.fp .float ∧
    idx.eval (V₁R.lastWith false offL.h offL.H rq).1
      (vals (V₁R.lastWith false offL.h offL.H rq).1
        (V₁R.lastWith false offL.h offL.H rq).2.2.nodes) = .ok (.bits 64 1) ∧
    base.eval (V₁R.lastWith false offL.h offL.H rq).1
      (vals (V₁R.lastWith false offL.h offL.H rq).1
        (V₁R.lastWith false offL.h offL.H rq).2.2.nodes) = .ok (.ptr ⟨2, 0⟩) := by
  have h : (match Kernel.nodeOf 40 (Kernel.retHead ctxR) (.node 6) with
      | some (ctx, .gep g pc p i) =>
        decide (ctx = (((offL.h, offL.dh, offL.H) :: rq).map (·.2.2)).reverse) &&
        decide ((match (offFn).stmtAt g pc with
          | some ⟨_, .gep _ s _ _, _⟩ => s
          | _ => .int 1) = Ty.fp .float) &&
        okIs (.bits 64 1) (i.eval (V₁R.lastWith false offL.h offL.H rq).1
          (vals (V₁R.lastWith false offL.h offL.H rq).1
            (V₁R.lastWith false offL.h offL.H rq).2.2.nodes)) &&
        okIs (.ptr ⟨2, 0⟩) (p.eval (V₁R.lastWith false offL.h offL.H rq).1
          (vals (V₁R.lastWith false offL.h offL.H rq).1
            (V₁R.lastWith false offL.h offL.H rq).2.2.nodes))
      | _ => false) = true := by decide +kernel
  split at h
  next ctx g pc p i hn =>
    simp only [Bool.and_eq_true, decide_eq_true_eq] at h
    exact ⟨_, _, _, _, _, hn, h.1.1.1, h.1.1.2, okIs_sound h.1.2, okIs_sound h.2⟩
  next => exact absurd h Bool.false_ne_true

/-- Block 2 (`A`) has the same shape in `memR` and in the memory at the round's last block from
`V₁R` (the kernel decides it). -/
theorem offR_shape : memR.SameShape (· = 2) (V₁R.lastWith false offL.h offL.H rq).1.mem :=
  fun k hk => by
    subst hk
    decide +kernel

/-- **Layer 3's cell address at `off`'s launch at `memR`, after one round**:
`Kernel.accLoop_cell_ofRound` at thread 0 of the launch on one thread at `NaiveThread.argsN` and
`memR`, the flag off, `n = 1`, the pins `pinsO`, the round's first load `eR`, every premise proved
at that one memory (the run's at `VR`: `offR_B`, `offR_A`, `offR_in`, round 0 from `offR_rounds`,
`hwR`, `hgR`, `offR_flag`; the entry and the round keeping the parameters' registers; round 1's
own premises `offR_R1` at `V₁R`; the flag off agreeing with itself on round 1 (`hfaR`, by
`Kernel.FlagAgrees`' definition at the flag off); `1 < K = 2`; and `footR_pre`), with the index
and the base evaluated (`offR_gep`): `eR`'s
parameter names a block `c`, the load's pointer is a one-index `getelementptr` on `base` at
`idx`, `idx` at the round's last block from `V₁R` is a 64-bit word `b` with `b * 4` below `eR`'s
extent at `argsN`, and the `getelementptr`'s value is the pointer to byte offset `b * 4` of block
`c`. For this program, launch, memory, address choice and oracle only. -/
theorem off_cell_round : ∃ c ctx₁ glbl gpc base idx, ∃ b : BitVec 64,
    Kernel.argBlock offFn NaiveThread.argsN eR.param = some c ∧
    Kernel.nodeOf 40 (Kernel.retHead ctxR) (.node 6) = some (ctx₁, .gep glbl gpc base idx) ∧
    idx.eval (V₁R.lastWith false offL.h offL.H rq).1
      (vals (V₁R.lastWith false offL.h offL.H rq).1
        (V₁R.lastWith false offL.h offL.H rq).2.2.nodes) = .ok (.bits 64 b) ∧
    b.toNat * 4 < eR.extent.eval NaiveThread.argsN ∧
    (SNode.gep glbl gpc base idx).eval (V₁R.lastWith false offL.h offL.H rq).1
      (vals (V₁R.lastWith false offL.h offL.H rq).1
        (V₁R.lastWith false offL.h offL.H rq).2.2.nodes) =
      .ok (.ptr ⟨c, ((b.toNat * 4 : Nat) : Int)⟩) := by
  have hR : ∀ i < 1, RoundWith false offL.h offL.p offL.dh offL.H offL.B
      ((Valuation.roundWith false offL.h offL.H offL.B)^[i] V₀R) ∧
      Kernel.PhisOn false offFn offL.h ((Valuation.roundWith false offL.h offL.H offL.B)^[i] V₀R)
        offL.h offL.H offL.B := fun i hi => offR_rounds i (by rw [offR_trip]; omega)
  obtain ⟨c, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hc, hn, hst, hcell⟩ :=
    Kernel.accLoop_cell_ofRound off_loopOf off_loops rfl rfl offR_B off_E offR_A offR_in.1
      offR_in.2 1 hR off_C hgR hpeO hwR offR_flag hkO (by decide +kernel) (by decide +kernel)
      (Bs := []) (lb := rB.1) (db := rB.2.1) (Sb := rB.2.2) (by decide +kernel) off_acc rfl
      offR_R1 (fun _ _ => ⟨fun _ => rfl, fun _ _ _ _ => rfl, rfl⟩) (by decide +kernel) footR_pre
      (List.mem_singleton_self _)
  have hc2 : Kernel.argBlock offFn NaiveThread.argsN eR.param = some 2 := by decide +kernel
  rw [hc2, Option.some.injEq] at hc
  subst hc
  have hsz : (offP).layout.size (.fp .float) = 4 := by decide +kernel
  obtain ⟨ctx', g', pc', p', i', hn', hctx, hs, hi, hp⟩ := offR_gep
  have hn0 := hn
  rw [hn', Option.some.injEq, Prod.mk.injEq, SNode.gep.injEq] at hn
  obtain ⟨rfl, rfl, rfl, rfl, rfl⟩ := hn
  rw [hst] at hs
  dsimp only at hs
  subst hs
  obtain ⟨b, hbx, hlt, hptr⟩ := hcell rq (List.prefix_refl _) hctx.symm _ hi
  cases hbx
  rw [hsz] at hlt hptr
  exact ⟨2, _, _, _, _, _, _, hc2, hn0, hi, hlt, hptr hp offR_shape⟩

/-- info: 'MojoProofTest.FootLoopJoin.off_cell_round' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms off_cell_round

/-- info: 'MojoProof.Sym.Kernel.loop_pins' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms Kernel.loop_pins

/-- info: 'MojoProofTest.FootLoopJoin.off_pins_round' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms off_pins_round

/-- info: 'MojoProofTest.FootLoopJoin.hw_at' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms hw_at

/-- info: 'MojoProof.Sym.Kernel.accLoop_cell_round' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms Kernel.accLoop_cell_round


section gemv

open MojoProofTest.SymLane MojoProofTest.SymGemvTail MojoProofTest.OblGemv MojoProofTest.GemvLoop

/-- **`hdB` on gemv_kernel's round through `%70`, from the round's premises**: for every valuation
`W` at which a round of `loopA` (the header `%54`, then `%58`, `%60`, `%70` and `%76`) holds
(`RoundWith true`), for each block `y` of the round after the header, its last exit made `ret`,
after a prefix `qs`, the exit of the last block of the header and `qs` at its entry valuation goes
to `y`'s label (`Sym.WalkWith.dests_last`). -/
theorem loopA_dests {W : Valuation}
    (hR : RoundWith true loopA.h loopA.p loopA.dh loopA.H loopA.B W) :
    ∀ qs y, qs ++ [y] <+: [gB 62 0, gB 64 0, gB 74 0] ++
        [(57, (gC 57 1).obls, { gC 57 1 with exit := .ret })] →
      (W.lastWith true loopA.h loopA.H qs).2.2.exit.dest (W.lastWith true loopA.h loopA.H qs).1
        (vals (W.lastWith true loopA.h loopA.H qs).1
          (W.lastWith true loopA.h loopA.H qs).2.2.nodes) = some y.1 :=
  WalkWith.dests_last hR.1

/-- **The edge from `%58` to `%60` on a round of gemv_kernel's loop through `%70`**: at the
premises of `GemvLoop.roundA_inv` (a round `i` with `32 i + l < K` from `W = two i 0 V`, the
invariant holding), the exit of block `%58` (label 62) at its entry valuation on the round from
`W` goes to block `%60` (label 64): `loopA_dests` at the round `GemvLoop.roundA_inv` gives, with
`qs` the one block `%58`, so `hdB` asks it. -/
theorem gemv_edge62 {K M r l bA bV : Nat} {A v} (hK : K < 2 ^ 31)
    (hMK : M * K < 2 ^ 61) (hr : r < M) (hl : l < 32) {V : Valuation}
    (hP : V.ctx.prog = gemv.prog) (hfn : V.fn = gemv.fn_0)
    (hF : Facts K M r l bA bV A v (head V)) {i : Nat} (ha : i * 32 + l < K) {W : Valuation}
    (hW : W = two i 0 V) (hb : W.mem.blocks = (head V).mem.blocks)
    (hI : Inv (oG V.ctx V.k) (stride 32 l (matVecPairs A v ⟨r, hr⟩)) i W) :
    (W.lastWith true loopA.h loopA.H [gB 62 0]).2.2.exit.dest
      (W.lastWith true loopA.h loopA.H [gB 62 0]).1
      (vals (W.lastWith true loopA.h loopA.H [gB 62 0]).1
        (W.lastWith true loopA.h loopA.H [gB 62 0]).2.2.nodes) = some 64 :=
  loopA_dests (roundA_inv hK hMK hr hl hP hfn hF ha hW hb hI).1 [gB 62 0] (gB 64 0) ⟨_, rfl⟩

/-- **gemv_kernel has no `Kernel.loopOf` result**: at both flags `Kernel.loopOf` gives the error
that block 6 (the entry block `%6`) is outside the checker's fragment (the kernel decides it). So
`Kernel.loopOf_round`'s `hl` is false at gemv_kernel and the theorem has no instance at `loopA`,
a loop built by hand (MojoProofTest/SymGemvTail.lean), not by `Kernel.chainOf`. -/
theorem gemv_loopOf (c : Bool) : (match Kernel.loopOf gemv.prog gemv.fn_0 c with
    | .error s => s == "block 6 is outside the checker's fragment"
    | .ok _ => false) = true := by
  cases c <;> decide +kernel

end gemv

/-- info: 'MojoProof.Sym.Kernel.accLoop_cell_ofRound' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms Kernel.accLoop_cell_ofRound

/-- info: 'MojoProof.Sym.Kernel.loopOf_retLs' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms Kernel.loopOf_retLs

/-- info: 'MojoProof.Sym.Kernel.loopOf_exit' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms Kernel.loopOf_exit

/-- info: 'MojoProofTest.FootLoopJoin.off_retLs' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms off_retLs

/-- info: 'MojoProofTest.FootLoopJoin.gemv_edge62' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms gemv_edge62

end MojoProofTest.FootLoopJoin
