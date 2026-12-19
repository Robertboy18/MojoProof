import MojoProof.Kernels
import MojoProof.LLVM.Import
import MojoProof.Sem.Grid
import MojoProof.Sem.Buffer
import MojoProof.Sem.Spec
import MojoProof.Sem.Race
import MojoProof.Sem.Schedule

/-!
# Evaluator tests

Runs the grid evaluator (`MojoProof.Sem.Grid.run`) on two corpus kernels with fixed inputs, their
programs the terms `mojo_import` added (`MojoProof.Kernels`).

* `vector_addition` (`tests/corpus/vadd/`): 4 blocks of 32 threads on buffers of 100 floats whose
  bit patterns cover the binary32 range (NaNs, infinities and subnormals included). For two
  oracles, every thread returns and the output buffer holds FloatLib's `Model.add` of the inputs,
  element by element (bit for bit; for a NaN sum, some NaN). The final output block meets the
  premises of `Block.holds_of_tiles` row-major, with each tile's float that sum, so it holds
  the tensor of those floats; checked against the sums of the swapped neighbors (`i ^^^ 1`), tile
  0 fails. This covers one launch, not the kernel. An output buffer one element short
  is undefined behavior (an access out of bounds), and so is a launch whose `%tid.x` leaves its
  `range` attribute (the `noundef` poison).
* `tiled_matmul` (`tests/corpus/tiled_matmul/`, 64 × 64 matrices in 16 × 16 tiles through
  shared memory, 8 barriers): 4 × 4 blocks of 16 × 16 threads. With an oracle that never
  contracts, the output is the left fold of FloatLib's `add` and `mul` over the 64 products in
  the kernel's order; with one that always fuses, the fold of `fma`; the two differ on these
  inputs, so the test sees the contraction choice. The trace of the first run (about 600,000
  accesses) has no race (`fast`, MojoProof/Sem/Race.lean). A launch of one block of 16 × 16
  threads computes the first tile of the output, and its trace (37,888 accesses and 8 barrier
  completions) has no race.

* `castV_bytes4`: `castV_join` at `<4 x i8>` and `i32`, the bytes `[1, 2, 3, 4]` and the word
  `0x04030201`, for every layout, memory and oracle numbers.
* `rsqrt.approx.ftz.f32` (`MojoProof.Sem.rsqrt`): on 4096 spread-out positive finite operands,
  the word 8 units in the last place above the value under the oracle number 0 (the fallback
  `Model.rSqrt`, since the word `+0` misses the contract; the fallback meets it on every operand
  by `rsqrtOk_rSqrt`) does not meet the contract; the special operands give PTX's table;
  at `x = 4` the contract accepts the words 1 unit above and 2 units below `0.5` (relative
  error `2 ^ -23`) and rejects 2 above and 3 below (`2 ^ -22`, `1.5 * 2 ^ -23`).
* Three float counterexamples (`oracleTests`): two
  oracle numbers give two results, so no relation "equal words up to NaN" holds between two runs
  under free oracles. `rsqrt` of 1 is the word of 1 or of `1 + 2 ^ -23` (row `rsqrt.approx`);
  `maxnum` of a signaling NaN and 1 is a NaN or 1 (row `maxnum`); the contracted
  `(1 + 2 ^ -23) * (1 - 2 ^ -23) - 1` is `+0` rounded separately and `-2 ^ -46` fused (row
  `fadd contract`).
* 6 small kernels for the `fmul contract` operands a `select` forwards (`selectProdTests`, run by
  `lake test` and at build time, the words stored checked under every contraction choice 0 and
  every choice 1): the same product through `select contract i1 true` gives `+0` and `-2 ^ -46`;
  `select contract i1 false`, choosing a literal, gives one result; on a `<2 x i1>` condition
  each lane fuses with its own arm's operands when both arms are `fmul contract` results, no lane
  fuses when neither is, and with one such arm its lanes fuse and the other arm's lanes give one
  result, on both conditions `<true, false>` and `<false, true>`.
* 3 small kernels for contractions the semantics does not represent (`aggPathTests`,
  `callPathTests`, `divPathTests`, run the same way): the same product through `insertvalue` and
  `extractvalue` of `{ float }`, and through the identity helper `@id`, gives `+0` under both
  choices, where LLVM permits `-2 ^ -46` too; `fdiv contract` of `2 ^ 127` by 0.5 then
  `fadd contract` of `-2 ^ 127` gives `+inf` under both, where LLVM permits `2 ^ 127` (a rewrite
  to a multiplication by 2.0, then fused). Each rests on TRUST T9's assumption.
* 2 small kernels for the importer's numbering and vector `getelementptr` (`numberingGepTests`):
  a helper's unnamed `add i32 1, 2` returned as `%0` gives 3; `getelementptr` of a poison base at
  a `<1 x i32>` index, its one lane set to `null`, gives `null`.
* 2 small kernels for a device function's return attributes (`retAttrTests`): a `void` kernel
  stores the result 1 of an `i32` helper marked `range(i32 0, 2)`, and faults at one marked
  `noundef range(i32 0, 1)` (the `poison` of `withAttrs` at a `noundef` result).

* 18 small kernels for attributes, flags and private memory (`runText`): a barrier number 16, a
  `monotonic`
  atomic, `fdiv nsz`, `nnan` on a call to a defined function, a call-site `noundef` poison
  argument and a `range` one, a call of a defined function changed by hand to have a `byref(i32)`
  parameter or the calling convention ptx_kernel (`Func.callBad`) and a call of an intrinsic
  whose declaration is changed to have it (`Func.convBad`; the calls unchanged run), a
  `noundef` kernel parameter given poison, a `!noundef` load of
  undefined bytes, a `!range` load, and a thread reading another thread's live `alloca` each give
  their fault; reading its own `alloca` gives none; a `byval` copy that thread 0 writes is not
  seen by thread 1; `nnan` makes `rsqrt.approx` of -1 poison, and without it the result is a word.
* 1 small kernel for allocation numbers (`Mem.fresh`): two threads publish their
  `alloca`s; run in either order, each gets the same block number, and the two numbers differ.
* 1 small kernel for allocation addresses (`Ctx.addr`): the `ptrtoint` of an `alloca`
  is the same under two float oracles and changes with the skeleton choices.
* 9 small kernels for race freedom (`Grid.RaceFree`), in which every thread writes once or,
  for the last two, runs two `atomicrmw`s:
  two threads of one block race without a barrier and do not with one; one thread in each of two
  blocks race with a barrier (it orders one block of threads); two lanes of a warp race with a
  shuffle between their writes (a shuffle orders no memory access); three threads'
  `atomicrmw add`s of 1, 2 and 3 to one word after a barrier do not race and give 6; two such
  `add`s per thread give 12, and an `add` and then an `or` per thread race (`add` and `or` do not
  commute).
  Races are on byte ranges: a `<2 x i32>` store at byte 0 races with an `i32` store at byte 4,
  an `i32` store at byte 0 does not.
* 2 small kernels for barriers: two threads at two barrier instructions are undefined behavior
  (`.aligned`, PTX ISA 9.5 section 9.7.15.1); a thread that returns before the barrier the other
  waits at is a fault of the semantics, stricter than PTX, whose barrier waits only for the
  non-exited threads (sections 9.7.15.1 and 9.7.14.7; TRUST T7).
* 4 small kernels for shuffles: a `bfly` shuffle of two lanes exchanges their values; a partial
  member mask, a lane that has returned and lanes at two different shuffles are unsupported. Every
  run of a small kernel, of `vector_addition` and of `tiled_matmul` (the full launch without
  contraction and one block) is checked to have no race in its trace with `fast`, proved sound
  for the core's `racy` at `sig` (`fast_sound`); on every small kernel's trace `fast` and the
  core's `racy` agree.
* 5 small kernels for the promises of TRUST T12: a write to the bytes of an `!invariant.load`,
  before or after it, breaks it (`Grid.Kept`); after it, the run has no fault and no race, so the
  core's `MojoProof.Core.kept` is a separate obligation from safety and race freedom; a `norecurse`
  function that calls itself is undefined behavior;
  `willreturn` on a defined function is unsupported; a null argument for a `nonnull noundef`
  parameter is poison, so undefined behavior. Every run of a small kernel and of
  `vector_addition` (whose two loads have `!invariant.load`) is checked to keep the promise.
* 18 small kernels for parameter attributes, declarations and globals (`paramAttrTests`), each
  fault with a control that
  differs only in the construct and runs: `range` on a `<2 x i32>` parameter applies to each
  element; `nonnull` at address 0 and `align 64` at address 16 make a `noundef` parameter
  poison, as does an intrinsic declaration's `align 64` (on an `alloca` at address 16); a
  declaration's `dereferenceable` and
  `noreturn` on the barrier, which returns, are unsupported; a register operand of
  `cp.async.wait.group` is refused by the importer (an immediate position, `Intrinsic.imm`), and
  so is one of the barrier declared `immarg` (a position its declaration marks); the kernels that
  call the barrier, a shuffle or `cp.async` have the `"target-cpu"` "sm_80" (with the
  `"target-features"` "+ptx81,+sm_80" where they call the barrier); a store to a
  `constant` shared global is undefined behavior; an `external constant` shared global and a
  phi's `!noundef` are unsupported.

* 21 small kernels for intrinsic declarations' attributes (`intrinsicAttrTests`): an intrinsic
  declaration's
  `nosync`, `willreturn`, `memory(none)` or `memory(argmem: readwrite)` on the barrier,
  `nosync` or `speculatable` on a shuffle, `speculatable`, `memory(argmem: read)`,
  `memory(none)` or a `readonly` parameter on `lifetime.start`, and an unknown `memory`
  location are unsupported, and so are a barrier and a shuffle declared without `convergent`;
  `vector.extract` past its source is refused at import (`Module.check`'s static check,
  `extractBad`: the fault's message is the importer's, with the block and the statement), with
  or without `nocreateundeforpoison`, and within it runs.
  The controls carry the attributes LLVM declares (those of the corpus files) and run.
* 8 small kernels for the start's check of the caller's memory (`startMemTests`,
  `Mem.checkClosed`, `Mem.allocNext`): two threads `alloca` and take the address of a pointer
  argument that names the number thread 1's `alloca` would take; the launch is unsupported in
  both orders; so is a launch with a pointer to a caller's block above `next`, and one on a
  caller's memory with a block 0; an `alloca` whose number is in use is unsupported; with a
  pointer to the buffer the kernel runs. A caller's block above `next` that nothing names is kept
  by the start and the run, and one at the number the launch's first allocation takes makes the
  launch unsupported.
* 4 small kernels for `nocreateundeforpoison` and `memory` items (`callAttrTests`):
  `maxnum(+∞, 1)` declared
  `nocreateundeforpoison` and called with `ninf` stores poison and is not undefined behavior
  (its own result is defined), and without `ninf` stores `+∞`; a `memory` item with an unknown
  access kind at a location the check does not query is refused by the importer
  (`Attr.payloadBad`), and with `none` runs.
