import MojoProof.Sem.Eval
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
results, contraction, `maxnum`, `rsqrt.approx`) and are read by float operations only.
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
  call except `nnan` / `ninf` on `maxnum`, `minnum` and `rsqrt.approx`.
* Intrinsics: the special registers read the thread's `Env`; `smax`/`smin`/`umax`/`umin`,
  `maxnum`/`minnum` (`MojoProof.Sem.maxnum`), `vector.reduce.and`, `vector.extract` and
  `stepvector` lane by lane, and so do `ctlz` and `cttz` (`countZeros`); `rsqrt.approx.ftz.f`
  returns a word that meets PTX's contract (`MojoProof.Sem.rsqrt`, TRUST T10); `cp.async` commit
  and wait do nothing (the subset has no asynchronous copies), and so do grid dependency
  control's `llvm.nvvm.griddepcontrol.wait` and `llvm.nvvm.griddepcontrol.launch.dependents`,
  since a launch here is an isolated grid with no prerequisite or dependent grid in flight (TRUST
  T19); `prefetch.tensormap` does nothing (a cache hint) on a pointer into a live block of the
  constant space and is unsupported on every other operand; `trap` aborts (`Fault.abort`). The
  barrier, warp shuffles, `ldmatrix` and `mma` involve other threads: the thread stops at them
  (`Step.wait`) for the grid layer.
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
* Branching on poison and `unreachable` are undefined behavior.

This module defines functions. Its theorems are a general fact about `Except`, that a bind
succeeds exactly when its first part succeeds and the rest succeeds on its value
(`Except.bind_eq_ok`, for all types and computations), and two about `byval` copies' addresses,
for every width, alignment, size and choice: when the lowest nonzero aligned address keeps
LangRef's rules for allocated objects, every choice's address does (`place_placed`), and every
aligned address that keeps them is a choice's (`place_onto`); and one about `launchArgs`' blocks,
for every launch: each is so placed (`launchArgs_placed`).
-/

namespace MojoProof.Sem

open FloatLib.Floats.Formats.BinaryInterchange LLVM

/-- The special registers of one thread: `%tid`, `%ntid`, `%ctaid`, `%nctaid` by dimension, and
`%laneid`. -/
structure Env where
  /-- Builds an `Env` from the special registers and the lane number. -/
  mk ::
  /-- `%tid`, `%ntid`, `%ctaid` and `%nctaid`, by dimension. -/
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
result, and the blocks the `alloca`s of the frames below it on the call stack made. -/
structure Frame where
  /-- Builds a frame from its eight fields. -/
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
`range` is poison (element by element in a vector), and so is a pointer whose address in its space
is zero with `nonnull` or not a multiple of `n` with `align n` (element by element in a vector
of pointers); a value that is not `defined` with `noundef` is undefined behavior. A `range` of
another width or on a non-integer, an empty `range` other than `0, 0`, and `nonnull` or `align`
on a non-pointer are unsupported (the LLVM verifier refuses them). -/
def withAttrs (l : Layout) (m : Mem) (t : Ty) (attrs : List Attr) (v : Val) :
    Except Fault Val := do
  let lane (t : Ty) (v : Val) : Except Fault Val := attrs.foldlM (init := v) fun v a =>
    match a, t, v with
    | _, _, .poison | _, _, .undef => pure v
    | .range (.int w) lo hi, _, .bits w' b =>
      if w ≠ w' then throw (.unsupported "range attribute of another width")
      else if lo = hi ∧ lo ≠ 0 then throw (.unsupported "empty range other than 0, 0")
      else pure (if (b.toNat - lo) % (2 ^ w : Int) < (hi - lo) % (2 ^ w : Int) then v else .poison)
    | .range .., _, _ => throw (.unsupported "range attribute on a non-integer")
    | .flag "nonnull", .ptr s, .ptr p => do pure (if (← m.addr l s p) = 0 then .poison else v)
    | .int "align" n, .ptr s, .ptr p => do pure (if (← m.addr l s p) % n = 0 then v else .poison)
    | .flag "nonnull", _, _ | .int "align" _, _, _ =>
      throw (.unsupported "nonnull or align on a non-pointer")
    | _, _, _ => pure v
  let v ← match t, v with
    | .vec _ te, .vec xs => .vec <$> xs.mapM (lane te)
    | t, v => lane t v
  if attrs.contains (.flag "noundef") && !v.defined then throw (.ub "noundef value not defined")
  return v

