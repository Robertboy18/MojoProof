module

public import GPUCore.Machine
public import GPUCore.Lint
public import GPUCore.Registry.Readings

/-!
# Contracts, the raw model and hardware admission

## Why contracts

Here's a decision I made for GPUCore, and why: it doesn't fix a memory model.

GPUs don't give you sequentially consistent memory. Without a fence, or a release and an acquire, one thread can
see a write from another thread and still miss an earlier one. It's tempting to prove race freedom over
sequentially consistent interleavings and move on, and it's a common shortcut. But 'race-free programs behave
sequentially consistently' is a theorem about one particular memory model, not a fact about every GPU, so assuming
it quietly assumes the thing we wanted to prove.

So instead, a contract is a vendor's memory model, written as a predicate on candidate executions (program order,
reads-from, coherence, fences, synchronization), together with the laws a theorem is allowed to use. A theorem says
which laws it needs, and then it holds for every contract that provides them. `PTX95` (PTX ISA 9.5, chapter 8) is
one contract, plain sequential consistency (`SC`) is another, and other vendors' models come in the same way. Race
freedom is then proved from those laws against the weak model itself (D1, in `GPUCore/Staged.lean`), and every
clause of a vendor contract records why we believe it in the registry.

A nice side effect is that nothing here is tied to one vendor :)

## This module

REDESIGN.md 4.1 (LANES.md A5), over the executions of GPUCore/Progress.lean's `ExecSpace`, whose
`NumRules`, `Semantics`, `Spec`, `Unconditional` and `Hangs` it reuses.

* `LawVocab`, `EdgeKind` and `Law`: the kinds of ordering edge a certificate may show, and the
  laws a theorem may take from a contract.
* `RaceOutcome`, `UBScope` and `Contract`: a contract's raw clause consistency, its applicability
  `Applies`, its surviving laws `survives`, what each law says of an execution, its order `ord`
  and race exemption `exempt`, the outcome of a race inside an applicable input, and the scope
  of its UB.
* `Contract.Race` and `Contract.MixedSizeRace`: REDESIGN.md's races, from `ord`, `exempt` and the
  conflicts and partial overlaps of the events of `ExecSpace`.
* `Ax` (the raw model) and `Hw` (hardware admission) under a numeric interpretation
  `N : NumRules`, each operation key's format and rule, which both impose (`S.admissible N`) and
  carry, with `Ax_sub_Hw` under `Contract.SurvivorsRaw` and `Hw_sub_Ax`
  where the contract applies.
* `Provides` and `D1Laws`: the laws of the raw model; `D1Laws C E` asks `chain` at the endpoint
  rules `E` that a certificate uses only (audit GPU-01), so it is antitone in `E`
  (`D1Laws.mono`), and a contract with a raw-consistent execution that breaks `chain ep` provides
  it at no `E` containing `ep` (`D1Laws.not_of_not_holds`). It asks `LawSound C` too, so that
  D1's laws give an acyclic order (`D1Laws.ordAcyclic`).
* `OrderStep`, `OrderCert` and `OrderCert.endpoints`: the ordering field of a D1
  certificate, each pair's witness built from edge kinds and chains, with at least one step
 , and the endpoint rules its chains use; `OrderCert.laws`, the D1 consumer,
  takes D1's laws at exactly those rules. `StepMeaning C` gives each step a relation that lies in
  `C.ord` where the step's law holds, `OrderCert.Orders` checks on an execution that each
  witness's steps lead from its pair's first event to its second, and `OrderCert.ord` concludes
  that each pair is ordered, transitively, and not the other way.
  `OrderCert.raceFree` concludes that there is no race when every witness is one step
  (`OrderCert.Direct`) and the pairs cover the conflicts that are not exempt (`Contract.Covers`):
  a race reads the order itself, not its transitive closure.
* Shared law meanings (audit GPU-03): `Contract.OrdAcyclic C X`, `C.ord X ℓ` acyclic at every
  location, is what `ordAcyclic` means for every contract; `LawSound C` says that `C`'s own
  meaning of the law (`Holds`) implies it, so that `Provides.ordAcyclic_sound` concludes an
  acyclic order from `Provides C .ordAcyclic` for every such contract, and
  `Contract.OrdAcyclic.asymm` makes it asymmetric. `LawSound.raw` keeps it under `Contract.raw`.
* `Unconditional.hw` (stratum U): a raw U statement reaches hardware only through applicability.
  `Hangs.hw` (stratum L): a raw hang is a hardware hang, with no applicability premise.
* R-MIXED-RAW (LANES.md A8, REDESIGN.md 4.1's `PTX95Raw` and `applies_of_raw`, for every
  contract): `Contract.raw C N` is `C` with the applicability `Contract.NoRawMixedRace C N`, no
  mixed-size race of `C` (`Contract.MixedSizeRace`) in any raw execution of `C` at `N` ("raw"
  qualifies the executions, not the race), a `@[clause]` with the reading entry
  `R-MIXED-RAW` (GPUCore/Registry/Readings.lean), so every statement over `C.raw N` prints it.
  Its raw model, races, mixed-size races, surviving laws and provided laws are those of `C`
  (`Ax_raw`, `Contract.raw_race`, `Contract.raw_mixedSizeRace`, `Contract.raw_survivorsRaw`,
  `Provides.raw`, `D1Laws.raw`, `LawSound.raw`). `applies_of_raw` and `applies_raw_of_forall` discharge its
  applicability, `Unconditional.applies_raw` from a raw U statement's race freedom, so that
  `Unconditional.hw_raw` takes a raw U statement to hardware admission under `C.raw N` with no
  applicability premise, and `Hangs.hw_raw` does the same for hangs. `PTX95Raw P O o N` is
  `(PTX95 P O o).raw N` (GPUCore/PTX95.lean). Nothing here establishes `C`'s own applicability:
  `Hw C N` is untouched.

