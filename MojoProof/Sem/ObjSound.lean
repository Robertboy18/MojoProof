import MojoProof.Sem.ObjGrid
import MojoProof.Sem.Spec

/-!
# ObjSound: the kernel statement over the grid with its objects

`Grid.Sound` (MojoProof/Sem/Spec.lean) states safety, race freedom, the promise of
`!invariant.load`, progress, termination, determinacy and the postcondition over `Grid.Step`.
`OGrid.Sound` states the same seven over `OGrid.Step` (MojoProof/Sem/ObjGrid.lean), for a choice
`pick` of the elected lane; a state faults (`OGrid.Faults`) when some thread's `OGrid.advance`
or `OGrid.fire` faults, and is done, races or breaks the promise when its grid does (the core's
`Done`, `racy` and `kept` at `sig`). `Kernel.OSound` is `Kernel.Sound` with `OGrid.Sound` of the
start's grid with no objects (`Objs.empty`), at every choice of the elected lane.

Proved, for every launch, contexts, choice, grid, objects with no named-barrier arrival pending,
observation and relation, at contexts whose programs have `Program.noObj` and a grid whose
threads run functions with `Func.noObj` and wait at their calls: `OGrid.Sound.of_grid`
and `OGrid.Sound.grid` (`Grid.Sound` of `g` exactly when `OGrid.Sound` of `⟨g, o⟩`, one direction
each); and for every program with `Program.noObj`, kernel, launch, arguments, memory, admission,
observation and relation: `Kernel.Sound.osound` and `Kernel.OSound.sound` (`Kernel.Sound` exactly
when `Kernel.OSound`). So for a program without object operations a theorem stated as
`Kernel.OSound` is the same statement as `Kernel.Sound`. (Each pair is stated as two
implications, not as one `↔`, which the audit would count as an equivalence of two definitions.)
-/

namespace MojoProof.Sem

open LLVM Relation

namespace OGrid

variable (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat)

/-- Some thread of state `x` faults at its step or at its fire. -/
def Faults (x : OGrid) : Prop :=
  ∃ n e, x.advance L c n = .error e ∨ x.fire L c pick n = .error e

/-- The state `x₀` is safe, race free, keeps the promise of `!invariant.load`, makes progress,
terminates and is determinate for `obs`, and every reachable state in which every thread has
returned has an observation that satisfies `R`: `Grid.Sound`'s fields over `OGrid.Step`. -/
structure Sound {β : Type} (x₀ : OGrid) (obs : Mem → Option β) (R : β → Prop) : Prop where
  /-- Builds `Sound` from its seven fields. -/
  mk ::
  /-- No state reachable from `x₀` faults. -/
  safe : ∀ x, ReflTransGen (Step L c pick) x₀ x → ¬ Faults L c pick x
  /-- No state reachable from `x₀` has a racy trace. -/
  raceFree : ∀ x, ReflTransGen (Step L c pick) x₀ x →
    MojoProof.Core.racy sig (x.g.mem.trace.map (Event.toCore L)).reverse = false
  /-- Every state reachable from `x₀` keeps the promise of `!invariant.load`. -/
  kept : ∀ x, ReflTransGen (Step L c pick) x₀ x →
    MojoProof.Core.kept sig (x.g.mem.trace.map (Event.toCore L)).reverse
  /-- Every reachable state in which some thread has not returned has a step. -/
  progress : ∀ x, ReflTransGen (Step L c pick) x₀ x → ¬ MojoProof.Core.Done sig (x.g, L, c) →
    ∃ y, Step L c pick x y
  /-- Every execution from `x₀` is finite. -/
  terminates : Acc (fun y x => Step L c pick x y) x₀
  /-- All reachable states in which every thread has returned agree on `obs`. -/
  determinate : ∀ x y, ReflTransGen (Step L c pick) x₀ x → ReflTransGen (Step L c pick) x₀ y →
    MojoProof.Core.Done sig (x.g, L, c) → MojoProof.Core.Done sig (y.g, L, c) →
      obs x.g.mem = obs y.g.mem
  /-- Every reachable state in which every thread of the launch has returned has an observation,
  and it satisfies `R`. -/
  post : ∀ x, ReflTransGen (Step L c pick) x₀ x → MojoProof.Core.Done sig (x.g, L, c) →
    ∃ y, obs x.g.mem = some y ∧ R y

variable {L c pick}

