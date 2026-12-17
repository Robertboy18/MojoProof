module

public import GPUCore.Num.Profile
public import GPUCore.Num.FDPA

/-!
# Order sets, the error bound over an order set, integer wrapping and exactness on a grid

REDESIGN.md sections 7.5, 7.6 and 7.8 (the design notes) over the trees `FTree fo ι` of
GPUCore/Num/Rule.lean, for every format, every leaf type and every size.

* `FTree.leaves`, `FTree.depth` and `FTree.bindLeaves`: the leaves of a tree left to right (at a
  fused node, those of the accumulator, then those of the terms), the largest number of nodes on a
  path from the root to a leaf, and the tree with each leaf replaced by a tree. `FTree.AddsBy P t`:
  every node of `t` is a two-operand addition whose rule satisfies `P`.
* `OrderSet fo ι`: section 7.6's order set: a list of leaves, a set of trees, each of whose leaves
  are a permutation of that list (`once`), and a depth bounding every tree's (`depth_le`). It
  takes the format `fo`, since an `FTree fo ι` carries the rules of its nodes in `fo`; the trees
  stay a `Set`, as in 7.6. Its constructors, each with its depth:
  - `OrderSet.fixedTree t`: the one tree `t`, depth `t.depth`.
  - `OrderSet.chainPerm r xs`: every chain `((a + b₁) + b₂) + ⋯` of the leaves `xs` in any order
    (atomics, locks), depth `xs.length - 1`; each chain has depth its length less one
    (`FTree.depth_chain`).
  - `OrderSet.butterfly r W offs h`: the trees of the `W` lanes after the butterfly stages `offs`
    (`shfl.xor` reductions), depth `offs.length` (`FTree.depth_bfly`). The premise `h` is that each
    lane's leaves are a permutation of the lanes, decided at each instance (`FTree.bflyLeaves`).
  - `OrderSet.graft O I D hD`: the trees of `O` with each leaf `i` replaced by a tree of `I i`,
    whose depths are at most `D`: depth `O.depth + D` (`FTree.depth_bindLeaves_le`).
  - `OrderSet.fdpaChain p c Bs`: the chain of fused nodes of the FDPA `p` over the blocks `Bs`
    from the accumulator leaf `c`, depth `Bs.length` (`FTree.depth_fusedChain`). The blocks are
    the constructor's argument: a row splits its `K` products into blocks of `p.L`.
  - `OrderSet.anyTree P xs`: every two-operand tree over `xs` whose rules satisfy `P` (XLA,
    linalg, PyTorch), depth `xs.length - 1` (`FTree.AddsBy.depth_lt`).
  `intWrap` is not a constructor here: section 7.8 states it of the integer rule, not of an order
  (`OrderSet.intWrap_orderFree` holds over every order set).
* `FTree.Yields v t y`: under the leaf values `v`, the tree `t` can return the real `y`: an
  addition under the rule `r` returns the value of a word meeting `r`'s clause (`NumRule.Meets`,
  GPUCore/Num/Profile.lean) at the exact sum of its operands' values, and a fused node of the FDPA
  `p` whose terms are leaves valued as the exact products of pairs `ps` of input words returns
  `p.stepVal c ps` (GPUCore/Num/FDPA.lean) onto the value `c` its accumulator returns
  (R-ORDER-FUSED; audit GPU-14B: until round 111 a fused node returned no value).
  `FTree.ErrsWithin u η t`: every addition of `t` errs within `u · |x| + η` (`NumRule.ErrLe`) and
  every fused node's block within `u` times its addends' magnitudes plus `η`
  (`FDPA.BlockErrLe`), which a simple FDPA's block does at `FDPA.rate p` and `FDPA.slack p`
  (`FDPA.blockErrLe_of_simple`, from `FDPA.step_error`).
* `NumRule.ErrLe r u η`: every word meeting `r` at a real `x` is within `u · |x| + η` of `x`;
  `cr m` at FloatLib's constants of the mode `m` (`NumRule.errLe_cr`), `faithful` at those of a
  directed mode (`NumRule.errLe_faithful`). `NumRule.FixesGrid r`: every word meeting `r` at a
  value of the grid is that value (`cr m`, `faithful`).
* `FTree.intVal R v t`: the integer the tree `t` gives under the integer rule `R` (R-ORDER-INT).
* `SpreadCert xs`: section 7.5's certificate: a power of two `2 ^ q` of which every value of `xs`
  is an integer multiple, and a bound `M` on `Σ |x|`.
* `FDPA.blockRefExp p c ps`: the reference exponent `e_ref` that `FDPA.blockVal`
  (GPUCore/Num/FDPA.lean) aligns one block to, at the exponent source of `p.alignRef`
  (R-ORDER-FUSED). `FDPA.ChainDivides p q c Bs`: along the blocks `Bs` from `c`, every block's
  `e_ref - F ≤ q` at the exact accumulator so far.

## Main statements