`ExecSpace` fixes the program, so `Applies` takes the launch alone. What each law means
(`Holds`) is a field of the contract: REDESIGN.md 4.1 writes `l.Holds C X` and does not define
it, and its definition needs the reads, writes, reads-from, coherence and byte overlaps of an
execution, which `ExecSpace` does not give. So a contract may give a law name any meaning
(audit GPU-03); `ordAcyclic`, the one law stated from `ord` alone, has a shared meaning
(`Contract.OrdAcyclic`), and `LawSound` ties a contract's `Holds` to it. `Law`'s docstring says
how each generic consumer here reads each law, and which laws none reads (GPU-03's rest, shift
113). Each `Exec L` of an `ExecSpace` is a candidate, so `Execs` is the whole type and is not
written.
-/

@[expose] public section

namespace GPUCore

/-- The parameter types of edge kinds and laws (REDESIGN.md 4.1), which each vendor contract
fixes: job kinds, launch-edge kinds, path classes, static protocol words, endpoint rules, RMW
operations, scope pairs, dependency relations, Fence-SC order options and word classes. -/
structure LawVocab where
  /-- Kinds of local job wait. -/
  JobKind : Type
  /-- Kinds of launch edge. -/
  LaunchEdgeKind : Type
  /-- Classes of path, for proxy fences. -/
  PathClass : Type
  /-- Static protocol words, polled by a waiter. -/
  ProtoWord : Type
  /-- Endpoint rules of a causality chain. -/
  EndpointRule : Type
  /-- Read-modify-write operations. -/
  RMWOp : Type
  /-- Pairs of scopes. -/
  ScopePair : Type
  /-- Dependency relations. -/
  DepRel : Type
  /-- Options of the Fence-SC order. -/
  SCOrderOpt : Type
  /-- Word classes of memory fairness. -/
  WordClass : Type

/-- The kinds of ordering edge a certificate may show (REDESIGN.md 4.1). All but `pollExit` are
rf-independent: whether the edge exists does not depend on any read. -/
inductive EdgeKind (W : LawVocab) where
  /-- One phase of one barrier of `bar` or `barrier` (R-BAR-PHASE). -/
  | barPhase
  /-- barrier.cluster: a non-`.relaxed` arrive and the wait of one phase, async excluded
  (R-CBAR-PHASE). -/
  | clusterBarPhase
  /-- A local job wait of the kind `k`: cp.async.wait_group, cp.async.bulk.wait_group,
  wgmma.wait_group, tcgen05.wait. -/
  | localJobWait (k : W.JobKind)
  /-- A launch edge of the kind `k`: stream order, kernel start and end, griddepcontrol.wait,
  graphs, fabric grid exit. -/
  | launch (k : W.LaunchEdgeKind)
  /-- A release fence, then launch_dependents: gpu scope and the same domain, or sys scope. -/
  | pdlTrigger
  /-- A proxy fence from the path class `src` to `dst`. -/
  | proxyFence (src dst : W.PathClass)
  /-- The exit of a poll on the static protocol word `w` (rf-dependent). -/
  | pollExit (w : W.ProtoWord)

/-- The laws a theorem may take from a contract (REDESIGN.md 4.1). Each constructor's comment is
the law's intended reading. What a law says of an execution is the contract's field `Holds`,
which a provider may define as it likes (audit GPU-03), and only `ordAcyclic` has a meaning
stated for every contract (`Contract.OrdAcyclic`, which `LawSound` asks `Holds` to imply). The
generic consumers of this file read the laws as follows (scratch/s113/b/verify/GPU-03.lean, at
8de4fe74, where `Holds` is `True` or `False` for every law):
* `ordAcyclic`: `Provides.ordAcyclic_sound` and `D1Laws.ordAcyclic` conclude
  `Contract.OrdAcyclic` of `C.ord`, through `LawSound`.
* `edge k` and `chain ep`: `OrderCert.laws` concludes the provider's own `C.Holds s.law X`, so
  `True` where `Holds` is `True`; `OrderCert.ord` and `OrderCert.raceFree` conclude orders in
  `C.ord` only through a `StepMeaning C`, whose `sound` puts each step's relation in `C.ord` where
  the step's law holds, so a provider's meaning gives no order that `C.ord` lacks.
* every law of `survives`: `Hw` asks the provider's `Holds` of it, so a `Holds` that is `True`
  drops the survivors from `Hw`, and one that is `False` empties `Hw` when a law survives, and
  every statement over `Hw`'s executions then holds vacuously; `Hangs.hw` asks
  `Contract.SurvivorsRaw`.
* `noReadFuture`, `noReadStale`, `coOrd` and `coTotalStrong`: fields of `D1Laws`, which no
  generic theorem reads but to rebuild the bundle (`D1Laws.mono`, `D1Laws.raw`).
* `rmwAtomic`, `ntaSem`, `ntaExit` and `fenceSC`: no generic consumer; `memFair`: none but the
  strata linter's rule R1 (GPUCore/Lint.lean), which reads its name, not its meaning.

