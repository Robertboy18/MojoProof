import MojoProof.Kernels.Vadd
import MojoProof.Kernels.FootCmd

/-!
# vector_addition safe at every launch of its footprint's launch test

`Kernel.safe_of_foot_ro` (MojoProof/Kernels/FootGuard.lean, for every footprint with no `alloca`
and no path whose last block exits by a `phi`), through `mojo_foot`, at
vector_addition (`Kernels.vadd`, MojoProof/Kernels/Vadd.lean). Blocks are named here by the
importer's labels 4, 21, 22 and 31, which are the text's `%4`, `%21`, `%30` and `%31` (Vadd.lean's
names), so the two paths are `[4, 21, 31]` and `[4, 22, 31]`:

* `vaddF`: its footprint, computed by `Kernel.footOf` from its two paths `Kernels.vadd.paths`
  (`vaddF_of`); `vaddF_eq`: its value, by evaluation; `vaddF_xor`: no buffer has a partner.
  `vaddS4`, `vaddD4` and `vaddB21`: the entry block's summary and conditions and block 21 of the
  first path; `vadd_path1`: that path is one of the paths; `vadd_path2_phi`: no `phi` exit
  before the path's last block (`Kernel.footOf_phi`); `vadd_copy_round`: the copies of the
  pointer arguments decode back at every pointer (`Kernel.copyLoad_round`). The tests read these
  (MojoProofTest/Foot.lean, VaddBlocks.lean).
* `vadd_foot_step`: `Kernel.Foot.Step` at `vaddF`, at every start of a launch of `vaddF.launch`
  and every arguments and memory of `vaddF.Pre`: `Kernel.Foot.step_of_foot`
  (MojoProof/Kernels/FootStep.lean) at the guards `Kernel.Foot.guard_of_foot` gives.
* `vadd_safe_tree`: `Kernel.Safe` for the observation of the blocks at every launch of
  `vaddF.launch`, every arguments and memory of `vaddF.Pre` and every admission, by `mojo_foot`
  (MojoProof/Kernels/FootCmd.lean), which reuses `vaddF`, `vaddF_of` and `Kernels.vadd.covers`;
  its statement before the command is an `example` after it.

One program, every launch; the safety proof needs no kernel-specific block lemma (the module
still exports `vadd_path2_phi` and `vadd_path1`, which the tests read, but `vadd_safe_tree` uses
neither): what `vadd_safe_tree` proves of vector_addition is that `Kernel.footOf` accepts its
paths and the premises the theorems for every footprint check by evaluation. No module of the
witness check imports this one. Its tests are in MojoProofTest/Foot.lean, FootObl.lean,
FootRun.lean, FootVals.lean and VaddBlocks.lean.
-/

namespace MojoProof.Kernels

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym

/-- **vector_addition's footprint**, computed by `Kernel.footOf` from its paths
`Kernels.vadd.paths` (`vaddF_of`; the empty footprint if it gave none). -/
def vaddF : Kernel.Foot :=
  (Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 Kernels.vadd.paths).getD
    { bufs := [], scalars := [], launch := fun _ => false, maps := [] }

/-- **`Kernel.footOf` accepts vector_addition's paths**, and `vaddF` is what it gives. -/
theorem vaddF_of : Kernel.footOf Kernels.vadd.prog Kernels.vadd.fn_0 Kernels.vadd.paths =
    some vaddF := rfl

/-- **vector_addition's cell is the thread's number**: its kernel has no literal stride
(`Kernel.fnStride`, by evaluation), so at every launch `L` the cell `Kernel.cellOf` of each
thread, its index into each buffer, is its number (`Kernel.cellOf_none`). -/
theorem vadd_cell (L : Launch) : Kernel.cellOf Kernels.vadd.fn_0 L = id :=
  Kernel.cellOf_none L (by decide +kernel)

/-- **vector_addition's one element a thread is the thread's number**: at every launch `L`, the
indices whose one element of thread `t` is its cell (`Kernel.pairIx` at a buffer with no
partner, `Kernel.pairIx_none`) are those whose one element is `t` (`vadd_cell`). -/
theorem vadd_cells (L : Launch) :
    (fun (_ : Kernel.FootBuf) (t j : Nat) => j = Kernel.cellOf Kernels.vadd.fn_0 L t) =
      fun _ t j => j = t := by
  rw [vadd_cell L]
  rfl

