import MojoProof.Kernels.Vadd
import MojoProof.Kernels.FootOf
import MojoProof.Sym.PathTree

/-!
# A kernel `Kernel.footOf` refuses: vector_addition without its bounds check

The guards of `Kernel.safe_of_foot`'s premise `hG` (each thread's `PathGuard` along each path)
are false at a kernel whose loads fault past the buffers' ends, so a theorem giving them for
every footprint `Kernel.footOf` accepts must have premises that refuse such a kernel. Here
vector_addition's IR (tests/corpus/vadd/, the text `Kernels.vadd` is imported from) with its
bounds check removed: the branch `br i1 %20, label %21, label %30` on `i < n` replaced by
`br label %21`, so at a launch of more threads than elements the loads of block `%21` read past
the buffers' ends. The importer parses the edited text (no hand-written AST); the paths are
`kernelLoops`' from the block checker's summaries (`summarizeAt`), as `mojo_kernel` derives them.

* `vaddText`, `cut`: the IR file's text and the branch removed, which it has once.
* `textPaths`: the program, the kernel and its paths, of a text.
* The control: the unedited text's paths are `Kernels.vadd.paths`, and `Kernel.footOf` accepts
  them, with three buffers.
* The edit: the path checker accepts its paths (`coversEntryWith`, `noAlloca`, `pathTree`), and
  `Kernel.footOf` refuses them: their accesses (`Kernel.pathAccs`) have none, since block `%21`'s
  index has no `slt` bound by the count on the path. The refusal is `footOf`'s: the launch test
  `Kernel.launchOf` reads the launch only (a valid, one-dimensional launch), not the count, so it
  would not exclude a launch of more threads than elements.

Two summaries the block checker does not give, which `Kernel.footOf` refuses, each faulting at
every valuation of its kernel:
* `fnZ`, `zeroPaths`: block `%21`'s `store float` stores `i8`'s `zeroinitializer`, a constant
  node of a statement `%z = add i8 zeroinitializer, 0` (`footOf_zero_other`): `Kernel.zeroAt`
  takes a zero of the store's type only, so `Kernel.pathStores` refuses it; the zero is the
  8-bit word 0, which does not encode at `float` (`zero_other_fault`).
* `gepPaths`: the entry block's copy load through `%2` (statement 0, a `load`) with outgoing
  `%2` bound to a `getelementptr` node naming that statement, and a next block asking that `%2`
  evaluates (`footOf_gep_other`): `Kernel.total` compares an effect's pointer of the block that
  defines the node with the node itself (`Kernel.resolve`), not with the next block's register,
  so the obligation is refused; the node faults, its statement being no `getelementptr`
  (`gep_other_fault`).

A copy of another type than a struct:
* `qF`, `copy_float`: `Kernel.copyLoad` refuses the aligned whole `float` load of a parameter
  whose first `byval` is `float` and a later one `{ptr, i64}` (`Param.buffer` reads any `byval`,
  `Param.byval?` the first), which the check without its struct clause (`copyLoadOld`) accepts,
  so a float load is a buffer's element (`Kernel.copyLoad_struct`); it accepts vector_addition's
  `{ptr, i64}` copy's load.

Parameters whose `byval` attributes `Kernel.footOf` refuses (`Kernel.byvalOne`), on `retText`, a
one-block `ret void` kernel whose one parameter is replaced in Lean (the importer refuses both):
* `qF` (marked `byval` twice), `qI` (an `i32` marked `byval`) and `qS` (a pointer of space 1
  marked `byval` once): `Kernel.footOf` refuses the three at the block checker's one path, and
  `footOfOld`, its body without the check (a mutant), accepts them, with no buffer and no scalar;
  the pointer of the generic space marked `byval` once is accepted by both.
* `qF_no_pre`: at every kernel whose parameters are `[qF]`, no footprint's `Kernel.Foot.Pre`
  holds, at any layout, arguments and memory: the mutant's footprint has no caller.

The literal bound (`Kernel.guardConst`), on `introText`, gpu-intro's vector_addition (the text
`Kernels.vaddIntro` is imported from), whose entry block compares the global index with the
literal 1000 (`icmp slt i64 %17, 1000`) before truncating it to `i32` and sign-extending it;
`withLit c` replaces that literal by `c`. At each edit, `litCheck` gives `Kernel.guardConst` at
the access's truncation to 32 bits, at no truncation (`tw := none`, a mutant: the guard without
its truncation's bound), the mutant `guardConstOld` (no sign or bound check), and the extents of
`Kernel.footOf`'s buffers:
* 1000 (the control) and 2000 (a bound above 1000-float buffers): accepted, the extents the
  literal times 4 bytes, so `Kernel.Foot.Pre` asks buffers of that size
  (MojoProofTest/VaddIntro.lean: no caller with 1000-float buffers at 2000).
