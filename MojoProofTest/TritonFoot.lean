import MojoProof.Kernels.FootAdd
import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.FootEdge
import MojoProof.Kernels.FootLaunch
import MojoProof.Kernels.FootRaw
import MojoProofTest.Triton

/-!
# Tests of the per-edge summaries on Triton's vector add (MojoProof/Kernels/FootEdge.lean)

The vector add with blocks of 128 (tests/triton/vadd_b128.ll, `vadd128`) leaves its entry block
6, and blocks 23 and 26, into blocks that start with `phi`s: block 24's `%15` and block 27's `%18`.
Its paths (`vadd128_safe.paths`) fail `Kernel.pathObls` and, through the store, `Kernel.pathStores`
(MojoProofTest/Triton.lean): no summary has an entry for a `phi`'s register. Read on their edges
(`Kernel.edges`), the same paths pass both: the entries name the `phi`s' operands, and
`Kernel.total` reads the `bitcast`s of `%15` and `%18` to `float`, the `fadd` and the sum's
`bitcast` to `i32`. `Summary.intoWith_edge` at the entry block's edge to block 24 is
`vadd128_into_24`.

Every path passes the edges' test (`Kernel.edgesOk`), and `Kernel.footOf` gives a footprint of
the paths on their edges, the footprint `Kernel.safe_of_edges_ok` reads. Block 23's `br` into
block 24 exits by `Exit.phi (.int 1 1) 24 24`, at which `pathTree` asks `Cond.bool` of the
constant among the block's conditions, which `mojo_kernel` does not record; the tree check
`Kernel.treeOk` adds it (`Kernel.withTrue`). `mojo_foot` takes the edges' route
(MojoProof/Kernels/FootCmd.lean): `vadd128_foot`, `Kernel.Safe` at every launch of its
footprint's launch test, every arguments and memory of its caller's side and every admission,
with its witness `vadd128_foot.wit` (the count 0) and its test at the count 4,
`vadd128_foot_at4`.

The values at the store (MojoProof/Kernels/FootAdd.lean): at every valuation whose `%16` is a
word with no `fmul contract` operands and whose `%18` is a word, block 27 sets `%22`, the word
block 29 stores, to the bits of `deliver` of FloatLib's sum of their floats (`vadd128_sum27`; a
NaN sum becomes the oracle's NaN); from thread 0's valuation at the count 4 (`vadd128_v0`), the
first path walks on its edges (`Kernel.walk_edges`) and at its last block
(`Kernel.lastWith_edges`) `%22` is the bits of `deliver` of the sum of the floats of the words 1
and 5 (`vadd128_sum0`).

`Kernel.Rets` asks a `Ret` from memories `m₀` that have the caller's output block: without that
premise it is false at thread 0, where `m₀` may have a read-only block 3 (`vadd128_mem_ro3`).
Its `Ret` holds at every thread with an element (`k < n`), on the first path, for the bytes
`Elem.map2` of `Model.add` (`vadd128_ret_lt`, by mojo_ret and two rewrites), and at every thread
from `n` on, on the eighth path (`vadd128_ret_ge`, by mojo_ret: block 27's `fadd` of two words 0
has a value by mojo_obl's fallback through `SNode.eval_fbin_bits`). The two give `Kernel.Rets` at
every caller's memory with the three buffers, the inputs as words and the fits (`vadd128_rets`);
at the count 4 the fits follow from the caller's side (`vadd128_fits4`, `Kernel.Foot.Pre.fits`).
At thread 0 of the count 4 every premise of `vadd128_ret_lt` holds (`vadd128_ret0`).
`Kernel.sound_ptrs_add_bufs` makes `vadd128_rets` the vector add's kernel theorem from the
caller's side, the launch test and no NaN (`vadd128_add`; the buffers by
`Kernel.Foot.Pre.buffer`, the start by `Kernel.Foot.Pre.start`, the inputs as words by
`Mem.Holds.int_iff_fp`), at every count up to `2 ^ 31 - 128`: the test's launches are one row of
blocks of 128 with at most that many threads (`vadd128_shape`), one at each such count
(`vadd128_launch`). Every premise is proved at the count 4 (`vadd128_add4`). The paths and the
split at `n` are chosen by hand: one kernel's proof.
-/

namespace MojoProofTest.TritonFoot

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Triton

/-- The paths of `vadd128_safe` read on their edges (`Kernel.edges`). -/
def vadd128_edges : List (List (Nat × List Cond × Summary)) :=
  vadd128_safe.paths.map (Kernel.edges vadd128.fn_0)

/-- The obligations of path `p` that `Kernel.oblOk` refuses for kernel `fn`, at the scalar `%3`
and the buffers `%0`, `%1` and `%2`, for each block with one: its label, those of its summary's
obligations and those of the path's conditions at it. -/
def refused (fn : Func) (p : List (Nat × List Cond × Summary)) :
    List (Nat × List Cond × List Cond) :=
  (List.range p.length).filterMap fun j => (p[j]?).bind fun (l, ds, S) =>
    let ctx := S :: ((p.take j).map (·.2.2)).reverse
    let bad := fun c => !Kernel.oblOk vadd128.prog fn (p.length + 1) [3] [0, 1, 2] ctx S.effs c
    if (S.obls ++ ds).any bad then some (l, S.obls.filter bad, ds.filter bad) else none

-- The entries of the `phi`s on each edge into blocks 24 and 27: `%15`'s 0 from the entry block
-- and its load's register `%25` from block 23 (the load's node), `%18`'s 0 from block 24 and
-- `%28` from block 26; none from a block that is no predecessor.
#guard vadd128_safe.b0.phiRegs vadd128.fn_0 6 24 == some [(15, .int 32 0)]
#guard vadd128_safe.b1.phiRegs vadd128.fn_0 23 24 == some [(15, .node 0)]
#guard vadd128_safe.b2.phiRegs vadd128.fn_0 24 27 == some [(18, .int 32 0)]
#guard vadd128_safe.b3.phiRegs vadd128.fn_0 26 27 == some [(18, .node 0)]
#guard (vadd128_safe.b0.phiRegs vadd128.fn_0 7 24).isNone
#guard (vadd128_safe.b2.phiRegs vadd128.fn_0 24 26).isSome
-- A block whose exit is no `Exit.phi` is its own edge; a path on its edges has the same labels
-- and the same last block.
#guard vadd128_safe.b5.edge vadd128.fn_0 29 30 == some vadd128_safe.b5
#guard (vadd128_edges.zip vadd128_safe.paths).all fun (q, p) =>
  q.map (·.1) == p.map (·.1) && q.getLast? == p.getLast?

-- On their edges, every path passes its accesses, branch conditions, obligations and store; at
-- blocks 24 and 27, `Kernel.oblOk` refuses no obligation.
#guard vadd128_edges.all fun p =>
  (Kernel.pathAccs vadd128.prog vadd128.fn_0 (p.length + 1) [] [] [] p).isSome
#guard vadd128_edges.all fun p => Kernel.pathConds vadd128.prog vadd128.fn_0 (p.length + 1)
  [3] [] p
#guard vadd128_edges.all fun p => Kernel.pathObls vadd128.prog vadd128.fn_0 (p.length + 1)
  [3] [0, 1, 2] [] p
#guard vadd128_edges.all fun p => Kernel.pathStores vadd128.prog vadd128.fn_0 (p.length + 1)
  [3] [] p
#guard vadd128_edges.all fun p => refused vadd128.fn_0 p == []
#guard vadd128_safe.paths.all fun p => (refused vadd128.fn_0 p).map (·.1) == [24, 27]

/-- **A mutant of the vector add**: block 24's `bitcast` of `%15` goes to `double`, not `float`,
so the cast's widths differ (32 and 64 bits). -/
def vadd128_wide : Func :=
  { vadd128.fn_0 with blocks := vadd128.fn_0.blocks.map fun b =>
      if b.label == 24 then
        { b with stmts := b.stmts.map fun st => match st.inst with
          | .cast .bitcast a (.fp .float) => { st with inst := .cast .bitcast a (.fp .double) }
          | _ => st }
      else b }

-- `Kernel.total` refuses the mutant's `bitcast` (`Kernel.floatWith`: the widths differ) and the
-- `fadd` of its result (a `double`, not a `float`): every path's obligations at blocks 24 and 27.
#guard vadd128_edges.all fun p => (refused vadd128_wide p).map (·.1) == [24, 27]
#guard vadd128_edges.all fun p => !Kernel.pathObls vadd128.prog vadd128_wide (p.length + 1)
  [3] [0, 1, 2] [] p

/-- **The entry block's summary on its edge to block 24**: `%15`'s entry 0 before the entry
block's own register entries, and the exit `Exit.cond` of the same condition and targets. -/
def vadd128_b0_24 : Summary :=
  { vadd128_safe.b0 with regs := (15, .int 32 0) :: vadd128_safe.b0.regs,
                         exit := .cond (.node 5) 23 24 }

#guard vadd128_safe.b0.edge vadd128.fn_0 6 24 == some vadd128_b0_24

