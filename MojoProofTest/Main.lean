import MojoProof.LLVM.Import
import MojoProof.LLVM.Printer
import MojoProofTest.Eval
import MojoProofTest.Gpu

/-!
# The test runner (`lake test`)

1. SHA-256 against the FIPS 180-4 example vectors.
2. Refusals: inputs outside the subset are refused with the construct named (and the neighbours
   of a refused branch to the entry block, of a refused `phi` in the entry block, of a refused
   `store void`, of the refused parameters, `alloca` and `getelementptr` of types with no size and
   of the refused alignments, without the refused construct, are accepted: `#guard`s). At build
   time (`#guard_msgs`): a type with no size written inside a constant operand is refused, the
   constant `getelementptr ([0 x void], ptr null, i64 0)` as a `store`'s value (`unsizedGep`) and
   inside each other constant form and place (`constForms`), each accepted with `[0 x i8]`.
3. The corpus: for every file in `tests/corpus/MANIFEST.tsv`, the SHA-256 equals the manifest's,
   the file parses, printing it gives the file's tokens (`printDiff`), `parse (print m) = m`, and
   the closure check either accepts it or refuses it with exactly the reason listed in
   `tests/corpus/REFUSALS.tsv` (and every listed file is refused).
4. The evaluator on `vector_addition` and `tiled_matmul` (`MojoProofTest.Eval`).

Exits with status 1 on any failure. With the first argument `gpu`, it is instead the comparison of
a GPU run with the evaluator, `MojoProofTest.Gpu.main` on the other arguments, compiled (the
run of `lean --run tests/gpu/Compare.lean` interprets it).
-/

open MojoProof MojoProof.LLVM

