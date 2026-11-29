import MojoProof.Kernels.Apart
import MojoProofTest.Kernel

/-!
# The elementwise kernels' witnesses with the address check, at one launch each

The witnesses of the kernel theorems of `vector_addition`, vector_multiply and
vector_subtraction (`Kernels.vadd.correct`, `Kernels.vmul.correct`, `Kernels.vsub.correct`) on 2
blocks of 3 threads (`L23`) with count 5, at the separating choice `Kernel.SepChoice` and the
oracle family 0 everywhere (`ω₀`), on memories whose blocks the address check accepts: `memS`
(`x5`, `y5`) and `memSV` (`x5`, `x5`), `Map2.mem` with block `i + 1` at address `32 (i + 1)` in
space 1 and in the generic space (`sepAddr` at alignment 16: 20-byte blocks from 32, 64 and 96,
so no two overlap; `mem5`'s blocks from 16, 32 and 48 overlap in space 1). Each witness
(`vadd_sep`, `vmul_sep`, `vsub_sep`) is a theorem with no binder and no premise whose observed run
meets its theorem's `Elem.Out`, is `Kernel.Apart` at the program's pointer widths
(`Kernel.apart_of_obs` at the kernel's `covers`, the memory's known pointer bytes
(`Mem.Closed.bytesIn`), `map2_free` and the admission `Kernel.admitsApart` by `decide +kernel`;
the kernels are loop-free and have no `alloca`), has thread 0's output float finite (`vadd_fin`,
`vmul_fin`, `vsub_fin`: `Elem.Out.map2_word` at cell 0 and evaluation), and has it equal, where
it is finite, to TorchLean's result with the rounded real value (`vadd_real`, `vmul_real`,
`vsub_real` at that run); so the equation's hypothesis is proved at this run. The `example` after
each witness is its statement before the finiteness conjunct, from it. `map2_free` covers every
memory `Map2.mem` builds; the rest covers these launches, memories, choice and oracle only.
-/

namespace MojoProofTest.ElemSep

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Kernel
open FloatLib.Floats.Formats.BinaryInterchange