/-- **The vector add's entry block enters block 24 as its edge's summary says**: for every
valuation `V` of the vector add's kernel at which the entry block's exit goes to block 24, the
valuation at block 24's entry from the entry block's summary (`Valuation.intoWith false`, whose
`%15` is the one `enter` sets) is the one from its summary on the edge (`vadd128_b0_24`, whose
`%15` is the constant 0): `Summary.intoWith_edge`, the edge and its entries by
`decide +kernel`. A test of `Summary.intoWith_edge` at one edge, not a kernel theorem. -/
theorem vadd128_into_24 {V : Valuation} (hfn : V.fn = vadd128.fn_0)
    (hd : vadd128_safe.b0.exit.dest V (vals V vadd128_safe.b0.nodes) = some 24) :
    V.intoWith false 6 vadd128_safe.b0 = V.intoWith false 6 vadd128_b0_24 :=
  Summary.intoWith_edge (by decide +kernel) hfn hd fun E hE p hp => by
    have e : vadd128_safe.b0.phiRegs vadd128.fn_0 6 24 = some [(15, .int 32 0)] := by
      decide +kernel
    rw [e] at hE
    cases hE
    rw [List.mem_singleton] at hp
    subst hp
    exact ⟨_, rfl⟩

-- Every path passes the edges' test (`Kernel.edgesOk`): each entry of a `phi` on an edge the
-- path takes is the operand of a `Cond.ok` among its block's conditions (the edge's obligations,
-- `SState.phiConds`). On their edges `Kernel.footOf` gives a footprint, which it gives of no path
-- itself (MojoProofTest/Triton.lean): the buffers `%0` and `%1` read and `%2` written, 4-aligned
-- in the global space, and the count `%3`, a 32-bit word below 2^31.
#guard vadd128_safe.paths.all (Kernel.edgesOk vadd128.fn_0)
#guard ((Kernel.footOf vadd128.prog vadd128.fn_0 vadd128_edges).map fun F =>
    (F.bufs.map fun e => (e.param, e.reads, e.writes, e.align, e.space),
      F.scalars.map fun c => (c.param, c.width, c.bound))) ==
  some ([(0, true, false, 4, 1), (1, true, false, 4, 1), (2, false, true, 4, 1)],
    [(3, 32, 2 ^ 31)])
-- Its launch test: blocks of 128 threads (`"nvvm.reqntid"`), in one dimension.
#guard ((Kernel.footOf vadd128.prog vadd128.fn_0 vadd128_edges).map fun F =>
    [F.launch (launch2 1 1 128 1), F.launch (launch2 4 1 128 1), F.launch (launch2 1 1 64 1),
      F.launch (launch2 1 1 256 1)]) == some [true, true, false, false]

-- The tree check (`pathTree`) refuses the paths and their edges. Block 23 ends in
-- `br label %24`, into a block that starts with a `phi`, so its exit is
-- `Exit.phi (.int 1 1) 24 24` (`SState.phiExit`), whose obligations are the edge's and no
-- `Cond.bool` of the constant; `pathTreeN` asks `Cond.bool x` among a block's conditions at every
-- `Exit.phi x d e`, as at an `Exit.cond`. With the constant a word at each block
-- (`Kernel.withTrue`) it passes, so `Kernel.treeOk` does; the program's other tests pass.
#guard !pathTree vadd128_safe.paths && !pathTree vadd128_edges
#guard pathTree (vadd128_safe.paths.map Kernel.withTrue) && Kernel.treeOk vadd128_safe.paths
#guard vadd128_safe.paths.all fun p => p.all fun (l, ds, S) => l != 23 ||
  (decide (S.exit = .phi (.int 1 1) 24 24) && !ds.any fun c => decide (c = .bool (.int 1 1)))
#guard noAlloca vadd128_safe.paths &&
  (vadd128_safe.paths.all fun p => p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) &&
  (vadd128.fn_0.check vadd128.prog.module).toBool &&
  Kernel.globalsOk vadd128.prog.module.globals.toList

-- `mojo_foot` reads the paths on their edges: `Kernel.footOf` refuses the paths, and
-- `Kernel.edgesOk` passes them.
set_option mojo_kernel.share true in
mojo_foot vadd128_foot := vadd128.prog vadd128.fn_0

-- The family: `Kernel.Safe` at every launch of the footprint's launch test, every arguments and
-- memory of its caller's side and every admission.
example {L : Launch} {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (hL : vadd128_foot.foot.launch L = true)
    (hP : vadd128_foot.foot.Pre vadd128.fn_0 vadd128.prog.layout args m) :
    Kernel.Safe vadd128.prog vadd128.fn_0 L args m adm fun m => some m.blocks :=
  vadd128_foot hL hP
-- Its footprint is the one of the paths on their edges; the witness launch is one block of 128.
example : Kernel.footOf vadd128.prog vadd128.fn_0 vadd128_edges = some vadd128_foot.foot :=
  vadd128_foot.foot_eq
example : vadd128_foot.foot.launch (launch2 1 1 128 1) = true := vadd128_foot.wit.1

/-- **The memory of `vadd128_args`' blocks with `x` and `y` read-only** (`Witness.mem`): the
words of `vadd128_mem`, with blocks 1, 2, 4 and 5 read-only and the output's block 3 writable.
`Kernel.Foot.pre?` refuses `vadd128_mem`, whose blocks are all writable, at the buffer of `%0`. -/
def vadd128_mem_ro : Mem := Witness.mem vadd128.prog.layout
  [(4, [1, 2, 3, 4]), (4, [5, 6, 7, 8]), (4, [0, 0, 0, 0]), (1, [0]), (1, [0])]
  [true, true, false, true, true]

#guard !vadd128_foot.foot.pre? vadd128.fn_0 vadd128.prog.layout vadd128_args vadd128_mem
#guard preWhy vadd128_foot.foot vadd128.fn_0 vadd128.prog.layout vadd128_args
    (dataView vadd128_mem) == some "the buffer of parameter a0 (Kernel.FootBuf.ok?)"

/-- **The caller's side at the count 4**: `vadd128_foot`'s footprint's `Kernel.Foot.Pre` at the
arguments `vadd128_args` and the memory `vadd128_mem_ro`, by `Kernel.Foot.pre?_sound`
(`Kernel.Foot.pre?_of_data`, then `decide +kernel`), as `mojo_foot` proves its witness, whose
count is 0. -/
theorem vadd128_pre4 :
    vadd128_foot.foot.Pre vadd128.fn_0 vadd128.prog.layout vadd128_args vadd128_mem_ro :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _)
    ((Kernel.Foot.pre?_of_data _ _ _ _ (Witness.mem_data _ _) (Witness.mem_pos _ _)
      (Witness.mem_zero _ _)).trans (by decide +kernel))

/-- **The family at the count 4**: `vadd128_foot` at one block of 128 threads, the arguments
`vadd128_args` (the count 4, so threads 0 to 3 load and store) and the memory `vadd128_mem_ro`,
at every admission: the launch test by `decide +kernel` and the caller's side `vadd128_pre4`. A
test of `vadd128_foot` at one launch, arguments and memory, not a kernel theorem. -/
theorem vadd128_foot_at4 {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} :
    Kernel.Safe vadd128.prog vadd128.fn_0 (launch2 1 1 128 1) vadd128_args vadd128_mem_ro adm
      fun m => some m.blocks :=
  vadd128_foot (by decide +kernel) vadd128_pre4

/-- **`Kernel.sound_ptrs`' premises on the parameters at the count 4**: no parameter of the vector
add has `byval`, and at the arguments `vadd128_args` the attributes of each parameter give its
argument back on every memory that keeps the blocks of `vadd128_mem_ro` (`withAttrs`,
`Mem.KeepsBlocks`), from `vadd128_pre4`'s field `attrs`. No parameter has `nonnull` or `align`,
which read the memory (`Mem.addr`); `ptr_attrs_kept` (MojoProofTest/FootWit.lean) is a kernel
with them. -/
theorem vadd128_attrs : (∀ p ∈ vadd128.fn_0.params, p.byval? = none) ∧
    ∀ p v, (p, v) ∈ vadd128.fn_0.params.zip vadd128_args → ∀ m', vadd128_mem_ro.KeepsBlocks m' →
      withAttrs vadd128.prog.layout m' p.ty p.attrs v = .ok v :=
  have hb : ∀ p ∈ vadd128.fn_0.params, p.byval? = none := by decide +kernel
  ⟨hb, fun p v hpv =>
    vadd128_pre4.attrs p v hpv (Kernel.byval_none (hb p (List.of_mem_zip hpv).1))⟩

