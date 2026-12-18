import MojoProof.Bridge.AsyncBulk
import MojoProofTest.AsyncGrid

/-!
# The bulk log at the bulk copy kernel (B8400)

Tests of MojoProof/Bridge/AsyncBulk.lean, at the bulk copy kernel of MojoProofTest/AsyncGrid.lean
(`MojoProofTest.AsyncGrid.bulkK 16 16`: thread 0 stores the buffer's word 0, issues a bulk copy of
16 bytes from the buffer to the shared array completing on an mbarrier object, waits for its
phase 0 and loads the array) on one thread, logged step by step (`lrun`: an advance, else the
completion of a collective call, else the landing of the oldest bulk copy, each logged as
`AGrid.LBStep` logs it):

* `bulkLog`: the log is the copy's issue, its landing and the completed wait, in that order;
* `bulkCheck`: the built events are the candidates (no guard of `Bridge.push` fires), so the
  async interleaving is the log's own reading; it satisfies the async clauses
  (`AInterleaving.Clauses`, as `Bridge.ofBulk_clauses` proves of every logged state), the copy's
  complete-tx synchronizes with the wait (`Bridge.Sync` at the mbarrier's barrier), and no two
  distinct writes share a byte (`Bridge.WWDisjoint`), so `Bridge.ofBulk_allowed` at
  `Bridge.wwFree_of_disjoint` (`bulk_allowed`) gives that the state is
  `AInterleaving.Allowed` at every option;
* the mutant log with each issue logged after its landing (`mutCheck`): the guards fire, and the
  raw candidates fail the async clauses;
* the kernel with a generic store to the shared array before the copy (`bulkW`): MojoProof's
  `Core.racy` reads its trace as race free (the landing's accesses are the thread's, in program
  order), and its async interleaving has two distinct writes of one byte, a generic and an async
  one (`WWDisjoint` fails), which PTX95's `PPBase` does not order: the premise `WWFree` of
  `Bridge.kernel_agrid_bulk` is the one that matters there;
* the proxy-aware check `Bridge.WWOrd` (`ordCheck`): the bulk copy kernel passes it, `bulkW`
  fails it, and `bulk2` (two copies of one destination in flight at once, one wait after both)
  fails it: its landings' writes carry the issuing thread, so `Cand.po` orders them, but no
  completion separates them (B8581);
* `bulkPCheck`: with a try-wait on parity 1 at phase 0 (`bulkP`), `AGrid.waitItems` logs no wait
  for it and every candidate is kept; with the wait rule before the phase-0 one (`waitOld`), the
  copy's complete-tx is dropped by `Bridge.build` and the final wait synchronizes with nothing;
* `bulkRCheck`: the mbarrier object re-armed for a second phase (`bulkR`), a second copy of the
  same destination after the wait on phase 0 and a wait on phase 1: issue, landing and wait of
  each phase in turn, every candidate kept, and `WWOrd` passes, the first wait ordering the two
  landings.

Each is one example, decided by evaluation.
-/

namespace MojoProofTest.BridgeBulk

open MojoProof MojoProof.Sem MojoProof.Bridge

/-- One logged step of thread 0: an advance, else the completion of the collective call it waits
at, else the landing of its oldest bulk copy; each with the items `AGrid.LBStep` logs (its waits
by `wi`, `AGrid.waitItems` by default); `none` when none applies. -/
def lstep (L : Launch) (c : Nat → Ctx) (x : AGrid × List AGrid.AItem)
    (wi : (Nat → Ctx) → AGrid → AGrid → List AGrid.AItem := AGrid.waitItems) :
    Except Fault (Option (AGrid × List AGrid.AItem)) := do
  let (y, ms) := x
  let keep (z : AGrid) := (z, ms ++ AGrid.issueItems c y z ms ++ wi c y z)
  if let some z ← y.advance L c 0 then return some (keep z)
  if let some z ← y.fire L c (fun _ m => Elect.low m) 0 then return some (keep z)
  match (y.bulk 0)[0]? with
  | none => return none
  | some b =>
    if let some z ← y.landBulk c 0 0 then
      return some (z, ms ++ [AGrid.AItem.land y.og.g.mem.trace.length (AGrid.jobAt ms 0 0) b
        (((y.og.o.mbar b.cta b.mbar).map (·.phase)).getD 0)])
    return none

/-- `lstep` until it applies no more, at most `fuel` times. -/
def lrun (L : Launch) (c : Nat → Ctx) (wi : (Nat → Ctx) → AGrid → AGrid → List AGrid.AItem) :
    Nat → AGrid × List AGrid.AItem → Except Fault (AGrid × List AGrid.AItem)
  | 0, x => pure x
  | k + 1, x => do
    match ← lstep L c x wi with
    | some x' => lrun L c wi k x'
    | none => pure x

/-- The logged final state of the kernel text `src` on one thread, with its launch, its waits
logged by `wi`. -/
def final (src : String)
    (wi : (Nat → Ctx) → AGrid → AGrid → List AGrid.AItem := AGrid.waitItems) :
    Option (Launch × (AGrid × List AGrid.AItem)) :=
  match startText src 1 (fun b => [b]) with
  | .error _ => none
  | .ok (_, L, _, g, ctx) =>
    match lrun L ctx wi 200 (AGrid.init ⟨g, Objs.empty⟩, []) with
    | .ok x => some (L, x)
    | .error _ => none

/-- The kind of a log item. -/
def itemKind : AGrid.AItem → String
  | .issue .. => "issue"
  | .land .. => "land"
  | .wait .. => "wait"

/-- The kinds of the log of the bulk copy kernel's final state. -/
def bulkLog : List String :=
  match final (AsyncGrid.bulkK 16 16) with
  | some (_, x) => x.2.map itemKind
  | none => []

#guard bulkLog == ["issue", "land", "wait"]

/-- Some arrive of `t`'s generic image at an mbarrier's barrier (not barrier 0) synchronizes
with a wait of it (`Bridge.Sync`). -/
def mbarSync (t : GPUCore.PTX.AInterleaving) : Bool :=
  (List.finRange t.n).any fun a => (List.finRange t.n).any fun b =>
    decide (Sync (t.toTrace.lab a) (t.toTrace.lab b)) && (t.toTrace.lab a).bar != 0

/-- At a logged state: whether the built events are the candidates, the async clauses, an
mbarrier synchronization, and disjoint writes. -/
def check (L : Launch) (x : AGrid × List AGrid.AItem) : Bool × Bool × Bool × Bool :=
  let cs := cands (Sem.volume L.block) x.1.og.g.mem.trace.reverse x.2
  (build cs == cs, decide (ofBulk L x).Clauses, mbarSync (ofBulk L x),
    decide (WWDisjoint (ofBulk L x).toTrace))

/-- `check` at the bulk copy kernel's final state. -/
def bulkCheck : Bool × Bool × Bool × Bool :=
  match final (AsyncGrid.bulkK 16 16) with
  | some (L, x) => check L x
  | none => (false, false, false, false)

#guard bulkCheck == (true, true, true, true)

/-- **The bulk copy kernel's final logged state is allowed at every option**, given its evaluated
`WWDisjoint` (`bulkCheck`): `Bridge.ofBulk_allowed` at `Bridge.wwFree_of_disjoint`. -/
theorem bulk_allowed {L : Launch} {x : AGrid × List AGrid.AItem}
    (h : WWDisjoint (ofBulk L x).toTrace) (o : GPUCore.PTXOptions) : (ofBulk L x).Allowed o :=
  ofBulk_allowed o L x (wwFree_of_disjoint h o)

/-- The mutant log: each issue logged three positions late, after its landing's read and write.
At the bulk copy kernel's final state: whether the built events are the candidates, and whether
the raw candidates satisfy the async clauses. -/
def mutCheck : Bool × Bool :=
  match final (AsyncGrid.bulkK 16 16) with
  | some (L, (y, ms)) =>
    let ms' := ms.map fun
      | .issue p j n w b => .issue (p + 3) j n w b
      | it => it
    let cs := cands (Sem.volume L.block) y.og.g.mem.trace.reverse ms'
    (build cs == cs, decide (ofEvs cs).Clauses)
  | none => (true, true)

#guard mutCheck == (false, false)

/-- The bulk copy kernel with a generic store of the shared array's word 0 before the copy. -/
def bulkW : String :=
  (AsyncGrid.bulkK 16 16).replace "  call void @llvm.nvvm.cp.async.bulk"
    "  store i32 1, ptr addrspace(3) @sm, align 16\n  call void @llvm.nvvm.cp.async.bulk"

/-- At `bulkW`'s final state: whether `Core.racy` reads its trace as race free, the kinds of its
log, and `check`. -/
def bulkWCheck : Bool × List String × (Bool × Bool × Bool × Bool) :=
  match final bulkW with
  | some (L, x) =>
    (!MojoProof.Core.racy sig (x.1.og.g.mem.trace.map (Event.toCore L)).reverse,
      x.2.map itemKind, check L x)
  | none => (false, [], (false, false, false, false))

#guard bulkWCheck == (true, ["issue", "land", "wait"], (true, true, true, false))

/-- Whether the final state's async interleaving passes the proxy-aware race check
(`Bridge.WWOrd`). -/
def ordAt (src : String) : Bool :=
  match final src with
  | some (L, x) => decide (WWOrd (ofBulk L x).toTrace)
  | none => false

/-- The bulk copy line of `AsyncGrid.bulkK 16 _`. -/
def bulkLine : String :=
  "  call void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3) @sm, " ++
    "ptr addrspace(3) @mb, ptr addrspace(1) %0, i32 16, i32 0, i32 0, i64 0, i1 false, " ++
    "i1 false, i32 0)\n"

/-- The bulk copy kernel with two copies of 16 bytes to the shared array in flight at once (an
expect-tx of 32 bytes, one wait after both). -/
def bulk2 : String := (AsyncGrid.bulkK 16 32).replace bulkLine (bulkLine ++ bulkLine)

/-- The proxy-aware check: the bulk copy kernel passes it (its two writes, the generic store of
the buffer and the landing in the shared array, share no byte), `bulkW` fails it (a generic and an
async write of one byte), and `bulk2` fails it: the two landings' writes carry the issuing
thread, so `Cand.po` orders them, but two async writes pass only through a completion
(`Bridge.Sw1`) and no wait separates the copies (B8581). -/
def ordCheck : Bool × Bool × Bool × List String :=
  (ordAt (AsyncGrid.bulkK 16 16), ordAt bulkW, ordAt bulk2,
    match final bulk2 with | some (_, x) => x.2.map itemKind | none => [])

#guard ordCheck == (true, false, false, ["issue", "issue", "land", "land", "wait"])

/-- The waits of a step as `AGrid.waitItems` logged them before its phase-0 rule: every completed
wait, at its object's phase less one (so 0 at phase 0). -/
def waitOld (c : Nat → Ctx) (y z : AGrid) : List AGrid.AItem :=
  ((z.og.o.log.take (z.og.o.log.length - y.og.o.log.length)).reverse.filterMap fun e =>
    match e.obj, e.arrive with
    | .mbar k a, false =>
      (z.og.o.mbar k a).map fun s => .wait z.og.g.mem.trace.length (c e.who).who a (s.phase - 1)
    | _, _ => none)

/-- The bulk copy kernel with a try-wait on parity 1 right after the object's init: at phase 0
it passes at once (`MbarState.parityDone`), with no phase completed. -/
def bulkP : String :=
  (AsyncGrid.bulkK 16 16).replace "  %b = ptrtoint ptr addrspace(3) @mb to i32\n"
    ("  %b = ptrtoint ptr addrspace(3) @mb to i32\n" ++
      s!"  call void {ObjGrid.asmOf .mbarTryWait}(i32 %b, i32 1)\n")

/-- At `bulkP`'s final state, with the waits of `AGrid.waitItems` and of `waitOld`: the kinds of
the log and `check`. With `waitOld` the early wait is logged at phase 0, the copy's complete-tx
at phase 0 would be an arrive after a wait it synchronizes with, so `Bridge.build` drops it
(the built events are not the candidates) and the final wait synchronizes with nothing. -/
def bulkPCheck : (List String × (Bool × Bool × Bool × Bool)) ×
    (List String × (Bool × Bool × Bool × Bool)) :=
  let f (wi : (Nat → Ctx) → AGrid → AGrid → List AGrid.AItem) :=
    match final bulkP wi with
    | some (L, x) => (x.2.map itemKind, check L x)
    | none => ([], (false, false, false, false))
  (f AGrid.waitItems, f waitOld)

#guard bulkPCheck == ((["issue", "land", "wait"], (true, true, true, true)),
  (["wait", "issue", "land", "wait"], (false, true, false, true)))