/-- **`Map2.mem` has no block from its `next` on** (`Mem.alloc_freeAbove` three times), for every
layout, element type, encoding, alignment, inputs, output length and address choices. -/
theorem map2_free {α : Type} [TorchLean.Storage α] (l : Layout) (t : Ty) (enc : α → Val)
    (al : Nat) {N : Nat} (x y : TorchLean.Tensor α [N]) (no : Nat) (A G : Fin 3 → Nat) :
    (Map2.mem l t enc al x y no A G).FreeAbove :=
  Mem.alloc_freeAbove (Mem.alloc_freeAbove (Mem.alloc_freeAbove Mem.empty_freeAbove
    _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _

/-- Block `i + 1`'s address, in units of the alignment: `2 (i + 1)`. -/
def sepAddr : Fin 3 → Nat := fun i => 2 * i.val + 2

/-- The caller's memory for `x5`, `y5` and an output of 5 floats at alignment 16, under
`vector_addition`'s layout: block `i + 1` at address `32 (i + 1)` in space 1 and the generic
space. -/
def memS : Mem :=
  Map2.mem Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 16 x5 y5 5 sepAddr sepAddr

/-- `memS` meets `Map2.Pre` with `vector_addition`'s tail at blocks 1, 2, 3 and count 5
(`Map2.pre_mem`; its address premises by evaluation). -/
theorem preS : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) 16
    Kernels.vadd.argTail memS 1 2 3 5 x5 y5 :=
  Map2.pre_mem (Layout.Codec.float _ .float) (fun _ => trivial) 16 x5 y5 (by decide) (by decide)
    (Nat.le_refl 5) _ _ (by decide +kernel) (by decide +kernel) (by decide +kernel) rfl

/-- `memS` for `x5` and `x5`, under vector_multiply's layout. -/
def memSV : Mem :=
  Map2.mem Kernels.vmul.prog.layout (.fp .float) (Val.ofFloat .float) 16 x5 x5 5 sepAddr sepAddr

/-- `memSV` meets `Map2.Pre` at blocks 1, 2, 3 and count 5 (`Map2.pre_mem`). -/
theorem preSV : Map2.Pre Kernels.vmul.prog.layout (.fp .float) (Val.ofFloat .float) 16
    Kernels.vadd.argTail memSV 1 2 3 5 x5 x5 :=
  Map2.pre_mem (Layout.Codec.float _ .float) (fun _ => trivial) 16 x5 x5 (by decide) (by decide)
    (Nat.le_refl 5) _ _ (by decide +kernel) (by decide +kernel) (by decide +kernel) rfl

/-- **Thread 0's output float is finite**: for all blocks `Bk` that meet `Elem.Out` of
`Kernels.vadd.bytes` at `ω₀`, `x5`, `y5` and 5 at `memS` and the 6 threads, `vector_addition`'s
output cell 0 in `Bk` holds a float, and it is finite (`Elem.Out.map2_word` at cell 0, block 3 of
`memS` from `preS`; the delivered value is the IEEE sum of the inputs at 0, not NaN, and finite, by
evaluation). For this memory, oracle and these inputs only. -/
theorem vadd_fin {Bk : Nat → Option Sem.Block}
    (h : Elem.Out memS 3 (fun i => 4 * i) (Kernels.vadd.bytes ω₀ x5 y5 5) 6 Bk) :
    ∃ v, Elem.word Kernels.vadd.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
      v.isFinite = true :=
  ⟨_, Elem.Out.map2_word (l := Kernels.vadd.prog.layout) (ft := .float) (op := Model.add)
      (o := fun k => ω₀ k (Nat.pair 23 0) / 3) h ⟨_, preS.bufs.2.2.choose_spec.1⟩ (apart_mul 4)
      (k := 0) (by decide) (by decide) (by decide),
    by rw [deliver_of_isNaN_eq_false (by decide)]; decide⟩

unseal Array.anyM.loop in
/-- **`vector_addition`'s witness with the address check**: `L23` is valid, and some complete run
of `vector_addition` on `L23` at `memS` under `Kernel.SepChoice` and `ω₀` (`Kernel.Obs`, the
blocks) observes blocks `Bk` that meet `Elem.Out` of `Kernels.vadd.bytes` at `ω₀`, `x5`, `y5` and
5 at the 6 threads (`Kernels.vadd.correct`), are `Kernel.Apart` at the program's pointer widths
(`Kernel.apart_of_obs`), hold at thread 0's output cell a finite float (`vadd_fin`), and hold
there a float that, where finite, is `(x5 + y5)` at 0 with the rounded real sum (`vadd_real`).
For this launch, memory, choice and oracle only. -/
theorem vadd_sep : L23.Valid ∧
    ∃ Bk, Kernel.Obs Kernels.vadd.prog Kernels.vadd.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) memS (fun m => some m.blocks)
      Kernel.SepChoice ω₀ Bk ∧
      Elem.Out memS 3 (fun i => 4 * i) (Kernels.vadd.bytes ω₀ x5 y5 5) 6 Bk ∧
      Kernel.Apart (fun a => (Kernels.vadd.prog.layout.ptr a).1) Bk ∧
      (∃ v, Elem.word Kernels.vadd.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
        v.isFinite = true) ∧
      ∃ v, Elem.word Kernels.vadd.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
        (v.isFinite = true → v = (x5 + y5) (⟨0, by decide⟩, PUnit.unit) ∧
          v.toReal = Model.roundAt FloatTy.float.fmt
            ((x5 (⟨0, by decide⟩, PUnit.unit)).toReal +
              (y5 (⟨0, by decide⟩, PUnit.unit)).toReal)) :=
  ⟨valid23, ((Kernels.vadd.correct valid23 ⟨rfl, rfl⟩ ⟨rfl, rfl⟩ (by decide) preS).exists_obs
      (ch := Kernel.SepChoice) (ω := ω₀) rfl).imp fun _ h =>
    ⟨h.1, h.2, Kernel.apart_of_obs Kernels.vadd.covers preS.closed.bytesIn
      (map2_free _ _ _ _ _ _ _ _ _) (by decide +kernel) h.1, vadd_fin h.2,
      vadd_real valid23 ⟨rfl, rfl⟩ ⟨rfl, rfl⟩ (by decide) preS h.1 (k := 0) (by decide)
        (by decide) (by decide)⟩⟩

