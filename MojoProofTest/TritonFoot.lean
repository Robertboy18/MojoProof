import MojoProof.Kernels.FootAdd
import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.FootEdge
import MojoProof.Kernels.FootLaunch
import MojoProof.Kernels.FootPart
import MojoProof.Kernels.FootRaw
import MojoProof.Kernels.FootReq
import MojoProof.Kernels.FootSum
import MojoProof.Sym.TraceRun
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
with its witness `vadd128_foot.wit` (the count 0) and its test at the count 128,
`vadd128_foot_at128` (the caller's side by `mojo_pre`).

The values at the store (MojoProof/Kernels/FootAdd.lean): at every valuation whose `%16` is a
word with no `fmul contract` operands and whose `%18` is a word, block 27 sets `%22`, the word
block 29 stores, to the bits of `deliver` of FloatLib's sum of their floats (`vadd128_sum27`; a
NaN sum becomes the oracle's NaN); from thread 0's valuation at the count 4 (`vadd128_v0`), the
first path walks on its edges (`Kernel.walk_edges`) and at its last block
(`Kernel.lastWith_edges`) `%22` is the bits of `deliver` of the sum of the floats of the words 1
and 5 (`vadd128_sum0`).

`Kernel.Rets` asks a `Ret` from memories `m₀` that have the caller's output block: without that
premise it is false at thread 0, where `m₀` may have a read-only block 3 (`vadd128_mem_ro3`). At
every thread, each of the eight paths is a `Ret` to `Elem` for the bytes `Elem.map2` of `Model.add`,
or one the run parts from (by the command `mojo_add_parts`, MojoProof/Kernels/FootSum.lean:
`mojo_part`, split at `n` by the tactic, and the store's bytes by the thread's index and
`Elem.map2`'s first case); by `Kernel.rets_of_bufs` and the tree check they give `Kernel.Rets` at
every caller's memory with the three buffers, the inputs as words and the fits (`vadd128_rets`); at
the count 4 the fits follow from the caller's side (`vadd128_fits4`, `Kernel.Foot.Pre.fits`). A
thread with an element has a path that is a `Ret` (`vadd128_ret_lt`, from the command's facts); at
thread 0 of the count 4 every premise holds (`vadd128_ret0`). mojo_ret on the eighth path proves the
threads from `n` on (`vadd128_ret_ge`: block 27's `fadd` of two words 0 has a value by mojo_obl's
fallback through `SNode.eval_fbin_bits`).
`Kernel.Foot.sound_add` (MojoProof/Kernels/FootSum.lean) at the command's facts is the vector add's
kernel theorem from the caller's side, the launch test and no NaN (`vadd128_add`; the buffers by
`Kernel.Foot.Pre.buffer`, the start by `Kernel.Foot.Pre.start`, the inputs as words by
`Mem.Holds.int_iff_fp`), at every count up to `2 ^ 31 - 128`: the test's launches are one row of
blocks of 128 with at most that many threads (`vadd128_shape`), one at each such count
(`vadd128_launch`), by the launches at a required block (`Kernel.Foot.req_shape`,
`Kernel.Foot.req_launch`, MojoProof/Kernels/FootReq.lean). Every premise is proved at the counts 4
and 128 (`vadd128_add4`, `vadd128_add128`). No path or split is chosen by hand.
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
arguments `vadd128_args` and the memory `vadd128_mem_ro`, by `mojo_pre`, as `mojo_foot` proves its
witness, whose count is 0. -/
theorem vadd128_pre4 :
    vadd128_foot.foot.Pre vadd128.fn_0 vadd128.prog.layout vadd128_args vadd128_mem_ro := by
  mojo_pre

/-- **The family at the count 4**: `vadd128_foot` at one block of 128 threads, the arguments
`vadd128_args` (the count 4, so threads 0 to 3 load and store) and the memory `vadd128_mem_ro`,
at every admission: the launch test by `decide +kernel` and the caller's side `vadd128_pre4`. A
test of `vadd128_foot` at one launch, arguments and memory, not a kernel theorem. -/
theorem vadd128_foot_at4 {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} :
    Kernel.Safe vadd128.prog vadd128.fn_0 (launch2 1 1 128 1) vadd128_args vadd128_mem_ro adm
      fun m => some m.blocks :=
  vadd128_foot (by decide +kernel) vadd128_pre4

-- `mojo_pre` fails where `Kernel.Foot.pre?` refuses: at `vadd128_mem` (the reason above, `preWhy`),
-- with `decide`'s error.
/--
error: Tactic `decide` proved that the proposition
-/
#guard_msgs (substring := true) in
example : vadd128_foot.foot.Pre vadd128.fn_0 vadd128.prog.layout vadd128_args vadd128_mem := by
  mojo_pre

/-- **Arguments of one launch of the vector add at the count 128**: `vadd128_args` with the count
`n = 128`, an element for each thread of one block of 128. -/
def vadd128_args128 : List Val :=
  [Witness.ptr 1, Witness.ptr 2, Witness.ptr 3, Witness.int 32 128, Witness.ptr 4, Witness.ptr 5]

/-- **The memory of `vadd128_args128`' blocks at elements of `b` bytes** (`Witness.mem` at layout
`l`): `x` the 128 elements 0 to 127 and `y` the elements 128 to 255, read-only, the output 128
zero elements, writable, and one zero byte, read-only, for each scratch pointer. -/
def vadd128_mem128 (l : Layout) (b : Nat) : Mem :=
  Witness.mem l [(b, List.range 128), (b, (List.range 128).map (128 + ·)),
    (b, List.replicate 128 0), (1, [0]), (1, [0])] [true, true, false, true, true]

/-- **The premises of `vadd128_foot` at the count 128**: one block of 128 threads in a grid of one
block, the arguments `vadd128_args128` and the memory `vadd128_mem128` at 4 bytes an element (512
bytes a buffer), so the count is above each of the 128 thread numbers (unlike `vadd128_foot.wit`'s
least count 0, at which no thread loads or stores): the launch test by `decide +kernel` and the
caller's side (`Kernel.Foot.Pre`) by `mojo_pre`. The premises only: it says nothing of the run. -/
theorem vadd128_wit128 : vadd128_foot.foot.launch (launch2 1 1 128 1) = true ∧
    vadd128_foot.foot.Pre vadd128.fn_0 vadd128.prog.layout vadd128_args128
      (vadd128_mem128 vadd128.prog.layout 4) :=
  ⟨by decide +kernel, by mojo_pre⟩

/-- **The family at the count 128**: `vadd128_foot` at one block of 128 threads, the arguments
`vadd128_args128` and the memory `vadd128_mem128` at 4 bytes an element, at every admission
(`vadd128_wit128`). A test of `vadd128_foot` at one launch, arguments and memory, not a kernel
theorem. -/
theorem vadd128_foot_at128 {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} :
    Kernel.Safe vadd128.prog vadd128.fn_0 (launch2 1 1 128 1) vadd128_args128
      (vadd128_mem128 vadd128.prog.layout 4) adm fun m => some m.blocks :=
  vadd128_foot vadd128_wit128.1 vadd128_wit128.2

-- `Kernel.sound_ptrs`' premises on the parameters at the count 4 (`vadd128_attrs` at 7c247bb5,
-- which `Kernel.Foot.sound_add` takes inside): no parameter of the vector add has `byval`, and at
-- the arguments `vadd128_args` the attributes of each parameter give its argument back on every
-- memory that keeps the blocks of `vadd128_mem_ro` (`withAttrs`, `Mem.KeepsBlocks`), from
-- `vadd128_pre4`'s field `attrs`. No parameter has `nonnull` or `align`, which read the memory
-- (`Mem.addr`); `ptr_attrs_kept` (MojoProofTest/FootWit.lean) is a kernel with them.
example : (∀ p ∈ vadd128.fn_0.params, p.byval? = none) ∧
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
info: mojo_part: open goal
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
/-- **Each path of the vector add returns to `Elem` after one more thread, or the run parts from
it**, at each thread (by `mojo_part`, which splits at `k < xn` and leaves open the store's bytes
under the `Valuation.into`s of the first path's blocks, checked by `#guard_msgs`; those by
`Valuation.into_k`, the thread's index and `Elem.map2`'s first case): for every valid launch with
one dimension, blocks of 128 threads and at most `2 ^ 31` threads, distinct blocks `xa`, `xb`, `xo`,
count `xn ≤ N` below `2 ^ 31`, vectors `x`, `y` of binary32 floats, thread `k` of the launch,
context of the program with thread `k`'s registers, identity and oracle `ω k`, memories `m₀`, `m`
and frame of the kernel whose `%0` to `%2` point to `xa`, `xb`, `xo` and whose `%3` is `xn`, on
which `xa`, `xb` are read-only and `xo` a writable buffer of `xn` words, 4-aligned, each with its
address plus `xn * 4` at most `2 ^ 64` (the width of the global space's pointers), and `xa`, `xb`
hold `x`, `y` as the words of their floats, and `m` of `Elem` after `k` threads from `m₀` for the
bytes `Elem.map2` of `Model.add` at block 27's oracle number: each path of `vadd128_safe.paths` is a
`Ret` to `Elem` after `k + 1` threads or one the run parts from (`Kernel.Parts`), the premise of
`Kernel.rets_of_bufs` at one thread. -/
mojo_add_parts vadd128_parts := vadd128_safe.paths, vadd128.prog, vadd128.fn_0, .float, 32, 4,
  Nat.pair 18 0, 128, 7, x, y

/-- `vadd128.fn_0` with a store of `y + x` into `%0`'s element `%14` added at the end of block 27:
a store into another buffer than `%2`'s, before the kernel's own store (block 29). -/
def vadd128Unrel : Func :=
  { vadd128.fn_0 with blocks := vadd128.fn_0.blocks.map fun b => if b.label != 27 then b else
    { b with stmts := b.stmts ++
      #[⟨some 98, .fbin .fadd {} (.fp .float) (.loc 19) (.loc 16), []⟩,
        ⟨some 99, .cast .bitcast ⟨.fp .float, .loc 98⟩ (.int 32), []⟩,
        ⟨none, .store false ⟨.int 32, .loc 99⟩ ⟨.ptr 1, .loc 14⟩ none, []⟩] } }

