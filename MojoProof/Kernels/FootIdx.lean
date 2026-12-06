import MojoProof.Kernels.Foot

/-!
# An upper bound on an integer operand along a path

`Kernel.idxUb`, for every program, kernel, fuel, list of guards (each a condition of a block of
the path with the value the path takes it at, as `Kernel.accOf` gets them from
`Kernel.pathAccs`) and depth: an upper bound on the unsigned value of an integer operand of a
block of a path, as a term of the kernel's arguments (`Kernel.Bnd`), read from the operand's
nodes (`Kernel.resolve`, `Kernel.nodeOf`) by rules that hold for every program. The bound for a
read-only buffer's index, which `Kernel.indexKey` (MojoProof/Kernels/Foot.lean) reads only when it
is the global index. Its theorem, `Kernel.idxUb_holds` (MojoProof/Kernels/FootIdxEval.lean): along
every path whose guards hold, an operand that evaluates to a word has a value at most the bound's
at the arguments, when the bound's obligations hold there.

* `Kernel.Bnd`, `Kernel.Bnd.eval`: the terms (constants, word arguments, `+`, truncated `-`, `*`,
  `/` on numbers and a choice on a term being 0) and their values at a list of arguments;
  `Kernel.Bnd.closed`, `Kernel.Bnd.norm`: a term with no argument, evaluated to a constant;
  `Kernel.Bnd.pos`: a term whose value is at least 1 at every argument list.
* `Kernel.IdxBnd`, `Kernel.IdxBnd.Holds`, `Kernel.IdxBnd.Ok`: a bound (its term, the width of
  the operand's word, whether the value is the term's exactly, and its obligations, each a term
  below a power of 2), what it says of a value, and its obligations holding.
* `Kernel.oblig`: the obligation that a term is below `2 ^ w`, decided when the term is closed.
* `Kernel.remBnd`: the rule at a remainder written `x - (x / d) * d`.
* `Kernel.idxNode`, `Kernel.idxGuard`, `Kernel.idxStep` and `Kernel.idxUb`: the rules at a node,
  at a guard, at an operand, and their recursion.

The rules, each for every program:
* a literal `i<w>` is exactly its unsigned value; a register of the path's start naming an
  integer parameter `q` (`Kernel.paramOf`) is exactly `Kernel.wordArg args q`;
* a call of a declaration returning `i<w>` with a `range(i<w> lo, hi)` return attribute,
  `0 ≤ lo < hi ≤ 2 ^ w` (a special register's, MojoProof/Sem/Thread.lean's `withAttrs`), is at
  most `hi - 1`;
* `add` and `mul` of width `w` are at most the sum and the product of their operands' bounds,
  with the obligation that the sum or product is below `2 ^ w` (no wrap; exact when both are);
* `udiv` by an operand whose value is exactly a term `d` with `d.pos` is at most the dividend's
  bound divided by `d`, and `urem` by it at most `d - 1`; a divisor that may be 0 is refused;
* `trunc` and `zext` keep the bound (exact when the operand is, with the obligation that the
  value fits the width), `sext` too, with the obligation that the operand is below its sign bit;
* `select (icmp eq x, 0), a, b` with `x` exactly a term `c` is `Kernel.Bnd.ite0 c` of the two
  bounds (the form `select (d == 0) 1 d` that keeps a divisor nonzero, and the `select`s giving 0
  when `d` is 0);
* `sub x, m` with `m` the product `mul (zext (select (icmp eq t, 0), 0, udiv (trunc x'), d)), e`
  in that operand order (`x - (x / d) * d`, the quotient 0 when the divisor is), `x'` of `x`'s key
  (`Kernel.keyOf`), `e` and `t` exactly one term `E`, and `d` exactly `E` or `ite0 E 1 E`: at most
  `ite0 E X (E - 1)` for `x`'s bound `X`, with the obligation that `X` is below `2 ^ v` for the
  `udiv`'s width `v` (the `trunc` keeps `x`); every other `sub` is refused;
* a guard `x < b` on the operand's key (`Kernel.keyOf`): `icmp ult` taken as true or `icmp uge`
  as false, or signed (`icmp slt` as true, `icmp sge` as false) when the operand's own bound is
  below the sign bit: at most `b`'s bound minus 1. The guard's bound comes before the operand's.

