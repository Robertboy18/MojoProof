import MojoProof.Kernels.FootLoop
import MojoProof.Kernels.FootIdxEval
import MojoProof.Kernels.FootLaunch
import MojoProof.Kernels.FootAt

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
* `Sym.Kernel.loopWord`: whether an operand of a round is a defined word, a constant, a start
  register given a width (the counter's, a pin's), a cast of such a word (a `trunc` that
  narrows, a `zext` or `sext` that widens) or an operation with no flag of such words;
  `Sym.Kernel.loopWord_bits`: a value of such an operand is a word of its width when each start
  register given a width holds a word of that width.
* `Sym.Kernel.accLoop`: a load of a round through a one-index `getelementptr` (`Kernel.gepOf`,
  `Kernel.accOf`'s checks) whose index `Kernel.loopUb` bounds at the counter's pin and the
  caller's and `Kernel.loopWord` reads as a defined word of 64 bits: the buffer read with extent
  the bound's count (`Kernel.idxCnt`, the term plus 1 under its obligations) times the element's
  size. `Sym.Kernel.accLoop_lt`: when the counter's register holds a word below `trip` at the
  path's start, every pin holds there and the extent is below `2 ^ 64`, a bound on the index
  already evaluated to a word at a matching path prefix (the premise): it is a 64-bit word below
  the count, the premises of `Kernel.Foot.Pre.gep_node` but for the base's value.
  `Sym.Kernel.accLoop_node`: at arguments and memory meeting a footprint's precondition
  (`Kernel.Foot.Pre`) with a buffer that covers the access (`Kernel.FootBuf.Covers`: the
  access itself, or one `Kernel.addBuf` joined it into), for an index already evaluated to a word
  at a matching path prefix (the premise), its word times the element's size (the byte offset) is
  below the extent, and, with the base (the buffer's pointer at offset 0) and the memory's shape
  premised, the `getelementptr` node, whose statement is a one-index `getelementptr`, is the
  pointer into the parameter's block at that offset. `Sym.Kernel.accLoop_word`: when the
  counter's and the pins' registers hold words of their widths at the path's start, a value of
  the index there is a 64-bit word, not `poison`; `Sym.Kernel.accLoop_cell`:
  `Sym.Kernel.accLoop_node` with the index's word so concluded instead of premised. A
  `getelementptr` computes an address and performs no load: these are theorems of the load's
  address, not of the load.
* `Sym.Kernel.lastWith_flag`: a path's last block has the same entry valuation with and without
  `fmul contract` when every block of the path but its last records no product
  (`Summary.noProds`; no premise on a path of one block); `Sym.Kernel.FlagAgrees`: at the last
  block of every prefix of a path, operands, `getelementptr` nodes and the memory have the same
  values with the flag as without it; `Sym.Kernel.flagAgrees_noProds`: so on such a path;
  `Sym.Kernel.accLoop_lt_with`, `Sym.Kernel.accLoop_node_with`: `Sym.Kernel.accLoop_lt` and
  `Sym.Kernel.accLoop_node` at either flag on a path where they agree (on a path as above, a
  product in its last block allowed, as in the contracted builds' rounds).

What is not here: the bounds of the start registers other than the counter and that their
registers hold words of their widths (the pins and their words are premises, which the path into
the loop discharges at layer 6), the load itself, the base's value (a premise of
`Kernel.Foot.Pre.gep_node`), stores (a round's store would be a second writer's cell at the next
round), a path with a product in a block before its last at the flag on, and every statement
about a run through the loop.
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

/-- **The width of a defined word of a round**, for fuel `fuel`, the widths `ws` of the round's
start registers that hold words (at `Kernel.accLoop`, the counter's and the pins'), depth and an
operand `v` of the block heading `ctx`: `some w` when `v` is an integer constant of width `w`, a
register of the path's start (`Kernel.resolve`) to which `ws` gives the width `w`, a `trunc` to
`w` bits of a defined word wider than `w`, a `zext` or `sext` to `w` bits of a defined word
narrower than `w` (each defined word at the depth below), or an integer operation with no flag at
width `w` on two defined words of width `w` at the depth below that `Kernel.binOk` accepts; `none`
otherwise: an operand that may be `poison` (an operation with a flag such as `add nsw`, a start
register with no width, a `poison` constant, a shift by a register) has none, and so has a cast
of any other widths, which the LangRef does not define (LangRef, "'trunc' Instruction",
Arguments: the result's bit size is smaller than the value's; "'zext' Instruction" and "'sext'
Instruction", Arguments: the value's bit size is smaller than the result's). `Kernel.wordWith`'s
rules for a constant and an operation, and its cast rule with the widths compared, with the start
registers read by `ws` instead of the kernel's parameters. Its theorem is
`Kernel.loopWord_bits`. -/
def Kernel.loopWord (fuel : Nat) (ws : Nat → Option Nat) :
    Nat → List Summary → SVal → Option Nat
  | 0, _, v => match v with
    | .int w _ => some w
    | _ => none
  | d + 1, ctx, v => match v with
    | .int w _ => some w
    | _ => match Kernel.resolve fuel ctx v with
      | some (.inl r) => ws r
      | _ => match Kernel.nodeOf fuel ctx v with
        | some (ctx₁, .cast op w a) =>
          match Kernel.loopWord fuel ws d ctx₁ a with
          | some wa =>
            if op = .trunc ∧ w < wa ∨ (op = .zext ∨ op = .sext) ∧ wa < w then some w else none
          | none => none
        | some (ctx₁, .bin op fl w a b) =>
          if fl.nuw = false ∧ fl.nsw = false ∧ fl.exact = false ∧ fl.disjoint = false ∧
              Kernel.loopWord fuel ws d ctx₁ a = some w ∧
              Kernel.loopWord fuel ws d ctx₁ b = some w ∧ Kernel.binOk op w b = true then
            some w
          else none
        | _ => none

/-- **A defined word of a round has a word as its value** (the theorem of `Kernel.loopWord`), for
every fuel, widths `ws`, valuation `V` whose register `r` holds a word of width `w` when it has a
value and `ws` gives `r` the width `w` (`hws`), depth `d`, path `(l, ds, S) :: ps` whose blocks
exit without `phi`s, node position `J` and operand `v` of the path's last block that
`Kernel.loopWord` reads at width `w`: if `v` has a value on the entry valuation and the values of
the first `J` nodes of the path's last block (`Valuation.lastWith false`, `vals`), it is a word of
width `w`, not `poison`: a constant's, a start register's (`Kernel.resolve_lastWith`), an integer
cast's of a word (`intCast`), or an integer operation's with no flag on two such words
(`Kernel.binOk_intBin`), each node's operands read at the node's own position
(`Kernel.nodeOf_atSelf`). `Kernel.wordW_evalBelow`'s induction. On every valuation with that
premise, not only along a run. -/
theorem Kernel.loopWord_bits {fuel : Nat} {ws : Nat → Option Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary}
    (hws : ∀ r w, ws r = some w → ∀ u, V.regs r = some u → ∃ b : BitVec w, u = .bits w b) :
    ∀ (d : Nat) {ps : List (Nat × List Cond × Summary)} {J : Nat},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) → ∀ {v : SVal} {w : Nat} {x : Val},
      Kernel.loopWord fuel ws d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 ((V.lastWith false l S ps).2.2.nodes.take J)) = .ok x →
      ∃ b : BitVec w, x = .bits w b := by
  have hint : ∀ {V' : Valuation} {vs : List (Except Fault Val)} {k : Nat} {i : Int} {x : Val},
      (SVal.int k i).eval V' vs = .ok x → x = .bits k (BitVec.ofInt k i) := by
    intro V' vs k i x hx
    simp only [SVal.eval] at hx
    cases hx
    rfl
  intro d
  induction d with
  | zero =>
    intro ps J hx v w x h hw
    cases v with
    | int k i =>
      simp only [Kernel.loopWord, Option.some.injEq] at h
      subst h
      exact ⟨_, hint hw⟩
    | _ => simp [Kernel.loopWord] at h
  | succ d ih =>
    intro ps J hx v w x h hw
    have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
        ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
      hx b (by
        rcases List.mem_cons.1 hb with h | h
        · exact h ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (hq.subset h))
    have ht : ∀ {α : Type} (xs : List α) (j : Nat), (xs.take j).take j = xs.take j :=
      fun xs j => by rw [List.take_take, Nat.min_self]
    have hw' := SVal.eval_take_ok hw
    unfold Kernel.loopWord at h
    split at h
    · cases h
      exact ⟨_, hint hw⟩
    · split at h
      · rename_i r hres
        have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
        simp only [hres] at hr
        rw [hw'] at hr
        exact hws r w h x hr.symm
      · split at h
        · rename_i ctx₁ op w' a hnd
          split at h
          · rename_i wa ha
            split at h
            · rename_i hop
              obtain ⟨qs, j, hq, hc, -, -, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw'
              obtain ⟨y, hay, hyx⟩ := SNode.eval_cast_ok
                (ns := (V.lastWith false l S qs).2.2.nodes.take j) (by rw [ht]; exact hv')
              subst hc
              simp only [Option.some.injEq] at h
              subst h
              obtain ⟨b', rfl⟩ := ih (hxq hq) ha hay
              simp only [lanes] at hyx
              rcases hop with ⟨rfl, -⟩ | ⟨rfl | rfl, -⟩ <;> simp only [intCast] at hyx <;>
                cases hyx <;> exact ⟨_, rfl⟩
            · cases h
          · cases h
        · rename_i ctx₁ op fl w' a b hnd
          split at h
          · rename_i hc
            obtain ⟨h1, h2, h3, h4, ha, hb, hok⟩ := hc
            cases h
            obtain ⟨qs, j, hq, hc, -, -, hv'⟩ := Kernel.nodeOf_atSelf hx hnd hw'
            obtain ⟨xa, xb, hax, hbx, hxy⟩ := SNode.eval_bin_ok
              (ns := (V.lastWith false l S qs).2.2.nodes.take j) (by rw [ht]; exact hv')
            subst hc
            obtain ⟨ba, rfl⟩ := ih (hxq hq) ha hax
            obtain ⟨bb, rfl⟩ := ih (hxq hq) hb hbx
            simp only [lanes2] at hxy
            obtain ⟨v', hv1, hv2⟩ := Kernel.binOk_intBin (fl := fl) (a := ba) (b := bb) hok
              (fun k c hbk => by subst hbk; cases hint hbx; rfl)
            rw [hv1] at hxy
            cases hxy
            exact hv2 h1 h2 h3 h4
          · cases h
        · cases h

/-- **A load of a round at the counter**, for every program `P`, kernel `fn`, fuel, counted loop
`L` whose counter is a word of width `w`, base pins `bases` (start registers, each with the
buffer parameter whose base it holds), bound pins `pins` (start registers, each with a bound
whose width is that of the word its register holds), the conditions `gs` the path takes before
the load (each with the value it is taken at), the blocks `ctx` of the round to the load's (the
latest first; read at `Kernel.retHead ctx`), and a load with `!invariant.load` when `inv` of type
`t` at alignment `al` through the operand `p`, a pointer of address space `sp`: when
`Kernel.gepOf` reads `p` (`Kernel.accOf`'s checks on the space, the type, the alignment and the
`getelementptr`) as the one-index `getelementptr` of an element of `t`'s size on a base that a
base pin (`Kernel.pinOf`) or `Kernel.bufParam` reads as parameter `i`'s, at an index that
`Kernel.loopUb` bounds at depth 64 by a 64-bit bound `B` at the pins
`(L.ctr, Kernel.ctrBnd L w) :: pins` and that `Kernel.loopWord` reads as a defined word of 64
bits, the counter's register a word of width `w` and each pin's of its pin's width (an index that
may be `poison`, through an operation with a flag such as `add nsw` or a `poison` constant, is
refused): the buffer `i` read with extent `Kernel.idxCnt B` times the size, no partner. `none`
otherwise. Its theorems are `Kernel.accLoop_lt`, `Kernel.accLoop_node`, `Kernel.accLoop_word` and
`Kernel.accLoop_cell`. -/
def Kernel.accLoop (P : Program) (fn : Func) (fuel : Nat) (L : Kernel.FootLoop) (w : Nat)
    (bases : List (Nat × Nat)) (pins : List (Nat × Kernel.IdxBnd))
    (gs : List (List Summary × SVal × Bool)) (ctx : List Summary) (inv : Bool) (t : Ty)
    (sp : Nat) (al : Option Nat) (p : SVal) : Option Kernel.FootBuf := do
  let (ctx₁, _, _, base, idx, _, size, a) ← Kernel.gepOf P fn fuel (Kernel.retHead ctx) t sp al p
  let i ← (Kernel.pinOf fuel bases ctx₁ base).or (Kernel.bufParam P.layout fn fuel ctx₁ base)
  let B ← Kernel.loopUb P fn fuel ((L.ctr, Kernel.ctrBnd L w) :: pins) gs 64 ctx₁ idx
  guard (B.width = 64)
  guard (Kernel.loopWord fuel
    (fun r => if r = L.ctr then some w else (pins.lookup r).map (·.width)) 64 ctx₁ idx = some 64)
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
64-bit word whose value is below `cnt` at `args`: a bound on an index already evaluated to a
word (a premise; `Kernel.accLoop_word` concludes that a value of it is one). These are the premises
of `Kernel.Foot.Pre.gep_node` but the base's value. For every program, kernel and valuation, at
`Valuation.lastWith false`; at either flag, `Kernel.accLoop_lt_with`. -/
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
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.guard_eq_some',
    Option.some.injEq] at h
  obtain ⟨⟨ctx₁, glbl, gpc, base, idx, src, size, a⟩, hgp, i, -, B, hB, -, hw, -, -, rfl⟩ := h
  obtain ⟨-, hsp0, hsp1, hn, ⟨res, fl, pv, ix, md, hst⟩, rfl, h0, -, hsz, -⟩ :=
    Kernel.gepOf_some hgp
  simp only [Kernel.Extent.eval, hsp1] at hfit
  have hlt : (Kernel.idxCnt B).eval args < 2 ^ 64 :=
    Nat.lt_of_le_of_lt (Nat.le_mul_of_pos_right _ h0) hfit
  obtain ⟨hok, hcnt⟩ := Kernel.idxCnt_eval hlt
  refine ⟨ctx₁, glbl, gpc, base, idx, Kernel.idxCnt B, res, fl, src, pv, ix, md, hn, hst,
    by rw [hsz], hsz ▸ h0, hsp0, hsp1, ?_⟩
  intro qs hq hctx w' b hev
  have hB' : Kernel.loopUb P fn fuel ((L.ctr, Kernel.ctrBnd L w) :: pins) gs 64
      (((l, ds, S) :: qs).map (·.2.2)).reverse idx = some B := by
    rw [hctx]; exact hB
  obtain ⟨hw', hle, -⟩ :=
    Kernel.loopUb_holds hx hP hfn hreg hg hpin' 64 hq hB' hok hev w' b rfl
  exact ⟨hw'.trans hw, by omega⟩

/-- **A round's `getelementptr` at the counter is a pointer into its buffer's block below its
extent**, for every program `P`, kernel `fn`, fuel, counted loop `L`, width `w`, pins, guards
`gs`, context `ctx` and load that `Kernel.accLoop` reads as the access `e`, under
`Kernel.accLoop_lt`'s premises on the valuation `V` and the path (`hx`, `hP`, `hfn`, `hreg`, `hg`,
`hpin`, the counter's word `i` below `L.trip` at `args`: `hi`, `hit`), and for every footprint `F`
whose precondition the arguments `args` and memory `m` meet (`hF : F.Pre fn P.layout args m`) with
a buffer `e'` that covers `e` (`he`, `hcv`: `Kernel.FootBuf.Covers`, so the two have one
parameter, extent and space; `e' = e` by `Kernel.FootBuf.Covers.refl`): `e`'s parameter names a
block `c` (`Kernel.argBlock`), and the
load's pointer is, at `Kernel.retHead ctx`, the node of the `getelementptr` at position `gpc` of
block `glbl`, whose statement there (`Func.stmtAt`) is a one-index `getelementptr` of source type
`src` on a pointer of `e`'s space, with base `base` and index `idx`, such that at the last block
of every prefix `qs` of the path whose context is the `getelementptr`'s, at that block's entry
valuation `V'` (`Valuation.lastWith false`) and node values `vs` (`vals`): when `idx` has already
evaluated there to a word `b` (a premise, which `Kernel.accLoop_cell` discharges by
`Kernel.accLoop_word`), it is a 64-bit word and its value times `src`'s size (the byte offset) is
below `e`'s extent at `args`, and when also `base` is `c`'s pointer at offset 0 and `m` has `V'`'s
memory's shape at `c` (both premises), the node's value is the pointer into `c` at that byte
offset (`Kernel.Foot.Pre.gep_node`; `F.Pre`'s `nowrap` gives the extent below `2 ^ 63`). A
`getelementptr` computes an address and performs no load: this is the load's address, not the
load. For every program, kernel and valuation, at `Valuation.lastWith false` (at either flag,
`Kernel.accLoop_node_with`); the base's value and the memory's shape are premises, which layer 6
discharges from the path into the loop. -/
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
    {F : Kernel.Foot} {m : Mem} (hF : F.Pre fn P.layout args m) {e' : Kernel.FootBuf}
    (he : e' ∈ F.bufs) (hcv : e.Covers e') :
    ∃ c ctx₁ glbl gpc base idx res fl src pv ix md, Kernel.argBlock fn args e.param = some c ∧
      Kernel.nodeOf fuel (Kernel.retHead ctx) p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩ ∧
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
  obtain ⟨hpa, hex', -, hsp', -⟩ := hcv
  obtain ⟨c, hc', hnw, -⟩ := hF.nowrap e' he
  have hc : Kernel.argBlock fn args e.param = some c := by rw [← hpa]; exact hc'
  rw [hex', hsp'] at hnw
  have hfit : e.extent.eval args < 2 ^ (P.layout.ptr e.space).1 :=
    lt_of_lt_of_le hnw (Nat.pow_le_pow_right (by norm_num) (Nat.sub_le _ _))
  obtain ⟨ctx₁, glbl, gpc, base, idx, cnt, res, fl, src, pv, ix, md, hn, hst, hex, hs, hsp, hw,
    hidx⟩ := Kernel.accLoop_lt h hx hP hfn hreg hg hpin hi hit hfit
  rw [hex, hw] at hnw
  simp only [Kernel.Extent.eval] at hnw
  have hc63 : cnt.eval args < 2 ^ 63 := lt_of_le_of_lt (Nat.le_mul_of_pos_right _ hs) hnw
  refine ⟨c, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hc, hn, hst,
    fun qs hq hctx w' b hev => ?_⟩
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
    exact Kernel.Foot.Pre.gep_node hF he (hex'.trans hex) hs (by rw [hsp']; exact hsp)
      (by rw [hsp']; exact le_of_eq hw.symm) hlt (lt_trans hlt hc63) (hfn₁.trans hfn)
      (by rw [hk₁]; exact hP) (by rw [hsp']; exact hst) hev' hc' hb hM

-- `Kernel.accLoop_node`'s 0cdefccf form, at a buffer of the footprint itself: the one above at
-- `Kernel.FootBuf.Covers.refl`.
example {P : Program} {fn : Func} {fuel : Nat} {L : Kernel.FootLoop} {w : Nat}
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
    ∃ c ctx₁ glbl gpc base idx res fl src pv ix md, Kernel.argBlock fn args e.param = some c ∧
      Kernel.nodeOf fuel (Kernel.retHead ctx) p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩ ∧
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
                .ok (.ptr ⟨c, ((b.toNat * P.layout.size src : Nat) : Int)⟩)) :=
  Kernel.accLoop_node h hx hP hfn hreg hg hpin hi hit hF he (.refl e)

-- `Kernel.accLoop_node`'s 23a32a03 form, with no statement of the `getelementptr`: from the
-- one above.
example {P : Program} {fn : Func} {fuel : Nat} {L : Kernel.FootLoop} {w : Nat}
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
  obtain ⟨c, ctx₁, glbl, gpc, base, idx, -, -, src, -, -, -, hc, hn, -, hq⟩ :=
    Kernel.accLoop_node h hx hP hfn hreg hg hpin hi hit hF he (.refl e)
  exact ⟨c, ctx₁, glbl, gpc, base, idx, src, hc, hn, hq⟩

/-- **A round's index at the counter is a 64-bit word**, for every program `P`, kernel `fn`,
fuel, counted loop `L`, width `w`, pins, guards, context `ctx` and load that `Kernel.accLoop`
reads as the access `e`, valuation `V` (the path's start: at a round, the round's start at the
header) and path `(l, ds, S) :: ps` whose blocks exit without `phi`s, when the counter's register
holds in `V` a word of width `w` (`hi`) and each pin's register holds a word of its pin's width
when it has a value (`hpw`, which `hpin` does not give: `Kernel.IdxBnd.Holds` asks nothing of a
value that is no word, `poison` among them): for the `getelementptr` node
`SNode.gep glbl gpc base idx` of the load's pointer at `Kernel.retHead ctx` (`hn`) and every
prefix `qs` of the path whose context is the node's (`hq`, `hctx`), a value `x` of `idx` at the
last block of `(l, ds, S) :: qs` (its entry valuation and node values) is a 64-bit word, not
`poison` (`Kernel.loopWord_bits` at the reader's check). That `idx` has a value is a premise (an
operand with no value is a fault, which no load follows). For every program, kernel and
valuation. -/
theorem Kernel.accLoop_word {P : Program} {fn : Func} {fuel : Nat} {L : Kernel.FootLoop}
    {w : Nat} {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)}
    {gs : List (List Summary × SVal × Bool)} {ctx : List Summary} {inv : Bool} {t : Ty}
    {sp : Nat} {al : Option Nat} {p : SVal} {e : Kernel.FootBuf}
    (h : Kernel.accLoop P fn fuel L w bases pins gs ctx inv t sp al p = some e)
    {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    {i : BitVec w} (hi : V.regs L.ctr = some (.bits w i))
    (hpw : ∀ r B, pins.lookup r = some B → ∀ u, V.regs r = some u →
      ∃ b : BitVec B.width, u = .bits B.width b)
    {ctx₁ : List Summary} {glbl gpc : Nat} {base idx : SVal}
    (hn : Kernel.nodeOf fuel (Kernel.retHead ctx) p = some (ctx₁, .gep glbl gpc base idx))
    {qs : List (Nat × List Cond × Summary)} (hq : qs <+: ps)
    (hctx : (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx₁) {x : Val}
    (hev : idx.eval (V.lastWith false l S qs).1
      (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok x) :
    ∃ b : BitVec 64, x = .bits 64 b := by
  unfold Kernel.accLoop at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.guard_eq_some',
    Option.some.injEq] at h
  obtain ⟨⟨ctx₂, glbl₂, gpc₂, base₂, idx₂, src, size, a⟩, hgp, i', -, B, -, -, -, -, hwd, -⟩ := h
  obtain ⟨-, -, -, hn₂, -⟩ := Kernel.gepOf_some hgp
  rw [hn] at hn₂
  simp only [Option.some.injEq, Prod.mk.injEq, SNode.gep.injEq] at hn₂
  obtain ⟨rfl, rfl, rfl, rfl, rfl⟩ := hn₂
  subst hctx
  have hxq : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  have hws : ∀ r w', (if r = L.ctr then some w else (pins.lookup r).map (·.width)) = some w' →
      ∀ u, V.regs r = some u → ∃ b : BitVec w', u = .bits w' b := by
    intro r w' hl u hu
    split_ifs at hl with hr
    · subst hr
      cases hl
      rw [hi] at hu
      cases hu
      exact ⟨i, rfl⟩
    · obtain ⟨B, hB, rfl⟩ := Option.map_eq_some_iff.1 hl
      exact hpw r B hB u hu
  exact Kernel.loopWord_bits hws 64 (J := (V.lastWith false l S qs).2.2.nodes.length) hxq hwd
    (by rw [List.take_length]; exact hev)

/-- **A round's `getelementptr` at the counter, from the index's value**:
`Kernel.accLoop_node` with its premise that the index is a word discharged by
`Kernel.accLoop_word`, under `Kernel.accLoop_node`'s premises and `hpw` (each pin's register
holds a word of its pin's width when it has a value): `e`'s parameter names a block `c`
(`Kernel.argBlock`), the load's pointer is, at `Kernel.retHead ctx`, the node of the
`getelementptr` at position `gpc` of block `glbl`, whose statement there is a one-index
`getelementptr` of source type `src` on a pointer of `e`'s space, on `base` at `idx`, and at the
last block of every prefix `qs` of the path whose context is the node's, every value `x` of `idx`
there is a 64-bit word `b` whose value times `src`'s size is below `e`'s extent at `args`, and
when also `base` is `c`'s pointer at offset 0 and `m` has the shape of that block's entry
memory at `c` (both premises), the node's value is the pointer into `c` at that byte offset. A
`getelementptr` computes an address and performs no load: this is the load's address. For every
program, kernel and valuation. -/
theorem Kernel.accLoop_cell {P : Program} {fn : Func} {fuel : Nat} {L : Kernel.FootLoop} {w : Nat}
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
    (hpw : ∀ r B, pins.lookup r = some B → ∀ u, V.regs r = some u →
      ∃ b : BitVec B.width, u = .bits B.width b)
    {i : BitVec w} (hi : V.regs L.ctr = some (.bits w i)) (hit : i.toNat < L.trip.eval args)
    {F : Kernel.Foot} {m : Mem} (hF : F.Pre fn P.layout args m) {e' : Kernel.FootBuf}
    (he : e' ∈ F.bufs) (hcv : e.Covers e') :
    ∃ c ctx₁ glbl gpc base idx res fl src pv ix md, Kernel.argBlock fn args e.param = some c ∧
      Kernel.nodeOf fuel (Kernel.retHead ctx) p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩ ∧
      ∀ qs, qs <+: ps → (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx₁ →
        ∀ x, idx.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok x →
          ∃ b : BitVec 64, x = .bits 64 b ∧ b.toNat * P.layout.size src < e.extent.eval args ∧
          (base.eval (V.lastWith false l S qs).1
              (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
                .ok (.ptr ⟨c, 0⟩) →
            m.SameShape (· = c) (V.lastWith false l S qs).1.mem →
            (SNode.gep glbl gpc base idx).eval (V.lastWith false l S qs).1
              (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
                .ok (.ptr ⟨c, ((b.toNat * P.layout.size src : Nat) : Int)⟩)) := by
  obtain ⟨c, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hc, hn, hst, hnode⟩ :=
    Kernel.accLoop_node h hx hP hfn hreg hg hpin hi hit hF he hcv
  refine ⟨c, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hc, hn, hst,
    fun qs hq hctx x hev => ?_⟩
  obtain ⟨b, rfl⟩ := Kernel.accLoop_word h hx hi hpw hn hq hctx hev
  obtain ⟨-, hlt, hgep⟩ := hnode qs hq hctx 64 b hev
  exact ⟨b, rfl, hlt, hgep⟩

-- `Kernel.accLoop_cell`'s 0cdefccf form, at a buffer of the footprint itself: the one above at
-- `Kernel.FootBuf.Covers.refl`.
example {P : Program} {fn : Func} {fuel : Nat} {L : Kernel.FootLoop} {w : Nat}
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
    (hpw : ∀ r B, pins.lookup r = some B → ∀ u, V.regs r = some u →
      ∃ b : BitVec B.width, u = .bits B.width b)
    {i : BitVec w} (hi : V.regs L.ctr = some (.bits w i)) (hit : i.toNat < L.trip.eval args)
    {F : Kernel.Foot} {m : Mem} (hF : F.Pre fn P.layout args m) (he : e ∈ F.bufs) :
    ∃ c ctx₁ glbl gpc base idx res fl src pv ix md, Kernel.argBlock fn args e.param = some c ∧
      Kernel.nodeOf fuel (Kernel.retHead ctx) p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩ ∧
      ∀ qs, qs <+: ps → (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx₁ →
        ∀ x, idx.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok x →
          ∃ b : BitVec 64, x = .bits 64 b ∧ b.toNat * P.layout.size src < e.extent.eval args ∧
          (base.eval (V.lastWith false l S qs).1
              (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
                .ok (.ptr ⟨c, 0⟩) →
            m.SameShape (· = c) (V.lastWith false l S qs).1.mem →
            (SNode.gep glbl gpc base idx).eval (V.lastWith false l S qs).1
              (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
                .ok (.ptr ⟨c, ((b.toNat * P.layout.size src : Nat) : Int)⟩)) :=
  Kernel.accLoop_cell h hx hP hfn hreg hg hpin hpw hi hit hF he (.refl e)

/-- **The flag does not change the last block's entry when every block of the path but its last
records no `fmul contract` product**: for every valuation `V`, label `l`, conditions `ds`,
summary `S` and path `ps` such that every block of the path `(l, ds, S) :: ps` but its last
records no `fmul contract` product (`h`: `pathNoProds` of the path's `dropLast`, which holds by
`rfl` on a path of one block), every prefix `qs` of `ps` and every flag `contract`,
`V.lastWith contract l S qs = V.lastWith false l S qs`: the flag changes only the operands each
block exit leaves (`Valuation.intoWith_noProds`), and the last block is entered, not left. Its
last block's own products are allowed, which `Valuation.lastWith_noProds` (on every block) does
not allow. -/
theorem Kernel.lastWith_flag : ∀ {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps qs : List (Nat × List Cond × Summary)},
      pathNoProds ((l, ds, S) :: ps).dropLast = true → qs <+: ps → ∀ contract,
        V.lastWith contract l S qs = V.lastWith false l S qs
  | _, _, _, _, _, [], _, _, _ => rfl
  | _, _, _, _, [], _ :: _, _, hq, _ => absurd (List.prefix_nil.1 hq) (List.cons_ne_nil _ _)
  | V, l, ds, S, b :: ps, (l', ds', S') :: qs, h, hq, contract => by
    obtain ⟨rfl, hq₁⟩ := List.cons_prefix_cons.1 hq
    simp only [List.dropLast_cons_cons, pathNoProds, List.all_cons, Bool.and_eq_true] at h
    cases contract
    · rfl
    simp only [Valuation.lastWith]
    rw [Valuation.intoWith_noProds h.1]
    exact Kernel.lastWith_flag (l := l') (ds := ds') (S := S') h.2 hq₁ true

example : ∀ {V : Valuation} {l : Nat} {S : Summary}
    {ps qs : List (Nat × List Cond × Summary)}, S.noProds = true →
      pathNoProds ps.dropLast = true → qs <+: ps → ∀ contract,
        V.lastWith contract l S qs = V.lastWith false l S qs := by
  intro V l S ps qs hS h hq contract
  refine Kernel.lastWith_flag (ds := []) ?_ hq contract
  cases ps with
  | nil => rfl
  | cons b ps =>
    simpa only [List.dropLast_cons_cons, pathNoProds, List.all_cons, hS, Bool.true_and] using h

/-- **The flag agrees with the flag off along a path**: for flag `c`, valuation `V`, label `l`,
summary `S` and path `ps`, at the last block of every prefix `qs` of `ps`, every operand and every
`getelementptr` node has the same value at its entry valuation and node values with the flag
`c` as with the flag off (`Valuation.lastWith`), and so has the entry memory. -/
def Kernel.FlagAgrees (c : Bool) (V : Valuation) (l : Nat) (S : Summary)
    (ps : List (Nat × List Cond × Summary)) : Prop :=
  ∀ qs, qs <+: ps →
    (∀ v : SVal, v.eval (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) =
      v.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)) ∧
    (∀ g gpc a b, (SNode.gep g gpc a b).eval (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) =
      (SNode.gep g gpc a b).eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)) ∧
    (V.lastWith c l S qs).1.mem = (V.lastWith false l S qs).1.mem

/-- **The flag agrees when no block but the last records a product**: for every flag `c`,
valuation `V`, label `l`, conditions `ds`, summary `S` and path `ps` such that every block of
`(l, ds, S) :: ps` but its last records no `fmul contract` product (`pathNoProds` of its
`dropLast`, true by `rfl` on a path of one block), `Kernel.FlagAgrees c V l S ps`: the entry
valuations are the same (`Kernel.lastWith_flag`). -/
theorem Kernel.flagAgrees_noProds {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (h : pathNoProds ((l, ds, S) :: ps).dropLast = true) : Kernel.FlagAgrees c V l S ps := by
  intro qs hq
  rw [Kernel.lastWith_flag h hq c]
  exact ⟨fun _ => rfl, fun _ _ _ _ => rfl, rfl⟩

/-- **`Kernel.accLoop_lt` at every flag**, on a path where the flag agrees with the flag off
(`hA`: `Kernel.FlagAgrees`; `Kernel.flagAgrees_noProds` gives it when every block of the path
but its last records no `fmul contract` product, by `rfl` on a path of one block): under
`Kernel.accLoop_lt`'s premises with the guards taken at `Valuation.lastWith contract` (`hg`), at
the last block of every prefix of the path whose context is the `getelementptr`'s, every word
value of `idx` at that block's entry valuation with the flag `contract` and node values is a
64-bit word whose value is below `cnt` at `args`. For every flag, program, kernel and
valuation. -/
theorem Kernel.accLoop_lt_with {P : Program} {fn : Func} {fuel : Nat} {L : Kernel.FootLoop}
    {w : Nat} {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)}
    {gs : List (List Summary × SVal × Bool)} {ctx : List Summary} {inv : Bool} {t : Ty}
    {sp : Nat} {al : Option Nat} {p : SVal} {e : Kernel.FootBuf}
    (h : Kernel.accLoop P fn fuel L w bases pins gs ctx inv t sp al p = some e)
    (contract : Bool) {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hA : Kernel.FlagAgrees contract V l S ps)
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith contract l S ps₁).1
        (vals (V.lastWith contract l S ps₁).1 (V.lastWith contract l S ps₁).2.2.nodes) =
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
        ∀ w' (b : BitVec w'), idx.eval (V.lastWith contract l S qs).1
          (vals (V.lastWith contract l S qs).1 (V.lastWith contract l S qs).2.2.nodes) =
            .ok (.bits w' b) →
          w' = 64 ∧ b.toNat < cnt.eval args := by
  have hg' : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2 := by
    intro g hgm
    obtain ⟨ps₁, hp, h1, w, c, hev, hb⟩ := hg g hgm
    rw [(hA _ hp).1] at hev
    exact ⟨ps₁, hp, h1, w, c, hev, hb⟩
  obtain ⟨ctx₁, glbl, gpc, base, idx, cnt, res, fl, src, pv, ix, md, hn, hst, hex, hs, hsp, hw,
    hidx⟩ := Kernel.accLoop_lt h hx hP hfn hreg hg' hpin hi hit hfit
  refine ⟨ctx₁, glbl, gpc, base, idx, cnt, res, fl, src, pv, ix, md, hn, hst, hex, hs, hsp, hw,
    fun qs hq hctx w' b hev => hidx qs hq hctx w' b ?_⟩
  rwa [(hA _ hq).1] at hev

example {P : Program} {fn : Func} {fuel : Nat} {L : Kernel.FootLoop}
    {w : Nat} {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)}
    {gs : List (List Summary × SVal × Bool)} {ctx : List Summary} {inv : Bool} {t : Ty}
    {sp : Nat} {al : Option Nat} {p : SVal} {e : Kernel.FootBuf}
    (h : Kernel.accLoop P fn fuel L w bases pins gs ctx inv t sp al p = some e)
    (contract : Bool) {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hS : S.noProds = true) (hnp : pathNoProds ps.dropLast = true)
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith contract l S ps₁).1
        (vals (V.lastWith contract l S ps₁).1 (V.lastWith contract l S ps₁).2.2.nodes) =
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
        ∀ w' (b : BitVec w'), idx.eval (V.lastWith contract l S qs).1
          (vals (V.lastWith contract l S qs).1 (V.lastWith contract l S qs).2.2.nodes) =
            .ok (.bits w' b) →
          w' = 64 ∧ b.toNat < cnt.eval args := by
  refine Kernel.accLoop_lt_with h contract (Kernel.flagAgrees_noProds (ds := ds) ?_) hx hP hfn hreg
    hg hpin hi hit hfit
  cases ps with
  | nil => rfl
  | cons b ps =>
    simpa only [List.dropLast_cons_cons, pathNoProds, List.all_cons, hS, Bool.true_and] using hnp

/-- **`Kernel.accLoop_node` at every flag**, on a path where the flag agrees with the flag off
(`hA`: `Kernel.FlagAgrees`; `Kernel.flagAgrees_noProds` gives it when every block of the path
but its last records no `fmul contract` product, by `rfl` on a path of one block): under
`Kernel.accLoop_node`'s premises with the guards taken at `Valuation.lastWith contract` (`hg`),
its conclusion at the entry valuation with the flag `contract` of the last block of every prefix
of the path whose context is the `getelementptr`'s: a word value of `idx` there is a 64-bit word
whose value times `src`'s size is below `e`'s extent, and with the base and the memory's shape
premised, the node's value is the pointer into the parameter's block at that byte offset. A
`getelementptr` computes an address and performs no load. For every flag, program, kernel and
valuation. -/
theorem Kernel.accLoop_node_with {P : Program} {fn : Func} {fuel : Nat} {L : Kernel.FootLoop}
    {w : Nat} {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)}
    {gs : List (List Summary × SVal × Bool)} {ctx : List Summary} {inv : Bool} {t : Ty}
    {sp : Nat} {al : Option Nat} {p : SVal} {e : Kernel.FootBuf}
    (h : Kernel.accLoop P fn fuel L w bases pins gs ctx inv t sp al p = some e)
    (contract : Bool) {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hA : Kernel.FlagAgrees contract V l S ps)
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith contract l S ps₁).1
        (vals (V.lastWith contract l S ps₁).1 (V.lastWith contract l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpin : ∀ r B, pins.lookup r = some B → ∀ u, V.regs r = some u → B.Ok args →
      B.Holds args u)
    {i : BitVec w} (hi : V.regs L.ctr = some (.bits w i)) (hit : i.toNat < L.trip.eval args)
    {F : Kernel.Foot} {m : Mem} (hF : F.Pre fn P.layout args m) (he : e ∈ F.bufs) :
    ∃ c ctx₁ glbl gpc base idx res fl src pv ix md, Kernel.argBlock fn args e.param = some c ∧
      Kernel.nodeOf fuel (Kernel.retHead ctx) p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩ ∧
      ∀ qs, qs <+: ps → (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx₁ →
        ∀ w' (b : BitVec w'), idx.eval (V.lastWith contract l S qs).1
          (vals (V.lastWith contract l S qs).1 (V.lastWith contract l S qs).2.2.nodes) =
            .ok (.bits w' b) →
          w' = 64 ∧ b.toNat * P.layout.size src < e.extent.eval args ∧
          (base.eval (V.lastWith contract l S qs).1
              (vals (V.lastWith contract l S qs).1 (V.lastWith contract l S qs).2.2.nodes) =
                .ok (.ptr ⟨c, 0⟩) →
            m.SameShape (· = c) (V.lastWith contract l S qs).1.mem →
            (SNode.gep glbl gpc base idx).eval (V.lastWith contract l S qs).1
              (vals (V.lastWith contract l S qs).1 (V.lastWith contract l S qs).2.2.nodes) =
                .ok (.ptr ⟨c, ((b.toNat * P.layout.size src : Nat) : Int)⟩)) := by
  have hg' : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith false l S ps₁).1
        (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2 := by
    intro g hgm
    obtain ⟨ps₁, hp, h1, w, c, hev, hb⟩ := hg g hgm
    rw [(hA _ hp).1] at hev
    exact ⟨ps₁, hp, h1, w, c, hev, hb⟩
  obtain ⟨c, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hc, hn, hst, hq⟩ :=
    Kernel.accLoop_node h hx hP hfn hreg hg' hpin hi hit hF he (.refl e)
  refine ⟨c, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, hc, hn, hst,
    fun qs hq' hctx w' b hev => ?_⟩
  obtain ⟨hv, hgep, hm⟩ := hA qs hq'
  rw [hv] at hev
  rw [hv, hm, hgep]
  exact hq qs hq' hctx w' b hev

example {P : Program} {fn : Func} {fuel : Nat} {L : Kernel.FootLoop}
    {w : Nat} {bases : List (Nat × Nat)} {pins : List (Nat × Kernel.IdxBnd)}
    {gs : List (List Summary × SVal × Bool)} {ctx : List Summary} {inv : Bool} {t : Ty}
    {sp : Nat} {al : Option Nat} {p : SVal} {e : Kernel.FootBuf}
    (h : Kernel.accLoop P fn fuel L w bases pins gs ctx inv t sp al p = some e)
    (contract : Bool) {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} {args : List Val}
    (hS : S.noProds = true) (hnp : pathNoProds ps.dropLast = true)
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hreg : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), V.regs r = some (.bits w' b) → args[q]? = some (.bits w' b) ∧ w' = w)
    (hg : ∀ g ∈ gs, ∃ ps₁, ps₁ <+: ps ∧ g.1 = (((l, ds, S) :: ps₁).map (·.2.2)).reverse ∧
      ∃ w, ∃ c : BitVec w, g.2.1.eval (V.lastWith contract l S ps₁).1
        (vals (V.lastWith contract l S ps₁).1 (V.lastWith contract l S ps₁).2.2.nodes) =
          .ok (.bits w c) ∧ c.getLsbD 0 = g.2.2)
    (hpin : ∀ r B, pins.lookup r = some B → ∀ u, V.regs r = some u → B.Ok args →
      B.Holds args u)
    {i : BitVec w} (hi : V.regs L.ctr = some (.bits w i)) (hit : i.toNat < L.trip.eval args)
    {F : Kernel.Foot} {m : Mem} (hF : F.Pre fn P.layout args m) (he : e ∈ F.bufs) :
    ∃ c ctx₁ glbl gpc base idx res fl src pv ix md, Kernel.argBlock fn args e.param = some c ∧
      Kernel.nodeOf fuel (Kernel.retHead ctx) p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩ ∧
      ∀ qs, qs <+: ps → (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx₁ →
        ∀ w' (b : BitVec w'), idx.eval (V.lastWith contract l S qs).1
          (vals (V.lastWith contract l S qs).1 (V.lastWith contract l S qs).2.2.nodes) =
            .ok (.bits w' b) →
          w' = 64 ∧ b.toNat * P.layout.size src < e.extent.eval args ∧
          (base.eval (V.lastWith contract l S qs).1
              (vals (V.lastWith contract l S qs).1 (V.lastWith contract l S qs).2.2.nodes) =
                .ok (.ptr ⟨c, 0⟩) →
            m.SameShape (· = c) (V.lastWith contract l S qs).1.mem →
            (SNode.gep glbl gpc base idx).eval (V.lastWith contract l S qs).1
              (vals (V.lastWith contract l S qs).1 (V.lastWith contract l S qs).2.2.nodes) =
                .ok (.ptr ⟨c, ((b.toNat * P.layout.size src : Nat) : Int)⟩)) := by
  refine Kernel.accLoop_node_with h contract (Kernel.flagAgrees_noProds (ds := ds) ?_) hx hP hfn
    hreg hg hpin hi hit hF he
  cases ps with
  | nil => rfl
  | cons b ps =>
    simpa only [List.dropLast_cons_cons, pathNoProds, List.all_cons, hS, Bool.true_and] using hnp

end MojoProof.Sym
