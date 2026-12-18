import MojoProof.Kernels.FootEvalGidx

/-!
# A footprint's operands evaluated along a path

The evaluation lemmas of the operands `Kernel.footOf` reads (MojoProof/Kernels/Foot.lean), each
along a path whose blocks exit without `phi`s, at the entry valuation of the path's last block
(`Valuation.lastWith false`), on every valuation (not only along a run), after the first ones
(a node table's operands, the held integer loads, the literal stride and the global index:
MojoProof/Kernels/FootEvalGidx.lean, which this module imports).

* `Sym.SNode.eval_icmp_ok` and `Sym.SNode.eval_select_ok`: an `icmp` or `select` node with a
  value has operands with values (as `Sym.SNode.eval_bin_ok` and `Sym.SNode.eval_cast_ok` for
  the binary and cast nodes).
* `Sym.Kernel.condAtom_eval` and `Sym.Kernel.condDef_eval`: on a valuation whose register of
  each integer scalar parameter holds a word of its width, a comparison or word of width 1 that
  `Kernel.condAtom` reads and a condition that `Kernel.condDef` reads (such operands, or a
  `select` of three), when they have one, an `i1` word: the branch on it is no undefined
  behavior (that the condition has a value is `Sym.Kernel.condDef_val`,
  MojoProof/Kernels/FootHold.lean).
* `Sym.Kernel.divSel_val`, `Sym.Kernel.sAbs_le`, `Sym.Kernel.binOkAt_intBin`,
  `Sym.Kernel.wordW_evalBelow`, `Sym.Kernel.wordW_eval_free` and `Sym.Kernel.total_eval`: a
  divisor a `select` chooses away from 0 is its literal arm or not 0, a word that `Kernel.sAbs`
  bounds is at most its bound in absolute value read as signed, and an integer operation that
  `Kernel.binOkAt` accepts gives a value on words (no division by 0, no `sdiv` of the smallest
  word by -1); on a valuation whose registers of the footprint's integer scalar parameters hold
  words of their widths, an operand `Sym.Kernel.wordWith` reads at width `w` has a word of width
  `w` as its value on the nodes before a position `J` of its block when it has one, when the
  path's held integer loads below `J` are words (`Sym.Kernel.IntLoadsBelow`) if it reads loads
  (`Sym.Kernel.wordW` reads none: `Sym.Kernel.wordW_eval_free`, on all the block's nodes); and an
  integer operation, `icmp`, cast or minimum or maximum that `Kernel.total` accepts has a value
  when its operands do (the `icmp` an `i1` word).
* `Sym.Kernel.total_step`: the step of the induction over a block's nodes, at every kind
  `Sym.Kernel.stepKind` takes (integer operations, `icmp`s, casts, minima and maxima, special
  registers' calls, float literals and constants): such a node of a path's last block that `Kernel.total` accepts
  has a value there when its operands (`Kernel.totalOps`) have values;
  `Sym.Kernel.total_vals`, the induction: in an ordered block, every node of a list `J` of such
  nodes whose operands are nodes of `J` or have values has its value in the block's node values.
  The `getelementptr`s and `load`s `Kernel.total` accepts read memory and are not in the
  induction, nor the float operations.
* `Sem.Mem.load_struct`, `Sym.SNode.extract_load`, `Sym.SEff.apply_of_load` and
  `Sym.SEff.run_loads`: a load of a struct with a first field gives an aggregate with a first
  field, so an `extractvalue` at index 0 of such a load has a value when the load has one; a
  load's effect applies when its node evaluates, and a run of such loads succeeds (the
  obligation `Cond.mem` of a block whose effects are loads).
* `Sem.Mem.store_dataBytes` and `Sym.Kernel.encode_word_data`: a store of a word at an integer
  or float type writes data bytes, and keeps every block's data bytes (`Mem.DataBytes`).
  `Sym.Kernel.zeroAt_encode`: a zero `Kernel.zeroAt` accepts encodes at the store's type.
* `Sym.Kernel.noPhi_prefix`: a path's blocks exiting without `phi`s, so do a shorter path's.
* `Sym.Kernel.keyOf_lastWith`, `Sym.Kernel.paramWord_val`, `Sym.Kernel.countParam_eq`,
  `Sym.Kernel.countParam_val`, `Sym.Kernel.guardCount_val_lt` and `Sym.Kernel.guardCount_lt`: two
  operands of one key (`Kernel.keyOf`) have one value, a count operand's word is its parameter's
  set to the comparison's width and so at most it, and a guard that `Kernel.guardCount` reads,
  signed or unsigned, taken at the value it reads, bounds by its count every number whose word its
  operand is, below the word's sign bit, and so the thread's cell when the operand is the global
  index, when the count's registers hold a word below its sign bit (`Kernel.cmp_lt`).
  `Sym.Kernel.guardConst_lt`: a guard that `Kernel.guardConst`
  reads, taken at the value it reads, bounds by its literal every number whose word its operand
  is, below the word's sign bit, and so the thread's cell when the operand is the global index;
  the literal is at most `2 ^ (t - 1)` for a truncation to `t` bits. The cell is at least the
  thread's number (`Sym.Kernel.Foot.le_cell`), so it bounds the number too.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **An `icmp` node with a value has operands with values**, for every valuation `V`, table
`ns`, number `j`, predicate, width `w` and operands `a`, `b`: if the node `SNode.icmp p w a b` has
value `r` on the values of the first `j` nodes of `ns`, then `a` and `b` have values `x` and `y`
on the values of the whole table (`SVal.eval_bind_ok` at each), and `icmpV` on them gives `r`. -/
theorem SNode.eval_icmp_ok {V : Valuation} {ns : List SNode} {j : Nat} {p : ICmp} {w : Nat}
    {a b : SVal} {r : Val}
    (h : (SNode.icmp p w a b).eval V (vals V (ns.take j)) = .ok r) :
    ∃ x y, a.eval V (vals V ns) = .ok x ∧ b.eval V (vals V ns) = .ok y ∧
      icmpV V.ctx.prog.layout V.mem p (.int w) x y = .ok r :=
  let ⟨x, hx, h⟩ := SVal.eval_bind_ok h; let ⟨y, hy, h⟩ := SVal.eval_bind_ok h; ⟨x, y, hx, hy, h⟩

/-- **A `select` node with a value has operands with values**, for every valuation `V`, table
`ns`, number `j`, type and operands: if `SNode.select t c a b` has value `r` on the values of the
first `j` nodes of `ns`, then `c`, `a` and `b` have values on the values of the whole table
(`SVal.eval_bind_ok` at each), and `selectV` on them gives `r`. -/
theorem SNode.eval_select_ok {V : Valuation} {ns : List SNode} {j : Nat} {t : Ty}
    {c a b : SVal} {r : Val} (h : (SNode.select t c a b).eval V (vals V (ns.take j)) = .ok r) :
    ∃ cv x y, c.eval V (vals V ns) = .ok cv ∧ a.eval V (vals V ns) = .ok x ∧
      b.eval V (vals V ns) = .ok y ∧ selectV t cv x y = .ok r :=
  let ⟨cv, hc, h⟩ := SVal.eval_bind_ok h; let ⟨x, hx, h⟩ := SVal.eval_bind_ok h
  let ⟨y, hy, h⟩ := SVal.eval_bind_ok h; ⟨cv, x, y, hc, hx, hy, h⟩

/-- **Two operands of one key have one value**, along a path whose blocks exit without `phi`s:
for operands `x` and `y` of the last blocks of two prefixes `(l, ds, S) :: ps₁` and
`(l, ds, S) :: ps₂` of the path that `Kernel.keyOf` gives one key, `x`'s value at the entry
valuation and node values of its prefix's last block (`Valuation.lastWith false`) and `y`'s at its
prefix's are both errors or one value (`Except.toOption`): a key `.inl r` is the register `r` of
the path's start (`Kernel.resolve_lastWith`), and a key `.inr (k, v)` is the operand `v` of the
block with `k` blocks before it, one block of the path. On every valuation. -/
theorem Kernel.keyOf_lastWith {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps) {x y : SVal} {k : Nat ⊕ (Nat × SVal)}
    (hkx : Kernel.keyOf fuel (((l, ds, S) :: ps₁).map (·.2.2)).reverse x = some k)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k) :
    (x.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes)).toOption =
    (y.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes)).toOption := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  have hr₁ := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel (hxq h₁) x
  have hr₂ := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel (hxq h₂) y
  unfold Kernel.keyOf at hkx hky
  split at hkx
  · rename_i r₁ hres₁
    simp only [hres₁] at hr₁
    split at hky
    · rename_i r₂ hres₂
      simp only [hres₂] at hr₂
      cases hkx
      cases hky
      rw [hr₁, hr₂]
    · cases hkx
      cases hky
    · cases hky
  · rename_i ctx₁ v₁ hres₁
    simp only [hres₁] at hr₁
    split at hky
    · cases hkx
      cases hky
    · rename_i ctx₂ v₂ hres₂
      simp only [hres₂] at hr₂
      obtain ⟨qs₁, hq₁, hc₁, he₁⟩ := hr₁
      obtain ⟨qs₂, hq₂, hc₂, he₂⟩ := hr₂
      cases hkx
      simp only [Option.some.injEq, Sum.inr.injEq, Prod.mk.injEq] at hky
      obtain ⟨hlen, rfl⟩ := hky
      have hl : qs₂.length = qs₁.length := by
        rw [← hc₁, ← hc₂] at hlen
        simpa using hlen
      have hqs : qs₁ = qs₂ :=
        (List.prefix_of_prefix_length_le (hq₁.trans h₁) (hq₂.trans h₂) hl.ge).eq_of_length hl.symm
      subst hqs
      rw [he₁, he₂]
    · cases hky
  · cases hkx

