import MojoProofTest.Foot
import MojoProofTest.VaddBlocks
import MojoProof.Kernels.FootRun
import MojoProofTest.SymSeg

/-!
# The footprint's obligations and stores, refused and accepted

Instances of `Kernel.pathObls`, `Kernel.pathStores`, `Kernel.condDef` and `Kernel.accOf`'s
type check (MojoProof/Kernels/Foot.lean): `Kernel.footOf` reads every obligation of every block of
every path as holding (`Kernel.oblOk`: the evaluation of each node, the definedness of each
branch's condition, the run of the block's effects) and every stored value as defined, or gives
no footprint.

* `footOf_udiv0`: the kernel `@k` of one statement `%1 = udiv i32 1, 0` (its text parsed and
  checked, a `#guard`; tests/foot/udiv_zero.nvptx.ll, whose imported program and function are
  `udivP` and `udivK` by `rfl`, `udiv_prog`, at which this theorem and the next two are stated):
  the block checker's path is accepted by `pathTree`, the division by 0 faults at the one
  valuation evaluated (`vaddV 4`), and `Kernel.footOf` refuses the path.
* `footOf_udiv_bare`: the same path with no conditions of its own (`ds = []`) is refused: the
  summary's own obligations (`Summary.obls`) are checked whatever the path's conditions are.
* `footOf_hand_udiv`: the limit of that refusal: with the summary's obligations dropped
  (`{udivS with obls := []}`, a hand-built summary, not the block checker's) and `ds = []`,
  `Kernel.footOf` accepts the path, whose `udiv` by 0 faults: it refuses a faulting node only
  through an obligation the summary records or the path lists.
* `footOf_udiv_count`, `udiv_count_zero`: vector_addition with `udiv i32 1, %3` (its count, a
  `noundef` word that `vaddF.Pre` allows to be 0) after its entry block's statements is refused;
  the division faults at count 0. With `udiv i32 %3, 4` it is accepted, with vector_addition's
  buffers.
* `binOk_cases`: `Kernel.binOk` on divisions and shifts by constants and by a register.
* `condDef_widths`, and an `example` of `icmpV`: an `icmp` at width 64 of an `i32` constant and
  an `i64` constant is refused (`icmpV` faults on operands of different widths); at two `i64`
  constants it is accepted.
* `ordered_cases`: `Kernel.ordered` refuses a node reading a later one, and accepts every block
  of vector_addition's paths.
* `ordered_opnds`: it refuses a `select` reading a later node and an `fbinP` whose `fmul contract`
  operand terms are a later node (`SNode.opnds`: every operand evaluation reads).
* `footOf_i1_store`: vector_addition with its output store a store of `<8 x i1>
  zeroinitializer` (a value `Layout.zero` gives, which `Kernel.pathStores` accepts) is refused:
  `<8 x i1>` is no data type (`Kernel.dataTy`; data bytes decode at it to no defined value);
  `i1_zero_some`: `Kernel.zeroTy_zero` at `<8 x i1>`.
* `footOf_poison_store`: vector_addition with its output store `store i32 poison` is refused:
  every obligation of its paths passes (`Kernel.pathObls`), the store is refused by
  `Kernel.pathStores`. The one with a later `load i32` of the stored element with `!noundef`
  (whose value would be `poison`) is refused by both: the store, and the load, a `loadAfter`
  node (a load after a store in its block) that `Kernel.total` does not read.
* `footOf_scalar_store`: vector_addition with its output store `store i32 %3` (its count, a
  footprint scalar) is accepted, with vector_addition's buffers.
* `vaddF_obls`: `Kernel.footOf_obls` at `vaddF`: every path of vector_addition passes
  `Kernel.pathObls` and `Kernel.pathStores` for the count, its scalar's parameter and a
  `noundef` integer one (`Kernel.defArgs`).
* `vadd_count_word`, `udiv4_eval`, `vadd_store_data`: `Kernel.wordW_eval_free` at vector_addition's
  count (an `i32` word when it has a value), `Kernel.total_eval` at a division by 4 and an `icmp`
  of the count (each has a value), and `Mem.store_dataBytes` at vector_addition's `store float`
  of a word (the data bytes kept).
* `vadd_trunc_step`: `Kernel.total_step` at node 0 of vector_addition's block 21, the `trunc` of
  the index register (a value when the register has one); `vadd_vals` (with the next two in
  MojoProofTest/VaddBlocks.lean): `Kernel.total_node` at the entry block's nodes 6 to 15 (the
  count's `sext`, the special registers, the global index and the branch's `icmp`) and block
  21's nodes 0 and 1 (the index register's `trunc` and `sext`): each has its value in its block's
  node values, at every launch of `vaddF`'s launch test. Block 21's `getelementptr`s, loads and
  `fadd` and the entry block's loads and `extractvalue`s are not `Kernel.stepKind`'s.
* `vadd_start_thread`: at every start of vector_addition, each thread's number is below the
  thread count, its entry valuation has the program, the kernel and the thread's environment,
  and the count's register holds its argument (`Kernel.Foot.Pre.scalar_regs`).
* `vadd_entry_holds`: at every start of every launch of `vaddF`'s launch test and every
  arguments and memory of `vaddF.Pre`, at each thread's entry valuation on every memory with the
  start's blocks that the thread owns, every node of the entry
  block has its value (the copies' loads by `Kernel.copyLoad_start`, their `extractvalue`s by
  `SNode.extract_load`) and every condition of the paths' first block holds (the run of its
  loads by `SEff.run_loads`, the branch's `i1` word by `Kernel.condDef_val`).
