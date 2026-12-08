import MojoProof.Sem.Eval
import FloatLib.Floats.Formats.BinaryInterchange.Analysis.Rational
import FloatLib.Floats.Formats.BinaryInterchange.Rounding.Comparison.Underflow
import FloatLib.Floats.Formats.BinaryInterchange.Arithmetic.Finiteness
import FloatLib.Floats.Formats.BinaryInterchange.KernelPath.RationalStatus

/-!
# Float literals: the natural-number test is the rounding's

`Sem.litOk` accepts a decimal literal whose value is 0 or lies in its type's normal range
without rounding it, by natural-number arithmetic that `rfl` and `decide` evaluate, and reads
every other literal by `floatLit`. `litOk_eq` proves that shortcut changes no answer: for every
float type and every literal, `litOk` is `FloatLit.fits` and `floatLit`'s success.
-/

namespace MojoProof.Sem

open MojoProof.LLVM FloatLib.Floats.Formats.BinaryInterchange

/-- For every float type `t` and float literal `lit`, `litOk t lit` holds exactly when `lit` has a
form LangRef gives `t` (`FloatLit.fits`) and `floatLit` reads a value of `t` from it: the
natural-number test of `litOk` (a decimal literal of value 0, or of value `q` with
`2 ^ (1 - bias) ≤ q < 2 ^ bias`) only accepts literals `floatLit` accepts. Such a `q` is at most
the largest finite value of `t`, so FloatLib's rounding `Model.ofRat` is finite
(`Model.isFinite_ofRat`), and its rounding is no smaller than the least normal number
(`Model.AlgebraicRounding.roundAt_lt_minNormal_iff`, `Model.toReal_ofRat_eq_roundAt`), so it is
not zero. -/
theorem litOk_eq (t : FloatTy) (lit : FloatLit) :
    litOk t lit = (lit.fits t && floatLit t lit matches .ok _) := by
  have ofRat_ok : ∀ (fmt : FloatFormat), fmt.isIEEE = true → ∀ (q : ℚ), 0 ≤ q →
      (q : ℝ) ≤ Model.toReal (Model.posMaxFinite fmt) →
      (q ≠ 0 → (Model.underflowPredecessor fmt).toReal ≤ (q : ℝ)) →
      (Model.ofRat fmt q).isInfinite = false ∧ (q ≠ 0 → (Model.ofRat fmt q).isZero = false) := by
    intro fmt hI q h0 hmax hmin
    have hfin := Model.isFinite_ofRat q hI (by rwa [abs_of_nonneg (by exact_mod_cast h0)])
    refine ⟨Model.isInfinite_eq_false_of_isFinite_eq_true _ hfin, fun hq => ?_⟩
    rcases hz : (Model.ofRat fmt q).isZero
    · rfl
    · exfalso
      have h1 := Model.toReal_eq_zero_of_isZero _ hz
      rw [Model.toReal_ofRat_eq_roundAt q hI hfin] at h1
      have h2 : ¬ Model.roundAt fmt (q : ℝ) .nearest < (Model.minNormalDyadic fmt).toReal := by
        rw [Model.AlgebraicRounding.roundAt_lt_minNormal_iff]
        exact not_lt.2 (hmin hq)
      have h3 : 0 < (Model.minNormalDyadic fmt).toReal := by
        simp only [Model.minNormalDyadic, FloatLib.Numerics.Dyadic.toReal,
          FloatLib.Numerics.Dyadic.cast_signedSignificand]
        simp [Model.pow2_eq_two_pow]
        positivity
      apply h2
      rw [h1]; exact h3
  have fmt_bounds : ∀ u : FloatTy,
      u.fmt.isIEEE = true ∧ 1 ≤ u.fmt.exponentBias ∧
      (2 : ℝ) ^ u.fmt.exponentBias ≤ Model.toReal (Model.posMaxFinite u.fmt) ∧
      (Model.underflowPredecessor u.fmt).toReal * 2 ^ (u.fmt.exponentBias - 1) ≤ 1 := by
    have key : ∀ (f : FloatFormat) (F B : Nat), f.isIEEE = true → f.fracWidth = F →
        f.exponentBias = B → f.bias = B → 1 ≤ B →
        (2 : ℝ) ^ B ≤ (((2 ^ (F + 1) - 1 : Nat) : ℝ)) * (2 : ℝ) ^ ((B : ℤ) - F) →
        ((2 * 2 ^ F - 1 : Nat) : ℝ) * (2 : ℝ) ^ ((1 - (B : ℤ) - F) - 1) * 2 ^ (B - 1) ≤ 1 →
        f.isIEEE = true ∧ 1 ≤ f.exponentBias ∧
        (2 : ℝ) ^ f.exponentBias ≤ Model.toReal (Model.posMaxFinite f) ∧
        (Model.underflowPredecessor f).toReal * 2 ^ (f.exponentBias - 1) ≤ 1 := by
      intro f F B hI hF hB hb h1 hmax hmin
      refine ⟨hI, hB ▸ h1, ?_, ?_⟩
      · rw [Model.toReal_posMaxFinite_ieee _ hI, KernelPath.bpow_eq_zpow]
        simpa [FloatFormat.ieeeMaxNormalExponent, Model.pow2_eq_two_pow, hF, hB, hb] using hmax
      · simpa [Model.underflowPredecessor, FloatLib.Numerics.Dyadic.toReal,
          FloatFormat.minSubnormalExponent, FloatFormat.minNormalExponent, Model.pow2_eq_two_pow,
          hF, hB] using hmin
    intro u
    cases u
    · exact key _ 10 15 (by decide) rfl rfl rfl (by decide) (by norm_num) (by norm_num)
    · exact key _ 7 127 (by decide) rfl rfl rfl (by decide) (by norm_num) (by norm_num)
    · exact key _ 23 127 (by decide) rfl rfl rfl (by decide) (by norm_num) (by norm_num)
    · refine key _ 52 1023 (by decide) rfl rfl rfl (by decide) ?_ ?_
      · have h : (2 : ℝ) ^ (((1023 : ℕ) : ℤ) - ((52 : ℕ) : ℤ)) = 2 ^ (971 : ℕ) := by norm_num
        rw [h, show (2 : ℝ) ^ 1023 = 2 ^ 52 * 2 ^ 971 by rw [← pow_add]]
        exact mul_le_mul_of_nonneg_right (by norm_num) (by positivity)
      · have h : (2 : ℝ) ^ ((1 - (1023 : ℕ) - ((52 : ℕ) : ℤ)) - 1) =
            ((2 : ℝ) ^ 53)⁻¹ * ((2 : ℝ) ^ (1023 - 1))⁻¹ := by
          rw [← mul_inv, ← pow_add, ← zpow_natCast, ← zpow_neg]; norm_num
        rw [h, mul_assoc, mul_assoc, inv_mul_cancel₀ (by positivity), mul_one, ← div_eq_mul_inv,
          div_le_one (by positivity)]
        norm_num
  have bool_aux : ∀ (a c m : Bool), (c = true → m = true) → (a && (c || m)) = (a && m) := by
    intro a c m h
    cases a <;> cases c <;> cases m <;> simp_all
  obtain ⟨hI, hb1, hmax, hpred⟩ := fmt_bounds t
  have near_ok : ∀ (neg : Bool) (q : ℚ), 0 ≤ q → q < 2 ^ t.fmt.exponentBias →
      (q ≠ 0 → 1 ≤ q * 2 ^ (t.fmt.exponentBias - 1)) →
      (floatLit.near t neg q matches .ok _) = true := by
    intro neg q h0 hlt hmin
    obtain ⟨hinf, hz⟩ := ofRat_ok t.fmt hI q h0
      (le_trans (by exact_mod_cast hlt.le) hmax) (fun hq => by
        have h2 : (0 : ℝ) < 2 ^ (t.fmt.exponentBias - 1) := by positivity
        have h3 : (1 : ℝ) ≤ (q : ℝ) * 2 ^ (t.fmt.exponentBias - 1) := by exact_mod_cast hmin hq
        exact le_of_mul_le_mul_right (le_trans hpred h3) h2)
    by_cases hq : q = 0
    · subst hq
      simp [floatLit.near, hinf, pure, Except.pure]
    · simp [floatLit.near, hinf, hz hq, hq, pure, Except.pure]
  have range_ok : ∀ (neg : Bool) (D m : ℕ), D < 2 ^ t.fmt.exponentBias * 10 ^ m →
      10 ^ m ≤ D * 2 ^ (t.fmt.exponentBias - 1) →
      (floatLit.near t neg ((D : ℚ) * 10 ^ (-(m : ℤ))) matches .ok _) = true := by
    intro neg D m h1 h2
    have h10 : (0 : ℚ) < 10 ^ m := by positivity
    apply near_ok
    · positivity
    · rw [zpow_neg, zpow_natCast, ← div_eq_mul_inv, div_lt_iff₀ h10]
      exact_mod_cast h1
    · intro _
      rw [zpow_neg, zpow_natCast, ← div_eq_mul_inv, div_mul_eq_mul_div, le_div_iff₀ h10, one_mul]
      exact_mod_cast h2
  unfold litOk
  cases lit with
  | dec neg i f e =>
    have hfl : floatLit t (.dec neg i f e) = match digits (i.toList ++ f.toList) with
        | some d => floatLit.near t neg ((d : ℚ) * (10 : ℚ) ^ (e - f.length))
        | none => throw (.unsupported "malformed float literal") := rfl
    rw [hfl]
    cases hd : digits (i.toList ++ f.toList) with
    | none => simp [hd]
    | some d =>
      rcases d with _ | d
      · simp only []
        apply bool_aux; intro _
        exact near_ok neg _ (by simp) (by simp) (by simp)
      · cases e with
        | ofNat p =>
          simp only []
          apply bool_aux; intro hC
          have hk : f.length = f.toList.length := String.length_toList.symm
          rw [hk, Int.ofNat_eq_natCast]
          simp only [hd] at hC
          split at hC
          · rename_i hle
            have hC' : (d + 1) * 10 ^ (p - f.toList.length) < 2 ^ t.fmt.exponentBias :=
              of_decide_eq_true hC
            have hq : ((d + 1 : ℕ) : ℚ) * 10 ^ ((p : ℤ) - (f.toList.length : ℤ)) =
                (((d + 1) * 10 ^ (p - f.toList.length) : ℕ) : ℚ) := by
              rw [show (p : ℤ) - (f.toList.length : ℤ) = ((p - f.toList.length : ℕ) : ℤ) by omega,
                zpow_natCast]
              push_cast; ring
            rw [hq]
            apply near_ok
            · positivity
            · exact_mod_cast hC'
            · intro _
              have h1 : 1 ≤ (d + 1) * 10 ^ (p - f.toList.length) * 2 ^ (t.fmt.exponentBias - 1) :=
                Nat.one_le_iff_ne_zero.2 (by positivity)
              exact_mod_cast h1
          · rename_i hle
            simp only [Bool.and_eq_true, decide_eq_true_eq] at hC
            rw [show (p : ℤ) - (f.toList.length : ℤ) = -((f.toList.length - p : ℕ) : ℤ) by omega]
            exact range_ok neg _ _ hC.1 hC.2
        | negSucc p =>
          simp only []
          apply bool_aux; intro hC
          have hk : f.length = f.toList.length := String.length_toList.symm
          simp only [hd, Bool.and_eq_true, decide_eq_true_eq] at hC
          rw [hk, show Int.negSucc p - (f.toList.length : ℤ) =
            -((f.toList.length + p + 1 : ℕ) : ℤ) by rw [Int.negSucc_eq]; push_cast; ring]
          exact range_ok neg _ _ hC.1 hC.2
  | _ => rfl

end MojoProof.Sem