-- vadd_sep's statement of 8deffd1, from it
example : L23.Valid ∧
    ∃ Bk, Kernel.Obs Kernels.vadd.prog Kernels.vadd.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) memS (fun m => some m.blocks)
      Kernel.SepChoice ω₀ Bk ∧
      Elem.Out memS 3 (fun i => 4 * i) (Kernels.vadd.bytes ω₀ x5 y5 5) 6 Bk ∧
      Kernel.Apart (fun a => (Kernels.vadd.prog.layout.ptr a).1) Bk ∧
      ∃ v, Elem.word Kernels.vadd.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
        (v.isFinite = true → v = (x5 + y5) (⟨0, by decide⟩, PUnit.unit) ∧
          v.toReal = Model.roundAt FloatTy.float.fmt
            ((x5 (⟨0, by decide⟩, PUnit.unit)).toReal +
              (y5 (⟨0, by decide⟩, PUnit.unit)).toReal)) :=
  ⟨vadd_sep.1, vadd_sep.2.imp fun _ h => ⟨h.1, h.2.1, h.2.2.1, h.2.2.2.2⟩⟩

/-- **Thread 0's output float is finite**: for all blocks `Bk` that meet `Elem.Out` of
`Kernels.vmul.bytes` at `ω₀`, `x5`, `x5` and 5 at `memSV` and the 6 threads, vector_multiply's
output cell 0 in `Bk` holds a float, and it is finite (`Elem.Out.map2_word` at cell 0, block 3 of
`memSV` from `preSV`; the delivered value is the IEEE product of the inputs at 0, not NaN, and
finite, by evaluation). For this memory, oracle and these inputs only. -/
theorem vmul_fin {Bk : Nat → Option Sem.Block}
    (h : Elem.Out memSV 3 (fun i => 4 * i) (Kernels.vmul.bytes ω₀ x5 x5 5) 6 Bk) :
    ∃ v, Elem.word Kernels.vmul.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
      v.isFinite = true :=
  ⟨_, Elem.Out.map2_word (l := Kernels.vmul.prog.layout) (ft := .float) (op := Model.mul)
      (o := fun k => ω₀ k (Nat.pair 23 0) / 3) h ⟨_, preSV.bufs.2.2.choose_spec.1⟩ (apart_mul 4)
      (k := 0) (by decide) (by decide) (by decide),
    by rw [deliver_of_isNaN_eq_false (by decide)]; decide⟩

