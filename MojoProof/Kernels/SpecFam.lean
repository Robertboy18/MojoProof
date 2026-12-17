import MojoProof.Kernels.Safe

/-!
# Sound from Safe and one run, and the family specs of the sweep's kernels

The sweep proves kernels `Kernel.Safe` (MojoProof/Kernels/Safe.lean): `Kernel.Sound` at the
relation `fun _ => True`, which says nothing of the values the kernel stores. This module turns
such a theorem into `Kernel.Sound` at a value relation, once for every program, and states the
value relations of the sweep's op families as index functions on the observed blocks.

* `MojoProof.Sem.Kernel.Sound.of_safe`: for every program, kernel, launch, arguments, memory,
  admission, observation and relation `R`, a kernel safe there (`Kernel.Safe`) is sound for
  `R` (`Kernel.Sound`) when, at every admitted choice and oracle, the start's grid reaches one
  grid in which every thread has returned and whose observation meets `R`. Safety's
  determinacy (`Grid.Sound.determinate`) gives every other done grid that observation.
* `MojoProof.Sem.Kernel.runSpec`: a test decided by evaluation, at one launch, arguments,
  memory, choice and oracle: the launch starts (`Grid.start`), the grid's own run (`Grid.run`,
  `fuel` steps per thread and phase, at most `phases` phases) returns a grid, and its blocks pass
  the Boolean spec `p`.
