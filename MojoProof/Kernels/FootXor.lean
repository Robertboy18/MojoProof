import MojoProof.Kernels.FootIdxEval
import MojoProof.Kernels.FootRun

/-!
# An index that is the global index xor a parameter, and a guard that is a conjunction

The evaluation lemmas of the readers of two operand forms of a compare-and-swap step
(bitonic_global_step of max/kernels/src/nn/argsort.mojo): the partner index `i ^ s` of the global
index `i` and a word parameter `s` (`xor i64`), and a guard `select c, a, false` (`a` and `c`),
along a path whose blocks exit without `phi`s, at the entry valuation of the path's last block,
at every launch of a footprint's launch test (as in MojoProof/Kernels/FootEval.lean and
MojoProof/Kernels/FootIdxEval.lean, whose `select` and `icmp` lemmas they use). The readers
(`Kernel.xorIdx`, `Kernel.andParts`, `Kernel.idxGt`, `Kernel.xorAbove`, `Kernel.guardParts` and
`Kernel.xorCnt`) are in MojoProof/Kernels/Foot.lean, before `Kernel.accOf`.

* `Sym.Kernel.xorIdx` and `Sym.Kernel.xorIdx_eval`: an operand that `xorIdx` reads as the
  `xor i64` of the global index (`Kernel.isGidx`) and a word parameter `q` of width at most 64
  (`Kernel.countParam`: `q` itself at 64 bits, or its `sext` or `zext` to 64 bits) has, when it has
  a value and `q`'s registers hold a word `cv` below its sign bit, the word of the thread's cell
  xor `cv` (`Kernel.cellOf fn L n ^^^ cv.toNat`), which is below `2 ^ 63`.
* `Sym.Kernel.xorGuard_lt`: a guard that `Kernel.guardCount` reads as a comparison of such an
  operand with a count, taken at the value it reads, bounds the cell xor `cv` by the count
  (`Kernel.guardCount_val_lt`).
* `Sym.Kernel.xor_apart`: for every numbers `a ≠ b` and `s` with `a < a ^^^ s` and
  `b < b ^^^ s`, neither of `a` and `a ^^^ s` is either of `b` and `b ^^^ s`: under the step's
  guard `i < i ^ s`, two threads' pairs of cells share none.