-- `Kernel.safe_of_foot_ok` with `Kernel.progOk`'s body at d39d27be (the tree check `pathTree` of
-- the paths themselves), from its form at `Kernel.treeOk` and `Kernel.treeOk_of_tree`.
example {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))}
    (hF : Kernel.footOf prog fn paths = some F)
    (hc : coversEntryWith false prog fn paths = true)
    (hp : (pathTree paths && noAlloca paths &&
      (paths.all fun p => p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) &&
      (fn.check prog.module).toBool && Kernel.globalsOk prog.module.globals.toList) = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hfn : prog.entry fn.name = some fn := by rfl)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) := by
  simp only [Bool.and_eq_true] at hp
  obtain ⟨⟨⟨⟨ht, hn⟩, hr⟩, hf⟩, hg⟩ := hp
  refine Kernel.safe_of_foot_ok hF hc ?_ hL hP hfn hsh
  simp only [Kernel.progOk, Bool.and_eq_true]
  exact ⟨⟨⟨⟨Kernel.treeOk_of_tree ht, hn⟩, hr⟩, hf⟩, hg⟩

/-- **Thread 0's valuation at the count 4**: the vector add's kernel at thread 0 of one block of
128 threads (`launch2 1 1 128 1`), no global, the address choices `id` and the oracle 0, the
memory `vadd128_mem_ro`, the first step, the registers `%0` to `%3` the arguments
`vadd128_args` and no `fmul contract` operands. -/
def vadd128_v0 : Valuation :=
  ⟨⟨vadd128.prog, fun _ => none, (launch2 1 1 128 1).env 0, ⟨0, 0⟩, id, fun _ => 0⟩,
    vadd128.fn_0, 0, vadd128_mem_ro, fun r => vadd128_args[r]?, fun _ => none⟩

/-- The first path of `vadd128_safe` after its entry block 6: blocks 23, 24, 26, 27, 29 and 30. -/
def vadd128_q0 : List (Nat × List Cond × Summary) := (vadd128_safe.paths[0]!).tail

/-- The entry block's conditions on the first path of `vadd128_safe`. -/
def vadd128_ds0 : List Cond := (vadd128_safe.paths[0]!).head!.2.1

example : vadd128_safe.paths[0]? = some ((6, vadd128_ds0, vadd128_safe.b0) :: vadd128_q0) := by
  decide +kernel

section

open FloatLib.Floats.Formats.BinaryInterchange