/-- `vadd128.fn_0` with block 23's load reading `%0` itself, not its element `%14`: a load through
a parameter's pointer, which `Kernel.loadedOn` reads as `%0`'s buffer (`Kernel.bufOf`). Its blocks
are mapped as a list, so
that `rfl` gives their count (`Array.map` is a well-founded loop, which `rfl` does not unfold) and
decides `Program.entry` at `vadd128DirectProg`, as `mojo_safe` asks. -/
def vadd128Direct : Func :=
  { vadd128.fn_0 with blocks := (vadd128.fn_0.blocks.toList.map fun b => if b.label != 23 then b
    else { b with stmts := b.stmts.map fun s => match s.inst with
      | .load v t (.mk pt _) a => { s with inst := .load v t (.mk pt (.loc 0)) a }
      | _ => s }).toArray }

-- Of the eight paths, two are runs: the other six branch on `%12` both ways.
#guard (vadd128_safe.paths.map (·.map (·.1))).filter (Kernel.feasible vadd128.fn_0) =
  [[6, 23, 24, 26, 27, 29, 30], [6, 24, 27, 30]]

/-- A loop whose header `%1` defines `%2` by a `phi`, true from the entry `%0` and false from `%3`:
`%1` branches on `%2` to `%3` or the exit `%4`, `%3` on `%2` to `%1` or the exit `%5`. The run
`0, 1, 3, 1, 4` has the fragment `3, 1, 4`, branched on `%2` true, then false. -/
def loopPhi : Func :=
  { vadd128.fn_0 with params := [], blocks := #[⟨0, #[], .br 1⟩,
      ⟨1, #[⟨some 2, .phi (.int 1) [(.int 1, 0), (.int 0, 3)], []⟩], .condBr (.loc 2) 3 4⟩,
      ⟨3, #[], .condBr (.loc 2) 1 5⟩, ⟨4, #[], .ret none⟩, ⟨5, #[], .ret none⟩] }

/-- A loop on a parameter: `%2` branches on `%0` to `%3` or the exit `%4`, and `%3` back to `%2`. -/
def loopParam : Func :=
  { vadd128.fn_0 with params := [⟨.int 1, [], some 0⟩], blocks := #[⟨1, #[], .br 2⟩,
      ⟨2, #[], .condBr (.loc 0) 3 4⟩, ⟨3, #[], .br 2⟩, ⟨4, #[], .ret none⟩] }

-- On fragments and loops: `3, 1, 4` passes (between its two branches `%1`'s `phi` gives `%2` a new
-- value), as does the run; a loop on a parameter decided both ways is refused, labels repeating.
#guard Kernel.feasible loopPhi [3, 1, 4] && Kernel.feasible loopPhi [0, 1, 3, 1, 4]
#guard !Kernel.feasible loopParam [1, 2, 3, 2, 4] && Kernel.feasible loopParam [1, 2, 3, 2, 3]

-- The order check reads the store into `%2` the paths reach, block 29's `x + y`, not block 27's
-- earlier store into `%0` (`y + x`): the right order is not refused.
#guard Kernel.addStored vadd128Unrel (vadd128_safe.paths.map (·.map (·.1))) = some (29, 0, 1)
#guard Kernel.addOrderMsg vadd128Unrel (vadd128_safe.paths.map (·.map (·.1))) "x" "y" = ""

/-- `vadd128.fn_0` with a store of `y + x` through `%2` itself added at the end of block 29, after
the kernel's own store of `x + y` into `%2`'s element `%20`: a second store into the output's
buffer (at thread 0 one address), through the parameter's pointer (`Kernel.bufOf`). -/
def vadd128Dup : Func :=
  { vadd128.fn_0 with blocks := vadd128.fn_0.blocks.map fun b => if b.label != 29 then b else
    { b with stmts := b.stmts ++
      #[⟨some 98, .fbin .fadd {} (.fp .float) (.loc 19) (.loc 16), []⟩,
        ⟨some 99, .cast .bitcast ⟨.fp .float, .loc 98⟩ (.int 32), []⟩,
        ⟨none, .store false ⟨.int 32, .loc 99⟩ ⟨.ptr 1, .loc 2⟩ none, []⟩] } }

-- The store through `%2` itself is read as one into `%2`'s buffer, at `y + x`: with it the paths
-- reach two stores, so the order check names none, at either order, and the note names both.
#guard Kernel.storesOn vadd128Dup [6, 23, 24, 26, 27, 29, 30] =
  [((29, 0), some (0, 1)), ((29, 3), some (1, 0))]
#guard Kernel.addStored vadd128Dup (vadd128_safe.paths.map (·.map (·.1))) = none
#guard ["x", "y"].all fun u => Kernel.addOrderMsg vadd128Dup (vadd128_safe.paths.map (·.map (·.1)))
  u (if u == "x" then "y" else "x") == ""
#guard Kernel.addNote vadd128Dup (vadd128_safe.paths.map (·.map (·.1))) = "mojo_add_parts: 2 \
  stores may write %2's buffer on the paths, at block 29 statement 0, block 29 statement 3: the \
  operand order is not checked"

/-- `vadd128.fn_0` with block 29's store copied after it: two stores of `x + y` into `%2`'s
element `%20`, at two sites of one block. -/
def vadd128Copy : Func :=
  { vadd128.fn_0 with blocks := vadd128.fn_0.blocks.map fun b => if b.label != 29 then b else
    { b with stmts := b.stmts ++ b.stmts.filter fun s => match s.inst with
      | .store .. => true | _ => false } }

/-- `vadd128.fn_0` with block 29's store copied after it through a `getelementptr` of `%4` at
`%20`'s index, its attributes dropped: a store into a buffer of a pointer parameter that the
theorem does not separate from `%2`'s. -/
def vadd128Alias : Func :=
  { vadd128.fn_0 with
    params := vadd128.fn_0.params.map fun p =>
      if p.name == some 4 then { p with attrs := [] } else p
    blocks := vadd128.fn_0.blocks.map fun b => if b.label != 29 then b else
      { b with stmts := b.stmts ++
        #[⟨some 97, .gep {} (.arr 4 (.int 8)) ⟨.ptr 1, .loc 4⟩ [⟨.int 64, .loc 13⟩], []⟩] ++
        b.stmts.filterMap fun s => match s.inst with
        | .store vol v _ al => some { s with inst := .store vol v ⟨.ptr 1, .loc 97⟩ al }
        | _ => none } }

-- Two stores that may write `%2`'s buffer: the copy (two sites of block 29) and the store into
-- `%4`'s buffer. The order check names no store, at either order, and the note names both sites.
#guard [vadd128Copy, vadd128Alias].all fun f =>
  Kernel.addStored f (vadd128_safe.paths.map (·.map (·.1))) == none
#guard [vadd128Copy, vadd128Alias].all fun f => ["x", "y"].all fun u =>
  Kernel.addOrderMsg f (vadd128_safe.paths.map (·.map (·.1))) u (if u == "x" then "y" else "x")
    == ""
#guard Kernel.addNote vadd128Copy (vadd128_safe.paths.map (·.map (·.1))) = "mojo_add_parts: 2 \
  stores may write %2's buffer on the paths, at block 29 statement 0, block 29 statement 1: the \
  operand order is not checked"
#guard Kernel.addNote vadd128Alias (vadd128_safe.paths.map (·.map (·.1))) = "mojo_add_parts: 2 \
  stores may write %2's buffer on the paths, at block 29 statement 0, block 29 statement 2: the \
  operand order is not checked"

/-- `vadd128.fn_0` with block 29's store through `%2` itself, not its element `%20`: the kernel's
store of `x + y`, into `%2`'s buffer through the parameter's pointer. -/
def vadd128Out : Func :=
  { vadd128.fn_0 with blocks := vadd128.fn_0.blocks.map fun b => if b.label != 29 then b else
    { b with stmts := b.stmts.map fun s => match s.inst with
      | .store vol v _ al => { s with inst := .store vol v ⟨.ptr 1, .loc 2⟩ al }
      | _ => s } }

/-- The vector add's program with its kernel replaced by `vadd128Out`, as `vadd128DirectProg`
(below) by `vadd128Direct`: `Program.entry` gives `vadd128Out`, by `rfl`. -/
def vadd128OutProg : Program :=
  { vadd128.prog with module := { vadd128.prog.module with
      funcs := (vadd128.prog.module.funcs.toList.map fun g => if g.name == vadd128Out.name then
        vadd128Out else g).toArray } }

-- `vadd128Out`'s own summaries and paths: block 29's summary stores through `%2` itself, at the
-- one offset 0 for every thread.
set_option mojo_kernel.share true in
mojo_kernel vadd128Out_k := vadd128OutProg vadd128Out
  scalars p3 := a3 pointers p0 := a0, p1 := a1, p2 := a2, p4 := a4, p5 := a5

-- The order check accepts at `vadd128Out`'s own paths: it reads the store through `%2` itself as
-- one into `%2`'s buffer (`Kernel.bufOf`), block 29's `x + y`, and gives no message at `x`, `y`;
-- `y`, `x` is refused before the theorem.
#guard Kernel.addStored vadd128Out (vadd128Out_k.paths.map (·.map (·.1))) = some (29, 0, 1)
#guard Kernel.addOrderMsg vadd128Out (vadd128Out_k.paths.map (·.map (·.1))) "x" "y" = ""
/--
error: mojo_add_parts: the store at block 29 stores x + y (the fadd of the elements loaded from
%0 and %1), not y + x
-/
#guard_msgs (whitespace := lax) in
mojo_add_parts vadd128_out_yx := vadd128Out_k.paths, vadd128OutProg, vadd128Out, .float, 32, 4,
  Nat.pair 18 0, 128, 7, y, x
-- The elementwise proof is refused there: `mojo_part` proves no memory condition of the store of
-- block 29's own summary (`vadd128Out_k.b5`) through `%2` itself, and the command fails, adding
-- nothing (checked below).
/--
error: mojo_part: no proof of
  Cond.Holds
    ((((((Valuation.entry c 0 m f).into 6 vadd128_safe.b0).into 23 vadd128_safe.b1).into 24
      vadd128_safe.b2).into 26 vadd128_safe.b3).into 27 vadd128_safe.b4)
    (vals
      ((((((Valuation.entry c 0 m f).into 6 vadd128_safe.b0).into 23 vadd128_safe.b1).into 24
        vadd128_safe.b2).into 26 vadd128_safe.b3).into 27 vadd128_safe.b4)
      vadd128Out_k.b5.nodes)
    (Cond.mem [SEff.store 29 0 (SVal.reg 22) (SVal.reg 2)])
-/
#guard_msgs (whitespace := lax) in
mojo_add_parts vadd128_out_own := vadd128Out_k.paths, vadd128OutProg, vadd128Out, .float, 32, 4,
  Nat.pair 18 0, 128, 7, x, y
#guard_msgs (drop info) in
/-- **`vadd128_parts`' statement with `vadd128Out` for the kernel**: each path of
`vadd128_safe.paths` (`vadd128.fn_0`'s) is a `Ret` to `Elem` after one more thread or one the run
parts from, at frames whose function is `vadd128Out` (`hf`, which the proof does not read). The
original's paths and summaries, not `vadd128Out`'s: proved here, refused at `vadd128Out`'s own
(above). -/
mojo_add_parts vadd128_out := vadd128_safe.paths, vadd128.prog, vadd128Out, .float, 32, 4,
  Nat.pair 18 0, 128, 7, x, y

/-- `vadd128Out` with a store of `y + x` through `%0` itself added at the end of block 27: a store
into `%0`'s buffer, which the theorem separates from `%2`'s (`hne`). -/
def vadd128OutUnrel : Func :=
  { vadd128Out with blocks := vadd128Out.blocks.map fun b => if b.label != 27 then b else
    { b with stmts := b.stmts ++
      #[⟨some 98, .fbin .fadd {} (.fp .float) (.loc 19) (.loc 16), []⟩,
        ⟨some 99, .cast .bitcast ⟨.fp .float, .loc 98⟩ (.int 32), []⟩,
        ⟨none, .store false ⟨.int 32, .loc 99⟩ ⟨.ptr 1, .loc 0⟩ none, []⟩] } }

-- A store through `%0` itself is skipped: the paths reach block 29's store alone.
#guard Kernel.storesOn vadd128OutUnrel [6, 23, 24, 26, 27, 29, 30] = [((29, 0), some (0, 1))]
#guard Kernel.addStored vadd128OutUnrel (vadd128_safe.paths.map (·.map (·.1))) = some (29, 0, 1)

/-- A kernel with `vadd128.fn_0`'s parameters: block 10 loads through `%0` and `%1` and branches on
`%3 == 1` to block 11 or 12, each to block 13, which stores through `%2` the `bitcast` of the
`fadd` of two `phi`s, the loaded values in order from block 11 and swapped from block 12. -/
def vadd128Swap : Func :=
  { vadd128.fn_0 with blocks := #[
      ⟨10, #[⟨some 50, .load false (.fp .float) ⟨.ptr 1, .loc 0⟩ none, []⟩,
        ⟨some 51, .load false (.fp .float) ⟨.ptr 1, .loc 1⟩ none, []⟩,
        ⟨some 52, .icmp .eq (.int 32) (.loc 3) (.int 1), []⟩], .condBr (.loc 52) 11 12⟩,
      ⟨11, #[], .br 13⟩, ⟨12, #[], .br 13⟩,
      ⟨13, #[⟨some 60, .phi (.fp .float) [(.loc 50, 11), (.loc 51, 12)], []⟩,
        ⟨some 61, .phi (.fp .float) [(.loc 51, 11), (.loc 50, 12)], []⟩,
        ⟨some 62, .fbin .fadd {} (.fp .float) (.loc 60) (.loc 61), []⟩,
        ⟨some 63, .cast .bitcast ⟨.fp .float, .loc 62⟩ (.int 32), []⟩,
        ⟨none, .store false ⟨.int 32, .loc 63⟩ ⟨.ptr 1, .loc 2⟩ none, []⟩], .ret none⟩] }