The Euclid form `(x / d) * d + y` with `y < d` is these rules' sum: at `x < n` its bound
`((n - 1) / d) * d + (d - 1)` is `⌈n / d⌉ * d - 1` for `1 ≤ n` (MojoProofTest/FootIdx.lean).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A bound's term**, of the kernel's arguments: a constant, the unsigned value of a word
argument (`Kernel.wordArg`), a sum, a truncated difference, a product, a quotient (rounded down,
0 for a divisor 0) and `ite0 c a b`, `a` when `c` is 0 and `b` otherwise. -/
inductive Kernel.Bnd where
  /-- The constant `n`. -/
  | const (n : Nat)
  /-- The unsigned value of word argument `i`. -/
  | word (i : Nat)
  /-- The sum. -/
  | add (a b : Kernel.Bnd)
  /-- The difference, truncated at 0. -/
  | sub (a b : Kernel.Bnd)
  /-- The product. -/
  | mul (a b : Kernel.Bnd)
  /-- The quotient, rounded down. -/
  | div (a b : Kernel.Bnd)
  /-- `a` when `c` is 0, `b` otherwise. -/
  | ite0 (c a b : Kernel.Bnd)
  deriving DecidableEq, Repr

/-- **The value of a bound's term** at the arguments `args`, for every term: `Nat`'s operations
(`-` truncated, `/` rounded down) on the values, `Kernel.wordArg args i` for `word i`. -/
def Kernel.Bnd.eval (args : List Val) : Kernel.Bnd → Nat
  | .const n => n
  | .word i => Kernel.wordArg args i
  | .add a b => a.eval args + b.eval args
  | .sub a b => a.eval args - b.eval args
  | .mul a b => a.eval args * b.eval args
  | .div a b => a.eval args / b.eval args
  | .ite0 c a b => if c.eval args = 0 then a.eval args else b.eval args

/-- **A term with no argument**: no `word` in it. -/
def Kernel.Bnd.closed : Kernel.Bnd → Bool
  | .const _ => true
  | .word _ => false
  | .add a b | .sub a b | .mul a b | .div a b => a.closed && b.closed
  | .ite0 c a b => c.closed && a.closed && b.closed

/-- **A term evaluated to a constant when it has no argument**: `const (t.eval [])` for a closed
term `t`, `t` itself otherwise. -/
def Kernel.Bnd.norm (t : Kernel.Bnd) : Kernel.Bnd :=
  if t.closed then .const (t.eval []) else t

/-- **A term whose value is at least 1 at every argument list**: a positive constant, a sum with
such a term, a product of two, and `ite0 c a b` with `a` such a term and `b` one or `c` itself
(`b`'s value is `c`'s, not 0, when `b` is taken). A word argument may be 0, and so may a
difference and a quotient. -/
def Kernel.Bnd.pos : Kernel.Bnd → Bool
  | .const n => decide (0 < n)
  | .add a b => a.pos || b.pos
  | .mul a b => a.pos && b.pos
  | .ite0 c a b => a.pos && (b.pos || b == c)
  | _ => false

/-- **A bound on an operand**: its term `hi`, the width of the operand's word, whether the value
is the term's exactly (`exact`), and the obligations, each a term and a width `w`, that the term
is below `2 ^ w` at the arguments, under which the bound holds (`Kernel.IdxBnd.Ok`). -/
structure Kernel.IdxBnd where
  /-- The bound of term `hi`, width `width`, exactness `exact` and obligations `obl`. -/
  mk ::
  /-- The term the unsigned value is at most. -/
  hi : Kernel.Bnd
  /-- The width of the operand's word. -/
  width : Nat
  /-- Whether the unsigned value is the term's. -/
  exact : Bool
  /-- The obligations: each term below 2 to the power of its width. -/
  obl : List (Kernel.Bnd × Nat)
  deriving DecidableEq, Repr

