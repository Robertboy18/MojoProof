import MojoProof.Kernels.FootLoopFoot
import MojoProof.Kernels.FootHold
import MojoProof.Kernels.FootLoopRun

/-!
# A counted loop's bound and its header's `phi`s on the path in, from the reader

`Kernel.LoopRun` (MojoProof/Kernels/FootLoopRun.lean) asks, in its field `bound`, that the header's
bound have a word value at the head of the loop after the path into it (`Kernel.BoundAt`). This
file proves it from what `Kernel.loopOf` reads, for every program, kernel, flag, valuation and
argument list the parameters' registers hold, on a path into the loop whose blocks before its last
enter no block with `phi`s (`Kernel.flat`) and whose blocks read only nodes before them
(`Kernel.ordered`, a test of the path's summaries alone):

* `Kernel.nodeEval_take`: in an ordered block a node's value on the nodes before it is its value
  on the whole table (`Kernel.vals_ordered`);
* `Kernel.tripWord_word`, `Kernel.tripOf_word`: an operand that `Kernel.tripWord` or
  `Kernel.tripOf` reads at width `w₀` has, by `Kernel.ResAt`, a word of `w₀` bits: one case per
  branch, as `Kernel.tripWord_res` and `Kernel.tripOf_res` read its value (the parameter's word,
  its `sext` or `zext`, `llvm.smax` of such a word and the literal 0 of width `w₀`, a literal of
  width `w₀`);
* `Kernel.loopOf_bound`: `Kernel.BoundAt` at the head after the path into the loop.

The field `phis` (the header's `phi`s on the path's last edge, `Kernel.PhisOn`), at every valuation,
when the `phi`s take literals from the path's last block (`Kernel.inPhis`, a test of the kernel and
the chain alone): `Kernel.litOp`, `Kernel.evalV_litOp`, `Kernel.evalOps_lit`, `Kernel.phisOn_lit`.

The field `edge` (`EdgeWith`) from the walk of the path in alone when its last exit goes to the
header whatever the values (`Kernel.exitTo`): `Kernel.exitTo_dest`, `Kernel.edgeWith_of_walk`. The
walk is not proved: a thread whose guard leaves the path before the loop does not walk it.

In the field `rounds`, the edges between the round's blocks and the back edge, at a loop path of
one block after the header whose last exit goes to the header whatever the values
(`Kernel.roundEdges`); the back edge's `phi`s from the latch's obligations, when each operand is a
literal or a register the latch sets to an entry its obligations evaluate (`Kernel.backOp`,
`Kernel.backPhis`, `Kernel.evalV_backOp`, `Kernel.evalOps_back`, `Kernel.backPhis_on`). Not proved
here: the round's guards (`PathGuard`), which give the latch's obligations.

The field `exit` (`RetWith` at the path out) from the walk of the path out and the property at its
last block's entry memory, when that block has no effects and returns (`Kernel.retEnd`,
`Kernel.retWith_of_walk`).

`Kernel.loopDec` decides these pieces' tests together, and `Kernel.loopRun_of` gives
`Kernel.LoopRun` from them and what remains: the walk of the path in, each round's guards and its
last block's obligations, the fields `effsIn` and `effsRound`, and the walk of the path out with
the invariant at its last block's entry memory. No kernel's remaining pieces are proved here.

