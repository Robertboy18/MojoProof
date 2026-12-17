module

public import GPUCoreTest.RoundsOut

/-! # Memory kinds and the vendor models: the copy with group-local scratch (audit 196 item 3)

* `withMem X f`: the candidate `X` with the memory kind (`PTX.Label.mem`) of each event's label
  replaced by `f`; events, the other label fields and every relation unchanged.
* `withMem_allowed`, `withMem_amd`, `withMem_sc` (every candidate `X`, kinds `f` and options `o`):
  PTX95 allows `withMem X f` at `o` exactly when it allows `X` at `o`, and `withMem X f` is
  HSA-consistent, SC-consistent, exactly when `X` is. PTX95 reads a label's kind only in
  R-RMW-SERIAL (`Cand.SerialPair`), which it states for every kind; the HSA model and SC read no
  kind.
* `glL md n m I`: `copy_reg`'s program `rgL md n m I` with its scratch bytes `n` to `n + m - 1`
  group-local (`MemKind.groupLocal`) and its input bytes device memory; `glO md n m I` the same
  for `copy_out`'s `roL md n m I`, whose output bytes are its input bytes.
* `cands_dev` (every program `P` all of whose bytes are device memory, kinds `s`, launch and
  candidate): a candidate of `P` with the kinds `s` is, with its kinds set to device memory, a
  candidate of `P`. `gl_cands` and `glo_cands`: so every candidate of `glL md n m I`, of
  `glO md n m I`, is a candidate of `rgL md n m I`, of `roL md n m I`, that PTX95 allows at each
  option, and the HSA model and SC allow, exactly when they allow the group-local one.
* `runDev s R` (B416): a run `R` of `P` with the kinds `s` read as a run of `P`, the
  same events and relations (`Frag.sem` reads no kind); `runDev_iso`: its candidate is
  isomorphic (`Cand.Iso`, the identity on events) to `R`'s with every kind set to device memory
  when every byte of `P` is device memory; `dev_runs`: PTX95 at each option, the HSA model and SC
  allow the candidate of `runDev s R` exactly when they allow `R`'s, and the two runs' replies
  and written bytes are the same. `glDev` and `gloDev`: `runDev` at `glL` and `glO`.
* `copy_reg_gl` and `copy_out_gl` (`copy_reg`'s and `copy_out`'s premises, `m ≥ n`): `GlAll` and
  `GloAll`, `RegAll` and `OutAll` over the runs of `glL` and `glO`: on every run of `glL 1 n m I`
  (of `glO 1 n m I`) whose candidate PTX95 allows at an option or is SC-consistent, and every run
  of `glL 2 n m I` (of `glO 2 n m I`) whose candidate the HSA model allows, the entry `i` of
  TorchLean's output is the byte the run's mirrored load of the lane `i` returns (that the output
  store of the lane `i` writes), with the embedding of `rgR n` (`roR n`) into the candidate of
  `glDev R` (`gloDev R`), whose labels are `R`'s with device kinds.
* `runSp s R`: a run of `P` read as a run of `P` with the kinds `s`, the inverse
  of `runDev` (`runDev_runSp`); `cand_dev`: a run's candidate with device kinds is the candidate
  of its `runDev`; `terminates_dev`, `embeds_dev`, `barSW_dev`, `hsaBarSync_dev`: termination,
  `CandEmbeds` and the barrier synchronizations carry between the two.
