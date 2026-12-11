import MojoProof.Kernels.FootLoopAcc

/-!
# The pins of a counted loop's rounds from the path into the loop

docs/proofs/safe.md, "The footprint through a counted loop (plan)", the first half of its sixth
layer. `Kernel.accLoop_word` and `Kernel.accLoop_cell` ask of the valuation at a round's head
that each pin's register hold a word of the pin's width (`hpw`) and satisfy the pin's bound when
its obligations hold (`hpin`). Here both are given at every head after the path into the loop,
from that path: the value a pin's register has at the loop's entry is the one its last block
gives it (`Kernel.regOut`), whose bound `Kernel.idxUb` reads on the path's context with its last
exit made `ret` (`Kernel.idxUb_holds`, the guards by `Kernel.idxGuard_holds`), and the rounds
keep it when no `phi` and no block of the round sets the register (`Kernel.pinsKept`).

* `Sym.Kernel.pinsKept`: no `phi` of the function and no block of the round sets a pin's
  register; `Sym.Kernel.pinsKept_lookup`: then neither sets the register of a pin found.
* `Sym.Kernel.regOut`, `Sym.Valuation.afterWith_regs_out`: the operand a block leaves in a
  register and its value after the block.
* `Sym.Kernel.pins_rounds`: a pin's word and bound at the loop's entry hold at every head.
* `Sym.Kernel.pins_entry`: the pins' words and bounds at the loop's entry from the path into it.
* `Sym.Kernel.pins_loop`: the two together, layer 3's `hpin` and `hpw` at every head, from the
  entry taken at the flag off then the last block's exit at the flag `c`.