/-- **What a bound says of a value**, at the arguments `args`: when the value is a word, it has
the bound's width, its unsigned value is at most the term's value, and is that value when the
bound is exact. Of a value that is not a word (`poison`, a vector) it says nothing. -/
def Kernel.IdxBnd.Holds (B : Kernel.IdxBnd) (args : List Val) (u : Val) : Prop :=
  ∀ w (b : BitVec w), u = .bits w b →
    w = B.width ∧ b.toNat ≤ B.hi.eval args ∧ (B.exact = true → b.toNat = B.hi.eval args)

/-- **A bound's obligations hold** at the arguments `args`: each term is below 2 to the power of
its width there. -/
def Kernel.IdxBnd.Ok (B : Kernel.IdxBnd) (args : List Val) : Prop :=
  ∀ o ∈ B.obl, o.1.eval args < 2 ^ o.2

/-- **The obligation that a term is below `2 ^ w`**: decided when the term is closed (no
obligation when it holds, `none` when it does not: a `mul` or `add` of literals that wraps is
refused), else the obligation itself. -/
def Kernel.oblig (t : Kernel.Bnd) (w : Nat) : Option (List (Kernel.Bnd × Nat)) :=
  if t.closed then (if t.eval [] < 2 ^ w then some [] else none) else some [(t, w)]

/-- **A bound with its term less 1 and its obligations**: the bound `x < b` gives on `x`, from
`b`'s bound `B`, at `B`'s width (`x` and `b` are words of one width, `icmpV`), never exact. -/
def Kernel.IdxBnd.pred (B : Kernel.IdxBnd) (os : List (Kernel.Bnd × Nat)) : Kernel.IdxBnd :=
  ⟨(Kernel.Bnd.sub B.hi (.const 1)).norm, B.width, false, os ++ B.obl⟩

/-- **The guard rule's reading of a predicate taken at a value** as `x < b`: `some false`
(unsigned) for `icmp ult` taken as true and `icmp uge` as false, `some true` (signed) for
`icmp slt` as true and `icmp sge` as false, `none` otherwise. -/
def Kernel.idxLt : ICmp → Bool → Option Bool
  | .ult, true | .uge, false => some false
  | .slt, true | .sge, false => some true
  | _, _ => none

/-- **The bound of a sum or product of width `w`**, from the operands' bounds `A` and `B` and
the term `t` of their bounds: `t`, with the obligation that `t` is below `2 ^ w` (no wrap), exact
when both are. -/
def Kernel.IdxBnd.arith (w : Nat) (A B : Kernel.IdxBnd) (t : Kernel.Bnd) : Option Kernel.IdxBnd :=
  (Kernel.oblig t.norm w).map fun os => ⟨t.norm, w, A.exact && B.exact, A.obl ++ B.obl ++ os⟩

/-- **The bound of a cast to `w` bits** keeping the value, from the operand's bound `A` and the
obligations `os` of the cast: `A`'s term, exact when `A` is, with the obligation that the term is
below `2 ^ w` (the value fits the width) then. -/
def Kernel.IdxBnd.cast (w : Nat) (A : Kernel.IdxBnd) (os : List (Kernel.Bnd × Nat)) :
    Option Kernel.IdxBnd :=
  if A.exact then (Kernel.oblig A.hi w).map fun os' => ⟨A.hi, w, true, A.obl ++ os ++ os'⟩
  else some ⟨A.hi, w, false, A.obl ++ os⟩

