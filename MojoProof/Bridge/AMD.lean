import GPUCore.AMDContract
import GPUCore.SCContract
import MojoProof.Bridge.PTX

/-!
# The GPUCore bridge at AMD: the fenced event map, its HSA race freedom and the `AMD` contract

The event map of MojoProof/Bridge/PTX.lean (`ofTrace`) has no dependencies (`dep`, `sdep` are
`False`), so GPUCore's characterization of SC-consistency of a valid interleaving
(`PTX.Interleaving.scConsistent_iff`, GPUCore/SCContract.lean) makes its candidate
SC-consistent, and `PTX.Cand.SCConsistent.amdConsistent` (GPUCore/AMDContract.lean) makes it
consistent under the HSA/AMDGPU model's clauses (`Cand.AMDConsistent`). Under `AMD`, happens-before
through a barrier (`Cand.HsaBarSync`, AMDGPU-BAR-SW) needs a release fence before the arrive and an
acquire fence after the wait. MojoProof's trace logs no fence, so the AMD event map `ofTraceA`
reads each thread's barrier completion as a workgroup-scope release fence, the arrive, the wait and
a workgroup-scope acquire fence (`fenced`; docs/TRUST.md T42 cites the AMDGPU lowering of a
workgroup barrier). Results:

* `sc`, `amd`: for every block size and trace, the candidate of `ofTrace S U` is SC-consistent
  and `AMDConsistent`;
* `kernel_amd`: for every program, kernel, launch, arguments, memory and admission, every
  execution of the kernel's PTX program (`kernelProg`) under any observations satisfies the
  clauses of the contract `AMD` (no race-freedom premise, no `Applies`);
* `validA`, `amdA`: for every block size and trace, `ofTraceA S U` is a valid interleaving and its
  candidate is `AMDConsistent`;
