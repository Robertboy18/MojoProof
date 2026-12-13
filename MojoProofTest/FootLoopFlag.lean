import MojoProof.Kernels.FootLoopFlag
import MojoProofTest.FootLoopAcc

/-!
# Tests of a round's access at either flag when no later block reads a product

MojoProof/Kernels/FootLoopFlag.lean, on `MojoProofTest.FootLoopAcc`'s fixture (the written
round's block of the contract-off naive matrix product's file):

* `SNode.readsProds` on the float operations: on a register it reads the products, on constants
  or with product terms it does not, and no other node does;
* `Kernel.accLoop_node_with` with the flag on, by `Kernel.flagAgrees_reads`, on the path of
  `prodS`'s block (which records an `fmul contract` product) and then the written round's block,
  where `Kernel.lastWith_flag`'s premise fails and the entries with and without the flag differ
  (`prod_first`): every premise proved, and its conclusion gives the `getelementptr`'s value, the
  pointer to byte offset 4060;
* `Kernel.FlagAgrees` false at `fusV` on the walk of `mulS`'s block, which records a product, and
  then `addS`'s, which reads it: the `fadd contract` there is fused with the flag and not without,
  so its value differs.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

namespace MojoProofTest.FootLoopFlag

open MojoProofTest.FootLoop MojoProofTest.FootLoopAcc

-- A float operation on a register reads the products, on constants (`prodS`'s) it does not;
-- with a product term for its register operand it does not; an integer operation does not.
#guard (SNode.fbin .fadd {} .float 0 (.reg 7) (.node 0)).readsProds &&
  !(SNode.fbin .fmul { contract := true } .float 1 (.int 32 1) (.int 32 2)).readsProds &&
  (SNode.fbinP .fadd {} .float 0 (.node 1) (.reg 7) none none).readsProds &&
  !(SNode.fbinP .fadd {} .float 0 (.node 1) (.reg 7) none (some (.node 0, .node 1))).readsProds &&
  !(SNode.bin .add {} 32 (.reg 26) (.node 1)).readsProds

/-- The access of the written round's getelementptr at the context of `prodS`'s block and then
the round's block (the latest first). -/
def acc2 : Option Kernel.FootBuf :=
  Kernel.accLoop offP offFn 40 offLoop 64 [(11, 1)] [(26, pin1000)] []
    [strS .mul (.int 32 3), prodS] true (.fp .float) 0 (some 4) (.node 4)

/-- The reader gives `strE` there too. By evaluation. -/
theorem str_acc2 : acc2 = some strE := by decide +kernel

-- On that path `prodS`'s block records a product before the last block, so
-- `Kernel.lastWith_flag`'s premise fails; the round's block reads no product.
#guard !pathNoProds ([(50, [], prodS), (49, [], strS .mul (.int 32 3))] :
    List (Nat × List Cond × Summary)).dropLast &&
  (strS .mul (.int 32 3)).noProdReads

/-- **`Kernel.accLoop_node_with` by `Kernel.flagAgrees_reads` at one valuation, with the flag
on, after a block with a product**: at `strVc`, `cellArgs` and `cellMem`, on the path of
`prodS`'s block and then the written round's block, every premise holds, and the theorem's
conclusion at the entry with the flag gives the `getelementptr`'s value: the pointer to byte
offset 4060 of block 1, below the access's extent. A test of the general theorem at one
valuation, not a kernel theorem. -/
theorem prod_two :
    (SNode.gep 49 6 (.reg 11) (.node 3)).eval
        (strVc.lastWith true 50 prodS [(49, [], strS .mul (.int 32 3))]).1
      (vals (strVc.lastWith true 50 prodS [(49, [], strS .mul (.int 32 3))]).1
        (strVc.lastWith true 50 prodS [(49, [], strS .mul (.int 32 3))]).2.2.nodes) =
        .ok (.ptr ⟨1, 4060⟩) ∧ 4060 < strE.extent.eval cellArgs := by
  have hx : ∀ b ∈ ((50, [], prodS) :: [(49, [], strS .mul (.int 32 3))] :
      List (Nat × List Cond × Summary)), ∀ x d e, b.2.2.exit ≠ .phi x d e := by
    intro b hb x d e
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hb
    rcases hb with rfl | rfl <;> intro h <;> cases h
  obtain ⟨c, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hc, hn, hst, hq⟩ :=
    Kernel.accLoop_node_with (V := strVc) (l := 50) (ds := []) (S := prodS)
      (ps := [(49, [], strS .mul (.int 32 3))]) (args := cellArgs) str_acc2 true
      (Kernel.flagAgrees_reads true hx (by decide +kernel)) hx
      rfl rfl strVc_reg (by simp) strVc_pin.1 (i := 5) (by decide +kernel) (by decide +kernel)
      cellPre (List.mem_singleton_self _)
  have hb : Kernel.argBlock offFn cellArgs strE.param = some 1 := by decide +kernel
  rw [hb, Option.some.injEq] at hc
  subst hc
  have hnd : Kernel.nodeOf 40 (Kernel.retHead [strS .mul (.int 32 3), prodS]) (.node 4) =
      some ([strS .mul (.int 32 3), prodS], .gep 49 6 (.reg 11) (.node 3)) := by decide +kernel
  rw [hnd, Option.some.injEq, Prod.mk.injEq, SNode.gep.injEq] at hn
  obtain ⟨rfl, rfl, rfl, rfl, rfl⟩ := hn
  have hs : (match offFn.stmtAt 49 6 with
      | some ⟨_, .gep _ s _ _, _⟩ => s
      | _ => .int 1) = Ty.fp .float := by decide +kernel
  rw [hst] at hs
  dsimp only at hs
  subst hs
  have hsz : offP.layout.size (.fp .float) = 4 := by decide +kernel
  have hv : (SVal.node 3).eval (strVc.lastWith true 50 prodS [(49, [], strS .mul (.int 32 3))]).1
      (vals (strVc.lastWith true 50 prodS [(49, [], strS .mul (.int 32 3))]).1
        (strVc.lastWith true 50 prodS [(49, [], strS .mul (.int 32 3))]).2.2.nodes) =
        .ok (.bits 64 (BitVec.ofNat 64 1015)) := by rfl
  obtain ⟨-, hlt, hgep⟩ := hq _ (List.prefix_refl _) rfl 64 _ hv
  rw [hsz] at hlt hgep
  exact ⟨hgep rfl (fun _ _ => rfl), hlt⟩