/-- **A divisor chosen away from 0 is not 0 unless its literal arm is**, along a path
`(l, ds, S) :: ps` whose blocks exit without `phi`s, for every operand `b` of its last block that
`Kernel.divSel` reads with literal arm `k`: if `b`'s value at the entry valuation and node values
of the path's last block is a word `bb` of width `w`, then `bb` is not 0, or `k` is a literal
`.int kw kc` only when `bb` is `kc`'s word. The `select`'s false arm has the value of the
`icmp`'s operand (`Kernel.keyOf_lastWith`), picked when the `icmp eq` with 0 is false; its true
arm is `k`. On every valuation. -/
theorem Kernel.divSel_val {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {b k : SVal}
    (hd : Kernel.divSel fuel (((l, ds, S) :: ps).map (·.2.2)).reverse b = some k)
    {w : Nat} {bb : BitVec w}
    (hb : b.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits w bb)) :
    bb ≠ 0 ∨ ∀ kw kc, k = .int kw kc → bb = BitVec.ofInt w kc := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  unfold Kernel.divSel at hd
  split at hd
  · rename_i c₁ t c k' x hn₁
    split at hd
    · rename_i c₂ w' y kz hn₂
      split at hd
      · rename_i hk
        obtain ⟨hks, hkey⟩ := hk
        cases hd
        obtain ⟨qs, j, hq, rfl, hv⟩ := Kernel.nodeOf_lastWith hx hn₁ hb
        obtain ⟨cv, xk, xx, hcv, hxk, hxx, hsel⟩ := SNode.eval_select_ok hv
        obtain ⟨qs', j', hq', rfl, hv'⟩ := Kernel.nodeOf_lastWith (hxq hq) hn₂ hcv
        obtain ⟨yv, zv, hyv, hzv, hcmp⟩ := SNode.eval_icmp_ok hv'
        obtain ⟨kx, hkx⟩ := Option.isSome_iff_exists.1 hks
        have hxy := Kernel.keyOf_lastWith (V := V) hx (hq'.trans hq) hq (hkey.trans hkx) hkx
        rw [hyv, hxx] at hxy
        simp only [Except.toOption, Option.some.injEq] at hxy
        subst hxy
        simp only [SVal.eval] at hzv
        cases hzv
        cases yv with
        | bits wy a =>
          simp only [icmpV, lanes2, strict2] at hcmp
          split at hcmp
          · rename_i hw
            subst hw
            cases hcmp
            simp only [selectV, selectV.pick, Val.ofBool, BitVec.cast_eq, ICmp.holds] at hsel
            by_cases hz : (a == BitVec.ofInt kz 0) = true
            · simp only [hz, ↓reduceIte] at hsel
              right
              intro kw kc hkk
              subst hkk
              simp only [SVal.eval] at hxk
              cases hxk
              simp only [pure, Except.pure, Except.ok.injEq] at hsel
              cases hsel
              rfl
            · simp only [hz, Bool.false_eq_true, ↓reduceIte] at hsel
              left
              simp only [pure, Except.pure, Except.ok.injEq] at hsel
              cases hsel
              simpa using hz
          · cases hcmp
        | poison =>
          simp only [icmpV, lanes2, strict2] at hcmp
          cases hcmp
          simp only [selectV, selectV.pick, pure, Except.pure, Except.ok.injEq] at hsel
          cases t <;> simp [fill] at hsel
        | _ => simp [icmpV, lanes2, strict2] at hcmp
      · cases hd
    · cases hd
  · cases hd

/-- **`Kernel.sAbs` bounds a signed word's magnitude**, for every program `P`, kernel `fn`, list of
paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, thread
number `n` below the launch's thread count, fuel, valuation `V` of `P`, `fn` and thread `n`'s
environment, width `w`, depth `d`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and
operand `v` of its last block that `Kernel.sAbs` bounds by `B`: if `v`'s value at the entry
valuation and node values of the path's last block is a word `r` of width `w`, then `r` read as
signed is at most `B` in absolute value. A constant's word is its own; the global index is thread
`n`'s cell (`Kernel.isGidx_eval`), below `2 ^ 42` (`Kernel.Foot.cell_word`); a `select`'s word is
one of its arms' (`Kernel.selectV_bits`); an `add`'s, an `sdiv`'s and an `ashr`'s by
`Kernel.intBits_add_natAbs`, `Kernel.intBits_sdiv_natAbs` and `Kernel.intBits_ashr_natAbs`. On
every valuation, not only along a run. -/
theorem Kernel.sAbs_le {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation}
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Nat} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      ∀ {v : SVal} {B : Nat} {r : BitVec w},
      Kernel.sAbs P fn fuel w d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some B →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits w r) →
      r.toInt.natAbs ≤ B := by
  intro d
  induction d with
  | zero => intro l ds S ps hx v B r h; simp [Kernel.sAbs] at h
  | succ d ih =>
    intro l ds S ps hx v B r h hv
    have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
        ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
      hx b (by
        rcases List.mem_cons.1 hb with h | h
        · exact h ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (hq.subset h))
    unfold Kernel.sAbs at h
    split at h
    · cases h
      simp only [SVal.eval] at hv
      cases hv
      exact Nat.le_refl _
    · split at h
      · rename_i hg
        simp only [Bool.and_eq_true, beq_iff_eq] at hg
        obtain ⟨rfl, hg⟩ := hg
        cases h
        have hc := Kernel.isGidx_eval hF hL hn hx hg hP hfn hE hv
        obtain ⟨-, -, h42, -⟩ := Kernel.Foot.cell_word hF hL hn
        cases hc
        have hm : 2 * (BitVec.ofNat 64 (Kernel.cellOf fn L n)).toNat < 2 ^ 64 := by
          rw [BitVec.toNat_ofNat]; omega
        simp only [BitVec.toInt_eq_toNat_cond, BitVec.toNat_ofNat]
        omega
      · split at h
        · rename_i c₁ t cnd x y hnd
          split at h
          · rename_i A B' hA hB
            cases h
            obtain ⟨qs, j, hq, rfl, hv'⟩ := Kernel.nodeOf_lastWith hx hnd hv
            obtain ⟨cv, xv, yv, -, hxv, hyv, hsel⟩ := SNode.eval_select_ok hv'
            obtain ⟨m, z, -, hpick⟩ := Kernel.selectV_bits hsel
            split at hpick
            · subst hpick
              exact Nat.le_trans (ih (hxq hq) hA hxv) (Nat.le_max_left _ _)
            · subst hpick
              exact Nat.le_trans (ih (hxq hq) hB hyv) (Nat.le_max_right _ _)
          · cases h
        · rename_i c₁ fl w' x y hnd
          split at h
          · rename_i A B' hA hB
            split at h
            · rename_i hlt
              cases h
              obtain ⟨qs, j, hq, rfl, hv'⟩ := Kernel.nodeOf_lastWith hx hnd hv
              obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok hv'
              obtain ⟨a', b', rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hxy)
              obtain ⟨rfl, hle⟩ := Kernel.intBits_add_natAbs hi
              have hA' := ih (hxq hq) hA hax
              have hB' := ih (hxq hq) hB hbx
              exact Nat.le_trans (hle (by omega)) (by omega)
            · cases h
          · cases h
        · rename_i c₁ fl w' x y hnd
          obtain ⟨qs, j, hq, rfl, hv'⟩ := Kernel.nodeOf_lastWith hx hnd hv
          obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok hv'
          obtain ⟨a', b', rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hxy)
          obtain ⟨rfl, hle⟩ := Kernel.intBits_sdiv_natAbs hi
          exact Nat.le_trans hle (ih (hxq hq) h hax)
        · rename_i c₁ fl w' x kw k hnd
          cases h
          obtain ⟨qs, j, hq, -, hv'⟩ := Kernel.nodeOf_lastWith hx hnd hv
          obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok hv'
          obtain ⟨a', b', rfl, rfl, hi⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hxy)
          simp only [SVal.eval] at hbx
          cases hbx
          obtain ⟨rfl, hle⟩ := Kernel.intBits_ashr_natAbs hi
          exact hle
        · cases h
/-- **An integer operation `Kernel.binOkAt` accepts gives a value**, for every program `P`,
kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of
its launch test, thread number `n` below the launch's thread count, fuel, valuation `V` of `P`,
`fn` and thread `n`'s environment, path `(l, ds, S) :: ps` whose blocks exit without `phi`s,
operation `op`, flags `fl`, width `w` and operands `a`, `b` of its last block that
`Kernel.binOkAt` accepts at the path, with words `ba`, `bb` of width `w` as their values at the
path's last block: `intBin` gives a value, a word of width `w` when none of the flags `nuw`,
`nsw`, `exact` and `disjoint` is set. When `Kernel.binOk` accepts `b`, `Kernel.binOk_intBin`;
when `b` is a divisor chosen away from 0, `Kernel.divSel_val` makes it its literal arm, which
`Kernel.binOk` accepts, or a word that is not 0, and the dividend of an `sdiv` or `srem` is then
below `2 ^ (w - 1)` in absolute value read as signed (`Kernel.sAbs_le`), not the smallest word
(`Kernel.intBin_div`). -/
theorem Kernel.binOkAt_intBin {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation}
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {op : BinOp} {fl : IntFlags}
    {w : Nat} {a b : SVal}
    (hok : Kernel.binOkAt P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse op w a b = true)
    {ba bb : BitVec w}
    (ha : a.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits w ba))
    (hb : b.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits w bb)) :
    ∃ v, intBin w op fl (.bits w ba) (.bits w bb) = .ok v ∧
      (fl.nuw = false → fl.nsw = false → fl.exact = false → fl.disjoint = false →
        ∃ r, v = .bits w r) := by
  unfold Kernel.binOkAt at hok
  rw [Bool.or_eq_true] at hok
  rcases hok with hok | hok
  · refine Kernel.binOk_intBin hok fun k c hbk => ?_
    subst hbk
    simp only [SVal.eval] at hb
    cases hb
    rfl
  · split at hok
    · rename_i k hd
      rw [Bool.and_eq_true] at hok
      obtain ⟨hk, hop⟩ := hok
      rcases Kernel.divSel_val hx hd hb with h0 | hy
      · cases op
        case udiv => exact Kernel.intBin_div (.inl rfl) h0 (by simp)
        case urem => exact Kernel.intBin_div (.inr (.inl rfl)) h0 (by simp)
        case sdiv | srem =>
          simp only at hop
          split at hop
          · rename_i B hB
            have hle := Kernel.sAbs_le hF hL hn hP hfn hE 8 hx hB ha
            have hlt := of_decide_eq_true hop
            refine Kernel.intBin_div (by simp) h0 fun _ h => ?_
            subst h
            rcases Nat.eq_zero_or_pos w with rfl | hw
            · exact h0 (Subsingleton.elim _ _)
            · rw [BitVec.toInt_intMin_of_pos hw, Int.natAbs_neg, Int.natAbs_pow] at hle
              exact absurd hle (Nat.not_le.2 hlt)
          · cases hop
        all_goals simp at hop
      · exact Kernel.binOk_intBin hk hy
    · cases hok

