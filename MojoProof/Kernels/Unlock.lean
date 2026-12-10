import MojoProof.Sem.SkelStep
import MojoProof.Kernels.Safe

/-!
# A kernel safe with read-only blocks is safe with them writable

`Mem.unlock B m` is memory `m` with each block at a number of the list `B` writable (its
`readOnly` flag `false`, `Block.unlockAt`), every other block and every other field kept. For
every program, kernel, launch, arguments, admission and observation `obs`, every memory `m`
whose `next` is above every number of `B`, and every map `f` with
`obs (M.unlock B) = (obs M).map f` at every memory `M`:

- `Kernel.Safe.unlock`: if the kernel is safe (`Kernel.Safe`) on `m` for `obs`, it is safe on
  `m.unlock B` for `obs`;
- `Kernel.Safe.unlock_blocks`: the same at the observation of the blocks,
  `fun m => some m.blocks` (`f` maps `Block.unlockAt` over the blocks);
- `Kernel.Sound.unlock`: `Kernel.Sound` on `m` at a relation `R` with `R y → R (f y)` gives
  `Kernel.Sound` on `m.unlock B` at `R`.

The proof is one simulation (`Grid.lockstep_unlock`, a `Grid.Lockstep` of the contexts with
themselves): a grid `g` that is safe (`Grid.Safe`), with every number of `B` below its `next`, and
`g.unlock B`. The flag is read only by a store (`Mem.write` faults on a read-only block): a step of
a thread of `g`, which does not fault, takes the same step on `g.unlock B`, its memory unlocked
(`Grid.advance_unlock`, from `Grid.advance_agree`, whose memories agree with one-way read-only
flags, `Block.Agree.readOnly`); a collective call reads only the blocks' shape
(`Grid.fire_unlock`); the pending accesses read only the shape. The start reads the caller's memory
at `next`, which blocks exist, their sizes, pointer bytes and address spaces, and the shape, none
of which unlocking changes, and allocates at `next` on, above `B` (`Grid.start_unlock`). The
contexts are the same, so the start's grids are related and the theorems follow from
`Grid.Lockstep.sound` (safety, race freedom, kept promises, progress, termination) and, for the
observation, from each reachable grid of `g.unlock B` being some reachable grid of `g` unlocked.

What is not said: anything of a kernel that is not safe on `m`. A store to a block of `B` faults
on `m` and not on `m.unlock B`, so the converse fails.
-/

namespace MojoProof.Sem

open MojoProof.LLVM Relation

/-- Block `k` at number `c`: writable if `B` has `c`, as it is otherwise. -/
def Block.unlockAt (B : List Nat) (c : Nat) (k : Block) : Block :=
  { k with readOnly := k.readOnly && !B.contains c }

/-- Memory `m` with its blocks at the numbers of `B` writable (`Block.unlockAt`). -/
def Mem.unlock (B : List Nat) (m : Mem) : Mem :=
  { m with blocks := fun c => (m.blocks c).map (Block.unlockAt B c) }

/-- Grid `g` with its memory's blocks at the numbers of `B` writable (`Mem.unlock`). -/
def Grid.unlock (B : List Nat) (g : Grid) : Grid := { g with mem := g.mem.unlock B }

/-- A change of memory that sets no block at a number of `B`. -/
def Mem.Op.NotIn (B : List Nat) : Mem.Op → Prop
  | .set b _ => B.contains b = false
  | _ => True

/-- The unlocked memory's blocks are the memory's, each unlocked at its number. -/
theorem Mem.unlock_blocks (B : List Nat) (m : Mem) (c : Nat) :
    (m.unlock B).blocks c = (m.blocks c).map (Block.unlockAt B c) := rfl

/-- A block at a number `B` does not have is kept. -/
theorem Block.unlockAt_of_not {B : List Nat} {c : Nat} (h : B.contains c = false) (k : Block) :
    k.unlockAt B c = k := by
  cases k
  simp only [Block.unlockAt, h, Bool.not_false, Bool.and_true]

