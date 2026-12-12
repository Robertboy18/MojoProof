import MojoProofTest.ImportText

/-!
# Numbered names: the parser's counters and the importer's and the start's checks

Tests of how a numbered name (`%n`, a label `n:`, `@n`) is read from text and checked in a module
built otherwise, each refused text or module with its reason and its accepted neighbours; the
words of each refusal of a text are those of `llvm-as` 24.0.0git:

* a quoted name of digits and `_` (`%"1_2"`, `%"0_0"`, `%"1_"`) is a named value and moves no
  counter (`Parser.define` reads a number by `Sem.digits`), so the next unnamed parameter is `%0`,
  and a `ret` of `%13` is refused as a use of no definition;
* numbered globals and functions share one counter of the module (`Parser.defineGlob`): `@1` after
  `@2`, a global, a defined or a declared function, is refused at its line; `@0` then `@2` (a
  number skipped) is accepted; a function `@0` before a global `@1` is read, and refused by the
  importer, as the printer writes the globals first (`Module.globNumsBad`);
* a declaration's parameters are counted as a definition's (`Parser.header`): `(i64, i64 %0)` and
  `(i32 %1, i32 %0)` are refused, `(i32, i32 %1)` and `(i32 %a, i32, i32 %1)` accepted, an unnamed
  one left unnamed;
* `@4294967295`, a global or a function, is refused by the lexer (`Lexer.sigName`), and
  `@4294967294` accepted;
* a module built otherwise with a global or function named `4294967296`, `4294967295` or `00`, or
  with `@2` before `@1`, is refused by the importer and by the start (`Module.globNumsBad` in
  `Module.mdBad`); one with a global or function name twice, a local named `4294967296`,
  `4294967295` or with a number not above the one before it, or a block or parameter named as a
  result, is refused by the importer
  (`Module.namesBad`) and started (the start reads a local by its index and a global by the first
  of its name); the printed text of each refused module is refused by the parser, and that of each
  accepted neighbour read;
* in a module built otherwise, a statement with no result name whose instruction has a result is
  printed unnamed and takes the next number (`Func.numNames`, `Parser.hasResult`), so a numbered
  result after it below that number is refused by the importer; a `store` and a `void` call take
  none;
* an empty name or one with a NUL, of a local, a global or a function, and a local whose index its
  function's name table lacks (printed `%""`), are refused by the importer (`Lexer.nameBad` in
  `Module.namesBad`) and started; a name the printer quotes (`"a b"`) is read back;
* a quoted label (`"1_2":`, `"a b":`) is a named block and moves no counter (`Parser.label?`); an
  empty one, one with a NUL and one of digits (`"5":`) are refused;
* a `;` comment ends at the first LF or CR byte, so the statement after `; note` and a lone CR is
  read, as both `llvm-as` read it; CR LF line ends and a lone CR between statements read as LF
  ones, a comment at the end of the file with no line end is read, a CR in a `/* */` comment or a
  string is kept there, and a line is counted at each LF; an error inside a quoted string or
  name (unterminated, or not UTF-8) is at the failing byte's line;
* a module built otherwise with a named metadata of the empty name, which the printer writes
  `! = !{}`, is refused by the importer and by the start (`MD.namedWhy`), and its printed text by
  the parser; every other name tried (a leading digit, a NUL, a backslash, a space, a non-ASCII
  letter, a leading `-`, `$`, `.` or `_`) is printed with `\XX` escapes, accepted and read back as
  the same name, as both `llvm-as` read those texts; `!llvm\2Ex`, the name `llvm.x`, is refused
  by the prefix rule.
-/

namespace MojoProofTest.ImportNames

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.StartDecls (importMsg)
open MojoProofTest.ImportText (modMsg textMod)
open MojoProofTest.FootEdges (hasText)

/-- The parser's result on text `s`: `"ok"` or its reason. -/
def parseMsg (s : String) : String :=
  match parse s.toUTF8 with
  | .ok _ => "ok"
  | .error e => e

