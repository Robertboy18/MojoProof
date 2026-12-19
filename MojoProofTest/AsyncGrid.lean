import MojoProof.Sem.AsyncGrid
import MojoProofTest.ObjGrid

/-!
# AsyncGrid: grid runs through `cp.async` copies, their groups and `cp.async.mbarrier.arrive`

`MojoProof.Sem.AGrid.run` (MojoProof/Sem/AsyncGrid.lean) on one thread at sm_100a with `+ptx88`,
one kernel per class, each with a faulting twin:

* a copy of 16 bytes from the global buffer to a shared array, cp.async.commit_group,
  `cp.async.wait_group 0`, then a load of the copied word: the word the thread stored before the
  copy (5) plus 7; with the source 64 bytes in (past the 64-byte buffer) the issue is undefined
  behavior; with `wait_group 1` the load runs before the copy lands, reads undef, and the add
  of it is refused;
* the same with cp.async.wait_all; with a source not a multiple of 16 it is refused;
* `cp.async.mbarrier.arrive.noinc` on an object of count 1, then the try-wait loop: the arrive-on
  happens at the copy's landing and completes the phase; without `.noinc` the issue increments
  the pending count and the run deadlocks; `OGrid.run` alone refuses the copy (Grid's
  `exec` refuses the inline assembly) and, with no copy, the arrive;
* the bulk copy of 16 bytes to the shared array completing on an object of count 1 after its
  mbarrier.arrive.expect_tx of 16 bytes, then the try-wait loop: the copy's complete-tx of 16
  completes the phase and the load reads 5 (the buffer reads [5, 12]); with a size of 8 (not a
  multiple of 16) the issue is undefined behavior; with an expect-tx of 32 the phase never
  completes and the run deadlocks; `OGrid.run` alone refuses the bulk copy; with the corpus's
  declaration (its `writeonly` destination and `readonly` source) the call check accepts the
  promises (`Intrinsic.keepsAt`, MojoProof/Sem/BulkStep.lean) and the buffer reads [5, 12].

Each is one example: the run of that kernel, decided by evaluation.
-/

namespace MojoProofTest.AsyncGrid

open MojoProof MojoProof.Sem MojoProof.LLVM
open MojoProofTest.ObjGrid (asmOf)

/-- The kernel `@k` with the shared word `@mb` and shared array `@sm`: thread 0 stores 5 to the
buffer's word 0, runs `body`, then stores the shared array's word 0 plus 7 to the buffer's word
1; `decls` are its declarations. -/
def kern (body decls : String) : String :=
  "@mb = internal addrspace(3) global i64 undef, align 8\n\
  @sm = internal addrspace(3) global [4 x i32] undef, align 16\n\
  define ptx_kernel void @k(ptr addrspace(1) %0) #9 {\n\
  entry:\n\
    store i32 5, ptr addrspace(1) %0, align 4\n\
    %a = ptrtoint ptr addrspace(3) @sm to i32\n" ++ body ++
  "  %v = load i32, ptr addrspace(3) @sm, align 16\n\
    %w = add i32 %v, 7\n\
    %q = getelementptr i32, ptr addrspace(1) %0, i32 1\n\
    store i32 %w, ptr addrspace(1) %q, align 4\n\
    ret void\n\
  }\n" ++ decls ++
  "attributes #0 = { convergent nounwind }\n\
  attributes #9 = { \"target-cpu\"=\"sm_100a\" \"target-features\"=\"+ptx88,+sm_100a\" }\n"

/-- The copy of 16 bytes from `off` bytes into the buffer to `@sm`. -/
def copy (off : Nat) : String :=
  s!"  %s = getelementptr i8, ptr addrspace(1) %0, i64 {off}\n" ++
  s!"  call void {asmOf .cpAsyncCg}(i32 %a, ptr addrspace(1) %s, i32 16)\n"

/-- A copy from `off`, a commit and `wait_group n`. -/
def groupK (off n : Nat) : String :=
  kern (copy off ++ "  call void @llvm.nvvm.cp.async.commit.group()\n" ++
    s!"  call void @llvm.nvvm.cp.async.wait.group(i32 {n})\n")
    "declare void @llvm.nvvm.cp.async.commit.group() #0\n\
    declare void @llvm.nvvm.cp.async.wait.group(i32 immarg) #0\n"

/-- A copy from `off` and `wait_all`. -/
def allK (off : Nat) : String :=
  kern (copy off ++ "  call void @llvm.nvvm.cp.async.wait.all()\n")
    "declare void @llvm.nvvm.cp.async.wait.all() #0\n"

/-- An object of count 1 at `@mb`, a copy (none when `cp` is false), `cp.async.mbarrier.arrive`
(`.noinc` when `noinc`), the try-wait loop on phase 0. -/
def arriveK (noinc : Bool) (cp := true) : String :=
  let nm := if noinc then "arrive.noinc" else "arrive"
  kern ("  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) @mb, i32 1, i32 0)\n" ++
    (if cp then copy 0 else "") ++
    s!"  call void @llvm.nvvm.cp.async.mbarrier.{nm}.shared(ptr addrspace(3) @mb)\n" ++
    "  %b = ptrtoint ptr addrspace(3) @mb to i32\n" ++
    s!"  call void {asmOf .mbarTryWait}(i32 %b, i32 0)\n")
    ("declare void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3), i32, i32) #0\n" ++
    s!"declare void @llvm.nvvm.cp.async.mbarrier.{nm}.shared(ptr addrspace(3)) #0\n")

