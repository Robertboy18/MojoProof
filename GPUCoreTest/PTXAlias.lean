module

public import GPUCore.PTXAlias
public import GPUCoreTest.PTX95

/-!
# Aliases and barrier edges of PTX candidates (B149)

Tests of GPUCore/PTXAlias.lean and of the alias endpoint rule and the `edge barPhase` step meaning
of GPUCore/PTX95.lean, each general theorem at two instances.

* §8.9.5's alias case: `fenced b`, one thread that writes the bytes 0-3 through
  the view 0, fences and reads them through the view 1, and `barAlias b`, a thread that writes
  the bytes 0-3 through the view 0 and arrives at a barrier, and a thread of its CTA that waits
  there, fences and reads them through the view 1. The fence names the alias proxy when `b` is
  `true` and no proxy when it is `false`. With the alias proxy fence the write precedes the read
  in causality order (`fenced_cause`, `barAlias_cause`, by `Cand.cause_of_aliasFenced`); without
  it, it does not (`fenced_not_cause`, `barAlias_not_cause`, by `Cand.not_ppBase_alias`), and
  `barAlias false` has a data race (`barAlias_race`). `fenced_rfFree_not_cause`: the premises of
  round 111's `Cand.cause_of_rfFree`, which had no view premise, hold of the write and read of
  `fenced false` and its conclusion does not, so it no longer holds; its corollary form asks one
  view.
* The alias endpoint rule in a certificate: `aliasCert`, one chain at the rule `alias`, orders
  the write before the read of `fenced true` (`OrderCert.ord`, `fenced_aliasCert_ord`).
* Hung barriers: in `barMP` and `barAlias b` the waiting thread never arrives, so
  its wait holds itself (`Cand.BarHold`) and the read after it is not reached. The read is no
  barrier wait and no acquire, so nothing precedes it in causality order of the restriction to
  the reached events (`barMP_restrict_not_cause`, by `Cand.restrict_cause_or`),
  so none in `PTX95`'s order, causality order among reached events (`Cand.RCause`)
  (`barMP_not_ord`, `barAlias_not_ord`): round 112's `barMP_barCert_ord`,
  `barAlias_aliasCert_ord` and `barAlias_barCert_ord` are false since.
* The edge step `barPhase` (B149): `barCert`, one edge step `barPhase`, passes its check on
  `syncMP` (a message passing through a barrier at which both threads arrive, one view, the
  generic rule), so `OrderCert.ord` orders the pair (`syncMP_barCert_ord`); on `fenced true` and
  on `Tests.PTX95.seq3`, which cross no barrier, it fails (`barCert_not_orders`).
* `Cand.ppBase_sameView_iff` and `Cand.ppBase_oneView_iff` at `barMP` and `Tests.PTX95.seq3`,
  whose labels have the view `0`.
-/

public section

namespace GPUCore.Tests.PTXAlias

open PTX GPUCore.Tests.PTX95

/-- The label of a weak CTA-scope event of the kind `k` of the thread `t` of the CTA 0 (cluster 0,
GPU 0), naming the proxy `p`, on the physical bytes 0-3 of device memory through the view `v`, at
the barrier 0 in phase 0. -/
@[expose] def ev (k : Kind) (t v : ℕ) (p : Option Proxy := none) : Label :=
  { kind := k, sem := .weak, scope := .cta, thread := t, cta := 0, cluster := 0, gpu := 0,
    proxy := p, addr := 0, size := 4, bar := 0, phase := 0, mem := .device, view := v }

/-- The proxy of the fence of `fenced b` and `barAlias b`: the alias proxy when `b` is `true`, and
none when it is `false`. -/
@[expose] def fenceProxyOf (b : Bool) : Option Proxy := bif b then some .alias else none

/-- A memory operation `ev k t v p` accesses the byte 0. -/
theorem ev_byte {k : Kind} {t v : ℕ} {p : Option Proxy} (hm : (ev k t v p).IsMem) :
    (ev k t v p).Byte 0 :=
  ⟨hm, Nat.le_refl 0, show 0 < 0 + 4 by decide⟩

/-! ## Helpers on interleavings -/

/-- In the candidate of a valid interleaving, under every fence proxy reading and causality
shape, `a` does not precede `b` in causality order when no memory operation `z` from `a` on and
before `b` precedes `b` in proxy-preserved base causality (`Interleaving.base_lt`,
`Interleaving.obsOrd_lt`, `Interleaving.fr_lt`). -/
theorem not_cause_of {tr : Interleaving} (hw : tr.Valid) (fp : FenceProxy) (cs : CausalityShape)
    {a b : Fin tr.n}
    (h : ∀ z, a ≤ z → z < b → (tr.lab z).IsMem → ¬ tr.toCand.PPBase fp z b) :
    ¬ tr.toCand.Cause fp cs a b := by
  have hz : ∀ z, a ≤ z → ¬ tr.toCand.PPBase fp z b := fun z hz hp => by
    obtain ⟨ℓ, hl, -⟩ := hp.2.1
    exact h z hz (Interleaving.base_lt hw fp hp.1) hl.1 hp
  rintro (hp | ⟨z, hs, hp⟩)
  · exact hz a le_rfl hp
  · refine hz z (le_of_lt ?_) hp
    rcases hs with hs | hs | ⟨-, hs⟩
    · exact tr.obsOrd_lt fp hs
    · exact tr.fr_lt hs
    · exact hs.1