* `copy_reg_glE` (`copy_reg`'s premises): `copy_reg` in full over `glL`: `runBlock`'s equation;
  at `n ≤ m`, `GlAll` and `GlOwn`, the embedding of `rgR n` into the candidate of the run of
  `glL` itself (its labels with the group-local kinds); at `m < n`, no candidate of `glL md n m I`
  in `Frag.Cands`. `copy_out_glE` (`copy_out`'s premises): `GloAll`, `GloOwn`, and the
  terminating runs of `glO 1 n m I` (PTX95 allows it at every option) and of `glO 2 n m I` (the
  HSA model allows it) at `ringL n` with `OutVal` and TorchLean's output (`runSp` of
  `copy_out`'s runs). Not restated for `glL`: `copy_dst` and the negative controls.
* `relab s l`: the label `l` with the kind of an access `s` at its
  address; `evLabel_sp`, `posLabel_sp`: a label of `P` with the kinds `s` is `relab s` of the label
  of `P`; `lab_sp`: an equivalence of a run's events with `P`'s positions that preserves labels
  preserves them between `runSp s R` and `P` with the kinds `s`; `posLabel_ldMem`,
  `posLabel_stMem`: a load's, a store's, label has its address's kind; `hsaRace_dev`,
  `readsInit_dev`: races and reads from no write carry between `runDev s R` and `R`.
  GPUCoreTest/RoundsVendor.lean states `copy_dst`, `DstDone` and the controls over `glO` with
  them (`copy_dst_glo`, `glo_stale`, `glo_obarW`).
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-- The candidate `X` with the memory kind of the label of each event `e` replaced by `f e`. -/
def withMem (X : PTX.Cand) (f : X.E → MemKind) : PTX.Cand :=
  { X with lab := fun e => { X.lab e with mem := f e } }

/-- **PTX95 does not read memory kinds but per kind** (every candidate `X`, kinds `f` and options
`o`): PTX95 allows `withMem X f` at `o` exactly when it allows `X` at `o`. Every clause but
R-RMW-SERIAL reads no kind; R-RMW-SERIAL is stated at every kind (`∀ k, X.RmwSerial k`), and a
serial pair on the kind `k` of `X` is one on `f a` of `withMem X f`. -/
theorem withMem_allowed (X : PTX.Cand) (f : X.E → MemKind) (o : PTXOptions) :
    (withMem X f).Allowed o ↔ X.Allowed o := by
  refine and_congr Iff.rfl (and_congr Iff.rfl (and_congr Iff.rfl (and_congr Iff.rfl
    (and_congr Iff.rfl (and_congr ?_ Iff.rfl)))))
  constructor
  · intro h k a b hp
    obtain ⟨h1, h2, h3, h4, h5, h6, -⟩ := hp
    exact h (f a) a b ⟨h1, h2, h3, h4, h5, h6, rfl⟩
  · intro h k a b hp
    obtain ⟨h1, h2, h3, h4, h5, h6, -⟩ := hp
    exact h (X.lab a).mem a b ⟨h1, h2, h3, h4, h5, h6, rfl⟩

/-- **The HSA model reads no memory kind** (every candidate `X` and kinds `f`). -/
theorem withMem_amd (X : PTX.Cand) (f : X.E → MemKind) :
    (withMem X f).AMDConsistent ↔ X.AMDConsistent := Iff.rfl

/-- **SC reads no memory kind** (every candidate `X` and kinds `f`). -/
theorem withMem_sc (X : PTX.Cand) (f : X.E → MemKind) :
    (withMem X f).SCConsistent ↔ X.SCConsistent := Iff.rfl

/-- A position's label of `P` with the kinds `s` is, with its kind set to device memory, the
position's label of `P` when every byte of `P` is device memory. -/
theorem posLabel_dev {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device)
    (p : InstrPos P) :
    { posLabel { P with space := s } p with mem := .device } = posLabel P p := by
  simp only [posLabel, Litmus.instrs]
  cases hi : (P.threads.getD p.1.1 [])[p.1.2]? with
  | none => simp [evLabel]
  | some i => rcases i <;> simp [evLabel, request, hP]

/-- **A candidate with other memory kinds is a candidate of the device program** (every program
`P` all of whose bytes are device memory, kinds `s`, launch `L` and candidate `X`): a candidate of
`P` with the kinds `s` at `L` is, with every kind set to device memory, a candidate of `P` at `L`;
`Frag.Cands` reads a kind only in the labels. -/
theorem cands_dev {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device) {L : Launch}
    {X : PTX.Cand} (hC : Cands { P with space := s } L X) :
    Cands P L (withMem X fun _ => .device) := by
  obtain ⟨hPl, hB, pos, hlab, hpo, hrf, hu, hco, hd, hdep⟩ := hC
  refine ⟨hPl, hB, pos, fun e => ?_, hpo, hrf, hu, hco, hd, hdep⟩
  show { X.lab e with mem := .device } = posLabel P (pos e)
  rw [hlab e]
  exact posLabel_dev s hP (pos e)

/-- The copy's layout with group-local scratch: the bytes `n` to `n + m - 1` group-local, the
others device memory. -/
def glSpace (n m : ℕ) : ℕ → MemKind := fun ℓ => if n ≤ ℓ ∧ ℓ < n + m then .groupLocal else .device

/-- `copy_reg`'s program `rgL md n m I` with its scratch bytes group-local (`glSpace`): its
inputs, at the bytes `0` to `n - 1`, device memory. -/
abbrev glL (md n m : ℕ) (I : ℕ → UInt8) : Litmus := { rgL md n m I with space := glSpace n m }

/-- `copy_out`'s program `roL md n m I` with its scratch bytes group-local (`glSpace`): its inputs
and outputs, at the bytes `0` to `n - 1`, device memory. -/
abbrev glO (md n m : ℕ) (I : ℕ → UInt8) : Litmus := { roL md n m I with space := glSpace n m }

/-- **The candidates of the copy with group-local scratch** (every `md`, `n`, `m`, `I`, launch
`L` and candidate `X` of `glL md n m I` at `L`): `X` with its kinds set to device memory is a
candidate of `copy_reg`'s `rgL md n m I` at `L`, which PTX95 allows at each option, and the HSA
model and SC allow, exactly when they allow `X`. -/
theorem gl_cands {md n m : ℕ} {I : ℕ → UInt8} {L : Launch} {X : PTX.Cand}
    (hC : Cands (glL md n m I) L X) :
    Cands (rgL md n m I) L (withMem X fun _ => .device) ∧
      (∀ o, (withMem X fun _ => .device).Allowed o ↔ X.Allowed o) ∧
      ((withMem X fun _ => .device).AMDConsistent ↔ X.AMDConsistent) ∧
      ((withMem X fun _ => .device).SCConsistent ↔ X.SCConsistent) :=
  ⟨cands_dev (P := rgL md n m I) (glSpace n m) (fun _ => rfl) hC, withMem_allowed X _,
    withMem_amd X _, withMem_sc X _⟩

/-- **The candidates of the copy with its output stores and group-local scratch** (every `md`,
`n`, `m`, `I`, launch `L` and candidate `X` of `glO md n m I` at `L`): as `gl_cands`, against
`copy_out`'s `roL md n m I`. -/
theorem glo_cands {md n m : ℕ} {I : ℕ → UInt8} {L : Launch} {X : PTX.Cand}
    (hC : Cands (glO md n m I) L X) :
    Cands (roL md n m I) L (withMem X fun _ => .device) ∧
      (∀ o, (withMem X fun _ => .device).Allowed o ↔ X.Allowed o) ∧
      ((withMem X fun _ => .device).AMDConsistent ↔ X.AMDConsistent) ∧
      ((withMem X fun _ => .device).SCConsistent ↔ X.SCConsistent) :=
  ⟨cands_dev (P := roL md n m I) (glSpace n m) (fun _ => rfl) hC, withMem_allowed X _,
    withMem_amd X _, withMem_sc X _⟩

/-- A run of `P` with the memory kinds `s` read as a run of `P`: the same events, program order,
reads-from, coherence, synchronization, landings and profile. `Frag.sem` reads no kind (its steps
read `P.instrs`, `P.bytes` through `InBoundsInstr`, and `P.init`), so `follows`, `readsFrom` and
`Complete` carry over as they are. -/
def runDev {P : Litmus} (s : ℕ → MemKind) {L : Launch} (R : Run { P with space := s } L) :
    Run P L :=
  ⟨{ E := R.1.E, ev := R.1.ev, po := R.1.po, rf := R.1.rf, co := R.1.co, sync := R.1.sync,
     land := R.1.land, Φ := R.1.Φ, follows := R.1.follows, readsFrom := R.1.readsFrom }, R.2⟩

/-- An event's label of `P` with the kinds `s` is, with its kind set to device memory, the event's
label of `P` when every byte of `P` is device memory (every event). -/
theorem evLabel_dev {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device)
    (x : Event V) : { evLabel { P with space := s } x with mem := .device } = evLabel P x := by
  cases x <;> simp only [evLabel]
  split <;> first | rfl | rw [hP]

/-- An event's label of `P` is a write exactly when its label of `P` with the kinds `s` is
(`evLabel_dev`; `IsWrite` reads no kind). -/
theorem isWrite_dev {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device)
    (x : Event V) : (evLabel P x).IsWrite ↔ (evLabel { P with space := s } x).IsWrite := by
  rw [← evLabel_dev s hP x]; exact Iff.rfl

/-- **A run with other kinds and the device run have isomorphic candidates** (every program `P`
all of whose bytes are device memory, kinds `s`, launch, run `R` of `P` with the kinds `s` and
Fence-SC order `sc`): `R`'s candidate with every kind set to device memory and the candidate of
`runDev s R`, by the identity on events. -/
def runDev_iso {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device) {L : Launch}
    (R : Run { P with space := s } L) (sc : R.1.E → R.1.E → Prop) :
    (withMem (R.cand sc) fun _ => .device).Iso ((runDev s R).cand sc) where
  e := Equiv.refl _
  lab a := (evLabel_dev s hP (R.1.ev a)).symm
  po _ _ := Iff.rfl
  rf _ _ _ := Iff.rfl
  co _ _ := and_congr Iff.rfl (and_congr (isWrite_dev s hP _) (isWrite_dev s hP _))
  sc _ _ := Iff.rfl
  dep _ _ := Iff.rfl
  sdep _ _ := Iff.rfl

/-- **The models read no kind of a run** (B416; every program `P` all of whose bytes are device
memory, kinds `s`, launch, run `R` of `P` with the kinds `s` and Fence-SC order `sc`): PTX95
allows the candidate of `runDev s R` at `o` exactly when it allows `R`'s, at every option `o`,
and the HSA model and SC allow it exactly when they allow `R`'s (`runDev_iso` with
`Cand.Iso.allowed`, `Cand.Iso.amdConsistent` and `iso_sc`, then `withMem_allowed`, `withMem_amd`
and `withMem_sc`); the bytes each event returns and writes are `R`'s. -/
theorem dev_runs {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device) {L : Launch}
    (R : Run { P with space := s } L) (sc : R.1.E → R.1.E → Prop) :
    (∀ o, ((runDev s R).cand sc).Allowed o ↔ (R.cand sc).Allowed o) ∧
      (((runDev s R).cand sc).AMDConsistent ↔ (R.cand sc).AMDConsistent) ∧
      (((runDev s R).cand sc).SCConsistent ↔ (R.cand sc).SCConsistent) ∧
      (∀ e ℓ, replyByte (runDev s R) e ℓ = replyByte R e ℓ) ∧
      (∀ e ℓ, writeByte (runDev s R) e ℓ = writeByte R e ℓ) :=
  ⟨fun o => ((runDev_iso s hP R sc).allowed o).trans (withMem_allowed _ _ o),
    (runDev_iso s hP R sc).amdConsistent.trans (withMem_amd _ _),
    (iso_sc (runDev_iso s hP R sc)).trans (withMem_sc _ _), fun _ _ => rfl, fun _ _ => rfl⟩

/-- A run of `P` read as a run of `P` with the memory kinds `s`, the inverse of
`runDev`: the same events, program order, reads-from, coherence, synchronization, landings and
profile (`Frag.sem` reads no kind). `runDev s (runSp s R)` is `R` (`runDev_runSp`). -/
def runSp {P : Litmus} (s : ℕ → MemKind) {L : Launch} (R : Run P L) :
    Run { P with space := s } L :=
  ⟨{ E := R.1.E, ev := R.1.ev, po := R.1.po, rf := R.1.rf, co := R.1.co, sync := R.1.sync,
     land := R.1.land, Φ := R.1.Φ, follows := R.1.follows, readsFrom := R.1.readsFrom }, R.2⟩

/-- **`runSp` and `runDev` are inverse** (every program `P`, kinds `s`, launch and run `R` of `P`):
`runDev s (runSp s R)` is `R`, by definition. -/
theorem runDev_runSp {P : Litmus} (s : ℕ → MemKind) {L : Launch} (R : Run P L) :
    runDev s (runSp s R) = R := rfl

/-- **A run's candidate with device kinds is the device run's candidate** (every
program `P` all of whose bytes are device memory, kinds `s`, launch, run `R` of `P` with the kinds
`s` and Fence-SC order `sc`): `R`'s candidate with every kind set to device memory equals the
candidate of `runDev s R` (`evLabel_dev`, `isWrite_dev`). -/
theorem cand_dev {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device) {L : Launch}
    (R : Run { P with space := s } L) (sc : R.1.E → R.1.E → Prop) :
    withMem (R.cand sc) (fun _ => .device) = (runDev s R).cand sc := by
  have hl : (fun e => { evLabel { P with space := s } (R.1.ev e) with mem := MemKind.device }) =
      fun e => evLabel P (R.1.ev e) := funext fun e => evLabel_dev s hP (R.1.ev e)
  have hc : (fun w w' => R.1.co w w' ∧ (evLabel { P with space := s } (R.1.ev w)).IsWrite ∧
      (evLabel { P with space := s } (R.1.ev w')).IsWrite) =
      fun w w' => R.1.co w w' ∧ (evLabel P (R.1.ev w)).IsWrite ∧
        (evLabel P (R.1.ev w')).IsWrite :=
    funext fun w => funext fun w' => propext (and_congr Iff.rfl
      (and_congr (isWrite_dev s hP _).symm (isWrite_dev s hP _).symm))
  show PTX.Cand.mk R.1.E
      (fun e => { evLabel { P with space := s } (R.1.ev e) with mem := MemKind.device })
      R.1.po R.1.rf (fun w w' => R.1.co w w' ∧ (evLabel { P with space := s } (R.1.ev w)).IsWrite ∧
        (evLabel { P with space := s } (R.1.ev w')).IsWrite) sc
      (dataDep P R.1.ev R.1.po) (dataDep P R.1.ev R.1.po) =
    PTX.Cand.mk R.1.E (fun e => evLabel P (R.1.ev e)) R.1.po R.1.rf
      (fun w w' => R.1.co w w' ∧ (evLabel P (R.1.ev w)).IsWrite ∧
        (evLabel P (R.1.ev w')).IsWrite) sc
      (dataDep P R.1.ev R.1.po) (dataDep P R.1.ev R.1.po)
  rw [hl, hc]

/-- **A run with other kinds terminates when the device run does** (`cand_dev`'s
premises): `Frag.Terminates` reads no kind, and `cand_dev`. -/
theorem terminates_dev {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device)
    {L : Launch} (R : Run { P with space := s } L) (sc : R.1.E → R.1.E → Prop) :
    Frag.Terminates ((runDev s R).cand sc) ↔ Frag.Terminates (R.cand sc) := by
  rw [← cand_dev s hP R sc]
  exact Iff.rfl

/-- **An embedding into the device run's candidate is one into the run's own** (`cand_dev`'s premises, every round program `Q` and map `f` of its events): `CandEmbeds` reads the
kind, address and size of a label, never its memory kind (`evLabel_dev`). -/
theorem embeds_dev {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device) {L : Launch}
    (R : Run { P with space := s } L) (sc : R.1.E → R.1.E → Prop) {Q : Rounds ℕ}
    {f : Q.Ev → R.1.E} (h : CandEmbeds Q ((runDev s R).cand sc) f) :
    CandEmbeds Q (R.cand sc) f where
  fiber := h.fiber
  rd a ℓ := (Iff.of_eq (congrArg (fun l : PTX.Label => l.IsRead ∧ l.Byte ℓ)
    (evLabel_dev s hP (R.1.ev a)))).trans (h.rd a ℓ)
  wr a ℓ := (Iff.of_eq (congrArg (fun l : PTX.Label => l.IsWrite ∧ l.Byte ℓ)
    (evLabel_dev s hP (R.1.ev a)))).trans (h.wr a ℓ)
  po := h.po

/-- **Barrier synchronization in the device run's candidate and in the run's own** (`cand_dev`'s premises, every two events): `Cand.BarSW` (`runDev_iso`, `Cand.Iso.barSW`). -/
theorem barSW_dev {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device) {L : Launch}
    (R : Run { P with space := s } L) (sc : R.1.E → R.1.E → Prop) (a b : R.1.E) :
    ((runDev s R).cand sc).BarSW a b ↔ (R.cand sc).BarSW a b :=
  (runDev_iso s hP R sc).barSW a b

/-- **The HSA barrier synchronization in the device run's candidate and in the run's own**
(`cand_dev`'s premises, every two events): `Cand.HsaBarSync` (`runDev_iso`,
`Cand.Iso.hsaBarSync`). -/
theorem hsaBarSync_dev {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device)
    {L : Launch} (R : Run { P with space := s } L) (sc : R.1.E → R.1.E → Prop) (a b : R.1.E) :
    ((runDev s R).cand sc).HsaBarSync a b ↔ (R.cand sc).HsaBarSync a b :=
  (runDev_iso s hP R sc).hsaBarSync a b

/-- A run of `glL md n m I` read as a run of `rgL md n m I` (`runDev`). -/
abbrev glDev {md n m : ℕ} {I : ℕ → UInt8} {L : Launch} (R : Run (glL md n m I) L) :
    Run (rgL md n m I) L :=
  runDev (P := rgL md n m I) (glSpace n m) R

/-- A run of `glO md n m I` read as a run of `roL md n m I` (`runDev`). -/
abbrev gloDev {md n m : ℕ} {I : ℕ → UInt8} {L : Launch} (R : Run (glO md n m I) L) :
    Run (roL md n m I) L :=
  runDev (P := roL md n m I) (glSpace n m) R

/-- **The copy with group-local scratch stores the bytes its runs load** (`RegAll` over the runs of
`glL`): whenever `runBlock` of `copyB UInt8 n m` stores `out`, at every launch `L`, on every run
`R` of `glL 1 n m I` at `L`, where it is placed, whose candidate PTX95 allows at an option or is
SC-consistent, and on every run of `glL 2 n m I` at `L`, where it is placed, whose candidate the
HSA model allows, there is an embedding `f` of `rgR n` into the candidate of `glDev R` (`R`'s
events and relations, its labels with device kinds) with each barrier synchronizing at which
`RegVal (glDev R) f` holds and the entry `i` of `out` is the thread index of the lane `i` with the
byte `R`'s last load of the lane `i` returns. -/
def GlAll (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) (junk : TorchLean.Kernel.Block.Shared UInt8)
    (I : ℕ → UInt8) : Prop :=
  ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out → ∀ L,
    ((glL 1 n m I).Placed L → ∀ (R : Run (glL 1 n m I) L) sc,
      ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) →
      ∃ f, CandEmbeds (rgR n) ((glDev R).cand sc) f ∧
        (∀ x y, (rgR n).Bar x y → ((glDev R).cand sc).BarSW (f x) (f y)) ∧ RegVal (glDev R) f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          replyByte R (f (rgRd n i)) (n + (n - 1 - i)))) ∧
    ((glL 2 n m I).Placed L → ∀ (R : Run (glL 2 n m I) L) sc, (R.cand sc).AMDConsistent →
      ∃ f, CandEmbeds (rgR n) ((glDev R).cand sc) f ∧
        (∀ x y, (rgR n).Bar x y → ((glDev R).cand sc).HsaBarSync (f x) (f y)) ∧
        RegVal (glDev R) f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          replyByte R (f (rgRd n i)) (n + (n - 1 - i))))

/-- **The copy with output stores and group-local scratch** (`OutAll` over the runs of `glO`): as
`GlAll`, at `glO md n m I`, with `roR n`, `OutVal (gloDev R) f`, and the entry `i` of `out` the
byte `R`'s output store of the lane `i` writes at the byte `i`. -/
def GloAll (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) (junk : TorchLean.Kernel.Block.Shared UInt8)
    (I : ℕ → UInt8) : Prop :=
  ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out → ∀ L,
    ((glO 1 n m I).Placed L → ∀ (R : Run (glO 1 n m I) L) sc,
      ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) →
      ∃ f, CandEmbeds (roR n) ((gloDev R).cand sc) f ∧
        (∀ x y, (roR n).Bar x y → ((gloDev R).cand sc).BarSW (f x) (f y)) ∧
        OutVal (gloDev R) f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          writeByte R (f (roSt n i)) i)) ∧
    ((glO 2 n m I).Placed L → ∀ (R : Run (glO 2 n m I) L) sc, (R.cand sc).AMDConsistent →
      ∃ f, CandEmbeds (roR n) ((gloDev R).cand sc) f ∧
        (∀ x y, (roR n).Bar x y → ((gloDev R).cand sc).HsaBarSync (f x) (f y)) ∧
        OutVal (gloDev R) f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          writeByte R (f (roSt n i)) i))

/-- **TorchLean's copy against the runs of the copy with group-local scratch** (B416, audit 197
M1's rest; `copy_reg`'s premises and `m ≥ n`): `GlAll`, from `copy_reg`'s `RegAll` at `glDev R`
(`dev_runs`). -/
theorem copy_reg_gl (A : TorchLean.Kernel.Arithmetic UInt8) (read : TorchLean.Kernel.Reader UInt8)
    {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → UInt8)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ) :
    GlAll n m b A read junk I := by
  intro out hout L
  obtain ⟨h1, h2⟩ := (copy_reg A read h64 xs hx junk hI).2.1 hm out hout L
  refine ⟨fun hPl R sc hA => ?_, fun hPl R sc hA => ?_⟩
  · have hD := dev_runs (P := rgL 1 n m I) (glSpace n m) (fun _ => rfl) R sc
    exact h1 hPl (glDev R) sc (hA.imp (fun ⟨o, h⟩ => ⟨o, (hD.1 o).2 h⟩) hD.2.2.1.2)
  · have hD := dev_runs (P := rgL 2 n m I) (glSpace n m) (fun _ => rfl) R sc
    exact h2 hPl (glDev R) sc (hD.2.1.2 hA)

/-- **TorchLean's copy against the output stores of the runs with group-local scratch** (B416;
`copy_out`'s premises): `GloAll`, from `copy_out`'s `OutAll` at `gloDev R` (`dev_runs`). -/
theorem copy_out_gl (A : TorchLean.Kernel.Arithmetic UInt8) (read : TorchLean.Kernel.Reader UInt8)
    {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → UInt8)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ) :
    GloAll n m b A read junk I := by
  intro out hout L
  obtain ⟨h1, h2⟩ := (copy_out A read hm h64 xs hx junk hI).1 out hout L
  refine ⟨fun hPl R sc hA => ?_, fun hPl R sc hA => ?_⟩
  · have hD := dev_runs (P := roL 1 n m I) (glSpace n m) (fun _ => rfl) R sc
    exact h1 hPl (gloDev R) sc (hA.imp (fun ⟨o, h⟩ => ⟨o, (hD.1 o).2 h⟩) hD.2.2.1.2)
  · have hD := dev_runs (P := roL 2 n m I) (glSpace n m) (fun _ => rfl) R sc
    exact h2 hPl (gloDev R) sc (hD.2.1.2 hA)

/-- **The copy with group-local scratch, embedded in each run's own candidate**:
`GlAll` with the embedding `f` of `rgR n` into the candidate of the run `R` of `glL` itself, whose
labels carry the group-local kinds, each barrier synchronizing in it (`Cand.BarSW`;
`Cand.HsaBarSync`), `RegVal (glDev R) f` (`R`'s reads-from, dependencies and replies) and the
entry `i` of `out` the thread index of the lane `i` with the byte `R`'s last load of the lane `i`
returns. -/
def GlOwn (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) (junk : TorchLean.Kernel.Block.Shared UInt8)
    (I : ℕ → UInt8) : Prop :=
  ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out → ∀ L,
    ((glL 1 n m I).Placed L → ∀ (R : Run (glL 1 n m I) L) sc,
      ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) →
      ∃ f, CandEmbeds (rgR n) (R.cand sc) f ∧
        (∀ x y, (rgR n).Bar x y → (R.cand sc).BarSW (f x) (f y)) ∧ RegVal (glDev R) f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          replyByte R (f (rgRd n i)) (n + (n - 1 - i)))) ∧
    ((glL 2 n m I).Placed L → ∀ (R : Run (glL 2 n m I) L) sc, (R.cand sc).AMDConsistent →
      ∃ f, CandEmbeds (rgR n) (R.cand sc) f ∧
        (∀ x y, (rgR n).Bar x y → (R.cand sc).HsaBarSync (f x) (f y)) ∧
        RegVal (glDev R) f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          replyByte R (f (rgRd n i)) (n + (n - 1 - i))))

/-- **The copy with output stores and group-local scratch, embedded in each run's own candidate**: `GloAll` with the embedding `f` of `roR n` into the candidate of the run `R` of
`glO` itself, as `GlOwn`, with `OutVal (gloDev R) f` and the entry `i` of `out` the byte `R`'s
output store of the lane `i` writes at the byte `i`. -/
def GloOwn (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) (junk : TorchLean.Kernel.Block.Shared UInt8)
    (I : ℕ → UInt8) : Prop :=
  ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out → ∀ L,
    ((glO 1 n m I).Placed L → ∀ (R : Run (glO 1 n m I) L) sc,
      ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) →
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧
        (∀ x y, (roR n).Bar x y → (R.cand sc).BarSW (f x) (f y)) ∧ OutVal (gloDev R) f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          writeByte R (f (roSt n i)) i)) ∧
    ((glO 2 n m I).Placed L → ∀ (R : Run (glO 2 n m I) L) sc, (R.cand sc).AMDConsistent →
      ∃ f, CandEmbeds (roR n) (R.cand sc) f ∧
        (∀ x y, (roR n).Bar x y → (R.cand sc).HsaBarSync (f x) (f y)) ∧
        OutVal (gloDev R) f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          writeByte R (f (roSt n i)) i))

