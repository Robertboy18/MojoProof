import MojoProofTest.Dag

/-!
# A run that meets the guard theorem's premises, at one launch of vadd_b1024.ll

vadd_b1024.ll's kernel (`MojoProofTest.Triton.vadd1024`) at the smallest launch its start
accepts: one block of 128 threads, `launch2 1 1 128 1` (the start refuses a block of another
shape: the kernel's `nvvm.reqntid` is 128, `#guard` below at 64 threads); its arguments the
pointers to three global blocks of 4 bytes (`memW`: blocks 1 and 2, the inputs, of zero bytes,
block 3 the output, undefined), the count `n = 1` and two null pointers (`argsW`); address
choice and oracle 0. `memOf`, `argsOf` and `startOf` are these at other sizes and counts.

* `wit_run_ret`: the start succeeds, with grid `g` and contexts `cs`, and thread 0's run
  of one frame from its start on `g.mem` takes block 108 after its first: the evaluator's run
  to the `ret` (`frameSteps?`, at most 200 steps, `runW 0`, 28 labels) by `decide +kernel`, the
  kernel evaluating the start and the run, read as `FrameSteps` by `frameSteps?_sound`, at a
  `ret` by `frameSteps?_ret`.
* `wit_lt_ret`: `guard_grid_stmt` at that run, guard `j = 0`, `u = 6` (the entry block,
  whose `br i1 %20` goes to 108 or 109) and `v = 108` (the load of `x` the first guard
  predicates): its premises hold, and its conclusion is the offset 0 below `n = 1` with the steps
  to the `icmp` of `%20` (statement 13 of block 6), its step, and block 108's entry after its
  `phi`s; an example: `vadd1024_cond_bool` at that run, `%20` to `%27` 1-bit words at its end.
* `wit_skip_ret`: thread 1's run to its `ret` (`runW 1`, 25 labels) does not take block
  108: its offset 1 is not below `n`. The run of no step (`FrameSteps.refl`, `w = [6]`) is not
  `runW 1`'s and ends at no `ret` (the `example` after it).
* `runW_sound`, `vadd1024_wit_run`, `vadd1024_wit_lt` and `vadd1024_wit_skip`: `runW_ret`,
  `wit_run_ret`, `wit_lt_ret` and `wit_skip_ret` with less (each docstring says what); the run
  of no step meets `vadd1024_wit_skip`.

The scope is this one launch, these arguments and memory, threads 0 and 1.
-/

namespace MojoProofTest.DagWitness

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Triton MojoProofTest.Dag

-- `Array.any` recurses by well-founded recursion, so the kernel cannot evaluate a step without
-- this.
unseal Array.anyM.loop

/-- One block of 128 threads: the smallest launch vadd_b1024.ll's start accepts. -/
def launchW : Launch := launch2 1 1 128 1

/-- Three global blocks of `sz` bytes with alignment 16, writable, at addresses `0x1000`,
`0x2000` and `0x3000` (apart for `sz ≤ 0x1000`): blocks 1 and 2 of zero bytes, block 3
undefined. -/
def memOf (sz : Nat) : Mem :=
  let l := vadd1024.prog.layout
  let (m, _) := ({} : Mem).alloc l 1 sz 16 true false .all 0x100 0x100
    (List.replicate sz (.byte 0))
  let (m, _) := m.alloc l 1 sz 16 true false .all 0x200 0x200 (List.replicate sz (.byte 0))
  let (m, _) := m.alloc l 1 sz 16 true false .all 0x300 0x300
  m

/-- Three global blocks of 4 bytes (`memOf 4`). -/
def memW : Mem := memOf 4

/-- The kernel's six arguments at count `n`: pointers to blocks 1, 2 and 3 (`x`, `y` and the
output), `n` as a 32-bit word, and two null pointers (Triton's scratch parameters). -/
def argsOf (n : Nat) : List Val :=
  [.ptr ⟨1, 0⟩, .ptr ⟨2, 0⟩, .ptr ⟨3, 0⟩, .bits 32 (BitVec.ofNat 32 n), .ptr ⟨0, 0⟩, .ptr ⟨0, 0⟩]

/-- The kernel's six arguments at the count `n = 1` (`argsOf 1`). -/
def argsW : List Val := argsOf 1

/-- The start at `launchW`, `argsOf n` and `memOf sz`, address choice and oracle 0. -/
def startOf (n sz : Nat) : Except Fault (Grid × (Nat → Ctx)) :=
  Grid.start vadd1024.prog vadd1024.fn_0 launchW (argsOf n) (memOf sz) (fun _ => 0) (fun _ _ => 0)

/-- The start at `launchW`, `argsW` and `memW`, address choice and oracle 0 (`startOf 1 4`). -/
-- `startOf 1 4` unfolded: as `startOf 1 4` the elaborator times out (`whnf`) matching it with
-- `Grid.start`'s arguments (`vadd1024_start hs`)
def startW : Except Fault (Grid × (Nat → Ctx)) :=
  Grid.start vadd1024.prog vadd1024.fn_0 launchW argsW memW (fun _ => 0) (fun _ _ => 0)

/-- Thread `k`'s run of one frame from the start to its `ret` (`frameSteps?`, at most 200
steps), if the start succeeds and has thread `k`. -/
def runW (k : Nat) : Option (List Nat × Thread × Mem) :=
  match startW with
  | .ok (g, cs) => if k < g.threads.size then frameSteps? (cs k) 200 (Grid.thread g k) g.mem
    else none
  | .error _ => none