/-- The names of the parameters of the first function the parser reads from text `s`, each
looked up in its table (`none` for an unnamed one); `[]` if the parser refuses `s`. -/
def paramNames (s : String) : List (Option String) :=
  match parse s.toUTF8 with
  | .ok m => match m.funcs[0]? with
    | some f => f.params.map fun p => p.name.map (f.names.getD · "")
    | none => []
  | .error _ => []

/-- The parser's result on the printed text of module `m` (`print`): `"ok"` or its reason. -/
def reparse (m : Module) : String := parseMsg (print m)

/-- `Func.check` of the function `@g` of module `m`: `"ok"`, the fault, or `no function`. -/
def startMsg (m : Module) (g : String) : String :=
  match m.funcs.toList.find? (·.name == g) with
  | some F => match F.check m with
    | .ok () => "ok"
    | .error e => MojoProofTest.SymLifetime.faultStr e
  | none => "no function"

/-! ## A quoted name of digits and `_` is named -/

/-- `define i32 @f(i32 %"<q>", i32)` returning `%<r>`. -/
def quoted (q r : String) : String :=
  s!"define i32 @f(i32 %\"{q}\", i32) \{\nentry:\n  ret i32 %{r}\n}\n"

#guard paramNames (quoted "1_2" "0") == [some "1_2", some "0"]
#guard importMsg (quoted "1_2" "0") == "ok"
#guard hasText (importMsg (quoted "1_2" "13")) "%13, which no parameter or statement defines"
#guard paramNames (quoted "0_0" "0") == [some "0_0", some "0"]
#guard hasText (importMsg (quoted "0_0" "1")) "%1, which no parameter or statement defines"
#guard paramNames (quoted "1_" "0") == [some "1_", some "0"]
#guard hasText (importMsg (quoted "1_" "2")) "%2, which no parameter or statement defines"
-- the neighbour: a numbered parameter moves the counter past it
#guard paramNames "define i32 @f(i32 %12, i32) {\nentry:\n  ret i32 %13\n}\n" ==
  [some "12", some "13"]
#guard importMsg "define i32 @f(i32 %12, i32) {\nentry:\n  ret i32 %13\n}\n" == "ok"

/-! ## Globals and functions share one counter -/

/-- The global `@<n> = addrspace(1) global i32 0, align 4`, a line. -/
def glob (n : String) : String := s!"@{n} = addrspace(1) global i32 0, align 4\n"

#guard parseMsg (glob "0" ++ glob "2" ++ glob "1") ==
  "line 3: global '@1' expected to be numbered '@3' or greater"
#guard parseMsg (glob "0" ++ glob "2" ++ "define void @1() {\n  ret void\n}\n") ==
  "line 3: function '@1' expected to be numbered '@3' or greater"
#guard parseMsg (glob "0" ++ glob "2" ++ "declare void @1()\n") ==
  "line 3: function '@1' expected to be numbered '@3' or greater"
#guard parseMsg (glob "1" ++ "define void @0() {\n  ret void\n}\n") ==
  "line 2: function '@0' expected to be numbered '@2' or greater"
#guard parseMsg (glob "0" ++ glob "0") ==
  "line 2: global '@0' expected to be numbered '@1' or greater"
-- a number skipped, and numbers in order, are read and imported
#guard importMsg (glob "0" ++ glob "2") == "ok"
#guard importMsg (glob "0" ++ glob "1" ++ "define void @2() {\n  ret void\n}\n") == "ok"
-- a function `@0` before a global `@1` is read; the printer writes the global first, so the
-- importer refuses the module
#guard parseMsg ("define void @0() {\n  ret void\n}\n" ++ glob "1") == "ok"
#guard hasText (importMsg ("define void @0() {\n  ret void\n}\n" ++ glob "1"))
  "'@0' expected to be numbered '@2' or greater"
#guard hasText (reparse (textMod ("define void @0() {\n  ret void\n}\n" ++ glob "1")))
  "function '@0' expected to be numbered '@2' or greater"

