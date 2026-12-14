import MojoProof.Kernels.Foot

/-!
# The global index, a thread's cell and a guard's comparison

Theorems of the definitions of MojoProof/Kernels/FootRead.lean and MojoProof/Kernels/Foot.lean
that read an access's index and the guard that bounds it, each for every program, kernel and
launch:

* `Sym.Kernel.sregOf_eval`, `Sym.Kernel.isSreg_eval`: at every valid launch, a call node
  `Kernel.sregOf` reads as a special register at a dimension (`Kernel.isSreg`: at `x`) evaluates
  to the thread's word of that register.
* `Sym.Kernel.cellOf_none`, `Sym.Kernel.cellOf_injective`: a kernel without a literal stride has
  each thread's number as its cell (`Kernel.cellOf`), and distinct threads have distinct cells
  when a block's side is at most the kernel's literal stride.
* `Sym.Kernel.ltPol_slt`, `Sym.Kernel.ultPol_ult`: a comparison `Kernel.ltPol` (`Kernel.ultPol`)
  reads holds signed (unsigned); `Sym.Kernel.cmp_lt`, `Sym.Kernel.cmp_lt_mul`: such a comparison
  with the word of a number below the sign bit, or of a product of two counts, bounds the other
  operand's unsigned value.
* `Sym.Kernel.guardBound_some`: a guard's count (`Kernel.guardBound`) is a word parameter's or a
  literal's.
* `Sym.Kernel.idxCnt_eval`: a bounded index's count (`Kernel.idxCnt B`) below `2 ^ 64` gives
  `B`'s obligations and the value of `B`'s term plus one; `Sym.Kernel.guardExt_idxCnt` and
  `Sym.Kernel.footOf_writes`: such a count's extent is no guard's, so no path writes a buffer
  read at a bounded index.
* `Sym.Kernel.footOf_fits`: each buffer's extent names an argument or is below the bound
  `Kernel.Foot.Pre`'s field `nowrap` asks of it in its space (`Kernel.Extent.fits`), a fact of
  the closed extents only (`Sym.Kernel.footOf_closed`);
  `Sym.Kernel.footOf_exts`: both of `Kernel.footOf`'s checks of extents, of which
  `Sym.Kernel.footOf_writes` and `Sym.Kernel.footOf_fits` are the halves.
* `Sym.Kernel.Foot.Pre.regs`: the start installs each scalar's word in its register.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A special register's node evaluates to the register's word**, for every program `P`,
kernel `fn`, fuel, path context `ctx`, operand `v`, register `r` and dimension `d` that
`Kernel.sregOf` reads (`some (r, d)`): the operand's node is a call `SNode.call lbl pc`, and at
every valid launch `L`, thread number `n`, valuation whose program is `P`, function `fn` and
environment `L.env n`, and node values `vs`, the node evaluates to the `i32` word of register `r`
at `d` of thread `n`: the declaration's return attributes keep it (`SNode.eval_sreg_at`,
`Launch.sreg_bound`). -/
theorem Kernel.sregOf_eval {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {v : SVal} {r : SReg} {d : Dim} (h : Kernel.sregOf P fn fuel ctx v = some (r, d)) :
    ∃ c lbl pc, Kernel.nodeOf fuel ctx v = some (c, .call lbl pc) ∧
      ∀ {L : Launch} {n : Nat} {V : Valuation} (vs : List (Except Fault Val)), L.Valid →
        V.ctx.prog = P → V.fn = fn → V.ctx.env = L.env n →
        (SNode.call lbl pc).eval V vs = .ok (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg r d))) := by
  have hk : ∀ (r : SReg) (d : Dim), r.hi d ≤ 2 ^ 32 := by
    intro r d; cases r <;> cases d <;> decide
  unfold Kernel.sregOf at h
  split at h
  · rename_i c lbl pc hn
    refine ⟨c, lbl, pc, hn, fun {L n V} vs hL hP hF hE => ?_⟩
    split at h
    · rename_i g _ hs
      split at h
      · rename_i hl hf
        split at h
        · rename_i hA
          simp only [Option.some.injEq, Prod.mk.injEq] at h
          obtain ⟨rfl, rfl⟩ := h
          simp only [List.all_eq_true] at hA
          exact SNode.eval_sreg_at hF hP hs hf hl hA.1 hA.2 (hk _ _) hE (Launch.sreg_bound hL n _ _)
        · cases h
      · cases h
    · cases h
  · cases h

