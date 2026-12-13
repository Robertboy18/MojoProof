import MojoProof.Kernels.FootDec
import MojoProof.Kernels.Witness
import MojoProofTest.Foot

/-!
# The caller's side decided at vector_addition, and the witness memory's read-only buffers

Instances of `Kernel.Foot.pre?` and `Kernel.Foot.pre?_sound` (MojoProof/Kernels/FootDec.lean) at
vector_addition's footprint `vaddF` (MojoProof/Kernels/VaddFoot.lean), and of the read-only
flags of `Witness.mem` (MojoProof/Kernels/Witness.lean):

* `wargs n` and `wmem n ro`: the witness step's arguments at count `n` (three `byval` buffer
  structs at blocks 1, 2, 3 and the count, as the generator writes them) and its memory of three
  buffers of `n` zero floats with flags `ro`.
* `pre1024`: `pre?` passes at count 1,024 with the inputs read-only and the output writable, and
  `launch1024`: `vaddF.launch` passes at 4 blocks of 256 threads (`launch2 4 1 256 1`), so
  `vaddF.Pre` holds there (`pre1024_sound`).
* Its refusals, each `= false`: an argument list one short (`short1024`), the two inputs given
  one block (`alias1024`), the first input one element smaller than its extent (`small1024`),
  and every buffer writable, the memory with no flags (`rw1024`: `Mem.Buffer` asks a buffer the
  kernel only reads to be a read-only block).
* A mistyped argument: `retK` (`retText`, one thread's `ret void` with one unused `i32`
  parameter, the bytes of tests/foot/ret_i32.nvptx.ll, whose imported program and function are
  `retP` and `retK` by `rfl`, `ret_prog`; `ret_foot`, `ret_int8`, `ret_int32`, `ret_route` and
  `ret_start` are stated at the imported ones) at its footprint (`ret_foot`) fails `pre?` at the
  8-bit word 0 (`ret_int8`, by the start's argument check `Func.checkArgs` alone:
  `ret_only_types`) and passes at the 32-bit word 0 (`ret_int32`), and so does
  `Kernel.footRoute` at one thread (`ret_route`); vector_addition's count as an 8-bit word fails
  `pre?` (`count8`).
* The start's argument check: `Sem.Grid.start` refuses `retK` at the 8-bit word 0 with
  `.unsupported` naming the argument and its type (a `#guard`), and starts it at the 32-bit word
  0 (`ret_start`), so `Sym.Grid.start_ok_at`'s statement at 5cc0d05c (no `hty` premise) is
  false (an `example`: its premises hold there). `spaces`: a pointer to a global block (space 1)
  fails the check at a `ptr addrspace(3)` parameter, alone or as a struct field, and passes
  there at a shared block (space 3) and at a generic (`ptr`) parameter, alone or as a struct
  field.
* `aggK`, `agg_named`: a `{ ptr, i64 }` argument with no attribute passes `Kernel.attrsOk` when
  its pointer names a block of the memory and fails when it names none.
* `vaddF_pre23`'s statement (MojoProofTest/Foot.lean, proved field by field there) by
  `pre?_sound` and evaluation, as an `example`.
* The old statements of `Witness.mem`, `Witness.mem_bytesIn` and `Witness.mem_free` (one list of
  buffers, every block writable, each at the first 16-byte aligned address after the one before
  it) as `example`s at the default flags and slot counts, and `Witness.allocAll`'s old step at no
  slot counts.

Each covers this one kernel at the launches, arguments and memories named.
-/

namespace MojoProofTest.PreDec

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels MojoProofTest.Kernel
open MojoProofTest.Foot

/-- The witness step's arguments at count `n`: buffer structs naming blocks 1, 2 and 3 (offset 0)
and the count as a 32-bit word. -/
def wargs (n : Nat) : List Val :=
  [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
   .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
   .agg [Witness.ptr 3, .agg [.agg [.agg []], .agg [.agg []]]],
   Witness.int 32 n]