/-- Example vectors of FIPS 180-4 (and the empty message). -/
def shaVectors : List (String × String) :=
  [("", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
   ("abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
   ("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")]

/-- A kernel whose loop's back edge is a branch to the entry block `%entry`, which LLVM's verifier
refuses (the entry block has no predecessors) and `Module.check` refuses. -/
def entryBranch : String :=
  "define ptx_kernel void @k(ptr %0) {\nentry:\n  %v = load i32, ptr %0, align 4\n" ++
  "  %c = icmp eq i32 %v, 7\n  br i1 %c, label %done, label %set\nset:\n" ++
  "  store i32 7, ptr %0, align 4\n  br label %entry\ndone:\n  ret void\n}\n"

/-- `entryBranch`'s neighbour without the branch to the entry block: the entry block branches to a
loop header `%head`, the back edge's target, and the importer accepts it. -/
def entryBranchTwin : String :=
  "define ptx_kernel void @k(ptr %0) {\nentry:\n  br label %head\nhead:\n" ++
  "  %v = load i32, ptr %0, align 4\n  %c = icmp eq i32 %v, 7\n" ++
  "  br i1 %c, label %done, label %set\nset:\n  store i32 7, ptr %0, align 4\n" ++
  "  br label %head\ndone:\n  ret void\n}\n"

#guard importBytes entryBranchTwin.toUTF8 matches .ok _

/-- A kernel whose entry block starts with a `phi`, which LangRef ("Functions") forbids (the entry
block has no predecessors) and `Module.check` refuses. -/
def entryPhi : String :=
  "define ptx_kernel void @k() {\nentry:\n  %v = phi i32 [0, %dead]\n  ret void\n" ++
  "dead:\n  ret void\n}\n"

/-- `entryPhi`'s neighbour with the `phi` in a loop header `%head` after the entry block, which
the importer accepts. -/
def entryPhiTwin : String :=
  "define ptx_kernel void @k(ptr %0) {\nentry:\n  br label %head\nhead:\n" ++
  "  %i = phi i32 [0, %entry], [%j, %head]\n  store i32 %i, ptr %0, align 4\n" ++
  "  %j = add i32 %i, 1\n  %c = icmp eq i32 %j, 4\n  br i1 %c, label %done, label %head\n" ++
  "done:\n  ret void\n}\n"

#guard importBytes entryPhiTwin.toUTF8 matches .ok _

/-- A kernel storing `v` of type `t` through its argument. -/
def storeText (t v : String) : String :=
  s!"define ptx_kernel void @k(ptr %0) \{\n  store {t} {v}, ptr %0, align 1\n  ret void\n}\n"

-- The `i8` neighbour of the refused `store void` kernels is accepted.
#guard importBytes (storeText "i8" "0").toUTF8 matches .ok _

/-- A kernel with parameters `ps` and body `b` (before its `ret void`). -/
def kernelText (ps b : String) : String :=
  s!"define ptx_kernel void @k({ps}) \{\n{b}  ret void\n}\n"

-- The neighbours of the refused types with no size and alignments, with a sized type (`[0 x i8]`)
-- or an alignment LangRef allows (`2 ^ 32`, the largest; 0 on a global, the ABI alignment), are
-- accepted.
#guard importBytes (kernelText "ptr byval([0 x i8]) %0" "").toUTF8 matches .ok _
#guard importBytes (kernelText "ptr %0" "  %p = alloca [0 x i8], align 1\n").toUTF8 matches .ok _
#guard importBytes (kernelText "ptr %0" "  store i8 1, ptr %0, align 4294967296\n").toUTF8 matches
  .ok _
#guard importBytes ("@g = internal addrspace(3) global i8 undef, align 0\n" ++
  kernelText "ptr %0" "").toUTF8 matches .ok _

/-- The importer's verdict on the module text `s`: `ok`, or its refusal message. -/
def importMsg (s : String) : String :=
  match importBytes s.toUTF8 with
  | .ok _ => "ok"
  | .error e => e

/-- A kernel `@k(ptr %out)` storing the constant `c` of type `t` through `%out`. -/
def constStore (t c : String) : String :=
  s!"define ptx_kernel void @k(ptr %out) \{\nentry:\n  store {t} {c}, ptr %out, align 8\n" ++
  "  ret void\n}\n"

/-- The constant `getelementptr` of source type `t` from `null` by `i64 0`. -/
def nullGep (t : String) : String := s!"getelementptr ({t}, ptr null, i64 0)"

/-- A kernel storing a constant `getelementptr` of source type `[0 x void]`, which has no size
(LangRef, "Array Type"), though both of the `store`'s operands are of type `ptr`; it is
`constStore "ptr" (nullGep "[0 x void]")`. -/
def unsizedGep : String :=
  "define ptx_kernel void @k(ptr %out) {\nentry:\n" ++
  "  store ptr getelementptr ([0 x void], ptr null, i64 0), ptr %out, align 8\n  ret void\n}\n"

#guard unsizedGep = constStore "ptr" (nullGep "[0 x void]")

/--
info: "operand or result of type [0 x void], which has no size, in '@k' (block '%entry',
statement 0)"
-/
#guard_msgs (whitespace := lax) in
#eval importMsg unsizedGep

/-- info: "ok" -/
#guard_msgs in
#eval importMsg (constStore "ptr" (nullGep "[0 x i8]"))

