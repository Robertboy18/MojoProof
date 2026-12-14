import MojoProof.Kernels.FootIdx

/-!
# A footprint's launch: its shape, each thread's cell and the index's element

The facts a launch of a footprint's launch test (`Sym.Kernel.launchOf`) gives, and the
element of a thread's index below a count, for every footprint `Sym.Kernel.footOf` gives
(MojoProof/Kernels/Foot.lean):

* `Sym.Kernel.Foot.launch_valid`: the launch is valid and one-dimensional;
  `Sym.Kernel.Foot.launch_stride`: at a kernel's literal stride `C` (`Sym.Kernel.fnStride`),
  `block.x ≤ C` and `grid.x * C < 2 ^ 31`; `Sym.Kernel.Foot.launch_cap`: `block.x` is at most
  the bound on the block that the kernel's launch check asks (`Sym.Kernel.blockCap`), so
  `tid.x` is below both (`Sym.Kernel.Foot.tid_cap`); `Sym.Kernel.Foot.cell_word`: each thread's
  `ctaid.x * S + tid.x`, at the stride `S` the literal one or `ntid.x`, is its cell
  (`Sym.Kernel.cellOf`), below `2 ^ 42`, and below `2 ^ 31` for a kernel that multiplies
  `ctaid.x` in 32 bits.
* `Sym.Kernel.Foot.index_word` and `Sym.Kernel.Foot.index_in`: at every launch of a footprint's
  launch test, the IR's global index `ctaid.x * ntid.x + tid.x` of each thread (the operations
  `isGidx` reads in a kernel without a literal stride, on the words of its special registers)
  is the thread's number, below `2 ^ 42`; below a count under the sign
  bit of the index's truncation, the truncation and its sign extension give it back, and its
  element is inside the count's elements and aligned in them; two threads' elements are apart.
  `Sym.Kernel.Foot.index_nowrap`: below the count, at an extent of `nowrap`, the element's
  offset passes the checks of a `getelementptr inbounds`, `nusw` or `nuw` (`gepPtr`), at each
  buffer of a footprint's caller (`Sym.Kernel.Foot.Pre.gep_nowrap`); there the `getelementptr`
  of an index below the count from the buffer's block, and an access's `getelementptr` node on
  them, are the element's pointer at every memory of the caller's shape at the block
  (`Sym.Kernel.Foot.Pre.gep_eq`, `Sym.Kernel.Foot.Pre.gep_node`).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A launch of a footprint's launch test is valid and one-dimensional**: for every program
`P`, kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives and launch
`L` of its launch test (`F.launch L`), `L` is valid (`Launch.Valid`, by `Launch.Valid.of_valid`
from `Launch.valid` in `Kernel.launchOf`) and its grid and block have side 1 in `y` and `z`
(`Kernel.oneD`). -/
theorem Kernel.Foot.launch_valid {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true) :
    L.Valid ∧ (L.grid .y = 1 ∧ L.grid .z = 1) ∧ (L.block .y = 1 ∧ L.block .z = 1) := by
  replace hL := Kernel.footOf_launch hF hL
  simp only [Kernel.launchOf, Kernel.oneD, Bool.and_eq_true, beq_iff_eq] at hL
  obtain ⟨⟨⟨-, ⟨⟨gy, gz⟩, by1⟩, bz⟩, hv⟩, -⟩ := hL
  exact ⟨Launch.Valid.of_valid hv, ⟨gy, gz⟩, ⟨by1, bz⟩⟩