/-- **TorchLean's copy against the copy with group-local scratch, in full** (B416;
`copy_reg`'s premises, every `n` and `m`): `copy_reg` over `glL`: `runBlock`'s equation; at
`n ≤ m`, `GlAll` (`copy_reg_gl`) and `GlOwn`, the embedding into each run's own candidate
(`embeds_dev`, `barSW_dev`, `hsaBarSync_dev`); at `m < n`, no candidate of `glL md n m I` is in
`Frag.Cands` at any `md` and launch (`gl_cands`, `copy_reg`'s third part). -/
theorem copy_reg_glE (A : TorchLean.Kernel.Arithmetic UInt8) (read : TorchLean.Kernel.Reader UInt8)
    {n m b : ℕ} (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → UInt8)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ) :
    (copyB UInt8 n m).runBlock A read b junk =
      (if n ≤ m then pure (((List.range n).map fun ℓ =>
        [(TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))]).flatten)
      else TorchLean.Kernel.Block.undefined) ∧
    (n ≤ m → GlAll n m b A read junk I ∧ GlOwn n m b A read junk I) ∧
    (m < n → ∀ md L X, ¬ Cands (glL md n m I) L X) := by
  have hr := copy_reg A read (m := m) h64 xs hx junk hI
  refine ⟨hr.1, fun hm => ⟨copy_reg_gl A read hm h64 xs hx junk hI, ?_⟩,
    fun hm md L X hC => hr.2.2 hm md L _ (gl_cands hC).1⟩
  intro out hout L
  obtain ⟨h1, h2⟩ := copy_reg_gl A read hm h64 xs hx junk hI out hout L
  refine ⟨fun hPl R sc hA => ?_, fun hPl R sc hA => ?_⟩
  · obtain ⟨f, hE, hb, hv, he⟩ := h1 hPl R sc hA
    exact ⟨f, embeds_dev (P := rgL 1 n m I) (glSpace n m) (fun _ => rfl) R sc hE,
      fun x y h => (barSW_dev (P := rgL 1 n m I) (glSpace n m) (fun _ => rfl) R sc _ _).1
        (hb x y h), hv, he⟩
  · obtain ⟨f, hE, hb, hv, he⟩ := h2 hPl R sc hA
    exact ⟨f, embeds_dev (P := rgL 2 n m I) (glSpace n m) (fun _ => rfl) R sc hE,
      fun x y h => (hsaBarSync_dev (P := rgL 2 n m I) (glSpace n m) (fun _ => rfl) R sc _ _).1
        (hb x y h), hv, he⟩