/-- The witness memory of three buffers of `n` zero floats, with read-only flags `ro`. -/
def wmem (n : Nat) (ro : List Bool) : Mem :=
  Witness.mem Kernels.vadd.prog.layout (List.replicate 3 (4, List.replicate n 0)) ro

/-- **The caller's side passes at 1,024 floats**: with the inputs read-only and the output
writable, `pre?` passes at count 1,024. By evaluation. -/
theorem pre1024 : vaddF.pre? Kernels.vadd.fn_0 Kernels.vadd.prog.layout (wargs 1024)
    (wmem 1024 [true, true, false]) = true := by decide +kernel

/-- `vaddF.launch` passes at 4 blocks of 256 threads. By evaluation. -/
theorem launch1024 : vaddF.launch (launch2 4 1 256 1) = true := by decide +kernel

/-- **`vaddF.Pre` at 1,024 floats**, by `Kernel.Foot.pre?_sound` at `pre1024` and
`Witness.mem_free`. -/
theorem pre1024_sound : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout (wargs 1024)
    (wmem 1024 [true, true, false]) :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _) pre1024

/-- An argument list one short (no count) fails `pre?`. By evaluation. -/
theorem short1024 : vaddF.pre? Kernels.vadd.fn_0 Kernels.vadd.prog.layout (wargs 1024).dropLast
    (wmem 1024 [true, true, false]) = false := by decide +kernel

/-- The two inputs given one block (block 1) fail `pre?` (the buffers' blocks are not distinct).
By evaluation. -/
theorem alias1024 : vaddF.pre? Kernels.vadd.fn_0 Kernels.vadd.prog.layout
    ((wargs 1024).set 1 (.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]]))
    (wmem 1024 [true, true, false]) = false := by decide +kernel

/-- The first input one element smaller (1,023 floats) than its extent at count 1,024 fails
`pre?` (`Mem.Buffer`'s size). By evaluation. -/
theorem small1024 : vaddF.pre? Kernels.vadd.fn_0 Kernels.vadd.prog.layout (wargs 1024)
    (Witness.mem Kernels.vadd.prog.layout
      [(4, List.replicate 1023 0), (4, List.replicate 1024 0), (4, List.replicate 1024 0)]
      [true, true, false]) = false := by decide +kernel

/-- Every buffer writable (no flags, the memory before the flags) fails `pre?`: the inputs, which
the kernel only reads, are not read-only blocks. By evaluation. -/
theorem rw1024 : vaddF.pre? Kernels.vadd.fn_0 Kernels.vadd.prog.layout (wargs 1024)
    (wmem 1024 []) = false := by decide +kernel

/-- `vaddF_pre23`'s statement (MojoProofTest/Foot.lean), by `Kernel.Foot.pre?_sound` and
evaluation: `mem5` has no block from its `next` on by `Map2.Pre`'s `closed` (`pre5`). -/
example : L23.Valid ∧ vaddF.launch L23 = true ∧
    vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout (vaddArgs 5) mem5 :=
  ⟨valid23, by decide +kernel, Kernel.Foot.pre?_sound pre5.closed.above (by decide +kernel)⟩

/-- `Witness.mem`'s old definition: at the default flags and slot counts it is `allocAll` from
the empty memory at address 16 with no flags and no slot counts. -/
example (l : Layout) (bs : List (Nat × List Nat)) :
    Witness.mem l bs = Witness.allocAll l {} 1 bs [] [] := rfl

/-- `Witness.allocAll`'s old step, at no slot counts: the buffer at the slot `a` itself, the next
one from the first slot after it. -/
example (l : Layout) (m : Mem) (a w : Nat) (xs : List Nat) (bs : List (Nat × List Nat))
    (ro : List Bool) :
    Witness.allocAll l m a ((w, xs) :: bs) ro [] =
      Witness.allocAll l (m.alloc l 1 (w * xs.length) 16 true (ro.headD false) .all a a
        (xs.flatMap (leBytes w))).1 (a + (w * xs.length + 15) / 16) bs ro.tail [] := by
  simp [Witness.allocAll, Layout.roundUp]

/-- `Witness.mem_bytesIn`'s old statement, at the default flags and slot counts. -/
example (l : Layout) (bs : List (Nat × List Nat)) :
    (Witness.mem l bs).BytesIn (Witness.mem l bs).Known :=
  Witness.mem_bytesIn l bs

/-- `Witness.mem_free`'s old statement, at the default flags and slot counts. -/
example (l : Layout) (bs : List (Nat × List Nat)) : (Witness.mem l bs).FreeAbove :=
  Witness.mem_free l bs

/-- `Witness.allocAll_bytesIn`'s old statement, at no flags and no slot counts (`allocAll`
takes them last). -/
example {l : Layout} {S : Nat → Prop} :
    ∀ {m : Mem} (a : Nat) (bs : List (Nat × List Nat)), m.BytesIn S →
      (Witness.allocAll l m a bs [] []).BytesIn S :=
  fun a bs => Witness.allocAll_bytesIn a bs [] []

