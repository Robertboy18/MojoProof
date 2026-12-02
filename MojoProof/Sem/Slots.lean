import MojoProof.Sem.Writes
import MojoProof.Sem.SkelStep
import MojoProof.Sem.Bad
import MojoProof.Sym.LaneFrame
import MojoProof.Sym.Info

/-!
# The blocks of a run: the start's and the `alloca` slots

What a run adds to the memory, for every program. `Mem.Changes` (MojoProof/Sem/Writes.lean) says
at which numbers a step may add a block (its `new` field: numbers of `N`); this file says which
blocks those are. `Block.Slot l a w k st x`: `x` is the block the `alloca` statement `st` of
thread `w` at step `k` makes in layout `l` with address choices `a` (`exec`'s `alloca`,
MojoProof/Sem/Thread.lean): the thread's, in the alloca address space, at the alignment of `st`,
at the own address `place` makes of `a (Nat.pair k 0)` and the generic address `place` makes of
`a (Nat.pair k 1)`, of the count times the type's size when the count is a constant.

* `exec_slot`, for every context, scope, step count `k`, frame and statement `st`: a statement
  that continues adds a block only at the number `fresh c.who.thread k`, and that block is the
  `Block.Slot` of `st` at thread `c.who.thread` and step `k`, with the context's choices `c.addr`.
* `step_slot` (steps of thread `t`, at its step count `t.k` and the statement it is at,
  `Thread.stmt?`) and `Grid.advance_slot` (the step of thread `n` of a grid, in context `c n`):
  the same.
* `Grid.reach_slots`, for every launch, contexts and grids `g`, `g'` that `g` reaches
  (`Grid.Step`): every block of `g'` is a block of `g` at its number with its space, size,
  addresses (`Block.shape`) and owner, or, at a number with no block of `g`, the `Block.Slot` of
  the statement some thread `n < g.threads.size` runs at some step `k` in a grid `g` reaches,
  numbered `g.mem.fresh (c n).who.thread k`.
* `Grid.start_reach_slots`, for every program, kernel, launch, arguments, memory, address choice
  `ch` and oracle, from the start's grid (`Grid.start`, the runs `Kernel.Obs` observes): thread
  `n`'s context is thread `n`'s with the choices `ch (Nat.pair 1 (Nat.pair n j))`
  (`Grid.start_ctx`, `Sym.Grid.start_addr`), so a new block is numbered `next + Nat.pair n k`
  (`Mem.fresh`), for some thread `n` below the launch's number of threads and step `k`.
* `Grid.start_reach_first`, for the same and a kernel whose definition `f` makes its blocks only in
  its first block `e`'s first `p` statements (`Func.allocasFirst`, decided: no branch back to `e`,
  no call of a function with blocks, no `alloca` elsewhere): the step `k` is below `p` and the
  statement is statement `k` of `e`. Every thread keeps its position in `e` equal to its step
  count there (`Thread.First`, `Grid.reach_first`). When the alloca address space is 0, the
  slot's own address, which is its generic one for `Block.gen`, is
  `place (l.ptr 0).1 al size true (ch (Nat.pair 1 (Nat.pair n (Nat.pair k 0)))) * al %
  2 ^ (l.ptr 0).1` at the statement's alignment `al`.
* `Grid.start_reach_keys`, for the same and a first block whose `alloca`s have constant counts
  (`Stmt.sized`): every block of every grid the start's grid reaches has its number, space, size,
  addresses and owner in `Mem.runKeys`, a list of the start memory's blocks below `next` and, for
  each thread `n` and position `k < p`, the fields `Block.slotKey` computes for statement `k` of
  `e` (`Block.Slot.key`), numbered `next + Nat.pair n k`. A test that evaluates the list so tests
  every block of every such run (MojoProofTest/GemvDet.lean's `apartSep` at one launch of
  gemv_kernel).

This refines `Mem.Changes.new` (which numbers a step adds) and `Grid.reach_keeps` (the blocks a
run keeps) with which blocks a run adds. What is not said: that the start's memory has no block
from its `next` on (that is `Sym.Grid.start_free`'s, from the caller's memory and the globals),
nor anything about a run of a kernel that branches back to its first block or calls a function
with blocks beyond `Grid.start_reach_slots`.
-/

namespace MojoProof.Sem

open LLVM

