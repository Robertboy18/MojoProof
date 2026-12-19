import MojoProof.Kernels.FootSound
import MojoProof.Kernels.VaddFoot
import MojoProofTest.FootVals

/-!
# Instances of MojoProof/Kernels/FootSound.lean

* `Kernel.sound_of_tree` at `R := fun _ => True` is `Kernel.safe_of_tree`'s conclusion through
  `Kernel.Safe.of_sound`: an example at vector_addition's `vadd_H` (MojoProofTest/FootVals.lean),
  at every launch of `vaddF`'s launch test and every arguments and memory of `vaddF.Pre`.
* `vadd_stepV`: `Kernel.Foot.StepV` at vector_addition (`Kernels.vadd`, its footprint `vaddF`),
  for the output block `o`, cells `4 i` and the bytes `vadd.bytes` of `mojo_kernel`'s `map2`
  clause, at every valid launch whose grid and block have side 1 in `y` and `z`, every caller's
  memory of `Map2.Pre`, every start and every indices and widths: `Kernels.vadd.ret` (by
  `mojo_ret`) gives a path that is a `Ret` to `Elem` after `k + 1` threads; the path the thread
  walks is that one (the two paths leave the entry block to different labels,
  `WalkWith.next_eq`), and its run is that `Ret`'s. The frame's facts come from the start
  (`Grid.start_buffer`, `Grid.start_scalar`), the buffers' from `Map2.Pre` and `Elem`.
* an example of `Kernel.sound_of_foot_ok` at `vaddF_of`, `Kernels.vadd.covers`, `Kernel.progOk`
  (by evaluation) and `vadd_stepV`: vector_addition is `Kernel.Sound` for `Elem.Out` at every
  such launch of `vaddF`'s launch test and every memory of both `vaddF.Pre` and `Map2.Pre`, on
  the footprint's route (the safety from the footprint, the values from `StepV`). Its statement
  is an instance of `Kernels.vadd.correct`'s (`mojo_kernel`'s route), so it is an example, not a
  theorem. One program, every launch and memory that meet the premises.
* `MojoProof.Sem.Layout.encode_decode_data` at a float of four data bytes; four bytes with a
  poison byte, which its premise `hd` excludes, do not come back.
-/

namespace MojoProofTest.FootSound

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels TorchLean
  FloatLib.Floats.Formats.BinaryInterchange MojoProofTest.FootVals

-- `Kernel.sound_of_tree` at `R := fun _ => True` gives `Kernel.safe_of_tree`'s conclusion
-- (`Kernel.Safe.of_sound`): vector_addition at every launch of `vaddF`'s launch test, from
-- `vadd_H`.
example {L : Launch} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} (hL : vaddF.launch L = true)
    (hP : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout args m) :
    Kernel.Safe Kernels.vadd.prog Kernels.vadd.fn_0 L args m adm (fun m => some m.blocks) :=
  Kernel.Safe.of_sound (R := fun _ => True) <|
    Kernel.sound_of_tree Kernels.vadd.covers (by decide +kernel) hP.closed.bytesIn
      (fun ch ω _ => Kernel.Foot.Pre.start vaddF_of hL hP rfl
        (fun g hg => by
          rw [show Kernels.vadd.prog.module.globals.toList = [] from rfl] at hg; cases hg)
        ch ω)
      fun _ _ _ _ _ h => by
        obtain ⟨P, h0, hk, hb⟩ := vadd_H hL hP h
        exact ⟨P, h0, hk, fun m' hP' => ⟨(hb m' hP').1, (hb m' hP').2, trivial⟩⟩

