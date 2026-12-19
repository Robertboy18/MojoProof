import MojoProof.Sem.AsyncGrid

/-!
# The promises of the bulk copy's declaration, kept by its steps (B7881)

LLVM declares `llvm.nvvm.cp.async.bulk.global.to.shared.cta` with the function attributes
`nosync`, `willreturn` and `memory(argmem: readwrite)`, its destination parameter `writeonly` and
its source parameter `readonly` (IntrinsicsNVVM.td; seen at tests/foot/bulk_g2s.nvptx.ll). The
call check (`Func.check`, MojoProof/Sem/Thread.lean) reads each as a promise the semantics keeps
(`Intrinsic.keeps`, `Intrinsic.keepsAt`), by facts about the two steps of `AGrid` that run a copy:
the issuing call's own step (`AGrid.advance` at the call: `cpOps` checks the operands and puts
the copy in flight) and the copy's landing, a later step of the async proxy (`AGrid.landBulk`:
the bytes, then the complete-tx on the mbarrier). That the landing is not part of the call is the
trusted reading (TRUST T46); the facts are proved, each for every launch, contexts, state, thread
and index, not one example:

* `AGrid.advance_bulk_args`: **the issuing step is the call's operands put in flight**: when it
  does not fault, the call's operand values (`callVals`) are a destination pointer, an mbarrier
  operand, a source pointer and a size, and the step's state is `AGrid.pass` with the thread past
  its call and one new copy in flight of exactly those pointers, that size and the object at the
  mbarrier operand (`mbarAt`).