/-- The candidate of an interleaving has no data race under `fp` and `cs` when every two events
that conflict, in trace order, are in causality order. -/
theorem raceFree_of {tr : Interleaving} {fp : FenceProxy} {cs : CausalityShape}
    (h : ∀ a b ℓ, a < b → tr.toCand.Conflict a b ℓ → tr.toCand.Cause fp cs a b) :
    ¬ tr.toCand.DataRace fp cs := by
  rintro ⟨a, b, ℓ, hc, h₁, h₂, -⟩
  rcases lt_trichotomy a b with hab | rfl | hab
  · exact h₁ (h a b ℓ hab hc)
  · exact hc.1 rfl
  · exact h₂ (h b a ℓ hab ⟨hc.1.symm, hc.2.2.1, hc.2.1, hc.2.2.2.symm⟩)

/-! ## Aliases in one thread -/

/-- The thread 0 of the CTA 0 writes the bytes 0-3 through the view 0 (the event 0), fences (1),
naming the alias proxy when `b` is `true` and no proxy when it is `false`, and reads the bytes
0-3 through the view 1 (2). -/
@[expose] def fenced (b : Bool) : Interleaving :=
  { n := 3,
    lab := fun i => match i.val with
      | 0 => ev .write 0 0
      | 1 => ev .fence 0 0 (fenceProxyOf b)
      | _ => ev .read 0 1,
    dep := fun _ _ => False, sdep := fun _ _ => False }

/-- No event of `fenced b` is a barrier arrive. -/
theorem fenced_not_arrive : ∀ b, ∀ a : Fin 3, ((fenced b).lab a).kind ≠ .barArrive := by
  decide

/-- `fenced b` is valid: it has no dependency and no arrive. -/
theorem fenced_valid (b : Bool) : (fenced b).Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun a _ h => absurd h.1 (fenced_not_arrive b a)⟩

/-- The memory operations of `fenced b` are its write and its read. -/
theorem fenced_mem : ∀ b, ∀ e : Fin 3, ((fenced b).lab e).IsMem → e = 0 ∨ e = 2 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite
  decide

/-- The write and the read of `fenced b` are aliases: they overlap at the byte 0, through the
views 0 and 1. -/
theorem fenced_alias (b : Bool) :
    ((fenced b).toCand.lab (0 : Fin 3)).Alias ((fenced b).toCand.lab (2 : Fin 3)) :=
  ⟨⟨0, ev_byte (.inr (.inl rfl)), ev_byte (.inl (.inl rfl))⟩, Nat.zero_ne_one⟩

/-- Under every fence proxy reading, each event of `fenced b` precedes the next in base
causality (program order). -/
theorem fenced_base (b : Bool) (fp : FenceProxy) :
    (fenced b).toCand.Base fp (0 : Fin 3) (1 : Fin 3) ∧
      (fenced b).toCand.Base fp (1 : Fin 3) (2 : Fin 3) :=
  ⟨.single (.inl ⟨show (0 : Fin 3) < 1 by decide, rfl⟩),
    .single (.inl ⟨show (1 : Fin 3) < 2 by decide, rfl⟩)⟩

/-- **Aliases ordered through an alias proxy fence**: in `fenced true`, under
every fence proxy reading and causality shape, the write precedes the read in causality order
(`Cand.cause_of_aliasFenced`). -/
theorem fenced_cause (fp : FenceProxy) (cs : CausalityShape) :
    (fenced true).toCand.Cause fp cs (0 : Fin 3) (2 : Fin 3) :=
  Cand.cause_of_aliasFenced _ fp cs (f := (1 : Fin 3)) (fenced_alias true) ⟨rfl, rfl⟩
    (fenced_base true fp).1 (fenced_base true fp).2

/-- No event of `fenced false` is an alias proxy fence. -/
theorem fenced_noAliasFence : ∀ f : Fin 3, ¬ ((fenced false).lab f).IsAliasFence := by
  unfold Label.IsAliasFence
  decide

/-- **Aliases not ordered without an alias proxy fence**: in `fenced false`, whose
fence names no proxy, under every fence proxy reading and causality shape, the write does not
precede the read in causality order (`Cand.not_ppBase_alias`). -/
theorem fenced_not_cause (fp : FenceProxy) (cs : CausalityShape) :
    ¬ (fenced false).toCand.Cause fp cs (0 : Fin 3) (2 : Fin 3) :=
  not_cause_of (fenced_valid false) fp cs fun z _ hz hm => by
    rcases fenced_mem false z hm with rfl | rfl
    · exact Cand.not_ppBase_alias _ fp (by decide) fenced_noAliasFence
    · exact absurd hz (lt_irrefl _)

/-- **Round 111's `Cand.cause_of_rfFree` no longer holds**, under every fence
proxy reading and causality shape: the write and the read of `fenced false` overlap, act in the
generic proxy and are in the rf-free order (program order), its premises before audit 104 F6,
and they are not in causality order: they are aliases with no alias proxy fence between them.
`Cand.cause_of_rfFree` now asks one view. -/
theorem fenced_rfFree_not_cause (fp : FenceProxy) (cs : CausalityShape) :
    ((fenced false).toCand.lab (0 : Fin 3)).Overlap ((fenced false).toCand.lab (2 : Fin 3)) ∧
      ((fenced false).toCand.lab (0 : Fin 3)).Generic ∧
      ((fenced false).toCand.lab (2 : Fin 3)).Generic ∧
      (fenced false).toCand.RfFree (0 : Fin 3) (2 : Fin 3) ∧
      ¬ (fenced false).toCand.Cause fp cs (0 : Fin 3) (2 : Fin 3) :=
  ⟨(fenced_alias false).1, .inl rfl, .inl rfl,
    .single (.inl ⟨show (0 : Fin 3) < 2 by decide, rfl⟩), fenced_not_cause fp cs⟩

