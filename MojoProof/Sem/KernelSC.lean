import MojoProof.Sem.GridSC

/-!
# Sequential consistency of a sound kernel's runs in the memory model

`Grid.consistent_sc` (MojoProof/Sem/GridSC.lean) at the grid a sound kernel starts, for every
program, kernel, launch, arguments, memory, admission, observation and relation:

* `Grid.ModelSC L c g`: at every grid `g` reaches whose trace has no pair of accesses the race
  check exempts, every assignment of the bytes read that the memory model allows
  (`MojoProof.Sem.Consistent`) is the sequentially consistent one (`MojoProof.Sem.SC`).
* `Kernel.Sound.consistent_sc`: if the kernel is sound (`MojoProof.Sem.Kernel.Sound`, whose
  `Grid.Sound` includes `Grid.RaceFree`), then at every admitted address choice and oracle the
  launch starts at a grid of `Grid.ModelSC`.

The premise on exempt pairs stays a premise: no theorem says that a program without `atomicrmw`
leaves no update in its trace here; MojoProof/Sem/NoRmw.lean's `Kernel.Sound.sc` discharges it.
-/

namespace MojoProof.Sem

open MojoProof.LLVM MojoProof.Core Relation

/-- The memory model allows only the sequentially consistent result at every grid that `g`
reaches under launch `L` and contexts `c` whose trace has no pair of accesses exempt from the race
check: every assignment `rd` of the bytes read that the model allows (`Consistent`), from every
initial bytes `m₀` and written bytes `wr`, is the sequentially consistent one (`SC`). -/
def Grid.ModelSC (L : Launch) (c : Nat → Ctx) (g : Grid) : Prop :=
  ∀ g', ReflTransGen (Grid.Step L c) g g' →
    (∀ (i j : Nat) (a b : sig.Access),
      (g'.mem.trace.map (Event.toCore L)).reverse[i]? = some (MojoProof.Core.Event.access a) →
      (g'.mem.trace.map (Event.toCore L)).reverse[j]? = some (MojoProof.Core.Event.access b) →
      sig.exempt a b = false) →
    ∀ (m₀ : sig.Loc → sig.Byte) (wr rd : Nat → sig.Loc → sig.Byte),
      Consistent sig (g'.mem.trace.map (Event.toCore L)).reverse m₀ wr rd →
      SC sig (g'.mem.trace.map (Event.toCore L)).reverse m₀ wr rd

/-- **A sound kernel's runs are the model's SC case.** For every program `prog`, kernel `fn`,
launch `L`, arguments `args`, memory `m`, admission `adm`, observation `obs` and relation `R` at
which the kernel is sound, and every address choice `ch` and oracle `ω` that `adm` admits, the
launch starts at a grid `g` with contexts `c` at which the model allows only the sequentially
consistent result (`Grid.ModelSC`). -/
theorem Kernel.Sound.consistent_sc {β : Type} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {obs : Mem → Option β} {R : β → Prop} (h : Kernel.Sound prog fn L args m adm obs R)
    {ch : Nat → Nat} {ω : Nat → Nat → Nat} (ha : adm ch ω) :
    ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c) ∧ Grid.ModelSC L c g := by
  obtain ⟨g, c, hs, hS⟩ := h ch ω ha
  exact ⟨g, c, hs, fun _ hg hx _ _ _ hc => Grid.consistent_sc hS.raceFree hg hx hc⟩

end MojoProof.Sem