/-- **The range of a call's value**, for a kernel `fn` of program `P` and the call node of the
statement at `(lbl, pc)`: when that statement calls `@g` with no argument and `P` declares `g`
returning `i<w>` with a return attribute `range(i<w> lo, hi)`, `0 ≤ lo < hi ≤ 2 ^ w`, the bound
`hi - 1` at width `w` (`withAttrs` makes the value poison outside the range). -/
def Kernel.callBnd (P : Program) (fn : Func) (lbl pc : Nat) : Option Kernel.IdxBnd :=
  match fn.stmtAt lbl pc with
  | some ⟨_, .call _ _ (.fn g) [], _⟩ =>
    match P.module.funcs.find? (·.name == g) with
    | some fn' => match fn'.ret with
      | .int w =>
        match fn'.retAttrs.findSome? fun
          | .range (.int w') lo hi => if w' = w then some (lo, hi) else none
          | _ => none with
        | some (lo, hi) =>
          if 0 ≤ lo ∧ lo < hi ∧ hi ≤ 2 ^ w then some ⟨.const (hi.toNat - 1), w, false, []⟩
          else none
        | none => none
      | _ => none
    | none => none
  | _ => none

/-- **The remainder rule at `sub x, m`** of the block heading `ctx`, for every fuel and bound
`rec` of the operands: when `m` is `mul (zext (select (icmp eq t, 0), 0, udiv (trunc x'), d)), e`
(`Kernel.nodeOf` at each operand), `x'` of `x`'s key (`Kernel.keyOf`), `e` and `t` exactly one
term `E`, and `d` exactly `E` or `Kernel.Bnd.ite0 E 1 E` (`d`'s value is `E`'s when `E` is not 0):
`ite0 E X (E - 1)` at `x`'s bound's width, for `x`'s bound `X` (`x - (x / E) * E` is `x % E`, and
`x` when `E` is 0), with the obligation that `X` is below `2 ^ v` for the `udiv`'s width `v`;
`none` otherwise. -/
def Kernel.remBnd (fuel : Nat) (rec : List Summary → SVal → Option Kernel.IdxBnd)
    (ctx : List Summary) (x m : SVal) : Option Kernel.IdxBnd := do
  let (cb, .bin .mul _ _ q e) ← Kernel.nodeOf fuel ctx m | none
  let (cq, .cast .zext _ q₁) ← Kernel.nodeOf fuel cb q | none
  let (cs, .select _ c (.int _ 0) q₂) ← Kernel.nodeOf fuel cq q₁ | none
  let (cc, .icmp .eq _ t (.int _ 0)) ← Kernel.nodeOf fuel cs c | none
  let (cu, .bin .udiv _ v y d) ← Kernel.nodeOf fuel cs q₂ | none
  let (cy, .cast .trunc _ x') ← Kernel.nodeOf fuel cu y | none
  let k ← Kernel.keyOf fuel ctx x
  guard (Kernel.keyOf fuel cy x' = some k)
  let X ← rec ctx x
  let E ← rec cb e
  let T ← rec cc t
  let D ← rec cu d
  let os ← Kernel.oblig X.hi v
  if E.exact ∧ T.exact ∧ D.exact ∧ T.hi = E.hi ∧
      (D.hi = E.hi ∨ D.hi = (Kernel.Bnd.ite0 E.hi (.const 1) E.hi).norm) then
    some ⟨(Kernel.Bnd.ite0 E.hi X.hi (.sub E.hi (.const 1))).norm, X.width, false,
      X.obl ++ E.obl ++ T.obl ++ D.obl ++ os⟩
  else none

/-- **The rules at a node** of the block heading `ctx`, for every program `P`, kernel `fn`, fuel
and bound `rec` of the operands (of the blocks of the path): `add`, `mul`, `udiv`, `urem`,
`sub` (the remainder rule, `Kernel.remBnd`), `trunc`, `zext`, `sext`, `select` on
`icmp eq x, 0` and a call with a `range`, as the module's docstring says; `none` for every other
node. -/
def Kernel.idxNode (P : Program) (fn : Func) (fuel : Nat)
    (rec : List Summary → SVal → Option Kernel.IdxBnd) (ctx : List Summary) :
    SNode → Option Kernel.IdxBnd
  | .bin .add _ w a b => do
    let A ← rec ctx a
    let B ← rec ctx b
    Kernel.IdxBnd.arith w A B (.add A.hi B.hi)
  | .bin .mul _ w a b => do
    let A ← rec ctx a
    let B ← rec ctx b
    Kernel.IdxBnd.arith w A B (.mul A.hi B.hi)
  | .bin .udiv _ w a b => do
    let A ← rec ctx a
    let B ← rec ctx b
    if B.exact ∧ B.hi.pos then
      some ⟨(Kernel.Bnd.div A.hi B.hi).norm, w, A.exact, A.obl ++ B.obl⟩
    else none
  | .bin .urem _ w _ b => do
    let B ← rec ctx b
    if B.exact ∧ B.hi.pos then some ⟨(Kernel.Bnd.sub B.hi (.const 1)).norm, w, false, B.obl⟩
    else none
  | .bin .sub _ _ a b => Kernel.remBnd fuel rec ctx a b
  | .cast .trunc w a | .cast .zext w a => do
    Kernel.IdxBnd.cast w (← rec ctx a) []
  | .cast .sext w a => do
    let A ← rec ctx a
    let os ← Kernel.oblig A.hi (A.width - 1)
    Kernel.IdxBnd.cast w A os
  | .select _ c a b => do
    let (ctx₁, .icmp .eq _ x (.int _ 0)) ← Kernel.nodeOf fuel ctx c | none
    let X ← rec ctx₁ x
    let A ← rec ctx a
    let B ← rec ctx b
    if X.exact ∧ A.width = B.width then
      some ⟨(Kernel.Bnd.ite0 X.hi A.hi B.hi).norm, A.width, A.exact && B.exact,
        X.obl ++ A.obl ++ B.obl⟩
    else none
  | .call lbl pc => Kernel.callBnd P fn lbl pc
  | _ => none

/-- **The rules at an operand** of the block heading `ctx`: a literal, a register of the path's
start naming an integer parameter, and a node's rules (`Kernel.idxNode`, at the node
`Kernel.nodeOf` reads); `none` otherwise. -/
def Kernel.idxStep (P : Program) (fn : Func) (fuel : Nat)
    (rec : List Summary → SVal → Option Kernel.IdxBnd) (ctx : List Summary) (v : SVal) :
    Option Kernel.IdxBnd :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => (Kernel.paramOf fn r).bind fun q => match fn.params[q]? with
    | some ⟨.int w, _, _⟩ => some ⟨.word q, w, true, []⟩
    | _ => none
  | some (.inr (_, .int w i)) => some ⟨.const (BitVec.ofInt w i).toNat, w, true, []⟩
  | _ => (Kernel.nodeOf fuel ctx v).bind fun n => Kernel.idxNode P fn fuel rec n.1 n.2

/-- **The guard rule at an operand** of the block heading `ctx`, for the guards `gs` and the
operand's own bound `own` (`Kernel.idxStep`'s): the first guard whose condition is
`icmp p x b` with `x` of the operand's key (`Kernel.keyOf`) and `p` taken at a value that
`Kernel.idxLt` reads as `x < b`: `b`'s bound less 1 (`Kernel.IdxBnd.pred`), for a signed
comparison with the obligation that `own`'s term is below the sign bit (and `own`'s). -/
def Kernel.idxGuard (fuel : Nat) (gs : List (List Summary × SVal × Bool))
    (rec : List Summary → SVal → Option Kernel.IdxBnd) (ctx : List Summary) (v : SVal)
    (own : Option Kernel.IdxBnd) : Option Kernel.IdxBnd := do
  let k ← Kernel.keyOf fuel ctx v
  gs.findSome? fun g => match Kernel.nodeOf fuel g.1 g.2.1 with
    | some (ctx₁, .icmp p _ x b) =>
      if Kernel.keyOf fuel ctx₁ x = some k then
        match Kernel.idxLt p g.2.2 with
        | some false => (rec ctx₁ b).map (·.pred [])
        | some true => do
          let O ← own
          let B ← rec ctx₁ b
          let os ← Kernel.oblig O.hi (B.width - 1)
          some (B.pred (O.obl ++ os))
        | none => none
      else none
    | _ => none

/-- **An upper bound on an operand along a path**, for every program `P`, kernel `fn`, fuel,
guards `gs` and depth: the guard rule's (`Kernel.idxGuard`) or else the operand's own
(`Kernel.idxStep`), each operand below read at one depth less; `none` at depth 0. The bound's
theorem is `Kernel.idxUb_holds` (MojoProof/Kernels/FootIdxEval.lean). -/
def Kernel.idxUb (P : Program) (fn : Func) (fuel : Nat) (gs : List (List Summary × SVal × Bool)) :
    Nat → List Summary → SVal → Option Kernel.IdxBnd
  | 0, _, _ => none
  | d + 1, ctx, v =>
    let own := Kernel.idxStep P fn fuel (Kernel.idxUb P fn fuel gs d) ctx v
    (Kernel.idxGuard fuel gs (Kernel.idxUb P fn fuel gs d) ctx v own).or own

end MojoProof.Sym