`Kernel.tripOf` reads a literal, and the literal 0 of `llvm.smax`, at the comparison's width only:
a literal of another width has a word of that width, and `llvm.smax` faults on two widths.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **In an ordered path, a node's value on the nodes before it is its value on its whole
table**, for every flag `c`, valuation `V`, path `(l, ds, S) :: ps` whose blocks' summaries
`Kernel.ordered` accepts, prefix `qs` of `ps` and node `nd` at `j` of the table of the last block
of `(l, ds, S) :: qs` (`Valuation.lastWith`): `nd`'s value at that block's entry valuation on the
values of the nodes before `j` is its value on all of them (`Kernel.ordered_last`,
`Kernel.vals_ordered`). -/
theorem Kernel.nodeEval_take {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true)
    {qs : List (Nat × List Cond × Summary)} (hq : qs <+: ps) {j : Nat} {nd : SNode}
    (hj : (V.lastWith c l S qs).2.2.nodes[j]? = some nd) :
    nd.eval (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 ((V.lastWith c l S qs).2.2.nodes.take j)) =
      nd.eval (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) := by
  have hO := Kernel.ordered_last c V (ds := ds) (ps := qs) fun b hb =>
    ho b (List.IsPrefix.subset ((List.prefix_cons_inj _).2 hq) hb)
  have h1 := vals_getElem? (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes j
  rw [Kernel.vals_ordered hO hj, hj, Option.map_some] at h1
  exact (Option.some.inj h1).symm

/-- **An operand `Kernel.tripWord` reads is a word**, for every flag, kernel `fn`, valuation `V`,
path `(l, ds, S) :: ps` whose blocks before the last exit without `phi`s (`hx`) and whose blocks
read only nodes before them (`ho`, `Kernel.ordered`), argument list `args` that the parameters'
registers hold (`hA`, as `Kernel.paramWord_res`), fuel, width `w₀`, context `ctx`, operand `b`
that `Kernel.tripWord` reads at `w₀` and value `u` of `b` by `Kernel.ResAt`: `u` is a word of
`w₀` bits. The parameter's word itself; its `sext` or `zext` to `w₀` bits, a cast of the
parameter's register (`Kernel.paramWord_res` at the node's operand, `Kernel.nodeEval_take`). -/
theorem Kernel.tripWord_word {c : Bool} {fn : Func} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    {fuel w₀ : Nat} {ctx : List Summary} {b : SVal} {trip : Kernel.Extent}
    (ht : Kernel.tripWord fn fuel w₀ ctx b = some trip) {u : Option Val}
    (hb : Kernel.ResAt V c l ds S ps fuel ctx b u) : ∃ B : BitVec w₀, u = some (.bits w₀ B) := by
  unfold Kernel.tripWord at ht
  split at ht
  · rename_i c₁ w₁ n hn
    split at ht
    · rename_i hw
      subst hw
      obtain ⟨⟨q, w⟩, hqw, -⟩ := Option.bind_eq_some_iff.1 ht
      obtain ⟨qs, j, hq, hc, hj, hu⟩ := Kernel.nodeOf_res hb hn
      have hn' := Kernel.resAt_path (c := c) (V := V) hx fuel hq n
      rw [hc] at hn'
      obtain ⟨y, -, hy⟩ := Kernel.paramWord_res hA hn' hqw
      rw [Kernel.nodeEval_take ho hq hj] at hu
      rw [hu]
      simp only [SNode.eval, Except.eq_ok_of_toOption hy, bind, Except.bind, lanes, intCast,
        pure, Except.pure, Except.toOption]
      exact ⟨_, rfl⟩
    · cases ht
  · rename_i c₁ w₁ n hn
    split at ht
    · rename_i hw
      subst hw
      obtain ⟨⟨q, w⟩, hqw, -⟩ := Option.bind_eq_some_iff.1 ht
      obtain ⟨qs, j, hq, hc, hj, hu⟩ := Kernel.nodeOf_res hb hn
      have hn' := Kernel.resAt_path (c := c) (V := V) hx fuel hq n
      rw [hc] at hn'
      obtain ⟨y, -, hy⟩ := Kernel.paramWord_res hA hn' hqw
      rw [Kernel.nodeEval_take ho hq hj] at hu
      rw [hu]
      simp only [SNode.eval, Except.eq_ok_of_toOption hy, bind, Except.bind, lanes, intCast,
        pure, Except.pure, Except.toOption]
      exact ⟨_, rfl⟩
    · cases ht
  · obtain ⟨⟨q, w⟩, hqw, ht⟩ := Option.bind_eq_some_iff.1 ht
    split at ht
    · rename_i hw
      simp only at hw
      subst hw
      obtain ⟨y, -, hy⟩ := Kernel.paramWord_res hA hb hqw
      exact ⟨y, hy⟩
    · cases ht