/-! ## A declaration's parameters are counted -/

#guard parseMsg "declare i64 @llvm.smax.i64(i64, i64 %0)\n" ==
  "line 1: '%0' expected to be numbered '%1' or greater"
#guard parseMsg "declare void @g(i32 %1, i32 %0)\n" ==
  "line 1: '%0' expected to be numbered '%2' or greater"
#guard parseMsg "declare i64 @llvm.smax.i64(i64 %0, i64 %1)\n" == "ok"
#guard paramNames "declare void @g(i32, i32 %1)\n" == [none, some "1"]
#guard paramNames "declare void @g(i32 %1)\n" == [some "1"]
#guard paramNames "declare void @g(i32 %a, i32, i32 %1)\n" == [some "a", none, some "1"]
#guard reparse (textMod "declare void @g(i32 %a, i32, i32 %1)\n") == "ok"
#guard printDiff "declare void @g(i32 %a, i32, i32 %1)\n".toUTF8
  (textMod "declare void @g(i32 %a, i32, i32 %1)\n") == none

/-! ## `@4294967295` is no number to `llvm-as` -/

#guard parseMsg "define void @4294967295() {\n  ret void\n}\n" ==
  "line 1: unsupported: '@4294967295', which llvm-as reads as no number"
#guard parseMsg "define void @4294967294() {\n  ret void\n}\n" == "ok"

/-! ## Modules built otherwise -/

/-- A kernel `@k` of one parameter `%0` and one result `%r`, with the global `@g` before it. -/
def kText : String :=
  glob "g" ++ "define ptx_kernel void @k(ptr addrspace(1) %0) {\nentry:\n  %r = add i32 1, 1\n\
    ret void\n}\n"

/-- The module of `kText`. -/
def kMod : Module := textMod kText

/-- `kMod`'s global `@g`. -/
def g0 : Global := kMod.globals[0]!

/-- `kMod` with the globals `g0` named `ns`, in order. -/
def withGlobs (ns : List String) : Module :=
  { kMod with globals := (ns.map fun n => { g0 with name := n }).toArray }

/-- `kMod` with the global's name `n`. -/
def withGlob (n : String) : Module := withGlobs [n]

/-- `kMod` with the function's name `n`. -/
def withFunc (n : String) : Module := { kMod with funcs := kMod.funcs.map ({ · with name := n }) }

/-- `kMod` with the local name `a` of `@k` (`%r` or the block `entry`) renamed `b`. -/
def withLocal (a b : String) : Module :=
  { kMod with funcs := kMod.funcs.map fun f =>
      { f with names := f.names.map fun n => if n == a then b else n } }

#guard modMsg kMod == "ok" && startMsg kMod "k" == "ok" && reparse kMod == "ok"
-- numbered global and function names: refused by the importer and by the start
#guard hasText (modMsg (withGlob "4294967296"))
  "'@4294967296', which the lexer refuses: invalid value number 4294967296 (too large)"
#guard hasText (startMsg (withGlob "4294967296") "k") "'@4294967296', which the lexer refuses"
#guard hasText (reparse (withGlob "4294967296")) "invalid value number 4294967296 (too large)"
#guard hasText (modMsg (withGlob "4294967295"))
  "'@4294967295', which the lexer refuses: '@4294967295', which llvm-as reads as no number"
#guard hasText (startMsg (withGlob "4294967295") "k") "which llvm-as reads as no number"
#guard hasText (reparse (withGlob "4294967295")) "which llvm-as reads as no number"
#guard hasText (modMsg (withGlob "00")) "'@00' is the number 0 written with a leading zero"
#guard hasText (startMsg (withGlob "00") "k") "'@00' is the number 0 written with a leading zero"
#guard hasText (modMsg (withGlobs ["2", "1"])) "'@1' expected to be numbered '@3' or greater"
#guard hasText (startMsg (withGlobs ["2", "1"]) "k") "'@1' expected to be numbered '@3' or greater"
#guard hasText (reparse (withGlobs ["2", "1"]))
  "global '@1' expected to be numbered '@3' or greater"
