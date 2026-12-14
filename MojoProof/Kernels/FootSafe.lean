import MojoProof.Kernels.Foot
import MojoProof.Kernels.Safe
import MojoProof.Sym.PathTree

/-!
# A loop-free kernel is safe from its path tree's guards

`Kernel.safe_of_tree`: `Kernel.Safe` for a kernel whose derived paths pass the entry check and the
tree check (`pathTree`), from the premises that remain of the theorem over a launch family
(docs/proofs/safe.md, "The theorem over a launch family (plan)"): the start at every admitted
choice, and an invariant along which every path meets its guards (`PathGuard`) at each thread's
entry valuation, the last block's effects of the path the thread takes leave the next invariant,
and the final trace is race-free and keeps the `!invariant.load` promises. It is
`Kernel.sound_of_paths` at each thread's path from `RetWith.of_treeOk`, then `Kernel.Safe.of_sound`.
The tree check is `Kernel.treeOk`: `pathTree` of the paths, or of them with the condition that
the constant `true` is a word at each block (`Kernel.withTrue`), which the exit of a `br` into a
block that starts with a `phi` asks (`Kernel.treeOk_sound`).
Its one instance is vector_addition at every launch of its footprint's launch test and every
arguments and memory of the footprint's caller's side (MojoProof/Kernels/VaddFoot.lean,
`vadd_safe_tree`); the invariant there is `Kernel.Foot.H_of_step`'s.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A path with the constant `true` a word at each block**: each block's conditions with
`Cond.bool (.int 1 1)` after them, the condition the tree check (`pathTreeN`) asks at the exit
`Exit.phi (.int 1 1) d d` of a `br` into a block that starts with a `phi` (`SState.phiExit`),
whose obligations are the edge's only. The labels and summaries are the path's. -/
def Kernel.withTrue : List (Nat × List Cond × Summary) → List (Nat × List Cond × Summary)
  | [] => []
  | (l, ds, S) :: q => (l, ds ++ [.bool (.int 1 1)], S) :: Kernel.withTrue q

/-- **The tree check, or the tree check with the constant `true` a word**: `pathTree` of the
paths, else of the paths with `Kernel.withTrue`. -/
def Kernel.treeOk (ps : List (List (Nat × List Cond × Summary))) : Bool :=
  pathTree ps || pathTree (ps.map Kernel.withTrue)

/-- Paths that the tree check accepts pass `Kernel.treeOk`. -/
theorem Kernel.treeOk_of_tree {ps : List (List (Nat × List Cond × Summary))}
    (h : pathTree ps = true) : Kernel.treeOk ps = true := by
  simp only [Kernel.treeOk, h, Bool.true_or]