unseal Array.anyM.loop in
/-- **vector_multiply's witness with the address check**: `L23` is valid, and some complete run of
vector_multiply on `L23` at `memSV` under `Kernel.SepChoice` and `ω₀` observes blocks `Bk` that
meet `Elem.Out` of `Kernels.vmul.bytes` at `ω₀`, `x5`, `x5` and 5 (`Kernels.vmul.correct`), are
`Kernel.Apart` at the program's pointer widths (`Kernel.apart_of_obs`), hold at thread 0's output
cell a finite float (`vmul_fin`), and hold there a float that, where finite, is `(x5 * x5)` at 0
with the rounded real product (`vmul_real`). For this launch, memory, choice and oracle only. -/
theorem vmul_sep : L23.Valid ∧
    ∃ Bk, Kernel.Obs Kernels.vmul.prog Kernels.vmul.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) memSV (fun m => some m.blocks)
      Kernel.SepChoice ω₀ Bk ∧
      Elem.Out memSV 3 (fun i => 4 * i) (Kernels.vmul.bytes ω₀ x5 x5 5) 6 Bk ∧
      Kernel.Apart (fun a => (Kernels.vmul.prog.layout.ptr a).1) Bk ∧
      (∃ v, Elem.word Kernels.vmul.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
        v.isFinite = true) ∧
      ∃ v, Elem.word Kernels.vmul.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
        (v.isFinite = true → v = (x5 * x5) (⟨0, by decide⟩, PUnit.unit) ∧
          v.toReal = Model.roundAt FloatTy.float.fmt
            ((x5 (⟨0, by decide⟩, PUnit.unit)).toReal *
              (x5 (⟨0, by decide⟩, PUnit.unit)).toReal)) :=
  ⟨valid23, ((Kernels.vmul.correct valid23 ⟨rfl, rfl⟩ ⟨rfl, rfl⟩ (by decide) preSV).exists_obs
      (ch := Kernel.SepChoice) (ω := ω₀) rfl).imp fun _ h =>
    ⟨h.1, h.2, Kernel.apart_of_obs Kernels.vmul.covers preSV.closed.bytesIn
      (map2_free _ _ _ _ _ _ _ _ _) (by decide +kernel) h.1, vmul_fin h.2,
      vmul_real valid23 ⟨rfl, rfl⟩ ⟨rfl, rfl⟩ (by decide) preSV h.1 (k := 0) (by decide)
        (by decide) (by decide)⟩⟩

-- vmul_sep's statement of 8deffd1, from it
example : L23.Valid ∧
    ∃ Bk, Kernel.Obs Kernels.vmul.prog Kernels.vmul.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) memSV (fun m => some m.blocks)
      Kernel.SepChoice ω₀ Bk ∧
      Elem.Out memSV 3 (fun i => 4 * i) (Kernels.vmul.bytes ω₀ x5 x5 5) 6 Bk ∧
      Kernel.Apart (fun a => (Kernels.vmul.prog.layout.ptr a).1) Bk ∧
      ∃ v, Elem.word Kernels.vmul.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
        (v.isFinite = true → v = (x5 * x5) (⟨0, by decide⟩, PUnit.unit) ∧
          v.toReal = Model.roundAt FloatTy.float.fmt
            ((x5 (⟨0, by decide⟩, PUnit.unit)).toReal *
              (x5 (⟨0, by decide⟩, PUnit.unit)).toReal)) :=
  ⟨vmul_sep.1, vmul_sep.2.imp fun _ h => ⟨h.1, h.2.1, h.2.2.1, h.2.2.2.2⟩⟩

/-- **Thread 0's output float is finite**: for all blocks `Bk` that meet `Elem.Out` of
`Kernels.vsub.bytes` at `ω₀`, `x5`, `y5` and 5 at `memS` and the 6 threads, vector_subtraction's
output cell 0 in `Bk` holds a float, and it is finite (`Elem.Out.map2_word` at cell 0, block 3 of
`memS` from `preS`; the delivered value is the IEEE difference of the inputs at 0, not NaN, and
finite, by evaluation). For this memory, oracle and these inputs only. -/
theorem vsub_fin {Bk : Nat → Option Sem.Block}
    (h : Elem.Out memS 3 (fun i => 4 * i) (Kernels.vsub.bytes ω₀ x5 y5 5) 6 Bk) :
    ∃ v, Elem.word Kernels.vsub.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
      v.isFinite = true :=
  ⟨_, Elem.Out.map2_word (l := Kernels.vsub.prog.layout) (ft := .float) (op := Model.sub)
      (o := fun k => ω₀ k (Nat.pair 23 0) / 3) h ⟨_, preS.bufs.2.2.choose_spec.1⟩ (apart_mul 4)
      (k := 0) (by decide) (by decide) (by decide),
    by rw [deliver_of_isNaN_eq_false (by decide)]; decide⟩

