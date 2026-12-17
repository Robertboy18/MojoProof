module

public import GPUCore.Frag

/-!
# The fragment with computing registers (F1, `mm_hw`'s machine part)

GPUCore/Frag.lean's thread semantics `Frag.sem` loads bytes into registers and stores registers or
immediates; between two instructions it computes nothing (its instructions, GPUCore/FragProg.lean's
`Frag.Instr`, are loads, stores, barrier steps and fences). This module adds the arithmetic as a
second thread semantics, `Frag.csem`, without changing `Frag.Instr` (whose importers include the
release's lint tests and tests/reproduce): a program `CProg` is a fragment program `prog` with a
compute step `comp a pc`, a function of the register file applied by the thread `a` before it
issues the instruction at `pc` (after the reply to the instruction before is absorbed). Every
arithmetic over bytes is a compute step: a sum or product of registers, TorchLean's
`Kernel.Arithmetic` at bytes, a table. The labels, program order, reads-from and
coherence are the fragment program's; the bytes a store from a register writes are computed.

* `CProg`, `csem`, `CComplete`, `CRun`, `CRun.ccand`: the programs, the thread semantics, the runs
  (finite executions with an exit event per thread) and their candidates, as Frag.lean's `Run` and
  `Run.cand`, at `prog`'s labels, program order, reads-from, coherence and dependencies.
* `CProg.ofLitmus P`: the fragment program `P` with the compute step that changes nothing. Its
  thread semantics is `Frag.sem`'s (`csem_step_ofLitmus`, by `rfl`), and each run of `P` is a run
  of it with the same candidate (`Run.toC`, `toC_cand`): the fragment's programs embed.
* `cstep_ok`: a step of `csem` that does not fault keeps the thread, moves to the next position and
  issues the request of the instruction there with the computed registers.
* `crun_pos` (every program and run): the program is in bounds, and an equivalence `pos` of the
  run's events with the program's positions makes program order the order of a thread's positions
  and makes each event the step of its position's instruction at the registers `cregs`, which fold
  the compute steps over the replies of the thread's earlier positions (`crep`).
* `ccands_pos`, `ccands_of_run` (every program placed at the launch, run and Fence-SC order): the
  run's candidate `ccand` is a candidate of the fragment program, `Frag.Cands C.prog L`, so every
  theorem the fragment has about `Cands` (the contracts' coverage, `ptx95_covers`, `amd_covers`,
  the round programs' embeddings) holds of `ccand`, the computing run's candidate at the fragment
  program's dependencies (not the compute steps', see below); `ccands_pos` also gives each event's
  request at its position's computed registers.
* `cwriteByte`, `creplyByte`, `creply_rf`, `creply_init`, `cstore_byte`, `cregs_ld`: a read of a
  computing run returns the byte its reads-from source writes, or the initial byte; a store from
  the register `r` writes the computed register `cregs`; a load sets its destination to its reply.
* `absorb_keep`, `cregs_keep`, `cregs_keep_range`, `cregs_ld_keep`, `crep_at`, `crep_byte`: a
  register no load writes and no compute step changes over a range of positions keeps its value,
  and the reply `crep` at an event's position is the event's reply.

`CProg`, `csem`, `CRun`, `CRun.ccand`, `Run.toC`, `cstep_ok`, `crun_pos`, `ccands_pos` and
`ccands_of_run` are declared in GPUCore/Frag.lean since round 204, where
`cands_of_run` and `step_ok` are their instances at `CProg.ofLitmus`; this module keeps the bytes,
the registers' lemmas and the computed dependencies.

The labels, and so the candidate's events, program order, reads-from and coherence, are the
fragment program's whatever the compute steps (labels hold no bytes, `label_request`); a register
store's request carries the computed bytes (Frag.lean's `request`, `padTo size (regs r)`), which
the values the run reads and writes see. `CRun.ccand`'s dependencies are the fragment program's
`dataDep` (a store from the register a load wrote last), which does not follow the compute steps:
a compute step that reads other registers adds dependencies `dataDep` lacks, and one that ignores
its register removes some it has, so neither relation contains the other in general, and a
theorem over the candidates a contract allows at `dataDep` says nothing of a model at the
computed dependencies (round 203's claim that ignoring the compute steps only
enlarges the allowed set was false). The computed dependencies:

