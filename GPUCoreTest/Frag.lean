module

public import GPUCore.Frag
public import GPUCore.PTXSpace

/-!
# The candidates of a PTX fragment's programs

Tests of GPUCore/Frag.lean at two programs, and at the programs of audit 173's and audit 174's
findings.

Load buffering (`t0`: read the byte 0, then write 1 to the byte 1; `t1`: read the byte 1, then
write 1 to the byte 0; all relaxed, GPU scope) as a fragment program `lbP`, in bounds
(`lbP_inBounds`), and its weak candidate `lbX`, in which each read reads the other thread's write,
in `Cands lbP lbL` (`lb_cands`), so a candidate of `ptxProg lbP`, with its crosswise reads-from
(`lb_rf`) and program order (`lb_po`); and the weak run `lbRun`, a run of `lbP` (`Follows`:
`lb_follows`; `ReadsFrom` at `lbRf`: `lb_readsFrom`; finite and complete), whose candidate with no
Fence-SC order is isomorphic to `lbX` (`lbIso`), so `lb_generated`. `cands_iff` holds at `lbX` both
ways (`lb_cands_iff`: from `lbRun` back to `Cands`, and from `lb_cands` to a run), and
`ptx95_covers` and `amd_covers` give a run isomorphic to `lbX` that is allowed, at any allowed or
AMD-consistent `lbX` (`lb_ptx95`, `lb_amd`).

Message passing (`t0`: write 1 to the data byte 0, relaxed, then 1 to the flag byte 1, release;
`t1`: read the flag, acquire, then the data, relaxed) as `mpP`, in bounds (`mpP_inBounds`), and
its stale candidate `mpX`, in which `t1` reads the flag from `t0`'s write and the data from the
initial memory, in `Cands mpP lbL` (`mp_cands`), so the candidate of a run of `mpP`
(`mp_generated`, by `cands_iff`).

Audit 173's findings:
* H1, coherence between writes that share no byte: `h1P` writes A = [0,1), B = [0,2) and C = [1,2)
  in one thread. Its sequentially consistent trace `h1T` is in `Cands h1P oneL` (`h1_cands`), has
  `A co C` with `A` and `C` sharing no byte, and is allowed at every `o` (`h1_allowed`), so
  `ptx95_covers` applies to it with no premise left (`h1_covers`).
* H2, the phase of a `bar.sync` wait: in `h2P` two threads each arrive and wait twice at the
  barrier 0; at any candidate in `Cands h2P lbL`, `BarSW` (`h2_rounds`) and `HsaBarPart`
  (`h2_amd`) relate exactly each round's arrives to the same round's waits.
* H3, faults: `h3P` loads one byte at the address 1 of a one-byte memory. It has no candidate
  (`h3_no_cands`) and no run (`h3_no_run`).
* H4, placement: `h4P` places its two threads at one position. Each is in the grid
  (`h4_inGrid`), and it has no candidate (`h4_no_cands`).
* M1, a forbidden candidate: in `fbP` one thread writes 1 to the byte 0 and then reads it from the
  initial memory (`fbX`, in `Cands fbP oneL`: `fb_cands`). `fbX` is neither allowed at any `o`
  (`fb_not_allowed`) nor AMD-consistent (`fb_not_amd`), and so is every run isomorphic to it, of
  which there is one (`fb_forbidden`).
* M1, a register-sourced store: in `cpP` thread 0 copies the byte 0 to the byte 1 through a
  register while thread 1 writes 5 to the byte 0. Its candidate `cpX`, in which the load reads the
  byte 0 from `t1`'s store and the store depends on the load, is in `Cands cpP lbL` (`cp_cands`)
  and is the candidate of a run (`cp_generated`).

Audit 174's findings:
* H1, placement covers the launch: `Litmus.Placed` now also asks that the program list every
  thread of the launch. `h1P` (one thread) is placed at the one-thread launch `oneL`
  (`h1P_placed`) and not at the two-thread `lbL` (`h1P_not_placed`); every candidate covers the
  launch's threads (`cands_coversThreads`, from `Cands.covers`).
* H2, termination: `Terminates` (every event reached by the barrier-preserving replay). The
  crossed program `crP` (`t0` arrives and waits at 0, then 1; `t1` at 1, then 0) has no
  terminating candidate at `lbL` (`cr_not_terminates`); every candidate of the matched `mtP` (both
  at 0, then 1) at `lbL` terminates (`mt_terminates`). `cands_iff`, `ptx95_covers` and
  `amd_covers` speak of
  candidates that may hang.
* H3 and M1, `ptxProg` takes `Litmus.Supported` (in bounds and paired): `h3P` (out of bounds) is
  not supported (`h3_unsupported`), nor are `[wait 0, arrive 0]` and `[arrive 0, wait 0, wait 0]`
  (`m1_not_paired`, `m1_unsupported`, both in bounds); `lbP`, `h1P`, `h2P`, `crP` and `mtP` are.
* M3, an AMD-consistent candidate with no consistency premise: `h1T` (`h1_amd`), so `amd_covers`
  applies to it with no premise left (`h1_amd_covers`).
* M4, the bytes of the byte copy: in one run of `cpP` whose candidate is isomorphic to `cpX`, the
  load replies `[5]` and the register-sourced store writes 5 at the byte 1 (`cp_values`, from
  `cp_byte`).
-/

@[expose] public section

namespace GPUCore.Frag.Test

open GPUCore