* `AGrid.advance_bulk_resume` (`willreturn`, LangRef: "a call of this function will either exhibit
  undefined behavior or comes back and continues execution at a point in the existing call stack
  that includes the current invocation"): **the issuing step never waits**: it faults or gives a
  state, in which the thread runs again past its call (`Thread.resume`).
* `AGrid.advance_bulk_mem` (`nosync`, LangRef: "This function attribute indicates that the function
  does not communicate (synchronize) with another thread through memory or other well-defined
  means"): **the issuing step changes no memory, logs no event and changes no object**: its memory,
  trace included, and its objects, the mbarriers and their log included, are the state's. The
  complete-tx, which "has .release semantics at the .cluster scope" (PTX ISA 9.5 section
  9.7.10.28.4.1), is the landing's.
* `AGrid.landBulk_mem` (`memory(argmem: readwrite)`, LangRef: "This attribute specifies the
  possible memory effects of the call-site or function ... argmem: This refers to accesses that
  are based on pointer arguments to the function", and the parameter attributes `writeonly`,
  "the function does not read through this pointer argument", and `readonly`, "the function does
  not write through this pointer argument"): **a landing reads only its source and writes only its
  destination and the object at its mbarrier**: its memory is the state's with one read access
  logged at the copy's source, the source block's bytes written into the destination's block at
  the destination's offset (`Mem.set` of that block alone, `Block.put`), and one write access logged
  at the destination; its objects are the state's after the complete-tx on the copy's object; the
  threads are unchanged. With `advance_bulk_args` the copy's pointers and object are the call's
  arguments.

`Mem.write_ok`, the converse of `Mem.write_of_check`, serves the last: a write that succeeds is its
check's block and offset, a writable block, and that block alone set.
-/

namespace MojoProof.Sem

/-- A write that succeeds is `Mem.check`'s block and offset, a writable block, and that block
alone set to the bytes put at the offset (the converse of `Mem.write_of_check`), for every
layout, memory, thread, space, pointer, bytes and alignment. -/
theorem Mem.write_ok {l : Layout} {m m' : Mem} {w : Who} {a : Nat} {p : Ptr} {bs : List MemByte}
    {al : Option Nat} (h : m.write l w a p bs al = .ok m') :
    ∃ blk o, m.check l w a p bs.length al = .ok (blk, o) ∧ blk.readOnly = false ∧
      m' = m.set p.block (blk.put o bs) := by
  unfold Mem.write at h
  simp only [bind, Except.bind, pure, Except.pure] at h
  split at h
  · cases h
  · rename_i v hc
    split at h
    · cases h
    · rename_i hr
      cases h
      exact ⟨v.1, v.2, hc, by simpa using hr, rfl⟩

end MojoProof.Sem

namespace MojoProof.Sem.AGrid

open MojoProof.LLVM

variable {L : Launch} {c : Nat → Ctx}

/-- **The bulk copy's issuing step puts the call's operands in flight**, for every launch,
contexts, state and thread `n` at a call of the bulk copy to `.shared::cta` (`cpAt`): when
`advance` does not fault, the call's operand values are a destination pointer `d`, an mbarrier
operand `mb`, a source pointer `q`, a size `zv` whose word is `sz` and six more, `mb` is the
object at shared address `a` (`mbarAt`), and the state after it is `y.pass` with the thread's
numbered copies unchanged, no `cp.async` job and the one copy `⟨d, q, sz, n / volume L.block, a⟩`
in flight. -/
theorem advance_bulk_args {y : AGrid} {z : Option AGrid} {n : Nat} {t : Thread} {f : Frame}
    {tvs : List TValue} (hc : y.cpAt c n = some (t, f, .intr (.bulk .toShared) tvs))
    (h : y.advance L c n = .ok z) :
    ∃ d mb q zv vs a sz, callVals c y.og.g.mem n t f = .ok (.ptr d :: mb :: .ptr q :: zv :: vs) ∧
      zv.word? = some sz ∧ mbarAt (c n).prog.layout y.og.g.mem (c n).who mb = .ok a ∧
      z = some (y.pass n t (y.cp n) [] [⟨d, q, sz, n / volume L.block, a⟩]) := by
  unfold advance at h
  rw [hc] at h
  dsimp only at h
  cases ho : cpOps L c y.og.g.mem n t f (.intr (.bulk .toShared) tvs) with
  | error e => rw [ho] at h; cases h
  | ok r =>
    rw [ho] at h
    unfold cpOps at ho
    cases hv : callVals c y.og.g.mem n t f with
    | error e => rw [hv] at ho; cases ho
    | ok vs =>
      rw [hv] at ho
      dsimp only [bind, Except.bind] at ho
      repeat' split at ho
      all_goals first
        | (cases ‹Intrinsic.bulk Bulk.toShared = _›; done)
        | (cases ho; done)
        | (cases ho
           exact ⟨_, _, _, _, _, _, _, rfl, ‹_›, ‹_›, (Except.ok.inj h).symm⟩)

/-- **The bulk copy's issuing step never waits and resumes its thread** (`willreturn`), for every
launch, contexts, state and thread `n` at a call of the bulk copy to `.shared::cta`: when
`advance` does not fault it gives a state, `y.pass` with one copy `b` in flight, whose thread `n`
runs again past its call. -/
theorem advance_bulk_resume {y : AGrid} {z : Option AGrid} {n : Nat} {t : Thread} {f : Frame}
    {tvs : List TValue} (hc : y.cpAt c n = some (t, f, .intr (.bulk .toShared) tvs))
    (h : y.advance L c n = .ok z) :
    ∃ b, z = some (y.pass n t (y.cp n) [] [b]) ∧
      (y.pass n t (y.cp n) [] [b]).og.g.threads = y.og.g.threads.set! n (.run (t.resume none)) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, rfl⟩ := advance_bulk_args hc h
  exact ⟨_, rfl, rfl⟩

/-- **The bulk copy's issuing step changes no memory and no object** (`nosync`), for every launch,
contexts, state and thread `n` at a call of the bulk copy to `.shared::cta`: the state after it has
the memory of `y`, its trace included, and the objects of `y`, their log included. -/
theorem advance_bulk_mem {y : AGrid} {z : Option AGrid} {n : Nat} {t : Thread} {f : Frame}
    {tvs : List TValue} (hc : y.cpAt c n = some (t, f, .intr (.bulk .toShared) tvs))
    (h : y.advance L c n = .ok z) :
    ∃ z', z = some z' ∧ z'.og.g.mem = y.og.g.mem ∧ z'.og.o = y.og.o := by
  obtain ⟨_, rfl, _⟩ := advance_bulk_resume hc h
  exact ⟨_, rfl, rfl, rfl⟩

/-- **A bulk landing reads only its source and writes only its destination and its object**
(`memory(argmem: readwrite)`, `writeonly`, `readonly`), for every contexts, state, thread `n` and
index `i`: when `landBulk` gives a state `z`, the copy `b` at index `i` of `n`'s copies in flight
is read at its source in space 1 (`Mem.check` gives block `blk` and offset `o`), the destination's
check in space 3 gives block `B` and offset `o'` with `B` writable, `z`'s memory is `y`'s with a
read of `b.size` bytes at `b.src` logged, block `b.dst.block` alone set to `B` with `blk`'s
`b.size` bytes from `o` put at `o'`, and a write of `b.size` bytes at `b.dst` logged; `z`'s objects
are `y`'s after the complete-tx of `b.size` bytes on the object at `(b.cta, b.mbar)`; `z`'s
threads are `y`'s and `b` is no longer in flight. -/
theorem landBulk_mem {y z : AGrid} {n i : Nat} (h : y.landBulk c n i = .ok (some z)) :
    ∃ b, (y.bulk n)[i]? = some b ∧ ∃ blk o B o' ob ph,
      y.og.g.mem.check (c n).prog.layout (c n).who 1 b.src b.size none = .ok (blk, o) ∧
      (y.og.g.mem.log (.access ⟨(c n).who, b.src, b.size, false, none, false⟩)).check
        (c n).prog.layout (c n).who 3 b.dst (blk.read o b.size).length none = .ok (B, o') ∧
      B.readOnly = false ∧
      y.og.o.mbarOp b.cta b.mbar (.completeTx b.size) = .ok (ob, ph) ∧
      z.og.g.mem = (((y.og.g.mem.log (.access ⟨(c n).who, b.src, b.size, false, none, false⟩)).set
        b.dst.block (B.put o' (blk.read o b.size))).log
          (.access ⟨(c n).who, b.dst, b.size, true, none, false⟩)) ∧
      z.og.o = ob ∧ z.og.g.threads = y.og.g.threads ∧
      z.bulk = fun m => if m = n then (y.bulk n).eraseIdx i else y.bulk m := by
  unfold landBulk at h
  cases hb : (y.bulk n)[i]? with
  | none => rw [hb] at h; cases h
  | some b =>
    rw [hb] at h
    dsimp only at h
    cases hm : y.bulkMem c n b with
    | error e => rw [hm] at h; cases h
    | ok og =>
      rw [hm] at h
      have hz := (Option.some.inj (Except.ok.inj h)).symm
      subst hz
      unfold bulkMem at hm
      dsimp only [bind, Except.bind, pure, Except.pure] at hm
      split at hm
      · cases hm
      rename_i v hc
      split at hm
      · cases hm
      rename_i m hw
      split at hm
      · cases hm
      rename_i v' hmb
      cases hm
      obtain ⟨B, o', hc', hr, rfl⟩ := Mem.write_ok hw
      exact ⟨b, rfl, v.1, v.2, B, o', v'.1, v'.2, hc, hc', hr, hmb, rfl, rfl, rfl, rfl⟩

end MojoProof.Sem.AGrid
