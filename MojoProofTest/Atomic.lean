import MojoProofTest.AlignedRelease
import MojoProofTest.StartDecls

/-!
# `load atomic` and `store atomic`: the importer's reading, by evaluation and on two sweep files

The importer writes each atomic load and store as the plain access of the same type, operands and
alignment, refusing a `volatile` one (`Module.expandAtomic`, MojoProof/LLVM/ExpandAtomic.lean; the
reading is docs/TRUST.md T33). Every run is `runText` (MojoProofTest/Eval.lean: one block, a buffer
of 64 bytes of address space 1 as `%0`), checking the words the kernel leaves in the buffer or its
fault.

* At every ordering LangRef allows on each (`unordered`, `monotonic`, `acquire` and `seq_cst` on
  a load, `unordered`, `monotonic`, `release` and `seq_cst` on a store) and at system,
  `"device"` and `"block"` scope, a kernel stores 3 atomically, loads it atomically, adds 1 and
  stores the sum atomically at the next word, and leaves `3, 4`; an `i64` pair of words and a
  `float` go through the same way. The expansion leaves no atomic access, and the module's other
  statements as they were.
* An atomic store of alignment 4 at byte 2 of the buffer is undefined behavior, as a plain one is
  ("Overestimating the alignment results in undefined behavior").
