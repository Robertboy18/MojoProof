import MojoProof.Kernels.FootEval

/-!
# An upper bound on an integer operand along a path, evaluated

The theorem of `Kernel.idxUb` (MojoProof/Kernels/Foot.lean), `Kernel.idxUb_holds`: for every
program `P`, kernel `fn`, fuel, guards, depth and path, an operand of a block of the path that
`Kernel.idxUb` bounds by `B` and that evaluates to a word there (at the entry valuation of that
block, `Valuation.lastWith false`) has `B`'s width and an unsigned value at most `B`'s term at the
arguments `args` (`Kernel.IdxBnd.Holds`), on every valuation, not only along a run, under these
hypotheses, each a premise of the theorem:
* `hx`: the path's blocks exit without `phi`s (`Kernel.resolve` and `Kernel.nodeOf` read a
  register's node along the path, `Kernel.resolve_lastWith`, `Kernel.nodeOf_lastWith`);
* `hP`, `hfn`: the valuation is of program `P` and kernel `fn`;
* `hreg`: a register naming an integer parameter `q` of width `w` (`Kernel.paramOf`) that holds a
  word holds the argument `args[q]`, and that word has width `w` (of a register holding `poison`,
  `undef` or no value nothing is asked; at a thread's start `Kernel.start_args_at` installs the
  argument of each parameter with no `byval`);
* `hg`: each guard is a condition of the last block of a prefix of the path that evaluates there
  to a word whose bit 0 is the value the path takes it at (`Kernel.taken_dest`);
* `B`'s obligations hold at `args` (`Kernel.IdxBnd.Ok`).

The bound says nothing of an operand whose value is not a word. `add nsw i8 127, 1` is `poison`
(a signed wrap) and `Kernel.idxUb` gives it the exact bound 128 (MojoProofTest/FootIdx.lean,
`nswText`): the rules read no flag, and `Kernel.IdxBnd.Holds` holds of every value that is not a
word. That an index is a word is the caller's (`Kernel.accOf` reads a bounded index only when
it is a defined word, `Kernel.wordW`).

The rules, each for every program:
* a literal `i<w>` is exactly its unsigned value; a register of the path's start naming an
  integer parameter `q` (`Kernel.paramOf`) is exactly `Kernel.wordArg args q`;
* a call of a declaration returning `i<w>` with a `range(i<w> lo, hi)` return attribute,
  `0 ≤ lo < hi ≤ 2 ^ w` (a special register's, MojoProof/Sem/Thread.lean's `withAttrs`), is at
  most `hi - 1`;
* `add` and `mul` of width `w` are at most the sum and the product of their operands' bounds,
  with the obligation that the sum or product is below `2 ^ w` (no wrap; exact when both are);
* `udiv` by an operand whose value is exactly a term `d` with `d.pos` is at most the dividend's
  bound divided by `d`, and `urem` by it at most `d - 1`; a divisor that may be 0 is refused;
  `sdiv` so too, with the obligations that the dividend's bound and `d` are below the sign bit
  (both operands nonnegative, where `sdiv` is `udiv`);
* `xor` of width `w` is at most `2 ^ (w - 1) - 1`, with the obligations that both operands'
  bounds are below the sign bit; `ashr` by exactly `w - 1` is exactly 0, with the obligation
  that the operand's bound is below the sign bit (the `xor`-`ashr` sign test of a floor division);
* `trunc` and `zext` keep the bound (exact when the operand is, with the obligation that the
  value fits the width), `sext` too, with the obligation that the operand is below its sign bit;
* `select (icmp eq x, 0), a, b` with `x` exactly a term `c` is `Kernel.Extent.ite0 c` of the two
  bounds (the form `select (d == 0) 1 d` that keeps a divisor nonzero, and the `select`s giving 0
  when `d` is 0); a `select` on any other node (`Kernel.IdxBnd.join`), of arms of one width, is
  at most the other arm's bound when one arm's is the literal 0, else the first arm's when the two
  terms are equal (not exact);
* `sub x, m` with `m` the product `mul (zext (select (icmp eq t, 0), 0, udiv (trunc x'), d)), e`
  in that operand order (`x - (x / d) * d`, the quotient 0 when the divisor is), `x'` of `x`'s key
  (`Kernel.keyOf`), `e` and `t` exactly one term `E`, and `d` exactly `E` or `ite0 E 1 E`: at most
  `ite0 E X (E - 1)` for `x`'s bound `X`, with the obligation that `X` is below `2 ^ v` for the
  `udiv`'s width `v` (the `trunc` keeps `x`); every other `sub` is refused;
* a guard `x < b` on the operand's key (`Kernel.keyOf`): `icmp ult` taken as true or `icmp uge`
  as false, or signed (`icmp slt` as true, `icmp sge` as false) when the operand's own bound is
  below the sign bit: at most `b`'s bound minus 1. The guard's bound comes before the operand's.

The Euclid form `(x / d) * d + y` with `y < d` is these rules' sum: at `x < n` its bound
`((n - 1) / d) * d + (d - 1)` is `⌈n / d⌉ * d - 1` for `1 ≤ n` (MojoProofTest/FootIdx.lean).

The proof's steps:
* `Sym.Kernel.Extent.eval_closed`, `Sym.Kernel.Extent.eval_norm`, `Sym.Kernel.oblig_lt`: a
  closed term's value is the same at every argument list, `Kernel.Extent.norm` keeps a term's
  value, and an obligation `Kernel.oblig` gives holds when its terms do.
* `Sym.Kernel.footOf_closed`: a footprint's buffer whose extent is closed is below the bound
  `Kernel.Foot.Pre`'s field `nowrap` asks of it at every arguments (`Sym.Kernel.footOf_fits`);
  an extent that names an argument it does not bound.
* `Sym.Kernel.vec_map_ne`, `Sym.Kernel.lanes_bits`, `Sym.Kernel.lanes2_bits`,
  `Sym.Kernel.intBin_bits`, `Sym.Kernel.res_bits`, `Sym.Kernel.intBits_add`,
  `Sym.Kernel.intBits_sub`, `Sym.Kernel.intBits_mul`, `Sym.Kernel.intBits_udiv`,
  `Sym.Kernel.intBits_sdiv` (with `Sym.Kernel.msb_false_of_lt`), `Sym.Kernel.intBits_xor_lt`,
  `Sym.Kernel.intBits_ashr_zero`,
  `Sym.Kernel.intBits_urem`, `Sym.Kernel.intCast_mod`, `Sym.Kernel.icmpV_bits`,
  `Sym.Kernel.selectV_bits` (and `Sym.SNode.eval_select_ok`, MojoProof/Kernels/FootEval.lean):
  an operation of the semantics whose result is a word had words as operands, and its result is
  the operation's on them (an `icmp` may compare pointers instead); `Sym.Kernel.ofBool_lsb`: bit
  0 of a boolean's `i1` word is the boolean.
* `Sym.Kernel.foldlM_keep`, `Sym.Kernel.range_lt`, `Sym.Kernel.withAttrs_range` and
  `Sym.Kernel.callBnd_holds`: a `range(i<w> lo, hi)` return attribute, `0 ≤ lo < hi ≤ 2 ^ w`,
  bounds every word a call returns by `hi`.
* `Sym.Kernel.arith_holds`, `Sym.Kernel.cast_holds`, `Sym.Kernel.remBnd_holds`,
  `Sym.Kernel.idxLt_lt`, `Sym.Kernel.two_mul_lt`, `Sym.Kernel.IdxBnd.join_holds`: the sum and
  product rules, the cast rules, the remainder rule, the guard rule's reading of a predicate and
  the `select` rule of any condition.
* `Sym.Kernel.idxNode_holds`, `Sym.Kernel.idxStep_holds`, `Sym.Kernel.idxGuard_holds`: each
  rule's step, from the bounds of the operands below; `Sym.Kernel.idxUb_holds`, the induction on
  the depth.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A closed term has one value**, at every argument list: its value at `args` is its value at
`[]`. -/
theorem Kernel.Extent.eval_closed {args : List Val} :
    ∀ {t : Kernel.Extent}, t.closed = true → t.eval args = t.eval []
  | .const _, _ => rfl
  | .word _, h => by cases h
  | .add a b, h | .sub a b, h | .mul a b, h | .div a b, h => by
    simp only [Kernel.Extent.closed, Bool.and_eq_true] at h
    simp only [Kernel.Extent.eval, Kernel.Extent.eval_closed h.1, Kernel.Extent.eval_closed h.2]
  | .ite0 c a b, h => by
    simp only [Kernel.Extent.closed, Bool.and_eq_true] at h
    simp only [Kernel.Extent.eval, Kernel.Extent.eval_closed h.1.1, Kernel.Extent.eval_closed h.1.2,
      Kernel.Extent.eval_closed h.2]