-- the start refuses a block of 64 threads (`nvvm.reqntid` is 128)
#guard match Grid.start vadd1024.prog vadd1024.fn_0 (launch2 1 1 64 1) argsW memW (fun _ => 0)
    (fun _ _ => 0) with
  | .ok _ => false
  | .error _ => true

-- thread 0's run takes the entry block 6, block 108 (the load of `x` that `%20` guards) and 26
-- more to the `ret` (`MojoProofTest.DagChain` compares the whole list with `labels0`); thread 1's
-- skips 108 and takes 25 blocks in all
#guard (runW 0).map (·.1.length) == some 28
#guard (runW 0).map (·.1.take 2) == some [6, 108]
#guard (runW 1).map (·.1.take 2) == some [6, 109]
#guard (runW 1).map (·.1.length) == some 25

/-- **A run of thread `k` from the start to a `ret`, read from `runW`**: for every `k` and labels
`w`, if `runW k` gives `w` with thread `t'` and memory `m'`, the start succeeds with some grid `g`
that has thread `k` and contexts `cs`, `FrameSteps (cs k) (Grid.thread g k) g.mem w t' m'`
(`frameSteps?_sound`) and `t'` is at a `ret` (`AtRet`, `frameSteps?_ret`). -/
theorem runW_ret {k : Nat} {w : List Nat} {t' : Thread} {m' : Mem}
    (h : runW k = some (w, t', m')) : ∃ g cs, startW = .ok (g, cs) ∧ k < g.threads.size ∧
      FrameSteps (cs k) (Grid.thread g k) g.mem w t' m' ∧ AtRet t' := by
  unfold runW at h
  revert h
  cases hs : startW with
  | error e => intro h; cases h
  | ok r =>
    obtain ⟨g, cs⟩ := r
    intro h
    simp only at h
    split at h
    · exact ⟨g, cs, rfl, ‹_›, frameSteps?_sound h, frameSteps?_ret h⟩
    · cases h

/-- `runW_ret` without the `ret`. -/
theorem runW_sound {k : Nat} {w : List Nat} {t' : Thread} {m' : Mem}
    (h : runW k = some (w, t', m')) : ∃ g cs, startW = .ok (g, cs) ∧ k < g.threads.size ∧
      FrameSteps (cs k) (Grid.thread g k) g.mem w t' m' :=
  (runW_ret h).imp fun _ => Exists.imp fun _ ⟨hs, hk, hS, _⟩ => ⟨hs, hk, hS⟩