#guard hasText (modMsg (withFunc "4294967296")) "'@4294967296', which the lexer refuses"
#guard hasText (startMsg (withFunc "4294967296") "4294967296")
  "'@4294967296', which the lexer refuses"
#guard hasText (modMsg (withFunc "4294967295")) "which llvm-as reads as no number"
-- the neighbours: numbered names in order, a number skipped
#guard modMsg (withGlob "0") == "ok" && startMsg (withGlob "0") "k" == "ok"
#guard reparse (withGlob "0") == "ok"
#guard modMsg (withGlobs ["1", "3"]) == "ok" && startMsg (withGlobs ["1", "3"]) "k" == "ok"
#guard modMsg (withGlob "4294967294") == "ok" && reparse (withGlob "4294967294") == "ok"
#guard modMsg { withFunc "1" with globals := #[{ g0 with name := "0" }] } == "ok"
-- a global or function name twice: refused by the importer; started
#guard hasText (modMsg { kMod with globals := #[g0, { g0 with init := some (.int 1) }] })
  "'@g' is defined twice"
#guard startMsg { kMod with globals := #[g0, { g0 with init := some (.int 1) }] } "k" == "ok"
#guard reparse { kMod with globals := #[g0, { g0 with init := some (.int 1) }] } ==
  "'@g' defined twice"
#guard hasText (modMsg (withGlob "k")) "'@k' is defined twice"
#guard reparse (withGlob "k") == "'@k' defined twice"
-- a local's numbered name: refused by the importer; started
#guard hasText (modMsg (withLocal "r" "4294967296"))
  "'%4294967296' in @k, which the lexer refuses: invalid value number 4294967296 (too large)"
#guard startMsg (withLocal "r" "4294967296") "k" == "ok"
#guard hasText (reparse (withLocal "r" "4294967296")) "invalid value number 4294967296 (too large)"
#guard hasText (modMsg (withLocal "r" "4294967295"))
  "'%4294967295' in @k, which the lexer refuses: '%4294967295', which llvm-as reads as no number"
#guard hasText (modMsg (withLocal "entry" "4294967296")) "'%4294967296' in @k"
#guard hasText (modMsg (withLocal "r" "0")) "'%0' in @k expected to be numbered '%1' or greater"
#guard hasText (reparse (withLocal "r" "0")) "'%0' expected to be numbered '%1' or greater"
#guard hasText (modMsg (withLocal "r" "01"))
  "'%01' in @k is the number 1 written with a leading zero"
-- the neighbours: a local numbered in order
#guard modMsg (withLocal "r" "1") == "ok" && reparse (withLocal "r" "1") == "ok"
#guard modMsg (withLocal "entry" "1") == "ok"
-- a local name twice, a block or the parameter named as the result: refused by the importer;
-- started
#guard hasText (modMsg (withLocal "entry" "r"))
  "'%r' in @k is defined twice (llvm-as: \"multiple definition of local value named 'r'\")"
#guard startMsg (withLocal "entry" "r") "k" == "ok"
#guard reparse (withLocal "entry" "r") == "'%r in @k' defined twice"
#guard hasText (modMsg (withLocal "0" "r")) "'%r' in @k is defined twice"
#guard startMsg (withLocal "0" "r") "k" == "ok"
#guard reparse (withLocal "0" "r") == "'%r in @k' defined twice"
#guard hasText (modMsg (withLocal "0" "entry")) "'%entry' in @k is defined twice"
-- a declaration's unnamed parameter takes the next number: one that does not fit is refused
#guard numberedBad '%' " in @f" 0 [some "4294967294", none] ==
  some "unsupported: an unnamed parameter or result numbered 4294967295 in @f, which llvm-as \
    reads as no number"
#guard numberedBad '%' " in @f" 0 [some "4294967293", none] == none