/-- **TorchLean's copy against the output stores of the copy with group-local scratch, in full**
(B416; `copy_out`'s premises): `copy_out` over `glO`: `GloAll` (`copy_out_gl`) and
`GloOwn`, the embedding into each run's own candidate; and whenever `runBlock` stores `out`, a
terminating run of `glO 1 n m I` at `ringL n` that PTX95 allows at every option and a terminating
run of `glO 2 n m I` at `ringL n` that the HSA model allows, each with an embedding at which
`OutVal` holds and the entry `i` of `out` is the byte the lane's output store writes: `copy_out`'s
runs read with group-local kinds (`runSp`; `dev_runs`, `terminates_dev`). -/
theorem copy_out_glE (A : TorchLean.Kernel.Arithmetic UInt8) (read : TorchLean.Kernel.Reader UInt8)
    {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → UInt8)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ) :
    GloAll n m b A read junk I ∧ GloOwn n m b A read junk I ∧
      ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out →
      (∃ (R : Run (glO 1 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (f : (roR n).Ev → R.1.E),
        (∀ o, (R.cand sc).Allowed o) ∧ Frag.Terminates (R.cand sc) ∧ OutVal (gloDev R) f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          writeByte R (f (roSt n i)) i)) ∧
      ∃ (R : Run (glO 2 n m I) (ringL n)) (sc : R.1.E → R.1.E → Prop) (f : (roR n).Ev → R.1.E),
        (R.cand sc).AMDConsistent ∧ Frag.Terminates (R.cand sc) ∧ OutVal (gloDev R) f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          writeByte R (f (roSt n i)) i) := by
  have hg := copy_out_gl A read hm h64 xs hx junk hI
  refine ⟨hg, fun out hout L => ?_, fun out ho => ?_⟩
  · obtain ⟨h1, h2⟩ := hg out hout L
    refine ⟨fun hPl R sc hA => ?_, fun hPl R sc hA => ?_⟩
    · obtain ⟨f, hE, hb, hv, he⟩ := h1 hPl R sc hA
      exact ⟨f, embeds_dev (P := roL 1 n m I) (glSpace n m) (fun _ => rfl) R sc hE,
        fun x y h => (barSW_dev (P := roL 1 n m I) (glSpace n m) (fun _ => rfl) R sc _ _).1
          (hb x y h), hv, he⟩
    · obtain ⟨f, hE, hb, hv, he⟩ := h2 hPl R sc hA
      exact ⟨f, embeds_dev (P := roL 2 n m I) (glSpace n m) (fun _ => rfl) R sc hE,
        fun x y h => (hsaBarSync_dev (P := roL 2 n m I) (glSpace n m) (fun _ => rfl) R sc _ _).1
          (hb x y h), hv, he⟩
  obtain ⟨⟨R1, sc1, f1, hO, hT1, hv1, he1⟩, R2, sc2, f2, hA, hT2, hv2, he2⟩ :=
    (copy_out A read hm h64 xs hx junk hI).2 out ho
  have d1 := dev_runs (P := roL 1 n m I) (glSpace n m) (fun _ => rfl) (runSp (glSpace n m) R1) sc1
  have d2 := dev_runs (P := roL 2 n m I) (glSpace n m) (fun _ => rfl) (runSp (glSpace n m) R2) sc2
  exact ⟨⟨runSp (glSpace n m) R1, sc1, f1, fun o => (d1.1 o).1 (hO o),
      (terminates_dev (P := roL 1 n m I) (glSpace n m) (fun _ => rfl) _ sc1).1 hT1, hv1, he1⟩,
    runSp (glSpace n m) R2, sc2, f2, d2.2.1.1 hA,
      (terminates_dev (P := roL 2 n m I) (glSpace n m) (fun _ => rfl) _ sc2).1 hT2, hv2, he2⟩

