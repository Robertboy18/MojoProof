import MojoProof.Sym.TraceRun
import MojoProofTest.SymLoop

/-!
# A frame's trace along the counting loop's run, at two trip counts

`steps_trace` (MojoProof/Sym/TraceRun.lean) on `cnt`, the counting loop of
MojoProofTest/SymLoop.lean (`for i in [0, n): p[i] = i`: the entry `0` with its `br` to the
header `1`, whose conditional branch goes to the body `2` or the exit `3`, and the body's `br`
back to the header), in its context `ctxC` on the memory `outC` from the frame `frameC n` at the
entry, whose trace is empty:

* `trace_of_run`: for every context, fuel, frame with an empty trace and memory, a run of
  `frameSteps?` from the frame alone along the blocks `w` ends at one frame whose trace is
  `pathDec` of `w` (`steps_trace` with `frameSteps?_sound`).
* `cnt_trace2`: at `n = 2` the run to the `ret` takes the blocks `0, 1, 2, 1, 2, 1, 3`, by
  evaluation, and its last frame's trace is the header's three decisions, newest first,
  `(1, 3), (1, 2), (1, 2)` (the `br`s decide nothing), by `trace_of_run`; the trace the evaluator
  leaves in that frame is the same (`#guard`).
* `cnt_trace1`: at `n = 1` the blocks `0, 1, 2, 1, 3` and the trace `(1, 3), (1, 2)`, one decision
  fewer: the traces of the two trip counts differ.

Each covers this one function at the trip counts, context, memory and frame named.
-/

namespace MojoProofTest.TraceRun

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.SymLoop

/-- **A frame's trace from a run of `frameSteps?`**: for every context `c`, fuel, frame `f` with
an empty trace, memory `m`, labels `w` and decisions `tr`, if `frameSteps?` from the thread of
`f` alone at step 0 takes the blocks `w`, and `pathDec f.fn w = tr`, then it ends at a thread of
one frame whose trace is `tr` (`steps_trace`, `frameSteps?_sound`). -/
theorem trace_of_run {c : Ctx} {fuel : Nat} {f : Frame} {m : Mem} {w : List Nat}
    {tr : List (Nat × Nat)} (h : (frameSteps? c fuel ⟨[f], 0⟩ m).map (·.1) = some w)
    (hd : pathDec f.fn w = tr) (h0 : f.trace = []) :
    ∃ t' m' f', frameSteps? c fuel ⟨[f], 0⟩ m = some (w, t', m') ∧ t'.frames = [f'] ∧
      f'.trace = tr := by
  cases hr : frameSteps? c fuel ⟨[f], 0⟩ m with
  | none => rw [hr] at h; cases h
  | some r =>
    obtain ⟨w', t', m'⟩ := r
    rw [hr] at h
    obtain rfl : w' = w := Option.some.inj h
    obtain ⟨f', h', -, -, -, htr⟩ := steps_trace (frameSteps?_sound hr) (f := f) (rest := []) rfl
    exact ⟨t', m', f', rfl, h', by rw [htr, hd, h0, List.append_nil]⟩

/-- **The counting loop's trace at two rounds**: from `frameC 2` on `outC` in `ctxC`, the frame's
run to its `ret` takes the blocks `0, 1, 2, 1, 2, 1, 3` and ends at one frame whose trace is
`(1, 3), (1, 2), (1, 2)`: the header's exit, then its two entries of the body, newest first. -/
theorem cnt_trace2 : ∃ t' m' f',
    frameSteps? ctxC 20 ⟨[frameC 2], 0⟩ outC.1 = some ([0, 1, 2, 1, 2, 1, 3], t', m') ∧
      t'.frames = [f'] ∧ f'.trace = [(1, 3), (1, 2), (1, 2)] :=
  trace_of_run (by decide +kernel) (by decide +kernel) rfl

-- the trace the evaluator leaves in the run's last frame is the one `cnt_trace2` proves
#guard ((frameSteps? ctxC 20 ⟨[frameC 2], 0⟩ outC.1).bind fun (_, t, _) =>
  t.frames.head?.map (·.trace)) == some [(1, 3), (1, 2), (1, 2)]

/-- **The counting loop's trace at one round**: from `frameC 1`, the run takes the blocks
`0, 1, 2, 1, 3` and ends at one frame whose trace is `(1, 3), (1, 2)`, one decision fewer than
`cnt_trace2`'s. -/
theorem cnt_trace1 : ∃ t' m' f',
    frameSteps? ctxC 20 ⟨[frameC 1], 0⟩ outC.1 = some ([0, 1, 2, 1, 3], t', m') ∧
      t'.frames = [f'] ∧ f'.trace = [(1, 3), (1, 2)] :=
  trace_of_run (by decide +kernel) (by decide +kernel) rfl

end MojoProofTest.TraceRun