* `2 ^ 31` accepted (the edge) and `2 ^ 31 + 1` refused: the mutant without the truncation's
  bound accepts it, and at thread `2 ^ 31`, which the guard passes, the truncation and sign
  extension give the index `-2 ^ 31`, not the thread's cell (`trunc_wraps`).
* `-1`, `2 ^ 63` (at `i64` the signed `-2 ^ 63`) and `5000 - 2 ^ 64` (the word 5000) refused:
  the mutant reads 0, `2 ^ 63` and 0; at the last the guard passes threads 0 to 4999
  (`lit_wraps`), so the mutant's extent of no element is below the cells read.
* `untrunc c`: `withLit c` with the accesses indexed by the global index itself (no truncation):
  `2 ^ 61 - 1` accepted, with extents of `2 ^ 63 - 4` bytes, and `2 ^ 61` refused, its extent of
  `2 ^ 63` bytes at the sign bit (`Kernel.accOf`), though the guard accepts the literal.

A `byval` type with padding (`padText`, `{ ptr, i8, i32 }`): `Kernel.footOf` refuses it
(`Func.byvalPlaced`, `Layout.dense`), and the mutant `footOfOld` accepts it; `retText`'s dense
`{ ptr, i64 }` is accepted.
-/

namespace MojoProofTest.FootGuard

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels

/-- vector_addition's IR, the file `Kernels.vadd` is imported from. -/
def vaddText : String :=
  include_str "../tests/corpus/vadd/vadd_vector_addition_vector_addition6A6A_793e5fe36a195e73.nvptx.ll"

/-- The bounds check's branch, on `i < n` (`%20`), to the loads' block `%21` or the exit `%30`. -/
def cut : String := "br i1 %20, label %21, label %30"

/-- The program a text imports to, its first function, and that function's paths: the block
checker's summary of each block (`summarizeAt`, without `alloca`), and the paths from the entry
block to a `ret` that `kernelLoops` gives with no loop header, each block with its label, the
conditions its summary records and its summary. `none` if the text does not import, has no
function, a block is outside the checker's fragment or `kernelLoops` refuses. -/
def textPaths (text : String) :
    Option (Program × Func × List (List (Nat × List Cond × Summary))) := do
  let .ok P := importBytes text.toUTF8 | none
  let fn ← P.module.funcs[0]?
  let sums ← fn.blocks.toList.mapM fun b =>
    summarizeAt false P fn b.label (phiCount fn b.label) (fun σ tm => σ.exitAt fn b.label tm)
  let sums := sums.toArray
  let .ok (ps, _, _) := kernelLoops fn (sums.map Summary.exit) [] | none
  some (P, fn, ps.map fun p => p.map fun i =>
    ((fn.blocks.getD i default).label, (sums.getD i default).obls, sums.getD i default))

#guard (vaddText.splitOn cut).length == 2

-- The control: the text's paths are `Kernels.vadd.paths`, and `footOf` accepts them.
#guard match textPaths vaddText with
  | some (P, fn, ps) => ps == Kernels.vadd.paths && (Kernel.footOf P fn ps).any (·.bufs.length == 3)
  | none => false

-- The edit: the path checker accepts its paths, and `footOf` refuses them at their accesses.
#guard match textPaths (vaddText.replace cut "br label %21") with
  | some (P, fn, ps) =>
    coversEntryWith false P fn ps && noAlloca ps && pathTree ps && ps.length == 1 &&
      (ps.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] [] p).isNone &&
      (Kernel.footOf P fn ps).isNone
  | none => false

/-- **`Kernel.footOf` accepts vector_addition's paths.** By evaluation. -/
theorem vadd_foot_some :
    (Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 Kernels.vadd.paths).isSome = true := by
  decide +kernel

/-- `%z = add i8 zeroinitializer, 0`: operand 0 is `i8`'s zero. -/
def zSt : Stmt :=
  { res := some Kernels.vadd.fn_0.names.size, inst := .bin .add default (.int 8) .zero (.int 0) }