/-- `fenced b` has no data race under any fence proxy reading and causality shape: its write and
read are of one thread and on the same bytes, so morally strong. -/
theorem fenced_raceFree (b : Bool) (fp : FenceProxy) (cs : CausalityShape) :
    ¬ (fenced b).toCand.DataRace fp cs := by
  rintro ⟨x, y, ℓ, ⟨-, hx, hy, -⟩, -, -, hms⟩
  have hg : ∀ e : Fin 3, ((fenced b).toCand.lab e).IsMem →
      ((fenced b).toCand.lab e).actsIn fp = some .generic := fun e hm =>
    Label.actsIn_generic _ fp hm (by rcases fenced_mem b e hm with rfl | rfl <;> exact .inl rfl)
  apply hms
  rcases fenced_mem b x hx.1 with rfl | rfl <;> rcases fenced_mem b y hy.1 with rfl | rfl <;>
    exact ⟨.inl rfl, fun h => Option.some_ne_none _ ((hg _ hx.1).symm.trans h),
      (hg _ hx.1).trans (hg _ hy.1).symm, fun _ _ => ⟨rfl, rfl⟩⟩

/-! ## Aliases across a barrier -/

/-- The thread 0 of the CTA 0 writes the bytes 0-3 through the view 0 (the event 0) and arrives at
the barrier 0 (1); the thread 1 of the CTA 0 waits there (2), fences (3), naming the alias proxy
when `b` is `true` and no proxy when it is `false`, and reads the bytes 0-3 through the view 1
(4). -/
@[expose] def barAlias (b : Bool) : Interleaving :=
  { n := 5,
    lab := fun i => match i.val with
      | 0 => ev .write 0 0
      | 1 => ev .barArrive 0 0
      | 2 => ev .barWait 1 0
      | 3 => ev .fence 1 0 (fenceProxyOf b)
      | _ => ev .read 1 1,
    dep := fun _ _ => False, sdep := fun _ _ => False }

/-- Each arrive of `barAlias b` precedes each of its waits. -/
theorem barAlias_arrive_lt : ∀ b, ∀ x y : Fin 5, ((barAlias b).lab x).kind = .barArrive →
    ((barAlias b).lab y).kind = .barWait → x < y := by
  decide

/-- `barAlias b` is valid: it has no dependency, and its arrive precedes its wait. -/
theorem barAlias_valid (b : Bool) : (barAlias b).Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun x y h => barAlias_arrive_lt b x y h.1 h.2.1⟩

/-- The memory operations of `barAlias b` are its write and its read. -/
theorem barAlias_mem : ∀ b, ∀ e : Fin 5, ((barAlias b).lab e).IsMem → e = 0 ∨ e = 4 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite
  decide

/-- The write and the read of `barAlias b` are aliases: they overlap at the byte 0, through the
views 0 and 1. -/
theorem barAlias_alias (b : Bool) :
    ((barAlias b).toCand.lab (0 : Fin 5)).Alias ((barAlias b).toCand.lab (4 : Fin 5)) :=
  ⟨⟨0, ev_byte (.inr (.inl rfl)), ev_byte (.inl (.inl rfl))⟩, Nat.zero_ne_one⟩

/-- The arrive of `barAlias b` synchronizes with its wait (R-BAR-PHASE). -/
theorem barAlias_barSW (b : Bool) : (barAlias b).toCand.BarSW (1 : Fin 5) (2 : Fin 5) :=
  ⟨rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩, rfl⟩

/-- Under every fence proxy reading, the write of `barAlias b` precedes its arrive, its wait
precedes its fence, and its fence precedes its read in base causality (program order). -/
theorem barAlias_po (b : Bool) (fp : FenceProxy) :
    (barAlias b).toCand.Base fp (0 : Fin 5) (1 : Fin 5) ∧
      (barAlias b).toCand.Base fp (2 : Fin 5) (3 : Fin 5) ∧
      (barAlias b).toCand.Base fp (3 : Fin 5) (4 : Fin 5) :=
  ⟨.single (.inl ⟨show (0 : Fin 5) < 1 by decide, rfl⟩),
    .single (.inl ⟨show (2 : Fin 5) < 3 by decide, rfl⟩),
    .single (.inl ⟨show (3 : Fin 5) < 4 by decide, rfl⟩)⟩

/-- Under every fence proxy reading, the write of `barAlias b` precedes its fence in base
causality (program order, the barrier, program order), and the fence precedes the read
(program order). -/
theorem barAlias_base (b : Bool) (fp : FenceProxy) :
    (barAlias b).toCand.Base fp (0 : Fin 5) (3 : Fin 5) ∧
      (barAlias b).toCand.Base fp (3 : Fin 5) (4 : Fin 5) :=
  ⟨Relation.TransGen.trans
      (Relation.TransGen.tail (barAlias_po b fp).1 (.inr (.inr (.inl (barAlias_barSW b)))))
      (barAlias_po b fp).2.1, (barAlias_po b fp).2.2⟩

/-- **Aliases ordered through an alias proxy fence across a barrier**: in
`barAlias true`, under every fence proxy reading and causality shape, the write precedes the
read in causality order (`Cand.cause_of_aliasFenced`). -/
theorem barAlias_cause (fp : FenceProxy) (cs : CausalityShape) :
    (barAlias true).toCand.Cause fp cs (0 : Fin 5) (4 : Fin 5) :=
  Cand.cause_of_aliasFenced _ fp cs (f := (3 : Fin 5)) (barAlias_alias true) ⟨rfl, rfl⟩
    (barAlias_base true fp).1 (barAlias_base true fp).2

