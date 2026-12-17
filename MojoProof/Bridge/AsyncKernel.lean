import MojoProof.Bridge.Async
import MojoProof.Sem.ObjSound

/-!
# The GPUCore bridge at a kernel's runs over the grid with its copies

`Bridge.agrid_allowed` (MojoProof/Bridge/Async.lean) maps every race-free state reachable by
`AGrid.PlainStep`s to allowed GPUCore candidates; both are premises on the run there. This module
discharges them from the program and from a kernel-level race freedom:

* `Intrinsic.bulkCopy`, `Program.noBulk`: a decidable check that no intrinsic of the
  program is a bulk or tensor copy of the async proxy (cp.async.bulk to shared memory, to the
  cluster, to global memory, and the tensor copies `cp.async.bulk.tensor`: `Bulk.copies`), read from
  `Program.intrinsics`, the table `AGrid.cpAt` looks a call's intrinsic up in;
* `AGrid.cpAt_intr`, `AGrid.cpOps_bulk`: an intrinsic `AGrid.cpAt` dispatches is one of the
  program's, and only the bulk copy to `.shared::cta` issues a bulk copy;
* `AGrid.Step.bulk_nil`, `AGrid.reach_plain`, `AGrid.start_plain`: under a program with
  `Program.noBulk`, no step puts a bulk copy in flight, so every run from `AGrid.init` of a start
  is a run of `AGrid.PlainStep`s;
* `AGrid.RaceFree`, `Kernel.ARaceFree`: race freedom over `AGrid.Step`, the clause `raceFree` of
  `OGrid.Sound` over the grid with its copies, at every admitted run and choice of the elected
  lane. MojoProof has no other soundness notion over `AGrid`; this is the least one the bridge
  needs;
* `Intrinsic.cpOp`, `Stmt.noCp`, `Func.noCp`, `Program.noCp`, `Thread.asmAt_stmt`,
  `AGrid.cpAt_asm`, `AGrid.cpAt_none`, `AGrid.step_init`, `AGrid.reach_init`, `AGrid.start_init`,
  `Kernel.OSound.araceFree`: at a
  program with no object operation (`Program.noObj`) and no copy statement (`Program.noCp`:
  no `cp.async` inline assembly, no cp.async.commit_group, wait_group, wait_all or bulk copy
  intrinsic), every state reachable over the grid with its copies is `AGrid.init` of a state
  reachable over the grid with its objects, so `Kernel.OSound` gives `Kernel.ARaceFree`: it is
  the image of `OGrid.Sound`'s race freedom there;
* `kernel_agrid`: for a kernel with `Kernel.ARaceFree` and a program with `Program.noBulk`, at
  every admitted run and choice of the elected lane, every state reachable by `AGrid.Step` maps to
  a candidate allowed under every `PTXOptions` and to an `AMDConsistent` candidate with no HSA
  race; no premise on the run;
* `arunsOf`, `kernelAProg`, `kernel_agrid_consistent`: the PTX program of a kernel's runs of
  `AGrid.PlainStep`s (the runs docs/TRUST.md T43 reads; for a program with `Program.noBulk`, all
  its runs, `AGrid.start_plain`), and for a kernel with `Kernel.ARaceFree` every execution of it
  is consistent under `PTX95`;
* `kernelAProgA`, `kernel_agrid_amd`: the same runs read by the AMD event map, and for a kernel
  with `Kernel.ARaceFree` whose reachable atomics are aligned, `AMD` applies to that program and
  every execution of it is consistent under `AMD` (`traces_amdContract`);
* `astart_aligned`: at a start of a program with no object operation, no copy statement and no
  `atomicrmw`, every state reachable by `AGrid.PlainStep`s has its atomics aligned (it has none),
  the premise `hal` of `kernel_agrid_amd` (`AGrid.start_init`, `ostart_aligned`).

All of these cover every program. MojoProofTest/BridgeObj.lean has the instances.
-/

namespace MojoProof.LLVM

/-- Intrinsic `i` is a bulk or tensor copy of the async proxy (`Bulk.copies`). -/
def Intrinsic.bulkCopy : Intrinsic → Bool
  | .bulk b => b.copies
  | _ => false