/-- vector_addition with `zSt` after block `%21`'s statements, its statement 9 (a mutant). -/
def fnZ : Func :=
  { Kernels.vadd.fn_0 with
    names := Kernels.vadd.fn_0.names.push "z"
    blocks := Kernels.vadd.fn_0.blocks.modify 1 fun b => { b with stmts := b.stmts.push zSt } }

/-- A store effect with its value node `j`; every other effect as it is. -/
def storeOf (j : Nat) : SEff → SEff
  | .store lbl pc _ p => .store lbl pc (.node j) p
  | e => e

/-- A `.mem` obligation of the effects `effs`; every other obligation as it is. -/
def memOf (effs : List SEff) : Cond → Cond
  | .mem _ => .mem effs
  | o => o

/-- A summary with one more node, `SNode.constAt 21 9 0` (`zSt`'s `i8` zero), the value of each
of its stores, and its `.mem` obligation of the effects so changed. -/
def zeroSum (S : Summary) : Summary :=
  ⟨S.nodes ++ [.constAt 21 9 0], S.regs, S.effs.map (storeOf S.nodes.length),
    S.obls.map (memOf (S.effs.map (storeOf S.nodes.length))), S.exit, S.len⟩

/-- vector_addition's paths with block `%21`'s summary and conditions `zeroSum`'s. -/
def zeroPaths : List (List (Nat × List Cond × Summary)) :=
  Kernels.vadd.paths.map fun p => p.map fun (l, ds, S) =>
    if l = 21 then (l, (zeroSum S).obls, zeroSum S) else (l, ds, S)

/-- **No store of a zero of another type**: at `fnZ` and `zeroPaths`, `Kernel.zeroAt` refuses
operand 0 of block `%21`'s statement 9 (`i8`'s zero) as a `float`'s, `Kernel.pathStores`
refuses the path through block `%21`, and `Kernel.footOf` refuses the paths, whose accesses
(`Kernel.pathAccs`) and obligations (`Kernel.pathObls`) pass. By evaluation. -/
theorem footOf_zero_other :
    Kernel.zeroAt Kernels.vadd.prog fnZ (.fp .float) 21 9 0 = false ∧
    (zeroPaths.mapM fun p =>
      Kernel.pathAccs Kernels.vadd.prog fnZ (p.length + 1) [] [] [] p).isSome ∧
    zeroPaths.all (fun p => Kernel.pathObls Kernels.vadd.prog fnZ (p.length + 1) [3] [0, 1, 2] []
      p) ∧
    !zeroPaths.all (fun p => Kernel.pathStores Kernels.vadd.prog fnZ (p.length + 1) [3] [] p) ∧
    Kernel.footOf Kernels.vadd.prog fnZ zeroPaths = none := by
  decide +kernel

/-- **That store faults**, at every valuation of `fnZ` in vector_addition's program: the node
`SNode.constAt 21 9 0` is the 8-bit word 0, and a store of it at `float` fails at every memory,
thread, pointer and alignment (`Layout.encode` refuses an 8-bit word at a 32-bit type). -/
theorem zero_other_fault (V : Valuation) (vs : List (Except Fault Val))
    (hp : V.ctx.prog = Kernels.vadd.prog) (hf : V.fn = fnZ) :
    (SNode.constAt 21 9 0).eval V vs = .ok (.bits 8 0) ∧
    ∀ (m : Mem) (w : Who) (p : Ptr) (al : Option Nat),
      (m.store Kernels.vadd.prog.layout w 0 (.fp .float) (.bits 8 0) p al matches .error _) := by
  have h8 : ¬ (8 = FloatTy.float.fmt.bitWidth) := by decide
  refine ⟨?_, fun m w p al => ?_⟩
  · simp only [SNode.eval, SNode.evalMore, Valuation.stmt, hf, hp]
    rw [show fnZ.stmtAt 21 9 = some zSt from rfl]
    simp [zSt, Inst.operands, Layout.zero]; rfl
  · simp [Mem.store, Layout.encode, h8]; rfl

/-- The entry block's summary: the copy load through `%2` (statement 0), and outgoing `%2` a
`getelementptr` node naming statement 0, which is that `load`. -/
def gepS1 : Summary :=
  { nodes := [.load 4 0 (.reg 2), .gep 4 0 (.reg 2) (.int 64 0)], regs := [(2, .node 1)],
    effs := [.load 4 0 (.reg 2)], obls := [.mem [.load 4 0 (.reg 2)]], exit := .br 31, len := 1 }