/-! ## An unnamed result takes the next number -/

/-- The global `@g`, the functions `fns`, and a kernel `@k` of the parameter `%0` whose block runs
`pre`, then `%<n> = add i32 1, 1`. -/
def slotText (pre : String) (n : String := "1") (fns : String := "") : String :=
  glob "g" ++ fns ++ "define ptx_kernel void @k(ptr addrspace(1) %0) {\nentry:\n" ++ pre ++
    s!"  %{n} = add i32 1, 1\n  ret void\n}\n"

/-- The module of `slotText pre n fns` with the first statement of `@k` given no result name. -/
def unnamed (pre : String) (n : String := "1") (fns : String := "") : Module :=
  let m := textMod (slotText pre n fns)
  { m with funcs := m.funcs.map fun f => if f.name != "k" then f else
      { f with blocks := f.blocks.modify 0 fun b =>
          { b with stmts := b.stmts.modify 0 ({ · with res := none }) } } }

/-- A defined function `@h` returning `void`. -/
def hVoid : String := "define void @h() {\n  ret void\n}\n"
/-- A defined function `@h` returning `i32`. -/
def hInt : String := "define i32 @h() {\n  ret i32 0\n}\n"

-- an `add` with no result name is printed unnamed and read as `%1`, so the `%1` after it is
-- refused, as both llvm-as refuse its printed text ("instruction expected to be numbered '%2'")
#guard hasText (modMsg (unnamed "  %x = add i32 1, 1\n"))
  "'%1' in @k expected to be numbered '%2' or greater"
#guard startMsg (unnamed "  %x = add i32 1, 1\n") "k" == "ok"
#guard reparse (unnamed "  %x = add i32 1, 1\n") ==
  "line 7: '%1' expected to be numbered '%2' or greater"
-- the same for a call that returns a value
#guard hasText (modMsg (unnamed "  %x = call i32 @h()\n" "1" hInt))
  "'%1' in @k expected to be numbered '%2' or greater"
#guard hasText (reparse (unnamed "  %x = call i32 @h()\n" "1" hInt))
  "'%1' expected to be numbered '%2' or greater"
-- the neighbours: the next result numbered `%2`; a `store` and a `void` call, which take no
-- number (both llvm-as read each printed text)
#guard modMsg (unnamed "  %x = add i32 1, 1\n" "2") == "ok"
#guard reparse (unnamed "  %x = add i32 1, 1\n" "2") == "ok"
#guard modMsg (unnamed "  %x = call i32 @h()\n" "2" hInt) == "ok"
#guard modMsg (unnamed "  store i32 1, ptr addrspace(1) %0, align 4\n") == "ok"
#guard reparse (unnamed "  store i32 1, ptr addrspace(1) %0, align 4\n") == "ok"
#guard modMsg (unnamed "  call void @h()\n" "1" hVoid) == "ok"
#guard reparse (unnamed "  call void @h()\n" "1" hVoid) == "ok"

/-! ## A name the lexer refuses -/

-- An empty name or one with a NUL, of the result, the parameter, the block, the global and the
-- function: refused by the importer, started; the printed text (`%""`, `%"a\00b"`, `"":`, `@""`)
-- is refused by the lexer and the parser. Both llvm-as refuse a NUL ("NUL character is not
-- allowed in names", 24.0.0git) and read an empty name as the next unnamed value.
/-- The modules of `kMod` with the name `n` at each place, each with its function's name. -/
def renamed (n : String) : List (Module × String) :=
  [(withLocal "r" n, "k"), (withLocal "0" n, "k"), (withLocal "entry" n, "k"), (withGlob n, "k"),
   (withFunc n, n)]

#guard ["", "a\x00b"].all fun n => (renamed n).all fun (m, f) =>
  hasText (modMsg m) "which the lexer refuses after" &&
    hasText (modMsg m) "empty name or NUL in a name" && startMsg m f == "ok" &&
    hasText (reparse m) "empty name or NUL in a name"
#guard modMsg (withLocal "r" "") == "unsupported: the name \"\" of a local in @k, which the lexer \
  refuses after '%': empty name or NUL in a name"
#guard hasText (modMsg (withLocal "entry" "a\x00b"))
  "of a local in @k, which the lexer refuses after '%'"
#guard modMsg (withGlob "") == "unsupported: the name \"\" of a global or function, which the \
  lexer refuses after '@': empty name or NUL in a name"
#guard hasText (modMsg (withFunc "a\x00b")) "of a global or function, which the lexer refuses"
-- a name the printer quotes (`%"a b"`, `"a b":`, `@"a b"`): accepted and read back
#guard [withLocal "r" "a b", withLocal "0" "a b", withLocal "entry" "a b", withGlob "a b",
  withFunc "a b"].all fun m => modMsg m == "ok" && reparse m == "ok"

