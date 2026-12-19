import MojoProof.Kernels.FootLoopPin
import MojoProof.Kernels.FootTrip

/-!
# Layer 3's pins at the counter's heads of a counted loop

docs/proofs/safe.md, "The footprint through a counted loop (plan)", the second half of its sixth
layer: the pins' words and bounds (`Kernel.pins_loop_with`) at the heads whose counter
`Kernel.loopOf_counter_args` gives, with their words from the reader where it reads them.

* `Sym.Kernel.pins_hw`: the pins' words at the loop's entry (`Kernel.pins_loop`'s `hw`) from
  `Kernel.wordW_val`, under a footprint's premises, when `Kernel.wordWith` reads each pin's
  operand at the pin's width; `Sym.Kernel.pins_loop_words`: `Kernel.pins_loop_with` without
  `hw`.
* `Sym.Kernel.loop_pins`: the join: under `Kernel.loopOf_counter_args`'s premises and the path
  into the loop's guards, pins and words, at every head after `n` rounds the counter holds `n`
  and each pin's register, if it holds a value, holds one that satisfies its pin (`hpin`) and is
  a word of its width (`hpw`); that it holds a value is not concluded.
* `Sym.Kernel.loop_regs`, `Sym.Kernel.loop_regs_into`, `Sym.Kernel.loop_params`: the registers
  naming parameters (of any type, pointers included) keep their values, and so their arguments,
  at every head and at the entry of the block the header exits to
  when the entry and the round keep them (`Kernel.paramPins`, `Kernel.paramPins_kept`), so
  `Kernel.paramWords` gives `Kernel.accLoop_cell`'s `hreg` there.
* `Sym.Kernel.CellsOn`: the conclusion the cell theorems below share (a load's pointer a
  one-index `getelementptr` whose index values are cells of its buffer's block along a path).
* `Sym.Kernel.accLoop_cell_loop`: layer 3's cell addresses at the head after `n` rounds, for
  `n` below the trip count: `Kernel.accLoop_cell` with its pins and counter from
  `Kernel.loop_pins` and its `hreg` from `Kernel.loop_params`, on a path from the head whose
  guards (`hgA`) and exits (`hx`) the caller proves, at a buffer of the footprint that covers the
  access (`Kernel.FootBuf.Covers`).
* `Sym.Kernel.loopOf_flat`: a one-loop result's round is flat; `Sym.Exit.dest_congr`: an exit's
  destination reads only its operands' values.
* `Sym.Kernel.accLoop_cell_at`: the same on the loop's own round to any of its blocks (the header
  included), that block's exit made `ret`, at the flag `c`: the guards from the path's edges
  (`Kernel.guardsTo_hg`), the exits from the round being flat; the path's edges premised (`hdc`).
* `Sym.Kernel.accLoop_cell_round`: the same at the round's last block, the header's edge from
  `Kernel.loop_pins`' header choice; the edges between the round's blocks after the header
  premised (`hdB`).
* `Sym.WalkWith.dests_at`, `Sym.WalkWith.dests_last`: a walk's exits go to the next block on the
  walk to one of its blocks, or to its last, with that block's summary replaced (its exit made
  `ret`), so `hdc` and `hdB` from a walk;
  `Sym.Kernel.accLoop_cell_ofRound`: `Kernel.accLoop_cell_round` with `hdB` from round `n`'s
  premises (`RoundWith` at the head after `n` rounds, as `hR` gives them below `n`), by
  `Kernel.accLoop_cell_at` with `hdc` from the round's walk.
* `Sym.WalkWith.of_guard`: a path is a walk when its guard holds and each exit goes to the next
  block; `Sym.Kernel.loopOf_round`: round `n`'s `RoundWith`, for `n` below the trip count, its
  header's edge from `Kernel.loopOf_counter_args`, its guard, body edges and back edge premised;
  `Sym.Kernel.loopOf_rounds`: the same at every round below the trip count, `hR` by induction.
* `Sym.Kernel.loopOf_inner`: the loop has no nested loop; `Sym.Kernel.loopOf_retLs`: a thread's
  run through the loop to `ret` (`RetLsWith`) from the rounds and an invariant whose step and
  exit are premised.