/-- **Block 27 sets the stored word to the bits of `deliver` of a float sum (a NaN sum becomes the
oracle's NaN)**: for every valuation `V` of the vector add's kernel whose `%16` is a word `u` that
carries no `fmul contract` operands and whose `%18` is a word `u'`, the valuation after block 27
(`Valuation.intoWith false`) has in `%22`, the word block 29 stores through `%20`, the bits of
FloatLib's sum of the floats `Model.ofBits u` and `Model.ofBits u'` through `deliver` at the oracle
number of block 27's `fadd` (step 2 after `V`'s): the `bitcast` of `%18`
(`SNode.eval_bitcast_ofBits`), the `fadd` (`SNode.eval_fadd_ofBits`) and the sum's `bitcast`
(`SNode.eval_bitcast_toBits`), the summary's nodes and registers by `decide +kernel` and `rfl`. A
test at one block, not a kernel theorem. -/
theorem vadd128_sum27 {V : Valuation} (hfn : V.fn = vadd128.fn_0) {u u' : BitVec 32}
    (h16 : V.regs 16 = some (.bits 32 u)) (h18 : V.regs 18 = some (.bits 32 u'))
    (hp : V.prods 16 = none) :
    (V.intoWith false 27 vadd128_safe.b4).regs 22 = some (.bits 32 (deliver
      (Model.add (Model.ofBits (fmt := .binary32) u) (Model.ofBits u'))
        (V.ctx.oracle (Nat.pair (V.k + 2) 0) / 3) :
        Model .binary32).toBits) :=
  Valuation.intoWith_regs_cond (S := vadd128_safe.b4) (x := .reg 12) (d := 29) (e := 30)
   (by decide +kernel) (Valuation.after_regs_some (S := vadd128_safe.b4) (x := .node 3)
   (by decide +kernel)
   (SVal.eval_node (vals_getElem?_eval (j := 3) (by rfl)
    (SNode.eval_bitcast_toBits (ft := .float) (lbl := 27) (pc := 4)
      (by rw [Valuation.stmt, hfn]; rfl)
      (SVal.eval_node_take (by decide) (vals_getElem?_eval (j := 2) (by rfl)
        (SNode.eval_fadd_ofBits (ft := .float) (by rfl) (SVal.eval_reg h16)
          (SVal.eval_node_take (by decide) (vals_getElem?_eval (j := 0) (by rfl)
            (SNode.eval_bitcast_ofBits (ft := .float) (lbl := 27) (pc := 1)
              (by rw [Valuation.stmt, hfn]; rfl) (SVal.eval_reg h18)))) hp rfl)))))))

unseal Array.anyM.loop in
/-- **Thread 0 stores the bits of `deliver` of the sum of its loaded words' floats, on its path's
edges**: from `vadd128_v0`, the first path of `vadd128_safe` on its edges (`Kernel.edges`) is a walk
(`Kernel.walk_edges`), and at its last block (`Kernel.lastWith_edges`, the same as the path's)
`%22`, the word block 29 stores, is the bits of FloatLib's sum of the floats of the words 1 and 5,
the elements of `x` and `y` thread 0 loads, through `deliver` at the oracle 0 (`vadd128_sum27`); the
walk, the edges' test and the registers at block 27 by `decide +kernel`. A test at one thread, not a
kernel theorem. -/
theorem vadd128_sum0 :
    WalkWith false vadd128_v0
        (Kernel.edges vadd128.fn_0 ((6, vadd128_ds0, vadd128_safe.b0) :: vadd128_q0)) ∧
      (vadd128_v0.lastWith false 6 (Kernel.edgeAt vadd128.fn_0 6 vadd128_safe.b0 vadd128_q0)
        (Kernel.edges vadd128.fn_0 vadd128_q0)).1.regs 22 =
        some (.bits 32 (deliver (Model.add (Model.ofBits (fmt := .binary32) 1)
          (Model.ofBits 5)) 0 :
          Model .binary32).toBits) := by
  have hw : WalkWith false vadd128_v0 ((6, vadd128_ds0, vadd128_safe.b0) :: vadd128_q0) := by
    decide +kernel
  have he : Kernel.edgesOk vadd128.fn_0 ((6, vadd128_ds0, vadd128_safe.b0) :: vadd128_q0) =
      true := by
    decide +kernel
  refine ⟨Kernel.walk_edges rfl he hw, ?_⟩
  obtain ⟨hctx, hfn, -⟩ :=
    Valuation.lastWith_k false vadd128_v0 6 vadd128_safe.b0 (vadd128_q0.take 4)
  have h2 : (vadd128_v0.lastWith false 6 vadd128_safe.b0 (vadd128_q0.take 4)).2 =
      (27, vadd128_safe.b4) := by
    decide +kernel
  have hd : vadd128_q0.drop 4 = [(29, (vadd128_q0[4]!).2.1, vadd128_safe.b5),
      (30, (vadd128_q0[5]!).2.1, (vadd128_q0[5]!).2.2)] := by
    decide +kernel
  have h16 : (vadd128_v0.lastWith false 6 vadd128_safe.b0 (vadd128_q0.take 4)).1.regs 16 =
      some (.bits 32 1) := by
    decide +kernel
  have h18 : (vadd128_v0.lastWith false 6 vadd128_safe.b0 (vadd128_q0.take 4)).1.regs 18 =
      some (.bits 32 5) := by
    decide +kernel
  have hp : (vadd128_v0.lastWith false 6 vadd128_safe.b0 (vadd128_q0.take 4)).1.prods 16 =
      none := by
    decide +kernel
  have e2 : (vadd128_v0.lastWith false 6 vadd128_safe.b0 vadd128_q0).1 =
      (((vadd128_v0.lastWith false 6 vadd128_safe.b0 (vadd128_q0.take 4)).1.intoWith false 27
        vadd128_safe.b4).intoWith false 29 vadd128_safe.b5) := by
    conv_lhs => rw [← List.take_append_drop 4 vadd128_q0]
    rw [Valuation.lastWith_append, h2, hd]
    rfl
  have h := vadd128_sum27 hfn h16 h18 hp
  rw [hctx] at h
  refine (congrArg (fun V => V.regs 22) ((congrArg Prod.fst
    (Kernel.lastWith_edges (fn := vadd128.fn_0) rfl he hw).1).trans e2)).trans ?_
  exact Valuation.intoWith_regs_br (d := 30) (by decide +kernel)
    (Valuation.after_regs_none (by decide +kernel) h)

end

-- Block 29 stores `%22` through `%20` (block 27's `getelementptr`), and `Kernel.sound_ptrs_foot`'s
-- codec premise holds at the vector add's layout (`Layout.Codec.ptrArg`).
#guard vadd128_safe.b5.effs == [.store 29 0 (.reg 22) (.reg 20)]
example : vadd128.prog.layout.Codec (.struct [.ptr 0, .struct []])
    fun p => .agg [.ptr p, .agg []] :=
  Layout.Codec.ptrArg _ 0 (by decide +kernel) (by decide +kernel) rfl rfl rfl

/-- **`vadd128_mem_ro` with the output's block 3 read-only**: every other block is
`vadd128_mem_ro`'s, and the trace is empty. -/
def vadd128_mem_ro3 : Mem :=
  { vadd128_mem_ro with blocks := fun q =>
      if q = 3 then (vadd128_mem_ro.blocks 3).map fun b => { b with readOnly := true }
      else vadd128_mem_ro.blocks q }

/-- Thread 0's frame at its entry block 6: the vector add's kernel, the registers `%0` to `%5`
the arguments `vadd128_args`, no `fmul contract` operands. -/
def vadd128_f0 : Frame :=
  ⟨vadd128.fn_0, 6, 0, fun r => vadd128_args[r]?, fun _ => none, [], none, [], [], []⟩

-- From thread 0's valuation at the count 4 the first path returns (`Ret.check`); on
-- `vadd128_mem_ro3` none does, as the first path's store into the read-only block 3 faults.
#guard vadd128_safe.paths.map (Ret.check false vadd128_v0) ==
  [true, false, false, false, false, false, false, false]
#guard vadd128_safe.paths.all fun p =>
  !Ret.check false (Valuation.entry vadd128_v0.ctx 0 vadd128_mem_ro3 vadd128_f0) p

/-- **Without the caller's output block, the per-thread premise is false**: `Kernel.Rets`
without its premise that `m₀` has the caller's block `o`, at the vector add on one block of 128
threads, the arguments `vadd128_args`, the memory `vadd128_mem_ro`, the output block 3, cells of
4 bytes, the oracle 0, every cells and bytes, and the paths `vadd128_safe.paths`, does not hold:
at thread 0, `m₀` and `m'` the memory `vadd128_mem_ro3`, of `Elem` from itself after no thread
(`Elem.zero`), whose block 3 is read-only, and the frame `vadd128_f0`, no path is a `Ret`
(`Ret.check` of each is false, by `decide +kernel`). A test of that premise at one thread. -/
example {cell : Nat → Nat} {bs : Nat → Option (List MemByte)} :
    ¬ ∀ k, k < volume (launch2 1 1 128 1).grid * volume (launch2 1 1 128 1).block →
      ∀ c : Ctx, c.prog = vadd128.prog → c.env = (launch2 1 1 128 1).env k →
      c.who = ⟨k, k / volume (launch2 1 1 128 1).block⟩ → c.oracle = (fun _ _ => 0) k →
      ∀ (m₀ m' : Mem) (f : Frame), f.fn = vadd128.fn_0 →
      (∀ j v, vadd128_args[j]? = some v → f.regs j = some v) →
      (∀ q, q ≠ 3 → ∀ x, vadd128_mem_ro.blocks q = some x → m'.blocks q = some x) →
      Elem m₀ 3 4 cell bs k m' →
      ∃ ps ∈ vadd128_safe.paths,
        Ret (Valuation.entry c 0 m' f) (Elem m₀ 3 4 cell bs (k + 1)) ps := by
  intro H
  have hc : ∀ ps ∈ vadd128_safe.paths,
      Ret.check false (Valuation.entry vadd128_v0.ctx 0 vadd128_mem_ro3 vadd128_f0) ps = false := by
    decide +kernel
  obtain ⟨ps, hps, hR⟩ := H 0 (by decide) vadd128_v0.ctx rfl rfl rfl rfl vadd128_mem_ro3
    vadd128_mem_ro3 vadd128_f0 rfl (fun _ _ h => h)
    (fun q hq x hx => by simpa [vadd128_mem_ro3, hq] using hx) (Elem.zero (by decide +kernel))
  match ps, hR, hc ps hps with
  | [], hR, _ => exact (hR : False).elim
  | (l, ds, S) :: ps, ⟨hW, hx, me, hr, _⟩, h =>
    rw [Ret.check, decide_eq_true hW, decide_eq_true hx, hr] at h
    cases h

/-! The vector add's threads with an element, by mojo_ret on its first path. -/

-- Block 27's `fadd` is its third instruction, after the 16 steps of blocks 6, 23, 24 and 26 on
-- the first path: its oracle number is `Nat.pair 18 0`.
#guard (vadd128_safe.paths[0]!).map (·.1) == [6, 23, 24, 26, 27, 29, 30]
#guard ((vadd128_safe.paths[0]!).take 4).foldl (fun a p => a + p.2.2.len + 1) 0 == 16
-- Its global space's pointers are 64 bits.
#guard (vadd128.prog.layout.ptr 1).1 == 64

section

open FloatLib.Floats.Formats.BinaryInterchange

-- The vectors of `vadd128_ret_lt`, `vadd128_ret_ge` and `vadd128_rets`.
variable {N : Nat} {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]}

/--
info: mojo_ret: open goal
  vadd128.prog.layout.encode (Ty.int 32)
      (Val.bits FloatTy.float.fmt.bitWidth
        (deliver
            ((x.get (⟨(L.env k).sreg SReg.ctaid Dim.x * 2 ^ 7 + (L.env k).sreg SReg.tid Dim.x, ⋯⟩,
            ())).add
              (y.get (⟨(L.env k).sreg SReg.ctaid Dim.x * 2 ^ 7 + (L.env k).sreg SReg.tid Dim.x, ⋯⟩,
              ())))
            ((((((Valuation.entry c 0 m f).into 6 vadd128_safe.b0).into 23 vadd128_safe.b1).into 24
                          vadd128_safe.b2).into
                      26 vadd128_safe.b3).ctx.oracle
                (Nat.pair
                  ((((((Valuation.entry c 0 m f).into 6 vadd128_safe.b0).into 23
                  vadd128_safe.b1).into 24
                            vadd128_safe.b2).into
                        26 vadd128_safe.b3).k +
                    2)
                  0) /
              3)).toBits) =
    Elem.map2 vadd128.prog.layout FloatTy.float (fun x y => x.add y) (fun k => ω k (Nat.pair 18 0) /
    3) x y xn k
-/
#guard_msgs (whitespace := lax) in
open FloatLib.Floats.Formats.BinaryInterchange in
/-- **Each thread of the vector add with an element returns to `Elem` after one more thread** (by
mojo_ret on the first path, chosen by hand for this kernel: on all eight it stops after 16 s at
`mojo_obl: node 3 has no value`; the store's bytes, which it leaves open under the `Valuation.into`s
of the path's blocks, by `Valuation.into_k` and the thread's index): for every valid launch with one
dimension, blocks of 128 threads and at most `2 ^ 31` threads, distinct blocks `xa`, `xb`, `xo`,
count `xn ≤ N` below `2 ^ 31`, vectors `x`, `y` of binary32 floats, thread `k < xn` of the launch,
context of the program with thread `k`'s registers, identity and oracle `ω k`, memories `m₀`, `m`
and frame of the kernel whose `%0` to `%2` point to `xa`, `xb`, `xo` and whose `%3` is `xn`, on
which `xa`, `xb` are read-only and `xo` a writable buffer of `xn` words, 4-aligned, each with its
address plus `xn * 4` at most `2 ^ 64` (the width of the global space's pointers), and `xa`, `xb`
hold `x`, `y` as the words of their floats, and `m` of `Elem` after `k` threads from `m₀` for the
bytes `Elem.map2` of `Model.add` at block 27's oracle number: some path of `vadd128_safe.paths` is a
`Ret` to `Elem` after `k + 1` threads. A test of mojo_ret (the goal it leaves open is checked by
`#guard_msgs`), not a kernel theorem; its premises hold at thread 0 of the count 4 (`vadd128_ret0`),
and the threads from `xn` on are `vadd128_ret_ge`'s. -/
theorem vadd128_ret_lt {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) (hB : L.block .x = 128)
    (hvol : volume L.grid * volume L.block ≤ 2 ^ 31) {xa xb xo xn : Nat}
    (hne : xa ≠ xb ∧ xa ≠ xo ∧ xb ≠ xo) (hnN : xn ≤ N) (h31 : xn < 2 ^ 31) {k : Nat}
    (hk : k < volume L.grid * volume L.block)
    {c : Ctx} (hcp : c.prog = vadd128.prog) (hce : c.env = L.env k)
    (hcw : c.who = ⟨k, k / volume L.block⟩) {ω : Nat → Nat → Nat} (hco : c.oracle = ω k)
    {m₀ m : Mem} {f : Frame} (hf : f.fn = vadd128.fn_0) (hr0 : f.regs 0 = some (.ptr ⟨xa, 0⟩))
    (hr1 : f.regs 1 = some (.ptr ⟨xb, 0⟩)) (hr2 : f.regs 2 = some (.ptr ⟨xo, 0⟩))
    (hr3 : f.regs 3 = some (.bits 32 (BitVec.ofNat 32 xn)))
    (hA : m.Buffer xa (xn * 4) 4 false) (hB' : m.Buffer xb (xn * 4) 4 false)
    (hO : m.Buffer xo (xn * 4) 4 true)
    (hx : m.Holds vadd128.prog.layout xa (.int 32) (Val.ofFloat .float)
      (rowMajor vadd128.prog.layout (.int 32) 0) x)
    (hy : m.Holds vadd128.prog.layout xb (.int 32) (Val.ofFloat .float)
      (rowMajor vadd128.prog.layout (.int 32) 0) y)
    (hGa : ∃ blk, m.blocks xa = some blk ∧ blk.addr + xn * 4 ≤ 2 ^ (vadd128.prog.layout.ptr 1).1)
    (hGb : ∃ blk, m.blocks xb = some blk ∧ blk.addr + xn * 4 ≤ 2 ^ (vadd128.prog.layout.ptr 1).1)
    (hGo : ∃ blk, m.blocks xo = some blk ∧ blk.addr + xn * 4 ≤ 2 ^ (vadd128.prog.layout.ptr 1).1)
    (hkn : k < xn)
    (hE : Elem m₀ xo 4 (fun i => 4 * i)
      (Elem.map2 vadd128.prog.layout .float Model.add (fun k => ω k (Nat.pair 18 0) / 3) x y xn)
      k m) :
    ∃ ps ∈ vadd128_safe.paths, Ret (Valuation.entry c 0 m f)
      (Elem m₀ xo 4 (fun i => 4 * i)
        (Elem.map2 vadd128.prog.layout .float Model.add (fun k => ω k (Nat.pair 18 0) / 3) x y
          xn) (k + 1)) ps := by
  obtain ⟨hidx, htid⟩ := vadd128_thread hL hg hb hB hk
  have hi : (L.env k).sreg .ctaid .x * 2 ^ 7 + (L.env k).sreg .tid .x = k := by omega
  have h : ∃ ps ∈ [vadd128_safe.paths[0]!], Ret (Valuation.entry c 0 m f)
      (Elem m₀ xo 4 (fun i => 4 * i)
        (Elem.map2 vadd128.prog.layout .float Model.add (fun k => ω k (Nat.pair 18 0) / 3) x y
          xn) (k + 1)) ps := by
    mojo_ret
    simp only [Valuation.into_k, Valuation.entry, hco, hi]
    unfold Elem.map2
    rw [dite_eq_left ⟨hkn, by omega⟩]
    rfl
  obtain ⟨ps, hps, h⟩ := h
  exact ⟨ps, List.mem_singleton.1 hps ▸ List.mem_of_getElem? (i := 0) (by decide +kernel), h⟩

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **Each thread of the vector add from the count on returns to `Elem` after one more thread**
(by mojo_ret on the eighth path, chosen by hand for this kernel, blocks 6, 24, 27 and 30, which
loads and stores nothing: each `getelementptr` has a value by mojo_obl's `gep_buffer_ok`, block 27's
`fadd` of the `phi`s' words 0 by its fallback through `SNode.eval_fbin_bits`): for every launch as
in `vadd128_ret_lt`, blocks `xa`, `xb`, `xo`, count `xn` below `2 ^ 31`, vectors, thread `k ≥ xn` of
the launch, context of the program at the thread's environment (no premise on its thread or oracle),
memories `m₀`, `m` and frame as in `vadd128_ret_lt`, and the three buffers, with no premise on their
contents or their fits: some path of `vadd128_safe.paths` is a `Ret` to `Elem` after `k + 1` threads
(the thread's bytes are `none`, `Elem.map2_none`). A test of mojo_ret, not a kernel theorem. -/
theorem vadd128_ret_ge {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) (hB : L.block .x = 128)
    (hvol : volume L.grid * volume L.block ≤ 2 ^ 31) {xa xb xo xn : Nat} (h31 : xn < 2 ^ 31)
    {k : Nat} (hk : k < volume L.grid * volume L.block) {c : Ctx} (hcp : c.prog = vadd128.prog)
    (hce : c.env = L.env k) {ω : Nat → Nat → Nat} {m₀ m : Mem} {f : Frame}
    (hf : f.fn = vadd128.fn_0)
    (hr0 : f.regs 0 = some (.ptr ⟨xa, 0⟩)) (hr1 : f.regs 1 = some (.ptr ⟨xb, 0⟩))
    (hr2 : f.regs 2 = some (.ptr ⟨xo, 0⟩)) (hr3 : f.regs 3 = some (.bits 32 (BitVec.ofNat 32 xn)))
    (hA : m.Buffer xa (xn * 4) 4 false) (hB' : m.Buffer xb (xn * 4) 4 false)
    (hO : m.Buffer xo (xn * 4) 4 true) (hkn : xn ≤ k)
    (hE : Elem m₀ xo 4 (fun i => 4 * i)
      (Elem.map2 vadd128.prog.layout .float Model.add (fun k => ω k (Nat.pair 18 0) / 3) x y xn)
      k m) :
    ∃ ps ∈ vadd128_safe.paths, Ret (Valuation.entry c 0 m f)
      (Elem m₀ xo 4 (fun i => 4 * i)
        (Elem.map2 vadd128.prog.layout .float Model.add (fun k => ω k (Nat.pair 18 0) / 3) x y
          xn) (k + 1)) ps := by
  obtain ⟨hidx, htid⟩ := vadd128_thread hL hg hb hB hk
  have hi : (L.env k).sreg .ctaid .x * 2 ^ 7 + (L.env k).sreg .tid .x = k := by omega
  have h : ∃ ps ∈ [vadd128_safe.paths[7]!], Ret (Valuation.entry c 0 m f)
      (Elem m₀ xo 4 (fun i => 4 * i)
        (Elem.map2 vadd128.prog.layout .float Model.add (fun k => ω k (Nat.pair 18 0) / 3) x y
          xn) (k + 1)) ps := by
    mojo_ret
  obtain ⟨ps, hps, h⟩ := h
  exact ⟨ps, List.mem_singleton.1 hps ▸ List.mem_of_getElem? (i := 7) (by decide +kernel), h⟩

open FloatLib.Floats.Formats.BinaryInterchange in
/-- The floats of the words `b` to `b + 3` in a format `F`: at binary32, `vadd128_mem_ro`'s
block 1 (`b = 1`, `x` of the count 4) and block 2 (`b = 5`, `y`). -/
def vadd128_in4 {F : FloatFormat} (b : Nat) : TorchLean.Tensor (Model F) [4] :=
  TorchLean.Tensor.ofCoordFn fun i => Model.ofBits (BitVec.ofNat _ (i.1.val + b))

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **`vadd128_ret_lt` at thread 0 of the count 4, every premise discharged**: at one block of
128 threads (`launch2 1 1 128 1`), blocks 1, 2, 3, the count 4 (`vadd128_args`), the vectors
`vadd128_in4 1`, `vadd128_in4 5` of the words 1 to 4 and 5 to 8, thread 0's context `vadd128_v0.ctx`
(the oracle 0), the memories `m₀` and `m` both `vadd128_mem_ro` (block 3 writable, `Elem` after no
thread by `Elem.zero`) and the frame `vadd128_f0`: some path of `vadd128_safe.paths` is a `Ret` to
`Elem` after one thread, the memory whose block 3 has at cell 0 the bytes of `deliver` of the sum
of the floats of the words 1 and 5 (`Elem.map2` of `Model.add`). The premises by `rfl`, `decide`
and `decide +kernel`. The `#guard` on `Ret.check` above checks that the first path runs from
this valuation; `Ret.check` takes no postcondition, and this is the `Ret` to `Elem`, with
`vadd128_ret_lt`'s premises met at one context, frame and memory. -/
theorem vadd128_ret0 : ∃ ps ∈ vadd128_safe.paths,
    Ret (Valuation.entry vadd128_v0.ctx 0 vadd128_mem_ro vadd128_f0)
      (Elem vadd128_mem_ro 3 4 (fun i => 4 * i)
        (Elem.map2 vadd128.prog.layout .float Model.add
          (fun k => (fun _ _ => 0 : Nat → Nat → Nat) k (Nat.pair 18 0) / 3) (vadd128_in4 1)
          (vadd128_in4 5) 4) 1) ps :=
  vadd128_ret_lt (L := launch2 1 1 128 1) (xa := 1) (xb := 2) (xo := 3) (xn := 4) (N := 4)
    (x := vadd128_in4 1) (y := vadd128_in4 5) (k := 0) (c := vadd128_v0.ctx) (ω := fun _ _ => 0)
    (m₀ := vadd128_mem_ro) (m := vadd128_mem_ro) (f := vadd128_f0) (launch2_valid (by decide))
    ⟨rfl, rfl⟩ ⟨rfl, rfl⟩ rfl (by decide) (by decide) (Nat.le_refl 4) (by decide) (by decide)
    rfl rfl rfl rfl rfl rfl rfl rfl rfl
    ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel⟩ ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel⟩
    ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel⟩ ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
    ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩ ⟨_, rfl, by decide +kernel⟩
    ⟨_, rfl, by decide +kernel⟩ ⟨_, rfl, by decide +kernel⟩ (by decide)
    (Elem.zero (by decide +kernel))

/-- **`Kernel.sound_ptrs_add_bufs`' premises on the input blocks at the count 4**:
`vadd128_mem_ro`'s blocks 1 and 2 hold `vadd128_in4 1` and `vadd128_in4 5` as floats (`Mem.Holds` at
`.fp .float` through `Val.ofFloat .float`, row-major from offset 0), by `decide +kernel`. -/
example : vadd128_mem_ro.Holds vadd128.prog.layout 1 (.fp .float) (Val.ofFloat .float)
      (rowMajor (s := [4]) vadd128.prog.layout (.fp .float) 0) (vadd128_in4 1) ∧
    vadd128_mem_ro.Holds vadd128.prog.layout 2 (.fp .float) (Val.ofFloat .float)
      (rowMajor (s := [4]) vadd128.prog.layout (.fp .float) 0) (vadd128_in4 5) :=
  ⟨⟨_, rfl, by unfold Block.Holds; decide +kernel⟩, ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩⟩

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The vector add's `Kernel.Rets` at a caller's memory with the buffers, their contents and
their fits**: for every launch as in `vadd128_ret_lt`, distinct blocks `xa`, `xb`, `xo`, count
`N` below `2 ^ 31`, vectors `x`, `y` of `N` floats, values `v₄`, `v₅` of the two scratch
parameters, and memory `m` whose blocks `xa`, `xb` are read-only buffers of `N * 4` bytes holding
`x`, `y` as the words of their floats, whose block `xo` is a writable buffer of `N * 4` bytes, and
whose three blocks have their addresses plus `N * 4` at most `2 ^ 64`, and for every oracle `ω`:
`Kernel.Rets` holds at the kernel's six arguments `ptr xa, ptr xb, ptr xo, i32 N, v₄, v₅`, output
block `xo` and the bytes `Elem.map2` of `Model.add` at block 27's oracle number for `N` elements.
The split is chosen by hand for this kernel: below `N` it is `vadd128_ret_lt`, from `N` on
`vadd128_ret_ge`, at the memory the threads reach: the blocks other than `xo` are `m`'s
(`Mem.Buffer.of_block`, `Mem.Holds.of_block`), and `xo` keeps its buffer and fit (`Elem.buffer`,
`Elem.fits_addr`). -/
theorem vadd128_rets {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) (hB : L.block .x = 128)
    (hvol : volume L.grid * volume L.block ≤ 2 ^ 31) {xa xb xo : Nat} {v₄ v₅ : Val}
    (hne : xa ≠ xb ∧ xa ≠ xo ∧ xb ≠ xo) (h31 : N < 2 ^ 31) {m : Mem}
    (hA : m.Buffer xa (N * 4) 4 false) (hB' : m.Buffer xb (N * 4) 4 false)
    (hO : m.Buffer xo (N * 4) 4 true)
    (hx : m.Holds vadd128.prog.layout xa (.int 32) (Val.ofFloat .float)
      (rowMajor vadd128.prog.layout (.int 32) 0) x)
    (hy : m.Holds vadd128.prog.layout xb (.int 32) (Val.ofFloat .float)
      (rowMajor vadd128.prog.layout (.int 32) 0) y)
    (hGa : ∃ blk, m.blocks xa = some blk ∧ blk.addr + N * 4 ≤ 2 ^ (vadd128.prog.layout.ptr 1).1)
    (hGb : ∃ blk, m.blocks xb = some blk ∧ blk.addr + N * 4 ≤ 2 ^ (vadd128.prog.layout.ptr 1).1)
    (hGo : ∃ blk, m.blocks xo = some blk ∧ blk.addr + N * 4 ≤ 2 ^ (vadd128.prog.layout.ptr 1).1)
    (ω : Nat → Nat → Nat) :
    Kernel.Rets vadd128.prog vadd128.fn_0 L
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m xo 4
      (fun i => 4 * i)
      (Elem.map2 vadd128.prog.layout .float Model.add (fun k => ω k (Nat.pair 18 0) / 3) x y N)
      vadd128_safe.paths ω := by
  intro k hk c hcp hce hcw hco m₀ m' f hf hargs hkeep h0 hE
  have hr0 := hargs 0 _ rfl
  have hr1 := hargs 1 _ rfl
  have hr2 := hargs 2 _ rfl
  have hr3 := hargs 3 _ rfl
  have hkA := hkeep xa hne.2.1
  have hkB := hkeep xb hne.2.2
  have hO' : m'.Buffer xo (N * 4) 4 true := Elem.buffer hE (hO.of_block h0)
  by_cases hkn : k < N
  · obtain ⟨ba, hba, hla⟩ := hGa
    obtain ⟨bb, hbb, hlb⟩ := hGb
    exact vadd128_ret_lt hL hg hb hB hvol hne (Nat.le_refl N) h31 hk hcp hce hcw hco hf hr0 hr1
      hr2 hr3 (hA.of_block hkA) (hB'.of_block hkB) hO' (hx.of_block hkA) (hy.of_block hkB)
      ⟨ba, hkA _ hba, hla⟩ ⟨bb, hkB _ hbb, hlb⟩ (Elem.fits_addr hE h0 hGo) hkn hE
  · exact vadd128_ret_ge hL hg hb hB hvol h31 hk hcp hce hf hr0 hr1 hr2 hr3 (hA.of_block hkA)
      (hB'.of_block hkB) hO' (by omega) hE

end

/-- **The buffers' fits at the count 4 from the caller's side**: every buffer of `vadd128_foot`'s
footprint (all three in space 1, by `decide +kernel`) names a block of `vadd128_mem_ro` whose
address plus the buffer's extent at `vadd128_args` is at most `2 ^` the width of space 1's
pointers, by `Kernel.Foot.Pre.fits` at `vadd128_pre4`: the fits `vadd128_rets` asks, here from
`Kernel.Foot.Pre` at one launch's arguments and memory. -/
theorem vadd128_fits4 : ∀ e ∈ vadd128_foot.foot.bufs, ∃ c,
    Kernel.argBlock vadd128.fn_0 vadd128_args e.param = some c ∧ ∃ blk,
      vadd128_mem_ro.blocks c = some blk ∧
        blk.addr + e.extent.eval vadd128_args ≤ 2 ^ (vadd128.prog.layout.ptr 1).1 := by
  have hs : ∀ e ∈ vadd128_foot.foot.bufs, e.space = 1 := by decide +kernel
  exact fun e he => Kernel.Foot.Pre.fits vadd128_pre4 he (hs e he)

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **`vadd128_rets` at the count 4, every premise discharged**: at one block of 128 threads
(`launch2 1 1 128 1`), the arguments `vadd128_args` (blocks 1, 2, 3, the count 4 and the scratch
pointers of blocks 4 and 5), the vectors `vadd128_in4 1` and
`vadd128_in4 5`, the memory `vadd128_mem_ro` and the oracle 0, `Kernel.Rets` holds: each
thread `k` of the launch, at a memory with `vadd128_mem_ro`'s blocks but block 3 that is `Elem`
after `k` threads, has a path that is a `Ret` to `Elem` after `k + 1`. The premises by `rfl`,
`decide` and `decide +kernel`, as in `vadd128_ret0`. -/
example : Kernel.Rets vadd128.prog vadd128.fn_0 (launch2 1 1 128 1) vadd128_args vadd128_mem_ro
    3 4 (fun i => 4 * i)
    (Elem.map2 vadd128.prog.layout .float Model.add
      (fun k => (fun _ _ => 0 : Nat → Nat → Nat) k (Nat.pair 18 0) / 3) (vadd128_in4 1)
      (vadd128_in4 5) 4) vadd128_safe.paths (fun _ _ => 0) :=
  vadd128_rets (L := launch2 1 1 128 1) (xa := 1) (xb := 2) (xo := 3) (N := 4)
    (v₄ := Witness.ptr 4) (v₅ := Witness.ptr 5) (x := vadd128_in4 1) (y := vadd128_in4 5)
    (m := vadd128_mem_ro) (launch2_valid (by decide)) ⟨rfl, rfl⟩ ⟨rfl, rfl⟩ rfl (by decide)
    (by decide) (by decide) ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel⟩
    ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel⟩ ⟨_, rfl, rfl, rfl, rfl, rfl, by decide +kernel⟩
    ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩ ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
    ⟨_, rfl, by decide +kernel⟩ ⟨_, rfl, by decide +kernel⟩ ⟨_, rfl, by decide +kernel⟩
    (fun _ _ => 0)

/-- **The vector add passes its check against its module** (`Func.check`): its `Except.toBool` by
`decide +kernel`, the check returning `.ok ()` or an error. -/
theorem vadd128_check : vadd128.fn_0.check vadd128.prog.module = .ok () := by
  have h : (vadd128.fn_0.check vadd128.prog.module).toBool = true := by decide +kernel
  revert h
  cases vadd128.fn_0.check vadd128.prog.module with
  | ok u => intro _; rfl
  | error _ => intro h; cases h

/-- **Parameter `j` of the vector add is named `%j`**, for each of its six parameters, by
`decide +kernel` over their positions. -/
theorem vadd128_names : ∀ j (p : Param), vadd128.fn_0.params[j]? = some p → p.name = some j := by
  intro j p h
  have hall : (List.range vadd128.fn_0.params.length).all
      (fun j => (vadd128.fn_0.params[j]?.bind Param.name) == some j) = true := by
    decide +kernel
  have := List.all_eq_true.1 hall j (List.mem_range.2 (List.getElem?_eq_some_iff.1 h).1)
  rw [h] at this
  simpa using this

/-- **The launches of the vector add's launch test**: every launch `L` that passes
`vadd128_foot`'s launch test is valid (`Launch.Valid`), has one row of blocks
(`Kernel.Foot.launch_valid`) of 128 threads (its `"nvvm.reqntid"` `128`,
`Func.checkLaunch_reqntid`) and at most `2 ^ 31 - 128` threads: the test asks
`grid.x * 128 < 2 ^ 31` (`Kernel.Foot.launch_stride` at the stride 128), and `2 ^ 31 - 128` is
the largest multiple of 128 below `2 ^ 31`. -/
theorem vadd128_shape {L : Launch} (hF : vadd128_foot.foot.launch L = true) :
    L.Valid ∧ (L.grid .y = 1 ∧ L.grid .z = 1) ∧ (L.block .y = 1 ∧ L.block .z = 1) ∧
      L.block .x = 128 ∧ volume L.grid * volume L.block ≤ 2 ^ 31 - 128 := by
  obtain ⟨hL, hg, hb⟩ := Kernel.Foot.launch_valid vadd128_foot.foot_eq hF
  have hs := (Kernel.Foot.launch_stride vadd128_foot.foot_eq hF
    (by decide +kernel : Kernel.fnStride vadd128.fn_0 = some 128)).2
  have hc := Kernel.footOf_launch vadd128_foot.foot_eq hF
  simp only [Kernel.launchOf, Bool.and_eq_true] at hc
  have hk : vadd128.fn_0.checkLaunch vadd128.prog.module L.block
      vadd128.fn_0.params.length = .ok () := by
    revert hc
    cases vadd128.fn_0.checkLaunch vadd128.prog.module L.block vadd128.fn_0.params.length with
    | ok u => intro _; rfl
    | error _ => intro h; cases h.2
  have hB := (Func.checkLaunch_reqntid (v := "128") (x := 128) (y := 1) (z := 1) rfl rfl rfl
    (by decide +kernel) hk).1
  refine ⟨hL, hg, hb, hB, ?_⟩
  simp only [volume, hg.1, hg.2, hb.1, hb.2, hB, Nat.mul_one]
  omega

-- No launch of `vadd128_foot`'s launch test has `N` threads at a count `N` above `2 ^ 31 - 128`:
-- `vadd128_add`'s premises have no instance there.
example {N : Nat} (hN : 2 ^ 31 - 128 < N) :
    ¬ ∃ L, vadd128_foot.foot.launch L = true ∧ N ≤ volume L.grid * volume L.block :=
  fun ⟨_, hF, hle⟩ => by have := (vadd128_shape hF).2.2.2.2; omega

/-- **A launch of the vector add at every count up to `2 ^ 31 - 128`**: for every `N` at most
`2 ^ 31 - 128`, the launch of one row of `max 1 ⌈N / 128⌉` blocks of 128 threads
(`launch2 (max 1 ((N + 127) / 128)) 1 128 1`, one block at the count 0) passes `vadd128_foot`'s
launch test (`Kernel.footOf_launch_eq`: the test is the kernel's launch check) and has at least
`N` threads, the launch premises of `vadd128_add` at that count. -/
theorem vadd128_launch {N : Nat} (hN : N ≤ 2 ^ 31 - 128) :
    vadd128_foot.foot.launch (launch2 (max 1 ((N + 127) / 128)) 1 128 1) = true ∧
      N ≤ volume (launch2 (max 1 ((N + 127) / 128)) 1 128 1).grid *
        volume (launch2 (max 1 ((N + 127) / 128)) 1 128 1).block := by
  rw [Kernel.footOf_launch_eq vadd128_foot.foot_eq (by decide +kernel)]
  have hc : (vadd128.fn_0.checkLaunch vadd128.prog.module
      (launch2 (max 1 ((N + 127) / 128)) 1 128 1).block vadd128.fn_0.params.length).toBool =
        true := by
    show (vadd128.fn_0.checkLaunch vadd128.prog.module (launch2 1 1 128 1).block
      vadd128.fn_0.params.length).toBool = true
    decide +kernel
  have hs : Kernel.fnStride vadd128.fn_0 = some 128 := by decide +kernel
  simp only [Kernel.launchOf, hc, Bool.and_true]
  simp [Kernel.idxTest, Kernel.oneD, hs, Launch.valid, Launch.sideOk, launch2, volume,
    Launch.maxGrid, Launch.maxBlock]
  refine ⟨⟨decide_eq_true ?_, ?_⟩, ?_⟩ <;> (try rw [Nat.max_def]) <;> (try split_ifs) <;> omega

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorem of the vector add**: `Kernel.sound_ptrs_add_bufs` at the Triton kernel
`vadd128` of `ptr addrspace(1)` blocks `xa`, `xb`, `xo`, the count `N` and the last two pointers
`v₄`, `v₅`. For every launch `L` that passes `vadd128_foot`'s launch test with at least `N`
threads, every caller's memory `m` of `vadd128_foot`'s caller's side (`Kernel.Foot.Pre`) whose
blocks `xa` and `xb` hold the floats `x` and `y` row-major (`Mem.Holds` at `.fp`), no NaN in
`x + y` and every oracle `ω`: the kernel is sound at every address choice and `ω`
(`Kernel.Sound`) for the observation of block `xo` as a tensor at the offsets `4 * i`, the
observed tensor TorchLean's sum of the tensors `m` holds in blocks `xa` and `xb`. The launches
are the valid ones of one row of blocks of 128 threads with at most `2 ^ 31 - 128` threads
(`vadd128_shape`), so the counts are those up to `2 ^ 31 - 128`, each with a launch
(`vadd128_launch`). The caller's side gives the three buffers of `N * 4` bytes at 4-byte
alignment (the inputs read-only, the output writable), their fits in space 1
(`Kernel.Foot.Pre.buffer`) and their distinct blocks (the field `apart`). The start by
`Kernel.Foot.Pre.start`, `Kernel.Rets` by `vadd128_rets` with the inputs as words
(`Mem.Holds.int_iff_fp`). One kernel's proof: its paths and their split are chosen by hand. -/
theorem vadd128_add {N : Nat} {x y : TorchLean.Tensor (Model (FloatTy.fmt .float)) [N]}
    {L : Launch} (hF : vadd128_foot.foot.launch L = true)
    (hN : N ≤ volume L.grid * volume L.block) {xa xb xo : Nat} {v₄ v₅ : Val} {m : Mem}
    (hP : vadd128_foot.foot.Pre vadd128.fn_0 vadd128.prog.layout
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m)
    (hx : m.Holds vadd128.prog.layout xa (.fp .float) (Val.ofFloat .float)
      (rowMajor vadd128.prog.layout (.fp .float) 0) x)
    (hy : m.Holds vadd128.prog.layout xb (.fp .float) (Val.ofFloat .float)
      (rowMajor vadd128.prog.layout (.fp .float) 0) y)
    (hnan : ∀ i, (x i + y i).isNaN = false) (ω : Nat → Nat → Nat) :
    Kernel.Sound vadd128.prog vadd128.fn_0 L
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m
      (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor vadd128.prog.layout xo (.fp .float) (Val.ofFloat .float)
        (fun i : TorchLean.Shape.Coord [N] => 4 * i.1.val))
      (fun t => ∃ u v, m.tensor vadd128.prog.layout xa (.fp .float) (Val.ofFloat .float)
          (rowMajor vadd128.prog.layout (.fp .float) 0) = some u ∧
        m.tensor vadd128.prog.layout xb (.fp .float) (Val.ofFloat .float)
          (rowMajor vadd128.prog.layout (.fp .float) 0) = some v ∧ t = u + v) := by
  obtain ⟨hL, hg, hb, hB, hvol⟩ := vadd128_shape hF
  have h31 : N < 2 ^ 31 := by omega
  have hext : (Kernel.Extent.mul (.word 3) (.const 4)).eval
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] = N * 4 := by
    simp only [Kernel.Extent.eval, Kernel.wordArg, List.getElem?_cons_succ,
      List.getElem?_cons_zero, BitVec.toNat_ofNat]
    omega
  have hbuf : ∀ (i : Nat) (r w : Bool) (c : Nat),
      (⟨i, .mul (.word 3) (.const 4), 4, r, w, 1, false, none⟩ : Kernel.FootBuf) ∈
        vadd128_foot.foot.bufs →
      Kernel.argBlock vadd128.fn_0
          [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] i =
        some c →
      m.Buffer c (N * 4) 4 w ∧
        ∃ blk, m.blocks c = some blk ∧ blk.addr + N * 4 ≤ 2 ^ (vadd128.prog.layout.ptr 1).1 := by
    intro i r w c he hc
    have h := Kernel.Foot.Pre.buffer hP he hc
    simp only [hext] at h
    exact ⟨h.1, h.2 trivial⟩
  obtain ⟨hA, hGa⟩ := hbuf 0 true false xa (by decide +kernel) rfl
  obtain ⟨hB', hGb⟩ := hbuf 1 true false xb (by decide +kernel) rfl
  obtain ⟨hO, hGo⟩ := hbuf 2 false true xo (by decide +kernel) rfl
  have hap := hP.apart
  rw [show vadd128_foot.foot.bufs =
    [⟨0, .mul (.word 3) (.const 4), 4, true, false, 1, false, none⟩,
      ⟨1, .mul (.word 3) (.const 4), 4, true, false, 1, false, none⟩,
      ⟨2, .mul (.word 3) (.const 4), 4, false, true, 1, false, none⟩] by decide +kernel] at hap
  have hne : xa ≠ xb ∧ xa ≠ xo ∧ xb ≠ xo := by
    simp only [List.map_cons, List.map_nil,
      show Kernel.argBlock vadd128.fn_0
        [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] 0 =
          some xa from rfl,
      show Kernel.argBlock vadd128.fn_0
        [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] 1 =
          some xb from rfl,
      show Kernel.argBlock vadd128.fn_0
        [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] 2 =
          some xo from rfl] at hap
    simp [List.nodup_cons] at hap
    omega
  have hsz : vadd128.prog.layout.size (.int (FloatTy.fmt .float).bitWidth) =
      vadd128.prog.layout.size (.fp .float) := by decide +kernel
  have H := vadd128_rets (v₄ := v₄) (v₅ := v₅) hL hg hb hB (by omega) hne h31 hA hB' hO
    ((Mem.Holds.int_iff_fp hsz).2 hx) ((Mem.Holds.int_iff_fp hsz).2 hy) hGa hGb hGo ω
  obtain ⟨blk, hblk, -, -, -, -, hs, -⟩ := hO
  exact Kernel.sound_ptrs_add_bufs (T := .struct [.ptr 0, .struct []]) (z := .agg [])
    vadd128_safe.covers vadd128_names vadd128_attrs.1
    (Layout.Codec.ptrArg _ 0 (by decide +kernel) (by decide +kernel) rfl rfl rfl) hP
    (o := xo) ⟨vadd128_foot.foot.bufs[2]'(by decide +kernel), List.getElem_mem _, rfl⟩
    (fun ch => Kernel.Foot.Pre.start vadd128_foot.foot_eq hF hP vadd128_check
      (fun g hg => by rw [show vadd128.prog.module.globals.toList = [] from rfl] at hg; cases hg)
      ch ω)
    (ft := .float) (cell := fun i => 4 * i) (apart_mul 4) hx hy
    ⟨blk, hblk, fun i hi => by
      have : vadd128.prog.layout.stored (.fp .float) = 4 := rfl
      simp only [this]; omega⟩ hN hnan H

-- `vadd128_add` at 4f6ba677, with the launch's shape and size, distinct blocks, `N < 2 ^ 31`, the
-- three buffers and their fits as premises: the theorem's statement with those premises unused.
set_option linter.unusedVariables false in
open FloatLib.Floats.Formats.BinaryInterchange in
example {N : Nat} {x y : TorchLean.Tensor (Model (FloatTy.fmt .float)) [N]}
    {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) (hB : L.block .x = 128)
    (hvol : volume L.grid * volume L.block ≤ 2 ^ 31) (hF : vadd128_foot.foot.launch L = true)
    {xa xb xo : Nat} {v₄ v₅ : Val} (hne : xa ≠ xb ∧ xa ≠ xo ∧ xb ≠ xo) (h31 : N < 2 ^ 31)
    (hN : N ≤ volume L.grid * volume L.block) {m : Mem}
    (hP : vadd128_foot.foot.Pre vadd128.fn_0 vadd128.prog.layout
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m)
    (hA : m.Buffer xa (N * 4) 4 false) (hB' : m.Buffer xb (N * 4) 4 false)
    (hO : m.Buffer xo (N * 4) 4 true)
    (hx : m.Holds vadd128.prog.layout xa (.fp .float) (Val.ofFloat .float)
      (rowMajor vadd128.prog.layout (.fp .float) 0) x)
    (hy : m.Holds vadd128.prog.layout xb (.fp .float) (Val.ofFloat .float)
      (rowMajor vadd128.prog.layout (.fp .float) 0) y)
    (hGa : ∃ blk, m.blocks xa = some blk ∧ blk.addr + N * 4 ≤ 2 ^ (vadd128.prog.layout.ptr 1).1)
    (hGb : ∃ blk, m.blocks xb = some blk ∧ blk.addr + N * 4 ≤ 2 ^ (vadd128.prog.layout.ptr 1).1)
    (hGo : ∃ blk, m.blocks xo = some blk ∧ blk.addr + N * 4 ≤ 2 ^ (vadd128.prog.layout.ptr 1).1)
    (hnan : ∀ i, (x i + y i).isNaN = false) (ω : Nat → Nat → Nat) :
    Kernel.Sound vadd128.prog vadd128.fn_0 L
      [.ptr ⟨xa, 0⟩, .ptr ⟨xb, 0⟩, .ptr ⟨xo, 0⟩, .bits 32 (BitVec.ofNat 32 N), v₄, v₅] m
      (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor vadd128.prog.layout xo (.fp .float) (Val.ofFloat .float)
        (fun i : TorchLean.Shape.Coord [N] => 4 * i.1.val))
      (fun t => ∃ u v, m.tensor vadd128.prog.layout xa (.fp .float) (Val.ofFloat .float)
          (rowMajor vadd128.prog.layout (.fp .float) 0) = some u ∧
        m.tensor vadd128.prog.layout xb (.fp .float) (Val.ofFloat .float)
          (rowMajor vadd128.prog.layout (.fp .float) 0) = some v ∧ t = u + v) :=
  vadd128_add hF hN hP hx hy hnan ω

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorem of the vector add at the count 4, every oracle**: `vadd128_add` at one
block of 128 threads (`launch2 1 1 128 1`), the arguments `vadd128_args`, the memory
`vadd128_mem_ro` and the vectors `vadd128_in4 1` and `vadd128_in4 5` (the floats of the words 1
to 4 and 5 to 8, read as floats in blocks 1 and 2): for every oracle `ω`, the kernel is sound for
the observation of block 3 as a tensor, the observed tensor the sum of the tensors the memory
holds in the blocks `a` and `b` of arguments 0 and 1 (bound in the statement). The caller's
side by `vadd128_pre4`, the rest by `rfl`, `decide` and `decide +kernel`. -/
theorem vadd128_add4 (ω : Nat → Nat → Nat) :
    Kernel.Sound vadd128.prog vadd128.fn_0 (launch2 1 1 128 1) vadd128_args vadd128_mem_ro
      (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor vadd128.prog.layout 3 (.fp .float) (Val.ofFloat .float)
        (fun i : TorchLean.Shape.Coord [4] => 4 * i.1.val))
      (fun t => ∃ a b u v, vadd128_args[0]? = some (.ptr ⟨a, 0⟩) ∧
        vadd128_args[1]? = some (.ptr ⟨b, 0⟩) ∧
        vadd128_mem_ro.tensor vadd128.prog.layout a (.fp .float) (Val.ofFloat .float)
          (rowMajor (s := [4]) vadd128.prog.layout (.fp .float) 0) = some u ∧
        vadd128_mem_ro.tensor vadd128.prog.layout b (.fp .float) (Val.ofFloat .float)
          (rowMajor (s := [4]) vadd128.prog.layout (.fp .float) 0) = some v ∧ t = u + v) := by
  have hnan : ∀ i, (vadd128_in4 (F := FloatTy.fmt .float) 1 i + vadd128_in4 5 i).isNaN = false := by
    intro i
    rcases i with ⟨⟨k, hk⟩, u⟩
    simp only [vadd128_in4, TorchLean.Tensor.get_ofCoordFn]
    interval_cases k <;> decide +kernel
  have hS := vadd128_add (L := launch2 1 1 128 1) (xa := 1) (xb := 2) (xo := 3) (N := 4)
    (v₄ := Witness.ptr 4) (v₅ := Witness.ptr 5) vadd128_foot.wit.1 (by decide) vadd128_pre4
    ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩ ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
    hnan ω
  have hS' := hS.map (f := some) (R' := fun t => ∃ a b u v, vadd128_args[0]? = some (.ptr ⟨a, 0⟩) ∧
        vadd128_args[1]? = some (.ptr ⟨b, 0⟩) ∧
        vadd128_mem_ro.tensor vadd128.prog.layout a (.fp .float) (Val.ofFloat .float)
          (rowMajor (s := [4]) vadd128.prog.layout (.fp .float) 0) = some u ∧
        vadd128_mem_ro.tensor vadd128.prog.layout b (.fp .float) (Val.ofFloat .float)
          (rowMajor (s := [4]) vadd128.prog.layout (.fp .float) 0) = some v ∧ t = u + v)
    fun t ⟨u, v, hu, hv, ht⟩ => ⟨t, rfl, 1, 2, u, v, rfl, rfl, hu, hv, ht⟩
  simp only [Option.bind_fun_some] at hS'
  exact hS'

end MojoProofTest.TritonFoot