/-- **The computed footprint's value**: `a` (parameter 0) and `b` (parameter 1) read and `out`
(parameter 2) written, each of extent the count (parameter 3) times 4 bytes, at alignment 4; the
count a 32-bit word below `2 ^ 31`; every access through a generic pointer (address space 0); the
inputs loaded with `!invariant.load` and the output not; the one-dimensional launch shape and
`Launch.valid` (the kernel has no launch limit, so its launch check passes on every block). By
evaluation. -/
theorem vaddF_eq : vaddF.bufs = [⟨0, .mul (.word 3) (.const 4), 4, true, false, 0, true, none⟩,
      ⟨1, .mul (.word 3) (.const 4), 4, true, false, 0, true, none⟩,
      ⟨2, .mul (.word 3) (.const 4), 4, false, true, 0, false, none⟩] ∧
    vaddF.scalars = [⟨3, 32, 2 ^ 31⟩] ∧ vaddF.launch = fun L => Kernel.oneD L && L.valid := by
  refine ⟨by decide +kernel, by decide +kernel, funext fun L => ?_⟩
  have hk : Kernels.vadd.fn_0.checkLaunch Kernels.vadd.prog.module L.block 4 = .ok () := rfl
  show (Kernel.oneD L && L.valid &&
      (Kernels.vadd.fn_0.checkLaunch Kernels.vadd.prog.module L.block 4).toBool) =
    (Kernel.oneD L && L.valid)
  rw [hk]
  exact Bool.and_true _

/-- **No buffer of `vaddF` has a partner** (`Kernel.FootBuf`'s field `xor`), from `vaddF_eq`: each
thread's one element of each buffer is its cell. -/
theorem vaddF_xor : ∀ e ∈ vaddF.bufs, e.xor = none := by
  rw [vaddF_eq.1]
  simp

/-- vector_addition's summary of its entry block (block 4), the first block of each of its
paths. -/
def vaddS4 : Summary := Kernels.vadd.paths.head!.head!.2.2

/-- The conditions of vector_addition's entry block (block 4) on its first path
(`Kernels.vadd.paths`), the path through block 21, its access block. -/
def vaddD4 : List Cond := Kernels.vadd.paths.head!.head!.2.1

/-- Block 21 of vector_addition's first path, its label, conditions and summary: the block of
its loads and its store, whose index reads register 19 (`trunc` of it, node 0). -/
def vaddB21 : Nat × List Cond × Summary := Kernels.vadd.paths.head![1]!

/-- **No `phi` exit on vector_addition's first two blocks of its first path**, the blocks before
its last: `Kernel.footOf_phi` at `vaddF_of`, the footprint `Kernel.footOf` gives for the paths. -/
theorem vadd_path2_phi :
    ∀ b ∈ [(4, vaddD4, vaddS4), vaddB21], ∀ x d e, b.2.2.exit ≠ .phi x d e :=
  Kernel.footOf_phi vaddF_of (List.head!_mem_self (by decide +kernel))

/-- **vector_addition's first path**, `(4, vaddD4, vaddS4) :: vaddB21 :: [its third block]`, is one
of its paths `Kernels.vadd.paths`, by evaluation: the premise `hp` of the theorems for every
footprint at this path. -/
theorem vadd_path1 :
    (4, vaddD4, vaddS4) :: vaddB21 :: [Kernels.vadd.paths.head![2]!] ∈ Kernels.vadd.paths := by
  have hp1 : Kernels.vadd.paths.head! =
      (4, vaddD4, vaddS4) :: vaddB21 :: [Kernels.vadd.paths.head![2]!] := by decide +kernel
  rw [← hp1]
  exact List.head!_mem_self (by decide +kernel)

/-- **vector_addition's copies decode back at every pointer** (`Kernel.copyLoad_round` with
`Layout.Codec.ptrArg`): for each `i` of 0, 1 and 2, statement `2 i` of its entry block is a load
at `Kernels.vadd.argTy` through register `2 - i`, the copy of parameter `2 - i`, that
`Kernel.copyLoad` accepts, and at every pointer `p` the struct `{ p, argTail }` (the form of its
struct arguments, `Kernels.vadd.args`) encodes at that type to `stored argTy` bytes that decode
back to it. -/
theorem vadd_copy_round : ∀ i ∈ [0, 1, 2], ∃ q, Kernels.vadd.fn_0.params[2 - i]? = some q ∧
    Kernels.vadd.fn_0.stmtAt 4 (2 * i) = some ⟨some (5 + 2 * i),
      .load false Kernels.vadd.argTy (.mk (.ptr 0) (.loc (2 - i))) (some 8), []⟩ ∧
    Kernel.copyLoad Kernels.vadd.prog.layout q Kernels.vadd.argTy 0 (some 8) [] = true ∧
    ∀ p : Ptr, q.byval? = some Kernels.vadd.argTy ∧ ∃ bs,
      Kernels.vadd.prog.layout.encode Kernels.vadd.argTy (.agg [.ptr p, Kernels.vadd.argTail]) =
        some bs ∧ bs.length = Kernels.vadd.prog.layout.stored Kernels.vadd.argTy ∧
      Kernels.vadd.prog.layout.decode Kernels.vadd.argTy bs =
        some (.agg [.ptr p, Kernels.vadd.argTail]) := by
  intro i hi
  have hc : Kernels.vadd.prog.layout.Codec Kernels.vadd.argTy
      (fun p : Ptr => Val.agg [.ptr p, Kernels.vadd.argTail]) :=
    Layout.Codec.ptrArg _ 0 (by decide +kernel) (by decide +kernel) rfl rfl rfl
  simp only [List.mem_cons, List.mem_nil_iff, or_false] at hi
  rcases hi with rfl | rfl | rfl <;>
    refine ⟨_, rfl, rfl, ?_, Kernel.copyLoad_round (sp := 0) (al := some 8) (md := []) ?_ hc⟩ <;>
      decide +kernel

