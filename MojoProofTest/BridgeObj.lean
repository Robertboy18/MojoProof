import MojoProof.Bridge.AsyncLog
import MojoProofTest.ElemSep
import MojoProofTest.AsyncGrid

/-!
# The bridge over the grid with its objects at `vector_addition`

* `vadd_ogrid`: for every valid launch whose grid and block have side 1 in `y` and `z`, alignment
  that 4 divides, caller's memory of `Map2.Pre`, address choice and oracle, the start of
  `vector_addition` succeeds and, at every choice of the elected lane, every state of the grid
  with its objects reachable from it maps (`Bridge.ofGrid`) to a candidate allowed under every
  `PTXOptions` and (`Bridge.ofGridA`) to an `AMDConsistent` candidate with no HSA race
  (`Bridge.kernel_ogrid` at `Kernel.Sound.osound` of `Kernels.vadd.correct`; the program has no
  object operation, `Program.noObj` by evaluation). It covers this one kernel at every launch and
  input that meet `vadd.correct`'s premises.
* `vadd_agrid`: at the same launches and inputs, every state of the grid with its `cp.async`
  copies reachable from the start's by steps with no bulk copy in flight (`AGrid.PlainStep`)
  whose trace is not racy maps to the same candidates (`Bridge.agrid_allowed`; the race freedom
  is a premise here, which `vadd_kernel_agrid` discharges). It covers this one kernel at those
  launches and inputs.
* `vadd_ogrid_consistent`: at the same launches and inputs, every execution of the PTX program of
  `vector_addition`'s runs over the grid with its objects (`Bridge.kernelOProg`) is consistent
  under `PTX95` (`Bridge.kernel_ogrid_consistent`). It covers this one kernel at those launches
  and inputs.
* `vadd_arace`: at the same launches and inputs, `vector_addition` is race free on the grid with
  its copies (`Kernel.ARaceFree`, by `Kernel.OSound.araceFree`; `Program.noObj` and
  `Program.noCp` by evaluation). It covers this one kernel at those launches and inputs.
* `vadd_kernel_agrid`: at the same launches and inputs, every state of the grid with its copies
  reachable from the start's maps to the same candidates, with no premise on the run
  (`Bridge.kernel_agrid`; `Program.noBulk` by evaluation).
* `vadd_kernel_agrid_aallowed`: at the same launches and inputs, every state of the grid with its
  copies reachable from the start's is reached by a logged run (`AGrid.LStep`) with the empty log,
  and its async interleaving (`Bridge.ofAGrid`) is `PTX.AInterleaving.Allowed` under every
  `PTXOptions` (`Bridge.kernel_agrid_aallowed`).
* `vadd_logged_runs`: at the same launches and inputs, every run over the grid with its copies is
  a logged run from the empty log (`AGrid.reach_lstep`), every state a logged run reaches maps to
  allowed candidates (`AGrid.lreach_step`), and the generic image of the async interleaving of
  every reachable state with the empty log is allowed (`Bridge.toTrace_ofAGrid_nil`).
* `vadd_agrid_consistent`, `vadd_agrid_amd`, `vadd_ogrid_amd`: at the same launches and inputs,
  every execution of the PTX program of `vector_addition`'s runs over the grid with its copies is
  consistent under `PTX95` (`Bridge.kernel_agrid_consistent`), and `AMD` applies to the AMD-read
  programs of its runs over the grid with its copies and over the grid with its objects, whose
  executions are consistent under `AMD` (`Bridge.kernel_agrid_amd`, `Bridge.kernel_ogrid_amd`; the
  alignment from `Program.noRmw`, `Bridge.astart_aligned`, `Bridge.ostart_aligned`). Each covers
  this one kernel at those launches and inputs.
