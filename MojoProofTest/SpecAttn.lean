import MojoProof.Kernels.SpecAttn
import MojoProofTest.SpecSoftmax

/-!
# Instances of the attention family against TorchLean (MojoProof/Kernels/SpecAttn.lean)

Tests of one example each, not of a kernel, in binary32 with the four words `ones` of `1` and the
halving tree `pairs` (MojoProofTest/FloatStats.lean):

* `ones_attn`: the instance of `attnWord_error` at the scores `ones` and the values `ones`, the
  maximum and the sum both along `pairs`, the dot-product loop without `contract` and with the
  oracle numbers `(0, 0)`, stated by `theorem name := e`: the differences, the sum, the weights
  (`softmaxWord_ones_finite`) and the output are finite (by evaluation) and `A < 1`
  (FloatStats' `errA_lt`), so the output is within the stated bound of the real attention
  `Σ_j softmax (1, 1, 1, 1) j · 1`.
* `ones_attnScore`: the instance of `attnScore_error` at the same words against TorchLean's
  `Roundoff.TransformerBlock.attention 1 univ q k v ()` of the query `(1)`, the keys `(1)` and
  the values `1`: every score word is the real score `1` (`t = 0`) and every value is `1`
  (`W = 1`), stated by `theorem name := e`.
* `ones_attnDot`: the instance of `attnDot_error` at the same words, each score word the
  dot-product loop over the query word `(1)` and a key word `(1)` (by evaluation), against
  TorchLean's real attention of those queries and keys, with `t` the loops' bound
  `dotLoopBound binary32 1 1`.
-/

namespace MojoProofTest.SpecAttn

open MojoProof.Float FloatLib.Numerics FloatLib.Floats.Formats
  FloatLib.Floats.Formats.BinaryInterchange TorchLean
open MojoProofTest.FloatStats (ones pairs leaves_halveFin errA_lt)
open MojoProofTest.FloatTree (one one_toReal)
open MojoProofTest.SpecSoftmax (softmaxWord_ones_finite)

-- `bpow` is irreducible here, as in MojoProofTest/FloatStats.lean: a premise about
-- `unitRoundoffAt` and `underflowErrorAt` in weak head normal form would unfold the powers.
attribute [local irreducible] FloatLib.Floats.Formats.Flocq.bpow in
/-- **The instance of `attnWord_error`**, a test of one example: scores and values four words of
`1`, the weights' maximum and sum along `pairs`; the output approximates the real attention. -/
theorem ones_attn := attnWord_error rfl pairs pairs (leaves_halveFin 2) {} false (fun _ => (0, 0))
  ones ones (by decide +kernel) errA_lt (by decide +kernel) softmaxWord_ones_finite
  (by decide +kernel)

attribute [local irreducible] FloatLib.Floats.Formats.Flocq.bpow in
/-- **The instance of `attnScore_error`**, a test of one example: scores and values four words of
`1`, the query `(1)` and every key `(1)` at scale `1`; the output approximates TorchLean's real
attention of the query, keys and values. -/
theorem ones_attnScore := attnScore_error rfl (by norm_num) pairs pairs (leaves_halveFin 2) {}
  false (fun _ => (0, 0)) ones ones (by decide +kernel) errA_lt (by decide +kernel)
  softmaxWord_ones_finite (by decide +kernel) (ι := Fin 1) 1 (fun _ => 1) (fun _ _ => 1)
  (fun _ (_ : Unit) => 1) () (t := 0) (W := 1) (fun _ => by simp [one_toReal])
  (fun _ => one_toReal) (fun _ => by simp [one_toReal])

attribute [local irreducible] FloatLib.Floats.Formats.Flocq.bpow in
/-- **The instance of `attnDot_error`**, a test of one example: the score words `ones` are the
dot-product loops over the query word `(1)` and the key words `(1)`, the values four words of
`1`; the output approximates TorchLean's real attention of the queries', keys' and values' real
values. -/
theorem ones_attnDot := attnDot_error rfl (by norm_num) pairs pairs (leaves_halveFin 2) {} false
  false (fun _ => (0, 0)) (fun _ => (0, 0)) (fun _ : Fin 1 => one) (fun _ _ => one) ones ones
  (by decide +kernel) (by decide +kernel) (by decide +kernel) errA_lt
  (by decide +kernel) softmaxWord_ones_finite (by decide +kernel) (fun _ (_ : Unit) => 1) ()
  (t := MojoProof.Sem.dotLoopBound .binary32 1 1) (W := 1) (fun _ => by simp [one_toReal])
  (fun _ => one_toReal) (fun _ => by simp [one_toReal])

end MojoProofTest.SpecAttn
