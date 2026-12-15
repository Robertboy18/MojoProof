import MojoProof.Kernels.FootEvalGidx
import MojoProof.Kernels.FootInv
import MojoProof.Sym.DagRun

/-!
# A 32-bit global index with a literal offset, and its cells

The index reader `Sym.Kernel.isGidx32` (MojoProof/Kernels/FootRead.lean) takes the 32-bit global
index `ctaid.x * C + tid.x` with `ctaid.x`'s product first. A Triton kernel of `2 ^ k'` threads a
block at the stride `C = 2 ^ k` that computes `C / 2 ^ k'` elements a thread also reads that
index with `tid.x` first and that index plus a literal offset (tests/triton/vadd_b1024.ll:12-19:
`or disjoint %11, 128 j`, `or disjoint %9, %8` and `or %18, 896`). The readers `Sym.Kernel.offStep`,
`Sym.Kernel.isBase32`, `Sym.Kernel.offOf` and `Sym.Kernel.offKey` are defined with the other index
readers in MojoProof/Kernels/FootRead.lean; this module proves what they read and what it evaluates
to. `Sym.Kernel.footOf` does not use them yet.

* `Sym.Kernel.offStep` and `Sym.Kernel.le_offStep`: the least power of two `D` at least the bound
  `T` on `tid.x` (the literal stride `C` or the launch check's bound on the block,
  `Sym.Kernel.blockCap`, whichever is less). A literal multiple of `D` has no bit of `tid.x`.
* `Sym.Kernel.isBase32` and `Sym.Kernel.isBase32_eval`: the 32-bit global index in either order
  of its operands (`Sym.Kernel.isGidx32`, or `tid.x` first), each thread's cell
  (`Sym.Kernel.cellOf`) below `2 ^ 31` at every launch of a footprint's launch test.
* `Sym.Kernel.offOf`, `Sym.Kernel.offOf_ok` and `Sym.Kernel.offOf_eval`: that index, or its
  `add` (any stride) or `or` (a stride that is a power of two), with or without `disjoint`, with
  a literal `c`, a multiple of `D` with `c + D ≤ C`, at a kernel whose stride `C` is at least
  `D` (the reader refuses every operand of a kernel with `C < D`, the index itself too); every
  offset it reads meets the injectivity premises `D ∣ c` and `c + D ≤ C`; on a path whose blocks
  exit without `phi`s, the operand's value, where it has one, is the cell plus `c`, below
  `2 ^ 31`, at every launch of a footprint's launch test. The `or` is the sum since there the
  literal shares no bit with the cell (`Sym.intBin_or_low`: LangRef's `or disjoint` is poison
  only when both inputs have a one in the same bit position, and a plain `or` of words with no
  bit in common is their sum); at an `add` the literal may share bits with the cell (stride 6,
  `D = 2`, `ctaid.x = 1`, `c = 2`), and the `add` is the sum.
* `Sym.Kernel.offKey` and `Sym.Kernel.offKey_eval`: the `sext` or `zext` to 64 bits of such an
  operand, keyed (`Sym.Kernel.keyOf`) at the operand a guard compares, with its offset; its value
  is the i64 word of the cell plus the offset.
* An access's own guard on such an operand (vadd_b1024.ll's `icmp slt i32 %12, %3`), taken along
  a run, bounds the cell plus the offset by its count: `Sym.Kernel.Foot.Pre.taken_lt` and
  `Sym.Kernel.Foot.Pre.bound_lt` (MojoProof/Kernels/FootRun.lean) at the value
  `Sym.Kernel.offOf_eval` gives (two examples below).
* `Sym.Kernel.offCell_inj`, `Sym.Kernel.cellOff_inj` and `Sym.Kernel.Foot.offCell_inj`: the
  arithmetic maps `(q, t, c) ↦ q * C + t + c` on `t < D`, and `(n, c) ↦ Kernel.cellOf fn L n + c`
  on thread numbers at a launch with `0 < block.x ≤ D`, are one to one on the offsets that are
  multiples of `D` with `c + D ≤ C`. They are maps of numbers, not of the kernel's coordinates:
  `Kernel.cellOf` is `ctaid.x * C + tid.x` of thread `n` only at a one-dimensional launch
  (`Kernel.oneD`) and for `n` below the launch's thread count (`Sym.Kernel.Foot.cell_word`, at a
  launch of a footprint's launch test `Kernel.launchOf`, which asks both). At the grid `(1, 2, 1)`
  and block `(128, 1, 1)`, which pass the index test and the launch check but not `Kernel.oneD`,
  threads 0 and 128 have the same `ctaid.x` and `tid.x` (0 and 0: PTX's `%ctaid` and `%tid` are
  vectors of coordinates) and the cells 0 and 1024 (MojoProofTest/DagChain.lean:432), so at
  offset 0 the kernel's `ctaid.x * C + tid.x` is the same for two threads there.
