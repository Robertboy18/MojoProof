import MojoProof.Sem.TensorCoreDef
import Mathlib.Logic.Relation

/-!
# The grid

A launch runs one thread per (block, thread index) pair; thread number `n` is thread `n % size` of
block `n / size`, where `size` is the block size, and the warp of a thread is its index divided
by 32 (indices in x, y, z order, x fastest). A thread's special registers come from the launch
(`Launch.env`).

* There is one memory. At the launch, each thread gets its own copy of each `byval` kernel
  argument, a block the thread owns, read-only if the parameter is `readonly` (`launchArgs`), and
  each block of threads gets its own shared memory, owned by it (`shared`): one block for each
  `internal` shared global (undefined bytes) and one block of `dynShared` bytes that every
  `external` shared global names (CUDA's dynamic shared memory). Thread `n` accesses memory as
  `⟨n, n / size⟩` (`Who`). The trace of the start memory is empty: it records the kernel's own
  accesses. The launch is checked before any allocation (`Func.checkLaunch`): as many arguments
  as the kernel has parameters, and a block within the kernel's launch limits (NVVM's
  `"nvvm.maxntid"` and `"nvvm.reqntid"`, PTX ISA 9.5, sections 11.5.2-3, or their legacy form in
  the module's `!nvvm.annotations`), a launch beyond them failing (unsupported); an annotation
  key other than `kernel` and the limits' is unsupported. The caller's memory is checked before any allocation
  (`Mem.checkClosed`): a launch
  on a memory with `next = 0`, a block 0, or a pointer (of the arguments, or in a byte of a block
  below `next`) to a number from `next` on is unsupported. The check reads no block from `next`
  on, so that the start's grid is closed takes the caller's hypothesis on those blocks' pointer
  bytes (`Grid.start_closed`). The arguments are checked next (`Func.checkArgs`): an argument
  that is not a value of its parameter's type (of `T` for a `byval(T)` parameter), or that names,
  at a pointer of a non-generic address space at any depth of that type, a block of the memory
  of another space, is unsupported, the fault naming the argument. No block of the caller's
  memory is deleted or replaced: the launch's blocks take the numbers from `next` on, and one
  whose number has a block is unsupported (`Mem.allocNext`). So a pointer of the launch never
  comes to point into a block an `alloca` makes, and every block of the caller's memory is,
  unchanged, a block of the start memory.
* `Grid.Step` is one step of any schedule: a running thread takes a step (`Grid.advance`), or a
  collective call completes for all its participants (`Grid.fire`).
* `barrier.cta.sync.aligned.all` completes when every thread of the block waits at the same
  barrier instruction with the same barrier number, an instruction being an LLVM site
  (`Thread.at`: function, block, position). A thread of the block that waits at another site is
  undefined behavior in the semantics, and in PTX on a premise about the lowering: `.aligned`
  "indicates that all threads in CTA will execute the same barrier{.cta} instruction", and in
  conditionally executed code all threads must evaluate the condition identically, "otherwise
  behavior is undefined" (PTX ISA 9.5, section 9.7.15.1), at every target. The semantics
  releases the barrier only where that rule's premise is evident at the LLVM level: every thread
  of the block must have reached the site by the decisions of the waiting thread at the
  barrier's conditions, with the same call sites and, at each, the same number of calls made
  there by the caller's frame (`Thread.decisions`, `Thread.conds`, `Func.ctrlDeps`,
  `Frame.callNo`). The conditions of the site's block, and of the block of each of its frames'
  calls, are the conditional branches and switches it is control dependent on, and those it is
  control dependent on in each round's graph as the cycles that contain it are cut, round by
  round, at their entries, all in the function's reachable graph, the function's graph without
  the edges of the blocks its entry block does not reach (`ctrlScan`, `ctrlDepsOf`); a frame's
  decisions at them are all it took there, newest first. These are compared only where every such
  block (the site's, and each frame's call's) is in no cycle with more than one entry, in the
  reachable graph or in any round's cut graph (the function's entry block counting as one entry,
  a block the entry block does not reach as no entry): at a block in one, the barrier is not
  released, whatever the decisions, and the fault names the function and the block
  (`Func.irreducible`, `Thread.irreducibleAt`). That refusal is this library's restriction,
  not undefined behavior in PTX or LLVM. Another thread's other decisions are unsupported, this
  library's refusal with PTX's rule as its reason, not undefined behavior: the decisions are LLVM
  branch decisions, and no lowering invariant relates them to PTX's evaluation of the guarding
  condition (the threads of two callers, say, may execute one PTX instruction). The section
  speaks of PTX instructions, and two LLVM sites are two PTX instructions only if the lowering
  keeps divergently executed LLVM sites distinct PTX instructions, which no cited PTX or LLVM
  rule gives: two identical barrier calls at the ends of two branches could lower to one
  instruction.
  So a run of the semantics that faults there is evidence of undefined behavior in PTX only on
  that premise (TRUST T7). Two faults of the same kind are stricter than PTX. A thread that
  waits at the same instruction with another barrier number: the number is "an immediate
  constant or register with value 0 through 15" (same section), so the threads of one
  instruction may name different
  barriers, `.aligned` asks only that they execute the same instruction, and such barriers do
  not complete, which the section does not make undefined. And a thread of the block that has
  returned: a barrier waits only for the non-exited threads (section 9.7.15.1), and "Barriers
  exclusively waiting on arrivals from exited threads are always released" (section 9.7.14.7,
  `exit`). Neither is evidence of a divergent conditional barrier, so a run of the semantics that
  faults there is no evidence of undefined behavior in PTX (TRUST T7). A barrier number outside
  0-15 (PTX has 16 barriers per block, same section) is undefined behavior. Its completion is
  recorded in the memory's trace. The rule for conditionally executed code holds at every target
  (it is no sm_6x rule), and so does the comparison of the decisions. The cut cycles are this
  library's rule, not PTX's or LangRef's, and not LLVM's convergence model: threads that reach
  the site after a different number of trips around a cycle that contains it took different
  decisions at a condition, and are refused, where the site's block branches back to the cycle's
  header and the header to itself (`h: if p then b else h`, `b: site; if q then ret else h`,
  where `b` post-dominates `h`), where the header's other way goes through a latch block, where
  a thread goes around an outer cycle and another around an inner one before the site's second
  visit (`A: if p then H else J` with `H` and `J` the two cycles' entries, a decision that only
  an intermediate round's cut graph makes a dependence); a site in a cycle with two entries is
  refused whether or not its threads took the same path, but not one whose other entry is reached
  only from a block the entry block does not reach (its threads are released when they took the
  same path); a loop before the site that does not contain it (a strided loop over the threads'
  indices), and an inner loop of a cycle that contains the site but not the site itself, add no
  condition, and their threads are released. Threads whose callers are at different calls of
  one call site, as at different trips of a caller's loop with no condition (`h: call @f; br h`,
  the site in `@f` under a condition decided differently at the two trips), took no different
  decision at a condition of a frame, and are refused by the call numbers (`Frame.callNo`); the
  top frame's visits of the site's position are not counted (docs/proofs/safe.md's plan)
  (test module `MojoProofTest.AlignedRelease`; TRUST T23; docs/proofs/safe.md, "Aligned barriers
  in divergent code").
* `shfl.sync` is supported with the full member mask (all 32 bits) and the whole warp taking
  part (the lanes of a last, partial warp past the block are not threads): it completes when
  every lane of the warp waits at the same `shfl.sync` instruction with the same mode and mask,
  and each lane gets operand `a` of the source lane that PTX's pseudocode computes
  (`shflSource`; PTX ISA 9.5, section 9.7.10.6). Another mask, a lane that has returned and a
  lane waiting at another collective call are unsupported, with the reason. A member mask of the
  completing thread, or a lane or clamp operand of a waiting lane, that is not an integer (such
  as poison or `undef`) is undefined behavior; another lane's such mask counts as another mask.
  A shuffle orders no memory access: the trace records no completion of it, so accesses on both
  sides of it race (test "shuffle in a warp").
* `redux.sync` (`Intrinsic.redux`) is supported as the shuffles are, with the full member mask
  and the lanes of the warp inside its block of threads: it completes when every lane waits at
  the same instruction with the same operation and mask, and each lane gets the reduction of the
  lanes' operands (`reduxVal`; PTX ISA 9.5, section 9.7.15.13). Another mask, a returned lane
  and a lane waiting at another collective call are unsupported, and an undefined mask of the
  completing thread is undefined behavior. Like a shuffle it orders no memory access: the trace
  records no completion of it.
* `bar.warp.sync` and `vote.sync` (`Intrinsic.warp`; PTX ISA 9.5, sections 9.7.15.2 and
  9.7.15.10) are supported as the shuffle is, with the full member mask and the lanes of the warp
  inside the block taking part, the same refusals, and an undefined member mask undefined
  behavior; a vote's result is `warpRes`'s. A warp barrier in a warp cut by its block (a last,
  partial warp) is unsupported: section 9.7.15.2 waits for "all threads corresponding to
  membermask", not only the non-exited ones as the shuffle, `redux.sync` and the votes do, and
  the lanes past the block never reach it. The warp barrier is a sync point of the run (no lane
  passes it before every lane has reached it), but the trace records no completion of it, so the
  race check does not use the memory ordering PTX gives it: accesses of two lanes ordered only by
  it race (test module `MojoProofTest.WarpVote`).
* At an `mma` the participants are the 32 lanes of `n`'s warp, which must lie whole in its block
  of threads and wait at the same `mma` at the same instruction (`mmaRes`; another collective
  or a returned lane is unsupported), reached by the same decisions at its conditions, as for
  the barrier: the `.aligned` `mma` asks all threads of the warp to execute it and to evaluate
  its condition identically, "otherwise behavior is undefined" (section 9.7.16.5.14), at every
  target; a lane reached by other decisions is unsupported, this library's refusal for the
  barrier's reason. The lanes' results are
  `mmaGrid`'s on their arguments, with the launch's accumulation policy `L.acc` (bf16 and f16
  inputs with an f32 accumulator, finite words; every other `mma` is unsupported); the memory
  does not change and the trace records nothing.
  `ldmatrix` (also `.aligned`, section 9.7.16.5.15) has no grid semantics yet (unsupported): its
  rows are reads of shared memory.

`Grid.run` is the evaluator: phases in which every thread runs until it waits or returns, then
every collective call that can complete does; no progress is a deadlock (undefined behavior).

Proved here: a launch within `"nvvm.maxntid"` of a kernel with no `!nvvm.annotations` entry
passes `Func.checkLaunch` (`Func.checkLaunch_maxntid`), for every module, kernel, block and number
of arguments;
`Mem.compact` is the identity (`Mem.compact_eq`) and compiles to `Mem.tabulate`,
the same memory tabulated (`Mem.compact_csimp`); the check's loop `allBelow` is
`(List.range n).all` (`allBelow_eq_all`), which compiled code runs for it (`allBelow_csimp`);
a closed memory passes the start's
check (`Mem.checkClosed_of_closed`), for every memory and argument values; a start that
succeeds keeps every block of the caller's memory unchanged (`Grid.start_blocks`, through
`Mem.allocNext_blocks`, `shared_blocks`, `launchArgs_blocks`, cases of `shared_inv` and
`launchArgs_inv`, which carry every property of memories that every launch allocation keeps, and
the fold invariants `foldlM_mem_inv`, `foldlM_inv`, cases of `foldlM_idx_inv`, an invariant indexed
by the position); a launch allocation takes the number `next` and increases it by one
(`Mem.allocNext_next`), and the start's check passes only at a positive `next`
(`Mem.checkClosed_pos`), so every block the start allocates has a number other than 0; its contexts
give thread `n` the program, the number `n`, the launch's special registers and the oracle's row `n`
(`Grid.start_ctx`), for every program, kernel, launch, memory and choices; a fold in `Except` over
elements of a predicate, from a state of an invariant, succeeds with a state of the invariant when
every step on such an element does (`Sym.foldlM_res`), and an invariant indexed by the next number
of a fold over consecutive numbers that succeeds holds at its end (`Sym.foldlM_range'_inv`);
`foldlM_idx_inv` and `Sym.foldlM_res` are cases of `foldlM_idx`, a fold whose every step from a
state of an invariant indexed by the position gives a state of the invariant or an error of a
property `E` (with `E` true, and with `E` false); on a memory with
no block from its `next` on (`Mem.FreeAbove`), a launch allocation succeeds and keeps it
(`Sym.allocNext_res`), and so does the shared memory of a block of threads whose globals `shared`
supports (`Sym.shared_res`), and so does the start's fold of the blocks' shared memories
(`Sym.sharedFold_res`); the four moved from MojoProof/Sym/Start.lean keep their names in
`MojoProof.Sym`, whose start results use them; `resumeAll` sets each of distinct waiting
threads running on its result under its callee's return attributes (`Sym.resumeAll_eq`, moved
from MojoProof/Sym/SchedWait.lean with its name, for the schedule and `Grid.fire_mma`); every
state `Grid.run` reaches is reachable by `Grid.Step` (`Grid.run_reach`), for every program.
-/

namespace MojoProof.Sem

open LLVM

/-- A launch: the grid size in blocks and the block size in threads, by dimension, the bytes
of dynamic shared memory, the accumulation policy of `mma` and the cluster size in blocks, by
dimension. -/
structure Launch where
  /-- Builds a launch from its grid, block and dynamic shared memory sizes, its `mma` policy and
  its cluster's sides. -/
  mk ::
  /-- The grid's size in blocks, by dimension. -/
  grid : Dim → Nat
  /-- The block's size in threads, by dimension. -/
  block : Dim → Nat
  /-- The bytes of dynamic shared memory (0 by default). -/
  dynShared : Nat := 0
  /-- The accumulation policy of the device's `mma`, which the PTX ISA leaves open (`MmaAcc`;
  `gridAcc` by default). -/
  acc : MmaAcc := gridAcc
  /-- The cluster's size in blocks, by dimension: 1 by default, a launch with no cluster (PTX ISA
  9.5, section 2.2.2: "If the user specifies the cluster dimensions at launch time then it will be
  treated as explicit cluster launch, otherwise it will be treated as implicit cluster launch with
  default dimension 1x1x1"). The clusters tile the grid (`Launch.env`). -/
  cluster : Dim → Nat := fun _ => 1

/-- The number of points of a box of sides `d`. -/
def volume (d : Dim → Nat) : Nat := d .x * d .y * d .z