/-- Load buffering: `t0` reads the byte 0 into the register 0 and then writes 1 to the byte 1;
`t1` reads the byte 1 into the register 0 and then writes 1 to the byte 0; all relaxed at GPU
scope; two threads of one CTA; two bytes, both starting at 0. -/
def lbP : Litmus where
  threads :=
    [[.ld 0 0 1 .relaxed .gpu, .st 1 1 (.imm [1]) .relaxed .gpu],
      [.ld 0 1 1 .relaxed .gpu, .st 0 1 (.imm [1]) .relaxed .gpu]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 2

/-- **`lbP` is in bounds**: each access reads or writes one byte of its two. -/
theorem lbP_inBounds : lbP.InBounds := by decide

/-- A launch of one CTA of two threads at the device 0. -/
def lbL : Launch :=
  { device := 0, grid := Dim3.one, block := ⟨2, 1, 1⟩, cooperative := false, domain := 0,
    partition := .device, resources := ⟨0, 0, 0⟩, wave := 32, amd := none, stream := 0,
    deps := [] }

/-- **`lbP` is placed at `lbL`**: its threads 0 and 1 are the launch's, of its CTA 0, and the
launch has no other thread. -/
theorem lbP_placed : lbP.Placed lbL := by decide

/-- **`lbP` is in the supported domain** (`Litmus.Supported`: in bounds, and no barrier). -/
theorem lbP_supported : lbP.Supported := by decide

/-- A launch of one CTA of one thread at the device 0, for the one-thread programs (`lbL` launches two threads, so a one-thread program is not placed at it). -/
def oneL : Launch :=
  { device := 0, grid := Dim3.one, block := ⟨1, 1, 1⟩, cooperative := false, domain := 0,
    partition := .device, resources := ⟨0, 0, 0⟩, wave := 32, amd := none, stream := 0,
    deps := [] }

/-- `t0`'s read. -/
def e00 : InstrPos lbP := ⟨(0, 0), by decide⟩
/-- `t0`'s write. -/
def e01 : InstrPos lbP := ⟨(0, 1), by decide⟩
/-- `t1`'s read. -/
def e10 : InstrPos lbP := ⟨(1, 0), by decide⟩
/-- `t1`'s write. -/
def e11 : InstrPos lbP := ⟨(1, 1), by decide⟩

/-- The reads-from of load buffering's weak candidate: `t0`'s read takes the byte 0 from `t1`'s
write, and `t1`'s read the byte 1 from `t0`'s write. -/
def lbRf (w e : InstrPos lbP) (ℓ : ℕ) : Prop :=
  (w.1 = (1, 1) ∧ e.1 = (0, 0) ∧ ℓ = 0) ∨ (w.1 = (0, 1) ∧ e.1 = (1, 0) ∧ ℓ = 1)

/-- Load buffering's weak candidate: `lbP`'s positions labelled by `posLabel`, program order by
position within a thread, the reads-from `lbRf`, and no coherence, Fence-SC order or
dependency. -/
def lbX : PTX.Cand where
  E := InstrPos lbP
  lab := posLabel lbP
  po e e' := e.1.1 = e'.1.1 ∧ e.1.2 < e'.1.2
  rf := lbRf
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No instruction of `lbP` is a store of a register's bytes. -/
theorem lb_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (lbP.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | _ | a <;> rcases i with _ | _ | i <;> simp [Litmus.instrs, lbP] at h

/-- **Load buffering's weak candidate is a candidate of `lbP`** (`Cands`, at `lbL`). -/
theorem lb_cands : Cands lbP lbL lbX := by
  refine ⟨lbP_placed, lbP_inBounds, Equiv.refl _, fun _ => rfl, fun _ _ => Iff.rfl, ?_, ?_, ?_, fun _ _ => Iff.rfl,
    fun _ _ => ⟨fun h => False.elim h, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      lb_noRegSt _ _ addr size r s sc h⟩⟩
  · rintro w e ℓ (⟨h1, h2, rfl⟩ | ⟨h1, h2, rfl⟩)
    · obtain rfl : w = e11 := Subtype.ext h1
      obtain rfl : e = e00 := Subtype.ext h2
      exact ⟨Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩, Or.inl rfl,
        ⟨Or.inl (Or.inl rfl), by decide, by decide⟩,
        fun h => absurd (congrArg (fun p : InstrPos lbP => p.1.1) h) (by decide),
        fun h => absurd h.1 (by decide)⟩
    · obtain rfl : w = e01 := Subtype.ext h1
      obtain rfl : e = e10 := Subtype.ext h2
      exact ⟨Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩, Or.inl rfl,
        ⟨Or.inl (Or.inl rfl), by decide, by decide⟩,
        fun h => absurd (congrArg (fun p : InstrPos lbP => p.1.1) h) (by decide),
        fun h => absurd h.1 (by decide)⟩
  · rintro w w' e ℓ (⟨h1, h2, -⟩ | ⟨h1, h2, -⟩) (⟨h1', h2', -⟩ | ⟨h1', h2', -⟩)
    · exact Subtype.ext (h1.trans h1'.symm)
    · exact absurd (h2.symm.trans h2') (by decide)
    · exact absurd (h2.symm.trans h2') (by decide)
    · exact Subtype.ext (h1.trans h1'.symm)
  · exact fun _ _ h => False.elim h

/-- **Load buffering's weak candidate is a candidate of `ptxProg lbP`**. -/
theorem lb_prog : (ptxProg lbP lbP_supported).cands lbL lbX := lb_cands

/-- The reads-from of `lbX` goes crosswise: `t1`'s write to `t0`'s read at the byte 0, `t0`'s write
to `t1`'s read at the byte 1. -/
theorem lb_rf : lbX.rf e11 e00 0 ∧ lbX.rf e01 e10 1 :=
  ⟨.inl ⟨rfl, rfl, rfl⟩, .inr ⟨rfl, rfl, rfl⟩⟩

/-- The program order of `lbX`: each thread's read before its write. -/
theorem lb_po : lbX.po e00 e01 ∧ lbX.po e10 e11 := ⟨⟨rfl, by decide⟩, ⟨rfl, by decide⟩⟩

/-! ## Load buffering's weak run -/

/-- The number of events of the thread `a` in load buffering's weak run: two instructions and the
exit for `t0` and `t1`, none for the other threads. -/
def lbK (a : ℕ) : ℕ := if a < 2 then 3 else 0

/-- The replies of the weak run, by thread and position: each read gets `[1]`, each write `[]`,
the exit none. -/
def lbY (_a i : ℕ) : Option (List UInt8) :=
  if i = 0 then some [1] else if i = 1 then some [] else none

/-- The reply the thread `a` holds before its step `n`: none before the first, else its step
`n - 1`'s. -/
def lbRep (a : ℕ) : ℕ → Option (List UInt8)
  | 0 => none
  | n + 1 => lbY a n

/-- The state of the thread `a` before its step `n`, by `sem`'s steps from its initial state with
the replies `lbRep` (unchanged at a fault, which the run has none of). -/
def lbSt (a : ℕ) : ℕ → sem.TState
  | 0 => sem.init lbP lbL a
  | n + 1 =>
    match sem.step lbP (lbSt a n) (lbRep a n) with
    | .ok (s, _) => s
    | .error _ => lbSt a n

/-- The request of the step `n` of the thread `a` (an exit at a fault, which the run has none
of). -/
def lbReq (a n : ℕ) : Request V :=
  match sem.step lbP (lbSt a n) (lbRep a n) with
  | .ok (_, r) => r
  | .error _ => .exit

/-- The events of the weak run: the position `(a, i)` is the step `i` of the thread `a`, with its
request and reply. -/
def lbEv (p : InstrPos lbP) : Event V := .step p.1.1 (lbReq p.1.1 p.1.2) (lbY p.1.1 p.1.2)

/-- The program order of the weak run: by position within a thread. -/
def lbPo (e e' : InstrPos lbP) : Prop := e.1.1 = e'.1.1 ∧ e.1.2 < e'.1.2

/-- Each step of `t0` and `t1` is a step of `sem`, not a fault. -/
theorem lb_ok : ∀ a < 2, ∀ n ≤ 2, ∃ s r, sem.step lbP (lbSt a n) (lbRep a n) = .ok (s, r) := by
  intro a ha n hn
  rcases a with _ | _ | a <;> rcases n with _ | _ | _ | n
  all_goals first | omega | exact ⟨_, _, rfl⟩

/-- A step that is not a fault goes to the next state with `lbReq`'s request. -/
theorem lb_step {a n : ℕ} (h : ∃ s r, sem.step lbP (lbSt a n) (lbRep a n) = .ok (s, r)) :
    sem.step lbP (lbSt a n) (lbRep a n) = .ok (lbSt a (n + 1), lbReq a n) := by
  obtain ⟨s, r, h⟩ := h
  simp only [lbSt, lbReq, h]

/-- The state of the thread `a` at the time `n`, frozen after its last step. -/
def lbSt' (a n : ℕ) : sem.TState := lbSt a (min n (lbK a))

/-- The reply the thread `a` holds at the time `n`, frozen after its last step. -/
def lbRep' (a n : ℕ) : Option (List UInt8) := lbRep a (min n (lbK a))

/-- The positions of `t0` and `t1` have at most two instructions before the exit. -/
theorem lb_len (a : ℕ) : (lbP.instrs a).length ≤ 2 := by
  rcases a with _ | _ | a <;> simp [Litmus.instrs, lbP]

/-- **Load buffering's weak run follows `sem`'s program `lbP`** (`Follows`, at the times `i` of
the positions `(a, i)`). -/
theorem lb_follows : Follows sem lbP lbL lbEv lbPo := by
  refine ⟨fun p => p.1.2, lbSt', lbRep', fun a => ?_, fun a n h => ?_, ⟨⟨?_, ?_⟩, ?_⟩, ?_, ?_, ?_,
    ?_⟩
  · rw [lbSt', lbRep', Nat.zero_min]
    exact ⟨rfl, rfl⟩
  · by_cases hn : n < lbK a
    · exfalso
      have ha : a < 2 := by unfold lbK at hn; split at hn <;> omega
      have h3 : n < 3 := by unfold lbK at hn; split at hn <;> omega
      have hl : n ≤ (lbP.instrs a).length := by
        rcases a with _ | _ | a
        · change n ≤ 2; omega
        · change n ≤ 2; omega
        · have ha' : (a : ℕ) + 1 + 1 < 2 := ha
          omega
      exact h ⟨(a, n), ha, hl⟩ rfl rfl
    · have h1 : min (n + 1) (lbK a) = lbK a := Nat.min_eq_right (by omega)
      have h2 : min n (lbK a) = lbK a := Nat.min_eq_right (by omega)
      rw [lbSt', lbSt', lbRep', lbRep', h1, h2]
      exact ⟨rfl, rfl⟩
  · rintro ⟨⟨a, i⟩, _⟩ ⟨⟨a', i'⟩, _⟩ b h h' ht
    have h1 : a = b := Option.some.inj h
    have h2 : a' = b := Option.some.inj h'
    have h3 : i = i' := ht
    subst h1 h2 h3
    rfl
  · intro k hk
    simp [lbEv] at hk
  · intro e e' b h h'
    exact ⟨fun hp => hp.2, fun hl => ⟨(Option.some.inj h).trans (Option.some.inj h').symm, hl⟩⟩
  · rintro ⟨⟨b, i⟩, hb, hi⟩ a r y he
    simp only [lbEv, Event.step.injEq] at he
    obtain ⟨rfl, rfl, rfl⟩ := he
    have hi2 : i ≤ 2 := le_trans hi (lb_len b)
    have hb2 : b < 2 := hb
    have hk : lbK b = 3 := by unfold lbK; split <;> omega
    simp only [lbSt', lbRep', hk, Nat.min_eq_left (by omega : i ≤ 3),
      Nat.min_eq_left (by omega : i + 1 ≤ 3)]
    exact ⟨lb_step (lb_ok b hb2 i hi2), rfl⟩
  · intro e a f h
    simp [lbEv] at h
  · intro e e' h
    exact ⟨e.1.1, rfl, congrArg some h.1.symm⟩
  · intro e e' h
    simp [lbEv] at h

/-- `t0`'s read of the byte 0. -/
def r00 : Acc := ⟨false, 0, 1, .relaxed, .gpu, [], 0⟩
/-- `t0`'s write of 1 to the byte 1. -/
def w01 : Acc := ⟨true, 1, 1, .relaxed, .gpu, [1], 1⟩
/-- `t1`'s read of the byte 1. -/
def r10 : Acc := ⟨false, 1, 1, .relaxed, .gpu, [], 0⟩
/-- `t1`'s write of 1 to the byte 0. -/
def w11 : Acc := ⟨true, 0, 1, .relaxed, .gpu, [1], 1⟩

/-- **The weak replies are those of `lbRf`** (`ReadsFrom`): each read takes the value 1 of the
other thread's write. -/
theorem lb_readsFrom : ReadsFrom sem lbP lbL lbEv lbPo lbRf := by
  refine ⟨?_, ?_⟩
  · rintro w e ℓ (⟨h1, h2, rfl⟩ | ⟨h1, h2, rfl⟩)
    · obtain rfl : w = e11 := Subtype.ext h1
      obtain rfl : e = e00 := Subtype.ext h2
      refine ⟨⟨1, ?_⟩, ?_, fun h => absurd (congrArg (fun p : InstrPos lbP => p.1.1) h) (by decide),
        fun h => absurd h.1 (by decide)⟩
      · change (Event.step 1 (.access [w11]) (some []) : Event V).Writes 0 1
        exact writes_one.2 rfl
      · change (Event.step 0 (.access [r00]) (some [1]) : Event V).Reads 0
        exact reads_one.2 ⟨rfl, Nat.le_refl _, Nat.lt_succ_self _⟩
    · obtain rfl : w = e01 := Subtype.ext h1
      obtain rfl : e = e10 := Subtype.ext h2
      refine ⟨⟨1, ?_⟩, ?_, fun h => absurd (congrArg (fun p : InstrPos lbP => p.1.1) h) (by decide),
        fun h => absurd h.1 (by decide)⟩
      · change (Event.step 0 (.access [w01]) (some []) : Event V).Writes 1 1
        exact writes_one.2 rfl
      · change (Event.step 1 (.access [r10]) (some [1]) : Event V).Reads 1
        exact reads_one.2 ⟨rfl, Nat.le_refl _, Nat.lt_succ_self _⟩
  · rintro ⟨⟨b, i⟩, hb, hi⟩ a as y he
    have hb2 : b < 2 := hb
    have hi2 : i ≤ 2 := le_trans hi (lb_len b)
    obtain rfl | rfl : b = 0 ∨ b = 1 := by omega
    all_goals obtain rfl | rfl | rfl : i = 0 ∨ i = 1 ∨ i = 2 := by omega
    · change (Event.step 0 (.access [r00]) (some [1]) : Event V) = _ at he
      simp only [Event.step.injEq, Request.access.injEq] at he
      obtain ⟨rfl, rfl, rfl⟩ := he
      refine ⟨fun _ => 1, rfl, fun ℓ hℓ => ?_⟩
      obtain rfl : ℓ = 0 := by
        have := reads_one.1 hℓ
        change ℓ ∈ r00.readSet at this
        simp [Acc.readSet, r00] at this
        omega
      refine .inl ⟨e11, .inl ⟨rfl, rfl, rfl⟩, writes_one.2 rfl, ?_⟩
      rintro w' v (⟨h1, -, -⟩ | ⟨-, h2, -⟩) hv
      · obtain rfl : w' = e11 := Subtype.ext h1
        change (Event.step 1 (.access [w11]) (some []) : Event V).Writes 0 v at hv
        exact ⟨rfl, (Option.some.inj ((show (some 1 : Option UInt8) = _ from rfl).trans
          (writes_one.1 hv))).symm⟩
      · exact absurd (Prod.mk.inj h2).1 (by decide)
    · change (Event.step 0 (.access [w01]) (some []) : Event V) = _ at he
      simp only [Event.step.injEq, Request.access.injEq] at he
      obtain ⟨rfl, rfl, rfl⟩ := he
      refine ⟨fun _ => 0, rfl, fun ℓ hℓ => ?_⟩
      have := reads_one.1 hℓ
      change ℓ ∈ w01.readSet at this
      simp [Acc.readSet, w01] at this
    · change (Event.step 0 .exit none : Event V) = _ at he
      simp at he
    · change (Event.step 1 (.access [r10]) (some [1]) : Event V) = _ at he
      simp only [Event.step.injEq, Request.access.injEq] at he
      obtain ⟨rfl, rfl, rfl⟩ := he
      refine ⟨fun _ => 1, rfl, fun ℓ hℓ => ?_⟩
      obtain rfl : ℓ = 1 := by
        have h : ℓ ∈ r10.readSet := reads_one.1 hℓ
        have h1 : 1 ≤ ℓ := h.2.1
        have h2 : ℓ < 1 + 1 := h.2.2
        exact Nat.le_antisymm (Nat.le_of_lt_succ h2) h1
      refine .inl ⟨e01, .inr ⟨rfl, rfl, rfl⟩, writes_one.2 rfl, ?_⟩
      rintro w' v (⟨-, h2, -⟩ | ⟨h1, -, -⟩) hv
      · exact absurd (Prod.mk.inj h2).1 (by decide)
      · obtain rfl : w' = e01 := Subtype.ext h1
        change (Event.step 0 (.access [w01]) (some []) : Event V).Writes 1 v at hv
        exact ⟨rfl, (Option.some.inj ((show (some 1 : Option UInt8) = _ from rfl).trans
          (writes_one.1 hv))).symm⟩
    · change (Event.step 1 (.access [w11]) (some []) : Event V) = _ at he
      simp only [Event.step.injEq, Request.access.injEq] at he
      obtain ⟨rfl, rfl, rfl⟩ := he
      refine ⟨fun _ => 0, rfl, fun ℓ hℓ => ?_⟩
      have := reads_one.1 hℓ
      change ℓ ∈ w11.readSet at this
      simp [Acc.readSet, w11] at this
    · change (Event.step 1 .exit none : Event V) = _ at he
      simp at he

/-- Load buffering's positions are finitely many. -/
theorem lb_finite : Finite (InstrPos lbP) :=
  Finite.of_injective (β := Fin 2 × Fin 3)
    (fun p => (⟨p.1.1, p.2.1⟩, ⟨p.1.2, Nat.lt_succ_of_le (le_trans p.2.2 (lb_len _))⟩))
    fun _ _ h =>
      Subtype.ext (Prod.ext (congrArg (fun x : Fin 2 × Fin 3 => x.1.val) h)
        (congrArg (fun x : Fin 2 × Fin 3 => x.2.val) h))

/-- **Load buffering's weak run is complete**: each event is a step of `t0` or `t1`, and each of
them exits. -/
theorem lb_complete :
    Complete (P := lbP) (L := lbL)
      { E := InstrPos lbP, ev := lbEv, po := lbPo, rf := lbRf, co := fun _ _ => False,
        sync := fun _ => ∅, land := fun _ => none, Φ := fun _ => (), follows := lb_follows,
        readsFrom := lb_readsFrom } := by
  refine ⟨fun e => ⟨_, _, _, rfl, e.2.1⟩, fun a ha => ?_⟩
  rcases a with _ | _ | a
  · exact ⟨⟨(0, 2), by decide, by decide⟩, none, rfl⟩
  · exact ⟨⟨(1, 2), by decide, by decide⟩, none, rfl⟩
  · change _ + 2 < 2 at ha; omega

/-- **Load buffering's weak run, a run of `lbP`**: `InstrPos lbP`'s events, each read reading the
other thread's write (`lbRf`), no coherence. -/
def lbRun : Run lbP lbL :=
  ⟨{ E := InstrPos lbP, ev := lbEv, po := lbPo, rf := lbRf, co := fun _ _ => False,
      sync := fun _ => ∅, land := fun _ => none, Φ := fun _ => (), follows := lb_follows,
      readsFrom := lb_readsFrom },
    lb_finite, lb_complete⟩

/-- Each event of the weak run has its position's label. -/
theorem lb_lab : ∀ p : InstrPos lbP, posLabel lbP p = evLabel lbP (lbEv p) := by
  rintro ⟨⟨_ | _ | b, _ | _ | _ | i⟩, hb, hi⟩
  all_goals first
    | rfl
    | (exfalso; change _ + 2 < 2 at hb; omega)
    | (exfalso; change _ + 3 ≤ 2 at hi; omega)

/-- No event of the weak run stores a register's bytes. -/
theorem lb_storeSrc : ∀ p : InstrPos lbP, storeSrc lbP (lbEv p) = none := by
  rintro ⟨⟨_ | _ | b, _ | _ | _ | i⟩, hb, hi⟩
  all_goals first
    | rfl
    | (exfalso; change _ + 2 < 2 at hb; omega)
    | (exfalso; change _ + 3 ≤ 2 at hi; omega)

/-- **The weak run's candidate is `lbX`**: with no Fence-SC order, the candidate of `lbRun` is
isomorphic to load buffering's weak candidate, on the same events. -/
def lbIso : PTX.Cand.Iso (lbRun.cand fun _ _ => False) lbX where
  e := Equiv.refl _
  lab p := lb_lab p
  po _ _ := Iff.rfl
  rf _ _ _ := Iff.rfl
  co _ _ := ⟨False.elim, fun h => h.1⟩
  sc _ _ := Iff.rfl
  dep _ b := ⟨False.elim, fun ⟨_, _, _, h, _⟩ => absurd ((lb_storeSrc b).symm.trans h) (by simp)⟩
  sdep _ b := ⟨False.elim, fun ⟨_, _, _, h, _⟩ => absurd ((lb_storeSrc b).symm.trans h) (by simp)⟩

/-- **Load buffering's weak candidate is generated by `sem`**: it is a candidate of `ptxProg lbP`
(`lb_prog`) and is isomorphic to the candidate of the run `lbRun`, so both sides of `cands_iff`
hold at it. -/
theorem lb_generated : (ptxProg lbP lbP_supported).cands lbL lbX ∧
    ∃ (R : Run lbP lbL) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.cand sc) lbX) :=
  ⟨lb_prog, lbRun, fun _ _ => False, ⟨lbIso⟩⟩

/-- **`cands_iff` at load buffering, both ways**: its right-to-left direction takes the hand-built
run `lbRun` back to `lbX`'s being a candidate of `lbP`, and its left-to-right direction takes
`lb_cands` to a run whose candidate is isomorphic to `lbX`. -/
theorem lb_cands_iff : Cands lbP lbL lbX ∧
    ∃ (R : Run lbP lbL) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.cand sc) lbX) :=
  ⟨(cands_iff lbP_placed).2 ⟨lbRun, fun _ _ => False, ⟨lbIso⟩⟩, (cands_iff lbP_placed).1 lb_cands⟩

/-- **PTX95 covers load buffering** (`ptx95_covers` at `lbX`): if PTX95 allows `lbX` at `o`, it
allows the candidate of a run of `lbP` isomorphic to `lbX`. -/
theorem lb_ptx95 {o} (h : lbX.Allowed o) :
    ∃ (R : Run lbP lbL) (sc : R.1.E → R.1.E → Prop),
      Nonempty (PTX.Cand.Iso (R.cand sc) lbX) ∧ (R.cand sc).Allowed o :=
  ptx95_covers lb_cands h

/-- **The HSA model covers load buffering** (`amd_covers` at `lbX`): if the HSA model allows
`lbX`, it allows the candidate of a run of `lbP` isomorphic to `lbX`. -/
theorem lb_amd (h : lbX.AMDConsistent) :
    ∃ (R : Run lbP lbL) (sc : R.1.E → R.1.E → Prop),
      Nonempty (PTX.Cand.Iso (R.cand sc) lbX) ∧ (R.cand sc).AMDConsistent :=
  amd_covers lb_cands h

/-! ## Message passing -/

/-- Message passing: `t0` writes 1 to the data byte 0 (relaxed) and then 1 to the flag byte 1
(release); `t1` reads the flag byte 1 into the register 0 (acquire) and then the data byte 0 into
the register 1 (relaxed); GPU scope; two threads of one CTA; two bytes, both starting at 0. -/
def mpP : Litmus where
  threads :=
    [[.st 0 1 (.imm [1]) .relaxed .gpu, .st 1 1 (.imm [1]) .release .gpu],
      [.ld 0 1 1 .acquire .gpu, .ld 1 0 1 .relaxed .gpu]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 2

/-- **`mpP` is in bounds**: each access reads or writes one byte of its two. -/
theorem mpP_inBounds : mpP.InBounds := by decide

/-- `t0`'s write of the flag. -/
def m01 : InstrPos mpP := ⟨(0, 1), by decide⟩
/-- `t1`'s read of the flag. -/
def m10 : InstrPos mpP := ⟨(1, 0), by decide⟩

/-- The reads-from of message passing's stale candidate: `t1`'s acquire read takes the flag from
`t0`'s release write; `t1`'s read of the data has no source, so it reads the initial `0`. -/
def mpRf (w e : InstrPos mpP) (ℓ : ℕ) : Prop := w.1 = (0, 1) ∧ e.1 = (1, 0) ∧ ℓ = 1

/-- Message passing's stale candidate: `mpP`'s positions labelled by `posLabel`, program order by
position within a thread, the reads-from `mpRf`, and no coherence, Fence-SC order or
dependency. -/
def mpX : PTX.Cand where
  E := InstrPos mpP
  lab := posLabel mpP
  po e e' := e.1.1 = e'.1.1 ∧ e.1.2 < e'.1.2
  rf := mpRf
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No instruction of `mpP` is a store of a register's bytes. -/
theorem mp_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (mpP.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | _ | a <;> rcases i with _ | _ | i <;> simp [Litmus.instrs, mpP] at h

/-- **Message passing's stale candidate is a candidate of `mpP`** (`Cands`, at `lbL`). -/
theorem mp_cands : Cands mpP lbL mpX := by
  refine ⟨by decide, mpP_inBounds, Equiv.refl _, fun _ => rfl, fun _ _ => Iff.rfl, ?_, ?_, ?_, fun _ _ => Iff.rfl,
    fun _ _ => ⟨fun h => False.elim h, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      mp_noRegSt _ _ addr size r s sc h⟩⟩
  · rintro w e ℓ ⟨h1, h2, rfl⟩
    obtain rfl : w = m01 := Subtype.ext h1
    obtain rfl : e = m10 := Subtype.ext h2
    exact ⟨Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩, Or.inl rfl,
      ⟨Or.inl (Or.inl rfl), by decide, by decide⟩,
      fun h => absurd (congrArg (fun p : InstrPos mpP => p.1.1) h) (by decide),
      fun h => absurd h.1 (by decide)⟩
  · rintro w w' e ℓ ⟨h1, -, -⟩ ⟨h1', -, -⟩
    exact Subtype.ext (h1.trans h1'.symm)
  · exact fun _ _ h => False.elim h

/-- **Message passing's stale candidate is the candidate of a run** (`cands_iff` at `mpP`): a run
of `mpP` at `lbL` whose candidate, with some Fence-SC order, is isomorphic to `mpX`. -/
theorem mp_generated :
    ∃ (R : Run mpP lbL) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.cand sc) mpX) :=
  (cands_iff mp_cands.1).1 mp_cands

/-! ## Audit 173's findings -/

/-- A position of a one-thread program is of the thread `0`. -/
theorem one_thr {P : Litmus} (h : P.threads.length = 1) (p : InstrPos P) : p.1.1 = 0 := by
  have := p.2.1
  omega

/-- The positions of a one-thread program, numbered in program order, the last its exit. -/
def onePos (P : Litmus) (h : P.threads.length = 1) :
    Fin ((P.instrs 0).length + 1) ≃ InstrPos P where
  toFun i := ⟨(0, i.val), by omega, Nat.le_of_lt_succ i.2⟩
  invFun p := ⟨p.1.2, Nat.lt_succ_of_le (by have h2 := p.2.2; rw [one_thr h p] at h2; exact h2)⟩
  left_inv _ := rfl
  right_inv p := Subtype.ext (Prod.ext (one_thr h p).symm rfl)

/-- Reads-from of an interleaving's candidate (the last write before each read) meets `Cands`'
reads-from clause. -/
theorem tr_rf (tr : PTX.Interleaving) (w e : tr.toCand.E) (ℓ : ℕ) (h : tr.toCand.rf w e ℓ) :
    (tr.toCand.lab w).IsWrite ∧ (tr.toCand.lab w).Byte ℓ ∧ (tr.toCand.lab e).IsRead ∧
      (tr.toCand.lab e).Byte ℓ ∧ w ≠ e ∧ ¬ tr.toCand.po e w :=
  ⟨h.2.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2.1, ne_of_lt h.1, fun h' => lt_asymm h.1 h'.1⟩

/-- Reads-from of an interleaving's candidate has at most one source per byte. -/
theorem tr_u (tr : PTX.Interleaving) (w w' e : tr.toCand.E) (ℓ : ℕ) (h : tr.toCand.rf w e ℓ)
    (h' : tr.toCand.rf w' e ℓ) : w = w' := by
  rcases lt_trichotomy w w' with hw | hw | hw
  · exact absurd h'.2.2.1 (h.2.2.2.2.2 w' hw h'.1 h'.2.1)
  · exact hw
  · exact absurd h.2.2.1 (h'.2.2.2.2.2 w hw h.1 h.2.1)

/-! ### H1: coherence between writes that share no byte -/

/-- Audit 173 H1's program: one thread stores, weak at CTA scope, in order to A = the byte 0,
B = the bytes 0-1 and C = the byte 1; two bytes, both starting at 0. -/
def h1P : Litmus where
  threads := [[.st 0 1 (.imm [1]) .weak .cta, .st 0 2 (.imm [2, 2]) .weak .cta,
    .st 1 1 (.imm [3]) .weak .cta]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 2

/-- **`h1P` is placed at `oneL`**, the launch of its one thread (before, at `lbL`,
which launches two). -/
theorem h1P_placed : h1P.Placed oneL := by decide

/-- **Audit 174 H1's case: `h1P` is not placed at `lbL`**: `lbL` launches two threads and `h1P`
lists one, so its thread 1 would be a participant of no event (a candidate of `h1P` at `lbL` would
not cover `lbL.threads`; GPUCoreTest/PTXSpace.lean's `one_regression` shows that a barrier wait
of such a candidate can be reached while the missing thread has neither arrived nor exited). -/
theorem h1P_not_placed : ¬ h1P.Placed lbL := by decide

/-- **A candidate of a placed program covers the launch's threads** (for every
program, launch and candidate of `Cands`): `X.CoversThreads L.threads`, from `Cands.covers`. -/
theorem cands_coversThreads {P : Litmus} {L : Launch} {X : PTX.Cand} (h : Cands P L X) :
    X.CoversThreads L.threads := by
  rintro _ ⟨t, ht, rfl⟩
  exact h.covers t ht

/-- **`h1P` is in the supported domain**. -/
theorem h1P_supported : h1P.Supported := by decide

/-- **`h1P` is in bounds**. -/
theorem h1P_inBounds : h1P.InBounds := by decide

/-- No instruction of `h1P` is a load. -/
theorem h1_noLd (a i r addr size : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (h1P.instrs a)[i]? ≠ some (.ld r addr size s sc) := by
  intro h
  rcases a with _ | a <;> rcases i with _ | _ | _ | i <;> simp [Litmus.instrs, h1P] at h

/-- The sequential interleaving of `h1P`: its three stores and its exit in program order, with no
dependency. -/
abbrev h1T : PTX.Interleaving :=
  ⟨4, fun i => posLabel h1P (onePos h1P rfl i), fun _ _ => False, fun _ _ => False⟩

/-- **The sequential candidate of `h1P` is a candidate of `h1P`** (`Cands`, at `oneL`): its
coherence, trace order on the writes, relates A to C, which share no byte. -/
theorem h1_cands : Cands h1P oneL h1T.toCand := by
  have hst : ∀ a b : Fin 4, (h1T.lab a).SameThread (h1T.lab b) := by decide
  refine ⟨h1P_placed, h1P_inBounds, onePos h1P rfl, fun _ => rfl,
    fun a b => ⟨fun h => ⟨rfl, h.1⟩, fun h => ⟨h.2, hst a b⟩⟩, tr_rf h1T, tr_u h1T,
    fun _ _ h => h.2, fun _ _ => Iff.rfl,
    fun _ _ => ⟨False.elim, fun ⟨_, r, ⟨addr, size, s, sc, h⟩, _⟩ => h1_noLd _ _ r addr size s sc h⟩⟩

/-- `h1T` is valid: it has no dependency and no barrier. -/
theorem h1_valid : h1T.Valid := by
  have hk : ∀ a : Fin 4, (h1T.lab a).kind ≠ .barArrive := by decide
  exact ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun a _ h => absurd h.1 (hk a)⟩

/-- Overlapping events of `h1T` in trace order are in causality order under every option. -/
theorem h1_cause (fp : FenceProxy) (cs : CausalityShape) {a b : Fin 4} (h : a < b)
    (ho : (h1T.lab a).Overlap (h1T.lab b)) : h1T.toCand.Cause fp cs a b := by
  have hst : ∀ a b : Fin 4, (h1T.lab a).SameThread (h1T.lab b) := by decide
  have hv : ∀ a b : Fin 4, (h1T.lab a).view = (h1T.lab b).view := by decide
  have hg : ∀ a : Fin 4, (h1T.lab a).proxy = none := by decide
  obtain ⟨ℓ, ha, hb⟩ := ho
  exact .inl ⟨.single (.inl ⟨h, hst a b⟩), ⟨ℓ, ha, hb⟩, .inl ⟨hv a b,
    .inl ⟨PTX.Label.actsIn_generic _ fp ha.1 (.inl (hg a)),
      PTX.Label.actsIn_generic _ fp hb.1 (.inl (hg b))⟩⟩⟩

/-- `h1T` has no data race under any fence proxy reading and causality shape. -/
theorem h1_raceFree (fp : FenceProxy) (cs : CausalityShape) :
    ¬ h1T.toCand.DataRace fp cs := by
  rintro ⟨a, b, ℓ, ⟨hne, ha, hb, -⟩, h₁, h₂, -⟩
  rcases lt_trichotomy a b with h | h | h
  · exact h₁ (h1_cause fp cs h ⟨ℓ, ha, hb⟩)
  · exact hne h
  · exact h₂ (h1_cause fp cs h ⟨ℓ, hb, ha⟩)

/-- **Audit 173 H1's regression**: the sequential candidate of `h1P` relates A to C in coherence,
though they share no byte; it is a candidate of `ptxProg h1P` at `oneL`, and PTX95 allows it at
every option (T-SC, `tsc_ptx95`). -/
theorem h1_allowed (o : PTXOptions) :
    h1T.toCand.co 0 2 ∧ ¬ (h1T.toCand.lab 0).Overlap (h1T.toCand.lab 2) ∧
      (ptxProg h1P h1P_supported).cands oneL h1T.toCand ∧ h1T.toCand.Allowed o := by
  refine ⟨⟨by decide, .inl rfl, .inl rfl⟩, ?_, h1_cands, PTX.tsc_ptx95 o h1_valid (h1_raceFree _ _)⟩
  rintro ⟨ℓ, ⟨-, -, h1⟩, ⟨-, h2, -⟩⟩
  have h1' : ℓ < 0 + 1 := h1
  have h2' : 1 ≤ ℓ := h2
  omega

/-- **PTX95 covers `h1T`, unconditionally** (`ptx95_covers` with its allowance discharged by
`h1_allowed`): a run of `h1P` whose candidate is isomorphic to `h1T`'s, so relates A to C in
coherence, and which PTX95 allows at every option. -/
theorem h1_covers (o : PTXOptions) :
    ∃ (R : Run h1P oneL) (sc : R.1.E → R.1.E → Prop),
      Nonempty (PTX.Cand.Iso (R.cand sc) h1T.toCand) ∧ (R.cand sc).Allowed o :=
  ptx95_covers h1_cands (h1_allowed o).2.2.2

/-! ### H2: a wait waits on the phase its thread arrived at -/

/-- Audit 173 H2's program: two threads of one CTA, each a `bar.sync 0` twice (an arrive and a
wait at the barrier `0`, two rounds). -/
def h2P : Litmus where
  threads := [[.arrive 0, .wait 0, .arrive 0, .wait 0], [.arrive 0, .wait 0, .arrive 0, .wait 0]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 0

/-- **`h2P` is placed at `lbL`**. -/
theorem h2P_placed : h2P.Placed lbL := by decide

/-- **`h2P` is in bounds**. -/
theorem h2P_inBounds : h2P.InBounds := by decide

/-- The label of the raw position `(a, j)` of `h2P`, as `posLabel` reads it. -/
def h2Lab (x : ℕ × ℕ) : PTX.Label :=
  match (h2P.instrs x.1)[x.2]? with
  | some i => evLabel h2P (.step x.1 (request (h2P.instrs x.1) x.2 (fun _ => []) i) none)
  | none => evLabel h2P (.step x.1 .exit none)

/-- `BarSW`'s condition at the labels of the raw positions `x` and `y` of `h2P`: an arrive and a
wait of one barrier, phase and CTA. -/
def h2SW (x y : ℕ × ℕ) : Prop :=
  (h2Lab x).kind = .barArrive ∧ (h2Lab y).kind = .barWait ∧ (h2Lab x).bar = (h2Lab y).bar ∧
    (h2Lab x).phase = (h2Lab y).phase ∧
      (((h2Lab x).gpu = (h2Lab y).gpu ∧ (h2Lab x).cluster = (h2Lab y).cluster) ∧
        (h2Lab x).cta = (h2Lab y).cta)

/-- `h2SW` is decidable. -/
instance (x y : ℕ × ℕ) : Decidable (h2SW x y) := by unfold h2SW; infer_instance

/-- `BarSW`'s condition at the labels of `h2P`'s positions holds exactly from an arrive of a round
(positions `0` and `2`) to a wait of the same round (positions `1` and `3`), of either thread. -/
theorem h2_raw : ∀ a : Fin 2, ∀ j : Fin 5, ∀ b : Fin 2, ∀ k : Fin 5,
    h2SW (a, j) (b, k) ↔ (j.val = 0 ∧ k.val = 1 ∨ j.val = 2 ∧ k.val = 3) := by
  decide

/-- In a candidate of `h2P` whose events are its positions by `pos`, an arrive synchronizes with
a wait (`BarSW`) exactly when the arrive is at the position `0` and the wait at `1`, or the arrive
at `2` and the wait at `3`, in either thread. -/
theorem h2_sw {X : PTX.Cand} (pos : X.E ≃ InstrPos h2P) (hlab : ∀ e, X.lab e = posLabel h2P (pos e))
    (a b : X.E) : X.BarSW a b ↔
      ((pos a).1.2 = 0 ∧ (pos b).1.2 = 1 ∨ (pos a).1.2 = 2 ∧ (pos b).1.2 = 3) := by
  have hlen : ∀ p : InstrPos h2P, p.1.1 < 2 ∧ p.1.2 < 5 := by
    rintro ⟨⟨i, j⟩, hi, hj⟩
    have hi' : i < 2 := hi
    refine ⟨hi', Nat.lt_succ_of_le ?_⟩
    interval_cases i <;> exact hj
  have hl : ∀ e, X.lab e = h2Lab (pos e).1 := fun e => hlab e
  unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
  rw [hl a, hl b]
  exact h2_raw ⟨_, (hlen (pos a)).1⟩ ⟨_, (hlen (pos a)).2⟩ ⟨_, (hlen (pos b)).1⟩
    ⟨_, (hlen (pos b)).2⟩

/-- **Audit 173 H2's two rounds under PTX95**: in every candidate of `h2P`, an arrive synchronizes
with a wait (`BarSW`) exactly when both are of the first round (positions `0` and `1`) or both of
the second (positions `2` and `3`), in either thread: each round's wait synchronizes with that
round's arrivals, and no edge crosses rounds. -/
theorem h2_rounds (X : PTX.Cand) (h : Cands h2P lbL X) :
    ∃ pos : X.E ≃ InstrPos h2P, ∀ a b, X.BarSW a b ↔
      ((pos a).1.2 = 0 ∧ (pos b).1.2 = 1 ∨ (pos a).1.2 = 2 ∧ (pos b).1.2 = 3) :=
  let ⟨_, _, pos, hlab, _⟩ := h
  ⟨pos, h2_sw pos hlab⟩

/-- **Audit 173 H2's two rounds under the HSA model**: in every candidate of `h2P`,
barrier-participates-in (`HsaBarPart`) relates an arrive to a wait exactly when both are of the
first round or both of the second, in either thread, as `BarSW` does (`h2_rounds`). -/
theorem h2_amd (X : PTX.Cand) (h : Cands h2P lbL X) :
    ∃ pos : X.E ≃ InstrPos h2P, ∀ a b, X.HsaBarPart a b ↔
      ((pos a).1.2 = 0 ∧ (pos b).1.2 = 1 ∨ (pos a).1.2 = 2 ∧ (pos b).1.2 = 3) := by
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := h
  refine ⟨pos, fun a b => ?_⟩
  unfold PTX.Cand.HsaBarPart
  rw [h2_sw pos hlab, hpo]
  refine ⟨fun h => h.1, fun h => ⟨h, fun h' => ?_⟩⟩
  rcases h with ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> omega

/-! ### H3: a faulting program has no candidate -/

/-- Audit 173 H3's program: one byte of memory and one one-byte load at the address `1`, out of
bounds. -/
def h3P : Litmus where
  threads := [[.ld 0 1 1 .weak .cta]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- **`h3P` is placed at `oneL`** (before, at `lbL`). -/
theorem h3P_placed : h3P.Placed oneL := by decide

/-- **Audit 173 H3's counterexample has no candidate**: `h3P` is not in bounds, so no candidate
is in `Cands h3P oneL`. Before audit 174 H3 it said that `ptxProg h3P` has none, and so proved
`PTX.NoMixedRace` and `AMDWellDefined` of it by vacuity; `ptxProg` now asks for
`Litmus.Supported`, which `h3P` lacks (`h3_unsupported`). -/
theorem h3_no_cands (X : PTX.Cand) : ¬ Cands h3P oneL X :=
  fun h => absurd h.2.1 (by decide)

/-- **Audit 174 H3's case: `h3P` is not in the supported domain** (`Litmus.Supported`), so
`ptxProg h3P` is not formed, and no contract of it holds by vacuity
(scratch/s175/a/verify/h3.lean: the base's vacuous `PTX.NoMixedRace (ptxProg h3P) o L` is
refused). -/
theorem h3_unsupported : ¬ h3P.Supported := by decide

/-- **`h3P` has no run at `oneL`**: a run's candidate would be one (`cands_of_run`). -/
theorem h3_no_run : IsEmpty (Run h3P oneL) :=
  ⟨fun R => h3_no_cands _ (cands_of_run h3P_placed R fun _ _ => False)⟩

/-! ### H4: placement agrees with the launch -/

/-- Audit 173 H4's program: two threads with no instruction, both at the position
`(0, 0, 0, 0)`, both in `lbL`'s grid. -/
def h4P : Litmus where
  threads := [[], []]
  pos _ := (0, 0, 0, 0)
  init _ := 0
  bytes := 0

/-- **Audit 173 H4's two threads with one `P.pos` are not placed at `lbL`**: its thread `1` is
at `(0, 0, 0, 1)`, so `h4P` has no candidate at `lbL`. -/
theorem h4_no_cands (X : PTX.Cand) : ¬ Cands h4P lbL X :=
  fun h => absurd h.1 (by decide)

/-- **Both threads of `h4P` are in `lbL`'s grid**: only their placement fails. -/
theorem h4_inGrid : ∀ a < h4P.threads.length, lbL.InGrid a := by decide

/-! ### M1: unconditional contract tests -/

/-- A stale read: one thread writes 1 to the byte 0, weak at CTA scope, then reads the byte 0. -/
def fbP : Litmus where
  threads := [[.st 0 1 (.imm [1]) .weak .cta, .ld 0 0 1 .weak .cta]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- No instruction of `fbP` is a store of a register's bytes. -/
theorem fb_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (fbP.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | a <;> rcases i with _ | _ | i <;> simp [Litmus.instrs, fbP] at h

/-- `fbP`'s stale candidate: the read reads the initial value; no reads-from, coherence, Fence-SC
order or dependency. -/
abbrev fbX : PTX.Cand where
  E := Fin 3
  lab i := posLabel fbP (onePos fbP rfl i)
  po a b := a < b
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **`fbX` is a candidate of `fbP`** (`Cands`, at `oneL`). -/
theorem fb_cands : Cands fbP oneL fbX :=
  ⟨by decide, by decide, onePos fbP rfl, fun _ => rfl, fun _ _ => ⟨fun h => ⟨rfl, h⟩, fun h => h.2⟩,
    fun _ _ _ h => h.elim, fun _ _ _ _ h => h.elim, fun _ _ h => h.elim, fun _ _ => Iff.rfl,
    fun _ _ => ⟨False.elim, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      fb_noRegSt _ _ addr size r s sc h⟩⟩

/-- The write of `fbX` writes the byte 0. -/
theorem fb_byte0 : (fbX.lab 0).Byte 0 := ⟨.inr (.inl rfl), by decide, by decide⟩

/-- The read of `fbX` reads the byte 0. -/
theorem fb_byte1 : (fbX.lab 1).Byte 0 := ⟨.inl (.inl rfl), by decide, by decide⟩

/-- The read of `fbX` reads the byte 0 of the write from before it in coherence: from the initial
value. -/
theorem fb_reads : fbX.ReadsBefore 1 0 0 :=
  ⟨.inl rfl, fb_byte0, .inr ⟨.inl rfl, fb_byte1, fun _ h => h⟩⟩

/-- **`fbX` is forbidden by PTX95 at every option**: the write precedes the read in causality
order (program order, generic, overlapping), and the read reads the initial value
(`CausalityAx`). -/
theorem fb_not_allowed (o : PTXOptions) : ¬ fbX.Allowed o := fun h =>
  h.2.2.2.2.2.2.1.2 0 1 0 (.inl ⟨.single (.inl (by decide : (0 : Fin 3) < 1)), ⟨0, fb_byte0, fb_byte1⟩,
    .inl ⟨rfl, .inl ⟨PTX.Label.actsIn_generic _ _ fb_byte0.1 (.inl rfl),
      PTX.Label.actsIn_generic _ _ fb_byte1.1 (.inl rfl)⟩⟩⟩) fb_reads

/-- **`fbX` is forbidden by the HSA model**: the write precedes the read in happens-before
(program order), and the read reads the initial value (`HsaLoadValue`). -/
theorem fb_not_amd : ¬ fbX.AMDConsistent := fun h =>
  h.2.2.2.2.1.2 0 1 0 (.single (.inl (by decide : (0 : Fin 3) < 1))) fb_reads

/-- **No run of `fbP` with `fbX`'s shape is allowed, unconditionally**: every run of `fbP` at
`oneL` whose candidate is isomorphic to `fbX` (one exists, `run_of_cands fb_cands`) is forbidden by
PTX95 at every option and by the HSA model. -/
theorem fb_forbidden : (∃ (R : Run fbP oneL) (sc : R.1.E → R.1.E → Prop),
      Nonempty (PTX.Cand.Iso (R.cand sc) fbX)) ∧
    ∀ (R : Run fbP oneL) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.cand sc) fbX) →
      (∀ o, ¬ (R.cand sc).Allowed o) ∧ ¬ (R.cand sc).AMDConsistent :=
  ⟨run_of_cands fb_cands, fun _ _ ⟨i⟩ =>
    ⟨fun o h => fb_not_allowed o ((i.allowed o).2 h), fun h => fb_not_amd (i.amdConsistent.2 h)⟩⟩

/-- A byte copy: `t0` reads the byte 0 into the register 0 and then stores the register to the
byte 1; `t1` writes 5 to the byte 0; all relaxed at GPU scope; two bytes, both starting at 0. -/
def cpP : Litmus where
  threads := [[.ld 0 0 1 .relaxed .gpu, .st 1 1 (.reg 0) .relaxed .gpu],
    [.st 0 1 (.imm [5]) .relaxed .gpu]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 2

/-- The dependency relation `Cands` asks of `cpP`'s positions: a load before a later store of its
thread whose source register it writes, no load of that register between them. -/
def cpDep (w e : InstrPos cpP) : Prop :=
  (w.1.1 = e.1.1 ∧ w.1.2 < e.1.2) ∧ ∃ r,
    (∃ addr size s sc, (cpP.instrs w.1.1)[w.1.2]? = some (.ld r addr size s sc)) ∧
    (∃ addr size s sc, (cpP.instrs e.1.1)[e.1.2]? = some (.st addr size (.reg r) s sc)) ∧
    ∀ m : InstrPos cpP, (w.1.1 = m.1.1 ∧ w.1.2 < m.1.2) → (m.1.1 = e.1.1 ∧ m.1.2 < e.1.2) →
      ¬ ∃ addr size s sc, (cpP.instrs m.1.1)[m.1.2]? = some (.ld r addr size s sc)

/-- `t0`'s load. -/
def c00 : InstrPos cpP := ⟨(0, 0), by decide⟩
/-- `t0`'s register-sourced store. -/
def c01 : InstrPos cpP := ⟨(0, 1), by decide⟩
/-- `t1`'s store. -/
def c10 : InstrPos cpP := ⟨(1, 0), by decide⟩

/-- The byte copy's candidate: `t0`'s load reads the byte 0 from `t1`'s store, and `t0`'s store
depends on the load (`cpDep`); no coherence or Fence-SC order. -/
def cpX : PTX.Cand where
  E := InstrPos cpP
  lab := posLabel cpP
  po e e' := e.1.1 = e'.1.1 ∧ e.1.2 < e'.1.2
  rf w e ℓ := w.1 = (1, 0) ∧ e.1 = (0, 0) ∧ ℓ = 0
  co _ _ := False
  sc _ _ := False
  dep := cpDep
  sdep := cpDep

/-- **`cpP` is in bounds**. -/
theorem cp_inBounds : cpP.InBounds := by decide

/-- `cpX`'s reads-from meets `Cands`' reads-from clause: `t1`'s store writes the byte 0, which
`t0`'s load reads, and the load is not before the store in program order. -/
theorem cp_rf : ∀ w e ℓ, cpX.rf w e ℓ → (cpX.lab w).IsWrite ∧ (cpX.lab w).Byte ℓ ∧
    (cpX.lab e).IsRead ∧ (cpX.lab e).Byte ℓ ∧ w ≠ e ∧ ¬ cpX.po e w := by
  rintro w e ℓ ⟨h1, h2, rfl⟩
  obtain rfl : w = c10 := Subtype.ext h1
  obtain rfl : e = c00 := Subtype.ext h2
  exact ⟨Or.inl rfl, ⟨Or.inr (Or.inl rfl), by decide, by decide⟩, Or.inl rfl,
    ⟨Or.inl (Or.inl rfl), by decide, by decide⟩,
    fun h => absurd (congrArg (fun p : InstrPos cpP => p.1.1) h) (by decide),
    fun h => absurd h.1 (by decide)⟩

/-- `cpX`'s reads-from has at most one source per byte. -/
theorem cp_u : ∀ w w' e ℓ, cpX.rf w e ℓ → cpX.rf w' e ℓ → w = w' := by
  rintro w w' e ℓ ⟨h1, -, -⟩ ⟨h1', -, -⟩
  exact Subtype.ext (h1.trans h1'.symm)

/-- **The byte copy's candidate is a candidate of `cpP`** (`Cands`, at `lbL`), with the
dependency from the load to the register-sourced store. -/
theorem cp_cands : Cands cpP lbL cpX ∧ cpX.dep c00 c01 := by
  refine ⟨⟨by decide, cp_inBounds, Equiv.refl _, fun _ => rfl, fun _ _ => Iff.rfl, cp_rf, cp_u,
    fun _ _ h => h.elim, fun _ _ => Iff.rfl, fun _ _ => Iff.rfl⟩, ⟨⟨rfl, by decide⟩, 0,
      ⟨0, 1, .relaxed, .gpu, rfl⟩, ⟨1, 1, .relaxed, .gpu, rfl⟩, fun m h h' => ?_⟩⟩
  exact absurd (h.2.trans_le (Nat.le_of_lt_succ h'.2)) (lt_irrefl _)

/-- **The byte copy is the candidate of a run** (`run_of_cands` at `cpX`): a run of `cpP` at `lbL`
whose candidate, with some Fence-SC order, is isomorphic to `cpX`, its register-sourced store
depending on the load. -/
theorem cp_generated :
    ∃ (R : Run cpP lbL) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.cand sc) cpX) :=
  run_of_cands cp_cands.1

/-- The byte the chase from `t0`'s load at the byte 0 reaches in `cpX` (`runByte` at the identity
equivalence) is `5`: the load's source at the byte 0 is `t1`'s store (`src`), which writes the
immediate `5` there (`storeVal`). -/
theorem cp_byte : runByte cpP (Equiv.refl _ : cpX.E ≃ InstrPos cpP) 0 0 0 = 5 := by
  have h : ∃ w, cpX.rf w c00 0 := ⟨c10, rfl, rfl, rfl⟩
  have hsrc : src cpX c00 0 = some c10 := by
    rw [src_some h]
    exact congrArg some (Subtype.ext (Classical.choose_spec h).1)
  have hnxt : nxt cpP (Equiv.refl _ : cpX.E ≃ InstrPos cpP) (0, 0, 0) = .inr 5 :=
    (nxt_src (Equiv.refl _ : cpX.E ≃ InstrPos cpP) hsrc).trans rfl
  exact reach_eq (n := 0 + 1) (by simp only [chase, hnxt])

/-- **Audit 174 M4: the byte copy copies the byte `5`, in one reconstructed run** (the run that
`run_of_cands cp_cands.1` builds, written out: `cpX`'s events, each the step at its position,
`runEv` at the identity equivalence): a run of `cpP` at `lbL` and an isomorphism `i` of its
candidate, with `cpX`'s Fence-SC order, with `cpX`, such that in that run `t0`'s load (`c00`)
replies `[5]`, the byte `t1`'s store wrote (its reads-from source), and `t0`'s register-sourced
store (`c01`) writes `5` at the byte 1. `Iso` keeps labels and relations, not bytes, so the bytes
are stated of the run's events themselves. One program and one run. -/
theorem cp_values :
    ∃ (R : Run cpP lbL) (sc : R.1.E → R.1.E → Prop) (i : PTX.Cand.Iso (R.cand sc) cpX),
      R.1.ev (i.e.symm c00) =
          .step 0 (.access [⟨false, 0, 1, .relaxed, .gpu, [], 0⟩]) (some [5]) ∧
        (R.1.ev (i.e.symm c01)).Writes 1 5 := by
  have hfin : Finite cpX.E := pos_finite cpP
  let R : Run cpP lbL :=
    ⟨{ E := cpX.E, ev := runEv (Equiv.refl _ : cpX.E ≃ InstrPos cpP) lbL, po := cpX.po,
        rf := cpX.rf, co := cpX.co, sync := fun _ => ∅, land := fun _ => none, Φ := fun _ => (),
        follows :=
          run_follows (Equiv.refl _ : cpX.E ≃ InstrPos cpP) cp_inBounds (fun _ _ => Iff.rfl),
        readsFrom := run_readsFrom (Equiv.refl _ : cpX.E ≃ InstrPos cpP) cp_inBounds
          (fun _ => rfl) cp_rf cp_u },
      hfin, run_complete (Equiv.refl _ : cpX.E ≃ InstrPos cpP) cp_inBounds⟩
  have hd : ∀ a b, cpX.dep a b ↔
      dataDep cpP (runEv (Equiv.refl _ : cpX.E ≃ InstrPos cpP) lbL) cpX.po a b := by
    intro a b
    simp only [dataDep, runEv_loadDst (Equiv.refl _ : cpX.E ≃ InstrPos cpP) cp_inBounds,
      runEv_storeSrc (Equiv.refl _ : cpX.E ≃ InstrPos cpP) cp_inBounds, ne_eq]
    exact Iff.rfl
  let i : PTX.Cand.Iso (R.cand cpX.sc) cpX :=
    { e := Equiv.refl _,
      lab := fun a =>
        (runEv_label (Equiv.refl _ : cpX.E ≃ InstrPos cpP) (L := lbL) cp_inBounds a).symm,
      po := fun _ _ => Iff.rfl, rf := fun _ _ _ => Iff.rfl,
      co := fun _ _ => ⟨False.elim, fun h => h.1⟩, sc := fun _ _ => Iff.rfl,
      dep := fun a b => hd a b, sdep := fun a b => hd a b }
  have hrep : runRep cpP (Equiv.refl _ : cpX.E ≃ InstrPos cpP) 0 (0 + 1) = some [5] := by
    show runReply (cpP.instrs 0) 0 (runByte cpP (Equiv.refl _ : cpX.E ≃ InstrPos cpP) 0 0) =
      some [5]
    have hi : (cpP.instrs 0)[0]? = some (.ld 0 0 1 .relaxed .gpu) := rfl
    simp only [runReply, hi, List.range_one, List.map_cons, List.map_nil, Nat.add_zero, cp_byte]
  refine ⟨R, cpX.sc, i, ?_, ?_⟩
  · exact
      (runEv_load (Equiv.refl _ : cpX.E ≃ InstrPos cpP) (L := lbL) cp_inBounds (e := c00) rfl).trans
      (congrArg (Event.step (V := V) 0 (.access [⟨false, 0, 1, .relaxed, .gpu, [], 0⟩])) hrep)
  · refine (runEv_writes (Equiv.refl _ : cpX.E ≃ InstrPos cpP) (L := lbL) cp_inBounds (w := c01)
      rfl le_rfl (by decide)).2 ?_
    show (5 : UInt8) =
      sumVal (reach (nxt cpP (Equiv.refl _ : cpX.E ≃ InstrPos cpP)) 0) (storeVal cpP 0 1 1)
    have hs : storeVal cpP 0 1 1 = .inl (0, 0, 0) := rfl
    rw [hs]
    exact cp_byte.symm

/-! ### Audit 174 H2: an exit event per thread is not termination -/

/-- The label of the raw position `x` of `P`, as `posLabel` reads it at a position. -/
def rawLab (P : Litmus) (x : ℕ × ℕ) : PTX.Label :=
  match (P.instrs x.1)[x.2]? with
  | some i => evLabel P (.step x.1 (request (P.instrs x.1) x.2 (fun _ => []) i) none)
  | none => evLabel P (.step x.1 .exit none)

/-- `BarSW`'s condition at the labels of the raw positions `x` and `y` of `P`. -/
def rawSW (P : Litmus) (x y : ℕ × ℕ) : Prop :=
  (rawLab P x).kind = .barArrive ∧ (rawLab P y).kind = .barWait ∧
    (rawLab P x).bar = (rawLab P y).bar ∧ (rawLab P x).phase = (rawLab P y).phase ∧
      (((rawLab P x).gpu = (rawLab P y).gpu ∧ (rawLab P x).cluster = (rawLab P y).cluster) ∧
        (rawLab P x).cta = (rawLab P y).cta)

/-- `rawSW` is decidable. -/
instance (P : Litmus) (x y : ℕ × ℕ) : Decidable (rawSW P x y) := by unfold rawSW; infer_instance

/-- Audit 174 H2's crossed program: two threads of one CTA, `t0` a `bar.sync 0` then a
`bar.sync 1` (`sync A; sync B`), `t1` a `bar.sync 1` then a `bar.sync 0` (`sync B; sync A`). -/
def crP : Litmus where
  threads := [[.arrive 0, .wait 0, .arrive 1, .wait 1], [.arrive 1, .wait 1, .arrive 0, .wait 0]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 0

/-- **`crP` is placed at `lbL`**: its two threads are `lbL`'s two. -/
theorem crP_placed : crP.Placed lbL := by decide

/-- **`crP` is in the supported domain**: in bounds, and each thread's barrier operations are
matched pairs. -/
theorem crP_supported : crP.Supported := by decide

/-- **Audit 174 H2's case: no candidate of `crP` terminates** (for every candidate of
`Cands crP lbL`): `t0`'s wait 0 (position 1) precedes its arrive 1 (position 2) in kept program
order (`Cand.Preserved`: a barrier operation is not plain), which synchronizes with `t1`'s wait 1
(position 1, `Cand.BarSW`), which precedes `t1`'s arrive 0 (position 2), which synchronizes with
`t0`'s wait 0: a cycle of `Cand.PreservedRfBar`, so the wait is reached by no cut
(`Replay.not_reached_of_cycle`), as GPUCoreTest/PTXSpace.lean's `barCross_not_complete` shows
of the crossed-barrier graph. Each such candidate has an exit event per thread all the same
(`Cands`' exit positions), and is the candidate of a run (`run_of_cands`): a `Run` is a graph that
may represent a hang. -/
theorem cr_not_terminates (X : PTX.Cand) (h : Cands crP lbL X) : ¬ Terminates X := by
  obtain ⟨-, -, pos, hlab, hpo, -⟩ := h
  have hl : ∀ e, X.lab e = rawLab crP (pos e).1 := fun e => hlab e
  have pres : ∀ p q : InstrPos crP, p.1.1 = q.1.1 → p.1.2 < q.1.2 →
      ¬ (rawLab crP p.1).Plain → X.PreservedRfBar (pos.symm p) (pos.symm q) := by
    intro p q h1 h2 h3
    refine .inl ⟨(hpo _ _).2 ?_, .inl ?_⟩
    · rw [Equiv.apply_symm_apply, Equiv.apply_symm_apply]; exact ⟨h1, h2⟩
    · rw [hl, Equiv.apply_symm_apply]; exact h3
  have sw : ∀ p q : InstrPos crP, rawSW crP p.1 q.1 →
      X.PreservedRfBar (pos.symm p) (pos.symm q) := by
    intro p q h
    refine .inr (.inr (.inl (.inl ?_)))
    unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster
    rw [hl, hl, Equiv.apply_symm_apply, Equiv.apply_symm_apply]
    exact h
  have cyc : Relation.TransGen X.PreservedRfBar (pos.symm ⟨(0, 1), by decide⟩)
      (pos.symm ⟨(0, 1), by decide⟩) :=
    .tail (.tail (.tail
      (.single (pres ⟨(0, 1), by decide⟩ ⟨(0, 2), by decide⟩ rfl (by decide)
        (by unfold PTX.Label.Plain; decide)))
      (sw ⟨(0, 2), by decide⟩ ⟨(1, 1), by decide⟩ (by decide)))
      (pres ⟨(1, 1), by decide⟩ ⟨(1, 2), by decide⟩ rfl (by decide)
        (by unfold PTX.Label.Plain; decide)))
      (sw ⟨(1, 2), by decide⟩ ⟨(0, 1), by decide⟩ (by decide))
  exact fun ht => Replay.not_reached_of_cycle cyc (ht _)

/-- Audit 174 H2's matched-order program: two threads of one CTA, each a `bar.sync 0` then a
`bar.sync 1`. -/
def mtP : Litmus where
  threads := [[.arrive 0, .wait 0, .arrive 1, .wait 1], [.arrive 0, .wait 0, .arrive 1, .wait 1]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 0

/-- **`mtP` is placed at `lbL`**. -/
theorem mtP_placed : mtP.Placed lbL := by decide

/-- **`mtP` is in the supported domain**. -/
theorem mtP_supported : mtP.Supported := by decide

/-- At `mtP`'s raw positions, `BarSW`'s condition goes forward in position: an arrive at the
position `0` to a wait at `1`, or at `2` to a wait at `3`. -/
theorem mt_sw_raw : ∀ a : Fin 2, ∀ j : Fin 5, ∀ b : Fin 2, ∀ k : Fin 5,
    rawSW mtP (a, j) (b, k) → j.val < k.val := by
  decide

/-- At `mtP`'s raw positions: every thread arrives at the barrier and phase of every wait (at the
position `0` for the barrier 0, `2` for the barrier 1), and a thread's labels have one thread. -/
theorem mt_arrive_raw : ∀ i : Fin 2, ∀ i' : Fin 5, ∀ j : Fin 2, ∀ k : Fin 5,
    (rawLab mtP (j, k)).kind = .barWait →
      (rawLab mtP (i, if (rawLab mtP (j, k)).bar = 0 then 0 else 2)).kind = .barArrive ∧
      (rawLab mtP (i, if (rawLab mtP (j, k)).bar = 0 then 0 else 2)).tid =
        (rawLab mtP (i, i')).tid ∧
      (rawLab mtP (i, if (rawLab mtP (j, k)).bar = 0 then 0 else 2)).bar =
        (rawLab mtP (j, k)).bar ∧
      (rawLab mtP (i, if (rawLab mtP (j, k)).bar = 0 then 0 else 2)).phase =
        (rawLab mtP (j, k)).phase := by
  decide

/-- No raw position of `mtP` is a write. -/
theorem mt_noWrite_raw : ∀ j : Fin 2, ∀ k : Fin 5, ¬ (rawLab mtP (j, k)).IsWrite := by
  unfold PTX.Label.IsWrite; decide

/-- **Audit 174 H2's matched-order case: every candidate of `mtP` terminates** (for every
candidate of `Cands mtP lbL`): along `Cand.PreservedRfBar` the position grows, since program order
does, a reads-from would need a write (`mtP` has none), a `BarSW` edge goes from the arrive of a
round to its wait (`mt_sw_raw`), no wait is held (`Cand.BarHold`: every thread arrives at every
wait's barrier and phase, `mt_arrive_raw`), and there is no dependency (no load); so every event,
each exit among them, is reached (`Replay.reached_of_time`). -/
theorem mt_terminates (X : PTX.Cand) (h : Cands mtP lbL X) : Terminates X := by
  obtain ⟨-, -, pos, hlab, hpo, hrf, -, -, hds, hdep⟩ := h
  have hl : ∀ e, X.lab e = rawLab mtP (pos e).1 := fun e => hlab e
  have hn : ∀ i < 2, ∀ j < 5, ∀ r addr size s sc,
      (mtP.instrs i)[j]? ≠ some (.ld r addr size s sc) := by
    intro i hi j hj r addr size s sc h
    interval_cases i <;> interval_cases j <;> simp [Litmus.instrs, mtP] at h
  have hlen : ∀ p : InstrPos mtP, p.1.1 < 2 ∧ p.1.2 < 5 := by
    rintro ⟨⟨i, j⟩, hi, hj⟩
    have hi' : i < 2 := hi
    refine ⟨hi', Nat.lt_succ_of_le ?_⟩
    interval_cases i <;> exact hj
  have hfin : Finite X.E := by
    have := pos_finite mtP
    exact Finite.of_equiv _ pos.symm
  refine Replay.reached_of_time (fun e => (pos e).1.2) ?_ (fun _ => Set.toFinite _)
  intro a b hab
  rcases hab with hp | ⟨ℓ, hr⟩ | hb | hd | hd
  · exact ((hpo a b).1 hp.1).2
  · have hw := (hrf _ _ _ hr).1
    rw [hl] at hw
    exact absurd hw (mt_noWrite_raw ⟨_, (hlen (pos a)).1⟩ ⟨_, (hlen (pos a)).2⟩)
  · rcases hb with hs | ⟨hw, x, -, hu, -⟩
    · unfold PTX.Cand.BarSW PTX.Label.SameCta PTX.Label.SameCluster at hs
      rw [hl, hl] at hs
      exact mt_sw_raw ⟨_, (hlen (pos a)).1⟩ ⟨_, (hlen (pos a)).2⟩ ⟨_, (hlen (pos b)).1⟩
        ⟨_, (hlen (pos b)).2⟩ hs
    · exfalso
      rw [hl] at hw
      have key := mt_arrive_raw ⟨_, (hlen (pos x)).1⟩ ⟨_, (hlen (pos x)).2⟩ ⟨_, (hlen (pos b)).1⟩
        ⟨_, (hlen (pos b)).2⟩ hw
      have hle : (if (rawLab mtP (pos b).1).bar = 0 then 0 else 2) ≤
          (mtP.instrs (pos x).1.1).length := by
        have h4 : ∀ i < 2, (mtP.instrs i).length = 4 := by decide
        rw [h4 _ (hlen (pos x)).1]
        split <;> decide
      refine hu ⟨pos.symm ⟨((pos x).1.1, if (rawLab mtP (pos b).1).bar = 0 then 0 else 2),
        (hlen (pos x)).1, hle⟩, ?_⟩
      rw [hl, hl, hl, Equiv.apply_symm_apply]
      exact key
  · obtain ⟨-, r, ⟨addr, size, s, sc, hi⟩, -⟩ := (hdep a b).1 hd
    exact absurd hi (hn _ (hlen (pos a)).1 _ (hlen (pos a)).2 r addr size s sc)
  · obtain ⟨-, r, ⟨addr, size, s, sc, hi⟩, -⟩ := (hdep a b).1 ((hds a b).2 hd)
    exact absurd hi (hn _ (hlen (pos a)).1 _ (hlen (pos a)).2 r addr size s sc)

/-! ### Audit 174 M1: barrier operations in matched pairs -/

/-- Audit 174 M1's first program: one thread waits at the barrier 0 before it arrives there. -/
def waP : Litmus where
  threads := [[.wait 0, .arrive 0]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 0

/-- Audit 174 M1's second program: one thread arrives at the barrier 0 and waits there twice. -/
def awwP : Litmus where
  threads := [[.arrive 0, .wait 0, .wait 0]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 0

/-- **Audit 174 M1's two programs are not paired** (`Litmus.Paired`), so not in the supported
domain: `waP` waits before it arrives, and `awwP` waits twice on one arrive. -/
theorem m1_not_paired : ¬ waP.Paired ∧ ¬ awwP.Paired := by decide

/-- **Audit 174 M1's programs are not in the supported domain** (`Litmus.Supported`), though
both are in bounds. -/
theorem m1_unsupported : ¬ waP.Supported ∧ ¬ awwP.Supported ∧ waP.InBounds ∧ awwP.InBounds := by
  decide

/-- **`h2P`, two rounds of `bar.sync 0`, is in the supported domain**: its pairs are matched. -/
theorem h2P_supported : h2P.Supported := by decide

/-! ### Audit 174 M3: an AMD-consistent candidate, unconditionally -/

/-- **`h1T` is AMD-consistent, unconditionally** (`Cand.SCConsistent.amdConsistent`): it is the
candidate of a valid interleaving with no dependency, so SC-consistent
(`PTX.Interleaving.scConsistent_iff`). -/
theorem h1_amd : h1T.toCand.AMDConsistent :=
  ((PTX.Interleaving.scConsistent_iff h1_valid).2
    ⟨fun _ _ h => h.elim, fun _ _ h => h.elim⟩).amdConsistent

/-- **The HSA model covers `h1T`, unconditionally** (`amd_covers` with its premise discharged by
`h1_amd`): a run of `h1P` at `oneL` whose candidate is isomorphic to `h1T`'s, and which the HSA
model allows. -/
theorem h1_amd_covers :
    ∃ (R : Run h1P oneL) (sc : R.1.E → R.1.E → Prop),
      Nonempty (PTX.Cand.Iso (R.cand sc) h1T.toCand) ∧ (R.cand sc).AMDConsistent :=
  amd_covers h1_cands h1_amd

/-! ### Audit 185 M1: an access over bytes of two memory kinds

`mixP k` is audit 185 M1's program at the size `k` (`mixP 1` is the reviewer's: the byte `0` in
device memory and the byte `1` in group-local memory), a supported program whose labels disagree
(`Litmus.Supported`, `mixP_supported`): its accesses are in bounds
(`Litmus.InBoundsInstr`), the wide one spans both kinds and is labelled with the kind of its first
byte, so the byte `k` is labelled device memory at it and group-local memory at the one-byte
access of `k`. `Litmus.OneKindInstr` rejects the wide access and accepts the one-byte ones, and
the program is not `Litmus.OneKind`, the premise of `posLabel_mem`. -/

/-- Audit 185 M1's program at the size `k` (every `k ≥ 1`): `2 * k` bytes, the first `k` in
device memory and the rest in group-local memory; one thread loads the `2 * k` bytes at `0`, then
the byte `k - 1`, then the byte `k`. -/
def mixP (k : ℕ) : Litmus where
  threads := [[.ld 0 0 (2 * k) .weak .cta, .ld 1 (k - 1) 1 .weak .cta, .ld 2 k 1 .weak .cta]]
  pos _ := (0, 0, 0, 0)
  init _ := 0
  bytes := 2 * k
  space ℓ := if ℓ < k then .device else .groupLocal

/-- **`mixP 1` and `mixP 2` are in bounds** (two examples, decided): bounds and
alignment accept the access over both kinds. -/
theorem mixP_inBounds : (mixP 1).InBounds ∧ (mixP 2).InBounds := by decide

/-- **`mixP 1` and `mixP 2` are in the fragment's supported domain** (two examples,
decided): `Litmus.Supported` (in bounds, barriers paired) does not ask `Litmus.OneKind`, so a
supported program can label one byte with two memory kinds (`mixP_mem`). -/
theorem mixP_supported : (mixP 1).Supported ∧ (mixP 2).Supported := by decide

/-- **The access over two memory kinds is rejected, the one-byte accesses are accepted**
(`Litmus.OneKindInstr` at `mixP 1` and `mixP 2`, decided): the load of the
`2 * k` bytes at `0` spans device and group-local bytes; the loads of the byte `k - 1` (device)
and of the byte `k` (group-local) do not. -/
theorem mixP_oneKindInstr :
    ¬ (mixP 1).OneKindInstr (.ld 0 0 2 .weak .cta) ∧
    (mixP 1).OneKindInstr (.ld 1 0 1 .weak .cta) ∧ (mixP 1).OneKindInstr (.ld 2 1 1 .weak .cta) ∧
    ¬ (mixP 2).OneKindInstr (.ld 0 0 4 .weak .cta) ∧
    (mixP 2).OneKindInstr (.ld 1 1 1 .weak .cta) ∧
    (mixP 2).OneKindInstr (.ld 2 2 1 .weak .cta) := by
  decide

/-- **`mixP 1` and `mixP 2` are not of one memory kind** (`Litmus.OneKind`,
decided), while their one-byte accesses alone would be. -/
theorem mixP_not_oneKind : ¬ (mixP 1).OneKind ∧ ¬ (mixP 2).OneKind := by decide

/-- **Without `Litmus.OneKind`, one byte is labelled with two memory kinds** (two
examples, `mixP 1` and `mixP 2`, decided): the wide load at the position 0 and the one-byte load
at the position 2 both access the byte `k`, labelled device memory at the first and group-local
memory at the second, so `posLabel_mem_eq`'s conclusion fails without its premise. -/
theorem mixP_mem :
    (posLabel (mixP 1) ⟨(0, 0), by decide⟩).Byte 1 ∧
    (posLabel (mixP 1) ⟨(0, 2), by decide⟩).Byte 1 ∧
    (posLabel (mixP 1) ⟨(0, 0), by decide⟩).mem = .device ∧
    (posLabel (mixP 1) ⟨(0, 2), by decide⟩).mem = .groupLocal ∧
    (posLabel (mixP 2) ⟨(0, 0), by decide⟩).Byte 2 ∧
    (posLabel (mixP 2) ⟨(0, 2), by decide⟩).Byte 2 ∧
    (posLabel (mixP 2) ⟨(0, 0), by decide⟩).mem = .device ∧
    (posLabel (mixP 2) ⟨(0, 2), by decide⟩).mem = .groupLocal := by
  unfold PTX.Label.Byte PTX.Label.IsMem PTX.Label.IsRead PTX.Label.IsWrite
  decide +kernel

/-- **A program of one memory kind for all its bytes is `Litmus.OneKind`** (`oneKind_of_const`,
every such program; here `lbP`, at the default `space`). -/
theorem lbP_oneKind : lbP.OneKind := Litmus.oneKind_of_const fun _ _ => rfl

end GPUCore.Frag.Test
