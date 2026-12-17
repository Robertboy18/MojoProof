module

public import Mathlib.Data.Nat.Notation

/-!
# Launch data

REDESIGN.md 3.1 (MIGRATION.md P1.3, LANES.md A5).

* `Dim3`, with `Dim3.one`, the implicit cluster; `Partition`, `ResourceUse` and `AMDLaunch`.
* `Launch`: the device, grid, block and cluster (1×1×1 when the launch sets none), cooperation,
  the memory synchronization domain, the partition, the resources per CTA, the wave width, AMD's
  launch data, and the stream with the launches it depends on.
* `Launch.CoProgress`, read off a launch's fields: CUDA §5.9.2's co-progress
  relation, which relates two threads of the grid when the launch is cooperative or their CTAs are
  in one thread-block cluster. A thread is its linear index in the grid (`Launch.InGrid`): the
  grid's threads are numbered CTA by CTA (`Launch.cta`), the CTAs in the linear order of their
  coordinates, x fastest, then y, then z (`Dim3.coords`), and a CTA's cluster is its coordinates
  divided componentwise by the cluster's extents (`Launch.clusterOf`), so that the clusters tile
  the grid in each of x, y and z. `Launch.CoProgress.symm` and `Launch.CoProgress.trans`;
  `Launch.coProgress_equivalence`: an equivalence on the grid's threads; `Launch.coProgress_of_cta_eq`: one CTA implies it; `Launch.coProgress_iff_cta_eq`: with
  the implicit cluster and no cooperation it is one CTA; `Launch.coProgress_iff_of_cooperative`: a
  cooperative launch relates its whole grid.
* `Launch.Proper`: every extent of the grid, the block and the cluster is positive
  and the cluster's extents divide the grid's. It is a predicate beside `Launch`, not a field: a
  specification over physical launches admits only proper ones. At an improper launch `Dim3.div`
  divides by zero, and a cluster extent `0` puts every CTA in one cluster.
* `Launch.clusterIndex`: the cluster of a thread as a linear index in the grid of clusters
  (`Dim3.linear`), the number a PTX label's cluster field holds; `Launch.clusterIndex_eq_iff`: at
  a proper launch two threads have one cluster index exactly when they are in one cluster
  (`Dim3.linear_inj`).
-/

@[expose] public section

namespace GPUCore

/-- Three extents, `x`, `y` and `z`. -/
structure Dim3 where
  /-- The extent along x. -/
  x : ℕ
  /-- The extent along y. -/
  y : ℕ
  /-- The extent along z. -/
  z : ℕ
  deriving Repr, DecidableEq

/-- The extents 1×1×1, the implicit cluster of a launch that sets none (REDESIGN.md 3.1). -/
def Dim3.one : Dim3 := ⟨1, 1, 1⟩

/-- Where a launch runs (REDESIGN.md 3.1): the whole device, a MIG instance, an MPS client (its
SM set may change) or a green context. -/
inductive Partition where
  /-- The whole device. -/
  | device
  /-- The MIG instance `id`. -/
  | mig (id : ℕ)
  /-- The MPS client `id`. -/
  | mps (id : ℕ)
  /-- The green context `id`. -/
  | green (id : ℕ)
  deriving Repr, DecidableEq

/-- The resources a launch uses per CTA (REDESIGN.md 3.1): registers, shared memory and Tensor
Memory columns. Occupancy comes from these. -/
structure ResourceUse where
  /-- Registers per thread. -/
  regs : ℕ
  /-- Shared memory per CTA, in bytes. -/
  smem : ℕ
  /-- Tensor Memory columns per CTA. -/
  tmemCols : ℕ
  deriving Repr, DecidableEq

/-- AMD's launch data (REDESIGN.md 3.1): tgsplit, CU or WGP mode, the agent partition and the
number of L2 caches. -/
structure AMDLaunch where
  /-- Whether tgsplit mode is on. -/
  tgsplit : Bool
  /-- WGP mode (`true`) or CU mode (`false`). -/
  wgpMode : Bool
  /-- The agent partition. -/
  agentPartition : ℕ
  /-- The number of L2 caches. -/
  l2Count : ℕ
  deriving Repr, DecidableEq

/-- A launch (REDESIGN.md 3.1): the device; the grid, block and cluster extents; whether it is
cooperative; its CUDA memory synchronization domain (Guide §4.16); its partition; its resources
per CTA; the wave width (32 or 64); AMD's launch data; and its stream, with the launches it
depends on (CUDA 13.5 §5.9.3.1).