* `Sym.Kernel.andParts` and `Sym.Kernel.andParts_eval`: a guard `select c, a, false` taken true
  (`.int 1 0` its false arm) splits into `a` taken true and, when `c` is an `icmp`, `c` taken true;
  a guard `select c, true, b` taken false (`.int 1 1` its true arm) into `b` taken false and,
  when `c` is an `icmp`, `c` taken false; each part has the guard's value at the entry valuation
  of the last block of a prefix of the path, in the context `Kernel.nodeOf` gives the `select`.
  `Sym.Kernel.andParts_bits`: the same at a guard that evaluates to a word whose bit 0 is its
  value (the form of a path's guards, `Kernel.guardsTo_hg`), each part a word whose bit 0 is the
  guard's value.
* `Sym.Kernel.idxGt`, `Sym.Kernel.idxGt_lt`, `Sym.Kernel.xorAbove` and
  `Sym.Kernel.xorAbove_lt`: a guard `i < i ^ s` (`icmp slt`, `ult` and their negations with the
  global index first, `sgt`, `ugt` and theirs with the xor first) taken at the value it reads, a
  word whose bit 0 is that value, puts the thread's cell below the cell xor the parameter.
* `Sym.Kernel.guardParts`, `Sym.Kernel.xorCnt` and `Sym.Kernel.xorCnt_some` (in
  MojoProof/Kernels/FootRun.lean): an access's index at the partner `i ^ q`, under a guard or
  conjunct `i < i ^ q` and one that bounds the index by a count (`Kernel.guardBound`), read as
  the partner `q`, the count and its scalar, with the premises of the lemmas above at the access.
* `Sym.Kernel.guardParts_above`, `Sym.Kernel.xorCnt_above` and `Sym.Kernel.xorCnt_lt`: under a
  path's guards in the form `Kernel.guardsTo_hg` gives them, a guard or conjunct that
  `Kernel.xorAbove` reads puts the thread's cell below its partner, so at such an access the cell
  is below its partner and, when the count is a scalar's word, the partner is below the scalar's
  value (`Kernel.guardCount_true`, `Kernel.findSome?_guardBound`, MojoProof/Kernels/FootRun.lean).
* `Sym.Kernel.xorCnt_eval`: the two with `Kernel.xorIdx_eval`: at an access `Kernel.xorCnt`
  reads with a scalar count, each value of the index is the word of the thread's partner cell,
  above its cell and below the count.
* `Sym.Kernel.xorIdx_ty`, `Sym.Kernel.xorAbove_ty` and `Sym.Kernel.xorCnt_cell`: the widths
  `xorIdx` and `xorAbove` read are the parameter's, so at a footprint's scalars
  (`Kernel.Foot.Pre`'s field `scalars`) an access at a partner cell is at the thread's cell xor
  the partner's argument (`Kernel.wordArg`), above the cell and below the count's value.
* `Sym.Kernel.xorQ_cell`: under the guards' partner (`Kernel.xorQ`, the partner `Kernel.accOf`
  gives an access at the thread's own cell) the thread's cell is below the cell xor the partner's
  argument.

These are statements about every program, kernel, path, launch of a footprint's launch test and
valuation. `Kernel.accOf` (MojoProof/Kernels/Foot.lean) reads a load or store at `i ^ s` by
`Kernel.xorCnt` when no guard bounds its index itself: the buffer's partner is `s`'s parameter,
its extent the count's, and `Kernel.footOf` asks the partner to be a scalar's parameter
(`Kernel.footOf_xor_scalar`). An access at the thread's own cell under a guard `i < i ^ s` has
the partner `s` too (`Kernel.xorQ`), so the accesses of one buffer at the cell and at the partner
join (`Kernel.addBuf`). The race route (MojoProof/Kernels/FootInv.lean) takes, at a buffer with a
partner, the thread's cell and its partner, the cell below the partner (`Kernel.pairIx`,
`Kernel.Foot.Excl.of_pair`, `Kernel.xor_apart`): two threads' pairs share no cell; at a buffer
with none, the cell alone (`Kernel.pairIx_none`).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The xor index's value**, for every program `P`, kernel `fn`, list of paths, footprint `F`
that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, thread number `n` below the
launch's thread count, fuel, valuation `V` of `P`, `fn` and thread `n`'s environment, and path
`(l, ds, S) :: ps` whose blocks exit without `phi`s: for an operand `v` of its last block that
`Kernel.xorIdx` reads as the global index xor the word parameter `q` of width `w`, if in `V` the
registers naming `q` (`Kernel.paramOf`) hold a word `cv` of `w` bits below `2 ^ (w - 1)` and `v`
has value `u` at the entry valuation and node values of the last block, `u` is the 64-bit word of
the thread's cell (`Kernel.cellOf`) xor `cv`'s value, which is below `2 ^ 63`: the cell is below
`2 ^ 42` (`Kernel.Foot.cell_word`) and `cv` below `2 ^ 63` (`Kernel.isGidx_eval`,
`Kernel.countParam_eq`, `Nat.xor_lt_two_pow`). -/
theorem Kernel.xorIdx_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal} {q w : Nat}
    (h : Kernel.xorIdx P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (q, w))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) {u : Val}
    (hu : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok u) :
    Kernel.cellOf fn L n ^^^ cv.toNat < 2 ^ 63 ∧
      u = .bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n ^^^ cv.toNat)) := by
  unfold Kernel.xorIdx at h
  split at h
  next c₁ fl a b h1 =>
    split_ifs at h with ha
    obtain ⟨hcp, hw64⟩ := Option.filter_eq_some_iff.1 h
    simp only [decide_eq_true_eq] at hw64
    obtain ⟨qs, j, hq, hc₁, hv⟩ := Kernel.nodeOf_lastWith hx h1 hu
    obtain ⟨x, y, hax, hby, hxy⟩ := SNode.eval_bin_ok hv
    subst hc₁
    have ex := Kernel.isGidx_eval hF hL hn (Kernel.noPhi_prefix hx hq) ha hP hfn hE hax
    have ey := Kernel.countParam_eq (Kernel.noPhi_prefix hx hq) hcp hr hb hby
    subst ex ey
    have h42 := (Kernel.Foot.cell_word hF hL hn).2.2.1
    have hcv : cv.toNat < 2 ^ 63 :=
      lt_of_lt_of_le hb (Nat.pow_le_pow_right (by omega) (by omega))
    have hlt : Kernel.cellOf fn L n ^^^ cv.toNat < 2 ^ 63 :=
      Nat.xor_lt_two_pow (by omega) hcv
    refine ⟨hlt, ?_⟩
    simp only [lanes2, intBin, and_self, dite_true, BitVec.cast_eq, intBits] at hxy
    simp only [pure, Except.pure, Except.ok.injEq, Bool.false_eq_true, ↓reduceIte] at hxy
    rw [← hxy]
    congr 1
    apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_xor, BitVec.toNat_ofNat, BitVec.toNat_ofNat, BitVec.toNat_setWidth,
      Nat.mod_eq_of_lt (by omega : Kernel.cellOf fn L n < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega : cv.toNat < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
  next => cases h

/-- **A guard bounds the xor index by its count**, for every program, kernel, list of paths,
footprint, launch, thread, fuel, valuation and path as in `Kernel.xorIdx_eval`: for an operand
`y` of the last block of a prefix `(l, ds, S) :: ps₂` that `Kernel.xorIdx` reads as the global
index xor the word parameter `q'` of width `w'`, of key `k` (`Kernel.keyOf`), and a condition `c`
of the last block of a prefix `(l, ds, S) :: ps₁` taken at the value `pol` that
`Kernel.guardCount` reads as a comparison saying an operand of key `k` is below the word parameter
`q` of width `w`: if `c` is `pol` there, and in `V` the registers naming `q'` and `q` hold words
`cs` and `cv` below their sign bits, then the thread's cell xor `cs` is below `cv`
(`Kernel.guardCount_val_lt`). -/
theorem Kernel.xorGuard_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {y : SVal} {q' w' : Nat}
    (hy : Kernel.xorIdx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some (q', w'))
    {cs : BitVec w'} (hr' : ∀ r, Kernel.paramOf fn r = some q' → V.regs r = some (.bits w' cs))
    (hb' : cs.toNat < 2 ^ (w' - 1)) {k : Nat ⊕ (Nat × SVal)}
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) : Kernel.cellOf fn L n ^^^ cs.toNat < cv.toNat :=
  Kernel.guardCount_val_lt hx h₁ h₂ hky
    (fun _ hu =>
      have e := Kernel.xorIdx_eval hF hL hn (Kernel.noPhi_prefix hx h₂) hy hP hfn hE hr' hb' hu
      ⟨64, e.1, e.2⟩)
    hg hc hr hb

/-- **Partners above their cells are apart**: for every numbers `a`, `b` and `s` with `a ≠ b`,
`a < a ^^^ s` and `b < b ^^^ s`, neither of `a` and its partner `a ^^^ s` is either of `b` and
`b ^^^ s` (`x ^^^ s ^^^ s = x`). -/
theorem Kernel.xor_apart {a b s : Nat} (hab : a ≠ b) (ha : a < a ^^^ s) (hb : b < b ^^^ s) :
    a ≠ b ^^^ s ∧ a ^^^ s ≠ b ∧ a ^^^ s ≠ b ^^^ s := by
  have e : ∀ x, x ^^^ s ^^^ s = x := fun x => by rw [Nat.xor_assoc, Nat.xor_self, Nat.xor_zero]
  refine ⟨fun h => ?_, fun h => ?_, fun h => hab (by rw [← e a, h, e b])⟩
  · have h' : a ^^^ s = b := by rw [h, e b]
    omega
  · have h' : b ^^^ s = a := by rw [← h, e a]
    omega