/-- **A path's guard with the constant `true` a word**, for every flag, valuation and path: a
path that meets `PathGuard` meets it with `Kernel.withTrue` (`.int 1 1` evaluates to a word). -/
theorem PathGuard.withTrue {contract : Bool} : ∀ {V : Valuation}
    {p : List (Nat × List Cond × Summary)}, PathGuard contract V p →
      PathGuard contract V (Kernel.withTrue p)
  | _, [], h => h
  | _, [(_, _, _)], h => fun c hc => (List.mem_append.1 hc).elim (h c) fun hc => by
      rw [List.mem_singleton] at hc
      subst hc
      exact ⟨_, _, rfl⟩
  | _, (_, _, _) :: (l', ds', S') :: q, ⟨h, hg⟩ =>
      ⟨fun c hc => (List.mem_append.1 hc).elim (h c) fun hc => by
        rw [List.mem_singleton] at hc
        subst hc
        exact ⟨_, _, rfl⟩,
       fun hd => PathGuard.withTrue (p := (l', ds', S') :: q) (hg hd)⟩

/-- **A walk without the constant `true`'s conditions**, for every flag, valuation and path: a
walk along the path with `Kernel.withTrue` is one along the path. -/
theorem WalkWith.of_withTrue {contract : Bool} : ∀ {V : Valuation}
    {p : List (Nat × List Cond × Summary)}, WalkWith contract V (Kernel.withTrue p) →
      WalkWith contract V p
  | _, [], h => h
  | _, [(_, _, _)], h => fun c hc => h c (List.mem_append_left _ hc)
  | _, (_, _, _) :: (l', ds', S') :: q, ⟨h, hd, hw⟩ =>
      ⟨fun c hc => h c (List.mem_append_left _ hc), hd,
       WalkWith.of_withTrue (p := (l', ds', S') :: q) hw⟩

/-- `Kernel.withTrue` keeps a path's last block and valuation (`Valuation.lastWith` reads no
condition). -/
theorem Kernel.lastWith_withTrue {contract : Bool} : ∀ {V : Valuation} {l : Nat} {S : Summary}
    {q : List (Nat × List Cond × Summary)},
    V.lastWith contract l S (Kernel.withTrue q) = V.lastWith contract l S q
  | _, _, _, [] => rfl
  | V, l, S, (l', _, S') :: q => Kernel.lastWith_withTrue (V := V.intoWith contract l S)
      (l := l') (S := S') (q := q)

/-- **`Kernel.treeOk` is sound**, `pathTree_sound`'s conclusion: for every flag, list `ps` of
paths that `Kernel.treeOk` accepts and valuation `V` at which every path of `ps` meets
`PathGuard contract`, some path of `ps` is a `WalkWith contract` from `V` whose last block
returns: `pathTree_sound` at the paths, or at them with `Kernel.withTrue`
(`PathGuard.withTrue`), whose walk is one along the path (`WalkWith.of_withTrue`,
`Kernel.lastWith_withTrue`). -/
theorem Kernel.treeOk_sound {contract : Bool} {ps : List (List (Nat × List Cond × Summary))}
    (h : Kernel.treeOk ps = true) {V : Valuation} (hG : ∀ p ∈ ps, PathGuard contract V p) :
    ∃ l ds S q, (l, ds, S) :: q ∈ ps ∧ WalkWith contract V ((l, ds, S) :: q) ∧
      (V.lastWith contract l S q).2.2.exit = .ret := by
  simp only [Kernel.treeOk, Bool.or_eq_true] at h
  rcases h with h | h
  · exact pathTree_sound h hG
  · obtain ⟨l, ds, S, q, hp, hw, hr⟩ := pathTree_sound h fun p hp => by
      obtain ⟨p₀, hp₀, rfl⟩ := List.mem_map.1 hp
      exact PathGuard.withTrue (hG p₀ hp₀)
    obtain ⟨p₀, hp₀, he⟩ := List.mem_map.1 hp
    cases p₀ with
    | nil => cases he
    | cons b q₀ =>
      obtain ⟨l₀, ds₀, S₀⟩ := b
      simp only [Kernel.withTrue, List.cons.injEq, Prod.mk.injEq] at he
      obtain ⟨⟨rfl, rfl, rfl⟩, rfl⟩ := he
      refine ⟨l₀, ds₀, S₀, q₀, hp₀, WalkWith.of_withTrue (p := (l₀, ds₀, S₀) :: q₀) hw, ?_⟩
      rw [← Kernel.lastWith_withTrue]
      exact hr

/-- **A path of a tree to `ret`**, `RetWith.of_tree` at `Kernel.treeOk`: for every flag, list
`ps` of paths that `Kernel.treeOk` accepts, valuation `V` at which every path of `ps` meets
`PathGuard contract`, and predicate `Q` on memories such that the effects of the last block of
each path of `ps` that is a `WalkWith contract` from `V` and returns succeed with a memory of
`Q`: some path of `ps` is a `RetWith contract` from `V` to `Q` (`Kernel.treeOk_sound`). -/
theorem RetWith.of_treeOk {contract : Bool} {ps : List (List (Nat × List Cond × Summary))}
    (h : Kernel.treeOk ps = true) {V : Valuation} {Q : Mem → Prop}
    (hG : ∀ p ∈ ps, PathGuard contract V p)
    (hE : ∀ l ds S q, (l, ds, S) :: q ∈ ps → WalkWith contract V ((l, ds, S) :: q) →
      (V.lastWith contract l S q).2.2.exit = .ret →
      ∃ me, SEff.run (V.lastWith contract l S q).1
        (vals (V.lastWith contract l S q).1 (V.lastWith contract l S q).2.2.nodes)
        (V.lastWith contract l S q).2.2.effs = .ok me ∧ Q me) :
    ∃ p ∈ ps, RetWith contract V Q p := by
  obtain ⟨l, ds, S, q, hp, hw, hr⟩ := Kernel.treeOk_sound h hG
  exact ⟨_, hp, hw, hr, hE l ds S q hp hw hr⟩

/-- **A kernel is safe from its path tree's guards**, for every flag, program, kernel, launch,
arguments, memory, admission and list of paths that the entry check and the tree check
accept (`Kernel.treeOk`: `pathTree`, of the paths or of them with `Kernel.withTrue`):
`Kernel.Safe` for the observation of the blocks, from the caller's pointer bytes, the start at
every admitted choice, and an invariant `P` after `k` threads along which each path of the list
meets `PathGuard` at thread `k`'s entry valuation, the last block's effects of each path it walks
to `ret` leave `P (k + 1)`, and the final memory's trace is race-free and keeps its promises. -/
theorem Kernel.safe_of_tree {contract : Bool} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))}
    (hc : coversEntryWith contract prog fn paths = true) (ht : Kernel.treeOk paths = true)
    (hm : m.BytesIn m.Known)
    (hs : ∀ ch ω, adm ch ω → ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    (H : ∀ ch ω g c, adm ch ω → Grid.start prog fn L args m ch ω = .ok (g, c) →
      ∃ P : Nat → Mem → Prop, P 0 g.mem ∧
        (∀ k < g.threads.size, ∀ m' f, P k m' → (Grid.thread g k).frames = [f] →
          (∀ p ∈ paths, PathGuard contract (Valuation.entry (c k) 0 m' f) p) ∧
          (∀ l ds S q, (l, ds, S) :: q ∈ paths →
            WalkWith contract (Valuation.entry (c k) 0 m' f) ((l, ds, S) :: q) →
            ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.exit = .ret →
            ∃ me, SEff.run ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).1
              (vals ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).1
                ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.nodes)
              ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.effs = .ok me ∧
              P (k + 1) me)) ∧
        (∀ m', P g.threads.size m' →
          ((∀ a, Event.access a ∈ m'.trace → a.who.thread < volume L.grid * volume L.block ∧
              a.who.cta = a.who.thread / volume L.block) → Trace.Shaped m'.trace.reverse →
            MojoProof.Core.racy sig (m'.trace.map (Event.toCore L)).reverse = false) ∧
          MojoProof.Core.kept sig (m'.trace.map (Event.toCore L)).reverse = true))
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) :=
  Kernel.Safe.of_sound (R := fun _ => True) <|
    Kernel.sound_of_paths hc hm hs (fun _ _ h => congrArg some h)
      (fun ch ω g c ha hst => by
        obtain ⟨P, h0, hk, hb⟩ := H ch ω g c ha hst
        exact ⟨P, h0, fun k hk' m' f hP hf => RetWith.of_treeOk ht (hk k hk' m' f hP hf).1
            (hk k hk' m' f hP hf).2,
          fun m' hP => ⟨(hb m' hP).1, (hb m' hP).2, _, rfl, trivial⟩⟩) hfn


-- `Kernel.safe_of_tree`'s form at 5a7795a9, the tree check `pathTree` itself.
example {contract : Bool} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))}
    (hc : coversEntryWith contract prog fn paths = true) (ht : pathTree paths = true)
    (hm : m.BytesIn m.Known)
    (hs : ∀ ch ω, adm ch ω → ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    (H : ∀ ch ω g c, adm ch ω → Grid.start prog fn L args m ch ω = .ok (g, c) →
      ∃ P : Nat → Mem → Prop, P 0 g.mem ∧
        (∀ k < g.threads.size, ∀ m' f, P k m' → (Grid.thread g k).frames = [f] →
          (∀ p ∈ paths, PathGuard contract (Valuation.entry (c k) 0 m' f) p) ∧
          (∀ l ds S q, (l, ds, S) :: q ∈ paths →
            WalkWith contract (Valuation.entry (c k) 0 m' f) ((l, ds, S) :: q) →
            ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.exit = .ret →
            ∃ me, SEff.run ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).1
              (vals ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).1
                ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.nodes)
              ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.effs = .ok me ∧
              P (k + 1) me)) ∧
        (∀ m', P g.threads.size m' →
          ((∀ a, Event.access a ∈ m'.trace → a.who.thread < volume L.grid * volume L.block ∧
              a.who.cta = a.who.thread / volume L.block) → Trace.Shaped m'.trace.reverse →
            MojoProof.Core.racy sig (m'.trace.map (Event.toCore L)).reverse = false) ∧
          MojoProof.Core.kept sig (m'.trace.map (Event.toCore L)).reverse = true))
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_tree hc (Kernel.treeOk_of_tree ht) hm hs H hfn

end MojoProof.Sym