/-- A label with the memory kind of a read or a write set to `s` at its address, every other label
unchanged: how `evLabel` reads `P.space`. -/
def relab (s : ℕ → MemKind) (l : PTX.Label) : PTX.Label :=
  if l.kind = .read ∨ l.kind = .write then { l with mem := s l.addr } else l

/-- **An event's label of `P` with the kinds `s` is its label of `P` with `relab s`** (every program `P`, kinds `s` and event): `evLabel` reads the kind only of an access, at its
address. -/
theorem evLabel_sp {P : Litmus} (s : ℕ → MemKind) (x : Event V) :
    evLabel { P with space := s } x = relab s (evLabel P x) := by
  cases x <;> simp only [evLabel]
  · split <;> (try split_ifs) <;> simp [relab]
  all_goals simp [relab]

/-- **A position's label of `P` with the kinds `s` is its label of `P` with `relab s`**
(every program `P`, kinds `s` and position; `evLabel_sp`). -/
theorem posLabel_sp {P : Litmus} (s : ℕ → MemKind) (p : InstrPos P) :
    posLabel { P with space := s } p = relab s (posLabel P p) := by
  simp only [posLabel, Litmus.instrs]
  cases (P.threads.getD p.1.1 [])[p.1.2]? <;> exact evLabel_sp s _

