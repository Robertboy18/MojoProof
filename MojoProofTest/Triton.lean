import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.SafeCmd
import MojoProof.Kernels.Vadd
import MojoProofTest.Family
import MojoProofTest.RepeatRead
import MojoProofTest.SymLane

/-!
# Tests of Triton's IR through the importer (tests/triton, MojoProof/LLVM/Expand.lean)

The files of tests/triton are what Triton 3.9.0 writes for a vector add with blocks of 128 and
1024 elements (the second with the pointers and the count marked divisible by 16, so its accesses
are `.v4`), a row sum with blocks of 128, and nine vector adds whose load of `x` has a tensor
`other` (gen.py's add_other_kernel, of 32-, 16- and 64-bit floats, bf16 among them, at 4, 8 and
16 bytes of alignment), which between them hold every member of the predicated family, and an
iota with blocks of 128, which stores each element's index and loads nothing
(tests/triton/gen.py, `GPUTarget("cuda", 80, 32)`, no GPU). Each is imported as written: its
`tail` calls, call attribute groups, `zext nneg`, local_unnamed_addr keyword, unnamed entry
block, scratch parameters marked `nofree readnone captures(none)` and `nvvm-reflect-ftz` module
flag are read by the parser and importer, and its predicated inline-PTX loads and stores are
expanded (`Func.expandAsm`).

Tested here: the predicated family's strings are Triton's, compared whole (`PredAsm.text`), and
each member is found by its own strings only; every member occurs in a parsed file of
tests/triton; the expansion refuses six members (`Asm.clobber?`: the template writes an output
before an instruction after it reads an input LLVM may assign the same register), so `mojo_import`
accepts ten of the fourteen files (it checks that the program's module is the expansion of the
parsed one and that the parsed one prints back to the file) and `#mojo_corpus` checks that the
importer refuses the other four with exactly the reasons tests/triton/REFUSALS.tsv lists; the
expansion's block structure (a branch, an access block and a join block per call, no inline
assembly left); and the expansion's refusals of a call whose operands are not its member's. The
module imports vector_addition's, the GEMV's, the GEVM's and MojoProofTest/RepeatRead.lean's
tests so that the intrinsic declarations and the blocks the files share with them are their
definitions, not new ones.

