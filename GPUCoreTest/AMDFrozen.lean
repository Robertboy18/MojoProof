module

public import GPUCoreTest.AMDContract

/-!
# `AMD`'s frozen clauses, its barrier reading, cluster scope and rule R7

Tests of GPUCore/AMDContract.lean, in the namespace of GPUCoreTest/AMDContract.lean:

* 7ad91cf3's `amd_of_old_noSSO` at its statement, over frozen copies of that revision's
  definitions (`locStep7`, `coLoc7`, `amd7`, over `Cand.HsaHBPo`, which was 7ad91cf3's
  `Cand.HsaHB`): `amd7_of_old_noSSO`, for every candidate. 7ad91cf3's `hb_old` and `hb_po` are
  GPUCoreTest/AMDContract.lean's `hbPo_old` and `hbPo_po`.
* The barrier-ordered candidate `wfa` (a barrier wait `0`, an acquire-release fence `1` and an
  arrive `2` of one barrier and phase in one thread, in program order, with no memory access):
  the wait precedes the arrive in program order, so they are no barrier participation
  (`Cand.HsaBarPart`) and nothing synchronizes through the barrier (`wfa_noSync`); so `AMD`
  admits it (`wfa_amd`), and it meets both 0d1ae7b8's clauses (`OldClauses`, frozen) and the
  live acyclicity (`wfa_both`). Before `Cand.HsaBarPart` (at 25343afa) the fence synchronized with
  itself through the barrier and the live `Cand.HsaHbAcyclic` failed; that is the base witness of
  scratch/s161/a/REPORT.md, not a theorem here.
* The barrier deadlock `dl` (each of two threads of one CTA waits at one barrier, then a fence,
  then arrives at the other barrier, which the other thread waits at): the two fences
  synchronize with each other both ways through the barriers (`dl_sync_14`, `dl_sync_41`), so
  the live happens-before has a cycle (`dl_not_acyclic`) while `dl` meets 0d1ae7b8's frozen
  clauses (`dl_old`): `OldClauses` and the live five clauses differ (`old_not_live`), for this
  candidate, after the barrier reading too.
* Cluster scope read as agent scope: a release and an acquire in two clusters of one GPU
  synchronize (`mpCl_sso`).
* Rule R7 at `AMD`, whose UB voids the whole input (`.perInput`): a hardware U statement with an
  assumed inclusion in place of the applicability premise is rejected (`r7_amd_u_sub`), and one
  with the premise accepted (`r7_amd_u_applies`).
-/

@[expose] public section

namespace GPUCore.Tests.AMDContract

open PTX GPUCore.Tests.SCContract GPUCore.Tests.PTX95 GPUCore.Tests.Staged

/-! ## 7ad91cf3's clauses, frozen

At 7ad91cf3 happens-before was program order or `Cand.HsaSSO` (the frozen `Cand.HsaHBPo`), and the
per-byte clause `Cand.HsaCoLoc` was over it. These are copies of that revision's text over the
frozen happens-before; they never follow a change of the live definitions. -/

/-- 7ad91cf3's `Cand.HsaLocStep` (GPUCore/AMDContract.lean:408), copied over `Cand.HsaHBPo`:
`def HsaLocStep (ℓ : ℕ) (a b : X.E) : Prop := (X.lab a).Byte ℓ ∧ (X.lab b).Byte ℓ ∧ (X.HsaHB a b ∨
X.rf a b ℓ ∨ X.co a b ∨ (a ≠ b ∧ X.ReadsBefore a b ℓ))`. -/
def locStep7 (X : Cand) (ℓ : ℕ) (a b : X.E) : Prop :=
  (X.lab a).Byte ℓ ∧ (X.lab b).Byte ℓ ∧
    (X.HsaHBPo a b ∨ X.rf a b ℓ ∨ X.co a b ∨ (a ≠ b ∧ X.ReadsBefore a b ℓ))

/-- 7ad91cf3's `Cand.HsaCoLoc` (GPUCore/AMDContract.lean:426), copied over `locStep7`:
`def HsaCoLoc : Prop := ∀ ℓ a, ¬ Relation.TransGen (X.HsaLocStep ℓ) a a`. -/
def coLoc7 (X : Cand) : Prop := ∀ ℓ a, ¬ Relation.TransGen (locStep7 X ℓ) a a

