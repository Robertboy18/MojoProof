import MojoProof.Sym.OblLemmas
import MojoProof.Kernels.FootEdge

/-!
# The values of a float sum between words

Triton's vector add loads `i32` words, `bitcast`s them to `float`, adds the floats with `fadd`
and stores the sum's `bitcast` to `i32`. For every program, the values of those nodes in
FloatLib's terms:

* `SNode.eval_bitcast_ofBits`: a same-width `bitcast` of a word to a float is the float FloatLib
  decodes from the word's bits (`Model.ofBits`), as a value `Val.ofFloat`;
* `SNode.eval_bitcast_toBits`: a same-width `bitcast` of a float to a word keeps its bits
  (`Model.toBits`);
* `SNode.eval_fadd_ofBits`: an `fadd` with no flag but `contract`, on two words whose registers
  carry no `fmul contract` operands, is `deliver` at the node's oracle number of FloatLib's
  addition (`Model.add`) of the floats the words decode to (a NaN sum becomes the oracle's NaN).

MojoProofTest/TritonFoot.lean reads the three at the vector add's sum and store.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem FloatLib.Floats.Formats.BinaryInterchange

/-- **A `bitcast` of a word to a float is FloatLib's decoding of its bits**: for every valuation
`V`, node values `vs`, step offset `n`, float type `ft` and operand `a` whose value is a word `u`
of `ft`'s width, if the statement at position `pc` of block `lbl` is a `bitcast` from the integer
type of that width to `ft`, the node `.castAt lbl pc n a` evaluates to the float `Model.ofBits u`
(`SNode.eval_bitcast`, which keeps the word, and `Model.toBits_ofBits`). -/
theorem SNode.eval_bitcast_ofBits {V : Valuation} {vs : List (Except Fault Val)} {lbl pc n : Nat}
    {a : SVal} {dst : Option Nat} {y : Value} {md : List (String × Nat)} {ft : FloatTy}
    {u : BitVec ft.fmt.bitWidth}
    (hs : V.stmt lbl pc = some ⟨dst, .cast .bitcast (.mk (.int ft.fmt.bitWidth) y) (.fp ft), md⟩)
    (ha : a.eval V vs = .ok (.bits _ u)) :
    (SNode.castAt lbl pc n a).eval V vs = .ok (.ofFloat ft (Model.ofBits u)) := by
  rw [SNode.eval_bitcast hs rfl rfl rfl ha, Val.ofFloat, Model.toBits_ofBits]
  rfl

/-- **A `bitcast` of a float to a word keeps its bits**: for every valuation `V`, node values
`vs`, step offset `n`, float type `ft` and operand `a` whose value is a float `x` of `ft`, if the
statement at position `pc` of block `lbl` is a `bitcast` from `ft` to the integer type of its
width, the node `.castAt lbl pc n a` evaluates to the word `x.toBits` (`SNode.eval_bitcast`). -/
theorem SNode.eval_bitcast_toBits {V : Valuation} {vs : List (Except Fault Val)} {lbl pc n : Nat}
    {a : SVal} {dst : Option Nat} {y : Value} {md : List (String × Nat)} {ft : FloatTy}
    {x : Model ft.fmt}
    (hs : V.stmt lbl pc = some ⟨dst, .cast .bitcast (.mk (.fp ft) y) (.int ft.fmt.bitWidth), md⟩)
    (ha : a.eval V vs = .ok (.ofFloat ft x)) :
    (SNode.castAt lbl pc n a).eval V vs = .ok (.bits ft.fmt.bitWidth x.toBits) :=
  SNode.eval_bitcast hs rfl rfl rfl ha

/-- **An `fadd` of two words' floats is `deliver` of FloatLib's addition (a NaN sum becomes the
oracle's NaN)**: for every valuation `V`, node values `vs`, flags `fm` with none of `nnan`, `ninf`,
`nsz`, `arcp`, `reassoc` and `afn` (at most `contract`, which with no operands' factors adds the
floats as they are: `contract_none`), float type `ft`, step offset `n` and operands `a` and `b`
whose values are words `u` and `u'` of `ft`'s width and which carry no `fmul contract` operands
(`SVal.prods`), the node `SNode.fbin .fadd fm ft n a b` evaluates to the float `Model.add
(Model.ofBits u) (Model.ofBits u')` through `deliver` at the node's oracle number, which replaces a
NaN only (`SNode.eval_fbin_ofFloat`). -/
theorem SNode.eval_fadd_ofBits {V : Valuation} {vs : List (Except Fault Val)} {fm : FastMath}
    {ft : FloatTy} {n : Nat} {a b : SVal}
    (hfm : (fm.nnan || fm.ninf || fm.nsz || fm.arcp || fm.reassoc || fm.afn) = false)
    {u u' : BitVec ft.fmt.bitWidth} (ha : a.eval V vs = .ok (.bits _ u))
    (hb : b.eval V vs = .ok (.bits _ u')) (hpa : a.prods V = none) (hpb : b.prods V = none) :
    (SNode.fbin .fadd fm ft n a b).eval V vs =
      .ok (.ofFloat ft (deliver (Model.add (Model.ofBits u) (Model.ofBits u'))
        (V.ctx.oracle (Nat.pair (V.k + n) 0) / 3))) := by
  simp only [Bool.or_eq_false_iff] at hfm
  obtain ⟨⟨⟨⟨⟨hn, hi⟩, hz⟩, har⟩, hre⟩, haf⟩ := hfm
  refine SNode.eval_fbin_ofFloat (f := fun x y => Model.add x y) ?_ ?_ hpa hpb rfl
    (by simp [hz, har, hre, haf]) hn hi
  · rw [ha, Val.ofFloat, Model.toBits_ofBits]
  · rw [hb, Val.ofFloat, Model.toBits_ofBits]

end MojoProof.Sym