* `MojoProof.Sem.Kernel.sound_of_runSpec`: for every program, kernel, launch, arguments, memory,
  admission, fuel, phases and spec `p`, a kernel safe for the observation of the blocks whose
  `runSpec` passes at every admitted choice and oracle is sound for `p` (`Kernel.Sound.of_safe`
  at the run's grid, `Grid.run_reach`, `Grid.run_done`); `Kernel.sound_at_runSpec` is its form at
  the admission of one choice and oracle, the admission of `mojo_safe`'s safe_at.
* The family specs, each about cells of `w` bytes (`Spec.cell`: block `b`'s bytes `w * j` to
  `w * j + w - 1`), the destination read in the blocks `bs` a run ends with and the sources in
  blocks `bs₀` (at a use, the launch's memory's blocks: the sources as the run found them):
  - `Spec.pull src dst w n idx bs₀ bs`: every destination cell `j < n` holds the source's cell
    `idx j` (copies and permutations: `Spec.krsc` is the FCRS to KRSC filter transpose);
    `Spec.gather src dst w n idx bs` is it at `bs₀ = bs`;
  - `Spec.select src dst ib D J I n bs₀ bs`: the gather along the middle axis of an `[O, D, I]`
    source by the `J` indices of block `ib` (4-byte little-endian cells, read unsigned), output
    `[O, J, I]` (repeat_interleave's emit kernel); `Spec.indexSelect` is it at `bs₀ = bs`;
  - `Spec.fill dst w n v`: every destination cell `j < n` holds the bytes `v` (no source).

What is proved for all programs: `Kernel.Sound.of_safe`, `Kernel.sound_of_runSpec` and
`Kernel.sound_at_runSpec`. What a use of `Kernel.sound_at_runSpec` proves: `Kernel.Sound` at
one launch, arguments, memory, choice and oracle, the spec decided by the kernel's evaluation
of one run (the other schedules by determinacy), not at every launch. The specs are index
functions on bytes. `Spec.krsc_eq` gives `Spec.krsc` on the row-major positions of the output's
coordinates; `MojoProof.Import.permute_swap12_apply` (MojoProof/Import/TorchLean.lean) is
TorchLean's `permute` at the same swap of axes 1 and 2. The row-major positions,
the bytes and the specs are linked to TorchLean's coordinates, tensor values and ops in
MojoProof/Kernels/SpecTorch.lean. Nothing here is trusted. The
tests are MojoProofTest/SpecFam.lean.
-/

namespace MojoProof.Sem

open MojoProof.LLVM

/-- **Safe and one good run give Sound**, for every program `prog`, kernel `fn`, launch `L`,
arguments `args`, memory `m`, admission `adm`, observation `obs` and relation `R`: if the kernel
is safe (`Kernel.Safe`, `Kernel.Sound` at `fun _ => True`) and, at every admitted choice `ch`
and oracle `ω`, the start's grid `g` reaches a grid `g'` in which every thread has returned and
whose observation is a `y` with `R y`, the kernel is sound for `R` (`Kernel.Sound`). Every done
grid `g` reaches observes what `g'` does (`Grid.Sound.determinate`). -/
theorem Kernel.Sound.of_safe {β : Type} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {obs : Mem → Option β} {R : β → Prop} (h : Kernel.Safe prog fn L args m adm obs)
    (hR : ∀ ch ω, adm ch ω → ∀ g c, Grid.start prog fn L args m ch ω = .ok (g, c) →
      ∃ g', Relation.ReflTransGen (Grid.Step L c) g g' ∧ MojoProof.Core.Done sig (g', L, c) ∧
        ∃ y, obs g'.mem = some y ∧ R y) :
    Kernel.Sound prog fn L args m adm obs R := by
  intro ch ω ha
  obtain ⟨g, c, hs, hS⟩ := h ch ω ha
  obtain ⟨g', hr, hd, y, hy, hRy⟩ := hR ch ω ha g c hs
  exact ⟨g, c, hs, { hS with
    post := fun g'' hr'' hd'' => ⟨y, (hS.determinate g'' g' hr'' hr hd'' hd).trans hy, hRy⟩ }⟩

/-- **The run's spec test**, for every program `prog`, kernel `fn`, launch `L`, arguments
`args`, memory `m`, fuel, number of phases, choice `ch`, oracle `ω` and Boolean spec `p` of the
blocks: `Grid.start` at `ch` and `ω` gives grid `g` and contexts `c`, `Grid.run L c fuel phases
g` returns a grid `z`, and `p` holds of `z`'s blocks; false when the start faults or the run
stops (a fault, a deadlock, out of fuel or of phases). Decided by evaluation at one launch,
arguments, memory, choice and oracle. -/
def Kernel.runSpec (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem)
    (fuel phases : Nat) (ch : Nat → Nat) (ω : Nat → Nat → Nat)
    (p : (Nat → Option Block) → Bool) : Bool :=
  match Grid.start prog fn L args m ch ω with
  | .ok (g, c) => match g.run L c fuel phases with
    | .ok z => p z.mem.blocks
    | .error _ => false
  | .error _ => false

/-- **Sound for a spec from Safe and the run's test**, for every program `prog`, kernel `fn`,
launch `L`, arguments `args`, memory `m`, admission `adm`, fuel, number of phases and Boolean
spec `p` of the blocks: if the kernel is safe for the observation of the blocks and
`Kernel.runSpec` passes at every admitted choice and oracle, the kernel is sound for the
relation `p y = true` (`Kernel.Sound.of_safe` at the run's grid, which the start's grid reaches,
`Grid.run_reach`, and in which every thread has returned, `Grid.run_done`). -/
theorem Kernel.sound_of_runSpec {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (h : Kernel.Safe prog fn L args m adm (fun m => some m.blocks)) (fuel phases : Nat)
    (p : (Nat → Option Block) → Bool)
    (hp : ∀ ch ω, adm ch ω → Kernel.runSpec prog fn L args m fuel phases ch ω p = true) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) (fun y => p y = true) := by
  refine Kernel.Sound.of_safe h fun ch ω ha g c hs => ?_
  have hq := hp ch ω ha
  simp only [Kernel.runSpec, hs] at hq
  split at hq
  · rename_i z hz
    exact ⟨z, Grid.run_reach hz, Grid.run_done hz, _, rfl, hq⟩
  · cases hq

/-- **`Kernel.sound_of_runSpec` at one choice and oracle**, for every program, kernel, launch,
arguments, memory, fuel, phases, choice `ch`, oracle `ω` and spec `p`: the admission of
`mojo_safe`'s safe_at (`ch' = ch ∧ ω' = ω`) and one evaluation of `Kernel.runSpec`. -/
theorem Kernel.sound_at_runSpec {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {ω : Nat → Nat → Nat}
    (h : Kernel.Safe prog fn L args m (fun ch' ω' => ch' = ch ∧ ω' = ω) (fun m => some m.blocks))
    (fuel phases : Nat) (p : (Nat → Option Block) → Bool)
    (hp : Kernel.runSpec prog fn L args m fuel phases ch ω p = true) :
    Kernel.Sound prog fn L args m (fun ch' ω' => ch' = ch ∧ ω' = ω) (fun m => some m.blocks)
      (fun y => p y = true) :=
  Kernel.sound_of_runSpec h fuel phases p (by rintro _ _ ⟨rfl, rfl⟩; exact hp)

namespace Spec

/-- Cell `j` of `w` bytes of block `b` of the blocks `bs`: its bytes from offset `w * j`
(`Block.read`), `none` when there is no block `b`. -/
def cell (bs : Nat → Option Block) (b w j : Nat) : Option (List MemByte) :=
  (bs b).map fun x => x.read (w * j) w

/-- **The gather spec from the launch's blocks** (copies, permutations), for every source block
`src`, destination block `dst`, cell width `w`, count `n`, index function `idx` and blocks `bs₀`,
`bs`: every destination cell `j < n` of `bs` exists and holds the source's cell `idx j` of
`bs₀`. At a `Kernel.Sound` theorem `bs₀` is the launch's memory's blocks (the source as the run
found it) and `bs` the blocks the run ends with. -/
def pull (src dst w n : Nat) (idx : Nat → Nat) (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range n).all fun j => (cell bs dst w j).isSome && cell bs dst w j == cell bs₀ src w (idx j)

/-- **The gather spec on one set of blocks** (copies, permutations), for every source block
`src`, destination block `dst`, cell width `w`, count `n` and index function `idx`: every
destination cell `j < n` exists and holds the source's cell `idx j`, both read in `bs`
(`Spec.pull` at `bs₀ = bs`). -/
def gather (src dst w n : Nat) (idx : Nat → Nat) (bs : Nat → Option Block) : Bool :=
  pull src dst w n idx bs bs

/-- **The FCRS to KRSC filter transpose's index**, for every channel count `C` and tap count
`RS`: output position `t = f * (C * RS) + tap * C + c` (`tap < RS`, `c < C`) reads the input
position `f * (C * RS) + c * RS + tap`, the permutation of the `[F, C, RS]` input to `[F, RS, C]`
(axes 1 and 2 swapped). -/
def krsc (C RS t : Nat) : Nat :=
  let r := t % (C * RS)
  t / (C * RS) * (C * RS) + r % C * RS + r / C

/-- **`krsc` on the output's coordinates**, for every channel count `C`, tap count `RS`, filter
`f`, tap `tap < RS` and channel `c < C`: output position `f * (C * RS) + (tap * C + c)` (row-major
in `[F, RS, C]`) reads input position `f * (C * RS) + (c * RS + tap)` (row-major in
`[F, C, RS]`). -/
theorem krsc_eq (C RS f tap c : Nat) (htap : tap < RS) (hc : c < C) :
    krsc C RS (f * (C * RS) + (tap * C + c)) = f * (C * RS) + (c * RS + tap) := by
  have hC : 0 < C := by omega
  have hpos : 0 < C * RS := Nat.mul_pos hC (by omega)
  have hr : tap * C + c < C * RS := by
    have : (tap + 1) * C ≤ RS * C := Nat.mul_le_mul_right _ htap
    rw [Nat.mul_comm C RS]; rw [Nat.add_mul] at this; omega
  have h1 : (f * (C * RS) + (tap * C + c)) % (C * RS) = tap * C + c := by
    rw [Nat.mul_comm f, Nat.add_comm, Nat.add_mul_mod_self_left, Nat.mod_eq_of_lt hr]
  have h2 : (f * (C * RS) + (tap * C + c)) / (C * RS) = f := by
    rw [Nat.mul_comm f, Nat.add_comm, Nat.add_mul_div_left _ _ hpos, Nat.div_eq_of_lt hr, Nat.zero_add]
  have h3 : (tap * C + c) % C = c := by
    rw [Nat.mul_comm, Nat.add_comm, Nat.add_mul_mod_self_left, Nat.mod_eq_of_lt hc]
  have h4 : (tap * C + c) / C = tap := by
    rw [Nat.mul_comm, Nat.add_comm, Nat.add_mul_div_left _ _ hC, Nat.div_eq_of_lt hc, Nat.zero_add]
  simp only [krsc, h1, h2, h3, h4, Nat.add_assoc]

/-- **The index-select spec from the launch's blocks** (repeat_interleave's emit kernel), for
every source block `src`, destination block `dst`, index block `ib`, source extent `D` of the
middle axis, index count `J`, inner extent `I`, count `n` of 4-byte output cells and blocks
`bs₀`, `bs`: output position `t = (o * J + j) * I + i` (`j < J`, `i < I`) of `bs` holds the
source's cell `(o * D + k) * I + i` of `bs₀`, `k` the index block's 4-byte little-endian cell `j`
of `bs₀` read unsigned (`ofLeBytes`); false when an index cell is missing or not data. -/
def select (src dst ib D J I n : Nat) (bs₀ bs : Nat → Option Block) : Bool :=
  (List.range n).all fun t =>
    match (cell bs₀ ib 4 (t / I % J)).bind ofLeBytes with
    | some k => (cell bs dst 4 t).isSome &&
        cell bs dst 4 t == cell bs₀ src 4 ((t / (J * I) * D + k) * I + t % I)
    | none => false

/-- **The index-select spec on one set of blocks** (repeat_interleave's emit kernel), for every
source block `src`, destination block `dst`, index block `ib`, extents `D`, `J`, `I` and count
`n`: `Spec.select` with the source and index cells read in the same blocks `bs` as the
destination (`bs₀ = bs`). -/
def indexSelect (src dst ib D J I n : Nat) (bs : Nat → Option Block) : Bool :=
  select src dst ib D J I n bs bs

/-- **The fill spec**, for every destination block `dst`, cell width `w`, count `n` and bytes
`v`: every destination cell `j < n` holds `v`. -/
def fill (dst w n : Nat) (v : List MemByte) (bs : Nat → Option Block) : Bool :=
  (List.range n).all fun j => cell bs dst w j == some v

end Spec

end MojoProof.Sem