/-- Unlocking keeps every block's shape: the memory and its unlocked copy have the same shape
(`Mem.SameShape`) at every set of numbers. -/
theorem Mem.sameShape_unlock (B : List Nat) (m : Mem) {S : Nat → Prop} :
    m.SameShape S (m.unlock B) := fun b _ => by
  show (m.blocks b).map Block.shape = ((m.blocks b).map (Block.unlockAt B b)).map Block.shape
  cases m.blocks b <;> rfl

/-- A memory agrees (`Mem.Agree`) with its unlocked copy, for every thread, set of numbers and
list of events: the same `next`, and at every number no block in both or blocks of one shape,
owner, liveness and bytes, the copy's read-only only if the memory's is. -/
theorem Mem.agree_unlock (B : List Nat) (m : Mem) {w : Who} {S : Nat → Prop} {P : List Event} :
    m.Agree w S P (m.unlock B) :=
  ⟨rfl, fun b _ => by
    show Option.Rel _ (m.blocks b) ((m.blocks b).map (Block.unlockAt B b))
    cases m.blocks b with
    | none => exact .none
    | some x =>
      exact .some ⟨rfl, fun h => by simp only [Block.unlockAt, Bool.and_eq_true] at h; exact h.1,
        rfl, fun _ => rfl, fun _ _ _ => rfl⟩⟩

/-- A thread's pending accesses on the unlocked memory are those on the memory: they read only
the blocks' shape (`Thread.pending_shape`). -/
theorem Thread.pending_unlock (B : List Nat) (c : Ctx) (t : Thread) (m : Mem) :
    t.pending c (m.unlock B) = t.pending c m :=
  Thread.pending_shape (S := fun _ => True) (Mem.sameShape_unlock B m)
    fun _ _ => ⟨trivial, fun _ v _ => Val.namesIn_top v, fun _ _ _ => trivial⟩

/-- **A collective call commutes with unlocking**, for every list `B`, launch, contexts, grid and
thread number: it reads the memory only at the blocks' shape (`resumeAll_shape`) and logs. -/
theorem Grid.fire_unlock (B : List Nat) (L : Launch) (c : Nat → Ctx) (g : Grid) (n : Nat) :
    (g.unlock B).fire L c n = (g.fire L c n).map (Option.map (Grid.unlock B)) := by
  have hr : ∀ l ts ns v, resumeAll l (g.mem.unlock B) ts ns v = resumeAll l g.mem ts ns v :=
    fun _ ts _ _ => (resumeAll_shape (S := fun _ => True) (Mem.sameShape_unlock B g.mem) ts
      fun _ _ x _ => Val.namesIn_top x).symm
  unfold Grid.fire
  cases hn : g.threads[n]? with
  | none => simp [Grid.unlock, hn, pure, Except.pure, Except.map]
  | some st =>
    cases st with
    | run t => simp [Grid.unlock, hn, pure, Except.pure, Except.map]
    | done => simp [Grid.unlock, hn, pure, Except.pure, Except.map]
    | wait t i args r =>
      cases h : g.fire L c n <;>
      · unfold Grid.fire at h
        simp only [hn] at h
        simp only [Grid.unlock, hn, hr, bind, Except.bind, pure, Except.pure]
        repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
        all_goals cases h
        all_goals simp only [Except.map, Option.map_some, Option.map_none, ↓reduceIte, *]
        all_goals rfl

