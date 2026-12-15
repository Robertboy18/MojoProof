import MojoProof.Sem.Eval
import MojoProof.Sem.Approx
import MojoProof.LLVM.Import
import MojoProof.LLVM.Printer
import Mathlib.Data.Nat.Pairing

/-!
# One thread

The small-step semantics of one thread of a kernel: `step` runs one instruction or terminator of
the innermost call frame on a memory. LLVM's nondeterminism is split in two, each a function
`Nat → Nat` in the context that step `k` of a thread
reads at `Nat.pair k i`, so every choice of every step is free. Skeleton choices (`Ctx.addr`) are
the addresses of an `alloca`'s block. Payload choices (`Ctx.oracle`) are the float freedoms (NaN
results, contraction, `maxnum`, `rsqrt.approx`, `rcp.approx`, the approximate `ex2`, `lg2` and
`sqrt`, the 8-bit conversions' NaN results)
and are read by float operations only.
Statements about all executions quantify over both.

* Registers hold values; an `fmul contract` result also records its operands, which a later
  `fadd contract` / `fsub contract` may fuse (`MojoProof.Sem.contract`) when it reads the result
  directly as a register. A `select` gives its result its chosen arm's record, lane by lane for
  a vector condition (`selectProd`), as LLVM may fold a `select` or sink the addition into its
  arms and then fuse. No other contraction is modeled, and every result about a program assumes
  that the code generator performs none (TRUST T9): neither along another path from an
  `fmul contract` result to an `fadd` or `fsub contract` (for example a `phi`, by SimplifyCFG or
  sinking; memory, by store-to-load forwarding; `insertvalue`/`extractvalue` and
  `insertelement`/`extractelement`/`shufflevector`, by InstCombine folding a matching pair; a
  call, by inlining, through an argument or the return value; a conversion; `fneg`), nor of a
  multiply that a rewrite creates (an `fdiv` by a constant whose reciprocal is exact, turned into
  an `fmul`, then fused with the `fadd contract` that reads it; any rewrite that leaves a
  multiply feeding an addition with `contract`).
* On entry to a block its `phi`s are evaluated together, for the edge taken (LangRef, "phi").
* `alloca` allocates a block in the layout's alloca space, owned by the thread, numbered from the
  thread and its step count (`Mem.fresh`), so that the numbers do not depend on the schedule; a
  number in use is unsupported (no step removes a block, so that fault persists). It
  starts dead if the function calls `llvm.lifetime.start` on it, live otherwise (LangRef,
  "llvm.lifetime.start"); a frame's blocks die when it returns. `lifetime.start` makes its block
  live with undefined bytes, `lifetime.end` dead; on poison both do nothing, and on a block the
  thread does not own they are unsupported. Their operand must be poison or a register that an
  `alloca` of the function defines, which `Func.check` checks of the function's text (LangRef,
  "llvm.lifetime.start", Arguments: otherwise the IR is ill-formed; unsupported).
* Calls to defined functions push a frame; `byval` arguments of such calls are unsupported. A
  `noundef` parameter (of the callee or at the call) or return value that is poison or `undef`
  is undefined behavior, and so is such a value from a load with `!noundef` (LangRef, "load").
  An argument or result outside its `range` attribute is poison (element by element in a
  vector), and so is a pointer whose address is zero with `nonnull` or misaligned with `align`
  (`withAttrs`). A call of a `norecurse` function already on the thread's stack is undefined
  behavior. The attributes of the callee, defined or an intrinsic declaration, are checked at
  each call (`Func.check`): those the semantics does not check are unsupported (`willreturn`,
  `nosync`, `nofree` and `memory(...)` on a defined function; promises such as `writeonly` or
  `dereferenceable` anywhere), and so is a promise of an intrinsic declaration that the
  member's effects (`Intrinsic.effects`) break, such as `nosync` or `memory(none)` on the
  barrier, or `noreturn` on one that returns; a collective declared without `convergent` is
  unsupported, and an `immarg` argument must be a scalar integer or floating-point constant at
  its written type (`Value.immargOk`).
  An intrinsic declared `nocreateundeforpoison` whose own result (without the call's `nnan`
  and `ninf`, which may still make it poison) is not defined while its arguments are is
  undefined behavior (LangRef).
  A load records `!invariant.load` in the trace, whose promise is an obligation
  (MojoProof/Sem/Spec.lean, `Grid.Kept`); other metadata than it and `!noundef` on a load, and
  any metadata on another instruction (a `phi` included), is unsupported, and so is a `volatile`
  access (`Stmt.checkMd`). A store to a dead `alloca` (outside its lifetime or of a returned
  frame) is undefined behavior (`Mem.check`), and so is a load from a returned frame's; a load
  from an `alloca` of the loading frame or of a frame below it on the call stack (`Frame.outer`)
  outside its lifetime is unsupported, as LangRef ("Object Lifetime") makes it poison, which the
  semantics does not carry to the load's uses, unless the load carries `!noundef`, which makes
  that poison undefined behavior (LangRef, "'load' Instruction"; `deadLoad`).
  Call-site attributes other than `noundef` are unsupported, and so are fast-math flags on a
  call except `nnan` / `ninf` on `maxnum`, `minnum`, `rsqrt.approx`, `rcp.approx` and the
  approximate functions (`Approx`).
* Intrinsics: the special registers read the thread's `Env`; `smax`/`smin`/`umax`/`umin`,
  `maxnum`/`minnum` (`MojoProof.Sem.maxnum`), `vector.reduce.and`, `vector.extract` and
  `stepvector` lane by lane, and so do `ctlz` and `cttz` (`countZeros`); `rsqrt.approx.ftz.f`
  returns a word that meets PTX's contract (`MojoProof.Sem.rsqrt`, TRUST T10), and so does
  `rcp.approx.ftz.f` (`MojoProof.Sem.rcp`, TRUST T30) and each approximate function `ex2`,
  `lg2` and `sqrt` (`MojoProof.Sem.approx`, TRUST T32); the conversions of two 8-bit floats to
  two halves and of two floats to two 8-bit floats convert lane by lane (`cvtFromF8`,
  `cvtToF8`); `cp.async` commit and waits (`cp.async.wait.group`, `cp.async.wait.all`) do
  nothing (the subset has no asynchronous copies: a thread that reaches one, an inline-assembly
  call, faults, MojoProof/LLVM/Asm.lean), and so do grid dependency control's
  `llvm.nvvm.griddepcontrol.wait` and `llvm.nvvm.griddepcontrol.launch.dependents`,
  since a launch here is an isolated grid with no prerequisite or dependent grid in flight (TRUST
  T19); `prefetch.tensormap` does nothing (a cache hint) on a pointer into a live block of the
  constant space and is unsupported on every other operand; `trap` aborts (`Fault.abort`). The
  barrier, warp shuffles, `ldmatrix` and `mma` involve other threads: the thread stops at them
  (`Step.wait`) for the grid layer. So does every member of the mbarrier family but
  fence.mbarrier_init (`Mbar`: the operations on an mbarrier object, whose phases other threads'
  arrivals complete, PTX ISA 9.5 section 9.7.15.16), where the grid layer refuses it
  (`Grid.fire`); fence.mbarrier_init does nothing, since its effect "only applies to the prior
  mbarrier.init operations executed by the same thread" (section 9.7.15.4) and a thread never
  gets past an `mbarrier.init`.
* `atomicrmw` must be `seq_cst` at system scope (no `syncscope`), of an integer type whose width
  is a power of two of at least 8, with a commutative and associative operation (`add`, `and`,
  `or`, `xor`, `max`, `min`, `umax`, `umin`), and its result must be unused
  (`Stmt.checkAtomic`; float atomics, `xchg`, `nand` and used results depend on the order of the
  atomics, and `sub` is not among the admitted operations: unsupported). Its operand must be a
  scalar of its type (`Val.Scalar`: bits of its width, poison or undef; LLVM's verifier rejects
  another, and `rmw` would fault on it or not depending on the old value). It reads, combines and
  writes in one step, and leaves its result register unset (the old value depends on the order,
  and nothing reads it). Steps interleave over one memory: sequential consistency, which LLVM
  gives data-race-free runs only (TRUST T13). Loads, stores and `atomicrmw` record their
  accesses in the memory's trace (an `atomicrmw` as a read and a write, both marked with its
  operation).
* A `fence`, at every ordering the parser reads (acquire, release, acq_rel and seq_cst) and
  every `syncscope`, is a point that orders the thread's memory accesses (LangRef, "'fence'
  Instruction", Semantics: "A fence A which has (at least) release ordering semantics
  synchronizes with a fence B with (at least) acquire ordering semantics if and only if there
  exist atomic operations X and Y, both operating on some atomic object M, such that A is
  sequenced before X, X modifies M (either directly or through some side effect of a sequence
  headed by X), Y is sequenced before B, and Y observes M"; PTX ISA 9.5, 9.7.15.4: "The fence
  instruction establishes an ordering between memory accesses requested by this thread"). Steps
  already interleave over one memory in one order, so the fence changes neither the thread's
  registers nor the memory nor the trace: it steps to the next statement. Its limits: it adds no
  edge to the happens-before of `Grid.RaceFree` (program order and the barriers of one block), so
  a race freedom result never relies on a fence, and accesses that only a fence and an atomic
  order are a race there; that a fence among the accesses this semantics admits removes no
  sequentially consistent behavior is part of TRUST T13.
* A `br` or `switch` on poison or `undef`, and `unreachable`, are undefined behavior (LangRef's
  'br', 'switch' and 'unreachable' sections).

This module defines functions. Its theorems are a general fact about `Except`, that a bind
succeeds exactly when its first part succeeds and the rest succeeds on its value
(`Except.bind_eq_ok`, for all types and computations), and two about `byval` copies' addresses,
for every width, alignment, size and choice: when the lowest nonzero aligned address keeps
LangRef's rules for allocated objects, every choice's address does (`place_placed`), and every
aligned address that keeps them is a choice's (`place_onto`); and one about `launchArgs`' blocks,
for every launch: each is so placed (`launchArgs_placed`); and one about load metadata, for
every function and map of metadata nodes the start's `Func.loadMdBad` passes: each
`!invariant.load` or `!noundef` attachment names the empty node (`Func.loadMd_empty`).
-/

namespace MojoProof.Sem

open FloatLib.Floats.Formats.BinaryInterchange LLVM

/-- The special registers of one thread: those of `SReg` (`%tid`, `%ntid`, `%ctaid`, `%nctaid`
and the cluster registers) by dimension, and `%laneid`. -/
structure Env where
  /-- Builds an `Env` from the special registers and the lane number. -/
  mk ::
  /-- The registers of `SReg`, by dimension (a register with no dimension, `SReg.scalar`, at
  each). -/
  sreg : SReg → Dim → Nat
  /-- `%laneid`. -/
  laneid : Nat

/-- What a thread runs in: the program, the addresses of the globals, the thread's special
registers, the thread as memory accesses name it, its skeleton choices `addr` (an `alloca` at
step `k` reads its two addresses at `Nat.pair k 0` and `Nat.pair k 1`) and its payload choices
`oracle` (read by float operations only). -/
structure Ctx where
  /-- Builds a context from its six fields. -/
  mk ::
  /-- The program. -/
  prog : Program
  /-- The pointer of each global, by name. -/
  globals : String → Option Ptr
  /-- The thread's special registers. -/
  env : Env
  /-- The thread as its memory accesses name it. -/
  who : Who
  /-- The skeleton choices, which an `alloca` reads for its block's addresses. -/
  addr : Nat → Nat
  /-- The payload choices, read by float operations only. -/
  oracle : Nat → Nat

/-- A call frame: the function, the current block and the position in it, the registers, the
operands of `fmul contract` results, the blocks its `alloca`s made, the caller's register for the
result, the blocks the `alloca`s of the frames below it on the call stack made, the decisions
of its conditional branches and switches, and the positions of its calls. -/
structure Frame where
  /-- Builds a frame from its ten fields. -/
  mk ::
  /-- The function. -/
  fn : Func
  /-- The current block's label. -/
  label : Nat
  /-- The position in the current block. -/
  pc : Nat
  /-- The registers. -/
  regs : Nat → Option Val
  /-- The operands of each `fmul contract` result, by register. -/
  prods : Nat → Option (Val × Val)
  /-- The blocks the frame's `alloca`s made. -/
  allocas : List Nat
  /-- The caller's register for the result, if any. -/
  dest : Option Nat
  /-- The blocks the `alloca`s of the frames below this one on the call stack made (its callers,
  which have not returned): set at the call (`step`), empty for a kernel's frame. -/
  outer : List Nat := []
  /-- The decisions of the frame's conditional branches and switches, newest first: the label of
  the block and the label of the successor taken (`step`; `Frame.decided`), empty at the frame's
  start. The release of an aligned collective compares them (`Thread.decisions`, `Grid.fire`). -/
  trace : List (Nat × Nat) := []
  /-- The positions of the frame's calls of defined functions, newest first: the label of the
  block and the position in it of each (`step`), empty at the frame's start. The release of an
  aligned collective compares, for each frame below the top, how many are at its position, the
  call it waits on (`Frame.callNo`, `Thread.decisions`, `Grid.fire`). -/
  calls : List (Nat × Nat) := []

/-- A thread: its call stack (innermost first) and the number of steps it has taken. -/
structure Thread where
  /-- Builds a thread from its call stack and step count. -/
  mk ::
  /-- The call stack, innermost first. -/
  frames : List Frame
  /-- The number of steps the thread has taken. -/
  k : Nat

/-- The result of a step. -/
inductive Step
  /-- One instruction or terminator ran. -/
  | next (t : Thread) (m : Mem)
  /-- The thread is at a call of intrinsic `i`, which involves other threads, with arguments
  `args`, declared by `fn`; the grid layer completes it. -/
  | wait (i : Intrinsic) (args : List Val) (fn : Func)
  /-- The kernel returned. -/
  | done (m : Mem)

/-- What an instruction does to its frame. -/
inductive Eff
  /-- Continue with this frame and memory. -/
  | next (f : Frame) (m : Mem)
  /-- Call the defined function `g` with arguments `args`. -/
  | call (g : Func) (args : List Val)
  /-- Stop at the collective intrinsic `i`, declared by `fn`. -/
  | wait (i : Intrinsic) (args : List Val) (fn : Func)

/-- Register `r` (if any) set to `v` (if any), with `fmul contract` operands `prod`. -/
def Frame.set (f : Frame) (r : Option Nat) (v : Option Val) (prod : Option (Val × Val)) :
    Frame :=
  match r, v with
  | some r, some v =>
    { f with regs := fun s => if s = r then some v else f.regs s,
             prods := fun s => if s = r then prod else f.prods s }
  | _, _ => f

/-- Block `b` made live with undefined bytes, or dead (if it exists). -/
def Mem.setLive (m : Mem) (b : Nat) (live : Bool) : Mem :=
  match m.blocks b with
  | some blk => m.set b { blk with live, bytes := if live then fun _ => .undef else blk.bytes }
  | none => m

/-- A value `v` of type `t` under the attributes `attrs` of its parameter (with those at the
call) or return value, in memory `m` (LangRef, "Parameter Attributes"): an integer outside a
`range` is poison (element by element in a vector), `poison` and `undef` included under the empty
range `0, 0`, which holds no value (LangRef, `range`: "The empty range is represented using 0,0",
and "If the value is not in the specified range, it is converted to poison"; `undef` under another
range stays `undef`), and so is a pointer whose address in its space
is zero with `nonnull` or not a multiple of `n` with `align n` (element by element in a vector
of pointers); a value that is not `defined` with `noundef` is undefined behavior. Unsupported
(the LLVM verifier refuses them), whatever the value, `poison` and `undef` included: a `range`
whose type is not `t`, an integer, nor the element type of `t`, a vector of integers (such as a
`range` on a `float` parameter: LangRef, "range", "an integer or vector of integers ... the same
type"), a `range` whose bounds `Attr.rangeOk` refuses at its width (the importer's test: a bound
that is no constant of its type, or bounds that are one word of its width other than `0, 0`, such
as `range(i8 -128, 128)`), and `nonnull` or `align` on a type that is neither a pointer nor a
vector of pointers; and a `range` on a word of another width than its type, or on a value that is
neither a word, `poison` nor `undef`. -/
def withAttrs (l : Layout) (m : Mem) (t : Ty) (attrs : List Attr) (v : Val) :
    Except Fault Val := do
  let lane (t : Ty) (v : Val) : Except Fault Val := attrs.foldlM (init := v) fun v a =>
    match a, t, v with
    | .range (.int w) lo hi, .int w₀, .bits w' b =>
      if w ≠ w' ∨ w₀ ≠ w then throw (.unsupported "range attribute of another width than its value")
      else if !Attr.rangeOk w lo hi then throw (.unsupported "range attribute whose bounds \
        are not two constants of its type that differ as words of its width or are both 0")
      else pure (if (b.toNat - lo) % (2 ^ w : Int) < (hi - lo) % (2 ^ w : Int) then v else .poison)
    | .range (.int w) lo hi, .int w₀, .poison | .range (.int w) lo hi, .int w₀, .undef
    | .range (.int w) lo hi, .vec _ (.int w₀), .poison
    | .range (.int w) lo hi, .vec _ (.int w₀), .undef =>
      if w₀ ≠ w then throw (.unsupported "range attribute of another width than its value")
      else if !Attr.rangeOk w lo hi then throw (.unsupported "range attribute whose bounds \
        are not two constants of its type that differ as words of its width or are both 0")
      else pure (if (hi - lo) % (2 ^ w : Int) = 0 then .poison else v)
    | .range .., _, _ => throw (.unsupported "range attribute on a non-integer")
    | .flag "nonnull", .ptr s, .ptr p => do pure (if (← m.addr l s p) = 0 then .poison else v)
    | .int "align" n, .ptr s, .ptr p => do pure (if (← m.addr l s p) % n = 0 then v else .poison)
    | .flag "nonnull", .ptr _, .poison | .flag "nonnull", .ptr _, .undef
    | .flag "nonnull", .vec _ (.ptr _), .poison | .flag "nonnull", .vec _ (.ptr _), .undef
    | .int "align" _, .ptr _, .poison | .int "align" _, .ptr _, .undef
    | .int "align" _, .vec _ (.ptr _), .poison | .int "align" _, .vec _ (.ptr _), .undef => pure v
    | .flag "nonnull", _, _ | .int "align" _, _, _ =>
      throw (.unsupported "nonnull or align on a non-pointer")
    | _, _, _ => pure v
  let v ← match t, v with
    | .vec _ te, .vec xs => .vec <$> xs.mapM (lane te)
    | t, v => lane t v
  if attrs.contains (.flag "noundef") && !v.defined then throw (.ub "noundef value not defined")
  return v

/-- The name of an attribute. -/
def _root_.MojoProof.LLVM.Attr.name : Attr → String
  | .flag n | .int n _ | .ty n _ | .args n _ | .str n _ => n
  | .range .. => "range"

/-- The access, as (reads, writes), that LangRef's `memory(xs)` allows to the location kind
`loc` (`argmem`, `inaccessiblemem`, `errnomem`, `target_mem0`, `target_mem1`; `none` for the
others): that of the item naming `loc`, else that of the default item, else no access
(LangRef, "Function Attributes", `memory(...)`). Another location kind or access kind, in any
item (also in one that does not name `loc`), is unsupported. -/
def memAccess (xs : List (List String)) (loc : Option String) : Except Fault (Bool × Bool) := do
  let kind : String → Except Fault (Bool × Bool)
    | "none" => pure (false, false) | "read" => pure (true, false)
    | "write" => pure (false, true) | "readwrite" => pure (true, true)
    | k => throw (.unsupported s!"memory access kind {k}")
  let locs := ["argmem", "inaccessiblemem", "errnomem", "target_mem0", "target_mem1"]
  let mut named := none
  let mut dflt := (false, false)
  for x in xs do
    match x with
    | [k] => dflt ← kind k
    | [l, k] =>
      unless locs.contains l do throw (.unsupported s!"memory location kind {l}")
      let a ← kind k
      if some l = loc then named := some a
    | _ => throw (.unsupported "memory attribute item")
  return named.getD dflt

