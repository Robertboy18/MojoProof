module

public import GPUCore.PTXGranule

/-!
# The check of single granules

The tests of GPUCore/PTXGranule.lean (BUGS.md B120), with exact messages. Each general theorem is
used on two texts.

* Accepted by `decide`: `words`, eight aligned 4-byte accesses in one region of 4-byte granules,
  and `mixed`, aligned 4-byte accesses below the byte 64 and aligned 16-byte accesses from it, in
  two regions; their largest programs have size certificates in one line, and so does the program
  of `pair`, a candidate with a 4-byte and an 8-byte write in two regions, through its text.
* Rejected by `decide`: `straddle`, a 4-byte access at the bytes 0 and 2, whose largest program
  is not single-granule (`Text.check_iff`); and `gather`, a 4-byte access whose address the text
  does not bound, whose largest program is not single-granule, while the program `aligned` with
  that text is (what the check misses).
-/

public section

namespace GPUCore.Tests.PTXGranule

open PTX

/-- A launch of one thread on the device 0, setting no cluster, with no resources, AMD data or
dependencies. -/
@[expose] def one : Launch :=
  { device := 0, grid := Dim3.one, block := Dim3.one, cooperative := false, domain := 0,
    partition := .device, resources := ⟨0, 0, 0⟩, wave := 32, amd := none, stream := 0,
    deps := [] }

/-- A 4-byte access at the bytes `4 * i` for `i < 8`. -/
@[expose] def words : Text := [⟨some (strided 0 4 8), 4⟩]

/-- `words` passes the check in one region of 4-byte granules. -/
theorem words_check : words.check (fun _ => 0) (fun _ => 4) = true := by decide

/-- The largest program with the text `words` has a size certificate. -/
example : SizeCert words.toProg :=
  SizeCert.of_singleGranule (Text.singleGranule_of_check words_check words.toProg_hasText)

/-- The regions of `mixed`: the bytes below 64 and the rest. -/
@[expose] def mixedReg (ℓ : ℕ) : ℕ := if ℓ < 64 then 0 else 1

/-- The granules of `mixed`: 4 bytes in the region 0 and 16 bytes in the others. -/
@[expose] def mixedGran (r : ℕ) : ℕ := if r = 0 then 4 else 16

/-- A 4-byte access at the bytes 0 and 4, and a 16-byte access at the bytes `64 + 16 * i` for
`i < 4`. -/
@[expose] def mixed : Text := [⟨some [0, 4], 4⟩, ⟨some (strided 64 16 4), 16⟩]

/-- `mixed` passes the check in its two regions. -/
theorem mixed_check : mixed.check mixedReg mixedGran = true := by decide

/-- The largest program with the text `mixed` has a size certificate. -/
example : SizeCert mixed.toProg :=
  SizeCert.of_singleGranule (Text.singleGranule_of_check mixed_check mixed.toProg_hasText)

/-- A write by the thread `t` to the `n` bytes of device memory from `a`, weak, at system scope,
naming no proxy. -/
@[expose] def wr (t a n : ℕ) : Label :=
  { kind := .write, sem := .weak, scope := .sys, thread := t, cta := t, cluster := 0, gpu := 0,
    proxy := none, addr := a, size := n, bar := 0, phase := 0, mem := .device }

/-- The candidate of one event per label of `l`, unordered, with no reads-from, coherence,
Fence-SC order or dependency. -/
@[expose] def cand {n : ℕ} (l : Fin n → Label) : Cand where
  E := Fin n
  lab := l
  po _ _ := False
  rf _ _ _ := False
  co _ _ := False
  sc _ _ := False
  dep _ _ := False
  sdep _ _ := False

/-- The program whose one candidate, at every launch, is `X`. -/
@[expose] def prog (X : Cand) : Prog := ⟨fun _ Y => Y = X⟩