/-- **A footprint's closed extents are below their bound at every arguments**, for every program
`P`, kernel `fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: each
buffer `e` of `F` whose extent names no argument (`Kernel.Extent.closed`) has, at every argument
list `args`, a value below `2 ^ ((P.layout.ptr e.space).1 - 1)`, the bound `Kernel.Foot.Pre`'s
field `nowrap` asks of it (`Kernel.footOf_fits`): no such extent makes `nowrap`'s bound false at
every arguments. Of an extent that names an argument it says nothing. -/
theorem Kernel.footOf_closed {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    (hc : e.extent.closed = true) (args : List Val) :
    e.extent.eval args < 2 ^ ((P.layout.ptr e.space).1 - 1) := by
  have h := Kernel.footOf_fits hF e he
  simp only [Kernel.Extent.fits, hc, Bool.not_true, Bool.false_or, decide_eq_true_eq] at h
  rw [Kernel.Extent.eval_closed hc]
  exact h

/-- **`Kernel.Extent.norm` keeps a term's value**, at every argument list. -/
theorem Kernel.Extent.eval_norm (args : List Val) (t : Kernel.Extent) :
    t.norm.eval args = t.eval args := by
  unfold Kernel.Extent.norm
  split
  · rename_i h
    exact (Kernel.Extent.eval_closed h).symm
  · rfl

/-- **An obligation holds when its terms do**: if `Kernel.oblig t w` gives the obligations `os`
and each holds at `args`, then `t` is below `2 ^ w` at `args`. -/
theorem Kernel.oblig_lt {t : Kernel.Extent} {w : Nat} {os : List (Kernel.Extent × Nat)}
    {args : List Val} (h : Kernel.oblig t w = some os)
    (ho : ∀ o ∈ os, o.1.eval args < 2 ^ o.2) : t.eval args < 2 ^ w := by
  unfold Kernel.oblig at h
  split at h
  · rename_i hc
    split at h
    · rename_i hlt
      rw [Kernel.Extent.eval_closed hc]
      exact hlt
    · cases h
  · cases h
    exact ho _ List.mem_cons_self

/-- A vector of lanes is no word. -/
theorem Kernel.vec_map_ne {m : Except Fault (List Val)} {w : Nat} {r : BitVec w} :
    (Val.vec <$> m) ≠ .ok (.bits w r) := by
  cases m <;> simp [Functor.map, Except.map]

/-- **An operation lane by lane whose result is a word** is the operation on the operand itself
(a vector operand gives a vector). -/
theorem Kernel.lanes_bits {f : Nat → Val → Except Fault Val} {x : Val} {w : Nat}
    {r : BitVec w} (h : lanes f x = .ok (.bits w r)) : f 0 x = .ok (.bits w r) := by
  unfold lanes at h
  split at h
  · exact absurd h Kernel.vec_map_ne
  · exact h

/-- **An operation on pairs of lanes whose result is a word** is the operation on the operands
themselves (two vector operands give a vector or a fault). -/
theorem Kernel.lanes2_bits {f : Nat → Val → Val → Except Fault Val} {x y : Val} {w : Nat}
    {r : BitVec w} (h : lanes2 f x y = .ok (.bits w r)) : f 0 x y = .ok (.bits w r) := by
  unfold lanes2 at h
  split at h
  · split at h
    · exact absurd h Kernel.vec_map_ne
    · cases h
  · exact h

/-- **An integer operation of width `w` whose result is a word** had words of width `w` as its
operands, and is `intBits` on them. -/
theorem Kernel.intBin_bits {w : Nat} {op : BinOp} {fl : IntFlags} {x y : Val} {w' : Nat}
    {r : BitVec w'} (h : intBin w op fl x y = .ok (.bits w' r)) :
    ∃ a b : BitVec w, x = .bits w a ∧ y = .bits w b ∧ intBits op fl a b = .ok (.bits w' r) := by
  unfold intBin at h
  split at h
  · rename_i w₁ a w₂ b
    split at h
    · rename_i hw
      obtain ⟨rfl, rfl⟩ := hw
      simp only [BitVec.cast_eq] at h
      exact ⟨a, b, rfl, rfl, h⟩
    · cases h
  all_goals first
    | cases h
    | (split at h <;> cases h)

/-- **A result of `intBits` that is a word** is its word `x`: the widths agree and the values
too. -/
theorem Kernel.res_bits {w w' : Nat} {x : BitVec w} {r : BitVec w'} {bad : Bool}
    (h : (pure (if bad then Val.poison else .bits w x) : Except Fault Val) = .ok (.bits w' r)) :
    w' = w ∧ r.toNat = x.toNat := by
  cases bad
  · have h' : Val.bits w x = Val.bits w' r := Except.ok.inj h
    cases h'
    exact ⟨rfl, rfl⟩
  · have h' : Val.poison = Val.bits w' r := Except.ok.inj h
    cases h'

/-- **An `add` whose result is a word** is the sum of its operands modulo `2 ^ w`. -/
theorem Kernel.intBits_add {w : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat}
    {r : BitVec w'} (h : intBits .add fl a b = .ok (.bits w' r)) :
    w' = w ∧ r.toNat = (a.toNat + b.toNat) % 2 ^ w := by
  obtain ⟨rfl, hr⟩ := Kernel.res_bits h
  exact ⟨rfl, by rw [hr, BitVec.toNat_add]⟩

/-- **A `mul` whose result is a word** is the product of its operands modulo `2 ^ w`. -/
theorem Kernel.intBits_mul {w : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat}
    {r : BitVec w'} (h : intBits .mul fl a b = .ok (.bits w' r)) :
    w' = w ∧ r.toNat = (a.toNat * b.toNat) % 2 ^ w := by
  obtain ⟨rfl, hr⟩ := Kernel.res_bits h
  exact ⟨rfl, by rw [hr, BitVec.toNat_mul]⟩

/-- **A `udiv` whose result is a word** is the quotient of its operands, rounded down. -/
theorem Kernel.intBits_udiv {w : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat}
    {r : BitVec w'} (h : intBits .udiv fl a b = .ok (.bits w' r)) :
    w' = w ∧ r.toNat = a.toNat / b.toNat := by
  unfold intBits at h
  dsimp only at h
  split at h
  · cases h
  · obtain ⟨rfl, hr⟩ := Kernel.res_bits h
    exact ⟨rfl, by rw [hr, BitVec.toNat_udiv]⟩

/-- **A word below the sign bit has a clear sign bit**, for every width `w` and word `a` of `w`
bits below `2 ^ (w - 1)`. -/
theorem Kernel.msb_false_of_lt {w : Nat} {a : BitVec w} (ha : a.toNat < 2 ^ (w - 1)) :
    a.msb = false := by
  rw [BitVec.msb_eq_false_iff_two_mul_lt]
  rcases Nat.eq_zero_or_pos w with rfl | hw
  · simp only [Nat.zero_sub, Nat.pow_zero] at ha
    simp only [Nat.pow_zero]
    omega
  · have h2 : 2 ^ w = 2 * 2 ^ (w - 1) := by
      rw [← Nat.pow_succ']
      congr 1
      omega
    omega

/-- **An `sdiv` of operands below the sign bit whose result is a word** is the quotient of its
operands, rounded down (both nonnegative, `BitVec.sdiv` is `BitVec.udiv`). -/
theorem Kernel.intBits_sdiv {w : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat}
    {r : BitVec w'} (h : intBits .sdiv fl a b = .ok (.bits w' r)) (ha : a.toNat < 2 ^ (w - 1))
    (hb : b.toNat < 2 ^ (w - 1)) : w' = w ∧ r.toNat = a.toNat / b.toNat := by
  unfold intBits at h
  dsimp only at h
  split at h
  · cases h
  · split at h
    · cases h
    · obtain ⟨rfl, hr⟩ := Kernel.res_bits h
      refine ⟨rfl, ?_⟩
      rw [hr, BitVec.sdiv, Kernel.msb_false_of_lt ha, Kernel.msb_false_of_lt hb]
      exact BitVec.toNat_udiv

/-- **An `xor` whose result is a word** of operands below `2 ^ k` is below `2 ^ k`, for every
`k`. -/
theorem Kernel.intBits_xor_lt {w k : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat}
    {r : BitVec w'} (h : intBits .xor fl a b = .ok (.bits w' r)) (ha : a.toNat < 2 ^ k)
    (hb : b.toNat < 2 ^ k) : w' = w ∧ r.toNat < 2 ^ k := by
  unfold intBits at h
  dsimp only at h
  obtain ⟨rfl, hr⟩ := Kernel.res_bits h
  refine ⟨rfl, ?_⟩
  rw [hr, BitVec.toNat_xor]
  exact Nat.xor_lt_two_pow ha hb

/-- **An `ashr` by `w - 1` whose result is a word**, of a word of `w` bits below the sign bit, is
0. -/
theorem Kernel.intBits_ashr_zero {w : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat}
    {r : BitVec w'} (h : intBits .ashr fl a b = .ok (.bits w' r)) (ha : a.toNat < 2 ^ (w - 1))
    (hb : b.toNat = w - 1) : w' = w ∧ r.toNat = 0 := by
  unfold intBits at h
  dsimp only at h
  obtain ⟨rfl, hr⟩ := Kernel.res_bits h
  refine ⟨rfl, ?_⟩
  rw [hr, hb, BitVec.sshiftRight_eq_of_msb_false (Kernel.msb_false_of_lt ha),
    BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
  exact Nat.div_eq_of_lt ha

/-- **A `urem` whose result is a word** is the remainder of its operands, by a divisor that is not
0 (a divisor 0 is undefined behavior). -/
theorem Kernel.intBits_urem {w : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat}
    {r : BitVec w'} (h : intBits .urem fl a b = .ok (.bits w' r)) :
    w' = w ∧ r.toNat = a.toNat % b.toNat ∧ b.toNat ≠ 0 := by
  unfold intBits at h
  dsimp only at h
  split at h
  · cases h
  · rename_i hb
    obtain ⟨rfl, hr⟩ := Kernel.res_bits h
    exact ⟨rfl, by rw [hr, BitVec.toNat_umod],
      fun h0 => hb (BitVec.eq_of_toNat_eq (by simp [h0]))⟩

/-- **A `sub` whose result is a word** is the difference of its operands modulo `2 ^ w`. -/
theorem Kernel.intBits_sub {w : Nat} {fl : IntFlags} {a b : BitVec w} {w' : Nat}
    {r : BitVec w'} (h : intBits .sub fl a b = .ok (.bits w' r)) :
    w' = w ∧ r.toNat = (2 ^ w - b.toNat + a.toNat) % 2 ^ w := by
  obtain ⟨rfl, hr⟩ := Kernel.res_bits h
  exact ⟨rfl, by rw [hr, BitVec.toNat_sub]⟩

/-- **A word below the sign bit**: a number below `2 ^ (v - 1)` has its double below `2 ^ v`. -/
theorem Kernel.two_mul_lt {v n : Nat} (h : n < 2 ^ (v - 1)) : 2 * n < 2 ^ v := by
  cases v with
  | zero => simp at h; simp [h]
  | succ v =>
    rw [Nat.add_sub_cancel] at h
    rw [Nat.pow_succ]
    omega

/-- **An integer cast whose result is a word** (`trunc`, `zext`, `sext`) had a word `b` as its
operand, and has the cast's width; its value is `b`'s modulo `2 ^ w`, for `sext` when `b` is below
its sign bit. -/
theorem Kernel.intCast_mod {op : CastOp} (hop : op = .trunc ∨ op = .zext ∨ op = .sext) {w : Nat}
    {x : Val} {w' : Nat} {r : BitVec w'} (h : intCast op w x = .ok (.bits w' r)) :
    ∃ (v : Nat) (b : BitVec v), x = .bits v b ∧ w' = w ∧
      ((op = .sext → 2 * b.toNat < 2 ^ v) → r.toNat = b.toNat % 2 ^ w) := by
  cases x with
  | bits v b =>
    refine ⟨v, b, rfl, ?_⟩
    rcases hop with rfl | rfl | rfl
    · have h' : Val.bits w (b.setWidth w) = Val.bits w' r := Except.ok.inj h
      cases h'
      exact ⟨rfl, fun _ => BitVec.toNat_setWidth _ _⟩
    · have h' : Val.bits w (b.setWidth w) = Val.bits w' r := Except.ok.inj h
      cases h'
      exact ⟨rfl, fun _ => BitVec.toNat_setWidth _ _⟩
    · have h' : Val.bits w (b.signExtend w) = Val.bits w' r := Except.ok.inj h
      cases h'
      refine ⟨rfl, fun hs => ?_⟩
      rw [BitVec.signExtend_eq_setWidth_of_msb_false
        (BitVec.msb_eq_false_iff_two_mul_lt.2 (hs rfl)), BitVec.toNat_setWidth]
  | _ => cases h

/-- **An `icmp` whose result is a word** compared two words of one width (its value `Val.ofBool`
of the predicate on them) or two pointers. -/
theorem Kernel.icmpV_bits {l : Layout} {m : Mem} {p : ICmp} {t : Ty} {x y : Val} {n : Nat}
    {c : BitVec n} (h : icmpV l m p t x y = .ok (.bits n c)) :
    (∃ (w : Nat) (a b : BitVec w), x = .bits w a ∧ y = .bits w b ∧
      Val.bits n c = Val.ofBool (p.holds a b)) ∨ ∃ u v, x = .ptr u ∧ y = .ptr v := by
  unfold icmpV lanes2 at h
  split at h
  · split at h
    · simp only [Functor.map, Except.map] at h
      split at h <;> cases h
    · cases h
  · dsimp only [strict2] at h
    split at h
    · cases h
    · cases h
    · cases h
    · cases h
    · split at h
      · split at h
        · rename_i hw
          subst hw
          simp only [BitVec.cast_eq] at h
          exact Or.inl ⟨_, _, _, rfl, rfl, (Except.ok.inj h).symm⟩
        · cases h
      · exact Or.inr ⟨_, _, rfl, rfl⟩
      · cases h

/-- **`Kernel.IdxBnd.join`'s bound holds** at the arguments `args` of a value of which one of the
arms' bounds `A` and `B` holds when its obligations do, when the join's obligations hold. -/
theorem Kernel.IdxBnd.join_holds {A B C : Kernel.IdxBnd} {args : List Val} {u : Val}
    (h : A.join B = some C) (hC : C.Ok args)
    (hu : (A.Ok args → A.Holds args u) ∨ (B.Ok args → B.Holds args u)) : C.Holds args u := by
  unfold Kernel.IdxBnd.join at h
  split at h
  · rename_i hw
    split at h
    · rename_i h0
      cases h
      simp only [Kernel.IdxBnd.Ok, List.forall_mem_append] at hC
      intro w r hr
      rcases hu with hu | hu
      · obtain ⟨h1, h2, -⟩ := hu hC.1 w r hr
        have h3 : r.toNat ≤ 0 := by simpa [h0, Kernel.Extent.eval] using h2
        exact ⟨h1, by omega, fun e => by cases e⟩
      · obtain ⟨h1, h2, -⟩ := hu hC.2 w r hr
        exact ⟨h1.trans hw.symm, h2, fun e => by cases e⟩
    · split at h
      · rename_i hd
        cases h
        simp only [Kernel.IdxBnd.Ok, List.forall_mem_append] at hC
        intro w r hr
        rcases hu with hu | hu
        · obtain ⟨h1, h2, -⟩ := hu hC.1 w r hr
          exact ⟨h1, h2, fun e => by cases e⟩
        · obtain ⟨h1, h2, -⟩ := hu hC.2 w r hr
          refine ⟨h1.trans hw.symm, ?_, fun e => by cases e⟩
          rcases hd with hd | hd
          · have h3 : r.toNat ≤ 0 := by simpa [hd, Kernel.Extent.eval] using h2
            omega
          · rw [hd]
            exact h2
      · cases h
  · cases h

/-- **A `select` whose result is a word** had a word as its condition, and is the operand that
bit 0 of the condition picks. -/
theorem Kernel.selectV_bits {t : Ty} {c a b : Val} {w : Nat} {r : BitVec w}
    (h : selectV t c a b = .ok (.bits w r)) :
    ∃ (n : Nat) (y : BitVec n), c = .bits n y ∧ (if y.getLsbD 0 then a else b) = .bits w r := by
  unfold selectV at h
  split at h
  · split at h
    · exact absurd h Kernel.vec_map_ne
    · cases h
  · unfold selectV.pick at h
    split at h
    · exact ⟨_, _, rfl, Except.ok.inj h⟩
    · have h' : fill .poison t = .bits w r := Except.ok.inj h
      cases t <;> simp [fill] at h'
    · cases h
    · cases h

/-- **Bit 0 of an `i1` word of a boolean** is the boolean. -/
theorem Kernel.ofBool_lsb {n : Nat} {y : BitVec n} {z : Bool} (h : Val.bits n y = Val.ofBool z) :
    y.getLsbD 0 = z := by
  simp only [Val.ofBool] at h
  cases h
  cases z <;> rfl

/-- **A fold whose steps keep their state or give `z`**: if each step of `f` gives its state or
`z`, a fold that ends at a value `r` other than `z` started at `r`, and each step keeps `r`. -/
theorem Kernel.foldlM_keep {α β ε : Type} {f : α → β → Except ε α} {z : α}
    (hf : ∀ s a r, f s a = .ok r → r = s ∨ r = z) :
    ∀ {l : List β} {s r : α}, l.foldlM f s = .ok r → r ≠ z → r = s ∧ ∀ a ∈ l, f r a = .ok r
  | [], s, r, h, _ => by
    have h' : s = r := Except.ok.inj h
    exact ⟨h'.symm, fun _ ha => by cases ha⟩
  | a :: l, s, r, h, hz => by
    rw [List.foldlM_cons] at h
    obtain ⟨s', h₁, h₂⟩ := Except.bind_eq_ok.1 h
    obtain ⟨rfl, hl⟩ := Kernel.foldlM_keep hf h₂ hz
    rcases hf s a _ h₁ with rfl | rfl
    · exact ⟨rfl, fun b hb => by
        rcases List.mem_cons.1 hb with rfl | hb
        · exact h₁
        · exact hl b hb⟩
    · exact absurd rfl hz

/-- **A word inside a range**: a word `x` below `2 ^ w` that `withAttrs`'s test of
`range(i<w> lo, hi)`, `0 ≤ lo < hi ≤ 2 ^ w`, keeps is below `hi`. -/
theorem Kernel.range_lt {w x : Nat} {lo hi : Int} (hx : x < 2 ^ w) (hlo : 0 ≤ lo) (hlh : lo < hi)
    (hhi : hi ≤ 2 ^ w)
    (h : ((x : Int) - lo) % (2 ^ w : Int) < (hi - lo) % (2 ^ w : Int)) : (x : Int) < hi := by
  have hx' : (x : Int) < (2 : Int) ^ w := by exact_mod_cast hx
  generalize (2 : Int) ^ w = N at h hx' hhi
  by_cases hxl : (x : Int) < lo
  · omega
  · rw [Int.emod_eq_of_lt (by omega) (by omega)] at h
    by_cases hN : hi - lo < N
    · rw [Int.emod_eq_of_lt (by omega) hN] at h
      omega
    · rw [show hi - lo = N by omega, Int.emod_self] at h
      omega

/-- **A `range` return attribute bounds a word**, for every layout, memory, integer type,
attributes and value: a word that `withAttrs` gives at `i<w₀>`, with attributes holding
`range(i<w₁> lo, hi)`, `0 ≤ lo < hi ≤ 2 ^ w₁`, has width `w₁` and is below `hi` (each attribute
keeps the value or makes it `poison`, `Kernel.foldlM_keep`). -/
theorem Kernel.withAttrs_range {l : Layout} {m : Mem} {w₀ : Nat} {attrs : List Attr} {x : Val}
    {w : Nat} {b : BitVec w} (h : withAttrs l m (.int w₀) attrs x = .ok (.bits w b))
    {w₁ : Nat} {lo hi : Int} (ha : Attr.range (.int w₁) lo hi ∈ attrs) (hlo : 0 ≤ lo)
    (hlh : lo < hi) (hhi : hi ≤ 2 ^ w₁) : w = w₁ ∧ (b.toNat : Int) < hi := by
  unfold withAttrs at h
  dsimp only at h
  obtain ⟨v, hv, h⟩ := Except.bind_eq_ok.1 h
  have hvb : v = .bits w b := by
    split at h
    · cases h
    · exact Except.ok.inj h
  subst hvb
  have key := Kernel.foldlM_keep (z := Val.poison) ?step hv (fun e => by cases e)
  case step =>
    intro s a r hs
    split at hs
    all_goals try split_ifs at hs
    all_goals try simp only [bind, Except.bind, pure, Except.pure] at hs
    all_goals try split at hs
    all_goals first
      | (cases hs; done)
      | (cases hs; first
          | exact Or.inl rfl
          | exact Or.inr rfl
          | (split <;> first | exact Or.inl rfl | exact Or.inr rfl))
  obtain ⟨-, hall⟩ := key
  have hr := hall _ ha
  dsimp only at hr
  split at hr
  · cases hr
  · rename_i hw
    split at hr
    · cases hr
    · split at hr
      · rename_i hc
        simp only [ne_eq, not_or, Decidable.not_not] at hw
        obtain ⟨rfl, -⟩ := hw
        exact ⟨rfl, Kernel.range_lt b.isLt hlo hlh hhi hc⟩
      · cases hr

/-- **A call's range bounds its word**, for every program `P`, kernel `fn` and call node at
`(lbl, pc)` that `Kernel.callBnd` bounds by `B`: at every valuation of `P` and `fn` and node
values, the call's value satisfies `B` (`Kernel.withAttrs_range`: a special register's
declaration's `range`). -/
theorem Kernel.callBnd_holds {P : Program} {fn : Func} {lbl pc : Nat} {B : Kernel.IdxBnd}
    (h : Kernel.callBnd P fn lbl pc = some B) {V : Valuation} (hP : V.ctx.prog = P)
    (hfn : V.fn = fn) {vs : List (Except Fault Val)} {u : Val}
    (he : (SNode.call lbl pc).eval V vs = .ok u) (args : List Val) : B.Holds args u := by
  unfold Kernel.callBnd at h
  split at h
  · rename_i dst fm ty g md hs
    split at h
    · rename_i fn' hf
      split at h
      · rename_i w hret
        split at h
        · rename_i lo hi hfs
          split at h
          · rename_i hc
            cases h
            obtain ⟨hlo, hlt, hhi⟩ := hc
            obtain ⟨a, ha, hfa⟩ := List.exists_of_findSome?_eq_some hfs
            have hra : a = .range (.int w) lo hi := by
              split at hfa
              · split at hfa
                · rename_i hw
                  cases hfa
                  subst hw
                  rfl
                · cases hfa
              · cases hfa
            subst hra
            simp only [SNode.eval, Valuation.stmt_of_fn hfn hs] at he
            rw [hP, hf] at he
            intro w' r hu
            subst hu
            have hw : ∃ x, withAttrs P.layout V.mem fn'.ret fn'.retAttrs x =
                .ok (.bits w' r) := by
              revert he
              cases P.intrinsics.lookup g with
              | none => intro he; cases he
              | some i => cases i <;> intro he <;> first | exact ⟨_, he⟩ | cases he
            obtain ⟨x, hx⟩ := hw
            rw [hret] at hx
            obtain ⟨rfl, hlt'⟩ := Kernel.withAttrs_range hx ha hlo hlt hhi
            have hhi' := Int.toNat_of_nonneg (show 0 ≤ hi by omega)
            refine ⟨rfl, ?_, fun e => by cases e⟩
            show r.toNat ≤ hi.toNat - 1
            omega
          · cases h
        · cases h
      · cases h
    · cases h
  · cases h

/-- **The sum and product rules hold**: for an operation `op` of width `w` whose word is `f` of
its operands' values modulo `2 ^ w`, `f` monotone, and a term `t` whose value is `f` of the
bounds' terms, the bound `Kernel.IdxBnd.arith` gives holds of the operation's value when its
obligations do (no wrap: `t` below `2 ^ w`), from the operands' bounds. -/
theorem Kernel.arith_holds {w : Nat} {op : BinOp} {fl : IntFlags} (f : Nat → Nat → Nat)
    (hf : ∀ {a b : BitVec w} {w' : Nat} {r : BitVec w'}, intBits op fl a b = .ok (.bits w' r) →
      w' = w ∧ r.toNat = f a.toNat b.toNat % 2 ^ w)
    (hmono : ∀ {a b a' b' : Nat}, a ≤ a' → b ≤ b' → f a b ≤ f a' b')
    {A B C : Kernel.IdxBnd} {t : Kernel.Extent} {args : List Val}
    (ht : t.eval args = f (A.hi.eval args) (B.hi.eval args))
    (hc : Kernel.IdxBnd.arith w A B t = some C) (hC : C.Ok args)
    {x y u : Val} (hA : A.Ok args → A.Holds args x) (hB : B.Ok args → B.Holds args y)
    (hl : lanes2 (fun _ => intBin w op fl) x y = .ok u) : C.Holds args u := by
  simp only [Kernel.IdxBnd.arith, Option.map_eq_some_iff] at hc
  obtain ⟨os, hos, rfl⟩ := hc
  simp only [Kernel.IdxBnd.Ok, List.forall_mem_append] at hC
  obtain ⟨⟨hAo, hBo⟩, hoo⟩ := hC
  intro w' r hu
  subst hu
  obtain ⟨a, b, rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hl)
  obtain ⟨hw, hr⟩ := hf hi
  obtain ⟨-, ha₁, ha₂⟩ := hA hAo _ a rfl
  obtain ⟨-, hb₁, hb₂⟩ := hB hBo _ b rfl
  have hlt := Kernel.oblig_lt hos hoo
  rw [Kernel.Extent.eval_norm, ht] at hlt
  refine ⟨hw, ?_, fun he => ?_⟩
  · show r.toNat ≤ t.norm.eval args
    rw [Kernel.Extent.eval_norm, ht, hr]
    exact le_trans (Nat.mod_le _ _) (hmono ha₁ hb₁)
  · simp only [Bool.and_eq_true] at he
    show r.toNat = t.norm.eval args
    rw [Kernel.Extent.eval_norm, ht, hr, ha₂ he.1, hb₂ he.2, Nat.mod_eq_of_lt hlt]

/-- **The cast rules hold**: for `trunc`, `zext` and `sext` to `w` bits, the bound
`Kernel.IdxBnd.cast` gives from the operand's bound `A` and the cast's obligations `os` holds of
the cast's value when its obligations do (for `sext`, `os` gives that `A`'s term is below the
sign bit). -/
theorem Kernel.cast_holds {op : CastOp} (hop : op = .trunc ∨ op = .zext ∨ op = .sext) {w : Nat}
    {A C : Kernel.IdxBnd} {os : List (Kernel.Extent × Nat)} {args : List Val}
    (hc : Kernel.IdxBnd.cast w A os = some C) (hC : C.Ok args)
    (hs : op = .sext → (∀ o ∈ os, o.1.eval args < 2 ^ o.2) →
      A.hi.eval args < 2 ^ (A.width - 1))
    {x u : Val} (hA : A.Ok args → A.Holds args x) (hl : lanes (fun _ => intCast op w) x = .ok u) :
    C.Holds args u := by
  intro w' r hu
  subst hu
  have hl' := Kernel.lanes_bits hl
  obtain ⟨v, b, rfl, rfl, hr⟩ := Kernel.intCast_mod hop hl'
  unfold Kernel.IdxBnd.cast at hc
  split at hc
  · rename_i hex
    simp only [Option.map_eq_some_iff] at hc
    obtain ⟨os', hos', rfl⟩ := hc
    simp only [Kernel.IdxBnd.Ok, List.forall_mem_append] at hC
    obtain ⟨⟨hAo, hoo⟩, hoo'⟩ := hC
    obtain ⟨rfl, hb₁, hb₂⟩ := hA hAo _ b rfl
    have hlt := Kernel.oblig_lt hos' hoo'
    have hr' := hr (fun e => Kernel.two_mul_lt (lt_of_le_of_lt hb₁ (hs e hoo)))
    have hre : r.toNat = A.hi.eval args := by rw [hr', hb₂ hex, Nat.mod_eq_of_lt hlt]
    exact ⟨rfl, hre.le, fun _ => hre⟩
  · cases hc
    simp only [Kernel.IdxBnd.Ok, List.forall_mem_append] at hC
    obtain ⟨hAo, hoo⟩ := hC
    obtain ⟨rfl, hb₁, -⟩ := hA hAo _ b rfl
    have hr' := hr (fun e => Kernel.two_mul_lt (lt_of_le_of_lt hb₁ (hs e hoo)))
    refine ⟨rfl, ?_, fun e => by cases e⟩
    show r.toNat ≤ A.hi.eval args
    rw [hr']
    exact le_trans (Nat.mod_le _ _) hb₁

/-- **The guard rule's reading of a predicate is sound**: a predicate `p` taken at `pol` that
`Kernel.idxLt` reads as `x < b` (unsigned, or signed with `x` below the sign bit) gives that
`a`'s unsigned value is below `b`'s, for words `a`, `b` with `p.holds a b = pol`. -/
theorem Kernel.idxLt_lt {p : ICmp} {pol s : Bool} {w : Nat} {a b : BitVec w}
    (h : Kernel.idxLt p pol = some s) (hp : p.holds a b = pol)
    (hs : s = true → 2 * a.toNat < 2 ^ w) : a.toNat < b.toNat := by
  have hsg : ∀ {x y : BitVec w}, 2 * x.toNat < 2 ^ w → x.toInt < y.toInt → x.toNat < y.toNat := by
    intro x y hx hxy
    rw [BitVec.toInt_eq_toNat_cond, BitVec.toInt_eq_toNat_cond (x := y)] at hxy
    simp only [hx, ↓reduceIte] at hxy
    generalize (2 ^ w : Nat) = N at hxy
    split at hxy <;> omega
  cases p <;> cases pol <;> cases h
  all_goals simp only [ICmp.holds, BitVec.ult, BitVec.ule, BitVec.slt, BitVec.sle,
    decide_eq_true_eq, decide_eq_false_iff_not, Nat.not_le, Int.not_le] at hp
  all_goals first
    | exact hp
    | exact hsg (hs rfl) hp

/-- **The remainder rule holds**, for every fuel, operand bound `rec` sound at every prefix of the
path `(l, ds, S) :: ps` (`hrec`, as `Kernel.idxNode_holds`'s), valuation and path whose blocks exit
without `phi`s: a node `sub a, b` of a prefix's last block that `Kernel.remBnd` bounds by `B`,
with a value on the values of the nodes before it, satisfies `B` when `B`'s obligations hold.
Each node of the form gives its value (`Kernel.nodeOf_lastWith`), the `trunc`'s operand has
`a`'s value (`Kernel.keyOf_lastWith`), the `trunc` keeps it (`a`'s bound below `2 ^ v`) and the
quotient is `a / E`, so the product does not wrap and the difference is `a % E`; when `E` is 0 the
`select` gives 0 and the difference is `a`. -/
theorem Kernel.remBnd_holds {fuel : Nat}
    {rec : List Summary → SVal → Option Kernel.IdxBnd} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hrec : ∀ {qs : List (Nat × List Cond × Summary)} {v : SVal} {B : Kernel.IdxBnd} {u : Val},
      qs <+: ps → rec (((l, ds, S) :: qs).map (·.2.2)).reverse v = some B → B.Ok args →
      v.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok u →
      B.Holds args u)
    {qs : List (Nat × List Cond × Summary)} (hq : qs <+: ps) {j : Nat} {fl : IntFlags} {w : Nat}
    {a b : SVal} {B : Kernel.IdxBnd} {u : Val}
    (h : Kernel.remBnd fuel rec (((l, ds, S) :: qs).map (·.2.2)).reverse a b = some B)
    (hB : B.Ok args)
    (he : (SNode.bin .sub fl w a b).eval (V.lastWith false l S qs).1
      (vals (V.lastWith false l S qs).1 ((V.lastWith false l S qs).2.2.nodes.take j)) = .ok u) :
    B.Holds args u := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  unfold Kernel.remBnd at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨n₁, hn₁, h⟩ := h
  split at h
  swap
  · cases h
  rename_i cb fm wm q e
  simp only [Option.bind_eq_some_iff] at h
  obtain ⟨n₂, hn₂, h⟩ := h
  split at h
  swap
  · cases h
  rename_i cq wz q₁
  simp only [Option.bind_eq_some_iff] at h
  obtain ⟨n₃, hn₃, h⟩ := h
  split at h
  swap
  · cases h
  rename_i cs ts c wl q₂
  simp only [Option.bind_eq_some_iff] at h
  obtain ⟨n₄, hn₄, h⟩ := h
  split at h
  swap
  · cases h
  rename_i cc wc t wc'
  simp only [Option.bind_eq_some_iff] at h
  obtain ⟨n₅, hn₅, h⟩ := h
  split at h
  swap
  · cases h
  rename_i cu fd v y dv
  simp only [Option.bind_eq_some_iff] at h
  obtain ⟨n₆, hn₆, h⟩ := h
  split at h
  swap
  · cases h
  rename_i cy wt a'
  simp only [Option.bind_eq_some_iff, Option.guard_eq_some'] at h
  obtain ⟨k, hk, -, hk', A, hA, E, hE, T, hT, D, hD, os, hos, h⟩ := h
  split at h
  swap
  · cases h
  rename_i hc
  obtain ⟨hEx, hTx, hDx, hTE, hDE⟩ := hc
  cases h
  simp only [Kernel.IdxBnd.Ok, List.forall_mem_append] at hB
  obtain ⟨⟨⟨⟨hAo, hEo⟩, hTo⟩, hDo⟩, hoo⟩ := hB
  have hAv := Kernel.oblig_lt hos hoo
  obtain ⟨x, yv, hxe, hye, hl⟩ := SNode.eval_bin_ok he
  intro w' r hu
  subst hu
  obtain ⟨av, bv, rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hl)
  obtain ⟨hw, hr⟩ := Kernel.intBits_sub hi
  subst hw
  obtain ⟨hwA, ha₁, -⟩ := hrec hq hA hAo hxe _ av rfl
  refine ⟨hwA, ?_, fun h => by cases h⟩
  -- the product
  obtain ⟨qs₁, j₁, hq₁, hc₁, hn₁e⟩ := Kernel.nodeOf_lastWith (hxq hq) hn₁ hye
  subst hc₁
  have hq₁' := hq₁.trans hq
  obtain ⟨qv, ev, hqe, hee, hl₁⟩ := SNode.eval_bin_ok hn₁e
  obtain ⟨qb, eb, rfl, rfl, hi₁⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hl₁)
  obtain ⟨hw₁, hr₁⟩ := Kernel.intBits_mul hi₁
  subst hw₁
  obtain ⟨-, -, heb⟩ := hrec hq₁' hE hEo hee _ eb rfl
  have heb' := heb hEx
  -- the zext
  obtain ⟨qs₂, j₂, hq₂, hc₂, hn₂e⟩ := Kernel.nodeOf_lastWith (hxq hq₁') hn₂ hqe
  subst hc₂
  have hq₂' := hq₂.trans hq₁'
  obtain ⟨q1v, hq1e, hl₂⟩ := SNode.eval_cast_ok hn₂e
  have hl₂' := Kernel.lanes_bits hl₂
  obtain ⟨v₃, sb, rfl, hw₂, hr₂⟩ := Kernel.intCast_mod (Or.inr (Or.inl rfl)) hl₂'
  have hr₂' := hr₂ (fun e => by cases e)
  -- the select
  obtain ⟨qs₃, j₃, hq₃, hc₃, hn₃e⟩ := Kernel.nodeOf_lastWith (hxq hq₂') hn₃ hq1e
  subst hc₃
  have hq₃' := hq₃.trans hq₂'
  obtain ⟨cv, zv, q2v, hce, hze, hq2e, hsel⟩ := SNode.eval_select_ok hn₃e
  have hz0 := (Except.ok.inj hze).symm
  subst hz0
  obtain ⟨n, yc, rfl, hpick⟩ := Kernel.selectV_bits hsel
  -- the test
  obtain ⟨qs₄, j₄, hq₄, hc₄, hn₄e⟩ := Kernel.nodeOf_lastWith (hxq hq₃') hn₄ hce
  subst hc₄
  have hq₄' := hq₄.trans hq₃'
  obtain ⟨tv, zv', hte, hze', hcmp⟩ := SNode.eval_icmp_ok hn₄e
  have hz' := (Except.ok.inj hze').symm
  subst hz'
  rcases Kernel.icmpV_bits hcmp with ⟨w₅, a₅, b₅, rfl, hzb, hcb⟩ | ⟨_, _, _, hzp⟩
  swap
  · cases hzp
  cases hzb
  obtain ⟨-, -, hta⟩ := hrec hq₄' hT hTo hte _ a₅ rfl
  have hta' := hta hTx
  rw [hTE] at hta'
  have h0 : (BitVec.ofInt wc' 0).toNat = 0 := by simp
  have hhz : ICmp.eq.holds a₅ (BitVec.ofInt wc' 0) = decide (E.hi.eval args = 0) := by
    rw [← hta']
    simp only [ICmp.holds]
    rw [Bool.eq_iff_iff, beq_iff_eq, decide_eq_true_iff, BitVec.toNat_eq, h0]
  rw [Kernel.ofBool_lsb hcb, hhz] at hpick
  rw [Kernel.Extent.eval_norm]
  simp only [Kernel.Extent.eval]
  have hav := av.isLt
  by_cases hz : E.hi.eval args = 0
  · simp only [hz, decide_true, ↓reduceIte] at hpick ⊢
    have hs0 : sb.toNat = 0 := by cases hpick; simp
    rw [hr, hr₁, hr₂', hs0]
    simp only [Nat.zero_mod, Nat.zero_mul, Nat.sub_zero, Nat.add_mod_left,
      Nat.mod_eq_of_lt hav]
    exact ha₁
  · simp only [hz, decide_false, Bool.false_eq_true, ↓reduceIte] at hpick ⊢
    subst hpick
    -- the quotient
    obtain ⟨qs₅, j₅, hq₅, hc₅, hn₅e⟩ := Kernel.nodeOf_lastWith (hxq hq₃') hn₅ hq2e
    subst hc₅
    have hq₅' := hq₅.trans hq₃'
    obtain ⟨yv', dvv, hyve, hdve, hl₅⟩ := SNode.eval_bin_ok hn₅e
    obtain ⟨yb, db, rfl, rfl, hi₅⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hl₅)
    obtain ⟨hw₅, hr₅⟩ := Kernel.intBits_udiv hi₅
    obtain ⟨-, -, hdb⟩ := hrec hq₅' hD hDo hdve _ db rfl
    have hdb' : db.toNat = E.hi.eval args := by
      rw [hdb hDx]
      rcases hDE with hDE | hDE
      · rw [hDE]
      · rw [hDE, Kernel.Extent.eval_norm]
        simp only [Kernel.Extent.eval, hz, ↓reduceIte]
    -- the dividend
    obtain ⟨qs₆, j₆, hq₆, hc₆, hn₆e⟩ := Kernel.nodeOf_lastWith (hxq hq₅') hn₆ hyve
    subst hc₆
    have hq₆' := hq₆.trans hq₅'
    obtain ⟨a'v, ha'e, hl₆⟩ := SNode.eval_cast_ok hn₆e
    have hl₆' := Kernel.lanes_bits hl₆
    obtain ⟨v₆, ab, rfl, hw₆, hr₆⟩ := Kernel.intCast_mod (Or.inl rfl) hl₆'
    have hr₆' := hr₆ (fun e => by cases e)
    have hkey := Kernel.keyOf_lastWith (V := V) hx hq hq₆' hk hk'
    rw [hxe, ha'e] at hkey
    have hkey' : Val.bits _ av = Val.bits v₆ ab := Option.some.inj hkey
    cases hkey'
    have hyb : yb.toNat = av.toNat := by
      rw [hr₆', ← hw₆, Nat.mod_eq_of_lt (lt_of_le_of_lt ha₁ hAv)]
    have hsb : sb.toNat = av.toNat / E.hi.eval args := by rw [hr₅, hyb, hdb']
    have hm : av.toNat / E.hi.eval args * E.hi.eval args ≤ av.toNat := Nat.div_mul_le_self _ _
    have hqb : qb.toNat = av.toNat / E.hi.eval args := by
      rw [hr₂', hsb, ← hw₂]
      exact Nat.mod_eq_of_lt (lt_of_le_of_lt (Nat.div_le_self _ _) av.isLt)
    have hbv : bv.toNat = av.toNat / E.hi.eval args * E.hi.eval args := by
      rw [hr₁, hqb, heb']
      exact Nat.mod_eq_of_lt (lt_of_le_of_lt hm av.isLt)
    have hmod : av.toNat % E.hi.eval args + av.toNat / E.hi.eval args * E.hi.eval args =
        av.toNat := by
      rw [Nat.mul_comm]
      exact Nat.mod_add_div _ _
    have hlt := Nat.mod_lt av.toNat (Nat.pos_of_ne_zero hz)
    rw [hr, hbv]
    generalize av.toNat / E.hi.eval args * E.hi.eval args = m at hm hmod
    have hs : 2 ^ w' - m + av.toNat = (av.toNat - m) + 2 ^ w' := by omega
    rw [hs, Nat.add_mod_right, Nat.mod_eq_of_lt (by omega)]
    omega

/-- **The rules at a node hold**, for every program `P`, kernel `fn`, fuel, operand bound `rec`
sound at every prefix of the path `(l, ds, S) :: ps` (`hrec`: a bound `rec` gives at a prefix's
last block holds of the operand's value there when its obligations do), valuation of `P` and
`fn`, and path whose blocks exit without `phi`s: a node of a prefix's last block that
`Kernel.idxNode` bounds by `B`, with a value on the values of the nodes before it, satisfies
`B` when `B`'s obligations hold. -/
theorem Kernel.idxNode_holds {P : Program} {fn : Func} {fuel : Nat}
    {rec : List Summary → SVal → Option Kernel.IdxBnd} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hrec : ∀ {qs : List (Nat × List Cond × Summary)} {v : SVal} {B : Kernel.IdxBnd} {u : Val},
      qs <+: ps → rec (((l, ds, S) :: qs).map (·.2.2)).reverse v = some B → B.Ok args →
      v.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok u →
      B.Holds args u)
    {qs : List (Nat × List Cond × Summary)} (hq : qs <+: ps) {j : Nat} {nd : SNode}
    {B : Kernel.IdxBnd} {u : Val}
    (h : Kernel.idxNode P fn fuel rec (((l, ds, S) :: qs).map (·.2.2)).reverse nd = some B)
    (hB : B.Ok args)
    (he : nd.eval (V.lastWith false l S qs).1 (vals (V.lastWith false l S qs).1
      ((V.lastWith false l S qs).2.2.nodes.take j)) = .ok u) :
    B.Holds args u := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  unfold Kernel.idxNode at h
  split at h
  next =>
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨A, hA, B', hB', h⟩ := h
    obtain ⟨x, y, hxe, hye, hl⟩ := SNode.eval_bin_ok he
    exact Kernel.arith_holds (· + ·) Kernel.intBits_add Nat.add_le_add rfl h hB
      (fun ho => hrec hq hA ho hxe) (fun ho => hrec hq hB' ho hye) hl
  next =>
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨A, hA, B', hB', h⟩ := h
    obtain ⟨x, y, hxe, hye, hl⟩ := SNode.eval_bin_ok he
    exact Kernel.arith_holds (· * ·) Kernel.intBits_mul Nat.mul_le_mul rfl h hB
      (fun ho => hrec hq hA ho hxe) (fun ho => hrec hq hB' ho hye) hl
  next =>
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨A, hA, B', hB', h⟩ := h
    split at h
    · rename_i hc
      cases h
      simp only [Kernel.IdxBnd.Ok, List.forall_mem_append] at hB
      obtain ⟨hAo, hBo⟩ := hB
      obtain ⟨x, y, hxe, hye, hl⟩ := SNode.eval_bin_ok he
      intro w' r hu
      subst hu
      obtain ⟨a', b', rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hl)
      obtain ⟨hw, hr⟩ := Kernel.intBits_udiv hi
      obtain ⟨-, ha₁, ha₂⟩ := hrec hq hA hAo hxe _ a' rfl
      obtain ⟨-, -, hb₂⟩ := hrec hq hB' hBo hye _ b' rfl
      have hbe := hb₂ hc.1
      refine ⟨hw, ?_, fun he' => ?_⟩
      · show r.toNat ≤ (Kernel.Extent.div A.hi B'.hi).norm.eval args
        rw [Kernel.Extent.eval_norm]
        simp only [Kernel.Extent.eval]
        rw [hr, ← hbe]
        exact Nat.div_le_div_right ha₁
      · show r.toNat = (Kernel.Extent.div A.hi B'.hi).norm.eval args
        rw [Kernel.Extent.eval_norm]
        simp only [Kernel.Extent.eval]
        rw [hr, ← hbe, ha₂ he']
    · cases h
  next =>
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨A, hA, B', hB', oa, hoa, ob, hob, h⟩ := h
    split at h
    · rename_i hc
      cases h
      have hAo : A.Ok args := fun o ho => hB o (by simp [ho])
      have hBo : B'.Ok args := fun o ho => hB o (by simp [ho])
      have hao : ∀ o ∈ oa, o.1.eval args < 2 ^ o.2 := fun o ho => hB o (by simp [ho])
      have hbo : ∀ o ∈ ob, o.1.eval args < 2 ^ o.2 := fun o ho => hB o (by simp [ho])
      obtain ⟨x, y, hxe, hye, hl⟩ := SNode.eval_bin_ok he
      intro w' r hu
      subst hu
      obtain ⟨a', b', rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hl)
      obtain ⟨-, ha₁, ha₂⟩ := hrec hq hA hAo hxe _ a' rfl
      obtain ⟨-, hb₁, hb₂⟩ := hrec hq hB' hBo hye _ b' rfl
      obtain ⟨hw, hr⟩ := Kernel.intBits_sdiv hi (lt_of_le_of_lt ha₁ (Kernel.oblig_lt hoa hao))
        (lt_of_le_of_lt hb₁ (Kernel.oblig_lt hob hbo))
      have hbe := hb₂ hc.1
      refine ⟨hw, ?_, fun he' => ?_⟩
      · show r.toNat ≤ (Kernel.Extent.div A.hi B'.hi).norm.eval args
        rw [Kernel.Extent.eval_norm]
        simp only [Kernel.Extent.eval]
        rw [hr, ← hbe]
        exact Nat.div_le_div_right ha₁
      · show r.toNat = (Kernel.Extent.div A.hi B'.hi).norm.eval args
        rw [Kernel.Extent.eval_norm]
        simp only [Kernel.Extent.eval]
        rw [hr, ← hbe, ha₂ he']
    · cases h
  next =>
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨A, hA, B', hB', oa, hoa, ob, hob, h⟩ := h
    cases h
    have hAo : A.Ok args := fun o ho => hB o (by simp [ho])
    have hBo : B'.Ok args := fun o ho => hB o (by simp [ho])
    have hao : ∀ o ∈ oa, o.1.eval args < 2 ^ o.2 := fun o ho => hB o (by simp [ho])
    have hbo : ∀ o ∈ ob, o.1.eval args < 2 ^ o.2 := fun o ho => hB o (by simp [ho])
    obtain ⟨x, y, hxe, hye, hl⟩ := SNode.eval_bin_ok he
    intro w' r hu
    subst hu
    obtain ⟨a', b', rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hl)
    obtain ⟨-, ha₁, -⟩ := hrec hq hA hAo hxe _ a' rfl
    obtain ⟨-, hb₁, -⟩ := hrec hq hB' hBo hye _ b' rfl
    obtain ⟨hw, hr⟩ := Kernel.intBits_xor_lt hi (lt_of_le_of_lt ha₁ (Kernel.oblig_lt hoa hao))
      (lt_of_le_of_lt hb₁ (Kernel.oblig_lt hob hbo))
    refine ⟨hw, ?_, fun e => by cases e⟩
    simp only [Kernel.Extent.eval]
    omega
  next =>
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨A, hA, B', hB', oa, hoa, h⟩ := h
    split at h
    · rename_i hc
      cases h
      have hAo : A.Ok args := fun o ho => hB o (by simp [ho])
      have hBo : B'.Ok args := fun o ho => hB o (by simp [ho])
      have hao : ∀ o ∈ oa, o.1.eval args < 2 ^ o.2 := fun o ho => hB o (by simp [ho])
      obtain ⟨x, y, hxe, hye, hl⟩ := SNode.eval_bin_ok he
      intro w' r hu
      subst hu
      obtain ⟨a', b', rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hl)
      obtain ⟨-, ha₁, -⟩ := hrec hq hA hAo hxe _ a' rfl
      obtain ⟨-, -, hb₂⟩ := hrec hq hB' hBo hye _ b' rfl
      obtain ⟨hw, hr⟩ := Kernel.intBits_ashr_zero hi
        (lt_of_le_of_lt ha₁ (Kernel.oblig_lt hoa hao))
        (by simp only [hb₂ hc.1, hc.2, Kernel.Extent.eval])
      refine ⟨hw, ?_, fun _ => ?_⟩ <;> simp only [Kernel.Extent.eval] <;> omega
    · cases h
  next =>
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨B', hB', h⟩ := h
    split at h
    · rename_i hc
      cases h
      obtain ⟨x, y, hxe, hye, hl⟩ := SNode.eval_bin_ok he
      intro w' r hu
      subst hu
      obtain ⟨a', b', rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hl)
      obtain ⟨hw, hr, hb0⟩ := Kernel.intBits_urem hi
      obtain ⟨-, -, hb₂⟩ := hrec hq hB' hB hye _ b' rfl
      have hbe := hb₂ hc.1
      refine ⟨hw, ?_, fun he' => by cases he'⟩
      show r.toNat ≤ (Kernel.Extent.sub B'.hi (.const 1)).norm.eval args
      rw [Kernel.Extent.eval_norm]
      simp only [Kernel.Extent.eval]
      rw [hr, ← hbe]
      have := Nat.mod_lt a'.toNat (Nat.pos_of_ne_zero hb0)
      omega
    · cases h
  next => exact Kernel.remBnd_holds hx hrec hq h hB he
  next =>
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨A, hA, h⟩ := h
    obtain ⟨x, hxe, hl⟩ := SNode.eval_cast_ok he
    exact Kernel.cast_holds (Or.inl rfl) h hB (fun e => by cases e)
      (fun ho => hrec hq hA ho hxe) hl
  next =>
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨A, hA, h⟩ := h
    obtain ⟨x, hxe, hl⟩ := SNode.eval_cast_ok he
    exact Kernel.cast_holds (Or.inr (Or.inl rfl)) h hB (fun e => by cases e)
      (fun ho => hrec hq hA ho hxe) hl
  next =>
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨A, hA, os, hos, h⟩ := h
    obtain ⟨x, hxe, hl⟩ := SNode.eval_cast_ok he
    exact Kernel.cast_holds (Or.inr (Or.inr rfl)) h hB (fun _ hoo => Kernel.oblig_lt hos hoo)
      (fun ho => hrec hq hA ho hxe) hl
  next =>
    simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨n, hn, h⟩ := h
    split at h
    next ctx₁ w₀ x w₁ =>
      simp only [Option.bind_eq_some_iff] at h
      obtain ⟨X, hX, A, hA, B', hB', h⟩ := h
      split at h
      · rename_i hc
        cases h
        simp only [Kernel.IdxBnd.Ok, List.forall_mem_append] at hB
        obtain ⟨⟨hXo, hAo⟩, hBo⟩ := hB
        obtain ⟨cv, xa, xb, hce, hae, hbe, hsel⟩ := SNode.eval_select_ok he
        intro w' r hu
        subst hu
        obtain ⟨n, y, rfl, hpick⟩ := Kernel.selectV_bits hsel
        obtain ⟨qs', j', hq', hctx, hnd⟩ := Kernel.nodeOf_lastWith (hxq hq) hn hce
        subst hctx
        obtain ⟨xv, zv, hxv, hzv, hcmp⟩ := SNode.eval_icmp_ok hnd
        have hz := (Except.ok.inj hzv).symm
        subst hz
        rcases Kernel.icmpV_bits hcmp with ⟨w₂, a₂, b₂, rfl, hzb, hcb⟩ | ⟨_, _, _, hzp⟩
        · cases hzb
          obtain ⟨-, -, hxx⟩ := hrec (hq'.trans hq) hX hXo hxv _ a₂ rfl
          have hxval := hxx hc.1
          have h0 : (BitVec.ofInt w₁ 0).toNat = 0 := by simp
          have hhz : ICmp.eq.holds a₂ (BitVec.ofInt w₁ 0) = decide (X.hi.eval args = 0) := by
            rw [← hxval]
            simp only [ICmp.holds]
            rw [Bool.eq_iff_iff, beq_iff_eq, decide_eq_true_iff, BitVec.toNat_eq, h0]
          rw [Kernel.ofBool_lsb hcb, hhz] at hpick
          show w' = A.width ∧ r.toNat ≤ (Kernel.Extent.ite0 X.hi A.hi B'.hi).norm.eval args ∧
            (A.exact && B'.exact = true →
              r.toNat = (Kernel.Extent.ite0 X.hi A.hi B'.hi).norm.eval args)
          rw [Kernel.Extent.eval_norm]
          simp only [Kernel.Extent.eval, Bool.and_eq_true]
          by_cases hz : X.hi.eval args = 0
          · simp only [hz, decide_true, ↓reduceIte] at hpick
            subst hpick
            obtain ⟨hw, ha₁, ha₂⟩ := hrec hq hA hAo hae _ r rfl
            simp only [hz, ↓reduceIte]
            exact ⟨hw, ha₁, fun he' => ha₂ he'.1⟩
          · simp only [hz, decide_false, Bool.false_eq_true, ↓reduceIte] at hpick
            subst hpick
            obtain ⟨hw, hb₁, hb₂⟩ := hrec hq hB' hBo hbe _ r rfl
            simp only [hz, ↓reduceIte]
            exact ⟨hw.trans hc.2.symm, hb₁, fun he' => hb₂ he'.2⟩
        · cases hzp
      · cases h
    · simp only [Option.bind_eq_some_iff] at h
      obtain ⟨A, hA, B', hB', h⟩ := h
      obtain ⟨cv, xa, xb, -, hae, hbe, hsel⟩ := SNode.eval_select_ok he
      intro w' r hu
      subst hu
      obtain ⟨n₁, y₁, -, hpick⟩ := Kernel.selectV_bits hsel
      refine Kernel.IdxBnd.join_holds h hB ?_ w' r rfl
      split at hpick
      · subst hpick
        exact Or.inl fun ho => hrec hq hA ho hae
      · subst hpick
        exact Or.inr fun ho => hrec hq hB' ho hbe
  next =>
    obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S qs
    exact Kernel.callBnd_holds h (by rw [k1]; exact hP) (k2.trans hfn) he args
  next => cases h

/-- **The rules at an operand hold**, for every program `P`, kernel `fn`, fuel, operand bound
`rec` sound at every prefix of the path (`hrec`, as `Kernel.idxNode_holds`'s), valuation of `P`
and `fn` whose registers naming an integer parameter `q` of width `w` (`Kernel.paramOf`) that
hold a word hold the argument `args[q]`, of width `w`, and path whose blocks exit without `phi`s: an
operand of the path's last block that `Kernel.idxStep` bounds by `B` satisfies `B` when `B`'s
obligations hold (`Kernel.resolve_lastWith`, `Kernel.nodeOf_lastWith`). -/
theorem Kernel.idxStep_holds {P : Program} {fn : Func} {fuel : Nat}
    {rec : List Summary → SVal → Option Kernel.IdxBnd} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hrec : ∀ {qs : List (Nat × List Cond × Summary)} {v : SVal} {B : Kernel.IdxBnd} {u : Val},
      qs <+: ps → rec (((l, ds, S) :: qs).map (·.2.2)).reverse v = some B → B.Ok args →
      v.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok u →
      B.Holds args u)
    {v : SVal} {B : Kernel.IdxBnd} {u : Val}
    (h : Kernel.idxStep P fn fuel rec (((l, ds, S) :: ps).map (·.2.2)).reverse v = some B)
    (hB : B.Ok args)
    (he : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok u) :
    B.Holds args u := by
  have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
  unfold Kernel.idxStep at h
  split at h
  · rename_i r hres
    simp only [hres] at hr
    rw [he] at hr
    simp only [Except.toOption] at hr
    simp only [Option.bind_eq_some_iff] at h
    obtain ⟨q, hq, h⟩ := h
    split at h
    · rename_i w at' nm hp
      cases h
      intro w' b hb
      subst hb
      obtain ⟨hu, hw⟩ := hreg r q w hq (by rw [hp]; rfl) w' b hr.symm
      have hwa : (Kernel.Extent.word q).eval args = b.toNat := by
        simp only [Kernel.Extent.eval, Kernel.wordArg, hu]
      exact ⟨hw, hwa.ge, fun _ => hwa.symm⟩
    · cases h
  · rename_i ctx' w i hres
    simp only [hres] at hr
    obtain ⟨qs, -, -, hv⟩ := hr
    rw [he] at hv
    have hu : u = .bits w (BitVec.ofInt w i) := Option.some.inj hv
    subst hu
    cases h
    intro w' b hb
    cases hb
    exact ⟨rfl, le_refl _, fun _ => rfl⟩
  · simp only [Option.bind_eq_some_iff] at h
    obtain ⟨⟨ctx', nd⟩, hn, h⟩ := h
    obtain ⟨qs, j, hq, hctx, hnd⟩ := Kernel.nodeOf_lastWith hx hn he
    subst hctx
    exact Kernel.idxNode_holds hx hP hfn hrec hq h hB hnd

-- `Kernel.idxStep_holds`'s 75ddda1a form, its premise on the registers asked of every value a
-- register holds, not only of a word.
example {P : Program} {fn : Func} {fuel : Nat}
    {rec : List Summary → SVal → Option Kernel.IdxBnd} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ u, V.regs r = some u → args[q]? = some u ∧ ∀ w' (b : BitVec w'), u = .bits w' b → w' = w)
    (hrec : ∀ {qs : List (Nat × List Cond × Summary)} {v : SVal} {B : Kernel.IdxBnd} {u : Val},
      qs <+: ps → rec (((l, ds, S) :: qs).map (·.2.2)).reverse v = some B → B.Ok args →
      v.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok u →
      B.Holds args u)
    {v : SVal} {B : Kernel.IdxBnd} {u : Val}
    (h : Kernel.idxStep P fn fuel rec (((l, ds, S) :: ps).map (·.2.2)).reverse v = some B)
    (hB : B.Ok args)
    (he : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok u) :
    B.Holds args u :=
  Kernel.idxStep_holds hx hP hfn
    (fun r q w hq ht w' b hr => let ⟨h1, h2⟩ := hreg r q w hq ht _ hr; ⟨h1, h2 w' b rfl⟩) hrec h
    hB he

/-- **The guard rule holds**, for every fuel, guards `gs`, operand bound `rec` sound at every
prefix of the path (`hrec`), valuation and path whose blocks exit without `phi`s, along which each
guard's condition, of the last block of a prefix, evaluates there to a word whose bit 0 is the
value the path takes it at (`hg`): an operand of a prefix's last block that `Kernel.idxGuard`
bounds by `B`, from an own bound `own` that holds of its value, satisfies `B` when `B`'s
obligations hold
(`Kernel.keyOf_lastWith`: the guard compares the operand's value; `Kernel.idxLt_lt`). -/
theorem Kernel.idxGuard_holds {fuel : Nat} {gs : List (List Summary × SVal × Bool)}
    {rec : List Summary → SVal → Option Kernel.IdxBnd} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hrec : ∀ {qs : List (Nat × List Cond × Summary)} {v : SVal} {B : Kernel.IdxBnd} {u : Val},
      qs <+: ps → rec (((l, ds, S) :: qs).map (·.2.2)).reverse v = some B → B.Ok args →
      v.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok u →
      B.Holds args u)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    {ps₂ : List (Nat × List Cond × Summary)} (h₂ : ps₂ <+: ps) {v : SVal}
    {own : Option Kernel.IdxBnd} {u : Val}
    (hown : ∀ O, own = some O → O.Ok args → O.Holds args u) {B : Kernel.IdxBnd}
    (h : Kernel.idxGuard fuel gs rec (((l, ds, S) :: ps₂).map (·.2.2)).reverse v own = some B)
    (hB : B.Ok args)
    (he : v.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u) :
    B.Holds args u := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  unfold Kernel.idxGuard at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨k, hk, h⟩ := h
  obtain ⟨g, hgm, hgs⟩ := List.exists_of_findSome?_eq_some h
  obtain ⟨ps₁, hps₁, hg1, wc, cc, hgc, hlsb⟩ := hg g hgm
  split at hgs
  · rename_i ctx₁ p w₀ x b hnd
    split at hgs
    · rename_i hkx
      rw [hg1] at hnd
      obtain ⟨qs₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith (hxq hps₁) hnd hgc
      subst hc₁
      obtain ⟨xv, bv, hxv, hbv, hcmp⟩ := SNode.eval_icmp_ok hv₁
      have hkey := Kernel.keyOf_lastWith (V := V) hx (hq₁.trans hps₁) h₂ hkx hk
      rw [hxv, he] at hkey
      have hxu : xv = u := Option.some.inj hkey
      subst hxu
      intro w' r hu
      subst hu
      rcases Kernel.icmpV_bits hcmp with ⟨w₁, a₁, b₁, hxa, rfl, hcb⟩ | ⟨_, _, hp, _⟩
      · cases hxa
        have hpol : g.2.2 = _ := hlsb.symm.trans (Kernel.ofBool_lsb hcb)
        split at hgs
        · rename_i hlt
          simp only [Option.map_eq_some_iff] at hgs
          obtain ⟨Bb, hBb, rfl⟩ := hgs
          have hBo : Bb.Ok args := fun o ho => hB o (List.mem_append_right _ ho)
          obtain ⟨hwb, hb₁, -⟩ := hrec (hq₁.trans hps₁) hBb hBo hbv _ b₁ rfl
          have hab := Kernel.idxLt_lt hlt hpol.symm (fun e => by cases e)
          refine ⟨hwb, ?_, fun e => by cases e⟩
          show r.toNat ≤ (Kernel.Extent.sub Bb.hi (.const 1)).norm.eval args
          rw [Kernel.Extent.eval_norm]
          simp only [Kernel.Extent.eval]
          omega
        · rename_i hlt
          simp only [Option.bind_eq_some_iff] at hgs
          obtain ⟨O, hO, Bb, hBb, os, hos, hgs⟩ := hgs
          cases hgs
          simp only [Kernel.IdxBnd.Ok, Kernel.IdxBnd.pred, List.forall_mem_append] at hB
          obtain ⟨⟨hOo, hoo⟩, hBo⟩ := hB
          obtain ⟨-, ho₁, -⟩ := hown O hO hOo _ r rfl
          obtain ⟨hwb, hb₁, -⟩ := hrec (hq₁.trans hps₁) hBb hBo hbv _ b₁ rfl
          have hsign := Kernel.oblig_lt hos hoo
          have hab := Kernel.idxLt_lt hlt hpol.symm
            (fun _ => Kernel.two_mul_lt (lt_of_le_of_lt ho₁ (by rw [hwb]; exact hsign)))
          refine ⟨hwb, ?_, fun e => by cases e⟩
          show r.toNat ≤ (Kernel.Extent.sub Bb.hi (.const 1)).norm.eval args
          rw [Kernel.Extent.eval_norm]
          simp only [Kernel.Extent.eval]
          omega
        · cases hgs
      · cases hp
    · cases hgs
  · cases hgs

-- `Kernel.idxGuard_holds`'s 75ddda1a form, each guard's value the boolean itself, not a word
-- whose bit 0 it is.
example {fuel : Nat} {gs : List (List Summary × SVal × Bool)}
    {rec : List Summary → SVal → Option Kernel.IdxBnd} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hrec : ∀ {qs : List (Nat × List Cond × Summary)} {v : SVal} {B : Kernel.IdxBnd} {u : Val},
      qs <+: ps → rec (((l, ds, S) :: qs).map (·.2.2)).reverse v = some B → B.Ok args →
      v.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok u →
      B.Holds args u)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (Val.ofBool g.2.2))
    {ps₂ : List (Nat × List Cond × Summary)} (h₂ : ps₂ <+: ps) {v : SVal}
    {own : Option Kernel.IdxBnd} {u : Val}
    (hown : ∀ O, own = some O → O.Ok args → O.Holds args u) {B : Kernel.IdxBnd}
    (h : Kernel.idxGuard fuel gs rec (((l, ds, S) :: ps₂).map (·.2.2)).reverse v own = some B)
    (hB : B.Ok args)
    (he : v.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u) :
    B.Holds args u :=
  Kernel.idxGuard_holds hx hrec
    (fun g hgm => let ⟨ps₁, h1, h2, h3⟩ := hg g hgm
      ⟨ps₁, h1, h2, ⟨1, _, h3, Kernel.ofBool_lsb rfl⟩⟩) h₂ hown h hB he

/-- **The bound on an operand along a path holds** (the theorem of `Kernel.idxUb`), for every
program `P`, kernel `fn`, fuel, guards `gs`, depth `d`, valuation `V` of `P` and `fn`, arguments
`args` and path `(l, ds, S) :: ps` whose blocks exit without `phi`s, when `V`'s registers naming
an integer parameter `q` of width `w` (`Kernel.paramOf`) that hold a word hold `args[q]`, of width
`w` (`hreg`), and each guard is a condition of the last block of a prefix of the path that evaluates
there to a word whose bit 0 is the value the path takes it at (`hg`): an operand `v` of the last
block of a prefix
`(l, ds, S) :: ps₂` that `Kernel.idxUb` bounds by `B` and that has value `u` at that block's entry
valuation and node values (`Valuation.lastWith false`, `vals`) satisfies `B` at `args` when `B`'s
obligations hold there (`Kernel.IdxBnd.Ok`): when `u` is a word, it has `B`'s width and an
unsigned value at most `B`'s term at `args` (`Kernel.IdxBnd.Holds`). By induction on the depth
(`Kernel.idxGuard_holds`, `Kernel.idxStep_holds`). On every valuation, not only along a run. -/
theorem Kernel.idxUb_holds {P : Program} {fn : Func} {fuel : Nat}
    {gs : List (List Summary × SVal × Bool)} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (d : Nat) :
    ∀ {ps₂ : List (Nat × List Cond × Summary)} {v : SVal} {B : Kernel.IdxBnd} {u : Val},
      ps₂ <+: ps →
      Kernel.idxUb P fn fuel gs d (((l, ds, S) :: ps₂).map (·.2.2)).reverse v = some B →
      B.Ok args →
      v.eval (V.lastWith false l S ps₂).1
        (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
      B.Holds args u := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  induction d with
  | zero => intro ps₂ v B u _ h; cases h
  | succ d ih =>
    intro ps₂ v B u h₂ h hB he
    have hown : ∀ O, Kernel.idxStep P fn fuel (Kernel.idxUb P fn fuel gs d)
        (((l, ds, S) :: ps₂).map (·.2.2)).reverse v = some O → O.Ok args → O.Holds args u :=
      fun O hO hOo => Kernel.idxStep_holds (hxq h₂) hP hfn hreg (fun hq => ih (hq.trans h₂))
        hO hOo he
    simp only [Kernel.idxUb] at h
    rcases Option.or_eq_some_iff.1 h with hgd | ⟨-, hst⟩
    · exact Kernel.idxGuard_holds hx (fun hq => ih hq) hg h₂ hown hgd hB he
    · exact hown B hst hB

-- `Kernel.idxUb_holds`'s 75ddda1a form, its premise on the registers asked of every value a
-- register holds, not only of a word, and each guard's value the boolean itself, not a word whose
-- bit 0 it is.
example {P : Program} {fn : Func} {fuel : Nat}
    {gs : List (List Summary × SVal × Bool)} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ u, V.regs r = some u → args[q]? = some u ∧ ∀ w' (b : BitVec w'), u = .bits w' b → w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (Val.ofBool g.2.2))
    (d : Nat) :
    ∀ {ps₂ : List (Nat × List Cond × Summary)} {v : SVal} {B : Kernel.IdxBnd} {u : Val},
      ps₂ <+: ps →
      Kernel.idxUb P fn fuel gs d (((l, ds, S) :: ps₂).map (·.2.2)).reverse v = some B →
      B.Ok args →
      v.eval (V.lastWith false l S ps₂).1
        (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
      B.Holds args u :=
  Kernel.idxUb_holds hx hP hfn
    (fun r q w hq ht w' b hr => let ⟨h1, h2⟩ := hreg r q w hq ht _ hr; ⟨h1, h2 w' b rfl⟩)
    (fun g hgm => let ⟨ps₁, h1, h2, h3⟩ := hg g hgm
      ⟨ps₁, h1, h2, ⟨1, _, h3, Kernel.ofBool_lsb rfl⟩⟩) d

end MojoProof.Sym
