module

public import GPUCore.Frag

/-!
# Faulting programs of the PTX fragment

The fragment's thread semantics (`Frag.sem`) faults (`Fault.noRule`) at an access out of the
program's bytes or misaligned (`Litmus.InBoundsInstr`: at least one byte, all below
`Litmus.bytes`, at an address that is a multiple of its number of bytes, PTX ISA §6.4.1), and at a
step after a thread's exit. It has no other fault. A run (`Frag.Run`) has no fault event, so a
program with an access out of bounds or misaligned has no run (`Frag.no_run_of_not_inBounds`) and
no candidate (`Frag.Cands`, which asks `Litmus.InBounds`). Below, an access out of bounds is one
that is not `Litmus.InBoundsInstr`, a misaligned one included. Here such programs get executions
and candidates:
* `Litmus.cut`: the program cut at its faults, each thread's instructions up to its first access
  out of bounds; it is in bounds (`Litmus.cut_inBounds`), and it is the program when that is in
  bounds (`Litmus.cut_eq`);
* `FRun`: the faulting runs of a program, finite executions of `sem` (`Exec`) in which every
  event is a step or a fault of a thread of the program, and every thread has an exit event or a
  fault event, not both (`FComplete`); a run of an in-bounds program is one with no fault;
* `fLabel` and `FRun.fcand`: the PTX candidate of a faulting run, a fault read as its thread's exit
  (the thread's last event; PTX95 has no fault label);
* `Run.toFRun`: the faulting run of `P` of a run of `P.cut`, the exit of each thread cut short
  read as the fault of the instruction after it (`toFault`);
* `frun_of_cands`: every candidate of the cut program (`Cands P.cut`) is isomorphic to the
  candidate of a faulting run of `P`, whose faulting threads are those with an access out of
  bounds; `fptx95_covers` and `famd_covers`: such a candidate that PTX95 allows at an option, or
  the HSA model allows, is that of a faulting run, which it allows;
* `cands_of_frun`, the converse: the candidate of every faulting run of a program placed at the
  launch is in `Cands P.cut`, read as a run of `P.cut` (`fromFault`: each fault its thread's exit);
  `fcands_iff`: the two together, `cands_iff` for programs that fault.

All of these hold for every program, launch and candidate (`cands_of_frun` and `fcands_iff` for
every program placed at the launch).

**The fault model**: one policy for both vendors, the fragment's. An access that is
not `Litmus.InBoundsInstr`, out of the program's bytes or misaligned, weak or strong, faults, and
the fault ends its thread; a candidate reads it as the thread's exit (`fLabel`). PTX ISA 9.5 §6.4.1
names the fault as one behavior of a misaligned access among others ("the access may proceed by
silently masking off low-order address bits to achieve proper rounding, or the instruction may
fault"), and HSA 1.2 §3.3.2 makes only a misaligned atomic access undefined (the HSA model's
`PTX.Cand.HsaUnaligned` counts strong accesses only). So `fptx95_covers`, `famd_covers` and
`fcands_iff` cover the candidates of `P.cut`, each fault labelled as its thread's exit, in this
model; they say nothing of a misaligned access that masks its address at PTX, or of a misaligned
weak access, which HSA defines, at the HSA model (GPUCoreTest/FragFault.lean's `mw_faults`).
-/

@[expose] public section

namespace GPUCore.Frag

/-! ## The program cut at its faults -/

/-- **A prefix agrees with its list below its length** (for every predicate, list and index): the
elements of `l.takeWhile p` are those of `l` at the same indices. -/
theorem takeWhile_getElem? {α : Type} (p : α → Bool) : ∀ (l : List α) {j : ℕ},
    j < (l.takeWhile p).length → (l.takeWhile p)[j]? = l[j]?
  | [], _, h => by simp at h
  | x :: l, j, h => by
    by_cases hx : p x = true
    · rw [List.takeWhile_cons_of_pos hx] at h ⊢
      cases j with
      | zero => rfl
      | succ j =>
        simp only [List.getElem?_cons_succ]
        exact takeWhile_getElem? p l (by simpa using h)
    · rw [List.takeWhile_cons_of_neg hx] at h
      simp at h

/-- **A prefix's first elements are its list's** (for every predicate, list and number at most
the length of `l.takeWhile p`). -/
theorem takeWhile_take {α : Type} (p : α → Bool) : ∀ (l : List α) (j : ℕ),
    j ≤ (l.takeWhile p).length → (l.takeWhile p).take j = l.take j
  | _, 0, _ => by simp
  | [], _ + 1, _ => by simp
  | x :: l, j + 1, h => by
    by_cases hx : p x = true
    · rw [List.takeWhile_cons_of_pos hx] at h ⊢
      rw [List.take_succ_cons, List.take_succ_cons, takeWhile_take p l j (by simpa using h)]
    · rw [List.takeWhile_cons_of_neg hx] at h
      simp at h

/-- **The element after a strict prefix fails the predicate** (for every predicate and list with
`l.takeWhile p` shorter than `l`). -/
theorem takeWhile_next {α : Type} (p : α → Bool) : ∀ (l : List α),
    (l.takeWhile p).length < l.length → ∃ x, l[(l.takeWhile p).length]? = some x ∧ p x = false
  | [], h => by simp at h
  | x :: l, h => by
    by_cases hx : p x = true
    · rw [List.takeWhile_cons_of_pos hx] at h ⊢
      simp only [List.length_cons, List.getElem?_cons_succ] at h ⊢
      exact takeWhile_next p l (by omega)
    · rw [List.takeWhile_cons_of_neg hx]
      exact ⟨x, rfl, by simpa using hx⟩

/-- **A list whose elements all satisfy the predicate is its own prefix** (for every predicate and
list). -/
theorem takeWhile_self {α : Type} (p : α → Bool) : ∀ (l : List α), (∀ x ∈ l, p x = true) →
    l.takeWhile p = l
  | [], _ => rfl
  | x :: l, h => by
    rw [List.takeWhile_cons_of_pos (h x (by simp)),
      takeWhile_self p l fun y hy => h y (by simp [hy])]

/-- The program `P` cut at its faults: each thread's instructions up to its first access out of
`P`'s bytes or misaligned (`Litmus.InBoundsInstr`), with `P`'s threads' positions, initial memory,
bytes and memory kinds. A thread of `P` that faults at an instruction exits in `P.cut` where it
faults in `P`. -/
def Litmus.cut (P : Litmus) : Litmus where
  threads := P.threads.map (List.takeWhile fun i => decide (P.InBoundsInstr i))
  pos := P.pos
  init := P.init
  bytes := P.bytes
  space := P.space

/-- `P.cut` has `P`'s threads. -/
theorem Litmus.cut_length (P : Litmus) : P.cut.threads.length = P.threads.length := by
  simp [Litmus.cut]

/-- The instructions of a thread of `P.cut` are those of `P` up to its first access out of
bounds. -/
theorem Litmus.cut_instrs (P : Litmus) (a : ℕ) :
    P.cut.instrs a = (P.instrs a).takeWhile fun i => decide (P.InBoundsInstr i) := by
  simp only [Litmus.instrs, Litmus.cut, List.getD_eq_getElem?_getD, List.getElem?_map]
  cases P.threads[a]? <;> rfl

/-- **The cut program is in bounds** (for every program). -/
theorem Litmus.cut_inBounds (P : Litmus) : P.cut.InBounds := by
  intro t ht i hi
  obtain ⟨t₀, -, rfl⟩ := List.mem_map.mp ht
  exact of_decide_eq_true (List.all_eq_true.mp
    (List.all_takeWhile (l := t₀) (p := fun i => decide (P.InBoundsInstr i))) i hi)

/-- **An in-bounds program is its own cut** (for every program in bounds). -/
theorem Litmus.cut_eq {P : Litmus} (h : P.InBounds) : P.cut = P := by
  have ht : ∀ ts : List (List Instr), (∀ t ∈ ts, ∀ i ∈ t, P.InBoundsInstr i) →
      ts.map (List.takeWhile fun i => decide (P.InBoundsInstr i)) = ts := by
    intro ts
    induction ts with
    | nil => intro _; rfl
    | cons t ts ih =>
      intro h
      rw [List.map_cons, takeWhile_self _ t fun i hi => decide_eq_true (h t (by simp) i hi),
        ih fun t' ht' => h t' (by simp [ht'])]
  unfold Litmus.cut
  rw [ht P.threads h]

/-- **The cut program is placed where the program is** (for every program and launch): it has
the program's threads and positions. -/
theorem Litmus.cut_placed (P : Litmus) (L : Launch) : P.cut.Placed L ↔ P.Placed L := by
  unfold Litmus.Placed
  rw [Litmus.cut_length]
  exact Iff.rfl

/-- A thread of `P.cut` has at most `P`'s instructions. -/
theorem cut_length_le (P : Litmus) (a : ℕ) :
    (P.cut.instrs a).length ≤ (P.instrs a).length := by
  rw [Litmus.cut_instrs]
  exact (List.takeWhile_sublist _).length_le

/-- Below its length, a thread of `P.cut` has `P`'s instructions. -/
theorem cut_getElem? (P : Litmus) (a : ℕ) {j : ℕ} (h : j < (P.cut.instrs a).length) :
    (P.cut.instrs a)[j]? = (P.instrs a)[j]? := by
  rw [Litmus.cut_instrs] at h ⊢
  exact takeWhile_getElem? _ _ h

/-- Up to its length, a thread of `P.cut` has `P`'s first instructions. -/
theorem cut_take (P : Litmus) (a : ℕ) {j : ℕ} (h : j ≤ (P.cut.instrs a).length) :
    (P.cut.instrs a).take j = (P.instrs a).take j := by
  rw [Litmus.cut_instrs] at h ⊢
  exact takeWhile_take _ _ _ h

/-- A thread of `P.cut` cut short ends before an access of `P` out of bounds. -/
theorem cut_next (P : Litmus) (a : ℕ) (h : (P.cut.instrs a).length < (P.instrs a).length) :
    ∃ i, (P.instrs a)[(P.cut.instrs a).length]? = some i ∧ ¬ P.InBoundsInstr i := by
  rw [Litmus.cut_instrs] at h ⊢
  obtain ⟨i, hi, hp⟩ := takeWhile_next _ _ h
  exact ⟨i, hi, of_decide_eq_false hp⟩

/-- Up to the length of a thread of `P.cut`, the registers after a reply are `P`'s. -/
theorem absorb_cut (P : Litmus) (a : ℕ) {pc : ℕ} (h : pc ≤ (P.cut.instrs a).length)
    (regs : ℕ → List UInt8) (y : Option (List UInt8)) :
    absorb P.cut a pc regs y = absorb P a pc regs y := by
  cases pc with
  | zero => rfl
  | succ pc => simp only [absorb, cut_getElem? P a (j := pc) (by omega)]

/-- Up to the length of a thread of `P.cut`, the requests of its instructions are `P`'s. -/
theorem request_cut (P : Litmus) (a : ℕ) {pc : ℕ} (h : pc ≤ (P.cut.instrs a).length)
    (regs : ℕ → List UInt8) (i : Instr) :
    request (P.cut.instrs a) pc regs i = request (P.instrs a) pc regs i := by
  cases i <;> simp only [request, arrivePhase, waitedPhase, cut_take P a h]

/-- A step of `sem` at an instruction in bounds. -/
theorem step_some {P : Litmus} {s : sem.TState} {y : Option (List UInt8)} {i : Instr}
    (hi : (P.instrs s.1)[s.2.1]? = some i) (hb : P.InBoundsInstr i) :
    sem.step P s y = .ok ((s.1, s.2.1 + 1, absorb P s.1 s.2.1 s.2.2 y),
      request (P.instrs s.1) s.2.1 (absorb P s.1 s.2.1 s.2.2 y) i) := by
  simp only [sem, hi, ite_eq_left hb]

/-- A step of `sem` at an instruction out of bounds faults. -/
theorem step_bad {P : Litmus} {s : sem.TState} {y : Option (List UInt8)} {i : Instr}
    (hi : (P.instrs s.1)[s.2.1]? = some i) (hb : ¬ P.InBoundsInstr i) :
    sem.step P s y = .error .noRule := by
  simp only [sem, hi, ite_eq_right hb]

/-- A step of `sem` past the last instruction exits. -/
theorem step_exit {P : Litmus} {s : sem.TState} {y : Option (List UInt8)}
    (hn : (P.instrs s.1)[s.2.1]? = none) (he : s.2.1 = (P.instrs s.1).length) :
    sem.step P s y = .ok ((s.1, s.2.1 + 1, absorb P s.1 s.2.1 s.2.2 y), .exit) := by
  simp only [sem, hn, ite_eq_left he]

/-- **A step of the cut program is the program's, or the exit where it faults** (for every
program, state, reply, next state and request): a step of `sem` at `P.cut` that does not fault is
the same step at `P`, or it is the exit of a thread cut short, at which `P` faults with
`Fault.noRule`. -/
theorem step_cut {P : Litmus} {s s' : sem.TState} {y : Option (List UInt8)} {r : Request V}
    (h : sem.step P.cut s y = .ok (s', r)) :
    sem.step P s y = .ok (s', r) ∨
      (r = .exit ∧ s.2.1 = (P.cut.instrs s.1).length ∧
        (P.cut.instrs s.1).length < (P.instrs s.1).length ∧ sem.step P s y = .error .noRule) := by
  obtain ⟨h1, h2, h3, ⟨i, hi, hb, hr⟩ | ⟨-, he, hr⟩⟩ := step_ok h
  · have hlt : s.2.1 < (P.cut.instrs s.1).length := (List.getElem?_eq_some_iff.mp hi).1
    have hs' : s' = (s.1, s.2.1 + 1, absorb P s.1 s.2.1 s.2.2 y) := by
      rw [absorb_cut P s.1 hlt.le] at h3
      exact Prod.ext h1 (Prod.ext h2 h3)
    rw [cut_getElem? P s.1 hlt] at hi
    refine .inl ?_
    rw [step_some hi hb, hs', hr, request_cut P s.1 hlt.le, absorb_cut P s.1 hlt.le]
  · rcases (cut_length_le P s.1).lt_or_eq with hl | hl
    · obtain ⟨i, hi, hb⟩ := cut_next P s.1 hl
      rw [← he] at hi
      exact .inr ⟨hr, he, hl, step_bad hi hb⟩
    · have hs' : s' = (s.1, s.2.1 + 1, absorb P s.1 s.2.1 s.2.2 y) := by
        rw [absorb_cut P s.1 he.le] at h3
        exact Prod.ext h1 (Prod.ext h2 h3)
      have he' : s.2.1 = (P.instrs s.1).length := he.trans hl
      have hn : (P.instrs s.1)[s.2.1]? = none := List.getElem?_eq_none (le_of_eq he'.symm)
      refine .inl ?_
      rw [step_exit hn he', hs', hr]

/-! ## Faulting runs -/

/-- A faulting run of `P` at `L` ends each thread with an exit or a fault: every event is a step
or a fault of a thread of `P` (no kill), every thread of `P` has an exit event or a fault event,
and no thread has both (a thread that exits takes no step after it, whose fault the semantics
would give). A run (`Complete`) is one with no fault. -/
def FComplete {P : Litmus} {L : Launch} (R : Exec sem P L) : Prop :=
  (∀ e, (∃ a r y, R.ev e = .step a r y ∧ a < P.threads.length) ∨
    ∃ a f, R.ev e = .fault a f ∧ a < P.threads.length) ∧
  (∀ a < P.threads.length, (∃ e y, R.ev e = .step a .exit y) ∨ ∃ e f, R.ev e = .fault a f) ∧
  ∀ e e' a y f, R.ev e = .step a .exit y → R.ev e' ≠ .fault a f

/-- The faulting runs of `P` at `L`: finite executions of `sem` whose threads each end with an
exit or a fault (`FComplete`), graphs that may represent hangs, as runs are (`Terminates`). -/
def FRun (P : Litmus) (L : Launch) : Type 1 := {R : Exec sem P L // Finite R.E ∧ FComplete R}

/-- The label of an event of a faulting run of `P`: a fault reads as its thread's exit, the
thread's last event (PTX95's labels have no fault); any other event as `evLabel` reads it. -/
def fLabel (P : Litmus) : Event V → PTX.Label
  | .fault a _ => evLabel P (.step a .exit none)
  | ev => evLabel P ev

/-- The PTX candidate of the faulting run `R` of `P` with the Fence-SC order `sc`, as `Run.cand`
with the labels `fLabel`. -/
def FRun.fcand {P : Litmus} {L : Launch} (R : FRun P L) (sc : R.1.E → R.1.E → Prop) :
    PTX.Cand where
  E := R.1.E
  lab e := fLabel P (R.1.ev e)
  po := R.1.po
  rf := R.1.rf
  co w w' := R.1.co w w' ∧ (fLabel P (R.1.ev w)).IsWrite ∧ (fLabel P (R.1.ev w')).IsWrite
  sc := sc
  dep := dataDep P R.1.ev R.1.po
  sdep := dataDep P R.1.ev R.1.po

/-- An event of a run of `P.cut` as an event of `P`: the exit of a thread cut short is the fault
of the instruction after its last (`Fault.noRule`); any other event is itself. -/
def toFault (P : Litmus) : Event V → Event V
  | .step a .exit y =>
    if (P.cut.instrs a).length < (P.instrs a).length then .fault a .noRule else .step a .exit y
  | ev => ev

/-- `toFault` at an exit. -/
theorem toFault_exit (P : Litmus) (a : ℕ) (y : Option (List UInt8)) :
    toFault P (.step a .exit y) =
      if (P.cut.instrs a).length < (P.instrs a).length then .fault a .noRule
      else .step a .exit y := rfl

/-- `toFault` keeps a step that is not an exit. -/
theorem toFault_eq {P : Litmus} {a : ℕ} {r : Request V} {y : Option (List UInt8)}
    (hr : r ≠ .exit) : toFault P (.step a r y) = .step a r y := by
  cases r <;> first | rfl | exact absurd rfl hr

/-- `toFault` keeps the agent. -/
theorem toFault_agent (P : Litmus) (x : Event V) : (toFault P x).agent? = x.agent? := by
  rcases x with ⟨a, r, y⟩ | ⟨a, f⟩ | _
  · by_cases hr : r = .exit
    · subst hr
      rw [toFault_exit]
      split <;> rfl
    · rw [toFault_eq hr]
  · rfl
  · rfl

/-- `toFault` makes no kill. -/
theorem toFault_kill {P : Litmus} {x : Event V} (h : toFault P x = .kill) : x = .kill := by
  rcases x with ⟨a, r, y⟩ | ⟨a, f⟩ | _
  · by_cases hr : r = .exit
    · subst hr
      rw [toFault_exit] at h
      split at h <;> exact nomatch h
    · rw [toFault_eq hr] at h
      exact nomatch h
  · exact nomatch h
  · rfl

/-- A step of `toFault` is the step itself, an exit only of a thread not cut short. -/
theorem toFault_step {P : Litmus} {x : Event V} {a : ℕ} {r : Request V}
    {y : Option (List UInt8)} (h : toFault P x = .step a r y) :
    x = .step a r y ∧ (r = .exit → ¬ (P.cut.instrs a).length < (P.instrs a).length) := by
  rcases x with ⟨a', r', y'⟩ | ⟨a', f⟩ | _
  · by_cases hr : r' = .exit
    · subst hr
      by_cases hc : (P.cut.instrs a').length < (P.instrs a').length
      · rw [toFault_exit, ite_eq_left hc] at h
        exact nomatch h
      · rw [toFault_exit, ite_eq_right hc] at h
        cases h
        exact ⟨rfl, fun _ => hc⟩
    · rw [toFault_eq hr] at h
      cases h
      exact ⟨rfl, fun h => absurd h hr⟩
  · exact nomatch h
  · exact nomatch h

/-- A fault of `toFault` at a step is the exit of a thread cut short. -/
theorem toFault_fault {P : Litmus} {a' : ℕ} {r' : Request V} {y' : Option (List UInt8)} {a : ℕ}
    {f : Fault} (h : toFault P (.step a' r' y') = .fault a f) :
    a' = a ∧ r' = .exit ∧ (P.cut.instrs a).length < (P.instrs a).length ∧ f = .noRule := by
  by_cases hr : r' = .exit
  · subst hr
    by_cases hc : (P.cut.instrs a').length < (P.instrs a').length
    · rw [toFault_exit, ite_eq_left hc] at h
      cases h
      exact ⟨rfl, rfl, hc, rfl⟩
    · rw [toFault_exit, ite_eq_right hc] at h
      exact nomatch h
  · rw [toFault_eq hr] at h
    exact nomatch h

/-- `toFault` keeps the writes. -/
theorem toFault_writes (P : Litmus) (x : Event V) (ℓ : ℕ) (v : UInt8) :
    (toFault P x).Writes ℓ v ↔ x.Writes ℓ v := by
  rcases x with ⟨a, r, y⟩ | ⟨a, f⟩ | _
  · by_cases hr : r = .exit
    · subst hr
      rw [toFault_exit]
      split <;> exact Iff.rfl
    · rw [toFault_eq hr]
  · exact Iff.rfl
  · exact Iff.rfl

/-- `toFault` keeps the reads. -/
theorem toFault_reads (P : Litmus) (x : Event V) (ℓ : ℕ) :
    (toFault P x).Reads ℓ ↔ x.Reads ℓ := by
  rcases x with ⟨a, r, y⟩ | ⟨a, f⟩ | _
  · by_cases hr : r = .exit
    · subst hr
      rw [toFault_exit]
      split <;> exact Iff.rfl
    · rw [toFault_eq hr]
  · exact Iff.rfl
  · exact Iff.rfl

/-- `toFault`'s label of a step of `P.cut` is the step's (for every program and step): a fault
reads as its thread's exit. -/
theorem fLabel_toFault (P : Litmus) (a : ℕ) (r : Request V) (y : Option (List UInt8)) :
    fLabel P (toFault P (.step a r y)) = evLabel P.cut (.step a r y) := by
  by_cases hr : r = .exit
  · subst hr
    rw [toFault_exit]
    split <;> rfl
  · rw [toFault_eq hr]
    rfl

/-- **The states of an execution whose events are steps are their agents'** (for every program,
launch, events and witnesses of `Follows` whose events are all steps): each state of `a` is `a`'s,
and its position does not decrease. -/
theorem thr_of_follows {Q : Litmus} {L : Launch} {E : Type} {ev : E → Event V} {t : E → ℕ}
    {st : ℕ → ℕ → sem.TState} {rep : ℕ → ℕ → Option (List UInt8)}
    (h0 : ∀ a, st a 0 = sem.init Q L a ∧ rep a 0 = none)
    (hfr : ∀ a n, (∀ e, (ev e).agent? = some a → t e ≠ n) →
      st a (n + 1) = st a n ∧ rep a (n + 1) = rep a n)
    (hst : ∀ e a r y, ev e = .step a r y →
      sem.step Q (st a (t e)) (rep a (t e)) = .ok (st a (t e + 1), r) ∧ rep a (t e + 1) = y)
    (hs : ∀ e, ∃ a r y, ev e = .step a r y) :
    (∀ a n, (st a n).1 = a) ∧ ∀ a n m, n ≤ m → (st a n).2.1 ≤ (st a m).2.1 := by
  have hnext : ∀ a n, (st a (n + 1) = st a n) ∨
      ((st a (n + 1)).1 = (st a n).1 ∧ (st a (n + 1)).2.1 = (st a n).2.1 + 1) := by
    intro a n
    by_cases hx : ∃ e, (ev e).agent? = some a ∧ t e = n
    · obtain ⟨e, ha, rfl⟩ := hx
      obtain ⟨a', r, y, he⟩ := hs e
      rw [he] at ha
      obtain rfl : a' = a := Option.some_inj.mp ha
      obtain ⟨h1, h2, -⟩ := step_ok (hst e _ _ _ he).1
      exact .inr ⟨h1, h2⟩
    · exact .inl (hfr a n fun e ha h => hx ⟨e, ha, h⟩).1
  refine ⟨fun a n => ?_, fun a n m hnm => ?_⟩
  · induction n with
    | zero => rw [(h0 a).1]; rfl
    | succ n ih =>
      rcases hnext a n with h | ⟨h, -⟩
      · rw [h, ih]
      · rw [h, ih]
  · induction hnm with
    | refl => exact le_rfl
    | step _ ih =>
      rename_i m _
      rcases hnext a m with h | ⟨-, h⟩
      · rw [h]; exact ih
      · rw [h]; exact le_trans ih (Nat.le_succ _)

/-- **An access of a run is at an instruction of its thread** (for every program, launch, run and
access step): the request is one access, whose position is an instruction's. -/
theorem Run.access_pc {Q : Litmus} {L : Launch} (R : Run Q L) {e : R.1.E} {a : ℕ}
    {as : List Acc} {y : Option (List UInt8)} (h : R.1.ev e = .step a (.access as) y) :
    ∃ x, as = [x] ∧ x.pc < (Q.instrs a).length := by
  obtain ⟨t, st, rep, h0, hfr, -, hst, -⟩ := R.1.follows
  obtain ⟨hthr, -⟩ := thr_of_follows h0 hfr hst fun e =>
    let ⟨a, r, y, h, _⟩ := R.2.2.1 e
    ⟨a, r, y, h⟩
  obtain ⟨-, -, -, ⟨i, hi, -, hr⟩ | ⟨-, -, hr⟩⟩ := step_ok (hst e _ _ _ h).1
  · rw [hthr] at hi
    have hlt := (List.getElem?_eq_some_iff.mp hi).1
    cases i <;> simp only [request] at hr <;> cases hr <;> exact ⟨_, rfl, hlt⟩
  · exact nomatch hr

/-- **The events of a run of `P.cut`, read by `toFault`, follow `P`** (for every program, launch,
events and program order following `P.cut` whose events are all steps): the same times, states
and replies witness `Follows` at `P`; at the exit of a thread cut short `P` faults (`step_cut`),
and the exit is its thread's last event. -/
theorem follows_toFault {P : Litmus} {L : Launch} {E : Type} {ev : E → Event V}
    {po : E → E → Prop} (hF : Follows sem P.cut L ev po)
    (hs : ∀ e, ∃ a r y, ev e = .step a r y) :
    Follows sem P L (fun e => toFault P (ev e)) po := by
  obtain ⟨t, st, rep, h0, hfr, ⟨hd, ho⟩, hst, -, hpo, hk⟩ := hF
  obtain ⟨hthr, hmono⟩ := thr_of_follows h0 hfr hst hs
  have hag : ∀ e a, (toFault P (ev e)).agent? = some a ↔ (ev e).agent? = some a := by
    intro e a
    rw [toFault_agent]
  refine ⟨t, st, rep, h0, fun a n h => hfr a n fun e ha => h e ((hag e a).2 ha),
    ⟨⟨fun e e' a h1 h2 => hd.1 e e' a ((hag e a).1 h1) ((hag e' a).1 h2),
      fun k hk' => hd.2 k (toFault_kill hk')⟩,
      fun e e' a h1 h2 => ho e e' a ((hag e a).1 h1) ((hag e' a).1 h2)⟩, ?_, ?_,
    fun e e' h => ?_, fun e e' hk' => hk e e' (toFault_kill hk')⟩
  · intro e a r y he
    obtain ⟨he', hx⟩ := toFault_step he
    obtain ⟨h1, h2⟩ := hst e a r y he'
    refine ⟨?_, h2⟩
    rcases step_cut h1 with h | ⟨rfl, -, hl, -⟩
    · exact h
    · rw [hthr] at hl
      exact absurd hl (hx rfl)
  · intro e a f he
    change toFault P (ev e) = .fault a f at he
    obtain ⟨a', r', y', hev⟩ := hs e
    rw [hev] at he
    obtain ⟨ha, hr, hl, hf⟩ := toFault_fault he
    subst a' r' f
    have h1 := (hst e a .exit y' hev).1
    obtain ⟨-, hinc, -, ⟨i, -, -, hr⟩ | ⟨-, he1, -⟩⟩ := step_ok h1
    · cases i <;> exact nomatch hr
    rw [hthr] at he1
    refine ⟨?_, fun e' ha' => ?_⟩
    · rcases step_cut h1 with h | ⟨-, -, -, h⟩
      · exfalso
        obtain ⟨-, -, -, ⟨i, -, -, hr⟩ | ⟨-, he2, -⟩⟩ := step_ok h
        · cases i <;> exact nomatch hr
        · rw [hthr] at he2
          omega
      · exact h
    · by_contra hlt
      have hlt : t e < t e' := not_le.mp hlt
      have ha'' := (hag e' a).1 ha'
      obtain ⟨a'', r'', y'', hev'⟩ := hs e'
      rw [hev'] at ha''
      obtain rfl : a'' = a := Option.some_inj.mp ha''
      have hm := hmono a'' (t e + 1) (t e') hlt
      rw [hinc] at hm
      obtain ⟨-, -, -, ⟨i, hi, -, -⟩ | ⟨-, he2, -⟩⟩ := step_ok (hst e' a'' r'' y'' hev').1
      · have := (List.getElem?_eq_some_iff.mp hi).1
        rw [hthr] at this
        omega
      · rw [hthr] at he2
        omega
  · obtain ⟨a, h1, h2⟩ := hpo e e' h
    exact ⟨a, (hag e a).2 h1, (hag e' a).2 h2⟩

/-- **The replies of a run of `P.cut`, read by `toFault`, are its reads-from's at `P`** (for every
program, launch, events, program order and reads-from): `toFault` keeps the accesses, and `P.cut`
has `P`'s initial memory. -/
theorem readsFrom_toFault {P : Litmus} {L : Launch} {E : Type} {ev : E → Event V}
    {po : E → E → Prop} {rf : E → E → ℕ → Prop} (h : ReadsFrom sem P.cut L ev po rf) :
    ReadsFrom sem P L (fun e => toFault P (ev e)) po rf := by
  obtain ⟨h1, h2⟩ := h
  refine ⟨fun w e ℓ hr => ?_, fun e a as y he => ?_⟩
  · obtain ⟨⟨v, hw⟩, hre, hne, hpo⟩ := h1 w e ℓ hr
    exact ⟨⟨v, (toFault_writes P _ ℓ v).2 hw⟩, (toFault_reads P _ ℓ).2 hre, hne, hpo⟩
  · obtain ⟨he', -⟩ := toFault_step he
    obtain ⟨val, hy, hv⟩ := h2 e a as y he'
    refine ⟨val, hy, fun ℓ hr => ?_⟩
    rcases hv ℓ ((toFault_reads P _ ℓ).1 hr) with ⟨w, hw, hwv, hu⟩ | ⟨hn, hi⟩
    · exact .inl ⟨w, hw, (toFault_writes P _ ℓ _).2 hwv,
        fun w' v hw' hwv' => hu w' v hw' ((toFault_writes P _ ℓ v).1 hwv')⟩
    · exact .inr ⟨hn, hi⟩

/-- The events of a run are steps. -/
theorem Run.steps {Q : Litmus} {L : Launch} (R : Run Q L) (e : R.1.E) :
    ∃ a r y, R.1.ev e = .step a r y :=
  let ⟨a, r, y, h, _⟩ := R.2.2.1 e
  ⟨a, r, y, h⟩

/-- The faulting run of `P` of a run `R` of `P.cut`: `R`'s events read by `toFault` (the exit of
each thread cut short is the fault of the instruction after its last), with `R`'s relations. -/
def Run.toFRun {P : Litmus} {L : Launch} (R : Run P.cut L) : FRun P L :=
  ⟨{ E := R.1.E, ev := fun e => toFault P (R.1.ev e), po := R.1.po, rf := R.1.rf, co := R.1.co,
      sync := R.1.sync, land := R.1.land, Φ := R.1.Φ,
      follows := follows_toFault R.1.follows R.steps,
      readsFrom := readsFrom_toFault R.1.readsFrom },
    R.2.1, by
      refine ⟨fun e => ?_, fun a ha => ?_, fun e e' a y f he he' => ?_⟩
      · obtain ⟨a, r, y, he, ha⟩ := R.2.2.1 e
        rw [Litmus.cut_length] at ha
        show (∃ a' r' y', toFault P (R.1.ev e) = .step a' r' y' ∧ a' < P.threads.length) ∨
          ∃ a' f, toFault P (R.1.ev e) = .fault a' f ∧ a' < P.threads.length
        rw [he]
        by_cases hr : r = .exit
        · subst hr
          by_cases hc : (P.cut.instrs a).length < (P.instrs a).length
          · exact .inr ⟨a, .noRule, by rw [toFault_exit, ite_eq_left hc], ha⟩
          · exact .inl ⟨a, .exit, y, by rw [toFault_exit, ite_eq_right hc], ha⟩
        · exact .inl ⟨a, r, y, toFault_eq hr, ha⟩
      · obtain ⟨e, y, he⟩ := R.2.2.2 a (by rw [Litmus.cut_length]; exact ha)
        show (∃ e y, toFault P (R.1.ev e) = .step a .exit y) ∨
          ∃ e f, toFault P (R.1.ev e) = .fault a f
        by_cases hc : (P.cut.instrs a).length < (P.instrs a).length
        · exact .inr ⟨e, .noRule, by rw [he, toFault_exit, ite_eq_left hc]⟩
        · exact .inl ⟨e, y, by rw [he, toFault_exit, ite_eq_right hc]⟩
      · change toFault P (R.1.ev e) = .step a .exit y at he
        change toFault P (R.1.ev e') = .fault a f at he'
        obtain ⟨-, hx⟩ := toFault_step he
        obtain ⟨a', r', y', hev'⟩ := R.steps e'
        rw [hev'] at he'
        exact absurd (toFault_fault he').2.2.1 (hx rfl)⟩

/-- `toFault` keeps every reading `g` of a run's events off the program that reads only the
instruction at an access's position (`hacc`: `g` agrees at `P` and `P.cut` on an access whose
instruction they share) and is `none` off accesses (`hnon`): `Run.loadDst_toFault` and
`Run.storeSrc_toFault`. -/
theorem Run.toFault_instr {P : Litmus} {L : Launch} (R : Run P.cut L) (e : R.1.E)
    (g : Litmus → Event V → Option ℕ)
    (hacc : ∀ a x y, (P.cut.instrs a)[x.pc]? = (P.instrs a)[x.pc]? →
      g P (.step a (.access [x]) y) = g P.cut (.step a (.access [x]) y))
    (hnon : ∀ Q ev, (∀ a x y, ev ≠ .step a (.access [x]) y) → g Q ev = none) :
    g P (toFault P (R.1.ev e)) = g P.cut (R.1.ev e) := by
  obtain ⟨a, r, y, he⟩ := R.steps e
  rw [he]
  by_cases hr : r = .exit
  · subst hr
    rw [toFault_exit]
    split <;> rw [hnon _ _ (by simp), hnon _ _ (by simp)]
  · rw [toFault_eq hr]
    cases r
    case access as =>
      obtain ⟨x, rfl, hx⟩ := R.access_pc he
      exact hacc a x y (cut_getElem? P a hx)
    all_goals rw [hnon _ _ (by simp), hnon _ _ (by simp)]

/-- `toFault` keeps the load destinations of a run's events. -/
theorem Run.loadDst_toFault {P : Litmus} {L : Launch} (R : Run P.cut L) (e : R.1.E) :
    loadDst P (toFault P (R.1.ev e)) = loadDst P.cut (R.1.ev e) :=
  R.toFault_instr e loadDst (fun _ _ _ h => by simp only [loadDst, h]) fun _ ev h => by
    unfold loadDst; split
    · exact absurd rfl (h _ _ _)
    · rfl

/-- `toFault` keeps the store sources of a run's events. -/
theorem Run.storeSrc_toFault {P : Litmus} {L : Launch} (R : Run P.cut L) (e : R.1.E) :
    storeSrc P (toFault P (R.1.ev e)) = storeSrc P.cut (R.1.ev e) :=
  R.toFault_instr e storeSrc (fun _ _ _ h => by simp only [storeSrc, h]) fun _ ev h => by
    unfold storeSrc; split
    · exact absurd rfl (h _ _ _)
    · rfl

/-- **A faulting run's faulting threads are those cut short** (for every program, launch, run of
`P.cut` and thread of `P`): `R.toFRun` has a fault of the thread `a` exactly when `a` has an access
out of bounds, the first of which ends its instructions in `P.cut`. -/
theorem Run.toFRun_fault {P : Litmus} {L : Launch} (R : Run P.cut L) {a : ℕ}
    (ha : a < P.threads.length) :
    (∃ e f, R.toFRun.1.ev e = .fault a f) ↔ (P.cut.instrs a).length < (P.instrs a).length := by
  constructor
  · rintro ⟨e, f, he⟩
    change toFault P (R.1.ev e) = .fault a f at he
    obtain ⟨a', r', y', hev⟩ := R.steps e
    rw [hev] at he
    exact (toFault_fault he).2.2.1
  · intro hc
    obtain ⟨e, y, he⟩ := R.2.2.2 a (by rw [Litmus.cut_length]; exact ha)
    exact ⟨e, .noRule, show toFault P (R.1.ev e) = _ by rw [he, toFault_exit, ite_eq_left hc]⟩

/-- **Every candidate of the cut program is the candidate of a faulting run** (for every program,
launch and candidate of `Cands P.cut`): the faulting run of `P` (`Run.toFRun`) of the run of
`P.cut` that `run_of_cands` gives, whose candidate with the candidate's Fence-SC order is
isomorphic to it, and whose faulting threads are the threads of `P` with an access out of bounds.
The candidate and the run are graphs that may represent hangs (no `Terminates` premise or
conclusion). -/
theorem frun_of_cands {P : Litmus} {L : Launch} {X : PTX.Cand} (h : Cands P.cut L X) :
    ∃ (R : FRun P L) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.fcand sc) X) ∧
      ∀ a < P.threads.length,
        ((∃ e f, R.1.ev e = .fault a f) ↔ (P.cut.instrs a).length < (P.instrs a).length) := by
  obtain ⟨R, sc, ⟨i⟩⟩ := run_of_cands h
  have hl : ∀ e, fLabel P (toFault P (R.1.ev e)) = evLabel P.cut (R.1.ev e) := fun e => by
    obtain ⟨a, r, y, he⟩ := R.steps e
    rw [he]
    exact fLabel_toFault P a r y
  have hd : ∀ a b, dataDep P (fun e => toFault P (R.1.ev e)) R.1.po a b ↔
      dataDep P.cut R.1.ev R.1.po a b := by
    intro a b
    simp only [dataDep, R.loadDst_toFault, R.storeSrc_toFault]
  have hw : ∀ e, (evLabel P.cut (R.1.ev e)).IsWrite ↔ (fLabel P (toFault P (R.1.ev e))).IsWrite :=
    fun e => iff_of_eq (congrArg (fun l : PTX.Label => l.IsWrite) (hl e).symm)
  have hco : ∀ a b, X.co (i.e a) (i.e b) ↔ (R.toFRun.fcand sc).co a b := fun a b =>
    (i.co a b).trans (and_congr Iff.rfl (and_congr (hw a) (hw b)))
  exact ⟨R.toFRun, sc,
    ⟨{ e := i.e, lab := fun a => (i.lab a).trans (hl a).symm, po := i.po, rf := i.rf, co := hco,
       sc := i.sc, dep := fun a b => (i.dep a b).trans (hd a b).symm,
       sdep := fun a b => (i.sdep a b).trans (hd a b).symm }⟩,
    fun a ha => R.toFRun_fault ha⟩

/-- **PTX95 covers the fragment's faulting programs in its fault model** (for every program, launch,
PTX95 option and candidate of the cut program; the module docstring's fault model, in which every
access that is not `Litmus.InBoundsInstr` faults): a candidate of `P.cut` that PTX95 allows at `o`
is isomorphic to the candidate of a faulting run of `P` with some Fence-SC order, each fault
labelled as its thread's exit (`fLabel`), which PTX95 allows at `o`, and whose faulting threads are
those with an access out of bounds. Of PTX ISA 9.5 §6.4.1's behaviors of a misaligned access, it
covers the fault only. -/
@[stratum U]
theorem fptx95_covers {P : Litmus} {L : Launch} {X : PTX.Cand} {o} (h : Cands P.cut L X)
    (ha : X.Allowed o) :
    ∃ (R : FRun P L) (sc : R.1.E → R.1.E → Prop),
      Nonempty (PTX.Cand.Iso (R.fcand sc) X) ∧ (R.fcand sc).Allowed o ∧
      ∀ a < P.threads.length,
        ((∃ e f, R.1.ev e = .fault a f) ↔ (P.cut.instrs a).length < (P.instrs a).length) :=
  let ⟨R, sc, ⟨i⟩, hf⟩ := frun_of_cands h
  ⟨R, sc, ⟨i⟩, (i.allowed o).1 ha, hf⟩

/-- **The HSA model covers the fragment's faulting programs in its fault model** (for every
program, launch and candidate of the cut program; the module docstring's fault model, in which
every access that is not `Litmus.InBoundsInstr` faults): a candidate of `P.cut` that the HSA model
allows is isomorphic to the candidate of a faulting run of `P` with some Fence-SC order, each fault
labelled as its thread's exit (`fLabel`), which the HSA model allows, and whose faulting threads are
those with an access out of bounds. HSA 1.2 §3.3.2 makes only a misaligned atomic undefined: the
fault of a misaligned weak access is the fragment's policy, not HSA's, and a program with one is
covered as that fault, not as HSA executes it. -/
@[stratum U]
theorem famd_covers {P : Litmus} {L : Launch} {X : PTX.Cand} (h : Cands P.cut L X)
    (ha : X.AMDConsistent) :
    ∃ (R : FRun P L) (sc : R.1.E → R.1.E → Prop),
      Nonempty (PTX.Cand.Iso (R.fcand sc) X) ∧ (R.fcand sc).AMDConsistent ∧
      ∀ a < P.threads.length,
        ((∃ e f, R.1.ev e = .fault a f) ↔ (P.cut.instrs a).length < (P.instrs a).length) :=
  let ⟨R, sc, ⟨i⟩, hf⟩ := frun_of_cands h
  ⟨R, sc, ⟨i⟩, i.amdConsistent.1 ha, hf⟩

/-! ## From faulting runs back to candidates -/

/-- An event of a faulting run of `P` as an event of `P.cut`: a fault is its thread's exit, with
no reply; any other event is itself. -/
def fromFault : Event V → Event V
  | .fault a _ => .step a .exit none
  | ev => ev

/-- `fromFault` keeps the agent. -/
theorem fromFault_agent (x : Event V) : (fromFault x).agent? = x.agent? := by
  rcases x with ⟨a, r, y⟩ | ⟨a, f⟩ | _ <;> rfl

/-- `fromFault` keeps the writes. -/
theorem fromFault_writes (x : Event V) (ℓ : ℕ) (v : UInt8) :
    (fromFault x).Writes ℓ v ↔ x.Writes ℓ v := by
  rcases x with ⟨a, r, y⟩ | ⟨a, f⟩ | _ <;> exact Iff.rfl

/-- `fromFault` keeps the reads. -/
theorem fromFault_reads (x : Event V) (ℓ : ℕ) : (fromFault x).Reads ℓ ↔ x.Reads ℓ := by
  rcases x with ⟨a, r, y⟩ | ⟨a, f⟩ | _ <;> exact Iff.rfl

/-- `fromFault` makes no kill. -/
theorem fromFault_kill {x : Event V} (h : fromFault x = .kill) : x = .kill := by
  rcases x with ⟨a, r, y⟩ | ⟨a, f⟩ | _
  · exact h
  · exact nomatch h
  · rfl

/-- `fromFault` makes no fault. -/
theorem fromFault_ne_fault (x : Event V) (a : ℕ) (f : Fault) : fromFault x ≠ .fault a f := by
  rcases x with ⟨a', r, y⟩ | ⟨a', f'⟩ | _ <;> intro h <;> exact nomatch h

/-- A step of `fromFault` is the step itself, or the exit of a fault. -/
theorem fromFault_step {x : Event V} {a : ℕ} {r : Request V} {y : Option (List UInt8)}
    (h : fromFault x = .step a r y) :
    x = .step a r y ∨ ((∃ f, x = .fault a f) ∧ r = .exit ∧ y = none) := by
  rcases x with ⟨a', r', y'⟩ | ⟨a', f⟩ | _
  · exact .inl h
  · cases h
    exact .inr ⟨⟨f, rfl⟩, rfl, rfl⟩
  · exact nomatch h

/-- An access of `fromFault` is the access itself. -/
theorem fromFault_access {x : Event V} {a : ℕ} {as : List Acc} {y : Option (List UInt8)}
    (h : fromFault x = .step a (.access as) y) : x = .step a (.access as) y := by
  rcases fromFault_step h with h | ⟨-, h, -⟩
  · exact h
  · exact nomatch h

/-- `fromFault`'s label at `P.cut` is the faulting run's (`fLabel`). -/
theorem evLabel_fromFault (P : Litmus) (x : Event V) :
    evLabel P.cut (fromFault x) = fLabel P x := by
  rcases x with ⟨a, r, y⟩ | ⟨a, f⟩ | _ <;> rfl

/-- An instruction of `P.cut` is in bounds. -/
theorem cut_mem {P : Litmus} {a : ℕ} {i : Instr} (h : i ∈ P.cut.instrs a) : P.InBoundsInstr i := by
  rw [Litmus.cut_instrs] at h
  exact of_decide_eq_true (List.all_eq_true.mp
    (List.all_takeWhile (l := P.instrs a) (p := fun i => decide (P.InBoundsInstr i))) i h)

/-- **A step of the program is the cut program's** (for every program, state, reply, next state
and request): a step of `sem` at `P` that does not fault, from a position at most the length of
its thread in `P.cut` or past its exit, is the same step at `P.cut`. -/
theorem step_uncut {P : Litmus} {s s' : sem.TState} {y : Option (List UInt8)} {r : Request V}
    (h : sem.step P s y = .ok (s', r))
    (hpc : s.2.1 ≤ (P.cut.instrs s.1).length ∨ s.2.1 = (P.instrs s.1).length + 1) :
    sem.step P.cut s y = .ok (s', r) := by
  obtain ⟨h1, h2, h3, ⟨i, hi, hb, hr⟩ | ⟨-, he, hr⟩⟩ := step_ok h
  · have hlt : s.2.1 < (P.instrs s.1).length := (List.getElem?_eq_some_iff.mp hi).1
    have hc : s.2.1 < (P.cut.instrs s.1).length := by
      rcases hpc with hpc | hpc
      · rcases hpc.lt_or_eq with hpc | hpc
        · exact hpc
        · exfalso
          obtain ⟨i', hi', hb'⟩ := cut_next P s.1 (by rw [← hpc]; exact hlt)
          rw [← hpc, hi] at hi'
          cases hi'
          exact hb' hb
      · omega
    have hs' : s' = (s.1, s.2.1 + 1, absorb P s.1 s.2.1 s.2.2 y) := Prod.ext h1 (Prod.ext h2 h3)
    rw [← cut_getElem? P s.1 hc] at hi
    rw [step_some hi hb, absorb_cut P s.1 hc.le, request_cut P s.1 hc.le, hs', hr]
  · have hs' : s' = (s.1, s.2.1 + 1, absorb P s.1 s.2.1 s.2.2 y) := Prod.ext h1 (Prod.ext h2 h3)
    have he' : s.2.1 = (P.cut.instrs s.1).length := by
      have := cut_length_le P s.1
      rcases hpc with hpc | hpc <;> omega
    rw [step_exit (List.getElem?_eq_none (le_of_eq he'.symm)) he', absorb_cut P s.1 he'.le, hs', hr]

/-- **Where the program faults, the cut program exits** (for every program, state, reply and
fault): a step of `sem` at `P` that faults, from a position at most the length of its thread in
`P.cut`, is at that length, where `P.cut` exits. -/
theorem step_cut_fault {P : Litmus} {s : sem.TState} {y : Option (List UInt8)} {f : Fault}
    (h : sem.step P s y = .error f) (hpc : s.2.1 ≤ (P.cut.instrs s.1).length) :
    sem.step P.cut s y = .ok ((s.1, s.2.1 + 1, absorb P.cut s.1 s.2.1 s.2.2 y), .exit) := by
  rcases hpc.lt_or_eq with hc | hc
  · exfalso
    have hb := cut_mem (List.getElem_mem hc)
    have hi : (P.instrs s.1)[s.2.1]? = some (P.cut.instrs s.1)[s.2.1] := by
      rw [← cut_getElem? P s.1 hc]
      exact List.getElem?_eq_getElem hc
    rw [step_some hi hb] at h
    exact nomatch h
  · exact step_exit (List.getElem?_eq_none (le_of_eq hc.symm)) hc

/-- **The positions of a thread before its first fault** (for every program, launch, events and
witnesses of `Follows` at `P`, thread and time before which every event of the thread is a step):
the thread's state is its own, at a position at most its length in `P.cut`, or past its exit, which
it has taken. -/
theorem pc_of_follows {P : Litmus} {L : Launch} {E : Type} {ev : E → Event V} {t : E → ℕ}
    {st : ℕ → ℕ → sem.TState} {rep : ℕ → ℕ → Option (List UInt8)}
    (h0 : ∀ a, st a 0 = sem.init P L a ∧ rep a 0 = none)
    (hfr : ∀ a n, (∀ e, (ev e).agent? = some a → t e ≠ n) →
      st a (n + 1) = st a n ∧ rep a (n + 1) = rep a n)
    (hst : ∀ e a r y, ev e = .step a r y →
      sem.step P (st a (t e)) (rep a (t e)) = .ok (st a (t e + 1), r) ∧ rep a (t e + 1) = y)
    (a n : ℕ) (hs : ∀ e, (ev e).agent? = some a → t e < n → ∃ r y, ev e = .step a r y) :
    (st a n).1 = a ∧ ((st a n).2.1 ≤ (P.cut.instrs a).length ∨
      ((st a n).2.1 = (P.instrs a).length + 1 ∧ ∃ e y, ev e = .step a .exit y ∧ t e < n)) := by
  induction n with
  | zero =>
    rw [(h0 a).1]
    exact ⟨rfl, .inl (Nat.zero_le _)⟩
  | succ n ih =>
    obtain ⟨h1, h2⟩ := ih fun e ha hlt => hs e ha (Nat.lt_succ_of_lt hlt)
    by_cases hx : ∃ e, (ev e).agent? = some a ∧ t e = n
    · obtain ⟨e, ha, rfl⟩ := hx
      obtain ⟨r, y, he⟩ := hs e ha (Nat.lt_succ_self _)
      obtain ⟨g1, g2, -, ⟨i, hi, hb, -⟩ | ⟨-, hlen, hr⟩⟩ := step_ok (hst e a r y he).1
      · rw [h1] at hi
        have hlt := (List.getElem?_eq_some_iff.mp hi).1
        refine ⟨g1.trans h1, .inl ?_⟩
        rw [g2]
        rcases h2 with h2 | ⟨h2, -⟩
        · rcases h2.lt_or_eq with h2 | h2
          · exact h2
          · exfalso
            obtain ⟨i', hi', hb'⟩ := cut_next P a (by rw [← h2]; exact hlt)
            rw [← h2, hi] at hi'
            cases hi'
            exact hb' hb
        · omega
      · rw [h1] at hlen
        subst hr
        exact ⟨g1.trans h1, .inr ⟨by rw [g2, hlen], e, y, he, Nat.lt_succ_self _⟩⟩
    · obtain ⟨f1, -⟩ := hfr a n fun e ha h => hx ⟨e, ha, h⟩
      rw [f1]
      exact ⟨h1, h2.imp id fun ⟨h2, e, y, he, hlt⟩ => ⟨h2, e, y, he, Nat.lt_succ_of_lt hlt⟩⟩

/-- **The candidate of every faulting run is a candidate of the cut program** (for every program
placed at the launch, faulting run and Fence-SC order): read by `fromFault` (each fault its
thread's exit, the states after it the exit's), the run's events are a run of `P.cut`, whose
candidate (`cands_of_run`) is the faulting run's. -/
theorem cands_of_frun {P : Litmus} {L : Launch} (hL : P.Placed L) (R : FRun P L)
    (sc : R.1.E → R.1.E → Prop) : Cands P.cut L (R.fcand sc) := by
  classical
  obtain ⟨hfin, hev, hend, hnf⟩ := R.2
  obtain ⟨t, st, rep, h0, hfr, ⟨hd, ho⟩, hst, hft, hpo, -⟩ := R.1.follows
  have hag : ∀ e a, (fromFault (R.1.ev e)).agent? = some a ↔ (R.1.ev e).agent? = some a :=
    fun e a => by rw [fromFault_agent]
  have hnk : ∀ e, R.1.ev e ≠ .kill := fun e he => by
    rcases hev e with ⟨a, r, y, he', -⟩ | ⟨a, f, he', -⟩ <;> rw [he] at he' <;> exact nomatch he'
  obtain ⟨T, hT⟩ : ∃ T : ℕ → ℕ, ∀ e a f, R.1.ev e = .fault a f → T a = t e := by
    refine ⟨fun a => if h : ∃ e f, R.1.ev e = .fault a f then t h.choose else 0,
      fun e a f he => ?_⟩
    have h : ∃ e f, R.1.ev e = .fault a f := ⟨e, f, he⟩
    obtain ⟨f', he'⟩ := h.choose_spec
    dsimp only
    rw [dite_eq_left h]
    exact le_antisymm ((hft e a f he).2 _ (by rw [he']; rfl))
      ((hft _ a f' he').2 e (by rw [he]; rfl))
  let Hit : ℕ → ℕ → Prop := fun a n => (∃ e f, R.1.ev e = .fault a f) ∧ T a < n
  obtain ⟨st', hs1, hs2⟩ : ∃ st' : ℕ → ℕ → sem.TState,
      (∀ a n, ¬ Hit a n → st' a n = st a n) ∧
      ∀ a n, Hit a n → st' a n = ((st a (T a)).1, (st a (T a)).2.1 + 1,
        absorb P.cut (st a (T a)).1 (st a (T a)).2.1 (st a (T a)).2.2 (rep a (T a))) :=
    ⟨fun a n => if Hit a n then ((st a (T a)).1, (st a (T a)).2.1 + 1,
        absorb P.cut (st a (T a)).1 (st a (T a)).2.1 (st a (T a)).2.2 (rep a (T a))) else st a n,
      fun _ _ h => ite_eq_right h, fun _ _ h => ite_eq_left h⟩
  obtain ⟨rep', hr1, hr2⟩ : ∃ rep' : ℕ → ℕ → Option (List UInt8),
      (∀ a n, ¬ Hit a n → rep' a n = rep a n) ∧ ∀ a n, Hit a n → rep' a n = none :=
    ⟨fun a n => if Hit a n then none else rep a n, fun _ _ h => ite_eq_right h,
      fun _ _ h => ite_eq_left h⟩
  have hbefore : ∀ e a r y, R.1.ev e = .step a r y → ¬ Hit a (t e + 1) := by
    rintro e a r y he ⟨⟨e', f, he'⟩, hlt⟩
    rw [hT e' a f he'] at hlt
    have hle := (hft e' a f he').2 e (by rw [he]; rfl)
    have heq : t e = t e' := by omega
    obtain rfl := hd.1 e e' a (by rw [he]; rfl) (by rw [he']; rfl) heq
    rw [he] at he'
    exact nomatch he'
  have hpre : ∀ a n, (∀ e f, R.1.ev e = .fault a f → n ≤ t e) →
      ∀ e, (R.1.ev e).agent? = some a → t e < n → ∃ r y, R.1.ev e = .step a r y := by
    intro a n hn e ha hlt
    rcases hev e with ⟨a', r, y, he, -⟩ | ⟨a', f, he, -⟩
    · rw [he] at ha
      obtain rfl : a' = a := Option.some_inj.mp ha
      exact ⟨r, y, he⟩
    · rw [he] at ha
      obtain rfl : a' = a := Option.some_inj.mp ha
      exact absurd (hn e f he) (by omega)
  have hinv := pc_of_follows h0 hfr hst
  have hF : Follows sem P.cut L (fun e => fromFault (R.1.ev e)) R.1.po := by
    refine ⟨t, st', rep', fun a => ?_, fun a n hn => ?_,
      ⟨⟨fun e e' a h1 h2 => hd.1 e e' a ((hag e a).1 h1) ((hag e' a).1 h2),
        fun k hk' => absurd (fromFault_kill hk') (hnk k)⟩,
        fun e e' a h1 h2 => ho e e' a ((hag e a).1 h1) ((hag e' a).1 h2)⟩,
      fun e a r y he => ?_, fun e a f he => absurd he (fromFault_ne_fault _ a f),
      fun e e' h => ?_, fun e e' hk' => absurd (fromFault_kill hk') (hnk e)⟩
    · have hn0 : ¬ Hit a 0 := fun h => Nat.not_lt_zero _ h.2
      exact ⟨(hs1 a 0 hn0).trans (h0 a).1, (hr1 a 0 hn0).trans (h0 a).2⟩
    · by_cases hh : Hit a n
      · have hh' : Hit a (n + 1) := ⟨hh.1, Nat.lt_succ_of_lt hh.2⟩
        exact ⟨(hs2 a _ hh').trans (hs2 a n hh).symm, (hr2 a _ hh').trans (hr2 a n hh).symm⟩
      · have hh' : ¬ Hit a (n + 1) := by
          rintro ⟨⟨e', f, he'⟩, hlt⟩
          have hTn : T a = n := by
            by_contra hne
            exact hh ⟨⟨e', f, he'⟩, by omega⟩
          exact hn e' ((hag e' a).2 (by rw [he']; rfl)) ((hT e' a f he').symm.trans hTn)
        obtain ⟨f1, f2⟩ := hfr a n fun e ha => hn e ((hag e a).2 ha)
        exact ⟨(hs1 a _ hh').trans (f1.trans (hs1 a n hh).symm),
          (hr1 a _ hh').trans (f2.trans (hr1 a n hh).symm)⟩
    · rcases fromFault_step he with hx | ⟨⟨f, hx⟩, rfl, rfl⟩
      · have hb1 := hbefore e a r y hx
        have hb0 : ¬ Hit a (t e) := fun h => hb1 ⟨h.1, Nat.lt_succ_of_lt h.2⟩
        obtain ⟨g1, g2⟩ := hst e a r y hx
        obtain ⟨hthr, hpc⟩ := hinv a (t e) (hpre a (t e) fun e' f he' =>
          (hft e' a f he').2 e (by rw [hx]; rfl))
        rw [hs1 a _ hb0, hs1 a _ hb1, hr1 a _ hb0, hr1 a _ hb1]
        exact ⟨step_uncut g1 (by rw [hthr]; exact hpc.imp id fun h => h.1), g2⟩
      · have hTe := hT e a f hx
        have hh : Hit a (t e + 1) := ⟨⟨e, f, hx⟩, by omega⟩
        have hh0 : ¬ Hit a (t e) := fun h => by have := h.2; omega
        obtain ⟨hthr, hpc⟩ := hinv a (t e) (hpre a (t e) fun e' f' he' =>
          (hft e' a f' he').2 e (by rw [hx]; rfl))
        have hpc' : (st a (t e)).2.1 ≤ (P.cut.instrs (st a (t e)).1).length := by
          rw [hthr]
          rcases hpc with hpc | ⟨-, e', y', he', -⟩
          · exact hpc
          · exact absurd hx (hnf e' e a y' f he')
        rw [hs1 a _ hh0, hs2 a _ hh, hr1 a _ hh0, hr2 a _ hh, hTe]
        exact ⟨step_cut_fault (hft e a f hx).1 hpc', rfl⟩
    · obtain ⟨a, h1, h2⟩ := hpo e e' h
      exact ⟨a, (hag e a).2 h1, (hag e' a).2 h2⟩
  have hRF : ReadsFrom sem P.cut L (fun e => fromFault (R.1.ev e)) R.1.po R.1.rf := by
    obtain ⟨h1, h2⟩ := R.1.readsFrom
    refine ⟨fun w e ℓ hr => ?_, fun e a as y he => ?_⟩
    · obtain ⟨⟨v, hw⟩, hre, hne, hpo'⟩ := h1 w e ℓ hr
      exact ⟨⟨v, (fromFault_writes _ ℓ v).2 hw⟩, (fromFault_reads _ ℓ).2 hre, hne, hpo'⟩
    · obtain ⟨val, hy, hv⟩ := h2 e a as y (fromFault_access he)
      refine ⟨val, hy, fun ℓ hr => ?_⟩
      rcases hv ℓ ((fromFault_reads _ ℓ).1 hr) with ⟨w, hw, hwv, hu⟩ | ⟨hn, hi⟩
      · exact .inl ⟨w, hw, (fromFault_writes _ ℓ _).2 hwv,
          fun w' v hw' hwv' => hu w' v hw' ((fromFault_writes _ ℓ v).1 hwv')⟩
      · exact .inr ⟨hn, hi⟩
  have hc1 : ∀ e, ∃ a r y, fromFault (R.1.ev e) = .step a r y ∧ a < P.cut.threads.length :=
    fun e => by
      rw [Litmus.cut_length]
      rcases hev e with ⟨a, r, y, he, ha⟩ | ⟨a, f, he, ha⟩
      · exact ⟨a, r, y, by rw [he]; rfl, ha⟩
      · exact ⟨a, .exit, none, by rw [he]; rfl, ha⟩
  have hc2 : ∀ a < P.cut.threads.length, ∃ e y, fromFault (R.1.ev e) = .step a .exit y :=
    fun a ha => by
      rw [Litmus.cut_length] at ha
      rcases hend a ha with ⟨e, y, he⟩ | ⟨e, f, he⟩
      · exact ⟨e, y, by rw [he]; rfl⟩
      · exact ⟨e, none, by rw [he]; rfl⟩
  let R' : Run P.cut L :=
    ⟨{ E := R.1.E, ev := fun e => fromFault (R.1.ev e), po := R.1.po, rf := R.1.rf,
        co := R.1.co, sync := R.1.sync, land := R.1.land, Φ := R.1.Φ, follows := hF,
        readsFrom := hRF }, hfin, hc1, hc2⟩
  have hc := cands_of_run ((Litmus.cut_placed P L).2 hL) R' sc
  have hld : ∀ e, loadDst P.cut (fromFault (R.1.ev e)) = loadDst P (R.1.ev e) := by
    intro e
    rcases hev e with ⟨a, r, y, he, -⟩ | ⟨a, f, he, -⟩
    · have he' : R'.1.ev e = .step a r y := by
        show fromFault (R.1.ev e) = _
        rw [he]; rfl
      rw [he]
      cases r
      case access as =>
        obtain ⟨x, rfl, hx⟩ := R'.access_pc he'
        simp only [fromFault, loadDst, cut_getElem? P a hx]
      all_goals rfl
    · rw [he]; rfl
  have hsd : ∀ e, storeSrc P.cut (fromFault (R.1.ev e)) = storeSrc P (R.1.ev e) := by
    intro e
    rcases hev e with ⟨a, r, y, he, -⟩ | ⟨a, f, he, -⟩
    · have he' : R'.1.ev e = .step a r y := by
        show fromFault (R.1.ev e) = _
        rw [he]; rfl
      rw [he]
      cases r
      case access as =>
        obtain ⟨x, rfl, hx⟩ := R'.access_pc he'
        simp only [fromFault, storeSrc, cut_getElem? P a hx]
      all_goals rfl
    · rw [he]; rfl
  have hdd : ∀ a b, dataDep P.cut (fun e => fromFault (R.1.ev e)) R.1.po a b ↔
      dataDep P R.1.ev R.1.po a b := by
    intro a b
    simp only [dataDep, hld, hsd]
  have hw : ∀ e, (fLabel P (R.1.ev e)).IsWrite ↔ (evLabel P.cut (fromFault (R.1.ev e))).IsWrite :=
    fun e => iff_of_eq (congrArg (fun l : PTX.Label => l.IsWrite) (evLabel_fromFault P _).symm)
  exact Cands.iso hc
    { e := Equiv.refl _, lab := fun a => (evLabel_fromFault P _).symm, po := fun _ _ => Iff.rfl,
      rf := fun _ _ _ => Iff.rfl, co := fun a b => and_congr Iff.rfl (and_congr (hw a) (hw b)),
      sc := fun _ _ => Iff.rfl, dep := fun a b => (hdd a b).symm,
      sdep := fun a b => (hdd a b).symm }

/-- **The candidates of a faulting program, from its faulting runs** (for every program placed at
the launch and candidate; the module docstring's fault model): a candidate is in `Cands P.cut`
exactly when it is isomorphic to the candidate of a faulting run of `P` with some Fence-SC order,
each fault labelled as its thread's exit (`fLabel`); `cands_iff` for programs that fault. -/
theorem fcands_iff {P : Litmus} {L : Launch} {X : PTX.Cand} (hL : P.Placed L) :
    Cands P.cut L X ↔
      ∃ (R : FRun P L) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.fcand sc) X) :=
  ⟨fun h => let ⟨R, sc, i, _⟩ := frun_of_cands h; ⟨R, sc, i⟩,
    fun ⟨R, sc, ⟨i⟩⟩ => Cands.iso (cands_of_frun hL R sc) i⟩

end GPUCore.Frag
