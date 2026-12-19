import MojoProof.LLVM.Syntax

/-!
# Supported intrinsics

The intrinsic families the subset supports. This table is the single source of truth: the importer
accepts a declared callee only if `Intrinsic.ofDecl` recognizes it, and the semantics gives meaning
to exactly these families. Each family generates its LLVM name (with LLVM's type mangling for
overloaded intrinsics) and its signature from its parameters, so a declaration is recognized only
if both its name and its signature are the ones LLVM defines for that family member.

Families: the PTX special registers `%tid`, `%ntid`, `%ctaid`, `%nctaid`, `%clusterid`,
`%nclusterid`, `%cluster_ctaid`, `%cluster_nctaid` (x, y, z), `%cluster_ctarank`,
`%cluster_nctarank` and `%laneid`, `%tid` and `%ctaid` also under their AMDGPU names
(`Intrinsic.amdName`: `llvm.amdgcn.workitem.id.*` and `llvm.amdgcn.workgroup.id.*`);
the block barrier; the named barriers with a thread count and the cluster barrier (`Bar`:
`barrier.cta.sync` and `barrier.cta.arrive` with a count, `barrier.cluster.arrive` and
`barrier.cluster.wait`, each with and without `.aligned`); warp shuffles; the warp reductions
`redux.sync`; the warp barrier `bar.warp.sync`, the warp votes `vote.sync` (`all`, `any`, `uni`,
`ballot`) and `elect.sync`; integer
`smax`/`smin`/`umax`/`umin` and float `maxnum`/`minnum` on scalars and vectors;
`rsqrt.approx.ftz.f` and `rcp.approx.ftz.f`; the approximate `ex2`, `lg2` and `sqrt` on binary32
(`Approx`); the conversions of two 8-bit floats (E4M3 or E5M2)
to two halves and of two floats to two 8-bit floats; lifetime markers; `vector.reduce.and`,
`vector.extract`, `stepvector`; `ctlz`, `cttz` and `ctpop` on integers and integer vectors;
`fabs` on floats and float vectors, and NVVM's `fabs` at its six types; grid
dependency control; `cp.async` commit and waits (`cp.async.wait.group`, `cp.async.wait.all`);
`ldmatrix` `m8n8.x4`; the tensor-core `mma` at the shapes and input types of `Mma.table`, those
the PTX ISA lists whose names the importer decodes; `prefetch.tensormap` at a generic address
(given a meaning only into a live block of the constant space, on a target of sm_90 or higher);
the mbarrier family (`Mbar`: `mbarrier.init`, `mbarrier.arrive`, mbarrier.arrive.expect_tx,
`cp.async.mbarrier.arrive` with and without `.noinc`, and fence.mbarrier_init); the async proxy
(`Bulk`: the proxy fence fence.proxy.async, the bulk copies cp.async.bulk between global and
shared memory, the bulk prefetch to L2, the tensor copies in tile mode, and the bulk async-group's
commit and wait); `trap`; and the pure intrinsics of `Pure`: `nvvm.prmt`, `vector.insert`, the
integer reductions `vector.reduce.or`/`xor`/`add`/`mul`, `is.fpclass`, `vector.interleave<k>`
and `vector.deinterleave<k>` (k from 2 to 8), `vector.splice.left` and `.right`, `copysign` and
`assume`.

This module defines data and executable checks; it proves nothing.
-/

namespace MojoProof.LLVM

/-- A grid dimension. -/
inductive Dim
  /-- The `x` dimension. -/
  | x
  /-- The `y` dimension. -/
  | y
  /-- The `z` dimension. -/
  | z
  deriving DecidableEq, Repr, Inhabited

/-- PTX special registers read by `llvm.nvvm.read.ptx.sreg`: thread index, block size, block
index, grid size, and the cluster registers of PTX ISA 9.5, sections 10.12 to 10.17 (a cluster is
a group of blocks of the grid, section 2.2.2). All but `ctarank` and `nctarank` have a dimension;
those two are scalars (`SReg.scalar`). -/
inductive SReg
  /-- `%tid`, the thread's index in its block. -/
  | tid
  /-- `%ntid`, the number of threads of a block. -/
  | ntid
  /-- `%ctaid`, the block's index in the grid. -/
  | ctaid
  /-- `%nctaid`, the number of blocks of the grid. -/
  | nctaid
  /-- `%clusterid`, "Cluster identifier within a grid" (PTX ISA 9.5, section 10.12). -/
  | clusterid
  /-- `%nclusterid`, "Number of cluster identifiers per grid" (section 10.13). -/
  | nclusterid
  /-- `%cluster_ctaid`, "CTA identifier within a cluster" (section 10.14). -/
  | clusterCtaid
  /-- `%cluster_nctaid`, "Number of CTA identifiers per cluster" (section 10.15). -/
  | clusterNctaid
  /-- `%cluster_ctarank`, "CTA identifier in a cluster across all dimensions" (section 10.16). -/
  | ctarank
  /-- `%cluster_nctarank`, "Number of CTA identifiers in a cluster across all dimensions"
  (section 10.17). -/
  | nctarank
  deriving DecidableEq, Repr, Inhabited

/-- The special registers with no dimension, `%cluster_ctarank` and `%cluster_nctarank` (PTX ISA
9.5, sections 10.16 and 10.17: each a `.u32`, where the others are `.v4.u32` vectors): their
intrinsic's name has no dimension suffix (`Intrinsic.name`). -/
def SReg.scalar : SReg → Bool
  | .ctarank | .nctarank => true
  | _ => false

/-- Warp shuffle modes: the lane each lane reads, from the shuffle's operands `b` (the lane or the
offset, the third argument, mod 32) and `c` (the clamp and the segment mask, the fourth), as
`shflSource` (MojoProof/Sem/Grid.lean) computes it; a lane whose source is out of range reads
itself. -/
inductive Shfl
  /-- `bfly`: lane `i` reads lane `i ^ b` (butterfly). -/
  | bfly
  /-- `idx`: every lane reads lane `b` of its segment. -/
  | idx
  /-- `up`: lane `i` reads lane `i - b`. -/
  | up
  /-- `down`: lane `i` reads lane `i + b`. -/
  | down
  deriving DecidableEq, Repr, Inhabited

/-- The operations of the warp reduction `redux.sync` (PTX ISA 9.5, section 9.7.15.13), as LLVM's
NVVM intrinsics `llvm.nvvm.redux.sync.<op>` name them: on 32-bit integers the sum, the signed or
unsigned minimum or maximum and the bitwise and, or and exclusive or; on binary32 the minimum or
maximum, of the absolute values when `abs` (`.abs`), with a NaN input giving a NaN when `nan`
(`.NaN`). The section's syntax: "redux.sync.op.type dst, src, membermask;" with ".op = {.add,
.min, .max}" and ".type = {.u32, .s32}"; "redux.sync.op.b32 dst, src, membermask;" with ".op =
{.and, .or, .xor}"; and "redux.sync.op{.abs.}{.NaN}.f32 dst, src, membermask;" with ".op = { .min,
.max }". -/
inductive Redux
  /-- `add`: the sum, "For the .add operation result is truncated to 32 bits". -/
  | add
  /-- `and`: the bitwise and. -/
  | and
  /-- `or`: the bitwise or. -/
  | or
  /-- `xor`: the bitwise exclusive or. -/
  | xor
  /-- `min`, `max` (`signed`, `.s32`) or `umin`, `umax` (`.u32`): the least or greatest word. -/
  | minmax (signed max : Bool)
  /-- `fmin` or `fmax` (`max`), `.abs` when `abs`, `.NaN` when `nan`, on binary32. -/
  | fminmax (max abs nan : Bool)
  deriving DecidableEq, Repr, Inhabited

/-- Every operation of `Redux`: the four of `add`, `and`, `or`, `xor`, the four integer minimums
and maximums and the eight binary32 forms. -/
def Redux.all : List Redux :=
  let bools := [false, true]
  [.add, .and, .or, .xor] ++ bools.flatMap (fun s => bools.map (.minmax s ·)) ++
    bools.flatMap fun m => bools.flatMap fun a => bools.map (.fminmax m a ·)

/-- The suffix of the NVVM intrinsic's name after `llvm.nvvm.redux.sync.`: `add`, `and`, `or`,
`xor`, `min`, `max`, `umin`, `umax`, and `fmin` or `fmax` with `.abs` and `.NaN` as given. -/
def Redux.suffix : Redux → String
  | .add => "add" | .and => "and" | .or => "or" | .xor => "xor"
  | .minmax s m => s!"{if s then "" else "u"}{if m then "max" else "min"}"
  | .fminmax m a n =>
    s!"f{if m then "max" else "min"}{if a then ".abs" else ""}{if n then ".NaN" else ""}"

/-- The LLVM name of the NVVM intrinsic of reduction `o`, `llvm.nvvm.redux.sync.<suffix>`
(`Redux.suffix`), the name `Intrinsic.name` gives `Intrinsic.redux o`. -/
def Redux.llvmName (o : Redux) : String := "llvm.nvvm.redux.sync." ++ o.suffix

/-- The type the reduction reads and writes: `float` for the binary32 forms, else `i32`. -/
def Redux.ty : Redux → Ty
  | .fminmax .. => .fp .float
  | _ => .int 32