/-- The coordinates of number `n` in a box of sides `d`, x fastest. -/
def coord (d : Dim → Nat) (n : Nat) : Dim → Nat
  | .x => n % d .x
  | .y => n / d .x % d .y
  | .z => n / (d .x * d .y) % d .z

/-- The special registers of thread number `n`. The cluster registers read the grid as tiled by
clusters of `L.cluster` blocks, x fastest, as the block registers read the grid as tiled by
blocks: in each dimension, a block's cluster is its index divided by the cluster's side
(`%clusterid`), its index in the cluster the remainder (`%cluster_ctaid`), the grid has the
grid's side divided by the cluster's clusters (`%nclusterid`), and a block's rank in its cluster
(`%cluster_ctarank`) is its index in the cluster numbered x fastest, `x + X (y + Y z)`, of
`X Y Z` ranks (`%cluster_nctarank`). PTX ISA 9.5 names the registers (sections 2.2.2 and 10.12
to 10.17) and does not state this tiling or the order of the ranks: they are this library's
reading (TRUST T29). The scalar registers (`SReg.scalar`) have the same value at every
dimension. -/
def Launch.env (L : Launch) (n : Nat) : Env where
  sreg r d := match r with
    | .tid => coord L.block (n % volume L.block) d
    | .ntid => L.block d
    | .ctaid => coord L.grid (n / volume L.block) d
    | .nctaid => L.grid d
    | .clusterid => coord L.grid (n / volume L.block) d / L.cluster d
    | .nclusterid => L.grid d / L.cluster d
    | .clusterCtaid => coord L.grid (n / volume L.block) d % L.cluster d
    | .clusterNctaid => L.cluster d
    | .ctarank =>
      let c := fun k => coord L.grid (n / volume L.block) k % L.cluster k
      c .x + L.cluster .x * (c .y + L.cluster .y * c .z)
    | .nctarank => volume L.cluster
  laneid := n % volume L.block % 32

/-- The alignment of the dynamic shared block of globals `gs` in layout `l`: the largest of the
`external` globals' (`Layout.alignOf`), 1 if there is none. -/
def dynAlign (l : Layout) (gs : List Global) : Nat :=
  gs.foldl (fun a g => if g.init.isNone then max a (l.alignOf g.align g.ty) else a) 1

/-- The size of the dynamic shared block of globals `gs` for `dyn` bytes of a launch: `dyn` if
some `external` global names it, else 0 (no global of the module is that object). -/
def dynSize (gs : List Global) (dyn : Nat) : Nat :=
  if gs.any (·.init.isNone) then dyn else 0

/-- Layout `l` is one LangRef's "Data Layout" admits (`Layout.whyBad` gives `none`: the predicate
`Layout.parse` refuses a text by, so every layout the importer builds passes), and every block
`shared` makes for globals `gs` and `dyn` dynamic bytes in `l` has an address: the dynamic block
(`dynSize`, at `dynAlign`) and the block of each global initialized with `undef`, at its size and
`Layout.alignOf`, are `placeable` in address space 3 and at a nonzero generic address. Else the
sizes are not LangRef's, or no address LangRef admits holds one of the blocks ("Allocated
Objects"). The start reads a `Program`'s layout first here. -/
def sharedFits (l : Layout) (gs : List Global) (dyn : Nat) : Bool :=
  l.whyBad.isNone &&
  (placeable (l.ptr 3).1 (dynAlign l gs) (dynSize gs dyn) false &&
    placeable (l.ptr 0).1 (dynAlign l gs) (dynSize gs dyn) true) &&
  gs.all fun g => match g.init with
    | some .undef => placeable (l.ptr 3).1 (l.alignOf g.align g.ty) (l.size g.ty) false &&
      placeable (l.ptr 0).1 (l.alignOf g.align g.ty) (l.size g.ty) true
    | _ => true

