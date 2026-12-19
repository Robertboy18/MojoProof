import MojoProof.Kernels.FootLoopEval

/-!
# The number of rounds a counted loop's header reads, from the reader

`Kernel.loopOf_counter` (MojoProof/Kernels/FootLoopEval.lean) asks `hT`: the header's bound, read
signed and clamped at 0, is the trip `Kernel.tripOf` reads, at the arguments. This file proves
it, for every program, kernel and flag:

* `Kernel.ResAt`: an operand's value along a path, by what `Kernel.resolve` gives (a register of
  the path's start, or an operand of a block of the path at its entry valuation); along the path
  (`Kernel.resAt_path`, by `Kernel.resolve_lastWithAt`) and at the head of a block the path enters
  (`Kernel.resAt_head`: a register no `phi` sets, through the last edge,
  `Valuation.intoWith_regs_keep`);
* `Kernel.paramWord_res` (a word parameter's value is its argument), `Kernel.nodeOf_res` (a node's
  value is its node's), `Kernel.tripWord_res` and `Kernel.tripOf_res` (one case per branch of
  `Kernel.tripWord` and `Kernel.tripOf`: the parameter itself by `Kernel.sTrip_eval`, a widening
  `sext` by `BitVec.toInt_signExtend_of_le`, a widening `zext` (the top bit 0), `llvm.smax` of an
  operand and 0, and a literal);
* `Kernel.tripOf_eval`: the bound's value at the head of the loop is the trip's value;
  `Kernel.loopOf_trip`: what `Kernel.loopOf` reads of the bound; `Kernel.loopOf_counter_args`:
  `Kernel.loopOf_counter` with `hT` proved, on a path into the loop whose blocks before its last
  enter no block with `phi`s (`Kernel.flat`) and arguments the parameters' registers hold;
* the latch's add: `Kernel.intBin_add_wrap` (an `add` without `nuw` and `nsw` is the wrapping
  sum, never `poison`), `Kernel.ctr_succ` and `Kernel.ctr_succ_int` (below a trip count under
  `2 ^ w`, resp. `2 ^ (w - 1)`, the counter's word plus 1 is the word of `n + 1`, whose unsigned,
  resp. signed, value is `n + 1`), `Kernel.ctr_succ_sTrip` (the same below `Kernel.sTrip q w'`
  for a counter of width at least `w'`, by `Kernel.sTrip_lt`).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A path's blocks before the last exit without `phi`s when the path is flat**, for every