/-- No event of `barAlias false` is an alias proxy fence. -/
theorem barAlias_noAliasFence : ∀ f : Fin 5, ¬ ((barAlias false).lab f).IsAliasFence := by
  unfold Label.IsAliasFence
  decide

/-- **Aliases not ordered across a barrier without an alias proxy fence**: in
`barAlias false`, under every fence proxy reading and causality shape, the write does not
precede the read in causality order (`Cand.not_ppBase_alias`). -/
theorem barAlias_not_cause (fp : FenceProxy) (cs : CausalityShape) :
    ¬ (barAlias false).toCand.Cause fp cs (0 : Fin 5) (4 : Fin 5) :=
  not_cause_of (barAlias_valid false) fp cs fun z _ hz hm => by
    rcases barAlias_mem false z hm with rfl | rfl
    · exact Cand.not_ppBase_alias _ fp (by decide) barAlias_noAliasFence
    · exact absurd hz (lt_irrefl _)

/-- **`barAlias false` has a data race** under every fence proxy reading and causality shape: its
weak write and read of two threads conflict at the byte 0 and are related neither way in
causality order (`barAlias_not_cause`, `Interleaving.cause_lt`). -/
theorem barAlias_race (fp : FenceProxy) (cs : CausalityShape) :
    (barAlias false).toCand.DataRace fp cs :=
  ⟨(0 : Fin 5), (4 : Fin 5), 0,
    ⟨show (0 : Fin 5) ≠ 4 by decide, ev_byte (.inr (.inl rfl)), ev_byte (.inl (.inl rfl)),
      .inl (.inl rfl)⟩,
    barAlias_not_cause fp cs,
    fun h => absurd (Interleaving.cause_lt (barAlias_valid false) fp cs h) (by decide),
    fun h => h.1.elim (fun h => absurd h (by decide)) fun h => h.1 rfl⟩

/-- `barAlias true` has no data race under any fence proxy reading and causality shape: its only
conflict is ordered (`barAlias_cause`). -/
theorem barAlias_raceFree (fp : FenceProxy) (cs : CausalityShape) :
    ¬ (barAlias true).toCand.DataRace fp cs :=
  raceFree_of fun x y _ hxy hc => by
    rcases barAlias_mem true x hc.2.1.1 with rfl | rfl <;>
      rcases barAlias_mem true y hc.2.2.1.1 with rfl | rfl
    · exact absurd hxy (lt_irrefl _)
    · exact barAlias_cause fp cs
    · exact absurd hxy (by decide)
    · exact absurd hxy (lt_irrefl _)

/-! ## Message passing through a barrier -/

/-- The thread 0 of the CTA 0 writes the bytes 0-3 (the event 0) and arrives at the barrier 0
(1); the thread 1 of the CTA 0 waits there (2) and reads the bytes 0-3 (3); all through the view
0. -/
@[expose] def barMP : Interleaving :=
  { n := 4,
    lab := fun i => match i.val with
      | 0 => ev .write 0 0
      | 1 => ev .barArrive 0 0
      | 2 => ev .barWait 1 0
      | _ => ev .read 1 0,
    dep := fun _ _ => False, sdep := fun _ _ => False }

/-- Each arrive of `barMP` precedes each of its waits. -/
theorem barMP_arrive_lt : ∀ x y : Fin 4, (barMP.lab x).kind = .barArrive →
    (barMP.lab y).kind = .barWait → x < y := by
  decide

/-- `barMP` is valid: it has no dependency, and its arrive precedes its wait. -/
theorem barMP_valid : barMP.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun x y h => barMP_arrive_lt x y h.1 h.2.1⟩

/-- The memory operations of `barMP` are its write and its read. -/
theorem barMP_mem : ∀ e : Fin 4, (barMP.lab e).IsMem → e = 0 ∨ e = 3 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite
  decide

/-- The arrive of `barMP` synchronizes with its wait (R-BAR-PHASE). -/
theorem barMP_barSW : barMP.toCand.BarSW (1 : Fin 4) (2 : Fin 4) :=
  ⟨rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩, rfl⟩

/-- Under every fence proxy reading, the write of `barMP` precedes its arrive, and its wait
precedes its read, in base causality (program order). -/
theorem barMP_base (fp : FenceProxy) :
    barMP.toCand.Base fp (0 : Fin 4) (1 : Fin 4) ∧ barMP.toCand.Base fp (2 : Fin 4) (3 : Fin 4) :=
  ⟨.single (.inl ⟨show (0 : Fin 4) < 1 by decide, rfl⟩),
    .single (.inl ⟨show (2 : Fin 4) < 3 by decide, rfl⟩)⟩

/-- Under every fence proxy reading, the write of `barMP` precedes its read in base causality
(program order, the barrier, program order). -/
theorem barMP_base03 (fp : FenceProxy) : barMP.toCand.Base fp (0 : Fin 4) (3 : Fin 4) :=
  Relation.TransGen.trans
    (Relation.TransGen.tail (barMP_base fp).1 (.inr (.inr (.inl barMP_barSW)))) (barMP_base fp).2