* `not_hsaRace`, `trace_hsa`, `grid_hsa`: for every trace whose conflicting accesses of two
  threads have a barrier of their block between them (in particular every trace on which the
  core's `racy` is false, every reachable grid of a race-free start), the candidate of the AMD
  event map has no HSA race (`Cand.HsaRace`);
* `kernel_hsa`: for every sound kernel (`Sem.Kernel.Sound`) and admitted choice and oracle, every
  reachable grid maps to an `AMDConsistent` candidate with no HSA race, and the kernel's promise
  holds when the grid is done;
* `not_unaligned`: for every trace whose `atomicrmw` accesses are aligned in their blocks
  (`AtomicsAligned`), the AMD event map has no unaligned atomic (`Cand.HsaUnaligned`);
* `traces_amdContract`, `kernel_amdContract`: for every set of AMD event maps of race-free aligned
  traces, and so for every sound kernel whose reachable traces are aligned, `AMD` applies to the
  PTX program of the maps (for the kernel, its fenced PTX program `kernelProgA`:
  `GPUCore.AMDWellDefined`) and every execution of it is consistent under `AMD`.

All of these cover every program; MojoProofTest/BridgeAMD.lean has the instances.
-/

namespace MojoProof.Bridge

open GPUCore

/-- **The event map's candidate is SC-consistent**, for every block size `S` and trace `U`:
`ofTrace S U` is valid (`valid`) and has no dependency (`PTX.Interleaving.scConsistent_iff`). -/
theorem sc (S : ℕ) (U : List Sem.Event) : (ofTrace S U).toCand.SCConsistent :=
  (PTX.Interleaving.scConsistent_iff (valid S U)).2 ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩

/-- **The event map's candidate meets the HSA clauses**, for every block size `S` and trace `U`
(`sc`, `Cand.SCConsistent.amdConsistent`). -/
theorem amd (S : ℕ) (U : List Sem.Event) : (ofTrace S U).toCand.AMDConsistent :=
  (sc S U).amdConsistent

/-- **A kernel's PTX program is consistent under `AMD`**, for every program, kernel, launch,
arguments, memory, admission, observations `O` of its PTX program (`kernelProg`), GPUCore launch
and execution `X` of the program in `ptxSpace`: `X` satisfies `AMD`'s clauses (`amd`). No
soundness premise: every candidate of `kernelProg` is an event map (`PTX.Prog.ofTraces`). That
`AMD` applies at the launch (`AMDWellDefined`) is not stated (module docstring). -/
theorem kernel_amd {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch} {args : List Sem.Val}
    {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    {O : PTX.SpaceObs (kernelProg prog fn L args m adm)} {K : Launch}
    (X : (PTX.ptxSpace (kernelProg prog fn L args m adm) O).Exec K) :
    (AMD (kernelProg prog fn L args m adm) O).Consistent X := by
  obtain ⟨tr, ⟨ch, ω, g₀, c, g, -, -, -, rfl⟩, -, hX⟩ := X.2
  show X.1.AMDConsistent
  rw [hX]
  exact amd _ _

/-! ## The AMD event map: a barrier with its fences -/

/-- The fence of semantics `s` at the label `l`: `l` with kind `.fence` and semantics `s`, so of
`l`'s thread, block of threads and scope. At a barrier label (`barLabel`) it is a fence at
`.cta` (work-group) scope. -/
def fenceOf (s : PTX.Sem) (l : PTX.Label) : PTX.Label := { l with kind := .fence, sem := s }

/-- The tagged events of the AMD map for one tagged event `x` of the PTX map (`tags`), with `x`'s
index doubled: a barrier arrive preceded by a release fence of its thread, a barrier wait followed
by an acquire fence of its thread (docs/TRUST.md T42), and any other event alone. -/
def fenced (x : Tag) : List Tag :=
  match x.2.2.kind with
  | .barArrive => [(x.1, 2 * x.2.1, fenceOf .release x.2.2), (x.1, 2 * x.2.1 + 1, x.2.2)]
  | .barWait => [(x.1, 2 * x.2.1, x.2.2), (x.1, 2 * x.2.1 + 1, fenceOf .acquire x.2.2)]
  | _ => [(x.1, 2 * x.2.1, x.2.2)]

/-- A tagged event of `fenced x` is at `x`'s position and at index `2i` or `2i + 1` for `x`'s
index `i`, for every tagged event `x`. -/
theorem fenced_tag {x y : Tag} (h : y ∈ fenced x) :
    y.1 = x.1 ∧ 2 * x.2.1 ≤ y.2.1 ∧ y.2.1 ≤ 2 * x.2.1 + 1 := by
  obtain ⟨p, i, l⟩ := x
  cases hl : l.kind <;>
    simp only [fenced, hl, List.mem_cons, List.not_mem_nil, or_false] at h <;>
    rcases h with rfl | rfl <;> simp

/-- **A tagged event of `fenced x` that is not a fence is `x` at its new index**, for every tagged
event `x`: its label is `x`'s, at `x`'s position, at index `2i + 1` for a barrier arrive and `2i`
otherwise, `i` being `x`'s index. -/
theorem fenced_orig {x y : Tag} (h : y ∈ fenced x) (hk : y.2.2.kind ≠ .fence) :
    y = (x.1, 2 * x.2.1 + (if x.2.2.kind = .barArrive then 1 else 0), x.2.2) := by
  obtain ⟨p, i, l⟩ := x
  cases hl : l.kind <;>
    simp only [fenced, hl, List.mem_cons, List.not_mem_nil, or_false] at h <;>
    rcases h with rfl | rfl <;>
    first | exact absurd rfl hk | simp_all

/-- The release fence and the arrive of `fenced x` for a barrier arrive `x`, for every position,
index and arrive label. -/
theorem mem_fenced_arrive {p i : ℕ} {l : PTX.Label} (h : l.kind = .barArrive) :
    (p, 2 * i, fenceOf .release l) ∈ fenced (p, i, l) ∧ (p, 2 * i + 1, l) ∈ fenced (p, i, l) := by
  simp [fenced, h]

/-- The wait and the acquire fence of `fenced x` for a barrier wait `x`, for every position,
index and wait label. -/
theorem mem_fenced_wait {p i : ℕ} {l : PTX.Label} (h : l.kind = .barWait) :
    (p, 2 * i, l) ∈ fenced (p, i, l) ∧ (p, 2 * i + 1, fenceOf .acquire l) ∈ fenced (p, i, l) := by
  simp [fenced, h]

/-- The tagged events of `fenced x` are in `Lex` order, for every tagged event. -/
theorem fenced_pairwise (x : Tag) : (fenced x).Pairwise Lex := by
  obtain ⟨p, i, l⟩ := x
  cases hl : l.kind <;> simp [fenced, hl, Lex]

/-- The tagged events of the AMD map of the trace `U` (oldest first) at block size `S`: those of
the PTX map (`tags`), each with its fences (`fenced`). -/
def tagsA (S : ℕ) (U : List Sem.Event) : List Tag := (tags S U).flatMap fenced

/-- **The AMD event map**: the PTX interleaving of the trace `U` (oldest first) at block size `S`
whose events are `tagsA S U` in order (`ofTags`): the PTX map's events, each barrier arrive after
a release fence of its thread at `.cta` scope and each barrier wait before an acquire fence of its
thread at `.cta` scope. A grid's is `ofGridA`. -/
def ofTraceA (S : ℕ) (U : List Sem.Event) : PTX.Interleaving := ofTags (tagsA S U)

/-- The AMD event map of the grid `g` of launch `L`: `ofTraceA` at `L`'s block size and `g`'s
trace, oldest first. -/
def ofGridA (L : Sem.Launch) (g : Sem.Grid) : PTX.Interleaving :=
  ofTraceA (Sem.volume L.block) g.mem.trace.reverse

/-- The tag of the event `i` of `ofTraceA S U`. -/
def tagA (S : ℕ) (U : List Sem.Event) (i : Fin (ofTraceA S U).n) : Tag := (tagsA S U)[i.1]'i.2

/-- **The tagged events of the AMD map are in `Lex` order**, for every block size and trace. -/
theorem tagsA_pairwise (S : ℕ) (U : List Sem.Event) : (tagsA S U).Pairwise Lex := by
  refine List.pairwise_flatMap.2 ⟨fun x _ => fenced_pairwise x, ?_⟩
  refine (tags_pairwise S U).imp fun {x y} hxy a ha b hb => ?_
  obtain ⟨h1, h2, h3⟩ := fenced_tag ha
  obtain ⟨h4, h5, h6⟩ := fenced_tag hb
  unfold Lex at hxy ⊢
  omega

/-- Trace order of the AMD map is `Lex` order, for every block size, trace and two events. -/
theorem lt_of_lexA {S : ℕ} {U : List Sem.Event} {i j : Fin (ofTraceA S U).n}
    (h : Lex (tagA S U i) (tagA S U j)) : i < j :=
  ofTags_lt (tagsA_pairwise S U) h

/-- Every tagged event of the AMD map is some event's tag, for every block size and trace. -/
theorem exists_tagA {S : ℕ} {U : List Sem.Event} {x : Tag} (h : x ∈ tagsA S U) :
    ∃ i : Fin (ofTraceA S U).n, tagA S U i = x :=
  ofTags_exists h

/-- The label of an event of `ofTraceA S U` is its tag's. -/
theorem labA_eq {S : ℕ} {U : List Sem.Event} (i : Fin (ofTraceA S U).n) :
    (ofTraceA S U).toCand.lab i = (tagA S U i).2.2 := rfl

/-- **An event of the AMD map that is not a fence is a PTX map event**, for every block size,
trace and event of `ofTraceA S U` whose label is not a fence: some tagged event `x` of `tags S U`
has its label, at its position and at index `2i + 1` for a barrier arrive and `2i` otherwise. -/
theorem decodeA {S : ℕ} {U : List Sem.Event} (i : Fin (ofTraceA S U).n)
    (hk : ((ofTraceA S U).toCand.lab i).kind ≠ .fence) :
    ∃ x ∈ tags S U,
      tagA S U i = (x.1, 2 * x.2.1 + (if x.2.2.kind = .barArrive then 1 else 0), x.2.2) := by
  obtain ⟨x, hx, hy⟩ := List.mem_flatMap.1 (List.getElem_mem i.2 : tagA S U i ∈ tagsA S U)
  exact ⟨x, hx, fenced_orig hy hk⟩

/-- **A memory event of the AMD map comes from an access**, for every block size, trace and event
of `ofTraceA S U` that is a memory operation: some position of `U` holds an access whose label is
the event's, at index 0. -/
theorem acc_of_isMemA {S : ℕ} {U : List Sem.Event} {i : Fin (ofTraceA S U).n}
    (h : ((ofTraceA S U).toCand.lab i).IsMem) :
    ∃ p e, U[p]? = some (.access e) ∧ tagA S U i = (p, 0, accLabel (bound U) e) := by
  have hk : ((ofTraceA S U).toCand.lab i).kind ≠ .fence := fun hf => by
    rcases h with h | h <;> rcases h with h | h <;> rw [hf] at h <;> exact nomatch h
  obtain ⟨x, hx, hi⟩ := decodeA i hk
  obtain ⟨p, -, hx⟩ := mem_tags.1 hx
  rw [labA_eq, hi] at h
  rcases mem_evOf hx with ⟨a, ho, rfl⟩ | ⟨k, j, -, -, rfl | rfl⟩
  · refine ⟨p, a, ho, ?_⟩
    rw [hi]
    rcases accKind_cases a with h' | h' | h' <;> simp [accLabel, h']
  all_goals simp [PTX.Label.IsMem, PTX.Label.IsRead, PTX.Label.IsWrite, barLabel] at h

/-- **Every AMD event map is a valid interleaving**, for every block size and trace: it has no
dependencies, and each barrier wait follows every arrive it synchronizes with (`Cand.BarSW`):
both come from one barrier completion (the phase is the completion's position), whose arrives,
at indices `2i + 1` for `i` below the block size, precede its waits, at indices `2(S + j)`. -/
theorem validA (S : ℕ) (U : List Sem.Event) : (ofTraceA S U).Valid := by
  refine ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, ?_⟩
  rintro x y ⟨hka, hkw, -, hph, -⟩
  obtain ⟨x', hx', ex⟩ := decodeA x (by rw [hka]; exact nofun)
  obtain ⟨y', hy', ey⟩ := decodeA y (by rw [hkw]; exact nofun)
  rw [labA_eq, ex] at hka hph
  rw [labA_eq, ey] at hkw hph
  obtain ⟨p, -, hx⟩ := mem_tags.1 hx'
  obtain ⟨q, -, hy⟩ := mem_tags.1 hy'
  rcases mem_evOf hx with ⟨a, -, rfl⟩ | ⟨k, i, -, hi, rfl | rfl⟩
  · rcases accKind_cases a with h | h | h <;> simp [accLabel, h] at hka
  · rcases mem_evOf hy with ⟨a, -, rfl⟩ | ⟨k', j, -, -, rfl | rfl⟩
    · rcases accKind_cases a with h | h | h <;> simp [accLabel, h] at hkw
    · simp [barLabel] at hkw
    · simp only [barLabel] at hph
      refine lt_of_lexA ?_
      rw [ex, ey]
      refine Or.inr ⟨hph, ?_⟩
      simp [barLabel]; omega
  · simp [barLabel] at hka

/-- **The AMD event map's candidate is SC-consistent, so it meets the HSA clauses**, for every block
size and trace: it is valid (`validA`) with no dependency (`PTX.Interleaving.scConsistent_iff`),
and an SC-consistent candidate is `AMDConsistent` (`Cand.SCConsistent.amdConsistent`). -/
theorem amdA (S : ℕ) (U : List Sem.Event) : (ofTraceA S U).toCand.AMDConsistent :=
  ((PTX.Interleaving.scConsistent_iff (validA S U)).2
    ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩).amdConsistent

/-! ## No HSA race -/

/-- **Commuting `atomicrmw`s are exempt from HSA races**, for every block size, trace, bound and
two events of `ofTraceA S U` whose labels are those of the accesses `e` and `a`, when `e` is by an
`atomicrmw` and `a` by one of the same operation, pointer and length: both are atomic (strong), on
the same bytes, at `.gpu` (agent) scope of one GPU (`Cand.HsaExempt`). -/
theorem exempt_of_atomic {S : ℕ} {U : List Sem.Event} {i j : Fin (ofTraceA S U).n} {B : ℕ}
    {e a : Sem.Access} (hi : (ofTraceA S U).toCand.lab i = accLabel B e)
    (hj : (ofTraceA S U).toCand.lab j = accLabel B a) (hs : e.atomic.isSome = true)
    (hat : e.atomic = a.atomic) (hp : e.ptr = a.ptr) (hl : e.len = a.len) :
    (ofTraceA S U).toCand.HsaExempt i j := by
  have hs' : a.atomic.isSome = true := hat ▸ hs
  unfold PTX.Cand.HsaExempt PTX.Cand.HsaInclusive
  rw [hi, hj]
  refine ⟨?_, ?_, ⟨?_, hl⟩, rfl, rfl⟩
  · simp [PTX.Label.Strong, accLabel, hs]
  · simp [PTX.Label.Strong, accLabel, hs']
  · show addr B e.ptr = addr B a.ptr
    rw [hp]

/-- **Two conflicting access events of the AMD map in trace order are ordered by
HSA-happens-before or exempt**, for every block size `S`, trace `U` whose accesses are by threads
of `N` blocks of `S` threads in their blocks (`hU`) and in which every two conflicting accesses at
positions `p < q` of two threads are ordered by a barrier of their block between them (`hr`), and
two events of `ofTraceA S U` from accesses at positions `p < q` that conflict at a byte: the first
happens before the second (`Cand.HsaHB`), or each is exempt with the other (`Cand.HsaExempt`).
Same thread: program order. Two threads with a barrier of their block between them: program order
to the first thread's release fence, the synchronization through the barrier (`Cand.HsaBarSync`:
its arrive barrier-executes-before the second thread's wait, which program order puts before that
thread's acquire fence), program order to the second access. Commuting `atomicrmw`s on the same
bytes: exempt. -/
theorem hb_or_exempt {S N : ℕ} {U : List Sem.Event}
    (hU : ∀ a, Sem.Event.access a ∈ U → a.who.thread < N * S ∧ a.who.cta = a.who.thread / S)
    (hr : ∀ (p q : ℕ) (e a : Sem.Access), p < q → U[p]? = some (Sem.Event.access e) →
      U[q]? = some (Sem.Event.access a) → e.who.thread ≠ a.who.thread → a.conflict e = true →
      e.who.cta = a.who.cta ∧ ∃ k, p < k ∧ k < q ∧ U[k]? = some (Sem.Event.barrier a.who.cta))
    {i j : Fin (ofTraceA S U).n} {p q : ℕ} {e a : Sem.Access} (hpq : p < q)
    (hp : U[p]? = some (.access e)) (hq : U[q]? = some (.access a))
    (hi : tagA S U i = (p, 0, accLabel (bound U) e))
    (hj : tagA S U j = (q, 0, accLabel (bound U) a))
    {ℓ : ℕ} (hc : (ofTraceA S U).toCand.Conflict i j ℓ) :
    (ofTraceA S U).toCand.HsaHB i j ∨
      ((ofTraceA S U).toCand.HsaExempt i j ∧ (ofTraceA S U).toCand.HsaExempt j i) := by
  have he : Sem.Event.access e ∈ U :=
    let ⟨h1, h2⟩ := List.getElem?_eq_some_iff.1 hp; h2 ▸ List.getElem_mem h1
  have ha : Sem.Event.access a ∈ U :=
    let ⟨h1, h2⟩ := List.getElem?_eq_some_iff.1 hq; h2 ▸ List.getElem_mem h1
  have hli : (ofTraceA S U).toCand.lab i = accLabel (bound U) e := by rw [labA_eq, hi]
  have hlj : (ofTraceA S U).toCand.lab j = accLabel (bound U) a := by rw [labA_eq, hj]
  obtain ⟨-, hbi, hbj, hw⟩ := hc
  rw [hli] at hbi
  rw [hlj] at hbj
  rw [hli, hlj, accLabel_isWrite, accLabel_isWrite] at hw
  have hS : 0 < S := Nat.pos_of_ne_zero fun h0 => by
    have := (hU e he).1
    rw [h0, Nat.mul_zero] at this
    exact Nat.not_lt_zero _ this
  by_cases hth : e.who.thread = a.who.thread
  · -- one thread: program order
    have hcta : e.who.cta = a.who.cta := by rw [(hU e he).2, (hU a ha).2, hth]
    refine .inl (.single (Or.inl ⟨lt_of_lexA (by rw [hi, hj]; exact Or.inl hpq), ?_⟩))
    show ((ofTraceA S U).toCand.lab i).SameThread ((ofTraceA S U).toCand.lab j)
    rw [hli, hlj]
    show (0, 0, e.who.cta, e.who.thread) = (0, 0, a.who.cta, a.who.thread)
    rw [hcta, hth]
  · cases hcf : a.conflict e
    · -- commuting atomicrmws on the same bytes: exempt
      obtain ⟨h1, h2, h3, h4⟩ := eq_of_not_conflict (overlaps_of_byte ha he hbj hbi)
        (by rcases hw with h | h <;> simp [h]) hcf
      exact .inr ⟨exempt_of_atomic hli hlj (h2 ▸ h1) h2.symm h3.symm h4.symm,
        exempt_of_atomic hlj hli h1 h2 h3 h4⟩
    · -- a barrier of their block between them
      obtain ⟨hcta, k, hpk, hkq, hk⟩ := hr p q e a hpq hp hq hth hcf
      have hk' : k < U.length := (List.getElem?_eq_some_iff.1 hk).1
      have ht1 : a.who.cta * S + e.who.thread % S = e.who.thread := by
        rw [← hcta, (hU e he).2]; exact Nat.div_add_mod' _ _
      have ht2 : a.who.cta * S + a.who.thread % S = a.who.thread := by
        rw [(hU a ha).2]; exact Nat.div_add_mod' _ _
      have hr1 := Nat.mod_lt e.who.thread hS
      have hr2 := Nat.mod_lt a.who.thread hS
      -- the arrive of the first thread and the wait of the second, in the PTX map
      have hA : (k, e.who.thread % S, barLabel .barArrive e.who.thread a.who.cta k) ∈ tags S U := by
        have := mem_tags.2 ⟨k, hk', by
          rw [hk]
          simp only [evOf]
          exact List.mem_append_left _
            (List.mem_map.2 ⟨_, List.mem_range.2 hr1, rfl⟩)⟩
        rwa [ht1] at this
      have hW : (k, S + a.who.thread % S, barLabel .barWait a.who.thread a.who.cta k) ∈
          tags S U := by
        have := mem_tags.2 ⟨k, hk', by
          rw [hk]
          simp only [evOf]
          exact List.mem_append_right _
            (List.mem_map.2 ⟨_, List.mem_range.2 hr2, rfl⟩)⟩
        rwa [ht2] at this
      have mA := mem_fenced_arrive (p := k) (i := e.who.thread % S) (rfl :
        (barLabel .barArrive e.who.thread a.who.cta k).kind = .barArrive)
      have mW := mem_fenced_wait (p := k) (i := S + a.who.thread % S) (rfl :
        (barLabel .barWait a.who.thread a.who.cta k).kind = .barWait)
      obtain ⟨uf, huf⟩ := exists_tagA (List.mem_flatMap.2 ⟨_, hA, mA.1⟩)
      obtain ⟨ua, hua⟩ := exists_tagA (List.mem_flatMap.2 ⟨_, hA, mA.2⟩)
      obtain ⟨uw, huw⟩ := exists_tagA (List.mem_flatMap.2 ⟨_, hW, mW.1⟩)
      obtain ⟨ug, hug⟩ := exists_tagA (List.mem_flatMap.2 ⟨_, hW, mW.2⟩)
      have lf := labA_eq uf
      have la := labA_eq ua
      have lw := labA_eq uw
      have lg := labA_eq ug
      rw [huf] at lf
      rw [hua] at la
      rw [huw] at lw
      rw [hug] at lg
      have h1 : (ofTraceA S U).toCand.po i uf := by
        refine ⟨lt_of_lexA (by rw [hi, huf]; exact Or.inl hpk), ?_⟩
        show ((ofTraceA S U).toCand.lab i).SameThread ((ofTraceA S U).toCand.lab uf)
        rw [hli, lf]
        show (0, 0, e.who.cta, e.who.thread) = (0, 0, a.who.cta, e.who.thread)
        rw [hcta]
      have haw : ua < uw := lt_of_lexA (by
        rw [hua, huw]; exact Or.inr ⟨rfl, by dsimp only; omega⟩)
      have h2 : (ofTraceA S U).toCand.HsaBarSync uf ug := by
        refine ⟨by rw [lf]; rfl, by rw [lf]; exact Or.inl rfl, by rw [lg]; rfl,
          by rw [lg]; exact Or.inl rfl, ?_, ua, uw, ?_, by rw [la]; rfl, ?_, by rw [lw]; rfl, ?_⟩
        · unfold PTX.Cand.HsaInclusive
          rw [lf, lg]
          exact ⟨⟨⟨rfl, rfl⟩, rfl⟩, ⟨⟨rfl, rfl⟩, rfl⟩⟩
        · refine ⟨lt_of_lexA (by rw [huf, hua]; exact Or.inr ⟨rfl, by dsimp only; omega⟩), ?_⟩
          show ((ofTraceA S U).toCand.lab uf).SameThread ((ofTraceA S U).toCand.lab ua)
          rw [lf, la]
          rfl
        · refine .single ⟨Or.inl (by rw [la]; rfl), Or.inr (by rw [lw]; rfl), Or.inr ⟨?_, ?_⟩⟩
          · unfold PTX.Cand.BarSW
            rw [la, lw]
            exact ⟨rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩, rfl⟩
          · exact fun h => absurd h.1 (lt_asymm haw)
        · refine ⟨lt_of_lexA (by rw [huw, hug]; exact Or.inr ⟨rfl, by dsimp only; omega⟩), ?_⟩
          show ((ofTraceA S U).toCand.lab uw).SameThread ((ofTraceA S U).toCand.lab ug)
          rw [lw, lg]
          rfl
      have h3 : (ofTraceA S U).toCand.po ug j := by
        refine ⟨lt_of_lexA (by rw [hug, hj]; exact Or.inl hkq), ?_⟩
        show ((ofTraceA S U).toCand.lab ug).SameThread ((ofTraceA S U).toCand.lab j)
        rw [lg, hlj]
        rfl
      exact .inl (.tail (.tail (.single (Or.inl h1)) (Or.inr (Or.inr h2))) (Or.inl h3))

/-- **No HSA race in the AMD event map of a barrier-ordered trace**, for every block size `S`,
trace `U` whose accesses are by threads of `N` blocks of `S` threads in their blocks (`hU`) and in
which every two conflicting accesses at positions `p < q` of two threads are ordered by a barrier
of their block between them (`hr`, MojoProof's race freedom by positions, `barrier_between`): the
candidate of `ofTraceA S U` has no HSA race (`Cand.HsaRace`), reached or not. -/
theorem not_hsaRace {S N : ℕ} {U : List Sem.Event}
    (hU : ∀ a, Sem.Event.access a ∈ U → a.who.thread < N * S ∧ a.who.cta = a.who.thread / S)
    (hr : ∀ (p q : ℕ) (e a : Sem.Access), p < q → U[p]? = some (Sem.Event.access e) →
      U[q]? = some (Sem.Event.access a) → e.who.thread ≠ a.who.thread → a.conflict e = true →
      e.who.cta = a.who.cta ∧ ∃ k, p < k ∧ k < q ∧ U[k]? = some (Sem.Event.barrier a.who.cta)) :
    ¬ (ofTraceA S U).toCand.HsaRace := by
  rintro ⟨i, j, ℓ, ⟨hc, -, -⟩, h1, h2, h3⟩
  obtain ⟨p, e, hp, hi⟩ := acc_of_isMemA hc.2.1.1
  obtain ⟨q, a, hq, hj⟩ := acc_of_isMemA hc.2.2.1.1
  rcases Nat.lt_trichotomy p q with hpq | rfl | hpq
  · rcases hb_or_exempt hU hr hpq hp hq hi hj hc with h | h
    · exact h1 h
    · exact h3 h.1
  · rw [hp] at hq
    cases hq
    exact hc.1 (ofTags_inj (tagsA_pairwise S U) (hi.trans hj.symm))
  · rcases hb_or_exempt hU hr hpq hq hp hj hi ⟨hc.1.symm, hc.2.2.1, hc.2.1, hc.2.2.2.symm⟩
      with h | h
    · exact h2 h
    · exact h3 h.2

/-- **A race-free MojoProof trace has an AMD event map with no HSA race**, for every launch `L` and
trace `tr` (newest first) whose accesses are by threads of `L` in their blocks of threads (`hU`)
and that is shaped (`Trace.Shaped`, oldest first): if MojoProof's `racy` at `sig` finds no race in
it, the candidate of its AMD event map meets the HSA clauses and has no HSA race (`amdA`,
`not_hsaRace` at `barrier_between`). -/
theorem trace_hsa {L : Sem.Launch} {tr : List Sem.Event}
    (hU : ∀ a, Sem.Event.access a ∈ tr → a.who.thread < Sem.volume L.grid * Sem.volume L.block ∧
      a.who.cta = a.who.thread / Sem.volume L.block)
    (hs : Sem.Trace.Shaped tr.reverse)
    (hr : MojoProof.Core.racy Sem.sig (tr.map (Sem.Event.toCore L)).reverse = false) :
    (ofTraceA (Sem.volume L.block) tr.reverse).toCand.AMDConsistent ∧
      ¬ (ofTraceA (Sem.volume L.block) tr.reverse).toCand.HsaRace :=
  ⟨amdA _ _, not_hsaRace (N := Sem.volume L.grid) (fun a ha => hU a (List.mem_reverse.1 ha))
    (barrier_between hU hs hr)⟩

/-- **Every grid of a race-free MojoProof run has an AMD event map that meets the HSA clauses with
no HSA race**, for every program, kernel, launch, arguments, memory, address choice and oracle: if
the launch starts at `(g₀, c)` and its run is race free (`Grid.RaceFree`), every grid `g` it
reaches has an AMD event map (`ofGridA L g`) whose candidate is `AMDConsistent` and has no
`Cand.HsaRace` (`trace_hsa` at the trace facts of `Grid.start_reach_fits`). -/
theorem grid_hsa {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} {g₀ g : Sem.Grid}
    {c : ℕ → Sem.Ctx} (h : Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c))
    (hrf : Sem.Grid.RaceFree L c g₀) (hg : Relation.ReflTransGen (Sem.Grid.Step L c) g₀ g) :
    (ofGridA L g).toCand.AMDConsistent ∧ ¬ (ofGridA L g).toCand.HsaRace :=
  have hf := Sem.Grid.start_reach_fits h hg
  trace_hsa hf.trace hf.2 (hrf g hg)

/-- **A sound kernel's runs meet the HSA clauses with no HSA race, with the kernel's
observations**, for every program, kernel, launch, arguments, memory, admission `adm`, observation
`obs` and relation `R` such that the kernel is sound (`Kernel.Sound`; `Kernel.Safe` is the case
`R = True`), and every address choice and oracle `adm` admits: the launch starts at some
`(g₀, c)`, and every grid `g` it reaches has an AMD event map (`ofGridA L g`) whose candidate is
`AMDConsistent` with no HSA race, and if every thread has returned at `g` (`Core.Done`), `obs` at
`g`'s memory is a value meeting `R`. The observation and the candidate are of the same grid, as at
`kernel_allowed`. Restricting premises: those of `Kernel.Sound` alone; the AMD map reads each
barrier with its fences (docs/TRUST.md T42). -/
theorem kernel_hsa {β : Type} {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    {obs : Sem.Mem → Option β} {R : β → Prop} (h : Sem.Kernel.Sound prog fn L args m adm obs R)
    {ch : ℕ → ℕ} {ω : ℕ → ℕ → ℕ} (ha : adm ch ω) :
    ∃ g₀ c, Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) ∧
      ∀ g, Relation.ReflTransGen (Sem.Grid.Step L c) g₀ g →
        ((ofGridA L g).toCand.AMDConsistent ∧ ¬ (ofGridA L g).toCand.HsaRace) ∧
        (MojoProof.Core.Done Sem.sig (g, L, c) → ∃ y, obs g.mem = some y ∧ R y) :=
  let ⟨g₀, c, hs, hS⟩ := h ch ω ha
  ⟨g₀, c, hs, fun g hg => ⟨grid_hsa hs hS.raceFree hg, hS.post g hg⟩⟩

/-! ## Alignment and the contract -/

/-- Every `atomicrmw` access of the trace `U` is naturally aligned in its block: its length is
positive and divides its offset. -/
def AtomicsAligned (U : List Sem.Event) : Prop :=
  ∀ a, Sem.Event.access a ∈ U → a.atomic.isSome = true → 0 < a.len ∧ (a.len : ℤ) ∣ a.ptr.off

/-- **No unaligned atomic in the AMD event map of an aligned trace**, for every block size and trace
whose `atomicrmw` accesses are aligned in their blocks (`AtomicsAligned`): the candidate of
`ofTraceA S U` has no unaligned atomic access (`Cand.HsaUnaligned`), reached or not. Its strong
memory events are the `atomicrmw` writes, each block's stretch starts at a multiple of `2 * bound U`
and offset `o` is the stretch's byte `o + bound U`, and every positive access length of the trace
divides `bound U` (`dvd_bound`). -/
theorem not_unaligned {S : ℕ} {U : List Sem.Event} (h : AtomicsAligned U) :
    ¬ (ofTraceA S U).toCand.HsaUnaligned := by
  rintro ⟨i, -, hm, hs, hal⟩
  obtain ⟨p, e, hp, hi⟩ := acc_of_isMemA hm
  have he : Sem.Event.access e ∈ U :=
    let ⟨h1, h2⟩ := List.getElem?_eq_some_iff.1 hp; h2 ▸ List.getElem_mem h1
  rw [labA_eq, hi] at hs hal
  have hat : e.atomic.isSome = true := by
    cases h' : e.atomic.isSome
    · simp [PTX.Label.Strong, accLabel, h'] at hs
    · rfl
  obtain ⟨hl, hc⟩ := h e he hat
  have hd := dvd_bound he hl
  have hB := lt_bound he
  have hnn : 0 ≤ e.ptr.off + (bound U : ℤ) := by omega
  have h2 : e.len ∣ (e.ptr.off + (bound U : ℤ)).toNat := by
    rw [← Int.natCast_dvd_natCast, Int.toNat_of_nonneg hnn]
    exact dvd_add hc (Int.natCast_dvd_natCast.2 hd)
  apply hal
  show addr (bound U) e.ptr % e.len = 0
  exact Nat.mod_eq_zero_of_dvd (Nat.dvd_add (Dvd.dvd.mul_left (Dvd.dvd.mul_left hd 2) _) h2)

/-- The PTX program of kernel `fn` of `prog` launched with `L` on `args` and `m` under `adm`, read
by the AMD event map: its candidates at every GPUCore launch are those of the valid AMD event maps
(`ofGridA`) of its runs (`runsOf`, `PTX.Prog.ofTraces`). The GPUCore launch is not read. -/
def kernelProgA (prog : LLVM.Program) (fn : LLVM.Func) (L : Sem.Launch) (args : List Sem.Val)
    (m : Sem.Mem) (adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop) : PTX.Prog :=
  PTX.Prog.ofTraces fun _ => runsOf ofGridA prog fn L args m adm

/-- **`AMD` applies to the PTX program of race-free aligned AMD event maps, and its executions are
consistent**, for every launch `L` and set `T` of interleavings each of which is the AMD event map
(`ofGridA L g`) of a grid `g` whose trace has its accesses by threads of `L` in their blocks, is
shaped, is race free under the core's `racy` and has its `atomicrmw` accesses aligned in their
blocks (`AtomicsAligned`), every observations `O` of the program `PTX.Prog.ofTraces` of `T` and
GPUCore launch `K`: `AMD` applies at `K` (`AMDWellDefined`: no candidate has an HSA race or an
unaligned atomic, `trace_hsa`, `not_unaligned`), and every execution of the program in `ptxSpace`
satisfies `AMD`'s clauses (`amdA`). `kernel_amdContract` is its case at a sound kernel's grid runs;
MojoProof/Bridge/AsyncKernel.lean has its cases at the runs over the grid with its objects and
with its copies. -/
theorem traces_amdContract {L : Sem.Launch} {T : Set PTX.Interleaving}
    (hT : ∀ tr ∈ T, ∃ g : Sem.Grid, tr = ofGridA L g ∧
      (∀ a, Sem.Event.access a ∈ g.mem.trace →
        a.who.thread < Sem.volume L.grid * Sem.volume L.block ∧
          a.who.cta = a.who.thread / Sem.volume L.block) ∧
      Sem.Trace.Shaped g.mem.trace.reverse ∧
      MojoProof.Core.racy Sem.sig (g.mem.trace.map (Sem.Event.toCore L)).reverse = false ∧
      AtomicsAligned g.mem.trace.reverse)
    {O : PTX.SpaceObs (PTX.Prog.ofTraces fun _ => T)} {K : Launch} :
    (AMD (PTX.Prog.ofTraces fun _ => T) O).Applies K ∧
      ∀ X : (PTX.ptxSpace (PTX.Prog.ofTraces fun _ => T) O).Exec K,
        (AMD (PTX.Prog.ofTraces fun _ => T) O).Consistent X := by
  refine ⟨?_, fun X => ?_⟩
  · rintro X ⟨tr, htr, -, rfl⟩ -
    obtain ⟨g, rfl, hU, hs, hr, hal⟩ := hT tr htr
    exact ⟨(trace_hsa hU hs hr).2, not_unaligned hal⟩
  · obtain ⟨tr, htr, -, hX⟩ := X.2
    obtain ⟨g, rfl, -⟩ := hT tr htr
    show X.1.AMDConsistent
    rw [hX]
    exact amdA _ _

/-- **`AMD` applies to a sound kernel whose atomics are aligned, and its executions are
consistent**, for every program, kernel, launch, arguments, memory, admission, observation and
relation such that the kernel is sound (`Kernel.Sound`) and every reachable grid of every admitted
run has its `atomicrmw` accesses aligned in their blocks (`hal`, `AtomicsAligned`), every
observations `O` of its AMD-read PTX program (`kernelProgA`) and GPUCore launch `K`: `AMD` applies
at `K` (`AMDWellDefined`: no candidate of the program has an HSA race or an unaligned atomic,
`grid_hsa`, `not_unaligned`), and every execution of the program in `ptxSpace` satisfies `AMD`'s
clauses (`amdA`; this half needs no premise). With `Contract.Applies`, GPUCore's results at `AMD`
(`AMD.not_race_of_applies`) hold for the kernel (`traces_amdContract` at the race freedom of
`Kernel.Sound` and the trace facts of `Grid.start_reach_fits`). -/
theorem kernel_amdContract {β : Type} {prog : LLVM.Program} {fn : LLVM.Func} {L : Sem.Launch}
    {args : List Sem.Val} {m : Sem.Mem} {adm : (ℕ → ℕ) → (ℕ → ℕ → ℕ) → Prop}
    {obs : Sem.Mem → Option β} {R : β → Prop} (h : Sem.Kernel.Sound prog fn L args m adm obs R)
    (hal : ∀ ch ω g₀ c g, adm ch ω → Sem.Grid.start prog fn L args m ch ω = .ok (g₀, c) →
      Relation.ReflTransGen (Sem.Grid.Step L c) g₀ g → AtomicsAligned g.mem.trace.reverse)
    {O : PTX.SpaceObs (kernelProgA prog fn L args m adm)} {K : Launch} :
    (AMD (kernelProgA prog fn L args m adm) O).Applies K ∧
      ∀ X : (PTX.ptxSpace (kernelProgA prog fn L args m adm) O).Exec K,
        (AMD (kernelProgA prog fn L args m adm) O).Consistent X :=
  traces_amdContract fun _ htr => by
    obtain ⟨ch, ω, g₀, c, g, ha, hs, hg, e⟩ := htr
    obtain ⟨g₀', c', hs', hS⟩ := h ch ω ha
    obtain ⟨rfl, rfl⟩ := Prod.mk.inj (Except.ok.inj (hs.symm.trans hs'))
    have hf := Sem.Grid.start_reach_fits hs hg
    exact ⟨g, e, hf.trace, hf.2, hS.raceFree g hg, hal ch ω g₀ c g ha hs hg⟩

end MojoProof.Bridge