/-- Program `P` has no bulk or tensor copy: no intrinsic of it is an `Intrinsic.bulkCopy`. -/
def Program.noBulk (P : Program) : Bool := P.intrinsics.all fun p => !p.2.bulkCopy

/-- Intrinsic `i` is one `AGrid.advance` runs itself (`AGrid.cpAt`): cp.async.commit_group,
`cp.async.wait_group`, cp.async.wait_all or the bulk copy to `.shared::cta`. -/
def Intrinsic.cpOp (i : Intrinsic) : Bool :=
  i matches .cpAsyncCommit | .cpAsyncWait _ | .bulk .toShared

/-- Statement `st` is no inline-assembly `cp.async` copy (`AsmCall.cpAsyncCg`,
`AsmCall.cpAsyncCgSrc`, the forms with no `AsmCall.objOp`). -/
def Stmt.noCp (st : Stmt) : Bool :=
  match st.inst with
  | .call _ _ (.asm se tp k) _ => !((AsmCall.ofText? se tp k).any fun a => !a.objOp)
  | _ => true

/-- No statement of function `fn` is an inline-assembly `cp.async` copy. -/
def Func.noCp (fn : Func) : Bool :=
  fn.blocks.all fun b => b.stmts.all Stmt.noCp

/-- Program `P` has no copy statement: no intrinsic of it is an `Intrinsic.cpOp` and no function
of its module has an inline-assembly `cp.async` copy (`Func.noCp`). -/
def Program.noCp (P : Program) : Bool :=
  P.intrinsics.all (fun p => !p.2.cpOp) && P.module.funcs.all Func.noCp

end MojoProof.LLVM

namespace MojoProof.Sem

open LLVM Relation

/-- **An inline-assembly form a thread is at is a statement of one of its frames' functions**, for
every thread, form and operands: the statement is a call of inline assembly whose text
`AsmCall.ofText?` reads as the form. -/
theorem Thread.asmAt_stmt {t : Thread} {a : AsmCall} {tvs : List TValue}
    (h : t.asmAt = some (a, tvs)) :
    ∃ fn ∈ t.frames.map (·.fn), ∃ b ∈ fn.blocks, ∃ st ∈ b.stmts, ∃ fm ret se tp k args,
      st.inst = .call fm ret (.asm se tp k) args ∧ AsmCall.ofText? se tp k = some a := by
  rcases hf : t.frames with _ | ⟨f, rest⟩
  · simp [Thread.asmAt, hf] at h
  simp only [Thread.asmAt, hf, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨b, hb, st, hst, hm⟩ := h
  refine ⟨f.fn, by simp, b, Array.mem_of_find?_eq_some hb, st, Array.mem_of_getElem? hst, ?_⟩
  split at hm
  · rename_i fm ret se tp k args hi
    obtain ⟨a', ha', he⟩ := Option.map_eq_some_iff.1 hm
    cases he
    exact ⟨fm, ret, se, tp, k, args, hi, ha'⟩
  · cases hm

namespace AGrid

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- **An intrinsic a thread's `cp.async` statement calls is one of the program's, and one
`AGrid.advance` runs itself**, for every contexts, state, thread number, thread, frame, intrinsic
and operands. -/
theorem cpAt_intr {y : AGrid} {n : Nat} {t : Thread} {f : Frame} {i : Intrinsic}
    {tvs : List TValue} (h : y.cpAt c n = some (t, f, .intr i tvs)) :
    (∃ g, (g, i) ∈ (c n).prog.intrinsics) ∧ i.cpOp = true := by
  unfold cpAt at h
  split at h
  next =>
    split at h
    next =>
      split at h
      next => split at h <;> cases h
      next =>
        split at h
        next g _ _ =>
          split at h
          next =>
            split at h
            next i' hl =>
              split at h <;> simp at h
              all_goals
                obtain ⟨-, -, rfl, -⟩ := h
                obtain ⟨l₁, l₂, e, -⟩ := List.lookup_eq_some_iff.1 hl
                exact ⟨⟨g, by rw [e]; exact List.mem_append_right _ List.mem_cons_self⟩, rfl⟩
            next => cases h
          next => cases h
        next => cases h
    next => cases h
  next => cases h

/-- **A thread's inline-assembly `cp.async` statement is the form it is at**, for every contexts,
state, thread number, thread, frame, form and operands: thread `n` runs `t`, `t` is at the form,
and the form is one with no `AsmCall.objOp`. -/
theorem cpAt_asm {y : AGrid} {n : Nat} {t : Thread} {f : Frame} {a : AsmCall}
    {tvs : List TValue} (h : y.cpAt c n = some (t, f, .asm a tvs)) :
    y.og.g.threads[n]? = some (.run t) ∧ t.asmAt = some (a, tvs) ∧ a.objOp = false := by
  unfold cpAt at h
  split at h
  next hn =>
    split at h
    next =>
      split at h
      next a' tvs' ha =>
        split at h <;> simp at h
        all_goals
          obtain ⟨rfl, rfl, rfl, rfl⟩ := h
          exact ⟨hn, ha, rfl⟩
      next =>
        repeat' (first | cases h | split at h)
    next => cases h
  next => cases h

/-- **Only the bulk copy to `.shared::cta` issues a bulk copy**, for every launch, contexts,
memory, thread number, thread, frame, statement and result: a `cp.async` statement whose
operations (`cpOps`) put a bulk copy in flight calls that intrinsic. -/
theorem cpOps_bulk {m : Mem} {n : Nat} {t : Thread} {f : Frame} {op : CpCall}
    {r : List AsyncOp × List (Ptr × Ptr) × List BulkJob} (h : cpOps L c m n t f op = .ok r)
    (hb : r.2.2 ≠ []) : ∃ tvs, op = .intr (.bulk .toShared) tvs := by
  cases op with
  | asm a tvs =>
    unfold cpOps at h
    repeat' (first
      | (simp only [bind, Except.bind, pure, Except.pure] at h)
      | split at h)
    all_goals first
      | (cases h; done)
      | (cases h; exact absurd rfl hb)
  | intr i tvs =>
    unfold cpOps at h
    repeat' (first
      | (simp only [bind, Except.bind, pure, Except.pure] at h)
      | split at h)
    all_goals first
      | (cases h; done)
      | (cases h; exact absurd rfl hb)
      | exact ⟨tvs, rfl⟩