/-- **An operand `Kernel.tripOf` reads is a word**, for every flag, kernel `fn`, valuation `V`,
path `(l, ds, S) :: ps` whose blocks before the last exit without `phi`s (`hx`) and whose blocks
read only nodes before them (`ho`, `Kernel.ordered`), argument list `args` that the parameters'
registers hold (`hA`), fuel, width `w₀`, context `ctx`, operand `b` that `Kernel.tripOf` reads at
`w₀` and value `u` of `b` by `Kernel.ResAt`: `u` is a word of `w₀` bits. A literal of width `w₀`;
`llvm.smax` of a word of `w₀` bits (`Kernel.tripWord_word`) and the literal 0 of width `w₀`; else
`Kernel.tripWord_word` of `b`. -/
theorem Kernel.tripOf_word {c : Bool} {fn : Func} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    {fuel w₀ : Nat} {ctx : List Summary} {b : SVal} {trip : Kernel.Extent}
    (ht : Kernel.tripOf fn fuel w₀ ctx b = some trip) {u : Option Val}
    (hb : Kernel.ResAt V c l ds S ps fuel ctx b u) : ∃ B : BitVec w₀, u = some (.bits w₀ B) := by
  unfold Kernel.tripOf at ht
  split at ht
  · rename_i ctx' w' i hres
    split at ht
    · rename_i hi
      obtain ⟨rfl, -⟩ := hi
      simp only [Kernel.ResAt, hres] at hb
      obtain ⟨qs, -, -, hu⟩ := hb
      rw [hu]
      exact ⟨_, rfl⟩
    · cases ht
  · split at ht
    · rename_i c₁ x w' hn
      split at ht
      · rename_i hw
        subst hw
        obtain ⟨qs, j, hq, hc, hj, hu⟩ := Kernel.nodeOf_res hb hn
        have hxr := Kernel.resAt_path (c := c) (V := V) hx fuel hq x
        rw [hc] at hxr
        obtain ⟨Y, hY⟩ := Kernel.tripWord_word hx ho hA ht hxr
        rw [Kernel.nodeEval_take ho hq hj] at hu
        rw [hu]
        simp only [SNode.eval]
        rw [Except.eq_ok_of_toOption hY]
        simp only [SVal.eval, bind, Except.bind, intMinMax, strict2, pure, Except.pure,
          dite_true, Except.toOption]
        exact ⟨_, rfl⟩
      · cases ht
    · exact Kernel.tripWord_word hx ho hA ht hb

