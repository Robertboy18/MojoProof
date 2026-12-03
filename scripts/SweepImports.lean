import Lean.Environment
import Lean.Elab.ParseImportsFast
import Lake.Build.Common
import Lake.Build.ModuleArtifacts

/-!
The compiled import closure of a Lean file's check, as Lean's loader follows it
(`importModulesCore`, Lean/Environment.lean at v4.36.0): from the modules the file's header
imports, each module's `.olean` found on the search path given (`findOLean`, as the loader finds
it) and read (`readModuleData`), its `imports` (the `ModuleData`'s own, not its source's)
followed, transitively. Each module is printed once, on a line `module<TAB>olean<TAB>imports`
(the imports space-separated, in their order); `-` for the `.olean` of a module the search path
has no `.olean` for (no imports followed), `!` and the error for one that cannot be read.
Arguments: the search path's directories, `--`, then the modules. Exit 1, with the error, on any
other failure.

With the argument `--record` instead, Lake's record of the files it built, against their bytes:
for each path read from the standard input, one a line (a file a module's check loads, its name
the module's stem and one of the loader's suffixes, `suffixes`), the line
`path<TAB>hash<TAB>trace's<TAB>hash file's<TAB>read`: the file's hash by Lake's own function for
a module output (`Lake.computeBinFileHash`, Lake/Build/Trace.lean:228, the one
`Lake.computeArtifact` calls through `fetchFileHash` when a module's build ends,
`Module.computeArtifacts`, Lake/Build/Module.lean:1015), the hash the module's `.trace` file
names for that output (its `outputs`, read by Lake's own parsers `BuildMetadata.fromJson?` and
`ModuleOutputDescrs.fromJson?`, as `readTraceFile` reads it; written by `buildAction`,
Lake/Build/Common.lean:307, with the outputs `Module.buildLean` returns) and the one of the
file's `.hash` file (`Hash.load?`; written by `fetchFileHash` as the build's outputs are hashed,
after `Module.buildLean` removed the old ones), each as Lake writes a hash (16 hexadecimal
digits); `-` for none (no trace, no such output in it, no `.hash` file), `!` for a trace Lake's
parsers refuse, and `!` with the error for a `.hash` file that is there but that Lake's parser
refuses or that cannot be read (`cachedHash`: Lake's `Hash.load?` gives none for both, as for
a missing one); then, for a file the trace names no hash for, `1` when Lean's loader reads it as
it imports the module and `0` when it does not (`reads`), and `1` for every other file.

With the argument `--headers`, the header of each Lean file whose path the standard input gives,
one a line, read by Lean's own header parser (`headerLine`), its line written and flushed before
the next path is read (sweep_closure.py's `Headers` writes a path and reads its line, one process
for a whole closure).
-/

open Lean

/-- The closure from `todo`, depth first, each module once (`seen`), its line appended to
`out`. -/
partial def walk : List Name → NameSet → Array String → IO (Array String)
  | [], _, out => return out
  | m :: rest, seen, out => do
    if seen.contains m then
      walk rest seen out
    else
      let f? ← try some <$> findOLean m catch _ => pure none
      match f? with
      | none => walk rest (seen.insert m) (out.push s!"{m}\t-\t")
      | some f =>
        if !(← f.pathExists) then
          walk rest (seen.insert m) (out.push s!"{m}\t-\t")
        else
          match ← (readModuleData f).toBaseIO with
          | .error e =>
            let why := " ".intercalate ((toString e).splitOn "\n")
            walk rest (seen.insert m) (out.push s!"{m}\t!\t{why}")
          | .ok (d, _) =>
            let is := d.imports.toList.map (·.module)
            walk (is ++ rest) (seen.insert m)
              (out.push s!"{m}\t{f}\t{" ".intercalate (is.map toString)}")

/-- The loader's suffixes (sweep_closure.py's `LOADER_FILES`), each with the output of a module's
build that Lake records for it (`Lake.ModuleOutputDescrs`), longest first. -/
def suffixes : List (String × (Lake.ModuleOutputDescrs → Option Lake.ArtifactDescr)) :=
  [(".olean.server", (·.oleanServer?)), (".olean.private", (·.oleanPrivate?)),
   (".ir.sig", (·.irSig?)), (".olean", (some ·.olean)), (".ir", (·.ir?))]

