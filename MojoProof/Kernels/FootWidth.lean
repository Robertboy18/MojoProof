import MojoProof.Kernels.FootEntry

/-!
# Register widths along a path and a counted loop's rounds

`Kernel.stepW` and `Kernel.pathW` carry a table of register widths across a block and a path:
a register a block sets has the width `Kernel.regW` reads of its value in the block's own table,
a register it keeps keeps its width, and a register a `phi` of the kernel sets has none after a
branch into blocks with `phi`s. `Kernel.stepW_val` and `Kernel.pathW_val`: at every valuation
whose registers are words of a table's widths, the registers at the entry of the next block are
words of the carried widths, for every program, kernel, flag and path of ordered blocks.

At a counted loop (`Kernel.loopOf`), `Kernel.roundW` decides that a table of the registers the
rounds read keeps its widths across a round (`Kernel.rounds_regs`: at every head), and
`Kernel.cmpW` reads the width of the header's comparison, the width of the counter's word at each
head (`Kernel.loop_ctr`, from the rounds before it). `Kernel.round_regs`: at the entry of the
block the header exits to, after every number of rounds below which the rounds ran
(`Kernel.RoundsBefore`), each register is a word of the width `Kernel.stepW` carries from the
table with the counter's width, for every program and loop whose path in carries the table
(`Kernel.pathW` from the integer parameters, `Kernel.paramW`). With `Kernel.regW_val` this gives
the `Cond.ok` of the round's integer nodes; the round's float nodes are not read here.

