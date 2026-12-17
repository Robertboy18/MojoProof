import MojoProof.Bridge.AsyncKernel
import GPUCore.PTXAsync

/-!
# The grid with its copies, logged for the async proxy

BUGS.md B8400's second layer, its first part: `AGrid` with a log of its bulk landings, and the map
of a logged state to an async interleaving of GPUCore/PTXAsync.lean (`GPUCore.PTX.AInterleaving`).
No definition or statement of MojoProof/Sem/AsyncGrid.lean or of the bridge changes.

* `AGrid.BulkMark`: a bulk copy's landing in the log: the trace's length before it (its read of
  the source is the trace event at that position, its write of the destination the next one,
  `AGrid.bulkMem_trace`), the thread and the copy.
* `AGrid.LStep`: a step of the logged grid: an `AGrid.Step` that is no bulk landing keeps the log
  (`LStep.keep`), and a bulk landing (`AGrid.landBulk`) adds its mark (`LStep.bulk`).
  `LStep.step`: every logged step is an `AGrid.Step`; `Step.lstep`: every `AGrid.Step` is a logged
  step at every log, so the logged runs are the runs (`lreach_step`, `reach_lstep`).
  `PlainStep.lstep`, `reach_plain_lstep`: a `PlainStep` keeps the log.
* `Bridge.aevOf`, `Bridge.aTags`, `Bridge.ofATrace`, `Bridge.ofAGrid`: the async events of a
  logged state: each tagged event of `Bridge.ofTrace` is generic (`AEv.gen`), except the two at a
  mark's positions, which are accesses of the mark's job through the async proxy (`AEv.acc`, the
  job numbered by the mark's index in the log), the write followed by the job's complete-tx on the
  copy's mbarrier (`AEv.completeTx`, labelled as the write; `AEv.label` reads it as an arrive).
* `Bridge.ofATrace_nil`: with an empty log the async interleaving is the PTX95 one with no async
  event, for every trace (`AInterleaving.ofTrace`); `Bridge.toTrace_ofAGrid_nil`: its generic image
  is `Bridge.ofGrid`.
* `Bridge.lreach_plain_ofAGrid`: on the runs of `PlainStep`s from an empty log, the log stays
  empty and the async interleaving of every reached state is `ofTrace` of `ofGrid`
  (property (a) of B8400's plan); `Bridge.agrid_aallowed`: so `agrid_allowed`'s states are
  `AInterleaving.Allowed` at every option (`AInterleaving.allowed_ofTrace`), and
  `Bridge.kernel_agrid_aallowed`: so is every reachable state of a race-free kernel with no bulk
  copy (`Bridge.kernel_agrid`), with no run premise.

Not here (B8400's next parts): the issue of a bulk copy (`AEv.issue`) at the call that starts it,
the mbarrier waits, and the async clauses at the logged states of a run with bulk copies.
-/

namespace MojoProof.Sem

open Relation

namespace AGrid

/-- A bulk copy's landing in the log of `AGrid.LStep`: the length of the trace before the landing
(the read of the source is the trace event at this position, oldest first, and the write of the
destination the next, `AGrid.bulkMem_trace`), the thread and the copy. -/
structure BulkMark where
  /-- Builds a mark from its position, thread and copy. -/
  mk ::
  /-- The trace's length before the landing. -/
  pos : Nat
  /-- The thread of the copy. -/
  thread : Nat
  /-- The copy. -/
  job : BulkJob

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- A step of the grid with its copies and its log of bulk landings, for launch `L`, contexts `c`
and the choice `pick` of the elected lane: an `AGrid.Step` to a state no bulk landing reaches
keeps the log, and the landing of thread `n`'s bulk copy `b` (at index `i` of those in flight)
adds its mark. -/
inductive LStep (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) :
    AGrid × List BulkMark → AGrid × List BulkMark → Prop
  /-- A step that is no bulk landing keeps the log. -/
  | keep {y z : AGrid} {ms : List BulkMark} (h : Step L c pick y z)
      (hn : ∀ n i, y.landBulk c n i ≠ .ok (some z)) : LStep L c pick (y, ms) (z, ms)
  /-- A bulk landing adds its mark. -/
  | bulk {y z : AGrid} {ms : List BulkMark} {n i : Nat} {b : BulkJob}
      (hb : (y.bulk n)[i]? = some b) (h : y.landBulk c n i = .ok (some z)) :
      LStep L c pick (y, ms) (z, ms ++ [⟨y.og.g.mem.trace.length, n, b⟩])

/-- **Every logged step is a step**, for every launch, contexts, choice and logged states. -/
theorem LStep.step {x x' : AGrid × List BulkMark} (h : LStep L c pick x x') :
    Step L c pick x.1 x'.1 := by
  cases h with
  | keep h _ => exact h
  | bulk _ h => exact ⟨_, .inr (.inr (.inr ⟨_, h⟩))⟩

/-- **Every step is a logged step at every log**, for every launch, contexts, choice, states and
log: a bulk landing with its mark, any other step keeping the log. -/
theorem Step.lstep {y z : AGrid} (h : Step L c pick y z) (ms : List BulkMark) :
    ∃ ms', LStep L c pick (y, ms) (z, ms') := by
  by_cases hb : ∃ n i, y.landBulk c n i = .ok (some z)
  · obtain ⟨n, i, hl⟩ := hb
    rcases e : (y.bulk n)[i]? with _ | b
    · simp [landBulk, e, pure, Except.pure] at hl
    · exact ⟨_, .bulk e hl⟩
  · exact ⟨ms, .keep h fun n i e => hb ⟨n, i, e⟩⟩

/-- **The logged runs are runs**, for every launch, contexts, choice and logged states. -/
theorem lreach_step {x x' : AGrid × List BulkMark} (h : ReflTransGen (LStep L c pick) x x') :
    ReflTransGen (Step L c pick) x.1 x'.1 := by
  induction h with
  | refl => exact .refl
  | tail _ hs ih => exact ih.tail hs.step

/-- **Every run is a logged run from every log**, for every launch, contexts, choice, states and
log. -/
theorem reach_lstep {y z : AGrid} (h : ReflTransGen (Step L c pick) y z) (ms : List BulkMark) :
    ∃ ms', ReflTransGen (LStep L c pick) (y, ms) (z, ms') := by
  induction h with
  | refl => exact ⟨ms, .refl⟩
  | tail _ hs ih =>
    obtain ⟨ms₁, h₁⟩ := ih
    obtain ⟨ms₂, h₂⟩ := hs.lstep ms₁
    exact ⟨ms₂, h₁.tail h₂⟩

/-- **A step with no bulk copy in flight keeps the log**, for every launch, contexts, choice,
states and log (`PlainStep.not_landBulk`). -/
theorem PlainStep.lstep {y z : AGrid} (h : PlainStep L c pick y z) (ms : List BulkMark) :
    LStep L c pick (y, ms) (z, ms) :=
  .keep h.1 fun n i => h.not_landBulk n i z

/-- **A run of `PlainStep`s keeps the log**, for every launch, contexts, choice, states and
log. -/
theorem reach_plain_lstep {y z : AGrid} (h : ReflTransGen (PlainStep L c pick) y z)
    (ms : List BulkMark) : ReflTransGen (LStep L c pick) (y, ms) (z, ms) := by
  induction h with
  | refl => exact .refl
  | tail _ hs ih => exact ih.tail (hs.lstep ms)

end AGrid

end MojoProof.Sem

namespace MojoProof.Bridge

open GPUCore Relation

/-- The async events of the tagged event `t` under the log `ms`: a generic event, unless `t`'s
position is a mark's read or write; then an access of the mark's job (its index in the log)
through the async proxy, the write followed by the job's complete-tx of the copy's bytes on its
mbarrier, labelled as the write. -/
def aevOf (ms : List Sem.AGrid.BulkMark) (t : Tag) : List PTX.AEv :=
  match ms.zipIdx.find? (fun p => p.1.pos == t.1 || p.1.pos + 1 == t.1) with
  | none => [.gen t.2.2]
  | some (m, j) =>
    if m.pos = t.1 then [.acc j t.2.2]
    else [.acc j t.2.2, .completeTx j m.job.mbar m.job.size t.2.2]

/-- The async events of the trace `U` (oldest first) at block size `S` under the log `ms`:
`aevOf` at each of `tags S U`. -/
def aTags (S : ℕ) (U : List Sem.Event) (ms : List Sem.AGrid.BulkMark) : List PTX.AEv :=
  (tags S U).flatMap (aevOf ms)

/-- The async interleaving of the trace `U` at block size `S` under the log `ms`: its events are
`aTags S U ms` in order, with no dependencies (as `ofTrace`). -/
def ofATrace (S : ℕ) (U : List Sem.Event) (ms : List Sem.AGrid.BulkMark) : PTX.AInterleaving where
  n := (aTags S U ms).length
  ev i := (aTags S U ms)[i.1]'i.2
  dep _ _ := False
  sdep _ _ := False

/-- The async interleaving of the logged state `x` of launch `L`: `ofATrace` at `L`'s block size,
the trace of `x`'s grid, oldest first, and `x`'s log. -/
def ofAGrid (L : Sem.Launch) (x : Sem.AGrid × List Sem.AGrid.BulkMark) : PTX.AInterleaving :=
  ofATrace (Sem.volume L.block) x.1.og.g.mem.trace.reverse x.2

/-- The async events of a tagged event under the empty log: its generic event. -/
private theorem aevOf_nil (t : Tag) : aevOf [] t = [.gen t.2.2] := rfl

/-- An async interleaving of the events `X`, the generic events of `T`, with no dependencies, is
`ofTrace` of `ofTags T`. -/
private theorem mk_gen (T : List Tag) (X : List PTX.AEv) (hX : X = T.map fun t => .gen t.2.2) :
    (⟨X.length, fun i => X[i.1]'i.2, fun _ _ => False, fun _ _ => False⟩ : PTX.AInterleaving) =
      PTX.AInterleaving.ofTrace (ofTags T) := by
  subst hX
  simp only [PTX.AInterleaving.ofTrace, ofTags, PTX.AInterleaving.mk.injEq, List.length_map,
    true_and]
  refine ⟨(Fin.heq_fun_iff (List.length_map _)).2 fun i => by simp,
    (Fin.heq_fun₂_iff (List.length_map _) (List.length_map _)).2 fun _ _ => rfl,
    (Fin.heq_fun₂_iff (List.length_map _) (List.length_map _)).2 fun _ _ => rfl⟩

/-- **With an empty log, the async interleaving is the PTX95 one with no async event**, for every
block size and trace: `ofATrace S U []` is `AInterleaving.ofTrace (ofTrace S U)`. -/
theorem ofATrace_nil (S : ℕ) (U : List Sem.Event) :
    ofATrace S U [] = PTX.AInterleaving.ofTrace (ofTrace S U) :=
  mk_gen _ _ (by
    simp only [aTags]
    induction tags S U with
    | nil => rfl
    | cons t T ih => rw [List.flatMap_cons, aevOf_nil, ih]; rfl)

/-- **The generic image of a state with an empty log is its PTX interleaving**, for every launch
and state: `(ofAGrid L (y, [])).toTrace` is `ofGrid L y.og.g`. -/
theorem toTrace_ofAGrid_nil (L : Sem.Launch) (y : Sem.AGrid) :
    (ofAGrid L (y, [])).toTrace = ofGrid L y.og.g := by
  rw [ofAGrid, ofATrace_nil]
  rfl

/-- **On the runs of `PlainStep`s the log stays empty and the async interleaving is the PTX95
one** (B8400's property (a)), for every launch, contexts, choice and states: from `(y, [])` the
logged run reaches `(z, [])`, and `ofAGrid L (z, [])` is
`AInterleaving.ofTrace (ofGrid L z.og.g)`. -/
theorem lreach_plain_ofAGrid {L : Sem.Launch} {c : ℕ → Sem.Ctx} {pick : ℕ → ℕ → ℕ}
    {y z : Sem.AGrid} (h : ReflTransGen (Sem.AGrid.PlainStep L c pick) y z) :
    ReflTransGen (Sem.AGrid.LStep L c pick) (y, []) (z, []) ∧
      ofAGrid L (z, []) = PTX.AInterleaving.ofTrace (ofGrid L z.og.g) :=
  ⟨Sem.AGrid.reach_plain_lstep h [], ofATrace_nil _ _⟩

/-- **Every race-free state of the grid with its non-bulk copies has an allowed async
interleaving**, for every program, kernel, launch, arguments, memory, address choice, oracle,
choice of the elected lane and objects: at `agrid_allowed`'s states, with the empty log they
keep (`lreach_plain_ofAGrid`), `ofAGrid` is `AInterleaving.Allowed` at every option
(`AInterleaving.allowed_ofTrace`). -/
theorem agrid_aallowed {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} {g₀ : Sem.Grid}
    {c : ℕ → Sem.Ctx} {pick : ℕ → ℕ → ℕ} {o : Sem.Objs} {z : Sem.AGrid}
    (h : Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c))
    (hz : ReflTransGen (Sem.AGrid.PlainStep L c pick) (Sem.AGrid.init ⟨g₀, o⟩) z)
    (hr : MojoProof.Core.racy Sem.sig (z.og.g.mem.trace.map (Sem.Event.toCore L)).reverse = false)
    (opt : PTXOptions) : (ofAGrid L (z, [])).Allowed opt := by
  rw [(lreach_plain_ofAGrid hz).2, PTX.AInterleaving.allowed_ofTrace]
  exact (agrid_allowed h hz hr).1 opt

/-- **A race-free kernel with no bulk copy has allowed async interleavings at every state of the
grid with its copies**, for every program with `LLVM.Program.noBulk`, kernel, launch, arguments,
memory and admission with `Sem.Kernel.ARaceFree`, and every admitted address choice and oracle:
the start succeeds, and at every choice of the elected lane every state reachable by
`Sem.AGrid.Step` is reached by a logged run with the empty log, and its async interleaving is
`AInterleaving.Allowed` at every option. No premise on the run. -/
theorem kernel_agrid_aallowed {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    (h : Sem.Kernel.ARaceFree prog fn L args m adm) (hb : prog.noBulk = true)
    {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} (ha : adm ch ω) :
    ∃ g₀ c, Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) ∧
      ∀ pick z, ReflTransGen (Sem.AGrid.Step L c pick) (Sem.AGrid.init ⟨g₀, Sem.Objs.empty⟩) z →
        ReflTransGen (Sem.AGrid.LStep L c pick) (Sem.AGrid.init ⟨g₀, Sem.Objs.empty⟩, [])
          (z, []) ∧ ∀ opt, (ofAGrid L (z, [])).Allowed opt :=
  let ⟨g₀, c, hs, hS⟩ := h ch ω ha
  ⟨g₀, c, hs, fun pick z hz =>
    have hp := Sem.AGrid.start_plain hs hb hz
    ⟨(lreach_plain_ofAGrid hp).1, agrid_aallowed hs hp (hS pick z hz)⟩⟩

end MojoProof.Bridge
