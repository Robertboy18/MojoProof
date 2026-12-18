import MojoProof.Kernels.FootLoopFoot
import MojoProof.Kernels.FootEdge

/-!
# The floats and integers a counted loop's header carries

docs/proofs/safe.md, "The footprint through a counted loop (plan)", step 2 (c): the registers
live at a counted loop's header (its `phi`s and the floats the path into the loop computes) that
hold a float at every head, read so that the path out can
store a value computed from them (`Kernel.floatAt`, `Kernel.defVAt`, `Kernel.pathStoresAt` with
these registers as the floats of the path's start).

* `Sym.Kernel.retSum`, `Sym.Kernel.headFloats`, `Sym.Kernel.accsAt`, `Sym.Kernel.loopAccs`: the
  reader. A float register of the kernel (a `phi` of the header, or a float the path into the
  loop computes) is kept when `Kernel.floatAt` reads its register as a float
  at a copy of the header appended to the path into the loop (no float of the start) and to the
  round (the kept registers the floats of the round's start), each path read on its edges
  (`Kernel.edges`), so the register is the `phi`'s incoming value on that edge.
* `Sym.Kernel.AccsHold`, `Sym.Kernel.FloatWords`: a valuation's registers holding the words of
  their float types, and `Kernel.floatAt_val`'s premises on the words of a path.
* `Sym.WalkWith.snoc`, `Sym.Valuation.lastWith_snoc`: a walk and its last edge, joined with the
  block the edge goes to; that block's entry valuation is `Valuation.roundWith`.
* `Sym.Kernel.accs_step`, for all programs: when `Kernel.accsAt` accepts the floats `A` at a
  path that a valuation walks, with its last edge into the header, the valuation after the path
  (`Valuation.roundWith false`) holds a word of each float's width in each of `A`'s registers.
* `Sym.Kernel.accs_loop`, for all programs: the floats `Kernel.loopAccs` reads hold words at the
  head of every round up to the trip count, by induction on the rounds (`Kernel.accs_step` on the
  path into the loop, then on each round).

The integers, the same way (for all programs):

* `Sym.Kernel.headInts`, `Sym.Kernel.iaAt`, `Sym.Kernel.iaKeep`, `Sym.Kernel.loopInts`: the
  integer registers of the kernel that `Kernel.wordWithAt` (no load read) reads at a copy of the
  header after the path into the loop (no integer of the start) and after the round (the kept
  registers the integers of the round's start), so that the path out can read an integer the path
  into the loop computes (`Kernel.defVIn`, `Kernel.pathStoresIn` with them as `ia`).
* `Sym.Kernel.IntsHold`: a valuation's registers holding the words of their widths.
* `Sym.Kernel.ints_step`, `Sym.Kernel.ints_loop`: under a footprint's premises
  (`Kernel.wordWAt_valBelow`), the integers `Kernel.loopInts` reads hold words at the head of
  every round up to the trip count.

The words' premises (`Kernel.FloatWords`: the word reader's operands and the loads) are the
caller's, as for `Kernel.floatAt_val`. No kernel is proved Safe by this module.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- The summary with no nodes, registers, effects or obligations, exit `ret` and no statement:
the copy of a loop's header appended to a path, whose registers are those the path's last edge
enters it with. -/
def Kernel.retSum : Summary := ⟨[], [], [], [], .ret, 0⟩

/-- **The float registers of a block**, for kernel `fn` and label `h`: the result register and
float type of each statement of `fn`'s block `h` whose result is of a float type
(`Inst.resTy`; the layout only types an `alloca` and a `getelementptr`, never a float), in order
(none when there is no such block). -/
def Kernel.headFloats (fn : Func) (h : Nat) : List (Nat × FloatTy) :=
  match fn.blocks.find? (·.label == h) with
  | some b => b.stmts.toList.filterMap fun st => match st.res, st.inst.resTy default with
    | some r, some (.fp ft) => some (r, ft)
    | _, _ => none
  | none => []

/-- **Whether the registers `A` hold floats after a path into block `h`**, for kernel `fn`,
fuel, word reader `wr` and floats `acc` of the path's start: on the edges (`Kernel.edges`) of the
path `p` followed by a copy of `h` (`Kernel.retSum`), the edges pass their test
(`Kernel.edgesOk`), no block exits with a `phi`, every block is ordered (`Kernel.ordered`), and
`Kernel.floatAt` reads each register of `A` as a float of its type in the copy's terms, reading
float casts (`fpext`, `fptrunc`). -/
def Kernel.accsAt (fn : Func) (fuel : Nat) (wr : Nat → List Summary → SVal → Option Nat)
    (acc A : List (Nat × FloatTy)) (p : List (Nat × List Cond × Summary)) (h : Nat) : Bool :=
  let q := Kernel.edges fn (p ++ [(h, [], Kernel.retSum)])
  Kernel.edgesOk fn (p ++ [(h, [], Kernel.retSum)]) &&
    q.all (fun b => !(b.2.2.exit matches .phi ..)) && q.all (Kernel.ordered ·.2.2) &&
    A.all fun e => Kernel.floatAt fn fuel wr true acc 8 (q.map (·.2.2)).reverse e.2 (.reg e.1)

/-- `n` rounds of dropping the floats of `A` that `Kernel.accsAt` does not read after the round
`(L.h, L.dh, L.H) :: L.B` with `A` as the floats of its start. -/
def Kernel.accsKeep (fn : Func) (fuel : Nat) (wr : Nat → List Summary → SVal → Option Nat)
    (L : LoopSeg) : Nat → List (Nat × FloatTy) → List (Nat × FloatTy)
  | 0, A => A
  | n + 1, A => Kernel.accsKeep fn fuel wr L n
    (A.filter fun e => Kernel.accsAt fn fuel wr A [e] ((L.h, L.dh, L.H) :: L.B) L.h)

/-- **The floats a counted loop's header carries**, for kernel `fn`, fuel, word reader `wr`,
chain `C` and loop `L`: the float registers of `fn`'s blocks (`Kernel.headFloats`: the
header's float `phi`s and the floats the path into the loop computes) that
`Kernel.accsAt` reads after the path into the loop `(C.l, C.ds, C.S) :: C.E` with no float of
its start, then those of them kept by `Kernel.accsKeep` (one round per float); `some` of them
when `Kernel.accsAt` accepts them all after the path into the loop with none and after the round
with themselves, else `none`. -/
def Kernel.loopAccs (fn : Func) (fuel : Nat) (wr : Nat → List Summary → SVal → Option Nat)
    (C : LoopChain) (L : LoopSeg) : Option (List (Nat × FloatTy)) :=
  let A0 := (fn.blocks.toList.flatMap fun b => Kernel.headFloats fn b.label).filter fun e =>
    Kernel.accsAt fn fuel wr [] [e] ((C.l, C.ds, C.S) :: C.E) L.h
  let A := Kernel.accsKeep fn fuel wr L (A0.length + 1) A0
  if Kernel.accsAt fn fuel wr [] A ((C.l, C.ds, C.S) :: C.E) L.h &&
      Kernel.accsAt fn fuel wr A A ((L.h, L.dh, L.H) :: L.B) L.h then some A else none

/-- **Registers holding floats' words**: valuation `W`'s register of each entry `(r, ft)` of `A`
holds a word of `ft`'s width. -/
def Kernel.AccsHold (A : List (Nat × FloatTy)) (W : Valuation) : Prop :=
  ∀ r ft, (r, ft) ∈ A → ∃ b : BitVec ft.fmt.bitWidth, W.regs r = some (.bits _ b)

/-- **`Kernel.floatAt_val`'s premises on words**, for kernel `fn`, fuel, word reader `wr`,
valuation `V` and float type `ft`, along the path `(l, ds, S) :: ps` from `V`: each operand
that `wr` reads as a word of width `w` in the terms of the last block of a prefix has a word of
width `w` as its value there (and `V` is a valuation of `fn`), and each `load` node of such a
block that `Kernel.floatV` accepts at depth 0 at `ft` has a word of `ft`'s width. -/
def Kernel.FloatWords (fn : Func) (fuel : Nat) (wr : Nat → List Summary → SVal → Option Nat)
    (V : Valuation) (ft : FloatTy) : List (Nat × List Cond × Summary) → Prop
  | [] => True
  | (l, ds, S) :: ps =>
    (∀ qs, qs <+: ps → ∀ e a w, wr e (((l, ds, S) :: qs).map (·.2.2)).reverse a = some w →
      V.fn = fn ∧ ∃ u : BitVec w, a.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
          .ok (.bits w u)) ∧
    (∀ qs, qs <+: ps → ∀ j lbl pc p,
      (V.lastWith false l S qs).2.2.nodes[j]? = some (.load lbl pc p) →
      Kernel.floatV fn fuel 0 (((l, ds, S) :: qs).map (·.2.2)).reverse ft (.node j) = true →
      ∃ b : BitVec ft.fmt.bitWidth, (vals (V.lastWith false l S qs).1
        (V.lastWith false l S qs).2.2.nodes)[j]? = some (.ok (.bits _ b)))

/-- **A walk joined with the block its last edge goes to**, for every flag, valuation `V`, path
`(l, ds, S) :: E` that `V` walks (`WalkWith`) and whose last block's exit goes to `h`, and every
summary `X`: `V` walks the path followed by `(h, [], X)` (the block has no condition). By
induction on `E`. -/
theorem WalkWith.snoc {c : Bool} {h : Nat} {X : Summary} :
    ∀ {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
      {E : List (Nat × List Cond × Summary)}, WalkWith c V ((l, ds, S) :: E) →
      (V.lastWith c l S E).2.2.exit.dest (V.lastWith c l S E).1
        (vals (V.lastWith c l S E).1 (V.lastWith c l S E).2.2.nodes) = some h →
      WalkWith c V ((l, ds, S) :: (E ++ [(h, [], X)]))
  | _, _, _, _, [], hw, hd => ⟨hw, hd, fun _ h => by cases h⟩
  | _, _, _, _, (_, _, _) :: _, ⟨h1, h2, hw⟩, hd => ⟨h1, h2, WalkWith.snoc hw hd⟩

/-- **The block after a path's last edge**, for every flag, valuation `V`, label `l`, summary
`S`, path `E`, and block `(h, ds', X)`: its entry valuation on `(l, ds, S) :: (E ++ [(h, ds',
X)])` from `V` is the valuation after the path's last edge (`Valuation.roundWith`). -/
theorem Valuation.lastWith_snoc (c : Bool) (V : Valuation) (l : Nat) (S : Summary)
    (E : List (Nat × List Cond × Summary)) (h : Nat) (ds' : List Cond) (X : Summary) :
    (V.lastWith c l S (E ++ [(h, ds', X)])).1 = Valuation.roundWith c l S E V := by
  rw [Valuation.lastWith_append]
  rfl

/-- **The floats `Kernel.accsAt` reads hold words after the path**, for every kernel `fn`, fuel,
word reader `wr`, floats `acc` and `A`, valuation `V` of `fn` whose registers of `acc` hold their
words (`Kernel.AccsHold`), and path `(l, ds, S) :: E` that `V` walks (`WalkWith false`) with its
last edge into block `h`: when `Kernel.accsAt` accepts `A` there and `Kernel.floatAt_val`'s word
premises hold along the path's edges followed by the copy of `h` (`Kernel.FloatWords`), the
valuation after the path (`Valuation.roundWith false`) holds a word of each float's width in each
of `A`'s registers. The copy's entry valuation is that valuation on the edges as on the path
(`Kernel.lastWith_edges`, `WalkWith.snoc`, `Valuation.lastWith_snoc`), and there the register's
value is the float `Kernel.floatAt_val` gives. For all programs. -/
theorem Kernel.accs_step {fn : Func} {fuel : Nat} {wr : Nat → List Summary → SVal → Option Nat}
    {acc A : List (Nat × FloatTy)} {V : Valuation} (hfn : V.fn = fn) (hacc : Kernel.AccsHold acc V)
    {l h : Nat} {ds : List Cond} {S : Summary} {E : List (Nat × List Cond × Summary)}
    (hw : WalkWith false V ((l, ds, S) :: E))
    (hd : (V.lastWith false l S E).2.2.exit.dest (V.lastWith false l S E).1
      (vals (V.lastWith false l S E).1 (V.lastWith false l S E).2.2.nodes) = some h)
    (hA : Kernel.accsAt fn fuel wr acc A ((l, ds, S) :: E) h = true)
    (hW : ∀ ft, Kernel.FloatWords fn fuel wr V ft
      (Kernel.edges fn ((l, ds, S) :: (E ++ [(h, [], Kernel.retSum)])))) :
    Kernel.AccsHold A (Valuation.roundWith false l S E V) := by
  intro r ft hr
  simp only [Kernel.accsAt, Bool.and_eq_true, List.all_eq_true] at hA
  obtain ⟨⟨⟨he, hx⟩, ho⟩, hf⟩ := hA
  have hq := Kernel.lastWith_edges hfn he (WalkWith.snoc (X := Kernel.retSum) hw hd)
  obtain ⟨hw1, -⟩ := hW ft
  obtain ⟨b, hb⟩ := Kernel.floatAt_val (cv := true) (acc := acc) (ft := ft) 8
    (fun r ft' hm _ => hacc r ft' hm) (fun _ => hfn)
    (fun b hb x d e hp => by simpa [hp] using hx b hb) (fun b hb => ho b hb) hw1
    (fun ft' _ => by obtain ⟨-, h2⟩ := hW ft'; exact h2) (hf (r, ft) hr)
  rw [hq.1, List.append_eq, Valuation.lastWith_snoc] at hb
  refine ⟨b, ?_⟩
  simp only [SVal.eval] at hb
  split at hb
  · rename_i v hv
    cases hb
    exact hv
  · cases hb

/-- **The floats a counted loop's header carries hold words at every head**, for every kernel
`fn`, fuel, word reader `wr`, chain `C` and loop `L` from which `Kernel.loopAccs` reads the
floats `A`, valuation `V` of `fn` that walks the path into the loop with its last edge into the
header (`EdgeWith false`), and trip count `K`: when each round below `K` from its head (the
`i`-th iterate of `Valuation.roundWith false` from the head after the path into the loop) has
its premises (`RoundWith false`) and the word premises of `Kernel.floatAt_val` hold along the
edges of the path into the loop and of each such round, each followed by a copy of the header
(`Kernel.FloatWords`), then at the head after each `n ≤ K` rounds each of `A`'s registers holds a
word of its float type's width. By induction on `n` (`Kernel.accs_step` with no float of the
start on the path into the loop, then with `A` on each round). For all programs. -/
theorem Kernel.accs_loop {fn : Func} {fuel : Nat} {wr : Nat → List Summary → SVal → Option Nat}
    {C : LoopChain} {L : LoopSeg} {A : List (Nat × FloatTy)}
    (hA : Kernel.loopAccs fn fuel wr C L = some A) {V : Valuation} (hfn : V.fn = fn)
    (hin : EdgeWith false L.h L.p V C.l C.ds C.S C.E)
    (hW : ∀ ft, Kernel.FloatWords fn fuel wr V ft
      (Kernel.edges fn ((C.l, C.ds, C.S) :: (C.E ++ [(L.h, [], Kernel.retSum)])))) {K : Nat}
    (hR : ∀ i < K, RoundWith false L.h L.p L.dh L.H L.B
      ((Valuation.roundWith false L.h L.H L.B)^[i] (Valuation.roundWith false C.l C.S C.E V)))
    (hWR : ∀ i < K, ∀ ft, Kernel.FloatWords fn fuel wr
      ((Valuation.roundWith false L.h L.H L.B)^[i] (Valuation.roundWith false C.l C.S C.E V)) ft
      (Kernel.edges fn ((L.h, L.dh, L.H) :: (L.B ++ [(L.h, [], Kernel.retSum)])))) :
    ∀ n ≤ K, Kernel.AccsHold A
      ((Valuation.roundWith false L.h L.H L.B)^[n] (Valuation.roundWith false C.l C.S C.E V)) := by
  simp only [Kernel.loopAccs] at hA
  split at hA
  · rename_i hc
    rw [Bool.and_eq_true] at hc
    cases hA
    intro n
    induction n with
    | zero => exact fun _ => Kernel.accs_step hfn (fun _ _ h => by cases h) hin.1 hin.2.1 hc.1 hW
    | succ n ih =>
      intro hn
      have hfn' : ((Valuation.roundWith false L.h L.H L.B)^[n]
          (Valuation.roundWith false C.l C.S C.E V)).fn = fn := by
        rw [(Valuation.roundWith_k false L.h L.H L.B n _).2.1]
        exact (Valuation.intoWith_k false _ _ _).2.1.trans
          ((Valuation.lastWith_k false V _ _ _).2.1.trans hfn)
      have h := hR n (by omega)
      rw [Function.iterate_succ_apply']
      exact Kernel.accs_step hfn' (ih (by omega)) h.1 h.2.1 hc.2 (hWR n (by omega))
  · cases hA

/-! ## The integers a counted loop's header carries -/

/-- **The integer registers of a block**, for kernel `fn` and label `h`: the result register and
width of each statement of `fn`'s block `h` whose result is an integer (`Inst.resTy`), in order
(none when there is no such block). -/
def Kernel.headInts (fn : Func) (h : Nat) : List (Nat × Nat) :=
  match fn.blocks.find? (·.label == h) with
  | some b => b.stmts.toList.filterMap fun st => match st.res, st.inst.resTy default with
    | some r, some (.int w) => some (r, w)
    | _, _ => none
  | none => []

/-- **Whether the registers `A` hold words after a path into block `h`**, for program `P`, kernel
`fn`, fuel, the parameters `sc` of the footprint's scalars and the integers `ia` of the path's
start: on the edges (`Kernel.edges`) of the path `p` followed by a copy of `h`
(`Kernel.retSum`), the edges pass their test (`Kernel.edgesOk`), no block exits with a `phi`,
every block is ordered (`Kernel.ordered`), and `Kernel.wordWithAt` at `ia`, no load read, reads
each register of `A` at its width in the copy's terms, at depth 8. -/
def Kernel.iaAt (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ia A : List (Nat × Nat))
    (p : List (Nat × List Cond × Summary)) (h : Nat) : Bool :=
  let q := Kernel.edges fn (p ++ [(h, [], Kernel.retSum)])
  Kernel.edgesOk fn (p ++ [(h, [], Kernel.retSum)]) &&
    q.all (fun b => !(b.2.2.exit matches .phi ..)) && q.all (Kernel.ordered ·.2.2) &&
    A.all fun e =>
      Kernel.wordWithAt P fn fuel sc ia false 8 (q.map (·.2.2)).reverse (.reg e.1) == some e.2

/-- `n` rounds of dropping the integers of `A` that `Kernel.iaAt` does not read after the round
`(L.h, L.dh, L.H) :: L.B` with `A` as the integers of its start. -/
def Kernel.iaKeep (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (L : LoopSeg) :
    Nat → List (Nat × Nat) → List (Nat × Nat)
  | 0, A => A
  | n + 1, A => Kernel.iaKeep P fn fuel sc L n
    (A.filter fun e => Kernel.iaAt P fn fuel sc A [e] ((L.h, L.dh, L.H) :: L.B) L.h)

/-- **The integers a counted loop's header carries**, for program `P`, kernel `fn`, fuel, the
parameters `sc` of the footprint's scalars, chain `C` and loop `L`: the integer registers of
`fn`'s blocks (`Kernel.headInts`) that `Kernel.iaAt` reads after the path into the loop
`(C.l, C.ds, C.S) :: C.E` with no integer of its start, then those of them kept by
`Kernel.iaKeep` (one round per register); `some` of them when `Kernel.iaAt` accepts them all
after the path into the loop with none and after the round with themselves, else `none`. The
integer analog of `Kernel.loopAccs`. -/
def Kernel.loopInts (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (C : LoopChain)
    (L : LoopSeg) : Option (List (Nat × Nat)) :=
  let A0 := (fn.blocks.toList.flatMap fun b => Kernel.headInts fn b.label).filter fun e =>
    Kernel.iaAt P fn fuel sc [] [e] ((C.l, C.ds, C.S) :: C.E) L.h
  let A := Kernel.iaKeep P fn fuel sc L (A0.length + 1) A0
  if Kernel.iaAt P fn fuel sc [] A ((C.l, C.ds, C.S) :: C.E) L.h &&
      Kernel.iaAt P fn fuel sc A A ((L.h, L.dh, L.H) :: L.B) L.h then some A else none

/-- **Registers holding words**: valuation `W`'s register of each register `r` that `A` lists at
width `w` (`List.lookup`) holds a word of width `w`. -/
def Kernel.IntsHold (A : List (Nat × Nat)) (W : Valuation) : Prop :=
  ∀ r w, A.lookup r = some w → ∃ b : BitVec w, W.regs r = some (.bits w b)

/-- **The integers `Kernel.iaAt` reads hold words after the path**, for every program `P`,
kernel `fn`, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test,
thread number `n` below the thread count, fuel, parameters `sc`, integers `ia` and `A`, valuation
`V` of `P`, `fn` and thread `n`'s environment whose register of each integer parameter of width
`w` in `sc` holds a word of width `w` and whose registers of `ia` hold their words
(`Kernel.IntsHold`), and path `(l, ds, S) :: E` that `V` walks (`WalkWith false`) with its last
edge into block `h`: when `Kernel.iaAt` accepts `A` there, the valuation after the path
(`Valuation.roundWith false`) holds a word of each width in each of `A`'s registers. The copy's
entry valuation is that valuation on the edges as on the path (`Kernel.lastWith_edges`,
`WalkWith.snoc`, `Valuation.lastWith_snoc`), and there the register's value is the word
`Kernel.wordWAt_valBelow` gives. For all programs. -/
theorem Kernel.ints_step {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {sc : List Nat}
    {ia A : List (Nat × Nat)} {V : Valuation}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hia : Kernel.IntsHold ia V) (hP : V.ctx.prog = P) (hfn : V.fn = fn)
    (hE : V.ctx.env = L.env n) {l h : Nat} {ds : List Cond} {S : Summary}
    {E : List (Nat × List Cond × Summary)} (hw : WalkWith false V ((l, ds, S) :: E))
    (hd : (V.lastWith false l S E).2.2.exit.dest (V.lastWith false l S E).1
      (vals (V.lastWith false l S E).1 (V.lastWith false l S E).2.2.nodes) = some h)
    (hA : Kernel.iaAt P fn fuel sc ia A ((l, ds, S) :: E) h = true) :
    Kernel.IntsHold A (Valuation.roundWith false l S E V) := by
  intro r w hr
  have hm : (r, w) ∈ A := by
    obtain ⟨l₁, l₂, rfl, -⟩ := List.lookup_eq_some_iff.1 hr
    simp
  simp only [Kernel.iaAt, Bool.and_eq_true, List.all_eq_true, beq_iff_eq] at hA
  obtain ⟨⟨⟨he, hx⟩, ho⟩, hf⟩ := hA
  have hq := Kernel.lastWith_edges hfn he (WalkWith.snoc (X := Kernel.retSum) hw hd)
  obtain ⟨b, hb⟩ := Kernel.wordWAt_valBelow (ld := false) hF hL hn hsc
    (fun r w _ h => hia r w h) hP hfn hE 8 (J := 0)
    (fun b hb x d e hp => by simpa [hp] using hx b hb) (fun b hb => ho b hb)
    (fun h => by cases h) (fun k hk _ => by cases hk) (hf (r, w) hm)
  rw [hq.1, List.append_eq, Valuation.lastWith_snoc] at hb
  refine ⟨b, ?_⟩
  simp only [SVal.eval] at hb
  split at hb
  · rename_i v hv
    cases hb
    exact hv
  · cases hb

/-- **The integers a counted loop's header carries hold words at every head**, for every program
`P`, kernel `fn`, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L'` of its launch
test, thread number `n` below the thread count, fuel, parameters `sc`, chain `C` and loop `L`
from which `Kernel.loopInts` reads the integers `A`, valuation `V` of `P`, `fn` and thread `n`'s
environment that walks the path into the loop with its last edge into the header
(`EdgeWith false`), and trip count `K`: when the register of each integer parameter of width `w`
in `sc` holds a word of width `w` at `V` and at the head of each round below `K` (the `i`-th
iterate of `Valuation.roundWith false` from the head after the path into the loop), and each
such round has its premises (`RoundWith false`), then at the head after each `n ≤ K` rounds each
of `A`'s registers holds a word of its width. By induction on the rounds (`Kernel.ints_step` with
no integer of the start on the path into the loop, then with `A` on each round). For all
programs. -/
theorem Kernel.ints_loop {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L' : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L' = true)
    (hn : n < volume L'.grid * volume L'.block) {fuel : Nat} {sc : List Nat}
    {C : LoopChain} {L : LoopSeg} {A : List (Nat × Nat)}
    (hA : Kernel.loopInts P fn fuel sc C L = some A) {V : Valuation}
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L'.env n)
    (hin : EdgeWith false L.h L.p V C.l C.ds C.S C.E) {K : Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hscR : ∀ i < K, ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w,
        ((Valuation.roundWith false L.h L.H L.B)^[i]
          (Valuation.roundWith false C.l C.S C.E V)).regs r = some (.bits w b))
    (hR : ∀ i < K, RoundWith false L.h L.p L.dh L.H L.B
      ((Valuation.roundWith false L.h L.H L.B)^[i] (Valuation.roundWith false C.l C.S C.E V))) :
    ∀ m ≤ K, Kernel.IntsHold A
      ((Valuation.roundWith false L.h L.H L.B)^[m] (Valuation.roundWith false C.l C.S C.E V)) := by
  simp only [Kernel.loopInts] at hA
  split at hA
  · rename_i hc
    rw [Bool.and_eq_true] at hc
    cases hA
    have hk : ∀ m, ((Valuation.roundWith false L.h L.H L.B)^[m]
        (Valuation.roundWith false C.l C.S C.E V)).ctx = V.ctx ∧
        ((Valuation.roundWith false L.h L.H L.B)^[m]
          (Valuation.roundWith false C.l C.S C.E V)).fn = fn := fun m => by
      rw [(Valuation.roundWith_k false L.h L.H L.B m _).1,
        (Valuation.roundWith_k false L.h L.H L.B m _).2.1]
      exact ⟨(Valuation.intoWith_k false _ _ _).1.trans (Valuation.lastWith_k false V _ _ _).1,
        (Valuation.intoWith_k false _ _ _).2.1.trans
          ((Valuation.lastWith_k false V _ _ _).2.1.trans hfn)⟩
    intro m
    induction m with
    | zero =>
      exact fun _ => Kernel.ints_step hF hL hn hsc
        (fun _ _ h => by simp at h) hP hfn hE hin.1 hin.2.1 hc.1
    | succ m ih =>
      intro hm
      have h := hR m (by omega)
      rw [Function.iterate_succ_apply']
      exact Kernel.ints_step hF hL hn (hscR m (by omega)) (ih (by omega)) ((hk m).1 ▸ hP) (hk m).2
        ((hk m).1 ▸ hE) h.1 h.2.1 hc.2
  · cases hA

end MojoProof.Sym