/-- The bulk copy kernel re-arming its mbarrier object for a second phase: after the wait on
phase 0, an arrive with expect-tx of 16 bytes, a second bulk copy of 16 bytes to the same shared
array and a wait on phase 1, so the landings of phases 0 and 1 interleave with the waits. -/
def bulkR : String :=
  let w0 := s!"  call void {ObjGrid.asmOf .mbarTryWait}(i32 %b, i32 0)\n"
  (AsyncGrid.bulkK 16 16).replace w0 (w0 ++
    s!"  call void {ObjGrid.asmOf .mbarArriveExpectTx}(i32 %b, i32 16, i32 1)\n" ++ bulkLine ++
    s!"  call void {ObjGrid.asmOf .mbarTryWait}(i32 %b, i32 1)\n")

/-- At `bulkR`'s final state: the kinds of the log, the phases its landings and waits record,
`check`, and the proxy-aware check. The landing and wait of each phase are logged at it (0, then
1), every candidate is kept, the clauses hold, both complete-tx synchronize with their waits, the
two landings write one destination (not disjoint) and pass `WWOrd`: the wait on phase 0 separates
them. -/
def bulkRCheck : List String × List Nat × (Bool × Bool × Bool × Bool) × Bool :=
  match final bulkR with
  | some (L, x) =>
    (x.2.map itemKind, x.2.filterMap (fun | .land _ _ _ ph | .wait _ _ _ ph => some ph | _ => none),
      check L x, decide (WWOrd (ofBulk L x).toTrace))
  | none => ([], [], (false, false, false, false), false)

#guard bulkRCheck == (["issue", "land", "wait", "issue", "land", "wait"], [0, 0, 1, 1],
  (true, true, true, false), true)

end MojoProofTest.BridgeBulk