* `Sym.Kernel.offIx` and `Sym.Kernel.Foot.Excl.of_off`: a thread's elements of a buffer at a set
  of offsets, and the race step's premise `Kernel.Foot.Excl` at them (no two thread numbers share
  an element `Kernel.cellOf fn L n + c` of a written buffer) at offsets that are multiples of `D`
  with `c + D ≤ C`. `Kernel.Foot.safe_of_step` also needs its step at these elements, which no
  footprint gives yet; a step identifies the elements with addresses only at a launch of the
  launch test.
* `Sym.Kernel.offPair`, `Sym.Kernel.offPair_zero`, `Sym.Kernel.offPair_none` and
  `Sym.Kernel.Foot.Excl.of_offPair`: the elements at a set of offsets with each buffer's partner
  (`Kernel.pairIx` at the index plus each offset), which contain `Kernel.pairIx`'s at the one
  offset 0 and are among `Kernel.offIx`'s at a buffer with no partner, and `Kernel.Foot.Excl` at them, with only the
  offset 0 at a written buffer with a partner.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The step of a kernel's literal offsets is at least the bound on `tid.x`**, for every stride
`C` and bound `cap`: `min C (cap.getD C) ≤ Kernel.offStep C cap`, since
`2 T - 1 < 2 ^ (log2 (2 T - 1) + 1)` (`Nat.lt_log2_self`). -/
theorem Kernel.le_offStep (C : Nat) (cap : Option Nat) :
    min C (cap.getD C) ≤ Kernel.offStep C cap := by
  unfold Kernel.offStep
  have h := Nat.lt_log2_self (n := 2 * min C (cap.getD C) - 1)
  rw [Nat.pow_succ] at h
  omega