/-- `vadd128Swap`'s frame at block 10's position 0 with `vadd128_args`' registers at the count `n`:
`%0` to `%2` at blocks 1 to 3, `%3` the word of `n`, the scratch pointers at blocks 4 and 5. -/
def swapFrame (n : Nat) : Frame :=
  ⟨vadd128Swap, 10, 0, fun r => [Witness.ptr 1, Witness.ptr 2, Witness.ptr 3, Witness.int 32 n,
    Witness.ptr 4, Witness.ptr 5][r]?, fun _ => none, [], none, [], [], []⟩

/-- The memory at the count `n`: `x` the words 0 to `n - 1` and `y` the words `n` to `2 * n - 1`,
read-only, the output `n` zero words, writable, and one zero byte, read-only, for each scratch
pointer (`vadd128_mem_ro` at the count 4 but for the words). -/
def swapMem (n : Nat) : Mem := Witness.mem vadd128.prog.layout
  [(4, List.range n), (4, (List.range n).map (n + ·)), (4, List.replicate n 0), (1, [0]), (1, [0])]
  [true, true, false, true, true]

-- Each label list below is taken by a run the command's premises admit (the count below `2 ^ 31`
-- in `%3`'s word, buffers of 4 bytes an element): thread 0's run of its one frame
-- (`frameSteps?`, from `swapFrame n` on `swapMem n` in `vadd128_v0.ctx`) takes the blocks
-- 10, 11, 13 at the count 1 and 10, 12, 13 at the count 2.
#guard (frameSteps? vadd128_v0.ctx 20 ⟨[swapFrame 1], 0⟩ (swapMem 1)).map (·.1) ==
  some [10, 11, 13]
