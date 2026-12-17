module

/-!
# The evidence registry

The registry of REDESIGN.md section 2 (the design notes). Every hardware, toolchain and numeric fact that
a GPUCore theorem uses is a clause, and each clause carries registry entries: one piece of
evidence each, with its status. A clause may carry several entries, so several tiers; the tiers
form a set, not a ranking.

* `Doc`: a pinned document, by its key, its version and the sha256 digest of its normalized
  pinned text. The text stays outside the repository.
* `Quote`: a section of a `Doc` and at most two sentences of its text. Registry entries in the
  repository carry the quote, its section and its document's digest; the pinned full text and
  its digest are kept outside the repository (the owner's rule).
* `Experiment`: a measurement's provenance: device, its UUID and architecture, toolkit, driver,
  compiler, date, sampling, the source of the measuring program and the hash of its data.
* `Evidence`: one piece of evidence, stated (a quote), stated by example (a vendor example with a
  stated outcome), a reading (of a list of quotes, with its gloss), measured (an experiment),
  denied (a quote that denies the fact) or derived (from named premises by a named proof).
* `Status`: active, or stale (its document changed), challenged (by a minimal unsatisfiable core
  of an observation), contradicted or retracted, each with its reason.
* `Entry`: a registry entry: the clause's identifier, its kind, its evidence, its status and its
  direction against the source (equal, stricter, weaker or a reading).

The file imports nothing but Lean's prelude (`Init`).
-/

@[expose] public section

namespace GPUCore

/-- A pinned document: `key` names it (`"ptx-isa"`, `"cuda-guide"`, `"cuda-driver-api"`,
`"amdgpu-usage"`, `"vulkan-mm"`, `"cdna4-isa"`), `version` gives its version and date (`"9.5,
page dated 2026-11-02"`), and `digest` is the sha256 of its normalized pinned text, which stays
outside the repository. -/
structure Doc where
  /-- The document's name. -/
  key : String
  /-- Its version and the date of the pinned copy. -/
  version : String
  /-- The sha256 digest of the normalized pinned text. -/
  digest : String
  deriving Repr, BEq

/-- A quote: the section `sec` of the document `doc` (`"8.10.6"`) and at most two sentences of
its text, `text`. The pinned full text of `doc` is kept outside the repository. -/
structure Quote where
  /-- The pinned document. -/
  doc : Doc
  /-- The section of `doc` the quote is from. -/
  sec : String
  /-- At most two sentences of the section. -/
  text : String
  deriving Repr, BEq

/-- An experiment's provenance: the device, its UUID and architecture, the toolkit, driver and
compiler versions, the date, the sampling plan, the source of the measuring program and the
hash of the data it wrote. -/
structure Experiment where
  /-- The device. -/
  device : String
  /-- The device's UUID. -/
  uuid : String
  /-- The device's architecture. -/
  arch : String
  /-- The toolkit's version. -/
  toolkit : String
  /-- The driver's version. -/
  driver : String
  /-- The compiler's version. -/
  compiler : String
  /-- The date of the measurement. -/
  date : String
  /-- The sampling plan. -/
  sampling : String
  /-- The source of the measuring program. -/
  source : String
  /-- The hash of the data the program wrote. -/
  dataHash : String
  deriving Repr, BEq

/-- One piece of evidence for a clause. Its constructor is its tier: `stated`, `example`,
`reading`, `measured`, `denied` or `derived`. -/
inductive Evidence where
  /-- The clause is the vendor's text `q`. -/
  | stated (q : Quote)
  /-- The clause is a vendor example `name` with a stated outcome, in the text `q`. -/
  | «example» (q : Quote) (name : String)
  /-- The clause is our reading `gloss` of the texts `basis`. -/
  | reading (basis : List Quote) (gloss : String)
  /-- The clause was measured in the experiment `e`. -/
  | measured (e : Experiment)
  /-- The vendor's text `q` denies the clause. -/
  | denied (q : Quote)
  /-- The clause follows from the entries `premises` by `proof`, the full name of a theorem whose
  conclusion reaches a clause holding this entry and whose hypotheses reach clauses holding the
  premises (rule R5 of GPUCore/Lint.lean checks it, audit GPU-16). -/
  | derived (premises : List String) (proof : String)
  deriving Repr, BEq

/-- An entry's status: `active`, or `stale` (the pinned document `doc` changed), `challenged`
(an observation's minimal unsatisfiable core `core` contains it), `contradicted` or `retracted`,
each with its reason `why`. -/
inductive Status where
  /-- The entry is in force. -/
  | active
  /-- The pinned text of the document `doc` no longer contains the quote. -/
  | stale (doc : String)
  /-- An observation's minimal unsatisfiable core `core` contains the entry. -/
  | challenged (core : String)
  /-- The entry is contradicted, for the reason `why`. -/
  | contradicted (why : String)
  /-- The entry is retracted, for the reason `why`. -/
  | retracted (why : String)
  deriving Repr, BEq

/-- A registry entry: the clause's identifier `id` (`"PTX-8.10.6"`, `"R-BAR-PHASE"`), its `kind`
(`"mem"`, `"prog"`, `"num"`, `"frag"`, `"isa"`, `"tool"`, `"env"` or `"res"`), its evidence `ev`,
its `status`, and its direction `dir` against its source (`"equal"`, `"stricter"`, `"weaker"`
or `"reading"`). -/
structure Entry where
  /-- The clause's identifier. -/
  id : String
  /-- The clause's kind. -/
  kind : String
  /-- The evidence of this entry. -/
  ev : Evidence
  /-- The entry's status. -/
  status : Status
  /-- The clause's direction against its source. -/
  dir : String
  deriving Repr, BEq

end GPUCore