/-- **A word's set bits are set in its mask**, for every program `P`, kernel `fn`, fuel, width
`w`, valid launch `L`, thread number `n`, valuation `V` of `P`, `fn` and thread `n`'s
environment, depth `d`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and operand `v`
of its last block: if `v`'s value on the entry valuation and the values of the path's last
block's nodes is a word `x` of width `w`, each set bit of `x` is set in `Kernel.bitsOf` of `v`: a
constant's word is its mask; a special register's word is below `r.hi a`
(`Kernel.sregOf_eval`, `Launch.sreg_bound`), so below `2` to the bit length of `r.hi a - 1`
(`Nat.lt_log2_self`); an `and`'s, `or`'s or `shl`'s word is the operation on its operands' words
(`Kernel.lanes2_bits`, `Kernel.intBin_bits`), each node's operands read at the node's own
position (`Kernel.nodeOf_atSelf`); every word of width `w` has its set bits below `w`. On every
valuation of a valid launch's thread, not only along a run. -/
theorem Kernel.bitsOf_sound {P : Program} {fn : Func} {fuel w : Nat} {L : Launch}
    (hv : L.Valid) {n : Nat} {V : Valuation} (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hE : V.ctx.env = L.env n) :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) → ∀ {v : SVal} {x : BitVec w},
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits w x) →
      ∀ i, x.getLsbD i = true →
        (Kernel.bitsOf P fn fuel w d (((l, ds, S) :: ps).map (·.2.2)).reverse v).testBit i =
          true := by
  have hint : ∀ {V' : Valuation} {vs : List (Except Fault Val)} {k : Nat} {c : Int} {w₀ : Nat}
      {x : BitVec w₀}, (SVal.int k c).eval V' vs = .ok (.bits w₀ x) → x = BitVec.ofInt w₀ c := by
    intro V' vs k c w₀ x hx
    simp only [SVal.eval] at hx
    cases hx
    rfl
  have hdef : ∀ {x : BitVec w} {i : Nat}, x.getLsbD i = true → (2 ^ w - 1).testBit i = true :=
    fun h => by rw [Nat.testBit_two_pow_sub_one]; exact decide_eq_true (BitVec.lt_of_getLsbD h)
  intro d
  induction d with
  | zero =>
    intro l ds S ps hx v x hw i hi
    cases v with
    | int k c =>
      simp only [Kernel.bitsOf]
      rw [hint hw] at hi
      rwa [BitVec.testBit_toNat]
    | _ => simp only [Kernel.bitsOf]; exact hdef hi
  | succ d ih =>
    intro l ds S ps hx v x hw i hi
    have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
        ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
      hx b (by
        rcases List.mem_cons.1 hb with h | h
        · exact h ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (hq.subset h))
    have ht : ∀ {α : Type} (xs : List α) (j : Nat), (xs.take j).take j = xs.take j :=
      fun xs j => by rw [List.take_take, Nat.min_self]
    unfold Kernel.bitsOf
    split
    · rw [hint hw] at hi
      rwa [BitVec.testBit_toNat]
    split
    · rename_i r a hs
      obtain ⟨c', lbl, pc, hnd, hev⟩ := Kernel.sregOf_eval hs
      obtain ⟨qs', j, -, -, hnd'⟩ := Kernel.nodeOf_lastWith hx hnd hw
      obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S qs'
      rw [hev _ hv (by rw [k1]; exact hP) (by rw [k2]; exact hfn) (by rw [k1]; exact hE)] at hnd'
      simp only [Except.ok.injEq, Val.bits.injEq] at hnd'
      obtain ⟨rfl, hx'⟩ := hnd'
      obtain rfl := (eq_of_heq hx').symm
      rw [BitVec.getLsbD_ofNat, Bool.and_eq_true] at hi
      rw [Nat.testBit_two_pow_sub_one]
      apply decide_eq_true
      have hb := (Launch.sreg_bound hv n r a).2
      have hlt : (L.env n).sreg r a < 2 ^ ((r.hi a - 1).log2 + 1) :=
        lt_of_le_of_lt (by omega) Nat.lt_log2_self
      refine Nat.lt_of_not_le fun hle => ?_
      rw [Nat.testBit_lt_two_pow (lt_of_lt_of_le hlt (Nat.pow_le_pow_right (by omega) hle))]
        at hi
      exact Bool.false_ne_true hi.2
    split
    · rename_i ctx₁ fl w' a b hnd
      obtain ⟨qs, j, hq, hc, -, -, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw
      obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok
        (ns := (V.lastWith false l S qs).2.2.nodes) hv'
      subst hc
      obtain ⟨ba, bb, rfl, rfl, he⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hxy)
      simp only [intBits, pure, Except.pure, Except.ok.injEq, Bool.false_eq_true, ↓reduceIte,
        Val.bits.injEq] at he
      obtain ⟨rfl, he⟩ := he
      obtain rfl := (eq_of_heq he).symm
      rw [BitVec.getLsbD_and, Bool.and_eq_true] at hi
      rw [Nat.testBit_and, ih (hxq hq) hax i hi.1, ih (hxq hq) hbx i hi.2, Bool.and_self]
    · rename_i ctx₁ fl w' a b hnd
      obtain ⟨qs, j, hq, hc, -, -, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw
      obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok
        (ns := (V.lastWith false l S qs).2.2.nodes) hv'
      subst hc
      obtain ⟨ba, bb, rfl, rfl, he⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hxy)
      simp only [intBits, pure, Except.pure, Except.ok.injEq] at he
      split at he
      · cases he
      simp only [Val.bits.injEq] at he
      obtain ⟨rfl, he⟩ := he
      obtain rfl := (eq_of_heq he).symm
      rw [BitVec.getLsbD_or] at hi
      rw [Nat.testBit_or]
      rcases Bool.or_eq_true_iff.1 hi with h | h
      · rw [ih (hxq hq) hax i h, Bool.true_or]
      · rw [ih (hxq hq) hbx i h, Bool.or_true]
    · rename_i ctx₁ fl w' a k c hnd
      obtain ⟨qs, j, hq, hc, -, -, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw
      obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok
        (ns := (V.lastWith false l S qs).2.2.nodes) hv'
      subst hc
      obtain ⟨ba, bb, rfl, rfl, he⟩ := Kernel.intBin_bits (Kernel.lanes2_bits hxy)
      obtain rfl := hint hbx
      simp only [intBits, pure, Except.pure, Except.ok.injEq] at he
      split at he
      · cases he
      simp only [Val.bits.injEq] at he
      obtain ⟨rfl, he⟩ := he
      obtain rfl := (eq_of_heq he).symm
      have hd := hdef hi
      rw [BitVec.getLsbD_shiftLeft] at hi
      simp only [Bool.and_eq_true, Bool.not_eq_true', decide_eq_false_iff_not, Nat.not_lt,
        decide_eq_true_eq] at hi
      split
      · simp only [Nat.testBit_mod_two_pow, Nat.testBit_shiftLeft, ih (hxq hq) hax _ hi.2,
          Bool.and_true, Bool.and_eq_true, decide_eq_true_eq]
        exact hi.1
      · exact hd
    · exact hdef hi

