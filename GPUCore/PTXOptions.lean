module

/-!
# The axiom options of the PTX 9.5 transcription

REDESIGN.md 4.6 (LANES.md A5): `PTXOptions`, one field for each point on which the readings of
PTX chapter 8 disagree, so that every PTX verdict and theorem is per option.

* `SCPerLoc`, `FenceProxy`, `CausalityShape`, `FenceSCBase` and `NTA`, the field types.
* `PTXOptions`, the six fields; `scOrderFix` is an `Option Bool`.

REDESIGN.md 4.6 names the six field types and gives the values of `scPerLoc` (separate or
derived), `scOrderFix` (none, original, repaired) and `nta` (absent, syntactic, semantic), and the
"no Fence-SC axiom" value of `fenceSC`. The other values are readings, printed on their
constructors: `FenceProxy`'s two values (the generic proxy or not, proposals/realism.md:238 and
LANDSCAPE.md:914), `CausalityShape`'s two shapes and `FenceSCBase`'s base and full causality
(LANDSCAPE.md:700).

Not here: `PTX95` itself, the option order, `PTXOptions.bot`, `PTXOptions.tops` and `tsc_ptx95`
(LANES.md A8, REDESIGN.md 4.2 and 4.6), which are in GPUCore/PTX95.lean, since the order is
proved from `PTX95`'s clauses.

The file imports nothing but Lean's prelude (`Init`).
-/

@[expose] public section

namespace GPUCore

/-- SC per location in the PTX transcription (REDESIGN.md 4.6; NVlabs/mixedproxy issue #6, open
since 2023): its own axiom, or derived from the others. -/
inductive SCPerLoc where
  /-- SC per location is an axiom of its own. -/
  | separate
  /-- SC per location is derived from the other axioms: it adds no axiom. -/
  | derived
  deriving Repr, DecidableEq

/-- Which proxy a fence that names none acts in (REDESIGN.md 4.6; NVlabs/mixedproxy issue #4).
The two values are a reading (proposals/realism.md:238, LANDSCAPE.md:914): chapter 8 never says
which proxy such a fence uses. -/
inductive FenceProxy where
  /-- The fence acts in the generic proxy: NVIDIA's stated intent in mixedproxy issue #4, and
  Dat3M's tagging of such fences as GEN (a reading). -/
  | generic
  /-- The fence does not act in the generic proxy: the NVlabs Alloy model at HEAD, which allows
  the stale outcome of fence-based message passing (a reading). -/
  | notGeneric
  deriving Repr, DecidableEq

/-- The shape of causality order in the PTX transcription (REDESIGN.md 4.6, renamed from `Shape`,
which is the level forest of REDESIGN.md 3.2). The two shapes are a reading of LANDSCAPE.md:700,
"Causality with rf|fr or (rf|co|fr)?". -/
inductive CausalityShape where
  /-- The shape LANDSCAPE.md:700 writes `rf|fr` (a reading). -/
  | rfFr
  /-- The shape LANDSCAPE.md:700 writes `(rf|co|fr)?` (a reading). -/
  | rfCoFr
  deriving Repr, DecidableEq

/-- The Fence-SC axiom of the PTX transcription (REDESIGN.md 4.6): none, or over base or full
causality. The base and full values are a reading of LANDSCAPE.md:700, "Fence-SC over base or
full causality". -/
inductive FenceSCBase where
  /-- No Fence-SC axiom: it adds no axiom (REDESIGN.md 4.6). -/
  | absent
  /-- The Fence-SC axiom over base causality order (a reading). -/
  | base
  /-- The Fence-SC axiom over full causality order (a reading). -/
  | full
  deriving Repr, DecidableEq

/-- No-Thin-Air in the PTX transcription (REDESIGN.md 4.6): absent, syntactic over Dat3M's
dependency relation, or semantic, as the PTX text has it. -/
inductive NTA where
  /-- No No-Thin-Air axiom: it adds no axiom. -/
  | absent
  /-- Syntactic No-Thin-Air (Dat3M). -/
  | syntactic
  /-- Semantic No-Thin-Air (the PTX text). -/
  | semantic
  deriving Repr, DecidableEq

/-- The axiom options of the PTX 9.5 transcription (REDESIGN.md 4.6): SC per location, the proxy
of a fence that names none, the shape of causality order, the Fence-SC axiom, the SC-order axioms
(`none` omits them, `some false` is the original, `some true` the repair of Sprokholt et al.),
and No-Thin-Air. -/
structure PTXOptions where
  /-- SC per location: separate or derived. -/
  scPerLoc : SCPerLoc
  /-- The proxy of a fence that names none. -/
  fenceProxy : FenceProxy
  /-- The shape of causality order. -/
  causality : CausalityShape
  /-- The Fence-SC axiom, including none. -/
  fenceSC : FenceSCBase
  /-- The SC-order axioms: `none` omits them, `some false` is the original, `some true` the
  repaired. -/
  scOrderFix : Option Bool
  /-- No-Thin-Air: absent, syntactic or semantic. -/
  nta : NTA
  deriving Repr, DecidableEq

end GPUCore