/-- **The header's bound is a word at the head of the loop**, for every program `P`, kernel
`fn`, flag `c` and result `(C, F)` of `Kernel.loopOf P fn c` with `L` the chain's one loop,
valuation `V` of `fn` and argument list `args` that the registers naming each integer parameter
hold in `V` (`hA`, as `Kernel.tripOf_eval`), on a path into the loop whose blocks before its last
enter no block with `phi`s (`hE`, `Kernel.flat`) and whose blocks read only nodes before them
(`ho`, `Kernel.ordered`): `Kernel.BoundAt` holds at the head of the loop after the path and its
last edge (`Valuation.roundWith`), the field `bound` of `Kernel.LoopRun`. The bound operand of
the header's comparison (`Kernel.loopOfChain_ok`) is a register no `phi` sets, whose value at the
head is its value by `Kernel.ResAt` (`Kernel.resAt_head`), or a literal; either way a word of the
comparison's width (`Kernel.tripOf_word`). -/
theorem Kernel.loopOf_bound {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {V : Valuation} (hF : V.fn = fn) (hE : Kernel.flat C.S C.E = true)
    (ho : ∀ b ∈ (C.l, C.ds, C.S) :: C.E, Kernel.ordered b.2.2 = true) {args : List Val}
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x)) :
    ∃ w B, Kernel.BoundAt L.H (Valuation.roundWith c C.l C.S C.E V) w B := by
  unfold Kernel.loopOf at hl
  rw [Except.bind_eq_ok] at hl
  obtain ⟨C', hC', hl⟩ := hl
  rw [Except.bind_eq_ok] at hl
  obtain ⟨F', hF', hl⟩ := hl
  simp only [pure, Except.pure, Except.ok.injEq, Prod.mk.injEq] at hl
  obtain ⟨rfl, rfl⟩ := hl
  clear hC'
  obtain ⟨fuel, cnd, pol, c₁, p, w₀, x, b, r, bk, trip, hb, k, st, inc, l0, r', l', v, hg, hn,
    hpol, hxk, hbk, hkept, htrip, hhb, hk, hst, hdrop, hinst, hinit, hlat, hfree, hflat, hex₁,
    hex₂, hv, hstep, rfl⟩ := Kernel.loopOfChain_ok hL hF'
  obtain ⟨j, rfl, rfl, hj⟩ := Kernel.nodeOf_one hn
  obtain ⟨d, e, hde, -⟩ := Kernel.guardOf_ok hg
  have hx := Kernel.flat_dropLast (l := C'.l) (ds := C'.ds) hE
  obtain ⟨B, hB⟩ : ∃ B : BitVec w₀,
      Kernel.boundVal (Valuation.roundWith c C'.l C'.S C'.E V) b = some (.bits w₀ B) := by
    cases b with
    | reg rb =>
      simp only [Kernel.keptBound, Bool.and_eq_true, Bool.not_eq_true'] at hkept
      exact Kernel.tripOf_word hx ho hA htrip
        (Kernel.resAt_head (c := c) (ds := C'.ds) hF hx hkept.1 L.H fuel)
    | int w' i =>
      have hres : Kernel.resolve fuel (L.H :: (((C'.l, C'.ds, C'.S) :: C'.E).map (·.2.2)).reverse)
          (.int w' i) =
          some (.inr (L.H :: (((C'.l, C'.ds, C'.S) :: C'.E).map (·.2.2)).reverse, .int w' i)) := by
        cases fuel <;> rfl
      unfold Kernel.tripOf at htrip
      rw [hres] at htrip
      simp only at htrip
      split at htrip
      · rename_i hi
        obtain ⟨rfl, -⟩ := hi
        exact ⟨_, rfl⟩
      · cases htrip
    | _ => simp [Kernel.keptBound] at hkept
  exact ⟨w₀, B, _, d, e, j, p, x, b, hde, rfl, hj, hB⟩

/-- **Whether an operand is a literal whose value no scope changes**: a natural-number integer
literal at an integer type, or a float literal that `Sem.floatLit` reads at a float type. -/
def Kernel.litOp : Ty → Value → Bool
  | .int _, .int (.ofNat _) => true
  | .fp ft, .float lit => (Sem.floatLit ft lit).toBool
  | _, _ => false

/-- **A literal operand has a value in every scope**: for every scope `s`, type `t` and operand
`v` that `Kernel.litOp` accepts, `evalV s t v` is a value (`evalV_int_ofNat`, `evalV_float`). -/
theorem Kernel.evalV_litOp (s : Scope) {t : Ty} {v : Value} (h : Kernel.litOp t v = true) :
    ∃ x, evalV s t v = .ok x := by
  unfold Kernel.litOp at h
  split at h
  · rename_i w k
    exact ⟨_, evalV_int_ofNat s w k⟩
  · rename_i ft lit
    cases hl : Sem.floatLit ft lit with
    | error e => rw [hl] at h; cases h
    | ok x => exact ⟨x, evalV_float hl⟩
  · cases h

/-- **Literal operands have values in every scope**: for every list of `phi` operands each of
which `Kernel.litOp` accepts and every scope `s`, `evalOps s` gives their values. -/
theorem Kernel.evalOps_lit : ∀ {ops : List (Option Nat × Ty × Value)},
    ops.all (fun o => Kernel.litOp o.2.1 o.2.2) = true → ∀ s, ∃ xs, evalOps s ops = .ok xs
  | [], _, _ => ⟨[], rfl⟩
  | (_, _, _) :: _, h, s => by
    rw [List.all_cons, Bool.and_eq_true] at h
    obtain ⟨x, hx⟩ := Kernel.evalV_litOp s h.1
    obtain ⟨xs, hxs⟩ := Kernel.evalOps_lit h.2 s
    exact ⟨_, evalOps_cons hx hxs⟩

/-- **Whether a loop header's `phi`s take literals from the path into the loop**: for kernel `fn`,
chain `C` and header `h`, the `phi`s at the head of `h` have operands for the edge from the path
in's last block (`phiOps`, at `Kernel.lastOf`'s label), each a literal (`Kernel.litOp`). -/
def Kernel.inPhis (fn : Func) (C : LoopChain) (h : Nat) : Bool :=
  match phiOps fn (Kernel.lastOf C.l C.S C.E).1 h with
  | some ops => ops.all fun o => Kernel.litOp o.2.1 o.2.2
  | none => false

/-- **The header's `phi`s on the path in, from the reader**, for every flag `c`, kernel `fn`,
chain `C` and header `h` that `Kernel.inPhis` accepts and every valuation `V`: `Kernel.PhisOn`
holds, the field `phis` of `Kernel.LoopRun` at `h = L.h`. The operands' block is the path's last
whatever the valuation (`Kernel.lastWith_eq`), and literals have values in every scope
(`Kernel.evalOps_lit`). -/
theorem Kernel.phisOn_lit {c : Bool} {fn : Func} {C : LoopChain} {h : Nat}
    (hp : Kernel.inPhis fn C h = true) (V : Valuation) : Kernel.PhisOn c fn h V C.l C.S C.E := by
  unfold Kernel.inPhis at hp
  split at hp
  · rename_i ops hops
    exact ⟨ops, _, by rw [Kernel.lastWith_eq]; exact hops, (Kernel.evalOps_lit hp _).choose_spec⟩
  · cases hp

/-- **Whether an exit goes to block `h` at position `p` whatever the values**: a `br h` at `p = 0`,
or a `phi` exit on a literal condition to `h` either way at `p = phiCount fn h` (a `br` into a
block with `phi`s). -/
def Kernel.exitTo (fn : Func) (h p : Nat) : Exit → Bool
  | .br d => d == h && p == 0
  | .phi (.int _ _) d e => d == h && e == h && p == phiCount fn h
  | _ => false

/-- **An exit `Kernel.exitTo` accepts goes to its block at its position**, for every kernel `fn`,
block `h`, position `p`, exit `x` it accepts, valuation `V` and node values `vs`: `x.dest V vs` is
`h` and `x.pc fn h` is `p`. -/
theorem Kernel.exitTo_dest {fn : Func} {h p : Nat} {x : Exit} (hx : Kernel.exitTo fn h p x = true)
    (V : Valuation) (vs : List (Except Fault Val)) : x.dest V vs = some h ∧ x.pc fn h = p := by
  unfold Kernel.exitTo at hx
  split at hx
  · simp only [Bool.and_eq_true, beq_iff_eq] at hx
    obtain ⟨rfl, rfl⟩ := hx
    exact ⟨rfl, rfl⟩
  · simp only [Bool.and_eq_true, beq_iff_eq] at hx
    obtain ⟨⟨rfl, rfl⟩, rfl⟩ := hx
    simp [Exit.dest, Exit.pc, SVal.eval, pure, Except.pure]
  · cases hx

/-- **The edge into the header is the walk of the path in**, for every flag `c`, kernel `fn`,
header `h`, position `p`, valuation `V` of `fn` and path `(l, ds, S) :: ps` whose last block's
exit `Kernel.exitTo fn h p` accepts (at `Kernel.lastOf`'s summary, a test of the path alone): the
walk of the path (`WalkWith`) gives `EdgeWith`, the field `edge` of `Kernel.LoopRun` at `h = L.h`
and `p = L.p` (`Kernel.lastWith_eq`, `Kernel.exitTo_dest`). The walk itself is not proved here: at
a thread whose guard leaves the path before the loop it fails. -/
theorem Kernel.edgeWith_of_walk {c : Bool} {fn : Func} {h p : Nat} {V : Valuation}
    (hF : V.fn = fn) {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : Kernel.exitTo fn h p (Kernel.lastOf l S ps).2.exit = true)
    (hw : WalkWith c V ((l, ds, S) :: ps)) : EdgeWith c h p V l ds S ps := by
  unfold EdgeWith
  rw [Kernel.lastWith_eq, hF]
  exact ⟨hw, (Kernel.exitTo_dest hx _ _).1, (Kernel.exitTo_dest hx V []).2⟩

/-- **A round's body and back edges from the reader**, for every flag `c`, kernel `fn` and loop
`L` whose loop path has at most one block after the header (`hB`) and whose last block's exit
`Kernel.exitTo fn L.h L.p` accepts (`hx`, a test of the loop alone), at every valuation `V'` of
`fn`: the edges between the round's blocks (none: no prefix of `L.B` ends past a first block) and
the back edge to the header at its position, the second and third parts of the field `rounds` of
`Kernel.LoopRun` (`Kernel.lastWith_eq`, `Kernel.exitTo_dest`). -/
theorem Kernel.roundEdges {c : Bool} {fn : Func} {L : LoopSeg} (hB : L.B.length ≤ 1)
    (hx : Kernel.exitTo fn L.h L.p (Kernel.lastOf L.h L.H L.B).2.exit = true) {V' : Valuation}
    (hF : V'.fn = fn) :
    (∀ qs y, qs ++ [y] <+: L.B → qs ≠ [] →
      (V'.lastWith c L.h L.H qs).2.2.exit.dest (V'.lastWith c L.h L.H qs).1
        (vals (V'.lastWith c L.h L.H qs).1 (V'.lastWith c L.h L.H qs).2.2.nodes) = some y.1) ∧
    ((V'.lastWith c L.h L.H L.B).2.2.exit.dest (V'.lastWith c L.h L.H L.B).1
        (vals (V'.lastWith c L.h L.H L.B).1 (V'.lastWith c L.h L.H L.B).2.2.nodes) = some L.h ∧
      (V'.lastWith c L.h L.H L.B).2.2.exit.pc V'.fn L.h = L.p) := by
  refine ⟨fun qs y hq hne => ?_, ?_⟩
  · have hl := hq.length_le
    rw [List.length_append, List.length_singleton] at hl
    exact absurd (List.eq_nil_of_length_eq_zero (by omega)) hne
  · rw [Kernel.lastWith_eq, hF]
    exact ⟨(Kernel.exitTo_dest hx _ _).1, (Kernel.exitTo_dest hx V' []).2⟩

/-- **Whether a `phi` operand has a value after a block under the block's obligations**: a literal
(`Kernel.litOp`), or a register that summary `S` sets to an entry `x` whose obligation `Cond.ok x`
is among the block's obligations `ds`. -/
def Kernel.backOp (ds : List Cond) (S : Summary) (t : Ty) (v : Value) : Bool :=
  Kernel.litOp t v || match v with
    | .loc r => match S.regs.lookup r with
      | some x => decide (Cond.ok x ∈ ds)
      | none => false
    | _ => false

/-- **An operand `Kernel.backOp` accepts has a value after the block**, for every valuation `V`
at which the block's obligations `ds` hold on summary `S`'s node values and every scope `s` whose
registers are those after the block (`regVal`): `evalV s t v` is a value (`Kernel.evalV_litOp`,
`evalV_loc`). -/
theorem Kernel.evalV_backOp {V : Valuation} {ds : List Cond} {S : Summary}
    (hd : ∀ d ∈ ds, d.Holds V (vals V S.nodes)) {s : Scope}
    (hs : s.regs = regVal V (vals V S.nodes) S.regs) {t : Ty} {v : Value}
    (h : Kernel.backOp ds S t v = true) : ∃ x, evalV s t v = .ok x := by
  unfold Kernel.backOp at h
  rcases Bool.or_eq_true_iff.1 h with h | h
  · exact Kernel.evalV_litOp s h
  · split at h
    · rename_i r
      split at h
      · rename_i x hx
        obtain ⟨y, hy⟩ := hd _ (of_decide_eq_true h)
        refine ⟨y, evalV_loc ?_⟩
        rw [hs, regVal, hx]
        simp only [hy, Except.toOption]
      · cases h
    · cases h

/-- **Operands `Kernel.backOp` accepts have values after the block**: `Kernel.evalV_backOp` for each
operand of a list. -/
theorem Kernel.evalOps_back {V : Valuation} {ds : List Cond} {S : Summary}
    (hd : ∀ d ∈ ds, d.Holds V (vals V S.nodes)) {s : Scope}
    (hs : s.regs = regVal V (vals V S.nodes) S.regs) :
    ∀ {ops : List (Option Nat × Ty × Value)},
      ops.all (fun o => Kernel.backOp ds S o.2.1 o.2.2) = true → ∃ xs, evalOps s ops = .ok xs
  | [], _ => ⟨[], rfl⟩
  | (_, _, _) :: _, h => by
    rw [List.all_cons, Bool.and_eq_true] at h
    obtain ⟨x, hx⟩ := Kernel.evalV_backOp hd hs h.1
    obtain ⟨xs, hxs⟩ := Kernel.evalOps_back hd hs h.2
    exact ⟨_, evalOps_cons hx hxs⟩

/-- **Whether a header's `phi`s take, from block `l` with obligations `ds` and summary `S`,
operands with values after it**: the `phi`s at the head of `h` of `fn` have operands for the edge
from `l` (`phiOps`), each accepted by `Kernel.backOp`. -/
def Kernel.backPhis (fn : Func) (h l : Nat) (ds : List Cond) (S : Summary) : Bool :=
  match phiOps fn l h with
  | some ops => ops.all fun o => Kernel.backOp ds S o.2.1 o.2.2
  | none => false

/-- **A round's back edge's `phi`s from its latch's obligations**, for every flag `c`, kernel
`fn`, loop `L` whose round's last block is `(l, S)` (`Kernel.lastOf`) and obligations `ds` that
`Kernel.backPhis fn L.h l ds S` accepts, and valuation `V'` at whose latch entry
(`Valuation.lastWith`) the obligations `ds` hold: `Kernel.PhisOn` at the back edge, the fourth part
of the field `rounds` of `Kernel.LoopRun` (`Kernel.lastWith_eq`, `Kernel.evalOps_back`). The
latch's obligations themselves are not proved here (they are `PathGuard`'s at the latch). -/
theorem Kernel.backPhis_on {c : Bool} {fn : Func} {L : LoopSeg} {l : Nat} {ds : List Cond}
    {S : Summary} (hl : Kernel.lastOf L.h L.H L.B = (l, S))
    (ht : Kernel.backPhis fn L.h l ds S = true) {V' : Valuation}
    (hd : ∀ d ∈ ds, d.Holds (V'.lastWith c L.h L.H L.B).1
      (vals (V'.lastWith c L.h L.H L.B).1 S.nodes)) :
    Kernel.PhisOn c fn L.h V' L.h L.H L.B := by
  have hW := Kernel.lastWith_eq c V' L.h L.H L.B
  rw [hl] at hW
  unfold Kernel.backPhis at ht
  split at ht
  · rename_i ops hops
    unfold Kernel.PhisOn
    rw [hW]
    exact ⟨ops, _, hops, (Kernel.evalOps_back hd rfl ht).choose_spec⟩
  · cases ht

/-- **Whether a path ends at a block with no effects that returns**: the last summary of the path
`(l, _, S) :: ps` (`Kernel.lastOf`) has no effects and exits by `ret`. -/
def Kernel.retEnd (l : Nat) (S : Summary) (ps : List (Nat × List Cond × Summary)) : Bool :=
  (Kernel.lastOf l S ps).2.effs.isEmpty && decide ((Kernel.lastOf l S ps).2.exit = .ret)

/-- **A run to `ret` is a walk whose last block's entry memory has the property**, for every flag
`c`, valuation `V`, property `Q` of memories and path `(l, ds, S) :: ps` that `Kernel.retEnd`
accepts: the walk of the path (`WalkWith`) and `Q` at its last block's entry memory give
`RetWith`, the form of the field `exit` of `Kernel.LoopRun` at the path out (`Kernel.lastWith_eq`;
the last block's effects are none, so its run leaves its entry memory). The walk and `Q` there
(after the blocks before it, such as a store) are not proved here. -/
theorem Kernel.retWith_of_walk {c : Bool} {V : Valuation} {Q : Mem → Prop} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (ht : Kernel.retEnd l S ps = true) (hw : WalkWith c V ((l, ds, S) :: ps))
    (hQ : Q (V.lastWith c l S ps).1.mem) : RetWith c V Q ((l, ds, S) :: ps) := by
  unfold Kernel.retEnd at ht
  rw [Bool.and_eq_true, List.isEmpty_iff, decide_eq_true_eq] at ht
  rw [RetWith, Kernel.lastWith_eq, ht.1, ht.2]
  exact ⟨hw, rfl, _, rfl, hQ⟩

/-- **Whether a counted loop's decided pieces hold**, for kernel `fn`, chain `C`, loop `L` and
obligations `ds` of its round's last block: the path into the loop enters no block with `phi`s
before its last (`Kernel.flat`) and its blocks are ordered (`Kernel.ordered`), the header's `phi`s
take literals from it (`Kernel.inPhis`) and its last exit goes to the header whatever the values
(`Kernel.exitTo`); the loop path has at most one block after the header, whose exit goes to the
header (`Kernel.exitTo`) and from which the `phi`s take operands with values under `ds`
(`Kernel.backPhis`); the path out ends at a block with no effects that returns
(`Kernel.retEnd`). -/
def Kernel.loopDec (fn : Func) (C : LoopChain) (L : LoopSeg) (ds : List Cond) : Bool :=
  Kernel.flat C.S C.E && ((C.l, C.ds, C.S) :: C.E).all (fun b => Kernel.ordered b.2.2) &&
    Kernel.inPhis fn C L.h && Kernel.exitTo fn L.h L.p (Kernel.lastOf C.l C.S C.E).2.exit &&
    decide (L.B.length ≤ 1) && Kernel.exitTo fn L.h L.p (Kernel.lastOf L.h L.H L.B).2.exit &&
    Kernel.backPhis fn L.h (Kernel.lastOf L.h L.H L.B).1 ds (Kernel.lastOf L.h L.H L.B).2 &&
    Kernel.retEnd L.h L.H L.X

/-- **`Kernel.LoopRun` from its general pieces**, for every program `P`, kernel `fn`, flag `c`
and result `(C, F)` of `Kernel.loopOf P fn c` with one loop `L`, obligations `ds` of the round's
last block that `Kernel.loopDec` accepts (`ht`, decided per kernel), footprint `Fo`, launch,
arguments `args` the integer parameters' registers hold (`hA`), start memory `m₀`, thread `k` and
valuation `V` of `fn` (`hF`), from what remains: the walk of the path into the loop (`hw`); in
each round below the trip count, its guards (`PathGuard`) and `ds` at its last block's entry
(`hr`); the fields `effsIn` (`hi`) and `effsRound` (`he`) as they are; and, after the trip count's
rounds at a memory of the invariant, the walk of the path out and the invariant at its last
block's entry memory (`hx`). `Kernel.loopOf_bound`, `Kernel.edgeWith_of_walk`,
`Kernel.phisOn_lit`, `Kernel.roundEdges`, `Kernel.backPhis_on`, `Kernel.retWith_of_walk`, the
rounds' function from `Valuation.roundWith_k`. None of `hw`, `hr`, `hi`, `he` and `hx` is proved
for any kernel here: at a thread whose guard leaves the path before the loop `hw` fails. -/
theorem Kernel.loopRun_of {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {ds : List Cond} (ht : Kernel.loopDec fn C L ds = true) {Fo : Kernel.Foot}
    {La : Launch} {args : List Val} {m₀ : Mem} {k : Nat} {V : Valuation} (hF : V.fn = fn)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith c V ((C.l, C.ds, C.S) :: C.E))
    (hr : ∀ n < F.trip.eval args, ∀ V',
      V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V) →
      PathGuard c V' ((L.h, L.dh, L.H) :: L.B) ∧
      ∀ d ∈ ds, d.Holds (V'.lastWith c L.h L.H L.B).1
        (vals (V'.lastWith c L.h L.H L.B).1 (Kernel.lastOf L.h L.H L.B).2.nodes))
    (hi : ∀ b ∈ V.blocksWith c C.l C.S C.E, ∀ e ∈ b.2.2.effs,
      Kernel.Foot.EffAt Fo fn args (Kernel.loopIx La) Kernel.loopWd b.1 (vals b.1 b.2.2.nodes) e)
    (he : ∀ n < F.trip.eval args, ∀ V',
      V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V) →
      ∀ b ∈ V'.blocksWith c L.h L.H L.B, ∀ e ∈ b.2.2.effs,
        Kernel.Foot.EffAt Fo fn args (Kernel.loopIx La) Kernel.loopWd b.1 (vals b.1 b.2.2.nodes) e)
    (hx : ∀ V', V' = (Valuation.roundWith c L.h L.H L.B)^[F.trip.eval args]
        (Valuation.roundWith c C.l C.S C.E V) →
      Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) V'.mem →
      Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1) V'.mem.trace →
      WalkWith c V' ((L.h, L.dh, L.H) :: L.X) ∧
        Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) (V'.lastWith c L.h L.H L.X).1.mem ∧
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1)
          (V'.lastWith c L.h L.H L.X).1.mem.trace) :
    Kernel.LoopRun c fn C F L Fo La args m₀ k V := by
  simp only [Kernel.loopDec, Bool.and_eq_true] at ht
  obtain ⟨⟨⟨⟨⟨⟨⟨hE, ho⟩, hp⟩, hxi⟩, hB⟩, hxb⟩, hb⟩, hret⟩ := ht
  have hfn : ∀ n, ((Valuation.roundWith c L.h L.H L.B)^[n]
      (Valuation.roundWith c C.l C.S C.E V)).fn = fn := fun n => by
    rw [(Valuation.roundWith_k c L.h L.H L.B n _).2.1]
    exact (Valuation.roundWith_k c C.l C.S C.E 1 V).2.1.trans hF
  refine ⟨Kernel.loopOf_bound hl hL hF hE (fun b hm => List.all_eq_true.mp ho b hm) hA,
    Kernel.edgeWith_of_walk hF hxi hw, Kernel.phisOn_lit hp V,
    fun n hn V' hV => ?_, hi, he, fun V' hV hK hT => ?_⟩
  · have hF' : V'.fn = fn := by rw [hV]; exact hfn n
    exact ⟨(hr n hn V' hV).1, (Kernel.roundEdges (of_decide_eq_true hB) hxb hF').1,
      (Kernel.roundEdges (of_decide_eq_true hB) hxb hF').2,
      Kernel.backPhis_on rfl hb (hr n hn V' hV).2⟩
  · obtain ⟨hw', hQ⟩ := hx V' hV hK hT
    exact Kernel.retWith_of_walk hret hw' hQ

end MojoProof.Sym