/-- Whether Lean's loader reads the file of the module path `base` (the file's path without its
suffix) and the suffix `x` when it imports the module (Lean/Environment.lean at v4.36.0, with no
artifacts given, as `lean` run on a file imports): an `.olean` always; an `.olean.server` and an
`.olean.private` only when the `.olean` is a `module`'s (`readModuleDataPartsOfMod`, :2443; an
`.olean` that cannot be read counts as one); an `.ir.sig` whenever it is there
(`readIRPartsOfMod`, :2458, when the module's IR is needed); an `.ir` only beside an `.ir.sig`
(the same). -/
def reads (base x : String) : IO Bool := do
  if x == ".olean.server" || x == ".olean.private" then
    match ← (readModuleData (base ++ ".olean")).toBaseIO with
    | .ok (d, _) => return d.isModule
    | .error _ => return true
  else if x == ".ir" then
    System.FilePath.pathExists (base ++ ".ir.sig")
  else
    return true

/-- The `.hash` file `h`'s hash, as `--record` writes it: the hash Lake's own parser reads from
its text (`Lake.Hash.ofString?`, the parser `Lake.Hash.load?` applies, Lake/Build/Trace.lean:155,
which gives none for a file that is missing, cannot be read or does not parse alike), `-` for a
file that is not there, and `!`, a space and the error for one that is there but cannot be read
or whose text the parser refuses (Lake would hash its output again; the snapshot's check refuses
it, sweep_closure.py's `recorded`). -/
def cachedHash (h : System.FilePath) : IO String := do
  match ← (IO.FS.readFile h).toBaseIO with
  | .ok text =>
    match Lake.Hash.ofString? text with
    | some x => return x.hex
    | none => return s!"! Lake's parser refuses its {text.utf8ByteSize} bytes (not 16 \
        hexadecimal digits)"
  | .error e =>
    if ← h.pathExists then
      let why := (toString e).map fun c => if c == '\t' || c == '\n' then ' ' else c
      return s!"! it cannot be read: {why}"
    else
      return "-"

/-- The line of `--record` for the file `f`. -/
def record (f : String) : IO String := do
  let h ← Lake.computeBinFileHash f
  let some (x, part) := suffixes.find? (f.endsWith ·.1)
    | return s!"{f}\t{h.hex}\t-\t-\t1"
  let base := (f.dropEnd x.length).toString
  let trace := base ++ ".trace"
  let traced ← match ← (IO.FS.readFile trace).toBaseIO with
    | .error _ => pure "-"
    | .ok text =>
      match Json.parse text >>= Lake.BuildMetadata.fromJson? with
      | .error _ => pure "!"
      | .ok d =>
        match d.outputs?.map Lake.ModuleOutputDescrs.fromJson? with
        | some (.ok o) => pure ((part o).map (·.hash.hex) |>.getD "-")
        | some (.error _) => pure "!"
        | none => pure "-"
  let cached ← cachedHash (f ++ ".hash")
  let read := traced != "-" || (← reads base x)
  return s!"{f}\t{h.hex}\t{traced}\t{cached}\t{if read then 1 else 0}"

/-- `--record`'s lines, for the paths of the standard input. -/
partial def records (s : IO.FS.Stream) : IO Unit := do
  let l ← s.getLine
  if l.isEmpty then return
  let f := l.trimAsciiEnd.toString
  unless f.isEmpty do IO.println (← record f)
  records s

/-- The line of `--headers` for the Lean file at the path `f`: its header read by Lean's own
header parser, `Lean.parseImports'` (Lean/Elab/ParseImportsFast.lean:251 at v4.36.0), on the
file's text, as Lake reads a module's imports before it builds the module
(`Module.recFetchInput`, Lake/Build/Module.lean:50, the call at :55): `f<TAB>ok<TAB>modules`, the
module of each of the header's imports in its order, space-separated (`Init` first, twice, for a
file that is no `prelude`: the parser adds it, `ParseImports.main`, :239), or `f<TAB>!<TAB>error`
for a file the parser refuses (its message, `file:line:column: why`, on one line) or that cannot
be read. -/
def headerLine (f : String) : IO String := do
  match ← (do Lean.parseImports' (← IO.FS.readFile f) f).toBaseIO with
  | .ok h => return s!"{f}\tok\t{" ".intercalate (h.imports.toList.map (toString ·.module))}"
  | .error e => return s!"{f}\t!\t{" ".intercalate ((toString e).splitOn "\n")}"

/-- `--headers`' lines, for the paths of the input `i` (each line without its line break), each
written to `o` and flushed before the next path is read. -/
partial def headers (i o : IO.FS.Stream) : IO Unit := do
  let l ← i.getLine
  if l.isEmpty then return
  let f := if l.endsWith "\n" then (l.dropEnd 1).toString else l
  unless f.isEmpty do
    o.putStrLn (← headerLine f)
    o.flush
  headers i o

def main (args : List String) : IO UInt32 := do
  try
    if args == ["--record"] then
      records (← IO.getStdin)
      return 0
    if args == ["--headers"] then
      headers (← IO.getStdin) (← IO.getStdout)
      return 0
    let (dirs, mods) := args.span (· != "--")
    searchPathRef.set (dirs.map System.FilePath.mk)
    for l in ← walk ((mods.drop 1).map String.toName) {} #[] do
      IO.println l
    return 0
  catch e =>
    IO.eprintln s!"imports: {e}"
    return 1