/-- **A launch of a footprint's launch test, for a kernel with a literal stride**: for every
program `P`, kernel `fn` with the literal stride `C` (`Kernel.fnStride`), list of paths, footprint
`F` that `Kernel.footOf P fn paths` gives and launch `L` of its launch test, `block.x ≤ C` and
`grid.x * C < 2 ^ 31` (`Kernel.idxTest`). -/
theorem Kernel.Foot.launch_stride {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {C : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hs : Kernel.fnStride fn = some C) : L.block .x ≤ C ∧ L.grid .x * C < 2 ^ 31 := by
  replace hL := Kernel.footOf_launch hF hL
  simp only [Kernel.launchOf, Kernel.idxTest, hs, Bool.and_eq_true, decide_eq_true_eq] at hL
  exact hL.1.1.1

/-- **A launch of a footprint's launch test is within its kernel's bound on the block**: for
every program `P`, kernel `fn` with the bound `X` on its block that its launch check asks
(`Kernel.blockCap`), list of paths, footprint `F` that `Kernel.footOf P fn paths` gives and launch
`L` of its launch test, `block.x ≤ X`. The launch test asks `Func.checkLaunch`
(`Kernel.launchOf`): with `"nvvm.reqntid"` its block's `x` side is the value's, and with
`"nvvm.maxntid"` its thread count is at most the value's product, where the block's other sides
are 1 (`Kernel.Foot.launch_valid`). -/
theorem Kernel.Foot.launch_cap {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {X : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hc : Kernel.blockCap P.module fn = some X) : L.block .x ≤ X := by
  obtain ⟨-, -, hb⟩ := Kernel.Foot.launch_valid hF hL
  have hc' := Kernel.footOf_launch hF hL
  simp only [Kernel.launchOf, Bool.and_eq_true] at hc'
  have hk : fn.checkLaunch P.module L.block fn.params.length = .ok () := by
    revert hc'
    cases fn.checkLaunch P.module L.block fn.params.length with
    | ok u => intro _; rfl
    | error _ => intro h; cases h.2
  unfold Kernel.blockCap at hc
  split at hc
  next v ha hm hv =>
    obtain ⟨⟨x, y, z⟩, hd, rfl⟩ := Option.map_eq_some_iff.1 hc
    simp [Func.checkLaunch, Func.ntidLimit, annotDims, ha, hv, hm, hd, bind, Except.bind, pure,
      Except.pure] at hk
    exact hk.1.le
  next v ha hm hv =>
    obtain ⟨⟨x, y, z⟩, hd, rfl⟩ := Option.map_eq_some_iff.1 hc
    simp [Func.checkLaunch, Func.ntidLimit, annotDims, ha, hv, hm, hd, bind, Except.bind, pure,
      Except.pure] at hk
    simp only [volume, hb.1, hb.2, Nat.mul_one] at hk
    exact hk
  next => exact absurd hc (by simp)

/-- **A thread's `tid.x` is below a literal stride and its kernel's bound on the block**, for
every program `P`, kernel `fn` with the literal stride `C` (`Kernel.fnStride`), list of paths,
footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test and thread
number `n` below the launch's thread count: `tid.x` is `n % block.x`, below `block.x`, which is
at most `C` (`Kernel.Foot.launch_stride`) and at most the bound on the block that the launch
check asks, if any (`Kernel.blockCap`, `Kernel.Foot.launch_cap`). -/
theorem Kernel.Foot.tid_cap {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n C : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) (hs : Kernel.fnStride fn = some C) :
    (L.env n).sreg .tid .x < min C ((Kernel.blockCap P.module fn).getD C) := by
  obtain ⟨-, hg, hb⟩ := Kernel.Foot.launch_valid hF hL
  obtain ⟨hBC, -⟩ := Kernel.Foot.launch_stride hF hL hs
  have hBX : L.block .x ≤ (Kernel.blockCap P.module fn).getD C := by
    cases hc : Kernel.blockCap P.module fn with
    | none => exact hBC
    | some X => exact Kernel.Foot.launch_cap hF hL hc
  simp only [volume, hg.1, hg.2, hb.1, hb.2, Nat.mul_one] at hn
  have hB : 0 < L.block .x := Nat.pos_of_ne_zero fun h0 => by simp [h0] at hn
  have htd : (L.env n).sreg .tid .x = n % L.block .x := by
    simp only [Launch.env, coord, volume, hg.1, hg.2, hb.1, hb.2, Nat.mul_one, Nat.mod_mod]
  rw [htd]
  exact lt_of_lt_of_le (Nat.mod_lt _ hB) (Nat.le_min.2 ⟨hBC, hBX⟩)

/-- **A thread's `tid.x` is below a literal stride**, for every program `P`, kernel `fn` with the
literal stride `C` (`Kernel.fnStride`), list of paths, footprint `F` that `Kernel.footOf P fn
paths` gives, launch `L` of its launch test and thread number `n` below the launch's thread
count (`Kernel.Foot.tid_cap`). -/
theorem Kernel.Foot.tid_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n C : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) (hs : Kernel.fnStride fn = some C) :
    (L.env n).sreg .tid .x < C :=
  lt_of_lt_of_le (Kernel.Foot.tid_cap hF hL hn hs) (Nat.min_le_left _ _)

/-- **A thread's cell is its global index, below its bounds**, for every program `P`, kernel
`fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its
launch test and thread number `n` below the launch's thread count: thread `n`'s
`ctaid.x * S + tid.x` is its cell (`Kernel.cellOf`) at the stride `S`, the kernel's literal one
(`Kernel.fnStride`) or else `ntid.x`; `S < 2 ^ 31`; the cell is below `2 ^ 42`, and below
`2 ^ 31` when the kernel multiplies `ctaid.x` in 32 bits (`Kernel.fn32`). The launch is
one-dimensional (`Kernel.Foot.launch_valid`), so `ctaid.x` is `n / block.x`, `tid.x` is
`n % block.x` and `ntid.x` is `block.x`; without a literal stride the cell is `n`
(`Launch.index_oneDim`, `Launch.index_lt`, `Kernel.idxTest`); with one, `C`, it is below
`(n / block.x + 1) * C ≤ grid.x * C < 2 ^ 31` (`Kernel.Foot.launch_stride`). -/
theorem Kernel.Foot.cell_word {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) :
    (L.env n).sreg .ctaid .x * (Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x) +
        (L.env n).sreg .tid .x = Kernel.cellOf fn L n ∧
      (Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x) < 2 ^ 31 ∧
      Kernel.cellOf fn L n < 2 ^ 42 ∧ (Kernel.fn32 fn = true → Kernel.cellOf fn L n < 2 ^ 31) := by
  obtain ⟨hv, hg, hb⟩ := Kernel.Foot.launch_valid hF hL
  have hi := Launch.index_oneDim hg hb hn
  have h42 := Launch.index_lt hv n .x
  obtain ⟨-, -, hk⟩ := Launch.sreg_lt hv n .x
  cases hs : Kernel.fnStride fn with
  | none =>
    have hc : Kernel.cellOf fn L n = n := congrFun (Kernel.cellOf_none L hs) n
    simp only [Option.getD_none, hc]
    refine ⟨hi, by omega, by omega, fun h32 => ?_⟩
    have hL' := Kernel.footOf_launch hF hL
    simp only [Kernel.launchOf, Kernel.idxTest, hs, h32, Bool.and_eq_true, Bool.not_true,
      Bool.false_or, decide_eq_true_eq] at hL'
    simp only [volume, hg.1, hg.2, hb.1, hb.2, Nat.mul_one] at hn
    exact lt_of_lt_of_le hn hL'.1.1.1
  | some C =>
    obtain ⟨hBC, hGC⟩ := Kernel.Foot.launch_stride hF hL hs
    simp only [Option.getD_some]
    simp only [volume, hg.1, hg.2, hb.1, hb.2, Nat.mul_one] at hn
    have hB : 0 < L.block .x := Nat.pos_of_ne_zero fun h0 => by simp [h0] at hn
    have hct : (L.env n).sreg .ctaid .x = n / L.block .x := by
      simp only [Launch.env, coord, volume, hg.1, hg.2, hb.1, hb.2, Nat.mul_one]
      exact Nat.mod_eq_of_lt ((Nat.div_lt_iff_lt_mul hB).2 hn)
    have htd : (L.env n).sreg .tid .x = n % L.block .x := by
      simp only [Launch.env, coord, volume, hg.1, hg.2, hb.1, hb.2, Nat.mul_one, Nat.mod_mod]
    have hq : n / L.block .x + 1 ≤ L.grid .x := (Nat.div_lt_iff_lt_mul hB).2 hn
    have hr : n % L.block .x < C := lt_of_lt_of_le (Nat.mod_lt _ hB) hBC
    have hm := Nat.mul_le_mul_right C hq
    rw [Nat.succ_mul] at hm
    have hC : C ≤ L.grid .x * C := Nat.le_mul_of_pos_left C (by omega)
    have hcell : Kernel.cellOf fn L n < 2 ^ 31 := by
      simp only [Kernel.cellOf, hs, Option.getD_some]
      omega
    refine ⟨by rw [hct, htd]; simp only [Kernel.cellOf, hs, Option.getD_some], by omega,
      by omega, fun _ => hcell⟩

/-- **A thread's number is at most its cell**, for every program `P`, kernel `fn`, list of paths,
footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test and thread
number `n`: `n ≤ Kernel.cellOf fn L n`. Without a literal stride the cell is `n`
(`Kernel.cellOf_none`); with one, `C`, the launch test asks `block.x ≤ C`
(`Kernel.Foot.launch_stride`), so `n / block.x * C + n % block.x` is at least
`block.x * (n / block.x) + n % block.x`, which is `n` (`Nat.div_add_mod`). A bound on the cell is
therefore one on the number. -/
theorem Kernel.Foot.le_cell {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true) (n : Nat) :
    n ≤ Kernel.cellOf fn L n := by
  cases hs : Kernel.fnStride fn with
  | none => exact (congrFun (Kernel.cellOf_none L hs) n).symm.le
  | some C =>
    simp only [Kernel.cellOf, hs, Option.getD_some]
    calc n = L.block .x * (n / L.block .x) + n % L.block .x := (Nat.div_add_mod n _).symm
      _ ≤ n / L.block .x * C + n % L.block .x := by
        rw [Nat.mul_comm]
        exact Nat.add_le_add_right
          (Nat.mul_le_mul_left _ (Kernel.Foot.launch_stride hF hL hs).1) _

/-- **The global index of each thread is its number**, for every program `P`, kernel `fn`, list
of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test
(`F.launch L`), thread number `n` below the launch's thread count and flags `fl`, `fl'`: on the
i32 words of thread `n`'s `ctaid.x`, `ntid.x` and `tid.x`, the `zext` of `ctaid.x` and the `sext`
of `ntid.x` to i64, their `mul`, and its `add` with the `zext` of `tid.x` to i64 (the operations
`Kernel.isGidx` reads in a kernel without a literal stride) give the i64 word of `n`, and
`n < 2 ^ 42`. It is `Launch.index_ops`,
`Launch.index_oneDim` and `Launch.index_lt` at the launch `Kernel.Foot.launch_valid` gives. -/
theorem Kernel.Foot.index_word {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) (fl fl' : IntFlags) :
    (do
      let c ← intCast .zext 64 (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg .ctaid .x)))
      let k ← intCast .sext 64 (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg .ntid .x)))
      let p ← intBin 64 .mul fl c k
      let t ← intCast .zext 64 (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg .tid .x)))
      intBin 64 .add fl' p t) = .ok (.bits 64 (BitVec.ofNat 64 n)) ∧ n < 2 ^ 42 := by
  obtain ⟨hv, hg, hb⟩ := Kernel.Foot.launch_valid hF hL
  obtain ⟨ht, hc, hk, hm, ha⟩ := Launch.index_ops hv n .x fl fl'
  have he := Launch.index_oneDim hg hb hn
  refine ⟨?_, he ▸ Launch.index_lt hv n .x⟩
  simp only [hc, hk, hm, ht, ha, he, bind, Except.bind]

