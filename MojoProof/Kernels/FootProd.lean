import MojoProof.Kernels.FootIdxEval
import MojoProof.Kernels.FootOf

/-!
# A guard's count that is a product of word parameters

A kernel over a tensor of `outer * axis * inner` cells guards its global index `t` by
`icmp sge t, mul (mul %a %b) %c` taken as false: the count is a product of word parameters, in
the comparison's width, which may wrap. The footprint reads such a count
(`Sym.Kernel.prodParams`, `Sym.Kernel.guardProd` and `Sym.Kernel.prodExt` in
MojoProof/Kernels/FootRead.lean, read by `Sym.Kernel.guardCnt` when no guard's word or literal count
does and the index has no truncation); this module proves the bound it gives, for every kernel
and path:

* `Sym.Kernel.prodParams_val`: such an operand's value is the word of the product of its
  parameters' values (`BitVec.ofNat`: the product modulo `2 ^ w₀`).
* `Sym.Kernel.guardProd_val_lt`: when the guard holds, a number `m` below `2 ^ (W - 1)` whose word
  the compared operand is, is below the product of the parameters' values. The product's word is
  at most the product, so a product that wraps only makes the guard stronger: the bound needs no
  premise on the product's size.
* `Sym.Kernel.prodExt_eval`: the product extent's value, the product of the word arguments.
* `Sym.Kernel.guardProd_lt`: at a launch of a footprint `Kernel.footOf` gives, such a guard on
  the global index bounds the thread's cell by the product extent's value at the arguments, when
  the registers naming each factor hold its argument, a word of `w₀` bits.
* `Sym.Kernel.prodParams_ty`, `Sym.Kernel.guardProd_ty`: each factor is an integer parameter of
  width `w₀`; so at the start's frame its argument is a word of `w₀` bits (`Kernel.Foot.Pre`'s
  field `ints`) that the registers naming it hold (`Sym.Kernel.Foot.Pre.prod_regs`, in
  MojoProof/Kernels/FootAt.lean): the premise `hr` of `Kernel.guardProd_lt` there.
* `Sym.Kernel.guardProd_taken_lt` (in MojoProof/Kernels/FootRun.lean): the bound at a guard the
  path takes to the block after it (`Kernel.taken`), the case of a product count of the access
  proofs (`Kernel.accOf_some`).

One rule for every program of this shape; the module's tests are MojoProofTest/FootProd.lean and
MojoProofTest/ProdFoot.lean.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A product operand's value is the word of its parameters' product**, for every kernel `fn`,
fuel, width `w₀`, valuation `V`, values `val` and depth, and path `(l, ds, S) :: ps` whose blocks
exit without `phi`s: for an operand `b` of its last block that `Kernel.prodParams` reads as the
parameters `qs`, if in `V` the registers naming each of `qs` (`Kernel.paramOf`) hold the word of
`w₀` bits of its value under `val`, and `b` has value `u` at the entry valuation and node values
of the last block, `u` is the word of `w₀` bits of the product of the values (`List.prod`): a
`mul` with no `nuw` or `nsw` flag is the product of its words (`intBits`), which is the word of
the numbers' product modulo `2 ^ w₀`. -/
theorem Kernel.prodParams_val {fn : Func} {fuel w₀ : Nat} {V : Valuation} {val : Nat → Nat} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      ∀ {b : SVal} {qs : List Nat},
      Kernel.prodParams fn fuel w₀ d (((l, ds, S) :: ps).map (·.2.2)).reverse b = some qs →
      (∀ q ∈ qs, ∀ r, Kernel.paramOf fn r = some q →
        V.regs r = some (.bits w₀ (BitVec.ofNat w₀ (val q)))) →
      ∀ {u : Val}, b.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok u →
      u = .bits w₀ (BitVec.ofNat w₀ (qs.map val).prod)
  | 0, _, _, _, _, _, _, _, h, _, _, _ => by simp [Kernel.prodParams] at h
  | d + 1, l, ds, S, ps, hx, b, qs, h, hr, u, hu => by
    unfold Kernel.prodParams at h
    split at h
    · rename_i ctx₁ fl w a c hnd
      split at h
      · rename_i hc
        obtain ⟨hnuw, hnsw, rfl⟩ := hc
        simp only [Option.bind_eq_some_iff, Option.some.injEq] at h
        obtain ⟨qa, hqa, qc, hqc, rfl⟩ := h
        obtain ⟨qs', j, hq, hc₂, hv⟩ := Kernel.nodeOf_lastWith hx hnd hu
        subst hc₂
        have hxq := Kernel.noPhi_prefix hx hq
        obtain ⟨x, y, hxe, hye, hl⟩ := SNode.eval_bin_ok hv
        have hx' := Kernel.prodParams_val d hxq hqa
          (fun q hq' => hr q (List.mem_append_left _ hq')) hxe
        have hy' := Kernel.prodParams_val d hxq hqc
          (fun q hq' => hr q (List.mem_append_right _ hq')) hye
        subst hx' hy'
        simp only [lanes2, intBin, and_self, ↓reduceDIte, BitVec.cast_eq, intBits, hnuw, hnsw,
          Bool.false_and, Bool.or_false, Bool.false_eq_true, ↓reduceIte, pure, Except.pure,
          Except.ok.injEq] at hl
        subst hl
        rw [List.map_append, List.prod_append]
        congr 1
        apply BitVec.eq_of_toNat_eq
        simp only [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mul_mod, Nat.mod_mod]
      · cases h
    · obtain ⟨qw, hqw, rfl⟩ := Option.map_eq_some_iff.1 h
      obtain ⟨hpw, hw⟩ := Option.filter_eq_some_iff.1 hqw
      obtain ⟨q, w⟩ := qw
      simp only [decide_eq_true_eq] at hw
      subst hw
      have hreg := hr q List.mem_cons_self
      rw [Kernel.paramWord_val hx hpw hreg hu]
      simp