/-- **Under a program with no bulk copy, no step puts one in flight**, for every launch, contexts
whose programs have `Program.noBulk`, choice of the elected lane and states: from a state with no
bulk copy in flight, a step reaches a state with none (`cpOps_bulk`, `cpAt_intr`). -/
theorem Step.bulk_nil (hc : ∀ n, (c n).prog.noBulk = true) {y z : AGrid}
    (h : Step L c pick y z) (hy : ∀ n, y.bulk n = []) : ∀ n, z.bulk n = [] := by
  obtain ⟨n, h | h | ⟨j, h⟩ | ⟨i, h⟩⟩ := h
  · unfold advance at h
    cases hcp : y.cpAt c n with
    | none =>
      simp only [hcp] at h
      cases hr : y.og.advance L c n with
      | error e => simp [hr, Except.map] at h
      | ok r =>
        rcases r with _ | r
        · simp [hr, Except.map] at h
        simp [hr, Except.map] at h
        subst h
        exact hy
    | some r =>
      obtain ⟨t, f, op⟩ := r
      simp only [hcp] at h
      cases hr : cpOps L c y.og.g.mem n t f op with
      | error e => simp [hr, Except.map] at h
      | ok r =>
        obtain ⟨os, ps, bs⟩ := r
        cases hs : (y.cp n).applyAll os with
        | none => simp [hr, hs, Except.map] at h
        | some s =>
          simp [hr, hs, Except.map] at h
          subst h
          have hbs : bs = [] := by
            by_contra hne
            obtain ⟨tvs, rfl⟩ := cpOps_bulk hr hne
            obtain ⟨⟨g, hg⟩, -⟩ := cpAt_intr hcp
            have hP := hc n
            simp only [Program.noBulk, List.all_eq_true] at hP
            simpa [Intrinsic.bulkCopy, Bulk.copies] using hP _ hg
          intro m
          by_cases e : m = n <;> simp [pass, e, hy, hbs]
  · unfold fire at h
    cases hr : y.fireOA L c pick n with
    | error e => simp [hr, Except.map] at h
    | ok r =>
      rcases r with _ | r
      · simp [hr, Except.map] at h
      simp [hr, Except.map] at h
      subst h
      exact hy
  · unfold land at h
    cases hs : (y.cp n).landJob j with
    | none => simp [hs, pure, Except.pure] at h
    | some s =>
      simp only [hs] at h
      cases hr : y.landMem c n j s with
      | error e => simp [hr, Except.map] at h
      | ok r =>
        simp [hr, Except.map] at h
        subst h
        exact hy
  · simp [landBulk, hy n, pure, Except.pure] at h