/-- **A thread's step commutes with unlocking**, for every list `B` of numbers below the grid's
`next`, contexts, grid and thread number: if `n`'s step from `g` does not fault, its step from
`g.unlock B` gives the same result unlocked. Its changes of memory set blocks only at fresh
numbers (`Mem.Op.At`), from `next` on, and the unlocked memory agrees with `g`'s for it
(`Mem.agree_unlock`, `Grid.advance_agree`). -/
theorem Grid.advance_unlock {B : List Nat} {c : Nat → Ctx} {g : Grid}
    (hB : ∀ b ∈ B, b < g.mem.next) {n : Nat} {r : Option Grid} (h : g.advance c n = .ok r) :
    (g.unlock B).advance c n = .ok (r.map (Grid.unlock B)) := by
  cases r with
  | none =>
    unfold Grid.advance at h ⊢
    have e : (g.unlock B).threads = g.threads := rfl
    rw [e]
    split
    next t ht =>
      exfalso
      rw [ht] at h
      simp only [bind, Except.bind] at h
      split at h
      · cases h
      · split at h <;> cases h
    next => rfl
  | some g' =>
    obtain ⟨t, -, -, ht, -, -, -⟩ := Grid.advance_set h
    obtain ⟨s, ops, hops, rfl, h₂⟩ := Grid.advance_agree (S := fun _ => True)
      (m₂ := g.mem.unlock B) ht
      (fun _ _ => ⟨trivial, fun _ v _ => Val.namesIn_top v, fun _ _ _ => trivial⟩) trivial
      (Mem.agree_unlock B g.mem) h
    have hN : ∀ o ∈ ops, o.NotIn B := by
      intro o ho
      have hA := hops o ho
      cases o with
      | set b x =>
        simp only [Mem.Op.At] at hA
        obtain ⟨hb, -⟩ := hA
        show B.contains b = false
        rcases hc : B.contains b
        · rfl
        · have := hB b (by simpa using hc)
          simp only [Mem.fresh] at hb
          omega
      | _ => trivial
    -- unlocking commutes with setting a block, so with a change that sets none of `B`'s, and
    -- with a run of such changes
    have hset : ∀ (m : Mem) (b : Nat) (k : Block),
        (m.set b k).unlock B = (m.unlock B).set b (k.unlockAt B b) := by
      intro m b k
      simp only [Mem.unlock, Mem.set]
      congr 1
      funext c
      by_cases hc : c = b
      · subst hc
        simp
      · simp [hc]
    have happ : ∀ (m : Mem) (o : Mem.Op), o.NotIn B → (m.unlock B).apply o = (m.apply o).unlock B
    | m, .put b o bs, _ => by
      simp only [Mem.apply]
      rw [Mem.unlock_blocks]
      rcases m.blocks b with _ | x
      · rfl
      · dsimp only [Option.map]
        rw [hset]
        rfl
    | m, .set b x, hb => by
      simp only [Mem.apply, hset, Block.unlockAt_of_not hb]
    | m, .live b v, _ => by
      simp only [Mem.apply, Mem.setLive, Mem.unlock_blocks]
      rcases m.blocks b with _ | x
      · rfl
      · dsimp only [Option.map]
        rw [hset]
        rfl
    | _, .log _, _ => rfl
    have hrun : ∀ (ops : List Mem.Op) (m : Mem), (∀ o ∈ ops, o.NotIn B) →
        (m.unlock B).run ops = (m.run ops).unlock B := by
      intro ops
      induction ops with
      | nil => intro _ _; rfl
      | cons o ops ih =>
        intro m h
        show ((m.unlock B).apply o).run ops = ((m.apply o).run ops).unlock B
        rw [happ m o (h o List.mem_cons_self)]
        exact ih _ fun o' ho' => h o' (List.mem_cons_of_mem _ ho')
    rw [h₂ (g.unlock B) ht rfl, hrun _ _ hN]
    rfl

/-- The simulation: `g₂` is `g₁` unlocked at `B`, every number of `B` is below `g₁`'s `next`,
and `g₁` is safe (`Grid.Safe`). -/
def Grid.UnlockRel (L : Launch) (c : Nat → Ctx) (B : List Nat) (g₁ g₂ : Grid) : Prop :=
  g₂ = g₁.unlock B ∧ (∀ b ∈ B, b < g₁.mem.next) ∧ Grid.Safe L c g₁