/-- **A special register of the `x` dimension evaluates to the register's word**: the premises
and conclusion of `Kernel.sregOf_eval` at `x`, for an operand `Kernel.isSreg` accepts as `r`. -/
theorem Kernel.isSreg_eval {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {v : SVal} {r : SReg} (h : Kernel.isSreg P fn fuel ctx v r = true) :
    ∃ c lbl pc, Kernel.nodeOf fuel ctx v = some (c, .call lbl pc) ∧
      ∀ {L : Launch} {n : Nat} {V : Valuation} (vs : List (Except Fault Val)), L.Valid →
        V.ctx.prog = P → V.fn = fn → V.ctx.env = L.env n →
        (SNode.call lbl pc).eval V vs = .ok (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg r .x))) :=
  Kernel.sregOf_eval (beq_iff_eq.1 h)

/-- **A kernel without a literal stride has each thread's number as its cell**, for every kernel
`fn` with `Kernel.fnStride fn = none` and launch `L`: `Kernel.cellOf fn L` is the identity
(`Nat.div_add_mod'`). -/
theorem Kernel.cellOf_none {fn : Func} (L : Launch) (h : Kernel.fnStride fn = none) :
    Kernel.cellOf fn L = id := by
  funext n
  simp only [Kernel.cellOf, h, Option.getD_none, id]
  exact Nat.div_add_mod' n _

/-- **Distinct threads have distinct cells**, for every kernel `fn` and launch `L` whose block's
side `block.x` is at most the kernel's literal stride `C` if it has one (`h`): the race-freedom
argument of a literal stride. Thread `n`'s cell `n / block.x * C + n % block.x` has remainder
`n % block.x` and quotient `n / block.x` by `C`, as `n % block.x < block.x ≤ C`, and the two give
`n` back (`Nat.div_add_mod`); at a block side 0 the cell is `n`; without a literal stride it is
`n` (`Kernel.cellOf_none`). -/
theorem Kernel.cellOf_injective {fn : Func} {L : Launch}
    (h : ∀ C, Kernel.fnStride fn = some C → L.block .x ≤ C) :
    Function.Injective (Kernel.cellOf fn L) := by
  cases hs : Kernel.fnStride fn with
  | none => rw [Kernel.cellOf_none L hs]; exact Function.injective_id
  | some C =>
    intro a b hab
    simp only [Kernel.cellOf, hs, Option.getD_some] at hab
    rcases Nat.eq_zero_or_pos (L.block .x) with hB | hB
    · simpa only [hB, Nat.div_zero, Nat.mod_zero, Nat.zero_mul, Nat.zero_add] using hab
    have hBC := h C hs
    have hm : ∀ x, (x / L.block .x * C + x % L.block .x) % C = x % L.block .x ∧
        (x / L.block .x * C + x % L.block .x) / C = x / L.block .x := fun x => by
      have hx : x % L.block .x < C := lt_of_lt_of_le (Nat.mod_lt _ hB) hBC
      rw [Nat.add_comm, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt hx,
        Nat.add_mul_div_right _ _ (by omega), Nat.div_eq_of_lt hx, Nat.zero_add]
      exact ⟨rfl, rfl⟩
    have h1 := congrArg (· % C) hab
    have h2 := congrArg (· / C) hab
    simp only [(hm a).1, (hm b).1] at h1
    simp only [(hm a).2, (hm b).2] at h2
    rw [← Nat.div_add_mod a (L.block .x), ← Nat.div_add_mod b (L.block .x), h1, h2]

/-- **A comparison `Kernel.ltPol` reads holds signed**, for every predicate `p`, value `pol` and
words `a`, `b` of a width `w`: if `Kernel.ltPol p pol` and `icmp p a b` is `pol`, then `a` is
below `b` signed. -/
theorem Kernel.ltPol_slt {p : ICmp} {pol : Bool} {w : Nat} {a b : BitVec w}
    (hp : Kernel.ltPol p pol = true) (h : p.holds a b = pol) : a.slt b = true := by
  cases p <;> cases pol <;> simp only [Kernel.ltPol, Kernel.idxLt, beq_iff_eq, reduceCtorEq,
    Option.some.injEq, Bool.false_eq_true] at hp
  · simp only [ICmp.holds] at h
    rw [← Bool.not_eq_true, BitVec.sle_iff_toInt_le] at h
    rw [BitVec.slt_iff_toInt_lt]
    omega
  · exact h

