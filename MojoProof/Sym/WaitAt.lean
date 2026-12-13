import MojoProof.Sym.WaitVia

/-!
# The memory at a thread's wait, as a function

A thread's run to a collective call is determined (`ToWait.det`, MojoProof/Sym/SegTrace.lean):
its status and memory there are functions of the thread and the memory it starts on.

* `nextWait`: that status and memory, by choice of the only pair when there is one;
  `nextWait_eq`: it is the pair of every run to a call.
* `waitAt`: the memory at the thread's wait after deliveries `ds`, from wait to wait, the thread
  resumed with each delivery on its memory.
* `RunsVia.waitAt`: in every run through waits `ws₁` and then a wait of predicate `P`, `P` holds
  at `waitAt` of `ws₁`'s deliveries. So a run lemma can name the memory at a wait that its proof
  chooses (`RunsVia.pin`), and `WarpRun.of_waits`'s memories, one function of phase and lane, can
  be its lanes' `waitAt`s.
* `Steps.keeps`, `ToWait.keeps`: a thread's steps keep every block and `next` (`Mem.Keeps`); so
  `RunsVia.waitAt_keeps`: `waitAt` has every property that `Mem.Keeps` carries and the deliveries'
  memories have, and `RunsVia.waitAt_next`: it has the `next` of the start memory and the
  deliveries' memories when they share it.
* `Steps.buffer`: a thread's steps keep a buffer (`Mem.Buffer`) that none of its frames
  allocated (each step by `step_changes` and `step_allocas`).
* `Steps.readOnly`: they keep a read-only block that the thread does not own and none of its
  frames allocated as it is, bytes included: a store checks that its block is writable
  (`Mem.store_readOnly`), a lifetime marker changes a block the thread owns
  (`intrinsic_readOnly`), an `alloca` a number with no block (`Mem.alloc_some_blocks`); each
  statement and step by `exec_readOnly` and `step_readOnly`.
* `Runs.det`: a thread's run to its end is determined too; `endAt`: the memory at the thread's
  end after deliveries `ds`, from wait to wait as `waitAt`, then the only end memory there is.
  `RunsVia.endAt`: every run through waits `ws` ends on `endAt` of their deliveries, which has
  the run's final predicate, so a run lemma's final predicate can be one memory, the form of
  `WarpRun.of_waits`'s; `RunsVia.endAt_keeps`, `RunsVia.endAt_next`: as at a wait (`Runs.keeps`).

For every program, context, thread, memory and deliveries.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- The status and memory at which thread `t` of context `c`, from memory `m`, reaches its next
collective call (`ToWait`): the only such pair (`ToWait.det`) if there is one, otherwise any. -/
noncomputable def nextWait (c : Ctx) (t : Thread) (m : Mem) : Status × Mem :=
  @Classical.epsilon _ ⟨(.done, {})⟩ fun p => ToWait c t m p.1 p.2