/-- **The simulation is a lockstep bisimulation** (`Grid.Lockstep`) of the contexts with
themselves, for every launch, contexts and list `B`: the safe grid's steps do not fault, and are
the copy's unlocked (`Grid.advance_unlock`, `Grid.fire_unlock`); a step keeps `next`
(`Grid.advance_keeps`, `Grid.fire_blocks`) and safety; done and the trace read no flag, and a race
is enabled together (`Grid.raceEnabled_iff`: the pending accesses and the calls that complete are
the same). -/
theorem Grid.lockstep_unlock (L : Launch) (c : Nat → Ctx) (B : List Nat) :
    Grid.Lockstep L c c (Grid.UnlockRel L c B) where
  advance := by
    rintro g₁ _ ⟨rfl, hB, hs⟩ n
    have hf : ¬ MojoProof.Core.Faults sig (g₁, L, c) := hs g₁ .refl
    cases ha : g₁.advance c n with
    | error e => exact absurd (Grid.faults_iff.2 ⟨n, e, .inl ha⟩) hf
    | ok r =>
      rw [Grid.advance_unlock hB ha]
      cases r with
      | none => trivial
      | some g' =>
        exact ⟨rfl, fun b hb => by rw [(Grid.advance_keeps ha).next]; exact hB b hb,
          fun x hx => hs x (.head ⟨n, .inl ha⟩ hx)⟩
  fire := by
    rintro g₁ _ ⟨rfl, hB, hs⟩ n
    have hf : ¬ MojoProof.Core.Faults sig (g₁, L, c) := hs g₁ .refl
    rw [Grid.fire_unlock]
    cases ha : g₁.fire L c n with
    | error e => exact absurd (Grid.faults_iff.2 ⟨n, e, .inr ha⟩) hf
    | ok r =>
      cases r with
      | none => trivial
      | some g' =>
        exact ⟨rfl, fun b hb => by rw [(Grid.fire_blocks ha).2]; exact hB b hb,
          fun x hx => hs x (.head ⟨n, .inr ha⟩ hx)⟩
  done := by
    rintro g₁ _ ⟨rfl, -, -⟩
    exact .rfl
  trace := by
    rintro g₁ _ ⟨rfl, -, -⟩
    rfl
  race := by
    rintro g₁ _ ⟨rfl, -, -⟩
    rw [Grid.raceEnabled_iff, Grid.raceEnabled_iff]
    constructor
    · rintro (⟨n, t, ht, hr⟩ | ⟨n, g', hf, hr⟩)
      · refine .inl ⟨n, t, ht, ?_⟩
        show MojoProof.Core.racy sig ((t.pending (c n) (g₁.mem.unlock B) ++ g₁.mem.trace).map
          (Event.toCore L)).reverse = true
        rw [Thread.pending_unlock]
        exact hr
      · exact .inr ⟨n, g'.unlock B, by rw [Grid.fire_unlock, hf]; rfl, hr⟩
    · rintro (⟨n, t, ht, hr⟩ | ⟨n, g', hf, hr⟩)
      · refine .inl ⟨n, t, ht, ?_⟩
        have hr' : MojoProof.Core.racy sig ((t.pending (c n) (g₁.mem.unlock B) ++
            g₁.mem.trace).map (Event.toCore L)).reverse = true := hr
        rw [Thread.pending_unlock] at hr'
        exact hr'
      · rw [Grid.fire_unlock] at hf
        cases e : g₁.fire L c n with
        | error => rw [e] at hf; cases hf
        | ok o =>
          cases o with
          | none => rw [e] at hf; cases hf
          | some g'' => exact .inr ⟨n, g'', e, hr⟩

