import MojoProof.Kernels.FootOf
import MojoProof.Sem.Confluence
import MojoProof.Sem.Op
import MojoProof.Sem.Schedule
import MojoProof.Sym.DagRun

/-!
# A load of data bytes gives a word, which a bitcast and a float operation keep

What a load reads from bytes that are data (`.byte`, no `undef`, `poison` or pointer byte), for
every layout, memory, thread, address space and pointer:

* `Mem.load_scalar_bits`: a load that succeeds, of a type whose bytes decode as a scalar of at
  least `8` times its store size bits, gives a word when the block's bytes over the access are
  data (by `Kernel.scalarOf_data`: a scalar of at least `8 n` bits from `n` data bytes is a
  word); `Mem.load_int_bits` and `Mem.load_fp_bits` at the integer and floating-point types
  whose width is a multiple of 8. At another width a nonzero padding bit makes the load `poison`
  (`scalarOf`).
* `bitcast_int_fp`, `bitcast_fp_int`: a bitcast between a floating-point type and the integer of
  its width gives the word back.
* `floatBin_bits`: a float operation without `nnan` or `ninf` of two words that succeeds gives a
  word of its type's width, for every operation, oracle number and product.
* `FrameSteps.bitcast_word`, `FrameSteps.fbin_word`: the two along a run of one frame past the
  statement (`FrameSteps.past`), at the run's end, when no later statement or block defines the
  operands.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A load of data bytes gives a word**: for every layout `l`, memory `m`, thread, address
space, type `t` whose bytes decode as a scalar of `w` bits (`scalarOf w`) with `8` times its
store size at most `w`, pointer `p`, alignment and value `v`: a load of `t` at `p` that succeeds
with `v`, from block `x` of `m` whose bytes from `p`'s offset over the type's store size are data,
gives a word of `w` bits. The load reads the block's bytes there (`Mem.load_inv`). -/
theorem Mem.load_scalar_bits {l : Layout} {m : Mem} {who : Who} {a : Nat} {t : Ty} {w : Nat}
    {p : Ptr} {al : Option Nat} {v : Val} (hdec : ∀ bs, l.decode t bs = Layout.scalarOf w bs)
    (hn : 8 * l.stored t ≤ w) (h : m.load l who a t p al = .ok v) {x : Sem.Block}
    (hx : m.blocks p.block = some x)
    (hd : ∀ i < l.stored t, ∃ b, x.bytes (p.off.toNat + i) = .byte b) :
    ∃ b : BitVec w, v = .bits w b := by
  obtain ⟨blk, hc, hv⟩ := Mem.load_inv h
  rw [(Mem.check_block hc).1, Option.some.injEq] at hx
  subst hx
  obtain ⟨b, hb⟩ := Kernel.scalarOf_data (w := w) (bs := blk.read p.off.toNat (l.stored t))
    (fun y hy => by
      simp only [Block.read, List.mem_map, List.mem_range] at hy
      obtain ⟨i, hi, rfl⟩ := hy
      exact hd i hi) (by simpa [Block.read] using hn)
  rw [hdec, hb, Option.some.injEq] at hv
  exact ⟨b, hv.symm⟩

/-- **A load of an integer from data bytes is a word**: `Mem.load_scalar_bits` at `.int w` for
every width `w` that is a multiple of 8, with the data bytes over the `w / 8` bytes the load
reads. -/
theorem Mem.load_int_bits {l : Layout} {m : Mem} {who : Who} {a w : Nat} {p : Ptr}
    {al : Option Nat} {v : Val} (hw : w % 8 = 0) (h : m.load l who a (.int w) p al = .ok v)
    {x : Sem.Block} (hx : m.blocks p.block = some x)
    (hd : ∀ i < w / 8, ∃ b, x.bytes (p.off.toNat + i) = .byte b) :
    ∃ b : BitVec w, v = .bits w b := by
  have hs : l.stored (.int w) = w / 8 := by
    show (w + 7) / 8 = w / 8
    omega
  exact Mem.load_scalar_bits (fun _ => rfl) (by omega) h hx (hs ▸ hd)

/-- **A load of a floating-point value from data bytes is a word**: `Mem.load_scalar_bits` at
`.fp f` for every floating-point type `f` whose width is a multiple of 8, with the data bytes over
the bytes the load reads. -/
theorem Mem.load_fp_bits {l : Layout} {m : Mem} {who : Who} {a : Nat} {f : FloatTy} {p : Ptr}
    {al : Option Nat} {v : Val} (hw : f.fmt.bitWidth % 8 = 0)
    (h : m.load l who a (.fp f) p al = .ok v) {x : Sem.Block} (hx : m.blocks p.block = some x)
    (hd : ∀ i < f.fmt.bitWidth / 8, ∃ b, x.bytes (p.off.toNat + i) = .byte b) :
    ∃ b : BitVec f.fmt.bitWidth, v = .bits f.fmt.bitWidth b := by
  have hs : l.stored (.fp f) = f.fmt.bitWidth / 8 := by
    show (f.fmt.bitWidth + 7) / 8 = f.fmt.bitWidth / 8
    omega
  exact Mem.load_scalar_bits (fun _ => rfl) (by omega) h hx (hs ▸ hd)