/-- The string function attributes the semantics admits. `"target-cpu"`, `"target-features"` and
`"tune-cpu"` name the target the code generator compiles for and tunes to; they do not change the
meaning of the IR (LangRef, "Function Attributes"), but they decide which PTX instructions the
module may use, so the check reads two of them (`Func.targetBad`; each at most once in a
function, `Func.dupKey`): `"target-cpu"`, the module's target (`Module.cpu`, `smTarget`: a
processor of the pinned NVPTX backend at `sm_30` or above), and of `"target-features"` its
`+ptxNN` items, the module's PTX ISA version (`Module.ptxBound`; a `+ptx` item that names no
feature of the pinned backend, `nvptxPtx`, is refused), its `+sm_` items, which must name the
module's target, and its negative `-ptx` and `-sm_` items, which are refused; its other items and
`"tune-cpu"` are not read. `"nvvm.maxntid"` and `"nvvm.reqntid"` limit the launch, which
`Func.checkLaunch` checks at the launch (with the module's `!nvvm.annotations`); the start of
every defined function, and so every launch (`Grid.start` checks its kernel), refuses a module
with a kernel that has either twice, or one with the other or with an `!nvvm.annotations` key of
the other (`Module.limitsBad`, from `Module.mdBad`); the start of an intrinsic declaration, at
its call, does not run the module's checks. Every other string attribute is unsupported: some
change the meaning of the code (such as `"denormal-fp-math"`), and the semantics reads none of
them. -/
def strAttrs : List String :=
  ["target-cpu", "target-features", "tune-cpu", "nvvm.maxntid", "nvvm.reqntid"]

/-- Register `r` of function `fn` is an `alloca`'s result: an `alloca` of `fn` defines it, and
no other statement and no parameter does. Its value in a frame of `fn` is then the pointer at
offset 0 of the block that `alloca` last allocated in the frame (`exec`). -/
def _root_.MojoProof.LLVM.Func.allocaReg (fn : Func) (r : Nat) : Bool :=
  !(fn.params.any (·.name == some r)) &&
    fn.blocks.toList.any (·.stmts.toList.any fun st =>
      st.res == some r && st.inst matches .alloca ..) &&
    fn.blocks.toList.all (·.stmts.toList.all fun st =>
      st.res != some r || st.inst matches .alloca ..)

/-- The written argument `a` of a lifetime marker (`@llvm.lifetime.start.p0`,
`@llvm.lifetime.end.p0`) is one LangRef admits, where `isAlloca` says which registers hold an
`alloca`'s result: its type is `ptr`, address space 0, the type of the `.p0` declarations' one
parameter ("'call' Instruction", Semantics: the signature of a call of an intrinsic must match it),
and its value is poison or a register `isAlloca` admits ("'llvm.lifetime.start' Intrinsic",
Arguments). `Func.lifetimeOk` takes `Func.allocaReg`; the block checker's marker
(`SState.lifeAt`, MojoProof/Sym/Checker.lean) takes every register, since the markers of the
function it runs passed `Func.lifetimeOk` and `intrinsic` faults on a block the thread does not
own. -/
def lifetimeArg (isAlloca : Nat → Bool) : TValue → Bool
  | .mk (.ptr 0) .poison => true
  | .mk (.ptr 0) (.loc r) => isAlloca r
  | _ => false

/-- The operands of the lifetime markers of function `fn` are ones LangRef admits
("llvm.lifetime.start", Arguments: "either a poison value or an SSA variable whose defining
instruction is alloca or a call of the llvm.structured.alloca intrinsics. Otherwise, the IR is
considered ill-formed"): every call of `@llvm.lifetime.start.p0` or `@llvm.lifetime.end.p0` (the
names of `Intrinsic.lifetime`, by which `Module.check` finds them) has one argument, written at
type `ptr` and poison or a register `Func.allocaReg` admits (`lifetimeArg`). So a marker never
takes a pointer into a block at another offset (a `getelementptr` of the `alloca`), nor a
pointer a callee returned, nor an operand of another type. -/
def _root_.MojoProof.LLVM.Func.lifetimeOk (fn : Func) : Bool :=
  fn.blocks.toList.all (·.stmts.toList.all fun st => match st.inst with
    | .call _ _ (.fn g) args =>
      !(g == "llvm.lifetime.start.p0" || g == "llvm.lifetime.end.p0") ||
        match args with
        | [(a, _)] => lifetimeArg fn.allocaReg a
        | _ => false
    | _ => true)

/-- The targets of the `.target` directive, PTX ISA 9.5 section 11.1.2 (Syntax: "sm_120a, sm_120f,
sm_120, sm_121a, sm_121f, sm_121, sm_110a, sm_110f, sm_110, sm_100a, sm_100f, sm_100, sm_101a,
sm_101f, sm_101, sm_103a, sm_103f, sm_103, sm_107a, sm_107f, sm_107, sm_90a, sm_90, sm_80, sm_86,
sm_87, sm_88, sm_89, sm_70, sm_72, sm_75, sm_60, sm_61, sm_62, sm_50, sm_52, sm_53, sm_30, sm_32,
sm_35, sm_37, sm_20, sm_10, sm_11, sm_12, sm_13"), each with the PTX ISA version that introduced
it (the section's PTX ISA Notes, "Target string sm_90 introduced in PTX ISA version 7.8", ...,
"Target string sm_90a introduced in PTX ISA version 8.0", ten times the version as a `+ptxNN`
feature writes it), as triples `(NN, v, sfx)`: `sm_NN` is a target introduced in version `v`, and
`sm_NN` followed by letter `c` is one introduced in version `w` for each `(c, w)` of `sfx`. The
suffix `a` marks the "architecture-specific features that are supported on the specified
architecture only" and `f` the "family-specific features that are supported only within the same
architecture family" (Table 70: the families sm_10x, sm_100f, sm_103f and sm_107f; sm_11x, sm_110f
and sm_101f; sm_12x, sm_120f and sm_121f). Not read: the section's sentence "Targets of the form
compute_xx are also accepted as synonyms for sm_xx targets" (this library recognizes the `sm_`
names only), and the notes' "(Renamed to sm_110)" of sm_101, sm_101f and sm_101a (the list still
has them; no PTX ISA version from which they are refused is read). -/
def ptxTargets : List (Nat × Nat × List (Char × Nat)) :=
  [(120, 87, [('a', 87), ('f', 88)]), (121, 88, [('a', 88), ('f', 88)]),
    (110, 90, [('a', 90), ('f', 90)]), (100, 86, [('a', 86), ('f', 88)]),
    (101, 86, [('a', 86), ('f', 88)]), (103, 88, [('a', 88), ('f', 88)]),
    (107, 94, [('a', 94), ('f', 94)]), (90, 78, [('a', 80)]), (80, 70, []), (86, 71, []),
    (87, 74, []), (88, 90, []), (89, 78, []), (70, 60, []), (72, 61, []), (75, 63, []),
    (60, 50, []), (61, 50, []), (62, 50, []), (50, 40, []), (52, 41, []), (53, 42, []),
    (30, 30, []), (32, 40, []), (35, 31, []), (37, 41, []), (20, 20, []), (10, 10, []),
    (11, 10, []), (12, 12, []), (13, 12, [])]

/-- The number written by the decimal digits `ds`: `none` when `ds` is empty, has a character
that is no digit, or starts with `0` and is longer than one digit. -/
def decimal? (ds : List Char) : Option Nat :=
  match ds with
  | d :: ds' =>
    if (d ≠ '0' ∨ ds' = []) ∧ ds.all fun c => '0' ≤ c ∧ c ≤ '9' then
      some (ds.foldl (fun n c => 10 * n + (c.toNat - '0'.toNat)) 0)
    else none
  | [] => none

/-- **The pinned NVPTX backend's PTX ISA version features**, as `NN` (ten times the version, as a
`+ptxNN` item writes it): the 36 features `ptxNN` ("Use PTX version NN") of the NVPTX backend of the
one compiler whose output this library reads, Mojo 1.3.0.dev2026112705, read from the feature
table of that compiler's LLVM library (its bytes, not its code): versions 3.2, 4.0 to 4.3, 5.0, 6.0
to 6.5, 7.0 to 7.8, 8.0 to 8.8 and 9.0 to 9.5. The list is that binary's, not checked against
LLVM's sources; PTX ISA 9.5's release history (section 13, Table 73) has more versions (1.0 to
3.1), which this backend has no feature for. A module from another compiler is read at this list
too: a `+ptx` item outside it is refused (`Func.targetBad`), this library's restriction to the one
compiler whose output it reads. -/
def nvptxPtx : List Nat :=
  [32, 40, 41, 42, 43, 50, 60, 61, 62, 63, 64, 65, 70, 71, 72, 73, 74, 75, 76, 77, 78, 80, 81, 82,
    83, 84, 85, 86, 87, 88, 90, 91, 92, 93, 94, 95]

/-- **The pinned NVPTX backend's processors**, as pairs `(NN, sfx)`: `sm_NN` is a processor, and so
is `sm_NN` followed by each letter of `sfx`. These are the 43 processor names of the NVPTX backend
of Mojo 1.3.0.dev2026112705, read with `nvptxPtx` from the same LLVM library's processor table:
`sm_20`, `sm_21`, `sm_30` to `sm_37`, `sm_50` to `sm_53`, `sm_60` to `sm_62`, `sm_70`, `sm_72`,
`sm_75`, `sm_80`, `sm_86` to `sm_89`, `sm_90` and `sm_90a`, and `sm_100`, `sm_101`, `sm_103`,
`sm_107`, `sm_110`, `sm_120` and `sm_121`, each also with `a` and `f`. Not checked against LLVM's
sources; a `"target-cpu"` outside the list is refused (`Func.targetBad`), whatever another compiler
accepts. -/
def nvptxCpus : List (Nat × List Char) :=
  [(20, []), (21, []), (30, []), (32, []), (35, []), (37, []), (50, []), (52, []), (53, []),
    (60, []), (61, []), (62, []), (70, []), (72, []), (75, []), (80, []), (86, []), (87, []),
    (88, []), (89, []), (90, ['a']), (100, ['a', 'f']), (101, ['a', 'f']), (103, ['a', 'f']),
    (107, ['a', 'f']), (110, ['a', 'f']), (120, ['a', 'f']), (121, ['a', 'f'])]

/-- The PTX ISA version the characters `ds` after `+ptx` in a `"target-features"` item name, as
`NN`: the number they write (`decimal?`) when the pinned backend has the feature `ptxNN`
(`nvptxPtx`); `none` for every other `ds` (`999`, `08`, `13`, `30`, `8x`, the empty list). -/
def ptxVersion? (ds : List Char) : Option Nat :=
  (decimal? ds).filter (nvptxPtx.contains ·)

/-- The number and the suffix a `"target-cpu"` value writes: `(NN, c)` for `sm_NN` followed by the
letter `c`, `a` or `f`, and `(NN, none)` for `sm_NN`, with `NN` decimal and no leading zero
(`decimal?`); `none` for every other value (`sm_80x`, `compute_80`, `sm_`, the empty string). It
reads `List Char`, which the kernel evaluates. -/
def smName? (v : String) : Option (Nat × Option Char) :=
  match v.toList with
  | 's' :: 'm' :: '_' :: cs =>
    let (ds, sfx) := match cs.getLast? with
      | some 'a' => (cs.dropLast, some 'a')
      | some 'f' => (cs.dropLast, some 'f')
      | _ => (cs, none)
    (decimal? ds).map (·, sfx)
  | _ => none

/-- The PTX target a `"target-cpu"` value names, with the PTX ISA version that introduced it
(`ptxTargets`): `(NN, v)` for `sm_NN`, `sm_NNa` or `sm_NNf` (`smName?`) exactly as the list writes
it (a suffix only where the list has it); `none` for every other value (`sm_999`, `sm_80x`,
`sm_90f`, `sm_21`, `compute_80`, the empty string). -/
def ptxTarget? (v : String) : Option (Nat × Nat) :=
  (smName? v).bind fun (n, sfx) => (ptxTargets.find? (·.1 == n)).bind fun (_, w, s) =>
    match sfx with
    | none => some (n, w)
    | some c => (s.lookup c).map (n, ·)

/-- A `"target-cpu"` value names a processor of the pinned NVPTX backend (`nvptxCpus`, `smName?`):
`sm_10` to `sm_13`, `sm_90f` and `sm_999` do not. -/
def nvptxCpu (v : String) : Bool :=
  (smName? v).any fun (n, sfx) => nvptxCpus.any fun (m, s) => m == n && sfx.all s.contains

/-- The target a `"target-cpu"` value names, with the PTX ISA version that introduced it, when
this library reads it: `ptxTarget?`'s `(NN, v)` when the value is also a processor of the pinned
backend (`nvptxCpu`) and `NN` is at least 30; `none` for every other value (`Func.targetBad` says
which of the three it fails). The floor `sm_30` is this library's restriction: below it PTX ISA
9.5's limits on the launch are below `Launch.Valid`'s (section 10.2, "%ntid": "sm_1x 512 512 64";
section 10.7, "%nctaid": "sm_1x, sm_20 65535 65535 65535"). -/
def smTarget (v : String) : Option (Nat × Nat) :=
  (ptxTarget? v).filter fun (n, _) => nvptxCpu v && 30 ≤ n

/-- The number `NN` of the target a `"target-cpu"` value names (`smTarget`). A requirement "sm_NN
or higher" of a Target ISA Note is met by every target whose number is at least `NN`, whatever its
suffix: section 11.1.2 says that "each generation adds new features and retains all features of
previous generations" (the onion layer model), and the `a` and `f` targets add their features to
the target of their number ("sm_100f Adds support for sm_100f family specific features", "sm_100a
Adds support for sm_100a architecture-specific features"); what they do not have is the onion
model's forward compatibility ("PTX code generated for such targets cannot be run on later
generation devices"), which no check here needs. -/
def smVersion (v : String) : Option Nat := (smTarget v).map (·.1)

/-- The least target number of tensor-core `mma` `v` at the rows of `Mma.table` and its least PTX
ISA version, from PTX ISA 9.5 section 9.7.16.5.14. Target ISA Notes: ".f16 floating point type mma
operation with .m16n8k8 shape requires sm_75 or higher", "with .m16n8k16 shape requires sm_80 or
higher"; ".bf16 alternate floating point type mma operation with .m16n8k8 and .m16n8k16 shapes
requires sm_80 or higher"; ".tf32 ... with .m16n8k4 and .m16n8k8 shapes requires sm_80 or
higher"; ".f64 floating point type mma operation with .m8n8k4 shape requires sm_80 or higher",
"with .m16n8k4, .m16n8k8, and .m16n8k16 shapes require sm_90 or higher". PTX ISA Notes: ".f16 ...
with .m16n8k8 shape introduced in PTX ISA version 6.5", ".f16 ... with .m16n8k16 shape introduced
in PTX ISA version 7.0", ".bf16 ... with .m16n8k8 and .m16n8k16 shapes", ".tf32 ... with .m16n8k4
and .m16n8k8 shapes" and ".f64 ... with .m8n8k4 shape introduced in PTX ISA version 7.0", ".f64
... with .m16n8k4, .m16n8k8, and .m16n8k16 shapes introduced in PTX ISA version 7.8". (An `f16`
shape outside the table gives sm_70 and 6.4, the section's "Requires sm_70 or higher" and
"Introduced in PTX ISA version 6.4".) No row requires an `a` or `f` target. -/
def _root_.MojoProof.LLVM.Mma.minTarget (v : Mma) : Req :=
  let r (sm ptx : Nat) : Req := { sm, ptx, sec := "9.7.16.5.14" }
  match v.ab with
  | .f16 => if v.k = 8 then r 75 65 else if v.k = 16 then r 80 70 else r 70 64
  | .bf16 | .tf32 => r 80 70
  | .f64 => if v.m = 16 then r 90 78 else r 80 70

/-- What `redux.sync` of operation `o` requires (PTX ISA 9.5 section 9.7.15.13, Target ISA Notes and
PTX ISA Notes, quoted at `Intrinsic.minTarget`): sm_80 and PTX ISA 7.0 for the integer forms; for
the binary32 forms one of the targets `sm_100a`, from PTX ISA 8.6, and from 8.8 the targets that
have sm_100f's family-specific features. ".f32 type requires sm_100a and is supported on sm_100f
from PTX ISA version 8.8"; section 11.1.2 says which targets have an `f` target's features:
"Family-specific features can be used with f-targets as well as a-targets of later generation
devices in the same family", and its Table 70 puts sm_100f, sm_103f and sm_107f in the sm_10x
family. So the targets from 8.8 are `sm_100f`, `sm_103f`, `sm_107f`, `sm_103a` and `sm_107a`
(a module's version bound, `Module.ptxBound`, is at least the version that introduced its
target, `ptxTargets`: 8.8 for sm_103f and sm_103a, 9.4 for sm_107f and sm_107a).
Table 70's "future targets in sm_10x family" are not in the list, which has only the targets
`ptxTargets` reads. -/
def _root_.MojoProof.LLVM.Redux.minTarget : Redux → Req
  | .fminmax .. =>
    { sm := 100, ptx := 86, sec := "9.7.15.13",
      only := [("sm_100a", 86), ("sm_100f", 88), ("sm_103f", 88), ("sm_107f", 88),
        ("sm_103a", 88), ("sm_107a", 88)] }
  | _ => { sm := 80, ptx := 70, sec := "9.7.15.13" }

/-- The PTX ISA 9.5 section of a cluster register (sections 10.12 to 10.17, `%clusterid` to
`%cluster_nctarank`); `none` for `%tid`, `%ntid`, `%ctaid` and `%nctaid`, which every PTX ISA
version has. -/
def _root_.MojoProof.LLVM.SReg.clusterSec : SReg → Option String
  | .tid | .ntid | .ctaid | .nctaid => none
  | .clusterid => some "10.12"
  | .nclusterid => some "10.13"
  | .clusterCtaid => some "10.14"
  | .clusterNctaid => some "10.15"
  | .ctarank => some "10.16"
  | .nctarank => some "10.17"

/-- The reason this library requires sm_70 of the barrier and the shuffles (`Req.why`). -/
def convergenceNote (sec : String) : String :=
  s!"PTX ISA 9.5 section {sec}'s Note requires the threads at .target sm_6x or below to execute \
    it in convergence, which this semantics does not model"

/-- The reason this library takes PTX ISA 7.8 for an mbarrier instruction on `.shared` (`Req.ptxWhy`):
its section's notes give 7.0 for `.shared` and 7.8 for `.shared::cta`. -/
def ctaNote : String :=
  "the higher of the versions of the spellings the section lists (.shared 7.0, its ::cta \
    sub-qualifier 7.8), since the spelling the code generator prints for the intrinsic is not \
    checked"

/-- **The table of minimums**: for each supported intrinsic, what its PTX instruction requires of
the module (`Req`), from the PTX ISA 9.5 section whose Target ISA Notes and PTX ISA Notes state it;
`none` when the instruction is supported on every target or the intrinsic is no NVVM one. The row
is that of the instruction form the intrinsic's name names. Rows, as the notes have them:
* `barrier.cta.sync.aligned.all` (the `barrier{.cta}` form): section 9.7.15.1, "barrier{.cta}
  instruction requires sm_30 or higher"; "bar.sync without a thread count introduced in PTX ISA
  version 1.0", "barrier instruction introduced in PTX ISA version 6.0", ".cta qualifier
  introduced in PTX ISA version 7.8". Which of these spellings the code generator prints for the
  intrinsic is not checked here, so the row takes the highest version, 7.8: this library's choice
  (`Req.ptxWhy`), not a minimum PTX states;
* `shfl.sync.<m>.i32`: section 9.7.10.6, "Requires sm_30 or higher", "Introduced in PTX ISA
  version 6.0";