/-- The launch's check of its layout and its shared memory (`sharedFits`): unsupported, the launch
refused, if the layout is not one LangRef admits (`Layout.whyBad`'s reason), or if a block of the
shared memory has no address, as a device refuses a launch whose shared memory it cannot hold. -/
def sharedCheck (l : Layout) (gs : List Global) (dyn : Nat) : Except Fault Unit :=
  if sharedFits l gs dyn then pure ()
  else match l.whyBad with
  | some r => throw (.unsupported s!"the program's layout: {r}")
  | none => throw (.unsupported "shared memory with no address of address space 3 and the \
    generic space that holds it (LangRef, \"Allocated Objects\")")

/-- The shared memory's check passes when its blocks have addresses (`sharedFits`). -/
theorem sharedCheck_ok {l : Layout} {gs : List Global} {dyn : Nat}
    (h : sharedFits l gs dyn = true) : sharedCheck l gs dyn = .ok () := by
  unfold sharedCheck
  rw [ite_eq_left h]
  rfl

/-- The shared memory of block of threads `c`: a block for each `internal` shared global of `gs`,
with undefined bytes, read-only if the global is `constant` (LangRef, "Global Variables": its
contents never change), and one of `dyn` bytes for all `external` ones (of no bytes if there is
none, `dynSize`), owned by `c`; each of the alignment `Layout.alignOf` gives its global (the
largest of the `external` ones' for the dynamic block, `dynAlign`), at the addresses `place` makes
of the choices `ch` (its generic one nonzero; its own one in space 3 may be 0), which the start
has checked exist (`sharedCheck`). A global outside address space 3, a global with an initializer
other than `undef` and an `external` `constant` shared global (its block would be the writable
dynamic shared memory) are unsupported, and so is a block at a number that already has one
(`Mem.allocNext`). Returns the memory and the pointer each global names. -/
def shared (l : Layout) (gs : List Global) (dyn c : Nat) (ch : Nat → Nat) (m : Mem) :
    Except Fault (Mem × List (String × Ptr)) := do
  let al := dynAlign l gs
  let dyn := dynSize gs dyn
  let (m, d) ← m.allocNext l 3 dyn al true false (.cta c) (place (l.ptr 3).1 al dyn false (ch 0))
    (place (l.ptr 0).1 al dyn true (ch 1))
  gs.zipIdx.foldlM (init := (m, [])) fun (m, acc) (g, i) => do
    if g.addrSpace ≠ 3 then throw (.unsupported "global outside shared memory")
    match g.init with
    | none =>
      if g.isConst then throw (.unsupported "external constant shared global")
      pure (m, (g.name, ⟨d, 0⟩) :: acc)
    | some .undef =>
      let (m, b) ← m.allocNext l 3 (l.size g.ty) (l.alignOf g.align g.ty) true g.isConst
        (.cta c) (place (l.ptr 3).1 (l.alignOf g.align g.ty) (l.size g.ty) false (ch (2 * i + 2)))
        (place (l.ptr 0).1 (l.alignOf g.align g.ty) (l.size g.ty) true (ch (2 * i + 3)))
      pure (m, (g.name, ⟨b, 0⟩) :: acc)
    | some _ => throw (.unsupported "initialized global")

/-- `m` with its blocks, and their bytes below their sizes, tabulated: the same memory
(`Mem.compact_csimp`), whose lookups do not go through the history of stores. Compiled code runs
it for `Mem.compact`; it is private, as only `Mem.compact_csimp` names it. -/
private def Mem.tabulate (m : Mem) : Mem :=
  let tab := Array.ofFn (n := m.next) fun c => (m.blocks c).map fun b =>
    let bs := Array.ofFn (n := b.size) fun i => b.bytes i
    { b with bytes := fun i => if h : i < bs.size then bs[i] else b.bytes i }
  { m with blocks := fun c => if h : c < tab.size then tab[c] else m.blocks c }

/-- `m` itself. The start and the evaluator (`Grid.run`) apply it to the memory they hand on, and
compiled code runs `Mem.tabulate` for it, the same memory (`Mem.compact_csimp`), so that evaluated
lookups do not go through the history of stores. The kernel unfolds it in one step at every block
size; it does not reduce `Mem.tabulate` at a block of 16,384 bytes (`Array.ofFn` is a chain of
pushes). -/
def Mem.compact (m : Mem) : Mem := m

/-- **Compiled code may run `Mem.tabulate` for `Mem.compact`**: tabulating a memory gives the same
memory, for every memory. -/
@[csimp] theorem Mem.compact_csimp : @Mem.compact = @Mem.tabulate := by
  funext m
  show m = m.tabulate
  symm
  rcases m with ⟨blocks, next, trace⟩
  simp only [tabulate, Mem.mk.injEq, and_true]
  funext c
  split
  · simp only [Array.getElem_ofFn]
    cases blocks c with
    | none => rfl
    | some b =>
      simp only [Option.map_some, Option.some.injEq]
      rcases b with ⟨_, _, _, _, _, bytes, _, _⟩
      simp only [Block.mk.injEq, and_true, true_and]
      funext i
      split <;> simp
  · rfl

mutual
  /-- One more than the largest block number a pointer in the value names; 0 if it names none. -/
  def Val.bound : Val → Nat
    | .ptr p => p.block + 1
    | .vec xs | .agg xs => Val.bounds xs
    | _ => 0

  /-- One more than the largest block number a pointer in the values names. -/
  def Val.bounds : List Val → Nat
    | [] => 0
    | x :: xs => max x.bound (Val.bounds xs)
end

/-- Whether `f i` holds for every `i < n`, for every test `f` and number `n`: `f (n - 1)` first,
then the numbers below it. It is a `Nat.rec`, which the kernel reduces one number at a time,
without the tuples of earlier results a structural recursion builds; compiled code runs
`(List.range n).all f` for it, the same test (`allBelow_csimp`). -/
def allBelow (f : Nat → Bool) (n : Nat) : Bool :=
  Nat.rec (motive := fun _ => Bool) true (fun k ih => f k && ih) n

/-- `(List.range n).all f`: `allBelow` from 0 up (`allBelow_eq_all`). Compiled code runs it for
`allBelow`; it is private, as only `allBelow_csimp` names it. -/
private def allBelowRange (f : Nat → Bool) (n : Nat) : Bool := (List.range n).all f

/-- `allBelow f n` is `(List.range n).all f`, for every test `f` and number `n`. -/
theorem allBelow_eq_all (f : Nat → Bool) (n : Nat) : allBelow f n = (List.range n).all f := by
  induction n with
  | zero => rfl
  | succ n ih =>
    show (f n && allBelow f n) = _
    rw [ih, List.range_succ, List.all_append, List.all_cons, List.all_nil, Bool.and_true,
      Bool.and_comm]

/-- **Compiled code may run `allBelowRange` for `allBelow`**: the same test, for every test and
number (`allBelow_eq_all`). -/
@[csimp] theorem allBelow_csimp : @allBelow = @allBelowRange :=
  funext fun f => funext fun n => allBelow_eq_all f n

/-- Every pointer of `vs`, and every pointer byte below the size of a block of `m` numbered below
`next`, names a number below `next`. Both loops are `allBelow`, which the kernel reduces in time
linear in `next` and in each block's size, times the cost of reading a byte (`b.bytes i`). -/
def Mem.namesBelow (m : Mem) (vs : List Val) : Bool :=
  decide (Val.bounds vs ≤ m.next) && allBelow (fun c => match m.blocks c with
    | some b => allBelow (fun i => match b.bytes i with
      | .ptr p _ => decide (p.block < m.next)
      | _ => true) b.size
    | none => true) m.next

/-- The caller's memory `m` is closed for argument values `vs`: `next` is at least 1, no block
has the null pointer's number 0 or a number from `next` on, and every pointer of `vs`, or in a
byte below the size of a block, names a number below `next`. Every memory a caller can give has a
closed representation (a `next` above every number in use); the empty memory is closed for no
arguments (`Mem.closed_empty`). Kernel theorems take it as a hypothesis: the start checks
`pos`, `null` and `vals`, and `bytes` for the blocks below `next` (`Mem.checkClosed`), which is
all of `bytes` under `above`; on a closed memory its allocations find their
numbers free. -/
structure Mem.Closed (m : Mem) (vs : List Val) : Prop where
  /-- Builds `Mem.Closed` from its five fields. -/
  mk ::
  /-- `next` is at least 1. -/
  pos : 0 < m.next
  /-- No block has the null pointer's number 0. -/
  null : m.blocks 0 = none
  /-- No block has a number from `next` on. -/
  above : ∀ c, m.next ≤ c → m.blocks c = none
  /-- Every pointer of `vs` names a number below `next`. -/
  vals : Val.bounds vs ≤ m.next
  /-- Every pointer byte below the size of a block names a number below `next`. -/
  bytes : ∀ c b i p j, m.blocks c = some b → i < b.size → b.bytes i = .ptr p j → p.block < m.next

/-- The start's check of the caller's memory `m` for a launch on argument values `vs`:
unsupported unless `next` is at least 1, block 0 (the null
pointer's number) does not exist, and every pointer of `vs`, or in a byte below the size of a
block below `next`, names a number below `next` (`Mem.namesBelow`). It changes nothing: a
caller's block from `next` on, which no pointer of the launch reaches,
stays, and an allocation of the launch at its number is unsupported (`Mem.allocNext`), so the
start keeps every caller's block (`Grid.start_blocks`). It checks the fields of `Mem.Closed`
except `above`, which no function can check, and except the pointer bytes of blocks from `next`
on, which `above` says do not exist (a memory with `next = 2` and a block 5 holding a pointer to
block 100 passes); a closed memory passes (`Mem.checkClosed_of_closed`). The launch
allocates from `next` on, and the `alloca`s above that (`Mem.fresh`), at numbers no value of the
launch names: such a block is reached only through the pointer its `alloca` returns, and a
pointer to no block points to no block for the whole run, if every pointer byte of `m` names a
number below `next` or with a block (`Grid.start_reach_closed`). -/
def Mem.checkClosed (m : Mem) (vs : List Val) : Except Fault Unit :=
  if m.next = 0 ∨ (m.blocks 0).isSome then
    .error (.unsupported "caller memory with next 0 or a block 0")
  else if m.namesBelow vs then .ok ()
  else .error (.unsupported "caller memory naming a block from next on")

/-- `Mem.compact` is the identity, for every memory (by its definition). -/
theorem Mem.compact_eq (m : Mem) : m.compact = m := rfl

/-- The start's check passes on every memory that is closed for the argument values. -/
theorem Mem.checkClosed_of_closed {m : Mem} {vs : List Val} (h : m.Closed vs) :
    m.checkClosed vs = .ok () := by
  have hn : m.namesBelow vs = true := by
    rw [Mem.namesBelow, allBelow_eq_all]
    simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true, List.mem_range]
    refine ⟨h.vals, fun c _ => ?_⟩
    split
    · rename_i b hc
      rw [allBelow_eq_all]
      simp only [List.all_eq_true, List.mem_range]
      intro i hi
      split
      · rename_i p j hp
        exact decide_eq_true (h.bytes c b i p j hc hi hp)
      · rfl
    · rfl
  simp [Mem.checkClosed, h.null, Nat.pos_iff_ne_zero.mp h.pos, hn]

/-- The empty memory is closed for no arguments. -/
theorem Mem.closed_empty : ({} : Mem).Closed [] :=
  ⟨by decide, rfl, fun _ _ => rfl, by decide, fun _ _ _ _ _ h => by cases h⟩

/-- A thread of a grid: running, waiting at a call of a collective intrinsic with its arguments
and the callee's declaration (the thread as it was before the call), or returned. -/
inductive Status
  /-- The thread `t` runs. -/
  | run (t : Thread)
  /-- The thread waits at a call of collective intrinsic `i` with arguments `args` and the
  callee's declaration `fn`; `t` is the thread before the call. -/
  | wait (t : Thread) (i : Intrinsic) (args : List Val) (fn : Func)
  /-- The thread has returned. -/
  | done

/-- A grid: its threads by number, and the memory. -/
structure Grid where
  /-- Builds a grid from its threads and memory. -/
  mk ::
  /-- The threads, by number. -/
  threads : Array Status
  /-- The memory the threads share. -/
  mem : Mem

/-- The numbers separated by commas in the characters `cs`, each as its characters. -/
def commaParts : List Char → List (List Char)
  | [] => [[]]
  | c :: cs =>
    if c = ',' then [] :: commaParts cs
    else match commaParts cs with
      | p :: ps => (c :: p) :: ps
      | [] => [[c]]

/-- The number that the decimal digits `cs` write; `none` if `cs` is empty or has another
character. -/
def decimal (cs : List Char) : Option Nat :=
  if cs ≠ [] ∧ cs.all fun c => '0' ≤ c ∧ c ≤ '9' then
    some (cs.foldl (fun n c => 10 * n + (c.toNat - '0'.toNat)) 0)
  else none

/-- The extents, x, y and z, that a value of NVVM's string attribute `"nvvm.maxntid"` or
`"nvvm.reqntid"` gives: one to three decimal numbers separated by commas, a missing extent being 1
(NVVM's form `x[,y[,z]]`); `none` for another string. -/
def ntidDims (v : String) : Option (Nat × Nat × Nat) :=
  match (commaParts v.toList).map decimal with
  | [some x] => some (x, 1, 1)
  | [some x, some y] => some (x, y, 1)
  | [some x, some y, some z] => some (x, y, z)
  | _ => none

/-- The value of the string attribute `k` of function `fn` of module `md` (the first, if there
are several); `none` if it has none. -/
def _root_.MojoProof.LLVM.Func.strAttr (md : Module) (fn : Func) (k : String) : Option String :=
  (fn.attrs md).findSome? fun
    | .str k' v => if k' = k then some v else none
    | _ => none

/-- The `!nvvm.annotations` pairs of function `fn` of module `md` (NVVM's legacy form of kernel
properties, which `nvptx` still reads): the pairs of every entry on `@fn` that the named metadata
`!nvvm.annotations` lists, in order (its one definition: the start refuses a module that defines
the name twice, `Module.mdBad`), each entry read by the importer's reader, `MD.annot`: a node of a
global and key and value pairs, each key of `MD.annotKeys` and each value an `i32` constant read
unsigned at 32 bits. An entry `MD.annot` does not read, on any global, or a number no node defines,
is unsupported (it may say anything of the kernel). -/
def _root_.MojoProof.LLVM.Func.annots (md : Module) (fn : Func) :
    Except Fault (List (String × Nat)) := do
  let ids := ((md.namedMD.toList.find? (·.1 == "nvvm.annotations")).map (·.2)).getD []
  let mut acc := []
  for n in ids do
    match ((md.mds.toList.find? (·.1 == n)).map (·.2) : Option MD) with
    | some d => match MD.annot n d with
      | .ok (g, ps) => if g == fn.name then acc := acc ++ ps
      | .error e => throw (.unsupported e)
    | none => throw (.unsupported s!"nvvm.annotations entry !{n}, which no metadata node defines")
  return acc

/-- The extents, x, y and z, that the `!nvvm.annotations` pairs `ps` give a launch limit `k`
(`maxntid` or `reqntid`): the values of `kx`, `ky` and `kz`, a missing one being 1; `none` if
`ps` has none of them. -/
def annotDims (ps : List (String × Nat)) (k : String) : Option (Nat × Nat × Nat) :=
  let get (d : String) := (ps.lookup (k ++ d)).getD 1
  if ["x", "y", "z"].any fun d => (ps.lookup (k ++ d)).isSome then
    some (get "x", get "y", get "z")
  else none

/-- The launch limit `k` (`"nvvm.maxntid"` or `"nvvm.reqntid"`) of function `fn` of module `md`,
from its string attribute `k` (`ntidDims`) and the extents `a` of its annotations: either, or
both if they are equal; unsupported if they disagree or the attribute's value `ntidDims` does not
read. -/
def _root_.MojoProof.LLVM.Func.ntidLimit (md : Module) (fn : Func) (k : String)
    (a : Option (Nat × Nat × Nat)) : Except Fault (Option (Nat × Nat × Nat)) :=
  match fn.strAttr md k with
  | none => pure a
  | some v => match ntidDims v with
    | some d =>
      if a.all (· == d) then pure (some d)
      else throw (.unsupported s!"{k} {v} on @{fn.name} with !nvvm.annotations that disagree")
    | none => throw (.unsupported s!"{k} value {v}")

/-- The launch of kernel `fn` of module `md` with blocks of sides `block` on `n` arguments is one
the kernel admits: `n` is its number of parameters, and the block meets its launch limits, the
string attributes NVVM lowers to PTX's performance-tuning directives (PTX ISA 9.5), or their
legacy form, the module's `!nvvm.annotations` entries on `fn` (`Func.annots`: `maxntidx`,
`maxntidy`, `maxntidz`, `reqntidx`, `reqntidy` and `reqntidz`, a missing extent being 1;
`annotDims`): with `"nvvm.maxntid"` the block has at most the product of its extents of threads
(section 11.5.2, `.maxntid`: "Exceeding the maximum number of threads results in a runtime error
or kernel launch failure"; it bounds the product, not each dimension), and with `"nvvm.reqntid"`
each side of the block is its extent (section 11.5.3, `.reqntid`: "Specifying a different CTA
dimension at launch will result in a runtime error or kernel launch failure"). A launch beyond
them fails, so it has no run: unsupported. Both limits on one kernel (11.5.3: `.reqntid` "cannot
be used in conjunction with the .maxntid directive"), an attribute and annotations of one limit
that disagree, a value `ntidDims` does not read, or an annotation key twice, are unsupported; an
annotation key other than those and `kernel` is unsupported by `Func.annots` (`MD.annotKeys`).
-/
def _root_.MojoProof.LLVM.Func.checkLaunch (md : Module) (fn : Func) (block : Dim → Nat)
    (n : Nat) : Except Fault Unit := do
  unless fn.params.length = n do
    throw (.unsupported s!"@{fn.name} has {fn.params.length} parameters, launched on {n} arguments")
  let ps ← fn.annots md
  for (k, _) in ps do
    unless ps.countP (·.1 == k) = 1 do
      throw (.unsupported s!"nvvm.annotations key {k} twice on @{fn.name}")
  match ← fn.ntidLimit md "nvvm.maxntid" (annotDims ps "maxntid"),
      ← fn.ntidLimit md "nvvm.reqntid" (annotDims ps "reqntid") with
  | none, none => pure ()
  | some (x, y, z), none =>
    unless volume block ≤ x * y * z do
      throw (.unsupported s!"launch of {volume block} threads a block on @{fn.name}, \
        beyond nvvm.maxntid {x},{y},{z}: a launch failure")
  | none, some (x, y, z) =>
    unless block .x = x ∧ block .y = y ∧ block .z = z do
      throw (.unsupported s!"launch of a block of another shape than nvvm.reqntid {x},{y},{z} on \
        @{fn.name}: a launch failure")
  | some _, some _ => throw (.unsupported "nvvm.maxntid with nvvm.reqntid")

/-- **A launch within `nvvm.maxntid` passes its check**: for every module `md`, kernel `fn`,
block sides `block` and number `n` of arguments, if `fn` has `n` parameters, no
`!nvvm.annotations` entry, `"nvvm.maxntid"` `v` and no `"nvvm.reqntid"`, `v` reads as extents
`(x, y, z)` and the block has at most `x * y * z` threads, then `Func.checkLaunch` passes. -/
theorem _root_.MojoProof.LLVM.Func.checkLaunch_maxntid {md : Module} {fn : Func}
    {block : Dim → Nat} {n x y z : Nat} {v : String} (hn : fn.params.length = n)
    (ha : fn.annots md = .ok [])
    (hv : fn.strAttr md "nvvm.maxntid" = some v) (hr : fn.strAttr md "nvvm.reqntid" = none)
    (hd : ntidDims v = some (x, y, z)) (hb : volume block ≤ x * y * z) :
    fn.checkLaunch md block n = .ok () := by
  simp [Func.checkLaunch, Func.ntidLimit, annotDims, hn, ha, hv, hr, hd, hb, bind, Except.bind,
    pure, Except.pure]

mutual
  /-- Value `v` of type `t` names no block of an address space other than the one its type names,
  `sp b` being block `b`'s address space (`none` if there is no block `b`): a pointer of type
  `ptr addrspace(a)` with `a` not 0 is null, names no block, or names a block of space `a`; every
  pointer of type `ptr` (space 0, the generic space, whose addresses reach every space's: PTX ISA
  9.5, section 6.4.1.1, Generic Addressing, "The state spaces .const, Kernel Function Parameters
  (.param), .local and .shared are modeled as windows within the generic address space") passes;
  a vector, an array or a struct passes when each element passes at its element or field type
  (`spaceOkAll`, `spaceOkFields`); every other pair passes. LangRef ("Pointer Type"): "Pointer
  types may have an optional address space attribute defining the numbered address space where
  the pointed-to object resides." -/
  def spaceOk (sp : Nat → Option Nat) : Ty → Val → Bool
    | .ptr a, .ptr p => a == 0 || p.block == 0 || (sp p.block).all (· == a)
    | .vec _ t, .vec xs => spaceOkAll sp t xs
    | .arr _ t, .agg xs => spaceOkAll sp t xs
    | .struct fs, .agg xs => spaceOkFields sp fs xs
    | _, _ => true

  /-- Every value of `xs` passes `spaceOk` at type `t`. -/
  def spaceOkAll (sp : Nat → Option Nat) (t : Ty) : List Val → Bool
    | [] => true
    | x :: xs => spaceOk sp t x && spaceOkAll sp t xs

  /-- The values `xs` pass `spaceOk` at the types `ts`, paired in order (values or types past the
  shorter list pass). -/
  def spaceOkFields (sp : Nat → Option Nat) : List Ty → List Val → Bool
    | t :: ts, x :: xs => spaceOk sp t x && spaceOkFields sp ts xs
    | _, _ => true
end

/-- The type parameter `p` takes its argument at: `T` of its first `byval(T)` attribute (the
type `launchArgs` copies the argument at), else the parameter's type. -/
def _root_.MojoProof.LLVM.Param.passTy (p : Param) : Ty :=
  (p.attrs.findSome? fun | .ty "byval" t => some t | _ => none).getD p.ty

mutual
  /-- Value `v` is a value of type `t`: `poison` and `undef` are values of every type but `void`,
  `label` and `metadata`; a word of `w` bits is a value of `i<w>` and of a floating-point type of
  `w` bits; every pointer is a value of every pointer type (the address space is `spaceOk`'s); a
  vector of `n` values of the scalar type `t` (`Ty.scalar`) is a value of `<n x t>`, `<8 x i1>`
  included, which `Layout.encode` does not store; an aggregate of `n` values of `t` is a value of
  `[n x t]` (no values at `[0 x t]`, whatever `t`); an aggregate of values of the field types, in
  order and as many, is a value of the struct; nothing else is (`tyOkAll`, `tyOkFields`). -/
  def tyOk : Ty → Val → Bool
    | .void, _ | .label, _ | .metadata, _ => false
    | _, .poison | _, .undef => true
    | .int w, .bits w' _ => w' == w
    | .fp f, .bits w _ => w == f.fmt.bitWidth
    | .ptr _, .ptr _ => true
    | .vec n t, .vec xs => xs.length == n && t.scalar && tyOkAll t xs
    | .arr n t, .agg xs => xs.length == n && tyOkAll t xs
    | .struct fs, .agg xs => tyOkFields fs xs
    | _, _ => false

  /-- Every value of `xs` passes `tyOk` at type `t`. -/
  def tyOkAll (t : Ty) : List Val → Bool
    | [] => true
    | x :: xs => tyOk t x && tyOkAll t xs

  /-- The values `xs` pass `tyOk` at the types `ts`, paired in order, and there are as many. -/
  def tyOkFields : List Ty → List Val → Bool
    | [], [] => true
    | t :: ts, x :: xs => tyOk t x && tyOkFields ts xs
    | _, _ => false
end

/-- Argument `v` suits parameter `p` in memory `m` at layout `l`. A parameter with a `byval(T)`
attribute (the first one: `Param.passTy`) takes it when the parameter's type is `ptr`, the
generic space (the launch makes the copy there: `launchArgs`; a `byval` pointer of another space,
`ptr addrspace(3) byval(i32)`, is this library's restriction, refused whatever the argument), and
`Layout.encode` stores `v` at `T` (so a vector of elements narrower than a byte is refused there,
and the empty aggregate passes at every array of no elements, `[0 x T]`, whatever `T`). Any other
parameter takes a value of its type (`tyOk`, which needs no bytes: `<8 x i1>` passes). Both then
need `v` to name no block of another address space at that type (`spaceOk`, each block's space
read from `m`): a pointer argument of a non-generic space naming no block, or the null block,
passes, and one naming a block of another space is refused. A parameter of a type holding a vector
of no elements (`<0 x i32>`, which takes the empty vector here, `tyOk`) or an integer type of no
bits (`i0`), types LangRef does not allow, is not refused here, but no launch reaches it:
`Grid.start` runs `Func.check`
first, which refuses the parameter, and one with a type attribute whose type holds such a type
(`Attr.sigBad`, `Ty.langBad`). -/
def argOk (l : Layout) (m : Mem) (p : Param) (v : Val) : Bool :=
  (if p.attrs.any (· matches .ty "byval" _) then (p.ty matches .ptr 0) && (l.encode p.passTy v).isSome
    else tyOk p.ty v) && spaceOk (fun b => (m.blocks b).map (·.space)) p.passTy v

/-- **The argument check** of kernel `fn` on argument values `args` in the caller's memory `m` at
layout `l`: each argument paired with a parameter (in order, by `List.zip`) suits it (`argOk`:
for a `byval(T)` parameter of type `ptr`, a value `Layout.encode` stores at `T`, and for any
other parameter a value of its type; in both cases naming no block of another address space at
that type, inside aggregates and vectors too); the first that does not is unsupported, with a
message that names its position, the kernel and the type, or the `byval` parameter's space.
`Grid.start` checks it before any allocation. The message of the space is for a direct call
alone: no caller that shows the message reaches it, since `Grid.start` runs `Func.check` first,
which refuses a `byval` pointer of another space (`Param.byvalBad`), and `Sym.preWhy` checks a
footprint `Kernel.footOf` gave, which refuses one too (`Kernel.byvalOne`); the other callers
(`Kernel.Foot.pre?`, `Kernel.Foot.Pre`'s field `typed`, the premises of `Sym.Grid.start_ok` and
`Sym.Grid.start_ok_at`) read only whether it passes. -/
def _root_.MojoProof.LLVM.Func.checkArgs (l : Layout) (m : Mem) (fn : Func) (args : List Val) :
    Except Fault Unit :=
  match (fn.params.zip args).zipIdx.find? (fun ((p, v), _) => !argOk l m p v) with
  | some ((p, v), i) =>
    throw (.unsupported <| if p.attrs.any (· matches .ty "byval" _) && !(p.ty matches .ptr 0) then
      s!"parameter {i} (from 0) of @{fn.name} is a byval pointer of type {Printer.ty p.ty}, not \
        ptr: this library's restriction (the launch makes the copy in the generic space)"
      else if (if p.attrs.any (· matches .ty "byval" _) then (l.encode p.passTy v).isSome
        else tyOk p.ty v) then
      s!"argument {i} (from 0) of @{fn.name} names a block of another address space than its \
        type {Printer.ty p.passTy}"
      else s!"argument {i} (from 0) of @{fn.name} is not a value of its type {Printer.ty p.passTy}")
  | none => pure ()

/-- **What the argument check gives**: for every layout, memory, kernel `fn` and argument values
`args`, if `Func.checkArgs` passes, every parameter and argument paired by `List.zip` pass
`argOk`. -/
theorem _root_.MojoProof.LLVM.Func.checkArgs_ok {l : Layout} {m : Mem} {fn : Func}
    {args : List Val} {u : Unit} (h : fn.checkArgs l m args = .ok u) :
    ∀ p v, (p, v) ∈ fn.params.zip args → argOk l m p v = true := by
  intro p v hpv
  unfold Func.checkArgs at h
  split at h
  · cases h
  · rename_i hn
    obtain ⟨i, hlt, hi⟩ := List.mem_iff_getElem.1 hpv
    have := List.find?_eq_none.1 hn ((p, v), i)
      (List.mem_zipIdx_iff_getElem?.2 ((List.getElem?_eq_getElem hlt).trans (congrArg some hi)))
    simpa using this

/-- **The argument check passes from `argOk`**: for every layout, memory, kernel `fn` and
argument values `args`, if every parameter and argument paired by `List.zip` pass `argOk`,
`Func.checkArgs` passes. -/
theorem _root_.MojoProof.LLVM.Func.checkArgs_of {l : Layout} {m : Mem} {fn : Func}
    {args : List Val} (h : ∀ p v, (p, v) ∈ fn.params.zip args → argOk l m p v = true) :
    fn.checkArgs l m args = .ok () := by
  unfold Func.checkArgs
  rw [List.find?_eq_none.2 fun e he => by
    simpa using h _ _ (List.fst_mem_of_mem_zipIdx he)]
  rfl

/-- **The argument check reads only the blocks' spaces**: for every layout, kernel, argument
values and two memories whose blocks have the same address spaces at every number (both no
block, or blocks of one space), `Func.checkArgs` gives one result on both. -/
theorem _root_.MojoProof.LLVM.Func.checkArgs_eq {l : Layout} {m₁ m₂ : Mem} {fn : Func}
    (h : ∀ b, (m₁.blocks b).map (·.space) = (m₂.blocks b).map (·.space)) (args : List Val) :
    fn.checkArgs l m₁ args = fn.checkArgs l m₂ args := by
  have : (fun b => (m₁.blocks b).map (·.space)) = fun b => (m₂.blocks b).map (·.space) :=
    funext h
  unfold Func.checkArgs argOk
  rw [this]

/-- The kernel named `fn.name` of `prog` launched with `L` on argument values `args` and memory
`m`: the grid with every thread at the start of the module's kernel definition of that name
(`Program.entry`; unsupported if there is none, so neither a helper nor a body that is not the
module's runs; of `fn` itself only its name is read; the kernel's check refuses a calling
convention of another target than the module's, `Module.foreignConv`), and the context of each thread number. Every
address comes from the skeleton choices `ch`: block of threads `b`'s shared memory reads
`ch (Nat.pair (b + 2) i)`, thread `n`'s `byval` copies `ch (Nat.pair 0 (Nat.pair n i))` and its
`alloca`s `ch (Nat.pair 1 (Nat.pair n j))` (`Ctx.addr`). Thread `n` gets the payload choices
`oracle n`. The kernel (`Func.check`), the launch (`Func.checkLaunch`: as many arguments as
parameters, and the block within the kernel's launch limits) and then the caller's memory
(`Mem.checkClosed`, unsupported if a pointer names a block from `next` on), the arguments
(`Func.checkArgs`: each a value of its parameter's type, or of `T` for `byval(T)` on a parameter
of type `ptr`, naming no block of another address space at that type; unsupported otherwise) and the shared
memory's addresses (`sharedCheck`) are checked before any allocation; the
memory is changed by nothing but the launch's allocations, each at a
number with no block (`Mem.allocNext`): the start keeps every block of `m`
(`Grid.start_blocks`), and no pointer of the launch names a number from `next` on but those of
the launch's blocks. -/
def Grid.start (prog : Program) (fn : Func) (L : Launch) (args : List Val) (m : Mem)
    (ch : Nat → Nat) (oracle : Nat → Nat → Nat) : Except Fault (Grid × (Nat → Ctx)) := do
  let some fn := prog.entry fn.name
    | throw (.unsupported s!"no ptx_kernel definition @{fn.name} in the module")
  let l := prog.layout
  let size := volume L.block
  fn.check prog.module
  fn.checkLaunch prog.module L.block args.length
  m.checkClosed args
  fn.checkArgs l m args
  sharedCheck l prog.module.globals.toList L.dynShared
  let (m, tabs) ← (List.range (volume L.grid)).foldlM (init := (m, [])) fun (m, acc) b => do
    let (m, tab) ← shared l prog.module.globals.toList L.dynShared b
      (fun i => ch (Nat.pair (b + 2) i)) m
    pure (m, acc ++ [tab])
  let (m, ts) ← (List.range (volume L.grid * size)).foldlM (init := (m, #[])) fun (m, ts) n => do
    let (m, args) ← launchArgs l m n fn args fun i => ch (Nat.pair 0 (Nat.pair n i))
    pure (m, ts.push (.run (← Thread.start fn args)))
  let ctx (n : Nat) : Ctx := { prog, env := L.env n, who := ⟨n, n / size⟩,
                               addr := fun j => ch (Nat.pair 1 (Nat.pair n j)), oracle := oracle n,
                               globals := fun s => (tabs.getD (n / size) []).lookup s }
  return ({ threads := ts, mem := { m.compact with trace := [] } }, ctx)

/-- **A fold in `Except`, indexed by the position.** For every step function `f`, list `xs`,
invariant `P` indexed by the number of elements folded and property `E` of errors: if every step
on entry `i` of `xs` from a state of `P i` succeeds with a state of `P (i + 1)` or fails with an
error of `E`, then the fold over `xs` from a state of `P 0` succeeds with a state of
`P xs.length` or fails with an error of `E`. With `E` true it is `foldlM_idx_inv`, an invariant
of a fold that succeeds; with `E` false, `Sym.foldlM_res`, a fold that succeeds. -/
theorem foldlM_idx {α β ε : Type} {f : β → α → Except ε β} {E : ε → Prop} :
    ∀ {P : Nat → β → Prop} (xs : List α),
      (∀ i a b, xs[i]? = some a → P i b →
        (∃ b', f b a = .ok b' ∧ P (i + 1) b') ∨ ∃ e, f b a = .error e ∧ E e) →
      ∀ {b : β}, P 0 b →
        (∃ r, xs.foldlM f b = .ok r ∧ P xs.length r) ∨ ∃ e, xs.foldlM f b = .error e ∧ E e
  | _, [], _, b, hb => .inl ⟨b, rfl, hb⟩
  | P, a :: xs, hP, b, hb => by
    rw [List.foldlM_cons]
    rcases hP 0 a b rfl hb with ⟨b1, h1, hb1⟩ | ⟨e, h1, he⟩
    · rw [h1]
      exact foldlM_idx (P := fun i => P (i + 1)) xs (fun i a' c ha => hP (i + 1) a' c ha) hb1
    · rw [h1]
      exact .inr ⟨e, rfl, he⟩

/-- **An invariant of a fold in `Except` that succeeds, indexed by the position.** For every step
function `f`, list `xs` and invariant `P` indexed by the number of elements folded: if every step
on entry `i` of `xs` that succeeds from a state of `P i` gives a state of `P (i + 1)`, then a fold
over `xs` that succeeds from a state of `P 0` gives a state of `P xs.length` (`foldlM_idx` with
every error allowed). `foldlM_mem_inv`, `Sym.foldlM_range'_inv` and `Sym.foldlM_zipIdx_inv` are
its cases. -/
theorem foldlM_idx_inv {α β ε : Type} {f : β → α → Except ε β} :
    ∀ {P : Nat → β → Prop} (xs : List α),
      (∀ i a b b', xs[i]? = some a → f b a = .ok b' → P i b → P (i + 1) b') →
      ∀ {b r : β}, xs.foldlM f b = .ok r → P 0 b → P xs.length r := by
  intro P xs hP b r h hb
  rcases foldlM_idx (f := f) (E := fun _ => True) xs (fun i a c ha hc => by
    cases h1 : f c a with
    | error e => exact .inr ⟨e, rfl, trivial⟩
    | ok c' => exact .inl ⟨c', rfl, hP i a c c' ha h1 hc⟩) hb with ⟨r', h', hr⟩ | ⟨e, h', -⟩ <;>
    rw [h] at h' <;> cases h'
  exact hr

/-- An invariant of a fold in `Except` that succeeds: one that every step that succeeds on an
element of `Q` keeps, if every element of the list is of `Q` (`foldlM_idx_inv` at an invariant
that does not depend on the position). -/
theorem foldlM_mem_inv {α β ε : Type} {f : β → α → Except ε β} {P : β → Prop} {Q : α → Prop}
    (hP : ∀ b a b', Q a → f b a = .ok b' → P b → P b') (xs : List α) (b : β) {r : β}
    (hq : ∀ a ∈ xs, Q a) (hr : xs.foldlM f b = .ok r) (hb : P b) : P r :=
  foldlM_idx_inv (P := fun _ => P) xs
    (fun _ a _ _ ha => hP _ a _ (hq a (List.mem_of_getElem? ha))) hr hb

/-- An invariant of a fold in `Except` that succeeds: one that every step that succeeds keeps. -/
theorem foldlM_inv {α β ε : Type} {f : β → α → Except ε β} {P : β → Prop}
    (hP : ∀ b a b', f b a = .ok b' → P b → P b') (xs : List α) (b : β) {r : β}
    (hr : xs.foldlM f b = .ok r) (hb : P b) : P r :=
  foldlM_mem_inv (Q := fun _ => True) (fun b a b' _ => hP b a b') xs b (fun _ _ => trivial) hr hb

/-- A launch allocation that succeeds keeps every block. -/
theorem Mem.allocNext_blocks {l : Layout} {m m' : Mem} {space size align : Nat}
    {live readOnly : Bool} {owner : Owner} {addr gaddr : Nat} {init : List MemByte} {d : Nat}
    (h : m.allocNext l space size align live readOnly owner addr gaddr init = .ok (m', d))
    {b : Nat} {x : Block} (hb : m.blocks b = some x) : m'.blocks b = some x := by
  unfold Mem.allocNext at h
  split at h
  · cases h
  · rename_i hn
    cases h
    have hne : b ≠ m.next := by
      rintro rfl
      simp [hb] at hn
    simp [Mem.set, hne, hb]

/-- A launch allocation that succeeds takes the number `next`, which then increases by one. -/
theorem Mem.allocNext_next {l : Layout} {m m' : Mem} {space size align : Nat}
    {live readOnly : Bool} {owner : Owner} {addr gaddr : Nat} {init : List MemByte} {d : Nat}
    (h : m.allocNext l space size align live readOnly owner addr gaddr init = .ok (m', d)) :
    d = m.next ∧ m'.next = m.next + 1 := by
  unfold Mem.allocNext at h
  split at h
  · cases h
  · cases h
    exact ⟨rfl, rfl⟩

/-- The start's check passes only if `next` is positive. -/
theorem Mem.checkClosed_pos {m : Mem} {vs : List Val} {u : Unit} (h : m.checkClosed vs = .ok u) :
    0 < m.next := by
  unfold Mem.checkClosed at h
  split at h
  · cases h
  · rename_i h0
    exact Nat.pos_of_ne_zero fun hn => h0 (.inl hn)

/-- No block of `m` has a number from `next` on (the field `above` of `Mem.Closed`). -/
def Mem.FreeAbove (m : Mem) : Prop := ∀ c, m.next ≤ c → m.blocks c = none

/-- **A fold in `Except` that succeeds.** For every step function `f`, invariant `P` and
predicate `Q`: if every step from a state of `P`, on an element of `Q`, succeeds (`.ok`) with a
state of `P`, then the fold over a list of elements of `Q` from a state of `P` succeeds with a
state of `P` (`foldlM_idx` with no error allowed, at an invariant that does not depend on the
position). Stated for every result `x` of the fold, so that a hypothesis `fold = .error e`
refutes itself. -/
theorem _root_.MojoProof.Sym.foldlM_res {α β ε : Type} {f : β → α → Except ε β} {P : β → Prop}
    {Q : α → Prop}
    (hf : ∀ b a x, Q a → P b → f b a = x → ∃ b', x = .ok b' ∧ P b') :
    ∀ (xs : List α) (b : β) (x : Except ε β), (∀ a ∈ xs, Q a) → P b → xs.foldlM f b = x →
      ∃ r, x = .ok r ∧ P r := by
  rintro xs b _ hq hb rfl
  rcases foldlM_idx (E := fun _ => False) (P := fun _ => P) xs
    (fun _ a c ha hc => .inl (hf c a _ (hq a (List.mem_of_getElem? ha)) hc rfl)) hb with
    h | ⟨_, _, ⟨⟩⟩
  exact h

/-- **A launch allocation succeeds.** For every layout, memory `m` with `Mem.FreeAbove`, space,
size, alignment, liveness, owner, addresses and initial bytes: `Mem.allocNext` returns `.ok`, and
the memory it returns has `Mem.FreeAbove`. -/
theorem _root_.MojoProof.Sym.allocNext_res {l : Layout} {m : Mem} {space size align : Nat}
    {live readOnly : Bool} {owner : Owner} {addr gaddr : Nat} {init : List MemByte}
    {x : Except Fault (Mem × Nat)}
    (h : m.FreeAbove)
    (hx : m.allocNext l space size align live readOnly owner addr gaddr init = x) :
    ∃ r, x = .ok r ∧ r.1.FreeAbove := by
  unfold Mem.allocNext at hx
  rw [h m.next (Nat.le_refl _)] at hx
  simp only [Option.isSome_none, Bool.false_eq_true, ↓reduceIte, pure, Except.pure] at hx
  refine ⟨_, hx.symm, fun c hc => ?_⟩
  simp only [Mem.alloc, Mem.set] at hc ⊢
  have hne : c ≠ m.next := by omega
  simp only [hne, ↓reduceIte]
  exact h c (by omega)

/-- **The shared memory of a block of threads is allocated.** For every layout, globals `gs`,
dynamic size, block of threads, address choice and memory with `Mem.FreeAbove`: if every global
is in address space 3 and either has no initializer and is not `constant` or is initialized with
`undef`, then `shared` returns `.ok`, with a memory with `Mem.FreeAbove`. -/
theorem _root_.MojoProof.Sym.shared_res {l : Layout} {gs : List Global} {dyn c : Nat}
    {ch : Nat → Nat} {m : Mem} {x : Except Fault (Mem × List (String × Ptr))}
    (hg : ∀ g ∈ gs, g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (h : m.FreeAbove) (hx : shared l gs dyn c ch m = x) : ∃ r, x = .ok r ∧ r.1.FreeAbove := by
  unfold shared at hx
  simp only [bind, Except.bind] at hx
  split at hx
  · rename_i e he
    obtain ⟨r, hr, -⟩ := Sym.allocNext_res h he
    cases hr
  · rename_i v hv
    obtain ⟨r, hr, hA⟩ := Sym.allocNext_res h hv
    cases hr
    refine Sym.foldlM_res (P := fun r => r.1.FreeAbove) (Q := fun gi => gi.1 ∈ gs)
      (fun b gi y hq hb hy => ?_) _ _ x (fun a ha => List.fst_mem_of_mem_zipIdx ha) hA hx
    obtain ⟨m1, acc⟩ := b
    obtain ⟨g, i⟩ := gi
    obtain ⟨h3, hi⟩ := hg g hq
    simp only [pure, Except.pure, throw, throwThe, MonadExceptOf.throw] at hy
    split at hy
    · rename_i hne
      exact absurd h3 hne
    · split at hy
      · split at hy
        · rename_i hn hc
          rcases hi with ⟨-, hc'⟩ | hu
          · simp [hc'] at hc
          · simp [hn] at hu
        · exact ⟨_, hy.symm, hb⟩
      · split at hy
        · rename_i e he
          obtain ⟨r, hr, -⟩ := Sym.allocNext_res hb he
          cases hr
        · rename_i w hw
          obtain ⟨r, hr, hA'⟩ := Sym.allocNext_res hb hw
          cases hr
          exact ⟨_, hy.symm, hA'⟩
      · rename_i v hv hne
        rcases hi with ⟨hn, -⟩ | hu
        · simp [hn] at hne
        · rw [hu] at hne
          exact absurd (Option.some.inj hne).symm hv

/-- **The shared memories of a list of blocks of threads are allocated.** For every layout,
globals `gs` as in `Sym.shared_res`, dynamic size, address choice `ch`, list of block numbers,
memory with `Mem.FreeAbove` and list of earlier tables: the fold of `Grid.start` that allocates
each listed block `b`'s shared memory (`shared`, with the address choices `ch (Nat.pair (b + 2) i)`)
and appends its table returns `.ok`, with a memory with `Mem.FreeAbove`. -/
theorem _root_.MojoProof.Sym.sharedFold_res {l : Layout} {gs : List Global} {dyn : Nat}
    {ch : Nat → Nat}
    (hg : ∀ g ∈ gs, g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (bs : List Nat) {m : Mem} (acc : List (List (String × Ptr)))
    {x : Except Fault (Mem × List (List (String × Ptr)))} (h : m.FreeAbove)
    (hx : bs.foldlM (init := (m, acc)) (fun (m, acc) b => do
        let (m, tab) ← shared l gs dyn b (fun i => ch (Nat.pair (b + 2) i)) m
        pure (m, acc ++ [tab])) = x) :
    ∃ r, x = .ok r ∧ r.1.FreeAbove :=
  Sym.foldlM_res (P := fun r => r.1.FreeAbove) (Q := fun _ => True)
    (fun b k y _ hb hy => by
      simp only [bind, Except.bind, pure, Except.pure] at hy
      split at hy
      · rename_i e he
        obtain ⟨r, hr, -⟩ := Sym.shared_res hg hb he
        cases hr
      · rename_i v hv
        obtain ⟨r, hr, hA⟩ := Sym.shared_res hg hb hv
        cases hr
        exact ⟨_, hy.symm, hA⟩) bs _ x (fun _ _ => trivial) h hx

/-- **A fold over consecutive numbers in `Except` that succeeds**, with the number: for every step
function `f` and invariant `P` indexed by the next number, if every step on number `i` that
succeeds from a state of `P i` gives a state of `P (i + 1)`, then a fold over `s, …, s + n - 1`
that succeeds from a state of `P s` gives a state of `P (s + n)` (`foldlM_idx_inv` at
`List.range' s n`, whose entry `i` is `s + i`). -/
theorem _root_.MojoProof.Sym.foldlM_range'_inv {β ε : Type} {f : β → Nat → Except ε β}
    {P : Nat → β → Prop}
    (hP : ∀ i b b', f b i = .ok b' → P i b → P (i + 1) b') (n s : Nat) (b : β) {r : β}
    (hr : (List.range' s n).foldlM f b = .ok r) (hb : P s b) : P (s + n) r := by
  have := foldlM_idx_inv (P := fun i => P (s + i)) (List.range' s n) (fun i a c c' ha h1 hc => by
    have hi : i < n := by simpa using (List.getElem?_eq_some_iff.1 ha).1
    rw [List.getElem?_range' hi, Option.some.injEq, Nat.one_mul] at ha
    subst ha
    simpa only [Nat.add_assoc] using hP _ c c' h1 hc) hr hb
  rwa [List.length_range'] at this

/-- **An invariant of the shared memory of a block of threads**: every property of memories
that every launch allocation that succeeds keeps (`Mem.allocNext`), for every layout, globals,
dynamic size, block of threads and address choice. -/
theorem shared_inv {l : Layout} {gs : List Global} {dyn c : Nat} {ch : Nat → Nat} {m m' : Mem}
    {tab : List (String × Ptr)} {P : Mem → Prop}
    (hP : ∀ {m m' : Mem} {space size align : Nat} {live readOnly : Bool} {owner : Owner}
      {addr gaddr : Nat} {init : List MemByte} {d : Nat},
      m.allocNext l space size align live readOnly owner addr gaddr init = .ok (m', d) →
        P m → P m')
    (h : shared l gs dyn c ch m = .ok (m', tab)) (hm : P m) : P m' := by
  unfold shared at h
  simp only [bind, Except.bind] at h
  split at h
  · cases h
  · rename_i v hv
    refine foldlM_inv (P := fun r => P r.1) (fun r gi r' hs hr => ?_) _ _ h (hP hv hm)
    obtain ⟨m1, acc⟩ := r
    obtain ⟨g, i⟩ := gi
    simp only [pure, Except.pure, throw, throwThe, MonadExceptOf.throw] at hs
    split at hs
    · cases hs
    · split at hs
      · split at hs
        · cases hs
        · cases hs
          exact hr
      · split at hs
        · cases hs
        · rename_i v' hv'
          cases hs
          exact hP hv' hr
      · cases hs

/-- The shared memory of a block of threads keeps every block. -/
theorem shared_blocks {l : Layout} {gs : List Global} {dyn c : Nat} {ch : Nat → Nat} {m m' : Mem}
    {tab : List (String × Ptr)} (h : shared l gs dyn c ch m = .ok (m', tab)) {b : Nat} {x : Block}
    (hb : m.blocks b = some x) : m'.blocks b = some x :=
  shared_inv (P := fun m => m.blocks b = some x) (fun hv hr => Mem.allocNext_blocks hv hr) h hb

/-- **An invariant of the arguments of a launch**: every property of memories that every launch
allocation that succeeds keeps (`Mem.allocNext`), for every layout, thread, kernel, argument
values and address choice. -/
theorem launchArgs_inv {l : Layout} {m m' : Mem} {n : Nat} {fn : Func} {args vs : List Val}
    {ch : Nat → Nat} {P : Mem → Prop}
    (hP : ∀ {m m' : Mem} {space size align : Nat} {live readOnly : Bool} {owner : Owner}
      {addr gaddr : Nat} {init : List MemByte} {d : Nat},
      m.allocNext l space size align live readOnly owner addr gaddr init = .ok (m', d) →
        P m → P m')
    (h : launchArgs l m n fn args ch = .ok (m', vs)) (hm : P m) : P m' := by
  unfold launchArgs at h
  split at h
  swap
  · cases h
  refine foldlM_inv (P := fun r => P r.1) (fun r pv r' hs hr => ?_) _ _ h hm
  obtain ⟨m1, acc⟩ := r
  obtain ⟨⟨p, v⟩, i⟩ := pv
  simp only [bind, Except.bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw] at hs
  split at hs
  · split at hs
    · split at hs
      · cases hs
      · rename_i v' hv'
        cases hs
        exact hP hv' hr
    · cases hs
  · split at hs
    · cases hs
    · cases hs
      exact hr

/-- The arguments of a launch keep every block. -/
theorem launchArgs_blocks {l : Layout} {m m' : Mem} {n : Nat} {fn : Func} {args vs : List Val}
    {ch : Nat → Nat} (h : launchArgs l m n fn args ch = .ok (m', vs)) {b : Nat} {x : Block}
    (hb : m.blocks b = some x) : m'.blocks b = some x :=
  launchArgs_inv (P := fun m => m.blocks b = some x) (fun hv hr => Mem.allocNext_blocks hv hr) h hb

/-- **The start keeps every block of the caller's memory**: for every
program, kernel, launch, argument values, memory, address choice and oracle, if the launch
starts, every block of `m` is, unchanged, a block of the start grid's memory. -/
theorem Grid.start_blocks {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch oracle = .ok (g, c)) {b : Nat} {x : Block}
    (hb : m.blocks b = some x) : g.mem.blocks b = some x := by
  unfold Grid.start at h
  simp only [bind, Except.bind] at h
  split at h
  rotate_left
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  rename_i v1 h1
  have hm1 := foldlM_inv (P := fun r => r.1.blocks b = some x) (fun r k r' hs hr => by
    simp only [pure, Except.pure] at hs
    split at hs
    · cases hs
    · rename_i v hv
      cases hs
      exact shared_blocks hv hr) _ _ h1 hb
  split at h
  · cases h
  rename_i v2 h2
  have hm2 := foldlM_inv (P := fun r => r.1.blocks b = some x) (fun r k r' hs hr => by
    simp only [pure, Except.pure] at hs
    split at hs
    · cases hs
    · rename_i v hv
      split at hs
      · cases hs
      · cases hs
        exact launchArgs_blocks hv hr) _ _ h2 hm1
  cases h
  simpa [Mem.compact_eq] using hm2

/-- **The start's contexts give thread `n` the program, the number `n`** (in block of threads
`n / volume L.block`), **the launch's special registers for thread `n` (`L.env n`) and the
oracle's row `oracle n`**, for every program, kernel, launch, argument values, memory, address
choice and oracle. -/
theorem Grid.start_ctx {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch oracle = .ok (g, c)) (n : Nat) :
    (c n).prog = prog ∧ (c n).who = ⟨n, n / volume L.block⟩ ∧ (c n).env = L.env n ∧
      (c n).oracle = oracle n := by
  unfold Grid.start at h
  simp only [bind, Except.bind] at h
  split at h
  rotate_left
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  cases h
  exact ⟨rfl, rfl, rfl, rfl⟩

/-- **A launch that starts runs a definition of the module**: for every program, kernel, launch,
argument values, memory, address choice and oracle, if the launch starts, the module has a
`ptx_kernel` definition named `fn.name` (`Program.entry`); the start runs it. -/
theorem Grid.start_entry {prog : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {r : Grid × (Nat → Ctx)}
    (h : Grid.start prog fn L args m ch oracle = .ok r) : ∃ f, prog.entry fn.name = some f := by
  unfold Grid.start at h
  simp only [bind, Except.bind] at h
  split at h
  · exact ⟨_, ‹_›⟩
  · cases h

/-- The module's `ptx_kernel` definition named `n` (`Program.entry`) is its first function of that
name, the one a call to `@n` reaches, and has that name. -/
theorem _root_.MojoProof.LLVM.Program.entry_find {prog : Program} {n : String} {f : Func}
    (h : prog.entry n = some f) : prog.module.funcs.find? (·.name == n) = some f ∧ f.name = n := by
  have h1 := Option.eq_some_of_filter_eq_some h
  rw [Array.find?_toList] at h1
  exact ⟨h1, by simpa using Array.find?_some h1⟩

/-- The module's kernel definition named `n` (`Program.entry`) has a kernel calling convention
(`Func.kernel`: `ptx_kernel` or `amdgpu_kernel`) and a block. -/
theorem _root_.MojoProof.LLVM.Program.entry_body {prog : Program} {n : String} {f : Func}
    (h : prog.entry n = some f) : f.kernel = true ∧ 0 < f.blocks.size := by
  have h1 := (Option.filter_eq_some_iff.1 h).2
  simp only [Bool.and_eq_true, Bool.not_eq_true'] at h1
  exact ⟨h1.1, Nat.pos_of_ne_zero fun h0 =>
    Bool.noConfusion ((Array.isEmpty_iff_size_eq_zero.2 h0).symm.trans h1.2)⟩

/-- Thread `n` takes one step; `none` if it is not running. -/
def Grid.advance (c : Nat → Ctx) (g : Grid) (n : Nat) : Except Fault (Option Grid) :=
  match g.threads[n]? with
  | some (.run t) => do
    match ← step (c n) t g.mem with
    | .next t' m => return some { threads := g.threads.set! n (.run t'), mem := m }
    | .wait i args r => return some { g with threads := g.threads.set! n (.wait t i args r) }
    | .done m => return some { threads := g.threads.set! n .done, mem := m }
  | _ => pure none

/-- A waiting thread past its call, with result `v` in the call's register. -/
def Thread.resume (t : Thread) (v : Option Val) : Thread :=
  match t.frames with
  | f :: rest =>
    let r := (f.fn.blocks.find? (·.label == f.label)).bind fun b => b.stmts[f.pc]?.bind (·.res)
    { frames := { f.set r v none with pc := f.pc + 1 } :: rest, k := t.k + 1 }
  | [] => t

/-- The instruction a thread is at: function, block, position. This is an LLVM site; two threads
at different sites are at different barrier instructions (`Grid.fire`), which are different PTX
instructions only if the lowering keeps divergently executed LLVM sites distinct (the module
docstring; TRUST T7). Threads at one site are at one instruction whatever loop iteration each is
in. At a shuffle `Grid.fire` releases them together, PTX's sm_70 meaning of `shfl.sync`
restricted to one site; the older targets, whose Notes require convergence, are refused at the
check (`Intrinsic.minTarget`'s sm_70, `Func.targetBad`). The barrier and `mma` are `.aligned` at
every target: their release asks, besides one site, the same decisions at the site's conditions
(`Thread.decisions`; `Func.ctrlDeps`: its control dependences, and those in each round's graph
as the cycles that contain it are cut at their entries, in the function's reachable graph) and,
for each frame below the top, the same number of calls made at its call's position
(`Frame.callNo`), so threads at one site that took different decisions there, as after a
different number of trips around a cycle that contains it, or whose callers are at different
calls of one call site, as at different trips of a caller's loop that no decision at the call's
conditions tells apart, are refused there; and a thread whose site, or a frame's call,
is in a block of a cycle with several entries in that graph or a round's cut graph
(`Thread.irreducibleAt`; a block the entry block does not reach is no entry) is refused there
whatever its decisions. -/
def Thread.at (t : Thread) : Option (String × Nat × Nat) :=
  t.frames.head?.map fun f => (f.fn.name, f.label, f.pc)

/-- The number of an integer scalar. -/
def Val.word? : Val → Option Nat
  | .bits _ b => some b.toNat
  | _ => none

/-- The source lane of lane `lane` in a `shfl.sync` of mode `mode` with operands `b` and `c`
(PTX ISA 9.5, section 9.7.10.6, "Semantics"); the lane itself when the computed lane is out of
range. -/
def shflSource (mode : Shfl) (lane b c : Nat) : Nat :=
  let bval := b % 32
  let cval := c % 32
  let seg := c / 256 % 32
  let maxLane := lane &&& seg ||| cval &&& (31 ^^^ seg)
  let minLane := lane &&& seg
  let (j, ok) : Int × Bool := match mode with
    | .up => ((lane : Int) - bval, decide ((lane : Int) - bval ≥ maxLane))
    | .down => (lane + bval, decide (lane + bval ≤ maxLane))
    | .bfly => (lane ^^^ bval, decide (lane ^^^ bval ≤ maxLane))
    | .idx =>
      let j := minLane ||| bval &&& (31 ^^^ seg)
      (j, decide (j ≤ maxLane))
  if ok then j.toNat else lane

/-- The 32-bit word of a scalar of 32 bits. -/
def Val.word32? : Val → Option (BitVec 32)
  | .bits 32 b => some b
  | _ => none

open FloatLib.Floats.Formats FloatLib.Floats.Formats.BinaryInterchange in
/-- The value `redux.sync` of operation `o` writes to each participating lane, from the words
`w :: ws` of the lanes' operands (PTX ISA 9.5, section 9.7.15.13: "redux.sync performs a reduction
operation .op of the 32 bit source register src across all non-exited threads in the membermask.
The result of the reduction operation is written to the 32 bit destination register dst"). On
words: the sum modulo 2^32 ("For the .add operation result is truncated to 32 bits"), the bitwise and, or and exclusive
or, and the least or greatest word, signed or unsigned. On binary32 (`Redux.fminmax`): the operands
are read as FloatLib binary32 values, with the sign bit cleared under `.abs` ("If .abs qualifier is
specified, then the absolute value of the input is considered for the reduction operation"); the
non-NaN ones are reduced by IEEE 754-2019 `minimumNumber` or `maximumNumber`, which order `-0`
below `+0` ("For .f32 instruction type, if the input value is 0.0 then +0.0 > -0.0"). The NaN
rule: "If the .NaN qualifier is specified, then the result of the reduction operation is canonical
NaN if the input to the reduction operation from any participating thread is NaN. In the absence of
.NaN qualifier, only non-NaN values are considered for the reduction operation and the result will
be canonical NaN when all inputs are NaNs." Where the section gives the canonical NaN the result
here is `none`, which `reduxVal` refuses (unsupported): the section gives no binary32 encoding of
the canonical NaN, and section 9.7.3 says "Single-precision instructions return an unspecified
NaN", so the semantics chooses no value. This is conservative: `poison` would also be sound,
since a defined NaN refines `poison` (LangRef, "Poison Values"), but refusing claims less. The
operands are folded in lane order; the section names no order. -/
def reduxOf (o : Redux) (w : BitVec 32) (ws : List (BitVec 32)) : Option Val :=
  match o with
  | .add => some (.bits 32 (ws.foldl (· + ·) w))
  | .and => some (.bits 32 (ws.foldl (· &&& ·) w))
  | .or => some (.bits 32 (ws.foldl (· ||| ·) w))
  | .xor => some (.bits 32 (ws.foldl (· ^^^ ·) w))
  | .minmax signed max =>
    some (.bits 32
      (ws.foldl (fun a b => if (if signed then a.slt b else a.ult b) == max then b else a) w))
  | .fminmax max abs nan =>
    let fs : List (Model FloatFormat.binary32) :=
      (w :: ws).map fun w => Model.ofBits (if abs then w &&& 0x7FFFFFFF else w)
    if nan && fs.any (·.isNaN) then none
    else match fs.filter (!·.isNaN) with
      | y :: rest =>
        some (.ofFloat .float
          (rest.foldl (if max then Model.maximumNumber else Model.minimumNumber) y))
      | [] => none

/-- **A reduction of words is a word**: `reduxOf` gives a scalar whenever it gives a value. -/
theorem reduxOf_bits {o : Redux} {w : BitVec 32} {ws : List (BitVec 32)} {v : Val}
    (h : reduxOf o w ws = some v) : ∃ n b, v = .bits n b := by
  unfold reduxOf at h
  split at h
  all_goals try (cases h; exact ⟨_, _, rfl⟩)
  dsimp only at h
  repeat' split at h
  all_goals cases h
  all_goals exact ⟨_, _, rfl⟩

/-- The value `redux.sync` of operation `o` writes to each participating lane, from the lanes'
operands `xs` (`reduxOf` of their words): `poison` if one is `poison`; unsupported if one is
`undef`, if one is no 32-bit word, if there is none, or where the result is PTX's canonical NaN
(`reduxOf` gives `none`). -/
def reduxVal (o : Redux) (xs : List Val) : Except Fault Val :=
  if xs.any (· matches .undef) then throw (.unsupported "use of undef")
  else if xs.any (· matches .poison) then pure .poison
  else match xs.mapM Val.word32? with
    | some (w :: ws) => match reduxOf o w ws with
      | some v => pure v
      | none => throw (.unsupported "redux.sync.f32 min or max whose result is PTX's canonical NaN \
          (PTX ISA 9.5 section 9.7.15.13 gives no binary32 encoding of it)")
    | some [] => throw (.unsupported "redux.sync with no participant")
    | none => throw (.unsupported "redux.sync of an operand that is no 32-bit word")

/-- **A reduction's value is `poison` or a scalar**, for every operation and operands:
`reduxVal` gives no pointer, vector or aggregate. -/
theorem reduxVal_ok {o : Redux} {xs : List Val} {v : Val} (h : reduxVal o xs = .ok v) :
    v = .poison ∨ ∃ w b, v = .bits w b := by
  unfold reduxVal at h
  split at h
  · cases h
  split at h
  · cases h
    exact .inl rfl
  split at h
  · split at h
    · cases h
      exact .inr (reduxOf_bits ‹_›)
    · cases h
  all_goals cases h

/-- The threads `ns` of `ts` that wait, resumed with results `v` under their callees' return
attributes in memory `m` (`withAttrs`). -/
def resumeAll (l : Layout) (m : Mem) (ts : Array Status) (ns : List Nat) (v : Nat → Option Val) :
    Except Fault (Array Status) :=
  ns.foldlM (init := ts) fun (ts : Array Status) n => match ts[n]? with
    | some (Status.wait t _ _ fn) => do
      return ts.set! n (.run (t.resume (← (v n).mapM (withAttrs l m fn.ret fn.retAttrs))))
    | _ => pure ts

/-- **The waiting threads resumed.** For every layout `l`, memory `m`, results `v` and array of
statuses `ts` in which each of the distinct threads `ns` waits, from thread `u k`, at a call whose
callee's return attributes take `v k` to `r k` in `m` (`withAttrs`): `resumeAll` sets each
thread `k` of `ns` running `(u k).resume (r k)` (`Thread.resume`), in turn. -/
theorem _root_.MojoProof.Sym.resumeAll_eq {l : Layout} {m : Mem} {v : Nat → Option Val}
    {u : Nat → Thread} {r : Nat → Option Val} :
    ∀ {ns : List Nat} {ts : Array Status}, ns.Nodup →
      (∀ k ∈ ns, ∃ i as d, ts[k]? = some (.wait (u k) i as d) ∧
        (v k).mapM (withAttrs l m d.ret d.retAttrs) = .ok (r k)) →
      resumeAll l m ts ns v =
        .ok (ns.foldl (fun ts k => ts.set! k (.run ((u k).resume (r k)))) ts)
  | [], _, _, _ => rfl
  | n :: ns, ts, hd, h => by
    obtain ⟨i, as, d, hn, hv⟩ := h n List.mem_cons_self
    have hd' := List.nodup_cons.1 hd
    have e := Sym.resumeAll_eq (ns := ns) (ts := ts.set! n (.run ((u n).resume (r n)))) hd'.2
      fun k hk => by
        obtain ⟨i, as, d, hk', hv⟩ := h k (List.mem_cons_of_mem _ hk)
        refine ⟨i, as, d, ?_, hv⟩
        rw [Array.set!_eq_setIfInBounds,
          Array.getElem?_setIfInBounds_ne (fun e => hd'.1 (by subst e; exact hk))]
        exact hk'
    unfold resumeAll at e ⊢
    rw [List.foldlM_cons, hn]
    simp only [bind, Except.bind, hv, pure, Except.pure]
    exact e

/-- The results of the `mma` of the importer's value `v` with the accumulation policy `A` that
the 32 lanes of a warp, with statuses `sts` in order, wait at at the instruction `p`
(`Thread.at`): lane `l`'s result `y l` is `mmaGrid A`'s on the lanes' arguments; `none` while a
lane runs. Unsupported: a lane that waits at another collective or instruction or has returned,
and operands `mmaGrid` rejects; a lane at that instruction whose site, or a frame's call, is in a
block of a cycle with several entries, in its function's reachable graph (a block the entry
block does not reach is no entry) or in a round's cut graph (`Thread.irreducibleAt`, naming the
function and the block), whatever its decisions, this library's restriction, not undefined
behavior; and a lane at that instruction whose decisions (`Thread.decisions`, at the site's
conditions, `Func.ctrlDeps`: its control dependences, and those in each round's graph as the
cycles that contain it are cut at their entries, in the reachable graph; and the number of each
caller's current call at its call's position, `Frame.callNo`) are not `c`
(`Grid.fire` gives the waiting thread's), this library's refusal:
the `.aligned` `mma` asks all threads of the warp to evaluate its condition identically,
"otherwise behavior is undefined" (PTX ISA 9.5, section 9.7.16.5.14), at every target, and lanes
that took other LLVM decisions are not known to evaluate it identically, nor known not to (no
lowering invariant relates the two), so the release is refused, not called undefined. -/
def mmaRes (A : MmaAcc) (sts : List (Option Status)) (p : Option (String × Nat × Nat))
    (c : List (String × Nat × Nat × List (Nat × Nat)) × List Nat) (v : Mma) :
    Except Fault (Option (Nat → Val)) := do
  let xs : List (Option (List Val)) ← sts.mapM fun
    | some (Status.wait t' (.mma v') args _) =>
      if v' = v ∧ t'.at = p then
        if let some (f, blk) := t'.irreducibleAt then
          throw (.unsupported s!"mma in a cycle with several entries (function @{f}, block \
            %{blk}): this library does not release an aligned collective there")
        else if t'.decisions = c then pure (some args)
        else throw (.unsupported "mma whose participants' decisions at the site's control \
          dependences or numbers of their callers' current calls differ (this library's \
          restriction: the .aligned mma requires all threads in the warp to evaluate its \
          condition identically, PTX ISA 9.5 section 9.7.16.5.14, and lanes that took other LLVM \
          branch decisions are not known to)")
      else throw (.unsupported "lanes of a warp at different collectives")
    | some (Status.wait ..) => throw (.unsupported "lanes of a warp at different collectives")
    | some .done => throw (.unsupported "mma in a warp with a returned lane")
    | _ => pure none
  let some xs := xs.mapM id | return none
  let some y := mmaGrid A v fun l => xs.getD l [] |
    throw (.unsupported "mma operands the grid does not model")
  return some y

/-- The fault of a thread of a block of `size` threads that waits at the barrier `b` of `Bar`
with arguments `args` (`Grid.fire`), each read from PTX ISA 9.5. At `barrier.cta.sync` and
`barrier.cta.arrive` (section 9.7.15.1), an undefined barrier number, or one outside `0-15`
("Source operand a specifies a logical barrier resource as an immediate constant or register
with value 0 through 15"), is undefined behavior; so is an undefined thread count, and a count
that is not a multiple of 32 ("When specifying a thread count, the value must be a multiple of
the warp size"), or zero at an arrive ("Note that a non-zero thread count is required for
barrier{.cta}.arrive"). A count other than the block's thread count `size` is unsupported: its
participants are any warps that arrive with that barrier number ("either specified number of
threads (in multiple of warp size) or all threads in the CTA participate"), not a group the grid
can name. At the block's count the barrier is the block barrier's group, but it completes on
arrivals at any instruction with its number and count, sync or arrive ("Different warps may
execute different forms of the barrier{.cta} instruction using the same barrier name and thread
count"), and the grid holds no arrival count: unsupported too, as is every arrive, which "does
not cause executing thread to wait for threads of other participating warps". The cluster
barrier (section 9.7.15.3) completes when "all non-exited threads in the cluster have executed
barrier.cluster.arrive", of every block of the cluster: unsupported. Other arguments are
unsupported. -/
def barFault (size : Nat) (b : Bar) (args : List Val) : Fault :=
  match b, args with
  | .sync _, [x, k] | .arrive _, [x, k] =>
    match x.word?, k.word? with
    | none, _ => .ub "barrier number not defined"
    | some a, none => if a < 16 then .ub "barrier thread count not defined"
      else .ub "barrier number outside 0-15"
    | some a, some n =>
      if 16 ≤ a then .ub "barrier number outside 0-15"
      else if n % 32 ≠ 0 then .ub "barrier thread count not a multiple of the warp size"
      else if n = 0 ∧ b matches .arrive _ then .ub "barrier.cta.arrive with thread count 0"
      else if n ≠ size then .unsupported s!"barrier with thread count {n} in a block whose \
        thread count is {size} (the grid does not name the warps that take part)"
      else if b matches .arrive _ then .unsupported "barrier.cta.arrive in a grid (the grid \
        holds no barrier's arrival count)"
      else .unsupported "barrier.cta.sync with a thread count in a grid (the grid holds no \
        barrier's arrival count, which an arrive at the same barrier also counts)"
  | .clusterArrive .., _ | .clusterWait _, _ => .unsupported "cluster barrier in a grid (the grid \
    holds no cluster's arrivals)"
  | _, _ => .unsupported "barrier with ill-typed arguments"

/-- The result every lane of a warp barrier or vote `w` (`Intrinsic.warp`) resumes with, from the
lanes `ps` that take part, each lane of the warp with its arguments after the member mask: none
for `bar.warp.sync`, which has no result; for a vote, from the lanes' predicates (`Val.bit?`), as
PTX ISA 9.5, section 9.7.15.10 gives them over "all non-exited threads in membermask" (here the
lanes `ps`): `.all` true when every predicate is, `.any` when one is, `.uni` when all are equal,
and `.ballot` the word whose bit `j` is lane `j`'s predicate ("copies the predicate from each
thread in membermask into the corresponding bit position of destination register d, where the
bit position corresponds to the thread's lane id"), 0 for a lane not in `ps`. A predicate that is
not defined (poison or undef) is unsupported, this library's refusal: neither LangRef nor PTX says
what a vote of one gives. `elect.sync` is unsupported: its lanes pass no predicate, and this
library does not choose the lane it elects, which PTX ISA 9.5 section 9.7.15.15 leaves to the
hardware ("Election of a leader thread happens deterministically, i.e. the same leader thread is
elected for the same membermask every time"); the result `.elect` shares with `.uni` and `.sync`
in the last match is not reached. -/
def warpRes (w : WarpOp) (ps : List (Nat × List Val)) : Except Fault (Option Val) := do
  if w = .sync then return none
  let bs ← ps.mapM fun
    | (j, [p]) => match p.bit? with
      | some b => pure (j, b)
      | none => throw (.unsupported "vote of a predicate that is not defined")
    | _ => throw (.unsupported (if w = .elect then "elect.sync in a grid (this library does not \
      choose the elected lane)" else "vote with ill-typed arguments"))
  return some <| match w with
    | .ballot => .bits 32 (BitVec.ofNat 32 (bs.map fun (j, b) => if b then 2 ^ j else 0).sum)
    | .all => .ofBool (bs.all (·.2))
    | .any => .ofBool (bs.any (·.2))
    | .uni | .sync | .elect => .ofBool (bs.all (·.2) || bs.all (!·.2))

/-- **A warp barrier or vote resumes with an integer or nothing**, for every form `w` and lanes
`ps`: a result `warpRes` gives is `bits` (an `i32` ballot word or an `i1` vote). -/
theorem warpRes_bits {w : WarpOp} {ps : List (Nat × List Val)} {v : Option Val}
    (h : warpRes w ps = .ok v) : ∀ x, v = some x → ∃ k b, x = .bits k b := by
  intro x hx
  unfold warpRes at h
  simp only [bind, Except.bind, pure, Except.pure] at h
  split at h
  · cases h
    cases hx
  · split at h
    · cases h
    · cases h
      cases hx
      cases w <;> exact ⟨_, _, rfl⟩

/-- The collective call thread `n` waits at, completed for all its participants (their results
under the callee's return attributes, in thread `n`'s context), or `none`; `none` if thread `n`
does not wait. Every participant is looked at, so a fault at one is the result even when another
still runs.
- At a barrier the participants are the threads of `n`'s block of threads. One that waits at
  another barrier instruction (another LLVM site, `Thread.at`) is undefined behavior here, and
  in PTX only on the premise that the lowering keeps divergently executed LLVM sites distinct
  PTX instructions, which no cited PTX or LLVM rule gives (the module docstring; TRUST T7). An
  undefined barrier number and one outside 0-15 are undefined behavior, and so, in the
  semantics, are one that waits at this instruction with another barrier number and one that
  has returned: both stricter than PTX, which admits a barrier number in a register and
  releases a barrier from waiting on exited threads (the module docstring; TRUST T7). One that
  waits at this instruction reached by other decisions than `n`'s at `n`'s conditions
  (`Thread.decisions`: the frames' sites, each frame's decisions at its block's conditions,
  `Func.ctrlDeps`: the blocks its block is control dependent on, and those it is control
  dependent on in each round's graph as the cycles that contain it are cut at their entries, in
  the function's reachable graph, and the number of each frame below the top's current call at
  its call's position, `Frame.callNo`) is unsupported, this library's refusal with section
  9.7.15.1's rule for the aligned barrier in
  conditionally executed code as its reason ("should only be used if it is known that all
  threads in CTA evaluate the condition identically, otherwise behavior is undefined"), at every
  target: LLVM decisions that differ do not show that PTX's evaluations of the condition differ.
  Before the decisions, one that waits at this instruction and whose site, or a frame's call,
  is in a block of a cycle with several entries, in its function's reachable graph (a block the
  entry block does not reach is no entry) or in a round's cut graph (`Thread.irreducibleAt`), is
  unsupported whatever its decisions, the fault naming the function and the block: this
  library's restriction, not undefined behavior.
  If no participant faults and one runs or waits at another collective call, the result is
  `none`; if all wait at this barrier, it completes.
- At a shuffle the participants are the lanes of `n`'s warp inside its block of threads. One that
  waits at another collective, or at this one with another mode, mask or instruction, or has
  returned, is unsupported (as is a partial member mask of `n`; another lane's undefined mask
  is another mask). An undefined member mask of `n`, and an undefined lane or clamp operand of a
  lane that waits here, are undefined behavior. If no lane faults and one runs, the result is
  `none`; if all wait here, it completes.
- The release of the lanes waiting at one shuffle site (`Thread.at`), whatever loop iteration
  each is in, is PTX's meaning at sm_70 and higher restricted to one site: section 9.7.10.6 then
  has `shfl.sync` "wait until all non-exited threads corresponding to membermask have executed
  shfl.sync with the same qualifiers and same membermask value", and the convergence its Note
  requires is for ".target sm_6x or below", which this does not model. Those targets are refused
  at the check (`Intrinsic.minTarget`'s sm_70, this library's restriction; `Func.targetBad`).
  This sm_70 meaning is the shuffles' only: the barrier and `mma` are `.aligned` at every target,
  and their release compares the decisions (`Thread.decisions`).
- At a warp barrier (`bar.warp.sync`) or a vote (`vote.sync`, `Intrinsic.warp`) the participants
  are the lanes of `n`'s warp inside its block of threads, as at a shuffle, with the same
  refusals: one that waits at another collective, or at this one with another form, mask or
  instruction, or has returned, is unsupported, and so is a partial member mask of `n`; an
  undefined member mask of `n` is undefined behavior ("The behavior of bar.warp.sync is undefined
  if the executing thread is not in the membermask", PTX ISA 9.5, section 9.7.15.2; the same of
  `vote.sync`, 9.7.15.10). A warp barrier in a warp cut by its block of threads (a last warp
  with lanes past the block) is unsupported: section 9.7.15.2 has it "wait until all threads
  corresponding to membermask have executed a bar.warp.sync", with no exception for threads that
  do not run, and the full mask names lanes the block does not have, which never execute it; the
  shuffle, `redux.sync` and the votes wait for "all non-exited threads corresponding to
  membermask" (9.7.10.6, 9.7.15.13, 9.7.15.10), read here as the lanes inside the block, so a
  cut warp's lanes complete them. If no lane faults and one runs, the result is `none`; if all
  wait here, each resumes with `warpRes`'s result; at `elect.sync` (`WarpOp.elect`) `warpRes` refuses
  the release, unsupported. As at a shuffle, the release at one site is the
  sm_70 meaning of both ("wait until all threads corresponding to membermask have executed a
  bar.warp.sync with the same membermask value", "wait until all non-exited threads corresponding
  to membermask have executed vote.sync with the same qualifiers and same membermask value"), and
  older targets are refused at the check (`Intrinsic.minTarget`). The warp barrier is a sync
  point of the run: no lane passes it before every lane of the warp has reached it. It logs no
  event (`Grid.fired`), so the race check (MojoProof/Sem/Race.lean), which orders
  accesses by block barriers only, does not use the memory ordering PTX gives it ("bar.warp.sync
  also guarantee memory ordering among threads participating in barrier"): two lanes' accesses
  that only a warp barrier orders count as a race, stricter than PTX, never weaker.
- At an `mma` the participants are the 32 lanes of `n`'s warp: a warp not whole in its block of
  threads, a lane that waits at another collective or instruction or has returned (`mmaRes`),
  and operands `mmaGrid` does not model are unsupported, and so are a lane at this instruction
  in a block of a cycle with several entries (`Thread.irreducibleAt`, whatever its decisions)
  and a lane at this instruction reached by other decisions than `n`'s at `n`'s conditions, or
  whose callers' current calls have other numbers (`mmaRes`, this library's refusal for section
  9.7.16.5.14's rule). If no lane faults and one
  runs, the result is `none`; if all wait here, each lane resumes with its aggregate of D
  registers, from the launch's accumulation policy `L.acc`.
- At a `redux.sync` the participants are those of a shuffle, the lanes of `n`'s warp inside its
  block of threads, and the rules are the shuffle's: one that waits at another collective, or at
  this one with another operation, mask or instruction, or has returned, is unsupported, as is a
  partial member mask of `n`, and an undefined member mask of `n` is undefined behavior. If no
  lane faults and one runs, the result is `none`; if all wait here, each resumes with the
  reduction of their operands (`reduxVal`). Section 9.7.15.13 has `redux.sync` "wait until all
  non-exited threads corresponding to membermask have executed redux.sync with the same
  qualifiers and same membermask value before resuming execution", and requires sm_80, where the
  release at one site is the shuffles' sm_70 meaning; "The behavior of redux.sync is undefined if
  the executing thread is not in the membermask", which the full mask excludes.
- `ldmatrix` (`.aligned` too, section 9.7.16.5.15, but not released here), and a collective call
  with ill-typed arguments, are unsupported.
- A member of the mbarrier family (`Mbar`) that waits here is unsupported: the grid holds no
  mbarrier object, whose phases and counts `MbarState` (MojoProof/Sem/Mbarrier.lean) models for
  one object, so no thread gets past an `mbarrier.init` or an arrive.
- A barrier of `Bar` that waits here faults as `barFault` gives: an undefined barrier number or
  thread count, a number outside 0-15, a count that is not a multiple of 32, or a zero count at
  an arrive, is undefined behavior (PTX ISA 9.5 section 9.7.15.1); every other case is
  unsupported, since the grid holds no barrier's arrival count. A named barrier completes when
  its thread count has arrived, whole warps at a time, at any of its instructions, sync or arrive
  ("Different warps may execute different forms of the barrier{.cta} instruction using the same
  barrier name and thread count", section 9.7.15.1), and the cluster barrier when "all
  non-exited threads in the cluster have executed barrier.cluster.arrive" (section 9.7.15.3);
  neither is a group of threads at one instruction, as the block barrier's release reads it. So
  no thread gets past one, an arrive included, which in PTX does not wait: a run that reaches one
  stops with this fault, never with a meaning the barrier does not have. -/
def Grid.fire (L : Launch) (c : Nat → Ctx) (g : Grid) (n : Nat) :
    Except Fault (Option Grid) := do
  let some (.wait t i args _) := g.threads[n]? | return none
  let l := (c n).prog.layout
  let size := volume L.block
  match i, args with
  | .barrier, [x] =>
    let some bar := x.word? | throw (.ub "barrier number not defined")
    unless bar < 16 do throw (.ub "barrier number outside 0-15")
    let group := (List.range size).map (n / size * size + ·)
    let states : List Bool ← group.mapM fun k => match g.threads[k]? with
      | some (Status.wait t' .barrier [x'] _) =>
        if x'.word? = some bar ∧ t'.at = t.at then
          if let some (f, blk) := t'.irreducibleAt then
            throw (.unsupported s!"aligned barrier in a cycle with several entries (function \
              @{f}, block %{blk}): this library does not release an aligned collective there")
          else if t'.decisions = t.decisions then pure true
          else throw (.unsupported "aligned barrier whose participants' decisions at the \
            site's control dependences or numbers of their callers' current calls differ (this \
            library's restriction: the aligned barrier in conditionally executed code requires \
            all threads in CTA to evaluate the condition identically, PTX ISA 9.5 section \
            9.7.15.1, and threads that took other LLVM branch decisions are not known to)")
        else throw (.ub "threads of a block at different barriers")
      | some .done => throw (.ub "aligned barrier with a returned thread")
      | _ => pure false
    if states.all (·) then
      return some { threads := ← resumeAll l g.mem g.threads group fun _ => none,
                    mem := g.mem.log (.barrier (n / size)) }
    else return none
  | .shfl mode, [msk, _, _, _] =>
    let some mask := msk.word? | throw (.ub "shfl member mask not defined")
    unless mask = 2 ^ 32 - 1 do throw (.unsupported "shfl with a partial member mask")
    let lane := n % size % 32
    let base := n - lane
    let lanes := (List.range 32).filter fun j => n % size - lane + j < size
    let parts : List (Option (Nat × Val × Nat × Nat)) ← lanes.mapM fun j =>
      match g.threads[base + j]? with
      | some (Status.wait t' (.shfl mode') [msk', a, b, c] _) =>
        if mode' = mode ∧ msk'.word? = some mask ∧ t'.at = t.at then
          match b.word?, c.word? with
          | some b, some c => pure (some (j, a, b, c))
          | _, _ => throw (.ub "shfl lane or clamp operand not defined")
        else throw (.unsupported "lanes of a warp at different collectives")
      | some (Status.wait ..) => throw (.unsupported "lanes of a warp at different collectives")
      | some .done => throw (.unsupported "shfl in a warp with a returned lane")
      | _ => pure none
    let some parts := parts.mapM id | return none
    let src (j : Nat) : Val := ((parts.find? (·.1 = j)).map (·.2.1)).getD .poison
    let res (k : Nat) : Option Val :=
      (parts.find? (base + ·.1 = k)).map fun (j, _, b, c) => src (shflSource mode j b c)
    return some { g with threads := ← resumeAll l g.mem g.threads (parts.map (base + ·.1)) res }
  | .redux op, [_, msk] =>
    let some mask := msk.word? | throw (.ub "redux.sync member mask not defined")
    unless mask = 2 ^ 32 - 1 do throw (.unsupported "redux.sync with a partial member mask")
    let lane := n % size % 32
    let base := n - lane
    let lanes := (List.range 32).filter fun j => n % size - lane + j < size
    let parts : List (Option (Nat × Val)) ← lanes.mapM fun j =>
      match g.threads[base + j]? with
      | some (Status.wait t' (.redux op') [a, msk'] _) =>
        if op' = op ∧ msk'.word? = some mask ∧ t'.at = t.at then pure (some (j, a))
        else throw (.unsupported "lanes of a warp at different collectives")
      | some (Status.wait ..) => throw (.unsupported "lanes of a warp at different collectives")
      | some .done => throw (.unsupported "redux.sync in a warp with a returned lane")
      | _ => pure none
    let some parts := parts.mapM id | return none
    let r ← reduxVal op (parts.map (·.2))
    let res (_ : Nat) : Option Val := some r
    return some { g with threads := ← resumeAll l g.mem g.threads (parts.map (base + ·.1)) res }
  | .warp w, msk :: _ =>
    let some mask := msk.word? | throw (.ub "warp barrier or vote member mask not defined")
    unless mask = 2 ^ 32 - 1 do
      throw (.unsupported "warp barrier or vote with a partial member mask")
    let lane := n % size % 32
    let base := n - lane
    unless w ≠ .sync ∨ n % size - lane + 32 ≤ size do
      throw (.unsupported "bar.warp.sync with the full member mask in a warp cut by its block of \
        threads (PTX ISA 9.7.15.2 waits for all threads of the member mask)")
    let lanes := (List.range 32).filter fun j => n % size - lane + j < size
    let parts : List (Option (Nat × List Val)) ← lanes.mapM fun j =>
      match g.threads[base + j]? with
      | some (Status.wait t' (.warp w') (msk' :: ps) _) =>
        if w' = w ∧ msk'.word? = some mask ∧ t'.at = t.at then pure (some (j, ps))
        else throw (.unsupported "lanes of a warp at different collectives")
      | some (Status.wait ..) => throw (.unsupported "lanes of a warp at different collectives")
      | some .done => throw (.unsupported "warp barrier or vote in a warp with a returned lane")
      | _ => pure none
    let some parts := parts.mapM id | return none
    let v ← warpRes w parts
    let ts ← resumeAll l g.mem g.threads (parts.map (base + ·.1)) fun _ => v
    return some { g with threads := ts }
  | .mma v, _ =>
    let lane := n % size % 32
    let base := n - lane
    unless n % size - lane + 32 ≤ size do
      throw (.unsupported "mma in a warp cut by its block of threads")
    let some y ← mmaRes L.acc ((List.range 32).map fun j => g.threads[base + j]?) t.at
        t.decisions v |
      return none
    let res (k : Nat) : Option Val := some (y (k - base))
    let lanes := (List.range 32).map (base + ·)
    return some { g with threads := ← resumeAll l g.mem g.threads lanes res }
  | .ldmatrix _, _ => throw (.unsupported "ldmatrix in a grid")
  | .mbarrier _, _ => throw (.unsupported "mbarrier operation in a grid (the grid holds no \
      mbarrier object)")
  | .bar b, _ => throw (barFault size b args)
  | _, _ => throw (.unsupported "collective call with ill-typed arguments")

/-- **The `mma` results come from lanes that all wait at it**, for every policy, statuses,
instruction, decisions and `Mma` value: when `mmaRes A sts p c v` gives results `y`, the `i`-th
status of `sts` is a wait at that `mma` at the instruction `p` with arguments `x i`, for some `x`
on which `mmaGrid A v` gives `y`, with the decisions `c` (`Thread.decisions`). -/
theorem mmaRes_ok {A : MmaAcc} {sts : List (Option Status)} {p : Option (String × Nat × Nat)}
    {c : List (String × Nat × Nat × List (Nat × Nat)) × List Nat}
    {v : Mma} {y : Nat → Val} (h : mmaRes A sts p c v = .ok (some y)) :
    ∃ x : Nat → List Val, mmaGrid A v x = some y ∧
      ∀ i (hi : i < sts.length), ∃ t fn, sts[i] = some (.wait t (.mma v) (x i) fn) ∧ t.at = p ∧
        t.decisions = c := by
  have key : ∀ {F : Option Status → Except Fault (Option (List Val))} (l : List (Option Status))
      {xs : List (Option (List Val))} {ys : List (List Val)},
      l.mapM F = .ok xs → xs.mapM id = some ys →
        ∀ i (hi : i < l.length), F l[i] = .ok (some (ys.getD i [])) := by
    intro F l
    induction l with
    | nil => intro _ _ _ _ i hi; exact absurd hi (Nat.not_lt_zero _)
    | cons a l ih =>
      intro xs ys h1 h2 i hi
      simp only [List.mapM_cons, bind, Except.bind, pure, Except.pure] at h1
      split at h1
      · cases h1
      rename_i b hb
      split at h1
      · cases h1
      rename_i bs hbs
      cases h1
      cases b with
      | none => simp at h2
      | some c =>
        cases hcs : bs.mapM id with
        | none => simp [hcs] at h2
        | some cs =>
          have e : ys = c :: cs := by simpa [hcs] using h2.symm
          subst e
          cases i with
          | zero => simpa using hb
          | succ i => simpa using ih hbs hcs i (by simpa using hi)
  unfold mmaRes at h
  simp only [bind, Except.bind, pure, Except.pure] at h
  split at h
  · cases h
  rename_i xs hxs
  split at h
  · rename_i ys hys
    split at h
    · rename_i y' hy
      cases h
      refine ⟨fun l => ys.getD l [], hy, fun i hi => ?_⟩
      have e := key _ hxs hys i hi
      revert e
      split
      · rename_i t' v' args fn hs
        split
        · rename_i hc
          split
          · intro e
            cases e
          · split
            · rename_i hc'
              intro e
              cases e
              obtain ⟨rfl, hat⟩ := hc
              exact ⟨t', fn, hs, hat, hc'⟩
            · intro e
              cases e
        · intro e
          cases e
      all_goals intro e; cases e
    · cases h
  · cases h

-- `mmaRes_ok`'s statement at b145cff, at every value of `mmaRes`'s new argument `c` (the waiting
-- thread's decisions), from `mmaRes_ok`.
example {A : MmaAcc} {sts : List (Option Status)} {p : Option (String × Nat × Nat)}
    {c : List (String × Nat × Nat × List (Nat × Nat)) × List Nat}
    {v : Mma} {y : Nat → Val} (h : mmaRes A sts p c v = .ok (some y)) :
    ∃ x : Nat → List Val, mmaGrid A v x = some y ∧
      ∀ i (hi : i < sts.length), ∃ t fn, sts[i] = some (.wait t (.mma v) (x i) fn) ∧ t.at = p :=
  let ⟨x, hx, hs⟩ := mmaRes_ok h
  ⟨x, hx, fun i hi => let ⟨t, fn, h₁, h₂, _⟩ := hs i hi; ⟨t, fn, h₁, h₂⟩⟩

/-- One step of any schedule: a running thread takes a step, or a collective call completes. -/
def Grid.Step (L : Launch) (c : Nat → Ctx) (g g' : Grid) : Prop :=
  ∃ n, g.advance c n = .ok (some g') ∨ g.fire L c n = .ok (some g')

/-- Thread `n` runs until it waits or returns, for at most `fuel` steps. -/
def Grid.runThread (c : Nat → Ctx) (n : Nat) : Nat → Grid → Except Fault Grid
  | 0, _ => throw (.unsupported "out of fuel")
  | fuel + 1, g => do
    match ← g.advance c n with
    | some g' => g'.runThread c n fuel
    | none => pure g

/-- Threads `ns` run in turn until each waits or returns. -/
def Grid.runAll (c : Nat → Ctx) (fuel : Nat) : List Nat → Grid → Except Fault Grid
  | [], g => pure g
  | n :: ns, g => do Grid.runAll c fuel ns (← g.runThread c n fuel)

/-- The collective calls threads `ns` wait at complete in turn, where they can; with whether one
did. -/
def Grid.fireAll (L : Launch) (c : Nat → Ctx) : List Nat → Grid → Except Fault (Grid × Bool)
  | [], g => pure (g, false)
  | n :: ns, g => do
    match ← g.fire L c n with
    | some g' => return ((← Grid.fireAll L c ns g').1, true)
    | none => Grid.fireAll L c ns g

/-- The evaluator: at most `phases` phases with at most `fuel` steps per thread and phase. -/
def Grid.run (L : Launch) (c : Nat → Ctx) (fuel : Nat) : Nat → Grid → Except Fault Grid
  | 0, _ => throw (.unsupported "out of phases")
  | phases + 1, g =>
    if g.threads.all (· matches .done) then pure g
    else do
      let ns := List.range g.threads.size
      let r ← Grid.fireAll L c ns (← Grid.runAll c fuel ns g)
      if r.2 then Grid.run L c fuel phases { r.1 with mem := r.1.mem.compact }
      else if r.1.threads.all (· matches .done) then pure r.1
      else throw (.ub "deadlock: no thread runs and no collective call completes")

namespace Grid

variable {L : Launch} {c : Nat → Ctx}

/-- What `Grid.runThread` returns is reachable by `Grid.Step`, for every launch, contexts, thread,
fuel and grid. -/
theorem runThread_reach {n : Nat} :
    ∀ {fuel : Nat} {g g' : Grid}, g.runThread c n fuel = .ok g' →
      Relation.ReflTransGen (Grid.Step L c) g g'
  | 0, g, g', h => by simp [runThread] at h
  | fuel + 1, g, g', h => by
    simp only [runThread, bind, Except.bind] at h
    split at h
    · cases h
    · rename_i o ho
      cases o with
      | none => cases h; exact .refl
      | some g₁ => exact .head ⟨n, .inl ho⟩ (runThread_reach h)

/-- What `Grid.runAll` returns is reachable by `Grid.Step`, for every launch, contexts, fuel, list
of threads and grid. -/
theorem runAll_reach {fuel : Nat} :
    ∀ {ns : List Nat} {g g' : Grid}, Grid.runAll c fuel ns g = .ok g' →
      Relation.ReflTransGen (Grid.Step L c) g g'
  | [], g, g', h => by cases h; exact .refl
  | n :: ns, g, g', h => by
    simp only [runAll, bind, Except.bind] at h
    split at h
    · cases h
    · rename_i g₁ h₁
      exact (runThread_reach h₁).trans (runAll_reach h)

/-- The grid `Grid.fireAll` returns is reachable by `Grid.Step`, for every launch, contexts, list
of threads and grid. -/
theorem fireAll_reach :
    ∀ {ns : List Nat} {g g' : Grid} {b : Bool}, Grid.fireAll L c ns g = .ok (g', b) →
      Relation.ReflTransGen (Grid.Step L c) g g'
  | [], g, g', b, h => by cases h; exact .refl
  | n :: ns, g, g', b, h => by
    simp only [fireAll, bind, Except.bind] at h
    split at h
    · cases h
    · rename_i o ho
      cases o with
      | none => exact fireAll_reach h
      | some g₁ =>
        simp only [pure, Except.pure] at h
        split at h
        · cases h
        · rename_i p hp
          cases h
          exact .head ⟨n, .inr ho⟩ (fireAll_reach hp)

/-- Every state the evaluator reaches is reachable by steps of some schedule. -/
theorem run_reach {fuel : Nat} :
    ∀ {phases : Nat} {g g' : Grid}, g.run L c fuel phases = .ok g' →
      Relation.ReflTransGen (Grid.Step L c) g g'
  | 0, g, g', h => by simp [run] at h
  | phases + 1, g, g', h => by
    simp only [run] at h
    split at h
    · cases h; exact .refl
    · simp only [bind, Except.bind] at h
      split at h
      · cases h
      · rename_i g₁ h₁
        split at h
        · cases h
        · rename_i r hr
          have hr' := (runAll_reach (L := L) h₁).trans (fireAll_reach hr)
          split at h
          · have := run_reach h
            rw [Mem.compact_eq] at this
            exact hr'.trans this
          · split at h
            · cases h; exact hr'
            · cases h

end Grid

end MojoProof.Sem
