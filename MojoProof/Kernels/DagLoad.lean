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
* `FrameSteps.word_at`: either one at the statement defining a register, its block, position and
  operands computed (`Func.wordAt`: `Func.defAt`, `Stmt.wordOps` and the checks);
  `FrameSteps.word_chain` composes it along `Func.wordChain`, a register's word from words at a
  list of base registers.
* `exec_load_inv`: a `load` that steps read its operand's address and set its result to what the
  load gave (the converse of `exec_load`); `FrameSteps.load_at`: a run that enters a block by an
  edge and leaves it holds at its end what a load of the block read there, at a block that need
  not be a cut.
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

/-- The block label and the position in its block of the statement of function `fn` whose result
is `r`: the first block, in the array's order, with such a statement, and its first one; `none`
when no statement has result `r`. -/
def _root_.MojoProof.LLVM.Func.defAt (fn : Func) (r : Nat) : Option (Nat × Nat) :=
  fn.blocks.toList.findSome? fun b =>
    (b.stmts.toList.findIdx? (·.res == some r)).map fun i => (b.label, i)

/-- The operands whose words statement `st` turns into a word, at layout `l`, each with the word's
width, and the result's width: `[(a, n)]` and `n` for `bitcast s %a to t₀` between scalar types of
`n` bits each (`bitcast_bits`), `[(a₁, n), (a₂, n)]` and `n` for a float operation on `%a₁` and
`%a₂` of a floating-point type of `n` bits without `nnan` or `ninf` (`floatBin_bits`); `none` for
every other statement. A shape, not a run: it reads neither the operator nor the other flags, so
it accepts `reassoc`, which execution refuses, and `frem`, which it refuses on word operands
(`FastMath.check`, `floatBin`); the result
is a word only at a statement that ran without a fault (`floatBin_bits`' premise, as
`FrameSteps.word_chain`'s run gives). -/
def _root_.MojoProof.LLVM.Stmt.wordOps (l : Layout) (st : Stmt) :
    Option (List (Nat × Nat) × Nat) :=
  match st.inst with
  | .cast .bitcast (.mk s (.loc a)) t₀ =>
    if t₀.scalar && l.scalarBits t₀ == l.scalarBits s then
      some ([(a, l.scalarBits s)], l.scalarBits s)
    else none
  | .fbin _ fm (.fp ft) (.loc a₁) (.loc a₂) =>
    if !fm.nnan && !fm.ninf then
      some ([(a₁, ft.fmt.bitWidth), (a₂, ft.fmt.bitWidth)], ft.fmt.bitWidth)
    else none
  | _ => none

/-- **The word step at a register**, for function `fn`, layout `l`, rank `rk`, labels `lo` (the
run's first) and `v` (one the run takes) and register `x`: the statement defining `x`
(`Func.defAt`) in the first block labelled with its label `d`, its operands and width
(`Stmt.wordOps`), when its result is `x`, its metadata check passes, the cut check accepts `d`
(`Func.cutAt`), `rk lo < rk d < rk v`, the statement is at or after `d`'s `phi`s, and no operand
is `x`, the result of a later statement of the block or defined by a block of rank above `d`'s;
else `none`. Each position is computed, none given. -/
def _root_.MojoProof.LLVM.Func.wordAt (fn : Func) (l : Layout) (rk : Nat → Nat) (lo v x : Nat) :
    Option (List (Nat × Nat) × Nat) :=
  match fn.defAt x with
  | none => none
  | some (d, i) =>
    match fn.blocks.find? (·.label == d) with
    | none => none
    | some b =>
      match b.stmts[i]? with
      | none => none
      | some st =>
        match st.wordOps l with
        | none => none
        | some (ops, n) =>
          if st.res = some x ∧ st.checkMd.isOk = true ∧ fn.cutAt rk d = true ∧ rk lo < rk d ∧
              rk d < rk v ∧ phiCount fn d ≤ i ∧ ∀ a ∈ ops.map Prod.fst, a ≠ x ∧
                (∀ j (hj : j < b.stmts.size), i < j → b.stmts[j].res ≠ some a) ∧
                ∀ u ∈ fn.blocks.toList, rk d < rk u.label → fn.definesAt u.label a = false then
            some (ops, n)
          else none

/-- **Registers whose words give a register's word**: `fuel` steps of `Func.wordAt` from register
`x` of width `n` down to the registers and widths of `base`: `(x, n)` is in `base`, or
`Func.wordAt` gives operands of `x` and the width `n` and each operand passes at `fuel - 1`. -/
def _root_.MojoProof.LLVM.Func.wordChain (fn : Func) (l : Layout) (rk : Nat → Nat) (lo v : Nat)
    (base : List (Nat × Nat)) : Nat → Nat → Nat → Bool
  | 0, x, n => decide ((x, n) ∈ base)
  | fuel + 1, x, n => decide ((x, n) ∈ base) ||
    match fn.wordAt l rk lo v x with
    | some (ops, n') => n' == n && ops.all fun p => fn.wordChain l rk lo v base fuel p.1 p.2
    | none => false

private theorem wordOps_some {l : Layout} {st : Stmt} {ops : List (Nat × Nat)} {n : Nat}
    (h : st.wordOps l = some (ops, n)) :
    (∃ s a t₀, st.inst = .cast .bitcast (.mk s (.loc a)) t₀ ∧ t₀.scalar = true ∧
      l.scalarBits t₀ = l.scalarBits s ∧ ops = [(a, l.scalarBits s)] ∧ n = l.scalarBits s) ∨
    ∃ op fm ft a₁ a₂, st.inst = .fbin op fm (.fp ft) (.loc a₁) (.loc a₂) ∧ fm.nnan = false ∧
      fm.ninf = false ∧ ops = [(a₁, ft.fmt.bitWidth), (a₂, ft.fmt.bitWidth)] ∧
      n = ft.fmt.bitWidth := by
  unfold Stmt.wordOps at h
  split at h
  · rename_i s a t₀ hi
    split at h
    · rename_i hc
      simp only [Bool.and_eq_true, beq_iff_eq] at hc
      cases h
      exact .inl ⟨s, a, t₀, hi, hc.1, hc.2, rfl, rfl⟩
    · cases h
  · rename_i op fm ft a₁ a₂ hi
    split at h
    · rename_i hc
      simp only [Bool.and_eq_true, Bool.not_eq_true'] at hc
      cases h
      exact .inr ⟨op, fm, ft, a₁, a₂, hi, hc.1, hc.2, rfl, rfl⟩
    · cases h
  · cases h

private theorem wordAt_some {fn : Func} {l : Layout} {rk : Nat → Nat} {lo v x : Nat}
    {ops : List (Nat × Nat)} {n : Nat} (h : fn.wordAt l rk lo v x = some (ops, n)) :
    ∃ d i b st, fn.blocks.find? (·.label == d) = some b ∧ b.stmts[i]? = some st ∧
      st.wordOps l = some (ops, n) ∧ st.res = some x ∧ st.checkMd.isOk = true ∧
      fn.cutAt rk d = true ∧ rk lo < rk d ∧ rk d < rk v ∧ phiCount fn d ≤ i ∧
      ∀ a ∈ ops.map Prod.fst, a ≠ x ∧
        (∀ j (hj : j < b.stmts.size), i < j → b.stmts[j].res ≠ some a) ∧
        ∀ u ∈ fn.blocks.toList, rk d < rk u.label → fn.definesAt u.label a = false := by
  unfold Func.wordAt at h
  split at h
  · cases h
  · rename_i d i _
    split at h
    · cases h
    · rename_i b hb
      split at h
      · cases h
      · rename_i st hst
        split at h
        · cases h
        · rename_i ops' n' hw
          split at h
          · rename_i hc
            cases h
            exact ⟨d, i, b, st, hb, hst, hw, hc⟩
          · cases h

/-- **A run of one frame past the statement defining a register gives its word**: for every
context `c`, run `FrameSteps c t m w t' m'` of one frame from frames `f :: rest` to
`f' :: rest'`, rank `rk` at which the order check accepts `f`'s function, with `f`'s function
accepted by `Func.ssa`, label `v` the run takes and register `x`, if `Func.wordAt` at the
context's layout, `rk`, `f`'s label and `v` gives `x`'s operands `ops` and width `n`: when `f'`
holds at each operand a word of its width, it holds an `n`-bit word at `x`
(`FrameSteps.bitcast_word` at a `bitcast`, `FrameSteps.fbin_word` at a float operation, at the
block and position `Func.wordAt` found). -/
theorem FrameSteps.word_at {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    {f f' : Frame} {rest rest' : List Frame} {rk : Nat → Nat} {v x n : Nat}
    {ops : List (Nat × Nat)} (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (ht' : t'.frames = f' :: rest') (hr : f.fn.forwardBy rk = true) (hss : f.fn.ssa = true)
    (hv : v ∈ w) (hw : f.fn.wordAt c.prog.layout rk f.label v x = some (ops, n))
    (ha : ∀ p ∈ ops, ∃ y : BitVec p.2, f'.regs p.1 = some (.bits p.2 y)) :
    ∃ z : BitVec n, f'.regs x = some (.bits n z) := by
  obtain ⟨d, i, b, st, hb, hst, hop, hres, hmd, hc, hlt, hle, hp, hops⟩ := wordAt_some hw
  obtain ⟨hi, rfl⟩ := Array.getElem?_eq_some_iff.1 hst
  have hmd' : b.stmts[i].checkMd = .ok () := by
    cases e : b.stmts[i].checkMd with
    | ok u => rfl
    | error _ => rw [e] at hmd; cases hmd
  have hk : ∀ a ∈ ops.map Prod.fst, a ≠ x ∧
      (∀ j (hj : j < b.stmts.size), i < j → b.stmts[j].res ≠ some a) ∧
      ∀ u, rk d < rk u → f.fn.definesAt u a = false :=
    fun a ha' => ⟨(hops a ha').1, (hops a ha').2.1, Func.definesAt_past (hops a ha').2.2⟩
  rcases wordOps_some hop with ⟨s, a, t₀, hin, hts, hsb, rfl, rfl⟩ |
    ⟨op, fm, ft, a₁, a₂, hin, hnn, hni, rfl, rfl⟩
  · obtain ⟨hax, hka, hua⟩ := hk a (by simp)
    obtain ⟨y, hy⟩ := ha (a, c.prog.layout.scalarBits s) (by simp)
    exact ⟨y, h.bitcast_word hf ht' hr hss hc hlt hv hle hb hi hp hin hmd' hres hax rfl hts hsb
      hka hua hy⟩
  · obtain ⟨h₁, hk₁, hu₁⟩ := hk a₁ (by simp)
    obtain ⟨h₂, hk₂, hu₂⟩ := hk a₂ (by simp)
    obtain ⟨y₁, hy₁⟩ := ha (a₁, ft.fmt.bitWidth) (by simp)
    obtain ⟨y₂, hy₂⟩ := ha (a₂, ft.fmt.bitWidth) (by simp)
    exact h.fbin_word hf ht' hr hss hc hlt hv hle hb hi hp hin hmd' hres hnn hni h₁ h₂ hk₁ hk₂
      hu₁ hu₂ hy₁ hy₂

/-- **A run of one frame past a register's definitions gives its word from its base registers'**:
under `FrameSteps.word_at`'s premises but `Func.wordAt`'s, when `f'` holds at each register of
`base` a word of its width, it holds an `n`-bit word at every register `x` that
`Func.wordChain` accepts at width `n` (`FrameSteps.word_at` at each step, by induction on the
fuel). -/
theorem FrameSteps.word_chain {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    {f f' : Frame} {rest rest' : List Frame} {rk : Nat → Nat} {v : Nat}
    {base : List (Nat × Nat)} (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (ht' : t'.frames = f' :: rest') (hr : f.fn.forwardBy rk = true) (hss : f.fn.ssa = true)
    (hv : v ∈ w) (hbase : ∀ p ∈ base, ∃ y : BitVec p.2, f'.regs p.1 = some (.bits p.2 y)) :
    ∀ {fuel x n : Nat}, f.fn.wordChain c.prog.layout rk f.label v base fuel x n = true →
      ∃ z : BitVec n, f'.regs x = some (.bits n z) := by
  intro fuel
  induction fuel with
  | zero => intro x n hc; exact hbase (x, n) (of_decide_eq_true hc)
  | succ fuel ih =>
    intro x n hc
    simp only [Func.wordChain, Bool.or_eq_true] at hc
    rcases hc with hc | hc
    · exact hbase (x, n) (of_decide_eq_true hc)
    · split at hc
      · rename_i ops n' hw
        simp only [Bool.and_eq_true, beq_iff_eq, List.all_eq_true] at hc
        obtain ⟨rfl, hc⟩ := hc
        exact h.word_at hf ht' hr hss hv hw fun p hp => ih (hc p hp)
      · cases hc

/-- **A `load` that steps read its operand's address and set its result to the load's value**,
the converse of `exec_load`, for every context, scope `s`, thread number, frame `f` and statement
`st` whose instruction is a `load` of type `t` through an operand `p` of type `ptr a` with
alignment `al`: if `exec` gives the next frame `g` on a memory `m'`, `p` evaluates to a value `pv`
whose address (`Val.addr?`) is `q`, the load of `t` at `q` from `s`'s memory succeeds with `v`, and
`g` is `f` with `st`'s result set to `v` (no `fmul contract` operands) at the next position. -/
theorem exec_load_inv {c : Ctx} {s : Scope} {k : Nat} {f g : Frame} {st : Stmt} {m' : Mem}
    {vol : Bool} {t : Ty} {a : Nat} {p : Value} {al : Option Nat}
    (hi : st.inst = .load vol t (.mk (.ptr a) p) al) (h : exec c s k f st = .ok (.next g m')) :
    ∃ pv q v, evalV s (.ptr a) p = .ok pv ∧ pv.addr? = .ok q ∧
      s.mem.load c.prog.layout c.who a t q (some (c.prog.layout.alignOf al t)) = .ok v ∧
      g = { f.set st.res (some v) none with pc := f.pc + 1 } := by
  cases hmd : st.checkMd with
  | error e => simp [exec, hmd, bind, Except.bind] at h
  | ok u =>
    cases hp : evalV s (.ptr a) p with
    | error e => simp [exec, hmd, hi, hp, bind, Except.bind] at h
    | ok pv =>
      cases hq : pv.addr? with
      | error e => simp [exec, hmd, hi, hp, hq, bind, Except.bind] at h
      | ok q =>
        cases hv : s.mem.load c.prog.layout c.who a t q (some (c.prog.layout.alignOf al t)) with
        | error e => simp [exec, hmd, hi, hp, hq, hv, bind, Except.bind] at h
        | ok v =>
          refine ⟨pv, q, v, rfl, hq, hv, ?_⟩
          simp only [exec, hmd, hi, hp, hq, hv, bind, Except.bind, pure, Except.pure] at h
          split at h
          · cases h
          · cases h
            rfl

/-- **A run past a load holds the loaded value**, for every context `c`, rank `rk` and run
`FrameSteps c t m w t' m'` of a frame `f` whose function the order check accepts at `rk`
(`Func.forwardBy`) and the single-definition check accepts (`Func.ssa`), with labels
`w = w₀ ++ d :: v :: w'` that enter block `d` after the first label and leave it for `v`: if
statement `i` of `d`'s block `b`, not one of its `phi`s, is a `load` of type `ty` through an operand
`p` of type `ptr a` with alignment `al` into `%x`, the run's prefix
`FrameSteps c t m (w₀ ++ [d]) t₂ m₂` ends at a frame `g` of `f`'s function at `d` and position `i`,
where `p` evaluates to `pv` with address `q` and the load of `ty` at `q` from `m₂` gives `val`, and
the run's last frame `f'` holds `val` at `%x`. The block need not be a cut, as
`FrameSteps.past_at`'s is: the run enters `d` by an edge (`FrameSteps.leave`) and runs to the
statement (`FrameSteps.exec_at_run`), whose step is the load's (`exec_load_inv`), and no later
statement or block sets `%x` (`FrameSteps.regs_def`). -/
theorem FrameSteps.load_at {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat} {f f' : Frame}
    {rest rest' : List Frame} {rk : Nat → Nat} {w₀ w' : List Nat} {d v i x : Nat}
    {b : LLVM.Block} {vol : Bool} {ty : Ty} {a : Nat} {p : Value} {al : Option Nat}
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (ht' : t'.frames = f' :: rest')
    (hr : f.fn.forwardBy rk = true) (hs : f.fn.ssa = true) (hw : w = w₀ ++ d :: v :: w')
    (h0 : w₀ ≠ []) (hb : f.fn.blocks.find? (·.label == d) = some b) (hi : i < b.stmts.size)
    (hp : phiCount f.fn d ≤ i) (hld : b.stmts[i].inst = .load vol ty (.mk (.ptr a) p) al)
    (hres : b.stmts[i].res = some x) :
    ∃ t₂ m₂ g pv q val, FrameSteps c t m (w₀ ++ [d]) t₂ m₂ ∧ t₂.frames = g :: rest ∧
      g.fn = f.fn ∧ g.label = d ∧ g.pc = i ∧ evalV (c.scope m₂ g t₂.k) (.ptr a) p = .ok pv ∧
      pv.addr? = .ok q ∧
      m₂.load c.prog.layout c.who a ty q (some (c.prog.layout.alignOf al ty)) = .ok val ∧
      f'.regs x = some val := by
  obtain ⟨w₁, u, rfl⟩ := (List.eq_nil_or_concat w₀).resolve_left h0
  obtain ⟨t₀, m₀, g₀, b₀, t₁, m₁, f₁, -, -, -, -, -, -, -, h₁, hP, hfn₁, hl₁, hp₁, hR⟩ :=
    h.leave hf (w₀ := w₁) (u := u) (v := d) (w' := v :: w') (by rw [hw]; simp)
  have hb₁ : f₁.fn.blocks.find? (·.label == f₁.label) = some b := by rw [hfn₁, hl₁]; exact hb
  obtain ⟨t₂, m₂, g, t₃, m₃, f₃, -, hR₂, h₂, hg, hgl, hgp, -, h₃, hfn₃, hl₃, hp₃, ⟨m'', he⟩,
    hR₃, -⟩ := hR.exec_at_run h₁ hb₁ (by simp) (by rw [hp₁]; exact hp) hi
  obtain ⟨pv, q, val, hpv, hq, hv, hf₃⟩ := exec_load_inv hld he
  have hx : f₃.regs x = some val := by rw [hf₃, hres]; simp [Frame.set]
  have hb₃ : f₃.fn.blocks.find? (·.label == f₃.label) = some b := by
    rw [hfn₃, hl₃, hfn₁, hl₁]; exact hb
  have e := hR₃.regs_def h₃ ht' (by rw [hfn₃, hfn₁]; exact hr) (by rw [hfn₃, hfn₁]; exact hs)
    hb₃ hi (by omega) hres
  refine ⟨t₂, m₂, g, pv, q, val, ?_, h₂, hg.trans hfn₁, hgl.trans hl₁, hgp, hpv, hq, hv,
    e.trans hx⟩
  rw [hl₁] at hR₂
  simpa using hP.append (by simp) hR₂

end MojoProof.Sym