* `redux.sync` (`Intrinsic.redux`, `Redux.minTarget`): section 9.7.15.13, "Requires sm_80 or
  higher" and "Introduced in PTX ISA version 7.0" for the integer forms; for the binary32 forms
  ".f32 type requires sm_100a and is supported on sm_100f from PTX ISA version 8.8" and "Support
  for .f32 type is introduced in PTX ISA version 8.6", with the same targets and versions for
  `.abs` and `.NaN` ("Qualifiers .abs and .NaN require sm_100a and are supported on sm_100f or
  higher in the same family from PTX ISA version 8.8"; "Support for .abs and .NaN qualifiers is
  introduced in PTX ISA version 8.6"): the row's `only` targets are `sm_100a` from 8.6 and, from
  8.8, the targets section 11.1.2 gives sm_100f's family-specific features, `sm_100f`, `sm_103f`,
  `sm_107f`, `sm_103a` and `sm_107a` (`Redux.minTarget`);
* `bar.warp.sync`: section 9.7.15.2, and `vote.sync`: section 9.7.15.10, each "Requires sm_30 or
  higher" and "Introduced in PTX ISA version 6.0";
* `cp.async.commit.group`: section 9.7.10.28.3.2, and `cp.async.wait.group` and
  `cp.async.wait.all`: section 9.7.10.28.3.3, each "Requires sm_80 or higher" and "Introduced in
  PTX ISA version 7.0";
* `ldmatrix.sync.aligned.m8n8.x4[.trans].b16`: section 9.7.16.5.15, "Requires sm_75 or higher",
  "Introduced in PTX ISA version 6.5" (the `.m16n16` and `.m8n16` shapes, which need an `a` or `f`
  target and version 8.6, are not recognized);
* `mma`: section 9.7.16.5.14, by shape and type (`Mma.minTarget`);
* `griddepcontrol.wait` and `griddepcontrol.launch_dependents`: section 9.7.15.14, "Requires
  sm_90 or higher", "Introduced in PTX ISA version 7.8";
* `prefetch.tensormap`: section 9.7.10.16, "Support for the .tensormap qualifier requires sm_90 or
  higher", "Support for the .tensormap qualifier is introduced in PTX ISA version 8.0";
* `mbarrier.init`: section 9.7.15.16.12, "Requires sm_80 or higher", "Introduced in PTX ISA
  version 7.0", "Support for sub-qualifier ::cta on .shared introduced in PTX ISA version 7.8";
  whether the code generator prints `.shared` or `.shared::cta` is not checked, so the row takes
  7.8, this library's choice (`Req.ptxWhy`); the layout operand 0 is read as the default
  `.layout::v0`, written with no `.layout` qualifier ("If not specified explicitly, a .layout::v0
  mbarrier is initialized"; docs/TRUST.md, T27), so the qualifier's sm_90 and 9.3 are not
  required;
* `mbarrier.arrive.shared`: section 9.7.15.16.16, "Requires sm_80 or higher", "Introduced in PTX
  ISA version 7.0", `::cta` 7.8, the row 7.8 as for `mbarrier.init`;
  `mbarrier.arrive.expect_tx.release.cta.shared::cta`: the same section, "Qualifier .expect_tx
  requires sm_90 or higher", "Support for qualifier .expect_tx is introduced in PTX ISA version
  8.0", "Support for .scope and .sem qualifiers introduced in PTX ISA version 8.0";
* `cp.async.mbarrier.arrive{.noinc}.shared`: section 9.7.15.16.18, "Requires sm_80 or higher",
  "Introduced in PTX ISA version 7.0", `::cta` 7.8, the row 7.8 as for `mbarrier.init`;
* `fence.mbarrier_init.release.cluster`: section 9.7.15.4, ".op_restrict qualifier requires sm_90
  or higher", ".op_restrict qualifier introduced in PTX ISA version 8.0" (the section's 8.6 for
  ".acquire and .release qualifiers for fence instruction" is of the `fence{.sem}.scope` form:
  `fence.op_restrict.release.cluster` is the one spelling of `.mbarrier_init`, listed since 8.0);
* the cluster registers `%clusterid`, `%nclusterid`, `%cluster_ctaid`, `%cluster_nctaid`,
  `%cluster_ctarank` and `%cluster_nctarank`: sections 10.12 to 10.17 (`SReg.clusterSec`), each
  "Requires sm_90 or higher" and "Introduced in PTX ISA version 7.8";
* the version-only rows (`sm` 0: "Supported on all target architectures", met by every target and
  by an unknown one, so only the module's PTX ISA version bound decides them): `%laneid`, section
  10.3, "Introduced in PTX ISA version 1.3"; `rsqrt.approx.ftz.f32`, section 9.7.3.16, "rsqrt.f32
  and rsqrt.f64 were introduced in PTX ISA version 1.0. Explicit modifiers .approx and .ftz were
  introduced in PTX ISA version 1.4", and "For PTX ISA versions 1.0 through 1.3, rsqrt.f32
  defaults to rsqrt.approx.ftz.f32": which spelling the code generator prints is not checked, so the
  row takes the explicit one's 1.4, this library's choice (`Req.ptxWhy`); `rcp.approx.ftz.f32`,
  section 9.7.3.13, "rcp.approx.f32 supported on all target architectures", "rcp.f32 and rcp.f64
  introduced in PTX ISA version 1.0. rcp.rn.f64 and explicit modifiers .approx and .ftz were
  introduced in PTX ISA version 1.4", "For PTX ISA versions 1.0 through 1.3, rcp.f32 defaults to
  rcp.approx.ftz.f32": the same choice, 1.4; and the approximate functions (`Approx.sec`):
  `ex2.approx.ftz.f32`, section 9.7.3.21, and `lg2.approx.ftz.f32`, section 9.7.3.20, each
  "Supported on all target architectures", "introduced in PTX ISA version 1.0. Explicit modifiers
  .approx and .ftz introduced in PTX ISA version 1.4", and `sqrt.approx.ftz.f32`, section 9.7.3.15,
  "sqrt.approx.f32 supported on all target architectures", "sqrt.f32 and sqrt.f64 introduced in
  PTX ISA version 1.0. sqrt.rn.f64 and explicit modifiers .approx and .ftz were introduced in PTX
  ISA version 1.4": the same choice, 1.4;
* the 8-bit conversions `cvt.rn.f16x2.<f>x2` and `cvt.rn.satfinite.<f>x2.f32` (E4M3 and E5M2):
  section 9.7.10.24, "cvt with .e4m3x2/.e5m2x2 requires sm89 or higher", "cvt with
  .e4m3x2/.e5m2x2 for sm_90 or higher introduced in PTX ISA version 7.8", "cvt with
  .e4m3x2/.e5m2x2 for sm_89 introduced in PTX ISA version 8.1": the row takes the higher, 8.1,
  this library's choice (`Req.ptxWhy`);
* no row, since the construct is in every PTX ISA version (introduced in 1.0, on all targets):
  `%tid`, `%ntid`, `%ctaid` and `%nctaid` (sections 10.1, 10.2, 10.6 and 10.7, "Introduced in PTX
  ISA version 1.0 with type .v4.u16. Redefined as type .v4.u32 in PTX ISA version 2.0", "Supported
  on all target architectures": the intrinsic's `i32` is the register's value, which a 1.x module,
  whose register is `.v4.u16`, reads by a `cvt` to 32 bits) and `trap` (section 9.7.21.4,
  "Introduced in PTX ISA version 1.0", "Supported on all target architectures");
* not NVVM: `smax`, `smin`, `umax`, `umin`, `maxnum`, `minnum`, the lifetime markers,
  `vector.reduce.and`, `vector.extract`, `stepvector`, `ctlz` and `cttz`, LLVM's own intrinsics,
  whose instructions the code generator chooses for the target.
The barrier, the shuffles, the warp barrier and the votes also require sm_70 (`Req.lib`), this
library's restriction, not PTX's: at `.target sm_6x` or below, the Notes of sections 9.7.15.1
("All threads in warp (except for those have exited) must execute barrier{.cta} instruction in
convergence") and 9.7.10.6 ("all threads in membermask must execute the same shfl.sync instruction
in convergence, and only threads belonging to some membermask can be active when the shfl.sync
instruction is executed. Otherwise, the behavior is undefined"), and the same Notes of sections
9.7.15.2 (`bar.warp.sync`) and 9.7.15.10 (`vote.sync`), require a convergence the semantics does not
model (`Grid.fire` releases a shuffle's, warp barrier's or vote's threads waiting at one site, PTX's
sm_70 meaning of these instructions; it releases the barrier's when they also took the same
decisions at the barrier's conditions, the `.aligned` rule of section 9.7.15.1 at every target,
`Thread.decisions`). The other warp collectives recognized require more of PTX already:
`ldmatrix` sm_75, `mma` sm_70 or higher by shape and type (`Mma.minTarget`) and `redux.sync`
sm_80. Only the binary32 rows of `redux.sync` require an `a` or `f` target (`Req.only`). -/
def _root_.MojoProof.LLVM.Intrinsic.minTarget : Intrinsic → Option Req
  | .barrier =>
    some { sm := 30, ptx := 78, sec := "9.7.15.1", lib := 70, why := convergenceNote "9.7.15.1",
           ptxWhy := "the highest of the versions of the spellings the section lists (bar.sync \
             1.0, barrier 6.0, its .cta qualifier 7.8), since the spelling the code generator \
             prints for the intrinsic is not checked" }
  | .shfl _ =>
    some { sm := 30, ptx := 60, sec := "9.7.10.6", lib := 70, why := convergenceNote "9.7.10.6" }
  | .redux o => some o.minTarget
  | .warp w =>
    let sec := if w = .sync then "9.7.15.2" else "9.7.15.10"
    some { sm := 30, ptx := 60, sec, lib := 70, why := convergenceNote sec }
  | .cpAsyncCommit => some { sm := 80, ptx := 70, sec := "9.7.10.28.3.2" }
  | .cpAsyncWait _ => some { sm := 80, ptx := 70, sec := "9.7.10.28.3.3" }
  | .ldmatrix _ => some { sm := 75, ptx := 65, sec := "9.7.16.5.15" }
  | .mma v => some v.minTarget
  | .griddepWait | .griddepLaunch => some { sm := 90, ptx := 78, sec := "9.7.15.14" }
  | .prefetchTensormap => some { sm := 90, ptx := 80, sec := "9.7.10.16" }
  | .mbarrier .init => some { sm := 80, ptx := 78, sec := "9.7.15.16.12", ptxWhy := ctaNote }
  | .mbarrier .arrive => some { sm := 80, ptx := 78, sec := "9.7.15.16.16", ptxWhy := ctaNote }
  | .mbarrier .arriveExpectTx => some { sm := 90, ptx := 80, sec := "9.7.15.16.16" }
  | .mbarrier .cpArrive | .mbarrier .cpArriveNoinc =>
    some { sm := 80, ptx := 78, sec := "9.7.15.16.18", ptxWhy := ctaNote }
  | .mbarrier .fenceInit => some { sm := 90, ptx := 80, sec := "9.7.15.4" }
  | .laneid => some { sm := 0, ptx := 13, sec := "10.3" }
  | .rsqrtApprox => some { sm := 0, ptx := 14, sec := "9.7.3.16", ptxWhy := "the version of the \
      explicit .approx.ftz spelling, since rsqrt.f32 means rsqrt.approx.ftz.f32 in versions 1.0 \
      to 1.3 and the spelling the code generator prints is not checked" }
  | .rcpApprox => some { sm := 0, ptx := 14, sec := "9.7.3.13", ptxWhy := "the version of the \
      explicit .approx and .ftz modifiers, since rcp.f32 means rcp.approx.ftz.f32 in versions 1.0 \
      to 1.3 and the spelling the code generator prints is not checked" }
  | .approx f => some { sm := 0, ptx := 14, sec := f.sec, ptxWhy := "the version of the explicit \
      .approx and .ftz modifiers, since the unmodified spelling means the .approx.ftz form in \
      versions 1.0 to 1.3 and the spelling the code generator prints is not checked" }
  | .f8x2ToF16x2 _ | .ffToF8x2 _ => some { sm := 89, ptx := 81, sec := "9.7.10.24", ptxWhy := "the \
      higher of the two versions the notes give for cvt with .e4m3x2/.e5m2x2 (7.8 for sm_90 or \
      higher, 8.1 for sm_89), since a row has one version for every target" }
  | .sreg r _ => r.clusterSec.map fun sec => { sm := 90, ptx := 78, sec }
  | .trap => none
  | .minmax .. | .fminmax .. | .lifetime _ | .reduceAnd _ | .extract .. | .stepvector _
  | .countZeros .. => none

/-- The members of `Intrinsic.minTarget`'s domain, the intrinsics that have a minimum:
the barrier, the four shuffles, the warp barrier and the four votes, the three `cp.async` group
calls (commit, `wait.group` and `wait.all`), the two `ldmatrix`, the two grid dependency calls,
`prefetch.tensormap`, the six members of the mbarrier family, `%laneid`, `rsqrt.approx.ftz.f32`,
`rcp.approx.ftz.f32`, the three approximate functions (`Approx.all`), the four 8-bit conversions,
each `mma` of `Mma.table`, each `redux.sync` of `Redux.all`, and the cluster registers at the dimensions the importer reads (`candidates`: `x`,
`y` and `z`, and `x` alone for the scalar ones). `Func.targetBad` finds a
declaration's member here by its LLVM name (`Intrinsic.name`), a comparison of strings that the
kernel evaluates (the signature comparison of `Intrinsic.ofDecl` is not one it can), so a kernel
theorem's check of its target is decided with the rest of `Func.check`. A declaration of one of
these names with another signature is refused at its call, as a declaration of no intrinsic. -/
def _root_.MojoProof.LLVM.Intrinsic.gated : List Intrinsic :=
  [.barrier, .shfl .bfly, .shfl .idx, .shfl .up, .shfl .down, .warp .sync, .warp .all, .warp .any,
    .warp .uni, .warp .ballot, .cpAsyncCommit, .cpAsyncWait false, .cpAsyncWait true,
    .ldmatrix false, .ldmatrix true, .griddepWait, .griddepLaunch, .prefetchTensormap, .laneid,
    .rsqrtApprox, .rcpApprox] ++ Approx.all.map .approx ++
    [F8.e4m3, .e5m2].flatMap (fun f => [.f8x2ToF16x2 f, .ffToF8x2 f]) ++
    [Mbar.init, .arrive, .arriveExpectTx, .cpArrive, .cpArriveNoinc, .fenceInit].map .mbarrier ++
    Mma.table.map .mma ++ Redux.all.map .redux ++
    ([SReg.clusterid, .nclusterid, .clusterCtaid, .clusterNctaid].flatMap fun r =>
      [Dim.x, .y, .z].map (.sreg r)) ++ [.sreg .ctarank .x, .sreg .nctarank .x]

/-- The first call in function `fn`, in any block, whose callee (a function's name or inline
assembly) `bad` gives a value, with that value (`Func.targetBad` gives the intrinsic declarations
and the inline-assembly forms whose row the module does not meet, each with its name and row). -/
def _root_.MojoProof.LLVM.Func.gatedCall (fn : Func) (bad : Callee → Option (String × Req)) :
    Option (String × Req) :=
  fn.blocks.toList.findSome? (·.stmts.toList.findSome? fun st => match st.inst with
    | .call _ _ c _ => bad c
    | _ => none)

/-- Why a direct call among the statements of function `fn`, reachable or not, does not match the
first function of module `md` of its callee's name (the one the interpreter's call runs): its
written result and argument types are not that function's signature (`Func.callTypeBad`), it
passes no constant at a position where that function takes one (`Func.immAt`, of the positions
`Func.immPos`), or its arguments' attributes are ones that function refuses (`Func.callBad`: the
ABI attributes compared both ways, the signature rules at a call site), the first such call's
reason; or `md` has no function of the callee's name (the importer's rule: every called function
is defined in the module or a declaration of it, `Module.check`). The importer refuses each such
call by the same definitions (`callTypeBad`, `immAt`, `callBad`, in `Module.check`); the start of
a function runs this check (`Func.check`) before the function's first statement, so every direct
call the function writes, reachable or not, names a function of `md` and is of its signature,
with one argument per parameter and a constant at each immediate position. -/
def _root_.MojoProof.LLVM.Func.callsBad (md : Module) (fn : Func) : Option String :=
  fn.blocks.toList.findSome? (·.stmts.toList.findSome? fun st => match st.inst with
    | .call _ ret (.fn g) args => match md.funcs.find? (·.name == g) with
      | none => some s!"a call of @{Printer.name g}, which the module neither defines nor declares"
      | some d => (d.callTypeBad ret args).orElse fun _ => ((d.immAt args).map fun j =>
          s!"a call of @{Printer.name g} whose argument {j} (from 0) is not a constant, where \
            @{Printer.name g} takes one there (Func.immPos)").orElse fun _ =>
          (d.callBad ret args).map (s!"a call that {·}")
    | _ => none)

/-- The `"target-cpu"` string attribute of function `fn`, if it has one, its attributes read in
the attribute groups' map `gm` (`Func.attrsIn`; at its module's `Module.groupMap`, `Func.attrs`). -/
def _root_.MojoProof.LLVM.Func.cpu (gm : Std.TreeMap Nat (List Attr)) (fn : Func) :
    Option String :=
  (fn.attrsIn gm).findSome? fun | .str "target-cpu" v => some v | _ => none

/-- The items of a `"target-features"` value: its characters split at each comma. -/
def featItems : List Char → List (List Char)
  | [] => [[]]
  | c :: cs => match featItems cs with
    | w :: ws => if c = ',' then [] :: w :: ws else (c :: w) :: ws
    | [] => [[c]]

/-- The items of the `"target-features"` string attribute of function `fn` (`featItems`; none
when it has no such attribute), its attributes read in the attribute groups' map `gm`
(`Func.attrsIn`). -/
def _root_.MojoProof.LLVM.Func.feats (gm : Std.TreeMap Nat (List Attr)) (fn : Func) :
    List (List Char) :=
  match (fn.attrsIn gm).findSome? fun | .str "target-features" v => some v | _ => none with
  | some v => featItems v.toList
  | none => []

/-- The PTX ISA versions the `+ptxNN` items of function `fn`'s `"target-features"` state
(`Func.feats`), as `NN`, for the items whose `NN` the pinned backend has (`ptxVersion?`); a `+ptx`
item naming none gives nothing here, and `Func.targetBad` refuses it. Its attributes are read in
the attribute groups' map `gm` (`Func.attrsIn`). -/
def _root_.MojoProof.LLVM.Func.ptxs (gm : Std.TreeMap Nat (List Attr)) (fn : Func) : List Nat :=
  (fn.feats gm).filterMap fun | '+' :: 'p' :: 't' :: 'x' :: ds => ptxVersion? ds | _ => none

