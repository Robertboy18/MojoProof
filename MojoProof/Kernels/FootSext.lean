import Mathlib.Tactic.Linarith

/-!
# A signed guard by a product of sign-extended words

A kernel that guards a nonnegative index `g` by `icmp slt g, mul (sext a) (sext b)` (or `sge`
taken false), with `a` and `b` words of `w` bits sign-extended to `W ≥ 2 * w` bits, keeps `g`
below the product of the words' unsigned values. This module proves that bound for all words:

* `Sym.Kernel.sext_mul_lt`: for all widths `w` and `W` with `2 * w ≤ W`, every `g` of `W` bits
  with `0 ≤ g.toInt` and all `a`, `b` of `w` bits, `g <s sext a * sext b` gives
  `g.toNat < a.toNat * b.toNat`. The product of the sign extensions does not wrap (its absolute
  value is at most `2 ^ (2 * w - 2)`), so it is the product of the signed values; a product of
  two values of opposite signs is at most 0, never above `g`; two nonnegative values are their
  unsigned values; and two negative values `a.toNat - 2 ^ w`, `b.toNat - 2 ^ w` have a product
  `(2 ^ w - a.toNat) * (2 ^ w - b.toNat)` at most `a.toNat * b.toNat`, since each factor
  `2 ^ w - x.toNat` is at most `x.toNat` when the top bit of `x` is set.

The footprint's reader of a product count (`Kernel.prodParams` in MojoProof/Kernels/FootRead.lean)
does not read `sext` factors yet: this is the bound such a reading needs, at every width. The
module's tests are MojoProofTest/FootSext.lean.
-/

namespace MojoProof.Sym

/-- **A nonnegative word below a product of sign extensions is below the unsigned product**: for
all widths `w`, `W` with `2 * w ≤ W`, every word `g` of `W` bits whose signed value is
nonnegative (`hg`) and all words `a`, `b` of `w` bits, if `g` is signed-below the product of `a`
and `b` sign-extended to `W` bits (`hlt`), then `g`'s value is below the product of `a`'s and
`b`'s unsigned values. For all words: the product of the sign extensions does not wrap, and its
signed value is at most the unsigned product whenever it is positive. -/
theorem Kernel.sext_mul_lt {w W : Nat} (hW : 2 * w ≤ W) {g : BitVec W} {a b : BitVec w}
    (hg : 0 ≤ g.toInt) (hlt : g.slt (a.signExtend W * b.signExtend W) = true) :
    g.toNat < a.toNat * b.toNat := by
  have hwW : w ≤ W := by omega
  have hlt' := BitVec.slt_iff_toInt_lt.1 hlt
  rw [BitVec.toInt_mul, BitVec.toInt_signExtend_of_le hwW,
    BitVec.toInt_signExtend_of_le hwW] at hlt'
  have hPP : (2 ^ w * 2 ^ w : Nat) ≤ 2 ^ W := by
    rw [← Nat.pow_add]; exact Nat.pow_le_pow_right (by decide) (by omega)
  have hPP' : ((2 ^ w : Nat) : Int) * ((2 ^ w : Nat) : Int) ≤ ((2 ^ W : Nat) : Int) := by
    exact_mod_cast hPP
  have ha1 := BitVec.two_mul_toInt_lt (x := a)
  have ha2 := BitVec.le_two_mul_toInt (x := a)
  have hb1 := BitVec.two_mul_toInt_lt (x := b)
  have hb2 := BitVec.le_two_mul_toInt (x := b)
  have hP0 : (0 : Int) < ((2 ^ w : Nat) : Int) := by exact_mod_cast Nat.two_pow_pos w
  push_cast at ha1 ha2 hb1 hb2 hPP' hP0
  rw [Int.bmod_eq_of_le_mul_two (by push_cast; nlinarith) (by push_cast; nlinarith)] at hlt'
  have hgn : g.toInt = g.toNat := by
    rw [BitVec.toInt_eq_toNat_cond] at hg ⊢
    split at hg
    · simp_all
    · have := g.isLt; omega
  rw [hgn] at hlt'
  have hua := a.isLt
  have hub := b.isLt
  rw [BitVec.toInt_eq_toNat_cond a, BitVec.toInt_eq_toNat_cond b] at hlt'
  push_cast at hlt'
  split at hlt' <;> split at hlt'
  · exact_mod_cast hlt'
  · nlinarith
  · nlinarith
  · rename_i h1 h2
    have h1' : (2 : Int) ^ w ≤ 2 * (a.toNat : Int) := by exact_mod_cast Nat.not_lt.1 h1
    have h2' : (2 : Int) ^ w ≤ 2 * (b.toNat : Int) := by exact_mod_cast Nat.not_lt.1 h2
    have e1 : (2 : Int) ^ w - a.toNat ≤ a.toNat := by linarith
    have e2 : (2 : Int) ^ w - b.toNat ≤ b.toNat := by linarith
    have e4 : (0 : Int) ≤ 2 ^ w - b.toNat := by
      have : (b.toNat : Int) < 2 ^ w := by exact_mod_cast hub
      linarith
    have e5 := Int.mul_le_mul e1 e2 e4 (Int.natCast_nonneg _)
    have : ((g.toNat : Int)) < a.toNat * b.toNat := by nlinarith
    exact_mod_cast this

end MojoProof.Sym
