import GPUCore.PTXLaws
import MojoProof.Sem.Bad

/-!
# The GPUCore bridge: MojoProof runs are executions `PTX95` allows

MojoProof's operational model (MojoProof/Sem/Grid.lean) runs a kernel's threads one step at a
time and logs, newest first, every memory access and every barrier completion in the memory's
trace (`Mem.trace`). This module maps such a trace to a PTX interleaving of GPUCore
(`GPUCore.PTX.Interleaving`, GPUCore/PTXLaws.lean) and proves, for every program, kernel, launch,
arguments, memory, address choice and oracle, that a run race free in MojoProof's sense
(`Grid.RaceFree`) gives at every reachable grid an interleaving whose candidate satisfies every
clause of every `PTXOptions` (`Cand.Allowed`), and, at the contract, an execution `PTX95` allows
(`PTX95.Consistent`). GPUCore's T-SC theorem for `PTX95` (GPUCore/PTXLaws.lean: `PTX.tsc_ptx95`
over interleavings, `PTX95.tsc` over executions of `ptxSpace`) does the memory-model work;
this module proves its two premises, `Interleaving.Valid` and no data race (`Cand.DataRace`), from
MojoProof's step facts (`Grid.start_reach_fits`, `racy_sig_rev`).

The event map (`ofTrace`), position by position of the trace, oldest first:
* an access becomes one memory event (`accLabel`) at the thread and block of threads that made
  it: a read, a write, or for an `atomicrmw` one read-modify-write (the access's write half; the
  read half the semantics logs just before it, `Trace.Shaped`, adds no event); plain accesses are
  `.weak`, atomics `.relaxed` at `.gpu` scope; its bytes are its block's offsets laid out at
  disjoint stretches of one address line (`addr`, `bound`), so two events touch a common byte
  exactly when MojoProof's accesses overlap (`overlaps_of_byte`);
* a barrier completion of block of threads `k` becomes, for each thread of `k`, a barrier arrive
  and, after every arrive, a barrier wait (`barLabel`), all of barrier 0 and of the phase that is
  the completion's position.

