import MojoProof.Kernels

/-!
# Tests of `mojo_import`

The imported terms are usable in the kernel (their kernel names, function counts and block
constants, by `rfl`); the comparison that checks a term against the importer's program finds a
changed field (`Program.diff`); the comparison of the printed term with the file's tokens finds a
changed token and its line (`printDiff`); and the command refuses a file with no manifest row and
a file outside the subset, naming the construct, and a changed file: `tests/stale/k.ll` is a
kernel with a comment added after its manifest row was written (the row has the digest of the
file without it). The digest check alone is tested on a program (`digestError`). That functions
and blocks two imports share are defined once is checked by the gate's `DUPDEF` count.

`mojo_import`'s core (`quoteProgram`: the definitions, the evaluation check and the printed-token
check) runs on text by `#quote_text`, which pins the names the parser gave: an unnamed result after
a named entry block, used and discarded, and the unnamed parameters and blocks LLVM numbers, are
imported (the names the parser gives are the one normalization of the token check, `parseTokens`);
`%00` is `%0`, and so are `@00` and the label `01:` the decimal of their number; a valueless string
attribute (`"nvvm.grid_constant"`) is imported and printed back. A printed token that differs from
the text's is still refused: `i1 1`, which prints as `true`, and the spelling `"k"=""` of a
valueless attribute.
-/

namespace MojoProofTest

open MojoProof MojoProof.LLVM

example : Kernels.vadd.prog.kernels = ["vector_addition_vector_addition6A6A_793e5fe36a195e73"] ∧
    Kernels.vadd.prog.module.funcs.size = 4 := ⟨rfl, rfl⟩

example : Kernels.matmul.prog.kernels.length = 1 := rfl

example : Kernels.vadd.fn_0.blocks = #[Kernels.vadd.fn_0.b_0, Kernels.vadd.fn_0.b_1,
    Kernels.vadd.fn_0.b_2, Kernels.vadd.fn_0.b_3] ∧
    Kernels.vadd.fn_0.names[Kernels.vadd.fn_0.b_1.label]? = some "21" :=
  ⟨rfl, rfl⟩

#guard Program.diff Kernels.vadd.prog Kernels.vadd.prog == []
#guard Program.diff Kernels.vadd.prog { Kernels.vadd.prog with kernels := [] } == ["kernels"]

#guard digestError "p" Kernels.vadd.prog.sha256 Kernels.vadd.prog == none &&
  digestError "p" "00" Kernels.vadd.prog ==
    some s!"mojo_import: p has sha256 {Kernels.vadd.prog.sha256}, the manifest 00: the file changed"

#guard
  let text := "define void @f(i32 %0) {\n  %2 = add i32 %0, 1 ; one\n  ret void\n}\n"
  match parse text.toUTF8 with
  | .ok m => printDiff text.toUTF8 m == none &&
      printDiff (text.replace "add" "sub").toUTF8 m == some 2 &&
      printDiff (text.replace "ret void\n" "ret void\n  ret void\n").toUTF8 m == some 4
  | .error _ => false

open Lean Elab Command in
/-- `#quote_text "text"`: `mojo_import`'s core on the text, as `mojo_import` runs it on a file's
bytes: the importer (`importBytes`), then `quoteProgram`, which adds the definitions and checks
that the term evaluates to the importer's program and prints back to the text's tokens; the
definitions are then discarded (`withoutModifyingEnv`, as `#mojo_corpus` discards them, so no
program is recorded with a file), and the message is the first function's local names and its
parameters' attributes. -/
elab "#quote_text " t:str : command => do
  let bytes := t.getString.toUTF8
  match importBytes bytes with
  | .ok p =>
    unsafe withoutModifyingEnv (quoteProgram `text "text" bytes p)
    let f := p.module.funcs[0]!
    logInfo m!"{repr f.names} {repr (f.params.map (·.attrs))}"
  | .error e => throwError "mojo_import: text is outside the subset: {e}"

/-- info: #["entry", "0"] [] -/
#guard_msgs in
#quote_text "define i32 @f() {\nentry:\n  add i32 1, 2\n  ret i32 %0\n}\n"

/-- info: #["entry", "0"] [] -/
#guard_msgs in
#quote_text "define void @f() {\nentry:\n  add i32 1, 2\n  ret void\n}\n"

/-- info: #["0", "1", "2", "3", "4"] [[], []] -/
#guard_msgs in
#quote_text "define i32 @f(i32, i32 %1) {\n  add i32 %0, %1\n  br label %4\n\n  ret i32 %3\n}\n"

/-- info: #["entry", "0", "1"] [] -/
#guard_msgs in
#quote_text "@00 = global i32 0\ndefine ptr @f() {\nentry:\n  %00 = add i32 1, 2\n\
  br label %01\n01:\n  ret ptr @0\n}\n"

/--
info: #["0", "1"]
  [[MojoProof.LLVM.Attr.int "align" 64, MojoProof.LLVM.Attr.str "nvvm.grid_constant" ""]]
-/
#guard_msgs (whitespace := lax) in
#quote_text "define ptx_kernel void @k(ptr align 64 \"nvvm.grid_constant\" %0) {\n  ret void\n}\n"

/-- error: mojo_import: the printed term of text differs from the file at line 2 -/
#guard_msgs in
#quote_text "define i1 @f() {\n  ret i1 1\n}\n"

/-- error: mojo_import: the printed term of text differs from the file at line 1 -/
#guard_msgs in
#quote_text "define void @k(ptr \"nvvm.grid_constant\"=\"\" %0) {\n  ret void\n}\n"

/-- error: mojo_import: text is outside the subset: line 3: invalid value number 4294967296 (too
large) -/
#guard_msgs (whitespace := lax) in
#quote_text "define i32 @f() {\nentry:\n  %4294967296 = add i32 1, 2\n  ret i32 0\n}\n"

/-- error: mojo_import: vadd/none.ll has no row in tests/corpus/MANIFEST.tsv -/
#guard_msgs in
mojo_import "vadd/none.ll" as none

/--
error: mojo_import: mgemm/g_matmul_split_k_reduce_r2_w16_b256_gs_False_623520a3.nvptx.ll is
outside the subset: unsupported inline asm "cvt.rn.f16x2.e4m3x2 $0, $1;", "=r,h" in
'@matmul_split_k_reduce_r2_w16_b256_gs_False_623520a3'
-/
#guard_msgs (whitespace := lax) in
mojo_import "mgemm/g_matmul_split_k_reduce_r2_w16_b256_gs_False_623520a3.nvptx.ll" as refused

/--
error: mojo_import: k.ll has sha256
580ffd58c744f7cd264b6504e60083c7ab2535d4d70881c04faee079dbf7604f, the manifest
6266afcbca2e815512094bd6506d6b81e34233137742e8600e1443485d61e008: the file changed
-/
#guard_msgs (whitespace := lax) in
set_option mojo_import.root "tests/stale" in
mojo_import "k.ll" as stale

end MojoProofTest