* `ln_flit_step`, `gemv_const_step`: `Kernel.total_step` at a float literal and at a constant
  of other programs, for every launch the kernel's launch test accepts, every thread of it and
  every valuation of the kernel at that thread's environment, with the footprint of no paths:
  node 0 of layernorm's block `%73` after its `phi`s (`lnS73`, the literal `1.0`) and node 0 of
  gemv_kernel's block `%6` from its `insertelement` (`gemvS6`, the `undef` operand) each
  evaluates to a value (`.ok`). Each covers that one node of that one program; the first at
  `lnFn`, layernorm's kernel with no `byval` attribute, since `Kernel.footOf` refuses
  layernorm's own kernel, whose `byval` type has padding (`ln_no_foot`). `ln_flit_val` states
  the same of layernorm's own kernel, by evaluation (a float literal's value does not depend on
  the valuation), not by `Kernel.total_step`.

The mutants of vector_addition's function are built from the kernel of `Kernels.vadd.prog`; their
paths are vector_addition's (`Kernels.vadd.paths`) with the summary of the block they change
recomputed by the block checker (`vaddPathsAt`; `pathsAt_vadd`: at vector_addition's own function
it gives its paths back).
-/

namespace MojoProofTest.FootObl

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels MojoProofTest.Kernel
  MojoProofTest.VaddBlocks
  MojoProofTest.Foot

/-- The LLVM text of a kernel `@k` with no parameter whose one block is `%1 = udiv i32 1, 0`
then `ret void`, after NVPTX's first layout line (`Target.layoutLine`): the bytes of
tests/foot/udiv_zero.nvptx.ll (the `#guard` below checks their digest). -/
def udivText : String := Target.nvptx.layoutLine ++
  "define ptx_kernel void @k() {\n  %1 = udiv i32 1, 0\n  ret void\n}\n"

-- tests/foot/udiv_zero.nvptx.ll, whose SHA-256 digest is `udivText`'s
set_option mojo_import.root "tests/foot" in
mojo_import "udiv_zero.nvptx.ll" as udivI

#guard SHA256.hex udivText.toUTF8 == udivI.prog.sha256

/-- The function `MojoProof.LLVM.parse` gives for `udivText` (the `#guard` below checks it). -/
def udivK : Func :=
  { linkage := [], cconv := some "ptx_kernel", retAttrs := [], ret := .void, name := "k",
    params := [], group := none, names := #["0", "1"],
    blocks := #[⟨0, #[{ res := some 1, inst := .bin .udiv default (.int 32) (.int 1) (.int 0) }],
      .ret none⟩] }

/-- The program `Module.check` makes of `udivText`'s module (one kernel `@k`, NVPTX's first data
layout, `Target.nvptxLayout`, no intrinsics), with tests/foot/udiv_zero.nvptx.ll's digest (the
`#guard` below checks it). -/
def udivP : Program :=
  { module := { (default : Module) with
      datalayout := Target.nvptx.layouts.head?, funcs := #[udivK] }
    sha256 := udivI.prog.sha256, layout := Target.nvptxLayout, intrinsics := [], kernels := ["k"] }

-- the parser takes `udivText` to `udivP`'s module, and `Module.check` (with the file's digest) to
-- `udivP` (`Program.diff`); `Module.twice` finds no id defined twice
#guard match parse udivText.toUTF8 >>= (·.check udivI.prog.sha256) with
  | .ok p => p.diff udivP == [] && p.module.twice == none
  | .error _ => false

/-- The program `mojo_import` gives for tests/foot/udiv_zero.nvptx.ll is `udivP`, its function
`udivK`. By `rfl`. -/
theorem udiv_prog : udivI.prog = udivP ∧ udivI.fn_0 = udivK := ⟨rfl, rfl⟩

/-- The block checker's summary of `udivK`'s block 0 (`summarizeAt false`, the exit from
`SState.exitAt`), the default summary when there is none. -/
def udivS : Summary :=
  (summarizeAt false udivP udivK 0 0 fun σ tm => σ.exitAt udivK 0 tm).getD default

/-- `udivK`'s one path, its block with its summary's own obligations. -/
def udivPaths : List (List (Nat × List Cond × Summary)) := [[(0, udivS.obls, udivS)]]

/-- **No division by 0**: the block checker's summary of `@k` has the one node `udiv` of the
`i32` words 1 and 0 and the obligation that it evaluates; `pathTree` accepts the path, the node
faults at the one valuation evaluated (`vaddV 4`), and
`Kernel.footOf` refuses the path, at the imported program and function. By evaluation. -/
theorem footOf_udiv0 :
    udivS.nodes = [.bin .udiv default 32 (.int 32 1) (.int 32 0)] ∧
    udivS.obls.contains (.ok (.node 0)) = true ∧ udivS.exit = .ret ∧
    pathTree udivPaths = true ∧
    ((SNode.bin .udiv default 32 (.int 32 1) (.int 32 0)).eval (vaddV 4) [] matches .error _) ∧
    Kernel.footOf udivI.prog udivI.fn_0 udivPaths = none := by
  decide +kernel

/-- **A block's own obligations, whatever its path's conditions are**: `@k`'s path whose entry
has no conditions (`ds = []`) is refused by `Kernel.pathObls` and so by `Kernel.footOf`. The
summary's obligation that its `udiv` of 1 by 0 evaluates (`Summary.obls`, no effects) is
checked although no condition of the path names it. At the imported program and function. By
evaluation. -/
theorem footOf_udiv_bare :
    udivS.effs = [] ∧ Kernel.pathObls udivI.prog udivI.fn_0 2 [] [] [] [(0, [], udivS)] = false ∧
    Kernel.footOf udivI.prog udivI.fn_0 [[(0, [], udivS)]] = none := by
  decide +kernel