/-- **A comparison `Kernel.ultPol` reads holds unsigned**, for every predicate `p`, value `pol`
and words `a`, `b` of a width `w`: if `Kernel.ultPol p pol` and `icmp p a b` is `pol`, then `a`
is below `b` unsigned. -/
theorem Kernel.ultPol_ult {p : ICmp} {pol : Bool} {w : Nat} {a b : BitVec w}
    (hp : Kernel.ultPol p pol = true) (h : p.holds a b = pol) : a.ult b = true := by
  cases p <;> cases pol <;> simp only [Kernel.ultPol, Kernel.idxLt, beq_iff_eq, reduceCtorEq,
    Option.some.injEq] at hp
  · simp only [ICmp.holds] at h
    rw [← Bool.not_eq_true, BitVec.ule_iff_toNat_le] at h
    rw [BitVec.ult_iff_toNat_lt]
    omega
  · exact h

/-- **A comparison with the word of a number below the sign bit, read signed or unsigned**: for
every predicate `p` and value `pol` that `Kernel.ltPol` or `Kernel.ultPol` reads as below, width
`W`, number `m` below `2 ^ (W - 1)`, word `b` of `W` bits and number `c` at least `b`'s unsigned
value: if `icmp p` of `m`'s word and `b` is `pol`, then `m` is below `c`. Read signed, `m`'s word
is `m` and `b`'s signed value is at most its unsigned one; read unsigned, `m`'s word is `m`. -/
theorem Kernel.cmp_lt {p : ICmp} {pol : Bool} {W m c : Nat} {b : BitVec W}
    (hp : Kernel.ltPol p pol = true ∨ Kernel.ultPol p pol = true) (hm : m < 2 ^ (W - 1))
    (hb : b.toNat ≤ c) (h : p.holds (BitVec.ofNat W m) b = pol) : m < c := by
  have h2 : 2 * m < 2 ^ W := by
    cases W with
    | zero => simp only [Nat.zero_sub, pow_zero, Nat.lt_one_iff] at hm; subst hm; simp
    | succ W => rw [Nat.add_sub_cancel] at hm; rw [Nat.pow_succ]; omega
  have ha : (BitVec.ofNat W m).toNat = m := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  rcases hp with hp | hp
  · have hs := Kernel.ltPol_slt hp h
    rw [BitVec.slt_iff_toInt_lt] at hs
    have h1 : (BitVec.ofNat W m).toInt = m := by
      rw [BitVec.toInt_eq_toNat_cond, ha]
      simp only [h2, ↓reduceIte]
    have h3 : b.toInt ≤ b.toNat := by
      rw [BitVec.toInt_eq_toNat_cond]
      split <;> omega
    omega
  · have hu := Kernel.ultPol_ult hp h
    rw [BitVec.ult_iff_toNat_lt, ha] at hu
    omega

/-- **A comparison with a product of two counts, read signed or unsigned**: for every predicate
`p` and value `pol` that `Kernel.ltPol` or `Kernel.ultPol` reads as below, width `W`, number `m`
below `2 ^ (W - 1)`, numbers `a < A` and `b < B` with `A * B ≤ 2 ^ (W - 1)` and flags `fl`: the
`mul` of `a`'s and `b`'s words of `W` bits is the word of `a * b` (it does not wrap, and no flag
makes it poison), and if `icmp p` of `m`'s word and that word is `pol`, then `m` is below
`a * b`. With bounds the scalars of a footprint give its factors (`Kernel.FootScalar.bound`, as
`2 ^ 31` for words of 32 bits extended to 64), a count that is a product of word parameters
bounds an index; applied twice, at `A * B` for `A`, it bounds an index by a product of three. -/
theorem Kernel.cmp_lt_mul {p : ICmp} {pol : Bool} {W m a b A B : Nat} (fl : IntFlags)
    (hp : Kernel.ltPol p pol = true ∨ Kernel.ultPol p pol = true) (hm : m < 2 ^ (W - 1))
    (ha : a < A) (hb : b < B) (hAB : A * B ≤ 2 ^ (W - 1)) :
    intBin W .mul fl (.bits W (BitVec.ofNat W a)) (.bits W (BitVec.ofNat W b)) =
        .ok (.bits W (BitVec.ofNat W (a * b))) ∧
      (p.holds (BitVec.ofNat W m) (BitVec.ofNat W (a * b)) = pol → m < a * b) := by
  have two : ∀ x, x < 2 ^ (W - 1) → 2 * x < 2 ^ W := fun x hx => by
    cases W with
    | zero => simp only [Nat.zero_sub, pow_zero, Nat.lt_one_iff] at hx; subst hx; simp
    | succ W => rw [Nat.add_sub_cancel] at hx; rw [Nat.pow_succ]; omega
  have hA : A ≤ A * B := Nat.le_mul_of_pos_right A (by omega)
  have hB : B ≤ A * B := Nat.le_mul_of_pos_left B (by omega)
  have hab : a * b < A * B :=
    Nat.lt_of_le_of_lt (Nat.mul_le_mul_left a hb.le) (Nat.mul_lt_mul_of_pos_right ha (by omega))
  refine ⟨intBin_mul_ofNat fl (two a (by omega)) (two b (by omega)) (two (a * b) (by omega)),
    fun h => Kernel.cmp_lt hp hm ?_ h⟩
  rw [BitVec.toNat_ofNat]
  exact Nat.mod_le _ _

