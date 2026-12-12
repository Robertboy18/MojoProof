import MojoProofTest.Eval

/-!
# The release of the aligned collectives by the threads' decisions, and branches on `undef`

PTX ISA 9.5 section 9.7.15.1 (the aligned barrier, across the block of threads) and section
9.7.16.5.14 (`mma`, across the warp): in conditionally executed code the instruction "should only
be used if it is known that all threads ... evaluate the condition identically, otherwise behavior
is undefined", at every target. `Grid.fire` releases the barrier and `mma` only when the waiting
threads took the same decisions at the conditions of the site and of each caller's call site
(`Thread.conds`, `Thread.ctrlAt`, `Func.ctrlDeps`: a block's control dependences and those it has
in each round's graph as the cycles that contain it are cut at their entries; this library's
rule, not LLVM's convergence model), and never when the site's block, or a caller's call site's,
is in a cycle with more than one entry (`Thread.irreducibleAt`, whatever the decisions); the
conditions and the cycles are those of the function's reachable graph, the blocks its entry block
reaches (`ctrlScan`). Other
decisions are this library's refusal (`Fault.unsupported`, with PTX's rule as its reason), not
undefined behavior (`Fault.ub`), since no lowering invariant relates LLVM's branch decisions to
PTX's evaluation of the condition; so is a site in a cycle with several entries, this library's
restriction, the fault naming the function and the block. Each
kernel passes the import and the launch's checks and runs through `runText` (`Grid.run`) at two
sizes of the block of threads (32 and 48 for the barrier, 32 and 64 for `mma`); each case checks
the run's outcome:

* the split loop (threads below 16 reach the site at iteration 0, the others at iteration 1) with
  the barrier and with the f16/f32 `m16n8k16` `mma` on zero operands: refused at the release,
  unsupported;
* the same split in a loop with no exit and an unconditional back edge (`topInf`: the threads
  below 16 reach the site at iteration 0, the others at iteration 1), with the barrier and with
  `mma`: refused at the release, unsupported; its control, the same graph at the same sizes with
  `tid < 1024` (every thread at the site at every iteration): before the first release every
  thread waits at the site with one value of the decisions (`sameAt`), and the run is released
  at each iteration until `runText`'s phases are spent, not refused (so a check that refused
  this graph whatever the threads decide fails it);
* the same loop with the condition `tid < 1024`, which every thread of these blocks evaluates
  identically (all reach the site at iteration 0), with the barrier and with `mma`: released;
* `if tid < 16 { store }; barrier`, the reduction loop `for s in [16, 8, 4, 2, 1]: if tid < s
  { store s to word tid }; barrier` (the barrier's block depends on the loop's branch, which every
  thread decides alike), a loop of two iterations around a barrier, a barrier in a callee called
  on a condition every thread evaluates identically, and `mma` in the entry block: released, the
  stored words checked;
* the barrier in a callee called from two blocks by `tid < 16` (one callee site, two call
  sites): refused at the release, unsupported;
