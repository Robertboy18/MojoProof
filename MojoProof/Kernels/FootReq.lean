import MojoProof.Kernels.FootLaunch
import MojoProof.Kernels.FootRaw

/-!
# The launches of a footprint's launch test at a required block

For every footprint `Sym.Kernel.footOf` gives of a kernel whose literal stride `C`
(`Sym.Kernel.fnStride`) is its required block, `"nvvm.reqntid"` `C` with no `"nvvm.maxntid"` and
no `!nvvm.annotations` entry (the launch check's reading, `MojoProof.LLVM.Func.checkLaunch`), as
Triton compiles its one-dimensional kernels:

* `Sym.Kernel.Foot.req_shape`: every launch of the launch test is valid, one row of blocks of
  `C` threads, with at most `2 ^ 31 - C` threads when `C` divides `2 ^ 31`.
* `Sym.Kernel.Foot.req_launch`: when the launch test is the kernel's launch check
  (`Sym.Kernel.footOf_launch_eq`) and `0 < C ≤ 1024`, at every count `N` up to `2 ^ 31 - C` the
  launch of one row of `max 1 ⌈N / C⌉` blocks of `C` threads passes it and has at least `N`
  threads; `MojoProof.LLVM.Func.checkLaunch_reqntid_of`: the launch check passes at a block of
  the required sides.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A block of a kernel's required sides passes its launch check**: for every module `md`,
kernel `fn`, block sides `block` and number `n` of arguments, if `fn` has `n` parameters, no
`!nvvm.annotations` entry, no `"nvvm.maxntid"` and `"nvvm.reqntid"` `v`, `v` reads as extents
`(x, y, z)` (`ntidDims`) and the block's sides are `x`, `y` and `z`, then `Func.checkLaunch`
passes (the converse of `Func.checkLaunch_reqntid`). -/
theorem _root_.MojoProof.LLVM.Func.checkLaunch_reqntid_of {md : Module} {fn : Func}
    {block : Dim → Nat} {n x y z : Nat} {v : String} (hn : fn.params.length = n)
    (ha : fn.annots md = .ok []) (hm : fn.strAttr md "nvvm.maxntid" = none)
    (hv : fn.strAttr md "nvvm.reqntid" = some v) (hd : ntidDims v = some (x, y, z))
    (hb : block .x = x ∧ block .y = y ∧ block .z = z) :
    fn.checkLaunch md block n = .ok () := by
  simp [Func.checkLaunch, Func.ntidLimit, annotDims, hn, ha, hv, hm, hd, hb, bind, Except.bind,
    pure, Except.pure]

/-- **The launches of a footprint's launch test at a required block**: for every program `P`,
kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives and launch `L` of
its launch test, if `fn` has the literal stride `C` (`Kernel.fnStride`), its launch check reads
the block `(C, 1, 1)` (no `!nvvm.annotations` entry, no `"nvvm.maxntid"`, `"nvvm.reqntid"` `v`
with `ntidDims v = some (C, 1, 1)`) and `C` divides `2 ^ 31`, then `L` is valid, one row of
blocks (`Kernel.Foot.launch_valid`) of `C` threads (`Func.checkLaunch_reqntid`) and has at most
`2 ^ 31 - C` threads: the index test asks `grid.x * C < 2 ^ 31` (`Kernel.Foot.launch_stride`),
and `2 ^ 31 - C` is the largest multiple of `C` below `2 ^ 31`. -/
theorem Kernel.Foot.req_shape {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {C : Nat}
    {v : String} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hs : Kernel.fnStride fn = some C) (ha : fn.annots P.module = .ok [])
    (hm : fn.strAttr P.module "nvvm.maxntid" = none)
    (hv : fn.strAttr P.module "nvvm.reqntid" = some v) (hd : ntidDims v = some (C, 1, 1))
    (hC : C ∣ 2 ^ 31) :
    L.Valid ∧ (L.grid .y = 1 ∧ L.grid .z = 1) ∧ (L.block .y = 1 ∧ L.block .z = 1) ∧
      L.block .x = C ∧ volume L.grid * volume L.block ≤ 2 ^ 31 - C := by
  obtain ⟨hV, hg, hb⟩ := Kernel.Foot.launch_valid hF hL
  have hs' := (Kernel.Foot.launch_stride hF hL hs).2
  have hc := Kernel.footOf_launch hF hL
  simp only [Kernel.launchOf, Bool.and_eq_true] at hc
  have hk : fn.checkLaunch P.module L.block fn.params.length = .ok () := by
    revert hc
    cases fn.checkLaunch P.module L.block fn.params.length with
    | ok u => intro _; rfl
    | error _ => intro h; cases h.2
  have hB := (Func.checkLaunch_reqntid ha hm hv hd hk).1
  refine ⟨hV, hg, hb, hB, ?_⟩
  simp only [volume, hg.1, hg.2, hb.1, hb.2, hB, Nat.mul_one]
  obtain ⟨q, hq⟩ := hC
  rw [hq, Nat.mul_comm C q] at hs'
  have h2 := Nat.mul_le_mul_right C (Nat.lt_of_mul_lt_mul_right hs')
  rw [Nat.succ_mul] at h2
  rw [hq, Nat.mul_comm C q]
  omega

/-- **A launch at every count up to `2 ^ 31 - C` at a required block of `C` threads**: for every
program `P`, kernel `fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives,
whose launch test is the kernel's launch check (`Kernel.footOf_launch_eq`'s premise: no access at
the base of a written buffer of one element), if `fn` has the literal stride `C`
(`Kernel.fnStride`), `0 < C ≤ 1024` and its launch check reads the block `(C, 1, 1)` (no
`!nvvm.annotations` entry, no `"nvvm.maxntid"`, `"nvvm.reqntid"` `v` with
`ntidDims v = some (C, 1, 1)`), then for every count `N` at most `2 ^ 31 - C` the launch of one
row of `max 1 ⌈N / C⌉` blocks of `C` threads (`launch2 (max 1 ((N + (C - 1)) / C)) 1 C 1`, one
block at the count 0) passes `F`'s launch test (the block passes the launch check,
`Func.checkLaunch_reqntid_of`; the grid's `grid.x * C` is `C` at the count 0 and at most
`N + C - 1` above it, below `2 ^ 31` either way) and has at least `N` threads. -/
theorem Kernel.Foot.req_launch {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {C N : Nat} {v : String}
    (hF : Kernel.footOf P fn paths = some F)
    (hb : ∀ e ∈ F.bufs, e.writes = true → Kernel.unitExt e.extent = true →
      (paths.any fun p => Kernel.pathBase P.layout fn (p.length + 1) e.param [] p) = false)
    (hs : Kernel.fnStride fn = some C) (ha : fn.annots P.module = .ok [])
    (hm : fn.strAttr P.module "nvvm.maxntid" = none)
    (hv : fn.strAttr P.module "nvvm.reqntid" = some v) (hd : ntidDims v = some (C, 1, 1))
    (hC : 0 < C ∧ C ≤ 1024) (hN : N ≤ 2 ^ 31 - C) :
    F.launch (launch2 (max 1 ((N + (C - 1)) / C)) 1 C 1) = true ∧
      N ≤ volume (launch2 (max 1 ((N + (C - 1)) / C)) 1 C 1).grid *
        volume (launch2 (max 1 ((N + (C - 1)) / C)) 1 C 1).block := by
  rw [Kernel.footOf_launch_eq hF hb]
  have hc := Func.checkLaunch_reqntid_of
    (block := (launch2 (max 1 ((N + (C - 1)) / C)) 1 C 1).block) rfl ha hm hv hd ⟨rfl, rfl, rfl⟩
  obtain ⟨hG, hq, hNG⟩ : max 1 ((N + (C - 1)) / C) * C < 2 ^ 31 ∧
      (N + (C - 1)) / C ≤ 2 ^ 31 - 1 ∧ N ≤ max 1 ((N + (C - 1)) / C) * C := by
    have h1 := Nat.div_mul_le_self (N + (C - 1)) C
    have h2 := Nat.lt_mul_div_succ (N + (C - 1)) hC.1
    generalize (N + (C - 1)) / C = q at h1 h2 ⊢
    rw [Nat.mul_add, Nat.mul_one, Nat.mul_comm C q] at h2
    have := Nat.le_mul_of_pos_right q hC.1
    rcases Nat.eq_zero_or_pos q with rfl | hq
    · rw [Nat.max_eq_left (Nat.zero_le 1), Nat.one_mul]
      omega
    · rw [Nat.max_eq_right hq]
      omega
  simp only [Kernel.launchOf, hc, Except.toBool, Bool.and_true]
  simp [Kernel.idxTest, Kernel.oneD, hs, Launch.valid, Launch.sideOk, launch2, volume,
    Launch.maxGrid, Launch.maxBlock]
  exact ⟨⟨decide_eq_true hG, by omega⟩, hNG⟩

end MojoProof.Sym