The laws other than `ordAcyclic` speak of reads-from, coherence, base paths, atomics,
dependencies, fences, certificate witnesses or the word classes of memory fairness (`W.WordClass`,
not the `ExecSpace`'s), none of which a `Contract` or an `ExecSpace` gives, so they have no shared
meaning here, and none is pretended: a theorem that needs what one says takes it from the
provider's definition (PTX: `PTX.Cand.holds`, GPUCore/PTX95.lean, which GPUCore/PTXValue.lean
reads), and a certificate's order from a `StepMeaning`. -/
inductive Law (W : LawVocab) where
  /-- A read does not read from a write it precedes in `ord`. -/
  | noReadFuture
  /-- A read does not read from a write that an `ord`-earlier overlapping write follows in
  coherence. -/
  | noReadStale
  /-- Overlapping writes ordered by `ord` are ordered the same way in coherence. -/
  | coOrd
  /-- `ord` is acyclic. -/
  | ordAcyclic
  /-- Base paths over any addresses compose, with the endpoint rule `ep` checked per related
  pair. -/
  | chain (ep : W.EndpointRule)
  /-- Every certificate witness of the edge kind `k` lies in `ord`. -/
  | edge (k : EdgeKind W)
  /-- Overlapping atomics `op` with the scope pair `sc` on memory of the kind `k` are serial
  (R-RMW-SERIAL). -/
  | rmwAtomic (op : W.RMWOp) (sc : W.ScopePair) (k : MemKind)
  /-- Coherence is total on strong overlapping writes. -/
  | coTotalStrong
  /-- No thin air, over the dependency relation `dep` (D2 only). -/
  | ntaSem (dep : W.DepRel)
  /-- No thin-air poll exits, over the dependency relation `dep`. -/
  | ntaExit (dep : W.DepRel)
  /-- The Fence-SC order, with the option `o`. -/
  | fenceSC (o : W.SCOrderOpt)
  /-- Memory fairness for words of the class `w` on memory of the kind `k`; liveness only,
  never in U. -/
  | memFair (k : MemKind) (w : W.WordClass)

/-- What a race inside an applicable input means (REDESIGN.md 4.1): UB (Vulkan, C++), an
undefined read value (AMDGPU), or defined behaviour (PTX, uniform size). -/
inductive RaceOutcome where
  /-- The race is UB. -/
  | ub
  /-- The racing read's value is undefined. -/
  | undefRead
  /-- The race has defined behaviour. -/
  | defined
  deriving Repr, DecidableEq

/-- What a contract's UB voids (REDESIGN.md 4.1): the execution that shows it, or the whole
input. -/
inductive UBScope where
  /-- UB voids the execution that shows it. -/
  | perExecution
  /-- UB in any execution voids the whole input. -/
  | perInput
  deriving Repr, DecidableEq

/-- A memory contract over the executions of `S` with the law vocabulary `W` (REDESIGN.md 4.1):
its raw clause consistency; its applicability at a launch, when its clauses govern the hardware
runs; the laws that survive on hardware where it does not apply; what each law says of an
execution; its order per location and its race exemption; the outcome of a race inside an
applicable input; the scope of its UB; and the names of its clauses. -/
structure Contract (S : ExecSpace) (W : LawVocab) where
  /-- Raw clause consistency: the contract's clauses imposed on a candidate. -/
  Consistent : ∀ {L}, S.Exec L → Prop
  /-- Applicability: the clauses govern the hardware runs of the program at the launch. -/
  Applies : S.Launch → Prop
  /-- The laws that hold on hardware even where the contract does not apply. -/
  survives : List (Law W)
  /-- `Holds l X`: the execution `X` keeps the law `l`. -/
  Holds : Law W → ∀ {L}, S.Exec L → Prop
  /-- `ord X ℓ a b`: the event `a` of `X` is ordered before `b` for the location `ℓ` (PTX:
  causality order; Vulkan: location-ordered; AMDGPU: happens-before with scope inclusion). -/
  ord : ∀ {L} (X : S.Exec L), S.Loc → S.Ev X → S.Ev X → Prop
  /-- `exempt X a b`: the pair `a`, `b` is exempt from races (moral strength, mutually ordered
  atomics). -/
  exempt : ∀ {L} (X : S.Exec L), S.Ev X → S.Ev X → Prop
  /-- What a race inside an applicable input means. -/
  outcome : RaceOutcome
  /-- What the contract's UB voids. -/
  ubScope : UBScope
  /-- The names of the contract's clauses. -/
  clauses : List String

variable {S : ExecSpace} {W : LawVocab}

/-- `X` has a race under `C` (REDESIGN.md 4.1): two events that conflict at a location, ordered
neither way by `C.ord` there, and not exempt. -/
def Contract.Race (C : Contract S W) {L : S.Launch} (X : S.Exec L) : Prop :=
  ∃ a b ℓ, S.Conflict X a b ℓ ∧ ¬ C.ord X ℓ a b ∧ ¬ C.ord X ℓ b a ∧ ¬ C.exempt X a b

/-- `X` has a mixed-size race under `C` (REDESIGN.md 4.1): a race of two events whose bytes
overlap partially. -/
def Contract.MixedSizeRace (C : Contract S W) {L : S.Launch} (X : S.Exec L) : Prop :=
  ∃ a b ℓ, S.Conflict X a b ℓ ∧ S.PartialOverlap X a b ∧ ¬ C.ord X ℓ a b ∧ ¬ C.ord X ℓ b a ∧
    ¬ C.exempt X a b

/-- The raw model of `C` under the numeric interpretation `N` (REDESIGN.md 4.1): every candidate
that satisfies the clauses and is numerically admissible, with the contract's races and `N`. -/
def Ax (C : Contract S W) (N : NumRules) : Semantics S :=
  ⟨fun _ => {X | C.Consistent X ∧ S.admissible N X}, C.Race, N⟩

/-- Hardware admission under `C` and `N` (REDESIGN.md 4.1): every numerically admissible
candidate that keeps the surviving laws and, where the contract applies, satisfies the clauses,
with the contract's races and `N`. -/
def Hw (C : Contract S W) (N : NumRules) : Semantics S :=
  ⟨fun L => {X | S.admissible N X ∧ (∀ l ∈ C.survives, C.Holds l X) ∧
    (C.Applies L → C.Consistent X)}, C.Race, N⟩