/-- info: 'MojoProofTest.FootLoopFlag.prod_two' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms prod_two

/-- A block with an `fmul contract` product: register 60 is the binary32 product of
`1 + 2 ^ -23` and `1 - 2 ^ -23`, rounded to `1`; it branches to block 49. -/
def mulS : Summary :=
  { (default : Summary) with
    nodes := [.fbin .fmul { contract := true } .float 0 (.int 32 0x3f800001) (.int 32 0x3f7ffffe)]
    regs := [(60, .node 0)]
    exit := .br 49 }

/-- A block whose node reads that product: the `fadd contract` of register 60 and `-1`. -/
def addS : Summary :=
  { (default : Summary) with
    nodes := [.fbin .fadd { contract := true } .float 0 (.reg 60) (.int 32 0xbf800000)]
    exit := .ret }

/-- `strV` with the oracle number 1 at every choice: an `fadd contract` whose first operand has
`fmul contract` factors is fused. -/
def fusV : Valuation := { strV with ctx := { strV.ctx with oracle := fun _ => 1 } }

-- On the path of `mulS`'s block and then `addS`'s, both blocks exit without `phi`s, the first
-- records a product and the last reads one: neither `Kernel.flagAgrees_noProds`'s premise nor
-- `Kernel.flagAgrees_reads`' holds.
#guard !pathNoProds ([(50, [], mulS), (49, [], addS)] :
    List (Nat × List Cond × Summary)).dropLast && !addS.noProdReads

-- The path is a walk at `fusV` with the flag and without: `mulS`'s branch goes to block 49.
#guard decide (WalkWith true fusV [(50, [], mulS), (49, [], addS)]) &&
  decide (WalkWith false fusV [(50, [], mulS), (49, [], addS)])

/-- **`Kernel.FlagAgrees` fails on a path whose later block reads a product**: at `fusV`, on the
walk of `mulS`'s block and then `addS`'s, the `fadd`'s value at the last block's entry is the
fused `-2 ^ -46` (the word `0xa8800000`) with the flag and the separately rounded `+0` without
it, so the operand naming that node differs and `Kernel.FlagAgrees true fusV 50 mulS
[(49, [], addS)]` is false. By evaluation. -/
example :
    ((SVal.node 0).eval (fusV.lastWith true 50 mulS [(49, [], addS)]).1
        (vals (fusV.lastWith true 50 mulS [(49, [], addS)]).1
          (fusV.lastWith true 50 mulS [(49, [], addS)]).2.2.nodes)).toOption =
        some (.bits 32 0xa8800000) ∧
      ((SVal.node 0).eval (fusV.lastWith false 50 mulS [(49, [], addS)]).1
        (vals (fusV.lastWith false 50 mulS [(49, [], addS)]).1
          (fusV.lastWith false 50 mulS [(49, [], addS)]).2.2.nodes)).toOption =
        some (.bits 32 0) ∧
      ¬Kernel.FlagAgrees true fusV 50 mulS [(49, [], addS)] := by
  refine ⟨by decide +kernel, by decide +kernel, fun h => ?_⟩
  have h₀ := congrArg Except.toOption ((h _ (List.prefix_refl _)).1 (.node 0))
  revert h₀
  decide +kernel

end MojoProofTest.FootLoopFlag