#guard (frameSteps? vadd128_v0.ctx 20 ⟨[swapFrame 2], 0⟩ (swapMem 2)).map (·.1) ==
  some [10, 12, 13]

-- One store at two orders, `x + y` on the path through block 11 and `y + x` through block 12: the
-- order check names no store, at either order, and the note names the site and both orders.
#guard Kernel.addStores vadd128Swap [[10, 11, 13], [10, 12, 13]] =
  [((13, 4), [some (0, 1), some (1, 0)])]
#guard ["x", "y"].all fun u => Kernel.addOrderMsg vadd128Swap [[10, 11, 13], [10, 12, 13]] u
  (if u == "x" then "y" else "x") == ""
#guard Kernel.addNote vadd128Swap [[10, 11, 13], [10, 12, 13]] = "mojo_add_parts: the store at \
  block 13 statement 4, the one that may write %2's buffer on the paths, stores x + y, y + x on \
  different paths: the operand order is not checked"

-- At a store of an element loaded through `%0` itself the store is recognized, at `x + y`, and `x`,
-- `y` is not refused: the command states its theorem, here at `vadd128_safe.paths`, which are
-- `vadd128.fn_0`'s (the theorem's `vadd128Direct` is only `hf`'s; `Kernel.Foot.sound_add` reads
-- the paths at the kernel through its tree check).
#guard Kernel.addStored vadd128Direct (vadd128_safe.paths.map (·.map (·.1))) = some (29, 0, 1)
#guard_msgs (drop info) in
/-- **`vadd128_parts`' statement with `vadd128Direct` for the kernel**: each path of
`vadd128_safe.paths` (`vadd128.fn_0`'s) is a `Ret` to `Elem` after one more thread or one the run
parts from, at frames whose function is `vadd128Direct` (`hf`, which the proof does not read). The
test of the order check at a store of an element loaded through `%0` itself: no message at `x`,
`y`, and the theorem is attempted; at `vadd128Direct`'s own paths the attempt fails
(`vadd128Direct_safe`, below). -/
mojo_add_parts vadd128_direct := vadd128_safe.paths, vadd128.prog, vadd128Direct, .float, 32, 4,
  Nat.pair 18 0, 128, 7, x, y

/-- The vector add's program with its kernel replaced by `vadd128Direct` (the module's definition
of its name, so `Program.entry` gives `vadd128Direct`), its functions mapped as a list, so that
`rfl` decides that entry. -/
def vadd128DirectProg : Program :=
  { vadd128.prog with module := { vadd128.prog.module with
      funcs := (vadd128.prog.module.funcs.toList.map fun g => if g.name == vadd128Direct.name then
        vadd128Direct else g).toArray } }

