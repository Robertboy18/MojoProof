module

public import GPUCore.PTX95

/-!
# A check of single granules (BUGS.md B120)

REDESIGN.md 4.1's `check` for `PTX.SizeCert`, on the condition `PTX.Prog.SingleGranule` of
GPUCore/PTX95.lean: every memory event of every candidate of a program accesses one whole granule
of one region.

**What a program fixes.** A `PTX.Prog` is its candidates at each launch (`PTX.Prog.cands`) and
nothing else: it has no instruction text. The label of a memory event (`PTX.Label`) gives its first
byte `addr`, its number of bytes `size` and its kind of memory `mem`. No label names a region or a
granule: those are the parameters of `Prog.SingleGranule`, the region map `reg` (from bytes to
regions) and the granule sizes `gran` (from regions to numbers of bytes). `SingleGranule`
quantifies over every candidate at every launch, so it is not decided from a `Prog`; a check reads
a text instead.

* `PTX.MemInstr` and `PTX.Text`: a program text as granules see it, its memory instructions. Each
  lists the first bytes its address can take (a finite list, `none` when the text does not bound
  them: an address computed at run time, for example from a loaded value) and has the number of
  bytes its type fixes. `PTX.strided`: the first bytes of an address affine in a bounded index.
* `PTX.Prog.HasText P T`: every memory event of every candidate of `P` at every launch is an
  instance of an instruction of `T` (`PTX.MemInstr.Makes`). GPUCore transcribes no PTX
  instruction semantics, so no candidate is computed from a text: this link is a premise.
  `PTX.Text.toProg T`: the largest program with the text `T`, with `PTX.Text.toProg_hasText`.
* `PTX.granule`, `PTX.MemInstr.oneGranule` and `PTX.Text.check`: the Boolean checks. `Text.check`
  rejects every instruction whose address the text does not bound. `PTX.Label.inGranule_iff`: a
  memory label accesses one whole granule of one region (`Label.InGranule`) exactly when `granule`
  accepts its first byte and size.
* `PTX.Text.singleGranule_of_check` (soundness), for every text, program, region map and granule
  sizes: a program with a text that `Text.check` accepts accesses memory in single granules, so it
  has a size certificate by `PTX.SizeCert.of_singleGranule`. `PTX.Text.check_iff`: on a text whose
  instructions all list their first bytes, `Text.check` accepts exactly when the largest program
  with the text accesses memory in single granules.

What `Text.check` misses (it is not complete for programs): an instruction whose address the text
does not bound, even when every value it takes at run time is aligned; a first byte that the text
lists and no candidate of the program uses (dead or predicated-off code), since a text
over-approximates its program; an access of several whole granules, which REDESIGN.md 4.1's
condition admits and `Prog.SingleGranule` does not; and `SizeCert`'s other route, conflicting
partial overlaps ordered by the rf-free order. The lists are checked element by element, so
`decide` costs grow with their lengths.
-/

@[expose] public section

namespace GPUCore.PTX

/-- A memory instruction of a program text, as granules see it: the first bytes its address can
take, a finite list, or `none` when the text does not bound them (an address computed at run time,
for example from a loaded value); and the number of bytes it accesses, which its type and vector
width fix. -/
structure MemInstr where
  /-- The first bytes the address can take; `none` when the text does not bound them. -/
  addrs : Option (List ℕ)
  /-- The number of bytes accessed. -/
  size : ℕ
  deriving DecidableEq, Repr

/-- A program text, as granules see it: the memory instructions of its threads. -/
abbrev Text := List MemInstr

/-- The first bytes `base + stride * i` for `i < count`: an address affine in a thread or loop
index that the text bounds by `count`. -/
def strided (base stride count : ℕ) : List ℕ := (List.range count).map fun i => base + stride * i

/-- The label `l` is an instance of the instruction `m`: its number of bytes is `m.size`, and its
first byte is among those that `m` lists, when `m` lists them. -/
def MemInstr.Makes (m : MemInstr) (l : Label) : Prop :=
  (∀ bs, m.addrs = some bs → l.addr ∈ bs) ∧ l.size = m.size

/-- The largest program with the text `T`: at every launch, every candidate each of whose memory
events is an instance of an instruction of `T`. -/
def Text.toProg (T : Text) : Prog :=
  ⟨fun _ X => ∀ e, (X.lab e).IsMem → ∃ m ∈ T, m.Makes (X.lab e)⟩

/-- `T` is a text of `P`: every memory event of every candidate of `P` at every launch is an
instance of an instruction of `T`, that is, the candidates of `P` are among those of `T.toProg`.
GPUCore transcribes no PTX instruction semantics, so no candidate is computed from a text, and
this link is a premise of every use of `Text.check`. -/
def Prog.HasText (P : Prog) (T : Text) : Prop := ∀ L X, P.cands L X → T.toProg.cands L X

/-- `T` is a text of its largest program `T.toProg`. -/
theorem Text.toProg_hasText (T : Text) : T.toProg.HasText T := fun _ _ h => h

/-- Whether the `n` bytes from the byte `b` are one whole granule of one region under the region
map `reg` and the granule sizes `gran`: each of them lies in the region of `b`, `b` is a multiple
of that region's granule size, and `n` is that size. -/
def granule (reg gran : ℕ → ℕ) (b n : ℕ) : Bool :=
  (List.range n).all (fun k => reg (b + k) == reg b) && b % gran (reg b) == 0 &&
    n == gran (reg b)