/-- The surviving laws of `C` hold on its raw-consistent candidates (REDESIGN.md 4.1). -/
def Contract.SurvivorsRaw (C : Contract S W) : Prop :=
  ∀ l ∈ C.survives, ∀ {L} (X : S.Exec L), C.Consistent X → C.Holds l X

/-- When the surviving laws hold raw, every raw execution is admitted by hardware (REDESIGN.md
4.1). -/
theorem Ax_sub_Hw {C : Contract S W} {N : NumRules} {L : S.Launch} (hs : C.SurvivorsRaw) :
    (Ax C N).execs L ⊆ (Hw C N).execs L := by
  intro X hX
  have hX' : C.Consistent X ∧ S.admissible N X := hX
  show S.admissible N X ∧ (∀ l ∈ C.survives, C.Holds l X) ∧ (C.Applies L → C.Consistent X)
  exact ⟨hX'.2, fun l hl => hs l hl X hX'.1, fun _ => hX'.1⟩

/-- Where the contract applies, every hardware execution is raw (REDESIGN.md 4.1). -/
theorem Hw_sub_Ax {C : Contract S W} {N : NumRules} {L : S.Launch} (h : C.Applies L) :
    (Hw C N).execs L ⊆ (Ax C N).execs L := by
  intro X hX
  have hX' : S.admissible N X ∧ (∀ l ∈ C.survives, C.Holds l X) ∧
      (C.Applies L → C.Consistent X) := hX
  show C.Consistent X ∧ S.admissible N X
  exact ⟨hX'.2.2 h, hX'.1⟩

/-- The law `l` of the raw model of `C` (REDESIGN.md 4.1): it holds on every raw-consistent
candidate. On hardware it holds only where `C` applies, unless it is one of `C.survives`. -/
class Provides (C : Contract S W) (l : Law W) : Prop where
  /-- Every raw-consistent candidate keeps `l`. -/
  holds : ∀ {L} (X : S.Exec L), C.Consistent X → C.Holds l X

/-! ## Shared law meanings (audit GPU-03) -/

/-- The shared meaning of `ordAcyclic` (REDESIGN.md 4.1, audit GPU-03): `C.ord X ℓ` has no cycle
at any location `ℓ`. `C.Holds .ordAcyclic X` is what `C` says the law means; this is what the law
means, stated once from `C.ord` for every contract. -/
def Contract.OrdAcyclic (C : Contract S W) {L : S.Launch} (X : S.Exec L) : Prop :=
  ∀ ℓ a, ¬ Relation.TransGen (C.ord X ℓ) a a

/-- `C`'s meaning of each law that has a shared meaning implies it (audit GPU-03):
`C.Holds .ordAcyclic X` gives `Contract.OrdAcyclic C X`. `Holds` is a field of the contract, so a
contract may give a law name any meaning, `True` included, and `Provides C l` alone tells a
consumer nothing about `C`'s relations; a consumer that needs what `ordAcyclic` says takes
`LawSound C` with it (`Provides.ordAcyclic_sound`). The other laws speak of reads-from,
coherence, certificate witnesses or base paths, which `ExecSpace` does not give, so they have no
shared meaning here. -/
class LawSound (C : Contract S W) : Prop where
  /-- `C.Holds .ordAcyclic X` implies `Contract.OrdAcyclic C X`. -/
  ordAcyclic : ∀ {L} (X : S.Exec L), C.Holds .ordAcyclic X → C.OrdAcyclic X

/-! ## D1's laws -/

/-- The six raw laws of D1 (REDESIGN.md 4.3) at the endpoint rules `E` that a certificate uses:
`noReadFuture`, `noReadStale`, `coOrd`, `ordAcyclic`, `chain` at every endpoint rule of `E`, and
`coTotalStrong`. `rmwAtomic` and the edge laws stay separate premises. A contract provides D1's
laws at `E` exactly when it provides the chains of `E` (and the other five), so a certificate
that orders a pair through an endpoint rule outside `E` cannot use them (audit GPU-01: shift
102's `D1Laws` asked `chain` at every endpoint rule of the vocabulary, which a contract may
justify only at some). The bundle also asks `LawSound C`, so that its `ordAcyclic` is the shared
one and every contract with D1's laws has an acyclic order on its raw-consistent executions
(`D1Laws.ordAcyclic`; audit 103 F9: round 103 asked `Provides C .ordAcyclic` alone, which a
contract whose `Holds` is `True` provides while its order has a self-loop,
GPUCoreTest/Contract.lean `cyclicContract_not_d1Laws`). -/
class D1Laws (C : Contract S W) (E : Set W.EndpointRule) : Prop where
  /-- `noReadFuture`. -/
  rf : Provides C .noReadFuture
  /-- `noReadStale`. -/
  rs : Provides C .noReadStale
  /-- `coOrd`. -/
  co : Provides C .coOrd
  /-- `ordAcyclic`. -/
  ac : Provides C .ordAcyclic
  /-- `chain`, at every endpoint rule of `E`. -/
  ch : ∀ ep ∈ E, Provides C (.chain ep)
  /-- `coTotalStrong`. -/
  ct : Provides C .coTotalStrong
  /-- `C`'s meaning of `ordAcyclic` is the shared one. -/
  sound : LawSound C

