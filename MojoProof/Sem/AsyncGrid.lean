import MojoProof.Sem.ObjGrid
import MojoProof.Sem.AsyncJobs

/-!
# AsyncGrid: the grid with its objects and its threads' `cp.async` copies

`OGrid` (MojoProof/Sem/ObjGrid.lean) runs the synchronization objects but no copy: `Grid.advance`
refuses the inline-assembly `cp.async` forms and runs cp.async.commit_group,
cp.async.wait_group and cp.async.wait_all as no-ops. An `AGrid` is an `OGrid` with each
thread's copies as job-numbered asynchronous state (`NAsync`, MojoProof/Sem/AsyncJobs.lean), the
pointers of each job, each thread's `cp.async.mbarrier.arrive`s whose arrive-on has not
happened, and each thread's bulk copies in flight. The steps (`AGrid.Step`):

* `AGrid.advance`: a running thread at a `cp.async` copy (`AsmCall.cpAsyncCg`,
  `AsmCall.cpAsyncCgSrc`: `cp.async.cg.shared.global [dst], [src], 16{, src-size}`, PTX ISA 9.5
  section 9.7.10.28.3.1) issues the next job, after the checks below; at
  cp.async.commit_group (section 9.7.10.28.3.2) it commits; at `cp.async.wait_group N`
  (9.7.10.28.3.3) it passes once every group but the `N` most recent has landed, and otherwise
  takes no step; cp.async.wait_all is a commit then `wait_group 0` (section 9.7.10.28.3.3 makes
  it equivalent to `cp.async.commit_group; cp.async.wait_group 0;`). Each is the `NStep` of its
  operation (`NAsync.apply`). At `llvm.nvvm.cp.async.bulk.global.to.shared.cta`
  (`cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes [dstMem], [srcMem], size,
  [mbar]`, section 9.7.10.28.4.1) it issues a bulk copy (`BulkJob`), after the checks below.
  The intrinsic calls first pass the checks `Thread.exec` makes of a call before its intrinsic
  (`callVals`). Every other step is `OGrid.advance`'s.
* `AGrid.land`: job `j` of thread `n` lands (`NAsync.landJob`, an `NStep` landing), at any step
  after its issue: its `src-size` bytes are read from the global source and written, followed by
  zeros up to the copy's size, to the shared destination ("remaining bytes in destination dst are
  filled with zeros"), both logged in the memory's trace as accesses of thread `n`. Then every pending
  `cp.async.mbarrier.arrive` of the thread whose prior jobs have all landed makes its arrive-on.