/-- 7ad91cf3's `Cand.AMDConsistent` (GPUCore/AMDContract.lean:487), copied over the frozen
clauses: `def AMDConsistent : Prop := X.WellFormed ∧ X.CoTotal ∧ X.HsaHbCo ∧ X.HsaHbAcyclic ∧
X.HsaLoadValue ∧ X.HsaCoOrder ∧ X.HsaCoLoc ∧ X.HsaSingleCopy`, with `Cand.HsaHbCoPo`,
`Cand.HsaHbAcyclicPo`, `Cand.HsaLoadValuePo` and `coLoc7`. -/
def amd7 (X : Cand) : Prop :=
  X.WellFormed ∧ X.CoTotal ∧ X.HsaHbCoPo ∧ X.HsaHbAcyclicPo ∧ X.HsaLoadValuePo ∧ X.HsaCoOrder ∧
    coLoc7 X ∧ X.HsaSingleCopy

/-- **7ad91cf3's clauses from e656e2c3's five and the three new ones, for a candidate with no
scoped synchronization**: 7ad91cf3's `amd_of_old_noSSO`, over its frozen definitions. Its
happens-before is e656e2c3's (`hbPo_old`), which e656e2c3's clauses (`FrozenClauses`) constrain. -/
theorem amd7_of_old_noSSO {X : Cand} (h : FrozenClauses X) (hsso : ∀ a b, ¬ X.HsaSSO a b)
    (hord : X.HsaCoOrder) (hloc : coLoc7 X) (hsca : X.HsaSingleCopy) : amd7 X :=
  ⟨h.1, h.2.1, fun w w' hc hb => h.2.2.1 w w' hc (hbPo_old hsso hb),
    fun a hb => h.2.2.2.1 a (hbPo_old hsso hb),
    ⟨fun r w ℓ hb => h.2.2.2.2.1 r w ℓ (hbPo_old hsso hb),
      fun w r ℓ hb => h.2.2.2.2.2 w r ℓ (hbPo_old hsso hb)⟩, hord, hloc, hsca⟩

/-! ## A wait before its arrive

`wfa` is audit 160's candidate: before `Cand.HsaBarPart` its fence synchronized with itself. -/

/-- A barrier wait `0`, an acquire-release fence `1` and a barrier arrive `2`, of the barrier 0
and phase 0, by the thread 0 of the CTA 0, in program order, with no memory access. -/
abbrev wfa : Cand where
  E := Fin 3
  lab i := match i.val with
    | 0 => mlab .barWait .weak .cta 0 0 0
    | 1 => mlab .fence .acqRel .cta 0 0 0
    | _ => mlab .barArrive .weak .cta 0 0 0
  po a b := a.val < b.val
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No event of `wfa` writes. -/
theorem wfa_noWrite (a : wfa.E) : ¬ (wfa.lab a).IsWrite := by
  revert a; unfold Label.IsWrite; decide

/-- **Nothing in `wfa` synchronizes through the barrier**: its one arrive `2` has no barrier
operation after it in program order, and its one wait `0` precedes it in program order, so they
are no barrier participation (`Cand.HsaBarPart`) and the arrive barrier-executes-before nothing. -/
theorem wfa_noSync (a b : Fin 3) : ¬ wfa.HsaBarSync a b := by
  rintro ⟨-, -, -, -, -, A, W, -, hA, hx, -, -⟩
  obtain rfl : A = 2 := (by decide : ∀ A : Fin 3, (wfa.lab A).kind = .barArrive → A = 2) A hA
  obtain ⟨c, ⟨-, -, hc⟩, -⟩ := Relation.TransGen.head'_iff.mp hx
  rcases hc with hc | ⟨hsw, hnp⟩
  · exact absurd (show (2 : ℕ) < c.val from hc) (by have := c.isLt; omega)
  · obtain rfl := (by decide : ∀ c : Fin 3, (wfa.lab c).kind = .barWait → c = 0) c hsw.2.1
    exact hnp (show (0 : ℕ) < 2 by decide)