* Refused, with the reason: an atomic load of `i1` and one of a struct (LangRef: "The type of the
  pointee must be an integer, pointer, floating-point, or vector type whose bit width is a power
  of two greater than or equal to eight"), an atomic store with a metadata attachment, a `release`
  load and an `acquire` store (by the parser, with LangRef's sentence), an `atomicrmw` and a
  `fence` of ordering `unordered` (by the parser: LangRef gives `unordered` to loads and stores
  only), a `volatile` atomic load and a `volatile` atomic store (by the expansion, with LangRef's
  "Volatile Memory Accesses"), an `elementwise` one, and an atomic load with no alignment (both by
  the parser); an atomic load or store from an address that is no pointer, and, on a hand-built
  module, a `release` or acq_rel load and an `acquire` or acq_rel store, each refused by
  `Module.check` and by `Module.expand` before anything is expanded (`Inst.operandBad`,
  `Ordering.accessBad`); and an atomic load or store at address space 4, 5 or 101, where the
  generic, global and shared spaces (0, 1, 3) import (`Inst.atomicBad`, PTX ISA 9.5 `ld` and
  `st`).
* A race: two threads of one block each store atomically to word 0, with no barrier between them,
  at `seq_cst` with no scope and at `monotonic` at `syncscope("block")`; the run's race check
  refuses both (`data race`), as for two plain stores: the semantics gives an atomic access no
  synchronizes-with edge.
* The printer writes each atomic access back as the parser read it, at every ordering of
  `orders` and every scope of `scopes`: the chain kernel's text, parsed, printed and parsed again,
  is the module parsed once.
* The two sweep files of tests/sweep/483e1348/ (sweep.tsv, round 17: `importer refusal` at
  `store atomic` for `@combine_wait_kernel`, at `load atomic` for `@_cumsum_row_chain64_kernel`):
  every atomic load and store in them is parsed, `Module.expand` leaves none, and the importer's
  verdict on each names no atomic load or store.

What the semantics gives an atomic access is the plain one's: one indivisible step over one
memory, with no synchronizes-with edge for its ordering or its scope. Its trace event is a plain
read or write (`Access.atomic` is `none`), so two atomic accesses of different threads to
overlapping bytes, one a write, with no barrier between them, are a race in the sense of
`Grid.RaceFree` (`trace_examples`, MojoProof/Sem/Spec.lean, the first case).
-/

namespace MojoProofTest.Atomic

open MojoProof MojoProof.LLVM MojoProof.Sem
open MojoProofTest.AlignedRelease (one)
open MojoProofTest.StartDecls (importMsg)

/-- A kernel of body `body` (ending in `ret void`). -/
def kernel (body : String) : String :=
  s!"define ptx_kernel void @k(ptr addrspace(1) %0) \{\n{body}  ret void\n}\n"

/-- Store 3 at word 0 with ordering `so` at scope `sc` (a `syncscope(...)` with its space, or
empty), load it with ordering `lo`, add 1, store the sum at word 1 with ordering `so`. -/
def chainKernel (sc lo so : String) : String :=
  kernel s!"  store atomic i32 3, ptr addrspace(1) %0{sc} {so}, align 4\n\
    %v = load atomic i32, ptr addrspace(1) %0{sc} {lo}, align 4\n\
    %w = add i32 %v, 1\n\
    %p = getelementptr inbounds i32, ptr addrspace(1) %0, i64 1\n\
    store atomic i32 %w, ptr addrspace(1) %p{sc} {so}, align 4\n"

/-- The scopes of the tests: system (none written), `"device"` and `"block"`. -/
def scopes : List String := ["", " syncscope(\"device\")", " syncscope(\"block\")"]

/-- The pairs of a load ordering and a store ordering of the tests, each ordering LangRef allows
on each. -/
def orders : List (String × String) :=
  [("unordered", "unordered"), ("monotonic", "monotonic"), ("acquire", "release"),
   ("seq_cst", "seq_cst")]

/-- Store the `i64` `0x0000000500000004` atomically, load it atomically, store it plainly at
words 2 and 3; store the float `1.5` atomically at word 4 and copy it to word 5 the same way. -/
def wideKernel : String :=
  kernel "  store atomic i64 21474836484, ptr addrspace(1) %0 syncscope(\"device\") release, \
      align 8\n\
    %v = load atomic i64, ptr addrspace(1) %0 syncscope(\"device\") acquire, align 8\n\
    %p = getelementptr inbounds i64, ptr addrspace(1) %0, i64 1\n\
    store i64 %v, ptr addrspace(1) %p, align 8\n\
    %f = getelementptr inbounds float, ptr addrspace(1) %0, i64 4\n\
    store atomic float 1.500000e+00, ptr addrspace(1) %f monotonic, align 4\n\
    %x = load atomic float, ptr addrspace(1) %f monotonic, align 4\n\
    %g = getelementptr inbounds float, ptr addrspace(1) %0, i64 5\n\
    store atomic float %x, ptr addrspace(1) %g seq_cst, align 4\n"

/-- An atomic store of alignment 4 at byte 2. -/
def misalignedKernel : String :=
  kernel "  %p = getelementptr inbounds i8, ptr addrspace(1) %0, i64 2\n\
    store atomic i32 1, ptr addrspace(1) %p monotonic, align 4\n"

/-- Whether module `m` has an atomic load or store. -/
def hasAtomic (m : Module) : Bool :=
  m.funcs.any (·.blocks.any (·.stmts.any (·.inst matches .loadAtomic .. | .storeAtomic ..)))

/-- Whether the import message of `s` holds `msg`. -/
def refuses (s msg : String) : Bool :=
  ((importMsg s).splitOn msg).length > 1

/-- The failures of the tests of the module docstring. -/
def failures : Array String :=
  (scopes.foldl (init := #[]) fun acc sc => orders.foldl (init := acc) fun acc (lo, so) =>
    acc ++ checkWords s!"chain{sc} {lo} {so}" [3, 4] (runText (chainKernel sc lo so) 1 one 2)) ++
  checkWords "i64 and float" [4, 5, 4, 5, 0x3fc00000, 0x3fc00000] (runText wideKernel 1 one 6) ++
  checkFault "misaligned" "misaligned access" (runText misalignedKernel 1 one 1) ++
  (if refuses (kernel "  %v = load atomic i1, ptr addrspace(1) %0 monotonic, align 1\n")
      "load atomic of a type that is no integer" then #[] else #["load atomic i1: not refused"]) ++
  (if refuses (kernel "  %v = load atomic { i32 }, ptr addrspace(1) %0 monotonic, align 4\n")
      "load atomic of a type that is no integer" then #[]
    else #["load atomic of a struct: not refused"]) ++
  (if refuses (kernel "  store atomic i32 1, ptr addrspace(1) %0 monotonic, align 4, !foo !0\n" ++
      "!0 = !{}\n") "metadata attachments on an atomic load or store" then #[]
    else #["store atomic with metadata: not refused"]) ++
  (if refuses (kernel "  %v = load atomic i32, ptr addrspace(1) %0 release, align 4\n")
      "load atomic of ordering release or acq_rel" then #[] else #["release load: not refused"]) ++
  (if refuses (kernel "  store atomic i32 1, ptr addrspace(1) %0 acquire, align 4\n")
      "store atomic of ordering acquire or acq_rel" then #[]
    else #["acquire store: not refused"]) ++
  (if refuses (kernel "  %v = load atomic volatile i32, ptr addrspace(1) %0 monotonic, align 4\n")
      "a volatile atomic load or store in @k" then #[] else #["volatile load: not refused"]) ++
  (if refuses (kernel "  store atomic volatile i32 1, ptr addrspace(1) %0 release, align 4\n")
      "a volatile atomic load or store in @k" then #[] else #["volatile store: not refused"]) ++
  (if refuses (kernel "  %v = atomicrmw add ptr addrspace(1) %0, i32 1 unordered, align 4\n")
      "atomicrmw of ordering unordered" then #[] else #["unordered atomicrmw: not refused"]) ++
  (if refuses (kernel "  fence unordered\n") "a fence of ordering unordered" then #[]
    else #["unordered fence: not refused"]) ++
  (if refuses (kernel "  %v = load atomic elementwise <2 x i32>, ptr addrspace(1) %0 monotonic, \
      align 8\n") "unsupported 'elementwise' on load atomic" then #[]
    else #["elementwise load: not refused"]) ++
  (if refuses (kernel "  %v = load atomic i32, ptr addrspace(1) %0 monotonic\n")
      "load atomic without an alignment" then #[] else #["unaligned load: not refused"]) ++
  checkFault "race" "data race" (runText (kernel
    "  store atomic i32 1, ptr addrspace(1) %0 seq_cst, align 4\n") 2 one 1) ++
  checkFault "race at block scope" "data race" (runText (kernel
    "  store atomic i32 1, ptr addrspace(1) %0 syncscope(\"block\") monotonic, align 4\n") 2 one 1)

#guard failures == #[]

-- The expansion leaves no atomic access, and changes nothing else: the atomic statements become
-- the plain ones written by hand.
#guard match parse (chainKernel " syncscope(\"block\")" "acquire" "release").toUTF8,
    parse (kernel "  store i32 3, ptr addrspace(1) %0, align 4\n\
      %v = load i32, ptr addrspace(1) %0, align 4\n\
      %w = add i32 %v, 1\n\
      %p = getelementptr inbounds i32, ptr addrspace(1) %0, i64 1\n\
      store i32 %w, ptr addrspace(1) %p, align 4\n").toUTF8 with
  | .ok m, .ok n => hasAtomic m && match m.expand with
    | .ok e => !hasAtomic e && e == n
    | .error _ => false
  | _, _ => false

-- The printer writes each atomic access back as the parser read it.
#guard match parse wideKernel.toUTF8 with
  | .ok m => ["store atomic i64 21474836484, ptr addrspace(1) %0 syncscope(\"device\") release, \
      align 8", "load atomic i64, ptr addrspace(1) %0 syncscope(\"device\") acquire, align 8",
      "store atomic float 1.500000e+00, ptr addrspace(1) %f monotonic, align 4",
      "load atomic float, ptr addrspace(1) %f monotonic, align 4",
      "store atomic float %x, ptr addrspace(1) %g seq_cst, align 4"].all fun f =>
        ((print m).splitOn f).length == 2
  | .error _ => false

-- At every ordering pair and scope, the chain kernel's text parses, prints and parses back to the
-- module parsed once.
#guard scopes.all fun sc => orders.all fun (lo, so) =>
  match parse (chainKernel sc lo so).toUTF8 with
  | .ok m => hasAtomic m && match parse (print m).toUTF8 with
    | .ok n => n == m
    | .error _ => false
  | .error _ => false

/-- The sweep files of this test, in tests/sweep/483e1348/. -/
def files : List String :=
  ["test_p2p_ep_combine_ep_combine_wait_bfloat16_1024_108_8_128_2_14336_8_ae4f5af6.nvptx.ll",
   "test_cumsum_gpu_cumsum_row_chain64_int32_True_True_c016a706.nvptx.ll"]

/-- What the importer reads of the atomic loads and stores of sweep file `f`: how many of each the
parser reads, whether `Module.expand` leaves any, and whether the importer's refusal of the file,
if any, names an atomic load or store. -/
def report (f : String) : IO Unit := do
  let bytes ← IO.FS.readBinFile ("tests/sweep/483e1348/" ++ f)
  match parse bytes with
  | .error e => IO.println s!"{f}: parse error {e}"
  | .ok m =>
    IO.println f
    let sts := m.funcs.toList.flatMap fun g => g.blocks.toList.flatMap (·.stmts.toList)
    let n (p : Inst → Bool) := (sts.filter (p ·.inst)).length
    IO.println s!"  load atomic: {n (· matches .loadAtomic ..)}, \
      store atomic: {n (· matches .storeAtomic ..)}"
    match m.expand with
    | .ok e => IO.println s!"  atomic loads or stores after Module.expand: {hasAtomic e}"
    | .error e => IO.println s!"  Module.expand refuses: {e}"
    match importBytes bytes with
    | .ok _ => IO.println "  imported"
    | .error e => IO.println s!"  refusal names an atomic load or store: \
      {decide ((e.splitOn "load atomic").length > 1 ∨ (e.splitOn "store atomic").length > 1)}"

/--
info: test_p2p_ep_combine_ep_combine_wait_bfloat16_1024_108_8_128_2_14336_8_ae4f5af6.nvptx.ll
  load atomic: 0, store atomic: 1
  atomic loads or stores after Module.expand: false
  imported
test_cumsum_gpu_cumsum_row_chain64_int32_True_True_c016a706.nvptx.ll
  load atomic: 2, store atomic: 0
  atomic loads or stores after Module.expand: false
  imported
-/
#guard_msgs in
#eval do
  for f in files do report f

/-! ## The atomic checks on the AST and the address spaces -/

/-- Module `m` with each atomic load's ordering replaced by `lo` and each atomic store's by `so`:
a hand-built module, as no text the parser reads gives a `release` load or an `acquire`
store. -/
def reorder (m : Module) (lo so : LLVM.Ordering) : Module :=
  { m with funcs := m.funcs.map fun f => { f with blocks := f.blocks.map fun b =>
    { b with stmts := b.stmts.map fun st => match st.inst with
      | .loadAtomic v t q sc _ al => { st with inst := .loadAtomic v t q sc lo al }
      | .storeAtomic v x q sc _ al => { st with inst := .storeAtomic v x q sc so al }
      | _ => st } } }

/-- Whether the text `s` (after the NVPTX layout line) parses, and `Module.check` and
`Module.expand` both refuse the module `edit` makes of it with a reason holding `msg`. -/
def astRefuses (s : String) (edit : Module → Module) (msg : String) : Bool :=
  let has (e : String) := (e.splitOn msg).length > 1
  match parse (Target.nvptx.layoutLine ++ s).toUTF8 with
  | .ok m => (match (edit m).check "" with | .error e => has e | .ok _ => false) &&
    (match (edit m).expand with | .error e => has e | .ok _ => false)
  | .error _ => false

-- An atomic load from an address that is no pointer (the text parses, as a plain load's does):
-- `Module.check` and `Module.expand` refuse it on the parsed module, as the importer does on the
-- text, by the plain load's rule; the same of an atomic store.
#guard astRefuses (kernel "  %v = load atomic i32, i32 0 monotonic, align 4\n") id
  "load from an address that is no pointer"
#guard astRefuses (kernel "  store atomic i32 1, i32 0 monotonic, align 4\n") id
  "store to an address that is no pointer"
#guard refuses (kernel "  %v = load atomic i32, i32 0 monotonic, align 4\n")
  "load from an address that is no pointer"
-- A hand-built `release` load and `acquire` store (and acq_rel on each): refused by
-- `Module.check` and by `Module.expand`, before the expansion drops the ordering, with LangRef's
-- sentences; the chain kernel at the orderings LangRef allows passes both.
#guard [LLVM.Ordering.release, .acqRel].all fun o =>
  astRefuses (chainKernel "" "monotonic" "monotonic") (reorder · o .monotonic)
    "load atomic of ordering release or acq_rel"
#guard [LLVM.Ordering.acquire, .acqRel].all fun o =>
  astRefuses (chainKernel "" "monotonic" "monotonic") (reorder · .monotonic o)
    "store atomic of ordering acquire or acq_rel"
#guard match parse (Target.nvptx.layoutLine ++ chainKernel "" "monotonic" "monotonic").toUTF8 with
  | .ok m => (match (reorder m .acquire .release).check "" with
      | .ok _ => true | .error _ => false) &&
    (match (reorder m .acquire .release).expand with | .ok _ => true | .error _ => false)
  | .error _ => false

/-- A kernel that casts its buffer to address space `a` (none at 1, the buffer's) and loads and
stores atomically there (`store` set: the store only). -/
def spaceKernel (a : Nat) (store : Bool) : String :=
  kernel ((if a == 1 then "  %q = getelementptr i8, ptr addrspace(1) %0, i64 0\n"
    else s!"  %q = addrspacecast ptr addrspace(1) %0 to ptr addrspace({a})\n") ++
    (if store then s!"  store atomic i32 1, ptr addrspace({a}) %q monotonic, align 4\n"
    else s!"  %v = load atomic i32, ptr addrspace({a}) %q monotonic, align 4\n\
      store atomic i32 %v, ptr addrspace({a}) %q monotonic, align 4\n"))

-- The generic, global and shared spaces (0, 1, 3) import; the const, local and param spaces
-- (4, 5, 101) are refused, the space named, for a load and for a store, with PTX's sentence.
#guard [0, 1, 3].all fun a => [false, true].all fun st => importMsg (spaceKernel a st) == "ok"
#guard [4, 5, 101].all fun a => refuses (spaceKernel a false) s!"load atomic at address space {a}"
  && refuses (spaceKernel a true) s!"store atomic at address space {a}"
#guard refuses (spaceKernel 5 false) "admits the scoped relaxed, acquire and release accesses only"

end MojoProofTest.Atomic
