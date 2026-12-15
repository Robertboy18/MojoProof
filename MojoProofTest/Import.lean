import MojoProof.Kernels

/-!
# Tests of `mojo_import`

The imported terms are usable in the kernel (their kernel names, function counts and block
constants, by `rfl`); the comparison that checks a term against the importer's program finds a
changed field (`Program.diff`); the comparison of the printed term with the file's tokens finds a
changed token and its line (`printDiff`); and the command refuses a file with no manifest row and
a file outside the subset, naming the construct, and a changed file: `tests/stale/k.ll` is a
kernel, after NVPTX's first layout line, with a comment added after its manifest row was written
(the row has the digest of the file without it). The digest check alone is tested on a program
(`digestError`). That functions and blocks two imports share are defined once is checked by the
gate's `DUPDEF` count.

`mojo_import`'s core (`quoteProgram`: the definitions, the evaluation check and the printed-token
check) runs on text by `#quote_text` (after NVPTX's first layout line), which pins the names the
parser gave: an unnamed result after a named entry block, used and discarded, and the unnamed
parameters and blocks LLVM numbers, are imported (the names the parser gives are a normalization
of the token check, `parseTokens`); `%00` is `%0`, and so are `@00` and the label `01:` the
decimal of their number; a valueless string attribute (`"nvvm.grid_constant"`) is imported and
printed back; `i1 1`, which prints as `true`, is imported, as the parser reports the spelling
(`St.spell`). A printed token that differs from the text's is still refused: the spelling `"k"=""`
of a valueless attribute.

A call's marker `tail`, which the printer does not write (the parser reports it, `St.drop`), is
imported in a function with no `alloca` and no `byval` parameter: on a call of an intrinsic with
no pointer argument, named or unnamed (as before), and now also on a call of a defined function,
of an intrinsic with a pointer argument (`llvm.nvvm.prefetch.tensormap.p0`) and of inline
assembly (Triton's predicated store), three calls the earlier rule refused (it read the marker
only on a call of an intrinsic whose arguments are all integers, floats or vectors of them). It
is refused, at the marker's line, in a function with an `alloca` and in one with a `byval`
parameter (two new refusals), and before an instruction that is no call (the refusal kept, its
message now "before an instruction other than 'call'"); `musttail` and `notail` stay refused.

The two function names LLVM's NVVMReflect pass replaces calls of are refused wherever the text
names them (`Parser.top`): a module that defines `@__nvvm_reflect` returning 0, calls it with the
string `"__CUDA_FTZ"` and sets the module flag "nvvm-reflect-ftz" to 1, at the definition's line,
though the same module with the function renamed is imported; a declaration alone; a call with
no declaration; an operand; and the name `@__nvvm_reflect_ocl`.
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
bytes, after NVPTX's first layout line (`Target.layoutLine`): the importer (`importBytes`), then
`quoteProgram`, which adds the definitions and checks
that the term evaluates to the importer's program and prints back to the text's tokens; the
definitions are then discarded (`withoutModifyingEnv`, as `#mojo_corpus` discards them, so no
program is recorded with a file), and the message is the first function's local names and its
parameters' attributes. -/
elab "#quote_text " t:str : command => do
  let bytes := (Target.nvptx.layoutLine ++ t.getString).toUTF8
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

/-- info: #["0"] [] -/
#guard_msgs in
#quote_text "define i1 @f() {\n  ret i1 1\n}\n"

/-- info: #["0", "1"] [] -/
#guard_msgs in
#quote_text "define i32 @f() {\n  %1 = tail call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
  ret i32 %1\n}\ndeclare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n"

/-- info: #["0", "1", "2"] [[]] -/
#guard_msgs in
#quote_text "define i64 @f(i64 %0) {\n  tail call i64 @llvm.smax.i64(i64 %0, i64 1)\n\
  ret i64 %2\n}\ndeclare i64 @llvm.smax.i64(i64, i64)\n"

/-- info: #["0", "1"] [] -/
#guard_msgs in
#quote_text "define i32 @f() {\n  %1 = tail call i32 @g()\n  ret i32 %1\n}\n\
  define i32 @g() {\n  ret i32 0\n}\n"

/-- info: #["0", "1"] [[]] -/
#guard_msgs in
#quote_text "define void @f(ptr %0) {\n  tail call void @llvm.nvvm.prefetch.tensormap.p0(ptr %0)\n\
  ret void\n}\ndeclare void @llvm.nvvm.prefetch.tensormap.p0(ptr readonly captures(none)) #0\n\
  attributes #0 = { nocallback nofree nosync nounwind willreturn memory(argmem: readwrite) }\n"

#guard_msgs (drop info) in
#quote_text "define void @f(i32 %0, ptr addrspace(1) %1, i1 %2) {\n  tail call void asm sideeffect \
  \"@$2 st.global.b32 [ $1 + 0 ], { $0 };\", \"r,l,b\"(i32 %0, ptr addrspace(1) %1, i1 %2)\n\
  ret void\n}\n"

/-- error: mojo_import: text is outside the subset: line 3: unsupported tail call in a function
with an alloca or a byval parameter (LangRef, "'call' Instruction": the marker implies "that the
callee does not access any value derived from the caller's stack frame", which this library does
not check) -/
#guard_msgs (whitespace := lax) in
#quote_text "define i32 @f() {\n  %1 = alloca i32\n  %2 = tail call i32 @g()\n  ret i32 %2\n}\n\
  define i32 @g() {\n  ret i32 0\n}\n"

