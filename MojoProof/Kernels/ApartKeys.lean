import MojoProof.Kernels.Apart

/-!
# The address check from a list of blocks' fields

`Kernel.Apart` reads a block's space, size, own and generic address and owner only
(`Block.key_tests`, MojoProof/Kernels/Apart.lean). So the check of a memory's blocks follows from
a check of a list of those fields with the blocks' numbers, when every block is in the list: the
list can be computed before a run (as MojoProof/Sem/Slots.lean's `Mem.runKeys` lists the start's
blocks and the slots of the first `alloca`s), and the run's blocks need not be evaluated.

* `Block.ofKey`: a block of the given fields, live, writable and of undefined bytes;
* `Kernel.keysApart`: the check of a list of numbers and fields, for every pointer widths,
  decided: the block of each fields fits (`Block.fits`) and the blocks of each two at two numbers
  are apart (`Block.apart`, both ways);
* `Kernel.apart_of_keys`: for every pointer widths `w`, blocks `bs` and list `K` of numbers and
  fields, if every block of `bs` has its number and fields (`Block.key`) in `K` and `K` passes
  `Kernel.keysApart w`, then `bs` passes `Kernel.Apart w`.

A list with more entries than the blocks is allowed: it checks more pairs. A list that misses a
block proves nothing of it. Which list holds every block of a run is the premise; this module
proves nothing about a run.
-/

namespace MojoProof.Sem

/-- A block of the fields `q` (`Block.key`: space, size, own and generic address, owner), live,
writable and of undefined bytes. The address check reads only the fields (`Block.key_tests`), so
the other fields are any. -/
def Block.ofKey (q : (Nat × Nat × Nat × Nat) × Owner) : Block :=
  ⟨q.1.1, q.1.2.1, true, false, q.2, fun _ => .undef, q.1.2.2.1, q.1.2.2.2⟩

/-- The address check of the blocks of the fields listed in `K` with their numbers, for pointer
widths `w`, decided: each fits (`Block.fits`) and each two at two numbers are apart
(`Block.apart`, both ways). -/
def Kernel.keysApart (w : Nat → Nat) (K : List (Nat × (Nat × Nat × Nat × Nat) × Owner)) : Bool :=
  K.all (fun x => (Block.ofKey x.2).fits w) &&
    K.all fun x => K.all fun y => x.1 == y.1 || (Block.ofKey x.2).apart (Block.ofKey y.2)

/-- **The address check from a list of fields**, for every widths `w`, blocks `bs` and list `K`
of numbers and fields: if every block of `bs` at `i` has its number and fields (`Block.key`) in
`K` and `K` passes `Kernel.keysApart`, then `bs` passes `Kernel.Apart` (`Block.key_tests`). -/
theorem Kernel.apart_of_keys {w : Nat → Nat} {bs : Nat → Option Block}
    {K : List (Nat × (Nat × Nat × Nat × Nat) × Owner)}
    (hK : ∀ i a, bs i = some a → (i, a.key) ∈ K) (hc : Kernel.keysApart w K = true) :
    Kernel.Apart w bs := by
  simp only [Kernel.keysApart, Bool.and_eq_true, List.all_eq_true, Bool.or_eq_true, beq_iff_eq]
    at hc
  obtain ⟨hf, hp⟩ := hc
  have e : ∀ a : Block, a.key = (Block.ofKey a.key).key := fun _ => rfl
  refine ⟨fun i a hi => ?_, fun i j a b hij hi hj => ?_⟩
  · rw [(Block.key_tests (e a)).1]
    exact hf _ (hK i a hi)
  · rw [((Block.key_tests (w := w) (e a)).2 b).1,
      ((Block.key_tests (w := w) (e b)).2 (Block.ofKey a.key)).2]
    exact (hp _ (hK i a hi) _ (hK j b hj)).resolve_left hij

end MojoProof.Sem