/-- The next block's summary: it asks that `%2` evaluates. -/
def gepS2 : Summary :=
  { nodes := [], regs := [], effs := [], obls := [.ok (.reg 2)], exit := .ret, len := 0 }

/-- One path, the entry block then block `%31`, of `gepS1` and `gepS2`. -/
def gepPaths : List (List (Nat × List Cond × Summary)) :=
  [[(4, gepS1.obls, gepS1), (31, gepS2.obls, gepS2)]]

/-- **No `getelementptr` read across blocks against another block's pointer**: at
vector_addition's kernel and `gepPaths`, `Kernel.total` refuses `%2` in block `%31` (it resolves
to node 1 of the entry block, which no effect of that block has as its pointer: the load's is
`%2` of the path's start), and so does `Kernel.gepOk`, at every parameter list (the node's
statement is a `load`, not a `getelementptr`: `Kernel.gepSpace`), so `Kernel.pathObls` refuses
the path and `Kernel.footOf` refuses it. By evaluation. -/
theorem footOf_gep_other :
    Kernel.total Kernels.vadd.prog Kernels.vadd.fn_0 3 [] [gepS2, gepS1] (.reg 2) = false ∧
    Kernel.gepSpace Kernels.vadd.fn_0 4 0 = false ∧
    !gepPaths.all (fun p => Kernel.pathObls Kernels.vadd.prog Kernels.vadd.fn_0 (p.length + 1)
      [] [] [] p) ∧
    Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 gepPaths = none := by
  decide +kernel

/-- **That node faults**, at every valuation of vector_addition's kernel: a `getelementptr` node
naming the entry block's statement 0, a `load`, is an error whatever its operands. -/
theorem gep_other_fault (V : Valuation) (vs : List (Except Fault Val))
    (hf : V.fn = Kernels.vadd.fn_0) (b i : SVal) :
    ((SNode.gep 4 0 b i).eval V vs matches .error _) := by
  simp only [SNode.eval, Valuation.stmt, hf]
  rfl

/-- A parameter `byval(float)` first and `byval({ptr, i64})` second: `Param.buffer` holds (some
`byval` is a buffer struct) and `Param.byval?` is `float` (the first). -/
def qF : Param := ⟨.ptr 0, [.flag "noundef", .ty "byval" (.fp .float),
  .ty "byval" (.struct [.ptr 0, .int 64])], some 0⟩

/-- `Kernel.copyLoad` without its clause that the copy's type is a struct (a mutant). -/
def copyLoadOld (l : Layout) (q : Param) (t : Ty) (sp : Nat) (al : Option Nat)
    (md : List (String × Nat)) : Bool :=
  sp == 0 && !md.any (·.1 == "noundef") && q.buffer && match q.byval?, al with
    | some T, some a => decide (t = T) && l.align T % a == 0
    | _, _ => false

/-- **A copy is of a struct**: `Kernel.copyLoad` refuses the aligned whole `float` load of the
copy `qF` (first `byval` a `float`), which `copyLoadOld` accepts; it accepts the aligned whole
load of a `byval({ptr, i64})` copy, vector_addition's. By evaluation. -/
theorem copy_float :
    Kernel.copyLoad Kernels.vadd.prog.layout qF (.fp .float) 0 (some 4) [] = false ∧
    copyLoadOld Kernels.vadd.prog.layout qF (.fp .float) 0 (some 4) [] = true ∧
    Kernel.copyLoad Kernels.vadd.prog.layout ⟨.ptr 0, [.flag "noundef", .flag "nonnull",
      .ty "byval" (.struct [.ptr 0, .int 64])], some 0⟩ (.struct [.ptr 0, .int 64]) 0 (some 8)
      [] = true := by
  decide +kernel

/-- A kernel of one block, `ret void`, with one parameter, a pointer marked `byval({ ptr, i64 })`
once, which the importer accepts; `qF` and `qI` replace its parameter in Lean (the importer refuses
both). -/
def retText : String := Target.nvptx.layoutLine ++
  "define ptx_kernel void @k(ptr noundef byval({ ptr, i64 }) %0) {\n  ret void\n}\n"

/-- An `i32` parameter marked `byval(i32)`: `byval` on a non-pointer. -/
def qI : Param := ⟨.int 32, [.ty "byval" (.int 32)], some 0⟩