/-- **A guard bounds the value its operand has by its product**, for every kernel `fn`, fuel,
valuation `V`, values `val`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and number
`m`: for an operand `y` of the last block of a prefix `(l, ds, S) :: ps₂` of key `k` whose every
value at the entry valuation and node values of that block is the word of `m` of some width `W`
with `m` below `2 ^ (W - 1)`, and a condition `c` of the last block of a prefix
`(l, ds, S) :: ps₁` taken at the value `pol` that `Kernel.guardProd` reads as a comparison saying
an operand of key `k` is below the product of the word parameters `qs` of width `w₀`: if `c` is
`pol` there, and in `V` the registers naming each of `qs` hold the word of `w₀` bits of its value
under `val`, then `m` is below the product of the values. The compared operand has `y`'s value
(`Kernel.keyOf_lastWith`), the product operand is the word of the product modulo `2 ^ w₀`
(`Kernel.prodParams_val`), at most the product, and either reading gives `m` below it
(`Kernel.cmp_lt`). -/
theorem Kernel.guardProd_val_lt {fn : Func} {fuel : Nat} {V : Valuation} {val : Nat → Nat}
    {l : Nat} {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps) {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k) {m : Nat}
    (hy : ∀ u, y.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
        ∃ W, m < 2 ^ (W - 1) ∧ u = .bits W (BitVec.ofNat W m))
    {c : SVal} {pol : Bool} {qs : List Nat} {w₀ : Nat}
    (hg : Kernel.guardProd fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (qs, w₀))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    (hr : ∀ q ∈ qs, ∀ r, Kernel.paramOf fn r = some q →
      V.regs r = some (.bits w₀ (BitVec.ofNat w₀ (val q)))) :
    m < (qs.map val).prod := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := Kernel.noPhi_prefix hx
  unfold Kernel.guardProd at hg
  dsimp only at hg
  split at hg
  · rename_i ctx₁ pr w₁ x b hnd
    split at hg
    · rename_i hkx
      obtain ⟨hpol, hkx⟩ := hkx
      obtain ⟨qs₀, hqs, hqw⟩ := Option.map_eq_some_iff.1 hg
      simp only [Prod.mk.injEq] at hqw
      obtain ⟨rfl, rfl⟩ := hqw
      obtain ⟨qs₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith (hxq h₁) hnd hc
      obtain ⟨xv, bv, hxv, hbv, hcmp⟩ := SNode.eval_icmp_ok hv₁
      subst hc₁
      have hkey := Kernel.keyOf_lastWith (V := V) hx (hq₁.trans h₁) h₂ hkx hky
      rw [hxv] at hkey
      have hyv : y.eval (V.lastWith false l S ps₂).1
          (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) =
            .ok xv := by
        revert hkey
        cases y.eval (V.lastWith false l S ps₂).1
          (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) with
        | error e => intro h; cases h
        | ok u => intro h; cases h; rfl
      obtain ⟨W, hW, hxn⟩ := hy xv hyv
      subst hxn
      have hbe := Kernel.prodParams_val (val := val) fuel (hxq (hq₁.trans h₁)) hqs hr hbv
      subst hbe
      simp only [icmpV, lanes2, strict2] at hcmp
      split at hcmp
      · rename_i hWw
        subst hWw
        simp only [pure, Except.pure, Except.ok.injEq, BitVec.cast_eq] at hcmp
        refine Kernel.cmp_lt (by simpa only [Bool.or_eq_true] using hpol) hW ?_
          (Kernel.ofBool_inj hcmp)
        rw [BitVec.toNat_ofNat]
        exact Nat.mod_le _ _
      · cases hcmp
    · cases hg
  · cases hg

/-- **The product extent's value**, for every list of parameters `qs` and arguments: the product
of the parameters' word arguments (`Kernel.wordArg`). -/
theorem Kernel.prodExt_eval (qs : List Nat) (args : List Val) :
    (Kernel.prodExt qs).eval args = (qs.map (Kernel.wordArg args)).prod := by
  induction qs with
  | nil => rfl
  | cons q qs ih => simp only [Kernel.prodExt, Kernel.Extent.eval, ih, List.map_cons,
      List.prod_cons]