Readings, against REDESIGN.md 3.1's sketch. The device, the domain and the stream are numbered,
where the sketch writes `DeviceId`, `SyncDomain` and `StreamId`. The cluster is 1×1×1 when the
launch sets none, which the sketch states of the field (the implicit cluster); no other field has
a default, as in the sketch (a launch's domain in particular is its own, and ENV-DOMAIN0 stays a
premise). `deps`, the launches this one depends on, is the sketch's "stream, with its
dependencies". -/
structure Launch where
  /-- The device. -/
  device : ℕ
  /-- The grid's extents, in CTAs. -/
  grid : Dim3
  /-- The block's extents, in threads. -/
  block : Dim3
  /-- The cluster's extents, in CTAs; 1×1×1 when the launch sets none. -/
  cluster : Dim3 := Dim3.one
  /-- Whether the launch is cooperative. -/
  cooperative : Bool
  /-- The memory synchronization domain. -/
  domain : ℕ
  /-- The partition the launch runs in. -/
  partition : Partition
  /-- The resources per CTA. -/
  resources : ResourceUse
  /-- The wave width. -/
  wave : ℕ
  /-- AMD's launch data, if any. -/
  amd : Option AMDLaunch
  /-- The stream. -/
  stream : ℕ
  /-- The launches this one depends on. -/
  deps : List ℕ
  deriving Repr

/-! ## CUDA §5.9.2's co-progress relation -/

/-- The number of elements of the extents `d`, `d.x * d.y * d.z`: a grid's CTAs, a block's threads
or a cluster's CTAs. -/
def Dim3.volume (d : Dim3) : ℕ := d.x * d.y * d.z