/-- **The 32-bit global index read in either order is the thread's cell**, under the premises of
`Kernel.isGidx32_eval`, for an operand `v` that `Kernel.isBase32` reads: if `v` has a value at
the entry valuation and node values of the path's last block, it is the i32 word of thread `n`'s
cell (`Kernel.cellOf`), below `2 ^ 31`. With `ctaid.x`'s product first it is
`Kernel.isGidx32_eval`; with `tid.x` first, its word (`Kernel.isTid32_eval`) and the product's
(`Kernel.isStride32_eval`) give the sum by `intBin_add_ofNat`, or, at a stride `2 ^ j`, by
`intBin_or_low` (the product a multiple of `2 ^ j`, `tid.x` below it, `Kernel.Foot.tid_lt`). On
every valuation, not only along a run. -/
theorem Kernel.isBase32_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    (h : Kernel.isBase32 P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    w = .bits 32 (BitVec.ofNat 32 (Kernel.cellOf fn L n)) ∧ Kernel.cellOf fn L n < 2 ^ 31 := by
  unfold Kernel.isBase32 at h
  rcases Bool.or_eq_true_iff.1 h with h | h
  · exact Kernel.isGidx32_eval hF hL hn hx h hP hfn hE hw
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  rw [Bool.and_eq_true] at h
  obtain ⟨h32, h⟩ := h
  obtain ⟨hcell, -, -, h31⟩ := Kernel.Foot.cell_word hF hL hn
  have hn31 := h31 h32
  refine ⟨?_, hn31⟩
  split at h
  next c₁ op fl₁ t p h1 =>
    simp only [Bool.and_eq_true] at h
    obtain ⟨⟨hop, ht⟩, hp⟩ := h
    obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
    obtain ⟨x, y, htx, hpy, hxy⟩ := SNode.eval_bin_ok hv₁
    subst hc₁
    have e₂ := Kernel.isStride32_eval hF hL hn h32 (hxq hq₁) hp hP hfn hE hpy
    have e₅ := Kernel.isTid32_eval hF hL hn (hxq hq₁) ht hP hfn hE htx
    subst e₂ e₅
    simp only [lanes2] at hxy
    rcases Bool.or_eq_true_iff.1 hop with hop | hop
    · rw [beq_iff_eq] at hop
      subst hop
      rw [intBin_add_ofNat fl₁ (by omega)] at hxy
      cases hxy
      rw [Nat.add_comm ((L.env n).sreg .tid .x), hcell]
    · rw [Bool.and_eq_true, beq_iff_eq] at hop
      obtain ⟨rfl, h2⟩ := hop
      obtain ⟨j, hC⟩ := Kernel.strideTwo_eq h2
      have htC := Kernel.Foot.tid_lt hF hL hn hC
      simp only [hC, Option.getD_some] at hxy hcell
      have e := intBin_or_low (w := 32) (c := 0) (K := 31) (t := (L.env n).sreg .tid .x) (k := j)
        (b := (L.env n).sreg .ctaid .x * 2 ^ j) fl₁ htC (Dvd.intro_left _ rfl) (by omega)
        (by omega)
      simp only [Nat.zero_mul, Nat.zero_add] at e
      rw [e] at hxy
      cases hxy
      rw [Nat.add_comm ((L.env n).sreg .tid .x), hcell]
  next => exact absurd h Bool.false_ne_true

/-- **Every offset the reader reads meets the injectivity premises**, for every program `P`,
kernel `fn` with the literal stride `C` (`Kernel.fnStride`), fuel, block heading `ctx` and
operand `v` that `Kernel.offOf` reads with the offset `c`: `c` is a multiple of the step `D`
(`Kernel.offStep` at `Kernel.blockCap`) and `c + D ≤ C`, the premises of `Kernel.cellOff_inj`,
`Kernel.Foot.offCell_inj` and `Kernel.Foot.Excl.of_off` on `c`. The index itself (`c = 0`) meets
them since the reader asks `D ≤ C` of the kernel. -/
theorem Kernel.offOf_ok {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary} {v : SVal}
    {c C : Nat} (h : Kernel.offOf P fn fuel ctx v = some c) (hs : Kernel.fnStride fn = some C) :
    Kernel.offStep C (Kernel.blockCap P.module fn) ∣ c ∧
      c + Kernel.offStep C (Kernel.blockCap P.module fn) ≤ C := by
  unfold Kernel.offOf at h
  split at h
  next hall =>
    rw [hs] at hall
    simp only [Option.all_some, decide_eq_true_eq] at hall
    split at h
    · cases h
      exact ⟨Nat.dvd_zero _, by omega⟩
    split at h
    next C' c₁ op fl a k hs' h1 =>
      rw [hs] at hs'
      cases hs'
      split at h
      next hk =>
        cases h
        simp only [Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq] at hk
        exact ⟨Nat.dvd_of_mod_eq_zero hk.2, hk.1.2⟩
      next => exact absurd h (by simp)
    next => exact absurd h (by simp)
  next => exact absurd h (by simp)

/-- **A thread's cell plus an offset of a kernel's offsets stays in its block's cells**, for
every program `P`, kernel `fn` with the literal stride `C` (`Kernel.fnStride`), list of paths,
footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, thread number
`n` below the launch's thread count and offset `c` with `c + T ≤ C`, `T` the bound on `tid.x`
(`Kernel.Foot.tid_cap`): `ctaid.x * C + (tid.x + c)` is the cell (`Kernel.cellOf`) plus `c`,
`tid.x + c < C`, and the cell plus `c` is below `(ctaid.x + 1) * C ≤ grid.x * C < 2 ^ 31`
(`Kernel.Foot.launch_stride`). -/
theorem Kernel.Foot.cell_off {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {n C c : Nat} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) (hs : Kernel.fnStride fn = some C)
    (hc : c + min C ((Kernel.blockCap P.module fn).getD C) ≤ C) :
    (L.env n).sreg .ctaid .x * C + ((L.env n).sreg .tid .x + c) = Kernel.cellOf fn L n + c ∧
      (L.env n).sreg .tid .x + c < C ∧ Kernel.cellOf fn L n + c < 2 ^ 31 := by
  obtain ⟨-, hg, hb⟩ := Kernel.Foot.launch_valid hF hL
  obtain ⟨-, hGC⟩ := Kernel.Foot.launch_stride hF hL hs
  have htT := Kernel.Foot.tid_cap hF hL hn hs
  obtain ⟨hcell, -⟩ := Kernel.Foot.cell_word hF hL hn
  simp only [hs, Option.getD_some] at hcell
  refine ⟨by omega, by omega, ?_⟩
  simp only [volume, hg.1, hg.2, hb.1, hb.2, Nat.mul_one] at hn
  have hB : 0 < L.block .x := Nat.pos_of_ne_zero fun h0 => by simp [h0] at hn
  have hct : (L.env n).sreg .ctaid .x = n / L.block .x := by
    simp only [Launch.env, coord, volume, hg.1, hg.2, hb.1, hb.2, Nat.mul_one]
    exact Nat.mod_eq_of_lt ((Nat.div_lt_iff_lt_mul hB).2 hn)
  have hq : n / L.block .x + 1 ≤ L.grid .x := (Nat.div_lt_iff_lt_mul hB).2 hn
  have hm := Nat.mul_le_mul_right C hq
  rw [Nat.succ_mul] at hm
  rw [hct] at hcell
  omega

/-- **The 32-bit global index plus a literal offset is the thread's cell plus the offset**, for
every program `P`, kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths`
gives, launch `L` of its launch test, thread number `n` below the launch's thread count, fuel,
path `(l, ds, S) :: ps` whose blocks exit without `phi`s (`hx`) and operand `v` of its last block
that `Kernel.offOf` reads with the offset `c`: at every valuation `V` of `P`, `fn` and thread `n`'s
environment, if `v` has a value at the entry valuation and node values of the path's last
block, it is the i32 word of the cell (`Kernel.cellOf`) plus `c`, below `2 ^ 31`. The index is
`Kernel.isBase32_eval`; the literal is the word of `c`; the `add` is the sum
(`intBin_add_ofNat`, below `2 ^ 31` by `Kernel.Foot.cell_off`), and so is the `or` at a stride
`2 ^ K` (`intBin_or_low`: `tid.x` below the step `2 ^ j`, `Kernel.le_offStep`, `c` a multiple of
it below `2 ^ K`). On every valuation, not only along a run. -/
theorem Kernel.offOf_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal} {c : Nat}
    (h : Kernel.offOf P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some c)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    w = .bits 32 (BitVec.ofNat 32 (Kernel.cellOf fn L n + c)) ∧
      Kernel.cellOf fn L n + c < 2 ^ 31 := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  unfold Kernel.offOf at h
  split at h
  swap
  · exact absurd h (by simp)
  split at h
  next hb =>
    cases h
    simpa using Kernel.isBase32_eval hF hL hn hx hb hP hfn hE hw
  split at h
  next C c₁ op fl₁ a k hs h1 =>
    split at h
    next hk =>
      cases h
      simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, decide_eq_true_eq] at hk
      obtain ⟨⟨⟨⟨hop, ha⟩, hk0⟩, hkC⟩, hkD⟩ := hk
      obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
      obtain ⟨x, y, hax, hky, hxy⟩ := SNode.eval_bin_ok hv₁
      subst hc₁
      obtain ⟨e₁, -⟩ := Kernel.isBase32_eval hF hL hn (hxq hq₁) ha hP hfn hE hax
      subst e₁
      obtain ⟨k', rfl⟩ := Int.eq_ofNat_of_zero_le hk0
      simp only [Int.toNat_natCast] at hkC hkD ⊢
      simp only [SVal.eval, BitVec.ofInt_natCast] at hky
      cases hky
      simp only [lanes2] at hxy
      have hT := Kernel.le_offStep C (Kernel.blockCap P.module fn)
      obtain ⟨-, -, hlt⟩ := Kernel.Foot.cell_off hF hL hn hs (c := k') (by omega)
      refine ⟨?_, hlt⟩
      rcases hop with hop | ⟨hop, h2⟩
      · subst hop
        rw [intBin_add_ofNat fl₁ (by omega)] at hxy
        cases hxy
        rfl
      · subst hop
        obtain ⟨K, hK⟩ := Kernel.strideTwo_eq h2
        rw [hs] at hK
        cases hK
        have htD := Kernel.Foot.tid_cap hF hL hn hs
        have hc0 := (Kernel.Foot.cell_word hF hL hn).1
        simp only [hs, Option.getD_some] at hc0
        have hD : Kernel.offStep (2 ^ K) (Kernel.blockCap P.module fn) ∣ k' :=
          Nat.dvd_of_mod_eq_zero hkD
        unfold Kernel.offStep at hD hkC hT
        rw [← hc0] at hxy ⊢
        rw [intBin_or_low (w := 32) (c := (L.env n).sreg .ctaid .x) (K := K)
          (t := (L.env n).sreg .tid .x) (b := k') fl₁ (by omega) hD (by omega) (by omega)] at hxy
        cases hxy
        rfl
    next => exact absurd h (by simp)
  next => exact absurd h (by simp)

/-- **An index with a key and an offset is the thread's cell plus the offset**, for every program
`P`, kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L`
of its launch test, thread number `n` below the launch's thread count, fuel, path
`(l, ds, S) :: ps` whose blocks exit without `phi`s and operand `v` of its last block that
`Kernel.offKey` reads with key `k` and offset `c`: at every valuation `V` of `P`, `fn` and thread
`n`'s environment, if `v` has a value at the entry valuation and node values of the path's last
block, it is the i64 word of the cell (`Kernel.cellOf`) plus `c`, below `2 ^ 31`. The extension's
operand is the i32 word of the cell plus `c` below `2 ^ 31` (`Kernel.offOf_eval`), which the
`sext` keeps (`intCast_sext_ofNat`), and so does the `zext` (`intCast_ofNat`): the value
`Kernel.indexKey_eval` gives at the offset 0. On every valuation, not only along a run. -/
theorem Kernel.offKey_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    {k : Nat ⊕ (Nat × SVal)} {c : Nat}
    (h : Kernel.offKey P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (k, c))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    w = .bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n + c)) ∧
      Kernel.cellOf fn L n + c < 2 ^ 31 := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  unfold Kernel.offKey at h
  split at h
  next ctx₁ a h1 =>
    obtain ⟨c', hc', hk⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨k', -, hk⟩ := Option.map_eq_some_iff.1 hk
    simp only [Prod.mk.injEq] at hk
    obtain ⟨-, hcc⟩ := hk
    obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
    obtain ⟨y, hay, hyw⟩ := SNode.eval_cast_ok hv₁
    subst hc₁
    obtain ⟨hy, h31⟩ := Kernel.offOf_eval hF hL hn (hxq hq₁) hc' hP hfn hE hay
    rw [hcc] at hy h31
    subst hy
    simp only [lanes] at hyw
    rw [intCast_sext_ofNat (w := 32) (k := Kernel.cellOf fn L n + c) 64 (by omega)] at hyw
    cases hyw
    exact ⟨rfl, h31⟩
  next ctx₁ a h1 =>
    obtain ⟨c', hc', hk⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨k', -, hk⟩ := Option.map_eq_some_iff.1 hk
    simp only [Prod.mk.injEq] at hk
    obtain ⟨-, hcc⟩ := hk
    obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
    obtain ⟨y, hay, hyw⟩ := SNode.eval_cast_ok hv₁
    subst hc₁
    obtain ⟨hy, h31⟩ := Kernel.offOf_eval hF hL hn (hxq hq₁) hc' hP hfn hE hay
    rw [hcc] at hy h31
    subst hy
    simp only [lanes] at hyw
    rw [intCast_ofNat (w := 32) (k := Kernel.cellOf fn L n + c) (.inr rfl) 64 (by omega)] at hyw
    cases hyw
    exact ⟨rfl, h31⟩
  next => cases h