/-- **A one-bit `and` true or `or` false fixes its operands**: for every flags `fl` and words
`a`, `b` of one bit, `intBits op fl a b` a word whose bit 0 is `pol`, with `op` the `and` at
`pol` true and the `or` at `pol` false, has `a` and `b` both the bit `pol`. -/
theorem Kernel.bit1_andOr {op : BinOp} {fl : IntFlags} {a b : BitVec 1} {pol : Bool}
    (hop : (if pol then op == .and else op == .or) = true) {w' : Nat} {r : BitVec w'}
    (h : intBits op fl a b = .ok (.bits w' r)) (hl : r.getLsbD 0 = pol) :
    a = (if pol then 1 else 0) ∧ b = (if pol then 1 else 0) := by
  cases pol <;> simp only [Bool.false_eq_true, ↓reduceIte, beq_iff_eq] at hop <;> subst hop <;>
    simp only [intBits, pure, Except.pure] at h
  · split at h
    · cases h
    · cases h
      rename_i hb; clear hb; revert hl; revert a b; decide
  · cases h
    revert hl; revert a b; decide

/-- **A guard's conjuncts hold**, for every valuation `V`, fuel and path `(l, ds, S) :: ps` whose
blocks exit without `phi`s: for a condition `v` of its last block that is `pol`
(`Val.ofBool pol`) at the entry valuation and node values of that block, every part `g` that
`Kernel.andParts` gives of `v` taken at `pol` is taken at `pol` in the context of the last block
of a prefix `(l, ds, S) :: qs`, and is `pol` there. A one-bit `and` or `or` is `intBits` on two one-bit words
(`Kernel.lanes2_bits`, `Kernel.intBin_bits`), each the bit `pol` (`Kernel.bit1_andOr`). The `select` is a word, so its condition is a
word and picks the arm its bit 0 says (`Kernel.selectV_bits`); at `pol` true the false arm is
false, so the bit is set and the true arm is true; at `pol` false the true arm is true, so the bit
is clear and the false arm is false; an `icmp` condition of integers is a boolean
(`Kernel.icmpV_bits`), its bit 0 (`Kernel.ofBool_lsb`). -/
theorem Kernel.andParts_eval {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal} {pol : Bool}
    (hv : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (Val.ofBool pol))
    {g : List Summary × SVal × Bool}
    (hg : g ∈ Kernel.andParts fuel ((((l, ds, S) :: ps).map (·.2.2)).reverse, v, pol)) :
    ∃ qs, qs <+: ps ∧ g.1 = (((l, ds, S) :: qs).map (·.2.2)).reverse ∧ g.2.2 = pol ∧
      g.2.1.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
          .ok (Val.ofBool pol) := by
  unfold Kernel.andParts at hg
  dsimp only at hg
  split at hg
  next ctx₁ t c a b h1 =>
    by_cases hab : (if pol then b == .int 1 0 else a == .int 1 1) = true
    swap
    · simp [hab] at hg
    simp only [hab, ↓reduceIte] at hg
    obtain ⟨qs, j, hq, hc₁, hev⟩ := Kernel.nodeOf_lastWith hx h1 hv
    obtain ⟨xc, ya, zb, hcx, hay, hbz, hsel⟩ := SNode.eval_select_ok hev
    subst hc₁
    obtain ⟨m, y, rfl, hpick⟩ := Kernel.selectV_bits (w := 1) (r := if pol then 1 else 0) hsel
    have hy : y.getLsbD 0 = pol := by
      cases pol
      · simp only [Bool.false_eq_true, ↓reduceIte, beq_iff_eq] at hab
        subst hab
        simp only [SVal.eval, pure, Except.pure, Except.ok.injEq] at hay
        subst hay
        cases hl : y.getLsbD 0
        · rfl
        · simp only [hl, ↓reduceIte, Bool.false_eq_true] at hpick
          cases hpick
      · simp only [↓reduceIte, beq_iff_eq] at hab
        subst hab
        simp only [SVal.eval, pure, Except.pure, Except.ok.injEq] at hbz
        subst hbz
        cases hl : y.getLsbD 0
        · simp only [hl, ↓reduceIte, Bool.false_eq_true] at hpick
          cases hpick
        · rfl
    rw [hy] at hpick
    rcases List.mem_append.1 hg with hg | hg
    · split at hg
      next c' p' w' a' b' h2 =>
        rw [List.mem_singleton] at hg
        subst hg
        refine ⟨qs, hq, rfl, rfl, ?_⟩
        obtain ⟨qs', j', -, -, hev'⟩ := Kernel.nodeOf_lastWith (Kernel.noPhi_prefix hx hq) h2 hcx
        obtain ⟨x₁, y₁, -, -, hcmp⟩ := SNode.eval_icmp_ok hev'
        rw [hcx]
        rcases Kernel.icmpV_bits hcmp with ⟨_, _, _, -, -, hcb⟩ | ⟨_, _, rfl, rfl⟩
        · rw [hcb, ← Kernel.ofBool_lsb hcb, hy]
        · simp [icmpV, lanes2, strict2, Ty.elt] at hcmp
      next => simp at hg
    · rw [List.mem_singleton] at hg
      subst hg
      refine ⟨qs, hq, rfl, rfl, ?_⟩
      cases pol
      · simp only [Bool.false_eq_true, ↓reduceIte] at hpick ⊢
        rw [hbz, hpick]; rfl
      · simp only [↓reduceIte] at hpick ⊢
        rw [hay, hpick]; rfl
  next ctx₁ op fl c d h1 =>
    by_cases hop : (if pol then op == .and else op == .or) = true
    swap
    · simp [hop] at hg
    simp only [hop, ↓reduceIte] at hg
    obtain ⟨qs, j, hq, hc₁, hev⟩ := Kernel.nodeOf_lastWith hx h1 hv
    obtain ⟨x, y, hcx, hdy, hb⟩ := SNode.eval_bin_ok hev
    subst hc₁
    obtain ⟨a, b, rfl, rfl, hab⟩ :=
      Kernel.intBin_bits (Kernel.lanes2_bits (w := 1) (r := if pol then 1 else 0) hb)
    obtain ⟨ha, hb'⟩ := Kernel.bit1_andOr hop hab (by cases pol <;> decide)
    subst ha hb'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hg
    rcases hg with rfl | rfl
    · exact ⟨qs, hq, rfl, rfl, by rw [hcx]; cases pol <;> rfl⟩
    · exact ⟨qs, hq, rfl, rfl, by rw [hdy]; cases pol <;> rfl⟩
  next => simp at hg

/-- **A guard's conjuncts hold, at a guard that is a word**, for every valuation `V`, fuel and
path `(l, ds, S) :: ps` whose blocks exit without `phi`s: for a condition `v` of its last block
that evaluates at the entry valuation and node values of that block to a word `b₀` whose bit 0
is `pol` (the form `Kernel.guardsTo_hg` gives a path's guards in), every part `g` that
`Kernel.andParts` gives of `v` taken at `pol` is taken at `pol` in the context of the last block
of a prefix `(l, ds, S) :: qs` of the path, and evaluates there to a word whose bit 0 is `pol`.
At `pol` true the `select`'s false arm is the `i1` 0, so the condition's bit 0 is set
(`Kernel.selectV_bits`) and the `select` is its true arm; at `pol` false its true arm is the `i1`
1, so the bit is clear and the `select` is its false arm. -/
theorem Kernel.andParts_bits {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal} {pol : Bool}
    {w₀ : Nat} {b₀ : BitVec w₀}
    (hv : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (.bits w₀ b₀)) (hl : b₀.getLsbD 0 = pol)
    {g : List Summary × SVal × Bool}
    (hg : g ∈ Kernel.andParts fuel ((((l, ds, S) :: ps).map (·.2.2)).reverse, v, pol)) :
    ∃ qs, qs <+: ps ∧ g.1 = (((l, ds, S) :: qs).map (·.2.2)).reverse ∧ g.2.2 = pol ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = pol := by
  unfold Kernel.andParts at hg
  dsimp only at hg
  split at hg
  next ctx₁ t c a b h1 =>
    by_cases hab : (if pol then b == .int 1 0 else a == .int 1 1) = true
    swap
    · simp [hab] at hg
    simp only [hab, ↓reduceIte] at hg
    obtain ⟨qs, j, hq, hc₁, hev⟩ := Kernel.nodeOf_lastWith hx h1 hv
    obtain ⟨xc, ya, zb, hcx, hay, hbz, hsel⟩ := SNode.eval_select_ok hev
    subst hc₁
    obtain ⟨m, y, rfl, hpick⟩ := Kernel.selectV_bits hsel
    have hy : y.getLsbD 0 = pol := by
      cases pol
      · simp only [Bool.false_eq_true, ↓reduceIte, beq_iff_eq] at hab
        subst hab
        simp only [SVal.eval, pure, Except.pure, Except.ok.injEq] at hay
        subst hay
        cases hl' : y.getLsbD 0
        · rfl
        · simp only [hl', ↓reduceIte] at hpick
          cases hpick
          exact absurd hl (by decide)
      · simp only [↓reduceIte, beq_iff_eq] at hab
        subst hab
        simp only [SVal.eval, pure, Except.pure, Except.ok.injEq] at hbz
        subst hbz
        cases hl' : y.getLsbD 0
        · simp only [hl', Bool.false_eq_true, ↓reduceIte] at hpick
          cases hpick
          exact absurd hl (by decide)
        · rfl
    rcases List.mem_append.1 hg with hg | hg
    · split at hg
      · rw [List.mem_singleton] at hg
        subst hg
        exact ⟨qs, hq, rfl, rfl, m, y, hcx, hy⟩
      · simp at hg
    · rw [List.mem_singleton] at hg
      subst hg
      refine ⟨qs, hq, rfl, rfl, w₀, b₀, ?_, hl⟩
      rw [hy] at hpick
      cases pol
      · simp only [Bool.false_eq_true, ↓reduceIte] at hpick ⊢
        rw [hbz, hpick]
      · simp only [↓reduceIte] at hpick ⊢
        rw [hay, hpick]
  next ctx₁ op fl c d h1 =>
    by_cases hop : (if pol then op == .and else op == .or) = true
    swap
    · simp [hop] at hg
    simp only [hop, ↓reduceIte] at hg
    obtain ⟨qs, j, hq, hc₁, hev⟩ := Kernel.nodeOf_lastWith hx h1 hv
    obtain ⟨x, y, hcx, hdy, hb⟩ := SNode.eval_bin_ok hev
    subst hc₁
    obtain ⟨a, b, rfl, rfl, hab⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hb)
    obtain ⟨ha, hb'⟩ := Kernel.bit1_andOr hop hab hl
    subst ha hb'
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hg
    rcases hg with rfl | rfl
    · exact ⟨qs, hq, rfl, rfl, 1, _, hcx, by cases pol <;> rfl⟩
    · exact ⟨qs, hq, rfl, rfl, 1, _, hdy, by cases pol <;> rfl⟩
  next => simp at hg

/-- **A comparison read as above orders its words' values**: for every predicate `p`, value
`pol` and reading `s` that `Kernel.idxGt` gives, and words `a` and `b` of `w` bits with
`icmp p a b` being `pol`, `b`'s value is below `a`'s, when (for a signed reading) `b` is below the
sign bit (`2 * b.toNat < 2 ^ w`): `Kernel.idxLt_lt` at the predicate that compares `b` with `a`
(`icmp ugt a b` is `icmp ult b a`, `ule` is `uge` the other way round, and so for `sgt` and
`sle`). -/
theorem Kernel.idxGt_lt {p : ICmp} {pol s : Bool} {w : Nat} {a b : BitVec w}
    (h : Kernel.idxGt p pol = some s) (hp : p.holds a b = pol)
    (hs : s = true → 2 * b.toNat < 2 ^ w) : b.toNat < a.toNat := by
  cases p <;> cases pol <;> cases h
  all_goals first
    | exact Kernel.idxLt_lt (p := .ult) rfl hp hs
    | exact Kernel.idxLt_lt (p := .uge) rfl hp hs
    | exact Kernel.idxLt_lt (p := .slt) rfl hp hs
    | exact Kernel.idxLt_lt (p := .sge) rfl hp hs

/-- **The partner-above guard holds as above**, for every program `P`, kernel `fn`, list of
paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, thread
number `n` below the launch's thread count, fuel, valuation `V` of `P`, `fn` and thread `n`'s
environment, and path `(l, ds, S) :: ps` whose blocks exit without `phi`s: for a condition `c` of
its last block taken at the value `pol` that `Kernel.xorAbove` reads as the global index below its
xor with the word parameter `q` of width `w`, if `c` evaluates at the entry valuation and node
values of the last block to a word whose bit 0 is `pol` (the form `Kernel.guardsTo_hg` gives a
path's guards in) and in `V` the registers naming `q` (`Kernel.paramOf`) hold a word `cs` of `w`
bits below `2 ^ (w - 1)`, then the thread's cell (`Kernel.cellOf`) is below the cell xor `cs`.
The two operands are the words of the cell and of the cell xor `cs` (`Kernel.isGidx_eval`,
`Kernel.xorIdx_eval`), both below `2 ^ 63`, so the comparison read signed or unsigned orders their
values (`Kernel.idxLt_lt`, `Kernel.idxGt_lt`). -/
theorem Kernel.xorAbove_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {c : SVal} {pol : Bool} {q w : Nat}
    (h : Kernel.xorAbove P fn fuel ((((l, ds, S) :: ps).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    {w₀ : Nat} {b₀ : BitVec w₀}
    (hc : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (.bits w₀ b₀)) (hl : b₀.getLsbD 0 = pol)
    {cs : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cs))
    (hb : cs.toNat < 2 ^ (w - 1)) :
    Kernel.cellOf fn L n < Kernel.cellOf fn L n ^^^ cs.toNat := by
  unfold Kernel.xorAbove at h
  dsimp only at h
  split at h
  next ctx₁ p x y hnd =>
    obtain ⟨qs, j, hq, hc₁, hv⟩ := Kernel.nodeOf_lastWith hx hnd hc
    obtain ⟨xv, yv, hxv, hyv, hcmp⟩ := SNode.eval_icmp_ok hv
    subst hc₁
    have hxq := Kernel.noPhi_prefix hx hq
    have h42 := (Kernel.Foot.cell_word hF hL hn).2.2.1
    have e : ∀ {a : Nat}, a < 2 ^ 63 → (BitVec.ofNat 64 a).toNat = a := fun ha => by
      rw [BitVec.toNat_ofNat]
      exact Nat.mod_eq_of_lt (by omega)
    have ec := e (show Kernel.cellOf fn L n < 2 ^ 63 by omega)
    split_ifs at h with h1 h2
    · rw [Bool.and_eq_true] at h1
      obtain ⟨s, hs⟩ := Option.isSome_iff_exists.1 h1.1
      have ex := Kernel.isGidx_eval hF hL hn hxq h1.2 hP hfn hE hxv
      obtain ⟨h63, ey⟩ := Kernel.xorIdx_eval hF hL hn hxq h hP hfn hE hr hb hyv
      rcases Kernel.icmpV_bits hcmp with ⟨w', A, B, hA, hB, hab⟩ | ⟨u, u', hu, -⟩
      · rw [ex] at hA
        rw [ey] at hB
        cases hA
        cases hB
        have hlt := Kernel.idxLt_lt hs ((Kernel.ofBool_lsb hab).symm.trans hl)
          (fun _ => by rw [ec]; omega)
        rwa [ec, e h63] at hlt
      · rw [ex] at hu
        cases hu
    · rw [Bool.and_eq_true] at h2
      obtain ⟨s, hs⟩ := Option.isSome_iff_exists.1 h2.1
      have ex := Kernel.isGidx_eval hF hL hn hxq h2.2 hP hfn hE hyv
      obtain ⟨h63, ey⟩ := Kernel.xorIdx_eval hF hL hn hxq h hP hfn hE hr hb hxv
      rcases Kernel.icmpV_bits hcmp with ⟨w', A, B, hA, hB, hab⟩ | ⟨u, u', hu, -⟩
      · rw [ey] at hA
        rw [ex] at hB
        cases hA
        cases hB
        have hlt := Kernel.idxGt_lt hs ((Kernel.ofBool_lsb hab).symm.trans hl)
          (fun _ => by rw [ec]; omega)
        rwa [ec, e h63] at hlt
      · rw [ey] at hu
        cases hu
  next => cases h

/-- **The conjuncts of guards that hold hold**: for every valuation `V`, path `(l, ds, S) :: qb`
whose blocks exit without `phi`s, fuel and guards `gs` each of which is a condition of the last
block of a prefix `(l, ds, S) :: ps₁` that evaluates at that block's entry valuation
(`Valuation.lastWith false`) to a word whose bit 0 is the value it is taken at (`hg`, the form
`Kernel.guardsTo_hg` gives a path's guards), every guard of `Kernel.guardParts fuel gs` has the
same form: it is a guard of `gs` or a conjunct of one (`Kernel.andParts_bits`). -/
theorem Kernel.guardParts_bits {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {qb : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e) {fuel : Nat}
    {gs : List (List Summary × SVal × Bool)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: qb ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2) :
    ∀ g ∈ Kernel.guardParts fuel gs, ∃ ps₁, ps₁ <+: qb ∧
      g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2 := by
  intro g hgm
  unfold Kernel.guardParts at hgm
  obtain ⟨g₀, hg₀, hgg⟩ := List.mem_flatMap.1 hgm
  rcases List.mem_cons.1 hgg with rfl | hgp
  · exact hg g hg₀
  · obtain ⟨ps₁, hps, hc1, w₀, b₀, hv, hl⟩ := hg g₀ hg₀
    have hx₁ := Kernel.noPhi_prefix hx hps
    obtain ⟨g1, g2, g3⟩ := g₀
    dsimp only at hc1 hv hl hgp
    subst hc1
    obtain ⟨qs, hqs, hq1, hp3, w₁, c₁, hv₁, hl₁⟩ := Kernel.andParts_bits hx₁ hv hl hgp
    exact ⟨qs, hqs.trans hps, hq1, w₁, c₁, hv₁, hl₁.trans hp3.symm⟩

/-- **A partner-above guard puts the thread's cell below its partner**, for every program `P`,
kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its
launch test, thread `n` of the launch, fuel and valuation `V` of `P`, `fn` and thread `n`'s
environment, path `(l, ds, S) :: qb` whose blocks exit without `phi`s and guards `gs` as in
`Kernel.xorCnt_above` (`hg`): for a guard of `gs` or a conjunct of one (`Kernel.guardParts`) that
`Kernel.xorAbove` reads as `i < i ^ q` at width `w`, when `V`'s registers naming `q` hold a word
`cs` below its sign bit, the thread's cell is below the cell xor `cs`: the guard holds
(`Kernel.guardParts_bits`), so `Kernel.xorAbove_lt` applies. -/
theorem Kernel.guardParts_above {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {qb : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {gs : List (List Summary × SVal × Bool)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: qb ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    {g : List Summary × SVal × Bool} (hgm : g ∈ Kernel.guardParts fuel gs) {q w : Nat}
    (hga : Kernel.xorAbove P fn fuel g = some (q, w)) {cs : BitVec w}
    (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cs))
    (hb : cs.toNat < 2 ^ (w - 1)) :
    Kernel.cellOf fn L n < Kernel.cellOf fn L n ^^^ cs.toNat := by
  obtain ⟨ps₁, hps, hc1, w₀, b₀, hv, hl⟩ := Kernel.guardParts_bits hx hg g hgm
  obtain ⟨g1, g2, g3⟩ := g
  dsimp only at hc1 hv hl hga
  subst hc1
  exact Kernel.xorAbove_lt hF hL hn (Kernel.noPhi_prefix hx hps) hP hfn hE hga hv hl hr hb

/-- **An index at a partner puts the thread's cell below its partner**, for every program `P`,
kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of
its launch test, thread `n` of the launch, fuel and valuation `V` of `P`, `fn` and thread `n`'s
environment, and path `(l, ds, S) :: qb` whose blocks exit without `phi`s: for guards `gs` each
of which is a condition of the last block of a prefix `(l, ds, S) :: ps₁` that evaluates at that
block's entry valuation (`Valuation.lastWith false`) to a word whose bit 0 is the value it is
taken at (`hg`, the form `Kernel.guardsTo_hg` gives a path's guards), if `Kernel.xorCnt` reads an
index `idx` under `gs` with the partner `q`, then `Kernel.xorIdx` reads `idx` at `q` and some
width `w`, and, when `V`'s registers naming `q` hold a word `cs` below its sign bit, the thread's
cell is below the cell xor `cs`: the guard `i < i ^ q` that `xorCnt` found is a guard of `gs`
(`Kernel.xorAbove_lt`) or a conjunct of one (`Kernel.andParts_bits`). -/
theorem Kernel.xorCnt_above {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {qb : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {gs : List (List Summary × SVal × Bool)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: qb ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    {sp size : Nat} {ctx : List Summary} {idx : SVal} {q : Nat} {cnt : Kernel.Extent}
    {s : Option Kernel.FootScalar}
    (h : Kernel.xorCnt P fn fuel gs sp size ctx idx = some (q, cnt, s)) :
    ∃ w, Kernel.xorIdx P fn fuel ctx idx = some (q, w) ∧ ∀ cs : BitVec w,
      (∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cs)) →
      cs.toNat < 2 ^ (w - 1) → Kernel.cellOf fn L n < Kernel.cellOf fn L n ^^^ cs.toNat := by
  obtain ⟨w, k, hxi, -, ⟨g, hgm, hga⟩, -, -⟩ := Kernel.xorCnt_some h
  exact ⟨w, hxi, fun cs hr hb => Kernel.guardParts_above hF hL hn hx hP hfn hE hg hgm hga hr hb⟩

/-- **An index at a partner with a scalar count is below the scalar**, for every program,
kernel, list of paths, footprint, launch, thread, fuel, valuation, path and guards `gs` as in
`Kernel.xorCnt_above`: if `Kernel.xorCnt` reads an index `idx` of the last block of a prefix
`(l, ds, S) :: ps₂` with the partner `q`, the count `cnt` and a scalar `sc`, then `cnt` is the
word of `sc`'s parameter (`Kernel.findSome?_guardBound`), `Kernel.xorIdx` reads `idx` at `q` and
some width `w`, and, when `V`'s registers naming `q` and `sc`'s parameter hold words `cs` and `cv`
below their sign bits, the thread's cell xor `cs` is below `cv`: the guard that bounds the index
is a guard of `gs` or a conjunct of one, and a word whose bit 0 is its value is that value's
`i1` (`Kernel.guardCount_true`), the premise of `Kernel.xorGuard_lt`. A count that is a literal
(no scalar) is not covered. -/
theorem Kernel.xorCnt_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {qb ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e) (h₂ : ps₂ <+: qb)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {gs : List (List Summary × SVal × Bool)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: qb ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    {sp size : Nat} {idx : SVal} {q : Nat} {cnt : Kernel.Extent} {sc : Kernel.FootScalar}
    (h : Kernel.xorCnt P fn fuel gs sp size (((l, ds, S) :: ps₂).map (·.2.2)).reverse idx =
      some (q, cnt, some sc)) :
    cnt = .word sc.param ∧ ∃ w,
      Kernel.xorIdx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse idx = some (q, w) ∧
      ∀ cs : BitVec w, (∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cs)) →
      cs.toNat < 2 ^ (w - 1) → ∀ cv : BitVec sc.width,
      (∀ r, Kernel.paramOf fn r = some sc.param → V.regs r = some (.bits sc.width cv)) →
      cv.toNat < 2 ^ (sc.width - 1) → Kernel.cellOf fn L n ^^^ cs.toNat < cv.toNat := by
  obtain ⟨w, k, hxi, hk, -, hfs, -⟩ := Kernel.xorCnt_some h
  obtain ⟨hgc, rfl, -⟩ := Kernel.findSome?_guardBound hfs
  refine ⟨rfl, w, hxi, fun cs hr' hb' cv hr hb => ?_⟩
  obtain ⟨g, hgm, hgg⟩ := List.exists_of_findSome?_eq_some hgc
  unfold Kernel.guardParts at hgm
  obtain ⟨g₀, hg₀, hgg₀⟩ := List.mem_flatMap.1 hgm
  obtain ⟨ps₁, hps, hc1, w₀, b₀, hv, hl⟩ := hg g₀ hg₀
  have hx₁ := Kernel.noPhi_prefix hx hps
  rcases List.mem_cons.1 hgg₀ with rfl | hgp
  · obtain ⟨g1, g2, g3⟩ := g
    dsimp only at hc1 hv hl hgg
    subst hc1
    exact Kernel.xorGuard_lt hF hL hn hx hps h₂ hP hfn hE hxi hr' hb' hk hgg
      (Kernel.guardCount_true hx₁ hgg hv hl) hr hb
  · obtain ⟨g1, g2, g3⟩ := g₀
    dsimp only at hc1 hv hl hgp
    subst hc1
    obtain ⟨qs, hqs, hq1, hp3, w₁, c₁, hv₁, hl₁⟩ := Kernel.andParts_bits hx₁ hv hl hgp
    obtain ⟨h1, h2, h3⟩ := g
    dsimp only at hq1 hp3 hv₁ hl₁ hgg
    subst hq1 hp3
    exact Kernel.xorGuard_lt hF hL hn hx (hqs.trans hps) h₂ hP hfn hE hxi hr' hb' hk hgg
      (Kernel.guardCount_true (Kernel.noPhi_prefix hx₁ hqs) hgg hv₁ hl₁) hr hb

/-- **An index at a partner's value**, for every program, kernel, list of paths, footprint,
launch, thread `n`, fuel, valuation `V`, path and guards `gs` as in `Kernel.xorCnt_above`: if
`Kernel.xorCnt` reads an index `idx` of the last block of a prefix `(l, ds, S) :: ps₂` with the
partner `q`, the count `cnt` and a scalar `sc`, then `cnt` is the word of `sc`'s parameter, and
`Kernel.xorIdx` reads `idx` at `q` and some width `w` at which, when `V`'s registers naming `q`
and `sc`'s parameter hold words `cs` and `cv` below their sign bits, every value of `idx` at the
entry valuation of that block is the 64-bit word of the thread's cell xor `cs`
(`Kernel.xorIdx_eval`), which is above the cell (`Kernel.xorCnt_above`) and below `cv`
(`Kernel.xorCnt_lt`): the thread's partner cell, inside the count, above its own. The width is
the one `xorIdx` gives, so it is the parameter's (`Kernel.paramWord_ty`) and a caller holds `q`'s
registers at it. -/
theorem Kernel.xorCnt_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {qb ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e) (h₂ : ps₂ <+: qb)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {gs : List (List Summary × SVal × Bool)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: qb ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    {sp size : Nat} {idx : SVal} {q : Nat} {cnt : Kernel.Extent} {sc : Kernel.FootScalar}
    (h : Kernel.xorCnt P fn fuel gs sp size (((l, ds, S) :: ps₂).map (·.2.2)).reverse idx =
      some (q, cnt, some sc)) :
    cnt = .word sc.param ∧ ∃ w,
      Kernel.xorIdx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse idx = some (q, w) ∧
      ∀ cs : BitVec w, (∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cs)) →
      cs.toNat < 2 ^ (w - 1) → ∀ cv : BitVec sc.width,
      (∀ r, Kernel.paramOf fn r = some sc.param → V.regs r = some (.bits sc.width cv)) →
      cv.toNat < 2 ^ (sc.width - 1) → ∀ u : Val,
      idx.eval (V.lastWith false l S ps₂).1
        (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
      u = .bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n ^^^ cs.toNat)) ∧
        Kernel.cellOf fn L n < Kernel.cellOf fn L n ^^^ cs.toNat ∧
        Kernel.cellOf fn L n ^^^ cs.toNat < cv.toNat := by
  obtain ⟨hc, w, hxi, hlt⟩ := Kernel.xorCnt_lt hF hL hn hx h₂ hP hfn hE hg h
  obtain ⟨w', hxi', hab⟩ := Kernel.xorCnt_above hF hL hn hx hP hfn hE hg h
  rw [hxi] at hxi'
  cases hxi'
  refine ⟨hc, w, hxi, fun cs hr hb cv hr' hb' u hu => ?_⟩
  exact ⟨(Kernel.xorIdx_eval hF hL hn (Kernel.noPhi_prefix hx h₂) hxi hP hfn hE hr hb hu).2,
    hab cs hr hb, hlt cs hr hb cv hr' hb'⟩

-- `Kernel.xorCnt_eval`'s 0b79b783 form, the width `w` not tied to the one `Kernel.xorIdx` reads.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {qb ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e) (h₂ : ps₂ <+: qb)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {gs : List (List Summary × SVal × Bool)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: qb ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    {sp size : Nat} {idx : SVal} {q : Nat} {cnt : Kernel.Extent} {sc : Kernel.FootScalar}
    (h : Kernel.xorCnt P fn fuel gs sp size (((l, ds, S) :: ps₂).map (·.2.2)).reverse idx =
      some (q, cnt, some sc)) :
    cnt = .word sc.param ∧ ∃ w, ∀ cs : BitVec w,
      (∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cs)) →
      cs.toNat < 2 ^ (w - 1) → ∀ cv : BitVec sc.width,
      (∀ r, Kernel.paramOf fn r = some sc.param → V.regs r = some (.bits sc.width cv)) →
      cv.toNat < 2 ^ (sc.width - 1) → ∀ u : Val,
      idx.eval (V.lastWith false l S ps₂).1
        (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
      u = .bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n ^^^ cs.toNat)) ∧
        Kernel.cellOf fn L n < Kernel.cellOf fn L n ^^^ cs.toNat ∧
        Kernel.cellOf fn L n ^^^ cs.toNat < cv.toNat := by
  obtain ⟨hc, w, -, h'⟩ := Kernel.xorCnt_eval hF hL hn hx h₂ hP hfn hE hg h
  exact ⟨hc, w, h'⟩

/-- **The width `Kernel.xorIdx` reads is the parameter's**: for every program `P`, kernel `fn`,
fuel, context and operand `v` that `Kernel.xorIdx` reads with the parameter `q` at width `w`,
`fn`'s parameter `q` is an integer of `w` bits: `Kernel.countParam` reads it so, at the operand
itself or under its `sext` or `zext` (`Kernel.paramWord_ty`). -/
theorem Kernel.xorIdx_ty {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary} {v : SVal}
    {q w : Nat} (h : Kernel.xorIdx P fn fuel ctx v = some (q, w)) :
    fn.params[q]?.map (·.ty) = some (.int w) := by
  unfold Kernel.xorIdx at h
  split at h
  · split_ifs at h
    have hc := (Option.filter_eq_some_iff.1 h).1
    unfold Kernel.countParam at hc
    split at hc
    · split_ifs at hc
      exact Kernel.paramWord_ty hc
    · exact Kernel.paramWord_ty (Option.filter_eq_some_iff.1 hc).1
  · cases h

/-- **The width `Kernel.xorAbove` reads is the parameter's**: for every program `P`, kernel `fn`,
fuel and guard `g` that `Kernel.xorAbove` reads with the parameter `q` at width `w`, `fn`'s
parameter `q` is an integer of `w` bits: it is the width `Kernel.xorIdx` reads at one operand of
the comparison (`Kernel.xorIdx_ty`). -/
theorem Kernel.xorAbove_ty {P : Program} {fn : Func} {fuel : Nat}
    {g : List Summary × SVal × Bool} {q w : Nat} (h : Kernel.xorAbove P fn fuel g = some (q, w)) :
    fn.params[q]?.map (·.ty) = some (.int w) := by
  unfold Kernel.xorAbove at h
  split at h
  · split_ifs at h <;> exact Kernel.xorIdx_ty h
  · cases h

/-- **An access at a partner cell is at the cell xor the partner's argument, inside the
count**, for every program, kernel, list of paths, footprint `F`, launch, thread `n`, fuel,
valuation `V`, path and guards `gs` as in `Kernel.xorCnt_eval`, and arguments `args` each of
whose scalars of `F` is a word below the scalar's bound that `V`'s registers naming its parameter
hold (`Kernel.Foot.Pre.scalar_args`): if `Kernel.xorCnt` reads an index `idx` with the partner
`q` and a scalar `sc` of `F`, `q` is some scalar's parameter of `F` (`Kernel.footOf_xor_scalar`)
and `idx` has a value `u`, then `u` is the 64-bit word of the thread's cell xor `q`'s argument
(`Kernel.wordArg`), which is above the cell and below the count's value at `args`. The two words
are below their sign bits (`Kernel.footOf_bound`) at the widths `Kernel.xorIdx` reads
(`Kernel.xorIdx_ty`, `Kernel.footOf_scalar_ty`), and the count is `sc`'s word. -/
theorem Kernel.xorCnt_cell {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {args : List Val} {fuel : Nat} {V : Valuation}
    {l : Nat} {ds : List Cond} {S : Summary} {qb ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e) (h₂ : ps₂ <+: qb)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    (hrs : ∀ s ∈ F.scalars, ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧
      v.toNat < s.bound ∧
        ∀ r, Kernel.paramOf fn r = some s.param → V.regs r = some (.bits s.width v))
    {gs : List (List Summary × SVal × Bool)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: qb ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    {sp size : Nat} {idx : SVal} {q : Nat} {cnt : Kernel.Extent} {sc : Kernel.FootScalar}
    (h : Kernel.xorCnt P fn fuel gs sp size (((l, ds, S) :: ps₂).map (·.2.2)).reverse idx =
      some (q, cnt, some sc))
    (hsc : sc ∈ F.scalars) (hq : ∃ s ∈ F.scalars, s.param = q) {u : Val}
    (hu : idx.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u) :
    u = .bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n ^^^ Kernel.wordArg args q)) ∧
      Kernel.cellOf fn L n < Kernel.cellOf fn L n ^^^ Kernel.wordArg args q ∧
      Kernel.cellOf fn L n ^^^ Kernel.wordArg args q < cnt.eval args := by
  obtain ⟨hc, w, hxi, hev⟩ := Kernel.xorCnt_eval hF hL hn hx h₂ hP hfn hE hg h
  obtain ⟨s, hs, rfl⟩ := hq
  have hw : w = s.width := by
    have h1 := Kernel.xorIdx_ty hxi
    rw [Kernel.footOf_scalar_ty hF s hs, Option.some.injEq, Ty.int.injEq] at h1
    exact h1.symm
  subst hw
  obtain ⟨cs, hcs, hcb, hcr⟩ := hrs s hs
  obtain ⟨cv, hcv, hvb, hvr⟩ := hrs sc hsc
  obtain ⟨hu', hlo, hhi⟩ := hev cs hcr (lt_of_lt_of_le hcb (Kernel.footOf_bound hF s hs)) cv hvr
    (lt_of_lt_of_le hvb (Kernel.footOf_bound hF sc hsc)) u hu
  have hwa : Kernel.wordArg args s.param = cs.toNat := by simp only [Kernel.wordArg, hcs]
  rw [hwa]
  refine ⟨hu', hlo, ?_⟩
  rw [hc]
  simp only [Kernel.Extent.eval, Kernel.wordArg, hcv]
  exact hhi

-- `Kernel.xorCnt_cell`'s ac3e8c89 form, the access at some number `ni` above the thread's cell.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {args : List Val} {fuel : Nat} {V : Valuation}
    {l : Nat} {ds : List Cond} {S : Summary} {qb ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e) (h₂ : ps₂ <+: qb)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    (hrs : ∀ s ∈ F.scalars, ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧
      v.toNat < s.bound ∧
        ∀ r, Kernel.paramOf fn r = some s.param → V.regs r = some (.bits s.width v))
    {gs : List (List Summary × SVal × Bool)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: qb ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    {sp size : Nat} {idx : SVal} {q : Nat} {cnt : Kernel.Extent} {sc : Kernel.FootScalar}
    (h : Kernel.xorCnt P fn fuel gs sp size (((l, ds, S) :: ps₂).map (·.2.2)).reverse idx =
      some (q, cnt, some sc))
    (hsc : sc ∈ F.scalars) (hq : ∃ s ∈ F.scalars, s.param = q) {u : Val}
    (hu : idx.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u) :
    ∃ ni, u = .bits 64 (BitVec.ofNat 64 ni) ∧ Kernel.cellOf fn L n < ni ∧
      ni < cnt.eval args :=
  ⟨_, Kernel.xorCnt_cell hF hL hn hx h₂ hP hfn hE hrs hg h hsc hq hu⟩

/-- **An access under the guards' partner is at a cell below its partner**, for every program,
kernel, list of paths, footprint `F`, launch, thread `n`, fuel, valuation `V`, path, guards `gs`
and arguments `args` as in `Kernel.xorCnt_cell`: if `Kernel.xorQ` reads `gs`'s partner `q` (the
partner `Kernel.accOf` gives an access at the thread's own cell) and `q` is some scalar's
parameter of `F` (`Kernel.footOf_xor_scalar`), the thread's cell is below the cell xor `q`'s
argument (`Kernel.wordArg`): the guard `i < i ^ q` is a guard of `gs` or a conjunct of one
(`Kernel.guardParts_above`), at the scalar's width (`Kernel.xorAbove_ty`,
`Kernel.footOf_scalar_ty`), whose argument is below its sign bit (`Kernel.footOf_bound`). -/
theorem Kernel.xorQ_cell {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {args : List Val} {fuel : Nat} {V : Valuation}
    {l : Nat} {ds : List Cond} {S : Summary} {qb : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    (hrs : ∀ s ∈ F.scalars, ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧
      v.toNat < s.bound ∧
        ∀ r, Kernel.paramOf fn r = some s.param → V.regs r = some (.bits s.width v))
    {gs : List (List Summary × SVal × Bool)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: qb ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    {q : Nat} (h : Kernel.xorQ P fn fuel gs = some q) (hq : ∃ s ∈ F.scalars, s.param = q) :
    Kernel.cellOf fn L n < Kernel.cellOf fn L n ^^^ Kernel.wordArg args q := by
  unfold Kernel.xorQ at h
  obtain ⟨g, hgm, hga⟩ := List.exists_of_findSome?_eq_some h
  obtain ⟨⟨q', w⟩, hqw, hq'⟩ := Option.map_eq_some_iff.1 hga
  dsimp only at hq'
  subst hq'
  obtain ⟨s, hs, rfl⟩ := hq
  have hw : w = s.width := by
    have h1 := Kernel.xorAbove_ty hqw
    rw [Kernel.footOf_scalar_ty hF s hs, Option.some.injEq, Ty.int.injEq] at h1
    exact h1.symm
  subst hw
  obtain ⟨cs, hcs, hcb, hcr⟩ := hrs s hs
  have hwa : Kernel.wordArg args s.param = cs.toNat := by simp only [Kernel.wordArg, hcs]
  rw [hwa]
  exact Kernel.guardParts_above hF hL hn hx hP hfn hE hg hgm hqw hcr
    (lt_of_lt_of_le hcb (Kernel.footOf_bound hF s hs))

end MojoProof.Sym
