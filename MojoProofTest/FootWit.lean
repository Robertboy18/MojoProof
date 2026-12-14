import MojoProofTest.FootFams

/-!
# `mojo_foot`'s witness and entry check at synthetic kernels

Synthetic programs for `mojo_foot` (MojoProof/Kernels/FootCmd.lean), written here; the first two
also files of tests/foot that `mojo_import` reads, each hand-built program and function equal to
the imported ones by `rfl` (`range_prog`, `ptr_prog`):

* `rangeK` (tests/foot/wit_range.nvptx.ll, `witRange`): a kernel of one block, `add i32 1, 1`
  then `ret void`, with one unused `i32 noundef range(i32 0, 2)` parameter (the unused `add` makes
  the block's summary, which `mojo_kernel` adds, unlike a lone `ret void`'s), with no launch limit
  and no global, and no earlier `covers` theorem, so `mojo_foot rangeFam`, at `witRange.prog`,
  runs `mojo_kernel` for it (`coversFor`). `mojo_kernel n := rangeP rangeK` alone is refused at
  its step 5: `n.starts` is the start at every word of the scalar, and `noundef range(i32 0, 2)`
  refuses the word 2. `coversFor` stops `mojo_kernel` before that step, so `rangeFam`, its
  footprint and its witness at the word 0 are added, with `n.covers` and `n.sound_of` at
  `n := rangeFam` and none of `n.args`, `n.starts` and `n.sound`.
* `ptrK` (tests/foot/wit_ptr.nvptx.ll, `witPtr`): `ret void` with an unused `i32` parameter and an
  unused `ptr addrspace(1) nonnull align 32` one. `mojo_foot ptrFam`, at `witPtr.prog`, reuses
  `ptr.covers`; its witness gives the pointer a read-only global block of its own, block 1, of one
  zero byte at address 32 (`ptrFam.wit`, its statement pinned). The pointer to block 0 (the witness
  before) fails `Kernel.attrsOk` (`ptr_zero`), and so does a pointer to that block at address 16
  (`ptr_16`). At the witness the attributes give the arguments back on every memory that keeps its
  blocks, and not on every memory (`ptr_attrs_kept`); the start succeeds there by `Grid.start_ok`
  (`ptr_start_imp`, at `witPtr.prog`; `ptr_start` at `ptrP`).
* `F32`: `posFam.foot` (MojoProofTest/FootFams.lean, vector_addition's footprint with a `range`
  count) with each buffer's alignment 32, a footprint built here, not one `Kernel.footOf` gives
  for vector_addition's `float` accesses. `footWitness` gives its buffers the slot count 2, so
  addresses 32, 64 and 96, where `Kernel.Foot.Pre` holds (`f32_pre`); at 16, 32 and 48 (each
  buffer at the first 16-byte aligned address after the one before it) `pre?` fails
  (`f32_old`).
* `fnHuge` (`fnRange 268435456 268435457`): vector_addition's kernel with its count's one word
  `2 ^ 28`, so its three buffers ask for `2 ^ 30` bytes each at the witness; `mojo_foot hugeFam`
  refuses, naming the witness's limit of `2 ^ 20` bytes, before it builds any byte.

Statements about these kernels, launches and memories.
-/

namespace MojoProofTest.FootWit

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels MojoProofTest.PreDec
open MojoProofTest.FootFams

/-! ### A `range` scalar: `coversFor` without `mojo_kernel`'s step 5 -/

-- tests/foot/wit_range.nvptx.ll: a kernel `@k` with one `i32 noundef range(i32 0, 2)` parameter
-- and the one block `%2 = add i32 1, 1` then `ret void`, after NVPTX's first layout line
set_option mojo_import.root "tests/foot" in
mojo_import "wit_range.nvptx.ll" as witRange