unseal Array.anyM.loop in
/-- **vector_subtraction's witness with the address check**: `L23` is valid, and some complete run
of vector_subtraction on `L23` at `memS` under `Kernel.SepChoice` and `ω₀` observes blocks `Bk`
that meet `Elem.Out` of `Kernels.vsub.bytes` at `ω₀`, `x5`, `y5` and 5 (`Kernels.vsub.correct`;
the memory premise `preS`, stated for `vector_addition`'s layout, which is vector_subtraction's),
are `Kernel.Apart` at the program's pointer widths (`Kernel.apart_of_obs`), hold at thread 0's
output cell a finite float (`vsub_fin`), and hold there a float that, where finite, is `(x5 - y5)`
at 0 with the rounded real difference (`vsub_real`). For this launch, memory, choice and oracle
only. -/
theorem vsub_sep : L23.Valid ∧
    ∃ Bk, Kernel.Obs Kernels.vsub.prog Kernels.vsub.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) memS (fun m => some m.blocks)
      Kernel.SepChoice ω₀ Bk ∧
      Elem.Out memS 3 (fun i => 4 * i) (Kernels.vsub.bytes ω₀ x5 y5 5) 6 Bk ∧
      Kernel.Apart (fun a => (Kernels.vsub.prog.layout.ptr a).1) Bk ∧
      (∃ v, Elem.word Kernels.vsub.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
        v.isFinite = true) ∧
      ∃ v, Elem.word Kernels.vsub.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
        (v.isFinite = true → v = (x5 - y5) (⟨0, by decide⟩, PUnit.unit) ∧
          v.toReal = Model.roundAt FloatTy.float.fmt
            ((x5 (⟨0, by decide⟩, PUnit.unit)).toReal -
              (y5 (⟨0, by decide⟩, PUnit.unit)).toReal)) :=
  ⟨valid23, ((Kernels.vsub.correct valid23 ⟨rfl, rfl⟩ ⟨rfl, rfl⟩ (by decide) preS).exists_obs
      (ch := Kernel.SepChoice) (ω := ω₀) rfl).imp fun _ h =>
    ⟨h.1, h.2, Kernel.apart_of_obs Kernels.vsub.covers preS.closed.bytesIn
      (map2_free _ _ _ _ _ _ _ _ _) (by decide +kernel) h.1, vsub_fin h.2,
      vsub_real valid23 ⟨rfl, rfl⟩ ⟨rfl, rfl⟩ (by decide) preS h.1 (k := 0) (by decide)
        (by decide) (by decide)⟩⟩

-- vsub_sep's statement of 8deffd1, from it
example : L23.Valid ∧
    ∃ Bk, Kernel.Obs Kernels.vsub.prog Kernels.vsub.fn_0 L23
      (Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 5)) memS (fun m => some m.blocks)
      Kernel.SepChoice ω₀ Bk ∧
      Elem.Out memS 3 (fun i => 4 * i) (Kernels.vsub.bytes ω₀ x5 y5 5) 6 Bk ∧
      Kernel.Apart (fun a => (Kernels.vsub.prog.layout.ptr a).1) Bk ∧
      ∃ v, Elem.word Kernels.vsub.prog.layout .float 3 (fun i => 4 * i) Bk 0 = some v ∧
        (v.isFinite = true → v = (x5 - y5) (⟨0, by decide⟩, PUnit.unit) ∧
          v.toReal = Model.roundAt FloatTy.float.fmt
            ((x5 (⟨0, by decide⟩, PUnit.unit)).toReal -
              (y5 (⟨0, by decide⟩, PUnit.unit)).toReal)) :=
  ⟨vsub_sep.1, vsub_sep.2.imp fun _ h => ⟨h.1, h.2.1, h.2.2.1, h.2.2.2.2⟩⟩

end MojoProofTest.ElemSep