/-- **The positions of a run carry to its reading with other kinds** (every program
`P`, kinds `s`, launch, run `R`, Fence-SC order `sc` and equivalence `pos` of `R`'s events with
`P`'s positions that preserves the labels): `pos` preserves the labels of `runSp s R`'s candidate,
those of `P` with the kinds `s` (`evLabel_sp`, `posLabel_sp`). -/
theorem lab_sp {P : Litmus} (s : ℕ → MemKind) {L : Launch} (R : Run P L)
    (sc : R.1.E → R.1.E → Prop) (pos : R.1.E ≃ InstrPos P)
    (hlab : ∀ x, (R.cand sc).lab x = posLabel P (pos x)) (x : R.1.E) :
    ((runSp s R).cand sc).lab x = posLabel { P with space := s } (pos x) :=
  (evLabel_sp s _).trans ((congrArg (relab s) (hlab x)).trans (posLabel_sp s _).symm)

/-- **A load position's label has the kind of its address** (every program, position and load). -/
theorem posLabel_ldMem {P : Litmus} {p : InstrPos P} {r addr size : ℕ} {s : PTX.Sem}
    {sc : PTX.Scope} (h : (P.instrs p.1.1)[p.1.2]? = some (.ld r addr size s sc)) :
    (posLabel P p).mem = P.space addr := by
  simp only [posLabel, h]
  rfl

/-- **A store position's label has the kind of its address** (every program, position and
store). -/
theorem posLabel_stMem {P : Litmus} {p : InstrPos P} {addr size : ℕ} {src : Src} {s : PTX.Sem}
    {sc : PTX.Scope} (h : (P.instrs p.1.1)[p.1.2]? = some (.st addr size src s sc)) :
    (posLabel P p).mem = P.space addr := by
  simp only [posLabel, h]
  rfl