/-- `retK` (MojoProofTest/PreDec.lean) with its parameter given `noundef range(i32 0, 2)` and the
`add` before its `ret void`: the function the importer gives for tests/foot/wit_range.nvptx.ll
(`range_prog`). -/
def rangeK : Func :=
  { retK with
    params := [⟨.int 32, [.flag "noundef", .range (.int 32) 0 2], some 0⟩]
    names := #["0", "1", "2"]
    blocks := #[⟨1, #[{ res := some 2, inst := .bin .add default (.int 32) (.int 1) (.int 1) }],
      .ret none⟩] }

/-- The one-function program of `rangeK`, `retP`'s otherwise, with tests/foot/wit_range.nvptx.ll's
digest. -/
def rangeP : Program :=
  { retP with module := { retP.module with funcs := #[rangeK] }, sha256 := witRange.prog.sha256 }

/-- The program `mojo_import` gives for tests/foot/wit_range.nvptx.ll is `rangeP`, its function
`rangeK`. By `rfl`. -/
theorem range_prog : witRange.prog = rangeP ∧ witRange.fn_0 = rangeK := ⟨rfl, rfl⟩

mojo_foot rangeFam := witRange.prog witRange.fn_0

/-- `rangeFam`'s witness: one thread, the word 0 (the least of `range(i32 0, 2)`), no buffer. -/
example : Kernel.Foot.launch rangeFam.foot (launch2 1 1 1 1) = true ∧
    Kernel.Foot.Pre rangeFam.foot witRange.fn_0 witRange.prog.layout [Witness.int 32 0]
      (Witness.mem witRange.prog.layout []) :=
  rangeFam.wit

/-- `rangeFam.wit`'s statement at 6c1a208b, at the hand-built `rangeP` and `rangeK`: from its
statement at the imported program and function and `range_prog`. -/
example : Kernel.Foot.launch rangeFam.foot (launch2 1 1 1 1) = true ∧
    Kernel.Foot.Pre rangeFam.foot rangeK rangeP.layout [Witness.int 32 0]
      (Witness.mem rangeP.layout []) := by
  rw [← range_prog.1, ← range_prog.2]; exact rangeFam.wit

-- `rangeFam`, `rangeFam.covers`, `rangeFam.foot_eq` and `rangeFam.sound_of` at 6c1a208b, where
-- `mojo_foot rangeFam := rangeP rangeK` stated them at the hand-built program and function: each
-- from its statement at the imported ones and `range_prog`
example {L : Launch} {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} :
    rangeFam.foot.launch L = true → Kernel.Foot.Pre rangeFam.foot rangeK rangeP.layout args m →
    Kernel.Safe rangeP rangeK L args m adm (fun m => some m.blocks) := by
  rw [← range_prog.1, ← range_prog.2]; exact rangeFam
example : coversEntry rangeP rangeK rangeFam.paths = true := by
  rw [← range_prog.1, ← range_prog.2]; exact rangeFam.covers
example : Kernel.footOf rangeP rangeK rangeFam.paths = some rangeFam.foot := by
  rw [← range_prog.1, ← range_prog.2]; exact rangeFam.foot_eq
example {L : Launch} {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {β : Type} {obs : Mem → Option β} {R : β → Prop} : m.BytesIn m.Known →
    (∀ ch oracle, adm ch oracle → ∃ g c, Grid.start rangeP rangeK L args m ch oracle = .ok (g, c)) →
    (∀ m m' : Mem, m.blocks = m'.blocks → obs m = obs m') →
    (∀ ch oracle g c, adm ch oracle → Grid.start rangeP rangeK L args m ch oracle = .ok (g, c) →
      ∃ P : Nat → Mem → Prop, P 0 g.mem ∧
        (∀ k < g.threads.size, ∀ m' f, P k m' → (Grid.thread g k).frames = [f] →
          ∃ ps ∈ rangeFam.paths, Ret (Valuation.entry (c k) 0 m' f) (P (k + 1)) ps) ∧
        (∀ m', P g.threads.size m' →
          ((∀ a, Event.access a ∈ m'.trace → a.who.thread < volume L.grid * volume L.block ∧
              a.who.cta = a.who.thread / volume L.block) → Trace.Shaped m'.trace.reverse →
            MojoProof.Core.racy sig (m'.trace.map (Event.toCore L)).reverse = false) ∧
          MojoProof.Core.kept sig (m'.trace.map (Event.toCore L)).reverse = true ∧
          ∃ y, obs m' = some y ∧ R y)) →
    Kernel.Sound rangeP rangeK L args m adm obs R := by
  rw [← range_prog.1, ← range_prog.2]; exact rangeFam.sound_of

-- `coversFor` added `mojo_kernel`'s declarations up to the kernel theorem from the paths, and
-- none of its step 5
open Lean in
run_cmd do
  let env ← getEnv
  let ns ← getCurrNamespace
  for c in [`rangeFam.covers, `rangeFam.sound_of] do
    unless env.contains (ns ++ c) do throwError "{c} is missing"
  for c in [`rangeFam.args, `rangeFam.starts, `rangeFam.sound] do
    if env.contains (ns ++ c) then throwError "{c} is present"

/-! ### An unused plain pointer -/

-- tests/foot/wit_ptr.nvptx.ll: a kernel `@k` with an unused `i32` parameter, an unused
-- `ptr addrspace(1) nonnull align 32` parameter and the one block `ret void`, after NVPTX's first
-- layout line
set_option mojo_import.root "tests/foot" in
mojo_import "wit_ptr.nvptx.ll" as witPtr

/-- The function the importer gives for tests/foot/wit_ptr.nvptx.ll (`ptr_prog`). -/
def ptrK : Func :=
  { retK with
    params := [⟨.int 32, [], some 0⟩, ⟨.ptr 1, [.flag "nonnull", .int "align" 32], some 1⟩]
    names := #["0", "1", "2"]
    blocks := #[⟨2, #[], .ret none⟩] }

/-- The one-function program of `ptrK`, `retP`'s otherwise, with tests/foot/wit_ptr.nvptx.ll's
digest. -/
def ptrP : Program :=
  { retP with module := { retP.module with funcs := #[ptrK] }, sha256 := witPtr.prog.sha256 }

/-- The program `mojo_import` gives for tests/foot/wit_ptr.nvptx.ll is `ptrP`, its function `ptrK`.
By `rfl`. -/
theorem ptr_prog : witPtr.prog = ptrP ∧ witPtr.fn_0 = ptrK := ⟨rfl, rfl⟩

/-- The one path of tests/foot/wit_ptr.nvptx.ll's function: its block with the block checker's
summary and its obligations. -/
def ptrPaths : List (List (Nat × List Cond × Summary)) :=
  let s := (summarizeAt false witPtr.prog witPtr.fn_0 2 0 fun σ tm =>
    σ.exitAt witPtr.fn_0 2 tm).getD default
  [[(2, s.obls, s)]]

/-- The entry check of that path, at the imported program and function. By `decide +kernel`. -/
theorem ptr.covers : coversEntry witPtr.prog witPtr.fn_0 ptrPaths = true := by decide +kernel

mojo_foot ptrFam := witPtr.prog witPtr.fn_0

/-- `ptrFam`'s witness: one thread, the word 0, and the pointer to block 1, a read-only block of
one zero byte at slot 2, address 32 (`ptrFam.foot` has no buffer). -/
example : Kernel.Foot.launch ptrFam.foot (launch2 1 1 1 1) = true ∧
    Kernel.Foot.Pre ptrFam.foot witPtr.fn_0 witPtr.prog.layout [Witness.int 32 0, Witness.ptr 1]
      (Witness.mem witPtr.prog.layout [(1, List.replicate 1 0)] [true] [2]) :=
  ptrFam.wit

/-- `ptrFam.wit`'s old statement, at the hand-built `ptrP` and `ptrK`: from its statement at the
imported program and function and `ptr_prog`. -/
example : Kernel.Foot.launch ptrFam.foot (launch2 1 1 1 1) = true ∧
    Kernel.Foot.Pre ptrFam.foot ptrK ptrP.layout [Witness.int 32 0, Witness.ptr 1]
      (Witness.mem ptrP.layout [(1, List.replicate 1 0)] [true] [2]) := by
  rw [← ptr_prog.1, ← ptr_prog.2]; exact ptrFam.wit

-- `ptr.covers`, `ptrFam` and `ptrFam.foot_eq` as they were stated at 7c0d0b30, at the hand-built
-- program and function (`mojo_foot ptrFam := ptrP ptrK`): each from its statement at the imported
-- ones and `ptr_prog`
example : coversEntry ptrP ptrK ptrPaths = true := by
  rw [← ptr_prog.1, ← ptr_prog.2]; exact ptr.covers
example {L : Launch} {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} :
    ptrFam.foot.launch L = true → Kernel.Foot.Pre ptrFam.foot ptrK ptrP.layout args m →
    Kernel.Safe ptrP ptrK L args m adm (fun m => some m.blocks) := by
  rw [← ptr_prog.1, ← ptr_prog.2]; exact ptrFam
example : Kernel.footOf ptrP ptrK ptrPaths = some ptrFam.foot := by
  rw [← ptr_prog.1, ← ptr_prog.2]; exact ptrFam.foot_eq

/-- The pointer to block 0 on the empty memory fails `Kernel.attrsOk`: it names no block of the
memory. By evaluation. -/
theorem ptr_zero :
    Kernel.attrsOk ptrP.layout ptrK [Witness.int 32 0, Witness.ptr 0]
      (Witness.mem ptrP.layout []) = false := by decide +kernel

/-- The pointer to block 1 at address 16 fails `Kernel.attrsOk`: `align 32` makes it `poison`.
By evaluation. -/
theorem ptr_16 :
    Kernel.attrsOk ptrP.layout ptrK [Witness.int 32 0, Witness.ptr 1]
      (Witness.mem ptrP.layout [(1, [0])] [true]) = false := by decide +kernel

/-- **`Kernel.sound_ptrs`' attribute premise at `ptrK`'s witness, where its form on every memory
is false**: at the witness's arguments, the word 0 and the pointer to block 1, the attributes of
each parameter give its argument back on every memory that keeps the blocks of the witness's
memory (`withAttrs`, `Mem.KeepsBlocks`), from `ptrFam.wit`'s field `attrs` (no parameter has
`byval`); on the empty memory the pointer's `nonnull align 32` fails (`Mem.addr` finds no
block 1), so the premise asked on every memory is false here. -/
theorem ptr_attrs_kept :
    (∀ p v, (p, v) ∈ ptrK.params.zip [Witness.int 32 0, Witness.ptr 1] → ∀ m',
      (Witness.mem ptrP.layout [(1, List.replicate 1 0)] [true] [2]).KeepsBlocks m' →
      withAttrs ptrP.layout m' p.ty p.attrs v = .ok v) ∧
    ¬ ∀ p v, (p, v) ∈ ptrK.params.zip [Witness.int 32 0, Witness.ptr 1] → ∀ m',
      withAttrs ptrP.layout m' p.ty p.attrs v = .ok v := by
  have hP := ptrFam.wit.2
  rw [ptr_prog.1, ptr_prog.2] at hP
  have hb : ∀ p ∈ ptrK.params, p.byval? = none := by decide +kernel
  refine ⟨fun p v hpv =>
    hP.attrs p v hpv (Kernel.byval_none (hb p (List.of_mem_zip hpv).1)), fun h => ?_⟩
  have h1 : withAttrs ptrP.layout {} (.ptr 1) [.flag "nonnull", .int "align" 32]
      (Witness.ptr 1) = .ok (Witness.ptr 1) :=
    h _ _ (List.mem_cons_of_mem _ (List.mem_singleton_self _)) {}
  have h0 : (withAttrs ptrP.layout ({} : Mem) (.ptr 1) [.flag "nonnull", .int "align" 32]
      (Witness.ptr 1)).toBool = false := by decide +kernel
  rw [h1] at h0
  cases h0

/-- **`Grid.start_ok` at `ptrK`'s witness, where its premise on every memory is false**: at one
thread (`launch2 1 1 1 1`), the witness's arguments and memory, every address choice and oracle,
the start succeeds, by `Grid.start_ok` with its attribute premise asked on the memories that keep
the witness's blocks (`ptrFam.wit`'s field `attrs`); the premise asked on every memory, that the
attributes give each argument some value, fails at the pointer on the empty memory. At the
program and function `mojo_import` gives for tests/foot/wit_ptr.nvptx.ll (`ptr_prog`). -/
theorem ptr_start_imp :
    (∀ ch oracle, ∃ g c, Grid.start witPtr.prog witPtr.fn_0 (launch2 1 1 1 1)
      [Witness.int 32 0, Witness.ptr 1]
      (Witness.mem witPtr.prog.layout [(1, List.replicate 1 0)] [true] [2]) ch oracle =
        .ok (g, c)) ∧
    ¬ ∀ p v, (p, v) ∈ witPtr.fn_0.params.zip [Witness.int 32 0, Witness.ptr 1] →
      (∀ t, Attr.ty "byval" t ∉ p.attrs) →
      ∀ m : Mem, ∃ v', withAttrs witPtr.prog.layout m p.ty p.attrs v = .ok v' := by
  have hP := ptrFam.wit.2
  rw [ptr_prog.1, ptr_prog.2] at hP ⊢
  have hb : ∀ p ∈ ptrK.params, p.byval? = none := by decide +kernel
  refine ⟨fun ch oracle => Sym.Grid.start_ok ch oracle rfl rfl hP.closed
    (fun g hg => by rw [show ptrP.module.globals.toList = [] from rfl] at hg; cases hg)
    (fun p v hq t ht => absurd ht (Kernel.byval_none (hb p (List.of_mem_zip hq).1) t))
    (fun p v hq hn m' hm' => ⟨v, hP.attrs p v hq hn m' hm'⟩) hP.placed (hty := hP.typed),
    fun h => ?_⟩
  have hq : (ptrK.params[1]'(by decide), Witness.ptr 1) ∈
      ptrK.params.zip [Witness.int 32 0, Witness.ptr 1] :=
    List.mem_cons_of_mem _ (List.mem_singleton_self _)
  obtain ⟨v', hv⟩ := h _ _ hq (Kernel.byval_none (hb _ (List.of_mem_zip hq).1)) {}
  have h0 : (withAttrs ptrP.layout ({} : Mem) (ptrK.params[1]'(by decide)).ty
      (ptrK.params[1]'(by decide)).attrs (Witness.ptr 1)).toBool = false := by decide +kernel
  rw [hv] at h0
  cases h0

/-- **`Grid.start_ok` at `ptrK`'s witness, at the hand-built `ptrP` and `ptrK`**: `ptr_start_imp`
by `ptr_prog`. -/
theorem ptr_start :
    (∀ ch oracle, ∃ g c, Grid.start ptrP ptrK (launch2 1 1 1 1) [Witness.int 32 0, Witness.ptr 1]
      (Witness.mem ptrP.layout [(1, List.replicate 1 0)] [true] [2]) ch oracle = .ok (g, c)) ∧
    ¬ ∀ p v, (p, v) ∈ ptrK.params.zip [Witness.int 32 0, Witness.ptr 1] →
      (∀ t, Attr.ty "byval" t ∉ p.attrs) →
      ∀ m : Mem, ∃ v', withAttrs ptrP.layout m p.ty p.attrs v = .ok v' := by
  rw [← ptr_prog.1, ← ptr_prog.2]; exact ptr_start_imp

/-! ### Buffers at alignment 32 -/

/-- `posFam.foot` with each buffer's alignment 32. -/
def F32 : Kernel.Foot :=
  { posFam.foot with bufs := posFam.foot.bufs.map ({ · with align := 32 }) }

/-- The arguments of `posFam`'s witness: the three buffers' structs at blocks 1, 2 and 3, and the
count 1. -/
def posArgs : List Val :=
  [.agg [Witness.ptr 1, .agg [.agg [.agg []], .agg [.agg []]]],
   .agg [Witness.ptr 2, .agg [.agg [.agg []], .agg [.agg []]]],
   .agg [Witness.ptr 3, .agg [.agg [.agg []], .agg [.agg []]]], Witness.int 32 1]

-- `footWitness` at `F32`: `posArgs`, three buffers of 4 zero bytes, the inputs read-only, each
-- buffer at slot count 2; and `pre?` passes there
#guard match footWitness F32 (vaddReq fnPos).layout fnPos with
  | .ok (args, bufs, ro, al) =>
      args == posArgs && bufs == List.replicate 3 (1, [0, 0, 0, 0]) && ro == [true, true, false] &&
      al == [2, 2, 2] &&
      (preWhy F32 fnPos (vaddReq fnPos).layout args
        (Witness.mem (vaddReq fnPos).layout bufs ro al)).isNone
  | .error _ => false

/-- `fnPos` with no attribute on its count, so that `Kernel.attrsOk` reads no `range` there. -/
def fnBare : Func := { fnPos with params := fnPos.params.modify 3 ({ · with attrs := [] }) }

-- With no scalar in the footprint and the count `undef`, which `Func.checkArgs` and
-- `Kernel.attrsOk` let pass, every conjunct passes: the footprint has no product factor
-- (`Kernel.Foot.factors`), so the field `ints` asks nothing of the count; `Kernel.intsOk`, the test
-- at every integer parameter, fails there; at the word 1 every conjunct passes
#guard (preWhy { F32 with scalars := [] } fnBare (vaddReq fnPos).layout (posArgs.set 3 .undef)
    (Witness.mem (vaddReq fnPos).layout (List.replicate 3 (1, List.replicate 4 0))
      [true, true, false] [2, 2, 2])).isNone &&
  !Kernel.intsOk fnBare (posArgs.set 3 .undef)
#guard (preWhy { F32 with scalars := [] } fnBare (vaddReq fnPos).layout posArgs
    (Witness.mem (vaddReq fnPos).layout (List.replicate 3 (1, List.replicate 4 0))
      [true, true, false] [2, 2, 2])).isNone

/-- **`F32`'s caller's side holds at its witness**: the buffers at addresses 32, 64 and 96. By
`Kernel.Foot.pre?_sound` and evaluation. -/
theorem f32_pre : Kernel.Foot.Pre F32 fnPos (vaddReq fnPos).layout posArgs
    (Witness.mem (vaddReq fnPos).layout (List.replicate 3 (1, List.replicate 4 0))
      [true, true, false] [2, 2, 2]) :=
  Kernel.Foot.pre?_sound (Witness.mem_free _ _) (by decide +kernel)

/-- At addresses 16, 32 and 48 (no slot counts), `F32`'s `pre?` fails. By evaluation. -/
theorem f32_old : F32.pre? fnPos (vaddReq fnPos).layout posArgs
    (Witness.mem (vaddReq fnPos).layout (List.replicate 3 (1, List.replicate 4 0))
      [true, true, false]) = false := by decide +kernel

/-! ### A huge least count -/

/-- vector_addition's kernel with its count given `range(i32 268435456, 268435457)`: its one
admitted word is `2 ^ 28`. -/
def fnHuge : Func := fnRange 268435456 268435457

/-- The entry check of vector_addition's paths at `fnHuge` in `vaddReq fnHuge`. By
`decide +kernel`. -/
theorem huge.covers : coversEntry (vaddReq fnHuge) fnHuge Kernels.vadd.paths = true := by
  decide +kernel

/--
error: mojo_foot: no witness of the footprint of fnHuge: its blocks at the witness's arguments
hold 3221225472 bytes ([1073741824, 1073741824, 1073741824]), more than the witness's limit of 2 ^
20 bytes, checked before any byte is built
-/
#guard_msgs (whitespace := lax) in
mojo_foot hugeFam := (vaddReq fnHuge) fnHuge

end MojoProofTest.FootWit