Proved, for one program (Triton's vector add with blocks of 128, one element per thread):
`vadd128_safe.safe`, the spec-free theorem `mojo_safe` gives every kernel it checks: for every
launch, argument list and memory whose pointers name only its own blocks, the kernel is safe at
every run the checked paths admit (`Kernel.Safe` with `Kernel.Admits`: no fault, no race, no broken
promise); its admission holds at one launch of 128 threads at the count 4 (`vadd128_admits`, by
`decide +kernel`), where it gives `Kernel.Safe` (`vadd128_safe_at`). For one program (Triton's iota
with blocks of 128): `iota128_safe`, the footprint family of `mojo_foot`, `Kernel.Safe` at every
launch of its footprint's launch test, every arguments and memory of its caller's side
(`Kernel.Foot.Pre`) and every admission, through Triton's 32-bit index `or disjoint (shl ctaid.x 7)
(and tid.x 127)` sign-extended to 64 bits (`Kernel.isGidx32`: the `shl` is the stride 128, the `and`
keeps `tid.x < block.x ≤ 128` and the `or` is the sum), with its witnesses `iota128_safe.wit` (the
count 0) and `iota128_wit128` (the count 128, above each of the 128 thread numbers). For the vector
add's entry block, by mojo_obl at every one-dimensional launch with blocks of 128 threads: its
branch at `k < n` and at `n ≤ k` (`vadd128_entry_do`, `vadd128_entry_join`; at every thread whose
`ctaid.x * 128 + tid.x` is its number with `tid.x < 128`, `vadd128_entry_do_idx`,
`vadd128_entry_join_idx`). Safety at every launch its footprint allows is
`MojoProofTest.TritonFoot.vadd128_foot`, read on the paths' edges (docs/proofs/triton.md). Not
proved here: the elementwise spec (`mojo_kernel ... map2` takes Mojo's `byval` buffer structs, not
raw pointers), the blocks of 1024 (24 masked accesses, 2^24 paths), and the row sum (a warp
shuffle, a barrier and dynamic shared memory, outside the checker's fragment).
-/

namespace MojoProofTest.Triton

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

/-! The strings, as Triton 3.9.0 writes them (`\n\t` is the call's `\0A\09`). -/

#guard PredAsm.all.all fun a => PredAsm.ofText? true a.text.1 a.text.2 == some a
#guard PredAsm.all.length == 20
-- The six members the expansion refuses, each with the output its template writes before an
-- instruction after it reads the input (`Asm.clobber?`): the 64-bit loads that start at zero or
-- move their outputs from operands, and the moved loads of vectors of 32-bit words. Every other
-- member is one instruction (the stores, the tied loads), or reads after its first write only
-- inputs of another register class than its outputs' (the pointer `l` and the predicate `b`
-- after `mov.u16` or `mov.u32` writes of 16- or 32-bit outputs, one lane's `mov` reading its
-- own operand in the same instruction).
#guard (PredAsm.all.filterMap fun a => (Asm.clobber? a.text.1 a.text.2).map (a, ·)) ==
  [(.ld 1 64 .zero, (0, 1)), (.ld 1 64 .mov, (0, 2)), (.ld 2 32 .mov, (0, 3)),
   (.ld 2 64 .zero, (0, 2)), (.ld 2 64 .mov, (0, 3)), (.ld 4 32 .mov, (0, 5))]
#guard (PredAsm.ld 1 32 .zero).text ==
  ("mov.u32 $0, 0x0;\n\t@$2 ld.global.b32 { $0 }, [ $1 + 0 ];", "=r,l,b")
#guard (PredAsm.ld 1 32 .mov).text ==
  ("mov.u32 $0, $1;\n\t@$3 ld.global.b32 { $0 }, [ $2 + 0 ];", "=r,r,l,b")
#guard (PredAsm.ld 4 32 .zero).text ==
  ("mov.u32 $0, 0x0;\n\tmov.u32 $1, 0x0;\n\tmov.u32 $2, 0x0;\n\tmov.u32 $3, 0x0;\n\t@$5 \
    ld.global.v4.b32 { $0, $1, $2, $3 }, [ $4 + 0 ];", "=r,=r,=r,=r,l,b")
#guard (PredAsm.ld 2 32 .tied).text ==
  ("@$5 ld.global.v2.b32 { $0, $1 }, [ $4 + 0 ];", "=r,=r,0,1,l,b")
#guard (PredAsm.ld 1 16 .zero).text ==
  ("mov.u16 $0, 0x0;\n\t@$2 ld.global.b16 { $0 }, [ $1 + 0 ];", "=c,l,b")
#guard (PredAsm.ld 2 64 .mov).text ==
  ("mov.u64 $0, $2;\n\tmov.u64 $1, $3;\n\t@$5 ld.global.v2.b64 { $0, $1 }, [ $4 + 0 ];",
   "=l,=l,l,l,l,b")
#guard (PredAsm.st 1 32).text == ("@$2 st.global.b32 [ $1 + 0 ], { $0 };", "r,l,b")
#guard (PredAsm.st 4 32).text ==
  ("@$5 st.global.v4.b32 [ $4 + 0 ], { $0, $1, $2, $3 };", "r,r,r,r,l,b")
-- Without `sideeffect`, with another member's constraints, `.v4.b64` (sm_100), the conversions.
#guard PredAsm.ofText? false "@$2 st.global.b32 [ $1 + 0 ], { $0 };" "r,l,b" == none
#guard PredAsm.ofText? true "@$2 st.global.b32 [ $1 + 0 ], { $0 };" "l,l,b" == none
#guard PredAsm.ofText? true "@$5 st.global.v4.b64 [ $4 + 0 ], { $0, $1, $2, $3 };"
  "l,l,l,l,l,b" == none
#guard PredAsm.ofText? true "cvt.rn.f16x2.e4m3x2 $0, $1;" "=r,h" == none
-- Forms outside the family, which Triton does not write: a vector of 16-bit lanes, one tied lane,
-- tied 64-bit lanes.
#guard [PredAsm.ld 2 16 .zero, .st 4 16, .ld 1 32 .tied, .ld 2 64 .tied].all fun a =>
  PredAsm.ofText? true a.text.1 a.text.2 == none

/-- The members of the predicated family that the parsed files of tests/triton call, listed in
its MANIFEST.tsv (parsed only: the importer refuses four of them, the only ones with the stores
`st 1 64` and `st 2 64`); an error when a member of `PredAsm.all` occurs in none of them. -/
def witnessed : IO (List PredAsm) := do
  let rows := (← IO.FS.lines "tests/triton/MANIFEST.tsv").toList.drop 1
  let mut found : List PredAsm := []
  for r in rows do
    let path := (r.splitOn "\t").headD ""
    let m ← match parse (← IO.FS.readBinFile ("tests/triton/" ++ path)) with
      | .ok m => pure m
      | .error e => throw (IO.userError s!"{path}: {e}")
    for f in m.funcs do
      for b in f.blocks do
        for st in b.stmts do
          if let some (a, _) := st.predAsm? then
            unless found.contains a do found := found ++ [a]
  for a in PredAsm.all do
    unless found.contains a do throw (IO.userError s!"no file of tests/triton calls {repr a}")
  return found

/-- info: 20 -/
#guard_msgs in
#eval return (← witnessed).length

/-! The four files. -/

set_option mojo_import.root "tests/triton" in
mojo_import "vadd_b128.ll" as vadd128

set_option mojo_import.root "tests/triton" in
mojo_import "vadd_b1024.ll" as vadd1024

set_option mojo_import.root "tests/triton" in
mojo_import "vadd_b1024_d16.ll" as vadd1024v4

set_option mojo_import.root "tests/triton" in
mojo_import "rowsum_b128.ll" as rowsum128

/-! Five of the nine files with a tensor `other`, which call the rest of the family. -/

set_option mojo_import.root "tests/triton" in
mojo_import "vadd_other_f32.ll" as other32

set_option mojo_import.root "tests/triton" in
mojo_import "vadd_other_f16.ll" as other16

set_option mojo_import.root "tests/triton" in
mojo_import "vadd_other_bf16.ll" as otherBf16

set_option mojo_import.root "tests/triton" in
mojo_import "vadd_other_f16_d8.ll" as other16v2

set_option mojo_import.root "tests/triton" in
mojo_import "vadd_other_f16_d16.ll" as other16v4

set_option mojo_import.root "tests/triton" in
mojo_import "iota_b128.ll" as iota128

/-! Every row of tests/triton: the ten files above import, and the importer refuses the other four
(`vadd_other_f64.ll`, `vadd_other_f32_d8.ll`, `vadd_other_f32_d16.ll`, `vadd_other_f64_d16.ll`,
whose loads are of the six members `Asm.clobber?` finds) with exactly the reasons
tests/triton/REFUSALS.tsv lists. -/

/-- info: mojo_corpus: 14 rows, 10 imported, 4 refused as REFUSALS.tsv lists -/
#guard_msgs in
set_option mojo_import.root "tests/triton" in
#mojo_corpus

/-- No call of inline assembly is left in module `m`. -/
def noAsm (m : Module) : Bool :=
  m.funcs.all fun f => f.blocks.all fun b => b.stmts.all fun s =>
    !(s.inst matches .call _ _ (.asm ..) _)

#guard [vadd128.module, vadd1024.module, vadd1024v4.module, rowsum128.module, other32.module,
  other16.module, otherBf16.module, other16v2.module, other16v4.module, iota128.module].all noAsm
-- Three calls each: a branch, an access block and a join block per call.
#guard [other32.fn_0, other16.fn_0, otherBf16.fn_0, other16v2.fn_0, other16v4.fn_0].all
  (·.blocks.size == 7)
-- Three calls (two loads, a store): a branch, an access block and a join block each.
#guard vadd128.fn_0.blocks.size == 7
-- Twenty-four scalar calls; six `.v4` calls.
#guard vadd1024.fn_0.blocks.size == 49
#guard vadd1024v4.fn_0.blocks.size == 13
#guard [vadd128.prog.kernels, vadd1024.prog.kernels, vadd1024v4.prog.kernels] ==
  [["add_kernel"], ["add_kernel"], ["add_kernel"]]
#guard rowsum128.prog.kernels == ["row_sum_kernel"]

/-! The spec-free safety theorem of the vector add with blocks of 128. -/

set_option mojo_kernel.share true in
mojo_safe vadd128_safe := vadd128.prog vadd128.fn_0

-- The theorem it adds: for every launch, arguments and memory whose pointers name only its own
-- blocks, `Kernel.Safe` at `Kernel.Admits` of the paths it checked.
#check (vadd128_safe.safe : ∀ L args m, Mem.BytesIn m.Known m →
  Kernel.Safe vadd128.prog vadd128.fn_0 L args m
    (Kernel.Admits false vadd128.prog vadd128.fn_0 L args m vadd128_safe.paths)
    fun m => some m.blocks)

/-! A launch at which the admission holds: `vadd128_safe.safe` is not vacuous there. -/

/-- **Arguments of one launch of the vector add with blocks of 128**: the pointers of blocks 1, 2
and 3 (`x`, `y` and the output), the count `n = 4` and the two scratch pointers, of blocks 4
and 5 (`Witness.ptr`, `Witness.int`). -/
def vadd128_args : List Val :=
  [Witness.ptr 1, Witness.ptr 2, Witness.ptr 3, Witness.int 32 4, Witness.ptr 4, Witness.ptr 5]

/-- **The memory of `vadd128_args`' blocks** (`Witness.mem`, every block writable): `x` the four
32-bit words 1, 2, 3 and 4, `y` the words 5, 6, 7 and 8, the output four zero words, and one zero
byte for each scratch pointer. -/
def vadd128_mem : Mem := Witness.mem vadd128.prog.layout
  [(4, [1, 2, 3, 4]), (4, [5, 6, 7, 8]), (4, [0, 0, 0, 0]), (1, [0]), (1, [0])]

unseal Array.anyM.loop in
/-- **`vadd128_safe`'s admission holds at one launch**: at one block of 128 threads in a grid of
one block (the block `"nvvm.reqntid"` asks), the arguments `vadd128_args` (the count 4), the
memory `vadd128_mem`, the choice `Kernel.SepChoice` and the oracle 0, `Kernel.Admits` of the
paths `mojo_safe` checked holds, by `decide +kernel`. A test of `vadd128_safe.safe`'s premise at
this one launch, arguments, memory, choice and oracle, not a kernel theorem. -/
theorem vadd128_admits : Kernel.Admits false vadd128.prog vadd128.fn_0 (launch2 1 1 128 1)
    vadd128_args vadd128_mem vadd128_safe.paths Kernel.SepChoice (fun _ _ => 0) := by
  decide +kernel

/-- **The vector add with blocks of 128 is safe at one launch, in the spec-free mode**:
`Kernel.Safe` at the launch, arguments and memory of `vadd128_admits`, at its choice and oracle
(`vadd128_safe.safe` at that launch, `Kernel.Safe.narrow` to the one choice and oracle, which
`vadd128_admits` admits), so `vadd128_safe.safe`'s admission is met at one launch at least. A
test of `vadd128_safe.safe` at this one launch, arguments, memory, choice and oracle, not a kernel
theorem. -/
theorem vadd128_safe_at : Kernel.Safe vadd128.prog vadd128.fn_0 (launch2 1 1 128 1) vadd128_args
    vadd128_mem (fun ch ω => ch = Kernel.SepChoice ∧ ω = fun _ _ => 0) (fun m => some m.blocks) :=
  Kernel.Safe.narrow (vadd128_safe.safe _ _ _ (Witness.mem_bytesIn _ _))
    fun _ _ ⟨h1, h2⟩ => by subst h1 h2; exact vadd128_admits

/-! Why `Kernel.footOf` finds no footprint of the vector add's paths themselves, measured on the
8 paths `mojo_safe` checked, at the scalar parameter 3 (the count; the kernel has no `noundef`
integer parameter, `Kernel.defArgs`) and the buffers 0, 1 and 2. Read on their edges
(`Kernel.edges`) it finds one, and `mojo_foot` proves the vector add's family from it
(MojoProofTest/TritonFoot.lean, `vadd128_foot`). -/

-- The 8 paths, by their blocks' labels.
/--
info: [[6, 23, 24, 26, 27, 29, 30], [6, 23, 24, 26, 27, 30], [6, 23, 24, 27, 29, 30],
  [6, 23, 24, 27, 30], [6, 24, 26, 27, 29, 30], [6, 24, 26, 27, 30], [6, 24, 27, 29, 30],
  [6, 24, 27, 30]]
-/
#guard_msgs (whitespace := lax) in
#eval vadd128_safe.paths.map fun p => p.map (·.1)

-- `Kernel.footOf` finds none, and `Kernel.pathAccs` refuses every path (at no maps; each path
-- exits a block with `phi`s before its last, `Kernel.pathAccs_phi`); every path's branch
-- conditions pass (`Kernel.pathConds`), every path fails `Kernel.pathObls`, and the four paths
-- through the store's block 29 fail `Kernel.pathStores`.
#guard (Kernel.footOf vadd128.prog vadd128.fn_0 vadd128_safe.paths).isNone
#guard vadd128_safe.paths.all fun p =>
  (Kernel.pathAccs vadd128.prog vadd128.fn_0 (p.length + 1) [] [] [] p).isNone
#guard vadd128_safe.paths.all fun p => Kernel.pathConds vadd128.prog vadd128.fn_0 (p.length + 1)
  [3] [] p
#guard vadd128_safe.paths.all fun p => !Kernel.pathObls vadd128.prog vadd128.fn_0 (p.length + 1)
  [3] [0, 1, 2] [] p
#guard (vadd128_safe.paths.map fun p => Kernel.pathStores vadd128.prog vadd128.fn_0
  (p.length + 1) [3] [] p) == [false, true, false, true, false, true, false, true]

-- The obligations `Kernel.oblOk` refuses, the same on every path (one list once repeats are
-- dropped): for each block with one, its label, those of its summary's obligations and those of
-- the path's conditions at it. They are `Cond.ok` of node 0 of block 24 (the `bitcast` of the
-- `phi` register `%15`) and of nodes 3, 2 and 0 of block 27 (the sum's `bitcast` to `i32`, the
-- `fadd`, and the `bitcast` of the `phi` register `%18`).
/--
info: [[(24, [Cond.ok (SVal.node 0)], [Cond.ok (SVal.node 0)]),
   (27, [Cond.ok (SVal.node 3), Cond.ok (SVal.node 2), Cond.ok (SVal.node 0)],
     [Cond.ok (SVal.node 3), Cond.ok (SVal.node 2), Cond.ok (SVal.node 0)])]]
-/
#guard_msgs (whitespace := lax) in
#eval (vadd128_safe.paths.map fun p => (List.range p.length).filterMap fun j =>
    (p[j]?).bind fun (l, ds, S) =>
      let ctx := S :: ((p.take j).map (·.2.2)).reverse
      let bad := fun c => !Kernel.oblOk vadd128.prog vadd128.fn_0 (p.length + 1) [3] [0, 1, 2] ctx
        S.effs c
      if (S.obls ++ ds).any bad then some (l, S.obls.filter bad, ds.filter bad) else none).eraseDups

/-! mojo_obl on Triton's index: the entry block of the vector add with blocks of 128. -/

/-- **A thread of a one-dimensional launch with blocks of 128**: for every valid launch whose grid
and block have size 1 in `y` and `z` and whose block has 128 threads in `x`, and every thread
number `k` below the thread count, `ctaid.x * 128 + tid.x` of thread `k` is `k` and
`tid.x < 128`: `Launch.oneDim_thread` at the block size 128. -/
theorem vadd128_thread {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) (hB : L.block .x = 128) {k : Nat}
    (hk : k < volume L.grid * volume L.block) :
    (L.env k).sreg .ctaid .x * 128 + (L.env k).sreg .tid .x = k ∧
      (L.env k).sreg .tid .x < 128 :=
  Launch.oneDim_thread hL hg hb hB hk

/-- **The entry block's branch of the vector add with blocks of 128, by mojo_obl, at a thread's
index**: for every valid one-dimensional launch of at most `2 ^ 31` threads, thread `k` whose
`ctaid.x * 128 + tid.x` is `k` with `tid.x < 128`, frame whose `%3` is the count `n < 2 ^ 31`,
and `k < n`: the entry block goes to the first load's block `%asm.0.do` (label 23). mojo_obl
reads `shl`, `and` and `or disjoint` on the launch's words (`intBin_shl_ofNat`,
`intBin_and_mask`, `intBin_or_ofNat`), so the condition is `ctaid.x * 2 ^ 7 + tid.x < n`. The
premises name the thread's index, not the block's size: a block of 128 threads gives them
(`vadd128_thread`, `vadd128_entry_do`). -/
theorem vadd128_entry_do_idx {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) (hvol : volume L.grid * volume L.block ≤ 2 ^ 31)
    {k : Nat} (hk : k < volume L.grid * volume L.block)
    (hidx : (L.env k).sreg .ctaid .x * 128 + (L.env k).sreg .tid .x = k)
    (htid : (L.env k).sreg .tid .x < 128) {c : Ctx} (hcp : c.prog = vadd128.prog)
    (hce : c.env = L.env k) {m : Mem} {f : Frame} (hf : f.fn = vadd128.fn_0) {n : Nat}
    (hr3 : f.regs 3 = some (.bits 32 (BitVec.ofNat 32 n))) (hkn : k < n) (h31 : n < 2 ^ 31) :
    Exit.dest (Valuation.entry c 0 m f) (vals (Valuation.entry c 0 m f) vadd128_safe.b0.nodes)
      vadd128_safe.b0.exit = some 23 := by
  mojo_obl

/-- **The entry block's branch past the loads, at a thread's index**, under the premises of
`vadd128_entry_do_idx` (thread `k` whose `ctaid.x * 128 + tid.x` is `k` with `tid.x < 128`) with
`n ≤ k`: the entry block goes to the first load's join block `%asm.0.join` (label 24). -/
theorem vadd128_entry_join_idx {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) (hvol : volume L.grid * volume L.block ≤ 2 ^ 31)
    {k : Nat} (hk : k < volume L.grid * volume L.block)
    (hidx : (L.env k).sreg .ctaid .x * 128 + (L.env k).sreg .tid .x = k)
    (htid : (L.env k).sreg .tid .x < 128) {c : Ctx} (hcp : c.prog = vadd128.prog)
    (hce : c.env = L.env k) {m : Mem} {f : Frame} (hf : f.fn = vadd128.fn_0) {n : Nat}
    (hr3 : f.regs 3 = some (.bits 32 (BitVec.ofNat 32 n))) (hkn : n ≤ k) (h31 : n < 2 ^ 31) :
    Exit.dest (Valuation.entry c 0 m f) (vals (Valuation.entry c 0 m f) vadd128_safe.b0.nodes)
      vadd128_safe.b0.exit = some 24 := by
  mojo_obl

/-- **The entry block's branch of the vector add with blocks of 128, by mojo_obl**: for every
valid one-dimensional launch with blocks of 128 threads (`L.block .x = 128`, the block
`"nvvm.reqntid"` asks) and at most `2 ^ 31` threads, thread `k` below the thread count, frame
whose `%3` is the count `n < 2 ^ 31`, and `k < n`: the entry block goes to the first load's block
`%asm.0.do` (label 23). The launch gives thread `k` the index `ctaid.x * 128 + tid.x = k` and
`tid.x < 128` (`vadd128_thread`), the premises of `vadd128_entry_do_idx`. -/
theorem vadd128_entry_do {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) (hvol : volume L.grid * volume L.block ≤ 2 ^ 31)
    (hB : L.block .x = 128) {k : Nat} (hk : k < volume L.grid * volume L.block) {c : Ctx}
    (hcp : c.prog = vadd128.prog)
    (hce : c.env = L.env k) {m : Mem} {f : Frame} (hf : f.fn = vadd128.fn_0) {n : Nat}
    (hr3 : f.regs 3 = some (.bits 32 (BitVec.ofNat 32 n))) (hkn : k < n) (h31 : n < 2 ^ 31) :
    Exit.dest (Valuation.entry c 0 m f) (vals (Valuation.entry c 0 m f) vadd128_safe.b0.nodes)
      vadd128_safe.b0.exit = some 23 :=
  vadd128_entry_do_idx hL hg hb hvol hk (vadd128_thread hL hg hb hB hk).1
    (vadd128_thread hL hg hb hB hk).2 hcp hce hf hr3 hkn h31

/-- **The entry block's branch past the loads**, under the premises of `vadd128_entry_do` (a
valid one-dimensional launch with blocks of 128 threads, at most `2 ^ 31` threads, thread `k`
below the thread count, `%3` the count `n < 2 ^ 31`) with `n ≤ k`: the entry block goes to the
first load's join block `%asm.0.join` (label 24), by `vadd128_entry_join_idx`. -/
theorem vadd128_entry_join {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) (hvol : volume L.grid * volume L.block ≤ 2 ^ 31)
    (hB : L.block .x = 128) {k : Nat} (hk : k < volume L.grid * volume L.block) {c : Ctx}
    (hcp : c.prog = vadd128.prog)
    (hce : c.env = L.env k) {m : Mem} {f : Frame} (hf : f.fn = vadd128.fn_0) {n : Nat}
    (hr3 : f.regs 3 = some (.bits 32 (BitVec.ofNat 32 n))) (hkn : n ≤ k) (h31 : n < 2 ^ 31) :
    Exit.dest (Valuation.entry c 0 m f) (vals (Valuation.entry c 0 m f) vadd128_safe.b0.nodes)
      vadd128_safe.b0.exit = some 24 :=
  vadd128_entry_join_idx hL hg hb hvol hk (vadd128_thread hL hg hb hB hk).1
    (vadd128_thread hL hg hb hB hk).2 hcp hce hf hr3 hkn h31

/-! The footprint family of the iota with blocks of 128. -/

-- Triton's index: the `shl` by 7 is the literal stride 128 (`Kernel.fnStride`), a power of two
-- (`Kernel.strideTwo`), and the `and` with 127 keeps `tid.x` below it (`Kernel.maskLit`).
#guard Kernel.fnStride iota128.fn_0 == some 128 && Kernel.fn32 iota128.fn_0 &&
  Kernel.strideTwo iota128.fn_0 && Kernel.maskLit iota128.fn_0 127
-- Masks `maskLit` refuses: 63 drops the bit 64 of `tid.x` in a block of 128 (`tid.x = 64`), and
-- 128 is no mask `2 ^ j - 1`; a mask above the stride is kept, as is 255.
#guard !Kernel.maskLit iota128.fn_0 63 && !Kernel.maskLit iota128.fn_0 128 &&
  Kernel.maskLit iota128.fn_0 255
#guard ((64 : BitVec 32) &&& 63) != 64 && ((64 : BitVec 32) &&& 255) == 64
-- At a stride that is no power of two the `or` is not the sum: `1 * 96 ||| 32` is 96.
#guard ((96 : BitVec 32) ||| 32) != 96 + 32

set_option mojo_kernel.share true in
mojo_foot iota128_safe := iota128.prog iota128.fn_0

-- The family: `Kernel.Safe` at every launch of the footprint's launch test, every arguments and
-- memory of its caller's side and every admission.
example {L : Launch} {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (hL : iota128_safe.foot.launch L = true)
    (hP : iota128_safe.foot.Pre iota128.fn_0 iota128.prog.layout args m) :
    Kernel.Safe iota128.prog iota128.fn_0 L args m adm fun m => some m.blocks :=
  iota128_safe hL hP
-- The launch test: blocks of 128 threads (`"nvvm.reqntid"="128"`, `Func.checkLaunch`; at most the
-- stride, `Kernel.idxTest`), in one dimension; the witness launch is one such block.
#guard iota128_safe.foot.launch (launch2 4 1 128 1) && !iota128_safe.foot.launch (launch2 4 1 64 1)
#guard !iota128_safe.foot.launch (launch2 1 1 256 1) && !iota128_safe.foot.launch (launch2 4 2 128 1)
example : iota128_safe.foot.launch (launch2 1 1 128 1) = true := iota128_safe.wit.1

/-- **The premises of `iota128_safe` at the count 128**: one block of 128 threads in a grid of one
block, the arguments of the output pointer, the count `n = 128` and the two scratch pointers, and
an output buffer of 512 zero bytes (128 words) with the scratch pointers' read-only blocks of one
byte each (`Witness.mem`), so the count is above each of the 128 thread numbers (unlike
`iota128_safe.wit`'s least count `n = 0`). The theorem is the premises only: it says nothing of
the run, of which threads store. The launch test by
`decide +kernel`, the caller's side (`Kernel.Foot.Pre`) by `Kernel.Foot.pre?_sound` at
`Witness.mem_free` and `Kernel.Foot.pre?` by `Kernel.Foot.pre?_of_data` and `decide +kernel`, as
`mojo_foot` proves `iota128_safe.wit`. One launch, arguments and memory. -/
theorem iota128_wit128 : iota128_safe.foot.launch (launch2 1 1 128 1) = true ∧
    iota128_safe.foot.Pre iota128.fn_0 iota128.prog.layout
      [Witness.ptr 1, Witness.int 32 128, Witness.ptr 2, Witness.ptr 3]
      (Witness.mem iota128.prog.layout
        [(1, List.replicate 512 0), (1, List.replicate 1 0), (1, List.replicate 1 0)]
        [false, true, true]) :=
  ⟨by decide +kernel, Kernel.Foot.pre?_sound (Witness.mem_free _ _)
    ((Kernel.Foot.pre?_of_data _ _ _ _ (Witness.mem_data _ _) (Witness.mem_pos _ _)
      (Witness.mem_zero _ _)).trans (by decide +kernel))⟩

-- The family at that witness: every admission, at the count 128.
example {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} :
    Kernel.Safe iota128.prog iota128.fn_0 (launch2 1 1 128 1)
      [Witness.ptr 1, Witness.int 32 128, Witness.ptr 2, Witness.ptr 3]
      (Witness.mem iota128.prog.layout
        [(1, List.replicate 512 0), (1, List.replicate 1 0), (1, List.replicate 1 0)]
        [false, true, true]) adm fun m => some m.blocks :=
  iota128_safe iota128_wit128.1 iota128_wit128.2

/-! The expansion's refusals. -/

/-- The error of expanding the one-block kernel whose body is `body`. -/
def expandErr (body : String) : String :=
  let text := s!"define ptx_kernel void @k(ptr addrspace(1) %0, i1 %1) \{\n{body}  ret void\n}\n"
  match parse text.toUTF8 with
  | .ok m => match m.expandAsm with
    | .ok _ => "ok"
    | .error e => e
  | .error e => s!"parse: {e}"

#guard expandErr "  %3 = call i32 asm sideeffect \"mov.u32 $0, 0x0;\\0A\\09@$2 ld.global.b32 { $0 }, \
  [ $1 + 0 ];\", \"=r,l,b\"(ptr addrspace(1) %0, i1 %1)\n" == "ok"
-- A result of another type, a pointer of another space, a missing predicate.
#guard (expandErr "  %3 = call i64 asm sideeffect \"mov.u32 $0, 0x0;\\0A\\09@$2 ld.global.b32 { $0 }, \
  [ $1 + 0 ];\", \"=r,l,b\"(ptr addrspace(1) %0, i1 %1)\n").startsWith
  "unsupported: the predicated inline PTX \"mov.u32 $0, 0x0;\n\t@$2 ld.global.b32 { $0 }, [ $1 + \
  0 ];\" with a result type other than its 1 lanes of i32"
#guard (expandErr "  %3 = addrspacecast ptr addrspace(1) %0 to ptr\n  call void asm sideeffect \
  \"@$2 st.global.b32 [ $1 + 0 ], { $0 };\", \"r,l,b\"(i32 0, ptr %3, i1 %1)\n").endsWith
  "with operands other than 1 of type i32, a ptr addrspace(1) and an i1"
#guard (expandErr "  call void asm sideeffect \"@$2 st.global.b32 [ $1 + 0 ], { $0 };\", \
  \"r,l,b\"(i32 0, ptr addrspace(1) %0)\n").endsWith
  "with operands other than 1 of type i32, a ptr addrspace(1) and an i1"
-- A function that already names a local the expansion makes.
#guard (expandErr "  %asm.0.do = add i32 1, 2\n  call void asm sideeffect \
  \"@$2 st.global.b32 [ $1 + 0 ], { $0 };\", \"r,l,b\"(i32 0, ptr addrspace(1) %0, i1 %1)\n").endsWith
  "already names a local %asm.0.do"

end MojoProofTest.Triton