/-- A memory label accesses one whole granule of one region under `reg` and `gran`
(`Label.InGranule`) exactly when `granule` accepts its first byte and number of bytes. -/
theorem Label.inGranule_iff {l : Label} (hm : l.IsMem) {reg gran : ℕ → ℕ} :
    l.InGranule reg gran ↔ granule reg gran l.addr l.size = true := by
  simp only [granule, Bool.and_eq_true, List.all_eq_true, List.mem_range, beq_iff_eq,
    Label.InGranule, Label.Byte]
  constructor
  · rintro ⟨hr, ha, hs⟩
    exact ⟨⟨fun k hk => hr _ ⟨hm, by omega, by omega⟩, ha⟩, hs⟩
  · rintro ⟨⟨hr, ha⟩, hs⟩
    refine ⟨fun ℓ ⟨_, h₁, h₂⟩ => ?_, ha, hs⟩
    have h := hr (ℓ - l.addr) (by omega)
    rwa [Nat.add_sub_cancel' h₁] at h

/-- Whether the instruction `m` is one whole granule of one region, under `reg` and `gran`, at
every first byte it lists (`granule`): `false` when the text does not bound its address. -/
def MemInstr.oneGranule (reg gran : ℕ → ℕ) (m : MemInstr) : Bool :=
  match m.addrs with
  | some bs => bs.all fun b => granule reg gran b m.size
  | none => false

/-- **The check of single granules** (REDESIGN.md 4.1's `check`, BUGS.md B120): whether every
instruction of the text `T` lists its first bytes and is one whole granule of one region at each of
them, under the region map `reg` and the granule sizes `gran` (`MemInstr.oneGranule`). An
instruction whose address the text does not bound (`addrs = none`, an address computed at run
time) is rejected. -/
def Text.check (reg gran : ℕ → ℕ) (T : Text) : Bool := T.all (MemInstr.oneGranule reg gran)

/-- A memory label that is an instance of an instruction that `MemInstr.oneGranule` accepts accesses
one whole granule of one region. -/
theorem MemInstr.inGranule_of_oneGranule {reg gran : ℕ → ℕ} {m : MemInstr}
    (hc : m.oneGranule reg gran = true) {l : Label} (hm : l.IsMem) (hl : m.Makes l) :
    l.InGranule reg gran := by
  obtain ⟨_ | bs, n⟩ := m
  · simp [MemInstr.oneGranule] at hc
  · simp only [MemInstr.oneGranule, List.all_eq_true] at hc
    obtain ⟨hb, hs⟩ := hl
    have h := hc l.addr (hb bs rfl)
    exact (Label.inGranule_iff hm).2 (by rw [show l.size = n from hs]; exact h)

/-- **Soundness of the check** (BUGS.md B120), for every text `T`, program `P`, region map `reg`
and granule sizes `gran`: if `Text.check` accepts `T` and `T` is a text of `P`
(`Prog.HasText`), then `P` accesses memory in single granules (`Prog.SingleGranule`), so `P` has a
size certificate by `SizeCert.of_singleGranule`. -/
theorem Text.singleGranule_of_check {reg gran : ℕ → ℕ} {T : Text} (hc : T.check reg gran = true)
    {P : Prog} (hT : P.HasText T) : P.SingleGranule reg gran := by
  intro L X hX e hm
  obtain ⟨m, hmT, hl⟩ := hT L X hX e hm
  have hc' : T.all (MemInstr.oneGranule reg gran) = true := hc
  exact MemInstr.inGranule_of_oneGranule (List.all_eq_true.1 hc' m hmT) hm hl

/-- The candidate of one read of the `n` bytes from the byte `b`, by the thread 0 of the CTA,
cluster and GPU 0, weak, at CTA scope, naming no proxy, on device memory, through the view 0. -/
private def oneRead (b n : ℕ) : Cand where
  E := Unit
  lab _ := ⟨.read, .weak, .cta, 0, 0, 0, 0, none, b, n, 0, 0, .device, 0⟩
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- **The check decides single granules on bounded texts**, for every text `T` each of whose
instructions lists its first bytes, every region map `reg` and granule sizes `gran`, given a
launch `L` (the candidates of `T.toProg` do not depend on it): `Text.check` accepts `T` exactly when
the largest program with the text `T` accesses memory in single granules. -/
theorem Text.check_iff (L : Launch) {reg gran : ℕ → ℕ} {T : Text} (hb : ∀ m ∈ T, m.addrs ≠ none) :
    T.check reg gran = true ↔ T.toProg.SingleGranule reg gran := by
  refine ⟨fun hc => singleGranule_of_check hc T.toProg_hasText, fun h => ?_⟩
  have hc : ∀ m ∈ T, m.oneGranule reg gran = true := by
    intro m hmT
    obtain ⟨_ | bs, n⟩ := m
    · exact absurd rfl (hb _ hmT)
    · simp only [MemInstr.oneGranule, List.all_eq_true]
      intro b hbs
      have hX : T.toProg.cands L (oneRead b n) := fun _ _ =>
        ⟨⟨some bs, n⟩, hmT, fun bs' h => by cases h; exact hbs, rfl⟩
      exact (Label.inGranule_iff (l := (oneRead b n).lab ()) (.inl (.inl rfl))).1
        (h L _ hX () (.inl (.inl rfl)))
  exact List.all_eq_true.2 hc

end GPUCore.PTX