/-- A pointer of address space 1 marked `byval({ptr, i64})` once: `byval` on a pointer of another
space than the generic one, which the start's argument check (`argOk`) refuses at every argument.
-/
def qS : Param := ⟨.ptr 1, [.flag "noundef", .ty "byval" (.struct [.ptr 0, .int 64])], some 0⟩

/-- `Kernel.footWith` at no map without its check of the parameters' `byval` attributes
(`Kernel.byvalOne`): its body before that check (a mutant). -/
def footOfOld (P : Program) (fn : Func) (paths : List (List (Nat × List Cond × Summary))) :
    Option Kernel.Foot :=
  match paths.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] [] p with
  | none => none
  | some accs =>
    match accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] with
    | none => none
    | some bufs =>
      if !(bufs.all fun e => !e.writes || Kernel.guardExt e.extent) ||
          !(bufs.all fun e => e.extent.fits P.layout e.space) then none else
      let s₀ := (accs.flatten.filterMap (·.2)).eraseDups
      let s₁ := s₀ ++ Kernel.bitScalars fn paths s₀ bufs
      let scalars := s₁ ++ Kernel.prodScalars fn bufs s₁
      let words := (Kernel.bitWords fn paths s₀).filter fun qw => !scalars.any (·.param == qw.1)
      let sc := scalars.map (·.param) ++ words.map (·.1) ++ Kernel.defArgs fn
      if (bufs.all fun e => e.xor.all fun q => scalars.any (·.param == q)) &&
          (bufs.all fun e => !(e.inv && e.writes)) &&
          (scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) &&
          (paths.all fun p => Kernel.pathConds P fn (p.length + 1) sc [] p) &&
          paths.all fun p => Kernel.pathObls P fn (p.length + 1) sc (bufs.map (·.param)) [] p &&
            Kernel.pathStores P fn (p.length + 1) sc [] p then
        some { bufs, scalars, maps := [], words,
               launch := fun L =>
                 (!(bufs.any fun e => e.writes && Kernel.unitExt e.extent &&
                     paths.any fun p => Kernel.pathBase P.layout fn (p.length + 1) e.param [] p) ||
                   volume L.grid * volume L.block == 1) && Kernel.launchOf P fn L }
      else none

-- The mutant is `Kernel.footWith` at no map without the checks: the checks, then the mutant's
-- body. At the `ret void` kernel below `Kernel.footOf` is `Kernel.footWith` at no map: it has no
-- load, so `Kernel.mapBufs` is empty and `Kernel.footMaps` is `[[]]`.
example (P : Program) (fn : Func) (paths : List (List (Nat × List Cond × Summary))) :
    Kernel.footWith P fn [] paths =
      if !fn.params.all Kernel.byvalOne ||
          !fn.byvalPlaced P.layout (fn.params.map fun _ => .undef) ||
          !(Kernel.fnStride fn).all (fun C => decide (C < 2 ^ 31))
      then none else footOfOld P fn paths := rfl

-- A parameter marked `byval` twice (`qF`), an `i32` marked `byval` (`qI`) or a pointer of space 1
-- marked `byval` once (`qS`), on the one-block `ret void` kernel with the block checker's one
-- path: `Kernel.footOf` refuses the three, and the mutant accepts them (with no buffer and no
-- scalar); the pointer of the generic space marked `byval` once is accepted by both.
#guard match textPaths retText with
  | some (P, fn, ps) => ps.length == 1 && fn.params.length == 1 &&
    (Kernel.footOf P fn ps).isSome && (footOfOld P fn ps).isSome &&
    (Kernel.footOf P { fn with params := [qF] } ps).isNone &&
    (footOfOld P { fn with params := [qF] } ps).any (fun F => F.bufs.isEmpty && F.scalars.isEmpty)
      && (Kernel.footOf P { fn with params := [qI] } ps).isNone &&
    (footOfOld P { fn with params := [qI] } ps).any (fun F => F.bufs.isEmpty && F.scalars.isEmpty)
      && (Kernel.footOf P { fn with params := [qS] } ps).isNone &&
    (footOfOld P { fn with params := [qS] } ps).any (fun F => F.bufs.isEmpty && F.scalars.isEmpty)
  | none => false