/-- Module texts holding the constant `nullGep t` in each other form the importer's traversal of
constants reaches (`Value.tys`), by name: as the base and, through `ptrtoint`, the index of another
constant `getelementptr`; under a cast; as the element of a vector, an array and a struct constant
and of a `splat`; as a call's argument; as a returned value; through `ptrtoint` and `trunc` as a
conditional branch's condition; and in a global's initializer. -/
def constForms (t : String) : List (String × String) :=
  let g := nullGep t
  [("gep base", constStore "ptr" s!"getelementptr (i8, ptr {g}, i64 1)"),
   ("gep index", constStore "ptr" s!"getelementptr (i8, ptr null, i64 ptrtoint (ptr {g} to i64))"),
   ("cast", constStore "i64" s!"ptrtoint (ptr {g} to i64)"),
   ("vector", constStore "<1 x ptr>" s!"<ptr {g}>"),
   ("array", constStore "[1 x ptr]" s!"[ptr {g}]"),
   ("struct", constStore "{ ptr }" s!"\{ ptr {g} }"),
   ("splat", constStore "<2 x ptr>" s!"splat (ptr {g})"),
   ("call", "define void @h(ptr %p) {\n  ret void\n}\n" ++
     kernelText "ptr %out" s!"  call void @h(ptr {g})\n"),
   ("ret", s!"define ptr @f() \{\n  ret ptr {g}\n}\n"),
   ("br", s!"define void @f() \{\n  br i1 trunc (i64 ptrtoint (ptr {g} to i64) to i1), " ++
     "label %a, label %b\na:\n  ret void\nb:\n  ret void\n}\n"),
   ("global", s!"@q = global ptr {g}\n")]