/-- **A guard's count is a word parameter's or a literal's**, for every kernel `fn`, fuel,
truncation width `tw`, key `k` and condition `g` whose count `Kernel.guardBound` reads as `cnt`
with scalar `s`: either `Kernel.guardCount` reads the word parameter `q` of width `w`, `cnt` is
`.word q` and `s` is the scalar `q` of width `w` below `Kernel.countBound w tw`; or
`Kernel.guardCount` reads none, `Kernel.guardConst` reads the literal `c`, `cnt` is `.const c`
and there is no scalar. -/
theorem Kernel.guardBound_some {fn : Func} {fuel : Nat} {tw : Option Nat}
    {k : Nat ⊕ (Nat × SVal)} {g : List Summary × SVal × Bool} {cnt : Kernel.Extent}
    {s : Option Kernel.FootScalar} (h : Kernel.guardBound fn fuel tw k g = some (cnt, s)) :
    (∃ q w, Kernel.guardCount fn fuel k g = some (q, w) ∧ cnt = .word q ∧
      s = some ⟨q, w, Kernel.countBound w tw⟩) ∨
    (Kernel.guardCount fn fuel k g = none ∧ ∃ c, Kernel.guardConst fuel tw k g = some c ∧
      cnt = .const c ∧ s = none) := by
  unfold Kernel.guardBound at h
  split at h
  · rename_i q w hq
    cases h
    exact .inl ⟨q, w, hq, rfl, rfl⟩
  · rename_i hq
    obtain ⟨c, hc, he⟩ := Option.map_eq_some_iff.1 h
    cases he
    exact .inr ⟨hq, c, hc, rfl, rfl⟩