/-- **An index below its count is inside its buffer and aligned**, for every index `n`, count
`c`, truncation width `w`, element size `size` and alignment `a` with `n < c ≤ 2 ^ (w - 1)` and
`a` dividing `size`: the `trunc` to `w` bits of the i64 word of `n` and its `sext` back to i64
give that word (`Kernel.intCast_sext_trunc`), its element's bytes `n * size` to
`n * size + size` are inside the count's `c * size`, and `a` divides `n * size`. With
`Kernel.Foot.index_word`, the bound a footprint's scalar gives (`Kernel.FootScalar`) and its
guard, an access at a thread's index inside its extent at its alignment. -/
theorem Kernel.Foot.index_in {n c w size a : Nat} (hn : n < c) (hc : c ≤ 2 ^ (w - 1))
    (ha : size % a = 0) :
    (intCast .trunc w (.bits 64 (BitVec.ofNat 64 n)) >>= intCast .sext 64) =
        pure (.bits 64 (BitVec.ofNat 64 n)) ∧
      n * size + size ≤ c * size ∧ n * size % a = 0 := by
  refine ⟨Kernel.intCast_sext_trunc ?_, ?_, ?_⟩
  · rw [BitVec.toNat_ofNat]
    exact lt_of_le_of_lt (Nat.mod_le _ _) (lt_of_lt_of_le hn hc)
  · rw [← Nat.succ_mul]
    exact Nat.mul_le_mul_right size hn
  · exact Nat.mod_eq_zero_of_dvd (Dvd.dvd.mul_left (Nat.dvd_of_mod_eq_zero ha) n)