Results:
* `ofTags_lt`, `ofTags_inj`, `ofTags_exists`: for every list of tagged events in increasing order,
  the interleaving `ofTags` of the list has its trace order; `tags_pairwise`, `lt_of_lex`,
  `tag_inj`: so trace order of `ofTrace S U` is the order of positions, then of events within a
  position (MojoProof/Bridge/AMD.lean's map reads the same lemmas);
* `valid`: every interleaving `ofTrace S U` is valid (`Interleaving.Valid`), for every block
  size and trace;
* `not_dataRace`: its candidate has no data race under any fence proxy reading and causality
  shape when the trace's accesses are by threads of the launch in their blocks of threads and
  every two conflicting accesses of two threads are ordered by a barrier of their block (the
  positional form of MojoProof's race freedom, `barrier_between` from `racy_sig_rev`);
* `trace_allowed`: a shaped trace of the launch's threads that MojoProof's `racy` at `sig` finds
  race free gives an interleaving allowed at every option (GPUCore's `PTX.tsc_ptx95`);
* `grid_allowed`: at every grid reachable from a start whose run is race free (`Grid.RaceFree`);
* `kernel_allowed` (layer 2): for every sound kernel (`Kernel.Sound`, so every `Kernel.Safe`
  one) and admitted address choice and oracle, the launch starts and every reachable grid's
  interleaving is allowed at every option, and each reachable grid in which every thread has
  returned observes a value meeting the kernel's relation: the observation is that of the very
  grid whose trace the interleaving is;
* `kernelProg`, `kernel_consistent` (contract): the PTX program of a kernel's reachable runs
  (`PTX.Prog.ofTraces`), and every execution of it in `ptxSpace` with any observations satisfies
  `PTX95 o`'s clauses, for every option, when the kernel is sound (`PTX95.tsc` at a run that
  `kernel_allowed` gives); `runsOf` is the run set for any event map, so AMD's fenced map reuses
  it.

What "the same observation" means here: a PTX label carries no values, so the candidate of
`ofGrid L g` is the event structure of the run that ends at the grid `g` (who accessed which
bytes, reading or writing, in which order, synchronized by which barrier), and the observation
is MojoProof's `obs g.mem` at that same grid. The candidate's reads-from is its trace order's
last write (`Interleaving.toCand`), the order in which MojoProof's run performed the accesses.

Coverage and readings: every program, kernel and launch, but only in this direction: every run
MojoProof's model allows is one `PTX95` allows. The converse, that every `PTX95`-consistent
execution of the kernel's instructions is a MojoProof run, is not stated: GPUCore's `Prog`
gives candidates, it does not generate them from instructions (GPUCore/PTX95.lean's `Prog`,
audit 103 F6). The labels read MojoProof's events as follows (docs/TRUST.md, T41):
one GPU and cluster 0 (MojoProof launches one grid with no cluster ids in its trace); generic
proxy, view 0 and device memory (MojoProof's trace logs no proxy, alias or address space); an
`atomicrmw` as a `.relaxed.gpu` read-modify-write (MojoProof's accesses carry no ordering);
every barrier completion as barrier 0 at its own phase (MojoProof's trace does not record the
barrier number); and two distinct blocks as disjoint bytes. Async copies
(MojoProof/Sem/AsyncEv.lean, the async proxy) are not mapped.
-/

namespace MojoProof.Bridge

open GPUCore

/-! ## Labels -/

/-- The byte extent of a trace: one more than the sum, over its accesses, of the offset's
magnitude and the length. Every access of the trace has offset magnitude plus length below it
(`lt_extent`). -/
def extent : List Sem.Event → ℕ
  | [] => 1
  | .access a :: U => a.ptr.off.natAbs + a.len + extent U
  | .barrier _ :: U => extent U

/-- `extent` is positive, for every trace. -/
theorem one_le_extent : ∀ U : List Sem.Event, 1 ≤ extent U
  | [] => Nat.le_refl 1
  | .access a :: U => by have := one_le_extent U; simp only [extent]; omega
  | .barrier _ :: U => by simp only [extent]; exact one_le_extent U

/-- **Every access of a trace is within `extent`**, for every trace and access of it: its offset's
magnitude plus its length is below the trace's `extent`. -/
theorem lt_extent : ∀ {U : List Sem.Event} {a : Sem.Access}, Sem.Event.access a ∈ U →
    a.ptr.off.natAbs + a.len < extent U
  | [], _, h => nomatch h
  | .access b :: U, a, h => by
    simp only [extent]
    rcases List.mem_cons.1 h with h | h
    · cases h; have := one_le_extent U; omega
    · have := lt_extent h; omega
  | .barrier _ :: U, a, h => by
    simp only [extent]
    rcases List.mem_cons.1 h with h | h
    · cases h
    · exact lt_extent h

/-- The stretch bound of a trace: the factorial of its `extent`, so it is above every access's
offset magnitude plus length (`lt_bound`) and a multiple of every access's positive length
(`dvd_bound`): each block's stretch starts at an address aligned to every access size of the
trace. -/
def bound (U : List Sem.Event) : ℕ := (extent U).factorial

/-- **Every access of a trace is within `bound`**, for every trace and access of it: its offset's
magnitude plus its length is below the trace's `bound` (`lt_extent`, `Nat.self_le_factorial`). -/
theorem lt_bound {U : List Sem.Event} {a : Sem.Access} (h : Sem.Event.access a ∈ U) :
    a.ptr.off.natAbs + a.len < bound U :=
  Nat.lt_of_lt_of_le (lt_extent h) (Nat.self_le_factorial _)

/-- **Every positive access length of a trace divides `bound`**, for every trace and access of it
with a positive length (`Nat.dvd_factorial`). -/
theorem dvd_bound {U : List Sem.Event} {a : Sem.Access} (h : Sem.Event.access a ∈ U)
    (hl : 0 < a.len) : a.len ∣ bound U :=
  Nat.dvd_factorial hl (by have := lt_extent h; omega)

/-- The byte address of the pointer `p` at bound `B`: block `p.block` owns the stretch
`[p.block * 2B, (p.block + 1) * 2B)` of one address line, and offset `o` is its byte `o + B`.
Offsets of magnitude below `B` land inside their block's stretch (`overlaps_of_byte`). -/
def addr (B : ℕ) (p : Sem.Ptr) : ℕ := p.block * (2 * B) + (p.off + B).toNat

/-- The kind of the event of the access `a`: a read-modify-write for the write of an
`atomicrmw`, else a write or a read. -/
def accKind (a : Sem.Access) : PTX.Kind :=
  if a.write then (if a.atomic.isSome then .rmw else .write) else .read

/-- The label of the access `a` at bound `B`: its kind (`accKind`); `.relaxed` for an `atomicrmw`,
`.weak` otherwise; `.gpu` scope; its thread and block of threads, cluster 0 and GPU 0; no proxy
named; its bytes `[addr B a.ptr, addr B a.ptr + a.len)`; barrier and phase 0; device memory;
view 0. -/
def accLabel (B : ℕ) (a : Sem.Access) : PTX.Label where
  kind := accKind a
  sem := if a.atomic.isSome then .relaxed else .weak
  scope := .gpu
  thread := a.who.thread
  cta := a.who.cta
  cluster := 0
  gpu := 0
  proxy := none
  addr := addr B a.ptr
  size := a.len
  bar := 0
  phase := 0
  mem := .device

/-- The label of a barrier event of kind `k` (an arrive or a wait) by thread `t` of block of
threads `c` at phase `ph`: `.weak`, `.cta` scope, cluster 0 and GPU 0, no proxy, no bytes,
barrier 0, device memory, view 0. -/
def barLabel (k : PTX.Kind) (t c ph : ℕ) : PTX.Label where
  kind := k
  sem := .weak
  scope := .cta
  thread := t
  cta := c
  cluster := 0
  gpu := 0
  proxy := none
  addr := 0
  size := 0
  bar := 0
  phase := ph
  mem := .device

/-- The kind of an access's event is a read, a write or a read-modify-write, for every access. -/
theorem accKind_cases (a : Sem.Access) :
    accKind a = .read ∨ accKind a = .write ∨ accKind a = .rmw := by
  unfold accKind; split
  · split
    · exact .inr (.inr rfl)
    · exact .inr (.inl rfl)
  · exact .inl rfl

/-- **An access's event writes exactly when the access writes**, for every bound and access. -/
theorem accLabel_isWrite {B : ℕ} {a : Sem.Access} :
    (accLabel B a).IsWrite ↔ a.write = true := by
  show accKind a = .write ∨ accKind a = .rmw ↔ _
  unfold accKind
  cases a.write <;> cases a.atomic.isSome <;> simp

/-- **An access's event acts in the generic proxy**, for every bound, access and fence proxy
reading: it names no proxy and is not a fence. -/
theorem accLabel_actsIn (B : ℕ) (a : Sem.Access) (fp : FenceProxy) :
    (accLabel B a).actsIn fp = some .generic := by
  rcases accKind_cases a with h | h | h <;>
    simp only [PTX.Label.actsIn, accLabel, h]

/-- Two windows `[b * m, b * m + m)` and `[b' * m, b' * m + m)` holding one number are one
window, for every three numbers and width. -/
theorem eq_of_window {b b' m ℓ : ℕ} (h1 : b * m ≤ ℓ) (h2 : ℓ < b * m + m) (h3 : b' * m ≤ ℓ)
    (h4 : ℓ < b' * m + m) : b = b' := by
  rcases Nat.lt_trichotomy b b' with h | h | h
  · have : (b + 1) * m ≤ b' * m := Nat.mul_le_mul_right m h
    rw [Nat.add_mul, Nat.one_mul] at this
    generalize b * m = x at *; generalize b' * m = y at *; omega
  · exact h
  · have : (b' + 1) * m ≤ b * m := Nat.mul_le_mul_right m h
    rw [Nat.add_mul, Nat.one_mul] at this
    generalize b * m = x at *; generalize b' * m = y at *; omega

/-- **Events with a common byte come from overlapping accesses**, for every trace and two
accesses of it: if their labels at the trace's bound (`accLabel`, `bound`) both access the byte
`ℓ`, the accesses overlap (`Access.overlaps`): the same block, positive lengths and intersecting
offset ranges. -/
theorem overlaps_of_byte {U : List Sem.Event} {a e : Sem.Access} (ha : Sem.Event.access a ∈ U)
    (he : Sem.Event.access e ∈ U) {ℓ : ℕ} (h1 : (accLabel (bound U) a).Byte ℓ)
    (h2 : (accLabel (bound U) e).Byte ℓ) : a.overlaps e = true := by
  obtain ⟨-, h1l, h1r⟩ := h1
  obtain ⟨-, h2l, h2r⟩ := h2
  have ba := lt_bound ha
  have be := lt_bound he
  simp only [accLabel, addr] at h1l h1r h2l h2r
  generalize bound U = B at *
  have xa : ((a.ptr.off + B).toNat : ℤ) = a.ptr.off + B := Int.toNat_of_nonneg (by omega)
  have xe : ((e.ptr.off + B).toNat : ℤ) = e.ptr.off + B := Int.toNat_of_nonneg (by omega)
  have hb : a.ptr.block = e.ptr.block :=
    eq_of_window (m := 2 * B) (ℓ := ℓ) (by omega) (by omega) (by omega) (by omega)
  simp only [Sem.Access.overlaps, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq]
  rw [hb] at h1l h1r
  generalize e.ptr.block * (2 * B) = y at *
  exact ⟨⟨⟨⟨hb, by omega⟩, by omega⟩, by omega⟩, by omega⟩

/-- **Commuting `atomicrmw`s on the same bytes**: two accesses that overlap, one of which writes,
and do not conflict (`Access.conflict`) are by `atomicrmw`s of one operation on the same pointer
and length, for every two accesses. -/
theorem eq_of_not_conflict {a e : Sem.Access} (ho : a.overlaps e = true)
    (hw : (a.write || e.write) = true) (h : a.conflict e = false) :
    a.atomic.isSome = true ∧ a.atomic = e.atomic ∧ a.ptr = e.ptr ∧ a.len = e.len := by
  unfold Sem.Access.conflict at h
  rw [ho, hw] at h
  rcases ha : a.atomic with _ | op
  · simp [ha] at h
  · simp [ha] at h
    refine ⟨rfl, ?_, ?_, ?_⟩ <;> simp_all

/-! ## The event map -/

/-- An event of the interleaving, tagged: the trace position it comes from, its index within
that position, and its label. -/
abbrev Tag := ℕ × ℕ × PTX.Label

/-- The tagged events of the trace event `o` at position `p`, bound `B` and block size `S`: none
for the read half of an `atomicrmw` (its write half is the read-modify-write); one memory event
(`accLabel`) for any other access; and for a barrier completion of block of threads `k`, an
arrive of each thread `k * S + i` (`i < S`) at index `i`, then a wait of each at index `S + i`,
all at phase `p` (`barLabel`). -/
def evOf (B S p : ℕ) : Option Sem.Event → List Tag
  | some (.access a) => if a.atomic.isSome ∧ a.write = false then [] else [(p, 0, accLabel B a)]
  | some (.barrier k) =>
    (List.range S).map (fun i => (p, i, barLabel .barArrive (k * S + i) k p)) ++
      (List.range S).map (fun i => (p, S + i, barLabel .barWait (k * S + i) k p))
  | none => []

/-- The tagged events of the trace `U` (oldest first) at block size `S`, position by position
(`evOf` at the bound `bound U`). -/
def tags (S : ℕ) (U : List Sem.Event) : List Tag :=
  (List.range U.length).flatMap fun p => evOf (bound U) S p U[p]?

/-- The PTX interleaving of the tagged events `T`: its events are `T` in order, with their
labels, and no dependencies. The event maps `ofTrace` and (MojoProof/Bridge/AMD.lean) `ofTraceA`
are such interleavings. -/
def ofTags (T : List Tag) : PTX.Interleaving where
  n := T.length
  lab i := (T[i.1]'i.2).2.2
  dep _ _ := False
  sdep _ _ := False

/-- **The event map**: the PTX interleaving of the trace `U` (oldest first) at block size `S`:
its events are `tags S U` in order, with their labels, and no dependencies (`ofTags`). A grid's
is `ofGrid`. -/
def ofTrace (S : ℕ) (U : List Sem.Event) : PTX.Interleaving := ofTags (tags S U)

/-- The PTX interleaving of the grid `g` of launch `L`: `ofTrace` at `L`'s block size and `g`'s
trace, oldest first. -/
def ofGrid (L : Sem.Launch) (g : Sem.Grid) : PTX.Interleaving :=
  ofTrace (Sem.volume L.block) g.mem.trace.reverse

/-- The tag of the event `i` of `ofTrace S U`. -/
def tag (S : ℕ) (U : List Sem.Event) (i : Fin (ofTrace S U).n) : Tag := (tags S U)[i.1]'i.2

/-- Position order, then index order: `x` is at an earlier position than `y`, or at the same
position and an earlier index. -/
def Lex (x y : Tag) : Prop := x.1 < y.1 ∨ (x.1 = y.1 ∧ x.2.1 < y.2.1)

/-- `Lex` is irreflexive. -/
theorem lex_irrefl (x : Tag) : ¬ Lex x x :=
  fun h => h.elim (Nat.lt_irrefl _) fun h => Nat.lt_irrefl _ h.2

/-- What `evOf` gives, for every bound, block size, position and trace event: a memory event of
an access at index 0, or an arrive at index `i` or a wait at index `S + i` of thread `k * S + i`
of a barrier completion of `k`, for some `i < S`. -/
theorem mem_evOf {B S p : ℕ} {o : Option Sem.Event} {x : Tag} (h : x ∈ evOf B S p o) :
    (∃ a, o = some (.access a) ∧ x = (p, 0, accLabel B a)) ∨
    ∃ k i, o = some (.barrier k) ∧ i < S ∧
      (x = (p, i, barLabel .barArrive (k * S + i) k p) ∨
        x = (p, S + i, barLabel .barWait (k * S + i) k p)) := by
  rcases o with _ | (a | k)
  · simp [evOf] at h
  · left
    simp only [evOf] at h
    split at h
    · exact nomatch h
    · exact ⟨a, rfl, List.mem_singleton.1 h⟩
  · right
    simp only [evOf, List.mem_append, List.mem_map, List.mem_range] at h
    rcases h with ⟨i, hi, rfl⟩ | ⟨i, hi, rfl⟩
    · exact ⟨k, i, rfl, hi, .inl rfl⟩
    · exact ⟨k, i, rfl, hi, .inr rfl⟩

/-- Every tagged event of `evOf` at position `p` is tagged `p`. -/
theorem evOf_fst {B S p : ℕ} {o : Option Sem.Event} {x : Tag} (h : x ∈ evOf B S p o) :
    x.1 = p := by
  rcases mem_evOf h with ⟨a, -, rfl⟩ | ⟨k, i, -, -, rfl | rfl⟩ <;> rfl

/-- The tagged events of one position are in `Lex` order, for every bound, block size, position
and trace event. -/
theorem evOf_pairwise (B S p : ℕ) (o : Option Sem.Event) : (evOf B S p o).Pairwise Lex := by
  rcases o with _ | (a | k)
  · exact .nil
  · simp only [evOf]
    split
    · exact .nil
    · exact .cons (fun _ h => nomatch h) .nil
  · simp only [evOf]
    refine List.pairwise_append.2 ⟨?_, ?_, ?_⟩
    · exact List.pairwise_map.2 (List.pairwise_lt_range.imp fun h => Or.inr ⟨rfl, h⟩)
    · exact List.pairwise_map.2
        (List.pairwise_lt_range.imp fun h => Or.inr ⟨rfl, Nat.add_lt_add_left h S⟩)
    · intro x hx y hy
      simp only [List.mem_map, List.mem_range] at hx hy
      obtain ⟨i, hi, rfl⟩ := hx
      obtain ⟨j, -, rfl⟩ := hy
      exact Or.inr ⟨rfl, Nat.lt_of_lt_of_le hi (Nat.le_add_right S j)⟩

/-- **The tagged events of a trace are in `Lex` order**, for every block size and trace. -/
theorem tags_pairwise (S : ℕ) (U : List Sem.Event) : (tags S U).Pairwise Lex := by
  unfold tags
  refine List.pairwise_flatMap.2 ⟨fun p _ => evOf_pairwise _ _ _ _, ?_⟩
  refine List.pairwise_lt_range.imp fun {p q} hpq x hx y hy => Or.inl ?_
  rw [evOf_fst hx, evOf_fst hy]
  exact hpq

/-- Membership in `tags`, for every block size and trace: a tagged event of some position's
`evOf`. -/
theorem mem_tags {S : ℕ} {U : List Sem.Event} {x : Tag} :
    x ∈ tags S U ↔ ∃ p, p < U.length ∧ x ∈ evOf (bound U) S p U[p]? := by
  unfold tags
  simp only [List.mem_flatMap, List.mem_range]

/-- Every event of `ofTrace S U` comes from some position of `U`, for every block size and
trace. -/
theorem decode {S : ℕ} {U : List Sem.Event} (i : Fin (ofTrace S U).n) :
    ∃ p, p < U.length ∧ tag S U i ∈ evOf (bound U) S p U[p]? :=
  mem_tags.1 (List.getElem_mem i.2)

/-- Every tagged event of `T` is the tag of some event of `ofTags T`, for every list of tags. -/
theorem ofTags_exists {T : List Tag} {x : Tag} (h : x ∈ T) :
    ∃ i : Fin (ofTags T).n, T[i.1]'i.2 = x :=
  let ⟨i, hi, e⟩ := List.getElem_of_mem h
  ⟨⟨i, hi⟩, e⟩

/-- **Order of `ofTags` is `Lex` order**, for every list of tags in `Lex` order and two events of
`ofTags T`: an event whose tag precedes another's in `Lex` precedes it. -/
theorem ofTags_lt {T : List Tag} (hT : T.Pairwise Lex) {i j : Fin (ofTags T).n}
    (h : Lex (T[i.1]'i.2) (T[j.1]'j.2)) : i < j := by
  rcases Nat.lt_trichotomy i.1 j.1 with h' | h' | h'
  · exact h'
  · have e : i = j := Fin.ext h'
    subst e
    exact absurd h (lex_irrefl _)
  · have h2 : Lex (T[j.1]'j.2) (T[i.1]'i.2) := List.pairwise_iff_getElem.1 hT _ _ j.2 i.2 h'
    unfold Lex at h h2
    exfalso
    omega

/-- **Distinct events of `ofTags` have distinct tags**, for every list of tags in `Lex` order. -/
theorem ofTags_inj {T : List Tag} (hT : T.Pairwise Lex) {i j : Fin (ofTags T).n}
    (h : T[i.1]'i.2 = T[j.1]'j.2) : i = j := by
  rcases Nat.lt_trichotomy i.1 j.1 with h' | h' | h'
  · have h2 : Lex (T[i.1]'i.2) (T[j.1]'j.2) := List.pairwise_iff_getElem.1 hT _ _ i.2 j.2 h'
    rw [h] at h2
    exact absurd h2 (lex_irrefl _)
  · exact Fin.ext h'
  · have h2 : Lex (T[j.1]'j.2) (T[i.1]'i.2) := List.pairwise_iff_getElem.1 hT _ _ j.2 i.2 h'
    rw [h] at h2
    exact absurd h2 (lex_irrefl _)

/-- Every tagged event of a trace is some event's tag, for every block size and trace. -/
theorem exists_tag {S : ℕ} {U : List Sem.Event} {x : Tag} (h : x ∈ tags S U) :
    ∃ i : Fin (ofTrace S U).n, tag S U i = x :=
  ofTags_exists h

/-- **Trace order is `Lex` order**, for every block size, trace and two events: an event whose
tag precedes another's in `Lex` precedes it in the interleaving. -/
theorem lt_of_lex {S : ℕ} {U : List Sem.Event} {i j : Fin (ofTrace S U).n}
    (h : Lex (tag S U i) (tag S U j)) : i < j :=
  ofTags_lt (tags_pairwise S U) h

/-- **Distinct events have distinct tags**, for every block size and trace. -/
theorem tag_inj {S : ℕ} {U : List Sem.Event} {i j : Fin (ofTrace S U).n}
    (h : tag S U i = tag S U j) : i = j :=
  ofTags_inj (tags_pairwise S U) h

/-- The label of an event of `ofTrace S U` is its tag's. -/
theorem lab_eq {S : ℕ} {U : List Sem.Event} (i : Fin (ofTrace S U).n) :
    (ofTrace S U).toCand.lab i = (tag S U i).2.2 := rfl

/-- **A memory event comes from an access**, for every block size, trace and event of
`ofTrace S U` that is a memory operation: some position of `U` holds an access whose label is
the event's, at index 0. -/
theorem acc_of_isMem {S : ℕ} {U : List Sem.Event} {i : Fin (ofTrace S U).n}
    (h : ((ofTrace S U).toCand.lab i).IsMem) :
    ∃ p e, U[p]? = some (.access e) ∧ tag S U i = (p, 0, accLabel (bound U) e) := by
  obtain ⟨p, -, hx⟩ := decode i
  rw [lab_eq] at h
  rcases mem_evOf hx with ⟨a, ho, hx'⟩ | ⟨k, j, -, -, hx' | hx'⟩
  · exact ⟨p, a, ho, hx'⟩
  all_goals
    rw [hx'] at h
    simp [PTX.Label.IsMem, PTX.Label.IsRead, PTX.Label.IsWrite, barLabel] at h

/-! ## Validity -/

/-- **Every event map is a valid interleaving**, for every block size and trace: it has no
dependencies, and each barrier wait follows every arrive it synchronizes with (`Cand.BarSW`):
both come from one barrier completion, since the phase is the completion's position, and its
arrives come before its waits. -/
theorem valid (S : ℕ) (U : List Sem.Event) : (ofTrace S U).Valid := by
  refine ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, ?_⟩
  rintro x y ⟨hka, hkw, -, hph, -⟩
  rw [lab_eq] at hka hkw hph
  rw [lab_eq] at hph
  obtain ⟨p, -, hx⟩ := decode x
  obtain ⟨q, -, hy⟩ := decode y
  rcases mem_evOf hx with ⟨a, -, hx'⟩ | ⟨k, i, -, hi, hx' | hx'⟩ <;>
    rw [hx'] at hka hph
  · rcases accKind_cases a with h | h | h <;> simp [accLabel, h] at hka
  · rcases mem_evOf hy with ⟨a, -, hy'⟩ | ⟨k', j, -, -, hy' | hy'⟩ <;>
      rw [hy'] at hkw hph
    · rcases accKind_cases a with h | h | h <;> simp [accLabel, h] at hkw
    · simp [barLabel] at hkw
    · simp only [barLabel] at hph
      exact lt_of_lex (by
        rw [hx', hy']; exact Or.inr ⟨hph, Nat.lt_of_lt_of_le hi (Nat.le_add_right S j)⟩)
  · simp [barLabel] at hka

/-! ## Race freedom -/

/-- **An access's events have moral strength when they are commuting `atomicrmw`s on the same
bytes**, for every block size, trace, fence proxy reading and two events of `ofTrace S U` whose
labels are those of the accesses `e` and `a`, when `e` is by an `atomicrmw` and `a` by one of the
same operation, pointer and length: both are strong at `.gpu` scope of one GPU, act in the
generic proxy and access the same bytes (`Cand.MS`). -/
theorem ms_of_atomic {S : ℕ} {U : List Sem.Event} {fp : FenceProxy} {i j : Fin (ofTrace S U).n}
    {B : ℕ} {e a : Sem.Access} (hi : (ofTrace S U).toCand.lab i = accLabel B e)
    (hj : (ofTrace S U).toCand.lab j = accLabel B a) (hs : e.atomic.isSome = true)
    (hat : e.atomic = a.atomic) (hp : e.ptr = a.ptr) (hl : e.len = a.len) :
    (ofTrace S U).toCand.MS fp i j := by
  have hs' : a.atomic.isSome = true := hat ▸ hs
  unfold PTX.Cand.MS
  rw [hi, hj, accLabel_actsIn, accLabel_actsIn]
  refine ⟨Or.inr ⟨?_, ?_, rfl, rfl⟩, by simp, rfl, fun _ _ => ⟨?_, hl⟩⟩
  · simp [PTX.Label.Strong, accLabel, hs]
  · simp [PTX.Label.Strong, accLabel, hs']
  · show addr B e.ptr = addr B a.ptr
    rw [hp]

/-- Causality from base causality between two access events, for every block size, trace, fence
proxy reading, causality shape and two events of `ofTrace S U` that are access events and
overlap: base causality is proxy-preserved (one view, both generic), so it is causality order
(`Cand.Cause`). -/
theorem cause_of_base {S : ℕ} {U : List Sem.Event} {fp : FenceProxy} {cs : CausalityShape}
    {i j : Fin (ofTrace S U).n} {B : ℕ} {e a : Sem.Access}
    (hi : (ofTrace S U).toCand.lab i = accLabel B e)
    (hj : (ofTrace S U).toCand.lab j = accLabel B a) (hb : (ofTrace S U).toCand.Base fp i j)
    (ho : ((ofTrace S U).toCand.lab i).Overlap ((ofTrace S U).toCand.lab j)) :
    (ofTrace S U).toCand.Cause fp cs i j := by
  refine Or.inl ⟨hb, ho, Or.inl ⟨?_, Or.inl ⟨?_, ?_⟩⟩⟩
  · rw [hi, hj]; rfl
  · rw [hi]; exact accLabel_actsIn B e fp
  · rw [hj]; exact accLabel_actsIn B a fp

/-- **Two conflicting access events in trace order are ordered or morally strong**, for every
block size `S`, trace `U` whose accesses are by threads of `N` blocks of `S` threads in their
blocks (`hU`) and in which every two conflicting accesses at positions `p < q` of two threads are
ordered by a barrier of their block between them (`hr`), fence proxy reading, causality shape,
and two events of `ofTrace S U` from accesses at positions `p < q` that conflict at a byte: the
first precedes the second in causality order (`Cand.Cause`), or each is morally strong with the
other (`Cand.MS`). Same thread: program order. Two threads with a barrier of their block between
them: program order to the first thread's arrive, the barrier's synchronization to the second
thread's wait (R-BAR-PHASE), program order to the second access. Commuting `atomicrmw`s on the
same bytes: moral strength. -/
theorem cause_or_ms {S N : ℕ} {U : List Sem.Event}
    (hU : ∀ a, Sem.Event.access a ∈ U → a.who.thread < N * S ∧ a.who.cta = a.who.thread / S)
    (hr : ∀ (p q : ℕ) (e a : Sem.Access), p < q → U[p]? = some (Sem.Event.access e) →
      U[q]? = some (Sem.Event.access a) → e.who.thread ≠ a.who.thread → a.conflict e = true →
      e.who.cta = a.who.cta ∧ ∃ k, p < k ∧ k < q ∧ U[k]? = some (Sem.Event.barrier a.who.cta))
    {fp : FenceProxy} {cs : CausalityShape} {i j : Fin (ofTrace S U).n} {p q : ℕ}
    {e a : Sem.Access} (hpq : p < q) (hp : U[p]? = some (.access e))
    (hq : U[q]? = some (.access a)) (hi : tag S U i = (p, 0, accLabel (bound U) e))
    (hj : tag S U j = (q, 0, accLabel (bound U) a)) {ℓ : ℕ}
    (hc : (ofTrace S U).toCand.Conflict i j ℓ) :
    (ofTrace S U).toCand.Cause fp cs i j ∨
      ((ofTrace S U).toCand.MS fp i j ∧ (ofTrace S U).toCand.MS fp j i) := by
  have he : Sem.Event.access e ∈ U :=
    let ⟨h1, h2⟩ := List.getElem?_eq_some_iff.1 hp; h2 ▸ List.getElem_mem h1
  have ha : Sem.Event.access a ∈ U :=
    let ⟨h1, h2⟩ := List.getElem?_eq_some_iff.1 hq; h2 ▸ List.getElem_mem h1
  have hli : (ofTrace S U).toCand.lab i = accLabel (bound U) e := by rw [lab_eq, hi]
  have hlj : (ofTrace S U).toCand.lab j = accLabel (bound U) a := by rw [lab_eq, hj]
  obtain ⟨-, hbi, hbj, hw⟩ := hc
  have hov : ((ofTrace S U).toCand.lab i).Overlap ((ofTrace S U).toCand.lab j) := ⟨ℓ, hbi, hbj⟩
  rw [hli] at hbi
  rw [hlj] at hbj
  rw [hli, hlj, accLabel_isWrite, accLabel_isWrite] at hw
  have hlt : i < j := lt_of_lex (by rw [hi, hj]; exact Or.inl hpq)
  have hS : 0 < S := Nat.pos_of_ne_zero fun h0 => by
    have := (hU e he).1
    rw [h0, Nat.mul_zero] at this
    exact Nat.not_lt_zero _ this
  by_cases hth : e.who.thread = a.who.thread
  · -- one thread: program order
    have hcta : e.who.cta = a.who.cta := by rw [(hU e he).2, (hU a ha).2, hth]
    have hpo : (ofTrace S U).toCand.po i j := by
      refine ⟨hlt, ?_⟩
      show ((ofTrace S U).toCand.lab i).SameThread ((ofTrace S U).toCand.lab j)
      rw [hli, hlj]
      show (0, 0, e.who.cta, e.who.thread) = (0, 0, a.who.cta, a.who.thread)
      rw [hcta, hth]
    have hb : (ofTrace S U).toCand.Base fp i j := by
      unfold PTX.Cand.Base
      exact Relation.TransGen.single (Or.inl hpo)
    exact .inl (cause_of_base hli hlj hb hov)
  · cases hcf : a.conflict e
    · -- commuting atomicrmws on the same bytes: moral strength
      obtain ⟨h1, h2, h3, h4⟩ := eq_of_not_conflict (overlaps_of_byte ha he hbj hbi)
        (by rcases hw with h | h <;> simp [h]) hcf
      exact .inr ⟨ms_of_atomic hli hlj (h2 ▸ h1) h2.symm h3.symm h4.symm,
        ms_of_atomic hlj hli h1 h2 h3 h4⟩
    · -- a barrier of their block between them
      obtain ⟨hcta, k, hpk, hkq, hk⟩ := hr p q e a hpq hp hq hth hcf
      have hk' : k < U.length := (List.getElem?_eq_some_iff.1 hk).1
      have ht1 : a.who.cta * S + e.who.thread % S = e.who.thread := by
        rw [← hcta, (hU e he).2]; exact Nat.div_add_mod' _ _
      have ht2 : a.who.cta * S + a.who.thread % S = a.who.thread := by
        rw [(hU a ha).2]; exact Nat.div_add_mod' _ _
      obtain ⟨u, hu⟩ := exists_tag (S := S) (U := U)
        (x := (k, e.who.thread % S, barLabel .barArrive (a.who.cta * S + e.who.thread % S)
          a.who.cta k))
        (mem_tags.2 ⟨k, hk', by
          rw [hk]
          simp only [evOf]
          exact List.mem_append_left _
            (List.mem_map.2 ⟨_, List.mem_range.2 (Nat.mod_lt _ hS), rfl⟩)⟩)
      obtain ⟨w, hw'⟩ := exists_tag (S := S) (U := U)
        (x := (k, S + a.who.thread % S, barLabel .barWait (a.who.cta * S + a.who.thread % S)
          a.who.cta k))
        (mem_tags.2 ⟨k, hk', by
          rw [hk]
          simp only [evOf]
          exact List.mem_append_right _
            (List.mem_map.2 ⟨_, List.mem_range.2 (Nat.mod_lt _ hS), rfl⟩)⟩)
      have hlu := lab_eq u
      have hlw := lab_eq w
      rw [hu, ht1] at hlu
      rw [hw', ht2] at hlw
      have h1 : (ofTrace S U).toCand.po i u := by
        refine ⟨lt_of_lex (by rw [hi, hu]; exact Or.inl hpk), ?_⟩
        show ((ofTrace S U).toCand.lab i).SameThread ((ofTrace S U).toCand.lab u)
        rw [hli, hlu]
        show (0, 0, e.who.cta, e.who.thread) = (0, 0, a.who.cta, e.who.thread)
        rw [hcta]
      have h2 : (ofTrace S U).toCand.BarSW u w := by
        unfold PTX.Cand.BarSW
        rw [hlu, hlw]
        exact ⟨rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩, rfl⟩
      have h3 : (ofTrace S U).toCand.po w j := by
        refine ⟨lt_of_lex (by rw [hw', hj]; exact Or.inl hkq), ?_⟩
        show ((ofTrace S U).toCand.lab w).SameThread ((ofTrace S U).toCand.lab j)
        rw [hlw, hlj]
        exact rfl
      have hb : (ofTrace S U).toCand.Base fp i j := by
        unfold PTX.Cand.Base
        exact Relation.TransGen.tail (Relation.TransGen.tail (Relation.TransGen.single (Or.inl h1))
          (Or.inr (Or.inr (Or.inl h2)))) (Or.inl h3)
      exact .inl (cause_of_base hli hlj hb hov)

/-- **No data race in the event map of a barrier-ordered trace**, for every block size `S`, trace
`U` whose accesses are by threads of `N` blocks of `S` threads in their blocks (`hU`) and in
which every two conflicting accesses at positions `p < q` of two threads are ordered by a barrier
of their block between them (`hr`, MojoProof's race freedom by positions, `racy_sig_rev`), fence
proxy reading and causality shape: the candidate of `ofTrace S U` has no data race
(`Cand.DataRace`). -/
theorem not_dataRace {S N : ℕ} {U : List Sem.Event}
    (hU : ∀ a, Sem.Event.access a ∈ U → a.who.thread < N * S ∧ a.who.cta = a.who.thread / S)
    (hr : ∀ (p q : ℕ) (e a : Sem.Access), p < q → U[p]? = some (Sem.Event.access e) →
      U[q]? = some (Sem.Event.access a) → e.who.thread ≠ a.who.thread → a.conflict e = true →
      e.who.cta = a.who.cta ∧ ∃ k, p < k ∧ k < q ∧ U[k]? = some (Sem.Event.barrier a.who.cta))
    (fp : FenceProxy) (cs : CausalityShape) :
    ¬ (ofTrace S U).toCand.DataRace fp cs := by
  rintro ⟨i, j, ℓ, hc, h1, h2, h3⟩
  obtain ⟨p, e, hp, hi⟩ := acc_of_isMem hc.2.1.1
  obtain ⟨q, a, hq, hj⟩ := acc_of_isMem hc.2.2.1.1
  rcases Nat.lt_trichotomy p q with hpq | rfl | hpq
  · rcases cause_or_ms hU hr hpq hp hq hi hj hc with h | h
    · exact h1 h
    · exact h3 h.1
  · rw [hp] at hq
    cases hq
    exact hc.1 (tag_inj (hi.trans hj.symm))
  · rcases cause_or_ms hU hr hpq hq hp hj hi ⟨hc.1.symm, hc.2.2.1, hc.2.1, hc.2.2.2.symm⟩
      with h | h
    · exact h2 h
    · exact h3 h.2

/-! ## Headlines: traces and grids -/

/-- **MojoProof's race freedom by positions**, for every launch `L` and trace `tr` (newest first)
whose accesses are by threads of `L` in their blocks of threads (`hU`) and that is shaped
(`Trace.Shaped`, oldest first): if MojoProof's `racy` at `sig` finds no race in it, every two
conflicting accesses at positions `p < q` of `tr.reverse` by two threads are of one block of
threads and have a barrier of that block at a position strictly between them (`racy_sig_rev`).
It is the premise `hr` of `not_dataRace` and of the AMD map's `not_hsaRace`. -/
theorem barrier_between {L : Sem.Launch} {tr : List Sem.Event}
    (hU : ∀ a, Sem.Event.access a ∈ tr → a.who.thread < Sem.volume L.grid * Sem.volume L.block ∧
      a.who.cta = a.who.thread / Sem.volume L.block)
    (hs : Sem.Trace.Shaped tr.reverse)
    (hr : MojoProof.Core.racy Sem.sig (tr.map (Sem.Event.toCore L)).reverse = false) :
    ∀ (p q : ℕ) (e a : Sem.Access), p < q → tr.reverse[p]? = some (Sem.Event.access e) →
      tr.reverse[q]? = some (Sem.Event.access a) → e.who.thread ≠ a.who.thread →
      a.conflict e = true → e.who.cta = a.who.cta ∧
        ∃ k, p < k ∧ k < q ∧ tr.reverse[k]? = some (Sem.Event.barrier a.who.cta) := by
  intro p q e a hpq hp hq ht hc
  by_contra hn
  have := (Sem.racy_sig_rev hU hs).2 ⟨p, q, e, a, hpq, hp, hq, ht, hc, hn⟩
  rw [hr] at this
  exact Bool.false_ne_true this

/-- **A race-free MojoProof trace has an event map with no data race**, for every launch `L`,
trace `tr` (newest first) whose accesses are by threads of `L` in their blocks of threads (`hU`)
and that is shaped (`Trace.Shaped`, oldest first), fence proxy reading and causality shape: if
MojoProof's `racy` at `sig` finds no race in it, the candidate of its event map has no data race
(`not_dataRace` at `barrier_between`). -/
theorem trace_noRace {L : Sem.Launch} {tr : List Sem.Event}
    (hU : ∀ a, Sem.Event.access a ∈ tr → a.who.thread < Sem.volume L.grid * Sem.volume L.block ∧
      a.who.cta = a.who.thread / Sem.volume L.block)
    (hs : Sem.Trace.Shaped tr.reverse)
    (hr : MojoProof.Core.racy Sem.sig (tr.map (Sem.Event.toCore L)).reverse = false)
    (fp : FenceProxy) (cs : CausalityShape) :
    ¬ (ofTrace (Sem.volume L.block) tr.reverse).toCand.DataRace fp cs :=
  not_dataRace (N := Sem.volume L.grid) (fun a ha => hU a (List.mem_reverse.1 ha))
    (barrier_between hU hs hr) fp cs

/-- **A race-free MojoProof trace is a PTX run `PTX95` allows**, for every launch `L`, trace `tr`
(newest first) whose accesses are by threads of `L` in their blocks of threads (`hU`) and that is
shaped (`Trace.Shaped`, oldest first), and option `o`: if MojoProof's `racy` at `sig` finds no
race in it, the candidate of its event map (`ofTrace`) satisfies every clause of `o`
(`Cand.Allowed`, by `PTX.tsc_ptx95` at `valid` and `trace_noRace`). -/
theorem trace_allowed {L : Sem.Launch} {tr : List Sem.Event}
    (hU : ∀ a, Sem.Event.access a ∈ tr → a.who.thread < Sem.volume L.grid * Sem.volume L.block ∧
      a.who.cta = a.who.thread / Sem.volume L.block)
    (hs : Sem.Trace.Shaped tr.reverse)
    (hr : MojoProof.Core.racy Sem.sig (tr.map (Sem.Event.toCore L)).reverse = false)
    (o : PTXOptions) : (ofTrace (Sem.volume L.block) tr.reverse).toCand.Allowed o :=
  PTX.tsc_ptx95 o (valid _ _) (trace_noRace hU hs hr _ _)

/-- **Every grid of a race-free MojoProof run has an event map with no data race**, for every
program, kernel, launch, arguments, memory, address choice, oracle, fence proxy reading and
causality shape: if the launch starts at `(g₀, c)` and its run is race free (`Grid.RaceFree`),
every grid `g` it reaches has an event map (`ofGrid L g`) whose candidate has no data race. The
premises of `trace_noRace` hold at every reachable grid (`Grid.start_reach_fits`). -/
theorem grid_noRace {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} {g₀ g : Sem.Grid}
    {c : ℕ → Sem.Ctx} (h : Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c))
    (hrf : Sem.Grid.RaceFree L c g₀) (hg : Relation.ReflTransGen (Sem.Grid.Step L c) g₀ g)
    (fp : FenceProxy) (cs : CausalityShape) : ¬ (ofGrid L g).toCand.DataRace fp cs :=
  have hf := Sem.Grid.start_reach_fits h hg
  trace_noRace hf.trace hf.2 (hrf g hg) fp cs

/-- **Every grid of a race-free MojoProof run is a PTX run `PTX95` allows**, for every program,
kernel, launch, arguments, memory, address choice, oracle and option: if the launch starts at
`(g₀, c)` and its run is race free (`Grid.RaceFree`), every grid `g` it reaches has an event map
(`ofGrid L g`) whose candidate satisfies every clause of `o` (`Cand.Allowed`; `trace_allowed` at
the trace facts of `Grid.start_reach_fits`). -/
theorem grid_allowed {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} {g₀ g : Sem.Grid}
    {c : ℕ → Sem.Ctx} (h : Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c))
    (hrf : Sem.Grid.RaceFree L c g₀) (hg : Relation.ReflTransGen (Sem.Grid.Step L c) g₀ g)
    (o : PTXOptions) : (ofGrid L g).toCand.Allowed o :=
  have hf := Sem.Grid.start_reach_fits h hg
  trace_allowed hf.trace hf.2 (hrf g hg) o

/-! ## Layer 2: sound kernels -/

/-- **A sound kernel's runs are PTX runs `PTX95` allows, with the kernel's observations**, for
every program, kernel, launch, arguments, memory, admission `adm`, observation `obs` and relation
`R` such that the kernel is sound (`Kernel.Sound`; `Kernel.Safe` is the case `R = True`), and
every address choice and oracle `adm` admits: the launch starts at some `(g₀, c)`, and every grid
`g` it reaches has an event map (`ofGrid L g`) whose candidate satisfies every clause of every
option (`Cand.Allowed`), and if every thread has returned at `g` (`Core.Done`), `obs` at `g`'s
memory is a value meeting `R`. The observation and the PTX run are of the same grid: the
candidate is the event structure of the run ending at `g` (labels carry no values), and the
value is `obs g.mem`. Restricting premises: those of `Kernel.Sound` alone; the event map reads
MojoProof's trace as the module docstring says (no async copies are mapped). -/
theorem kernel_allowed {β : Type} {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    {obs : Sem.Mem → Option β} {R : β → Prop} (h : Sem.Kernel.Sound prog fn L args m adm obs R)
    {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} (ha : adm ch ω) :
    ∃ g₀ c, Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) ∧
      ∀ g, Relation.ReflTransGen (Sem.Grid.Step L c) g₀ g →
        (∀ o, (ofGrid L g).toCand.Allowed o) ∧
        (MojoProof.Core.Done Sem.sig (g, L, c) → ∃ y, obs g.mem = some y ∧ R y) :=
  let ⟨g₀, c, hs, hS⟩ := h ch ω ha
  ⟨g₀, c, hs, fun g hg => ⟨grid_allowed hs hS.raceFree hg, hS.post g hg⟩⟩

/-! ## The contract -/

/-- The event maps by `f` of the runs of kernel `fn` of `prog` launched with `L` on `args` and
`m`: the interleavings `f L g` of the grids `g` reachable from the start at every address choice
and oracle that `adm` admits. `runs` is the case `ofGrid`; MojoProof/Bridge/AMD.lean's `kernelProgA`
reads the case `ofGridA`. -/
def runsOf (f : Sem.Launch → Sem.Grid → PTX.Interleaving) (prog : LLVM.Program) (fn : LLVM.Func)
    (L : Sem.Launch) (args : List Sem.Val) (m : Sem.Mem) (adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop) :
    Set PTX.Interleaving :=
  {tr | ∃ ch ω g₀ c g, adm ch ω ∧ Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) ∧
    Relation.ReflTransGen (Sem.Grid.Step L c) g₀ g ∧ tr = f L g}

/-- The event maps of the runs of kernel `fn` of `prog` launched with `L` on `args` and `m`: the
event maps (`ofGrid`) of the grids reachable from the start at every address choice and oracle
that `adm` admits (`runsOf ofGrid`). -/
def runs (prog : LLVM.Program) (fn : LLVM.Func) (L : Sem.Launch) (args : List Sem.Val)
    (m : Sem.Mem) (adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop) : Set PTX.Interleaving :=
  runsOf ofGrid prog fn L args m adm

/-- The PTX program of kernel `fn` of `prog` launched with `L` on `args` and `m` under `adm`:
its candidates at every GPUCore launch are those of the valid event maps of its runs (`runs`,
`PTX.Prog.ofTraces`). The GPUCore launch is not read: MojoProof's launch `L` fixes the grid. -/
def kernelProg (prog : LLVM.Program) (fn : LLVM.Func) (L : Sem.Launch) (args : List Sem.Val)
    (m : Sem.Mem) (adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop) : PTX.Prog :=
  PTX.Prog.ofTraces fun _ => runs prog fn L args m adm

/-- **A sound kernel's PTX program is consistent under `PTX95`**, for every program, kernel,
launch, arguments, memory, admission, observation and relation such that the kernel is sound
(`Kernel.Sound`), every observations `O` of its PTX program (`kernelProg`), option `o`, GPUCore
launch and execution `X` of the program in `ptxSpace`: `X` satisfies the clauses of `PTX95 o`
(`PTX95.tsc` at `grid_noRace`). Every candidate of `kernelProg` is the event map of a reachable
grid of a run at an admitted address choice and oracle, and that run is race free. -/
theorem kernel_consistent {β : Type} {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    {obs : Sem.Mem → Option β} {R : β → Prop} (h : Sem.Kernel.Sound prog fn L args m adm obs R)
    {O : PTX.SpaceObs (kernelProg prog fn L args m adm)} {o : PTXOptions} {K : Launch}
    (X : (PTX.ptxSpace (kernelProg prog fn L args m adm) O).Exec K) :
    (PTX95 (kernelProg prog fn L args m adm) O o).Consistent X := by
  obtain ⟨tr, ⟨ch, ω, g₀, c, g, ha, hs, hg, rfl⟩, hv, hX⟩ := X.2
  obtain ⟨g₀', c', hs', hS⟩ := h ch ω ha
  have e := hs.symm.trans hs'
  simp only [Except.ok.injEq, Prod.mk.injEq] at e
  obtain ⟨rfl, rfl⟩ := e
  refine PTX95.tsc X hX hv ?_
  rw [hX]
  exact grid_noRace hs hS.raceFree hg _ _

end MojoProof.Bridge