/-- For every context `c`, thread `t`, memories `m`, `m'` and status `s`: if `t` runs from `m` to
a collective call at status `s` on `m'`, then `nextWait c t m` is `(s, m')` (`ToWait.det`). -/
theorem nextWait_eq {c : Ctx} {t : Thread} {m m' : Mem} {s : Status} (h : ToWait c t m s m') :
    nextWait c t m = (s, m') := by
  have hs := Classical.epsilon_spec (p := fun p : Status × Mem => ToWait c t m p.1 p.2) ⟨(s, m'), h⟩
  obtain ⟨e₁, e₂⟩ := ToWait.det hs h
  exact Prod.ext e₁ e₂

/-- The memory at thread `t`'s wait after the deliveries `ds` of its earlier waits, from memory
`m`: with no delivery, the memory at its next collective call (`nextWait`); with a delivery `d`
first, the memory at the wait after the others from the waiting thread resumed with `d`'s value
(`Thread.resume`) on `d`'s memory. -/
noncomputable def waitAt (c : Ctx) : List (Option Val × Mem) → Thread → Mem → Mem
  | [], t, m => (nextWait c t m).2
  | d :: ds, t, m => match (nextWait c t m).1 with
    | .wait u _ _ _ => waitAt c ds (u.resume d.1) d.2
    | _ => m

/-- **The memory at a run's wait is `waitAt`'s.** For every context `c`, final predicate `Q`,
predicate `P`, delivery `d`, waits `ws₁` and `ws₂`, thread `t` and memory `m`: if `t` runs from
`m` through `ws₁` and then a wait of `P` (`RunsVia`), `P` holds at that wait with the memory
`waitAt c (ws₁.map (·.2)) t m`. By induction on `ws₁`, each run to a call being `nextWait`'s
(`nextWait_eq`). -/
theorem RunsVia.waitAt {c : Ctx} {Q : Mem → Prop} {P : Thread → Intrinsic → List Val → Mem → Prop}
    {d : Option Val × Mem}
    {ws₂ : List ((Thread → Intrinsic → List Val → Mem → Prop) × (Option Val × Mem))} :
    ∀ (ws₁ : List ((Thread → Intrinsic → List Val → Mem → Prop) × (Option Val × Mem)))
      {t : Thread} {m : Mem}, RunsVia c Q (ws₁ ++ (P, d) :: ws₂) t m →
      ∃ u i xs, P u i xs (MojoProof.Sym.waitAt c (ws₁.map (·.2)) t m)
  | [], t, m, h => by
    obtain ⟨u, i, xs, e, m₁, hT, hP, -⟩ := h
    refine ⟨u, i, xs, ?_⟩
    simp only [List.map_nil, MojoProof.Sym.waitAt, nextWait_eq hT]
    exact hP
  | (_, d') :: ws₁, t, m, h => by
    obtain ⟨u, i, xs, e, m₁, hT, -, hr⟩ := h
    simp only [List.map_cons, MojoProof.Sym.waitAt, nextWait_eq hT]
    exact RunsVia.waitAt ws₁ hr

/-- **Steps keep every block and `next`**: for every context, threads and memories: steps that
continue the thread (`Steps`) keep every block of the memory with its shape, `next`, and the
numbers below `next` with no block (`Mem.Keeps`; each step by `step_keeps`). -/
theorem Steps.keeps {c : Ctx} {t t' : Thread} {m m' : Mem} (h : Steps c t m t' m') :
    m.Keeps m' := by
  induction h with
  | refl => exact Mem.Keeps.refl _
  | cons h₁ _ ih =>
    have e₁ := step_keeps h₁
    simp only at e₁
    exact e₁.trans ih

/-- **Steps keep a buffer that no frame allocated**: for every context `c`, steps
`Steps c t m t' m'` that continue the thread and block `cb` in no frame's allocas at `t`, if `cb`
is a buffer of `m` (`Mem.Buffer`, of `size` bytes, alignment `al`, writable exactly if `wr`), it
is one of `m'` and in no frame's allocas at `t'`. Each step changes the memory as `step_changes`
says, with `cb` outside the blocks whose liveness it may change: those its thread owns, which `cb`
is not, every thread owning it, and its frames' allocas, to which a step adds only blocks its
thread owns (`step_allocas`). -/
theorem Steps.buffer {c : Ctx} {t t' : Thread} {m m' : Mem} (h : Steps c t m t' m')
    {cb size al : Nat} {wr : Bool} :
    (∀ f ∈ t.frames, cb ∉ f.allocas) → m.Buffer cb size al wr →
      m'.Buffer cb size al wr ∧ ∀ f ∈ t'.frames, cb ∉ f.allocas := by
  induction h with
  | refl => exact fun hA hB => ⟨hB, hA⟩
  | @cons t t₁ t₂ m m₁ m₂ hs _ ih =>
    intro hA hB
    obtain ⟨blk, hblk, hsp, hlv, how, hro, hsz, ha, hga, h0, hg0⟩ := hB
    have hch : m.Changes (· ≠ cb) (fun _ => True) m₁ :=
      step_changes (L := (· ≠ cb)) (N := fun _ => True) (r := .next t₁ m₁)
        (fun b x hx ho e => by
          subst e
          rw [hblk] at hx
          cases hx
          rw [how] at ho
          cases ho)
        (fun f hf b hb e => hA f hf (e ▸ hb)) trivial hs
    obtain ⟨_, -, hold⟩ := hch.old
    obtain ⟨x', hx', hro', how', hl'⟩ := hold cb blk hblk
    obtain ⟨hlv', -⟩ := hl'.resolve_left fun e => e rfl
    have hsh : x'.shape = blk.shape := by
      have := hch.keeps.blocks cb blk hblk
      rw [hx'] at this
      simpa using this
    obtain ⟨hsp', hsz', ha', hga'⟩ : x'.space = blk.space ∧ x'.size = blk.size ∧
        x'.addr = blk.addr ∧ x'.gaddr = blk.gaddr := by
      simp only [Block.shape, Prod.mk.injEq] at hsh
      exact hsh
    have hal : ∀ f' ∈ t₁.frames, ∀ b ∈ f'.allocas,
        (∃ f ∈ t.frames, b ∈ f.allocas) ∨ m₁.Owned c.who.thread b :=
      step_allocas (r := .next t₁ m₁) hs
    refine ih (fun f hf hm => ?_) ⟨x', hx', hsp'.trans hsp, hlv'.trans hlv, how'.trans how,
      hro'.trans hro, by rw [hsz']; exact hsz, by rw [ha']; exact ha, by rw [hga']; exact hga,
      h0, by rw [hga']; exact hg0⟩
    rcases hal f hf cb hm with ⟨g, hg, hm'⟩ | ⟨y, hy, hyo⟩
    · exact hA g hg hm'
    · rw [hx'] at hy
      cases hy
      rw [how', how] at hyo
      cases hyo

/-- **A store keeps a read-only block**: for every layout, memory, thread, address space, type,
value, pointer, alignment and read-modify-write operation, a store that succeeds keeps a
read-only block `x` of `m` at its number `cb`: a store checks that its block is writable
(`Mem.store_inv`), so it stores to another block (`Mem.store_blocks`). -/
theorem Mem.store_readOnly {l : Layout} {m m' : Mem} {w : Who} {a : Nat} {t : Ty} {v : Val}
    {p : Ptr} {al : Option Nat} {op : Option RmwOp} (h : m.store l w a t v p al op = .ok m')
    {cb : Nat} {x : Sem.Block} (hx : m.blocks cb = some x) (hro : x.readOnly = true) :
    m'.blocks cb = some x := by
  obtain ⟨blk, bs, hc, hro', -, -⟩ := Mem.store_inv h
  by_cases e : p.block = cb
  · subst e
    rw [(Mem.check_block hc).1] at hx
    cases hx
    rw [hro] at hro'
    cases hro'
  · rw [Mem.store_blocks h e]
    exact hx

/-- An allocation at a number `b` with no block keeps every block of `m` at its number, for
every layout and fields of the new block. -/
theorem Mem.alloc_some_blocks {l : Layout} {m : Mem} {space size align : Nat} {live readOnly : Bool}
    {owner : Owner} {addr gaddr : Nat} {init : List MemByte} {b cb : Nat} {x : Sem.Block}
    (h : m.blocks b = none) (hx : m.blocks cb = some x) :
    (m.alloc l space size align live readOnly owner addr gaddr init (some b)).1.blocks cb =
      some x := by
  have e : cb ≠ b := by
    rintro rfl
    rw [h] at hx
    cases hx
  simp only [Mem.alloc, Mem.set, e, ite_false]
  exact hx

/-- An intrinsic that completes keeps a block that the thread `c.who.thread` does not own at its
number, for every context, scope, flags, intrinsic and arguments: only the lifetime markers change
a block, and only one the thread owns (`intrinsic`'s owner check). -/
theorem intrinsic_readOnly {c : Ctx} {s : Scope} {fm : FastMath} {i : Intrinsic}
    {args : List Val} {v : Option Val} {m' : Mem} {cb : Nat} {x : Sem.Block}
    (hx : s.mem.blocks cb = some x) (how : x.owner ≠ .thread c.who.thread)
    (h : intrinsic c s fm i args = .ok (some (v, m'))) : m'.blocks cb = some x := by
  unfold intrinsic at h
  repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
  all_goals first
    | (cases h; done)
    | (cases h; exact hx)
    | (cases h
       obtain ⟨y, hy, ho⟩ := (Option.any_eq_true _ _).1 ‹_›
       have hy' : s.mem.blocks _ = some y := hy
       refine (Mem.foldl_setLive_blocks (bs := [_]) fun hm => ?_).trans hx
       rw [List.mem_singleton] at hm
       rw [← hm, hx] at hy'
       cases hy'
       exact how (by simpa using ho))

/-- What a statement keeps: for every context, scope, step count, frame and statement, a statement
that continues keeps a read-only block `x` that the thread `c.who.thread` does not own at its
number `cb` (a store by `Mem.store_readOnly`, a lifetime marker by `intrinsic_readOnly`, an
`alloca` by `Mem.alloc_some_blocks`; a load only adds a trace event). -/
theorem exec_readOnly {c : Ctx} {s : Scope} {k : Nat} {f : Frame} {st : Stmt} {e : Eff}
    {cb : Nat} {x : Sem.Block} (hx : s.mem.blocks cb = some x) (hro : x.readOnly = true)
    (how : x.owner ≠ .thread c.who.thread) (h : exec c s k f st = .ok e) :
    match e with
    | .next _ m' => m'.blocks cb = some x
    | .call .. | .wait .. => True := by
  unfold exec at h
  repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
  all_goals cases h
  all_goals dsimp only
  all_goals first
    | with_reducible exact hx
    | exact hx
    | (refine Mem.store_readOnly ‹_› ?_ hro; exact hx)
    | exact intrinsic_readOnly hx how ‹_›
    | exact Mem.alloc_some_blocks (Option.not_isSome_iff_eq_none.mp ‹_›) hx
    | cases ‹throw _ = Except.ok _›

/-- What a step keeps: for every context, thread and memory, a step that continues or returns
keeps a read-only block `x` that the thread `c.who.thread` does not own and no frame of `t`
allocated at its number `cb` (a statement by `exec_readOnly`; a `ret` makes only its frame's
allocas dead, `Mem.foldl_setLive_blocks`). -/
theorem step_readOnly {c : Ctx} {t : Thread} {m : Mem} {r : Step} {cb : Nat} {x : Sem.Block}
    (hx : m.blocks cb = some x) (hro : x.readOnly = true) (how : x.owner ≠ .thread c.who.thread)
    (hA : ∀ f ∈ t.frames, cb ∉ f.allocas) (h : step c t m = .ok r) :
    match r with
    | .next _ m' | .done m' => m'.blocks cb = some x
    | .wait .. => True := by
  unfold step at h
  repeat' (first | split at h | (simp only [bind, Except.bind, pure, Except.pure] at h))
  all_goals cases h
  all_goals first
    | trivial
    | exact exec_readOnly (e := .next _ _) hx hro how ‹_›
    | exact (Mem.foldl_setLive_blocks (hA _ (by simp [‹t.frames = _›]))).trans hx

/-- **Steps keep a read-only block that no frame allocated**: for every context `c`, steps
`Steps c t m t' m'` that continue the thread and block `x` of `m` at number `cb`, read-only, not
owned by the thread `c.who.thread` and in no frame's allocas at `t`: `x` is block `cb` of `m'`,
bytes included, and `cb` is in no frame's allocas at `t'`. Each step by `step_readOnly`; a step
adds to the allocas only blocks its thread owns (`step_allocas`). -/
theorem Steps.readOnly {c : Ctx} {t t' : Thread} {m m' : Mem} (h : Steps c t m t' m')
    {cb : Nat} {x : Sem.Block} (hro : x.readOnly = true) (how : x.owner ≠ .thread c.who.thread) :
    m.blocks cb = some x → (∀ f ∈ t.frames, cb ∉ f.allocas) →
      m'.blocks cb = some x ∧ ∀ f ∈ t'.frames, cb ∉ f.allocas := by
  induction h with
  | refl => exact fun hx hA => ⟨hx, hA⟩
  | @cons t t₁ t₂ m m₁ m₂ hs _ ih =>
    intro hx hA
    have hx₁ : m₁.blocks cb = some x := step_readOnly (r := .next t₁ m₁) hx hro how hA hs
    refine ih hx₁ fun f hf hm => ?_
    rcases step_allocas (r := .next t₁ m₁) hs f hf cb hm with ⟨g, hg, hm'⟩ | ⟨y, hy, hyo⟩
    · exact hA g hg hm'
    · rw [hx₁] at hy
      cases hy
      exact how hyo

/-- **A run to a wait keeps every block and `next`**: for every context, thread, memories and
status: a run of the thread to a collective call (`ToWait`) keeps the memory (`Mem.Keeps`, by
`Steps.keeps`; the waiting step changes no memory). -/
theorem ToWait.keeps {c : Ctx} {t : Thread} {m m' : Mem} {s : Status} (h : ToWait c t m s m') :
    m.Keeps m' :=
  have ⟨_, _, _, _, _, hs, _⟩ := h
  hs.keeps

/-- **A property the runs keep holds at a run's wait.** For every context `c`, final predicate
`Q`, predicate `P`, delivery `d`, waits `ws₁` and `ws₂`, thread `t`, memory `m` and property `S`
of memories that `Mem.Keeps` carries: if `t` runs from `m` through `ws₁` and then a wait of `P`
(`RunsVia`), the memories of `ws₁`'s deliveries have `S`, and so has `m` when `ws₁` is empty,
then so has `waitAt c (ws₁.map (·.2)) t m`: the run from the last delivery's memory (or `m`) to
the next call keeps the memory (`ToWait.keeps`). By induction on `ws₁`. -/
theorem RunsVia.waitAt_keeps {c : Ctx} {Q : Mem → Prop}
    {P : Thread → Intrinsic → List Val → Mem → Prop} {d : Option Val × Mem}
    {ws₂ : List ((Thread → Intrinsic → List Val → Mem → Prop) × (Option Val × Mem))}
    {S : Mem → Prop} (hS : ∀ m m', m.Keeps m' → S m → S m') :
    ∀ (ws₁ : List ((Thread → Intrinsic → List Val → Mem → Prop) × (Option Val × Mem)))
      {t : Thread} {m : Mem}, RunsVia c Q (ws₁ ++ (P, d) :: ws₂) t m → (ws₁ = [] → S m) →
      (∀ e ∈ ws₁, S e.2.2) → S (MojoProof.Sym.waitAt c (ws₁.map (·.2)) t m)
  | [], t, m, h, hm, _ => by
    obtain ⟨u, i, xs, e, m₁, hT, -, -⟩ := h
    simp only [List.map_nil, MojoProof.Sym.waitAt, nextWait_eq hT]
    exact hS _ _ hT.keeps (hm rfl)
  | (P', d') :: ws₁, t, m, h, _, hd => by
    obtain ⟨u, i, xs, e, m₁, hT, -, hr⟩ := h
    simp only [List.map_cons, MojoProof.Sym.waitAt, nextWait_eq hT]
    exact RunsVia.waitAt_keeps hS ws₁ hr (fun _ => hd (P', d') (by simp)) fun e he =>
      hd e (List.mem_cons_of_mem _ he)

/-- **The `next` at a run's wait.** For every context `c`, final predicate `Q`, predicate `P`,
delivery `d`, waits `ws₁` and `ws₂`, thread `t`, memory `m` and number `N`: if `t` runs from `m`
through `ws₁` and then a wait of `P` (`RunsVia`), and `m` and the memories of `ws₁`'s deliveries
have `next = N`, then so has `waitAt c (ws₁.map (·.2)) t m` (`RunsVia.waitAt_keeps`, since
`Mem.Keeps` keeps `next`). -/
theorem RunsVia.waitAt_next {c : Ctx} {Q : Mem → Prop}
    {P : Thread → Intrinsic → List Val → Mem → Prop} {d : Option Val × Mem}
    {ws₂ : List ((Thread → Intrinsic → List Val → Mem → Prop) × (Option Val × Mem))} {N : Nat} :
    ∀ (ws₁ : List ((Thread → Intrinsic → List Val → Mem → Prop) × (Option Val × Mem)))
      {t : Thread} {m : Mem}, RunsVia c Q (ws₁ ++ (P, d) :: ws₂) t m → m.next = N →
      (∀ e ∈ ws₁, e.2.2.next = N) → (MojoProof.Sym.waitAt c (ws₁.map (·.2)) t m).next = N := by
  intro ws₁ t m h hm hd
  exact RunsVia.waitAt_keeps (S := fun m => m.next = N) (fun _ _ hk hm => hk.next.trans hm) ws₁ h
    (fun _ => hm) hd

/-- **A run to its end is determined**, for every context, thread `t` and memory `m`: two runs
of `t` from `m` to its end (`Runs`) leave the same memory, since a step is a function of the
thread and memory, and a run continues only through steps that continue it (as `ToWait.det`). -/
theorem Runs.det {c : Ctx} {t : Thread} {m m₁ m₂ : Mem} (h₁ : Runs c t m m₁)
    (h₂ : Runs c t m m₂) : m₁ = m₂ := by
  obtain ⟨u₁, n₁, hs₁, hw₁⟩ := h₁
  obtain ⟨u₂, n₂, hs₂, hw₂⟩ := h₂
  induction hs₁ with
  | refl =>
    cases hs₂ with
    | refl =>
      rw [hw₁] at hw₂
      cases hw₂
      rfl
    | cons h _ =>
      rw [hw₁] at h
      cases h
  | cons h _ ih =>
    cases hs₂ with
    | refl =>
      rw [hw₂] at h
      cases h
    | cons h' hs' =>
      rw [h] at h'
      cases h'
      exact ih hw₁ hs'

/-- **A run to its end keeps every block and `next`**: for every context, thread and memories: a
run of the thread to its end (`Runs`) keeps the memory (`Mem.Keeps`, by `Steps.keeps` and
`step_keeps` at the last step). -/
theorem Runs.keeps {c : Ctx} {t : Thread} {m m' : Mem} (h : Runs c t m m') : m.Keeps m' := by
  obtain ⟨_, _, hs, hd⟩ := h
  have e := step_keeps hd
  simp only at e
  exact hs.keeps.trans e

/-- The memory at thread `t`'s end after the deliveries `ds` of its waits, from memory `m`: with
no delivery, the memory of its run to its end (`Runs`), the only one (`Runs.det`) if there is
one, otherwise any; with a delivery `d` first, the memory at the end after the others from the
waiting thread at its next collective call (`nextWait`) resumed with `d`'s value
(`Thread.resume`) on `d`'s memory, as `waitAt`. -/
noncomputable def endAt (c : Ctx) : List (Option Val × Mem) → Thread → Mem → Mem
  | [], t, m => @Classical.epsilon _ ⟨m⟩ fun m' => Runs c t m m'
  | d :: ds, t, m => match (nextWait c t m).1 with
    | .wait u _ _ _ => endAt c ds (u.resume d.1) d.2
    | _ => m

/-- **A run's end memory is `endAt`'s.** For every context `c`, final predicate `Q`, waits `ws`,
thread `t` and memory `m`: if `t` runs from `m` through `ws` to its end with `Q` (`RunsVia`), it
runs through `ws` to the one memory `endAt c (ws.map (·.2)) t m`, which has `Q`. By induction
on `ws`, each run to a call being `nextWait`'s (`nextWait_eq`) and the run to the end
`endAt`'s (`Classical.epsilon_spec`, `Runs.det`). -/
theorem RunsVia.endAt {c : Ctx} {Q : Mem → Prop} :
    ∀ (ws : List ((Thread → Intrinsic → List Val → Mem → Prop) × (Option Val × Mem)))
      {t : Thread} {m : Mem}, RunsVia c Q ws t m →
      RunsVia c (· = MojoProof.Sym.endAt c (ws.map (·.2)) t m) ws t m ∧
        Q (MojoProof.Sym.endAt c (ws.map (·.2)) t m)
  | [], t, m, h => by
    obtain ⟨m', hr, hq⟩ := h
    have hs := Classical.epsilon_spec (p := fun m' => Runs c t m m') ⟨m', hr⟩
    have e : MojoProof.Sym.endAt c [] t m = m' := Runs.det hs hr
    simp only [List.map_nil]
    rw [e]
    exact ⟨⟨m', hr, rfl⟩, hq⟩
  | (P, d) :: ws, t, m, h => by
    obtain ⟨u, i, xs, e, m₁, hT, hP, hr⟩ := h
    have ih := RunsVia.endAt ws hr
    simp only [List.map_cons, MojoProof.Sym.endAt, nextWait_eq hT]
    exact ⟨⟨u, i, xs, e, m₁, hT, hP, ih.1⟩, ih.2⟩

/-- **A property the runs keep holds at a run's end.** For every context `c`, final predicate
`Q`, waits `ws`, thread `t`, memory `m` and property `S` of memories that `Mem.Keeps` carries:
if `t` runs from `m` through `ws` to its end (`RunsVia`), the memories of `ws`'s deliveries have
`S`, and so has `m` when `ws` is empty, then so has `endAt c (ws.map (·.2)) t m`: the run from
the last delivery's memory (or `m`) to the end keeps the memory (`Runs.keeps`). By induction on
`ws`. -/
theorem RunsVia.endAt_keeps {c : Ctx} {Q : Mem → Prop} {S : Mem → Prop}
    (hS : ∀ m m', m.Keeps m' → S m → S m') :
    ∀ (ws : List ((Thread → Intrinsic → List Val → Mem → Prop) × (Option Val × Mem)))
      {t : Thread} {m : Mem}, RunsVia c Q ws t m → (ws = [] → S m) →
      (∀ e ∈ ws, S e.2.2) → S (MojoProof.Sym.endAt c (ws.map (·.2)) t m)
  | [], t, m, h, hm, _ => by
    obtain ⟨m', hr, -⟩ := h
    have hs := Classical.epsilon_spec (p := fun m' => Runs c t m m') ⟨m', hr⟩
    exact hS _ _ hs.keeps (hm rfl)
  | (P', d') :: ws, t, m, h, _, hd => by
    obtain ⟨u, i, xs, e, m₁, hT, -, hr⟩ := h
    simp only [List.map_cons, MojoProof.Sym.endAt, nextWait_eq hT]
    exact RunsVia.endAt_keeps hS ws hr (fun _ => hd (P', d') (by simp)) fun e he =>
      hd e (List.mem_cons_of_mem _ he)

/-- **The `next` at a run's end.** For every context `c`, final predicate `Q`, waits `ws`,
thread `t`, memory `m` and number `N`: if `t` runs from `m` through `ws` to its end (`RunsVia`),
and `m` and the memories of `ws`'s deliveries have `next = N`, then so has
`endAt c (ws.map (·.2)) t m` (`RunsVia.endAt_keeps`, since `Mem.Keeps` keeps `next`). -/
theorem RunsVia.endAt_next {c : Ctx} {Q : Mem → Prop} {N : Nat}
    (ws : List ((Thread → Intrinsic → List Val → Mem → Prop) × (Option Val × Mem)))
    {t : Thread} {m : Mem} (h : RunsVia c Q ws t m) (hm : m.next = N)
    (hd : ∀ e ∈ ws, e.2.2.next = N) : (MojoProof.Sym.endAt c (ws.map (·.2)) t m).next = N :=
  RunsVia.endAt_keeps (S := fun m => m.next = N) (fun _ _ hk hm => hk.next.trans hm) ws h
    (fun _ => hm) hd

end MojoProof.Sym
