import MojoProof.Sem.Approx
import FloatLib.Floats.Formats.BinaryInterchange.Rounding.Comparison.Directions
import Mathlib.Analysis.SpecialFunctions.Log.Base

/-!
# The comparators of `ex2` and `lg2`, and `between`, in the reals

The relations of MojoProof/Sem/Approx.lean decide their bounds with exact comparators of
rationals; this module shows what they compare. For every rational `a`, `ex2Cmp a` orders `2 ^ a`
against every rational (`ex2Cmp_eq`), so `Model.ComparisonRounding.round .binary32 (ex2Cmp a)` is
FloatLib's rounding of `2 ^ a` (FloatLib's
`FloatLib.Floats.Formats.BinaryInterchange.Model.ComparisonRounding.round_roundsTo`); for
`a > 0`, `lg2Cmp a` orders `log₂ a` (`lg2Cmp_eq`); and for a comparator of a real `y`,
`between c lo hi` holds exactly when `lo ≤ y ≤ hi` (`between_iff`).

The semantics does not import this module: its imports (`Real.logb` and FloatLib's directed
roundings) are not needed to run `approx`.
-/

namespace MojoProof.Sem

open FloatLib FloatLib.Floats.Formats FloatLib.Floats.Formats.BinaryInterchange LLVM

/-- For nonnegative reals `u` and `v` and `d ≠ 0`, `u ^ d` compares with `v ^ d` as `u` with
`v`. -/
theorem cmp_pow_pow {u v : ℝ} (hu : 0 ≤ u) (hv : 0 ≤ v) {d : ℕ} (hd : d ≠ 0) :
    cmp (u ^ d) (v ^ d) = cmp u v := by
  rcases lt_trichotomy u v with h | rfl | h
  · rw [(cmp_eq_lt_iff _ _).2 h, (cmp_eq_lt_iff _ _).2 (pow_lt_pow_left₀ h hu hd)]
  · rw [cmp_self_eq_eq, cmp_self_eq_eq]
  · rw [(cmp_eq_gt_iff _ _).2 h, (cmp_eq_gt_iff _ _).2 (pow_lt_pow_left₀ h hv hd)]

/-- `(2 ^ a) ^ den a = 2 ^ num a` in the reals, for every rational `a`. -/
theorem two_rpow_pow_den (a : ℚ) : ((2 : ℝ) ^ (a : ℝ)) ^ a.den = (2 : ℝ) ^ a.num := by
  rw [← Real.rpow_natCast, ← Real.rpow_mul (by norm_num)]
  have : (a : ℝ) * (a.den : ℝ) = (a.num : ℝ) := by exact_mod_cast Rat.mul_den_eq_num a
  rw [this, Real.rpow_intCast]

/-- `ex2Cmp a` orders `2 ^ a` against every rational. -/
theorem ex2Cmp_eq (a q : ℚ) : ex2Cmp a q = cmp ((2 : ℝ) ^ (a : ℝ)) (q : ℝ) := by
  have h2 : (0 : ℝ) < 2 ^ (a : ℝ) := Real.rpow_pos_of_pos two_pos _
  unfold ex2Cmp
  split_ifs with hq
  · exact ((cmp_eq_gt_iff _ _).2 (lt_of_le_of_lt (by exact_mod_cast hq) h2)).symm
  · have hq' : (0 : ℝ) < q := by exact_mod_cast not_le.1 hq
    rw [← cmp_pow_pow h2.le hq'.le a.den_nz, two_rpow_pow_den,
      ← (Rat.cast_strictMono (K := ℝ)).cmp_map_eq]
    push_cast
    rfl

/-- For `a > 0`, `lg2Cmp a` orders `log₂ a` against every rational. -/
theorem lg2Cmp_eq {a : ℚ} (ha : 0 < a) (q : ℚ) : lg2Cmp a q = cmp (Real.logb 2 a) (q : ℝ) := by
  have ha' : (0 : ℝ) < a := by exact_mod_cast ha
  have mono : StrictMono fun y : ℝ => (2 : ℝ) ^ y :=
    fun _ _ h => Real.rpow_lt_rpow_of_exponent_lt one_lt_two h
  have h2 : (0 : ℝ) < 2 ^ (q : ℝ) := Real.rpow_pos_of_pos two_pos _
  rw [← mono.cmp_map_eq, Real.rpow_logb two_pos (by norm_num) ha',
    ← cmp_pow_pow ha'.le h2.le q.den_nz, two_rpow_pow_den, lg2Cmp,
    ← (Rat.cast_strictMono (K := ℝ)).cmp_map_eq]
  push_cast
  rfl

/-- For a comparator `c` of the real `y`, `between c lo hi` holds exactly when `lo ≤ y ≤ hi`. -/
theorem between_iff {c : ℚ → _root_.Ordering} {y : ℝ} (h : ∀ q : ℚ, c q = cmp y (q : ℝ))
    (lo hi : ℚ) : between c lo hi = true ↔ (lo : ℝ) ≤ y ∧ y ≤ hi := by
  simp only [between, h, Bool.and_eq_true, bne_iff_ne, ne_eq, cmp_eq_lt_iff, cmp_eq_gt_iff,
    not_lt]

end MojoProof.Sem