* `plainRun`, under `#guard`: the `cp.async` copy kernel of MojoProofTest/AsyncGrid.lean
  (`MojoProofTest.AsyncGrid.groupK 0 0`, a copy, a commit and `wait_group 0`) passes
  `Program.noBulk`, and its run over the grid with its copies (`AGrid.run`, so reachable by
  `AGrid.Step`, `AGrid.run_reach`, and by `AGrid.PlainStep`s, `AGrid.start_plain`) ends at a trace
  the core's `racy` calls race-free, at which `Bridge.agrid_allowed` gives the candidates; the bulk
  copy kernel (`bulkK 16 16`) fails `Program.noBulk`. One example each, decided by evaluation.
* `bulkMutant`, under `#guard`: the bulk copy kernel of MojoProofTest/AsyncGrid.lean
  (`MojoProofTest.AsyncGrid.bulkK`), after rounds of thread steps and collective completions
  (`bulkRounds`), has a bulk copy in flight,
  and it lands, so that run is not one of `AGrid.PlainStep`s and `Bridge.agrid_allowed` says
  nothing of it. One example, decided by evaluation.
-/

namespace MojoProofTest.BridgeObj

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Kernel
open MojoProofTest.ElemSep FloatLib.Floats.Formats.BinaryInterchange

/-- **`vector_addition`'s runs over the grid with its objects map to allowed GPUCore candidates**,
at every launch and input that meet `Kernels.vadd.correct`'s premises, every address choice `ch`,
the oracle `ω` and every choice of the elected lane (`Bridge.kernel_ogrid`). -/
theorem vadd_ogrid {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat} (ch : Nat → Nat) :
    ∃ g₀ c, Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L
        (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m ch ω = .ok (g₀, c) ∧
      ∀ pick z, Relation.ReflTransGen (OGrid.Step L c pick) ⟨g₀, Objs.empty⟩ z →
        (∀ o, (Bridge.ofGrid L z.g).toCand.Allowed o) ∧
          (Bridge.ofGridA L z.g).toCand.AMDConsistent ∧
          ¬ (Bridge.ofGridA L z.g).toCand.HsaRace :=
  (Bridge.kernel_ogrid (Kernel.Sound.osound (Kernels.vadd.correct hL hg hb hal hP)
    (by decide +kernel))
    rfl).imp fun _ => .imp fun _ h => ⟨h.1, fun pick z hz => (h.2 pick z hz).1⟩

/-- **`vector_addition`'s PTX program over the grid with its objects is consistent under
`PTX95`**, at every launch and input that meet `Kernels.vadd.correct`'s premises, every
observations, option, GPUCore launch and execution (`Bridge.kernel_ogrid_consistent`). -/
theorem vadd_ogrid_consistent {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat}
    {O : GPUCore.PTX.SpaceObs (Bridge.kernelOProg Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m (fun _ ω' => ω' = ω))}
    {o : GPUCore.PTXOptions} {K : GPUCore.Launch}
    (X : (GPUCore.PTX.ptxSpace (Bridge.kernelOProg Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m (fun _ ω' => ω' = ω)) O).Exec K) :
    (GPUCore.PTX95 _ O o).Consistent X :=
  Bridge.kernel_ogrid_consistent
    (Kernel.Sound.osound (Kernels.vadd.correct hL hg hb hal hP) (by decide +kernel)) X

/-- **`vector_addition`'s race-free runs over the grid with its copies, with no bulk copy in
flight, map to allowed GPUCore candidates**, at every launch and input that meet `Kernels.vadd.correct`'s premises, every address
choice `ch`, the oracle `ω` and every choice of the elected lane (`Bridge.agrid_allowed` at the
start `vadd.correct` gives). -/
theorem vadd_agrid {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat} (ch : Nat → Nat) :
    ∃ g₀ c, Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L
        (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m ch ω = .ok (g₀, c) ∧
      ∀ pick z, Relation.ReflTransGen (AGrid.PlainStep L c pick) (AGrid.init ⟨g₀, Objs.empty⟩) z →
        MojoProof.Core.racy sig (z.og.g.mem.trace.map (Event.toCore L)).reverse = false →
        (∀ o, (Bridge.ofGrid L z.og.g).toCand.Allowed o) ∧
          (Bridge.ofGridA L z.og.g).toCand.AMDConsistent ∧
          ¬ (Bridge.ofGridA L z.og.g).toCand.HsaRace :=
  have ⟨g₀, c, hs, _⟩ := Kernels.vadd.correct hL hg hb hal hP ch ω rfl
  ⟨g₀, c, hs, fun _ _ hz hr => Bridge.agrid_allowed hs hz hr⟩

/-- **`vector_addition` is race free on the grid with its copies**, at every launch and input that
meet `Kernels.vadd.correct`'s premises and the oracle `ω` (`Kernel.OSound.araceFree`). -/
theorem vadd_arace {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat} :
    Kernel.ARaceFree Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m (fun _ ω' => ω' = ω) :=
  (Kernel.Sound.osound (Kernels.vadd.correct hL hg hb hal hP) (by decide +kernel)).araceFree
    (by decide +kernel) (by decide +kernel)

/-- **`vector_addition`'s runs over the grid with its copies map to allowed GPUCore candidates**,
with no premise on the run, at every launch and input that meet `Kernels.vadd.correct`'s
premises, every address choice `ch`, the oracle `ω` and every choice of the elected lane
(`Bridge.kernel_agrid`). -/
theorem vadd_kernel_agrid {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat} (ch : Nat → Nat) :
    ∃ g₀ c, Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L
        (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m ch ω = .ok (g₀, c) ∧
      ∀ pick z, Relation.ReflTransGen (AGrid.Step L c pick) (AGrid.init ⟨g₀, Objs.empty⟩) z →
        (∀ o, (Bridge.ofGrid L z.og.g).toCand.Allowed o) ∧
          (Bridge.ofGridA L z.og.g).toCand.AMDConsistent ∧
          ¬ (Bridge.ofGridA L z.og.g).toCand.HsaRace :=
  Bridge.kernel_agrid (vadd_arace hL hg hb hal hP) (by decide +kernel) rfl

/-- **`vector_addition`'s runs over the grid with its copies have allowed async interleavings**,
at every launch and input that meet `Kernels.vadd.correct`'s premises, every address choice `ch`,
the oracle `ω` and every choice of the elected lane: each reachable state is reached by a logged
run with the empty log, and `Bridge.ofAGrid` of it is allowed under every option
(`Bridge.kernel_agrid_aallowed`). -/
theorem vadd_kernel_agrid_aallowed {L : Launch} (hL : L.Valid)
    (hg : L.grid .y = 1 ∧ L.grid .z = 1) (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat}
    (hal : 4 ∣ al) {xa xb xo xn N : Nat} {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]}
    {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat} (ch : Nat → Nat) :
    ∃ g₀ c, Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L
        (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m ch ω = .ok (g₀, c) ∧
      ∀ pick z, Relation.ReflTransGen (AGrid.Step L c pick) (AGrid.init ⟨g₀, Objs.empty⟩) z →
        Relation.ReflTransGen (AGrid.LStep L c pick) (AGrid.init ⟨g₀, Objs.empty⟩, []) (z, []) ∧
          ∀ opt, (Bridge.ofAGrid L (z, [])).Allowed opt :=
  Bridge.kernel_agrid_aallowed (vadd_arace hL hg hb hal hP) (by decide +kernel) rfl

/-- **`vector_addition`'s logged runs are its runs**, at every launch and input that meet
`Kernels.vadd.correct`'s premises, every address choice `ch`, the oracle `ω` and every choice of
the elected lane: each run over the grid with its copies is a logged run from the empty log
(`AGrid.reach_lstep`), each state a logged run reaches maps to candidates allowed under every
option (`AGrid.lreach_step`, `vadd_kernel_agrid`), and so does the generic image of the async
interleaving of each reachable state with the empty log (`Bridge.toTrace_ofAGrid_nil`). -/
theorem vadd_logged_runs {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat} (ch : Nat → Nat) :
    ∃ g₀ c, Grid.start Kernels.vadd.prog Kernels.vadd.fn_0 L
        (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m ch ω = .ok (g₀, c) ∧
      ∀ pick,
        (∀ z, Relation.ReflTransGen (AGrid.Step L c pick) (AGrid.init ⟨g₀, Objs.empty⟩) z →
          ∃ ms, Relation.ReflTransGen (AGrid.LStep L c pick) (AGrid.init ⟨g₀, Objs.empty⟩, [])
            (z, ms)) ∧
        (∀ w, Relation.ReflTransGen (AGrid.LStep L c pick) (AGrid.init ⟨g₀, Objs.empty⟩, []) w →
          ∀ o, (Bridge.ofGrid L w.1.og.g).toCand.Allowed o) ∧
        (∀ z, Relation.ReflTransGen (AGrid.Step L c pick) (AGrid.init ⟨g₀, Objs.empty⟩) z →
          ∀ o, (Bridge.ofAGrid L (z, [])).toTrace.toCand.Allowed o) :=
  let ⟨g₀, c, hs, h⟩ := vadd_kernel_agrid hL hg hb hal hP ch
  ⟨g₀, c, hs, fun pick =>
    ⟨fun _ hz => AGrid.reach_lstep hz [],
      fun _ hw => (h pick _ (AGrid.lreach_step hw)).1,
      fun z hz => by rw [Bridge.toTrace_ofAGrid_nil]; exact (h pick z hz).1⟩⟩

/-- **`vector_addition`'s PTX program over the grid with its copies is consistent under
`PTX95`**, at every launch and input that meet `Kernels.vadd.correct`'s premises, every
observations, option, GPUCore launch and execution (`Bridge.kernel_agrid_consistent`). -/
theorem vadd_agrid_consistent {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat}
    {O : GPUCore.PTX.SpaceObs (Bridge.kernelAProg Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m (fun _ ω' => ω' = ω))}
    {o : GPUCore.PTXOptions} {K : GPUCore.Launch}
    (X : (GPUCore.PTX.ptxSpace (Bridge.kernelAProg Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m (fun _ ω' => ω' = ω)) O).Exec K) :
    (GPUCore.PTX95 _ O o).Consistent X :=
  Bridge.kernel_agrid_consistent (vadd_arace hL hg hb hal hP) X

/-- **`AMD` applies to `vector_addition`'s AMD-read PTX program over the grid with its copies, and
its executions are consistent**, at every launch and input that meet `Kernels.vadd.correct`'s
premises, every observations and GPUCore launch (`Bridge.kernel_agrid_amd`). -/
theorem vadd_agrid_amd {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat}
    {O : GPUCore.PTX.SpaceObs (Bridge.kernelAProgA Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m (fun _ ω' => ω' = ω))}
    {K : GPUCore.Launch} :
    (GPUCore.AMD _ O).Applies K ∧
      ∀ X : (GPUCore.PTX.ptxSpace _ O).Exec K, (GPUCore.AMD _ O).Consistent X :=
  Bridge.kernel_agrid_amd (vadd_arace hL hg hb hal hP) fun _ _ _ _ _ _ _ hs hz =>
    Bridge.astart_aligned hs (by decide +kernel) (by decide +kernel) (by decide +kernel) hz

/-- **`AMD` applies to `vector_addition`'s AMD-read PTX program over the grid with its objects,
and its executions are consistent**, at every launch and input that meet `Kernels.vadd.correct`'s
premises, every observations and GPUCore launch (`Bridge.kernel_ogrid_amd`). -/
theorem vadd_ogrid_amd {L : Launch} (hL : L.Valid) (hg : L.grid .y = 1 ∧ L.grid .z = 1)
    (hb : L.block .y = 1 ∧ L.block .z = 1) {al : Nat} (hal : 4 ∣ al) {xa xb xo xn N : Nat}
    {x y : TorchLean.Tensor (Model FloatTy.float.fmt) [N]} {m : Mem}
    (hP : Map2.Pre Kernels.vadd.prog.layout (.fp .float) (Val.ofFloat .float) al
      Kernels.vadd.argTail m xa xb xo xn x y) {ω : Nat → Nat → Nat}
    {O : GPUCore.PTX.SpaceObs (Bridge.kernelOProgA Kernels.vadd.prog Kernels.vadd.fn_0 L
      (Kernels.vadd.args xa xb xo (BitVec.ofNat 32 xn)) m (fun _ ω' => ω' = ω))}
    {K : GPUCore.Launch} :
    (GPUCore.AMD _ O).Applies K ∧
      ∀ X : (GPUCore.PTX.ptxSpace _ O).Exec K, (GPUCore.AMD _ O).Consistent X :=
  Bridge.kernel_ogrid_amd (Kernel.Sound.osound (Kernels.vadd.correct hL hg hb hal hP)
    (by decide +kernel)) fun _ _ _ _ _ _ _ hs hy =>
      Bridge.ostart_aligned hs (by decide +kernel) (by decide +kernel) hy

/-- Kernel text `src` on one thread, imported and started as `startText` does: whether its
program has no bulk copy (`Program.noBulk`), and whether its run over the grid with its copies
(`AGrid.run` from `AGrid.init`) ends at a trace the core's `racy` calls race-free. -/
def plainRun (src : String) : Bool × Bool :=
  match startText src 1 (fun b => [b]) with
  | .error _ => (false, false)
  | .ok (_, L, _, g, ctx) =>
    ((ctx 0).prog.noBulk,
      match (AGrid.init ⟨g, Objs.empty⟩).run L ctx (fun _ m => Elect.low m) 1000 50 with
      | .ok y => !MojoProof.Core.racy sig (y.og.g.mem.trace.map (Event.toCore L)).reverse
      | .error _ => false)

#guard plainRun (AsyncGrid.groupK 0 0) == (true, true)

#guard (plainRun (AsyncGrid.bulkK 16 16)).1 == false

/-- Rounds of thread 0's steps and collective completions (`AGrid.runAll`, `AGrid.fireAll`), at
most `k`, until thread 0 has a bulk copy in flight; with the number of rounds. -/
def bulkRounds (L : Launch) (c : Nat → Ctx) : Nat → AGrid → Except Fault (AGrid × Nat)
  | 0, y => pure (y, 0)
  | k + 1, y =>
    if (y.bulk 0).isEmpty then do
      let (y₁, _) ← y.runAll L c 1000 [0]
      let (y₂, _) ← y₁.fireAll L c (fun _ m => Elect.low m) [0]
      let (z, j) ← bulkRounds L c k y₂
      return (z, j + 1)
    else pure (y, 0)

/-- The bulk copy of 16 bytes on an object expecting 16 (`MojoProofTest.AsyncGrid.bulkK`) on one
thread, after the rounds of `bulkRounds` from `AGrid.init`: whether thread 0 has a bulk copy in
flight, and whether it lands there (`AGrid.landBulk`). Both hold, so the next step of that run
is a bulk landing, and no `AGrid.PlainStep` (`AGrid.PlainStep.not_landBulk`). -/
def bulkMutant : Bool × Bool :=
  match startText (AsyncGrid.bulkK 16 16) 1 (fun b => [b]) with
  | .error _ => (false, false)
  | .ok (_, L, _, g, ctx) =>
    match bulkRounds L ctx 6 (AGrid.init ⟨g, Objs.empty⟩) with
    | .ok (y, _) =>
      (!(y.bulk 0).isEmpty, match y.landBulk ctx 0 0 with | .ok (some _) => true | _ => false)
    | .error _ => (false, false)

#guard bulkMutant == (true, true)

end MojoProofTest.BridgeObj