/-- The coordinates in the extents `d` of the linear index `i`, x fastest, then y, then z (the
linear order of CUDA's `blockIdx` in a grid and `threadIdx` in a block):
`⟨i % d.x, i / d.x % d.y, i / (d.x * d.y)⟩`. -/
def Dim3.coords (d : Dim3) (i : ℕ) : Dim3 := ⟨i % d.x, i / d.x % d.y, i / (d.x * d.y)⟩

/-- The componentwise quotient of the coordinates `c` by the extents `k`,
`⟨c.x / k.x, c.y / k.y, c.z / k.z⟩` (`n / 0 = 0`): the coordinates of the tile of extents `k`
that holds `c`. -/
def Dim3.div (c k : Dim3) : Dim3 := ⟨c.x / k.x, c.y / k.y, c.z / k.z⟩

/-- The CTA of the thread `t` of the grid of `L`, as a linear index: the grid's threads are
numbered CTA by CTA, so the thread `t` is in the CTA `t / L.block.volume`. -/
def Launch.cta (L : Launch) (t : ℕ) : ℕ := t / L.block.volume

/-- The thread `t` is a thread of the grid of `L`: `t < L.grid.volume * L.block.volume`. -/
def Launch.InGrid (L : Launch) (t : ℕ) : Prop := t < L.grid.volume * L.block.volume

instance (L : Launch) (t : ℕ) : Decidable (L.InGrid t) :=
  inferInstanceAs (Decidable (t < L.grid.volume * L.block.volume))

/-- The thread-block cluster of the thread `t` of `L`: the coordinates of its CTA in the grid
(`Dim3.coords` of `L.cta t`) divided componentwise by the cluster's extents (`Dim3.div`), so the
clusters tile the grid in each of x, y and z. CUDA asks the cluster's extents to divide the grid's
(`Launch.Proper`); the relation below does not need it. -/
def Launch.clusterOf (L : Launch) (t : ℕ) : Dim3 := (L.grid.coords (L.cta t)).div L.cluster

/-- **CUDA §5.9.2's co-progress relation of `L`**, read off its fields: the threads `a` and `b`
(linear indices in the grid, `Launch.InGrid`) are both threads of the grid, and either the launch
is cooperative (one cooperative grid) or their CTAs are in one thread-block cluster
(`Launch.clusterOf`). CUDA §5.9.2: once a device thread makes progress, "if it is part of a
Cooperative Grid, all device threads in its grid shall eventually make progress. Otherwise, all
device threads in its thread-block cluster shall eventually make progress." -/
def Launch.CoProgress (L : Launch) (a b : ℕ) : Prop :=
  L.InGrid a ∧ L.InGrid b ∧ (L.cooperative = true ∨ L.clusterOf a = L.clusterOf b)

instance (L : Launch) (a b : ℕ) : Decidable (L.CoProgress a b) :=
  inferInstanceAs (Decidable (L.InGrid a ∧ L.InGrid b ∧
    (L.cooperative = true ∨ L.clusterOf a = L.clusterOf b)))

/-- **Every extent of `d` is positive**: `0 < d.x`, `0 < d.y` and `0 < d.z`. -/
def Dim3.Pos (d : Dim3) : Prop := 0 < d.x ∧ 0 < d.y ∧ 0 < d.z

instance (d : Dim3) : Decidable d.Pos :=
  inferInstanceAs (Decidable (0 < d.x ∧ 0 < d.y ∧ 0 < d.z))

/-- **A launch whose extents CUDA accepts**: the grid's, the block's and the
cluster's extents are all positive (`Dim3.Pos`), and each of the cluster's extents divides the
grid's in its dimension, so the clusters tile the grid. A predicate beside `Launch`, not a field of
it: a specification over physical launches admits only proper launches. At an improper launch
`Dim3.div` divides by zero (`n / 0 = 0`), so a cluster extent `0` puts every CTA in one cluster
and `Launch.CoProgress` relates them. -/
def Launch.Proper (L : Launch) : Prop :=
  L.grid.Pos ∧ L.block.Pos ∧ L.cluster.Pos ∧
    L.cluster.x ∣ L.grid.x ∧ L.cluster.y ∣ L.grid.y ∧ L.cluster.z ∣ L.grid.z

instance (L : Launch) : Decidable L.Proper :=
  inferInstanceAs (Decidable (L.grid.Pos ∧ L.block.Pos ∧ L.cluster.Pos ∧
    L.cluster.x ∣ L.grid.x ∧ L.cluster.y ∣ L.grid.y ∧ L.cluster.z ∣ L.grid.z))

/-- The linear index of the coordinates `c` in the extents `d`, x fastest, then y, then z:
`c.x + d.x * (c.y + d.y * c.z)`. -/
def Dim3.linear (d c : Dim3) : ℕ := c.x + d.x * (c.y + d.y * c.z)

/-- The cluster of the thread `t` of `L` as a linear index (`Dim3.linear`) in the grid of clusters,
whose extents are the grid's divided by the cluster's: the number that a PTX label's cluster field
holds when the label is read off the launch. -/
def Launch.clusterIndex (L : Launch) (t : ℕ) : ℕ := (L.grid.div L.cluster).linear (L.clusterOf t)

/-- **The linear index is injective on coordinates within the x and y extents** (for all extents
and coordinates): `c.x` is the index modulo `d.x`, and `c.y + d.y * c.z` its quotient by `d.x`,
whose remainder modulo `d.y` is `c.y` and quotient `c.z`. -/
theorem Dim3.linear_inj {d c c' : Dim3} (hx : c.x < d.x) (hx' : c'.x < d.x) (hy : c.y < d.y)
    (hy' : c'.y < d.y) (h : d.linear c = d.linear c') : c = c' := by
  simp only [Dim3.linear] at h
  have h1 : c.x = c'.x := by
    have := congrArg (· % d.x) h
    simpa [Nat.mod_eq_of_lt hx, Nat.mod_eq_of_lt hx'] using this
  have h2 : c.y + d.y * c.z = c'.y + d.y * c'.z := by
    have := congrArg (· / d.x) h
    simpa [Nat.add_mul_div_left _ _ (Nat.zero_lt_of_lt hx), Nat.div_eq_of_lt hx,
      Nat.div_eq_of_lt hx'] using this
  have h3 : c.y = c'.y := by
    have := congrArg (· % d.y) h2
    simpa [Nat.mod_eq_of_lt hy, Nat.mod_eq_of_lt hy'] using this
  have h4 : c.z = c'.z := by
    rw [h3] at h2
    exact Nat.eq_of_mul_eq_mul_left (Nat.zero_lt_of_lt hy) (Nat.add_left_cancel h2)
  cases c
  cases c'
  simp_all

/-- **At a proper launch, two threads have one cluster index exactly when they are in one cluster**
(for every proper launch and all threads): the x and y coordinates of a thread's cluster are below
the grid's extents divided by the cluster's, since those divide the grid's
(`Nat.div_lt_div_of_lt_of_dvd`), and `Dim3.linear_inj`. -/
theorem Launch.clusterIndex_eq_iff {L : Launch} (hL : L.Proper) (a b : ℕ) :
    L.clusterIndex a = L.clusterIndex b ↔ L.clusterOf a = L.clusterOf b := by
  refine ⟨fun h => ?_, fun h => by simp only [Launch.clusterIndex, h]⟩
  obtain ⟨⟨gx, gy, -⟩, -, -, dx, dy, -⟩ := hL
  have bx : ∀ t, (L.clusterOf t).x < (L.grid.div L.cluster).x := fun _ =>
    Nat.div_lt_div_of_lt_of_dvd dx (Nat.mod_lt _ gx)
  have bY : ∀ t, (L.clusterOf t).y < (L.grid.div L.cluster).y := fun _ =>
    Nat.div_lt_div_of_lt_of_dvd dy (Nat.mod_lt _ gy)
  exact Dim3.linear_inj (bx a) (bx b) (bY a) (bY b) h

/-- **Distinct linear indices have distinct coordinates**, in every extents: `d.coords` is
injective, since `i` is `i % d.x + d.x * (i / d.x % d.y + d.y * (i / (d.x * d.y)))`. -/
theorem Dim3.coords_inj {d : Dim3} {i j : ℕ} (h : d.coords i = d.coords j) : i = j := by
  simp only [Dim3.coords, Dim3.mk.injEq] at h
  obtain ⟨hx, hy, hz⟩ := h
  rw [← Nat.div_div_eq_div_mul, ← Nat.div_div_eq_div_mul] at hz
  have h1 : i / d.x = j / d.x := by
    rw [← Nat.mod_add_div (i / d.x) d.y, ← Nat.mod_add_div (j / d.x) d.y, hy, hz]
  rw [← Nat.mod_add_div i d.x, ← Nat.mod_add_div j d.x, hx, h1]

/-- Dividing by the extents 1×1×1 leaves every coordinates as they are. -/
theorem Dim3.div_one (c : Dim3) : c.div Dim3.one = c := by
  simp [Dim3.div, Dim3.one]

/-- **The co-progress relation is symmetric** (for every launch and threads). -/
theorem Launch.CoProgress.symm {L : Launch} {a b : ℕ} (h : L.CoProgress a b) : L.CoProgress b a :=
  ⟨h.2.1, h.1, h.2.2.imp_right Eq.symm⟩

/-- **The co-progress relation is transitive** (for every launch and threads). -/
theorem Launch.CoProgress.trans {L : Launch} {a b c : ℕ} (h : L.CoProgress a b)
    (h' : L.CoProgress b c) : L.CoProgress a c :=
  ⟨h.1, h'.2.1, h.2.2.elim .inl fun e => h'.2.2.imp_right e.trans⟩

/-- **The co-progress relation is an equivalence on the grid's threads** (for every launch):
reflexive on every thread of the grid (`Launch.CoProgress.symm`, `Launch.CoProgress.trans`). -/
theorem Launch.coProgress_equivalence (L : Launch) :
    Equivalence (fun a b : {t // L.InGrid t} => L.CoProgress a b) :=
  ⟨fun a => ⟨a.2, a.2, .inr rfl⟩, Launch.CoProgress.symm, Launch.CoProgress.trans⟩

/-- **One CTA implies co-progress** (for every launch): two threads of the grid in one CTA are in
one cluster. -/
theorem Launch.coProgress_of_cta_eq {L : Launch} {a b : ℕ} (ha : L.InGrid a) (hb : L.InGrid b)
    (h : L.cta a = L.cta b) : L.CoProgress a b :=
  ⟨ha, hb, .inr (by simp only [Launch.clusterOf, h])⟩

/-- **With the implicit cluster and no cooperation, co-progress is one CTA** (for every launch
whose cluster is `Dim3.one` and that is not cooperative): each CTA is its own cluster, and
distinct CTAs have distinct coordinates (`Dim3.coords_inj`). -/
theorem Launch.coProgress_iff_cta_eq {L : Launch} (hc : L.cluster = Dim3.one)
    (hk : L.cooperative = false) {a b : ℕ} :
    L.CoProgress a b ↔ L.InGrid a ∧ L.InGrid b ∧ L.cta a = L.cta b := by
  refine ⟨fun ⟨ha, hb, h⟩ => ⟨ha, hb, ?_⟩, fun ⟨ha, hb, h⟩ => L.coProgress_of_cta_eq ha hb h⟩
  rcases h with h | h
  · rw [hk] at h
    exact absurd h Bool.false_ne_true
  · simp only [Launch.clusterOf, hc, Dim3.div_one] at h
    exact Dim3.coords_inj h

/-- **A cooperative launch relates its whole grid** (for every cooperative launch): two threads
are related exactly when both are threads of the grid. -/
theorem Launch.coProgress_iff_of_cooperative {L : Launch} (hk : L.cooperative = true)
    {a b : ℕ} : L.CoProgress a b ↔ L.InGrid a ∧ L.InGrid b :=
  ⟨fun h => ⟨h.1, h.2.1⟩, fun h => ⟨h.1, h.2, .inl hk⟩⟩

end GPUCore