/-- **vector_addition's value step** (`Kernel.Foot.StepV`) at its footprint `vaddF`, for every
valid launch `L` whose grid and block have side 1 in `y` and `z`, alignment `al` that 4 divides,
block numbers `a`, `b`, `o`, count `n`, tensors `x`, `y`, caller's memory `m` of `Map2.Pre`,
oracle `ω`, start `(g, c)` of `vadd.args a b o n` at `ω`, indices and widths: on each memory of
`Elem` after `k` threads with the bytes `vadd.bytes ω x y n` at cells `4 i`, each run of the last
block's effects of a path thread `k` walks to `ret` ends in a memory of `Elem` after `k + 1`
threads. `Kernels.vadd.ret` (by `mojo_ret`) at the frame's facts from the start
(`Grid.start_buffer`, `Grid.start_scalar`, `Elem.load`) and the buffers of `Map2.Pre` moved by
`Elem`; the walked path is `vadd.ret`'s, since vector_addition's two paths leave the entry block
to different labels (`WalkWith.next_eq`, the labels by evaluation). One program, every launch,
memory and start that meet the premises. -/
theorem vadd_stepV {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {a b o n N : Nat}
    {x y : Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m a b o n x y)
    {ω : Nat → Nat → Nat} {ch : Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args a b o (BitVec.ofNat 32 n)) m ch ω = .ok (g, c))
    (ix : Kernel.FootBuf → Nat → Nat → Prop) (wd : Kernel.FootBuf → Nat) :
    Kernel.Foot.StepV vaddF Kernels.vadd.fn_0 (Kernels.vadd.args a b o (BitVec.ofNat 32 n)) ix wd
      false Kernels.vadd.paths g c o 4 (fun i => 4 * i) (vadd.bytes ω x y n) := by
  intro k hk M f _ _ hE hf l ds S q hp hw _ me hrun _
  have hfn : Kernels.vadd.prog.entry Kernels.vadd.fn_0.name = some Kernels.vadd.fn_0 := by
    mojo_entry
  have hk' : k < volume L.grid * volume L.block := by
    have := (Grid.start_args h hfn).1; omega
  obtain ⟨f', ht, hff, -⟩ := Grid.start_thread h hk hfn
  have e : [f'] = [f] := (congrArg Thread.frames ht).symm.trans hf
  obtain rfl := (List.cons.inj e).1
  obtain ⟨-, hne, ⟨hA, hB, hO⟩, hx, hy, hle, hlt, hFa, hFb, hFo⟩ := hP
  have hqo : ∀ {q : Nat} {B : Sem.Block}, g.mem.blocks q = some B → B.owner = .thread k →
      q ≠ o := by
    rintro q B hq ho rfl
    obtain ⟨xo, hxo, -, -, hown, -⟩ := hO
    rw [Grid.start_blocks h hxo, Option.some.injEq] at hq
    subst hq
    rw [hown] at ho
    cases ho
  have hcod : Kernels.vadd.prog.layout.Codec Kernels.vadd.argTy
      fun p => .agg [.ptr p, Kernels.vadd.argTail] :=
    Layout.Codec.ptrArg _ _ (by decide +kernel) (by decide +kernel) rfl rfl rfl
  obtain ⟨q0, B0, hr0, hb0, ho0, hv0⟩ := Grid.start_buffer h hk hf (i := 0) rfl rfl rfl rfl hcod
    (x := ⟨a, 0⟩) rfl (al := 8) (by decide +kernel)
    (by decide +kernel) hfn
  obtain ⟨q1, B1, hr1, hb1, ho1, hv1⟩ := Grid.start_buffer h hk hf (i := 1) rfl rfl rfl rfl hcod
    (x := ⟨b, 0⟩) rfl (al := 8) (by decide +kernel)
    (by decide +kernel) hfn
  obtain ⟨q2, B2, hr2, hb2, ho2, hv2⟩ := Grid.start_buffer h hk hf (i := 2) rfl rfl rfl rfl hcod
    (x := ⟨o, 0⟩) rfl (al := 8) (by decide +kernel)
    (by decide +kernel) hfn
  have hr3 :=
    Grid.start_scalar h hk hf (i := 3) (w := .bits 32 (BitVec.ofNat 32 n)) rfl rfl rfl rfl rfl
      (fun _ _ => rfl) hfn
  have hq0 := hqo hb0 ho0
  have hq1 := hqo hb1 ho1
  have hq2 := hqo hb2 ho2
  have hqa := Elem.start_block h hE hne.2.1
  have hqb := Elem.start_block h hE hne.2.2
  have hgo : ∀ x, m.blocks o = some x → g.mem.blocks o = some x :=
    fun _ hx => Grid.start_blocks h hx
  obtain ⟨ps, hps, hR⟩ := Kernels.vadd.ret hL hg hb hal hne hle hlt hk' (Grid.start_ctx h k).1
    (Grid.start_ctx h k).2.2.1 (Grid.start_ctx h k).2.1 (Grid.start_ctx h k).2.2.2 hff hr0 hr1
    hr2 hr3 ((hE.load (p := ⟨q0, 0⟩) hq0 _ _ _ _ _).trans hv0)
    ((hE.load (p := ⟨q1, 0⟩) hq1 _ _ _ _ _).trans hv1)
    ((hE.load (p := ⟨q2, 0⟩) hq2 _ _ _ _ _).trans hv2) (hA.of_block hqa) (hB.of_block hqb)
    (hE.buffer (hO.of_block hgo)) (hx.of_block hqa) (hy.of_block hqb) (hFa.of_block hqa)
    (hFb.of_block hqb) (hE.fits (hFo.of_block hgo)) ⟨hq0, hq1, hq2⟩ hE
  have hpl : Kernels.vadd.paths = [Kernels.vadd.paths[0]!, Kernels.vadd.paths[1]!] := by
    decide +kernel
  have hs0 : Kernels.vadd.paths[0]! = (4, vaddD4, vaddS4) :: (Kernels.vadd.paths[0]!)[1]! ::
      (Kernels.vadd.paths[0]!).drop 2 := by decide +kernel
  have hs1 : Kernels.vadd.paths[1]! = (4, (Kernels.vadd.paths[1]!)[0]!.2.1, vaddS4) ::
      (Kernels.vadd.paths[1]!)[1]! :: (Kernels.vadd.paths[1]!).drop 2 := by decide +kernel
  have hlab : (Kernels.vadd.paths[0]!)[1]!.1 ≠ (Kernels.vadd.paths[1]!)[1]!.1 := by decide +kernel
  have heq : ps = (l, ds, S) :: q := by
    rw [hpl, List.mem_cons, List.mem_singleton] at hp hps
    rcases hps with hps | hps <;> rcases hp with hp | hp
    · exact hps.trans hp.symm
    · rw [hps, hs0] at hR
      rw [hp, hs1] at hw
      exact absurd (WalkWith.next_eq hR.1 hw) hlab
    · rw [hps, hs1] at hR
      rw [hp, hs0] at hw
      exact absurd (WalkWith.next_eq hw hR.1) hlab
    · exact hps.trans hp.symm
  subst heq
  obtain ⟨-, -, me', hrun', hQ⟩ := hR
  obtain rfl : me = me' := Except.ok.inj (hrun.symm.trans hrun')
  exact hQ