-- a local whose index its function's table lacks: the printer writes `%""`
/-- `kMod` with `@k`'s name table lacking its last entry, `%r`'s. -/
def absent : Module :=
  { kMod with funcs := kMod.funcs.map fun f => { f with names := f.names.pop } }

#guard hasText (modMsg absent) "the local %2 defined in @k has no name in the function's table"
#guard reparse absent == "line 6: empty name or NUL in a name"

/-! ## A quoted label is a named block -/

/-- `define i32 @f(i32 %a)` of one block labeled `<l>` that returns `%<r> = add i32 %a, 1`. -/
def lab (l : String) (r : String := "0") : String :=
  s!"define i32 @f(i32 %a) \{\n{l}:\n  %{r} = add i32 %a, 1\n  ret i32 %{r}\n}\n"

-- `"1_2":` is the block named `1_2` and moves no counter: the next result is `%0` (both llvm-as),
-- or above it (24.0.0git reads `%13` with the numbers skipped; 15.0.7 refuses it: "instruction
-- expected to be numbered '%0'"); its printed text writes it `1_2:`
#guard importMsg (lab "\"1_2\"") == "ok"
#guard importMsg (lab "\"1_2\"" "13") == "ok"
#guard ((textMod (lab "\"1_2\"")).funcs[0]!.names.contains "1_2")
#guard hasText (print (textMod (lab "\"1_2\""))) "\n1_2:\n"
#guard printDiff (lab "\"1_2\"").toUTF8 (textMod (lab "\"1_2\"")) == none
-- a label the printer quotes: read, printed quoted, read back (both llvm-as read `"a b":`)
#guard importMsg (lab "\"a b\"") == "ok"
#guard printDiff (lab "\"a b\"").toUTF8 (textMod (lab "\"a b\"")) == none
-- refused: the empty label (both llvm-as read it as the unnamed block `%0`), one with a NUL (both
-- refuse it) and one of digits (24.0.0git reads `"5":` as the block named `5`)
#guard parseMsg (lab "\"\"") == "line 2: empty name or NUL in a name"
#guard parseMsg (lab "\"a\\00b\"") == "line 2: empty name or NUL in a name"
#guard parseMsg (lab "\"5\"") == "line 2: quoted numeric name \"5\" (LLVM tells it from 5)"
#guard importMsg (lab "x") == "ok"

/-! ## A comment ends at LF or CR -/

/-- A kernel `@k` of the parameter `%p` whose one block runs `body`, then `}`. -/
def kBody (body : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %p) {\nentry:\n" ++ body ++ "}\n"

/-- The statements of the first block of the first function of the text `s`, printed. -/
def stmtsOf (s : String) : List String :=
  match parse s.toUTF8 with
  | .ok m => match m.funcs[0]? >>= (·.blocks[0]?) with
    | some b => b.stmts.toList.map fun st => Printer.stmt (m.funcs[0]!.names) st
    | none => []
  | .error _ => []

/-- The kernel's one store, with its line end. -/
def store1 : String := "store i32 1, ptr addrspace(1) %p"

-- the comment `; note` ends at the lone CR, so the store after it is read, as both llvm-as read it
-- (`llvm-dis` of their output keeps the store); the printed text is that of the LF text
#guard stmtsOf (kBody s!"  ; note\r{store1}\n  ret void\n") == [s!"{store1}"]
#guard importMsg (kBody s!"  ; note\r{store1}\n  ret void\n") == "ok"
#guard print (textMod (kBody s!"  ; note\r{store1}\n  ret void\n")) ==
  print (textMod (kBody s!"  ; note\n  {store1}\n  ret void\n"))
#guard printDiff (kBody s!"  ; note\r{store1}\n  ret void\n").toUTF8
  (textMod (kBody s!"  ; note\r{store1}\n  ret void\n")) == none
-- the neighbours: CR LF line ends (a comment before the CR LF), a lone CR between statements, a
-- comment ending at LF and one at the end of the file with no line end, each read with the store
#guard stmtsOf ("define ptx_kernel void @k(ptr addrspace(1) %p) {\r\nentry:\r\n  " ++ store1 ++
  " ; c\r\n  ret void\r\n}\r\n") == [store1]