* `OrderSet.abs_sub_sum_le_errsWithin`: for every order set, every tree of it each of whose nodes
  errs within `u` and `η` (`FTree.ErrsWithin`, fused nodes included), every leaf valuation and
  every value the tree yields,
  `|y - Σ v| ≤ ((1 + u) ^ depth - 1) · Σ |v| + (n - 1) (1 + u) ^ depth · η` with `n` leaves.
  At an FDPA chain: `FTree.yields_fusedChain`, the chain `FTree.fusedChain p c Bs` over blocks
  valued as exact products yields `FDPA.chainVal` (the value `FDPA.dot_error` bounds), and
  `OrderSet.fdpaChain_abs_sub_sum_le`, for every simple FDPA and nonempty blocks of at most `L`
  leaves, the bound at `u = FDPA.rate p`, `η = FDPA.slack p` and the depth `Bs.length`.
  `OrderSet.abs_sub_sum_le` is its case of two-operand trees whose additions err by at most
  `u · |x| + η`.
  `OrderSet.abs_sub_sum_le_nearest` is the case of nearest-even additions, with FloatLib's
  `unitRoundoffAt` and `underflowErrorAt`, and `OrderSet.abs_sub_sum_le_faithful` that of
  additions each correctly rounded in some mode or faithful, with the constants of a directed
  mode, twice those. The corollaries at two order sets: `OrderSet.chainPerm_abs_sub_sum_le`
  (depth `n - 1`) and `OrderSet.bflyChains_abs_sub_sum_le`, a butterfly over `W` lanes with a
  chain of `m` values at each lane (depth `offs.length + (m - 1)`). `OrderSet.splitK C r m`: a
  split-K reduction, the graft of a combining order set `C` over the partial indices with, at
  partial `i`, the chains in any order of its `m` contiguous leaves `m i + k`
  (`OrderSet.chunkLeaves`), depth `C.depth + (m - 1)`; `OrderSet.addsBy_of_mem_splitK`: its trees
  add under `P` when those of `C` do and `P r`. The bound is the classical
  one in the depth (Higham, *Accuracy and Stability of Numerical Algorithms*, 2002, §4.2). The sharp
  bound `(n - 1) · u` in the number of leaves (S. M. Rump, *Error estimation of floating-point
  summation and dot product*, BIT 52 (2012); C.-P. Jeannerod and S. M. Rump, SIAM J. Matrix Anal.
  Appl. 34 (2013)) is proved in round 100 for chains: `FTree.abs_sub_sum_le_chain`, for every rule
  whose words err by at most `u · |x| + η` and are nearest among its values (`NumRule.NearestLe`,
  met by nearest-even rounding, `NumRule.nearestLe_cr_nearest`),
  `|y - Σ v| ≤ (n - 1) · u · Σ |v| + (n - 1) (1 + u) ^ (n - 1) · η`, and
  `OrderSet.chainPerm_abs_sub_sum_le_sharp` at every chain in any order under nearest-even
  additions; and for every tree (Jeannerod and Rump's bound for summation in any order):
  `FTree.Yields.abs_sub_sum_le_tree`, for the same rules,
  `|y - Σ v| ≤ (n - 1) · u · Σ |v| + (n - 1) (1 + u) ^ D · η` at every `D` at or above the depth,
  and `OrderSet.abs_sub_sum_le_tree` at every nearest-even tree of every order set. At a chain
  `FTree.chain r a bs`, `n - 1 = bs.length` is the depth (`FTree.depth_chain`), so the tree bound
  at `D = bs.length` is the chain bound, under the same premises; the chain theorems keep their
  own proofs (Rump's induction). Round 100's `FTree.Yields.abs_sub_sum_le_sharp`, with
  `(n - 1) · 2 ^ D · η` for `u ≤ 1`, is the tree bound's corollary at `1 + u ≤ 2`, and
  `OrderSet.abs_sub_sum_le_sharp` is that at every nearest-even tree of every order set. FloatLib
  proves the chain case at word level, without `η`, as `Model.abs_toReal_foldl_add_sub_le`. The
  other sharp bound, `h · u` in the depth `h` at every order set for nearest rounding (M. Lange and
  S. M. Rump, *Sharp estimates for perturbation errors in summations*, Math. Comp. 88 (2019)), is a
  target, not proved here; it is below `(n - 1) · u` at every tree of depth below `n - 1`.
  The inner-product part (Jeannerod and Rump's `n · u` over rounded leaves for chains and for
  every tree, `NumRule.errLe_cr_nearest_div`, `NumRule.KeepsPow2` and
  `NumRule.abs_sub_le_sub_ufp`) moved to GPUCore/Num/Dot.lean in round 102, unchanged; the four
  helpers both parts use, `abs_sum_map_le`, `chain_append_singleton`, `yields_chain_met` and
  `yields_met_of_two_le`, are public since then.
* `OrderSet.abs_sub_sum_le_of_nonneg`: at leaf values nonnegative and at most `B` (sums of squares),
  the same bound with `Σ v` for `Σ |v|`, the range bound
  `|y| ≤ (1 + u) ^ depth · (n · B + (n - 1) · η)` and `0 ≤ Σ v`: the machine-free sum-of-squares
  part of the TxVerify adapter's `rms_family` (its RmsFamily.lean, since deleted) over every
  order set. The adapter did not restate it: it built on Lean v4.35, GPUCore then on v4.36. The whole RMSNorm family over every tree of every order set, after the
  sum, is
  `OrderSet.rms_family` (GPUCore/Num/Rms.lean).
* `OrderSet.intVal_wrap`: for every order set, width `w`, integer valuation and tree, wrapping
  addition gives `Int.bmod (Σ v) (2 ^ w)`; so `OrderSet.intWrap_orderFree`: every two trees of an
  order set give the same integer. `OrderSet.intVal_satfinite`: saturation to `[lo, hi]` gives the
  exact sum under the certificate `Σ |v| ≤ C` with `lo ≤ -C` and `C ≤ hi`, so it is order-free
  too (section 7.8's `|c| + Σ |ab| ≤ MAX_INT32`).
* `OrderSet.exact_of_cert`: for every order set, every format, every `SpreadCert` of the leaf
  values with `2 ^ q` at or above the least subnormal and `M < 2 ^ p · 2 ^ q` (`p` the precision),
  every value that a tree whose additions fix the grid yields is the exact sum: every partial sum
  is `k · 2 ^ q` with `|k| < 2 ^ p`, a value of the format (`genericRepresentable_int_mul_zpow`).
  `OrderSet.exact_of_cert_cr` is the case of additions correctly rounded in any mode or faithful.
  It does not give a value: with additions correctly rounded, faithful or exact, `Yields` takes
  finite words (`NumRule.Meets` asks for one under those rules), and with `M` above the largest
  finite value there may be none (binary16, two leaves `2 ^ 15`, `q = 15`,
  `M = 2 ^ 16`; `OrderSet.not_yields_of_cert`: no tree whose additions are correctly rounded,
  faithful or exact yields a value where `|Σ v|` exceeds the largest finite value). Under section
  7.5's condition (iii), `M` at most the largest finite value, a value exists:
  `OrderSet.yields_of_cert`, for additions that fix the grid and have a finite word at every value
  of the format in range (`NumRule.MeetsGrid`: `cr m`, `faithful` and `exact`,
  `NumRule.fixesGrid_meetsGrid`), says every tree yields `Σ v` and only `Σ v`, and
  `OrderSet.exists_word_of_cert` gives a finite word of value `Σ v` that the tree yields; `_cr` for
  additions correctly rounded, faithful or exact. The FDPA chain's word, at every addend timing and
  interleave, is `FDPA.word_of_cert` (GPUCore/Num/Rms.lean), which needs GPUCore/Num/Rows.lean.
  `not_exact_of_grid_three` is why the grid is a power of two (the reviewers' counterexample, section 7.5):
  for every format of precision `p ≥ 3` whose least subnormal exponent is at most 1, the multiples
  `3 · 2 ^ (p-1)` and `3` of the grid `3` have `|3 · 2 ^ (p-1)| + |3| < 2 ^ p · 3`, but their sum is
  odd in the binade of ulp 2, so no rounding returns it; at binary32, `25165827`.
* `FDPA.blockVal_eq_of_cert`: section 7.5's conditions (i) and (ii) at one fused block. For every
  FDPA, input format, accumulator `c` and pairs `ps`, a `SpreadCert` of `c` and the read products
  with `2 ^ q` at or above the least subnormal of `out`, `M < 2 ^ p · 2 ^ q`, and `alignDivides`
  (`e - F ≤ q` for the block's `e_ref = FDPA.blockRefExp`) give `blockVal c ps = c + Σ ab`: every
  addend is fixed by the alignment, and the exact sum is a value of `out`.
  `FDPA.chainVal_eq_of_cert`: the same along `FDPA.chainVal` for an FDPA whose addend is in the
  block and which does not interleave, with one certificate of `c` and the read products of all
  the blocks and `FDPA.ChainDivides`: `chainVal c Bs = c + Σ ab` over every block. These are
  reals. For every FDPA, at every addend timing and interleave, the chain's value and, under `M`
  at most the largest finite value of `out`, its finite word are `FDPA.chain_of_cert` and
  `FDPA.word_of_cert` (GPUCore/Num/Rms.lean), with `alignDivides` at every fused block of every
  invocation (`FDPA.StepsDivide`) for `FDPA.ChainDivides`.

## Readings

* R-ORDER-FUSED: a fused node of the FDPA `p` yields under `FTree.Yields` exactly when its terms
  are leaves whose values are the exact products of pairs `ps` of input words (`FDPA.exactProds`)
  and its accumulator yields a value `c`; it yields `p.stepVal c ps`, one invocation of `p`, as
  `FDPA.step_error` and `FDPA.dot_error` (GPUCore/Num/FDPA.lean) read it. A fused node whose terms
  are not leaves (a rounded subtree is not an exact product of input words) yields nothing, and so
  does one whose leaves are not valued as such products. The worst-case bound composes through
  fused nodes (`FTree.ErrsWithin`, `OrderSet.abs_sub_sum_le_errsWithin`): a block of `k` leaf
  terms errs within `u · (|c| + Σ |ab|) + η` (`FDPA.BlockErrLe`), for a simple FDPA at
  `FDPA.rate p` and `FDPA.slack p`, and counts as `k` leaves and one `η`. The sharp bounds
  (`FTree.abs_sub_sum_le_chain`, `FTree.Yields.abs_sub_sum_le_tree`), `exact_of_cert`,
  `yields_of_cert` and GPUCore/Num/Rms.lean's bounds stay stated for two-operand trees
  (`FTree.AddsBy`); at an FDPA chain the word of the chain and its exactness on a grid are
  `FDPA.chain_of_cert` and `FDPA.word_of_cert` (GPUCore/Num/Rms.lean). Section 7.5's
  `alignDivides` (`e_ref - F ≤ q`) is read at one block
  of `FDPA.blockVal` (`FDPA.blockVal_eq_of_cert`): `e_ref` is `FDPA.blockRefExp`, `AlignRule.ref`
  at the largest operand exponent of `inAddends` when `alignRef.atOperands` and at the largest
  value exponent `topExp` of the accumulator and the read products otherwise, with the subnormal
  flag `blockVal` passes; the certificate is on the read products `inVal a · inVal b`, so section
  7.5's (iv) is that they are the certified leaves. Along `FDPA.chainVal` it is read at each
  block's exact accumulator so far (`FDPA.ChainDivides`, `FDPA.chainVal_eq_of_cert`), and at
  every addend timing and interleave at each fused block of each invocation as `FDPA.stepVal`
  runs it (`FDPA.StepDivides`, GPUCore/Num/Rms.lean): with a late addend the blocks start from
  `0`, so the addend is not among the aligned addends, and with `interleave = some .alternate`
  the second block starts from the first block's exact value. It is not composed into
  `OrderSet.exact_of_cert`, which stays two-operand.
* R-ORDER-INT: `FTree.intVal` reads every leaf through the rule (`IntRule.fit`: a leaf is held in
  a register of the rule's width) and a fused node as the rule applied to the exact integer sum of
  its accumulator and terms (an integer fused dot product is exact before it wraps or saturates).
  The rules of the nodes in `fo` are not read: the integer rule is one for the whole tree.
* R-ORDER-BFLY: at a butterfly stage of offset `o`, lane `i` adds its own value (left operand)
  and lane `i xor o`'s (right operand), `v += __shfl_xor_sync(mask, v, o)`.
* R-ORDER-CHAIN: a chain starts from one of its leaves (`FTree.chain r a bs`); atomics onto an
  initialised accumulator are the chain whose first leaf is the accumulator.

The file imports only GPUCore/Num/Profile.lean and GPUCore/Num/FDPA.lean, as every GPUCore
module imports only Lean core, Mathlib, FloatLib and GPUCore.
-/

@[expose] public section

namespace GPUCore.Num

open FloatLib.Floats.Formats.BinaryInterchange FloatLib.Floats.Formats.Flocq
open FloatLib.Numerics (binaryRadix)

variable {fo : FloatFormat} {ι κ : Type}

/-! ## Leaves, depth and grafting -/

namespace FTree

mutual
/-- The leaves of a tree, left to right; at a fused node, those of the accumulator, then those of
the terms in order. -/
def leaves : FTree fo ι → List ι
  | .leaf i => [i]
  | .add _ l r => leaves l ++ leaves r
  | .fused _ ts acc => leaves acc ++ leavesList ts
/-- The leaves of a list of trees, in order. -/
def leavesList : List (FTree fo ι) → List ι
  | [] => []
  | t :: ts => leaves t ++ leavesList ts
end

mutual
/-- The depth of a tree: the largest number of nodes on a path from the root to a leaf. -/
def depth : FTree fo ι → ℕ
  | .leaf _ => 0
  | .add _ l r => max (depth l) (depth r) + 1
  | .fused _ ts acc => max (depth acc) (depthList ts) + 1
/-- The largest depth of a list of trees, `0` for the empty list. -/
def depthList : List (FTree fo ι) → ℕ
  | [] => 0
  | t :: ts => max (depth t) (depthList ts)
end

mutual
/-- The tree with each leaf `i` replaced by the tree `σ i`. -/
def bindLeaves (σ : ι → FTree fo κ) : FTree fo ι → FTree fo κ
  | .leaf i => σ i
  | .add r l r' => .add r (bindLeaves σ l) (bindLeaves σ r')
  | .fused p ts acc => .fused p (bindLeavesList σ ts) (bindLeaves σ acc)
/-- `bindLeaves σ` on each tree of a list. -/
def bindLeavesList (σ : ι → FTree fo κ) : List (FTree fo ι) → List (FTree fo κ)
  | [] => []
  | t :: ts => bindLeaves σ t :: bindLeavesList σ ts
end

mutual
/-- The leaves of `t.bindLeaves σ` are those of the trees `σ i` at the leaves `i` of `t`, in
order, for every tree and every `σ`. -/
theorem leaves_bindLeaves (σ : ι → FTree fo κ) :
    ∀ t : FTree fo ι, (t.bindLeaves σ).leaves = t.leaves.flatMap fun i => (σ i).leaves
  | .leaf i => by simp [bindLeaves, leaves]
  | .add r l r' => by simp [bindLeaves, leaves, leaves_bindLeaves σ l, leaves_bindLeaves σ r']
  | .fused p ts acc => by
    simp [bindLeaves, leaves, leaves_bindLeaves σ acc, leavesList_bindLeavesList σ ts]
/-- `leaves_bindLeaves` on a list of trees. -/
theorem leavesList_bindLeavesList (σ : ι → FTree fo κ) :
    ∀ ts : List (FTree fo ι),
      leavesList (bindLeavesList σ ts) = (leavesList ts).flatMap fun i => (σ i).leaves
  | [] => by simp [bindLeavesList, leavesList]
  | t :: ts => by
    simp [bindLeavesList, leavesList, leaves_bindLeaves σ t, leavesList_bindLeavesList σ ts]
end

mutual
/-- **Grafting adds depths**: for every tree `t` and every `σ` whose trees at the leaves of `t`
have depth at most `D`, `t.bindLeaves σ` has depth at most `t.depth + D`. -/
theorem depth_bindLeaves_le (σ : ι → FTree fo κ) {D : ℕ} :
    ∀ t : FTree fo ι, (∀ i ∈ t.leaves, (σ i).depth ≤ D) → (t.bindLeaves σ).depth ≤ t.depth + D
  | .leaf i, h => by simpa [bindLeaves, depth, leaves] using h i (by simp [leaves])
  | .add r l r', h => by
    have hl := depth_bindLeaves_le σ l fun i hi => h i (by simp [leaves, hi])
    have hr := depth_bindLeaves_le σ r' fun i hi => h i (by simp [leaves, hi])
    simp only [bindLeaves, depth]
    omega
  | .fused p ts acc, h => by
    have ha := depth_bindLeaves_le σ acc fun i hi => h i (by simp [leaves, hi])
    have hts := depthList_bindLeavesList_le σ ts fun i hi => h i (by simp [leaves, hi])
    simp only [bindLeaves, depth]
    omega
/-- `depth_bindLeaves_le` on a list of trees. -/
theorem depthList_bindLeavesList_le (σ : ι → FTree fo κ) {D : ℕ} :
    ∀ ts : List (FTree fo ι), (∀ i ∈ leavesList ts, (σ i).depth ≤ D) →
      depthList (bindLeavesList σ ts) ≤ depthList ts + D
  | [], _ => by simp [bindLeavesList, depthList]
  | t :: ts, h => by
    have h1 := depth_bindLeaves_le σ t fun i hi => h i (by simp [leavesList, hi])
    have h2 := depthList_bindLeavesList_le σ ts fun i hi => h i (by simp [leavesList, hi])
    simp only [bindLeavesList, depthList]
    omega
end

/-- Every node of the tree is a two-operand addition whose rule satisfies `P`. -/
inductive AddsBy (P : NumRule fo → Prop) : FTree fo ι → Prop
  | leaf (i : ι) : AddsBy P (.leaf i)
  | add {r : NumRule fo} {l r' : FTree fo ι} : P r → AddsBy P l → AddsBy P r' →
      AddsBy P (.add r l r')

/-- `AddsBy` is monotone in the predicate, for every tree. -/
theorem AddsBy.mono {P Q : NumRule fo → Prop} (hPQ : ∀ r, P r → Q r) {t : FTree fo ι}
    (h : t.AddsBy P) : t.AddsBy Q := by
  induction h with
  | leaf i => exact .leaf i
  | add hr _ _ ihl ihr => exact .add (hPQ _ hr) ihl ihr

/-- **A two-operand tree has fewer levels than leaves**: for every two-operand tree,
`t.depth < t.leaves.length`. -/
theorem AddsBy.depth_lt {P : NumRule fo → Prop} {t : FTree fo ι} (h : t.AddsBy P) :
    t.depth < t.leaves.length := by
  induction h with
  | leaf i => simp [depth, leaves]
  | add _ _ _ ihl ihr =>
    simp only [depth, leaves, List.length_append]
    omega

/-- Grafting two-operand trees onto a two-operand tree gives a two-operand tree, for every `P`. -/
theorem AddsBy.bindLeaves {P : NumRule fo → Prop} {σ : ι → FTree fo κ} {t : FTree fo ι}
    (ht : t.AddsBy P) : (∀ i ∈ t.leaves, (σ i).AddsBy P) → (t.bindLeaves σ).AddsBy P := by
  induction ht with
  | leaf i => exact fun h => by simpa [FTree.bindLeaves] using h i (by simp [leaves])
  | add hr _ _ ihl ihr =>
    intro h
    simp only [FTree.bindLeaves]
    exact .add hr (ihl fun i hi => h i (by simp [leaves, hi]))
      (ihr fun i hi => h i (by simp [leaves, hi]))

/-! ## Chains, butterflies and FDPA chains -/

/-- The chain `((a + b₁) + b₂) + ⋯` from the leaf `a` over the leaves `bs`, each addition under
`r` (R-ORDER-CHAIN). -/
def chain (r : NumRule fo) (a : ι) (bs : List ι) : FTree fo ι :=
  bs.foldl (fun t b => .add r t (.leaf b)) (.leaf a)

private theorem foldl_chain (r : NumRule fo) :
    ∀ (bs : List ι) (t : FTree fo ι),
      (bs.foldl (fun t b => .add r t (.leaf b)) t).leaves = t.leaves ++ bs ∧
      (bs.foldl (fun t b => .add r t (.leaf b)) t).depth = t.depth + bs.length ∧
      (t.AddsBy (· = r) → (bs.foldl (fun t b => .add r t (.leaf b)) t).AddsBy (· = r))
  | [], t => by simp
  | b :: bs, t => by
    obtain ⟨h1, h2, h3⟩ := foldl_chain r bs (.add r t (.leaf b))
    refine ⟨?_, ?_, fun ht => h3 (.add rfl ht (.leaf b))⟩
    · simp [h1, leaves]
    · simp only [List.foldl_cons, h2, depth, List.length_cons]
      omega

/-- The leaves of `chain r a bs` are `a :: bs`, for every rule and size. -/
theorem leaves_chain (r : NumRule fo) (a : ι) (bs : List ι) : (chain r a bs).leaves = a :: bs := by
  rw [chain, (foldl_chain r bs (.leaf a)).1]
  simp [leaves]

/-- **The depth of a chain** is its number of additions, for every rule and size. -/
theorem depth_chain (r : NumRule fo) (a : ι) (bs : List ι) : (chain r a bs).depth = bs.length := by
  rw [chain, (foldl_chain r bs (.leaf a)).2.1]
  simp [depth]

/-- Every addition of `chain r a bs` is under `r`. -/
theorem addsBy_chain (r : NumRule fo) (a : ι) (bs : List ι) : (chain r a bs).AddsBy (· = r) :=
  (foldl_chain r bs (.leaf a)).2.2 (.leaf a)

/-- The tree lane `i` holds after the butterfly stages `os` given last stage first: at a stage of
offset `o` lane `i` adds its own value and lane `i xor o`'s, under `r` (R-ORDER-BFLY). -/
def bflyRev (r : NumRule fo) : List ℕ → ℕ → FTree fo ℕ
  | [], i => .leaf i
  | o :: os, i => .add r (bflyRev r os i) (bflyRev r os (i ^^^ o))

/-- The tree lane `i` holds after the butterfly stages `offs`, in stage order. -/
def bfly (r : NumRule fo) (offs : List ℕ) (i : ℕ) : FTree fo ℕ := bflyRev r offs.reverse i

/-- The lanes whose values reach lane `i` after the stages `os`, given last stage first, with
repetition: the leaves of `bflyRev` (`leaves_bflyRev`), with no rule. -/
def bflyLeavesRev : List ℕ → ℕ → List ℕ
  | [], i => [i]
  | o :: os, i => bflyLeavesRev os i ++ bflyLeavesRev os (i ^^^ o)

/-- The lanes whose values reach lane `i` after the stages `offs`, in stage order. -/
def bflyLeaves (offs : List ℕ) (i : ℕ) : List ℕ := bflyLeavesRev offs.reverse i

/-- The leaves of `bflyRev r os i` do not depend on the rule. -/
theorem leaves_bflyRev (r : NumRule fo) :
    ∀ (os : List ℕ) (i : ℕ), (bflyRev r os i).leaves = bflyLeavesRev os i
  | [], i => by simp [bflyRev, bflyLeavesRev, leaves]
  | o :: os, i => by simp [bflyRev, bflyLeavesRev, leaves, leaves_bflyRev r os]

private theorem depth_addsBy_bflyRev (r : NumRule fo) :
    ∀ (os : List ℕ) (i : ℕ), (bflyRev r os i).depth = os.length ∧ (bflyRev r os i).AddsBy (· = r)
  | [], i => ⟨by simp [bflyRev, depth], .leaf i⟩
  | o :: os, i => by
    obtain ⟨h1, h2⟩ := depth_addsBy_bflyRev r os i
    obtain ⟨h3, h4⟩ := depth_addsBy_bflyRev r os (i ^^^ o)
    exact ⟨by simp [bflyRev, depth, h1, h3], .add rfl h2 h4⟩

/-- **The depth of a butterfly** is its number of stages, for every rule, offset list and lane. -/
theorem depth_bfly (r : NumRule fo) (offs : List ℕ) (i : ℕ) :
    (bfly r offs i).depth = offs.length := by
  simpa [bfly] using (depth_addsBy_bflyRev r offs.reverse i).1

/-- Every addition of a butterfly is under `r`. -/
theorem addsBy_bfly (r : NumRule fo) (offs : List ℕ) (i : ℕ) : (bfly r offs i).AddsBy (· = r) :=
  (depth_addsBy_bflyRev r offs.reverse i).2

/-- The chain of fused nodes of the FDPA `p` over the blocks `Bs` from the accumulator leaf `c`:
each block a fused node whose terms are the block's leaves, onto the last. -/
def fusedChain (p : FDPA) (c : ι) (Bs : List (List ι)) : FTree fo ι :=
  Bs.foldl (fun t B => .fused p (B.map .leaf) t) (.leaf c)

private theorem leavesList_depthList_map_leaf :
    ∀ B : List ι, leavesList (B.map (.leaf : ι → FTree fo ι)) = B ∧
      depthList (B.map (.leaf : ι → FTree fo ι)) = 0
  | [] => by simp [leavesList, depthList]
  | b :: B => by
    obtain ⟨h1, h2⟩ := leavesList_depthList_map_leaf B
    simp [leavesList, depthList, leaves, depth, h1, h2]

private theorem foldl_fusedChain (p : FDPA) :
    ∀ (Bs : List (List ι)) (t : FTree fo ι),
      (Bs.foldl (fun t B => .fused p (B.map .leaf) t) t).leaves = t.leaves ++ Bs.flatten ∧
      (Bs.foldl (fun t B => .fused p (B.map .leaf) t) t).depth = t.depth + Bs.length
  | [], t => by simp
  | B :: Bs, t => by
    obtain ⟨h1, h2⟩ := foldl_fusedChain p Bs (.fused p (B.map .leaf) t)
    obtain ⟨h3, h4⟩ := leavesList_depthList_map_leaf (fo := fo) B
    refine ⟨by simp [h1, leaves, h3], ?_⟩
    simp only [List.foldl_cons, h2, depth, h4, List.length_cons]
    omega

/-- The leaves of an FDPA chain are the accumulator, then the blocks in order, for every FDPA and
every block list. -/
theorem leaves_fusedChain (p : FDPA) (c : ι) (Bs : List (List ι)) :
    (fusedChain p c Bs : FTree fo ι).leaves = c :: Bs.flatten := by
  rw [fusedChain, (foldl_fusedChain p Bs (.leaf c)).1]
  simp [leaves]

/-- **The depth of an FDPA chain** is its number of blocks, for every FDPA and block list. -/
theorem depth_fusedChain (p : FDPA) (c : ι) (Bs : List (List ι)) :
    (fusedChain p c Bs : FTree fo ι).depth = Bs.length := by
  rw [fusedChain, (foldl_fusedChain p Bs (.leaf c)).2]
  simp [depth]

end FTree

/-! ## Order sets -/

/-- An order set (REDESIGN.md section 7.6): the leaves, a set of trees each of whose leaves are a
permutation of them, and a depth bounding every tree's. -/
structure OrderSet (fo : FloatFormat) (ι : Type) where
  /-- The leaves. -/
  leaves : List ι
  /-- The trees. -/
  trees : Set (FTree fo ι)
  /-- Each tree has each leaf once. -/
  once : ∀ t ∈ trees, t.leaves.Perm leaves
  /-- A bound on the trees' depths. -/
  depth : ℕ
  /-- Every tree's depth is at most `depth`. -/
  depth_le : ∀ t ∈ trees, t.depth ≤ depth

namespace OrderSet

/-- The order set of the one tree `t`, of depth `t.depth`. -/
def fixedTree (t : FTree fo ι) : OrderSet fo ι where
  leaves := t.leaves
  trees := {t}
  once := by
    intro s hs
    rw [Set.mem_singleton_iff.1 hs]
  depth := t.depth
  depth_le := by
    intro s hs
    rw [Set.mem_singleton_iff.1 hs]

/-- Every chain of the leaves `xs` in any order (atomics, locks), each addition under `r`, of
depth `xs.length - 1` (`FTree.depth_chain`). -/
def chainPerm (r : NumRule fo) (xs : List ι) : OrderSet fo ι where
  leaves := xs
  trees := {t | ∃ a bs, (a :: bs).Perm xs ∧ t = FTree.chain r a bs}
  once := by
    rintro _ ⟨a, bs, hp, rfl⟩
    rwa [FTree.leaves_chain]
  depth := xs.length - 1
  depth_le := by
    rintro _ ⟨a, bs, hp, rfl⟩
    have := hp.length_eq
    rw [FTree.depth_chain]
    simp only [List.length_cons] at this
    omega

/-- The trees of the `W` lanes after the butterfly stages `offs`, each addition under `r`, of depth
`offs.length` (`FTree.depth_bfly`), when the leaves of each lane are a permutation of the lanes
`[0, W)` (`h`, decided at each instance through `FTree.bflyLeaves`). -/
def butterfly (r : NumRule fo) (W : ℕ) (offs : List ℕ)
    (h : ∀ i < W, (FTree.bflyLeaves offs i).Perm (List.range W)) : OrderSet fo ℕ where
  leaves := List.range W
  trees := {t | ∃ i < W, t = FTree.bfly r offs i}
  once := by
    rintro _ ⟨i, hi, rfl⟩
    rw [FTree.bfly, FTree.leaves_bflyRev]
    exact h i hi
  depth := offs.length
  depth_le := by
    rintro _ ⟨i, hi, rfl⟩
    rw [FTree.depth_bfly]

/-- The trees of `O` with each leaf `i` replaced by a tree of `I i`, when every `I i` at a leaf of
`O` has depth at most `D`: depths add, `O.depth + D` (`FTree.depth_bindLeaves_le`). -/
def graft (O : OrderSet fo ι) (I : ι → OrderSet fo κ) (D : ℕ)
    (hD : ∀ i ∈ O.leaves, (I i).depth ≤ D) : OrderSet fo κ where
  leaves := O.leaves.flatMap fun i => (I i).leaves
  trees := {s | ∃ t ∈ O.trees, ∃ σ : ι → FTree fo κ, (∀ i ∈ t.leaves, σ i ∈ (I i).trees) ∧
    s = t.bindLeaves σ}
  once := by
    rintro _ ⟨t, ht, σ, hσ, rfl⟩
    rw [FTree.leaves_bindLeaves]
    exact (List.Perm.flatMap_left _ fun i hi => (I i).once _ (hσ i hi)).trans
      ((O.once t ht).flatMap_right _)
  depth := O.depth + D
  depth_le := by
    rintro _ ⟨t, ht, σ, hσ, rfl⟩
    have h := FTree.depth_bindLeaves_le σ t fun i hi =>
      ((I i).depth_le _ (hσ i hi)).trans (hD i ((O.once t ht).subset hi))
    have := O.depth_le t ht
    omega

/-- The chain of fused nodes of the FDPA `p` over the blocks `Bs` from the accumulator leaf `c`,
of depth `Bs.length` (`FTree.depth_fusedChain`). -/
def fdpaChain (p : FDPA) (c : ι) (Bs : List (List ι)) : OrderSet fo ι where
  leaves := c :: Bs.flatten
  trees := {FTree.fusedChain p c Bs}
  once := by
    intro s hs
    rw [Set.mem_singleton_iff.1 hs, FTree.leaves_fusedChain]
  depth := Bs.length
  depth_le := by
    intro s hs
    rw [Set.mem_singleton_iff.1 hs, FTree.depth_fusedChain]

/-- Every two-operand tree over the leaves `xs` whose rules satisfy `P` (XLA, linalg, PyTorch), of
depth `xs.length - 1` (`FTree.AddsBy.depth_lt`). -/
def anyTree (P : NumRule fo → Prop) (xs : List ι) : OrderSet fo ι where
  leaves := xs
  trees := {t | t.AddsBy P ∧ t.leaves.Perm xs}
  once := fun _ ht => ht.2
  depth := xs.length - 1
  depth_le := by
    rintro t ⟨hP, hp⟩
    have := hP.depth_lt
    have := hp.length_eq
    omega

/-- Every tree of `chainPerm r xs` adds under `r`. -/
theorem addsBy_of_mem_chainPerm {r : NumRule fo} {xs : List ι} {t : FTree fo ι}
    (ht : t ∈ (chainPerm r xs).trees) : t.AddsBy (· = r) := by
  obtain ⟨a, bs, -, rfl⟩ := ht
  exact FTree.addsBy_chain r a bs

/-- Every tree of a butterfly adds under its rule. -/
theorem addsBy_of_mem_butterfly {r : NumRule fo} {W : ℕ} {offs : List ℕ} {h} {t : FTree fo ℕ}
    (ht : t ∈ (butterfly r W offs h).trees) : t.AddsBy (· = r) := by
  obtain ⟨i, -, rfl⟩ := ht
  exact FTree.addsBy_bfly r offs i

/-- Grafting two-operand order sets gives two-operand trees, for every `P`. -/
theorem addsBy_of_mem_graft {P : NumRule fo → Prop} {O : OrderSet fo ι} {I : ι → OrderSet fo κ}
    {D : ℕ} {hD} (hO : ∀ t ∈ O.trees, t.AddsBy P) (hI : ∀ i, ∀ t ∈ (I i).trees, t.AddsBy P)
    {s : FTree fo κ} (hs : s ∈ (graft O I D hD).trees) : s.AddsBy P := by
  obtain ⟨t, ht, σ, hσ, rfl⟩ := hs
  exact (hO t ht).bindLeaves fun i hi => hI i _ (hσ i hi)

end OrderSet

/-! ## The error bound over an order set -/

/-- Under the leaf values `v`, the tree can return the real `y`: a leaf its value, an addition
under `r` the value of a word meeting `r`'s clause at the exact sum of its operands' values, and a
fused node of the FDPA `p` whose terms are the leaves `ks` the value `p.stepVal c ps`
(GPUCore/Num/FDPA.lean) of one invocation onto the value `c` its accumulator yields, at pairs `ps`
of input words whose exact products are the leaves' values (R-ORDER-FUSED). -/
inductive FTree.Yields (v : ι → ℝ) : FTree fo ι → ℝ → Prop
  | leaf (i : ι) : FTree.Yields v (.leaf i) (v i)
  | add {r : NumRule fo} {l r' : FTree fo ι} {a b : ℝ} (w : Model fo) :
      FTree.Yields v l a → FTree.Yields v r' b → r.Meets (a + b) w →
        FTree.Yields v (.add r l r') w.toReal
  | fused {p : FDPA} {ts : List (FTree fo ι)} {acc : FTree fo ι} {c : ℝ} {fi : FloatFormat}
      (ks : List ι) (ps : List (Model fi × Model fi)) :
      ts = ks.map .leaf → ks.map v = FDPA.exactProds ps → FTree.Yields v acc c →
        FTree.Yields v (.fused p ts acc) (p.stepVal c ps)

/-- Every word meeting the rule at a real `x` is within `u · |x| + η` of `x`. -/
def NumRule.ErrLe (r : NumRule fo) (u η : ℝ) : Prop :=
  ∀ (x : ℝ) (w : Model fo), r.Meets x w → |w.toReal - x| ≤ u * |x| + η

/-- `ErrLe` is monotone in its constants. -/
theorem NumRule.ErrLe.mono {r : NumRule fo} {u η u' η' : ℝ} (h : r.ErrLe u η) (hu : u ≤ u')
    (hη : η ≤ η') : r.ErrLe u' η' := fun x w hw =>
  (h x w hw).trans (add_le_add (mul_le_mul_of_nonneg_right hu (abs_nonneg x)) hη)

/-- **Correct rounding errs by its mode's constants**: `cr m` within FloatLib's
`unitRoundoffIn fo m · |x| + underflowErrorIn fo m`, for every format and mode
(`Model.abs_roundAt_sub_le_mode`). -/
theorem NumRule.errLe_cr (m : Model.IEEERoundingMode) :
    (NumRule.cr m : NumRule fo).ErrLe (Model.unitRoundoffIn fo m)
      (Model.underflowErrorIn fo m) := by
  intro x w hw
  rw [hw.2]
  exact Model.abs_roundAt_sub_le_mode fo x m

/-- **A faithful rounding errs by a directed mode's constants**, for every format. -/
theorem NumRule.errLe_faithful :
    (NumRule.faithful : NumRule fo).ErrLe (Model.unitRoundoffIn fo .down)
      (Model.underflowErrorIn fo .down) := by
  intro x w hw
  rcases hw.2 with h | h
  · exact NumRule.errLe_cr .down x w ⟨hw.1, h⟩
  · exact NumRule.errLe_cr .up x w ⟨hw.1, h⟩

/-- A mode's constants are at most a directed mode's, for every format. -/
private theorem unitRoundoffIn_le_down (m : Model.IEEERoundingMode) :
    Model.unitRoundoffIn fo m ≤ Model.unitRoundoffIn fo .down ∧
      Model.underflowErrorIn fo m ≤ Model.underflowErrorIn fo .down := by
  have hm : (m.halfUlps : ℝ) ≤ (Model.IEEERoundingMode.down.halfUlps : ℝ) := by
    exact_mod_cast (show m.halfUlps ≤ Model.IEEERoundingMode.down.halfUlps by cases m <;> decide)
  simp only [Model.unitRoundoffIn, Model.underflowErrorIn]
  exact ⟨mul_le_mul_of_nonneg_right hm (Model.unitRoundoffAt_pos fo).le,
    mul_le_mul_of_nonneg_right hm (Model.underflowErrorAt_pos fo).le⟩

private theorem underflowErrorIn_nonneg (m : Model.IEEERoundingMode) :
    0 ≤ Model.underflowErrorIn fo m :=
  mul_nonneg (Nat.cast_nonneg _) (Model.underflowErrorAt_pos fo).le

/-- The absolute value of a sum over a list is at most the sum of the absolute values. -/
theorem abs_sum_map_le {α : Type} [AddCommGroup α] [LinearOrder α] [IsOrderedAddMonoid α]
    (l : List ι) (v : ι → α) : |(l.map v).sum| ≤ (l.map fun i => |v i|).sum := by
  induction l with
  | nil => simp
  | cons i l ih =>
    simp only [List.map_cons, List.sum_cons]
    exact (abs_add_le _ _).trans (add_le_add le_rfl ih)

private theorem sum_map_abs_nonneg {α : Type} [AddCommGroup α] [LinearOrder α]
    [IsOrderedAddMonoid α] (l : List ι) (v : ι → α) : 0 ≤ (l.map fun i => |v i|).sum :=
  List.sum_nonneg fun x hx => by
    obtain ⟨i, -, rfl⟩ := List.mem_map.1 hx
    exact abs_nonneg _

/-- One invocation of the FDPA `p` over `n` pairs errs within `u · (|c| + Σ |ab|) + η`: for every
input format, accumulator value `c` and `n` pairs, `p.stepVal c ps` is within `u` times the sum of
the magnitudes of its addends, plus `η`, of their exact sum (R-ORDER-FUSED). -/
def FDPA.BlockErrLe (p : FDPA) (n : ℕ) (u η : ℝ) : Prop :=
  ∀ {fi : FloatFormat} (c : ℝ) (ps : List (Model fi × Model fi)), ps.length = n →
    |p.stepVal c ps - (c + (FDPA.exactProds ps).sum)| ≤
      u * (|c| + ((FDPA.exactProds ps).map (|·|)).sum) + η

/-- The per-block absolute term `FDPA.slack p` is nonnegative, for every FDPA. -/
theorem FDPA.slack_nonneg (p : FDPA) : 0 ≤ p.slack := by
  have h1 : 0 ≤ p.ηOut := underflowErrorIn_nonneg (fo := p.out) p.outRnd
  have h2 := p.uOut_pos
  have h3 := capTerm_nonneg p.alignRef p.F
  unfold FDPA.slack
  exact add_nonneg h1 (mul_nonneg (by linarith) (mul_nonneg (by positivity) h3))

/-- **A simple FDPA's block errs at its rate and slack** (`FDPA.step_error`): for every
`FDPA.Simple` FDPA and every `n ≤ L`, `p.BlockErrLe n p.rate p.slack`. -/
theorem FDPA.blockErrLe_of_simple (p : FDPA) (hp : p.Simple) {n : ℕ} (hn : n ≤ p.L) :
    p.BlockErrLe n p.rate p.slack := by
  intro fi c ps hl
  have h := p.step_error hp c ps (by omega)
  have hS0 : |(FDPA.exactProds ps).sum| ≤ ((FDPA.exactProds ps).map (|·|)).sum := by
    simpa using abs_sum_map_le (FDPA.exactProds ps) (fun x : ℝ => x)
  have hS : |c + (FDPA.exactProds ps).sum| ≤ |c| + ((FDPA.exactProds ps).map (|·|)).sum :=
    (abs_add_le _ _).trans (add_le_add le_rfl hS0)
  have hu := mul_le_mul_of_nonneg_left hS p.uOut_pos.le
  unfold FDPA.rate FDPA.slack
  linarith

/-- Every node of the tree errs within `u` and `η`: an addition whose rule satisfies
`NumRule.ErrLe u η`, or a fused node with at least one term whose FDPA's block over as many pairs
as it has terms satisfies `FDPA.BlockErrLe` at `u` and `η` (R-ORDER-FUSED). -/
inductive FTree.ErrsWithin (u η : ℝ) : FTree fo ι → Prop
  | leaf (i : ι) : FTree.ErrsWithin u η (.leaf i)
  | add {r : NumRule fo} {l r' : FTree fo ι} : r.ErrLe u η → FTree.ErrsWithin u η l →
      FTree.ErrsWithin u η r' → FTree.ErrsWithin u η (.add r l r')
  | fused {p : FDPA} {ts : List (FTree fo ι)} {acc : FTree fo ι} : p.BlockErrLe ts.length u η →
      ts ≠ [] → FTree.ErrsWithin u η acc → FTree.ErrsWithin u η (.fused p ts acc)

/-- A two-operand tree whose additions err within `u` and `η` errs within them, for every tree. -/
theorem FTree.AddsBy.errsWithin {u η : ℝ} {t : FTree fo ι}
    (h : t.AddsBy fun r => r.ErrLe u η) : t.ErrsWithin u η := by
  induction h with
  | leaf i => exact .leaf i
  | add hr _ _ ihl ihr => exact .add hr ihl ihr

/-- Every tree has a leaf. -/
theorem FTree.one_le_length_leaves : ∀ t : FTree fo ι, 1 ≤ t.leaves.length
  | .leaf _ => by simp [FTree.leaves]
  | .add _ l _ => by
    have := FTree.one_le_length_leaves l
    simp only [FTree.leaves, List.length_append]
    omega
  | .fused _ _ acc => by
    have := FTree.one_le_length_leaves acc
    simp only [FTree.leaves, List.length_append]
    omega

/-- **The error bound of a tree, fused nodes included**: for every format, every tree each of
whose nodes errs within `u` and `η` (`FTree.ErrsWithin`, `u, η ≥ 0`), every leaf valuation, every
value `y` the tree yields and every `D` at or above its depth, with `n` leaves,
`|y - Σ v| ≤ ((1 + u) ^ D - 1) · Σ |v| + (n - 1) (1 + u) ^ D · η`. A fused node of `k ≥ 1` leaf
terms adds `k` leaves and one `η` (R-ORDER-FUSED). -/
theorem FTree.Yields.abs_sub_sum_le_errsWithin {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η)
    {v : ι → ℝ} {t : FTree fo ι} {y : ℝ} (hy : t.Yields v y) (hr : t.ErrsWithin u η) {D : ℕ}
    (hD : t.depth ≤ D) :
    |y - (t.leaves.map v).sum| ≤ ((1 + u) ^ D - 1) * (t.leaves.map fun i => |v i|).sum +
      ((t.leaves.length : ℝ) - 1) * (1 + u) ^ D * η := by
  induction hy generalizing D with
  | leaf i =>
    have : 0 ≤ ((1 + u) ^ D - 1) * |v i| :=
      mul_nonneg (sub_nonneg.2 (one_le_pow₀ (by linarith))) (abs_nonneg _)
    simpa [FTree.leaves] using this
  | @add r l r' a b w hl hr' hw ihl ihr =>
    cases hr with | add hP hAl hAr => ?_
    simp only [FTree.depth] at hD
    obtain ⟨D', rfl⟩ : ∃ D', D = D' + 1 := ⟨D - 1, by omega⟩
    have el := ihl hAl (D := D') (by omega)
    have er := ihr hAr (D := D') (by omega)
    have en := hP (a + b) w hw
    have nl := l.one_le_length_leaves
    have nr := r'.one_le_length_leaves
    simp only [FTree.leaves, List.map_append, List.sum_append, List.length_append, Nat.cast_add]
    have hNl : (1 : ℝ) ≤ l.leaves.length := by exact_mod_cast nl
    have hNr : (1 : ℝ) ≤ r'.leaves.length := by exact_mod_cast nr
    have hsl := abs_sum_map_le l.leaves v
    have hsr := abs_sum_map_le r'.leaves v
    generalize (l.leaves.map v).sum = sl at el hsl ⊢
    generalize (r'.leaves.map v).sum = sr at er hsr ⊢
    generalize (l.leaves.map fun i => |v i|).sum = Al at el hsl ⊢
    generalize (r'.leaves.map fun i => |v i|).sum = Ar at er hsr ⊢
    generalize (l.leaves.length : ℝ) = Nl at el hNl ⊢
    generalize (r'.leaves.length : ℝ) = Nr at er hNr ⊢
    have hP1 : 1 ≤ (1 + u) ^ D' := one_le_pow₀ (by linarith)
    rw [pow_succ]
    generalize (1 + u) ^ D' = P at el er hP1 ⊢
    have hab : |a + b| ≤ Al + Ar + |a - sl| + |b - sr| := by
      calc |a + b| = |sl + sr + ((a - sl) + (b - sr))| := by ring_nf
        _ ≤ |sl + sr| + |(a - sl) + (b - sr)| := abs_add_le _ _
        _ ≤ |sl| + |sr| + (|a - sl| + |b - sr|) :=
          add_le_add (abs_add_le _ _) (abs_add_le _ _)
        _ ≤ Al + Ar + |a - sl| + |b - sr| := by linarith
    have htri : |w.toReal - (sl + sr)| ≤ |w.toReal - (a + b)| + |a - sl| + |b - sr| := by
      calc |w.toReal - (sl + sr)| = |(w.toReal - (a + b)) + ((a - sl) + (b - sr))| := by ring_nf
        _ ≤ |w.toReal - (a + b)| + |(a - sl) + (b - sr)| := abs_add_le _ _
        _ ≤ |w.toReal - (a + b)| + (|a - sl| + |b - sr|) := add_le_add le_rfl (abs_add_le _ _)
        _ = _ := by ring
    have hu' : u * |a + b| ≤ u * (Al + Ar + |a - sl| + |b - sr|) :=
      mul_le_mul_of_nonneg_left hab hu
    have hPu : 0 ≤ (P * (1 + u) - 1) * η := mul_nonneg (by nlinarith) hη
    have hul : u * |a - sl| ≤ u * ((P - 1) * Al + (Nl - 1) * P * η) :=
      mul_le_mul_of_nonneg_left el hu
    have hur : u * |b - sr| ≤ u * ((P - 1) * Ar + (Nr - 1) * P * η) :=
      mul_le_mul_of_nonneg_left er hu
    nlinarith
  | @fused p ts acc c fi ks ps hts hv hacc ih =>
    cases hr with | fused hb hne hA => ?_
    subst hts
    obtain ⟨hlv, hdp⟩ := FTree.leavesList_depthList_map_leaf (fo := fo) ks
    simp only [FTree.depth, hdp] at hD
    obtain ⟨D', rfl⟩ : ∃ D', D = D' + 1 := ⟨D - 1, by omega⟩
    have ea := ih hA (D := D') (by omega)
    have hlen : ps.length = (ks.map (FTree.leaf : ι → FTree fo ι)).length := by
      have := congrArg List.length hv
      simp only [FDPA.exactProds, List.length_map] at this
      simp [this]
    have hs := hb c ps hlen
    have hAt_eq : ((ks.map v).map (|·|)).sum = (ks.map fun i => |v i|).sum :=
      congrArg List.sum (List.map_map ..)
    rw [← hv, hAt_eq] at hs
    have hk0 : 1 ≤ ks.length := by
      cases ks with
      | nil => exact absurd rfl hne
      | cons _ l => simp only [List.length_cons]; omega
    have hk : (1 : ℝ) ≤ ks.length := by exact_mod_cast hk0
    have hsa := abs_sum_map_le acc.leaves v
    have hAt0 := sum_map_abs_nonneg ks v
    simp only [FTree.leaves, hlv, List.map_append, List.sum_append, List.length_append,
      Nat.cast_add]
    generalize p.stepVal c ps = z at hs ⊢
    generalize (acc.leaves.map v).sum = sa at ea hsa ⊢
    generalize (ks.map v).sum = st at hs ⊢
    generalize (acc.leaves.map fun i => |v i|).sum = Aa at ea hsa ⊢
    generalize (ks.map fun i => |v i|).sum = At at hs hAt0 ⊢
    generalize (acc.leaves.length : ℝ) = Na at ea ⊢
    generalize (ks.length : ℝ) = k at hk ⊢
    have hP1 : 1 ≤ (1 + u) ^ D' := one_le_pow₀ (by linarith)
    rw [pow_succ]
    generalize (1 + u) ^ D' = P at ea hP1 ⊢
    have hc : |c| ≤ Aa + |c - sa| := by
      calc |c| = |sa + (c - sa)| := by ring_nf
        _ ≤ |sa| + |c - sa| := abs_add_le _ _
        _ ≤ Aa + |c - sa| := by linarith
    have htri : |z - (sa + st)| ≤ |z - (c + st)| + |c - sa| := by
      calc |z - (sa + st)| = |(z - (c + st)) + (c - sa)| := by ring_nf
        _ ≤ |z - (c + st)| + |c - sa| := abs_add_le _ _
    have hu1 : u * |c| ≤ u * (Aa + |c - sa|) := mul_le_mul_of_nonneg_left hc hu
    have hue : u * |c - sa| ≤ u * ((P - 1) * Aa + (Na - 1) * P * η) :=
      mul_le_mul_of_nonneg_left ea hu
    have hAt' : 0 ≤ (P - 1) * (1 + u) * At :=
      mul_nonneg (mul_nonneg (by linarith) (by linarith)) hAt0
    have hkP : 1 ≤ k * (P * (1 + u)) :=
      one_le_mul_of_one_le_of_one_le hk (one_le_mul_of_one_le_of_one_le hP1 (by linarith))
    have hη' : 0 ≤ (k * (P * (1 + u)) - 1) * η := mul_nonneg (by linarith) hη
    linarith

/-- **The error bound of a two-operand tree**: for every format, every tree whose additions err
by at most `u · |x| + η` (`u, η ≥ 0`), every leaf valuation, every value `y` the tree yields and
every `D` at or above its depth, with `n` leaves,
`|y - Σ v| ≤ ((1 + u) ^ D - 1) · Σ |v| + (n - 1) (1 + u) ^ D · η`: the case of
`FTree.Yields.abs_sub_sum_le_errsWithin` without fused nodes. -/
theorem FTree.Yields.abs_sub_sum_le {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η) {v : ι → ℝ}
    {t : FTree fo ι} {y : ℝ} (hy : t.Yields v y) (hr : t.AddsBy fun r => r.ErrLe u η) {D : ℕ}
    (hD : t.depth ≤ D) :
    |y - (t.leaves.map v).sum| ≤ ((1 + u) ^ D - 1) * (t.leaves.map fun i => |v i|).sum +
      ((t.leaves.length : ℝ) - 1) * (1 + u) ^ D * η :=
  hy.abs_sub_sum_le_errsWithin hu hη hr.errsWithin hD

/-- **The error bound over an order set, fused nodes included** (REDESIGN.md sections 7.4 to
7.6): for every format, every order set `O`, every tree of `O` each of whose nodes errs within
`u` and `η` (`FTree.ErrsWithin`, `u, η ≥ 0`), every leaf valuation and every value `y` the tree
yields, `|y - Σ v| ≤ ((1 + u) ^ O.depth - 1) · Σ |v| + (n - 1) (1 + u) ^ O.depth · η` over the
`n` leaves of `O`. -/
theorem OrderSet.abs_sub_sum_le_errsWithin (O : OrderSet fo ι) {u η : ℝ} (hu : 0 ≤ u)
    (hη : 0 ≤ η) (v : ι → ℝ) {t : FTree fo ι} (ht : t ∈ O.trees) (hr : t.ErrsWithin u η)
    {y : ℝ} (hy : t.Yields v y) :
    |y - (O.leaves.map v).sum| ≤ ((1 + u) ^ O.depth - 1) * (O.leaves.map fun i => |v i|).sum +
      ((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η := by
  have hp := O.once t ht
  have h := hy.abs_sub_sum_le_errsWithin hu hη hr (O.depth_le t ht)
  rwa [(hp.map v).sum_eq, (hp.map fun i => |v i|).sum_eq, hp.length_eq] at h

/-- **The error bound over an order set** (REDESIGN.md sections 7.5 and 7.6): for every format,
every order set `O`, every tree of `O` whose additions err by at most `u · |x| + η` (`u, η ≥ 0`),
every leaf valuation and every value `y` the tree yields,
`|y - Σ v| ≤ ((1 + u) ^ O.depth - 1) · Σ |v| + (n - 1) (1 + u) ^ O.depth · η` over the `n` leaves
of `O`: the case of `OrderSet.abs_sub_sum_le_errsWithin` without fused nodes. The sharp bound
`(n - 1) · u` (Jeannerod and Rump) is proved for chains (`FTree.abs_sub_sum_le_chain`) and for
every tree under nearest rules (`OrderSet.abs_sub_sum_le_sharp`), two-operand trees only
(R-ORDER-FUSED); `h · u` (Lange and Rump) is a target, not proved here. -/
theorem OrderSet.abs_sub_sum_le (O : OrderSet fo ι) {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η)
    (v : ι → ℝ) {t : FTree fo ι} (ht : t ∈ O.trees) (hr : t.AddsBy fun r => r.ErrLe u η)
    {y : ℝ} (hy : t.Yields v y) :
    |y - (O.leaves.map v).sum| ≤ ((1 + u) ^ O.depth - 1) * (O.leaves.map fun i => |v i|).sum +
      ((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η :=
  O.abs_sub_sum_le_errsWithin hu hη v ht hr.errsWithin hy

/-- **Nearest-even additions over an order set**: `OrderSet.abs_sub_sum_le` with FloatLib's
`unitRoundoffAt fo` and `underflowErrorAt fo`, for every format, order set and tree whose
additions are nearest-even. -/
theorem OrderSet.abs_sub_sum_le_nearest (O : OrderSet fo ι) (v : ι → ℝ) {t : FTree fo ι}
    (ht : t ∈ O.trees) (hr : t.AddsBy (· = .cr .nearest)) {y : ℝ} (hy : t.Yields v y) :
    |y - (O.leaves.map v).sum| ≤
      ((1 + Model.unitRoundoffAt fo) ^ O.depth - 1) * (O.leaves.map fun i => |v i|).sum +
        ((O.leaves.length : ℝ) - 1) * (1 + Model.unitRoundoffAt fo) ^ O.depth *
          Model.underflowErrorAt fo := by
  have h := O.abs_sub_sum_le (Model.unitRoundoffIn_pos fo .nearest).le
    (underflowErrorIn_nonneg .nearest) v ht
    (hr.mono fun r hr => hr ▸ NumRule.errLe_cr .nearest) hy
  rwa [Model.unitRoundoffIn_nearest, Model.underflowErrorIn_nearest] at h

/-- **Correctly rounded or faithful additions over an order set**: `OrderSet.abs_sub_sum_le` with
the constants of a directed mode, for every format, order set and tree each of whose additions is
correctly rounded in some mode or faithful. -/
theorem OrderSet.abs_sub_sum_le_faithful (O : OrderSet fo ι) (v : ι → ℝ) {t : FTree fo ι}
    (ht : t ∈ O.trees) (hr : t.AddsBy fun r => (∃ m, r = .cr m) ∨ r = .faithful) {y : ℝ}
    (hy : t.Yields v y) :
    |y - (O.leaves.map v).sum| ≤
      ((1 + Model.unitRoundoffIn fo .down) ^ O.depth - 1) * (O.leaves.map fun i => |v i|).sum +
        ((O.leaves.length : ℝ) - 1) * (1 + Model.unitRoundoffIn fo .down) ^ O.depth *
          Model.underflowErrorIn fo .down :=
  O.abs_sub_sum_le (Model.unitRoundoffIn_pos fo .down).le (underflowErrorIn_nonneg .down) v
    ht (hr.mono fun r hr => by
      rcases hr with ⟨m, rfl⟩ | rfl
      · exact (NumRule.errLe_cr m).mono (unitRoundoffIn_le_down m).1
          (unitRoundoffIn_le_down m).2
      · exact NumRule.errLe_faithful) hy

/-- **The chain corollary**: for every format, every leaf list `xs` and every chain of `xs` in any
order under nearest-even additions, the error is at most
`((1 + u) ^ (n - 1) - 1) · Σ |v| + (n - 1) (1 + u) ^ (n - 1) · η` with `n = xs.length`. -/
theorem OrderSet.chainPerm_abs_sub_sum_le (xs : List ι) (v : ι → ℝ) {t : FTree fo ι}
    (ht : t ∈ (chainPerm (.cr .nearest) xs).trees) {y : ℝ} (hy : t.Yields v y) :
    |y - (xs.map v).sum| ≤
      ((1 + Model.unitRoundoffAt fo) ^ (xs.length - 1) - 1) * (xs.map fun i => |v i|).sum +
        ((xs.length : ℝ) - 1) * (1 + Model.unitRoundoffAt fo) ^ (xs.length - 1) *
          Model.underflowErrorAt fo :=
  (chainPerm _ xs).abs_sub_sum_le_nearest v ht (addsBy_of_mem_chainPerm ht) hy

/-! ### FDPA chains: their value and their bound -/

/-- Folding fused nodes of `p` over blocks whose leaf values are the exact products of `Ps` onto a
tree that yields `x` yields `p.chainVal x Ps`. -/
private theorem yields_foldl_fused (p : FDPA) {fi : FloatFormat} {v : ι → ℝ}
    {Bs : List (List ι)} {Ps : List (List (Model fi × Model fi))}
    (h : List.Forall₂ (fun B P => B.map v = FDPA.exactProds P) Bs Ps) :
    ∀ {t : FTree fo ι} {x : ℝ}, t.Yields v x →
      (Bs.foldl (fun t B => .fused p (B.map .leaf) t) t).Yields v (p.chainVal x Ps) := by
  induction h with
  | nil => intro t x ht; simpa [FDPA.chainVal] using ht
  | @cons B P Bs Ps hBP _ ih =>
    intro t x ht
    simp only [List.foldl_cons, FDPA.chainVal]
    exact ih (FTree.Yields.fused (p := p) B P rfl hBP ht)

/-- **An FDPA chain yields its chain value**: for every FDPA `p`, input format, leaf valuation,
accumulator leaf `c` and blocks `Bs` whose leaf values are the exact products of the pair lists
`Ps` (`List.Forall₂`, block by block), the chain `FTree.fusedChain p c Bs` yields
`p.chainVal (v c) Ps` (GPUCore/Num/FDPA.lean), the value `FDPA.dot_error` bounds. -/
theorem FTree.yields_fusedChain (p : FDPA) {fi : FloatFormat} {v : ι → ℝ} (c : ι)
    {Bs : List (List ι)} {Ps : List (List (Model fi × Model fi))}
    (h : List.Forall₂ (fun B P => B.map v = FDPA.exactProds P) Bs Ps) :
    (FTree.fusedChain p c Bs : FTree fo ι).Yields v (p.chainVal (v c) Ps) :=
  yields_foldl_fused p h (.leaf c)

/-- Folding fused nodes of `p` over nonempty blocks, each erring within `u` and `η`, onto a tree
that errs within `u` and `η` gives a tree that errs within `u` and `η`. -/
private theorem errsWithin_foldl_fused {p : FDPA} {u η : ℝ} :
    ∀ (Bs : List (List ι)) (t : FTree fo ι),
      (∀ B ∈ Bs, B ≠ [] ∧ p.BlockErrLe B.length u η) → t.ErrsWithin u η →
        (Bs.foldl (fun t B => .fused p (B.map .leaf) t) t).ErrsWithin u η
  | [], _, _, ht => ht
  | B :: Bs, t, h, ht => by
    simp only [List.foldl_cons]
    have hB := h B (List.mem_cons_self ..)
    exact errsWithin_foldl_fused Bs _ (fun B' hB' => h B' (List.mem_cons_of_mem _ hB'))
      (.fused (by rw [List.length_map]; exact hB.2) (by simpa using hB.1) ht)

/-- **An FDPA chain errs at its FDPA's rate and slack**: for every `FDPA.Simple` FDPA `p`, every
accumulator leaf and every list of nonempty blocks of at most `L` leaves, every node of
`FTree.fusedChain p c Bs` errs within `FDPA.rate p` and `FDPA.slack p`
(`FDPA.blockErrLe_of_simple`). -/
theorem FTree.errsWithin_fusedChain (p : FDPA) (hp : p.Simple) (c : ι) {Bs : List (List ι)}
    (hB : ∀ B ∈ Bs, B ≠ [] ∧ B.length ≤ p.L) :
    (FTree.fusedChain p c Bs : FTree fo ι).ErrsWithin p.rate p.slack :=
  errsWithin_foldl_fused Bs _ (fun B h => ⟨(hB B h).1, p.blockErrLe_of_simple hp (hB B h).2⟩)
    (.leaf c)

/-- **The error bound of an FDPA chain** (REDESIGN.md section 7.4, R-ORDER-FUSED):
`OrderSet.abs_sub_sum_le_errsWithin` at `OrderSet.fdpaChain p c Bs`, for every `FDPA.Simple`
FDPA, every accumulator leaf, every list of `J` nonempty blocks of at most `L` leaves, every leaf
valuation and every value `y` the chain yields, with `n` leaves:
`|y - Σ v| ≤ ((1 + α) ^ J - 1) · Σ |v| + (n - 1) (1 + α) ^ J · β` at `α = FDPA.rate p` and
`β = FDPA.slack p`. -/
theorem OrderSet.fdpaChain_abs_sub_sum_le (p : FDPA) (hp : p.Simple) (c : ι)
    {Bs : List (List ι)} (hB : ∀ B ∈ Bs, B ≠ [] ∧ B.length ≤ p.L) (v : ι → ℝ) {y : ℝ}
    (hy : (FTree.fusedChain p c Bs : FTree fo ι).Yields v y) :
    |y - ((c :: Bs.flatten).map v).sum| ≤
      ((1 + p.rate) ^ Bs.length - 1) * ((c :: Bs.flatten).map fun i => |v i|).sum +
        (((c :: Bs.flatten).length : ℝ) - 1) * (1 + p.rate) ^ Bs.length * p.slack :=
  (fdpaChain p c Bs : OrderSet fo ι).abs_sub_sum_le_errsWithin p.rate_pos.le p.slack_nonneg v
    (Set.mem_singleton _) (FTree.errsWithin_fusedChain p hp c hB) hy

/-! ### The sharp chain bound -/

/-- `r` is nearest among its values: every word meeting `r` at a real `x` is at least as close to
`x` as every word meeting `r` at any real. -/
def NumRule.NearestLe (r : NumRule fo) : Prop :=
  ∀ (x x' : ℝ) (w w' : Model fo), r.Meets x w → r.Meets x' w' → |w.toReal - x| ≤ |w'.toReal - x|

/-- **Nearest-even rounding is nearest among its values**, for every format: its value is a grid
point (`Model.genericFormat_roundAt`) and no grid point is closer
(`Model.abs_roundAt_sub_le_abs_sub`). -/
theorem NumRule.nearestLe_cr_nearest : (NumRule.cr .nearest : NumRule fo).NearestLe := by
  intro x x' w w' hw hw'
  rw [hw.2, hw'.2]
  exact Model.abs_roundAt_sub_le_abs_sub fo (Model.genericFormat_roundAt fo x' .nearest) x

/-- A chain with one more leaf `b` is the addition of the chain so far and `b`. -/
theorem chain_append_singleton (r : NumRule fo) (a b : ι) (bs : List ι) :
    FTree.chain r a (bs ++ [b]) = .add r (FTree.chain r a bs) (.leaf b) := by
  simp [FTree.chain, List.foldl_append]

/-- A chain with an addition yields only the values of words meeting its rule. -/
theorem yields_chain_met {r : NumRule fo} {v : ι → ℝ} {a : ι} {bs : List ι} {y : ℝ}
    (hy : (FTree.chain r a bs).Yields v y) (hbs : bs ≠ []) :
    ∃ x w, r.Meets x w ∧ y = w.toReal := by
  obtain ⟨L, b, rfl⟩ : ∃ L b, bs = L ++ [b] := ⟨_, _, (List.dropLast_append_getLast hbs).symm⟩
  rw [chain_append_singleton] at hy
  cases hy with
  | @add _ _ _ _ _ w _ _ hw => exact ⟨_, w, hw, rfl⟩

/-- One step of the sharp chain bound, over the reals: the running error `a' - S` within
`m · u · A + m · P · η`, the rounding error `y - (a' + x)` of the next addition within
`u · |a' + x| + η`, and either `m · u · A ≤ m · |x|` or that rounding error within `|x| ≤ u · A`. -/
private theorem sharp_step {u η m P A S a' x y : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η) (hm : 0 ≤ m)
    (hP : 1 ≤ P) (hSA : |S| ≤ A) (he : |a' - S| ≤ m * u * A + m * P * η)
    (hδ : |y - (a' + x)| ≤ u * |a' + x| + η)
    (hn : m * (u * A) ≤ m * |x| ∨ |y - (a' + x)| ≤ |x| ∧ |x| ≤ u * A) :
    |y - (S + x)| ≤ (m + 1) * u * (A + |x|) + (m + 1) * (P * (1 + u)) * η := by
  have htri : |y - (S + x)| ≤ |a' - S| + |y - (a' + x)| := by
    have := abs_add_le (a' - S) (y - (a' + x))
    rwa [show a' - S + (y - (a' + x)) = y - (S + x) by ring] at this
  have habs : |a' + x| ≤ |S| + |x| + |a' - S| := by
    have h1 := abs_add_le (S + x) (a' - S)
    have h2 := abs_add_le S x
    rw [show S + x + (a' - S) = a' + x by ring] at h1
    linarith
  have hx0 := abs_nonneg x
  have hPη : 0 ≤ P * η := mul_nonneg (by linarith) hη
  have hmPη : 0 ≤ m * P * η := by rw [mul_assoc]; exact mul_nonneg hm hPη
  have hgrow : m * P * η + u * (m * P * η) + η ≤ (m + 1) * (P * (1 + u)) * η := by
    nlinarith [mul_nonneg (sub_nonneg.2 hP) hη, mul_nonneg hPη hu, mul_nonneg hu hmPη]
  rcases hn with hmx | ⟨hδx, hxA⟩
  · have hue : u * |a' - S| ≤ m * u * |x| + u * (m * P * η) := by
      have h1 := mul_le_mul_of_nonneg_left he hu
      have h2 := mul_le_mul_of_nonneg_left hmx hu
      nlinarith
    nlinarith [mul_le_mul_of_nonneg_left habs hu, mul_le_mul_of_nonneg_left hSA hu]
  · nlinarith [mul_nonneg (mul_nonneg hm hu) hx0, mul_nonneg hu hx0, mul_nonneg hu hmPη]

/-- **The sharp chain bound** (Jeannerod and Rump's `(n - 1) · u`): for every format, every rule
`r` whose words err by at most `u · |x| + η` (`u, η ≥ 0`, `NumRule.ErrLe`) and are nearest among
its values (`NumRule.NearestLe`), every leaf `a`, leaf list `bs`, leaf valuation and value `y`
that the chain `FTree.chain r a bs` yields, with `n - 1 = bs.length`,
`|y - Σ v| ≤ (n - 1) · u · Σ |v| + (n - 1) (1 + u) ^ (n - 1) · η`. The proof is Rump's induction
(S. M. Rump, *Error estimation of floating-point summation and dot product*, BIT 52 (2012)): an
addend at most `u` times the absolute sum so far errs by at most itself, since the sum so far is
a value of `r`; a larger one errs by `ErrLe`, and `u` times the error so far is at most
`(k - 2) · u` times it. -/
theorem FTree.abs_sub_sum_le_chain {r : NumRule fo} {u η : ℝ} (hu : 0 ≤ u) (hη : 0 ≤ η)
    (hr : r.ErrLe u η) (hn : r.NearestLe) (v : ι → ℝ) (a : ι) (bs : List ι) {y : ℝ}
    (hy : (FTree.chain r a bs).Yields v y) :
    |y - ((a :: bs).map v).sum| ≤
      (bs.length : ℝ) * u * ((a :: bs).map fun i => |v i|).sum +
        (bs.length : ℝ) * (1 + u) ^ bs.length * η := by
  induction bs using List.reverseRecOn generalizing y with
  | nil =>
    simp only [FTree.chain, List.foldl_nil] at hy
    cases hy
    simp
  | append_singleton bs b ih =>
    rw [chain_append_singleton] at hy
    cases hy with
    | @add _ _ _ a' b' w ha' hb' hw =>
    cases hb'
    have hlen : ((bs ++ [b]).length : ℝ) = (bs.length : ℝ) + 1 := by simp
    have hsum : ((a :: (bs ++ [b])).map v).sum = ((a :: bs).map v).sum + v b := by
      simp [List.sum_append, add_assoc]
    have habs : ((a :: (bs ++ [b])).map fun i => |v i|).sum =
        ((a :: bs).map fun i => |v i|).sum + |v b| := by
      simp [List.sum_append, add_assoc]
    rw [hlen, hsum, habs, List.length_append, List.length_singleton, pow_succ]
    refine sharp_step hu hη (Nat.cast_nonneg _) (one_le_pow₀ (by linarith)) (abs_sum_map_le _ _)
      (ih ha') (hr _ _ hw) ?_
    by_cases hc : bs ≠ [] ∧ |v b| ≤ u * ((a :: bs).map fun i => |v i|).sum
    · refine Or.inr ⟨?_, hc.2⟩
      obtain ⟨x', w', hw', rfl⟩ := yields_chain_met ha' hc.1
      simpa using hn _ _ w w' hw hw'
    · refine Or.inl ?_
      by_cases hb : bs = []
      · simp [hb]
      · exact mul_le_mul_of_nonneg_left (not_le.1 fun h => hc ⟨hb, h⟩).le (Nat.cast_nonneg _)

/-- **The sharp chain corollary**: for every format, every leaf list `xs` and every chain of `xs`
in any order under nearest-even additions, the error is at most
`(n - 1) · u · Σ |v| + (n - 1) (1 + u) ^ (n - 1) · η` with `n = xs.length` and FloatLib's
`unitRoundoffAt fo` and `underflowErrorAt fo` (`FTree.abs_sub_sum_le_chain`). -/
theorem OrderSet.chainPerm_abs_sub_sum_le_sharp (xs : List ι) (v : ι → ℝ) {t : FTree fo ι}
    (ht : t ∈ (chainPerm (.cr .nearest) xs).trees) {y : ℝ} (hy : t.Yields v y) :
    |y - (xs.map v).sum| ≤
      ((xs.length : ℝ) - 1) * Model.unitRoundoffAt fo * (xs.map fun i => |v i|).sum +
        ((xs.length : ℝ) - 1) * (1 + Model.unitRoundoffAt fo) ^ (xs.length - 1) *
          Model.underflowErrorAt fo := by
  obtain ⟨a, bs, hp, rfl⟩ := ht
  have h := FTree.abs_sub_sum_le_chain (Model.unitRoundoffIn_pos fo .nearest).le
    (underflowErrorIn_nonneg .nearest) (NumRule.errLe_cr .nearest) NumRule.nearestLe_cr_nearest v
    a bs hy
  rw [Model.unitRoundoffIn_nearest, Model.underflowErrorIn_nearest] at h
  rw [← (hp.map v).sum_eq, ← (hp.map fun i => |v i|).sum_eq, ← hp.length_eq]
  simpa using h

/-! ### The sharp bound at every tree -/

/-- A tree of at least two leaves whose additions are all under `r` yields only values of words
meeting `r`. -/
theorem yields_met_of_two_le {r : NumRule fo} {v : ι → ℝ} {t : FTree fo ι} {y : ℝ}
    (hy : t.Yields v y) (ht : t.AddsBy (· = r)) (h2 : 2 ≤ t.leaves.length) :
    ∃ x w, r.Meets x w ∧ y = w.toReal := by
  cases hy with
  | fused => cases ht
  | leaf i => simp [FTree.leaves] at h2
  | @add r0 _ _ _ _ w _ _ hw =>
    cases ht with
    | add hP _ _ =>
      obtain rfl : r0 = r := hP
      exact ⟨_, w, hw, rfl⟩

/-- One node of the tree bound at `1 ≤ u`, over the reals: the hypotheses of `tree_node` give the
node's error within `(N - 1) · u · A + (N - 1) · P (1 + u) · η` at its leaf count `N`. When the
right subtree has at least as many leaves as the left one and two or more, its value is a value
of the rule and the bound `|a|` pays the left subtree's error twice, which `u ≥ 1` and
`Nl ≤ Nr` cover (and the mirror case); two single leaves are `ErrLe`. -/
private theorem tree_node_one_le {u η Nl Nr P Al Ar Sl Sr a b y : ℝ} (hu1 : 1 ≤ u)
    (hη : 0 ≤ η) (hP : 1 ≤ P) (hNl : Nl = 1 ∨ 2 ≤ Nl) (hNr : Nr = 1 ∨ 2 ≤ Nr)
    (hSl : |Sl| ≤ Al) (hSr : |Sr| ≤ Ar)
    (el : |a - Sl| ≤ (Nl - 1) * u * Al + (Nl - 1) * P * η)
    (er : |b - Sr| ≤ (Nr - 1) * u * Ar + (Nr - 1) * P * η)
    (hE : |y - (a + b)| ≤ u * |a + b| + η)
    (hNa : 2 ≤ Nl → |y - (a + b)| ≤ |b|) (hNb : 2 ≤ Nr → |y - (a + b)| ≤ |a|) :
    |y - (Sl + Sr)| ≤ (Nl + Nr - 1) * u * (Al + Ar) + (Nl + Nr - 1) * (P * (1 + u)) * η := by
  have hu : 0 ≤ u := by linarith
  have htri : |y - (Sl + Sr)| ≤ |a - Sl| + |b - Sr| + |y - (a + b)| := by
    have h1 := abs_add_le (a - Sl + (b - Sr)) (y - (a + b))
    have h2 := abs_add_le (a - Sl) (b - Sr)
    rw [show a - Sl + (b - Sr) + (y - (a + b)) = y - (Sl + Sr) by ring] at h1
    linarith
  have ha : |a| ≤ Al + |a - Sl| := by
    have := abs_add_le Sl (a - Sl)
    rw [show Sl + (a - Sl) = a by ring] at this
    linarith
  have hb : |b| ≤ Ar + |b - Sr| := by
    have := abs_add_le Sr (b - Sr)
    rw [show Sr + (b - Sr) = b by ring] at this
    linarith
  have hab := abs_add_le a b
  have hAl : 0 ≤ Al := (abs_nonneg _).trans hSl
  have hAr : 0 ≤ Ar := (abs_nonneg _).trans hSr
  have hNl1 : 1 ≤ Nl := by rcases hNl with h | h <;> linarith
  have hNr1 : 1 ≤ Nr := by rcases hNr with h | h <;> linarith
  have hPη : 0 ≤ P * η := mul_nonneg (by linarith) hη
  have hPu : P * η ≤ u * (P * η) := le_mul_of_one_le_left hPη hu1
  have hAlu : Al ≤ u * Al := le_mul_of_one_le_left hAl hu1
  have hAru : Ar ≤ u * Ar := le_mul_of_one_le_left hAr hu1
  have k1 : 0 ≤ Nl * (u * Ar) := mul_nonneg (by linarith) (mul_nonneg hu hAr)
  have k2 : 0 ≤ Nr * (u * Al) := mul_nonneg (by linarith) (mul_nonneg hu hAl)
  have k3 : 0 ≤ Nl * (P * η) := mul_nonneg (by linarith) hPη
  have k4 : 0 ≤ Nr * (P * η) := mul_nonneg (by linarith) hPη
  have k5 := mul_le_mul_of_nonneg_left hPu (by linarith : (0 : ℝ) ≤ Nl + Nr - 1)
  rcases le_total Nl Nr with hlr | hlr
  · by_cases h2 : 2 ≤ Nr
    · -- the right value is a value of the rule: the error is within `|a|`
      have hδ := hNb h2
      have k6 := mul_nonneg (by linarith : (0 : ℝ) ≤ Nr - Nl) (mul_nonneg hu hAl)
      linarith
    · -- two single leaves: `ErrLe`
      obtain rfl : Nr = 1 := hNr.resolve_right h2
      obtain rfl : Nl = 1 := by linarith
      have g1 := mul_le_mul_of_nonneg_left el hu
      have g2 := mul_le_mul_of_nonneg_left er hu
      have h3 : u * |a + b| ≤ u * (Al + |a - Sl| + (Ar + |b - Sr|)) :=
        mul_le_mul_of_nonneg_left (hab.trans (add_le_add ha hb)) hu
      have f8 : η ≤ P * η := le_mul_of_one_le_left hη hP
      linarith
  · by_cases h2 : 2 ≤ Nl
    · -- the left value is a value of the rule: the error is within `|b|`
      have hδ := hNa h2
      have k6 := mul_nonneg (by linarith : (0 : ℝ) ≤ Nl - Nr) (mul_nonneg hu hAr)
      linarith
    · -- two single leaves: `ErrLe`
      obtain rfl : Nl = 1 := hNl.resolve_right h2
      obtain rfl : Nr = 1 := by linarith
      have g1 := mul_le_mul_of_nonneg_left el hu
      have g2 := mul_le_mul_of_nonneg_left er hu
      have h3 : u * |a + b| ≤ u * (Al + |a - Sl| + (Ar + |b - Sr|)) :=
        mul_le_mul_of_nonneg_left (hab.trans (add_le_add ha hb)) hu
      have f8 : η ≤ P * η := le_mul_of_one_le_left hη hP
      linarith

/-- One node of the tree bound, over the reals: the subtrees' errors `a - Sl` and `b - Sr`
within `(N - 1) · u · A + (N - 1) · P · η` at their leaf counts `N`, the addition's error within
`u · |a + b| + η`, and within `|b|` (`|a|`) when the left (right) subtree has two leaves or
more, give the node's error within `(N - 1) · u · A + (N - 1) · P (1 + u) · η` at its leaf count,
for every `u ≥ 0` (`tree_node_one_le` at `u ≥ 1`). At `u ≤ 1`, at a node whose right subtree is
below `u` times the left one in `Σ |v|`, the bound `|b|` pays the right subtree's error twice,
which `(1 + u)` covers when `u (Nl - 1) > (1 - u) (Nr - 1)`; otherwise `ErrLe` alone gives the
bound, since `u² (Nl - 1) · Al ≤ u (1 - u) (Nr - 1) · Al` (and the mirror case). -/
private theorem tree_node {u η Nl Nr P Al Ar Sl Sr a b y : ℝ} (hu : 0 ≤ u)
    (hη : 0 ≤ η) (hP : 1 ≤ P) (hNl : Nl = 1 ∨ 2 ≤ Nl) (hNr : Nr = 1 ∨ 2 ≤ Nr)
    (hSl : |Sl| ≤ Al) (hSr : |Sr| ≤ Ar)
    (el : |a - Sl| ≤ (Nl - 1) * u * Al + (Nl - 1) * P * η)
    (er : |b - Sr| ≤ (Nr - 1) * u * Ar + (Nr - 1) * P * η)
    (hE : |y - (a + b)| ≤ u * |a + b| + η)
    (hNa : 2 ≤ Nl → |y - (a + b)| ≤ |b|) (hNb : 2 ≤ Nr → |y - (a + b)| ≤ |a|) :
    |y - (Sl + Sr)| ≤ (Nl + Nr - 1) * u * (Al + Ar) + (Nl + Nr - 1) * (P * (1 + u)) * η := by
  rcases le_total u 1 with hu1 | hu1
  swap
  · exact tree_node_one_le hu1 hη hP hNl hNr hSl hSr el er hE hNa hNb
  have htri : |y - (Sl + Sr)| ≤ |a - Sl| + |b - Sr| + |y - (a + b)| := by
    have h1 := abs_add_le (a - Sl + (b - Sr)) (y - (a + b))
    have h2 := abs_add_le (a - Sl) (b - Sr)
    rw [show a - Sl + (b - Sr) + (y - (a + b)) = y - (Sl + Sr) by ring] at h1
    linarith
  have ha : |a| ≤ Al + |a - Sl| := by
    have := abs_add_le Sl (a - Sl)
    rw [show Sl + (a - Sl) = a by ring] at this
    linarith
  have hb : |b| ≤ Ar + |b - Sr| := by
    have := abs_add_le Sr (b - Sr)
    rw [show Sr + (b - Sr) = b by ring] at this
    linarith
  have hab := abs_add_le a b
  have hAl : 0 ≤ Al := (abs_nonneg _).trans hSl
  have hAr : 0 ≤ Ar := (abs_nonneg _).trans hSr
  have hNl1 : 1 ≤ Nl := by rcases hNl with h | h <;> linarith
  have hNr1 : 1 ≤ Nr := by rcases hNr with h | h <;> linarith
  have hPη : 0 ≤ P * η := mul_nonneg (by linarith) hη
  have huPη : 0 ≤ u * (P * η) := mul_nonneg hu hPη
  have hl0 : 0 ≤ (Nl - 1) * P * η := by rw [mul_assoc]; exact mul_nonneg (by linarith) hPη
  have hr0 : 0 ≤ (Nr - 1) * P * η := by rw [mul_assoc]; exact mul_nonneg (by linarith) hPη
  have hul : 0 ≤ (Nl - 1) * u := mul_nonneg (by linarith) hu
  have hur : 0 ≤ (Nr - 1) * u := mul_nonneg (by linarith) hu
  have huAl : u * Al ≤ Al := mul_le_of_le_one_left hAl hu1
  have huAr : u * Ar ≤ Ar := mul_le_of_le_one_left hAr hu1
  have f8 : η ≤ P * η := le_mul_of_one_le_left hη hP
  have h3 : u * |a + b| ≤ u * (Al + |a - Sl| + (Ar + |b - Sr|)) :=
    mul_le_mul_of_nonneg_left (hab.trans (add_le_add ha hb)) hu
  have g1 := mul_le_mul_of_nonneg_left el hu
  have g2 := mul_le_mul_of_nonneg_left er hu
  by_cases hA : 2 ≤ Nl ∧ Ar < u * Al
  · have f1 := hA.2
    by_cases hs : u * (Nl - 1) ≤ (1 - u) * (Nr - 1)
    · -- `ErrLe` alone: `u` times the left error is within `(1 - u) (Nr - 1) · u · Al`
      have f2 := mul_le_mul_of_nonneg_right hs (mul_nonneg hu hAl)
      have f3 : 0 ≤ (Nr - 1) * u ^ 2 * (Al - Ar) :=
        mul_nonneg (mul_nonneg (by linarith) (sq_nonneg u)) (by linarith)
      have f4 : 0 ≤ (Nl - 1) * u * Ar := mul_nonneg hul hAr
      linarith
    · -- the right subtree is below `u` times the left one: the left value is a candidate
      have hδ := hNa hA.1
      have f2 := mul_le_mul_of_nonneg_left huAr (by linarith : (0 : ℝ) ≤ Nr - 1)
      have f3 := mul_le_mul_of_nonneg_left hA.2.le (by linarith : (0 : ℝ) ≤ Nr - 1)
      have f4 : 0 ≤ Nl * u * Ar := mul_nonneg (mul_nonneg (by linarith) hu) hAr
      have f5 := mul_le_mul_of_nonneg_right (not_le.1 hs).le hPη
      linarith
  by_cases hB : 2 ≤ Nr ∧ Al < u * Ar
  · have f1 := hB.2
    by_cases hs : u * (Nr - 1) ≤ (1 - u) * (Nl - 1)
    · -- `ErrLe` alone: `u` times the right error is within `(1 - u) (Nl - 1) · u · Ar`
      have f2 := mul_le_mul_of_nonneg_right hs (mul_nonneg hu hAr)
      have f3 : 0 ≤ (Nl - 1) * u ^ 2 * (Ar - Al) :=
        mul_nonneg (mul_nonneg (by linarith) (sq_nonneg u)) (by linarith)
      have f4 : 0 ≤ (Nr - 1) * u * Al := mul_nonneg hur hAl
      linarith
    · -- the left subtree is below `u` times the right one: the right value is a candidate
      have hδ := hNb hB.1
      have f2 := mul_le_mul_of_nonneg_left huAl (by linarith : (0 : ℝ) ≤ Nl - 1)
      have f3 := mul_le_mul_of_nonneg_left hB.2.le (by linarith : (0 : ℝ) ≤ Nl - 1)
      have f4 : 0 ≤ Nr * u * Al := mul_nonneg (mul_nonneg (by linarith) hu) hAl
      have f5 := mul_le_mul_of_nonneg_right (not_le.1 hs).le hPη
      linarith
  -- each subtree is a single leaf or at least `u` times the other: the rounding bound
  have hcl : u * |a - Sl| ≤ (Nl - 1) * u * Ar + u * ((Nl - 1) * P * η) := by
    rcases hNl with h | h
    · subst h
      have h0 : |a - Sl| ≤ 0 := by linarith
      have := mul_le_mul_of_nonneg_left h0 hu
      linarith
    · have hc : u * Al ≤ Ar := not_lt.1 fun h' => hA ⟨h, h'⟩
      have h2 := mul_le_mul_of_nonneg_left hc hul
      linarith
  have hcr : u * |b - Sr| ≤ (Nr - 1) * u * Al + u * ((Nr - 1) * P * η) := by
    rcases hNr with h | h
    · subst h
      have h0 : |b - Sr| ≤ 0 := by linarith
      have := mul_le_mul_of_nonneg_left h0 hu
      linarith
    · have hc : u * Ar ≤ Al := not_lt.1 fun h' => hB ⟨h, h'⟩
      have h2 := mul_le_mul_of_nonneg_left hc hur
      linarith
  linarith

/- The statement of the private `sharp_node` that round 103 deleted (`git show
35f1a055^:GPUCore/Num/Order.lean`, lines 1043-1050; audit 103 F15, BUGS.md B142): one node of the
tree bound with the underflow growth `2` per level at `u ≤ 1`, a corollary of `tree_node` since
`P (1 + u) ≤ 2 P`. -/
example {u η Nl Nr P Al Ar Sl Sr a b y : ℝ} (hu : 0 ≤ u) (hu1 : u ≤ 1)
    (hη : 0 ≤ η) (hP : 1 ≤ P) (hNl : Nl = 1 ∨ 2 ≤ Nl) (hNr : Nr = 1 ∨ 2 ≤ Nr)
    (hSl : |Sl| ≤ Al) (hSr : |Sr| ≤ Ar)
    (el : |a - Sl| ≤ (Nl - 1) * u * Al + (Nl - 1) * P * η)
    (er : |b - Sr| ≤ (Nr - 1) * u * Ar + (Nr - 1) * P * η)
    (hE : |y - (a + b)| ≤ u * |a + b| + η)
    (hNa : 2 ≤ Nl → |y - (a + b)| ≤ |b|) (hNb : 2 ≤ Nr → |y - (a + b)| ≤ |a|) :
    |y - (Sl + Sr)| ≤ (Nl + Nr - 1) * u * (Al + Ar) + (Nl + Nr - 1) * (P * 2) * η :=
  (tree_node hu hη hP hNl hNr hSl hSr el er hE hNa hNb).trans (by
    gcongr <;> rcases hNl with h | h <;> rcases hNr with h' | h' <;> linarith)

/-- **The tree bound** (Jeannerod and Rump's `(n - 1) · u` for summation in any order): for
every format, every rule `r` whose words err by at most `u · |x| + η` (`0 ≤ u`, `0 ≤ η`,
`NumRule.ErrLe`) and are nearest among its values (`NumRule.NearestLe`), every two-operand tree
each of whose additions is under `r`, every leaf valuation, every value `y` the tree yields and
every `D` at or above its depth, with `n` leaves,
`|y - Σ v| ≤ (n - 1) · u · Σ |v| + (n - 1) (1 + u) ^ D · η`. At a node whose one subtree is below
`u` times the other in `Σ |v|`, the larger subtree's value (a value of `r`, when it has two leaves
or more) bounds the rounding error by the smaller's value; otherwise `ErrLe` does, and `u` times
each subtree's error is at most its `(n - 1) · u` times the other's `Σ |v|` (`tree_node`). At a
chain `FTree.chain r a bs`, `n - 1 = bs.length` and the depth is `bs.length`
(`FTree.depth_chain`), so at `D = bs.length` the bound is `FTree.abs_sub_sum_le_chain`'s, with the
same premises; at `u ≤ 1`, `(1 + u) ^ D ≤ 2 ^ D` gives `FTree.Yields.abs_sub_sum_le_sharp`. -/
theorem FTree.Yields.abs_sub_sum_le_tree {r : NumRule fo} {u η : ℝ} (hu : 0 ≤ u)
    (hη : 0 ≤ η) (hr : r.ErrLe u η) (hn : r.NearestLe) {v : ι → ℝ} {t : FTree fo ι} {y : ℝ}
    (hy : t.Yields v y) (ht : t.AddsBy (· = r)) {D : ℕ} (hD : t.depth ≤ D) :
    |y - (t.leaves.map v).sum| ≤
      ((t.leaves.length : ℝ) - 1) * u * (t.leaves.map fun i => |v i|).sum +
        ((t.leaves.length : ℝ) - 1) * (1 + u) ^ D * η := by
  induction hy generalizing D with
  | fused => cases ht
  | leaf i => simp [FTree.leaves]
  | @add r' l r'' a b w hl hr' hw ihl ihr =>
    cases ht with | add hP hAl hAr => ?_
    obtain rfl : r' = r := hP
    simp only [FTree.depth] at hD
    obtain ⟨D', rfl⟩ : ∃ D', D = D' + 1 := ⟨D - 1, by omega⟩
    have el := ihl hAl (D := D') (by omega)
    have er := ihr hAr (D := D') (by omega)
    have hNa : 2 ≤ (l.leaves.length : ℝ) → |w.toReal - (a + b)| ≤ |b| := fun h2 => by
      obtain ⟨x', w', hw', rfl⟩ := yields_met_of_two_le hl hAl (by exact_mod_cast h2)
      simpa using hn _ _ w w' hw hw'
    have hNb : 2 ≤ (r''.leaves.length : ℝ) → |w.toReal - (a + b)| ≤ |a| := fun h2 => by
      obtain ⟨x', w', hw', rfl⟩ := yields_met_of_two_le hr' hAr (by exact_mod_cast h2)
      simpa using hn _ _ w w' hw hw'
    have nl := hAl.depth_lt
    have nr := hAr.depth_lt
    have hdl : (l.leaves.length : ℝ) = 1 ∨ 2 ≤ (l.leaves.length : ℝ) := by
      rcases (show l.leaves.length = 1 ∨ 2 ≤ l.leaves.length by omega) with h | h
      · exact Or.inl (by exact_mod_cast h)
      · exact Or.inr (by exact_mod_cast h)
    have hdr : (r''.leaves.length : ℝ) = 1 ∨ 2 ≤ (r''.leaves.length : ℝ) := by
      rcases (show r''.leaves.length = 1 ∨ 2 ≤ r''.leaves.length by omega) with h | h
      · exact Or.inl (by exact_mod_cast h)
      · exact Or.inr (by exact_mod_cast h)
    simp only [FTree.leaves, List.map_append, List.sum_append, List.length_append, Nat.cast_add]
    rw [pow_succ]
    exact tree_node hu hη (one_le_pow₀ (by linarith)) hdl hdr (abs_sum_map_le _ _)
      (abs_sum_map_le _ _) el er (hr _ _ hw) hNa hNb

/-- **The sharp bound at every tree** (Jeannerod and Rump's `(n - 1) · u` for summation in any
order): for every format, every rule `r` whose words err by at most `u · |x| + η`
(`0 ≤ u ≤ 1`, `0 ≤ η`, `NumRule.ErrLe`) and are nearest among its values (`NumRule.NearestLe`),
every two-operand tree each of whose additions is under `r`, every leaf valuation, every value
`y` the tree yields and every `D` at or above its depth, with `n` leaves,
`|y - Σ v| ≤ (n - 1) · u · Σ |v| + (n - 1) · 2 ^ D · η`: the corollary of
`FTree.Yields.abs_sub_sum_le_tree` at `(1 + u) ^ D ≤ 2 ^ D`. The underflow term is coarser than
the chain's `(n - 1) (1 + u) ^ (n - 1) · η` (`FTree.abs_sub_sum_le_chain`). -/
theorem FTree.Yields.abs_sub_sum_le_sharp {r : NumRule fo} {u η : ℝ} (hu : 0 ≤ u) (hu1 : u ≤ 1)
    (hη : 0 ≤ η) (hr : r.ErrLe u η) (hn : r.NearestLe) {v : ι → ℝ} {t : FTree fo ι} {y : ℝ}
    (hy : t.Yields v y) (ht : t.AddsBy (· = r)) {D : ℕ} (hD : t.depth ≤ D) :
    |y - (t.leaves.map v).sum| ≤
      ((t.leaves.length : ℝ) - 1) * u * (t.leaves.map fun i => |v i|).sum +
        ((t.leaves.length : ℝ) - 1) * 2 ^ D * η := by
  have h := hy.abs_sub_sum_le_tree hu hη hr hn ht hD
  have hn1 : (0 : ℝ) ≤ (t.leaves.length : ℝ) - 1 := by
    have h1 : 1 ≤ t.leaves.length := by have := ht.depth_lt; omega
    have h1' : (1 : ℝ) ≤ t.leaves.length := by exact_mod_cast h1
    linarith
  have hp := pow_le_pow_left₀ (by linarith : (0 : ℝ) ≤ 1 + u) (by linarith : 1 + u ≤ 2) D
  have := mul_le_mul_of_nonneg_right (mul_le_mul_of_nonneg_left hp hn1) hη
  linarith

/-- **The tree bound over an order set**: for every format, every order set `O` and every tree
of `O` whose additions are nearest-even, every leaf valuation and every value `y` the tree yields,
`|y - Σ v| ≤ (n - 1) · u · Σ |v| + (n - 1) (1 + u) ^ O.depth · η` over the `n` leaves of `O`, with
FloatLib's `unitRoundoffAt fo` and `underflowErrorAt fo` (`FTree.Yields.abs_sub_sum_le_tree`). At
`chainPerm` (depth `n - 1`) it is `OrderSet.chainPerm_abs_sub_sum_le_sharp`'s bound, and it gives
`OrderSet.abs_sub_sum_le_sharp`'s at `1 + u ≤ 2`. -/
theorem OrderSet.abs_sub_sum_le_tree (O : OrderSet fo ι) (v : ι → ℝ) {t : FTree fo ι}
    (ht : t ∈ O.trees) (hr : t.AddsBy (· = .cr .nearest)) {y : ℝ} (hy : t.Yields v y) :
    |y - (O.leaves.map v).sum| ≤
      ((O.leaves.length : ℝ) - 1) * Model.unitRoundoffAt fo * (O.leaves.map fun i => |v i|).sum +
        ((O.leaves.length : ℝ) - 1) * (1 + Model.unitRoundoffAt fo) ^ O.depth *
          Model.underflowErrorAt fo := by
  have he := NumRule.errLe_cr (fo := fo) .nearest
  rw [Model.unitRoundoffIn_nearest, Model.underflowErrorIn_nearest] at he
  have hp := O.once t ht
  have h := hy.abs_sub_sum_le_tree (Model.unitRoundoffAt_pos fo).le
    (Model.underflowErrorAt_pos fo).le he NumRule.nearestLe_cr_nearest hr (O.depth_le t ht)
  rwa [(hp.map v).sum_eq, (hp.map fun i => |v i|).sum_eq, hp.length_eq] at h

/-- **The sharp bound over an order set**: for every format, every order set `O` and every tree
of `O` whose additions are nearest-even, every leaf valuation and every value `y` the tree yields,
`|y - Σ v| ≤ (n - 1) · u · Σ |v| + (n - 1) · 2 ^ O.depth · η` over the `n` leaves of `O`, with
FloatLib's `unitRoundoffAt fo` and `underflowErrorAt fo` (`FTree.Yields.abs_sub_sum_le_sharp`). -/
theorem OrderSet.abs_sub_sum_le_sharp (O : OrderSet fo ι) (v : ι → ℝ) {t : FTree fo ι}
    (ht : t ∈ O.trees) (hr : t.AddsBy (· = .cr .nearest)) {y : ℝ} (hy : t.Yields v y) :
    |y - (O.leaves.map v).sum| ≤
      ((O.leaves.length : ℝ) - 1) * Model.unitRoundoffAt fo * (O.leaves.map fun i => |v i|).sum +
        ((O.leaves.length : ℝ) - 1) * 2 ^ O.depth * Model.underflowErrorAt fo := by
  have he := NumRule.errLe_cr (fo := fo) .nearest
  rw [Model.unitRoundoffIn_nearest, Model.underflowErrorIn_nearest] at he
  have hp := O.once t ht
  have h := hy.abs_sub_sum_le_sharp (Model.unitRoundoffAt_pos fo).le
    (Model.unitRoundoffAt_lt_one fo).le (Model.underflowErrorAt_pos fo).le he
    NumRule.nearestLe_cr_nearest hr (O.depth_le t ht)
  rwa [(hp.map v).sum_eq, (hp.map fun i => |v i|).sum_eq, hp.length_eq] at h

/-- The leaves of lane `i`'s chain in `bflyChains`: its `m` values `i + W k`. -/
def OrderSet.laneLeaves (W m i : ℕ) : List ℕ := (List.range m).map fun k => i + W * k

/-- A butterfly over `W` lanes with a chain at each lane: the graft of `butterfly r W offs h`
with, at lane `i`, the chains of its `m` values `i + W k` in any order (`laneLeaves`), of depth
`offs.length + (m - 1)`. -/
def OrderSet.bflyChains (r : NumRule fo) (W : ℕ) (offs : List ℕ)
    (h : ∀ i < W, (FTree.bflyLeaves offs i).Perm (List.range W)) (m : ℕ) : OrderSet fo ℕ :=
  graft (butterfly r W offs h) (fun i => chainPerm r (laneLeaves W m i)) (m - 1) fun i _ => by
    simp [chainPerm, laneLeaves]

/-- **The butterfly-then-chain corollary**: for every format, lane count, offset list, chain
length `m` and tree of `bflyChains` under nearest-even additions, the error is at most
`((1 + u) ^ (offs.length + (m - 1)) - 1) · Σ |v| + (n - 1) (1 + u) ^ (offs.length + (m - 1)) · η`
over the `n` leaves. -/
theorem OrderSet.bflyChains_abs_sub_sum_le {W : ℕ} {offs : List ℕ} {h} {m : ℕ} (v : ℕ → ℝ)
    {t : FTree fo ℕ} (ht : t ∈ (bflyChains (.cr .nearest) W offs h m).trees) {y : ℝ}
    (hy : t.Yields v y) :
    |y - (((List.range W).flatMap (laneLeaves W m)).map v).sum| ≤
      ((1 + Model.unitRoundoffAt fo) ^ (offs.length + (m - 1)) - 1) *
          (((List.range W).flatMap (laneLeaves W m)).map fun i => |v i|).sum +
        ((((List.range W).flatMap (laneLeaves W m)).length : ℝ) - 1) *
          (1 + Model.unitRoundoffAt fo) ^ (offs.length + (m - 1)) * Model.underflowErrorAt fo :=
  (bflyChains _ W offs h m).abs_sub_sum_le_nearest v ht
    (addsBy_of_mem_graft (fun _ => addsBy_of_mem_butterfly)
      (fun _ _ => addsBy_of_mem_chainPerm) ht) hy

/-- The leaves of chunk `i` of `splitK`: its `m` values `m i + k`, `k < m`. -/
def OrderSet.chunkLeaves (m i : ℕ) : List ℕ := (List.range m).map fun k => m * i + k

/-- A split-K reduction: the graft of the combining order set `C`, over the partial indices, with,
at partial `i`, the chains of its `m` contiguous leaves `m i + k` in any order (`chunkLeaves`),
each addition under `r`, of depth `C.depth + (m - 1)`. -/
def OrderSet.splitK (C : OrderSet fo ℕ) (r : NumRule fo) (m : ℕ) : OrderSet fo ℕ :=
  graft C (fun i => chainPerm r (chunkLeaves m i)) (m - 1) fun i _ => by
    simp [chainPerm, chunkLeaves]

/-- Every tree of `splitK C r m` adds under `P`, for every `P`, when every tree of `C` does and
`P r`. -/
theorem OrderSet.addsBy_of_mem_splitK {P : NumRule fo → Prop} {C : OrderSet fo ℕ}
    {r : NumRule fo} {m : ℕ} (hC : ∀ t ∈ C.trees, t.AddsBy P) (hr : P r) {s : FTree fo ℕ}
    (hs : s ∈ (splitK C r m).trees) : s.AddsBy P :=
  addsBy_of_mem_graft hC (fun _ _ ht => (addsBy_of_mem_chainPerm ht).mono fun _ h => h ▸ hr) hs

/-- **The error bound at nonnegative leaves** (the machine-free sum-of-squares part of the
TxVerify adapter's `rms_family`, its RmsFamily.lean, since deleted, over an order set): for every format, every order set `O` of `n` leaves, every leaf
valuation `sq` nonnegative
and at most `B` at the leaves of `O`, every tree of `O` whose additions err by at most
`u · |x| + η` and every value `y` it yields,
`|y - Σ sq| ≤ ((1 + u) ^ O.depth - 1) · Σ sq + (n - 1) (1 + u) ^ O.depth · η`,
`|y| ≤ (1 + u) ^ O.depth · (n · B + (n - 1) · η)` and `0 ≤ Σ sq`. The adapter's range premise
(each rounding within its bound only on `|z| ≤ K`) is absent: `NumRule.ErrLe` bounds every word
meeting the rule at every real, finite or not, so the bound is on the real value of every value
that the tree yields (finite words only for rules whose `NumRule.Meets` asks for one, such as
`cr m`, `faithful` and `exact`); it does not say that one exists
(`OrderSet.yields_of_cert` gives one on a grid in range). `OrderSet.rms_family`
(GPUCore/Num/Rms.lean) carries it through RMSNorm's steps after the sum. -/
theorem OrderSet.abs_sub_sum_le_of_nonneg (O : OrderSet fo ι) {u η B : ℝ} (hu : 0 ≤ u)
    (hη : 0 ≤ η) (sq : ι → ℝ) (hsq : ∀ i ∈ O.leaves, 0 ≤ sq i) (hB : ∀ i ∈ O.leaves, sq i ≤ B)
    {t : FTree fo ι} (ht : t ∈ O.trees) (hr : t.AddsBy fun r => r.ErrLe u η) {y : ℝ}
    (hy : t.Yields sq y) :
    |y - (O.leaves.map sq).sum| ≤ ((1 + u) ^ O.depth - 1) * (O.leaves.map sq).sum +
        ((O.leaves.length : ℝ) - 1) * (1 + u) ^ O.depth * η ∧
      |y| ≤ (1 + u) ^ O.depth * ((O.leaves.length : ℝ) * B + ((O.leaves.length : ℝ) - 1) * η) ∧
      0 ≤ (O.leaves.map sq).sum := by
  have habs : (O.leaves.map fun i => |sq i|) = O.leaves.map sq :=
    List.map_congr_left fun i hi => abs_of_nonneg (hsq i hi)
  have h := O.abs_sub_sum_le hu hη sq ht hr hy
  rw [habs] at h
  have h0 : 0 ≤ (O.leaves.map sq).sum := by simpa [habs] using sum_map_abs_nonneg O.leaves sq
  have hS : (O.leaves.map sq).sum ≤ (O.leaves.length : ℝ) * B := by
    have := List.sum_le_length_nsmul (O.leaves.map sq) B fun x hx => by
      obtain ⟨i, hi, rfl⟩ := List.mem_map.1 hx
      exact hB i hi
    simpa using this
  have hP : 1 ≤ (1 + u) ^ O.depth := one_le_pow₀ (by linarith)
  refine ⟨h, ?_, h0⟩
  have hy' : |y| ≤ |(O.leaves.map sq).sum| + |y - (O.leaves.map sq).sum| := by
    simpa using abs_add_le (O.leaves.map sq).sum (y - (O.leaves.map sq).sum)
  rw [abs_of_nonneg h0] at hy'
  nlinarith

/-! ## Integer rules: wrapping is order-free -/

namespace FTree

mutual
/-- The integer the tree gives under the integer rule `R` and the leaf integers `v`: each leaf
read through `R`, an addition and a fused node the rule applied to the exact integer sum of their
operands' integers (R-ORDER-INT). -/
def intVal (R : IntRule) (v : ι → ℤ) : FTree fo ι → ℤ
  | .leaf i => R.fit (v i)
  | .add _ l r => R.fit (intVal R v l + intVal R v r)
  | .fused _ ts acc => R.fit (intVal R v acc + intValList R v ts)
/-- The sum of `intVal` over a list of trees. -/
def intValList (R : IntRule) (v : ι → ℤ) : List (FTree fo ι) → ℤ
  | [] => 0
  | t :: ts => intVal R v t + intValList R v ts
end

mutual
/-- **Wrapping gives the wrapped exact sum**: for every width `w`, every integer valuation and
every tree, fused nodes included, `t.intVal (.wrap w) v = Int.bmod (Σ v) (2 ^ w)`. -/
theorem intVal_wrap (w : ℕ) (v : ι → ℤ) :
    ∀ t : FTree fo ι, t.intVal (.wrap w) v = Int.bmod (t.leaves.map v).sum (2 ^ w)
  | .leaf i => by simp [intVal, leaves, IntRule.fit]
  | .add _ l r => by
    simp only [intVal, IntRule.fit, intVal_wrap w v l, intVal_wrap w v r, leaves, List.map_append,
      List.sum_append, Int.bmod_add_bmod, Int.add_bmod_bmod]
  | .fused _ ts acc => by
    simp only [intVal, IntRule.fit, intVal_wrap w v acc, leaves, List.map_append, List.sum_append,
      Int.bmod_add_bmod]
    rw [← Int.add_bmod_bmod, intValList_wrap w v ts, Int.add_bmod_bmod]
/-- `intVal_wrap` on a list of trees, modulo `2 ^ w`. -/
theorem intValList_wrap (w : ℕ) (v : ι → ℤ) :
    ∀ ts : List (FTree fo ι),
      Int.bmod (intValList (.wrap w) v ts) (2 ^ w) = Int.bmod ((leavesList ts).map v).sum (2 ^ w)
  | [] => by simp [intValList, leavesList]
  | t :: ts => by
    simp only [intValList, leavesList, intVal_wrap w v t, List.map_append, List.sum_append,
      Int.bmod_add_bmod]
    rw [← Int.add_bmod_bmod, intValList_wrap w v ts, Int.add_bmod_bmod]
end

mutual
/-- **A rule that fixes the certified range gives the exact sum**: for every integer rule that
fixes every integer of magnitude at most `C`, every integer valuation and every tree, fused nodes
included, with `Σ |v| ≤ C` over its leaves, `t.intVal R v = Σ v`. -/
theorem intVal_eq_sum {R : IntRule} {C : ℤ} (hR : ∀ x, |x| ≤ C → R.fit x = x) (v : ι → ℤ) :
    ∀ t : FTree fo ι, (t.leaves.map fun i => |v i|).sum ≤ C → t.intVal R v = (t.leaves.map v).sum
  | .leaf i, h => by
    simp only [leaves, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero] at h ⊢
    exact hR _ h
  | .add _ l r, h => by
    simp only [leaves, List.map_append, List.sum_append] at h ⊢
    have h0l := sum_map_abs_nonneg l.leaves v
    have h0r := sum_map_abs_nonneg r.leaves v
    rw [intVal, intVal_eq_sum hR v l (by linarith), intVal_eq_sum hR v r (by linarith)]
    refine hR _ ((abs_add_le _ _).trans ?_)
    linarith [abs_sum_map_le l.leaves v, abs_sum_map_le r.leaves v]
  | .fused _ ts acc, h => by
    simp only [leaves, List.map_append, List.sum_append] at h ⊢
    have h0a := sum_map_abs_nonneg acc.leaves v
    have h0t := sum_map_abs_nonneg (leavesList ts) v
    rw [intVal, intVal_eq_sum hR v acc (by linarith), intValList_eq_sum hR v ts (by linarith)]
    refine hR _ ((abs_add_le _ _).trans ?_)
    linarith [abs_sum_map_le acc.leaves v, abs_sum_map_le (leavesList ts) v]
/-- `intVal_eq_sum` on a list of trees. -/
theorem intValList_eq_sum {R : IntRule} {C : ℤ} (hR : ∀ x, |x| ≤ C → R.fit x = x)
    (v : ι → ℤ) : ∀ ts : List (FTree fo ι), ((leavesList ts).map fun i => |v i|).sum ≤ C →
      intValList R v ts = ((leavesList ts).map v).sum
  | [], _ => by simp [intValList, leavesList]
  | t :: ts, h => by
    simp only [leavesList, List.map_append, List.sum_append] at h ⊢
    have h0 := sum_map_abs_nonneg t.leaves v
    have h1 := sum_map_abs_nonneg (leavesList ts) v
    rw [intValList, intVal_eq_sum hR v t (by linarith), intValList_eq_sum hR v ts (by linarith)]
end

end FTree

/-- Saturation to `[lo, hi]` fixes every integer of magnitude at most `C` when `lo ≤ -C` and
`C ≤ hi`. -/
theorem IntRule.fit_satfinite {lo hi C : ℤ} (hlo : lo ≤ -C) (hhi : C ≤ hi) {x : ℤ}
    (hx : |x| ≤ C) : (IntRule.satfinite lo hi).fit x = x := by
  rw [abs_le] at hx
  simp only [IntRule.fit]
  rw [min_eq_right (by linarith), max_eq_right (by linarith)]

/-- **Wrapping over an order set** (REDESIGN.md section 7.8): for every order set, width `w`,
integer valuation and tree of the order set, `t.intVal (.wrap w) v = Int.bmod (Σ v) (2 ^ w)` over
the order set's leaves. -/
theorem OrderSet.intVal_wrap (O : OrderSet fo ι) (w : ℕ) (v : ι → ℤ) {t : FTree fo ι}
    (ht : t ∈ O.trees) : t.intVal (.wrap w) v = Int.bmod (O.leaves.map v).sum (2 ^ w) := by
  rw [FTree.intVal_wrap, ((O.once t ht).map v).sum_eq]

/-- **`intWrap_orderFree`** (REDESIGN.md section 7.8): for every order set, width, integer
valuation and two trees of the order set, wrapping addition gives the same integer. -/
theorem OrderSet.intWrap_orderFree (O : OrderSet fo ι) (w : ℕ) (v : ι → ℤ) {t t' : FTree fo ι}
    (ht : t ∈ O.trees) (ht' : t' ∈ O.trees) : t.intVal (.wrap w) v = t'.intVal (.wrap w) v := by
  rw [O.intVal_wrap w v ht, O.intVal_wrap w v ht']

/-- **Saturation under a certificate** (REDESIGN.md section 7.8): for every order set, range
`[lo, hi]` and integer valuation with `Σ |v| ≤ C`, `lo ≤ -C` and `C ≤ hi` (PTX `.satfinite` with
`|c| + Σ |ab| ≤ MAX_INT32`), every tree of the order set gives the exact sum, so all give the
same integer. -/
theorem OrderSet.intVal_satfinite (O : OrderSet fo ι) {lo hi C : ℤ} (hlo : lo ≤ -C)
    (hhi : C ≤ hi) (v : ι → ℤ) (hC : (O.leaves.map fun i => |v i|).sum ≤ C) {t : FTree fo ι}
    (ht : t ∈ O.trees) : t.intVal (.satfinite lo hi) v = (O.leaves.map v).sum := by
  have hp := O.once t ht
  rw [FTree.intVal_eq_sum (fun x hx => IntRule.fit_satfinite hlo hhi hx) v t
    (by rwa [(hp.map fun i => |v i|).sum_eq]), (hp.map v).sum_eq]

/-! ## Exactness on a power-of-two grid -/

/-- A spread certificate of the values `xs` (REDESIGN.md section 7.5): every value is an integer
multiple of `2 ^ q`, and `Σ |x| ≤ M`. -/
structure SpreadCert (xs : List ℝ) where
  /-- The grid exponent. -/
  q : ℤ
  /-- The bound on `Σ |x|`. -/
  M : ℝ
  /-- Every value is on the grid `2 ^ q`. -/
  grid : ∀ x ∈ xs, ∃ k : ℤ, x = k * 2 ^ q
  /-- `Σ |x| ≤ M`. -/
  bound : (xs.map abs).sum ≤ M

/-- Every word meeting the rule at a value of the grid of `fo` is that value. -/
def NumRule.FixesGrid (r : NumRule fo) : Prop :=
  ∀ (x : ℝ) (w : Model fo), GenericRepresentable binaryRadix (Model.fexpOf fo) x → r.Meets x w →
    w.toReal = x

/-- Correct rounding in every mode fixes the grid, in every format. -/
theorem NumRule.fixesGrid_cr (m : Model.IEEERoundingMode) : (NumRule.cr m : NumRule fo).FixesGrid :=
  fun _ _ hx hw => hw.2.trans (Model.roundAt_of_genericFormat fo hx m)

/-- A faithful rounding fixes the grid, in every format. -/
theorem NumRule.fixesGrid_faithful : (NumRule.faithful : NumRule fo).FixesGrid := fun x w hx hw =>
  hw.2.elim (fun h => NumRule.fixesGrid_cr .down x w hx ⟨hw.1, h⟩)
    (fun h => NumRule.fixesGrid_cr .up x w hx ⟨hw.1, h⟩)

/-- **An integer multiple of a power of two is a value of the format** when the integer has at
most the format's precision `p = fracWidth + 1` in bits and the power is at or above the least
subnormal, for every format. -/
theorem genericRepresentable_int_mul_zpow {k q : ℤ} (hk : |(k : ℝ)| < 2 ^ (fo.fracWidth + 1))
    (hq : fo.minSubnormalExponent ≤ q) :
    GenericRepresentable binaryRadix (Model.fexpOf fo) (k * 2 ^ q) := by
  have hprec : (0 : ℤ) < (fo.fracWidth : ℤ) + 1 := by positivity
  have hk' : k.natAbs < 2 ^ (fo.fracWidth + 1) := by
    have : |k| < 2 ^ (fo.fracWidth + 1) := by exact_mod_cast hk
    rw [← Int.natCast_natAbs] at this
    exact_mod_cast this
  exact generic_of_fltFormat (β := binaryRadix) fo.minSubnormalExponent ((fo.fracWidth : ℤ) + 1)
    hprec _ ⟨hprec, ⟨k, q⟩, by simp [FloatLib.Floats.Formats.Flocq.toReal, bpow_binaryRadix],
      by rw [show ((fo.fracWidth : ℤ) + 1).toNat = fo.fracWidth + 1 by omega]; exact hk', hq⟩

private theorem exists_sum_eq_int_mul {q : ℤ} (l : List ι) (v : ι → ℝ)
    (h : ∀ i ∈ l, ∃ k : ℤ, v i = k * 2 ^ q) : ∃ k : ℤ, (l.map v).sum = k * 2 ^ q := by
  induction l with
  | nil => exact ⟨0, by simp⟩
  | cons i l ih =>
    obtain ⟨k₁, h₁⟩ := h i (by simp)
    obtain ⟨k₂, h₂⟩ := ih fun j hj => h j (by simp [hj])
    exact ⟨k₁ + k₂, by simp [h₁, h₂]; ring⟩

/-- **A two-operand tree is exact on a power-of-two grid**: for every format, every tree whose
additions fix the grid, every leaf valuation on the grid `2 ^ q` with `2 ^ q` at or above the
least subnormal and `Σ |v| < 2 ^ p · 2 ^ q`, and every value `y` the tree yields, `y = Σ v`. That
the tree yields a value, under `Σ |v|` at most the largest finite value, is
`FTree.AddsBy.yields_sum_of_grid`. -/
theorem FTree.Yields.eq_sum_of_grid {v : ι → ℝ} {t : FTree fo ι} {y : ℝ} (hy : t.Yields v y)
    (hr : t.AddsBy NumRule.FixesGrid) {q : ℤ} (hq : fo.minSubnormalExponent ≤ q)
    (hgrid : ∀ i ∈ t.leaves, ∃ k : ℤ, v i = k * 2 ^ q)
    (hM : (t.leaves.map fun i => |v i|).sum < 2 ^ (fo.fracWidth + 1) * 2 ^ q) :
    y = (t.leaves.map v).sum := by
  induction hy with
  | fused => cases hr
  | leaf i => simp [FTree.leaves]
  | @add r l r' a b w hl hr' hw ihl ihr =>
    cases hr with | add hP hAl hAr => ?_
    simp only [FTree.leaves, List.map_append, List.sum_append, List.mem_append] at hgrid hM ⊢
    have h0l := sum_map_abs_nonneg l.leaves v
    have h0r := sum_map_abs_nonneg r'.leaves v
    have ha := ihl hAl (fun i hi => hgrid i (.inl hi)) (by linarith)
    have hb := ihr hAr (fun i hi => hgrid i (.inr hi)) (by linarith)
    subst ha hb
    obtain ⟨k, hk⟩ := exists_sum_eq_int_mul (l.leaves ++ r'.leaves) v
      fun i hi => hgrid i (List.mem_append.1 hi)
    rw [List.map_append, List.sum_append] at hk
    have hs : |(l.leaves.map v).sum + (r'.leaves.map v).sum| < 2 ^ (fo.fracWidth + 1) * 2 ^ q :=
      ((abs_add_le _ _).trans (add_le_add (abs_sum_map_le _ v) (abs_sum_map_le _ v))).trans_lt hM
    have hq0 : (0 : ℝ) < 2 ^ q := zpow_pos (by norm_num) q
    rw [hk, abs_mul, abs_of_pos hq0] at hs
    exact hP _ w (hk ▸ genericRepresentable_int_mul_zpow (lt_of_mul_lt_mul_right hs hq0.le) hq) hw

/-- **`exact_of_cert`** (REDESIGN.md section 7.5, two-operand trees): for every format, every
order set, every leaf valuation with a spread certificate whose grid `2 ^ q` is at or above the
least subnormal and whose bound is `M < 2 ^ p · 2 ^ q` (`p = fracWidth + 1`), every value that a
tree of the order set whose additions fix the grid yields is the exact sum. That a value exists
needs section 7.5's (iii), `M` at most the largest finite value (`OrderSet.yields_of_cert`);
without it there may be none (`OrderSet.not_yields_of_cert`). FDPA nodes are excluded
(R-ORDER-FUSED: the trees add by `FTree.AddsBy`, two-operand); one FDPA block on the grid is
`FDPA.blockVal_eq_of_cert`. -/
theorem OrderSet.exact_of_cert (O : OrderSet fo ι) (v : ι → ℝ) (c : SpreadCert (O.leaves.map v))
    (hq : fo.minSubnormalExponent ≤ c.q) (hM : c.M < 2 ^ (fo.fracWidth + 1) * 2 ^ c.q)
    {t : FTree fo ι} (ht : t ∈ O.trees) (hr : t.AddsBy NumRule.FixesGrid) {y : ℝ}
    (hy : t.Yields v y) : y = (O.leaves.map v).sum := by
  have hp := O.once t ht
  rw [← (hp.map v).sum_eq]
  refine hy.eq_sum_of_grid hr hq (fun i hi => c.grid _ (List.mem_map_of_mem (hp.subset hi))) ?_
  rw [(hp.map fun i => |v i|).sum_eq]
  refine lt_of_le_of_lt ?_ hM
  simpa [List.map_map, Function.comp_def] using c.bound

/-- `exact_of_cert` for additions each correctly rounded in some mode or faithful, for every
format, order set and certified valuation: every value that such a tree yields is the exact sum
(that one exists is `OrderSet.yields_of_cert_cr`). -/
theorem OrderSet.exact_of_cert_cr (O : OrderSet fo ι) (v : ι → ℝ) (c : SpreadCert (O.leaves.map v))
    (hq : fo.minSubnormalExponent ≤ c.q) (hM : c.M < 2 ^ (fo.fracWidth + 1) * 2 ^ c.q)
    {t : FTree fo ι} (ht : t ∈ O.trees) (hr : t.AddsBy fun r => (∃ m, r = .cr m) ∨ r = .faithful)
    {y : ℝ} (hy : t.Yields v y) : y = (O.leaves.map v).sum :=
  O.exact_of_cert v c hq hM ht (hr.mono fun r hr => by
    rcases hr with ⟨m, rfl⟩ | rfl
    · exact NumRule.fixesGrid_cr m
    · exact NumRule.fixesGrid_faithful) hy

/-! ### One FDPA block on a power-of-two grid -/

/-- Every rounding mode gives every integer itself. -/
private theorem alignInt_intCast (m : Model.IEEERoundingMode) (n : ℤ) : alignInt m n = n := by
  cases m <;> norm_num [alignInt]

/-- Alignment to a multiple of `2 ^ e` fixes every multiple of `2 ^ q` for `e ≤ q`. -/
private theorem alignAt_int_mul_zpow (m : Model.IEEERoundingMode) {e q : ℤ} (he : e ≤ q)
    (k : ℤ) : alignAt m e (k * 2 ^ q) = k * 2 ^ q := by
  obtain ⟨n, rfl⟩ : ∃ n : ℕ, q = e + n := ⟨(q - e).toNat, by omega⟩
  have h2 : (2 : ℝ) ^ e ≠ 0 := zpow_ne_zero _ two_ne_zero
  have hx : (k : ℝ) * 2 ^ (e + (n : ℤ)) / 2 ^ e = ((k * 2 ^ n : ℤ) : ℝ) := by
    rw [zpow_add₀ two_ne_zero, zpow_natCast, div_eq_iff h2]
    push_cast
    ring
  rw [alignAt, hx, alignInt_intCast]
  push_cast
  rw [zpow_add₀ two_ne_zero, zpow_natCast]
  ring

/-- Alignment at or below the grid fixes every addend on it. -/
private theorem sum_map_alignAt {α : Type} (m : Model.IEEERoundingMode) {e q : ℤ} (he : e ≤ q)
    (f : α → ℝ) (xs : List α) (h : ∀ x ∈ xs, ∃ k : ℤ, f x = k * 2 ^ q) :
    (xs.map fun x => alignAt m e (f x)).sum = (xs.map f).sum := by
  congr 1
  refine List.map_congr_left fun x hx => ?_
  obtain ⟨k, hk⟩ := h x hx
  rw [hk, alignAt_int_mul_zpow m he]

/-- The aligned sum at value exponents of addends on the grid `2 ^ q` whose alignment step
`2 ^ (e_ref - F)` divides `2 ^ q` is their sum. -/
private theorem alignedSumAt_eq_sum (m : Model.IEEERoundingMode) (F : ℕ) (rule : AlignRule)
    (cSub : Bool) {q : ℤ} (xs : List ℝ) (hgrid : ∀ x ∈ xs, ∃ k : ℤ, x = k * 2 ^ q)
    (hdiv : ∀ E, topExp xs = some E → rule.ref cSub E - F ≤ q) :
    alignedSumAt m F rule cSub xs = xs.sum := by
  unfold alignedSumAt
  split
  next h =>
    simp [topExp] at h
    exact (List.sum_eq_zero h).symm
  next E h => simpa using sum_map_alignAt m (hdiv E h) id xs hgrid

/-- The aligned sum at operand exponents of addends on the grid `2 ^ q` whose alignment step
`2 ^ (e_ref - F)` divides `2 ^ q` is the sum of their values. -/
private theorem alignedSumOfAt_eq_sum (m : Model.IEEERoundingMode) (F : ℕ) (rule : AlignRule)
    (cSub : Bool) {q : ℤ} (xs : List (ℝ × ℤ)) (hgrid : ∀ x ∈ xs, ∃ k : ℤ, x.1 = k * 2 ^ q)
    (hdiv : ∀ E, topExpOf xs = some E → rule.ref cSub E - F ≤ q) :
    alignedSumOfAt m F rule cSub xs = (xs.map (·.1)).sum := by
  unfold alignedSumOfAt
  split
  next h =>
    simp [topExpOf] at h
    refine (List.sum_eq_zero fun x hx => ?_).symm
    obtain ⟨a, ha, rfl⟩ := List.mem_map.1 hx
    exact h a.1 a.2 ha
  next E h => exact sum_map_alignAt m (hdiv E h) (·.1) xs hgrid

/-- The sum of certified values is a value of every format whose precision holds the bound on
the grid and whose least subnormal is at or below the grid. -/
private theorem genericRepresentable_sum_of_cert {xs : List ℝ} (cert : SpreadCert xs)
    (hq : fo.minSubnormalExponent ≤ cert.q) (hM : cert.M < 2 ^ (fo.fracWidth + 1) * 2 ^ cert.q) :
    GenericRepresentable binaryRadix (Model.fexpOf fo) xs.sum := by
  obtain ⟨k, hk⟩ := exists_sum_eq_int_mul (q := cert.q) xs id cert.grid
  rw [List.map_id] at hk
  have hs : |xs.sum| < 2 ^ (fo.fracWidth + 1) * 2 ^ cert.q := by
    refine lt_of_le_of_lt ?_ hM
    have := abs_sum_map_le xs id
    rw [List.map_id] at this
    exact this.trans (by simpa using cert.bound)
  have hq0 : (0 : ℝ) < 2 ^ cert.q := zpow_pos (by norm_num) _
  rw [hk, abs_mul, abs_of_pos hq0] at hs
  exact hk ▸ genericRepresentable_int_mul_zpow (lt_of_mul_lt_mul_right hs hq0.le) hq

/-- The reference exponent `e_ref` of one block of `p` from the accumulator value `c` over the
pairs `ps`, as `FDPA.blockVal` reads it: `p.alignRef.ref` at the largest operand exponent of
`inAddends c ps` with the flag `opSubnormalCase` when `alignRef.atOperands`, and otherwise at the
largest value exponent `topExp` of `c` and the read products with the flag `subnormalCase`;
`none` when every addend is zero. -/
noncomputable def FDPA.blockRefExp (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi)) : Option ℤ :=
  if p.alignRef.atOperands then
    (topExpOf (p.inAddends c ps)).map (p.alignRef.ref (p.opSubnormalCase c ps))
  else (topExp (c :: ps.map fun q => p.inVal q.1 * p.inVal q.2)).map
    (p.alignRef.ref (p.subnormalCase c (ps.map fun q => p.inVal q.1 * p.inVal q.2)))

/-- **One FDPA block is exact on a power-of-two grid** (REDESIGN.md section 7.5, conditions (i)
and (ii) at one block of `FDPA.blockVal`): for every FDPA, every input format, every accumulator
value `c` and every list of pairs `ps`, if the accumulator and the read products `inVal a · inVal
b` have a spread certificate whose grid `2 ^ q` is at or above the least subnormal of `out`, whose
bound is `M < 2 ^ p · 2 ^ q` (`p = out.fracWidth + 1`), and whose grid the block's alignment step
divides (`alignDivides`: `e_ref - F ≤ q` at the block's reference exponent `FDPA.blockRefExp`),
then the block returns `c` plus the sum of the read products, in every alignment and output
rounding, under every alignment rule and at either exponent source. The certificate is on the
read products: with `ftzInputs` a flushed input reads `0` (`FDPA.inVal`), so section 7.5's (iv)
is the statement that the read products are the certified leaves (R-ORDER-FUSED). Section 7.5's
(iii) is not a premise: the block's value is a real. The finite word of a chain of blocks under
(iii) is `FDPA.word_of_cert` (GPUCore/Num/Rms.lean), at every addend timing and interleave. -/
theorem FDPA.blockVal_eq_of_cert (p : FDPA) {fi : FloatFormat} (c : ℝ)
    (ps : List (Model fi × Model fi))
    (cert : SpreadCert (c :: ps.map fun q => p.inVal q.1 * p.inVal q.2))
    (hdiv : ∀ e ∈ p.blockRefExp c ps, e - p.F ≤ cert.q)
    (hq : p.out.minSubnormalExponent ≤ cert.q)
    (hM : cert.M < 2 ^ (p.out.fracWidth + 1) * 2 ^ cert.q) :
    p.blockVal c ps = c + (ps.map fun q => p.inVal q.1 * p.inVal q.2).sum := by
  have hsum : (c :: ps.map fun q => p.inVal q.1 * p.inVal q.2).sum =
      c + (ps.map fun q => p.inVal q.1 * p.inVal q.2).sum := List.sum_cons
  have hrep := genericRepresentable_sum_of_cert cert hq hM
  rw [hsum] at hrep
  unfold FDPA.blockVal
  split_ifs with hop
  · have hfst : (p.inAddends c ps).map (·.1) = c :: ps.map fun q => p.inVal q.1 * p.inVal q.2 := by
      simp [FDPA.inAddends, Function.comp_def]
    rw [alignedSumOfAt_eq_sum _ _ _ _ (q := cert.q) _
      (fun x hx => cert.grid _ (hfst ▸ List.mem_map_of_mem hx))
      (fun E hE => hdiv _ (by simp [FDPA.blockRefExp, hop, hE])), hfst, hsum]
    exact Model.roundAt_of_genericFormat p.out hrep p.outRnd
  · rw [alignedSumAt_eq_sum _ _ _ _ _ cert.grid
      (fun E hE => hdiv _ (by simp [FDPA.blockRefExp, hop, hE])), hsum]
    exact Model.roundAt_of_genericFormat p.out hrep p.outRnd

/-- `alignDivides` along a chain of blocks of `p` from the accumulator value `c`: at every block,
the alignment step at the reference exponent of the exact accumulator so far (`c` plus the read
products of the earlier blocks) divides `2 ^ q` (R-ORDER-FUSED). -/
def FDPA.ChainDivides (p : FDPA) {fi : FloatFormat} (q : ℤ) :
    ℝ → List (List (Model fi × Model fi)) → Prop
  | _, [] => True
  | c, B :: Bs => (∀ e ∈ p.blockRefExp c B, e - p.F ≤ q) ∧
      p.ChainDivides q (c + (B.map fun r => p.inVal r.1 * p.inVal r.2).sum) Bs

/-- `FDPA.chainVal_eq_of_cert` with the grid and the bound as premises. -/
private theorem chainVal_eq_of_grid (p : FDPA) (hadd : p.addend = .inBlock)
    (hint : p.interleave = none) {fi : FloatFormat} {q : ℤ} {M : ℝ}
    (hq : p.out.minSubnormalExponent ≤ q) (hM : M < 2 ^ (p.out.fracWidth + 1) * 2 ^ q) :
    ∀ (c : ℝ) (Bs : List (List (Model fi × Model fi))),
      (∀ x ∈ c :: Bs.flatten.map (fun r => p.inVal r.1 * p.inVal r.2), ∃ k : ℤ, x = k * 2 ^ q) →
      |c| + (Bs.flatten.map fun r => |p.inVal r.1 * p.inVal r.2|).sum ≤ M →
      p.ChainDivides q c Bs →
      p.chainVal c Bs = c + (Bs.flatten.map fun r => p.inVal r.1 * p.inVal r.2).sum
  | c, [], _, _, _ => by simp [FDPA.chainVal]
  | c, B :: Bs, hg, hb, hd => by
    have hB0 := sum_map_abs_nonneg B fun r => p.inVal r.1 * p.inVal r.2
    have hBs0 := sum_map_abs_nonneg Bs.flatten fun r => p.inVal r.1 * p.inVal r.2
    have hBl := abs_sum_map_le B fun r => p.inVal r.1 * p.inVal r.2
    have hcB := abs_add_le c (B.map fun r => p.inVal r.1 * p.inVal r.2).sum
    simp only [List.flatten_cons, List.map_append, List.sum_append] at hg hb ⊢
    have hgB : ∀ x ∈ c :: B.map (fun r => p.inVal r.1 * p.inVal r.2), ∃ k : ℤ, x = k * 2 ^ q :=
      fun x hx => hg x (by
        rcases List.mem_cons.1 hx with rfl | hx
        · exact List.mem_cons_self
        · exact List.mem_cons_of_mem _ (List.mem_append_left _ hx))
    have hstep : p.stepVal c B = c + (B.map fun r => p.inVal r.1 * p.inVal r.2).sum := by
      unfold FDPA.stepVal
      simp only [hadd, hint]
      exact p.blockVal_eq_of_cert c B ⟨q, M, hgB, by
        simp only [List.map_cons, List.sum_cons, List.map_map, Function.comp_def]
        linarith⟩ hd.1 hq hM
    simp only [FDPA.chainVal]
    rw [hstep, chainVal_eq_of_grid p hadd hint hq hM _ Bs ?_ (by linarith) hd.2]
    · ring
    · intro x hx
      rcases List.mem_cons.1 hx with rfl | hx
      · generalize hl : (c :: B.map fun r => p.inVal r.1 * p.inVal r.2) = l at hgB
        obtain ⟨k, hk⟩ := exists_sum_eq_int_mul (q := q) l id hgB
        rw [List.map_id, ← hl, List.sum_cons] at hk
        exact ⟨k, hk⟩
      · exact hg x (List.mem_cons_of_mem _ (List.mem_append_right _ hx))

/-- **A chain of FDPA blocks is exact on a power-of-two grid** (REDESIGN.md section 7.5,
conditions (i) and (ii) along `FDPA.chainVal`): for every FDPA whose addend is in the block and
which does not interleave, every input format, accumulator value `c` and list of blocks `Bs`, if
`c` and the read products of all the blocks have a spread certificate whose grid `2 ^ q` is at or
above the least subnormal of `out` and whose bound is `M < 2 ^ p · 2 ^ q`, and every block's
alignment step divides `2 ^ q` at its exact accumulator (`FDPA.ChainDivides`), then the chain
returns `c` plus the sum of all the read products: each block is `FDPA.blockVal_eq_of_cert` at
the exact accumulator so far, which is on the grid and within the bound (R-ORDER-FUSED). -/
theorem FDPA.chainVal_eq_of_cert (p : FDPA) (hadd : p.addend = .inBlock)
    (hint : p.interleave = none) {fi : FloatFormat} (c : ℝ)
    (Bs : List (List (Model fi × Model fi)))
    (cert : SpreadCert (c :: Bs.flatten.map fun r => p.inVal r.1 * p.inVal r.2))
    (hdiv : p.ChainDivides cert.q c Bs) (hq : p.out.minSubnormalExponent ≤ cert.q)
    (hM : cert.M < 2 ^ (p.out.fracWidth + 1) * 2 ^ cert.q) :
    p.chainVal c Bs = c + (Bs.flatten.map fun r => p.inVal r.1 * p.inVal r.2).sum :=
  chainVal_eq_of_grid p hadd hint hq hM c Bs cert.grid
    (by simpa [List.map_map, Function.comp_def] using cert.bound) hdiv

/-- **Why the grid is a power of two** (the reviewers' counterexample, REDESIGN.md section 7.5): for
every format of precision `p = fracWidth + 1 ≥ 3` whose least subnormal exponent is at most 1,
the two multiples `3 · 2 ^ (p-1)` and `3` of the grid `3` have
`|3 · 2 ^ (p-1)| + |3| < 2 ^ p · 3`, but no rounding in any mode returns their sum: it is odd,
in the binade `[2 ^ p, 2 ^ (p+1))` of ulp 2. -/
theorem not_exact_of_grid_three (hp : 2 ≤ fo.fracWidth) (he : fo.minSubnormalExponent ≤ 1) :
    |(3 * 2 ^ fo.fracWidth : ℝ)| + |(3 : ℝ)| < 2 ^ (fo.fracWidth + 1) * 3 ∧
      ∀ m : Model.IEEERoundingMode,
        Model.roundAt fo (3 * 2 ^ fo.fracWidth + 3) m ≠ 3 * 2 ^ fo.fracWidth + 3 := by
  obtain ⟨n, hn⟩ : ∃ n, fo.fracWidth = n + 2 := ⟨fo.fracWidth - 2, by omega⟩
  have hN : (4 : ℝ) ≤ 2 ^ fo.fracWidth := by
    rw [hn, pow_add]
    nlinarith [one_le_pow₀ (M₀ := ℝ) (a := 2) (n := n) (by norm_num)]
  refine ⟨?_, fun m hm => ?_⟩
  · rw [abs_of_pos (by positivity), abs_of_pos (by norm_num), pow_succ]
    linarith
  have hg := Model.genericFormat_roundAt fo (3 * 2 ^ fo.fracWidth + 3) m
  rw [hm] at hg
  have hlo : bpow binaryRadix ((fo.fracWidth + 2 : ℕ) - 1 : ℤ) ≤
      |(3 * 2 ^ fo.fracWidth + 3 : ℝ)| := by
    rw [bpow_binaryRadix, abs_of_pos (by positivity),
      show (((fo.fracWidth + 2 : ℕ) : ℤ) - 1) = ((fo.fracWidth + 1 : ℕ) : ℤ) by push_cast; ring,
      zpow_natCast, pow_succ]
    linarith
  have hhi : |(3 * 2 ^ fo.fracWidth + 3 : ℝ)| < bpow binaryRadix ((fo.fracWidth + 2 : ℕ) : ℤ) := by
    rw [bpow_binaryRadix, abs_of_pos (by positivity), zpow_natCast, pow_add]
    linarith
  have hulp := ulpAt_eq_of_bpow_le fo hlo hhi
  have hfexp : Model.fexpOf fo ((fo.fracWidth + 2 : ℕ) : ℤ) = 1 := by
    simp only [Model.fexpOf, fltExp]
    push_cast
    omega
  rw [hfexp] at hulp
  obtain ⟨k, hk⟩ := exists_int_mul_bpow_of_le_ulpAt fo hg (e := 1) (by rw [hulp])
  rw [bpow_binaryRadix, hn, pow_add] at hk
  have hk' : (3 * (2 ^ n * 4) + 3 : ℤ) = k * 2 := by exact_mod_cast hk
  omega

/-! ## A value exists on a power-of-two grid in range (section 7.5's condition (iii)) -/

/-- The rule has a finite word at every value of the format in range: at every value `x` of the
format (`GenericRepresentable` at `fexpOf fo`) with `|x|` at most the largest finite value, some
finite word meets the rule's clause at `x`. This is a premise on the additions' rules, not
REDESIGN.md section 7.5's condition (iii): it supplies a word only at a value already in range
and gives no range bound (correct rounding meets it in every format, also at review 98's
binary16 leaves, whose sum overflows). Condition (iii), no overflow, is the premise
`hfin : c.M ≤ (Model.posMaxFinite fo).toReal` of `OrderSet.yields_of_cert`. -/
def NumRule.MeetsGrid (r : NumRule fo) : Prop :=
  ∀ x : ℝ, GenericRepresentable binaryRadix (Model.fexpOf fo) x →
    |x| ≤ (Model.posMaxFinite fo).toReal → ∃ w : Model fo, w.isFinite = true ∧ r.Meets x w

/-- **A rounding rule with a mode has a finite word at every value in range**: for every format
and every rule whose modes are a nonempty list `m :: ms` (`cr m`, `faithful`, `stochastic` and
`oneOf (m :: ms)`), the rounding in `m` of a value `x` of the format is `x`, at most the largest
finite value, so FloatLib's `Model.roundReal` in `m` at `x` is a finite word meeting the clause. -/
theorem NumRule.meetsGrid_of_modes {r : NumRule fo} {m : Model.IEEERoundingMode}
    {ms : List Model.IEEERoundingMode} (hr : r.modes = some (m :: ms)) : r.MeetsGrid := by
  intro x hx hb
  have hm : Model.roundAt fo x m = x := Model.roundAt_of_genericFormat fo hx m
  by_cases h0 : x = 0
  · subst h0
    exact ⟨Model.posZero fo, Model.isFinite_posZero fo,
      (NumRule.meets_iff_of_modes hr).2 ⟨Model.isFinite_posZero fo, m, by simp, by simp⟩⟩
  · obtain ⟨hf, hv⟩ := (Model.roundReal_roundsTo (fmt := fo) m h0).finite (by rw [hm]; exact hb)
    exact ⟨_, hf, (NumRule.meets_iff_of_modes hr).2 ⟨hf, m, by simp, hv⟩⟩

/-- Correct rounding in every mode has a finite word at every value in range, in every format. -/
theorem NumRule.meetsGrid_cr (m : Model.IEEERoundingMode) :
    (NumRule.cr m : NumRule fo).MeetsGrid :=
  NumRule.meetsGrid_of_modes rfl

/-- A faithful rounding has a finite word at every value in range, in every format. -/
theorem NumRule.meetsGrid_faithful : (NumRule.faithful : NumRule fo).MeetsGrid :=
  NumRule.meetsGrid_of_modes rfl

/-- The exact rule has a finite word at every value in range, in every format: the nearest-even
rounding of the value, which is the value. -/
theorem NumRule.meetsGrid_exact : (NumRule.exact : NumRule fo).MeetsGrid := fun x hx hb => by
  obtain ⟨w, hf, hw⟩ := NumRule.meetsGrid_cr (fo := fo) .nearest x hx hb
  exact ⟨w, hf, hf, hw.2.trans (Model.roundAt_of_genericFormat fo hx _)⟩

/-- The exact rule fixes the grid, in every format. -/
theorem NumRule.fixesGrid_exact : (NumRule.exact : NumRule fo).FixesGrid := fun _ _ _ hw => hw.2

/-- Correct rounding in every mode, faithful rounding and the exact rule fix the grid and have a
finite word at every value in range, in every format. -/
theorem NumRule.fixesGrid_meetsGrid {r : NumRule fo}
    (hr : (∃ m, r = .cr m) ∨ r = .faithful ∨ r = .exact) : r.FixesGrid ∧ r.MeetsGrid := by
  rcases hr with ⟨m, rfl⟩ | rfl | rfl
  · exact ⟨NumRule.fixesGrid_cr m, NumRule.meetsGrid_cr m⟩
  · exact ⟨NumRule.fixesGrid_faithful, NumRule.meetsGrid_faithful⟩
  · exact ⟨NumRule.fixesGrid_exact, NumRule.meetsGrid_exact⟩

/-- **A two-operand tree yields the exact sum on a power-of-two grid in range** (REDESIGN.md
section 7.5, condition (iii)): for every format, every tree whose additions fix the grid and have
a finite word at every value in range, and every leaf valuation on the grid `2 ^ q` with `2 ^ q`
at or above the least subnormal, `Σ |v| < 2 ^ p · 2 ^ q` and `Σ |v|` at most the largest finite
value, the tree yields `Σ v`: every partial sum is a value of the format in range, so the
addition's rule has a finite word there, whose value is the partial sum. -/
theorem FTree.AddsBy.yields_sum_of_grid {v : ι → ℝ} {t : FTree fo ι}
    (hr : t.AddsBy fun r => r.FixesGrid ∧ r.MeetsGrid) {q : ℤ} (hq : fo.minSubnormalExponent ≤ q)
    (hgrid : ∀ i ∈ t.leaves, ∃ k : ℤ, v i = k * 2 ^ q)
    (hM : (t.leaves.map fun i => |v i|).sum < 2 ^ (fo.fracWidth + 1) * 2 ^ q)
    (hfin : (t.leaves.map fun i => |v i|).sum ≤ (Model.posMaxFinite fo).toReal) :
    t.Yields v (t.leaves.map v).sum := by
  induction hr with
  | leaf i =>
    simp only [FTree.leaves, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero]
    exact .leaf i
  | @add r l r' hP hAl hAr ihl ihr =>
    simp only [FTree.leaves, List.map_append, List.sum_append, List.mem_append] at hgrid hM hfin ⊢
    have h0l := sum_map_abs_nonneg l.leaves v
    have h0r := sum_map_abs_nonneg r'.leaves v
    have hyl := ihl (fun i hi => hgrid i (.inl hi)) (by linarith) (by linarith)
    have hyr := ihr (fun i hi => hgrid i (.inr hi)) (by linarith) (by linarith)
    obtain ⟨k, hk⟩ := exists_sum_eq_int_mul (l.leaves ++ r'.leaves) v
      fun i hi => hgrid i (List.mem_append.1 hi)
    rw [List.map_append, List.sum_append] at hk
    have hs : |(l.leaves.map v).sum + (r'.leaves.map v).sum| ≤
        (l.leaves.map fun i => |v i|).sum + (r'.leaves.map fun i => |v i|).sum :=
      (abs_add_le _ _).trans (add_le_add (abs_sum_map_le _ v) (abs_sum_map_le _ v))
    have hq0 : (0 : ℝ) < 2 ^ q := zpow_pos (by norm_num) q
    have hrep : GenericRepresentable binaryRadix (Model.fexpOf fo)
        ((l.leaves.map v).sum + (r'.leaves.map v).sum) := by
      have hs' := hs.trans_lt hM
      rw [hk, abs_mul, abs_of_pos hq0] at hs'
      rw [hk]
      exact genericRepresentable_int_mul_zpow (lt_of_mul_lt_mul_right hs' hq0.le) hq
    obtain ⟨w, -, hw⟩ := hP.2 _ hrep (hs.trans hfin)
    have hy := FTree.Yields.add w hyl hyr hw
    rwa [hP.1 _ w hrep hw] at hy

/-- **`exact_of_cert` with a value** (REDESIGN.md section 7.5 with condition (iii)): for every
format, every order set, every leaf valuation with a spread certificate whose grid `2 ^ q` is at
or above the least subnormal and whose bound is `M < 2 ^ p · 2 ^ q` and `M` at most the largest
finite value, every tree of the order set whose additions fix the grid and have a finite word at
every value in range yields the exact sum, and every value it yields is the exact sum. -/
theorem OrderSet.yields_of_cert (O : OrderSet fo ι) (v : ι → ℝ) (c : SpreadCert (O.leaves.map v))
    (hq : fo.minSubnormalExponent ≤ c.q) (hM : c.M < 2 ^ (fo.fracWidth + 1) * 2 ^ c.q)
    (hfin : c.M ≤ (Model.posMaxFinite fo).toReal) {t : FTree fo ι} (ht : t ∈ O.trees)
    (hr : t.AddsBy fun r => r.FixesGrid ∧ r.MeetsGrid) :
    t.Yields v (O.leaves.map v).sum ∧ ∀ y, t.Yields v y → y = (O.leaves.map v).sum := by
  have hp := O.once t ht
  have hb : (t.leaves.map fun i => |v i|).sum ≤ c.M := by
    rw [(hp.map fun i => |v i|).sum_eq]
    simpa [List.map_map, Function.comp_def] using c.bound
  refine ⟨?_, fun y hy => O.exact_of_cert v c hq hM ht (hr.mono fun _ h => h.1) hy⟩
  rw [← (hp.map v).sum_eq]
  exact hr.yields_sum_of_grid hq (fun i hi => c.grid _ (List.mem_map_of_mem (hp.subset hi)))
    (hb.trans_lt hM) (hb.trans hfin)

/-- `OrderSet.yields_of_cert` for additions each correctly rounded in some mode, faithful or
exact, for every format, order set and certified valuation with `M` at most the largest finite
value. -/
theorem OrderSet.yields_of_cert_cr (O : OrderSet fo ι) (v : ι → ℝ)
    (c : SpreadCert (O.leaves.map v)) (hq : fo.minSubnormalExponent ≤ c.q)
    (hM : c.M < 2 ^ (fo.fracWidth + 1) * 2 ^ c.q) (hfin : c.M ≤ (Model.posMaxFinite fo).toReal)
    {t : FTree fo ι} (ht : t ∈ O.trees)
    (hr : t.AddsBy fun r => (∃ m, r = .cr m) ∨ r = .faithful ∨ r = .exact) :
    t.Yields v (O.leaves.map v).sum ∧ ∀ y, t.Yields v y → y = (O.leaves.map v).sum :=
  O.yields_of_cert v c hq hM hfin ht (hr.mono fun _ h => NumRule.fixesGrid_meetsGrid h)

/-- **The finite word of `exact_of_cert`**: under the premises of `OrderSet.yields_of_cert`, for
every format, order set, certified valuation and tree, there is a finite word of the format whose
value is the exact sum `Σ v` and which the tree yields. -/
theorem OrderSet.exists_word_of_cert (O : OrderSet fo ι) (v : ι → ℝ)
    (c : SpreadCert (O.leaves.map v)) (hq : fo.minSubnormalExponent ≤ c.q)
    (hM : c.M < 2 ^ (fo.fracWidth + 1) * 2 ^ c.q) (hfin : c.M ≤ (Model.posMaxFinite fo).toReal)
    {t : FTree fo ι} (ht : t ∈ O.trees) (hr : t.AddsBy fun r => r.FixesGrid ∧ r.MeetsGrid) :
    ∃ w : Model fo, w.isFinite = true ∧ w.toReal = (O.leaves.map v).sum ∧ t.Yields v w.toReal := by
  have hs : |(O.leaves.map v).sum| ≤ c.M := (abs_sum_map_le O.leaves v).trans
    (by simpa [List.map_map, Function.comp_def] using c.bound)
  obtain ⟨w, hf, -, hw⟩ := NumRule.meetsGrid_exact _ (genericRepresentable_sum_of_cert c hq hM)
    (hs.trans hfin)
  refine ⟨w, hf, hw, ?_⟩
  rw [hw]
  exact (O.yields_of_cert v c hq hM hfin ht hr).1

/-- **Without condition (iii) a tree may yield no value**: for every format, every
order set of at least two leaves and every leaf valuation with a spread certificate as in
`OrderSet.exact_of_cert`, if `|Σ v|` exceeds the largest finite value, no tree of the order set
whose additions are each correctly rounded in some mode, faithful or exact yields a value: the
value would be `Σ v` (`OrderSet.exact_of_cert`), the value of the root addition's finite word,
which is at most the largest finite value in magnitude. -/
theorem OrderSet.not_yields_of_cert (O : OrderSet fo ι) (v : ι → ℝ)
    (c : SpreadCert (O.leaves.map v)) (hq : fo.minSubnormalExponent ≤ c.q)
    (hM : c.M < 2 ^ (fo.fracWidth + 1) * 2 ^ c.q) (hn : 1 < O.leaves.length)
    (hover : (Model.posMaxFinite fo).toReal < |(O.leaves.map v).sum|) {t : FTree fo ι}
    (ht : t ∈ O.trees) (hr : t.AddsBy fun r => (∃ m, r = .cr m) ∨ r = .faithful ∨ r = .exact) :
    ¬ ∃ y, t.Yields v y := by
  rintro ⟨y, hy⟩
  have hs := O.exact_of_cert v c hq hM ht
    (hr.mono fun _ h => (NumRule.fixesGrid_meetsGrid h).1) hy
  have hlen := (O.once t ht).length_eq
  cases hy with
  | fused => cases hr
  | leaf i =>
    simp only [FTree.leaves, List.length_singleton] at hlen
    omega
  | @add r l r' a b w _ _ hw =>
    cases hr with | add hP _ _ => ?_
    have hf : w.isFinite = true := by
      rcases hP with ⟨m, rfl⟩ | rfl | rfl <;> exact hw.1
    have hle := Model.abs_toReal_le_posMaxFinite_of_isFinite w hf
    rw [hs] at hle
    linarith

end GPUCore.Num