/-- **vector_addition's step** (`Kernel.Foot.Step`): at every launch of `vaddF`'s launch test,
arguments and memory of `vaddF.Pre` and start `(g, c)`, vector_addition's paths step at `vaddF`
with the thread's number as each buffer's index and width 4: `Kernel.Foot.step_of_foot` at
`vaddF_of`, the entry check (`Kernels.vadd.covers`) and no `alloca`s (by evaluation), at the
guards of its two paths, `Kernel.Foot.guard_of_foot` (no path whose last block exits by a
`phi`, by evaluation; width 4 is `Kernel.FootBuf.width` on
`vaddF`'s three buffers, by evaluation), whose index, the thread's cell, is the thread's number
(`vadd_cell`). One program, every launch. -/
theorem vadd_foot_step {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m)
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L args m ch ω = .ok (g, c)) :
    Kernel.Foot.Step vaddF Kernels.vadd.fn_0 args (fun _ t j => j = t) (fun _ => 4) false
      Kernels.vadd.paths g c := by
  have : Kernel.Foot.Step vaddF Kernels.vadd.fn_0 args
      (fun _ t j => j = Kernel.cellOf Kernels.vadd.fn_0 L t) (fun _ => 4) false
      Kernels.vadd.paths g c :=
    (Kernel.Foot.step_of_foot (wd := fun _ => 4) vaddF_of Kernels.vadd.covers
      (by decide +kernel) hL hP h
      (fun _ hk _ _ hM hf => Kernel.Foot.guard_of_foot vaddF_of (by decide +kernel)
        (by decide +kernel) hL hP rfl _ _ _ _ h _ hk _ _ hM hf 0)
      (by decide +kernel)).unpair fun e he _ => by simp [vaddF_xor e he]
  rwa [vadd_cell L] at this

/-- **vector_addition is safe at every launch of `vaddF`'s launch test** (`Kernel.Safe`), for every
launch `L` of `vaddF.launch`, arguments and memory of `vaddF.Pre` and admission `adm`, for the
observation of the blocks: at every admitted address choice and oracle the launch starts, and its
grid does not fault, race, break an `!invariant.load` promise or deadlock, terminates, and observes
one value of the blocks for every schedule. `mojo_foot` (MojoProof/Kernels/FootCmd.lean):
`Kernel.safe_of_foot_ok` (MojoProof/Kernels/FootDec.lean, `Kernel.safe_of_foot_ro` with its
premises on the program decided by `Kernel.progOk`) at `vaddF_of` (the command's footprint
equation `vadd_safe_tree.foot_eq` is its alias, and `vadd_safe_tree.foot` of `vaddF`), the entry
check (`Kernels.vadd.covers`), and `Kernel.progOk` by evaluation: the tree check, no `alloca`s, no
last block exiting by a `phi`, the kernel's check and its module's globals (none); `hfn` by `mojo_entry`,
and no premise `hsh`: each block of the shared memory is placeable at every launch (`sharedFits`
by `rfl`: with no globals the one block, the dynamic one, has size 0, `dynSize`). Its witness
`vadd_safe_tree.wit`: the launch test and `vaddF.Pre` at one thread, so the family is not
vacuous. Its premises are the footprint's only, not
`Map2.Pre`'s (the test `MojoProofTest.SafeVadd.vadd_safe`); it says nothing of the output's
bytes. One program (this IR), every launch of `vaddF.launch`, every memory the other threads may
leave (`Kernel.Foot.Keeps`), with no premise proved for this kernel by hand. -/
mojo_foot vadd_safe_tree := Kernels.vadd.prog Kernels.vadd.fn_0

/-- `vadd_safe_tree`'s statement before `mojo_foot`, by `vadd_safe_tree`. -/
example {L : Launch} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m) :
    Kernel.Safe Kernels.vadd.prog Kernels.vadd.fn_0 L args m adm (fun m => some m.blocks) :=
  vadd_safe_tree hL hP

end MojoProof.Kernels