/-- **No caller meets a footprint at a parameter marked `byval(float)` and `byval({ptr, i64})`**:
for every kernel `fn` whose parameters are `[qF]`, footprint `F`, layout, arguments and memory,
`F.Pre` is false: its field `byval` asks the one argument to decode back from bytes at `float`,
which gives a word, `undef` or `poison` (`Layout.scalarOf`), and at the struct, which gives an
aggregate (`Layout.decode`). So the footprint the mutant `footOfOld` gives at `qF` (above) has
no caller, and a theorem from it holds vacuously. -/
theorem qF_no_pre {fn : Func} (h : fn.params = [qF]) (F : Kernel.Foot) (l : Layout)
    (args : List Val) (m : Mem) : ¬ F.Pre fn l args m := by
  intro hP
  have ha := hP.arity
  rw [h] at ha
  match args, ha with
  | [v], _ =>
    have hq : (qF, v) ∈ fn.params.zip [v] := by simp [h]
    obtain ⟨bs, -, hd⟩ := hP.byval qF v hq (.fp .float) (by simp [qF])
    obtain ⟨bs', -, hd'⟩ := hP.byval qF v hq (.struct [.ptr 0, .int 64]) (by simp [qF])
    simp only [Layout.decode] at hd hd'
    obtain ⟨vs, -, rfl⟩ := Option.map_eq_some_iff.1 hd'
    unfold Layout.scalarOf at hd
    split_ifs at hd <;> simp at hd
    obtain ⟨n, -, hn⟩ := hd
    split_ifs at hn

/-- gpu-intro's vector_addition's IR, the file `Kernels.vaddIntro` is imported from. -/
def introText : String :=
  include_str "../tests/sweep/483e1348/vector_addition_vector_addition_vector_addition6A6A_4343bce2f2bfb847.nvptx.ll"

/-- The entry block's compare of the global index with the literal 1000. -/
def cmp : String := "icmp slt i64 %17, 1000"

#guard (introText.splitOn cmp).length == 2

/-- `introText` with the literal 1000 replaced by the decimal literal `c`. -/
def withLit (c : String) : String := introText.replace cmp ("icmp slt i64 %17, " ++ c)

/-- `Kernel.guardConst` without its checks of the literal's sign and bound (a mutant): the number
`i.toNat` of every literal `i` the guard, an `icmp slt` taken as true, compares a value of key `k`
with. -/
def guardConstOld (fuel : Nat) (k : Nat ⊕ (Nat × SVal)) (g : List Summary × SVal × Bool) :
    Option Nat :=
  match Kernel.nodeOf fuel g.1 g.2.1 with
  | some (ctx₁, .icmp .slt _ x (.int _ i)) =>
    if g.2.2 = true ∧ Kernel.keyOf fuel ctx₁ x = some k then some i.toNat else none
  | _ => none

/-- At a text's first path, the entry block's guard before the second block (`Kernel.guardsTo`)
and the key of the value it compares (`icmp slt x c`, `Kernel.keyOf` of `x`), at the path's fuel:
`Kernel.guardConst` at a truncation to 32 bits and at none, `guardConstOld`, and the extents of
`Kernel.footOf`'s buffers. -/
def litCheck (text : String) :
    Option (Option Nat × Option Nat × Option Nat × Option (List Kernel.Extent)) := do
  let (P, fn, ps) ← textPaths text
  let p ← ps.head?
  let x ← p[0]?
  let y ← p[1]?
  let g ← (Kernel.guardsTo [] [] y.1 [x]).head?
  let fuel := p.length + 1
  let k ← match Kernel.nodeOf fuel g.1 g.2.1 with
    | some (ctx₁, .icmp .slt _ v _) => Kernel.keyOf fuel ctx₁ v
    | _ => none
  return (Kernel.guardConst fuel (some 32) k g, Kernel.guardConst fuel none k g,
    guardConstOld fuel k g, (Kernel.footOf P fn ps).map (·.bufs.map (·.extent)))

/-- Three buffers' extents, the literal `c` times 4 bytes. -/
def ext3 (c : Nat) : List Kernel.Extent := List.replicate 3 (.mul (.const c) (.const 4))

-- The control, a bound above 1000-float buffers, and the truncation's edge: accepted.
#guard litCheck introText == some (some 1000, some 1000, some 1000, some (ext3 1000))
#guard litCheck (withLit "2000") == some (some 2000, some 2000, some 2000, some (ext3 2000))
#guard litCheck (withLit "2147483648") ==
  some (some (2 ^ 31), some (2 ^ 31), some (2 ^ 31), some (ext3 (2 ^ 31)))
