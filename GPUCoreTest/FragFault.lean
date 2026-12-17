module

public import GPUCore.FragFault
public import GPUCoreTest.Frag

/-!
# The faulting runs of a PTX fragment's programs

Tests of GPUCore/FragFault.lean, at a faulting program and at a fault-free one:
* `fP` at `lbL`: `t0` writes 1 to the byte 0 and then reads the byte 1, out of the one byte, so it
  faults; `t1` reads the byte 0. Its cut (`fP_cut`) keeps `t0`'s write and `t1`'s read; `fX`, the
  candidate of the cut in which `t1` reads the initial byte, is in `Cands fP.cut lbL` (`f_cands`),
  so (`f_frun`, by `frun_of_cands`) the candidate of a faulting run of `fP`, in which `t0` faults
  and `t1` does not. `fP` has no run (`f_no_run`): only faulting runs represent it. The candidate
  of every faulting run of `fP` is one of its cut (`f_frun_cands`, by `cands_of_frun`), and `fX`
  is one again from `f_frun`'s faulting run (`f_cands_back`, by `fcands_iff`).
* audit 173 H3's `h3P` at `oneL`, whose one thread faults at its first instruction: its cut has
  no instruction (`h3_cut`), `h3X`, its exit alone, is in `Cands h3P.cut oneL` (`h3_cands`), and
  `h3_frun` gives a faulting run of `h3P` whose thread faults, where `h3_no_run` has no run;
  `h3_cands_back` gets `h3X` back from it (`fcands_iff`).
* misaligned accesses (PTX ISA §6.4.1), at two sizes: `ma2P`'s two-byte store at the address 1
  and `ma4P`'s four-byte load at the address 2, each within the program's bytes, are not in
  bounds, the cut drops them, and neither program has a run at `oneL` (`ma_faults`, by
  `no_run_of_not_inBounds`); the same accesses at the aligned addresses 2 and 4 are in bounds
  (`al_inBounds`).
* misaligned weak accesses, at the same two sizes: `mw2P` and `mw4P`, `ma2P` and
  `ma4P` with weak accesses, fault the same way (`mw_faults`), and each misaligned access is a
  memory operation whose label is not strong, which HSA-3.3.2-ALIGN (`PTX.Cand.HsaUnaligned`) does
  not count: the fault is the fragment's policy, not HSA's.
* load buffering's `lbP` at `lbL`, in bounds: its cut is itself, its weak candidate `lbX` is in
  `Cands lbP.cut lbL` (`lb_cut_cands`), and `lb_frun` gives a faulting run of `lbP` isomorphic to
  it with no fault.
-/

@[expose] public section

namespace GPUCore.Frag.FaultTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test

/-! ### A program with a faulting thread and a fault-free one -/

/-- A program of two threads and one byte: `t0` writes 1 to the byte 0, then reads one byte at
the address 1, out of bounds; `t1` reads the byte 0; all relaxed at GPU scope, both of the CTA 0
at the device 0. -/
def fP : Litmus where
  threads :=
    [[.st 0 1 (.imm [1]) .relaxed .gpu, .ld 0 1 1 .relaxed .gpu], [.ld 0 0 1 .relaxed .gpu]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 1

/-- `fP` is not in bounds: `t0`'s read is past the one byte. -/
theorem fP_not_inBounds : ¬ fP.InBounds := by decide

/-- **`fP` cut at its faults**: `t0` keeps its write, `t1` its read. -/
theorem fP_cut :
    fP.cut.threads = [[.st 0 1 (.imm [1]) .relaxed .gpu], [.ld 0 0 1 .relaxed .gpu]] := by
  decide

/-- **`fP` has no run at `lbL`**, as it is not in bounds (`no_run_of_not_inBounds`). -/
theorem f_no_run : IsEmpty (Run fP lbL) := no_run_of_not_inBounds (by decide) fP_not_inBounds

/-- The candidate of `fP`'s cut in which `t1` reads the initial byte: its positions labelled by
`posLabel`, program order by position within a thread, and no reads-from, coherence, Fence-SC
order or dependency. -/
def fX : PTX.Cand where
  E := InstrPos fP.cut
  lab := posLabel fP.cut
  po e e' := e.1.1 = e'.1.1 ∧ e.1.2 < e'.1.2
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No instruction of `fP`'s cut is a store of a register's bytes. -/
theorem f_noRegSt (a i addr size r : ℕ) (s : PTX.Sem) (sc : PTX.Scope) :
    (fP.cut.instrs a)[i]? ≠ some (.st addr size (.reg r) s sc) := by
  intro h
  rcases a with _ | _ | a <;> rcases i with _ | _ | i <;> simp [Litmus.instrs, fP_cut] at h

/-- **`fX` is a candidate of `fP`'s cut** (`Cands`, at `lbL`). -/
theorem f_cands : Cands fP.cut lbL fX :=
  ⟨(Litmus.cut_placed fP lbL).2 (by decide), fP.cut_inBounds, Equiv.refl _, fun _ => rfl,
    fun _ _ => Iff.rfl, fun _ _ _ h => h.elim, fun _ _ _ _ h => h.elim, fun _ _ h => h.elim,
    fun _ _ => Iff.rfl, fun _ _ => ⟨False.elim, fun ⟨_, r, _, ⟨addr, size, s, sc, h⟩, _⟩ =>
      f_noRegSt _ _ addr size r s sc h⟩⟩

/-- **A faulting run of `fP` with `fX` as its candidate** (one example, `fP` at `lbL`): the
candidate of a faulting run of `fP` (`frun_of_cands`) is isomorphic to `fX`, its thread `t0` faults
and its thread `t1` does not. -/
theorem f_frun :
    ∃ (R : FRun fP lbL) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.fcand sc) fX) ∧
      (∃ e f, R.1.ev e = .fault 0 f) ∧ ¬ ∃ e f, R.1.ev e = .fault 1 f := by
  obtain ⟨R, sc, i, hf⟩ := frun_of_cands f_cands
  exact ⟨R, sc, i, (hf 0 (by decide)).2 (by decide), fun h => absurd ((hf 1 (by decide)).1 h)
    (by decide)⟩