/-- The count `exec` gives an `alloca` of count `cnt` when `cnt` is absent (1) or an integer
constant `i` at width `w` (`i` modulo `2 ^ w`), and `none` for every other count (a register's or
another constant's, whose value this does not compute). -/
def allocaCount : Option TValue → Option Nat
  | none => some 1
  | some (.mk (.int w) (.int i)) => some (BitVec.ofInt w i).toNat
  | some _ => none

/-- **An integer constant count evaluates to `allocaCount`'s**, for every scope, type and value:
if `evalV` gives the bits `x` and `allocaCount` gives `n`, then `x.toNat = n`. -/
theorem evalV_count {s : Scope} {ct : Ty} {cv : Value} {w : Nat} {x : BitVec w}
    (h : evalV s ct cv = .ok (.bits w x)) {n : Nat} (hn : allocaCount (some (.mk ct cv)) = some n) :
    x.toNat = n := by
  unfold allocaCount at hn
  split at hn
  · cases ‹some _ = none›
  · rename_i w' i e
    cases e
    simp only [Option.some.injEq] at hn
    simp only [evalV, pure, Except.pure, Except.ok.injEq] at h
    cases h
    exact hn
  · cases hn

/-- Block `x` is the block that the `alloca` statement `st` of thread `w` at step `k` makes in
layout `l` with address choices `a` (`exec`'s `alloca`, `Ctx.addr`): owned by thread `w`, in the
alloca address space, `st` is `alloca ty cnt al`, and at the alignment `l.alignOf al ty` the
block is at the own address `place` makes of `a (Nat.pair k 0)` (nonzero when the alloca space is
0) and the generic address `place` makes of `a (Nat.pair k 1)` (nonzero), each times the
alignment and wrapped to its pointer width, for `x`'s size, which is the count times `ty`'s size
when the count is absent or an integer constant (`allocaCount`). -/
def Block.Slot (l : Layout) (a : Nat → Nat) (w k : Nat) (st : Stmt) (x : Block) : Prop :=
  x.owner = .thread w ∧ x.space = l.allocaSpace ∧ ∃ ty cnt al, st.inst = .alloca ty cnt al ∧
    x.addr = place (l.ptr l.allocaSpace).1 (l.alignOf al ty) x.size (l.allocaSpace == 0)
      (a (Nat.pair k 0)) * l.alignOf al ty % 2 ^ (l.ptr l.allocaSpace).1 ∧
    x.gaddr = place (l.ptr 0).1 (l.alignOf al ty) x.size true (a (Nat.pair k 1)) *
      l.alignOf al ty % 2 ^ (l.ptr 0).1 ∧
    ∀ n, allocaCount cnt = some n → x.size = n * l.size ty

/-- A block with the space, size, addresses (`Block.shape`) and owner of a slot is a slot of the
same thread, step and statement, for every layout, choices, thread, step, statement and blocks. -/
theorem Block.Slot.of_shape {l : Layout} {a : Nat → Nat} {w k : Nat} {st : Stmt} {x y : Block}
    (h : y.Slot l a w k st) (hs : x.shape = y.shape) (ho : x.owner = y.owner) :
    x.Slot l a w k st := by
  simp only [Block.shape, Prod.mk.injEq] at hs
  obtain ⟨h1, h2, h3, h4⟩ := hs
  obtain ⟨hw, hsp, ty, cnt, al, hst, ha, hg, hz⟩ := h
  exact ⟨ho.trans hw, h1.trans hsp, ty, cnt, al, hst, by rw [h3, h2]; exact ha,
    by rw [h4, h2]; exact hg, fun n hn => h2.trans (hz n hn)⟩

/-- Statement `st` is no `alloca`, or an `alloca` whose count is absent or an integer constant
(`allocaCount`): its block's size is known before the run. -/
def _root_.MojoProof.LLVM.Stmt.sized (st : Stmt) : Bool :=
  match st.inst with
  | .alloca _ cnt _ => (allocaCount cnt).isSome
  | _ => true

/-- The space, size, addresses (`Block.shape`) and owner of the block the `alloca` statement `st`
of thread `w` at step `k` makes in layout `l` with address choices `a`, when its count is absent
or an integer constant (`allocaCount`): the fields `Block.Slot` gives it, at the count times the
type's size; `none` for every other statement. -/
def Block.slotKey (l : Layout) (a : Nat → Nat) (w k : Nat) (st : Stmt) :
    Option ((Nat × Nat × Nat × Nat) × Owner) :=
  match st.inst with
  | .alloca ty cnt al => (allocaCount cnt).map fun n =>
    ((l.allocaSpace, n * l.size ty,
      place (l.ptr l.allocaSpace).1 (l.alignOf al ty) (n * l.size ty) (l.allocaSpace == 0)
        (a (Nat.pair k 0)) * l.alignOf al ty % 2 ^ (l.ptr l.allocaSpace).1,
      place (l.ptr 0).1 (l.alignOf al ty) (n * l.size ty) true (a (Nat.pair k 1)) *
        l.alignOf al ty % 2 ^ (l.ptr 0).1), .thread w)
  | _ => none

/-- **A slot's fields are `Block.slotKey`'s**, for every layout, choices, thread, step, statement
`st` with `Stmt.sized` and slot `x` of `st`: its space, size, addresses and owner are
`Block.slotKey`'s. -/
theorem Block.Slot.key {l : Layout} {a : Nat → Nat} {w k : Nat} {st : Stmt} {x : Block}
    (h : x.Slot l a w k st) (hz : st.sized = true) :
    Block.slotKey l a w k st = some (x.shape, x.owner) := by
  obtain ⟨hw, hsp, ty, cnt, al, hi, ha, hg, hs⟩ := h
  simp only [Stmt.sized, hi] at hz
  obtain ⟨n, hn⟩ := Option.isSome_iff_exists.1 hz
  simp only [Block.slotKey, hi, hn, Option.map_some, Block.shape]
  rw [ha, hg, hsp, hs n hn, hw]

/-- The statement thread `t` is at: the one at its innermost frame's position in the frame's
block (the statement `step` runs), or `none` at a terminator or with no frame. -/
def Thread.stmt? (t : Thread) : Option Stmt :=
  match t.frames with
  | f :: _ => (f.fn.blocks.find? (·.label == f.label)).bind fun b => b.stmts[f.pc]?
  | [] => none

/-- **The block a statement adds**: for every context `c`, scope `s`, step count `k`, frame and
statement `st` that continues with memory `m'`, a block `x` of `m'` at a number `b` with no block
of `s.mem` is at `b = s.mem.fresh c.who.thread k` and is the slot `st` makes at step `k` of
thread `c.who.thread` (`Block.Slot`, at the program's layout and the context's choices
`c.addr`): only an `alloca` adds a block. The other memory operations add none
(`Mem.Changes.new` at no number). -/
theorem exec_slot {c : Ctx} {s : Scope} {k : Nat} {f f' : Frame} {st : Stmt} {m' : Mem}
    (h : exec c s k f st = .ok (.next f' m')) {b : Nat} {x : Block} (hb : s.mem.blocks b = none)
    (hx : m'.blocks b = some x) :
    b = s.mem.fresh c.who.thread k ∧ x.Slot c.prog.layout c.addr c.who.thread k st := by
  have no : ∀ {m₁ : Mem}, s.mem.Changes (fun _ => True) (fun _ => False) m₁ →
      m₁.blocks b = some x → False := fun hc h₁ => hc.new b hb (by simp [h₁])
  unfold exec at h
  repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
  all_goals cases h
  all_goals first
    | with_reducible exact (no (Mem.Changes.refl _) hx).elim
    | with_reducible exact (no (Mem.log_changes _ _) hx).elim
    | with_reducible exact (no (Mem.store_changes ‹_›) hx).elim
    | with_reducible exact (no ((Mem.log_changes _ _).trans (Mem.store_changes ‹_›)) hx).elim
    | with_reducible exact (no (intrinsic_changes (fun _ _ _ _ => trivial) ‹_›) hx).elim
    | (simp only [Mem.alloc, Mem.set] at hx
       split at hx
       · rename_i e
         cases hx
         refine ⟨e, rfl, rfl, _, _, _, ‹_›, rfl, rfl, fun n hn => ?_⟩
         first
           | cases ‹throw _ = Except.ok _›
           | (simp only [allocaCount, Option.some.injEq] at hn
              rw [← hn])
           | rw [evalV_count ‹_› hn]
       · rw [hb] at hx
         cases hx)

/-- Thread `t` with innermost frame `f` above `rest` whose block (the first of its function with
its label) is `b` and whose position is a statement of `b` is at that statement (`Thread.stmt?`),
for every thread, frames and block. -/
theorem Thread.stmt?_eq {t : Thread} {f : Frame} {rest : List Frame} {b : LLVM.Block}
    (hf : t.frames = f :: rest) (hb : f.fn.blocks.find? (·.label == f.label) = some b)
    (hp : f.pc < b.stmts.size) : t.stmt? = some b.stmts[f.pc] := by
  simp only [Thread.stmt?, hf, hb, Option.bind_some, Array.getElem?_eq_getElem hp]

/-- **The block a step adds**: for every context `c`, thread `t` and memory `m`, a step that
continues or returns adds a block only at the number `m.fresh c.who.thread t.k`, the slot that
the statement `t` is at (`Thread.stmt?`) makes at step `t.k` of thread `c.who.thread`
(`Block.Slot`, `exec_slot`); a branch, a call and a return add none. -/
theorem step_slot {c : Ctx} {t : Thread} {m : Mem} {r : Step} (h : step c t m = .ok r) {b : Nat}
    {x : Block} (hb : m.blocks b = none) :
    match r with
    | .next _ m' | .done m' => m'.blocks b = some x →
      b = m.fresh c.who.thread t.k ∧ ∃ st, t.stmt? = some st ∧
        x.Slot c.prog.layout c.addr c.who.thread t.k st
    | .wait .. => True := by
  unfold step at h
  repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
  all_goals cases h
  all_goals first
    | trivial
    | exact fun hx => ⟨(exec_slot ‹_› hb hx).1, _, Thread.stmt?_eq ‹_› ‹_› ‹_›,
        (exec_slot ‹_› hb hx).2⟩
    | (intro hx
       rw [hb] at hx
       cases hx)
    | exact fun hx => ((Mem.foldl_setLive_changes (L := fun _ => True) (N := fun _ => False) m _
        fun _ _ => trivial).new b hb (Option.isSome_iff_exists.2 ⟨x, hx⟩)).elim

/-- **The block the grid's step adds**: for every contexts `c`, grid `g` whose thread `n` runs
`t`, and step of thread `n` to `g'`, a block `x` of `g'` at a number `b` with no block of `g` is
at `b = g.mem.fresh (c n).who.thread t.k`, the slot that the statement `t` is at makes at step
`t.k` of thread `(c n).who.thread` (`Block.Slot`, at `(c n)`'s layout and choices;
`step_slot`). -/
theorem Grid.advance_slot {c : Nat → Ctx} {g g' : Grid} {n : Nat} {t : Thread}
    (ht : g.threads[n]? = some (.run t)) (h : g.advance c n = .ok (some g')) {b : Nat}
    {x : Block} (hb : g.mem.blocks b = none) (hx : g'.mem.blocks b = some x) :
    b = g.mem.fresh (c n).who.thread t.k ∧ ∃ st, t.stmt? = some st ∧
      x.Slot (c n).prog.layout (c n).addr (c n).who.thread t.k st := by
  unfold Grid.advance at h
  rw [ht] at h
  simp only [bind, Except.bind] at h
  split at h
  · cases h
  · rename_i r hr
    have hs := step_slot (x := x) hr hb
    cases r <;> simp only [pure, Except.pure, Except.ok.injEq, Option.some.injEq] at h <;>
      subst h
    · exact hs hx
    · rw [hb] at hx
      cases hx
    · exact hs hx

/-- **The blocks of a run**, for every launch `L`, contexts `c` and grids `g`, `g'` that `g`
reaches (`Grid.Step`): every block `x` of `g'`'s memory at a number `b` is a block `x₀` of `g`'s
memory at `b` with the space, size, addresses (`Block.shape`) and owner of `x`, or `g`'s memory
has no block at `b` and `x` is the block an `alloca` of some thread `n < g.threads.size` made:
in some grid `g₁` that `g` reaches, thread `n` runs `t` at a statement `st` (`Thread.stmt?`),
`b = g.mem.fresh (c n).who.thread t.k`, and `x` is the slot `st` makes at step `t.k` of thread
`(c n).who.thread` (`Block.Slot`, at `(c n)`'s layout and choices). A step keeps every block's
shape (`Mem.Keeps`) and owner (`Mem.Changes`) and adds only slots (`Grid.advance_slot`), at
numbers whose offset from `next` does not change (`Grid.reach_keeps`); a fire changes no block
(`Grid.fire_blocks`). -/
theorem Grid.reach_slots {L : Launch} {c : Nat → Ctx} {g g' : Grid}
    (hr : Relation.ReflTransGen (Grid.Step L c) g g') {b : Nat} {x : Block}
    (hx : g'.mem.blocks b = some x) :
    (∃ x₀, g.mem.blocks b = some x₀ ∧ x.shape = x₀.shape ∧ x.owner = x₀.owner) ∨
      g.mem.blocks b = none ∧ ∃ n g₁ t st, n < g.threads.size ∧
        Relation.ReflTransGen (Grid.Step L c) g g₁ ∧ g₁.threads[n]? = some (.run t) ∧
        t.stmt? = some st ∧ b = g.mem.fresh (c n).who.thread t.k ∧
        x.Slot (c n).prog.layout (c n).addr (c n).who.thread t.k st := by
  induction hr generalizing x with
  | refl => exact .inl ⟨x, hx, rfl, rfl⟩
  | @tail g₁ g₂ hr hs ih =>
    obtain ⟨n, hn | hn⟩ := hs
    · obtain ⟨t, ht, -⟩ := Grid.advance_pending hn
      have hk := Grid.reach_keeps hr
      cases hy : g₁.mem.blocks b with
      | none =>
        obtain ⟨e, st, hst, hS⟩ := Grid.advance_slot ht hn hy hx
        have hb0 : g.mem.blocks b = none := by
          cases h0 : g.mem.blocks b with
          | none => rfl
          | some x₀ =>
            have := hk.blocks b x₀ h0
            rw [hy] at this
            cases this
        have hsz : n < g.threads.size := by
          rw [← Grid.reach_size hr]
          by_contra hc
          rw [Array.getElem?_eq_none (Nat.le_of_not_lt hc)] at ht
          cases ht
        refine .inr ⟨hb0, n, g₁, t, st, hsz, hr, ht, hst, ?_, hS⟩
        rw [e, Mem.fresh, Mem.fresh, hk.next]
      | some y =>
        have hc := Grid.advance_changes (L := fun _ => True) (N := fun _ => True) ht
          (fun _ _ _ _ => trivial) (fun _ _ _ _ => trivial) trivial hn
        obtain ⟨_, -, hold⟩ := hc.old
        obtain ⟨x', hx', -, how, -⟩ := hold b y hy
        rw [hx] at hx'
        cases hx'
        have hsh := hc.keeps.blocks b y hy
        rw [hx, Option.map_some, Option.some.injEq] at hsh
        rcases ih hy with ⟨x₀, h0, hs0, ho0⟩ | ⟨h0, n', g₀, t', st, hn', hr', ht', hst, e, hS⟩
        · exact .inl ⟨x₀, h0, hsh.trans hs0, how.trans ho0⟩
        · exact .inr ⟨h0, n', g₀, t', st, hn', hr', ht', hst, e, hS.of_shape hsh how⟩
    · rw [(Grid.fire_blocks hn).1] at hx
      exact ih hx

/-- **The blocks of a run from the start**, for every program `prog`, kernel, launch `L`,
arguments, memory, address choice `ch` and oracle whose start (`Grid.start`) gives `(g, c)`, and
every grid `g'` that `g` reaches (`Grid.Step`; the runs of `Kernel.Obs`): every block `x` of
`g'`'s memory at a number `b` is a block `x₀` of the start's memory at `b` with the space, size,
addresses (`Block.shape`) and owner of `x`, or the start's memory has no block at `b` and, for
some thread `n < volume L.grid * volume L.block` that runs `t` at a statement `st` in a grid
`g₁` that `g` reaches, `b` is `next + Nat.pair n t.k` (`Mem.fresh`) and `x` is the slot `st`
makes at step `t.k` of thread `n` (`Block.Slot`): thread `n`'s, in `prog`'s alloca address space,
at the alignment `al` of `st`'s `alloca`, at the own address `place` makes of
`ch (Nat.pair 1 (Nat.pair n (Nat.pair t.k 0)))` and the generic address
`place (prog.layout.ptr 0).1 al x.size true (ch (Nat.pair 1 (Nat.pair n (Nat.pair t.k 1)))) * al %
2 ^ (prog.layout.ptr 0).1`. `Grid.reach_slots` at the start's contexts: thread `n`'s is the
program's, thread `n`'s (`Grid.start_ctx`), with the choices `ch (Nat.pair 1 (Nat.pair n j))`
(`Sym.Grid.start_addr`), and the start's grid has `volume L.grid * volume L.block` threads
(`Grid.start_size`). -/
theorem Grid.start_reach_slots {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g g' : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch oracle = .ok (g, c))
    (hr : Relation.ReflTransGen (Grid.Step L c) g g') {b : Nat} {x : Block}
    (hx : g'.mem.blocks b = some x) :
    (∃ x₀, g.mem.blocks b = some x₀ ∧ x.shape = x₀.shape ∧ x.owner = x₀.owner) ∨
      g.mem.blocks b = none ∧ ∃ n g₁ t st, n < volume L.grid * volume L.block ∧
        Relation.ReflTransGen (Grid.Step L c) g g₁ ∧ g₁.threads[n]? = some (.run t) ∧
        t.stmt? = some st ∧ b = g.mem.fresh n t.k ∧
        x.Slot prog.layout (fun j => ch (Nat.pair 1 (Nat.pair n j))) n t.k st := by
  rcases Grid.reach_slots hr hx with h0 | ⟨h0, n, g₁, t, st, hn, hr', ht, hst, e, hS⟩
  · exact .inl h0
  · obtain ⟨hp, hw, -⟩ := Grid.start_ctx h n
    have hw' : (c n).who.thread = n := by rw [hw]
    rw [hp, hw', Sym.Grid.start_addr h n] at hS
    rw [hw'] at e
    exact .inr ⟨h0, n, g₁, t, st, Grid.start_size h ▸ hn, hr', ht, hst, e, hS⟩

/-! ## Functions whose `alloca`s come first -/

/-- Statement `st` is an `alloca`. -/
def _root_.MojoProof.LLVM.Stmt.isAlloca (st : Stmt) : Bool := st.inst matches .alloca ..

/-- Statement `st` calls no function of module `M` that has blocks: it is not a call of a
function, or the module's function of that name (the first, as `exec` finds it) is a declaration,
or the module has none. -/
def _root_.MojoProof.LLVM.Stmt.callsNoBody (M : Module) (st : Stmt) : Bool :=
  match st.inst with
  | .call _ _ (.fn n) _ => (M.funcs.find? (·.name == n)).all (·.blocks.isEmpty)
  | _ => true

/-- **Function `fn` of module `M` makes its blocks only in its entry block's first `p`
statements**, decided: `fn` has a first block `e`, no terminator of `fn` branches to `e`'s label,
no statement of `fn` calls a function of `M` with blocks (`Stmt.callsNoBody`), no block of another
label has an `alloca`, and no statement of `e` from position `p` on is an `alloca`. -/
def _root_.MojoProof.LLVM.Func.allocasFirst (M : Module) (fn : Func) (p : Nat) : Bool :=
  match fn.blocks[0]? with
  | none => false
  | some e =>
    fn.blocks.all (fun b => (Sym.succs b.term).all (· != e.label) &&
      b.stmts.all fun st => st.callsNoBody M && (!st.isAlloca || b.label == e.label)) &&
    (List.range e.stmts.size).all fun j => decide (j < p) || !(e.stmts[j]?.any Stmt.isAlloca)

/-- Thread `t` runs function `fn`, whose first block is `e`, in its one frame, and in `e` its
position is its step count or at least `p`: so the statements of `e` below `p` it runs are run at
the steps that are their positions. -/
def Thread.First (fn : Func) (e : LLVM.Block) (p : Nat) (t : Thread) : Prop :=
  ∃ f, t.frames = [f] ∧ f.fn = fn ∧ (f.label = e.label → f.pc = t.k ∨ p ≤ f.pc)

/-- `Thread.First` of a running or waiting thread's thread; every returned thread. -/
def Status.First (fn : Func) (e : LLVM.Block) (p : Nat) : Status → Prop
  | .run t => t.First fn e p
  | .wait t .. => t.First fn e p
  | .done => True

/-- The facts of `Func.allocasFirst M fn p` at `fn`'s first block `e`, for every module, function,
bound and block: every block `b` of `fn` branches to no label `e.label` and its every statement
calls no function of `M` with blocks and is not an `alloca` unless `b`'s label is `e.label`; and
every statement of `e` at a position `j` from `p` on is not an `alloca`. -/
theorem Func.allocasFirst_spec {M : Module} {fn : Func} {p : Nat} {e : LLVM.Block}
    (h : fn.allocasFirst M p = true) (he : fn.blocks[0]? = some e) :
    (∀ b ∈ fn.blocks, (∀ d ∈ Sym.succs b.term, d ≠ e.label) ∧ ∀ st ∈ b.stmts,
      st.callsNoBody M = true ∧ (st.isAlloca = true → b.label = e.label)) ∧
    ∀ j st, e.stmts[j]? = some st → st.isAlloca = true → j < p := by
  unfold Func.allocasFirst at h
  rw [he] at h
  simp only [Bool.and_eq_true, Array.all_eq_true', List.all_eq_true, bne_iff_ne, ne_eq,
    Bool.or_eq_true, Bool.not_eq_true', beq_iff_eq, decide_eq_true_eq, List.mem_range] at h
  obtain ⟨hb, hj⟩ := h
  refine ⟨fun b hm => ⟨fun d hd => (hb b hm).1 d hd, fun st hs => ⟨(hb b hm).2 st hs |>.1,
    fun ha => ?_⟩⟩, fun j st hs ha => ?_⟩
  · rcases ((hb b hm).2 st hs).2 with h1 | h1
    · rw [ha] at h1
      cases h1
    · exact h1
  · have hl : j < e.stmts.size := by
      by_contra hc
      rw [Array.getElem?_eq_none (Nat.le_of_not_lt hc)] at hs
      cases hs
    rcases hj j hl with h1 | h1
    · exact h1
    · rw [hs] at h1
      simp only [Option.any_some, ha] at h1
      cases h1

/-- The block of label `e.label` that a function whose first block is `e` finds is `e`
(`Array.find?` gives the first). -/
theorem find?_first {fn : Func} {e b : LLVM.Block} (he : fn.blocks[0]? = some e)
    (hb : fn.blocks.find? (·.label == e.label) = some b) : b = e := by
  obtain ⟨-, i, hi, hib, hj⟩ := Array.find?_eq_some_iff_getElem.1 hb
  have h0 : 0 < fn.blocks.size := by
    by_contra hc
    rw [Array.getElem?_eq_none (Nat.le_of_not_lt hc)] at he
    cases he
  have he' : fn.blocks[0] = e := by
    rw [Array.getElem?_eq_getElem h0] at he
    exact Option.some.inj he
  cases i with
  | zero => exact hib.symm.trans he'
  | succ i =>
    have := hj 0 (Nat.succ_pos _)
    simp only [he', beq_self_eq_true, Bool.not_true] at this
    cases this

/-- **A thread of `Thread.First` runs an `alloca` only at its step's position below `p`**: for
every module `M`, function `fn` with `Func.allocasFirst M fn p` and first block `e`, and thread
`t` of `Thread.First fn e p` at a statement `st` (`Thread.stmt?`) that is an `alloca`: `t.k < p`
and `st` is statement `t.k` of `e`. -/
theorem Thread.First.alloca {M : Module} {fn : Func} {p : Nat} {e : LLVM.Block} {t : Thread}
    {st : Stmt} (hp : fn.allocasFirst M p = true) (he : fn.blocks[0]? = some e)
    (ht : t.First fn e p) (hs : t.stmt? = some st) (ha : st.isAlloca = true) :
    t.k < p ∧ e.stmts[t.k]? = some st := by
  obtain ⟨f, hf, hfn, hpc⟩ := ht
  obtain ⟨hB, hE⟩ := Func.allocasFirst_spec hp he
  simp only [Thread.stmt?, hf, Option.bind_eq_some_iff] at hs
  obtain ⟨b, hb, hst⟩ := hs
  rw [hfn] at hb
  have hm : b ∈ fn.blocks := Array.mem_of_find?_eq_some hb
  have hl : b.label = f.label := by simpa using Array.find?_some hb
  have hle : b.label = e.label := ((hB b hm).2 st (Array.mem_of_getElem? hst)).2 ha
  rw [hl] at hle
  rw [hle] at hb
  have hbe := find?_first he hb
  subst hbe
  have hj := hE _ _ hst ha
  rcases hpc hle with h1 | h1
  · rw [h1] at hj hst
    exact ⟨hj, hst⟩
  · exact absurd hj (Nat.not_lt.2 h1)

/-- A statement that continues keeps the frame's block and moves to the next position. -/
theorem exec_pos {c : Ctx} {s : Scope} {k : Nat} {f f' : Frame} {st : Stmt} {m' : Mem}
    (h : exec c s k f st = .ok (.next f' m')) : f'.label = f.label ∧ f'.pc = f.pc + 1 := by
  unfold exec at h
  repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
  all_goals cases h
  all_goals first
    | exact ⟨rfl, rfl⟩
    | exact ⟨by unfold Frame.set; split <;> rfl, rfl⟩

/-- A switch's destination (`step`'s) is one of its labels (`Sym.succs`). -/
theorem switch_dest {w : Nat} {x : BitVec w} {d : Nat} {cs : List (Int × Nat)} :
    ((cs.find? fun (k, _) => BitVec.ofInt w k == x).map (·.2)).getD d ∈ d :: cs.map (·.2) := by
  cases hc : cs.find? fun (k, _) => BitVec.ofInt w k == x with
  | none => simp
  | some q =>
    simp only [Option.map_some, Option.getD_some]
    exact List.mem_cons_of_mem _ (List.mem_map.2 ⟨q, List.mem_of_find?_eq_some hc, rfl⟩)

/-- **A step keeps `Thread.First`**: for every context `c` of module `M`, function `fn` with
`Func.allocasFirst M fn p` and first block `e`, thread `t` of `Thread.First fn e p` and memory, a
step that continues gives a thread of `Thread.First fn e p`: a statement moves the position and the
step count by one, a branch goes to a label other than `e`'s, and there is no call of a function
with blocks. -/
theorem step_first {M : Module} {fn : Func} {p : Nat} {e : LLVM.Block} {c : Ctx} {t : Thread}
    {m : Mem} {r : Step} (hc : c.prog.module = M) (hp : fn.allocasFirst M p = true)
    (he : fn.blocks[0]? = some e) (ht : t.First fn e p) (h : step c t m = .ok r) :
    match r with
    | .next t' _ => t'.First fn e p
    | _ => True := by
  obtain ⟨f, hf, hfn, hpc⟩ := ht
  obtain ⟨hB, -⟩ := Func.allocasFirst_spec hp he
  have hfound : ∀ {b : LLVM.Block}, f.fn.blocks.find? (·.label == f.label) = some b →
      b ∈ fn.blocks := fun hb => by rw [← hfn]; exact Array.mem_of_find?_eq_some hb
  have br : ∀ {b : LLVM.Block} {s : Scope} {d : Nat} {f' : Frame},
      f.fn.blocks.find? (·.label == f.label) = some b → enter s f d = .ok f' →
      d ∈ Sym.succs b.term → Thread.First fn e p ⟨[f'], t.k + 1⟩ := fun hb h' hd =>
    ⟨_, rfl, (enter_fn h').1.trans hfn, fun hl =>
      absurd ((Sym.enter_fields h').2.1.symm.trans hl) ((hB _ (hfound hb)).1 _ hd)⟩
  have brB : ∀ {b : LLVM.Block} {s : Scope} {d d₁ d₂ : Nat} {f' : Frame},
      f.fn.blocks.find? (·.label == f.label) = some b → enter s f d = .ok f' →
      d ∈ Sym.succs b.term → Thread.First fn e p ⟨[f.branched d₁ d₂ f'], t.k + 1⟩ :=
    fun hb h' hd => ⟨_, rfl, (enter_fn h').1.trans hfn, fun hl =>
      absurd ((Sym.enter_fields h').2.1.symm.trans hl) ((hB _ (hfound hb)).1 _ hd)⟩
  have brS : ∀ {b : LLVM.Block} {s : Scope} {d : Nat} {f' : Frame},
      f.fn.blocks.find? (·.label == f.label) = some b → enter s f d = .ok f' →
      d ∈ Sym.succs b.term → Thread.First fn e p ⟨[f.switched f'], t.k + 1⟩ :=
    fun hb h' hd => ⟨_, rfl, (enter_fn h').1.trans hfn, fun hl =>
      absurd ((Sym.enter_fields h').2.1.symm.trans hl) ((hB _ (hfound hb)).1 _ hd)⟩
  unfold step at h
  rw [hf] at h
  simp only [bind, Except.bind, pure, Except.pure] at h
  repeat' split at h
  all_goals cases h
  all_goals first
    | trivial
    | exact ⟨_, rfl, (exec_fn ‹_›).1.trans hfn, fun hl => by
        rw [(exec_pos ‹_›).1] at hl
        rw [(exec_pos ‹_›).2]
        rcases hpc hl with h1 | h1
        · exact .inl (by dsimp only; omega)
        · exact .inr (by omega)⟩
    | (refine br ‹_› ‹_› ?_
       simp only [Sym.succs, ‹_ = Term.br _›, List.mem_singleton])
    | (refine brB ‹_› ‹_› ?_
       simp only [Sym.succs, ‹_ = Term.condBr _ _ _›]
       split <;> simp)
    | (refine brS ‹_› ‹_› ?_
       simp only [Sym.succs, ‹_ = Term.switch _ _ _ _›]
       exact switch_dest)
    | (exfalso
       obtain ⟨_, _, _, _, hi, hg, hne⟩ := exec_call ‹_›
       rw [hc] at hg
       have hn := ((hB _ (hfound ‹_›)).2 _ (Array.getElem_mem ‹_›)).1
       simp only [Stmt.callsNoBody, hi, hg, Option.all_some] at hn
       rw [hn] at hne
       cases hne)

/-- A resume keeps `Thread.First`: the frame stays at its label and function, and its position and
step count both move by one. -/
theorem Thread.First.resume {fn : Func} {e : LLVM.Block} {p : Nat} {t : Thread}
    (h : t.First fn e p) (v : Option Val) : (t.resume v).First fn e p := by
  obtain ⟨f, hf, hfn, hpc⟩ := h
  have hs : ∀ r, (f.set r v none).fn = f.fn ∧ (f.set r v none).label = f.label := fun r => by
    unfold Frame.set
    split <;> exact ⟨rfl, rfl⟩
  unfold Thread.resume
  rw [hf]
  refine ⟨_, rfl, (hs _).1.trans hfn, fun hl => ?_⟩
  rcases hpc ((hs _).2.symm.trans hl) with h1 | h1
  · exact .inl (by dsimp only; omega)
  · exact .inr (by dsimp only; omega)

/-- A thread at the start of a function (`Thread.start`) is of `Thread.First` for that function,
every block and every bound: its position 0 is its step count. -/
theorem Thread.start_first {fn : Func} {args : List Val} {t : Thread} (e : LLVM.Block) (p : Nat)
    (h : Thread.start fn args = .ok t) : t.First fn e p := by
  unfold Thread.start at h
  simp only [pure, Except.pure] at h
  split at h
  · cases h
    exact ⟨_, rfl, rfl, fun _ => .inl rfl⟩
  · cases h

/-- **Every thread of a run keeps `Thread.First`**: for every module `M`, function `fn` with
`Func.allocasFirst M fn p` and first block `e`, launch `L`, contexts `c` of module `M` and grids
`g`, `g'` that `g` reaches (`Grid.Step`), if every thread of `g` is of `Thread.First fn e p`
(`Status.First`), so is every thread of `g'` (`step_first`, `Thread.First.resume`). -/
theorem Grid.reach_first {M : Module} {fn : Func} {p : Nat} {e : LLVM.Block} {L : Launch}
    {c : Nat → Ctx} (hc : ∀ n, (c n).prog.module = M) (hp : fn.allocasFirst M p = true)
    (he : fn.blocks[0]? = some e) {g g' : Grid}
    (hr : Relation.ReflTransGen (Grid.Step L c) g g')
    (hg : ∀ (j : Nat) s, g.threads[j]? = some s → s.First fn e p) :
    ∀ (j : Nat) s, g'.threads[j]? = some s → s.First fn e p := by
  refine Grid.reach_inv (P := fun g => ∀ (j : Nat) s, g.threads[j]? = some s → s.First fn e p)
    (fun g g' n h hg => ?_) (fun g g' n h hg => ?_) hr hg
  · unfold Grid.advance at h
    split at h
    · rename_i t ht
      simp only [bind, Except.bind] at h
      split at h
      · cases h
      · rename_i r hr
        have hs := step_first (hc n) hp he (hg n _ ht) hr
        cases r with
        | next t' m' =>
          cases h
          exact set!_inv hg hs
        | wait i args fn' =>
          cases h
          exact set!_inv hg (show t.First fn e p from hg n _ ht)
        | done m' =>
          cases h
          exact set!_inv hg trivial
    · cases h
  · unfold Grid.fire at h
    repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
    all_goals cases h
    all_goals first
      | cases ‹throw _ = Except.ok _›
      | exact resumeAll_inv (P := fun _ s => s.First fn e p) ‹_›
          (fun _ _ _ _ _ _ hs _ => Thread.First.resume hs _) hg

/-- **The blocks of a run from the start, for a kernel whose `alloca`s come first**: for every
program `prog`, kernel `fn` whose definition `f` (`Program.entry`) makes its blocks only in its
first block `e`'s first `p` statements (`Func.allocasFirst`), launch `L`, arguments, memory,
address choice `ch` and oracle whose start (`Grid.start`) gives `(g, c)`, and every grid `g'`
that `g` reaches (`Grid.Step`; the runs of `Kernel.Obs`): every block `x` of `g'`'s memory at a
number `b` is a block `x₀` of the start's memory at `b` with the space, size, addresses
(`Block.shape`) and owner of `x`, or the start's memory has no block at `b` and, for some thread
`n < volume L.grid * volume L.block` and position `k < p` of a statement `st` of `e`,
`b = next + Nat.pair n k` (`Mem.fresh`) and `x` is the slot `st` makes at step `k` of thread `n`
(`Block.Slot` at thread `n`'s choices `ch (Nat.pair 1 (Nat.pair n j))`). Every thread of the
start is at position 0 of `f` at step 0 (`Thread.start_first`), and a thread of `Thread.First`
runs an `alloca` only at its step's position in `e` (`Thread.First.alloca`). -/
theorem Grid.start_reach_first {prog : Program} {fn f : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g g' : Grid} {c : Nat → Ctx}
    {p : Nat} {e : LLVM.Block} (hfn : prog.entry fn.name = some f)
    (hp : f.allocasFirst prog.module p = true) (he : f.blocks[0]? = some e)
    (h : Grid.start prog fn L args m ch oracle = .ok (g, c))
    (hr : Relation.ReflTransGen (Grid.Step L c) g g') {b : Nat} {x : Block}
    (hx : g'.mem.blocks b = some x) :
    (∃ x₀, g.mem.blocks b = some x₀ ∧ x.shape = x₀.shape ∧ x.owner = x₀.owner) ∨
      g.mem.blocks b = none ∧ ∃ n k st, n < volume L.grid * volume L.block ∧ k < p ∧
        e.stmts[k]? = some st ∧ b = g.mem.fresh n k ∧
        x.Slot prog.layout (fun j => ch (Nat.pair 1 (Nat.pair n j))) n k st := by
  rcases Grid.start_reach_slots h hr hx with h0 | ⟨h0, n, g₁, t, st, hn, hr', ht, hst, hb, hS⟩
  · exact .inl h0
  · have hF := Grid.reach_first (fun n => by rw [(Grid.start_ctx h n).1]) hp he hr'
      (fun j s hs => by
        obtain ⟨-, f', xs, t', hf', ht', rfl⟩ := Grid.start_run h j s hs
        rw [hfn] at hf'
        cases hf'
        exact Thread.start_first e p ht') n _ ht
    have hA : st.isAlloca = true := by
      obtain ⟨-, -, ty, cnt, al, hi, -⟩ := hS
      simp [Stmt.isAlloca, hi]
    obtain ⟨hk, hek⟩ := Thread.First.alloca hp he hF hst hA
    exact .inr ⟨h0, n, t.k, st, hn, hk, hek, hb, hS⟩

/-- The numbers and fields (`Block.shape` and owner) of the blocks a run from memory `m` may have
for a kernel that makes its blocks in the statements below `p` of its first block `e`
(`Grid.start_reach_first`), with `T` threads, layout `l` and address choice `ch`: `m`'s blocks
below its `next`, and for each thread `n < T` and position `k < p`, the slot statement `k` of
`e` makes at step `k` of thread `n` (`Block.slotKey` at the choices
`ch (Nat.pair 1 (Nat.pair n j))`), numbered `m.fresh n k`. -/
def Mem.runKeys (l : Layout) (m : Mem) (ch : Nat → Nat) (T p : Nat) (e : LLVM.Block) :
    List (Nat × (Nat × Nat × Nat × Nat) × Owner) :=
  (List.range m.next).filterMap (fun i => (m.blocks i).map fun x => (i, x.shape, x.owner)) ++
    (List.range T).flatMap fun n => (List.range p).filterMap fun k =>
      (e.stmts[k]?.bind (Block.slotKey l (fun j => ch (Nat.pair 1 (Nat.pair n j))) n k)).map
        (m.fresh n k, ·)

/-- **The blocks of a run from the start, listed**: for every program `prog`, kernel `fn` whose
definition `f` (`Program.entry`) makes its blocks only in its first block `e`'s first `p`
statements (`Func.allocasFirst`), each of a known size (`Stmt.sized`), launch `L`, arguments,
memory, address choice `ch` and oracle whose start (`Grid.start`) gives `(g, c)` with no block
from the start memory's `next` on (`Mem.FreeAbove`), and every grid `g'` that `g` reaches
(`Grid.Step`; the runs of `Kernel.Obs`): every block of `g'`'s memory has its number, space,
size, addresses and owner in `Mem.runKeys` of the start's memory (`Grid.start_reach_first`,
`Block.Slot.key`). So a test of the list's entries is a test of every block of every such run. -/
theorem Grid.start_reach_keys {prog : Program} {fn f : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g g' : Grid} {c : Nat → Ctx}
    {p : Nat} {e : LLVM.Block} (hfn : prog.entry fn.name = some f)
    (hp : f.allocasFirst prog.module p = true) (he : f.blocks[0]? = some e)
    (hz : e.stmts.all Stmt.sized = true)
    (h : Grid.start prog fn L args m ch oracle = .ok (g, c)) (hf : g.mem.FreeAbove)
    (hr : Relation.ReflTransGen (Grid.Step L c) g g') {b : Nat} {x : Block}
    (hx : g'.mem.blocks b = some x) :
    (b, x.shape, x.owner) ∈
      g.mem.runKeys prog.layout ch (volume L.grid * volume L.block) p e := by
  rcases Grid.start_reach_first hfn hp he h hr hx with
    ⟨x₀, h0, hs, ho⟩ | ⟨-, n, k, st, hn, hk, hst, hb, hS⟩
  · have hb : b < g.mem.next := Nat.lt_of_not_le fun hc => by rw [hf b hc] at h0; cases h0
    refine List.mem_append_left _ (List.mem_filterMap.2 ⟨b, List.mem_range.2 hb, ?_⟩)
    rw [h0, Option.map_some, hs, ho]
  · have hzs : st.sized = true := Array.all_eq_true'.1 hz st (Array.mem_of_getElem? hst)
    refine List.mem_append_right _ (List.mem_flatMap.2 ⟨n, List.mem_range.2 hn,
      List.mem_filterMap.2 ⟨k, List.mem_range.2 hk, ?_⟩⟩)
    rw [hst, Option.bind_some, hS.key hzs, Option.map_some, hb]

end MojoProof.Sem