/-- `wfa`'s happens-before is its program order: no write, so no `Cand.HsaSSO`, and no barrier
synchronization (`wfa_noSync`). -/
theorem wfa_hb {a b : Fin 3} (h : wfa.HsaHB a b) : a.val < b.val :=
  hb_po (fun a _ h => wfa_noWrite a h.1) wfa_noSync (fun _ _ _ h1 h2 => Nat.lt_trans h1 h2) h

/-- **`AMD` admits `wfa`**: its happens-before is program order (`wfa_hb`), it has no write and
no memory access, and its relations are empty. -/
theorem wfa_amd : wfa.AMDConsistent :=
  have hm : ∀ a : Fin 3, ¬ (wfa.lab a).IsMem := by
    unfold Label.IsMem Label.IsRead Label.IsWrite; decide
  have hb : ∀ a ℓ, ¬ (wfa.lab a).Byte ℓ := fun a _ h => hm a h.1
  amd_of_old
    ⟨wf_of (fun _ _ _ h => h.elim) (fun _ _ _ _ h => h.elim) (fun _ _ h => h.elim) (fun _ _ h => h)
        (by decide) (by decide) (by decide) (by unfold Label.SameThread; decide),
      fun w _ _ hw => absurd hw (wfa_noWrite w), fun _ _ h => h.elim,
      fun _ h => Nat.lt_irrefl _ (wfa_hb h),
      ⟨fun _ _ _ _ h => h.elim, fun w _ _ _ h => wfa_noWrite w h.1⟩⟩
    (coOrder_of_empty fun _ _ h => h)
    (fun ℓ a h => by obtain ⟨c, ⟨ha, -⟩, -⟩ := Relation.TransGen.head'_iff.mp h; exact hb a ℓ ha)
    (fun _ w _ hw => absurd hw (wfa_noWrite w))

/-- **`wfa` meets 0d1ae7b8's frozen clauses and the live acyclicity**: with the barrier reading
`Cand.HsaBarPart` the two agree on it (`wfa_amd`, `old_of_live`). -/
theorem wfa_both : OldClauses wfa ∧ wfa.HsaHbAcyclic :=
  ⟨old_of_live ⟨wfa_amd.1, wfa_amd.2.1, wfa_amd.2.2.1, wfa_amd.2.2.2.1, wfa_amd.2.2.2.2.1⟩,
    wfa_amd.2.2.2.1⟩

/-! ## A barrier deadlock

`dl` separates the frozen clauses from the live ones after the barrier reading. -/

/-- Two threads of the CTA 0, each a barrier wait, an acquire-release fence and a barrier arrive:
the thread 0 waits at the barrier 0 (event 0), fences (1) and arrives at the barrier 1 (2); the
thread 1 waits at the barrier 1 (3), fences (4) and arrives at the barrier 0 (5). No memory
access; no execution completes it. -/
abbrev dl : Cand where
  E := Fin 6
  lab i := match i.val with
    | 0 => mlab .barWait .weak .cta 0 0 0
    | 1 => mlab .fence .acqRel .cta 0 0 0
    | 2 => { mlab .barArrive .weak .cta 0 0 0 with bar := 1 }
    | 3 => { mlab .barWait .weak .cta 1 0 0 with bar := 1 }
    | 4 => mlab .fence .acqRel .cta 1 0 0
    | _ => mlab .barArrive .weak .cta 1 0 0
  po a b := a.val < b.val ∧ (b.val < 3 ∨ 3 ≤ a.val)
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- No event of `dl` writes. -/
theorem dl_noWrite (a : dl.E) : ¬ (dl.lab a).IsWrite := by
  revert a; unfold Label.IsWrite; decide

/-- **The fence 1 synchronizes with the fence 4 through the barrier 1** (`Cand.HsaBarSync`): the
arrive 2 and the wait 3 are of one barrier, phase and CTA, in two threads. -/
theorem dl_sync_14 : dl.HsaBarSync (1 : Fin 6) (4 : Fin 6) :=
  ⟨rfl, Or.inr (Or.inl rfl), rfl, Or.inr (Or.inl rfl), ⟨⟨⟨rfl, rfl⟩, rfl⟩, ⟨⟨rfl, rfl⟩, rfl⟩⟩,
    (2 : Fin 6), (3 : Fin 6), (by decide : (1 : ℕ) < 2 ∧ ((2 : ℕ) < 3 ∨ 3 ≤ 1)), rfl,
    .single ⟨Or.inl rfl, Or.inr rfl, Or.inr ⟨⟨rfl, rfl, rfl, rfl, ⟨⟨rfl, rfl⟩, rfl⟩⟩,
      fun h => absurd (show (3 : ℕ) < 2 from h.1) (by decide)⟩⟩, rfl,
    (by decide : (3 : ℕ) < 4 ∧ ((4 : ℕ) < 3 ∨ 3 ≤ 3))⟩

/-- **The fence 4 synchronizes with the fence 1 through the barrier 0** (`Cand.HsaBarSync`). -/
theorem dl_sync_41 : dl.HsaBarSync (4 : Fin 6) (1 : Fin 6) :=
  ⟨rfl, Or.inr (Or.inl rfl), rfl, Or.inr (Or.inl rfl), ⟨⟨⟨rfl, rfl⟩, rfl⟩, ⟨⟨rfl, rfl⟩, rfl⟩⟩,
    (5 : Fin 6), (0 : Fin 6), (by decide : (4 : ℕ) < 5 ∧ ((5 : ℕ) < 3 ∨ 3 ≤ 4)), rfl,
    .single ⟨Or.inl rfl, Or.inr rfl, Or.inr ⟨⟨rfl, rfl, rfl, rfl, ⟨⟨rfl, rfl⟩, rfl⟩⟩,
      fun h => absurd (show (0 : ℕ) < 5 ∧ ((5 : ℕ) < 3 ∨ 3 ≤ 0) from h).2 (by decide)⟩⟩, rfl,
    (by decide : (0 : ℕ) < 1 ∧ ((1 : ℕ) < 3 ∨ 3 ≤ 0))⟩

/-- **The live happens-before of `dl` has a cycle**: the fence 1 synchronizes with the fence 4,
which synchronizes with the fence 1. -/
theorem dl_not_acyclic : ¬ dl.HsaHbAcyclic := fun h =>
  h (1 : Fin 6) (.tail (.single (Or.inr (Or.inr dl_sync_14))) (Or.inr (Or.inr dl_sync_41)))

/-- **`dl` meets 0d1ae7b8's frozen clauses** (`OldClauses`): no write, so no `Cand.HsaSSO`, and
0d1ae7b8's happens-before is program order (`hbPo_po`), which increases the index. -/
theorem dl_old : OldClauses dl :=
  have hp : ∀ {a b : Fin 6}, dl.HsaHBPo a b → a.val < b.val := fun h =>
    (hbPo_po (X := dl) (fun a _ h => dl_noWrite a h.1)
      (fun a b c (h1 : a.val < b.val ∧ (b.val < 3 ∨ 3 ≤ a.val))
        (h2 : b.val < c.val ∧ (c.val < 3 ∨ 3 ≤ b.val)) =>
          (by omega : a.val < c.val ∧ (c.val < 3 ∨ 3 ≤ a.val))) h).1
  ⟨wf_of (fun _ _ _ h => h.elim) (fun _ _ _ _ h => h.elim) (fun _ _ h => h.elim) (fun _ _ h => h)
      (by decide) (by decide) (by decide) (by unfold Label.SameThread; decide),
    fun w _ _ hw => absurd hw (dl_noWrite w), fun _ _ h => h.elim,
    fun _ h => Nat.lt_irrefl _ (hp h),
    fun _ _ _ _ h => h.elim, fun w _ _ _ h => dl_noWrite w h.1⟩

/-- **0d1ae7b8's frozen five clauses do not imply the live five**, as predicates: `dl` meets the
frozen ones (`dl_old`) and has a cycle of live happens-before (`dl_not_acyclic`). -/
theorem old_not_live :
    ¬ ∀ X : Cand, OldClauses X →
      X.WellFormed ∧ X.CoTotal ∧ X.HsaHbCo ∧ X.HsaHbAcyclic ∧ X.HsaLoadValue :=
  fun h => dl_not_acyclic (h dl dl_old).2.2.2.1

/-! ## Cluster scope read as agent scope -/

/-- A cluster-scope release and acquire in two clusters of one GPU: the thread 0 of cluster 0
releases the byte 1 (event 0); the thread 1 of cluster 1 acquires it (event 1), reading the
release. -/
abbrev mpCl : Cand where
  E := Fin 2
  lab i := match i.val with
    | 0 => alab .write .release .cluster 0 0 1 1
    | _ => alab .read .acquire .cluster 1 1 1 1
  po _ _ := False
  rf w r ℓ := w = 0 ∧ r = 1 ∧ ℓ = 1
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **A cluster-scope release synchronizes with a cluster-scope acquire in another cluster of the
same GPU** (`Cand.HsaSSO`): `.cluster` is read as agent scope (R-AMD-CAND, `Label.hsaNorm`;
AMDGPUUsage.md, Memory Scopes: cluster scope behaves like agent scope on targets without workgroup
cluster launch mode, and GFX942 implements both with the same cache bits), so their scopes are
inclusive. This holds on that target class only, the targets `AMD` describes: on a target with
workgroup cluster launch mode, two clusters' cluster-scope operations are not inclusive. -/
theorem mpCl_sso : mpCl.HsaSSO (0 : Fin 2) (1 : Fin 2) :=
  ⟨Or.inl rfl, fun h => Sem.noConfusion h, Or.inl rfl, Or.inl rfl, fun h => Sem.noConfusion h,
    Or.inl rfl, ⟨rfl, rfl⟩, ⟨rfl, rfl⟩, 1, Or.inl ⟨rfl, rfl, rfl⟩⟩

/-! ## Rule R7 at `AMD`

`AMD`'s UB voids the whole input (`.perInput`, HSA-3.12.5-UB): `AMD` does not apply at a launch
with a race or an unaligned atomic access in a candidate its clauses admit (`AMDWellDefined`), and
there hardware admission admits every numerically admissible candidate. So rule R7
(GPUCore/Lint.lean `ruleR7Hw`) asks a hardware statement over `AMD` for the applicability premise
`∀ L ∈ Sp.admits, (AMD P O).Applies L`, which `True.intro` does not discharge
(`applies_not_trivial`). -/

/-- **Rejected by R7.** A raw U statement at `AMD P O` transferred to hardware admission by an
assumed inclusion `hsub` of hardware admission in the raw model, with no applicability premise. -/
@[stratum U]
theorem r7_amd_u_sub {P : Prog} {O : SpaceObs P} {N : NumRules} {Sp : Spec (ptxSpace P O)}
    (h : Unconditional (Ax (AMD P O) N) Sp)
    (hsub : ∀ L ∈ Sp.admits, (Hw (AMD P O) N).execs L ⊆ (Ax (AMD P O) N).execs L) :
    Unconditional (Hw (AMD P O) N) Sp where
  safe L hL X hX := h.safe L hL X (hsub L hL hX)
  raceFree L hL X hX := h.raceFree L hL X (hsub L hL hX)
  «partial» L hL X hX := h.partial L hL X (hsub L hL hX)
  blocking hb L hL hr X hX := h.blocking hb L hL hr X (hsub L hL hX)

/-- **Accepted by R7.** A U statement over hardware admission under `AMD P O` with the
applicability premise. -/
@[stratum U]
theorem r7_amd_u_applies {P : Prog} {O : SpaceObs P} {N : NumRules} {Sp : Spec (ptxSpace P O)}
    (h : Unconditional (Ax (AMD P O) N) Sp) (hap : ∀ L ∈ Sp.admits, (AMD P O).Applies L) :
    Unconditional (Hw (AMD P O) N) Sp :=
  h.hw hap

/--
error: R7: GPUCore.Tests.AMDContract.r7_amd_u_sub concludes with GPUCore.Unconditional over hardware admission under the contract AMD P O, whose UB voids the whole input (its ubScope is .perInput), and takes no applicability premise ∀ L ∈ Sp.admits, (AMD P O).Applies L (REDESIGN.md 4.1)
-/
#guard_msgs in
#lint_strata r7_amd_u_sub

/-- info: lint_strata: 1 declaration, no violation -/
#guard_msgs in
#lint_strata r7_amd_u_applies

end GPUCore.Tests.AMDContract