/-- `Witness.allocAll_free`'s old statement, at no flags and no slot counts. -/
example {l : Layout} :
    ∀ {m : Mem} (a : Nat) (bs : List (Nat × List Nat)), m.FreeAbove →
      (Witness.allocAll l m a bs [] []).FreeAbove :=
  fun a bs => Witness.allocAll_free a bs [] []

/-- The LLVM text of a kernel `@k` with one unused `i32` parameter and the one block `ret void`,
after NVPTX's first layout line (`Target.layoutLine`): the bytes of tests/foot/ret_i32.nvptx.ll
(the `#guard` below checks their digest). -/
def retText : String := Target.nvptx.layoutLine ++
  "define ptx_kernel void @k(i32 %0) {\n  ret void\n}\n"

-- tests/foot/ret_i32.nvptx.ll, whose SHA-256 digest is `retText`'s
set_option mojo_import.root "tests/foot" in
mojo_import "ret_i32.nvptx.ll" as retI

#guard SHA256.hex retText.toUTF8 == retI.prog.sha256

/-- The function `MojoProof.LLVM.parse` gives for `retText` (the `#guard` below checks it). -/
def retK : Func :=
  { linkage := [], cconv := some "ptx_kernel", retAttrs := [], ret := .void, name := "k",
    params := [⟨.int 32, [], some 0⟩], group := none, names := #["0", "1"],
    blocks := #[⟨1, #[], .ret none⟩] }

/-- The program `Module.check` makes of `retText`'s module (one kernel `@k`, NVPTX's first data
layout, `Target.nvptxLayout`, no intrinsics), with tests/foot/ret_i32.nvptx.ll's digest (the
`#guard` below checks it). -/
def retP : Program :=
  { module := { (default : Module) with datalayout := Target.nvptx.layouts.head?, funcs := #[retK] }
    sha256 := retI.prog.sha256, layout := Target.nvptxLayout, intrinsics := [], kernels := ["k"] }

#guard match parse retText.toUTF8 >>= (·.check retI.prog.sha256) with
  | .ok p => p.diff retP == []
  | .error _ => false

/-- The program `mojo_import` gives for tests/foot/ret_i32.nvptx.ll is `retP`, its function
`retK`. By `rfl`. -/
theorem ret_prog : retI.prog = retP ∧ retI.fn_0 = retK := ⟨rfl, rfl⟩

/-- `retK`'s one path: its block with the block checker's summary and its obligations. -/
def retPaths : List (List (Nat × List Cond × Summary)) :=
  let s := (summarizeAt false retP retK 1 0 fun σ tm => σ.exitAt retK 1 tm).getD default
  [[(1, s.obls, s)]]

/-- `Kernel.footOf` accepts `retK`'s one path, at the program and function `mojo_import` gives
for tests/foot/ret_i32.nvptx.ll (`ret_prog`). By evaluation. -/
theorem ret_foot : (Kernel.footOf retI.prog retI.fn_0 retPaths).isSome = true := by decide +kernel

/-- **A mistyped argument fails `pre?`**: at `retK`'s footprint, the 8-bit word 0 for the `i32`
parameter fails `pre?`. At the imported program and function. By evaluation. -/
theorem ret_int8 : (Kernel.footOf retI.prog retI.fn_0 retPaths).map
    (·.pre? retI.fn_0 retI.prog.layout [Witness.int 8 0] {}) = some false := by decide +kernel

/-- At `retK`'s footprint, the 32-bit word 0 for the `i32` parameter passes `pre?`. At the
imported program and function. By evaluation. -/
theorem ret_int32 : (Kernel.footOf retI.prog retI.fn_0 retPaths).map
    (·.pre? retI.fn_0 retI.prog.layout [Witness.int 32 0] {}) = some true := by decide +kernel

/-- At `retK`, the 8-bit word 0 and the empty memory, the start's argument check
`Func.checkArgs` fails and `Kernel.byvalOk`, `Kernel.attrsOk` and `Func.byvalPlaced` pass:
`ret_int8`'s refusal is the argument check's. By evaluation. -/
theorem ret_only_types : (retK.checkArgs retP.layout {} [Witness.int 8 0]).toBool = false ∧
    Kernel.byvalOk retP.layout retK [Witness.int 8 0] = true ∧
    Kernel.attrsOk retP.layout retK [Witness.int 8 0] {} = true ∧
    retK.byvalPlaced retP.layout [Witness.int 8 0] = true := by decide +kernel

/-- `Kernel.footRoute` at `retK`, one thread (`launch2 1 1 1 1`) and the empty memory fails at
the 8-bit word 0 and passes at the 32-bit word 0. At the imported program and function. By
evaluation. -/
theorem ret_route :
    Kernel.footRoute retI.prog retI.fn_0 retPaths (launch2 1 1 1 1) [Witness.int 8 0] {} = false ∧
    Kernel.footRoute retI.prog retI.fn_0 retPaths (launch2 1 1 1 1) [Witness.int 32 0] {} =
      true := by
  decide +kernel

/-- vector_addition's count given as an 8-bit word (1,024) fails `pre?`, at the memory
`pre1024` passes at. By evaluation. -/
theorem count8 : vaddF.pre? Kernels.vadd.fn_0 Kernels.vadd.prog.layout
    ((wargs 1024).set 3 (Witness.int 8 1024)) (wmem 1024 [true, true, false]) = false := by
  decide +kernel

/-- `retK` with its one parameter a `{ ptr, i64 }` struct with no attribute. -/
def aggK : Func := { retK with params := [⟨.struct [.ptr 0, .int 64], [], some 0⟩] }

/-- **An aggregate argument holding a pointer passes `Kernel.attrsOk`** when the pointer names a
block of the memory (block 1 of `wmem 4`), and fails when it does not (block 9). By
evaluation. -/
theorem agg_named :
    Kernel.attrsOk retP.layout aggK [.agg [Witness.ptr 1, Witness.int 64 0]]
      (wmem 4 [true, true, false]) = true ∧
    Kernel.attrsOk retP.layout aggK [.agg [Witness.ptr 9, Witness.int 64 0]]
      (wmem 4 [true, true, false]) = false := by decide +kernel

/-- **The start refuses a mistyped argument**: `Sem.Grid.start` at `retK`, one thread
(`launch2 1 1 1 1`) and the empty memory fails at the 8-bit word 0 for its `i32` parameter and
starts at the 32-bit word 0. At the imported program and function. By evaluation; the `#guard`
below checks the fault. -/
theorem ret_start :
    (Sem.Grid.start retI.prog retI.fn_0 (launch2 1 1 1 1) [Witness.int 8 0] {} (fun _ => 0)
      (fun _ _ => 0)).toBool = false ∧
    (Sem.Grid.start retI.prog retI.fn_0 (launch2 1 1 1 1) [Witness.int 32 0] {} (fun _ => 0)
      (fun _ _ => 0)).toBool = true := by decide +kernel

#guard match Sem.Grid.start retI.prog retI.fn_0 (launch2 1 1 1 1) [Witness.int 8 0] {}
    (fun _ => 0) (fun _ _ => 0) with
  | .error (.unsupported s) => s == "argument 0 (from 0) of @k is not a value of its type i32"
  | _ => false

-- `ret_foot`, `ret_int8`, `ret_int32`, `ret_route` and `ret_start` as they were stated at 7c0d0b30,
-- at the hand-built `retP` and `retK`, `retP` now with the imported digest where 7c0d0b30's had
-- `sha256 := ""`: each from its statement at the imported program and function and `ret_prog`
example : (Kernel.footOf retP retK retPaths).isSome = true := by
  rw [← ret_prog.1, ← ret_prog.2]; exact ret_foot
example : (Kernel.footOf retP retK retPaths).map
    (·.pre? retK retP.layout [Witness.int 8 0] {}) = some false := by
  rw [← ret_prog.1, ← ret_prog.2]; exact ret_int8
example : (Kernel.footOf retP retK retPaths).map
    (·.pre? retK retP.layout [Witness.int 32 0] {}) = some true := by
  rw [← ret_prog.1, ← ret_prog.2]; exact ret_int32
example :
    Kernel.footRoute retP retK retPaths (launch2 1 1 1 1) [Witness.int 8 0] {} = false ∧
    Kernel.footRoute retP retK retPaths (launch2 1 1 1 1) [Witness.int 32 0] {} = true := by
  rw [← ret_prog.1, ← ret_prog.2]; exact ret_route
example :
    (Sem.Grid.start retP retK (launch2 1 1 1 1) [Witness.int 8 0] {} (fun _ => 0)
      (fun _ _ => 0)).toBool = false ∧
    (Sem.Grid.start retP retK (launch2 1 1 1 1) [Witness.int 32 0] {} (fun _ => 0)
      (fun _ _ => 0)).toBool = true := by
  rw [← ret_prog.1, ← ret_prog.2]; exact ret_start

-- `Sym.Grid.start_ok_at`'s statement at 5cc0d05c (its two auto-params written as premises) is
-- false: at `retK`, one thread, the 8-bit word 0 and the empty memory its premises hold, and the
-- start refuses (`ret_start`). Its premises' names are kept, unreferenced, hence the option.
set_option linter.unusedVariables false in
example : ¬ (∀ {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    {R : Mem → Prop}
    (ch : Nat → Nat) (oracle : Nat → Nat → Nat) (hf : fn.check prog.module = .ok ())
    (hk : fn.checkLaunch prog.module L.block args.length = .ok ()) (hC : m.Closed args)
    (hg : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : ∀ {m m' : Mem} {space size align : Nat} {live readOnly : Bool} {owner : Owner}
      {addr gaddr : Nat} {init : List MemByte} {d : Nat},
      m.allocNext prog.layout space size align live readOnly owner addr gaddr init =
        .ok (m', d) → R m → R m')
    (hm : R m)
    (hbv : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t, Attr.ty "byval" t ∈ p.attrs →
      (prog.layout.encode t v).isSome)
    (hpl : ∀ p v, (p, v) ∈ fn.params.zip args → (∀ t, Attr.ty "byval" t ∉ p.attrs) →
      ∀ m : Mem, R m → ∃ v', withAttrs prog.layout m p.ty p.attrs v = .ok v')
    (hal : fn.byvalPlaced prog.layout args = true)
    (hfn : prog.entry fn.name = some fn)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true),
    ∃ g c, Sem.Grid.start prog fn L args m ch oracle = .ok (g, c)) := fun h => by
  have hb : Kernel.byvalOk retP.layout retK [Witness.int 8 0] = true := by decide +kernel
  have ht : Kernel.attrsOk retP.layout retK [Witness.int 8 0] {} = true := by decide +kernel
  obtain ⟨g, c, hs⟩ := h (prog := retP) (fn := retK) (L := launch2 1 1 1 1)
    (args := [Witness.int 8 0]) (m := {}) (R := ({} : Mem).KeepsBlocks) (fun _ => 0)
    (fun _ _ => 0) (isOk_unit (by decide +kernel)) (isOk_unit (by decide +kernel))
    (Mem.closed_of_check Mem.empty_freeAbove (isOk_unit (by decide +kernel)))
    (fun g hg => nomatch hg) (fun h hk => Mem.KeepsBlocks.allocNext h hk)
    (Mem.KeepsBlocks.refl _)
    (fun p v hq t ht => by obtain ⟨bs, he, -⟩ := Kernel.byvalOk_sound hb p v hq t ht; simp [he])
    (fun p v hq hn m' hm' => ⟨v, Kernel.attrsOk_sound ht p v hq hn m' hm'⟩)
    (by decide +kernel) rfl (by decide +kernel)
  have hr := ret_start.1
  rw [ret_prog.1, ret_prog.2, hs] at hr
  cases hr

/-- `retK` with its one parameter a `ptr addrspace(3)` (a shared pointer). -/
def shK : Func := { retK with params := [⟨.ptr 3, [], some 0⟩] }

/-- `retK` with its one parameter a generic `ptr`. -/
def genK : Func := { retK with params := [⟨.ptr 0, [], some 0⟩] }

/-- `retK` with its one parameter a `{ ptr addrspace(3), i64 }` struct with no attribute. -/
def shAggK : Func := { retK with params := [⟨.struct [.ptr 3, .int 64], [], some 0⟩] }

/-- The memory of one live shared block (space 3) of 4 bytes, block 1. -/
def shMem : Mem := (({} : Mem).alloc retP.layout 3 4 4 true false .all 0 0).1

/-- **The argument check's address spaces** (`Func.checkArgs`): block 1 of `wmem 4` (global,
space 1) fails at a `ptr addrspace(3)` parameter and as the `ptr addrspace(3)` field of a struct
argument; block 1 of `shMem` (shared, space 3) passes at both; block 1 of `wmem 4` passes at a
generic `ptr` parameter and as the generic field of `aggK`'s struct. By evaluation; the `#guard`
below checks the first fault. -/
theorem spaces :
    (shK.checkArgs retP.layout (wmem 4 [true, true, false]) [Witness.ptr 1]).toBool = false ∧
    (shK.checkArgs retP.layout shMem [Witness.ptr 1]).toBool = true ∧
    (shAggK.checkArgs retP.layout (wmem 4 [true, true, false])
      [.agg [Witness.ptr 1, Witness.int 64 0]]).toBool = false ∧
    (shAggK.checkArgs retP.layout shMem [.agg [Witness.ptr 1, Witness.int 64 0]]).toBool = true ∧
    (genK.checkArgs retP.layout (wmem 4 [true, true, false]) [Witness.ptr 1]).toBool = true ∧
    (aggK.checkArgs retP.layout (wmem 4 [true, true, false])
      [.agg [Witness.ptr 1, Witness.int 64 0]]).toBool = true := by decide +kernel

#guard match shK.checkArgs retP.layout (wmem 4 [true, true, false]) [Witness.ptr 1] with
  | .error (.unsupported s) => s == "argument 0 (from 0) of @k names a block of another \
      address space than its type ptr addrspace(3)"
  | _ => false

/-- The program of `retP` with the one function `f` in its module (in place of `retK`). -/
def progOf (f : Func) : Program := { retP with module := { retP.module with funcs := #[f] } }

/-- `Sem.Grid.start` of `progOf f`'s kernel `f`, one thread (`launch2 1 1 1 1`), on the
arguments `args` and the empty memory. -/
def startOf (f : Func) (args : List Val) : Except Fault (Grid × (Nat → Ctx)) :=
  Sem.Grid.start (progOf f) f (launch2 1 1 1 1) args {} (fun _ => 0) (fun _ _ => 0)

/-- `retK` with its one parameter a `ptr addrspace(3) byval(i32)`: a `byval` pointer of the
shared space. -/
def bvShK : Func := { retK with params := [⟨.ptr 3, [.ty "byval" (.int 32)], some 0⟩] }

/-- `retK` with its one parameter a `ptr byval(i32)`: a `byval` pointer of the generic space. -/
def bvK : Func := { retK with params := [⟨.ptr 0, [.ty "byval" (.int 32)], some 0⟩] }

/-- `retK` with its one parameter an `<8 x i1>`, a vector `Layout.encode` does not store. -/
def v8K : Func := { retK with params := [⟨.vec 8 (.int 1), [], some 0⟩] }

/-- `retK` with its one parameter a `float range(i32 0, 2)`: a `range` on a non-integer. -/
def frK : Func := { retK with params := [⟨.fp .float, [.range (.int 32) 0 2], some 0⟩] }

/-- `retK` with its one parameter an `i32 range(i32 0, 2)`. -/
def irK : Func := { retK with params := [⟨.int 32, [.range (.int 32) 0 2], some 0⟩] }

/-- **The start's argument types and `byval` spaces** (`Func.check`, `Func.checkArgs`,
`withAttrs`), each refusal with an accepted neighbour, at one thread and the empty memory: the
`byval` pointer of the shared space is refused whatever the payload (by `Func.check`'s
`Param.byvalBad`, before any argument is read), the generic one starts at the 32-bit word 0; the
`<8 x i1>` parameter starts at eight 1-bit words and is refused at seven, and at
eight 8-bit words; the `float range(i32 0, 2)` parameter is refused (by `Func.check`, before any
argument is read) at a float's 32-bit word and at `poison`, and the `i32 range(i32 0, 2)` one
starts at the word 1 and at the word 5 (poison, with no `noundef`). By evaluation; the `#guard`s
below check the faults. -/
theorem arg_types :
    (startOf bvShK [Witness.int 32 0]).toBool = false ∧
    (startOf bvK [Witness.int 32 0]).toBool = true ∧
    (startOf v8K [.vec (List.replicate 8 (Witness.int 1 1))]).toBool = true ∧
    (startOf v8K [.vec (List.replicate 7 (Witness.int 1 1))]).toBool = false ∧
    (startOf v8K [.vec (List.replicate 8 (Witness.int 8 1))]).toBool = false ∧
    (startOf frK [Witness.int 32 0]).toBool = false ∧
    (startOf frK [.poison]).toBool = false ∧
    (startOf irK [Witness.int 32 1]).toBool = true ∧
    (startOf irK [Witness.int 32 5]).toBool = true := by decide +kernel

#guard match startOf bvShK [Witness.int 32 0] with
  | .error (.unsupported s) => s == "a parameter of @k is of type ptr addrspace(3) and marked \
      byval: this library's restriction, the launch and the semantics make the hidden copy in \
      the generic space, of type ptr"
  | _ => false

#guard match startOf v8K [.vec (List.replicate 7 (Witness.int 1 1))] with
  | .error (.unsupported s) => s == "argument 0 (from 0) of @k is not a value of its type \
      <8 x i1>"
  | _ => false

#guard [startOf frK [Witness.int 32 0], startOf frK [.poison]].all fun
  | .error (.unsupported s) => s == "range(i32 0, 2) on a value of type float, where LangRef \
      (\"Parameter Attributes\", range) says \"This attribute may only be applied to parameters \
      or return values with integer or vector of integer types\""
  | _ => false

end MojoProofTest.PreDec