* `CProg.ReadsAlong C D`, `idOps`, `ofLitmus_reads`, `LoadsAt`, `cflow`: an operand declaration `D`
  that the compute steps read along, the identity one that `CProg.ofLitmus P` reads along, and
  the loads that flow into a register along `D` (transitively, through compute steps).
* `cregs_congr` (every program reading along `D`): a register is a function of the replies of
  the loads that flow into it.
* `evPos`, `cdep`, `CRun.dcand`: the dependency the compute steps induce and the candidate at it.
* `cdep_id`, `dcand_id`, `toC_dcand` (every program and run): at the identity operands `cdep` is
  `dataDep` and `dcand` is `ccand`, so the theorems over `ccand` hold over the computed candidate
  of every program whose compute steps read along `idOps` (the fragment's own, and
  GPUCoreTest/RoundsCompute.lean's computing copies, `cpL_reads`). The equalities hold at every
  program, but `dcand idOps` is the computed candidate only of a program reading along `idOps`;
  for one whose compute steps read other registers (a sum of loads), nothing here relates its
  candidate at `cdep` to `ccand`.
-/

@[expose] public section

namespace GPUCore.Frag

/-! ## The bytes a computing run reads and writes -/

/-- `cwriteByte R e ℓ`: the byte the computing run `R`'s access step `e` writes at `ℓ`, `0` when
it writes none there or is no access (as `writeByte`). -/
def cwriteByte {C : CProg} {L : Launch} (R : CRun C L) (e : R.1.E) (ℓ : ℕ) : UInt8 :=
  match R.1.ev e with
  | .step _ (.access [x]) _ => (x.writeAt ℓ).getD 0
  | _ => 0

/-- `creplyByte R e ℓ`: the byte at `ℓ` of the reply of the computing run `R`'s access step `e`,
`0` for any other event (as `replyByte`). -/
def creplyByte {C : CProg} {L : Launch} (R : CRun C L) (e : R.1.E) (ℓ : ℕ) : UInt8 :=
  match R.1.ev e with
  | .step _ (.access [x]) (some bs) => bs.getD (ℓ - x.addr) 0
  | _ => 0

/-- An access step of a computing run is one access (every program, launch, run and step). -/
theorem crun_access_one {C : CProg} {L : Launch} (R : CRun C L) {e : R.1.E} {a : ℕ}
    {as : List Acc} {y : Option (List UInt8)} (h : R.1.ev e = .step a (.access as) y) :
    ∃ x, as = [x] := by
  obtain ⟨t, st, rep, -, -, -, hst, -⟩ := R.1.follows
  rcases (cstep_ok (hst e _ _ _ h).1).2.2.2 with ⟨i, -, -, hr⟩ | ⟨-, -, hr⟩
  · exact request_one _ _ _ i as hr.symm
  · exact nomatch hr

/-- **A read of a computing run returns the byte its reads-from source writes** (every program,
launch, run, write, read and byte with `R.1.rf w r ℓ`), from the run's `ReadsFrom`. -/
theorem creply_rf {C : CProg} {L : Launch} (R : CRun C L) {w r : R.1.E} {ℓ : ℕ}
    (h : R.1.rf w r ℓ) : creplyByte R r ℓ = cwriteByte R w ℓ := by
  obtain ⟨⟨v, hwv⟩, hr, -⟩ := R.1.readsFrom.1 w r ℓ h
  obtain ⟨a, q, y, hev, -⟩ := R.2.2.1 r
  have hw : cwriteByte R w ℓ = v := by
    obtain ⟨a', q', y', hev', -⟩ := R.2.2.1 w
    rw [hev'] at hwv
    cases q' with
    | access as =>
      obtain ⟨x, rfl⟩ := crun_access_one R hev'
      have hx := writes_one.1 hwv
      simp only [cwriteByte, hev', hx, Option.getD_some]
    | _ => exact False.elim hwv
  cases q with
  | access as =>
    obtain ⟨val, hy, hval⟩ := R.1.readsFrom.2 r a as y hev
    obtain ⟨x0, rfl⟩ := crun_access_one R hev
    have hx := hr
    rw [hev] at hx
    obtain ⟨hw0, h1, h2⟩ : x0.write = false ∧ x0.addr ≤ ℓ ∧ ℓ < x0.addr + x0.size :=
      reads_one.1 hx
    have hrv : creplyByte R r ℓ = val ℓ := by
      subst hy
      simp only [creplyByte, hev, V, readAll, Acc.readList, hw0, List.append_nil,
        Bool.false_eq_true, ite_false, getD_range_map]
      split_ifs with hc
      · rw [Nat.add_sub_cancel' h1]
      · exact absurd (by omega) hc
    rw [hrv, hw]
    rcases hval ℓ hr with ⟨w', hw', hwr', huniq⟩ | ⟨hno, -⟩
    · exact ((huniq w v h hwv).2).symm
    · exact absurd h (hno w)
  | _ => rw [hev] at hr; exact False.elim hr

/-- **A read of a computing run from no write returns the initial byte** (every program, launch,
run and read `r` of `ℓ` with no reads-from source at `ℓ`). -/
theorem creply_init {C : CProg} {L : Launch} (R : CRun C L) {r : R.1.E} {ℓ : ℕ}
    (hr : (R.1.ev r).Reads ℓ) (hn : ∀ w, ¬ R.1.rf w r ℓ) :
    creplyByte R r ℓ = C.prog.init ℓ := by
  obtain ⟨a, q, y, hev, -⟩ := R.2.2.1 r
  cases q with
  | access as =>
    obtain ⟨val, hy, hval⟩ := R.1.readsFrom.2 r a as y hev
    obtain ⟨x0, rfl⟩ := crun_access_one R hev
    have hx := hr
    rw [hev] at hx
    obtain ⟨hw0, h1, h2⟩ : x0.write = false ∧ x0.addr ≤ ℓ ∧ ℓ < x0.addr + x0.size :=
      reads_one.1 hx
    have hrv : creplyByte R r ℓ = val ℓ := by
      subst hy
      simp only [creplyByte, hev, V, readAll, Acc.readList, hw0, List.append_nil,
        Bool.false_eq_true, ite_false, getD_range_map]
      split_ifs with hc
      · rw [Nat.add_sub_cancel' h1]
      · exact absurd (by omega) hc
    rw [hrv]
    rcases hval ℓ hr with ⟨w, hw, -⟩ | ⟨-, hinit⟩
    · exact absurd hw (hn w)
    · exact hinit
  | _ => rw [hev] at hr; exact False.elim hr

/-- **A store from a register writes the computed register** (every program, launch, run, `pos`
as `crun_pos` gives it, event at the store `.st addr size (.reg r) s sc` and `k < size`): the byte
it writes at `addr + k` is the byte `k` of the register `r` of `cregs` at its position. -/
theorem cstore_byte {C : CProg} {L : Launch} (R : CRun C L) (pos : R.1.E ≃ InstrPos C.prog)
    (hev : ∀ e, R.1.ev e = .step (pos e).1.1
      (creq C.prog (pos e).1.1 (pos e).1.2
        (cregs C (pos e).1.1 (crep R pos (pos e).1.1) (pos e).1.2))
      (evReply (R.1.ev e)))
    {e : R.1.E} {addr size r : ℕ} {s : PTX.Sem} {sc : PTX.Scope}
    (hi : (C.prog.instrs (pos e).1.1)[(pos e).1.2]? = some (.st addr size (.reg r) s sc))
    {k : ℕ} (hk : k < size) :
    cwriteByte R e (addr + k) =
      (cregs C (pos e).1.1 (crep R pos (pos e).1.1) (pos e).1.2 r).getD k 0 := by
  have he : R.1.ev e = .step (pos e).1.1 (.access [⟨true, addr, size, s, sc,
      padTo size (cregs C (pos e).1.1 (crep R pos (pos e).1.1) (pos e).1.2 r), (pos e).1.2⟩])
      (evReply (R.1.ev e)) := (hev e).trans (by simp only [creq, hi]; rfl)
  unfold cwriteByte
  rw [he]
  simp [Acc.writeAt, hk, padTo]

/-- **A load sets its destination to its reply** (every program, thread, position `j` holding
the load `.ld dst addr size s sc`, replies and register): the registers at `j + 1` are the
compute step at `j + 1` of the registers at `j` with the reply `y j` in `dst`. -/
theorem cregs_ld {C : CProg} {a j dst addr size : ℕ} {s : PTX.Sem} {sc : PTX.Scope}
    (y : ℕ → Option (List UInt8))
    (hi : (C.prog.instrs a)[j]? = some (.ld dst addr size s sc)) :
    cregs C a y (j + 1) =
      C.comp a (j + 1) (setReg (cregs C a y j) dst ((y j).getD [])) := by
  simp only [cregs, absorb, hi]

/-- **An instruction that loads no byte into a register keeps that register** (every program,
thread, position `j`, registers, reply and register `r` into which the instruction at `j` is no
load): `absorb` at `j + 1` leaves `r`. -/
theorem absorb_keep {P : Litmus} {a j r : ℕ} (regs : ℕ → List UInt8) (y : Option (List UInt8))
    (hi : ∀ addr size s sc, (P.instrs a)[j]? ≠ some (.ld r addr size s sc)) :
    absorb P a (j + 1) regs y r = regs r := by
  simp only [absorb]
  cases hx : (P.instrs a)[j]? with
  | none => rfl
  | some i =>
    cases i with
    | ld dst addr size s sc =>
      show setReg regs dst (y.getD []) r = regs r
      have hne : r ≠ dst := fun h => hi addr size s sc (by rw [h]; exact hx)
      simp [setReg, hne]
    | _ => rfl

/-- **A step that loads no byte into a register and computes nothing in it keeps it** (every
program, thread, replies, position `j` whose instruction is no load into `r`, and register `r`
that the compute step at `j + 1` keeps): `cregs` at `j + 1` and `j` agree at `r`. -/
theorem cregs_keep {C : CProg} {a j r : ℕ} (y : ℕ → Option (List UInt8))
    (hi : ∀ addr size s sc, (C.prog.instrs a)[j]? ≠ some (.ld r addr size s sc))
    (hc : ∀ regs, C.comp a (j + 1) regs r = regs r) :
    cregs C a y (j + 1) r = cregs C a y j r := by
  simp only [cregs]
  rw [hc, absorb_keep _ _ hi]

/-- **Steps that load no byte into a register and compute nothing in it keep it** (every
program, thread, replies, register `r`, start `j0` and count `d` such that no instruction at
`j0 ≤ j < j0 + d` is a load into `r` and the compute steps at `j0 < j ≤ j0 + d` keep `r`): `cregs`
at `j0 + d` and `j0` agree at `r` (`cregs_keep`). -/
theorem cregs_keep_range {C : CProg} {a r j0 : ℕ} (y : ℕ → Option (List UInt8)) :
    ∀ d, (∀ j, j0 ≤ j → j < j0 + d → ∀ addr size s sc,
        (C.prog.instrs a)[j]? ≠ some (.ld r addr size s sc)) →
      (∀ j, j0 < j → j ≤ j0 + d → ∀ regs, C.comp a j regs r = regs r) →
      cregs C a y (j0 + d) r = cregs C a y j0 r
  | 0, _, _ => rfl
  | d + 1, hn, hc => by
    rw [← Nat.add_assoc, cregs_keep y (hn _ (by omega) (by omega)) (hc _ (by omega) (by omega)),
      cregs_keep_range y d (fun j h1 h2 => hn j h1 (by omega)) (fun j h1 h2 => hc j h1 (by omega))]

/-- **A load's register after it** (every program, thread, replies, position `j` holding the load
`.ld r addr size s sc`, compute step at `j + 1` keeping `r`): `cregs` at `j + 1` holds the reply
`y j` in `r`. -/
theorem cregs_ld_keep {C : CProg} {a j r addr size : ℕ} {s : PTX.Sem} {sc : PTX.Scope}
    (y : ℕ → Option (List UInt8))
    (hi : (C.prog.instrs a)[j]? = some (.ld r addr size s sc))
    (hc : ∀ regs, C.comp a (j + 1) regs r = regs r) :
    cregs C a y (j + 1) r = (y j).getD [] := by
  rw [cregs_ld y hi, hc]
  simp [setReg]

/-- **The reply `crep` reads at an event's position is the event's** (every program, launch,
computing run, equivalence of its events with the positions, event). -/
theorem crep_at {C : CProg} {L : Launch} (R : CRun C L) (pos : R.1.E ≃ InstrPos C.prog)
    (e : R.1.E) : crep R pos (pos e).1.1 (pos e).1.2 = evReply (R.1.ev e) := by
  unfold crep
  rw [dite_eq_left (pos e).2]
  congr
  exact pos.symm_apply_eq.mpr rfl

/-- **A one-access step's reply bytes are `creplyByte`'s** (every program, launch, computing run,
event whose step is the access `x` with reply `y`, byte `ℓ`). -/
theorem crep_byte {C : CProg} {L : Launch} (R : CRun C L) {e : R.1.E} {a : ℕ} {x : Acc}
    {y : Option (List UInt8)} (hev : R.1.ev e = .step a (.access [x]) y) (ℓ : ℕ) :
    ((evReply (R.1.ev e)).getD []).getD (ℓ - x.addr) 0 = creplyByte R e ℓ := by
  simp only [creplyByte, hev, evReply]
  cases y <;> simp

/-! ## The dependencies the compute steps induce

`CRun.ccand`'s dependencies are the fragment program's `dataDep`: the last load into the register
a store reads, with no compute step in view. A compute step may read other registers (a sum of two
loads) or none (a constant), so that relation may miss a load the stored bytes come from and may
hold a load they do not. The relation below follows the compute steps: an operand declaration
`D a j r q` (the compute step of the thread `a` at the position `j` may read the register `q` to
give the register `r`), sound when the compute step reads nothing else (`CProg.ReadsAlong`), and the
loads that flow into a register along it (`cflow`). -/

/-- **The compute step of `C` reads its registers along `D`**: the register `r` that the compute
step of the thread `a` at the position `j` gives is a function of the registers `q` with
`D a j r q`. -/
def CProg.ReadsAlong (C : CProg) (D : ℕ → ℕ → ℕ → ℕ → Prop) : Prop :=
  ∀ a j (regs regs' : ℕ → List UInt8) r, (∀ q, D a j r q → regs q = regs' q) →
    C.comp a j regs r = C.comp a j regs' r

/-- The operand declaration of a compute step that gives each register from itself alone. -/
def idOps : ℕ → ℕ → ℕ → ℕ → Prop := fun _ _ r q => q = r

/-- **The compute step that changes nothing reads each register from itself** (every program). -/
theorem ofLitmus_reads (P : Litmus) : (CProg.ofLitmus P).ReadsAlong idOps :=
  fun _ _ _ _ r h => h r rfl

/-- The instruction at the position `k` of the thread `a` of `P` is a load into `q`. -/
def LoadsAt (P : Litmus) (a k q : ℕ) : Prop :=
  ∃ addr size s sc, (P.instrs a)[k]? = some (.ld q addr size s sc)

/-- **The loads that flow into a register**: `cflow P D a k r m` when the register `r` at the
position `k` of the thread `a` (the registers its instruction reads, `cregs`) may hold bytes of
the reply to the load at the position `m`, along the operand declaration `D`: the compute step at
`k` reads some `q` (`D a k r q`) that the load at `k - 1` wrote (then `m = k - 1`), or that it did
not write and into which the load at `m` flows at `k - 1`. -/
def cflow (P : Litmus) (D : ℕ → ℕ → ℕ → ℕ → Prop) (a : ℕ) : ℕ → ℕ → ℕ → Prop
  | 0, _, _ => False
  | k + 1, r, m => ∃ q, D a (k + 1) r q ∧
      ((LoadsAt P a k q ∧ m = k) ∨ (¬ LoadsAt P a k q ∧ cflow P D a k q m))

/-- **A register is a function of the loads that flow into it** (every program reading along
`D`, thread, pair of reply sequences, position and register): replies that agree at every load
flowing into the register `r` at `k` (`cflow`) give it the same value in `cregs`. So `cflow`
holds every load whose reply the register's bytes depend on. -/
theorem cregs_congr {C : CProg} {D : ℕ → ℕ → ℕ → ℕ → Prop} (hD : C.ReadsAlong D) (a : ℕ)
    {y y' : ℕ → Option (List UInt8)} :
    ∀ k r, (∀ m, cflow C.prog D a k r m → y m = y' m) → cregs C a y k r = cregs C a y' k r
  | 0, _, _ => rfl
  | k + 1, r, h => by
    simp only [cregs]
    refine hD a (k + 1) _ _ r fun q hq => ?_
    by_cases hl : LoadsAt C.prog a k q
    · obtain ⟨addr, size, s, sc, hi⟩ := hl
      have hy := h k ⟨q, hq, .inl ⟨⟨addr, size, s, sc, hi⟩, rfl⟩⟩
      simp [absorb, hi, setReg, hy]
    · have hn : ∀ addr size s sc, (C.prog.instrs a)[k]? ≠ some (.ld q addr size s sc) :=
        fun addr size s sc hi => hl ⟨addr, size, s, sc, hi⟩
      rw [absorb_keep _ _ hn, absorb_keep _ _ hn]
      exact cregs_congr hD a k q fun m hm => h m ⟨q, hq, .inr ⟨hl, hm⟩⟩

/-- **Along the identity operands the loads flowing into a register are its last load**
(every program, thread, position, register and load position): `cflow P idOps a k r m` exactly
when `m < k`, the instruction at `m` loads into `r`, and none between `m` and `k` does. -/
theorem cflow_id (P : Litmus) (a : ℕ) : ∀ k r m, cflow P idOps a k r m ↔
    m < k ∧ LoadsAt P a m r ∧ ∀ j, m < j → j < k → ¬ LoadsAt P a j r
  | 0, r, m => by simp [cflow]
  | k + 1, r, m => by
    simp only [cflow, idOps, exists_eq_left, cflow_id P a k r m]
    constructor
    · rintro (⟨hl, rfl⟩ | ⟨hn, h1, h2, h3⟩)
      · exact ⟨Nat.lt_succ_self _, hl, fun j h1 h2 => absurd h2 (by omega)⟩
      · refine ⟨Nat.lt_succ_of_lt h1, h2, fun j hj hj' => ?_⟩
        rcases Nat.lt_succ_iff_lt_or_eq.mp hj' with hj' | rfl
        · exact h3 j hj hj'
        · exact hn
    · rintro ⟨h1, h2, h3⟩
      rcases Nat.lt_succ_iff_lt_or_eq.mp h1 with h1 | rfl
      · exact .inr ⟨h3 k h1 (Nat.lt_succ_self _), h1, h2,
          fun j hj hj' => h3 j hj (Nat.lt_succ_of_lt hj')⟩
      · exact .inl ⟨h2, rfl⟩

/-- The thread and instruction position of an access step, none for any other event. -/
def evPos : Event V → Option (ℕ × ℕ)
  | .step a (.access [x]) _ => some (a, x.pc)
  | _ => none

/-- An instruction's access is at its position (every instructions, position, registers,
instruction, thread and reply). -/
theorem evPos_request {is : List Instr} {pc : ℕ} {regs : ℕ → List UInt8} {i : Instr} {a : ℕ}
    {y : Option (List UInt8)} {p : ℕ × ℕ}
    (h : evPos (.step a (request is pc regs i) y) = some p) : p = (a, pc) := by
  cases i with
  | ld dst addr size s sc =>
    change some (a, pc) = some p at h
    exact (Option.some_inj.mp h).symm
  | st addr size src s sc =>
    change some (a, pc) = some p at h
    exact (Option.some_inj.mp h).symm
  | arrive id => exact nomatch h
  | wait id => exact nomatch h
  | fence s sc => exact nomatch h

/-- **The dependency the compute steps induce**, at the operand declaration `D`:
a load `w` before a store `e` of the same thread from a register `r` into which the load at `w`'s
position flows at `e`'s position (`cflow`). -/
def cdep (P : Litmus) (D : ℕ → ℕ → ℕ → ℕ → Prop) {E : Type} (ev : E → Event V)
    (po : E → E → Prop) (w e : E) : Prop :=
  po w e ∧ ∃ a m k r, evPos (ev w) = some (a, m) ∧ evPos (ev e) = some (a, k) ∧
    storeSrc P (ev e) = some r ∧ cflow P D a k r m

/-- **The candidate of a computing run at the computed dependencies** (every program, launch, run,
operand declaration and Fence-SC order): `CRun.ccand` with `cdep` as both dependency relations. -/
def CRun.dcand {C : CProg} {L : Launch} (R : CRun C L) (D : ℕ → ℕ → ℕ → ℕ → Prop)
    (sc : R.1.E → R.1.E → Prop) : PTX.Cand :=
  { R.ccand sc with
    dep := cdep C.prog D R.1.ev R.1.po
    sdep := cdep C.prog D R.1.ev R.1.po }

/-- **At the identity operands the computed dependency is `dataDep`** (every program, launch,
computing run and pair of events): `cdep C.prog idOps` and `dataDep C.prog` agree on the run's
events (`crun_pos`, `cflow_id`). -/
theorem cdep_id {C : CProg} {L : Launch} (R : CRun C L) (w e : R.1.E) :
    cdep C.prog idOps R.1.ev R.1.po w e ↔ dataDep C.prog R.1.ev R.1.po w e := by
  obtain ⟨-, pos, hpo, hev⟩ := crun_pos R
  have hld : ∀ x r, loadDst C.prog (R.1.ev x) = some r ↔
      LoadsAt C.prog (pos x).1.1 (pos x).1.2 r := by
    intro x r
    rw [hev x]
    unfold creq
    split
    next i hi => exact loadDst_request hi _ _ r
    next hn => simp [loadDst, LoadsAt, hn]
  have hst : ∀ x r, storeSrc C.prog (R.1.ev x) = some r →
      ∃ addr size s sc, (C.prog.instrs (pos x).1.1)[(pos x).1.2]? =
        some (.st addr size (.reg r) s sc) := by
    intro x r h
    rw [hev x] at h
    unfold creq at h
    split at h
    next i hi => exact (storeSrc_request hi _ _ r).1 h
    next hn => simp [storeSrc] at h
  have hpos : ∀ x p, evPos (R.1.ev x) = some p → p = (pos x).1 := by
    intro x p h
    rw [hev x] at h
    unfold creq at h
    split at h
    next i hi => exact evPos_request h
    next hn => exact nomatch h
  have hpld : ∀ x r, LoadsAt C.prog (pos x).1.1 (pos x).1.2 r →
      evPos (R.1.ev x) = some (pos x).1 := by
    rintro x r ⟨addr, size, s, sc, hi⟩
    rw [hev x]
    simp only [creq, hi]
    rfl
  have hpst : ∀ x r, storeSrc C.prog (R.1.ev x) = some r → evPos (R.1.ev x) = some (pos x).1 := by
    intro x r h
    obtain ⟨addr, size, s, sc, hi⟩ := hst x r h
    rw [hev x]
    simp only [creq, hi]
    rfl
  constructor
  · rintro ⟨hp, a, m, k, r, hw, he, hs, hf⟩
    have hw' := hpos w _ hw
    have he' := hpos e _ he
    obtain ⟨h1, h2, h3⟩ := (cflow_id C.prog a k r m).1 hf
    have ha : (pos w).1.1 = a := (congrArg Prod.fst hw').symm
    have hm : (pos w).1.2 = m := (congrArg Prod.snd hw').symm
    have ha' : (pos e).1.1 = a := (congrArg Prod.fst he').symm
    have hk : (pos e).1.2 = k := (congrArg Prod.snd he').symm
    refine ⟨hp, r, (hld w r).2 (by rw [ha, hm]; exact h2), hs, fun x hx hx' hl => ?_⟩
    obtain ⟨g1, g2⟩ := (hpo w x).1 hx
    obtain ⟨g3, g4⟩ := (hpo x e).1 hx'
    have hl' := (hld x r).1 hl
    rw [← g1, ha] at hl'
    exact h3 _ (hm ▸ g2) (hk ▸ g4) hl'
  · rintro ⟨hp, r, hl, hs, hn⟩
    obtain ⟨g1, g2⟩ := (hpo w e).1 hp
    refine ⟨hp, (pos w).1.1, (pos w).1.2, (pos e).1.2, r, hpld w r ((hld w r).1 hl), ?_, hs, ?_⟩
    · exact (hpst e r hs).trans (congrArg some (Prod.ext g1.symm rfl))
    · refine (cflow_id C.prog _ _ r _).2 ⟨g2, (hld w r).1 hl, fun j hj hj' hlj => ?_⟩
      have hb : (pos w).1.1 < C.prog.threads.length ∧
          j ≤ (C.prog.instrs (pos w).1.1).length := by
        refine ⟨(pos w).2.1, ?_⟩
        have := (pos e).2.2
        rw [← g1] at this
        omega
      have hx : pos (pos.symm ⟨((pos w).1.1, j), hb⟩) = ⟨((pos w).1.1, j), hb⟩ :=
        pos.apply_symm_apply _
      refine hn (pos.symm ⟨((pos w).1.1, j), hb⟩) ((hpo _ _).2 ?_) ((hpo _ _).2 ?_)
        ((hld _ r).2 ?_)
      · rw [hx]; exact ⟨rfl, hj⟩
      · rw [hx]; exact ⟨g1, hj'⟩
      · rw [hx]; exact hlj

/-- **At the identity operands the computed candidate is `ccand`** (every program, launch,
computing run and Fence-SC order; `cdep_id`): for a program whose compute steps read each
register from itself alone (`CProg.ReadsAlong C idOps`: `CProg.ofLitmus P`, `ofLitmus_reads`), the
candidate at the dependencies the compute steps induce is `ccand`, a candidate of the fragment
program (`ccands_of_run`). -/
theorem dcand_id {C : CProg} {L : Launch} (R : CRun C L) (sc : R.1.E → R.1.E → Prop) :
    R.dcand idOps sc = R.ccand sc := by
  have h : cdep C.prog idOps R.1.ev R.1.po = dataDep C.prog R.1.ev R.1.po := by
    funext w e
    exact propext (cdep_id R w e)
  exact congrArg (fun d : R.1.E → R.1.E → Prop =>
    ({ R.ccand sc with dep := d, sdep := d } : PTX.Cand)) h

/-- **The embedded run's computed candidate is the run's** (every fragment program, launch, run
and Fence-SC order): `dcand_id` at `Run.toC`, `toC_cand`. -/
theorem toC_dcand {P : Litmus} {L : Launch} (R : Run P L) (sc : R.1.E → R.1.E → Prop) :
    R.toC.dcand idOps sc = R.cand sc :=
  (dcand_id R.toC sc).trans (toC_cand R sc)

end GPUCore.Frag