/-- `vadd128DirectProg` with its functions mapped by `Array.map`, a well-founded loop that `rfl`
does not unfold. -/
def vadd128DirectArr : Program :=
  { vadd128.prog with module := { vadd128.prog.module with
      funcs := vadd128.prog.module.funcs.map fun g => if g.name == vadd128Direct.name then
        vadd128Direct else g } }

-- The entry check's default in `Kernel.safe_of_admits` and `Kernel.safe_of_walks` decides
-- `Program.entry` at it (`rfl` at all transparency); at a name no function of it has, it fails
-- naming the check.
example {paths : List (List (Nat × List Cond × Summary))}
    (hc : coversEntryWith false vadd128DirectArr vadd128Direct paths = true) (L : Launch)
    (args : List Val) (m : Mem) (hm : m.BytesIn m.Known) :
    Kernel.Safe vadd128DirectArr vadd128Direct L args m
      (Kernel.Admits false vadd128DirectArr vadd128Direct L args m paths)
      (fun m => some m.blocks) :=
  Kernel.safe_of_admits hc L args m hm
example {sums : List (Nat × Summary)}
    (ht : coversTable false vadd128DirectArr vadd128Direct sums = true) (fuel : Nat)
    (L : Launch) (args : List Val) (m : Mem) (hm : m.BytesIn m.Known) :
    Kernel.Safe vadd128DirectArr vadd128Direct L args m
      (fun ch ω =>
        Kernel.admitsWalk false vadd128DirectArr vadd128Direct L args m sums fuel ch ω = true)
      (fun m => some m.blocks) :=
  Kernel.safe_of_walks ht fuel L args m hm
