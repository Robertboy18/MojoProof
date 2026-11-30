import MojoProof.Sym.Kernel

/-!
# A kernel's paths by walking a table of block summaries

The paths of `MojoProof.Sym.Kernel.check` with loops and no loop invariant: each thread's path is
the walk of one table of summaries, one per block, from the thread's entry valuation, with its
exits followed at that valuation, up to a number of blocks (the fuel). The table is checked once;
the walks are evaluated at a concrete launch, choice and oracle, where the admission is decided.

* `coversTable contract P fn sums`: every pair `(l, S)` of the table `sums` is accepted by the
  block checker at block `l` from after its `phi`s (`coversAt false … contract` at `phiCount`,
  with the obligations of `S`), with or without `fmul contract` in the fragment.
* `walkAt` and `walk contract fn sums V fuel`: the path from block `l` (`walk`: from `fn`'s first
  block, which must have no `phi`) at valuation `V`: each block's summary from the table, its
  obligations as the conditions, and the next block where the block's exit goes at its entry
  valuation (`Exit.dest`, then `Valuation.intoWith contract`), until a block that returns; `none`
  when the fuel ends, an exit has no target, a block has no summary, or an edge enters its
  target other than after its `phi`s.
* `walkAt_covers` and `walk_covers`: for every flag, program, kernel and table that
  `coversTable` accepts, and every fuel, valuation and walk, the walk starts at its first block
  and the path checker accepts it from that block's position (`coversPathAt false contract`;
  from position 0 for `walk`), by induction on the fuel.
* `MojoProof.Sym.Kernel.walks`: the walks of the threads of the start at one choice and oracle,
  each from the memory the walks of the threads before it leave (`Kernel.walksTo`);
  `Kernel.walks_covers`: `coversEntryWith contract` accepts them, for every launch, arguments,
  memory, fuel, choice and oracle.

Nothing here is trusted: `coversTable` and the walks are evaluated by the kernel, and the
theorems are for every table that `coversTable` accepts.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- The summary of block `l` in the table `sums` of labels and summaries: the first pair's with
label `l`, `none` when no pair has it. -/
def sumAt (sums : List (Nat × Summary)) (l : Nat) : Option Summary :=
  (sums.find? (·.1 == l)).map (·.2)

/-- **The table check, with or without `fmul contract`**: every pair `(l, S)` of `sums` is
accepted by the block checker at block `l` of `fn` from after its `phi`s (`phiCount`), with the
exit from `SState.exitAt` and the obligations of `S` as the conditions (`coversAt false … S.obls S
contract`). -/
def coversTable (contract : Bool) (P : Program) (fn : Func) (sums : List (Nat × Summary)) :
    Bool :=
  sums.all fun x =>
    coversAt false P fn x.1 (phiCount fn x.1) (fun σ tm => σ.exitAt fn x.1 tm) x.2.obls x.2 contract

/-- The block checker accepts the summary `sumAt` gives for block `l` from after its `phi`s, for
every flag, program, kernel, table that `coversTable` accepts, label and summary. -/
theorem coversTable.sumAt {contract : Bool} {P : Program} {fn : Func}
    {sums : List (Nat × Summary)} (ht : coversTable contract P fn sums = true) {l : Nat}
    {S : Summary} (h : MojoProof.Sym.sumAt sums l = some S) :
    coversAt false P fn l (phiCount fn l) (fun σ tm => σ.exitAt fn l tm) S.obls S contract =
      true := by
  unfold MojoProof.Sym.sumAt at h
  cases hf : sums.find? (·.1 == l) with
  | none => rw [hf] at h; cases h
  | some x =>
    rw [hf, Option.map_some, Option.some.injEq] at h
    have hl : x.1 = l := by simpa using List.find?_some hf
    have hx := List.all_eq_true.mp ht x (List.mem_of_find?_eq_some hf)
    rw [← hl, ← h]
    exact hx