/-- An object of count 1 at `@mb`, mbarrier.arrive.expect_tx of `tx` bytes on it, the bulk copy
of `size` bytes from the buffer to `@sm` completing on it, the try-wait loop on phase 0; the
declaration has the parameter attributes of the corpus's (`writeonly`, `readonly`) when `attrs`. -/
def bulkK (size tx : Nat) (attrs := false) : String :=
  kern ("  call void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) @mb, i32 1, i32 0)\n" ++
    "  %b = ptrtoint ptr addrspace(3) @mb to i32\n" ++
    s!"  call void {asmOf .mbarArriveExpectTx}(i32 %b, i32 {tx}, i32 1)\n" ++
    "  call void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3) @sm, " ++
    s!"ptr addrspace(3) @mb, ptr addrspace(1) %0, i32 {size}, i32 0, i32 0, i64 0, i1 false, " ++
    "i1 false, i32 0)\n" ++
    s!"  call void {asmOf .mbarTryWait}(i32 %b, i32 0)\n")
    ("declare void @llvm.nvvm.mbarrier.init.p3(ptr addrspace(3), i32, i32) #0\n" ++
    s!"declare void @llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3){
      if attrs then " writeonly" else ""}, " ++
    s!"ptr addrspace(3), ptr addrspace(1){if attrs then " readonly" else ""}, i32, i32, i32, i64, \
      i1 immarg, i1 immarg, " ++
    "i32 immarg range(i32 0, 6)) #0\n")

/-- The result of a fault. -/
def faultMsg : Fault → String
  | .ub m => s!"undefined behavior: {m}"
  | .unsupported m => s!"unsupported: {m}"
  | e => err e

/-- Run `src` on one thread with `AGrid.run` (`OGrid.run` when `obj`): the buffer's first two
words, or the fault. -/
def arun (src : String) (obj := false) : String :=
  match startText src 1 (fun b => [b]) with
  | .error e => s!"not started: {e}"
  | .ok (l, L, c, g, ctx) =>
    let res : Except Fault Mem :=
      if obj then (OGrid.mk g Objs.empty).run L ctx (fun _ m => Elect.low m) 1000 50 |>.map (·.g.mem)
      else (AGrid.init ⟨g, Objs.empty⟩).run L ctx (fun _ m => Elect.low m) 1000 50 |>.map
        (·.og.g.mem)
    match res with
    | .error e => faultMsg e
    | .ok m =>
      match m.load l default 1 (.arr 2 (.int 32)) ⟨c, 0⟩ (some 4) with
      | .ok (.agg vs) => s!"returns {vs.map fun v => (v.word?.map toString).getD "undef"}"
      | _ => "returns, the buffer unreadable"

/-- info: returns [5, 12] -/
#guard_msgs in
#eval IO.println <| arun (groupK 0 0)

/-- info: undefined behavior: access out of bounds -/
#guard_msgs in
#eval IO.println <| arun (groupK 64 0)

/-- info: unsupported: use of undef -/
#guard_msgs in
#eval IO.println <| arun (groupK 0 1)

/-- info: returns [5, 12] -/
#guard_msgs in
#eval IO.println <| arun (allK 0)

/-- info: unsupported: cp.async address not a multiple of cp-size -/
#guard_msgs in
#eval IO.println <| arun (allK 8)

/-- info: returns [5, 12] -/
#guard_msgs in
#eval IO.println <| arun (arriveK true)

/-- info: undefined behavior: deadlock: no thread runs, no collective call completes, no copy lands -/
#guard_msgs in
#eval IO.println <| arun (arriveK false)

/-- info: unsupported: instruction form -/
#guard_msgs in
#eval IO.println <| arun (arriveK true) (obj := true)

/-- info: unsupported: mbarrier operation in a grid (the grid holds no mbarrier object) -/
#guard_msgs in
#eval IO.println <| arun (arriveK true (cp := false)) (obj := true)

/-- info: returns [5, 12] -/
#guard_msgs in
#eval IO.println <| arun (bulkK 16 16)

/-- info: undefined behavior: cp.async.bulk size not a multiple of 16 (PTX ISA 9.5 section 9.7.10.28.4.1) -/
#guard_msgs in
#eval IO.println <| arun (bulkK 8 16)

/-- info: undefined behavior: deadlock: no thread runs, no collective call completes, no copy lands -/
#guard_msgs in
#eval IO.println <| arun (bulkK 16 32)

/-- info: unsupported: this library gives the copies of the async proxy (cp.async.bulk,
cp.async.bulk.tensor) no meaning: each completes asynchronously, at a complete-tx on an mbarrier
object or at a bulk async-group's wait, and the semantics has no copy in flight -/
#guard_msgs (whitespace := lax) in
#eval IO.println <| arun (bulkK 16 16) (obj := true)

/-- info: returns [5, 12] -/
#guard_msgs in
#eval IO.println <| arun (bulkK 16 16 (attrs := true))

end MojoProofTest.AsyncGrid