/-- **The candidate of every faulting run of `fP` is a candidate of its cut** (every faulting run
of `fP` at `lbL` and every Fence-SC order; `cands_of_frun` at `fP`). -/
theorem f_frun_cands (R : FRun fP lbL) (sc : R.1.E → R.1.E → Prop) :
    Cands fP.cut lbL (R.fcand sc) :=
  cands_of_frun (by decide) R sc

/-- **`fX` back from `f_frun`'s faulting run** (one example; `fcands_iff` at `fP` and `lbL`, from
right to left): a candidate isomorphic to the candidate of a faulting run of `fP`, in which `t0`
faults, is a candidate of `fP`'s cut. -/
theorem f_cands_back : Cands fP.cut lbL fX := by
  obtain ⟨R, sc, i, -, -⟩ := f_frun
  exact (fcands_iff (by decide)).2 ⟨R, sc, i⟩

/-! ### Audit 173 H3's program -/

/-- **`h3P` cut at its fault** has no instruction. -/
theorem h3_cut : h3P.cut.threads = [[]] := by decide

/-- No thread of `h3P`'s cut has an instruction. -/
theorem h3_instrs (a : ℕ) : h3P.cut.instrs a = [] := by
  rcases a with _ | a
  · decide
  · simp [Litmus.instrs, h3_cut]

/-- The candidate of `h3P`'s cut: its one position, the exit, labelled by `posLabel`, and no
relation. -/
def h3X : PTX.Cand where
  E := InstrPos h3P.cut
  lab := posLabel h3P.cut
  po e e' := e.1.1 = e'.1.1 ∧ e.1.2 < e'.1.2
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **`h3X` is a candidate of `h3P`'s cut** (`Cands`, at `oneL`). -/
theorem h3_cands : Cands h3P.cut oneL h3X :=
  ⟨(Litmus.cut_placed h3P oneL).2 h3P_placed, h3P.cut_inBounds, Equiv.refl _, fun _ => rfl,
    fun _ _ => Iff.rfl, fun _ _ _ h => h.elim, fun _ _ _ _ h => h.elim, fun _ _ h => h.elim,
    fun _ _ => Iff.rfl, fun _ _ => ⟨False.elim, fun ⟨_, _, ⟨_, _, _, _, h⟩, _⟩ => by
      simp [h3_instrs] at h⟩⟩

/-- **A faulting run of `h3P`** (one example, `h3P` at `oneL`): the candidate of a faulting run
of `h3P` (`frun_of_cands`) is isomorphic to `h3X`, and its one thread faults; `h3P` has no run
(`h3_no_run`). -/
theorem h3_frun :
    ∃ (R : FRun h3P oneL) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.fcand sc) h3X) ∧
      ∃ e f, R.1.ev e = .fault 0 f := by
  obtain ⟨R, sc, i, hf⟩ := frun_of_cands h3_cands
  exact ⟨R, sc, i, (hf 0 (by decide)).2 (by decide)⟩

/-- **`h3X` back from `h3_frun`'s faulting run** (one example; `fcands_iff` at `h3P` and `oneL`,
from right to left), in which the one thread faults at its first instruction. -/
theorem h3_cands_back : Cands h3P.cut oneL h3X := by
  obtain ⟨R, sc, i, -⟩ := h3_frun
  exact (fcands_iff h3P_placed).2 ⟨R, sc, i⟩

/-! ### A fault-free program -/

/-- **Load buffering's weak candidate is a candidate of `lbP`'s cut**: `lbP` is in bounds, so its
cut is itself (`Litmus.cut_eq`). -/
theorem lb_cut_cands : Cands lbP.cut lbL lbX := by
  rw [Litmus.cut_eq lbP_inBounds]
  exact lb_cands