/-- D1's laws at `E'` give them at every `E ⊆ E'`: a certificate that uses fewer endpoint rules
asks less (audit GPU-01). -/
@[stratum U]
theorem D1Laws.mono {C : Contract S W} {E E' : Set W.EndpointRule} (hE : E ⊆ E')
    [h : D1Laws C E'] : D1Laws C E :=
  ⟨h.rf, h.rs, h.co, h.ac, fun ep hep => h.ch ep (hE hep), h.ct, h.sound⟩

/-- A contract with a raw-consistent execution that breaks `chain ep` satisfies the full `D1Laws`
bundle at no `E` containing `ep` (audit GPU-01): a certificate that orders a pair through `ep`
cannot take its laws from that contract. -/
@[stratum U]
theorem D1Laws.not_of_not_holds {C : Contract S W} {E : Set W.EndpointRule}
    {ep : W.EndpointRule} (hep : ep ∈ E) {L : S.Launch} (X : S.Exec L) (hX : C.Consistent X)
    (hn : ¬ C.Holds (.chain ep) X) : ¬ D1Laws C E :=
  fun h => hn ((h.ch ep hep).holds X hX)

/-- **D1's laws give an acyclic order**, for every contract and set of endpoint
rules: when `C` provides D1's laws at `E`, `C.ord` is acyclic at every location on every
raw-consistent execution, since the bundle asks `LawSound C` with `Provides C .ordAcyclic`. -/
@[stratum U]
theorem D1Laws.ordAcyclic {C : Contract S W} {E : Set W.EndpointRule} [h : D1Laws C E]
    {L : S.Launch} (X : S.Exec L) (hX : C.Consistent X) : C.OrdAcyclic X :=
  h.sound.ordAcyclic X (h.ac.holds X hX)

/-- **A consumer of `Provides C .ordAcyclic`** (audit GPU-03), for every contract whose meaning of
the law is sound (`LawSound`): `C.ord` is acyclic at every location on every raw-consistent
execution. -/
@[stratum U]
theorem Provides.ordAcyclic_sound {C : Contract S W} [hs : LawSound C]
    [h : Provides C .ordAcyclic] {L : S.Launch} (X : S.Exec L) (hX : C.Consistent X) :
    C.OrdAcyclic X :=
  hs.ordAcyclic X (h.holds X hX)

/-- An acyclic order is asymmetric, so irreflexive, at every location. -/
@[stratum U]
theorem Contract.OrdAcyclic.asymm {C : Contract S W} {L : S.Launch} {X : S.Exec L}
    (h : C.OrdAcyclic X) {ℓ : S.Loc} {a b : S.Ev X} (hab : C.ord X ℓ a b) : ¬ C.ord X ℓ b a :=
  fun hba => h ℓ a (.tail (.single hab) hba)

/-! ## Ordering certificates -/

/-- One step of an ordering witness of a D1 certificate (REDESIGN.md 4.3: "a witness built from
edge kinds and `chain`"): an edge of the kind `k`, or a causality chain at the endpoint rule
`ep`. -/
inductive OrderStep (W : LawVocab) where
  /-- An edge of the kind `k`. -/
  | edge (k : EdgeKind W)
  /-- A causality chain at the endpoint rule `ep`. -/
  | chain (ep : W.EndpointRule)

/-- The law a step asks: `edge k` or `chain ep`. -/
def OrderStep.law : OrderStep W → Law W
  | .edge k => .edge k
  | .chain ep => .chain ep

/-- The ordering field of a D1 certificate (REDESIGN.md 4.3's `StagedCert`: "every conflicting
pair of the skeleton has a witness built from edge kinds and `chain`"): for each
pair of the type `Pair`, the steps of its ordering witness, which has at least one step
(round 104's certificate accepted the empty witness, which orders nothing, for
every pair). `OrderCert.Orders` checks on an execution that the steps of each witness lead from
its pair's first event to its second, and `OrderCert.ord` concludes that the pair is ordered;
`OrderCert.raceFree` concludes that there is no race from one-step witnesses whose pairs cover the
conflicts.
`StagedCert` (GPUCore/Staged.lean, audit GPU-01) is the certificate with this field, whose check
is `OrderCert.Orders`; its module docstring says why its other fields (stages, steering, protocol
words, lag, poll forms, lifetimes and resources) are absent. -/
structure OrderCert (W : LawVocab) (Pair : Type) where
  /-- The steps of the ordering witness of each pair. -/
  witness : Pair → List (OrderStep W)
  /-- Every pair's witness has a step. -/
  nonempty : ∀ p, witness p ≠ []

/-- The endpoint rules the certificate `c` uses: those of the chain steps of its witnesses
(round 103's `D1Laws C E` took `E` from its caller, not from a certificate). -/
def OrderCert.endpoints {Pair : Type} (c : OrderCert W Pair) : Set W.EndpointRule :=
  {ep | ∃ p, OrderStep.chain ep ∈ c.witness p}

/-- **The D1 consumer of an ordering certificate**, for every contract,
certificate and raw-consistent execution: D1's laws at the endpoint rules that the certificate
uses (`OrderCert.endpoints`), with the edge laws of its edge steps as separate premises
(REDESIGN.md 4.3), give the law of every step of every witness, and an acyclic order
(`D1Laws.ordAcyclic`). A contract that lacks the chain of a rule the certificate does not use
still serves it (GPUCoreTest/PTX95.lean `genCert_laws`). -/
@[stratum U]
theorem OrderCert.laws {C : Contract S W} {Pair : Type} (c : OrderCert W Pair)
    [h : D1Laws C c.endpoints] (he : ∀ p k, OrderStep.edge k ∈ c.witness p → Provides C (.edge k))
    {L : S.Launch} (X : S.Exec L) (hX : C.Consistent X) :
    (∀ p, ∀ s ∈ c.witness p, C.Holds s.law X) ∧ C.OrdAcyclic X := by
  refine ⟨fun p s hs => ?_, D1Laws.ordAcyclic (E := c.endpoints) X hX⟩
  cases s with
  | edge k => exact (he p k hs).holds X hX
  | chain ep => exact (h.ch ep ⟨p, hs⟩).holds X hX

/-- What the steps of ordering witnesses mean for the contract `C` (REDESIGN.md
4.1's laws `edge k`, "every certificate witness of the edge kind `k` lies in `ord`", and
`chain ep`, base paths whose ends meet the endpoint rule `ep`): the relation `rel X s ℓ` between
the events of `X` that the step `s` stands for at the location `ℓ`, which lies in `C.ord X ℓ` on
every execution that keeps the step's law (`OrderStep.law`). -/
structure StepMeaning (C : Contract S W) where
  /-- `rel X s ℓ a b`: the step `s` leads from `a` to `b` at `ℓ` on `X`. -/
  rel : ∀ {L : S.Launch} (X : S.Exec L), OrderStep W → S.Loc → S.Ev X → S.Ev X → Prop
  /-- On an execution that keeps the law of `s`, the relation of `s` lies in `C.ord`. -/
  sound : ∀ {L : S.Launch} (X : S.Exec L) (s : OrderStep W), C.Holds s.law X →
    ∀ ℓ a b, rel X s ℓ a b → C.ord X ℓ a b

/-- `OrderStep.Path r l a b`: the steps `l` lead from `a` to `b`, the step `s`
through the relation `r s`. -/
inductive OrderStep.Path {E : Type} (r : OrderStep W → E → E → Prop) :
    List (OrderStep W) → E → E → Prop where
  /-- No step leads from `a` to itself. -/
  | nil (a : E) : OrderStep.Path r [] a a
  /-- The step `s` from `a` to `b`, then the steps `l` from `b` to `c`. -/
  | cons {s : OrderStep W} {l : List (OrderStep W)} {a b c : E} (hs : r s a b)
      (hl : OrderStep.Path r l b c) : OrderStep.Path r (s :: l) a c

/-- `c.Orders M X ends`, the check of the certificate `c` on the execution `X`:
each pair `p`, at the location `(ends p).1` from the event `(ends p).2.1` to `(ends p).2.2`, is
ordered by the steps of its witness: they lead from the first event to the second, each through
its relation under `M` (`OrderStep.Path`). -/
def OrderCert.Orders {C : Contract S W} {Pair : Type} (c : OrderCert W Pair) (M : StepMeaning C)
    {L : S.Launch} (X : S.Exec L) (ends : Pair → S.Loc × S.Ev X × S.Ev X) : Prop :=
  ∀ p, OrderStep.Path (fun s => M.rel X s (ends p).1) (c.witness p) (ends p).2.1 (ends p).2.2

/-- **A checked ordering certificate orders its pairs**, for every contract,
certificate, meaning of steps, raw-consistent execution and ends of the pairs: when `C` provides
D1's laws at the endpoint rules that `c` uses and the edge laws of its edge steps, and `c`'s
check passes on `X` (`OrderCert.Orders`), each pair is ordered from its first event to its second
by `C.ord` at its location, transitively, and not the other way. -/
@[stratum U]
theorem OrderCert.ord {C : Contract S W} {Pair : Type} (c : OrderCert W Pair) (M : StepMeaning C)
    [h : D1Laws C c.endpoints] (he : ∀ p k, OrderStep.edge k ∈ c.witness p → Provides C (.edge k))
    {L : S.Launch} (X : S.Exec L) (hX : C.Consistent X) (ends : Pair → S.Loc × S.Ev X × S.Ev X)
    (ho : c.Orders M X ends) (p : Pair) :
    Relation.TransGen (C.ord X (ends p).1) (ends p).2.1 (ends p).2.2 ∧
      ¬ Relation.TransGen (C.ord X (ends p).1) (ends p).2.2 (ends p).2.1 := by
  obtain ⟨hl, hac⟩ := c.laws he X hX
  have path : ∀ l a b, OrderStep.Path (fun s => M.rel X s (ends p).1) l a b →
      (∀ s ∈ l, C.Holds s.law X) → Relation.ReflTransGen (C.ord X (ends p).1) a b := by
    intro l a b hp
    induction hp with
    | nil => exact fun _ => .refl
    | cons hs _ ih =>
      exact fun hh => .head (M.sound X _ (hh _ (List.mem_cons_self ..)) _ _ _ hs)
        (ih fun s hs' => hh s (List.mem_cons_of_mem _ hs'))
  have path1 : ∀ l a b, OrderStep.Path (fun s => M.rel X s (ends p).1) l a b → l ≠ [] →
      (∀ s ∈ l, C.Holds s.law X) → Relation.TransGen (C.ord X (ends p).1) a b := by
    intro l a b hp
    cases hp with
    | nil => exact fun hne => absurd rfl hne
    | cons hs hrest =>
      exact fun _ hh => .head' (M.sound X _ (hh _ (List.mem_cons_self ..)) _ _ _ hs)
        (path _ _ _ hrest fun s hs' => hh s (List.mem_cons_of_mem _ hs'))
  have ht := path1 _ _ _ (ho p) (c.nonempty p) (hl p)
  exact ⟨ht, fun hb => hac _ _ (ht.trans hb)⟩

/-- `c.Direct`: the witness of every pair of the certificate `c` is one step.
`Contract.Race` reads `C.ord` itself, not its transitive closure, so a one-step witness orders its
pair as a race asks (`OrderCert.raceFree`), and a longer one orders it transitively only
(`OrderCert.ord`). -/
def OrderCert.Direct {Pair : Type} (c : OrderCert W Pair) : Prop :=
  ∀ p, ∃ s, c.witness p = [s]

/-- `C.Covers X ends`: the pairs whose ends are given by `ends` cover the
conflicts of `X` that `C` does not exempt: for every two events `a` and `b` that conflict at the
location `ℓ` and that `C` does not exempt, some pair has the ends `(ℓ, a, b)` or `(ℓ, b, a)`. -/
def Contract.Covers (C : Contract S W) {L : S.Launch} (X : S.Exec L) {Pair : Type}
    (ends : Pair → S.Loc × S.Ev X × S.Ev X) : Prop :=
  ∀ a b ℓ, S.Conflict X a b ℓ → ¬ C.exempt X a b → ∃ p, ends p = (ℓ, a, b) ∨ ends p = (ℓ, b, a)

/-- **A checked ordering certificate that covers the conflicts excludes a race**,
for every contract, certificate, meaning of steps, execution and ends of the pairs: when the law
of every step of every witness holds on `X`, every witness is one step (`OrderCert.Direct`), the
check of `c` passes on `X` (`OrderCert.Orders`) and its pairs cover the conflicts of `X` that `C`
does not exempt (`Contract.Covers`), `X` has no race under `C` (`Contract.Race`). It asks no
consistency of `X`. For `PTX95` it gives T-SC's premise, no raw data race, only when every event
is reached (`PTX95.tsc_of_cert`). -/
@[stratum U]
theorem OrderCert.raceFree {C : Contract S W} {Pair : Type} (c : OrderCert W Pair)
    (M : StepMeaning C) {L : S.Launch} (X : S.Exec L) (ends : Pair → S.Loc × S.Ev X × S.Ev X)
    (hl : ∀ p, ∀ s ∈ c.witness p, C.Holds s.law X) (hd : c.Direct) (ho : c.Orders M X ends)
    (hc : C.Covers X ends) : ¬ C.Race X := by
  rintro ⟨a, b, ℓ, hab, h₁, h₂, he⟩
  obtain ⟨p, hp⟩ := hc a b ℓ hab he
  obtain ⟨s, hs⟩ := hd p
  have one : ∀ {x y : S.Ev X}, OrderStep.Path (fun s => M.rel X s (ends p).1) [s] x y →
      M.rel X s (ends p).1 x y := by
    intro x y h
    cases h with
    | cons hr hn => cases hn; exact hr
  have hpath := ho p
  rw [hs] at hpath
  have hord := M.sound X s (hl p s (by rw [hs]; exact List.mem_singleton_self s)) _ _ _
    (one hpath)
  rcases hp with hp | hp <;> rw [hp] at hord
  exacts [h₁ hord, h₂ hord]

/-- A raw U statement reaches hardware only through applicability (REDESIGN.md 4.1): if the raw
model of `C` meets `Sp` unconditionally and `C` applies at every admitted launch, hardware
admission meets it too. -/
@[stratum U]
theorem Unconditional.hw {C : Contract S W} {N : NumRules} {Sp : Spec S}
    (h : Unconditional (Ax C N) Sp) (hap : ∀ L ∈ Sp.admits, C.Applies L) :
    Unconditional (Hw C N) Sp where
  safe L hL X hX := h.safe L hL X (Hw_sub_Ax (hap L hL) hX)
  raceFree L hL X hX := h.raceFree L hL X (Hw_sub_Ax (hap L hL) hX)
  «partial» L hL X hX := h.partial L hL X (Hw_sub_Ax (hap L hL) hX)
  blocking hb L hL hr X hX := h.blocking hb L hL hr X (Hw_sub_Ax (hap L hL) hX)

/-- **The old strength of U reaches hardware the same way** (for every contract,
numeric interpretation and specification): if the raw model of `C` meets `UnconditionalMixed`,
U with the space's observed mixed-size races excluded, and `C` applies at every admitted launch,
hardware admission meets it too (`Unconditional.hw`, and `Hw_sub_Ax` for the observation). -/
@[stratum U]
theorem UnconditionalMixed.hw {C : Contract S W} {N : NumRules} {Sp : Spec S}
    (h : UnconditionalMixed (Ax C N) Sp) (hap : ∀ L ∈ Sp.admits, C.Applies L) :
    UnconditionalMixed (Hw C N) Sp :=
  ⟨Unconditional.hw h.1 hap, fun L hL X hX => h.2 L hL X (Hw_sub_Ax (hap L hL) hX)⟩

/-- Countermodels need no applicability (REDESIGN.md 4.1): when the surviving laws hold raw, a
hang of the raw model of `C` is a hang of hardware admission. -/
@[stratum L]
theorem Hangs.hw {C : Contract S W} {N : NumRules} {Sp : Spec S} {PM : ProgressModel S}
    (hs : C.SurvivorsRaw) (h : Hangs (Ax C N) Sp PM) : Hangs (Hw C N) Sp PM := by
  obtain ⟨L, hL, X, hX, hrest⟩ := h
  exact ⟨L, hL, X, Ax_sub_Hw hs hX, hrest⟩

/-! ## R-MIXED-RAW: applicability over the raw executions -/

/-- A mixed-size race is a race (REDESIGN.md 4.1): the same pair without its partial overlap. -/
theorem Contract.MixedSizeRace.race {C : Contract S W} {L : S.Launch} {X : S.Exec L}
    (h : C.MixedSizeRace X) : C.Race X :=
  let ⟨a, b, ℓ, hc, _, h₁, h₂, h₃⟩ := h
  ⟨a, b, ℓ, hc, h₁, h₂, h₃⟩

/-- **R-MIXED-RAW** (REDESIGN.md 4.1, a reading of PTX ISA 9.5 §8.7.2): no raw execution of `C`
at `L` under `N` has a mixed-size race of `C` itself (`Contract.MixedSizeRace`). "Raw" qualifies
the executions (`Ax`), not the race. It is the applicability of `C.raw N`. The clause carries
the registry entry `R-MIXED-RAW`, so the footprint of every statement over `C.raw N` prints it,
in place of REDESIGN.md's premise `Reading .rMixedRaw`. -/
@[clause Registry.r_mixed_raw]
def Contract.NoRawMixedRace (C : Contract S W) (N : NumRules) (L : S.Launch) : Prop :=
  ∀ X ∈ (Ax C N).execs L, ¬ C.MixedSizeRace X

/-- The contract `C` read under R-MIXED-RAW at the numeric interpretation `N` (REDESIGN.md 4.1:
`PTX95Raw o N` is this contract for `PTX95 o`): every field of `C` but `Applies`, which
quantifies over the raw executions of `C` at `N` (`Contract.NoRawMixedRace`). It does not
establish the applicability of `C` itself. -/
def Contract.raw (C : Contract S W) (N : NumRules) : Contract S W :=
  { C with Applies := C.NoRawMixedRace N }

/-- **R-MIXED-RAW's applicability** (REDESIGN.md 4.1, `applies_of_raw`): when no raw execution of
`C` at `L` under `N` has a mixed-size race, `C.raw N` applies at `L`. -/
@[stratum U]
theorem applies_of_raw {C : Contract S W} {N : NumRules} {L : S.Launch}
    (h : ∀ X ∈ (Ax C N).execs L, ¬ C.MixedSizeRace X) : (C.raw N).Applies L :=
  h

/-- Every-candidate applicability gives R-MIXED-RAW's (REDESIGN.md 4.1: the every-candidate
reading is the most demanding, so a proof of it holds under every narrower one): when no
execution of `L` has a mixed-size race under `C`, `C.raw N` applies at `L`. -/
@[stratum U]
theorem applies_raw_of_forall {C : Contract S W} {N : NumRules} {L : S.Launch}
    (h : ∀ X : S.Exec L, ¬ C.MixedSizeRace X) : (C.raw N).Applies L :=
  applies_of_raw fun X _ => h X

/-- The raw model of `C.raw N'` under `N` is that of `C`: the two contracts have the same clauses
and races. -/
@[stratum U]
theorem Ax_raw (C : Contract S W) (N N' : NumRules) : Ax (C.raw N') N = Ax C N :=
  rfl

/-- The races of `C.raw N` are those of `C`. -/
@[stratum U]
theorem Contract.raw_race (C : Contract S W) (N : NumRules) {L : S.Launch} (X : S.Exec L) :
    (C.raw N).Race X ↔ C.Race X :=
  Iff.rfl

/-- The mixed-size races of `C.raw N` are those of `C`. -/
@[stratum U]
theorem Contract.raw_mixedSizeRace (C : Contract S W) (N : NumRules) {L : S.Launch}
    (X : S.Exec L) : (C.raw N).MixedSizeRace X ↔ C.MixedSizeRace X :=
  Iff.rfl

/-- The surviving laws of `C.raw N` hold raw exactly when those of `C` do. -/
@[stratum U]
theorem Contract.raw_survivorsRaw (C : Contract S W) (N : NumRules) :
    (C.raw N).SurvivorsRaw ↔ C.SurvivorsRaw :=
  Iff.rfl

/-- Every law that the raw model of `C` provides, that of `C.raw N` provides. -/
@[stratum U]
theorem Provides.raw {C : Contract S W} {l : Law W} (N : NumRules) [h : Provides C l] :
    Provides (C.raw N) l :=
  ⟨fun X hX => h.holds X hX⟩

/-- The six raw laws of D1 for `C` at the endpoint rules `E` are those of `C.raw N`. -/
@[stratum U]
theorem D1Laws.raw {C : Contract S W} {E : Set W.EndpointRule} (N : NumRules) [h : D1Laws C E] :
    D1Laws (C.raw N) E :=
  ⟨Provides.raw (h := h.rf) N, Provides.raw (h := h.rs) N, Provides.raw (h := h.co) N,
    Provides.raw (h := h.ac) N, fun ep hep => Provides.raw (h := h.ch ep hep) N,
    Provides.raw (h := h.ct) N, ⟨fun X hX => h.sound.ordAcyclic X hX⟩⟩

/-- `C.raw N` keeps `C`'s order and law meanings, so it is `LawSound` when `C` is (audit
GPU-03). -/
@[stratum U]
theorem LawSound.raw {C : Contract S W} (N : NumRules) [h : LawSound C] : LawSound (C.raw N) :=
  ⟨fun X hX => h.ordAcyclic X hX⟩

