import MojoProof.Kernels.FootLoop
import MojoProof.Kernels.FootEval
import MojoProof.Kernels.FootHold

/-!
# The counter of a counted loop at each round's head

Layer 2 of the footprint route through a counted loop (docs/proofs/safe.md, "The footprint
through a counted loop (plan)"): `Kernel.loopOf_counter`, for every program and kernel whose chain
`Kernel.loopOf` reads (MojoProof/Kernels/FootLoop.lean), the counter's value at the head of each
round, its bound, and the header's branch: its exit selects the round exactly when the counter is
below the trip, which says nothing of the round's obligations. The lemmas it reads on paths whose
blocks end in `phi` exits (MojoProof/Kernels/FootEval.lean's are on paths with none):
`Kernel.nodeOf` and `Kernel.keyOf` on a context of one summary (`Kernel.nodeOf_one`,
`Kernel.keyOf_one_inl`, `Kernel.keyIs_one`); the step (`Kernel.isInc_eval`, `Kernel.stepOf_eval`);
the register of a header's phi after an edge (`Kernel.edge_phi`); the guard (`Kernel.guard_dest`,
`Kernel.guard_iff`, `Kernel.guardOf_ok`); the bound through the rounds (`Kernel.boundVal_keep`,
`Kernel.boundVal_last`). Not proved here: that the bound's value is the value `Kernel.tripOf`
reads at the arguments (`Kernel.loopOf_counter`'s premise `hT`).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- The labels and summaries `Valuation.lastWith` reaches do not depend on the valuation: for every
flag, valuation, label, summary and path, its last label and summary are `Kernel.lastOf`'s. -/
theorem Kernel.lastWith_eq (c : Bool) : ∀ (V : Valuation) (l : Nat) (S : Summary)
    (ps : List (Nat × List Cond × Summary)), (V.lastWith c l S ps).2 = Kernel.lastOf l S ps
  | _, _, _, [] => rfl
  | V, l, S, (l', _, S') :: ps => Kernel.lastWith_eq c (V.intoWith c l S) l' S' ps

/-- **A register no block of a flat path sets keeps its value**: for every flag, register `r`,
valuation `V`, label, summary `S` and path `ps` whose blocks before the last enter no block with
phis (`Kernel.flat`), when neither `S` nor a block of `ps` has a register entry for `r`, the
valuation at the path's last block (`Valuation.lastWith`) has `V`'s value at `r`. -/
theorem Kernel.lastWith_regs_keep {c : Bool} {r : Nat} :
    ∀ {V : Valuation} {l : Nat} {S : Summary} {ps : List (Nat × List Cond × Summary)},
    Kernel.flat S ps = true → (S.regs.lookup r).isNone = true →
    ps.all (fun e => (e.2.2.regs.lookup r).isNone) = true →
    (V.lastWith c l S ps).1.regs r = V.regs r
  | _, _, _, [], _, _, _ => rfl
  | V, l, S, (l', ds', S') :: ps, hf, hS, hps => by
    simp only [Kernel.flat, Bool.and_eq_true] at hf
    simp only [List.all_cons, Bool.and_eq_true] at hps
    have hin : (V.intoWith c l S).regs r = V.regs r := by
      have hb : (V.afterWith c S).regs r = V.regs r := by
        show regVal V (vals V S.nodes) S.regs r = V.regs r
        simp only [regVal, Option.isNone_iff_eq_none.1 hS]
      rw [← hb]
      unfold Valuation.intoWith
      split
      · rename_i hp _
        rw [hp] at hf
        simp at hf
      · rfl
    show ((V.intoWith c l S).lastWith c l' S' ps).1.regs r = V.regs r
    exact (Kernel.lastWith_regs_keep hf.2 hps.1 hps.2).trans hin

/-- On a context of one summary, `Kernel.keyOf` gives the register key `.inl r` only for the
register `r` itself: for every fuel, summary, value and register. -/
theorem Kernel.keyOf_one_inl {fuel : Nat} {S : Summary} {v : SVal} {r : Nat}
    (h : Kernel.keyOf fuel [S] v = some (.inl r)) : v = .reg r := by
  cases fuel <;> cases v <;> simp_all [Kernel.keyOf, Kernel.resolve, Kernel.chaseReg]

/-- On a context of one summary `[S]`, `Kernel.nodeOf` finds a node only at a value `.node j`, in
the same context, and the node is `S`'s node `j`: for every fuel, summary, value and result. -/
theorem Kernel.nodeOf_one {fuel : Nat} {S : Summary} {v : SVal} {c : List Summary} {nd : SNode}
    (h : Kernel.nodeOf fuel [S] v = some (c, nd)) :
    ∃ j, v = .node j ∧ c = [S] ∧ S.nodes[j]? = some nd := by
  cases fuel <;> cases v <;> simp_all [Kernel.nodeOf, Kernel.resolve, Kernel.chaseReg]

/-- The value at valuation `W` of a loop bound of the forms `Kernel.keptBound` accepts: a register's
value, or a literal's word at its width; `none` for every other value. -/
def Kernel.boundVal (W : Valuation) : SVal → Option Val
  | .reg r => W.regs r
  | .int w i => some (.bits w (BitVec.ofInt w i))
  | _ => none

/-- A bound with a value (`Kernel.boundVal`) evaluates to it (`SVal.eval`) against every node
list. -/
theorem Kernel.boundVal_eval {W : Valuation} {b : SVal} {x : Val}
    (h : Kernel.boundVal W b = some x) (vs : List (Except Fault Val)) : b.eval W vs = .ok x := by
  cases b <;> simp_all [Kernel.boundVal, SVal.eval, pure, Except.pure]

/-- **The value compared in the step is the header's bound**: for every fuel, summaries `S` and
`H`, valuation `W` and values `a` and `b`, when `b` has a value at `W` (`Kernel.boundVal`) and
the key `bk` at the header (`Kernel.keyOf` on `[H]`), a value `a` of `[S]` with that key
(`Kernel.keyIs`) is `b`. -/
theorem Kernel.keyIs_one {fuel : Nat} {S H : Summary} {W : Valuation} {a b : SVal} {x : Val}
    {bk : Nat ⊕ (Nat × SVal)} (hb : Kernel.boundVal W b = some x)
    (hbk : Kernel.keyOf fuel [H] b = some bk)
    (h : Kernel.keyIs (Kernel.keyOf fuel [S] a) bk = true) : a = b := by
  cases b <;> simp only [Kernel.boundVal, reduceCtorEq] at hb <;>
    cases fuel <;>
    simp only [Kernel.keyOf, Kernel.resolve, Kernel.chaseReg, Option.some.injEq,
      reduceCtorEq] at hbk <;>
    subst hbk <;> cases a <;> simp_all [Kernel.keyOf, Kernel.resolve, Kernel.chaseReg, Kernel.keyIs]

/-- The value of `.node j` against a node list's values is node `j`'s evaluation against the
values of the nodes before it: for every valuation, node list, index, node and value. -/
theorem Kernel.node_eval_ok {V : Valuation} {ns : List SNode} {j : Nat} {nd : SNode} {x : Val}
    (hj : ns[j]? = some nd) (h : (SVal.node j).eval V (vals V ns) = .ok x) :
    nd.eval V (vals V (ns.take j)) = .ok x := by
  simp only [SVal.eval, vals_getElem?, hj, Option.map_some, Option.getD_some] at h
  exact h

/-- `setRegs` at a register that position `k` names and no later position does: the register gets
the `k`-th value. For every register, value, names, values, position and registers. -/
theorem Kernel.setRegs_at {r : Nat} {x : Val} :
    ∀ (rs : List (Option Nat)) (xs : List Val) (k : Nat) (g : Nat → Option Val),
    rs[k]? = some (some r) → xs[k]? = some x → (∀ o ∈ rs.drop (k + 1), o ≠ some r) →
    setRegs rs xs g r = some x := by
  intro rs
  induction rs with
  | nil => intro xs k g h; simp at h
  | cons o rs ih =>
    intro xs k g h hx hd
    cases xs with
    | nil => simp at hx
    | cons y xs =>
      cases k with
      | zero =>
        simp only [List.getElem?_cons_zero, Option.some.injEq] at h hx
        subst h hx
        simp only [setRegs]
        rw [setRegs_of_forall_ne (by simpa using hd)]
        simp
      | succ k =>
        simp only [List.getElem?_cons_succ] at h hx
        simp only [List.drop_succ_cons] at hd
        cases o with
        | none => exact ih xs k g h hx hd
        | some s => exact ih xs k _ h hx hd

/-- The `k`-th operand that `phiOpsL l` reads off a list of phis is the `k`-th phi's result, type
and incoming value from `l` (the first entry of its incoming list labeled `l`): for every label,
phi, type, incoming list, list of statements, operands and position. -/
theorem Kernel.phiOpsL_getElem? {l : Nat} {st : Stmt} {t : Ty} {inc : List (Value × Nat)}
    {v : Value} {l' : Nat} (hinst : st.inst = .phi t inc)
    (hinc : inc.find? (·.2 == l) = some (v, l')) :
    ∀ {sts : List Stmt} {ops : List (Option Nat × Ty × Value)} {k : Nat},
    phiOpsL l sts = some ops → sts[k]? = some st → ops[k]? = some (st.res, t, v)
  | [], _, _, _, hk => by simp at hk
  | st' :: sts, ops, k, h, hk => by
    unfold phiOpsL at h
    split at h
    · rename_i t' inc' hmd hinst'
      split at h
      · rename_i v' w' ops' hf hrest
        simp only [Option.some.injEq] at h
        subst h
        cases k with
        | zero =>
          simp only [List.getElem?_cons_zero, Option.some.injEq] at hk
          subst hk
          rw [hinst] at hinst'
          cases hinst'
          rw [hinc] at hf
          cases hf
          rfl
        | succ k =>
          simp only [List.getElem?_cons_succ] at hk ⊢
          exact Kernel.phiOpsL_getElem? hinst hinc hrest hk
      · cases h
    · cases h

/-- When `evalOps` evaluates a list of phi operands, the `k`-th operand's value evaluates
(`evalV`) and is the `k`-th result: for every scope, operands, results and position. -/
theorem Kernel.evalOps_getElem? {s : Scope} :
    ∀ {ops : List (Option Nat × Ty × Value)} {xs : List Val} {k : Nat} {o : Option Nat} {t : Ty}
    {v : Value}, evalOps s ops = .ok xs → ops[k]? = some (o, t, v) →
    ∃ x, evalV s t v = .ok x ∧ xs[k]? = some x
  | [], _, _, _, _, _, _, hk => by simp at hk
  | (o', t', v') :: ops, xs, k, o, t, v, hx, hk => by
    unfold evalOps at hx
    split at hx
    · rename_i x xs' hv hxs
      simp only [Except.ok.injEq] at hx
      subst hx
      cases k with
      | zero =>
        simp only [List.getElem?_cons_zero, Option.some.injEq, Prod.mk.injEq] at hk
        obtain ⟨rfl, rfl, rfl⟩ := hk
        exact ⟨x, hv, rfl⟩
      | succ k =>
        simp only [List.getElem?_cons_succ] at hk ⊢
        exact Kernel.evalOps_getElem? hxs hk
    · cases hx
    · cases hx

/-- A number `i < 2 ^ (w - 1)` is the signed value of its word of width `w`
(`BitVec.toInt_ofNat_of_lt`). -/
theorem Kernel.toInt_ofNat_small {w i : Nat} (h : i < 2 ^ (w - 1)) :
    (BitVec.ofNat w i).toInt = i := by
  apply BitVec.toInt_ofNat_of_lt
  cases w with
  | zero => simp at h; subst h; decide
  | succ w =>
    simp only [Nat.add_sub_cancel] at h
    rw [Nat.pow_succ]
    omega

/-- **`add` of the word `i` and 1** is the word `i + 1`, for every width, flags and number with
`i + 1 < 2 ^ (w - 1)` (neither `nsw` nor `nuw` is violated there). -/
theorem Kernel.add_one_ok {w w' i : Nat} {fl : IntFlags} {y : Val} (hi : i + 1 < 2 ^ (w - 1))
    (h : lanes2 (fun _ => intBin w .add fl) (.bits w (BitVec.ofNat w i))
      (.bits w' (BitVec.ofInt w' 1)) = .ok y) :
    y = .bits w (BitVec.ofNat w (i + 1)) := by
  simp only [lanes2, intBin] at h
  split at h
  · rename_i hw
    obtain ⟨_, hw'⟩ := hw
    subst w'
    have hpw : 2 ^ (w - 1) ≤ 2 ^ w := Nat.pow_le_pow_right (by omega) (by omega)
    have hw2 : 2 ≤ w := by
      rcases w with _ | _ | w
      · simp at hi
      · simp at hi
      · omega
    have h1 : BitVec.ofInt w 1 = BitVec.ofNat w 1 := by simp
    have hn1 : (BitVec.ofNat w i).toNat = i := by
      rw [BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
    have hp1 : 1 < 2 ^ (w - 1) := by omega
    have hn2 : (BitVec.ofNat w 1).toNat = 1 := by
      rw [BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
    have ht1 : (BitVec.ofNat w i).toInt = i := Kernel.toInt_ofNat_small (by omega)
    have ht2 : (BitVec.ofNat w 1).toInt = 1 := Kernel.toInt_ofNat_small (by omega)
    have hp : (2 : Int) ^ (w - 1) = ((2 ^ (w - 1) : Nat) : Int) := (Int.natCast_pow 2 (w - 1)).symm
    simp only [intBits, BitVec.cast_eq, h1, hn1, hn2, ht1, ht2, outS, hp, BitVec.ofNat_add_ofNat,
      pure, Except.pure, Except.ok.injEq] at h
    have hd1 : decide (i + 1 ≥ 2 ^ w) = false := by simp; omega
    have hd2 : decide (-(((2 ^ (w - 1) : Nat) : Int)) ≤ (i : Int) + 1 ∧
        (i : Int) + 1 < ((2 ^ (w - 1) : Nat) : Int)) = true := by simp; omega
    rw [hd1, hd2] at h
    simp at h
    exact h.symm
  · cases h

/-- **The increment `Kernel.isInc` reads computes `i + 1`**: for every fuel, width, summary `S`,
register `r`, value `v` and valuation `U`, when `v` of `[S]` is `add r 1` at width `w` and
evaluates to `y` at `U`, `U` holds the word `i` at `r` and `i + 1 < 2 ^ (w - 1)`, then `y` is the
word `i + 1`. -/
theorem Kernel.isInc_eval {fuel w : Nat} {S : Summary} {r : Nat} {v : SVal} {U : Valuation}
    {i : Nat} {y : Val} (h : Kernel.isInc fuel w [S] (.inl r) v = true)
    (hv : v.eval U (vals U S.nodes) = .ok y)
    (hr : U.regs r = some (.bits w (BitVec.ofNat w i))) (hi : i + 1 < 2 ^ (w - 1)) :
    y = .bits w (BitVec.ofNat w (i + 1)) := by
  unfold Kernel.isInc at h
  split at h
  · rename_i c₁ fl w₁ x w₂ hn
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨rfl, hk⟩ := h
    obtain ⟨j, rfl, rfl, hj⟩ := Kernel.nodeOf_one hn
    have hx := Kernel.keyOf_one_inl hk
    subst hx
    obtain ⟨a, b, ha, hb, hab⟩ := SNode.eval_bin_ok (Kernel.node_eval_ok hj hv)
    simp only [SVal.eval, hr, pure, Except.pure, Except.ok.injEq] at ha hb
    subst ha hb
    exact Kernel.add_one_ok hi hab
  · cases h

/-- **The step `Kernel.stepOf` reads computes `i + 1` below the bound**: for every fuel, width,
summaries `H` and `S`, register `r`, bound `b` with key `bk` at `[H]` and value the word `B` at
`U`, and value `v` of `[S]` evaluating to `y` at `U`, when `U` holds the word `i` at `r`, `i` is
not `B` and `i + 1 < 2 ^ (w - 1)`, `y` is the word `i + 1`: both forms, `add r 1` and `select
(icmp eq r b), r, add r 1` (either operand order of the `icmp`), whose condition is false
since `i` is not `B`. -/
theorem Kernel.stepOf_eval {fuel w : Nat} {H S : Summary} {r : Nat} {b : SVal}
    {bk : Nat ⊕ (Nat × SVal)} {v : SVal} {U : Valuation} {i : Nat} {B : BitVec w} {y : Val}
    (h : Kernel.stepOf fuel w [S] (.inl r) bk v = true) (hbk : Kernel.keyOf fuel [H] b = some bk)
    (hb : Kernel.boundVal U b = some (.bits w B)) (hv : v.eval U (vals U S.nodes) = .ok y)
    (hr : U.regs r = some (.bits w (BitVec.ofNat w i))) (hne : BitVec.ofNat w i ≠ B)
    (hi : i + 1 < 2 ^ (w - 1)) :
    y = .bits w (BitVec.ofNat w (i + 1)) := by
  unfold Kernel.stepOf at h
  simp only [Bool.or_eq_true] at h
  rcases h with h | h
  · exact Kernel.isInc_eval h hv hr hi
  · split at h
    · rename_i c₁ t cc x y' hn
      obtain ⟨j, rfl, rfl, hj⟩ := Kernel.nodeOf_one hn
      simp only [Bool.and_eq_true, beq_iff_eq] at h
      obtain ⟨⟨hkx, hinc⟩, hc⟩ := h
      have hx := Kernel.keyOf_one_inl hkx
      subst hx
      obtain ⟨cv, a, yv, hcv, ha, hyv, hsel⟩ := SNode.eval_select_ok (Kernel.node_eval_ok hj hv)
      have hy := Kernel.isInc_eval hinc hyv hr hi
      subst hy
      split at hc
      · rename_i c₂ w₁ a' b' hn'
        obtain ⟨j', rfl, rfl, hj'⟩ := Kernel.nodeOf_one hn'
        simp only [Bool.and_eq_true, beq_iff_eq, Bool.or_eq_true] at hc
        obtain ⟨hw1, hc⟩ := hc
        subst w₁
        obtain ⟨p1, p2, hp1, hp2, hcmp⟩ := SNode.eval_icmp_ok (Kernel.node_eval_ok hj' hcv)
        have hBv := Kernel.boundVal_eval hb (vals U S.nodes)
        have hcf : cv = Val.ofBool false := by
          rcases hc with ⟨ha', hb'⟩ | ⟨ha', hb'⟩
          · have := Kernel.keyOf_one_inl ha'
            subst this
            have := Kernel.keyIs_one hb hbk hb'
            subst this
            simp only [SVal.eval, hr, pure, Except.pure, Except.ok.injEq] at hp1
            rw [hBv] at hp2
            cases hp2
            subst hp1
            have hq : (BitVec.ofNat w i == B) = false := beq_false_of_ne hne
            simp [icmpV, lanes2, strict2, ICmp.holds, hq, pure, Except.pure] at hcmp
            exact hcmp.symm
          · have := Kernel.keyOf_one_inl hb'
            subst this
            have := Kernel.keyIs_one hb hbk ha'
            subst this
            simp only [SVal.eval, hr, pure, Except.pure, Except.ok.injEq] at hp2
            rw [hBv] at hp1
            cases hp1
            subst hp2
            have hq : (B == BitVec.ofNat w i) = false := beq_false_of_ne (Ne.symm hne)
            simp [icmpV, lanes2, strict2, ICmp.holds, hq, pure, Except.pure] at hcmp
            exact hcmp.symm
        subst hcf
        simp [selectV, selectV.pick, Val.ofBool, pure, Except.pure] at hsel
        exact hsel.symm
      · cases hc
    · cases h


/-- The loop bound's value at valuation `W`: the header `H`'s exit is a conditional branch (`cond`
or `phi`) on its node `j`, an `icmp` of width `w` whose second operand `b` has the value `.bits w
B` at `W` (`Kernel.boundVal`). -/
def Kernel.BoundAt (H : Summary) (W : Valuation) (w : Nat) (B : BitVec w) : Prop :=
  ∃ cnd d e j p x b, (H.exit = .cond cnd d e ∨ H.exit = .phi cnd d e) ∧ cnd = .node j ∧
    H.nodes[j]? = some (.icmp p w x b) ∧ Kernel.boundVal W b = some (.bits w B)

/-- The phis of block `h` evaluate on the edge from the last block of the path `(l, _, S) :: ps`
from `V`: `phiOps` gives their operands from that block, and they evaluate (`evalOps`) in the scope
at its end, the scope `Valuation.intoWith` enters `h` with. Without it `Valuation.intoWith` keeps
the registers of `Valuation.afterWith`. -/
def Kernel.PhisOn (c : Bool) (fn : Func) (h : Nat) (V : Valuation) (l : Nat) (S : Summary)
    (ps : List (Nat × List Cond × Summary)) : Prop :=
  ∃ ops xs, phiOps fn (V.lastWith c l S ps).2.1 h = some ops ∧
    evalOps ((V.lastWith c l S ps).1.ctx.scope
      ((V.lastWith c l S ps).1.afterWith c (V.lastWith c l S ps).2.2).mem
      ((V.lastWith c l S ps).1.frameAtWith c (V.lastWith c l S ps).2.1 (V.lastWith c l S ps).2.2)
      ((V.lastWith c l S ps).1.k + (V.lastWith c l S ps).2.2.len)) ops = .ok xs

/-- **The register of a header's phi after an edge into it**: for every flag, function `fn`,
valuation `W` of `fn`, header `h`, position, path `(l, ds, S) :: ps` from `W` whose last exit is a
`phi` exit (`EdgeWith` and `Kernel.PhisOn`), and phi `st` at position `k` of `h`'s phis that sets
register `r` with no later phi setting it, whose incoming value from the path's last block is `v`:
`v` evaluates to some `y` in the scope at that block's end, and the valuation at `h`
(`Valuation.roundWith`) holds `y` at `r`. -/
theorem Kernel.edge_phi {c : Bool} {fn : Func} {W : Valuation} {h p l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)} {hb : LLVM.Block} {k : Nat} {st : Stmt}
    {r : Nat} {t : Ty} {inc : List (Value × Nat)} {v : Value} {l' : Nat}
    (he : EdgeWith c h p W l ds S ps) (hph : Kernel.PhisOn c fn h W l S ps) (hF : W.fn = fn)
    (hx : ((Kernel.lastOf l S ps).2.exit matches .phi _ _ _) = true)
    (hbk : fn.blocks.find? (·.label == h) = some hb)
    (hk : (hb.stmts.toList.takeWhile isPhi)[k]? = some st) (hres : st.res = some r)
    (hlast : ((hb.stmts.toList.takeWhile isPhi).drop (k + 1)).all (·.res != some r) = true)
    (hinst : st.inst = .phi t inc)
    (hinc : inc.find? (·.2 == (Kernel.lastOf l S ps).1) = some (v, l')) :
    ∃ y, evalV ((W.lastWith c l S ps).1.ctx.scope
        ((W.lastWith c l S ps).1.afterWith c (W.lastWith c l S ps).2.2).mem
        ((W.lastWith c l S ps).1.frameAtWith c (W.lastWith c l S ps).2.1 (W.lastWith c l S ps).2.2)
        ((W.lastWith c l S ps).1.k + (W.lastWith c l S ps).2.2.len)) t v = .ok y ∧
      (Valuation.roundWith c l S ps W).regs r = some y := by
  obtain ⟨ops, xs, hops, hxs⟩ := hph
  have hq := Kernel.lastWith_eq c W l S ps
  rw [← hq] at hx hinc
  obtain ⟨x, a, b, hxe⟩ : ∃ x a b, (W.lastWith c l S ps).2.2.exit = .phi x a b := by
    revert hx
    cases (W.lastWith c l S ps).2.2.exit <;> simp
  have hF' : (W.lastWith c l S ps).1.fn = fn := (Valuation.lastWith_k c W l S ps).2.1.trans hF
  have hops' : phiOpsL (W.lastWith c l S ps).2.1 (hb.stmts.toList.takeWhile isPhi) = some ops := by
    simpa only [phiOps, hbk] using hops
  have hok := Kernel.phiOpsL_getElem? hinst hinc hops' hk
  obtain ⟨y, hy, hxk⟩ := Kernel.evalOps_getElem? hxs hok
  have hmap := (mapM_phiVal hops' hxs).2
  refine ⟨y, hy, ?_⟩
  show ((W.lastWith c l S ps).1.intoWith c (W.lastWith c l S ps).2.1
    (W.lastWith c l S ps).2.2).regs r = some y
  rw [Valuation.intoWith_regs_phi hxe he.2.1 hF' hops hxs r]
  refine Kernel.setRegs_at _ _ k _ ?_ hxk ?_
  · simp [hok, hres]
  · intro o ho
    rw [hmap] at ho
    simp only [← List.map_drop, List.mem_map] at ho
    obtain ⟨st', hst', rfl⟩ := ho
    have := List.all_eq_true.1 hlast st' hst'
    simpa using this

/-- A register operand that evaluates to `y` has the value `y` in the scope's registers. -/
theorem Kernel.evalV_loc_inv {s : Scope} {t : Ty} {r : Nat} {y : Val}
    (h : evalV s t (.loc r) = .ok y) : s.regs r = some y := by
  cases hs : s.regs r with
  | none => simp [evalV, hs] at h
  | some x => rw [evalV_loc hs] at h; cases h; rfl

/-- A round's premises (`RoundWith`) give the header's exit's target: the round's second block,
or the header on a round of one block. For every flag, header, position, conditions, summary,
round and valuation. -/
theorem Kernel.round_dest {c : Bool} {h p : Nat} {ds : List Cond} {H : Summary}
    {B : List (Nat × List Cond × Summary)} {W : Valuation} (hr : RoundWith c h p ds H B W) :
    H.exit.dest W (vals W H.nodes) = some ((B.head?.map (·.1)).getD h) := by
  cases B with
  | nil => exact hr.2.1
  | cons e B => obtain ⟨l', ds', S'⟩ := e; exact hr.1.2.1

/-- The header's exit's target from its comparison: for every valuation, summary `H` whose exit is
a conditional branch on its node `j`, an `icmp p` of width `w` whose operands evaluate to the
words `I` and `B`, the target is `d` when `p` holds of `I` and `B` and `e` otherwise. -/
theorem Kernel.guard_dest {W : Valuation} {H : Summary} {cnd : SVal} {d e j w : Nat} {p : ICmp}
    {x b : SVal} {I B : BitVec w} (hx : H.exit = .cond cnd d e ∨ H.exit = .phi cnd d e)
    (hc : cnd = .node j) (hj : H.nodes[j]? = some (.icmp p w x b))
    (hI : ∀ vs, x.eval W vs = .ok (.bits w I)) (hB : ∀ vs, b.eval W vs = .ok (.bits w B)) :
    H.exit.dest W (vals W H.nodes) = some (if p.holds I B then d else e) := by
  subst hc
  have he : (SNode.icmp p w x b).eval W (vals W (H.nodes.take j)) =
      .ok (Val.ofBool (p.holds I B)) := by
    simp only [SNode.eval, hI, hB]
    simp [bind, Except.bind, icmpV, lanes2, strict2, pure, Except.pure]
  have hv : (SVal.node j).eval W (vals W H.nodes) = .ok (Val.ofBool (p.holds I B)) :=
    SVal.eval_node (vals_getElem?_eval hj he)
  rcases hx with hx | hx <;> rw [hx]
  · show Exit.target W (vals W H.nodes) (.cond (.node j) d e) = _
    simp only [Exit.target, hv]
    cases p.holds I B <;> rfl
  · simp only [Exit.dest, hv]
    cases p.holds I B <;> rfl

/-- **The comparisons `Kernel.ltPol` accepts are a signed `<`**: for every predicate `p` and
polarity `pol` that `Kernel.ltPol` accepts and targets `d` and `e` of which the one `pol` names is
`n` and the other is not, the branch goes to `n` exactly when `I.toInt < B.toInt`. -/
theorem Kernel.guard_iff {p : ICmp} {pol : Bool} {w d e n : Nat} {I B : BitVec w}
    (hp : Kernel.ltPol p pol = true)
    (hde : (d = n ∧ e ≠ n ∧ pol = true) ∨ (e = n ∧ d ≠ n ∧ pol = false)) :
    (if p.holds I B then d else e) = n ↔ I.toInt < B.toInt := by
  cases p <;> cases pol <;> simp [Kernel.ltPol, Kernel.idxLt] at hp <;>
    rcases hde with ⟨h1, h2, h3⟩ | ⟨h1, h2, h3⟩ <;> simp at h3 <;> subst h1 <;>
    simp [ICmp.holds, BitVec.slt_eq_decide, BitVec.sle_eq_decide, h2]

/-- What `Kernel.guardOf` reads: the summary's exit is a conditional branch on `c` with targets `d`
and `e`, one of which is `nxt` and the other not, `pol` telling which. -/
theorem Kernel.guardOf_ok {H : Summary} {nxt : Nat} {c : SVal} {pol : Bool}
    (h : Kernel.guardOf H nxt = .ok (c, pol)) :
    ∃ d e, (H.exit = .cond c d e ∨ H.exit = .phi c d e) ∧
      ((d = nxt ∧ e ≠ nxt ∧ pol = true) ∨ (e = nxt ∧ d ≠ nxt ∧ pol = false)) := by
  unfold Kernel.guardOf at h
  split at h
  · rename_i c' d e hx
    split at h
    · rename_i hde
      simp only [pure, Except.pure, Except.ok.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      simp only [Bool.and_eq_true, beq_iff_eq, bne_iff_ne] at hde
      exact ⟨d, e, .inl hx, .inl ⟨hde.1, hde.2, rfl⟩⟩
    · split at h
      · rename_i hde
        simp only [pure, Except.pure, Except.ok.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        simp only [Bool.and_eq_true, beq_iff_eq, bne_iff_ne] at hde
        exact ⟨d, e, .inl hx, .inr ⟨hde.1, hde.2, rfl⟩⟩
      · cases h
  · rename_i c' d e hx
    split at h
    · rename_i hde
      simp only [pure, Except.pure, Except.ok.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      simp only [Bool.and_eq_true, beq_iff_eq, bne_iff_ne] at hde
      exact ⟨d, e, .inr hx, .inl ⟨hde.1, hde.2, rfl⟩⟩
    · split at h
      · rename_i hde
        simp only [pure, Except.pure, Except.ok.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        simp only [Bool.and_eq_true, beq_iff_eq, bne_iff_ne] at hde
        exact ⟨d, e, .inr hx, .inr ⟨hde.1, hde.2, rfl⟩⟩
      · cases h
  · cases h

/-- The bound keeps its value through the rounds: for every flag, function `fn`, header, summary,
round, valuation `W` of `fn`, bound `b` that `Kernel.keptBound` accepts and value, and every
number `i` of rounds (`Valuation.roundWith`). -/
theorem Kernel.boundVal_keep {c : Bool} {fn : Func} {h : Nat} {H : Summary}
    {B : List (Nat × List Cond × Summary)} {W : Valuation} {b : SVal} {x : Val}
    (hk : Kernel.keptBound fn H B b = true) (hF : W.fn = fn) (hb : Kernel.boundVal W b = some x)
    (i : Nat) : Kernel.boundVal ((Valuation.roundWith c h H B)^[i] W) b = some x := by
  cases b with
  | reg rb =>
    simp only [Kernel.keptBound, Bool.and_eq_true, Bool.not_eq_true'] at hk
    exact Valuation.iterate_regs_keep hF hk.1 hk.2 hb i
  | int w' i' => exact hb
  | _ => simp [Kernel.boundVal] at hb

/-- The bound keeps its value to the round's last block (`Valuation.lastWith`), for every flag,
function, label, summary, flat round (`Kernel.flat`), valuation, accepted bound and value. -/
theorem Kernel.boundVal_last {c : Bool} {fn : Func} {l : Nat} {H : Summary}
    {B : List (Nat × List Cond × Summary)} {W : Valuation} {b : SVal} {x : Val}
    (hk : Kernel.keptBound fn H B b = true) (hf : Kernel.flat H B = true)
    (hb : Kernel.boundVal W b = some x) :
    Kernel.boundVal (W.lastWith c l H B).1 b = some x := by
  cases b with
  | reg rb =>
    simp only [Kernel.keptBound, Bool.and_eq_true, List.all_cons, List.all_map] at hk
    exact (Kernel.lastWith_regs_keep hf hk.2.1 hk.2.2).trans hb
  | int w' i' => exact hb
  | _ => simp [Kernel.boundVal] at hb

/-- **What a successful `Kernel.loopOfChain` checked**, for every kernel `fn`, chain `C` with one
loop `L` (`hL`) and counted loop `F` it gives: at some fuel, the header's guard toward the round
(`Kernel.guardOf`) is the condition `cnd` at polarity `pol`, a node `icmp p w x b` of the header
(`Kernel.nodeOf`) that `Kernel.ltPol` reads as a signed test below a bound; `x` is the register
`r` at the header's entry and `b` an operand of key `bk` (`Kernel.keyOf`) that the rounds keep
(`Kernel.keptBound`), of which `Kernel.tripOf` reads `trip` in the header's context after the
path into the loop; the header block `hb` of `fn` has `r` as the `k`-th of its leading phis
(`st`, an integer phi at width `w` with incoming list `inc`, no later phi setting `r`), whose
value on the edge into the loop is the literal 0 and on the edge back a register `r'`; no block
of the round sets `r`; the round is flat (`Kernel.flat`); the edge into the loop and the edge
back enter the header's phis; the round's last block sets `r'` to `v`, a step of 1 from `r`
(`Kernel.stepOf`); and `F` is `⟨L.h, r, trip⟩`. The checks `Kernel.loopOfChain` runs, read back
in order; `Kernel.loopOf_counter` and `Kernel.loopOf_trip` take them from here. -/
theorem Kernel.loopOfChain_ok {fn : Func} {C : LoopChain} {F : Kernel.FootLoop} {L : LoopSeg}
    (hL : C.loops = [L]) (h : Kernel.loopOfChain fn C = .ok F) :
    ∃ (fuel : Nat) (cnd : SVal) (pol : Bool) (c₁ : List Summary) (p : ICmp) (w : Nat)
      (x b : SVal) (r : Nat) (bk : Nat ⊕ (Nat × SVal)) (trip : Kernel.Extent) (hb : LLVM.Block) (k : Nat)
      (st : Stmt) (inc : List (Value × Nat)) (l0 r' l' : Nat) (v : SVal),
      Kernel.guardOf L.H ((L.B.head?.map (·.1)).getD L.h) = .ok (cnd, pol) ∧
      Kernel.nodeOf fuel [L.H] cnd = some (c₁, .icmp p w x b) ∧
      Kernel.ltPol p pol = true ∧
      Kernel.keyOf fuel c₁ x = some (.inl r) ∧
      Kernel.keyOf fuel c₁ b = some bk ∧
      Kernel.keptBound fn L.H L.B b = true ∧
      Kernel.tripOf fn fuel w (L.H :: (((C.l, C.ds, C.S) :: C.E).map (·.2.2)).reverse) b =
        some trip ∧
      fn.blocks.find? (·.label == L.h) = some hb ∧
      (hb.stmts.toList.takeWhile isPhi).findIdx? (·.res == some r) = some k ∧
      (hb.stmts.toList.takeWhile isPhi)[k]? = some st ∧
      ((hb.stmts.toList.takeWhile isPhi).drop (k + 1)).all (·.res != some r) = true ∧
      st.inst = .phi (.int w) inc ∧
      inc.find? (·.2 == (Kernel.lastOf C.l C.S C.E).1) = some (.int 0, l0) ∧
      inc.find? (·.2 == (Kernel.lastOf L.h L.H L.B).1) = some (.loc r', l') ∧
      ((L.h, L.dh, L.H) :: L.B).all (fun e => (e.2.2.regs.lookup r).isNone) = true ∧
      Kernel.flat L.H L.B = true ∧
      ((Kernel.lastOf C.l C.S C.E).2.exit matches .phi _ _ _) = true ∧
      ((Kernel.lastOf L.h L.H L.B).2.exit matches .phi _ _ _) = true ∧
      (Kernel.lastOf L.h L.H L.B).2.regs.lookup r' = some v ∧
      Kernel.stepOf fuel w [(Kernel.lastOf L.h L.H L.B).2] (.inl r) bk v = true ∧
      F = ⟨L.h, r, trip⟩ := by
  unfold Kernel.loopOfChain at h
  simp only [hL] at h
  split at h
  rotate_left
  · cases h
  rw [Except.bind_eq_ok] at h
  obtain ⟨⟨cnd, pol⟩, hg, h⟩ := h
  simp only at h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  split at h
  rotate_left
  · cases h
  rename_i _ c₁ p w₀ x b hn _ hpol _ r hx _ bk hbk _ hkept _ trip htrip _ hb hhb _ k hk _ st hst
    _ hdrop _ w' inc hinst _ hww _ i₀ l0 hinit _ hi0 _ r' l' hlat _ hfree _ hflat _ hexits _ v hv _
    hstep
  simp only [pure, Except.pure, Except.ok.injEq] at h
  have hw' : w' = w₀ := by simpa using hww
  subst w'
  have hi0' : i₀ = 0 := by simpa using hi0
  subst i₀
  simp only [Bool.and_eq_true] at hexits
  exact ⟨_, cnd, pol, c₁, p, w₀, x, b, r, bk, trip, hb, k, st, inc, l0, r', l', v, hg, hn, hpol, hx,
    hbk, hkept, htrip, hhb, hk, hst, hdrop, hinst, hinit, hlat, hfree, hflat, hexits.1, hexits.2,
    hv, hstep, h.symm⟩

/-- **The counter at each round's head**, for every program `P`, kernel `fn`, flag `c` and result
`(C, F)` of `Kernel.loopOf P fn c` (`hl`: the chain is `fn`'s own, `Kernel.chainOf P fn c`), with
`L` the chain's one loop (`hL`). The heads are the iterates `(Valuation.roundWith c L.h L.H
L.B)^[n] V₀` from `V₀ = Valuation.roundWith c C.l C.S C.E V`, the valuation at the header after
the path into the loop: the states `LoopIterWith` iterates, at which `RetLsWith.of_iter` reads an
invariant. Premises: `V` is a valuation of `fn` (`hF`); the header's bound has the value `B` at
`V₀` (`hB`, `Kernel.BoundAt`); `B.toInt.toNat` is the trip's value at the arguments `args` (`hT`,
the value `Kernel.tripOf` reads, not proved here); the premises of the path into the loop and of
its edge into the header (`hin`, `EdgeWith`), and the header's phis evaluating on that edge
(`hpin`, `Kernel.PhisOn`); the premises of the first `n` rounds (`RoundWith`) with their phis
(`hR`). Conclusions at the head after `n` rounds: `F.head` is the header; `n ≤ F.trip.eval args`;
the counter's register `F.ctr` holds the word `n` of the comparison's width `w`; and the header
selects the round (its exit goes to the round's block after the header, the header itself on a
round of one block) exactly when `n < F.trip.eval args`. That is the branch's destination alone
and says nothing of the round's obligations: `hR` holds for the rounds before `n` only, so at
`n = 0` the header can select a round whose first load faults. From a head at `i < F.trip.eval
args` the next head holds `i + 1` (the conclusion at `n = i + 1`). -/
theorem Kernel.loopOf_counter {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hF : V.fn = fn) {w : Nat} {B : BitVec w}
    (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B) {args : List Val}
    (hT : B.toInt.toNat = F.trip.eval args)
    (hin : EdgeWith c L.h L.p V C.l C.ds C.S C.E) (hpin : Kernel.PhisOn c fn L.h V C.l C.S C.E)
    (n : Nat)
    (hR : ∀ i < n, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B) :
    F.head = L.h ∧ n ≤ F.trip.eval args ∧
      ((Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V)).regs F.ctr =
        some (.bits w (BitVec.ofNat w n)) ∧
      (L.H.exit.dest ((Valuation.roundWith c L.h L.H L.B)^[n]
          (Valuation.roundWith c C.l C.S C.E V))
        (vals ((Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V))
          L.H.nodes) = some ((L.B.head?.map (·.1)).getD L.h) ↔ n < F.trip.eval args) := by
  unfold Kernel.loopOf at hl
  rw [Except.bind_eq_ok] at hl
  obtain ⟨C', hC', hl⟩ := hl
  rw [Except.bind_eq_ok] at hl
  obtain ⟨F', hF', hl⟩ := hl
  simp only [pure, Except.pure, Except.ok.injEq, Prod.mk.injEq] at hl
  obtain ⟨rfl, rfl⟩ := hl
  clear hC'
  obtain ⟨_, cnd, pol, c₁, p, w₀, x, b, r, bk, trip, hb, k, st, inc, l0, r', l', v, hg, hn, hpol,
    hx, hbk, hkept, htrip, hhb, hk, hst, hdrop, hinst, hinit, hlat, hfree, hflat, hex₁, hex₂, hv,
    hstep, rfl⟩ := Kernel.loopOfChain_ok hL hF'
  obtain ⟨j, rfl, rfl, hj⟩ := Kernel.nodeOf_one hn
  have hxr := Kernel.keyOf_one_inl hx
  subst hxr
  obtain ⟨d, e, hde_exit, hde⟩ := Kernel.guardOf_ok hg
  obtain ⟨cnd', d', e', j', p', x', b', hx', hc', hj', hbv⟩ := hB
  subst hc'
  have hjj : SVal.node j = SVal.node j' := by
    rcases hde_exit with h1 | h1 <;> rcases hx' with h2 | h2 <;> rw [h1] at h2 <;>
      simp only [Exit.cond.injEq, Exit.phi.injEq, reduceCtorEq] at h2 <;> exact h2.1
  simp only [SVal.node.injEq] at hjj
  subst hjj
  rw [hj] at hj'
  simp only [Option.some.injEq, SNode.icmp.injEq] at hj'
  obtain ⟨hp', hw0, hx'', hb''⟩ := hj'
  subst p' w₀ x' b'
  simp only [List.all_cons, Bool.and_eq_true] at hfree
  have hres : st.res = some r := by
    have := List.of_findIdx?_eq_some hk
    rw [hst] at this
    simpa using this
  have hF0 : (Valuation.roundWith c C'.l C'.S C'.E V).fn = fn :=
    (Valuation.roundWith_k c C'.l C'.S C'.E 1 V).2.1.trans hF
  have hFm : ∀ m, ((Valuation.roundWith c L.h L.H L.B)^[m]
      (Valuation.roundWith c C'.l C'.S C'.E V)).fn = fn := fun m =>
    (Valuation.roundWith_k c L.h L.H L.B m _).2.1.trans hF0
  have hTlt : B.toInt.toNat < 2 ^ (w - 1) := by
    have h1 := BitVec.toInt_lt (x := B)
    have h2 : ((2 ^ (w - 1) : Nat) : Int) = (2 : Int) ^ (w - 1) := Int.natCast_pow 2 (w - 1)
    have h3 := Nat.two_pow_pos (w - 1)
    omega
  have h0 : (Valuation.roundWith c C'.l C'.S C'.E V).regs r =
      some (.bits w (BitVec.ofNat w 0)) := by
    obtain ⟨y, hy, hr0⟩ := Kernel.edge_phi hin hpin hF hex₁ hhb hst hres hdrop hinst hinit
    have := hy.symm.trans (evalV_int_ofNat _ w 0)
    cases this
    exact hr0
  have hguard : ∀ m, ((Valuation.roundWith c L.h L.H L.B)^[m]
      (Valuation.roundWith c C'.l C'.S C'.E V)).regs r = some (.bits w (BitVec.ofNat w m)) →
      m ≤ B.toInt.toNat →
      (L.H.exit.dest ((Valuation.roundWith c L.h L.H L.B)^[m]
          (Valuation.roundWith c C'.l C'.S C'.E V))
        (vals ((Valuation.roundWith c L.h L.H L.B)^[m] (Valuation.roundWith c C'.l C'.S C'.E V))
          L.H.nodes) = some ((L.B.head?.map (·.1)).getD L.h) ↔ m < B.toInt.toNat) := by
    intro m hm hle
    have hbm := Kernel.boundVal_keep (c := c) (h := L.h) hkept hF0 hbv m
    rw [Kernel.guard_dest hde_exit rfl hj (fun vs => SVal.eval_reg hm) (Kernel.boundVal_eval hbm),
      Option.some.injEq, Kernel.guard_iff hpol hde]
    have hsm : m < 2 ^ (w - 1) := by omega
    rw [Kernel.toInt_ofNat_small hsm]
    omega
  have hstep' : ∀ m, m < n → ((Valuation.roundWith c L.h L.H L.B)^[m]
      (Valuation.roundWith c C'.l C'.S C'.E V)).regs r = some (.bits w (BitVec.ofNat w m)) →
      m ≤ B.toInt.toNat → m < B.toInt.toNat ∧ ((Valuation.roundWith c L.h L.H L.B)^[m + 1]
        (Valuation.roundWith c C'.l C'.S C'.E V)).regs r =
          some (.bits w (BitVec.ofNat w (m + 1))) := by
    intro m hm hr hle
    obtain ⟨hround, hph⟩ := hR m hm
    have hlt : m < B.toInt.toNat := (hguard m hr hle).1 (Kernel.round_dest hround)
    refine ⟨hlt, ?_⟩
    rw [Function.iterate_succ_apply']
    obtain ⟨y, hy, hry⟩ := Kernel.edge_phi hround hph (hFm m) hex₂ hhb hst hres hdrop hinst hlat
    rw [hry]
    have hreg := Kernel.evalV_loc_inv hy
    have hreg' : regVal (((Valuation.roundWith c L.h L.H L.B)^[m]
        (Valuation.roundWith c C'.l C'.S C'.E V)).lastWith c L.h L.H L.B).1
        (vals (((Valuation.roundWith c L.h L.H L.B)^[m]
          (Valuation.roundWith c C'.l C'.S C'.E V)).lastWith c L.h L.H L.B).1
          (((Valuation.roundWith c L.h L.H L.B)^[m]
            (Valuation.roundWith c C'.l C'.S C'.E V)).lastWith c L.h L.H L.B).2.2.nodes)
        (((Valuation.roundWith c L.h L.H L.B)^[m]
          (Valuation.roundWith c C'.l C'.S C'.E V)).lastWith c L.h L.H L.B).2.2.regs r' =
        some y := hreg
    rw [Kernel.lastWith_eq] at hreg'
    simp only [regVal, hv] at hreg'
    have hve := Except.eq_ok_of_toOption hreg'
    have hbU := Kernel.boundVal_last (c := c) (l := L.h) hkept hflat
      (Kernel.boundVal_keep (c := c) (h := L.h) hkept hF0 hbv m)
    have hrU := (Kernel.lastWith_regs_keep (c := c) (l := L.h)
      (V := (Valuation.roundWith c L.h L.H L.B)^[m] (Valuation.roundWith c C'.l C'.S C'.E V))
      hflat hfree.1 hfree.2).trans hr
    have hsm : m < 2 ^ (w - 1) := by omega
    have hne : BitVec.ofNat w m ≠ B := by
      intro hEq
      have h1 := Kernel.toInt_ofNat_small hsm
      rw [hEq] at h1
      rw [h1] at hlt
      simp at hlt
    rw [Kernel.stepOf_eval hstep hbk hbU hve hrU hne (by omega)]
  have hmain : ∀ m, m ≤ n → m ≤ B.toInt.toNat ∧ ((Valuation.roundWith c L.h L.H L.B)^[m]
      (Valuation.roundWith c C'.l C'.S C'.E V)).regs r = some (.bits w (BitVec.ofNat w m)) := by
    intro m
    induction m with
    | zero => intro _; exact ⟨Nat.zero_le _, h0⟩
    | succ m ih =>
      intro hm
      obtain ⟨hle, hr⟩ := ih (by omega)
      exact hstep' m (by omega) hr hle
  obtain ⟨hle, hr⟩ := hmain n (Nat.le_refl n)
  refine ⟨rfl, ?_, hr, ?_⟩
  · rw [← hT]; exact hle
  · rw [← hT]; exact hguard n hr hle

end MojoProof.Sym