/-- **The limit of `Kernel.footOf`'s refusal: the obligations are the summary's**: a
hand-built summary of `@k`'s block, `udivS` with its obligations dropped (`obls := []`), on a
path whose entry has no conditions (`ds = []`), keeps the node `udiv` of the `i32` words 1 and 0
(which faults at every valuation, `footOf_udiv0`) and no effects, and `Kernel.footOf` accepts it:
it gives a footprint, with no buffers and no scalars. `footOf` checks the obligations its
summaries record and its paths list, and computes none from the nodes; the block checker's
summary `udivS` records the node's (`footOf_udiv_bare` refuses it). At the imported program and
function. By evaluation. -/
theorem footOf_hand_udiv :
    ({udivS with obls := []} : Summary).nodes = [.bin .udiv default 32 (.int 32 1) (.int 32 0)] ∧
    ({udivS with obls := []} : Summary).effs = [] ∧
    (Kernel.footOf udivI.prog udivI.fn_0 [[(0, [], {udivS with obls := []})]]).map
      (fun F => (F.bufs, F.scalars)) = some ([], []) := by
  decide +kernel

-- `footOf_udiv0`, `footOf_udiv_bare` and `footOf_hand_udiv` as they were stated at 7c0d0b30, at the
-- hand-built `udivP` and `udivK`, `udivP` now with the imported digest where 7c0d0b30's had
-- `sha256 := ""`: each from its statement at the imported program and function and `udiv_prog`
example :
    udivS.nodes = [.bin .udiv default 32 (.int 32 1) (.int 32 0)] ∧
    udivS.obls.contains (.ok (.node 0)) = true ∧ udivS.exit = .ret ∧
    pathTree udivPaths = true ∧
    ((SNode.bin .udiv default 32 (.int 32 1) (.int 32 0)).eval (vaddV 4) [] matches .error _) ∧
    Kernel.footOf udivP udivK udivPaths = none := by
  rw [← udiv_prog.1, ← udiv_prog.2]; exact footOf_udiv0
example :
    udivS.effs = [] ∧ Kernel.pathObls udivP udivK 2 [] [] [] [(0, [], udivS)] = false ∧
    Kernel.footOf udivP udivK [[(0, [], udivS)]] = none := by
  rw [← udiv_prog.1, ← udiv_prog.2]; exact footOf_udiv_bare
example :
    ({udivS with obls := []} : Summary).nodes = [.bin .udiv default 32 (.int 32 1) (.int 32 0)] ∧
    ({udivS with obls := []} : Summary).effs = [] ∧
    (Kernel.footOf udivP udivK [[(0, [], {udivS with obls := []})]]).map
      (fun F => (F.bufs, F.scalars)) = some ([], []) := by
  rw [← udiv_prog.1, ← udiv_prog.2]; exact footOf_hand_udiv