What is not here: the words of a pin's operand that `Kernel.wordWith` does not read, which `hw`
then takes; the invariant's step from a round's footprint.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The pins' words at a loop's entry from the reader** (`Kernel.pins_loop`'s `hw`), for every
program `P`, kernel `fn`, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` that
`F` admits (`hL`), thread `n` of the launch (`hn`), valuation `V` of that thread (`hE`) whose
registers naming the parameters `sc` lists hold words (`hsc`), path `(l, ds, S) :: (ps ++ [(l',
ds', S')])` into the loop whose blocks but the last exit without `phi`s (`hx`) and are all
ordered (`ho`, `Kernel.ordered`), and loads flag `ld` (`hld`: when set, the path's held integer
loads, with its last exit made `ret`, are words): when `Kernel.wordWith` reads the operand each
pin `(r, B)`'s register gets from the last block (`Kernel.regOut S' r`) at `B`'s width on the
path's context with its last exit made `ret` (`hwd`), that operand's value at the last block's
entry without the flag is a word of `B`'s width. `Kernel.wordW_val` on the path with its last
exit made `ret` (`Kernel.retHead_path`, `Kernel.retHead_exit`). -/
theorem Kernel.pins_hw {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {ld : Bool} (d : Nat)
    {pins : List (Nat × Kernel.IdxBnd)} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: (ps ++ [(l', ds', S')]), Kernel.ordered b.2.2 = true)
    (hld : ld = true → Kernel.IntLoads fn V l S (ps ++ [(l', ds', { S' with exit := .ret })]))
    (hwd : ∀ r B, pins.lookup r = some B → Kernel.wordWith P fn fuel sc ld d
      (Kernel.retHead ((((l, ds, S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B.width) :
    ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false l S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false l S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b) := by
  intro r B hl
  obtain ⟨hR1, hR2, hR3⟩ := Kernel.retHead_path V l ds S ps l' ds' S'
  have hS' : (V.lastWith false l S (ps ++ [(l', ds', S')])).2.2 = S' := by
    simp only [Valuation.lastWith_append, Valuation.lastWith]
  have ho' : ∀ b ∈ (l, ds, S) :: (ps ++ [(l', ds', { S' with exit := .ret })]),
      Kernel.ordered b.2.2 = true := by
    intro b hb
    rw [← List.cons_append, List.mem_append] at hb
    rcases hb with hb | hb
    · exact ho b (by rw [← List.cons_append]; exact List.mem_append_left _ hb)
    · rw [List.mem_singleton] at hb
      subst hb
      exact ho (l', ds', S') (by simp)
  obtain ⟨b, hb⟩ := Kernel.wordW_val hF hL hn hsc hP hfn hE d (Kernel.retHead_exit l' ds' S' hx)
    ho' hld (hR1 ▸ hwd r B hl)
  rw [hR2, hR3, hS'] at hb
  exact ⟨b, hb⟩

/-- **Layer 3's pins at every head of a loop with the words from the reader**:
`Kernel.pins_loop_with` with its `hw` from `Kernel.pins_hw`, under `Kernel.pins_hw`'s premises
(a footprint `F` of `P` and `fn`, a launch `L` it admits, the valuation's thread `n` of `L`, the
path's blocks ordered, `Kernel.wordWith` reading each pin's operand at the pin's width): at the
head after every number `n'` of rounds from the loop's entry at the flag `c`, each pin's register,
if it holds a value, holds one that satisfies its pin under its obligations (`hpin`) and is a word
of its width (`hpw`); that it holds a value is not concluded. -/
theorem Kernel.pins_loop_words {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {ld : Bool} (d' : Nat)
    {gs : List (List Summary × SVal × Bool)} {d : Nat} {pins : List (Nat × Kernel.IdxBnd)}
    (c : Bool) {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: (ps ++ [(l', ds', S')]), Kernel.ordered b.2.2 = true)
    (hld : ld = true → Kernel.IntLoads fn V l S (ps ++ [(l', ds', { S' with exit := .ret })]))
    (hwd : ∀ r B, pins.lookup r = some B → Kernel.wordWith P fn fuel sc ld d'
      (Kernel.retHead ((((l, ds, S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B.width)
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
    (hA : Kernel.FlagAgrees c V l S (ps ++ [(l', ds', S')]))
    {h : Nat} {H : Summary} {B : List (Nat × List Cond × Summary)}
    (hk : Kernel.pinsKept fn H B pins = true) (n' : Nat) :
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith c h H B)^[n']
        (Valuation.roundWith c l S (ps ++ [(l', ds', S')]) V)).regs r = some u →
        B'.Ok args → B'.Holds args u) ∧
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith c h H B)^[n']
        (Valuation.roundWith c l S (ps ++ [(l', ds', S')]) V)).regs r = some u →
        ∃ b : BitVec B'.width, u = .bits B'.width b) :=
  Kernel.pins_loop_with c hx hP hfn hreg hg hpe
    (Kernel.pins_hw hF hL hn hsc hP hfn hE d' hx ho hld hwd) hA hk n'

/-- **The parameters' words as `Kernel.accLoop_cell`'s `hreg`**: for every kernel `fn`,
arguments `args` and valuation `V` whose register naming each integer parameter of `fn` holds
that parameter's argument, a word of the parameter's width (`hA`), every value of such a
register that is a word is that argument, at the parameter's width. -/
theorem Kernel.paramWords {fn : Func} {args : List Val} {V : Valuation}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x)) :
    ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧
        w' = w := by
  intro r q w hq ht w' b hb
  obtain ⟨x, hx1, hx2⟩ := hA r q w hq ht
  have he := Option.some.inj (hx2.symm.trans hb)
  simp only [Val.bits.injEq] at he
  obtain ⟨rfl, he⟩ := he
  cases he
  exact ⟨hx1, rfl⟩

/-- **The join: the counter and layer 3's pins at every head of a counted loop**, for every
program `P`, kernel `fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with `L`
the chain's one loop (`hL`) and path into the loop `(C.l, C.ds, C.S) :: C.E` with `C.E = ps ++
[(l', ds', S')]` (`hC`): under `Kernel.loopOf_counter_args`'s premises (`hF`, `hB`, `hE`, `hA`,
`hin`, `hpin`, `hR`, which give the counter) and the path's pins: the program (`hP`), the guards
the path takes at the flag off (`hg`), the bound `Kernel.idxUb` reads of each pin's operand
(`hpe`), its word at the last block (`hw`, which `Kernel.pins_hw` gives where `Kernel.wordWith`
reads it), the flag's agreement with the flag off on the path (`hfa`: `Kernel.FlagAgrees`,
from `Kernel.flagAgrees_noProds` or at `c = false`) and rounds that keep the pins' registers
(`hk`): at the head after `n` rounds (`Valuation.roundWith c L.h L.H L.B`'s `n`-th iterate of
`Valuation.roundWith c C.l C.S C.E V`, the heads of `Kernel.loopOf_counter_args`, literally),
`Kernel.loopOf_counter_args`'s conclusions hold (the header, `n ≤ F.trip.eval args`, the
counter's word `n`, and the header's choice of the round exactly when `n < F.trip.eval args`),
each pin's register, if it holds a value, holds one that satisfies its pin under its obligations
(layer 3's `hpin`) and is a word of its width (`hpw`); that it holds a value is not concluded.
The registers' words `hreg` of `Kernel.pins_loop_with` come from `hA`, the
blocks' exits `hx` from `hE` (`Kernel.flat_dropLast`). -/
theorem Kernel.loop_pins {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hP : V.ctx.prog = P) (hF : V.fn = fn) {w : Nat}
    {B : BitVec w} (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B)
    (hE : Kernel.flat C.S C.E = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hin : EdgeWith c L.h L.p V C.l C.ds C.S C.E) (hpin : Kernel.PhisOn c fn L.h V C.l C.S C.E)
    (n : Nat)
    (hR : ∀ i < n, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B)
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    (hC : C.E = ps ++ [(l', ds', S')]) {fuel : Nat} {gs : List (List Summary × SVal × Bool)}
    {d : Nat} {pins : List (Nat × Kernel.IdxBnd)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
      g.1 = (((C.l, C.ds, C.S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false C.l C.S ps₁).1
        (vals (V.lastWith false C.l C.S ps₁).1 (V.lastWith false C.l C.S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpe : ∀ r B, pins.lookup r = some B → Kernel.idxUb P fn fuel gs d
      (Kernel.retHead ((((C.l, C.ds, C.S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B)
    (hw : ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b))
    (hfa : Kernel.FlagAgrees c V C.l C.S C.E) (hk : Kernel.pinsKept fn L.H L.B pins = true) :
    (F.head = L.h ∧ n ≤ F.trip.eval args ∧
      ((Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V)).regs F.ctr =
        some (.bits w (BitVec.ofNat w n)) ∧
      (L.H.exit.dest ((Valuation.roundWith c L.h L.H L.B)^[n]
          (Valuation.roundWith c C.l C.S C.E V))
        (vals ((Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V))
          L.H.nodes) = some ((L.B.head?.map (·.1)).getD L.h) ↔ n < F.trip.eval args)) ∧
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V)).regs r =
        some u → B'.Ok args → B'.Holds args u) ∧
    (∀ r B', pins.lookup r = some B' → ∀ u,
      ((Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V)).regs r =
        some u → ∃ b : BitVec B'.width, u = .bits B'.width b) := by
  refine ⟨Kernel.loopOf_counter_args hl hL hF hB hE hA hin hpin n hR, ?_⟩
  have hx : ∀ b ∈ (C.l, C.ds, C.S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e := by
    have h := Kernel.flat_dropLast (l := C.l) (ds := C.ds) hE
    rw [hC, ← List.cons_append, List.dropLast_concat] at h
    exact h
  have hreg : ∀ r q w, Kernel.paramOf fn r = some q →
      (fn.params[q]?.map (·.ty)) = some (.int w) → ∀ w' (b : BitVec w'),
        V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w := by
    exact Kernel.paramWords hA
  rw [hC] at hfa ⊢
  exact Kernel.pins_loop_with c hx hP hF hreg hg hpe hw hfa hk n

/-- **The registers naming a kernel's parameters**, as pins without bounds: `(r, ())` for each
parameter of `F` named `r`, in order. `Kernel.pinsKept F H B (Kernel.paramPins F)` says that no
`phi` of `F` and no summary of `H :: B` sets a register naming a parameter. -/
def Kernel.paramPins (F : Func) : List (Nat × Unit) :=
  F.params.filterMap fun p => p.name.map fun r => (r, ())

/-- **A parameter's register is kept**: when `Kernel.pinsKept F H B (Kernel.paramPins F)` holds,
for every register `r` naming parameter `q` of `F` (`Kernel.paramOf`), no `phi` of `F` and no
summary of `H :: B` sets `r`. -/
theorem Kernel.paramPins_kept {F : Func} {H : Summary} {B : List (Nat × List Cond × Summary)}
    {r q : Nat} (hk : Kernel.pinsKept F H B (Kernel.paramPins F) = true)
    (hq : Kernel.paramOf F r = some q) :
    Func.phiSets F r = false ∧
      (H :: B.map (·.2.2)).all (fun S => (S.regs.lookup r).isNone) = true := by
  obtain ⟨hl, hp, -⟩ := List.findIdx?_eq_some_iff_getElem.1 hq
  have hm : (r, ()) ∈ Kernel.paramPins F := by
    refine List.mem_filterMap.2 ⟨F.params[q], List.getElem_mem hl, ?_⟩
    rw [beq_iff_eq.1 hp]
    rfl
  have h := List.all_eq_true.1 hk _ hm
  simp only [Bool.and_eq_true, Bool.not_eq_true'] at h
  exact h

/-- **A loop's entry and rounds keep the registers naming parameters**, for every flag `c`, kernel
`fn`, valuation `V` of `fn` (`hF`), path into a loop `(l, S, E)` and round `(h, H, B)` that keep
the registers naming parameters (`hkE`, `hkR`: `Kernel.pinsKept` of `Kernel.paramPins fn`), count
`n` and register `r` naming a parameter of any type (`hq`) with value `v` at `V` (`hv`): `r` is
`v` at the head after `n` rounds (`Valuation.roundWith c h H B`'s `n`-th iterate of
`Valuation.roundWith c l S E V`), a pointer parameter's register included.
`Valuation.iterate_regs_keep` once on the entry, then `n` times on the round. For every program
and loop. -/
theorem Kernel.loop_regs {fn : Func} {c : Bool} {l h : Nat} {S H : Summary}
    {E B : List (Nat × List Cond × Summary)} {V : Valuation} (hF : V.fn = fn)
    (hkE : Kernel.pinsKept fn S E (Kernel.paramPins fn) = true)
    (hkR : Kernel.pinsKept fn H B (Kernel.paramPins fn) = true) (n : Nat) {r q : Nat}
    (hq : Kernel.paramOf fn r = some q) {v : Val} (hv : V.regs r = some v) :
    ((Valuation.roundWith c h H B)^[n] (Valuation.roundWith c l S E V)).regs r = some v := by
  obtain ⟨hPE, hSE⟩ := Kernel.paramPins_kept hkE hq
  obtain ⟨hPR, hSR⟩ := Kernel.paramPins_kept hkR hq
  have h1 : (Valuation.roundWith c l S E V).regs r = some v :=
    Valuation.iterate_regs_keep (c := c) (h := l) hF hPE hSE hv 1
  have hf1 : (Valuation.roundWith c l S E V).fn = fn :=
    (Valuation.roundWith_k c l S E 1 V).2.1.trans hF
  exact Valuation.iterate_regs_keep hf1 hPR hSR h1 n

/-- **The registers naming parameters at a round block's entry**: under `Kernel.loop_regs`'s
premises, for every register `r` naming a parameter of any type (`hq`) with value
`v` at `V` (`hv`), `r` is `v` at the entry of the block the header exits to after `n` rounds
(`Valuation.intoWith c h H` of the head): no `phi` of `fn` and not the header's summary sets `r`
(`Kernel.paramPins_kept`, `Valuation.intoWith_regs_keep`). For every program and loop. -/
theorem Kernel.loop_regs_into {fn : Func} {c : Bool} {l h : Nat} {S H : Summary}
    {E B : List (Nat × List Cond × Summary)} {V : Valuation} (hF : V.fn = fn)
    (hkE : Kernel.pinsKept fn S E (Kernel.paramPins fn) = true)
    (hkR : Kernel.pinsKept fn H B (Kernel.paramPins fn) = true) (n : Nat) {r q : Nat}
    (hq : Kernel.paramOf fn r = some q) {v : Val} (hv : V.regs r = some v) :
    (((Valuation.roundWith c h H B)^[n] (Valuation.roundWith c l S E V)).intoWith c h H).regs r =
      some v := by
  obtain ⟨hPR, hSR⟩ := Kernel.paramPins_kept hkR hq
  have hH : (H.regs.lookup r).isNone = true := by
    simp only [List.all_cons, Bool.and_eq_true] at hSR
    exact hSR.1
  have hfn : ((Valuation.roundWith c h H B)^[n] (Valuation.roundWith c l S E V)).fn = fn :=
    (Valuation.roundWith_k c h H B n _).2.1.trans
      ((Valuation.roundWith_k c l S E 1 V).2.1.trans hF)
  rw [Valuation.intoWith_regs_keep c hfn hPR h H]
  show regVal _ (vals _ H.nodes) H.regs r = some v
  simp only [regVal, Option.isNone_iff_eq_none.1 hH]
  exact Kernel.loop_regs hF hkE hkR n hq hv

/-- **A loop's entry and rounds keep the parameters' words**: for every flag `c`, kernel `fn`,
valuation `V` of `fn` (`hF`) whose register naming each integer parameter holds that parameter's
argument (`hA`), path into a loop `(l, S, E)` and round `(h, H, B)` that keep the registers naming
parameters (`hkE`, `hkR`: `Kernel.pinsKept` of `Kernel.paramPins fn`) and count `n`, `hA` holds at
the head after `n` rounds (`Valuation.roundWith c h H B`'s `n`-th iterate of
`Valuation.roundWith c l S E V`): `Kernel.loop_regs` at each such register. For every program and
loop. -/
theorem Kernel.loop_params {fn : Func} {c : Bool} {l h : Nat} {S H : Summary}
    {E B : List (Nat × List Cond × Summary)} {V : Valuation} (hF : V.fn = fn) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hkE : Kernel.pinsKept fn S E (Kernel.paramPins fn) = true)
    (hkR : Kernel.pinsKept fn H B (Kernel.paramPins fn) = true) (n : Nat) :
    ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧
        ((Valuation.roundWith c h H B)^[n] (Valuation.roundWith c l S E V)).regs r =
          some (.bits w x) := by
  intro r q w hq ht
  obtain ⟨x, hx1, hx2⟩ := hA r q w hq ht
  exact ⟨x, hx1, Kernel.loop_regs (c := c) (h := h) (B := B) hF hkE hkR n hq hx2⟩

/-- **A load's cell addresses along a path from a loop's head**, the conclusion
`Kernel.accLoop_cell_loop`, `Kernel.accLoop_cell_at`, `Kernel.accLoop_cell_round`,
`Kernel.accLoop_cell_ofRound` and `Kernel.roundBufs_full` share, for program `P`, kernel `fn`,
flag `c`, arguments `args`, memory `m`, buffer `e`, fuel `fuelA`, context `ctx`, pointer `p`,
valuation `V'` and path `(l, ds, S) :: qs`: `e`'s parameter names a block `k`
(`Kernel.argBlock`), `p` is a one-index `getelementptr` at `Kernel.retHead ctx`
(`Kernel.nodeOf` at `fuelA`), and at the last block of every prefix `qs₁` of `qs` whose context
is the node's, at the flag `c` (`Valuation.lastWith c` from `V'`), each value of its index is a
64-bit word whose offset is below `e`'s extent at `args`, and the node's value is the pointer
into block `k` at that offset when its base is the block's pointer and `m` has the shape of
block `k` in that block's entry memory. A definition only; the theorems named above prove it.
-/
def Kernel.CellsOn (P : Program) (fn : Func) (c : Bool) (args : List Val) (m : Mem)
    (e : Kernel.FootBuf) (fuelA : Nat) (ctx : List Summary) (p : SVal) (V' : Valuation) (l : Nat)
    (ds : List Cond) (S : Summary) (qs : List (Nat × List Cond × Summary)) : Prop :=
  ∃ k ctx₁ glbl gpc base idx res fl src pv ix md, Kernel.argBlock fn args e.param = some k ∧
    Kernel.nodeOf fuelA (Kernel.retHead ctx) p = some (ctx₁, .gep glbl gpc base idx) ∧
    fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩ ∧
    ∀ qs₁, qs₁ <+: qs → (((l, ds, S) :: qs₁).map (·.2.2)).reverse = ctx₁ →
      ∀ x, idx.eval (V'.lastWith c l S qs₁).1
        (vals (V'.lastWith c l S qs₁).1 (V'.lastWith c l S qs₁).2.2.nodes) = .ok x →
        ∃ b : BitVec 64, x = .bits 64 b ∧ b.toNat * P.layout.size src < e.extent.eval args ∧
        (base.eval (V'.lastWith c l S qs₁).1
            (vals (V'.lastWith c l S qs₁).1 (V'.lastWith c l S qs₁).2.2.nodes) =
              .ok (.ptr ⟨k, 0⟩) →
          m.SameShape (· = k) (V'.lastWith c l S qs₁).1.mem →
          (SNode.gep glbl gpc base idx).eval (V'.lastWith c l S qs₁).1
            (vals (V'.lastWith c l S qs₁).1 (V'.lastWith c l S qs₁).2.2.nodes) =
              .ok (.ptr ⟨k, ((b.toNat * P.layout.size src : Nat) : Int)⟩))

/-- **Layer 3's cell addresses at every head of a counted loop**: `Kernel.accLoop_cell` at the
head `V'` after `n` rounds (`hV`), with its pins (`hpin`, `hpw`) and counter from
`Kernel.loop_pins` and its parameters' words (`hreg`) from `Kernel.loop_params`. For every
program `P`, kernel `fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with `L`
the chain's one loop (`hL`): under `Kernel.loop_pins`' premises, an entry and a round that keep
the registers naming parameters (`hkE`, `hkR`), a load `e` that `Kernel.accLoop` gives at `F`
(`hacc`), a path `(l, ds, S) :: qs` from the head whose blocks exit without `phi`s (`hx`) and
that takes `gsA`'s guards at the flag off (`hgA`), a round below the trip count
(`hn : n < F.trip.eval args`) and a footprint `Fo` whose premises hold at `args` and `m` (`hFo`)
with a buffer `e'` that covers `e` (`he`, `hcv`: `Kernel.FootBuf.Covers`; `e' = e` by
`Kernel.FootBuf.Covers.refl`): `e`'s parameter names a block, the load's pointer is a one-index
`getelementptr` at `Kernel.retHead ctx`, and at the last block of every prefix of `qs` whose
context is the node's, each value of its index is a 64-bit word whose offset is below `e`'s
extent at `args`, and the node's value is the pointer into the block at that offset when its
base is the block's pointer and `m` has the shape of that block's entry memory. -/
theorem Kernel.accLoop_cell_loop {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hP : V.ctx.prog = P) (hF : V.fn = fn) {w : Nat}
    {B : BitVec w} (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B)
    (hE : Kernel.flat C.S C.E = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hin : EdgeWith c L.h L.p V C.l C.ds C.S C.E) (hpin : Kernel.PhisOn c fn L.h V C.l C.S C.E)
    (n : Nat)
    (hR : ∀ i < n, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B)
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    (hC : C.E = ps ++ [(l', ds', S')]) {fuel : Nat} {gs : List (List Summary × SVal × Bool)}
    {d : Nat} {pins : List (Nat × Kernel.IdxBnd)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
      g.1 = (((C.l, C.ds, C.S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false C.l C.S ps₁).1
        (vals (V.lastWith false C.l C.S ps₁).1 (V.lastWith false C.l C.S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpe : ∀ r B, pins.lookup r = some B → Kernel.idxUb P fn fuel gs d
      (Kernel.retHead ((((C.l, C.ds, C.S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B)
    (hw : ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b))
    (hfa : Kernel.FlagAgrees c V C.l C.S C.E) (hk : Kernel.pinsKept fn L.H L.B pins = true)
    (hkE : Kernel.pinsKept fn C.S C.E (Kernel.paramPins fn) = true)
    (hkR : Kernel.pinsKept fn L.H L.B (Kernel.paramPins fn) = true)
    {fuelA : Nat} {bases : List (Nat × Nat)} {gsA : List (List Summary × SVal × Bool)}
    {ctx : List Summary} {inv : Bool} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal}
    {e : Kernel.FootBuf}
    (hacc : Kernel.accLoop P fn fuelA F w bases pins gsA ctx inv t sp al p = some e)
    {V' : Valuation}
    (hV : V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V))
    {l : Nat} {ds : List Cond} {S : Summary} {qs : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hgA : ∀ g ∈ gsA, ∃ qs₁, qs₁ <+: qs ∧ g.1 = (((l, ds, S) :: qs₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V'.lastWith false l S qs₁).1
        (vals (V'.lastWith false l S qs₁).1 (V'.lastWith false l S qs₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hn : n < F.trip.eval args) {Fo : Kernel.Foot} {m : Mem}
    (hFo : Fo.Pre fn P.layout args m) {e' : Kernel.FootBuf} (he : e' ∈ Fo.bufs)
    (hcv : e.Covers e') :
    Kernel.CellsOn P fn false args m e fuelA ctx p V' l ds S qs := by
  unfold Kernel.CellsOn
  subst hV
  obtain ⟨⟨-, -, hctr, -⟩, hpin', hpw'⟩ :=
    Kernel.loop_pins hl hL hP hF hB hE hA hin hpin n hR hC hg hpe hw hfa hk
  have h1 : (Valuation.roundWith c C.l C.S C.E V).ctx = V.ctx ∧
      (Valuation.roundWith c C.l C.S C.E V).fn = V.fn :=
    ⟨(Valuation.roundWith_k c C.l C.S C.E 1 V).1, (Valuation.roundWith_k c C.l C.S C.E 1 V).2.1⟩
  have hn' := Valuation.roundWith_k c L.h L.H L.B n (Valuation.roundWith c C.l C.S C.E V)
  have hP' : ((Valuation.roundWith c L.h L.H L.B)^[n]
      (Valuation.roundWith c C.l C.S C.E V)).ctx.prog = P := by
    rw [hn'.1, h1.1]
    exact hP
  have hit : (BitVec.ofNat w n).toNat < F.trip.eval args := by
    rw [BitVec.toNat_ofNat]
    exact lt_of_le_of_lt (Nat.mod_le _ _) hn
  exact Kernel.accLoop_cell hacc hx hP' (hn'.2.1.trans (h1.2.trans hF))
    (Kernel.paramWords (Kernel.loop_params hF hA hkE hkR n)) hgA hpin' hpw' hctr hit hFo he hcv

-- `Kernel.accLoop_cell_loop`'s 0cdefccf form, at a buffer of the footprint itself: the one above
-- at `Kernel.FootBuf.Covers.refl`.
example {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hP : V.ctx.prog = P) (hF : V.fn = fn) {w : Nat}
    {B : BitVec w} (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B)
    (hE : Kernel.flat C.S C.E = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hin : EdgeWith c L.h L.p V C.l C.ds C.S C.E) (hpin : Kernel.PhisOn c fn L.h V C.l C.S C.E)
    (n : Nat)
    (hR : ∀ i < n, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B)
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    (hC : C.E = ps ++ [(l', ds', S')]) {fuel : Nat} {gs : List (List Summary × SVal × Bool)}
    {d : Nat} {pins : List (Nat × Kernel.IdxBnd)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
      g.1 = (((C.l, C.ds, C.S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false C.l C.S ps₁).1
        (vals (V.lastWith false C.l C.S ps₁).1 (V.lastWith false C.l C.S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpe : ∀ r B, pins.lookup r = some B → Kernel.idxUb P fn fuel gs d
      (Kernel.retHead ((((C.l, C.ds, C.S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B)
    (hw : ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b))
    (hfa : Kernel.FlagAgrees c V C.l C.S C.E) (hk : Kernel.pinsKept fn L.H L.B pins = true)
    (hkE : Kernel.pinsKept fn C.S C.E (Kernel.paramPins fn) = true)
    (hkR : Kernel.pinsKept fn L.H L.B (Kernel.paramPins fn) = true)
    {fuelA : Nat} {bases : List (Nat × Nat)} {gsA : List (List Summary × SVal × Bool)}
    {ctx : List Summary} {inv : Bool} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal}
    {e : Kernel.FootBuf}
    (hacc : Kernel.accLoop P fn fuelA F w bases pins gsA ctx inv t sp al p = some e)
    {V' : Valuation}
    (hV : V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V))
    {l : Nat} {ds : List Cond} {S : Summary} {qs : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hgA : ∀ g ∈ gsA, ∃ qs₁, qs₁ <+: qs ∧ g.1 = (((l, ds, S) :: qs₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V'.lastWith false l S qs₁).1
        (vals (V'.lastWith false l S qs₁).1 (V'.lastWith false l S qs₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hn : n < F.trip.eval args) {Fo : Kernel.Foot} {m : Mem}
    (hFo : Fo.Pre fn P.layout args m) (he : e ∈ Fo.bufs) :
    ∃ c ctx₁ glbl gpc base idx res fl src pv ix md, Kernel.argBlock fn args e.param = some c ∧
      Kernel.nodeOf fuelA (Kernel.retHead ctx) p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩ ∧
      ∀ qs₁, qs₁ <+: qs → (((l, ds, S) :: qs₁).map (·.2.2)).reverse = ctx₁ →
        ∀ x, idx.eval (V'.lastWith false l S qs₁).1
          (vals (V'.lastWith false l S qs₁).1 (V'.lastWith false l S qs₁).2.2.nodes) = .ok x →
          ∃ b : BitVec 64, x = .bits 64 b ∧ b.toNat * P.layout.size src < e.extent.eval args ∧
          (base.eval (V'.lastWith false l S qs₁).1
              (vals (V'.lastWith false l S qs₁).1 (V'.lastWith false l S qs₁).2.2.nodes) =
                .ok (.ptr ⟨c, 0⟩) →
            m.SameShape (· = c) (V'.lastWith false l S qs₁).1.mem →
            (SNode.gep glbl gpc base idx).eval (V'.lastWith false l S qs₁).1
              (vals (V'.lastWith false l S qs₁).1 (V'.lastWith false l S qs₁).2.2.nodes) =
                .ok (.ptr ⟨c, ((b.toNat * P.layout.size src : Nat) : Int)⟩)) :=
  Kernel.accLoop_cell_loop hl hL hP hF hB hE hA hin hpin n hR hC hg hpe hw hfa hk hkE hkR hacc hV
    hx hgA hn hFo he (.refl e)

/-- **A one-loop `Kernel.loopOf` result's round is flat**: for every program `P`, kernel `fn`,
flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` with `L` the chain's one loop,
`Kernel.flat L.H L.B` (`Kernel.loopOfChain_ok`'s check of the round), so no block of the round
before its last exits by `Exit.phi` (`Kernel.flat_dropLast`). -/
theorem Kernel.loopOf_flat {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) : Kernel.flat L.H L.B = true := by
  unfold Kernel.loopOf at hl
  rw [Except.bind_eq_ok] at hl
  obtain ⟨C', -, hl⟩ := hl
  rw [Except.bind_eq_ok] at hl
  obtain ⟨F', hF', hl⟩ := hl
  simp only [pure, Except.pure, Except.ok.injEq, Prod.mk.injEq] at hl
  obtain ⟨rfl, rfl⟩ := hl
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, -, -, -, -, -, -, -, -, -,
    -, -, -, -, -, -, hflat, -⟩ := Kernel.loopOfChain_ok hL hF'
  exact hflat

/-- **An exit's destination reads its operands' values only**: for every exit `x`, valuations
`W`, `W'` and node values `vs`, `vs'` on which every operand evaluates alike, `x` goes to the
same label from both (`Exit.dest`). -/
theorem Exit.dest_congr (x : Exit) {W W' : Valuation} {vs vs' : List (Except Fault Val)}
    (h : ∀ v : SVal, v.eval W vs = v.eval W' vs') : x.dest W vs = x.dest W' vs' := by
  cases x <;> simp only [Exit.dest, Exit.target, h]

/-- **Layer 3's cell addresses at any block of a counted loop's round**: `Kernel.accLoop_cell_loop`
on the round's blocks to a block `bk` (`hs`: the round `(L.h, L.dh, L.H) :: L.B` is
`ps₁ ++ bk :: ps₂`), `bk`'s exit made `ret` (`hq`: the path `(l, ds, S) :: qs` is
`ps₁ ++ [bk with exit ret]`; for the header, `ps₁ = []` and the path is the header alone), from
the head `V'` after `n` rounds (`hV`), with the flag `c` in the conclusion. For every program
`P`, kernel `fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with `L` the
chain's one loop (`hL`): under `Kernel.loop_pins`' premises, an entry and a round that keep the
registers naming parameters (`hkE`, `hkR`), a load `e` that `Kernel.accLoop` gives at `F` with the
guards `Kernel.guardsTo` reads of the round to `bk` (`hacc`), the path's exits at their entry
valuations from `V'` at the flag `c` going to the next block of the path (`hdc`; a walk's,
`Sym.WalkWith.dests`), the flag's agreement with the flag off on the path (`hfaR`:
`Kernel.FlagAgrees`), a round below the trip count (`hn : n < F.trip.eval args`) and a footprint
`Fo` whose premises hold at `args` and `m` (`hFo`) with a buffer `e'` that covers `e` (`he`,
`hcv`: `Kernel.FootBuf.Covers`): `e`'s parameter names a block `k`, the load's pointer is a
one-index `getelementptr` at `Kernel.retHead ctx`, and at the last block of every prefix of the
path whose context is the node's, at the flag `c`, each value of its index is a 64-bit word whose
offset is below `e`'s extent at `args`, and the node's value is the pointer into block `k` at
that offset when its base is the block's pointer and `m` has the shape of block `k` in that
block's entry memory. The guards come from the path's edges by `Kernel.guardsTo_hg`, the exits
without `phi`s from the round being flat (`Kernel.loopOf_flat`, `Kernel.flat_dropLast`). -/
theorem Kernel.accLoop_cell_at {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hP : V.ctx.prog = P) (hF : V.fn = fn) {w : Nat}
    {B : BitVec w} (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B)
    (hE : Kernel.flat C.S C.E = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hin : EdgeWith c L.h L.p V C.l C.ds C.S C.E) (hpin : Kernel.PhisOn c fn L.h V C.l C.S C.E)
    (n : Nat)
    (hR : ∀ i < n, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B)
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    (hC : C.E = ps ++ [(l', ds', S')]) {fuel : Nat} {gs : List (List Summary × SVal × Bool)}
    {d : Nat} {pins : List (Nat × Kernel.IdxBnd)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
      g.1 = (((C.l, C.ds, C.S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false C.l C.S ps₁).1
        (vals (V.lastWith false C.l C.S ps₁).1 (V.lastWith false C.l C.S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpe : ∀ r B, pins.lookup r = some B → Kernel.idxUb P fn fuel gs d
      (Kernel.retHead ((((C.l, C.ds, C.S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B)
    (hw : ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b))
    (hfa : Kernel.FlagAgrees c V C.l C.S C.E) (hk : Kernel.pinsKept fn L.H L.B pins = true)
    (hkE : Kernel.pinsKept fn C.S C.E (Kernel.paramPins fn) = true)
    (hkR : Kernel.pinsKept fn L.H L.B (Kernel.paramPins fn) = true)
    {ps₁ ps₂ : List (Nat × List Cond × Summary)} {bk : Nat × List Cond × Summary}
    (hs : (L.h, L.dh, L.H) :: L.B = ps₁ ++ bk :: ps₂)
    {fuelA : Nat} {bases : List (Nat × Nat)} {ctx : List Summary} {inv : Bool} {t : Ty}
    {sp : Nat} {al : Option Nat} {p : SVal} {e : Kernel.FootBuf}
    (hacc : Kernel.accLoop P fn fuelA F w bases pins (Kernel.guardsTo [] [] bk.1 ps₁) ctx inv t
      sp al p = some e)
    {V' : Valuation}
    (hV : V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V))
    {l : Nat} {ds : List Cond} {S : Summary} {qs : List (Nat × List Cond × Summary)}
    (hq : (l, ds, S) :: qs = ps₁ ++ [(bk.1, bk.2.1, { bk.2.2 with exit := .ret })])
    (hdc : ∀ qs' y, qs' ++ [y] <+: qs →
      (V'.lastWith c l S qs').2.2.exit.dest (V'.lastWith c l S qs').1
        (vals (V'.lastWith c l S qs').1 (V'.lastWith c l S qs').2.2.nodes) = some y.1)
    (hfaR : Kernel.FlagAgrees c V' l S qs)
    (hn : n < F.trip.eval args) {Fo : Kernel.Foot} {m : Mem}
    (hFo : Fo.Pre fn P.layout args m) {e' : Kernel.FootBuf} (he : e' ∈ Fo.bufs)
    (hcv : e.Covers e') :
    Kernel.CellsOn P fn c args m e fuelA ctx p V' l ds S qs := by
  unfold Kernel.CellsOn
  have hsum : ∀ qs, (V'.lastWith c l S qs).2.2 = (V'.lastWith false l S qs).2.2 := by
    intro qs
    obtain ⟨_, h1⟩ := Valuation.lastWith_ctx c V' l ds S qs
    obtain ⟨_, h2⟩ := Valuation.lastWith_ctx false V' l ds S qs
    exact (List.cons.inj (h1.symm.trans h2)).1
  have hd : ∀ qs' y, qs' ++ [y] <+: qs →
      (V'.lastWith false l S qs').2.2.exit.dest (V'.lastWith false l S qs').1
        (vals (V'.lastWith false l S qs').1 (V'.lastWith false l S qs').2.2.nodes) =
          some y.1 := by
    intro qs' y hy
    have h2 := hdc qs' y hy
    rw [Exit.dest_congr _ (hfaR qs' ((List.prefix_append _ _).trans hy)).1, hsum] at h2
    exact h2
  have hgA := Kernel.guardsTo_hg (V := V') hd hq
  have hx : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := by
    have h := Kernel.flat_dropLast (l := L.h) (ds := L.dh) (Kernel.loopOf_flat hl hL)
    rw [hs, List.dropLast_append_cons] at h
    intro b hb
    rw [hq, List.mem_append, List.mem_singleton] at hb
    rcases hb with hb | rfl
    · exact h b (List.mem_append_left _ hb)
    · intro x d e he
      cases he
  obtain ⟨k, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hk1, hn1, hst, hcell⟩ :=
    Kernel.accLoop_cell_loop hl hL hP hF hB hE hA hin hpin n hR hC hg hpe hw hfa hk hkE hkR hacc
      hV hx hgA hn hFo he hcv
  refine ⟨k, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hk1, hn1, hst, ?_⟩
  intro qs₁ hq₁ hctx x hev
  obtain ⟨hv, hgep, hm⟩ := hfaR qs₁ hq₁
  rw [hv] at hev
  obtain ⟨b, hbx, hlt, hptr⟩ := hcell qs₁ hq₁ hctx x hev
  refine ⟨b, hbx, hlt, fun hbase hshape => ?_⟩
  rw [hv] at hbase
  rw [hm] at hshape
  rw [hgep]
  exact hptr hbase hshape

/-- **Layer 3's cell addresses at a counted loop's own round**: `Kernel.accLoop_cell_loop` on the
round from the head `V'` after `n` rounds (`hV`), its last exit made `ret`, with the guards it
takes from the header's choice and flag `c` in the conclusion. For every program `P`, kernel `fn`,
flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with `L` the chain's one loop
(`hL`): under `Kernel.loop_pins`' premises, an entry and a round that keep the registers naming
parameters (`hkE`, `hkR`), the round's blocks after the header split as `Bs` then a last block
`(lb, db, Sb)` (`hB1`), a load `e` that `Kernel.accLoop` gives at `F` with the guards
`Kernel.guardsTo` reads of the round to `lb` (`hacc`), the exit of each block of `Bs` at its entry
valuation from `V'` at the flag `c` going to the next block of the round (`hdB`; a walk's,
`Sym.WalkWith.dests`; the header's edge is not asked), the flag's agreement with the flag off on
the round (`hfaR`: `Kernel.FlagAgrees`), a round below the trip count (`hn : n < F.trip.eval
args`) and a footprint `Fo` whose premises hold at `args` and `m` (`hFo`) and that lists `e`
(`he`): `e`'s parameter names a block `k`, the load's pointer is a one-index `getelementptr` at
`Kernel.retHead ctx`, and at the last block of every prefix of the round whose context is the
node's, at the flag `c`, each value of its index is a 64-bit word whose offset is below `e`'s
extent at `args`, and the node's value is the pointer into block `k` at that offset when its base
is the block's pointer and `m` has the shape of block `k` in that block's entry memory. The
header's edge into the round is `Kernel.loop_pins`' header choice at `n < F.trip.eval args`, the
guards come from the round's edges by `Kernel.guardsTo_hg`, and the exits without `phi`s from
`Kernel.loopOf`'s check that the round is flat (`Kernel.loopOf_flat`, `Kernel.flat_dropLast`). -/
theorem Kernel.accLoop_cell_round {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hP : V.ctx.prog = P) (hF : V.fn = fn) {w : Nat}
    {B : BitVec w} (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B)
    (hE : Kernel.flat C.S C.E = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hin : EdgeWith c L.h L.p V C.l C.ds C.S C.E) (hpin : Kernel.PhisOn c fn L.h V C.l C.S C.E)
    (n : Nat)
    (hR : ∀ i < n, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B)
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    (hC : C.E = ps ++ [(l', ds', S')]) {fuel : Nat} {gs : List (List Summary × SVal × Bool)}
    {d : Nat} {pins : List (Nat × Kernel.IdxBnd)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
      g.1 = (((C.l, C.ds, C.S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false C.l C.S ps₁).1
        (vals (V.lastWith false C.l C.S ps₁).1 (V.lastWith false C.l C.S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpe : ∀ r B, pins.lookup r = some B → Kernel.idxUb P fn fuel gs d
      (Kernel.retHead ((((C.l, C.ds, C.S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B)
    (hw : ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b))
    (hfa : Kernel.FlagAgrees c V C.l C.S C.E) (hk : Kernel.pinsKept fn L.H L.B pins = true)
    (hkE : Kernel.pinsKept fn C.S C.E (Kernel.paramPins fn) = true)
    (hkR : Kernel.pinsKept fn L.H L.B (Kernel.paramPins fn) = true)
    {Bs : List (Nat × List Cond × Summary)} {lb : Nat} {db : List Cond} {Sb : Summary}
    (hB1 : L.B = Bs ++ [(lb, db, Sb)])
    {fuelA : Nat} {bases : List (Nat × Nat)} {ctx : List Summary} {inv : Bool} {t : Ty}
    {sp : Nat} {al : Option Nat} {p : SVal} {e : Kernel.FootBuf}
    (hacc : Kernel.accLoop P fn fuelA F w bases pins
      (Kernel.guardsTo [] [] lb ((L.h, L.dh, L.H) :: Bs)) ctx inv t sp al p = some e)
    {V' : Valuation}
    (hV : V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V))
    (hdB : ∀ qs y, qs ++ [y] <+: Bs ++ [(lb, db, { Sb with exit := .ret })] → qs ≠ [] →
      (V'.lastWith c L.h L.H qs).2.2.exit.dest (V'.lastWith c L.h L.H qs).1
        (vals (V'.lastWith c L.h L.H qs).1 (V'.lastWith c L.h L.H qs).2.2.nodes) = some y.1)
    (hfaR : Kernel.FlagAgrees c V' L.h L.H (Bs ++ [(lb, db, { Sb with exit := .ret })]))
    (hn : n < F.trip.eval args) {Fo : Kernel.Foot} {m : Mem}
    (hFo : Fo.Pre fn P.layout args m) (he : e ∈ Fo.bufs) :
    Kernel.CellsOn P fn c args m e fuelA ctx p V' L.h L.dh L.H
      (Bs ++ [(lb, db, { Sb with exit := .ret })]) := by
  unfold Kernel.CellsOn
  have hch := (Kernel.loop_pins hl hL hP hF hB hE hA hin hpin n hR hC hg hpe hw hfa hk).1.2.2.2
  rw [← hV] at hch
  have hd0 := hch.2 hn
  have hsum : ∀ qs, (V'.lastWith c L.h L.H qs).2.2 = (V'.lastWith false L.h L.H qs).2.2 := by
    intro qs
    obtain ⟨_, h1⟩ := Valuation.lastWith_ctx c V' L.h L.dh L.H qs
    obtain ⟨_, h2⟩ := Valuation.lastWith_ctx false V' L.h L.dh L.H qs
    exact (List.cons.inj (h1.symm.trans h2)).1
  have hd : ∀ qs y, qs ++ [y] <+: Bs ++ [(lb, db, { Sb with exit := .ret })] →
      (V'.lastWith false L.h L.H qs).2.2.exit.dest (V'.lastWith false L.h L.H qs).1
        (vals (V'.lastWith false L.h L.H qs).1 (V'.lastWith false L.h L.H qs).2.2.nodes) =
          some y.1 := by
    intro qs y hy
    match qs, hy with
    | [], hy =>
      show L.H.exit.dest V' (vals V' L.H.nodes) = some y.1
      rw [hd0, hB1]
      cases Bs with
      | nil =>
        obtain ⟨rfl, -⟩ := List.cons_prefix_cons.1 hy
        rfl
      | cons b Bs =>
        obtain ⟨rfl, -⟩ := List.cons_prefix_cons.1 hy
        rfl
    | q :: qs, hy =>
      have h2 := hdB (q :: qs) y hy (List.cons_ne_nil _ _)
      rw [Exit.dest_congr _ (hfaR (q :: qs) ((List.prefix_append _ _).trans hy)).1, hsum] at h2
      exact h2
  have hgA := Kernel.guardsTo_hg (V := V') (ds := L.dh) (ps₀ := (L.h, L.dh, L.H) :: Bs)
    (dsb := db) (Sb := { Sb with exit := .ret }) hd rfl
  have hx : ∀ b ∈ (L.h, L.dh, L.H) :: (Bs ++ [(lb, db, { Sb with exit := .ret })]),
      ∀ x d e, b.2.2.exit ≠ .phi x d e := by
    have h := Kernel.flat_dropLast (l := L.h) (ds := L.dh) (Kernel.loopOf_flat hl hL)
    rw [hB1, ← List.cons_append, List.dropLast_concat] at h
    intro b hb
    rw [← List.cons_append, List.mem_append, List.mem_singleton] at hb
    rcases hb with hb | rfl
    · exact h b hb
    · intro x d e he
      cases he
  obtain ⟨k, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hk1, hn1, hst, hcell⟩ :=
    Kernel.accLoop_cell_loop hl hL hP hF hB hE hA hin hpin n hR hC hg hpe hw hfa hk hkE hkR hacc
      hV hx hgA hn hFo he (.refl e)
  refine ⟨k, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hk1, hn1, hst, ?_⟩
  intro qs₁ hq hctx x hev
  obtain ⟨hv, hgep, hm⟩ := hfaR qs₁ hq
  rw [hv] at hev
  obtain ⟨b, hbx, hlt, hptr⟩ := hcell qs₁ hq hctx x hev
  refine ⟨b, hbx, hlt, fun hbase hshape => ?_⟩
  rw [hv] at hbase
  rw [hm] at hshape
  rw [hgep]
  exact hptr hbase hshape

/-- **A walk's exits go to the next block, to a block of the walk whose summary is replaced**:
for every flag `c`, valuation `V` and path `(l, ds, S) :: (Bs ++ b :: Cs)` that is a
`WalkWith c` from `V`, and every summary `Sb'`, for each block `y` of `Bs ++ [(b.1, b.2.1, Sb')]`
after a prefix `qs`, the exit of the last block of `(l, ds, S) :: qs` at its entry valuation
(`Valuation.lastWith c`) goes to `y`'s label (`Sym.WalkWith.dests`; `b`'s summary is not read):
`Kernel.accLoop_cell_at`'s `hdc` on the round to `b`, with `Sb'` `b`'s summary with its exit made
`ret`. -/
theorem WalkWith.dests_at {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {Bs Cs : List (Nat × List Cond × Summary)} {b : Nat × List Cond × Summary} {Sb' : Summary}
    (hw : WalkWith c V ((l, ds, S) :: (Bs ++ b :: Cs))) :
    ∀ qs y, qs ++ [y] <+: Bs ++ [(b.1, b.2.1, Sb')] → (V.lastWith c l S qs).2.2.exit.dest
      (V.lastWith c l S qs).1 (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) =
        some y.1 := by
  intro qs y hq
  rcases List.prefix_concat_iff.1 hq with he | hq
  · obtain ⟨rfl, hy⟩ := List.append_inj' he rfl
    obtain rfl := List.singleton_inj.1 hy
    exact WalkWith.dests hw qs b ⟨Cs, by rw [List.append_assoc, List.singleton_append]⟩
  · exact WalkWith.dests hw qs y (hq.trans (List.prefix_append _ _))

/-- **A walk's exits go to the next block, its last block's summary replaced**: for every flag
`c`, valuation `V` and path `(l, ds, S) :: (Bs ++ [(lb, db, Sb)])` that is a `WalkWith c` from
`V`, and every summary `Sb'`, for each block `y` of `Bs ++ [(lb, db, Sb')]` after a prefix `qs`
(`qs ++ [y] <+: Bs ++ [(lb, db, Sb')]`), the exit of the last block of `(l, ds, S) :: qs` at its
entry valuation (`Valuation.lastWith c`) goes to `y`'s label (`Sym.WalkWith.dests`; the last
block's summary is not read; `Sym.WalkWith.dests_at` at the last block):
`Kernel.accLoop_cell_round`'s `hdB`, with `Sb'` the last summary with its exit made `ret`. -/
theorem WalkWith.dests_last {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {Bs : List (Nat × List Cond × Summary)} {lb : Nat} {db : List Cond} {Sb Sb' : Summary}
    (hw : WalkWith c V ((l, ds, S) :: (Bs ++ [(lb, db, Sb)]))) :
    ∀ qs y, qs ++ [y] <+: Bs ++ [(lb, db, Sb')] → (V.lastWith c l S qs).2.2.exit.dest
      (V.lastWith c l S qs).1 (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) =
        some y.1 :=
  WalkWith.dests_at (b := (lb, db, Sb)) (Cs := []) hw

/-- **Layer 3's cell addresses at a counted loop's own round, from the round's premises**:
`Kernel.accLoop_cell_round` with its `hdB` from round `n`'s premises at the head `V'` after `n`
rounds (`hRn`: `RoundWith c` of the header and `L.B`, the form `hR` gives for each round below
`n`; its walk gives each block's edge, the header's included, `Sym.WalkWith.dests_at`), proved
as `Kernel.accLoop_cell_at` at the round's last block. For every program `P`, kernel
`fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with `L` the chain's one loop
(`hL`): under `Kernel.accLoop_cell_round`'s premises but `hdB`, and `hRn`, the conclusion of
`Kernel.accLoop_cell_round`: `e`'s parameter names a block `k`, the load's pointer is a one-index
`getelementptr` at `Kernel.retHead ctx`, and at the last block of every prefix of the round (its
last exit made `ret`) whose context is the node's, at the flag `c`, each value of its index is a
64-bit word whose offset is below `e`'s extent at `args`, and the node's value is the pointer
into block `k` at that offset when its base is the block's pointer and `m` has the shape of block
`k` in that block's entry memory. -/
theorem Kernel.accLoop_cell_ofRound {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hP : V.ctx.prog = P) (hF : V.fn = fn) {w : Nat}
    {B : BitVec w} (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B)
    (hE : Kernel.flat C.S C.E = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hin : EdgeWith c L.h L.p V C.l C.ds C.S C.E) (hpin : Kernel.PhisOn c fn L.h V C.l C.S C.E)
    (n : Nat)
    (hR : ∀ i < n, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B)
    {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond} {S' : Summary}
    (hC : C.E = ps ++ [(l', ds', S')]) {fuel : Nat} {gs : List (List Summary × SVal × Bool)}
    {d : Nat} {pins : List (Nat × Kernel.IdxBnd)}
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ++ [(l', ds', { S' with exit := .ret })] ∧
      g.1 = (((C.l, C.ds, C.S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false C.l C.S ps₁).1
        (vals (V.lastWith false C.l C.S ps₁).1 (V.lastWith false C.l C.S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpe : ∀ r B, pins.lookup r = some B → Kernel.idxUb P fn fuel gs d
      (Kernel.retHead ((((C.l, C.ds, C.S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
      (Kernel.regOut S' r) = some B)
    (hw : ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b))
    (hfa : Kernel.FlagAgrees c V C.l C.S C.E) (hk : Kernel.pinsKept fn L.H L.B pins = true)
    (hkE : Kernel.pinsKept fn C.S C.E (Kernel.paramPins fn) = true)
    (hkR : Kernel.pinsKept fn L.H L.B (Kernel.paramPins fn) = true)
    {Bs : List (Nat × List Cond × Summary)} {lb : Nat} {db : List Cond} {Sb : Summary}
    (hB1 : L.B = Bs ++ [(lb, db, Sb)])
    {fuelA : Nat} {bases : List (Nat × Nat)} {ctx : List Summary} {inv : Bool} {t : Ty}
    {sp : Nat} {al : Option Nat} {p : SVal} {e : Kernel.FootBuf}
    (hacc : Kernel.accLoop P fn fuelA F w bases pins
      (Kernel.guardsTo [] [] lb ((L.h, L.dh, L.H) :: Bs)) ctx inv t sp al p = some e)
    {V' : Valuation}
    (hV : V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V))
    (hRn : RoundWith c L.h L.p L.dh L.H L.B V')
    (hfaR : Kernel.FlagAgrees c V' L.h L.H (Bs ++ [(lb, db, { Sb with exit := .ret })]))
    (hn : n < F.trip.eval args) {Fo : Kernel.Foot} {m : Mem}
    (hFo : Fo.Pre fn P.layout args m) (he : e ∈ Fo.bufs) :
    Kernel.CellsOn P fn c args m e fuelA ctx p V' L.h L.dh L.H
      (Bs ++ [(lb, db, { Sb with exit := .ret })]) :=
  Kernel.accLoop_cell_at hl hL hP hF hB hE hA hin hpin n hR hC hg hpe hw hfa hk hkE hkR
    (ps₁ := (L.h, L.dh, L.H) :: Bs) (ps₂ := []) (bk := (lb, db, Sb)) (by rw [hB1]; rfl) hacc hV
    (l := L.h) (ds := L.dh) (S := L.H) (qs := Bs ++ [(lb, db, { Sb with exit := .ret })]) rfl
    (WalkWith.dests_at (Cs := []) (b := (lb, db, Sb)) (by rw [← hB1]; exact hRn.1)) hfaR hn hFo
    he (.refl e)

/-- **A walk from its guard and its edges**: for every flag `c`, valuation `V` and path
`(l, ds, S) :: ps`, if the path's conditions hold at each block a run along it reaches
(`PathGuard c V`) and, for each block `y` of `ps` after a prefix `qs` (`qs ++ [y] <+: ps`), the
exit of the last block of `(l, ds, S) :: qs` at its entry valuation (`Valuation.lastWith c`) goes
to `y`'s label, then the path is a `WalkWith c` from `V`. By induction on `ps`; the converse of
`WalkWith.guard` with `Sym.WalkWith.dests`. -/
theorem WalkWith.of_guard {c : Bool} :
    ∀ {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
      {ps : List (Nat × List Cond × Summary)}, PathGuard c V ((l, ds, S) :: ps) →
      (∀ qs y, qs ++ [y] <+: ps → (V.lastWith c l S qs).2.2.exit.dest (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) = some y.1) →
      WalkWith c V ((l, ds, S) :: ps)
  | _, _, _, _, [], hg, _ => hg
  | V, l, _, S, (l', ds', S') :: _, hg, hd =>
    have h0 : S.exit.dest V (vals V S.nodes) = some l' := hd [] (l', ds', S') ⟨_, rfl⟩
    ⟨hg.1, h0, WalkWith.of_guard (hg.2 h0) fun qs y hq =>
      hd ((l', ds', S') :: qs) y
        (by rw [List.cons_append]; exact List.cons_prefix_cons.2 ⟨rfl, hq⟩)⟩

/-- **A counted loop's round at a head below its trip count** (`Kernel.accLoop_cell_ofRound`'s
`hRn`). For every program `P`, kernel `fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn
c` (`hl`) with `L` the chain's one loop (`hL`), under `Kernel.loopOf_counter_args`' premises at
`n` (`hF`, `hB`, `hE`, `hA`, `hin`, `hpin`, and `hR`: the round's `RoundWith` and `Kernel.PhisOn`
at the head after each `i < n` rounds), with `n` below the trip count at `args` (`hn`) and `V'`
the head after `n` rounds (`hV`): if the round's conditions hold at each block a run from `V'`
along `(L.h, L.dh, L.H) :: L.B` reaches (`hg`, `PathGuard c`), each body block of `L.B` but the
last exits to the next one (`hdB`: the prefixes `qs` of `L.B` that are not empty), and the
round's last block exits to the head `L.h` at position `L.p` (`hback`), then round `n` is a
`RoundWith c` from `V'`. The header's own edge is not a premise: `Kernel.loopOf_counter_args`
gives it, the counter being `n`, below the trip count. The guard, the body's edges and the back
edge are premises: a body block's exit may be a conditional branch, which this does not
evaluate. -/
theorem Kernel.loopOf_round {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hF : V.fn = fn) {w : Nat} {B : BitVec w}
    (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B)
    (hE : Kernel.flat C.S C.E = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hin : EdgeWith c L.h L.p V C.l C.ds C.S C.E) (hpin : Kernel.PhisOn c fn L.h V C.l C.S C.E)
    (n : Nat)
    (hR : ∀ i < n, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B)
    (hn : n < F.trip.eval args) {V' : Valuation}
    (hV : V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V))
    (hg : PathGuard c V' ((L.h, L.dh, L.H) :: L.B))
    (hdB : ∀ qs y, qs ++ [y] <+: L.B → qs ≠ [] →
      (V'.lastWith c L.h L.H qs).2.2.exit.dest (V'.lastWith c L.h L.H qs).1
        (vals (V'.lastWith c L.h L.H qs).1 (V'.lastWith c L.h L.H qs).2.2.nodes) = some y.1)
    (hback : (V'.lastWith c L.h L.H L.B).2.2.exit.dest (V'.lastWith c L.h L.H L.B).1
        (vals (V'.lastWith c L.h L.H L.B).1 (V'.lastWith c L.h L.H L.B).2.2.nodes) = some L.h ∧
      (V'.lastWith c L.h L.H L.B).2.2.exit.pc V'.fn L.h = L.p) :
    RoundWith c L.h L.p L.dh L.H L.B V' := by
  have hch := (Kernel.loopOf_counter_args hl hL hF hB hE hA hin hpin n hR).2.2.2
  rw [← hV] at hch
  have hd0 := hch.2 hn
  refine ⟨WalkWith.of_guard hg fun qs y hq => ?_, hback⟩
  match qs, hq with
  | [], hq =>
    show L.H.exit.dest V' (vals V' L.H.nodes) = some y.1
    rw [hd0]
    obtain ⟨t, ht⟩ := hq
    rw [← ht]
    rfl
  | q :: qs, hq => exact hdB (q :: qs) y hq (List.cons_ne_nil _ _)

/-- **A counted loop's rounds at every head below its trip count**: `Kernel.loopOf_round` at each
`n` below the trip count, its `hR` from the rounds before (by strong induction on `n`). For every
program `P`, kernel `fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with `L`
the chain's one loop (`hL`), under `Kernel.loopOf_counter_args`' premises but `n` and `hR` (`hF`,
`hB`, `hE`, `hA`, `hin`, `hpin`): if at the head `V'` after each `n` rounds, `n` below the trip
count at `args` (`hr`), round `n` has `Kernel.loopOf_round`'s `hg`, `hdB` and `hback` and the
head's phis evaluate on the round's last edge (`Kernel.PhisOn`), then for every `n` below the
trip count round `n` is a `RoundWith c` from the head after `n` rounds, with `Kernel.PhisOn`
there: `Kernel.loopOf_counter_args`' `hR` at any `n` up to the trip count. -/
theorem Kernel.loopOf_rounds {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hF : V.fn = fn) {w : Nat} {B : BitVec w}
    (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B)
    (hE : Kernel.flat C.S C.E = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hin : EdgeWith c L.h L.p V C.l C.ds C.S C.E) (hpin : Kernel.PhisOn c fn L.h V C.l C.S C.E)
    (hr : ∀ n < F.trip.eval args, ∀ V',
      V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V) →
      PathGuard c V' ((L.h, L.dh, L.H) :: L.B) ∧
      (∀ qs y, qs ++ [y] <+: L.B → qs ≠ [] →
        (V'.lastWith c L.h L.H qs).2.2.exit.dest (V'.lastWith c L.h L.H qs).1
          (vals (V'.lastWith c L.h L.H qs).1 (V'.lastWith c L.h L.H qs).2.2.nodes) = some y.1) ∧
      ((V'.lastWith c L.h L.H L.B).2.2.exit.dest (V'.lastWith c L.h L.H L.B).1
          (vals (V'.lastWith c L.h L.H L.B).1 (V'.lastWith c L.h L.H L.B).2.2.nodes) = some L.h ∧
        (V'.lastWith c L.h L.H L.B).2.2.exit.pc V'.fn L.h = L.p) ∧
      Kernel.PhisOn c fn L.h V' L.h L.H L.B) :
    ∀ n < F.trip.eval args, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[n]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B := by
  intro n
  induction n using Nat.strong_induction_on with
  | _ n ih =>
    intro hn
    obtain ⟨hg, hdB, hback, hph⟩ := hr n hn _ rfl
    exact ⟨Kernel.loopOf_round hl hL hF hB hE hA hin hpin n
      (fun i hi => ih i hi (Nat.lt_trans hi hn)) hn rfl hg hdB hback, hph⟩

/-- **The loop of a one-loop `Kernel.loopOf` result has no nested loop**: for every program `P`,
kernel `fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) whose chain's loops
are `[L]` (`hL`), `L.inner = []`, as `Kernel.loopOfChain` refuses a loop with nested loops first.
`RetLsWith.of_iter`'s `hL`. -/
theorem Kernel.loopOf_inner {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) : L.inner = [] := by
  unfold Kernel.loopOf at hl
  rw [Except.bind_eq_ok] at hl
  obtain ⟨C', -, hl⟩ := hl
  rw [Except.bind_eq_ok] at hl
  obtain ⟨F', hF', hl⟩ := hl
  simp only [pure, Except.pure, Except.ok.injEq, Prod.mk.injEq] at hl
  obtain ⟨rfl, rfl⟩ := hl
  unfold Kernel.loopOfChain at hF'
  simp only [hL] at hF'
  split at hF'
  · rename_i h
    exact List.isEmpty_iff.1 h
  · cases hF'

/-- **A counted loop's header at its trip count leaves the loop**: for every program `P`, kernel
`fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with `L` the chain's one loop
(`hL`), under `Kernel.loopOf_counter_args`' premises at `n` the trip count at `args` (`hF`, `hB`,
`hE`, `hA`, `hin`, `hpin`, and `hR`: each round below the trip count a `RoundWith c` from its head,
with `Kernel.PhisOn`), at the head `V'` after the trip count's rounds (`hV`), for every successor
`o` of the header's exit (`ho`, `Exit.succs`) other than the round's block after the header (the
header itself on a round of one block, `hon`), the header's exit goes to `o`. From
`Kernel.loopOf_counter_args` (the exit does not enter the round at the trip count) and
`Kernel.guard_dest` (the exit's comparison evaluates on the counter and the bound, so the exit
goes to one of its two targets). The premises on `o` are only that it is a successor of the exit
(`ho`) and not the round's block after the header (`hon`): the theorem does not say that `o` is
the first block of the loop's path out `L.X`, and identifying the two is the caller's obligation
(nothing here derives it from `Kernel.chainOf`). -/
theorem Kernel.loopOf_exit {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hF : V.fn = fn) {w : Nat} {B : BitVec w}
    (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B)
    (hE : Kernel.flat C.S C.E = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hin : EdgeWith c L.h L.p V C.l C.ds C.S C.E) (hpin : Kernel.PhisOn c fn L.h V C.l C.S C.E)
    (hR : ∀ i < F.trip.eval args, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B)
    {V' : Valuation} (hV : V' = (Valuation.roundWith c L.h L.H L.B)^[F.trip.eval args]
      (Valuation.roundWith c C.l C.S C.E V))
    {o : Nat} (ho : o ∈ L.H.exit.succs) (hon : o ≠ (L.B.head?.map (·.1)).getD L.h) :
    L.H.exit.dest V' (vals V' L.H.nodes) = some o := by
  obtain ⟨-, -, hctr, hch⟩ := Kernel.loopOf_counter_args hl hL hF hB hE hA hin hpin _ hR
  have hne := mt hch.1 (Nat.lt_irrefl _)
  rw [← hV] at hctr hne
  unfold Kernel.loopOf at hl
  rw [Except.bind_eq_ok] at hl
  obtain ⟨C', -, hl⟩ := hl
  rw [Except.bind_eq_ok] at hl
  obtain ⟨F', hF', hl⟩ := hl
  simp only [pure, Except.pure, Except.ok.injEq, Prod.mk.injEq] at hl
  obtain ⟨rfl, rfl⟩ := hl
  obtain ⟨_, cnd, pol, c₁, p, w₀, x, b, r, bk, trip, hb, k, st, inc, l0, r', l', v, hg, hn, hpol,
    hx, hbk, hkept, htrip, hhb, hk, hst, hdrop, hinst, hinit, hlat, hfree, hflat, hex₁, hex₂, hv,
    hstep, rfl⟩ := Kernel.loopOfChain_ok hL hF'
  obtain ⟨j, rfl, rfl, hj⟩ := Kernel.nodeOf_one hn
  have hxr := Kernel.keyOf_one_inl hx
  subst hxr
  obtain ⟨d, e, hde_exit, hde⟩ := Kernel.guardOf_ok hg
  obtain ⟨cnd', d', e', j', p', x', b', hx', hc', hj', hbv⟩ := hB
  subst hc'
  have hjj : SVal.node j = SVal.node j' := by
    rcases hde_exit with h1 | h1 <;> rcases hx' with h2 | h2 <;> rw [h1] at h2 <;>
      simp only [Exit.cond.injEq, Exit.phi.injEq, reduceCtorEq] at h2 <;> exact h2.1
  simp only [SVal.node.injEq] at hjj
  subst hjj
  rw [hj] at hj'
  simp only [Option.some.injEq, SNode.icmp.injEq] at hj'
  obtain ⟨-, hw0, -, hb''⟩ := hj'
  subst w₀ b'
  have hF0 : (Valuation.roundWith c C'.l C'.S C'.E V).fn = fn :=
    (Valuation.roundWith_k c C'.l C'.S C'.E 1 V).2.1.trans hF
  have hbm := Kernel.boundVal_keep (c := c) (h := L.h) hkept hF0 hbv (trip.eval args)
  rw [← hV] at hbm
  rw [Kernel.guard_dest hde_exit rfl hj (fun vs => SVal.eval_reg hctr)
    (Kernel.boundVal_eval hbm)] at hne ⊢
  have hoi : o = d ∨ o = e := by
    have h' : o ∈ (if d = e then [d] else [d, e]) := by
      rcases hde_exit with h | h <;> rw [h] at ho <;> exact ho
    split at h'
    · exact .inl (List.mem_singleton.1 h')
    · simpa using h'
  have key : ∀ i, (i = d ∨ i = e) → some i ≠ some ((L.B.head?.map (·.1)).getD L.h) →
      some i = some o := by
    intro i hi hi'
    have hi'' : i ≠ (L.B.head?.map (·.1)).getD L.h := fun h => hi' (by rw [h])
    rw [Option.some.injEq]
    rcases hde with ⟨h1, h2, -⟩ | ⟨h1, h2, -⟩ <;> rcases hi with h3 | h3 <;>
      rcases hoi with h4 | h4 <;> omega
  exact key _ (by split <;> simp) hne

/-- **A thread's run through a counted loop to `ret`, from its rounds and an invariant**: for
every program `P`, kernel `fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with
`L` the chain's one loop (`hL`), under `Kernel.loopOf_rounds`' premises (`hF`, `hB`, `hE`, `hA`,
`hin`, `hpin`, and `hr`: each round's guard, body edges, back edge and phis at the head after
each `n` rounds below the trip count at `args`), for every predicate `Q` on memories and every
invariant `I` on a round number and a head: if `I 0` holds at the head after the path into the
loop (`h0`), `I n` at the head `V'` after `n` rounds, `n` below the trip count, gives `I (n + 1)`
at the head after round `n` (`hI`), and `I` at the head after the trip count's rounds gives that
the loop's exit path `(L.h, L.dh, L.H) :: L.X` from that head is a `RetWith c` to a memory of `Q`
(`hX`), then the thread runs from `V` along the path `(C.l, C.ds, C.S) :: C.E` into the loop,
through its rounds and out to `ret` with a memory of `Q` (`RetLsWith c Q C.loops`).
`RetLsWith.of_iter`, `LoopIterWith`'s rounds from `Kernel.loopOf_rounds` and the loop's lack of
nested loops from `Kernel.loopOf_inner`. The invariant's step (`hI`) and the exit's run (`hX`) are
premises: what each round does to the memory is not derived here. -/
theorem Kernel.loopOf_retLs {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hF : V.fn = fn) {w : Nat} {B : BitVec w}
    (hB : Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B)
    (hE : Kernel.flat C.S C.E = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hin : EdgeWith c L.h L.p V C.l C.ds C.S C.E) (hpin : Kernel.PhisOn c fn L.h V C.l C.S C.E)
    (hr : ∀ n < F.trip.eval args, ∀ V',
      V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V) →
      PathGuard c V' ((L.h, L.dh, L.H) :: L.B) ∧
      (∀ qs y, qs ++ [y] <+: L.B → qs ≠ [] →
        (V'.lastWith c L.h L.H qs).2.2.exit.dest (V'.lastWith c L.h L.H qs).1
          (vals (V'.lastWith c L.h L.H qs).1 (V'.lastWith c L.h L.H qs).2.2.nodes) = some y.1) ∧
      ((V'.lastWith c L.h L.H L.B).2.2.exit.dest (V'.lastWith c L.h L.H L.B).1
          (vals (V'.lastWith c L.h L.H L.B).1 (V'.lastWith c L.h L.H L.B).2.2.nodes) = some L.h ∧
        (V'.lastWith c L.h L.H L.B).2.2.exit.pc V'.fn L.h = L.p) ∧
      Kernel.PhisOn c fn L.h V' L.h L.H L.B)
    {Q : Mem → Prop} {I : Nat → Valuation → Prop}
    (h0 : I 0 (Valuation.roundWith c C.l C.S C.E V))
    (hI : ∀ n < F.trip.eval args, ∀ V',
      V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V) →
      I n V' → I (n + 1) (Valuation.roundWith c L.h L.H L.B V'))
    (hX : ∀ V', V' = (Valuation.roundWith c L.h L.H L.B)^[F.trip.eval args]
        (Valuation.roundWith c C.l C.S C.E V) →
      I (F.trip.eval args) V' → RetWith c V' Q ((L.h, L.dh, L.H) :: L.X)) :
    RetLsWith c Q C.loops V C.l C.ds C.S C.E := by
  rw [hL]
  have hR := Kernel.loopOf_rounds hl hL hF hB hE hA hin hpin hr
  exact RetLsWith.of_iter (F := fun _ => True) (Kernel.loopOf_inner hl hL) hin (fun _ => trivial)
    ⟨h0, fun i hi _ _ _ hIi => ⟨(hR i hi).1, hI i hi _ rfl hIi⟩, fun _ _ _ hIn => hX _ rfl hIn⟩

end MojoProof.Sym
