import MojoProof.Kernels.FootEval
import MojoProof.Kernels.FootTwoD
import MojoProof.Kernels.FootAt

/-!
# A two-dimensional cell `row * S + col` read off a kernel's paths

The index of a matrix kernel's access is the cell `row * S + col` of its thread
(`Sem.Kernel.cellXY`): the row the global index in `x`, the column the global index in `y`, and
the row stride `S` a literal of the kernel's IR. This module reads `S` from the paths (never a
number handed in) and proves what the reading means, for every program, kernel and valid launch:

* `Sym.Kernel.isGidxIn`: whether an operand is the 64-bit global index
  `zext ctaid.d * sext ntid.d + zext tid.d` of a dimension `d` (`Kernel.sregOf`), the IR of
  `block_idx.d * block_dim.d + thread_idx.d`; `Sym.Kernel.gidxAt`: that index at a width `w`,
  itself at 64 bits or its `trunc` to `w`.
* `Sym.Kernel.cellIn`: whether an operand is the `add` at a width `w` of the `mul` of the row
  (`gidxAt w .x`) by a positive literal `S` with `2 S < 2 ^ w`, and the column (`gidxAt w .y`);
  `some (S, w)` then. `Sym.Kernel.cellKey`: the 64-bit index of an access, that cell at 64 bits, or
  the `sext` or `zext` to 64 bits of that cell at its width (the build that computes the cell in
  32 bits). `Sym.Kernel.gepCell`: the cell of a pointer that is a `getelementptr` node.
* `Sym.Kernel.isGidxIn_eval`, `Sym.Kernel.gidxAt_eval`: along a path whose blocks exit without
  `phi`s, at every valuation of thread `n` of a valid launch `L`, the global index of `d` is the
  word of `L.index n d` at its width (each special register of `d` the thread's word of it,
  `Kernel.sregOf_eval`).
* `Sym.Kernel.cellIn_eval`, `Sym.Kernel.cellKey_eval`: the cell `cellKey` reads at `(S, w)` is the
  64-bit word of `Kernel.cellXY L S n` whenever `2 * Kernel.cellXY L S n < 2 ^ w`: the `mul` and
  the `add`, with any flags, and the casts keep the value (`intBin_mul_ofNat`, `intBin_add_ofNat`,
  `intCast_sext_ofNat`, `intCast_ofNat`).
* `Sym.Kernel.cellTest`: the launch test at a cell `(S, w)`, the two-dimensional test at row stride
  `S` (`Sem.Kernel.twoDAt`: every column below `S`) and `2 (grid.x block.x S) ≤ 2 ^ w`;
  `Sym.Kernel.cellTest_lt`: at a valid launch of it every thread's cell meets
  `Sym.Kernel.cellKey_eval`'s bound; `Sym.Kernel.cellKey_at`: at such a launch every thread's key
  operand is the word of its cell and distinct threads have distinct cells
  (`Sem.Kernel.cellXY_inj_at`).
* `Sym.Kernel.cellStore`: a store through a one-index `getelementptr` (`Kernel.gepOf`) on a
  buffer parameter's base (`Kernel.bufParam`) at an index whose cell `Kernel.cellKey` reads;
  `Sym.Kernel.cellStore_some` says what it checks, and `Sym.Kernel.cellStore_cell`: at a launch
  of the cell test, along a path, such a store's index is the i64 word of its thread's cell.