/-- **Thread 0's run to its `ret` takes block 108**: at `launchW`, `argsW` and `memW`, the start
succeeds with grid `g` and contexts `cs`, `g` has thread 0, and thread 0's run of one frame from
its start on `g.mem` is `FrameSteps (cs 0) (Grid.thread g 0) g.mem w t' m'` for some `w` of 28
labels with 108 after its first, the run `runW 0` gives, which ends at a `ret` (`AtRet t'`)
(`decide +kernel` on `runW 0`, `runW_ret`). `108 ∈ w.tail` alone needs a step out of the entry
block, so the run of no step (`w = [6]`) does not meet it. -/
theorem wit_run_ret : ∃ g cs w t' m', startW = .ok (g, cs) ∧ 0 < g.threads.size ∧
    FrameSteps (cs 0) (Grid.thread g 0) g.mem w t' m' ∧ 108 ∈ w.tail ∧
    runW 0 = some (w, t', m') ∧ AtRet t' ∧ w.length = 28 := by
  have h : (runW 0).any (fun r => r.1.tail.contains 108 && r.1.length == 28) = true := by
    decide +kernel
  cases hr : runW 0 with
  | none => rw [hr] at h; cases h
  | some r =>
    obtain ⟨w, t', m'⟩ := r
    rw [hr] at h
    obtain ⟨g, cs, hs, hk, hS, hR⟩ := runW_ret hr
    simp only [Option.any_some, Bool.and_eq_true] at h
    exact ⟨g, cs, w, t', m', hs, hk, hS, by simpa using h.1, rfl, hR, by simpa using h.2⟩

/-- `wit_run_ret` without `runW`, the `ret` and the length. -/
theorem vadd1024_wit_run : ∃ g cs w t' m', startW = .ok (g, cs) ∧ 0 < g.threads.size ∧
    FrameSteps (cs 0) (Grid.thread g 0) g.mem w t' m' ∧ 108 ∈ w.tail :=
  let ⟨g, cs, w, t', m', hs, hk, h, hv, _⟩ := wit_run_ret; ⟨g, cs, w, t', m', hs, hk, h, hv⟩

/-- vadd_b1024.ll's entry block 6 ends in `br i1 %20, label %108, label %109`. -/
theorem entry_br : ∃ b', vadd1024.fn_0.blocks.find? (·.label == 6) = some b' ∧
    b'.term = .condBr (.loc (20 + 0)) 108 109 := by
  have h : (vadd1024.fn_0.blocks.find? (·.label == 6)).any (fun b => match b.term with
      | .condBr (.loc 20) 108 109 => true
      | _ => false) = true := by decide +kernel
  cases hb : vadd1024.fn_0.blocks.find? (·.label == 6) with
  | none => rw [hb] at h; cases h
  | some b' =>
    rw [hb] at h
    refine ⟨b', rfl, ?_⟩
    simp only [Option.any_some] at h
    split at h
    · assumption
    · cases h

/-- Block 108's one predecessor is the entry block 6. -/
theorem pred108 : ∀ a, vadd1024.fn_0.Edge a 108 → a = 6 := by
  have h : vadd1024.fn_0.blocks.toList.all
      (fun b => !(b.term.dests.contains 108) || b.label == 6) = true := by decide +kernel
  intro a ha
  obtain ⟨b, hb, rfl, hd⟩ := Func.mem_succs ha
  have := List.all_eq_true.1 h b hb
  simpa [hd] using this

