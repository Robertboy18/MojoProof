import MojoProof.Sym.SigKernel

/-!
# Another observation of a kernel sound at `sig`

`MojoProof.Sem.Kernel.reobs`: for every program, kernel, launch, arguments, memory every pointer
byte of whose blocks names a number below `next` or with a block, admission, observations `obs`
and `obs'` that read only the blocks and relations `R` and `R'`, a kernel sound at `sig`
(`MojoProof.Core.Kernel.Sound`) for `obs` and `R` is sound at `sig` for `obs'` and `R'` when every
memory whose observation by `obs` meets `R` has an observation by `obs'` that meets `R'`. The
premise gives, at each admitted choice, a done grid that is not bad and whose `obs` meets `R`; one
such run is enough at `sig` (`kernel_sound_sig`), so `obs'`'s determinacy comes from the semantics
(Theorem 0), not from `obs`. A kernel's theorem for one observation (a warp's loads at a float
type, `MojoProof.Tile.warpObs`) so gives its theorem for another (the blocks), as a corollary.
-/

namespace MojoProof.Sem

open LLVM Relation

/-- **Soundness at `sig` for another observation**, for every program, kernel, launch `L`,
arguments, memory `m` every pointer byte of whose blocks names a number below `next` or with a
block, admission `adm`, observations `obs` and `obs'` that read only the blocks, and relations `R`
and `R'`: if the kernel is sound at `sig` for `obs` and `R`, and every memory whose observation by
`obs` is some `y` meeting `R` has an observation by `obs'` that meets `R'`, the kernel is sound at
`sig` for `obs'` and `R'`, at the same admission. At each admitted choice the premise's sound
grid (`Kernel.Sound.of_sig`) has a done grid (`Grid.Sound.result`), not bad (`Grid.not_bad`, by
the grid's race freedom and kept promise), whose `obs'` meets `R'`; `kernel_sound_sig` concludes. -/
theorem Kernel.reobs {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    (hm : m.BytesIn m.Known) {adm : (Nat → Nat) × (Nat → Nat → Nat) → Prop} {β γ : Type}
    {obs : Mem → Option β} {obs' : Mem → Option γ} {R : β → Prop} {R' : γ → Prop}
    (hO : ∀ m m' : Mem, m.blocks = m'.blocks → obs m = obs m')
    (hO' : ∀ m m' : Mem, m.blocks = m'.blocks → obs' m = obs' m')
    (h : MojoProof.Core.Kernel.Sound sig (prog, fn) L args m adm (fun b => obs { blocks := b }) R)
    (hf : ∀ m y, obs m = some y → R y → ∃ y', obs' m = some y' ∧ R' y') :
    MojoProof.Core.Kernel.Sound sig (prog, fn) L args m adm (fun b => obs' { blocks := b }) R' := by
  have h' := Kernel.Sound.of_sig hO h
  refine kernel_sound_sig hm hO' (fun ω hω => ?_) fun ω g₀ c hω hs => ?_
  · obtain ⟨g, c, hs, -⟩ := h' ω.1 ω.2 hω
    exact ⟨g, c, hs⟩
  · obtain ⟨g, c', hs', hS⟩ := h' ω.1 ω.2 hω
    rw [hs] at hs'
    cases hs'
    obtain ⟨y, hR, ⟨z, hz, hd⟩, hy⟩ := hS.result
    obtain ⟨y', hy', hR'⟩ := hf _ _ (hy z hz hd) hR
    exact ⟨z, hz, hd, Grid.not_bad hs hz hd (hS.raceFree z hz) (hS.kept z hz), y', hy', hR'⟩

end MojoProof.Sem