* 6 small kernels and a corpus file for the atomics the semantics admits (`Stmt.checkAtomic`):
  `atomicrmw xchg`, `atomicrmw sub`, `atomicrmw fadd`, an `atomicrmw` on `i24` and an
  `atomicrmw add` whose result is used are unsupported; two threads that run their
  `atomicrmw add` in either order and then wait at a barrier have the same registers
  (`regsAfter`: the old value, which depends on the order, is not kept). `atomicTests`: in
  `tests/corpus/reduction/`, the only corpus file with an atomic, every statement passes the
  check (its `atomicrmw add`'s result is unused), and two twins of the file's text, with `xchg`
  for `add` and with the result used, are refused.
* 2 small kernels for `step_pending` (L1a, docs/proofs/schedule.md): two threads, each stepped
  until it returns, through two stores, a load and an `atomicrmw add`; every step puts exactly the
  thread's pending accesses (`Thread.pending`) in front of the trace, 10 in all
  (`pendingTests`). Twin: a load through null has its access pending, but the step faults and
  logs nothing.
* 31 small kernels and 2 corpus files for the launch (`launchTests`): a `byval` copy declared
  `noundef nonnull` has a nonzero address at four address choices (`place`), and a plain
  `noundef nonnull` parameter given null is undefined behavior; gevm_t512's kernel
  (`"nvvm.maxntid"="512"`) starts on 512 threads and not 513, gemv's gevm_kernel (`"1024"`) on
  1024 and not 1025, a kernel with `"nvvm.reqntid"` at its shape and not another
  (`Func.checkLaunch`); a kernel with the `!nvvm.annotations` entry `reqntidx 32` starts on 32
  threads and not 64, one with `maxntidx 64` on 64 and not 65, one with `kernel` alone starts,
  `maxnreg` is unsupported, and so is a `"nvvm.maxntid"` the annotations disagree with; a `byval`
  copy aligned to 256 bytes with 8-bit pointers is unsupported (TRUST T11: no nonzero aligned
  address exists), and one aligned to 128 bytes is at address 128; with 8-bit pointers a 2-byte
  copy at the choice 255 (whose end would wrap) is at address 1 and at the choice 7 at 7, a
  128-byte copy (above the index width's largest signed value) is unsupported and a 127-byte one
  is at its choice 3; a `byval` copy of `{i8, i32}` (with padding) is unsupported, one of
  `{i32, i32}` gives its byte 1; a `byval` copy of a type with padding bits (`i1`, `{i8, i1}`,
  `[2 x i1]`) is unsupported with the type named, one of `<3 x i1>`, `<8 x i1>` or `<2 x i4>`
  (vectors the semantics does not store) by the start's argument check, its twins `i8`,
  `{i8, i8}`, `[2 x i8]` and `<2 x i8>` give their byte 0x81, `half` its low byte, and a copied
  pointer stores through it; an annotation value of type `i64` is unsupported;
  `"target-cpu"` is admitted and `"denormal-fp-math"` unsupported; a kernel runs on as many
  arguments as parameters, and one fewer or one more is unsupported.
* 71 small kernels, 2 index steps, a function check and 2 struct index checks for accesses
  (`accessTests`):
  `griddepcontrol` does nothing (TRUST T19) and an unknown name of it is unsupported, and
  `griddepcontrol.wait` in a kernel whose `"target-cpu"` is "sm_80" is unsupported while at
  "sm_90a" it runs; in a helper with no `"target-cpu"` it is unsupported from an "sm_80" entry,
  from one with none and from an "sm_90" entry beside an "sm_80" function (two targets), and runs
  from an "sm_90" entry (the module's target is the one its functions which state one give); in an
  entry with none beside an "sm_90" function it runs, and so does an "sm_90" entry beside it; in an
  "sm_90" helper it is unsupported from an "sm_80" entry and runs from an "sm_90" one, and with no
  `"target-cpu"` in the module it is unsupported; without it an "sm_90" helper of an "sm_80" entry
  is unsupported
  (`Module.cpuMixed`), and an "sm_80" helper of an "sm_80" entry and a module with no `"target-cpu"`
  run; a `volatile` load and store run as their plain twins do (TRUST T57), a `volatile`
  `atomicrmw` is unsupported and its plain twin runs; a load
  from an `alloca` after `lifetime.end` or before `lifetime.start` is unsupported (poison in LLVM),
  with `!noundef` undefined behavior, and a store after `lifetime.end` undefined behavior, and both
  run in the lifetime; the same holds for a helper's load (used or discarded, with `!noundef` too)
  and store of its caller's `alloca` (`Frame.outer`); a lifetime
  marker on a `getelementptr` of an `alloca` or on a pointer a callee returned is unsupported, one
  on poison runs; a load through a pointer to a callee's returned `alloca` is undefined behavior,
  and the same load before the return gives the stored word; `getelementptr nuw` of index -1 into a
  zero-size type is the base pointer, of `i8` at -1 and of `i32` at `2 ^ 62` poison, and of `i8` at
  4 the pointer to byte 4; struct field 128 at an 8-bit index width is selected, and an index beyond
  the struct unsupported; an `f0x` literal with `float`'s 8 digits at `double` is unsupported, and
  with `double`'s 16 digits it stores its bits, as `float`'s 8 digits do at `float` (a quiet NaN
  with payload 1 among them); a struct index `i64 1` or `i32 %f` is unsupported, and `i32 1` stores
  to field 1; into `{ { i8 } }` the indices `i32 4294967296` (alone or before `i32 %f`),
  `i32 -1` and `i32 0, i32 %f` are unsupported, and `i32 0, i32 0` stores to the inner field;
  `Func.check` refuses the parsed kernel with `i32 0, i32 4294967296, i32 %f` put into its
  `getelementptr` and accepts the kernel; in the semantics (`gepSteps`) a struct index not of type
  `i32` is unsupported and `i32 1` is field 1 at offset 4; the struct index `i32 zeroinitializer`
  is field 0 (`gepStructOk` accepts it, and refuses `i64 zeroinitializer`); on a pointer to no
  block, a `getelementptr` of index 0 (`inbounds` or `nuw`) or with no flag gives the pointer, so
  the store through it is undefined behavior (an access to no block), one `inbounds` of index 1
  is poison, one `nusw` of index 1, a `ptrtoint`, an `icmp` and a `nonnull` or `align 4`
  parameter given it are unsupported (no address), and the `inbounds` index 0 on the buffer
  stores 12.
* 16 index and store checks at the edges of the representation (`gepStoreTests`, `gepPtr`,
  `Layout.encode`): at 32-bit pointers every index zero gives the pointer back at offset `2 ^ 32`
  (`inbounds`, two indices, and an `i64` index that is 0 at the index width), and the access there
  is undefined behavior; a nonzero index reduces the offset at the index width (`2 ^ 32 + 1` by -1
  is 0), and under `inbounds` it is poison; an `i64` index of `2 ^ 32` is poison under `nusw` and
  under `nuw` with no address as with one, and without flags it reduces; `nusw` index 1 with no
  address is unsupported; a poison, `undef` or defined `<8 x i1>` and a poison `[2 x <8 x i1>]`
  are not stored, and a poison `<4 x i8>` is.
* 3 small kernels for the function a launch starts (`startModuleTests`, `Module.defines`): a
  kernel of another module (one at "sm_80" beside an "sm_90" module, one with an `alloca` of
  `2 ^ 31` bytes) is unsupported, and the module's own kernel starts.
* 6 small kernels for the call's checks before it dispatches (`callPreTests`, `Func.callPreBad`):
  `llvm.ctlz.i32` declared with no `immarg` gives 28 at 8 and the constant flag; with the flag a
  register, put in after the import, the start refuses the call and so does the call itself in a
  frame edited after the start, each naming the position; `call nnan float` of
  `rsqrt.approx.ftz.f32` gives poison through an edited frame, which refuses `call nnan i32`
  (flags on a result that is no floating-point type) and `call double` (a result type that is not
  the declaration's) before the intrinsic runs.
* 5 small kernels for a declaration checked as its member and the call's checks before it
  evaluates an argument (`callDeclTests`, `Func.declares`, `Func.callPreBad`): `i64
  @llvm.ctlz.i32(i32, i1)` called at `i64` is refused at the start with a register flag and by
  the call with a constant one; `llvm.lifetime.start.p0` declared with `byval(i8)` is refused by
  a call without it and runs as imported; `call double` of `rsqrt.approx.ftz.f32` on a local with
  no value is refused for its result type.
* 6 accesses at and near address 0 (`nullTests`, `Mem.check`, `place`): a load at generic address
  0, and one whose address wraps to 0, is undefined behavior; at generic address 1, and at address
  0 of space 3 through a space-3 pointer, it gives the byte; an `i32` `alloca` at choice 0 is at
  generic address 4, and a kernel's store and load through it run.
* 10 index checks (`gepZeroTests`, `gepPtr`): an `inbounds` struct index `i32 256` at 8-bit
  pointers selects its field at offset 1 (not the all-zero result), and the load there reads its
  byte; an index whose product leaves the index width is poison under `nusw` and `nuw` on a
  pointer to no block and on one into a live block, and reduces without flags on both; an `inbounds`
  `i16 256` index at index width 8 is poison (its truncation loses its value), and reduces
  without flags.
* 5 store and alignment checks (`alignTests`, `Layout.encode`, `Layout.alignOf`): `void` and
  `label` are not stored, `i8` is; an `i8` shared global with `align 0` is at generic addresses 1
  to 4 for choices 1 to 4 (its alignment 1), and with `align 4` at 4 to 16.
* 4 placement checks (`fitTests`, `Layout.allocaFits`, `sharedCheck`): at 8-bit pointers an
  `alloca` of `[128 x i8]`, and one of `i8` with `align 256`, is undefined behavior (no address
  holds it), and one of `[127 x i8]` runs at address 1; the start refuses a shared global of 200
  bytes in an 8-bit space 3.
* 5 entry checks (`entryTests`, `Program.entry`): the start runs the module's ptx_kernel
  definition of the kernel's name, not a given body of that name (two runs that differ), the
  module's own `@k` runs, and a module with only a helper, or whose `@k` is a helper, refuses the
  start.
* 6 encoding checks (`sizedTests`, `Layout.encodes`, `Layout.encode`): `[0 x void]` has no
  encoding of a poison or an `undef`, nor has `{ i8, [0 x void] }`; the empty aggregates of
  `[0 x void]` and of `[0 x i8]` encode to no bytes.

These run the evaluator on two corpus kernels and 194 small ones, start two more corpus files,
check a third, and the contract on fixed operands; they prove nothing.
-/

namespace MojoProofTest

open MojoProof MojoProof.LLVM MojoProof.Sem FloatLib.Floats.Formats.BinaryInterchange

/-- Test input `i` of buffer `seed`: small multiples of 1/4 and spread-out bit patterns. -/
def input (seed i : Nat) : Model FloatFormat.binary32 :=
  if i % 3 = 0 then Model.ofRat .binary32 ((i : Rat) / 4 - seed)
  else Model.ofNatBits ((i * 2654435761 + seed * 40503) % 2 ^ 32)

mutual
/-- The value of a buffer argument of type `t`: pointer `p` in its pointer fields, empty
structures elsewhere. The recursion through `bufArgs` is structural, so the kernel evaluates it
(`decide +kernel`). -/
def bufArg (p : Ptr) : Ty → Val
  | .ptr _ => .ptr p
  | .struct fs => .agg (bufArgs p fs)
  | _ => .agg []

/-- `bufArg p` of each field type `ts`, in order. -/
def bufArgs (p : Ptr) : List Ty → List Val
  | [] => []
  | t :: ts => bufArg p t :: bufArgs p ts
end

/-- The arguments of a launch of `fn`, for every function: buffer `j` at offset 0 of block
`bufs[j]`, as `bufArg` builds it at parameter `j`'s `byval` type (a pointer if the parameter has
none), one buffer for each of the first `bufs.length` parameters (the rest of `bufs` is dropped
when `fn` has fewer parameters), then the values `extra`. -/
def kernelArgs (fn : Func) (bufs : List Nat) (extra : List Val) : List Val :=
  let tys := fn.params.map fun p => (p.attrs.findSome? fun | .ty "byval" t => some t | _ => none)
  (bufs.zip tys).map (fun (b, t) => bufArg ⟨b, 0⟩ (t.getD (.ptr 0))) ++ extra

/-- `v` is the float `r`, bit for bit, or some NaN if `r` is a NaN. -/
def isF32 (r : Model FloatFormat.binary32) (v : Val) : Bool :=
  match v.float? .float with
  | some x => if r.isNaN then x.isNaN else x.toNatBits == r.toNatBits
  | none => false

/-- A fault as a failure message. -/
def err (e : Fault) : String := s!"{repr e}"

/-- The start of a launch of the kernel of `prog` (the first of `prog.kernels`) with `L`,
buffers `ins` of floats, then an output buffer of `out` floats, then the scalar arguments
`extra`; thread `n` gets oracle `oracle n` and every address choice is `oracle 0`. Input buffer
`j` is a block at address `0x100 * (j + 1)` that `Mem.holds_alloc` proves holds its tensor
(`tensorBytes`, row-major); the output buffer is a block of `4 * out` bytes at `0x10000`. Returns
the start's grid and contexts (`MojoProof.Sem.Grid.start`) and the output buffer's block, or the
fault as a message. The kernel evaluates it, with `Array.anyM.loop` unsealed: at
`vector_addition`'s launch of `vaddTests` in `MojoProofTest.RacySig.trSig_run`. -/
def startF32 (prog : Program) (L : Launch) (oracle : Nat → Nat → Nat)
    (ins : List (List (Model FloatFormat.binary32))) (out : Nat) (extra : List Val) :
    Except String (Grid × (Nat → Ctx) × Nat) := do
  let l := prog.layout
  let some fn := prog.module.funcs.find? (some ·.name == prog.kernels.head?)
    | throw "no kernel"
  let start : Mem × List Nat := ({}, [])
  let (m, bufs) := ins.zipIdx.foldl (init := start) fun (m, acc) (xs, j) =>
    let x : TorchLean.Tensor _ [xs.length] :=
      .ofFlatFn fun k => xs[k.val]'(by simpa [TorchLean.Shape.size] using k.isLt)
    let bs := tensorBytes l (.fp .float) (.ofFloat .float) x
    let (m, b) := m.alloc l 1 (TorchLean.Shape.size [xs.length] * l.size (.fp .float)) 16 true
      false .all (0x100 * (j + 1)) (0x100 * (j + 1)) bs
    (m, acc ++ [b])
  let (m, c) := m.alloc l 1 (4 * out) 16 true false .all 0x10000 0x10000
  let (g, ctx) ← (Grid.start prog fn L (kernelArgs fn (bufs ++ [c]) extra) m (oracle 0)
    oracle).mapError err
  return (g, ctx, c)

/-- The run of the launch that `startF32` starts, with the same arguments: the evaluator
(`MojoProof.Sem.Grid.run`, at most 100 phases of at most 100000 steps per thread and phase)
from the start's grid and contexts. Returns the final grid and the output buffer's block, or the
fault as a message. -/
def gridF32 (prog : Program) (L : Launch) (oracle : Nat → Nat → Nat)
    (ins : List (List (Model FloatFormat.binary32))) (out : Nat) (extra : List Val) :
    Except String (Grid × Nat) := do
  let (g, ctx, c) ← startF32 prog L oracle ins out extra
  let g ← (g.run L ctx 100000 100).mapError err
  return (g, c)

/-- Launch the kernel of `prog` with `L`, buffers `ins` of floats, then an output buffer of
`out` floats, then the scalar arguments `extra`; thread `n` gets oracle `oracle n`. The run is
`gridF32`'s (the start `startF32`): each input buffer is the block `Mem.holds_alloc` proves holds
its tensor (`tensorBytes`, row-major). Returns the output buffer's values; with `race`, a data
race in the run's trace (`fast`, which finds every race the core's `racy` finds) or a write to
the bytes of an `!invariant.load` (`MojoProof.Core.kept`) is a failure. With `tiles := some r`, the
final output block must meet the premises of `Block.holds_of_tiles` row-major from 0, with `f i`
the float decoded at tile `i`, and each `f i` must be `r i` (`isF32`): a tile `i` that fails is
reported as `tile i`. -/
def runF32 (prog : Program) (L : Launch) (oracle : Nat → Nat → Nat)
    (ins : List (List (Model FloatFormat.binary32))) (out : Nat) (extra : List Val)
    (race := false) (tiles : Option (Nat → Model FloatFormat.binary32) := none) :
    Except String (List Val) := do
  let l := prog.layout
  let (g, c) ← gridF32 prog L oracle ins out extra
  if race && fast g.mem.trace then throw "data race"
  if race && !MojoProof.Core.kept sig (g.mem.trace.map (Event.toCore L)).reverse then
    throw "invariant load written"
  if let some r := tiles then
    let some blk := g.mem.blocks c | throw "no output block"
    let t : Ty := .fp .float
    for k in List.finRange (TorchLean.Shape.size [out]) do
      let o := rowMajor l t 0 (TorchLean.Shape.Coord.unlinearize k)
      let bs := blk.read o (l.stored t)
      let ok := match (l.decode t bs).bind (·.float? .float) with
        | some x => o + l.stored t ≤ blk.size && l.encode t (.ofFloat .float x) == some bs &&
            isF32 (r k) (.ofFloat .float x)
        | none => false
      if !ok then throw s!"tile {k}: not the encoding of the reference"
  match g.mem.load l default 1 (.arr out (.fp .float)) ⟨c, 0⟩ (some 4) with
  | .ok (.agg vs) => return vs
  | .ok _ => throw "output buffer holds no array"
  | .error e => throw s!"reading the output: {err e}"

/-- The outputs `vs` are `n` values, the `i`-th `isF32 (f i)`. -/
def check (name : String) (n : Nat) (f : Nat → Model FloatFormat.binary32) :
    Except String (List Val) → Array String
  | .ok vs =>
    if vs.length = n && (vs.zipIdx.all fun (v, i) => isF32 (f i) v) then #[]
    else #[s!"{name}: output differs from the FloatLib reference"]
  | .error e => #[s!"{name}: {e}"]

/-- The run fails with a message containing `msg`. -/
def checkFault (name msg : String) : Except String (List Val) → Array String
  | .error e => if (e.splitOn msg).length > 1 then #[] else #[s!"{name}: wrong fault {e}"]
  | .ok _ => #[s!"{name}: no fault"]

/-- The input buffers of the `vector_addition` tests (`vaddTests`): `input 1` and `input 2` at
100 floats each. -/
def vaddIns : List (List (Model FloatFormat.binary32)) :=
  [(List.range 100).map (input 1), (List.range 100).map (input 2)]

/-- The `vector_addition` tests on program `prog`, on the inputs `vaddIns`; returns the
failures. -/
def vaddTests (prog : Program) : Array String :=
  let ins := vaddIns
  let n : Val := .bits 32 (BitVec.ofNat 32 100)
  let sum (i : Nat) := Model.add (input 1 i) (input 2 i)
  check "vadd (zero oracle)" 100 sum
    (runF32 prog (launch2 4 1 32 1) (fun _ _ => 0) ins 100 [n] true) ++
  check "vadd (mixing oracle)" 100 sum
    (runF32 prog (launch2 4 1 32 1) (fun t i => (t * 31 + i) * 7919 + 1) ins 100 [n] true) ++
  check "vadd (written tiles)" 100 sum
    (runF32 prog (launch2 4 1 32 1) (fun _ _ => 0) ins 100 [n] (tiles := some sum)) ++
  checkFault "vadd (swapped tiles)" "tile 0:"
    (runF32 prog (launch2 4 1 32 1) (fun _ _ => 0) ins 100 [n] (tiles := some (sum <| · ^^^ 1))) ++
  checkFault "vadd (short output)" "access out of bounds"
    (runF32 prog (launch2 4 1 32 1) (fun _ _ => 0) ins 99 [n]) ++
  checkFault "vadd (tid out of range)" "noundef value not defined"
    (runF32 prog (launch2 1 1 1100 1) (fun _ _ => 0) ins 100 [n])

/-- Matrix test entries: small rationals, most not exact in binary32. -/
def entry (seed i : Nat) : Model FloatFormat.binary32 :=
  Model.ofRat .binary32 (((i * (seed + 6) % 19 : Nat) : Rat) / 7 - 1)

/-- Entry `i` of the 64 × 64 product of `entry 1` and `entry 2` (row-major), as the kernel sums:
the first product plus `+0`, then each next product added (`fma` with `fused`). -/
def matmulRef (fused : Bool) (i : Nat) : Model FloatFormat.binary32 :=
  let r := i / 64
  let c := i % 64
  let a (k : Nat) := entry 1 (r * 64 + k)
  let b (k : Nat) := entry 2 (k * 64 + c)
  (List.range' 1 63).foldl (fun acc k => if fused then Model.fma (a k) (b k) acc
      else Model.add acc (Model.mul (a k) (b k)))
    (Model.add (Model.mul (a 0) (b 0)) (Model.ofRat .binary32 0))

/-- The `tiled_matmul` tests on program `prog`; returns the failures. -/
def matmulTests (prog : Program) : Array String :=
  let ins := [(List.range 4096).map (entry 1), (List.range 4096).map (entry 2)]
  let L := launch2 4 4 16 16
  let differ := (List.range 4096).any fun i =>
    (matmulRef false i).toNatBits != (matmulRef true i).toNatBits
  check "tiled_matmul (no contraction)" 4096 (matmulRef false)
    (runF32 prog L (fun _ _ => 0) ins 4096 [] true) ++
  check "tiled_matmul (contraction)" 4096 (matmulRef true)
    (runF32 prog L (fun _ _ => 2) ins 4096 []) ++
  (if differ then #[] else #["tiled_matmul: fused and unfused references agree"]) ++
  match runF32 prog (launch2 1 1 16 16) (fun _ _ => 0) ins 4096 [] true with
  | .ok vs =>
    if (List.range 256).all fun k =>
        let i := k / 16 * 64 + k % 16
        vs[i]?.map (isF32 (matmulRef false i)) == some true then #[]
    else #["tiled_matmul (one block): the first tile differs from the FloatLib reference"]
  | .error e => #[s!"tiled_matmul (one block): {e}"]

/-- The `rsqrt.approx.ftz.f32` contract (`MojoProof.Sem.rsqrt`); returns the failures. -/
def rsqrtTests : Array String :=
  let f (n : Nat) : Model FloatFormat.binary32 := Model.ofNatBits n
  let is (x n r : Nat) : Bool := (rsqrt (f x) n).toNatBits == r
  let nan (x : Nat) : Bool := (rsqrt (f x) 0).isNaN
  let pos (x : Model FloatFormat.binary32) : Bool :=
    x.isFinite && !x.signBit && !x.isZero && !x.isSubnormal
  let spread := (List.range 4096).map fun i => i * 2654435761 % 2 ^ 32
  let fallback := spread.all fun n =>
    !pos (f n) || !rsqrtOk (f n) (f ((rsqrt (f n) 0).toNatBits + 8))
  (if fallback then #[] else #["rsqrt: 8 ulps above the fallback meet the contract"]) ++
  (if is 0 0 0x7f800000 && is 0x80000000 0 0xff800000 && is 1 0 0x7f800000 &&
      is 0x80000001 0 0xff800000 && is 0x7f800000 0 0 && nan 0xff800000 && nan 0x7fc00000 &&
      nan 0xbf800000 then #[] else #["rsqrt: special operands differ from PTX's table"]) ++
  (if is 0x40800000 0x3f000001 0x3f000001 && is 0x40800000 0x3efffffe 0x3efffffe &&
      is 0x40800000 0x3f000002 0x3f000000 && is 0x40800000 0x3efffffd 0x3f000000 then #[]
    else #["rsqrt: at x = 4 the contract misjudges the words near 0.5"])

/-- Three float counterexamples, each a pair of oracle numbers with different results (`rsqrt` of
1, `maxnum` of a signaling NaN and 1, the contracted `(1 + 2 ^ -23) * (1 - 2 ^ -23) - 1`);
returns the failures. -/
def oracleTests : Array String :=
  let f (n : Nat) : Model FloatFormat.binary32 := Model.ofNatBits n
  let rs (n : Nat) := (rsqrt (f 0x3f800000) n).toNatBits
  let mx (n : Nat) := maxnum true (f 0x7fa00000) (f 0x3f800000) n
  let a := f 0x3f800001
  let b := f 0x3f7ffffe
  let ct (n : Nat) := (contract false (Model.mul a b) (f 0xbf800000) (some (a, b)) none n).toNatBits
  (if rs 0x3f800000 == 0x3f800000 && rs 0x3f800001 == 0x3f800001 then #[]
    else #["rsqrt 1: not both 1 and 1 + 2^-23"]) ++
  (if (mx 1).isNaN && (mx 0).toNatBits == 0x3f800000 then #[]
    else #["maxnum sNaN 1: not both a NaN and 1"]) ++
  (if ct 0 == 0 && ct 1 == 0xa8800000 then #[] else #["contraction: not both +0 and -2^-46"])

/-- Program `P` with the layout `Layout.parse` reads from `s` (`P`'s own when `parse` refuses
`s`): the importer refuses a layout none of NVPTX's (`Target.layoutBad`), so a test at such a
layout imports its kernel at NVPTX's layout and runs it at `s`. -/
def atLayout (s : String) (P : Program) : Program :=
  { P with layout := (Layout.parse s).toOption.getD P.layout }

/-- Kernel text `src`, imported and changed by `edit` (none by default; a program built by hand,
which the importer would refuse), started on `blocks` blocks of `threads` threads with skeleton
choices `ch` and payload choices `oracle` (zero by default), on arguments `args b`, where `b`
points to a buffer of 64 bytes (space 1) at address `16 * addr` in space 1 and in the generic
space, allocated in memory `m0`, with the accumulation policy `acc` of `mma` (`gridAcc` by
default) and clusters of `cluster` blocks (1 by default): the layout, the launch, the buffer's
block, the grid and the contexts. -/
def startText (src : String) (threads : Nat) (args : Val → List Val) (blocks := 1)
    (addr := 0x100) (ch : Nat → Nat := fun _ => 0) (oracle : Nat → Nat → Nat := fun _ _ => 0)
    (m0 : Mem := {}) (acc : MmaAcc := gridAcc) (edit : Program → Program := id)
    (cluster : Dim → Nat := fun _ => 1) :
    Except String (Layout × Launch × Nat × Grid × (Nat → Ctx)) := do
  let prog := edit (← importBytes (Target.nvptx.layoutLine ++ src).toUTF8)
  let some fn := prog.module.funcs.find? (some ·.name == prog.kernels.head?)
    | throw "no kernel"
  let (m, c) := m0.alloc prog.layout 1 64 16 true false .all addr addr
  let L := { launch2 blocks 1 threads 1 with acc := acc, cluster := cluster }
  let (g, ctx) ← (Grid.start prog fn L (args (.ptr ⟨c, 0⟩)) m ch oracle).mapError err
  return (prog.layout, L, c, g, ctx)

/-- Run kernel text `src` started as `startText` starts it, with the accumulation policy `acc`,
the program's change `edit` and the clusters `cluster`; `pre` changes the grid after the start. Returns the buffer's
first `n` values of type `ty`. With `rev` the threads first run in reverse order, each until it
waits or returns. A data race in the run's trace (the core's `racy` at `sig`), a disagreement of
`fast` with it, or a write to the bytes of an `!invariant.load` (the core's
`MojoProof.Core.kept` at `sig`) is a failure. -/
def runText (src : String) (threads : Nat) (args : Val → List Val) (n : Nat := 0)
    (blocks := 1) (addr := 0x100) (ty : Ty := .int 32) (rev := false)
    (ch : Nat → Nat := fun _ => 0) (oracle : Nat → Nat → Nat := fun _ _ => 0)
    (m0 : Mem := {}) (pre : Grid → Grid := id) (acc : MmaAcc := gridAcc)
    (edit : Program → Program := id) (cluster : Dim → Nat := fun _ => 1) :
    Except String (List Val) := do
  let (l, L, c, g, ctx) ← startText src threads args blocks addr ch oracle m0 acc edit cluster
  let g := pre g
  let g ← if rev then (g.runAll ctx 1000 (List.range g.threads.size).reverse).mapError err
    else pure g
  let g ← (g.run L ctx 1000 10).mapError err
  let r := MojoProof.Core.racy sig (g.mem.trace.map (Event.toCore L)).reverse
  if r != fast g.mem.trace then throw "fast and racy disagree"
  if r then throw "data race"
  if !MojoProof.Core.kept sig (g.mem.trace.map (Event.toCore L)).reverse then
    throw "invariant load written"
  match g.mem.load l default 1 (.arr n ty) ⟨c, 0⟩ (some 4) with
  | .ok (.agg vs) => return vs
  | .ok _ => throw "buffer holds no array"
  | .error e => throw s!"reading the buffer: {err e}"

/-- Kernel text `src` on one block of 2 threads with the buffer as its argument, run until
both wait, its collective calls completed, and run again in the order `ns` until both wait: the
words in the registers of each thread's innermost frame. -/
def regsAfter (src : String) (ns : List Nat) : Except String (List (List (Option Nat))) := do
  let (_, L, _, g, ctx) ← startText src 2 fun b => [b]
  let g ← (g.runAll ctx 1000 [0, 1]).mapError err
  let (g, _) ← (Grid.fireAll L ctx [0, 1] g).mapError err
  let g ← (g.runAll ctx 1000 ns).mapError err
  return g.threads.toList.map fun
    | .run t | .wait t .. => match t.frames with
      | f :: _ => (List.range f.fn.names.size).map fun r => (f.regs r).bind Val.word?
      | [] => []
    | .done => []

/-- The outputs are the words `ws`. -/
def checkWords (name : String) (ws : List Nat) : Except String (List Val) → Array String
  | .ok vs => if vs.map Val.word? == ws.map some then #[] else #[s!"{name}: wrong words"]
  | .error e => #[s!"{name}: {e}"]

/-- Six small kernels for the `fmul contract` operands a `select` forwards to its result
(`selectProd`), each run (by evaluation) with every contraction choice 0 and with every choice 1
of the oracle, the words stored checked; `a` is `1 + 2 ^ -23`, `b` is `1 - 2 ^ -23`, and `ab - 1`
is `+0` unfused and `-2 ^ -46` (`0xa8800000`) fused. `select contract i1 true` of `a * b` and
`0.0`, then `fsub contract` of 1: `+0` with choice 0 and `-2 ^ -46` with choice 1 (both results
LLVM may give, as it may fold the `select` and fuse). `select contract i1 false` of the same,
which chooses the literal 1.5: `0.5` with both choices (no operands, no fusion). On the vector
condition `<true, false>`: two `fmul contract` arms, `<a * b, 2 * 3>` and `<2 * 3, a * b>`, give
both lanes `+0` with choice 0 and `-2 ^ -46` with choice 1, so each lane fuses its own arm's
operands (lane 1 with the first arm's would give 5); two arms with no operands give `<0.5, 3.5>`
with both choices; one `fmul contract` arm `<a * b, a * b>` and one `fadd` arm `<3.5, 4.5>`
give the product's lane `+0` or `-2 ^ -46` and the other lane its value minus 1 with both
choices, on `<true, false>` (`<+0 or -2 ^ -46, 3.5>`) and on `<false, true>` (`<2.5, +0 or
-2 ^ -46>`). Returns the failures. -/
def selectProdTests : Array String :=
  let a := "0x3FF0000020000000"
  let b := "0x3FEFFFFFC0000000"
  -- the kernel `@k(ptr %0)` of body `body`, run with every contraction choice `o`, the first
  -- `n` words of the buffer
  let run (body : String) (n o : Nat) :=
    runText ("define ptx_kernel void @k(ptr %0) {\n" ++ body ++ "  ret void\n}\n") 1
      (fun p => [p]) n (oracle := fun _ _ => o)
  let scalar (c x : String) := s!"  %2 = fmul contract float {a}, {b}\n\
      %3 = select contract i1 {c}, float %2, float {x}\n\
      %4 = fsub contract float %3, 1.000000e+00\n\
      store float %4, ptr %0, align 4\n"
  -- the constant `<x, y>` of type `<2 x float>`
  let v2 (x y : String) := s!"<float {x}, float {y}>"
  let vec (c d e : String) := s!"  %2 = {d}\n  %3 = {e}\n\
      %4 = select contract <2 x i1> {c}, <2 x float> %2, <2 x float> %3\n\
      %5 = fsub contract <2 x float> %4, {v2 "1.000000e+00" "1.000000e+00"}\n\
      store <2 x float> %5, ptr %0, align 8\n"
  let tf := "<i1 true, i1 false>"
  let ft := "<i1 false, i1 true>"
  let half := v2 "5.000000e-01" "5.000000e-01"
  let both := vec tf s!"fmul contract <2 x float> {v2 a "2.000000e+00"}, {v2 b "3.000000e+00"}"
    s!"fmul contract <2 x float> {v2 "2.000000e+00" a}, {v2 "3.000000e+00" b}"
  let neither := vec tf s!"fadd <2 x float> {v2 "1.000000e+00" "2.000000e+00"}, {half}"
    s!"fadd <2 x float> {v2 "3.000000e+00" "4.000000e+00"}, {half}"
  let prod := s!"fmul contract <2 x float> {v2 a a}, {v2 b b}"
  let sum := s!"fadd <2 x float> {v2 "3.000000e+00" "4.000000e+00"}, {half}"
  checkWords "select of a product, unfused" [0] (run (scalar "true" "0.000000e+00") 1 0) ++
  checkWords "select of a product, fused" [0xa8800000] (run (scalar "true" "0.000000e+00") 1 1) ++
  checkWords "select of the literal, choice 0" [0x3f000000]
    (run (scalar "false" "1.500000e+00") 1 0) ++
  checkWords "select of the literal, choice 1" [0x3f000000]
    (run (scalar "false" "1.500000e+00") 1 1) ++
  checkWords "lanewise select of two products, unfused" [0, 0] (run both 2 0) ++
  checkWords "lanewise select of two products, fused" [0xa8800000, 0xa8800000] (run both 2 1) ++
  checkWords "lanewise select of no products, choice 0" [0x3f000000, 0x40600000]
    (run neither 2 0) ++
  checkWords "lanewise select of no products, choice 1" [0x3f000000, 0x40600000]
    (run neither 2 1) ++
  checkWords "lanewise select of one product, unfused" [0, 0x40600000]
    (run (vec tf prod sum) 2 0) ++
  checkWords "lanewise select of one product, fused" [0xa8800000, 0x40600000]
    (run (vec tf prod sum) 2 1) ++
  checkWords "lanewise select of one product, other condition, unfused" [0x40200000, 0]
    (run (vec ft prod sum) 2 0) ++
  checkWords "lanewise select of one product, other condition, fused" [0x40200000, 0xa8800000]
    (run (vec ft prod sum) 2 1)

/-- info: #[] -/
#guard_msgs in
#eval selectProdTests

/-- `fmul contract` of `a = 0x3FF0000020000000` and `b = 0x3FEFFFFFC0000000` as floats
(`1 + 2 ^ -23` and `1 - 2 ^ -23`), inserted into `{ float }` by `insertvalue`, read back by
`extractvalue`, then `fsub contract` of 1: `+0` with contraction choice 0 and with choice 1. The
frame records the `fmul contract` operands of a register its `fmul` set (`Frame.prods`), and
`extractvalue`'s result has none, so the `fsub` does not fuse. LLVM permits `-2 ^ -46`
(`0xa8800000`) here: InstCombine folds the `extractvalue` of the matching `insertvalue` to the
product, which the code generator may then fuse with the `fsub`. The `+0` with choice 1 rests on
TRUST T9's assumption that the code generator performs no contraction the model does not
represent, here none along such a path. The control, the product read directly as a register,
reaches both words: `selectProdTests`' first two checks (through `select`) and `oracleTests`'
contraction. Returns the failures. -/
def aggPathTests : Array String :=
  let body := "  %2 = fmul contract float 0x3FF0000020000000, 0x3FEFFFFFC0000000\n\
    %3 = insertvalue { float } undef, float %2, 0\n\
    %4 = extractvalue { float } %3, 0\n\
    %5 = fsub contract float %4, 1.000000e+00\n\
    store float %5, ptr %0, align 4\n"
  let run (o : Nat) :=
    runText ("define ptx_kernel void @k(ptr %0) {\n" ++ body ++ "  ret void\n}\n") 1
      (fun p => [p]) 1 (oracle := fun _ _ => o)
  checkWords "insertvalue and extractvalue of a product, choice 0" [0] (run 0) ++
  checkWords "insertvalue and extractvalue of a product, choice 1" [0] (run 1)

/-- info: #[] -/
#guard_msgs in
#eval aggPathTests

/-- `fmul contract` of `a = 0x3FF0000020000000` and `b = 0x3FEFFFFFC0000000` as floats, passed to
the identity helper `define float @id(float %0) { ret float %0 }`, then `fsub contract` of its
result and 1: `+0` with contraction choice 0 and with choice 1. A call's frame starts with no
`fmul contract` operands and its `ret` sets the caller's register with none (`exec`), so the
`fsub` does not fuse. LLVM permits `-2 ^ -46` (`0xa8800000`) here: inlining `@id` makes the
`fsub`'s operand the product, which the code generator may then fuse. The `+0` with choice 1 rests
on TRUST T9's assumption that the code generator performs no contraction the model does not
represent, here none along such a path. The control,
the product read directly as a register, reaches both words: `selectProdTests`' first two checks
and `oracleTests`' contraction. Returns the failures. -/
def callPathTests : Array String :=
  let src := "define float @id(float %0) {\n  ret float %0\n}\n\
    define ptx_kernel void @k(ptr %0) {\n\
    %2 = fmul contract float 0x3FF0000020000000, 0x3FEFFFFFC0000000\n\
    %3 = call float @id(float %2)\n\
    %4 = fsub contract float %3, 1.000000e+00\n\
    store float %4, ptr %0, align 4\n\
    ret void\n}\n"
  let run (o : Nat) := runText src 1 (fun p => [p]) 1 (oracle := fun _ _ => o)
  checkWords "a product through the identity helper, choice 0" [0] (run 0) ++
  checkWords "a product through the identity helper, choice 1" [0] (run 1)

/-- info: #[] -/
#guard_msgs in
#eval callPathTests

/-- `fdiv contract` of `x = 2 ^ 127` (`0x7f000000`) by `0.5`, then `fadd contract` of the quotient
and `y = -2 ^ 127` (`0xff000000`), as floats: `+inf` (`0x7f800000`) with contraction choice 0 and
with choice 1. The quotient `2 ^ 128` overflows to `+inf` when rounded, and only an
`fmul contract`'s result records operands (`Frame.prods`), so the `fadd` does not fuse. LLVM
permits `2 ^ 127` (`0x7f000000`) here: the reciprocal of 0.5 is exact, so the division may be
rewritten as a multiplication by 2.0 with the same rounded result, and the code generator may
then fuse that multiplication with the `fadd` (LangRef, "Fast-Math Flags", `contract`), which
rounds `2 ^ 128 - 2 ^ 127` once. The `+inf` with choice 1 rests on TRUST T9's assumption that the
code generator performs no contraction the model does not represent. Returns the failures. -/
def divPathTests : Array String :=
  let body := "  %2 = fdiv contract float 0x47E0000000000000, 5.000000e-01\n\
    %3 = fadd contract float %2, 0xC7E0000000000000\n\
    store float %3, ptr %0, align 4\n"
  let run (o : Nat) :=
    runText ("define ptx_kernel void @k(ptr %0) {\n" ++ body ++ "  ret void\n}\n") 1
      (fun p => [p]) 1 (oracle := fun _ _ => o)
  checkWords "a quotient by 0.5 and a sum, choice 0" [0x7f800000] (run 0) ++
  checkWords "a quotient by 0.5 and a sum, choice 1" [0x7f800000] (run 1)

/-- info: #[] -/
#guard_msgs in
#eval divPathTests

/-- Two small kernels of the importer's numbering and of vector `getelementptr`. The helper
`@three`, whose labeled block holds the unnamed `add i32 1, 2` then `ret i32 %0`, called and its
result stored: 3 (the `add` is `%0`, LangRef, "Identifiers"). `getelementptr i8, ptr poison,
<1 x i32> zeroinitializer`, a vector of one poison pointer, its lane then set to `null` by
`insertelement` and read back by `extractelement`, compared with `null` by `icmp eq`: 1 (the
vector of `null`; a scalar poison result would make `insertelement` fault). Returns the
failures. -/
def numberingGepTests : Array String :=
  let three := "define i32 @three() {\nentry:\n  add i32 1, 2\n  ret i32 %0\n}\n\
    define ptx_kernel void @k(ptr %0) {\n\
    %2 = call i32 @three()\n\
    store i32 %2, ptr %0, align 4\n\
    ret void\n}\n"
  let gep := "define ptx_kernel void @k(ptr %0) {\n\
    %2 = getelementptr i8, ptr poison, <1 x i32> zeroinitializer\n\
    %3 = insertelement <1 x ptr> %2, ptr null, i32 0\n\
    %4 = extractelement <1 x ptr> %3, i32 0\n\
    %5 = icmp eq ptr %4, null\n\
    %6 = zext i1 %5 to i32\n\
    store i32 %6, ptr %0, align 4\n\
    ret void\n}\n"
  checkWords "an unnamed add returned" [3] (runText three 1 (fun p => [p]) 1) ++
  checkWords "a vector of poison pointers, its lane set to null" [1]
    (runText gep 1 (fun p => [p]) 1)

/-- info: #[] -/
#guard_msgs in
#eval numberingGepTests

/-- Two small kernels for a device function's return attributes: a `void` kernel calls the helper
`@h`, `define <ra> i32 @h() { ret i32 1 }`, and stores its result. At `range(i32 0, 2)` the word 1
is stored (the `ret` runs `withAttrs` on the result, which keeps it); at `noundef range(i32 0, 1)`
the run faults (1 is outside the range, so `withAttrs` gives `poison`, which `noundef` makes
undefined behavior). A kernel cannot return a value (`Func.entryBad`), so return attributes are
tested on a function a kernel calls. Returns the failures. -/
def retAttrTests : Array String :=
  let src (ra : String) := s!"define {ra} i32 @h() \{\n  ret i32 1\n}\n\
    define ptx_kernel void @k(ptr %0) \{\n\
    %2 = call i32 @h()\n\
    store i32 %2, ptr %0, align 4\n\
    ret void\n}\n"
  checkWords "an i32 helper's result in range(i32 0, 2)" [1]
    (runText (src "range(i32 0, 2)") 1 (fun p => [p]) 1) ++
  checkFault "an i32 helper's result outside noundef range(i32 0, 1)" "noundef value not defined"
    (runText (src "noundef range(i32 0, 1)") 1 (fun p => [p]) 1)

/-- info: #[] -/
#guard_msgs in
#eval retAttrTests

/-- Small kernels for attributes, flags and private memory, each with the fault or the words it
must give. -/
def textTests : Array String :=
  let tid := "declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n"
  let bar := "declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #90\n\
    attributes #90 = { convergent }\n"
  let rsqrt := "declare float @llvm.nvvm.rsqrt.approx.ftz.f(float)\n"
  -- the target of the kernels that call the barrier, a shuffle or `rsqrt.approx.ftz.f32` (group
  -- #92 on their `define`): `Func.check` refuses such a call in a module with no target or no
  -- PTX ISA version, and the barrier at sm_80 with no `+ptxNN` (`Func.targetBad`)
  let cpu := "attributes #92 = { \"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx81,+sm_80\" }\n"
  let none (_ : Val) : List Val := []
  let buf (b : Val) : List Val := [b]
  -- every thread publishes its alloca at slot `tid` of the buffer
  let numbered := "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
      %2 = alloca i32, align 4\n\
      %3 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      %4 = getelementptr inbounds i64, ptr addrspace(1) %0, i32 %3\n\
      store ptr %2, ptr addrspace(1) %4, align 8\n\
      ret void\n\
    }\n" ++ tid
  let numbers (rev : Bool) : Except String (List Ptr) := do
    (← runText numbered 2 buf 2 (ty := .ptr 0) (rev := rev)).mapM fun
      | .ptr p => pure p
      | _ => throw "not a pointer"
  -- the address of an alloca, as `ptrtoint` reads it, under skeleton choices `ch` and payload
  -- choices `oracle`
  let addressed (ch : Nat → Nat) (oracle : Nat → Nat → Nat) : Except String (List (Option Nat)) :=
    (·.map Val.word?) <$> runText "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
      %2 = alloca i32, align 4\n\
      %3 = ptrtoint ptr %2 to i64\n\
      store i64 %3, ptr addrspace(1) %0, align 8\n\
      ret void\n\
    }\n" 1 buf 1 (ty := .int 64) (ch := ch) (oracle := oracle)
  -- thread 0 publishes its alloca, thread 1 reads through it while thread 0 waits
  let publish (q : String) := "define ptx_kernel void @k(ptr addrspace(1) %0) #92 {\n\
      %2 = alloca i32, align 4\n\
      store i32 7, ptr %2, align 4\n\
      %3 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      %4 = icmp eq i32 %3, 0\n\
      br i1 %4, label %5, label %6\n\
    5:\n\
      store ptr %2, ptr addrspace(1) %0, align 8\n\
      br label %6\n\
    6:\n\
      call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)\n\
      %7 = load ptr, ptr addrspace(1) %0, align 8\n\
      %8 = load i32, ptr " ++ q ++ ", align 4\n\
      call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)\n\
      ret void\n\
    }\n" ++ tid ++ bar ++ cpu
  -- the threads whose `%reg.x` is 0 store 1 to word 0, then all execute `sync`, then the others
  -- store 2
  let barCall := "call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)\n"
  let shflCall := "%s = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 0, i32 1, i32 31)\n"
  let shflDecl := "declare i32 @llvm.nvvm.shfl.sync.bfly.i32(i32, i32, i32, i32) #91\n\
    attributes #91 = { convergent }\n"
  -- thread 0 runs store `a`; thread 1 stores 2 at byte 4 of the buffer (`%4`); no barrier
  let pair (a : String) := "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
      %2 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      %3 = icmp eq i32 %2, 0\n\
      %4 = getelementptr inbounds i8, ptr addrspace(1) %0, i64 4\n\
      br i1 %3, label %5, label %6\n\
    5:\n" ++ a ++ "ret void\n\
    6:\n\
      store i32 2, ptr addrspace(1) %4, align 4\n\
      ret void\n\
    }\n" ++ tid
  -- the threads with `tid` 0 run `first`, then every thread waits at a barrier
  let diverge (first : String) := "define ptx_kernel void @k() #92 {\n\
      %1 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      %2 = icmp eq i32 %1, 0\n\
      br i1 %2, label %3, label %4\n\
    3:\n" ++ first ++ "4:\n" ++ barCall ++ "ret void\n\
    }\n" ++ tid ++ bar ++ cpu
  -- every thread writes to word `tid` the `bfly` shuffle of its `tid` with mask `mask`; the
  -- threads with `tid` 0 run `first` before
  let shuffle (mask : String) (first := "br label %5\n") :=
    "define ptx_kernel void @k(ptr addrspace(1) %0) #92 {\n\
      %2 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      %3 = icmp eq i32 %2, 0\n\
      br i1 %3, label %4, label %5\n\
    4:\n" ++ first ++ "5:\n\
      %6 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 " ++ mask ++ ", i32 %2, i32 1, i32 31)\n\
      %7 = getelementptr inbounds i32, ptr addrspace(1) %0, i32 %2\n\
      store i32 %6, ptr addrspace(1) %7, align 4\n\
      ret void\n\
    }\n" ++ tid ++ shflDecl ++ cpu
  let race (sync : String) (reg := "tid") :=
    let w (v : String) := s!"store i32 {v}, ptr addrspace(1) %0, align 4\n"
    s!"define ptx_kernel void @k(ptr addrspace(1) %0) #92 \{\n\
      %2 = call i32 @llvm.nvvm.read.ptx.sreg.{reg}.x()\n\
      %3 = icmp eq i32 %2, 0\n\
      br i1 %3, label %4, label %5\n\
    4:\n" ++ w "1" ++ "br label %5\n\
    5:\n" ++ sync ++ "br i1 %3, label %7, label %6\n\
    6:\n" ++ w "2" ++ "br label %7\n\
    7:\n\
      ret void\n\
    }\n" ++ s!"declare i32 @llvm.nvvm.read.ptx.sreg.{reg}.x()\n" ++ bar ++ shflDecl ++ cpu
  -- thread 0 stores 0 to word 0; after a barrier, every thread runs `atomicrmw op` on it with
  -- operand `x` (default `tid + 1`), then `after`
  let atomic (op : String) (x := "i32 %6") (after := "") :=
    "define ptx_kernel void @k(ptr addrspace(1) %0) #92 {\n\
      %2 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      %3 = icmp eq i32 %2, 0\n\
      br i1 %3, label %4, label %5\n\
    4:\n\
      store i32 0, ptr addrspace(1) %0, align 4\n\
      br label %5\n\
    5:\n" ++ barCall ++ "%6 = add i32 %2, 1\n\
      %7 = atomicrmw " ++ op ++ " ptr addrspace(1) %0, " ++ x ++ " seq_cst, align 4\n" ++ after ++
      "ret void\n\
    }\n" ++ tid ++ bar ++ cpu
  let rmw2 (op : String) :=
    "%8 = atomicrmw " ++ op ++ " ptr addrspace(1) %0, i32 %6 seq_cst, align 4\n"
  let root (fm : String) := "define ptx_kernel void @k(ptr addrspace(1) %0) #92 {\n\
      %2 = call " ++ fm ++ "float @llvm.nvvm.rsqrt.approx.ftz.f(float -1.0)\n\
      store float %2, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n" ++ rsqrt ++ cpu
  checkFault "barrier 16" "barrier number outside 0-15" (runText ("define ptx_kernel void @k() #92 \
      {\n\
      call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 16)\n\
      ret void\n\
    }\n" ++ bar ++ cpu) 2 none) ++
  checkFault "monotonic atomicrmw" "atomicrmw other than seq_cst at system scope"
    (runText "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
      %2 = atomicrmw add ptr addrspace(1) %0, i32 1 monotonic, align 4\n\
      ret void\n\
    }" 1 buf) ++
  checkFault "call-site noundef" "noundef value not defined"
    (runText "define void @f(i32 %0) {\n\
      ret void\n\
    }\n\
    define ptx_kernel void @k() {\n\
      call void @f(i32 noundef poison)\n\
      ret void\n\
    }" 1 none) ++
  checkFault "call-site attribute" "call-site attribute other than noundef"
    (runText "define void @f(i32 %0) {\n\
      ret void\n\
    }\n\
    define ptx_kernel void @k() {\n\
      call void @f(i32 range(i32 0, 2) 1)\n\
      ret void\n\
    }" 1 none) ++
  -- The call boundary on programs built by hand (`Func.callBad`, `Func.convBad`,
  -- `Func.callTypeBad`, the importer's definitions, which the caller's start runs by
  -- `Func.callsBad`): the callee's parameter given `byref(i32)`, which the call's argument lacks;
  -- the callee given the calling convention ptx_kernel; an intrinsic's declaration given it
  -- (refused with every declaration, `Func.declBad`); the call of `tid.x` given one argument,
  -- where its declaration has no parameter; the declaration given a parameter marked
  -- `byval(i32)` and the call an unmarked pointer argument, refused with every declaration too:
  -- a declaration takes no parameter marked `byval`.
  (let src := "declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    define void @f(ptr %0) {\n\
      ret void\n\
    }\n\
    define ptx_kernel void @k(ptr %0) {\n\
      %2 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      call void @f(ptr %0)\n\
      ret void\n\
    }"
   let onF (n : String) (e : Func → Func) (P : Program) : Program :=
     { P with module := { P.module with
         funcs := P.module.funcs.map fun g => if g.name == n then e g else g } }
   checkFault "call-site ABI attribute, by hand" "a call that has its argument 0 (from 0) with \
       the ABI attributes none, and parameter 0 of '@f' with byref(i32)"
     (runText src 1 (fun b => [b]) (edit := onF "f" fun g =>
       { g with params := g.params.map ({ · with attrs := [.ty "byref" (.int 32)] }) })) ++
   checkFault "call of a ptx_kernel definition, by hand" "a call that calls '@f', which has the \
       calling convention ptx_kernel"
     (runText src 1 (fun b => [b]) (edit := onF "f" ({ · with cconv := some "ptx_kernel" }))) ++
   checkFault "intrinsic declared ptx_kernel, by hand" "the declaration of \
       '@llvm.nvvm.read.ptx.sreg.tid.x' has the calling convention ptx_kernel"
     (runText src 1 (fun b => [b]) (edit := onF "llvm.nvvm.read.ptx.sreg.tid.x"
       ({ · with cconv := some "ptx_kernel" }))) ++
   (let tid := "llvm.nvvm.read.ptx.sreg.tid.x"
    let withArg (P : Program) : Program := onF "k" (fun g => { g with
      blocks := g.blocks.map fun b => { b with stmts := b.stmts.map fun st => match st.inst with
        | .call fm r (.fn n) [] => if n == tid then
            { st with inst := .call fm r (.fn n) [(⟨.ptr 0, .loc 0⟩, [])] } else st
        | _ => st } }) P
    checkFault "call of tid.x with one argument, by hand" "a call of \
        @llvm.nvvm.read.ptx.sreg.tid.x with 1 argument, declared with 0 parameters in @k"
      (runText src 1 (fun b => [b]) (edit := withArg)) ++
    checkFault "byval declaration called without byval, by hand" "the declaration of \
        '@llvm.nvvm.read.ptx.sreg.tid.x' has a parameter marked byval"
      (runText src 1 (fun b => [b]) (edit := fun P => onF tid (fun g => { g with
        params := [{ ty := .ptr 0, attrs := [.ty "byval" (.int 32)], name := Option.none }] })
          (withArg P)))) ++
   checkWords "calls of an intrinsic and a defined function, by hand (control)" []
     (runText src 1 (fun b => [b]))) ++
  checkFault "noundef kernel parameter" "noundef value not defined"
    (runText "define ptx_kernel void @k(i32 noundef %0) {\n\
      ret void\n\
    }" 1 fun _ => [.poison]) ++
  checkFault "!noundef load" "noundef load not defined" (runText "define ptx_kernel void @k() {\n\
      %1 = alloca i32, align 4\n\
      %2 = load i32, ptr %1, align 4, !noundef !0\n\
      ret void\n\
    }\n\
    !0 = !{}" 1 none) ++
  checkFault "!range load" "carries !range !0, a metadata kind this library does not read"
    (runText "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
      %2 = load i32, ptr addrspace(1) %0, align 4, !range !0\n\
      ret void\n\
    }\n\
    !0 = !{i32 0, i32 1}" 1 buf) ++
  checkFault "another thread's alloca" "access to another thread's or block's memory"
    (runText (publish "%7") 2 buf) ++
  checkWords "own alloca" [] (runText (publish "%2") 2 buf) ++
  (match numbers false, numbers true with
    | .ok [p, q], .ok ps =>
      (if ps = [p, q] then #[] else #["alloca numbers depend on the schedule"]) ++
        (if p.block ≠ q.block then #[] else #["two threads' allocas share a number"])
    | .error e, _ | _, .error e => #[s!"alloca numbers: {e}"]
    | _, _ => #["alloca numbers: not two pointers"]) ++
  (match addressed (fun _ => 0) (fun _ _ => 0), addressed (fun _ => 0) (fun _ _ => 7),
      addressed (fun _ => 3) (fun _ _ => 0) with
    | .ok a, .ok b, .ok d =>
      (if a = b then #[] else #["alloca addresses depend on the float oracle"]) ++
        (if a ≠ d then #[] else #["alloca addresses do not come from the skeleton choices"])
    | .error e, _, _ | _, .error e, _ | _, _, .error e => #[s!"alloca addresses: {e}"]) ++
  checkWords "byval copy per thread" [9, 5]
    (runText ("define ptx_kernel void @k(ptr byval(i32) %0, ptr addrspace(1) %1) #92 {\n\
      %3 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      %4 = icmp eq i32 %3, 0\n\
      br i1 %4, label %5, label %6\n\
    5:\n\
      store i32 9, ptr %0, align 4\n\
      br label %6\n\
    6:\n\
      call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)\n\
      %7 = load i32, ptr %0, align 4\n\
      %8 = getelementptr inbounds i32, ptr addrspace(1) %1, i32 %3\n\
      store i32 %7, ptr addrspace(1) %8, align 4\n\
      ret void\n\
    }\n" ++ tid ++ bar ++ cpu) 2 (fun b => [.bits 32 5, b]) 2) ++
  checkFault "race in a block" "data race" (runText (race "") 2 buf) ++
  checkWords "barrier in a block" [2] (runText (race barCall) 2 buf 1) ++
  checkFault "race across blocks" "data race" (runText (race barCall "ctaid") 1 buf 1 2) ++
  checkFault "shuffle in a warp" "data race" (runText (race shflCall) 2 buf) ++
  checkFault "overlapping vector store" "data race"
    (runText (pair "store <2 x i32> <i32 1, i32 1>, ptr addrspace(1) %0, align 8\n") 2 buf) ++
  checkWords "adjacent stores" [1, 2]
    (runText (pair "store i32 1, ptr addrspace(1) %0, align 4\n") 2 buf 2) ++
  checkFault "barrier with a returned thread" "aligned barrier with a returned thread"
    (runText (diverge "ret void\n") 2 none) ++
  checkFault "divergent barriers" "threads of a block at different barriers"
    (runText (diverge (barCall ++ "br label %4\n")) 2 none) ++
  checkWords "shuffle" [1, 0] (runText (shuffle "-1") 2 buf 2) ++
  checkFault "partial shuffle mask" "partial member mask" (runText (shuffle "3") 2 buf) ++
  checkFault "shuffle with a returned lane" "returned lane"
    (runText (shuffle "-1" "ret void\n") 2 buf) ++
  checkFault "divergent shuffles" "different collectives" (runText (shuffle "-1"
    "%d = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 0, i32 1, i32 31)\nbr label %5\n")
    2 buf) ++
  checkWords "atomics" [6] (runText (atomic "add") 3 buf 1) ++
  -- Every thread runs a second `atomicrmw` after its `add`; `add` twice gives 12, but an `or`
  -- races with the other threads' `add` (their order changes the word)
  checkWords "atomics, twice" [12] (runText (atomic "add" (after := rmw2 "add")) 3 buf 1) ++
  checkFault "atomics of two operations" "data race"
    (runText (atomic "add" (after := rmw2 "or")) 3 buf 1) ++
  checkFault "atomic i24" "power of two" (runText (atomic "add" "i24 1") 3 buf 1) ++
  -- The two orders of two threads' `atomicrmw add` give the same registers
  (match regsAfter (atomic "add" (after := barCall)) [0, 1],
      regsAfter (atomic "add" (after := barCall)) [1, 0] with
    | .ok rs, .ok rs' =>
      if rs.length == 2 && rs.all (!·.isEmpty) && rs == rs' then #[]
      else #["atomics, both orders: the threads differ"]
    | .error e, _ | _, .error e => #[s!"atomics, both orders: {e}"]) ++
  checkFault "atomic xchg" "two updates do not commute" (runText (atomic "xchg") 3 buf 1) ++
  checkFault "atomic sub" "not in the admitted operations" (runText (atomic "sub") 3 buf 1) ++
  checkFault "float atomic" "float atomicrmw" (runText (atomic "fadd" "float 1.0") 3 buf 1) ++
  checkFault "atomic result used" "result is used"
    (runText (atomic "add" (after := "%8 = add i32 %7, 1\n")) 3 buf 1) ++
  checkFault "invariant load written" "invariant load written"
    (runText "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
      store i32 1, ptr addrspace(1) %0, align 4\n\
      %2 = load i32, ptr addrspace(1) %0, align 4, !invariant.load !0\n\
      ret void\n\
    }\n\
    !0 = !{}" 1 buf) ++
  checkFault "invariant load, then a store to its bytes" "invariant load written"
    (runText "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
      %2 = load i32, ptr addrspace(1) %0, align 4, !invariant.load !0\n\
      store i32 1, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n\
    !0 = !{}" 1 buf) ++
  checkFault "norecurse recursion" "recursion of a norecurse function"
    (runText "define void @f(i32 %0) #0 {\n\
      %2 = icmp eq i32 %0, 0\n\
      br i1 %2, label %3, label %4\n\
    3:\n\
      ret void\n\
    4:\n\
      call void @f(i32 0)\n\
      ret void\n\
    }\n\
    define ptx_kernel void @k() {\n\
      call void @f(i32 1)\n\
      ret void\n\
    }\n\
    attributes #0 = { norecurse }" 1 none) ++
  checkFault "willreturn" "function attribute willreturn"
    (runText "define void @f() #0 {\n\
      ret void\n\
    }\n\
    define ptx_kernel void @k() {\n\
      call void @f()\n\
      ret void\n\
    }\n\
    attributes #0 = { willreturn }" 1 none) ++
  checkFault "nonnull null" "noundef value not defined"
    (runText "define void @f(ptr noundef nonnull %0) {\n\
      ret void\n\
    }\n\
    define ptx_kernel void @k() {\n\
      call void @f(ptr null)\n\
      ret void\n\
    }" 1 none) ++
  (match runText (root "nnan ") 1 buf 1 with
    | .ok [.poison] => #[]
    | _ => #["nnan rsqrt.approx of -1: not poison"]) ++
  (match runText (root "") 1 buf 1 with
    | .ok [.bits _ _] => #[]
    | _ => #["rsqrt.approx of -1: no word"]) ++
  checkFault "nsz fdiv" "fast-math flags nsz" (runText "define ptx_kernel void @k() {\n\
      %1 = fdiv nsz float 1.0, -0.0\n\
      ret void\n\
    }" 1 none) ++
  checkFault "nnan call" "fast-math flags on a call" (runText "define float @g(float %0) {\n\
      ret float %0\n\
    }\n\
    define ptx_kernel void @k() {\n\
      %1 = call nnan float @g(float 1.0)\n\
      ret void\n\
    }" 1 none)

/-- Small kernels for parameter attributes, declarations and globals, each with the fault or the
words it must give. -/
def paramAttrTests : Array String :=
  let none (_ : Val) : List Val := []
  let buf (b : Val) : List Val := [b]
  -- a `<2 x i32>` argument under `noundef range(i32 0, 1)`
  let vrange (v : List Nat) := runText "define ptx_kernel void @k(<2 x i32> noundef \
      range(i32 0, 1) %0) {\n\
      ret void\n\
    }" 1 fun _ => [.vec (v.map fun x => .bits 32 (BitVec.ofNat 32 x))]
  -- the buffer as a pointer parameter with attributes `attrs`, at address `16 * a`
  let ptrAttr (attrs : String) (a : Nat) :=
    runText ("define ptx_kernel void @k(ptr addrspace(1) " ++ attrs ++ " %0) {\n\
      ret void\n\
    }") 1 buf (addr := a)
  -- an `alloca`'s pointer, at address `4 * a`, to `lifetime.start` declared with attributes
  -- `attrs`
  let marker (attrs : String) (a : Nat) :=
    runText ("define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
      %2 = alloca i32, align 4\n\
      call void @llvm.lifetime.start.p0(ptr %2)\n\
      ret void\n\
    }\n\
    declare void @llvm.lifetime.start.p0(ptr " ++ attrs ++ ")") 1 buf (ch := fun _ => a)
  let shared (g : String) := runText ("@g = " ++ g ++ ", align 4\n\
    define ptx_kernel void @k() {\n\
      store i32 1, ptr addrspace(3) @g, align 4\n\
      ret void\n\
    }") 1 none
  -- `cp.async.wait.group` on operand `x`, whose parameter is `immarg`, in a kernel at sm_80 (the
  -- instruction requires sm_80 or higher): the importer refuses a register (`Intrinsic.imm`), and
  -- so it does at the barrier's operand, declared `immarg` (`Module.check`)
  let wait (x : String) := runText ("define ptx_kernel void @k() #1 {\n\
      %1 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      call void @llvm.nvvm.cp.async.wait.group(i32 " ++ x ++ ")\n\
      ret void\n\
    }\n\
    declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    declare void @llvm.nvvm.cp.async.wait.group(i32 immarg)\n\
    attributes #1 = { \"target-cpu\"=\"sm_80\" }") 1 none
  -- a phi with attachments `md`
  let phi (md : String) := runText ("define ptx_kernel void @k() {\n\
      br label %1\n\
    1:\n\
      %2 = phi i32 [ 0, %0 ]" ++ md ++ "\n\
      ret void\n\
    }\n\
    !0 = !{}") 1 none
  checkFault "vector range" "noundef value not defined" (vrange [0, 2]) ++
  checkWords "vector range (in range)" [] (vrange [0, 0]) ++
  checkFault "nonnull at address 0" "noundef value not defined" (ptrAttr "noundef nonnull" 0) ++
  checkWords "nonnull (control)" [] (ptrAttr "noundef nonnull" 1) ++
  checkFault "align 64 at address 16" "noundef value not defined" (ptrAttr "noundef align 64" 1) ++
  checkWords "align 64 at address 4096" [] (ptrAttr "noundef align 64" 0x100) ++
  checkFault "intrinsic align" "noundef value not defined" (marker "noundef align 64" 4) ++
  checkWords "intrinsic align (control)" [] (marker "noundef align 64" 16) ++
  checkFault "intrinsic dereferenceable" "parameter attribute dereferenceable"
    (marker "dereferenceable(4)" 16) ++
  checkFault "intrinsic function attribute" "function attribute noreturn"
    (runText "define ptx_kernel void @k() #1 {\n\
      call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)\n\
      ret void\n\
    }\n\
    declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #0\n\
    attributes #0 = { noreturn }\n\
    attributes #1 = { \"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx81,+sm_80\" }" 1 none) ++
  checkFault "immarg (import)" "not a constant, where the intrinsic takes a constant"
    (wait "%1") ++
  checkWords "immarg (constant)" [] (wait "0") ++
  checkFault "immarg (declared)" "where the declaration marks the parameter immarg"
    (runText "define ptx_kernel void @k() #1 {\n\
      %1 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
      call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 %1)\n\
      ret void\n\
    }\n\
    declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
    declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 immarg) #0\n\
    attributes #0 = { convergent }\n\
    attributes #1 = { \"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx81,+sm_80\" }" 1 none) ++
  checkFault "constant shared global" "store to read-only memory"
    (shared "internal addrspace(3) constant i32 undef") ++
  checkWords "shared global (control)" [] (shared "internal addrspace(3) global i32 undef") ++
  checkFault "external constant shared global" "external constant shared global"
    (shared "external addrspace(3) constant i32") ++
  checkFault "phi metadata" "!noundef !0 on a phi, which LangRef allows"
    (phi ", !noundef !0") ++
  checkWords "phi (control)" [] (phi "")

/-- Small kernels for intrinsic declarations' attributes, each with the fault or the words it must
give. An intrinsic declaration may make only the promises its member keeps (`Intrinsic.effects`);
each refused declaration has a control with the attributes LLVM itself declares (those of the
corpus files), which runs. -/
def intrinsicAttrTests : Array String :=
  let none (_ : Val) : List Val := []
  -- the target of the kernels that call the barrier or a shuffle (group #1 on their `define`)
  let cpu := "\nattributes #1 = { \"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx81,+sm_80\" }"
  -- one barrier, declared with attributes `attrs`
  let barrier (attrs : String) := runText ("define ptx_kernel void @k() #1 {\n\
      call void @llvm.nvvm.barrier.cta.sync.aligned.all(i32 0)\n\
      ret void\n\
    }\n\
    declare void @llvm.nvvm.barrier.cta.sync.aligned.all(i32) #0\n\
    attributes #0 = { " ++ attrs ++ " }" ++ cpu) 2 none
  -- a `bfly` shuffle of two lanes, declared with attributes `attrs`
  let shuffle (attrs : String) := runText ("define ptx_kernel void @k() #1 {\n\
      %1 = call i32 @llvm.nvvm.shfl.sync.bfly.i32(i32 -1, i32 0, i32 1, i32 31)\n\
      ret void\n\
    }\n\
    declare i32 @llvm.nvvm.shfl.sync.bfly.i32(i32, i32, i32, i32) #0\n\
    attributes #0 = { " ++ attrs ++ " }" ++ cpu) 2 none
  -- `lifetime.start` on the thread's `alloca`, declared with parameter attributes `ps` and
  -- function attributes `attrs`
  let marker (ps attrs : String) := runText ("define ptx_kernel void @k() {\n\
      %1 = alloca i32, align 4\n\
      call void @llvm.lifetime.start.p0(ptr %1)\n\
      ret void\n\
    }\n\
    declare void @llvm.lifetime.start.p0(ptr " ++ ps ++ ") #0\n\
    attributes #0 = { " ++ attrs ++ " }") 1 none
  -- elements `k` and `k + 1` of a `<4 x i32>`, declared with `attrs`; past the vector, the
  -- importer refuses the module whatever the attributes (`Module.check`'s static check,
  -- `extractBad`: its message names the block and the statement, which `Func.check`'s does not)
  let extract (k : Nat) (attrs : String) := runText ("define ptx_kernel void @k() {\n\
      %1 = call <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32> <i32 1, i32 2, i32 3, \
      i32 4>, i64 " ++ toString k ++ ")\n\
      ret void\n\
    }\n\
    declare <2 x i32> @llvm.vector.extract.v2i32.v4i32(<4 x i32>, i64 immarg) #0\n\
    attributes #0 = { " ++ attrs ++ " }") 1 none
  let lifetime := "nocallback nofree nosync nounwind willreturn memory(argmem: readwrite)"
  let pure := "nocallback nofree nosync nounwind speculatable willreturn memory(none)"
  let past := "at index 4, not a multiple of the result's 2 lanes with the result inside the \
    source's 4 lanes in '@k' (block '%0', statement 0)"
  checkFault "nosync barrier" "function attribute nosync" (barrier "convergent nosync") ++
  checkFault "willreturn barrier" "function attribute willreturn"
    (barrier "convergent willreturn") ++
  checkFault "memory(none) barrier" "function attribute memory"
    (barrier "convergent memory(none)") ++
  checkFault "memory(argmem: readwrite) barrier" "function attribute memory"
    (barrier "convergent memory(argmem: readwrite)") ++
  checkFault "barrier without convergent" "declared without convergent" (barrier "nounwind") ++
  checkWords "barrier (control)" [] (barrier "convergent nocallback nounwind") ++
  checkWords "barrier memory(readwrite)" [] (barrier "convergent memory(readwrite)") ++
  checkFault "nosync shuffle" "function attribute nosync" (shuffle "convergent nosync") ++
  checkFault "speculatable shuffle" "function attribute speculatable"
    (shuffle "convergent speculatable") ++
  checkFault "shuffle without convergent" "declared without convergent"
    (shuffle "nocallback nounwind memory(inaccessiblemem: readwrite)") ++
  checkWords "shuffle (control)" []
    (shuffle "convergent nocallback nounwind memory(inaccessiblemem: readwrite)") ++
  checkFault "speculatable lifetime" "function attribute speculatable"
    (marker "captures(none)" (lifetime ++ " speculatable")) ++
  checkFault "lifetime memory(argmem: read)" "function attribute memory"
    (marker "captures(none)" "nocallback nofree nosync nounwind willreturn memory(argmem: read)") ++
  checkFault "lifetime memory(none)" "function attribute memory"
    (marker "captures(none)" "nounwind memory(none)") ++
  checkFault "readonly lifetime" "parameter attribute readonly" (marker "readonly" lifetime) ++
  checkFault "unknown memory location" "memory location kind"
    (marker "captures(none)" "memory(othermem: readwrite)") ++
  checkWords "lifetime (control)" [] (marker "captures(none)" lifetime) ++
  checkFault "nocreateundeforpoison extract past the source" past
    (extract 4 (pure ++ " nocreateundeforpoison")) ++
  checkFault "extract past the source" past (extract 4 pure) ++
  checkWords "nocreateundeforpoison extract in range" []
    (extract 2 (pure ++ " nocreateundeforpoison")) ++
  checkWords "extract (control)" [] (extract 2 pure)

/-- Small kernels for the start's check of the caller's memory, each with the fault or the words it
must give. A pointer argument to the number that thread 1's `alloca` takes is refused in both
orders; so is a pointer to a caller's block above `next`, and a load through null when the
caller's memory has a block 0; an `alloca` whose number is in use is refused; the control (a
pointer to the buffer) runs. A caller's block above `next` that nothing names is still there
after the run, and one at the number of the launch's first allocation (the dynamic shared
memory, after the buffer at 1) makes the launch unsupported. -/
def startMemTests : Array String :=
  let blk : Sem.Block :=
    { space := 1, size := 4, live := true, readOnly := false, owner := Owner.all,
      bytes := fun _ => .undef, addr := 0, gaddr := 0 }
  -- two threads each `alloca` and then read the address of their argument; the start memory has
  -- the buffer (block 1) and the dynamic shared memory (block 2), so with `next` 3 thread 1's
  -- `alloca` would take `3 + Nat.pair 1 0 = 5`, the number the argument names
  let dangling (args : Val → List Val) (rev : Bool) (m0 : Mem := {}) (pre : Grid → Grid := id) :=
    runText "define ptx_kernel void @k(ptr %0) {\n\
      %2 = alloca i32, align 4\n\
      %3 = ptrtoint ptr %0 to i64\n\
      ret void\n\
    }\n" 2 args (rev := rev) (m0 := m0) (pre := pre)
  let block0 : Mem := { blocks := fun c => if c = 0 then some blk else Option.none }
  -- `ret void` with the buffer as argument, on a caller's memory with block `b`: block `b` is
  -- still there after the run
  let keep (b : Nat) : Except String (List Val) := do
    let (_, L, _, g, ctx) ← startText "define ptx_kernel void @k(ptr %0) {\n  ret void\n}\n" 2
      (fun p => [p]) (m0 := { blocks := fun c => if c = b then some blk else Option.none })
    let g ← (g.run L ctx 1000 10).mapError err
    if (g.mem.blocks b).isSome then return [] else throw s!"block {b} gone"
  checkFault "pointer argument to a later alloca" "caller memory naming a block from next on"
    (dangling (fun _ => [.ptr ⟨5, 0⟩]) false) ++
  checkFault "pointer argument to a later alloca, reverse order"
    "caller memory naming a block from next on" (dangling (fun _ => [.ptr ⟨5, 0⟩]) true) ++
  checkFault "pointer argument to a block above next" "caller memory naming a block from next on"
    (dangling (fun _ => [.ptr ⟨40, 0⟩]) true
      { blocks := fun c => if c = 40 then some blk else Option.none }) ++
  checkFault "alloca number in use" "alloca number in use"
    (dangling (fun b => [b]) false (pre := fun g => { g with mem := g.mem.set g.mem.next blk })) ++
  checkWords "pointer argument to the buffer (control)" [] (dangling (fun b => [b]) true) ++
  checkWords "caller block above next kept" [] (keep 40) ++
  checkFault "caller block at the launch's first number" "launch block number in use" (keep 2) ++
  checkFault "load through null with a block 0" "caller memory with next 0 or a block 0"
    (runText "define ptx_kernel void @k(ptr %0) {\n\
        %2 = load i32, ptr %0, align 4\n\
        ret void\n\
      }\n" 1 (fun _ => [.ptr ⟨0, 0⟩]) (m0 := block0))

/-- The atomics check (`Stmt.checkAtomic`) on the reduction kernel of the corpus, the only
corpus file with an `atomicrmw` (`%103 = atomicrmw add`, `%103` unused): the file passes, and its
twins with `xchg` for `add` and with `%103` used are refused. -/
def atomicTests : IO (Array String) := do
  let src ← IO.FS.readFile "tests/corpus/reduction/\
    reduction_reduction_sum_kernel_SIMD_DTy6A6AcB6A6AcB_950d42eb4d93545d.nvptx.ll"
  let rmw := "%103 = atomicrmw add ptr %0, i32 %101 seq_cst, align 4\n"
  -- every statement of every function of `text` passes the check
  let checkAll (text : String) : Except String (List Val) := do
    let prog ← importBytes text.toUTF8
    for fn in prog.module.funcs do
      for b in fn.blocks do
        for st in b.stmts do (st.checkAtomic fn).mapError fun e => s!"{repr e}"
    return []
  if (src.splitOn rmw).length != 2 then return #["reduction: its atomicrmw not found"]
  return checkWords "reduction atomics" [] (checkAll src) ++
    checkFault "reduction, xchg" "two updates do not commute"
      (checkAll (src.replace rmw (rmw.replace "add" "xchg"))) ++
    checkFault "reduction, result used" "result is used"
      (checkAll (src.replace rmw (rmw ++ "%t = add i32 %103, 1\n")))

/-- `step_pending` on one launch: kernel text `src` on one block of 2 threads with the buffer as
its argument, each thread in turn stepped until it waits or returns. A step that puts other than
the thread's pending accesses (`Thread.pending`) in front of the trace is a failure. Returns the
number of accesses logged, or a step's fault with the number of accesses it had pending. -/
def pendingSteps (src : String) : Except String (List Val) := do
  let (_, _, _, g, ctx) ← startText src 2 fun b => [b]
  let mut g := g
  let mut n := 0
  for i in [0, 1] do
    for _ in List.range 100 do
      let some (Status.run t) := g.threads[i]? | break
      let P := t.pending (ctx i) g.mem
      match g.advance ctx i with
      | .error e => throw s!"{P.length} pending; {err e}"
      | .ok none => break
      | .ok (some g') =>
        if g'.mem.trace != P ++ g.mem.trace then
          throw "a step logged other than its pending accesses"
        n := n + P.length
        g := g'
  return [.bits 32 (BitVec.ofNat 32 n)]

/-- `step_pending` on two small kernels: two stores, a load and an `atomicrmw add` in each of 2
threads log 10 accesses, each step its pending ones; a load through null has 1 pending and
faults. -/
def pendingTests : Array String :=
  let tid := "declare i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n"
  checkWords "pending accesses" [10]
    (pendingSteps ("define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
        %2 = call i32 @llvm.nvvm.read.ptx.sreg.tid.x()\n\
        %3 = getelementptr inbounds i32, ptr addrspace(1) %0, i32 %2\n\
        %4 = getelementptr inbounds i32, ptr addrspace(1) %0, i32 2\n\
        store i32 %2, ptr addrspace(1) %3, align 4\n\
        store i32 0, ptr addrspace(1) %4, align 4\n\
        %5 = load i32, ptr addrspace(1) %3, align 4\n\
        %6 = atomicrmw add ptr addrspace(1) %4, i32 %5 seq_cst, align 4\n\
        ret void\n\
      }\n" ++ tid)) ++
  checkFault "pending access of a faulting load"
    "1 pending; MojoProof.Sem.Fault.ub \"access to no block"
    (pendingSteps "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
        %2 = load i32, ptr addrspace(1) null, align 4\n\
        ret void\n\
      }\n")

/-- Small kernels for `nocreateundeforpoison` and `memory` items. `maxnum(+∞, 1)` declared
`nocreateundeforpoison` and called with `ninf` gives the defined `+∞`, which the call's `ninf`
makes poison: the buffer holds poison, and the run is not undefined behavior; without `ninf` the
buffer holds `+∞`. A `memory` item with an unknown access
kind is refused by the importer (`Attr.payloadBad`) also at a location the check does not query
(`inaccessiblemem` on a pure intrinsic); its control, with `none` there, runs. -/
def callAttrTests : Array String :=
  let lead := "nocallback nofree nosync nounwind speculatable willreturn"
  -- `maxnum(+∞, 1)` with call flags `fm`, declared with attributes `attrs`, stored in the buffer
  let maxnum (fm attrs : String) := runText ("define ptx_kernel void @k(ptr %0) {
      %2 = call " ++ fm ++ "float @llvm.maxnum.f32(float 0x7FF0000000000000, float 1.0)
      store float %2, ptr %0, align 4
      ret void
    }
    declare float @llvm.maxnum.f32(float, float) #0
    attributes #0 = { " ++ attrs ++ " }") 1 (fun b => [b]) 1 (ty := .fp .float)
  let pure := lead ++ " nocreateundeforpoison memory(none)"
  (match maxnum "ninf " pure with
    | .ok [.poison] => #[]
    | r => #[s!"ninf maxnum, nocreateundeforpoison: not poison, \
        {repr (r.map (·.map Val.word?))}"]) ++
  checkWords "maxnum, nocreateundeforpoison (control)" [0x7f800000] (maxnum "" pure) ++
  checkFault "memory access kind at an unqueried location" "inaccessiblemem: bogus), where LangRef"
    (maxnum "" (lead ++ " memory(argmem: none, inaccessiblemem: bogus)")) ++
  checkWords "memory item at an unqueried location (control)" [0x7f800000]
    (maxnum "" (lead ++ " memory(argmem: none, inaccessiblemem: none)"))

/-- Small kernels and two corpus files for the launch (`Grid.start`). A `byval` copy declared
`noundef nonnull` (as Mojo's are) has a nonzero address (`place`) at the address choices
0, 1, 7 and `2 ^ 62`: 4, 4, 28 and 4; a plain `noundef nonnull` parameter given null is undefined
behavior. The launch limits (`Func.checkLaunch`): gevm_t512's kernel (`"nvvm.maxntid"="512"`)
starts on a block of 512 threads and not of 513, gemv's gevm_kernel (`"1024"`) on 1024 (the launch
of its theorem, MojoProofTest/GevmSound.lean) and not on 1025, and a kernel with
`"nvvm.reqntid"="2,1,1"` on 2 threads and not on 1. Their legacy form, `!nvvm.annotations`
(`Func.annots`): `reqntidx 32` starts on 32 threads and not on 64, `maxntidx 64` on 64 and not on
65, `kernel` alone starts, `maxnreg` is unsupported, and so is `"nvvm.maxntid"="64"` with
`maxntidx 32`. A `byval` copy of `[0 x i64]` aligned to 256 bytes (`e-p:8:8-i64:2048`) is
unsupported: no aligned address below `2 ^ 8` is nonzero (`Func.byvalPlaced`, TRUST T11); aligned
to 128 bytes (`i64:1024`) it is at address 128 at the choice 3. With 8-bit pointers
(`e-p:8:8`): a copy of `[2 x i8]` at the choice 255, whose end 257 would wrap, is at address 1
(the lowest placed one), and at the choice 7 at 7; a copy of `[128 x i8]` is unsupported (its size
is above 127, the largest signed 8-bit index: LangRef, "Allocated Objects"), and one of
`[127 x i8]` is at its choice 3 (each 8-bit layout the program's, `atLayout`: the importer
refuses it, `Target.layoutBad`). A `byval` copy of `{i8, i32}` (three padding bytes, which
LangRef's byte copy would keep) is unsupported (`Layout.dense`, TRUST T11), and its twin
`{i32, i32}` gives its byte 1. A `byval` copy of a type with padding bits, an integer whose
width is not a multiple of 8 alone or inside a struct or array (`i1` of true, `{i8, i1}`,
`[2 x i1]`), is unsupported with the type named (`Layout.dense`, `byvalRefusal`): the caller's
byte 0x81 has no `i1` value (it reads as poison), so a copy of the value would not be the
caller's byte. A copy of `<3 x i1>`, `<8 x i1>` or `<2 x i4>` (bits that fill their byte or not)
is unsupported by the start's argument check (`Func.checkArgs`), with the argument and its type
named: the semantics stores no vector of elements narrower than a byte (`Layout.encodes`), so
the argument is not a value of its type. Their twins `i8` of 0x81, `{i8, i8}`,
`[2 x i8]` and `<2 x i8>` give byte 0 0x81, `half` gives its low byte, and a copy of a pointer
stores through it. At the default layout, for `i8`, `i16`, `half`, `bfloat`, `float`, `double`,
`ptr` (the bytes of one pointer), `<2 x i8>`, `[2 x i16]` and `{i8, i8, i16}`, the bytes read at the
type and written again are the same bytes (`Layout.dense`'s claim); `i1`, `{i8, i1}`, `[2 x i1]`,
`<3 x i1>` and `i33` are not dense, `<8 x i1>`, `<2 x i4>` and `{i8, <2 x i4>}` are dense and not
stored (`Layout.encodes`), and the byte 0x81 read at `i1` and written again is a poison byte. An
`!nvvm.annotations` value of type `i64` is unsupported
(`Func.annots`: only `i32` values). `"target-cpu"` is admitted
and `"denormal-fp-math"` is unsupported. A kernel with an unused second parameter runs on two
arguments and is unsupported on one and on three. -/
def launchTests : IO (Array String) := do
  let t512 ← IO.FS.readFile "tests/corpus/gevm_t512/\
    gevm_f32_t512_gevm_kernel_float32_float32_float32_512_7a789db0.nvptx.ll"
  let g1024 ← IO.FS.readFile "tests/corpus/gemv/\
    gemv_f32_gevm_kernel_float32_float32_float32_1024_1308aaae.nvptx.ll"
  let six (b : Val) : List Val := [b, b, b, .bits 32 0, .bits 32 0, .bits 32 0]
  let started (r : Except String (Layout × Launch × Nat × Grid × (Nat → Ctx))) :
      Except String (List Val) := r.map fun _ => []
  let byval := "define ptx_kernel void @k(ptr addrspace(1) %0, \
      ptr noundef nonnull readonly byval(i32) %1) {\n\
      %3 = ptrtoint ptr %1 to i64\n\
      store i64 %3, ptr addrspace(1) %0, align 8\n\
      ret void\n\
    }\n"
  let attrs (a : String) := "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
      ret void\n\
    }\n\
    attributes #0 = { " ++ a ++ " }\n"
  let reqntid := attrs "\"nvvm.reqntid\"=\"2,1,1\""
  let unused := "define ptx_kernel void @k(ptr addrspace(1) %0, i32 %1) {\n\
      store i32 4, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n"
  -- a kernel with the `!nvvm.annotations` entry `!{ptr @k, !"k", i32 v}` and attributes `a`
  let ann (a k : String) (v : Nat) := (if a.isEmpty then "define ptx_kernel void \
      @k(ptr addrspace(1) %0) {\n\
      ret void\n\
    }\n" else attrs a) ++ "!nvvm.annotations = !{!0}\n\
    !0 = !{ptr @k, !\"" ++ k ++ "\", i32 " ++ toString v ++ "}\n"
  -- a `byval` copy of type `t`, storing its address (run at 8-bit pointers, `atLayout`)
  let byval8 (t : String) :=
    "define ptx_kernel void @k(ptr addrspace(1) %0, ptr noundef nonnull byval(" ++ t ++ ") %1) {\n\
      %3 = ptrtoint ptr %1 to i8\n\
      store i8 %3, ptr addrspace(1) %0, align 1\n\
      ret void\n\
    }\n"
  -- a `byval` copy of type `t` whose byte 1 the kernel copies out
  let byte1 (t : String) := "define ptx_kernel void @k(ptr addrspace(1) %0, \
      ptr noundef nonnull byval(" ++ t ++ ") %1) {\n\
      %3 = getelementptr i8, ptr %1, i64 1\n\
      %4 = load i8, ptr %3, align 1\n\
      store i8 %4, ptr addrspace(1) %0, align 1\n\
      ret void\n\
    }\n"
  -- a `byval` copy of type `t` whose byte 0 the kernel copies out
  let byte0 (t : String) := "define ptx_kernel void @k(ptr addrspace(1) %0, \
      ptr noundef nonnull byval(" ++ t ++ ") %1) {\n\
      %3 = load i8, ptr %1, align 1\n\
      store i8 %3, ptr addrspace(1) %0, align 1\n\
      ret void\n\
    }\n"
  let l0 : Layout := {}
  let zeros (n : Nat) : Val := .agg (List.replicate n (.bits 8 0))
  -- a `byval` copy of no bytes aligned to `al` bits (run at 8-bit pointers, `atLayout`), its
  -- element a vector of `al` bits (no padding): at 2048 every aligned address is 0
  let byval0 (al : String) :=
    "define ptx_kernel void @k(ptr addrspace(1) %0, ptr noundef nonnull byval([0 x <" ++
      toString (al.toNat! / 8) ++ " x i8>]) %1) {\n\
      %3 = ptrtoint ptr %1 to i8\n\
      store i8 %3, ptr addrspace(1) %0, align 1\n\
      ret void\n\
    }\n"
  return [(0, 4), (1, 4), (7, 28), (2 ^ 62, 4)].foldl (fun acc (c, w) => acc ++
      checkWords s!"byval noundef nonnull at choice {c}" [w]
        (runText byval 1 (fun b => [b, .bits 32 5]) 1 (ty := .int 64) (ch := fun _ => c)))
      #[] ++
    checkFault "noundef nonnull null parameter" "noundef value not defined"
      (runText "define ptx_kernel void @k(ptr addrspace(1) %0, ptr noundef nonnull %1) {\n\
          ret void\n\
        }\n" 1 (fun b => [b, .ptr ⟨0, 0⟩])) ++
    checkWords "gevm_t512 at 512" [] (started (startText t512 512 six)) ++
    checkFault "gevm_t512 at 513" "beyond nvvm.maxntid 512" (started (startText t512 513 six)) ++
    checkWords "gevm_kernel at 1024" [] (started (startText g1024 1024 six)) ++
    checkFault "gevm_kernel at 1025" "beyond nvvm.maxntid 1024"
      (started (startText g1024 1025 six)) ++
    checkWords "nvvm.reqntid at its shape" [] (runText reqntid 2 fun b => [b]) ++
    checkFault "nvvm.reqntid at another shape" "another shape than nvvm.reqntid"
      (runText reqntid 1 fun b => [b]) ++
    checkWords "reqntidx 32 annotation at 32" [] (runText (ann "" "reqntidx" 32) 32 fun b => [b]) ++
    checkFault "reqntidx 32 annotation at 64" "another shape than nvvm.reqntid"
      (runText (ann "" "reqntidx" 32) 64 fun b => [b]) ++
    checkWords "maxntidx 64 annotation at 64" [] (runText (ann "" "maxntidx" 64) 64 fun b => [b]) ++
    checkFault "maxntidx 64 annotation at 65" "beyond nvvm.maxntid 64"
      (runText (ann "" "maxntidx" 64) 65 fun b => [b]) ++
    checkWords "kernel annotation" [] (runText (ann "" "kernel" 1) 7 fun b => [b]) ++
    checkFault "maxnreg annotation" "!nvvm.annotations entry !0 on @k has the key maxnreg"
      (runText (ann "" "maxnreg" 32) 7 fun b => [b]) ++
    checkFault "maxntid attribute and annotation that disagree" "that disagree"
      (runText (ann "\"nvvm.maxntid\"=\"64\"" "maxntidx" 32) 7 fun b => [b]) ++
    checkFault "byval of alignment 2 ^ 8 at 8-bit pointers (TRUST T11)"
      "no nonzero aligned address" (runText (byval0 "2048") 1 (fun b => [b, .agg []]) 1
        (addr := 1) (ty := .int 8) (ch := fun _ => 3) (edit := atLayout "e-p:8:8-v2048:2048")) ++
    checkWords "byval of alignment 2 ^ 7 at 8-bit pointers: address 128" [128]
      (runText (byval0 "1024") 1 (fun b => [b, .agg []]) 1 (addr := 1) (ty := .int 8)
        (ch := fun _ => 3) (edit := atLayout "e-p:8:8-v1024:1024")) ++
    checkWords "byval of 2 bytes at 8-bit pointers, choice 255: address 1" [1]
      (runText (byval8 "[2 x i8]") 1 (fun b => [b, zeros 2]) 1 (ty := .int 8)
        (ch := fun _ => 255) (edit := atLayout "e-p:8:8")) ++
    checkWords "byval of 2 bytes at 8-bit pointers, choice 7: address 7" [7]
      (runText (byval8 "[2 x i8]") 1 (fun b => [b, zeros 2]) 1 (ty := .int 8)
        (ch := fun _ => 7) (edit := atLayout "e-p:8:8")) ++
    checkFault "byval of 128 bytes at 8-bit pointers" "no nonzero aligned address"
      (runText (byval8 "[128 x i8]") 1 (fun b => [b, zeros 128]) 1 (ty := .int 8)
        (edit := atLayout "e-p:8:8")) ++
    checkWords "byval of 127 bytes at 8-bit pointers, choice 3: address 3" [3]
      (runText (byval8 "[127 x i8]") 1 (fun b => [b, zeros 127]) 1 (ty := .int 8)
        (ch := fun _ => 3) (edit := atLayout "e-p:8:8")) ++
    checkFault "byval of a type with padding" "padding"
      (runText (byte1 "{ i8, i32 }") 1 (fun b => [b, .agg [.bits 8 1, .bits 32 2]]) 1
        (ty := .int 8)) ++
    checkWords "byval of a type without padding: byte 1" [2]
      (runText (byte1 "{ i32, i32 }") 1 (fun b => [b, .agg [.bits 32 0x0201, .bits 32 2]]) 1
        (ty := .int 8)) ++
    checkFault "byval(i1) of true" "byval copy of i1, a type with padding"
      (runText (byte0 "i1") 1 (fun b => [b, .bits 1 1]) 1 (ty := .int 8)) ++
    checkWords "byval(i8) of 0x81" [0x81]
      (runText (byte0 "i8") 1 (fun b => [b, .bits 8 0x81]) 1 (ty := .int 8)) ++
    checkFault "byval({ i8, i1 })" "byval copy of { i8, i1 }, a type with padding"
      (runText (byte0 "{ i8, i1 }") 1 (fun b => [b, .agg [.bits 8 0x81, .bits 1 1]]) 1
        (ty := .int 8)) ++
    checkWords "byval({ i8, i8 })" [0x81]
      (runText (byte0 "{ i8, i8 }") 1 (fun b => [b, .agg [.bits 8 0x81, .bits 8 1]]) 1
        (ty := .int 8)) ++
    checkFault "byval([2 x i1])" "byval copy of [2 x i1], a type with padding"
      (runText (byte0 "[2 x i1]") 1 (fun b => [b, .agg [.bits 1 1, .bits 1 0]]) 1
        (ty := .int 8)) ++
    checkWords "byval([2 x i8])" [0x81]
      (runText (byte0 "[2 x i8]") 1 (fun b => [b, .agg [.bits 8 0x81, .bits 8 0]]) 1
        (ty := .int 8)) ++
    checkFault "byval(<8 x i1>)" "argument 1 (from 0) of @k is not a value of its type <8 x i1>"
      (runText (byte0 "<8 x i1>") 1 (fun b => [b, .vec (List.replicate 8 (.bits 1 1))]) 1
        (ty := .int 8)) ++
    checkFault "byval(<2 x i4>)" "argument 1 (from 0) of @k is not a value of its type <2 x i4>"
      (runText (byte0 "<2 x i4>") 1 (fun b => [b, .vec [.bits 4 1, .bits 4 8]]) 1
        (ty := .int 8)) ++
    checkFault "byval(<3 x i1>)" "argument 1 (from 0) of @k is not a value of its type <3 x i1>"
      (runText (byte0 "<3 x i1>") 1 (fun b => [b, .vec (List.replicate 3 (.bits 1 1))]) 1
        (ty := .int 8)) ++
    checkWords "byval(<2 x i8>)" [0x81]
      (runText (byte0 "<2 x i8>") 1 (fun b => [b, .vec [.bits 8 0x81, .bits 8 0]]) 1
        (ty := .int 8)) ++
    checkWords "byval(half): byte 0" [0x81]
      (runText (byte0 "half") 1 (fun b => [b, .bits 16 0x3c81]) 1 (ty := .int 8)) ++
    checkWords "byval(ptr addrspace(1)): the copied pointer stores" [5]
      (runText "define ptx_kernel void @k(ptr addrspace(1) %0, \
          ptr noundef nonnull byval(ptr addrspace(1)) %1) {\n\
          %3 = load ptr addrspace(1), ptr %1, align 8\n\
          store i32 5, ptr addrspace(1) %3, align 4\n\
          ret void\n\
        }\n" 1 (fun b => [b, b]) 1) ++
    -- `Layout.dense`'s claim per type former, at the default layout: the bytes of a value read
    -- back at a type with no padding and written again are the same bytes; at `i1` the byte
    -- 0x81 reads as poison (a nonzero padding bit), written back as a poison byte
    ((([(.int 8, [.byte 0x81]), (.int 16, [.byte 0x81, .byte 0x7f]),
        (.fp .half, [.byte 0x81, .byte 0x3c]), (.fp .bfloat, [.byte 0x81, .byte 0x3f]),
        (.fp .float, [.byte 1, .byte 0x80, .byte 0xc0, .byte 0x7f]),
        (.fp .double, (List.range 8).map fun i => .byte (BitVec.ofNat 8 (0x81 + i))),
        (.ptr 0, Layout.ptrBytes 0 8 ⟨3, 4⟩), (.vec 2 (.int 8), [.byte 1, .byte 0x81]),
        (.arr 2 (.int 16), [.byte 1, .byte 2, .byte 3, .byte 0x81]),
        (.struct [.int 8, .int 8, .int 16], [.byte 0x81, .byte 0, .byte 0xff, .byte 7])] :
          List (Ty × List MemByte)).filter fun (t, bs) => !(l0.dense t &&
            (l0.decode t bs).bind (l0.encode t) == some bs)).map fun (t, _) =>
        s!"round trip of the bytes at {Printer.ty t}: fails").toArray ++
    (if ([.int 1, .struct [.int 8, .int 1], .arr 2 (.int 1), .vec 3 (.int 1), .int 33] :
        List Ty).any l0.dense then #["a type with padding bits: dense"] else #[]) ++
    -- vectors of elements narrower than a byte fill their bytes (packed, LangRef "Vector Type")
    -- but the semantics stores no value of them (`Layout.encodes`)
    (if ([.vec 8 (.int 1), .vec 2 (.int 4), .struct [.int 8, .vec 2 (.int 4)]] : List Ty).all
        fun t => l0.dense t && !l0.encodes t then #[]
      else #["a vector of elements below a byte: not dense, or stored"]) ++
    (if (l0.decode (.int 1) [.byte 0x81]).bind (l0.encode (.int 1)) == some [.poison] then #[]
      else #["i1 at the byte 0x81: not poison"]) ++
    checkFault "reqntidx annotation of type i64" "of another form"
      (runText ("define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
          ret void\n\
        }\n\
        !nvvm.annotations = !{!0}\n\
        !0 = !{ptr @k, !\"reqntidx\", i64 32}\n") 32 fun b => [b]) ++
    checkWords "target-cpu" [] (runText (attrs "\"target-cpu\"=\"sm_80\"") 1 fun b => [b]) ++
    checkFault "denormal-fp-math" "function attribute denormal-fp-math"
      (runText (attrs "\"denormal-fp-math\"=\"ieee\"") 1 fun b => [b]) ++
    checkWords "arguments for each parameter" [4] (runText unused 1 (fun b => [b, .bits 32 0]) 1) ++
    checkFault "an argument missing" "has 2 parameters, launched on 1 arguments"
      (runText unused 1 fun b => [b]) ++
    checkFault "an argument extra" "has 2 parameters, launched on 3 arguments"
      (runText unused 1 fun b => [b, .bits 32 0, .bits 32 1])

/-- Small kernels for accesses, each with a twin. Grid dependency control's
`llvm.nvvm.griddepcontrol.wait` and `llvm.nvvm.griddepcontrol.launch.dependents` do nothing (TRUST
T19); an unknown `griddepcontrol` name is unsupported, and so is `griddepcontrol.wait` in a kernel
whose `"target-cpu"` is "sm_80" (`Func.check`: the instruction requires "sm_90"); at "sm_90a" it
runs. A helper `@h` with no `"target-cpu"` calling `griddepcontrol.wait` is unsupported from an
"sm_80" entry and from an entry with no `"target-cpu"`, at the launch and at the call
(`Func.targetBad`), and runs from an "sm_90" entry, a `nounwind` helper included (the module's
target, `Module.cpu`, is the one value the defined functions which state one give, unknown when
none states one); an entry with none beside an "sm_90" function runs, and so does an "sm_90" entry
beside it. A module whose functions give two `"target-cpu"` values is
unsupported (`Module.cpuMixed`, this library's one target per module): an "sm_90" entry beside an
"sm_80" function, and an "sm_80" entry calling an "sm_90" helper, with `griddepcontrol.wait` in the
helper or without; the same helper runs under an "sm_90" entry, and an "sm_80" helper runs under an
"sm_80" entry. With no `"target-cpu"` in the module, the helper's
`griddepcontrol.wait` is unsupported and a helper without it runs. A `volatile` load and store
run as the plain access (`Stmt.checkMd`, TRUST T57), the same words as without `volatile`; a
`volatile` `atomicrmw` is unsupported, and without `volatile` it runs. A load from an `alloca`
after `lifetime.end` or before `lifetime.start` is unsupported (LangRef, "Object Lifetime": poison,
which the semantics does not give to a load), and a store after `lifetime.end` is undefined behavior
(`Mem.check`: the block is dead); in the lifetime the load gives the stored word. With `!noundef`
the dead load is undefined behavior (LangRef, "'load' Instruction": a `!noundef` load of a value
not well defined), and in the lifetime it gives the stored word. The same holds for
a helper given the pointer to its caller's `alloca` (`Frame.outer`, the blocks of the frames below):
its load after the caller's `lifetime.end` is unsupported, also when it discards the value (with
`!noundef`, discarded, undefined behavior), its store there is undefined behavior, and in the
lifetime it loads 7 and stores 9. A lifetime marker on a `getelementptr` of an `alloca` or on a
pointer a callee returned is unsupported (`Func.lifetimeOk`), one on poison does nothing. A load
through the pointer a callee returned to its `alloca` is undefined behavior (the frame's blocks are
dead after `ret`); the same load in the callee, before its `ret`, gives the stored word.
`getelementptr nuw` (unsigned offsets): index -1 into the zero-size `[0 x i8]`, at `i64` and at
`i32`, is the base pointer; `i8` at -1 (the address wraps) and `i32` at `2 ^ 62` (the product wraps)
are poison, so the store through them is undefined behavior; `i8` at 4 stores at byte 4. A struct of
128 fields of size zero and an `i32`, at an 8-bit index width (`e-p:8:8`, the program's layout:
`atLayout`): `i32 128` selects the
`i32` at offset 0 (the field by its own value, LangRef `getelementptr`), and `i32 129` is beyond the
struct, unsupported. Every struct index of `{ { i8 } }` is checked (LangRef `getelementptr`: a
constant `i32` below the field count): `i32 4294967296` (beyond `i32`, before `i32 %f` or `i32 0`),
`i32 -1` and `i32 %f` after `i32 0` are unsupported (the parser's `gepStructOk`), `i32 0, i32 0`
stores 7, and `Func.check` refuses the `getelementptr` with the indices `i32 4294967296, i32 %f` put
back into the parsed program (`Func.gepsOk`). An `f0x` literal has exactly its type's hexadecimal
digits (LangRef, "Simple Constants"): `double f0x3f800000` is unsupported (the parser's `litFits`),
`double f0x3FF0000000000000`, `float f0x3f800000` and `float f0x7fc00001` (a quiet NaN with payload
1) store their bits. A struct index is a constant `i32` (LangRef, `getelementptr`): `i64 1` and
`i32 %f` into `{i32, i32}` are unsupported (the parser's `gepStructOk`), and `i32 1` stores 11 to
word 1; the semantics refuses a struct index of another type too (`gepSteps` at `(1, none)`) and one
beyond the fields (`(2, some 2)` into two fields), and steps `i32 1` to field 1 at offset 4. The
struct index `i32 zeroinitializer` is the constant 0 (LangRef, "Constants": the zero of any type;
`Value.intConst`): it stores 11 to word 0, and `gepStructOk` accepts it and refuses
`i64 zeroinitializer`. A pointer to no block (`.ptr ⟨5, 0⟩` below `next` 8) has an address in
LLVM (LangRef, "Object Lifetime": `getelementptr`, `ptrtoint` and `icmp` on it give valid
results), which the semantics does not choose: a `getelementptr` that needs none, with no flag or
every index zero (LangRef: an all-zero `getelementptr` is `inbounds` "even if the base pointer
does not point to an allocated object"), gives the pointer, and the store through it is undefined
behavior (`Mem.check`: an access to no block); `inbounds` of index 1 is poison (the base is
outside every block), and the store through it undefined behavior; `nusw` of index 1, `ptrtoint`,
`icmp` and a kernel parameter `nonnull` or `align 4` given the pointer (`withAttrs`) are
unsupported (`Mem.addr`); the `inbounds` index 0 on the buffer stores 12. -/
def accessTests : Array String :=
  let buf (b : Val) : List Val := [b]
  let kernel (body decls : String) := "define ptx_kernel void @k(ptr addrspace(1) %0) {\n" ++
    body ++ "  ret void\n}\n" ++ decls
  -- a kernel calling `griddepcontrol.wait` with the `"target-cpu"` `cpu`
  let griddepAt (cpu : String) := "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
      call void @llvm.nvvm.griddepcontrol.wait()\n\
      store i32 3, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n\
    declare void @llvm.nvvm.griddepcontrol.wait()\n\
    attributes #0 = { \"target-cpu\"=\"" ++ cpu ++ "\" }\n"
  let griddep (wait : String) := "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n\
      call void @llvm.nvvm.griddepcontrol." ++ wait ++ "()\n\
      call void @llvm.nvvm.griddepcontrol.launch.dependents()\n\
      store i32 3, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n\
    declare void @llvm.nvvm.griddepcontrol." ++ wait ++ "()\n\
    declare void @llvm.nvvm.griddepcontrol.launch.dependents()\n\
    attributes #0 = { \"target-cpu\"=\"sm_90a\" }\n"
  -- an entry with the `"target-cpu"` `cpu` (none: no attribute) calling a helper `@h` that has
  -- none and calls `griddepcontrol.wait`
  let helperAt (cpu : Option String) := "define void @h() {\n\
      call void @llvm.nvvm.griddepcontrol.wait()\n\
      ret void\n\
    }\n\
    define ptx_kernel void @k(ptr addrspace(1) %0)" ++ (if cpu.isSome then " #0" else "") ++ " {\n\
      call void @h()\n\
      store i32 3, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n\
    declare void @llvm.nvvm.griddepcontrol.wait()\n" ++ (match cpu with
      | some c => "attributes #0 = { \"target-cpu\"=\"" ++ c ++ "\" }\n"
      | none => "")
  -- the same at "sm_90", with `@z` at "sm_80" beside it: the module's target is ambiguous
  let helperMixed := helperAt (some "sm_90") ++ "define void @z() #1 {\n\
      ret void\n\
    }\n\
    attributes #1 = { \"target-cpu\"=\"sm_80\" }\n"
  -- an entry with the function attributes `e` calling a helper `@h` with the attributes `h`
  -- that calls `griddepcontrol.wait` if `w`
  let helperWith (e h : String) (w : Bool) := "define ptx_kernel void @k(ptr addrspace(1) %0) \
      #0 {\n\
      call void @h()\n\
      store i32 3, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n\
    define void @h() #1 {\n" ++
    (if w then "  call void @llvm.nvvm.griddepcontrol.wait()\n" else "") ++
      "  ret void\n\
    }\n\
    declare void @llvm.nvvm.griddepcontrol.wait()\n\
    attributes #0 = { " ++ e ++ " }\n\
    attributes #1 = { " ++ h ++ " }\n"
  let sm (v : String) := "\"target-cpu\"=\"" ++ v ++ "\""
  -- `griddepcontrol.wait` in an entry with the attributes `e`, beside a function `@z` at "sm_90"
  let beside (e : String) := "define ptx_kernel void @k(ptr addrspace(1) %0) " ++ e ++ "{\n\
      call void @llvm.nvvm.griddepcontrol.wait()\n\
      store i32 3, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n\
    define void @z() #0 {\n\
      ret void\n\
    }\n\
    declare void @llvm.nvvm.griddepcontrol.wait()\n\
    attributes #0 = { \"target-cpu\"=\"sm_90\" }\n"
  -- the instruction `i` (`%3`) given `%1`, a pointer to block 5, which the memory `m8` (`next`
  -- 8) does not have (`Mem.Closed` allows it), then a store of 12 through `%3` if `st`
  let noBlock (i : String) (st := true) := "define ptx_kernel void @k(ptr addrspace(1) %0, \
      ptr addrspace(1) %1) {\n\
      %3 = " ++ i ++ "\n" ++
    (if st then "  store i32 12, ptr addrspace(1) %3, align 4\n" else "") ++
      "  ret void\n}\n"
  let m8 : Mem := { next := 8 }
  let nob (b : Val) : List Val := [b, .ptr ⟨5, 0⟩]
  let md0 := "!0 = !{}\n"
  let vol (v : String) := [
    ("load", "  %2 = load " ++ v ++ "i32, ptr addrspace(1) %0, align 4\n\
        store i32 5, ptr addrspace(1) %0, align 4\n", 5),
    ("store", "  store " ++ v ++ "i32 6, ptr addrspace(1) %0, align 4\n", 6),
    ("atomicrmw", "  store i32 0, ptr addrspace(1) %0, align 4\n\
        %2 = atomicrmw " ++ v ++ "add ptr addrspace(1) %0, i32 1 seq_cst, align 4\n", 1)]
  let decls := "declare void @llvm.lifetime.start.p0(ptr captures(none))\n\
    declare void @llvm.lifetime.end.p0(ptr captures(none))\n"
  let life (body : String) := kernel ("  %2 = alloca i32, align 4\n\
      call void @llvm.lifetime.start.p0(ptr %2)\n\
      store i32 7, ptr %2, align 4\n" ++ body) decls
  -- a callee `@f` with an `alloca` holding 5 that returns `ret` (`load` the word first if `w`)
  let callee (w : Bool) := if w then "define i32 @f() {\n\
        %1 = alloca i32, align 4\n\
        store i32 5, ptr %1, align 4\n\
        %2 = load i32, ptr %1, align 4\n\
        ret i32 %2\n\
      }\n"
    else "define ptr @f() {\n\
        %1 = alloca i32, align 4\n\
        store i32 5, ptr %1, align 4\n\
        ret ptr %1\n\
      }\n"
  -- a struct of `n` fields of size zero and an `i32`, field `k` (run at an 8-bit index width)
  let fields (n k : Nat) := kernel ("  %2 = getelementptr {" ++
      String.intercalate ", " (List.replicate n "[0 x i8]" ++ ["i32"]) ++
      "}, ptr addrspace(1) %0, i32 0, i32 " ++ toString k ++ "\n\
      store i32 11, ptr addrspace(1) %2, align 4\n") ""
  let dead := "  call void @llvm.lifetime.end.p0(ptr %2)\n"
  let copy := "  %3 = load i32, ptr %2, align 4\n  store i32 %3, ptr addrspace(1) %0, align 4\n"
  let gep (g : String) := kernel ("  %2 = getelementptr nuw " ++ g ++ "\n\
      store i32 10, ptr addrspace(1) %2, align 4\n") ""
  -- a store of the literal `v` of float type `t`
  let lit (t v : String) := kernel ("  store " ++ t ++ " " ++ v ++ ", ptr addrspace(1) %0\n") ""
  -- an entry whose `alloca` holds 7 in its lifetime (ended if `d`) calling a helper `@h` with the
  -- body `body` on the `alloca`'s pointer (`%0`) and the buffer (`%1`)
  let lifeCall (d : Bool) (body : String) := kernel ("  %2 = alloca i32, align 4\n\
      call void @llvm.lifetime.start.p0(ptr %2)\n\
      store i32 7, ptr %2, align 4\n" ++ (if d then dead else "") ++
      "  call void @h(ptr %2, ptr addrspace(1) %0)\n") (decls ++
    "define void @h(ptr %0, ptr addrspace(1) %1) {\n" ++ body ++ "  ret void\n}\n")
  let fromH := "  %3 = load i32, ptr %0, align 4\n  store i32 %3, ptr addrspace(1) %1, align 4\n"
  -- a store of 7 through the indices `idx` into `{ { i8 } }` (`%f` is 0)
  let nested (idx : String) := kernel ("  %f = add i32 0, 0\n\
      %2 = getelementptr { { i8 } }, ptr addrspace(1) %0, i32 0, " ++ idx ++ "\n\
      store i8 7, ptr addrspace(1) %2, align 1\n") ""
  -- a store of 11 to field `idx` of `{i32, i32}` (`%f` is 1)
  let sgep (idx : String) := kernel ("  %f = add i32 1, 0\n\
      %2 = getelementptr { i32, i32 }, ptr addrspace(1) %0, i32 0, " ++ idx ++ "\n\
      store i32 11, ptr addrspace(1) %2, align 4\n") ""
  checkWords "griddepcontrol" [3] (runText (griddep "wait") 1 buf 1) ++
  checkFault "griddepcontrol, unknown name" "unsupported intrinsic"
    (runText (griddep "wait.all") 1 buf 1) ++
  checkFault "griddepcontrol at sm_80" "requires sm_90 or higher (PTX ISA 9.5 section \
    9.7.15.14, Target ISA Notes), where the module's target-cpu is sm_80"
    (runText (griddepAt "sm_80") 1 buf 1) ++
  checkWords "griddepcontrol at sm_90a" [3] (runText (griddepAt "sm_90a") 1 buf 1) ++
  checkFault "griddepcontrol in a helper of an sm_80 entry" "griddepcontrol.wait in @h"
    (runText (helperAt (some "sm_80")) 1 buf 1) ++
  checkWords "griddepcontrol in a helper with no target-cpu of an sm_90 entry" [3]
    (runText (helperAt (some "sm_90")) 1 buf 1) ++
  checkFault "griddepcontrol with no target-cpu" "griddepcontrol.wait in @h"
    (runText (helperAt none) 1 buf 1) ++
  checkFault "griddepcontrol in a helper, two module targets" "different target-cpu values"
    (runText helperMixed 1 buf 1) ++
  checkFault "griddepcontrol in an sm_90 helper of an sm_80 entry" "different target-cpu values"
    (runText (helperWith (sm "sm_80") (sm "sm_90") true) 1 buf 1) ++
  checkWords "griddepcontrol in an sm_90 helper of an sm_90 entry" [3]
    (runText (helperWith (sm "sm_90") (sm "sm_90") true) 1 buf 1) ++
  checkWords "griddepcontrol in a nounwind helper with no target-cpu of an sm_90 entry" [3]
    (runText (helperWith (sm "sm_90") "nounwind" true) 1 buf 1) ++
  checkWords "griddepcontrol in an entry with no target-cpu beside an sm_90 function" [3]
    (runText (beside "") 1 buf 1) ++
  checkWords "griddepcontrol in an sm_90 entry beside an sm_90 function" [3]
    (runText (beside "#0 ") 1 buf 1) ++
  checkFault "griddepcontrol with no target-cpu in the module" "where the module has no one \
    target-cpu"
    (runText (helperWith "nounwind" "nounwind" true) 1 buf 1) ++
  checkFault "an sm_90 helper of an sm_80 entry" "different target-cpu values"
    (runText (helperWith (sm "sm_80") (sm "sm_90") false) 1 buf 1) ++
  checkWords "an sm_80 helper of an sm_80 entry" [3]
    (runText (helperWith (sm "sm_80") (sm "sm_80") false) 1 buf 1) ++
  checkWords "no target-cpu in the module" [3]
    (runText (helperWith "nounwind" "nounwind" false) 1 buf 1) ++
  (vol "volatile ").foldl (fun acc (k, body, w) => acc ++
    (if k == "atomicrmw" then
      checkFault s!"volatile {k}" "volatile access" (runText (kernel body "") 1 buf 1)
    else checkWords s!"volatile {k}" [w] (runText (kernel body "") 1 buf 1))) #[] ++
  (vol "").foldl (fun acc (k, body, w) => acc ++
    checkWords s!"{k}, not volatile" [w] (runText (kernel body "") 1 buf 1)) #[] ++
  checkWords "load in the lifetime" [7] (runText (life copy) 1 buf 1) ++
  checkFault "load after lifetime.end" "load from an alloca outside its lifetime"
    (runText (life (dead ++ copy)) 1 buf) ++
  checkFault "load before lifetime.start" "load from an alloca outside its lifetime"
    (runText (kernel ("  %2 = alloca i32, align 4\n" ++ copy ++
      "  call void @llvm.lifetime.start.p0(ptr %2)\n") decls) 1 buf) ++
  checkFault "lifetime marker on a getelementptr" "not on a ptr that an alloca defines or poison"
    (runText (kernel ("  %2 = alloca [2 x i32], align 4\n\
        %3 = getelementptr [2 x i32], ptr %2, i64 0, i64 1\n\
        store i32 7, ptr %2, align 4\n\
        call void @llvm.lifetime.end.p0(ptr %3)\n") decls) 1 buf) ++
  checkFault "lifetime marker on a returned pointer" "not on a ptr that an alloca defines or poison"
    (runText (callee false ++ kernel ("  %2 = call ptr @f()\n\
        call void @llvm.lifetime.start.p0(ptr %2)\n\
        store i32 7, ptr %2, align 4\n" ++ copy) decls) 1 buf) ++
  checkWords "lifetime marker on poison" [8]
    (runText (kernel "  call void @llvm.lifetime.start.p0(ptr poison)\n\
        store i32 8, ptr addrspace(1) %0, align 4\n" decls) 1 buf 1) ++
  checkFault "load from a returned frame" "ub \"access to a dead block"
    (runText (callee false ++ kernel ("  %2 = call ptr @f()\n" ++ copy) "") 1 buf) ++
  checkFault "helper's load of its caller's alloca after lifetime.end"
    "unsupported \"load from an alloca outside its lifetime"
    (runText (lifeCall true fromH) 1 buf) ++
  checkWords "helper's load of its caller's alloca in the lifetime" [7]
    (runText (lifeCall false fromH) 1 buf 1) ++
  checkFault "helper's discarded load of its caller's alloca after lifetime.end"
    "unsupported \"load from an alloca outside its lifetime"
    (runText (lifeCall true "  %3 = load i32, ptr %0, align 4\n") 1 buf) ++
  checkFault "!noundef load after lifetime.end" "ub \"noundef load from an alloca outside"
    (runText (life (dead ++ "  %3 = load i32, ptr %2, align 4, !noundef !0\n") ++ md0) 1 buf) ++
  checkWords "!noundef load in the lifetime" [7]
    (runText (life ("  %3 = load i32, ptr %2, align 4, !noundef !0\n\
        store i32 %3, ptr addrspace(1) %0, align 4\n") ++ md0) 1 buf 1) ++
  checkFault "helper's discarded !noundef load of its caller's alloca after lifetime.end"
    "ub \"noundef load from an alloca outside"
    (runText (lifeCall true "  %3 = load i32, ptr %0, align 4, !noundef !0\n" ++ md0) 1 buf) ++
  checkFault "helper's store to its caller's alloca after lifetime.end"
    "ub \"access to a dead block"
    (runText (lifeCall true "  store i32 9, ptr %0, align 4\n") 1 buf) ++
  checkWords "helper's store to its caller's alloca in the lifetime" [9]
    (runText (lifeCall false "  store i32 9, ptr %0, align 4\n  store i32 9, ptr addrspace(1) %1, \
      align 4\n") 1 buf 1) ++
  checkWords "load before the return" [5]
    (runText (callee true ++ kernel "  %2 = call i32 @f()\n\
        store i32 %2, ptr addrspace(1) %0, align 4\n" "") 1 buf 1) ++
  checkWords "store in the lifetime" [9]
    (runText (life ("  store i32 9, ptr %2, align 4\n" ++ copy)) 1 buf 1) ++
  checkFault "store after lifetime.end" "access to a dead block"
    (runText (life (dead ++ "  store i32 9, ptr %2, align 4\n")) 1 buf) ++
  checkWords "nuw, zero-size type, i64 -1" [10]
    (runText (gep "[0 x i8], ptr addrspace(1) %0, i64 -1") 1 buf 1) ++
  checkWords "nuw, zero-size type, i32 -1" [10]
    (runText (gep "[0 x i8], ptr addrspace(1) %0, i32 -1") 1 buf 1) ++
  checkFault "nuw, i8 -1" "memory access through poison"
    (runText (gep "i8, ptr addrspace(1) %0, i64 -1") 1 buf) ++
  checkFault "nuw, i32 2^62" "memory access through poison"
    (runText (gep "i32, ptr addrspace(1) %0, i64 4611686018427387904") 1 buf) ++
  (match runText (gep "i8, ptr addrspace(1) %0, i64 4") 1 buf 2 with
    | .ok [_, v] => if v.word? == some 10 then #[] else #["nuw, i8 4: wrong word"]
    | .ok _ => #["nuw, i8 4: not two values"]
    | .error e => #[s!"nuw, i8 4: {e}"]) ++
  checkWords "struct field 128 at an 8-bit index width" [11]
    (runText (fields 128 128) 1 buf 1 (addr := 1) (edit := atLayout "e-p:8:8")) ++
  checkFault "struct field beyond the struct" "struct index other than an i32 constant below"
    (runText (fields 128 129) 1 buf (addr := 1) (edit := atLayout "e-p:8:8")) ++
  checkFault "struct index i32 4294967296, then i32 %f"
    "struct index other than an i32 constant below" (runText (nested "i32 4294967296, i32 %f") 1 buf
      (ty := .int 8)) ++
  checkFault "struct index i32 4294967296" "struct index other than an i32 constant below"
    (runText (nested "i32 4294967296, i32 0") 1 buf (ty := .int 8)) ++
  checkFault "struct index i32 -1" "struct index other than an i32 constant below"
    (runText (nested "i32 -1, i32 0") 1 buf (ty := .int 8)) ++
  checkFault "struct index i32 0, then i32 %f" "struct index other than an i32 constant below"
    (runText (nested "i32 0, i32 %f") 1 buf (ty := .int 8)) ++
  checkWords "struct indices i32 0, i32 0" [7]
    (runText (nested "i32 0, i32 0") 1 buf 1 (ty := .int 8)) ++
  -- the semantics' check of a function (`Func.check`, `Func.gepsOk`) on the parsed
  -- `{ { i8 } }` kernel with the indices `i32 0, i32 4294967296, i32 %f` put into its
  -- `getelementptr`
  (match parse (nested "i32 0, i32 0").toUTF8 with
    | .ok md => match md.funcs.toList with
      | [fn] =>
        let edit (st : Stmt) : Stmt := match st.inst with
          | .gep fl src p _ => { st with inst := .gep fl src p [⟨.int 32, .int 0⟩,
              ⟨.int 32, .int 4294967296⟩, ⟨.int 32, .loc 2⟩] }
          | _ => st
        let bad : Func :=
          { fn with blocks := fn.blocks.map fun b => { b with stmts := b.stmts.map edit } }
        match fn.check md, bad.check md with
        | .ok (), .error (.unsupported e) =>
          if (e.splitOn "struct index that is not an i32 constant").length > 1 then #[]
          else #[s!"Func.check of i32 4294967296, i32 %f: wrong fault {e}"]
        | _, _ => #["Func.check of i32 4294967296, i32 %f: not refused, or its twin refused"]
      | _ => #["the nested struct kernel: not one function"]
    | .error e => #[s!"the nested struct kernel: {e}"]) ++
  checkFault "f0x literal of float's size at double" "f0x float literal with another size"
    (runText (lit "double" "f0x3f800000") 1 buf 1 (ty := .int 64)) ++
  checkWords "f0x literal of double's size at double" [0x3FF0000000000000]
    (runText (lit "double" "f0x3FF0000000000000") 1 buf 1 (ty := .int 64)) ++
  checkWords "f0x NaN with a payload at float" [0x7FC00001]
    (runText (lit "float" "f0x7fc00001") 1 buf 1) ++
  checkWords "f0x literal of float's size at float" [0x3f800000]
    (runText (lit "float" "f0x3f800000") 1 buf 1) ++
  checkFault "struct index i64 1" "struct index other than an i32 constant"
    (runText (sgep "i64 1") 1 buf 2) ++
  checkFault "struct index i32 %f" "struct index other than an i32 constant"
    (runText (sgep "i32 %f") 1 buf 2) ++
  (match runText (sgep "i32 1") 1 buf 2 with
    | .ok [_, v] => if v.word? == some 11 then #[] else #["struct index i32 1: wrong word"]
    | .ok _ => #["struct index i32 1: not two values"]
    | .error e => #[s!"struct index i32 1: {e}"]) ++
  (match gepSteps {} id (.struct [.int 32, .int 32]) [(0, some 0), (1, none)] with
    | .error (.unsupported "struct index not of type i32") => #[]
    | _ => #["struct index of another type than i32 in the semantics: not refused"]) ++
  (match gepSteps {} id (.struct [.int 32, .int 32]) [(0, some 0), (1, some 1)] with
    | .ok [_, (1, 4, true)] => #[]
    | _ => #["struct index i32 1 in the semantics: not field 1 at offset 4"]) ++
  (match gepSteps {} id (.struct [.int 32, .int 32]) [(0, some 0), (2, some 2)] with
    | .error (.unsupported "struct index out of range") => #[]
    | _ => #["struct index i32 2 of two fields in the semantics: not refused"]) ++
  (match runText (sgep "i32 zeroinitializer") 1 buf 2 with
    | .ok [v, _] =>
      if v.word? == some 11 then #[] else #["struct index zeroinitializer: wrong word"]
    | .ok _ => #["struct index zeroinitializer: not two values"]
    | .error e => #[s!"struct index zeroinitializer: {e}"]) ++
  (if gepStructOk (.struct [.int 32, .int 32]) [⟨.int 32, .int 0⟩, ⟨.int 32, .zero⟩] &&
      !gepStructOk (.struct [.int 32, .int 32]) [⟨.int 32, .int 0⟩, ⟨.int 64, .zero⟩] then #[]
    else #["gepStructOk: i32 zeroinitializer refused or i64 zeroinitializer accepted"]) ++
  checkFault "inbounds GEP of index 0 on a pointer to no block" "ub \"access to no block"
    (runText (noBlock "getelementptr inbounds i8, ptr addrspace(1) %1, i32 0") 1 nob (m0 := m8)) ++
  checkFault "nuw GEP of index 0 on a pointer to no block" "ub \"access to no block"
    (runText (noBlock "getelementptr nuw i8, ptr addrspace(1) %1, i64 0") 1 nob (m0 := m8)) ++
  checkFault "GEP of index 1 on a pointer to no block" "ub \"access to no block"
    (runText (noBlock "getelementptr i8, ptr addrspace(1) %1, i32 1") 1 nob (m0 := m8)) ++
  checkFault "inbounds GEP of index 1 on a pointer to no block" "memory access through poison"
    (runText (noBlock "getelementptr inbounds i8, ptr addrspace(1) %1, i32 1") 1 nob (m0 := m8)) ++
  checkFault "nusw GEP of index 1 on a pointer to no block"
    "unsupported \"address of a pointer to no block"
    (runText (noBlock "getelementptr nusw i8, ptr addrspace(1) %1, i32 1") 1 nob (m0 := m8)) ++
  checkWords "inbounds GEP of index 0 on a pointer to a block" [12]
    (runText (noBlock "getelementptr inbounds i8, ptr addrspace(1) %0, i32 0") 1 nob 1
      (m0 := m8)) ++
  checkFault "ptrtoint of a pointer to no block" "unsupported \"address of a pointer to no block"
    (runText (noBlock "ptrtoint ptr addrspace(1) %1 to i64" false) 1 nob (m0 := m8)) ++
  checkFault "icmp of a pointer to no block" "unsupported \"address of a pointer to no block"
    (runText (noBlock "icmp eq ptr addrspace(1) %1, %0" false) 1 nob (m0 := m8)) ++
  -- a parameter attribute that reads the address (`withAttrs`), given the pointer to no block
  (["nonnull", "align 4"].foldl (fun acc a => acc ++
    checkFault s!"{a} parameter given a pointer to no block"
      "unsupported \"address of a pointer to no block"
      (runText ("define ptx_kernel void @k(ptr addrspace(1) %0, ptr addrspace(1) " ++ a ++
        " %1) {\n  ret void\n}\n") 1 nob (m0 := m8))) #[])

/-- **`bitcast <4 x i8>` to `i32` puts lane 0 low**, a test of `castV_join` at a second size
(`castV_halves` is its instance at `<2 x i32>`): for every layout, memory and oracle numbers, the
`bitcast` of the bytes `[1, 2, 3, 4]` to `i32` is the word `0x04030201`. -/
theorem castV_bytes4 (l : Layout) (m : Mem) (ch : Nat → Nat) :
    castV l m .bitcast (.vec 4 (.int 8)) (.vec [.bits 8 1#8, .bits 8 2#8, .bits 8 3#8, .bits 8 4#8])
      (.int 32) ch = .ok (.bits 32 0x04030201#32) :=
  (castV_join l m ch (n := 4) (w := 8) 0x04030201#32).trans rfl

/-- A pointer result's block and offset, or what else the GEP or access gave, as a message. -/
def ptrOrMsg : Except Fault Val → String
  | .ok (.ptr p) => s!"ptr {p.block} {p.off}"
  | .ok v => s!"{repr v}"
  | .error e => err e

/-- `getelementptr` and stores at the edges of the representation (`gepPtr`, `Layout.encode`),
each with the result it must give. On a layout with 32-bit pointers and a block of 1 byte at
address 16: every index zero gives the pointer back, an offset of `2 ^ 32` included (`inbounds`),
and the access through it is refused as the direct one is; a nonzero index reduces the offset
modulo the index width (offset `2 ^ 32 + 1` by `-1` is 0, the address LangRef's arithmetic gives),
an `i64` index of `2 ^ 32`, whose value at the index width is 0, included (offset `2 ^ 32` to 0,
the same address). An `i64` index of `2 ^ 32`
loses its value at the index width: poison under `nusw` and under `nuw` on a pointer to no block
(no address) as on the block's, and no poison without flags. A poison, `undef` or defined
`<8 x i1>` is not stored, with the same fault; a poison `<4 x i8>` is. -/
def gepStoreTests : Array String :=
  let l32 : Layout := match Layout.parse "e-p:32:32" with
    | .ok l => l
    | .error _ => Kernels.vadd.prog.layout
  let l64 := Kernels.vadd.prog.layout
  let blk (sz : Nat) : Sem.Block :=
    { space := 0, size := sz, live := true, readOnly := false, owner := Owner.all,
      bytes := fun _ => .byte 7, addr := 16, gaddr := 16 }
  let mem (sz : Nat) : Mem :=
    { blocks := fun c => if c = 1 then some (blk sz) else Option.none, next := 2 }
  let m := mem 1
  let big : Int := 2 ^ 32
  let want (name : String) (got want : String) : Array String :=
    if got == want then #[] else #[s!"{name}: {got}, not {want}"]
  let gep (fl : GepFlags) (src : Ty) (p : Ptr) (idx : List Val) := gepPtr l32 m fl src 0 p idx
  let loadAt (p : Ptr) : String :=
    match m.load l32 default 0 (.int 8) p (some 1) with
    | .ok v => s!"{repr v}"
    | .error e => err e
  let storeOf (t : Ty) (v : Val) : String :=
    match (mem 8).store l64 default 0 t v ⟨1, 0⟩ (some 1) with
    | .ok _ => "stored"
    | .error e => err e
  let notType := err (.unsupported "store of a value not of the type")
  want "all-zero inbounds GEP of offset 2^32" (ptrOrMsg (gep { inbounds := true } (.int 8)
    ⟨1, big⟩ [.bits 32 0])) s!"ptr 1 {big}" ++
  want "all-zero GEP, two indices" (ptrOrMsg (gep { inbounds := true } (.arr 4 (.int 8))
    ⟨1, big⟩ [.bits 32 0, .bits 32 0])) s!"ptr 1 {big}" ++
  want "i64 index of 2^32, no flags" (ptrOrMsg (gep {} (.int 8) ⟨1, big⟩
    [.bits 64 (BitVec.ofNat 64 (2 ^ 32))])) "ptr 1 0" ++
  want "access at offset 2^32 after the GEP" (loadAt ⟨1, big⟩)
    (err (.ub "access out of bounds")) ++
  want "nonzero GEP from offset 2^32 + 1" (ptrOrMsg (gep {} (.int 8) ⟨1, big + 1⟩
    [.bits 32 (BitVec.ofInt 32 (-1))])) "ptr 1 0" ++
  want "nonzero inbounds GEP from offset 2^32 + 1" (ptrOrMsg (gep { inbounds := true } (.int 8)
    ⟨1, big + 1⟩ [.bits 32 (BitVec.ofInt 32 (-1))])) (repr Val.poison).pretty ++
  want "lossy nusw index, no address" (ptrOrMsg (gep { nusw := true } (.int 8) ⟨5, 0⟩
    [.bits 64 (BitVec.ofNat 64 (2 ^ 32))])) (repr Val.poison).pretty ++
  want "lossy nuw index, no address" (ptrOrMsg (gep { nuw := true } (.int 8) ⟨5, 0⟩
    [.bits 64 (BitVec.ofNat 64 (2 ^ 32))])) (repr Val.poison).pretty ++
  want "lossy nusw index, an address" (ptrOrMsg (gep { nusw := true } (.int 8) ⟨1, 0⟩
    [.bits 64 (BitVec.ofNat 64 (2 ^ 32))])) (repr Val.poison).pretty ++
  want "lossy index, no flags, no address" (ptrOrMsg (gep {} (.int 8) ⟨5, 0⟩
    [.bits 64 (BitVec.ofNat 64 (2 ^ 32 + 3))])) "ptr 5 3" ++
  want "nusw index 1, no address (control)" (ptrOrMsg (gep { nusw := true } (.int 8) ⟨5, 0⟩
    [.bits 64 1])) (err (.unsupported "address of a pointer to no block")) ++
  want "store poison <8 x i1>" (storeOf (.vec 8 (.int 1)) .poison) notType ++
  want "store undef <8 x i1>" (storeOf (.vec 8 (.int 1)) .undef) notType ++
  want "store defined <8 x i1>" (storeOf (.vec 8 (.int 1))
    (.vec (List.replicate 8 (.bits 1 0)))) notType ++
  want "store poison [2 x <8 x i1>]" (storeOf (.arr 2 (.vec 8 (.int 1))) .poison) notType ++
  want "store poison <4 x i8> (control)" (storeOf (.vec 4 (.int 8)) .poison) "stored"

#guard gepStoreTests.isEmpty

/-- The start of a function against the module of kernel text `src`, on the buffer of
`startText` as its argument: the function of text `fsrc` named `name`, or `src`'s kernel. -/
def startIn (src : String) (fsrc : Option String) (name : String) :
    Except String (List Val) := do
  let prog ← importBytes (Target.nvptx.layoutLine ++ src).toUTF8
  let fn ← match fsrc with
    | some f =>
      let other ← importBytes (Target.nvptx.layoutLine ++ f).toUTF8
      match other.module.funcs.find? (·.name == name) with
      | some fn => pure fn
      | none => throw "no function"
    | none => match prog.module.funcs.find? (·.name == name) with
      | some fn => pure fn
      | none => throw "no function"
  let (m, c) := ({} : Mem).alloc prog.layout 1 64 16 true false .all 0x100 0x100
  let _ ← (Grid.start prog fn (launch2 1 1 1 1) [.ptr ⟨c, 0⟩] m (fun _ => 0)
    fun _ _ => 0).mapError err
  return []

/-- The start runs a function its module defines (`Module.defines`, in `Func.check`): a kernel of
another module, with `"target-cpu"="sm_80"`, is refused against an `sm_90` module, and so is
one of another module with an `alloca [2147483648 x i8]`; the module's own kernel starts. -/
def startModuleTests : Array String :=
  let host := "define ptx_kernel void @k(ptr %0) #0 {\n  ret void\n}\n\
    attributes #0 = { \"target-cpu\"=\"sm_90\" }\n"
  let sm80 := "define ptx_kernel void @k80(ptr %0) #0 {\n  ret void\n}\n\
    attributes #0 = { \"target-cpu\"=\"sm_80\" }\n"
  let huge := "define ptx_kernel void @big(ptr %0) {\n\
      %2 = alloca [2147483648 x i8], align 1\n\
      ret void\n\
    }\n"
  let notDefined (n : String) := s!"no ptx_kernel definition @{n} in the module"
  checkFault "a kernel of an sm_80 module" (notDefined "k80") (startIn host (some sm80) "k80") ++
  checkFault "a kernel with a 2^31-byte alloca" (notDefined "big")
    (startIn host (some huge) "big") ++
  checkWords "the module's own kernel (control)" [] (startIn host none "k")

#guard startModuleTests.isEmpty

/-- The result `got` named `name` is `want`, or one failure that says what it is. -/
def want (name got want : String) : Array String :=
  if got == want then #[] else #[s!"{name}: {got}, not {want}"]

/-- Accesses at address 0 of the generic space (LangRef, "Pointer Type": "The default address
space is number zero"; address 0 there is the null pointer, which no object has), each with the
result it must give, on blocks of one byte (or two) of value 7: a load through a pointer of space
0 from a block at generic address 0 is undefined behavior (`Mem.check`), the same block at
generic address 1 gives its byte, a block of 2 bytes at `2 ^ 64 - 1` whose offset 1 wraps to
address 0 is undefined behavior there, and a block of space 3 at its own address 0 gives its byte
through a pointer of space 3. An `alloca` at the choice 0 gets the address of its alignment
(`place`: the generic address 4 for `i32`), and a kernel that stores 5 there, loads it back and
stores it to its buffer, run with every choice 0, writes 5. -/
def nullTests : Array String :=
  let l := Kernels.vadd.prog.layout
  let blk (sp sz ad gad : Nat) : Sem.Block :=
    { space := sp, size := sz, live := true, readOnly := false, owner := Owner.all,
      bytes := fun _ => .byte 7, addr := ad, gaddr := gad }
  let load (b : Sem.Block) (a : Nat) (o : Int) : String :=
    let m : Mem := { blocks := fun c => if c = 1 then some b else Option.none, next := 2 }
    match m.load l default a (.int 8) ⟨1, o⟩ (some 1) with
    | .ok v => s!"{repr v}"
    | .error e => err e
  let null := err (.ub "access at address 0 of address space 0 (LangRef, \"Pointer Type\")")
  let byte := s!"{repr (Val.bits 8 7)}"
  let src := "define ptx_kernel void @k(ptr %0) {\n  %p = alloca i32, align 4\n\
    store i32 5, ptr %p, align 4\n  %v = load i32, ptr %p, align 4\n\
    store i32 %v, ptr %0, align 4\n  ret void\n}\n"
  want "a load at generic address 0" (load (blk 0 1 0 0) 0 0) null ++
  want "a load at generic address 1 (control)" (load (blk 0 1 1 1) 0 0) byte ++
  want "a load whose address wraps to 0" (load (blk 0 2 (2 ^ 64 - 1) (2 ^ 64 - 1)) 0 1) null ++
  want "a load of space 3 at its address 0 (control)" (load (blk 3 1 0 16) 3 0) byte ++
  want "the generic address of an i32 alloca at choice 0"
    s!"{place (l.ptr 0).1 4 4 true 0 * 4 % 2 ^ (l.ptr 0).1}" "4" ++
  checkWords "a kernel's alloca at choice 0" [5] (runText src 1 (fun b => [b]) (n := 1))

#guard nullTests.isEmpty

/-- The struct index of a `getelementptr` that its conversion would make 0, and the checks of
`nusw` and `nuw` that read no address, each with the result it must give. At 8-bit pointers, on
a block of 16 bytes at address 16 whose byte `i` is `40 + i`: the `inbounds` index `0, i32 256`
into `{ i8, [0 x i8] × 255, i8 }` selects field 256 at offset 1 (the all-zero test reads the
indices' own values, and `i32 256` is not 0), and the load there gives byte 41. At 32-bit
pointers, on a pointer to no block, an `i32` index of `2 ^ 30` into `i32` (offset `2 ^ 32`, outside
the index width) is poison under `nusw` and under `nuw`, and without flags reduces to offset 0; on
a pointer into a live block (block 1 at address 16) the same, poison under `nusw` and under `nuw`
and, without flags, the pointer at offset 0 of block 1: the product is checked before the
address (LangRef, "'getelementptr' Instruction": the multiplications are `mul nsw` under `nusw`
and `mul nuw` under `nuw`). At 8-bit pointers, an `i16` index of 256 into `i8` on block 1 is not
all-zero (its own value is 256) and its truncation to the index width, `trunc nsw` under
`inbounds`, loses its value, so it is poison; without flags it reduces to offset 0. -/
def gepZeroTests : Array String :=
  let layout (s : String) : Layout := match Layout.parse s with
    | .ok l => l
    | .error _ => Kernels.vadd.prog.layout
  let l8 := layout "e-p:8:8"
  let l32 := layout "e-p:32:32"
  let b1 : Sem.Block :=
    { space := 0, size := 16, live := true, readOnly := false, owner := Owner.all,
      bytes := fun i => .byte (BitVec.ofNat 8 (i + 40)), addr := 16, gaddr := 16 }
  let m : Mem := { blocks := fun c => if c = 1 then some b1 else Option.none, next := 2 }
  let st : Ty := .struct ((.int 8) :: List.replicate 255 (.arr 0 (.int 8)) ++ [.int 8])
  let field := gepPtr l8 m { inbounds := true } st 0 ⟨1, 0⟩ [.bits 32 0, .bits 32 256]
  let loaded := match field with
    | .ok (.ptr p) => match m.load l8 default 0 (.int 8) p (some 1) with
      | .ok v => s!"{repr v}"
      | .error e => err e
    | _ => "no pointer"
  let big (fl : GepFlags) (p : Ptr := ⟨5, 0⟩) :=
    ptrOrMsg (gepPtr l32 m fl (.int 32) 0 p [.bits 32 (2 ^ 30)])
  let wide (fl : GepFlags) := ptrOrMsg (gepPtr l8 m fl (.int 8) 0 ⟨1, 0⟩ [.bits 16 256])
  let poison := (repr Val.poison).pretty
  want "field 256 of an all-zero-looking struct index" (ptrOrMsg field) "ptr 1 1" ++
  want "the load of field 256" loaded s!"{repr (Val.bits 8 41)}" ++
  want "nusw product outside the index width, no address" (big { nusw := true }) poison ++
  want "nuw product outside the index width, no address" (big { nuw := true }) poison ++
  want "the product without flags, no address (control)" (big {}) "ptr 5 0" ++
  want "nusw product outside the index width, a live block" (big { nusw := true } ⟨1, 0⟩) poison ++
  want "nuw product outside the index width, a live block" (big { nuw := true } ⟨1, 0⟩) poison ++
  want "the product without flags, a live block (control)" (big {} ⟨1, 0⟩) "ptr 1 0" ++
  want "an inbounds i16 256 index at index width 8" (wide { inbounds := true }) poison ++
  want "an i16 256 index at index width 8 without flags (control)" (wide {}) "ptr 1 0"

#guard gepZeroTests.isEmpty

/-- Stores of types with no size and the alignment 0, each with the result it must give: a
`store` of `void` (poison) or of `label` (`undef`) is not stored (`Layout.encode` encodes no type
with no size), an `i8` one is; the shared global `@g` of `i8` with `align 0` gets the alignment of
`i8`, 1 (`Layout.alignOf`), and at every choice a generic address other than 0, the choice itself
(choices 1, 2, 3, 4, after `place` keeps them); with `align 4`, the address is 4 times the
choice. -/
def alignTests : Array String :=
  let l := Kernels.vadd.prog.layout
  let b1 : Sem.Block :=
    { space := 0, size := 8, live := true, readOnly := false, owner := Owner.all,
      bytes := fun _ => .byte 7, addr := 16, gaddr := 16 }
  let m : Mem := { blocks := fun c => if c = 1 then some b1 else Option.none, next := 2 }
  let storeOf (t : Ty) (v : Val) : String :=
    match m.store l default 0 t v ⟨1, 0⟩ (some 1) with
    | .ok _ => "stored"
    | .error e => err e
  let notType := err (.unsupported "store of a value not of the type")
  let gaddr (p : Program) (c : Nat) : Nat :=
    match shared p.layout p.module.globals.toList 0 0 (fun _ => c + 1) {} with
    | .ok (m, _) => ((m.blocks (m.next - 1)).map fun (x : Sem.Block) => x.gaddr).getD 0
    | .error _ => 0
  let gaddrs (al : String) : String :=
    match importBytes (Target.nvptx.layoutLine ++
        s!"@g = internal addrspace(3) global i8 undef, align {al}\n" ++
        "define ptx_kernel void @k() {\n  ret void\n}\n").toUTF8 with
    | .ok p => s!"{(List.range 4).map (gaddr p)}"
    | .error e => e
  want "store void poison" (storeOf .void .poison) notType ++
  want "store label undef" (storeOf .label .undef) notType ++
  want "store i8 (control)" (storeOf (.int 8) (.bits 8 1)) "stored" ++
  want "the generic addresses of an align 0 i8 global" (gaddrs "0") "[1, 2, 3, 4]" ++
  want "the generic addresses of an align 4 i8 global (control)" (gaddrs "4") "[4, 8, 12, 16]"

#guard alignTests.isEmpty

/-- Start the kernel `name` of text `fsrc`, or of `src` if none, against the module of text `src`
on one thread, with a buffer of 64 bytes at address 16 as its argument, run it, and give the
start's or the run's fault, or `ran` with the blocks of `sz` bytes (address, generic address),
if `sz` is given, and the buffer's first word; `edit` changes the program of `src` (none by
default). -/
def startRun (src : String) (fsrc : Option String := none) (name := "k")
    (sz : Option Nat := none) (edit : Program → Program := id) : String :=
  match (importBytes (Target.nvptx.layoutLine ++ src).toUTF8).map edit,
      importBytes (Target.nvptx.layoutLine ++ fsrc.getD src).toUTF8 with
  | .ok prog, .ok other =>
    match other.module.funcs.find? (·.name == name) with
    | none => "no function"
    | some fn =>
      let (m, c) := ({} : Mem).alloc prog.layout 1 64 16 true false .all 1 1
      match Grid.start prog fn (launch2 1 1 1 1) [.ptr ⟨c, 0⟩] m (fun _ => 0) fun _ _ => 0 with
      | .error e => err e
      | .ok (g, ctx) =>
        match g.run (launch2 1 1 1 1) ctx 1000 10 with
        | .error e => err e
        | .ok g =>
          let bs := match sz with
            | none => ""
            | some sz => s!", blocks {(List.range (g.mem.next + 4096)).filterMap fun b =>
              (g.mem.blocks b).bind fun x => if x.size = sz then some (x.addr, x.gaddr) else none}"
          let w := match g.mem.load prog.layout default 1 (.int 32) ⟨c, 0⟩ (some 4) with
            | .ok v => s!"{repr v}"
            | .error e => err e
          s!"ran{bs}, word {w}"
  | .error e, _ | _, .error e => e

/-- The `alloca` and shared fallbacks (LangRef, "Allocated Objects"), each with the result it
must give. At 8-bit pointers (the program's layout, `atLayout`: the importer refuses it), where
a block lies below `2 ^ 7` (`placed`): an `alloca` of `[128 x i8]` and one of `i8` with
`align 256` have no address, and the `alloca` is undefined behavior with `allocaMsg`'s message;
`[127 x i8]` runs, at address 1 (nonzero). A shared global of 200 bytes in an 8-bit space 3 has
no address, and the start refuses it (`sharedCheck`). -/
def fitTests : Array String :=
  let k (body : String) := s!"define ptx_kernel void @k(ptr %0) \{\n{body}  ret void\n}\n"
  let a128 := k "  %p = alloca [128 x i8], align 1\n  store i8 1, ptr %p, align 1\n"
  let a256 := k "  %p = alloca i8, align 256\n"
  let a127 := k "  %p = alloca [127 x i8], align 1\n  store i8 1, ptr %p, align 1\n"
  let l8 := atLayout "e-p:8:8"
  let sh := "@g = internal addrspace(3) global [200 x i8] undef, align 1\n\
    define ptx_kernel void @k(ptr %0) {\n  ret void\n}\n"
  let ub (n al : Nat) := err (.ub s!"alloca of {n} bytes at alignment {al}: no address of \
    address space 0 and the generic space holds it (LangRef, \"Allocated Objects\"; \
    insufficient stack space)")
  want "an alloca of [128 x i8] at 8-bit pointers" (startRun a128 (edit := l8)) (ub 128 1) ++
  want "an alloca of i8 with align 256 at 8-bit pointers" (startRun a256 (edit := l8)) (ub 1 256) ++
  want "an alloca of [127 x i8] at 8-bit pointers (control)"
    (startRun a127 (sz := some 127) (edit := l8)) s!"ran, blocks [(1, 1)], word {repr Val.undef}" ++
  want "a shared global of 200 bytes in an 8-bit space 3"
    (startRun sh (edit := atLayout "e-p:16:16-p3:8:8"))
    (err (.unsupported "shared memory with no address of address space 3 and the generic \
      space that holds it (LangRef, \"Allocated Objects\")"))

#guard fitTests.isEmpty

/-- The start runs the module's `ptx_kernel` definition of the kernel's name (`Program.entry`),
each with the result it must give: a module whose `@k` stores 7 to its buffer runs that body
when it is given the body of another `@k` that only returns (word 7), and the module of that
other `@k` does not store when given the storing one (word `undef`); the module's own `@k` runs
(control). A module with only a helper `@h` and a module whose `@k` is a helper (no `ptx_kernel`,
a `.func` in PTX) refuse the start. -/
def entryTests : Array String :=
  let storing := "define ptx_kernel void @k(ptr %0) {\n  store i32 7, ptr %0, align 4\n\
    ret void\n}\n"
  let retOnly := "define ptx_kernel void @k(ptr %0) {\n  ret void\n}\n"
  let helperK := "define void @k(ptr %0) {\n  store i32 7, ptr %0, align 4\n  ret void\n}\n"
  let helperH := "define void @h(ptr %0) {\n  ret void\n}\n"
  let word (v : Val) := s!"ran, word {repr v}"
  let none' := err (.unsupported "no ptx_kernel definition @k in the module")
  want "the storing module given the returning @k" (startRun storing retOnly) (word (.bits 32 7)) ++
  want "the returning module given the storing @k" (startRun retOnly storing) (word .undef) ++
  want "the storing module's own @k (control)" (startRun storing) (word (.bits 32 7)) ++
  want "a module with only the helper @h" (startRun helperH storing) none' ++
  want "a module whose @k is a helper" (startRun helperK) none'

#guard entryTests.isEmpty

/-- Types with no size have no encoding (`Layout.encodes`, `Layout.encode`), each with the result
it must give: `[0 x void]` none, by a poison or an `undef`, nor `{ i8, [0 x void] }`; the empty
aggregate of `[0 x void]` has one, of no bytes, as `encode` says (an array of no elements; the
importer refuses the type), and so has that of `[0 x i8]` (control). -/
def sizedTests : Array String :=
  let l := Kernels.vadd.prog.layout
  let enc (t : Ty) (v : Val) := s!"{(l.encode t v).map List.length}"
  want "[0 x void] encodes" s!"{l.encodes (.arr 0 .void)}" "false" ++
  want "poison [0 x void]" (enc (.arr 0 .void) .poison) "none" ++
  want "undef [0 x void]" (enc (.arr 0 .void) .undef) "none" ++
  want "the empty aggregate of [0 x void]" (enc (.arr 0 .void) (.agg [])) "(some 0)" ++
  want "poison { i8, [0 x void] }" (enc (.struct [.int 8, .arr 0 .void]) .poison) "none" ++
  want "the empty aggregate of [0 x i8] (control)" (enc (.arr 0 (.int 8)) (.agg [])) "(some 0)"

#guard sizedTests.isEmpty

/-- Grid `g` with the function of each frame of each running thread edited by `e`: a frame whose
function no start checked. -/
def editFrames (e : Func → Func) (g : Grid) : Grid :=
  { g with threads := g.threads.map fun
    | .run t => .run { t with frames := t.frames.map fun f => { f with fn := e f.fn } }
    | s => s }

/-- Function `fn` with each call's result type `ret` (when given) and its argument `j` the local
`r` at the argument's written type (when `arg` is `some (j, r)`). -/
def editCall (ret : Option Ty) (arg : Option (Nat × Nat)) (fn : Func) : Func :=
  { fn with blocks := fn.blocks.map fun b => { b with stmts := b.stmts.map fun s =>
    match s.inst with
    | .call fm t c args => { s with inst := .call fm (ret.getD t) c (args.zipIdx.map fun
        | ((.mk w v, ats), i) => match arg with
          | some (j, r) => if i == j then (.mk w (.loc r), ats) else (.mk w v, ats)
          | none => (.mk w v, ats)) }
    | _ => s } }

/-- Six small kernels for the call's checks before it dispatches (`Func.callPreBad`, in `exec`),
on programs or frames no importer made. `llvm.ctlz.i32` declared with no `immarg`, its flag the
constant `false`: the count of leading zeros of 8, 28. The same program with the flag the
register `%1` (`editCall`): refused by the start (`Func.callsBad`, in `Func.check`) and, in a frame
edited after the start (`editFrames`), by the call (`Func.immAt`), each named; LangRef
("'llvm.ctlz.*' Intrinsic", Arguments: "The second argument is a constant flag"). `call nnan
float` of `rsqrt.approx.ftz.f32` of -1 gives poison through the edited frame too; written `call
nnan i32` there, the call is refused for flags on a result that is no floating-point type
(`FastMath.resultBad`), and written `call double`, for a result type that is not the
declaration's (`Func.callTypeBad`), each before the intrinsic runs. -/
def callPreTests : Array String :=
  let none' (b : Val) : List Val := [b, .bits 1 0]
  let ctlz := "define ptx_kernel void @k(ptr addrspace(1) %0, i1 %1) {\n\
      %3 = call i32 @llvm.ctlz.i32(i32 8, i1 false)\n\
      store i32 %3, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n\
    declare i32 @llvm.ctlz.i32(i32, i1)"
  let flagReg (p : Program) : Program :=
    { p with module := { p.module with funcs := p.module.funcs.map (editCall none (some (1, 1))) } }
  let rsqrt := "define ptx_kernel void @k(ptr addrspace(1) %0) #92 {\n\
      %2 = call nnan float @llvm.nvvm.rsqrt.approx.ftz.f(float -1.0)\n\
      store float %2, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n\
    declare float @llvm.nvvm.rsqrt.approx.ftz.f(float)\n\
    attributes #92 = { \"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx81,+sm_80\" }\n"
  checkWords "ctlz, constant flag" [28] (runText ctlz 1 none' 1) ++
  checkFault "ctlz, register flag (start)" "takes one there (Func.immPos) in @k"
    (runText ctlz 1 none' 1 (edit := flagReg)) ++
  checkFault "ctlz, register flag (call)" "is not a constant, where the intrinsic takes a \
    constant whatever its declaration says (LangRef's Arguments of the intrinsic;"
    (runText ctlz 1 none' 1 (pre := editFrames (editCall none (some (1, 1))))) ++
  (match runText rsqrt 1 (fun b => [b]) 1 (pre := editFrames (editCall (some (.fp .float)) none))
    with
    | .ok [.poison] => #[]
    | _ => #["nnan float rsqrt.approx of -1, edited frame: not poison"]) ++
  checkFault "nnan i32 rsqrt.approx (call)" "nnan on a non-floating-point result, where LangRef"
    (runText rsqrt 1 (fun b => [b]) 1 (pre := editFrames (editCall (some (.int 32)) none))) ++
  checkFault "double rsqrt.approx (call)"
    "whose result is written at type double, declared float"
    (runText rsqrt 1 (fun b => [b]) 1 (pre := editFrames (editCall (some (.fp .double)) none)))

#guard callPreTests.isEmpty

/-- Function `fn` edited at declaration `@g`: when `fn` is that declaration, its result type
`ret` (when given) and each parameter's attributes `e` of its own; otherwise each call of `@g`
with each argument's call-site attributes `a` of its own. -/
def editDecl (g : String) (ret : Option Ty) (e a : List Attr → List Attr) (fn : Func) : Func :=
  if fn.blocks.isEmpty then
    if fn.name == g then
      { fn with ret := ret.getD fn.ret,
                params := fn.params.map fun p => { p with attrs := e p.attrs } }
    else fn
  else { fn with blocks := fn.blocks.map fun b => { b with stmts := b.stmts.map fun s =>
    match s.inst with
    | .call fm t (.fn h) args =>
      if h == g then { s with inst := .call fm t (.fn h) (args.map fun (tv, xs) => (tv, a xs)) }
      else s
    | _ => s } }

/-- Program `p` with each function of its module edited by `e`, its intrinsics kept. -/
def editFuncs (e : Func → Func) (p : Program) : Program :=
  { p with module := { p.module with funcs := p.module.funcs.map e } }

/-- Five kernels for a declaration checked as the member its program gives its name
(`Func.declares`, in `Func.check`) and for the call's checks before it evaluates an argument and
before either dispatch (`Func.callPreBad`, in `exec`), on programs or frames no importer made.
`llvm.ctlz.i32` called with the register `%1` as its flag is refused at the start, the flag
position read from the member at the parameter's type (`Func.immPos`); declared
`i64 @llvm.ctlz.i32(i32, i1)` (its member kept, `ctlz` on `i32`) and called with result `i64`, it
is refused at the start, a declaration of no supported intrinsic (`Func.declBad`), before `ctlz`
could write 32 bits to a register of type `i64`. `llvm.lifetime.start.p0` with `byref(i8)` on
its parameter and at the call starts (with `byval` the start refuses the declaration,
`Func.declBad`), and a frame whose call drops the call-site `byref` is refused by the call,
before the intrinsic runs (`Func.callBad`, now in `Func.callPreBad`); the program as imported
runs. `call double` of `rsqrt.approx.ftz.f32` on a local with no value is
refused for its result type, not for the local: the check runs before the arguments' evaluation.
-/
def callDeclTests : Array String :=
  let none' (b : Val) : List Val := [b, .bits 1 0]
  let ctlz := "define ptx_kernel void @k(ptr addrspace(1) %0, i1 %1) {\n\
      %3 = call i32 @llvm.ctlz.i32(i32 8, i1 false)\n\
      store i32 %3, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n\
    declare i32 @llvm.ctlz.i32(i32, i1)"
  let wide (flag : Option (Nat × Nat)) : Program → Program :=
    editFuncs fun fn => editCall (some (.int 64)) flag
      (editDecl "llvm.ctlz.i32" (some (.int 64)) id id fn)
  let life := "define ptx_kernel void @k(ptr addrspace(1) %0) {\n\
      %2 = alloca i32, align 4\n\
      call void @llvm.lifetime.start.p0(ptr %2)\n\
      store i32 5, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n\
    declare void @llvm.lifetime.start.p0(ptr)"
  let byv (xs : List Attr) : List Attr := xs ++ [.ty "byref" (.int 8)]
  let rsqrt := "define ptx_kernel void @k(ptr addrspace(1) %0) #92 {\n\
      %2 = call float @llvm.nvvm.rsqrt.approx.ftz.f(float -1.0)\n\
      store float %2, ptr addrspace(1) %0, align 4\n\
      ret void\n\
    }\n\
    declare float @llvm.nvvm.rsqrt.approx.ftz.f(float)\n\
    attributes #92 = { \"target-cpu\"=\"sm_80\" \"target-features\"=\"+ptx81,+sm_80\" }\n"
  checkFault "ctlz.i32, register flag (start)" "takes one there (Func.immPos) in @k"
    (runText ctlz 1 none' 1 (edit := editFuncs (editCall none (some (1, 1))))) ++
  checkFault "i64 ctlz.i32 (start)" "unsupported intrinsic '@llvm.ctlz.i32' (declared, not defined)"
    (runText ctlz 1 none' 1 (edit := wide none)) ++
  checkFault "lifetime.start, byref dropped at the call (call)"
    "with the ABI attributes none, and parameter 0 of '@llvm.lifetime.start.p0' with"
    (runText life 1 (fun b => [b]) 1 (edit := editFuncs (editDecl "llvm.lifetime.start.p0" none
      byv byv)) (pre := editFrames (editDecl "llvm.lifetime.start.p0" none id fun _ => []))) ++
  checkWords "lifetime.start" [5] (runText life 1 (fun b => [b]) 1) ++
  checkFault "double rsqrt.approx on a local with no value (call)"
    "whose result is written at type double, declared float"
    (runText rsqrt 1 (fun b => [b]) 1
      (pre := editFrames (editCall (some (.fp .double)) (some (0, 99)))))

#guard callDeclTests.isEmpty

/-- The evaluator tests, on the imported programs of `MojoProof.Kernels`; returns the failures. -/
def evalTests : IO (Array String) := do
  let fails := vaddTests Kernels.vadd.prog ++ matmulTests Kernels.matmul.prog
  -- the small kernels: the sum of the counts of the module docstring's bullets (every test
  -- function that runs a small kernel is in the list below)
  IO.println "evaluator: vector_addition (2 oracles, written tiles and their twin, 2 faults), \
    tiled_matmul (2 oracles, the full launch and one block race-checked), rsqrt, 3 oracle \
    counterexamples, 223 small kernels, 2 index steps, 16 index and store checks, 2 corpus \
    starts, the reduction's atomic and 2 twins, 6 null accesses, 10 index checks, 5 store and \
    alignment checks, 4 placement checks, 5 entry checks, 6 encoding checks"
  return fails ++ rsqrtTests ++ oracleTests ++ selectProdTests ++ aggPathTests ++ callPathTests ++
    divPathTests ++ numberingGepTests ++ retAttrTests ++ textTests ++ paramAttrTests ++
    intrinsicAttrTests ++ startMemTests ++ callAttrTests ++ pendingTests ++ (← atomicTests) ++
    (← launchTests) ++ accessTests ++ gepStoreTests ++ startModuleTests ++ nullTests ++
    gepZeroTests ++ alignTests ++
    fitTests ++ entryTests ++ sizedTests ++ callPreTests ++ callDeclTests

end MojoProofTest