/-- **Under a program with no bulk copy, every run is a run of `PlainStep`s**, for every launch,
contexts whose programs have `Program.noBulk`, choice of the elected lane and states: from a state
with no bulk copy in flight, every state reachable by `AGrid.Step` is reachable by
`AGrid.PlainStep`s and has no bulk copy in flight (`Step.bulk_nil`). -/
theorem reach_plain (hc : ∀ n, (c n).prog.noBulk = true) {y z : AGrid} (hy : ∀ n, y.bulk n = [])
    (h : ReflTransGen (Step L c pick) y z) :
    ReflTransGen (PlainStep L c pick) y z ∧ ∀ n, z.bulk n = [] := by
  induction h with
  | refl => exact ⟨.refl, hy⟩
  | tail _ hs ih => exact ⟨ih.1.tail ⟨hs, ih.2⟩, hs.bulk_nil hc ih.2⟩

/-- **Every run of a start of a program with no bulk copy is a run of `PlainStep`s**, for every
program with `Program.noBulk`, kernel, launch, arguments, memory, address choice, oracle, choice of
the elected lane and objects (`reach_plain` from `AGrid.init`, which has no bulk copy in
flight). -/
theorem start_plain {prog : Program} {fn : Func} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g₀ : Grid} {o : Objs} {z : AGrid}
    (h : Grid.start prog fn L args m ch ω = .ok (g₀, c)) (hP : prog.noBulk = true)
    (hz : ReflTransGen (Step L c pick) (init ⟨g₀, o⟩) z) :
    ReflTransGen (PlainStep L c pick) (init ⟨g₀, o⟩) z :=
  (reach_plain (fun n => (Grid.start_ctx h n).1 ▸ hP) (fun _ => rfl) hz).1

variable (L c pick) in
/-- The state `y₀` of the grid with its copies is race free, for launch `L`, contexts `c` and the
choice `pick` of the elected lane: no state reachable from `y₀` by `AGrid.Step` has a trace the
core's `racy` calls racy (the clause `raceFree` of `OGrid.Sound` over `AGrid.Step`). -/
def RaceFree (y₀ : AGrid) : Prop :=
  ∀ z, ReflTransGen (Step L c pick) y₀ z →
    MojoProof.Core.racy sig (z.og.g.mem.trace.map (Event.toCore L)).reverse = false

/-- **A grid with no copy statement is at none**, for every contexts whose programs have
`Program.noCp`, state whose grid's threads run functions with `Func.noCp`, and thread number:
`cpAt` is `none` (`Thread.asmAt_stmt`, `cpAt_intr`). -/
theorem cpAt_none (hc : ∀ n, (c n).prog.noCp = true) {y : AGrid} (hg : y.og.g.FnsAll Func.noCp)
    (n : Nat) : y.cpAt c n = none := by
  cases hcp : y.cpAt c n with
  | none => rfl
  | some r =>
    obtain ⟨t, f, op⟩ := r
    have hP := hc n
    simp only [Program.noCp, Bool.and_eq_true, List.all_eq_true] at hP
    cases op with
    | intr i tvs =>
      obtain ⟨⟨g, hg'⟩, hi⟩ := cpAt_intr hcp
      simpa [hi] using hP.1 _ hg'
    | asm a tvs =>
      obtain ⟨hn, ha, ho⟩ := cpAt_asm hcp
      obtain ⟨fn, hfn, b, hb, st, hst, _, _, se, tp, k, _, hi, he⟩ := Thread.asmAt_stmt ha
      have hs : st.noCp = true :=
        Array.all_eq_true'.1 (Array.all_eq_true'.1 (hg n _ hn fn hfn) b hb) st hst
      simp [Stmt.noCp, hi, he, ho] at hs