/-- The first of the keys `"target-cpu"` and `"target-features"` that the attributes of function
`fn` (those of its one attribute group, read in the groups' map `gm`, `Func.attrsIn`) hold twice
or more, if one is. -/
def _root_.MojoProof.LLVM.Func.dupKey (gm : Std.TreeMap Nat (List Attr)) (fn : Func) :
    Option String :=
  ["target-cpu", "target-features"].find? fun k =>
    1 < ((fn.attrsIn gm).filter fun | .str k' _ => k' == k | _ => false).length

/-- The one value of list `vs`: `some v` when `vs` is not empty and its every member is `v`. -/
def oneOf {α : Type} [BEq α] : List α → Option α
  | v :: vs => if vs.all (· == v) then some v else none
  | [] => none

/-- List `vs` has two different members. -/
def twoOf {α : Type} [BEq α] : List α → Bool
  | v :: vs => !vs.all (· == v)
  | [] => false

/-- `Module.cpu` of module `md` with its functions' attributes read in the attribute groups' map
`gm` (`Func.cpu`): the one value its defined functions which state one give (`oneOf`). -/
def _root_.MojoProof.LLVM.Module.cpuIn (md : Module) (gm : Std.TreeMap Nat (List Attr)) :
    Option String :=
  oneOf ((md.funcs.toList.filter (!·.blocks.isEmpty)).filterMap (·.cpu gm))

/-- The `"target-cpu"` of module `md`: the one value that the defined functions of `md` which
state one give (`Func.cpu`, `oneOf`); `none` when none states one or two give different values. A
defined function with no `"target-cpu"` is taken to be compiled for that target: a trusted reading
of the code generator, which compiles the module for one target machine (the IR does not name the
target of the functions with none). The groups are read in one map (`Module.cpuIn` at
`Module.groupMap`). -/
def _root_.MojoProof.LLVM.Module.cpu (md : Module) : Option String :=
  md.cpuIn md.groupMap

/-- Two functions of module `md` have different `"target-cpu"` values (`Func.cpu`, `twoOf`; a
function with none gives none). PTX allows a module several `.target` directives (PTX ISA 9.5
section 11.1.2: such a program runs "only on devices that support all features of the
highest-numbered architecture listed"); refusing such a module (`Func.check`) is this library's
restriction, so that a module's code has one target. The groups are read in one map
(`Module.groupMap`, built once). -/
def _root_.MojoProof.LLVM.Module.cpuMixed (md : Module) : Bool :=
  let gm := md.groupMap
  twoOf (md.funcs.toList.filterMap (·.cpu gm))

/-- `Module.ptxBound` of module `md` with its functions' attributes read in the attribute groups'
map `gm` (`Func.ptxs`, `Module.cpuIn`). -/
def _root_.MojoProof.LLVM.Module.ptxBoundIn (md : Module) (gm : Std.TreeMap Nat (List Attr)) :
    Option Nat :=
  match oneOf ((md.funcs.toList.filter (!·.blocks.isEmpty)).flatMap (·.ptxs gm)),
      ((md.cpuIn gm).bind smTarget).map (·.2) with
  | some p, some w => some (max p w)
  | some p, none => some p
  | none, w => w

/-- A lower bound of the PTX ISA version module `md` is compiled to, as `NN`: the larger of the
one `+ptxNN` value that the defined functions of `md` which state one give (`Func.ptxs`, `oneOf`:
the items that name a feature of the pinned backend, `nvptxPtx`; `Func.targetBad` refuses the
others, a negative `-ptx` item and two different values before it reads this bound)
and the version that introduced its target (`Module.cpu`, `smTarget`), since the `.version` of a
PTX module whose `.target` is `sm_NN` is at least the version that introduced `sm_NN` (PTX ISA 9.5
section 11.1.2, PTX ISA Notes); either alone when the other is not known; `none` when neither is.
The groups are read in one map (`Module.ptxBoundIn` at `Module.groupMap`). -/
def _root_.MojoProof.LLVM.Module.ptxBound (md : Module) : Option Nat :=
  md.ptxBoundIn md.groupMap

/-- The PTX ISA version `NN` as the notes write it, `7.8` for 78. -/
def ptxText (n : Nat) : String := s!"{n / 10}.{n % 10}"

/-- Why `"target-cpu"` value `v` of function `@g`, one `smVersion` reads as no target, is refused:
it names no target of PTX's `.target` list (`ptxTarget?`, PTX ISA 9.5 section 11.1.2), no
processor of the pinned NVPTX backend (`nvptxCpu`), or a target below `sm_30`. `Func.targetBad`
gives this reason for a function of the module and `Func.check` for a declaration it checks alone
(at its call), so `"target-cpu"="sm_999"` on an intrinsic declaration is refused both ways. -/
def cpuWhy (g v : String) : String :=
  if (ptxTarget? v).isNone then s!"target-cpu \"{v}\" of @{g}, which names no target of the \
    .target list of PTX ISA 9.5 section 11.1.2 (this library reads the sm_ names only, not their \
    compute_ synonyms)"
  else if !nvptxCpu v then s!"target-cpu \"{v}\" of @{g}, which names no processor of the pinned \
    NVPTX backend, Mojo 1.3.0.dev2026112705's (this library's restriction to the one compiler \
    whose output it reads)"
  else s!"target-cpu \"{v}\" of @{g}, a target below sm_30 (this library's restriction: PTX ISA \
    9.5 sections 10.2 and 10.7 limit the block to 512 threads a side on sm_1x and the grid's x \
    dimension to 65535 on sm_1x and sm_20, below the launches the semantics admits)"

/-- The reason a launch of function `fn` of module `md` is refused for its target, if it is. First,
for a module whose triple is not NVPTX's, what `Module.offTargetAt` refuses in `md` and in `fn`,
which need not be one of `md`'s functions (an `nvvm.` named metadata, an `nvvm.`, `"target-cpu"` or
`"target-features"` attribute in an attribute group or on a result, parameter or call argument, an
`addrspacecast` in a global, metadata or function): the checks below and the semantics read these as
NVPTX's. Then a function of `md` whose attributes hold `"target-cpu"` or `"target-features"` twice
(`Func.dupKey`; this library's restriction, since which one LLVM reads of a repeated string
attribute is not guessed); a function whose `"target-cpu"` value (`Func.cpu`) names no target of
PTX's `.target` list (`ptxTarget?`: `sm_999`, `sm_80x`, `sm_21` and the empty string are refused),
no processor of the pinned NVPTX backend (`nvptxCpu`: `sm_10` to `sm_13`; this library's restriction
to the one compiler whose output it reads), or a target below `sm_30` (`smTarget`: `sm_20`; this
library's restriction, since PTX's launch limits there are below `Launch.Valid`'s); a function whose
`"target-features"` (`Func.feats`) has a `+ptx` item that names no feature of the pinned backend
(`ptxVersion?`, `nvptxPtx`: `+ptx999`, `+ptx08`, `+ptx13`, `+ptx30`; this library's restriction,
since what another compiler makes of such an item is not checked), or a negative item `-ptx...` or
`-sm_...` (this library's restriction: it reads only the positive items, and with a negative one the
version or target the code generator takes depends on its resolution of the features, which is not
checked); two different `+ptxNN` values, in one function or in two (`Func.ptxs`, `twoOf`: this
library's restriction, one PTX ISA version per module); a function whose `"target-features"` has an
item `+sm_X` when `sm_X` is not the module's target (`Module.cpu`, an unknown one included: this
library's restriction, since the code generator reads the target of a function from both
attributes). Else the first call, in `fn` or in a function of `md` (reachable or not), of an
intrinsic declaration of `md` or of an inline-assembly form (`AsmCall.ofText?`) whose row
(`Intrinsic.minTarget` of the member of `Intrinsic.gated` whose LLVM name, `Intrinsic.name`, is the
declaration's; `AsmCall.minTarget`) the module does not meet (`Func.gatedCall`): it meets a row when
the number of its target, `Module.cpu`, is at least the row's `sm` and its `lib` (an unknown target
counts as 0, so it meets the version-only rows' `sm` 0 and no other), and its PTX ISA version bound,
`Module.ptxBound`, is at least the row's `ptx` (an unknown bound meets none), and, for a row with
`Req.only`, its target is one of those named there and its bound at least that target's version. The
message says which of the five is unmet: PTX's target, this library's target, PTX's named targets,
PTX's version, or this library's version (a row with `Req.ptxWhy`, whose reason it gives). The rows
the module meets are set aside first, by their numbers and targets, so a module that meets every row
compares no names; the names of `Intrinsic.gated` are distinct, so this finds what a search of the
whole table by name finds. No function's target depends on `fn`, so the check at the launch of the
kernel and the check at each call agree. The attribute groups are read in one map
(`Module.groupMap`, built once: `Func.dupKey`, `Func.cpu`, `Func.feats` and `Func.ptxs` at it, and
`Module.cpuIn` and `Module.ptxBoundIn`, `Module.cpu` and `Module.ptxBound` at it). -/
def _root_.MojoProof.LLVM.Func.targetBad (md : Module) (fn : Func) : Option String :=
  (md.offTargetAt [fn]).orElse fun _ =>
  let fs := md.funcs.toList
  let gm := md.groupMap
  let cpu := md.cpuIn gm
  let target := match cpu with
    | some v => s!"the module's target-cpu is {v}"
    | none => "the module has no one target-cpu (no defined function states one, or two differ)"
  match fs.findSome? fun g => (g.dupKey gm).map (g.name, ·) with
  | some (g, k) => some s!"two \"{k}\" attributes of @{g} (this library's restriction: which \
      one LLVM reads of a repeated string attribute is not guessed)"
  | none =>
  match fs.findSome? fun g => (g.cpu gm).bind fun v =>
      if (smVersion v).isSome then none else some (g.name, v) with
  | some (g, v) => some (cpuWhy g v)
  | none =>
  match fs.findSome? fun g => (g.feats gm).findSome? fun w => match w with
      | '+' :: 'p' :: 't' :: 'x' :: ds => if (ptxVersion? ds).isSome then none else some (g.name, w)
      | '-' :: 'p' :: 't' :: 'x' :: _ | '-' :: 's' :: 'm' :: '_' :: _ => some (g.name, w)
      | _ => none with
  | some (g, w) => some <| if w.head? = some '+' then s!"target-features item {String.ofList w} \
      of @{g}, which names no feature of the pinned NVPTX backend, Mojo 1.3.0.dev2026112705's \
      (its +ptx features are those of PTX ISA versions 3.2 to 9.5 it lists; this library's \
      restriction to the one compiler whose output it reads)" else s!"target-features item \
      {String.ofList w} of @{g}, a negative feature (this library reads only the positive +ptx \
      and +sm_ items: with a negative one the PTX ISA version or target the code generator takes \
      depends on its resolution of the features, which is not checked)"
  | none =>
  if twoOf (fs.flatMap (·.ptxs gm)) then
    some "two different +ptxNN target features, in one function or in two (this library takes \
      one PTX ISA version per module)"
  else
  match fs.findSome? fun g => (g.feats gm).findSome? fun
      | '+' :: 's' :: 'm' :: '_' :: cs =>
        if cpu.any (·.toList == 's' :: 'm' :: '_' :: cs) then none
        else some (g.name, String.ofList ('s' :: 'm' :: '_' :: cs))
      | _ => none with
  | some (g, s) => some s!"target-features item +{s} of @{g}, where {target} (this library takes \
      a +sm_ feature only when it names the module's target)"
  | none =>
    let t := (cpu.bind smVersion).getD 0
    let b := md.ptxBoundIn gm
    let onlyMet (r : Req) : Bool :=
      r.only.isEmpty || r.only.any fun (v, p) => cpu == some v && b.any (p ≤ ·)
    let met (r : Req) : Bool := max r.sm r.lib ≤ t && b.any (r.ptx ≤ ·) && onlyMet r
    let unmet := Intrinsic.gated.filterMap fun i => i.minTarget.bind fun r =>
      if met r then none else some (i, r)
    let asm := AsmCall.all.filter fun a => !met a.minTarget
    let bad := fs.filterMap fun d =>
      if d.blocks.isEmpty then
        (unmet.find? (·.1.name == some d.name)).map fun (_, r) => (d.name, r)
      else none
    let badCall : Callee → Option (String × Req)
      | .fn g => (bad.lookup g).map (s!"@{g}", ·)
      | .asm se tp k => (asm.find? fun a => se && a.text == (tp, k)).map fun a =>
        (s!"inline assembly \"{tp}\"", a.minTarget)
    if bad.isEmpty && asm.isEmpty then none
    else ((fn :: fs).findSome? fun g => (g.gatedCall badCall).map (g.name, ·)).map
      fun (g, i, r) =>
        let known := match b with
          | some v => s!"the module's PTX ISA version is known to be at least {ptxText v} (the \
            larger of its +ptxNN feature and the version that introduced its target, PTX ISA 9.5 \
            section 11.1.2)"
          | none => "the module's PTX ISA version is not known (no +ptxNN feature and no one \
            target-cpu)"
        if t < r.sm then s!"{i} in @{g}, whose PTX instruction requires sm_{r.sm} or \
          higher (PTX ISA 9.5 section {r.sec}, Target ISA Notes), where {target}"
        else if t < r.lib then s!"{i} in @{g}, which this library admits at sm_{r.lib} \
          or higher only, its restriction beyond PTX's sm_{r.sm} (PTX ISA 9.5 section {r.sec}): \
          {r.why}; {target}"
        else if !onlyMet r then s!"{i} in @{g}, whose PTX instruction requires one of the \
          targets {", ".intercalate (r.only.map fun (v, p) => s!"{v} from PTX ISA version \
          {ptxText p}")} (PTX ISA 9.5 section {r.sec}, Target ISA Notes), where {target} and \
          {known}"
        else if r.ptxWhy.isEmpty then s!"{i} in @{g}, whose PTX instruction requires PTX ISA \
          version {ptxText r.ptx} or higher (PTX ISA 9.5 section {r.sec}, PTX ISA Notes), where \
          {known}"
        else s!"{i} in @{g}, which this library admits at PTX ISA version {ptxText r.ptx} or \
          higher only, its choice (PTX ISA 9.5 section {r.sec}, PTX ISA Notes): {r.ptxWhy}; \
          where {known}"

/-- The AMDGPU attributes that say a function reads no workitem or workgroup ID, each with the
intrinsic it names: for each dimension `d` of `x`, `y` and `z`, `"amdgpu-no-workitem-id-d"` with
`llvm.amdgcn.workitem.id.d` and `"amdgpu-no-workgroup-id-d"` with `llvm.amdgcn.workgroup.id.d`.
LLVM's AMDGPU backend guide (AMDGPUUsage, section "LLVM IR Attributes") reads each as a promise
that the function does not depend on the intrinsic's value, and makes a call of the intrinsic where
the promise is given undefined behavior of the whole program. -/
def amdNoIds : List (String × String) :=
  ["x", "y", "z"].flatMap fun d =>
    ["workitem", "workgroup"].map fun k => (s!"amdgpu-no-{k}-id-{d}", s!"llvm.amdgcn.{k}.id.{d}")

/-- The reason a function whose attributes are `attrs`, in a module whose functions have the names
`names`, is refused for an attribute of `amdNoIds`: it carries `"amdgpu-no-workitem-id-x"` (or
another of the six) and the module declares the intrinsic the attribute names, or `none`. A call
of that intrinsic would be undefined behavior (AMDGPUUsage, "LLVM IR Attributes"), where the
semantics gives it a defined value (the thread's or the block's ID), so the function is refused at
the start (`Func.check`) whether or not it calls the intrinsic itself: a function it calls may, and
a call needs the declaration. -/
def _root_.MojoProof.LLVM.Attr.noIdBad (names : List String) (attrs : List Attr) :
    Option String :=
  amdNoIds.findSome? fun (k, g) =>
    if attrs.any (fun a => match a with | .str k' _ => k' == k | _ => false) && names.contains g
    then some s!"function attribute {k} in a module that declares @{g}: the attribute says the \
      function does not read that ID, and a call of @{g} under it is undefined behavior \
      (AMDGPUUsage, LLVM IR Attributes), where this library reads the ID"
    else none

/-- Module `md` defines a function named `name`: one of its functions has that name and a body.
`Func.check` asks it of every defined function it checks, the kernel of a launch included. It
compares names, not bodies: the syntax's equality on functions is not one a proof can evaluate. -/
def _root_.MojoProof.LLVM.Module.defines (md : Module) (name : String) : Bool :=
  md.funcs.toList.any fun g => g.name == name && !g.blocks.isEmpty

/-- The attributes of function `fn` of module `md` are ones the semantics gives a meaning to;
`i` is the intrinsic a declaration denotes. First, every attribute is one the importer accepts at
its place and type, by the importer's definitions: each function attribute one `Attr.fnBad`
accepts (allowed on a function by the placement table `Attr.places`, and a `memory(...)` of
LangRef's locations and access kinds, `Attr.payloadBad`), and each parameter and return attribute
one `Attr.valueBad` accepts at the parameter's type or the result's (`void` included, a type that
is neither an integer nor a pointer): allowed there by the table (no `sret` or `byval` on a
result, ...), a payload `Attr.payloadBad` accepts (an `align n` with `n` a power of two at most
`2 ^ 32`, a `captures(...)` of LangRef's components), a `range` whose type is the value's and
whose bounds `Attr.rangeOk` accepts, and no attribute of pointers on a value that is no pointer or
vector of pointers (`Attr.ptrBad`: such as `nonnull` on a `void` result or `dereferenceable` on an
`i32` parameter; `byref` and `sret` only on `ptr`), and no `zeroext` or `signext` on a value that
is no integer and no `noundef` on a `void` result (`Attr.tyBad`); every function has a signature
`Attr.sigBad` accepts, its parameters with its result type and result attributes (a result that is
`void` or has a size, no `label` or `metadata` one, and parameters that have a size; no vector
of no elements or of an element type that is no integer, float or pointer, and no integer type of
no bits or of more than 2^23, at any depth, in either or in a type attribute's type,
`Ty.langBad`; `immarg` on a
declaration's parameter only, with no other attribute but `range`, no `sret` parameter unless its
result is `void`, at most one `sret`, on the first or second parameter, at most one of `byval`,
`byref`, `sret` and `inreg` and the other pairs LLVM's verifier refuses on one parameter or on the
result, at most one `returned`, at a type that is a valid `bitcast` operand with the result's); a
defined function with the `ptx_kernel` calling convention returns `void` (`Func.entryBad`: a
kernel is a PTX `.entry`, with no return parameter, PTX ISA 9.5 section 11.3.1), no terminator of
a defined function has its entry block as a target and its entry block has no `phi`
(`Func.entryBlockBad`, the importer's rule: LangRef, "Functions", "not allowed to have predecessor
basic blocks", "it also cannot have any PHI nodes"), and every direct
call of a defined function, reachable or not, names a function of `md` and matches the first of
that name (`Func.callsBad`: its written types that function's signature, `Func.callTypeBad`, a
constant at each position that function takes one, `Func.immAt`, and its arguments that function's
ABI attributes and the signature rules at a call site, `Func.callBad`); no statement of a function
is a `load`, `store` or `alloca` of a type with no size or a cast `castWhy` refuses, and no
statement or terminator has a written type with no size or holding a type LangRef does not allow
(`Func.stmtTyBad`, by the importer's `Stmt.tyBad` and `Term.tyBad`), no operand of a statement or
terminator is or holds a constant with a local inside, a cast constant of an operation LangRef
lists for no constant expression, or one `castWhy` refuses, at any depth (`Func.constBad`), or a
constant not of its written type at any depth
(`Func.constTypeBad`, the importer's `Value.typeBad` with `Module.spaces`), no `atomicrmw` has an
operand of a bit width no power of two of at least 8, or a pointer operand (`Func.rmwBad`, the
importer's rule, with every pointer 0 bits: this reads no data layout, the start's layout being
the `Program`'s, and execution runs an `atomicrmw` of integers only), no local naming a parameter
is read at another type than
the parameter's (`Func.paramUseBad`), and no statement is one `Func.staticBad` refuses
(its operands' type class, its flags, ...); no parameter is marked `byval` unless it is a `ptr`
marked once, at a type that has a size (`Param.byvalBad`: LangRef, "Parameter Attributes", byval,
"This attribute is only valid on LLVM pointer arguments", "The type’s allocation size must be
known at compile time", and this library's generic space); and a declaration has the default
calling convention (`Func.convBad`: every call is of the default, and LangRef's call must match
its callee's) and, in a module whose triple is not NVPTX's, neither `md` nor the declaration
holds what `Module.offTargetAt` refuses (the check a defined function gets first in
`Func.targetBad`: an `nvvm.`, `"target-cpu"` or `"target-features"` attribute, `nvvm.` named
metadata, an `addrspacecast`), so the check of an intrinsic declaration at its call refuses such a
module too; and, when `fn` is defined, `md` holds no name LangRef reserves
(`Module.reservedBad`, the importer's rule: a definition named in the namespace `llvm.`, LangRef,
"Intrinsic Functions", "you cannot define the body of intrinsic functions", or a global variable
so named, "Intrinsic Global Variables"), no symbol with linkage keywords LangRef does not allow
and no declaration of a linkage other than `external` or `extern_weak` (`Module.declLinkBad`, the
importer's rule: LangRef, "Linkage Types", "Visibility Styles"), no global of an address space,
a type or an initializer's type LangRef does not allow or with no size (`Module.tyBad`, the
importer's rule: "Data Layout", "Vector Type", "Integer Type", "Void Type"), no attribute group
or metadata node number of 2^32 or more, defined or a function's group (`Module.idsBad`), no
numbered global or function name that the printed text would not read back as it
(`Module.globNumsBad`: 2^32 or more, 2^32 - 1, a leading zero, or not above the one before it in
the printer's order; a name twice and the locals' numbered names and names twice are the
importer's checks alone, `Module.namesBad`), no metadata node number or named metadata name
defined twice, no numbered
definition that is no node, no node number listed or referred to that no node defines, no numbered
metadata node holding a typed value that is no constant of its type, no named metadata of the
empty name (`MD.namedWhy`), no operand of
`!llvm.module.flags` that is no module flag or a flag of behavior 3 (Require) or a flag of an
identifier outside the closed list `MD.flagRuleWhy` admits or whose value rule is broken or not
checked, no `!nvvm.annotations` entry `MD.annot` does not read or whose global is no kernel
definition of `md` (`MD.namedWhy`, `Func.kernel`), no other named metadata of the prefix `llvm.`, no
attribute group ID defined twice and no group with no attributes (`Module.groupsBad`), no kernel
definition of `md` (`Func.kernel`), `fn` or another, whose launch limits `Module.limitsBad` refuses
(its `!nvvm.annotations` keys with the names of its string attributes: a key twice, the attribute
`"nvvm.maxntid"` or `"nvvm.reqntid"` twice, or `reqntid` with `maxntid`, `MD.limitsWhy`: PTX ISA
9.5, section 11.5.3), and no statement of `fn` with two attachments of one kind, an attachment whose
node no definition gives, an attachment of a kind other than `!invariant.load` and `!noundef`, or
one of these on an instruction other than a load or whose node is not empty (`Module.mdBad` at
`[fn]`, the importer's rule, by one index of the nodes: the start reads a kernel's whole
`!nvvm.annotations`, `Func.annots`; `Func.loadMdBad`: LangRef, "Metadata" and "'load' Instruction";
so the step applies either promise only at a resolved empty node, `Func.loadMd_empty`), no global
initializer that is no constant of its global's type (`Module.initBad`, the importer's rule: "Global
Variables"), and no declaration that is no supported intrinsic by its name and signature or that has
a parameter marked `byval` (`Func.declBad`, the importer's rule: `Intrinsic.ofDecl`, "Parameter
Attributes"). These checks read no argument: the start runs them before it reads one; a reason of
`Module.mdBad` that opens with "unsupported: " is thrown without it, as the fault names its class,
and one of the class "not well formed: " is thrown whole as an unsupported fault (`Fault` has no
class for a module LLVM refuses, so the fault reads "unsupported: not well formed: ..."). The pairs
of function attributes LangRef forbids together (`Attr.pairBad`, the importer's check) each hold one
attribute this check refuses below (`alwaysinline`, `optnone`, `minsize` or `optsize`), and a
declaration's `sret` parameter is refused below too (an intrinsic's parameter attributes). Then
parameter and return attributes `noundef`, `nonnull`, `range` and `align` (`withAttrs`) on every
function. A defined function may have the function attributes `norecurse` (checked at calls),
`convergent`, `noinline`, `nounwind` and the string attributes of `strAttrs`, and `byval`
parameters, with `readonly`, `noundef` and `nonnull` only (`launchArgs` puts a `byval` copy at a
nonzero address, so `nonnull` and `noundef` hold of it). A parameter of a defined function that no
operand of the function mentions (`Func.uses`) may also have `nofree`, `readnone`, `readonly`,
`writeonly`, `captures(none)` and `nocapture`: each promises something of the ways the function uses
that pointer (LangRef, "Parameter Attributes": "the function does not dereference that pointer
argument", "the callee does not free the pointer argument", "the callee does not capture the
pointer"), and a function that never reads the parameter uses it in none (Triton's two trailing
scratch pointers). A declaration checked as member `i` (the member the program's `intrinsics` gives
its name, at a call) is unsupported unless it declares `i` (`Func.declares`: `i`'s LLVM name and
signature are its own, as `Intrinsic.ofDecl` requires, so a `Program` built otherwise cannot run
`ctlz` on `i32` into a register of type `i64`). An intrinsic declaration may make the promises its
member keeps (`Intrinsic.effects`; LangRef, "Function Attributes", "Parameter Attributes"):
`nounwind`, `nocallback`, `nofree` and the strings of `strAttrs` always (no intrinsic here raises,
calls back into the module or frees memory); `cold` always (a hint: "This attribute indicates that
this function is rarely called"); `noreturn` only if every call of it stops the run
(`Effects.aborts`: `trap`; "This produces undefined behavior at runtime if the function ever does
dynamically return"); `nosync`, `willreturn` and `nocreateundeforpoison` (checked at calls) only if
it completes alone, and `mustprogress` ("the function is required to return, unwind, or interact
with the environment in an observable way") only then too, since such a member returns;
`speculatable` only if it has no effect but its result; `memory(...)` only if it allows the member's
accesses (all memory, read and written, for one that orders other memory); the parameter attributes
`captures(none)` (no intrinsic here keeps a pointer), `readonly` unless it writes through its
argument, and `immarg` (a constant argument, checked at calls). A collective the grid layer matches
at one instruction (the barrier, `shfl.sync`, `bar.warp.sync`, `vote.sync`) must be `convergent`.
Every other attribute (`willreturn` or `noreturn` on a defined function, `writeonly`,
`dereferenceable(n)`, ...) is a promise the semantics does not check: unsupported. A defined
function's lifetime markers must take operands LangRef admits (`Func.lifetimeOk`): another operand
is ill-formed IR, unsupported. A defined function's `getelementptr`s, constant expressions included,
must index every struct by an
`i32` constant below its field count, or a vector of `i32` with one such constant in every lane, and
index nothing after reaching a type that is no array, vector or struct (`Func.gepsOk`, LangRef,
"getelementptr", Arguments): another is unsupported, so no struct field number is ever truncated or
read from a register, and no index goes into a scalar or pointer (the vector form is unsupported in
a run with a pointer base, `Eval.gepSteps`). A function's statements and terminators, reachable or
not, must be of the written forms LangRef admits (`Func.staticBad`: each operand of the class its
opcode requires, `Inst.classBad`, and at a position LangRef fixes, `Inst.operandBad`, such as a
`load`'s address a pointer and an `alloca`'s count an integer; a `switch` on an integer,
`Term.classBad`; a `select`'s condition `i1` or `<n x i1>` with arms of one first-class type, of `n`
lanes for `<n x i1>`, and no fast-math flag but `contract` on a floating-point result; an extract's
index an `i64` constant multiple of the result's length with the result inside the source), and its
`ret`s of the form LangRef admits at its result type (`Term.retBad`: no `ret void` in a non-void
function, no `ret` with a value in a void one): another is unsupported, with the reason
`Func.staticBad` gives, which names each refused flag. A defined function of a module whose
functions give different `"target-cpu"` values is unsupported (`Module.cpuMixed`, this library's
restriction: PTX allows several `.target` directives, PTX ISA 9.5 section 11.1.2). A defined
function `fn` is unsupported when a function of `md` holds `"target-cpu"` or `"target-features"`
twice (`Func.dupKey`), or has a `"target-cpu"` that names no target of PTX's `.target` list (PTX ISA
9.5 section 11.1.2), no processor of the pinned NVPTX backend (`nvptxCpus`) or a target below
`sm_30` (`smTarget`, this library's restrictions), or when it or any function of `md` calls an
intrinsic or an inline-assembly form whose row (`Intrinsic.minTarget`, `AsmCall.minTarget`: from the
Target ISA Notes and PTX ISA Notes of its PTX instruction, with this library's sm_70 for the barrier
and the shuffles and its PTX ISA versions for the barrier and `rsqrt.approx.ftz.f32`) the module's
target (`Module.cpu`: the one value the defined functions which state one give) and its PTX ISA
version bound (`Module.ptxBound`) do not meet, an unknown target or bound included, or when a `+ptx`
feature names no feature of the pinned backend (`nvptxPtx`), a negative `-ptx` or `-sm_` feature is
written, two `+ptxNN` features differ or a `+sm_` feature names another target (`Func.targetBad`):
such PTX does not assemble, its target or version is not known, or its meaning is not the one the
semantics gives. A defined function whose name no function `md` defines has (`Module.defines`) is
unsupported: a launch runs a kernel of its module (CUDA Driver API, `cuModuleGetFunction`), and the
importer's checks are of the module's functions. A defined function whose calling convention is a
convention of another target than the module's, or a target convention in a module whose triple
names no target of `Target.all`, is unsupported (`Module.foreignConv`, the importer's rule): so a
kernel starts only as `ptx_kernel` in an NVPTX module and as `amdgpu_kernel` in an AMDGPU one. In a
module whose triple is not NVPTX's (`Module.nvptxTriple`), a defined function whose module declares
a function named with another target's intrinsic prefix (`llvm.nvvm.` in an AMDGPU module), and a
declaration so named, checked at its call, are unsupported (`Module.foreignDecl`, the importer's
rule); in an NVPTX module an AMDGPU name (`llvm.amdgcn.workitem.id.x`) declares no member
(`Func.declares` at `amd` false), so its declaration is refused by `Func.declBad` and at its call,
with no comparison against another target's intrinsic prefix. A function with an attribute of
`amdNoIds` (`"amdgpu-no-workitem-id-x"` and the like) in a module that declares the intrinsic it
names is unsupported (`Attr.noIdBad`: such a call is undefined behavior, AMDGPUUsage, "LLVM IR
Attributes"). A declaration checked alone (at its call) whose `"target-cpu"` names no target
`smVersion` reads is unsupported with `Func.targetBad`'s reason (`cpuWhy`). A function with the
name of one of `md`'s and another body passes `Module.defines`, and the checks above
and `Func.targetBad`'s scan of what this library reads as NVPTX's only (`Module.offTargetAt`)
read the body given. -/
def _root_.MojoProof.LLVM.Func.check (md : Module) (fn : Func) (i : Option Intrinsic := none) :
    Except Fault Unit := do
  let decl := fn.blocks.isEmpty
  let e := i.map Intrinsic.effects
  let broken (a : Attr) : Fault := .unsupported s!"function attribute {a.name} on @{fn.name}, \
    a promise its semantics does not keep"
  if decl && e.isNone then throw (.unsupported s!"declaration @{fn.name} of no intrinsic")
  if let some i := i then
    -- the AMDGPU names off the NVPTX path only (`Func.declares`)
    unless fn.declares i !md.nvptxTriple do
      throw (.unsupported s!"declaration @{fn.name} read as an intrinsic whose LLVM name or \
        signature is not its own (Func.declares)")
  unless fn.lifetimeOk do
    throw (.unsupported
      s!"lifetime marker in @{fn.name} not on a ptr that an alloca defines or poison")
  unless fn.gepsOk do
    throw (.unsupported s!"getelementptr in @{fn.name} with a struct index that is not an i32 \
      constant below the struct's field count (or a vector of one such constant), or an index \
      into a type that is no array, vector or struct")
  if let some r := fn.staticBad then
    throw (.unsupported s!"{r} in @{fn.name}")
  if let some r := fn.stmtTyBad then
    throw (.unsupported s!"{r} in @{fn.name}")
  if !decl then
    if let some r := fn.constBad then
      throw (.unsupported s!"{r} in @{fn.name}")
    if let some r := fn.constTypeBad md.spaces then
      throw (.unsupported s!"{r} in @{fn.name}")
    if let some r := fn.rmwBad fun _ => 0 then
      throw (.unsupported s!"{r} in @{fn.name}")
    if let some r := fn.paramUseBad then
      throw (.unsupported s!"{r} in @{fn.name}")
    if let some r := md.reservedBad then
      throw (.unsupported r)
    if let some r := md.declLinkBad then
      throw (.unsupported r)
    if let some r := md.tyBad then
      throw (.unsupported r)
    if let some r := md.mdBad [fn] then
      -- the reasons of `Module.mdBad` name their class: the fault adds "unsupported" once
      throw (.unsupported (if "unsupported: ".isPrefixOf r then (r.drop 13).toString else r))
    if let some r := md.initBad then
      throw (.unsupported r)
    if let some r := md.funcs.toList.findSome? (Func.declBad · !md.nvptxTriple) then
      throw (.unsupported r)
    if !md.nvptxTriple then
      if let some r := md.funcs.toList.findSome? md.foreignDecl then
        throw (.unsupported r)
    unless md.defines fn.name do
      throw (.unsupported s!"@{fn.name}, which the module does not define")
    if let some r := md.foreignConv fn then
      throw (.unsupported r)
    if md.cpuMixed then
      throw (.unsupported "functions with different target-cpu values (this library takes one \
        target per module)")
    if let some r := fn.targetBad md then
      throw (.unsupported r)
    if let some r := fn.entryBad then
      throw (.unsupported r)
    if let some r := fn.entryBlockBad then
      throw (.unsupported r)
    if let some r := fn.callsBad md then
      throw (.unsupported s!"{r} in @{fn.name}")
  if let some r := Attr.sigBad decl "parameter" fn.ret fn.retAttrs
      (fn.params.map fun p => (p.ty, p.attrs)) then
    throw (.unsupported s!"@{fn.name} has {r}")
  if decl then
    if let some r := fn.convBad then throw (.unsupported s!"declaration @{fn.name} {r}")
    if let some r := md.offTargetAt [fn] then throw (.unsupported r)
    if !md.nvptxTriple then
      if let some r := md.foreignDecl fn then throw (.unsupported r)
  if let some r := Attr.noIdBad (md.funcs.toList.map (·.name)) (fn.attrs md) then
    throw (.unsupported s!"{r} (@{fn.name})")
  for a in fn.attrs md do
    if let some r := a.fnBad then throw (.unsupported r)
    match e, a with
    | _, .flag "convergent" | _, .flag "nounwind" => pure ()
    | _, .str k v =>
      unless strAttrs.contains k do throw (.unsupported s!"function attribute {k}")
      if decl && k == "target-cpu" && (smVersion v).isNone then
        throw (.unsupported (cpuWhy fn.name v))
    | none, .flag "norecurse" | none, .flag "noinline" => pure ()
    | some _, .flag "nocallback" | some _, .flag "nofree" | some _, .flag "cold" => pure ()
    | some e, .flag "noreturn" => unless e.aborts do throw (broken a)
    | some e, .flag "nosync" | some e, .flag "willreturn" | some e, .flag "nocreateundeforpoison"
    | some e, .flag "mustprogress" =>
      unless e.alone do throw (broken a)
    | some e, .flag "speculatable" => unless e.pure do throw (broken a)
    | some e, .args "memory" xs =>
      let (r, w) ← memAccess xs (some "argmem")
      unless (!e.argRead || r) && (!e.argWrite || w) do throw (broken a)
      if e.other then
        for loc in [none, some "argmem", some "inaccessiblemem", some "errnomem",
            some "target_mem0", some "target_mem1"] do
          unless (← memAccess xs loc) == (true, true) do throw (broken a)
    | _, _ => throw (.unsupported s!"function attribute {a.name}")
  if e.any (·.convergent) && !(fn.attrs md).contains (.flag "convergent") then
    throw (.unsupported s!"collective @{fn.name} declared without convergent")
  let value (a : Attr) : Bool := a matches .flag "noundef" | .flag "nonnull" | .range ..
    | .int "align" _
  for a in fn.retAttrs do
    if let some r := Attr.valueBad .ret fn.ret a then throw (.unsupported r)
    unless value a do throw (.unsupported s!"return attribute {a.name}")
  for p in fn.params do
    if let some (k, r) := p.byvalBad then
      throw (.unsupported (if k == "unsupported" then s!"a parameter of @{fn.name} {r}"
        else s!"{k}: a parameter of @{fn.name} {r}"))
    let byval := p.attrs.any (· matches .ty "byval" _)
    for a in p.attrs do
      if let some r := Attr.valueBad .param p.ty a then throw (.unsupported r)
      unless (if byval then a matches .ty "byval" _ | .flag "readonly" | .flag "noundef"
            | .flag "nonnull"
          else value a || decl && (a matches .args "captures" [["none"]] | .flag "immarg" ||
            a matches .flag "readonly" && !e.any (·.argWrite)) ||
            !decl && p.name.all (!fn.uses ·) && (a matches .flag "nofree" | .flag "readnone"
              | .flag "readonly" | .flag "writeonly" | .args "captures" [["none"]]
              | .flag "nocapture")) do
        throw (.unsupported s!"parameter attribute {a.name}")

/-- `smax`, `smin`, `umax` or `umin` of two integer scalars. -/
def intMinMax (signed max : Bool) : Val → Val → Except Fault Val :=
  strict2 fun
    | .bits w a, .bits w' b =>
      if h : w' = w then
        let b := b.cast h
        pure (.bits w (if (if signed then a.slt b else a.ult b) == max then b else a))
      else throw (.unsupported "min/max operands of different widths")
    | _, _ => throw (.unsupported "min/max of non-integers")

/-- The bit of an `i1` scalar. -/
def Val.bit? : Val → Option Bool
  | .bits _ b => some (b.getLsbD 0)
  | _ => none

/-- `llvm.ctlz` (`lead`) or `llvm.cttz` of an integer scalar `x` with the flag `z`
(`is_zero_poison`, an `i1` constant: `immarg`), "'llvm.ctlz.*' Intrinsic", Semantics: "counts the
leading (most significant) zeros in a variable, or within each element of the vector. If src == 0
then the result is the size in bits of the type of src if is_zero_poison == 0 and poison
otherwise", and "'llvm.cttz.*' Intrinsic" with the trailing (least significant) zeros. A poison
`x` gives poison; using `undef` is unsupported. -/
def countZeros (lead : Bool) (z : Val) : Val → Except Fault Val
  | .bits w b => match z.bit? with
    | some zp => pure (if zp && b == 0 then .poison else .bits w (if lead then b.clz else b.ctz))
    | none => throw (.unsupported "ctlz or cttz with a flag that is not an i1 constant")
  | .poison => pure .poison
  | .undef => throw (.unsupported "use of undef")
  | _ => throw (.unsupported "ctlz or cttz of a non-integer")

/-- `cvt.rn.f16x2.<f>x2` of the `i16` word `x` with oracle numbers `ch` (PTX ISA 9.5, section
9.7.10.24, Semantics: "d[31:16] = convert(a[15:8]); d[15:0] = convert(a[7:0])"): the
`<2 x half>` whose lane `j` is `f8ToHalf` of byte `j` of `x`, the low byte first, with oracle
number `ch j`. A poison `x` gives poison lanes; using `undef` is unsupported. -/
def cvtFromF8 (f : F8) (ch : Nat → Nat) : Val → Except Fault Val
  | .bits w b =>
    if w = 16 then
      pure (.vec [Val.ofFloat .half (f8ToHalf f (Model.ofNatBits (b.toNat % 256)) (ch 0)),
        Val.ofFloat .half (f8ToHalf f (Model.ofNatBits (b.toNat / 256 % 256)) (ch 1))])
    else throw (.unsupported "cvt from 8-bit floats of a non-i16")
  | .poison => pure (fill .poison (.vec 2 (.fp .half)))
  | .undef => throw (.unsupported "use of undef")
  | _ => throw (.unsupported "cvt from 8-bit floats of a non-i16")

/-- `cvt.rn.satfinite.<f>x2.f32` of the floats `x` and `y` with oracle numbers `ch` (PTX ISA 9.5,
section 9.7.10.24, Semantics: "d[15:8] = convert(a); d[7:0] = convert(b)"): the `i16` word whose
high byte is `toF8` of `x` with oracle number `ch 0` and whose low byte is `toF8` of `y` with
`ch 1`. Poison and `undef` propagate as `floats2` says. -/
def cvtToF8 (f : F8) (ch : Nat → Nat) : Val → Val → Except Fault Val :=
  floats2 .float fun a b =>
    .bits 16 (BitVec.ofNat 16 ((toF8 f a (ch 0)).toNatBits * 256 + (toF8 f b (ch 1)).toNatBits))

/-- The effect of intrinsic `i` (not a collective one) on arguments `args` with call flags `fm`
(`nnan` / `ninf` on `maxnum`, `minnum`, `rsqrt.approx`, `rcp.approx` and the approximate
functions as `withFlags` says;
`exec` refuses
other flags): the result and the memory; `none` for a collective intrinsic. `vector.extract` at
an index that is not a multiple of the result's length is ill-formed ("'llvm.vector.extract'
Intrinsic", Arguments: "idx must be a constant multiple of the known-minimum vector length of the
result type"): unsupported, as a call on arguments of other types is. `ctlz` and `cttz` count
lane by lane (`countZeros`). `prefetch.tensormap` does nothing (a cache hint; the semantics has no
caches) at the operands PTX ISA 9.5 describes, and is unsupported at every other: section 9.7.10.16
(Description) says "If the .tensormap qualifier is specified then the prefetch instruction brings
the cache line containing the specified address in the .const or .param memory state space for
subsequent use by the cp.async.bulk.tensor instruction. If no state space is given, the prefetch
uses Generic Addressing", and "Supported addressing modes for operand a and alignment requirements
are described in Addresses as Operands" (section 6.4.1: "The address must be naturally aligned to a
multiple of the access size", with no access size given for `prefetch`). The `.p0` intrinsic takes a
generic address (section 6.4.1.1: the state spaces are "modeled as windows within the generic
address space"): the semantics gives it a meaning only at a pointer into a live block of address
space 4 (the constant space, whose generic addresses are the `.const` window) whose owner admits the
thread (as an access's must, `Mem.check`), at an offset inside the block, and no alignment is
required (none is given). A kernel parameter's `byval` copy
(`launchArgs`) is a block of the generic space that the semantics cannot tell from a thread's local
memory (the `.param` form needs `"nvvm.grid_constant"`, to which the semantics gives no meaning), so
it is not in the domain. A null, poison or other pointer is unsupported, with a message saying "this
library gives prefetch.tensormap no meaning" and why; the target, sm_90 or higher, is `Func.check`'s
(`Func.targetBad`). `trap` aborts (`Fault.abort`): LangRef ("'llvm.trap' Intrinsic") lowers it to
"the target-dependent trap instruction", PTX's `trap`, which does "Abort execution and generate an
interrupt to the host CPU" (PTX ISA 9.5, section 9.7.21.4). `fence.mbarrier_init` does
nothing: its synchronizing effect "only applies to the prior mbarrier.init operations executed by
the same thread" (section 9.7.15.4), and no thread completes one (`Grid.fire` refuses each). The
other members of the mbarrier family on operands of their types are collective (`none`): their
object's phases are completed by other threads' arrivals. -/
def intrinsic (c : Ctx) (s : Scope) (fm : FastMath) (i : Intrinsic) (args : List Val) :
    Except Fault (Option (Option Val × Mem)) :=
  let m := s.mem
  let ret (v : Val) : Except Fault (Option (Option Val × Mem)) := pure (some (some v, m))
  let word (n : Nat) : Val := .bits 32 (BitVec.ofNat 32 n)
  match i, args with
  | .sreg r d, [] => ret (word (c.env.sreg r d))
  | .laneid, [] => ret (word c.env.laneid)
  | .minmax signed max _, [x, y] => do ret (← lanes2 (fun _ => intMinMax signed max) x y)
  | .fminmax max t, [x, y] => match t.elt with
    | .fp ft => do
      ret (← lanes2 (fun j => floats2 ft fun a b =>
        match withFlags fm [a, b] (maxnum max a b (s.ch j)) with
        | some r => .ofFloat ft r
        | none => .poison) x y)
    | _ => throw (.unsupported "maxnum of non-floats")
  | .rsqrtApprox, [x] => match x with
    | .poison => ret .poison
    | .undef => throw (.unsupported "use of undef")
    | x => match x.float? .float with
      | some a => ret ((withFlags fm [a] (rsqrt a (s.ch 0))).elim .poison (.ofFloat .float))
      | none => throw (.unsupported "rsqrt.approx of a non-float")
  | .rcpApprox, [x] => match x with
    | .poison => ret .poison
    | .undef => throw (.unsupported "use of undef")
    | x => match x.float? .float with
      | some a => ret ((withFlags fm [a] (rcp a (s.ch 0))).elim .poison (.ofFloat .float))
      | none => throw (.unsupported "rcp.approx of a non-float")
  | .approx f, [x] => match x with
    | .poison => ret .poison
    | .undef => throw (.unsupported "use of undef")
    | x => match x.float? .float with
      | some a => ret ((withFlags fm [a] (approx f a (s.ch 0))).elim .poison (.ofFloat .float))
      | none => throw (.unsupported s!"{f.ptx} of a non-float")
  | .f8x2ToF16x2 f, [x] => do ret (← cvtFromF8 f s.ch x)
  | .ffToF8x2 f, [x, y] => do ret (← cvtToF8 f s.ch x y)
  | .lifetime start, [x] => match x with
    | .ptr p =>
      if (m.block p).any fun b : Block => b.owner == .thread c.who.thread then
        pure (some (none, m.setLive p.block start))
      else throw (.unsupported "lifetime marker on memory the thread does not own")
    | .poison => pure (some (none, m))
    | _ => throw (.unsupported "lifetime marker on a non-pointer")
  | .reduceAnd _, [.vec xs] => match xs.mapM Val.bit? with
    | some bs => ret (.ofBool (bs.all id))
    | none => if xs.any (· matches .undef) then throw (.unsupported "use of undef") else ret .poison
  | .extract r _, [.vec xs, .bits _ k] => match r with
    | .vec n _ =>
      if k.toNat % n = 0 then
        ret (if k.toNat + n ≤ xs.length then .vec ((xs.drop k.toNat).take n) else fill .poison r)
      else throw (.unsupported "vector.extract at an index that is not a multiple of the \
        result's length")
    | _ => throw (.unsupported "vector.extract of a non-vector type")
  | .stepvector t, [] => match t with
    | .vec n (.int w) => ret (.vec ((List.range n).map fun j => .bits w (BitVec.ofNat w j)))
    | _ => throw (.unsupported "stepvector of a non-integer-vector type")
  | .griddepWait, [] | .griddepLaunch, [] | .cpAsyncCommit, [] | .cpAsyncWait false, [_]
  | .cpAsyncWait true, [] | .mbarrier .fenceInit, [] =>
    pure (some (none, m))
  | .countZeros lead _, [x, z] => do ret (← lanes (fun _ => countZeros lead z) x)
  | .prefetchTensormap, [x] =>
    let refuse (why : String) : Except Fault (Option (Option Val × Mem)) :=
      throw (.unsupported s!"this library gives prefetch.tensormap no meaning {why}")
    match x with
    | .ptr p =>
      if p.block = 0 then refuse "on a null pointer"
      else if (m.block p).any fun b : Block =>
          b.owner.admits c.who && b.live && b.space == 4 && 0 ≤ p.off && p.off < b.size then
        pure (some (none, m))
      else refuse "outside a live block of the constant space (address space 4), the .const \
        window, that the thread may access"
    | .poison => refuse "on poison"
    | .undef => throw (.unsupported "use of undef")
    | _ => throw (.unsupported "prefetch.tensormap of a non-pointer")
  | .trap, [] => throw (.abort "llvm.trap: the program aborts")
  | .barrier, _ | .shfl _, _ | .redux _, _ | .warp _, _ | .ldmatrix _, _ | .mma _, _ => pure none
  | .mbarrier .init, [_, _, l] =>
    -- the layout operand: `.layout::v0` (the word 0) only, as the importer reads it
    -- (`Intrinsic.layoutBad`)
    if (match l with | .bits _ b => b.toNat == 0 | _ => false) then pure none
    else throw (.unsupported "mbarrier.init with a layout operand other than the word 0 \
      (.layout::v0, the only mbarrier layout this library models; PTX ISA 9.5 section \
      9.7.15.16.12)")
  | .mbarrier .arrive, [_] | .mbarrier .arriveExpectTx, [_, _]
  | .mbarrier .cpArrive, [_] | .mbarrier .cpArriveNoinc, [_] => pure none
  | _, _ => throw (.unsupported "intrinsic call with ill-typed arguments")

/-- Intrinsic `i` on `args` gives a result that is not defined before any call-site fast-math
flag applies: the result LangRef's `nocreateundeforpoison` speaks of, "prior to application of
return attributes/metadata" (a call's `nnan` or `ninf` may still make the call's result
poison). -/
def ownUndef (c : Ctx) (s : Scope) (i : Intrinsic) (args : List Val) : Bool :=
  match intrinsic c s {} i args with
  | .ok (some (some v, _)) => !v.defined
  | _ => false

/-- The operations `Stmt.checkAtomic` admits (`add`, `and`, `or`, `xor`, `max`, `min`, `umax`,
`umin`): two updates by one of them commute (`rmw_comm`, MojoProof/Sem/Rmw.lean). -/
def _root_.MojoProof.LLVM.RmwOp.commutes : RmwOp → Bool
  | .add | .and | .or | .xor | .max | .min | .umax | .umin => true
  | _ => false

/-- A scalar of width `w`: bits of width `w`, poison or undef. -/
def Val.Scalar (w : Nat) (v : Val) : Prop := (∃ a, v = .bits w a) ∨ v = .poison ∨ v = .undef

/-- Whether a value is a scalar of width `w`, which `exec` checks of an `atomicrmw`'s operand. -/
instance (w : Nat) : DecidablePred (Val.Scalar w)
  | .bits w' a => if h : w' = w then isTrue (.inl ⟨h ▸ a, by subst h; rfl⟩)
    else isFalse (by simp [Val.Scalar, h])
  | .poison => isTrue (.inr (.inl rfl))
  | .undef => isTrue (.inr (.inr rfl))
  | .ptr _ | .vec _ | .agg _ => isFalse (by simp [Val.Scalar])

/-- `atomicrmw op` of the old value and the operand, integers of width `w`, for the operations
`Stmt.checkAtomic` admits. -/
def rmw (w : Nat) : RmwOp → Val → Val → Except Fault Val
  | .add => intBin w .add {}
  | .and => intBin w .and {}
  | .or => intBin w .or {}
  | .xor => intBin w .xor {}
  | .max => intMinMax true true
  | .min => intMinMax true false
  | .umax => intMinMax false true
  | .umin => intMinMax false false
  | _ => fun _ _ => throw (.unsupported "atomicrmw operation that Stmt.checkAtomic refuses")

/-- The pointer a memory access goes through: poison is undefined behavior. -/
def Val.addr? : Val → Except Fault Ptr
  | .ptr p => pure p
  | .poison => throw (.ub "memory access through poison")
  | .undef => throw (.unsupported "use of undef")
  | _ => throw (.unsupported "memory access through a non-pointer")

/-- The function calls `llvm.lifetime.start.p0` on register `r`, a call in any block, reachable or
not: the callee read by its name, as `Func.lifetimeOk` reads it, and not by the program's
intrinsics (LangRef, "Object Lifetime": an object whose `alloca` such a call names starts dead). -/
def lifetimeStarted (fn : Func) (r : Nat) : Bool :=
  fn.blocks.any fun b => b.stmts.any fun st => match st.inst with
    | .call _ _ (.fn g) [(.mk _ (.loc r'), _)] => r' == r && g == "llvm.lifetime.start.p0"
    | _ => false

/-- `Func.callsBad`'s declared targets: when it passes, the callee of each direct call among the
statements of `fn`, reachable or not, names a function of `md` (the first of that name is the one
the interpreter's call runs). -/
theorem _root_.MojoProof.LLVM.Func.callsBad_target {md : Module} {fn : Func}
    (h : fn.callsBad md = none) {b : LLVM.Block} (hb : b ∈ fn.blocks) {st : Stmt}
    (hs : st ∈ b.stmts) {fm ret args} {g : String} (hi : st.inst = .call fm ret (.fn g) args) :
    ∃ d, md.funcs.find? (·.name == g) = some d := by
  unfold Func.callsBad at h
  have h1 := List.findSome?_eq_none_iff.1 h b (Array.mem_toList_iff.2 hb)
  have h2 := List.findSome?_eq_none_iff.1 h1 st (Array.mem_toList_iff.2 hs)
  rw [hi] at h2
  dsimp only at h2
  cases hf : md.funcs.find? (·.name == g) with
  | none => rw [hf] at h2; cases h2
  | some d => exact ⟨d, rfl⟩

/-- The access kind and the metadata attachments of `st` are ones the semantics gives a meaning
to. A `volatile` load, store or `atomicrmw` is unsupported: LangRef ("Volatile Memory Accesses")
leaves its meaning to the target and lets it have target-specific effects, which the semantics
does not model. The metadata attachments must be `!invariant.load` and `!noundef` on a load
(`exec`); any other attachment, and any on another instruction (such as `!noundef`, `!range` or
`!nonnull` on a `phi`, LangRef "phi"), is unsupported. -/
def _root_.MojoProof.LLVM.Stmt.checkMd (st : Stmt) : Except Fault Unit := do
  if st.inst matches .load true .. | .store true .. | .atomicrmw true .. then
    throw (.unsupported "volatile access")
  for (k, _) in st.md do
    unless st.inst matches .load .. && (k == "invariant.load" || k == "noundef") do
      throw (.unsupported s!"metadata !{k}")

/-- **An `!invariant.load` or `!noundef` attachment of a function the start admits names the empty
node**, for all maps of metadata nodes `nodes`, functions `fn`, blocks `b` of `fn`, statements
`st` of `b` and attachments `(k, n)` of `st` named `invariant.load` or `noundef`: when
`Func.loadMdBad nodes fn` is `none` (the importer's and the start's rule, through `Module.mdBad`
in `Module.check` and `Func.check`, at the map of `MD.index`), `nodes` maps `n` to `!{}`. So the
step, which reads the attachment by its name (`exec`'s `load`), applies the promise only where
LangRef's "'load' Instruction" gives it: at "a single metadata name <empty_node> corresponding to
a metadata node with no entries". -/
theorem _root_.MojoProof.LLVM.Func.loadMd_empty {nodes : Std.TreeMap Nat MD} {fn : Func}
    (h : fn.loadMdBad nodes = none) {b : LLVM.Block} (hb : b ∈ fn.blocks.toList) {st : Stmt}
    (hs : st ∈ b.stmts.toList) {k : String} {n : Nat} (hk : (k, n) ∈ st.md)
    (hn : k = "invariant.load" ∨ k = "noundef") :
    nodes[n]? = some (.node []) := by
  have h1 := List.findSome?_eq_none_iff.1 (List.findSome?_eq_none_iff.1 h b hb) st hs
  simp only [Option.orElse_eq_orElse, Option.orElse_eq_or, Option.or_eq_none_iff] at h1
  have h3 := List.findSome?_eq_none_iff.1 h1.2 (k, n) hk
  revert h3
  rcases hn with rfl | rfl <;> cases nodes[n]? with
  | none => simp
  | some d =>
    simp only [Option.or_eq_none_iff]
    rcases d with _ | _ | _ | _ | ⟨_, _⟩ <;> simp

/-- The earlier statement, at the index of `mds` (`MD.index`, `MD.index_get`). -/
example {mds : Array (Nat × MD)} {fn : Func}
    (h : fn.loadMdBad (MD.index mds.toList).1 = none) {b : LLVM.Block}
    (hb : b ∈ fn.blocks.toList) {st : Stmt}
    (hs : st ∈ b.stmts.toList) {k : String} {n : Nat} (hk : (k, n) ∈ st.md)
    (hn : k = "invariant.load" ∨ k = "noundef") :
    ∃ n', mds.toList.find? (·.1 == n) = some (n', .node []) := by
  have h' := Func.loadMd_empty h hb hs hk hn
  rw [MD.index_get] at h'
  obtain ⟨⟨n', d⟩, he, rfl⟩ := Option.map_eq_some_iff.1 h'
  exact ⟨n', he⟩

/-- The `atomicrmw`s the semantics admits: of an integer type
whose width is a power of two of at least 8 (LangRef, `atomicrmw`, Arguments; so the number of bytes
determines the type), with a commutative and associative operation (`add`, `and`, `or`, `xor`,
`max`, `min`, `umax`, `umin`), and with a result that function `fn` does not use. Two such updates
of one location by the same operation and size give the same memory in either order (`rmw_comm` for
the values, MojoProof/Sem/Rmw.lean; `Access.conflict` exempts two updates of the same bytes by one
operation exactly when `RmwOp.commutes` holds of it).
Unsupported: float operations (`fadd`, `fsub`, `fmax`, `fmin`; rounding makes the result depend on
the order), `xchg` and `nand` (two updates do not commute), `sub`, and a used result (the old value
depends on the order). `sub` commutes too (`(v - x) - y = (v - y) - x`) but is not among the
admitted operations (`RmwOp.commutes`). Other statements pass. The importer (`Module.check`, by
`Func.rmwBad` at the pointer sizes of the layout it parses) and the start (`Func.check`, by
`Func.rmwBad` with no layout: it reads none and gives every pointer 0 bits, so it refuses every
pointer or pointer-vector operand, this library's restriction) refuse every width LangRef refuses
before this runs; the width test stays here because `exec` runs this on every frame, one built
without a start included, and `Stmt.checkAtomic_int` reads it. -/
def _root_.MojoProof.LLVM.Stmt.checkAtomic (fn : Func) (st : Stmt) : Except Fault Unit := do
  let .atomicrmw _ op _ (.mk t _) _ _ _ := st.inst | pure ()
  if op matches .fadd | .fsub | .fmax | .fmin then
    throw (.unsupported "float atomicrmw (rounding makes it depend on the order)")
  if op matches .sub then
    throw (.unsupported "atomicrmw sub (not in the admitted operations)")
  unless op.commutes do
    throw (.unsupported "atomicrmw xchg or nand (two updates do not commute)")
  let .int w := t | throw (.unsupported "atomicrmw of a non-integer type")
  unless 8 ≤ w && w.nextPowerOfTwo == w do
    throw (.unsupported "atomicrmw width not a power of two of at least 8 (LangRef)")
  if st.res.any fn.uses then
    throw (.unsupported "atomicrmw whose result is used (it depends on the order)")

/-- The fault of a load from block `b`, which faulted with `e`, by a frame whose call stack's
`alloca`s (its own and those of the frames below it, `Frame.outer`) made the blocks `allocas`,
the load carrying `!noundef` if `noundef`: for a dead block (`Mem.check`) that is one of them
(dead only outside its lifetime, as the frame that made it has not returned: LangRef, "Object
Lifetime", makes that load poison), undefined behavior for a `!noundef` load (LangRef, "'load'
Instruction": a `!noundef` load whose value "isn't well defined" is undefined behavior, its result
used or not), else unsupported (the semantics does not give the poison); for another dead block,
undefined behavior (a block reclaimed when its frame returned, or a block no `alloca` made); every
other fault `e` itself. -/
def deadLoad (allocas : List Nat) (b : Nat) (noundef : Bool) : Fault → Fault
  | .ub "access to a dead block" =>
    if allocas.contains b then
      if noundef then .ub "noundef load from an alloca outside its lifetime"
      else .unsupported "load from an alloca outside its lifetime (poison in LLVM)"
    else .ub "access to a dead block"
  | e => e

/-- The scope of a frame at step `k`. -/
def Ctx.scope (c : Ctx) (m : Mem) (f : Frame) (k : Nat) : Scope :=
  ⟨c.prog.layout, m, c.globals, f.regs, fun i => c.oracle (Nat.pair k i)⟩

/-- The `fmul contract` operands (`Frame.prods`) of the result of a `select` of type `t` on
condition `c` whose arms have the operands `p` and `q` (`none` for an arm that is no `fmul
contract` result). LangRef ("Fast-Math Flags", Rewrite-based flags; "'select' Instruction")
lets LLVM remove a `select` whose condition it knows, or sink an `fadd` into both arms, and then
fuse, so the result carries its chosen arm's operands: on a scalar condition, those of the arm
bit 0 of `c` picks (`none` on `poison` or another value: no arm is chosen); on a vector
condition, lane by lane (`selectV` on the two arms' operand vectors), where an arm with no
operands gives `poison` lanes, which no float operation reads as factors (`floatBin`'s `prod`:
no float, no fusion), so each lane fuses with its own arm's factors only and the record stays one
per register. `none` when both arms have none, when `selectV` faults on the operand vectors, or
when `t` is no floating-point type (`Ty.floating`): an `fmul contract` result is a float scalar
or vector, and the importer refuses a register written at another type than its definition's,
so no arm of such a `select` has operands. The record never faults: `exec` faults on what the
values give alone. -/
def selectProd (t : Ty) (c : Val) (p q : Option (Val × Val)) : Option (Val × Val) :=
  if !t.floating then none
  else match c with
    | .bits _ x => if x.getLsbD 0 then p else q
    | .vec _ =>
      if p.isNone && q.isNone then none
      else
        let d := (fill .poison t, fill .poison t)
        do pure ((← (selectV t c (p.getD d).1 (q.getD d).1).toOption),
          (← (selectV t c (p.getD d).2 (q.getD d).2).toOption))
    | _ => none

/-- The `fmul contract` operands frame `f` records for operand `a`, as `exec` reads them: a
register's (`Frame.prods`), `none` for every other operand. -/
def Frame.prodOf (f : Frame) : Value → Option (Val × Val)
  | .loc r => f.prods r
  | _ => none

/-- `selectProd` of two arms with no `fmul contract` operands is `none`, for every type and
condition. -/
theorem selectProd_none (t : Ty) (c : Val) : selectProd t c none none = none := by
  unfold selectProd
  split
  · rfl
  · split <;> simp

/-- `selectProd` of a `select` whose type is no floating-point type (`Ty.floating`) is `none`,
for every condition and arms. -/
theorem selectProd_of_floating {t : Ty} (h : t.floating = false) (c : Val)
    (p q : Option (Val × Val)) : selectProd t c p q = none := by
  simp [selectProd, h]

/-- Whether a call of function `fn`, named `g`, of module `md`, is a call of a float intrinsic,
as `exec` reads it before it admits a call's fast-math flags: `fn` is a declaration (no blocks),
and the member the intrinsics `r` give `g` is one `Func.check` accepts for `fn` against `md` (so
the member `fn` declares, `Func.declares`, among the rest), and is `maxnum`, `minnum`,
`rsqrt.approx`, `rcp.approx` or an approximate function (`Approx`). -/
def _root_.MojoProof.LLVM.Func.floatCall (fn : Func) (md : Module) (r : List (String × Intrinsic))
    (g : String) : Bool :=
  fn.blocks.isEmpty && (r.lookup g).any fun (i : Intrinsic) =>
    (fn.check md (some i)).isOk && (i matches .fminmax .. | .rsqrtApprox | .rcpApprox | .approx _)

/-- The effect of statement `st` of frame `f` with scope `s` at step `k`; an `alloca` makes block
number `m.fresh` of the thread and `k` (unsupported if that number is in use, so no block is
overwritten), of the alignment `Layout.alignOf` gives, at the addresses `place` makes of the
choices `c.addr (Nat.pair k 0)` (in the alloca space, nonzero when that is space 0) and
`c.addr (Nat.pair k 1)` (in the generic space, nonzero), so no access through a pointer of space
0 meets its bytes at address 0 when the lowest nonzero aligned address is `placed`. A call of a
function with blocks runs its body and a call of a declaration its intrinsic; the importer and the
start of every function (`Module.check`, `Func.check`) refuse a module with a function with blocks
named in the namespace `llvm.` (`Func.reservedBad`; LangRef, "Intrinsic Functions": "you cannot
define the body of intrinsic functions"), so a call to an intrinsic's name never runs a body the
module wrote. Once it finds its callee, before it evaluates an argument and
before it reads its callee's kind, a call that `Func.callPreBad` refuses is unsupported, by its
message: fast-math flags on a result that is no
floating-point type (`FastMath.resultBad`; LangRef, "'call' Instruction": "Fast-math flags are
only valid for calls that return supported floating-point types"), written types that are not the
callee's signature (`Func.callTypeBad`; LangRef, same section: "If the callee refers to an
intrinsic function, the signature of the call must match the signature of the callee", for other
callees this library's restriction), or an argument that is no constant (`Value.immargOk`) at a
position where the callee takes one (`Func.immAt`: the recognizer's `Intrinsic.imm` positions
whatever the declaration says, and its `immarg` parameters), or arguments whose attributes the
callee refuses (`Func.callBad`, the importer's definition: a callee of another calling convention,
a call-site attribute set no signature admits, ABI attributes that differ between the call and
the callee), for a declaration as for a defined function. These checks stay, for programs not made
by the importer and frames whose function no start checked; for an imported program they never
fail, since the importer refuses each such call in every block (`Module.check`), and the start of
the calling function too (`Func.staticBad`, `Func.callsBad`, in `Func.check`). Then a call with a
fast-math flag is unsupported unless its flags are `nnan` and `ninf` only and its callee a
declaration whose member in the program's intrinsics is `maxnum`, `minnum`, `rsqrt.approx`,
`rcp.approx` or an approximate function (`Approx`) and
one `Func.check` accepts for the declaration (`Func.floatCall`; the dispatch checks it so again
before it runs the member); the program's intrinsics are not read for a defined callee, and are
read for a declaration only through that check. A
call-site attribute other than `noundef` is unsupported, and so is a call of a defined function
with a `byval` parameter or a fast-math flag. So the program's intrinsics decide neither whether
a defined function's call runs nor what it does, and at a call with a fast-math flag an entry
that is not the member its declaration declares raises the fault no entry raises, before an
argument's attributes are applied. A `phi` here, after the block's first other
statement, is unsupported; the importer refuses it in every block (`Func.cfgBad`). -/
def exec (c : Ctx) (s : Scope) (k : Nat) (f : Frame) (st : Stmt) : Except Fault Eff := do
  let l := c.prog.layout
  let m := s.mem
  let ev := evalV s
  let nextP (v : Val) (prod : Option (Val × Val)) : Except Fault Eff :=
    pure (.next { f.set st.res (some v) prod with pc := f.pc + 1 } m)
  let next (v : Val) := nextP v none
  let laneOf (p : Option (Val × Val)) (i : Nat) := p.map fun (u, v) => (u.lane i, v.lane i)
  st.checkMd
  match st.inst with
  | .bin op fl t a b =>
    next (← lanes2 (fun _ => intBin (l.scalarBits t.elt) op fl) (← ev t a) (← ev t b))
  | .fbin op fm t a b => match t.elt with
    | .fp ft => do
      let x ← ev t a
      let y ← ev t b
      let r ← lanes2 (fun i u v =>
        floatBin ft op fm u v (laneOf (f.prodOf a) i) (laneOf (f.prodOf b) i) (s.ch i)) x y
      nextP r (if op == .fmul && fm.contract then some (x, y) else none)
    | _ => throw (.unsupported "float operator on non-floats")
  | .fneg fm (.mk t a) => next (← fnegV fm t (← ev t a))
  | .icmp p t a b => next (← icmpV l m p t (← ev t a) (← ev t b))
  | .fcmp fm p t a b => next (← fcmpV fm p t (← ev t a) (← ev t b))
  | .cast op (.mk t a) ty => next (← castV l m op t (← ev t a) ty s.ch)
  | .select _ (.mk ct c') (.mk t a) (.mk _ b) => do
    let x ← ev ct c'
    nextP (← selectV t x (← ev t a) (← ev t b)) (selectProd t x (f.prodOf a) (f.prodOf b))
  | .phi _ _ => throw (.unsupported "phi after a non-phi instruction")
  | .alloca t cnt al => do
    let n ← match cnt with
      | none => pure 1
      | some (.mk ct cv) => match ← ev ct cv with
        | .bits _ b => pure b.toNat
        | _ => throw (.unsupported "alloca count that is not a number")
    let live := !(st.res.any (lifetimeStarted f.fn))
    let b := m.fresh c.who.thread k
    if (m.blocks b).isSome then throw (.unsupported "alloca number in use")
    if !l.allocaFits t al n then throw (.ub (allocaMsg l t al n))
    let (m', b) :=
      m.alloc l l.allocaSpace (n * l.size t) (l.alignOf al t) live false (.thread c.who.thread)
        (place (l.ptr l.allocaSpace).1 (l.alignOf al t) (n * l.size t) (l.allocaSpace == 0)
          (c.addr (Nat.pair k 0)))
        (place (l.ptr 0).1 (l.alignOf al t) (n * l.size t) true (c.addr (Nat.pair k 1)))
        (num := some b)
    pure (.next { f.set st.res (some (.ptr ⟨b, 0⟩)) none with
      pc := f.pc + 1, allocas := b :: f.allocas } m')
  | .load _ t (.mk (.ptr a) p) al => do
    let q ← (← ev (.ptr a) p).addr?
    let v ← match m.load l c.who a t q (some (l.alignOf al t)) with
      | .ok v => pure v
      | .error e =>
        .error (deadLoad (f.allocas ++ f.outer) q.block (st.md.any (·.1 == "noundef")) e)
    if st.md.any (·.1 == "noundef") && !v.defined then throw (.ub "noundef load not defined")
    let inv := st.md.any (·.1 == "invariant.load")
    pure (.next { f.set st.res (some v) none with pc := f.pc + 1 }
      (m.log (.access ⟨c.who, q, l.stored t, false, none, inv⟩)))
  | .store _ (.mk t v) (.mk (.ptr a) p) al => do
    let x ← ev t v
    let m' ← m.store l c.who a t x (← (← ev (.ptr a) p).addr?) (some (l.alignOf al t))
    pure (.next { f with pc := f.pc + 1 } m')
  | .gep fl src (.mk (.ptr a) b) idx => do
    next (← gep l m fl src a (← evalTVs s idx) (← ev (.ptr a) b))
  | .extractvalue (.mk t a) is => next (← extractV (← ev t a) is)
  | .insertvalue (.mk t a) (.mk te e) is => next (← insertV (← ev t a) (← ev te e) is)
  | .extractelement (.mk t v) i => next (← extractE t (← ev t v) (← evalTV s i))
  | .insertelement (.mk t v) e i => next (← insertE t (← ev t v) (← evalTV s e) (← evalTV s i))
  | .shufflevector (.mk t a) b mk => next (← shuffleV t (← ev t a) (← evalTV s b) (← evalTV s mk))
  | .call fm ret (.fn g) args => do
    let some fn := c.prog.module.funcs.find? (·.name == g)
      | throw (.unsupported s!"call to unknown function @{g}")
    match fn.callPreBad fm ret args with
    | some r => throw (.unsupported r)
    | none => pure ()
    let vs ← args.mapM fun (tv, _) => evalTV s tv
    unless fm == {} ||
        fn.floatCall c.prog.module c.prog.intrinsics g &&
          fm == { nnan := fm.nnan, ninf := fm.ninf } do
      throw (.unsupported "fast-math flags on a call other than nnan/ninf on a float intrinsic")
    unless args.all (·.2.all (· == .flag "noundef")) do
      throw (.unsupported "call-site attribute other than noundef")
    let vs ← ((fn.params.zip vs).zip args).mapM fun ((p, v), (_, as)) =>
      withAttrs l m p.ty (p.attrs ++ as) v
    if !fn.blocks.isEmpty then
      if fn.params.any (·.attrs.any (· matches .ty "byval" _)) || fm != {} then
        throw (.unsupported "a call of a defined function with a byval parameter or fast-math \
          flags")
      return .call fn vs
    let some i := c.prog.intrinsics.lookup g | throw (.unsupported s!"no intrinsic @{g}")
    fn.check c.prog.module i
    match ← intrinsic c s fm i vs with
    | none => return .wait i vs fn
    | some (v, m') => do
      if (fn.attrs c.prog.module).contains (.flag "nocreateundeforpoison") &&
          vs.all Val.defined && ownUndef c s i vs then
        throw (.ub "nocreateundeforpoison result not defined")
      let v ← v.mapM (withAttrs l m' fn.ret fn.retAttrs)
      return .next { f.set st.res v none with pc := f.pc + 1 } m'
  | .atomicrmw _ op (.mk (.ptr a) p) (.mk t v) sc ord al => do
    unless sc.isNone && ord == .seqCst do
      throw (.unsupported "atomicrmw other than seq_cst at system scope")
    st.checkAtomic f.fn
    let q ← (← ev (.ptr a) p).addr?
    let x ← ev t v
    unless decide (x.Scalar (l.scalarBits t)) do
      throw (.unsupported "atomicrmw operand that is not a scalar of its type")
    let align := some (al.getD (l.storeSize t))
    let old ← m.load l c.who a t q align
    let m := m.log (.access ⟨c.who, q, l.stored t, false, some op, false⟩)
    let m' ← m.store l c.who a t (← rmw (l.scalarBits t) op old x) q align (some op)
    pure (.next { f with pc := f.pc + 1 } m')
  | .fence _ _ => pure (.next { f with pc := f.pc + 1 } m)
  | _ => throw (.unsupported "instruction form")

/-- Frame `f` entering block `dest` from its current block: the `phi`s at the head of `dest`
take, together, their values for the edge from the current block. -/
def enter (s : Scope) (f : Frame) (dest : Nat) : Except Fault Frame := do
  let some b := f.fn.blocks.find? (·.label == dest)
    | throw (.unsupported s!"no block %{f.fn.names.getD dest ""}")
  let phis := b.stmts.toList.takeWhile (·.inst matches .phi _ _)
  let vals ← phis.mapM fun st => do
    st.checkMd
    match st.inst with
    | .phi t inc => match inc.find? (·.2 == f.label) with
      | some (v, _) => evalV s t v
      | none => throw (.unsupported "phi without the incoming edge")
    | _ => throw (.unsupported "phi")
  let f := (phis.zip vals).foldl (fun f (st, v) => f.set st.res (some v) none) f
  return { f with label := dest, pc := phis.length }

/-- The decision recorded when a thread leaves block `u` for block `v` by terminator `tm`:
`[(u, v)]` for a conditional branch whose two targets are distinct blocks and for every `switch`
(one with no case, or whose cases all go to its default, included), `[]` for every other
terminator (`br`, a conditional branch whose two targets are one block, `ret`, `unreachable`).
`step` puts it before the frame's trace (`Frame.decided`, `Frame.branched`, `Frame.switched`). -/
def _root_.MojoProof.LLVM.Term.dec : Term → Nat → Nat → List (Nat × Nat)
  | .condBr _ d e, u, v => if d = e then [] else [(u, v)]
  | .switch .., u, v => [(u, v)]
  | _, _, _ => []

/-- The decisions of frame `f` after its conditional branch to `d` or `e` took `dest`: the
decision of that branch's edge from `f`'s block to `dest` (`Term.dec`, which does not read the
branch's condition) before `f.trace`. -/
def Frame.decided (f : Frame) (d e dest : Nat) : List (Nat × Nat) :=
  (Term.condBr default d e).dec f.label dest ++ f.trace

/-- `Frame.decided`'s value: the block's label and `dest` before `f.trace`, or `f.trace` when `d`
and `e` are one block (the branch decides nothing, as an unconditional one). -/
theorem Frame.decided_eq (f : Frame) (d e dest : Nat) :
    f.decided d e dest = if d = e then f.trace else (f.label, dest) :: f.trace := by
  simp only [Frame.decided, Term.dec]
  split <;> rfl

/-- Frame `v`, which frame `f`'s conditional branch to `d` or `e` entered (`enter`), with `f`'s
decisions and this one (`Frame.decided`, the block taken being `v`'s). -/
def Frame.branched (f : Frame) (d e : Nat) (v : Frame) : Frame :=
  { v with trace := f.decided d e v.label }

/-- Frame `v`, which frame `f`'s `switch` entered (`enter`), with `f`'s decisions and this one
(the decision of a `switch`'s edge from `f`'s block to `v`'s, `Term.dec`, which reads none of the
`switch`'s operands, before `f.trace`). -/
def Frame.switched (f v : Frame) : Frame :=
  { v with trace := (Term.switch default default 0 []).dec f.label v.label ++ f.trace }

/-- `Frame.switched`'s value: the block's label and `v`'s before `f.trace`. -/
theorem Frame.switched_eq (f v : Frame) :
    f.switched v = { v with trace := (f.label, v.label) :: f.trace } := rfl

/-- The blocks, by position, from which a path along the successors `succ` reaches one of the
blocks `starts` without entering block `avoid` (a start that is `avoid` is dropped): a backward
search over the predecessors `preds` of `nb` blocks, each block marked at most once. -/
def reachBack (preds : Array (List Nat)) (nb : Nat) (starts : List Nat) (avoid : Option Nat) :
    Array Bool := Id.run do
  let starts := starts.filter (some · != avoid)
  let mut seen : Array Bool :=
    starts.foldl (fun a i => a.setIfInBounds i true) (Array.replicate nb false)
  let mut todo := starts
  for _ in [0:nb + starts.length + 1] do
    match todo with
    | [] => break
    | x :: rest =>
      todo := rest
      for p in preds.getD x [] do
        if some p != avoid && !seen.getD p false then
          seen := seen.setIfInBounds p true
          todo := p :: todo
  return seen

/-- The predecessors of each block of the graph `succ` (each block's successors, by position):
block `j`'s list holds every `i` with `j` in `succ[i]`, once per such edge, the last such `i`
first. -/
def predsOf (succ : Array (List Nat)) : Array (List Nat) := Id.run do
  let mut preds : Array (List Nat) := Array.replicate succ.size []
  for i in [0:succ.size] do
    for j in succ.getD i [] do
      preds := preds.modify j (i :: ·)
  return preds

/-- The control dependences, by position, of block `b0` in the graph `succ` (each block's
successors, by position): the blocks on whose terminator `b0` is control dependent, and those on
which theirs are, iterated. Block `b` is control dependent on the terminator of block `a` when
`b` post-dominates a successor of `a` and does not strictly post-dominate `a`, the exits being
the blocks with no successor and the blocks from which none is reachable (a loop with no way
out), which counts more dependences, not fewer, there. `b` post-dominates `x` when `x` is `b` or
no exit is reachable from `x` without passing `b` (`reachBack`). Each closure step looks at
every block; the closure adds each block once. -/
def depsIn (succ : Array (List Nat)) (b0 : Nat) : List Nat := Id.run do
  let nb := succ.size
  let preds := predsOf succ
  let ends := (List.range nb).filter fun i => (succ.getD i []).isEmpty
  let live := reachBack preds nb ends none
  let exits := (List.range nb).filter fun i => (succ.getD i []).isEmpty || !live.getD i false
  let direct (b : Nat) : List Nat :=
    let esc := reachBack preds nb exits (some b)
    (List.range nb).filter fun a =>
      (a == b || esc.getD a false) && (succ.getD a []).any fun s => s == b || !esc.getD s false
  let mut seen : Array Bool := Array.replicate nb false
  let mut todo : List Nat := [b0]
  let mut out : List Nat := []
  for _ in [0:nb + 2] do
    match todo with
    | [] => break
    | b :: rest =>
      todo := rest
      for a in direct b do
        if !seen.getD a false then
          seen := seen.setIfInBounds a true
          out := a :: out
          todo := a :: todo
  return out

/-- The cycle of block `b` in the graph `succ` (each block's successors, by position), without
dominators: each block's membership, by position, and the cycle's entries. The cycle is the set of
blocks reachable from `b` from which `b` is reachable (`reachBack` both ways), if `b` has a
successor in it (a self-loop included); its entries are its blocks with a predecessor outside it
in `succ`, and block 0 (the function's entry block) if it is in it, or `b` alone if it has none.
When `b` is in no cycle: no block and no entry. Every block with an edge counts as a
predecessor here; `ctrlScan` passes the reachable graph, in which a block the entry block does
not reach has no successor, so is nobody's predecessor. A cycle with more than one entry is
flagged by `ctrlScan`, and the release of an aligned collective call in it is refused
(`Func.irreducible`). -/
def cycleOf (succ : Array (List Nat)) (b : Nat) : Array Bool × List Nat :=
  let preds := predsOf succ
  let fwd := reachBack succ succ.size [b] none
  let bwd := reachBack preds succ.size [b] none
  let inC (i : Nat) : Bool := fwd.getD i false && bwd.getD i false
  if (succ.getD b []).any inC then
    let ent := (List.range succ.size).filter fun i =>
      inC i && (i == 0 || (preds.getD i []).any (!inC ·))
    ((List.range succ.size).toArray.map inC, if ent.isEmpty then [b] else ent)
  else (#[], [])

/-- One round of cutting the cycle that contains block `b` in the graph `succ` (each block's
successors, by position) at its entries (`cycleOf`): every edge from a block of the cycle to one
of its entries is redirected to a new block of no successor at position `succ.size`; `succ`
itself when `b` is in no cycle. A round that cuts redirects at least one edge between blocks of
`succ` (the last edge of a path in the cycle from `b` to an entry), and one with several entries
(an irreducible cycle) cuts the edges into each of them; no release relies on the conditions of a
block whose cycle has several entries at some round (`ctrlScan`'s flag, `Func.irreducible`). -/
def cutCycles (succ : Array (List Nat)) (b : Nat) : Array (List Nat) :=
  let (inC, ent) := cycleOf succ b
  if ent.isEmpty then succ else
    (succ.mapIdx fun i ds =>
      if inC.getD i false then ds.map fun d => if ent.contains d then succ.size else d else ds).push []

/-- The walk of the rounds for the block labelled `l` in the graph `cfg` (each block's label and
its terminator's destinations, `Term.dests`; labels below `n`): its conditions, as labels, each
once, at its first place, and whether the block is in a cycle with more than one entry at some
round. The graph walked is `cfg`'s reachable graph: each block's successors, by position, for the
blocks that the first block of `cfg` (position 0, the function's entry block) reaches
(`reachBack` along the successors), and no successor for the others, so a block that the entry
block does not reach is no predecessor of an entry, and no condition. The conditions are the
block's control dependences in that graph (`depsIn`), then, round by round while the block is in
a cycle of the round's graph (the first round's graph is the reachable graph, each next one the
last one with the block's cycle cut at its entries, `cutCycles`), its control dependences in the
cut graph (`depsIn`). The flag is set when a round's cycle has more than one entry (`cycleOf`,
the function's entry block counting as one). The rounds stop when the block is in no cycle, after
at most one more round than the reachable graph has edges, each round redirecting at least one of
them. A label with no block, and a block that the entry block does not reach, has no condition and
no flag. -/
def ctrlScan (n : Nat) (cfg : Array (Nat × List Nat)) (l : Nat) : List Nat × Bool :=
  let pos : Array (Option Nat) := cfg.zipIdx.foldl (init := Array.replicate n none)
    fun a (b, i) => a.setIfInBounds b.1 (some i)
  let all : Array (List Nat) := cfg.map fun b => b.2.filterMap fun d => (pos[d]?).join
  let reach := reachBack all all.size [0] none
  let succ : Array (List Nat) := all.mapIdx fun i ds => if reach.getD i false then ds else []
  match (pos[l]?).join with
  | none => ([], false)
  | some b0 => Id.run do
    let mut g := succ
    let mut ds := depsIn succ b0
    let mut multi := false
    for _ in [0:succ.foldl (· + ·.length) 1] do
      let (_, ent) := cycleOf g b0
      if ent.isEmpty then break
      if ent.length > 1 then multi := true
      g := cutCycles g b0
      for a in depsIn g b0 do
        if !ds.contains a then ds := ds ++ [a]
    return (ds.filterMap fun a => (cfg[a]?).map (·.1), multi)

/-- The conditions of the block labelled `l` in the graph `cfg` (each block's label and its
terminator's destinations, `Term.dests`; labels below `n`), as labels, each once, at its first
place: the first component of `ctrlScan`, its control dependences in `cfg`'s reachable graph (the
blocks the entry block reaches, with their edges; `depsIn`) and, round by round while the block
is in a cycle of the round's graph, its control dependences in the round's cut graph
(`cutCycles`, which cuts the edges into the cycle's entries).

A cut graph's control dependences are the branches at which a thread chose to go around a cycle
that contains the block again before it reached the block, which the reachable graph's can miss:
in `h: if p then b else h`, `b: ...; if q then ret else h`, block `b` post-dominates `h`, so `h`
is no control dependence of `b` in that graph (`b` is its own), but it is one once the edges
`h -> h` and `b -> h` into the cycle's entry `h` are cut. Every round's graph counts, not only the
last's: in `H: br J`, `J: br B`, `B: ...; if q then ret else A`, `A: if p then H else J` (the
outer cycle entered at `H`, the inner one at `J`), `A` is a control dependence of `B` once
`A -> H` is cut, and no longer once the next round cuts `A -> J`. These are compared at a block
whose cycles, in the reachable graph and in every round's cut graph, each have one entry; at a
block in a cycle with several entries at some round the release is refused instead, whatever the
decisions (`Func.irreducible`, `Grid.fire`), so no condition of such a cycle is relied on. A
block in no cycle has its control dependences only. A label with no block, and a block that the
entry block does not reach, has none. This is this library's rule, not LLVM's convergence model.

That these conditions suffice in a cycle with one entry at every round is tested, not proved: for
every graph of at most 4 blocks and an exit (each block with one or two successors), and of 5
blocks and an exit with the entry block fixed and the site at block 0 or 1 (one graph per renaming
of the others), every block in a cycle as the site, and every path of at most 8 edges from the
entry block to it, two paths that reach it equally often with the same decisions at its conditions
reach it at the same iteration of each cycle that contains it, the cycles taken one inside the
other as each is cut at its entries (an iteration: the edges into the cycle's entries since the
path last entered it from outside; an entry: a block of the cycle with a predecessor outside it
that the entry block reaches, or the entry block), except where the release is refused. No
theorem relates `ctrlDepsOf` to iteration counts. -/
def ctrlDepsOf (n : Nat) (cfg : Array (Nat × List Nat)) (l : Nat) : List Nat :=
  (ctrlScan n cfg l).1

/-- The conditions of the block labelled `l` of function `fn`, as labels (`ctrlDepsOf` on its
blocks' labels and destinations): its control dependences in `fn`'s reachable graph, and those it
has in each round's graph as the cycles that contain it are cut at their entries. These are the
branches and switches whose decisions the release of an aligned collective call in that block
compares (`Thread.conds`, `Grid.fire`), at a block in no cycle with several entries, in the
reachable graph or in any round's cut graph; at a block in one, the release is refused whatever
the decisions (`Func.irreducible`). -/
def _root_.MojoProof.LLVM.Func.ctrlDeps (fn : Func) (l : Nat) : List Nat :=
  ctrlDepsOf fn.names.size (fn.blocks.map fun b => (b.label, b.term.dests)) l

/-- Whether the block labelled `l` of function `fn` is in a cycle with more than one entry in
`fn`'s reachable graph (the blocks its entry block reaches, with their edges) or in some round's
cut graph: `ctrlScan`'s flag, the function's entry block counting as one entry and a block that
the entry block does not reach as nobody's predecessor; `false` for a label with no block and for
a block that the entry block does not reach. The release of an aligned collective call in such a
block, or in a function called from such a block, is refused whatever the decisions
(`Thread.irreducibleAt`, `Grid.fire`, `mmaRes`): this library's restriction, not undefined
behavior. -/
def _root_.MojoProof.LLVM.Func.irreducible (fn : Func) (l : Nat) : Bool :=
  (ctrlScan fn.names.size (fn.blocks.map fun b => (b.label, b.term.dests)) l).2

/-- The conditions of each frame of thread `t`, innermost first: those of its current block
(`Func.ctrlDeps`: its control dependences, and those it has as the cycles that contain it are cut
at their entries); for a frame below the top, the block of its call. The release compares the
decisions at these only when no frame's block is in a cycle with several entries
(`Thread.irreducibleAt`); otherwise it is refused. -/
def Thread.conds (t : Thread) : List (List Nat) :=
  t.frames.map fun f => f.fn.ctrlDeps f.label

/-- The function name and block name of the first frame of thread `t`, innermost first, whose
block is in a cycle with several entries, in its function's reachable graph or in some round's
cut graph (`Func.irreducible`; for a frame below the top, the block of its call), or `none`. An
aligned collective call is not released at a thread for which this is not `none` (`Grid.fire`,
`mmaRes`), whatever the participants' decisions. -/
def Thread.irreducibleAt (t : Thread) : Option (String × String) :=
  t.frames.findSome? fun f =>
    if f.fn.irreducible f.label then some (f.fn.name, f.fn.names.getD f.label "") else none

/-- Frames `fs`, innermost first, each as its function's name, block, position and the decisions
of its trace (`Frame.trace`) at the blocks of `cs`'s entry for it (none past `cs`'s end). -/
def Frame.ctrls : List Frame → List (List Nat) → List (String × Nat × Nat × List (Nat × Nat))
  | [], _ => []
  | f :: fs, cs => (f.fn.name, f.label, f.pc, f.trace.filter fun e => (cs.headD []).contains e.1) ::
      Frame.ctrls fs cs.tail

/-- Thread `t`'s frames with their decisions at the conditions `cs` (`Frame.ctrls`). -/
def Thread.ctrlAt (cs : List (List Nat)) (t : Thread) :
    List (String × Nat × Nat × List (Nat × Nat)) :=
  Frame.ctrls t.frames cs

/-- How many of frame `f`'s calls (`Frame.calls`) are at its current position: for a frame below
the top of a thread's stack, whose position is the call it waits on, the number of that call
among the calls the frame made there, itself counted. -/
def Frame.callNo (f : Frame) : Nat :=
  f.calls.count (f.label, f.pc)

/-- Thread `t`'s frames with their decisions at their own conditions (`Thread.ctrlAt` at
`Thread.conds`), and the number of the current call of each frame below the top, innermost first
(`Frame.callNo`): at the release of an aligned collective every participant's must be the waiting
thread's (`Grid.fire`, `mmaRes`). Equal values give the same function names, blocks and
positions, frame by frame, so, for threads of one program, the same conditions, and at them the
same decisions; and, at each frame below the top, the same number of calls made at the call's
position, so threads at different trips of a caller's loop whose trips no decision at the call's
conditions tells apart (an unconditional loop) differ. The top frame's visits of its position are
not counted. One value per thread, the comparison is the same from every participant. -/
def Thread.decisions (t : Thread) : List (String × Nat × Nat × List (Nat × Nat)) × List Nat :=
  (t.ctrlAt t.conds, t.frames.tail.map Frame.callNo)

/-- Equality of two values of `Thread.decisions`' type is decidable, component by component (the
release's comparison, `Grid.fire`, `mmaRes`): the product's instance with each component's found
on its own, which instance search does not find for the product within its default size bound. -/
instance Thread.decEqDecisions :
    DecidableEq (List (String × Nat × Nat × List (Nat × Nat)) × List Nat) :=
  fun x y => @instDecidableEqProd _ _ (fun a b => (inferInstance : Decidable (a = b)))
    (fun a b => (inferInstance : Decidable (a = b))) x y

/-- One step of thread `t` on memory `m` in context `c`. Before the end of the current block it
is the instruction at the top frame's `pc` (`exec`); a call of a defined function checks it
(`Func.check`) and pushes its frame (unsupported for a declaration, undefined behavior for a
`norecurse` function already on the stack), the caller's frame recording the call's position
(`Frame.calls`). At the end of the block it is the terminator: a
branch or `switch` enters its target (undefined behavior on poison and on `undef`, LangRef's
'br' and 'switch' sections: "If 'cond' is poison or undef, this instruction has undefined
behavior", and the same of 'value'; unsupported on another value that is not a word; a
`switch` the first case whose value at the condition's width is the condition's, of at most one,
since the importer refuses two cases of one value at that width, `Func.cfgBad`), a conditional
branch and a `switch` recording the decision in the frame's trace (`Frame.trace`,
`Frame.decided`), `unreachable` is undefined behavior, and `ret` ends the frame's `alloca`s and
gives its value to the caller's frame, or finishes the thread from the kernel's. Unsupported for
a thread with no frame or a label with no block. -/
def step (c : Ctx) (t : Thread) (m : Mem) : Except Fault Step := do
  let f :: rest := t.frames | throw (.unsupported "step of a finished thread")
  let s := c.scope m f t.k
  let t' := { t with k := t.k + 1 }
  let some b := f.fn.blocks.find? (·.label == f.label) | throw (.unsupported "no current block")
  let go (f : Frame) (m : Mem) : Step := .next { t' with frames := f :: rest } m
  if h : f.pc < b.stmts.size then
    match ← exec c s t.k f b.stmts[f.pc] with
    | .next f m => return go f m
    | .wait i args r => return .wait i args r
    | .call g args =>
      let some e := g.blocks[0]? | throw (.unsupported "call of a declaration")
      g.check c.prog.module
      if (g.attrs c.prog.module).contains (.flag "norecurse") &&
          (f :: rest).any (·.fn.name == g.name) then
        throw (.ub "recursion of a norecurse function")
      let regs := fun r => ((g.params.zip args).find? (·.1.name == some r)).map (·.2)
      let callee : Frame := { fn := g, label := e.label, pc := 0, regs,
                              prods := fun _ => none, allocas := [],
                              dest := b.stmts[f.pc].res, outer := f.allocas ++ f.outer }
      return .next { t' with frames := callee :: { f with calls := (f.label, f.pc) :: f.calls } ::
        rest } m
  else
    match b.term with
    | .br d => return go (← enter s f d) m
    | .condBr cv d e => match ← evalV s (.int 1) cv with
      | .bits _ x =>
        return go (f.branched d e (← enter s f (if x.getLsbD 0 then d else e))) m
      | .poison => throw (.ub "branch on poison")
      | .undef => throw (.ub "branch on undef")
      | _ => throw (.unsupported "branch on a non-boolean")
    | .switch ty v d cases => match ← evalV s ty v with
      | .bits w x =>
        let dest := (cases.find? fun (k, _) => BitVec.ofInt w k == x).map (·.2) |>.getD d
        return go (f.switched (← enter s f dest)) m
      | .poison => throw (.ub "switch on poison")
      | .undef => throw (.ub "switch on undef")
      | _ => throw (.unsupported "switch on a non-integer")
    | .unreachable => throw (.ub "unreachable")
    | .ret rv => do
      let v ← rv.mapM fun tv => do withAttrs s.layout m f.fn.ret f.fn.retAttrs (← evalTV s tv)
      let m := f.allocas.foldl (fun m b => m.setLive b false) m
      match rest with
      | [] => return .done m
      | g :: rest =>
        return .next { t' with frames := { g.set f.dest v none with pc := g.pc + 1 } :: rest } m

/-- **Every choice is placed**: for every width `w`, alignment `al`, size, `nz` and choice `a`, if
the lowest address (`al % 2 ^ w` if `nz`, else 0) is `placed`, so is choice `a`'s address
`place w al size nz a * al % 2 ^ w`. -/
theorem place_placed {w al size : Nat} {nz : Bool}
    (h : placed w size nz ((if nz then 1 else 0) * al % 2 ^ w)) (a : Nat) :
    placed w size nz (place w al size nz a * al % 2 ^ w) := by
  unfold place
  split <;> assumption

/-- **Every placed aligned address is a choice's**: for every width `w`, alignment `al`, size,
`nz` and multiple `x` of `al` below `2 ^ w` that is `placed`, some choice `a` gives the address
`place w al size nz a * al % 2 ^ w = x`. -/
theorem place_onto {w al size x : Nat} {nz : Bool} (hx : x < 2 ^ w) (hal : al ∣ x)
    (hp : placed w size nz x) : ∃ a, place w al size nz a * al % 2 ^ w = x := by
  obtain ⟨a, rfl⟩ := hal
  have he : a * al % 2 ^ w = al * a := by rw [Nat.mul_comm]; exact Nat.mod_eq_of_lt hx
  refine ⟨a, ?_⟩
  unfold place
  rw [he]
  simp only [hp, ↓reduceIte]
  exact he

/-- **`placeable` is exact**: for every width `w`, alignment `al`, size, `nz` and multiple `x` of
`al` below `2 ^ w` that is `placed`, the lowest aligned address is `placed` (`placeable`), so
`placeable` fails only when no aligned address is `placed`. -/
theorem placeable_of_placed {w al size x : Nat} {nz : Bool} (hx : x < 2 ^ w) (hal : al ∣ x)
    (hp : placed w size nz x) : placeable w al size nz := by
  simp only [placed, Bool.and_eq_true, decide_eq_true_eq, Bool.or_eq_true, Bool.not_eq_true',
    bne_iff_ne, ne_eq] at hp
  obtain ⟨⟨h1, h2⟩, h3⟩ := hp
  cases nz with
  | false => simp only [placeable, placed]; simp; omega
  | true =>
    have hx0 : x ≠ 0 := by simpa using h3
    have hle : al ≤ x := Nat.le_of_dvd (Nat.pos_of_ne_zero hx0) hal
    have hal0 : al ≠ 0 := by rintro rfl; exact hx0 (Nat.eq_zero_of_zero_dvd hal)
    simp only [placeable, placed, ↓reduceIte, Nat.one_mul,
      Nat.mod_eq_of_lt (show al < 2 ^ w by omega)]
    simp; omega

/-- Every `byval` copy of kernel `fn` on argument values `args` can be placed in layout `l`, and
copies all its bytes: for each parameter paired with an argument, the type `T` of its first
`byval(T)` attribute (the one `launchArgs` reads) has a nonzero lowest aligned address `al % 2 ^ w`
at which a block of `T`'s size is `placed` (its end below `2 ^ w`, its size below `2 ^ (w - 1)`,
for pointers of `w` bits in address space 0), so every address choice gives a placed address
(`place_placed`), `T` has no padding (`Layout.dense`: no padding bytes, and no integer whose
width is not a multiple of 8, whose last byte holds padding bits), so the copy of a value of `T`
is the caller's bytes (LangRef, "byval": a copy of the bytes, padding included, which a value
does not hold), and the semantics stores values of `T` (`Layout.encodes`: no vector of elements
narrower than a byte). -/
def _root_.MojoProof.LLVM.Func.byvalPlaced (l : Layout) (fn : Func) (args : List Val) : Bool :=
  (fn.params.zip args).all fun pv =>
    match pv.1.attrs.findSome? fun | .ty "byval" t => some t | _ => none with
    | some t =>
      placed (l.ptr 0).1 (l.size t) true (l.align t % 2 ^ (l.ptr 0).1) && l.dense t && l.encodes t
    | none => true

/-- **No `byval` parameter, every copy placed**: for every layout, kernel `fn` and argument values
`args`, if no parameter paired with an argument has a `byval` attribute, `Func.byvalPlaced`
passes. -/
theorem _root_.MojoProof.LLVM.Func.byvalPlaced_of_none {l : Layout} {fn : Func}
    {args : List Val} (h : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t, Attr.ty "byval" t ∉ p.attrs) :
    fn.byvalPlaced l args = true := by
  refine List.all_eq_true.2 fun pv hq => ?_
  split
  · rename_i t ht
    obtain ⟨a, ha, hfa⟩ := List.exists_of_findSome?_eq_some ht
    split at hfa
    · cases hfa
      exact absurd ha (h pv.1 pv.2 hq _)
    · cases hfa
  · rfl

/-- The reason `launchArgs` gives when `Func.byvalPlaced` refuses kernel `fn` on argument values
`args`: the first `byval` type of a parameter paired with an argument that has padding
(`Layout.dense`), named, else the first whose values the semantics does not store
(`Layout.encodes`), named, else that no address admits one of the copies. -/
def byvalRefusal (l : Layout) (fn : Func) (args : List Val) : String :=
  let ts := (fn.params.zip args).filterMap fun pv =>
    pv.1.attrs.findSome? fun | .ty "byval" t => some t | _ => none
  match ts.find? (!l.dense ·), ts.find? (!l.encodes ·) with
  | some t, _ => s!"byval copy of {Printer.ty t}, a type with padding (bytes, or bits of an \
      integer or vector whose bits are not a multiple of 8)"
  | none, some t => s!"byval copy of {Printer.ty t}, a type whose values the semantics does not \
      store (a vector of elements narrower than a byte)"
  | none, none => "byval copy with no nonzero aligned address whose end is below \
      2 ^ (pointer width) at a size below 2 ^ (index width - 1)"

/-- The arguments of kernel `fn` in thread number `n` from argument values `args`: a `byval(T)`
parameter gets a fresh block owned by the thread holding its argument as a `T` (LangRef, "byval":
a hidden copy made between the caller and the callee; each thread is a call of the kernel),
read-only if the parameter is `readonly`, with addresses from `ch`, the one in address space 0
admitted by LangRef's rules for allocated objects and nonzero (`place`, `placed`; so its
`nonnull` and `noundef` hold; `launchArgs_placed`), unsupported if the argument is not a value of
`T`, or if the block's number has a block (`Mem.allocNext`); the others get their argument under
the parameter's attributes (`withAttrs`). Before any allocation, a copy that no address admits
(for pointers of `w` bits in address space 0: the lowest nonzero aligned address, `T`'s alignment,
plus its size reaches `2 ^ w`, or its size is not below `2 ^ (w - 1)`), whose type has padding
(`Layout.dense`: padding bytes, or padding bits as in an integer whose width is not a multiple of
8; a copy of a value would not hold the caller's padding), or whose type's values the semantics
does not store (`Layout.encodes`) is unsupported (`Func.byvalPlaced`, with the reason
`byvalRefusal`, which names the type). Parameters and arguments are paired in
order; `Grid.start` checks that their numbers are equal (`Func.checkLaunch`) before it calls
this. -/
def launchArgs (l : Layout) (m : Mem) (n : Nat) (fn : Func) (args : List Val)
    (ch : Nat → Nat) : Except Fault (Mem × List Val) :=
  if fn.byvalPlaced l args then
    (fn.params.zip args).zipIdx.foldlM (init := (m, [])) fun (m, acc) ((p, v), i) =>
      match p.attrs.findSome? fun | .ty "byval" t => some t | _ => none with
      | some t => do
        let some bs := l.encode t v | throw (.unsupported "byval argument not of its type")
        let (m, b) ← m.allocNext l 0 (l.size t) (l.align t) true
          (p.attrs.contains (.flag "readonly")) (.thread n)
          (place (l.ptr 0).1 (l.align t) (l.size t) true (ch (2 * i))) (ch (2 * i + 1)) bs
        pure (m, acc ++ [.ptr ⟨b, 0⟩])
      | none => do pure (m, acc ++ [← withAttrs l m p.ty p.attrs v])
  else .error (.unsupported (byvalRefusal l fn args))

/-- **Every made copy is placed**: for every layout, memory `m`, thread number, kernel `fn`,
argument values `args` and address choice, if `launchArgs` returns memory `m'`, every block of
`m'` that is not `m`'s is in address space 0 at an address LangRef's rules for allocated objects
allow, and nonzero (`placed`: its end below `2 ^ w`, its size below `2 ^ (w - 1)`, for pointers
of `w` bits in address space 0). -/
theorem launchArgs_placed {l : Layout} {m : Mem} {n : Nat} {fn : Func} {args : List Val}
    {ch : Nat → Nat} {r : Mem × List Val} (h : launchArgs l m n fn args ch = .ok r) {b : Nat}
    {blk : Block} (hb : r.1.blocks b = some blk) :
    m.blocks b = some blk ∨ blk.space = 0 ∧ placed (l.ptr 0).1 blk.size true blk.addr := by
  unfold launchArgs at h
  split at h
  · rename_i hg
    generalize hL : (fn.params.zip args).zipIdx = L at h
    have hmem : ∀ e ∈ L, e.1 ∈ fn.params.zip args :=
      hL ▸ fun _ he => List.fst_mem_of_mem_zipIdx he
    clear hL
    have h0 : ∀ b blk, (m, ([] : List Val)).1.blocks b = some blk → m.blocks b = some blk ∨
        blk.space = 0 ∧ placed (l.ptr 0).1 blk.size true blk.addr := fun _ _ h => .inl h
    generalize (m, ([] : List Val)) = s at h h0
    induction L generalizing s with
    | nil => cases h; exact h0 _ _ hb
    | cons e L ih =>
      obtain ⟨⟨p, v⟩, i⟩ := e
      obtain ⟨ms, acc⟩ := s
      simp only [List.foldlM_cons, bind, Except.bind] at h
      split at h
      · cases h
      · rename_i s' hs'
        refine ih (fun e he => hmem e (List.mem_cons_of_mem _ he)) s' h fun c cb hc => ?_
        split at hs'
        · rename_i t ht
          split at hs'
          · rename_i bs _
            split at hs'
            · cases hs'
            · rename_i v hv
              simp only [pure, Except.pure, Except.ok.injEq] at hs'
              subst hs'
              unfold Mem.allocNext at hv
              split at hv
              · cases hv
              · simp only [pure, Except.pure, Except.ok.injEq] at hv
                subst hv
                simp only [Mem.alloc, Mem.set] at hc
                split at hc
                · cases hc
                  refine .inr ⟨rfl, ?_⟩
                  have hpv := List.all_eq_true.1 hg _ (hmem _ (List.mem_cons_self ..))
                  dsimp only at hpv
                  split at hpv
                  · rename_i t' ht'
                    obtain rfl : t' = t := Option.some.inj (ht'.symm.trans ht)
                    simp only [Bool.and_eq_true] at hpv
                    exact place_placed (by simpa using hpv.1.1) _
                  · rename_i hn; rw [ht] at hn; cases hn
                · exact h0 c cb hc
          · simp [throw, throwThe, MonadExceptOf.throw] at hs'
        · split at hs'
          · cases hs'
          · simp only [pure, Except.pure, Except.ok.injEq] at hs'
            subst hs'
            exact h0 c cb hc
  · cases h

/-- A thread at the start of kernel `fn` with arguments `args` (as `launchArgs` makes them). -/
def Thread.start (fn : Func) (args : List Val) : Except Fault Thread := do
  let some e := fn.blocks[0]? | throw (.unsupported "kernel without a body")
  let regs := fun r => ((fn.params.zip args).find? (·.1.name == some r)).map (·.2)
  return { frames := [{ fn, label := e.label, pc := 0, regs, prods := fun _ => none,
                        allocas := [], dest := none }], k := 0 }

/-- A bind succeeds exactly when its first part succeeds and the rest succeeds on its value. -/
theorem Except.bind_eq_ok {ε α β : Type} {x : Except ε α} {f : α → Except ε β} {s : β} :
    x >>= f = .ok s ↔ ∃ r, x = .ok r ∧ f r = .ok s := by
  cases x <;> simp [bind, Except.bind]

end MojoProof.Sem