/-- **A defined word of width `w` below a node has a word of width `w` as its value**, for every
program `P`, kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives,
launch `L` of its launch test, thread number `n` below the launch's thread count, fuel, valuation
`V` of `P`, `fn` and thread `n`'s environment whose register of each integer parameter of width
`w` in `sc` holds a word of width `w` (the installed arguments: `Kernel.Foot.Pre.scalar_regs`),
and whose register of each entry `(r, w)` of the integers `ia` of the path's start that is no
parameter holds a word of width `w`,
depth `d`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s, node position `J`, whether
loads are read (`ld`; when it holds, the path's held integer loads below `J` are words,
`Kernel.IntLoadsBelow`) and operand `v` of its last block that `Kernel.wordWithAt` reads at width
`w`: if `v` has a value on the entry valuation and the values of the first `J` nodes of the
path's last block, it is a word of width `w`: a constant's, the global index's
(`Kernel.isGidx_eval`; in 32 bits, `Kernel.isGidx32_eval`), a special register's
(`Kernel.sregOf_eval`), a parameter's or a start integer's register's (`Kernel.resolve_lastWith`),
an integer cast's of a
word (`intCast`), an integer operation's with no flag on two such words (`Kernel.binOkAt_intBin`)
or an `or disjoint`'s of two such words whose masks share no set bit (`Kernel.bitsOf_sound`: the
words share none, so the `or` is no `poison`),
(width 1) an `icmp`'s of two such words (`icmpV`), or a `select`'s on an `i1` word and two such
words (`SNode.eval_select_ok`, `selectV`: the arm bit 0 picks), each node's operands read at the
node's own position (`Kernel.nodeOf_atSelf`), or a held integer load's (`Kernel.loadW_below`). On
every valuation with that premise, not only along a run. -/
theorem Kernel.wordWAt_evalBelow {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    {ia : List (Nat × Nat)} (hia : ∀ r w, Kernel.paramOf fn r = none → ia.lookup r = some w →
      ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {ld : Bool} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
      {J : Nat},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (ld = true → Kernel.IntLoadsBelow fn V l S ps J) → ∀ {v : SVal} {w : Nat} {x : Val},
      Kernel.wordWithAt P fn fuel sc ia ld d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 ((V.lastWith false l S ps).2.2.nodes.take J)) = .ok x →
      ∃ b : BitVec w, x = .bits w b := by
  have hint : ∀ {V' : Valuation} {vs : List (Except Fault Val)} {k : Nat} {i : Int} {x : Val},
      (SVal.int k i).eval V' vs = .ok x → x = .bits k (BitVec.ofInt k i) := by
    intro V' vs k i x hx
    simp only [SVal.eval] at hx
    cases hx
    rfl
  obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
  intro d
  induction d with
  | zero =>
    intro l ds S ps J hx hld v w x h hw
    cases v with
    | int k i =>
      simp only [Kernel.wordWithAt, Option.some.injEq] at h
      subst h
      exact ⟨_, hint hw⟩
    | _ => simp [Kernel.wordWithAt] at h
  | succ d ih =>
    intro l ds S ps J hx hld v w x h hw
    have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
        ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
      hx b (by
        rcases List.mem_cons.1 hb with h | h
        · exact h ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (hq.subset h))
    have hldq : ∀ {qs : List (Nat × List Cond × Summary)} {j : Nat}, qs <+: ps →
        (qs = ps → v = .node j) → ld = true → Kernel.IntLoadsBelow fn V l S qs j :=
      fun hq hs h' => (hld h').prefix hq fun e => by
        rw [hs e] at hw; exact Nat.le_of_lt (SVal.node_lt_of_take hw)
    have ht : ∀ {α : Type} (xs : List α) (j : Nat), (xs.take j).take j = xs.take j :=
      fun xs j => by rw [List.take_take, Nat.min_self]
    have hw' := SVal.eval_take_ok hw
    have sreg : ∀ {r : SReg} {a : Dim},
        Kernel.sregOf P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (r, a) →
        ∃ b : BitVec 32, x = .bits 32 b := by
      intro r a hs
      obtain ⟨c', lbl, pc, hnd, hev⟩ := Kernel.sregOf_eval hs
      obtain ⟨qs', j, -, -, hnd'⟩ := Kernel.nodeOf_lastWith hx hnd hw'
      obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S qs'
      rw [hev _ hv (by rw [k1]; exact hP) (by rw [k2]; exact hfn) (by rw [k1]; exact hE)] at hnd'
      cases hnd'
      exact ⟨_, rfl⟩
    unfold Kernel.wordWithAt at h
    split at h
    · cases h
      exact ⟨_, hint hw⟩
    · split at h
      · rename_i hg
        cases h
        exact ⟨_, Kernel.isGidx_eval hF hL hn hx hg hP hfn hE hw'⟩
      split at h
      · rename_i hg
        cases h
        exact ⟨_, (Kernel.isGidx32_eval hF hL hn hx hg hP hfn hE hw').1⟩
      · split at h
        · rename_i hs
          cases h
          obtain ⟨⟨r, a⟩, hs⟩ := Option.isSome_iff_exists.1 hs
          exact sreg hs
        · split at h
          · rename_i r hres
            split at h
            · rename_i q hq
              split at h
              · rename_i hc
                split at h
                · rename_i hpq
                  cases h
                  have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
                  simp only [hres] at hr
                  rw [hw'] at hr
                  obtain ⟨b, hb⟩ := hsc r q w hq hc (by simp [hpq])
                  rw [hb] at hr
                  obtain rfl := Option.some.inj hr
                  exact ⟨b, rfl⟩
                · cases h
              · cases h
            · rename_i hq
              have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
              simp only [hres] at hr
              rw [hw'] at hr
              obtain ⟨b, hb⟩ := hia r w hq h
              rw [hb] at hr
              obtain rfl := Option.some.inj hr
              exact ⟨b, rfl⟩
          · split at h
            · rename_i ctx₁ op w' a hnd
              split at h
              · rename_i wa ha
                split at h
                · rename_i hop
                  cases h
                  obtain ⟨qs, j, hq, hc, -, hs, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw'
                  obtain ⟨y, hay, hyx⟩ := SNode.eval_cast_ok
                    (ns := (V.lastWith false l S qs).2.2.nodes.take j) (by rw [ht]; exact hv')
                  subst hc
                  obtain ⟨b', rfl⟩ := ih (hxq hq) (hldq hq hs) ha hay
                  simp only [lanes] at hyx
                  rcases hop with ⟨rfl, -⟩ | ⟨rfl | rfl, -⟩ <;> simp only [intCast] at hyx <;>
                    cases hyx <;> exact ⟨_, rfl⟩
                · cases h
              · cases h
            · rename_i ctx₁ op fl w' a b hnd
              split at h
              · rename_i hc
                obtain ⟨h1, h2, h3, h4, ha, hb, hok⟩ := hc
                cases h
                obtain ⟨qs, j, hq, hc, -, hs, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw'
                obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok
                  (ns := (V.lastWith false l S qs).2.2.nodes.take j) (by rw [ht]; exact hv')
                subst hc
                obtain ⟨ba, rfl⟩ := ih (hxq hq) (hldq hq hs) ha hax
                obtain ⟨bb, rfl⟩ := ih (hxq hq) (hldq hq hs) hb hbx
                simp only [lanes2] at hxy
                obtain ⟨v', hv1, hv2⟩ :=
                  Kernel.binOkAt_intBin (fl := fl) hF hL hn hP hfn hE (hxq hq) hok
                    (SVal.eval_take_ok hax) (SVal.eval_take_ok hbx)
                rw [hv1] at hxy
                cases hxy
                rcases h4 with h4 | ⟨rfl, h4⟩
                · exact hv2 h1 h2 h3 h4
                · have hab : ba &&& bb = 0 := by
                    apply BitVec.eq_of_getLsbD_eq
                    intro i _
                    rw [BitVec.getLsbD_and, show BitVec.getLsbD (0 : BitVec w) i = false by simp]
                    cases ha' : ba.getLsbD i
                    · rfl
                    cases hb' : bb.getLsbD i
                    · rfl
                    have e := congrArg (fun m => Nat.testBit m i) h4
                    simp only [Nat.testBit_and, Nat.zero_testBit,
                      Kernel.bitsOf_sound hv hP hfn hE d (hxq hq) (SVal.eval_take_ok hax) i ha',
                      Kernel.bitsOf_sound hv hP hfn hE d (hxq hq) (SVal.eval_take_ok hbx) i hb',
                      Bool.and_self, Bool.true_eq_false] at e
                  simp only [intBin, and_self, ↓reduceDIte, BitVec.cast_eq, intBits, hab,
                    bne_self_eq_false, Bool.and_false, Bool.false_eq_true, ↓reduceIte, pure,
                    Except.pure, Except.ok.injEq] at hv1
                  exact ⟨_, hv1.symm⟩
              · cases h
            · rename_i ctx₁ p w' a b hnd
              split at h
              · rename_i hc
                obtain ⟨ha, hb⟩ := hc
                cases h
                obtain ⟨qs, j, hq, hc, -, hs, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw'
                obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_icmp_ok
                  (ns := (V.lastWith false l S qs).2.2.nodes.take j) (by rw [ht]; exact hv')
                subst hc
                obtain ⟨ba, rfl⟩ := ih (hxq hq) (hldq hq hs) ha hax
                obtain ⟨bb, rfl⟩ := ih (hxq hq) (hldq hq hs) hb hbx
                simp only [icmpV, lanes2, strict2] at hxy
                split at hxy
                · cases hxy
                  exact ⟨_, rfl⟩
                · cases hxy
              · cases h
            · rename_i ctx₁ t c a b hnd
              split at h
              · rename_i wa ha
                split at h
                · rename_i hcb
                  obtain ⟨hcw, hb⟩ := hcb
                  cases h
                  obtain ⟨qs, j, hq, hc, -, hs, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw'
                  obtain ⟨xc, xa, xb, hcx, hax, hbx, hxy⟩ := SNode.eval_select_ok
                    (ns := (V.lastWith false l S qs).2.2.nodes.take j) (by rw [ht]; exact hv')
                  subst hc
                  obtain ⟨bc, rfl⟩ := ih (hxq hq) (hldq hq hs) hcw hcx
                  obtain ⟨ba, rfl⟩ := ih (hxq hq) (hldq hq hs) ha hax
                  obtain ⟨bb, rfl⟩ := ih (hxq hq) (hldq hq hs) hb hbx
                  change Except.ok (if bc.getLsbD 0 then _ else _) = _ at hxy
                  cases hxy
                  split <;> exact ⟨_, rfl⟩
                · cases h
              · cases h
            · split at h
              · rename_i hl
                exact Kernel.loadW_below hx (hld hl) h hw
              · cases h

/-- **A defined word of width `w` below a node has a word of width `w` as its value**:
`Kernel.wordWAt_evalBelow` with no integer of the path's start (`Kernel.wordWith`). -/
theorem Kernel.wordW_evalBelow {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {ld : Bool} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
      {J : Nat},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (ld = true → Kernel.IntLoadsBelow fn V l S ps J) → ∀ {v : SVal} {w : Nat} {x : Val},
      Kernel.wordWith P fn fuel sc ld d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 ((V.lastWith false l S ps).2.2.nodes.take J)) = .ok x →
      ∃ b : BitVec w, x = .bits w b :=
  Kernel.wordWAt_evalBelow hF hL hn hsc (ia := []) (fun _ _ _ h => by simp [List.lookup] at h) hP
    hfn hE

-- `Kernel.wordW_eval` at 86946cd7, with the path's held integer loads words (`Kernel.IntLoads`)
-- and `v`'s value on all the nodes of the path's last block: `Kernel.wordW_evalBelow` at the last
-- block's node count (`List.take_length`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {ld : Bool} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (ld = true → Kernel.IntLoads fn V l S ps) → ∀ {v : SVal} {w : Nat} {x : Val},
      Kernel.wordWith P fn fuel sc ld d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok x →
      ∃ b : BitVec w, x = .bits w b :=
  fun d {_ _ _ _} hx hld {_ _ _} h hw =>
    Kernel.wordW_evalBelow hF hL hn hsc hP hfn hE d hx hld h (by rwa [List.take_length])

/-- **An operand `Kernel.condAtom` accepts is an `i1` word when it has a value**, for every
program `P`, kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives,
launch `L` of its launch test, thread number `n` below the launch's thread count, fuel, valuation
`V` of `P`, `fn` and thread `n`'s environment whose register of each integer parameter of width
`w` in `sc` holds a word of width `w` (`Kernel.Foot.Pre.scalar_regs`),
path `(l, ds, S) :: ps` whose blocks exit without `phi`s and operand `c` of its last block that
`Kernel.condAtom` reads: if `c` has a value at the entry valuation and node values of the path's
last block, it is an `i1` word, neither `poison` nor `undef`: the `icmp`'s of two words of its
width (`Kernel.wordW_evalBelow` at the last block's node count, `icmpV`), or a word of width 1
that `Kernel.wordWith` reads (the constant's among them; `Kernel.wordW_evalBelow`), when the
path's held integer loads are words (`Kernel.IntLoads`). -/
theorem Kernel.condAtom_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hld : Kernel.IntLoads fn V l S ps) {c : SVal} {w : Val}
    (h : Kernel.condAtom P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true)
    (hw : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ b, w = .bits 1 b := by
  simp only [Kernel.condAtom, Bool.or_eq_true, beq_iff_eq] at h
  rcases h with h | h
  · split at h
    · rename_i ctx₁ p k a b hnd
      simp only [Bool.and_eq_true, beq_iff_eq] at h
      obtain ⟨qs, j, hq, hc, hv⟩ := Kernel.nodeOf_lastWith hx hnd hw
      obtain ⟨x, y, hax, hby, hxy⟩ := SNode.eval_icmp_ok hv
      subst hc
      have hxq : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
        hx b (by
          rcases List.mem_cons.1 hb with h | h
          · exact h ▸ List.mem_cons_self
          · exact List.mem_cons_of_mem _ (hq.subset h))
      obtain ⟨b₁, rfl⟩ := Kernel.wordW_evalBelow hF hL hn hsc hP hfn hE 8 hxq
        (fun _ => hld.prefix hq) h.1 (by rwa [List.take_length])
      obtain ⟨b₂, rfl⟩ := Kernel.wordW_evalBelow hF hL hn hsc hP hfn hE 8 hxq
        (fun _ => hld.prefix hq) h.2 (by rwa [List.take_length])
      simp only [icmpV, lanes2, strict2] at hxy
      split at hxy
      · cases hxy
        exact ⟨_, rfl⟩
      · cases hxy
    · cases h
  · exact Kernel.wordW_evalBelow hF hL hn hsc hP hfn hE 8 hx (fun _ => hld) h
      (by rwa [List.take_length])

/-- **A condition `Kernel.condDef` accepts is an `i1` word when it has a value**, under the
premises of `Kernel.condAtom_eval`, for every condition `c` of the path's last block that
`Kernel.condDef` reads as defined: if `c` has a value at the entry valuation and node values of the
path's last block, it is an `i1` word, neither `poison` nor `undef`: one `Kernel.condAtom` reads
(`Kernel.condAtom_eval`), or a `select` of three of them, whose condition, an `i1` word, picks one
of its arms, each an `i1` word (`selectV`), so the branch on it (`exec`'s `condBr`) is no
undefined behavior and no unsupported construct. -/
theorem Kernel.condDef_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hld : Kernel.IntLoads fn V l S ps) {c : SVal} {w : Val}
    (h : Kernel.condDef P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true)
    (hw : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ b, w = .bits 1 b := by
  simp only [Kernel.condDef, Bool.or_eq_true] at h
  rcases h with h | h
  · exact Kernel.condAtom_eval hF hL hn hsc hP hfn hE hx hld h hw
  · split at h
    · rename_i ctx₁ t x a b hnd
      simp only [Bool.and_eq_true] at h
      obtain ⟨qs, j, hq, hc, hv⟩ := Kernel.nodeOf_lastWith hx hnd hw
      subst hc
      have hxq : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
        hx b (by
          rcases List.mem_cons.1 hb with h | h
          · exact h ▸ List.mem_cons_self
          · exact List.mem_cons_of_mem _ (hq.subset h))
      simp only [SNode.eval] at hv
      cases hcx : x.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 ((V.lastWith false l S qs).2.2.nodes.take j)) with
      | error e => rw [hcx] at hv; cases hv
      | ok xv =>
        cases ha : a.eval (V.lastWith false l S qs).1
            (vals (V.lastWith false l S qs).1 ((V.lastWith false l S qs).2.2.nodes.take j)) with
        | error e => rw [hcx, ha] at hv; cases hv
        | ok av =>
          cases hb : b.eval (V.lastWith false l S qs).1
              (vals (V.lastWith false l S qs).1 ((V.lastWith false l S qs).2.2.nodes.take j)) with
          | error e => rw [hcx, ha, hb] at hv; cases hv
          | ok bv =>
            rw [hcx, ha, hb] at hv
            obtain ⟨y, rfl⟩ :=
              Kernel.condAtom_eval hF hL hn hsc hP hfn hE hxq
                (hld.prefix hq) h.1.1 (SVal.eval_take_ok hcx)
            obtain ⟨ya, rfl⟩ :=
              Kernel.condAtom_eval hF hL hn hsc hP hfn hE hxq
                (hld.prefix hq) h.1.2 (SVal.eval_take_ok ha)
            obtain ⟨yb, rfl⟩ :=
              Kernel.condAtom_eval hF hL hn hsc hP hfn hE hxq
                (hld.prefix hq) h.2 (SVal.eval_take_ok hb)
            have hs : (Except.ok (if y.getLsbD 0 then Val.bits 1 ya else .bits 1 yb) :
                Except Fault Val) = .ok w := hv
            cases hl : y.getLsbD 0
            · simp only [hl, Bool.false_eq_true, ↓reduceIte, Except.ok.injEq] at hs
              exact ⟨yb, hs.symm⟩
            · simp only [hl, ↓reduceIte, Except.ok.injEq] at hs
              exact ⟨ya, hs.symm⟩
    · cases h

section

variable {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)

include hF hL hn hsc hP hfn hE

/-- **`Kernel.wordW_evalBelow` with no load read**, for every program, kernel and footprint of
`Kernel.wordW_evalBelow`'s premises, at `ld` false (`Kernel.wordW`, which reads no load), with no
premise on the loads, on all the nodes of the path's last block: an operand `Kernel.wordW` reads
at width `w` is a word of width `w` when it has a value there. The form for a caller that reads
no load. -/
theorem Kernel.wordW_eval_free :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      ∀ {v : SVal} {w : Nat} {x : Val},
      Kernel.wordW P fn fuel sc d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok x →
      ∃ b : BitVec w, x = .bits w b := by
  intro d l ds S ps hx v w x h hw
  exact Kernel.wordW_evalBelow hF hL hn hsc hP hfn hE d hx (fun h => absurd h Bool.false_ne_true)
    h (by rwa [List.take_length])

/-- **`Kernel.condAtom_eval` at a path with no integer load**, for every program, kernel and
footprint of `Kernel.condAtom_eval`'s premises but `Kernel.IntLoads`, at a path none of whose
blocks loads an integer (`hS`, `hps`: `Kernel.intLoadFree`; its held integer loads are then words
by `Kernel.IntLoads.of_free`): an operand `Kernel.condAtom` accepts is an `i1` word when it has a
value. The form for a caller without integer loads. -/
theorem Kernel.condAtom_eval_free {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hS : Kernel.intLoadFree fn S = true)
    (hps : ps.all (fun b => Kernel.intLoadFree fn b.2.2) = true) {c : SVal} {w : Val}
    (h : Kernel.condAtom P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true)
    (hw : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ b, w = .bits 1 b :=
  Kernel.condAtom_eval hF hL hn hsc hP hfn hE hx (Kernel.IntLoads.of_free hS hps) h hw

/-- **`Kernel.condDef_eval` at a path with no integer load**, for every program, kernel and
footprint of `Kernel.condDef_eval`'s premises but `Kernel.IntLoads`, at a path none of whose
blocks loads an integer (`hS`, `hps`: `Kernel.intLoadFree`; its held integer loads are then words
by `Kernel.IntLoads.of_free`): an operand `Kernel.condDef` accepts is an `i1` word when it has a
value. The form for a caller without integer loads. -/
theorem Kernel.condDef_eval_free {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hS : Kernel.intLoadFree fn S = true)
    (hps : ps.all (fun b => Kernel.intLoadFree fn b.2.2) = true) {c : SVal} {w : Val}
    (h : Kernel.condDef P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true)
    (hw : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ b, w = .bits 1 b :=
  Kernel.condDef_eval hF hL hn hsc hP hfn hE hx (Kernel.IntLoads.of_free hS hps) h hw

end

/-- **An integer node `Kernel.total` accepts evaluates on words of its width**, for every
valuation `V`, node values `vs`, width `w` and operands `a`, `b` whose values are words `x`, `y`
of width `w` (`Kernel.wordW_eval_free` gives it of each operand `Kernel.wordW` reads at `w` that
has a value): an integer operation with any flags whose divisor or shift amount `b` `Kernel.binOk`
accepts has a value (so the obligation `.ok` of the node holds: no division by 0); an `icmp` of
them has an `i1` word as its value (a branch on it is defined); and a `trunc`, `zext` or `sext`
of `a` to `w'` bits has a word of width `w'`. That the operands have values is not here: each is
a constant, a register of the block's entry valuation, or an earlier node (`Kernel.ordered`),
whose own obligation `.ok` the block's summary holds. -/
theorem Kernel.total_eval {V : Valuation} {vs : List (Except Fault Val)} {w : Nat} {a b : SVal}
    {x y : BitVec w} (ha : a.eval V vs = .ok (.bits w x)) (hb : b.eval V vs = .ok (.bits w y)) :
    (∀ op fl, Kernel.binOk op w b = true → ∃ v, (SNode.bin op fl w a b).eval V vs = .ok v) ∧
    (∀ p, ∃ c, (SNode.icmp p w a b).eval V vs = .ok (.bits 1 c)) ∧
    (∀ op w', op = .trunc ∨ op = .zext ∨ op = .sext →
      ∃ c, (SNode.cast op w' a).eval V vs = .ok (.bits w' c)) := by
  refine ⟨fun op fl hok => ?_, fun p => ?_, fun op w' hop => ?_⟩
  · have hy : ∀ k c, b = .int k c → y = BitVec.ofInt w c := by
      intro k c hbk
      subst hbk
      simp only [SVal.eval] at hb
      cases hb
      rfl
    obtain ⟨v, hv, -⟩ := Kernel.binOk_intBin (fl := fl) (a := x) hok hy
    exact ⟨v, by simp only [SNode.eval, ha, hb, lanes2]; exact hv⟩
  · simp [SNode.eval, ha, hb, bind, Except.bind, icmpV, lanes2, strict2, Val.ofBool, pure,
      Except.pure]
  · simp only [SNode.eval, ha, lanes]
    rcases hop with rfl | rfl | rfl <;> exact ⟨_, rfl⟩

/-- **The kinds of node whose value `Kernel.total_step` gives from its operands' values**: an
integer operation, an `icmp`, a cast, a minimum or maximum (`SNode.minmax`), a call
(`Kernel.total` accepts one of a special register,
`Kernel.sregOf`), a float literal and a constant (`SNode.constAt`). The other kinds that
`Kernel.total` accepts are not: a `getelementptr`'s value is its base's and index's
(`Kernel.Foot.Pre.gep_node`), a `load` and an `extractvalue` of a `load` read memory (the block's
`.mem` obligation does not check a load's access: `Kernel.Foot.ElemAt.load`,
`Kernel.copyLoad_start`), and a float operation's value is `Kernel.floatV_val`'s
(MojoProof/Kernels/FootHold.lean), on its loads' words. -/
def Kernel.stepKind : SNode → Bool
  | .bin .. | .icmp .. | .cast .. | .minmax .. | .call .. | .flit .. | .constAt .. => true
  | _ => false

/-- **The step of the induction over a block's nodes**: under the premises of
`Kernel.wordW_evalBelow` (a footprint `F` of the paths, a launch `L` it accepts, a thread number `n`
below the thread count, a valuation `V` of the program, the kernel and thread `n`'s environment
whose register of each integer scalar parameter holds a word of its width), for every path
`(l, ds, S) :: ps` whose blocks exit without `phi`s and node `j` of its last block's table of a
kind `Kernel.stepKind` takes that `Kernel.total` accepts: if each operand of the node
(`Kernel.totalOps`) has a value at the last block's entry valuation and node values
(`Valuation.lastWith false`, `vals`), the node has one there. An integer operation, `icmp` or
cast: `Kernel.wordW_eval_free` makes each operand a word of its width, `Kernel.binOkAt_intBin` and
`Kernel.total_eval` evaluate the node; a minimum or maximum, `intMinMax` on two words of one
width; a special register's call has its register's word
(`Kernel.sregOf_eval`, at the valid launch `Kernel.Foot.launch_valid` gives); a float literal,
the literal's value; a constant, `zeroinitializer` of a type `Kernel.zeroTy` accepts
(`Kernel.zeroTy_zero`), `undef` or `poison` filled at its type. -/
theorem Kernel.total_step {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {j : Nat} {nd : SNode}
    (hj : (V.lastWith false l S ps).2.2.nodes[j]? = some nd) (hk : Kernel.stepKind nd = true)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) = true)
    (hops : ∀ y ∈ Kernel.totalOps nd, ∃ v, y.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v) :
    ∃ v, nd.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v := by
  obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S ps
  have hnd : Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) =
      some ((((l, ds, S) :: ps).map (·.2.2)).reverse, nd) := by
    rw [hpre]
    cases fuel <;> simp [Kernel.nodeOf, Kernel.resolve, hj]
  have hw : ∀ {v : SVal} {w : Nat} {x : Val},
      Kernel.wordW P fn fuel sc 8 (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok x →
      ∃ b : BitVec w, x = .bits w b :=
    fun h1 h2 => Kernel.wordW_eval_free hF hL hn hsc hP hfn hE 8 hx h1 h2
  obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S ps
  unfold Kernel.total at ht
  rw [hnd] at ht
  cases nd with
  | bin op fl w a b =>
    simp only [Bool.and_eq_true, beq_iff_eq] at ht
    obtain ⟨⟨ha, hb⟩, hok⟩ := ht
    obtain ⟨xa, hxa⟩ := hops a (by simp [Kernel.totalOps])
    obtain ⟨xb, hxb⟩ := hops b (by simp [Kernel.totalOps])
    obtain ⟨ba, rfl⟩ := hw ha hxa
    obtain ⟨bb, rfl⟩ := hw hb hxb
    obtain ⟨v, hv, -⟩ := Kernel.binOkAt_intBin (fl := fl) hF hL hn hP hfn hE hx hok hxa hxb
    exact ⟨v, by simp only [SNode.eval, hxa, hxb, lanes2]; exact hv⟩
  | icmp p w a b =>
    simp only [Bool.and_eq_true, beq_iff_eq] at ht
    obtain ⟨ha, hb⟩ := ht
    obtain ⟨xa, hxa⟩ := hops a (by simp [Kernel.totalOps])
    obtain ⟨xb, hxb⟩ := hops b (by simp [Kernel.totalOps])
    obtain ⟨ba, rfl⟩ := hw ha hxa
    obtain ⟨bb, rfl⟩ := hw hb hxb
    obtain ⟨c, hc⟩ := (Kernel.total_eval hxa hxb).2.1 p
    exact ⟨_, hc⟩
  | cast op w a =>
    simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, Option.isSome_iff_exists] at ht
    obtain ⟨hop, w₀, ha⟩ := ht
    obtain ⟨xa, hxa⟩ := hops a (by simp [Kernel.totalOps])
    obtain ⟨ba, rfl⟩ := hw ha hxa
    obtain ⟨c, hc⟩ := (Kernel.total_eval hxa hxa).2.2 op w (by simpa only [or_assoc] using hop)
    exact ⟨_, hc⟩
  | minmax sg mx a b =>
    simp only [Bool.and_eq_true, beq_iff_eq, Option.isSome_iff_exists] at ht
    obtain ⟨⟨w, ha⟩, hab⟩ := ht
    obtain ⟨xa, hxa⟩ := hops a (by simp [Kernel.totalOps])
    obtain ⟨xb, hxb⟩ := hops b (by simp [Kernel.totalOps])
    obtain ⟨ba, rfl⟩ := hw ha hxa
    obtain ⟨bb, rfl⟩ := hw (hab ▸ ha) hxb
    exact ⟨.bits w (if (if sg then ba.slt bb else ba.ult bb) = mx then bb else ba), by
      simp [SNode.eval, hxa, hxb, intMinMax, strict2, bind, Except.bind, pure, Except.pure]⟩
  | call lbl pc =>
    obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
    obtain ⟨⟨r, a⟩, hs⟩ := Option.isSome_iff_exists.1 ht
    obtain ⟨c', lbl', pc', hn', hev⟩ := Kernel.sregOf_eval hs
    rw [hnd] at hn'
    cases hn'
    exact ⟨_, hev _ hv (by rw [k1]; exact hP) (by rw [k2]; exact hfn) (by rw [k1]; exact hE)⟩
  | flit ft lit =>
    simp only [SNode.eval]
    cases h : floatLit ft lit with
    | ok v => exact ⟨v, rfl⟩
    | error e => simp [h] at ht
  | constAt lbl pc i =>
    have hf : (V.lastWith false l S ps).1.fn = fn := k2.trans hfn
    simp only [Kernel.constAt] at ht
    simp only [SNode.eval, SNode.evalMore, Valuation.stmt, hf]
    rcases hst : fn.stmtAt lbl pc with _ | st
    · simp [hst] at ht
    · rcases hop : st.inst.operands[i]? with _ | ⟨t, x⟩
      · simp [hst, hop] at ht
      · cases x
        all_goals simp only [hst, hop] at ht ⊢
        all_goals first
          | exact absurd ht Bool.false_ne_true
          | exact ⟨_, rfl⟩
          | obtain ⟨v, hv⟩ := Option.isSome_iff_exists.1 (Kernel.zeroTy_zero
                (V.lastWith false l S ps).1.ctx.prog.layout ht)
            rw [hv]; exact ⟨v, rfl⟩
  | _ => simp [Kernel.stepKind] at hk

-- `Kernel.total_step` at 885abe4a: the integer operations, `icmp`s and casts.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {j : Nat} {nd : SNode}
    (hj : (V.lastWith false l S ps).2.2.nodes[j]? = some nd)
    (hk : (∃ op fl w a b, nd = .bin op fl w a b) ∨ (∃ p w a b, nd = .icmp p w a b) ∨
      ∃ op w a, nd = .cast op w a)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) = true)
    (hops : ∀ y ∈ Kernel.totalOps nd, ∃ v, y.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v) :
    ∃ v, nd.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v :=
  Kernel.total_step hF hL hn hsc hP hfn hE hx hj (by
    rcases hk with ⟨_, _, _, _, _, rfl⟩ | ⟨_, _, _, _, rfl⟩ | ⟨_, _, _, rfl⟩ <;> rfl) ht hops

/-- **The induction over a block's nodes**: under the premises of `Kernel.total_step`, for every
path `(l, ds, S) :: ps` whose blocks exit without `phi`s and whose last block's nodes read only
nodes before them (`Kernel.ordered`), and every list `J` of node numbers of its last block, each
of a kind `Kernel.stepKind` takes, accepted by `Kernel.total`, and each of whose operands
(`Kernel.totalOps`) is a node of `J` or has a value at the last block's entry valuation and node
values: every node of `J` has its value in the block's node values (`vals`). By strong induction
on the node's number: a node operand is before the node (`Kernel.ordered_lt`, through
`Kernel.totalOps_sublist`), `Kernel.total_step` gives the node's value, and it is the node's entry
(`Kernel.vals_ordered`). `J` needs only the nodes the operands reach, not every node before. -/
theorem Kernel.total_vals {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hord : Kernel.ordered (V.lastWith false l S ps).2.2 = true) {J : List Nat}
    (hJ : ∀ k ∈ J, ∃ nd, (V.lastWith false l S ps).2.2.nodes[k]? = some nd ∧
      Kernel.stepKind nd = true ∧
      Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse (.node k) = true ∧
      ∀ y ∈ Kernel.totalOps nd, (∃ k' ∈ J, y = .node k') ∨ ∃ v, y.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v) :
    ∀ k ∈ J, ∃ v, (vals (V.lastWith false l S ps).1
      (V.lastWith false l S ps).2.2.nodes)[k]? = some (.ok v) := by
  intro k
  induction k using Nat.strong_induction_on with
  | _ k ih =>
    intro hk
    obtain ⟨nd, hj, hs, ht, hops⟩ := hJ k hk
    obtain ⟨v, hv⟩ := Kernel.total_step hF hL hn hsc hP hfn hE hx hj hs ht fun y hy => by
      rcases hops y hy with ⟨k', hk', rfl⟩ | h
      · obtain ⟨v, hv⟩ :=
          ih k' (Kernel.ordered_lt hord hj ((Kernel.totalOps_sublist nd).subset hy)) hk'
        exact ⟨v, SVal.eval_node hv⟩
      · exact h
    exact ⟨v, (Kernel.vals_ordered hord hj).trans (congrArg some hv)⟩

-- `Kernel.total_step_vals` at 885abe4a (deleted, `Kernel.total_vals` at `J = [j]`): node `j`, an
-- integer one, with its value when its operands have theirs.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {j : Nat} {nd : SNode}
    (hj : (V.lastWith false l S ps).2.2.nodes[j]? = some nd)
    (hk : (∃ op fl w a b, nd = .bin op fl w a b) ∨ (∃ p w a b, nd = .icmp p w a b) ∨
      ∃ op w a, nd = .cast op w a)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) = true)
    (hord : Kernel.ordered (V.lastWith false l S ps).2.2 = true)
    (hops : ∀ y ∈ Kernel.totalOps nd, ∃ v, y.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v) :
    ∃ v, (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)[j]? =
      some (.ok v) :=
  Kernel.total_vals hF hL hn hsc hP hfn hE hx hord (J := [j]) (fun k hk' => by
    rw [List.mem_singleton] at hk'
    subst hk'
    refine ⟨nd, hj, ?_, ht, fun y hy => .inr (hops y hy)⟩
    rcases hk with ⟨_, _, _, _, _, rfl⟩ | ⟨_, _, _, _, rfl⟩ | ⟨_, _, _, rfl⟩ <;> rfl) j
    List.mem_cons_self

-- `Kernel.total_step_vals` at fea1c6ff (`Kernel.refs` renamed `Kernel.totalOps`): every node
-- before `j` with a value, and the operands that are no node with values.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {j : Nat} {nd : SNode}
    (hj : (V.lastWith false l S ps).2.2.nodes[j]? = some nd)
    (hk : (∃ op fl w a b, nd = .bin op fl w a b) ∨ (∃ p w a b, nd = .icmp p w a b) ∨
      ∃ op w a, nd = .cast op w a)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) = true)
    (hord : Kernel.ordered (V.lastWith false l S ps).2.2 = true)
    (hprev : ∀ k < j, ∃ v, (vals (V.lastWith false l S ps).1
      (V.lastWith false l S ps).2.2.nodes)[k]? = some (.ok v))
    (hreg : ∀ y ∈ Kernel.totalOps nd, (∀ k, y ≠ .node k) → ∃ v, y.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v) :
    ∃ v, (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)[j]? =
      some (.ok v) :=
  Kernel.total_vals hF hL hn hsc hP hfn hE hx hord (J := [j]) (fun k hk' => by
    rw [List.mem_singleton] at hk'
    subst hk'
    refine ⟨nd, hj, ?_, ht, fun y hy => .inr ?_⟩
    · rcases hk with ⟨_, _, _, _, _, rfl⟩ | ⟨_, _, _, _, rfl⟩ | ⟨_, _, _, rfl⟩ <;> rfl
    cases y with
    | node k =>
      obtain ⟨v, hv⟩ :=
        hprev k (Kernel.ordered_lt hord hj ((Kernel.totalOps_sublist nd).subset hy))
      exact ⟨v, SVal.eval_node hv⟩
    | _ => exact hreg _ hy (by simp)) j List.mem_cons_self

/-- **A load of a struct with a first field gives an aggregate with a first field**, for every
layout, memory, thread, address space, pair of a first field's type and the rest, pointer and
alignment: a `Mem.load` at `.struct (t :: ts)` that succeeds gives `.agg (x :: xs)`
(`Layout.decode`'s struct case, `Layout.decodeFields`). -/
theorem _root_.MojoProof.Sem.Mem.load_struct {l : Layout} {m : Mem} {w : Who} {a : Nat} {t : Ty}
    {ts : List Ty} {p : Ptr} {al : Option Nat} {u : Val}
    (h : m.load l w a (.struct (t :: ts)) p al = .ok u) : ∃ x xs, u = .agg (x :: xs) := by
  unfold Mem.load at h
  cases hc : m.check l w a p (l.stored (.struct (t :: ts))) al with
  | error e => simp [hc, bind, Except.bind] at h
  | ok bo =>
    obtain ⟨b, o⟩ := bo
    cases hd : l.decode (.struct (t :: ts)) (b.read o (l.stored (.struct (t :: ts)))) with
    | none => simp [hc, hd, bind, Except.bind, throw, throwThe, MonadExceptOf.throw] at h
    | some v =>
      simp only [hc, hd, bind, Except.bind, pure, Except.pure, Except.ok.injEq] at h
      subst h
      simp only [Layout.decode, Option.map_eq_some_iff] at hd
      obtain ⟨ys, hys, rfl⟩ := hd
      simp only [Layout.decodeFields] at hys
      obtain ⟨x, -, hx⟩ := Option.bind_eq_some_iff.1 hys
      obtain ⟨xs, -, hxs⟩ := Option.bind_eq_some_iff.1 hx
      cases hxs
      exact ⟨x, xs, rfl⟩

/-- **The value lemma of an `extractvalue` at index 0 of a struct load**, for every valuation,
node values, operands `a` and `p`, and statement `pc` of block `lbl` that loads a struct with a
first field (the `extractvalue`s `Kernel.total` accepts): when the load node of that statement
through `p` evaluates to `v` and `a` evaluates to `v` too, `v` is an aggregate with a first field
and `SNode.extract [0] a` evaluates to that field (`Mem.load_struct`). -/
theorem SNode.extract_load {V : Valuation} {vs : List (Except Fault Val)} {a p : SVal}
    {lbl pc : Nat} {d : Option Nat} {vol : Bool} {t : Ty} {ts : List Ty} {sp : Nat} {o : Value}
    {al : Option Nat} {md : List (String × Nat)} {v : Val}
    (hs : V.stmt lbl pc = some ⟨d, .load vol (.struct (t :: ts)) ⟨.ptr sp, o⟩ al, md⟩)
    (hl : (SNode.load lbl pc p).eval V vs = .ok v) (ha : a.eval V vs = .ok v) :
    ∃ x xs, v = .agg (x :: xs) ∧ (SNode.extract [0] a).eval V vs = .ok x := by
  simp only [SNode.eval, hs] at hl
  cases hp : p.eval V vs with
  | error e => simp [hp, bind, Except.bind] at hl
  | ok y =>
    cases hq : y.addr? with
    | error e => simp [hp, hq, bind, Except.bind] at hl
    | ok q =>
      cases hm : V.mem.load V.ctx.prog.layout V.ctx.who sp (.struct (t :: ts)) q
          (some (V.ctx.prog.layout.alignOf al (.struct (t :: ts)))) with
      | error e => simp [hp, hq, hm, bind, Except.bind] at hl
      | ok u =>
        have hu : u = v := by
          simp only [hp, hq, hm, bind, Except.bind, Bool.cond_eq_ite] at hl
          split at hl
          · cases hl
          · simpa [pure, Except.pure] using hl
        subst hu
        obtain ⟨x, xs, rfl⟩ := Mem.load_struct hm
        exact ⟨x, xs, rfl, by simp [SNode.eval, ha, bind, Except.bind, extractV, pure, Except.pure]⟩

/-- **A load's effect applies when its node evaluates**, for every valuation, node values,
statement, pointer operand `p` and memory: when the load node of statement `pc` of block `lbl`
through `p` has a value, the load effect (the access it logs, `SEff.apply`) succeeds on every
memory (`SEff.apply_load`: the pointer evaluates to a pointer). -/
theorem SEff.apply_of_load {V : Valuation} {vs : List (Except Fault Val)} {lbl pc : Nat}
    {p : SVal} {v : Val} (h : (SNode.load lbl pc p).eval V vs = .ok v) (m : Mem) :
    ∃ m', (SEff.load lbl pc p).apply V vs m = .ok m' := by
  simp only [SNode.eval] at h
  split at h
  · rename_i heq
    cases hp : p.eval V vs with
    | error e => simp [hp, bind, Except.bind] at h
    | ok y =>
      cases y with
      | ptr q => exact ⟨_, SEff.apply_load heq hp⟩
      | _ => simp [hp, bind, Except.bind, Val.addr?, throw, throwThe, MonadExceptOf.throw] at h
  · cases h

/-- **A run of loads whose nodes evaluate succeeds**, for every valuation, node values, list of
effects and memory: when each effect is a load whose node has a value, applying them in turn
from `m` (`SEff.run` from `V.mem`, the obligation `Cond.mem` of a block whose effects are
loads) succeeds (`SEff.apply_of_load`, by induction on the list). -/
theorem SEff.run_loads {V : Valuation} {vs : List (Except Fault Val)} :
    ∀ {es : List SEff}, (∀ e ∈ es, ∃ lbl pc p v, e = .load lbl pc p ∧
      (SNode.load lbl pc p).eval V vs = .ok v) →
      ∀ m, ∃ m', es.foldlM (SEff.apply V vs) m = .ok m'
  | [], _, m => ⟨m, rfl⟩
  | e :: es, h, m => by
    obtain ⟨lbl, pc, p, v, rfl, hv⟩ := h e List.mem_cons_self
    obtain ⟨m₁, h₁⟩ := SEff.apply_of_load hv m
    obtain ⟨m', h'⟩ := SEff.run_loads (fun e he => h e (List.mem_cons_of_mem _ he)) m₁
    exact ⟨m', by simp [List.foldlM_cons, h₁, bind, Except.bind, h']⟩

/-- **A store of data bytes keeps every block's data bytes**, for every layout `l`, memories `m`
and `m'`, thread `w`, address space `a`, type `t`, value `v`, pointer `p`, alignment and atomic
operation: if every byte of `l.encode t v` is a byte of data (`.byte`) and `m.store` gives `m'`,
then for every block `c` and size whose first `size` bytes are data in `m` (`Mem.DataBytes`), they
are data in `m'` (the stored bytes and the others, unchanged). -/
theorem _root_.MojoProof.Sem.Mem.store_dataBytes {l : Layout} {m m' : Mem} {w : Who} {a : Nat}
    {t : Ty} {v : Val} {p : Ptr} {al : Option Nat} {op : Option RmwOp}
    (hd : ∀ bs, l.encode t v = some bs → ∀ b ∈ bs, ∃ x, b = .byte x)
    (h : m.store l w a t v p al op = .ok m') {c size : Nat} (hm : m.DataBytes c size) :
    m'.DataBytes c size := by
  simp only [Mem.store] at h
  cases he : l.encode t v with
  | none => simp [he] at h
  | some bs =>
    simp only [he, bind, Except.bind] at h
    cases hw : m.write l w a p bs al with
    | error e => simp [hw] at h
    | ok m₁ =>
      simp only [hw, pure, Except.pure, Except.ok.injEq] at h
      subst h
      simp only [Mem.write, bind, Except.bind] at hw
      cases hc : m.check l w a p bs.length al with
      | error e => simp [hc] at hw
      | ok bo =>
        obtain ⟨b, o⟩ := bo
        simp only [hc] at hw
        split at hw
        · cases hw
        · simp only [pure, Except.pure, Except.ok.injEq] at hw
          subst hw
          obtain ⟨hb, -⟩ := Mem.check_inv hc
          obtain ⟨blk, hblk, hdat⟩ := hm
          simp only [Mem.DataBytes, Mem.log, Mem.set]
          by_cases hcp : c = p.block
          · subst hcp
            rw [hb] at hblk
            cases hblk
            refine ⟨b.put o bs, by simp, fun i hi => ?_⟩
            simp only [Block.put]
            by_cases hio : o ≤ i ∧ i < o + bs.length
            · have hmem : bs.getD (i - o) .poison ∈ bs := by
                rw [List.getD_eq_getElem _ _ (by obtain ⟨h1, h2⟩ := hio; omega)]
                exact List.getElem_mem _
              obtain ⟨x, hx⟩ := hd bs he _ hmem
              simp only [hio, and_self, ↓reduceIte, hx]
            · simp only [hio, ↓reduceIte]
              exact hdat i hi
          · exact ⟨blk, by simp [hcp, hblk], hdat⟩

/-- **A word stored at an integer or float type is stored as data bytes**, for every layout `l`,
type `t` an integer or float type, value `v` a word (`.bits`) and bytes `bs` that
`l.encode t v` gives: each byte of `bs` is a byte of data (`leBytes`). So a store of such a
value keeps the data bytes (`Mem.store_dataBytes`). -/
theorem Kernel.encode_word_data {l : Layout} {t : Ty} {v : Val} {bs : List MemByte}
    (ht : (∃ k, t = .int k) ∨ ∃ f, t = .fp f) (hv : ∃ k b, v = .bits k b)
    (h : l.encode t v = some bs) : ∀ x ∈ bs, ∃ y, x = .byte y := by
  obtain ⟨k, b, rfl⟩ := hv
  rcases ht with ⟨k', rfl⟩ | ⟨f, rfl⟩
  · simp only [Layout.encode] at h
    split at h
    · cases h
      intro x hx
      simp only [leBytes, List.mem_map, List.mem_range] at hx
      obtain ⟨i, -, rfl⟩ := hx
      exact ⟨_, rfl⟩
    · cases h
  · simp only [Layout.encode] at h
    split at h
    · cases h
      intro x hx
      simp only [leBytes, List.mem_map, List.mem_range] at hx
      obtain ⟨i, -, rfl⟩ := hx
      exact ⟨_, rfl⟩
    · cases h

/-- **Copies of a value that encodes encode**, for every layout `l`, type `t`, value `z` that
`l.encode t` encodes, stride `st` and count `n`: `l.encodeAll t` encodes `n` copies of `z`. -/
theorem _root_.MojoProof.Sem.Layout.encodeAll_replicate {l : Layout} {t : Ty} {z : Val}
    (h : (l.encode t z).isSome = true) (st : Nat) :
    ∀ n, (l.encodeAll t (List.replicate n z) st).isSome = true
  | 0 => by simp [Layout.encodeAll]
  | n + 1 => by
    obtain ⟨b, hb⟩ := Option.isSome_iff_exists.1 h
    obtain ⟨bs, hbs⟩ := Option.isSome_iff_exists.1
      (MojoProof.Sem.Layout.encodeAll_replicate h st n)
    simp [List.replicate_succ, Layout.encodeAll, hb, hbs]

/-- **The zero of a type the layout stores encodes at it**, for every layout `l` and type `t`
that `Kernel.zeroTy` accepts (an integer, float or pointer type, or a vector or an array of one)
and `l` stores (`Layout.encodes`): `l.zero t` gives a value that `l.encode t` encodes. -/
theorem Kernel.zero_encode (l : Layout) {t : Ty} (hz : Kernel.zeroTy t = true)
    (he : l.encodes t = true) : ((l.zero t).bind (l.encode t)).isSome = true := by
  have hs : ∀ s : Ty, s.scalar = true →
      ∃ z, l.zero s = some z ∧ (l.encode s z).isSome = true := by
    intro s hs
    match s, hs with
    | .int w, _ => exact ⟨.bits w 0, by simp [Layout.zero], by simp [Layout.encode]⟩
    | .fp f, _ => exact ⟨.bits f.fmt.bitWidth 0, by simp [Layout.zero], by simp [Layout.encode]⟩
    | .ptr _, _ => exact ⟨.ptr ⟨0, 0⟩, by simp [Layout.zero], by simp [Layout.encode]⟩
  match t, hz with
  | .int _, _ | .fp _, _ | .ptr _, _ => simp [Layout.zero, Layout.encode]
  | .vec n s, h =>
    have hsc : s.scalar = true := by cases s <;> simp_all [Kernel.zeroTy, Ty.scalar]
    obtain ⟨z, hz', hze⟩ := hs s hsc
    simp only [Layout.encodes, Bool.and_eq_true, beq_iff_eq] at he
    simp [Layout.zero, hz', Layout.encode, he, Layout.encodeAll_replicate hze]
  | .arr n s, h =>
    have hsc : s.scalar = true := by cases s <;> simp_all [Kernel.zeroTy, Ty.scalar]
    obtain ⟨z, hz', hze⟩ := hs s hsc
    simp [Layout.zero, hz', Layout.encode, Layout.encodeAll_replicate hze]

/-- **A zero `Kernel.zeroAt` accepts encodes at the store's type**, for every program `P`, kernel
`fn`, type `t` and operand `i` of statement `pc` of block `lbl` that `Kernel.zeroAt P fn t`
accepts: the operand is `zeroinitializer` of `t`, and the value `Layout.zero` gives `t` at `P`'s
layout encodes at `t` (`Kernel.zero_encode`). -/
theorem Kernel.zeroAt_encode {P : Program} {fn : Func} {t : Ty} {lbl pc i : Nat}
    (h : Kernel.zeroAt P fn t lbl pc i = true) :
    ∃ st, fn.stmtAt lbl pc = some st ∧ st.inst.operands[i]? = some ⟨t, .zero⟩ ∧
      ((P.layout.zero t).bind (P.layout.encode t)).isSome = true := by
  unfold Kernel.zeroAt at h
  rcases hst : fn.stmtAt lbl pc with _ | st
  · simp [hst] at h
  · rcases hop : st.inst.operands[i]? with _ | ⟨t', x⟩
    · simp [hst, hop] at h
    · cases x
      all_goals simp only [hst, hop, Bool.and_eq_true, decide_eq_true_eq] at h
      all_goals first
        | exact absurd h Bool.false_ne_true
        | obtain ⟨⟨rfl, hz⟩, he⟩ := h
          exact ⟨st, rfl, hop, Kernel.zero_encode _ hz he⟩

-- The deleted `Kernel.slt_sext_lt` had this statement: `Kernel.cmp_lt` at `slt` taken as true,
-- the count's word its sign extension (`Kernel.countParam_val`'s `sext` case).
example {w n : Nat} (cv : BitVec w) (hn : n < 2 ^ 63) (hc : cv.toNat < 2 ^ (w - 1))
    (h : (BitVec.ofNat 64 n).slt (cv.signExtend 64) = true) : n < cv.toNat := by
  have hm : cv.msb = false := by
    rw [BitVec.msb_eq_false_iff_two_mul_lt]
    cases w with
    | zero => simp at hc; omega
    | succ w =>
      rw [Nat.add_sub_cancel] at hc
      rw [Nat.pow_succ]
      omega
  refine Kernel.cmp_lt (p := .slt) (pol := true) (.inl rfl) hn ?_ h
  rw [BitVec.signExtend_eq_setWidth_of_msb_false hm, BitVec.toNat_setWidth]
  exact Nat.mod_le _ _

/-- **`Val.ofBool` is injective**: for every booleans `a` and `b`, `Val.ofBool a = Val.ofBool b`
gives `a = b`. -/
theorem Kernel.ofBool_inj {a b : Bool} (h : Val.ofBool a = Val.ofBool b) : a = b := by
  cases a <;> cases b <;> simp_all [Val.ofBool]

/-- **A parameter's word along a path**, for every kernel `fn`, fuel, valuation `V` and path
`(l, ds, S) :: ps` whose blocks exit without `phi`s: for an operand `v` of its last block that
`Kernel.paramWord` reads as the word parameter `q` of width `w`, if in `V` the registers naming
`q` (`Kernel.paramOf`) hold the word `cv` of `w` bits and `v` has value `u` at the entry
valuation and node values of the last block, `u` is that word (`Kernel.resolve_lastWith`). -/
theorem Kernel.paramWord_val {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal} {q w : Nat}
    (h : Kernel.paramWord fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (q, w))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    {u : Val} (hu : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok u) :
    u = .bits w cv := by
  unfold Kernel.paramWord at h
  split at h
  · rename_i r hres
    have hm := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
    simp only [hres] at hm
    rw [hu] at hm
    obtain ⟨q', hq', hqw⟩ := Option.bind_eq_some_iff.1 h
    split at hqw
    · rename_i a₀ a₁ w' hpq
      simp only [Option.some.injEq, Prod.mk.injEq] at hqw
      obtain ⟨rfl, rfl⟩ := hqw
      have hreg := hr r hq'
      simp only [Except.toOption] at hm
      rw [hreg] at hm
      cases hm
      rfl
    · cases hqw
  · cases h

/-- **A count operand's word is its parameter's**, for every kernel `fn`, fuel, valuation `V`
and path `(l, ds, S) :: ps` whose blocks exit without `phi`s: for an operand `b` of its last block
that `Kernel.countParam` reads at width `w₀` as the word parameter `q` of width `w`, if in `V` the
registers naming `q` (`Kernel.paramOf`) hold a word `cv` of `w` bits below `2 ^ (w - 1)` and `b`
has value `u` at the entry valuation and node values of the last block, `u` is `cv` set to `w₀`
bits (`BitVec.setWidth`): `cv` itself (`w = w₀`), or its `zext` or `sext` to `w₀` bits, which
`cv` below the sign bit makes its `setWidth` (`Kernel.paramWord_val`, `SNode.eval_cast_ok`). -/
theorem Kernel.countParam_eq {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {w₀ : Nat} {b : SVal}
    {q w : Nat}
    (h : Kernel.countParam fn fuel w₀ (((l, ds, S) :: ps).map (·.2.2)).reverse b = some (q, w))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) {u : Val}
    (hu : b.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok u) :
    u = .bits w₀ (cv.setWidth w₀) := by
  unfold Kernel.countParam at h
  split at h
  · rename_i ctx₂ op w₁ n hnd
    split_ifs at h with hc
    obtain ⟨hop, rfl⟩ := hc
    obtain ⟨qs, j, hq, hc₂, hv⟩ := Kernel.nodeOf_lastWith hx hnd hu
    obtain ⟨x, hnx, hcast⟩ := SNode.eval_cast_ok hv
    subst hc₂
    have hxq : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b' hb' =>
      hx b' (by
        rcases List.mem_cons.1 hb' with h' | h'
        · exact h' ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (hq.subset h'))
    have hxv := Kernel.paramWord_val hxq h hr hnx
    subst hxv
    simp only [lanes, intCast] at hcast
    rcases hop with rfl | rfl
    · have hm : cv.msb = false := by
        rw [BitVec.msb_eq_false_iff_two_mul_lt]
        cases w with
        | zero => simp at hb; omega
        | succ w =>
          rw [Nat.add_sub_cancel] at hb
          rw [Nat.pow_succ]
          omega
      simp only [pure, Except.pure, Except.ok.injEq] at hcast
      subst hcast
      rw [BitVec.signExtend_eq_setWidth_of_msb_false hm]
    · simp only [pure, Except.pure, Except.ok.injEq] at hcast
      subst hcast
      rfl
  · obtain ⟨hpw, hw⟩ := Option.filter_eq_some_iff.1 h
    simp only [decide_eq_true_eq] at hw
    subst hw
    rw [BitVec.setWidth_eq]
    exact Kernel.paramWord_val hx hpw hr hu

/-- **A count operand's word is at most its parameter's**, for every kernel, fuel, valuation and
path as in `Kernel.countParam_eq`: the operand's value is a word of `w₀` bits whose unsigned value
is at most `cv`'s (its `setWidth`, `Kernel.countParam_eq`). -/
theorem Kernel.countParam_val {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {w₀ : Nat} {b : SVal}
    {q w : Nat}
    (h : Kernel.countParam fn fuel w₀ (((l, ds, S) :: ps).map (·.2.2)).reverse b = some (q, w))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) {u : Val}
    (hu : b.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok u) :
    ∃ b' : BitVec w₀, u = .bits w₀ b' ∧ b'.toNat ≤ cv.toNat :=
  ⟨_, Kernel.countParam_eq hx h hr hb hu, by rw [BitVec.toNat_setWidth]; exact Nat.mod_le _ _⟩

/-- **The blocks of a shorter path exit without `phi`s**, for every block `(l, ds, S)` and lists
of blocks `ps` and `qs`: if the blocks of `(l, ds, S) :: ps` exit without `phi`s and `qs` is a
prefix of `ps`, so do those of `(l, ds, S) :: qs`. -/
theorem Kernel.noPhi_prefix {l : Nat} {ds : List Cond} {S : Summary}
    {ps qs : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) (hq : qs <+: ps) :
    ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
  hx b (by
    rcases List.mem_cons.1 hb with h | h
    · exact h ▸ List.mem_cons_self
    · exact List.mem_cons_of_mem _ (hq.subset h))

/-- **A guard bounds the value its operand has by its count**, for every kernel `fn`, fuel,
valuation `V`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and number `m`: for an
operand `y` of the last block of a prefix `(l, ds, S) :: ps₂` of key `k` (`Kernel.keyOf`) whose
every value at the entry valuation and node values of that block is the word of `m` of some width
`W` with `m` below `2 ^ (W - 1)`, and a condition `c` of the last block of a prefix
`(l, ds, S) :: ps₁` taken at the value `pol` that `Kernel.guardCount` reads as a comparison saying
an operand of key `k` is below the word parameter `q` of width `w` (as in `Kernel.guardCount_lt`):
if `c` is `pol` there, and in `V` the registers naming `q` (`Kernel.paramOf`) hold a word `cv` of
`w` bits below `2 ^ (w - 1)`, then `m` is below `cv`'s value. The operand compared has `y`'s value
(`Kernel.keyOf_lastWith`) and the count's word is at most the register's
(`Kernel.countParam_val`), so either reading gives `m` below it (`Kernel.cmp_lt`). -/
theorem Kernel.guardCount_val_lt {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps) {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k) {m : Nat}
    (hy : ∀ u, y.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
        ∃ W, m < 2 ^ (W - 1) ∧ u = .bits W (BitVec.ofNat W m))
    {c : SVal} {pol : Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) : m < cv.toNat := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := Kernel.noPhi_prefix hx
  unfold Kernel.guardCount at hg
  dsimp only at hg
  split at hg
  · rename_i ctx₁ pr w₀ x b hnd
    split at hg
    · rename_i hkx
      obtain ⟨hpol, hkx⟩ := hkx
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
      obtain ⟨b', rfl, hb'⟩ := Kernel.countParam_val (hxq (hq₁.trans h₁)) hg hr hb hbv
      simp only [icmpV, lanes2, strict2] at hcmp
      split at hcmp
      · rename_i hWw
        subst hWw
        simp only [pure, Except.pure, Except.ok.injEq, BitVec.cast_eq] at hcmp
        exact Kernel.cmp_lt (by simpa only [Bool.or_eq_true] using hpol) hW hb'
          (Kernel.ofBool_inj hcmp)
      · cases hcmp
    · cases hg
  · cases hg

/-- **A guard bounds the thread's cell by its count**, for every program `P`, kernel `fn`, list of
paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, thread
number `n` below the launch's thread count, fuel, valuation `V` of `P`, `fn` and thread `n`'s
environment, and path `(l, ds, S) :: ps` whose blocks exit without `phi`s: for an operand `y` of the
last block of a prefix `(l, ds, S) :: ps₂` that `Kernel.isGidxAny` reads as the global index, in 64
or in 32 bits, of key `k` (`Kernel.keyOf`), and a condition `c` of the last block of a prefix
`(l, ds, S) :: ps₁` taken at the value `pol` that `Kernel.guardCount` reads as a comparison saying
an operand of key `k` is below the word parameter `q` of width `w`, signed (`Kernel.ltPol`:
`icmp slt` taken as true, `icmp sge` as false) or unsigned (`Kernel.ultPol`: `icmp ult` taken as
true, `icmp uge` as false), at the comparison's width through `q` itself, its `sext` or its `zext`
(`Kernel.countParam`): if `c` is `pol` (`Val.ofBool pol`) at the entry valuation and node values of
that block, and in `V` the registers naming `q` (`Kernel.paramOf`) hold a word `cv` of `w` bits
below `2 ^ (w - 1)` (the start frame's, `Kernel.Foot.Pre.scalar_regs`), then thread `n`'s cell
(`Kernel.cellOf`, `n` for a kernel without a literal stride) is below `cv`'s value. The operand
compared has `y`'s value (`Kernel.keyOf_lastWith`), the cell's word of 64 or 32 bits below its sign
bit (`Kernel.isGidxAny_eval`), so `Kernel.guardCount_val_lt` gives the cell below the count. -/
theorem Kernel.guardCount_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) : Kernel.cellOf fn L n < cv.toNat :=
  Kernel.guardCount_val_lt hx h₁ h₂ hky
    (fun _ hu => Kernel.isGidxAny_eval hF hL hn (Kernel.noPhi_prefix hx h₂) hy hP hfn hE hu) hg
    hc hr hb

-- `Kernel.guardCount_lt`'s 7059b5af form: the 64-bit global index (`Kernel.isGidx`) and the
-- thread's number, which is at most its cell (`Kernel.Foot.le_cell`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) : n < cv.toNat :=
  lt_of_le_of_lt (Kernel.Foot.le_cell hF hL n)
    (Kernel.guardCount_lt hF hL hn hx h₁ h₂ hP hfn hE (Bool.or_eq_true_iff.2 (.inl hy)) hky hg hc hr
      hb)

-- The deleted `Kernel.slt_int_lt` had this statement: `Kernel.cmp_lt` at `slt` taken as true,
-- the literal's word below its sign bit.
example {n : Nat} {i : Int} (hn : n < 2 ^ 63) (h0 : 0 ≤ i) (hi : i.toNat < 2 ^ 63)
    (h : (BitVec.ofNat 64 n).slt (BitVec.ofInt 64 i) = true) : n < i.toNat :=
  Kernel.cmp_lt (p := .slt) (pol := true) (.inl rfl) hn (by rw [BitVec.toNat_ofInt]; omega) h

/-- **A literal guard bounds the value its operand has by the literal**, for every fuel,
valuation `V`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and number `m`: for
an operand `y` of the last block of a prefix `(l, ds, S) :: ps₂` of key `k` (`Kernel.keyOf`) whose
every value at the entry valuation and node values of that block is the word of `m` of some width
`W` with `m` below `2 ^ (W - 1)`, and a condition `c` of the last block of a prefix
`(l, ds, S) :: ps₁` taken at the value `pol` that `Kernel.guardConst` reads, at truncation width
`tw`, as a comparison, signed or unsigned, saying an operand of key `k` is below the literal `b`
of a width `w` (`Kernel.ltPol`, `Kernel.ultPol`), with `0 ≤ b < Kernel.countBound w tw`: if `c` is
`pol` (`Val.ofBool pol`) at the entry valuation and node values of that block, then `m` is below
`b`, and `b ≤ 2 ^ (t - 1)` for a truncation to `t` bits. The operand compared has `y`'s value
(`Kernel.keyOf_lastWith`), so the comparison has a value at `y`'s width only, where the literal's
word is the literal and either reading gives `m` below it (`Kernel.cmp_lt`). At the operand
`Kernel.isGidxAny` reads as the global index the number is the thread's cell
(`Kernel.isGidxAny_eval`); at an operand `Kernel.offOf` reads with the offset `c'`, the cell plus
`c'` (`Kernel.offOf_eval`). -/
theorem Kernel.guardConst_lt {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps) {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k) {m : Nat}
    (hy : ∀ u, y.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
        ∃ W, m < 2 ^ (W - 1) ∧ u = .bits W (BitVec.ofNat W m))
    {c : SVal} {pol : Bool} {tw : Option Nat} {b : Nat}
    (hg : Kernel.guardConst fuel tw k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some b)
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol)) :
    m < b ∧ ∀ t, tw = some t → b ≤ 2 ^ (t - 1) := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := Kernel.noPhi_prefix hx
  unfold Kernel.guardConst at hg
  dsimp only at hg
  split at hg
  · rename_i ctx₁ pr w₀ x w i hnd
    split_ifs at hg with hk
    cases hg
    obtain ⟨hpol, hkx, hi0, hib⟩ := hk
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
    simp only [SVal.eval] at hbv
    cases hbv
    simp only [icmpV, lanes2, strict2] at hcmp
    split at hcmp
    · rename_i hWw
      subst hWw
      simp only [pure, Except.pure, Except.ok.injEq, BitVec.cast_eq] at hcmp
      exact ⟨Kernel.cmp_lt (by simpa only [Bool.or_eq_true] using hpol) hW
        (by
          obtain ⟨m', rfl⟩ := Int.eq_ofNat_of_zero_le hi0
          rw [BitVec.ofInt_natCast, BitVec.toNat_ofNat, Int.toNat_natCast]
          exact Nat.mod_le _ _) (Kernel.ofBool_inj hcmp),
        (Kernel.countBound_lt hib).2⟩
    · cases hcmp
  · cases hg

-- `Kernel.guardConst_lt`'s 1c947a05 form, at the operand `Kernel.isGidxAny` reads as the global
-- index, in 64 or in 32 bits: thread `n`'s cell is below the literal (`Kernel.isGidxAny_eval`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {tw : Option Nat} {b : Nat}
    (hg : Kernel.guardConst fuel tw k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some b)
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol)) :
    Kernel.cellOf fn L n < b ∧ ∀ t, tw = some t → b ≤ 2 ^ (t - 1) :=
  Kernel.guardConst_lt (m := Kernel.cellOf fn L n) hx h₁ h₂ hky
    (fun _ hu => Kernel.isGidxAny_eval hF hL hn (Kernel.noPhi_prefix hx h₂) hy hP hfn hE hu) hg hc

-- `Kernel.guardConst_lt`'s 7059b5af form: the 64-bit global index (`Kernel.isGidx`) and the
-- thread's number, which is at most its cell (`Kernel.Foot.le_cell`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {pol : Bool} {tw : Option Nat} {b : Nat}
    (hg : Kernel.guardConst fuel tw k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c, pol) =
      some b)
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (Val.ofBool pol)) :
    n < b ∧ ∀ t, tw = some t → b ≤ 2 ^ (t - 1) :=
  (Kernel.guardConst_lt (m := Kernel.cellOf fn L n) hx h₁ h₂ hky
      (fun _ hu => Kernel.isGidxAny_eval hF hL hn (Kernel.noPhi_prefix hx h₂)
        (Bool.or_eq_true_iff.2 (.inl hy)) hP hfn hE hu) hg hc).imp_left
    (lt_of_le_of_lt (Kernel.Foot.le_cell hF hL n))

end MojoProof.Sym