/-- **A bounded index's count below `2 ^ 64` is its term plus 1, under its obligations**: for
every bound `B` and arguments `args`, if `Kernel.idxCnt B` is below `2 ^ 64` at `args` (as
`Kernel.Foot.Pre`'s field `nowrap` gives of an extent of 64-bit pointers), `B`'s obligations hold
there (`Kernel.IdxBnd.Ok`) and the count is `B`'s term plus 1. -/
theorem Kernel.idxCnt_eval {B : Kernel.IdxBnd} {args : List Val}
    (h : (Kernel.idxCnt B).eval args < 2 ^ 64) :
    B.Ok args ∧ (Kernel.idxCnt B).eval args = B.hi.eval args + 1 := by
  suffices H : ∀ os : List (Kernel.Extent × Nat),
      (os.foldr (fun o e => Kernel.Extent.ite0 (.div o.1 (.const (2 ^ o.2))) e (.const (2 ^ 64)))
        (.add B.hi (.const 1))).eval args < 2 ^ 64 →
      (∀ o ∈ os, o.1.eval args < 2 ^ o.2) ∧
      (os.foldr (fun o e => Kernel.Extent.ite0 (.div o.1 (.const (2 ^ o.2))) e (.const (2 ^ 64)))
        (.add B.hi (.const 1))).eval args = B.hi.eval args + 1 from H B.obl h
  intro os
  induction os with
  | nil => exact fun _ => ⟨fun o ho => (nomatch ho), rfl⟩
  | cons o os ih =>
    intro h
    simp only [List.foldr_cons, Kernel.Extent.eval] at h ⊢
    by_cases h0 : o.1.eval args / 2 ^ o.2 = 0
    · simp only [h0, ↓reduceIte] at h ⊢
      obtain ⟨h1, h2⟩ := ih h
      refine ⟨fun o' ho' => ?_, h2⟩
      rcases List.mem_cons.1 ho' with rfl | ho'
      · rcases Nat.lt_or_ge (o'.1.eval args) (2 ^ o'.2) with hl | hl
        · exact hl
        · exact absurd h0 (Nat.div_pos hl (Nat.two_pow_pos _)).ne'
      · exact h1 o' ho'
    · simp only [h0, ↓reduceIte] at h
      exact absurd h (lt_irrefl _)

/-- **A bounded index's extent is no count times a size**: `Kernel.guardExt` refuses the extent
`Kernel.idxCnt B` times a literal size, for every bound `B` (its count is a sum or an `ite0`). -/
theorem Kernel.guardExt_idxCnt (B : Kernel.IdxBnd) (n : Nat) :
    Kernel.guardExt (.mul (Kernel.idxCnt B) (.const n)) = false := by
  rcases B with ⟨hi, w, ex, _ | ⟨o, os⟩⟩ <;> rfl

/-- **Each buffer's extent passes `Kernel.footOf`'s two checks of extents**, for every program
`P`, kernel `fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: each
buffer of `F` that a path writes has an extent `Kernel.guardExt` accepts, and each buffer of `F`
has an extent `Kernel.Extent.fits` accepts in its space. `Kernel.footOf_writes` and
`Kernel.footOf_fits` are its two halves. -/
theorem Kernel.footOf_exts {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) :
    ∀ e ∈ F.bufs, (e.writes = true → Kernel.guardExt e.extent = true) ∧
      e.extent.fits P.layout e.space = true := by
  obtain ⟨maps, hF⟩ : ∃ maps, Kernel.footWith P fn maps paths = some F := ⟨_, Kernel.footOf_with hF⟩
  unfold Kernel.footWith at hF
  split at hF
  · cases hF
  split at hF
  · cases hF
  · split at hF
    · cases hF
    · rename_i bufs _
      split at hF
      · cases hF
      rename_i hw
      dsimp only at hF
      split at hF
      · cases hF
        have hw' : (∀ x ∈ bufs, x.writes = true → Kernel.guardExt x.extent = true) ∧
            ∀ x ∈ bufs, x.extent.fits P.layout x.space = true := by
          simpa using hw
        exact fun e he => ⟨hw'.1 e he, hw'.2 e he⟩
      · cases hF

/-- **A written buffer's extent is a count times a size**, for every program `P`, kernel `fn`,
list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: each buffer of `F` that a
path writes has an extent `Kernel.guardExt` accepts, a word parameter's or a literal's count times
a literal size, never a bounded index's (`Kernel.idxCnt`). -/
theorem Kernel.footOf_writes {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) :
    ∀ e ∈ F.bufs, e.writes = true → Kernel.guardExt e.extent = true :=
  fun e he => (Kernel.footOf_exts hF e he).1

/-- **Every buffer's extent passes `Kernel.Extent.fits`**, for every program `P`, kernel `fn`,
list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: each buffer of `F` has an
extent that names an argument or is below the bound `Kernel.Foot.Pre`'s field `nowrap` asks of it
in its space. It bounds the closed extents only (`Kernel.footOf_closed`): of an extent that names
an argument it says nothing, and `Kernel.footOf` may give one that is at or above the bound at
every arguments (MojoProofTest/FootFits.lean, `addOver`), which no caller meets. -/
theorem Kernel.footOf_fits {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) :
    ∀ e ∈ F.bufs, e.extent.fits P.layout e.space = true :=
  fun e he => (Kernel.footOf_exts hF e he).2

/-- **The start installs each scalar's word in its register**: `Kernel.Foot.Pre.scalar_regs`
without the argument: every thread of `g` runs with one frame `f`, and every register `r` that
names the parameter of a scalar of `F` holds a word in `f`. -/
theorem Kernel.Foot.Pre.regs {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c))
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∀ k < g.threads.size, ∃ t f, g.threads[k]? = some (.run t) ∧ t.frames = [f] ∧
      ∀ r q, Kernel.paramOf fn r = some q → (F.scalars.map (·.param)).contains q = true →
        ∃ w b, f.regs r = some (.bits w b) := by
  intro k hk
  obtain ⟨t, f, h1, h2, h3⟩ := Kernel.Foot.Pre.scalar_regs hF hP h hfn k hk
  refine ⟨t, f, h1, h2, fun r q hq hc => ?_⟩
  obtain ⟨s, hs, rfl⟩ : ∃ s ∈ F.scalars, s.param = q := by
    simpa using hc
  obtain ⟨v, -, -, hv⟩ := h3 s hs r hq
  exact ⟨s.width, v, hv⟩

end MojoProof.Sym