-- `Kernel.Foot.Pre.taken_lt` at the access's own guard of an index plus an offset: with the
-- guard's operand `y` one that `Kernel.offOf` reads with the offset `c'` (the operand of the
-- extension `Kernel.offKey` keys at `y`'s key), thread `n`'s cell plus `c'` is below the count's
-- argument, at the value `Kernel.offOf_eval` gives `y`. tests/triton/vadd_b1024.ll's access
-- `sext i32 %12 to i64` and its guard `icmp slt i32 %12, %3`: the cell plus 128 below `%3`'s.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {n : Nat} (hF : Kernel.footOf P fn paths = some F)
    (hL : F.launch L = true) (hPre : F.Pre fn P.layout args m)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal} {c' : Nat}
    (hy : Kernel.offOf P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some c')
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal × Bool} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (q, w))
    {l' : Nat} (ht : Kernel.taken (V.lastWith false l S ps₁).2.2.exit (some l') = some c)
    (hd : (V.lastWith false l S ps₁).2.2.exit.dest (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) = some l')
    {b : Nat} (hs : (⟨q, w, b⟩ : Kernel.FootScalar) ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    Kernel.cellOf fn L n + c' < Kernel.wordArg args q :=
  Kernel.Foot.Pre.taken_lt (i := Kernel.cellOf fn L n + c') hF hPre hx h₁ h₂ hky
    (fun _ hu =>
      have h := Kernel.offOf_eval hF hL hn (Kernel.noPhi_prefix hx h₂) hy hP hfn hE hu
      ⟨32, h.2, h.1⟩)
    hg ht hd hs hr

-- `Kernel.Foot.Pre.bound_lt` at the access's own guard of an index plus an offset: with the
-- guard's operand `y` one that `Kernel.offOf` reads with the offset `c'`, thread `n`'s cell plus
-- `c'` is below the count term's value at the arguments (`Kernel.Extent.eval`), at the value
-- `Kernel.offOf_eval` gives `y`, the i32 word of the cell plus `c'` below `2 ^ 31`.
-- tests/triton/vadd_b1024.ll's `icmp slt i32 %12, %3`: the cell plus 128 below `%3`'s argument,
-- at a footprint of the kernel, which `Kernel.footOf` does not give yet.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {n : Nat} (hF : Kernel.footOf P fn paths = some F)
    (hL : F.launch L = true) (hPre : F.Pre fn P.layout args m)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal} {c' : Nat}
    (hy : Kernel.offOf P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some c')
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal × Bool} {tw : Option Nat} {cnt : Kernel.Extent} {s : Option Kernel.FootScalar}
    (hg : Kernel.guardBound fn fuel tw k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (cnt, s))
    {l' : Nat} (ht : Kernel.taken (V.lastWith false l S ps₁).2.2.exit (some l') = some c)
    (hd : (V.lastWith false l S ps₁).2.2.exit.dest (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) = some l')
    (hs : ∀ s', s = some s' → s' ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    Kernel.cellOf fn L n + c' < cnt.eval args ∧ ∀ t, tw = some t → cnt.eval args ≤ 2 ^ (t - 1) :=
  Kernel.Foot.Pre.bound_lt (i := Kernel.cellOf fn L n + c') hF hPre hx h₁ h₂ hky
    (fun _ hu =>
      have h := Kernel.offOf_eval hF hL hn (Kernel.noPhi_prefix hx h₂) hy hP hfn hE hu
      ⟨32, h.2, h.1⟩)
    hg ht hd hs hr

/-- **Cells with offsets are one to one**, for every stride `C`, step `D`, block indices
`q`, `q'`, thread indices `t`, `t'` below `D` and offsets `c`, `c'` that are multiples of `D` with
`c + D ≤ C` and `c' + D ≤ C`: `q C + t + c = q' C + t' + c'` only at `q = q'`, `t = t'` and
`c = c'`. Both `t + c` and `t' + c'` are below `C`, so the quotients by `C` are `q` and `q'`; then
`t + c = t' + c'`, whose remainders by `D` are `t` and `t'`. -/
theorem Kernel.offCell_inj {C D q q' t t' c c' : Nat} (ht : t < D) (ht' : t' < D)
    (hc : D ∣ c) (hc' : D ∣ c') (hC : c + D ≤ C) (hC' : c' + D ≤ C)
    (h : q * C + t + c = q' * C + t' + c') : q = q' ∧ t = t' ∧ c = c' := by
  have hCp : 0 < C := by omega
  have hq : ∀ {q r : Nat}, r < C → (q * C + r) / C = q := fun {q r} hr => by
    rw [Nat.add_comm, Nat.add_mul_div_right _ _ hCp, Nat.div_eq_of_lt hr, Nat.zero_add]
  have e : q = q' := by
    rw [← hq (q := q) (r := t + c) (by omega), ← hq (q := q') (r := t' + c') (by omega),
      ← Nat.add_assoc, ← Nat.add_assoc, h]
  subst e
  obtain ⟨m, rfl⟩ := hc
  obtain ⟨m', rfl⟩ := hc'
  have e1 : (t + D * m) % D = t := by rw [Nat.add_mul_mod_self_left, Nat.mod_eq_of_lt ht]
  have e2 : (t' + D * m') % D = t' := by rw [Nat.add_mul_mod_self_left, Nat.mod_eq_of_lt ht']
  have e3 : t + D * m = t' + D * m' := by omega
  have e4 : t = t' := by rw [← e1, ← e2, e3]
  exact ⟨rfl, e4, by omega⟩

/-- **Two threads' cells at two offsets are equal only at one thread and one offset**, for every
kernel `fn` with the literal stride `C` (`Kernel.fnStride`), launch `L` with
`0 < block.x ≤ D`, thread numbers `n`, `n'` and offsets `c`, `c'` that are multiples of `D` with
`c + D ≤ C` and `c' + D ≤ C`: `Kernel.cellOf fn L n + c = Kernel.cellOf fn L n' + c'` only at
`n = n'` and `c = c'` (`Kernel.offCell_inj` at `tid.x = n % block.x` below `D`, and `n` given
back by `Nat.div_add_mod`). Neither the grid nor the thread count enters: this is the map on
thread numbers. It is the map on the kernel's `ctaid.x * C + tid.x + c` only at a one-dimensional
launch (`Kernel.oneD`) for threads below the thread count (`Kernel.Foot.cell_word`); at the grid
`(1, 2, 1)` and block `(128, 1, 1)` threads 0 and 128 have the same `ctaid.x` and `tid.x` and the
cells 0 and 1024. -/
theorem Kernel.cellOff_inj {fn : Func} {L : Launch} {C D n n' c c' : Nat}
    (hs : Kernel.fnStride fn = some C) (hB : 0 < L.block .x) (hBD : L.block .x ≤ D)
    (hc : D ∣ c) (hc' : D ∣ c') (hcC : c + D ≤ C) (hcC' : c' + D ≤ C)
    (h : Kernel.cellOf fn L n + c = Kernel.cellOf fn L n' + c') : n = n' ∧ c = c' := by
  simp only [Kernel.cellOf, hs, Option.getD_some] at h
  have ht := Nat.mod_lt n hB
  have ht' := Nat.mod_lt n' hB
  obtain ⟨e1, e2, e3⟩ := Kernel.offCell_inj (D := D) (by omega) (by omega) hc hc' hcC hcC' h
  refine ⟨?_, e3⟩
  rw [← Nat.div_add_mod n (L.block .x), ← Nat.div_add_mod n' (L.block .x), e1, e2]

/-- **Two threads' cells at two offsets of a kernel's offsets are equal only at one thread and
one offset**, for every program `P`, kernel `fn` with the literal stride `C`
(`Kernel.fnStride`), list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch
`L` of its launch test, thread number `n` below the launch's thread count, thread number `n'`
and offsets `c`, `c'` that `Kernel.offOf` admits (multiples of the step `D`, `Kernel.offStep` at
`Kernel.blockCap`, with `c + D ≤ C`): the map `(n, c) ↦ Kernel.cellOf fn L n + c`, that is
`(ctaid.x, tid.x, c) ↦ ctaid.x * C + tid.x + c`, is one to one there (`Kernel.cellOff_inj`,
with `block.x` positive and below the bound on the block, `Kernel.le_offStep`). The launch test
(`Kernel.launchOf`) asks a one-dimensional launch, so for `n` and `n'` both below the thread count
the cells are the threads' `ctaid.x * C + tid.x` (`Kernel.Foot.cell_word`). -/
theorem Kernel.Foot.offCell_inj {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {C n n' c c' : Nat} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hs : Kernel.fnStride fn = some C) (hn : n < volume L.grid * volume L.block)
    (hc : Kernel.offStep C (Kernel.blockCap P.module fn) ∣ c)
    (hc' : Kernel.offStep C (Kernel.blockCap P.module fn) ∣ c')
    (hcC : c + Kernel.offStep C (Kernel.blockCap P.module fn) ≤ C)
    (hcC' : c' + Kernel.offStep C (Kernel.blockCap P.module fn) ≤ C)
    (h : Kernel.cellOf fn L n + c = Kernel.cellOf fn L n' + c') : n = n' ∧ c = c' := by
  obtain ⟨-, hg, hb⟩ := Kernel.Foot.launch_valid hF hL
  obtain ⟨hBC, -⟩ := Kernel.Foot.launch_stride hF hL hs
  have hBX : L.block .x ≤ (Kernel.blockCap P.module fn).getD C := by
    cases hx : Kernel.blockCap P.module fn with
    | none => exact hBC
    | some X => exact Kernel.Foot.launch_cap hF hL hx
  have hT := Kernel.le_offStep C (Kernel.blockCap P.module fn)
  simp only [volume, hg.1, hg.2, hb.1, hb.2, Nat.mul_one] at hn
  have hB : 0 < L.block .x := Nat.pos_of_ne_zero fun h0 => by simp [h0] at hn
  exact Kernel.cellOff_inj hs hB (by omega) hc hc' hcC hcC' h

/-- **A thread's elements of a buffer at a set of offsets**: for indices `f e t` of thread `t` in
buffer `e` and offsets `offs e c` of buffer `e`, the elements `f e t + c` of `t` in `e`, one for
each offset. At the one offset `0` they are `f e t` alone, the elements of
`Kernel.pairIx f x` at a buffer with no partner. -/
def Kernel.offIx (f : Kernel.FootBuf → Nat → Nat) (offs : Kernel.FootBuf → Nat → Prop) :
    Kernel.FootBuf → Nat → Nat → Prop :=
  fun e t j => ∃ c, offs e c ∧ j = f e t + c

/-- **Threads' cells at offsets of a kernel's offsets are `Kernel.Foot.Excl`**, the race step's
premise of `Kernel.Foot.safe_of_step`, for every footprint `F`, kernel `fn` with the literal
stride `C` (`Kernel.fnStride`), launch `L` with `0 < block.x ≤ D` and offsets `offs e` of each
buffer `e` that `F` writes, each a multiple of `D` with `c + D ≤ C` (as `Kernel.offOf_ok` gives
of every offset `Kernel.offOf` reads, with `D` its step): no two thread numbers share an element
`Kernel.cellOf fn L n + c` of a written buffer (`Kernel.cellOff_inj`). The elements of buffers
`F` only reads are not asked. These are the elements of thread numbers; they are the threads'
`ctaid.x * C + tid.x + c` only at a one-dimensional launch (`Kernel.oneD`) for threads below the
thread count (`Kernel.Foot.cell_word`), as at a launch of a footprint's launch test. -/
theorem Kernel.Foot.Excl.of_off {F : Kernel.Foot} {fn : Func} {L : Launch} {C D : Nat}
    {offs : Kernel.FootBuf → Nat → Prop}
    (hs : Kernel.fnStride fn = some C) (hB : 0 < L.block .x) (hBD : L.block .x ≤ D)
    (ho : ∀ e ∈ F.bufs, e.writes = true → ∀ c, offs e c → D ∣ c ∧ c + D ≤ C) :
    Kernel.Foot.Excl F (Kernel.offIx (fun _ => Kernel.cellOf fn L) offs) := by
  intro e he hw t t' j ⟨c, hc, hj⟩ ⟨c', hc', hj'⟩
  obtain ⟨hd, hC⟩ := ho e he hw c hc
  obtain ⟨hd', hC'⟩ := ho e he hw c' hc'
  exact (Kernel.cellOff_inj hs hB hBD hd hd' hC hC' (hj.symm.trans hj')).1

/-- **A thread's elements of a buffer at a set of offsets, each with its partner**: for indices
`f e t` of thread `t` in buffer `e`, partners `x e` and offsets `offs e c` of buffer `e`, the
elements of `Kernel.pairIx` at the index plus each offset: at a buffer with no partner the
elements `f e t + c` (`Kernel.offIx`, `Kernel.offPair_none`), at one with partner `s` the
elements `f e t + c` and `(f e t + c) ^^^ s` when the first is below the second. At the one offset
`0` they contain `Kernel.pairIx f x`'s (`Kernel.offPair_zero`). -/
def Kernel.offPair (f : Kernel.FootBuf → Nat → Nat) (x : Kernel.FootBuf → Option Nat)
    (offs : Kernel.FootBuf → Nat → Prop) : Kernel.FootBuf → Nat → Nat → Prop :=
  fun e t j => ∃ c, offs e c ∧ Kernel.pairIx (fun e t => f e t + c) x e t j

/-- **At the one offset 0 the elements at offsets contain the index's and its partner's**: for
every index `f`, partners `x`, buffer `e`, thread `t` and element `j` of `Kernel.pairIx f x e t j`,
`Kernel.offPair f x (fun _ c => c = 0) e t j` holds, so `Kernel.Foot.Excl` at `Kernel.offPair` at
offset 0 gives it at `Kernel.pairIx`. -/
theorem Kernel.offPair_zero {f : Kernel.FootBuf → Nat → Nat} {x : Kernel.FootBuf → Option Nat}
    {e : Kernel.FootBuf} {t j : Nat} (h : Kernel.pairIx f x e t j) :
    Kernel.offPair f x (fun _ c => c = 0) e t j :=
  ⟨0, rfl, by simpa only [Nat.add_zero] using h⟩

/-- **At a buffer with no partner the elements at offsets are `Kernel.offIx`'s**: for every
index `f`, partners `x`, offsets `offs`, buffer `e` with no partner (`x e = none`), thread `t`
and element `j` of `Kernel.offPair f x offs e t j`, `Kernel.offIx f offs e t j` holds. -/
theorem Kernel.offPair_none {f : Kernel.FootBuf → Nat → Nat} {x : Kernel.FootBuf → Option Nat}
    {offs : Kernel.FootBuf → Nat → Prop} {e : Kernel.FootBuf} {t j : Nat} (hx : x e = none)
    (h : Kernel.offPair f x offs e t j) : Kernel.offIx f offs e t j := by
  obtain ⟨c, hc, h⟩ := h
  exact ⟨c, hc, by simpa only [Kernel.pairIx, hx] using h⟩

/-- **Threads' cells at offsets, with partners at offset 0, are `Kernel.Foot.Excl`**, the race
step's premise of `Kernel.Foot.safe_of_step`, for every footprint `F`, kernel `fn` with the
literal stride `C` (`Kernel.fnStride`), launch `L` with `0 < block.x ≤ D`, partners `x` and
offsets `offs e` of each buffer `e` that `F` writes, each a multiple of `D` with `c + D ≤ C`, and
only the offset 0 at a written buffer with a partner: no two thread numbers share an element of
`Kernel.offPair` at the cells `Kernel.cellOf fn L n` of a written buffer. At no partner it is
`Kernel.Foot.Excl.of_off` (through `Kernel.offPair_none`); at a partner it is
`Kernel.Foot.Excl.of_pair`'s, with the cells one to one (`Kernel.cellOff_inj` at offset 0). As
for `Kernel.Foot.Excl.of_off`, these are the elements of thread numbers, the threads'
`ctaid.x * C + tid.x + c` only at a one-dimensional launch for threads below the thread count
(`Kernel.Foot.cell_word`). -/
theorem Kernel.Foot.Excl.of_offPair {F : Kernel.Foot} {fn : Func} {L : Launch} {C D : Nat}
    {x : Kernel.FootBuf → Option Nat} {offs : Kernel.FootBuf → Nat → Prop}
    (hs : Kernel.fnStride fn = some C) (hB : 0 < L.block .x) (hBD : L.block .x ≤ D)
    (ho : ∀ e ∈ F.bufs, e.writes = true → ∀ c, offs e c → D ∣ c ∧ c + D ≤ C)
    (hx : ∀ e ∈ F.bufs, e.writes = true → ∀ s, x e = some s → ∀ c, offs e c → c = 0) :
    Kernel.Foot.Excl F (Kernel.offPair (fun _ => Kernel.cellOf fn L) x offs) := by
  intro e he hw t t' j h₁ h₂
  cases hxe : x e with
  | none =>
    exact Kernel.Foot.Excl.of_off hs hB hBD ho e he hw t t' j
      (Kernel.offPair_none hxe h₁) (Kernel.offPair_none hxe h₂)
  | some s =>
    obtain ⟨c, hc, h₁⟩ := h₁
    obtain ⟨c', hc', h₂⟩ := h₂
    obtain rfl := hx e he hw s hxe c hc
    obtain rfl := hx e he hw s hxe c' hc'
    obtain ⟨hd, hC⟩ := ho e he hw 0 hc
    exact Kernel.Foot.Excl.of_pair (f := fun _ n => Kernel.cellOf fn L n + 0) (x := x)
      (fun _ _ _ n n' hn => (Kernel.cellOff_inj hs hB hBD hd hd hC hC hn).1) e he hw t t' j h₁ h₂

end MojoProof.Sym