The round's loads: `Kernel.loop_in` reads a counted loop's entry facts off `Kernel.loopDec`, and
`Kernel.roundBufs_at` gives `Kernel.RoundBufsOut` (each load's buffer and cells) at the head after
every number of rounds below the trip count at every thread, from `Kernel.roundBufs_dests` and
`Kernel.roundDests_loop`. `Kernel.roundBufs_foot` discharges its decided premises from
`Kernel.footLoopOf`'s footprint, and `Kernel.pins_words` (with `Kernel.stepW_out`) the pins'
words at the path in's last block from a width test, so the walk of the path in and
`Kernel.RoundsBefore` are its only premises per thread.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The register widths at the entry of the next block**, for program `P`, kernel `fn`, depth
`d`, widths `rw` at a block's entry and its summary `S`, at register `r`: none when `S`'s exit
branches into blocks with `phi`s (`Exit.phi`) and a `phi` of `fn` sets `r` (`Func.phiSets`); else
the width `Kernel.regW` reads at depth `d` of `r`'s value in `S` when `S` sets `r`
(`Summary.regs`), and `rw r` when it does not. -/
def Kernel.stepW (P : Program) (fn : Func) (d : Nat) (rw : Nat → Option Nat) (S : Summary)
    (r : Nat) : Option Nat :=
  if (S.exit matches .phi ..) && Func.phiSets fn r then none
  else match S.regs.lookup r with
    | some x => Kernel.regW P fn rw S d x
    | none => rw r

/-- **The registers at the next block's entry are words of `Kernel.stepW`'s widths**, for every
program `P`, kernel `fn`, depth `d`, widths `rw`, ordered summary `S` (`Kernel.ordered`), valid
launch `L`, thread `n` and valuation `V` of `P`, `fn` and `L.env n` whose register `r` holds a
word of width `w` wherever `rw r = some w` (`hI`), flag `c` and label `l`: at
`V.intoWith c l S` each register is a word of the width `Kernel.stepW` gives. A register that no
`phi` sets, or every register when the exit is no `phi` exit, has its value after the block
(`Valuation.intoWith_regs_keep`, `Valuation.afterWith_regs_out`): `Kernel.regW_val`'s word when
`S` sets it, else its word at `V`. -/
theorem Kernel.stepW_val {P : Program} {fn : Func} {d : Nat} {rw : Nat → Option Nat}
    {S : Summary} {L : Launch} (hv : L.Valid) {n : Nat} {V : Valuation}
    (hI : ∀ r w, rw r = some w → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    (ho : Kernel.ordered S = true) (c : Bool) (l : Nat) :
    ∀ r w, Kernel.stepW P fn d rw S r = some w →
      ∃ b : BitVec w, (V.intoWith c l S).regs r = some (.bits w b) := by
  intro r w h
  unfold Kernel.stepW at h
  by_cases hc : ((S.exit matches .phi ..) && Func.phiSets fn r) = true
  · simp only [hc, ↓reduceIte] at h
    cases h
  · simp only [hc] at h
    have hk : (V.intoWith c l S).regs r = (V.afterWith c S).regs r := by
      cases hp : Func.phiSets fn r
      · exact Valuation.intoWith_regs_keep c hfn hp l S
      · rw [hp, Bool.and_true] at hc
        unfold Valuation.intoWith
        split
        · rename_i hx _
          rw [hx] at hc
          exact (hc rfl).elim
        · rfl
    rw [hk, Valuation.afterWith_regs_out]
    cases hx : S.regs.lookup r with
    | some x =>
      simp only [hx] at h
      obtain ⟨b, hb⟩ := Kernel.regW_val hv hI hP hfn hE ho d h
      exact ⟨b, by simp [Kernel.regOut, hx, hb, Except.toOption]⟩
    | none =>
      simp only [hx] at h
      obtain ⟨b, hb⟩ := hI r w h
      exact ⟨b, by simp [Kernel.regOut, hx, SVal.eval, hb, pure, Except.pure, Except.toOption]⟩

/-- **The register widths at the entry of the block after a path**, for program `P`, kernel
`fn`, depth `d`, widths `rw` at the entry of the path `(_, _, S) :: ps`: `Kernel.stepW` across
each block in turn, the widths at the entry of the block the last exit goes to (the valuation
`Valuation.roundWith` gives). -/
def Kernel.pathW (P : Program) (fn : Func) (d : Nat) (rw : Nat → Option Nat) (S : Summary) :
    List (Nat × List Cond × Summary) → Nat → Option Nat
  | [] => Kernel.stepW P fn d rw S
  | (_, _, S') :: ps => Kernel.pathW P fn d (Kernel.stepW P fn d rw S) S' ps

/-- **The registers after a path are words of `Kernel.pathW`'s widths**, for every program `P`,
kernel `fn`, depth `d`, valid launch `L`, thread `n`, flag `c`, path `(l, _, S) :: ps` of ordered
blocks (`hS`, `ho`), widths `rw` and valuation `V` of `P`, `fn` and `L.env n` whose registers
are words of `rw`'s widths (`hI`): at `Valuation.roundWith c l S ps V`, the entry of the block
the path's last exit goes to, each register is a word of the width `Kernel.pathW` gives
(`Kernel.stepW_val` at each block, `Valuation.intoWith_k`). Whether the path's guards hold is not
read: a register's word is read from the block's own nodes. -/
theorem Kernel.pathW_val {P : Program} {fn : Func} {d : Nat} {L : Launch} (hv : L.Valid)
    {n : Nat} (c : Bool) (ps : List (Nat × List Cond × Summary)) :
    ∀ {rw : Nat → Option Nat} {l : Nat} {S : Summary} {V : Valuation},
      (∀ r w, rw r = some w → ∃ b : BitVec w, V.regs r = some (.bits w b)) →
      V.ctx.prog = P → V.fn = fn → V.ctx.env = L.env n → Kernel.ordered S = true →
      ps.all (fun b => Kernel.ordered b.2.2) = true →
      ∀ r w, Kernel.pathW P fn d rw S ps r = some w →
        ∃ b : BitVec w, (Valuation.roundWith c l S ps V).regs r = some (.bits w b) := by
  induction ps with
  | nil =>
    intro _ l _ _ hI hP hfn hE hS _
    exact Kernel.stepW_val hv hI hP hfn hE hS c l
  | cons b ps ih =>
    intro _ l S V hI hP hfn hE hS ho
    obtain ⟨l', ds', S'⟩ := b
    rw [List.all_cons, Bool.and_eq_true] at ho
    have hk := Valuation.intoWith_k c V l S
    exact ih (l := l') (S := S') (V := V.intoWith c l S) (Kernel.stepW_val hv hI hP hfn hE hS c l)
      (by rw [hk.1]; exact hP) (hk.2.1.trans hfn) (by rw [hk.1]; exact hE) ho.1 ho.2

/-- **A register's value out of a block is a word of `Kernel.stepW`'s width**, for every program
`P`, kernel `fn`, depth `d`, widths `rw`, ordered summary `S`, valid launch `L`, thread `n` and
valuation `V` of `P`, `fn` and `L.env n` whose register `r` holds a word of width `w` wherever
`rw r = some w` (`hI`): where `Kernel.stepW` gives register `r` width `w`, `Kernel.regOut S r`
evaluates on `S`'s node values at `V` to a word of width `w` (`Kernel.regW_val` when `S` sets
`r`, else `r`'s word at `V`). -/
theorem Kernel.stepW_out {P : Program} {fn : Func} {d : Nat} {rw : Nat → Option Nat}
    {S : Summary} {L : Launch} (hv : L.Valid) {n : Nat} {V : Valuation}
    (hI : ∀ r w, rw r = some w → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    (ho : Kernel.ordered S = true) :
    ∀ r w, Kernel.stepW P fn d rw S r = some w →
      ∃ b : BitVec w, (Kernel.regOut S r).eval V (vals V S.nodes) = .ok (.bits w b) := by
  intro r w h
  unfold Kernel.stepW at h
  by_cases hc : ((S.exit matches .phi ..) && Func.phiSets fn r) = true
  · simp only [hc, ↓reduceIte] at h
    cases h
  · simp only [hc] at h
    cases hx : S.regs.lookup r with
    | some x =>
      simp only [hx] at h
      obtain ⟨b, hb⟩ := Kernel.regW_val hv hI hP hfn hE ho d h
      exact ⟨b, by simpa only [Kernel.regOut, hx, Option.getD_some] using hb⟩
    | none =>
      simp only [hx] at h
      obtain ⟨b, hb⟩ := hI r w h
      exact ⟨b, by simp [Kernel.regOut, hx, SVal.eval, hb, pure, Except.pure]⟩

/-- **The pins' operands are words at the path in's last block**, for every program `P`, kernel
`fn`, valid launch `La`, thread `k`, valuation `V` of `P`, `fn` and `La.env k` whose integer
parameters' registers hold the words of `args` (`hA`), chain `C` whose path in ends at
`(l', ds', S')` after `ps` (`hC`) with ordered blocks (`ho`, `hoE`), depth `d` and pins `pins`
each of whose widths is what `Kernel.stepW` gives its register across `S'` from the widths
`Kernel.pathW` carries across `C.S` and `ps` from the integer parameters (`hpw`, a decided
test): each pin's operand `Kernel.regOut S' r` evaluates at the last block's entry, with the flag
off, to a word of the pin's width (`Kernel.pathW_val`, `Kernel.stepW_out`). The premise `hw` of
`Kernel.roundBufs_dests`, at every thread; whether the path's guards hold is not read. -/
theorem Kernel.pins_words {P : Program} {fn : Func} {La : Launch} (hv : La.Valid) {k : Nat}
    {args : List Val} {V : Valuation} (hP : V.ctx.prog = P) (hF : V.fn = fn)
    (hE : V.ctx.env = La.env k)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    {C : LoopChain} {ps : List (Nat × List Cond × Summary)} {l' : Nat} {ds' : List Cond}
    {S' : Summary} (hC : C.E = ps ++ [(l', ds', S')]) (ho : Kernel.ordered C.S = true)
    (hoE : C.E.all (fun b => Kernel.ordered b.2.2) = true) {d : Nat}
    {pins : List (Nat × Kernel.IdxBnd)}
    (hpw : pins.all (fun e => Kernel.stepW P fn d (Kernel.pathW P fn d (Kernel.paramW fn) C.S ps)
      S' e.1 == some e.2.width) = true) :
    ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b) := by
  intro r B hlk
  have hI0 : ∀ r w, Kernel.paramW fn r = some w → ∃ b : BitVec w, V.regs r = some (.bits w b) := by
    intro r w h
    unfold Kernel.paramW at h
    split at h
    · rename_i w' hq
      cases h
      obtain ⟨q, hq1, hq2⟩ := Option.bind_eq_some_iff.1 hq
      obtain ⟨x, -, hx⟩ := hA r q w hq1 hq2
      exact ⟨x, hx⟩
    · cases h
  rw [hC, List.all_append, Bool.and_eq_true] at hoE
  have hT := Kernel.pathW_val (d := d) hv false ps (l := C.l) hI0 hP hF hE ho hoE.1
  have hk1 := Valuation.roundWith_k false C.l C.S ps 1 V
  rw [Function.iterate_one] at hk1
  have hlast : (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1 =
      Valuation.roundWith false C.l C.S ps V := by
    rw [Valuation.lastWith_append]
    rfl
  have hS' : Kernel.ordered S' = true := by simpa using hoE.2
  obtain ⟨l₁, l₂, he, -⟩ := List.lookup_eq_some_iff.1 hlk
  have hm : (r, B) ∈ pins := by rw [he]; simp
  have hw := List.all_eq_true.1 hpw _ hm
  rw [hlast]
  exact Kernel.stepW_out hv hT (by rw [hk1.1]; exact hP) (hk1.2.1.trans hF)
    (by rw [hk1.1]; exact hE) hS' r B.width (beq_iff_eq.1 hw)

/-- **Whether a counted loop's round keeps a table of register widths**, for program `P`, kernel
`fn`, depth `d`, table `t` (register, width), header summary `H` and round path `B`: the header
and the round's blocks are ordered (`Kernel.ordered`), and `Kernel.pathW` across the round from
the table's widths gives each entry of `t` its width. -/
def Kernel.roundW (P : Program) (fn : Func) (d : Nat) (t : List (Nat × Nat)) (H : Summary)
    (B : List (Nat × List Cond × Summary)) : Bool :=
  Kernel.ordered H && B.all (fun b => Kernel.ordered b.2.2) &&
    t.all fun e => Kernel.pathW P fn d (fun r => t.lookup r) H B e.1 == some e.2

/-- **A table `Kernel.roundW` accepts holds at every head**, for every program `P`, kernel `fn`,
depth `d`, table `t`, flag `c`, header `h` with summary `H`, round path `B`, valid launch `L`,
thread `n` and valuation `V` of `P`, `fn` and `L.env n` whose registers are words of `t`'s widths
(`hI`): after every number `i` of rounds (`Valuation.roundWith c h H B`'s `i`-th iterate), each
register `t` lists holds a word of its width. By induction on `i` (`Kernel.pathW_val`,
`Valuation.roundWith_k`). Whether the rounds' guards hold is not read. -/
theorem Kernel.rounds_regs {P : Program} {fn : Func} {d : Nat} {t : List (Nat × Nat)} {c : Bool}
    {h : Nat} {H : Summary} {B : List (Nat × List Cond × Summary)}
    (hk : Kernel.roundW P fn d t H B = true) {L : Launch} (hv : L.Valid) {n : Nat}
    {V : Valuation} (hI : ∀ r w, t.lookup r = some w → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) (i : Nat) :
    ∀ r w, t.lookup r = some w →
      ∃ b : BitVec w, ((Valuation.roundWith c h H B)^[i] V).regs r = some (.bits w b) := by
  simp only [Kernel.roundW, Bool.and_eq_true] at hk
  obtain ⟨⟨hH, hB⟩, ht⟩ := hk
  induction i with
  | zero => exact hI
  | succ i ih =>
    intro r w hr
    rw [Function.iterate_succ_apply']
    have hk' := Valuation.roundWith_k c h H B i V
    refine Kernel.pathW_val (P := P) (d := d) hv c B ih (by rw [hk'.1]; exact hP)
      (hk'.2.1.trans hfn) (by rw [hk'.1]; exact hE) hH hB r w ?_
    have hm : (r, w) ∈ t := by
      obtain ⟨l₁, l₂, h, -⟩ := List.lookup_eq_some_iff.1 hr
      simp [h]
    exact beq_iff_eq.1 (List.all_eq_true.1 ht (r, w) hm)

/-- The width of a counted loop's comparison, for header summary `H`: the width `w` of the
`icmp` at node `j` of `H` when `H`'s exit is a conditional branch (`cond` or `phi`) on node `j`,
else `none`. The counter holds a word of this width at each head (`Kernel.loop_ctr`). -/
def Kernel.cmpW (H : Summary) : Option Nat :=
  match H.exit with
  | .cond (.node j) _ _ | .phi (.node j) _ _ => match H.nodes[j]? with
    | some (.icmp _ w _ _) => some w
    | _ => none
  | _ => none

/-- **A counted loop's entry facts from the decided test**, for every program `P`, kernel `fn`,
flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with one loop `L` (`hL`) and
obligations `ds` that `Kernel.loopDec` accepts (`ht`), valuation `V` of `fn` (`hF`) whose integer
parameters' registers hold the words of `args` (`hA`) and that walks the path in (`hw`), and
comparison width `w` (`Kernel.cmpW`): the path in is flat (`Kernel.flat`), the header's bound is a
word of width `w` at the loop's first head (`Kernel.BoundAt`, from `Kernel.loopOf_bound`: the
width is the header's comparison's), the path in's last exit goes to the header
(`Kernel.edgeWith_of_walk`) and the header's `phi`s evaluate on that edge (`Kernel.phisOn_lit`):
the premises `hE`, `hB`, `hin` and `hpin` of `Kernel.loopOf_counter_args`,
`Kernel.roundDests_loop` and `Kernel.roundBufs_dests`. -/
theorem Kernel.loop_in {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {ds : List Cond} (ht : Kernel.loopDec fn C L ds = true)
    {args : List Val} {V : Valuation} (hF : V.fn = fn)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith c V ((C.l, C.ds, C.S) :: C.E)) {w : Nat} (hc : Kernel.cmpW L.H = some w) :
    Kernel.flat C.S C.E = true ∧
      (∃ B : BitVec w, Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B) ∧
      EdgeWith c L.h L.p V C.l C.ds C.S C.E ∧ Kernel.PhisOn c fn L.h V C.l C.S C.E := by
  have ht' := ht
  simp only [Kernel.loopDec, Bool.and_eq_true] at ht'
  obtain ⟨⟨⟨⟨⟨⟨⟨hE, ho⟩, hp⟩, hxi⟩, -⟩, -⟩, -⟩, -⟩ := ht'
  obtain ⟨w', Bv, hBd⟩ :=
    Kernel.loopOf_bound (c := c) hl hL hF hE (fun b hm => List.all_eq_true.mp ho b hm) hA
  have hww : w' = w := by
    obtain ⟨cnd, d, e, j, p, x, b, hx, rfl, hj, -⟩ := hBd
    rcases hx with hx | hx <;> simp only [Kernel.cmpW, hx, hj, Option.some.injEq] at hc <;>
      exact hc
  subst hww
  exact ⟨hE, ⟨Bv, hBd⟩, Kernel.edgeWith_of_walk hF hxi hw, Kernel.phisOn_lit (c := c) hp V⟩

/-- **The counter's word at each head, from the rounds before it**, for every program `P`,
kernel `fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with one loop `L`
(`hL`) and obligations `ds` that `Kernel.loopDec` accepts (`ht`), arguments `args` the integer
parameters' registers hold at `V` (`hA`), walk of the path in (`hw`), comparison width `w`
(`Kernel.cmpW`) and count `n` below which the rounds ran (`Kernel.RoundsBefore`): the counter's
register holds the word of `n` of width `w` at the head after `n` rounds
(`Kernel.loopOf_counter_args`, with the entry facts of `Kernel.loop_in`). -/
theorem Kernel.loop_ctr {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {ds : List Cond} (ht : Kernel.loopDec fn C L ds = true)
    {args : List Val} {V : Valuation} (hF : V.fn = fn)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith c V ((C.l, C.ds, C.S) :: C.E)) {w : Nat} (hc : Kernel.cmpW L.H = some w)
    {n : Nat} (hR : Kernel.RoundsBefore c fn C L V n) :
    ((Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V)).regs F.ctr =
      some (.bits w (BitVec.ofNat w n)) := by
  obtain ⟨hE, ⟨_, hBd⟩, hin, hpin⟩ := Kernel.loop_in hl hL ht hF hA hw hc
  exact (Kernel.loopOf_counter_args hl hL hF hBd hE hA hin hpin n hR).2.2.1

/-- **The round's loads' buffers and cells at every thread, from the rounds before**, for every
program `P`, kernel `fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with one
loop `L` (`hL`) whose round's body is one block `b` (`hB1`), obligations `ds` that
`Kernel.loopDec` accepts (`ht`), valuation `V` of `P` and `fn` (`hP`, `hF`) whose integer
parameters' registers hold the words of `args` (`hA`) and that walks the path in (`hw`),
comparison width `w` (`Kernel.cmpW`), count `n` below the trip count (`hn`) below which the
rounds ran (`Kernel.RoundsBefore`), and `Kernel.roundBufs_dests`' premises at the path in's last
block (`hC`, `hg`, `hpe`, `hwp`, `hfa`) and decided ones (`hk`, `hkE`, `hkR`, `hbs`, with a
footprint `Fo` of `Pre` at `args` and `m` covering the round's buffers, `hFo`, `hcvF`):
`Kernel.RoundBufsOut` at the head after `n` rounds. `Kernel.roundBufs_dests` with `hB`, `hE`,
`hin` and `hpin` from `Kernel.loop_in` and `hD` from `Kernel.roundDests_loop`: no premise of
round `n` itself, and none of `hB`, `hin`, `hpin`, `hD` per thread. -/
theorem Kernel.roundBufs_at {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {ds : List Cond} (ht : Kernel.loopDec fn C L ds = true)
    {b : Nat × List Cond × Summary} (hB1 : L.B = [b]) {args : List Val} {V : Valuation}
    (hP : V.ctx.prog = P) (hF : V.fn = fn)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith c V ((C.l, C.ds, C.S) :: C.E)) {w : Nat} (hc : Kernel.cmpW L.H = some w)
    {n : Nat} (hR : Kernel.RoundsBefore c fn C L V n) (hn : n < F.trip.eval args)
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
    (hwp : ∀ r B, pins.lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b))
    (hfa : Kernel.FlagAgrees c V C.l C.S C.E) (hk : Kernel.pinsKept fn L.H L.B pins = true)
    (hkE : Kernel.pinsKept fn C.S C.E (Kernel.paramPins fn) = true)
    (hkR : Kernel.pinsKept fn L.H L.B (Kernel.paramPins fn) = true)
    {fuelA : Nat} {bases : List (Nat × Nat)} {bs bs' : List Kernel.FootBuf}
    (hbs : Kernel.roundBufs P fn fuelA F w bases pins L bs = some bs') {Fo : Kernel.Foot} {m : Mem}
    (hFo : Fo.Pre fn P.layout args m) (hcvF : ∀ x ∈ bs', ∃ e ∈ Fo.bufs, x.Covers e) :
    Kernel.RoundBufsOut P fn c C F L V
      ((Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V)) w args
      pins fuelA bases bs' m := by
  obtain ⟨hE, ⟨_, hBd⟩, hin, hpin⟩ := Kernel.loop_in hl hL ht hF hA hw hc
  exact Kernel.roundBufs_dests hl hL hP hF hBd hE hA hin hpin n hR hC hg hpe hwp hfa hk hkE hkR
    hbs hFo hcvF rfl (Kernel.roundDests_loop hl hL hF hBd hE hA hin hpin n hR hB1 hn) hn

/-- **The round's loads' buffers and cells at every thread, from a counted loop's footprint**,
for every program `P`, kernel `fn`, flag `c`, fuel and footprint `Fo` of `Kernel.footLoopOf`
(`h`) at the result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with one loop `L` (`hL`) whose
round's body is one block (`hB1`): under the decided tests `Kernel.loopDec` (`ht`), no
`fmul contract` product on the path in but at its last block (`hnp`), the round keeping the
loop's pins and the parameters' registers and the path in keeping the latter (`hk`, `hkE`,
`hkR`) and the header comparing words of the counter's width (`hc`), and, at a valuation `V` of
`P` and `fn` (`hP`, `hF`) whose integer parameters' registers hold the words of `args` (`hA`)
that walks the path in (`hw`, its last block `(l', ds', S')` after `ps`, `hC`) with the pins'
operands words of their widths at the path in's last block (`hwp`), arguments and memory of
`Fo.Pre` (`hFo`) and a count `n` below the trip count (`hn`) below which the rounds ran (`hR`):
`Kernel.RoundBufsOut` at the head after `n` rounds, at the footprint's round buffers
(`Fo.bufs.tail`), bases `Kernel.loopBases` and pins `Kernel.loopPins`. `Kernel.roundBufs_at`
with `hbs` and `hcvF` from `Kernel.footLoopOf_some`, `hpe` from `Kernel.loopPins`, `hg` from the
walk's exits (`Kernel.guardsTo_hg`, the flag changing no entry before the last block,
`Kernel.lastWith_flag`) and `hfa` from `Kernel.flagAgrees_noProds`. -/
theorem Kernel.roundBufs_foot {P : Program} {fn : Func} {c : Bool} {fuel : Nat}
    {Fo : Kernel.Foot} (h : Kernel.footLoopOf P fn c fuel = some Fo) {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {ds : List Cond} (ht : Kernel.loopDec fn C L ds = true)
    {b : Nat × List Cond × Summary} (hB1 : L.B = [b])
    (hnp : pathNoProds ((C.l, C.ds, C.S) :: C.E).dropLast = true)
    (hk : Kernel.pinsKept fn L.H L.B (Kernel.loopPins P fn fuel C L) = true)
    (hkE : Kernel.pinsKept fn C.S C.E (Kernel.paramPins fn) = true)
    (hkR : Kernel.pinsKept fn L.H L.B (Kernel.paramPins fn) = true)
    (hc : Kernel.cmpW L.H = Kernel.ctrWidth fn F) {args : List Val} {V : Valuation}
    (hP : V.ctx.prog = P) (hF : V.fn = fn)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith c V ((C.l, C.ds, C.S) :: C.E)) {ps : List (Nat × List Cond × Summary)}
    {l' : Nat} {ds' : List Cond} {S' : Summary} (hC : C.E = ps ++ [(l', ds', S')])
    (hwp : ∀ r B, (Kernel.loopPins P fn fuel C L).lookup r = some B → ∃ b : BitVec B.width,
      (Kernel.regOut S' r).eval (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1
        (vals (V.lastWith false C.l C.S (ps ++ [(l', ds', S')])).1 S'.nodes) =
          .ok (.bits B.width b))
    {m : Mem} (hFo : Fo.Pre fn P.layout args m) {n : Nat}
    (hR : Kernel.RoundsBefore c fn C L V n) (hn : n < F.trip.eval args) :
    ∃ w, Kernel.ctrWidth fn F = some w ∧ Kernel.RoundBufsOut P fn c C F L V
      ((Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V)) w args
      (Kernel.loopPins P fn fuel C L) fuel (Kernel.loopBases P fn fuel C L) Fo.bufs.tail m := by
  obtain ⟨C', F', L', _, _, _, _, _, _, _, _, w, bs, _, _, _, _, _, _, _, _, _, _, _, _, hl', hL',
    -, -, -, hw₀, hbs, -, -, -, -, rfl⟩ := Kernel.footLoopOf_some h
  rw [hl] at hl'
  cases hl'
  rw [hL] at hL'
  cases hL'
  rw [hw₀] at hc
  have hIL : Kernel.inLast C = (l', ds', S') := by
    rw [Kernel.inLast, hC, List.getLast?_concat]
    rfl
  have hpe : ∀ r B, (Kernel.loopPins P fn fuel C L).lookup r = some B →
      Kernel.idxUb P fn fuel (Kernel.guardsTo [] [] l' ((C.l, C.ds, C.S) :: C.E).dropLast) 64
        (Kernel.retHead ((((C.l, C.ds, C.S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse))
        (Kernel.regOut S' r) = some B := by
    intro r B hlk
    obtain ⟨l₁, l₂, he, -⟩ := List.lookup_eq_some_iff.1 hlk
    have hm : (r, B) ∈ Kernel.loopPins P fn fuel C L := by rw [he]; simp
    simp only [Kernel.loopPins, List.mem_filterMap, Option.map_eq_some_iff, Prod.mk.injEq] at hm
    obtain ⟨_, -, B', hB', rfl, rfl⟩ := hm
    rw [hIL, Kernel.inCtx, hC] at hB'
    rw [hC]
    exact hB'
  have hd : ∀ qs y, qs ++ [y] <+: ps ++ [(l', ds', { S' with exit := .ret })] →
      (V.lastWith false C.l C.S qs).2.2.exit.dest (V.lastWith false C.l C.S qs).1
        (vals (V.lastWith false C.l C.S qs).1 (V.lastWith false C.l C.S qs).2.2.nodes) =
          some y.1 := by
    intro qs y hq
    have hqE : qs <+: C.E := by
      rw [hC]
      rcases List.prefix_concat_iff.1 hq with he | hq
      · obtain ⟨rfl, -⟩ := List.append_inj' he rfl
        exact List.prefix_append _ _
      · exact ((List.prefix_append qs [y]).trans hq).trans (List.prefix_append _ _)
    rw [← Kernel.lastWith_flag hnp hqE c]
    have hw' := hw
    rw [hC] at hw'
    exact WalkWith.dests_last (Sb' := { S' with exit := .ret }) hw' qs y hq
  have hsplit : (C.l, C.ds, C.S) :: (ps ++ [(l', ds', { S' with exit := .ret })]) =
      ((C.l, C.ds, C.S) :: C.E).dropLast ++ [(l', ds', { S' with exit := .ret })] := by
    have e : ((C.l, C.ds, C.S) :: (ps ++ [(l', ds', S')])).dropLast = (C.l, C.ds, C.S) :: ps :=
      List.dropLast_concat (l₁ := (C.l, C.ds, C.S) :: ps)
    rw [hC, e]
    rfl
  refine ⟨w, hw₀, Kernel.roundBufs_at hl hL ht hB1 hP hF hA hw hc hR hn hC
    (Kernel.guardsTo_hg hd hsplit) hpe hwp (Kernel.flagAgrees_noProds hnp) hk hkE hkR hbs hFo
    (fun x hx => ⟨x, List.mem_cons_of_mem _ hx, .refl x⟩)⟩

/-- **The registers at a counted loop's round block's entry are words of known widths**, for
every program `P`, kernel `fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`)
with one loop `L` (`hL`) and obligations `ds` that `Kernel.loopDec` accepts (`ht`), valid launch
`La`, thread `k`, valuation `V` of `P`, `fn` and `La.env k` at the path in's entry whose integer
parameters' registers hold the words of `args` (`hA`) and that walks the path in (`hw`), depth
`d`, table `t` that the path in gives (`ht0`: `Kernel.pathW` from `Kernel.paramW`) and the rounds
keep (`hk`, `Kernel.roundW`), comparison width `w` (`Kernel.cmpW`) and count `n` below which the
rounds ran (`Kernel.RoundsBefore`): at the entry of the block the header exits to after `n`
rounds, each register is a word of the width `Kernel.stepW` carries across the header from `t`
with the counter `F.ctr` at width `w` (`Kernel.pathW_val`, `Kernel.rounds_regs`,
`Kernel.loop_ctr`, `Kernel.stepW_val`). For every program and loop. -/
theorem Kernel.round_regs {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {ds : List Cond} (ht : Kernel.loopDec fn C L ds = true) {La : Launch}
    (hv : La.Valid) {k : Nat} {args : List Val} {V : Valuation} (hP : V.ctx.prog = P)
    (hF : V.fn = fn) (hE : V.ctx.env = La.env k)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith c V ((C.l, C.ds, C.S) :: C.E)) {d : Nat} {t : List (Nat × Nat)}
    (ht0 : t.all (fun e => Kernel.pathW P fn d (Kernel.paramW fn) C.S C.E e.1 == some e.2) = true)
    (hk : Kernel.roundW P fn d t L.H L.B = true) {w : Nat} (hc : Kernel.cmpW L.H = some w)
    {n : Nat} (hR : Kernel.RoundsBefore c fn C L V n) :
    ∀ r w', Kernel.stepW P fn d (fun r => if r = F.ctr then some w else t.lookup r) L.H r =
        some w' →
      ∃ b : BitVec w', (((Valuation.roundWith c L.h L.H L.B)^[n]
        (Valuation.roundWith c C.l C.S C.E V)).intoWith c L.h L.H).regs r = some (.bits w' b) := by
  have ht' := ht
  simp only [Kernel.loopDec, Bool.and_eq_true, List.all_cons] at ht'
  obtain ⟨⟨⟨⟨⟨⟨⟨-, hoS, hoE⟩, -⟩, -⟩, -⟩, -⟩, -⟩, -⟩ := ht'
  have hI0 : ∀ r w, Kernel.paramW fn r = some w → ∃ b : BitVec w, V.regs r = some (.bits w b) := by
    intro r w h
    unfold Kernel.paramW at h
    split at h
    · rename_i w' hq
      cases h
      obtain ⟨q, hq1, hq2⟩ := Option.bind_eq_some_iff.1 hq
      obtain ⟨x, -, hx⟩ := hA r q w hq1 hq2
      exact ⟨x, hx⟩
    · cases h
  have hT := Kernel.pathW_val (d := d) hv c C.E (l := C.l) hI0 hP hF hE hoS hoE
  have hk1 := Valuation.roundWith_k c C.l C.S C.E 1 V
  rw [Function.iterate_one] at hk1
  have hP1 : (Valuation.roundWith c C.l C.S C.E V).ctx.prog = P := by rw [hk1.1]; exact hP
  have hE1 : (Valuation.roundWith c C.l C.S C.E V).ctx.env = La.env k := by rw [hk1.1]; exact hE
  have hF1 : (Valuation.roundWith c C.l C.S C.E V).fn = fn := hk1.2.1.trans hF
  have hT' : ∀ r w, t.lookup r = some w →
      ∃ b : BitVec w, (Valuation.roundWith c C.l C.S C.E V).regs r = some (.bits w b) := by
    intro r w hr
    have hm : (r, w) ∈ t := by
      obtain ⟨l₁, l₂, h, -⟩ := List.lookup_eq_some_iff.1 hr
      simp [h]
    exact hT r w (beq_iff_eq.1 (List.all_eq_true.1 ht0 (r, w) hm))
  have hRn := Kernel.rounds_regs (c := c) (h := L.h) hk hv hT' hP1 hF1 hE1 n
  have hkn := Valuation.roundWith_k c L.h L.H L.B n (Valuation.roundWith c C.l C.S C.E V)
  have hH : Kernel.ordered L.H = true := by
    simp only [Kernel.roundW, Bool.and_eq_true] at hk
    exact hk.1.1
  refine Kernel.stepW_val (P := P) hv (fun r w' h => ?_) (by rw [hkn.1]; exact hP1)
    (hkn.2.1.trans hF1) (by rw [hkn.1]; exact hE1) hH c L.h
  by_cases hr : r = F.ctr
  · subst hr
    have h' : w = w' := by simpa using h
    subst h'
    exact ⟨_, Kernel.loop_ctr hl hL ht hF hA hw hc hR⟩
  · have h' : t.lookup r = some w' := by simpa [hr] using h
    exact hRn r w' h'

/-- **A round block's word at every round below which the rounds ran**: under
`Kernel.round_regs`'s premises, for every ordered summary `S` (`Kernel.ordered`, the block the
header exits to) and operand `x` that `Kernel.regW` reads at depth `d` from the widths
`Kernel.stepW` carries across the header as width `w'` (`hx`), `x` evaluates on `S`'s node values
to a word of width `w'` at the entry of that block after `n` rounds (`Kernel.regW_val`,
`Valuation.intoWith_k`, `Valuation.roundWith_k`). For every program and loop. -/
theorem Kernel.round_word {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {ds : List Cond} (ht : Kernel.loopDec fn C L ds = true) {La : Launch}
    (hv : La.Valid) {k : Nat} {args : List Val} {V : Valuation} (hP : V.ctx.prog = P)
    (hF : V.fn = fn) (hE : V.ctx.env = La.env k)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith c V ((C.l, C.ds, C.S) :: C.E)) {d : Nat} {t : List (Nat × Nat)}
    (ht0 : t.all (fun e => Kernel.pathW P fn d (Kernel.paramW fn) C.S C.E e.1 == some e.2) = true)
    (hk : Kernel.roundW P fn d t L.H L.B = true) {w : Nat} (hc : Kernel.cmpW L.H = some w)
    {n : Nat} (hR : Kernel.RoundsBefore c fn C L V n) {S : Summary}
    (hS : Kernel.ordered S = true) {x : SVal} {w' : Nat}
    (hx : Kernel.regW P fn (Kernel.stepW P fn d (fun r => if r = F.ctr then some w else t.lookup r)
      L.H) S d x = some w') :
    ∃ b : BitVec w', x.eval (((Valuation.roundWith c L.h L.H L.B)^[n]
        (Valuation.roundWith c C.l C.S C.E V)).intoWith c L.h L.H)
      (vals (((Valuation.roundWith c L.h L.H L.B)^[n]
        (Valuation.roundWith c C.l C.S C.E V)).intoWith c L.h L.H) S.nodes) = .ok (.bits w' b) := by
  have hk1 := Valuation.roundWith_k c C.l C.S C.E 1 V
  rw [Function.iterate_one] at hk1
  have hkn := Valuation.roundWith_k c L.h L.H L.B n (Valuation.roundWith c C.l C.S C.E V)
  have hi := Valuation.intoWith_k c ((Valuation.roundWith c L.h L.H L.B)^[n]
    (Valuation.roundWith c C.l C.S C.E V)) L.h L.H
  exact Kernel.regW_val (P := P) hv
    (Kernel.round_regs hl hL ht hv hP hF hE hA hw ht0 hk hc hR)
    (by rw [hi.1, hkn.1, hk1.1]; exact hP) (hi.2.1.trans (hkn.2.1.trans (hk1.2.1.trans hF)))
    (by rw [hi.1, hkn.1, hk1.1]; exact hE) hS d hx

/-- **A counted loop's rounds keep every block's shape**, for every flag `c`, path in `(l, S, E)`
and round `(h, H, B)` whose summaries have no `alloca`'s effect (`SEff.allocates`), valuation
`V` and count `n`: the memory at the entry of the block the header exits to after `n` rounds has
`V`'s memory's shape at every number (`Valuation.lastWith_shape` along each path,
`Valuation.after_shape` at its last block). -/
theorem Valuation.rounds_shape (c : Bool) {l h : Nat} {S H : Summary}
    {E B : List (Nat × List Cond × Summary)} (hS : SEff.allocates S.effs = false)
    (hE : ∀ x ∈ E, SEff.allocates x.2.2.effs = false) (hH : SEff.allocates H.effs = false)
    (hB : ∀ x ∈ B, SEff.allocates x.2.2.effs = false) (V : Valuation) (n : Nat) :
    V.mem.SameShape (fun _ => True) (((Valuation.roundWith c h H B)^[n]
      (Valuation.roundWith c l S E V)).intoWith c h H).mem := by
  have hr : ∀ {l : Nat} {S : Summary} {ps : List (Nat × List Cond × Summary)} (W : Valuation),
      SEff.allocates S.effs = false → (∀ x ∈ ps, SEff.allocates x.2.2.effs = false) →
      W.mem.SameShape (fun _ => True) (Valuation.roundWith c l S ps W).mem := by
    intro l S ps W hS hps
    obtain ⟨h₁, h₂⟩ := Valuation.lastWith_shape c W l S ps hS hps
    refine Mem.SameShape.trans' h₁ ?_
    show Mem.SameShape _ _ (((W.lastWith c l S ps).1.intoWith c _ _).mem)
    rw [Valuation.intoWith_mem]
    exact Valuation.after_shape h₂
  have hi : ∀ i, V.mem.SameShape (fun _ => True)
      ((Valuation.roundWith c h H B)^[i] (Valuation.roundWith c l S E V)).mem := by
    intro i
    induction i with
    | zero => exact hr V hS hE
    | succ i ih =>
      rw [Function.iterate_succ_apply']
      exact Mem.SameShape.trans' ih (hr _ hH hB)
  refine Mem.SameShape.trans' (hi n) ?_
  rw [Valuation.intoWith_mem]
  exact Valuation.after_shape hH

/-- A summary's `getelementptr` from a register, for kernel `fn`, summary `S` and node `j`: the
register `r` and index `idx` when node `j` of `S` is a `getelementptr` at statement `pc` of block
`lbl` whose base is register `r` and which `Kernel.gepSpace` accepts (one index, address space 0
or 1); else `none`. -/
def Kernel.gepAt (fn : Func) (S : Summary) (j : Nat) : Option (Nat × SVal) :=
  match S.nodes[j]? with
  | some (.gep lbl pc (.reg r) idx) =>
    if Kernel.gepSpace fn lbl pc then some (r, idx) else none
  | _ => none

/-- **A round's buffer `getelementptr` evaluates at every round below which the rounds ran**:
under `Kernel.round_word`'s premises, for every footprint `Fo` whose `Kernel.Foot.Pre` holds of
`args` and a memory `m` (`hPre`), buffer `e` of `Fo` whose argument names block `cb`
(`Kernel.argBlock`), entry valuation `V` whose memory has `m`'s shape at `cb` (`hsh`), path in
and round without `alloca`'s, and node `j` of the ordered summary `S` that `Kernel.gepAt` reads
as a `getelementptr` from register `r` by an index `Kernel.regW` reads (`hx`), where `r` holds the
pointer to `cb` at offset 0 at the head after the path in (`hb`) and no `phi` of `fn` and no block
of the round sets it (`hkr`, `Kernel.pinsKept`): node `j` evaluates at the entry of the block the
header exits to after `n` rounds. The base keeps its value (`Kernel.pinsKept_lookup`,
`Valuation.iterate_regs_keep`, `Valuation.intoWith_regs_keep`), the index is a word
(`Kernel.round_word`), the memory keeps `m`'s shape
(`Valuation.rounds_shape`), and on such a memory the `getelementptr` of a buffer at any word has
a value (`Kernel.Foot.Pre.gep_ok`, `SNode.eval_gep_at`). For every program and loop. -/
theorem Kernel.round_gep {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {ds : List Cond} (ht : Kernel.loopDec fn C L ds = true) {La : Launch}
    (hv : La.Valid) {k : Nat} {args : List Val} {V : Valuation} (hP : V.ctx.prog = P)
    (hF : V.fn = fn) (hE : V.ctx.env = La.env k)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith c V ((C.l, C.ds, C.S) :: C.E)) {d : Nat} {t : List (Nat × Nat)}
    (ht0 : t.all (fun e => Kernel.pathW P fn d (Kernel.paramW fn) C.S C.E e.1 == some e.2) = true)
    (hk : Kernel.roundW P fn d t L.H L.B = true) {w : Nat} (hc : Kernel.cmpW L.H = some w)
    {n : Nat} (hR : Kernel.RoundsBefore c fn C L V n) {Fo : Kernel.Foot} {m : Mem}
    (hPre : Fo.Pre fn P.layout args m) {e : Kernel.FootBuf} (he : e ∈ Fo.bufs) {cb : Nat}
    (hcb : Kernel.argBlock fn args e.param = some cb) (hsh : m.SameShape (· = cb) V.mem)
    (haS : SEff.allocates C.S.effs = false) (haE : ∀ x ∈ C.E, SEff.allocates x.2.2.effs = false)
    (haH : SEff.allocates L.H.effs = false) (haB : ∀ x ∈ L.B, SEff.allocates x.2.2.effs = false)
    {S : Summary} (hS : Kernel.ordered S = true) {j r : Nat} {idx : SVal}
    (hj : Kernel.gepAt fn S j = some (r, idx))
    (hb : (Valuation.roundWith c C.l C.S C.E V).regs r = some (.ptr ⟨cb, 0⟩))
    (hkr : Kernel.pinsKept fn L.H L.B [(r, ())] = true)
    (hx : (Kernel.regW P fn (Kernel.stepW P fn d (fun r => if r = F.ctr then some w else t.lookup r)
      L.H) S d idx).isSome = true) :
    (Cond.ok (.node j)).Holds (((Valuation.roundWith c L.h L.H L.B)^[n]
        (Valuation.roundWith c C.l C.S C.E V)).intoWith c L.h L.H)
      (vals (((Valuation.roundWith c L.h L.H L.B)^[n]
        (Valuation.roundWith c C.l C.S C.E V)).intoWith c L.h L.H) S.nodes) := by
  unfold Kernel.gepAt at hj
  split at hj
  · rename_i lbl pc r' idx' hjn
    by_cases hg : Kernel.gepSpace fn lbl pc = true
    · simp only [hg, ↓reduceIte, Option.some.injEq, Prod.mk.injEq] at hj
      obtain ⟨rfl, rfl⟩ := hj
      obtain ⟨wi, hwi⟩ := Option.isSome_iff_exists.1 hx
      obtain ⟨bi, hbi⟩ := Kernel.round_word hl hL ht hv hP hF hE hA hw ht0 hk hc hR hS hwi
      obtain ⟨dst, fl, src, a, pv, ix, md, hst, ha⟩ := Kernel.gepSpace_some hg
      obtain ⟨cb', hcb', hgo⟩ := Kernel.Foot.Pre.gep_ok hPre he ha fl src bi
      rw [hcb, Option.some.injEq] at hcb'
      subst hcb'
      have hk1 := Valuation.roundWith_k c C.l C.S C.E 1 V
      rw [Function.iterate_one] at hk1
      have hkn := Valuation.roundWith_k c L.h L.H L.B n (Valuation.roundWith c C.l C.S C.E V)
      have hi := Valuation.intoWith_k c ((Valuation.roundWith c L.h L.H L.B)^[n]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H
      have hsh' : m.SameShape (· = cb) (((Valuation.roundWith c L.h L.H L.B)^[n]
          (Valuation.roundWith c C.l C.S C.E V)).intoWith c L.h L.H).mem := fun b hb' =>
        (hsh b hb').trans (Valuation.rounds_shape c haS haE haH haB V n b trivial)
      obtain ⟨v, hgv⟩ := hgo _ hsh'
      obtain ⟨hPR, hSR⟩ := Kernel.pinsKept_lookup (r := r') (b := ()) hkr (by simp [List.lookup])
      have hfn1 : (Valuation.roundWith c C.l C.S C.E V).fn = fn := hk1.2.1.trans hF
      have hfn : ((Valuation.roundWith c L.h L.H L.B)^[n]
          (Valuation.roundWith c C.l C.S C.E V)).fn = fn := hkn.2.1.trans hfn1
      have hH : (L.H.regs.lookup r').isNone = true := by
        simp only [List.all_cons, Bool.and_eq_true] at hSR
        exact hSR.1
      have hbase : (((Valuation.roundWith c L.h L.H L.B)^[n]
          (Valuation.roundWith c C.l C.S C.E V)).intoWith c L.h L.H).regs r' =
            some (.ptr ⟨cb, 0⟩) := by
        rw [Valuation.intoWith_regs_keep c hfn hPR L.h L.H]
        show regVal _ (vals _ L.H.nodes) L.H.regs r' = some _
        simp only [regVal, Option.isNone_iff_eq_none.1 hH]
        exact Valuation.iterate_regs_keep (c := c) (h := L.h) hfn1 hPR hSR hb n
      refine ⟨v, SVal.node_eval_of hjn (SNode.eval_gep_at
        (hi.2.1.trans (hkn.2.1.trans (hk1.2.1.trans hF))) (by rw [hi.1, hkn.1, hk1.1]; exact hP)
        hst (SVal.eval_ok_take hbi fun i' hi' _ => Kernel.ordered_lt hS hjn (by
          subst hi'; simp [SNode.opnds])) ?_ hgv)⟩
      simp [SVal.eval, hbase, pure, Except.pure]
    · simp only [hg] at hj
      cases hj
  · cases hj

/-- **A buffer's base in a register at the head after the path in**, for every footprint `F`:
for arguments `args` and memory `m` of `F.Pre` (`hP`), start `(g, c)` (`h`), thread `k` of `g`
(`hk`) with frame `f` (`hf`), memory `M` of `Kernel.Foot.Keeps` at a set `T` of threads with `k`
(`hM`, `hT`), step count `n`, flag `cf`, ordered first block `S` of the path in `(l, S, E)`
(`ho`) whose exit is no `phi` (`hx`) and whose effects allocate nothing (`hal`), buffer `e` of
`F` whose argument names block `cb` (`hc`), and register `r` whose value in `S`
(`Summary.regs`) `Kernel.bufParam` reads as `e`'s parameter (`hb`), which no `phi` of `fn`
(`hph`) and no later block of the path in (`hE`) sets: `r` holds the pointer to `cb` at offset 0
at the head after the path in (`Valuation.roundWith cf l S E`) from thread `k`'s entry valuation
on `M` (`Kernel.Foot.Pre.base_val` at `S`, `Valuation.intoWith_regs_keep`,
`Valuation.afterWith_regs_out`, `Valuation.iterate_regs_keep` across `E`). The premise `hb` of
`Kernel.round_gep`. For every program. -/
theorem Kernel.Foot.head_base {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {T : Nat → Prop} {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem T M) (hT : T k) (n : Nat) (cf : Bool)
    {fuel l : Nat} {S : Summary} {E : List (Nat × List Cond × Summary)}
    (ho : Kernel.ordered S = true) (hx : (S.exit matches .phi ..) = false)
    (hal : SEff.allocates S.effs = false) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {cb : Nat}
    (hc : Kernel.argBlock fn args e.param = some cb) {r : Nat}
    (hb : (S.regs.lookup r).bind (Kernel.bufParam P.layout fn fuel [S]) = some e.param)
    (hph : Func.phiSets fn r = false)
    (hE : (E.map (·.2.2)).all (fun S => (S.regs.lookup r).isNone) = true)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    (Valuation.roundWith cf l S E (Valuation.entry (c k) n M f)).regs r = some (.ptr ⟨cb, 0⟩) := by
  obtain ⟨-, -, hfn', -, -, -⟩ := Kernel.start_entry h hk hf M n hfn
  obtain ⟨x, hr, hbx⟩ := Option.bind_eq_some_iff.1 hb
  have hx1 : ∀ b ∈ [(l, ([] : List Cond), S)], ∀ x d e, b.2.2.exit ≠ .phi x d e := by
    intro b hb' x d e he'
    rw [List.mem_singleton] at hb'
    subst hb'
    have he'' : S.exit = .phi x d e := he'
    rw [he''] at hx
    exact Bool.noConfusion hx
  have ho1 : ∀ b ∈ [(l, ([] : List Cond), S)], Kernel.ordered b.2.2 = true := by
    intro b hb'; rw [List.mem_singleton] at hb'; subst hb'; exact ho
  have hbase := Kernel.Foot.Pre.base_val (l := l) (ds := []) (ps := []) hP h hk hf (hM.1 k hT) n
    hx1 ho1 hbx hc (Kernel.Foot.Pre.block_ne hP he hc) hal (fun _ h => by cases h)
    (Kernel.Foot.Keeps.space hP h hM he hc) hfn
  have h1 : ((Valuation.entry (c k) n M f).intoWith cf l S).regs r = some (.ptr ⟨cb, 0⟩) := by
    rw [Valuation.intoWith_regs_keep cf hfn' hph l S, Valuation.afterWith_regs_out]
    simp only [Kernel.regOut, hr, Option.getD]
    exact congrArg Except.toOption hbase
  cases E with
  | nil => exact h1
  | cons b E =>
    obtain ⟨l', ds', S'⟩ := b
    have hk1 := Valuation.intoWith_k cf (Valuation.entry (c k) n M f) l S
    have := Valuation.iterate_regs_keep (c := cf) (h := l') (S := S') (B := E)
      (hk1.2.1.trans hfn') hph hE h1 1
    rw [Function.iterate_one] at this
    exact this

/-- The registers the nodes of a loop's header and round read, for loop `L`: each `reg`
operand (`SNode.opnds`) of each node of `L.H` and of the round's blocks `L.B`, in order. -/
def Kernel.roundRegs (L : LoopSeg) : List Nat :=
  (L.H :: L.B.map (·.2.2)).flatMap fun S => S.nodes.flatMap fun nd => nd.opnds.filterMap fun
    | .reg r => some r
    | _ => none

/-- **The widths the path into a loop gives a list of registers**, for program `P`, kernel `fn`,
depth `d`, chain `C` and registers `rs`: each register of `rs` that `Kernel.pathW` across the
path in from the integer parameters' widths (`Kernel.paramW`) gives a width, with that width (the
table `t` of `Kernel.round_regs`, at `Kernel.roundRegs`). -/
def Kernel.loopW (P : Program) (fn : Func) (d : Nat) (C : LoopChain) (rs : List Nat) :
    List (Nat × Nat) :=
  rs.filterMap fun r => (Kernel.pathW P fn d (Kernel.paramW fn) C.S C.E r).map (r, ·)

end MojoProof.Sym