MojoProofTest/FootCell.lean reads `(50257, 32)` at the store of the naive matrix product (the
cell computed in 32 bits) and refuses its loads' indices, which add the loop's counter. What is
not here: the extent of a buffer written at such cells (the row's bound from the kernel's guard),
a footprint keyed by the cell, and the theorem to `Kernel.Safe` through it.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **Whether an operand is the 64-bit global index of a dimension along a path**, for program
`P`, kernel `fn`, fuel, the block heading `ctx`, dimension `d` and operand `v`: `v`'s node is the
64-bit `add`, with every flag, of the 64-bit `mul` of the `zext` of `ctaid` at `d` by the `sext`
of `ntid` at `d`, and the `zext` of `tid` at `d` (`Kernel.sregOf`), each to 64 bits: the IR of
`block_idx.d * block_dim.d + thread_idx.d`, in that order of operands. -/
def Kernel.isGidxIn (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (d : Dim)
    (v : SVal) : Bool :=
  match Kernel.nodeOf fuel ctx v with
  | some (c₁, .bin .add _ 64 p t) =>
    (match Kernel.nodeOf fuel c₁ p with
      | some (c₂, .bin .mul _ 64 b k) =>
        (match Kernel.nodeOf fuel c₂ b with
          | some (c₃, .cast .zext 64 b') => Kernel.sregOf P fn fuel c₃ b' == some (.ctaid, d)
          | _ => false) &&
        (match Kernel.nodeOf fuel c₂ k with
          | some (c₄, .cast .sext 64 k') => Kernel.sregOf P fn fuel c₄ k' == some (.ntid, d)
          | _ => false)
      | _ => false) &&
    (match Kernel.nodeOf fuel c₁ t with
      | some (c₅, .cast .zext 64 t') => Kernel.sregOf P fn fuel c₅ t' == some (.tid, d)
      | _ => false)
  | _ => false

/-- **Whether an operand is the global index of a dimension at a width**, for program `P`, kernel
`fn`, fuel, the block heading `ctx`, width `w`, dimension `d` and operand `v`: at `w = 64`, `v` is
the 64-bit global index of `d` (`Kernel.isGidxIn`); at every `w`, `v`'s node may be the `trunc`
to `w` bits of it. -/
def Kernel.gidxAt (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (w : Nat)
    (d : Dim) (v : SVal) : Bool :=
  w == 64 && Kernel.isGidxIn P fn fuel ctx d v || match Kernel.nodeOf fuel ctx v with
  | some (c, .cast .trunc w' u) => w' == w && Kernel.isGidxIn P fn fuel c d u
  | _ => false

/-- **The two-dimensional cell of an operand and its width**, for program `P`, kernel `fn`, fuel,
the block heading `ctx` and operand `v`: `some (S, w)` when `v`'s node is the `add` at width `w`,
with every flag, of the `mul` at width `w`, with every flag, of the row (the global index of `x`
at width `w`, `Kernel.gidxAt`) by the literal `S` at width `w`, positive with `2 S < 2 ^ w`, and
the column (the global index of `y` at width `w`); `some (1, w)` when the `add`'s first operand is
the row itself (the `mul` by a row stride 1 folded away) and `2 < 2 ^ w`; `none` otherwise. `S`
is read from the IR. -/
def Kernel.cellIn (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option (Nat × Nat) :=
  match Kernel.nodeOf fuel ctx v with
  | some (c₁, .bin .add _ w a col) => match Kernel.nodeOf fuel c₁ a with
    | some (c₂, .bin .mul _ w' row (.int w'' s)) =>
      if w' == w && w'' == w && decide (0 < s) && decide (2 * s.toNat < 2 ^ w) &&
          Kernel.gidxAt P fn fuel c₂ w .x row && Kernel.gidxAt P fn fuel c₁ w .y col
      then some (s.toNat, w) else none
    | _ => if decide (2 < 2 ^ w) && Kernel.gidxAt P fn fuel c₁ w .x a &&
        Kernel.gidxAt P fn fuel c₁ w .y col then some (1, w) else none
  | _ => none

/-- **The two-dimensional cell of a 64-bit index**, for program `P`, kernel `fn`, fuel, the block
heading `ctx` and operand `v`: the cell `(S, w)` (`Kernel.cellIn`) of the operand of `v`'s node
when that node is a `sext` or a `zext` to 64 bits, else `v`'s own cell when it is computed at
64 bits; `none` otherwise. -/
def Kernel.cellKey (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option (Nat × Nat) :=
  match Kernel.nodeOf fuel ctx v with
  | some (c, .cast .sext 64 a) => Kernel.cellIn P fn fuel c a
  | some (c, .cast .zext 64 a) => Kernel.cellIn P fn fuel c a
  | _ => match Kernel.cellIn P fn fuel ctx v with
    | some (S, 64) => some (S, 64)
    | _ => none

/-- **The two-dimensional cell of a pointer**, for program `P`, kernel `fn`, fuel, the block
heading `ctx` and pointer operand `p`: when `p`'s node is a `getelementptr` node, the cell
(`Kernel.cellKey`) of its index, in the context of the node; `none` otherwise. -/
def Kernel.gepCell (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (p : SVal) :
    Option (Nat × Nat) :=
  match Kernel.nodeOf fuel ctx p with
  | some (c, .gep _ _ _ idx) => Kernel.cellKey P fn fuel c idx
  | _ => none

/-- **The 64-bit global index of a dimension along a path is the thread's index**, for every
program `P`, kernel `fn`, valid launch `L`, thread number `n` (below the thread count or not),
fuel, valuation `V` of `P`, `fn` and thread `n`'s environment, path `(l, ds, S) :: ps` whose
blocks exit without `phi`s, dimension `d` and operand `v` of its last block that
`Kernel.isGidxIn` reads as the global index of `d`: if `v` has a value at the entry valuation and
node values of the path's last block, it is the i64 word of `L.index n d`. The nodes are followed
by `Kernel.nodeOf_lastWith`, the special registers by `Kernel.sregOf_eval`, and the casts,
the `mul` and the `add`, with any flags, by `Launch.index_ops`. On every valuation, not only
along a run, and at every launch shape. -/
theorem Kernel.isGidxIn_eval {P : Program} {fn : Func} {L : Launch} (hv : L.Valid) {n : Nat}
    {fuel : Nat} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {d : Dim} {v : SVal}
    (h : Kernel.isGidxIn P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse d v = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    w = .bits 64 (BitVec.ofNat 64 (L.index n d)) := by
  have leaf : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ {u : SVal} {r : SReg} {x : Val},
      (Kernel.sregOf P fn fuel (((l, ds, S) :: qs).map (·.2.2)).reverse u == some (r, d)) =
        true →
      u.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok x →
      x = .bits 32 (BitVec.ofNat 32 ((L.env n).sreg r d)) := fun hq _ _ _ hs hu => by
    obtain ⟨c', lbl, pc, hnd, hev⟩ := Kernel.sregOf_eval (beq_iff_eq.1 hs)
    obtain ⟨qs', j, -, -, hnd'⟩ := Kernel.nodeOf_lastWith (Kernel.noPhi_prefix hx hq) hnd hu
    obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S qs'
    rw [hev _ hv (by rw [k1]; exact hP) (by rw [k2]; exact hfn) (by rw [k1]; exact hE)] at hnd'
    cases hnd'
    rfl
  unfold Kernel.isGidxIn at h
  split at h
  next c₁ fl₁ p t h1 =>
    rw [Bool.and_eq_true] at h
    obtain ⟨hp, ht⟩ := h
    obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
    obtain ⟨x, y, hpx, hty, hxy⟩ := SNode.eval_bin_ok hv₁
    subst hc₁
    split at hp
    next c₂ fl₂ b k h2 =>
      rw [Bool.and_eq_true] at hp
      obtain ⟨hb', hk'⟩ := hp
      obtain ⟨q₂, j₂, hq₂, hc₂, hv₂⟩ := Kernel.nodeOf_lastWith (Kernel.noPhi_prefix hx hq₁) h2 hpx
      obtain ⟨x₁, y₁, hbx, hky, hxy₁⟩ := SNode.eval_bin_ok hv₂
      subst hc₂
      split at hb'
      next c₃ b'' h3 =>
        obtain ⟨q₃, j₃, hq₃, hc₃, hv₃⟩ :=
          Kernel.nodeOf_lastWith (Kernel.noPhi_prefix hx (hq₂.trans hq₁)) h3 hbx
        obtain ⟨x₂, hb'x, hx₂⟩ := SNode.eval_cast_ok hv₃
        subst hc₃
        have e₂ := leaf (hq₃.trans (hq₂.trans hq₁)) hb' hb'x
        split at hk'
        next c₄ k'' h4 =>
          obtain ⟨q₄, j₄, hq₄, hc₄, hv₄⟩ :=
            Kernel.nodeOf_lastWith (Kernel.noPhi_prefix hx (hq₂.trans hq₁)) h4 hky
          obtain ⟨y₂, hk'y, hy₂⟩ := SNode.eval_cast_ok hv₄
          subst hc₄
          have e₄ := leaf (hq₄.trans (hq₂.trans hq₁)) hk' hk'y
          split at ht
          next c₅ t' h5 =>
            obtain ⟨q₅, j₅, hq₅, hc₅, hv₅⟩ :=
              Kernel.nodeOf_lastWith (Kernel.noPhi_prefix hx hq₁) h5 hty
            obtain ⟨z, ht'z, hz⟩ := SNode.eval_cast_ok hv₅
            subst hc₅
            have e₅ := leaf (hq₅.trans hq₁) ht ht'z
            obtain ⟨htt, hcc, hkk, hmul, hadd⟩ := Launch.index_ops hv n d fl₂ fl₁
            subst e₂ e₄ e₅
            simp only [lanes] at hx₂ hy₂ hz
            rw [hcc] at hx₂
            rw [hkk] at hy₂
            rw [htt] at hz
            cases hx₂
            cases hy₂
            cases hz
            simp only [lanes2] at hxy₁
            rw [hmul] at hxy₁
            cases hxy₁
            simp only [lanes2] at hxy
            rw [hadd] at hxy
            cases hxy
            rfl
          next => exact absurd ht Bool.false_ne_true
        next => exact absurd hk' Bool.false_ne_true
      next => exact absurd hb' Bool.false_ne_true
    next => exact absurd hp Bool.false_ne_true
  next => exact absurd h Bool.false_ne_true

/-- **The global index of a dimension at a width along a path is the thread's index**, for every
program `P`, kernel `fn`, valid launch `L`, thread number `n`, fuel, valuation `V` of `P`, `fn`
and thread `n`'s environment, path `(l, ds, S) :: ps` whose blocks exit without `phi`s, width
`w`, dimension `d` and operand `v` of its last block that `Kernel.gidxAt` reads at `w` and `d`: if
`v` has a value at the entry valuation and node values of the path's last block, it is the word
of `L.index n d` at width `w` (`Kernel.isGidxIn_eval`; the `trunc` keeps the index's low `w`
bits, `intCast_ofNat`, the index being below `2 ^ 42`, `Launch.index_lt`). On every valuation. -/
theorem Kernel.gidxAt_eval {P : Program} {fn : Func} {L : Launch} (hv : L.Valid) {n : Nat}
    {fuel : Nat} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {w : Nat} {d : Dim}
    {v : SVal} (h : Kernel.gidxAt P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse w d v = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {x : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok x) :
    x = .bits w (BitVec.ofNat w (L.index n d)) := by
  unfold Kernel.gidxAt at h
  rw [Bool.or_eq_true] at h
  rcases h with h | h
  · rw [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨rfl, h⟩ := h
    exact Kernel.isGidxIn_eval hv hx h hP hfn hE hw
  · split at h
    next c w' u h1 =>
      rw [Bool.and_eq_true, beq_iff_eq] at h
      obtain ⟨rfl, h⟩ := h
      obtain ⟨q, j, hq, hc, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
      obtain ⟨y, huy, hy⟩ := SNode.eval_cast_ok hv₁
      subst hc
      have e := Kernel.isGidxIn_eval hv (Kernel.noPhi_prefix hx hq) h hP hfn hE huy
      subst e
      have hk : L.index n d < 2 ^ 64 :=
        Nat.lt_trans (Launch.index_lt hv n d) (by norm_num)
      simp only [lanes] at hy
      rw [intCast_ofNat (.inl rfl) w' hk] at hy
      cases hy
      rfl
    next => exact absurd h Bool.false_ne_true

/-- **The cell `Kernel.cellIn` reads is the thread's cell**, for every program `P`, kernel `fn`,
valid launch `L`, thread number `n`, fuel, valuation `V` of `P`, `fn` and thread `n`'s
environment, path `(l, ds, S₀) :: ps` whose blocks exit without `phi`s and operand `v` of its last
block that `Kernel.cellIn` reads as the cell at row stride `S` and width `w`: when
`2 * Kernel.cellXY L S n < 2 ^ w`, if `v` has a value at the entry valuation and node values of
the path's last block, it is the word of `Kernel.cellXY L S n` at width `w`. The row and column
by `Kernel.gidxAt_eval`, the literal by its value, and the `mul` and the `add`, with any flags,
by `intBin_mul_ofNat` and `intBin_add_ofNat` (the row is at most the product, `S` being
positive, and both are at most the cell); at row stride 1 the `add` of the row and the column
alone. On every valuation. -/
theorem Kernel.cellIn_eval {P : Program} {fn : Func} {L : Launch} (hv : L.Valid) {n : Nat}
    {fuel : Nat} {V : Valuation} {l : Nat} {ds : List Cond} {S₀ : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S₀) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal} {S w : Nat}
    (h : Kernel.cellIn P fn fuel (((l, ds, S₀) :: ps).map (·.2.2)).reverse v = some (S, w))
    (hc : 2 * Kernel.cellXY L S n < 2 ^ w)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {x : Val}
    (hw : v.eval (V.lastWith false l S₀ ps).1
      (vals (V.lastWith false l S₀ ps).1 (V.lastWith false l S₀ ps).2.2.nodes) = .ok x) :
    x = .bits w (BitVec.ofNat w (Kernel.cellXY L S n)) := by
  unfold Kernel.cellIn at h
  split at h
  next c₁ fl₁ w₁ a col h1 =>
    split at h
    next c₂ fl₂ w₂ row w₃ s h2 =>
      split at h
      next hcd =>
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at hcd
        obtain ⟨⟨⟨⟨⟨rfl, rfl⟩, hs0⟩, hs2⟩, hrow⟩, hcol⟩ := hcd
        obtain ⟨k, rfl⟩ := Int.eq_ofNat_of_zero_le (le_of_lt hs0)
        have hk : (k : Int).toNat = k := by simp
        rw [hk] at hs2 hc ⊢
        have hk0 : 0 < k := by omega
        obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
        obtain ⟨x₁, y₁, hax, hcy, hxy⟩ := SNode.eval_bin_ok hv₁
        subst hc₁
        obtain ⟨q₂, j₂, hq₂, hc₂, hv₂⟩ :=
          Kernel.nodeOf_lastWith (Kernel.noPhi_prefix hx hq₁) h2 hax
        obtain ⟨x₂, y₂, hrx, hsy, hxy₂⟩ := SNode.eval_bin_ok hv₂
        subst hc₂
        have er := Kernel.gidxAt_eval hv (Kernel.noPhi_prefix hx (hq₂.trans hq₁)) hrow hP hfn hE
          hrx
        have ec := Kernel.gidxAt_eval hv (Kernel.noPhi_prefix hx hq₁) hcol hP hfn hE hcy
        simp only [SVal.eval, BitVec.ofInt_natCast] at hsy
        cases hsy
        subst er ec
        have hxk : L.index n .x ≤ L.index n .x * k := Nat.le_mul_of_pos_right _ hk0
        simp only [Kernel.cellXY] at hc ⊢
        simp only [lanes2] at hxy₂
        rw [intBin_mul_ofNat (a := L.index n .x) (b := k) fl₂ (by omega) hs2 (by omega)] at hxy₂
        cases hxy₂
        simp only [lanes2] at hxy
        rw [intBin_add_ofNat fl₁ hc] at hxy
        cases hxy
        rfl
      next => cases h
    next =>
      split at h
      next hcd =>
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        simp only [Bool.and_eq_true, decide_eq_true_eq] at hcd
        obtain ⟨⟨-, hrow⟩, hcol⟩ := hcd
        obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
        obtain ⟨x₁, y₁, hax, hcy, hxy⟩ := SNode.eval_bin_ok hv₁
        subst hc₁
        have er := Kernel.gidxAt_eval hv (Kernel.noPhi_prefix hx hq₁) hrow hP hfn hE hax
        have ec := Kernel.gidxAt_eval hv (Kernel.noPhi_prefix hx hq₁) hcol hP hfn hE hcy
        subst er ec
        simp only [Kernel.cellXY, Nat.mul_one] at hc ⊢
        simp only [lanes2] at hxy
        rw [intBin_add_ofNat fl₁ hc] at hxy
        cases hxy
        rfl
      next => cases h
  next => cases h

/-- **The cell `Kernel.cellKey` reads is the thread's cell, as a 64-bit index**, for every
program `P`, kernel `fn`, valid launch `L`, thread number `n`, fuel, valuation `V` of `P`, `fn`
and thread `n`'s environment, path `(l, ds, S₀) :: ps` whose blocks exit without `phi`s and
operand `v` of its last block that `Kernel.cellKey` reads at `(S, w)`: when
`2 * Kernel.cellXY L S n < 2 ^ w`, if `v` has a value at the entry valuation and node values of
the path's last block, it is the i64 word of `Kernel.cellXY L S n` (`Kernel.cellIn_eval`; the
`sext` and the `zext` keep it, `intCast_sext_ofNat`, `intCast_ofNat`). On every valuation. -/
theorem Kernel.cellKey_eval {P : Program} {fn : Func} {L : Launch} (hv : L.Valid) {n : Nat}
    {fuel : Nat} {V : Valuation} {l : Nat} {ds : List Cond} {S₀ : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S₀) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal} {S w : Nat}
    (h : Kernel.cellKey P fn fuel (((l, ds, S₀) :: ps).map (·.2.2)).reverse v = some (S, w))
    (hc : 2 * Kernel.cellXY L S n < 2 ^ w)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {x : Val}
    (hw : v.eval (V.lastWith false l S₀ ps).1
      (vals (V.lastWith false l S₀ ps).1 (V.lastWith false l S₀ ps).2.2.nodes) = .ok x) :
    x = .bits 64 (BitVec.ofNat 64 (Kernel.cellXY L S n)) := by
  unfold Kernel.cellKey at h
  split at h
  next c a h1 =>
    obtain ⟨q, j, hq, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
    obtain ⟨y, hay, hy⟩ := SNode.eval_cast_ok hv₁
    subst hc₁
    have e := Kernel.cellIn_eval hv (Kernel.noPhi_prefix hx hq) h hc hP hfn hE hay
    subst e
    simp only [lanes] at hy
    rw [intCast_sext_ofNat 64 hc] at hy
    cases hy
    rfl
  next c a h1 =>
    obtain ⟨q, j, hq, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
    obtain ⟨y, hay, hy⟩ := SNode.eval_cast_ok hv₁
    subst hc₁
    have e := Kernel.cellIn_eval hv (Kernel.noPhi_prefix hx hq) h hc hP hfn hE hay
    subst e
    simp only [lanes] at hy
    rw [intCast_ofNat (.inr rfl) 64 (by omega)] at hy
    cases hy
    rfl
  next =>
    split at h
    next S' h2 =>
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact Kernel.cellIn_eval hv hx h2 hc hP hfn hE hw
    next => cases h

/-- **The launch test of a two-dimensional cell**, at row stride `S` and width `w`: the
two-dimensional test at row stride `S` (`Kernel.twoDAt`: side 1 in `z`, every column below `S`)
and twice the rows' extent times `S` at most `2 ^ w`, so that every thread's cell, below that
extent times `S`, meets `Kernel.cellKey_eval`'s bound (`Kernel.cellTest_lt`). -/
def Kernel.cellTest (S w : Nat) (L : Launch) : Bool :=
  Kernel.twoDAt S L && decide (2 * (L.grid .x * L.block .x * S) ≤ 2 ^ w)

/-- **At a launch of the cell test every thread's cell is in bounds**, for every row stride `S`,
width `w`, valid launch `L` with `Kernel.cellTest S w L` and thread number `n`:
`2 * Kernel.cellXY L S n < 2 ^ w` (`Kernel.cellXY_lt_at`). -/
theorem Kernel.cellTest_lt {S w : Nat} {L : Launch} (hv : L.Valid)
    (h : Kernel.cellTest S w L = true) (n : Nat) : 2 * Kernel.cellXY L S n < 2 ^ w := by
  simp only [Kernel.cellTest, Bool.and_eq_true, decide_eq_true_eq] at h
  have := Kernel.cellXY_lt_at hv h.1 n
  omega

/-- **At a launch of the cell test the key of each thread is its own cell**, for every program
`P`, kernel `fn`, fuel, path `(l, ds, S₀) :: ps` whose blocks exit without `phi`s, operand `v`
of its last block that `Kernel.cellKey` reads at `(S, w)` (`S` read from the IR) and valid launch
`L` with `Kernel.cellTest S w L`: for every thread `n` and valuation `V` of `P`, `fn` and thread
`n`'s environment, if `v` has a value at the entry valuation and node values of the path's last
block it is the i64 word of `Kernel.cellXY L S n` (`Kernel.cellKey_eval`, `Kernel.cellTest_lt`),
and the cells of distinct threads below the thread count are distinct (`Kernel.cellXY_inj_at`).
For all programs. -/
theorem Kernel.cellKey_at {P : Program} {fn : Func} {fuel : Nat} {l : Nat} {ds : List Cond}
    {S₀ : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S₀) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal} {S w : Nat}
    (h : Kernel.cellKey P fn fuel (((l, ds, S₀) :: ps).map (·.2.2)).reverse v = some (S, w))
    {L : Launch} (hv : L.Valid) (hL : Kernel.cellTest S w L = true) :
    (∀ n (V : Valuation) (x : Val), V.ctx.prog = P → V.fn = fn → V.ctx.env = L.env n →
      v.eval (V.lastWith false l S₀ ps).1
        (vals (V.lastWith false l S₀ ps).1 (V.lastWith false l S₀ ps).2.2.nodes) = .ok x →
      x = .bits 64 (BitVec.ofNat 64 (Kernel.cellXY L S n))) ∧
    Function.Injective fun t : {n // n < volume L.grid * volume L.block} =>
      Kernel.cellXY L S t.1 := by
  have h2 : Kernel.twoDAt S L = true := by
    simp only [Kernel.cellTest, Bool.and_eq_true] at hL
    exact hL.1
  exact ⟨fun n _ _ hP hfn hE hw =>
    Kernel.cellKey_eval hv hx h (Kernel.cellTest_lt hv hL n) hP hfn hE hw,
    Kernel.cellXY_inj_at hv h2⟩

/-- **A store at a two-dimensional cell**, for program `P`, kernel `fn`, fuel and the block
heading `ctx`: for a non-volatile `store` at its statement, of type `t` through a pointer of
space `sp` at alignment `al`, when `Kernel.gepOf` reads the pointer (`Kernel.accOf`'s checks on
the space, the type, the alignment and the one-index `getelementptr`) on a base that
`Kernel.bufParam` reads as parameter `i`'s at an index whose cell `Kernel.cellKey` reads as
`(S, w)`: `some (i, S, w, size)`, `size` the stored size of `t`; `none` for every other effect.
Its theorems are `Kernel.cellStore_some` and `Kernel.cellStore_cell`. -/
def Kernel.cellStore (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) :
    SEff → Option (Nat × Nat × Nat × Nat)
  | .store lbl pc _ p => match fn.stmtAt lbl pc with
    | some ⟨_, .store false ⟨t, _⟩ (.mk (.ptr sp) _) al, _⟩ => do
      let (ctx₁, _, _, base, idx, _, size, _) ← Kernel.gepOf P fn fuel ctx t sp al p
      let i ← Kernel.bufParam P.layout fn fuel ctx₁ base
      let (S, w) ← Kernel.cellKey P fn fuel ctx₁ idx
      some (i, S, w, size)
    | _ => none
  | _ => none

/-- **What `Kernel.cellStore` reads**, for every program `P`, kernel `fn`, fuel, context `ctx`
and effect `e` it reads as `(i, S, w, size)`: `e` is the `store` at position `pc` of block `lbl`
of `v` through `p`, whose statement is a non-volatile store of type `t` through a pointer of space
`sp` at alignment `al`; `Kernel.gepOf` reads `p` as the `getelementptr` on `base` at `idx` in the
block heading `ctx₁`, with element size `size`; `Kernel.bufParam` reads `base` as parameter `i`'s
and `Kernel.cellKey` reads `idx` as the cell `(S, w)`. -/
theorem Kernel.cellStore_some {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {e : SEff} {i S w size : Nat} (h : Kernel.cellStore P fn fuel ctx e = some (i, S, w, size)) :
    ∃ lbl pc v p d t tv sp pv al md ctx₁ glbl gpc base idx src a,
      e = .store lbl pc v p ∧
      fn.stmtAt lbl pc = some ⟨d, .store false ⟨t, tv⟩ (.mk (.ptr sp) pv) al, md⟩ ∧
      Kernel.gepOf P fn fuel ctx t sp al p = some (ctx₁, glbl, gpc, base, idx, src, size, a) ∧
      Kernel.bufParam P.layout fn fuel ctx₁ base = some i ∧
      Kernel.cellKey P fn fuel ctx₁ idx = some (S, w) := by
  cases e with
  | store lbl pc v p =>
    simp only [Kernel.cellStore] at h
    split at h
    next d t tv sp pv al md hs =>
      simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
      obtain ⟨⟨ctx₁, glbl, gpc, base, idx, src, size', a⟩, hg, h⟩ := h
      simp only at h
      obtain ⟨i', hb, ⟨S', w'⟩, hc, he⟩ := h
      simp only [Option.some.injEq, Prod.mk.injEq] at he
      obtain ⟨rfl, rfl, rfl, rfl⟩ := he
      exact ⟨lbl, pc, v, p, d, t, tv, sp, pv, al, md, ctx₁, glbl, gpc, base, idx, src, a, rfl, hs,
        hg, hb, hc⟩
    next => cases h
  | load => simp [Kernel.cellStore] at h
  | alloca => simp [Kernel.cellStore] at h
  | live => simp [Kernel.cellStore] at h

/-- **A store at a two-dimensional cell writes the thread's cell of its buffer**, for every
program `P`, kernel `fn`, fuel, path `(l, ds, S₀) :: ps` whose blocks exit without `phi`s, store
of `v` through `p` at position `pc` of block `lbl` that `Kernel.cellStore` reads in the context
of the path as `(i, S, w, size)` (`S` read from the IR), valid launch `L` with
`Kernel.cellTest S w L`, thread number `n` and valuation `V` of `P`, `fn` and thread `n`'s
environment: if `p` has a value at the entry valuation and node values of the path's last
block, then `p`'s node is a `getelementptr` on `base` at `idx` at a prefix `qs` of `ps`,
`Kernel.gepOf` reads it, `base` is parameter `i`'s, and `idx` has the i64 word of
`Kernel.cellXY L S n` there (`Kernel.nodeOf_lastWith`, `SNode.eval_gep_ok`,
`Kernel.cellKey_eval`, `Kernel.cellTest_lt`); distinct threads have distinct cells
(`Kernel.cellKey_at`). For all programs. -/
theorem Kernel.cellStore_cell {P : Program} {fn : Func} {fuel : Nat} {l : Nat} {ds : List Cond}
    {S₀ : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S₀) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {lbl pc : Nat} {v p : SVal}
    {i S w size : Nat}
    (h : Kernel.cellStore P fn fuel (((l, ds, S₀) :: ps).map (·.2.2)).reverse (.store lbl pc v p) =
      some (i, S, w, size))
    {L : Launch} (hv : L.Valid) (hL : Kernel.cellTest S w L = true) {n : Nat} {V : Valuation}
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {y : Val}
    (hp : p.eval (V.lastWith false l S₀ ps).1
      (vals (V.lastWith false l S₀ ps).1 (V.lastWith false l S₀ ps).2.2.nodes) = .ok y) :
    ∃ qs glbl gpc base idx, qs <+: ps ∧
      Kernel.nodeOf fuel (((l, ds, S₀) :: ps).map (·.2.2)).reverse p =
        some ((((l, ds, S₀) :: qs).map (·.2.2)).reverse, .gep glbl gpc base idx) ∧
      Kernel.bufParam P.layout fn fuel (((l, ds, S₀) :: qs).map (·.2.2)).reverse base = some i ∧
      idx.eval (V.lastWith false l S₀ qs).1
        (vals (V.lastWith false l S₀ qs).1 (V.lastWith false l S₀ qs).2.2.nodes) =
        .ok (.bits 64 (BitVec.ofNat 64 (Kernel.cellXY L S n))) := by
  obtain ⟨lbl', pc', v', p', d, t, tv, sp, pv, al, md, ctx₁, glbl, gpc, base, idx, src, a, he, -,
    hg, hb, hc⟩ := Kernel.cellStore_some h
  cases he
  obtain ⟨-, -, -, hnd, -⟩ := Kernel.gepOf_some hg
  obtain ⟨qs, j, hq, hc₁, hev⟩ := Kernel.nodeOf_lastWith hx hnd hp
  obtain ⟨-, ⟨x, hix⟩, -, -⟩ := SNode.eval_gep_ok hev
  subst hc₁
  have e := Kernel.cellKey_eval hv (Kernel.noPhi_prefix hx hq) hc (Kernel.cellTest_lt hv hL n) hP
    hfn hE hix
  exact ⟨qs, glbl, gpc, base, idx, hq, hnd, hb, e ▸ hix⟩

end MojoProof.Sym