/-- A raw U statement discharges R-MIXED-RAW (REDESIGN.md 4.1): its race freedom excludes every
race, mixed-size ones included, from the raw executions of each admitted launch, so `C.raw N`
applies there. -/
@[stratum U]
theorem Unconditional.applies_raw {C : Contract S W} {N : NumRules} {Sp : Spec S}
    (h : Unconditional (Ax C N) Sp) : ∀ L ∈ Sp.admits, (C.raw N).Applies L :=
  fun L hL => applies_of_raw fun X hX hm => (h.raceFree L hL X hX).1 hm.race

/-- **The hardware corollary on the R-MIXED-RAW route** (REDESIGN.md 4.1): a raw U statement of
`C` under `N` holds of hardware admission under `C.raw N` at `N`, with no applicability premise;
its footprint prints R-MIXED-RAW. It says nothing of `Hw C N`, whose applicability is `C`'s
own. -/
@[stratum U]
theorem Unconditional.hw_raw {C : Contract S W} {N : NumRules} {Sp : Spec S}
    (h : Unconditional (Ax C N) Sp) : Unconditional (Hw (C.raw N) N) Sp :=
  Unconditional.hw (C := C.raw N) h h.applies_raw

/-- A raw hang is a hang of hardware admission under `C.raw N` (REDESIGN.md 4.1), when the
surviving laws of `C` hold raw. -/
@[stratum L]
theorem Hangs.hw_raw {C : Contract S W} {N : NumRules} {Sp : Spec S} {PM : ProgressModel S}
    (hs : C.SurvivorsRaw) (h : Hangs (Ax C N) Sp PM) : Hangs (Hw (C.raw N) N) Sp PM :=
  Hangs.hw (C := C.raw N) hs h

end GPUCore