/-- vector_addition's paths with block `l`'s summary that of `f`'s block `l` (`summarizeAt
false`, the exit from `SState.exitAt`), with its own obligations. -/
def vaddPathsAt (f : Func) (l : Nat) : List (List (Nat × List Cond × Summary)) :=
  Kernels.vadd.paths.map fun p => p.map fun (k, ds, S) =>
    if k = l then
      let S' := (summarizeAt false Kernels.vadd.prog f l 0 fun σ tm => σ.exitAt f l tm).getD default
      (k, S'.obls, S')
    else (k, ds, S)

/-- **`vaddPathsAt` at vector_addition's own function** gives its paths back, at each of its two
blocks with effects. By evaluation. -/
theorem pathsAt_vadd : vaddPathsAt Kernels.vadd.fn_0 4 = Kernels.vadd.paths ∧
    vaddPathsAt Kernels.vadd.fn_0 21 = Kernels.vadd.paths := by
  decide +kernel

/-- The statement `%u = udiv i32 a, d`, its result a new local. -/
def udivSt (a d : Value) : Stmt :=
  { res := some Kernels.vadd.fn_0.names.size, inst := .bin .udiv default (.int 32) a d }

/-- vector_addition with `udivSt a d` after its entry block's statements (a mutant). -/
def fnDiv (a d : Value) : Func :=
  { Kernels.vadd.fn_0 with
    names := Kernels.vadd.fn_0.names.push "u"
    blocks := Kernels.vadd.fn_0.blocks.modify 0 fun b =>
      { b with stmts := b.stmts.push (udivSt a d) } }

/-- **No division by a count that may be 0**: with `udiv i32 1, %3` after vector_addition's
entry block's statements (`%3` its count, parameter 3, register 3), the block's summary is
vector_addition's with the node `udiv` of the word 1 and register 3 after its 16 nodes, and
`Kernel.footOf` refuses the paths; with `udiv i32 %3, 4` it accepts them, with vector_addition's
buffers. By evaluation. -/
theorem footOf_udiv_count :
    ((vaddPathsAt (fnDiv (.int 1) (.loc 3)) 4).head?.bind (·.head?)).map (·.2.2.nodes) =
      some (vaddS4.nodes ++ [.bin .udiv default 32 (.int 32 1) (.reg 3)]) ∧
    Kernel.footOf Kernels.vadd.prog (fnDiv (.int 1) (.loc 3))
      (vaddPathsAt (fnDiv (.int 1) (.loc 3)) 4) = none ∧
    (Kernel.footOf Kernels.vadd.prog (fnDiv (.loc 3) (.int 4))
      (vaddPathsAt (fnDiv (.loc 3) (.int 4)) 4)).map (·.bufs) = some vaddF.bufs := by
  decide +kernel

/-- **That division faults at count 0**: `vaddVc 4 0` (thread 4 of `L23`, register 3 the word 0)
is a valuation at which `udiv` of the word 1 by register 3 faults; `vaddF`'s scalar, the count,
is below `2 ^ 31`, which 0 is. By evaluation. -/
theorem udiv_count_zero :
    ((SNode.bin .udiv default 32 (.int 32 1) (.reg 3)).eval (vaddVc 4 0) [] matches .error _) ∧
    (SNode.bin .udiv default 32 (.int 32 1) (.reg 3)).eval (vaddVc 4 5) [] =
      .ok (.bits 32 0) :=
  ⟨by decide +kernel, rfl⟩

/-- **`Kernel.binOk` on divisions and shifts at width 32**: `udiv` by the constant 0 and by
register 3 is refused and by 4 accepted, `sdiv` by -1 refused, `shl` by 32 refused and by 31
accepted, `add` with register 3 accepted. By evaluation. -/
theorem binOk_cases :
    Kernel.binOk .udiv 32 (.int 32 0) = false ∧ Kernel.binOk .udiv 32 (.reg 3) = false ∧
    Kernel.binOk .udiv 32 (.int 32 4) = true ∧ Kernel.binOk .sdiv 32 (.int 32 (-1)) = false ∧
    Kernel.binOk .shl 32 (.int 32 32) = false ∧ Kernel.binOk .shl 32 (.int 32 31) = true ∧
    Kernel.binOk .add 32 (.reg 3) = true := by
  decide +kernel

/-- **No branch on an `icmp` of operands of different widths**: `Kernel.condDef` refuses the
condition `icmp slt` at width 64 of the `i32` word 1 and the `i64` word 2, and accepts it of the
`i64` words 1 and 2. By evaluation. -/
theorem condDef_widths :
    Kernel.condDef Kernels.vadd.prog Kernels.vadd.fn_0 9 []
      [⟨[.icmp .slt 64 (.int 32 1) (.int 64 2)], [], [], [], .ret, 0⟩] (.node 0) = false ∧
    Kernel.condDef Kernels.vadd.prog Kernels.vadd.fn_0 9 []
      [⟨[.icmp .slt 64 (.int 64 1) (.int 64 2)], [], [], [], .ret, 0⟩] (.node 0) = true := by
  decide +kernel

-- `icmpV` faults on an `i32` and an `i64` word, at every layout and memory.
example (l : Layout) (m : Mem) : icmpV l m .slt (.int 64) (.bits 32 1) (.bits 64 2) =
    .error (.unsupported "icmp operands of different widths") := rfl

/-- **`Kernel.ordered`**: a block whose node 0 reads node 1 is refused, every block of
vector_addition's paths accepted. By evaluation. -/
theorem ordered_cases :
    Kernel.ordered ⟨[.cast .zext 64 (.node 1), .call 4 7], [], [], [], .ret, 0⟩ = false ∧
    Kernels.vadd.paths.all (·.all fun (_, _, S) => Kernel.ordered S) = true := by
  decide +kernel

/-- **`Kernel.ordered` reads every operand evaluation reads** (`SNode.opnds`): a block whose
node 0 is a `select` on node 1, or an `fbinP` whose `fmul contract` operand terms are node 1,
is refused; `SNode.opnds` of the `select` is its condition and both values. By evaluation. -/
theorem ordered_opnds :
    Kernel.ordered
      ⟨[.select (.int 32) (.node 1) (.int 32 0) (.int 32 1), .call 4 7], [], [], [], .ret, 0⟩ =
      false ∧
    Kernel.ordered ⟨[.fbinP .fadd {} .float 0 (.int 32 0) (.int 32 1) (some (.node 1, .node 1))
      none, .call 4 7], [], [], [], .ret, 0⟩ = false ∧
    (SNode.select (.int 32) (.node 1) (.int 32 0) (.int 32 1)).opnds =
      [.node 1, .int 32 0, .int 32 1] := by
  decide +kernel

/-- vector_addition with its output store's value `x` (a mutant). -/
def fnStore (x : TValue) : Func :=
  { Kernels.vadd.fn_0 with blocks := Kernels.vadd.fn_0.blocks.modify 1 fun b =>
    { b with stmts := b.stmts.modify 8 fun s => match s.inst with
      | .store v _ p al => { s with inst := .store v x p al }
      | _ => s } }

/-- vector_addition with its output store a store of `<8 x i1> zeroinitializer` at align 1,
through a `getelementptr` of `i8` (a mutant). -/
def fnI1Store : Func :=
  { Kernels.vadd.fn_0 with blocks := Kernels.vadd.fn_0.blocks.modify 1 fun b =>
    { b with stmts := (b.stmts.modify 7 fun s => match s.inst with
      | .gep fl _ p idx => { s with inst := .gep fl (.int 8) p idx }
      | _ => s).modify 8 fun s => match s.inst with
      | .store v _ p _ => { s with inst := .store v ⟨.vec 8 (.int 1), .zero⟩ p (some 1) }
      | _ => s } }

/-- **No store at a type that is no data type**: `<8 x i1>` is stored in one byte and is no data
type (an `i1` element; `Kernel.dataTy`), `zeroinitializer` of it is a value `Layout.zero`
gives (`Kernel.zeroTy`) that the layout does not store (`Layout.encodes`), so no store of the
mutant's paths through block 21 stores a value `Kernel.defV` reads as defined at its type
(`Kernel.pathStores`, `Kernel.zeroAt`, for the count), and `Kernel.footOf` refuses them. By
evaluation. -/
theorem footOf_i1_store :
    Kernels.vadd.prog.layout.stored (.vec 8 (.int 1)) = 1 ∧
    Kernel.dataTy (.vec 8 (.int 1)) = false ∧
    Kernel.zeroTy (.vec 8 (.int 1)) = true ∧
    Kernels.vadd.prog.layout.encodes (.vec 8 (.int 1)) = false ∧
    (vaddPathsAt fnI1Store 21).all (fun p =>
      Kernel.pathStores Kernels.vadd.prog fnI1Store (p.length + 1) [3] [] p) = false ∧
    Kernel.footOf Kernels.vadd.prog fnI1Store (vaddPathsAt fnI1Store 21) = none := by
  decide +kernel

/-- **`Kernel.zeroTy_zero` at `<8 x i1>`**: `Kernel.zeroTy` accepts it, so `Layout.zero` gives
it a value at vector_addition's layout (the `zeroinitializer` that `footOf_i1_store` stores). -/
theorem i1_zero_some : (Kernels.vadd.prog.layout.zero (.vec 8 (.int 1))).isSome = true :=
  Kernel.zeroTy_zero _ rfl

/-- vector_addition with its output store `store i32 poison` and, after it, a `load i32` with
`!noundef` through the store's pointer (a mutant). -/
def fnPoisonLd : Func :=
  { fnStore ⟨.int 32, .poison⟩ with
    names := Kernels.vadd.fn_0.names.push "v"
    blocks := (fnStore ⟨.int 32, .poison⟩).blocks.modify 1 fun b =>
      { b with stmts := match (b.stmts[8]?).map Stmt.inst with
        | some (Inst.store _ _ p _) => b.stmts.push
          { res := some Kernels.vadd.fn_0.names.size, inst := .load false (.int 32) p (some 4),
            md := [("noundef", 1)] }
        | _ => b.stmts } }

/-- **No store of `poison`**: with its output store `store i32 poison`, every obligation of
vector_addition's paths passes (`Kernel.pathObls`, for the count), its stores do not
(`Kernel.pathStores`), and `Kernel.footOf` refuses them. With a later `!noundef` load of the
element (which would read `poison`, undefined behavior) `Kernel.footOf` refuses them too, there
by both checks: the stores as before, and the load, which follows a store in its block, is a
`loadAfter` node, which `Kernel.total` does not read. By evaluation. -/
theorem footOf_poison_store :
    ((fnStore ⟨.int 32, .poison⟩).stmtAt 21 8).map
      (·.inst matches .store _ ⟨.int 32, .poison⟩ _ _) = some true ∧
    (vaddPathsAt (fnStore ⟨.int 32, .poison⟩) 21).all (fun p =>
      Kernel.pathObls Kernels.vadd.prog (fnStore ⟨.int 32, .poison⟩) (p.length + 1) [3] [0, 1, 2]
        [] p) = true ∧
    (vaddPathsAt (fnStore ⟨.int 32, .poison⟩) 21).all (fun p =>
      Kernel.pathStores Kernels.vadd.prog (fnStore ⟨.int 32, .poison⟩) (p.length + 1) [3] [] p) =
      false ∧
    Kernel.footOf Kernels.vadd.prog (fnStore ⟨.int 32, .poison⟩)
      (vaddPathsAt (fnStore ⟨.int 32, .poison⟩) 21) = none ∧
    (fnPoisonLd.stmtAt 21 9).map (fun s => (s.inst matches .load _ (.int 32) _ _) &&
      s.md.any (·.1 == "noundef")) = some true ∧
    ((vaddPathsAt fnPoisonLd 21).head?.bind (·[1]?)).map (fun (x : Nat × List Cond × Summary) =>
      x.2.2.nodes[9]? matches some (SNode.loadAfter 21 9 (.node 7) _)) = some true ∧
    (vaddPathsAt fnPoisonLd 21).map (fun p =>
      Kernel.pathObls Kernels.vadd.prog fnPoisonLd (p.length + 1) [3] [0, 1, 2] [] p) =
      [false, true] ∧
    (vaddPathsAt fnPoisonLd 21).all (fun p =>
      Kernel.pathStores Kernels.vadd.prog fnPoisonLd (p.length + 1) [3] [] p) = false ∧
    Kernel.footOf Kernels.vadd.prog fnPoisonLd (vaddPathsAt fnPoisonLd 21) = none := by
  decide +kernel

/-- **A store of a footprint scalar**: with its output store `store i32 %3` (the count, register
3), `Kernel.footOf` accepts vector_addition's paths, with its buffers (an `i32` is stored in 4
bytes, as a `float`). By evaluation. -/
theorem footOf_scalar_store :
    (Kernel.footOf Kernels.vadd.prog (fnStore ⟨.int 32, .loc 3⟩)
      (vaddPathsAt (fnStore ⟨.int 32, .loc 3⟩) 21)).map (·.bufs) = some vaddF.bufs := by
  decide +kernel

/-- **`Kernel.footOf_obls` at vector_addition**: every path passes `Kernel.pathObls` (each node
evaluates, each condition is defined, the effects run) and `Kernel.pathStores` (its store of
`%28`, the `fadd contract` of two loaded floats, is of a float) for the count, the scalar's
parameter (the footprint has no word) and a `noundef` integer one (`Kernel.defArgs`), and, for
`Kernel.pathObls`, the three buffers' parameters. -/
theorem vaddF_obls : ∀ p ∈ Kernels.vadd.paths,
    Kernel.pathObls Kernels.vadd.prog Kernels.vadd.fn_0 (p.length + 1) [3, 3] [0, 1, 2] [] p =
      true ∧
    Kernel.pathStores Kernels.vadd.prog Kernels.vadd.fn_0 (p.length + 1) [3, 3] [] p = true :=
  fun _ hp => by
    have h := Kernel.footOf_obls vaddF_of hp
    rw [vaddF_eq.2.1, vaddF_eq.1, (by decide +kernel : vaddF.words = [])] at h
    exact h

/-- **`Kernel.wordW_eval_free` at vector_addition's count**: `Kernel.wordW` reads register 3 (the
count `%3`, an `i32` parameter of `vaddF`'s scalars) at block 21 of the first path as a word of
width 32; so at every launch of `vaddF`'s launch test, thread number `n` below its thread count
and valuation `V` of the program, the kernel and thread `n`'s environment whose register of
each integer scalar parameter holds a word of its width, the count's value at block 21's entry
valuation, when it has one, is an `i32` word. -/
theorem vadd_count_word :
    Kernel.wordW Kernels.vadd.prog Kernels.vadd.fn_0 2 [3] 8 [vaddB21.2.2, vaddS4] (.reg 3) =
      some 32 ∧
    ∀ {L : Launch} {n : Nat} {V : Valuation} {x : Val}, vaddF.launch L = true →
      n < volume L.grid * volume L.block →
      (∀ r q w, Kernel.paramOf Kernels.vadd.fn_0 r = some q → [3].contains q = true →
        Kernels.vadd.fn_0.params[q]?.map (·.ty) = some (.int w) →
        ∃ b : BitVec w, V.regs r = some (.bits w b)) →
      V.ctx.prog = Kernels.vadd.prog → V.fn = Kernels.vadd.fn_0 → V.ctx.env = L.env n →
      (SVal.reg 3).eval (V.lastWith false 4 vaddS4 [vaddB21]).1
        (vals (V.lastWith false 4 vaddS4 [vaddB21]).1
          (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) = .ok x →
      ∃ b : BitVec 32, x = .bits 32 b := by
  refine ⟨by decide +kernel, fun hL hn hsc hP hF hE hx => ?_⟩
  have hw : Kernel.wordW Kernels.vadd.prog Kernels.vadd.fn_0 2 [3] 8
      (([(4, vaddD4, vaddS4), vaddB21]).map (·.2.2)).reverse (.reg 3) = some 32 := by
    decide +kernel
  exact Kernel.wordW_eval_free (fuel := 2) (ds := vaddD4) (sc := [3]) vaddF_of hL hn hsc hP hF hE
    8 vadd_path2_phi hw hx

/-- **`Kernel.total_eval` at a division by 4 and an `icmp` of the count**: at every valuation
`V` and node values whose register 3 holds an `i32` word `c`, `udiv i32 %3, 4` (with any flags)
has a value and `icmp slt i32 %3, 4` an `i1` word. -/
theorem udiv4_eval {V : Valuation} {vs : List (Except Fault Val)} {c : BitVec 32}
    (h : V.regs 3 = some (.bits 32 c)) (fl : IntFlags) :
    (∃ v, (SNode.bin .udiv fl 32 (.reg 3) (.int 32 4)).eval V vs = .ok v) ∧
    ∃ b, (SNode.icmp .slt 32 (.reg 3) (.int 32 4)).eval V vs = .ok (.bits 1 b) := by
  have ha : (SVal.reg 3).eval V vs = .ok (.bits 32 c) := by simp [SVal.eval, h, pure, Except.pure]
  have hb : (SVal.int 32 4).eval V vs = .ok (.bits 32 (BitVec.ofInt 32 4)) := rfl
  obtain ⟨hbin, hicmp, -⟩ := Kernel.total_eval ha hb
  exact ⟨hbin .udiv fl (by decide), hicmp .slt⟩

/-- **vector_addition's store keeps the data bytes** (`Mem.store_dataBytes` with
`Kernel.encode_word_data`): its output store is a `store float` (statement 8 of block 21), and a
store of a 32-bit word at `float`, in every address space, by every thread, at every pointer and
alignment, keeps the data bytes of every block. That the stored value `%28` is a word (an `fadd`
of two loaded floats, not `poison`) is not proved here. -/
theorem vadd_store_data :
    ((Kernels.vadd.fn_0.stmtAt 21 8).map fun s => s.inst matches .store _ ⟨.fp .float, _⟩ _ _) =
      some true ∧
    ∀ {m m' : Mem} {w : Who} {a : Nat} {p : Ptr} {al : Option Nat} {v : BitVec 32} {c size : Nat},
      m.store Kernels.vadd.prog.layout w a (.fp .float) (.bits 32 v) p al = .ok m' →
      m.DataBytes c size → m'.DataBytes c size :=
  ⟨by decide +kernel, fun h hm =>
    Mem.store_dataBytes (fun _ he => Kernel.encode_word_data (.inr ⟨_, rfl⟩) ⟨_, _, rfl⟩ he) h hm⟩

/-- **`Kernel.total_step` at vector_addition's block 21**: node 0 of block 21 of the first path
is the `trunc` to 32 bits of register 19 (the global index, an `i64` word by `Kernel.isGidx_eval`),
which `Kernel.total` accepts; so at every launch of `vaddF`'s launch test, thread number `n` below
its thread count and valuation `V` of the program, the kernel and thread `n`'s environment whose
register of each integer scalar parameter holds a word of its width, the `trunc` has a value at
block 21's entry valuation and node values when register 19 has one there. -/
theorem vadd_trunc_step :
    vaddB21.2.2.nodes[0]? = some (.cast .trunc 32 (.reg 19)) ∧
    ∀ {L : Launch} {n : Nat} {V : Valuation}, vaddF.launch L = true →
      n < volume L.grid * volume L.block →
      (∀ r q w, Kernel.paramOf Kernels.vadd.fn_0 r = some q → [3].contains q = true →
        Kernels.vadd.fn_0.params[q]?.map (·.ty) = some (.int w) →
        ∃ b : BitVec w, V.regs r = some (.bits w b)) →
      V.ctx.prog = Kernels.vadd.prog → V.fn = Kernels.vadd.fn_0 → V.ctx.env = L.env n →
      (∃ x, (SVal.reg 19).eval (V.lastWith false 4 vaddS4 [vaddB21]).1
        (vals (V.lastWith false 4 vaddS4 [vaddB21]).1
          (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) = .ok x) →
      ∃ v, (SNode.cast .trunc 32 (.reg 19)).eval (V.lastWith false 4 vaddS4 [vaddB21]).1
        (vals (V.lastWith false 4 vaddS4 [vaddB21]).1
          (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) = .ok v := by
  have h0 : vaddB21.2.2.nodes[0]? = some (.cast .trunc 32 (.reg 19)) := by decide +kernel
  refine ⟨h0, fun {L n V} hL hn hsc hP hF hE ⟨x, hx⟩ => ?_⟩
  have hj : (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes[0]? =
      some (.cast .trunc 32 (.reg 19)) := h0
  have ht : Kernel.total Kernels.vadd.prog Kernels.vadd.fn_0 2 [3]
      (([(4, vaddD4, vaddS4), vaddB21]).map (·.2.2)).reverse (.node 0) = true := by
    decide +kernel
  exact Kernel.total_step (fuel := 2) (ds := vaddD4) (sc := [3]) vaddF_of hL hn hsc hP hF hE
    vadd_path2_phi hj rfl ht fun y hy => by
      simp only [Kernel.totalOps, List.mem_singleton] at hy
      subst hy
      exact ⟨x, hx⟩

-- `vadd_trunc_vals` at 885abe4a (`Kernel.total_step_vals` at block 21's node 0, when register 19
-- has a value): `vadd_vals` gives it without the premise.
example :
    Kernel.ordered vaddB21.2.2 = true ∧
    ∀ {L : Launch} {n : Nat} {V : Valuation}, vaddF.launch L = true →
      n < volume L.grid * volume L.block →
      (∀ r q w, Kernel.paramOf Kernels.vadd.fn_0 r = some q → [3].contains q = true →
        Kernels.vadd.fn_0.params[q]?.map (·.ty) = some (.int w) →
        ∃ b : BitVec w, V.regs r = some (.bits w b)) →
      V.ctx.prog = Kernels.vadd.prog → V.fn = Kernels.vadd.fn_0 → V.ctx.env = L.env n →
      (∃ x, (SVal.reg 19).eval (V.lastWith false 4 vaddS4 [vaddB21]).1
        (vals (V.lastWith false 4 vaddS4 [vaddB21]).1
          (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes) = .ok x) →
      ∃ v, (vals (V.lastWith false 4 vaddS4 [vaddB21]).1
        (V.lastWith false 4 vaddS4 [vaddB21]).2.2.nodes)[0]? = some (.ok v) :=
  ⟨by decide +kernel, fun hL hn hsc hP hF hE _ =>
    (vadd_vals hL hn hsc hP hF hE).2 0 List.mem_cons_self⟩

-- The 8c7a9212 form, on the start's memory itself: it has its own blocks.
example {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (n : Nat) :
    (∀ j < vaddS4.nodes.length, ∃ v, (vals (Valuation.entry (c k) n g.mem f) vaddS4.nodes)[j]? =
      some (.ok v)) ∧
    ∀ d ∈ vaddD4, d.Holds (Valuation.entry (c k) n g.mem f)
      (vals (Valuation.entry (c k) n g.mem f) vaddS4.nodes) :=
  vadd_entry_holds hL hP h hk hf (fun _ _ e _ => e) n

/-- **layernorm's block `%73` after its `phi`s**: the block checker's summary (`summarize`) of
the block of `MojoProofTest.SymSeg.ln` (the bs128 row-wise layernorm) from position
`phiCount ln.fn_0 73`, its first statement after the head's `phi`s; its node 0 is the float
literal `1.0` of the `fadd contract float %82, 1.0` there (`litNodes`), and it exits by a branch,
not with `phi`s. -/
def lnS73 : Summary :=
  (summarize SymSeg.ln.prog SymSeg.ln.fn_0 73 (phiCount SymSeg.ln.fn_0 73)).get!

/-- **gemv_kernel's block `%6` from its `insertelement`**: the block checker's summary with the
`alloca` flag (`summarizeAt true`, the exit `SState.exitAt`) of the entry block `%6` of
`MojoProofTest.SymLane.gemv` from position 33, the statement
`insertelement <2 x i32> undef, i32 %30, i64 0`, to the block's end; its node 0 is the statement's
`undef` operand (`SNode.constAt 6 33 0`), and it exits by a branch, not with `phi`s. -/
def gemvS6 : Summary :=
  (summarizeAt true SymLane.gemv.prog SymLane.gemv.fn_0 6 33
    fun σ tm => σ.exitAt SymLane.gemv.fn_0 6 tm).get!

/-- layernorm's kernel (`MojoProofTest.SymSeg.ln`) with no `byval` attribute: its `byval` type,
whose `float` field is followed by four padding bytes, is not `Layout.dense`, so
`Kernel.footOf` refuses the kernel itself at every list of paths. -/
def lnFn : Func :=
  { SymSeg.ln.fn_0 with
    params := SymSeg.ln.fn_0.params.map fun p =>
      { p with attrs := p.attrs.filter fun | .ty "byval" _ => false | _ => true } }

/-- `Kernel.footOf` refuses layernorm's kernel at no paths (its `byval` type is not
`Layout.dense`). By evaluation. -/
theorem ln_no_foot : (Kernel.footOf SymSeg.ln.prog SymSeg.ln.fn_0 []).isNone = true := by
  decide +kernel

/-- **`Kernel.total_step` at a float literal of a real program's block**: for every launch `L`
of `lnFn` (layernorm's kernel with no `byval` attribute, whose blocks are layernorm's) that its
launch test (`Kernel.launchOf`) accepts, every thread number `n` below the thread count and every
valuation `V` of the program, `lnFn` and thread `n`'s environment, node 0 of `lnS73` is the
literal `1.0` and has its value at `V` and the block's node values. The footprint is that of no
paths (`Kernel.footOf` gives no buffer, no scalar, no map and the launch test `Kernel.launchOf …`
at `[]`), the path is that block alone, and the node's operands (`Kernel.totalOps`) are none. It
covers this one node of this one block, at `lnFn`, not at layernorm's kernel (`ln_no_foot`). -/
theorem ln_flit_step {L : Launch} {n : Nat}
    (hL : Kernel.launchOf SymSeg.ln.prog lnFn L = true)
    (hn : n < volume L.grid * volume L.block) {V : Valuation} (hP : V.ctx.prog = SymSeg.ln.prog)
    (hfn : V.fn = lnFn) (hE : V.ctx.env = L.env n) :
    lnS73.nodes[0]? = some (.flit .float (.dec false "1" "000000" 0)) ∧
    ∃ v, (SNode.flit .float (.dec false "1" "000000" 0)).eval V (vals V lnS73.nodes) = .ok v := by
  have hj : lnS73.nodes[0]? = some (.flit .float (.dec false "1" "000000" 0)) := by
    decide +kernel
  have hx : (match lnS73.exit with | .phi .. => true | _ => false) = false := by decide +kernel
  have hF : Kernel.footOf SymSeg.ln.prog lnFn [] =
      some { bufs := [], scalars := [], maps := [],
             launch := Kernel.launchOf SymSeg.ln.prog lnFn } := by
    have h : (!lnFn.params.all Kernel.byvalOne || !lnFn.byvalPlaced SymSeg.ln.prog.layout
        (lnFn.params.map fun _ => .undef) ||
        !(Kernel.fnStride lnFn).all (fun C => decide (C < 2 ^ 31))) = false := by decide +kernel
    refine Kernel.footOf_nil ?_
    unfold Kernel.footWith
    rw [h]
    refine (?_ : _ = some {
      bufs := [], scalars := [], maps := [],
      launch := fun L => true && Kernel.launchOf SymSeg.ln.prog lnFn L }).trans
      (by simp only [Bool.true_and])
    rfl
  refine ⟨hj, Kernel.total_step (paths := [])
    (F := { bufs := [], scalars := [], maps := [],
            launch := Kernel.launchOf SymSeg.ln.prog lnFn }) (fuel := 2) (sc := [])
    (l := 73) (ds := []) (S := lnS73) (ps := []) hF hL hn (fun _ _ _ _ h => by simp at h) hP hfn
    hE ?_ hj rfl (by decide +kernel) (by simp [Kernel.totalOps])⟩
  intro b hb x d e h
  obtain rfl := List.mem_singleton.1 hb
  dsimp only at h
  rw [h] at hx
  simp at hx

/-- `ln_flit_step`'s statement at layernorm's kernel itself (`SymSeg.ln.fn_0`): for every launch
`L` of it that `Kernel.launchOf` accepts, every thread number `n` below the thread count and every
valuation `V` of the program, the kernel and thread `n`'s environment, node 0 of `lnS73` is the
literal `1.0` and has its value at `V` and the block's node values. Not by `Kernel.total_step`
(`Kernel.footOf` refuses this kernel, `ln_no_foot`): a float literal's value
(`MojoProof.Sem.floatLit`) does not depend on `V`, so the premises are not used. By evaluation. -/
theorem ln_flit_val {L : Launch} {n : Nat}
    (_hL : Kernel.launchOf SymSeg.ln.prog SymSeg.ln.fn_0 L = true)
    (_hn : n < volume L.grid * volume L.block) {V : Valuation} (_hP : V.ctx.prog = SymSeg.ln.prog)
    (_hfn : V.fn = SymSeg.ln.fn_0) (_hE : V.ctx.env = L.env n) :
    lnS73.nodes[0]? = some (.flit .float (.dec false "1" "000000" 0)) ∧
    ∃ v, (SNode.flit .float (.dec false "1" "000000" 0)).eval V (vals V lnS73.nodes) = .ok v := by
  refine ⟨by decide +kernel, ?_⟩
  have h : (floatLit .float (.dec false "1" "000000" 0)).toBool = true := by decide +kernel
  show ∃ v, floatLit .float (.dec false "1" "000000" 0) = .ok v
  revert h
  cases floatLit .float (.dec false "1" "000000" 0) <;> simp [Except.toBool]

/-- **`Kernel.total_step` at a constant of a real program**: for every launch `L` of
gemv_kernel that its launch test (`Kernel.launchOf`) accepts, every thread number `n` below the
thread count and every valuation `V` of the program, the kernel and thread `n`'s environment,
node 0 of `gemvS6` is the `undef` operand of statement 33 of block `%6` (`SNode.constAt`) and has
its value at `V` and the block's node values (`undef` filled at `<2 x i32>`). The footprint is
that of no paths, as in `ln_flit_step`. It covers this one node of this one program; the
`zeroinitializer` case of `SNode.constAt` has no instance here. -/
theorem gemv_const_step {L : Launch} {n : Nat}
    (hL : Kernel.launchOf SymLane.gemv.prog SymLane.gemv.fn_0 L = true)
    (hn : n < volume L.grid * volume L.block) {V : Valuation}
    (hP : V.ctx.prog = SymLane.gemv.prog) (hfn : V.fn = SymLane.gemv.fn_0)
    (hE : V.ctx.env = L.env n) :
    gemvS6.nodes[0]? = some (.constAt 6 33 0) ∧
    ∃ v, (SNode.constAt 6 33 0).eval V (vals V gemvS6.nodes) = .ok v := by
  have hj : gemvS6.nodes[0]? = some (.constAt 6 33 0) := by decide +kernel
  have hx : (match gemvS6.exit with | .phi .. => true | _ => false) = false := by decide +kernel
  refine ⟨hj, Kernel.total_step (paths := [])
    (F := { bufs := [], scalars := [], maps := [],
            launch := Kernel.launchOf SymLane.gemv.prog SymLane.gemv.fn_0 }) (fuel := 2)
    (sc := [])
    (l := 6) (ds := []) (S := gemvS6) (ps := []) rfl hL hn (fun _ _ _ _ h => by simp at h) hP hfn
    hE ?_ hj rfl (by decide +kernel) (by simp [Kernel.totalOps])⟩
  intro b hb x d e h
  obtain rfl := List.mem_singleton.1 hb
  dsimp only at h
  rw [h] at hx
  simp at hx

end MojoProofTest.FootObl
