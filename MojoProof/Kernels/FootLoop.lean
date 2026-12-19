import MojoProof.Kernels.FootRead
import MojoProof.Sym.KernelCmd

/-!
# A kernel's counted loop, read for the footprint route

docs/proofs/safe.md. `Sym.Kernel.footOf` (MojoProof/Kernels/Foot.lean) reads the paths that
`kernelLoops` derives from the kernel's entry block, and `Sym.Kernel.safe_of_foot_ro`
(MojoProof/Kernels/FootGuard.lean) asks for a finite tree of them, so a kernel whose entry block
reaches a cycle is refused before its footprint is read (`kernelSegs`' `.error`). A cycle that no
path from the entry block reaches is not refused: `kernelLoops` asks of its blocks only an exit
and branches to blocks of the function, and they are on no path the footprint reads. The first
step of the footprint route through a loop, for every program and kernel: the loop's counter and
the number of its rounds, read from the summaries of the paths that `kernelLoops` derives at the
kernel's cut points.

* `Sym.Kernel.FootLoop`: a counted loop: its header, its counter (a `phi` of the header that is
  0 on the edge into the loop and the counter plus 1 on the edge back) and the number of its
  rounds, a term of the arguments (`Kernel.Extent`).
* `Sym.Kernel.sTrip q w`: the number of rounds of a counter from 0 while it is below the word
  parameter `q` of width `w` compared signed; `Sym.Kernel.sTrip_eval`: its value is
  `x.toInt.toNat` (the signed value of `x` when nonnegative, else 0) at every argument list whose
  argument `q` is a word `x` of width `w`, for every width; `Sym.Kernel.sTrip_lt`: its value is
  below `2 ^ (w - 1)` at every argument list.
* `Sym.Kernel.tripWord`, `Sym.Kernel.tripOf`: the number of rounds below a bound operand read
  along a path: a word parameter, its `sext` or `zext` to a wider word, `llvm.smax` of one of
  these and 0, or a literal.
* `Sym.Kernel.keyIs`: whether an operand's key is a given key, an integer literal by its value.
* `Sym.Kernel.isInc`, `Sym.Kernel.stepOf`: whether an operand is the counter plus 1 (`add`), or
  the `select` of the counter's equality with the bound, the counter itself and the counter
  plus 1 (the form a `for k in range(n)` loop of Mojo takes in the IR).
* `Sym.Kernel.lastOf`, `Sym.Kernel.flat`, `Sym.Kernel.keptBound`, `Sym.Kernel.guardOf`: a
  path's last label and summary; whether no block of a path before its last enters a block with
  phis; whether the rounds keep the bound; the header's guard and the side it stays in the loop.
* `Sym.Kernel.loopOfChain`: the counted loop read off a chain of one loop with no nested one
  (`LoopChain`) and a function, or the reason it is refused; it does not check that the chain is
  the function's.
* `Sym.Kernel.chainOf`: the chain of a kernel of one loop, its blocks' summaries and
  `kernelLoops` at its cut point, as `mojo_kernel`'s `mat` clause derives it (`matDerive`), as a
  function.
* `Sym.Kernel.loopOf`: the chain of a kernel (`Kernel.chainOf`) and its counted loop
  (`Kernel.loopOfChain` at that chain), so that the loop is read only off the kernel's own chain.
* `Sym.Valuation.intoWith_regs_keep`: an edge keeps a register no `phi` of the function sets,
  for every flag, valuation, block and summary (the head of a loop reads its pins and its bound
  through it).

What is not here: the loop's accesses as terms of the counter, and the statements about a run
through the loop: `Sym.Kernel.loopOf_counter` (MojoProof/Kernels/FootLoopEval.lean) is the
counter's value at the head of each round and the header's branch (its exit selects the round
exactly when the counter is below the trip, which says nothing of the round's obligations), for
every result of `Kernel.loopOf`.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A counted loop of a kernel**: the label of its header, the register of its counter (a
`phi` of the header, 0 on the edge into the loop and the counter plus 1 on the edge back,
`Kernel.loopOf`), and the number of its rounds, a term of the arguments (`Kernel.Extent`). -/
structure Kernel.FootLoop where
  /-- Builds a counted loop from its header, counter and number of rounds. -/
  mk ::
  /-- The header's label. -/
  head : Nat
  /-- The counter's register. -/
  ctr : Nat
  /-- The number of rounds, a term of the arguments. -/
  trip : Kernel.Extent
  deriving DecidableEq, Repr

/-- **The number of rounds of a counter below a word compared signed**: for the word parameter
`q` of width `w`, the unsigned value of its argument when that is below `2 ^ (w - 1)` (a
nonnegative word), else 0: `x.toInt.toNat` for the argument `x` (`Kernel.sTrip_eval`). -/
def Kernel.sTrip (q w : Nat) : Kernel.Extent :=
  .ite0 (.div (.word q) (.const (2 ^ (w - 1)))) (.word q) (.const 0)

/-- **The value of `Kernel.sTrip`**, for every argument list, position `q`, width `w` and word
`x` of width `w` that is the argument at `q`: `Kernel.sTrip q w` evaluates to `x.toInt.toNat`,
the signed value of `x` when it is nonnegative and 0 otherwise. -/
theorem Kernel.sTrip_eval {args : List Val} {q w : Nat} {x : BitVec w}
    (h : args[q]? = some (.bits w x)) : (Kernel.sTrip q w).eval args = x.toInt.toNat := by
  have hw : Kernel.wordArg args q = x.toNat := by simp [Kernel.wordArg, h]
  simp only [Kernel.sTrip, Kernel.Extent.eval, hw]
  rw [BitVec.toInt_eq_toNat_cond]
  have hlt : x.toNat < 2 ^ w := x.isLt
  rcases w with _ | w
  · have h0 : x.toNat = 0 := by simp at hlt; omega
    simp [h0]
  · have hp : 2 ^ (w + 1) = 2 * 2 ^ w := by rw [Nat.pow_succ, Nat.mul_comm]
    simp only [Nat.add_sub_cancel]
    by_cases hx : x.toNat < 2 ^ w
    · have h1 : x.toNat / 2 ^ w = 0 := Nat.div_eq_of_lt hx
      have h2 : 2 * x.toNat < 2 ^ (w + 1) := by omega
      simp only [h1, h2, ↓reduceIte]
      rfl
    · have h1 : ¬x.toNat / 2 ^ w = 0 :=
        Nat.pos_iff_ne_zero.mp (Nat.div_pos (by omega) (Nat.two_pow_pos w))
      have h2 : ¬2 * x.toNat < 2 ^ (w + 1) := by omega
      simp only [h1, h2, ↓reduceIte]
      exact (Int.toNat_eq_zero.mpr (by omega)).symm

/-- **`Kernel.sTrip` is below `2 ^ (w - 1)`**, for every argument list `args`, position `q` and
width `w`: the argument's unsigned value when its quotient by `2 ^ (w - 1)` is 0, else 0. -/
theorem Kernel.sTrip_lt (args : List Val) (q w : Nat) :
    (Kernel.sTrip q w).eval args < 2 ^ (w - 1) := by
  have hp : 0 < 2 ^ (w - 1) := Nat.two_pow_pos _
  show (if (Kernel.Extent.div (.word q) (.const (2 ^ (w - 1)))).eval args = 0 then
    Kernel.wordArg args q else 0) < 2 ^ (w - 1)
  split
  · rename_i h
    exact (Nat.div_eq_zero_iff_lt hp).1 h
  · exact hp

/-- **The number of rounds below a word operand**: for an operand `b` of the block heading `ctx`
compared signed at width `w₀`, with the counter from 0: `Kernel.sTrip q w` when `b` is the word
parameter `q` of width `w` (`Kernel.paramWord`) at `w = w₀` or its `sext` to `w₀` bits from
`w < w₀`, and the parameter's unsigned value (`.word q`) when `b` is its `zext` to `w₀` bits from
`w < w₀`; `none` otherwise. A cast to as many bits or fewer is refused: a `zext` to `w` bits is
the parameter itself, which the header compares signed, not its unsigned value, and a cast to
fewer bits truncates. -/
def Kernel.tripWord (fn : Func) (fuel w₀ : Nat) (ctx : List Summary) (b : SVal) :
    Option Kernel.Extent :=
  match Kernel.nodeOf fuel ctx b with
  | some (c₁, .cast .sext w₁ n) =>
    if w₁ = w₀ then (Kernel.paramWord fn fuel c₁ n).bind fun qw =>
      if qw.2 < w₁ then some (Kernel.sTrip qw.1 qw.2) else none
    else none
  | some (c₁, .cast .zext w₁ n) =>
    if w₁ = w₀ then (Kernel.paramWord fn fuel c₁ n).bind fun qw =>
      if qw.2 < w₁ then some (.word qw.1) else none
    else none
  | _ => (Kernel.paramWord fn fuel ctx b).bind fun qw =>
    if qw.2 = w₀ then some (Kernel.sTrip qw.1 qw.2) else none

/-- **The number of rounds below a bound operand**: for an operand `b` of the block heading `ctx`
compared signed at width `w₀`, with the counter from 0: the literal `i` itself when `b` is one
of width `w₀` with `0 ≤ i < 2 ^ (w₀ - 1)`, `Kernel.tripWord` of `x` when `b` is `llvm.smax` of `x`
and the literal 0 of width `w₀` (as many rounds as below `x`), and `Kernel.tripWord` of `b`
otherwise. -/
def Kernel.tripOf (fn : Func) (fuel w₀ : Nat) (ctx : List Summary) (b : SVal) :
    Option Kernel.Extent :=
  match Kernel.resolve fuel ctx b with
  | some (.inr (_, .int w i)) =>
    if w = w₀ ∧ 0 ≤ i ∧ i < 2 ^ (w₀ - 1) then some (.const i.toNat) else none
  | _ => match Kernel.nodeOf fuel ctx b with
    | some (c₁, .minmax true true x (.int w 0)) =>
      if w = w₀ then Kernel.tripWord fn fuel w₀ c₁ x else none
    | _ => Kernel.tripWord fn fuel w₀ ctx b

/-- **Whether an operand's key is a given key**: for the key `k?` of an operand (`Kernel.keyOf`)
and a key `k`, `k? = some k`, or both are the integer literal of one value at one width. A
literal's key also holds the length of the path it is read at (`Kernel.keyOf`), so one literal
read at two blocks of a path has two keys. -/
def Kernel.keyIs : Option (Nat ⊕ (Nat × SVal)) → (Nat ⊕ (Nat × SVal)) → Bool
  | some (.inr (_, .int w i)), .inr (_, .int w' i') => w == w' && i == i'
  | k?, k => k? == some k

/-- **Whether an operand is the counter plus 1**: for an operand `v` of the block heading `ctx`,
the counter's key `k` (`Kernel.keyOf`) and width `w`: `v` is `add` at width `w` of an operand
of key `k` and the literal 1. -/
def Kernel.isInc (fuel w : Nat) (ctx : List Summary) (k : Nat ⊕ (Nat × SVal)) (v : SVal) :
    Bool :=
  match Kernel.nodeOf fuel ctx v with
  | some (c₁, .bin .add _ w₁ x (.int _ 1)) => w₁ == w && Kernel.keyOf fuel c₁ x == some k
  | _ => false

/-- **Whether an operand is the counter's step**: for an operand `v` of the block heading `ctx`,
the counter's key `k`, the bound's key `bk` and the width `w`: `v` is the counter plus 1
(`Kernel.isInc`), or `select` on `icmp eq` at width `w` of the counter and the bound (in either
order; the bound by `Kernel.keyIs`, a literal by its value) of the counter itself and the counter
plus 1. In a round the counter is below the bound, so the `select` gives the counter plus 1. -/
def Kernel.stepOf (fuel w : Nat) (ctx : List Summary) (k bk : Nat ⊕ (Nat × SVal)) (v : SVal) :
    Bool :=
  Kernel.isInc fuel w ctx k v || match Kernel.nodeOf fuel ctx v with
  | some (c₁, .select _ c x y) =>
    Kernel.keyOf fuel c₁ x == some k && Kernel.isInc fuel w c₁ k y &&
      match Kernel.nodeOf fuel c₁ c with
      | some (c₂, .icmp .eq w₁ a b) => w₁ == w &&
        ((Kernel.keyOf fuel c₂ a == some k && Kernel.keyIs (Kernel.keyOf fuel c₂ b) bk) ||
          (Kernel.keyIs (Kernel.keyOf fuel c₂ a) bk && Kernel.keyOf fuel c₂ b == some k))
      | _ => false
  | _ => false

/-- **The last block of a path**: the label and summary of the last entry of the path
`(l, _, S) :: ps` (`Valuation.lastWith`'s label and summary, `Kernel.lastWith_eq`). -/
def Kernel.lastOf (l : Nat) (S : Summary) : List (Nat × List Cond × Summary) → Nat × Summary
  | [] => (l, S)
  | (l', _, S') :: ps => Kernel.lastOf l' S' ps

/-- **Whether a path's blocks before its last enter no block with `phi`s**: no exit of the path
`(_, _, S) :: ps` but the last is `Exit.phi`, so every edge before the last keeps the registers a
block gives (`Valuation.intoWith` is `Valuation.afterWith` there). -/
def Kernel.flat (S : Summary) : List (Nat × List Cond × Summary) → Bool
  | [] => true
  | (_, _, S') :: ps => !(S.exit matches .phi _ _ _) && Kernel.flat S' ps

/-- **Whether a bound operand of a loop's header is one value at each round's head**, for kernel
`fn` and the loop's header summary `H` and path `B`: a literal, or a register that no `phi` of
`fn` sets (`Func.phiSets`) and no block of the round sets (`Summary.regs`), so that each round
keeps it (`Valuation.iterate_regs_keep`). -/
def Kernel.keptBound (fn : Func) (H : Summary) (B : List (Nat × List Cond × Summary)) :
    SVal → Bool
  | .int _ _ => true
  | .reg r => !Func.phiSets fn r && (H :: B.map (·.2.2)).all fun S => (S.regs.lookup r).isNone
  | _ => false

/-- **The guard of a loop's header**: for the header's summary `H` and the label `nxt` that the
round enters from it, the condition `c` of `H`'s conditional exit (`Exit.cond` or `Exit.phi`) and
whether the exit selects the round when `c` is true: `(c, true)` when the exit goes to `nxt` on
true and elsewhere on false, `(c, false)` the other way round (`Kernel.guardOf_ok`); `.error` with
the reason otherwise. -/
def Kernel.guardOf (H : Summary) (nxt : Nat) : Except String (SVal × Bool) :=
  match H.exit with
  | .cond c d e | .phi c d e =>
    if d == nxt && e != nxt then pure (c, true)
    else if e == nxt && d != nxt then pure (c, false)
    else throw "the header's exit does not leave the loop on one side"
  | _ => throw "the header's exit is no conditional branch"

/-- **The counted loop read off a chain of one loop**, for every function `fn` and chain `C`
(`LoopChain`), the guard and the step read off `C`'s summaries and the counter's `phi` off
`fn`'s header block: `.ok ⟨h, r, n⟩` when `C` has one loop, at header `h`, with no loop nested
in it, whose header exits on a condition that is an `icmp` of the header itself below a bound,
signed (`Kernel.ltPol`: `slt` staying in the loop when true, `sge` when false), of the register
`r` at the header's entry and a bound that each round keeps (`Kernel.keptBound`: a literal, or a
register no `phi` and no block of the round sets) with `n` rounds (`Kernel.tripOf`, read along
the path into the loop); `r` is a `phi` of the header at the comparison's width that no later
`phi` of the header sets, with value the literal 0 on the edge from the last block of the path
into the loop and on the edge from the round's last block a register that block sets to the
counter's step (`Kernel.stepOf`, read in that block alone); no block of the round sets `r`, the
round's blocks before its last enter no block with `phi`s (`Kernel.flat`), and the edges into the
loop and back are branches into the header's `phi`s (`Exit.phi`). `.error` with the reason
otherwise. It does not check that `C` is `fn`'s chain: for a function other than the chain's
(the same `phi`s, another step) it reads the chain's step, so its result is read only through
`Kernel.loopOf`, which computes the chain from the function. Code; `Kernel.loopOf_counter`
(MojoProof/Kernels/FootLoopEval.lean) proves what it reads of a run. -/
def Kernel.loopOfChain (fn : Func) (C : LoopChain) : Except String Kernel.FootLoop := do
  let [L] := C.loops | throw s!"the chain has {C.loops.length} loops, not one"
  let true := L.inner.isEmpty | throw "a loop is nested in the loop"
  let (lin, Sin) := Kernel.lastOf C.l C.S C.E
  let (lat, Slat) := Kernel.lastOf L.h L.H L.B
  let ctxE := (((C.l, C.ds, C.S) :: C.E).map (·.2.2)).reverse
  let ctxH := L.H :: ctxE
  let fuel := ctxE.length + L.B.length + 2
  let nxt := (L.B.head?.map (·.1)).getD L.h
  let (c, pol) ← Kernel.guardOf L.H nxt
  let some (c₁, .icmp p w x b) := Kernel.nodeOf fuel [L.H] c
    | throw "the header's condition is no icmp of the header"
  let true := Kernel.ltPol p pol | throw "the header's condition is no signed test below a bound"
  let some (.inl r) := Kernel.keyOf fuel c₁ x
    | throw "the compared operand is no register at the header's entry"
  let some bk := Kernel.keyOf fuel c₁ b | throw "the bound is no operand of the header"
  let true := Kernel.keptBound fn L.H L.B b |
    throw "the bound is no literal or register that the rounds keep"
  let some trip := Kernel.tripOf fn fuel w ctxH b
    | throw "the bound is no word parameter, its sext or zext to a wider word, llvm.smax of one \
        and 0, or a literal"
  let some hb := fn.blocks.find? (·.label == L.h) | throw "the function has no header block"
  let phis := hb.stmts.toList.takeWhile isPhi
  let some k := phis.findIdx? (·.res == some r)
    | throw "the compared register is no phi of the header"
  let some st := phis[k]? | throw "the compared register is no phi of the header"
  let true := (phis.drop (k + 1)).all (·.res != some r) |
    throw "a later phi of the header sets the counter"
  let .phi (.int w') inc := st.inst | throw "the counter's phi is no integer phi"
  let true := w' == w | throw "the counter's phi is not at the comparison's width"
  let some (.int i₀, _) := inc.find? (·.2 == lin)
    | throw "the counter's value on the edge into the loop is no integer literal"
  let true := i₀ == 0 | throw "the counter is not 0 on the edge into the loop"
  let some (.loc r', _) := inc.find? (·.2 == lat)
    | throw "the counter's value on the edge back is no register"
  let true := ((L.h, L.dh, L.H) :: L.B).all (fun e => (e.2.2.regs.lookup r).isNone) |
    throw "the round sets the counter"
  let true := Kernel.flat L.H L.B |
    throw "a block of the round before its last enters a block with phis"
  let true := (Sin.exit matches .phi _ _ _) && (Slat.exit matches .phi _ _ _) |
    throw "the edge into the loop or back is no branch into the header's phis"
  let some v := Slat.regs.lookup r'
    | throw "the round's last block does not set the counter's next value"
  let true := Kernel.stepOf fuel w [Slat] (.inl r) bk v | throw "the counter's step is not 1"
  pure ⟨L.h, r, trip⟩

/-- **The chain of a kernel of one loop**, for every program `P`, kernel `fn` and flag
`contract`: each block's summary (`summarizeAt false` from its `phiCount`, with `fmul contract`
in the fragment when `contract`), and at the one cut point (`cutPoints`) `kernelLoops`' path into
the loop, round and path out as a `LoopChain` of one `LoopSeg` with no nested loop, each path's
entries `(label, obligations, summary)`; `.error` with the reason when a block is outside the
checker's fragment, when `fn` has other than one cut point, or when `kernelLoops` gives no one
path into the loop, one round and one path out. The chain `mojo_kernel`'s `mat` clause derives
(`matDerive`), as a function. -/
def Kernel.chainOf (P : Program) (fn : Func) (contract : Bool) : Except String LoopChain := do
  let sums ← fn.blocks.toList.mapM fun b =>
    match summarizeAt false P fn b.label (phiCount fn b.label)
        (fun σ tm => σ.exitAt fn b.label tm) contract with
    | some S => pure S
    | none => throw s!"block {b.label} is outside the checker's fragment"
  let sums := sums.toArray
  let idx (l : Nat) : Nat := (fn.blocks.findIdx? (·.label == l)).getD fn.blocks.size
  let lbl (i : Nat) : Nat := (fn.blocks.getD i default).label
  let ent (i : Nat) : Nat × List Cond × Summary :=
    (lbl i, (sums.getD i default).obls, sums.getD i default)
  match (cutPoints fn).map idx with
  | [h] => match kernelLoops fn (sums.map Summary.exit) [h] with
    | .ok (_, some en, [(_, bk, ou)]) =>
      pure ⟨lbl 0, (sums.getD 0 default).obls, sums.getD 0 default, en.tail.map ent,
        [⟨lbl h, phiCount fn (lbl h), (sums.getD h default).obls, sums.getD h default,
          bk.tail.map ent, ou.tail.map ent, []⟩]⟩
    | _ => throw "kernelLoops at the cut point gives no one path into the loop, one round and \
        one path out"
  | hs => throw s!"the function has {hs.length} cut points, not one"

/-- **The counted loop of a kernel of one loop**, for every program `P`, kernel `fn` and flag
`contract`: `.ok (C, l)` with `C` the kernel's own chain (`Kernel.chainOf P fn contract = .ok C`)
and `l` its counted loop read off `C` and `fn` (`Kernel.loopOfChain fn C = .ok l`); `.error` with
the first reason otherwise. The chain is computed from `fn` here, so a loop it gives is never read
off another function's chain. Code, not a theorem. -/
def Kernel.loopOf (P : Program) (fn : Func) (contract : Bool) :
    Except String (LoopChain × Kernel.FootLoop) := do
  let C ← Kernel.chainOf P fn contract
  let l ← Kernel.loopOfChain fn C
  pure (C, l)

/-- **An edge keeps a register no `phi` sets**: for every flag `c`, valuation `V` whose function
is `F`, block `l`, summary `S` and register `r` that no `phi` of `F` sets (`Func.phiSets`), `r`
at the entry of the block `S` exits to is `r` after the block (`Valuation.afterWith c`): a
branch's registers are the block's, and the frame `enter` gives sets the target's `phi`s alone
(`foldl_set_regs`, `setRegs_of_forall_ne`). -/
theorem Valuation.intoWith_regs_keep (c : Bool) {V : Valuation} {F : Func} {r : Nat}
    (hF : V.fn = F) (hP : Func.phiSets F r = false) (l : Nat) (S : Summary) :
    (V.intoWith c l S).regs r = (V.afterWith c S).regs r := by
  have hen : ∀ (s : Scope) (f0 : Frame) (d : Nat) (f : Frame), f0.fn = F →
      enter s f0 d = .ok f → f.regs r = f0.regs r := by
    intro s f0 d f hf he
    cases hb : f0.fn.blocks.find? (·.label == d) with
    | none =>
      simp only [enter, hb] at he
      cases he
    | some b =>
      rw [enter_of_find hb] at he
      obtain ⟨xs, -, he⟩ := Except.bind_eq_ok.1 he
      simp only [pure, Except.pure, Except.ok.injEq] at he
      subst he
      refine (congrFun (foldl_set_regs _ xs f0) r).trans (setRegs_of_forall_ne fun o ho e => ?_)
      obtain ⟨st, hst, rfl⟩ := List.mem_map.1 ho
      have hbF : b ∈ F.blocks.toList := by
        rw [← hf]
        exact Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb)
      have hT : Func.phiSets F r = true :=
        List.any_eq_true.2 ⟨b, hbF, List.any_eq_true.2 ⟨st, hst, by simp [e]⟩⟩
      rw [hP] at hT
      cases hT
  unfold Valuation.intoWith
  split
  · split
    · rename_i f he
      exact hen _ (V.frameAtWith c l S) _ f hF he
    · rfl
  · rfl

end MojoProof.Sym