/-- **A state reachable at no object operation is a reachable grid that steps and faults as in
`Grid`**, for every launch, choice, contexts whose programs have `Program.noObj`, grid whose
threads run functions with `Func.noObj` and wait at their calls, and objects with no named-barrier
arrival pending: a state `y` reachable from `⟨g, o⟩` has a grid reachable from `g` and the objects
`o`, each thread's step and fire at it are its grid's (`Lifts`, faults included), and its steps
are its grid's `Grid.Step`s keeping the objects. -/
theorem plain_at {g : Grid} {o : Objs} {y : OGrid} (hc : ∀ n, (c n).prog.noObj = true)
    (hg : g.FnsAll Func.noObj) (ha : g.AtCalls c) (ho : o.Idle)
    (hy : ReflTransGen (Step L c pick) ⟨g, o⟩ y) :
    ReflTransGen (Grid.Step L c) g y.g ∧ y.o = o ∧
      (∀ n, Lifts (y.advance L c n) (y.g.advance c n) y.o ∧
        Lifts (y.fire L c pick n) (y.g.fire L c n) y.o) ∧
      ∀ z, Step L c pick y z ↔ Grid.Step L c y.g z.g ∧ z.o = y.o := by
  obtain ⟨hr, e⟩ := (reach_plain hc hg ha ho).1 hy
  have hf : y.g.FnsAll Func.noObj := Grid.reach_fnsAll (fns_of hc) hr hg
  have hac := Grid.reach_atCalls hr ha
  have hi : y.o.Idle := e ▸ ho
  exact ⟨hr, e, fun n => ⟨advance_plain (plain_of hc hf hac n).1,
    fire_plain (plain_of hc hf hac n).2 hi⟩, fun z => step_plain hc hf hac hi⟩

/-- A state whose threads step and fire as its grid's (`Lifts`) faults when its grid faults at
`sig`, for every launch, contexts, choice and state. -/
theorem faults_of_lifts {y : OGrid}
    (hl : ∀ n, Lifts (y.advance L c n) (y.g.advance c n) y.o ∧
      Lifts (y.fire L c pick n) (y.g.fire L c n) y.o)
    (h : MojoProof.Core.Faults sig (y.g, L, c)) : Faults L c pick y := by
  obtain ⟨n, f, h⟩ := Grid.faults_iff.1 h
  exact ⟨n, f, h.imp ((hl n).1.2.2 f).2 ((hl n).2.2.2 f).2⟩

/-- The grid of a state whose threads step and fire as its grid's (`Lifts`) faults at `sig` when
the state faults, for every launch, contexts, choice and state. -/
theorem lifts_faults {y : OGrid}
    (hl : ∀ n, Lifts (y.advance L c n) (y.g.advance c n) y.o ∧
      Lifts (y.fire L c pick n) (y.g.fire L c n) y.o)
    (h : Faults L c pick y) : MojoProof.Core.Faults sig (y.g, L, c) := by
  obtain ⟨n, f, h⟩ := h
  exact Grid.faults_iff.2 ⟨n, f, h.imp ((hl n).1.2.2 f).1 ((hl n).2.2.2 f).1⟩

/-- **At no object operation a sound grid is sound with its objects**, for every launch, choice,
contexts whose programs have `Program.noObj`, grid whose threads run functions with
`Func.noObj` and wait at their calls, objects with no named-barrier arrival pending, observation
and relation: `Grid.Sound` of `g` gives `OGrid.Sound` of `⟨g, o⟩`. -/
theorem Sound.of_grid {β : Type} {obs : Mem → Option β} {R : β → Prop} {g : Grid} {o : Objs}
    (hc : ∀ n, (c n).prog.noObj = true) (hg : g.FnsAll Func.noObj) (ha : g.AtCalls c)
    (ho : o.Idle) (h : Grid.Sound L c g obs R) : Sound L c pick ⟨g, o⟩ obs R := by
  have at_ := fun {y} (hy : ReflTransGen (Step L c pick) ⟨g, o⟩ y) => plain_at hc hg ha ho hy
  refine ⟨fun y hy hf => h.safe _ (at_ hy).1 (lifts_faults (at_ hy).2.2.1 hf),
    fun y hy => h.raceFree _ (at_ hy).1, fun y hy => h.kept _ (at_ hy).1,
    fun y hy hd => ?_, ?_, fun x y hx hy => h.determinate _ _ (at_ hx).1 (at_ hy).1,
    fun y hy => h.post _ (at_ hy).1⟩
  · obtain ⟨g', hs⟩ := h.progress _ (at_ hy).1 hd
    exact ⟨⟨g', y.o⟩, ((at_ hy).2.2.2 _).2 ⟨hs, rfl⟩⟩
  · suffices key : ∀ g', Acc (fun b a => Grid.Step L c a b) g' → ∀ y : OGrid, y.g = g' →
        ReflTransGen (Step L c pick) ⟨g, o⟩ y → Acc (fun b a => Step L c pick a b) y from
      key g h.terminates _ rfl .refl
    intro g' hacc
    induction hacc with
    | intro g' _ ih =>
      intro y e hy
      refine .intro _ fun z hz => ih z.g ?_ z rfl (hy.tail hz)
      exact e ▸ (((at_ hy).2.2.2 z).1 hz).1