-- A literal the truncation does not give back: refused; the guard without the truncation's
-- bound and the mutant accept it.
#guard litCheck (withLit "2147483649") == some (none, some (2 ^ 31 + 1), some (2 ^ 31 + 1), none)
-- A negative literal, one at the sign bit and a wrapped one (the word 5000): refused; the
-- mutant reads 0, `2 ^ 63` and 0.
#guard litCheck (withLit "-1") == some (none, none, some 0, none)
#guard litCheck (withLit "9223372036854775808") == some (none, none, some (2 ^ 63), none)
#guard litCheck (withLit "-18446744073709546616") == some (none, none, some 0, none)

/-- `withLit c` with the three `getelementptr`s indexed by the global index `%17` itself, not by
the sign extension `%21` of its truncation to `i32`: the accesses have no truncation. -/
def untrunc (c : String) : String :=
  ((withLit c).replace "%9, i64 %21" "%9, i64 %17" |>.replace "%7, i64 %21" "%7, i64 %17")
    |>.replace "%5, i64 %21" "%5, i64 %17"

#guard (introText.splitOn ", i64 %21").length == 4
#guard ((untrunc "1000").splitOn ", i64 %17").length == 4

-- Untruncated: the control is accepted; the literal `2 ^ 61 - 1` (an extent of `2 ^ 63 - 4`
-- bytes) is accepted with that extent; `2 ^ 61` (an extent of `2 ^ 63` bytes, the sign bit
-- `Kernel.Foot.Pre`'s field `nowrap` bounds every extent by) is refused, though the guard
-- without a truncation (`tw := none`) accepts the literal.
#guard litCheck (untrunc "1000") == some (some 1000, some 1000, some 1000, some (ext3 1000))
#guard litCheck (untrunc "2305843009213693951") ==
  some (none, some (2 ^ 61 - 1), some (2 ^ 61 - 1), some (ext3 (2 ^ 61 - 1)))
#guard litCheck (untrunc "2305843009213693952") ==
  some (none, some (2 ^ 61), some (2 ^ 61), none)

/-- `retText` with its parameter's `byval` type `{ ptr, i8, i32 }`, which has three padding
bytes after its `i8` at the default layout. -/
def padText : String := Target.nvptx.layoutLine ++
  "define ptx_kernel void @k(ptr noundef byval({ ptr, i8, i32 }) %0) {\n  ret void\n}\n"

-- A `byval` type with padding: the importer accepts it and its parameter passes
-- `Kernel.byvalOne`, but its type is not `Layout.dense`, so `Func.byvalPlaced` fails at every
-- argument and `Kernel.footOf` refuses it; `footOfOld` (no check of the parameters) accepts it.
-- The dense neighbour `{ ptr, i64 }` (`retText`) is accepted.
#guard match textPaths padText with
  | some (P, fn, ps) => fn.params.all Kernel.byvalOne &&
    !P.layout.dense (.struct [.ptr 0, .int 8, .int 32]) &&
    !fn.byvalPlaced P.layout [.undef] && (Kernel.footOf P fn ps).isNone &&
    (footOfOld P fn ps).isSome
  | none => false
#guard match textPaths retText with
  | some (P, fn, ps) => P.layout.dense (.struct [.ptr 0, .int 64]) &&
    fn.byvalPlaced P.layout [.undef] && (Kernel.footOf P fn ps).isSome
  | none => false

/-- **The truncation does not give back an index at `2 ^ 31`**: the guard `icmp slt` against the
literal `2 ^ 31 + 1` passes the index `2 ^ 31`, whose truncation to 32 bits sign-extended to 64
is `-2 ^ 31`. By evaluation. -/
theorem trunc_wraps : (BitVec.ofNat 64 (2 ^ 31)).slt (BitVec.ofInt 64 (2 ^ 31 + 1)) = true ∧
    ((BitVec.ofNat 64 (2 ^ 31)).setWidth 32).signExtend 64 = BitVec.ofInt 64 (-2 ^ 31) := by
  decide

/-- **A wrapped literal**: `5000 - 2 ^ 64` at 64 bits is the word 5000, and the guard against it
passes the index 4999. By evaluation. -/
theorem lit_wraps : BitVec.ofInt 64 (-18446744073709546616) = BitVec.ofNat 64 5000 ∧
    (BitVec.ofNat 64 4999).slt (BitVec.ofInt 64 (-18446744073709546616)) = true := by
  decide

end MojoProofTest.FootGuard
