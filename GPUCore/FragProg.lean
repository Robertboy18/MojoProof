module

public import GPUCore.CandIso
import Mathlib.Order.Extension.Linear
import Mathlib.Data.Finset.Sort

/-!
# The PTX fragment's programs, labels and positions

The parts of GPUCore/Frag.lean's fragment that need none of its thread semantics' requests, split
from Frag.lean in round 180 with their names and statements unchanged; GPUCore/Frag.lean imports
this module publicly, so `import GPUCore.Frag` provides every declaration here. For every program:
* `Frag.Src`, `Frag.Instr` and `Frag.Litmus`: the fragment's instructions (loads and stores of
  bytes at immediate addresses, the arrive and the wait of a CTA barrier, and fences) and its
  programs; `Frag.Acc` and `Frag.V`, its accesses and vocabulary (GPUCore/Machine.lean's
  `Vocab`); `readAll` (`readAll_congr`), `setReg`, `absorb`, `padTo`, `arrivePhase` and
  `waitedPhase`, the parts of a step;
* `Litmus.Paired`: the barrier operations of every thread are matched pairs (decidable);
* `evLabel`, `loadDst`, `storeSrc` and `dataDep`: an event's PTX label, the register a load writes
  and a store reads, and data dependency; `writes_label` and `reads_label`: a step that stores or
  reads a byte is labelled a write or a read of it; `evLabel_view` and `evLabel_generic`: every
  label has the view `0` and acts in the generic proxy; `writes_one`, `reads_one` and
  `writeAt_store`: the bytes of a one-access step;
* `InstrPos` (`pos_finite`: finitely many), `runLen` (`runLen_of_lt`), `instrs_mem`,
  `length_le_sum` and `getD_range_map`: instruction positions and step counts;
* `lastLoad` (`lastLoad_spec`), `chase`, `reach` (`reach_step`: a fixpoint of the step), `sumVal`,
  `evAt`, `src`, `storeVal`, `nxt` and `runByte`: the byte a read returns in the run that
  `Frag.run_of_cands` builds from a candidate, chased through reads-from and register copies;
* `Instr.scFence` and `Litmus.NoFenceSC`: no instruction is a `fence.sc` (decidable).
-/

@[expose] public section

namespace GPUCore.Frag

/-- The bytes a store writes: immediate, or the bytes a register holds. -/
inductive Src where
  /-- Immediate bytes. -/
  | imm (bs : List UInt8)
  /-- The bytes of the register `r`. -/
  | reg (r : ℕ)
  deriving DecidableEq, Repr

/-- The instructions of the fragment. A `bar.sync` is an `arrive` followed by a `wait`. -/
inductive Instr where
  /-- `ld`: read `size` bytes from `addr` into the register `dst`. -/
  | ld (dst addr size : ℕ) (sem : PTX.Sem) (scope : PTX.Scope)
  /-- `st`: write `size` bytes of `src` (padded with `0`) to `addr`. -/
  | st (addr size : ℕ) (src : Src) (sem : PTX.Sem) (scope : PTX.Scope)
  /-- The arrive of the CTA barrier `id`. -/
  | arrive (id : ℕ)
  /-- The wait of the CTA barrier `id`. -/
  | wait (id : ℕ)
  /-- A fence. -/
  | fence (sem : PTX.Sem) (scope : PTX.Scope)
  deriving DecidableEq, Repr

/-- A program of the fragment, a litmus program: the instructions of each thread, each thread's
GPU, cluster, CTA and thread number, the initial value of each byte, the number of bytes of
memory, and the memory kind of each byte (device memory unless the program says otherwise). -/
structure Litmus where
  /-- The instructions of each thread, thread `t` at index `t`. -/
  threads : List (List Instr)
  /-- The GPU, cluster, CTA and thread number of each thread. -/
  pos : ℕ → ℕ × ℕ × ℕ × ℕ
  /-- The initial value of each byte. -/
  init : ℕ → UInt8
  /-- The number of bytes of memory. -/
  bytes : ℕ
  /-- The memory kind of each byte (B339): device memory unless the program places the byte
  elsewhere, for instance in group-local memory (`MemKind.groupLocal`). An access is labelled with
  the kind of its first byte (`evLabel`), so an access over bytes of two kinds labels its other
  bytes with a kind not theirs. The semantics, `Litmus.Supported` and `Cands`
  admit such mixed spans; `Litmus.OneKind` (GPUCore/Frag.lean) says a program has none, and only
  the theorems that take it read a label's kind as a byte's (`posLabel_mem`).
  What a kind means is each instance contract's (`GPUCore.PTX95`, `GPUCore.AMD`). -/
  space : ℕ → MemKind := fun _ => .device

