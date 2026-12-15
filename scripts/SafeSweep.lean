import MojoProof.LLVM.Import
import MojoProof.Sym.Info
import MojoProof.Sym.KernelCmd
import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.SafeRun

/-!
# The automation attempt of the breadth sweep (docs/proofs/safe.md)

`lake env lean --run scripts/SafeSweep.lean <state> <files> <revision>` reads `<state>/kept.tsv`
(written by `scripts/safe_sweep.py keep`: a header, then `file, source, function, kernel, sha256,
arch`) and, for each of its rows (a per-kernel `.nvptx.ll` file under the directory `<files>` and
its `kernel`, the entry: the kernel's name in the file), runs the steps of the spec-free attempt
at that kernel up to the first that fails (`attempt`), and writes `<state>/attempts.tsv` (`file,
sha256, kernel, revision, outcome, reason`: the digest of the bytes attempted, the kernel
attempted and the checker revision `<revision>`, which `scripts/safe_sweep.py revision` prints: a
digest of this script and the repository modules it imports), which `scripts/safe_sweep.py table`
reads. Each file is **read once** (`attemptAll`): its bytes are hashed, compared with kept.tsv's
digest and, when equal, attempted, those same bytes; when a kept file's bytes have another digest
than kept.tsv records, or the importer accepts them and the kept kernel is none of their
`ptx_kernel` functions, the step refuses and writes no attempts.tsv (a shard's file is cut back
to its header at the first such file, so it has no row to merge), so the keep step runs again
before any attempt. An attempt is keyed by
(digest, kernel, revision): a kept row whose digest and kernel have a row at `<revision>` in an
existing `<state>/attempts.tsv` is not attempted again (`reusable`), so the step resumes after a
new compile and keep; a row at another revision, digest or kernel is kept in the file and not
reused, so a change to the importer or the block checker, or a new keep of a changed file,
attempts it again. Rows of the older formats (five columns, no kernel; three) are dropped. With a
fifth argument `<i>/<k>` it attempts only the kept rows at the indices `i` modulo `k` and writes
their new rows to `<state>/attempts.<i>.tsv`, each as its attempt completes
(`scripts/safe_sweep.py attempt` starts the `k` processes and merges them). The count it prints
names the revision and the tree (`tree`, `git rev-parse HEAD`). The steps:

1. the importer, as `mojo_import` runs it (`MojoProof.LLVM.parse`, its expansions
   `MojoProof.LLVM.Module.expand`, then `MojoProof.LLVM.Module.check` at the file's SHA-256): on
   its error, `importer refusal` with its message;
2. the kept kernel (a `ptx_kernel` function of the program by its name, else the step refuses),
   block by block, from after each block's `phi`s (`MojoProof.Sym.phiCount`): a block with no
   collective call by the block checker with both flags (`MojoProof.Sym.summarizeAt true`, with
   `fmul contract`); a block with one by the segment checker at its collective calls
   (`MojoProof.Sym.pieceStops` with the `alloca` flag, the barrier and the shuffles, which
   `SState.waitAt` takes), `MojoProof.Sym.summarizePieces` with the `alloca` flag and without
   `fmul contract` (it has no contract flag), whose segments `Piece.through` runs a thread
   through for every program; a call of a function the module defines (with blocks) is a stop
   too (`SState.callOf`, `summarizeCall`, MojoProof/Sym/CallSeg.lean), and its callee is checked
   once per kernel (`calleeRefusal`): every block of it by the block checker at both flags off
   and every path of it from its first block to `ret void` by the path checker
   (`coversPathWith false`), the paths along which `Piece.throughTo` runs the callee and returns.
   At the first block refused, `automation failure` with `outside the fragment: <opcode>:` and
   the block and statement (`MojoProof.Sym.refusalAt`, `MojoProof.Sym.refusedText`); in a block
   with collective calls the statement is the first that the block checker refuses in the first
   segment refused (`piecesRefusal`), with `in a segment between collective calls`, or the call
   that ends it, with `a collective call the segment checker refuses (SState.waitAt)`; in a
   block with a call of a defined function, `in a segment between calls` or `a call the segment
   checker refuses (SState.waitAt, SState.callOf)`; at a callee refused, `outside the fragment:
   callee:` with the call and why the callee is refused;
3. the branches between the summaries' exits (`MojoProof.Sym.Exit.succs`), depth first from the
   entry block: at a branch back to a block on the current path (`backEdge`, the header of a
   loop), the walk mode (`walkMode`), as `mojo_safe … contract walk F` runs it
   (MojoProof/Kernels/SafeCmd.lean): each block's summary with `fmul contract` on and the
   `alloca` flag off (`MojoProof.Sym.summarizeAt false … true`, from after its `phi`s; at a block
   refused there, `a loop at block <label>; the walk mode summarizes with fmul contract on and
   alloca off: block <label> is outside the fragment at statement <i>: <statement>`, the first
   statement there that the block checker with those flags refuses, `MojoProof.Sym.refusalAt
   false true`, or `at the terminator: …`), then the table check `MojoProof.Sym.coversTable
   true` on these summaries, evaluated (the block checker's own summaries, so it is true when
   every block has one; `mojo_safe` proves it by `decide +kernel`): when it is false, `…; the
   walk mode: the table check refuses`; when it is true, `automation failure` with `a loop at
   block <label>; the walk mode applies`: `Kernel.safe_of_walks` at that table is
   `MojoProof.Sem.Kernel.Safe` at the admission `Kernel.admitsWalk true … F` for every fuel `F`,
   launch, arguments and memory whose pointer bytes are known, with no loop invariant. The rule
   for the fuel: none is chosen. The theorem holds at every fuel, and a fuel matters only to the
   admission, which is decided by running the walks at one launch, arguments, memory, choice
   and oracle (a loop's trips are the arguments' and the launch's, as the naive matmul's `K`);
   the attempt chooses none of them, so the outcome is not `proved`;
4. without a loop, the spec-free mode, as `mojo_safe` runs it (MojoProof/Kernels/SafeCmd.lean,
   `mode`): the parameter clauses from the function (`MojoProof.Sym.clausesFor`; on its error,
   `automation failure` with `the mode: <error>`), each block's summary with both flags off
   (`MojoProof.Sym.summarizeAt false`, as `mojo_kernel` without `fmul contract` and `alloca`;
   at a block refused there, `the mode: block <label> needs fmul contract or alloca`), the
   paths from the entry block to `ret` (`MojoProof.Sym.kernelSegs`), and `coversEntry` on them,
   evaluated: when it is false, `the mode: the path checker does not accept the paths`; when it
   is true, `automation failure` with `the mode applies`: `Kernel.safe_of_admits` at that
   `coversEntry` is `MojoProof.Sem.Kernel.Safe` at the admission `Kernel.Admits` for every
   launch, arguments and memory, but the attempt chooses no launch, arguments or memory at which
   the admission holds (the witness), so the outcome is not `proved`.

The witness of a row of step 4's `the mode applies` is the test's own launch, and a later step
reads it, not this one (`scripts/safe_sweep.py witness`, scripts/sweep_witness.py's docstring:
the `enqueue_function` of the kernel in the test or its library launcher, its grid, block,
buffers and integers at the test's values, written to `<state>/witness.tsv`; a value it cannot
evaluate is `unresolved: <the expression> (<why>)`). With `--theorems <state> <files>` this script
writes each witness's theorem (`theoremsAll`, `theoremOf`), generated, not written by hand: the
importer's own parse of the file gives the kernel's parameter types, from which `argsText`
builds the arguments (a buffer at a `byval` struct of a pointer and `i64`s is the pointer to its
block and its layout's runtime dimensions; at a pointer, the pointer; an integer at an `iN`, that
integer), and the memory is `Witness.mem` of the buffers, `w`-byte zero cells, the buffers the
kernel only reads read-only when `Kernel.footOf` gives a footprint (`readOnly`), with its premises
`Witness.mem_bytesIn` and `Witness.mem_free` (MojoProof/Kernels/Witness.lean, for every list of
buffers and flags); the theorem is `mojo_safe <name> := P fn at (launch2 …) args mem
Kernel.SepChoice (fun _ _ => 0) …`, whose footprint route (`Kernel.footRoute` passes: the
footprint's family at that launch, no thread run) or else admission `mojo_safe` decides by
`decide +kernel`, with `#print axioms`
pinned to `propext`, `Classical.choice` and `Quot.sound`, after an `example` that pins the
imported program's digest to the kept file's (`rfl`), and a comment that says where the launch
came from (`Origin`). The witness step checks each written
file by `lake env lean` (through its wrapper, under its time limit), and the row is `proved` only
when that check ends with no error and prints the file's completion record (`completion`), the
theorem's text kept by its digest (`theorems/`, proofs.tsv, which `scripts/safe_sweep.py table`
reads). A proved theorem is the kernel safe at the test's geometry and sizes with zero-filled
memory, not at the test's data. The cases and their reasons: proved (`the witness's theorem
checked by Lean at the test's geometry and sizes, zero-filled memory`); the witness unresolved
(`the witness: unresolved: …`, no theorem); a witness that does not fit the kernel's parameters
or a launch with a third dimension (`the witness: argument i … does not match parameter i …`, no
theorem); the admission false at the witness (`the witness: mojo_safe: the admission does not
hold at …`, `Kernel.firstFail`'s obligation); the check over the time limit (`the witness
(<sizes>): the check did not end within <limit> s`) or ended by the memory cap's kill (`… was
ended by a signal …`), each with the sizes; a check whose log holds no completion record, or
whose wrapper failed, is not credited.

A kernel with a collective call whose blocks all pass step 2 goes to neither mode but to the run
mode: the outcome is `automation failure` with `collective calls (…) in <n> blocks`, the callees
with their numbers of calls, then its calls of defined functions with theirs when it has any,
after `a loop at block <label>; ` when it has a loop, and `the run mode applies`
(`collReason`): `Kernel.safe_of_runs` (MojoProof/Kernels/SafeRun.lean) is `Kernel.Safe` at the
admission `Kernel.admitsRun` for every fuel, number of phases, launch, arguments and memory whose
pointer bytes are known, decided by the semantics' evaluator `Grid.run` (each thread's loops run,
its collective calls completed by `Grid.fire`, at one launch, choice and oracle). That theorem
uses neither the block summaries nor the callees' paths; the attempt chooses no launch, so the
outcome is not `proved`. A kernel with calls of defined functions and no collective call whose
blocks and callees all pass step 2 goes to neither mode: `calls of defined functions (…) in <n>
blocks`, the callees with their numbers of calls (`defReason`), after `a loop at block <label>; `
when it has a loop: the per-thread run through the calls is `Piece.through`, but the spec-free
mode's theorems by summaries run each thread in one frame (`Kernel.sound_of_paths`), so none is
automated for such a call.

No step of the attempt proves anything and no outcome it writes is `proved` or `counterexample`:
the attempt measures how far the per-kernel automation gets without a specification, and only
the witness's checked theorem, above, makes a row `proved`. A `mojo_safe … at` theorem of a test
module about a kept file does not change its row's outcome: the row stays an `automation failure`
and `scripts/safe_sweep.py table` names the theorem in the separate `theorem` column. With
`--self-test` it checks `reusable` at `reuseCases`, the attempt at the files of `tests/corpus/`
and `tests/sweep/` it names (`selfTest`), the entry (`entryCase`: a module of two kernels,
`vector_addition` and one that only returns, attempted at each by its name, and at a name of
neither, refused), the walk's
message (`walkCase`: a loop whose header makes an `alloca`, refused by the walk mode at that
statement, with both flags named), a stale
digest (`staleCase`: when a kept file's bytes have another digest than kept.tsv records, the step
refuses with an error naming the file and writes nothing) and a file that changes after its first
read (`raceCase`: the step reads it once and attempts the bytes it hashed), the generated
theorems (`witnessCase`: the bitonic step at MojoProofTest/SweepSafe.lean's launch, supplied by
hand, and `vector_addition` of gpu-functions and of gpu-intro, each at its example's own launch,
each text one that MojoProofTest/SweepWitness.lean holds, so the build checks it; an unresolved
witness; one argument too many; a buffer at an integer parameter; a third dimension; the digest
pin after a file's `mojo_import`), the read-only flags of those three texts (`routeCase`), and
exits 1 on a difference. With `--text <root> <path> <kernel> <witness>
<test|hand> [<alias>]` it prints one theorem's text (`theoremOf`, the launch's origin `test` or
`hand`, the file imported from `<root>/<path>` or, with `<alias>`, an earlier import of it): the
text MojoProofTest/SweepWitness.lean holds.
-/

open MojoProof MojoProof.LLVM MojoProof.Sym

namespace SafeSweep

/-- The rows of a tab-separated file after its header line, each split at its tabs; comment and
empty lines skipped. -/
def rows (f : System.FilePath) : IO (List (List String)) := do
  return ((← IO.FS.lines f).toList.drop 1).filter (fun l => l ≠ "" && !l.startsWith "#")
    |>.map (·.splitOn "\t")

/-- `s` on one line (tabs and line breaks as spaces), at most 240 characters. -/
def oneLine (s : String) : String :=
  String.ofList ((s.toList.map fun c => if c == '\t' || c == '\n' then ' ' else c).take 240)

/-- The block a depth-first search from block `i` reaches by a branch back to a block on the
current path `stack` (the header of a loop), given each block's successors `succ`; the blocks
finished are the state, and a finished block is not searched again. -/
partial def backEdge (succ : Nat → List Nat) (stack : List Nat) (i : Nat) :
    StateM (Array Nat) (Option Nat) := do
  if (← get).contains i then return none
  for j in succ i do
    if j == i || stack.contains j then return some j
    if let some h ← backEdge succ (i :: stack) j then return some h
  modify (·.push i)
  return none

/-- The opcode of a statement's LLVM text: the word after `= `, or the first word. -/
def opcode (t : String) : String :=
  let w := match t.splitOn " = " with
    | _ :: r :: _ => r
    | _ => t
  (w.splitOn " ").headD w

/-- The paths of kernel `fn` of program `P` as step 4 builds them: each block's summary at both
flags off (`summarizeAt`), and each of the kernel's segments (`kernelSegs`) that ends at a
return, as a list of (label, obligations, summary); else step 4's outcome and reason (a block
outside the fragment, a loop). -/
def pathsOf (P : Program) (fn : Func) :
    Except (String × String) (List (List (Nat × List Cond × Summary))) := do
  let mut sums : Array Summary := #[]
  for b in fn.blocks do
    match summarizeAt false P fn b.label (phiCount fn b.label) (fun σ tm => σ.exitAt fn b.label tm)
        false with
    | some S => sums := sums.push S
    | none => throw ("automation failure", s!"the mode: block \
        %{fn.names[b.label]?.getD (toString b.label)} needs fmul contract or alloca (the mode is \
        at both flags off)")
  let idx (l : Nat) : Nat := (fn.blocks.findIdx? (·.label == l)).getD fn.blocks.size
  let succ (i : Nat) : List Nat := ((sums.getD i default).exit.succs).map idx
  let lbl (i : Nat) : Nat := (fn.blocks.getD i default).label
  let some es := (kernelSegs succ (fun _ => false) (fn.blocks.size + 1) [] 0).toOption
    | throw ("automation failure", "the mode: a loop (no invariant)")
  return (es.filterMap fun (p, e) => if e.isNone then some p else none).map fun p =>
    p.map fun i => (lbl i, (sums.getD i default).obls, sums.getD i default)

/-- Step 4, the spec-free mode at kernel `fn` of program `P`: the outcome and reason (the module
docstring). -/
def mode (P : Program) (fn : Func) : String × String := Id.run do
  if let .error e := clausesFor fn.params then
    return ("automation failure", oneLine s!"the mode: {e}")
  let ps := pathsOf P fn
  if let .error r := ps then return r
  let paths := ps.toOption.getD []
  if !coversEntry P fn paths then
    return ("automation failure", s!"the mode: the path checker does not accept the \
      {paths.length} paths (coversEntry is false)")
  return ("automation failure", s!"the mode applies ({fn.blocks.size} blocks, {paths.length} \
    paths): coversEntry holds, so Kernel.safe_of_admits gives Kernel.Safe at the admission \
    Kernel.Admits; no admitted launch, arguments and memory are chosen")

/-- Step 3's walk mode at kernel `fn` of program `P`, whose first loop the search finds at block
`h`: the outcome and reason (the module docstring). -/
def walkMode (P : Program) (fn : Func) (h : Nat) : String × String := Id.run do
  let name (l : Nat) : String := s!"%{fn.names[l]?.getD (toString l)}"
  let mut sums : Array (Nat × Summary) := #[]
  for b in fn.blocks do
    let p0 := phiCount fn b.label
    -- `summarizeAt alloca …  contract`: the `alloca` flag off, `fmul contract` on
    match summarizeAt false P fn b.label p0 (fun σ tm => σ.exitAt fn b.label tm) true with
    | some S => sums := sums.push (b.label, S)
    | none =>
      let i := (refusalAt false true P fn b p0).getD b.stmts.size
      return ("automation failure", oneLine s!"a loop at block {name h}; the walk mode \
        summarizes with fmul contract on and alloca off: block {name b.label} is outside the \
        fragment {refusedText fn b i}")
  if !coversTable true P fn sums.toList then
    return ("automation failure", s!"a loop at block {name h}; the walk mode: the table check \
      refuses the {sums.size} summaries (coversTable is false)")
  return ("automation failure", s!"a loop at block {name h}; the walk mode applies \
    ({sums.size} blocks): coversTable holds, so Kernel.safe_of_walks gives Kernel.Safe at the \
    admission Kernel.admitsWalk at every fuel; no launch, arguments, memory or fuel are chosen")

/-- Where the segment checker refuses block `b` of `fn` from position `p` at the stops `ps`
(`summarizePieces P fn b.label p ps true`: with the `alloca` flag, without `fmul contract`): at
the first segment that `summarizePiece` refuses, the first statement there that the block checker
refuses (`refusalAt true false`) when it is before the segment's call, with `false`, or else the
call itself (not as `SState.waitAt` takes it), with `true`; after the last call, the first
statement the block checker refuses, or the terminator (`b.stmts.size`), with `false`. -/
def piecesRefusal (P : Program) (fn : Func) (b : LLVM.Block) : Nat → List Nat → Nat × Bool
  | p, [] => ((refusalAt true false P fn b p).getD b.stmts.size, false)
  | p, p1 :: ps => match summarizePiece P fn b.label p p1 true with
    | some _ => piecesRefusal P fn b (p1 + 1) ps
    | none => match refusalAt true false P fn b p with
      | some i => if i < p1 then (i, false) else (p1, true)
      | none => (p1, true)

/-- The reason of a kernel whose blocks all pass step 2 and that has collective calls: their
callees with their numbers (`calls`), the number of blocks with one (`nb`), the callees of its
calls of defined functions with their numbers (`defs`, empty when none) and the number of blocks
with one (`nbd`), what passed, and that the run mode applies (`Kernel.safe_of_runs`,
MojoProof/Kernels/SafeRun.lean), which needs neither the summaries nor the callees' paths. -/
def collReason (calls : List (String × Nat)) (nb : Nat) (defs : List (String × Nat))
    (nbd : Nat) : String :=
  let list (xs : List (String × Nat)) := ", ".intercalate (xs.map fun (g, n) => s!"@{g} {n}")
  let bs (k : Nat) := if k == 1 then "block" else "blocks"
  let ds := if defs.isEmpty then "" else
    s!", calls of defined functions ({list defs}) in {nbd} {bs nbd}"
  let ps := if defs.isEmpty then "" else
    " and each callee's paths to ret void the path checker (coversPathWith false)"
  s!"collective calls ({list calls}) in {nb} {bs nb}{ds}: every block passes the per-thread \
    block checker (summarizePieces with alloca at those calls, Piece.through; summarizeAt \
    elsewhere){ps}, and the run mode applies: Kernel.safe_of_runs gives Kernel.Safe at the \
    admission Kernel.admitsRun at every fuel and number of phases, decided by the semantics' \
    evaluator (Grid.run: each thread's loops run, its collective calls completed by Grid.fire), \
    no block summary used; no launch, arguments, memory, fuel or phases are chosen"

/-- Why the callee `g` of a call of a defined function is refused, or `none`: every block of `g`
has the block checker's summary from after its `phi`s at both flags off (`summarizeAt false`), and
every path of `g` from its first block to `ret void` (`kernelSegs`: no loop, every path ends at a
block that returns) is accepted by the path checker without `fmul contract` from position 0
(`coversPathWith false`): the paths along which `Piece.throughTo`'s call case
(MojoProof/Sym/Segment.lean) runs the callee and returns to the caller. -/
def calleeRefusal (P : Program) (g : Func) : Option String := Id.run do
  let name (l : Nat) : String := s!"%{g.names[l]?.getD (toString l)}"
  let mut sums : Array Summary := #[]
  for b in g.blocks do
    let p0 := phiCount g b.label
    match summarizeAt false P g b.label p0 (fun σ tm => σ.exitAt g b.label tm) false with
    | some S => sums := sums.push S
    | none =>
      let i := (refusalAt false false P g b p0).getD b.stmts.size
      return some s!"its block {name b.label} is outside the fragment {refusedText g b i}"
  let idx (l : Nat) : Nat := (g.blocks.findIdx? (·.label == l)).getD g.blocks.size
  let succ (i : Nat) : List Nat := ((sums.getD i default).exit.succs).map idx
  let lbl (i : Nat) : Nat := (g.blocks.getD i default).label
  let some es := (kernelSegs succ (fun _ => false) (g.blocks.size + 1) [] 0).toOption
    | return some "a loop in it (the callee's paths have no invariant)"
  for (p, _) in es do
    let path := p.map fun i => (lbl i, (sums.getD i default).obls, sums.getD i default)
    unless coversPathWith false P g 0 path do
      return some s!"the path checker refuses its path {", ".intercalate (p.map (name ∘ lbl))} \
        (coversPathWith false)"
  return none

/-- Statement `j` of block `b` calls a function that `P.intrinsics` names a collective
(`Coll.of`), a stop of `pieceStops` the segment checker ends at a collective's wait. -/
def isColl (P : Program) (b : LLVM.Block) (j : Nat) : Bool :=
  match b.stmts[j]?.map Stmt.inst with
  | some (.call _ _ (.fn g) _) => ((P.intrinsics.lookup g).bind Coll.of).isSome
  | _ => false

/-- Statement `j` of block `b` calls a function of `P`'s module with blocks, a stop of
`pieceStops` at a call of a defined function (`summarizeCall`). -/
def isDef (P : Program) (b : LLVM.Block) (j : Nat) : Bool :=
  match b.stmts[j]?.map Stmt.inst with
  | some (.call _ _ (.fn g) _) => P.module.funcs.any fun fd => fd.name == g && !fd.blocks.isEmpty
  | _ => false

/-- The reason of a kernel whose blocks all pass step 2, with calls of defined functions and no
collective call: the callees with their numbers of calls (`calls`), the number of blocks with one
(`nb`), what passed, and that no theorem of the spec-free mode is automated for such calls. -/
def defReason (calls : List (String × Nat)) (nb : Nat) : String :=
  let cs := ", ".intercalate (calls.map fun (g, n) => s!"@{g} {n}")
  let bs := if nb == 1 then "block" else "blocks"
  s!"calls of defined functions ({cs}) in {nb} {bs}: every block passes the per-thread block \
    checker (summarizePieces with alloca at those calls, Piece.through; summarizeAt elsewhere) \
    and each callee's paths to ret void the path checker (coversPathWith false; Piece.throughTo \
    runs the callee and returns), but the spec-free mode has no automated theorem for a call of \
    a defined function (Kernel.sound_of_paths runs each thread in one frame)"

/-- The outcome and reason of the attempt at kernel `k` (its name in the file, kept.tsv's
`kernel`) of the file with bytes `bytes` and SHA-256 digest `sha` (the module docstring's steps);
`.error` when the importer accepts the bytes and `k` is none of the program's `ptx_kernel`
functions (`Program.kernels`): the kept row does not describe the bytes, and no other kernel of
the file is attempted in its place. -/
def attempt (bytes : ByteArray) (sha k : String) : Except String (String × String) := do
  let m ← match parse bytes >>= Module.expand with
    | .ok m => pure m
    | .error e => return ("importer refusal", oneLine e)
  let P ← match m.check sha with
    | .ok P => pure P
    | .error e => return ("importer refusal", oneLine e)
  unless P.kernels.contains k do
    throw s!"kernel {k} is no ptx_kernel function of the file (its kernels: {P.kernels})"
  let some fn := m.funcs.find? (·.name == k) | return ("importer refusal", "no ptx_kernel body")
  let some b0 := fn.blocks[0]? | return ("importer refusal", "a kernel with no block")
  let name (l : Nat) : String := s!"%{fn.names[l]?.getD (toString l)}"
  let mut succ : List (Nat × List Nat) := []
  let mut calls : List (String × Nat) := []
  let mut defs : List (String × Nat) := []
  let mut nb := 0
  let mut nbd := 0
  for b in fn.blocks do
    let p0 := phiCount fn b.label
    let ps := pieceStops P b true
    let r := if ps.isEmpty then
        (summarizeAt true P fn b.label p0 (fun σ tm => σ.exitAt fn b.label tm) true).map (·.exit)
      else (summarizePieces P fn b.label p0 ps true).map (·.2.exit)
    match r with
    | some x =>
      succ := (b.label, x.succs) :: succ
      unless ps.isEmpty do
        if ps.any (isColl P b) then nb := nb + 1
        if ps.any (isDef P b) then nbd := nbd + 1
        for j in ps do
          if let some (.call _ _ (.fn g) _) := b.stmts[j]?.map Stmt.inst then
            match P.module.funcs.find? fun fd => fd.name == g && !fd.blocks.isEmpty with
            | some fd =>
              if defs.lookup g |>.isNone then
                if let some why := calleeRefusal P fd then
                  return ("automation failure", oneLine s!"outside the fragment: callee: block \
                    {name b.label} {refusedText fn b j}; the callee @{g}: {why}")
              defs := match defs.lookup g with
                | some n => (defs.filter (·.1 != g)) ++ [(g, n + 1)]
                | none => defs ++ [(g, 1)]
            | none =>
              calls := match calls.lookup g with
                | some n => (calls.filter (·.1 != g)) ++ [(g, n + 1)]
                | none => calls ++ [(g, 1)]
    | none =>
      let (i, atCall) := if ps.isEmpty then
          ((refusalAt true true P fn b p0).getD b.stmts.size, false)
        else piecesRefusal P fn b p0 ps
      let t := refusedText fn b i
      let op := match b.stmts[i]? with
        | some _ => opcode ((t.splitOn ": ").drop 1 |> ": ".intercalate)
        | none => "terminator"
      let seg := if ps.isEmpty then "" else if !ps.any (isDef P b) then
          if atCall then ", a collective call the segment checker refuses (SState.waitAt),"
          else ", in a segment between collective calls (summarizePieces, no fmul contract),"
        else if atCall then
          ", a call the segment checker refuses (SState.waitAt, SState.callOf),"
        else ", in a segment between calls (summarizePieces, no fmul contract),"
      return ("automation failure",
        oneLine s!"outside the fragment: {op}: block {name b.label}{seg} {t}")
  let succOf (i : Nat) := (succ.lookup i).getD []
  let loop := ((backEdge succOf [] b0.label).run' #[]).run
  match loop with
  | some h =>
    if nb > 0 then
      return ("automation failure", s!"a loop at block {name h}; \
        {collReason calls nb defs nbd}")
    if nbd > 0 then
      return ("automation failure", s!"a loop at block {name h}; {defReason defs nbd}")
    return walkMode P fn h
  | none =>
    if nb > 0 then return ("automation failure", collReason calls nb defs nbd)
    if nbd > 0 then return ("automation failure", defReason defs nbd)
    return mode P fn

/-- The attempt's expected outcome at corpus files: the mode applies at `vector_addition`; the
naive matmul's kernel has its loop at `%46`, and the walk mode applies at its 9 blocks;
gemv_kernel (the two `shfl.sync.idx` of its entry block and the five `shfl.sync.bfly` of its warp
reduction) and gevm_kernel (the CTA barrier and five shuffles in one block) have loops and every
block passes step 2, the reason for collective calls (the run mode applies); the layernorm
kernel of tests/corpus/layernorm/ (block size 128) is refused inside a segment of block `%151`, at
the `llvm.maxnum.f32` call of statement 31; the mha_bmm1 kernel of tests/sweep/483e1348/ whose entry
block `%9` calls the grid helper `@max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc`, a
function the module defines, at statement 51, has its loop at `%77`, and every block passes step 2,
the reason for calls of defined functions. Each a path relative to `tests/corpus/`, the kernel
and the start of the reason. -/
def selfTest : List (String × String × String × String) := [
  ("vadd/vadd_vector_addition_vector_addition6A6A_793e5fe36a195e73.nvptx.ll",
    "vector_addition_vector_addition6A6A_793e5fe36a195e73",
    "automation failure", "the mode applies (4 blocks, 2 paths)"),
  ("mgemm/g_matmul_kernel_naive_float32_float32_float32_True_16_16826c8c.nvptx.ll",
    "matmul_kernel_naive_float32_float32_float32_True_16_16826c8c",
    "automation failure", "a loop at block %46; the walk mode applies (9 blocks)"),
  ("gemv/gemv_f32_gemv_kernel_float32_float32_float32_False_b79a852b.nvptx.ll",
    "gemv_kernel_float32_float32_float32_False_b79a852b",
    "automation failure", "a loop at block %54; collective calls \
      (@llvm.nvvm.shfl.sync.idx.i32 2, @llvm.nvvm.shfl.sync.bfly.i32 5) in 2 blocks: every block \
      passes the per-thread block checker (summarizePieces with alloca at those calls, \
      Piece.through; summarizeAt elsewhere), and the run mode applies: Kernel.safe_of_runs"),
  ("gemv/gemv_f32_gevm_kernel_float32_float32_float32_1024_1308aaae.nvptx.ll",
    "gevm_kernel_float32_float32_float32_1024_1308aaae",
    "automation failure", "a loop at block %39; collective calls \
      (@llvm.nvvm.barrier.cta.sync.aligned.all 1, @llvm.nvvm.shfl.sync.bfly.i32 5) in 1 block: \
      every block passes the per-thread block checker (summarizePieces with alloca at those \
      calls, Piece.through; summarizeAt elsewhere), and the run mode applies"),
  ("layernorm/ln_rowwise_block_t0_r1_ax0_w1_bs128_847b1b53.nvptx.ll",
    "rowwise_block_t0_r1_ax0_w1_bs128_847b1b53",
    "automation failure", "outside the fragment: call: block %151, in a segment between \
      collective calls (summarizePieces, no fmul contract), at statement 31: %173 = call float \
      @llvm.maxnum.f32(float %172, float 1.000000e+00)"),
  ("../sweep/483e1348/test_mha_sm100_crossp_last_block_mha_bmm1_bfloat16_float32_False_733bcf4c.nvptx.ll",
    "mha_bmm1_bfloat16_float32_False_733bcf4c",
    "automation failure", "a loop at block %77; calls of defined functions \
      (@max_gpu_primitives_grid_contr6A6A6A6A6A6A_2376f9a6514f34bc 1) in 1 block: every block \
      passes the per-thread block checker")]

/-- The row of `prev` (rows `file, sha256, kernel, revision, outcome, reason`) that the attempt at
kernel `k` of a file of digest `sha` at revision `rev` reuses: the last with that digest, that
kernel and that revision, if any (the file name is not part of the key). -/
def reusable (prev : List (List String)) (sha k rev : String) : Option (List String) :=
  prev.reverse.find? fun r => r[1]? == some sha && r[2]? == some k && r[3]? == some rev

/-- The rows `reusable` is checked at (`reuseCases`). -/
def reusePrev : List (List String) :=
  [["a.ll", "aa", "ka", "r0", "proved", "-"], ["b.ll", "bb", "kb", "r1", "proved", "-"],
    ["c.ll", "cc", "kc", "r1", "importer refusal", "x"]]

/-- `reusable`'s cases at `reusePrev`: (digest, kernel, revision, the file name of the row
reused). A row at the digest, the kernel and the revision is reused; a row at an older revision
(`aa` at `r0`), at another digest (`dd`) or at another kernel of the same digest (`bb` at `kc`)
is not. -/
def reuseCases : List (String × String × String × Option String) :=
  [("aa", "ka", "r1", none), ("bb", "kb", "r0", none), ("dd", "kb", "r1", none),
    ("bb", "kc", "r1", none), ("bb", "kb", "r1", some "b.ll"), ("cc", "kc", "r1", some "c.ll")]

/-- The repository tree the attempt runs in: `git rev-parse HEAD` in the current directory, with
` (uncommitted changes)` when `git status --porcelain` lists a tracked file, or `unknown`. -/
def tree : IO String := do
  let head ← IO.Process.output { cmd := "git", args := #["rev-parse", "HEAD"] }
  if head.exitCode != 0 then return "unknown"
  let st ← IO.Process.output { cmd := "git", args := #["status", "--porcelain", "-uno"] }
  let dirty := st.exitCode == 0 && st.stdout.trimAscii.toString != ""
  return head.stdout.trimAscii.toString ++ if dirty then " (uncommitted changes)" else ""

/-- The kept rows shard `(i, k)` attempts: the rows at the indices `j` with `j % k = i` (every row
without a shard). -/
def inShard (shard : Option (Nat × Nat)) (j : Nat) : Bool :=
  match shard with
  | some (i, k) => j % k == i
  | none => true

/-- The attempt step at state directory `state` (its `kept.tsv` and `attempts.tsv`), the kept
files under `files`, checker revision `rev` and shard `shard`, reading files with `read`. It
**reads each kept file of the shard once** and attempts exactly the bytes it read: it hashes them
and compares the digest with the kept.tsv row's; at the same digest the row of `attempts.tsv` at
that digest, the row's kernel and `rev` is reused (`reusable`), else those bytes are attempted at
the row's kernel (`attempt`). It **fails closed**: when any file's bytes have another digest than
its kept.tsv row records, or the importer accepts them and the row's kernel is none of their
`ptx_kernel` functions, it throws an error naming each such file and leaves no new row
(kept.tsv's row, its function, kernel and corpus pick, describes the bytes that were kept, so the
keep step must run again): without a shard it writes no attempts.tsv, and with a shard it cuts
the shard's file back to its header at the first such file, so no merge can read a rejected
shard's rows; the files after the first such file are hashed, to name each, and not attempted.
A file that changes after its read is not read again, so no bytes but those hashed are
attempted. Without a shard it writes `<state>/attempts.tsv` (the old rows, then the
new) once every file is attempted; with shard `(i, k)` it writes only the new rows to
`<state>/attempts.<i>.tsv`, the header first and then each row as its attempt completes (flushed),
so a worker ended before its last attempt leaves the rows it completed, each on a complete line
(`scripts/safe_sweep.py attempt` merges each shard's complete lines, and no shard of a worker
that fails; on a stale file the shard's file is cut back to its header, and the error is thrown
at the end). The number of attempts, of rows reused and of old rows. -/
def attemptAll (state files rev : String) (shard : Option (Nat × Nat))
    (read : System.FilePath → IO ByteArray := IO.FS.readBinFile) : IO (Nat × Nat × Nat) := do
  let kept ← rows (System.FilePath.mk state / "kept.tsv")
  let att := System.FilePath.mk state / "attempts.tsv"
  -- rows of the older formats (three columns; five, with no kernel) name no kernel: dropped
  let prev := (← if ← att.pathExists then rows att else pure []).filter (·.length == 6)
  let header := "file\tsha256\tkernel\trevision\toutcome\treason\n"
  let mut out := header ++ if shard.isSome then "" else
    String.join (prev.map fun r => "\t".intercalate r ++ "\n")
  let mut stale := #[]
  let mut n := 0
  let mut reused := 0
  let dest := match shard with
    | some (i, _) => System.FilePath.mk state / s!"attempts.{i}.tsv"
    | none => att
  -- with a shard, its file is written as the rows complete: the header now, each row after it;
  -- at a stale input the file is cut back to the header (`clear`), so no merge reads its rows
  let clear (h? : Option IO.FS.Handle) : IO Unit := match h? with
    | some h => do h.rewind; h.truncate; h.putStr header; h.flush
    | none => pure ()
  let h? ← match shard with
    | some _ => do
      let h ← IO.FS.Handle.mk dest .write
      h.putStr header
      h.flush
      pure (some h)
    | none => pure none
  for (r, j) in kept.zipIdx do
    let some f := r.head? | continue
    unless inShard shard j do continue
    let k := r[3]?.getD ""
    let sha := r[4]?.getD ""
    let bytes ← read (System.FilePath.mk files / f)
    let d := SHA256.hex bytes
    unless d == sha do
      stale := stale.push s!"{f}: bytes at digest {d}, kept.tsv records {sha}"
      clear h?; continue
    -- after a stale input the rest are hashed, to name each stale one, and not attempted
    unless stale.isEmpty do continue
    if (reusable prev d k rev).isSome then reused := reused + 1; continue
    match attempt bytes d k with
    | .ok (o, why) =>
      let row := s!"{f}\t{d}\t{k}\t{rev}\t{o}\t{why}\n"
      match h? with
      | some h => h.putStr row; h.flush
      | none => out := out ++ row
      n := n + 1
    | .error e => stale := stale.push s!"{f}: {e}"; clear h?
  unless stale.isEmpty do
    throw <| IO.userError <| "\n".intercalate stale.toList ++
      "\nkept.tsv is stale: run `scripts/safe_sweep.py keep` again; " ++
      (if h?.isSome then s!"the shard's file {dest} is cut back to its header, so it has no \
        row to merge" else "nothing written") ++
      "; the files after the first stale one were hashed, not attempted"
  if h?.isNone then IO.FS.writeFile dest out
  return (n, reused, prev.length)

/-- The stale-digest case of the self-test, in a new directory under the system's temporary
directory: kept.tsv names file `x.ll` at digest `aa`, attempts.tsv has a row at `aa` and the
revision, and the file's bytes (`not llvm`) have another digest: the attempt step throws an
error naming `x.ll`, and attempts.tsv keeps its bytes (no row at the new digest is written). The
differences, as lines. -/
def staleCase : IO (List String) := do
  let d ← IO.FS.createTempDir
  try
    IO.FS.writeBinFile (d / "x.ll") "not llvm".toUTF8
    IO.FS.writeFile (d / "kept.tsv") "file\tsource\tfunction\tkernel\tsha256\tarch\n\
      x.ll\ts.mojo\tf\tf_1\taa\tsm_80\n"
    let att := "file\tsha256\tkernel\trevision\toutcome\treason\n\
      x.ll\taa\tf_1\tr1\tautomation failure\tthe mode applies\n"
    IO.FS.writeFile (d / "attempts.tsv") att
    let r ← (attemptAll d.toString d.toString "r1" none).toBaseIO
    let after ← IO.FS.readFile (d / "attempts.tsv")
    let err := match r with
      | .error e => some (toString e)
      | .ok _ => none
    let ok := after == att && match err with
      | some e => (e.splitOn "x.ll: bytes at digest").length == 2
      | none => false
    return if ok then [] else [s!"self-test: stale digest: error {err}, attempts.tsv \
      {if after == att then "unchanged" else "changed"}, not an error naming x.ll with \
      attempts.tsv unchanged"]
  finally
    IO.FS.removeDirAll d

/-- The stale-shard case of the self-test, in a new directory under the system's temporary
directory: kept.tsv names file `x.ll`, a kernel `@k` that stores 7, at its digest, then file
`y.ll` at a digest its bytes do not have. Shard `0/1` of the attempt step attempts `x.ll` (one row
written), then reads `y.ll` and throws an error naming `y.ll` that says the shard's file is cut
back to its header; `attempts.0.tsv` is then the header alone. The differences, as lines. -/
def staleShardCase : IO (List String) := do
  let d ← IO.FS.createTempDir
  try
    let x := "define ptx_kernel void @k(ptr addrspace(1) %0) {\n  store i32 7, ptr addrspace(1) \
      %0, align 4\n  ret void\n}\n".toUTF8
    IO.FS.writeBinFile (d / "x.ll") x
    IO.FS.writeBinFile (d / "y.ll") "not llvm".toUTF8
    IO.FS.writeFile (d / "kept.tsv") s!"file\tsource\tfunction\tkernel\tsha256\tarch\n\
      x.ll\ts.mojo\tk\tk\t{SHA256.hex x}\tsm_80\ny.ll\ts.mojo\tk\tk\taa\tsm_80\n"
    let r ← (attemptAll d.toString d.toString "r1" (some (0, 1))).toBaseIO
    let after ← IO.FS.readFile (d / "attempts.0.tsv")
    let err := match r with
      | .error e => some (toString e)
      | .ok _ => none
    let ok := after == "file\tsha256\tkernel\trevision\toutcome\treason\n" && match err with
      | some e => (e.splitOn "y.ll: bytes at digest").length == 2 &&
        (e.splitOn "is cut back to its header").length == 2
      | none => false
    return if ok then [] else [s!"self-test: stale shard: error {err}, attempts.0.tsv \
      {repr after}, not an error naming y.ll with the header alone"]
  finally
    IO.FS.removeDirAll d

/-- `vector_addition`'s corpus file, under `tests/corpus/`. -/
def vaddPath : System.FilePath :=
  "tests/corpus/vadd/vadd_vector_addition_vector_addition6A6A_793e5fe36a195e73.nvptx.ll"

/-- `vector_addition`'s kernel name in its file. -/
def vaddKernel : String := "vector_addition_vector_addition6A6A_793e5fe36a195e73"

/-- The entry case of the self-test: `vector_addition`'s file with a second `ptx_kernel`,
`@second_entry`, that only returns, inserted after its 43rd line. The attempt at each kernel by
its name attempts that kernel (`the mode applies` at 4 blocks and 2 paths, and at 1 block and 1
path), and at a name of neither is refused (`.error`). The differences, as lines. -/
def entryCase : IO (List String) := do
  let lines := (← IO.FS.readFile vaddPath).splitOn "\n"
  let two := "\n".intercalate (lines.take 43 ++
    ["", "define dso_local ptx_kernel void @second_entry() #0 {", "  ret void", "}"] ++
    lines.drop 43)
  let bytes := two.toUTF8
  let d := SHA256.hex bytes
  let cases : List (String × Option String) := [(vaddKernel, some "the mode applies (4 blocks"),
    ("second_entry", some "the mode applies (1 blocks"), ("absent", none)]
  return cases.filterMap fun (k, want) =>
    let got := attempt bytes d k
    let ok := match got, want with
      | .ok (o, r), some w => o == "automation failure" && r.startsWith w
      | .error e, none => (e.splitOn "kernel absent is no ptx_kernel").length == 2
      | _, _ => false
    if ok then none else some s!"self-test: entry {k}: {repr got}, not {want}"

/-- The walk case of the self-test: a module at NVPTX's first layout (`Target.layoutLine`) with a
kernel `@w` whose entry block branches to block `%loop`, which makes an `alloca` and branches back
to itself. Every block passes step 2 (with the `alloca` flag), `%loop` is the loop's header, and
the walk mode refuses `%loop` at its `alloca` with the message that names both flags and the
statement. The differences, as lines. -/
def walkCase : List String :=
  let text := Target.nvptx.layoutLine ++
    "define ptx_kernel void @w() {\nentry:\n  br label %loop\n\nloop:\n" ++
    "  %a = alloca i32, align 4\n  br label %loop\n}\n"
  let bytes := text.toUTF8
  let want := "a loop at block %loop; the walk mode summarizes with fmul contract on and alloca \
    off: block %loop is outside the fragment at statement 0: %a = alloca i32"
  match attempt bytes (SHA256.hex bytes) "w" with
  | .ok ("automation failure", r) => if r.startsWith want then [] else
    [s!"self-test: walk: {r}, not {want}…"]
  | r => [s!"self-test: walk: {repr r}, not automation failure: {want}…"]

/-- The race case of the self-test, in a new directory under the system's temporary directory:
kept.tsv names file `x.ll` at `vector_addition`'s digest and kernel, and the reader gives
`vector_addition`'s bytes at its first read of `x.ll` and other bytes at every later one (the
file changed). The attempt step reads `x.ll` once: it writes one row, at the kept digest and
kernel, with `vector_addition`'s outcome, the reader called once. The differences, as lines. -/
def raceCase : IO (List String) := do
  let vb ← IO.FS.readBinFile vaddPath
  let sha := SHA256.hex vb
  let d ← IO.FS.createTempDir
  try
    IO.FS.writeFile (d / "kept.tsv") s!"file\tsource\tfunction\tkernel\tsha256\tarch\n\
      x.ll\ts.mojo\tvector_addition\t{vaddKernel}\t{sha}\tsm_80\n"
    let calls ← IO.mkRef 0
    let read (p : System.FilePath) : IO ByteArray := do
      if p.fileName == some "x.ll" then
        let c ← calls.modifyGet fun c => (c, c + 1)
        return if c == 0 then vb else "changed".toUTF8
      IO.FS.readBinFile p
    let r ← (attemptAll d.toString d.toString "r1" none read).toBaseIO
    let after := (← IO.FS.readFile (d / "attempts.tsv")).splitOn "\n"
    let row := after[1]?.getD ""
    let reads ← calls.get
    let ok := (match r with | .ok (1, 0, 0) => true | _ => false) && reads == 1 &&
      row.startsWith s!"x.ll\t{sha}\t{vaddKernel}\tr1\tautomation failure\tthe mode applies"
    return if ok then [] else [s!"self-test: race: {reads} reads, row {row}, not one read and \
      the row at {sha}"]
  finally
    IO.FS.removeDirAll d

/-- A witness as `scripts/sweep_witness.py` writes it to witness.tsv: the grid and block sizes
(three each) and the arguments in order, each a buffer `(w, n, ds)` (`n` cells of `w` bytes, the
runtime dimensions `ds` of its layout) or an integer. -/
structure Wit where
  /-- The grid's sizes, x, y and z. -/
  grid : List Nat
  /-- The block's sizes, x, y and z. -/
  block : List Nat
  /-- The arguments, in order. -/
  args : List ((Nat × Nat × List Nat) ⊕ Nat)

/-- The witness of witness.tsv's text `grid X Y Z; block X Y Z; buf W N [D …]; int V; …`, else
the error naming the part. -/
def parseWit (s : String) : Except String Wit := do
  let mut w : Wit := ⟨[], [], []⟩
  for part in s.splitOn ";" do
    let ws := (part.splitOn " ").filter (· ≠ "")
    let ns := (ws.drop 1).map String.toNat?
    let bad := s!"the witness's part `{" ".intercalate ws}` is not grid, block, buf or int with \
      its numbers"
    unless ns.all (·.isSome) do throw bad
    match ws.head?, ns.filterMap id with
    | some "grid", [x, y, z] => w := { w with grid := [x, y, z] }
    | some "block", [x, y, z] => w := { w with block := [x, y, z] }
    | some "buf", c :: n :: ds => w := { w with args := w.args ++ [.inl (c, n, ds)] }
    | some "int", [v] => w := { w with args := w.args ++ [.inr v] }
    | _, _ => throw bad
  return w

/-- The value text of a field of type `t` of a buffer's `byval` struct after its pointer: a
struct field by field, an `i64` the next of the runtime dimensions `ds`; with the dimensions
left. Any other field is an error (the witness gives no value for it). -/
partial def fieldText (t : Ty) (ds : List Nat) : Except String (String × List Nat) := do
  match t with
  | .struct fs =>
    let mut out := #[]
    let mut ds := ds
    for f in fs do
      let (x, ds') ← fieldText f ds
      out := out.push x
      ds := ds'
    return (s!".agg [{", ".intercalate out.toList}]", ds)
  | .int 64 => match ds with
    | d :: ds => return (s!"Witness.int 64 {d}", ds)
    | [] => throw "an i64 of a buffer's struct (a runtime dimension or stride) that the \
        witness gives no value for"
  | t => throw (oneLine s!"a field {reprStr t} of a buffer's struct")

/-- The arguments' text for the kernel's parameters `ps` at the witness's arguments `as`, in
order: a buffer at a `byval` struct whose first field is a pointer is that struct with the
buffer's block (`Witness.ptr b`, the `b`-th buffer is block `b`, as `Witness.mem` allocates
them) and its runtime dimensions (`fieldText`); a buffer at a pointer parameter is the pointer;
an integer at an `iN` parameter is `Witness.int N v`. Any other pairing, or another number of
arguments than parameters, is an error naming it (numbered from 1). -/
def argsText (ps : List Param) (xs : List ((Nat × Nat × List Nat) ⊕ Nat)) :
    Except String (List String) := do
  unless ps.length == xs.length do
    throw s!"the launch passes {xs.length} arguments, the kernel has {ps.length} parameters"
  let mut b := 1
  let mut out := #[]
  for ((p, a), i) in (ps.zip xs).zipIdx do
    let byval : Option Ty := p.attrs.findSome? fun
      | Attr.ty "byval" t => some t
      | _ => Option.none
    match a, byval, p.ty with
    | .inl (_, _, ds), some (Ty.struct (Ty.ptr _ :: fs)), _ =>
      let mut xs := #[s!"Witness.ptr {b}"]
      let mut ds := ds
      for f in fs do
        let (x, ds') ← fieldText f ds
        xs := xs.push x
        ds := ds'
      unless ds.isEmpty do
        throw s!"argument {i + 1}: the witness gives more runtime dimensions than its \
          struct's i64s"
      out := out.push s!".agg [{", ".intercalate xs.toList}]"
      b := b + 1
    | .inl _, none, .ptr _ => out := out.push s!"Witness.ptr {b}"; b := b + 1
    | .inr v, none, .int w => out := out.push s!"Witness.int {w} {v}"
    | _, _, _ =>
      let kind := match a with
        | .inl _ => "a buffer"
        | .inr _ => "an integer"
      let bv := if byval.isSome then ", byval" else ""
      throw (oneLine s!"argument {i + 1} ({kind}) does not match parameter {i + 1} \
        ({reprStr p.ty}{bv})")
  return out.toList

/-- `s` with every character but a letter, a digit and `_` replaced by `_`: a Lean name's part. -/
def ident (s : String) : String :=
  String.ofList (s.toList.map fun c => if c.isAlphanum || c == '_' then c else '_')

/-- Where the launch of a generated theorem came from, which its doc comment says
(`Origin.text`): the test's, as the witness step reads it (`test`, every theorem `--theorems`
writes), or a launch supplied by hand (`hand`, a reduced one, as MojoProofTest/SweepSafe.lean's
for the bitonic step). -/
inductive Origin | test | hand
  deriving BEq

/-- The words of a theorem's doc comment for its launch's origin. -/
def Origin.text : Origin → String
  | .test => "the test's geometry and sizes, read by the witness step"
  | .hand => "a launch supplied by hand (reduced), not the test's"

/-- The read-only flags of a witness's buffers (`Witness.mem`'s `ro`) at kernel `fn` of program
`P` and the witness's arguments `xs`: when `Kernel.footOf` gives a footprint at the paths of step
4 (`pathsOf`), the flag of each buffer, in order, is whether the footprint has a buffer at its
parameter that the kernel does not write; no flags (`[]`, every block writable) when it gives
none, or when no flag is `true`. The command's footprint route (MojoProof/Kernels/SafeCmd.lean)
asks a buffer the kernel only reads to be a read-only block. -/
def readOnly (P : Program) (fn : Func) (xs : List ((Nat × Nat × List Nat) ⊕ Nat)) : List Bool :=
  match (pathsOf P fn).toOption.bind (Kernel.footOf P fn) with
  | some F =>
    let ro := xs.zipIdx.filterMap fun
      | (.inl _, i) => some (F.bufs.any fun e => e.param == i && !e.writes)
      | (.inr _, _) => Option.none
    if ro.any id then ro else []
  | none => []

/-- The theorem of kernel `k` of the file of bytes `bytes` (digest `sha`, imported by
`mojo_import` from `path` under the directory `root`) at witness text `wit`, whose launch came
from `origin`: its name (`safe_<kernel>`) and its text, the `mojo_import` of the file (as
`ir_<the digest's first 12>`), an `example` that pins the imported program's digest to `sha`
(`rfl`: a check of the file after its IR and its manifest row were both replaced fails there),
and `mojo_safe <name> := P fn at (launch2 gx gy bx by) args (Witness.mem P.layout bufs ro)
Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)`, the
arguments from the kernel's parameter types (`argsText`), each buffer a block of `n` zero cells
of `w` bytes, read-only by its flag in `ro` (`readOnly`; no `ro` when it gives none), after a
`/-! … -/` comment that says the launch's origin (`Origin.text`), the zero-filled memory and,
with flags, that the buffers the kernel only reads are read-only, then `#print axioms` of its
`safe_at` pinned by `#guard_msgs` to `propext`, `Classical.choice` and `Quot.sound`; else the
reason it has none (the witness unresolved, the importer's refusal, a parameter the witness does
not match, a launch with a third dimension).
With `some a` for `imported`, the file is the one an earlier `mojo_import … as a` imported (a
module that imports one file twice defines its blocks or its module twice): no `mojo_import`,
`P` is `a.prog`, and the `example` pins `a.prog.sha256`. -/
def theoremOf (bytes : ByteArray) (sha k root path wit : String) (origin : Origin)
    (imported : Option String := Option.none) : Except String (String × String) := do
  if wit.startsWith "unresolved: " then throw s!"the witness: {wit}"
  let w ← parseWit wit
  let m ← match parse bytes >>= Module.expand with
    | .ok m => pure m
    | .error e => throw (oneLine s!"importer refusal: {e}")
  let P ← match m.check sha with
    | .ok P => pure P
    | .error e => throw (oneLine s!"importer refusal: {e}")
  let some i := m.funcs.findIdx? (·.name == k) | throw s!"no function {k} in the file"
  let some fn := m.funcs[i]? | throw s!"no function {k} in the file"
  let [gx, gy, gz] := w.grid | throw "the witness gives no grid"
  let [bx, by', bz] := w.block | throw "the witness gives no block"
  unless gz == 1 && bz == 1 do
    throw s!"the witness: a launch of grid z {gz} and block z {bz} (launch2 has two dimensions)"
  let args ← (argsText fn.params w.args).mapError (s!"the witness: " ++ ·)
  let bufs := w.args.filterMap fun a => match a with
    | .inl (c, n, _) => some s!"({c}, List.replicate {n} 0)"
    | .inr _ => Option.none
  let ro := readOnly P fn w.args
  let roT := if ro.isEmpty then "" else s!"\n      [{", ".intercalate (ro.map toString)}]"
  let roD := if ro.isEmpty then "" else ",\nthe buffers the kernel only reads read-only"
  let name := s!"safe_{ident k}"
  let a := imported.getD s!"ir_{sha.take 12}"
  let argT := ",\n     ".intercalate args
  let bufT := ",\n       ".intercalate bufs
  let pin := s!"example : {a}.prog.sha256 = \"{sha}\" := rfl\n\n"
  let head := match imported with
    | some _ => pin
    | none => s!"set_option mojo_import.root \"{root}\" in\nmojo_import \"{path}\" as {a}\n\n{pin}"
  let doc := s!"/-! `{name}.safe_at`:\nthe IR's kernel `@{k}`\n\
    safe at {origin.text}\n(`launch2 {gx} {gy} {bx} {by'}`, its buffer sizes and integer \
    arguments), zero-filled memory\n(`Witness.mem`: every cell 0{roD}), not the test's data. -/\n\n"
  return (name, s!"{head}{doc}mojo_safe {name} :=\n    {a}.prog {a}.fn_{i}\n  \
    at (launch2 {gx} {gy} {bx} {by'})\n    \
    [{argT}]\n    (Witness.mem {a}.prog.layout\n      [{bufT}]{roT})\n    \
    Kernel.SepChoice (fun _ _ => 0) (Witness.mem_bytesIn _ _) (Witness.mem_free _ _)\n\n\
    /-- info: '{name}.safe_at' depends on axioms:\n[propext, Classical.choice, Quot.sound] -/\n\
    #guard_msgs (whitespace := lax) in\n#print axioms {name}.safe_at\n")

/-- The completion record of a theorem file whose theorem is `name` and whose bytes before it
have the SHA-256 `d`: its last command, an `#eval` that prints the line `witness check complete:
<name> <d>` only when `<name>.safe_at` is in the environment and depends on no axiom but
`propext`, `Classical.choice` and `Quot.sound` (`Lean.collectAxioms`). Lean runs the file's
commands in order, so a check stopped before its end prints none, and a check of another file
prints that file's digest: the witness step (scripts/sweep_witness.py, `record`) credits a check
only when its log holds this line. -/
def completion (name d : String) : String :=
  s!"\n#eval show Lean.Elab.Command.CommandElabM Unit from do\n  \
    if (← Lean.getEnv).contains `{name}.safe_at &&\n      \
    (← Lean.collectAxioms `{name}.safe_at).all\n      \
    (#[``propext, ``Classical.choice, ``Quot.sound].contains ·) then\n    \
    IO.println \"witness check complete: {name} {d}\"\n"

/-- The self-test's check of `completion`: its text for the name `n` and the digest `d`, the
record the witness step's `record` (scripts/sweep_witness.py) parses and its self-test's
`theorem_file` writes; a drift of either side is a difference here or there. -/
def completionCase : List String :=
  let want := "\n#eval show Lean.Elab.Command.CommandElabM Unit from do\n  \
    if (← Lean.getEnv).contains `n.safe_at &&\n      (← Lean.collectAxioms `n.safe_at).all\n      \
    (#[``propext, ``Classical.choice, ``Quot.sound].contains ·) then\n    \
    IO.println \"witness check complete: n d\"\n"
  if completion "n" "d" == want then [] else
    [s!"self-test: completion: {completion "n" "d"}, not {want}"]

/-- The header of a theorem file `--theorems` writes: MojoProof/Kernels/SafeCmd.lean (which
imports MojoProof/Kernels/FootDec.lean, the footprint's route) and MojoProof/Kernels/Witness.lean
(the memory and its two premises). -/
def theoremHeader : String :=
  "import MojoProof.Kernels.SafeCmd\nimport MojoProof.Kernels.Witness\n\n\
    open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym\n\n"

/-- The theorems of `<state>/witness.tsv`'s rows (`file, sha256, kernel, witness`; the files
under `files`): each file read once and hashed (a digest other than the row's is the row's
reason, and nothing is generated for it), copied with its digest to `<state>/theorems/` and its
`MANIFEST.tsv` (the bytes hashed are the bytes the theorem imports), its theorem
(`theoremOf`, under the header `theoremHeader`, then its completion record, `completion`)
written to `<state>/theorems/<the file's SHA-256>.lean`; `<state>/theorems.tsv` gets a row
`file, sha256, kernel, name, theorem, reason` for each (`theorem` the file's digest, `-` with the
reason when there is none). The rows with a theorem and those without. -/
def theoremsAll (state files : String) : IO (Nat × Nat) := do
  let dir := System.FilePath.mk state / "theorems"
  IO.FS.createDirAll dir
  let root := (← IO.FS.realPath dir).toString
  let mut out := "file\tsha256\tkernel\tname\ttheorem\treason\n"
  let mut man := "path\tsha256\n"
  let mut n := 0
  let mut absent := 0
  for r in ← rows (System.FilePath.mk state / "witness.tsv") do
    let [f, sha, k, wit] := r | continue
    let bytes ← IO.FS.readBinFile (System.FilePath.mk files / f)
    let d := SHA256.hex bytes
    let res := if d != sha then .error s!"{f}: bytes at digest {d}, witness.tsv records {sha}"
      else theoremOf bytes d k root f wit .test
    match res with
    | .ok (name, text) =>
      IO.FS.writeBinFile (dir / f) bytes
      man := man ++ s!"{f}\t{d}\n"
      let body := theoremHeader ++ text
      let full := body ++ completion name (SHA256.hex body.toUTF8)
      let td := SHA256.hex full.toUTF8
      IO.FS.writeFile (dir / s!"{td}.lean") full
      out := out ++ s!"{f}\t{sha}\t{k}\t{name}\t{td}\t-\n"
      n := n + 1
    | .error e =>
      out := out ++ s!"{f}\t{sha}\t{k}\t-\t-\t{oneLine e}\n"
      absent := absent + 1
  IO.FS.writeFile (dir / "MANIFEST.tsv") man
  IO.FS.writeFile (System.FilePath.mk state / "theorems.tsv") out
  return (n, absent)

/-- The kept file of the witness cases: the bitonic step (`True`) of tests/sweep/483e1348/. -/
def witPath : String := "483e1348/test_argsort_bitonic_global_step_True_06300ccc.nvptx.ll"

/-- The witness cases of the self-test: (the file under tests/sweep/, its kernel, the witness
text, the launch's origin, the alias of an earlier import of it, `some` the start of the reason,
or `none` for a theorem whose text MojoProofTest/SweepWitness.lean holds, which the build
checks): the bitonic step at MojoProofTest/SweepSafe.lean's reduced launch, supplied by hand (2
blocks of 4 threads, 8 cells of 8 bytes, `n = 8`, `j = 1`, `k = 2`; SweepSafe.lean's `bt`
imports the file), a proved theorem; `vector_addition` of max/examples/gpu-functions at that
example's own launch, as the witness step reads it (2 blocks of 5 threads, three buffers of 10
`float32` cells, `size = 10`; its bytes are tests/corpus/vadd's, which MojoProof/Kernels.lean
imports as `Kernels.vadd`), a proved theorem; `vector_addition` of max/examples/gpu-intro at
that example's own launch (4 blocks of 256 threads, three buffers of 1000 `float32` cells, no
count; MojoProof/Kernels/VaddIntro.lean imports the file as `Kernels.vaddIntro`), a proved theorem
on the footprint's route; an unresolved witness; a witness with one argument
more than the kernel's parameters; a buffer at an integer parameter; a launch with a third
dimension. -/
def witCases : List (String × String × String × Origin × Option String × Option String) :=
  let k := "bitonic_global_step_True_06300ccc"
  let bt := some "MojoProofTest.SweepSafe.bt"
  [(witPath, k, "grid 2 1 1; block 4 1 1; buf 8 8 8; buf 8 8 8; int 8; int 1; int 2", .hand, bt,
    none),
   ("483e1348/vector_addition_vector_addition_vector_addition6A6A_793e5fe36a195e73.nvptx.ll",
    "vector_addition_vector_addition6A6A_793e5fe36a195e73",
    "grid 2 1 1; block 5 1 1; buf 4 10; buf 4 10; buf 4 10; int 10", .test,
    some "MojoProof.Kernels.vadd", none),
   ("483e1348/vector_addition_vector_addition_vector_addition6A6A_4343bce2f2bfb847.nvptx.ll",
    "vector_addition_vector_addition6A6A_4343bce2f2bfb847",
    "grid 4 1 1; block 256 1 1; buf 4 1000; buf 4 1000; buf 4 1000", .test,
    some "MojoProof.Kernels.vaddIntro", none),
   (witPath, k, "unresolved: n (bound nowhere in max/kernels/src/nn/argsort.mojo)", .test, none,
    some "the witness: unresolved: n (bound nowhere"),
   (witPath, k, "grid 2 1 1; block 4 1 1; buf 8 8 8; buf 8 8 8; int 8; int 1; int 2; int 3",
    .test, none, some "the witness: the launch passes 6 arguments, the kernel has 5 parameters"),
   (witPath, k, "grid 2 1 1; block 4 1 1; buf 8 8 8; buf 8 8 8; buf 8 8; int 1; int 2", .test,
    none, some "the witness: argument 3 (a buffer) does not match parameter 3"),
   (witPath, k, "grid 2 1 2; block 4 1 1; buf 8 8 8; buf 8 8 8; int 8; int 1; int 2", .test, none,
    some "the witness: a launch of grid z 2")]

/-- The witness cases' differences (`witCases`): a theorem's text must be in MojoProofTest/
SweepWitness.lean (so the build checked it: `#guard_msgs` pins its axioms), a reason must start
as given; and the text of the first case as `--theorems` writes it (its file imported, the
test's origin) must follow its `mojo_import` with the `example` that pins the digest, and say
the test's origin. -/
def witnessCase : IO (List String) := do
  let held ← IO.FS.readFile "MojoProofTest/SweepWitness.lean"
  let mut bad := []
  for (p, k, w, o, imp, want) in witCases do
    let b ← IO.FS.readBinFile ("tests/sweep" / p)
    match theoremOf b (SHA256.hex b) k "tests/sweep" p w o imp, want with
    | .ok (_, t), none =>
      unless (held.splitOn t).length > 1 do
        bad := bad ++ [s!"self-test: witness {w}: its theorem is not in \
          MojoProofTest/SweepWitness.lean:\n{t}"]
    | .error e, some r =>
      unless e.startsWith r do bad := bad ++ [s!"self-test: witness {w}: {e}, not {r}…"]
    | .ok (_, t), some r => bad := bad ++ [s!"self-test: witness {w}: a theorem, not {r}…:\n{t}"]
    | .error e, none => bad := bad ++ [s!"self-test: witness {w}: {e}, not a theorem"]
  let some (p, k, w, _, _, _) := witCases.head? | return bad ++ ["self-test: no witness case"]
  let b ← IO.FS.readBinFile ("tests/sweep" / p)
  let d := SHA256.hex b
  let a := s!"ir_{d.take 12}"
  let want := s!"mojo_import \"{p}\" as {a}\n\nexample : {a}.prog.sha256 = \"{d}\" := rfl\n\n\
    /-! `safe_{k}.safe_at`:\nthe IR's kernel `@{k}`\nsafe at {Origin.test.text}\n"
  match theoremOf b d k "tests/sweep" p w .test with
  | .ok (_, t) =>
    unless (t.splitOn want).length > 1 do
      bad := bad ++ [s!"self-test: witness {w}, its file imported: no digest pin and origin \
        after its import:\n{t}"]
  | .error e => bad := bad ++ [s!"self-test: witness {w}, its file imported: {e}"]
  return bad

/-- The footprint route's case of the self-test: the read-only flags (`readOnly`) in the text of
the three proved cases of `witCases`: each `vector_addition`'s (gpu-functions' and gpu-intro's),
`[true, true, false]` after its buffers (its inputs, which it only reads, read-only and its output
writable, so `mojo_safe` takes the footprint's route), and the bitonic step's none (each of its
buffers is read and written). -/
def routeCase : IO (List String) := do
  let mut bad := []
  for (p, k, w, o, imp, _) in witCases.take 3 do
    let b ← IO.FS.readBinFile ("tests/sweep" / p)
    let want := if k.startsWith "vector_addition" then some "[true, true, false])" else none
    match theoremOf b (SHA256.hex b) k "tests/sweep" p w o imp with
    | .ok (_, t) =>
      let flagged := (t.splitOn "]\n      [true").length > 1 ||
        (t.splitOn "]\n      [false").length > 1
      let ok : Bool := match want with
        | some f => decide ((t.splitOn s!"]\n      {f}\n").length > 1)
        | none => !flagged
      unless ok do
        bad := bad ++ [s!"self-test: route {k}: the flags in its text are not {want}:\n{t}"]
    | .error e => bad := bad ++ [s!"self-test: route {k}: {e}"]
  return bad

/-- Run the attempt at every file of `<state>/kept.tsv` whose bytes' digest has no row of
`<state>/attempts.tsv` at the revision (`attemptAll`), optionally one shard `<i>/<k>` of them;
or the self-test; or `--theorems`; or `--text` (the module docstring). -/
def run (args : List String) : IO UInt32 := do
  if args == ["--self-test"] then
    let mut bad := 0
    for (sha, k, rev, f) in reuseCases do
      let g := (reusable reusePrev sha k rev).bind (·.head?)
      unless g == f do
        IO.println s!"self-test: reusable {sha} {k} {rev}: {g}, not {f}"; bad := bad + 1
    for (p, k, o, r) in selfTest do
      let path : System.FilePath := "tests/corpus" / p
      unless ← path.pathExists do
        IO.println s!"self-test: {p} is missing"; bad := bad + 1; continue
      let bytes ← IO.FS.readBinFile path
      match attempt bytes (SHA256.hex bytes) k with
      | .ok (o', r') =>
        unless o' == o && r'.startsWith r do
          IO.println s!"self-test: {p}: {o'}: {r'}, not {o}: {r}…"; bad := bad + 1
      | .error e => IO.println s!"self-test: {p}: {e}, not {o}: {r}…"; bad := bad + 1
    for e in (← entryCase) ++ (← staleCase) ++ (← staleShardCase) ++ (← raceCase) ++ walkCase ++
        (← witnessCase) ++ (← routeCase) ++ completionCase do
      IO.println e; bad := bad + 1
    IO.println s!"self-test: {bad} differences"
    return if bad == 0 then 0 else 1
  if let ["--theorems", state, files] := args then
    let (n, absent) ← theoremsAll state files
    IO.println s!"{n} theorems written to {System.FilePath.mk state / "theorems"}, {absent} rows \
      with none (theorems.tsv gives the reason)"
    return 0
  if let "--text" :: root :: path :: k :: wit :: o :: imp := args then
    let origin ← match o with
      | "test" => pure Origin.test
      | "hand" => pure Origin.hand
      | _ => IO.eprintln s!"--text: the origin is `test` or `hand`, not {o}"; return 2
    let bytes ← IO.FS.readBinFile (System.FilePath.mk root / path)
    match theoremOf bytes (SHA256.hex bytes) k root path wit origin imp.head? with
    | .ok (_, t) => IO.print t; return 0
    | .error e => IO.eprintln e; return 1
  let (state, files, rev, shard) ← match args with
    | [s, f, r] => pure (s, f, r, none)
    | [s, f, r, sh] =>
      match sh.splitOn "/" |>.map String.toNat? with
      | [some i, some k] =>
        if i < k then pure (s, f, r, some (i, k))
        else IO.println "usage: SafeSweep.lean <state> <files> <revision> [<i>/<k>]"; return 2
      | _ => IO.println "usage: SafeSweep.lean <state> <files> <revision> [<i>/<k>]"; return 2
    | _ => IO.println "usage: SafeSweep.lean <state> <files> <revision> [<i>/<k>]"; return 2
  let (n, reused, kept) ← try attemptAll state files rev shard
    catch e => IO.eprintln e; return 1
  let part := match shard with
    | some (i, k) => s!", shard {i}/{k}"
    | none => ""
  IO.println s!"{n} attempts at revision {rev}, tree {← tree}{part}, {reused} reused, {kept} rows \
    kept from {System.FilePath.mk state / "attempts.tsv"}"
  return 0

end SafeSweep

/-- The script's entry point (`SafeSweep.run`). -/
def main (args : List String) : IO UInt32 := SafeSweep.run args
