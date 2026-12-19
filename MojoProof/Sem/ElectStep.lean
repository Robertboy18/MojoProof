import MojoProof.Sem.ObjGrid
import MojoProof.Sem.Confluence

/-!
# The promises of `llvm.nvvm.elect.sync`'s declaration, kept by its step (B8821)

LLVM declares `llvm.nvvm.elect.sync` with the function attributes `nosync` and `willreturn`
(IntrinsicsNVVM.td; seen at tests/foot/bulk_g2s.nvptx.ll). The call check (`Func.check`,
MojoProof/Sem/Thread.lean) reads each as a promise the semantics keeps (`Intrinsic.keeps`), by one
fact each about the step that completes the call, `OGrid.fire` at a thread waiting at it (the
thread's own step at the call only stops it, `Step.wait`):

* `OGrid.fire_elect_resume` (`willreturn`, LangRef: "a call of this function will either exhibit
  undefined behavior or comes back and continues execution at a point in the existing call stack
  that includes the current invocation"): **a completed `elect.sync` resumes waiting threads at
  their calls and changes nothing else**, for every launch, contexts, choice of the elected lane,
  state and thread waiting at `elect.sync` with one operand: the state after it is the state's
  grid with the statuses `resumeAll` gives, at some lanes and results, the waiting thread among
  them (`OGrid.mem_elected`), and the same objects. A call that does not
  complete is a refusal (unsupported: a partial mask, a lane that returned or waits elsewhere, a
  chosen lane that does not take part) or waits (`none`), never another meaning.
* `OGrid.fire_elect_mem` (`nosync`, LangRef: "does not communicate (synchronize) with another
  thread through memory or other well-defined means ... convergent operations can involve
  communication that is considered to be not through memory and does not necessarily imply an
  ordering between threads for the purposes of the memory model. Therefore, an operation can be
  both convergent and nosync"): **a completed `elect.sync` changes no memory, logs no event and
  changes no object**, for the same: the memory with its trace (the events the race checks and
  the bridge read) and the objects with their log (`Objs`) are the state's.

Each covers every program, launch, choice and state, not one example.
-/

namespace MojoProof.Sem.OGrid

open MojoProof.LLVM

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- The thread `n` is among the lanes an `elect.sync` of its warp resumes, for every block size,
choice `ld` and reading `f` of the lanes (`OGrid.fire`'s): when `f` takes part `n`'s lane
(`n % size % 32`, from the warp's first thread `n - n % size % 32`), every lane of `lanesOf`
gives a part, all parts are lanes and the chosen lane is one of them. -/
theorem mem_elected {size n ld : Nat} {f : Nat → Except Fault (Option Nat)}
    {parts : List (Option Nat)} {js : List Nat}
    (hjs : parts.mapM id = some js) (hparts : (lanesOf size n).mapM f = .ok parts)
    (hpick : ld ∈ js) (hf : f (n % size % 32) = .ok (some (n % size % 32))) :
    n ∈ js.map (n - n % size % 32 + ·) := by
  have hs : 0 < size := by
    refine Nat.pos_of_ne_zero fun h0 => ?_
    subst h0
    have hl : lanesOf 0 n = [] := by simp [lanesOf]
    rw [hl] at hparts
    simp only [List.mapM_nil, pure, Except.pure, Except.ok.injEq] at hparts
    subst hparts
    simp only [List.mapM_nil, pure, Option.some.injEq] at hjs
    subst hjs
    simp at hpick
  have hj : n % size % 32 ∈ lanesOf size n := by
    simp only [lanesOf, List.mem_filter, List.mem_range, decide_eq_true_eq]
    refine ⟨Nat.mod_lt _ (by omega), ?_⟩
    have := Nat.mod_lt n hs
    have := Nat.mod_le (n % size) 32
    omega
  obtain ⟨b, e, hb⟩ := mapM_ok_mem hparts hj
  rw [hf] at e
  cases e
  obtain ⟨_, e, hy⟩ := mapM_id_mem hb hjs
  cases e
  have := Nat.mod_le (n % size) 32
  have := Nat.mod_le n size
  exact List.mem_map.mpr ⟨_, hy, by omega⟩

/-- **`elect.sync` completes by resuming threads, the caller among them, with nothing else
changed** (`willreturn`), for every launch, contexts, choice of the elected lane, state and thread
`n` waiting at `elect.sync` with one operand: when `OGrid.fire` completes it, the state after it
is `x`'s grid with the statuses `resumeAll` gives at threads `ns` (each waiting thread of `ns`
running again, `Thread.resume`), `n` one of them, and `x`'s objects. -/
theorem fire_elect_resume {x y : OGrid} {n : Nat} {t : Thread} {msk : Val} {fn : Func}
    (hn : x.g.threads[n]? = some (.wait t (.warp .elect) [msk] fn))
    (h : x.fire L c pick n = .ok (some y)) :
    ∃ ns v ts, n ∈ ns ∧ resumeAll (c n).prog.layout x.g.mem x.g.threads ns v = .ok ts ∧
      y = ⟨{ x.g with threads := ts }, x.o⟩ := by
  unfold fire at h
  simp only [hn] at h
  simp only [bind, Except.bind, pure, Except.pure] at h
  repeat' split at h
  all_goals try (cases h; done)
  all_goals try (simp only [throw, throwThe, MonadExceptOf.throw] at *; contradiction)
  simp only [Except.ok.injEq, Option.some.injEq] at h
  subst h
  rename_i hr
  refine ⟨_, _, _, ?_, hr, rfl⟩
  have hb : n - n % volume L.block % 32 + n % volume L.block % 32 = n := by
    have := Nat.mod_le (n % volume L.block) 32
    have := Nat.mod_le n (volume L.block)
    omega
  apply mem_elected
  · assumption
  · assumption
  · assumption
  · simp only [hb, hn, ‹msk.word? = some _›, and_self, ite_true]

/-- **A completed `elect.sync` changes no memory and no object** (`nosync`), for every launch,
contexts, choice of the elected lane, state and thread `n` waiting at `elect.sync` with one
operand: the memory after it, its trace included, and the objects, their log included, are `x`'s
(`fire_elect_resume`). -/
theorem fire_elect_mem {x y : OGrid} {n : Nat} {t : Thread} {msk : Val} {fn : Func}
    (hn : x.g.threads[n]? = some (.wait t (.warp .elect) [msk] fn))
    (h : x.fire L c pick n = .ok (some y)) : y.g.mem = x.g.mem ∧ y.o = x.o := by
  obtain ⟨_, _, _, _, _, rfl⟩ := fire_elect_resume hn h
  exact ⟨rfl, rfl⟩

end MojoProof.Sem.OGrid