/-- **The guard theorem at a run of the fixture**: at `launchW`, `argsW` and `memW`, thread 0's
run of `wit_run_ret` (`runW 0`, to a `ret`) meets `guard_grid_stmt`'s premises at guard
`j = 0`, `u = 6` and `v = 108`, so its conclusion holds there: thread 0's offset
`ctaid.x * 2^10 + tid.x % 128 + 128 j` (0) is below `n = 1`, and the steps from the thread reach
its one frame `f₂` of the kernel at block 6, position 13, whose statement is the `icmp slt` of
`%11` and `%3` into `%20`, then that statement's step and, by a run of one frame, block 108's
entry after its `phi`s. -/
theorem wit_lt_ret : ∃ g cs w t' m', startW = .ok (g, cs) ∧
    FrameSteps (cs 0) (Grid.thread g 0) g.mem w t' m' ∧ 108 ∈ w.tail ∧
    runW 0 = some (w, t', m') ∧ AtRet t' ∧
    (launchW.env 0).sreg .ctaid .x * 2 ^ 10 + (launchW.env 0).sreg .tid .x % 128 + 128 * 0 < 1 ∧
      ∃ t₂ m₂ f₂ t₃ m₃ w₀ w' t₁ m₁ f₁, Steps (cs 0) (Grid.thread g 0) g.mem t₂ m₂ ∧
        t₂.frames = [f₂] ∧ f₂.fn = vadd1024.fn_0 ∧ f₂.label = 6 ∧ f₂.pc = 13 + 0 ∧
        vadd1024.fn_0.stmtAt 6 (13 + 0) = some ⟨some (20 + 0), .icmp .slt (.int 32)
          (.loc (if 0 < 7 then 11 + 0 else 19)) (.loc 3), []⟩ ∧
        step (cs 0) t₂ m₂ = .ok (.next t₃ m₃) ∧ w = w₀ ++ 6 :: 108 :: w' ∧
        FrameSteps (cs 0) t₃ m₃ (w₀ ++ [6, 108]) t₁ m₁ ∧ t₁.frames = [f₁] ∧ f₁.label = 108 ∧
        f₁.pc = phiCount vadd1024.fn_0 108 ∧ FrameSteps (cs 0) t₁ m₁ (108 :: w') t' m' := by
  obtain ⟨g, cs, w, t', m', hs, hk, h, hv, hr, hR, -⟩ := wit_run_ret
  obtain ⟨b', hu, hT⟩ := entry_br
  exact ⟨g, cs, w, t', m', hs, h, hv, hr, hR, guard_grid_stmt (L := launchW) hs
    (launch2_valid ⟨by decide, by decide, by decide, by decide, by decide, by decide, by decide⟩)
    (by decide) rfl (by decide) hk (by decide) h hu hT (by decide) pred108 hv⟩

/-- `wit_lt_ret` without `runW`, the `ret`, the frame at the guard and its statement. -/
theorem vadd1024_wit_lt : ∃ g cs w t' m', startW = .ok (g, cs) ∧
    FrameSteps (cs 0) (Grid.thread g 0) g.mem w t' m' ∧ 108 ∈ w.tail ∧
    (launchW.env 0).sreg .ctaid .x * 2 ^ 10 + (launchW.env 0).sreg .tid .x % 128 + 128 * 0 < 1 ∧
      ∃ t₂ m₂ t₃ m₃ w₀ w' t₁ m₁ f₁, Steps (cs 0) (Grid.thread g 0) g.mem t₂ m₂ ∧
        step (cs 0) t₂ m₂ = .ok (.next t₃ m₃) ∧ w = w₀ ++ 6 :: 108 :: w' ∧
        FrameSteps (cs 0) t₃ m₃ (w₀ ++ [6, 108]) t₁ m₁ ∧ t₁.frames = [f₁] ∧ f₁.label = 108 ∧
        f₁.pc = phiCount vadd1024.fn_0 108 ∧ FrameSteps (cs 0) t₁ m₁ (108 :: w') t' m' :=
  let ⟨g, cs, w, t', m', hs, h, hv, _, _, hlt, t₂, m₂, _, t₃, m₃, w₀, w', t₁, m₁, f₁, hS, _, _, _,
    _, _, r⟩ := wit_lt_ret
  ⟨g, cs, w, t', m', hs, h, hv, hlt, t₂, m₂, t₃, m₃, w₀, w', t₁, m₁, f₁, hS, r⟩

open MojoProof.Sem MojoProof.Sym in
-- `vadd1024_cond_bool`'s premises at thread 0's run of `wit_run_ret`: at its end each of
-- `%20` to `%27` holds a 1-bit word
example : ∃ g cs w t' m', startW = .ok (g, cs) ∧
    FrameSteps (cs 0) (Grid.thread g 0) g.mem w t' m' ∧ ∀ j < 8, ∃ f', t'.frames = [f'] ∧
      ∃ x : BitVec 1, f'.regs (20 + j) = some (.bits 1 x) := by
  obtain ⟨g, cs, w, t', m', hs, hk, h, hv, -⟩ := wit_run_ret
  obtain ⟨f, hf, hfn, hl, hp, h3⟩ :=
    vadd1024_start hs hk (v := .bits 32 (BitVec.ofNat 32 1)) rfl
  obtain ⟨hP, -, hc, -⟩ := Grid.start_ctx hs 0
  obtain ⟨f', hf', -⟩ := steps_trace h hf
  exact ⟨g, cs, w, t', m', hs, h, fun j hj => ⟨f', hf', (vadd1024_cond_bool (L := launchW)
    (launch2_valid ⟨by decide, by decide, by decide, by decide, by decide, by decide, by decide⟩)
    hc hP (by decide) hj h hf hf' hfn hl hp (fun e => by rw [e] at hv; cases hv) h3).1⟩⟩

/-- **Thread 1 skips block 108**: at `launchW`, `argsW` and `memW`, the start succeeds with grid
`g` and contexts `cs`, and thread 1's run of one frame from its start on `g.mem` is
`FrameSteps (cs 1) (Grid.thread g 1) g.mem w t' m'` for some `w` of 25 labels without 108, the
run `runW 1` gives, which ends at a `ret` (`AtRet t'`) (`decide +kernel` on `runW 1`,
`runW_ret`): its offset 1 is not below `n = 1`. -/
theorem wit_skip_ret : ∃ g cs w t' m', startW = .ok (g, cs) ∧
    FrameSteps (cs 1) (Grid.thread g 1) g.mem w t' m' ∧ 108 ∉ w ∧ runW 1 = some (w, t', m') ∧
    AtRet t' ∧ w.length = 25 := by
  have h : (runW 1).any (fun r => !r.1.contains 108 && r.1.length == 25) = true := by
    decide +kernel
  cases hr : runW 1 with
  | none => rw [hr] at h; cases h
  | some r =>
    obtain ⟨w, t', m'⟩ := r
    rw [hr] at h
    obtain ⟨g, cs, hs, -, hS, hR⟩ := runW_ret hr
    simp only [Option.any_some, Bool.and_eq_true] at h
    exact ⟨g, cs, w, t', m', hs, hS, by simpa using h.1, rfl, hR, by simpa using h.2⟩

/-- `wit_skip_ret` without `runW`, the `ret` and the length, which the run of no step
(`FrameSteps.refl`, `w = [6]`) meets. -/
theorem vadd1024_wit_skip : ∃ g cs w t' m', startW = .ok (g, cs) ∧
    FrameSteps (cs 1) (Grid.thread g 1) g.mem w t' m' ∧ 108 ∉ w :=
  let ⟨g, cs, w, t', m', hs, hS, hw, _⟩ := wit_skip_ret; ⟨g, cs, w, t', m', hs, hS, hw⟩

-- the run of no step from thread 0's start (`FrameSteps.refl`, `w = [6]`) does not meet
-- `wit_skip_ret`'s conclusion at thread 0: `runW 0` gives 28 labels, and the start is at no
-- `ret` (the entry block's first statement)
example : ∀ g cs, startW = .ok (g, cs) → 0 < g.threads.size →
    runW 0 ≠ some ([6], Grid.thread g 0, g.mem) ∧ ¬ AtRet (Grid.thread g 0) := by
  intro g cs hs hk
  obtain ⟨f, hf, hfn, hl, hp, -⟩ := vadd1024_start hs hk (v := .bits 32 (BitVec.ofNat 32 1)) rfl
  refine ⟨fun hr => ?_, ?_⟩
  · have h : (runW 0).map (·.1.length) = some 28 := by decide +kernel
    rw [hr] at h
    cases h
  · rintro ⟨f', rest, b, rv, hf', hb, hpc, -⟩
    obtain ⟨rfl, -⟩ := List.cons.inj (hf.symm.trans hf')
    have h6 : (vadd1024.fn_0.blocks.find? (·.label == 6)).any (0 < ·.stmts.size) = true := by
      decide +kernel
    rw [hfn, hl] at hb
    rw [hb] at h6
    simp only [Option.any_some, decide_eq_true_eq] at h6
    omega

end MojoProofTest.DagWitness
