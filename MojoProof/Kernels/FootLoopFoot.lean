import MojoProof.Kernels.FootLoopJoin

/-!
# The reader of a counted loop's footprint whose rounds only load

docs/proofs/safe.md, "The footprint through a counted loop (plan)": the first layers of the
footprint of a kernel with one counted loop (`Kernel.loopOf`) whose round only loads. Code that
reads a kernel's chain, and theorems about what it reads; what a thread's run through the loop accesses is not
derived here.

* `Sym.Kernel.ctrWidth`: the counter's width, read off the header's `phi`.
* `Sym.Kernel.keptRegs`, `Sym.Kernel.loopBases`, `Sym.Kernel.loopPins`: the registers the path
  into the loop sets and the rounds keep (`Kernel.pinsKept` of each), those of them that hold a
  buffer's base (`Kernel.bufParam` on the path into the loop) and those that `Kernel.idxUb` bounds
  there, the base pins and bound pins of `Kernel.accLoop`.
* `Sym.Kernel.roundAcc`, `Sym.Kernel.blockBufs`, `Sym.Kernel.roundBufsAt`, `Sym.Kernel.roundBufs`:
  each effect of the round's blocks (the header, then `L.B`) read by `Kernel.accLoop` under the
  guards the round takes before its block (`Kernel.guardsTo`), joined by `Kernel.addBuf`; `none`
  at a store, an `alloca`, a lifetime marker, a load `Kernel.accLoop` does not read, or two reads
  of one buffer that `Kernel.addBuf` does not join.
* `Sym.Kernel.roundAcc_some`, `Sym.Kernel.blockBufs_covers`, `Sym.Kernel.roundBufsAt_covers`,
  `Sym.Kernel.roundBufs_covers`, for all programs: what `Kernel.roundBufs` reads covers the
  buffers it starts from and the `Kernel.accLoop` buffer of every effect of every block of the
  round, each effect a non-volatile load at its statement.
* `Sym.Kernel.exitFirst`: whether the header's exit has the first block of the path out as a
  successor other than the round's next block; `Sym.Kernel.loopOf_exit_first`:
  `Kernel.loopOf_exit` at that block, the caller's obligation `Kernel.loopOf_exit` leaves, here
  decided by the reader.
* `Sym.Kernel.loads_keep`, `Sym.Kernel.intoWith_keeps`, `Sym.Kernel.lastWith_summary`,
  `Sym.Kernel.lastWith_keeps`, `Sym.Kernel.roundWith_keeps`: effects that are all loads keep the
  memory's blocks and next number, along a block's edge, a path and every number of rounds.
* `Sym.Kernel.roundBufs_loads`, `Sym.Kernel.roundBufs_step`: a round `Kernel.roundBufs` reads
  only loads, so after every number of rounds, and at each block of the round from there, the
  memory has the blocks of the memory before the loop, and each of the round's loads has its
  buffer covered by the round's buffers; for all programs, the memory half of the invariant's step.
* `Sym.Kernel.roundBufs_full`: the step's two halves joined, for all programs: under
  `Kernel.accLoop_cell_at`'s premises, a footprint covering the round's buffers and round `n`'s
  premises below the trip count, the memory half above, and at every block of the round (the
  header included) each effect a load whose buffer the round's buffers cover and whose address is
  a cell of that buffer's block at the round's valuations.