label `l`, conditions `ds`, summary `S` and path `ps` with `Kernel.flat S ps`: no block of
`((l, ds, S) :: ps).dropLast` exits by `Exit.phi`. -/
theorem Kernel.flat_dropLast : ∀ {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}, Kernel.flat S ps = true →
    ∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e
  | _, _, _, [], _, b, hb => by simp at hb
  | l, ds, S, (l', ds', S') :: ps, hf, b, hb => by
    simp only [Kernel.flat, Bool.and_eq_true] at hf
    rw [List.dropLast_cons_cons] at hb
    rcases List.mem_cons.1 hb with rfl | hb
    · intro x d e he
      rw [he] at hf
      simp at hf
    · exact Kernel.flat_dropLast hf.2 b hb

/-- **An operand's value along a path, by what it resolves to**: for a valuation `V`, flag `c`,
path `(l, ds, S) :: ps`, fuel, context `ctx`, operand `v` and value `u` (an `Option`): when
`Kernel.resolve fuel ctx v` gives `.inl r`, `u` is `V`'s value of `r`; when it gives
`.inr (ctx', v')`, `ctx'` is the context of the last block of a prefix `qs` of `ps` and `u` is
`v'`'s value at that block's entry valuation (`Valuation.lastWith c`) and node values (`vals`);
no condition when it gives `none`. -/
def Kernel.ResAt (V : Valuation) (c : Bool) (l : Nat) (ds : List Cond) (S : Summary)
    (ps : List (Nat × List Cond × Summary)) (fuel : Nat) (ctx : List Summary) (v : SVal)
    (u : Option Val) : Prop :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => u = V.regs r
  | some (.inr (ctx', v')) => ∃ qs, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx' ∧
      u = (v'.eval (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes)).toOption
  | none => True

/-- **An operand of a block of a path has its value by what it resolves to**, for every flag
`c`, valuation `V`, path `(l, ds, S) :: ps` whose blocks before the last exit without `phi`s,
fuel, prefix `qs` of `ps` and operand `v` of the last block of `(l, ds, S) :: qs`: `Kernel.ResAt`
holds of `v` in that block's context at its value there (`Kernel.resolve_lastWithAt`). -/
theorem Kernel.resAt_path {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e) (fuel : Nat)
    {qs : List (Nat × List Cond × Summary)} (hq : qs <+: ps) (v : SVal) :
    Kernel.ResAt V c l ds S ps fuel (((l, ds, S) :: qs).map (·.2.2)).reverse v
      (v.eval (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes)).toOption := by
  have h := Kernel.resolve_lastWithAt c (V := V) (l := l) (ds := ds) (S := S) fuel (ps := qs)
    (fun b hb => hx b (Kernel.mem_dropLast_prefix hq hb)) v
  unfold Kernel.ResAt
  revert h
  rcases hres : Kernel.resolve fuel (((l, ds, S) :: qs).map (·.2.2)).reverse v
    with _ | (r | ⟨ctx', v'⟩)
  · simp only [hres]; exact fun _ => trivial
  · simp only [hres]; exact id
  · simp only [hres]
    rintro ⟨qs', hq', hc, he⟩
    exact ⟨qs', hq'.trans hq, hc, he⟩

/-- **`Kernel.ResAt` of a register at a block after the first**, for every valuation, flag,
path, fuel `n`, summary `H`, summaries `pre` before it, register `r` and value `u`: at fuel
`n + 1` in the context `H :: pre` it is `u = V.regs r` when no summary of `pre` sets `r`
(`Kernel.chaseReg`), and `Kernel.ResAt` at fuel `n` of the entry the latest such summary gives
it otherwise. -/
theorem Kernel.resAt_reg {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {n : Nat} {H : Summary} {pre : List Summary}
    {r : Nat} {u : Option Val} :
    Kernel.ResAt V c l ds S ps (n + 1) (H :: pre) (.reg r) u ↔
      match Kernel.chaseReg r pre with
      | none => u = V.regs r
      | some (ctx', v) => Kernel.ResAt V c l ds S ps n ctx' v u := by
  unfold Kernel.ResAt
  simp only [Kernel.resolve]
  cases Kernel.chaseReg r pre with
  | none => exact Iff.rfl
  | some p => exact Iff.rfl

/-- **A register at the head of the block a path enters has its value by what it resolves to**,
for every flag `c`, kernel `fn`, valuation `V` of `fn`, path `(l, ds, S) :: ps` whose blocks
before the last exit without `phi`s, register `rb` that no `phi` of `fn` sets
(`Func.phiSets`), summary `H` and fuel: `Kernel.ResAt` holds of `rb` in the context `H` heads
after the path at `rb`'s value after the path and its last edge (`Valuation.roundWith`): the
value a block of the path sets it to, or `V`'s (`Valuation.intoWith_regs_keep`,
`Kernel.chaseReg_lastWithAt`, `Kernel.resAt_path`). -/
theorem Kernel.resAt_head {c : Bool} {fn : Func} {V : Valuation} (hF : V.fn = fn) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e) {rb : Nat}
    (hP : Func.phiSets fn rb = false) (H : Summary) (fuel : Nat) :
    Kernel.ResAt V c l ds S ps fuel (H :: (((l, ds, S) :: ps).map (·.2.2)).reverse) (.reg rb)
      ((Valuation.roundWith c l S ps V).regs rb) := by
  obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx c V l ds S ps
  have hW : (V.lastWith c l S ps).1.fn = fn := (Valuation.lastWith_k c V l S ps).2.1.trans hF
  have hedge : (Valuation.roundWith c l S ps V).regs rb =
      regVal (V.lastWith c l S ps).1
        (vals (V.lastWith c l S ps).1 (V.lastWith c l S ps).2.2.nodes)
        (V.lastWith c l S ps).2.2.regs rb :=
        Valuation.intoWith_regs_keep c hW hP _ _
  cases fuel with
  | zero => exact trivial
  | succ n =>
    rw [Kernel.resAt_reg, hedge]
    have hc := Kernel.chaseReg_lastWithAt c (V := V) hx rb
    have hp := Kernel.resAt_path (c := c) (V := V) hx n (List.prefix_refl ps)
    rw [hpre] at hc hp ⊢
    simp only [List.tail_cons] at hc
    unfold regVal
    simp only [Kernel.chaseReg]
    cases hv : (V.lastWith c l S ps).2.2.regs.lookup rb with
    | some v => exact hp v
    | none =>
      simp only []
      rcases hch : Kernel.chaseReg rb pre with _ | ⟨ctx', v'⟩
      · simp only [hch] at hc ⊢; exact hc
      · simp only [hch] at hc ⊢
        obtain ⟨qs, hq, rfl, he⟩ := hc
        rw [he]
        exact Kernel.resAt_path hx n hq v'

/-- **A word parameter's value is its argument**, for every flag, kernel `fn`, valuation `V`,
path, argument list `args` whose word at each integer parameter `q` of width `w` is what the
registers naming `q` hold in `V` (`hA`), fuel, context, operand `v` and value `u` with
`Kernel.ResAt`: when `Kernel.paramWord` reads `v` as the word parameter `q` of width `w`, `u` is
`args`' word at `q`, of width `w`. -/
theorem Kernel.paramWord_res {c : Bool} {fn : Func} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    {fuel : Nat} {ctx : List Summary} {v : SVal} {u : Option Val} {q w : Nat}
    (hv : Kernel.ResAt V c l ds S ps fuel ctx v u)
    (h : Kernel.paramWord fn fuel ctx v = some (q, w)) :
    ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ u = some (.bits w x) := by
  unfold Kernel.paramWord at h
  split at h
  · rename_i r hres
    simp only [Kernel.ResAt, hres] at hv
    obtain ⟨q', hq', hqw⟩ := Option.bind_eq_some_iff.1 h
    rcases hpq : fn.params[q']? with _ | ⟨ty, a₀, a₁⟩
    · simp [hpq] at hqw
    · rw [hpq] at hqw
      cases ty with
      | int w' =>
        simp only [Option.some.injEq, Prod.mk.injEq] at hqw
        obtain ⟨rfl, rfl⟩ := hqw
        obtain ⟨x, hx, hr⟩ := hA r q' w' hq' (by rw [hpq]; rfl)
        exact ⟨x, hx, hv.trans hr⟩
      | _ => simp at hqw
  · cases h

/-- **A node's value is its node's**, for every flag, valuation, path, fuel, context, operand `v`
and value `u` with `Kernel.ResAt`: when `Kernel.nodeOf` reads `v` as node `nd` of the block
heading `c₁`, `c₁` is the context of the last block of a prefix `qs` of `ps`, `nd` is node `j` of
that block's table, and `u` is `nd`'s value at the block's entry valuation on the values of the
nodes before `j`. -/
theorem Kernel.nodeOf_res {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {fuel : Nat} {ctx : List Summary} {v : SVal}
    {u : Option Val} {c₁ : List Summary} {nd : SNode}
    (hv : Kernel.ResAt V c l ds S ps fuel ctx v u) (h : Kernel.nodeOf fuel ctx v = some (c₁, nd)) :
    ∃ qs j, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = c₁ ∧
      (V.lastWith c l S qs).2.2.nodes[j]? = some nd ∧
      u = (nd.eval (V.lastWith c l S qs).1 (vals (V.lastWith c l S qs).1
        ((V.lastWith c l S qs).2.2.nodes.take j))).toOption := by
  unfold Kernel.nodeOf at h
  split at h
  · rename_i S' pre j hres
    simp only [Kernel.ResAt, hres] at hv
    obtain ⟨qs, hq, hc, hu⟩ := hv
    obtain ⟨pre', hpre'⟩ := Valuation.lastWith_ctx c V l ds S qs
    have hc' := hc
    rw [hpre'] at hc'
    obtain ⟨rfl, rfl⟩ := List.cons.inj hc'
    cases hnd : (V.lastWith c l S qs).2.2.nodes[j]? with
    | none => simp [hnd] at h
    | some nd' =>
      simp only [hnd, Option.map_some, Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      refine ⟨qs, j, hq, hc, hnd, ?_⟩
      rw [hu]
      simp only [SVal.eval, vals_getElem?, hnd, Option.map_some, Option.getD_some]
  · cases h

/-- A literal of `w` bits from 0 below `2 ^ (w - 1)` reads back signed and clamped at 0 as
itself: for every width `w` and integer `i` with `0 ≤ i < 2 ^ (w - 1)`,
`(BitVec.ofInt w i).toInt.toNat = i.toNat`. -/
theorem Kernel.toInt_ofInt_small {w : Nat} {i : Int} (h0 : 0 ≤ i) (h1 : i < 2 ^ (w - 1)) :
    (BitVec.ofInt w i).toInt.toNat = i.toNat := by
  obtain ⟨n, rfl⟩ := Int.eq_ofNat_of_zero_le h0
  have hn : n < 2 ^ (w - 1) := by exact_mod_cast h1
  rw [BitVec.ofInt_natCast, Kernel.toInt_ofNat_small hn]

/-- **The rounds below a word operand, at its value**, for every flag, kernel `fn`, valuation
`V`, path `(l, ds, S) :: ps` whose blocks before the last exit without `phi`s, argument list
`args` that the parameters' registers hold (`hA`, as `Kernel.paramWord_res`), fuel, width `w₀`,
context `ctx`, operand `b` and trip `trip` that `Kernel.tripWord` reads, and word `B` of `w₀`
bits that is `b`'s value by `Kernel.ResAt`: `B.toInt.toNat = trip.eval args`. The parameter
itself by `Kernel.sTrip_eval`; its `sext` from fewer bits, whose signed value is the parameter's
(`BitVec.toInt_signExtend_of_le`), by `Kernel.sTrip_eval`; its `zext` from fewer bits, whose
top bit is 0, as the parameter's unsigned value. -/
theorem Kernel.tripWord_res {c : Bool} {fn : Func} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    {fuel w₀ : Nat} {ctx : List Summary} {b : SVal} {trip : Kernel.Extent}
    (ht : Kernel.tripWord fn fuel w₀ ctx b = some trip) {B : BitVec w₀}
    (hb : Kernel.ResAt V c l ds S ps fuel ctx b (some (.bits w₀ B))) :
    B.toInt.toNat = trip.eval args := by
  unfold Kernel.tripWord at ht
  split at ht
  · rename_i c₁ w₁ n hn
    split at ht
    · rename_i hw
      subst hw
      obtain ⟨⟨q, w⟩, hqw, ht⟩ := Option.bind_eq_some_iff.1 ht
      split at ht
      · rename_i hlt
        cases ht
        obtain ⟨qs, j, hq, hc, -, hu⟩ := Kernel.nodeOf_res hb hn
        obtain ⟨xv, hxe, hl⟩ := SNode.eval_cast_ok (Except.eq_ok_of_toOption hu.symm)
        have hn' := Kernel.resAt_path (c := c) (V := V) hx fuel hq n
        rw [hc, hxe] at hn'
        obtain ⟨y, hy, hyx⟩ := Kernel.paramWord_res hA hn' hqw
        simp only [Except.toOption, Option.some.injEq] at hyx
        subst hyx
        simp only [lanes, intCast, pure, Except.pure, Except.ok.injEq] at hl
        cases hl
        rw [Kernel.sTrip_eval hy, BitVec.toInt_signExtend_of_le (Nat.le_of_lt hlt)]
      · cases ht
    · cases ht
  · rename_i c₁ w₁ n hn
    split at ht
    · rename_i hw
      subst hw
      obtain ⟨⟨q, w⟩, hqw, ht⟩ := Option.bind_eq_some_iff.1 ht
      split at ht
      · rename_i hlt
        cases ht
        obtain ⟨qs, j, hq, hc, -, hu⟩ := Kernel.nodeOf_res hb hn
        obtain ⟨xv, hxe, hl⟩ := SNode.eval_cast_ok (Except.eq_ok_of_toOption hu.symm)
        have hn' := Kernel.resAt_path (c := c) (V := V) hx fuel hq n
        rw [hc, hxe] at hn'
        obtain ⟨y, hy, hyx⟩ := Kernel.paramWord_res hA hn' hqw
        simp only [Except.toOption, Option.some.injEq] at hyx
        subst hyx
        simp only [lanes, intCast, pure, Except.pure, Except.ok.injEq] at hl
        cases hl
        have hyl : y.toNat < 2 ^ (w₁ - 1) :=
          Nat.lt_of_lt_of_le y.isLt (Nat.pow_le_pow_right (by decide) (by omega))
        have hk : Kernel.wordArg args q = y.toNat := by simp [Kernel.wordArg, hy]
        rw [← BitVec.ofNat_toNat, Kernel.toInt_ofNat_small hyl]
        simp [Kernel.Extent.eval, hk]
      · cases ht
    · cases ht
  · obtain ⟨⟨q, w⟩, hqw, ht⟩ := Option.bind_eq_some_iff.1 ht
    split at ht
    · rename_i hw
      cases ht
      simp only at hw
      subst hw
      obtain ⟨y, hy, hyx⟩ := Kernel.paramWord_res hA hb hqw
      simp only [Option.some.injEq] at hyx
      cases hyx
      exact (Kernel.sTrip_eval hy).symm
    · cases ht

/-- **The rounds below a bound operand, at its value**, for every flag, kernel `fn`, valuation
`V`, path `(l, ds, S) :: ps` whose blocks before the last exit without `phi`s, argument list
`args` that the parameters' registers hold (`hA`), fuel, width `w₀`, context `ctx`, operand `b`
and trip `trip` that `Kernel.tripOf` reads, and word `B` of `w₀` bits that is `b`'s value by
`Kernel.ResAt`: `B.toInt.toNat = trip.eval args`. A literal `i` with `0 ≤ i < 2 ^ (w₀ - 1)`
reads back as itself; `llvm.smax` of `x` and 0 is `x` clamped at 0 (`Kernel.tripWord_res` of
`x`); else `Kernel.tripWord_res` of `b`. -/
theorem Kernel.tripOf_res {c : Bool} {fn : Func} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    {fuel w₀ : Nat} {ctx : List Summary} {b : SVal} {trip : Kernel.Extent}
    (ht : Kernel.tripOf fn fuel w₀ ctx b = some trip) {B : BitVec w₀}
    (hb : Kernel.ResAt V c l ds S ps fuel ctx b (some (.bits w₀ B))) :
    B.toInt.toNat = trip.eval args := by
  unfold Kernel.tripOf at ht
  split at ht
  · rename_i ctx' w' i hres
    split at ht
    · rename_i hi
      cases ht
      simp only [Kernel.ResAt, hres] at hb
      obtain ⟨qs, -, -, hu⟩ := hb
      simp only [SVal.eval, pure, Except.pure, Except.toOption, Option.some.injEq] at hu
      cases hu
      exact Kernel.toInt_ofInt_small hi.2.1 hi.2.2
    · cases ht
  · split at ht
    · rename_i c₁ x w' hn
      have ht : Kernel.tripWord fn fuel w₀ c₁ x = some trip := by
        split at ht <;> first | exact ht | cases ht
      obtain ⟨qs, j, hq, hc, -, hu⟩ := Kernel.nodeOf_res hb hn
      have hu' := Except.eq_ok_of_toOption hu.symm
      simp only [SNode.eval] at hu'
      obtain ⟨X, hX, hu'⟩ := SVal.eval_bind_ok hu'
      have hxr := Kernel.resAt_path (c := c) (V := V) hx fuel hq x
      rw [hc, hX] at hxr
      simp only [SVal.eval, pure, Except.pure, bind, Except.bind] at hu'
      cases X with
      | bits wx Y =>
        simp only [intMinMax, strict2] at hu'
        split at hu'
        · rename_i hww
          subst hww
          simp only [pure, Except.pure, Except.ok.injEq, Val.bits.injEq] at hu'
          obtain ⟨hw', hu'⟩ := hu'
          subst hw'
          have hB := eq_of_heq hu'
          subst hB
          have hY := Kernel.tripWord_res hx hA ht hxr
          rw [← hY]
          simp only [ite_true, BitVec.cast_eq]
          split
          · rename_i hs
            have h0 : Y.toInt < 0 := by simpa [BitVec.slt] using hs
            simp; omega
          · rfl
        · cases hu'
      | _ => simp [intMinMax, strict2, pure, Except.pure] at hu'
    · exact Kernel.tripWord_res hx hA ht hb

/-- **The trip `Kernel.tripOf` reads is the bound's value at the head of the loop**, for every
flag `c`, kernel `fn`, valuation `V` of `fn`, path `(l, ds, S) :: ps` into a block `H` whose
blocks before the last exit without `phi`s (`hx`), argument list `args` that the parameters'
registers hold in `V` (`hA`: for each register `r` naming parameter `q` of type `i<w>`, a word
`x` of `w` bits that is both `args`' word at `q` and `V`'s at `r`), fuel, width `w`, operand `b`
of `H` that is a literal or a register no `phi` of `fn` sets (`hk`), trip that `Kernel.tripOf`
reads of `b` in `H`'s context after the path (`ht`), and word `B` of `w` bits that is `b`'s value
at the head of `H` (`hb`, `Kernel.boundVal` after the path and its last edge): `B`, read signed
and clamped at 0, is the trip at `args`. -/
theorem Kernel.tripOf_eval {c : Bool} {fn : Func} {V : Valuation} (hF : V.fn = fn) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    {H : Summary} {fuel w : Nat} {b : SVal} {trip : Kernel.Extent}
    (hk : ∀ rb, b = .reg rb → Func.phiSets fn rb = false)
    (ht : Kernel.tripOf fn fuel w (H :: (((l, ds, S) :: ps).map (·.2.2)).reverse) b = some trip)
    {B : BitVec w} (hb : Kernel.boundVal (Valuation.roundWith c l S ps V) b = some (.bits w B)) :
    B.toInt.toNat = trip.eval args := by
  cases b with
  | reg rb =>
    have hr : (Valuation.roundWith c l S ps V).regs rb = some (.bits w B) := hb
    have h := Kernel.resAt_head (c := c) hF hx (hk rb rfl) H fuel
    rw [hr] at h
    exact Kernel.tripOf_res hx hA ht h
  | int w' i =>
    simp only [Kernel.boundVal, Option.some.injEq] at hb
    cases hb
    have hres : Kernel.resolve fuel (H :: (((l, ds, S) :: ps).map (·.2.2)).reverse)
        (.int w i) = some (.inr (H :: (((l, ds, S) :: ps).map (·.2.2)).reverse, .int w i)) := by
      cases fuel <;> rfl
    unfold Kernel.tripOf at ht
    rw [hres] at ht
    simp only at ht
    split at ht
    · rename_i hi
      cases ht
      exact Kernel.toInt_ofInt_small hi.2.1 hi.2.2
    · cases ht
  | _ => simp [Kernel.boundVal] at hb

/-- **What `Kernel.loopOf` reads of the header's bound**, for every program `P`, kernel `fn`, flag
`c` and result `(C, F)` of `Kernel.loopOf P fn c` with `L` the chain's one loop, valuation `W`,
width `w` and word `B` with `Kernel.BoundAt L.H W w B`: for some fuel, the bound operand `b` of
the header's comparison is one each round keeps (`Kernel.keptBound`), `Kernel.tripOf` reads
`F.trip` of it at width `w` in the header's context after the path into the loop, and its value
at `W` is `B` (`Kernel.boundVal`). -/
theorem Kernel.loopOf_trip {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {W : Valuation} {w : Nat} {B : BitVec w}
    (hB : Kernel.BoundAt L.H W w B) :
    ∃ fuel b, Kernel.keptBound fn L.H L.B b = true ∧
      Kernel.tripOf fn fuel w (L.H :: (((C.l, C.ds, C.S) :: C.E).map (·.2.2)).reverse) b =
        some F.trip ∧
      Kernel.boundVal W b = some (.bits w B) := by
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
  obtain ⟨d, e, hde_exit, -⟩ := Kernel.guardOf_ok hg
  obtain ⟨cnd', d', e', j', p', x', b', hx', hc', hj', hbv⟩ := hB
  subst hc'
  have hjj : SVal.node j = SVal.node j' := by
    rcases hde_exit with h1 | h1 <;> rcases hx' with h2 | h2 <;> rw [h1] at h2 <;>
      simp only [Exit.cond.injEq, Exit.phi.injEq, reduceCtorEq] at h2 <;> exact h2.1
  simp only [SVal.node.injEq] at hjj
  subst hjj
  rw [hj] at hj'
  simp only [Option.some.injEq, SNode.icmp.injEq] at hj'
  obtain ⟨-, hw0, -, hb''⟩ := hj'
  subst w₀ b'
  exact ⟨_, b, hkept, htrip, hbv⟩

/-- **The counter at each round's head, with the trip's premise proved**: `Kernel.loopOf_counter`
with its premise `hT` (`B.toInt.toNat = F.trip.eval args`) discharged by `Kernel.tripOf_eval`
and `Kernel.loopOf_trip`, for every program `P`, kernel `fn`, flag `c` and result `(C, F)` of
`Kernel.loopOf P fn c` with `L` the chain's one loop. Premises beyond `Kernel.loopOf_counter`'s
others (`hl`, `hL`, `hF`, `hB`, `hin`, `hpin`, `hR`): the path into the loop's blocks before its
last enter no block with `phi`s (`hE`, `Kernel.flat`), and the registers naming each integer
parameter hold in `V` its argument's word in `args` (`hA`, as `Kernel.tripOf_eval`). The same
conclusions at the head after `n` rounds: `F.head` is the header; `n ≤ F.trip.eval args`; the
counter holds the word `n` of the comparison's width `w`; and the header selects the round exactly
when `n < F.trip.eval args`, which says nothing of the round's obligations. -/
theorem Kernel.loopOf_counter_args {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hF : V.fn = fn) {w : Nat} {B : BitVec w}
    (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B)
    (hE : Kernel.flat C.S C.E = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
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
  obtain ⟨fuel, b, hk, ht, hbv⟩ := Kernel.loopOf_trip hl hL hB
  have hk' : ∀ rb, b = .reg rb → Func.phiSets fn rb = false := by
    intro rb hrb
    subst hrb
    simp only [Kernel.keptBound, Bool.and_eq_true, Bool.not_eq_true'] at hk
    exact hk.1
  have hT := Kernel.tripOf_eval (c := c) (ds := C.ds) hF (Kernel.flat_dropLast hE) hA hk' ht hbv
  exact Kernel.loopOf_counter hl hL hF hB hT hin hpin n hR

/-- **`add` without `nuw` and `nsw` wraps**: for every width `w`, flags `fl` with neither and
words `a`, `b` of width `w`, `intBin` gives the word `a + b` (the sum modulo `2 ^ w`), not
`poison`. -/
theorem Kernel.intBin_add_wrap {w : Nat} {fl : IntFlags} (hu : fl.nuw = false)
    (hs : fl.nsw = false) (a b : BitVec w) :
    intBin w .add fl (.bits w a) (.bits w b) = .ok (.bits w (a + b)) := by
  simp only [intBin, and_self, dite_true, BitVec.cast_eq, intBits, hu, hs, Bool.false_and,
    Bool.or_false, Bool.false_eq_true, ↓reduceIte]
  rfl

/-- **The counter's add below the trip count does not overflow**: for every width `w`, count `n`
and trip count `t` with `n < t < 2 ^ w`, the word of `n` plus 1 is the word of `n + 1`, and its
unsigned value is `n + 1`. -/
theorem Kernel.ctr_succ {w n t : Nat} (hn : n < t) (ht : t < 2 ^ w) :
    BitVec.ofNat w n + 1 = BitVec.ofNat w (n + 1) ∧ (BitVec.ofNat w (n + 1)).toNat = n + 1 := by
  have hl : (BitVec.ofNat w (n + 1)).toNat = n + 1 := by
    simp only [BitVec.toNat_ofNat]
    exact Nat.mod_eq_of_lt (by omega)
  refine ⟨BitVec.eq_of_toNat_eq ?_, hl⟩
  rw [hl, BitVec.toNat_add, BitVec.toNat_ofNat]
  show (n % 2 ^ w + 1 % 2 ^ w) % 2 ^ w = n + 1
  rw [Nat.mod_eq_of_lt (a := n) (by omega), Nat.mod_eq_of_lt (a := 1) (by omega),
    Nat.mod_eq_of_lt (by omega)]

/-- **The counter's add below a signed trip count does not overflow signed**: for every width
`w > 0`, count `n` and trip count `t` with `n < t < 2 ^ (w - 1)`, the signed value of the word of
`n + 1` is `n + 1` (a signed comparison of the next counter reads `n + 1`). -/
theorem Kernel.ctr_succ_int {w n t : Nat} (hn : n < t) (ht : t < 2 ^ (w - 1)) (hw : 0 < w) :
    (BitVec.ofNat w (n + 1)).toInt = n + 1 := by
  have h2 : 2 ^ w = 2 * 2 ^ (w - 1) := by
    rw [← Nat.pow_succ']
    congr 1
    omega
  have hl : (BitVec.ofNat w (n + 1)).toNat = n + 1 := by
    simp only [BitVec.toNat_ofNat]
    exact Nat.mod_eq_of_lt (by omega)
  have hs : 2 * (n + 1) < 2 ^ w := by omega
  rw [BitVec.toInt_eq_toNat_cond, hl]
  simp only [hs, ↓reduceIte]
  push_cast
  rfl

/-- **The counter's add below `Kernel.sTrip` does not overflow**, for every argument list `args`,
position `q`, trip width `w'`, counter width `w > 0` with `w' ≤ w` and count `n` below
`(Kernel.sTrip q w').eval args` (a round of a loop whose trip is `Kernel.sTrip q w'`, as at
`off` and e009eac9 with `w' = 32` and a 64-bit counter): the counter's word of `n` plus 1 is the
word of `n + 1`, whose unsigned and signed values are `n + 1` (`Kernel.sTrip_lt`,
`Kernel.ctr_succ`, `Kernel.ctr_succ_int`). -/
theorem Kernel.ctr_succ_sTrip {args : List Val} {q w' w n : Nat} (hw : 0 < w) (hle : w' ≤ w)
    (hn : n < (Kernel.sTrip q w').eval args) :
    BitVec.ofNat w n + 1 = BitVec.ofNat w (n + 1) ∧ (BitVec.ofNat w (n + 1)).toNat = n + 1 ∧
      (BitVec.ofNat w (n + 1)).toInt = n + 1 := by
  have h1 := Kernel.sTrip_lt args q w'
  have h2 : 2 ^ (w' - 1) ≤ 2 ^ (w - 1) := Nat.pow_le_pow_right (by omega) (by omega)
  have h3 : 2 ^ (w - 1) < 2 ^ w := Nat.pow_lt_pow_right (by omega) (by omega)
  exact ⟨(Kernel.ctr_succ hn (by omega)).1, (Kernel.ctr_succ hn (by omega)).2,
    Kernel.ctr_succ_int hn (by omega) hw⟩

end MojoProof.Sym