/-- The walk from block `l` at valuation `V`, with or without `fmul contract`, of at most `fuel`
blocks: block `l`'s summary `S` from `sums` (`sumAt`) with its obligations as the conditions;
if `S` returns, that block alone; else the walk from the block its exit goes to at `V`
(`Exit.dest`) at `V.intoWith contract l S`, after it, when the edge enters that block after its
`phi`s (`Exit.pc`). `none` when the fuel ends, the exit has no target, the block has no summary,
or the edge enters its target at another position. -/
def walkAt (contract : Bool) (fn : Func) (sums : List (Nat × Summary)) :
    Nat → Valuation → Nat → Option (List (Nat × List Cond × Summary))
  | 0, _, _ => none
  | fuel + 1, V, l => (MojoProof.Sym.sumAt sums l).bind fun S =>
    if S.exit = .ret then some [(l, S.obls, S)] else
      (S.exit.dest V (vals V S.nodes)).bind fun l' =>
        if S.exit.pc fn l' = phiCount fn l' then
          (walkAt contract fn sums fuel (V.intoWith contract l S) l').map ((l, S.obls, S) :: ·)
        else none

/-- **A walk is a checked path from its block**: for every flag, program, kernel, table that
`coversTable` accepts, fuel, valuation, label `l` and path that `walkAt` gives from `l`, the path
starts at `l` and `coversPathAt false contract` accepts it from block `l`'s position after its
`phi`s (`phiCount`). By induction on the fuel. -/
theorem walkAt_covers {contract : Bool} {P : Program} {fn : Func} {sums : List (Nat × Summary)}
    (ht : coversTable contract P fn sums = true) {fuel : Nat} {V : Valuation} {l : Nat}
    {ps : List (Nat × List Cond × Summary)} (h : walkAt contract fn sums fuel V l = some ps) :
    ps.head?.map (·.1) = some l ∧ coversPathAt false contract P fn (phiCount fn l) ps = true := by
  induction fuel generalizing V l ps with
  | zero => rw [walkAt] at h; cases h
  | succ fuel ih =>
    rw [walkAt] at h
    obtain ⟨S, hS, h⟩ := Option.bind_eq_some_iff.mp h
    have hc := coversTable.sumAt ht hS
    by_cases hr : S.exit = .ret
    · rw [ite_eq_left hr] at h
      cases h
      exact ⟨rfl, by simpa only [coversPathAt] using hc⟩
    · rw [ite_eq_right hr] at h
      obtain ⟨l', -, h⟩ := Option.bind_eq_some_iff.mp h
      by_cases hpc : S.exit.pc fn l' = phiCount fn l'
      · rw [ite_eq_left hpc] at h
        obtain ⟨ps', hw, rfl⟩ := Option.map_eq_some_iff.mp h
        obtain ⟨hh, hp⟩ := ih hw
        rcases ps' with _ | ⟨⟨l'', ds'', S''⟩, rest⟩
        · simp at hh
        · simp only [List.head?_cons, Option.map_some, Option.some.injEq] at hh
          subst hh
          refine ⟨rfl, ?_⟩
          simp only [coversPathAt, hc, Bool.true_or, Bool.true_and]
          rw [hpc]
          exact hp
      · rw [ite_eq_right hpc] at h
        cases h

/-- The walk of a thread from `fn`'s first block at valuation `V`, with or without
`fmul contract`, of at most `fuel` blocks (`walkAt` from its label); `none` when `fn` has no
block or its first block starts with a `phi`. At too little fuel it is `none`: the thread then
has no path among the walks and an admission at the walks fails at evaluation, so a short fuel
loses a theorem and never gives a false one. -/
def walk (contract : Bool) (fn : Func) (sums : List (Nat × Summary)) (V : Valuation)
    (fuel : Nat) : Option (List (Nat × List Cond × Summary)) :=
  match fn.blocks[0]? with
  | some b => if phiCount fn b.label = 0 then walkAt contract fn sums fuel V b.label else none
  | none => none

/-- **A walk is a checked path from the entry**: for every flag, program, kernel, table that
`coversTable` accepts, valuation, fuel and path that `walk` gives, the path starts at the label
of `fn`'s first block and `coversPathAt false contract` accepts it from position 0
(`walkAt_covers`). -/
theorem walk_covers {contract : Bool} {P : Program} {fn : Func} {sums : List (Nat × Summary)}
    (ht : coversTable contract P fn sums = true) {V : Valuation} {fuel : Nat}
    {ps : List (Nat × List Cond × Summary)} (h : walk contract fn sums V fuel = some ps) :
    ps.head?.map (·.1) = fn.blocks[0]?.map (·.label) ∧
      coversPathAt false contract P fn 0 ps = true := by
  unfold walk at h
  split at h
  · rename_i b hb
    split at h
    · rename_i h0
      obtain ⟨hh, hp⟩ := walkAt_covers ht h
      rw [hb, Option.map_some]
      exact ⟨hh, h0 ▸ hp⟩
    · cases h
  · cases h

/-- The memory the walks of threads `0` to `k - 1` of grid `g` leave when they run in turn from
`g.mem`, and their walks in order, with or without `fmul contract`: each thread with one frame
`f` whose `walk` from its entry valuation gives a path adds that path and leaves the memory
`Ret.out contract` gives along it; any other thread adds nothing and leaves the memory
unchanged. -/
def Kernel.walksTo (contract : Bool) (fn : Func) (sums : List (Nat × Summary)) (fuel : Nat)
    (g : Grid) (c : Nat → Ctx) : Nat → Mem × List (List (Nat × List Cond × Summary))
  | 0 => (g.mem, [])
  | k + 1 =>
    let r := Kernel.walksTo contract fn sums fuel g c k
    match (Grid.thread g k).frames with
    | [f] => match walk contract fn sums (Valuation.entry (c k) 0 r.1 f) fuel with
      | some ps => (Ret.out contract (Valuation.entry (c k) 0 r.1 f) r.1 ps, r.2 ++ [ps])
      | none => r
    | _ => r

/-- Every path of `Kernel.walksTo` is a `walk` from some valuation, for every flag, kernel,
table, fuel, grid, contexts and number of threads. -/
theorem Kernel.walksTo_walk {contract : Bool} {fn : Func} {sums : List (Nat × Summary)}
    {fuel : Nat} {g : Grid} {c : Nat → Ctx} :
    ∀ {k : Nat} {ps : List (Nat × List Cond × Summary)},
      ps ∈ (Kernel.walksTo contract fn sums fuel g c k).2 →
        ∃ V, walk contract fn sums V fuel = some ps
  | 0, _, h => by cases h
  | k + 1, ps, h => by
    simp only [Kernel.walksTo] at h
    split at h
    · split at h
      · rename_i hw
        rcases List.mem_append.mp h with h | h
        · exact Kernel.walksTo_walk h
        · rw [List.mem_singleton] at h
          exact ⟨_, h ▸ hw⟩
      · exact Kernel.walksTo_walk h
    · exact Kernel.walksTo_walk h

/-- The walks of the threads of kernel `fn` of program `prog` at launch `L`, arguments `args`,
memory `m`, address choice `ch` and oracle `ω`, with or without `fmul contract`, of at most
`fuel` blocks each: `Kernel.walksTo` over the threads of the grid that `Grid.start` gives, empty
when the start faults. -/
def Kernel.walks (contract : Bool) (prog : Program) (fn : Func) (L : Launch) (args : List Val)
    (m : Mem) (sums : List (Nat × Summary)) (fuel : Nat) (ch : Nat → Nat)
    (ω : Nat → Nat → Nat) : List (List (Nat × List Cond × Summary)) :=
  match Grid.start prog fn L args m ch ω with
  | .ok (g, c) => (Kernel.walksTo contract fn sums fuel g c g.threads.size).2
  | .error _ => []

/-- **The walks are checked paths from the entry**: for every flag, program, kernel and table
that `coversTable` accepts, and every fuel, launch, arguments, memory, choice and oracle, the
entry check accepts the walks of the threads (`coversEntryWith contract` of `Kernel.walks`;
`walk_covers` at each). -/
theorem Kernel.walks_covers {contract : Bool} {prog : Program} {fn : Func}
    {sums : List (Nat × Summary)} (ht : coversTable contract prog fn sums = true) (fuel : Nat)
    (L : Launch) (args : List Val) (m : Mem) (ch : Nat → Nat) (ω : Nat → Nat → Nat) :
    coversEntryWith contract prog fn (Kernel.walks contract prog fn L args m sums fuel ch ω) =
      true := by
  unfold coversEntryWith coversEntryAt
  rw [List.all_eq_true]
  intro ps hps
  unfold Kernel.walks at hps
  split at hps
  · obtain ⟨V, hw⟩ := Kernel.walksTo_walk hps
    obtain ⟨hh, hp⟩ := walk_covers ht hw
    simp only [hh, decide_true, hp, Bool.and_self]
  · cases hps

end MojoProof.Sym