* `Sym.Kernel.roundWith_entry_regs`, `Sym.Kernel.pins_loop_with`: the same at the entry taken
  at the flag `c` throughout (`Valuation.roundWith c` of the path, `Kernel.loopOf_counter`'s),
  where the flag agrees with the flag off on the path (`Kernel.FlagAgrees`).

What is not here: a path into the loop of one block (its last block is its first, which
`Kernel.pins_entry` does not take); the pins' words from the reader (`Kernel.pins_hw`) and the
join with the counter's heads of `Kernel.loopOf_counter_args` are in
MojoProof/Kernels/FootLoopJoin.lean.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **Whether a loop's rounds keep the pins' registers**: for function `F`, header summary `H`
and round path `B`, no `phi` of `F` sets the register of a pin of `pins` (`Func.phiSets`) and no
summary of `H :: B` sets it (`Summary.regs`). -/
def Kernel.pinsKept {α : Type} (F : Func) (H : Summary) (B : List (Nat × List Cond × Summary))
    (pins : List (Nat × α)) : Bool :=
  pins.all fun q =>
    !Func.phiSets F q.1 && (H :: B.map (·.2.2)).all (fun S => (S.regs.lookup q.1).isNone)

/-- **A pin found keeps its register**: when `Kernel.pinsKept F H B pins` holds, for every
register `r` and pin `b` that `pins` gives `r`, no `phi` of `F` and no summary of `H :: B` sets
`r`. -/
theorem Kernel.pinsKept_lookup {α : Type} {F : Func} {H : Summary}
    {B : List (Nat × List Cond × Summary)} {r : Nat} {b : α} :
    ∀ {pins : List (Nat × α)}, Kernel.pinsKept F H B pins = true → pins.lookup r = some b →
      Func.phiSets F r = false ∧
        (H :: B.map (·.2.2)).all (fun S => (S.regs.lookup r).isNone) = true
  | [], _, hl => by simp at hl
  | (k, b') :: pins, hk, hl => by
    simp only [Kernel.pinsKept, List.all_cons, Bool.and_eq_true] at hk
    simp only [List.lookup] at hl
    split at hl
    · rename_i he
      have hr : r = k := beq_iff_eq.1 he
      subst hr
      simp only [Bool.not_eq_true'] at hk
      exact ⟨hk.1.1, by simpa only [List.all_cons, Bool.and_eq_true] using hk.1.2⟩
    · exact Kernel.pinsKept_lookup (pins := pins) (by simpa [Kernel.pinsKept] using hk.2) hl

/-- The operand summary `S` leaves in register `r`: its entry for `r` (`Summary.regs`), else the
register itself. -/
def Kernel.regOut (S : Summary) (r : Nat) : SVal := (S.regs.lookup r).getD (.reg r)

/-- **A register after a block**, for every flag `c`, valuation `V`, summary `S` and register
`r`: it holds the value of `Kernel.regOut S r` on the block's node values, none when that value
is a fault. -/
theorem Valuation.afterWith_regs_out (c : Bool) (V : Valuation) (S : Summary) (r : Nat) :
    (V.afterWith c S).regs r = ((Kernel.regOut S r).eval V (vals V S.nodes)).toOption := by
  show (V.after S).regs r = _
  simp only [Valuation.after, regVal, Kernel.regOut]
  cases S.regs.lookup r with
  | some x => rfl
  | none =>
    simp only [Option.getD, SVal.eval]
    cases V.regs r <;> rfl

/-- **The pins at every head of a loop**, for every flag `c`, header `h`, header summary `H`,
round path `B`, valuation `V₀` (the loop's entry) whose function is `F`, pins `pins` whose
registers the rounds keep (`Kernel.pinsKept`) and arguments `args`: when at `V₀` each pin `(r,
B')` found has a value `u` of `r` that is a word of `B'`'s width and satisfies `B'` when its
obligations hold (`h0`), then at the head after every number `n` of rounds
(`Valuation.roundWith c h H B`'s `n`-th iterate) each pin's register satisfies its pin under the
pin's obligations (layer 3's `hpin`) and holds a word of the pin's width (`hpw`), by
`Valuation.iterate_regs_keep`. -/
theorem Kernel.pins_rounds {c : Bool} {h : Nat} {H : Summary}
    {B : List (Nat × List Cond × Summary)} {V₀ : Valuation} {F : Func}
    {pins : List (Nat × Kernel.IdxBnd)} {args : List Val} (hF : V₀.fn = F)
    (hk : Kernel.pinsKept F H B pins = true)
    (h0 : ∀ r B', pins.lookup r = some B' → ∃ u, V₀.regs r = some u ∧
      (B'.Ok args → B'.Holds args u) ∧ ∃ b : BitVec B'.width, u = .bits B'.width b)
    (n : Nat) :
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith c h H B)^[n] V₀).regs r = some u → B'.Ok args → B'.Holds args u) ∧
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith c h H B)^[n] V₀).regs r = some u →
        ∃ b : BitVec B'.width, u = .bits B'.width b) := by
  have key : ∀ r B', pins.lookup r = some B' → ∃ u,
      ((Valuation.roundWith c h H B)^[n] V₀).regs r = some u ∧
      (B'.Ok args → B'.Holds args u) ∧ ∃ b : BitVec B'.width, u = .bits B'.width b := by
    intro r B' hl
    obtain ⟨hP, hS⟩ := Kernel.pinsKept_lookup hk hl
    obtain ⟨u, hu, hh, hb⟩ := h0 r B' hl
    exact ⟨u, Valuation.iterate_regs_keep hF hP hS hu n, hh, hb⟩
  refine ⟨fun r B' hl u hu hok => ?_, fun r B' hl u hu => ?_⟩
  · obtain ⟨u', hu', hh, -⟩ := key r B' hl
    rw [hu', Option.some.injEq] at hu
    exact hu ▸ hh hok
  · obtain ⟨u', hu', -, hb⟩ := key r B' hl
    rw [hu', Option.some.injEq] at hu
    exact hu ▸ hb

/-- **The pins at a loop's entry from the path into it**, for every program `P`, function `fn`,
fuel, guards `gs`, depth `d`, pins `pins`, flag `c`, valuation `V` and path `(l, ds, S) :: (ps
++ [(l', ds', S')])` into the loop whose blocks but the last exit without `phi`s (`hx`), with
`Kernel.idxUb_holds`'s premises on the program, function, registers and guards on the path with
its last exit made `ret` (`hP`, `hfn`, `hreg`, `hg`), when no `phi` of `fn` sets a pin's
register (`hph`), `Kernel.idxUb` reads each pin `(r, B)` as the bound of the operand the last
block leaves in `r` (`Kernel.regOut`) on the path's context with its last exit made `ret`
(`Kernel.retHead`: `hpe`), and that operand's value at the last block's entry without the flag is
a word of `B`'s width (`hw`): at the entry of the block the last block exits to, from the last
block's entry valuation without the flag (`Valuation.intoWith c`), each pin's register has a
value that is that word and that satisfies the pin when its obligations hold. By
`Kernel.idxUb_holds` (whose guards `Kernel.idxGuard_holds` reads) on the path with its last exit
made `ret` (`Kernel.retHead_path`, `Kernel.retHead_exit`) and `Valuation.intoWith_regs_keep`
(MojoProof/Kernels/FootLoop.lean). -/
theorem Kernel.pins_entry {P : Program} {fn : Func} {fuel : Nat}
    {gs : List (List Summary × SVal × Bool)} {d : Nat} {pins : List (Nat × Kernel.IdxBnd)}
    (c : Bool) {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
      g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hph : ∀ r B, pins.lookup r = some B → Func.phiSets fn r = false)
    (hpe : ∀ r B, pins.lookup r = some B → Kernel.idxUb P fn fuel gs d
      (Kernel.retHead ((((l, ds, S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B)
    (hw : ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false l S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false l S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b)) :
    ∀ r B, pins.lookup r = some B → ∃ u,
      ((V.lastWith false l S (ps ++ [(l', ds', S')])).1.intoWith c l' S').regs r = some u ∧
      (B.Ok args → B.Holds args u) ∧ ∃ b : BitVec B.width, u = .bits B.width b := by
  intro r B hl
  obtain ⟨b, hb⟩ := hw r B hl
  have hW : (V.lastWith false l S (ps ++ [(l', ds', S')])).1.fn = fn :=
    (Valuation.lastWith_k false V l S _).2.1.trans hfn
  have hS' : (V.lastWith false l S (ps ++ [(l', ds', S')])).2.2 = S' := by
    simp only [Valuation.lastWith_append, Valuation.lastWith]
  obtain ⟨hR1, hR2, hR3⟩ := Kernel.retHead_path V l ds S ps l' ds' S'
  refine ⟨.bits B.width b, ?_, fun hok => ?_, b, rfl⟩
  · rw [Valuation.intoWith_regs_keep c hW (hph r B hl), Valuation.afterWith_regs_out, hb]
    rfl
  · refine Kernel.idxUb_holds (Kernel.retHead_exit l' ds' S' hx) hP hfn hreg hg d
      (List.prefix_refl _) (hR1 ▸ hpe r B hl) hok ?_
    rw [hR2, hR3, hS']
    exact hb

/-- **Layer 3's pins at every head of a loop from the path into it**: `Kernel.pins_entry`'s
premises on the path `(l, ds, S) :: (ps ++ [(l', ds', S')])` into the loop, and rounds of header
`h`, header summary `H` and round path `B` that keep the pins' registers (`Kernel.pinsKept`, at
the function `fn`): at the head after every number `n` of rounds (`Valuation.roundWith c h H
B`'s `n`-th iterate) from the loop's entry taken with mixed flags (the entry path at the flag
off, then the last block's `Valuation.intoWith c`; `Kernel.pins_loop_with` takes it at the flag
`c` throughout, `Valuation.roundWith c` of the path, as `Kernel.loopOf_counter` does), each pin's
register satisfies its pin under the pin's obligations (`Kernel.accLoop_cell`'s `hpin`) and holds
a word of the pin's width (`hpw`). `Kernel.pins_entry` then `Kernel.pins_rounds`. -/
theorem Kernel.pins_loop {P : Program} {fn : Func} {fuel : Nat}
    {gs : List (List Summary × SVal × Bool)} {d : Nat} {pins : List (Nat × Kernel.IdxBnd)}
    (c : Bool) {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
      g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpe : ∀ r B, pins.lookup r = some B → Kernel.idxUb P fn fuel gs d
      (Kernel.retHead ((((l, ds, S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B)
    (hw : ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false l S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false l S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b))
    {h : Nat} {H : Summary} {B : List (Nat × List Cond × Summary)}
    (hk : Kernel.pinsKept fn H B pins = true) (n : Nat) :
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith c h H B)^[n]
        ((V.lastWith false l S (ps ++ [(l', ds', S')])).1.intoWith c l' S')).regs r = some u →
        B'.Ok args → B'.Holds args u) ∧
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith c h H B)^[n]
        ((V.lastWith false l S (ps ++ [(l', ds', S')])).1.intoWith c l' S')).regs r = some u →
        ∃ b : BitVec B'.width, u = .bits B'.width b) :=
  Kernel.pins_rounds
    (((Valuation.intoWith_k c _ l' S').2.1.trans (Valuation.lastWith_k false V l S _).2.1).trans
      hfn) hk
    (Kernel.pins_entry c hx hP hfn hreg hg (fun _ _ hl => (Kernel.pinsKept_lookup hk hl).1) hpe hw)
    n

/-- **A register at a loop's entry at the flag `c`**, for every flag `c`, valuation `V` whose
function is `fn`, label `l`, summary `S`, path `ps ++ [(l', ds', S')]` on which the flag agrees
with the flag off (`hA`: `Kernel.FlagAgrees`) and register `r` that no `phi` of `fn` sets: `r` at
the entry of the block the last block exits to with the flag `c` throughout
(`Valuation.roundWith c` of the path, `Kernel.loopOf_counter`'s `V₀`) is `r` there with the path
taken at the flag off and the last block's exit at `c` (`Kernel.pins_loop`'s entry): both are the
value of `Kernel.regOut S' r` at the last block (`Valuation.intoWith_regs_keep`,
`Valuation.afterWith_regs_out`, `Valuation.lastWith_append`), which `hA` makes the same. -/
theorem Kernel.roundWith_entry_regs {c : Bool} {V : Valuation} {fn : Func} {l : Nat}
    {S : Summary} {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond}
    {S' : Summary} {r : Nat} (hfn : V.fn = fn)
    (hA : Kernel.FlagAgrees c V l S (ps ++ [(l', ds', S')])) (hph : Func.phiSets fn r = false) :
    (Valuation.roundWith c l S (ps ++ [(l', ds', S')]) V).regs r =
      ((V.lastWith false l S (ps ++ [(l', ds', S')])).1.intoWith c l' S').regs r := by
  have hlast : ∀ c', (V.lastWith c' l S (ps ++ [(l', ds', S')])).2.1 = l' ∧
      (V.lastWith c' l S (ps ++ [(l', ds', S')])).2.2 = S' := fun c' => by
    simp only [Valuation.lastWith_append, Valuation.lastWith, and_self]
  have hW : ∀ c', (V.lastWith c' l S (ps ++ [(l', ds', S')])).1.fn = fn := fun c' =>
    (Valuation.lastWith_k c' V l S _).2.1.trans hfn
  have hv := (hA _ (List.prefix_refl _)).1 (Kernel.regOut S' r)
  rw [(hlast c).2, (hlast false).2] at hv
  unfold Valuation.roundWith
  rw [(hlast c).1, (hlast c).2, Valuation.intoWith_regs_keep c (hW c) hph,
    Valuation.intoWith_regs_keep c (hW false) hph, Valuation.afterWith_regs_out,
    Valuation.afterWith_regs_out, hv]

/-- **Layer 3's pins at every head of a loop from the path into it, at the flag `c`**:
`Kernel.pins_loop`'s premises, and the flag agrees with the flag off on the path into the loop
(`hA`: `Kernel.FlagAgrees`, which `Kernel.flagAgrees_noProds` gives when no block of the path but
its last records an `fmul contract` product, and which holds at `c = false`): at the head after
every number `n` of rounds (`Valuation.roundWith c h H B`'s `n`-th iterate) from the loop's entry
at the flag `c` throughout (`Valuation.roundWith c l S (ps ++ [(l', ds', S')]) V`, the `V₀` of
`Kernel.loopOf_counter`), each pin's register satisfies its pin under the pin's obligations
(`hpin`) and holds a word of the pin's width (`hpw`). For every program, kernel, flag and
valuation. `Kernel.pins_entry`, `Kernel.roundWith_entry_regs` then `Kernel.pins_rounds`. -/
theorem Kernel.pins_loop_with {P : Program} {fn : Func} {fuel : Nat}
    {gs : List (List Summary × SVal × Bool)} {d : Nat} {pins : List (Nat × Kernel.IdxBnd)}
    (c : Bool) {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
      g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpe : ∀ r B, pins.lookup r = some B → Kernel.idxUb P fn fuel gs d
      (Kernel.retHead ((((l, ds, S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B)
    (hw : ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false l S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false l S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b))
    (hA : Kernel.FlagAgrees c V l S (ps ++ [(l', ds', S')]))
    {h : Nat} {H : Summary} {B : List (Nat × List Cond × Summary)}
    (hk : Kernel.pinsKept fn H B pins = true) (n : Nat) :
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith c h H B)^[n]
        (Valuation.roundWith c l S (ps ++ [(l', ds', S')]) V)).regs r = some u →
        B'.Ok args → B'.Holds args u) ∧
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith c h H B)^[n]
        (Valuation.roundWith c l S (ps ++ [(l', ds', S')]) V)).regs r = some u →
        ∃ b : BitVec B'.width, u = .bits B'.width b) := by
  have he := Kernel.pins_entry c hx hP hfn hreg hg
    (fun _ _ hl => (Kernel.pinsKept_lookup hk hl).1) hpe hw
  refine Kernel.pins_rounds
    (((Valuation.intoWith_k c _ _ _).2.1.trans (Valuation.lastWith_k c V l S _).2.1).trans hfn)
    hk (fun r B' hl => ?_) n
  obtain ⟨u, hu, hh, hb⟩ := he r B' hl
  exact ⟨u, (Kernel.roundWith_entry_regs hfn hA (Kernel.pinsKept_lookup hk hl).1).trans hu,
    hh, hb⟩

/-- `Kernel.pins_loop` is `Kernel.pins_loop_with` at the flag off, where the flag agrees by
`rfl`. -/
example {P : Program} {fn : Func} {fuel : Nat}
    {gs : List (List Summary × SVal × Bool)} {d : Nat} {pins : List (Nat × Kernel.IdxBnd)}
    {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
      g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpe : ∀ r B, pins.lookup r = some B → Kernel.idxUb P fn fuel gs d
      (Kernel.retHead ((((l, ds, S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B)
    (hw : ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false l S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false l S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b))
    {h : Nat} {H : Summary} {B : List (Nat × List Cond × Summary)}
    (hk : Kernel.pinsKept fn H B pins = true) (n : Nat) :
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith false h H B)^[n]
        ((V.lastWith false l S (ps ++ [(l', ds', S')])).1.intoWith false l' S')).regs r =
          some u → B'.Ok args → B'.Holds args u) ∧
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith false h H B)^[n]
        ((V.lastWith false l S (ps ++ [(l', ds', S')])).1.intoWith false l' S')).regs r =
          some u → ∃ b : BitVec B'.width, u = .bits B'.width b) := by
  have e : Valuation.roundWith false l S (ps ++ [(l', ds', S')]) V =
      (V.lastWith false l S (ps ++ [(l', ds', S')])).1.intoWith false l' S' := by
    unfold Valuation.roundWith
    simp only [Valuation.lastWith_append, Valuation.lastWith]
  exact e ▸ Kernel.pins_loop_with false hx hP hfn hreg hg hpe hw
    (fun _ _ => ⟨fun _ => rfl, fun _ _ _ _ => rfl, rfl⟩) hk n

end MojoProof.Sym