/-- The instructions of the thread `a` of `P`, none past the last thread. -/
def Litmus.instrs (P : Litmus) (a : ℕ) : List Instr := P.threads.getD a []

/-- A memory access of the fragment: a read or a write of `size` bytes from `addr`, its
qualifier and scope, the bytes it writes (`data`, a write's), and its thread's instruction
position `pc`. -/
structure Acc where
  /-- Whether it writes (else it reads). -/
  write : Bool
  /-- The first byte. -/
  addr : ℕ
  /-- The number of bytes. -/
  size : ℕ
  /-- The memory-order qualifier. -/
  sem : PTX.Sem
  /-- The scope. -/
  scope : PTX.Scope
  /-- The bytes a write stores, `size` of them. -/
  data : List UInt8
  /-- The instruction position. -/
  pc : ℕ
  deriving DecidableEq

/-- The bytes a read reads: `[addr, addr + size)`; none for a write. -/
def Acc.readSet (x : Acc) : Set ℕ := {ℓ | x.write = false ∧ x.addr ≤ ℓ ∧ ℓ < x.addr + x.size}

/-- The byte a write stores at `ℓ`, `none` outside `[addr, addr + size)` and for a read. -/
def Acc.writeAt (x : Acc) (ℓ : ℕ) : Option UInt8 :=
  if x.write = true ∧ x.addr ≤ ℓ ∧ ℓ < x.addr + x.size then x.data[ℓ - x.addr]? else none

/-- The bytes a read gets when each byte `ℓ` holds `v ℓ`, in order; none for a write. -/
def Acc.readList (x : Acc) (v : ℕ → UInt8) : List UInt8 :=
  if x.write then [] else (List.range x.size).map fun i => v (x.addr + i)

/-- The bytes the reads of `as` get when each byte `ℓ` holds `v ℓ`, in order. -/
def readAll : List Acc → (ℕ → UInt8) → List UInt8
  | [], _ => []
  | x :: as, v => x.readList v ++ readAll as v

/-- The bytes the reads of `as` get depend only on the bytes they read (for all accesses and
values). -/
theorem readAll_congr : ∀ (as : List Acc) (v v' : ℕ → UInt8),
    (∀ ℓ, (∃ x ∈ as, ℓ ∈ x.readSet) → v ℓ = v' ℓ) → readAll as v = readAll as v'
  | [], _, _, _ => rfl
  | x :: as, v, v', h => by
    have h1 : x.readList v = x.readList v' := by
      unfold Acc.readList
      cases hw : x.write
      · refine List.map_congr_left fun i hi => h _ ⟨x, List.mem_cons.mpr (.inl rfl), ?_⟩
        exact ⟨hw, Nat.le_add_right _ _, Nat.add_lt_add_left (List.mem_range.mp hi) _⟩
      · rfl
    have h2 := readAll_congr as v v' fun ℓ ⟨y, hy, hl⟩ => h ℓ ⟨y, List.mem_cons_of_mem _ hy, hl⟩
    simp only [readAll, h1, h2]

/-- The fragment's vocabulary: an agent per thread (its index), the PTX scopes, a byte per
location with `UInt8` values, the accesses `Acc`, fences by qualifier and scope, a barrier and
its phase per synchronization object, and the bytes read as a reply; nothing else. -/
abbrev V : Vocab where
  Agent := ℕ
  Scope := PTX.Scope
  ScopeId := Unit
  scopeOf _ _ _ := none
  incl := .exact
  Path := Unit
  Alloc := Unit
  memKind _ := .device
  translate _ _ := ∅
  Instr := Instr
  granule _ _ _ := 1
  Access := Acc
  Loc := ℕ
  Val := UInt8
  reads := Acc.readSet
  writes := Acc.writeAt
  FenceReq := PTX.Sem × PTX.Scope
  Domain := Unit
  SyncObj := ℕ × ℕ
  CollRole := Bool
  Participation := Unit
  JobReq := Unit
  JobId := Unit
  Resource := Unit
  OpKey := Unit
  Word := Unit
  LaunchEdge := Unit
  Reply := List UInt8
  readReply as v := some (readAll as v)
  readReply_congr as v v' h := congrArg some (readAll_congr as v v' h)
  SyncInst := Unit
  JobFail := Unit
  Payload := Unit

/-- The register file `regs` with `r` set to `v`. -/
def setReg (regs : ℕ → List UInt8) (r : ℕ) (v : List UInt8) : ℕ → List UInt8 :=
  fun r' => if r' = r then v else regs r'

/-- The registers of the thread `a` once the reply `y` to the instruction before `pc` is read:
`y`'s bytes in the destination of a load, unchanged otherwise. -/
def absorb (P : Litmus) (a pc : ℕ) (regs : ℕ → List UInt8) (y : Option (List UInt8)) :
    ℕ → List UInt8 :=
  match pc with
  | 0 => regs
  | pc + 1 =>
    match (P.instrs a)[pc]? with
    | some (.ld dst _ _ _ _) => setReg regs dst (y.getD [])
    | _ => regs

/-- The `size` bytes a store writes from the bytes `bs`: the first `size`, padded with `0`. -/
def padTo (size : ℕ) (bs : List UInt8) : List UInt8 := (List.range size).map fun i => bs.getD i 0

/-- The phase of the barrier `id` at the instruction position `pc` of the instructions `is`: the
number of arrives at `id` before `pc`. -/
def arrivePhase (is : List Instr) (id pc : ℕ) : ℕ := ((is.take pc).filter (· == .arrive id)).length

/-- The phase of a wait on the barrier `id` at the instruction position `pc` of the instructions
`is`: the phase of the thread's last arrive at `id` before `pc`, one less than the
number of arrives at `id` before `pc`, so that a `bar.sync` (an arrive followed by a wait) waits on
the phase it arrived at. A reading: a wait with no arrive at `id` before it
waits on the phase `0`. -/
def waitedPhase (is : List Instr) (id pc : ℕ) : ℕ := arrivePhase is id pc - 1

/-- The barrier operations of one thread's instructions are matched pairs, read
with the barriers `o` arrived at and not yet waited on: an arrive at a barrier `b` not in `o`
opens it, a wait at a `b` in `o` closes it, any other instruction leaves `o`; an arrive at an open
barrier or a wait at a closed one is refused. A thread may end with a barrier open (an arrive with
no wait). -/
def pairedFrom : List Instr → List ℕ → Bool
  | [], _ => true
  | .arrive b :: is, o => !(o.contains b) && pairedFrom is (b :: o)
  | .wait b :: is, o => o.contains b && pairedFrom is (o.erase b)
  | _ :: is, o => pairedFrom is o

/-- `P`'s barrier operations are matched pairs: in every thread, each wait at a
barrier follows an arrive of that thread at it with no other wait at it between them, and no
thread arrives twice at a barrier without waiting between (`pairedFrom`). The phases of the
fragment (`arrivePhase`, `waitedPhase`) are read for such programs: a wait waits on the phase its
thread arrived at last. `[wait b, arrive b]` and `[arrive b, wait b, wait b]` are not paired
(GPUCoreTest/Frag.lean's `m1_not_paired`). -/
def Litmus.Paired (P : Litmus) : Prop := ∀ t ∈ P.threads, pairedFrom t [] = true

/-- `Litmus.Paired` is decidable. -/
instance (P : Litmus) : Decidable P.Paired :=
  inferInstanceAs (Decidable (∀ t ∈ P.threads, pairedFrom t [] = true))

/-- The label of an event of a run of `P`: an access's kind, qualifier, scope, first byte, number
of bytes and memory kind, that of its first byte (`P.space`, B339); a fence's qualifier and scope;
a barrier event's barrier and phase (CTA scope); an exit; each with the thread's number and its
CTA, cluster and GPU (`P.pos`), the generic proxy (none named) and view `0`, and device memory but
at an access. A fault, a kill and any other request read as an exit (a complete run has none).
The memory kind is that of every byte of the access only when the access does not span bytes of
two kinds: the semantics runs mixed spans, labelled with the first byte's kind,
and `Litmus.Supported` admits them; only `Litmus.OneKind` (GPUCore/Frag.lean), the premise of
`posLabel_mem`, excludes them. -/
def evLabel (P : Litmus) : Event V → PTX.Label
  | .step a r _ =>
    let p := P.pos a
    let base : PTX.Label :=
      { kind := .exit, sem := .weak, scope := .cta, thread := p.2.2.2, cta := p.2.2.1,
        cluster := p.2.1, gpu := p.1, proxy := none, addr := 0, size := 0, bar := 0, phase := 0,
        mem := .device }
    match r with
    | .access [x] =>
      { base with
        kind := (if x.write then .write else .read), sem := x.sem, scope := x.scope,
        addr := x.addr, size := x.size, mem := P.space x.addr }
    | .fence (s, sc) => { base with kind := .fence, sem := s, scope := sc }
    | .coll (id, ph) w _ =>
      { base with kind := (if w then .barWait else .barArrive), bar := id, phase := ph }
    | _ => base
  | _ =>
    { kind := .exit, sem := .weak, scope := .cta, thread := 0, cta := 0, cluster := 0, gpu := 0,
      proxy := none, addr := 0, size := 0, bar := 0, phase := 0, mem := .device }

/-- The register a load event writes, read off the program: the destination of the load at the
event's position. -/
def loadDst (P : Litmus) : Event V → Option ℕ
  | .step a (.access [x]) _ =>
    match (P.instrs a)[x.pc]? with
    | some (.ld dst _ _ _ _) => some dst
    | _ => none
  | _ => none

/-- The register a store event's bytes come from, read off the program: the source register of the
store at the event's position. -/
def storeSrc (P : Litmus) : Event V → Option ℕ
  | .step a (.access [x]) _ =>
    match (P.instrs a)[x.pc]? with
    | some (.st _ _ (.reg r) _ _) => some r
    | _ => none
  | _ => none

/-- The data dependency of a run's events in program order `po`: a load `w` before a store `e`
whose bytes come from the register `w` writes, with no load of that register between them. -/
def dataDep (P : Litmus) {E : Type} (ev : E → Event V) (po : E → E → Prop) (w e : E) : Prop :=
  po w e ∧ ∃ r, loadDst P (ev w) = some r ∧ storeSrc P (ev e) = some r ∧
    ∀ m, po w m → po m e → loadDst P (ev m) ≠ some r

/-- The instruction positions of `P`: a thread of `P` and a position in its instructions, the
position past the last being its exit. -/
abbrev InstrPos (P : Litmus) : Type :=
  {p : ℕ × ℕ // p.1 < P.threads.length ∧ p.2 ≤ (P.instrs p.1).length}

/-- **A step that stores at `ℓ` is labelled a write of `ℓ`** (for every program, thread, request
of at most one access, reply, byte and value). -/
theorem writes_label {P : Litmus} {a : ℕ} {r : Request V} {y : Option (List UInt8)} {ℓ : ℕ}
    {v : UInt8} (hr : ∀ as, r = .access as → ∃ x, as = [x])
    (h : (Event.step a r y : Event V).Writes ℓ v) :
    (evLabel P (.step a r y)).IsWrite ∧ (evLabel P (.step a r y)).Byte ℓ := by
  cases r with
  | access as =>
    obtain ⟨x, rfl⟩ := hr as rfl
    obtain ⟨x', hx', hw⟩ := h
    rw [List.mem_singleton.mp hx'] at hw
    change (if x.write = true ∧ x.addr ≤ ℓ ∧ ℓ < x.addr + x.size then x.data[ℓ - x.addr]?
      else none) = some v at hw
    split at hw
    next hc =>
      obtain ⟨hw1, h1, h2⟩ := hc
      have hk : (evLabel P (.step a (.access [x]) y)).kind = .write := by simp [evLabel, hw1]
      exact ⟨.inl hk, .inr (.inl hk), h1, h2⟩
    next => exact nomatch hw
  | _ => exact False.elim h

/-- **A step that reads `ℓ` is labelled a read of `ℓ`** (for every program, thread, request of at
most one access, reply and byte). -/
theorem reads_label {P : Litmus} {a : ℕ} {r : Request V} {y : Option (List UInt8)} {ℓ : ℕ}
    (hr : ∀ as, r = .access as → ∃ x, as = [x]) (h : (Event.step a r y : Event V).Reads ℓ) :
    (evLabel P (.step a r y)).IsRead ∧ (evLabel P (.step a r y)).Byte ℓ := by
  cases r with
  | access as =>
    obtain ⟨x, rfl⟩ := hr as rfl
    obtain ⟨x', hx', hm⟩ := h
    rw [List.mem_singleton.mp hx'] at hm
    obtain ⟨hw1, h1, h2⟩ : x.write = false ∧ x.addr ≤ ℓ ∧ ℓ < x.addr + x.size := hm
    have hk : (evLabel P (.step a (.access [x]) y)).kind = .read := by simp [evLabel, hw1]
    exact ⟨.inl hk, .inl (.inl hk), h1, h2⟩
  | _ => exact False.elim h

/-- The last position before `j` of a load into the register `r` among the instructions `is`. -/
def lastLoad (is : List Instr) (r : ℕ) : ℕ → Option ℕ
  | 0 => none
  | j + 1 =>
    match is[j]? with
    | some (.ld dst _ _ _ _) => if dst = r then some j else lastLoad is r j
    | _ => lastLoad is r j

/-- **The last load into a register is a load into it, before the position** (for every list of
instructions, register and position). -/
theorem lastLoad_spec {is : List Instr} {r : ℕ} : ∀ {n m : ℕ}, lastLoad is r n = some m →
    m < n ∧ ∃ addr size s sc, is[m]? = some (.ld r addr size s sc)
  | 0, _, h => by simp [lastLoad] at h
  | n + 1, m, h => by
    have ih : lastLoad is r n = some m →
        m < n + 1 ∧ ∃ addr size s sc, is[m]? = some (.ld r addr size s sc) := fun h' =>
      ⟨Nat.lt_succ_of_lt (lastLoad_spec h').1, (lastLoad_spec h').2⟩
    unfold lastLoad at h
    split at h
    next dst addr size s sc hi =>
      split at h
      next hd =>
        subst hd
        obtain rfl : n = m := Option.some.inj h
        exact ⟨Nat.lt_succ_self _, addr, size, s, sc, hi⟩
      next => exact ih h
    next => exact ih h

/-- The value that following `nxt` from `s` reaches within `n` steps, if any: `nxt` gives the
next point or a value. -/
def chase {S C : Type} (nxt : S → S ⊕ C) : ℕ → S → Option C
  | 0, _ => none
  | n + 1, s =>
    match nxt s with
    | .inr c => some c
    | .inl s' => chase nxt n s'

/-- **A value reached within `n` steps is reached within `n + 1`** (for every step function). -/
theorem chase_succ {S C : Type} {nxt : S → S ⊕ C} : ∀ {n : ℕ} {s : S} {c : C},
    chase nxt n s = some c → chase nxt (n + 1) s = some c
  | 0, _, _, h => by simp [chase] at h
  | n + 1, s, c, h => by
    unfold chase at h ⊢
    split at h
    next => exact h
    next => exact chase_succ h

/-- **`chase` reaches one value** (for every step function, point and pair of bounds). -/
theorem chase_unique {S C : Type} {nxt : S → S ⊕ C} {n m : ℕ} {s : S} {c c' : C}
    (h : chase nxt n s = some c) (h' : chase nxt m s = some c') : c = c' := by
  have up : ∀ {k k' : ℕ} {c₀ : C}, chase nxt k s = some c₀ → k ≤ k' → chase nxt k' s = some c₀ := by
    intro k k' c₀ hk hle
    induction hle with
    | refl => exact hk
    | step _ ih => exact chase_succ ih
  exact Option.some.inj ((up h (le_max_left n m)).symm.trans (up h' (le_max_right n m)))

open Classical in
/-- The value that following `nxt` from `s` reaches, `d` when it reaches none (a cycle). -/
noncomputable def reach {S C : Type} (nxt : S → S ⊕ C) (d : C) (s : S) : C :=
  if h : ∃ c n, chase nxt n s = some c then Classical.choose h else d

/-- **`reach` is the value `chase` reaches** (for every step function, default and point). -/
theorem reach_eq {S C : Type} {nxt : S → S ⊕ C} {d : C} {s : S} {c : C} {n : ℕ}
    (h : chase nxt n s = some c) : reach nxt d s = c := by
  unfold reach
  split
  next he =>
    obtain ⟨m, hm⟩ := Classical.choose_spec he
    exact chase_unique hm h
  next he => exact absurd ⟨c, n, h⟩ he

/-- A point's value or a value: `f s` at the point `s`, `c` at the value `c`. -/
def sumVal {S C : Type} (f : S → C) : S ⊕ C → C
  | .inl s => f s
  | .inr c => c

/-- **`reach` is a fixpoint of `nxt`** (for every step function, default and point): its value at
`s` is its value at `nxt s` when that is a point, and `nxt s` when that is a value. -/
theorem reach_step {S C : Type} {nxt : S → S ⊕ C} {d : C} (s : S) :
    reach nxt d s = sumVal (reach nxt d) (nxt s) := by
  cases h : nxt s with
  | inr c =>
    show reach nxt d s = c
    exact reach_eq (n := 1) (by unfold chase; simp only [h])
  | inl s' =>
    show reach nxt d s = reach nxt d s'
    by_cases he : ∃ c n, chase nxt n s' = some c
    · obtain ⟨c, n, hc⟩ := he
      have h1 : chase nxt (n + 1) s = some c := by unfold chase; rw [h]; exact hc
      rw [reach_eq h1, reach_eq hc]
    · have he' : ¬ ∃ c n, chase nxt n s = some c := by
        rintro ⟨c, n, hc⟩
        cases n with
        | zero => simp [chase] at hc
        | succ n => unfold chase at hc; rw [h] at hc; exact he ⟨c, n, hc⟩
      unfold reach
      simp only [he, he', ↓reduceDIte]

/-- The event of `X` at the instruction position `(a, j)` of `P` under `pos`, if it is one. -/
noncomputable def evAt {P : Litmus} {X : PTX.Cand} (pos : X.E ≃ InstrPos P) (a j : ℕ) :
    Option X.E :=
  if h : a < P.threads.length ∧ j ≤ (P.instrs a).length then some (pos.symm ⟨(a, j), h⟩) else none

/-- **The event at an event's position is the event** (for every program, candidate and
equivalence of its events with the positions). -/
theorem evAt_pos {P : Litmus} {X : PTX.Cand} (pos : X.E ≃ InstrPos P) (e : X.E) :
    evAt pos (pos e).1.1 (pos e).1.2 = some e := by
  unfold evAt
  split
  next => exact congrArg some (pos.symm_apply_apply e)
  next hn => exact absurd (pos e).2 hn

open Classical in
/-- The source of the byte `ℓ` of the event `e` of `X`: a write `e` reads `ℓ` from, if any. -/
noncomputable def src (X : PTX.Cand) (e : X.E) (ℓ : ℕ) : Option X.E :=
  if h : ∃ w, X.rf w e ℓ then some (Classical.choose h) else none

/-- **A read with a source at a byte has `src`'s source** (for every candidate, event and
byte). -/
theorem src_some {X : PTX.Cand} {e : X.E} {ℓ : ℕ} (h : ∃ w, X.rf w e ℓ) :
    src X e ℓ = some (Classical.choose h) := by
  unfold src
  split
  next => rfl
  next hn => exact absurd h hn

/-- **A read with no source at a byte has no `src`** (for every candidate, event and byte). -/
theorem src_none {X : PTX.Cand} {e : X.E} {ℓ : ℕ} (h : ¬ ∃ w, X.rf w e ℓ) : src X e ℓ = none := by
  unfold src
  split
  next h' => exact absurd h' h
  next => rfl

/-- The byte the store at the position `jw` of the thread `b` of `P` writes at `ℓ`, as a step of
the chase: an immediate's byte, `0` past a register's bytes or from an unloaded register, or the
byte `addr' + (ℓ - addr)` that the register's last load read, at that load's position. -/
def storeVal (P : Litmus) (b jw ℓ : ℕ) : (ℕ × ℕ × ℕ) ⊕ UInt8 :=
  match (P.instrs b)[jw]? with
  | some (.st addr _ (.imm bs) _ _) => .inr (bs.getD (ℓ - addr) 0)
  | some (.st addr _ (.reg r) _ _) =>
    match lastLoad (P.instrs b) r jw with
    | some m =>
      match (P.instrs b)[m]? with
      | some (.ld _ addr' size' _ _) =>
        if ℓ - addr < size' then .inl (b, m, addr' + (ℓ - addr)) else .inr 0
      | _ => .inr 0
    | none => .inr 0
  | _ => .inr 0

/-- The chase of the byte `ℓ` read at the position `(a, j)` of `P` in the candidate `X`: its
initial value when it has no source, else its source's byte (`storeVal`). -/
noncomputable def nxt (P : Litmus) {X : PTX.Cand} (pos : X.E ≃ InstrPos P) (q : ℕ × ℕ × ℕ) :
    (ℕ × ℕ × ℕ) ⊕ UInt8 :=
  match evAt pos q.1 q.2.1 with
  | none => .inr 0
  | some e =>
    match src X e q.2.2 with
    | none => .inr (P.init q.2.2)
    | some w => storeVal P (pos w).1.1 (pos w).1.2 q.2.2

/-- **The chase steps from a read to its source's store** (for every program, candidate,
equivalence, event, source and byte). -/
theorem nxt_src {P : Litmus} {X : PTX.Cand} (pos : X.E ≃ InstrPos P) {e w : X.E} {ℓ : ℕ}
    (h : src X e ℓ = some w) :
    nxt P pos ((pos e).1.1, (pos e).1.2, ℓ) = storeVal P (pos w).1.1 (pos w).1.2 ℓ := by
  simp only [nxt, evAt_pos, h]

/-- **The chase ends at the initial value of a byte with no source** (for every program,
candidate, equivalence, event and byte). -/
theorem nxt_init {P : Litmus} {X : PTX.Cand} (pos : X.E ≃ InstrPos P) {e : X.E} {ℓ : ℕ}
    (h : src X e ℓ = none) : nxt P pos ((pos e).1.1, (pos e).1.2, ℓ) = .inr (P.init ℓ) := by
  simp only [nxt, evAt_pos, h]

/-- The value of the byte `ℓ` read at the position `(a, j)`: where the chase from it ends, `0` on
a cycle (bytes copied around a cycle of loads and stores of registers, which any value solves). -/
noncomputable def runByte (P : Litmus) {X : PTX.Cand} (pos : X.E ≃ InstrPos P) (a j ℓ : ℕ) :
    UInt8 :=
  reach (nxt P pos) 0 (a, j, ℓ)

/-- The number of steps of the thread `a` of `P`: its instructions and its exit; none past the
last thread. -/
def runLen (P : Litmus) (a : ℕ) : ℕ := if a < P.threads.length then (P.instrs a).length + 1 else 0

/-- **A thread's instructions are among the program's** (for every program and thread). -/
theorem instrs_mem {P : Litmus} {a : ℕ} (ha : a < P.threads.length) : P.instrs a ∈ P.threads := by
  unfold Litmus.instrs
  rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem ha, Option.getD_some]
  exact List.getElem_mem ha

/-- **A thread's length is at most the program's total length** (for every list of threads). -/
theorem length_le_sum {x : List Instr} :
    ∀ {l : List (List Instr)}, x ∈ l → x.length ≤ (l.map List.length).sum
  | [], h => by simp at h
  | y :: l, h => by
    rw [List.map_cons, List.sum_cons]
    rcases List.mem_cons.mp h with rfl | h
    · exact Nat.le_add_right _ _
    · exact (length_le_sum h).trans (Nat.le_add_left _ _)

/-- **A program has finitely many positions** (for every program). -/
theorem pos_finite (P : Litmus) : Finite (InstrPos P) :=
  Finite.of_injective (β := Fin P.threads.length × Fin ((P.threads.map List.length).sum + 1))
    (fun p => (⟨p.1.1, p.2.1⟩,
      ⟨p.1.2, Nat.lt_succ_of_le (le_trans p.2.2 (length_le_sum (instrs_mem p.2.1)))⟩))
    fun _ _ h =>
      Subtype.ext (Prod.ext (congrArg (fun x : Fin _ × Fin _ => x.1.val) h)
        (congrArg (fun x : Fin _ × Fin _ => x.2.val) h))

/-- **A thread of `P` has its instructions and exit as steps** (for every program). -/
theorem runLen_of_lt {P : Litmus} {a : ℕ} (ha : a < P.threads.length) :
    runLen P a = (P.instrs a).length + 1 := by
  simp [runLen, ha]

/-- A step of one access stores what its access stores (for every thread, access, reply, byte
and value). -/
theorem writes_one {a : ℕ} {x : Acc} {y : Option (List UInt8)} {ℓ : ℕ} {v : UInt8} :
    (Event.step a (.access [x]) y : Event V).Writes ℓ v ↔ x.writeAt ℓ = some v := by
  simp [Event.Writes]

/-- A step of one access reads what its access reads (for every thread, access, reply and
byte). -/
theorem reads_one {a : ℕ} {x : Acc} {y : Option (List UInt8)} {ℓ : ℕ} :
    (Event.step a (.access [x]) y : Event V).Reads ℓ ↔ ℓ ∈ x.readSet := by
  simp [Event.Reads]

/-- **A store writes its bytes' byte** (for every store access and byte it writes). -/
theorem writeAt_store {addr size : ℕ} {s : PTX.Sem} {sc : PTX.Scope} {bs : List UInt8}
    {jw ℓ : ℕ} (h1 : addr ≤ ℓ) (h2 : ℓ < addr + size) :
    (⟨true, addr, size, s, sc, padTo size bs, jw⟩ : Acc).writeAt ℓ =
      some (bs.getD (ℓ - addr) 0) := by
  have h3 : ℓ - addr < size := by omega
  simp [Acc.writeAt, padTo, h1, h2, h3]

/-- **The bytes of a mapped range** (for every length, index and function). -/
theorem getD_range_map (n i : ℕ) (f : ℕ → UInt8) :
    ((List.range n).map f).getD i 0 = if i < n then f i else 0 := by
  by_cases h : i < n <;> simp [List.getD_eq_getElem?_getD, h]

section

open PTX

/-- Every label of a run's event has the view `0` (for every program and event). -/
theorem evLabel_view (P : Litmus) (ev : Event V) : (evLabel P ev).view = 0 := by
  unfold evLabel; split
  · split <;> rfl
  · rfl

/-- Every label of a run's event acts in the generic proxy (for every program and event). -/
theorem evLabel_generic (P : Litmus) (ev : Event V) : (evLabel P ev).Generic := by
  refine .inl ?_
  unfold evLabel; split
  · split <;> rfl
  · rfl

/-- The instruction is a `fence.sc`. -/
def Instr.scFence : Instr → Bool
  | .fence .sc _ => true
  | _ => false

/-- No instruction of `P` is a `fence.sc` (`Instr.scFence`). -/
def Litmus.NoFenceSC (P : Litmus) : Prop := ∀ t ∈ P.threads, ∀ i ∈ t, i.scFence = false

/-- `Litmus.NoFenceSC` is decidable. -/
instance (P : Litmus) : Decidable P.NoFenceSC :=
  inferInstanceAs (Decidable (∀ t ∈ P.threads, ∀ i ∈ t, i.scFence = false))

end

end GPUCore.Frag