/-- **A bitcast of a word to a float keeps it**: for every layout and floating-point type `f`,
`bitcast` from the integer of `f`'s width to `f` gives the word back (`bitcast_bits`: both
types have `f`'s width). -/
theorem bitcast_int_fp {l : Layout} {f : FloatTy} (b : BitVec f.fmt.bitWidth) :
    bitcast l (.int f.fmt.bitWidth) (.fp f) (.bits _ b) = .ok (.bits _ b) :=
  bitcast_bits l (s := .int f.fmt.bitWidth) (t := .fp f) (w := f.fmt.bitWidth) rfl rfl rfl b

/-- **A bitcast of a float's word to an integer keeps it**: `bitcast_int_fp` the other way, from
`f` to the integer of its width. -/
theorem bitcast_fp_int {l : Layout} {f : FloatTy} (b : BitVec f.fmt.bitWidth) :
    bitcast l (.fp f) (.int f.fmt.bitWidth) (.bits _ b) = .ok (.bits _ b) :=
  bitcast_bits l (s := .fp f) (t := .int f.fmt.bitWidth) (w := f.fmt.bitWidth) rfl rfl rfl b

/-- **A float operation of two words is a word**: for every floating-point type `t`, operation
`op`, flags `fm` with neither `nnan` nor `ninf`, words `a` and `b` of any widths, products `px`,
`py` and oracle number `n`, a `floatBin` that succeeds gives a word of `t`'s width: no operand is
`undef` or `poison`, and `withFlags` keeps the result (`Val.ofFloat`). With `nnan` a NaN operand
makes it `poison`. -/
theorem floatBin_bits {t : FloatTy} {op : FBinOp} {fm : FastMath} {w w' : Nat} {a : BitVec w}
    {b : BitVec w'} {px py : Option (Val × Val)} {n : Nat} {v : Val} (hn : fm.nnan = false)
    (hi : fm.ninf = false) (h : floatBin t op fm (.bits w a) (.bits w' b) px py n = .ok v) :
    ∃ c : BitVec t.fmt.bitWidth, v = .bits t.fmt.bitWidth c := by
  have hw : ∀ args r, withFlags (fmt := t.fmt) fm args r = some r := by
    intro args r
    simp [withFlags, FastMath.poisons, hn, hi]
  simp only [floatBin, hw, bind, Except.bind, pure, Except.pure] at h
  repeat' (first | split at h | (simp only [throw, throwThe, MonadExceptOf.throw] at h))
  all_goals first
    | (cases h; done)
    | (cases h; exact ⟨_, rfl⟩)

/-- **A bitcast a run of one frame passed keeps the word it read**: under `FrameSteps.past`'s
premises, with `f`'s function accepted by `Func.ssa`, if statement `i` of `d`'s block is
`%x = bitcast s %a to t₀` between scalar types of `n` bits in the context's layout
(`bitcast_bits`), with `a ≠ x` and no later statement of the block and no label of rank above
`d`'s defining `a`: when `f'` holds an `n`-bit word at `a`, it holds the same word at `x`. -/
theorem FrameSteps.bitcast_word {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    {f f' : Frame} {rest rest' : List Frame} {rk : Nat → Nat} {d v i a x n : Nat}
    {b : LLVM.Block} {s t₀ : Ty} (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (ht' : t'.frames = f' :: rest') (hr : f.fn.forwardBy rk = true) (hss : f.fn.ssa = true)
    (hc : f.fn.cutAt rk d = true) (hlt : rk f.label < rk d) (hv : v ∈ w) (hle : rk d < rk v)
    (hb : f.fn.blocks.find? (·.label == d) = some b) (hi : i < b.stmts.size)
    (hp : phiCount f.fn d ≤ i) (hst : b.stmts[i].inst = .cast .bitcast (.mk s (.loc a)) t₀)
    (hmd : b.stmts[i].checkMd = .ok ()) (hres : b.stmts[i].res = some x) (hax : a ≠ x)
    (hs : c.prog.layout.scalarBits s = n) (ht : t₀.scalar = true)
    (htn : c.prog.layout.scalarBits t₀ = n)
    (hk : ∀ j (hj : j < b.stmts.size), i < j → b.stmts[j].res ≠ some a)
    (hu : ∀ u, rk d < rk u → f.fn.definesAt u a = false) {y : BitVec n}
    (ha : f'.regs a = some (.bits n y)) : f'.regs x = some (.bits n y) := by
  obtain ⟨sc, k, g, g', m'', he, hsr, hK, hD⟩ := h.past hf ht' hr hc hlt hv hle hb hi hp
  have ra : sc.regs a = some (.bits n y) := by
    rw [hsr, ← hK a (by rw [hres]; exact fun e => hax (Option.some.inj e).symm) hk hu]
    exact ha
  have he' := exec_cast (c := c) (s := sc) (k := k) (f := g) hmd hst (evalV_loc ra)
    (bitcast_bits c.prog.layout hs ht htn y)
  obtain rfl := (Eff.next.inj (Except.ok.inj (he.symm.trans he'))).1
  rw [hD hss x hres]
  simp [Frame.set, hres]

/-- **A float operation a run of one frame passed gives a word**: under `FrameSteps.past`'s
premises, with `f`'s function accepted by `Func.ssa`, if statement `i` of `d`'s block is
`%x = op fm ft %a₁, %a₂` on floats `ft`, without `nnan` or `ninf`, with `a₁` and `a₂` other than
`x` and neither defined by a later statement of the block or a label of rank above `d`'s: when
`f'` holds words at `a₁` and `a₂`, it holds a word of `ft`'s width at `x` (`floatBin_bits`). -/
theorem FrameSteps.fbin_word {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    {f f' : Frame} {rest rest' : List Frame} {rk : Nat → Nat} {d v i a₁ a₂ x n₁ n₂ : Nat}
    {b : LLVM.Block} {op : FBinOp} {fm : FastMath} {ft : FloatTy}
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (ht' : t'.frames = f' :: rest') (hr : f.fn.forwardBy rk = true) (hss : f.fn.ssa = true)
    (hc : f.fn.cutAt rk d = true) (hlt : rk f.label < rk d) (hv : v ∈ w) (hle : rk d < rk v)
    (hb : f.fn.blocks.find? (·.label == d) = some b) (hi : i < b.stmts.size)
    (hp : phiCount f.fn d ≤ i) (hst : b.stmts[i].inst = .fbin op fm (.fp ft) (.loc a₁) (.loc a₂))
    (hmd : b.stmts[i].checkMd = .ok ()) (hres : b.stmts[i].res = some x)
    (hn : fm.nnan = false) (hin : fm.ninf = false) (h₁ : a₁ ≠ x) (h₂ : a₂ ≠ x)
    (hk₁ : ∀ j (hj : j < b.stmts.size), i < j → b.stmts[j].res ≠ some a₁)
    (hk₂ : ∀ j (hj : j < b.stmts.size), i < j → b.stmts[j].res ≠ some a₂)
    (hu₁ : ∀ u, rk d < rk u → f.fn.definesAt u a₁ = false)
    (hu₂ : ∀ u, rk d < rk u → f.fn.definesAt u a₂ = false) {y₁ : BitVec n₁} {y₂ : BitVec n₂}
    (ha₁ : f'.regs a₁ = some (.bits n₁ y₁)) (ha₂ : f'.regs a₂ = some (.bits n₂ y₂)) :
    ∃ z : BitVec ft.fmt.bitWidth, f'.regs x = some (.bits ft.fmt.bitWidth z) := by
  obtain ⟨sc, k, g, g', m'', he, hsr, hK, hD⟩ := h.past hf ht' hr hc hlt hv hle hb hi hp
  have r₁ : sc.regs a₁ = some (.bits n₁ y₁) := by
    rw [hsr, ← hK a₁ (by rw [hres]; exact fun e => h₁ (Option.some.inj e).symm) hk₁ hu₁]
    exact ha₁
  have r₂ : sc.regs a₂ = some (.bits n₂ y₂) := by
    rw [hsr, ← hK a₂ (by rw [hres]; exact fun e => h₂ (Option.some.inj e).symm) hk₂ hu₂]
    exact ha₂
  have hel : (Ty.fp ft).elt = .fp ft := rfl
  rw [hD hss x hres]
  unfold exec at he
  simp only [hmd, hst, hel, evalV_loc r₁, evalV_loc r₂, bind, Except.bind, pure,
    Except.pure] at he
  split at he
  · cases he
  · rename_i z hz
    obtain ⟨rfl, -⟩ := Eff.next.inj (Except.ok.inj he)
    obtain ⟨z', rfl⟩ := floatBin_bits hn hin hz
    exact ⟨z', by simp [Frame.set, hres]⟩

end MojoProof.Sym
