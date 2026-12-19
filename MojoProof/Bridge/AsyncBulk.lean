import MojoProof.Bridge.AsyncLog

/-!
# The grid with its bulk copies, logged for the async proxy

BUGS.md B8400's second and third layers: `AGrid` with a log of each bulk copy's issue, landing
and of each mbarrier wait, the map of a logged state to an async interleaving of
GPUCore/PTXAsync.lean, and the PTX95 allowance of every logged state of every run, bulk copies
included, from a race freedom on the async interleaving. No definition or statement of
MojoProof/Sem/AsyncGrid.lean, of the bridge or of MojoProof/Bridge/AsyncLog.lean changes.

## The events, by construction

* `Bridge.Sync x y`: the labels `x` and `y` synchronize as an arrive and a wait of one barrier,
  phase and CTA (`Cand.BarSW` on labels).
* `Bridge.rel a b`, `Bridge.single l e`, `Bridge.Ok l e`: what the event `e` after the events `l`
  needs, pair by pair (`rel`: the clauses `TxLast`, `TxMbar`, `TxThread` and `Interleaving.Valid`'s
  barrier order on each pair) and alone (`single`: `AccAsync`, and `Issued`'s issue before it).
* `Bridge.push l e`: `e` after `l` when `Ok l e`; otherwise an access of a job is read as a generic
  event (its label with no proxy), a generic event as itself, either at a phase no event of `l` has
  when it would arrive at a barrier phase a wait of `l` saw, and an issue or a complete-tx is
  dropped. `Bridge.build`: `push` over a list of candidate events.
* `Bridge.build_eq_of_ok`: `build` is the list of candidates when each is `Ok` after those before
  it.
* `Bridge.Good`, `Bridge.good_build`: every built list meets `rel` on each ordered pair and
  `single` at each event; `Bridge.clauses_build` and `Bridge.valid_build`: so **for every list of
  candidates**, the async interleaving of the built events (`Bridge.ofEvs`) satisfies the five
  async clauses (`AInterleaving.Clauses`) and its generic image is valid
  (`Interleaving.Valid`, the mbarrier phases included).

## The log and its events

* `Sem.AGrid.AItem`: a log item: the issue of a bulk copy (its trace position, its job number,
  its thread and the copy), its landing (its trace position, job number, copy and the phase its
  mbarrier object is in), and a completed mbarrier wait (its trace position, thread, object
  address and the phase it saw completed: the object's phase less one, `MbarState.parityDone`;
  a wait passing at phase 0, which saw no phase completed, is not logged).
* `Sem.AGrid.LBStep`: a step of the grid with this log: a step that is no bulk landing adds the
  issues of the bulk copies it starts (`AGrid.cpOps`' copies, `issueItems`) and the mbarrier
  waits it completes (`Objs.log`'s new waits, `waitItems`); a bulk landing adds its landing, of the
  oldest copy of the thread not landed at its index (`jobAt`). `LBStep.step` and `Step.lbstep`:
  the logged runs are the runs (`lbreach_step`, `reach_lbstep`).
* `Bridge.cands`, `Bridge.ofBulk`: the candidate events of a logged state: position by position
  of the trace, the issues and waits logged there, then the position's tagged events
  (`Bridge.tags`), each generic, except that the two of a landing are accesses of its job through
  the async proxy, the write followed by the job's complete-tx on the copy's mbarrier at the phase
  logged; then the items logged past the trace. Its async interleaving is `ofEvs` of `build` of
  them. An mbarrier object at address `a` is the barrier `a + 1` of its CTA (the trace's barriers
  are barrier 0), its complete-tx an arrive there (`AEv.label`), its wait a generic `barWait`
  there (docs/TRUST.md, T44).

Theorems, for every launch and every logged state (no run premise):

* `Bridge.ofBulk_clauses`, `Bridge.ofBulk_valid`: (b) and (c) of B8400's plan.
* `Bridge.gen_ofBulk`: (a): the trace events of the async interleaving (`Bridge.gproj`: its
  events at barrier 0, the accesses with no proxy) are the PTX interleaving of the grid
  (`Bridge.ofGrid`).
* `Bridge.ofBulk_allowed`: with no racing pair of overlapping writes in its generic image
  (`Bridge.WWFree`, the premise of `tsc_ww`), the async interleaving is `AInterleaving.Allowed`
  at the option. `Bridge.wwFree_of_disjoint`: two distinct writes never sharing a byte
  (`Bridge.WWDisjoint`, decidable) suffice.
* `Bridge.wwFree_of_base`: overlapping writes in trace order at one view and proxy, related by a
  relation inside base causality within one CTA, do not race (`WWFree`).
* `Bridge.wwFree_of_ord`: the proxy-aware race check `Bridge.WWOrd` (decidable) gives `WWFree`:
  every two overlapping writes, in trace order, through one proxy at one view and ordered by
  program order or by one barrier synchronization between program-order paths (`Bridge.Ord1`,
  the complete-tx of a bulk copy and a wait of its phase included), two async writes (bulk
  landings) by the synchronization alone (`Bridge.Sw1`, B8581); `Bridge.ord_of_disjoint`:
  `WWDisjoint` meets it, so `wwFree_of_disjoint` is its corollary.
* `Bridge.agrid_bulk_aallowed`: so at every state of every run of `LBStep` from `AGrid.init`.
* `Sem.Kernel.ABulkRaceFree`, `Bridge.kernel_agrid_bulk` (MojoProof/Bridge/BulkOk.lean): a kernel
  all of whose logged runs' async interleavings are `WWFree` at every option has, at every admitted
  choice, every state of every `AGrid.Step` run reached by a logged run whose async interleaving is
  `Allowed` at every option, bulk copies included. `Core.racy` does not give the premise: it reads a
  landing's accesses as the issuing thread's in program order, through the generic proxy, so it does
  not see a generic write and an async write of one byte race (PTX95's `PPBase` orders no two
  accesses of different proxies). `Sem.Kernel.ABulkOrd`, `Sem.Kernel.ABulkOrd.raceFree`: a kernel
  all of whose logged states pass `WWOrd` has `ABulkRaceFree`; that premise, over all runs, is the
  one left, and no corpus kernel has it proved.

MojoProofTest/BridgeBulk.lean has the instance: the bulk copy kernel of MojoProofTest/AsyncGrid.lean
on one thread, logged step by step: its log has the issue, the landing and the wait, the built
events are the candidates (no guard fires), the clauses hold, its writes are disjoint
(`WWDisjoint`), and a mutant log (each issue after its landing) is refused. One example, decided by
evaluation. MojoProof/Bridge/BulkOk.lean proves that `build` keeps every candidate of every logged
run from `AGrid.init` at contexts numbering the threads in their blocks (`Bridge.init_ok`). It
failed before the phase-0 rule of `waitItems`: a wait passing at phase 0 was logged at phase 0, and
a later landing's complete-tx at phase 0 was an arrive after a wait it synchronizes with, so `build`
dropped it (MojoProofTest/BridgeBulk.lean's `bulkPCheck`, one run).

Not here: the other mbarrier arrive-ons (`mbarrier.arrive`, its expect-tx form,
`cp.async.mbarrier.arrive`) and the named and cluster barriers as events (fewer synchronizations:
`WWFree` is harder to meet, never easier); expect-tx; `fence.proxy.async`.
-/

namespace MojoProof.Sem

open Relation

namespace AGrid

/-- An item of the bulk log of `AGrid.LBStep`: the issue of the bulk copy `b` by thread `n`
(`who` `w`) as job `job`, at trace position `pos`; the landing of job `job`, copy `b`, its
mbarrier object in phase `ph`, at trace position `pos` (its read the trace event there, its write
the next); a completed wait of thread `w` on the mbarrier object at address `mb`, which saw phase
`ph` completed, at trace position `pos`. -/
inductive AItem where
  /-- A bulk copy's issue. -/
  | issue (pos job n : Nat) (w : Who) (b : BulkJob)
  /-- A bulk copy's landing. -/
  | land (pos job : Nat) (b : BulkJob) (ph : Nat)
  /-- A completed mbarrier wait. -/
  | wait (pos : Nat) (w : Who) (mb ph : Nat)

/-- The trace position of an item. -/
def AItem.pos : AItem → Nat
  | .issue p .. | .land p .. | .wait p .. => p

/-- The number of issues in the log `ms`. -/
def nIssued (ms : List AItem) : Nat :=
  (ms.filter fun | .issue .. => true | _ => false).length

/-- The issues of the bulk copies a step from `y` to `z` starts, numbered after those of `ms`:
each thread's copies in flight past those of `y`, at `y`'s trace length. -/
def issueItems (c : Nat → Ctx) (y z : AGrid) (ms : List AItem) : List AItem :=
  let new := (List.range z.og.g.threads.size).flatMap fun n =>
    ((z.bulk n).drop (y.bulk n).length).map (n, ·)
  new.zipIdx.map fun ((n, b), i) => .issue y.og.g.mem.trace.length (nIssued ms + i) n (c n).who b

/-- The completed mbarrier waits a step from `y` to `z` adds to the objects' log, oldest first,
at `z`'s trace length, each with the phase before its object's phase in `z`; none when that
phase is 0 (a wait on the parity of the phase before phase 0 passes with no phase completed, so
it synchronizes with nothing: `MbarState.acquires`). -/
def waitItems (c : Nat → Ctx) (y z : AGrid) : List AItem :=
  ((z.og.o.log.take (z.og.o.log.length - y.og.o.log.length)).reverse.filterMap fun e =>
    match e.obj, e.arrive with
    | .mbar k a, false =>
      (z.og.o.mbar k a).bind fun s => if 0 < s.phase then
        some (.wait z.og.g.mem.trace.length (c e.who).who a (s.phase - 1)) else none
    | _, _ => none)

/-- Whether the log `ms` has a landing of job `j`. -/
def landed (ms : List AItem) (j : Nat) : Bool :=
  ms.any fun | .land _ j' _ _ => j' == j | _ => false

/-- The job and copy of an issue by thread `n`; none for any other item. -/
def AItem.own (n : Nat) : AItem → Option (Nat × BulkJob)
  | .issue _ j n' _ b => if n' = n then some (j, b) else none
  | _ => none

/-- The bulk copies of thread `n` in flight by the log `ms`: the jobs and copies of its issues in
`ms` with no landing in `ms`, oldest first. -/
def flight (ms : List AItem) (n : Nat) : List (Nat × BulkJob) :=
  (ms.filterMap (AItem.own n)).filter fun p => !landed ms p.1

/-- The job of thread `n`'s bulk copy at index `i` of those in flight: the `i`-th of its issued
jobs in `ms` with no landing in `ms` (`flight`). -/
def jobAt (ms : List AItem) (n i : Nat) : Nat := ((flight ms n).map Prod.fst).getD i 0

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- A step of the grid with its copies and its bulk log, for launch `L`, contexts `c` and the
choice `pick` of the elected lane: an `AGrid.Step` to a state no bulk landing reaches adds the
issues and waits of the step (`issueItems`, `waitItems`), and the landing of thread `n`'s bulk
copy `b` (at index `i` of those in flight) adds its landing. -/
inductive LBStep (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) :
    AGrid × List AItem → AGrid × List AItem → Prop
  /-- A step that is no bulk landing logs its issues and waits. -/
  | keep {y z : AGrid} {ms : List AItem} (h : Step L c pick y z)
      (hn : ∀ n i, y.landBulk c n i ≠ .ok (some z)) :
      LBStep L c pick (y, ms) (z, ms ++ issueItems c y z ms ++ waitItems c y z)
  /-- A bulk landing logs its landing. -/
  | bulk {y z : AGrid} {ms : List AItem} {n i : Nat} {b : BulkJob}
      (hb : (y.bulk n)[i]? = some b) (h : y.landBulk c n i = .ok (some z)) :
      LBStep L c pick (y, ms) (z, ms ++ [.land y.og.g.mem.trace.length (jobAt ms n i) b
        (((y.og.o.mbar b.cta b.mbar).map (·.phase)).getD 0)])

/-- **Every logged step is a step**, for every launch, contexts, choice and logged states. -/
theorem LBStep.step {x x' : AGrid × List AItem} (h : LBStep L c pick x x') :
    Step L c pick x.1 x'.1 := by
  cases h with
  | keep h _ => exact h
  | bulk _ h => exact ⟨_, .inr (.inr (.inr ⟨_, h⟩))⟩

/-- **Every step is a logged step at every log**, for every launch, contexts, choice, states and
log. -/
theorem Step.lbstep {y z : AGrid} (h : Step L c pick y z) (ms : List AItem) :
    ∃ ms', LBStep L c pick (y, ms) (z, ms') := by
  by_cases hb : ∃ n i, y.landBulk c n i = .ok (some z)
  · obtain ⟨n, i, hl⟩ := hb
    rcases e : (y.bulk n)[i]? with _ | b
    · simp [landBulk, e, pure, Except.pure] at hl
    · exact ⟨_, .bulk e hl⟩
  · exact ⟨_, .keep h fun n i e => hb ⟨n, i, e⟩⟩

/-- **The logged runs are runs**, for every launch, contexts, choice and logged states. -/
theorem lbreach_step {x x' : AGrid × List AItem} (h : ReflTransGen (LBStep L c pick) x x') :
    ReflTransGen (Step L c pick) x.1 x'.1 := by
  induction h with
  | refl => exact .refl
  | tail _ hs ih => exact ih.tail hs.step

/-- **Every run is a logged run from every log**, for every launch, contexts, choice, states and
log. -/
theorem reach_lbstep {y z : AGrid} (h : ReflTransGen (Step L c pick) y z) (ms : List AItem) :
    ∃ ms', ReflTransGen (LBStep L c pick) (y, ms) (z, ms') := by
  induction h with
  | refl => exact ⟨ms, .refl⟩
  | tail _ hs ih =>
    obtain ⟨ms₁, h₁⟩ := ih
    obtain ⟨ms₂, h₂⟩ := hs.lbstep ms₁
    exact ⟨ms₂, h₁.tail h₂⟩

end AGrid

end MojoProof.Sem

namespace MojoProof.Bridge

open GPUCore Relation
open PTX (AEv Label)

/-! ## The events, by construction -/

/-- The labels `x` and `y` synchronize as an arrive and a wait (`Cand.BarSW` on labels): `x` an
arrive and `y` a wait of one barrier and phase, of threads of one CTA. -/
def Sync (x y : Label) : Prop :=
  x.kind = .barArrive ∧ y.kind = .barWait ∧ x.bar = y.bar ∧ x.phase = y.phase ∧ x.SameCta y

/-- `Sync` is decidable. -/
instance (x y : Label) : Decidable (Sync x y) := by
  unfold Sync PTX.Label.SameCta PTX.Label.SameCluster; infer_instance

/-- What the event `b` after the event `a` needs: no access of a job after its complete-tx
(`TxLast`); a complete-tx after an issue of its job on the issue's mbarrier (`TxMbar`); an issue
after no access or complete-tx of its job (`TxMbar`, `TxThread`); an access or complete-tx after
an issue of its job by the issue's thread (`TxThread`); no arrive after a wait it synchronizes
with (`Interleaving.Valid`). -/
def rel (a b : AEv) : Bool :=
  (a.tx?.all fun p => b.acc? != some p.1) &&
  (a.issued?.all fun p => b.tx?.all fun q => q.1 != p.1 || q.2 == p.2) &&
  (b.issued?.all fun p => a.job? != some p.1) &&
  (a.issued?.all fun p => b.job?.all fun j => j != p.1 || b.label.tid == a.label.tid) &&
  !decide (Sync b.label a.label)

/-- What the event `e` after the events `l` needs alone: an access of a job is a memory access
through the async proxy (`AccAsync`), and an access or complete-tx of a job follows an issue of
it in `l` (`Issued`). -/
def single (l : List AEv) (e : AEv) : Prop :=
  (e.acc?.isSome = true → (e.label.kind = .read ∨ e.label.kind = .write ∨ e.label.kind = .rmw) ∧
    e.label.proxy = some .async) ∧
  (e.job?.all fun j => l.any fun a => a.issued?.map Prod.fst == some j) = true

/-- The event `e` may follow the events `l`: `rel` with each of them, and `single`. -/
def Ok (l : List AEv) (e : AEv) : Prop := (∀ a ∈ l, rel a e = true) ∧ single l e

/-- `Ok` is decidable. -/
instance (l : List AEv) (e : AEv) : Decidable (Ok l e) := by
  unfold Ok single; infer_instance

/-- A phase no event of `l` has: one past the sum of their phases. -/
def fresh (l : List AEv) : ℕ := (l.map fun a => a.label.phase).sum + 1

/-- The generic event of label `x` after the events `l`: at `x`'s phase when `x` synchronizes with
no event of `l` as an arrive after its wait (`Sync`), at a phase no event of `l` has
(`fresh`) otherwise. -/
def genOf (l : List AEv) (x : Label) : AEv :=
  .gen (if ∀ a ∈ l, ¬ Sync x a.label then x else { x with phase := fresh l })

/-- The events `l` followed by the event `e`: `e` when `Ok l e`; otherwise a generic event of `e`'s
label (`genOf`, with no proxy for an access of a job) when `e` is generic or an access, and nothing
when it is an issue or a complete-tx. -/
def push (l : List AEv) (e : AEv) : List AEv :=
  if Ok l e then l ++ [e] else
    match e with
    | .gen x => l ++ [genOf l x]
    | .acc _ x => l ++ [genOf l { x with proxy := none }]
    | _ => l

/-- The events built from the candidates `cs`: `push` of each, in order, from none. On every logged
run from `AGrid.init` with the empty log, at contexts numbering the threads in their blocks, no
fallback of `push` fires: `build` of the candidates is them (`Bridge.init_ok`,
MojoProof/Bridge/BulkOk.lean, and `build_eq_of_ok`). The fallback stays for other lists, at which
`good_build` and the theorems on `ofBulk` read below hold with no premise on the run. -/
def build (cs : List AEv) : List AEv := cs.foldl push []

/-- The async interleaving of the events `l`, in order, with no dependencies. -/
def ofEvs (l : List AEv) : PTX.AInterleaving :=
  ⟨l.length, fun i => l[i.1]'i.2, fun _ _ => False, fun _ _ => False⟩

/-- The events `l` meet `rel` on each ordered pair and `single` at each event. -/
structure Good (l : List AEv) : Prop where
  /-- `Good` from `rel` on each ordered pair and `single` at each event. -/
  mk ::
  /-- `rel` on each ordered pair. -/
  pw : l.Pairwise fun a b => rel a b = true
  /-- `single` at each event, after those before it. -/
  one : ∀ i (h : i < l.length), single (l.take i) l[i]

/-- No events are good. -/
theorem good_nil : Good [] := ⟨.nil, fun _ h => absurd h (Nat.not_lt_zero _)⟩

/-- A good list followed by an event meeting `rel` with each of its events and `single` is good. -/
theorem good_append {l : List AEv} {e : AEv} (hl : Good l) (hr : ∀ a ∈ l, rel a e = true)
    (hs : single l e) : Good (l ++ [e]) := by
  refine ⟨List.pairwise_append.2 ⟨hl.pw, List.pairwise_singleton _ _, fun a ha b hb => ?_⟩,
    fun i hi => ?_⟩
  · rw [List.mem_singleton] at hb; subst hb; exact hr a ha
  · simp only [List.length_append, List.length_singleton] at hi
    rcases Nat.lt_or_ge i l.length with h | h
    · rw [List.take_append_of_le_length h.le, List.getElem_append_left h]
      exact hl.one i h
    · have : i = l.length := by omega
      subst this
      rw [List.take_left', List.getElem_append_right (Nat.le_refl _)]
      · simpa using hs
      · rfl

/-- Each event's phase is below `fresh`. -/
theorem lt_fresh {l : List AEv} {a : AEv} (h : a ∈ l) : a.label.phase < fresh l :=
  Nat.lt_succ_of_le (List.le_sum_of_mem (List.mem_map.2 ⟨a, h, rfl⟩))

/-- A generic event after `l` (`genOf`) meets `rel` with each event of `l` and `single`. -/
theorem genOf_ok (l : List AEv) (x : Label) : Ok l (genOf l x) := by
  refine ⟨fun a ha => ?_, ?_⟩
  · unfold genOf
    split
    · rename_i h
      have := h a ha
      cases a <;> simp only [AEv.label] at this <;>
        simp [rel, AEv.tx?, AEv.acc?, AEv.issued?, AEv.job?, AEv.label, this]
    · have hp := lt_fresh ha
      have : ¬ Sync { x with phase := fresh l } a.label := fun hs => by
        have := hs.2.2.2.1; simp at this; omega
      cases a <;> simp [rel, AEv.tx?, AEv.acc?, AEv.issued?, AEv.job?, AEv.label] <;>
        simp_all [AEv.label]
  · simp [single, genOf, AEv.acc?, AEv.job?, AEv.tx?]

/-- `genOf` keeps a label that synchronizes with no event before it. -/
theorem genOf_of {l : List AEv} {x : Label} (hx : ∀ a ∈ l, ¬ Sync x a.label) :
    genOf l x = .gen x := by
  unfold genOf; split
  · rfl
  · contradiction

/-- `push` keeps a list good. -/
theorem good_push {l : List AEv} (hl : Good l) (e : AEv) : Good (push l e) := by
  unfold push
  split
  · rename_i h; exact good_append hl h.1 h.2
  · split
    · exact good_append hl (genOf_ok _ _).1 (genOf_ok _ _).2
    · exact good_append hl (genOf_ok _ _).1 (genOf_ok _ _).2
    · exact hl

/-- Pushing candidates keeps a list good. -/
theorem good_foldl (cs : List AEv) {l : List AEv} (hl : Good l) : Good (cs.foldl push l) := by
  induction cs generalizing l with
  | nil => exact hl
  | cons e cs ih => exact ih (good_push hl e)

/-- **Every built list is good**, for every list of candidates. -/
theorem good_build (cs : List AEv) : Good (build cs) := good_foldl cs good_nil

/-- **`build` keeps every candidate that may follow those before it** (no fallback of `push`
fires), for every list of candidates each of which is `Ok` after the candidates before it. -/
theorem build_eq_of_ok : ∀ {cs : List AEv},
    (∀ i (hi : i < cs.length), Ok (cs.take i) cs[i]) → build cs = cs := by
  intro cs
  induction cs using List.reverseRecOn with
  | nil => intro _; rfl
  | append_singleton l e ih =>
    intro h
    have hl : build l = l := ih fun i hi => by
      have := h i (by simp; omega)
      rwa [List.take_append_of_le_length hi.le, List.getElem_append_left hi] at this
    have he : Ok l e := by simpa using h l.length (by simp)
    unfold build at hl ⊢
    rw [List.foldl_append, hl]
    simp [push, he]

/-- An `Option.all` statement follows from a weaker one. -/
theorem all_mono {o : Option ℕ} {P Q : ℕ → Bool} (h : o.all P = true)
    (hq : ∀ j, P j = true → Q j = true) : o.all Q = true := by
  cases o <;> simp_all

/-- The pairwise clauses from a good list: a statement `f` of two events and their order holds
at each two events of `ofEvs l`, when it holds in order (`rel`), at one event, and against the
order (`rel` reversed). -/
theorem pairs {l : List AEv} (hl : Good l) {f : AEv → AEv → Bool → Bool}
    (hlt : ∀ a b, rel a b = true → f a b true = true) (heq : ∀ a, f a a false = true)
    (hgt : ∀ a b, rel b a = true → f a b false = true) (i k : Fin (ofEvs l).n) :
    f ((ofEvs l).ev i) ((ofEvs l).ev k) (decide (i < k)) = true := by
  have hp := List.pairwise_iff_getElem.1 hl.pw
  rcases lt_trichotomy i k with h | rfl | h
  · rw [decide_eq_true h]; exact hlt _ _ (hp i k i.2 k.2 h)
  · rw [decide_eq_false (lt_irrefl _)]; exact heq _
  · rw [decide_eq_false (lt_asymm h)]; exact hgt _ _ (hp k i k.2 i.2 h)

/-- **A good list's async interleaving satisfies the async clauses**, for every good list. -/
theorem clauses_of_good {l : List AEv} (hl : Good l) : (ofEvs l).Clauses := by
  refine ⟨fun i => all_mono (hl.one i.1 i.2).2 fun j h => ?_, fun i k => ?_, fun i k => ?_,
    fun i h => (hl.one i.1 i.2).1 h, fun i k => ?_⟩
  · simp only [List.any_eq_true, beq_iff_eq] at h
    obtain ⟨a, ha, he⟩ := h
    obtain ⟨k, hk, rfl⟩ := List.mem_take_iff_getElem.1 ha
    exact decide_eq_true ⟨⟨k, lt_of_lt_of_le hk (Nat.min_le_right _ _)⟩,
      Fin.lt_def.2 (lt_of_lt_of_le hk (Nat.min_le_left _ _)), he⟩
  · exact pairs hl (f := fun a b o => a.acc?.all fun j => b.tx?.all fun p => p.1 != j || o)
      (fun a b _ => by cases a <;> cases b <;> simp [AEv.tx?, AEv.acc?])
      (fun a => by cases a <;> simp [AEv.tx?, AEv.acc?])
      (fun a b h => by
        cases a <;> cases b <;> simp_all [rel, AEv.tx?, AEv.acc?, AEv.issued?]; grind) i k
  · exact pairs hl
      (f := fun a b _ => a.issued?.all fun p => b.tx?.all fun q => q.1 != p.1 || q.2 == p.2)
      (fun a b h => by cases a <;> cases b <;> simp_all [rel, AEv.tx?, AEv.acc?, AEv.issued?])
      (fun a => by cases a <;> simp [AEv.tx?, AEv.issued?])
      (fun a b h => by
        cases a <;> cases b <;> simp_all [rel, AEv.tx?, AEv.acc?, AEv.issued?, AEv.job?]) i k
  · exact pairs hl (f := fun a b _ => a.job?.all fun j => b.issued?.all fun p =>
        p.1 != j || decide (a.label.tid = b.label.tid))
      (fun a b h => by
        cases a <;> cases b <;> simp_all [rel, AEv.tx?, AEv.acc?, AEv.issued?, AEv.job?] <;> grind)
      (fun a => by cases a <;> simp [AEv.job?, AEv.tx?, AEv.acc?, AEv.issued?])
      (fun a b h => by
        cases a <;> cases b <;> simp_all [rel, AEv.tx?, AEv.acc?, AEv.issued?, AEv.job?] <;>
          grind) i k

/-- **A good list's generic image is valid**, for every good list. -/
theorem valid_of_good {l : List AEv} (hl : Good l) : (ofEvs l).toTrace.Valid := by
  refine ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun a b h => ?_⟩
  rcases lt_trichotomy a b with h' | rfl | h'
  · exact h'
  · exact absurd (h.1.symm.trans h.2.1) (by decide)
  · have := List.pairwise_iff_getElem.1 hl.pw b a b.2 a.2 h'
    simp only [rel, Bool.and_eq_true, Bool.not_eq_true', decide_eq_false_iff_not] at this
    exact absurd h this.2

/-- **The built events satisfy the async clauses** (B8400's (b)), for every list of
candidates. -/
theorem clauses_build (cs : List AEv) : (ofEvs (build cs)).Clauses :=
  clauses_of_good (good_build cs)

/-- **The built events' generic image is valid** (B8400's (c)), for every list of candidates. -/
theorem valid_build (cs : List AEv) : (ofEvs (build cs)).toTrace.Valid :=
  valid_of_good (good_build cs)

/-! ## The generic projection -/

/-- The trace event of an async event: a generic event at barrier 0 and an access of a job at
barrier 0, with no proxy; none for every other event (an issue, a complete-tx, an mbarrier
wait). -/
def gproj : AEv → Option Label
  | .gen x => if x.bar = 0 then some x else none
  | .acc _ x => if x.bar = 0 then some { x with proxy := none } else none
  | _ => none

/-- No generic or access candidate after `b` arrives at a barrier phase whose wait `a` is. -/
def W (a b : AEv) : Prop := ∀ x, (b = .gen x ∨ ∃ j, b = .acc j x) → ¬ Sync x a.label

/-- `Sync` ignores the proxy of the wait. -/
theorem sync_proxy {y x : Label} {p : Option PTX.Proxy} :
    Sync y { x with proxy := p } ↔ Sync y x := by
  simp [Sync, PTX.Label.SameCta, PTX.Label.SameCluster]

/-- `filterMap` of one event. -/
theorem fm_single (f : AEv → Option Label) (e : AEv) : [e].filterMap f = (f e).toList := by
  cases h : f e <;> simp [h]

/-- `push` of an event that is no arrive synchronizing with a wait of `l` keeps `l`'s trace
events and adds `e`'s; each event after is of `l` or synchronizes as `e` does. -/
theorem proj_push {l : List AEv} {e : AEv}
    (h : ∀ x, (e = .gen x ∨ ∃ j, e = .acc j x) → ∀ a ∈ l, ¬ Sync x a.label) :
    (push l e).filterMap gproj = l.filterMap gproj ++ (gproj e).toList ∧
      ∀ a ∈ push l e, a ∈ l ∨ ∀ y, Sync y a.label → Sync y e.label := by
  unfold push
  split
  · refine ⟨by rw [List.filterMap_append, fm_single], fun a ha => ?_⟩
    rcases List.mem_append.1 ha with h | h
    · exact .inl h
    · rw [List.mem_singleton] at h; subst h; exact .inr fun _ => id
  · rcases e with x | ⟨j, mb, x⟩ | ⟨j, x⟩ | ⟨j, mb, tx, x⟩
    · have hx := h x (.inl rfl)
      simp only [genOf_of hx]
      refine ⟨by rw [List.filterMap_append, fm_single], fun a ha => ?_⟩
      rcases List.mem_append.1 ha with h | h
      · exact .inl h
      · rw [List.mem_singleton] at h; subst h; exact .inr fun _ => id
    · exact ⟨(List.append_nil _).symm, fun a ha => .inl ha⟩
    · have hx : ∀ a ∈ l, ¬ Sync { x with proxy := none } a.label := fun a ha =>
        h x (.inr ⟨j, rfl⟩) a ha
      simp only [genOf_of hx]
      refine ⟨by rw [List.filterMap_append, fm_single]; rfl, fun a ha => ?_⟩
      rcases List.mem_append.1 ha with h | h
      · exact .inl h
      · rw [List.mem_singleton] at h; subst h
        exact .inr fun y hy => by simpa [AEv.label] using (sync_proxy (p := none)).1 hy
    · exact ⟨(List.append_nil _).symm, fun a ha => .inl ha⟩

/-- Pushing candidates with no wait before an arrive it synchronizes with (`W`) keeps their
trace events. -/
theorem proj_foldl (cs : List AEv) {l : List AEv} (hc : cs.Pairwise W)
    (hl : ∀ a ∈ l, ∀ b ∈ cs, W a b) :
    (cs.foldl push l).filterMap gproj = l.filterMap gproj ++ cs.filterMap gproj := by
  induction cs generalizing l with
  | nil => simp
  | cons e cs ih =>
    rw [List.pairwise_cons] at hc
    obtain ⟨h₁, h₂⟩ := proj_push (l := l) (e := e) fun x hx a ha =>
      hl a ha e List.mem_cons_self x hx
    rw [List.foldl_cons, ih hc.2 fun a ha b hb => ?_, h₁, List.filterMap_cons]
    · cases gproj e <;> simp
    · rcases h₂ a ha with h | h
      · exact hl a h b (List.mem_cons_of_mem _ hb)
      · exact fun x hx hs => hc.1 b hb x hx (h x hs)

/-- **Building keeps the trace events of candidates with no wait before an arrive it synchronizes
with** (`W` on each ordered pair), for every such list. -/
theorem proj_build {cs : List AEv} (hc : cs.Pairwise W) :
    (build cs).filterMap gproj = cs.filterMap gproj := by
  unfold build; simpa using proj_foldl cs (l := []) hc (by simp)

/-! ## The events of a logged state -/

open Sem.AGrid (AItem)

/-- The candidate events of a log item: an issue's `AEv.issue` of its job on the mbarrier
`b.mbar + 1`, labelled as a weak fence of its thread; a wait's generic `barWait` at the barrier
`mb + 1` and the phase it saw; none for a landing (its events are the trace's). -/
def insOf : AItem → List AEv
  | .issue _ j _ w b => [.issue j (b.mbar + 1) (barLabel .fence w.thread w.cta 0)]
  | .land .. => []
  | .wait _ w mb ph => [.gen { barLabel .barWait w.thread w.cta ph with bar := mb + 1 }]

/-- The first landing of `ms` whose read or write is at trace position `p`: its position, job,
copy and phase. -/
def landAt (ms : List AItem) (p : ℕ) : Option (ℕ × ℕ × Sem.BulkJob × ℕ) :=
  ms.findSome? fun
    | .land q j b ph => if q = p ∨ q + 1 = p then some (q, j, b, ph) else none
    | _ => none

/-- The candidate events of the tagged event `t` under the log `ms`: generic, unless a landing
reads or writes at its position; then an access of the landing's job through the async proxy, the
write followed by the job's complete-tx of the copy's bytes on its mbarrier `b.mbar + 1`, labelled
as the write at the phase logged. -/
def ownOf (ms : List AItem) (t : Tag) : List AEv :=
  match landAt ms t.1 with
  | none => [.gen t.2.2]
  | some (q, j, b, ph) =>
    if q = t.1 then [.acc j { t.2.2 with proxy := some .async }]
    else [.acc j { t.2.2 with proxy := some .async },
      .completeTx j (b.mbar + 1) b.size { t.2.2 with phase := ph }]

/-- The candidate events of the trace `U` (oldest first) at block size `S` under the log `ms`:
position by position, the items logged at the position (`insOf`), then the position's tagged
events (`evOf`, `ownOf`); then the items logged past the trace. -/
def cands (S : ℕ) (U : List Sem.Event) (ms : List AItem) : List AEv :=
  (List.range U.length).flatMap (fun p =>
    (ms.filter (·.pos = p)).flatMap insOf ++ (evOf (bound U) S p U[p]?).flatMap (ownOf ms)) ++
  (ms.filter (U.length ≤ ·.pos)).flatMap insOf

/-- The async interleaving of the logged state `x` of launch `L`: `ofEvs` of `build` of the
candidates of its trace (oldest first) at `L`'s block size and its log. -/
def ofBulk (L : Sem.Launch) (x : Sem.AGrid × List AItem) : PTX.AInterleaving :=
  ofEvs (build (cands (Sem.volume L.block) x.1.og.g.mem.trace.reverse x.2))

/-- A tagged event of `evOf` is at barrier 0 with no proxy; an arrive or a wait is at the
position's phase. -/
theorem evOf_lab {B S p : ℕ} {o : Option Sem.Event} {t : Tag} (h : t ∈ evOf B S p o) :
    t.2.2.bar = 0 ∧ t.2.2.proxy = none ∧
      (t.2.2.kind = .barArrive ∨ t.2.2.kind = .barWait → t.2.2.phase = p) := by
  rcases mem_evOf h with ⟨a, -, rfl⟩ | ⟨k, i, -, -, rfl | rfl⟩
  · refine ⟨rfl, rfl, fun hk => ?_⟩
    rcases accKind_cases a with e | e | e <;> simp [accLabel, e] at hk
  all_goals exact ⟨rfl, rfl, fun _ => rfl⟩

/-- No tagged event of `evOf` is a wait before an arrive it synchronizes with. -/
theorem evOf_pw (B S p : ℕ) (o : Option Sem.Event) :
    (evOf B S p o).Pairwise fun t t' => ¬ Sync t'.2.2 t.2.2 := by
  rcases o with _ | (a | k)
  · simp [evOf]
  · simp only [evOf]; split <;> simp
  · simp only [evOf]
    refine List.pairwise_append.2 ⟨?_, ?_, ?_⟩
    · exact List.pairwise_map.2 (List.Pairwise.imp (R := fun _ _ => True)
        (fun _ => by simp [Sync, barLabel])
        (List.pairwise_of_forall_mem_list fun _ _ _ _ => trivial))
    · exact List.pairwise_map.2 (List.Pairwise.imp (R := fun _ _ => True)
        (fun _ => by simp [Sync, barLabel])
        (List.pairwise_of_forall_mem_list fun _ _ _ _ => trivial))
    · intro a ha b hb
      simp only [List.mem_map] at ha hb
      obtain ⟨_, -, rfl⟩ := hb
      simp [Sync, barLabel]

/-- Sync-relevant fields of two labels agree. -/
def SyncEq (x y : Label) : Prop :=
  x.kind = y.kind ∧ x.bar = y.bar ∧ x.phase = y.phase ∧ x.gpu = y.gpu ∧ x.cluster = y.cluster ∧
    x.cta = y.cta

/-- `Sync` depends only on the fields `SyncEq` compares. -/
theorem sync_eq {x x' y y' : Label} (hx : SyncEq x x') (hy : SyncEq y y') (h : Sync x y) :
    Sync x' y' := by
  obtain ⟨a1, a2, a3, a4, a5, a6⟩ := hx
  obtain ⟨b1, b2, b3, b4, b5, b6⟩ := hy
  obtain ⟨c1, c2, c3, c4, c5, c6⟩ := h
  simp only [Sync, PTX.Label.SameCta, PTX.Label.SameCluster] at *
  refine ⟨?_, ?_, ?_, ?_, ⟨?_, ?_⟩, ?_⟩ <;> simp_all

/-- A generic event or an access of `ownOf` agrees with its tagged event on the fields of `Sync`. -/
theorem ownOf_gen {ms : List AItem} {t : Tag} {y : AEv} {z : Label} (hy : y ∈ ownOf ms t)
    (hz : y = .gen z ∨ ∃ j, y = .acc j z) : SyncEq z t.2.2 := by
  unfold ownOf at hy
  split at hy
  · simp at hy; subst hy
    rcases hz with h | ⟨j, h⟩ <;> cases h; exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
  · split at hy <;> simp at hy
    · subst hy; rcases hz with h | ⟨j, h⟩ <;> cases h; exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
    · rcases hy with rfl | rfl <;> rcases hz with h | ⟨j, h⟩ <;> cases h
      exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩

/-- A wait of `ownOf` agrees with its tagged event on the fields of `Sync`. -/
theorem ownOf_wait {ms : List AItem} {t : Tag} {x : AEv} (hx : x ∈ ownOf ms t)
    (hk : x.label.kind = .barWait) : SyncEq x.label t.2.2 := by
  unfold ownOf at hx
  split at hx
  · simp at hx; subst hx; exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
  · split at hx <;> simp at hx
    · subst hx; exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
    · rcases hx with rfl | rfl
      · exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
      · simp [AEv.label] at hk

/-- A generic event or an access of `insOf` is a wait. -/
theorem insOf_b {it : AItem} {y : AEv} {z : Label} (hy : y ∈ insOf it)
    (hz : y = .gen z ∨ ∃ j, y = .acc j z) : z.kind = .barWait := by
  cases it <;> simp [insOf] at hy <;> subst hy <;> rcases hz with h | ⟨j, h⟩ <;> cases h; rfl

/-- A wait of `insOf` is at an mbarrier's barrier, not barrier 0. -/
theorem insOf_a {it : AItem} {x : AEv} (hx : x ∈ insOf it) (hk : x.label.kind = .barWait) :
    x.label.bar ≠ 0 := by
  cases it <;> simp [insOf] at hx <;> subst hx <;> simp [AEv.label, barLabel] at hk ⊢

/-- An event of `insOf` is no arrive after a wait (`W`). -/
theorem W_ins {a b : AEv} {it : AItem} (hb : b ∈ insOf it) : W a b := fun z hz hs =>
  absurd hs.1 (by rw [insOf_b hb hz]; decide)

/-- Events of the tagged events `t` and `t'` meet `W` when `t'` is no arrive synchronizing with
`t`. -/
theorem W_own {ms : List AItem} {t t' : Tag} {a b : AEv} (ha : a ∈ ownOf ms t)
    (hb : b ∈ ownOf ms t') (h : ¬ Sync t'.2.2 t.2.2) : W a b := fun _ hz hs =>
  h (sync_eq (ownOf_gen hb hz) (ownOf_wait ha hs.2.1) hs)

/-- An `insOf` wait meets `W` before an event of a tagged event at barrier 0. -/
theorem W_ins_own {ms : List AItem} {t : Tag} {it : AItem} {a b : AEv} (ha : a ∈ insOf it)
    (hb : b ∈ ownOf ms t) (h0 : t.2.2.bar = 0) : W a b := fun z hz hs =>
  insOf_a ha hs.2.1 (by rw [← hs.2.2.1, (ownOf_gen hb hz).2.1, h0])

/-- The events of one tagged event meet `W` pairwise. -/
theorem own_pw {ms : List AItem} {t : Tag} : (ownOf ms t).Pairwise W :=
  List.pairwise_of_forall_mem_list fun _ ha _ hb =>
    W_own ha hb fun hs => absurd (hs.1.symm.trans hs.2.1) (by decide)

/-- **The candidates have no wait before an arrive it synchronizes with**, for every block size,
trace and log. -/
theorem cands_pw (S : ℕ) (U : List Sem.Event) (ms : List AItem) : (cands S U ms).Pairwise W := by
  refine List.pairwise_append.2 ⟨List.pairwise_flatMap.2 ⟨fun p _ => ?_, ?_⟩, ?_, ?_⟩
  · refine List.pairwise_append.2 ⟨?_, List.pairwise_flatMap.2 ⟨fun t _ => own_pw, ?_⟩, ?_⟩
    · exact List.pairwise_of_forall_mem_list fun _ _ _ hb => by
        obtain ⟨it, -, hit⟩ := List.mem_flatMap.1 hb; exact W_ins hit
    · exact (evOf_pw _ _ _ _).imp fun h _ ha _ hb => W_own ha hb h
    · intro a ha b hb
      obtain ⟨it, -, hit⟩ := List.mem_flatMap.1 ha
      obtain ⟨t, ht, htb⟩ := List.mem_flatMap.1 hb
      exact W_ins_own hit htb (evOf_lab ht).1
  · refine List.pairwise_lt_range.imp fun {p q} hpq a ha b hb => ?_
    rcases List.mem_append.1 hb with hb | hb
    · obtain ⟨it, -, hit⟩ := List.mem_flatMap.1 hb; exact W_ins hit
    obtain ⟨t', ht', htb⟩ := List.mem_flatMap.1 hb
    rcases List.mem_append.1 ha with ha | ha
    · obtain ⟨it, -, hit⟩ := List.mem_flatMap.1 ha; exact W_ins_own hit htb (evOf_lab ht').1
    obtain ⟨t, ht, hta⟩ := List.mem_flatMap.1 ha
    refine W_own hta htb fun hs => ?_
    have h1 := (evOf_lab ht').2.2 (.inl hs.1)
    have h2 := (evOf_lab ht).2.2 (.inr hs.2.1)
    have := hs.2.2.2.1
    omega
  · exact List.pairwise_of_forall_mem_list fun _ _ _ hb => by
      obtain ⟨it, -, hit⟩ := List.mem_flatMap.1 hb; exact W_ins hit
  · intro _ _ b hb
    obtain ⟨it, -, hit⟩ := List.mem_flatMap.1 hb; exact W_ins hit

/-- `insOf` has no trace events. -/
theorem insOf_proj (it : AItem) : (insOf it).filterMap gproj = [] := by
  cases it <;> simp [insOf, gproj]

/-- The trace events of `ownOf` of tagged events at barrier 0 with no proxy are their labels. -/
theorem own_proj (ms : List AItem) (T : List Tag)
    (hT : ∀ t ∈ T, t.2.2.bar = 0 ∧ t.2.2.proxy = none) :
    (T.flatMap (ownOf ms)).filterMap gproj = T.map (·.2.2) := by
  induction T with
  | nil => rfl
  | cons t T ih =>
    rw [List.flatMap_cons, List.filterMap_append, ih fun t' h => hT t' (List.mem_cons_of_mem _ h),
      List.map_cons]
    obtain ⟨h0, hp⟩ := hT t List.mem_cons_self
    have : (ownOf ms t).filterMap gproj = [t.2.2] := by
      unfold ownOf
      split
      · simp [gproj, h0]
      · split <;> simp [gproj, h0]
        all_goals (obtain ⟨_, _, lab⟩ := t; cases lab; simp_all)
    rw [this]; rfl

/-- `flatMap` of no events. -/
theorem nil_flat (l : List AItem) : l.flatMap (fun _ => ([] : List Label)) = [] := by
  induction l <;> simp_all

/-- **The candidates' trace events are the trace's tagged events**, for every block size, trace
and log. -/
theorem cands_proj (S : ℕ) (U : List Sem.Event) (ms : List AItem) :
    (cands S U ms).filterMap gproj = (tags S U).map (·.2.2) := by
  unfold cands tags
  rw [List.filterMap_append, List.filterMap_flatMap]
  have ht : ((ms.filter (U.length ≤ ·.pos)).flatMap insOf).filterMap gproj = [] := by
    rw [List.filterMap_flatMap]; simp [insOf_proj]
  rw [ht, List.append_nil, List.map_flatMap]
  congr 1
  funext p
  rw [List.filterMap_append, List.filterMap_flatMap]
  simp only [insOf_proj]
  rw [nil_flat, List.nil_append]
  exact own_proj ms _ fun t h => ⟨(evOf_lab h).1, (evOf_lab h).2.1⟩

/-- The events of `ofEvs l` are `l`. -/
theorem ofFn_ofEvs (l : List AEv) : List.ofFn (ofEvs l).ev = l := by
  simp [ofEvs]

/-! ## The theorems -/

/-- **The async interleaving of every logged state satisfies the async clauses** (B8400's (b)),
for every launch and logged state. -/
theorem ofBulk_clauses (L : Sem.Launch) (x : Sem.AGrid × List AItem) : (ofBulk L x).Clauses :=
  clauses_build _

/-- **The generic image of every logged state's async interleaving is valid** (B8400's (c)), for
every launch and logged state. -/
theorem ofBulk_valid (L : Sem.Launch) (x : Sem.AGrid × List AItem) :
    (ofBulk L x).toTrace.Valid :=
  valid_build _

/-- **The trace events of every logged state's async interleaving are the grid's PTX
interleaving** (B8400's (a)), for every launch and logged state: `gproj` of its events is
the labels of `ofGrid L x.1.og.g`, in order. -/
theorem gen_ofBulk (L : Sem.Launch) (x : Sem.AGrid × List AItem) :
    (List.ofFn (ofBulk L x).ev).filterMap gproj = List.ofFn (ofGrid L x.1.og.g).lab := by
  rw [ofBulk, ofFn_ofEvs, proj_build (cands_pw _ _ _), cands_proj]
  exact (List.ofFn_getElem_eq_map (tags _ _) (·.2.2)).symm

/-- No two overlapping writes of `tr` race at the option `o` (the premise of `tsc_ww`). -/
def WWFree (o : PTXOptions) (tr : PTX.Interleaving) : Prop :=
  ∀ w w' ℓ, (tr.lab w).IsWrite → (tr.lab w').IsWrite → tr.toCand.Conflict w w' ℓ →
    ¬ tr.toCand.Racy o.fenceProxy o.causality w w'

/-- No two distinct writes of `tr` share a byte. -/
def WWDisjoint (tr : PTX.Interleaving) : Prop :=
  ∀ w w' : Fin tr.n, w ≠ w' → (tr.lab w).kind = .write ∨ (tr.lab w).kind = .rmw →
    (tr.lab w').kind = .write ∨ (tr.lab w').kind = .rmw →
    (tr.lab w).addr + (tr.lab w).size ≤ (tr.lab w').addr ∨
      (tr.lab w').addr + (tr.lab w').size ≤ (tr.lab w).addr

/-- `WWDisjoint` is decidable. -/
instance (tr : PTX.Interleaving) : Decidable (WWDisjoint tr) := by
  unfold WWDisjoint; infer_instance

/-- `a` precedes `b` in `tr` through one barrier synchronization: `a` is or precedes in program
order (`Cand.po`: trace order within a thread) an arrive that synchronizes with a wait
(`Cand.BarSW`: the complete-tx of a bulk copy and a wait of its phase included) that is or
precedes `b` in program order. -/
def Sw1 (tr : PTX.Interleaving) (a b : Fin tr.n) : Prop :=
  ∃ x y, (a = x ∨ tr.toCand.po a x) ∧ tr.toCand.BarSW x y ∧ (y = b ∨ tr.toCand.po y b)

/-- `Sw1` is decidable. -/
instance (tr : PTX.Interleaving) (a b : Fin tr.n) : Decidable (Sw1 tr a b) := by
  unfold Sw1 PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
  infer_instance

/-- `a` precedes `b` in `tr` through at most one barrier synchronization: in program order
(`Cand.po`), or through one synchronization (`Sw1`). -/
def Ord1 (tr : PTX.Interleaving) (a b : Fin tr.n) : Prop :=
  tr.toCand.po a b ∨ Sw1 tr a b

/-- `Ord1` is decidable. -/
instance (tr : PTX.Interleaving) (a b : Fin tr.n) : Decidable (Ord1 tr a b) := by
  unfold Ord1; infer_instance

/-- Every two overlapping writes of `tr`, in trace order, are performed through one proxy at one
view and ordered: through the async proxy by one synchronization (`Sw1`), otherwise by `Ord1`:
the proxy-aware race check. A generic and an async write of one byte always fail it, whatever
orders them, as PTX95's `PPBase` orders no two accesses of distinct proxies. Two writes through
the async proxy (two bulk landings) pass it only when the first's complete-tx synchronizes with a
wait that the second's issuing thread passes before it, never by program order alone: a landing's
accesses carry the issuing thread (`AInterleaving.TxThread`), but PTX orders two bulk copies in
flight by nothing ("A thread must explicitly wait for the completion of an asynchronous copy
operation in order to access the result of the operation", PTX ISA 9.5 section 9.7.10.28.1;
"Async-group OR mbarrier-based completion mechanism must be used to wait for the completion of
the cp{.reduce}.async.bulk instructions", section 9.7.10.28.2). -/
def WWOrd (tr : PTX.Interleaving) : Prop :=
  ∀ w w' : Fin tr.n, w < w' → (tr.lab w).IsWrite → (tr.lab w').IsWrite →
    (tr.lab w).addr < (tr.lab w').addr + (tr.lab w').size →
    (tr.lab w').addr < (tr.lab w).addr + (tr.lab w).size →
    (tr.lab w).view = (tr.lab w').view ∧ (tr.lab w).proxy = (tr.lab w').proxy ∧
      if (tr.lab w).proxy = some .async then Sw1 tr w w' else Ord1 tr w w'

/-- `WWOrd` is decidable. -/
instance (tr : PTX.Interleaving) : Decidable (WWOrd tr) := by
  unfold WWOrd PTX.Label.IsWrite; infer_instance

/-- An `Ord1` pair is of one CTA, and in base causality at every fence proxy reading. -/
theorem base_of_ord1 {tr : PTX.Interleaving} {a b : Fin tr.n} (h : Ord1 tr a b)
    (fp : FenceProxy) :
    tr.toCand.Base fp a b ∧ (tr.lab a).SameCta (tr.lab b) := by
  simp only [PTX.Label.SameCta, PTX.Label.SameCluster]
  rcases h with h | ⟨x, y, hx, hs, hy⟩
  · have := h.2
    simp only [PTX.Label.SameThread, PTX.Label.tid, Prod.mk.injEq] at this
    exact ⟨.single (.inl h), ⟨this.1, this.2.1⟩, this.2.2.1⟩
  · have h1 : tr.toCand.Base fp x y := .single (.inr (.inr (.inl hs)))
    have hc := hs.2.2.2.2
    simp only [PTX.Label.SameCta, PTX.Label.SameCluster] at hc
    have hax : tr.toCand.Base fp a y ∧ (tr.lab a).gpu = (tr.lab x).gpu ∧
        (tr.lab a).cluster = (tr.lab x).cluster ∧ (tr.lab a).cta = (tr.lab x).cta := by
      rcases hx with rfl | hx
      · exact ⟨h1, rfl, rfl, rfl⟩
      · have := hx.2
        simp only [PTX.Label.SameThread, PTX.Label.tid, Prod.mk.injEq] at this
        exact ⟨.head (.inl hx) h1, this.1, this.2.1, this.2.2.1⟩
    rcases hy with rfl | hy
    · exact ⟨hax.1, ⟨hax.2.1.trans hc.1.1, hax.2.2.1.trans hc.1.2⟩, hax.2.2.2.trans hc.2⟩
    · have := hy.2
      simp only [PTX.Label.SameThread, PTX.Label.tid, Prod.mk.injEq] at this
      exact ⟨hax.1.tail (.inl hy), ⟨hax.2.1.trans (hc.1.1.trans this.1),
        hax.2.2.1.trans (hc.1.2.trans this.2.1)⟩, hax.2.2.2.trans (hc.2.trans this.2.2.1)⟩

/-- A write acts in its own proxy, the generic one when it names none. -/
theorem actsIn_write {l : PTX.Label} (h : l.IsWrite) (fp : FenceProxy) :
    l.actsIn fp = some (l.proxy.getD .generic) := by
  unfold PTX.Label.actsIn
  rcases h with h | h <;> rcases e : l.proxy with _ | p <;> simp [h]

/-- **Overlapping writes related by a relation inside base causality do not race** (`WWFree`, the
premise of `tsc_ww`), for every option, interleaving and relation `R` whose pairs are of one CTA
and in base causality at every fence proxy reading, when each two overlapping writes in trace
order have one view and one proxy and are related by `R`: each such pair is in proxy-preserved
base causality (`Cand.PPBase`) in trace order. -/
theorem wwFree_of_base {tr : PTX.Interleaving} {R : Fin tr.n → Fin tr.n → Prop}
    (hR : ∀ {a b}, R a b → ∀ fp, tr.toCand.Base fp a b ∧ (tr.lab a).SameCta (tr.lab b))
    (h : ∀ w w' : Fin tr.n, w < w' → (tr.lab w).IsWrite → (tr.lab w').IsWrite →
      (tr.lab w).addr < (tr.lab w').addr + (tr.lab w').size →
      (tr.lab w').addr < (tr.lab w).addr + (tr.lab w).size →
      (tr.lab w).view = (tr.lab w').view ∧ (tr.lab w).proxy = (tr.lab w').proxy ∧ R w w')
    (o : PTXOptions) : WWFree o tr := by
  intro w w' ℓ hw hw' hc hr
  obtain ⟨hne, hb, hb', -⟩ := hc
  have key : ∀ a b : Fin tr.n, a < b → (tr.lab a).IsWrite → (tr.lab b).IsWrite →
      (tr.lab a).Byte ℓ → (tr.lab b).Byte ℓ → tr.toCand.Cause o.fenceProxy o.causality a b := by
    intro a b hab ha hb ha' hb'
    obtain ⟨hv, hp, ho⟩ := h a b hab ha hb (by have := ha'.2; have := hb'.2; omega)
      (by have := ha'.2; have := hb'.2; omega)
    obtain ⟨hB, hC⟩ := hR ho o.fenceProxy
    refine .inl ⟨hB, ⟨ℓ, ha', hb'⟩, .inl ⟨hv, .inr ⟨?_, hC⟩⟩⟩
    rw [actsIn_write ha, actsIn_write hb, hp]
  rcases lt_or_gt_of_ne hne with e | e
  · exact hr.1 (key w w' e hw hw' hb hb')
  · exact hr.2.1 (key w' w e hw' hw hb' hb)

/-- **Overlapping writes ordered by the proxy-aware check do not race** (`WWOrd` gives the
premise `WWFree` of `tsc_ww`), for every option and interleaving: each such pair is `Ord1`
(`wwFree_of_base`, `base_of_ord1`). -/
theorem wwFree_of_ord {tr : PTX.Interleaving} (h : WWOrd tr) (o : PTXOptions) :
    WWFree o tr :=
  wwFree_of_base (R := Ord1 tr) (fun ho => base_of_ord1 ho)
    (fun w w' hlt hw hw' h1 h2 =>
      let ⟨hv, hp, ho⟩ := h w w' hlt hw hw' h1 h2
      ⟨hv, hp, by split at ho; exacts [.inr ho, ho]⟩) o

/-- Disjoint writes meet the proxy-aware check vacuously, for every interleaving. -/
theorem ord_of_disjoint {tr : PTX.Interleaving} (h : WWDisjoint tr) : WWOrd tr :=
  fun w w' hlt hw hw' h1 h2 => by
    rcases h w w' (ne_of_lt hlt) hw hw' with e | e <;> omega

/-- **Disjoint writes do not race**, for every option and interleaving. -/
theorem wwFree_of_disjoint {tr : PTX.Interleaving} (h : WWDisjoint tr) (o : PTXOptions) :
    WWFree o tr :=
  wwFree_of_ord (ord_of_disjoint h) o

/-- **The async interleaving of a logged state with no racing writes is allowed**, for every
option, launch and logged state whose generic image is `WWFree` at the option (`tsc_ww`). -/
theorem ofBulk_allowed (o : PTXOptions) (L : Sem.Launch) (x : Sem.AGrid × List AItem)
    (hr : WWFree o (ofBulk L x).toTrace) : (ofBulk L x).Allowed o :=
  ⟨ofBulk_clauses L x, PTX.tsc_ww o (ofBulk_valid L x) hr⟩

/-- **Every state of every logged run of the grid with its bulk copies is allowed when its writes
do not race**, for every launch, grid, contexts, choice of the elected lane, objects, option and
logged state reached from `AGrid.init` with the empty log: its grid state is reached by
`AGrid.Step`, its async interleaving is `AInterleaving.Allowed` at the option when `WWFree` at
it, and its trace events (`gproj`) are the labels of the grid's PTX interleaving, in order. -/
theorem agrid_bulk_aallowed {L : Sem.Launch} {g₀ : Sem.Grid}
    {c : ℕ → Sem.Ctx} {pick : ℕ → ℕ → ℕ} {ob : Sem.Objs} {x : Sem.AGrid × List AItem}
    (hx : ReflTransGen (Sem.AGrid.LBStep L c pick) (Sem.AGrid.init ⟨g₀, ob⟩, []) x)
    (o : PTXOptions) (hr : WWFree o (ofBulk L x).toTrace) :
    ReflTransGen (Sem.AGrid.Step L c pick) (Sem.AGrid.init ⟨g₀, ob⟩) x.1 ∧
      (ofBulk L x).Allowed o ∧
      (List.ofFn (ofBulk L x).ev).filterMap gproj = List.ofFn (ofGrid L x.1.og.g).lab :=
  ⟨Sem.AGrid.lbreach_step hx, ofBulk_allowed o L x hr, gen_ofBulk L x⟩

end MojoProof.Bridge

namespace MojoProof.Sem

open LLVM Relation

/-- Kernel `fn` of `prog`, launched with `L` on arguments `args` and memory `m`, has no racing
writes through the async proxy: for every address choice `ch` and oracle that `adm` admits, the
launch starts and, at every choice of the elected lane, every state of every logged run from
`AGrid.init` of its grid with no objects and the empty log has an async interleaving
(`Bridge.ofBulk`) whose generic image is `Bridge.WWFree` at every option. -/
def Kernel.ABulkRaceFree (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem)
    (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) : Prop :=
  ∀ ch oracle, adm ch oracle → ∃ g c, Grid.start prog fn L args m ch oracle = .ok (g, c) ∧
    ∀ pick x, ReflTransGen (AGrid.LBStep L c pick) (AGrid.init ⟨g, Objs.empty⟩, []) x →
      ∀ o, Bridge.WWFree o (Bridge.ofBulk L x).toTrace

/-- Kernel `fn` of `prog`, launched with `L` on arguments `args` and memory `m`, passes the
proxy-aware race check: for every address choice `ch` and oracle that `adm` admits, the launch
starts and, at every choice of the elected lane, every state of every logged run from
`AGrid.init` of its grid with no objects and the empty log has an async interleaving
(`Bridge.ofBulk`) whose generic image meets `Bridge.WWOrd` (decidable at each state). -/
def Kernel.ABulkOrd (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem)
    (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop) : Prop :=
  ∀ ch oracle, adm ch oracle → ∃ g c, Grid.start prog fn L args m ch oracle = .ok (g, c) ∧
    ∀ pick x, ReflTransGen (AGrid.LBStep L c pick) (AGrid.init ⟨g, Objs.empty⟩, []) x →
      Bridge.WWOrd (Bridge.ofBulk L x).toTrace

/-- **A kernel passing the proxy-aware race check has no racing writes through the async
proxy** (`Bridge.wwFree_of_ord` at each logged state), for every program, kernel, launch,
arguments, memory and admission. -/
theorem Kernel.ABulkOrd.raceFree {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (h : Kernel.ABulkOrd prog fn L args m adm) : Kernel.ABulkRaceFree prog fn L args m adm :=
  fun ch ω ha =>
    let ⟨g, c, hs, hS⟩ := h ch ω ha
    ⟨g, c, hs, fun pick x hx o => Bridge.wwFree_of_ord (hS pick x hx) o⟩

end MojoProof.Sem