/-- The write and the read of `barMP` meet the generic endpoint rule under every fence proxy
reading: they overlap at the byte 0, through the view 0, and act in the generic proxy. -/
theorem barMP_generic (fp : FenceProxy) :
    barMP.toCand.EndpointOK fp .generic (0 : Fin 4) (3 : Fin 4) :=
  ⟨⟨0, ev_byte (.inr (.inl rfl)), ev_byte (.inl (.inl rfl))⟩, rfl,
    Label.actsIn_generic _ fp (.inr (.inl rfl)) (.inl rfl),
    Label.actsIn_generic _ fp (.inl (.inl rfl)) (.inl rfl)⟩

/-- In `barMP`, under every fence proxy reading and causality shape, the write precedes the read
in causality order: base causality through the barrier, between events that meet the generic
rule (`Cand.ppBase_iff`). -/
theorem barMP_cause (fp : FenceProxy) (cs : CausalityShape) :
    barMP.toCand.Cause fp cs (0 : Fin 4) (3 : Fin 4) :=
  .inl ((Cand.ppBase_iff _ fp _ _).2 ⟨barMP_base03 fp, .generic, barMP_generic fp⟩)

/-- `barMP` has no data race under any fence proxy reading and causality shape: its only conflict
is ordered (`barMP_cause`). -/
theorem barMP_raceFree (fp : FenceProxy) (cs : CausalityShape) : ¬ barMP.toCand.DataRace fp cs :=
  raceFree_of fun x y _ hxy hc => by
    rcases barMP_mem x hc.2.1.1 with rfl | rfl <;> rcases barMP_mem y hc.2.2.1.1 with rfl | rfl
    · exact absurd hxy (lt_irrefl _)
    · exact barMP_cause fp cs
    · exact absurd hxy (by decide)
    · exact absurd hxy (lt_irrefl _)

/-- `Cand.ppBase_oneView_iff` at `barMP`, whose labels have the view `0`: its write precedes its
read in proxy-preserved base causality as round 111 read it (base causality, overlap, the
generic proxy). -/
example (fp : FenceProxy) : barMP.toCand.PPBase fp (0 : Fin 4) (3 : Fin 4) :=
  (barMP.toCand.ppBase_oneView_iff fp (fun e => by change Fin 4 at e; fin_cases e <;> rfl) _ _).2
    ⟨barMP_base03 fp, (barMP_generic fp).1, .inl (barMP_generic fp).2.2⟩

/-- `Cand.ppBase_sameView_iff` at the events 0 and 1 of `Tests.PTX95.seq3`, of the view `0`: they
are in proxy-preserved base causality as round 111 read it. -/
example (fp : FenceProxy) : seq3.toCand.PPBase fp (0 : Fin 3) (1 : Fin 3) :=
  (seq3.toCand.ppBase_sameView_iff fp (a := (0 : Fin 3)) (b := (1 : Fin 3)) rfl).2
    ⟨.single (.inl ⟨show (0 : Fin 3) < 1 by decide, rfl⟩), (seq3_generic fp).1,
      .inl (seq3_generic fp).2.2⟩

/-! ## Certificates: the alias rule and the edge step `barPhase` (B149) -/

/-- A certificate that orders its one pair through a chain at the alias endpoint rule. -/
def aliasCert : OrderCert PTXVocab Unit := ⟨fun _ => [.chain .alias], fun _ => List.cons_ne_nil _ _⟩

/-- A certificate that orders its one pair through the edge step `barPhase` (B149). -/
def barCert : OrderCert PTXVocab Unit :=
  ⟨fun _ => [.edge .barPhase], fun _ => List.cons_ne_nil _ _⟩

/-- Every event of `fenced b` is reached at `Cand.PreservedRfBar`: it is a valid interleaving with
no barrier wait (`Interleaving.reached_of_noWait`). -/
theorem fenced_reached (b : Bool) (e : Fin 3) :
    Replay.Reached (fenced b).toCand.PreservedRfBar e :=
  (fenced b).reached_of_noWait (fenced_valid b) (by cases b <;> decide) e

/-- **`OrderCert.ord` at the alias rule**: `aliasCert`'s check passes on the
candidate of `fenced true` for its write and read at the byte 0 (program order through the alias
proxy fence, among reached events: every event is, `fenced_reached`), so under every option
causality order orders the write before the read, transitively, and not the read before the
write. -/
theorem fenced_aliasCert_ord (o : PTXOptions) (L : Launch) :
    Relation.TransGen ((PTX95 (prog (fenced true).toCand) (obs _) o).ord
        (⟨(fenced true).toCand, rfl⟩ : (ptxSpace (prog (fenced true).toCand) (obs _)).Exec L)
        (0 : ℕ)) (0 : Fin 3) (2 : Fin 3) ∧
      ¬ Relation.TransGen ((PTX95 (prog (fenced true).toCand) (obs _) o).ord
        (⟨(fenced true).toCand, rfl⟩ : (ptxSpace (prog (fenced true).toCand) (obs _)).Exec L)
        (0 : ℕ)) (2 : Fin 3) (0 : Fin 3) :=
  have : D1Laws (PTX95 (prog (fenced true).toCand) (obs _) o) aliasCert.endpoints :=
    PTX95.d1Laws _ fun _ _ h => ⟨fenced true, fenced_valid true, h⟩
  OrderCert.ord aliasCert (PTX95.stepMeaning (prog (fenced true).toCand) (obs _) o)
    (fun _ _ h => by simp [aliasCert] at h)
    (⟨(fenced true).toCand, rfl⟩ : (ptxSpace (prog (fenced true).toCand) (obs _)).Exec L)
    (tsc_ptx95 o (fenced_valid true) (fenced_raceFree true _ _))
    (fun _ => ((0 : ℕ), (0 : Fin 3), (2 : Fin 3)))
    (fun _ => .cons (b := (2 : Fin 3))
      ⟨fenced_reached true _, fenced_reached true _, Cand.base_restrict (fenced_reached true)
          (Relation.TransGen.trans (fenced_base true _).1 (fenced_base true _).2),
        Cand.endpointOK_restrict (ep := .alias) (fenced_reached true)
          ⟨fenced_alias true, (1 : Fin 3), ⟨rfl, rfl⟩, fenced_base true _⟩⟩ (.nil _)) ()

