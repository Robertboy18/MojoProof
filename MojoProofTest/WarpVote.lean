import MojoProofTest.Eval

/-!
# The warp barrier and the warp votes, by evaluation

Every test runs a kernel through the grid evaluator (`runText`: `Grid.start`, then `Grid.run`, on
one block, with a buffer of 64 bytes as `%0`, a data race in the trace a failure) and checks the
words it stores or its fault. The declarations carry the attribute groups of the breadth sweep's
files (tests/sweep's compiler, Mojo 1.3.0.dev2026112705): `convergent nocallback nounwind` on
`llvm.nvvm.bar.warp.sync`, and `convergent nocallback nounwind memory(inaccessiblemem: readwrite)`
on the votes, so the importer reads the forms the sweep refused before `Intrinsic.warp`.

* `vote.sync` (`warpRes`; PTX ISA 9.5, section 9.7.15.10) on 40 threads, a whole warp and a warp
  of 8 lanes cut by the block (`voteKernel`): with the predicate `%tid.x mod 3 = 0` the ballot of
  the first warp has the bits `j` with `j mod 3 = 0` below 32, and the second warp's the bits 1, 4
  and 7 (its lanes 32 + 1, 32 + 4, 32 + 7), "A thread not specified in membermask will contribute
  a 0" read over the lanes that exist; `all` is 0, `any` 1 and `uni` 0; with the predicate
  `%tid.x < 64`, true at every lane, `all` and `uni` are 1; with `%tid.x > 100`, false at every
  lane, `any` is 0. Lane 0 of each warp stores its warp's seven results.
* `bar.warp.sync` (`Grid.fire`; PTX ISA 9.5, section 9.7.15.2) on 64 threads, two whole warps
  (`syncKernel`): every lane waits at the barrier and is released, and 14 lanes store 7 after it. On
  40 threads the second warp has 8 lanes in the block and is refused ("warp cut by its block of
  threads"), and on 48 threads, 16 lanes, with the same whole message: the full mask names lanes
  that never reach the barrier, and section 9.7.15.2 waits for "all threads corresponding to
  membermask"; the votes on the same 40 threads complete, since section 9.7.15.10 waits for the
  non-exited ones only.
* The limit of the race check: lanes that store, pass a warp barrier and read another lane's word
  (`syncComm`, the pattern section 9.7.15.2's example shows) are a data race for the race check,
  which orders accesses by block barriers only; the warp barrier logs no event.
* The refusals: a partial member mask (`0xffff`) is unsupported; lanes of one warp at two
  different warp-barrier sites (`syncSplit`, even and odd lanes) are unsupported ("lanes of a warp
  at different collectives"); a vote of a poison predicate is unsupported; at "sm_60" both
  instructions are refused with this library's sm_70 (the convergence Notes of sections 9.7.15.2
  and 9.7.15.10).
-/

namespace MojoProofTest.WarpVote

open MojoProof MojoProof.LLVM MojoProof.Sem

/-- The sweep files' declarations of the warp barrier and the four votes, with their attribute
groups. -/
def decls : String :=
  "declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
  declare void @llvm.nvvm.bar.warp.sync(i32) #5\n\
  declare i32 @llvm.nvvm.vote.ballot.sync(i32, i1) #6\n\
  declare i1 @llvm.nvvm.vote.all.sync(i32, i1) #6\n\
  declare i1 @llvm.nvvm.vote.any.sync(i32, i1) #6\n\
  declare i1 @llvm.nvvm.vote.uni.sync(i32, i1) #6\n\
  attributes #5 = { convergent nocallback nounwind }\n\
  attributes #6 = { convergent nocallback nounwind memory(inaccessiblemem: readwrite) }\n"

/-- The kernel at the `"target-cpu"` `cpu` whose entry block is `body` (it starts after `%t`,
`%tid.x`, is read), with the declarations `decls`. -/
def kernelAt (cpu body : String) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %t = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n" ++ body ++ "}\n" ++ decls ++
  "attributes #0 = { \"target-cpu\"=\"" ++ cpu ++ "\" }\n"

/-- The store of the `i32` register `r` to word `%base + j` of the buffer. -/
def storeAt (j : Nat) (r : String) : String :=
  s!"  %i{j} = add i32 %base, {j}\n\
  %p{j} = getelementptr i32, ptr addrspace(1) %0, i32 %i{j}\n\
  store i32 {r}, ptr addrspace(1) %p{j}, align 4\n"

/-- The votes: every lane votes on `%tid.x mod 3 = 0` (ballot, all, any, uni), on
`%tid.x < 64` (all, uni) and on `%tid.x > 100` (any); lane 0 of warp `w` stores the seven results
(the `i1`s as `0` or `1`) to words `7 w` to `7 w + 6`. -/
def voteKernel (cpu : String) : String :=
  kernelAt cpu ("  %m = urem i32 %t, 3\n\
    %p = icmp eq i32 %m, 0\n\
    %q = icmp ult i32 %t, 64\n\
    %r = icmp ugt i32 %t, 100\n\
    %b = call i32 @llvm.nvvm.vote.ballot.sync(i32 -1, i1 %p)\n\
    %a1 = call i1 @llvm.nvvm.vote.all.sync(i32 -1, i1 %p)\n\
    %y1 = call i1 @llvm.nvvm.vote.any.sync(i32 -1, i1 %p)\n\
    %u1 = call i1 @llvm.nvvm.vote.uni.sync(i32 -1, i1 %p)\n\
    %a2 = call i1 @llvm.nvvm.vote.all.sync(i32 -1, i1 %q)\n\
    %u2 = call i1 @llvm.nvvm.vote.uni.sync(i32 -1, i1 %q)\n\
    %y3 = call i1 @llvm.nvvm.vote.any.sync(i32 -1, i1 %r)\n\
    %w = udiv i32 %t, 32\n\
    %lane = urem i32 %t, 32\n\
    %first = icmp eq i32 %lane, 0\n\
    br i1 %first, label %st, label %exit\n\
  st:\n\
    %base = mul i32 %w, 7\n\
    %za1 = zext i1 %a1 to i32\n\
    %zy1 = zext i1 %y1 to i32\n\
    %zu1 = zext i1 %u1 to i32\n\
    %za2 = zext i1 %a2 to i32\n\
    %zu2 = zext i1 %u2 to i32\n\
    %zy3 = zext i1 %y3 to i32\n" ++
    storeAt 0 "%b" ++ storeAt 1 "%za1" ++ storeAt 2 "%zy1" ++ storeAt 3 "%zu1" ++
    storeAt 4 "%za2" ++ storeAt 5 "%zu2" ++ storeAt 6 "%zy3" ++
    "  br label %exit\n\
  exit:\n\
    ret void\n")

/-- At the `"target-cpu"` `cpu`, every lane passes a warp barrier of member mask `mask`; the
lanes below 14 then store 7 to word `%tid.x`. -/
def syncKernel (mask : String := "-1") (cpu : String := "sm_80") : String :=
  kernelAt cpu ("  call void @llvm.nvvm.bar.warp.sync(i32 " ++ mask ++ ")\n\
    %lo = icmp ult i32 %t, 14\n\
    br i1 %lo, label %st, label %exit\n\
  st:\n\
    %p = getelementptr i32, ptr addrspace(1) %0, i32 %t\n\
    store i32 7, ptr addrspace(1) %p, align 4\n\
    br label %exit\n\
  exit:\n\
    ret void\n")

/-- The lanes below 16 store `%tid.x` to word `%tid.x`, every lane passes a warp barrier, and the
lanes below 8 read word `%tid.x + 8` and store it to word `%tid.x`. -/
def syncComm : String :=
  kernelAt "sm_80" "  %lo = icmp ult i32 %t, 16\n\
    br i1 %lo, label %st, label %bar\n\
  st:\n\
    %p = getelementptr i32, ptr addrspace(1) %0, i32 %t\n\
    store i32 %t, ptr addrspace(1) %p, align 4\n\
    br label %bar\n\
  bar:\n\
    call void @llvm.nvvm.bar.warp.sync(i32 -1)\n\
    %lo8 = icmp ult i32 %t, 8\n\
    br i1 %lo8, label %rd, label %exit\n\
  rd:\n\
    %t8 = add i32 %t, 8\n\
    %q = getelementptr i32, ptr addrspace(1) %0, i32 %t8\n\
    %v = load i32, ptr addrspace(1) %q, align 4\n\
    %p2 = getelementptr i32, ptr addrspace(1) %0, i32 %t\n\
    store i32 %v, ptr addrspace(1) %p2, align 4\n\
    br label %exit\n\
  exit:\n\
    ret void\n"

/-- The even lanes pass one warp barrier and the odd lanes another. -/
def syncSplit : String :=
  kernelAt "sm_80" "  %par = and i32 %t, 1\n\
    %ev = icmp eq i32 %par, 0\n\
    br i1 %ev, label %a, label %b\n\
  a:\n\
    call void @llvm.nvvm.bar.warp.sync(i32 -1)\n\
    br label %exit\n\
  b:\n\
    call void @llvm.nvvm.bar.warp.sync(i32 -1)\n\
    br label %exit\n\
  exit:\n\
    ret void\n"

/-- A vote of a poison predicate. -/
def votePoison : String :=
  kernelAt "sm_80" "  %a = call i1 @llvm.nvvm.vote.all.sync(i32 -1, i1 poison)\n\
    ret void\n"

/-- The ballot word of lanes `0` to `n - 1` voting `j mod 3 = 0` at lane `j` of a warp whose
first thread is `off`. -/
def ballot (off n : Nat) : Nat :=
  ((List.range n).filter fun j => (off + j) % 3 = 0).foldl (fun a j => a + 2 ^ j) 0

/-- The tests, each with the words or the fault it must give; returns the failures. -/
def tests : Array String :=
  let one (p : Val) : List Val := [p]
  let lib (i sec : String) := s!"{i} in @k, which this library admits at sm_70 or higher only, \
    its restriction beyond PTX's sm_30 (PTX ISA 9.5 section {sec})"
  checkWords "votes on 40 threads"
    ([ballot 0 32, 0, 1, 0, 1, 1, 0] ++ [ballot 32 8, 0, 1, 0, 1, 1, 0])
    (runText (voteKernel "sm_80") 40 one 14) ++
  checkWords "warp barrier on 64 threads" (List.replicate 14 7) (runText (syncKernel) 64 one 14) ++
  checkFault "warp barrier in a warp cut by the block"
    "bar.warp.sync with the full member mask in a warp cut by its block of threads"
    (runText (syncKernel) 40 one 14) ++
  checkFault "lanes communicating across a warp barrier" "data race" (runText syncComm 32 one 16) ++
  checkFault "partial member mask" "warp barrier or vote with a partial member mask"
    (runText (syncKernel "65535") 32 one 14) ++
  checkFault "two warp barrier sites" "lanes of a warp at different collectives"
    (runText syncSplit 32 one 0) ++
  checkFault "vote of poison" "vote of a predicate that is not defined"
    (runText votePoison 32 one 0) ++
  checkFault "warp barrier at sm_60" (lib "@llvm.nvvm.bar.warp.sync" "9.7.15.2")
    (runText (syncKernel "-1" "sm_60") 32 one 0) ++
  checkFault "votes at sm_60" (lib "@llvm.nvvm.vote.ballot.sync" "9.7.15.10")
    (runText (voteKernel "sm_60") 32 one 0)

-- On 48 threads the second warp has lanes 0-15 in the block: the full member mask is refused,
-- the whole message checked
#guard (match runText syncKernel 48 (fun p => [p]) 14 with
  | .error e => e
  | .ok _ => "runs") = err (.unsupported "bar.warp.sync with the full member mask in a warp cut \
    by its block of threads (PTX ISA 9.7.15.2 waits for all threads of the member mask)")

-- the ballot words of the two warps
#guard ballot 0 32 = 0x49249249 ∧ ballot 32 8 = 146

/--
info: failures: #[]
-/
#guard_msgs in
#eval IO.println s!"failures: {tests}"

end MojoProofTest.WarpVote
