import MojoProof.Kernels.FootIdxEval
import MojoProofTest.FootLoopEval

/-!
# Tests of the guard rule at an `or`

`Sym.Kernel.idxGuard` (MojoProof/Kernels/FootRead.lean) reads a guard `select x, (i1 i), y` with
`i` odd (Mojo's short-circuit encoding of `x || y`, not LLVM's `or`, which is poison
at `y` poison) taken false as `x` and `y` taken false
(`Kernel.orGuards`). At the entry block of the naive matrix product's newer build without
`fmul contract` (`Nightly.naiveOffNew`, the build `off`), which exits to the loop when
`or (row >= M) (col >= N)` (node 36, of `icmp sge` nodes 34 and 35 on the 64-bit `row` and `col`,
nodes 17 and 28, and the `sext`s of `M` and `N`, parameters 3 and 4) is false, `Kernel.idxUb`
under that guard taken false (`gsOf`) bounds `%26 = trunc row * 768` (node 19) by
`(M - 1) * 768` and `%37 = trunc col * 768` (node 30) by `(N - 1) * 768`, of 32 bits, with the
obligations that `M` and `N` are below `2 ^ 31` and the products below `2 ^ 32`; with no guard
both are refused, and so they are when the `select`'s middle operand is the literal `i1 2` (even)
or the node 33 (not a literal).
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.FootLoopEval

namespace MojoProofTest.FootOr

/-- `off`'s entry block (the start of the path into its loop). -/
def entryS : Summary := offCF.1.S

/-- The entry block with node 36, its exit's condition, replaced by `k`. -/
def withN (k : SNode) : Summary := { entryS with nodes := entryS.nodes.set 36 k }

/-- The guard of block `S`'s exit to the loop: node 36 taken false. -/
def gsOf (S : Summary) : List (List Summary × SVal × Bool) := [([S], .node 36, false)]

/-- The bound `Kernel.idxUb` gives node `j` of block `S` under the guards `gs` (fuel 40, depth
64). -/
def ub (gs : List (List Summary × SVal × Bool)) (S : Summary) (j : Nat) : Option Kernel.IdxBnd :=
  Kernel.idxUb Nightly.naiveOffNew.prog Nightly.naiveOffNew.fn_0 40 gs 64 [S] (.node j)

/-- `(q - 1) * 768` at 32 bits with the obligations that `q` is below `2 ^ 31` (and `2 ^ 64`) and
the product below `2 ^ 32`. -/
def rowBnd (q : Nat) : Kernel.IdxBnd :=
  ⟨.mul (.sub (.word q) (.const 1)) (.const 768), 32, false,
    [(.word q, 31), (.word q, 64), (.mul (.sub (.word q) (.const 1)) (.const 768), 32)]⟩

/-- The exit's condition is `select (node 34), (i1 1), (node 35)`, of `icmp sge` on nodes 17 and
6 and on nodes 28 and 7. -/
theorem entry_or : entryS.exit = .cond (.node 36) 44 45 ∧
    entryS.nodes[36]? = some (.select (.int 1) (.node 34) (.int 1 1) (.node 35)) ∧
    entryS.nodes[34]? = some (.icmp .sge 64 (.node 17) (.node 6)) ∧
    entryS.nodes[35]? = some (.icmp .sge 64 (.node 28) (.node 7)) := by
  decide +kernel

-- `%26` and `%37` bounded by `(M - 1) * 768` and `(N - 1) * 768` under the guard.
#guard ub (gsOf entryS) entryS 19 == some (rowBnd 3)
#guard ub (gsOf entryS) entryS 30 == some (rowBnd 4)

-- With no guard, both refused.
#guard (ub [] entryS 19).isNone && (ub [] entryS 30).isNone

-- The middle operand `i1 2` (even): both refused.
#guard
  let S := withN (.select (.int 1) (.node 34) (.int 1 2) (.node 35))
  (ub (gsOf S) S 19).isNone && (ub (gsOf S) S 30).isNone

-- The middle operand node 33 (not a literal): both refused.
#guard
  let S := withN (.select (.int 1) (.node 34) (.node 33) (.node 35))
  (ub (gsOf S) S 19).isNone && (ub (gsOf S) S 30).isNone

end MojoProofTest.FootOr