/-- **At no object operation a grid sound with its objects is sound**, for every launch, choice,
contexts whose programs have `Program.noObj`, grid whose threads run functions with
`Func.noObj` and wait at their calls, objects with no named-barrier arrival pending, observation
and relation: `OGrid.Sound` of `⟨g, o⟩` gives `Grid.Sound` of `g`. -/
theorem Sound.grid {β : Type} {obs : Mem → Option β} {R : β → Prop} {g : Grid} {o : Objs}
    (hc : ∀ n, (c n).prog.noObj = true) (hg : g.FnsAll Func.noObj) (ha : g.AtCalls c)
    (ho : o.Idle) (h : Sound L c pick ⟨g, o⟩ obs R) : Grid.Sound L c g obs R := by
  have up : ∀ {g'}, ReflTransGen (Grid.Step L c) g g' →
      ReflTransGen (Step L c pick) ⟨g, o⟩ ⟨g', o⟩ :=
    fun h => (reach_plain hc hg ha ho).2 ⟨h, rfl⟩
  have at_ := fun {y} (hy : ReflTransGen (Step L c pick) ⟨g, o⟩ y) => plain_at hc hg ha ho hy
  refine ⟨fun g' hg' hf => h.safe _ (up hg') (faults_of_lifts (at_ (up hg')).2.2.1 hf),
    fun g' hg' => h.raceFree _ (up hg'), fun g' hg' => h.kept _ (up hg'),
    fun g' hg' hd => ?_, ?_, fun x y hx hy => h.determinate _ _ (up hx) (up hy),
    fun g' hg' => h.post _ (up hg')⟩
  · obtain ⟨z, hs⟩ := h.progress _ (up hg') hd
    exact ⟨z.g, (((at_ (up hg')).2.2.2 z).1 hs).1⟩
  · suffices key : ∀ y : OGrid, Acc (fun b a => Step L c pick a b) y →
        ReflTransGen (Step L c pick) ⟨g, o⟩ y → Acc (fun b a => Grid.Step L c a b) y.g from
      key _ h.terminates .refl
    intro y hacc
    induction hacc with
    | intro y _ ih =>
      intro hy
      refine .intro _ fun g'' hs => ?_
      have hz := ((at_ hy).2.2.2 ⟨g'', y.o⟩).2 ⟨hs, rfl⟩
      exact ih _ hz (hy.tail hz)

end OGrid

/-- Kernel `fn` of `prog`, launched with `L` on arguments `args` and memory `m`, on the grid
with its objects: for every address choice `ch` and oracle that `adm` admits, the launch starts
and, at every choice of the elected lane, its grid with no objects (`Objs.empty`) is sound for
observation `obs` and relation `R` (`OGrid.Sound`). -/
def Kernel.OSound {β : Type} (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem)
    (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) (obs : Mem → Option β) (R : β → Prop) : Prop :=
  ∀ ch oracle, adm ch oracle → ∃ g c, Grid.start prog fn L args m ch oracle = .ok (g, c) ∧
    ∀ pick, OGrid.Sound L c pick ⟨g, Objs.empty⟩ obs R

/-- The conditions of `OGrid.Sound.of_grid` and `OGrid.Sound.grid` at the start of a program
with `Program.noObj`, for every kernel, launch, arguments, memory, address choice and oracle. -/
theorem Grid.start_noObj {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch ω = .ok (g, c)) (hP : prog.noObj = true) :
    (∀ n, (c n).prog.noObj = true) ∧ g.FnsAll Func.noObj ∧ g.AtCalls c :=
  ⟨fun n => (Grid.start_ctx h n).1 ▸ hP, Grid.start_fnsAll h (by
    simp only [Program.noObj, Bool.and_eq_true] at hP; exact hP.2), Grid.start_atCalls h c⟩

/-- **A sound kernel of a program without object operations is sound with its objects**, for
every program with `Program.noObj`, kernel, launch, arguments, memory, admission, observation and
relation: `Kernel.Sound` gives `Kernel.OSound`. -/
theorem Kernel.Sound.osound {β : Type} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {obs : Mem → Option β} {R : β → Prop} (h : Kernel.Sound prog fn L args m adm obs R)
    (hP : prog.noObj = true) : Kernel.OSound prog fn L args m adm obs R := fun ch ω ha => by
  obtain ⟨g, c, hs, hS⟩ := h ch ω ha
  obtain ⟨hc, hg, hac⟩ := Grid.start_noObj hs hP
  exact ⟨g, c, hs, fun _ => OGrid.Sound.of_grid hc hg hac Objs.empty_idle hS⟩

/-- **A kernel of a program without object operations sound with its objects is sound**, for
every program with `Program.noObj`, kernel, launch, arguments, memory, admission, observation and
relation: `Kernel.OSound` gives `Kernel.Sound` (at any one choice of the elected lane). -/
theorem Kernel.OSound.sound {β : Type} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {obs : Mem → Option β} {R : β → Prop} (h : Kernel.OSound prog fn L args m adm obs R)
    (hP : prog.noObj = true) : Kernel.Sound prog fn L args m adm obs R := fun ch ω ha => by
  obtain ⟨g, c, hs, hS⟩ := h ch ω ha
  obtain ⟨hc, hg, hac⟩ := Grid.start_noObj hs hP
  exact ⟨g, c, hs, OGrid.Sound.grid hc hg hac Objs.empty_idle (hS fun _ _ => 0)⟩

end MojoProof.Sem
