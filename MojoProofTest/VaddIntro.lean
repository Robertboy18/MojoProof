import MojoProof.Kernels.VaddIntro

/-!
# A caller of gpu-intro's vector_addition's footprint

`vaddIntroF.Pre` (MojoProof/Kernels/VaddIntro.lean) at concrete arguments and memory, so that
`Kernels.vaddIntro_safe`'s premise has an instance:

* `mem1000`: three blocks of 1000 zero floats (4000 data bytes 0 each), blocks 1 and 2 read-only
  (the inputs) and block 3 writable (the output), at alignment 4 (`Mem.three`).
* `pre1000`: `vaddIntroF.Pre` at the arguments of blocks 1, 2, 3 (`Kernels.vaddIntro.args`) and
  `mem1000`, by `Kernel.Foot.pre?_sound` and the test `pre?` evaluated; `intro_pre4` and
  `intro_pre3`: with it a valid launch of `vaddIntroF.launch`, 4 blocks of 256 threads (more
  threads than elements) and 3 blocks of 7 (fewer), and `Kernels.vaddIntro_safe` at each.
* `pre2000`: a bound above the buffers. `Kernel.footOf` at the edit of the literal 1000 to 2000
  gives the buffers of extent 2000 times 4 bytes (MojoProofTest/FootGuard.lean, `litCheck`), and
  `vaddIntroF` at those extents (`F2000`) has no caller with `mem1000`'s 4000-byte blocks: a
  footprint whose extents were 1000 times 4 there (`vaddIntroF`'s, which `mem1000` meets) would
  admit thread 1999, which the guard passes, reading 4 bytes at offset 7996 of a 4000-byte block.
-/

namespace MojoProofTest.VaddIntro

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels

/-- The bytes of 1000 zero floats: 4000 data bytes 0. Irreducible, so that elaboration compares
it by name and does not unfold its 4000 bytes. -/
@[irreducible] def zeros : List MemByte := List.replicate 4000 (.byte 0)

/-- The caller's memory: `Mem.three` at alignment 4 of three blocks of 4000 bytes holding
`zeros`, blocks 1 and 2 read-only and block 3 writable, block `i + 1` at address `4096 (i + 1)`
in space 1 and in the generic space. -/
def mem1000 : Mem :=
  Mem.three Kernels.vaddIntro.prog.layout 4 (fun _ => 4000) ![true, true, false] (fun _ => zeros)
    (fun i => 1024 * (i.val + 1)) (fun i => 1024 * (i.val + 1))

/-- The arguments: the inputs at blocks 1 and 2 and the output at block 3. -/
def introArgs : List Val := Kernels.vaddIntro.args 1 2 3

/-- **A caller of `vaddIntroF`**: `introArgs` and `mem1000` meet every field of
`vaddIntroF.Pre`: `Kernel.Foot.pre?_sound` at `vaddIntroF.pre?`, evaluated by the kernel, and
`mem1000`'s `Mem.FreeAbove` (three allocations from the empty memory, `Mem.alloc_freeAbove`). -/
theorem pre1000 :
    vaddIntroF.Pre Kernels.vaddIntro.fn_0 Kernels.vaddIntro.prog.layout introArgs mem1000 :=
  Kernel.Foot.pre?_sound
    (Mem.alloc_freeAbove (Mem.alloc_freeAbove
      (Mem.alloc_freeAbove Mem.empty_freeAbove _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _)
      _ _ _ _ _ _ _ _ _)
    (by decide +kernel)

/-- **A launch of more threads than elements**: 4 blocks of 256 threads, valid and of
`vaddIntroF`'s launch shape, with `pre1000`; so `Kernels.vaddIntro_safe` holds there, at every
admission. -/
theorem intro_pre4 : (launch2 4 1 256 1).Valid ∧ vaddIntroF.launch (launch2 4 1 256 1) = true ∧
    vaddIntroF.Pre Kernels.vaddIntro.fn_0 Kernels.vaddIntro.prog.layout introArgs mem1000 :=
  ⟨launch2_valid (by decide), by rw [vaddIntroF_eq.2.2]; rfl, pre1000⟩

/-- **A launch of fewer threads than elements**: 3 blocks of 7 threads, valid and of
`vaddIntroF`'s launch shape, with `pre1000`. -/
theorem intro_pre3 : (launch2 3 1 7 1).Valid ∧ vaddIntroF.launch (launch2 3 1 7 1) = true ∧
    vaddIntroF.Pre Kernels.vaddIntro.fn_0 Kernels.vaddIntro.prog.layout introArgs mem1000 :=
  ⟨launch2_valid (by decide), by rw [vaddIntroF_eq.2.2]; rfl, pre1000⟩

-- `Kernels.vaddIntro_safe` at both launches, at every admission.
example (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) :
    Kernel.Safe Kernels.vaddIntro.prog Kernels.vaddIntro.fn_0 (launch2 4 1 256 1) introArgs
      mem1000 adm (fun m => some m.blocks) ∧
    Kernel.Safe Kernels.vaddIntro.prog Kernels.vaddIntro.fn_0 (launch2 3 1 7 1) introArgs
      mem1000 adm (fun m => some m.blocks) :=
  ⟨vaddIntro_safe intro_pre4.2.1 intro_pre4.2.2, vaddIntro_safe intro_pre3.2.1 intro_pre3.2.2⟩

/-- `vaddIntroF` with every buffer's extent 2000 times 4 bytes: the extents `Kernel.footOf`
gives at the edit of the literal 1000 to 2000 (MojoProofTest/FootGuard.lean, `litCheck`). -/
def F2000 : Kernel.Foot :=
  { vaddIntroF with
    bufs := vaddIntroF.bufs.map fun e => { e with extent := .mul (.const 2000) (.const 4) } }

/-- **A bound above the buffers has no caller there**: `F2000.Pre` fails at `introArgs` and
`mem1000`, whose first input's block has 4000 bytes, not the 8000 of its extent (the field
`bufs`, `Mem.Buffer`). With the guard `i < 2000`, thread 1999 would read bytes 7996 to 7999. -/
theorem pre2000 :
    ¬ F2000.Pre Kernels.vaddIntro.fn_0 Kernels.vaddIntro.prog.layout introArgs mem1000 := by
  intro h
  obtain ⟨c, hc, ⟨blk, hb, -, -, -, -, hs, -⟩, -⟩ :=
    h.bufs ⟨0, .mul (.const 2000) (.const 4), 4, true, false, 0, true, none⟩ (by decide +kernel)
  have h1 : Kernel.argBlock Kernels.vaddIntro.fn_0 introArgs 0 = some 1 := rfl
  rw [h1] at hc
  cases hc
  have h4 : (mem1000.blocks 1).map Block.size = some 4000 := by decide +kernel
  rw [hb, Option.map_some, Option.some.injEq] at h4
  rw [h4] at hs
  exact absurd hs (by decide)

end MojoProofTest.VaddIntro