/-! ## Hung barriers order nothing after the wait -/

/-- No event of `barMP` is an exit. -/
theorem barMP_not_exit : ∀ e : Fin 4, (barMP.lab e).kind ≠ .exit := by decide

/-- The thread 1 of `barMP` does not arrive: its one arrive is of the thread 0. -/
theorem barMP_unarrived : ∀ a : Fin 4, (barMP.lab a).kind = .barArrive →
    (barMP.lab a).tid ≠ (barMP.lab (2 : Fin 4)).tid := by
  decide

/-- **`barMP` hangs**: its wait, of the thread 1, which neither arrives nor exits,
holds itself (`Cand.BarHold`), so its read is not reached at `Cand.PreservedRfBar` (the wait
precedes it in kept program order, `Replay.not_reached_of_cycle`). -/
theorem barMP_unreached : ¬ Replay.Reached barMP.toCand.PreservedRfBar (3 : Fin 4) := fun h =>
  Replay.not_reached_of_cycle (e := (2 : Fin 4))
    (.single (.inr (.inr (.inl (.inr ⟨rfl, (2 : Fin 4), ⟨⟨rfl, rfl⟩, rfl⟩,
      fun ⟨a, ha, ht, _⟩ => barMP_unarrived a ha ht, .inr ⟨rfl, fun y _ => barMP_not_exit y⟩⟩)))))
    (Replay.Reached.of_rel
      (.inl ⟨⟨show (2 : Fin 4) < 3 by decide, rfl⟩, .inl (by unfold Label.Plain; decide)⟩) h)

/-- **Audit 117 M1's regression: nothing precedes `barMP`'s read in the restriction's causality
order** (every fence proxy reading and shape): the read is not reached (`barMP_unreached`) and is
no barrier wait and no acquire, so `Cand.restrict_cause_or` leaves no edge of the restriction of
`barMP` to its reached events that ends at it. -/
theorem barMP_restrict_not_cause (fp : FenceProxy) (cs : CausalityShape) (c : Fin 4) :
    ¬ (barMP.toCand.restrict (Replay.Reached barMP.toCand.PreservedRfBar)).Cause fp cs c
      (3 : Fin 4) := fun h =>
  (Cand.restrict_cause_or h).elim barMP_unreached fun h =>
    h.elim (by decide) (by unfold Label.Acquiring; decide)