/-- **A step from a state with no copy is the copy-free state of a step with the objects**, for
every launch, contexts, choice of the elected lane, state `x` of the grid with its objects and
state `z`: if no thread of `AGrid.init x` is at a `cp.async` statement and no waiting thread of
`x` waits at an object operation (`Intrinsic.objOp`), a step from `AGrid.init x` to `z` is
`AGrid.init` of an `OGrid.Step` from `x`. -/
theorem step_init {x : OGrid} {z : AGrid} (hn : ∀ n, (init x).cpAt c n = none)
    (hf : ∀ (n : Nat) t (i : Intrinsic) args fn, x.g.threads[n]? = some (.wait t i args fn) →
      i.objOp = false)
    (h : Step L c pick (init x) z) : ∃ x', OGrid.Step L c pick x x' ∧ z = init x' := by
  obtain ⟨n, h | h | ⟨j, h⟩ | ⟨i, h⟩⟩ := h
  · unfold advance at h
    simp only [hn n] at h
    cases hr : x.advance L c n with
    | error e => simp [init, hr, Except.map] at h
    | ok r =>
      rcases r with _ | x'
      · simp [init, hr, Except.map] at h
      simp [init, hr, Except.map] at h
      exact ⟨x', ⟨n, .inl hr⟩, h.symm⟩
  · have ho : (init x).fireOA L c pick n =
        (x.fire L c pick n).map (Option.map (·, fun _ => [])) := by
      unfold fireOA
      split
      next t mb p fn' hw =>
        have := hf n t (.mbarrier mb) [p] fn' hw
        cases mb <;> first | exact absurd this (by decide) | rfl
      next => rfl
    unfold fire at h
    rw [ho] at h
    cases hr : x.fire L c pick n with
    | error e => simp [hr, Except.map] at h
    | ok r =>
      rcases r with _ | x'
      · simp [hr, Except.map] at h
      simp [hr, Except.map] at h
      exact ⟨x', ⟨n, .inr hr⟩, h.symm⟩
  · simp [land, init, NAsync.init, NAsync.landJob, NAsync.eraseIn, pure, Except.pure] at h
  · simp [landBulk, init, pure, Except.pure] at h