/--
info: [("gep base", "operand or result of type [0 x void], which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("gep index", "operand or result of type [0 x void], which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("cast", "operand or result of type [0 x void], which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("vector", "operand or result of type [0 x void], which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("array", "operand or result of type [0 x void], which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("struct", "operand or result of type [0 x void], which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("splat", "operand or result of type [0 x void], which has no size, in '@k'
  (block '%entry', statement 0)"),
  ("call", "operand or result of type [0 x void], which has no size, in '@k'
  (block '%0', statement 0)"),
  ("ret", "terminator operand of type [0 x void], which has no size, in '@f' (block '%0')"),
  ("br", "terminator operand of type [0 x void], which has no size, in '@f' (block '%0')"),
  ("global", "initializer of global '@q' holds type [0 x void], which has no size")]
-/
#guard_msgs (whitespace := lax) in
#eval (constForms "[0 x void]").map fun (n, s) => (n, importMsg s)

-- With the sized source type `[0 x i8]`, every form is accepted.
#guard (constForms "[0 x i8]").all fun (_, s) => importMsg s == "ok"

/-- Inputs outside the subset, with a fragment the refusal must contain. -/
def refusals : List (String × String) :=
  [("define void @f() {\n  invoke void @g()\n  ret void\n}", "unsupported instruction 'invoke'"),
   ("@g = global <{ i32 }> zeroinitializer", "unsupported type 'packed struct'"),
   ("@g = global <2 x { i32 }> zeroinitializer", "unsupported vector type"),
   ("@g = global <2 x <2 x i8>> zeroinitializer", "unsupported vector type"),
   ("@g = global <0 x i32> zeroinitializer", "unsupported vector type"),
   ("define void @f() {\n  %1 = load atomic i32, ptr null acquire, align 4\n  ret void\n}",
    "unsupported instruction 'load atomic'"),
   ("declare void @f(ptr inalloca(i32))", "unsupported attribute 'inalloca'"),
   ("define void @f() {\n  %1 = tail call i32 @g()\n  ret void\n}",
    "unsupported instruction 'tail'"),
   ("define void @f() {\n  call void @g()\n  ret void\n}", "call to undeclared function '@g'"),
   ("declare float @llvm.sqrt.f32(float)", "unsupported intrinsic '@llvm.sqrt.f32'"),
   ("declare i32 @llvm.smax.i64(i64, i64)", "unsupported intrinsic '@llvm.smax.i64'"),
   ("declare float @llvm.smax.f32(float, float)", "unsupported intrinsic '@llvm.smax.f32'"),
   ("define void @f() {\n  call void asm sideeffect \"exit;\", \"\"()\n  ret void\n}",
    "unsupported inline asm \"exit;\""),
   ("target datalayout = \"E-i64:64\"", "unsupported datalayout specification 'E'"),
   ("target datalayout = \"e-p:64:64:64:32\"",
    "unsupported datalayout specification 'p:64:64:64:32'"),
   ("target datalayout = \"e-a:64\"", "unsupported datalayout specification 'a:64'"),
   ("define void @f(i32 %0, i32 %\"0\") {\n  ret void\n}", "quoted numeric name \"0\""),
   ("declare void @\"1\"()", "quoted numeric name \"1\""),
   ("define void @f() {\n  br label %1, !llvm.loop !0\n1:\n  ret void\n}\n!0 = !{}",
    "unsupported metadata attachment on a terminator"),
   ("define void @f(i32 %a, i32 %a) {\n  ret void\n}", "'%a in @f' defined twice"),
   ("define void @f(i32 %0) {\n0:\n  ret void\n}", "'%0 in @f' defined twice"),
   ("declare void @f()\ndeclare void @f()", "'@f' defined twice"),
   ("@f = external addrspace(3) global i32\ndeclare void @f()", "'@f' defined twice"),
   ("!0 = !{}\n!0 = !{}", "'!0' defined twice"),
   ("@g = global ptr %x", "local name '%x' outside a function"),
   ("@g = global float fpext (half 0xH7E00 to float)",
    "unsupported constant expression 'fpext'"),
   ("define void @f(i8 %0, ptr %1) {\n  store i8 %0, ptr getelementptr (i8, ptr %1, i8 %0)\n" ++
    "  ret void\n}", "local name in a constant"),
   ("define void @f(i8 %0, ptr %1) {\n  store <1 x i8> <i8 %0>, ptr %1\n  ret void\n}",
    "local name in a constant"),
   (entryBranch, "branch from '%set' to the entry block '%entry' in '@k'"),
   (entryPhi, "phi in the entry block '%entry' of '@k'"),
   (storeText "void" "poison", "store of type void, which has no size, in '@k'"),
   (storeText "void" "undef", "store of type void, which has no size, in '@k'"),
   ("define ptx_kernel void @k(ptr %0) {\n  %v = load void, ptr %0, align 1\n  ret void\n}\n",
    "load of type void, which has no size, in '@k'"),
   ("define void @f(i32 %0) {\n  switch i32 %0, label %2 [\n    i32 0, label %1\n  ]\n2:\n" ++
    "  ret void\n}", "branch from '%1' to the entry block '%1' in '@f'"),
   (kernelText "ptr byval([0 x void]) %0" "",
    "parameter of type [0 x void], which has no size, in '@k'"),
   (kernelText "ptr sret({ i32, void }) %0" "",
    "parameter of type { i32, void }, which has no size, in '@k'"),
   (kernelText "void %0" "", "parameter of type void, which has no size, in '@k'"),
   (kernelText "ptr %0" "  %p = alloca [0 x void], align 1\n",
    "alloca of type [0 x void], which has no size, in '@k'"),
   (kernelText "ptr %0" "  %p = alloca { i32, void }, align 4\n",
    "alloca of type { i32, void }, which has no size, in '@k'"),
   (kernelText "ptr %0" "  %p = getelementptr [0 x void], ptr %0, i64 0\n",
    "operand or result of type [0 x void], which has no size, in '@k'"),
   (kernelText "ptr %0" "  %v = extractvalue { i32, [0 x void] } undef, 0\n",
    "operand or result of type { i32, [0 x void] }, which has no size, in '@k'"),
   ("@g = internal addrspace(3) global [0 x void] undef, align 1\n" ++ kernelText "ptr %0" "",
    "global '@g' of type [0 x void], which has no size"),
   (kernelText "ptr %0" "  store i8 1, ptr %0, align 8589934592\n",
    "alignment 8589934592 of store is not a power of two at most 2^32"),
   (kernelText "ptr %0" "  store i8 1, ptr %0, align 3\n",
    "alignment 3 of store is not a power of two at most 2^32"),
   (kernelText "ptr %0" "  %v = load i8, ptr %0, align 3\n",
    "alignment 3 of load is not a power of two at most 2^32"),
   (kernelText "ptr %0" "  %p = alloca i8, align 3\n",
    "alignment 3 of alloca is not a power of two at most 2^32"),
   (kernelText "ptr %0" "  %v = atomicrmw add ptr %0, i32 1 monotonic, align 3\n",
    "alignment 3 of atomicrmw is not a power of two at most 2^32"),
   (kernelText "ptr align 3 %0" "",
    "alignment 3 of an align attribute is not a power of two at most 2^32"),
   ("@g = internal addrspace(3) global i8 undef, align 3\n" ++ kernelText "ptr %0" "",
    "alignment 3 of global @g is not a power of two at most 2^32")]

/-- The tab-separated rows of a file without its header. -/
def rows (path : System.FilePath) : IO (List (List String)) := do
  let ls := (← IO.FS.lines path).toList.filter (· ≠ "")
  return (ls.drop 1).map (·.splitOn "\t")

/-- The test driver `lake test` runs, on the corpus directory `args` names (default
`tests/corpus`): the SHA-256 vectors, the importer's refusals, and for every `MANIFEST.tsv` row its
digest, its parse, print and reparse, and its import or its listed refusal; then the evaluation
tests. Exit code 0 when every check passes, 1 otherwise. With the first argument `gpu`,
`MojoProofTest.Gpu.main` on the other arguments. -/
def main (args : List String) : IO UInt32 := do
  if args.head? == some "gpu" then return ← MojoProofTest.Gpu.main args.tail
  let root : System.FilePath := args.headD "tests/corpus"
  let mut fails : Array String := #[]
  for (msg, d) in shaVectors do
    let h := SHA256.hex msg.toUTF8
    unless h = d do fails := fails.push s!"sha256 \"{msg}\": {h}"
  for (src, frag) in refusals do
    match importBytes src.toUTF8 with
    | .ok _ => fails := fails.push s!"accepted: {src}"
    | .error e =>
      unless (e.splitOn frag).length > 1 do fails := fails.push s!"refusal '{e}' lacks '{frag}'"
  let listed := (← rows (root / "REFUSALS.tsv")).filterMap fun
    | [p, r] => some (p, r)
    | _ => none
  let manifest ← rows (root / "MANIFEST.tsv")
  let mut refused : Array (String × String) := #[]
  let mut ok := 0
  for row in manifest do
    let (p, sha) := (row.headD "", (row.drop 1).headD "")
    let bytes ← IO.FS.readBinFile (root / p)
    let h := SHA256.hex bytes
    unless h = sha do fails := fails.push s!"{p}: sha256 {h}, manifest {sha}"
    match parse bytes with
    | .error e => fails := fails.push s!"{p}: {e}"
    | .ok m =>
      if let some l := printDiff bytes m then
        fails := fails.push s!"{p}: the printed module's tokens differ from the file's at line {l}"
      match parse (print m).toUTF8 with
      | .error e => fails := fails.push s!"{p}: printed text does not parse: {e}"
      | .ok m' => unless m == m' do fails := fails.push s!"{p}: round trip changed the module"
      match m.check h with
      | .ok _ => ok := ok + 1
      | .error e => refused := refused.push (p, e)
  for (p, e) in refused do
    unless listed.contains (p, e) do fails := fails.push s!"{p}: refused but not listed: {e}"
  for (p, r) in listed do
    unless refused.contains (p, r) do fails := fails.push s!"{p}: listed refusal did not occur: {r}"
  fails := fails ++ (← MojoProofTest.evalTests)
  IO.println s!"sha256 vectors: {shaVectors.length}; refusal tests: {refusals.length}"
  IO.println s!"corpus: {manifest.length} files, {ok} imported, {refused.size} refused (listed)"
  for f in fails do IO.eprintln s!"FAIL {f}"
  if fails.isEmpty then IO.println "all tests passed"; return 0
  else IO.eprintln s!"{fails.size} failures"; return 1