/-- error: the entry check (Program.entry at the kernel's name) is not decided -/
#guard_msgs (substring := true) in
example {paths : List (List (Nat × List Cond × Summary))}
    (hc : coversEntryWith false vadd128DirectArr { vadd128Direct with name := "f" } paths = true)
    (L : Launch) (args : List Val) (m : Mem) (hm : m.BytesIn m.Known) :
    Kernel.Safe vadd128DirectArr { vadd128Direct with name := "f" } L args m
      (Kernel.Admits false vadd128DirectArr { vadd128Direct with name := "f" } L args m paths)
      (fun m => some m.blocks) :=
  Kernel.safe_of_admits hc L args m hm
/-- error: the entry check (Program.entry at the kernel's name) is not decided -/
#guard_msgs (substring := true) in
example {sums : List (Nat × Summary)}
    (ht : coversTable false vadd128DirectArr { vadd128Direct with name := "f" } sums = true)
    (fuel : Nat) (L : Launch) (args : List Val) (m : Mem) (hm : m.BytesIn m.Known) :
    Kernel.Safe vadd128DirectArr { vadd128Direct with name := "f" } L args m
      (fun ch ω => Kernel.admitsWalk false vadd128DirectArr { vadd128Direct with name := "f" } L
        args m sums fuel ch ω = true)
      (fun m => some m.blocks) :=
  Kernel.safe_of_walks ht fuel L args m hm

set_option mojo_kernel.share true in
mojo_safe vadd128Direct_safe := vadd128DirectProg vadd128Direct

-- The commands at a program whose functions are mapped by `Array.map`: `mojo_safe` (with
-- `mojo_kernel`'s declarations first) and `mojo_foot` pass the entry check by `mojo_entry` (`rfl`
-- at all transparency); at a name no function of the program has, `mojo_kernel` and `mojo_safe`
-- fail naming the check, and add nothing (checked below).
set_option mojo_kernel.share true in
mojo_safe vadd128DirectArr_safe := vadd128DirectArr vadd128Direct
#check @vadd128DirectArr_safe.safe

/-- The vector add's program with its functions mapped by `Array.map` (each to itself). -/
def vadd128Arr : Program :=
  { vadd128.prog with module := { vadd128.prog.module with
      funcs := vadd128.prog.module.funcs.map id } }

set_option mojo_kernel.share true in
mojo_foot vadd128Arr_foot := vadd128Arr vadd128.fn_0

/-- error: mojo_kernel: the entry check (Program.entry at the kernel's name) is not decided -/
#guard_msgs (substring := true) in
set_option mojo_kernel.share true in
mojo_kernel vadd128Missing := vadd128DirectArr { vadd128Direct with name := "f" }
  scalars p3 := a3 pointers p0 := a0, p1 := a1, p2 := a2, p4 := a4, p5 := a5
/-- error: mojo_safe: mojo_kernel scalars p3 := a3 pointers p0 := a0, p1 := a1, p2 := a2,
p4 := a4, p5 := a5: mojo_kernel: the entry check (Program.entry at the kernel's name) is not
decided -/
#guard_msgs (substring := true, whitespace := lax) in
set_option mojo_kernel.share true in
mojo_safe vadd128Missing_safe := vadd128DirectArr { vadd128Direct with name := "f" }

-- At `vadd128Direct`'s own paths the order check reads the same store, at `x + y`, and the command
-- attempts the theorem: `mojo_part` finds no proof that block 23's node 0 evaluates without a fault
-- (`Cond.ok`), after block 6, and the command fails, adding nothing: the failed theorem, which
-- Lean would add with `sorryAx`, is no declaration of this module (checked below).
#guard Kernel.addStored vadd128Direct (vadd128Direct_safe.paths.map (·.map (·.1))) = some (29, 0, 1)
/--
error: mojo_part: no proof of
  Cond.Holds ((Valuation.entry c 0 m f).into 6 vadd128_safe.b0)
    (vals ((Valuation.entry c 0 m f).into 6 vadd128_safe.b0) vadd128Direct_safe.b1.nodes)
    (Cond.ok (SVal.node 0))
-/
#guard_msgs (whitespace := lax) in
mojo_add_parts vadd128_direct_own := vadd128Direct_safe.paths, vadd128DirectProg,
  vadd128Direct, .float, 32, 4, Nat.pair 18 0, 128, 7, x, y

-- The five refused commands above add nothing: no declaration of this module is named by them
-- or under them.
open Lean in
run_cmd do
  for p in [`vadd128_out_yx, `vadd128_out_own, `vadd128Missing, `vadd128Missing_safe,
      `vadd128_direct_own] do
    let p := `MojoProofTest.TritonFoot ++ p
    let ks := (← getEnv).constants.map₂.toList.filterMap fun (n, _) =>
      if p.isPrefixOf n then some n else none
    unless ks.isEmpty do throwError "kept after a refusal: {ks}"

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **Each thread of the vector add with an element returns to `Elem` after one more thread**:
for every launch, blocks, count, vectors, thread `k < xn`, context, memories and frame as in
`vadd128_parts`, some path of `vadd128_safe.paths` is a `Ret` to `Elem` after `k + 1` threads,
by `RetWith.of_parts` at `vadd128_parts` and the tree check (`_hkn` is not needed). Its premises
hold at thread 0 of the count 4 (`vadd128_ret0`), and the threads from `xn` on are
`vadd128_ret_ge`'s. -/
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
    (_hkn : k < xn)
    (hE : Elem m₀ xo 4 (fun i => 4 * i)
      (Elem.map2 vadd128.prog.layout .float Model.add (fun k => ω k (Nat.pair 18 0) / 3) x y xn)
      k m) :
    ∃ ps ∈ vadd128_safe.paths, Ret (Valuation.entry c 0 m f)
      (Elem m₀ xo 4 (fun i => 4 * i)
        (Elem.map2 vadd128.prog.layout .float Model.add (fun k => ω k (Nat.pair 18 0) / 3) x y
          xn) (k + 1)) ps :=
  RetWith.of_parts (by decide +kernel) (vadd128_parts hL hg hb hB hvol hne hnN h31 hk hcp hce
    hcw hco hf hr0 hr1 hr2 hr3 hA hB' hO hx hy hGa hGb hGo hE)

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **Each thread of the vector add from the count on returns to `Elem` after one more thread**
(by mojo_ret on the eighth path, chosen by hand for this kernel, blocks 6, 24, 27 and 30, which
loads and stores nothing: each `getelementptr` has a value by mojo_obl's `gep_buffer_ok`, block 27's
`fadd` of the `phi`s' words 0 by its fallback through `SNode.eval_fbin_bits`): for every launch as
in `vadd128_ret_lt`, blocks `xa`, `xb`, `xo`, count `xn` below `2 ^ 31`, vectors, thread `k ≥ xn` of
the launch, context of the program at the thread's environment (no premise on its thread or oracle),
memories `m₀`, `m` and frame as in `vadd128_ret_lt`, and the three buffers, with no premise on their
contents or their fits: some path of `vadd128_safe.paths` is a `Ret` to `Elem` after `k + 1` threads
(the thread's bytes are `none`, `Elem.map2_none`). A test of mojo_ret, not a kernel theorem
(`vadd128_rets` reads `vadd128_parts`). -/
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

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The vector add's `Kernel.Rets` at a caller's memory with the buffers, their contents and
their fits**: for every launch as in `vadd128_ret_lt`, distinct blocks `xa`, `xb`, `xo`, count
`N` below `2 ^ 31`, vectors `x`, `y` of `N` floats, values `v₄`, `v₅` of the two scratch
parameters, and memory `m` whose blocks `xa`, `xb` are read-only buffers of `N * 4` bytes holding
`x`, `y` as the words of their floats, whose block `xo` is a writable buffer of `N * 4` bytes, and
whose three blocks have their addresses plus `N * 4` at most `2 ^ 64`, and for every oracle `ω`:
`Kernel.Rets` holds at the kernel's six arguments `ptr xa, ptr xb, ptr xo, i32 N, v₄, v₅`, output
block `xo` and the bytes `Elem.map2` of `Model.add` at block 27's oracle number for `N` elements.
By `Kernel.rets_of_bufs` (the tree check by `decide +kernel`) at `vadd128_parts`, at the memory
the threads reach. -/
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
      vadd128_safe.paths ω :=
  Kernel.rets_of_bufs (by decide +kernel) hne.2.1 hne.2.2 hA hB' hO hx hy hGa hGb hGo
    fun _ hk _ hcp hce hcw hco _ _ _ hf hargs hA' hB'' hO' hx' hy' hGa' hGb' hGo' hE =>
      vadd128_parts hL hg hb hB hvol hne (Nat.le_refl N) h31 hk hcp hce hcw hco hf (hargs 0 _ rfl)
        (hargs 1 _ rfl) (hargs 2 _ rfl) (hargs 3 _ rfl) hA' hB'' hO' hx' hy' hGa' hGb' hGo' hE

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

-- The vector add passes its check against its module (`Func.check`; `vadd128_check` at 7c247bb5,
-- which `Kernel.Foot.sound_add` takes by evaluation): its `Except.toBool` by `decide +kernel`, the
-- check returning `.ok ()` or an error.
example : vadd128.fn_0.check vadd128.prog.module = .ok () := by
  have h : (vadd128.fn_0.check vadd128.prog.module).toBool = true := by decide +kernel
  revert h
  cases vadd128.fn_0.check vadd128.prog.module with
  | ok u => intro _; rfl
  | error _ => intro h; cases h

-- Parameter `j` of the vector add is named `%j`, for each of its six parameters (`vadd128_names` at
-- 7c247bb5, which `Kernel.Foot.sound_add` takes by evaluation), by `decide +kernel` over their
-- positions.
example : ∀ j (p : Param), vadd128.fn_0.params[j]? = some p → p.name = some j := by
  intro j p h
  have hall : (List.range vadd128.fn_0.params.length).all
      (fun j => (vadd128.fn_0.params[j]?.bind Param.name) == some j) = true := by
    decide +kernel
  have := List.all_eq_true.1 hall j (List.mem_range.2 (List.getElem?_eq_some_iff.1 h).1)
  rw [h] at this
  simpa using this

/-- **The launches of the vector add's launch test**: every launch `L` that passes
`vadd128_foot`'s launch test is valid (`Launch.Valid`), has one row of blocks of 128 threads and
at most `2 ^ 31 - 128` threads: `Kernel.Foot.req_shape` at the stride 128 and the
`"nvvm.reqntid"` `128`, `2 ^ 31 - 128` being the largest multiple of 128 below `2 ^ 31`. -/
theorem vadd128_shape {L : Launch} (hF : vadd128_foot.foot.launch L = true) :
    L.Valid ∧ (L.grid .y = 1 ∧ L.grid .z = 1) ∧ (L.block .y = 1 ∧ L.block .z = 1) ∧
      L.block .x = 128 ∧ volume L.grid * volume L.block ≤ 2 ^ 31 - 128 :=
  Kernel.Foot.req_shape vadd128_foot.foot_eq hF (by decide +kernel) rfl rfl rfl (by decide +kernel)
    (by decide)

-- No launch of `vadd128_foot`'s launch test has `N` threads at a count `N` above `2 ^ 31 - 128`:
-- `vadd128_add`'s premises have no instance there.
example {N : Nat} (hN : 2 ^ 31 - 128 < N) :
    ¬ ∃ L, vadd128_foot.foot.launch L = true ∧ N ≤ volume L.grid * volume L.block :=
  fun ⟨_, hF, hle⟩ => by have := (vadd128_shape hF).2.2.2.2; omega

/-- **A launch of the vector add at every count up to `2 ^ 31 - 128`**: for every `N` at most
`2 ^ 31 - 128`, the launch of one row of `max 1 ⌈N / 128⌉` blocks of 128 threads
(`launch2 (max 1 ((N + 127) / 128)) 1 128 1`, one block at the count 0) passes `vadd128_foot`'s
launch test and has at least `N` threads, the launch premises of `vadd128_add` at that count:
`Kernel.Foot.req_launch` at the stride 128 and the `"nvvm.reqntid"` `128` (the test is the
kernel's launch check, `Kernel.footOf_launch_eq`). -/
theorem vadd128_launch {N : Nat} (hN : N ≤ 2 ^ 31 - 128) :
    vadd128_foot.foot.launch (launch2 (max 1 ((N + 127) / 128)) 1 128 1) = true ∧
      N ≤ volume (launch2 (max 1 ((N + 127) / 128)) 1 128 1).grid *
        volume (launch2 (max 1 ((N + 127) / 128)) 1 128 1).block :=
  Kernel.Foot.req_launch (C := 128) vadd128_foot.foot_eq (by decide +kernel) (by decide +kernel)
    rfl rfl rfl (by decide +kernel) (by decide) hN

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorem of the vector add**: `Kernel.Foot.sound_add` at the Triton kernel
`vadd128`, whose `fadd` adds `x + y` (`vadd128_parts`), of `ptr addrspace(1)` blocks `xa`, `xb`,
`xo`, the count `N` and the last two pointers `v₄`, `v₅`. For every launch `L` that passes
`vadd128_foot`'s launch test with at least `N` threads, every caller's memory `m` of
`vadd128_foot`'s caller's side (`Kernel.Foot.Pre`) whose blocks `xa` and `xb` hold the floats `x`
and `y` row-major (`Mem.Holds` at `.fp`), no NaN in `x + y` and every oracle `ω`: the kernel is
sound at every address choice and `ω` (`Kernel.Sound`) for the observation of block `xo` as a
tensor at the offsets `4 * i`, the observed tensor TorchLean's sum of the tensors `m` holds in
blocks `xa` and `xb`. The launches are the valid ones of one row of blocks of 128 threads with at
most `2 ^ 31 - 128` threads (`vadd128_shape`), so the counts are those up to `2 ^ 31 - 128`, each
with a launch (`vadd128_launch`). The kernel's facts (its stride and block, its footprint's
buffers, its parameters, its check) by evaluation. -/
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
          (rowMajor vadd128.prog.layout (.fp .float) 0) = some v ∧ t = u + v) :=
  Kernel.Foot.sound_add vadd128_foot.foot_eq vadd128_safe.covers vadd128_parts hF hN hP hx hy hnan ω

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

open FloatLib.Floats.Formats.BinaryInterchange in
/-- **The kernel theorem of the vector add at the count 128, every oracle**: `vadd128_add` at one
block of 128 threads (`launch2 1 1 128 1`), the arguments `vadd128_args128` and the memory
`vadd128_mem128` at 4 bytes an element (the launch test and the caller's side `vadd128_wit128`),
the vectors the binary32 floats of the words 0 to 127 and 128 to 255 that blocks 1 and 2 hold, no
sum of which is a NaN (`decide +kernel`): for every oracle `ω`, the kernel is sound for the
observation of block 3 as a tensor of 128 floats, the observed tensor the sum of the tensors the
memory holds in blocks 1 and 2. The count is above each of the 128 thread numbers, so every thread
loads and stores. A test of `vadd128_add` at one launch, arguments and memory, not a kernel
theorem. -/
theorem vadd128_add128 (ω : Nat → Nat → Nat) :
    Kernel.Sound vadd128.prog vadd128.fn_0 (launch2 1 1 128 1) vadd128_args128
      (vadd128_mem128 vadd128.prog.layout 4) (fun _ ω' => ω' = ω)
      (fun m' => m'.tensor vadd128.prog.layout 3 (.fp .float) (Val.ofFloat .float)
        (fun i : TorchLean.Shape.Coord [128] => 4 * i.1.val))
      (fun t => ∃ u v, (vadd128_mem128 vadd128.prog.layout 4).tensor vadd128.prog.layout 1
          (.fp .float) (Val.ofFloat .float)
          (rowMajor (s := [128]) vadd128.prog.layout (.fp .float) 0) = some u ∧
        (vadd128_mem128 vadd128.prog.layout 4).tensor vadd128.prog.layout 2 (.fp .float)
          (Val.ofFloat .float) (rowMajor (s := [128]) vadd128.prog.layout (.fp .float) 0) = some v ∧
        t = u + v) := by
  have hnan : ∀ k : Fin 128, (Model.ofBits (fmt := FloatTy.fmt .float) (BitVec.ofNat _ k.val) +
      Model.ofBits (BitVec.ofNat _ (k.val + 128))).isNaN = false := by decide +kernel
  exact vadd128_add (N := 128) (xa := 1) (xb := 2) (xo := 3) (v₄ := Witness.ptr 4)
    (v₅ := Witness.ptr 5) (x := .ofCoordFn fun i => Model.ofBits (BitVec.ofNat _ i.1.val))
    (y := .ofCoordFn fun i => Model.ofBits (BitVec.ofNat _ (i.1.val + 128)))
    vadd128_wit128.1 (by decide) vadd128_wit128.2
    ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩ ⟨_, rfl, by unfold Block.Holds; decide +kernel⟩
    (fun i => by simp only [TorchLean.Tensor.get_ofCoordFn]; exact hnan i.1) ω

end MojoProofTest.TritonFoot