#guard stmtsOf (kBody s!"  {store1}\r  ret void\n") == [store1]
#guard stmtsOf (kBody s!"  ; note\n  {store1}\n  ret void\n") == [store1]
#guard stmtsOf (kBody s!"  {store1}\n  ret void\n" ++ "; end") == [store1]
#guard importMsg (kBody s!"  {store1}\n  ret void\n" ++ "; end") == "ok"
-- a CR inside a `/* */` comment is the comment's (24.0.0git reads the store after it; 15.0.7 reads
-- no `/*` comment there), and a CR inside a string is the string's
#guard stmtsOf (kBody s!"  /* a\rb */ {store1}\n  ret void\n") == [store1]
#guard ((parse ("source_filename = \"a\rb\"\n" ++ kBody "  ret void\n").toUTF8).toOption.bind
  (·.sourceFilename)) == some "a\rb"
-- a line is counted at each LF: a CR LF text's error is at the line of the LF text's, a lone-CR
-- text's at line 1 (both llvm-as: 3:3 and 1:3 at 15.0.7, the column after the CRs at 24.0.0git)
#guard parseMsg ("define ptx_kernel void @k(ptr addrspace(1) %p) {\r\nentry:\r\n  bogus\r\n  \
  ret void\r\n}\r\n") == parseMsg (kBody "  bogus\n  ret void\n")
#guard parseMsg ("define ptx_kernel void @k(ptr addrspace(1) %p) {\rentry:\r  bogus\r  ret void\r}\r") ==
  "line 1: unsupported instruction 'bogus'"
-- an unsupported instruction is refused at its opcode's line, not at the next token's (both
-- llvm-as: "4:3: error: expected instruction opcode")
#guard parseMsg "@\"ab\" = global i32 0\ndefine void @k() {\nentry:\n  bogus\n  ret void\n}\n" ==
  "line 4: unsupported instruction 'bogus'"
-- an LF inside a quoted name or string counts a line too: the `bogus` after a name, a metadata
-- string or a source file name with one LF inside is at line 3, after a CR LF inside a name at
-- line 3, after a lone CR inside one at line 2, and after a name with two LFs inside and a
-- metadata string with one at line 6, the lines both llvm-as give ("3:1: error: expected
-- top-level entity", "2:1", "6:1"); when the lexer counted no LF inside quotes, the first four
-- were at line 2 and the last at 3
#guard ["@\"a\nb\" = global i32 0\n", "!0 = !{!\"a\nb\"}\n", "source_filename = \"a\nb\"\n",
  "@\"a\r\nb\" = global i32 0\n"].all fun t =>
    parseMsg (t ++ "bogus\n") == "line 3: unsupported top-level entity 'bogus'"
#guard parseMsg "@\"a\rb\" = global i32 0\nbogus\n" ==
  "line 2: unsupported top-level entity 'bogus'"