/-- error: mojo_import: text is outside the subset: line 2: unsupported tail call in a function
with an alloca or a byval parameter (LangRef, "'call' Instruction": the marker implies "that the
callee does not access any value derived from the caller's stack frame", which this library does
not check) -/
#guard_msgs (whitespace := lax) in
#quote_text "define i32 @f(ptr byval(i32) %0) {\n  %2 = tail call i32 @g()\n  ret i32 %2\n}\n\
  define i32 @g() {\n  ret i32 0\n}\n"

/-- error: mojo_import: text is outside the subset: line 2: unsupported 'tail' before an
instruction other than 'call' -/
#guard_msgs (whitespace := lax) in
#quote_text "define i32 @f() {\n  %1 = tail add i32 1, 2\n  ret i32 %1\n}\n"

/-- error: mojo_import: text is outside the subset: line 2: unsupported instruction 'musttail' -/
#guard_msgs in
#quote_text "define i32 @f() {\n  %1 = musttail call i32 @g()\n  ret i32 %1\n}\ndeclare i32 @g()\n"

/-- error: mojo_import: text is outside the subset: line 2: unsupported instruction 'notail' -/
#guard_msgs in
#quote_text "define i32 @f() {\n  %1 = notail call i32 @g()\n  ret i32 %1\n}\ndeclare i32 @g()\n"

/-- error: mojo_import: text is outside the subset: line 2: unsupported global name
'@__nvvm_reflect': LLVM 15.0.7's NVVMReflect pass (llvm/lib/Target/NVPTX/NVVMReflect.cpp)
replaces each call of a function of this name by a constant it computes from the argument, the
module flag "nvvm-reflect-ftz" and the target, whatever the function's body, while LangRef
("Intrinsic Functions") reserves only the prefix llvm.; this library refuses the name as a
definition, a declaration, a callee and an operand -/
#guard_msgs (whitespace := lax) in
#quote_text "@s = global [11 x i8] [i8 95, i8 95, i8 67, i8 85, i8 68, i8 65, i8 95, i8 70, \
  i8 84, i8 90, i8 0]\ndefine i32 @__nvvm_reflect(ptr %0) {\n  ret i32 0\n}\n\
  define i32 @f() {\n  %1 = call i32 @__nvvm_reflect(ptr @s)\n  ret i32 %1\n}\n\
  !llvm.module.flags = !{!0}\n!0 = !{i32 4, !\"nvvm-reflect-ftz\", i32 1}\n"

/-- info: #["0", "1"] [[]] -/
#guard_msgs in
#quote_text "@s = global [11 x i8] [i8 95, i8 95, i8 67, i8 85, i8 68, i8 65, i8 95, i8 70, \
  i8 84, i8 90, i8 0]\ndefine i32 @reflect(ptr %0) {\n  ret i32 0\n}\n\
  define i32 @f() {\n  %1 = call i32 @reflect(ptr @s)\n  ret i32 %1\n}\n\
  !llvm.module.flags = !{!0}\n!0 = !{i32 4, !\"nvvm-reflect-ftz\", i32 1}\n"

-- a declaration alone, a call with no declaration, an operand, and the OpenCL name, each refused
-- at its line
#guard [("declare i32 @__nvvm_reflect(ptr)\n",
    "line 1: unsupported global name '@__nvvm_reflect'"),
  ("define i32 @f() {\n  %1 = call i32 @__nvvm_reflect(ptr null)\n  ret i32 %1\n}\n",
    "line 2: unsupported global name '@__nvvm_reflect'"),
  ("define ptr @f() {\n  ret ptr @__nvvm_reflect\n}\n",
    "line 2: unsupported global name '@__nvvm_reflect'"),
  ("declare i32 @__nvvm_reflect_ocl(ptr addrspace(4))\n",
    "line 1: unsupported global name '@__nvvm_reflect_ocl'")].all fun (t, m) =>
  match importBytes t.toUTF8 with
  | .error e => e.startsWith m
  | .ok _ => false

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
error: mojo_import: 483e1348/test_routed_rows_finalize_nn_routed_rows_finalize__route6A6A6A6A_6aa33bc2a7670379.nvptx.ll
is outside the subset: unsupported intrinsic '@llvm.nvvm.barrier.cta.sync.aligned.count' (declared, not defined)
-/
#guard_msgs (whitespace := lax) in
set_option mojo_import.root "tests/sweep" in
mojo_import
  "483e1348/test_routed_rows_finalize_nn_routed_rows_finalize__route6A6A6A6A_6aa33bc2a7670379.nvptx.ll"
  as refused

/--
error: mojo_import: k.ll has sha256
ee330790a559ade7f7b9fe9f823dc10a6377426ad084bb94307db15363af176e, the manifest
aa2bff5eeef06be7bec5f2d34aa1fc8775909f5d23e5ec36355dbfb131e6ded6: the file changed
-/
#guard_msgs (whitespace := lax) in
set_option mojo_import.root "tests/stale" in
mojo_import "k.ll" as stale

end MojoProofTest