* `Sym.Kernel.roundBufs_dests`: the same with round `n`'s walk replaced by the exits its proof
  reads (each block of the round's path to a block goes to the next), not the round's guards;
  `Sym.Kernel.roundDests_one`: at a round of one block those exits are the header's alone, so the
  round's loads' cells at round `n` need the walks of the rounds before `n` only
  (`Sym.Kernel.roundDests_loop`); `Sym.Kernel.RoundBufsOut`: the conclusions these share.

The reader of the whole footprint (the paths into and out of the loop with the round's buffers),
the exit's run and the theorem to `Kernel.Safe` are not here, so no kernel is proved Safe by this
module.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The width of a counted loop's counter**, for kernel `fn` and counted loop `F`: the integer
width `w` of the `phi` of the header `F.head` that sets the counter's register `F.ctr` (the first
statement of the header's block with that result); `none` when there is none or it is no
integer `phi`. -/
def Kernel.ctrWidth (fn : Func) (F : Kernel.FootLoop) : Option Nat := do
  let hb ← fn.blocks.find? (·.label == F.head)
  let st ← hb.stmts.toList.find? (·.res == some F.ctr)
  match st.inst with
  | .phi (.int w) _ => some w
  | _ => none

/-- **The registers a loop's rounds keep**, for kernel `fn`, chain `C` and loop `L`: without
repeats, in order, each register that a block of the path into the loop
`(C.l, C.ds, C.S) :: C.E` sets (`Summary.regs`) and that no `phi` of `fn` and no summary of the
round `L.H :: L.B` sets (`Kernel.pinsKept` of the one register). -/
def Kernel.keptRegs (fn : Func) (C : LoopChain) (L : LoopSeg) : List Nat :=
  ((((C.l, C.ds, C.S) :: C.E).flatMap (·.2.2.regs.map (·.1))).eraseDups).filter fun r =>
    Kernel.pinsKept fn L.H L.B [(r, ())]

/-- **The context of the path into a loop**, for chain `C`: the summaries of
`(C.l, C.ds, C.S) :: C.E`, the latest first, the last one's exit made `ret`
(`Kernel.retHead`). -/
def Kernel.inCtx (C : LoopChain) : List Summary :=
  Kernel.retHead ((((C.l, C.ds, C.S) :: C.E).map (·.2.2)).reverse)

/-- **The last block of the path into a loop**, for chain `C`: the last entry of
`(C.l, C.ds, C.S) :: C.E`. -/
def Kernel.inLast (C : LoopChain) : Nat × List Cond × Summary :=
  (C.E.getLast?).getD (C.l, C.ds, C.S)

/-- **The base pins of a loop**, for program `P`, kernel `fn`, fuel, chain `C` and loop `L`:
each register `r` of `Kernel.keptRegs fn C L` whose operand at the end of the path into the loop
(`Kernel.regOut` of its last block) `Kernel.bufParam` reads, in the path's context
(`Kernel.inCtx`), as parameter `i`'s buffer, with `i`. -/
def Kernel.loopBases (P : Program) (fn : Func) (fuel : Nat) (C : LoopChain) (L : LoopSeg) :
    List (Nat × Nat) :=
  (Kernel.keptRegs fn C L).filterMap fun r =>
    (Kernel.bufParam P.layout fn fuel (Kernel.inCtx C) (Kernel.regOut (Kernel.inLast C).2.2 r)).map
      (r, ·)

/-- **The bound pins of a loop**, for program `P`, kernel `fn`, fuel, chain `C` and loop `L`:
each register `r` of `Kernel.keptRegs fn C L` whose operand at the end of the path into the loop
(`Kernel.regOut` of its last block) `Kernel.idxUb` bounds by `B` at depth 64, in the path's
context (`Kernel.inCtx`) under the guards the path takes to its last block (`Kernel.guardsTo`),
with `B`. -/
def Kernel.loopPins (P : Program) (fn : Func) (fuel : Nat) (C : LoopChain) (L : LoopSeg) :
    List (Nat × Kernel.IdxBnd) :=
  let full := (C.l, C.ds, C.S) :: C.E
  let gs := Kernel.guardsTo [] [] (Kernel.inLast C).1 full.dropLast
  (Kernel.keptRegs fn C L).filterMap fun r =>
    (Kernel.idxUb P fn fuel gs 64 (Kernel.inCtx C) (Kernel.regOut (Kernel.inLast C).2.2 r)).map
      (r, ·)

/-- **A round's access**, for program `P`, kernel `fn`, fuel, counted loop `F` with a counter of
width `w`, base pins `bases`, bound pins `pins`, the guards `gs` the round takes before the block
and the round's blocks `ctx` to the effect's (the latest first): for a non-volatile `load` at its
statement, of type `t` through a pointer of space `sp` at alignment `al`, `Kernel.accLoop`'s
buffer (marked `!invariant.load` when its metadata has the attachment); `none` for every other
effect (a store, an `alloca`, a lifetime marker). -/
def Kernel.roundAcc (P : Program) (fn : Func) (fuel : Nat) (F : Kernel.FootLoop) (w : Nat)
    (bases : List (Nat × Nat)) (pins : List (Nat × Kernel.IdxBnd))
    (gs : List (List Summary × SVal × Bool)) (ctx : List Summary) : SEff → Option Kernel.FootBuf
  | .load lbl pc p => match fn.stmtAt lbl pc with
    | some ⟨_, .load false t (.mk (.ptr sp) _) al, md⟩ =>
      Kernel.accLoop P fn fuel F w bases pins gs ctx (md.any (·.1 == "invariant.load")) t sp al p
    | _ => none
  | _ => none

/-- **A block's reads added to a round's buffers**, for program `P`, kernel `fn`, fuel, counted
loop `F` with a counter of width `w`, base pins `bases`, bound pins `pins`, the round's blocks
`pre` before the block `b` and the buffers `bs`: each effect of `b`, in order, read by
`Kernel.roundAcc` under the guards the round takes before `b` (`Kernel.guardsTo` of `pre`) in
the context of the round's blocks to `b` (the latest first), added by `Kernel.addBuf`; `none` if
an effect is none `Kernel.roundAcc` reads or `Kernel.addBuf` refuses one. -/
def Kernel.blockBufs (P : Program) (fn : Func) (fuel : Nat) (F : Kernel.FootLoop) (w : Nat)
    (bases : List (Nat × Nat)) (pins : List (Nat × Kernel.IdxBnd))
    (pre : List (Nat × List Cond × Summary)) (b : Nat × List Cond × Summary)
    (bs : List Kernel.FootBuf) : Option (List Kernel.FootBuf) :=
  b.2.2.effs.foldlM (fun bs e =>
    (Kernel.roundAcc P fn fuel F w bases pins (Kernel.guardsTo [] [] b.1 pre)
      (b.2.2 :: (pre.map (·.2.2)).reverse) e).bind (Kernel.addBuf · bs)) bs

/-- **The buffers of a round's blocks from a block on**, for program `P`, kernel `fn`, fuel,
counted loop `F` with a counter of width `w`, base pins `bases` and bound pins `pins`: for the
round's blocks `pre` before the blocks `ps` and the buffers `bs`, each block of `ps` in order
added by `Kernel.blockBufs` after the blocks before it; `none` if one is none. -/
def Kernel.roundBufsAt (P : Program) (fn : Func) (fuel : Nat) (F : Kernel.FootLoop) (w : Nat)
    (bases : List (Nat × Nat)) (pins : List (Nat × Kernel.IdxBnd)) :
    List (Nat × List Cond × Summary) → List (Nat × List Cond × Summary) → List Kernel.FootBuf →
      Option (List Kernel.FootBuf)
  | _, [], bs => some bs
  | pre, b :: ps, bs => do
    let bs ← Kernel.blockBufs P fn fuel F w bases pins pre b bs
    Kernel.roundBufsAt P fn fuel F w bases pins (pre ++ [b]) ps bs

/-- **The buffers a round reads**, for program `P`, kernel `fn`, fuel, counted loop `F` with a
counter of width `w`, base pins `bases`, bound pins `pins` and loop `L`: starting from the
buffers `bs`, each effect of each block of the round `(L.h, L.dh, L.H) :: L.B`, in order, read by
`Kernel.roundAcc` under the guards the round takes before its block in the context of the round's
blocks to it, added by `Kernel.addBuf` (`Kernel.roundBufsAt` from no block before); `none` if an
effect is none `Kernel.roundAcc` reads (a store among them) or `Kernel.addBuf` refuses one. Its
theorem is `Kernel.roundBufs_covers`. -/
def Kernel.roundBufs (P : Program) (fn : Func) (fuel : Nat) (F : Kernel.FootLoop) (w : Nat)
    (bases : List (Nat × Nat)) (pins : List (Nat × Kernel.IdxBnd)) (L : LoopSeg)
    (bs : List Kernel.FootBuf) : Option (List Kernel.FootBuf) :=
  Kernel.roundBufsAt P fn fuel F w bases pins [] ((L.h, L.dh, L.H) :: L.B) bs

/-- **What a round's access is**, for every program `P`, kernel `fn`, fuel, counted loop `F`,
width `w`, pins, guards `gs`, context `ctx` and effect `e` that `Kernel.roundAcc` reads as the
buffer `a`: `e` is the `load` at position `pc` of block `lbl` through `p`, whose statement is a
non-volatile load of type `t` through a pointer of space `sp` at alignment `al` with metadata
`md`, and `Kernel.accLoop` reads it as `a` (`!invariant.load` when `md` has the attachment): the
premise `ha` of `Kernel.accLoop_cell_ofRound` at the round's load. In particular `e` is no
store. -/
theorem Kernel.roundAcc_some {P : Program} {fn : Func} {fuel : Nat} {F : Kernel.FootLoop}
    {w : Nat} {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)}
    {gs : List (List Summary × SVal × Bool)} {ctx : List Summary} {e : SEff}
    {a : Kernel.FootBuf} (h : Kernel.roundAcc P fn fuel F w bases pins gs ctx e = some a) :
    ∃ lbl pc p res t sp pv al md, e = .load lbl pc p ∧
      fn.stmtAt lbl pc = some ⟨res, .load false t (.mk (.ptr sp) pv) al, md⟩ ∧
      Kernel.accLoop P fn fuel F w bases pins gs ctx (md.any (·.1 == "invariant.load")) t sp al
        p = some a := by
  cases e with
  | load lbl pc p =>
    rw [Kernel.roundAcc.eq_1] at h
    split at h
    · rename_i res t sp pv al md hst
      exact ⟨lbl, pc, p, res, t, sp, pv, al, md, rfl, hst, h⟩
    · cases h
  | _ => cases h

/-- **A block's reads are covered**: for every program, kernel, fuel, loop, width, pins, blocks
`pre` before the block `b` and buffers `bs` that `Kernel.blockBufs` adds `b`'s reads to as `bs'`,
each buffer of `bs` and the buffer `Kernel.roundAcc` reads of each effect of `b` have a buffer of
`bs'` that covers them (`Kernel.FootBuf.Covers`). -/
theorem Kernel.blockBufs_covers {P : Program} {fn : Func} {fuel : Nat} {F : Kernel.FootLoop}
    {w : Nat} {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)}
    {pre : List (Nat × List Cond × Summary)} {b : Nat × List Cond × Summary} :
    ∀ {bs bs' : List Kernel.FootBuf},
      Kernel.blockBufs P fn fuel F w bases pins pre b bs = some bs' →
      (∀ x ∈ bs, ∃ e ∈ bs', x.Covers e) ∧ ∀ ef ∈ b.2.2.effs, ∃ a,
        Kernel.roundAcc P fn fuel F w bases pins (Kernel.guardsTo [] [] b.1 pre)
          (b.2.2 :: (pre.map (·.2.2)).reverse) ef = some a ∧ ∃ e ∈ bs', a.Covers e := by
  unfold Kernel.blockBufs
  generalize b.2.2.effs = xs
  induction xs with
  | nil =>
    intro bs bs' h
    rw [List.foldlM_nil] at h
    cases h
    exact ⟨fun x hx => ⟨x, hx, .refl x⟩, fun ef hef => by cases hef⟩
  | cons x xs ih =>
    intro bs bs' h
    rw [List.foldlM_cons] at h
    obtain ⟨bs₁, h₁, h⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨a, ha, h₁⟩ := Option.bind_eq_some_iff.1 h₁
    obtain ⟨⟨e₁, he₁, hc₁⟩, hbs⟩ := Kernel.addBuf_covers h₁
    obtain ⟨hk, has⟩ := ih h
    refine ⟨fun y hy => ?_, fun ef hef => ?_⟩
    · obtain ⟨e₂, he₂, hc₂⟩ := hbs y hy
      obtain ⟨e₃, he₃, hc₃⟩ := hk e₂ he₂
      exact ⟨e₃, he₃, hc₂.trans hc₃⟩
    · rcases List.mem_cons.1 hef with rfl | hef
      · obtain ⟨e₃, he₃, hc₃⟩ := hk e₁ he₁
        exact ⟨a, ha, e₃, he₃, hc₁.trans hc₃⟩
      · exact has ef hef

/-- **A round's reads are covered** (the theorem of `Kernel.roundBufsAt`): for every program,
kernel, fuel, loop, width, pins, blocks `pre` before the blocks `ps` and buffers `bs` that
`Kernel.roundBufsAt` reads as `bs'`, each buffer of `bs` has a buffer of `bs'` that covers it, and
for every split `ps = ps₁ ++ b :: ps₂`, `Kernel.roundAcc` reads each effect of `b` under the
guards the round takes before `b` (`Kernel.guardsTo` of `pre ++ ps₁`) in the context of the
round's blocks to `b`, as a buffer that a buffer of `bs'` covers. -/
theorem Kernel.roundBufsAt_covers {P : Program} {fn : Func} {fuel : Nat} {F : Kernel.FootLoop}
    {w : Nat} {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)} :
    ∀ {pre ps : List (Nat × List Cond × Summary)} {bs bs' : List Kernel.FootBuf},
      Kernel.roundBufsAt P fn fuel F w bases pins pre ps bs = some bs' →
      (∀ x ∈ bs, ∃ e ∈ bs', x.Covers e) ∧
        ∀ ps₁ b ps₂, ps = ps₁ ++ b :: ps₂ → ∀ ef ∈ b.2.2.effs, ∃ a,
          Kernel.roundAcc P fn fuel F w bases pins (Kernel.guardsTo [] [] b.1 (pre ++ ps₁))
            (b.2.2 :: ((pre ++ ps₁).map (·.2.2)).reverse) ef = some a ∧ ∃ e ∈ bs', a.Covers e
  | pre, [], bs, bs', h => by
    rw [Kernel.roundBufsAt, Option.some.injEq] at h
    subst h
    exact ⟨fun x hx => ⟨x, hx, .refl x⟩, fun ps₁ b ps₂ he => by
      cases ps₁ <;> simp at he⟩
  | pre, c :: ps, bs, bs', h => by
    rw [Kernel.roundBufsAt] at h
    obtain ⟨bs₁, h₁, h⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨hb₁, hc₁⟩ := Kernel.blockBufs_covers h₁
    obtain ⟨hk, has⟩ := Kernel.roundBufsAt_covers h
    refine ⟨fun y hy => ?_, fun ps₁ b ps₂ he ef hef => ?_⟩
    · obtain ⟨e₂, he₂, hc₂⟩ := hb₁ y hy
      obtain ⟨e₃, he₃, hc₃⟩ := hk e₂ he₂
      exact ⟨e₃, he₃, hc₂.trans hc₃⟩
    · cases ps₁ with
      | nil =>
        simp only [List.nil_append, List.cons.injEq] at he
        obtain ⟨rfl, rfl⟩ := he
        obtain ⟨a, ha, e₂, he₂, hc₂⟩ := hc₁ ef hef
        obtain ⟨e₃, he₃, hc₃⟩ := hk e₂ he₂
        exact ⟨a, by simpa using ha, e₃, he₃, hc₂.trans hc₃⟩
      | cons d ps₁ =>
        simp only [List.cons_append, List.cons.injEq] at he
        obtain ⟨rfl, rfl⟩ := he
        obtain ⟨a, ha, h'⟩ := has ps₁ b ps₂ rfl ef hef
        exact ⟨a, by simpa using ha, h'⟩

/-- **A round's reads are covered** (the theorem of `Kernel.roundBufs`): for every program `P`,
kernel `fn`, fuel, counted loop `F`, width `w`, pins, loop `L` and buffers `bs` that
`Kernel.roundBufs` reads as `bs'`, each buffer of `bs` has a buffer of `bs'` that covers it, and
for every block `b` of the round `(L.h, L.dh, L.H) :: L.B` after the blocks `ps₁`, each effect of
`b` is a load (`Kernel.roundAcc_some`) whose buffer `Kernel.roundAcc` reads under the guards the
round takes before `b` (`Kernel.guardsTo [] [] b.1 ps₁`) in the context of the round's blocks to
`b`, and a buffer of `bs'` covers it. For all programs: the round's effects are loads only, each
`Kernel.accLoop`'s, each in the footprint. -/
theorem Kernel.roundBufs_covers {P : Program} {fn : Func} {fuel : Nat} {F : Kernel.FootLoop}
    {w : Nat} {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)} {L : LoopSeg}
    {bs bs' : List Kernel.FootBuf}
    (h : Kernel.roundBufs P fn fuel F w bases pins L bs = some bs') :
    (∀ x ∈ bs, ∃ e ∈ bs', x.Covers e) ∧
      ∀ ps₁ b ps₂, (L.h, L.dh, L.H) :: L.B = ps₁ ++ b :: ps₂ → ∀ ef ∈ b.2.2.effs, ∃ a,
        Kernel.roundAcc P fn fuel F w bases pins (Kernel.guardsTo [] [] b.1 ps₁)
          (b.2.2 :: (ps₁.map (·.2.2)).reverse) ef = some a ∧ ∃ e ∈ bs', a.Covers e := by
  obtain ⟨hk, has⟩ := Kernel.roundBufsAt_covers h
  exact ⟨hk, fun ps₁ b ps₂ he ef hef => by simpa using has ps₁ b ps₂ he ef hef⟩

/-- **Whether a loop's header leaves for the path out**, for loop `L`: the first block of the
path out `L.X` (the header itself when `L.X` is empty) is a successor of the header's exit
(`Exit.succs`) other than the block the round enters after the header (the header itself on a
round of one block). The premises `ho` and `hon` of `Kernel.loopOf_exit` at that block. -/
def Kernel.exitFirst (L : LoopSeg) : Bool :=
  let o := (L.X.head?.map (·.1)).getD L.h
  L.H.exit.succs.contains o && o != (L.B.head?.map (·.1)).getD L.h

/-- **A counted loop's header at its trip count goes to the path out's first block**:
`Kernel.loopOf_exit` at the first block of `L.X`, for every program `P`, kernel `fn`, flag `c`,
loop `L` whose header leaves for it (`Kernel.exitFirst`, decided where the reader runs), under
`Kernel.loopOf_exit`'s premises; at the head `V'` after the trip count's rounds the header's exit
goes to `(L.X.head?.map (·.1)).getD L.h`. -/
theorem Kernel.loopOf_exit_first {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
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
    (hX : Kernel.exitFirst L = true) :
    L.H.exit.dest V' (vals V' L.H.nodes) = some ((L.X.head?.map (·.1)).getD L.h) := by
  simp only [Kernel.exitFirst, Bool.and_eq_true, List.contains_iff_mem, bne_iff_ne, ne_eq] at hX
  exact Kernel.loopOf_exit hl hL hF hB hE hA hin hpin hR hV hX.1 hX.2

/-- **A run of loads keeps the blocks**: for every valuation `V`, node values `vs`, list of
effects `es` that are all loads and memories `m`, `m'` with `es` applied in turn from `m` giving
`m'`, `m'` has `m`'s blocks and next number: a load's effect adds a trace entry only
(`SEff.apply`, `Mem.log`). By induction on the list. -/
theorem Kernel.loads_keep {V : Valuation} {vs : List (Except Fault Val)} :
    ∀ {es : List SEff}, (∀ e ∈ es, ∃ lbl pc p, e = .load lbl pc p) →
      ∀ {m m' : Mem}, es.foldlM (SEff.apply V vs) m = .ok m' →
        m'.blocks = m.blocks ∧ m'.next = m.next
  | [], _, m, m', h => by
    simp only [List.foldlM_nil, pure, Except.pure, Except.ok.injEq] at h
    subst h
    exact ⟨rfl, rfl⟩
  | e :: es, hl, m, m', h => by
    obtain ⟨lbl, pc, p, rfl⟩ := hl e List.mem_cons_self
    rw [List.foldlM_cons] at h
    obtain ⟨m₁, h₁, h⟩ := Except.bind_eq_ok.1 h
    obtain ⟨hb, hn⟩ := Kernel.loads_keep (fun e he => hl e (List.mem_cons_of_mem _ he)) h
    simp only [SEff.apply] at h₁
    split at h₁
    · obtain ⟨x, -, h₁⟩ := Except.bind_eq_ok.1 h₁
      obtain ⟨q, -, h₁⟩ := Except.bind_eq_ok.1 h₁
      cases h₁
      exact ⟨hb, hn⟩
    · cases h₁

/-- **A block of loads keeps the blocks across its edge**: for every flag `c`, valuation `V`,
label `l` and summary `S` whose effects are all loads, the memory at the entry of the block the
edge goes to (`Valuation.intoWith c`) has `V`'s blocks and next number, whether the block's
effects run (`Kernel.loads_keep`) or fault (`Valuation.after` keeps `V.mem`). -/
theorem Kernel.intoWith_keeps {c : Bool} {V : Valuation} {l : Nat} {S : Summary}
    (h : ∀ e ∈ S.effs, ∃ lbl pc p, e = .load lbl pc p) :
    (V.intoWith c l S).mem.blocks = V.mem.blocks ∧ (V.intoWith c l S).mem.next = V.mem.next := by
  rw [Valuation.intoWith_mem]
  show ((SEff.run V (vals V S.nodes) S.effs).toOption.getD V.mem).blocks = V.mem.blocks ∧
    ((SEff.run V (vals V S.nodes) S.effs).toOption.getD V.mem).next = V.mem.next
  cases hr : SEff.run V (vals V S.nodes) S.effs with
  | error _ => exact ⟨rfl, rfl⟩
  | ok m => exact Kernel.loads_keep h hr

/-- **The last block of a path is one of its blocks**: for every flag `c`, valuation `V` and path
`(l, ds, S) :: ps`, the summary of its last block (`Valuation.lastWith c`) is the summary of a
block of the path. -/
theorem Kernel.lastWith_summary {c : Bool} : ∀ {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)},
      ∃ b ∈ (l, ds, S) :: ps, (V.lastWith c l S ps).2.2 = b.2.2
  | _, l, ds, S, [] => ⟨(l, ds, S), List.mem_cons_self, rfl⟩
  | V, l, _, S, (l', ds', S') :: ps => by
    obtain ⟨b, hb, he⟩ := Kernel.lastWith_summary (c := c) (V := V.intoWith c l S) (l := l')
      (ds := ds') (S := S') (ps := ps)
    exact ⟨b, List.mem_cons_of_mem _ hb, he⟩

/-- **A path of loads keeps the blocks to its last block**: for every flag `c`, valuation `V` and
path `(l, ds, S) :: ps` whose blocks' effects are all loads, the entry memory of its last block
(`Valuation.lastWith c`) has `V`'s blocks and next number (`Kernel.intoWith_keeps` at each
edge). -/
theorem Kernel.lastWith_keeps {c : Bool} : ∀ {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ e ∈ b.2.2.effs, ∃ lbl pc p, e = .load lbl pc p) →
        (V.lastWith c l S ps).1.mem.blocks = V.mem.blocks ∧
          (V.lastWith c l S ps).1.mem.next = V.mem.next
  | _, _, _, _, [], _ => ⟨rfl, rfl⟩
  | V, l, ds, S, (l', ds', S') :: ps, h => by
    obtain ⟨h1, h2⟩ := Kernel.intoWith_keeps (c := c) (V := V) (l := l)
      (h (l, ds, S) List.mem_cons_self)
    obtain ⟨h3, h4⟩ := Kernel.lastWith_keeps (c := c) (V := V.intoWith c l S) (l := l')
      (ds := ds') (S := S') (ps := ps) (fun b hb => h b (List.mem_cons_of_mem _ hb))
    exact ⟨h3.trans h1, h4.trans h2⟩

/-- **Rounds of loads keep the blocks**: for every flag `c`, header `h`, conditions `ds`, summary
`S`, body `B` whose blocks' effects (the header's with them) are all loads, valuation `V` and
number `n`, the memory at the head after `n` rounds (`Valuation.roundWith c`'s `n`-th iterate),
and the entry memory of the last block of every prefix `qs` of the body in the round from there,
have `V`'s blocks and next number (`Kernel.lastWith_keeps`, `Kernel.intoWith_keeps` at the back
edge, by induction on `n`). -/
theorem Kernel.roundWith_keeps {c : Bool} {h : Nat} {ds : List Cond} {S : Summary}
    {B : List (Nat × List Cond × Summary)}
    (hl : ∀ b ∈ (h, ds, S) :: B, ∀ e ∈ b.2.2.effs, ∃ lbl pc p, e = .load lbl pc p)
    (V : Valuation) (n : Nat) :
      ((Valuation.roundWith c h S B)^[n] V).mem.blocks = V.mem.blocks ∧
        ((Valuation.roundWith c h S B)^[n] V).mem.next = V.mem.next ∧
        ∀ qs, qs <+: B →
          (((Valuation.roundWith c h S B)^[n] V).lastWith c h S qs).1.mem.blocks =
              V.mem.blocks ∧
            (((Valuation.roundWith c h S B)^[n] V).lastWith c h S qs).1.mem.next = V.mem.next := by
    have hq : ∀ (W : Valuation) qs, qs <+: B →
        (W.lastWith c h S qs).1.mem.blocks = W.mem.blocks ∧
          (W.lastWith c h S qs).1.mem.next = W.mem.next := by
      intro W qs hqs
      refine Kernel.lastWith_keeps (ds := ds) fun b hb => hl b ?_
      rcases List.mem_cons.1 hb with rfl | hb
      · exact List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hqs.subset hb)
    have hr : ∀ W : Valuation, (Valuation.roundWith c h S B W).mem.blocks = W.mem.blocks ∧
        (Valuation.roundWith c h S B W).mem.next = W.mem.next := by
      intro W
      obtain ⟨b, hb, he⟩ := Kernel.lastWith_summary (c := c) (V := W) (l := h) (ds := ds)
        (S := S) (ps := B)
      obtain ⟨h1, h2⟩ := Kernel.intoWith_keeps (c := c) (V := (W.lastWith c h S B).1)
        (l := (W.lastWith c h S B).2.1) (S := (W.lastWith c h S B).2.2)
        (by rw [he]; exact hl b hb)
      obtain ⟨h3, h4⟩ := hq W B (List.prefix_refl B)
      exact ⟨h1.trans h3, h2.trans h4⟩
    have hn : ∀ n, ((Valuation.roundWith c h S B)^[n] V).mem.blocks = V.mem.blocks ∧
        ((Valuation.roundWith c h S B)^[n] V).mem.next = V.mem.next := by
      intro n
      induction n with
      | zero => exact ⟨rfl, rfl⟩
      | succ n ih =>
        rw [Function.iterate_succ_apply']
        obtain ⟨h1, h2⟩ := hr ((Valuation.roundWith c h S B)^[n] V)
        exact ⟨h1.trans ih.1, h2.trans ih.2⟩
    refine ⟨(hn n).1, (hn n).2, fun qs hqs => ?_⟩
    obtain ⟨h1, h2⟩ := hq ((Valuation.roundWith c h S B)^[n] V) qs hqs
    exact ⟨h1.trans (hn n).1, h2.trans (hn n).2⟩

/-- **A round that `Kernel.roundBufs` reads only loads**: for every program, kernel, fuel, loop,
width, pins, loop `L` and buffers that `Kernel.roundBufs` reads as some `bs'`, each effect of each
block of the round `(L.h, L.dh, L.H) :: L.B` is a load (`Kernel.roundBufs_covers`,
`Kernel.roundAcc_some`). -/
theorem Kernel.roundBufs_loads {P : Program} {fn : Func} {fuel : Nat} {F : Kernel.FootLoop}
    {w : Nat} {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)} {L : LoopSeg}
    {bs bs' : List Kernel.FootBuf}
    (h : Kernel.roundBufs P fn fuel F w bases pins L bs = some bs') :
    ∀ b ∈ (L.h, L.dh, L.H) :: L.B, ∀ e ∈ b.2.2.effs, ∃ lbl pc p, e = .load lbl pc p := by
  intro b hb e he
  obtain ⟨ps₁, ps₂, hs⟩ := List.append_of_mem hb
  obtain ⟨a, ha, -⟩ := (Kernel.roundBufs_covers h).2 ps₁ b ps₂ hs e he
  obtain ⟨lbl, pc, p, _, _, _, _, _, _, he', _⟩ := Kernel.roundAcc_some ha
  exact ⟨lbl, pc, p, he'⟩

/-- **The round's step from its buffers, its memory half**: for every program `P`, kernel `fn`,
fuel, counted loop `F`, width `w`, pins, loop `L` and buffers `bs` that `Kernel.roundBufs` reads
as some `bs'`, every flag `c`, valuation `V` and number `n`: the round changes no block, so the
memory at the head after `n` rounds, and the entry memory of the last block of every prefix `qs`
of the body in the round from there, have `V`'s blocks and next number (so the shape of every
block, `Mem.SameShape`, the premise of `Kernel.accLoop_cell_ofRound` on the round's memory), and
each effect of each block of the round is a load whose buffer `Kernel.roundAcc` reads under the
guards the round takes before its block and a buffer of `bs'` covers
(`Kernel.roundBufs_covers`). For all programs. What a load reads at a round, its address in a
buffer of `bs'`, is joined with this in `Kernel.roundBufs_full`. -/
theorem Kernel.roundBufs_step {P : Program} {fn : Func} {fuel : Nat} {F : Kernel.FootLoop}
    {w : Nat} {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)} {L : LoopSeg}
    {bs bs' : List Kernel.FootBuf}
    (h : Kernel.roundBufs P fn fuel F w bases pins L bs = some bs') (c : Bool) (V : Valuation)
    (n : Nat) :
    ((Valuation.roundWith c L.h L.H L.B)^[n] V).mem.blocks = V.mem.blocks ∧
      ((Valuation.roundWith c L.h L.H L.B)^[n] V).mem.next = V.mem.next ∧
      (∀ qs, qs <+: L.B → ∀ S : Nat → Prop, V.mem.SameShape S
        (((Valuation.roundWith c L.h L.H L.B)^[n] V).lastWith c L.h L.H qs).1.mem) ∧
      ∀ ps₁ b ps₂, (L.h, L.dh, L.H) :: L.B = ps₁ ++ b :: ps₂ → ∀ ef ∈ b.2.2.effs, ∃ a,
        Kernel.roundAcc P fn fuel F w bases pins (Kernel.guardsTo [] [] b.1 ps₁)
          (b.2.2 :: (ps₁.map (·.2.2)).reverse) ef = some a ∧ ∃ e ∈ bs', a.Covers e := by
  obtain ⟨h1, h2, h3⟩ := Kernel.roundWith_keeps (c := c) (Kernel.roundBufs_loads h) V n
  refine ⟨h1, h2, fun qs hqs S' b _ => ?_, (Kernel.roundBufs_covers h).2⟩
  rw [(h3 qs hqs).1]

/-- **The exits `Kernel.roundBufs_dests` reads, at a round of one block**, for every flag `c`,
loop `L` whose round's body is the one block `b` (`hB`) and valuation `V'` at whose header the
exit goes to `b` (`hd`, as `Kernel.loopOf_counter_args` gives below the trip count): along the
path of the round's blocks to each of its blocks, the exit of the last block of each proper
prefix goes to the next block. The only such prefix is the header alone. -/
theorem Kernel.roundDests_one {c : Bool} {L : LoopSeg} {b : Nat × List Cond × Summary}
    (hB : L.B = [b]) {V' : Valuation} (hd : L.H.exit.dest V' (vals V' L.H.nodes) = some b.1) :
    ∀ ps₁ bk ps₂, (L.h, L.dh, L.H) :: L.B = ps₁ ++ bk :: ps₂ →
      ∀ l ds S qs, (l, ds, S) :: qs = ps₁ ++ [(bk.1, bk.2.1, { bk.2.2 with exit := .ret })] →
      ∀ qs' y, qs' ++ [y] <+: qs →
        (V'.lastWith c l S qs').2.2.exit.dest (V'.lastWith c l S qs').1
          (vals (V'.lastWith c l S qs').1 (V'.lastWith c l S qs').2.2.nodes) = some y.1 := by
  intro ps₁ bk ps₂ hs l ds S qs hq qs' y hy
  rw [hB] at hs
  cases ps₁ with
  | nil =>
    rw [List.nil_append] at hq
    obtain ⟨-, rfl⟩ := List.cons.inj hq
    exact absurd (List.prefix_nil.1 hy) (by simp)
  | cons a₀ ps₁ =>
    rw [List.cons_append] at hq hs
    obtain ⟨rfl, hLB⟩ := List.cons.inj hs
    cases ps₁ with
    | cons a₁ ps₁ => simp at hLB
    | nil =>
      obtain ⟨rfl, -⟩ := List.cons.inj (List.nil_append _ ▸ hLB).symm
      rw [List.nil_append] at hq
      obtain ⟨h0, rfl⟩ := List.cons.inj hq
      simp only [Prod.mk.injEq] at h0
      obtain ⟨rfl, rfl, rfl⟩ := h0
      cases qs' with
      | nil =>
        obtain ⟨t, ht⟩ := hy
        simp only [List.nil_append, List.cons_append, List.cons.injEq] at ht
        obtain ⟨rfl, -⟩ := ht
        exact hd
      | cons z qs' =>
        obtain ⟨t, ht⟩ := hy
        simp at ht

/-- **What `Kernel.roundBufs_full` concludes at the head `V'`**, for every program `P`, kernel
`fn`, flag `c`, chain `C`, loop `F` with segment `L`, valuations `V` (the path in's start) and
`V'`, width `w`, arguments `args`, pins `pins`, fuel `fuelA`, bases `bases`, buffers `bs'` and
memory `m`: `V'`'s memory has the blocks and next number of the memory at the loop's first head,
the entry memory of the last block of every prefix of the round's body from `V'` has that
memory's shape at every block, and for every block `bk` of the round (the header included) and
the path of the round's blocks to `bk` (its exit made `ret`) on which the flag agrees with the
flag off, each effect of `bk` is a non-volatile load at its statement whose buffer `a`
(`Kernel.accLoop`) a buffer of `bs'` covers and whose address is a cell of `a`'s block
(`Kernel.CellsOn`). -/
def Kernel.RoundBufsOut (P : Program) (fn : Func) (c : Bool) (C : LoopChain) (F : Kernel.FootLoop)
    (L : LoopSeg) (V V' : Valuation) (w : Nat) (args : List Val)
    (pins : List (Nat × Kernel.IdxBnd)) (fuelA : Nat) (bases : List (Nat × Nat))
    (bs' : List Kernel.FootBuf) (m : Mem) : Prop :=
    V'.mem.blocks = (Valuation.roundWith c C.l C.S C.E V).mem.blocks ∧
      V'.mem.next = (Valuation.roundWith c C.l C.S C.E V).mem.next ∧
      (∀ qs, qs <+: L.B → ∀ R : Nat → Prop,
        (Valuation.roundWith c C.l C.S C.E V).mem.SameShape R (V'.lastWith c L.h L.H qs).1.mem) ∧
      ∀ ps₁ bk ps₂, (L.h, L.dh, L.H) :: L.B = ps₁ ++ bk :: ps₂ →
      ∀ l ds S qs, (l, ds, S) :: qs = ps₁ ++ [(bk.1, bk.2.1, { bk.2.2 with exit := .ret })] →
      Kernel.FlagAgrees c V' l S qs → ∀ ef ∈ bk.2.2.effs, ∃ lbl pc p res t sp pv al md a,
        ef = .load lbl pc p ∧
        fn.stmtAt lbl pc = some ⟨res, .load false t (.mk (.ptr sp) pv) al, md⟩ ∧
        Kernel.accLoop P fn fuelA F w bases pins (Kernel.guardsTo [] [] bk.1 ps₁)
          (bk.2.2 :: (ps₁.map (·.2.2)).reverse) (md.any (·.1 == "invariant.load")) t sp al p =
            some a ∧ (∃ e ∈ bs', a.Covers e) ∧
        Kernel.CellsOn P fn c args m a fuelA (bk.2.2 :: (ps₁.map (·.2.2)).reverse) p V' l ds S
          qs

/-- **`Kernel.roundBufs_full` from the round's exits alone**: the same conclusions for every
program, kernel, flag, chain, loop and premises of `Kernel.roundBufs_full`, with its premise
`hRn` (the walk of round `n`) replaced by what its proof reads of it (`hD`): along the path of the
round's blocks to each block `bk` (its exit made `ret`), the exit of the last block of each proper
prefix goes to the next block. The round's guards are not read, so at a round whose body is one
block the header's exit alone gives `hD` (`Kernel.roundDests_one`). -/
theorem Kernel.roundBufs_dests {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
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
    {fuelA : Nat} {bases : List (Nat × Nat)} {bs bs' : List Kernel.FootBuf}
    (hbs : Kernel.roundBufs P fn fuelA F w bases pins L bs = some bs') {Fo : Kernel.Foot} {m : Mem}
    (hFo : Fo.Pre fn P.layout args m) (hcvF : ∀ x ∈ bs', ∃ e ∈ Fo.bufs, x.Covers e)
    {V' : Valuation}
    (hV : V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V))
    (hD : ∀ ps₁ bk ps₂, (L.h, L.dh, L.H) :: L.B = ps₁ ++ bk :: ps₂ →
      ∀ l ds S qs, (l, ds, S) :: qs = ps₁ ++ [(bk.1, bk.2.1, { bk.2.2 with exit := .ret })] →
      ∀ qs' y, qs' ++ [y] <+: qs →
        (V'.lastWith c l S qs').2.2.exit.dest (V'.lastWith c l S qs').1
          (vals (V'.lastWith c l S qs').1 (V'.lastWith c l S qs').2.2.nodes) = some y.1)
    (hn : n < F.trip.eval args) :
    Kernel.RoundBufsOut P fn c C F L V V' w args pins fuelA bases bs' m := by
  unfold Kernel.RoundBufsOut
  obtain ⟨h1, h2, h3, h4⟩ := Kernel.roundBufs_step hbs c (Valuation.roundWith c C.l C.S C.E V) n
  rw [← hV] at h1 h2 h3
  refine ⟨h1, h2, h3, ?_⟩
  intro ps₁ bk ps₂ hs l ds S qs hq hfaR ef hef
  obtain ⟨a, ha, e, he, hce⟩ := h4 ps₁ bk ps₂ hs ef hef
  obtain ⟨lbl, pc, p, res, t, sp, pv, al, md, rfl, hst, hacc⟩ := Kernel.roundAcc_some ha
  obtain ⟨e', he', hce'⟩ := hcvF e he
  exact ⟨lbl, pc, p, res, t, sp, pv, al, md, a, rfl, hst, hacc, ⟨e, he, hce⟩,
    Kernel.accLoop_cell_at hl hL hP hF hB hE hA hin hpin n hR hC hg hpe hw hfa hk hkE hkR hs hacc
      hV hq (hD ps₁ bk ps₂ hs l ds S qs hq) hfaR hn hFo he' (hce.trans hce')⟩

/-- **The step of a round that only loads, both halves** (for all programs): for every program
`P`, kernel `fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` (`hl`) with `L` the
chain's one loop (`hL`), under `Kernel.loop_pins`' premises, an entry and a round that keep the
registers naming parameters (`hkE`, `hkR`), buffers `bs'` that `Kernel.roundBufs` reads of the
round at the pins `pins` (`hbs`), a footprint `Fo` whose premises hold at `args` and `m` (`hFo`)
with a buffer covering each of `bs'` (`hcvF`), the head `V'` after `n` rounds (`hV`) below the
trip count (`hn`) and round `n`'s premises there (`hRn`, the form `hR` gives below `n`):
* the memory half (`Kernel.roundBufs_step`): `V'`'s memory has the blocks and next number of the
  memory at the loop's first head, and the entry memory of the last block of every prefix of the
  round's body from `V'` has the shape of that memory at every block;
* the address half: for every block `bk` of the round (`hs`, the header included) and the path
  `(l, ds, S) :: qs` of the round's blocks to `bk`, `bk`'s exit made `ret`, on which the flag
  agrees with the flag off (`Kernel.FlagAgrees`), each effect of `bk` is a non-volatile load at
  its statement whose buffer `a` (`Kernel.accLoop` under the guards the round takes to `bk`) a
  buffer of `bs'` covers, `a`'s parameter names a block `k`, the load's pointer is a one-index
  `getelementptr` at the round's context to `bk` (its exit made `ret`), and at the last block of
  every prefix of the path whose context is the node's, at the flag `c`, each value of its index
  is a 64-bit word whose offset is below `a`'s extent at `args`, and the node's value is the
  pointer into block `k` at that offset when its base is the block's pointer and `m` has the
  shape of block `k` in that block's entry memory (`Kernel.accLoop_cell_at`).
`Kernel.roundBufs_dests` with its premise `hD` from `hRn`'s walk (`Sym.WalkWith.dests_at`). -/
theorem Kernel.roundBufs_full {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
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
    {fuelA : Nat} {bases : List (Nat × Nat)} {bs bs' : List Kernel.FootBuf}
    (hbs : Kernel.roundBufs P fn fuelA F w bases pins L bs = some bs') {Fo : Kernel.Foot} {m : Mem}
    (hFo : Fo.Pre fn P.layout args m) (hcvF : ∀ x ∈ bs', ∃ e ∈ Fo.bufs, x.Covers e)
    {V' : Valuation}
    (hV : V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V))
    (hRn : RoundWith c L.h L.p L.dh L.H L.B V') (hn : n < F.trip.eval args) :
    V'.mem.blocks = (Valuation.roundWith c C.l C.S C.E V).mem.blocks ∧
      V'.mem.next = (Valuation.roundWith c C.l C.S C.E V).mem.next ∧
      (∀ qs, qs <+: L.B → ∀ R : Nat → Prop,
        (Valuation.roundWith c C.l C.S C.E V).mem.SameShape R (V'.lastWith c L.h L.H qs).1.mem) ∧
      ∀ ps₁ bk ps₂, (L.h, L.dh, L.H) :: L.B = ps₁ ++ bk :: ps₂ →
      ∀ l ds S qs, (l, ds, S) :: qs = ps₁ ++ [(bk.1, bk.2.1, { bk.2.2 with exit := .ret })] →
      Kernel.FlagAgrees c V' l S qs → ∀ ef ∈ bk.2.2.effs, ∃ lbl pc p res t sp pv al md a,
        ef = .load lbl pc p ∧
        fn.stmtAt lbl pc = some ⟨res, .load false t (.mk (.ptr sp) pv) al, md⟩ ∧
        Kernel.accLoop P fn fuelA F w bases pins (Kernel.guardsTo [] [] bk.1 ps₁)
          (bk.2.2 :: (ps₁.map (·.2.2)).reverse) (md.any (·.1 == "invariant.load")) t sp al p =
            some a ∧ (∃ e ∈ bs', a.Covers e) ∧
        Kernel.CellsOn P fn c args m a fuelA (bk.2.2 :: (ps₁.map (·.2.2)).reverse) p V' l ds S
          qs := by
  have hD : ∀ ps₁ bk ps₂, (L.h, L.dh, L.H) :: L.B = ps₁ ++ bk :: ps₂ →
        ∀ l ds S qs, (l, ds, S) :: qs = ps₁ ++ [(bk.1, bk.2.1, { bk.2.2 with exit := .ret })] →
        ∀ qs' y, qs' ++ [y] <+: qs →
          (V'.lastWith c l S qs').2.2.exit.dest (V'.lastWith c l S qs').1
            (vals (V'.lastWith c l S qs').1 (V'.lastWith c l S qs').2.2.nodes) = some y.1 := by
    intro ps₁ bk ps₂ hs l ds S qs hq
    cases ps₁ with
    | nil =>
      rw [List.nil_append] at hq
      obtain ⟨-, rfl⟩ := List.cons.inj hq
      intro qs' y hy
      exact absurd (List.prefix_nil.1 hy) (by simp)
    | cons a₀ ps₁ =>
      rw [List.cons_append] at hq hs
      obtain ⟨rfl, rfl⟩ := List.cons.inj hq
      obtain ⟨h0, hLB⟩ := List.cons.inj hs
      simp only [Prod.mk.injEq] at h0
      obtain ⟨rfl, rfl, rfl⟩ := h0
      exact WalkWith.dests_at (Cs := ps₂) (b := bk) (by rw [← hLB]; exact hRn.1)
  exact Kernel.roundBufs_dests hl hL hP hF hB hE hA hin hpin n hR hC hg hpe hw hfa hk hkE hkR hbs
    hFo hcvF hV hD hn

/-- **The exits `Kernel.roundBufs_dests` reads, at a round of one block, from the rounds before
it**: for every program `P`, kernel `fn`, flag `c`, result `(C, F)` of `Kernel.loopOf P fn c`
(`hl`) with `L` the chain's one loop (`hL`) whose round's body is one block `b` (`hB1`), under
`Kernel.loopOf_counter_args`' premises, at every count `n` below the trip count (`hn`):
`Kernel.roundBufs_dests`' premise `hD` at the head after `n` rounds. The header's exit there goes
to `b` (`Kernel.loopOf_counter_args`, from the rounds before `n`), which is all `hD` asks
(`Kernel.roundDests_one`). So the cells of round `n`'s loads, which its guard's `Cond.mem` asks
for, do not presuppose that guard. -/
theorem Kernel.roundDests_loop {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hF : V.fn = fn) {w : Nat}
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
    {b : Nat × List Cond × Summary} (hB1 : L.B = [b]) (hn : n < F.trip.eval args) :
    let V' := (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V)
    ∀ ps₁ bk ps₂, (L.h, L.dh, L.H) :: L.B = ps₁ ++ bk :: ps₂ →
      ∀ l ds S qs, (l, ds, S) :: qs = ps₁ ++ [(bk.1, bk.2.1, { bk.2.2 with exit := .ret })] →
      ∀ qs' y, qs' ++ [y] <+: qs →
        (V'.lastWith c l S qs').2.2.exit.dest (V'.lastWith c l S qs').1
          (vals (V'.lastWith c l S qs').1 (V'.lastWith c l S qs').2.2.nodes) = some y.1 := by
  have hd := ((Kernel.loopOf_counter_args hl hL hF hB hE hA hin hpin n hR).2.2.2).2 hn
  have he : ((L.B.head?.map (·.1)).getD L.h) = b.1 := by rw [hB1]; rfl
  rw [he] at hd
  exact Kernel.roundDests_one hB1 hd

end MojoProof.Sym