/-- **At no object operation and no copy statement, the grid with its copies runs as the grid
with its objects**, for every launch, choice of the elected lane, contexts whose programs have
`Program.noObj` and `Program.noCp`, grid whose threads run functions with `Func.noObj` and
`Func.noCp` and wait at their calls, and objects with no named-barrier arrival pending: every
state reachable by `AGrid.Step` from `AGrid.init ⟨g, o⟩` is `AGrid.init` of a state reachable by
`OGrid.Step` from `⟨g, o⟩` (`step_init`, `cpAt_none`, `OGrid.reach_plain`). -/
theorem reach_init (hc : ∀ n, (c n).prog.noObj = true) (hp : ∀ n, (c n).prog.noCp = true)
    {g : Grid} {o : Objs} (hg : g.FnsAll Func.noObj) (hg' : g.FnsAll Func.noCp)
    (ha : g.AtCalls c) (ho : o.Idle) {z : AGrid}
    (h : ReflTransGen (Step L c pick) (init ⟨g, o⟩) z) :
    ∃ x, ReflTransGen (OGrid.Step L c pick) ⟨g, o⟩ x ∧ z = init x := by
  have fns : ∀ n, ∀ fn ∈ (c n).prog.module.funcs, fn.noCp = true := fun n fn hfn => by
    have := hp n
    simp only [Program.noCp, Bool.and_eq_true, Array.all_eq_true_iff_forall_mem] at this
    exact this.2 fn hfn
  induction h with
  | refl => exact ⟨_, .refl, rfl⟩
  | tail _ hs ih =>
    obtain ⟨x, hx, rfl⟩ := ih
    obtain ⟨hr, e⟩ := (OGrid.reach_plain hc hg ha ho).1 hx
    have hf := Grid.reach_fnsAll (OGrid.fns_of hc) hr hg
    have hac := Grid.reach_atCalls hr ha
    obtain ⟨x', hs', rfl⟩ := step_init (cpAt_none hp (Grid.reach_fnsAll fns hr hg'))
      (OGrid.plain_of hc hf hac · |>.2) hs
    exact ⟨x', hx.tail hs', rfl⟩

/-- **At a start of a program with no object operation and no copy statement, the grid with its
copies runs as the grid with its objects**, for every program with `Program.noObj` and
`Program.noCp`, kernel, launch, arguments, memory, address choice, oracle and choice of the
elected lane: every state reachable by `AGrid.Step` from `AGrid.init` of the start's grid with no
objects is `AGrid.init` of a state reachable by `OGrid.Step` (`reach_init` at
`Grid.start_noObj`). -/
theorem start_init {prog : Program} {fn : Func} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g₀ : Grid} {z : AGrid}
    (h : Grid.start prog fn L args m ch ω = .ok (g₀, c)) (hP : prog.noObj = true)
    (hC : prog.noCp = true) (hz : ReflTransGen (Step L c pick) (init ⟨g₀, Objs.empty⟩) z) :
    ∃ x, ReflTransGen (OGrid.Step L c pick) ⟨g₀, Objs.empty⟩ x ∧ z = init x :=
  have ⟨hc, hg, hac⟩ := Grid.start_noObj h hP
  reach_init hc (fun n => (Grid.start_ctx h n).1 ▸ hC) hg
    (Grid.start_fnsAll h (by simp only [Program.noCp, Bool.and_eq_true] at hC; exact hC.2)) hac
    Objs.empty_idle hz

end AGrid

/-- Kernel `fn` of `prog`, launched with `L` on arguments `args` and memory `m`, is race free on
the grid with its copies: for every address choice `ch` and oracle that `adm` admits, the launch
starts and, at every choice of the elected lane, `AGrid.init` of its grid with no objects
(`Objs.empty`) is race free (`AGrid.RaceFree`). `Kernel.OSound`'s race freedom over the grid with
its copies; `Kernel.OSound.araceFree` gives it at no object operation and no copy statement. -/
def Kernel.ARaceFree (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem)
    (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) : Prop :=
  ∀ ch oracle, adm ch oracle → ∃ g c, Grid.start prog fn L args m ch oracle = .ok (g, c) ∧
    ∀ pick, AGrid.RaceFree L c pick (AGrid.init ⟨g, Objs.empty⟩)

/-- **A kernel sound with its objects, with no object operation and no copy statement, is race
free on the grid with its copies**, for every program with `Program.noObj` and `Program.noCp`,
kernel, launch, arguments, memory, admission, observation and relation: `Kernel.OSound` gives
`Kernel.ARaceFree` (`AGrid.start_init`, the race freedom of `OGrid.Sound`). -/
theorem Kernel.OSound.araceFree {β : Type} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {obs : Mem → Option β} {R : β → Prop} (h : Kernel.OSound prog fn L args m adm obs R)
    (hP : prog.noObj = true) (hC : prog.noCp = true) : Kernel.ARaceFree prog fn L args m adm :=
  fun ch ω ha => by
    obtain ⟨g, c, hs, hS⟩ := h ch ω ha
    refine ⟨g, c, hs, fun pick z hz => ?_⟩
    obtain ⟨x, hx, rfl⟩ := AGrid.start_init hs hP hC hz
    exact (hS pick).raceFree x hx

end MojoProof.Sem

namespace MojoProof.Bridge

open GPUCore

/-- **A race-free kernel with no bulk copy has allowed GPUCore candidates at every state of the
grid with its copies**, for every program with `LLVM.Program.noBulk`, kernel, launch, arguments,
memory and admission with `Sem.Kernel.ARaceFree`, and every admitted address choice and oracle:
the start succeeds, and at every choice of the elected lane every state reachable by
`Sem.AGrid.Step` (bulk landings included, none being possible) has the candidates of
`agrid_allowed` (at `AGrid.start_plain` and the race freedom). No premise on the run. -/
theorem kernel_agrid {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    (h : Sem.Kernel.ARaceFree prog fn L args m adm) (hb : prog.noBulk = true)
    {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} (ha : adm ch ω) :
    ∃ g₀ c, Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) ∧
      ∀ pick z, Relation.ReflTransGen (Sem.AGrid.Step L c pick)
          (Sem.AGrid.init ⟨g₀, Sem.Objs.empty⟩) z →
        (∀ opt, (ofGrid L z.og.g).toCand.Allowed opt) ∧
          (ofGridA L z.og.g).toCand.AMDConsistent ∧ ¬ (ofGridA L z.og.g).toCand.HsaRace :=
  let ⟨g₀, c, hs, hS⟩ := h ch ω ha
  ⟨g₀, c, hs, fun pick z hz => agrid_allowed hs (Sem.AGrid.start_plain hs hb hz) (hS pick z hz)⟩

/-- The event maps by `f` of the runs over the grid with its copies of kernel `fn` of `prog`
launched with `L` on `args` and `m`: the interleavings `f L z.og.g` of the states `z` reachable by
`Sem.AGrid.PlainStep`s (no bulk copy in flight, docs/TRUST.md T43) from `AGrid.init` of the start's
grid with no object, at every address choice and oracle that `adm` admits and every choice of the
elected lane. For a program with `LLVM.Program.noBulk` these are all its runs
(`AGrid.start_plain`). -/
def arunsOf (f : Sem.Launch → Sem.Grid → PTX.Interleaving) (prog : LLVM.Program)
    (fn : LLVM.Func) (L : Sem.Launch) (args : List Sem.Val) (m : Sem.Mem)
    (adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop) : Set PTX.Interleaving :=
  {tr | ∃ ch ω g₀ c pick z, adm ch ω ∧ Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) ∧
    Relation.ReflTransGen (Sem.AGrid.PlainStep L c pick) (Sem.AGrid.init ⟨g₀, Sem.Objs.empty⟩) z ∧
      tr = f L z.og.g}

/-- The PTX program of kernel `fn` of `prog` launched with `L` on `args` and `m` under `adm`, over
the grid with its copies: its candidates at every GPUCore launch are those of the valid event maps
(`ofGrid`) of its runs (`arunsOf`, `PTX.Prog.ofTraces`). The GPUCore launch is not read. -/
def kernelAProg (prog : LLVM.Program) (fn : LLVM.Func) (L : Sem.Launch) (args : List Sem.Val)
    (m : Sem.Mem) (adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop) : PTX.Prog :=
  PTX.Prog.ofTraces fun _ => arunsOf ofGrid prog fn L args m adm

/-- The PTX program of `kernelAProg` read by the AMD event map (`ofGridA`). -/
def kernelAProgA (prog : LLVM.Program) (fn : LLVM.Func) (L : Sem.Launch) (args : List Sem.Val)
    (m : Sem.Mem) (adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop) : PTX.Prog :=
  PTX.Prog.ofTraces fun _ => arunsOf ofGridA prog fn L args m adm

/-- **The PTX program of a kernel race free on the grid with its copies is consistent under
`PTX95`**, for every program, kernel, launch, arguments, memory and admission with
`Sem.Kernel.ARaceFree`, every observations `O` of its PTX program over the grid with its copies
(`kernelAProg`), option `o`, GPUCore launch and execution `X` of the program in `ptxSpace`: `X`
satisfies the clauses of `PTX95 o` (`PTX95.tsc` at `trace_noRace`, the trace facts of
`AGrid.start_reach_fits`). -/
theorem kernel_agrid_consistent {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    (h : Sem.Kernel.ARaceFree prog fn L args m adm)
    {O : PTX.SpaceObs (kernelAProg prog fn L args m adm)} {o : PTXOptions} {K : Launch}
    (X : (PTX.ptxSpace (kernelAProg prog fn L args m adm) O).Exec K) :
    (PTX95 (kernelAProg prog fn L args m adm) O o).Consistent X := by
  obtain ⟨tr, ⟨ch, ω, g₀, c, pick, z, ha, hs, hz, rfl⟩, hv, hX⟩ := X.2
  obtain ⟨g₀', c', hs', hS⟩ := h ch ω ha
  obtain ⟨rfl, rfl⟩ := Prod.mk.inj (Except.ok.inj (hs.symm.trans hs'))
  have hz' := Relation.ReflTransGen.mono (fun _ _ (hs : Sem.AGrid.PlainStep L c pick _ _) => hs.1)
    _ _ hz
  refine PTX95.tsc X hX hv ?_
  rw [hX]
  have hf := Sem.AGrid.start_reach_fits hs hz'
  exact trace_noRace hf.1 hf.2 (hS pick z hz') _ _

/-- **`AMD` applies to a kernel race free on the grid with its copies whose atomics are aligned,
and its executions are consistent**, for every program, kernel, launch, arguments, memory and
admission with `Sem.Kernel.ARaceFree` such that every state reachable by `Sem.AGrid.PlainStep`s at
every admitted run and choice of the elected lane has its `atomicrmw` accesses aligned in their
blocks (`hal`, `AtomicsAligned`), every observations `O` of its AMD-read PTX program over the grid
with its copies (`kernelAProgA`) and GPUCore launch `K`: `AMD` applies at `K` (`AMDWellDefined`)
and every execution of the program in `ptxSpace` satisfies `AMD`'s clauses (`traces_amdContract`
at the race freedom and the trace facts of `AGrid.start_reach_fits`), as `kernel_amdContract`
over the grid's steps. -/
theorem kernel_agrid_amd {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    (h : Sem.Kernel.ARaceFree prog fn L args m adm)
    (hal : ∀ ch ω g₀ c pick z, adm ch ω → Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) →
      Relation.ReflTransGen (Sem.AGrid.PlainStep L c pick) (Sem.AGrid.init ⟨g₀, Sem.Objs.empty⟩) z →
        AtomicsAligned z.og.g.mem.trace.reverse)
    {O : PTX.SpaceObs (kernelAProgA prog fn L args m adm)} {K : Launch} :
    (AMD (kernelAProgA prog fn L args m adm) O).Applies K ∧
      ∀ X : (PTX.ptxSpace (kernelAProgA prog fn L args m adm) O).Exec K,
        (AMD (kernelAProgA prog fn L args m adm) O).Consistent X :=
  traces_amdContract fun _ htr => by
    obtain ⟨ch, ω, g₀, c, pick, z, ha, hs, hz, e⟩ := htr
    obtain ⟨g₀', c', hs', hS⟩ := h ch ω ha
    obtain ⟨rfl, rfl⟩ := Prod.mk.inj (Except.ok.inj (hs.symm.trans hs'))
    have hz' := Relation.ReflTransGen.mono
      (fun _ _ (hs : Sem.AGrid.PlainStep L c pick _ _) => hs.1) _ _ hz
    have hf := Sem.AGrid.start_reach_fits hs hz'
    exact ⟨z.og.g, e, hf.1, hf.2, hS pick z hz', hal ch ω g₀ c pick z ha hs hz⟩

/-- **Every state a start of a program without object operation, copy statement or `atomicrmw`
reaches over the grid with its copies has its atomics aligned**, for every program with
`LLVM.Program.noObj`, `LLVM.Program.noCp` and `LLVM.Program.noRmw`, kernel, launch, arguments,
memory, address choice, oracle and choice of the elected lane (`ostart_aligned` at
`Sem.AGrid.start_init`). -/
theorem astart_aligned {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} {g₀ : Sem.Grid}
    {c : ℕ → Sem.Ctx} {pick : ℕ → ℕ → ℕ} {z : Sem.AGrid}
    (h : Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c)) (hP : prog.noObj = true)
    (hC : prog.noCp = true) (hR : prog.noRmw = true)
    (hz : Relation.ReflTransGen (Sem.AGrid.PlainStep L c pick)
      (Sem.AGrid.init ⟨g₀, Sem.Objs.empty⟩) z) :
    AtomicsAligned z.og.g.mem.trace.reverse := by
  obtain ⟨x, hx, rfl⟩ := Sem.AGrid.start_init h hP hC
    (Relation.ReflTransGen.mono (fun _ _ (hs : Sem.AGrid.PlainStep L c pick _ _) => hs.1) _ _ hz)
  exact ostart_aligned h hP hR hx

end MojoProof.Bridge
