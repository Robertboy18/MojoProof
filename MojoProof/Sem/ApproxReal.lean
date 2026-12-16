import MojoProof.Sem.Approx
import FloatLib.Numerics.Enclosure.Elementary.Proof
import FloatLib.Floats.Formats.BinaryInterchange.Rounding.Comparison.Directions
import Mathlib.Analysis.SpecialFunctions.Log.Base

/-!
# The comparators of `ex2` and `lg2`, and `between`, in the reals

The relations of MojoProof/Sem/Approx.lean decide their bounds with comparators of rationals;
this module shows what they compare. For every rational `a`, `ex2Cmp a` orders `2 ^ a`
against every rational (`ex2Cmp_eq`), so `Model.ComparisonRounding.round .binary32 (ex2Cmp a)` is
FloatLib's rounding of `2 ^ a` (FloatLib's
`FloatLib.Floats.Formats.BinaryInterchange.Model.ComparisonRounding.round_roundsTo`); for
`a > 0`, `lg2Cmp a` is sound for `log₂ a`: its `.lt` and `.gt` are the exact ordering, and its
`.eq` leaves the comparison open (`lg2Cmp_sound`); for a comparator of a real `y`, `between c lo
hi` holds exactly when `lo ≤ y ≤ hi` (`between_iff`), and for a comparator sound for `y` whenever
`lo ≤ y ≤ hi` (`between_of_mem`), so each bound that `lg2Near (lg2Cmp a)` checks passes
whenever it holds in the reals.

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

/-- For `a > 0`, `lg2Cmp a` is sound for `log₂ a` at every rational `q`: a `.lt` means
`log₂ a < q`, a `.gt` that `q < log₂ a` (from FloatLib's
`FloatLib.Numerics.Enclosure.contains_log` for `a` and for `2`); an `.eq` says nothing. -/
theorem lg2Cmp_sound {a : ℚ} (ha : 0 < a) (q : ℚ) :
    (lg2Cmp a q = .lt → Real.logb 2 a < q) ∧ (lg2Cmp a q = .gt → (q : ℝ) < Real.logb 2 a) := by
  have hI := FloatLib.Numerics.Enclosure.contains_log a lg2Deg ha
  have hJ := FloatLib.Numerics.Enclosure.contains_log 2 lg2Deg (by norm_num)
  unfold FloatLib.Numerics.RationalInterval.Contains at hI hJ
  obtain ⟨i1, i2⟩ := hI
  obtain ⟨j1, j2⟩ := hJ
  push_cast at j1 j2
  have l2 : (0 : ℝ) < Real.log 2 := Real.log_pos one_lt_two
  have lo : min ((q : ℝ) * (FloatLib.Numerics.Enclosure.log 2 lg2Deg).lo)
      (q * (FloatLib.Numerics.Enclosure.log 2 lg2Deg).hi) ≤ q * Real.log 2 := by
    rcases le_total 0 (q : ℝ) with hq | hq
    · exact min_le_of_left_le (mul_le_mul_of_nonneg_left j1 hq)
    · exact min_le_of_right_le (mul_le_mul_of_nonpos_left j2 hq)
  have hi : (q : ℝ) * Real.log 2 ≤ max ((q : ℝ) * (FloatLib.Numerics.Enclosure.log 2 lg2Deg).lo)
      (q * (FloatLib.Numerics.Enclosure.log 2 lg2Deg).hi) := by
    rcases le_total 0 (q : ℝ) with hq | hq
    · exact le_max_of_le_right (mul_le_mul_of_nonneg_left j2 hq)
    · exact le_max_of_le_left (mul_le_mul_of_nonpos_left j1 hq)
  rw [Real.logb, div_lt_iff₀ l2, lt_div_iff₀ l2]
  unfold lg2Cmp
  dsimp only
  constructor
  · intro h
    split_ifs at h with h1
    · simp only [Bool.and_eq_true, decide_eq_true_eq] at h1
      have a1 : ((FloatLib.Numerics.Enclosure.log a lg2Deg).hi : ℝ) <
          q * (FloatLib.Numerics.Enclosure.log 2 lg2Deg).lo := by exact_mod_cast h1.1
      have a2 : ((FloatLib.Numerics.Enclosure.log a lg2Deg).hi : ℝ) <
          q * (FloatLib.Numerics.Enclosure.log 2 lg2Deg).hi := by exact_mod_cast h1.2
      exact lt_of_le_of_lt i2 (lt_of_lt_of_le (lt_min a1 a2) lo)
  · intro h
    split_ifs at h with h1 h2
    · simp only [Bool.and_eq_true, decide_eq_true_eq] at h2
      have a1 : (q : ℝ) * (FloatLib.Numerics.Enclosure.log 2 lg2Deg).lo <
          (FloatLib.Numerics.Enclosure.log a lg2Deg).lo := by exact_mod_cast h2.1
      have a2 : (q : ℝ) * (FloatLib.Numerics.Enclosure.log 2 lg2Deg).hi <
          (FloatLib.Numerics.Enclosure.log a lg2Deg).lo := by exact_mod_cast h2.2
      exact lt_of_le_of_lt hi (lt_of_lt_of_le (max_lt a1 a2) i1)

/-- For a comparator `c` of the real `y`, `between c lo hi` holds exactly when `lo ≤ y ≤ hi`. -/
theorem between_iff {c : ℚ → _root_.Ordering} {y : ℝ} (h : ∀ q : ℚ, c q = cmp y (q : ℝ))
    (lo hi : ℚ) : between c lo hi = true ↔ (lo : ℝ) ≤ y ∧ y ≤ hi := by
  simp only [between, h, Bool.and_eq_true, bne_iff_ne, ne_eq, cmp_eq_lt_iff, cmp_eq_gt_iff,
    not_lt]

/-- For a comparator `c` sound for the real `y` (a `.lt` at `q` means `y < q`, a `.gt` that
`q < y`; `lg2Cmp_sound`), `between c lo hi` holds whenever `lo ≤ y ≤ hi`: an undecided
comparison passes. -/
theorem between_of_mem {c : ℚ → _root_.Ordering} {y : ℝ}
    (h : ∀ q : ℚ, (c q = .lt → y < q) ∧ (c q = .gt → (q : ℝ) < y)) {lo hi : ℚ}
    (hlo : (lo : ℝ) ≤ y) (hhi : y ≤ hi) : between c lo hi = true := by
  simp only [between, Bool.and_eq_true, bne_iff_ne, ne_eq]
  exact ⟨fun e => absurd hlo (not_le.2 ((h lo).1 e)), fun e => absurd hhi (not_le.2 ((h hi).2 e))⟩

end MojoProof.Sem