/-- **A sound grid's unlocked copy is sound**, for every launch, contexts, grid `g`, list `B` of
numbers below `g`'s `next`, observation `obs`, relation `R` and map `f` with
`obs (M.unlock B) = (obs M).map f` at every memory and `R y → R (f y)`: `Grid.Sound` of `g` at
`obs` and `R` gives it of `g.unlock B`. Every field but the observation's moves across the
simulation (`Grid.Lockstep.sound` at the observation `some ()`); each reachable grid of
`g.unlock B` is a reachable grid of `g` unlocked, whose observation is `f` of `g`'s. -/
theorem Grid.Sound.unlock {L : Launch} {c : Nat → Ctx} {g : Grid} {B : List Nat}
    (hB : ∀ b ∈ B, b < g.mem.next) {β : Type} {obs : Mem → Option β} {R : β → Prop}
    {f : β → β} (hO : ∀ M : Mem, obs (M.unlock B) = (obs M).map f) (hR : ∀ y, R y → R (f y))
    (hs : Grid.Sound L c g obs R) : Grid.Sound L c (g.unlock B) obs R := by
  have hS := Grid.lockstep_unlock L c B
  have e : Grid.UnlockRel L c B g (g.unlock B) := ⟨rfl, hB, hs.safe⟩
  have h₀ := hS.sound e (obs := fun _ => some ()) (R := fun _ => True) (fun _ _ => rfl)
    { safe := hs.safe, raceFree := hs.raceFree, kept := hs.kept, progress := hs.progress,
      terminates := hs.terminates, determinate := fun _ _ _ _ _ _ => rfl,
      post := fun _ _ _ => ⟨(), rfl, trivial⟩ }
  refine { h₀ with determinate := ?_, post := ?_ }
  · intro x x' hx hx' hd hd'
    obtain ⟨y, hy, hxy⟩ := hS.symm.reach e hx
    obtain ⟨y', hy', hxy'⟩ := hS.symm.reach e hx'
    have hdy := (hS.done hxy).2 hd
    have hdy' := (hS.done hxy').2 hd'
    obtain ⟨rfl, -, -⟩ := hxy
    obtain ⟨rfl, -, -⟩ := hxy'
    show obs (y.mem.unlock B) = obs (y'.mem.unlock B)
    rw [hO, hO, hs.determinate y y' hy hy' hdy hdy']
  · intro x hx hd
    obtain ⟨y, hy, hxy⟩ := hS.symm.reach e hx
    have hdy := (hS.done hxy).2 hd
    obtain ⟨rfl, -, -⟩ := hxy
    obtain ⟨v, hv, hRv⟩ := hs.post y hy hdy
    refine ⟨f v, ?_, hR v hRv⟩
    show obs (y.mem.unlock B) = some (f v)
    rw [hO, hv]
    rfl

/-! ## The start -/

/-- The start's check of the caller's memory passes on the unlocked memory as on the memory: it
reads `next`, which blocks exist, their sizes and their pointer bytes. -/
theorem Mem.checkClosed_unlock (B : List Nat) (m : Mem) (vs : List Val) :
    (m.unlock B).checkClosed vs = m.checkClosed vs := by
  have hn : (m.unlock B).namesBelow vs = m.namesBelow vs := by
    unfold Mem.namesBelow
    congr 2
    funext c
    simp only [Mem.unlock_blocks]
    cases m.blocks c <;> rfl
  have h0 : ((m.unlock B).blocks 0).isSome = (m.blocks 0).isSome := by
    simp only [Mem.unlock_blocks]
    cases m.blocks 0 <;> rfl
  unfold Mem.checkClosed
  simp only [h0, hn]
  rfl

/-- The start's check of the arguments passes on the unlocked memory as on the memory: it reads
the blocks' address spaces. -/
theorem _root_.MojoProof.LLVM.Func.checkArgs_unlock (B : List Nat) (m : Mem) (l : Layout)
    (fn : Func) (args : List Val) : fn.checkArgs l (m.unlock B) args = fn.checkArgs l m args :=
  Func.checkArgs_eq (fun b => by
    simp only [Mem.unlock_blocks]
    cases m.blocks b <;> rfl) args

/-- Allocating on the unlocked memory at `next` is allocating on the memory and unlocking, the new
block writable if `B` has `next`. -/
theorem Mem.unlock_alloc (B : List Nat) (m : Mem) (l : Layout) (space size align : Nat)
    (live readOnly : Bool) (owner : Owner) (addr gaddr : Nat) (init : List MemByte) :
    (m.alloc l space size align live readOnly owner addr gaddr init).1.unlock B =
      ((m.unlock B).alloc l space size align live (readOnly && !B.contains m.next) owner addr
        gaddr init).1 := by
  simp only [Mem.alloc, Mem.unlock, Mem.set]
  congr 1
  funext c
  by_cases hc : c = m.next
  · subst hc
    simp [Block.unlockAt]
  · simp [hc]

/-- The relation of the start's memories: the second is the first unlocked at `B`, whose numbers
are below the first's `next`, and the other results are equal. -/
abbrev Mem.UnlockRel (B : List Nat) {α : Type} (r₁ r₂ : Mem × α) : Prop :=
  r₂.1 = r₁.1.unlock B ∧ (∀ b ∈ B, b < r₁.1.next) ∧ r₁.2 = r₂.2

/-- An allocation at `next` on a memory and on its unlocked copy, `B` below `next`, gives one
fault, or memories related by `Mem.UnlockRel` and one block number. -/
theorem Mem.allocNext_unlock {B : List Nat} {m : Mem} (hB : ∀ b ∈ B, b < m.next) (l : Layout)
    (space size align : Nat) (live readOnly : Bool) (owner : Owner) (addr gaddr : Nat)
    (init : List MemByte) :
    Except.Rel (Mem.UnlockRel B)
      (m.allocNext l space size align live readOnly owner addr gaddr init)
      ((m.unlock B).allocNext l space size align live readOnly owner addr gaddr init) := by
  have hn : B.contains m.next = false := by
    rcases hc : B.contains m.next
    · rfl
    · exact absurd (hB _ (by simpa using hc)) (Nat.lt_irrefl _)
  have hs : ((m.unlock B).blocks (m.unlock B).next).isSome = (m.blocks m.next).isSome := by
    show ((m.blocks m.next).map _).isSome = _
    cases m.blocks m.next <;> rfl
  unfold Mem.allocNext
  rw [hs]
  refine Except.Rel.ite (fun _ => .error _) (fun _ => .ok ⟨?_, fun b hb => ?_, rfl⟩)
  · have := Mem.unlock_alloc B m l space size align live readOnly owner addr gaddr init
    rw [hn, Bool.not_false, Bool.and_true] at this
    exact this.symm
  · exact Nat.lt_succ_of_lt (hB b hb)

/-- `shared` on a memory and on its unlocked copy, `B` below `next`, gives one fault, or memories
related by `Mem.UnlockRel` and one table of the shared globals' pointers. -/
theorem shared_unlock {B : List Nat} {m : Mem} (hB : ∀ b ∈ B, b < m.next) (l : Layout)
    (gs : List Global) (dyn c : Nat) (ch : Nat → Nat) :
    Except.Rel (Mem.UnlockRel B) (shared l gs dyn c ch m) (shared l gs dyn c ch (m.unlock B)) := by
  unfold shared
  dsimp only
  refine Except.Rel.bind (Mem.allocNext_unlock hB ..) fun x y hxy => ?_
  obtain ⟨a₁, d⟩ := x
  obtain ⟨a₂, d'⟩ := y
  obtain ⟨h₁, ha, h₂⟩ := hxy
  dsimp only at h₁ h₂ ha
  subst h₁ h₂
  dsimp only
  refine Except.Rel.foldlM (fun gi _ x y hxy => ?_) ⟨rfl, ha, rfl⟩
  obtain ⟨g, i⟩ := gi
  obtain ⟨a₁, acc⟩ := x
  obtain ⟨a₂, acc'⟩ := y
  obtain ⟨h₁, ha, h₂⟩ := hxy
  dsimp only at h₁ h₂ ha
  subst h₁ h₂
  dsimp only
  repeat' split
  all_goals first
    | exact .error _
    | exact .ok ⟨rfl, ha, rfl⟩
    | exact Except.Rel.bind (Mem.allocNext_unlock ha ..) fun x y hxy => by
        obtain ⟨x₁, b⟩ := x
        obtain ⟨x₂, b'⟩ := y
        obtain ⟨hx, hx', hb⟩ := hxy
        dsimp only at hx hx' hb
        subst hx hb
        exact .ok ⟨rfl, hx', rfl⟩

/-- `launchArgs` on a memory and on its unlocked copy, `B` below `next`, gives one fault, or
memories related by `Mem.UnlockRel` and one list of arguments: it reads the memory through
`withAttrs` (the shape) and allocates at `next`. -/
theorem launchArgs_unlock {B : List Nat} {m : Mem} (hB : ∀ b ∈ B, b < m.next) (l : Layout)
    (n : Nat) (fn : Func) (args : List Val) (ch : Nat → Nat) :
    Except.Rel (Mem.UnlockRel B) (launchArgs l m n fn args ch)
      (launchArgs l (m.unlock B) n fn args ch) := by
  unfold launchArgs
  split
  swap
  · exact .error _
  refine Except.Rel.foldlM (fun pvi _ x y hxy => ?_) ⟨rfl, hB, rfl⟩
  obtain ⟨⟨p, v⟩, i⟩ := pvi
  obtain ⟨a₁, acc⟩ := x
  obtain ⟨a₂, acc'⟩ := y
  obtain ⟨h₁, ha, h₂⟩ := hxy
  dsimp only at h₁ h₂ ha
  subst h₁ h₂
  dsimp only
  rw [← withAttrs_shape (Mem.sameShape_unlock B a₁ (S := fun _ => True)) (Val.namesIn_top v)]
  repeat' split
  all_goals first
    | exact .error _
    | exact Except.Rel.bind (.refl (fun _ => rfl) _) fun _ _ e => by
        subst e
        exact .ok ⟨rfl, ha, rfl⟩
    | exact Except.Rel.bind (Mem.allocNext_unlock ha ..) fun x y hxy => by
        obtain ⟨x₁, b⟩ := x
        obtain ⟨x₂, b'⟩ := y
        obtain ⟨hx, hx', hb⟩ := hxy
        dsimp only at hx hx' hb
        subst hx hb
        exact .ok ⟨rfl, hx', rfl⟩

/-- **The start on the unlocked memory**, for every list `B` of numbers below the caller's
memory's `next`, program, kernel, launch, arguments, address choice and oracle: the starts on
`m` and on `m.unlock B` give one fault, or the grid on `m` with every number of `B` below its
`next`, the grid on `m.unlock B` that grid unlocked, and the same contexts. -/
theorem Grid.start_unlock {B : List Nat} {m : Mem} (hB : ∀ b ∈ B, b < m.next) (prog : Program)
    (fn : Func) (L : Launch) (args : List Val) (ch : Nat → Nat) (ω : Nat → Nat → Nat) :
    Except.Rel (fun r₁ r₂ : Grid × (Nat → Ctx) =>
        r₂.1 = r₁.1.unlock B ∧ (∀ b ∈ B, b < r₁.1.mem.next) ∧ r₂.2 = r₁.2)
      (Grid.start prog fn L args m ch ω) (Grid.start prog fn L args (m.unlock B) ch ω) := by
  unfold Grid.start
  dsimp only
  cases prog.entry fn.name
  · exact .error _
  rename_i fn
  dsimp only
  refine Except.Rel.bind_eq _ fun _ _ => ?_
  refine Except.Rel.bind_eq _ fun _ _ => ?_
  rw [Mem.checkClosed_unlock]
  refine Except.Rel.bind_eq _ fun _ _ => ?_
  rw [Func.checkArgs_unlock]
  refine Except.Rel.bind_eq _ fun _ _ => ?_
  refine Except.Rel.bind_eq _ fun _ _ => ?_
  refine Except.Rel.bind (R := Mem.UnlockRel B) ?_ fun x y hxy => ?_
  · refine Except.Rel.foldlM (fun b _ x y hxy => ?_) ⟨rfl, hB, rfl⟩
    obtain ⟨a₁, acc⟩ := x
    obtain ⟨a₂, acc'⟩ := y
    obtain ⟨h₁, ha, h₂⟩ := hxy
    dsimp only at h₁ h₂ ha
    subst h₁ h₂
    dsimp only
    exact Except.Rel.bind (shared_unlock ha ..) fun x y hxy => by
      obtain ⟨x₁, t⟩ := x
      obtain ⟨x₂, t'⟩ := y
      obtain ⟨hx, hx', ht⟩ := hxy
      dsimp only at hx hx' ht
      subst hx ht
      exact .ok ⟨rfl, hx', rfl⟩
  obtain ⟨a₁, tabs⟩ := x
  obtain ⟨a₂, tabs'⟩ := y
  obtain ⟨h₁, ha, h₂⟩ := hxy
  dsimp only at h₁ h₂ ha
  subst h₁ h₂
  dsimp only
  refine Except.Rel.bind (R := Mem.UnlockRel B) ?_ fun x y hxy => ?_
  · refine Except.Rel.foldlM (fun k _ x y hxy => ?_) ⟨rfl, ha, rfl⟩
    obtain ⟨a₁, ts⟩ := x
    obtain ⟨a₂, ts'⟩ := y
    obtain ⟨h₁, ha, h₂⟩ := hxy
    dsimp only at h₁ h₂ ha
    subst h₁ h₂
    dsimp only
    refine Except.Rel.bind (launchArgs_unlock ha ..) fun x y hxy => ?_
    obtain ⟨x₁, vs⟩ := x
    obtain ⟨x₂, vs'⟩ := y
    obtain ⟨hx, hx', hv⟩ := hxy
    dsimp only at hx hx' hv
    subst hx hv
    dsimp only
    exact Except.Rel.bind (.refl (fun _ => rfl) _) fun _ _ e => by
      subst e
      exact .ok ⟨rfl, hx', rfl⟩
  obtain ⟨a₁, ts⟩ := x
  obtain ⟨a₂, ts'⟩ := y
  obtain ⟨h₁, ha, h₂⟩ := hxy
  dsimp only at h₁ h₂ ha
  subst h₁ h₂
  exact .ok ⟨rfl, ha, rfl⟩

/-! ## The kernel theorems -/

/-- **A sound kernel is sound with read-only blocks writable**, for every program, kernel,
launch, arguments, memory `m`, list `B` of numbers below `m`'s `next`, admission, observation
`obs`, relation `R` and map `f` with `obs (M.unlock B) = (obs M).map f` at every memory `M` and
`R y → R (f y)`: `Kernel.Sound` on `m` gives `Kernel.Sound` on `m.unlock B`. At each admitted
choice the starts are related (`Grid.start_unlock`) and the grid's soundness moves to its
unlocked copy (`Grid.Sound.unlock`). -/
theorem Kernel.Sound.unlock {β : Type} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {obs : Mem → Option β} {R : β → Prop} {B : List Nat} (hB : ∀ b ∈ B, b < m.next) {f : β → β}
    (hO : ∀ M : Mem, obs (M.unlock B) = (obs M).map f) (hR : ∀ y, R y → R (f y))
    (h : Kernel.Sound prog fn L args m adm obs R) :
    Kernel.Sound prog fn L args (m.unlock B) adm obs R := fun ch ω ha => by
  obtain ⟨g, c, hs, hg⟩ := h ch ω ha
  have hr := Grid.start_unlock hB prog fn L args ch ω
  rw [hs] at hr
  generalize Grid.start prog fn L args (m.unlock B) ch ω = r at hr ⊢
  cases hr with
  | @ok a b hab =>
    obtain ⟨g', c'⟩ := b
    obtain ⟨h₁, hn, h₂⟩ := hab
    dsimp only at h₁ hn h₂
    subst h₁ h₂
    exact ⟨_, _, rfl, hg.unlock hn hO hR⟩

/-- **A safe kernel is safe with read-only blocks writable**, for every program, kernel, launch,
arguments, memory `m`, list `B` of numbers below `m`'s `next`, admission, observation `obs` and
map `f` with `obs (M.unlock B) = (obs M).map f` at every memory `M`: `Kernel.Safe` on `m` gives
`Kernel.Safe` on `m.unlock B`, the memory with its blocks at the numbers of `B` writable. -/
theorem Kernel.Safe.unlock {β : Type} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {obs : Mem → Option β} {B : List Nat} (hB : ∀ b ∈ B, b < m.next) {f : β → β}
    (hO : ∀ M : Mem, obs (M.unlock B) = (obs M).map f)
    (h : Kernel.Safe prog fn L args m adm obs) : Kernel.Safe prog fn L args (m.unlock B) adm obs :=
  Kernel.Sound.unlock hB hO (fun _ _ => trivial) h

/-- **`Kernel.Safe.unlock` at the observation of the blocks** (`fun m => some m.blocks`, which
`mojo_safe` and the footprint theorems state), for every program, kernel, launch, arguments,
memory `m`, list `B` of numbers below `m`'s `next` and admission: the unlocked memory's blocks
are the memory's with `Block.unlockAt` at each number. -/
theorem Kernel.Safe.unlock_blocks {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} {B : List Nat}
    (hB : ∀ b ∈ B, b < m.next) (h : Kernel.Safe prog fn L args m adm fun m => some m.blocks) :
    Kernel.Safe prog fn L args (m.unlock B) adm fun m => some m.blocks :=
  Kernel.Safe.unlock hB (f := fun bs c => (bs c).map (Block.unlockAt B c)) (fun _ => rfl) h

end MojoProof.Sem