/-- The function attributes of `fn`: those of its attribute group in module `md`. -/
def _root_.MojoProof.LLVM.Func.attrs (md : Module) (fn : Func) : List Attr :=
  ((md.attrGroups.find? (some ·.1 == fn.group)).map (·.2)).getD []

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
meaning of the IR (LangRef, "Function Attributes"), so they are informational. `"nvvm.maxntid"`
and `"nvvm.reqntid"` limit the launch, which `Func.checkLaunch` checks at the launch (with the
module's `!nvvm.annotations`). Every other
string attribute is unsupported: some change the meaning of the code (such as
`"denormal-fp-math"`), and the semantics reads none of them. -/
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

/-- The compute capability `NN` that a `"target-cpu"` value `sm_NN` or `sm_NNa` names (NVPTX's
processor names; `a` marks the architecture-specific features), `NN` one or more decimal digits;
`none` for another value. -/
def smVersion (v : String) : Option Nat :=
  match v.toList with
  | 's' :: 'm' :: '_' :: cs =>
    let ds := if cs.getLast? = some 'a' then cs.dropLast else cs
    if ds ≠ [] ∧ ds.all fun c => '0' ≤ c ∧ c ≤ '9' then
      some (ds.foldl (fun n c => 10 * n + (c.toNat - '0'.toNat)) 0)
    else none
  | _ => none

/-- The intrinsics whose PTX instructions require a target of `sm_90` or higher: grid dependency
control, whose instructions "Require sm_90 or higher" (PTX ISA 9.5, section 9.7.15.14, Target ISA
Notes), and `prefetch.tensormap`, of which "Support for the .tensormap qualifier requires sm_90 or
higher" (section 9.7.10.16, Target ISA Notes). -/
def _root_.MojoProof.LLVM.Intrinsic.sm90 : List Intrinsic :=
  [.griddepWait, .griddepLaunch, .prefetchTensormap]

/-- The first intrinsic of `Intrinsic.sm90` that function `fn` calls, by its LLVM name: a call of
`@llvm.nvvm.griddepcontrol.wait`, `@llvm.nvvm.griddepcontrol.launch.dependents` or
`@llvm.nvvm.prefetch.tensormap.p0`, in any block. -/
def _root_.MojoProof.LLVM.Func.gatedCall (fn : Func) : Option String :=
  fn.blocks.toList.findSome? (·.stmts.toList.findSome? fun st => match st.inst with
    | .call _ _ (.fn g) _ => if Intrinsic.sm90.any (·.name == some g) then some g else none
    | _ => none)

/-- The `"target-cpu"` string attribute of function `fn` of module `md`, if it has one. -/
def _root_.MojoProof.LLVM.Func.cpu (md : Module) (fn : Func) : Option String :=
  (fn.attrs md).findSome? fun | .str "target-cpu" v => some v | _ => none

/-- The `"target-cpu"` of module `md`: the one value that every defined function of `md` gives
(`Func.cpu`); `none` when a defined function has none, two give different values, or there is no
defined function. The IR does not record the target the module is compiled for: a function with
no `"target-cpu"` is compiled for the code generator's own, which the file does not name, so
only a value every defined function gives is known to be the target of all the code. -/
def _root_.MojoProof.LLVM.Module.cpu (md : Module) : Option String :=
  match (md.funcs.toList.filter (!·.blocks.isEmpty)).map (·.cpu md) with
  | some v :: vs => if vs.all (· == some v) then some v else none
  | _ => none

/-- Two functions of module `md` have different `"target-cpu"` values (`Func.cpu`; a function
with none gives none). PTX allows a module several `.target` directives (PTX ISA 9.5 section
11.1.2: such a program runs "only on devices that support all features of the highest-numbered
architecture listed"); refusing such a module (`Func.check`) is this library's restriction, so
that a module's code has one target. -/
def _root_.MojoProof.LLVM.Module.cpuMixed (md : Module) : Bool :=
  match md.funcs.toList.filterMap (·.cpu md) with
  | v :: vs => !vs.all (· == v)
  | [] => false

/-- The functions of a launch of function `fn` of module `md` (`fn` and every function of `md`,
reachable or not) that call an intrinsic of `Intrinsic.sm90` (`Func.gatedCall`), each with that
intrinsic's name, when the launch's effective target is below `sm_90` or unknown: the effective
target is the module's (`Module.cpu`, the one value every defined function's `"target-cpu"`
gives; a function's own value never replaces it, and a function with none makes it unknown), and
it must name `sm_NN` or `sm_NNa` (`smVersion`) with `NN` at least 90. No function's target
depends on `fn`, so the check at the launch of the kernel and the check at each call agree. -/
def _root_.MojoProof.LLVM.Func.targetBad (md : Module) (fn : Func) : List (String × String) :=
  (fn :: md.funcs.toList).filterMap fun g => g.gatedCall.bind fun i =>
    if (md.cpu.bind smVersion).any (90 ≤ ·) then none else some (g.name, i)

/-- Module `md` defines a function named `name`: one of its functions has that name and a body.
`Func.check` asks it of every defined function it checks, the kernel of a launch included. It
compares names, not bodies: the syntax's equality on functions is not one a proof can evaluate. -/
def _root_.MojoProof.LLVM.Module.defines (md : Module) (name : String) : Bool :=
  md.funcs.toList.any fun g => g.name == name && !g.blocks.isEmpty

/-- The attributes of function `fn` of module `md` are ones the semantics gives a meaning to;
`i` is the intrinsic a declaration denotes. Parameter and return attributes `noundef`,
`nonnull`, `range` and `align` (`withAttrs`) on every function. A defined function may have the
function attributes `norecurse` (checked at calls), `convergent`, `noinline`, `nounwind` and
the string attributes of `strAttrs`, and `byval` parameters, with `readonly`, `noundef` and
`nonnull` only (`launchArgs` puts a `byval` copy at a nonzero address, so `nonnull` and
`noundef` hold of it). An intrinsic declaration may make the promises its member keeps
(`Intrinsic.effects`; LangRef, "Function Attributes", "Parameter Attributes"): `nounwind`,
`nocallback`, `nofree` and the strings of `strAttrs` always (no intrinsic here raises, calls
back into the module or frees memory); `cold` always (a hint: "This attribute indicates that this
function is rarely called"); `noreturn` only if every call of it stops the run (`Effects.aborts`:
`trap`; "This produces undefined behavior at runtime if the function ever does dynamically
return"); `nosync`, `willreturn` and `nocreateundeforpoison` (checked at calls) only if it
completes alone; `speculatable` only if it has no effect but its result; `memory(...)` only if it
allows the member's accesses (all memory, read and written, for one that orders other memory);
the parameter attributes `captures(none)` (no intrinsic here keeps a pointer), `readonly` unless
it writes through its argument, and `immarg` (a constant argument, checked at calls). A
collective the grid layer matches at one instruction (the barrier, `shfl.sync`) must be
`convergent`.
Every other attribute (`willreturn` or `noreturn` on a defined function, `writeonly`,
`dereferenceable(n)`, ...) is a promise the semantics does not check: unsupported. A defined
function's lifetime markers must take operands LangRef admits (`Func.lifetimeOk`): another
operand is ill-formed IR, unsupported. A defined function's `getelementptr`s, constant expressions
included, must index every struct by an `i32` constant below its field count, or a vector of
`i32` with one such constant in every lane, and index nothing after reaching a type that is no
array, vector or struct (`Func.gepsOk`, LangRef, "getelementptr", Arguments): another is
unsupported, so no struct field number is ever truncated or read from a register, and no index
goes into a scalar or pointer (the vector form is unsupported in a run with a pointer base,
`Eval.gepSteps`). A function's `select`s and `llvm.vector.extract` calls, reachable or not, must
be of the written forms LangRef admits
(`Func.staticBad`: a `select`'s condition `i1` or `<n x i1>` with arms of one first-class type, of
`n` lanes for `<n x i1>`, and no fast-math flag but `contract` on a floating-point result; an
extract's index an `i64` constant multiple of the result's length with the result inside the
source), and its `ret`s of the form LangRef admits at its result type (`Term.retBad`: no `ret
void` in a non-void function, no `ret` with a value in a void one): another is unsupported, with
the reason `selectBad`, `extractBad` or `Term.retBad` gives, which names each refused flag. A
defined function of a module whose functions
give different `"target-cpu"` values is unsupported (`Module.cpuMixed`, this library's
restriction: PTX allows several `.target` directives, PTX ISA 9.5 section 11.1.2). A defined
function `fn` is unsupported when it or any function of `md` calls an intrinsic of
`Intrinsic.sm90` (grid dependency control, `prefetch.tensormap`) and the module's target
(`Module.cpu`: the one value every defined function gives) is not `sm_NN` or `sm_NNa` with `NN` at
least 90, an unknown or unrecognized target included (`Func.targetBad`): their instructions
require sm_90 or higher (PTX ISA 9.5 sections 9.7.15.14 and 9.7.10.16, Target ISA Notes), so such
PTX does not assemble, or its target is not known. A defined function
whose name no function `md` defines has (`Module.defines`) is unsupported: a launch runs a kernel
of its module (CUDA Driver API, `cuModuleGetFunction`), and the importer's checks are of the
module's functions; a function with the name of one of `md`'s and another body passes. -/
def _root_.MojoProof.LLVM.Func.check (md : Module) (fn : Func) (i : Option Intrinsic := none) :
    Except Fault Unit := do
  let decl := fn.blocks.isEmpty
  let e := i.map Intrinsic.effects
  let broken (a : Attr) : Fault := .unsupported s!"function attribute {a.name} on @{fn.name}, \
    a promise its semantics does not keep"
  if decl && e.isNone then throw (.unsupported s!"declaration @{fn.name} of no intrinsic")
  unless fn.lifetimeOk do
    throw (.unsupported
      s!"lifetime marker in @{fn.name} not on a ptr that an alloca defines or poison")
  unless fn.gepsOk do
    throw (.unsupported s!"getelementptr in @{fn.name} with a struct index that is not an i32 \
      constant below the struct's field count (or a vector of one such constant), or an index \
      into a type that is no array, vector or struct")
  if let some r := fn.staticBad then
    throw (.unsupported s!"{r} in @{fn.name}")
  if !decl then
    unless md.defines fn.name do
      throw (.unsupported s!"@{fn.name}, which the module does not define")
    if md.cpuMixed then
      throw (.unsupported "functions with different target-cpu values (this library takes one \
        target per module)")
    if let (g, i) :: _ := fn.targetBad md then
      throw (.unsupported s!"@{i} in @{g}, whose module's target-cpu is not sm_90 or higher, or \
        not one value of every defined function (PTX requires sm_90 or higher for it)")
  for a in fn.attrs md do
    match e, a with
    | _, .flag "convergent" | _, .flag "nounwind" => pure ()
    | _, .str k _ => unless strAttrs.contains k do throw (.unsupported s!"function attribute {k}")
    | none, .flag "norecurse" | none, .flag "noinline" => pure ()
    | some _, .flag "nocallback" | some _, .flag "nofree" | some _, .flag "cold" => pure ()
    | some e, .flag "noreturn" => unless e.aborts do throw (broken a)
    | some e, .flag "nosync" | some e, .flag "willreturn" | some e, .flag "nocreateundeforpoison" =>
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
    unless value a do throw (.unsupported s!"return attribute {a.name}")
  for p in fn.params do
    let byval := p.attrs.any (· matches .ty "byval" _)
    for a in p.attrs do
      unless (if byval then a matches .ty "byval" _ | .flag "readonly" | .flag "noundef"
            | .flag "nonnull"
          else value a || decl && (a matches .args "captures" [["none"]] | .flag "immarg" ||
            a matches .flag "readonly" && !e.any (·.argWrite))) do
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

/-- The effect of intrinsic `i` (not a collective one) on arguments `args` with call flags `fm`
(`nnan` / `ninf` on `maxnum`, `minnum` and `rsqrt.approx` as `withFlags` says; `exec` refuses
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
interrupt to the host CPU" (PTX ISA 9.5, section 9.7.21.4). -/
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
  | .griddepWait, [] | .griddepLaunch, [] | .cpAsyncCommit, [] | .cpAsyncWait, [_] =>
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
  | .barrier, _ | .shfl _, _ | .ldmatrix _, _ | .mma _, _ => pure none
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

/-- The function calls `llvm.lifetime.start` on register `r`. -/
def lifetimeStarted (c : Ctx) (fn : Func) (r : Nat) : Bool :=
  fn.blocks.any fun b => b.stmts.any fun st => match st.inst with
    | .call _ _ (.fn g) [(.mk _ (.loc r'), _)] =>
      r' == r && (c.prog.intrinsics.lookup g matches some (.lifetime true))
    | _ => false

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
admitted operations (`RmwOp.commutes`). Other statements pass. -/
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

/-- The effect of statement `st` of frame `f` with scope `s` at step `k`; an `alloca` makes block
number `m.fresh` of the thread and `k` (unsupported if that number is in use, so no block is
overwritten), of the alignment `Layout.alignOf` gives, at the addresses `place` makes of the
choices `c.addr (Nat.pair k 0)` (in the alloca space, nonzero when that is space 0) and
`c.addr (Nat.pair k 1)` (in the generic space, nonzero), so no access through a pointer of space
0 meets its bytes at address 0 when the lowest nonzero aligned address is `placed`. A call of a
function with blocks runs its body and a call of a declaration its intrinsic; the importer refuses
a function with blocks named in the namespace `llvm.` (`Module.check`; LangRef, "Intrinsic
Functions": "you cannot define the body of intrinsic functions"), so a call to an intrinsic's name
never runs a body the module wrote. A call's argument at a parameter with `immarg` must be a
constant (`Value.immargOk`), else unsupported: the check stays, for programs not made by the
importer and for declared `immarg` parameters; at the positions LangRef makes immediate
(`Intrinsic.imm`) the importer refuses a non-constant argument in every block (`Module.check`),
so for an imported program it never fails there. A `phi` here, after the block's first other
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
    let live := !(st.res.any (lifetimeStarted c f.fn))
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
  | .call fm _ (.fn g) args => do
    let vs ← args.mapM fun (tv, _) => evalTV s tv
    let some fn := c.prog.module.funcs.find? (·.name == g)
      | throw (.unsupported s!"call to unknown function @{g}")
    let floatOp := c.prog.intrinsics.lookup g matches some (.fminmax ..) | some .rsqrtApprox
    unless fm == {} || floatOp && fm == { nnan := fm.nnan, ninf := fm.ninf } do
      throw (.unsupported "fast-math flags on a call other than nnan/ninf on a float intrinsic")
    unless args.all (·.2.all (· == .flag "noundef")) do
      throw (.unsupported "call-site attribute other than noundef")
    let vs ← ((fn.params.zip vs).zip args).mapM fun ((p, v), (_, as)) =>
      withAttrs l m p.ty (p.attrs ++ as) v
    if !fn.blocks.isEmpty then
      if fn.params.any (·.attrs.any (· matches .ty "byval" _)) then
        throw (.unsupported "byval argument of a call")
      return .call fn vs
    let some i := c.prog.intrinsics.lookup g | throw (.unsupported s!"no intrinsic @{g}")
    fn.check c.prog.module i
    unless (fn.params.zip args).all fun (p, (⟨t, a⟩, _)) =>
        !p.attrs.contains (.flag "immarg") || a.immargOk t do
      throw (.unsupported "immarg argument that is not a constant")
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

/-- One step of thread `t` on memory `m` in context `c`. Before the end of the current block it
is the instruction at the top frame's `pc` (`exec`); a call of a defined function checks it
(`Func.check`) and pushes its frame (unsupported for a declaration, undefined behavior for a
`norecurse` function already on the stack). At the end of the block it is the terminator: a
branch or `switch` enters its target (undefined behavior on poison; a `switch` the first case
whose value at the condition's width is the condition's, of at most one, since the importer
refuses two cases of one value at that width, `Func.cfgBad`), `unreachable` is undefined
behavior, and `ret` ends the frame's `alloca`s and gives its value to the caller's frame, or
finishes the thread from the kernel's. Unsupported for a thread with no frame or a label with no
block. -/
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
      return .next { t' with frames := callee :: f :: rest } m
  else
    match b.term with
    | .br d => return go (← enter s f d) m
    | .condBr cv d e => match ← evalV s (.int 1) cv with
      | .bits _ x => return go (← enter s f (if x.getLsbD 0 then d else e)) m
      | .poison => throw (.ub "branch on poison")
      | _ => throw (.unsupported "branch on a non-boolean")
    | .switch ty v d cases => match ← evalV s ty v with
      | .bits w x =>
        let dest := (cases.find? fun (k, _) => BitVec.ofInt w k == x).map (·.2) |>.getD d
        return go (← enter s f dest) m
      | .poison => throw (.ub "switch on poison")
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