/-- **An index below its count makes a `getelementptr` that does not wrap**, for every index `n`,
count `c`, positive element size `size`, index width `iw` and address `ad` with `n < c`,
`c * size < 2 ^ (iw - 1)` (`Kernel.Foot.Pre`'s `nowrap`, at the extent `c * size`) and
`ad + c * size ≤ 2 ^ iw` (`Mem.FitsIn`, `ad` the block's address in the access's space): the
element's offset `n * size` is inside the signed range of `iw` bits (`outS`, the check of
`gepPtr` on the product of an index and its size and on the running sum, for `inbounds` and
`nusw`), and the address plus it is below `2 ^ iw` (the check of `gepPtr` on the address, for
`inbounds`, `nusw` and `nuw`). -/
theorem Kernel.Foot.index_nowrap {n c size iw ad : Nat} (hn : n < c) (hs : 0 < size)
    (hc : c * size < 2 ^ (iw - 1)) (had : ad + c * size ≤ 2 ^ iw) :
    outS iw ((n * size : Nat) : Int) = false ∧ (ad : Int) + ((n * size : Nat) : Int) < 2 ^ iw ∧
      0 ≤ (ad : Int) + ((n * size : Nat) : Int) := by
  have hlt : n * size < c * size := Nat.mul_lt_mul_of_pos_right hn hs
  have h1 : ((n * size : Nat) : Int) < 2 ^ (iw - 1) := by exact_mod_cast lt_trans hlt hc
  have h2 : ((ad + n * size : Nat) : Int) < 2 ^ iw := by
    exact_mod_cast (by omega : ad + n * size < 2 ^ iw)
  have h3 : (0 : Int) ≤ 2 ^ (iw - 1) := by positivity
  refine ⟨?_, by push_cast at h2; exact h2, by omega⟩
  unfold outS
  simp only [Bool.not_eq_false', decide_eq_true_eq]
  exact ⟨by omega, h1⟩

/-- **A footprint's caller makes its buffers' `getelementptr`s not wrap**, for every footprint
`F`, kernel `fn`, layout `l`, arguments and memory `m` of `F.Pre`, buffer `e` of `F` whose extent
is a count term `cnt` times a positive `size` and index `n` below `cnt`'s value
(`Kernel.Extent.eval`: the word argument `q` at `cnt = .word q`, the literal `c` at
`cnt = .const c`): `e`'s argument names a block `c` of `m` whose address in `e`'s space (the base
`Mem.addr` takes) and the offset `n * size` pass the checks of `gepPtr` for pointers of that
space (`Kernel.Foot.index_nowrap` at the field `nowrap`): the offset inside the signed range of
the pointer's width, and the address plus it inside the unsigned range. -/
theorem Kernel.Foot.Pre.gep_nowrap {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    {cnt : Kernel.Extent} {size n : Nat}
    (hx : e.extent = .mul cnt (.const size)) (hs : 0 < size)
    (hn : n < cnt.eval args) :
    ∃ c blk, Kernel.argBlock fn args e.param = some c ∧ m.blocks c = some blk ∧
      outS (l.ptr e.space).1 ((n * size : Nat) : Int) = false ∧
      (((if e.space = blk.space then blk.addr else blk.gaddr : Nat) : Int) +
        ((n * size : Nat) : Int) < 2 ^ (l.ptr e.space).1) ∧
      0 ≤ ((if e.space = blk.space then blk.addr else blk.gaddr : Nat) : Int) +
        ((n * size : Nat) : Int) := by
  obtain ⟨c, hc, hlt, blk, hb, hfit⟩ := h.nowrap e he
  rw [hx] at hlt hfit
  simp only [Kernel.Extent.eval] at hlt hfit
  exact ⟨c, blk, hc, hb, Kernel.Foot.index_nowrap hn hs hlt hfit⟩

/-- **A buffer's `getelementptr` below its count is the element's pointer**, for every footprint
`F`, kernel `fn`, layout `l`, arguments and memory `m` of `F.Pre`, buffer `e` of `F` of space 0 or
1 whose extent is a count term `cnt` (the word argument `q` at `.word q`, the literal `c` at
`.const c`) times the positive size of a type `src`, at pointers of at least 64 bits in `e`'s
space, index `n` below `cnt`'s value (`Kernel.Extent.eval`) and `2 ^ 63`, and flags: `e`'s argument
names a block `c`, and on every memory of `m`'s shape at `c` (`Mem.SameShape`: the block's space,
size and addresses) the `getelementptr` of `src` from `⟨c, 0⟩` by `n`'s i64 word is the pointer
`n * l.size src` bytes into `c`, not poison: no check of the flags fails (`gep_buffer`, from the
fields `bufs` and `nowrap`), and the shape is all of a memory that `gep` reads (`gep_shape`). -/
theorem Kernel.Foot.Pre.gep_eq {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    {cnt : Kernel.Extent} {src : Ty} (hx : e.extent = .mul cnt (.const (l.size src)))
    (hs : 0 < l.size src) (hsp : e.space = 0 ∨ e.space = 1) (hw : 64 ≤ (l.ptr e.space).1) {n : Nat}
    (hn : n < cnt.eval args) (h63 : n < 2 ^ 63) (fl : GepFlags) :
    ∃ c, Kernel.argBlock fn args e.param = some c ∧ ∀ M : Mem, m.SameShape (· = c) M →
      gep l M fl src e.space [.bits 64 (BitVec.ofNat 64 n)] (.ptr ⟨c, 0⟩) =
        .ok (.ptr ⟨c, ((n * l.size src : Nat) : Int)⟩) := by
  obtain ⟨c, hc, hB, -⟩ := h.bufs e he
  obtain ⟨c', hc', hlt, blk, hb, hfit⟩ := h.nowrap e he
  rw [hc] at hc'
  cases hc'
  refine ⟨c, hc, fun M hM => ?_⟩
  rw [hx] at hB hlt hfit
  simp only [Kernel.Extent.eval] at hB hlt hfit
  have hsp1 : blk.space = 1 := by
    obtain ⟨blk', hb', h1, -⟩ := hB
    rw [hb] at hb'
    cases hb'
    exact h1
  have hfit' : ∃ blk, m.blocks c = some blk ∧ (if e.space = 1 then blk.addr else blk.gaddr) +
      cnt.eval args * l.size src ≤ 2 ^ (l.ptr e.space).1 :=
    ⟨blk, hb, by rw [hsp1] at hfit; exact hfit⟩
  have hin : n * l.size src < cnt.eval args * l.size src :=
    Nat.mul_lt_mul_of_pos_right hn hs
  have hpow : 2 ^ (l.ptr e.space).1 = 2 * 2 ^ ((l.ptr e.space).1 - 1) := by
    rw [← Nat.pow_succ']
    congr 1
    omega
  have hg := gep_buffer (M := m) (fl := fl) (src := src) (K := n) (w := 64) rfl hB.bufferIn
    hsp hfit' hw (by omega) (by omega) hin
  rw [← hg]
  exact (gep_shape hM (x := .ptr ⟨c, 0⟩) rfl l fl src e.space _).symm

/-- **An access's `getelementptr` node is the element's pointer**: `Kernel.Foot.Pre.gep_eq` at a
summary's `getelementptr` node (`SNode.gep`, `SNode.eval_gep_at`), for every valuation `V` of `fn`
and a program `P` whose layout is `F.Pre`'s, whose memory has `m`'s shape at the buffer's block: if
the node's statement is a one-index `getelementptr` of `src` on a pointer of `e`'s space, its base
evaluates to `⟨c, 0⟩` for `e`'s block `c` and its index to `n`'s i64 word, the node evaluates to
the pointer `n * P.layout.size src` bytes into `c`. -/
theorem Kernel.Foot.Pre.gep_node {F : Kernel.Foot} {fn : Func} {P : Program} {args : List Val}
    {m : Mem} (h : F.Pre fn P.layout args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    {cnt : Kernel.Extent} {src : Ty} (hx : e.extent = .mul cnt (.const (P.layout.size src)))
    (hs : 0 < P.layout.size src) (hsp : e.space = 0 ∨ e.space = 1)
    (hw : 64 ≤ (P.layout.ptr e.space).1) {n : Nat} (hn : n < cnt.eval args)
    (h63 : n < 2 ^ 63) {V : Valuation} (hfn : V.fn = fn) (hP : V.ctx.prog = P)
    {vs : List (Except Fault Val)} {lbl pc : Nat} {base idx : SVal} {dst : Option Nat}
    {fl : GepFlags} {pv : Value} {ix : TValue} {md : List (String × Nat)}
    (hst : fn.stmtAt lbl pc = some ⟨dst, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩)
    (hi : idx.eval V vs = .ok (.bits 64 (BitVec.ofNat 64 n))) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) (hb : base.eval V vs = .ok (.ptr ⟨c, 0⟩))
    (hM : m.SameShape (· = c) V.mem) :
    (SNode.gep lbl pc base idx).eval V vs =
      .ok (.ptr ⟨c, ((n * P.layout.size src : Nat) : Int)⟩) := by
  obtain ⟨c', hc', hg⟩ := Kernel.Foot.Pre.gep_eq h he hx hs hsp hw hn h63 fl
  rw [hc] at hc'
  cases hc'
  exact SNode.eval_gep_at hfn hP hst hi hb (hg V.mem hM)

-- The 1a68e190 forms of `gep_nowrap`, `gep_eq` and `gep_node`, at a word argument's count.
example {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {q size n : Nat}
    (hx : e.extent = .mul (.word q) (.const size)) (hs : 0 < size)
    (hn : n < Kernel.wordArg args q) :
    ∃ c blk, Kernel.argBlock fn args e.param = some c ∧ m.blocks c = some blk ∧
      outS (l.ptr e.space).1 ((n * size : Nat) : Int) = false ∧
      (((if e.space = blk.space then blk.addr else blk.gaddr : Nat) : Int) +
        ((n * size : Nat) : Int) < 2 ^ (l.ptr e.space).1) ∧
      0 ≤ ((if e.space = blk.space then blk.addr else blk.gaddr : Nat) : Int) +
        ((n * size : Nat) : Int) :=
  Kernel.Foot.Pre.gep_nowrap h he hx hs hn

example {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {q : Nat}
    {src : Ty} (hx : e.extent = .mul (.word q) (.const (l.size src))) (hs : 0 < l.size src)
    (hsp : e.space = 0 ∨ e.space = 1) (hw : 64 ≤ (l.ptr e.space).1) {n : Nat}
    (hn : n < Kernel.wordArg args q) (h63 : n < 2 ^ 63) (fl : GepFlags) :
    ∃ c, Kernel.argBlock fn args e.param = some c ∧ ∀ M : Mem, m.SameShape (· = c) M →
      gep l M fl src e.space [.bits 64 (BitVec.ofNat 64 n)] (.ptr ⟨c, 0⟩) =
        .ok (.ptr ⟨c, ((n * l.size src : Nat) : Int)⟩) :=
  Kernel.Foot.Pre.gep_eq h he hx hs hsp hw hn h63 fl

example {F : Kernel.Foot} {fn : Func} {P : Program} {args : List Val}
    {m : Mem} (h : F.Pre fn P.layout args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {q : Nat}
    {src : Ty} (hx : e.extent = .mul (.word q) (.const (P.layout.size src)))
    (hs : 0 < P.layout.size src) (hsp : e.space = 0 ∨ e.space = 1)
    (hw : 64 ≤ (P.layout.ptr e.space).1) {n : Nat} (hn : n < Kernel.wordArg args q)
    (h63 : n < 2 ^ 63) {V : Valuation} (hfn : V.fn = fn) (hP : V.ctx.prog = P)
    {vs : List (Except Fault Val)} {lbl pc : Nat} {base idx : SVal} {dst : Option Nat}
    {fl : GepFlags} {pv : Value} {ix : TValue} {md : List (String × Nat)}
    (hst : fn.stmtAt lbl pc = some ⟨dst, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩)
    (hi : idx.eval V vs = .ok (.bits 64 (BitVec.ofNat 64 n))) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) (hb : base.eval V vs = .ok (.ptr ⟨c, 0⟩))
    (hM : m.SameShape (· = c) V.mem) :
    (SNode.gep lbl pc base idx).eval V vs =
      .ok (.ptr ⟨c, ((n * P.layout.size src : Nat) : Int)⟩) :=
  Kernel.Foot.Pre.gep_node h he hx hs hsp hw hn h63 hfn hP hst hi hc hb hM

end MojoProof.Sym
