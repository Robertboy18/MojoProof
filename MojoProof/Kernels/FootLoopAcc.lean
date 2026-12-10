import MojoProof.Kernels.FootLoop
import MojoProof.Kernels.FootIdxEval
import MojoProof.Kernels.FootLaunch

/-!
# A counted loop's access at its counter, read for the footprint route

docs/proofs/safe.md, "The footprint through a counted loop (plan)", its third layer. A round of a
counted loop (`Kernel.FootLoop`: its header, its counter's register and its number of rounds)
reads a buffer at an index that is a term of the round's start registers: the counter, which
runs over `[0, trip)`, and registers the path into the loop sets (the naive matrix product's
`row * K` and `col * K`). The bound on such an index is the loop-free bound
(`Kernel.idxStep`, `Kernel.idxGuard`: every rule of `Kernel.idxUb`, by its own definitions) with
the round's start registers given bounds of their own ("pins"): the counter `trip - 1`, every
other start register the bound its caller gives.

* `Sym.Kernel.ctrBnd`: the counter's bound, `trip - 1` at the counter's width, not exact;
  `Sym.Kernel.ctrBnd_holds`: a word below `trip` at that width satisfies it.
* `Sym.Kernel.pinOf`: the pin of an operand that `Kernel.resolve` reads as a register of the
  path's start; `Sym.Kernel.pinOf_holds`: it holds when each pin holds of its register's value at
  the path's start valuation.
* `Sym.Kernel.loopUb`: `Kernel.idxUb`'s recursion with the pins as an operand's own bound (before
  `Kernel.idxStep`'s); `Sym.Kernel.loopUb_holds`: its theorem, `Kernel.idxUb_holds`'s with the
  pins' premise, by `Kernel.idxStep_holds` and `Kernel.idxGuard_holds`.
* `Sym.Kernel.retHead`: a context with its head's exit made `ret`, so that a round's last block
  (whose exit, into the header's `phi`s, is an `Exit.phi`) meets the premise of the readers'
  theorems that no block exits with `phi`s; `Sym.Kernel.retHead_path`, `Sym.Kernel.retHead_exit`:
  the path with its last block's exit so changed has that context, the same entry valuation and
  node table at its last block, and no block exiting with `phi`s when no block before the last
  does.
* `Sym.Kernel.accLoop`: a load of a round through a one-index `getelementptr` whose index
  `Kernel.loopUb` bounds at the counter's pin and the caller's: the buffer read with extent the
  bound's count (`Kernel.idxCnt`, the term plus 1 under its obligations) times the element's
  size. `Sym.Kernel.accLoop_lt`: when the counter's register holds a word below `trip` at the
  path's start, every pin holds there and the extent is below `2 ^ 64`, the index's value at the
  block of the `getelementptr` is a 64-bit word below the count: the premises of
  `Kernel.Foot.Pre.gep_node` but for the base's value. `Sym.Kernel.accLoop_node`: at arguments
  and memory meeting a footprint's precondition (`Kernel.Foot.Pre`) with the access among its
  buffers, the index's word times the element's size (the byte offset) is below the extent, and
  the `getelementptr` node, where its base is the buffer's pointer at offset 0, is the pointer
  into the buffer's block at that offset.

What is not here: the bounds of the start registers other than the counter (the pins are a
premise, which the path into the loop discharges at layer 6), the base's value (a premise of
`Kernel.Foot.Pre.gep_node`), stores (a round's store would be a second writer's cell at the next
round), and every statement about a run through the loop.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The bound of a loop's counter**, for every counted loop `L` and width `w`: `L`'s number
of rounds less 1 (truncated at 0) at width `w`, not exact, with no obligation. A counter that
runs from 0 while below the number of rounds is at most that (`Kernel.ctrBnd_holds`). -/
def Kernel.ctrBnd (L : Kernel.FootLoop) (w : Nat) : Kernel.IdxBnd :=
  ⟨(Kernel.Extent.sub L.trip (.const 1)).norm, w, false, []⟩

/-- **A word below the number of rounds satisfies the counter's bound**, for every counted loop
`L`, width `w`, arguments `args` and word `i` of width `w` whose value is below `L.trip`'s at
`args`: `Kernel.ctrBnd L w` holds of `i` at `args` (`Kernel.IdxBnd.Holds`). -/
theorem Kernel.ctrBnd_holds {L : Kernel.FootLoop} {w : Nat} {args : List Val} {i : BitVec w}
    (hit : i.toNat < L.trip.eval args) : (Kernel.ctrBnd L w).Holds args (.bits w i) := by
  intro w' b h
  cases h
  refine ⟨rfl, ?_, by simp [Kernel.ctrBnd]⟩
  simp only [Kernel.ctrBnd, Kernel.Extent.eval_norm, Kernel.Extent.eval]
  omega

/-- **The pin of an operand**, for fuel `fuel`, pins `pins` (registers each with a value of type
`α`), the block heading `ctx` and an operand `v` of it: the pin of the register `r` when
`Kernel.resolve` reads `v` as `r`, a register of the path's start (no block before sets it), the
first pin of `r` in `pins`; `none` otherwise. -/
def Kernel.pinOf {α : Type} (fuel : Nat) (pins : List (Nat × α)) (ctx : List Summary)
    (v : SVal) : Option α :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => pins.lookup r
  | _ => none

/-- **A pin holds of its operand's value**, for every valuation `V`, path `(l, ds, S) :: ps`
whose blocks exit without `phi`s, arguments `args` and pins of bounds `pins` each of which holds
at `args` of every value its register has in `V` when its obligations hold (`hpin`): an operand
of the path's last block whose pin (`Kernel.pinOf`) is `B` satisfies `B` at its value at that
block's entry valuation and node values when `B`'s obligations hold (`Kernel.resolve_lastWith`:
the operand's value is its register's in `V`). -/
theorem Kernel.pinOf_holds {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {args : List Val} {fuel : Nat}
    {pins : List (Nat × Kernel.IdxBnd)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hpin : ∀ r B, pins.lookup r = some B → ∀ u, V.regs r = some u → B.Ok args →
      B.Holds args u)
    {v : SVal} {B : Kernel.IdxBnd} {u : Val}
    (h : Kernel.pinOf fuel pins (((l, ds, S) :: ps).map (·.2.2)).reverse v = some B)
    (hB : B.Ok args)
    (he : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok u) :
    B.Holds args u := by
  unfold Kernel.pinOf at h
  rcases hres : Kernel.resolve fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v with
    _ | (r | _)
  · rw [hres] at h; cases h
  · rw [hres] at h
    have hr : (v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)).toOption =
          V.regs r := by
      have := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
      rw [hres] at this
      exact this
    rw [he] at hr
    exact hpin r B h u hr.symm hB
  · rw [hres] at h; cases h

/-- **An upper bound on an operand of a round**, for every program `P`, kernel `fn`, fuel, pins
`pins` (registers of the path's start, each with a bound), guards `gs` and depth: an operand's own
bound is its pin (`Kernel.pinOf`), else `Kernel.idxStep`'s; then the guard rule's
(`Kernel.idxGuard`, from that own bound) or else the own bound, each operand below read at one
depth less; `none` at depth 0. `Kernel.idxUb`'s recursion (`Kernel.idxUbMaps` at no map) with the
pins first: every rule of `Kernel.idxStep` and `Kernel.idxGuard` is theirs, none is repeated here.
At no pin it bounds what `Kernel.idxUb` does. The bound's theorem is `Kernel.loopUb_holds`. -/
def Kernel.loopUb (P : Program) (fn : Func) (fuel : Nat) (pins : List (Nat × Kernel.IdxBnd))
    (gs : List (List Summary × SVal × Bool)) : Nat → List Summary → SVal → Option Kernel.IdxBnd
  | 0, _, _ => none
  | d + 1, ctx, v =>
    let own := (Kernel.pinOf fuel pins ctx v).or
      (Kernel.idxStep P fn fuel [] (Kernel.loopUb P fn fuel pins gs d) ctx v)
    (Kernel.idxGuard fuel gs (Kernel.loopUb P fn fuel pins gs d) ctx v own).or own

/-- **The bound on an operand of a round holds** (the theorem of `Kernel.loopUb`), for every
program `P`, kernel `fn`, fuel, pins `pins`, guards `gs`, depth `d`, valuation `V` of `P` and
`fn`, arguments `args` and path `(l, ds, S) :: ps` whose blocks exit without `phi`s, when `V`'s
registers naming an integer parameter `q` of width `w` (`Kernel.paramOf`) that hold a word hold
`args[q]`, of width `w` (`hreg`), each guard is a condition of the last block of a prefix of the
path that evaluates there to a word whose bit 0 is the value the path takes it at (`hg`), and
each pin `(r, B)` holds at `args` of every value `r` has in `V` when `B`'s obligations hold
(`hpin`): an operand `v` of the last block of a prefix `(l, ds, S) :: ps₂` that `Kernel.loopUb`
bounds by `B` and that has value `u` at that block's entry valuation and node values
(`Valuation.lastWith false`, `vals`) satisfies `B` at `args` when `B`'s obligations hold there.
`Kernel.idxUb_holds_maps`'s induction on the depth, with `Kernel.pinOf_holds` at a pin. On every
valuation, not only along a run. -/
theorem Kernel.loopUb_holds {P : Program} {fn : Func} {fuel : Nat}
    {pins : List (Nat × Kernel.IdxBnd)}
    {gs : List (List Summary × SVal × Bool)} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpin : ∀ r B, pins.lookup r = some B → ∀ u, V.regs r = some u → B.Ok args →
      B.Holds args u)
    (d : Nat) :
    ∀ {ps₂ : List (Nat × List Cond × Summary)} {v : SVal} {B : Kernel.IdxBnd} {u : Val},
      ps₂ <+: ps →
      Kernel.loopUb P fn fuel pins gs d (((l, ds, S) :: ps₂).map (·.2.2)).reverse v = some B →
      B.Ok args →
      v.eval (V.lastWith false l S ps₂).1
        (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) = .ok u →
      B.Holds args u := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  induction d with
  | zero => intro ps₂ v B u _ h; cases h
  | succ d ih =>
    intro ps₂ v B u h₂ h hB he
    have hown : ∀ O, ((Kernel.pinOf fuel pins (((l, ds, S) :: ps₂).map (·.2.2)).reverse v).or
        (Kernel.idxStep P fn fuel [] (Kernel.loopUb P fn fuel pins gs d)
          (((l, ds, S) :: ps₂).map (·.2.2)).reverse v)) = some O → O.Ok args →
        O.Holds args u := by
      intro O hO hOo
      rcases Option.or_eq_some_iff.1 hO with hp | ⟨-, hst⟩
      · exact Kernel.pinOf_holds (hxq h₂) hpin hp hOo he
      · exact Kernel.idxStep_holds (hxq h₂) hP hfn hreg (fun hq => ih (hq.trans h₂)) hst hOo he
    simp only [Kernel.loopUb] at h
    rcases Option.or_eq_some_iff.1 h with hgd | ⟨-, hst⟩
    · exact Kernel.idxGuard_holds hx (fun hq => ih hq) hg h₂ hown hgd hB he
    · exact hown B hst hB

/-- **A context with its head's exit made `ret`**, for every list of summaries (the latest
first): the first summary with exit `Exit.ret`, the rest as they are; the empty list as it is.
The readers of this module read a round's blocks at it: the last block of a round exits into the
header's `phi`s (an `Exit.phi`), which the theorems of the loop-free readers exclude
(`Kernel.retHead_path`). -/
def Kernel.retHead : List Summary → List Summary
  | [] => []
  | S :: pre => { S with exit := .ret } :: pre

/-- **A path with its last block's exit made `ret`**, for every valuation `V`, path
`(l, ds, S) :: (ps ++ [(l', ds', S')])` and flag `false`: the context of the path whose last
block is `S'` with exit `Exit.ret` is `Kernel.retHead` of the path's context, and its last
block's entry valuation and node table are the path's (`Valuation.lastWith_append`: a block's
exit is read only on the way out of it). -/
theorem Kernel.retHead_path (V : Valuation) (l : Nat) (ds : List Cond) (S : Summary)
    (ps : List (Nat × List Cond × Summary)) (l' : Nat) (ds' : List Cond) (S' : Summary) :
    Kernel.retHead ((((l, ds, S) :: (ps ++ [(l', ds', S')])).map (·.2.2)).reverse) =
      (((l, ds, S) :: (ps ++ [(l', ds', { S' with exit := .ret })])).map (·.2.2)).reverse ∧
    (V.lastWith false l S (ps ++ [(l', ds', { S' with exit := .ret })])).1 =
      (V.lastWith false l S (ps ++ [(l', ds', S')])).1 ∧
    (V.lastWith false l S (ps ++ [(l', ds', { S' with exit := .ret })])).2.2.nodes =
      (V.lastWith false l S (ps ++ [(l', ds', S')])).2.2.nodes := by
  refine ⟨?_, ?_, ?_⟩
  · simp [Kernel.retHead]
  · simp only [Valuation.lastWith_append, Valuation.lastWith]
  · simp only [Valuation.lastWith_append, Valuation.lastWith]

/-- **A path with its last block's exit made `ret` exits without `phi`s**, for every path
`(l, ds, S) :: ps` whose blocks exit without `phi`s and every last block `(l', ds', S')`: every
block of `(l, ds, S) :: (ps ++ [(l', ds', S')])` with `S'`'s exit made `Exit.ret` exits without
`phi`s, the premise of `Kernel.loopUb_holds` and `Kernel.accLoop_lt` on a round. -/
theorem Kernel.retHead_exit {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} (l' : Nat) (ds' : List Cond) (S' : Summary)
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) :
    ∀ b ∈ (l, ds, S) :: (ps ++ [(l', ds', { S' with exit := .ret })]), ∀ x d e,
      b.2.2.exit ≠ .phi x d e := by
  intro b hb x d e
  rw [← List.cons_append, List.mem_append] at hb
  rcases hb with hb | hb
  · exact hx b hb x d e
  · rw [List.mem_singleton] at hb
    subst hb
    simp

/-- **A load of a round at the counter**, for every program `P`, kernel `fn`, fuel, counted loop
`L` whose counter is a word of width `w`, base pins `bases` (start registers, each with the
buffer parameter whose base it holds), bound pins `pins` (start registers, each with a bound),
the conditions `gs` the path takes before the load (each with the value it is taken at), the
blocks `ctx` of the round to the load's (the latest first; read at `Kernel.retHead ctx`), and a
load with `!invariant.load` when `inv` of type `t` at alignment `al` through the operand `p`, a
pointer of address space `sp`: as `Kernel.accOf`'s bounded load (its checks on the space, the
type, the alignment and the `getelementptr`, written again here), with `p` the one-index
`getelementptr` of an element of `t`'s size on a base that a base pin (`Kernel.pinOf`) or
`Kernel.bufParam` reads as parameter `i`'s, and an index that `Kernel.loopUb` bounds at depth 64
by a 64-bit bound `B` at the pins `(L.ctr, Kernel.ctrBnd L w) :: pins`: the buffer `i` read with
extent `Kernel.idxCnt B` times the size, no partner. `none` otherwise. Its theorem is
`Kernel.accLoop_lt`. -/
def Kernel.accLoop (P : Program) (fn : Func) (fuel : Nat) (L : Kernel.FootLoop) (w : Nat)
    (bases : List (Nat × Nat)) (pins : List (Nat × Kernel.IdxBnd))
    (gs : List (List Summary × SVal × Bool)) (ctx : List Summary) (inv : Bool) (t : Ty)
    (sp : Nat) (al : Option Nat) (p : SVal) : Option Kernel.FootBuf := do
  let a ← al
  guard ((sp = 0 ∨ sp = 1) ∧ (P.layout.ptr sp).1 = 64)
  let (ctx₁, nd) ← Kernel.nodeOf fuel (Kernel.retHead ctx) p
  let .gep glbl gpc base idx := nd | none
  let some ⟨_, .gep _ src (.mk (.ptr gsp) _) [_], _⟩ := fn.stmtAt glbl gpc | none
  guard (gsp = sp)
  let size := P.layout.stored t
  guard (0 < size)
  guard (Kernel.dataTy t)
  guard (P.layout.size src = size)
  guard (size % a = 0)
  let i ← (Kernel.pinOf fuel bases ctx₁ base).or (Kernel.bufParam P.layout fn fuel ctx₁ base)
  let B ← Kernel.loopUb P fn fuel ((L.ctr, Kernel.ctrBnd L w) :: pins) gs 64 ctx₁ idx
  guard (B.width = 64)
  some ⟨i, .mul (Kernel.idxCnt B) (.const size), a, true, false, sp, inv, none⟩

/-- **A round's load at the counter is below its extent** (the theorem of `Kernel.accLoop`), for
every program `P`, kernel `fn`, fuel, counted loop `L`, width `w`, pins, guards `gs`, context
`ctx` and load that `Kernel.accLoop` reads as the access `e`, valuation `V` of `P` and `fn` (the
path's start: at a round, the round's start at the header), arguments `args` and path
`(l, ds, S) :: ps` whose blocks exit without `phi`s (at a round, the round's blocks with the last
one's exit made `ret`, `Kernel.retHead_path`), when `V`'s registers naming an integer parameter
hold its argument (`hreg`), each guard is a condition of a prefix's last block taken at its value
(`hg`), each pin `(r, B)` holds of every value of `r` in `V` under `B`'s obligations (`hpin`),
the counter's register holds in `V` a word `i` of width `w` below `L.trip`'s value at `args`
(`hi`, `hit`) and `e`'s extent is below `2 ^ 64` at `args` (`hfit`, stated as below `2` to the
power of its space's pointer width, which the reader asks to be 64): the load's pointer is,
at `Kernel.retHead ctx`, the node of a one-index `getelementptr` of `src` at index `idx` on a
pointer of `e`'s space, 0 or 1, of 64 bits, `e`'s extent is a count `cnt` times `src`'s size,
which is positive, and at the last block of every prefix of the path whose context is the
`getelementptr`'s, every word value of `idx` at that block's entry valuation and node values is a
64-bit word whose value is below `cnt` at `args`. These are the premises of
`Kernel.Foot.Pre.gep_node` but the base's value. For every program, kernel and valuation. -/
theorem Kernel.accLoop_lt {P : Program} {fn : Func} {fuel : Nat} {L : Kernel.FootLoop} {w : Nat}
    {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)}
    {gs : List (List Summary × SVal × Bool)} {ctx : List Summary} {inv : Bool} {t : Ty}
    {sp : Nat} {al : Option Nat} {p : SVal} {e : Kernel.FootBuf}
    (h : Kernel.accLoop P fn fuel L w bases pins gs ctx inv t sp al p = some e)
    {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpin : ∀ r B, pins.lookup r = some B → ∀ u, V.regs r = some u → B.Ok args →
      B.Holds args u)
    {i : BitVec w} (hi : V.regs L.ctr = some (.bits w i)) (hit : i.toNat < L.trip.eval args)
    (hfit : e.extent.eval args < 2 ^ (P.layout.ptr e.space).1) :
    ∃ ctx₁ glbl gpc base idx cnt res fl src pv ix md,
      Kernel.nodeOf fuel (Kernel.retHead ctx) p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩ ∧
      e.extent = .mul cnt (.const (P.layout.size src)) ∧ 0 < P.layout.size src ∧
      (e.space = 0 ∨ e.space = 1) ∧ (P.layout.ptr e.space).1 = 64 ∧
      ∀ qs, qs <+: ps → (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx₁ →
        ∀ w' (b : BitVec w'), idx.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
            .ok (.bits w' b) →
          w' = 64 ∧ b.toNat < cnt.eval args := by
  have hpin' : ∀ r B, ((L.ctr, Kernel.ctrBnd L w) :: pins).lookup r = some B → ∀ u,
      V.regs r = some u → B.Ok args → B.Holds args u := by
    intro r B hl u hu hB
    by_cases hr : r = L.ctr
    · subst hr
      simp only [List.lookup, beq_self_eq_true, Option.some.injEq] at hl
      subst hl
      rw [hi, Option.some.injEq] at hu
      subst hu
      exact Kernel.ctrBnd_holds hit
    · have hne : (r == L.ctr) = false := by simp [hr]
      simp only [List.lookup, hne] at hl
      exact hpin r B hl u hu hB
  unfold Kernel.accLoop at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.guard_eq_some'] at h
  obtain ⟨a, -, -, hsp, nd, hnd, hm⟩ := h
  split at hm
  · split at hm
    · rename_i _ glbl gpc base idx hgp _ res fl src gsp pv ix md hst
      simp only [Option.bind_eq_some_iff, Option.guard_eq_some', Option.some.injEq] at hm
      obtain ⟨_, rfl, _, h0, _, _, _, hsz, _, _, _, _, B, hB, _, hw, rfl⟩ := hm
      have hn : Kernel.nodeOf fuel (Kernel.retHead ctx) p =
          some (nd.1, .gep glbl gpc base idx) := by
        rw [hnd, ← hgp]
      simp only [Kernel.Extent.eval, hsp.2] at hfit
      have hlt : (Kernel.idxCnt B).eval args < 2 ^ 64 :=
        Nat.lt_of_le_of_lt (Nat.le_mul_of_pos_right _ h0) hfit
      obtain ⟨hok, hcnt⟩ := Kernel.idxCnt_eval hlt
      refine ⟨nd.1, glbl, gpc, base, idx, Kernel.idxCnt B, res, fl, src, pv, ix, md, hn, hst,
        by rw [hsz], hsz ▸ h0, hsp.1, hsp.2, ?_⟩
      intro qs hq hctx w' b hev
      have hB' : Kernel.loopUb P fn fuel ((L.ctr, Kernel.ctrBnd L w) :: pins) gs 64
          (((l, ds, S) :: qs).map (·.2.2)).reverse idx = some B := by
        rw [hctx]; exact hB
      obtain ⟨hw', hle, -⟩ :=
        Kernel.loopUb_holds hx hP hfn hreg hg hpin' 64 hq hB' hok hev w' b rfl
      exact ⟨hw'.trans hw, by omega⟩
    · cases hm
  · cases hm

/-- **A round's load at the counter is in its buffer's block below its extent**, for every
program `P`, kernel `fn`, fuel, counted loop `L`, width `w`, pins, guards `gs`, context `ctx` and
load that `Kernel.accLoop` reads as the access `e`, under `Kernel.accLoop_lt`'s premises on the
valuation `V` and the path (`hx`, `hP`, `hfn`, `hreg`, `hg`, `hpin`, the counter's word `i` below
`L.trip` at `args`: `hi`, `hit`), and for every footprint `F` whose precondition the arguments
`args` and memory `m` meet (`hF : F.Pre fn P.layout args m`) with `e` among its buffers (`he`):
`e`'s parameter names a block `c` (`Kernel.argBlock`), and the load's pointer is, at
`Kernel.retHead ctx`, the node of a one-index `getelementptr` of some `src` with base `base` and
index `idx`, such that at the last block of every prefix `qs` of the path whose context is the
`getelementptr`'s, at that block's entry valuation `V'` (`Valuation.lastWith false`) and node
values `vs` (`vals`): when `idx` is a word `b` there, it is a 64-bit word and its value times
`src`'s size (the byte offset) is below `e`'s extent at `args`, and when also `base` is `c`'s
pointer at offset 0 and `m` has `V'`'s memory's shape at `c`, the node's value is the pointer into
`c` at that byte offset (`Kernel.Foot.Pre.gep_node`; `F.Pre`'s `nowrap` gives the extent below
`2 ^ 63`). For every program, kernel and valuation; the base's value and the memory's shape are
premises, which layer 6 discharges from the path into the loop. -/
theorem Kernel.accLoop_node {P : Program} {fn : Func} {fuel : Nat} {L : Kernel.FootLoop} {w : Nat}
    {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)}
    {gs : List (List Summary × SVal × Bool)} {ctx : List Summary} {inv : Bool} {t : Ty}
    {sp : Nat} {al : Option Nat} {p : SVal} {e : Kernel.FootBuf}
    (h : Kernel.accLoop P fn fuel L w bases pins gs ctx inv t sp al p = some e)
    {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpin : ∀ r B, pins.lookup r = some B → ∀ u, V.regs r = some u → B.Ok args →
      B.Holds args u)
    {i : BitVec w} (hi : V.regs L.ctr = some (.bits w i)) (hit : i.toNat < L.trip.eval args)
    {F : Kernel.Foot} {m : Mem} (hF : F.Pre fn P.layout args m) (he : e ∈ F.bufs) :
    ∃ c ctx₁ glbl gpc base idx src, Kernel.argBlock fn args e.param = some c ∧
      Kernel.nodeOf fuel (Kernel.retHead ctx) p = some (ctx₁, .gep glbl gpc base idx) ∧
      ∀ qs, qs <+: ps → (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx₁ →
        ∀ w' (b : BitVec w'), idx.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
            .ok (.bits w' b) →
          w' = 64 ∧ b.toNat * P.layout.size src < e.extent.eval args ∧
          (base.eval (V.lastWith false l S qs).1
              (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
                .ok (.ptr ⟨c, 0⟩) →
            m.SameShape (· = c) (V.lastWith false l S qs).1.mem →
            (SNode.gep glbl gpc base idx).eval (V.lastWith false l S qs).1
              (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
                .ok (.ptr ⟨c, ((b.toNat * P.layout.size src : Nat) : Int)⟩)) := by
  obtain ⟨c, hc, hnw, -⟩ := hF.nowrap e he
  have hfit : e.extent.eval args < 2 ^ (P.layout.ptr e.space).1 :=
    lt_of_lt_of_le hnw (Nat.pow_le_pow_right (by norm_num) (Nat.sub_le _ _))
  obtain ⟨ctx₁, glbl, gpc, base, idx, cnt, res, fl, src, pv, ix, md, hn, hst, hex, hs, hsp, hw,
    hidx⟩ := Kernel.accLoop_lt h hx hP hfn hreg hg hpin hi hit hfit
  rw [hex, hw] at hnw
  simp only [Kernel.Extent.eval] at hnw
  have hc63 : cnt.eval args < 2 ^ 63 := lt_of_le_of_lt (Nat.le_mul_of_pos_right _ hs) hnw
  refine ⟨c, ctx₁, glbl, gpc, base, idx, src, hc, hn, fun qs hq hctx w' b hev => ?_⟩
  obtain ⟨rfl, hlt⟩ := hidx qs hq hctx w' b hev
  refine ⟨rfl, ?_, fun hb hM => ?_⟩
  · rw [hex]
    simp only [Kernel.Extent.eval]
    exact Nat.mul_lt_mul_of_pos_right hlt hs
  · obtain ⟨hk₁, hfn₁, -⟩ := Valuation.lastWith_k false V l S qs
    have hev' : idx.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
          .ok (.bits 64 (BitVec.ofNat 64 b.toNat)) := by
      rw [BitVec.ofNat_toNat, BitVec.setWidth_eq]
      exact hev
    exact Kernel.Foot.Pre.gep_node hF he hex hs hsp (le_of_eq hw.symm) hlt (lt_trans hlt hc63)
      (hfn₁.trans hfn) (by rw [hk₁]; exact hP) hst hev' hc hb hM

end MojoProof.Sym