* `AGrid.landBulk`: a bulk copy of thread `n` lands, at any step after its issue: its `size`
  bytes are read from the source and written to the destination, both logged as accesses of
  thread `n`, then the complete-tx of `size` bytes is made on its object
  (`MbarState.MbarOp.completeTx`: "The complete-tx operation, with completeCount argument equal
  to amount of data copied in bytes, will be performed on the mbarrier object specified by the
  operand mbar").
* `AGrid.fire`: `cp.async.mbarrier.arrive{.noinc}.shared.b64 [addr]` (section 9.7.15.16.18:
  "Causes an arrive-on operation to be triggered by the system on the mbarrier object upon the
  completion of all prior cp.async operations initiated by the executing thread") makes its issue
  (`MbarState.MbarOp.cpIssue`: without `.noinc` the pending count is incremented by 1) and
  resumes the thread; its arrive-on of 1 is made then if the thread has no job in flight, and
  otherwise at the landing of the last of its jobs in flight at the issue. Every other collective
  is `OGrid.fire`'s (which refuses `cp.async.mbarrier.arrive`).

Checks at a copy's issue (this library's reading, docs/TRUST.md, T40): the destination is a
32-bit shared address (`"r"`) of `size` bytes inside a live block of address space 3 that admits
the thread (`sharedAt`; outside every such block is undefined behavior); the source is a global
pointer to `src-size` bytes the thread may read (`Mem.check`); `src-size` is at most the copy's
size ("Specifying src-size larger than cp-size results in undefined behavior"); both addresses
are multiples of the copy's size (refused otherwise, where section 6.4.1 makes a misaligned
address undefined behavior: stricter, never weaker). The bytes are read at the landing. At a
bulk copy's issue: `size` a multiple of 16 ("If the value is not a multiple of 16, then the
behavior is undefined"), the destination `size` bytes of the thread's shared memory and the
source `size` bytes of global memory the thread may access, each aligned to 16 ("The addresses
dstMem and srcMem must be aligned to 16 bytes"; `Mem.check`), the object an mbarrier operand of
the thread's CTA (`mbarAt`), and `.ignore_oob` unset (refused otherwise).

Proved, for every launch, contexts, choice and states: `AGrid.Step.jobs` (every step changes each
thread's numbered copies by a valid recorded run, `NRun`), so `AGrid.reach_jobs`: from
`AGrid.init` of every `OGrid`, each thread's copies in every reachable state are those of a
valid recorded run from `NAsync.init`, whose operations are a run of `Async.Run` from
`Async.init` (`NRun.abs`; the copies issued in order, every completion choice); and
`AGrid.run_reach` (every state the evaluator `AGrid.run` returns is reachable by steps). The
evaluator lands jobs only when no thread steps and no collective completes, oldest job first.

Limits: of the bulk copies only the one to `.shared::cta` (no multicast, no `.shared::cluster`
destination, no tensor copy, no store to global, no bulk async-group), and at a declaration whose
parameters carry `writeonly` or `readonly`, as LLVM writes it, `Func.check` refuses the call (as
`Thread.exec` does); no `cp.async.ca` form (the importer recognizes the `.cg` forms only), and the copies' accesses are
logged at the landing as the thread's, which the race check orders after the thread's earlier
accesses (stricter than PTX for a copy that overlaps a later access of the thread, never weaker
for one that a wait orders).
-/

namespace MojoProof.Sem

open LLVM

namespace NAsync

/-- Operation `o` of `Async`'s, on numbered state `s`: `none` for a `wait_group` the groups do not
yet allow. -/
def apply (s : NAsync) : AsyncOp → Option NAsync
  | .copy c => some { s with issued := s.issued ++ [c], pending := s.pending ++ [s.issued.length] }
  | .commit => some { s with pending := [], groups := s.groups ++ [s.pending] }
  | .wait n =>
    if ∀ g ∈ s.groups.take (s.groups.length - n), g = [] then
      some { s with groups := s.groups.drop (s.groups.length - n) }
    else none

/-- Operations `os` in order. -/
def applyAll : NAsync → List AsyncOp → Option NAsync
  | s, [] => some s
  | s, o :: os => (s.apply o).bind (applyAll · os)

/-- Groups `gs` with job `k` removed from the first group that holds it. -/
def eraseIn (k : Nat) : List (List Nat) → Option (List (List Nat))
  | [] => none
  | g :: gs => if k ∈ g then some (g.erase k :: gs) else (eraseIn k gs).map (g :: ·)

/-- Job `k` of `s` lands: from the pending jobs, else from the first group that holds it; `none`
when it is in neither. -/
def landJob (s : NAsync) (k : Nat) : Option NAsync :=
  if k ∈ s.pending then some ⟨s.issued, s.pending.erase k, s.groups, s.landed ++ [k]⟩
  else (eraseIn k s.groups).map fun gs => ⟨s.issued, s.pending, gs, s.landed ++ [k]⟩

/-- A removal from groups `gs` takes job `k` out of one group, for every groups and job. -/
theorem eraseIn_some {k : Nat} :
    ∀ {gs gs' : List (List Nat)}, eraseIn k gs = some gs' →
      ∃ a p q hs, gs = a ++ (p ++ k :: q) :: hs ∧ gs' = a ++ (p ++ q) :: hs
  | [], _, h => by simp [eraseIn] at h
  | g :: gs, gs', h => by
    unfold eraseIn at h
    split at h
    · rename_i hk
      cases h
      obtain ⟨p, q, -, rfl, he⟩ := List.exists_erase_eq hk
      exact ⟨[], p, q, gs, rfl, by rw [he]; rfl⟩
    · obtain ⟨r, hr, rfl⟩ := Option.map_eq_some_iff.mp h
      obtain ⟨a, p, q, hs, rfl, rfl⟩ := eraseIn_some hr
      exact ⟨g :: a, p, q, hs, rfl, rfl⟩

/-- **An operation applied is a numbered step**, for every state and operation. -/
theorem apply_step {s t : NAsync} {o : AsyncOp} (h : s.apply o = some t) : NStep s (.op o) t := by
  cases o with
  | copy c => cases h; exact .copy _ c
  | commit => cases h; exact .commit _
  | wait n =>
    simp only [apply] at h
    split at h
    · rename_i hw; cases h; exact .wait _ n hw
    · cases h

/-- **A landing is a numbered step**, for every state and job. -/
theorem landJob_step {s t : NAsync} {k : Nat} (h : s.landJob k = some t) : NStep s (.land k) t := by
  obtain ⟨I, P, G, D⟩ := s
  unfold landJob at h
  split at h
  · rename_i hk
    cases h
    obtain ⟨u, v, -, rfl, he⟩ := List.exists_erase_eq hk
    simp only at he ⊢
    rw [he]
    exact .landPending _ _ _ _ _ _
  · obtain ⟨gs, hg, rfl⟩ := Option.map_eq_some_iff.mp h
    obtain ⟨a, p, q, hs, rfl, rfl⟩ := eraseIn_some hg
    exact .landGroup _ _ _ _ _ _ _ _

end NAsync

/-- **Valid recorded runs compose**, for every states and labels. -/
theorem NRun.trans {s t u : NAsync} {ls ls' : List ALbl} (h : NRun s ls t) (h' : NRun t ls' u) :
    NRun s (ls ++ ls') u := by
  induction h' with
  | nil => simpa using h
  | snoc _ hst ih => rw [← List.append_assoc]; exact .snoc ih hst

namespace NAsync

/-- **Operations applied are a valid recorded run**, for every state and operations. -/
theorem applyAll_run : ∀ {s t : NAsync} {os : List AsyncOp}, s.applyAll os = some t →
    NRun s (os.map .op) t
  | s, t, [], h => by cases h; exact .nil
  | s, t, o :: os, h => by
    obtain ⟨u, hu, ht⟩ := Option.bind_eq_some_iff.mp h
    have := (NRun.nil.snoc (apply_step hu)).trans (applyAll_run ht)
    simpa using this

end NAsync

/-- A `cp.async.mbarrier.arrive` whose arrive-on has not happened: the CTA and shared address of
its mbarrier object, and the thread's jobs in flight at its issue. -/
structure CpArr where
  /-- Builds a pending arrive from its object and jobs. -/
  mk ::
  /-- The CTA of the object. -/
  cta : Nat
  /-- The shared address of the object. -/
  addr : Nat
  /-- The jobs whose landing the arrive-on waits for. -/
  jobs : List Nat
  deriving DecidableEq, Repr

/-- A bulk copy in flight that completes on an mbarrier object: its destination and source
pointers, its size, and the CTA and shared address of the object. -/
structure BulkJob where
  /-- Builds a bulk copy from its pointers, size and object. -/
  mk ::
  /-- The shared destination. -/
  dst : Ptr
  /-- The global source. -/
  src : Ptr
  /-- The number of bytes. -/
  size : Nat
  /-- The CTA of the object. -/
  cta : Nat
  /-- The shared address of the object. -/
  mbar : Nat

/-- An `OGrid` with each thread's `cp.async` copies: the numbered asynchronous state, the
destination and source pointers of each job (job `k` at index `k`), the
`cp.async.mbarrier.arrive`s whose arrive-on has not happened, and the bulk copies in flight. -/
structure AGrid where
  /-- Builds the state from its parts. -/
  mk ::
  /-- The grid and its objects. -/
  og : OGrid
  /-- Each thread's numbered copies. -/
  cp : Nat → NAsync
  /-- Each thread's jobs' destination and source pointers. -/
  ptrs : Nat → List (Ptr × Ptr)
  /-- Each thread's pending `cp.async.mbarrier.arrive`s. -/
  arr : Nat → List CpArr
  /-- Each thread's bulk copies in flight, oldest first. -/
  bulk : Nat → List BulkJob

/-- The call statement thread `t` is at, with its callee's name and operands. -/
def Thread.callAt (t : Thread) : Option (String × List TValue) :=
  match t.frames with
  | f :: _ => do
    let b ← f.fn.blocks.find? (·.label == f.label)
    let st ← b.stmts[f.pc]?
    match st.inst with
    | .call _ _ (.fn g) args => some (g, args.map (·.1))
    | _ => none
  | [] => none

/-- The pointer to the shared address `a` with `n` bytes from it inside a live block of address
space 3 that admits thread `w`: undefined behavior when there is none. -/
def sharedAt (m : Mem) (w : Who) (a n : Nat) : Except Fault Ptr :=
  let ok (i : Nat) : Bool := match m.blocks i with
    | some b => b.space == 3 && b.live && b.owner.admits w && b.addr ≤ a && a + n ≤ b.addr + b.size
    | none => false
  match (List.range m.next).find? ok with
  | some i => match m.blocks i with
    | some b => pure ⟨i, (a : Int) - b.addr⟩
    | none => throw (.ub "cp.async destination outside every shared block")
  | none => throw (.ub "cp.async destination outside every live shared block the thread may \
      access")

/-- A `cp.async` statement: an inline-assembly copy or one of the group intrinsics, with its
operands. -/
inductive CpCall
  /-- An inline-assembly copy. -/
  | asm (a : AsmCall) (tvs : List TValue)
  /-- cp.async.commit_group, `wait_group`, `wait_all`, or the bulk copy to `.shared::cta`. -/
  | intr (i : Intrinsic) (tvs : List TValue)

namespace AGrid

/-- `x` with no copy, no job and no pending arrive. -/
def init (x : OGrid) : AGrid := ⟨x, fun _ => NAsync.init, fun _ => [], fun _ => [], fun _ => []⟩

/-- The `cp.async` statement running thread `n` is at, with the thread and its frame. -/
def cpAt (c : Nat → Ctx) (y : AGrid) (n : Nat) : Option (Thread × Frame × CpCall) :=
  match y.og.g.threads[n]? with
  | some (.run t) => match t.frames with
    | f :: _ => match t.asmAt with
      | some (a, tvs) =>
        if a matches .cpAsyncCg | .cpAsyncCgSrc then some (t, f, .asm a tvs) else none
      | none => match t.callAt with
        | some (g, tvs) =>
          if ((c n).prog.module.funcs.find? (·.name == g)).any (·.blocks.isEmpty) then
            match (c n).prog.intrinsics.lookup g with
            | some i =>
              if i matches .cpAsyncCommit | .cpAsyncWait _ | .bulk .toShared then some (t, f, .intr i tvs)
                        else none
            | none => none
          else none
        | none => none
    | [] => none
  | _ => none

/-- The operands of the call of a declaration thread `n` is at (frame `f`, thread state `t`,
memory `m`), after the checks `Thread.exec` makes of such a call before its intrinsic
(MojoProof/Sem/Thread.lean): `Func.callPreBad`, no fast-math flags, no call-site attribute other
than `noundef`, each parameter's attributes (`withAttrs`) and `Func.check` of the declaration with
its intrinsic; so a call `Grid.advance` refuses at these checks is refused here. -/
def callVals (c : Nat → Ctx) (m : Mem) (n : Nat) (t : Thread) (f : Frame) :
    Except Fault (List Val) :=
  match (f.fn.blocks.find? (·.label == f.label)).bind (·.stmts[f.pc]?) with
  | some { inst := .call fm ret (.fn g) args, .. } => do
    let some fn := (c n).prog.module.funcs.find? (·.name == g)
      | throw (.unsupported s!"call to unknown function @{g}")
    if let some r := fn.callPreBad fm ret args then throw (.unsupported r)
    let vs ← args.mapM fun (tv, _) => evalTV ((c n).scope m f t.k) tv
    unless fm == {} do throw (.unsupported "fast-math flags on a cp.async call")
    unless args.all (·.2.all (· == .flag "noundef")) do
      throw (.unsupported "call-site attribute other than noundef")
    let vs ← ((fn.params.zip vs).zip args).mapM fun ((p, v), (_, as)) =>
      withAttrs (c n).prog.layout m p.ty (p.attrs ++ as) v
    let some i := (c n).prog.intrinsics.lookup g | throw (.unsupported s!"no intrinsic @{g}")
    fn.check (c n).prog.module i
    return vs
  | _ => throw (.unsupported "cp.async group operation not at a call")

/-- The operations of `Async` a `cp.async` statement of thread `n` (at thread state `t`, frame
`f`, memory `m`, launch `L`) is, with the pointers of the job it issues and the bulk copy it
issues: the copy after its checks (the module docstring), a commit, a wait, wait_all's commit and
wait, or the bulk copy after its checks. -/
def cpOps (L : Launch) (c : Nat → Ctx) (m : Mem) (n : Nat) (t : Thread) (f : Frame) :
    CpCall → Except Fault (List AsyncOp × List (Ptr × Ptr) × List BulkJob)
  | .intr i _ => do
    match i, ← callVals c m n t f with
    | .cpAsyncCommit, [] => pure ([.commit], [], [])
    | .cpAsyncWait true, [] => pure ([.commit, .wait 0], [], [])
    | .cpAsyncWait false, [v] =>
      let some k := v.word? | throw (.unsupported "cp.async.wait_group count not defined")
      pure ([.wait k], [], [])
    | .bulk .toShared, [.ptr d, mb, .ptr q, zv, _, _, _, _, oob, _] =>
      let some z := zv.word? | throw (.unsupported "cp.async.bulk size not defined")
      unless oob.word? = some 0 do
        throw (.unsupported "cp.async.bulk with .ignore_oob (this library's)")
      unless z % 16 = 0 do
        throw (.ub "cp.async.bulk size not a multiple of 16 (PTX ISA 9.5 section 9.7.10.28.4.1)")
      let l := (c n).prog.layout
      let w := (c n).who
      let a ← mbarAt l m w mb
      let _ ← m.check l w 3 d z (some 16)
      let _ ← m.check l w 1 q z (some 16)
      pure ([], [], [⟨d, q, z, n / volume L.block, a⟩])
    | _, _ => throw (.unsupported "cp.async operation with ill-typed operands")
  | .asm _ tvs => do
    let vs ← tvs.mapM (evalTV ((c n).scope m f t.k))
    let word (v : Val) : Except Fault Nat := match v.word? with
      | some w => pure w
      | none => throw (.unsupported "cp.async operand not defined")
    let (dv :: .ptr q :: zv :: rest) := vs
      | throw (.unsupported "cp.async with ill-typed operands")
    let d ← word dv
    let z ← word zv
    let sz ← match rest with
      | [] => pure z
      | [v] => word v
      | _ => throw (.unsupported "cp.async with ill-typed operands")
    unless sz ≤ z do
      throw (.ub "cp.async src-size above cp-size (PTX ISA 9.5 section 9.7.10.28.3.1)")
    let l := (c n).prog.layout
    let w := (c n).who
    let p ← sharedAt m w d z
    let a ← m.addr l 1 q
    unless d % z = 0 ∧ a % z = 0 do
      throw (.unsupported "cp.async address not a multiple of cp-size")
    let _ ← m.check l w 1 q sz none
    pure ([.copy ⟨d, a, z, sz⟩], [(p, q)], [])

/-- Thread `n` past its statement (at thread state `t`), with numbered copies `s`, the pointers
`ps` of the job it issued and the bulk copies `bs` it issued, if any. -/
def pass (y : AGrid) (n : Nat) (t : Thread) (s : NAsync) (ps : List (Ptr × Ptr))
    (bs : List BulkJob) : AGrid :=
  { y with og := ⟨{ y.og.g with threads := y.og.g.threads.set! n (.run (t.resume none)) }, y.og.o⟩,
           cp := fun m => if m = n then s else y.cp m,
           ptrs := fun m => if m = n then y.ptrs n ++ ps else y.ptrs m,
           bulk := fun m => if m = n then y.bulk n ++ bs else y.bulk m }

/-- One step of thread `n`: at a `cp.async` statement, its operations (`none` at a wait the
groups do not allow); otherwise `OGrid.advance`. -/
def advance (L : Launch) (c : Nat → Ctx) (y : AGrid) (n : Nat) : Except Fault (Option AGrid) :=
  match y.cpAt c n with
  | none => (y.og.advance L c n).map (Option.map ({ y with og := · }))
  | some (t, f, op) => (cpOps L c y.og.g.mem n t f op).map fun (os, ps, bs) =>
      ((y.cp n).applyAll os).map fun s => y.pass n t s ps bs

/-- The landing of thread `n`'s job `j` with numbered copies `s` after it, in grid and objects:
the copy's bytes read and written (the module docstring), then the arrive-ons of the thread's
pending `cp.async.mbarrier.arrive`s whose jobs `s` has all landed; with the arrives still
pending. -/
def landMem (c : Nat → Ctx) (y : AGrid) (n j : Nat) (s : NAsync) :
    Except Fault (OGrid × List CpArr) := do
  let some (p, q) := (y.ptrs n)[j]? | throw (.unsupported "cp.async job with no pointers")
  let cp := NAsync.jobCopy (y.cp n).issued j
  let l := (c n).prog.layout
  let w := (c n).who
  let m := y.og.g.mem
  let (b, o) ← m.check l w 1 q cp.srcSize none
  let bs := b.read o cp.srcSize ++ List.replicate (cp.size - cp.srcSize) (.byte 0)
  let m₁ ← (m.log (.access ⟨w, q, cp.srcSize, false, none, false⟩)).write l w 3 p bs none
  let m₂ := m₁.log (.access ⟨w, p, bs.length, true, none, false⟩)
  let (now, later) := (y.arr n).partition fun r => r.jobs.all s.landed.contains
  let ob ← now.foldlM (fun (ob : Objs) r => do
      let (o', ph) ← ob.mbarOp r.cta r.addr (.arrive 1)
      pure (o'.note n (.mbar r.cta r.addr) true ph)) y.og.o
  return (⟨{ y.og.g with mem := m₂ }, ob⟩, later)

/-- Thread `n`'s job `j` lands; `none` when it is not in flight. -/
def land (c : Nat → Ctx) (y : AGrid) (n j : Nat) : Except Fault (Option AGrid) :=
  match (y.cp n).landJob j with
  | none => pure none
  | some s => (y.landMem c n j s).map fun (og, later) =>
      some { y with og := og, cp := fun m => if m = n then s else y.cp m,
                    arr := fun m => if m = n then later else y.arr m }

/-- The landing of bulk copy `b` of thread `n`, in grid and objects: its `size` bytes read from
the source and written to the destination, both logged as accesses of thread `n`, then the
complete-tx of its size on its object ("The complete-tx operation, with completeCount argument
equal to amount of data copied in bytes, will be performed on the mbarrier object specified by
the operand mbar", PTX ISA 9.5 section 9.7.10.28.4.1). -/
def bulkMem (c : Nat → Ctx) (y : AGrid) (n : Nat) (b : BulkJob) : Except Fault OGrid := do
  let l := (c n).prog.layout
  let w := (c n).who
  let m := y.og.g.mem
  let (blk, o) ← m.check l w 1 b.src b.size none
  let m₁ ← (m.log (.access ⟨w, b.src, b.size, false, none, false⟩)).write l w 3 b.dst
    (blk.read o b.size) none
  let m₂ := m₁.log (.access ⟨w, b.dst, b.size, true, none, false⟩)
  let (ob, _) ← y.og.o.mbarOp b.cta b.mbar (.completeTx b.size)
  return ⟨{ y.og.g with mem := m₂ }, ob⟩

/-- Thread `n`'s bulk copy at index `i` of those in flight lands; `none` when there is none. -/
def landBulk (c : Nat → Ctx) (y : AGrid) (n i : Nat) : Except Fault (Option AGrid) :=
  match (y.bulk n)[i]? with
  | none => pure none
  | some b => (y.bulkMem c n b).map fun og =>
      some { y with og := og, bulk := fun m => if m = n then (y.bulk n).eraseIdx i else y.bulk m }

/-- The completion of the collective call thread `n` waits at, in grid, objects and pending
arrives: `cp.async.mbarrier.arrive` here (the module docstring), every other one
`OGrid.fire`'s. -/
def fireOA (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) (y : AGrid) (n : Nat) :
    Except Fault (Option (OGrid × (Nat → List CpArr))) :=
  let other := (y.og.fire L c pick n).map (Option.map (·, y.arr))
  match y.og.g.threads[n]? with
  | some (.wait t (.mbarrier mb) [p] _) =>
    if mb matches .cpArrive | .cpArriveNoinc then do
      let g := y.og.g
      let k := n / volume L.block
      let a ← mbarAt (c n).prog.layout g.mem (c n).who p
      let (o₁, _) ← y.og.o.mbarOp k a (.cpIssue (mb matches .cpArriveNoinc))
      let s := y.cp n
      let js := s.pending ++ s.groups.flatten
      let g' := { g with threads := g.threads.set! n (.run (t.resume none)) }
      if js = [] then
        let (o₂, ph) ← o₁.mbarOp k a (.arrive 1)
        return some (⟨g', o₂.note n (.mbar k a) true ph⟩, y.arr)
      else
        return some (⟨g', o₁⟩, fun m => if m = n then y.arr n ++ [⟨k, a, js⟩] else y.arr m)
    else other
  | _ => other

/-- `fireOA` with the copies kept. -/
def fire (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) (y : AGrid) (n : Nat) :
    Except Fault (Option AGrid) :=
  (y.fireOA L c pick n).map (Option.map fun r => { y with og := r.1, arr := r.2 })

/-- One step, for launch `L`, contexts `c` and the choice `pick` of the elected lane: a thread's
step, the completion of a collective call, the landing of a thread's job or of one of its bulk
copies. -/
def Step (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) (y z : AGrid) : Prop :=
  ∃ n, y.advance L c n = .ok (some z) ∨ y.fire L c pick n = .ok (some z) ∨
    (∃ j, y.land c n j = .ok (some z)) ∨ ∃ i, y.landBulk c n i = .ok (some z)

variable {L : Launch} {c : Nat → Ctx} {pick : Nat → Nat → Nat}

/-- **Every step changes each thread's numbered copies by a valid recorded run**, for every
launch, contexts, choice, states and thread. -/
theorem Step.jobs {y z : AGrid} (h : Step L c pick y z) (m : Nat) :
    ∃ ls, NRun (y.cp m) ls (z.cp m) := by
  obtain ⟨n, h | h | ⟨j, h⟩ | ⟨i, h⟩⟩ := h
  · unfold advance at h
    cases hc : y.cpAt c n with
    | none =>
      simp only [hc] at h
      cases hr : y.og.advance L c n with
      | error e => simp [hr, Except.map] at h
      | ok r => cases r <;> simp [hr, Except.map] at h; subst h; exact ⟨[], .nil⟩
    | some r =>
      obtain ⟨t, f, op⟩ := r
      simp only [hc] at h
      cases hr : cpOps L c y.og.g.mem n t f op with
      | error e => simp [hr, Except.map] at h
      | ok r =>
        obtain ⟨os, ps, bs⟩ := r
        cases hs : (y.cp n).applyAll os with
        | none => simp [hr, hs, Except.map] at h
        | some s =>
          simp [hr, hs, Except.map] at h
          subst h
          by_cases e : m = n
          · subst e; exact ⟨_, by simpa [pass] using NAsync.applyAll_run hs⟩
          · exact ⟨[], by simpa [pass, e] using NRun.nil⟩
  · unfold fire at h
    cases hr : y.fireOA L c pick n with
    | error e => simp [hr, Except.map] at h
    | ok r => cases r <;> simp [hr, Except.map] at h; subst h; exact ⟨[], .nil⟩
  · unfold land at h
    cases hs : (y.cp n).landJob j with
    | none => simp [hs, pure, Except.pure] at h
    | some s =>
      simp only [hs] at h
      cases hr : y.landMem c n j s with
      | error e => simp [hr, Except.map] at h
      | ok r =>
        simp [hr, Except.map] at h
        subst h
        by_cases e : m = n
        · subst e; exact ⟨[.land j], by simpa using NRun.nil.snoc (NAsync.landJob_step hs)⟩
        · exact ⟨[], by simpa [e] using NRun.nil⟩
  · unfold landBulk at h
    cases hb : (y.bulk n)[i]? with
    | none => simp [hb, pure, Except.pure] at h
    | some b =>
      simp only [hb] at h
      cases hr : y.bulkMem c n b with
      | error e => simp [hr, Except.map] at h
      | ok r => simp [hr, Except.map] at h; subst h; exact ⟨[], .nil⟩

/-- **A run of `AGrid` is an `Async` run of each thread**, for every launch, contexts, choice,
`OGrid` and reachable state: each thread's numbered copies are those of a valid recorded run
`ls` from `NAsync.init`, and their abstraction is reached from `Async.init` by `Async.Run` with
`ls`'s operations, in order. -/
theorem reach_jobs {x : OGrid} {z : AGrid}
    (h : Relation.ReflTransGen (Step L c pick) (init x) z) (m : Nat) :
    ∃ ls, NRun NAsync.init ls (z.cp m) ∧
      Async.Run Async.init (ls.filterMap ALbl.op?) (z.cp m).abs := by
  have : ∃ ls, NRun NAsync.init ls (z.cp m) := by
    induction h with
    | refl => exact ⟨[], .nil⟩
    | tail _ hst ih =>
      obtain ⟨ls, hl⟩ := ih
      obtain ⟨ls', hl'⟩ := hst.jobs m
      exact ⟨_, hl.trans hl'⟩
  obtain ⟨ls, hl⟩ := this
  exact ⟨ls, hl, (hl.abs (by simp [NAsync.Issued, NAsync.jobs, NAsync.init])).1⟩

/-- Thread `n` runs until it waits, blocks or returns, for at most `fuel` steps; with whether it
took one (`Steps.thread` of its `AGrid.advance`). -/
def runThread (L : Launch) (c : Nat → Ctx) (n : Nat) : Nat → AGrid → Except Fault (AGrid × Bool) :=
  Steps.thread (·.advance L c n)

/-- Threads `ns` run in turn until each waits, blocks or returns; with whether one took a step
(`Steps.seq` of `AGrid.runThread`). -/
def runAll (L : Launch) (c : Nat → Ctx) (fuel : Nat) :
    List Nat → AGrid → Except Fault (AGrid × Bool) :=
  Steps.seq (runThread L c · fuel)

/-- The collective calls threads `ns` wait at complete in turn, where they can; with whether one
did (`Steps.each` of `AGrid.fire`). -/
def fireAll (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) :
    List Nat → AGrid → Except Fault (AGrid × Bool) :=
  Steps.each (fun n y => y.fire L c pick n)

/-- Thread `n`'s jobs `js` land in turn, where in flight; with whether one did (`Steps.each` of
`AGrid.land`). -/
def landThread (c : Nat → Ctx) (n : Nat) : List Nat → AGrid → Except Fault (AGrid × Bool) :=
  Steps.each (fun j y => y.land c n j)

/-- Thread `n`'s oldest bulk copy in flight lands, `k` times while one is in flight; with whether
one did. -/
def landBulks (c : Nat → Ctx) (n : Nat) : Nat → AGrid → Except Fault (AGrid × Bool)
  | 0, y => pure (y, false)
  | k + 1, y => do
    match ← y.landBulk c n 0 with
    | some z => return ((← landBulks c n k z).1, true)
    | none => pure (y, false)

/-- The jobs of threads `ns` land, thread by thread, oldest job first, then their bulk copies;
with whether one did. -/
def landAll (c : Nat → Ctx) : List Nat → AGrid → Except Fault (AGrid × Bool)
  | [], y => pure (y, false)
  | n :: ns, y => do
    let (z, b) ← landThread c n (List.range (y.cp n).issued.length) y
    let (z', b₁) ← landBulks c n (z.bulk n).length z
    let (w, b') ← landAll c ns z'
    return (w, b || b₁ || b')

/-- The evaluator: at most `phases` phases with at most `fuel` steps per thread and phase; the
jobs land in a phase in which no thread steps and no collective completes; a phase in which none
lands either, with a thread that has not returned, is a deadlock. -/
def run (L : Launch) (c : Nat → Ctx) (pick : Nat → Nat → Nat) (fuel : Nat) :
    Nat → AGrid → Except Fault AGrid
  | 0, _ => throw (.unsupported "out of phases")
  | phases + 1, y =>
    if y.og.g.threads.all (· matches .done) then pure y
    else do
      let ns := List.range y.og.g.threads.size
      let (y₁, b) ← runAll L c fuel ns y
      let (y₂, b') ← fireAll L c pick ns y₁
      if b || b' then run L c pick fuel phases y₂
      else
        let (y₃, b'') ← landAll c ns y₂
        if b'' then run L c pick fuel phases y₃
        else if y₃.og.g.threads.all (· matches .done) then pure y₃
        else throw (.ub "deadlock: no thread runs, no collective call completes, no copy lands")

/-- What `AGrid.runThread` returns is reachable by `AGrid.Step`, for every launch, contexts,
choice, thread, fuel and state. -/
theorem runThread_reach {n : Nat} :
    ∀ {fuel : Nat} {x y : AGrid} {b : Bool}, runThread L c n fuel x = .ok (y, b) →
      Relation.ReflTransGen (Step L c pick) x y :=
  Steps.thread_reach fun _ _ h => ⟨n, .inl h⟩

/-- What `AGrid.runAll` returns is reachable by `AGrid.Step`, for every launch, contexts, choice,
fuel, threads and state. -/
theorem runAll_reach {fuel : Nat} :
    ∀ {ns : List Nat} {x y : AGrid} {b : Bool}, runAll L c fuel ns x = .ok (y, b) →
      Relation.ReflTransGen (Step L c pick) x y :=
  Steps.seq_reach fun _ _ _ _ h => runThread_reach h

/-- What `AGrid.fireAll` returns is reachable by `AGrid.Step`, for every launch, contexts,
choice, threads and state. -/
theorem fireAll_reach :
    ∀ {ns : List Nat} {x y : AGrid} {b : Bool}, fireAll L c pick ns x = .ok (y, b) →
      Relation.ReflTransGen (Step L c pick) x y :=
  Steps.each_reach fun n _ _ h => ⟨n, .inr (.inl h)⟩

/-- What `AGrid.landThread` returns is reachable by `AGrid.Step`, for every launch, contexts,
choice, thread, jobs and state. -/
theorem landThread_reach {n : Nat} :
    ∀ {js : List Nat} {x y : AGrid} {b : Bool}, landThread c n js x = .ok (y, b) →
      Relation.ReflTransGen (Step L c pick) x y :=
  Steps.each_reach fun j _ _ h => ⟨n, .inr (.inr (.inl ⟨j, h⟩))⟩

/-- What `AGrid.landBulks` returns is reachable by `AGrid.Step`, for every launch, contexts,
choice, thread, count and state. -/
theorem landBulks_reach {n : Nat} :
    ∀ {k : Nat} {x y : AGrid} {b : Bool}, landBulks c n k x = .ok (y, b) →
      Relation.ReflTransGen (Step L c pick) x y
  | 0, x, y, b, h => by cases h; exact .refl
  | k + 1, x, y, b, h => by
    simp only [landBulks, bind, Except.bind] at h
    split at h
    · cases h
    · rename_i o ho
      cases o with
      | none => cases h; exact .refl
      | some x₁ =>
        simp only [pure, Except.pure] at h
        split at h
        · cases h
        · rename_i p hp
          cases h
          exact .head ⟨n, .inr (.inr (.inr ⟨0, ho⟩))⟩ (landBulks_reach hp)

/-- What `AGrid.landAll` returns is reachable by `AGrid.Step`, for every launch, contexts,
choice, threads and state. -/
theorem landAll_reach :
    ∀ {ns : List Nat} {x y : AGrid} {b : Bool}, landAll c ns x = .ok (y, b) →
      Relation.ReflTransGen (Step L c pick) x y
  | [], x, y, b, h => by cases h; exact .refl
  | n :: ns, x, y, b, h => by
    simp only [landAll, bind, Except.bind] at h
    split at h
    · cases h
    · rename_i p h₁
      split at h
      · cases h
      · rename_i q h₂
        split at h
        · cases h
        · rename_i r h₃
          cases h
          exact ((landThread_reach h₁).trans (landBulks_reach h₂)).trans (landAll_reach h₃)

/-- **Every state the evaluator reaches is reachable by steps**, for every launch, contexts,
choice of the elected lane, fuel, phases and state. -/
theorem run_reach {fuel : Nat} :
    ∀ {phases : Nat} {x y : AGrid}, run L c pick fuel phases x = .ok y →
      Relation.ReflTransGen (Step L c pick) x y
  | 0, x, y, h => by simp [run] at h
  | phases + 1, x, y, h => by
    simp only [run] at h
    split at h
    · cases h; exact .refl
    · simp only [bind, Except.bind] at h
      split at h
      · cases h
      · rename_i p h₁
        split at h
        · cases h
        · rename_i q h₂
          have hr := (runAll_reach (pick := pick) h₁).trans (fireAll_reach h₂)
          split at h
          · exact hr.trans (run_reach h)
          · split at h
            · cases h
            · rename_i r h₃
              have hr' := hr.trans (landAll_reach (L := L) (pick := pick) h₃)
              split at h
              · exact hr'.trans (run_reach h)
              · split at h
                · cases h; exact hr'
                · cases h

end AGrid

end MojoProof.Sem