/-- **A product guard bounds the thread's cell by the product**, for every program `P`, kernel
`fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch
test, thread number `n` below the launch's thread count, fuel, valuation `V` of `P`, `fn` and
thread `n`'s environment, arguments and path `(l, ds, S) :: ps` whose blocks exit without `phi`s:
for an operand `y` of the last block of a prefix `(l, ds, S) :: ps₂` that `Kernel.isGidxAny` reads
as the global index, in 64 or in 32 bits, of key `k`, and a condition `c` of the last block of a
prefix `(l, ds, S) :: ps₁` taken at the value `pol` that `Kernel.guardProd` reads as a comparison
saying an operand of key `k` is below the product of the word parameters `qs` of width `w₀`: if
`c` is `pol` there, and for each of `qs` its argument is a word of `w₀` bits that the registers
naming it hold in `V`, then thread `n`'s cell (`Kernel.cellOf`) is below the product extent's value
at the arguments (`Kernel.prodExt`). The cell's word is below its sign bit
(`Kernel.isGidxAny_eval`), so `Kernel.guardProd_val_lt` at the arguments' values gives it. No
premise bounds the product: one that wraps only makes the guard stronger. At the start's frame
`Kernel.Foot.Pre.prod_regs` discharges `hr` (each factor's argument a word by `Kernel.Foot.Pre`'s
field `ints`, held by the registers naming it, `Kernel.Foot.Pre.arg_regs`). -/
theorem Kernel.guardProd_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {args : List Val}
    {l : Nat} {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {qs : List Nat} {w₀ : Nat}
    (hg : Kernel.guardProd fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (qs, w₀))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    (hr : ∀ q ∈ qs, ∃ v : BitVec w₀, args[q]? = some (.bits w₀ v) ∧
      ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w₀ v)) :
    Kernel.cellOf fn L n < (Kernel.prodExt qs).eval args := by
  rw [Kernel.prodExt_eval]
  refine Kernel.guardProd_val_lt hx h₁ h₂ hky
    (fun _ hu => Kernel.isGidxAny_eval hF hL hn (Kernel.noPhi_prefix hx h₂) hy hP hfn hE hu) hg
    hc fun q hq r hpr => ?_
  obtain ⟨v, hv, hvr⟩ := hr q hq
  rw [hvr r hpr]
  simp [Kernel.wordArg, hv]

/-- **Each parameter of a product has the product's width**, for every kernel `fn`, fuel, width
`w₀`, depth, block heading `ctx` and operand `b` that `Kernel.prodParams` reads as `qs`: each of
`qs` is a parameter of `fn` of type `i<w₀>` (`Kernel.paramWord_ty`). -/
theorem Kernel.prodParams_ty {fn : Func} {fuel w₀ : Nat} :
    ∀ (d : Nat) {ctx : List Summary} {b : SVal} {qs : List Nat},
      Kernel.prodParams fn fuel w₀ d ctx b = some qs →
      ∀ q ∈ qs, fn.params[q]?.map (·.ty) = some (.int w₀)
  | 0, _, _, _, h => by simp [Kernel.prodParams] at h
  | d + 1, ctx, b, qs, h => by
    unfold Kernel.prodParams at h
    split at h
    · split at h
      · simp only [Option.bind_eq_some_iff, Option.some.injEq] at h
        obtain ⟨qa, hqa, qc, hqc, rfl⟩ := h
        intro q hq
        rcases List.mem_append.1 hq with hq | hq
        · exact Kernel.prodParams_ty d hqa q hq
        · exact Kernel.prodParams_ty d hqc q hq
      · cases h
    · obtain ⟨qw, hqw, rfl⟩ := Option.map_eq_some_iff.1 h
      obtain ⟨hpw, hw⟩ := Option.filter_eq_some_iff.1 hqw
      obtain ⟨q, w⟩ := qw
      simp only [decide_eq_true_eq] at hw
      subst hw
      intro q' hq'
      rw [List.mem_singleton.1 hq']
      exact Kernel.paramWord_ty hpw

/-- **Each parameter of a product guard has the guard's width**, for every kernel `fn`, fuel, key
`k` and guard `g` that `Kernel.guardProd` reads as the parameters `qs` at width `w₀`: each of `qs`
is a parameter of `fn` of type `i<w₀>` (`Kernel.prodParams_ty`). -/
theorem Kernel.guardProd_ty {fn : Func} {fuel : Nat} {k : Nat ⊕ (Nat × SVal)}
    {g : List Summary × SVal × Bool} {qs : List Nat} {w₀ : Nat}
    (h : Kernel.guardProd fn fuel k g = some (qs, w₀)) :
    ∀ q ∈ qs, fn.params[q]?.map (·.ty) = some (.int w₀) := by
  unfold Kernel.guardProd at h
  split at h
  · split at h
    · obtain ⟨qs₀, hqs, he⟩ := Option.map_eq_some_iff.1 h
      simp only [Prod.mk.injEq] at he
      obtain ⟨rfl, rfl⟩ := he
      exact Kernel.prodParams_ty _ hqs
    · cases h
  · cases h

end MojoProof.Sym