/-- **An HSA race in the device run's candidate is one in the run's own** (`cand_dev`'s premises): `Cand.HsaRace` reads no memory kind. -/
theorem hsaRace_dev {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device)
    {L : Launch} (R : Run { P with space := s } L) (sc : R.1.E → R.1.E → Prop) :
    ((runDev s R).cand sc).HsaRace ↔ (R.cand sc).HsaRace := by
  rw [← cand_dev s hP R sc]
  exact Iff.rfl

/-- **A read from no write in the device run's candidate is one in the run's own** (`cand_dev`'s premises, every event and byte; `runDev_iso`, `Cand.Iso.readsInit`). -/
theorem readsInit_dev {P : Litmus} (s : ℕ → MemKind) (hP : ∀ ℓ, P.space ℓ = .device)
    {L : Launch} (R : Run { P with space := s } L) (sc : R.1.E → R.1.E → Prop) (r : R.1.E)
    (ℓ : ℕ) : ((runDev s R).cand sc).ReadsInit r ℓ ↔ (R.cand sc).ReadsInit r ℓ :=
  (runDev_iso s hP R sc).readsInit r ℓ

/-- **The layouts at two sizes** (`n = 2`, `m = 2` and `n = 4`, `m = 6`): the input bytes device
memory, the scratch bytes group-local. -/
theorem gl_insts (md : ℕ) (I : ℕ → UInt8) :
    (∀ ℓ < 2, (glL md 2 2 I).space ℓ = .device ∧ (glO md 2 2 I).space ℓ = .device) ∧
    (∀ ℓ, 2 ≤ ℓ → ℓ < 4 → (glL md 2 2 I).space ℓ = .groupLocal ∧
      (glO md 2 2 I).space ℓ = .groupLocal) ∧
    (∀ ℓ < 4, (glL md 4 6 I).space ℓ = .device ∧ (glO md 4 6 I).space ℓ = .device) ∧
    (∀ ℓ, 4 ≤ ℓ → ℓ < 10 → (glL md 4 6 I).space ℓ = .groupLocal ∧
      (glO md 4 6 I).space ℓ = .groupLocal) := by
  refine ⟨fun ℓ h => ?_, fun ℓ h1 h2 => ?_, fun ℓ h => ?_, fun ℓ h1 h2 => ?_⟩ <;>
    simp only [glSpace] <;> constructor <;> split_ifs <;> first | rfl | omega

end GPUCore.Par.Rounds.FragTest