#guard parseMsg "@\"a\n\nb\" = global i32 0\n!0 = !{!\"c\nd\"}\nbogus\n" ==
  "line 6: unsupported top-level entity 'bogus'"
-- the name keeps its LF (no token changes)
#guard (textMod "@\"a\nb\" = global i32 0\n").globals.toList.map (·.name) == ["a\nb"]
-- an error inside a quoted string or name is at the failing byte's line, as LLVM's lexer reports
-- it: an unterminated string, name or metadata string with one LF inside at line 2 (the end of the
-- file), with two at line 3; a string whose bytes after an LF are not UTF-8 at line 2, its closing
-- quote's; when the lexer counted no LF before the failing byte, each was at line 1. A quoted
-- name that `Lexer.quotedBad` refuses (a NUL after an LF) is at its sigil's line.
#guard ["source_filename = \"a\nb", "@\"a\nb = global i32 0", "!0 = !{!\"a\nb}"].map
  parseMsg == List.replicate 3 "line 2: unterminated string literal"
#guard parseMsg "source_filename = \"a\nb\nc" == "line 3: unterminated string literal"
#guard (match parse (("source_filename = \"a\n".toUTF8.push 0xFF) ++ "\"\n".toUTF8) with
  | .ok _ => "ok"
  | .error e => e) == "line 2: string literal is not valid UTF-8"
#guard parseMsg "@\"a\n\\00\" = global i32 0\n" == "line 1: empty name or NUL in a name"

/-! ## A named metadata's name is not empty -/

/-- `kMod` with the named metadata `!<r> = !{}` after its own. -/
def withRoot (r : String) : Module := { kMod with namedMD := kMod.namedMD.push (r, []) }

/-- The names of the named metadata the parser reads from the printed text of `m`, or `[]`. -/
def rootsBack (m : Module) : List String :=
  match parse (print m).toUTF8 with
  | .ok m' => m'.namedMD.toList.map fun (r : String × List Nat) => r.1
  | .error _ => []

-- the empty name: refused by the importer and by the start; its printed line `! = !{}` is refused
-- by the parser, as by both llvm-as ("expected integer")
#guard modMsg (withRoot "") == "not well formed: a named metadata of the empty name, printed \
  `! = !{…}`, which no parser reads back as a named metadata (LangRef, \"Named Metadata\": a \
  name is the metadata prefix and a string of characters; llvm-as: \"expected integer\")"
#guard hasText (startMsg (withRoot "") "k") "a named metadata of the empty name"
#guard hasText (print (withRoot "")) "\n! = !{}\n"
#guard reparse (withRoot "") == "line 10: unsupported top-level entity '!'"
-- every other name: printed with `\XX` escapes where a byte would not lex as itself, accepted,
-- started and read back as the same name (both llvm-as read each printed line and print it back)
#guard ["a", "1a", "a\x00b", "a\\b", "a b", "é", "-x", "$x", ".x", "_x", "\\"].all fun r =>
  modMsg (withRoot r) == "ok" && startMsg (withRoot r) "k" == "ok" &&
    rootsBack (withRoot r) == kMod.namedMD.toList.map (fun (q : String × List Nat) => q.1) ++ [r]
#guard (["1a", "a\x00b", "a\\b", "a b", "é", "\\"].map fun r =>
  ((print (withRoot r)).splitOn "\n").filter fun (l : String) => l.startsWith "!") ==
  [["!\\31a = !{}"], ["!a\\00b = !{}"], ["!a\\5Cb = !{}"], ["!a\\20b = !{}"],
    ["!\\C3\\A9 = !{}"], ["!\\5C = !{}"]]
-- a name of the prefix `llvm.` spelled by an escape is that name, refused by the prefix rule
#guard hasText (importMsg (kText ++ "!llvm\\2Ex = !{}\n"))
  "the named metadata !llvm.x, a name of the prefix 'llvm.'"

end MojoProofTest.ImportNames