/-- **A faulting run of `lbP` with no fault** (one example, `lbP` at `lbL`): the candidate of a
faulting run of `lbP` (`frun_of_cands`) is isomorphic to `lbX`, and no event of it is a fault. -/
theorem lb_frun :
    ∃ (R : FRun lbP lbL) (sc : R.1.E → R.1.E → Prop), Nonempty (PTX.Cand.Iso (R.fcand sc) lbX) ∧
      ∀ e a f, R.1.ev e ≠ .fault a f := by
  obtain ⟨R, sc, i, hf⟩ := frun_of_cands lb_cut_cands
  refine ⟨R, sc, i, fun e a f he => ?_⟩
  rcases R.2.2.1 e with ⟨a', r, y, he', -⟩ | ⟨a', f', he', ha'⟩
  · rw [he] at he'
    exact nomatch he'
  · rw [he] at he'
    cases he'
    have := (hf a ha').1 ⟨e, f, he⟩
    rw [Litmus.cut_eq lbP_inBounds] at this
    exact lt_irrefl _ this

/-! ### A misaligned access faults -/

/-- A program of one thread and four bytes: a two-byte relaxed store at the address 1, within the
bytes and not a multiple of 2. -/
def ma2P : Litmus where
  threads := [[.st 1 2 (.imm [1, 2]) .relaxed .gpu]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 4

/-- A program of one thread and eight bytes: a one-byte relaxed store at the address 0, then a
four-byte relaxed load at the address 2, within the bytes and not a multiple of 4. -/
def ma4P : Litmus where
  threads := [[.st 0 1 (.imm [1]) .relaxed .gpu, .ld 0 2 4 .relaxed .gpu]]
  pos t := (0, 0, 0, t)
  init _ := 0
  bytes := 8

/-- **A misaligned access faults** (two examples, of two and four bytes, at `oneL`): `ma2P` and
`ma4P` are not in bounds, each cut drops the misaligned access and keeps what comes before it, and
neither has a run (`no_run_of_not_inBounds`). -/
theorem ma_faults :
    ¬ ma2P.InBounds ∧ ma2P.cut.threads = [[]] ∧ IsEmpty (Run ma2P oneL) ∧
      ¬ ma4P.InBounds ∧ ma4P.cut.threads = [[.st 0 1 (.imm [1]) .relaxed .gpu]] ∧
      IsEmpty (Run ma4P oneL) :=
  ⟨by decide, by decide, no_run_of_not_inBounds (by decide) (by decide), by decide, by decide,
    no_run_of_not_inBounds (by decide) (by decide)⟩

/-- **The aligned controls are in bounds**: `ma2P` and `ma4P` with their misaligned access moved to
the aligned addresses 2 and 4. -/
theorem al_inBounds :
    ({ ma2P with threads := [[.st 2 2 (.imm [1, 2]) .relaxed .gpu]] } : Litmus).InBounds ∧
      ({ ma4P with threads := [[.st 0 1 (.imm [1]) .relaxed .gpu, .ld 0 4 4 .relaxed .gpu]] } :
        Litmus).InBounds := by
  decide

/-- `ma2P` with its store weak. -/
def mw2P : Litmus := { ma2P with threads := [[.st 1 2 (.imm [1, 2]) .weak .gpu]] }

/-- `ma4P` with its accesses weak. -/
def mw4P : Litmus :=
  { ma4P with threads := [[.st 0 1 (.imm [1]) .weak .gpu, .ld 0 2 4 .weak .gpu]] }

/-- **A misaligned weak access faults in the fragment's fault model** (two examples,
of two and four bytes, at `oneL`): `mw2P` and `mw4P` are not in bounds, each cut drops the
misaligned access and keeps what comes before it, and neither has a run
(`no_run_of_not_inBounds`). The label of each misaligned access (`posLabel`) is a memory operation
at an address that is not a multiple of its size, and is not strong (`PTX.Label.Strong`), so
HSA-3.3.2-ALIGN (`PTX.Cand.HsaUnaligned`, strong accesses only) does not count it: its fault is the
fragment's policy, the one `famd_covers` covers, not HSA's (HSA 1.2 §3.3.2). -/
theorem mw_faults :
    ¬ mw2P.InBounds ∧ mw2P.cut.threads = [[]] ∧ IsEmpty (Run mw2P oneL) ∧
      ¬ mw4P.InBounds ∧ mw4P.cut.threads = [[.st 0 1 (.imm [1]) .weak .gpu]] ∧
      IsEmpty (Run mw4P oneL) ∧
      ∀ l ∈ [posLabel mw2P ⟨(0, 0), by decide, by decide⟩,
        posLabel mw4P ⟨(0, 1), by decide, by decide⟩],
        l.IsMem ∧ ¬ l.Strong ∧ l.addr % l.size ≠ 0 :=
  ⟨by decide, by decide, no_run_of_not_inBounds (by decide) (by decide), by decide, by decide,
    no_run_of_not_inBounds (by decide) (by decide), by
      unfold PTX.Label.IsMem PTX.Label.IsRead PTX.Label.IsWrite PTX.Label.Strong; decide⟩

end GPUCore.Frag.FaultTest