/-- **`barMP` orders nothing before its read**, under every option and launch:
nothing precedes the read in causality order of the restriction to the reached events
(`barMP_restrict_not_cause`), so none in causality order among reached events (`Cand.RCause`).
Before audit 115 H1, `PTX95`'s order was causality order of all of the candidate and ordered the
write before the read (`barMP_cause`; round 112's `barMP_barCert_ord`, false since). -/
theorem barMP_not_ord (o : PTXOptions) (L : Launch) :
    ¬ Relation.TransGen ((PTX95 (prog barMP.toCand) (obs _) o).ord
        (⟨barMP.toCand, rfl⟩ : (ptxSpace (prog barMP.toCand) (obs _)).Exec L) (0 : ℕ))
        (0 : Fin 4) (3 : Fin 4) := by
  have hl : ∀ c, ¬ barMP.toCand.RCause o.fenceProxy o.causality c (3 : Fin 4) := fun c h =>
    barMP_restrict_not_cause _ _ c h.2.2
  intro h
  cases h with
  | single h => exact hl _ h
  | tail _ h => exact hl _ h

/-- No event of `barAlias b` is an exit. -/
theorem barAlias_not_exit : ∀ b, ∀ e : Fin 5, ((barAlias b).lab e).kind ≠ .exit := by decide

/-- The thread 1 of `barAlias b` does not arrive: its one arrive is of the thread 0. -/
theorem barAlias_unarrived : ∀ b, ∀ a : Fin 5, ((barAlias b).lab a).kind = .barArrive →
    ((barAlias b).lab a).tid ≠ ((barAlias b).lab (2 : Fin 5)).tid := by
  decide

/-- **`barAlias b` hangs**: its wait, of the thread 1, which neither arrives nor
exits, holds itself (`Cand.BarHold`), so its read is not reached at `Cand.PreservedRfBar` (the
wait and the fence precede it in kept program order). -/
theorem barAlias_unreached (b : Bool) :
    ¬ Replay.Reached (barAlias b).toCand.PreservedRfBar (4 : Fin 5) := by
  intro h
  cases b <;>
  exact Replay.not_reached_of_cycle (e := (2 : Fin 5))
    (.single (.inr (.inr (.inl (.inr ⟨rfl, (2 : Fin 5), ⟨⟨rfl, rfl⟩, rfl⟩,
      fun ⟨a, ha, ht, _⟩ => barAlias_unarrived _ a ha ht,
      .inr ⟨rfl, fun y _ => barAlias_not_exit _ y⟩⟩)))))
    (Replay.Reached.of_rel
      (.inl ⟨⟨show (2 : Fin 5) < 3 by decide, rfl⟩, .inl (by unfold Label.Plain; decide)⟩)
      (Replay.Reached.of_rel
        (.inl ⟨⟨show (3 : Fin 5) < 4 by decide, rfl⟩, .inl (by unfold Label.Plain; decide)⟩) h))

/-- **`barAlias true` orders nothing before its read**, under every option and
launch (`barAlias_unreached`, `Cand.RCause.reached_or`, which `Cand.restrict_cause_or` gives).
Before audit 115 H1 the write preceded
the read (`barAlias_cause`; round 112's `barAlias_aliasCert_ord` and `barAlias_barCert_ord`,
false since). -/
theorem barAlias_not_ord (o : PTXOptions) (L : Launch) :
    ¬ Relation.TransGen ((PTX95 (prog (barAlias true).toCand) (obs _) o).ord
        (⟨(barAlias true).toCand, rfl⟩ : (ptxSpace (prog (barAlias true).toCand) (obs _)).Exec L)
        (0 : ℕ)) (0 : Fin 5) (4 : Fin 5) := by
  have hl : ∀ c, ¬ (barAlias true).toCand.RCause o.fenceProxy o.causality c (4 : Fin 5) :=
    fun c h => (Cand.RCause.reached_or h).elim (barAlias_unreached true) fun h =>
      h.elim (by decide) (by unfold Label.Acquiring; decide)
  intro h
  cases h with
  | single h => exact hl _ h
  | tail _ h => exact hl _ h

/-! ## Message passing through a completed barrier -/

/-- The thread 0 of the CTA 0 writes the bytes 0-3 (the event 0) and arrives at the barrier 0
(1); the thread 1 of the CTA 0 arrives there (2), waits (3) and reads the bytes 0-3 (4); all
through the view 0. Unlike `barMP`, both threads of the CTA arrive, so the wait completes and
every event is reached (`syncMP_reached`). -/
@[expose] def syncMP : Interleaving :=
  { n := 5,
    lab := fun i => match i.val with
      | 0 => ev .write 0 0
      | 1 => ev .barArrive 0 0
      | 2 => ev .barArrive 1 0
      | 3 => ev .barWait 1 0
      | _ => ev .read 1 0,
    dep := fun _ _ => False, sdep := fun _ _ => False }

/-- Each arrive of `syncMP` precedes each of its waits. -/
theorem syncMP_arrive_lt : ∀ x y : Fin 5, (syncMP.lab x).kind = .barArrive →
    (syncMP.lab y).kind = .barWait → x < y := by
  decide

/-- `syncMP` is valid: it has no dependency, and its arrives precede its wait. -/
theorem syncMP_valid : syncMP.Valid :=
  ⟨fun _ _ h => h.elim, fun _ _ h => h.elim, fun x y h => syncMP_arrive_lt x y h.1 h.2.1⟩

/-- Every thread of `syncMP` arrives at the barrier and phase of each event. -/
theorem syncMP_arrived : ∀ x e : Fin 5, ∃ a : Fin 5, (syncMP.lab a).kind = .barArrive ∧
    (syncMP.lab a).tid = (syncMP.lab x).tid ∧ (syncMP.lab a).bar = (syncMP.lab e).bar ∧
      (syncMP.lab a).phase = (syncMP.lab e).phase := by
  decide

/-- Every event of `syncMP` is reached at `Cand.PreservedRfBar`: it is valid and no thread holds
its wait (`syncMP_arrived`, `Interleaving.reached`). -/
theorem syncMP_reached (e : Fin 5) : Replay.Reached syncMP.toCand.PreservedRfBar e :=
  syncMP.reached syncMP_valid (fun _ b ⟨_, x, _, hu, _⟩ => absurd (syncMP_arrived x b) hu) e

/-- The memory operations of `syncMP` are its write and its read. -/
theorem syncMP_mem : ∀ e : Fin 5, (syncMP.lab e).IsMem → e = 0 ∨ e = 4 := by
  unfold Label.IsMem Label.IsRead Label.IsWrite
  decide

/-- The arrive of the thread 0 of `syncMP` synchronizes with its wait (R-BAR-PHASE). -/
theorem syncMP_barSW : syncMP.toCand.BarSW (1 : Fin 5) (3 : Fin 5) :=
  ⟨rfl, rfl, rfl, rfl, ⟨rfl, rfl⟩, rfl⟩

/-- Under every fence proxy reading, the write of `syncMP` precedes the arrive of its thread, and
the wait precedes the read, in base causality (program order). -/
theorem syncMP_base (fp : FenceProxy) :
    syncMP.toCand.Base fp (0 : Fin 5) (1 : Fin 5) ∧ syncMP.toCand.Base fp (3 : Fin 5) (4 : Fin 5) :=
  ⟨.single (.inl ⟨show (0 : Fin 5) < 1 by decide, rfl⟩),
    .single (.inl ⟨show (3 : Fin 5) < 4 by decide, rfl⟩)⟩

/-- The write and the read of `syncMP` meet the generic endpoint rule under every fence proxy
reading: they overlap at the byte 0, through the view 0, and act in the generic proxy. -/
theorem syncMP_generic (fp : FenceProxy) :
    syncMP.toCand.EndpointOK fp .generic (0 : Fin 5) (4 : Fin 5) :=
  ⟨⟨0, ev_byte (.inr (.inl rfl)), ev_byte (.inl (.inl rfl))⟩, rfl,
    Label.actsIn_generic _ fp (.inr (.inl rfl)) (.inl rfl),
    Label.actsIn_generic _ fp (.inl (.inl rfl)) (.inl rfl)⟩

/-- `syncMP` has no data race under any fence proxy reading and causality shape: its only
conflict is ordered (base causality through the barrier, at the generic rule). -/
theorem syncMP_raceFree (fp : FenceProxy) (cs : CausalityShape) : ¬ syncMP.toCand.DataRace fp cs :=
  raceFree_of fun x y _ hxy hc => by
    rcases syncMP_mem x hc.2.1.1 with rfl | rfl <;> rcases syncMP_mem y hc.2.2.1.1 with rfl | rfl
    · exact absurd hxy (lt_irrefl _)
    · exact .inl ((Cand.ppBase_iff _ fp _ _).2
        ⟨Relation.TransGen.trans (Relation.TransGen.tail (syncMP_base fp).1
          (.inr (.inr (.inl syncMP_barSW)))) (syncMP_base fp).2, .generic, syncMP_generic fp⟩)
    · exact absurd hxy (by decide)
    · exact absurd hxy (lt_irrefl _)

/-- **`OrderCert.ord` through the edge step `barPhase` (B149)**: `barCert`'s check
passes on the candidate of `syncMP` for its write and read at the byte 0 (a path across the
barrier among reached events, at the generic rule), so under every option causality order orders
the write before the read, transitively, and not the read before the write. It replaces shift
112's `barMP_barCert_ord`, false since audit 115 H1 (`barMP_not_ord`): `barMP`'s barrier hangs. -/
theorem syncMP_barCert_ord (o : PTXOptions) (L : Launch) :
    Relation.TransGen ((PTX95 (prog syncMP.toCand) (obs _) o).ord
        (⟨syncMP.toCand, rfl⟩ : (ptxSpace (prog syncMP.toCand) (obs _)).Exec L) (0 : ℕ))
        (0 : Fin 5) (4 : Fin 5) ∧
      ¬ Relation.TransGen ((PTX95 (prog syncMP.toCand) (obs _) o).ord
        (⟨syncMP.toCand, rfl⟩ : (ptxSpace (prog syncMP.toCand) (obs _)).Exec L) (0 : ℕ))
        (4 : Fin 5) (0 : Fin 5) :=
  have : D1Laws (PTX95 (prog syncMP.toCand) (obs _) o) barCert.endpoints :=
    PTX95.d1Laws _ fun _ _ h => ⟨syncMP, syncMP_valid, h⟩
  OrderCert.ord barCert (PTX95.stepMeaning (prog syncMP.toCand) (obs _) o)
    (fun _ k h => by
      simp [barCert] at h
      subst h
      exact PTX95.provides_barPhase)
    (⟨syncMP.toCand, rfl⟩ : (ptxSpace (prog syncMP.toCand) (obs _)).Exec L)
    (tsc_ptx95 o syncMP_valid (syncMP_raceFree _ _))
    (fun _ => ((0 : ℕ), (0 : Fin 5), (4 : Fin 5)))
    (fun _ => .cons (b := (4 : Fin 5))
      ⟨syncMP_reached _, syncMP_reached _, ⟨(1 : Fin 5), (3 : Fin 5), syncMP_barSW,
          .inr (Cand.base_restrict syncMP_reached (syncMP_base _).1),
          .inr (Cand.base_restrict syncMP_reached (syncMP_base _).2)⟩,
        .generic, Cand.endpointOK_restrict (ep := .generic) syncMP_reached (syncMP_generic _)⟩
      (.nil _)) ()

/-- **The edge step `barPhase` orders nothing across no barrier (B149)**, for every program,
observations, option, launch, execution with no barrier synchronization (`Cand.BarSW`) and ends:
`barCert`'s check fails, since its step asks a path across a barrier (`Cand.AcrossBar`). -/
theorem barCert_not_orders {P : Prog} {O : SpaceObs P} {o : PTXOptions} {L : Launch}
    (X : (ptxSpace P O).Exec L)
    (ends : Unit → (ptxSpace P O).Loc × (ptxSpace P O).Ev X × (ptxSpace P O).Ev X)
    (h : ∀ x y, ¬ X.1.BarSW x y) : ¬ barCert.Orders (PTX95.stepMeaning P O o) X ends := by
  intro ho
  rcases ho () with _ | ⟨hs, -⟩
  obtain ⟨-, -, ⟨x, y, hxy, -⟩, -⟩ := hs
  exact h x y hxy

/-- `barCert_not_orders` at `fenced true`: its write and read are ordered (`fenced_aliasCert_ord`),
but not across a barrier, since it has none. -/
example (o : PTXOptions) (L : Launch) :
    ¬ barCert.Orders (PTX95.stepMeaning (prog (fenced true).toCand) (obs _) o)
      (⟨(fenced true).toCand, rfl⟩ : (ptxSpace (prog (fenced true).toCand) (obs _)).Exec L)
      (fun _ => ((0 : ℕ), (0 : Fin 3), (2 : Fin 3))) :=
  barCert_not_orders _ _ fun x _ h => fenced_not_arrive true x h.1

/-- `barCert_not_orders` at `Tests.PTX95.seq3`: its events 0 and 1 are ordered
(`Tests.PTX95.seq3_genCert_ord`), but not across a barrier, since it has none. -/
example (o : PTXOptions) (L : Launch) :
    ¬ barCert.Orders (PTX95.stepMeaning (prog seq3.toCand) (obs _) o)
      (⟨seq3.toCand, rfl⟩ : (ptxSpace (prog seq3.toCand) (obs _)).Exec L)
      (fun _ => ((2 : ℕ), (0 : Fin 3), (1 : Fin 3))) :=
  barCert_not_orders _ _ fun _ _ h => by cases h.1

end GPUCore.Tests.PTXAlias
