import MojoProof.LLVM.Import
import MojoProof.Sym.Info
import MojoProof.Sym.KernelCmd
import MojoProof.Kernels.SafeCmd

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
`ptx_kernel` functions, the step refuses and writes nothing, so the keep step runs again before
any attempt. An attempt is keyed by (digest, kernel, revision): a kept row whose digest and
kernel have a row at `<revision>` in an existing `<state>/attempts.tsv` is not attempted again
(`reusable`), so the step resumes after a new compile and keep; a row at another revision, digest
or kernel is kept in the file and not reused, so a change to the importer or the block checker, or
a new keep of a changed file, attempts it again. Rows of the older formats (five columns, no
kernel; three) are dropped. With a fifth argument
`<i>/<k>` it attempts only the kept rows at the indices `i` modulo `k` and writes their new rows to
`<state>/attempts.<i>.tsv` (`scripts/safe_sweep.py attempt` starts the `k` processes and merges
them). The count it prints names the revision and the tree (`tree`, `git rev-parse HEAD`). The
steps:

1. the importer, as `mojo_import` runs it (`MojoProof.LLVM.parse`, then
   `MojoProof.LLVM.Module.check` at the file's SHA-256): on its error, `importer refusal` with
   its message;
2. the kept kernel (a `ptx_kernel` function of the program by its name, else the step refuses),
   block by block, by the block checker with both
   flags (`MojoProof.Sym.summarizeAt true`, with `fmul contract`), from after each block's `phi`s
   (`MojoProof.Sym.phiCount`): at the first block it refuses, `automation failure` with
   `outside the fragment: <opcode>:` and the block and statement (`MojoProof.Sym.refusalAt`,
   `MojoProof.Sym.refusedText`);
3. the branches between the summaries' exits (`MojoProof.Sym.Exit.succs`), depth first from the
   entry block: at a branch back to a block on the current path, `automation failure` with
   `a loop at block <label>` (`backEdge`: the spec-free mode would need the loop's invariant);
4. the spec-free mode, as `mojo_safe` runs it (MojoProof/Kernels/SafeCmd.lean, `mode`): the
   parameter clauses from the function (`MojoProof.Sym.clausesFor`; on its error, `automation
   failure` with `the mode: <error>`), each block's summary with both flags off
   (`MojoProof.Sym.summarizeAt false`, as `mojo_kernel` without `fmul contract` and `alloca`;
   at a block refused there, `the mode: block <label> needs fmul contract or alloca`), the
   paths from the entry block to `ret` (`MojoProof.Sym.kernelSegs`), and `coversEntry` on them,
   evaluated: when it is false, `the mode: the path checker does not accept the paths`; when it
   is true, `automation failure` with `the mode applies`: `Kernel.safe_of_admits` at that
   `coversEntry` is `MojoProof.Sem.Kernel.Safe` at the admission `Kernel.Admits` for every
   launch, arguments and memory, but the attempt chooses no launch, arguments or memory at which
   the admission holds (the witness), so the outcome is not `proved`.

No step proves anything and no outcome is `proved` or `counterexample`: the attempt measures how
far the per-kernel automation gets without a specification. A `mojo_safe … at` theorem of a test
module about a kept file does not change its row's outcome: the row stays an `automation failure`
and `scripts/safe_sweep.py table` names the theorem in the separate `theorem` column. With
`--self-test` it checks `reusable` at `reuseCases`, the attempt at the files of `tests/corpus/` it
names (`selfTest`), the entry (`entryCase`: a module of two kernels, `vector_addition` and one
that only returns, attempted at each by its name, and at a name of neither, refused), a stale
digest (`staleCase`: when a kept file's bytes have another digest than kept.tsv records, the step
refuses with an error naming the file and writes nothing) and a file that changes after its first
read (`raceCase`: the step reads it once and attempts the bytes it hashed), and exits 1 on a
difference.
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

/-- Step 4, the spec-free mode at kernel `fn` of program `P`: the outcome and reason (the module
docstring). -/
def mode (P : Program) (fn : Func) : String × String := Id.run do
  if let .error e := clausesFor fn.params then
    return ("automation failure", oneLine s!"the mode: {e}")
  let mut sums : Array Summary := #[]
  for b in fn.blocks do
    match summarizeAt false P fn b.label (phiCount fn b.label) (fun σ tm => σ.exitAt fn b.label tm)
        false with
    | some S => sums := sums.push S
    | none => return ("automation failure", s!"the mode: block \
        %{fn.names[b.label]?.getD (toString b.label)} needs fmul contract or alloca (the mode is \
        at both flags off)")
  let idx (l : Nat) : Nat := (fn.blocks.findIdx? (·.label == l)).getD fn.blocks.size
  let succ (i : Nat) : List Nat := ((sums.getD i default).exit.succs).map idx
  let lbl (i : Nat) : Nat := (fn.blocks.getD i default).label
  let some es := (kernelSegs succ (fun _ => false) (fn.blocks.size + 1) [] 0).toOption
    | return ("automation failure", "the mode: a loop (no invariant)")
  let paths := (es.filterMap fun (p, e) => if e.isNone then some p else none).map fun p =>
    p.map fun i => (lbl i, (sums.getD i default).obls, sums.getD i default)
  if !coversEntry P fn paths then
    return ("automation failure", s!"the mode: the path checker does not accept the \
      {paths.length} paths (coversEntry is false)")
  return ("automation failure", s!"the mode applies ({fn.blocks.size} blocks, {paths.length} \
    paths): coversEntry holds, so Kernel.safe_of_admits gives Kernel.Safe at the admission \
    Kernel.Admits; no admitted launch, arguments and memory are chosen")

/-- The outcome and reason of the attempt at kernel `k` (its name in the file, kept.tsv's
`kernel`) of the file with bytes `bytes` and SHA-256 digest `sha` (the module docstring's steps);
`.error` when the importer accepts the bytes and `k` is none of the program's `ptx_kernel`
functions (`Program.kernels`): the kept row does not describe the bytes, and no other kernel of
the file is attempted in its place. -/
def attempt (bytes : ByteArray) (sha k : String) : Except String (String × String) := do
  let m ← match parse bytes with
    | .ok m => pure m
    | .error e => return ("importer refusal", oneLine e)
  let P ← match m.check sha with
    | .ok P => pure P
    | .error e => return ("importer refusal", oneLine e)
  unless P.kernels.contains k do
    throw s!"kernel {k} is no ptx_kernel function of the file (its kernels: {P.kernels})"
  let some fn := m.funcs.find? (·.name == k) | return ("importer refusal", "no ptx_kernel body")
  let some b0 := fn.blocks[0]? | return ("importer refusal", "a kernel with no block")
  let mut succ : List (Nat × List Nat) := []
  for b in fn.blocks do
    let p0 := phiCount fn b.label
    match summarizeAt true P fn b.label p0 (fun σ tm => σ.exitAt fn b.label tm) true with
    | some S => succ := (b.label, S.exit.succs) :: succ
    | none =>
      let i := (refusalAt true true P fn b p0).getD b.stmts.size
      let t := refusedText fn b i
      let op := match b.stmts[i]? with
        | some _ => opcode ((t.splitOn ": ").drop 1 |> ": ".intercalate)
        | none => "terminator"
      let lbl := fn.names[b.label]?.getD (toString b.label)
      return ("automation failure", oneLine s!"outside the fragment: {op}: block %{lbl} {t}")
  let succOf (i : Nat) := (succ.lookup i).getD []
  let loop := ((backEdge succOf [] b0.label).run' #[]).run
  match loop with
  | some h =>
    return ("automation failure",
      s!"a loop at block %{fn.names[h]?.getD (toString h)}: the spec-free mode has no invariant")
  | none => return mode P fn

/-- The attempt's expected outcome at corpus files: the mode applies at `vector_addition`; the
naive matmul's kernel has its loop. Each a path under `tests/corpus/`, the kernel and the start of
the reason. -/
def selfTest : List (String × String × String × String) := [
  ("vadd/vadd_vector_addition_vector_addition6A6A_793e5fe36a195e73.nvptx.ll",
    "vector_addition_vector_addition6A6A_793e5fe36a195e73",
    "automation failure", "the mode applies (4 blocks, 2 paths)"),
  ("mgemm/g_matmul_kernel_naive_float32_float32_float32_True_16_16826c8c.nvptx.ll",
    "matmul_kernel_naive_float32_float32_float32_True_16_16826c8c",
    "automation failure", "a loop at block")]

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
`ptx_kernel` functions, it throws an error naming each such file and writes nothing (kept.tsv's
row, its function, kernel and corpus pick, describes the bytes that were kept, so the keep step
must run again). A file that changes after its read is not read again, so no bytes but those
hashed are attempted. Without a shard it writes `<state>/attempts.tsv` (the old rows, then the
new); with shard `(i, k)` it writes only the new rows to `<state>/attempts.<i>.tsv`
(`scripts/safe_sweep.py attempt` merges them). The number of attempts, of rows reused and of old
rows. -/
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
  for (r, j) in kept.zipIdx do
    let some f := r.head? | continue
    unless inShard shard j do continue
    let k := r[3]?.getD ""
    let sha := r[4]?.getD ""
    let bytes ← read (System.FilePath.mk files / f)
    let d := SHA256.hex bytes
    unless d == sha do
      stale := stale.push s!"{f}: bytes at digest {d}, kept.tsv records {sha}"; continue
    if (reusable prev d k rev).isSome then reused := reused + 1; continue
    match attempt bytes d k with
    | .ok (o, why) =>
      out := out ++ s!"{f}\t{d}\t{k}\t{rev}\t{o}\t{why}\n"
      n := n + 1
    | .error e => stale := stale.push s!"{f}: {e}"
  unless stale.isEmpty do
    throw <| IO.userError <| "\n".intercalate stale.toList ++
      "\nkept.tsv is stale: run `scripts/safe_sweep.py keep` again; nothing written"
  let dest := match shard with
    | some (i, _) => System.FilePath.mk state / s!"attempts.{i}.tsv"
    | none => att
  IO.FS.writeFile dest out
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

/-- Run the attempt at every file of `<state>/kept.tsv` whose bytes' digest has no row of
`<state>/attempts.tsv` at the revision (`attemptAll`), optionally one shard `<i>/<k>` of them,
or the self-test. -/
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
    for e in (← entryCase) ++ (← staleCase) ++ (← raceCase) do
      IO.println e; bad := bad + 1
    IO.println s!"self-test: {bad} differences"
    return if bad == 0 then 0 else 1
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