/-- The warp collectives over a member mask other than the shuffles: the warp barrier, the four
forms of `vote.sync` and `elect.sync` (PTX ISA 9.5, sections 9.7.15.2, 9.7.15.10 and 9.7.15.15).
Each takes the member mask first; a vote takes the lane's predicate second. -/
inductive WarpOp
  /-- `bar.warp.sync`, "Barrier synchronization for threads in a warp" (section 9.7.15.2). -/
  | sync
  /-- `vote.sync.all.pred`: "True if source predicate is True for all non-exited threads in
  membermask" (section 9.7.15.10). -/
  | all
  /-- `vote.sync.any.pred`: "True if source predicate is True for some thread in membermask". -/
  | any
  /-- `vote.sync.uni.pred`: "True if source predicate has the same value in all non-exited
  threads in membermask". -/
  | uni
  /-- `vote.sync.ballot.b32`: "copies the predicate from each thread in membermask into the
  corresponding bit position of destination register d, where the bit position corresponds to the
  thread's lane id". -/
  | ballot
  /-- `elect.sync d|p, membermask` (section 9.7.15.15): "elect.sync elects one predicated active
  leader thread from among a set of threads specified by membermask. laneid of the elected thread
  is returned in the 32-bit destination operand d"; "The predicate destination p is set to True
  for the leader thread, and False for all other threads"; "Election of a leader thread happens
  deterministically, i.e. the same leader thread is elected for the same membermask every time";
  "The mandatory .sync qualifier indicates that elect causes the executing thread to wait until
  all threads in the membermask execute the elect instruction before resuming execution". Its
  NVVM intrinsic, `{i32, i1} @llvm.nvvm.elect.sync(i32 %membermask)`, returns the two in that
  order (LLVM's NVPTX usage: "The laneid of the elected thread is captured in the i32 return
  value. The i1 return value is set to True for the leader thread and False for all the other
  threads"). This library does not choose the elected lane: the grid refuses the release
  (`MojoProof.Sem.warpRes`). -/
  | elect
  deriving DecidableEq, Repr, Inhabited

/-- An 8-bit float format of PTX's `cvt` (PTX ISA 9.5, section 9.7.10.24: `.f8x2type = { .e4m3x2,
.e5m2x2 }`), each the OCP 8-bit format of its name. -/
inductive F8
  /-- E4M3: 4 exponent bits, 3 fraction bits, no infinity, `S.1111.111` the NaN. -/
  | e4m3
  /-- E5M2: 5 exponent bits, 2 fraction bits, with infinities and NaNs as in IEEE 754. -/
  | e5m2
  deriving DecidableEq, Repr, Inhabited

/-- The name of two 8-bit floats of a format in PTX's and NVVM's spelling, `e4m3x2` or
`e5m2x2`. -/
def F8.x2 : F8 → String
  | .e4m3 => "e4m3x2"
  | .e5m2 => "e5m2x2"

/-- An approximate binary32 function of PTX that flushes subnormal inputs and results (`.ftz`)
and that NVVM has as an intrinsic of one `float` operand (PTX ISA 9.5, section 9.7.3: `ex2`,
9.7.3.21; `lg2`, 9.7.3.20; `sqrt`, 9.7.3.15). The semantics gives each the words its section's
error bound and table of special inputs allow (MojoProof/Sem/Approx.lean). -/
inductive Approx
  /-- `ex2.approx.ftz.f32`: "Raise 2 to the power a". -/
  | ex2
  /-- `lg2.approx.ftz.f32`: "Determine the log2 of a". -/
  | lg2
  /-- `sqrt.approx.ftz.f32`: "Compute sqrt(a)". -/
  | sqrt
  deriving DecidableEq, Repr, Inhabited

/-- Every approximate function. -/
def Approx.all : List Approx := [.ex2, .lg2, .sqrt]

/-- The PTX instruction of an approximate function, as an inline-assembly template spells it. -/
def Approx.ptx : Approx → String
  | .ex2 => "ex2.approx.ftz.f32"
  | .lg2 => "lg2.approx.ftz.f32"
  | .sqrt => "sqrt.approx.ftz.f32"

/-- The PTX ISA 9.5 section of an approximate function. -/
def Approx.sec : Approx → String
  | .ex2 => "9.7.3.21"
  | .lg2 => "9.7.3.20"
  | .sqrt => "9.7.3.15"

/-- NVVM's name of the intrinsic of an approximate function, as the LLVM that Mojo
1.3.0.dev2026111705 ships names it (read from its `libLLVM.so`): `llvm.nvvm.lg2.approx.ftz.f`
and `llvm.nvvm.sqrt.approx.ftz.f`, and `llvm.nvvm.ex2.approx.ftz`, overloaded on its float type,
at `float` (LangRef, "Intrinsic Functions": an overloaded intrinsic's name carries its types,
`.f32` for `float`). -/
def Approx.llvmName : Approx → String
  | .ex2 => "llvm.nvvm.ex2.approx.ftz.f32"
  | .lg2 => "llvm.nvvm.lg2.approx.ftz.f"
  | .sqrt => "llvm.nvvm.sqrt.approx.ftz.f"

/-- Input types of tensor-core `mma`. -/
inductive MmaTy
  /-- `tf32`, TensorFloat-32, held in 32-bit registers. -/
  | tf32
  /-- `bf16`, bfloat16, two to a 32-bit register. -/
  | bf16
  /-- `f16`, IEEE binary16, two to a `<2 x half>` register. -/
  | f16
  /-- `f64`, IEEE binary64. -/
  | f64
  deriving DecidableEq, Repr, Inhabited

/-- A tensor-core `mma` of shape `m × n × k`, row-major A and column-major B, with input type `ab`
and accumulator type `cd`. -/
structure Mma where
  /-- The `mma` of shape `m × n × k` with input type `ab` and accumulator type `cd`. -/
  mk ::
  /-- The number of rows of A and of the accumulator. -/
  m : Nat
  /-- The number of columns of B and of the accumulator. -/
  n : Nat
  /-- The number of columns of A and of rows of B. -/
  k : Nat
  /-- The input type of A and B. -/
  ab : MmaTy
  /-- The accumulator type of C and D. -/
  cd : FloatTy
  deriving DecidableEq, Repr, Inhabited

/-- Element width in bits of an `mma` input type. -/
def MmaTy.bits : MmaTy → Nat
  | .tf32 => 32 | .bf16 => 16 | .f16 => 16 | .f64 => 64

/-- The register type that carries `mma` inputs: 32-bit registers packing 16-bit elements, `double`
for `f64`. -/
def MmaTy.reg : MmaTy → Ty
  | .tf32 | .bf16 => .int 32
  | .f16 => .vec 2 (.fp .half)
  | .f64 => .fp .double

private def MmaTy.regBits (t : MmaTy) : Nat := if t = .f64 then 64 else 32

/-- The type suffix of an `mma` name: the input type, or `d.c` accumulator types for `f16`. -/
private def Mma.suffix (v : Mma) : Option String :=
  match v.ab, v.cd with
  | .tf32, .float => some "tf32"
  | .bf16, .float => some "bf16"
  | .f16, .float => some "f32.f32"
  | .f64, .double => some "f64"
  | _, _ => none

/-- Per-lane register counts of A, B and C (= D) under PTX's warp-wide fragment layout:
an `r × c` fragment of `b`-bit elements in `R`-bit registers is `r c b / (32 R)` registers. -/
def Mma.regs (v : Mma) : Nat × Nat × Nat :=
  let rb := v.ab.regBits
  (v.m * v.k * v.ab.bits / (32 * rb), v.k * v.n * v.ab.bits / (32 * rb), v.m * v.n / 32)

/-- The shapes and types of `mma` the importer accepts: those the PTX ISA lists for
`mma.sync.aligned` (version 9.5, section 9.7.16.5.14, the syntax of `.m8n8k4`, `.m16n8k4`,
`.m16n8k8` and `.m16n8k16`) with an input type and accumulator the names decode
(`Mma.ofName?`): f16 inputs with f32 accumulators at `m16n8k8` and `m16n8k16`; tf32 at
`m16n8k4` and `m16n8k8`; bf16 at `m16n8k8` and `m16n8k16`; f64 at `m8n8k4`, `m16n8k4`,
`m16n8k8` and `m16n8k16`. The ISA also lists `m8n8k4` with f16 inputs, whose fragments are the
quad pairs' (section 9.7.16.5.1) and do not have `Mma.regs`' register counts; it is not in the
table. -/
def Mma.table : List Mma :=
  [⟨16, 8, 8, .f16, .float⟩, ⟨16, 8, 16, .f16, .float⟩, ⟨16, 8, 4, .tf32, .float⟩,
    ⟨16, 8, 8, .tf32, .float⟩, ⟨16, 8, 8, .bf16, .float⟩, ⟨16, 8, 16, .bf16, .float⟩,
    ⟨8, 8, 4, .f64, .double⟩, ⟨16, 8, 4, .f64, .double⟩, ⟨16, 8, 8, .f64, .double⟩,
    ⟨16, 8, 16, .f64, .double⟩]

/-- The `mma` is one the importer accepts: it is in `Mma.table`. -/
def Mma.ok (v : Mma) : Bool := Mma.table.contains v

/-- A letter followed by a decimal number, at the front of `cs`. -/
private def tagged (c : Char) : List Char → Option (Nat × List Char)
  | c' :: cs =>
    if c' = c then
      (String.ofList (cs.takeWhile Char.isDigit)).toNat?.map (·, cs.dropWhile Char.isDigit)
    else none
  | [] => none

/-- Read the name `llvm.nvvm.mma.mMnNkK.row.col.<suffix>` back into an `mma`. -/
def Mma.ofName? (s : String) : Option Mma := do
  let cs := s.toList
  guard (cs.take 14 = "llvm.nvvm.mma.".toList)
  let (m, cs) ← tagged 'm' (cs.drop 14)
  let (n, cs) ← tagged 'n' cs
  let (k, cs) ← tagged 'k' cs
  let (ab, cd) ← match String.ofList cs with
    | ".row.col.tf32" => some (MmaTy.tf32, FloatTy.float)
    | ".row.col.bf16" => some (.bf16, .float)
    | ".row.col.f32.f32" => some (.f16, .float)
    | ".row.col.f64" => some (.f64, .double)
    | _ => none
  return { m, n, k, ab, cd }

/-- The members of the mbarrier family (PTX ISA 9.5, section 9.7.15.16: "mbarrier is a barrier
created in shared memory"; "An mbarrier object is an opaque object in memory which can be
initialized and invalidated using : mbarrier.init mbarrier.inval"), each by the NVVM intrinsic
Mojo's kernels declare for it. The object each takes is an 8-byte `.b64` object of the `.shared`
space (section 9.7.15.16.1), here a pointer of address space 3. What each does to the object's
phases and counts is `MojoProof.Sem.MbarState` (MojoProof/Sem/Mbarrier.lean). -/
inductive Mbar
  /-- `llvm.nvvm.mbarrier.init.p3(ptr addrspace(3) addr, i32 count, i32 immarg layout)`, PTX's
  `mbarrier.init{.layout}.shared::cta.b64 [addr], count` (section 9.7.15.16.12): "initializes the
  mbarrier object at the location specified by the address operand addr with the unsigned 32-bit
  integer count". The third operand selects the `.layout` qualifier (docs/TRUST.md, T27, for
  which value names which layout). -/
  | init
  /-- `llvm.nvvm.mbarrier.arrive.shared(ptr addrspace(3) addr)`, PTX's
  `mbarrier.arrive.shared.b64 state, [addr]` (section 9.7.15.16.16): "A thread executing
  mbarrier.arrive performs an arrive-on operation on the mbarrier object", with count 1 ("If the
  count argument is not specified, then it defaults to 1"), and returns the opaque `i64` state
  "capturing the phase of the mbarrier object prior to the arrive-on operation". -/
  | arrive
  /-- `llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta(ptr addrspace(3) addr, i32 tx)`,
  PTX's `mbarrier.arrive.expect_tx.release.cta.shared::cta.b64 state, [addr], tx` (section
  9.7.15.16.16): "The optional qualifier .expect_tx specifies that an expect-tx operation is
  performed prior to the arrive-on operation"; "When both qualifiers .arrive and .expect_tx are
  specified, then the count argument of the arrive-on operation is assumed to be 1". -/
  | arriveExpectTx
  /-- `llvm.nvvm.cp.async.mbarrier.arrive.shared(ptr addrspace(3) addr)`, PTX's
  `cp.async.mbarrier.arrive.shared.b64 [addr]` (section 9.7.15.16.18): "Causes an arrive-on
  operation to be triggered by the system on the mbarrier object upon the completion of all prior
  cp.async operations initiated by the executing thread"; without `.noinc`, "the pending count of
  the mbarrier object is incremented by 1 prior to the asynchronous arrive-on operation". -/
  | cpArrive
  /-- `llvm.nvvm.cp.async.mbarrier.arrive.noinc.shared(ptr addrspace(3) addr)`, the same with
  `.noinc` (section 9.7.15.16.18): "When the .noinc modifier is specified, the increment to the
  pending count of the mbarrier object is not performed". -/
  | cpArriveNoinc
  /-- `llvm.nvvm.fence.mbarrier_init.release.cluster()`, PTX's
  `fence.mbarrier_init.release.cluster` (section 9.7.15.4): "When .op_restrict is
  .mbarrier_init, the synchronizing effect of the fence only applies to the prior mbarrier.init
  operations executed by the same thread on mbarrier objects in .shared::cta state space". -/
  | fenceInit
  deriving DecidableEq, Repr, Inhabited

/-- The barriers of the PTX ISA other than the block barrier (`Intrinsic.barrier`), each by its
NVVM intrinsic, with and without `.aligned`: the named barriers with a thread count (PTX ISA 9.5,
section 9.7.15.1: "barrier{.cta}.sync{.aligned} a{, b};", "barrier{.cta}.arrive{.aligned} a, b;";
"Each CTA instance has sixteen barriers numbered 0..15"; "Operand b specifies the number of
threads participating in the barrier"; "When a barrier completes, the waiting threads are
restarted without delay, and the barrier is reinitialized so that it can be immediately reused")
and the two halves of the cluster barrier (section 9.7.15.3:
"barrier.cluster.arrive{.sem}{.aligned};", "barrier.cluster.wait{.acquire}{.aligned};"; "When
all non-exited threads in the cluster have executed barrier.cluster.arrive, the barrier completes
and is automatically reinitialized"). Each is a sync point: a thread stops at it for the grid
layer, which faults there (`MojoProof.Sem.Grid.fire`, `MojoProof.Sem.barFault`): undefined
behavior at an undefined barrier number or thread count, a number past 15 or a count that is not
a multiple of 32, unsupported otherwise, since the grid holds no barrier's arrival count. -/
inductive Bar
  /-- `llvm.nvvm.barrier.cta.sync.count(i32 %id, i32 %n)`, `.aligned.count` when `aligned`: PTX's
  `barrier.cta.sync{.aligned} a, b`. LLVM's NVPTX usage: "the '.count' suffix indicates that only
  the threads specified by the %n operand should participate in the barrier"; the `.sync` forms
  "cause the executing thread to wait for non-exited threads of all other warps participating in
  the barrier to arrive". -/
  | sync (aligned : Bool)
  /-- `llvm.nvvm.barrier.cta.arrive.count(i32 %id, i32 %n)`, `.aligned.count` when `aligned`:
  PTX's `barrier.cta.arrive{.aligned} a, b`, which "does not cause executing thread to wait for
  threads of other participating warps" (section 9.7.15.1). -/
  | arrive (aligned : Bool)
  /-- `llvm.nvvm.barrier.cluster.arrive()`, with `.relaxed` when `relaxed` and `.aligned` when
  `aligned`: PTX's `barrier.cluster.arrive{.relaxed}{.aligned}`, which "marks warps' arrival at
  barrier without causing executing thread to wait for threads of other participating warps"
  (section 9.7.15.3); "If the optional .sem qualifier is absent for barrier.cluster.arrive,
  .release is assumed by default", and ".relaxed ... specifies that there are no memory ordering
  and visibility guarantees provided for the memory accesses performed prior to
  barrier.cluster.arrive". -/
  | clusterArrive (relaxed aligned : Bool)
  /-- `llvm.nvvm.barrier.cluster.wait()`, `.aligned` when `aligned`: PTX's
  `barrier.cluster.wait{.aligned}`, which "causes the executing thread to wait for all non-exited
  threads of the cluster to perform barrier.cluster.arrive" and "guarantees that when it completes
  the execution, memory accesses (except asynchronous operations) requested, in program order,
  prior to the preceding barrier.cluster.arrive by all threads in the cluster are complete and
  visible to the executing thread" (section 9.7.15.3). -/
  | clusterWait (aligned : Bool)
  deriving DecidableEq, Repr, Inhabited

/-- The LLVM name of a barrier of `Bar`, its qualifiers in LLVM's order. -/
def Bar.llvmName : Bar → String
  | .sync a => "llvm.nvvm.barrier.cta.sync" ++ (if a then ".aligned" else "") ++ ".count"
  | .arrive a => "llvm.nvvm.barrier.cta.arrive" ++ (if a then ".aligned" else "") ++ ".count"
  | .clusterArrive r a =>
    "llvm.nvvm.barrier.cluster.arrive" ++ (if r then ".relaxed" else "") ++
      (if a then ".aligned" else "")
  | .clusterWait a => "llvm.nvvm.barrier.cluster.wait" ++ (if a then ".aligned" else "")

/-- Every barrier of `Bar`: the two named-barrier forms and the three cluster-barrier forms, each
with and without `.aligned`. -/
def Bar.all : List Bar :=
  [false, true].flatMap fun a =>
    [.sync a, .arrive a, .clusterArrive false a, .clusterArrive true a, .clusterWait a]

/-- The state spaces a proxy fence of the async proxy may name (PTX ISA 9.5, section 9.7.15.4,
`.proxykind = { .alias, .async, .async.global, .async.shared::{cta, cluster} }`): "The memory
ordering is limited only to operations performed on objects in the state space specified. If no
state space is specified, then the memory ordering applies on all state spaces." -/
inductive ProxySpace
  /-- No state space: `fence.proxy.async`, every state space. -/
  | all
  /-- `.global`. -/
  | global
  /-- `.shared::cta`. -/
  | sharedCta
  /-- `.shared::cluster`. -/
  | sharedCluster
  deriving DecidableEq, Repr, Inhabited

/-- The operations of the async proxy the importer reads (PTX ISA 9.5, section 9.7.10.28.2: "The
cp{.reduce}.async.bulk operations are performed in the asynchronous proxy (or async proxy)";
section 8.6: "async-proxy and tensormap-proxy accesses by .async.bulk operations"), each by the
NVVM intrinsic LLVM's NVPTX usage declares for it (the commit and the wait, which it does not
declare, as the corpus declares them, at :426 and :429 of
tests/sweep/483e1348/test_grouped_nvfp4_quantization_pdl_grouped_quantize_dynamic_scaled_async_fp4_kernel_81b8054e.nvptx.ll):
the proxy fence, the bulk copies between global and shared memory, the bulk prefetch to L2, the
tensor copies in tile mode, and the bulk async-group's commit and wait. The `.relaxed`, `.bytemask`, `im2col`,
`gather4`, `scatter4`, `reduce` and property-override forms are not members. What the semantics
gives each is `MojoProof.Sem.intrinsic` (MojoProof/Sem/Thread.lean). -/
inductive Bulk
  /-- `llvm.nvvm.fence.proxy.async[.global|.shared_cta|.shared_cluster]()`, PTX's
  `fence.proxy.async[.global|.shared::cta|.shared::cluster]` (section 9.7.15.4): "Value .async of
  the .proxykind qualifier specifies that the memory ordering is established between the async
  proxy and the generic proxy". -/
  | fence (sp : ProxySpace)
  /-- `llvm.nvvm.cp.async.bulk.global.to.shared.cta(ptr addrspace(3) dst, ptr addrspace(3) mbar,
  ptr addrspace(1) src, i32 size, i32 ibl, i32 ibr, i64 ch, i1 flag_ch, i1 flag_oob, i32
  flag_valid_pattern)`, PTX's `cp.async.bulk.shared::cta.global.mbarrier::complete_tx::bytes`
  (section 9.7.10.28.4.1): "a non-blocking instruction which initiates an asynchronous bulk-copy
  operation from the location specified by source address operand srcMem to the location
  specified by destination address operand dstMem"; "The complete-tx operation, with
  completeCount argument equal to amount of data copied in bytes, will be performed on the
  mbarrier object specified by the operand mbar". -/
  | toShared
  /-- `llvm.nvvm.cp.async.bulk.global.to.shared.cluster.<i16|i32>(ptr addrspace(7) dst, ptr
  addrspace(3) mbar, ptr addrspace(1) src, i32 size, <i16|i32> mc, i64 ch, i1 flag_mc, i1
  flag_ch, i32 flag_valid_pattern)`, the `i32` multicast mask when `mc32`: PTX's
  `cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes` (section 9.7.10.28.4.1). -/
  | toCluster (mc32 : Bool)
  /-- `llvm.nvvm.cp.async.bulk.shared.cta.to.global(ptr addrspace(1) dst, ptr addrspace(3) src,
  i32 size, i64 ch, i1 flag_ch)`, PTX's `cp.async.bulk.global.shared::cta.bulk_group` (section
  9.7.10.28.4.1): "The modifier .bulk_group specifies that the cp.async.bulk variant uses bulk
  async-group based completion mechanism". -/
  | toGlobal
  /-- `llvm.nvvm.cp.async.bulk.prefetch.L2(ptr addrspace(1) src, i32 size, i64 ch, i1 flag_ch)`,
  PTX's `cp.async.bulk.prefetch.L2.global` (section 9.7.10.28.4.3): "Provides a hint to the system
  to initiate the asynchronous prefetch of data to the cache". -/
  | prefetch
  /-- `llvm.nvvm.cp.async.bulk.tensor.g2s.tile.<d>d.<i16|i32>(ptr addrspace(7) dst, ptr
  addrspace(3) bar, ptr tensor_map, i32 d0, ..., <i16|i32> mc, i64 ch, i1 flag_mc, i1 flag_ch, i32
  cta_group, i32 flag_valid_pattern)` at `d` coordinates, the `i32` mask when `mc32`: PTX's
  `cp.async.bulk.tensor.<d>d.shared::cluster.global.tile` (section 9.7.10.28.5.3), "a
  non-blocking instruction which initiates an asynchronous copy operation of tensor data from the
  location in .src state space to the location in the .dst state space". -/
  | tileLoad (d : Nat) (mc32 : Bool)
  /-- `llvm.nvvm.cp.async.bulk.tensor.s2g.tile.<d>d(ptr addrspace(3) src, ptr tensor_map, i32 d0,
  ..., i64 ch, i1 flag_ch)` at `d` coordinates: PTX's
  `cp.async.bulk.tensor.<d>d.global.shared::cta.tile.bulk_group` (section 9.7.10.28.5.3). -/
  | tileStore (d : Nat)
  /-- `llvm.nvvm.cp.async.bulk.commit.group()`, PTX's `cp.async.bulk.commit_group` (section
  9.7.10.28.6.1): "creates a new per-thread bulk async-group and batches all prior
  cp{.reduce}.async.bulk{.prefetch}{.tensor}/applypriority.async.bulk{.tensor} instructions"
  that use the bulk-group completion and are not committed; "If there are no uncommitted
  cp{.reduce}.async.bulk{.prefetch}{.tensor}/applypriority.async.bulk{.tensor} instructions then
  cp.async.bulk.commit_group results in an empty bulk async-group". -/
  | commit
  /-- `llvm.nvvm.cp.async.bulk.wait.group[.read](i32 N)`, `.read` when `read`, PTX's
  `cp.async.bulk.wait_group{.read} N` (section 9.7.10.28.6.2): "will cause the executing thread to
  wait until only N or fewer of the most recent bulk async-groups are pending and all the prior
  bulk async-groups committed by the executing threads are complete". -/
  | wait (read : Bool)
  deriving DecidableEq, Repr, Inhabited

namespace Bulk

/-- The tensor copies' coordinate counts, 1 to 5 ("The dimension of the tensor data ranges from
1d to 5d", LLVM's NVPTX usage, `llvm.nvvm.cp.async.bulk.tensor.g2s.tile.[1-5]d`). -/
def dims : List Nat := [1, 2, 3, 4, 5]

/-- Every member: the four fences, the four bulk copies and the prefetch, the tensor copies at
each coordinate count of `dims` (the loads at both mask widths), the commit and both waits. -/
def all : List Bulk :=
  [ProxySpace.all, .global, .sharedCta, .sharedCluster].map fence ++
    [toShared, toCluster false, toCluster true, toGlobal, prefetch] ++
    dims.flatMap (fun d => [tileLoad d false, tileLoad d true, tileStore d]) ++
    [commit, wait false, wait true]

/-- The mask type of a multicast copy: `i32` when `mc32`, else `i16`. -/
def maskTy (mc32 : Bool) : Ty := .int (if mc32 then 32 else 16)

/-- The suffix of `mc32`'s name: `.i32` or `.i16`. -/
def maskName (mc32 : Bool) : String := if mc32 then ".i32" else ".i16"

/-- The name of member `o` after `llvm.nvvm.`. -/
def suffix : Bulk → String
  | fence .all => "fence.proxy.async"
  | fence .global => "fence.proxy.async.global"
  | fence .sharedCta => "fence.proxy.async.shared_cta"
  | fence .sharedCluster => "fence.proxy.async.shared_cluster"
  | toShared => "cp.async.bulk.global.to.shared.cta"
  | toCluster m => "cp.async.bulk.global.to.shared.cluster" ++ maskName m
  | toGlobal => "cp.async.bulk.shared.cta.to.global"
  | prefetch => "cp.async.bulk.prefetch.L2"
  | tileLoad d m => s!"cp.async.bulk.tensor.g2s.tile.{d}d" ++ maskName m
  | tileStore d => s!"cp.async.bulk.tensor.s2g.tile.{d}d"
  | commit => "cp.async.bulk.commit.group"
  | wait r => if r then "cp.async.bulk.wait.group.read" else "cp.async.bulk.wait.group"

/-- The parameter types of member `o`, as LLVM's NVPTX usage declares them (every member returns
`void`; the commit and the wait as the corpus declares them, `Bulk`);
`none` for a tensor copy at a coordinate count outside `dims`. -/
def params : Bulk → Option (List Ty)
  | fence _ | commit => some []
  | wait _ => some [.int 32]
  | toShared => some [.ptr 3, .ptr 3, .ptr 1, .int 32, .int 32, .int 32, .int 64, .int 1, .int 1,
      .int 32]
  | toCluster m => some [.ptr 7, .ptr 3, .ptr 1, .int 32, maskTy m, .int 64, .int 1, .int 1,
      .int 32]
  | toGlobal => some [.ptr 1, .ptr 3, .int 32, .int 64, .int 1]
  | prefetch => some [.ptr 1, .int 32, .int 64, .int 1]
  | tileLoad d m => if d ∈ dims then
      some ([.ptr 7, .ptr 3, .ptr 0] ++ List.replicate d (.int 32) ++
        [maskTy m, .int 64, .int 1, .int 1, .int 32, .int 32]) else none
  | tileStore d => if d ∈ dims then
      some ([.ptr 3, .ptr 0] ++ List.replicate d (.int 32) ++ [.int 64, .int 1]) else none

/-- Whether member `o` is a copy, the members whose completion is asynchronous: the bulk and
tensor copies. -/
def copies : Bulk → Bool
  | toShared | toCluster _ | toGlobal | tileLoad .. | tileStore _ => true
  | _ => false

end Bulk

/-- An integer reduction `llvm.vector.reduce.<op>` (LangRef, "'llvm.vector.reduce.or.*'
Intrinsic": "do a bitwise OR reduction of a vector, returning the result as a scalar. The return
type matches the element-type of the vector input", and so for `xor`, `add` and `mul`). The `and`
reduction of `i1` vectors is `Intrinsic.reduceAnd`. -/
inductive RedOp
  /-- The bitwise or of the elements. -/
  | or
  /-- The bitwise xor of the elements. -/
  | xor
  /-- The sum of the elements, modulo two to the width. -/
  | add
  /-- The product of the elements, modulo two to the width. -/
  | mul
  deriving Repr, Inhabited, BEq, DecidableEq

/-- The four reductions of `RedOp`. -/
def RedOp.all : List RedOp := [.or, .xor, .add, .mul]

/-- The reduction's name in `llvm.vector.reduce.<op>`. -/
def RedOp.name : RedOp → String
  | .or => "or" | .xor => "xor" | .add => "add" | .mul => "mul"

/-- The pure intrinsics whose value is a function of their arguments alone, with no float
choice: their values are `Pure.val` (MojoProof/Sem/Pure.lean). -/
inductive Pure
  /-- `llvm.nvvm.prmt`, PTX's `prmt.b32` in its generic form: four bytes picked from two words. -/
  | prmt
  /-- `llvm.vector.insert.<res>.<sub>`: a subvector of type `sub` written into a vector of type
  `res` at a constant index. -/
  | insert (res sub : Ty)
  /-- `llvm.vector.reduce.<op>` at integer vector type `t`. -/
  | reduce (op : RedOp) (t : Ty)
  /-- `llvm.is.fpclass` at float or float vector type `t`: the class test of each element. -/
  | isFpclass (t : Ty)
  /-- `llvm.vector.interleave<k>` with result type `t`: `k` vectors interleaved into one. -/
  | interleave (k : Nat) (t : Ty)
  /-- `llvm.vector.deinterleave<k>` with operand type `t`: a vector split into `k`. -/
  | deinterleave (k : Nat) (t : Ty)
  /-- `llvm.vector.splice.right` (`right`) or `llvm.vector.splice.left` at vector type `t`. -/
  | splice (right : Bool) (t : Ty)
  /-- `llvm.copysign` at float or float vector type `t`. -/
  | copysign (t : Ty)
  /-- `llvm.assume`: undefined behavior unless its condition is true. -/
  | assume
  deriving Repr, Inhabited, BEq

/-- A PTX fence that Mojo writes as inline PTX (`CvtAsm.fence`) and NVVM has as an intrinsic. -/
inductive PtxFence
  /-- `tcgen05.fence::before_thread_sync`, `llvm.nvvm.tcgen05.fence.before.thread.sync` (PTX ISA
  9.5, section 9.7.18.11.1): orders the earlier asynchronous `tcgen05` operations before the later
  execution ordering operations. -/
  | tcBefore
  /-- `tcgen05.fence::after_thread_sync`, `llvm.nvvm.tcgen05.fence.after.thread.sync` (section
  9.7.18.11.1): orders the later asynchronous `tcgen05` operations after the earlier execution
  ordering operations. -/
  | tcAfter
  /-- `fence.release.sync_restrict::shared::cta.cluster`,
  `llvm.nvvm.fence.release.sync_restrict.space.cta.scope.cluster` (section 9.7.15.4): a release
  fence at cluster scope restricted to the operations on the `.shared::cta` space. -/
  | releaseCta
  deriving DecidableEq, Repr, Inhabited

/-- The three fences of `PtxFence`. -/
def PtxFence.all : List PtxFence := [.tcBefore, .tcAfter, .releaseCta]

/-- The supported intrinsic families. Type parameters are the overloaded types of LLVM's name. -/
inductive Intrinsic
  /-- `llvm.nvvm.read.ptx.sreg.<r>.<d>`, a special register at dimension `d`; for a register
  with no dimension (`SReg.scalar`), `llvm.nvvm.read.ptx.sreg.<r>`, whatever `d` (the importer
  reads it at `x`, `candidates`). -/
  | sreg (r : SReg) (d : Dim)
  /-- `llvm.nvvm.read.ptx.sreg.laneid`, the thread's lane in its warp. -/
  | laneid
  /-- `llvm.nvvm.barrier.cta.sync.aligned.all`, the barrier of the threads of a block. -/
  | barrier
  /-- A named barrier with a thread count or a half of the cluster barrier (`Bar`). -/
  | bar (b : Bar)
  /-- `llvm.nvvm.shfl.sync.<m>.i32`, a warp shuffle of an `i32`. -/
  | shfl (m : Shfl)
  /-- `llvm.nvvm.redux.sync.<op>`, a warp's reduction of its lanes' operands by `op`. -/
  | redux (op : Redux)
  /-- `llvm.nvvm.bar.warp.sync` (`w = .sync`) or `llvm.nvvm.vote.<m>.sync` (the votes), a warp
  collective over the member mask, its first argument. -/
  | warp (w : WarpOp)
  /-- `llvm.smax`, `llvm.smin`, `llvm.umax`, `llvm.umin` at type `t`: the signed or unsigned
  maximum or minimum. -/
  | minmax (signed max : Bool) (t : Ty)
  /-- `llvm.maxnum` and `llvm.minnum` at type `t`: the floating-point maximum or minimum. -/
  | fminmax (max : Bool) (t : Ty)
  /-- `llvm.vector.reduce.fmax` (`max`) and `llvm.vector.reduce.fmin` at float vector type `t`:
  the reduction of the elements by `llvm.maxnum` or `llvm.minnum`, in an order LangRef leaves
  open (`Sem.reduceMaxnum`). -/
  | freduce (max : Bool) (t : Ty)
  /-- `llvm.fma` at type `t`, a float scalar or a fixed vector of floats: the fused multiply-add
  ("'llvm.fma.*' Intrinsic"). -/
  | fma (t : Ty)
  /-- `llvm.nvvm.rsqrt.approx.ftz.f`, PTX's approximate reciprocal square root on binary32. -/
  | rsqrtApprox
  /-- `llvm.nvvm.rcp.approx.ftz.f`, PTX's approximate reciprocal on binary32. -/
  | rcpApprox
  /-- The intrinsic of the approximate function `f` on binary32 (`Approx.llvmName`). -/
  | approx (f : Approx)
  /-- `llvm.nvvm.<f>x2.to.f16x2.rn`, PTX's `cvt.rn.f16x2.<f>x2`: two 8-bit floats of format `f`,
  packed in an `i16`, to two halves. -/
  | f8x2ToF16x2 (f : F8)
  /-- `llvm.nvvm.ff.to.<f>x2.rn`, PTX's `cvt.rn.satfinite.<f>x2.f32`: two floats to two 8-bit
  floats of format `f`, packed in an `i16`. -/
  | ffToF8x2 (f : F8)
  /-- `llvm.lifetime.start.p0` and `llvm.lifetime.end.p0`, the start or end of a stack object's
  lifetime. -/
  | lifetime (start : Bool)
  /-- `llvm.vector.reduce.and` at vector type `t`, the bitwise and of the elements. -/
  | reduceAnd (t : Ty)
  /-- `llvm.vector.extract.<res>.<src>`, a subvector of type `res` of a vector of type `src`. -/
  | extract (res src : Ty)
  /-- `llvm.stepvector` at vector type `t`, the vector `<0, 1, 2, ...>`. -/
  | stepvector (t : Ty)
  /-- `llvm.nvvm.griddepcontrol.wait`: wait for the grids this one depends on. -/
  | griddepWait
  /-- `llvm.nvvm.griddepcontrol.launch.dependents`: let the dependent grids start. -/
  | griddepLaunch
  /-- `llvm.nvvm.cp.async.commit.group`: close the current group of asynchronous copies. -/
  | cpAsyncCommit
  /-- `llvm.nvvm.cp.async.wait.group` (`all` false), PTX's `cp.async.wait_group N`: wait until
  at most `N` of the thread's most recent groups of asynchronous copies are pending; and
  `llvm.nvvm.cp.async.wait.all` (`all` true), PTX's `cp.async.wait_all`, which PTX ISA 9.5,
  section 9.7.10.28.3.3, defines thus: "cp.async.wait_all is equivalent to : cp.async.commit_group;
  cp.async.wait_group 0;". -/
  | cpAsyncWait (all : Bool)
  /-- `llvm.nvvm.ldmatrix.sync.aligned.m8n8.x4[.trans].b16.p3`, a warp's load of four 8×8
  matrices of 16-bit elements from shared memory, transposed when `trans`. -/
  | ldmatrix (trans : Bool)
  /-- `llvm.nvvm.mma.m<m>n<n>k<k>.row.col.<types>`, a warp's tensor-core multiply-accumulate. -/
  | mma (v : Mma)
  /-- `llvm.ctlz` (`lead`) or `llvm.cttz` at integer or integer vector type `t`: the number of
  leading or trailing zero bits of each element, with the flag `is_zero_poison`. -/
  | countZeros (lead : Bool) (t : Ty)
  /-- `llvm.ctpop` at integer or integer vector type `t`: the number of bits set in each
  element. -/
  | ctpop (t : Ty)
  /-- `llvm.fabs` at floating-point or floating-point vector type `t`: each element with its sign
  bit cleared. -/
  | fabs (t : Ty)
  /-- `llvm.nvvm.fabs` at type `t` (`float`, `double`, `half`, `<2 x half>`, `bfloat` or
  `<2 x bfloat>`): the absolute value of each element, an unspecified NaN for a NaN element. -/
  | nvvmFabs (t : Ty)
  /-- `llvm.nvvm.prefetch.tensormap.p0`, PTX's `prefetch.tensormap` at a generic address: a hint
  to bring a tensor map into the cache. -/
  | prefetchTensormap
  /-- A member of the mbarrier family (`Mbar`). -/
  | mbarrier (op : Mbar)
  /-- An operation of the async proxy (`Bulk`): a proxy fence, a bulk or tensor copy, the bulk
  prefetch, or the bulk async-group's commit or wait. -/
  | bulk (op : Bulk)
  /-- A PTX fence of `PtxFence`, which the semantics reads as a step that changes nothing
  (docs/TRUST.md, T47 and T48). -/
  | ptxFence (f : PtxFence)
  /-- `llvm.trap`, the abort of the program. -/
  | trap
  /-- A pure intrinsic of `Pure`. -/
  | pure (p : Pure)
  deriving Repr, Inhabited, BEq

namespace Intrinsic

/-- LLVM's mangling of an overloaded type in an intrinsic name (`i64`, `f32`, `v4f32`, `p0`). -/
def mangle : Ty → Option String
  | .int w => some s!"i{w}"
  | .fp .half => some "f16"
  | .fp .bfloat => some "bf16"
  | .fp .float => some "f32"
  | .fp .double => some "f64"
  | .ptr a => some s!"p{a}"
  | .vec n t => (mangle t).map (s!"v{n}" ++ ·)
  | _ => none

/-- LLVM's name of a pure intrinsic (`Pure`), if its overloaded types can be mangled; the name
of `is.fpclass` is mangled by its operand's type, of `interleave<k>` by its result's, of
`deinterleave<k>` by its operand's ("'llvm.vector.deinterleave2/3/4/5/6/7/8' Intrinsic", Syntax:
`@llvm.vector.deinterleave2.v4f64(<4 x double> %vec1)`). -/
def _root_.MojoProof.LLVM.Pure.name : Pure → Option String
  | .prmt => some "llvm.nvvm.prmt"
  | .insert r s => do return s!"llvm.vector.insert.{← mangle r}.{← mangle s}"
  | .reduce o t => (mangle t).map (("llvm.vector.reduce." ++ o.name ++ ".") ++ ·)
  | .isFpclass t => (mangle t).map ("llvm.is.fpclass." ++ ·)
  | .interleave k t => (mangle t).map (("llvm.vector.interleave" ++ toString k ++ ".") ++ ·)
  | .deinterleave k t => (mangle t).map (("llvm.vector.deinterleave" ++ toString k ++ ".") ++ ·)
  | .splice r t => (mangle t).map (("llvm.vector.splice." ++ (if r then "right" else "left") ++
      ".") ++ ·)
  | .copysign t => (mangle t).map ("llvm.copysign." ++ ·)
  | .assume => some "llvm.assume"

private def dimName : Dim → String
  | .x => "x" | .y => "y" | .z => "z"

private def sregName : SReg → String
  | .tid => "tid" | .ntid => "ntid" | .ctaid => "ctaid" | .nctaid => "nctaid"
  | .clusterid => "clusterid" | .nclusterid => "nclusterid" | .clusterCtaid => "cluster.ctaid"
  | .clusterNctaid => "cluster.nctaid" | .ctarank => "cluster.ctarank"
  | .nctarank => "cluster.nctarank"

private def shflName : Shfl → String
  | .bfly => "bfly" | .idx => "idx" | .up => "up" | .down => "down"

/-- LLVM's name of a family member, if its overloaded types can be mangled. -/
def name : Intrinsic → Option String
  | .sreg r d => some (if r.scalar then s!"llvm.nvvm.read.ptx.sreg.{sregName r}"
      else s!"llvm.nvvm.read.ptx.sreg.{sregName r}.{dimName d}")
  | .laneid => some "llvm.nvvm.read.ptx.sreg.laneid"
  | .barrier => some "llvm.nvvm.barrier.cta.sync.aligned.all"
  | .bar b => some b.llvmName
  | .shfl m => some s!"llvm.nvvm.shfl.sync.{shflName m}.i32"
  | .redux o => (some o.suffix).map ("llvm.nvvm.redux.sync." ++ ·)
  | .warp .sync => some "llvm.nvvm.bar.warp.sync"
  | .warp .all => some "llvm.nvvm.vote.all.sync"
  | .warp .any => some "llvm.nvvm.vote.any.sync"
  | .warp .uni => some "llvm.nvvm.vote.uni.sync"
  | .warp .ballot => some "llvm.nvvm.vote.ballot.sync"
  | .warp .elect => some "llvm.nvvm.elect.sync"
  | .minmax s m t =>
    (mangle t).map (s!"llvm.{if s then "s" else "u"}{if m then "max" else "min"}." ++ ·)
  | .fminmax m t => (mangle t).map (s!"llvm.{if m then "maxnum" else "minnum"}." ++ ·)
  | .freduce m t => (mangle t).map (s!"llvm.vector.reduce.{if m then "fmax" else "fmin"}." ++ ·)
  | .fma t => (mangle t).map ("llvm.fma." ++ ·)
  | .rsqrtApprox => some "llvm.nvvm.rsqrt.approx.ftz.f"
  | .rcpApprox => some "llvm.nvvm.rcp.approx.ftz.f"
  | .approx f => some f.llvmName
  | .f8x2ToF16x2 f => some s!"llvm.nvvm.{f.x2}.to.f16x2.rn"
  | .ffToF8x2 f => some s!"llvm.nvvm.ff.to.{f.x2}.rn"
  | .lifetime s => some s!"llvm.lifetime.{if s then "start" else "end"}.p0"
  | .reduceAnd t => (mangle t).map ("llvm.vector.reduce.and." ++ ·)
  | .extract r s => do return s!"llvm.vector.extract.{← mangle r}.{← mangle s}"
  | .stepvector t => (mangle t).map ("llvm.stepvector." ++ ·)
  | .griddepWait => some "llvm.nvvm.griddepcontrol.wait"
  | .griddepLaunch => some "llvm.nvvm.griddepcontrol.launch.dependents"
  | .cpAsyncCommit => some "llvm.nvvm.cp.async.commit.group"
  | .cpAsyncWait all =>
    some s!"llvm.nvvm.cp.async.wait.{if all then "all" else "group"}"
  | .ldmatrix t =>
    some s!"llvm.nvvm.ldmatrix.sync.aligned.m8n8.x4.{if t then "trans." else ""}b16.p3"
  | .mma v => v.suffix.map (s!"llvm.nvvm.mma.m{v.m}n{v.n}k{v.k}.row.col." ++ ·)
  | .countZeros l t => (mangle t).map (s!"llvm.{if l then "ctlz" else "cttz"}." ++ ·)
  | .ctpop t => (mangle t).map ("llvm.ctpop." ++ ·)
  | .fabs t => (mangle t).map ("llvm.fabs." ++ ·)
  | .nvvmFabs t => (mangle t).map ("llvm.nvvm.fabs." ++ ·)
  | .prefetchTensormap => some "llvm.nvvm.prefetch.tensormap.p0"
  | .mbarrier .init => some "llvm.nvvm.mbarrier.init.p3"
  | .mbarrier .arrive => some "llvm.nvvm.mbarrier.arrive.shared"
  | .mbarrier .arriveExpectTx => some "llvm.nvvm.mbarrier.arrive.expect.tx.scope.cta.space.cta"
  | .mbarrier .cpArrive => some "llvm.nvvm.cp.async.mbarrier.arrive.shared"
  | .mbarrier .cpArriveNoinc => some "llvm.nvvm.cp.async.mbarrier.arrive.noinc.shared"
  | .mbarrier .fenceInit => some "llvm.nvvm.fence.mbarrier_init.release.cluster"
  | .bulk o => some ("llvm.nvvm." ++ o.suffix)
  | .ptxFence .tcBefore => some "llvm.nvvm.tcgen05.fence.before.thread.sync"
  | .ptxFence .tcAfter => some "llvm.nvvm.tcgen05.fence.after.thread.sync"
  | .ptxFence .releaseCta => some "llvm.nvvm.fence.release.sync_restrict.space.cta.scope.cluster"
  | .trap => some "llvm.trap"
  | .pure p => p.name

private def isIntTy : Ty → Bool
  | .int _ | .vec _ (.int _) => true
  | _ => false

private def isFloatTy : Ty → Bool
  | .fp _ | .vec _ (.fp _) => true
  | _ => false

/-- The types NVVM declares `llvm.nvvm.fabs` at (LLVM's NVPTX usage guide, "'llvm.nvvm.fabs.*'
Intrinsic", Syntax: `float`, `double`, `half`, `<2 x half>`, `bfloat`, `<2 x bfloat>`). -/
private def isNvvmFabsTy : Ty → Bool
  | .fp _ | .vec 2 (.fp .half) | .vec 2 (.fp .bfloat) => true
  | _ => false

/-- The signature (return type, parameter types) of a pure intrinsic, if its type parameters are
admissible: `prmt` on three `i32` words (LLVM's NVVM declaration, PTX's `prmt.b32 d, a, b, c`,
PTX ISA 9.5, section 9.7.10.7); `vector.insert` of a vector of `n'` elements into one of `n`
elements of the same element type with an `i64` index, `0 < n' ≤ n` ("'llvm.vector.insert'
Intrinsic": "The return type matches the type of the vector we insert into"); a reduction of
`RedOp` of an integer vector to its element type ("The argument to this intrinsic must be a vector
of integer values"); `is.fpclass` of a float or a float vector with an `i32` test, giving `i1` or a
vector of `i1` of as many elements ("If the first argument is a floating-point vector, then the
result type is a vector of boolean with the same number of elements"); `interleave<k>` and
`deinterleave<k>` for `k` from 2 to 8 between a vector of `m` elements, a multiple of `k`, and `k`
vectors of `m / k` ("All arguments must be vectors of the same type whereby their logical
concatenation matches the result type"; "The argument is a vector whose type corresponds to the
logical concatenation of the aggregated result types"); a splice of two vectors of one type with
an `i32` offset ("The first two operands are vectors with the same type. offset is an unsigned
scalar i32"); `copysign` on a float or float vector type ("The arguments and return value are
floating-point numbers of the same type"); `assume` of an `i1` ("declare void @llvm.assume(i1
%cond)"). -/
def _root_.MojoProof.LLVM.Pure.sig : Pure → Option (Ty × List Ty)
  | .prmt => some (.int 32, [.int 32, .int 32, .int 32])
  | .insert r@(.vec n e) s@(.vec n' e') =>
    if e.scalar && e.same e' && 0 < n' && n' ≤ n then some (r, [r, s, .int 64]) else none
  | .insert _ _ => none
  | .reduce _ t@(.vec n (.int w)) => if 0 < n then some (.int w, [t]) else none
  | .reduce _ _ => none
  | .isFpclass t@(.fp _) => some (.int 1, [t, .int 32])
  | .isFpclass t@(.vec n (.fp _)) => if 0 < n then some (.vec n (.int 1), [t, .int 32]) else none
  | .isFpclass _ => none
  | .interleave k t@(.vec m e) =>
    if e.scalar && 2 ≤ k && k ≤ 8 && 0 < m && m % k == 0 then
      some (t, List.replicate k (.vec (m / k) e))
    else none
  | .interleave _ _ => none
  | .deinterleave k t@(.vec m e) =>
    if e.scalar && 2 ≤ k && k ≤ 8 && 0 < m && m % k == 0 then
      some (.struct (List.replicate k (.vec (m / k) e)), [t])
    else none
  | .deinterleave _ _ => none
  | .splice _ t@(.vec n e) => if e.scalar && 0 < n then some (t, [t, t, .int 32]) else none
  | .splice _ _ => none
  | .copysign t@(.fp _) => some (t, [t, t])
  | .copysign t@(.vec n (.fp _)) => if 0 < n then some (t, [t, t]) else none
  | .copysign _ => none
  | .assume => some (.void, [.int 1])

/-- The pure intrinsics (`Pure`) a declaration `ret @name(params)` could be: the fixed ones, and
the overloaded ones at the declaration's own types (`deinterleave<k>` with `k` the number of the
result's fields, `interleave<k>` with `k` the number of parameters). -/
def _root_.MojoProof.LLVM.Pure.cands (ret : Ty) (params : List Ty) : List Pure :=
  let p := params.headD .void
  let k := match ret with
    | .struct fs => fs.length
    | _ => 0
  [.prmt, .assume, .insert ret (params.getD 1 .void), .isFpclass p, .interleave params.length ret,
    .deinterleave k p, .splice true ret, .splice false ret, .copysign ret] ++
  RedOp.all.map (.reduce · p)

/-- LLVM's signature (return type, parameter types) of a family member, if its type parameters
are admissible (for example `smax` on an integer or integer vector type; `stepvector` on a vector
of integers of at least 8 bits, "'llvm.stepvector' Intrinsic": "This intrinsic can only be used
for vectors with integer elements that are at least 8 bits in size"; `ctlz` and `cttz` on an
integer or integer vector type with an `i1` flag, "'llvm.ctlz.*' Intrinsic": "You can use
llvm.ctlz on any integer bit width, or any vector whose elements are integers", "The return type
must match the first argument type", the second "a constant flag"; `ctpop` on an integer or
integer vector type, "'llvm.ctpop.*' Intrinsic": "You can use llvm.ctpop on any integer bit width,
or on any vector with integer elements", "The return type must match the argument type"; `fabs` on
a floating-point or floating-point vector type, "'llvm.fabs.*' Intrinsic": "You can use llvm.fabs
on any floating-point or vector of floating-point type", "The argument and return value are
floating-point numbers of the same type"; NVVM's `fabs` at the six types of `isNvvmFabsTy`;
`llvm.trap`, "declare void
@llvm.trap() cold noreturn nounwind"); the mbarrier family's as Mojo's kernels declare them: an
object pointer of address space 3, `mbarrier.init`'s count and layout `i32`s, `expect_tx`'s
`i32` transaction count, and the `i64` state the two arrives return); the named barriers and
`elect.sync` as LLVM's NVPTX usage declares them ("declare void
@llvm.nvvm.barrier.cta.sync.count(i32 %id, i32 %n)", "declare {i32, i1}
@llvm.nvvm.elect.sync(i32 %membermask)"), and the cluster barrier's halves with no operand, as the
PTX instructions take none (PTX ISA 9.5, section 9.7.15.3); the async proxy's (`Bulk.params`),
each returning `void`. -/
def sig : Intrinsic → Option (Ty × List Ty)
  | .sreg _ _ | .laneid => some (.int 32, [])
  | .barrier => some (.void, [.int 32])
  | .bar (.sync _) | .bar (.arrive _) => some (.void, [.int 32, .int 32])
  | .bar _ => some (.void, [])
  | .shfl _ => some (.int 32, [.int 32, .int 32, .int 32, .int 32])
  | .redux o => some (o.ty, [o.ty, .int 32])
  | .warp .sync => some (.void, [.int 32])
  | .warp .ballot => some (.int 32, [.int 32, .int 1])
  | .warp .elect => some (.struct [.int 32, .int 1], [.int 32])
  | .warp _ => some (.int 1, [.int 32, .int 1])
  | .minmax _ _ t => if isIntTy t then some (t, [t, t]) else none
  | .fminmax _ t => if isFloatTy t then some (t, [t, t]) else none
  | .freduce _ t@(.vec n (.fp f)) => if 0 < n then some (.fp f, [t]) else none
  | .freduce _ _ => none
  | .fma t => if isFloatTy t then some (t, [t, t, t]) else none
  | .rsqrtApprox | .rcpApprox | .approx _ => some (.fp .float, [.fp .float])
  | .f8x2ToF16x2 _ => some (.vec 2 (.fp .half), [.int 16])
  | .ffToF8x2 _ => some (.int 16, [.fp .float, .fp .float])
  | .lifetime _ => some (.void, [.ptr 0])
  | .reduceAnd t@(.vec _ (.int 1)) => some (.int 1, [t])
  | .reduceAnd _ => none
  | .extract r@(.vec n e) s@(.vec n' e') =>
    if e.same e' && 0 < n && n ≤ n' then some (r, [s, .int 64]) else none
  | .extract _ _ => none
  | .stepvector t@(.vec _ (.int w)) => if 8 ≤ w then some (t, []) else none
  | .stepvector _ => none
  | .griddepWait | .griddepLaunch | .cpAsyncCommit => some (.void, [])
  | .cpAsyncWait false => some (.void, [.int 32])
  | .cpAsyncWait true => some (.void, [])
  | .ldmatrix _ => some (.struct (List.replicate 4 (.int 32)), [.ptr 3])
  | .mma v =>
    if v.ok then
      let (a, b, c) := v.regs
      let acc := Ty.fp v.cd
      some (.struct (List.replicate c acc),
        List.replicate a v.ab.reg ++ List.replicate b v.ab.reg ++ List.replicate c acc)
    else none
  | .countZeros _ t => if isIntTy t then some (t, [t, .int 1]) else none
  | .ctpop t => if isIntTy t then some (t, [t]) else none
  | .fabs t => if isFloatTy t then some (t, [t]) else none
  | .nvvmFabs t => if isNvvmFabsTy t then some (t, [t]) else none
  | .prefetchTensormap => some (.void, [.ptr 0])
  | .mbarrier .init => some (.void, [.ptr 3, .int 32, .int 32])
  | .mbarrier .arrive => some (.int 64, [.ptr 3])
  | .mbarrier .arriveExpectTx => some (.int 64, [.ptr 3, .int 32])
  | .mbarrier .cpArrive | .mbarrier .cpArriveNoinc => some (.void, [.ptr 3])
  | .mbarrier .fenceInit => some (.void, [])
  | .bulk o => o.params.map (.void, ·)
  | .ptxFence _ => some (.void, [])
  | .trap => some (.void, [])
  | .pure p => p.sig

/-- What a family member does, against which the promises of its declaration are checked
(`Func.check`): as the semantics gives it (MojoProof/Sem/Thread.lean, `intrinsic`; Grid.lean,
`Grid.fire`), and for the members it leaves unsupported as the PTX ISA 9.5 describes them
(`ldmatrix` reads shared memory through its pointer, 9.7.16.5.15; `mma` reads registers only,
9.7.16.5.14; `cp.async` groups complete asynchronous copies, 9.7.10.28.3.2-3; `griddepcontrol`
orders the memory of dependent grids, 9.7.15.14). `prefetch.tensormap` is a cache hint: "If
the .tensormap qualifier is specified then the prefetch instruction brings the cache line
containing the specified address in the .const or .param memory state space for subsequent use by
the cp.async.bulk.tensor instruction" (9.7.10.16); `trap` aborts (LangRef, "'llvm.trap'
Intrinsic"; PTX ISA 9.5, 9.7.21.4). The mbarrier family acts on an opaque object ("An
mbarrier object is an opaque object in memory", PTX ISA 9.5, 9.7.15.16), whose state is not the
bytes of memory (`MojoProof.Sem.MbarState`), as LLVM's declarations of `mbarrier.init` say
(`memory(inaccessiblemem: readwrite)`): "Performing any non-mbarrier or mbarrier.init operations
on an initialized mbarrier object results in undefined behavior". -/
structure Effects where
  /-- The effects from their flags. -/
  mk ::
  /-- No other thread, grid or asynchronous copy takes part: the call completes by itself. -/
  alone : Bool
  /-- It has no effect but its result. -/
  pure : Bool
  /-- It reads through its pointer argument. -/
  argRead : Bool := false
  /-- It writes through its pointer argument. -/
  argWrite : Bool := false
  /-- It reads or writes, or orders the accesses to, memory that is not its argument's. -/
  other : Bool := false
  /-- It is a collective whose participants the semantics matches at one call instruction, or a
  barrier of `Bar`, whose calls the grid refuses: its declaration must be `convergent`. -/
  convergent : Bool := false
  /-- Every call of it stops the run with a fault: it never returns (LangRef, `noreturn`). -/
  aborts : Bool := false

/-- The effects of each family member. The barrier orders the memory accesses of its block of
threads (PTX ISA 9.5, 9.7.15.1); a shuffle exchanges registers and orders no access, and so does
a reduction (`redux.sync`, 9.7.15.13, whose description names the lanes' registers and no
memory); `lifetime` markers change the liveness and bytes of the block their argument points to;
`ctlz`, `cttz`, `ctpop` and both `fabs` are functions of their operands (NVVM's `fabs` with a
float choice for a NaN result); the warp barrier orders other memory as PTX
describes it ("bar.warp.sync also guarantee memory ordering among threads participating in
barrier", PTX ISA 9.5, 9.7.15.2), so its declaration may promise no less, though the semantics'
race check does not use that ordering (`Grid.fire`), and a vote exchanges predicates and orders
no access (section 9.7.15.10 states no ordering); `prefetch.tensormap` changes nothing the
semantics has (it has no caches); `trap` never completes, and changes no memory before the run
stops. A barrier of `Bar` orders other memory as PTX describes it ("The barrier{.cta}.sync or
barrier{.cta}.red or barrier{.cta}.arrive instruction guarantees that when the barrier completes,
prior memory accesses requested by this thread are performed relative to all threads participating
in the barrier", 9.7.15.1; `barrier.cluster.wait`'s guarantee, 9.7.15.3), so its declaration may
promise no less, though the grid refuses every call of one; the relaxed cluster arrive, which
orders none ("no memory ordering and visibility guarantees"), takes the same effects, a promise
its declaration cannot make smaller. `elect.sync` orders no access (section 9.7.15.15 states no
ordering). `mbarrier.init` completes alone and changes only its object (it orders nothing: other
threads see prior inits only through `fence.mbarrier_init`, PTX ISA 9.5, 9.7.15.4); the arrives
release the thread's prior accesses to the threads that wait on the phase ("If the .sem qualifier
is absent, .release is assumed by default", 9.7.15.16.16), the `cp.async` arrives complete with
the thread's copies (9.7.15.16.18), and `fence.mbarrier_init` is a release fence (9.7.15.4): each
of these orders other memory. Of the async proxy (`Bulk`), the bulk prefetch is a hint that changes
nothing the semantics has ("Provides a hint to the system to initiate the asynchronous prefetch of
data to the cache", PTX ISA 9.5, 9.7.10.28.4.3); the proxy fence orders memory between the
proxies (9.7.15.4), and so do the bulk async-group's commit and wait (9.7.10.28.6.1-2); a copy
reads and writes through its pointer arguments, completes asynchronously ("a non-blocking
instruction", 9.7.10.28.4.1 and 9.7.10.28.5.3) and orders other memory (the complete-tx on its
mbarrier "has .release semantics at the .cluster scope", 9.7.10.28.4.1). The PTX fences
(`PtxFence`) order other memory: the release fence the accesses to `.shared::cta` (9.7.15.4), the
`tcgen05` fences the asynchronous `tcgen05` operations (9.7.18.11.1). -/
def effects : Intrinsic → Effects
  | .sreg .. | .laneid | .minmax .. | .fminmax .. | .freduce .. | .fma _ | .rsqrtApprox | .rcpApprox
  | .approx _ | .f8x2ToF16x2 _ | .ffToF8x2 _ | .reduceAnd _ | .extract .. | .stepvector _
  | .countZeros .. | .ctpop _ | .fabs _ | .nvvmFabs _ | .prefetchTensormap | .pure _ =>
    { alone := true, pure := true }
  | .trap => { alone := false, pure := false, aborts := true }
  | .lifetime _ => { alone := true, pure := false, argWrite := true }
  | .barrier | .bar _ => { alone := false, pure := false, other := true, convergent := true }
  | .shfl _ | .redux _ => { alone := false, pure := false, convergent := true }
  | .warp .sync => { alone := false, pure := false, other := true, convergent := true }
  | .warp _ => { alone := false, pure := false, convergent := true }
  | .griddepWait | .griddepLaunch | .cpAsyncCommit | .cpAsyncWait _ =>
    { alone := false, pure := false, other := true }
  | .ldmatrix _ => { alone := false, pure := false, argRead := true }
  | .mma _ => { alone := false, pure := false }
  | .mbarrier .init => { alone := true, pure := false }
  | .mbarrier _ => { alone := false, pure := false, other := true }
  | .bulk .prefetch => { alone := true, pure := true }
  | .bulk o => if o.copies then
      { alone := false, pure := false, argRead := true, argWrite := true, other := true }
    else { alone := false, pure := false, other := true }
  | .ptxFence _ => { alone := false, pure := false, other := true }

/-- The argument positions (from 0) at which a call of a family member must pass a constant,
whatever its declaration spells: the second argument of `ctlz` and `cttz` ("'llvm.ctlz.*'
Intrinsic" and "'llvm.cttz.*' Intrinsic", Arguments: "The second argument is a constant flag"),
the index of `vector.extract` ("'llvm.vector.extract' Intrinsic", Arguments: "idx must be a
constant multiple of the known-minimum vector length of the result type") and the operand of
`cp.async.wait.group` (PTX ISA 9.5, section 9.7.10.28.3.3: "Operand N is an integer constant"),
and the third operand of `mbarrier.init`, its layout (`Mbar.init`: the `.layout` qualifier of PTX
ISA 9.5 section 9.7.15.16.12, part of the instruction, not a register operand), the index of
`vector.insert` ("idx must be a constant multiple of subvec's known minimum vector length") and
the test of `is.fpclass` ("It must be a compile-time integer constant"). No other member
has one (`cp.async.wait.all` takes no operand): the barrier's operand may be a register, and the
others take values. -/
def imm : Intrinsic → List Nat
  | .countZeros .. | .extract .. => [1]
  | .cpAsyncWait false => [0]
  | .mbarrier .init => [2]
  | .pure (.insert ..) => [2]
  | .pure (.isFpclass _) => [1]
  | _ => []

/-- The AMDGPU name of a family member that is an NVPTX special register under another name, or
`none`: `llvm.amdgcn.workitem.id.<d>`, the thread's index in its block at dimension `d`, is
`%tid.<d>`, and `llvm.amdgcn.workgroup.id.<d>`, the block's index in the grid, is `%ctaid.<d>`
(LLVM's AMDGPUUsage and IntrinsicsAMDGPU.td, not on this machine: TRUST). The signature is the
member's (`sig`: `i32`, no parameters). The importer reads these names only in a module of the
AMDGPU target (`Module.foreignBad`). -/
def amdName : Intrinsic → Option String
  | .sreg .tid .x => some "llvm.amdgcn.workitem.id.x"
  | .sreg .tid .y => some "llvm.amdgcn.workitem.id.y"
  | .sreg .tid .z => some "llvm.amdgcn.workitem.id.z"
  | .sreg .ctaid .x => some "llvm.amdgcn.workgroup.id.x"
  | .sreg .ctaid .y => some "llvm.amdgcn.workgroup.id.y"
  | .sreg .ctaid .z => some "llvm.amdgcn.workgroup.id.z"
  | _ => none

/-- No family member has the AMDGPU name `llvm.lifetime.start.p0`. -/
theorem amdName_lifetimeStart {i : Intrinsic} : i.amdName ≠ some "llvm.lifetime.start.p0" := by
  intro h
  cases i
  case sreg r d => cases r <;> cases d <;> exact absurd h (by decide)
  all_goals simp [amdName] at h

/-- Whether a call of the family member reads its step's float choices (the semantics' oracle,
MojoProof/Sem/Thread.lean, `intrinsic`): `maxnum` and `minnum` for a NaN result, the reductions
`vector.reduce.fmax` and `fmin` for their order and a NaN result, `rsqrt.approx`,
`rcp.approx` and the approximate functions (`Approx`) for their approximate word, and the 8-bit
conversions and NVVM's `fabs` for a NaN result. -/
def chooses : Intrinsic → Bool
  | .fminmax .. | .freduce .. | .rsqrtApprox | .rcpApprox | .approx _ | .f8x2ToF16x2 _
  | .ffToF8x2 _ | .nvvmFabs _ => true
  | _ => false

/-- The family members a declaration `ret @name(params)` could be: every fixed member, and the
overloaded members instantiated at the declaration's own types. -/
def candidates (name : String) (ret : Ty) (params : List Ty) : List Intrinsic :=
  let p := params.headD .void
  let bools := [true, false]
  ([SReg.tid, .ntid, .ctaid, .nctaid, .clusterid, .nclusterid, .clusterCtaid,
    .clusterNctaid].flatMap fun r => [Dim.x, .y, .z].map (sreg r)) ++
  [sreg .ctarank .x, sreg .nctarank .x] ++
  [laneid, barrier, rsqrtApprox, rcpApprox, griddepWait, griddepLaunch, cpAsyncCommit,
    cpAsyncWait false, cpAsyncWait true, prefetchTensormap, trap] ++ Approx.all.map approx ++
  [F8.e4m3, .e5m2].flatMap (fun f => [f8x2ToF16x2 f, ffToF8x2 f]) ++
  [Mbar.init, .arrive, .arriveExpectTx, .cpArrive, .cpArriveNoinc, .fenceInit].map mbarrier ++
  Bulk.all.map bulk ++ PtxFence.all.map ptxFence ++
  [Shfl.bfly, .idx, .up, .down].map shfl ++ Redux.all.map redux ++
  [WarpOp.sync, .all, .any, .uni, .ballot, .elect].map warp ++ Bar.all.map bar ++
  bools.flatMap (fun s => bools.map fun m => minmax s m ret) ++
  bools.map (fminmax · ret) ++ bools.map (freduce · p) ++ [fma ret] ++ bools.map lifetime ++
  bools.map ldmatrix ++
  [reduceAnd p, extract ret p, stepvector ret] ++ bools.map (countZeros · ret) ++
  [ctpop ret, fabs ret, nvvmFabs ret] ++ (Pure.cands ret params).map pure ++
  (Mma.ofName? name).toList.map mma

/-- The supported intrinsic a declaration denotes: the family member whose LLVM name (or AMDGPU
name, `amdName`) and signature are exactly the declaration's. -/
def ofDecl (name : String) (ret : Ty) (params : List Ty) : Option Intrinsic :=
  (candidates name ret params).find? fun i =>
    (i.name == some name || i.amdName == some name) && i.sig == some (ret, params)

/-- A string is a prefix of any string it starts. -/
private theorem pre_of_eq {a x b : String} (h : a ++ x = b) : a.toList.isPrefixOf b.toList := by
  subst h
  rw [String.toList_append]
  exact (List.isPrefixOf_iff_prefix).mpr (List.prefix_append _ _)

/-- A prefix of `a ++ x` is a prefix of `a`'s extensions: `a` is a prefix of what `a ++ x` is. -/
private theorem pre_left {a x : String} {l : List Char} (h : (a ++ x).toList.isPrefixOf l) :
    a.toList.isPrefixOf l := by
  rw [List.isPrefixOf_iff_prefix, String.toList_append] at *
  exact (List.prefix_append _ _).trans h

/-- The one family member named `llvm.lifetime.start.p0` is `lifetime true`: no other member's
`name` is that string. -/
theorem name_lifetimeStart {i : Intrinsic} :
    i.name = some "llvm.lifetime.start.p0" ↔ i = .lifetime true := by
  constructor
  · intro h
    cases i with
    | lifetime s =>
      cases s
      · exact absurd h (by decide)
      · rfl
    | extract r s =>
      cases hr : mangle r <;> cases hs : mangle s <;> simp [name, hr, hs] at h
      have hp := pre_of_eq h
      repeat replace hp := pre_left hp
      exact absurd hp (by decide)
    | mma v =>
      simp only [name, Option.map_eq_some_iff] at h
      obtain ⟨_, -, h⟩ := h
      have hp := pre_of_eq h
      repeat replace hp := pre_left hp
      exact absurd hp (by decide)
    | sreg r d => cases r <;> cases d <;> exact absurd h (by decide)
    | shfl m => cases m <;> exact absurd h (by decide)
    | redux o =>
      simp only [name, Option.map_some, Option.some.injEq] at h
      exact absurd (pre_of_eq h) (by decide)
    | warp w => cases w <;> exact absurd h (by decide)
    | ldmatrix t | cpAsyncWait t => cases t <;> exact absurd h (by decide)
    | f8x2ToF16x2 f | ffToF8x2 f => cases f <;> exact absurd h (by decide)
    | approx f => cases f <;> exact absurd h (by decide)
    | mbarrier o => cases o <;> exact absurd h (by decide)
    | ptxFence f => cases f <;> exact absurd h (by decide)
    | bar b =>
      rcases b with a | a | ⟨r, a⟩ | a <;> (try cases r) <;> cases a <;> exact absurd h (by decide)
    | bulk o =>
      simp only [name, Option.some.injEq] at h
      exact absurd (pre_of_eq h) (by decide)
    | minmax s m t =>
      cases s <;> cases m <;>
      · simp only [name, Option.map_eq_some_iff] at h
        obtain ⟨_, -, h⟩ := h
        exact absurd (pre_of_eq h) (by decide)
    | fminmax m t | countZeros m t | freduce m t =>
      cases m <;>
      · simp only [name, Option.map_eq_some_iff] at h
        obtain ⟨_, -, h⟩ := h
        exact absurd (pre_of_eq h) (by decide)
    | reduceAnd t | stepvector t | ctpop t | fabs t | nvvmFabs t | fma t =>
      simp only [name, Option.map_eq_some_iff] at h
      obtain ⟨_, -, h⟩ := h
      exact absurd (pre_of_eq h) (by decide)
    | pure p =>
      cases p with
      | insert r s =>
        cases hr : mangle r <;> cases hs : mangle s <;> simp [name, Pure.name, hr, hs] at h
        have hp := pre_of_eq h
        repeat replace hp := pre_left hp
        exact absurd hp (by decide)
      | prmt | assume => exact absurd h (by decide)
      | splice r t =>
        cases r <;>
        · simp only [name, Pure.name, Option.map_eq_some_iff] at h
          obtain ⟨_, -, h⟩ := h
          have hp := pre_of_eq h
          repeat replace hp := pre_left hp
          exact absurd hp (by decide)
      | _ =>
        simp only [name, Pure.name, Option.map_eq_some_iff] at h
        obtain ⟨_, -, h⟩ := h
        have hp := pre_of_eq h
        repeat replace hp := pre_left hp
        exact absurd hp (by decide)
    | _ => exact absurd h (by decide)
  · rintro rfl; rfl

/-- A declaration named `llvm.lifetime.start.p0` that `ofDecl` reads denotes `lifetime true`,
whatever its signature (`ofDecl` takes the member of that name, `name_lifetimeStart`). -/
theorem ofDecl_lifetimeStart {ret : Ty} {params : List Ty} {i : Intrinsic}
    (h : ofDecl "llvm.lifetime.start.p0" ret params = some i) : i = .lifetime true := by
  have hc := List.find?_some h
  simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq] at hc
  exact hc.1.elim name_lifetimeStart.mp fun h' => absurd h' amdName_lifetimeStart
end Intrinsic

/-- A row of the table of minimums (`Intrinsic.minTarget`, MojoProof/Sem/Thread.lean, and
`AsmCall.minTarget`): what the PTX instruction of an intrinsic or an inline-assembly form requires
of the module it is compiled in, from the PTX ISA 9.5 section `sec`. `sm` is the least target
number its Target ISA Notes give ("requires sm_NN or higher"; 0 when they say "all target
architectures"), `ptx` the least PTX ISA version its PTX ISA Notes give, ten times the version as a
`+ptxNN` feature writes it (78 for 7.8), or, when `ptxWhy` is not empty, a version this library
takes for the reason `ptxWhy` (the notes give several versions, one per spelling, and which
spelling the code generator prints is not checked). `lib` is a least target number this library
requires beyond PTX's (0 when it requires none), for the reason `why`. `only`, when not empty, is
the list of targets that have the instruction, for an instruction whose Target ISA Notes require an
`a` or `f` target: each a `"target-cpu"` value with the least PTX ISA version (ten times it) at
which that target has it; a module whose target is none of them, or whose version is below that
target's, does not meet the row. -/
structure Req where
  /-- The row from its two minimums, its section, and the library's minimum and reasons. -/
  mk ::
  /-- PTX's least target number. -/
  sm : Nat
  /-- PTX's least ISA version, times ten. -/
  ptx : Nat
  /-- The PTX ISA 9.5 section of the instruction. -/
  sec : String
  /-- The library's least target number, when higher than `sm`; else 0. -/
  lib : Nat := 0
  /-- Why the library requires `lib`. -/
  why : String := ""
  /-- Why `ptx` is this library's choice and not one PTX ISA version of the notes; empty when it
  is the notes' one version. -/
  ptxWhy : String := ""
  /-- The only targets that have the instruction, each with its least PTX ISA version; empty
  when every target from `sm` on has it. -/
  only : List (String × Nat) := []
  deriving Repr, DecidableEq

end MojoProof.LLVM