-- vector_addition is sound on its footprint's route (an instance of `Kernels.vadd.correct`'s
-- statement, by another proof): for every valid launch `L` of `vaddF`'s launch test whose grid
-- and block have side 1 in `y` and `z`, alignment `al` that 4 divides, block numbers `a`, `b`, `o`, count `n`, tensors `x`, `y`, oracle `ω` and caller's
-- memory `m` of both `vaddF.Pre` and `Map2.Pre`, vector_addition is `Kernel.Sound` on
-- `vadd.args a b o n` at every address choice and `ω` for the observation of the blocks and
-- `Elem.Out`: block `o` is `m`'s with the bytes `vadd.bytes ω x y n i` at cell `4 i` for every
-- thread `i`, every other block unchanged. `Kernel.sound_of_foot_ok` (the footprint's decided
-- safety) at `vaddF_of`, `Kernels.vadd.covers`, `Kernel.progOk` by evaluation and `vadd_stepV`.
-- One program, every launch and memory that meet the premises.
example {L : Launch} (hL : L.Valid) (hLF : vaddF.launch L = true)
    (hg : L.grid .y = 1 ∧ L.grid .z = 1) (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat}
    (hal : 4 ∣ al) {a b o n N : Nat} {x y : Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hF : vaddF.Pre Kernels.vadd.fn_0 Kernels.vadd.prog.layout
      (Kernels.vadd.args a b o (BitVec.ofNat 32 n)) m)
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m a b o n x y) {ω : Nat → Nat → Nat} :
    Kernel.Sound Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args a b o (BitVec.ofNat 32 n)) m (fun _ ω' => ω' = ω)
      (fun m => some m.blocks)
      (Elem.Out m o (fun i => 4 * i) (vadd.bytes ω x y n) (volume L.grid * volume L.block)) :=
  Kernel.sound_of_foot_ok vaddF_of Kernels.vadd.covers (by decide +kernel) hLF hF
    fun _ _ _ _ e h => by subst e; exact vadd_stepV hL hg hb hal hP h _ _

/-- Four data bytes, a float's. -/
def bs4 : List MemByte := [.byte 1, .byte 2, .byte 3, .byte 0xc0]

/-- Four bytes, the second poison. -/
def bsP : List MemByte := [.byte 1, .poison, .byte 3, .byte 4]

-- `Layout.encode_decode_data` at a float of four data bytes, and the same by evaluation.
example : (Kernels.vadd.prog.layout.decode (.fp .float) bs4).bind
    (Kernels.vadd.prog.layout.encode (.fp .float)) = some bs4 :=
  Layout.encode_decode_data (.inr ⟨.float, rfl, rfl⟩) fun c hc => by
    simp only [bs4, List.mem_cons, List.not_mem_nil, or_false] at hc
    rcases hc with rfl | rfl | rfl | rfl <;> exact ⟨_, rfl⟩

example : (Kernels.vadd.prog.layout.decode (.fp .float) bs4).bind
    (Kernels.vadd.prog.layout.encode (.fp .float)) = some bs4 := by
  decide +kernel

-- The premise `hd` is needed: four bytes with a poison byte do not decode and encode back to
-- themselves.
example : (Kernels.vadd.prog.layout.decode (.fp .float) bsP).bind
    (Kernels.vadd.prog.layout.encode (.fp .float)) ≠ some bsP := by
  decide +kernel

/-- info: 'MojoProofTest.FootSound.vadd_stepV' depends on axioms: [propext, Classical.choice,
Quot.sound] -/
#guard_msgs (whitespace := lax) in
#print axioms vadd_stepV

end MojoProofTest.FootSound