* a callee `@help(trip)` whose collective is under `trip != 0 || tid < 16`, called at each trip
  of a caller loop with no condition (`tripLoop`, and the same loop in a callee, `midTrip`): the
  threads below 16 reach the site at the first call, the others at the second, with the same
  decisions at every frame's conditions; refused at the release by the numbers of the callers'
  current calls (`Frame.callNo`), the barrier and `mma`, unsupported, where the comparison
  without them (the mutant `oldKey`) puts the threads at one site with one value; the controls,
  released: the same loops with `trip != 0 || tid < 1024` (every thread at the site at every
  trip; the loop with no condition is released at each trip until `runText`'s phases are spent),
  a loop with an exit after two trips (`tripLoop2`), and `@help` from two positions of one block
  (`twoPos`); `tripLoop2` with `tid < 16` refused, by the caller's own branch;
* a cycle that contains the site, `h: if i >= sp then b else h`, `b: site; if tid < 1024 then
  exit else h` (`spin`; `b` post-dominates `h`, so `h` is a condition of `b` only once the cycle's
  edges into `h` are cut), and the same with a latch block `l` (`h: if p then b else l`,
  `l: br h`): the conditions of `b` are `b` and `h` (`Func.ctrlDeps`), and with threads from 16 on
  spinning once more (half of a warp's lanes for `mma`) the barrier and `mma` are refused at the
  release, unsupported; with every thread spinning `ntid / 32` times, released;
* two cycles through the site's block, one inside the other, `h: br j`, `j: br b`, `b: site; if
  second visit then exit else a`, `a: if p then h else j` (`reenter`; `b` post-dominates `a`,
  which is a condition of `b` only in the graph with the outer cycle cut at `h` and before the
  inner one is cut at `j`): the conditions of `b` are `b` and `a`, and with the threads below 16
  back to `h` and the others to `j` (`splitRe`) the barrier and `mma` are refused at the release,
  unsupported; with every thread back to `h` (`evenRe`), released;
* a strided loop `for i in range(tid, 40, ntid)` before the site, which it does not contain
  (`strided`; the site's block has no condition), and a loop over two tiles that contains the
  site in a block after an inner loop run once by even threads and twice by odd ones (`tiles`;
  the site's condition is the tile loop's header, the inner loop's branch is none), with the
  barrier and with `mma`: released;
* a site in a cycle with more than one entry (the function's entry block counting as one): the
  cycle `{h, b}` of `spin` with a second entry, the entry block branching to `h` or to `b`
  (`spin2`), with threads from 16 on spinning once more and with every thread spinning
  `ntid / 32` times; a cycle `{A, C, B}` entered at `A` and at `C` from a block `E` outside it
  that sends the threads below 16 to `A` and the others to `C`, and at `B` from the entry block,
  every thread reaching `B` once (`twoPaths`; `E` is no condition of `B`); a cycle `{A, I, B}`
  entered at `A` and at `B` around an inner loop run once by even threads and twice by odd ones
  (`innerTwo`); and one pass through a cycle `{h, b}` entered at `h` and at `b`, every thread on the
  same path (`pass2`), with the barrier in the site's block and in a callee called from it
  (`pass2Call`): the conditions of the site's block are its own branch and the entry block's, and
  the release is refused whatever the decisions, unsupported, the fault naming the function and the
  block (of the caller for `pass2Call`); the refusal does not look at the decisions, so the paths
  every thread takes alike (`spin2` with `ntid / 32` spins, `pass2`) are refused as the divergent
  ones are;
* a cycle `{H, B}` entered at `H` from the entry block and at `B` from a block `dead`, every
  thread through it twice alike (`deadIn`): when the entry block does not reach `dead`, `dead` is
  no entry and no condition (the reachable graph), the conditions of `B` are its own branch, and
  the barrier and `mma` are released; when the entry block branches to `dead` on a condition no
  thread of these blocks takes, `B` is a second entry, the entry block's branch is a condition of
  `B`, and the release is refused, unsupported, the fault naming the function and the block;
* `br` and `switch` on `undef` (`brOn`, `switchOn`), one size: undefined behavior (`Fault.ub`) at
  the thread's step, LangRef's 'br' and 'switch' sections ("If 'cond' is poison or undef, this
  instruction has undefined behavior"), as on poison, the control; on `true` and on 0 the kernel
  runs.
-/

namespace MojoProofTest.AlignedRelease

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProofTest

/-- The declarations and attribute groups of the kernels below, with `decls`. -/
def tail (decls : String) : String :=
  "declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
  declare i32 @llvm.nvvm.read.ptx.sreg.ntid.x()\n" ++ decls ++
  "attributes #0 = { \"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx80\" }\n\
  attributes #1 = { convergent nounwind }\n\
  attributes #2 = { nocallback nounwind memory(none) }\n"

/-- Thread 0 stores 7 to word 0, then every thread returns: the end of the kernels below. -/
def store0 : String :=
  "    %w = icmp eq i32 %t, 0\n\
    br i1 %w, label %st, label %ret\n\
  st:\n\
    store i32 7, ptr addrspace(1) %0, align 4\n\
    br label %ret\n\
  ret:\n\
    ret void\n\
  }\n"

/-- A loop of two iterations: the threads for which the condition `lo` holds reach the block
`site` at iteration 0, the others at iteration 1; `site` is the collective's call, `decls` its
declaration. -/
def loop2 (lo site decls : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %lo = " ++ lo ++ "\n\
    br label %loop\n\
  loop:\n\
    %i = phi i32 [ 0, %entry ], [ %i1, %latch ]\n\
    %a = icmp eq i32 %i, 0\n\
    %b = icmp eq i32 %i, 1\n\
    %c = select i1 %lo, i1 %a, i1 %b\n\
    br i1 %c, label %site, label %latch\n\
  site:\n" ++ site ++
  "    br label %latch\n\
  latch:\n\
    %i1 = add i32 %i, 1\n\
    %d = icmp eq i32 %i1, 2\n\
    br i1 %d, label %exit, label %loop\n\
  exit:\n" ++ store0 ++ tail decls

/-- The split loop: `loop2` with the threads below 16 at iteration 0. -/
def splitLoop (site decls : String) : String := loop2 "icmp ult i32 %t, 16" site decls

/-- The site in the top frame, in a loop with an unconditional back edge and no exit:
`h: %c = (i != 0) || lo; br %c, b, l`, `b: site; br l`, `l: i1 = i + 1; br h`. -/
def topInf (lo site decls : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %lo = " ++ lo ++ "\n\
    br label %h\n\
  h:\n\
    %i = phi i32 [ 0, %entry ], [ %i1, %l ]\n\
    %z = icmp ne i32 %i, 0\n\
    %c = or i1 %z, %lo\n\
    br i1 %c, label %b, label %l\n\
  b:\n" ++ site ++
  "    br label %l\n\
  l:\n\
    %i1 = add i32 %i, 1\n\
    br label %h\n\
  }\n" ++ tail decls

/-- `loop2` with a condition every thread of a block of at most 1024 threads evaluates
identically. -/
def evenLoop (site decls : String) : String := loop2 "icmp ult i32 %t, 1024" site decls

/-- The barrier's call. -/
def barSite : String := "    call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)\n"
/-- The barrier's declaration. -/
def barDecl : String := "declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #1\n"
/-- A zero `<2 x half>` operand. -/
def zh : String := "<2 x half> zeroinitializer"
/-- A zero `float` operand. -/
def zf : String := "float 0.000000e+00"
/-- The f16/f32 `m16n8k16` `mma` on zero operands. -/
def mmaSite : String :=
  "    %r = call { float, float, float, float } @llvm.nvvm.mma.m16n8k16.row.col.f32.f32(" ++
  ", ".intercalate [zh, zh, zh, zh, zh, zh, zf, zf, zf, zf] ++ ")\n"
/-- Its declaration. -/
def mmaDecl : String :=
  "declare { float, float, float, float } @llvm.nvvm.mma.m16n8k16.row.col.f32.f32(<2 x half>, \
  <2 x half>, <2 x half>, <2 x half>, <2 x half>, <2 x half>, float, float, float, float) #2\n"

/-- `if tid < 16 { store 7 to word tid }; barrier`. -/
def ifStoreBar : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %lo = icmp ult i32 %t, 16\n\
    br i1 %lo, label %s, label %bar\n\
  s:\n\
    %p = getelementptr i32, ptr addrspace(1) %0, i32 %t\n\
    store i32 7, ptr addrspace(1) %p, align 4\n\
    br label %bar\n\
  bar:\n" ++ barSite ++ "    ret void\n  }\n" ++ tail barDecl

/-- The reduction loop: `for s in [16, 8, 4, 2, 1]: if tid < s { store s to word tid }; barrier`,
so word `w < 16` ends with the least `s > w`. -/
def reduceBar : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    br label %loop\n\
  loop:\n\
    %s = phi i32 [ 16, %entry ], [ %s1, %bar ]\n\
    %lo = icmp ult i32 %t, %s\n\
    br i1 %lo, label %st, label %bar\n\
  st:\n\
    %p = getelementptr i32, ptr addrspace(1) %0, i32 %t\n\
    store i32 %s, ptr addrspace(1) %p, align 4\n\
    br label %bar\n\
  bar:\n" ++ barSite ++
  "    %s1 = lshr i32 %s, 1\n\
    %d = icmp eq i32 %s1, 0\n\
    br i1 %d, label %ret, label %loop\n\
  ret:\n\
    ret void\n\
  }\n" ++ tail barDecl

/-- The words `reduceBar` leaves: word `w` holds the least power of two above `w`. -/
def reduceWords : String :=
  s!"ok {[1, 2, 4, 4, 8, 8, 8, 8, 16, 16, 16, 16, 16, 16, 16, 16].map (some ·)}"

/-- A loop of two iterations around a barrier. -/
def loopBar : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    br label %loop\n\
  loop:\n\
    %s = phi i32 [ 0, %entry ], [ %s1, %loop ]\n" ++ barSite ++
  "    %s1 = add i32 %s, 1\n\
    %d = icmp eq i32 %s1, 2\n\
    br i1 %d, label %exit, label %loop\n\
  exit:\n" ++ store0 ++ tail barDecl

/-- The barrier in `@f`, called from block `a` or block `b` by the condition `cond`. -/
def calleeBar (cond : String) : String :=
  "define void @f() #0 {\n" ++ barSite ++ "  ret void\n}\n\
  define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %nt = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()\n\
    %c = " ++ cond ++ "\n\
    br i1 %c, label %a, label %b\n\
  a:\n\
    call void @f()\n\
    br label %j\n\
  b:\n\
    call void @f()\n\
    br label %j\n\
  j:\n" ++ store0 ++ tail barDecl

/-- The `mma` in the entry block. -/
def mmaFlat : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++ mmaSite ++ store0 ++ tail mmaDecl

/-- The fault's text, or the words. -/
def outcome (r : Except String (List Val)) : String :=
  match r with
  | .ok vs => s!"ok {vs.map Val.word?}"
  | .error e => e

/-- The buffer as `%0`. -/
def one (p : Val) : List Val := [p]

/-- Outcome `o` is the refusal (`Fault.unsupported`) whose message has `w`. -/
def refused (w : String) (o : String) : Bool :=
  o.startsWith "MojoProof.Sem.Fault.unsupported" && (o.splitOn w).length > 1

/-- The words of the barrier's refusal. -/
def barW : String :=
  "aligned barrier whose participants' decisions at the site's control dependences or numbers of \
  their callers' current calls differ"

/-- The words of the `mma`'s refusal. -/
def mmaW : String :=
  "mma whose participants' decisions at the site's control dependences or numbers of their \
  callers' current calls differ"

#guard refused mmaW (outcome (runText (splitLoop mmaSite mmaDecl) 32 one 1))
#guard refused mmaW (outcome (runText (splitLoop mmaSite mmaDecl) 64 one 1))
#guard refused barW (outcome (runText (splitLoop barSite barDecl) 32 one 1))
#guard refused barW (outcome (runText (splitLoop barSite barDecl) 48 one 1))
#guard refused barW (outcome (runText (topInf "icmp ult i32 %t, 16" barSite barDecl) 32 one 1))
#guard refused barW (outcome (runText (topInf "icmp ult i32 %t, 16" barSite barDecl) 48 one 1))
#guard refused mmaW (outcome (runText (topInf "icmp ult i32 %t, 16" mmaSite mmaDecl) 32 one 1))
#guard refused mmaW (outcome (runText (topInf "icmp ult i32 %t, 16" mmaSite mmaDecl) 64 one 1))
#guard outcome (runText (evenLoop mmaSite mmaDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (evenLoop mmaSite mmaDecl) 64 one 1) == "ok [(some 7)]"
#guard outcome (runText (evenLoop barSite barDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (evenLoop barSite barDecl) 48 one 1) == "ok [(some 7)]"
#guard outcome (runText ifStoreBar 32 one 2) == "ok [(some 7), (some 7)]"
#guard outcome (runText ifStoreBar 48 one 2) == "ok [(some 7), (some 7)]"
#guard outcome (runText reduceBar 32 one 16) == reduceWords
#guard outcome (runText reduceBar 48 one 16) == reduceWords
#guard outcome (runText loopBar 32 one 1) == "ok [(some 7)]"
#guard outcome (runText loopBar 48 one 1) == "ok [(some 7)]"
#guard refused barW (outcome (runText (calleeBar "icmp ult i32 %t, 16") 32 one 1))
#guard refused barW (outcome (runText (calleeBar "icmp ult i32 %t, 16") 48 one 1))
#guard outcome (runText (calleeBar "icmp ugt i32 %nt, 16") 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (calleeBar "icmp ugt i32 %nt, 16") 48 one 1) == "ok [(some 7)]"
#guard outcome (runText mmaFlat 32 one 1) == "ok [(some 7)]"
#guard outcome (runText mmaFlat 64 one 1) == "ok [(some 7)]"

/-! ### A callee's collective at different calls of one call site -/

/-- `@help(i32 %trip)`: the collective's call `site` under `%c = (trip != 0) || lo`, `lo` a
condition on `%t` (the thread's index), then a return. -/
def help (lo site : String) : String :=
  "define void @help(i32 %trip) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %z = icmp ne i32 %trip, 0\n\
    %lo = " ++ lo ++ "\n\
    %c = or i1 %z, %lo\n\
    br i1 %c, label %b, label %done\n\
  b:\n" ++ site ++ "    br label %done\n\
  done:\n\
    ret void\n\
  }\n"

/-- A caller loop with no condition, `h: call @help(i32 %i); br h`, `%i` its trip from 0: with
`lo` the condition `tid < 16`, the threads below 16 reach the site at trip 0, the others at trip
1, the caller's frame at one call site and with no decision at its block's conditions. -/
def tripLoop (lo site decls : String) : String := help lo site ++
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    br label %h\n\
  h:\n\
    %i = phi i32 [ 0, %entry ], [ %i1, %h ]\n\
    call void @help(i32 %i)\n\
    %i1 = add i32 %i, 1\n\
    br label %h\n\
  }\n" ++ tail decls

/-- `tripLoop`'s loop in a callee `@mid`, which the kernel calls once. -/
def midTrip (lo site decls : String) : String := help lo site ++
  "define void @mid() #0 {\n\
  entry:\n\
    br label %h\n\
  h:\n\
    %i = phi i32 [ 0, %entry ], [ %i1, %h ]\n\
    call void @help(i32 %i)\n\
    %i1 = add i32 %i, 1\n\
    br label %h\n\
  }\n\
  define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    call void @mid()\n\
    ret void\n\
  }\n" ++ tail decls

/-- `tripLoop`'s loop with an exit after two trips, the latch the call's block. -/
def tripLoop2 (lo site decls : String) : String := help lo site ++
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    br label %h\n\
  h:\n\
    %i = phi i32 [ 0, %entry ], [ %i1, %h ]\n\
    call void @help(i32 %i)\n\
    %i1 = add i32 %i, 1\n\
    %d = icmp eq i32 %i1, 2\n\
    br i1 %d, label %exit, label %h\n\
  exit:\n" ++ store0 ++ tail decls

/-- `@help` called from two positions of one block, with the trips 0 and 1. -/
def twoPos (lo site decls : String) : String := help lo site ++
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    call void @help(i32 0)\n\
    call void @help(i32 1)\n" ++ store0 ++ tail decls

/-- The threads below 16 at trip 0. -/
def lo16 : String := "icmp ult i32 %t, 16"
/-- Every thread of these blocks. -/
def lo1024 : String := "icmp ult i32 %t, 1024"

/-- Kernel text `src` on one block of `n` threads, run until every thread waits or returns
(`Grid.runAll`, before any release): whether threads 0 to `w - 1` all wait at one instruction
(`Thread.at`) with one value of `key`. -/
def sameAt {α : Type} [BEq α] (key : Thread → α) (src : String) (n w : Nat) : Bool :=
  match startText src n one with
  | .error _ => false
  | .ok (_, _, _, g, ctx) =>
    match g.runAll ctx 1000 (List.range n) with
    | .error _ => false
    | .ok g =>
      let ts := (g.threads.toList.take w).filterMap fun
        | .wait t .. => some t
        | _ => none
      ts.length == w && (match ts with
        | t :: rest => rest.all fun u => u.at == t.at && key u == key t
        | [] => false)

/-- The mutant: the release's comparison without the call numbers, `Thread.ctrlAt` at
`Thread.conds` (`Thread.decisions` before them). -/
def oldKey (t : Thread) : List (String × Nat × Nat × List (Nat × Nat)) := t.ctrlAt t.conds

/-- The run's outcome when the releases go on until `runText`'s ten phases are spent. -/
def spent : String := "MojoProof.Sem.Fault.unsupported \"out of phases\""

/-! The threads below 16 at the first call and the others at the second, of one call site in a
loop with no condition (`tripLoop`, and in a callee, `midTrip`): refused at the release; under the
mutant's comparison they are released together (the mutant's `sameAt` is true). -/

#guard refused barW (outcome (runText (tripLoop lo16 barSite barDecl) 32 one 1))
#guard refused barW (outcome (runText (tripLoop lo16 barSite barDecl) 48 one 1))
#guard refused mmaW (outcome (runText (tripLoop lo16 mmaSite mmaDecl) 32 one 1))
#guard refused mmaW (outcome (runText (tripLoop lo16 mmaSite mmaDecl) 64 one 1))
#guard refused barW (outcome (runText (midTrip lo16 barSite barDecl) 32 one 1))
#guard refused barW (outcome (runText (midTrip lo16 barSite barDecl) 48 one 1))
#guard refused mmaW (outcome (runText (midTrip lo16 mmaSite mmaDecl) 32 one 1))
#guard refused mmaW (outcome (runText (midTrip lo16 mmaSite mmaDecl) 64 one 1))
#guard sameAt oldKey (tripLoop lo16 barSite barDecl) 32 32
#guard sameAt oldKey (tripLoop lo16 barSite barDecl) 48 48
#guard sameAt oldKey (midTrip lo16 barSite barDecl) 32 32
#guard sameAt oldKey (midTrip lo16 barSite barDecl) 48 48
#guard sameAt oldKey (tripLoop lo16 mmaSite mmaDecl) 64 32
#guard sameAt oldKey (midTrip lo16 mmaSite mmaDecl) 64 32
#guard !sameAt Thread.decisions (tripLoop lo16 barSite barDecl) 32 32
#guard !sameAt Thread.decisions (midTrip lo16 barSite barDecl) 48 48

/-! The controls: every thread at the site at every trip (`lo1024`), the loop with no condition
(released at each trip, until the phases are spent) and with an exit (released, the kernel ends);
`@help` from two positions of one block, every thread taking the site at both calls; and the
loop with an exit with the split helper, refused by the decision of the caller's branch, with the
mutant's comparison too. -/

#guard outcome (runText (tripLoop lo1024 barSite barDecl) 32 one 1) == spent
#guard outcome (runText (tripLoop lo1024 barSite barDecl) 48 one 1) == spent
#guard outcome (runText (tripLoop lo1024 mmaSite mmaDecl) 32 one 1) == spent
#guard outcome (runText (tripLoop lo1024 mmaSite mmaDecl) 64 one 1) == spent
#guard outcome (runText (midTrip lo1024 barSite barDecl) 32 one 1) == spent
#guard outcome (runText (midTrip lo1024 barSite barDecl) 48 one 1) == spent
#guard outcome (runText (tripLoop2 lo1024 barSite barDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (tripLoop2 lo1024 barSite barDecl) 48 one 1) == "ok [(some 7)]"
#guard outcome (runText (tripLoop2 lo1024 mmaSite mmaDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (tripLoop2 lo1024 mmaSite mmaDecl) 64 one 1) == "ok [(some 7)]"
#guard outcome (runText (twoPos lo1024 barSite barDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (twoPos lo1024 barSite barDecl) 48 one 1) == "ok [(some 7)]"
#guard outcome (runText (twoPos lo1024 mmaSite mmaDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (twoPos lo1024 mmaSite mmaDecl) 64 one 1) == "ok [(some 7)]"
#guard sameAt Thread.decisions (tripLoop lo1024 barSite barDecl) 32 32
#guard sameAt Thread.decisions (tripLoop lo1024 barSite barDecl) 48 48
#guard refused barW (outcome (runText (tripLoop2 lo16 barSite barDecl) 32 one 1))
#guard refused barW (outcome (runText (tripLoop2 lo16 barSite barDecl) 48 one 1))
#guard refused mmaW (outcome (runText (tripLoop2 lo16 mmaSite mmaDecl) 32 one 1))
#guard refused mmaW (outcome (runText (tripLoop2 lo16 mmaSite mmaDecl) 64 one 1))
#guard !sameAt oldKey (tripLoop2 lo16 barSite barDecl) 32 32
#guard !sameAt oldKey (tripLoop2 lo16 barSite barDecl) 48 48

/-! The control of `topInf`'s four refusals, on its graph at their sizes: with `lo1024` every
thread reaches the site at every iteration. Each run is released at each iteration until the
phases are spent (`spent`, `Grid.run`'s outcome when its ten phases end with threads left; a
refusal at the release would be `Fault.unsupported` with `barW` or `mmaW`), and before the first
release the threads of the barrier's block, and the first warp for `mma`, wait at one
instruction with one value of `Thread.decisions` (`sameAt`). -/

#guard outcome (runText (topInf lo1024 barSite barDecl) 32 one 1) == spent
#guard outcome (runText (topInf lo1024 barSite barDecl) 48 one 1) == spent
#guard outcome (runText (topInf lo1024 mmaSite mmaDecl) 32 one 1) == spent
#guard outcome (runText (topInf lo1024 mmaSite mmaDecl) 64 one 1) == spent
#guard sameAt Thread.decisions (topInf lo1024 barSite barDecl) 32 32
#guard sameAt Thread.decisions (topInf lo1024 barSite barDecl) 48 48
#guard sameAt Thread.decisions (topInf lo1024 mmaSite mmaDecl) 32 32
#guard sameAt Thread.decisions (topInf lo1024 mmaSite mmaDecl) 64 32


/-! ### Cycles that contain the site -/

/-- A cycle that contains the site: block `h` (`%i` counts its spins) branches to `b` once
`%i >= %sp` and back to itself before, or, with `latch`, through a block `l` that branches back;
block `b` holds the collective's call `site` (declaration `decls`) and branches to the end when
`tid < 1024` (every thread of these blocks) and back to `h` otherwise. `sp` defines `%sp`. In `h:
if p then b else h`, `b: site; if done then exit else h`, block `b` post-dominates `h`. With
`twoEntries`, the entry block branches to `h` when `tid < 1024` (every thread of these blocks)
and to `b` otherwise, so the cycle `{h, b}` has two entries, `h` and `b`. -/
def spin (sp site decls : String) (latch : Bool := false) (twoEntries : Bool := false) :
    String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %nt = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()\n" ++ sp ++
  (if twoEntries then "    %c = icmp ult i32 %t, 1024\n    br i1 %c, label %h, label %b\n"
    else "    br label %h\n") ++
  "  h:\n\
    %i = phi i32 [ 0, %entry ], [ %i1, " ++ (if latch then "%l" else "%h") ++ " ], [ 0, %b ]\n\
    %i1 = add i32 %i, 1\n\
    %p = icmp uge i32 %i, %sp\n\
    br i1 %p, label %b, label " ++ (if latch then "%l" else "%h") ++ "\n" ++
  (if latch then "  l:\n    br label %h\n" else "") ++
  "  b:\n" ++ site ++
  "    %done = icmp ult i32 %t, 1024\n\
    br i1 %done, label %exit, label %h\n\
  exit:\n" ++ store0 ++ tail decls

/-- Threads from 16 on spin once at `h` before they reach `b`, the others not at all. -/
def splitSp : String := "    %hi = icmp uge i32 %t, 16\n    %sp = select i1 %hi, i32 1, i32 0\n"

/-- Every thread spins `ntid / 32` times. -/
def evenSp : String := "    %sp = lshr i32 %nt, 5\n"

/-- `spin` with two entries (`twoEntries`). -/
def spin2 (sp site decls : String) : String := spin sp site decls (twoEntries := true)

/-- A strided loop before the site, which it does not contain: `for i in range(tid, 40, ntid)`,
then the collective's call `site` (declaration `decls`); the threads take different numbers of
iterations. -/
def strided (site decls : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %nt = call i32 @llvm.nvvm.read.ptx.sreg.ntid.x()\n\
    br label %loop\n\
  loop:\n\
    %i = phi i32 [ %t, %entry ], [ %i1, %body ]\n\
    %c = icmp ult i32 %i, 40\n\
    br i1 %c, label %body, label %site\n\
  body:\n\
    %i1 = add i32 %i, %nt\n\
    br label %loop\n\
  site:\n" ++ site ++ store0 ++ tail decls

/-- A loop over two tiles whose header `tile` is not the site's block and which contains the
site: each tile runs an inner loop `inner` once for even threads and twice for odd ones, then
block `after` holds the collective's call `site` (declaration `decls`) and goes to the next tile.
The inner cycle does not contain the site. -/
def tiles (site decls : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %odd = and i32 %t, 1\n\
    %lim = add i32 %odd, 1\n\
    br label %tile\n\
  tile:\n\
    %j = phi i32 [ 0, %entry ], [ %j1, %after ]\n\
    %m = icmp ult i32 %j, 2\n\
    br i1 %m, label %inner, label %exit\n\
  inner:\n\
    %k = phi i32 [ 0, %tile ], [ %k1, %inner ]\n\
    %k1 = add i32 %k, 1\n\
    %ci = icmp ult i32 %k1, %lim\n\
    br i1 %ci, label %inner, label %after\n\
  after:\n" ++ site ++
  "    %j1 = add i32 %j, 1\n\
    br label %tile\n\
  exit:\n" ++ store0 ++ tail decls

/-- Two cycles through the site's block, one inside the other: `h: br j`, `j: br b`, block `b`
holds the collective's call `site` (declaration `decls`), counts its visits in `%c1` and branches
to `a` at the first and to the end at the second, and `a: if p then h else j`, where `p` is the
condition `%p`. Block `b` post-dominates `a`. The cycle `{h, j, b, a}` has the entry `h`; once its
edge `a -> h` is cut, `a` is a control dependence of `b`, and the cycle `{j, b, a}` that is left
has the entry `j`, whose cut, of `a -> j`, leaves `a` no successor but the cut's end. With `p`
true for some threads only, they reach `b` the second time at the next iteration of the outer
cycle and the others at the next of the inner one. -/
def reenter (p site decls : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    br label %h\n\
  h:\n\
    %ch = phi i32 [ 0, %entry ], [ %c1, %a ]\n\
    br label %j\n\
  j:\n\
    %cj = phi i32 [ %ch, %h ], [ %c1, %a ]\n\
    br label %b\n\
  b:\n" ++ site ++
  "    %c1 = add i32 %cj, 1\n\
    %done = icmp eq i32 %c1, 2\n\
    br i1 %done, label %exit, label %a\n\
  a:\n\
    %p = " ++ p ++ "\n\
    br i1 %p, label %h, label %j\n\
  exit:\n" ++ store0 ++ tail decls

/-- `reenter` with the threads below 16 back to `h` and the others to `j`. -/
def splitRe (site decls : String) : String := reenter "icmp ult i32 %t, 16" site decls

/-- `reenter` with every thread of these blocks back to `h`. -/
def evenRe (site decls : String) : String := reenter "icmp ult i32 %t, 1024" site decls

/-- The conditions (`Func.ctrlDeps`) of the block named `blk` of the kernel of text `src`, by
name; `none` when the import fails or there is no such block. -/
def condsOf (src blk : String) : Option (List String) := do
  let .ok prog := importBytes (Target.nvptx.layoutLine ++ src).toUTF8 | none
  let fn ← prog.module.funcs.find? (some ·.name == prog.kernels.head?)
  let l ← fn.names.toList.idxOf? blk
  return (fn.ctrlDeps l).map fun d => fn.names.getD d "?"

/-! At the conditions: the site's block `b` in the cycle `{h, b}` has its own branch as its control
dependence (it post-dominates `h`) and `h`'s once the edges `h -> h` and `b -> h` into the
cycle's entry are cut; with the latch, the same. -/

#guard condsOf (spin splitSp barSite barDecl) "b" == some ["b", "h"]
#guard condsOf (spin splitSp barSite barDecl true) "b" == some ["b", "h"]
/-! At the conditions: the strided loop adds none to the site after it; the tiles loop adds its
header's, and its inner loop none. -/

#guard condsOf (strided barSite barDecl) "site" == some []
#guard condsOf (tiles barSite barDecl) "after" == some ["tile"]
/-! At the conditions: in `reenter`, `b`'s own branch and `a`'s, a control dependence of `b` in
the first round's cut graph only. -/

#guard condsOf (splitRe barSite barDecl) "b" == some ["b", "a"]

/-! At the release: threads that spin a different number of times before the site are refused,
for the barrier and for `mma` (half of a warp's lanes spin once more), with and without the latch,
at two sizes each. -/

#guard refused barW (outcome (runText (spin splitSp barSite barDecl) 32 one 1))
#guard refused barW (outcome (runText (spin splitSp barSite barDecl) 48 one 1))
#guard refused mmaW (outcome (runText (spin splitSp mmaSite mmaDecl) 32 one 1))
#guard refused mmaW (outcome (runText (spin splitSp mmaSite mmaDecl) 64 one 1))
#guard refused barW (outcome (runText (spin splitSp barSite barDecl true) 32 one 1))
#guard refused barW (outcome (runText (spin splitSp barSite barDecl true) 48 one 1))
#guard refused mmaW (outcome (runText (spin splitSp mmaSite mmaDecl true) 32 one 1))
#guard refused mmaW (outcome (runText (spin splitSp mmaSite mmaDecl true) 64 one 1))
/-! At the release: the same cycle with every thread spinning `ntid / 32` times, the strided loop
before the site and the tiles loop are released, the barrier and `mma`, at two sizes each. -/

#guard outcome (runText (spin evenSp barSite barDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (spin evenSp barSite barDecl) 48 one 1) == "ok [(some 7)]"
#guard outcome (runText (spin evenSp mmaSite mmaDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (spin evenSp mmaSite mmaDecl) 64 one 1) == "ok [(some 7)]"
#guard outcome (runText (strided barSite barDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (strided barSite barDecl) 48 one 1) == "ok [(some 7)]"
#guard outcome (runText (strided mmaSite mmaDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (strided mmaSite mmaDecl) 64 one 1) == "ok [(some 7)]"
#guard outcome (runText (tiles barSite barDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (tiles barSite barDecl) 48 one 1) == "ok [(some 7)]"
#guard outcome (runText (tiles mmaSite mmaDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (tiles mmaSite mmaDecl) 64 one 1) == "ok [(some 7)]"
/-! At the release: threads that reach the site the second time, some at the next iteration of
the outer cycle and the others at the next of the inner one (`splitRe`), are refused, for the
barrier and for `mma` (half of a warp's lanes on each side), at two sizes each. -/

#guard refused barW (outcome (runText (splitRe barSite barDecl) 32 one 1))
#guard refused barW (outcome (runText (splitRe barSite barDecl) 48 one 1))
#guard refused mmaW (outcome (runText (splitRe mmaSite mmaDecl) 32 one 1))
#guard refused mmaW (outcome (runText (splitRe mmaSite mmaDecl) 64 one 1))
/-! At the release: the same kernel with every thread taking the same path (`evenRe`) is
released, the barrier and `mma`, at two sizes each. -/

#guard outcome (runText (evenRe barSite barDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (evenRe barSite barDecl) 48 one 1) == "ok [(some 7)]"
#guard outcome (runText (evenRe mmaSite mmaDecl) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (evenRe mmaSite mmaDecl) 64 one 1) == "ok [(some 7)]"

/-! ### Cycles with several entries -/

/-- The words of the refusal of the collective `what` ("aligned barrier" or "mma") at block `blk`
of `@k`, in a cycle with several entries. -/
def irrW (what blk : String) : String :=
  s!"{what} in a cycle with several entries (function @k, block %{blk})"

/-- Outcome `o` is the barrier's refusal at block `blk` of `@k`, in a cycle with several
entries. -/
def barI (blk o : String) : Bool := refused (irrW "aligned barrier" blk) o

/-- Outcome `o` is the `mma`'s refusal at block `blk` of `@k`, in a cycle with several entries. -/
def mmaI (blk o : String) : Bool := refused (irrW "mma" blk) o

/-- A cycle `{A, C, B}` with three entries, `A` and `C` from `E` and `B` from the entry block:
`entry: if tid < 1024 then E else B`, `E: if tid < 16 then A else C`, `A: br C`, `C: br B`, and
block `B` holds the collective's call `site` (declaration `decls`) and branches to the end when
`tid < 1024` and back to `A` otherwise. Every thread of these blocks goes to `E`; the threads below
16 reach `B` through `A` and `C`, the others through `C` only, once each. -/
def twoPaths (site decls : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %c = icmp ult i32 %t, 1024\n\
    br i1 %c, label %E, label %B\n\
  E:\n\
    %p = icmp ult i32 %t, 16\n\
    br i1 %p, label %A, label %C\n\
  A:\n\
    br label %C\n\
  C:\n\
    br label %B\n\
  B:\n" ++ site ++
  "    %done = icmp ult i32 %t, 1024\n\
    br i1 %done, label %exit, label %A\n\
  exit:\n" ++ store0 ++ tail decls

/-- A cycle `{A, I, B}` with two entries, `A` and `B`, around an inner loop: `entry: if tid < 1024
then A else B`, `A: br I`, `I` (once for even threads, twice for odd ones) `if again then I else
B`, and block `B` holds the collective's call `site` (declaration `decls`) and branches to the end
when `tid < 1024` and back to `A` otherwise. -/
def innerTwo (site decls : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %odd = and i32 %t, 1\n\
    %lim = add i32 %odd, 1\n\
    %c = icmp ult i32 %t, 1024\n\
    br i1 %c, label %A, label %B\n\
  A:\n\
    br label %I\n\
  I:\n\
    %k = phi i32 [ 0, %A ], [ %k1, %I ]\n\
    %k1 = add i32 %k, 1\n\
    %ci = icmp ult i32 %k1, %lim\n\
    br i1 %ci, label %I, label %B\n\
  B:\n" ++ site ++
  "    %done = icmp ult i32 %t, 1024\n\
    br i1 %done, label %exit, label %A\n\
  exit:\n" ++ store0 ++ tail decls

/-- One pass through a cycle `{h, b}` with two entries, every thread on the same path:
`entry: if tid < 1024 then h else b`, `h: br b`, and block `b` holds the collective's call `site`
(declaration `decls`) and branches to the end when `tid < 1024` and back to `h` otherwise; every
thread of these blocks goes `entry`, `h`, `b`, end. -/
def pass2 (site decls : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    %c = icmp ult i32 %t, 1024\n\
    br i1 %c, label %h, label %b\n\
  h:\n\
    br label %b\n\
  b:\n" ++ site ++
  "    %done = icmp ult i32 %t, 1024\n\
    br i1 %done, label %exit, label %h\n\
  exit:\n" ++ store0 ++ tail decls

/-- `pass2` with the barrier in `@f`, called from block `b`. -/
def pass2Call : String :=
  "define void @f() #0 {\n" ++ barSite ++ "  ret void\n}\n" ++
  pass2 "    call void @f()\n" barDecl

/-! At the conditions: in each of these cycles with several entries, the site's block's own
branch and the entry block's, a control dependence of the site's block once the cycle is cut; no
other block of the cycle is added (`h` of `spin2`, `I` of `innerTwo`), nor `E` of `twoPaths`,
outside the cycle, whose decision sends the threads to two of its entries. -/

#guard condsOf (spin2 splitSp barSite barDecl) "b" == some ["b", "entry"]
#guard condsOf (twoPaths barSite barDecl) "B" == some ["B", "entry"]
#guard condsOf (innerTwo barSite barDecl) "B" == some ["B", "entry"]
#guard condsOf (pass2 barSite barDecl) "b" == some ["b", "entry"]

/-! At the release: in a cycle with several entries the barrier and `mma` are refused whatever the
decisions, the fault naming the function and the block: threads that spin a different number of
times (`spin2` with `splitSp`), threads that reach the site once each through different entries
(`twoPaths`), threads that run an inner loop a different number of times (`innerTwo`), and paths
every thread takes alike (`spin2` with `evenSp`, `pass2`), at two sizes each; with the barrier in
a callee called from the cycle's block, the caller's function and block are named
(`pass2Call`). -/

#guard barI "b" (outcome (runText (spin2 splitSp barSite barDecl) 32 one 1))
#guard barI "b" (outcome (runText (spin2 splitSp barSite barDecl) 48 one 1))
#guard mmaI "b" (outcome (runText (spin2 splitSp mmaSite mmaDecl) 32 one 1))
#guard mmaI "b" (outcome (runText (spin2 splitSp mmaSite mmaDecl) 64 one 1))
#guard barI "b" (outcome (runText (spin2 evenSp barSite barDecl) 32 one 1))
#guard barI "b" (outcome (runText (spin2 evenSp barSite barDecl) 48 one 1))
#guard mmaI "b" (outcome (runText (spin2 evenSp mmaSite mmaDecl) 32 one 1))
#guard mmaI "b" (outcome (runText (spin2 evenSp mmaSite mmaDecl) 64 one 1))
#guard barI "B" (outcome (runText (twoPaths barSite barDecl) 32 one 1))
#guard barI "B" (outcome (runText (twoPaths barSite barDecl) 48 one 1))
#guard mmaI "B" (outcome (runText (twoPaths mmaSite mmaDecl) 32 one 1))
#guard mmaI "B" (outcome (runText (twoPaths mmaSite mmaDecl) 64 one 1))
#guard barI "B" (outcome (runText (innerTwo barSite barDecl) 32 one 1))
#guard barI "B" (outcome (runText (innerTwo barSite barDecl) 48 one 1))
#guard mmaI "B" (outcome (runText (innerTwo mmaSite mmaDecl) 32 one 1))
#guard mmaI "B" (outcome (runText (innerTwo mmaSite mmaDecl) 64 one 1))
#guard barI "b" (outcome (runText (pass2 barSite barDecl) 32 one 1))
#guard barI "b" (outcome (runText (pass2 barSite barDecl) 48 one 1))
#guard mmaI "b" (outcome (runText (pass2 mmaSite mmaDecl) 32 one 1))
#guard mmaI "b" (outcome (runText (pass2 mmaSite mmaDecl) 64 one 1))
#guard barI "b" (outcome (runText pass2Call 32 one 1))
#guard barI "b" (outcome (runText pass2Call 48 one 1))

/-! ### A second entry from a block the entry block does not reach -/

/-- A cycle `{H, B}` entered at `H` from the entry block and at `B` from a block `dead`:
`H: br B`, block `B` holds the collective's call `site` (declaration `decls`) and branches to the
end at its second visit and back to `H` otherwise, `dead: br B`. Without `reach` no block branches
to `dead`, which the entry block does not reach; with `reach` the entry block branches to `dead`
when `tid >= 1024`, which no thread of these blocks does. Every thread of these blocks goes
`entry`, `H`, `B`, `H`, `B`, end. -/
def deadIn (site decls : String) (reach : Bool) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++
  (if reach then "    %c = icmp ult i32 %t, 1024\n    br i1 %c, label %H, label %dead\n"
    else "    br label %H\n") ++
  "  H:\n\
    %i = phi i32 [ 0, %entry ], [ %j, %B ]\n\
    %i1 = add i32 %i, 1\n\
    br label %B\n\
  dead:\n\
    br label %B\n\
  B:\n\
    %j = phi i32 [ %i1, %H ], [ 2, %dead ]\n" ++ site ++
  "    %d = icmp eq i32 %j, 2\n\
    br i1 %d, label %exit, label %H\n\
  exit:\n" ++ store0 ++ tail decls

/-! At the conditions: a block the entry block does not reach is no condition and no entry (the
reachable graph, `ctrlScan`), so the conditions of `B` are its own branch, as in the cycle
without `dead`; with `dead` reachable, `B` is a second entry and the entry block's branch is a
condition of `B` once the cycle is cut. At the release: the barrier and `mma` at `B` are released
when the entry block does not reach `dead`, the stored word checked, and refused, the fault naming
the function and the block, when it does, at two sizes each. -/

#guard condsOf (deadIn barSite barDecl false) "B" == some ["B"]
#guard condsOf (deadIn barSite barDecl true) "B" == some ["B", "entry"]
#guard outcome (runText (deadIn barSite barDecl false) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (deadIn barSite barDecl false) 48 one 1) == "ok [(some 7)]"
#guard outcome (runText (deadIn mmaSite mmaDecl false) 32 one 1) == "ok [(some 7)]"
#guard outcome (runText (deadIn mmaSite mmaDecl false) 64 one 1) == "ok [(some 7)]"
#guard barI "B" (outcome (runText (deadIn barSite barDecl true) 32 one 1))
#guard barI "B" (outcome (runText (deadIn barSite barDecl true) 48 one 1))
#guard mmaI "B" (outcome (runText (deadIn mmaSite mmaDecl true) 32 one 1))
#guard mmaI "B" (outcome (runText (deadIn mmaSite mmaDecl true) 64 one 1))

/-! ### Branches on an undefined condition -/

/-- `br i1 v` to block `a` or to the end; `a` goes to the end. -/
def brOn (v : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    br i1 " ++ v ++ ", label %a, label %e\n\
  a:\n\
    br label %e\n\
  e:\n" ++ store0 ++ tail ""

/-- `switch i32 v` to block `a` on 0, else to the end; `a` goes to the end. -/
def switchOn (v : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    switch i32 " ++ v ++ ", label %e [ i32 0, label %a ]\n\
  a:\n\
    br label %e\n\
  e:\n" ++ store0 ++ tail ""

/-- Outcome `o` is the undefined behavior (`Fault.ub`) whose message has `w`. -/
def undefined (w : String) (o : String) : Bool :=
  o.startsWith "MojoProof.Sem.Fault.ub" && (o.splitOn w).length > 1

/-! At the thread's step: `br` and `switch` on `undef` are undefined behavior, as on poison (the
control), and a defined condition runs. -/

#guard undefined "branch on undef" (outcome (runText (brOn "undef") 32 one 1))
#guard undefined "branch on poison" (outcome (runText (brOn "poison") 32 one 1))
#guard outcome (runText (brOn "true") 32 one 1) == "ok [(some 7)]"
#guard undefined "switch on undef" (outcome (runText (switchOn "undef") 32 one 1))
#guard undefined "switch on poison" (outcome (runText (switchOn "poison") 32 one 1))
#guard outcome (runText (switchOn "0") 32 one 1) == "ok [(some 7)]"

end MojoProofTest.AlignedRelease
