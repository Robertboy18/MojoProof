import MojoProofTest.Eval
import MojoProof.Kernels.Apart

/-!
# The cluster registers, by evaluation and by the kernel

The cluster registers of PTX ISA 9.5, sections 10.12 to 10.17 (`SReg.clusterid`,
`SReg.nclusterid`, `SReg.clusterCtaid`, `SReg.clusterNctaid`, `SReg.ctarank`, `SReg.nctarank`),
read from a launch's clusters (`Launch.cluster`, `Launch.env`).

* The importer reads the six registers' declarations as the breadth sweep's files write them
  (`range(i32 0, 256)` on `cluster.ctarank`, `range(i32 1, -2147483648)` on `cluster.nctaid.x`,
  `range(i32 0, 65535)` on `cluster.ctaid.y`, with the attribute group the files give them), and
  only at their LLVM names: `cluster.ctarank` with no dimension, `cluster.ctaid.x` with one;
  `cluster.ctarank.x` and `cluster.ctaid` are no intrinsic (`Intrinsic.ofDecl`).
* `regKernel` stores four registers of each block's one thread at the block's four words; on a
  grid of 4 blocks with clusters of 2 (`runText`'s `cluster`), at "sm_100a" with "+ptx88", the
  corpus files' target, block `b` stores `%clusterid.x = b / 2`, `%cluster_ctaid.x = b % 2`,
  `%cluster_ctarank = b % 2` and `%nclusterid.x = 2`, and `%cluster_nctaid.x = 2`,
  `%cluster_nctaid.y = 1`, `%cluster_nctarank = 2` and `%cluster_ctaid.y = 0`; with no cluster
  (the default, sides 1) block `b` is its own cluster: `b, 0, 0, 4`. The table of minimums
  (`Intrinsic.minTarget`: "Requires sm_90 or higher", "Introduced in PTX ISA version 7.8") makes
  the kernel unsupported at "sm_80" and "sm_89" with "+ptx78", and it runs at "sm_90" with
  "+ptx78" (a module at sm_90 is at PTX ISA version 7.8 or higher, `Module.ptxBound`).
* By the kernel (`decide`), on the valid launch `L3` of a grid of 4 by 2 by 2 blocks of one
  thread with clusters of 2 by 2 by 1: thread 13 (block `(1, 1, 1)`) is in cluster `(0, 0, 1)` of
  `(2, 1, 2)`, at `(1, 1, 0)` in it, of rank `1 + 2 * 1 = 3` of 4.
* The twins of `Launch.Valid`'s three cluster fields, each a launch outside it where
  `Launch.sreg_bound`'s conclusion fails: clusters of 2 on a grid of 1 (the sides do not divide)
  and clusters of side 0 give `%nclusterid.x = 0`, below its least value 1; clusters of 512 blocks
  give block 300 the rank 300, beyond 256.
-/

namespace MojoProofTest.Cluster

open MojoProof MojoProof.LLVM MojoProof.Sem

/-- The declaration of the special register `name` (`llvm.nvvm.read.ptx.sreg.<name>`) with
return attributes `ret`, in the attribute group `#1`. -/
def decl (name ret : String) : String :=
  s!"declare {ret} i32 @llvm.nvvm.read.ptx.sreg.{name}() #1\n"

/-- The kernel at the `"target-cpu"` `cpu` and `"target-features"` `feat` whose one thread of
block `b` (`%ctaid.x`) stores the four registers `regs` (name and return attributes) at words
`4 b` to `4 b + 3` of its buffer, in order; the declarations in the attribute group the breadth
sweep's files give the special registers. -/
def regKernel (cpu feat : String) (regs : List (String × String)) : String :=
  let calls := String.join ((regs.zipIdx.map fun ((n, _), i) =>
    s!"  %r{i} = call i32 @llvm.nvvm.read.ptx.sreg.{n}()\n"))
  let stores := String.join ((regs.zipIdx.map fun (_, i) =>
    s!"  %p{i} = getelementptr inbounds i32, ptr addrspace(1) %q, i64 {i}\n" ++
      s!"  store i32 %r{i}, ptr addrspace(1) %p{i}, align 4\n"))
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
  entry:\n\
    %b = call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n" ++ calls ++
  "  %o = shl i32 %b, 2\n\
    %w = zext i32 %o to i64\n\
    %q = getelementptr inbounds i32, ptr addrspace(1) %0, i64 %w\n" ++ stores ++
  "  ret void\n\
  }\n" ++ decl "ctaid.x" "noundef range(i32 0, 2147483647)" ++
  String.join ((regs.map fun (n, r) => decl n r)) ++
  "attributes #0 = { \"target-cpu\"=\"" ++ cpu ++ "\" \"target-features\"=\"" ++ feat ++ "\" }\n\
  attributes #1 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }\n"

/-- `%clusterid.x`, `%cluster_ctaid.x`, `%cluster_ctarank` and `%nclusterid.x`, with the sweep
files' attributes where they have the register. -/
def idRegs : List (String × String) :=
  [("clusterid.x", ""), ("cluster.ctaid.x", "noundef range(i32 0, 2147483647)"),
    ("cluster.ctarank", "noundef range(i32 0, 256)"), ("nclusterid.x", "")]

/-- `%cluster_nctaid.x`, `%cluster_nctaid.y`, `%cluster_nctarank` and `%cluster_ctaid.y`. -/
def sizeRegs : List (String × String) :=
  [("cluster.nctaid.x", "noundef range(i32 1, -2147483648)"), ("cluster.nctaid.y", ""),
    ("cluster.nctarank", ""), ("cluster.ctaid.y", "noundef range(i32 0, 65535)")]

/-- The words a run stored, as numbers (`none` for a value that is no word). -/
def words (vs : List Val) : Option (List Nat) :=
  vs.mapM fun | .bits _ b => some b.toNat | _ => none

/-- The run of `regKernel cpu feat regs` on `blocks` blocks of one thread with clusters of
`cx` blocks in `x`: the 16 words of the buffer, or the failure. -/
def run (cpu feat : String) (regs : List (String × String)) (blocks cx : Nat) :
    Except String (Option (List Nat)) :=
  (runText (regKernel cpu feat regs) 1 (fun b => [b]) 16 (blocks := blocks)
    (cluster := fun | .x => cx | _ => 1)).map words

/-- The tests of `regKernel`, each with the words it must store, or `none` for a run that must be
unsupported at its target; returns the failures. -/
def kernelTests : Array String := Id.run do
  let rows : List (String × Except String (Option (List Nat)) × Option (List Nat)) :=
    [("ids, clusters of 2", run "sm_100a" "+ptx88,+sm_100a" idRegs 4 2,
        some [0, 0, 0, 2, 0, 1, 1, 2, 1, 0, 0, 2, 1, 1, 1, 2]),
      ("sizes, clusters of 2", run "sm_100a" "+ptx88,+sm_100a" sizeRegs 4 2,
        some [2, 1, 2, 0, 2, 1, 2, 0, 2, 1, 2, 0, 2, 1, 2, 0]),
      ("ids, no cluster", run "sm_100a" "+ptx88,+sm_100a" idRegs 4 1,
        some [0, 0, 0, 4, 1, 0, 0, 4, 2, 0, 0, 4, 3, 0, 0, 4]),
      ("ids at sm_90, +ptx78", run "sm_90" "+ptx78" idRegs 4 2,
        some [0, 0, 0, 2, 0, 1, 1, 2, 1, 0, 0, 2, 1, 1, 1, 2]),
      ("ids at sm_80", run "sm_80" "+ptx78" idRegs 4 2, none),
      ("ids at sm_89", run "sm_89" "+ptx78" idRegs 4 2, none)]
  let mut out := #[]
  for (name, got, want) in rows do
    match got, want with
    | .ok (some ws), some w => if ws != w then out := out.push s!"{name}: {ws}"
    | .error e, some _ => out := out.push s!"{name}: {e}"
    | .error e, none =>
      if !(e.splitOn "requires sm_90").length > 1 && !(e.splitOn "version").length > 1 then
        out := out.push s!"{name}: {e}"
    | .ok _, none => out := out.push s!"{name}: ran"
    | .ok none, some _ => out := out.push s!"{name}: no words"
  return out

/-- info: kernel failures: #[] -/
#guard_msgs in
#eval IO.println s!"kernel failures: {kernelTests}"

-- the importer reads each register at its LLVM name, with a dimension or with none
#guard Intrinsic.ofDecl "llvm.nvvm.read.ptx.sreg.cluster.ctarank" (.int 32) [] ==
  some (.sreg .ctarank .x)
#guard Intrinsic.ofDecl "llvm.nvvm.read.ptx.sreg.cluster.nctarank" (.int 32) [] ==
  some (.sreg .nctarank .x)
#guard Intrinsic.ofDecl "llvm.nvvm.read.ptx.sreg.cluster.ctaid.y" (.int 32) [] ==
  some (.sreg .clusterCtaid .y)
#guard Intrinsic.ofDecl "llvm.nvvm.read.ptx.sreg.nclusterid.z" (.int 32) [] ==
  some (.sreg .nclusterid .z)
#guard Intrinsic.ofDecl "llvm.nvvm.read.ptx.sreg.cluster.ctarank.x" (.int 32) [] == none
#guard Intrinsic.ofDecl "llvm.nvvm.read.ptx.sreg.cluster.ctaid" (.int 32) [] == none

/-- A grid of 4 by 2 by 2 blocks of one thread, with clusters of 2 by 2 by 1 blocks. -/
def L3 : Launch where
  grid := fun | .x => 4 | _ => 2
  block := fun _ => 1
  cluster := fun | .z => 1 | _ => 2

/-- `L3` is valid (`Launch.valid`, decided). -/
theorem L3_valid : L3.Valid := Launch.Valid.of_valid (by decide)

/-- Thread 13 of `L3`, block `(1, 1, 1)`, is in cluster `(0, 0, 1)` of `(2, 1, 2)`, at
`(1, 1, 0)` in its cluster of `(2, 2, 1)`, of rank 3 of 4. -/
theorem L3_thread13 :
    ((L3.env 13).sreg .clusterid .x, (L3.env 13).sreg .clusterid .y,
      (L3.env 13).sreg .clusterid .z) = (0, 0, 1) ∧
    ((L3.env 13).sreg .nclusterid .x, (L3.env 13).sreg .nclusterid .y,
      (L3.env 13).sreg .nclusterid .z) = (2, 1, 2) ∧
    ((L3.env 13).sreg .clusterCtaid .x, (L3.env 13).sreg .clusterCtaid .y,
      (L3.env 13).sreg .clusterCtaid .z) = (1, 1, 0) ∧
    ((L3.env 13).sreg .clusterNctaid .x, (L3.env 13).sreg .clusterNctaid .y,
      (L3.env 13).sreg .clusterNctaid .z) = (2, 2, 1) ∧
    (L3.env 13).sreg .ctarank .x = 3 ∧ (L3.env 13).sreg .nctarank .x = 4 := by
  decide

/-- A grid of 1 block of one thread with clusters of `c` blocks in `x`. -/
def oneBlock (c : Nat) : Launch where
  grid := fun _ => 1
  block := fun _ => 1
  cluster := fun | .x => c | _ => 1

/-- A grid of 512 blocks of one thread in `x`, one cluster of all of them. -/
def wide : Launch where
  grid := fun | .x => 512 | _ => 1
  block := fun _ => 1
  cluster := fun | .x => 512 | _ => 1

/-- **Twin of `Launch.Valid.cluster_dvd`**: with clusters of 2 blocks on a grid of 1 block (the
sides do not divide; every other field of `Launch.Valid` holds), `%nclusterid.x` is 0, below its
least value. -/
theorem nclusterid_below_of_not_dvd :
    ((oneBlock 2).env 0).sreg .nclusterid .x < SReg.lo .nclusterid := by
  decide

/-- **Twin of `Launch.Valid.cluster_pos`**: with clusters of side 0 in `x`, `%nclusterid.x` is 0,
below its least value. -/
theorem nclusterid_below_of_zero :
    ((oneBlock 0).env 0).sreg .nclusterid .x < SReg.lo .nclusterid := by
  decide

/-- **Twin of `Launch.Valid.cluster_le`**: with clusters of 512 blocks (the grid's 512 blocks in
`x`), thread 300's `%cluster_ctarank` is 300, not below 256. -/
theorem ctarank_beyond : SReg.hi .ctarank .x ≤ (wide.env 300).sreg .ctarank .x := by
  decide

end MojoProofTest.Cluster