/-- Writes of the thread 0 to the bytes 0-3 and of the thread 1 to the bytes 8-15. -/
@[expose] def pair : Cand := cand ![wr 0 0 4, wr 1 8 8]

/-- A text of `pair`: a 4-byte access at the byte 0 and an 8-byte access at the byte 8. -/
@[expose] def pairText : Text := [⟨some [0], 4⟩, ⟨some [8], 8⟩]

/-- `pairText` is a text of the program of `pair`. -/
theorem pair_hasText : (prog pair).HasText pairText := by
  rintro L X rfl e -
  change Fin 2 at e
  fin_cases e
  · exact ⟨_, List.mem_cons_self ..,
      (And.intro (fun _ h => by cases h; decide) rfl : MemInstr.Makes _ _)⟩
  · exact ⟨_, List.mem_cons_of_mem _ (List.mem_cons_self ..),
      (And.intro (fun _ h => by cases h; decide) rfl : MemInstr.Makes _ _)⟩

/-- The program of `pair` has a size certificate when the bytes `8 * r` to `8 * r + 7` form the
region `r`, whose granule is 4 bytes for `r = 0` and 8 bytes otherwise. -/
example : SizeCert (prog pair) :=
  SizeCert.of_singleGranule (reg := fun ℓ => ℓ / 8) (gran := fun r => if r = 0 then 4 else 8)
    (Text.singleGranule_of_check (by decide) pair_hasText)

/-- A 4-byte access at the bytes 0 and 2. -/
@[expose] def straddle : Text := [⟨some [0, 2], 4⟩]

/-- `straddle` fails the check in one region of 4-byte granules. -/
theorem straddle_check : straddle.check (fun _ => 0) (fun _ => 4) = false := by decide

/-- The largest program with the text `straddle` does not access memory in single granules: the
access at the byte 2 is misaligned. -/
theorem straddle_not : ¬ straddle.toProg.SingleGranule (fun _ => 0) (fun _ => 4) := fun h => by
  have := (Text.check_iff one (by decide)).2 h
  rw [straddle_check] at this
  exact Bool.false_ne_true this

/-- A 4-byte access whose address the text does not bound (an address computed at run time). -/
@[expose] def gather : Text := [⟨none, 4⟩]

/-- `gather` fails the check, under every region map and granule sizes. -/
theorem gather_check (reg gran : ℕ → ℕ) : gather.check reg gran = false := rfl

/-- The largest program with the text `gather` does not access memory in single granules: its
candidates include those of `straddle`. -/
theorem gather_not : ¬ gather.toProg.SingleGranule (fun _ => 0) (fun _ => 4) := fun h =>
  straddle_not fun L X hX => h L X fun e he => by
    obtain ⟨m, hm, -, hs⟩ := hX e he
    rw [straddle, List.mem_singleton] at hm
    exact ⟨_, List.mem_singleton_self _,
      (And.intro (fun _ h => by cases h) (by subst hm; exact hs) : MemInstr.Makes _ _)⟩

/-- Writes of the threads 0 and 1 to the bytes 0-3 and 4-7. -/
@[expose] def aligned : Cand := cand ![wr 0 0 4, wr 1 4 4]

/-- `gather` is a text of the program of `aligned`. -/
theorem aligned_hasText : (prog aligned).HasText gather := by
  rintro L X rfl e -
  change Fin 2 at e
  exact ⟨_, List.mem_singleton_self _,
    (And.intro (fun _ h => by cases h) (by fin_cases e <;> rfl) : MemInstr.Makes _ _)⟩

/-- The program of `aligned` accesses memory in single granules of 4 bytes, although the check
rejects its text `gather`. -/
theorem aligned_singleGranule : (prog aligned).SingleGranule (fun _ => 0) (fun _ => 4) := by
  rintro L X rfl e he
  change Fin 2 at e
  fin_cases e <;> exact (Label.inGranule_iff he).2 (by decide)

end GPUCore.Tests.PTXGranule
