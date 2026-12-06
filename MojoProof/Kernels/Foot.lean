import MojoProof.Sem.Precond
import MojoProof.Sym.KernelCmd
import MojoProof.Kernels.Apart

/-!
# A kernel's footprint, computed from its paths, and the caller's side of it

The data that the theorem over a launch family (docs/proofs/safe.md, "The theorem over a launch
family (plan)") reads off a kernel's paths, and the precondition it puts on a launch's
arguments and memory:

* `Kernel.argBlock fn args i`: the block that argument `i` names, a pointer at offset 0 for a
  pointer parameter (`Param.pointer`) or a struct whose first element is one for a buffer
  parameter (`Param.buffer`, as Mojo passes a `LayoutTensor`), with `Kernel.argBlock_some`, the
  value it reads; and `Kernel.wordArg args i`: the unsigned value of a word argument `i`.
* `Mem.DataBytes m c size`: block `c` of `m` exists and its first `size` bytes are bytes of
  data, neither `undef` nor `poison` nor a pointer's.
* `Kernel.intCast_sext_trunc`: a sign extension of a truncation is the identity on a word below
  the sign bit, one fact of the soundness of `footOf`'s bounds.
* `Kernel.Extent`: the terms of a buffer's extent in bytes (a constant, a word argument's value,
  a product), with their value at the arguments, `Kernel.Extent.eval`.
* `Kernel.FootBuf`, `Kernel.FootScalar` and `Kernel.Foot`: a footprint, its buffers (the
  parameter, the extent term, the alignment, whether a path reads or writes it, the address
  space of its accesses, whether a path loads it with `!invariant.load`), its scalars (the
  parameter, the width and a bound) and the launch shape its offsets assume (a test of the
  launch).
* `Mem.KeepsBlocks m m'`: every block of `m` is a block of `m'`, kept by every launch allocation
  (`Mem.KeepsBlocks.allocNext`) and transitive (`Mem.KeepsBlocks.trans`);
  `Mem.FitsIn l m c a size`: block `c`'s address in space `a`
  plus `size` does not wrap.
* `Kernel.Foot.Pre F fn l args m`: the caller's side of footprint `F` of kernel `fn` at
  arguments and memory: the memory is closed for the arguments (field `closed`, `Mem.Closed`),
  the arguments meet the kernel's parameters as `Sym.Grid.start_ok_at` asks (one a parameter,
  each `byval(T)` one a `T` whose encoding decodes back to it, the attributes of each other one
  giving the argument itself on every memory that keeps the caller's blocks, every copy placed:
  `Func.byvalPlaced`), each
  buffer's argument names a live global buffer of the extent's value (`Mem.Buffer`, read-only
  unless a path writes it) whose bytes do not wrap (`Mem.Fits`), the buffers are distinct
  blocks, each scalar is a word of its width below its bound, the extent of each buffer a path
  reads is data (`Mem.DataBytes`), and each extent is below the sign bit of its space's
  pointers at addresses there that do not wrap (`nowrap`, `Mem.FitsIn`).
* `Sym.Kernel.countBound w tw`: a count's bound at its width `w` and its index's truncation
  width `tw`, below `2 ^ (w - 1)` and at most `2 ^ (t - 1)` (`Sym.Kernel.countBound_lt`).
* `Sym.Kernel.footOf P fn paths`: the footprint of a kernel's loop-free paths, computed from
  their summaries (the pattern it accepts is in its docstring); `none` for every path it does
  not read, for a kernel with a parameter marked `byval` twice or a non-pointer marked
  `byval` (`Sym.Kernel.byvalOne`), and for one with a `byval` type `Func.byvalPlaced` refuses
  (a copy that cannot be placed, a type with padding, `Layout.dense`, or one the semantics does
  not store, `Layout.encodes`), and for a literal count whose extent in bytes is at or above
  `2 ^ 63`. It reads an access's index only as the one-dimensional global index
  `block_idx.x * S + thread_idx.x`, at the stride `S` the kernel's literal stride
  (`Sym.Kernel.fnStride`) or else `block_dim.x`, in 64 bits (`Sym.Kernel.isGidx`) or computed in
  32 bits and zero-extended (`Sym.Kernel.isGidx32`), or the sign extension of the 64-bit index's
  truncation; each special register a call whose declaration's return attributes keep every
  word of a valid launch (`Sym.Kernel.isSreg`); at every valid launch such a call's node
  evaluates to the thread's register word (`Sym.Kernel.isSreg_eval`). Its launch test is
  `Sym.Kernel.launchOf P fn`, the index test (`Sym.Kernel.idxTest`), the one-dimensional shape,
  `Launch.valid` and the kernel's launch check (`Sym.Kernel.footOf_launch`);
  `Sym.Kernel.Foot.launch_valid` and `Sym.Kernel.Foot.launch_stride` read it back. No block
  of a path it reads but the last exits with `phi`s (`Sym.Kernel.pathAccs_phi`,
  `Sym.Kernel.footOf_phi`). Each access's width is `Layout.stored`, what `Mem.load` and
  `Mem.store` access; each load and store of a buffer is at a data type (`Sym.Kernel.dataTy`),
  at which data bytes decode to a defined value (`Sym.Kernel.dataTy_decode`,
  `Sym.Kernel.dataTy_load`); each load of a copy is whole, at the copy's type
  (`Sym.Kernel.copyLoad_whole`), at which every codec's encoding decodes back
  (`Sym.Kernel.copyLoad_round`); each buffer's base is the first field of a load through its
  copy, or the pointer parameter itself (`Sym.Kernel.bufParam_some`); no buffer a path loads
  with `!invariant.load` is written (`Sym.Kernel.footOf_inv`); every branch of every path is on
  a condition `Sym.Kernel.condDef` reads as defined (`Sym.Kernel.pathConds`,
  `Sym.Kernel.footOf_conds`: an `icmp` of two defined words of its width); every obligation of every
  block of every path, those its summary records (`Summary.obls`) and the conditions of its
  entry in the path, is one `Sym.Kernel.oblOk` reads as holding (`Sym.Kernel.pathObls`: each
  node reads only nodes before it, through every operand its evaluation reads,
  `Sym.SNode.opnds`, and each node such an obligation names is one that evaluates without a
  fault, `Sym.Kernel.total`: an integer operation, `icmp` or cast of defined words,
  `Sym.Kernel.wordW`, whose operands have no flag, with no division by a word that may be 0 and
  no shift by a register; a float operation at its type other than `frem` with no flag but
  `contract`; or `Sym.Kernel.gepOk`: a one-index `getelementptr` in space 0 or 1 on a
  footprint buffer's base at a defined word, in any block, whether an access uses it or not; the
  obligations are read from the summaries, not computed from the nodes, so a
  hand-built summary that omits one is not refused for it, `footOf_hand_udiv`, while the block
  checker records one with each node `Sym.SState.def` adds), whatever the path's conditions are,
  and every store stores a defined value of
  its type (`Sym.Kernel.pathStores`, `Sym.Kernel.defV`; in FootEval.lean, `Sem.Mem.store_dataBytes`:
  a store of a word at an integer or float type keeps the data bytes) (`Sym.Kernel.footOf_obls`);
  each scalar is a parameter with no `byval` (`Sym.Kernel.footOf_scalar`). `Sym.Kernel.footOf_some`
  gives each part of what it computed.
* `Sym.Kernel.chaseReg_lastWith` and `Sym.Kernel.resolve_lastWith`: along a path whose blocks
  exit without `phi`s, at the entry valuation of its last block (`Valuation.lastWith false`), a
  register holds the path's start's value or the value of the entry `Kernel.chaseReg` finds,
  at the entry valuation of the block that sets it, and an operand has the value of what
  `Kernel.resolve` gives; on every valuation.
* `Sym.Kernel.Foot.Pre.start`: the launch starts (`Grid.start` returns `.ok`) for every footprint
  `footOf` gives, every launch of its launch test, and arguments and memory of its
  `Kernel.Foot.Pre`, given the module's premises of `Sym.Grid.start_ok_at`, at the memories that
  keep the caller's blocks.
* `Sym.Kernel.launchArgs_kept`, `Sym.Kernel.start_args_at`, `Sym.Kernel.Foot.Pre.scalar_regs`
  and `Sym.Kernel.Foot.Pre.regs`: the start installs the argument of a parameter with no `byval`
  whose attributes give it back on every memory that keeps the caller's blocks
  (`Sym.Kernel.byval_none`), each thread's arguments are made from a memory of every invariant of
  the launch's allocations, so at a footprint's caller every register naming a scalar's
  parameter holds the scalar's argument, a word below its bound, in each thread's start frame:
  the premise on the registers of `Sym.Kernel.defd_eval` and `Sym.Kernel.condDef_eval` there,
  and on the count's of `Sym.Kernel.guardCount_lt`.
* The launch's facts (`Sym.Kernel.Foot.launch_valid`, `Sym.Kernel.Foot.cell_word`) and the
  global index's word below a count (`Sym.Kernel.Foot.index_word`, `Sym.Kernel.Foot.index_in`,
  `Sym.Kernel.Foot.index_nowrap`) are in MojoProof/Kernels/FootLaunch.lean.

The operands these definitions read evaluated along a path (`Sym.Kernel.nodeOf_lastWith`,
`Sym.Kernel.isGidx_eval`, `Sym.Kernel.indexKey_eval`, `Sym.Kernel.defd_eval`,
`Sym.Kernel.condDef_eval`, `Sym.Kernel.keyOf_lastWith` and `Sym.Kernel.guardCount_lt`) are in
MojoProof/Kernels/FootEval.lean. The rest of the link from the summaries' operands to these
values along a run (the run's valuations along a path its `lastWith` ones, whose registers at the
path's start are the start frame's, and each access of a run along a path inside its buffer's
extent), and the theorem from `Kernel.Foot.Pre` to `Kernel.Safe`, are not here.
vector_addition's footprint computed by `footOf` is in MojoProof/Kernels/VaddFoot.lean, and a
launch, arguments and memory of its `Kernel.Foot.Pre` at each of two launches are in
MojoProofTest/Foot.lean; kernels whose
obligations or stores `footOf` refuses (a division by 0 or by a count that may be 0, a store of
`poison` or at a type that is no data type), and ones it accepts, are in MojoProofTest/FootObl.lean.
-/

namespace MojoProof.Sem

open MojoProof.LLVM

/-- **The block an argument names**, for every kernel `fn`, list of arguments and position `i`:
the block of argument `i` when parameter `i` of `fn` is a pointer parameter (`Param.pointer`)
and the argument a pointer at offset 0, or parameter `i` is a buffer parameter (`Param.buffer`,
`byval` of a struct whose first field is a pointer) and the argument a struct (`.agg`) whose
first element is a pointer at offset 0, as Mojo passes a `LayoutTensor` (`Map2.args`); `none`
for any other parameter or value and past either list's end. -/
def Kernel.argBlock (fn : Func) (args : List Val) (i : Nat) : Option Nat :=
  match fn.params[i]?, args[i]? with
  | some q, some (.ptr p) => if q.pointer = true ∧ p.off = 0 then some p.block else none
  | some q, some (.agg (.ptr p :: _)) => if q.buffer = true ∧ p.off = 0 then some p.block else none
  | _, _ => none

/-- **The value an argument's block is read from**, for every kernel `fn`, list of arguments,
position `i` and block `c` with `Kernel.argBlock fn args i = some c`: argument `i` is a pointer
`p`, or a struct whose first element is `p`, with `p` at offset 0 of block `c`. -/
theorem Kernel.argBlock_some {fn : Func} {args : List Val} {i c : Nat}
    (h : Kernel.argBlock fn args i = some c) :
    ∃ p : Ptr, p.block = c ∧ p.off = 0 ∧
      (args[i]? = some (.ptr p) ∨ ∃ vs, args[i]? = some (.agg (.ptr p :: vs))) := by
  unfold Kernel.argBlock at h
  split at h
  · rename_i p _ ha
    split at h
    · exact ⟨p, Option.some.inj h, ‹_ ∧ _›.2, .inl ha⟩
    · cases h
  · rename_i p vs _ ha
    split at h
    · exact ⟨p, Option.some.inj h, ‹_ ∧ _›.2, .inr ⟨vs, ha⟩⟩
    · cases h
  · cases h

/-- **The unsigned value of a word argument**, for every list of arguments and position `i`:
the number argument `i`'s bits hold when it is a word (`.bits`), and 0 for any other value and
past the list's end. -/
def Kernel.wordArg (args : List Val) (i : Nat) : Nat :=
  match args[i]? with
  | some (.bits _ b) => b.toNat
  | _ => 0

/-- **The first `size` bytes of a block are data**, for every memory `m`, block number `c` and
size: block `c` of `m` exists and each of its bytes below `size` is a byte of data (`.byte`),
not `undef` (an operation on `undef` stops a run as unsupported), `poison` or a byte of a stored
pointer. -/
def Mem.DataBytes (m : Mem) (c size : Nat) : Prop :=
  ∃ blk, m.blocks c = some blk ∧ ∀ i < size, (match blk.bytes i with
    | .byte _ => true
    | _ => false) = true

/-- **A sign extension of a truncation is the identity below the sign bit**, for every widths
`w`, `v` and word `b` of width `v` whose value is below `2 ^ (w - 1)`: `trunc` to `w` bits, then
`sext` back to `v` bits (`intCast`), give `b`. The fact by which `Sym.Kernel.footOf` reads a
`sext (trunc x)` index as `x`, at `0 ≤ x < n < 2 ^ (w - 1)` for the count `n` of its guard. -/
theorem Kernel.intCast_sext_trunc {v w : Nat} {b : BitVec v} (hb : b.toNat < 2 ^ (w - 1)) :
    (intCast .trunc w (.bits v b) >>= intCast .sext v) = pure (.bits v b) := by
  have h1 : b.toNat < 2 ^ w := lt_of_lt_of_le hb (Nat.pow_le_pow_right (by omega) (by omega))
  have hs : (b.setWidth w).toNat = b.toNat := by
    rw [BitVec.toNat_setWidth, Nat.mod_eq_of_lt h1]
  have hm : (b.setWidth w).msb = false := by
    rw [BitVec.msb_eq_decide, hs]; exact decide_eq_false (by omega)
  have he : (b.setWidth w).signExtend v = b := by
    rw [BitVec.signExtend_eq_setWidth_of_msb_false hm]
    apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_setWidth, hs, Nat.mod_eq_of_lt b.isLt]
  show (Except.ok (Val.bits v ((b.setWidth w).signExtend v)) : Except Fault Val) = _
  rw [he]; rfl

/-- **A buffer's extent in bytes, as a term** of the arguments: a constant, the unsigned value
of a word argument (`Kernel.wordArg`), or a product. -/
inductive Kernel.Extent where
  /-- The constant `n`. -/
  | const (n : Nat)
  /-- The unsigned value of word argument `i`. -/
  | word (i : Nat)
  /-- The product of two extents. -/
  | mul (a b : Kernel.Extent)
  deriving DecidableEq, Repr

/-- **The value of an extent term** at the arguments `args`, for every term: a constant's
number, `Kernel.wordArg args i` for `word i`, and the product of the values for `mul`. -/
def Kernel.Extent.eval (args : List Val) : Kernel.Extent → Nat
  | .const n => n
  | .word i => Kernel.wordArg args i
  | .mul a b => a.eval args * b.eval args

/-- **A buffer of a footprint**: the parameter whose argument names its block
(`Kernel.argBlock`), its extent in bytes as a term of the arguments (`Kernel.Extent`: the bound
of the offsets of its accesses plus their width), the alignment of its accesses, whether a path
of the kernel reads it and whether one writes it, the address space of the pointers of its
accesses, and whether a path loads it with `!invariant.load` (LangRef: the memory location such
a load reads is not modified while it is dereferenceable, so a buffer that is also written is
refused, `Sym.Kernel.footOf_inv`). -/
structure Kernel.FootBuf where
  /-- Builds a buffer of a footprint from its seven fields. -/
  mk ::
  /-- The parameter whose argument names the buffer's block. -/
  param : Nat
  /-- The extent in bytes, a term of the arguments. -/
  extent : Kernel.Extent
  /-- The alignment of the buffer's accesses. -/
  align : Nat
  /-- Whether a path reads the buffer. -/
  reads : Bool
  /-- Whether a path writes the buffer. -/
  writes : Bool
  /-- The address space of the pointers of the buffer's accesses. -/
  space : Nat
  /-- Whether a path loads the buffer with `!invariant.load`. -/
  inv : Bool
  deriving DecidableEq, Repr

/-- **A scalar of a footprint**: the parameter, its width in bits, and the bound below which
the arithmetic of the kernel's offsets assumes its value (as `Map2.Pre`'s `n < 2 ^ 31`). -/
structure Kernel.FootScalar where
  /-- Builds a scalar of a footprint from its three fields. -/
  mk ::
  /-- The parameter. -/
  param : Nat
  /-- The width in bits. -/
  width : Nat
  /-- The value's bound. -/
  bound : Nat
  deriving DecidableEq, Repr

/-- **A kernel's footprint**: the buffers its paths access, the scalars its offsets read, and
the launch shape its offsets assume, a test of the launch (for an index of `x` registers only,
side 1 in `y` and `z` for the grid and the block). -/
structure Kernel.Foot where
  /-- Builds a footprint from its three fields. -/
  mk ::
  /-- The buffers. -/
  bufs : List Kernel.FootBuf
  /-- The scalars. -/
  scalars : List Kernel.FootScalar
  /-- The launch shape the offsets assume. -/
  launch : Launch → Bool

/-- **The one-dimensional launch shape**: the grid and the block have side 1 in `y` and `z`. -/
def Kernel.oneD (L : Launch) : Bool :=
  L.grid .y == 1 && L.grid .z == 1 && L.block .y == 1 && L.block .z == 1

/-- **A memory keeps another's blocks**: for every memories `m` and `m'`, every block of `m` is,
unchanged, a block of `m'`. Every launch allocation that succeeds keeps it
(`Mem.KeepsBlocks.allocNext`), so every memory at which `Grid.start` reads a parameter's
attributes keeps the caller's blocks (`Sym.Grid.start_ok_at`). -/
def Mem.KeepsBlocks (m m' : Mem) : Prop := ∀ c x, m.blocks c = some x → m'.blocks c = some x

/-- Every memory keeps its own blocks. -/
theorem Mem.KeepsBlocks.refl (m : Mem) : m.KeepsBlocks m := fun _ _ h => h

/-- A launch allocation that succeeds keeps the blocks a memory keeps (`Mem.allocNext_blocks`). -/
theorem Mem.KeepsBlocks.allocNext {l : Layout} {m m₁ m₂ : Mem} {space size align : Nat}
    {live readOnly : Bool} {owner : Owner} {addr gaddr : Nat} {init : List MemByte} {d : Nat}
    (h : m₁.allocNext l space size align live readOnly owner addr gaddr init = .ok (m₂, d))
    (hk : m.KeepsBlocks m₁) : m.KeepsBlocks m₂ :=
  fun _ _ hx => Mem.allocNext_blocks h (hk _ _ hx)

/-- **A memory keeps the blocks a memory it keeps keeps**: for every memories `m`, `m₁`, `m₂`, if
`m₁` keeps `m`'s blocks and `m₂` keeps `m₁`'s, `m₂` keeps `m`'s. -/
theorem Mem.KeepsBlocks.trans {m m₁ m₂ : Mem} (h₁ : m.KeepsBlocks m₁) (h₂ : m₁.KeepsBlocks m₂) :
    m.KeepsBlocks m₂ :=
  fun c x hx => h₂ c x (h₁ c x hx)

/-- **A block's addresses in an address space do not wrap**, for every layout, memory `m`, block
number `c`, space `a` and size: block `c` of `m` exists and its address in space `a`, the base
`Mem.addr` takes (its own address in its own space, its generic one in another), plus `size` is
at most `2 ^ w`, for pointers of `w` bits in space `a`. -/
def Mem.FitsIn (l : Layout) (m : Mem) (c a size : Nat) : Prop :=
  ∃ blk, m.blocks c = some blk ∧
    (if a = blk.space then blk.addr else blk.gaddr) + size ≤ 2 ^ (l.ptr a).1

/-- **The caller's side of a footprint**, for every footprint `F`, kernel `fn`, layout `l`,
arguments and memory `m`: `m` is closed for the arguments (`closed`, which no field per buffer
gives: `Mem.Closed` also says that no block has number 0 or a number from `next` on); the
arguments meet `fn`'s parameters as `Sym.Grid.start_ok_at` asks: as many arguments as parameters
(`arity`), the argument of every `byval(T)` parameter encodes as a `T` to bytes that decode back
to it (`byval`: the start's copy, which the kernel's load of it reads back), the attributes
of every other parameter give its argument itself on every memory that keeps `m`'s blocks
(`attrs`, `withAttrs`, `Mem.KeepsBlocks`: the memories at which the start reads them), and every
`byval` copy can be placed (`placed`, `Func.byvalPlaced`); each buffer's
argument names a block that is a live global buffer of its extent's value at its alignment,
read-only unless a path writes it (`Mem.Buffer`), whose first extent bytes have generic
addresses that do not wrap (`Mem.Fits`); the buffers' blocks are distinct; each scalar is a word
of its width below its bound; the extent of each buffer a path reads is data
(`Mem.DataBytes`); and each buffer's extent is below the sign bit of the pointers of its
accesses' space, at addresses in that space that do not wrap (`nowrap`, `Mem.FitsIn`: the
checks of a `getelementptr inbounds` or `nusw` on its offsets, `Kernel.Foot.index_nowrap`); and
the arguments pass the start's argument check (`typed`, `Func.checkArgs`: each a value of its
parameter's type, or of `T` for `byval(T)`, naming no block of another address space at that
type, which the other fields do not give: an `i8` word for an `i32` parameter meets them). It
says nothing of the data's values. -/
structure Kernel.Foot.Pre (F : Kernel.Foot) (fn : Func) (l : Layout) (args : List Val) (m : Mem) :
    Prop where
  /-- Builds the caller's side of a footprint from its eleven fields. -/
  mk ::
  /-- `m` is closed for the arguments. -/
  closed : m.Closed args
  /-- As many arguments as parameters. -/
  arity : args.length = fn.params.length
  /-- The argument of every `byval(T)` parameter encodes as a `T` to bytes that decode back to
  it: a premise that narrows the arguments (one whose `poison` tail encodes but decodes to
  another value meets it at no memory), not a consequence of the encoding; every codec's image
  meets it (`Sym.Kernel.copyLoad_round`). At a parameter marked `byval` twice it asks this at both
  types, which no argument meets at a `float` and a struct; `Sym.Kernel.footOf` refuses such a
  parameter (`Sym.Kernel.byvalOne`). -/
  byval : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t, Attr.ty "byval" t ∈ p.attrs →
    ∃ bs, l.encode t v = some bs ∧ l.decode t bs = some v
  /-- The attributes of every other parameter give its argument itself on every memory that keeps
  `m`'s blocks. -/
  attrs : ∀ p v, (p, v) ∈ fn.params.zip args → (∀ t, Attr.ty "byval" t ∉ p.attrs) →
    ∀ m' : Mem, m.KeepsBlocks m' → withAttrs l m' p.ty p.attrs v = .ok v
  /-- Every `byval` copy can be placed. -/
  placed : fn.byvalPlaced l args = true
  /-- Each buffer's argument names a live global buffer of its extent whose bytes do not wrap. -/
  bufs : ∀ e ∈ F.bufs, ∃ c, Kernel.argBlock fn args e.param = some c ∧
    m.Buffer c (e.extent.eval args) e.align e.writes ∧ m.Fits l c (e.extent.eval args)
  /-- The buffers' blocks are distinct. -/
  apart : (F.bufs.map fun e => Kernel.argBlock fn args e.param).Nodup
  /-- Each scalar is a word of its width below its bound. -/
  scalars : ∀ s ∈ F.scalars, ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧
    v.toNat < s.bound
  /-- The extent of each buffer a path reads is data. -/
  data : ∀ e ∈ F.bufs, e.reads = true → ∃ c, Kernel.argBlock fn args e.param = some c ∧
    m.DataBytes c (e.extent.eval args)
  /-- Each buffer's extent is below the sign bit of its space's pointers, at addresses there that
  do not wrap. -/
  nowrap : ∀ e ∈ F.bufs, ∃ c, Kernel.argBlock fn args e.param = some c ∧
    e.extent.eval args < 2 ^ ((l.ptr e.space).1 - 1) ∧ m.FitsIn l c e.space (e.extent.eval args)
  /-- The arguments pass the start's argument check (`Func.checkArgs`): each is a value of its
  parameter's type, or of `T` for a `byval(T)` parameter, naming no block of another address
  space at that type. -/
  typed : fn.checkArgs l m args = .ok ()

-- `Kernel.Foot.Pre`'s field `byval` at fea1c6ff, that each `byval(T)` argument encodes as a `T`:
-- it follows. The constructor `mk` at fea1c6ff, from that field, does not hold of the structure
-- now: an argument with a `poison` tail meets it and not `Pre` (MojoProofTest/FootRun.lean
-- `poison_not_pre`).
example {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val} {m : Mem}
    (h : F.Pre fn l args m) : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t,
      Attr.ty "byval" t ∈ p.attrs → (l.encode t v).isSome := fun p v hq t ht => by
  obtain ⟨bs, he, -⟩ := h.byval p v hq t ht
  simp [he]

end MojoProof.Sem

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **Where a register's entry comes from along a path**: for the summaries `pre` of the blocks
before a block, the latest first, the first of them that sets register `r` (`Summary.regs`),
with the blocks before it, and `r`'s entry there; `none` when none of them sets it (the
register holds at the block what it held at the path's start). -/
def Kernel.chaseReg (r : Nat) : List Summary → Option (List Summary × SVal)
  | [] => none
  | S :: pre => match S.regs.lookup r with
    | some v => some (S :: pre, v)
    | none => Kernel.chaseReg r pre

/-- **An operand along a path, its registers followed back**: for an operand `v` of the block
whose summary heads `ctx` (the blocks before it after it, the latest first), at most `fuel`
registers followed: `.inl r` when `v` is a register that no block of the path before sets (the
path's start holds it, a parameter at the entry block), and `.inr (ctx', v')` with `v'` no
register when `v` is `v'` of the block heading `ctx'` (the block itself when `v` is not a
register). -/
def Kernel.resolve : Nat → List Summary → SVal → Option (Nat ⊕ (List Summary × SVal))
  | fuel + 1, _ :: pre, .reg r => match Kernel.chaseReg r pre with
    | none => some (.inl r)
    | some (ctx', v) => Kernel.resolve fuel ctx' v
  | _, _, .reg _ => none
  | _, ctx, v => some (.inr (ctx, v))

/-- **The node an operand is along a path**: `Kernel.resolve`'s operand when it is node `j` of
its block's table, with the blocks from it; `none` for a register of the path's start, a
constant, or a node past the table. -/
def Kernel.nodeOf (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option (List Summary × SNode) :=
  match Kernel.resolve fuel ctx v with
  | some (.inr (S :: pre, .node j)) => S.nodes[j]?.map fun nd => (S :: pre, nd)
  | _ => none

/-- **The last block of a path joined to another**, for every flag, valuation `V`, label `l`,
summary `S` and paths `ps` and `qs`: the last block of `(l, ds, S) :: (ps ++ qs)` from `V` is
that of `qs` from the last block of `(l, ds, S) :: ps`, its entry valuation, label and summary
(`Valuation.lastWith`). -/
theorem Valuation.lastWith_append (c : Bool) : ∀ (V : Valuation) (l : Nat) (S : Summary)
    (ps qs : List (Nat × List Cond × Summary)),
    V.lastWith c l S (ps ++ qs) =
      (V.lastWith c l S ps).1.lastWith c (V.lastWith c l S ps).2.1 (V.lastWith c l S ps).2.2 qs
  | _, _, _, [], _ => rfl
  | V, l, S, (l', _, S') :: ps, qs => Valuation.lastWith_append c (V.intoWith c l S) l' S' ps qs

/-- **The context of a path's last block**, for every flag, valuation, label, conditions,
summary and path: the summaries of the path `(l, ds, S) :: ps`, the latest first (the list
`Kernel.pathAccs` gives a block's accesses), start with the last block's summary
(`Valuation.lastWith`). -/
theorem Valuation.lastWith_ctx (c : Bool) (V : Valuation) (l : Nat) (ds : List Cond)
    (S : Summary) (ps : List (Nat × List Cond × Summary)) :
    ∃ pre, (((l, ds, S) :: ps).map (·.2.2)).reverse = (V.lastWith c l S ps).2.2 :: pre := by
  induction ps using List.reverseRecOn with
  | nil => exact ⟨[], rfl⟩
  | append_singleton qs q _ =>
    refine ⟨(((l, ds, S) :: qs).map (·.2.2)).reverse, ?_⟩
    rw [← List.cons_append, List.map_append, List.reverse_append, Valuation.lastWith_append]
    rfl

/-- **A register chased back along a path holds the value of its entry**, for every valuation
`V`, label `l`, conditions, summary `S`, path `ps` whose blocks before the last exit without
`phi`s (no `Exit.phi`), and register `r`: at the entry valuation of the path's last block
(`Valuation.lastWith false`), `r` holds `V`'s value of it when no block before sets it
(`Kernel.chaseReg` gives `none` on the summaries before, the latest first), and otherwise the
value of the entry `v` that `Kernel.chaseReg` finds, at the entry valuation of the block that
sets it: the last block of a prefix `qs` of `ps`, with the context `Kernel.chaseReg` gives.
On every valuation, not only along a run. -/
theorem Kernel.chaseReg_lastWith {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ ((l, ds, S) :: ps).dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e) (r : Nat) :
    match Kernel.chaseReg r (((l, ds, S) :: ps).map (·.2.2)).reverse.tail with
    | none => (V.lastWith false l S ps).1.regs r = V.regs r
    | some (ctx, v) => ∃ qs, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
        (V.lastWith false l S ps).1.regs r = (v.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)).toOption := by
  induction ps using List.reverseRecOn with
  | nil => exact rfl
  | append_singleton qs q ih =>
    have hd : ((l, ds, S) :: (qs ++ [q])).dropLast = (l, ds, S) :: qs := by
      rw [← List.cons_append, List.dropLast_concat]
    rw [hd] at hx
    have ih := ih fun b hb => hx b (List.mem_of_mem_dropLast hb)
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S qs
    have hc : (((l, ds, S) :: (qs ++ [q])).map (·.2.2)).reverse.tail =
        (V.lastWith false l S qs).2.2 :: pre := by
      rw [← List.cons_append, List.map_append, List.reverse_append, hpre]; rfl
    have hlast : (V.lastWith false l S (qs ++ [q])).1 =
        (V.lastWith false l S qs).1.intoWith false (V.lastWith false l S qs).2.1
          (V.lastWith false l S qs).2.2 := by
      rw [Valuation.lastWith_append]; rfl
    have hS : ∀ x d e, (V.lastWith false l S qs).2.2.exit ≠ .phi x d e := by
      have hm : (V.lastWith false l S qs).2.2 ∈ ((l, ds, S) :: qs).map (·.2.2) := by
        rw [← List.mem_reverse, hpre]; exact List.mem_cons_self
      obtain ⟨b, hb, he⟩ := List.mem_map.1 hm
      rw [← he]; exact hx b hb
    have hinto : ((V.lastWith false l S qs).1.intoWith false (V.lastWith false l S qs).2.1
        (V.lastWith false l S qs).2.2).regs r =
        regVal (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)
          (V.lastWith false l S qs).2.2.regs r := by
      unfold Valuation.intoWith
      cases hxe : (V.lastWith false l S qs).2.2.exit with
      | phi x d e => exact absurd hxe (hS x d e)
      | _ => rfl
    rw [hc, hlast, hinto]
    unfold regVal
    cases hv : (V.lastWith false l S qs).2.2.regs.lookup r with
    | some v =>
      simp only [Kernel.chaseReg, hv]
      exact ⟨qs, List.prefix_append qs [q], hpre, rfl⟩
    | none =>
      simp only [Kernel.chaseReg, hv]
      rw [hpre] at ih
      simp only [List.tail_cons] at ih
      rcases hch : Kernel.chaseReg r pre with _ | ⟨ctx, v⟩
      · simp only [hch] at ih ⊢; exact ih
      · simp only [hch] at ih ⊢
        obtain ⟨qs', hq, he, hr⟩ := ih
        exact ⟨qs', hq.trans (List.prefix_append qs [q]), he, hr⟩

/-- **An operand resolved along a path has the value of what it resolves to**, for every
valuation `V`, label `l`, conditions, summary `S`, fuel, path `ps` whose blocks exit without
`phi`s (no `Exit.phi`), and operand `v` of the path's last block: at the entry valuations
(`Valuation.lastWith false`) and node values (`vals`) of the blocks, `v`'s value (as an
`Option`) is `V`'s value of register `r` when `Kernel.resolve` gives `.inl r` (a register no
block before sets), and the value of `v'` at the last block of a prefix `qs` of `ps` when it
gives `.inr (ctx, v')`, `ctx` that block's context (by `Kernel.chaseReg_lastWith` at each
register followed). On every valuation, not only along a run. -/
theorem Kernel.resolve_lastWith {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    (fuel : Nat) : ∀ {ps : List (Nat × List Cond × Summary)},
    (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) → ∀ v : SVal,
    match Kernel.resolve fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v with
    | some (.inl r) => (v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)).toOption =
          V.regs r
    | some (.inr (ctx, v')) => ∃ qs, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
        (v.eval (V.lastWith false l S ps).1
          (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)).toOption =
        (v'.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes)).toOption
    | none => True := by
  induction fuel with
  | zero =>
    intro ps _ v
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S ps
    rw [hpre]
    cases v with
    | reg r => simp only [Kernel.resolve]
    | _ => simp only [Kernel.resolve]; exact ⟨ps, List.prefix_refl ps, hpre, rfl⟩
  | succ n ih =>
    intro ps hx v
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S ps
    rw [hpre]
    cases v with
    | reg r =>
      have hc := Kernel.chaseReg_lastWith (V := V)
        (fun b hb => hx b (List.mem_of_mem_dropLast hb)) r
      rw [hpre] at hc
      simp only [List.tail_cons] at hc
      have hr : ((SVal.reg r).eval (V.lastWith false l S ps).1
          (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)).toOption =
          (V.lastWith false l S ps).1.regs r := by
        simp only [SVal.eval]
        cases (V.lastWith false l S ps).1.regs r <;> rfl
      simp only [Kernel.resolve]
      rcases hch : Kernel.chaseReg r pre with _ | ⟨ctx', v'⟩
      · simp only [hch] at hc ⊢
        rw [hr]; exact hc
      · simp only [hch] at hc ⊢
        obtain ⟨qs, hq, rfl, he⟩ := hc
        have hi := ih (ps := qs) (fun b hb => hx b (by
          rcases List.mem_cons.1 hb with h | h
          · exact h ▸ List.mem_cons_self
          · exact List.mem_cons_of_mem _ (hq.subset h))) v'
        revert hi
        rcases hres : Kernel.resolve n (((l, ds, S) :: qs).map (·.2.2)).reverse v'
          with _ | (r' | ⟨ctx'', v''⟩)
        · simp only [hres]; exact fun _ => trivial
        · simp only [hres]; intro h; rw [hr, he]; exact h
        · simp only [hres]
          rintro ⟨qs', hq', hc', he'⟩
          exact ⟨qs', hq'.trans hq, hc', by rw [hr, he, he']⟩
    | _ => simp only [Kernel.resolve]; exact ⟨ps, List.prefix_refl ps, hpre, rfl⟩

/-- **An operand's key along a path**, to compare two operands of the path: `.inl r` for a
register of the path's start, and `.inr (n, v)` for operand `v` of the block with `n` blocks
before it (`Kernel.resolve`). -/
def Kernel.keyOf (fuel : Nat) (ctx : List Summary) (v : SVal) : Option (Nat ⊕ (Nat × SVal)) :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => some (.inl r)
  | some (.inr (ctx', v')) => some (.inr (ctx'.length, v'))
  | none => none

/-- **The parameter of a register of the path's start**: the position in `fn.params` of the
parameter named `r`. -/
def Kernel.paramOf (fn : Func) (r : Nat) : Option Nat :=
  fn.params.findIdx? (·.name == some r)

/-- **A load inside a `byval` copy**: whether a load of type `t` at alignment `al` with the
metadata `md`, through parameter `q` itself (offset 0 of its copy) as a pointer of address space
`sp`, stays inside the copy and is aligned there, and is no undefined behavior on the bytes the
copy holds: `sp` is 0 (the copy's space, `launchArgs`), the load has no `!noundef` (the one
attachment the semantics makes undefined behavior on a loaded value that is not defined,
`exec`; a copy's bytes are the caller's argument's encoding, which may hold `poison`, and
`!invariant.load` only marks the access in the trace), `q` is a buffer parameter
(`Param.buffer`) whose `byval` type `T` (`Param.byval?`) is `t` itself (the load reads the
whole copy, `l.stored T ≤ l.size T` bytes by `Layout.stored_le_size`, at the type the start
encoded it at: a load of a part of it at another type may read a pointer's bytes as an integer,
which `Layout.decode` refuses, and a load of an aggregate past the copy has store size 0), and
the load has an alignment `a` that divides `T`'s (`launchArgs` places the copy at `T`'s
alignment), and `T` is a struct (`Kernel.copyLoad_struct`: a copy's load is never a float's or
an integer's, so a float load is a buffer's). -/
def Kernel.copyLoad (l : Layout) (q : Param) (t : Ty) (sp : Nat) (al : Option Nat)
    (md : List (String × Nat)) : Bool :=
  sp == 0 && !md.any (·.1 == "noundef") && q.buffer && match q.byval?, al with
    | some T, some a => decide (t = T) && l.align T % a == 0 && (T matches .struct _)
    | _, _ => false

/-- **Whether a load is of a `byval` copy in the path's first block**, for program `P`, kernel
`fn`, fuel and the block heading `ctx`: the block is the path's first (`ctx` of one summary: the
load reads the thread's entry memory, where the start left the copy), the pointer `p` resolves
to the register `r` of a parameter `q` (`Kernel.paramOf`), and statement `pc` of block `lbl` of
`fn` is a load that `Kernel.copyLoad` accepts for `q` at an alignment that divides the generic
pointers' range (`Kernel.copyLoad_start`'s premises; `Kernel.bufParam` asks the same of a
buffer's copy). -/
def Kernel.copyAt (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (lbl pc : Nat)
    (p : SVal) : Bool :=
  match Kernel.resolve fuel ctx p, fn.stmtAt lbl pc with
  | some (.inl r), some ⟨_, .load _ t (.mk (.ptr sp) _) al, md⟩ =>
    ctx.length == 1 && 2 ^ (P.layout.ptr 0).1 % P.layout.alignOf al t == 0 &&
      (Kernel.paramOf fn r).any fun i =>
        fn.params[i]?.any fun q => Kernel.copyLoad P.layout q t sp al md
  | _, _ => false

/-- **The parameter whose argument names a buffer**, for layout `l` and a base operand `v` of the
block heading `ctx`: the parameter `i` when `v` is the first element (`extractvalue … 0`) of a
`load` through the copy of the buffer parameter `i` (`Param.buffer`: `byval` of a struct whose
first field is a pointer, as Mojo passes a `LayoutTensor`) in the path's first block (`ctx` of one
summary: the load reads the thread's entry memory, where the start left the copy), a load
`Kernel.copyLoad` accepts at an alignment that divides the generic pointers' range (so it reads
the start's encoding of the argument, `Kernel.copyLoad_start`), or `v` is the pointer parameter
`i` itself (`Param.pointer`); `none` otherwise. Both are what `Kernel.argBlock` reads. -/
def Kernel.bufParam (l : Layout) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option Nat :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => (Kernel.paramOf fn r).filter (fun i => fn.params[i]?.any Param.pointer)
  | some (.inr _) => match Kernel.nodeOf fuel ctx v with
    | some (ctx₁, .extract [0] a) => match Kernel.nodeOf fuel ctx₁ a with
      | some (ctx₂, .load lbl pc p) => match Kernel.resolve fuel ctx₂ p, fn.stmtAt lbl pc with
        | some (.inl r), some ⟨_, .load _ t (.mk (.ptr sp) _) al, md⟩ =>
          if ctx₂.length = 1 ∧ 2 ^ (l.ptr 0).1 % l.alignOf al t = 0 then
            (Kernel.paramOf fn r).filter fun i =>
              fn.params[i]?.any fun q => q.buffer && Kernel.copyLoad l q t sp al md
          else none
        | _, _ => none
      | _ => none
    | _ => none
  | none => none

/-- **What `Kernel.bufParam` reads**, for every layout `l`, function, fuel, context and operand
`v` it takes to parameter `i`: either `v` resolves to the register `r` of the pointer parameter
`i` (`Kernel.paramOf`, `Param.pointer`), or `v` is the node `extractvalue … 0` of the node
`load lbl pc p` of the block heading `ctx₂`, one summary (the path's first block), `p` resolving
there to the register `r` of the buffer parameter `i` (`Param.buffer`), and the load's statement
is a load that `Kernel.copyLoad` accepts for parameter `i` at an alignment that divides
`2 ^ (l.ptr 0).1`. -/
theorem Kernel.bufParam_some {l : Layout} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {v : SVal} {i : Nat} (h : Kernel.bufParam l fn fuel ctx v = some i) :
    (∃ r, Kernel.resolve fuel ctx v = some (.inl r) ∧ Kernel.paramOf fn r = some i ∧
      fn.params[i]?.any Param.pointer = true) ∨
    ∃ ctx₁ a ctx₂ lbl pc p r, Kernel.nodeOf fuel ctx v = some (ctx₁, .extract [0] a) ∧
      Kernel.nodeOf fuel ctx₁ a = some (ctx₂, .load lbl pc p) ∧
      Kernel.resolve fuel ctx₂ p = some (.inl r) ∧ Kernel.paramOf fn r = some i ∧
      fn.params[i]?.any Param.buffer = true ∧ ctx₂.length = 1 ∧
      ∃ q d vol t sp o al md, fn.params[i]? = some q ∧
        fn.stmtAt lbl pc = some ⟨d, .load vol t ⟨.ptr sp, o⟩ al, md⟩ ∧
        Kernel.copyLoad l q t sp al md = true ∧ 2 ^ (l.ptr 0).1 % l.alignOf al t = 0 := by
  unfold Kernel.bufParam at h
  split at h
  · rename_i r hr
    rw [Option.filter_eq_some_iff] at h
    exact .inl ⟨r, hr, h.1, h.2⟩
  · split at h
    · rename_i ctx₁ a hn
      split at h
      · rename_i ctx₂ lbl pc p hl
        split at h
        next r d vol t sp o al md hr hst =>
          split_ifs at h with hc
          rw [Option.filter_eq_some_iff] at h
          obtain ⟨hi, hq⟩ := h
          cases hp : fn.params[i]? with
          | none => rw [hp] at hq; cases hq
          | some q =>
            simp only [hp, Option.any_some, Bool.and_eq_true] at hq
            exact .inr ⟨ctx₁, a, ctx₂, lbl, pc, p, r, hn, hl, hr, hi, by simpa using hq.1,
              hc.1, q, d, vol, t, sp, o, al, md, rfl, hst, hq.2, hc.2⟩
        · cases h
      · cases h
    · cases h
  · cases h

-- The deleted `Kernel.stmtAt fn lbl pc` had this body: it is `fn.stmtAt lbl pc`.
example (fn : Func) (lbl pc : Nat) :
    fn.stmtAt lbl pc = (fn.blocks.find? (·.label == lbl)).bind (·.stmts[pc]?) := rfl

/-- **Whether an operand is a special register of the `x` dimension along a path**: operand `v`
of the block heading `ctx` is the node of a call (`SNode.call`, `Kernel.nodeOf`), with no
argument, of a function that `P.intrinsics` names the special register `r` at `x`
(`Intrinsic.sreg r .x`) and that the module declares returning `i32` with return attributes
that keep every word the register takes on a valid launch (`keepsWord 32 r.lo (r.hi .x)`:
`noundef`, or a `range` containing `[r.lo, r.hi .x)`). A declaration with a narrower `range`
makes the call's result `poison`, and with `noundef` undefined behavior, at some valid launch. -/
def Kernel.isSreg (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal)
    (r : SReg) : Bool :=
  match Kernel.nodeOf fuel ctx v with
  | some (_, .call lbl pc) => match fn.stmtAt lbl pc with
    | some ⟨_, .call _ _ (.fn g) [], _⟩ =>
      match P.intrinsics.lookup g, P.module.funcs.find? (·.name == g) with
      | some (.sreg r' .x), some d => decide (r' = r) && decide (d.ret = Ty.int 32) &&
        d.retAttrs.all (keepsWord 32 r.lo (r.hi .x))
      | _, _ => false
    | _ => false
  | _ => false

/-- **A special register's node evaluates to the register's word**, for every program `P`,
kernel `fn`, fuel, path context `ctx`, operand `v` and register `r` that `Kernel.isSreg`
accepts: the operand's node is a call `SNode.call lbl pc`, and at every valid launch `L`,
thread number `n`, valuation whose program is `P`, function `fn` and environment `L.env n`, and
node values `vs`, the node evaluates to the `i32` word of register `r` at `x` of thread `n`: the
declaration's return attributes keep it (`SNode.eval_sreg_at`, `Launch.sreg_bound`). -/
theorem Kernel.isSreg_eval {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {v : SVal} {r : SReg} (h : Kernel.isSreg P fn fuel ctx v r = true) :
    ∃ c lbl pc, Kernel.nodeOf fuel ctx v = some (c, .call lbl pc) ∧
      ∀ {L : Launch} {n : Nat} {V : Valuation} (vs : List (Except Fault Val)), L.Valid →
        V.ctx.prog = P → V.fn = fn → V.ctx.env = L.env n →
        (SNode.call lbl pc).eval V vs = .ok (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg r .x))) := by
  unfold Kernel.isSreg at h
  split at h
  · rename_i c lbl pc hn
    refine ⟨c, lbl, pc, hn, fun {L n V} vs hL hP hF hE => ?_⟩
    split at h
    · rename_i g _ hs
      split at h
      · rename_i r' d hl hf
        simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at h
        obtain ⟨⟨hrr, hr⟩, hA⟩ := h
        rw [hrr] at hl
        exact SNode.eval_sreg_at hF hP hs hf hl hr hA (by cases r <;> decide) hE
          (Launch.sreg_bound hL n r .x)
      · exact absurd h Bool.false_ne_true
    · exact absurd h Bool.false_ne_true
  · exact absurd h Bool.false_ne_true

/-- **Whether a statement's result is `ctaid.x`**: some statement of `fn` with result `a` calls
`llvm.nvvm.read.ptx.sreg.ctaid.x` with no arguments. -/
def Kernel.ctaidCall (fn : Func) (a : Nat) : Bool :=
  fn.blocks.toList.any fun b => b.stmts.toList.any fun s => match s.res, s.inst with
    | some r, .call _ _ (.fn g) [] => r == a && g == "llvm.nvvm.read.ptx.sreg.ctaid.x"
    | _, _ => false

/-- **Whether a statement's result is the `zext` of `ctaid.x`**: some statement of `fn` with
result `a` is a `zext` of the result of a statement calling `ctaid.x` (`Kernel.ctaidCall`). -/
def Kernel.ctaidZext (fn : Func) (a : Nat) : Bool :=
  fn.blocks.toList.any fun b => b.stmts.toList.any fun s => match s.res, s.inst with
    | some r, .cast .zext (.mk _ (.loc a')) _ => r == a && Kernel.ctaidCall fn a'
    | _, _ => false

/-- **A kernel's literal stride**: `some C` when the first statement of `fn` that multiplies
`ctaid.x` or its `zext` (`Kernel.ctaidCall`, `Kernel.ctaidZext`) by a literal multiplies it by
the positive `C`, at any width; `none` when no statement multiplies either by a literal. A
kernel with a literal stride has the global index `ctaid.x * C + tid.x` (`Kernel.isGidx`,
`Kernel.isGidx32`) and not `ctaid.x * ntid.x + tid.x`, and its launch test asks `block.x ≤ C`
(`Kernel.idxTest`), so that thread `n`'s index, its cell `Kernel.cellOf`, is no other thread's. -/
def Kernel.fnStride (fn : Func) : Option Nat :=
  fn.blocks.toList.findSome? fun b => b.stmts.toList.findSome? fun s => match s.inst with
    | .bin .mul _ _ (.loc a) (.int c) =>
      if Kernel.ctaidCall fn a || Kernel.ctaidZext fn a then
        if 0 < c then some c.toNat else none
      else none
    | _ => none

/-- **A thread's cell**: the index `ctaid.x * C + tid.x` of thread `n` of the one-dimensional
launch `L`, `n / block.x * C + n % block.x`, at the kernel's literal stride `C`
(`Kernel.fnStride`), and at `C = block.x` (`ntid.x`) for a kernel with none, where it is `n`
(`Kernel.cellOf_none`). Distinct threads have distinct cells when `block.x ≤ C`
(`Kernel.cellOf_injective`), which the launch test asks (`Kernel.idxTest`). -/
def Kernel.cellOf (fn : Func) (L : Launch) (n : Nat) : Nat :=
  n / L.block .x * (Kernel.fnStride fn).getD (L.block .x) + n % L.block .x

/-- **A kernel without a literal stride has each thread's number as its cell**, for every kernel
`fn` with `Kernel.fnStride fn = none` and launch `L`: `Kernel.cellOf fn L` is the identity
(`Nat.div_add_mod'`). -/
theorem Kernel.cellOf_none {fn : Func} (L : Launch) (h : Kernel.fnStride fn = none) :
    Kernel.cellOf fn L = id := by
  funext n
  simp only [Kernel.cellOf, h, Option.getD_none, id]
  exact Nat.div_add_mod' n _

/-- **Distinct threads have distinct cells**, for every kernel `fn` and launch `L` whose block's
side `block.x` is at most the kernel's literal stride `C` if it has one (`h`): the race-freedom
argument of a literal stride. Thread `n`'s cell `n / block.x * C + n % block.x` has remainder
`n % block.x` and quotient `n / block.x` by `C`, as `n % block.x < block.x ≤ C`, and the two give
`n` back (`Nat.div_add_mod`); at a block side 0 the cell is `n`; without a literal stride it is
`n` (`Kernel.cellOf_none`). -/
theorem Kernel.cellOf_injective {fn : Func} {L : Launch}
    (h : ∀ C, Kernel.fnStride fn = some C → L.block .x ≤ C) :
    Function.Injective (Kernel.cellOf fn L) := by
  cases hs : Kernel.fnStride fn with
  | none => rw [Kernel.cellOf_none L hs]; exact Function.injective_id
  | some C =>
    intro a b hab
    simp only [Kernel.cellOf, hs, Option.getD_some] at hab
    rcases Nat.eq_zero_or_pos (L.block .x) with hB | hB
    · simpa only [hB, Nat.div_zero, Nat.mod_zero, Nat.zero_mul, Nat.zero_add] using hab
    have hBC := h C hs
    have hm : ∀ x, (x / L.block .x * C + x % L.block .x) % C = x % L.block .x ∧
        (x / L.block .x * C + x % L.block .x) / C = x / L.block .x := fun x => by
      have hx : x % L.block .x < C := lt_of_lt_of_le (Nat.mod_lt _ hB) hBC
      rw [Nat.add_comm, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt hx,
        Nat.add_mul_div_right _ _ (by omega), Nat.div_eq_of_lt hx, Nat.zero_add]
      exact ⟨rfl, rfl⟩
    have h1 := congrArg (· % C) hab
    have h2 := congrArg (· / C) hab
    simp only [(hm a).1, (hm b).1] at h1
    simp only [(hm a).2, (hm b).2] at h2
    rw [← Nat.div_add_mod a (L.block .x), ← Nat.div_add_mod b (L.block .x), h1, h2]

/-- **Whether an operand is the kernel's literal stride at a width**: the kernel has a literal
stride `C` (`Kernel.fnStride`) and `s` is the constant `C` at width `w`. -/
def Kernel.strideLit (fn : Func) (w : Nat) (s : SVal) : Bool :=
  match Kernel.fnStride fn with
  | some C => s == .int w (C : Int)
  | none => false

/-- **Whether an operand is the one-dimensional global index along a path**: operand `v` of the
block heading `ctx` is the 64-bit `add` of the 64-bit `mul` of the `zext` of `ctaid.x` by the
stride, and the `zext` of `tid.x` (`Kernel.isSreg`), each to 64 bits, with every flag: the IR of
`block_idx.x * block_dim.x + thread_idx.x`, in that order of operands (`Launch.index_ops`), the
stride the `sext` of `ntid.x` to 64 bits in a kernel without a literal stride, or the kernel's
literal stride `C` (`Kernel.fnStride`, `Kernel.strideLit`), the IR of
`block_idx.x * C + thread_idx.x`. -/
def Kernel.isGidx (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) : Bool :=
  match Kernel.nodeOf fuel ctx v with
  | some (c₁, .bin .add _ 64 p t) =>
    (match Kernel.nodeOf fuel c₁ p with
      | some (c₂, .bin .mul _ 64 b n) =>
        (match Kernel.nodeOf fuel c₂ b with
          | some (c₃, .cast .zext 64 b') => Kernel.isSreg P fn fuel c₃ b' .ctaid
          | _ => false) &&
        (Kernel.strideLit fn 64 n || Kernel.fnStride fn == none &&
          match Kernel.nodeOf fuel c₂ n with
          | some (c₄, .cast .sext 64 n') => Kernel.isSreg P fn fuel c₄ n' .ntid
          | _ => false)
      | _ => false) &&
    (match Kernel.nodeOf fuel c₁ t with
      | some (c₅, .cast .zext 64 t') => Kernel.isSreg P fn fuel c₅ t' .tid
      | _ => false)
  | _ => false

/-- **Whether a kernel multiplies `ctaid.x` in 32 bits**: some statement of `fn` is a 32-bit
`mul` whose first operand is the result of a statement of `fn` calling
`llvm.nvvm.read.ptx.sreg.ctaid.x` with no arguments (`Kernel.ctaidCall`). Only such a kernel has
a global index computed in 32 bits (`Kernel.isGidx32`), and its launch test bounds its thread
count (`Kernel.idxTest`). -/
def Kernel.fn32 (fn : Func) : Bool :=
  fn.blocks.toList.any fun b => b.stmts.toList.any fun s => match s.inst with
    | .bin .mul _ (.int w) (.loc a) _ => w == 32 && Kernel.ctaidCall fn a
    | _ => false

/-- **Whether an operand is the one-dimensional global index computed in 32 bits**: the kernel
multiplies `ctaid.x` in 32 bits (`Kernel.fn32`), and operand `v` of the block heading `ctx` is
the 32-bit `add` of the 32-bit `mul` of `ctaid.x` by the stride, and `tid.x` (`Kernel.isSreg`),
with every flag: the IR of `block_idx.x * block_dim.x + thread_idx.x` on `UInt32`s, the stride
`ntid.x` in a kernel without a literal stride or the kernel's literal stride
(`Kernel.strideLit`). At a launch of `Kernel.idxTest` it is each thread's cell
(`Kernel.cellOf`) below `2 ^ 31`. -/
def Kernel.isGidx32 (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Bool :=
  Kernel.fn32 fn && match Kernel.nodeOf fuel ctx v with
  | some (c₁, .bin .add _ 32 p t) =>
    (match Kernel.nodeOf fuel c₁ p with
      | some (c₂, .bin .mul _ 32 b n) =>
        Kernel.isSreg P fn fuel c₂ b .ctaid && (Kernel.strideLit fn 32 n ||
          Kernel.fnStride fn == none && Kernel.isSreg P fn fuel c₂ n .ntid)
      | _ => false) && Kernel.isSreg P fn fuel c₁ t .tid
  | _ => false

/-- **Whether an operand is the one-dimensional global index, in 64 or in 32 bits**
(`Kernel.isGidx`, `Kernel.isGidx32`). -/
def Kernel.isGidxAny (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Bool :=
  Kernel.isGidx P fn fuel ctx v || Kernel.isGidx32 P fn fuel ctx v

/-- **A launch's index test**, for every kernel `fn`: a kernel with a literal stride `C`
(`Kernel.fnStride`) is launched with `block.x ≤ C`, so that distinct threads have distinct cells
(`Kernel.cellOf_injective`), and `grid.x * C < 2 ^ 31`, so that every cell is below `2 ^ 31`; a
kernel without one that multiplies `ctaid.x` in 32 bits (`Kernel.fn32`) is launched with at most
`2 ^ 31` threads along `x`, so that its 32-bit global index (`Kernel.isGidx32`) is each thread's
number, below the sign bit of 32 bits; every launch of any other kernel passes. -/
def Kernel.idxTest (fn : Func) (L : Launch) : Bool :=
  match Kernel.fnStride fn with
  | some C => decide (L.block .x ≤ C) && decide (L.grid .x * C < 2 ^ 31)
  | none => !Kernel.fn32 fn || decide (L.grid .x * L.block .x ≤ 2 ^ 31)

/-- **An index's key with a sign extension of its truncation or a zero extension left out**, and
the truncation's width, for an index that is the one-dimensional global index: the key
(`Kernel.keyOf`) of `x` and `some t` when the index `v` is the `sext` to 64 bits of `trunc x`
with the truncation to `t` bits and `x` the 64-bit global index (`Kernel.isGidx`), the key of
`a` and `none` when `v` is the `zext` to 64 bits of `a` and `a` the 32-bit global index
(`Kernel.isGidx32`; a guard compares `a`, the address takes `v`), the key of `v` and `none` when
`v` is the 64-bit global index itself, and `none` otherwise (an index the global index does not
give, which may be negative). -/
def Kernel.indexKey (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option ((Nat ⊕ (Nat × SVal)) × Option Nat) :=
  let self := if Kernel.isGidx P fn fuel ctx v then (Kernel.keyOf fuel ctx v).map (·, none)
    else none
  match Kernel.nodeOf fuel ctx v with
  | some (ctx₁, .cast .sext 64 a) => match Kernel.nodeOf fuel ctx₁ a with
    | some (ctx₂, .cast .trunc t x) =>
      if Kernel.isGidx P fn fuel ctx₂ x then (Kernel.keyOf fuel ctx₂ x).map (·, some t) else none
    | _ => self
  | some (ctx₁, .cast .zext 64 a) =>
    if Kernel.isGidx32 P fn fuel ctx₁ a then (Kernel.keyOf fuel ctx₁ a).map (·, none) else self
  | _ => self

/-- **Whether a comparison taken at a value says its first operand is below its second, signed**:
`icmp slt` taken as true, or `icmp sge` taken as false. -/
def Kernel.ltPol : ICmp → Bool → Bool
  | .slt, true | .sge, false => true
  | _, _ => false

/-- **A comparison `Kernel.ltPol` reads holds signed**, for every predicate `p`, value `pol` and
words `a`, `b` of a width `w`: if `Kernel.ltPol p pol` and `icmp p a b` is `pol`, then `a` is
below `b` signed. -/
theorem Kernel.ltPol_slt {p : ICmp} {pol : Bool} {w : Nat} {a b : BitVec w}
    (hp : Kernel.ltPol p pol = true) (h : p.holds a b = pol) : a.slt b = true := by
  cases p <;> cases pol <;> simp only [Kernel.ltPol, Bool.false_eq_true] at hp
  · simp only [ICmp.holds] at h
    rw [← Bool.not_eq_true, BitVec.sle_iff_toInt_le] at h
    rw [BitVec.slt_iff_toInt_lt]
    omega
  · exact h

/-- **Whether a comparison taken at a value says its first operand is below its second,
unsigned**: `icmp ult` taken as true, or `icmp uge` taken as false. -/
def Kernel.ultPol : ICmp → Bool → Bool
  | .ult, true | .uge, false => true
  | _, _ => false

/-- **A comparison `Kernel.ultPol` reads holds unsigned**, for every predicate `p`, value `pol`
and words `a`, `b` of a width `w`: if `Kernel.ultPol p pol` and `icmp p a b` is `pol`, then `a`
is below `b` unsigned. -/
theorem Kernel.ultPol_ult {p : ICmp} {pol : Bool} {w : Nat} {a b : BitVec w}
    (hp : Kernel.ultPol p pol = true) (h : p.holds a b = pol) : a.ult b = true := by
  cases p <;> cases pol <;> simp only [Kernel.ultPol, Bool.false_eq_true] at hp
  · simp only [ICmp.holds] at h
    rw [← Bool.not_eq_true, BitVec.ule_iff_toNat_le] at h
    rw [BitVec.ult_iff_toNat_lt]
    omega
  · exact h

/-- **A comparison with the word of a number below the sign bit, read signed or unsigned**: for
every predicate `p` and value `pol` that `Kernel.ltPol` or `Kernel.ultPol` reads as below, width
`W`, number `m` below `2 ^ (W - 1)`, word `b` of `W` bits and number `c` at least `b`'s unsigned
value: if `icmp p` of `m`'s word and `b` is `pol`, then `m` is below `c`. Read signed, `m`'s word
is `m` and `b`'s signed value is at most its unsigned one; read unsigned, `m`'s word is `m`. -/
theorem Kernel.cmp_lt {p : ICmp} {pol : Bool} {W m c : Nat} {b : BitVec W}
    (hp : Kernel.ltPol p pol = true ∨ Kernel.ultPol p pol = true) (hm : m < 2 ^ (W - 1))
    (hb : b.toNat ≤ c) (h : p.holds (BitVec.ofNat W m) b = pol) : m < c := by
  have h2 : 2 * m < 2 ^ W := by
    cases W with
    | zero => simp only [Nat.zero_sub, pow_zero, Nat.lt_one_iff] at hm; subst hm; simp
    | succ W => rw [Nat.add_sub_cancel] at hm; rw [Nat.pow_succ]; omega
  have ha : (BitVec.ofNat W m).toNat = m := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  rcases hp with hp | hp
  · have hs := Kernel.ltPol_slt hp h
    rw [BitVec.slt_iff_toInt_lt] at hs
    have h1 : (BitVec.ofNat W m).toInt = m := by
      rw [BitVec.toInt_eq_toNat_cond, ha]
      simp only [h2, ↓reduceIte]
    have h3 : b.toInt ≤ b.toNat := by
      rw [BitVec.toInt_eq_toNat_cond]
      split <;> omega
    omega
  · have hu := Kernel.ultPol_ult hp h
    rw [BitVec.ult_iff_toNat_lt, ha] at hu
    omega

/-- **A comparison with a product of two counts, read signed or unsigned**: for every predicate
`p` and value `pol` that `Kernel.ltPol` or `Kernel.ultPol` reads as below, width `W`, number `m`
below `2 ^ (W - 1)`, numbers `a < A` and `b < B` with `A * B ≤ 2 ^ (W - 1)` and flags `fl`: the
`mul` of `a`'s and `b`'s words of `W` bits is the word of `a * b` (it does not wrap, and no flag
makes it poison), and if `icmp p` of `m`'s word and that word is `pol`, then `m` is below
`a * b`. With bounds the scalars of a footprint give its factors (`Kernel.FootScalar.bound`, as
`2 ^ 31` for words of 32 bits extended to 64), a count that is a product of word parameters
bounds an index; applied twice, at `A * B` for `A`, it bounds an index by a product of three. -/
theorem Kernel.cmp_lt_mul {p : ICmp} {pol : Bool} {W m a b A B : Nat} (fl : IntFlags)
    (hp : Kernel.ltPol p pol = true ∨ Kernel.ultPol p pol = true) (hm : m < 2 ^ (W - 1))
    (ha : a < A) (hb : b < B) (hAB : A * B ≤ 2 ^ (W - 1)) :
    intBin W .mul fl (.bits W (BitVec.ofNat W a)) (.bits W (BitVec.ofNat W b)) =
        .ok (.bits W (BitVec.ofNat W (a * b))) ∧
      (p.holds (BitVec.ofNat W m) (BitVec.ofNat W (a * b)) = pol → m < a * b) := by
  have two : ∀ x, x < 2 ^ (W - 1) → 2 * x < 2 ^ W := fun x hx => by
    cases W with
    | zero => simp only [Nat.zero_sub, pow_zero, Nat.lt_one_iff] at hx; subst hx; simp
    | succ W => rw [Nat.add_sub_cancel] at hx; rw [Nat.pow_succ]; omega
  have hA : A ≤ A * B := Nat.le_mul_of_pos_right A (by omega)
  have hB : B ≤ A * B := Nat.le_mul_of_pos_left B (by omega)
  have hab : a * b < A * B :=
    Nat.lt_of_le_of_lt (Nat.mul_le_mul_left a hb.le) (Nat.mul_lt_mul_of_pos_right ha (by omega))
  refine ⟨intBin_mul_ofNat fl (two a (by omega)) (two b (by omega)) (two (a * b) (by omega)),
    fun h => Kernel.cmp_lt hp hm ?_ h⟩
  rw [BitVec.toNat_ofNat]
  exact Nat.mod_le _ _

/-- **The word parameter an operand is**: for an operand `v` of the block heading `ctx`, the
parameter `q` and its width `w` when `v` resolves to a register no block of the path sets
(`Kernel.resolve`) that names `fn`'s parameter `q` (`Kernel.paramOf`) of type `i<w>`; `none`
otherwise. -/
def Kernel.paramWord (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option (Nat × Nat) :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => (Kernel.paramOf fn r).bind fun q => match fn.params[q]? with
    | some ⟨.int w, _, _⟩ => some (q, w)
    | _ => none
  | _ => none

/-- **The word parameter a count operand names, at a comparison's width**: for an operand `b` of
the block heading `ctx` compared at width `w₀`, the parameter `q` and its width `w` when `b` is
the `sext` or `zext` to `w₀` bits of the word parameter `q` of width `w` (`Kernel.paramWord`),
or that parameter itself with `w = w₀`; `none` otherwise. -/
def Kernel.countParam (fn : Func) (fuel : Nat) (w₀ : Nat) (ctx : List Summary) (b : SVal) :
    Option (Nat × Nat) :=
  match Kernel.nodeOf fuel ctx b with
  | some (ctx₂, .cast op w₁ n) =>
    if (op = .sext ∨ op = .zext) ∧ w₁ = w₀ then Kernel.paramWord fn fuel ctx₂ n else none
  | _ => (Kernel.paramWord fn fuel ctx b).filter fun qw => qw.2 = w₀

/-- **The count a guard bounds an index by**: for a condition `c` of the block heading `ctx` that
the path takes at the value `pol`, the parameter `q` and its width `w` when `c` is `icmp p w₀ x b`
with `p` and `pol` saying `x` is below `b` signed (`Kernel.ltPol`: `slt` taken as true, `sge` as
false) or unsigned (`Kernel.ultPol`: `ult` taken as true, `uge` as false), `x`'s key `k` and `b`
the word parameter `q` of width `w` at the comparison's width `w₀`, or its `sext` or `zext` to
`w₀` bits (`Kernel.countParam`; `x < n` for the count `n`); `none` otherwise. -/
def Kernel.guardCount (fn : Func) (fuel : Nat) (k : Nat ⊕ (Nat × SVal))
    (g : List Summary × SVal × Bool) : Option (Nat × Nat) :=
  match Kernel.nodeOf fuel g.1 g.2.1 with
  | some (ctx₁, .icmp p w₀ x b) =>
    if (Kernel.ltPol p g.2.2 || Kernel.ultPol p g.2.2) = true ∧
        Kernel.keyOf fuel ctx₁ x = some k then
      Kernel.countParam fn fuel w₀ ctx₁ b
    else none
  | _ => none

/-- **The bound of a guard's count**, for the count's width `w` and the width of its index's
truncation (`none` when it has none): below `2 ^ (w - 1)`, so that the count compared signed is
its unsigned value, and for a truncation to `t` bits also at most `2 ^ (t - 1)`, so that every
index below the count, at most `2 ^ (t - 1) - 1`, is given back by the truncation and its sign
extension (`Kernel.countBound_lt`, `Kernel.Foot.index_in`). -/
def Kernel.countBound (w : Nat) : Option Nat → Nat
  | some t => min (2 ^ (w - 1)) (2 ^ (t - 1) + 1)
  | none => 2 ^ (w - 1)

/-- **A count below its bound**, for every widths `w`, truncation width `tw` and count `c` below
`Kernel.countBound w tw`: `c < 2 ^ (w - 1)`, and `c ≤ 2 ^ (t - 1)` for a truncation to `t` bits
(the non-strict premise of `Kernel.Foot.index_in`). -/
theorem Kernel.countBound_lt {w c : Nat} {tw : Option Nat} (h : c < Kernel.countBound w tw) :
    c < 2 ^ (w - 1) ∧ ∀ t, tw = some t → c ≤ 2 ^ (t - 1) := by
  cases tw with
  | none => exact ⟨h, fun _ ht => by cases ht⟩
  | some t =>
    simp only [Kernel.countBound, Nat.lt_min] at h
    exact ⟨h.1, fun t' ht => by cases ht; omega⟩

-- The bound before was `2 ^ (w' - 1)`, `w'` the smaller of `w` and the truncation's width; the
-- bound now admits every count it did.
example {w c : Nat} {tw : Option Nat} (h : c < 2 ^ ((tw.map (min w)).getD w - 1)) :
    c < Kernel.countBound w tw := by
  cases tw with
  | none => exact h
  | some t =>
    simp only [Option.map_some, Option.getD_some] at h
    simp only [Kernel.countBound, Nat.lt_min]
    exact ⟨lt_of_lt_of_le h (Nat.pow_le_pow_right (by omega) (by omega)),
      Nat.lt_succ_of_le (le_of_lt (lt_of_lt_of_le h (Nat.pow_le_pow_right (by omega)
        (by omega))))⟩

/-- **The literal a guard bounds an index by**, for every fuel, truncation width `tw`, key `k`
and condition `c` of the block heading `ctx` that the path takes: the number `i` when
`c` is `icmp p x (i<w> i)` taken at a value `Kernel.ltPol` reads as `x` below the literal signed
(`slt` taken as true, `sge` as false) or `Kernel.ultPol` reads as below it unsigned (`ult` taken
as true, `uge` as false), with `x`'s key `k`, the literal `i` at every width `w` with `0 ≤ i` and
`i < Kernel.countBound w tw` (below `2 ^ (w - 1)`, so the literal compared signed or unsigned is
`i` itself, neither negative nor wrapped; and at most `2 ^ (t - 1)` for a truncation to `t` bits,
so every index below it is given back by the truncation and its sign extension); `none`
otherwise. -/
def Kernel.guardConst (fuel : Nat) (tw : Option Nat) (k : Nat ⊕ (Nat × SVal))
    (g : List Summary × SVal × Bool) : Option Nat :=
  match Kernel.nodeOf fuel g.1 g.2.1 with
  | some (ctx₁, .icmp p _ x (.int w i)) =>
    if (Kernel.ltPol p g.2.2 || Kernel.ultPol p g.2.2) = true ∧
      Kernel.keyOf fuel ctx₁ x = some k ∧ 0 ≤ i ∧ i.toNat < Kernel.countBound w tw then
      some i.toNat
    else none
  | _ => none

/-- **The count a guard bounds an index by, as an extent term, and its scalar**, for every
kernel `fn`, fuel, truncation width `tw`, key `k` and condition `g`: the word parameter `q` of
width `w` that `Kernel.guardCount` reads (`x < q` signed or unsigned, at the comparison's width:
`q` itself, its `sext` or its `zext`), as `.word q` with the scalar `q` of width `w` below
`Kernel.countBound w tw`; else the literal `c` that `Kernel.guardConst` reads (`x < c` signed or
unsigned, `0 ≤ c < Kernel.countBound w tw` at the literal's width `w`), as `.const c` with no
scalar; `none` otherwise. -/
def Kernel.guardBound (fn : Func) (fuel : Nat) (tw : Option Nat) (k : Nat ⊕ (Nat × SVal))
    (g : List Summary × SVal × Bool) : Option (Kernel.Extent × Option Kernel.FootScalar) :=
  match Kernel.guardCount fn fuel k g with
  | some (q, w) => some (.word q, some ⟨q, w, Kernel.countBound w tw⟩)
  | none => (Kernel.guardConst fuel tw k g).map fun c => (.const c, none)

/-- **A guard's count is a word parameter's or a literal's**, for every kernel `fn`, fuel,
truncation width `tw`, key `k` and condition `g` whose count `Kernel.guardBound` reads as `cnt`
with scalar `s`: either `Kernel.guardCount` reads the word parameter `q` of width `w`, `cnt` is
`.word q` and `s` is the scalar `q` of width `w` below `Kernel.countBound w tw`; or
`Kernel.guardCount` reads none, `Kernel.guardConst` reads the literal `c`, `cnt` is `.const c`
and there is no scalar. -/
theorem Kernel.guardBound_some {fn : Func} {fuel : Nat} {tw : Option Nat}
    {k : Nat ⊕ (Nat × SVal)} {g : List Summary × SVal × Bool} {cnt : Kernel.Extent}
    {s : Option Kernel.FootScalar} (h : Kernel.guardBound fn fuel tw k g = some (cnt, s)) :
    (∃ q w, Kernel.guardCount fn fuel k g = some (q, w) ∧ cnt = .word q ∧
      s = some ⟨q, w, Kernel.countBound w tw⟩) ∨
    (Kernel.guardCount fn fuel k g = none ∧ ∃ c, Kernel.guardConst fuel tw k g = some c ∧
      cnt = .const c ∧ s = none) := by
  unfold Kernel.guardBound at h
  split at h
  · rename_i q w hq
    cases h
    exact .inl ⟨q, w, hq, rfl, rfl⟩
  · rename_i hq
    obtain ⟨c, hc, he⟩ := Option.map_eq_some_iff.1 h
    cases he
    exact .inr ⟨hq, c, hc, rfl, rfl⟩

/-- **An element type whose data bytes decode to a defined value**: an integer of a width that is
a multiple of 8 (so every number its bytes hold fits it: no padding bit, which `Layout.scalarOf`
makes `poison`) or a float. -/
def Kernel.dataElt : Ty → Bool
  | .int w => w % 8 == 0
  | .fp _ => true
  | _ => false

/-- **A type every string of data bytes of its width decodes to a defined value of**
(`Kernel.dataTy_decode`): an element type of `Kernel.dataElt` or a vector of one. Not an `i1`
(a data byte 2 decodes to `poison`), a pointer (data bytes are not a pointer's but zeros) or an
aggregate. -/
def Kernel.dataTy : Ty → Bool
  | .vec _ t => Kernel.dataElt t
  | t => Kernel.dataElt t

/-- **Data bytes hold a number of their width**, for every list of bytes of data: `ofLeBytes`
gives a number below `2 ^ (8 * n)`, `n` the list's length. -/
theorem Kernel.ofLeBytes_data : ∀ {bs : List MemByte}, (∀ b ∈ bs, ∃ x, b = .byte x) →
    ∃ n, ofLeBytes bs = some n ∧ n < 2 ^ (8 * bs.length)
  | [], _ => ⟨0, rfl, by simp⟩
  | b :: bs, h => by
    obtain ⟨x, rfl⟩ := h b List.mem_cons_self
    obtain ⟨n, hn, hlt⟩ := Kernel.ofLeBytes_data (bs := bs) fun b hb =>
      h b (List.mem_cons_of_mem _ hb)
    refine ⟨x.toNat + 256 * n, by simp only [ofLeBytes, hn, Option.map_some], ?_⟩
    have hx : x.toNat < 256 := x.isLt
    have h2 : 256 * (n + 1) ≤ 256 * 2 ^ (8 * bs.length) := Nat.mul_le_mul_left _ hlt
    rw [List.length_cons, Nat.mul_succ, Nat.pow_add]
    generalize 2 ^ (8 * bs.length) = P at h2 ⊢
    have : (2 : Nat) ^ 8 = 256 := rfl
    rw [this]
    omega

/-- **Data bytes are a word of a width they fit**, for every width `w` and list of bytes of data
with `8 * n ≤ w`, `n` its length: `Layout.scalarOf w` gives a word of `w` bits (no `poison`, no
`undef`, the number below `2 ^ w`). -/
theorem Kernel.scalarOf_data {w : Nat} {bs : List MemByte} (h : ∀ b ∈ bs, ∃ x, b = .byte x)
    (hw : 8 * bs.length ≤ w) : ∃ b, Layout.scalarOf w bs = some (.bits w b) := by
  have hp : MemByte.poison ∉ bs := fun hm => by obtain ⟨x, hx⟩ := h _ hm; cases hx
  have hu : MemByte.undef ∉ bs := fun hm => by obtain ⟨x, hx⟩ := h _ hm; cases hx
  obtain ⟨n, hn, hlt⟩ := Kernel.ofLeBytes_data h
  have hw' : n < 2 ^ w := lt_of_lt_of_le hlt (Nat.pow_le_pow_right (by decide) hw)
  exact ⟨BitVec.ofNat w n, by simp [Layout.scalarOf, hp, hu, hn, hw']⟩

/-- **Data bytes decode to a defined element**, for every layout, element type `t` of
`Kernel.dataElt` and list of bytes of data at most `t`'s width (`Layout.stored`): `Layout.decode`
gives a defined value (`Val.defined`). -/
theorem Kernel.dataElt_decode (l : Layout) {t : Ty} (ht : Kernel.dataElt t = true)
    {bs : List MemByte} (h : ∀ b ∈ bs, ∃ x, b = .byte x) (hn : bs.length ≤ l.stored t) :
    ∃ v, l.decode t bs = some v ∧ v.defined = true := by
  cases t with
  | int w =>
    simp only [Kernel.dataElt, beq_iff_eq] at ht
    simp only [Layout.stored, Layout.storeSize, Layout.scalarBits] at hn
    obtain ⟨b, hb⟩ := Kernel.scalarOf_data (w := w) h (by omega)
    exact ⟨_, hb, rfl⟩
  | fp f =>
    have := f.bitWidth_mod
    simp only [Layout.stored, Layout.storeSize, Layout.scalarBits] at hn
    obtain ⟨b, hb⟩ := Kernel.scalarOf_data (w := f.fmt.bitWidth) h (by omega)
    exact ⟨_, hb, rfl⟩
  | _ => simp [Kernel.dataElt] at ht

/-- **Elements that each decode to a defined value decode together to defined values**, for every
decoder `dec`, element width `k` and bytes `bs` on whose every slice of `k` bytes (`Layout.slice`)
`dec` gives a defined value: `Layout.decodeAll` gives `n` values, all defined, at every stride
and offset. -/
theorem Kernel.decodeAll_defined {dec : List MemByte → Option Val} {k : Nat} {bs : List MemByte}
    (hd : ∀ o, ∃ v, dec (Layout.slice bs o k) = some v ∧ v.defined = true) :
    ∀ n stride o, ∃ vs, Layout.decodeAll dec k n stride o bs = some vs ∧
      Val.allDefined vs = true
  | 0, _, _ => ⟨[], rfl, rfl⟩
  | n + 1, stride, o => by
    obtain ⟨x, hx, hxd⟩ := hd o
    obtain ⟨vs, hvs, hvd⟩ := Kernel.decodeAll_defined hd n stride (o + stride)
    refine ⟨x :: vs, by simp [Layout.decodeAll, hx, hvs], ?_⟩
    simp [Val.allDefined, hxd, hvd]

/-- **Data bytes decode to a defined value of a data type**, for every layout, type `t` of
`Kernel.dataTy` and list of bytes of data at most `t`'s width (`Layout.stored`, what `Mem.load`
reads): `Layout.decode` gives a defined value (`Val.defined`), an element by
`Kernel.dataElt_decode` and a vector's elements, each from a slice of the bytes, by
`Kernel.decodeAll_defined`. So a load of such a type from a buffer's data bytes is no undefined
behavior under `!noundef` and no `poison`. -/
theorem Kernel.dataTy_decode (l : Layout) {t : Ty} (ht : Kernel.dataTy t = true)
    {bs : List MemByte} (h : ∀ b ∈ bs, ∃ x, b = .byte x) (hn : bs.length ≤ l.stored t) :
    ∃ v, l.decode t bs = some v ∧ v.defined = true := by
  cases t with
  | vec n e =>
    simp only [Kernel.dataTy] at ht
    have hs : e.scalar = true ∧ l.scalarBits e % 8 = 0 := by
      cases e with
      | int w => simpa [Kernel.dataElt, Ty.scalar, Layout.scalarBits] using ht
      | fp f => exact ⟨rfl, f.bitWidth_mod⟩
      | _ => simp [Kernel.dataElt] at ht
    have hd : ∀ o, ∃ v, l.decode e (Layout.slice bs o (l.stored e)) = some v ∧
        v.defined = true := fun o =>
      Kernel.dataElt_decode l ht (fun b hb => h b (List.mem_of_mem_drop
        (List.mem_of_mem_take hb))) (List.length_take_le _ _)
    obtain ⟨vs, hvs, hvd⟩ := Kernel.decodeAll_defined hd n (l.scalarBits e / 8) 0
    refine ⟨.vec vs, ?_, by simpa [Val.defined] using hvd⟩
    simp only [Layout.decode, hs, and_self, ↓reduceIte, hvs, Option.map_some]
  | int w => exact Kernel.dataElt_decode (t := .int w) l ht h hn
  | fp f => exact Kernel.dataElt_decode (t := .fp f) l ht h hn
  | _ => simp [Kernel.dataTy, Kernel.dataElt] at ht

/-- **A data extent's bytes are data**, for every block whose bytes below `size` are data (the
block of `Mem.DataBytes`) and every `n` bytes from offset `o` with `o + n ≤ size`: each byte that
`Block.read` gives is a byte of data. -/
theorem Kernel.read_data {blk : Sem.Block} {size o n : Nat}
    (h : ∀ i < size, (match blk.bytes i with
      | MemByte.byte _ => true
      | _ => false) = true)
    (hn : o + n ≤ size) : ∀ b ∈ blk.read o n, ∃ x, b = MemByte.byte x := by
  intro b hb
  simp only [Sem.Block.read, List.mem_map, List.mem_range] at hb
  obtain ⟨i, hi, rfl⟩ := hb
  have := h (o + i) (by omega)
  revert this
  generalize blk.bytes (o + i) = x
  cases x <;> simp

/-- **A load of a data type inside a buffer's data extent is a defined value**, for every
layout, type `t` of `Kernel.dataTy`, memory `m`, block `c` whose first `size` bytes are data
(`Mem.DataBytes`) and offset `o` with `o + l.stored t ≤ size`: the `l.stored t` bytes from `o`
(what `Mem.load` reads, `Block.read`) decode to a defined value (`Kernel.read_data`,
`Kernel.dataTy_decode`). -/
theorem Kernel.dataTy_load (l : Layout) {t : Ty} (ht : Kernel.dataTy t = true) {m : Mem}
    {c size o : Nat} (hd : m.DataBytes c size) (hn : o + l.stored t ≤ size) :
    ∃ blk v, m.blocks c = some blk ∧ l.decode t (blk.read o (l.stored t)) = some v ∧
      v.defined = true := by
  obtain ⟨blk, hb, hdat⟩ := hd
  obtain ⟨v, hv, hvd⟩ := Kernel.dataTy_decode l ht (Kernel.read_data hdat hn)
    (by simp [Sem.Block.read])
  exact ⟨blk, v, hb, hv, hvd⟩

/-- **An access's buffer, extent and scalar**, for the `load` (`st = false`) or `store` (`st =
true`) at position `pc` of block `lbl` of `fn`, of type `t` at alignment `al`, through the operand
`p`, a pointer of address space `sp`, of the block heading `ctx`, with the conditions `gs` the path
takes before it (each with the value it is taken at), a load with `!invariant.load` when `inv`:
when `sp` is 0 (generic) or 1 (global, the space of a buffer's block, `Mem.Buffer`; in another
space `Mem.addr` gives the block no address) with 64-bit pointers (`Layout.ptr`: an index below
a buffer's extent is then below `2 ^ 63`, `Kernel.Foot.Pre.gep_node`), `t`'s width
(`Layout.stored`, the bytes `Mem.load` and `Mem.store` access: an aggregate's allocation size,
not its store size, which is 0) is positive, its type is a data type
(`Kernel.dataTy`: data bytes decode to a defined value of it, `Kernel.dataTy_decode`; a store's
too, so that a defined value it stores, `Kernel.pathStores`, leaves data bytes), the access
has an alignment `a` that divides that width (so every element's address is as aligned as the
buffer's) and `p` is the one-index `getelementptr` on a pointer of space `sp` of an element of that
size on the base of a buffer's parameter (`Kernel.bufParam`) at an index, the one-dimensional global
index, the sign extension of its truncation or the `zext` of the global index computed in 32 bits
(`Kernel.isGidx32`), whose key (`Kernel.indexKey`) a guard of `gs` bounds
(`Kernel.guardBound`, the first guard of `gs` it reads): by a word parameter `q` of width `w`
(`x < q` signed or unsigned, `Kernel.guardCount`), the buffer of that parameter with extent `q`'s
value times the size and the scalar `q` of width `w` below `Kernel.countBound w tw`; or by a literal
`c` (`x < c` signed or unsigned at every width `w` of the literal, `Kernel.guardConst`) with `0 ≤ c`
and `c < Kernel.countBound w tw`, the buffer with extent `c` times the size, which must be below the
sign bit of the space's pointers (`2 ^ 63`, the bound `Kernel.Foot.Pre`'s field `nowrap` asks of
every extent: a literal extent at or above it is refused, at every element size), and no scalar; for
`tw` the width of the index's truncation (`none` when it has none), at alignment `a` in space `sp`,
loaded with `!invariant.load` when `inv`: below that bound the guard's count compared signed or
unsigned is its unsigned value, and the truncation and its sign extension give each index below the
count back (`Kernel.intCast_sext_trunc`, `Kernel.countBound_lt`); `none` otherwise. -/
def Kernel.accOf (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary)
    (gs : List (List Summary × SVal × Bool)) (st inv : Bool) (t : Ty) (sp : Nat) (al : Option Nat)
    (p : SVal) : Option (Kernel.FootBuf × Option Kernel.FootScalar) := do
  let a ← al
  guard ((sp = 0 ∨ sp = 1) ∧ (P.layout.ptr sp).1 = 64)
  let (ctx₁, nd) ← Kernel.nodeOf fuel ctx p
  let .gep glbl gpc base idx := nd | none
  let some ⟨_, .gep _ src (.mk (.ptr gsp) _) [_], _⟩ := fn.stmtAt glbl gpc | none
  guard (gsp = sp)
  let size := P.layout.stored t
  guard (0 < size)
  guard (Kernel.dataTy t)
  guard (P.layout.size src = size)
  guard (size % a = 0)
  let i ← Kernel.bufParam P.layout fn fuel ctx₁ base
  let (k, tw) ← Kernel.indexKey P fn fuel ctx₁ idx
  let (cnt, s) ← gs.findSome? (Kernel.guardBound fn fuel tw k)
  guard ((match cnt with
    | .const c => decide (c * size < 2 ^ ((P.layout.ptr sp).1 - 1))
    | _ => true) = true)
  some (⟨i, .mul cnt (.const size), a, !st, st, sp, inv⟩, s)

/-- **A load a copy check accepts reads the whole copy at its type**, for every layout, parameter
`q`, type `t`, space, alignment and metadata that `Kernel.copyLoad` accepts: `q`'s `byval` type
is `t`, the space is 0, the load has no `!noundef`, and its alignment divides `t`'s. The bytes it
reads are the start's encoding of the argument at `t` (`launchArgs`, `Layout.encode`); that they
decode back is the round trip of `Layout.encode` and `Layout.decode`, `Kernel.copyLoad_round` at
every codec of `t`, which `Kernel.Foot.Pre`'s field `byval` asks of the argument. -/
theorem Kernel.copyLoad_whole {l : Layout} {q : Param} {t : Ty} {sp : Nat} {al : Option Nat}
    {md : List (String × Nat)} (h : Kernel.copyLoad l q t sp al md = true) :
    q.byval? = some t ∧ sp = 0 ∧ md.any (·.1 == "noundef") = false ∧
      ∃ a, al = some a ∧ l.align t % a = 0 := by
  unfold Kernel.copyLoad at h
  revert h
  cases q.byval? with
  | none => simp
  | some T =>
    cases al with
    | none => simp
    | some a =>
      simp only [Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq, Bool.not_eq_true']
      rintro ⟨⟨⟨h1, h2⟩, -⟩, ⟨rfl, h3⟩, -⟩
      exact ⟨rfl, h1, h2, a, rfl, h3⟩

/-- **A load a copy check accepts is of a struct**, for every layout, parameter `q`, type `t`,
space, alignment and metadata that `Kernel.copyLoad` accepts: `t` is a struct type. -/
theorem Kernel.copyLoad_struct {l : Layout} {q : Param} {t : Ty} {sp : Nat} {al : Option Nat}
    {md : List (String × Nat)} (h : Kernel.copyLoad l q t sp al md = true) :
    ∃ fs, t = .struct fs := by
  unfold Kernel.copyLoad at h
  revert h
  cases q.byval? with
  | none => simp
  | some T =>
    cases al with
    | none => simp
    | some a =>
      simp only [Bool.and_eq_true, decide_eq_true_eq]
      rintro ⟨-, ⟨rfl, -⟩, hT⟩
      cases t <;> simp_all

-- `Kernel.copyLoad` before compared `t`'s store size with `T`'s allocation size; every load it
-- accepts now it accepted then: no type's store size is above its allocation size.
example (l : Layout) (q : Param) (t : Ty) (sp : Nat) (al : Option Nat)
    (md : List (String × Nat)) (h : Kernel.copyLoad l q t sp al md = true) :
    (sp == 0 && !md.any (·.1 == "noundef") && q.buffer && match q.byval?, al with
      | some T, some a => decide (l.storeSize t ≤ l.size T) && l.align T % a == 0
      | _, _ => false) = true := by
  obtain ⟨hb, hsp, hmd, a, hal, ha⟩ := Kernel.copyLoad_whole h
  have hq : q.buffer = true := by
    unfold Kernel.copyLoad at h
    simp only [Bool.and_eq_true] at h
    exact h.1.2
  have hs : l.storeSize t ≤ l.size t := by
    have := l.stored_le_size t
    cases t <;> first | exact this | simp [Layout.storeSize, Layout.scalarBits]
  subst hsp hal
  simp only [hb, hmd, hq, ha, decide_eq_true hs, beq_self_eq_true, Bool.not_false, Bool.and_self]

/-- **A load a copy check accepts decodes the start's encoding back**, for every layout,
parameter `q`, type `t`, space, alignment and metadata that `Kernel.copyLoad` accepts, every
codec `enc` of `t` (`Layout.Codec`) and every `a`: `q`'s `byval` type is `t`, and `enc a`
encodes at `t` (`Layout.encode`, the start's copy) to `l.stored t` bytes, the bytes the load
reads, that decode at `t` back to `enc a` (`Layout.decode`, the load). `Layout.Codec.ptrArg` is
such a codec at every structure of a pointer and a zero-size, defined tail (Mojo's
`LayoutTensor` with a static layout). That a run's load reads those bytes (the copy's block
unchanged from the start to the load) is not proved here. -/
theorem Kernel.copyLoad_round {l : Layout} {q : Param} {t : Ty} {sp : Nat} {al : Option Nat}
    {md : List (String × Nat)} (h : Kernel.copyLoad l q t sp al md = true) {α : Type}
    {enc : α → Val} (hc : l.Codec t enc) (a : α) :
    q.byval? = some t ∧ ∃ bs, l.encode t (enc a) = some bs ∧ bs.length = l.stored t ∧
      l.decode t bs = some (enc a) :=
  ⟨(Kernel.copyLoad_whole h).1, hc.round a⟩

/-- **An effect's access**, for effect `e` of the block heading `ctx` with the conditions `gs`
taken before it: `some none` for a non-volatile `load` through a buffer parameter's copy inside
its type's layout, aligned there, through a generic pointer and with no `!noundef`
(`Kernel.copyLoad`; the start's copy, no buffer of the footprint), `some (some a)` for a `load`
or `store` that `Kernel.accOf` reads, at the space of its pointer, and `none` for every other
effect (an `alloca`, a lifetime marker, another access, a load of a copy at another type than
its own, misaligned in it, of another space or with `!noundef`). A buffer's load is marked with
`!invariant.load` when its metadata has the attachment. -/
def Kernel.effAcc (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary)
    (gs : List (List Summary × SVal × Bool)) :
    SEff → Option (Option (Kernel.FootBuf × Option Kernel.FootScalar))
  | .load lbl pc p => match Kernel.resolve fuel ctx p with
    | some (.inl r) => match (Kernel.paramOf fn r).bind (fn.params[·]?), fn.stmtAt lbl pc with
      | some q, some ⟨_, .load false t (.mk (.ptr sp) _) al, md⟩ =>
        if Kernel.copyLoad P.layout q t sp al md then some none else none
      | _, _ => none
    | _ => match fn.stmtAt lbl pc with
      | some ⟨_, .load false t (.mk (.ptr sp) _) al, md⟩ =>
        (Kernel.accOf P fn fuel ctx gs false (md.any (·.1 == "invariant.load")) t sp al
          p).map some
      | _ => none
  | .store lbl pc _ p => match fn.stmtAt lbl pc with
    | some ⟨_, .store false ⟨t, _⟩ (.mk (.ptr sp) _) al, _⟩ =>
      (Kernel.accOf P fn fuel ctx gs true false t sp al p).map some
    | _ => none
  | _ => none

/-- The condition a block's exit takes along a path, with the value it takes it at, when the next
block of the path is `next`: `(c, true)` for a branch `.cond c d e` or `.phi c d e` with
`next = d ≠ e` (the true destination), `(c, false)` with `next = e ≠ d` (the false one); none
otherwise. -/
def Kernel.taken (x : Exit) (next : Option Nat) : Option (SVal × Bool) :=
  match x, next with
  | .cond c d e, some n | .phi c d e, some n =>
    if n = d ∧ d ≠ e then some (c, true) else if n = e ∧ d ≠ e then some (c, false) else none
  | _, _ => none

/-- **The accesses of a path**, for the summaries `pre` of the blocks before (the latest first)
and the conditions `gs` they take (each with the value it is taken at): each block's effects'
accesses (`Kernel.effAcc`), in order; `none` if an effect is none that `Kernel.effAcc` reads, or
a block before the last exits with `phi`s (`Exit.phi`: the registers its successor's `phi`s set
are not followed by `Kernel.chaseReg`, whose reading of a path, `Kernel.chaseReg_lastWith`, asks
for none; `Kernel.pathAccs_phi`). -/
def Kernel.pathAccs (P : Program) (fn : Func) (fuel : Nat) :
    List Summary → List (List Summary × SVal × Bool) → List (Nat × List Cond × Summary) →
      Option (List (Kernel.FootBuf × Option Kernel.FootScalar))
  | _, _, [] => some []
  | pre, gs, (_, _, S) :: rest =>
    if rest ≠ [] ∧ (S.exit matches .phi ..) then none else do
    let here ← S.effs.mapM (Kernel.effAcc P fn fuel (S :: pre) gs)
    let gs' :=
      gs ++ ((Kernel.taken S.exit (rest.head?.map (·.1))).map fun c => (S :: pre, c)).toList
    let more ← Kernel.pathAccs P fn fuel (S :: pre) gs' rest
    some (here.filterMap id ++ more)

/-- **The conditions taken before a block of a path**, for the summaries `pre` before the path
(the latest first), the conditions `gs` taken before it, the blocks `ps₀` of the path before the
block and the block's label `l`: `gs` and, for each block of `ps₀`, the condition its exit takes
to the next block, `l` after the last (`Kernel.taken`), in the context of that block and those
before it; the guards `Kernel.pathAccs` reads the block's effects under (`Kernel.pathAccs_guard`,
`Kernel.guardsTo_mem`). -/
def Kernel.guardsTo (pre : List Summary) (gs : List (List Summary × SVal × Bool)) (l : Nat) :
    List (Nat × List Cond × Summary) → List (List Summary × SVal × Bool)
  | [] => gs
  | (_, _, S) :: rest => Kernel.guardsTo (S :: pre)
      (gs ++ ((Kernel.taken S.exit (some ((rest.head?.map (·.1)).getD l))).map
        fun c => (S :: pre, c)).toList) l rest

/-- **A path whose accesses are read exits without `phi`s before its last block**: for every
program, kernel, fuel, summaries before, conditions and path whose accesses `Kernel.pathAccs`
reads, no block of the path but the last exits with `phi`s (`Exit.phi`): the premise of
`Kernel.chaseReg_lastWith` and `Kernel.resolve_lastWith` on the blocks before the last. -/
theorem Kernel.pathAccs_phi {P : Program} {fn : Func} {fuel : Nat} :
    ∀ {pre : List Summary} {gs : List (List Summary × SVal × Bool)}
      {ps : List (Nat × List Cond × Summary)}
        {accs : List (Kernel.FootBuf × Option Kernel.FootScalar)},
      Kernel.pathAccs P fn fuel pre gs ps = some accs →
      ∀ b ∈ ps.dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e
  | _, _, [], _, _ => fun b hb => by simp at hb
  | pre, gs, (l, ds, S) :: rest, accs, h => by
    intro b hb x d e hx
    cases rest with
    | nil => simp at hb
    | cons q rest' =>
      rw [List.dropLast_cons_cons] at hb
      rw [Kernel.pathAccs] at h
      by_cases hc : (q :: rest' ≠ [] ∧ (S.exit matches .phi ..) = true)
      · simp [hc] at h
      · rcases List.mem_cons.1 hb with rfl | hb
        · exact hc ⟨List.cons_ne_nil _ _, by simp only at hx; rw [hx]⟩
        · simp only [hc, ↓reduceIte] at h
          obtain ⟨_, -, h⟩ := Option.bind_eq_some_iff.1 h
          obtain ⟨_, hm, -⟩ := Option.bind_eq_some_iff.1 h
          exact Kernel.pathAccs_phi hm b hb x d e hx

/-- **Whether an integer operation on words of width `w` with divisor or shift amount `b` gives
a word**: a division or remainder (`udiv`, `urem`, `sdiv`, `srem`) only by an integer constant
whose `w`-bit word is not 0 (`intBits` faults on a zero divisor), and for the signed ones also not
all ones (`intBits` faults on the smallest word divided by -1); a shift (`shl`, `lshr`, `ashr`)
only by an integer constant whose `w`-bit word is below `w` (`intBits` gives `poison` for a shift
by `w` or more, flags or none); every other operation (`add`, `sub`, `mul`, `and`, `or`, `xor`)
on any operand. -/
def Kernel.binOk (op : BinOp) (w : Nat) (b : SVal) : Bool :=
  match op, b with
  | .udiv, .int _ c | .urem, .int _ c => decide (BitVec.ofInt w c ≠ 0)
  | .sdiv, .int _ c | .srem, .int _ c =>
    decide (BitVec.ofInt w c ≠ 0) && decide (BitVec.ofInt w c ≠ BitVec.allOnes w)
  | .shl, .int _ c | .lshr, .int _ c | .ashr, .int _ c => decide ((BitVec.ofInt w c).toNat < w)
  | .udiv, _ | .urem, _ | .sdiv, _ | .srem, _ | .shl, _ | .lshr, _ | .ashr, _ => false
  | _, _ => true

/-- **The width of a defined word**, for the parameters `sc` of the footprint's scalars, at
depth `d`, of an operand `v` of the block heading `ctx`: `some w` when `v` is an integer constant
of width `w`, or (at a positive depth) the one-dimensional global index (`Kernel.isGidx`, width
64; computed in 32 bits, `Kernel.isGidx32`, with or without flags, width 32), the call of a special
register `tid.x`, `ntid.x` or `ctaid.x` (`Kernel.isSreg`, width 32), a
register no block of the path sets that is an integer parameter of width `w` in `sc` (a footprint
scalar, a word of its width by `Kernel.Foot.Pre`'s field `scalars`), a `trunc`, `zext` or `sext`
to `w` bits of a defined word at the depth below, or an integer operation with no flag at width
`w` on two defined words of width `w` at the depth below that `Kernel.binOk` accepts; `none`
otherwise: an operand that may be `poison` or `undef` (a parameter that is no scalar, a loaded
value, an operation with flags, a shift by a register) has none. -/
def Kernel.wordW (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    Nat → List Summary → SVal → Option Nat
  | 0, _, v => match v with
    | .int w _ => some w
    | _ => none
  | d + 1, ctx, v => match v with
    | .int w _ => some w
    | _ =>
      if Kernel.isGidx P fn fuel ctx v then some 64
      else if Kernel.isGidx32 P fn fuel ctx v then some 32
      else if Kernel.isSreg P fn fuel ctx v .tid || Kernel.isSreg P fn fuel ctx v .ntid ||
        Kernel.isSreg P fn fuel ctx v .ctaid then some 32
      else match Kernel.resolve fuel ctx v with
        | some (.inl r) => match Kernel.paramOf fn r with
          | some q => if sc.contains q then
              (match fn.params[q]? with
                | some ⟨.int w, _, _⟩ => some w
                | _ => none)
            else none
          | none => none
        | _ => match Kernel.nodeOf fuel ctx v with
          | some (ctx₁, .cast op w a) =>
            if op = .trunc ∨ op = .zext ∨ op = .sext then
              (Kernel.wordW P fn fuel sc d ctx₁ a).map fun _ => w
            else none
          | some (ctx₁, .bin op fl w a b) =>
            if fl.nuw = false ∧ fl.nsw = false ∧ fl.exact = false ∧ fl.disjoint = false ∧
                Kernel.wordW P fn fuel sc d ctx₁ a = some w ∧
                Kernel.wordW P fn fuel sc d ctx₁ b = some w ∧ Kernel.binOk op w b = true then
              some w
            else none
          | _ => none

/-- **Whether an operand is a defined word**, for the summaries `sc` of the footprint's scalars'
parameters, at depth `d`, of the block heading `ctx`: an integer constant, or (at a positive
depth) the one-dimensional global index, in 64 or in 32 bits (`Kernel.isGidxAny`), a register no
block of the path sets
that is a parameter of `sc` (a footprint scalar, a word of its width by `Kernel.Foot.Pre`'s
field `scalars`), or an integer cast of a defined word at the depth below. On a valuation whose
such parameters' registers hold words, each has a word as its value when it has one
(`Kernel.defd_eval`): an operand that may be `poison` or `undef` (a parameter that is no scalar,
a loaded value, an operation with flags) is not one. -/
def Kernel.defd (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    Nat → List Summary → SVal → Bool
  | 0, _, v => (v matches .int _ _)
  | d + 1, ctx, v => (v matches .int _ _) || Kernel.isGidxAny P fn fuel ctx v ||
    (match Kernel.resolve fuel ctx v with
      | some (.inl r) => ((Kernel.paramOf fn r).map sc.contains).getD false
      | _ => false) ||
    (match Kernel.nodeOf fuel ctx v with
      | some (ctx₁, .cast _ _ a) => Kernel.defd P fn fuel sc d ctx₁ a
      | _ => false)

/-- **Whether a branch's condition is defined**, for the parameters `sc` of the footprint's
scalars, of the block heading `ctx`: the constant `i1` (an unconditional branch written as a
condition), or an integer `icmp` at width `w` of two defined words of width `w`
(`Kernel.wordW`, at depth 8; `icmpV` faults on operands of other widths than each other), whose
value when it has one is an `i1` word (`Kernel.condDef_eval`; that it has one, under the
footprint's premises, is `Kernel.condDef_val`): a branch on it is neither on `poison` nor on
`undef` (undefined behavior, LangRef's `br`) nor on a value that is not an `i1`. -/
def Kernel.condDef (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ctx : List Summary)
    (c : SVal) : Bool :=
  (match c with
    | .int w _ => w == 1
    | _ => false) ||
  match Kernel.nodeOf fuel ctx c with
  | some (ctx₁, .icmp _ w a b) =>
    Kernel.defd P fn fuel sc 8 ctx₁ a && Kernel.defd P fn fuel sc 8 ctx₁ b &&
      Kernel.wordW P fn fuel sc 8 ctx₁ a == some w && Kernel.wordW P fn fuel sc 8 ctx₁ b == some w
  | _ => false

/-- **Whether every branch of a path is on a condition `Kernel.condDef` accepts**, for the
parameters `sc` of the footprint's scalars and the summaries `pre` of the blocks before (the latest
first): the condition of each block's two-way exit (`Exit.cond`, `Exit.phi`) is defined in the block
(`Kernel.condDef`). -/
def Kernel.pathConds (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    List Summary → List (Nat × List Cond × Summary) → Bool
  | _, [] => true
  | pre, (_, _, S) :: rest =>
    (match S.exit with
      | .cond c _ _ | .phi c _ _ => Kernel.condDef P fn fuel sc (S :: pre) c
      | _ => true) && Kernel.pathConds P fn fuel sc (S :: pre) rest

/-- The operands an effect's application reads (`SEff.apply`): a `load`'s pointer, a `store`'s
value and pointer, an `alloca`'s count (`SEff.count`; none without one) and a lifetime marker's
pointer. -/
def SEff.opnds : SEff → List SVal
  | .load _ _ p | .live _ _ p _ => [p]
  | .store _ _ v p => [v, p]
  | .alloca _ _ _ cnt => cnt.toList

/-- **Every operand a node's evaluation reads** (`SNode.eval`, `SNode.evalMore`), for every node
kind: both of a binary operation, an `icmp`, a `getelementptr` with one index, a float operation,
an integer maximum or minimum, an `insertvalue` and an `extractelement`; the one of a cast, an
`extractvalue`, a `load`, a cast at a statement and an `SNode.arg`; the condition and both
values of a `select`; the vector, element and lane of an `insertelement`; an `fbinP`'s two
operands and the components of its `fmul contract` operand terms (`SVal.prodsWith`); the base
and every index of a `getelementptr` with other than one index; the operands of a node after a
`store` or an `alloca` with every operand of the effects it carries (`SEff.opnds`, read by
`SEff.run`); a `callAt`'s operand arguments; none for a special register's call, a float
constant, a global, a constant of a type and an `alloca`'s pointer. Two node value tables on
which these operands evaluate alike give the node one value (`SNode.eval_congr`). -/
def SNode.opnds : SNode → List SVal
  | .bin _ _ _ a b | .icmp _ _ a b | .gep _ _ a b | .fbin _ _ _ _ a b | .minmax _ _ a b
  | .insert _ a b | .eltAt _ _ a b => [a, b]
  | .cast _ _ a | .extract _ a | .load _ _ a | .castAt _ _ _ a | .arg a => [a]
  | .select _ c a b => [c, a, b]
  | .insEltAt _ _ a e i => [a, e, i]
  | .fbinP _ _ _ _ a b pa pb =>
    [a, b] ++ (pa.toList.flatMap fun q => [q.1, q.2]) ++ pb.toList.flatMap fun q => [q.1, q.2]
  | .call .. | .flit .. | .globalAt .. | .constAt .. | .fresh .. => []
  | .loadAfter _ _ p es => p :: es.flatMap SEff.opnds
  | .gepN _ _ a is => a :: is
  | .icmpAfter _ _ a b es | .gepAfter _ _ a b es => a :: b :: es.flatMap SEff.opnds
  | .castAfter _ _ _ a es => a :: es.flatMap SEff.opnds
  | .gepNAfter _ _ a is es => a :: is ++ es.flatMap SEff.opnds
  | .callAt _ _ xs => xs.filterMap id

/-- **The operands `Kernel.total`'s induction reads**: both of a binary operation, an `icmp` and
a float operation (`fbin`, `fbinP`, without the `fmul contract` operand terms), the base and the
index of a `getelementptr`, the one of a cast, an `extractvalue` and a `load`; none for every
other node. They are among the node's operands (`Kernel.totalOps_sublist`, a sublist of
`SNode.opnds`). -/
def Kernel.totalOps : SNode → List SVal
  | .bin _ _ _ a b | .icmp _ _ a b | .fbin _ _ _ _ a b | .fbinP _ _ _ _ a b _ _ => [a, b]
  | .gep _ _ base idx => [base, idx]
  | .cast _ _ a | .extract _ a | .load _ _ a => [a]
  | _ => []

/-- **The operands `Kernel.total`'s induction reads are among those the node's evaluation
reads**: for every node `nd`, `Kernel.totalOps nd` is a sublist of `SNode.opnds nd`. -/
theorem Kernel.totalOps_sublist (nd : SNode) : (Kernel.totalOps nd).Sublist nd.opnds := by
  cases nd <;> simp [Kernel.totalOps, SNode.opnds]

/-- **Whether a block's nodes read only nodes before them**: every node operand `.node k` of
node `j` of the table that its evaluation reads (`SNode.opnds`: a `select`'s three, an `fbinP`'s
`fmul contract` operand terms, the operands of the effects a node carries, every kind's) has
`k < j`. A node is evaluated on the values of the nodes before it (`vals`), where a node operand
at or after it has no value. -/
def Kernel.ordered (S : Summary) : Bool :=
  (List.range S.nodes.length).all fun j =>
    ((S.nodes[j]?.map SNode.opnds).getD []).all fun
      | .node k => decide (k < j)
      | _ => true

/-- **Whether an operand is a float of type `ft`**, at depth `d`, of the block heading `ctx`: a
`load` of `ft` (the type of its statement in `fn`) that its block's effects hold, a float constant
of `ft` that `floatLit` gives, or (at a positive depth) a float operation at `ft` other than
`frem` with no flag but `contract` on two floats of `ft` at the depth below. A load at a data type
from data bytes is a defined float (`Kernel.dataTy_load`); `floatBin` faults on a flag `nsz`,
`reassoc`, `arcp` or `afn`, on `frem` and on `undef`, and gives `poison` only under `nnan` or
`ninf` or on `poison`. -/
def Kernel.floatV (fn : Func) (fuel : Nat) : Nat → List Summary → FloatTy → SVal → Bool
  | d, ctx, ft, v => match Kernel.nodeOf fuel ctx v with
    | some (c, .load lbl pc p) =>
      (c.head?.any fun S => S.effs.contains (.load lbl pc p)) &&
        (match fn.stmtAt lbl pc with
          | some ⟨_, .load _ (.fp ft') _ _, _⟩ => decide (ft' = ft)
          | _ => false)
    | some (_, .flit ft' lit) => decide (ft' = ft) && (floatLit ft lit matches .ok _)
    | some (c, .fbin op fm ft' _ a b) | some (c, .fbinP op fm ft' _ a b _ _) => match d with
      | 0 => false
      | d + 1 => decide (ft' = ft) && op != .frem &&
        !(fm.nnan || fm.ninf || fm.nsz || fm.arcp || fm.reassoc || fm.afn) &&
        Kernel.floatV fn fuel d c ft a && Kernel.floatV fn fuel d c ft b
    | _ => false

/-- **Whether `zeroinitializer` of a type is a value `Layout.zero` gives**, read without
recursion: an integer, float or pointer type, or a vector or an array of one
(`Kernel.zeroTy_zero`); `false` for every other type. -/
def Kernel.zeroTy : Ty → Bool
  | .int _ | .fp _ | .ptr _ => true
  | .vec _ t | .arr _ t => match t with
    | .int _ | .fp _ | .ptr _ => true
    | _ => false
  | _ => false

/-- **`zeroinitializer` of a type `Kernel.zeroTy` accepts has a value**, for every layout `l`:
`Layout.zero` gives one. -/
theorem Kernel.zeroTy_zero (l : Layout) {t : Ty} (h : Kernel.zeroTy t = true) :
    (l.zero t).isSome = true := by
  match t, h with
  | .int _, _ | .fp _, _ | .ptr _, _ => simp [Layout.zero]
  | .vec _ (.int _), _ | .vec _ (.fp _), _ | .vec _ (.ptr _), _ => simp [Layout.zero]
  | .arr _ (.int _), _ | .arr _ (.fp _), _ | .arr _ (.ptr _), _ => simp [Layout.zero]

/-- **Whether a node is a constant its operand's type gives**: the node `SNode.constAt lbl pc i`
of operand `i` of statement `pc` of block `lbl` of `fn`, when that operand is `zeroinitializer`
of a type `Kernel.zeroTy` accepts (a value `Layout.zero` gives), `undef` or `poison`. -/
def Kernel.constAt (fn : Func) (lbl pc i : Nat) : Bool :=
  match fn.stmtAt lbl pc with
  | some st => match st.inst.operands[i]? with
    | some (.mk t .zero) => Kernel.zeroTy t
    | some (.mk _ .undef) | some (.mk _ .poison) => true
    | _ => false
  | none => false

/-- **Whether a node is a zero of a type that encodes at it**, for program `P`, kernel `fn` and
type `t`: operand `i` of statement `pc` of block `lbl` of `fn` is `zeroinitializer` of `t` itself,
of a type `Kernel.zeroTy` accepts that `P`'s layout stores (`Layout.encodes`; not `<8 x i1>`,
its elements narrower than a byte), so its zero encodes at `t` (`Kernel.zeroAt_encode`);
`false` for every other operand, `undef` and `poison` among them, and for a zero of another type
than `t`. -/
def Kernel.zeroAt (P : Program) (fn : Func) (t : Ty) (lbl pc i : Nat) : Bool :=
  match fn.stmtAt lbl pc with
  | some st => match st.inst.operands[i]? with
    | some (.mk t' .zero) => decide (t' = t) && Kernel.zeroTy t && P.layout.encodes t
    | _ => false
  | none => false

/-- **Whether a node evaluates without a fault**, for the parameters `sc` of the footprint's
scalars, of the operand `x` of the block heading `ctx` that `Kernel.nodeOf` reads as a node, by
its kind: an integer operation at width `w` on two defined words of width `w`
(`Kernel.wordW`, at depth 8) that `Kernel.binOk` accepts (no division by a word that may be 0);
an `icmp` at width `w` of two defined words of width `w`; a `trunc`, `zext` or `sext` of a
defined word; the call of a special register `tid.x`, `ntid.x` or `ctaid.x` (`Kernel.isSreg`);
a `getelementptr` node `j` of its block that an effect of that block (a `load` or a `store`)
has as its pointer, compared in that block's terms (`Kernel.resolve` gives `.node j`; the effect's
pointer is then an access `Kernel.accOf` reads, at a `getelementptr` statement of `fn`), a
`load` that is one of its block's effects (`Kernel.pathAccs` reads every effect of a path and
bounds each access's offset), of a struct only through a copy in the path's first block
(`Kernel.copyAt`; `Kernel.Foot.ElemAt.load_ro` gives a buffer's element, `Kernel.copyLoad_start`
a copy's); an `extractvalue` at index 0 of such a copy's `load` of a struct with a first field;
a float operation that `Kernel.floatV` reads, at depth
8; a float constant that `floatLit` gives; or a constant of its operand's type (`Kernel.constAt`).
Every other node, and an operand that is no node, is refused. -/
def Kernel.total (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ctx : List Summary)
    (x : SVal) : Bool :=
  match Kernel.nodeOf fuel ctx x with
  | some (c, .bin op _ w a b) => Kernel.wordW P fn fuel sc 8 c a == some w &&
    Kernel.wordW P fn fuel sc 8 c b == some w && Kernel.binOk op w b
  | some (c, .icmp _ w a b) =>
    Kernel.wordW P fn fuel sc 8 c a == some w && Kernel.wordW P fn fuel sc 8 c b == some w
  | some (c, .cast op _ a) =>
    (op == .trunc || op == .zext || op == .sext) && (Kernel.wordW P fn fuel sc 8 c a).isSome
  | some (_, .call _ _) => Kernel.isSreg P fn fuel ctx x .tid ||
    Kernel.isSreg P fn fuel ctx x .ntid || Kernel.isSreg P fn fuel ctx x .ctaid
  | some (_, .gep _ _ _ _) => match Kernel.resolve fuel ctx x with
    | some (.inr (S :: _, v)) => S.effs.any fun
      | .load _ _ p | .store _ _ _ p => p == v
      | _ => false
    | _ => false
  | some (c, .load lbl pc p) => (c.head?.any fun S => S.effs.contains (.load lbl pc p)) &&
    (Kernel.copyAt P fn fuel c lbl pc p ||
      !(fn.stmtAt lbl pc matches some ⟨_, .load _ (.struct _) _ _, _⟩))
  | some (c, .extract [0] a) => match Kernel.nodeOf fuel c a with
    | some (c', .load lbl pc p) => (c'.head?.any fun S => S.effs.contains (.load lbl pc p)) &&
      Kernel.copyAt P fn fuel c' lbl pc p &&
      (match fn.stmtAt lbl pc with
        | some ⟨_, .load _ (.struct (_ :: _)) _ _, _⟩ => true
        | _ => false)
    | _ => false
  | some (_, .fbin _ _ ft _ _ _) | some (_, .fbinP _ _ ft _ _ _ _ _) =>
    Kernel.floatV fn fuel 8 ctx ft x
  | some (_, .flit ft lit) => (floatLit ft lit matches .ok _)
  | some (_, .constAt lbl pc i) => Kernel.constAt fn lbl pc i
  | _ => false

/-- **Whether statement `pc` of block `lbl` is a one-index `getelementptr` in space 0 or 1**, for
every kernel `fn`: a `getelementptr` with one index whose base operand is a pointer of the
generic space 0 or the global space 1, of any flags and source type. -/
def Kernel.gepSpace (fn : Func) (lbl pc : Nat) : Bool :=
  match fn.stmtAt lbl pc with
  | some ⟨_, .gep _ _ (.mk (.ptr a) _) [_], _⟩ => a == 0 || a == 1
  | _ => false

/-- **Whether a node is a `getelementptr` on a buffer's base**, for the parameters `sc` of the
footprint's scalars and `bs` of its buffers, of the operand `x` of the block heading `ctx` that
`Kernel.nodeOf` reads as a node: a one-index `getelementptr` in space 0 or 1
(`Kernel.gepSpace`) whose base `Kernel.bufParam` reads as a parameter of `bs` and whose index is
a defined word (`Kernel.wordW`, at depth 8), in any block of the path, whether an effect has it
as its pointer or not. A global buffer is a block of space 1, at which such a `getelementptr`
has an address and so a value (a pointer, or poison when an `inbounds` or no-wrap check fails),
not a fault, at every index (`gep_buffer_ok`). Every other node, and an operand that is no node,
is refused. -/
def Kernel.gepOk (P : Program) (fn : Func) (fuel : Nat) (sc bs : List Nat) (ctx : List Summary)
    (x : SVal) : Bool :=
  match Kernel.nodeOf fuel ctx x with
  | some (c, .gep lbl pc base idx) => Kernel.gepSpace fn lbl pc &&
    (Kernel.bufParam P.layout fn fuel c base).any bs.contains &&
    (Kernel.wordW P fn fuel sc 8 c idx).isSome
  | _ => false

/-- **Whether an obligation of a block is one the footprint reads as holding**, for the
parameters `sc` of the footprint's scalars and `bs` of its buffers, of the block heading `ctx`
with effects `effs`: an operand's evaluation to some value (`Cond.ok x`, which `undef` and
`poison` meet) when `x` is an integer constant, `null`, a word `Kernel.wordW` reads (at depth 8),
a node that evaluates without a fault (`Kernel.total`) or a `getelementptr` on a buffer's base
at a word (`Kernel.gepOk`); a branch's condition (`Cond.bool x`, a word) that `Kernel.condDef`
reads as an `i1` word; and the run of the block's effects succeeding (`Cond.mem es`, `es` the
block's effects, whose accesses `Kernel.pathAccs` reads). -/
def Kernel.oblOk (P : Program) (fn : Func) (fuel : Nat) (sc bs : List Nat) (ctx : List Summary)
    (effs : List SEff) : Cond → Bool
  | .ok x => (x matches .int _ _) || (x matches .null) ||
    (Kernel.wordW P fn fuel sc 8 ctx x).isSome || Kernel.total P fn fuel sc ctx x ||
    Kernel.gepOk P fn fuel sc bs ctx x
  | .bool x => Kernel.condDef P fn fuel sc ctx x
  | .mem es => es == effs

/-- **Whether every obligation of a path is one the footprint reads as holding**, for the
parameters `sc` of the footprint's scalars and `bs` of its buffers and the summaries `pre` of the
blocks before (the latest first): each block's nodes read only nodes before them
(`Kernel.ordered`), each obligation the block's summary records (`Summary.obls`, the block
checker's when the summary is its own; checked whatever the path's conditions are) and each of
the conditions `ds` of its entry in the path (which `PathGuard` reads) passes `Kernel.oblOk` in
the block. It reads only the obligations the summaries and the path list: a node no listed
obligation names is not checked for a fault (`footOf_hand_udiv`). -/
def Kernel.pathObls (P : Program) (fn : Func) (fuel : Nat) (sc bs : List Nat) :
    List Summary → List (Nat × List Cond × Summary) → Bool
  | _, [] => true
  | pre, (_, ds, S) :: rest => Kernel.ordered S &&
    S.obls.all (Kernel.oblOk P fn fuel sc bs (S :: pre) S.effs) &&
    ds.all (Kernel.oblOk P fn fuel sc bs (S :: pre) S.effs) &&
    Kernel.pathObls P fn fuel sc bs (S :: pre) rest

/-- **Whether a stored value of type `t` is defined at `t`**, for the parameters `sc` of the
footprint's scalars, of the operand `x` of the block heading `ctx`: a defined word of `t`'s width
for an integer type (`Kernel.wordW`, at depth 8), a float of `t` for a float type
(`Kernel.floatV`, at depth 8), or a `zeroinitializer` constant of `t` itself whose zero encodes
at `t` (`Kernel.zeroAt`); neither `poison` nor `undef`, nor a value that may be either, nor a
constant of another type. -/
def Kernel.defV (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ctx : List Summary)
    (t : Ty) (x : SVal) : Bool :=
  (match t with
    | .int w => Kernel.wordW P fn fuel sc 8 ctx x == some w
    | .fp ft => Kernel.floatV fn fuel 8 ctx ft x
    | _ => false) ||
  match Kernel.nodeOf fuel ctx x with
  | some (_, .constAt lbl pc i) => Kernel.zeroAt P fn t lbl pc i
  | _ => false

/-- **Whether every store of a path stores a defined value**, for the parameters `sc` of the
footprint's scalars and the summaries `pre` of the blocks before (the latest first): each
`store` effect of each block, of the value `x` at the type `t` of its statement, has `x` defined
in the block (`Kernel.defV`), so the bytes it writes are bytes of data. -/
def Kernel.pathStores (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    List Summary → List (Nat × List Cond × Summary) → Bool
  | _, [] => true
  | pre, (_, _, S) :: rest => S.effs.all (fun
      | .store lbl pc x _ => match fn.stmtAt lbl pc with
        | some ⟨_, .store _ ⟨t, _⟩ _ _, _⟩ => Kernel.defV P fn fuel sc (S :: pre) t x
        | _ => false
      | _ => true) &&
    Kernel.pathStores P fn fuel sc (S :: pre) rest

/-- **A buffer added to a footprint's buffers**: a buffer of a new parameter goes last; one of a
parameter already there must have its extent, alignment and space, and the reads, writes and
`!invariant.load` marks are joined; `none` if they differ. -/
def Kernel.addBuf (b : Kernel.FootBuf) : List Kernel.FootBuf → Option (List Kernel.FootBuf)
  | [] => some [b]
  | e :: es =>
    if e.param = b.param then
      if e.extent = b.extent ∧ e.align = b.align ∧ e.space = b.space then
        some (⟨e.param, e.extent, e.align, e.reads || b.reads, e.writes || b.writes, e.space,
          e.inv || b.inv⟩ :: es)
      else none
    else (Kernel.addBuf b es).map (e :: ·)

/-- **A parameter's `byval` attributes are well placed**, for every parameter `p`: at most one
attribute of `p` is `byval(T)`, and a parameter with one is of a pointer type (LangRef, "Parameter
Attributes", `byval`: "This attribute is only valid on LLVM pointer arguments"). `Kernel.footOf`
refuses a kernel with a parameter that fails it, before it reads the paths: at a parameter marked
`byval` twice, `Kernel.Foot.Pre`'s field `byval` asks the one argument to decode back at both
types, which no argument does when one is `float` and the other a struct
(MojoProofTest/FootGuard.lean, `qF_no_pre`); at a non-pointer marked `byval`, the start installs
a pointer to the copy in the parameter's register. -/
def Kernel.byvalOne (p : Param) : Bool :=
  match p.attrs.filter (· matches .ty "byval" _) with
  | [] => true
  | [_] => (p.ty matches .ptr _)
  | _ => false

/-- **A footprint's launch test**, for every program `P` and kernel `fn`: the launch passes the
index test (`Kernel.idxTest`: for a kernel with a literal stride `C`, `Kernel.fnStride`, at
most `C` threads a block and `grid.x * C < 2 ^ 31`; otherwise at most `2 ^ 31` threads along `x`
for a kernel that multiplies `ctaid.x` in 32 bits), is one-dimensional (`Kernel.oneD`), valid
(`Launch.valid`: every side of the grid and the block positive and within its limit, at most
1024 threads a block; `Grid.start` does not check it) and passes `fn`'s launch check against
`P`'s module with as many arguments as parameters (`Func.checkLaunch`: the block within the
kernel's launch limits). -/
def Kernel.launchOf (P : Program) (fn : Func) (L : Launch) : Bool :=
  Kernel.idxTest fn L && Kernel.oneD L && L.valid &&
    (fn.checkLaunch P.module L.block fn.params.length).toBool

/-- **The footprint of a kernel's loop-free paths**, computed from their summaries, for every
program `P`, function `fn` and list of paths: every parameter of `fn` has at most one `byval`
attribute, and only a pointer has one (`Kernel.byvalOne`), and the type of every first `byval`
attribute passes `Func.byvalPlaced` (its copy can be placed, it has no padding, `Layout.dense`,
and the semantics stores its values, `Layout.encodes`; a test of the types alone, at any
arguments: both checked before the paths are read); no
block of a path but the last exits with `phi`s,
and every `load` and `store` of every path's blocks is, through a 64-bit pointer of address
space 0 or 1, the one-index `getelementptr` on a buffer's pointer (a pointer parameter,
`Param.pointer`, or the first element of a buffer parameter's struct, `Param.buffer`, loaded
whole from its copy in the path's first block, `Kernel.bufParam`) at an index, the
one-dimensional global index at the stride `ntid.x` or at the kernel's literal stride
(`Kernel.fnStride`), the sign extension of its truncation or the `zext` of that index computed
in 32 bits (`Kernel.indexKey`), that a
branch the path took before bounds by a signed or unsigned comparison (`Kernel.guardBound`) with
a word parameter of width `w`, its `sext` or its `zext` (`Kernel.guardCount`) or with a literal
`c` of any
width `w` with `0 ≤ c < Kernel.countBound w tw` (`Kernel.guardConst`) and `c` times the
element's size below `2 ^ 63`, at an alignment that
divides the element's size (`Kernel.accOf`), or is a non-volatile `load` with no `!noundef`,
through a generic pointer, of a buffer parameter's copy inside its type's layout and aligned
there (`Kernel.copyLoad`); the buffers are the parameters accessed, in order of first access,
each read if a path loads it and written if one stores it, with extent the count (the word
parameter's value or the literal) times the element's size, in the space of its accesses; the
scalars are the word counts, each below `Kernel.countBound w tw` at its width `w`, `tw` the
width of its index's truncation (a literal is no scalar); the launch
test is `Kernel.launchOf P fn` (`Kernel.idxTest`: at most `C` threads a block and
`grid.x * C < 2 ^ 31` for a kernel with a literal stride `C`, otherwise at most `2 ^ 31` threads
for a kernel that computes the global index in 32 bits; the one-dimensional shape,
`Kernel.oneD`, `Launch.valid` and `fn`'s launch check). No buffer a path loads with
`!invariant.load` is written (`Kernel.footOf_inv`), and every branch of every path is on a
condition `Kernel.condDef` accepts (`Kernel.pathConds`, `Kernel.footOf_conds`), every obligation
of every block, each its summary records (`Summary.obls`) whatever the path's conditions are and
each of the conditions of its entry in the path, is one it reads as holding (`Kernel.pathObls`,
at the parameters of the scalars and of the buffers) and every store stores a defined value
(`Kernel.pathStores`, `Kernel.footOf_obls`). `none` for a parameter marked `byval` twice or a
non-pointer marked `byval`, any other effect, a `phi` exit before a path's last block, an access at
another index, in another space or none of whose guards reads (among them a literal below 0, at
least `2 ^ (w - 1)` or above `2 ^ (t - 1)` for a truncation to `t` bits), an access of width 0, an
access of a type that is no data type (`Kernel.dataTy`), a load of a copy at another type than its
own, misaligned in it or with `!noundef`, an access whose alignment does not divide its element's
size, two accesses of one buffer at different extents, alignments or spaces, a buffer loaded with
`!invariant.load` and written, a count whose parameter has `byval` (the start would install a
pointer to a copy in its register, not the word), a branch on a condition that may not be defined, a
node that reads a later node, an obligation the summary records or the path's entry lists that
`Kernel.oblOk` does not read as holding (among them a node's evaluation that may fault: a division
by a word that may be 0, an operation on a value that may be `poison` or `undef`), or a store of a
value that may be `poison` or `undef`.
A node that may fault is refused only through an obligation its summary records
(`Summary.obls`) or its path's entry lists: `footOf` reads the summaries it is given and
computes no obligation from the nodes, so a summary that omits the obligation is not refused
for it (`footOf_hand_udiv`, MojoProofTest/FootObl.lean: a hand-built summary of a `udiv` by 0
with no obligations is accepted). The block checker's summaries (`summarizeAt`) record, with
each node `SState.def` adds, the obligation that it evaluates. -/
def Kernel.footOf (P : Program) (fn : Func) (paths : List (List (Nat × List Cond × Summary))) :
    Option Kernel.Foot :=
  if !fn.params.all Kernel.byvalOne || !fn.byvalPlaced P.layout (fn.params.map fun _ => .undef)
  then none else
  match paths.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] p with
  | none => none
  | some accs =>
    match accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] with
    | none => none
    | some bufs =>
      let scalars := (accs.flatten.filterMap (·.2)).eraseDups
      if (bufs.all fun e => !(e.inv && e.writes)) &&
          (scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) &&
          (paths.all fun p => Kernel.pathConds P fn (p.length + 1) (scalars.map (·.param)) [] p) &&
          paths.all fun p => Kernel.pathObls P fn (p.length + 1) (scalars.map (·.param))
              (bufs.map (·.param)) [] p &&
            Kernel.pathStores P fn (p.length + 1) (scalars.map (·.param)) [] p then
        some ⟨bufs, scalars, Kernel.launchOf P fn⟩
      else none

/-- **What a footprint is made of**, for every program `P`, kernel `fn`, list of paths and
footprint `F` that `Kernel.footOf P fn paths` gives: the paths' accesses `accs`
(`Kernel.pathAccs`), whose buffers joined (`Kernel.addBuf`) are `F`'s buffers and whose scalars
without repeats are `F`'s; `F`'s launch test is `Kernel.launchOf P fn`; no buffer of `F` is
both loaded with `!invariant.load` and written; and every branch of every path is on a defined
condition (`Kernel.pathConds`) for the parameters of `F`'s scalars, each a parameter with no
`byval` attribute. -/
theorem Kernel.footOf_some {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) :
    ∃ accs, (paths.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] p) = some accs ∧
      accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] = some F.bufs ∧
      F.scalars = (accs.flatten.filterMap (·.2)).eraseDups ∧ F.launch = Kernel.launchOf P fn ∧
      (F.bufs.all fun e => !(e.inv && e.writes)) = true ∧
      (paths.all fun p =>
        Kernel.pathConds P fn (p.length + 1) (F.scalars.map (·.param)) [] p) = true ∧
      (F.scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) = true := by
  unfold Kernel.footOf at hF
  split at hF
  · cases hF
  split at hF
  · cases hF
  · rename_i accs h1
    split at hF
    · cases hF
    · rename_i bufs h2
      dsimp only at hF
      split at hF
      · rename_i hg
        cases hF
        simp only [Bool.and_eq_true] at hg
        exact ⟨accs, h1, h2, rfl, rfl, hg.1.1.1, hg.1.2, hg.1.1.2⟩
      · cases hF

/-- **No buffer loaded with `!invariant.load` is written**, for every program `P`, kernel `fn`,
list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: every buffer of `F` that
a path loads with `!invariant.load` (`Kernel.FootBuf.inv`) no path writes. LangRef makes such a
load's location unmodified while it is dereferenceable; a run that stores to it is outside
that promise, so the footprint refuses the kernel. -/
theorem Kernel.footOf_inv {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) : ∀ e ∈ F.bufs, e.inv = true → e.writes = false := by
  obtain ⟨-, -, -, -, -, hi, -, -⟩ := Kernel.footOf_some hF
  intro e he hinv
  have := List.all_eq_true.1 hi e he
  simp only [hinv, Bool.true_and, Bool.not_eq_true'] at this
  exact this

/-- **Every branch of a footprint's paths is on a condition `Kernel.condDef` accepts**, for every
program `P`, kernel `fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives:
each path `p` of the list passes `Kernel.pathConds` at its fuel and the parameters of `F`'s scalars.
-/
theorem Kernel.footOf_conds {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {p : List (Nat × List Cond × Summary)}
    (hp : p ∈ paths) :
    Kernel.pathConds P fn (p.length + 1) (F.scalars.map (·.param)) [] p = true := by
  obtain ⟨-, -, -, -, -, -, hc, -⟩ := Kernel.footOf_some hF
  exact List.all_eq_true.1 hc p hp

/-- **Every obligation and every store of a footprint's paths is read**, for every program `P`,
kernel `fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: each path `p`
of the list passes `Kernel.pathObls` (each block's nodes read only nodes before them, through
every operand their evaluation reads, and each obligation of each block, its summary's own
(`Summary.obls`) and its entry's conditions in the path, is an operand that evaluates without
a fault (to some value, `undef` and `poison` among them), a condition `Kernel.condDef` reads as
an `i1` word or the run of the block's effects: `Kernel.oblOk`) and
`Kernel.pathStores` (each store's value is defined: `Kernel.defV`) at its fuel, the
parameters of `F`'s scalars and, for `Kernel.pathObls`, those of `F`'s buffers. -/
theorem Kernel.footOf_obls {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {p : List (Nat × List Cond × Summary)}
    (hp : p ∈ paths) :
    Kernel.pathObls P fn (p.length + 1) (F.scalars.map (·.param)) (F.bufs.map (·.param)) [] p =
        true ∧
      Kernel.pathStores P fn (p.length + 1) (F.scalars.map (·.param)) [] p = true := by
  unfold Kernel.footOf at hF
  split at hF
  · cases hF
  split at hF
  · cases hF
  · split at hF
    · cases hF
    · dsimp only at hF
      split at hF
      · rename_i hg
        cases hF
        simp only [Bool.and_eq_true] at hg
        have := List.all_eq_true.1 hg.2 p hp
        simpa only [Bool.and_eq_true] using this
      · cases hF

/-- **A footprint's scalars are parameters with no `byval`**, for every program `P`, kernel `fn`,
list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: the parameter of each
scalar of `F` exists and has no `byval` attribute (`Param.byval?`), so the start installs the
caller's argument in its register (`Kernel.launchArgs_kept`) rather than a pointer to a copy of
it. -/
theorem Kernel.footOf_scalar {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {s : Kernel.FootScalar} (hs : s ∈ F.scalars) :
    ∃ p, fn.params[s.param]? = some p ∧ p.byval? = none := by
  obtain ⟨-, -, -, -, -, -, -, hb⟩ := Kernel.footOf_some hF
  have h := List.all_eq_true.1 hb s hs
  cases hp : fn.params[s.param]? with
  | none => rw [hp] at h; cases h
  | some p =>
    rw [hp] at h
    simp only [Option.any_some, Option.isNone_iff_eq_none] at h
    exact ⟨p, rfl, h⟩

/-- **The footprint's launch test is `Kernel.launchOf`**: for every program `P`, kernel `fn`,
list of paths and footprint `F` that `Kernel.footOf P fn paths` gives, `F.launch` is
`Kernel.launchOf P fn`. -/
theorem Kernel.footOf_launch {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) : F.launch = Kernel.launchOf P fn :=
  (Kernel.footOf_some hF).choose_spec.2.2.2.1

/-- **A footprint's paths exit without `phi`s before their last block**: for every program `P`,
kernel `fn`, list of paths, footprint that `Kernel.footOf P fn paths` gives and path `p` of the
list, no block of `p` but the last exits with `phi`s (`Exit.phi`, `Kernel.pathAccs_phi`): the
premise of `Kernel.isGidx_eval` and `Kernel.indexKey_eval` on the blocks of `p` before the
last. -/
theorem Kernel.footOf_phi {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {p : List (Nat × List Cond × Summary)}
    (hp : p ∈ paths) : ∀ b ∈ p.dropLast, ∀ x d e, b.2.2.exit ≠ .phi x d e := by
  obtain ⟨accs, h1, -⟩ := Kernel.footOf_some hF
  obtain ⟨_, ha⟩ := List.exists_mapM_eq_some_iff.1 ⟨accs, h1⟩ p hp
  exact Kernel.pathAccs_phi ha

/-- **The launch starts for a footprint's caller**: for every program `P`, kernel `fn`, list of
paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test
(`F.launch L`), arguments `args`, memory `m` of its caller's side (`Kernel.Foot.Pre`), address
choice `ch` and oracle, `Grid.start` returns a grid and contexts (`.ok`) if `fn` passes its check
against the module (`Func.check`), every global of the module is in address space 3 and either
has no initializer and is not `constant` or is initialized with `undef`, `fn` is the module's
`ptx_kernel` definition of its name (`Program.entry`, `hfn`) and each block of the shared memory
is individually placeable (`sharedFits`, `hsh`: the dynamic block and each `undef` global's
block, each tested on its own, not together, and no device capacity; the launch test does not
read `L.dynShared`), the last two by `rfl` at a concrete module and launch. It is
`Sym.Grid.start_ok_at` at the memories that keep `m`'s blocks (`Mem.KeepsBlocks`), its launch
check from `F.launch L` (`Kernel.footOf_launch`) and its argument premises from the fields of
`Kernel.Foot.Pre`. -/
theorem Kernel.Foot.Pre.start {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hP : F.Pre fn P.layout args m) (hf : fn.check P.module = .ok ())
    (hg : ∀ g ∈ P.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (ch : Nat → Nat) (oracle : Nat → Nat → Nat) (hfn : P.entry fn.name = some fn := by rfl)
    (hsh : sharedFits P.layout P.module.globals.toList L.dynShared = true := by rfl) :
    ∃ g c, Sem.Grid.start P fn L args m ch oracle = .ok (g, c) := by
  rw [Kernel.footOf_launch hF] at hL
  have hk : fn.checkLaunch P.module L.block args.length = .ok () := by
    rw [hP.arity]
    have h : (fn.checkLaunch P.module L.block fn.params.length).toBool = true := by
      simp only [Kernel.launchOf, Bool.and_eq_true] at hL
      exact hL.2
    revert h
    cases fn.checkLaunch P.module L.block fn.params.length with
    | ok u => intro _; rfl
    | error _ => intro h; cases h
  exact Sym.Grid.start_ok_at (R := m.KeepsBlocks) ch oracle hf hk hP.closed hg
    (fun h hk => Mem.KeepsBlocks.allocNext h hk) (Mem.KeepsBlocks.refl m)
    (fun p v hq t ht => by obtain ⟨bs, he, -⟩ := hP.byval p v hq t ht; simp [he])
    (fun p v hq hn m' hm' => ⟨v, hP.attrs p v hq hn m' hm'⟩) hP.placed hfn hsh hP.typed

/-- **A parameter with no `byval` type has no `byval` attribute**: for every parameter `p` whose
`Param.byval?` is `none`, no attribute of `p` is `byval(T)`, for any `T`. -/
theorem Kernel.byval_none {p : Param} (h : p.byval? = none) :
    ∀ t, Attr.ty "byval" t ∉ p.attrs := by
  intro t ht
  have h' : p.attrs.findSome? (fun | .ty "byval" t => some t | _ => none) = none := h
  have := List.findSome?_eq_none_iff.1 h' _ ht
  simp at this

/-- **A parameter's `byval` type is one of its attributes**: for every parameter `p` whose
`Param.byval?` is `t`, `byval(t)` is an attribute of `p`. -/
theorem Kernel.byval_some {p : Param} {t : Ty} (h : p.byval? = some t) :
    Attr.ty "byval" t ∈ p.attrs := by
  have h' : p.attrs.findSome? (fun | .ty "byval" t => some t | _ => none) = some t := h
  obtain ⟨a, ha, he⟩ := List.exists_of_findSome?_eq_some h'
  split at he
  · cases he
    exact ha
  · cases he

/-- **The start installs an argument its attributes keep**: for every layout, memory `m`, thread
number, kernel `fn`, arguments `args` and address choice for which `launchArgs` returns memory
`m'` and values `vs`, and every position `i` whose parameter `p` has no `byval` attribute and
whose argument `v` the attributes of `p` give back on every memory that keeps `m`'s blocks
(`withAttrs`, `Mem.KeepsBlocks`; `Kernel.Foot.Pre`'s field `attrs`), the value at `i` of `vs` is
`v` itself. `Sym.launchArgs_byval` says only that `withAttrs` gives it on some memory; here the
fold's memories keep `m`'s blocks (`Mem.KeepsBlocks.allocNext`). -/
theorem Kernel.launchArgs_kept {l : Layout} {m m' : Mem} {n : Nat} {fn : Func}
    {args vs : List Val} {ch : Nat → Nat} (h : launchArgs l m n fn args ch = .ok (m', vs))
    {i : Nat} {p : Param} {v : Val} (hp : fn.params[i]? = some p) (hv : args[i]? = some v)
    (hn : p.byval? = none)
    (ha : ∀ m₁ : Mem, m.KeepsBlocks m₁ → withAttrs l m₁ p.ty p.attrs v = .ok v) :
    vs[i]? = some v := by
  unfold launchArgs at h
  split at h
  swap
  · cases h
  have hi : i < (fn.params.zip args).length := by
    rw [List.length_zip]
    exact Nat.lt_min.2 ⟨(List.getElem?_eq_some_iff.1 hp).1, (List.getElem?_eq_some_iff.1 hv).1⟩
  refine (foldlM_zipIdx_inv (P := fun j (r : Mem × List Val) => m.KeepsBlocks r.1 ∧
      r.2.length = j ∧ (i < j → r.2[i]? = some v)) (fn.params.zip args)
    (fun j pv r r' hpv hs hr => ?_) h
    ⟨Mem.KeepsBlocks.refl m, rfl, fun h => absurd h (Nat.not_lt_zero i)⟩).2.2 hi
  obtain ⟨m1, acc⟩ := r
  obtain ⟨q, u⟩ := pv
  obtain ⟨hk, hlen, hr⟩ := hr
  dsimp only at hk hlen hr
  obtain ⟨hq, hu⟩ := List.getElem?_zip_eq_some.1 hpv
  dsimp only at hq hu
  simp only [bind, Except.bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw] at hs
  split at hs
  · rename_i t ht
    have ht' : q.byval? = some t := ht
    split at hs
    · split at hs
      · cases hs
      · rename_i w hw
        obtain ⟨m2, d⟩ := w
        cases hs
        refine ⟨Mem.KeepsBlocks.allocNext hw hk, by simp [hlen], fun hij => ?_⟩
        have hj : i < j := by
          rcases Nat.lt_succ_iff_lt_or_eq.1 hij with hj | hj
          · exact hj
          · subst hj
            rw [hp] at hq
            cases hq
            rw [hn] at ht'
            cases ht'
        dsimp only
        rw [List.getElem?_append_left (by omega)]
        exact hr hj
    · cases hs
  · split at hs
    · cases hs
    · rename_i w hw
      cases hs
      refine ⟨hk, by simp [hlen], fun hij => ?_⟩
      dsimp only
      rcases Nat.lt_succ_iff_lt_or_eq.1 hij with hj | hj
      · rw [List.getElem?_append_left (by omega)]
        exact hr hj
      · subst hj
        rw [hp] at hq
        rw [hv] at hu
        cases hq
        cases hu
        rw [ha m1 hk] at hw
        cases hw
        rw [List.getElem?_append_right (by omega), hlen, Nat.sub_self]
        rfl

/-- **The start's threads, with an invariant of the memories their arguments are made from.**
For every program, kernel `fn`, launch, arguments, memory `m`, address choice `ch`, oracle and
property `R` of memories that every launch allocation that succeeds keeps (`Mem.allocNext`) and
that holds at `m`, whose start gives grid `g`, with `fn` the module's `ptx_kernel` definition of
its name (`Program.entry`, by `rfl` at a concrete module): every thread `k` of `g` runs at the
start of `fn` (`Thread.start`) with the arguments `launchArgs` makes for thread `k` from a memory
of `R`, with thread `k`'s address choices. `Sym.Grid.start_args` with the invariant: the start
makes the shared memory and each thread's copies by `Mem.allocNext` alone. -/
theorem Kernel.start_args_at {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    {R : Mem → Prop}
    (hR : ∀ {m m' : Mem} {space size align : Nat} {live readOnly : Bool} {owner : Owner}
      {addr gaddr : Nat} {init : List MemByte} {d : Nat},
      m.allocNext prog.layout space size align live readOnly owner addr gaddr init =
        .ok (m', d) → R m → R m')
    (hm : R m) (h : Grid.start prog fn L args m ch oracle = .ok (g, c))
    (hfn : prog.entry fn.name = some fn := by rfl) :
    ∀ k < g.threads.size, ∃ m₁ m₂ ws t, R m₁ ∧
      launchArgs prog.layout m₁ k fn args (fun i => ch (Nat.pair 0 (Nat.pair k i))) =
        .ok (m₂, ws) ∧ Thread.start fn ws = .ok t ∧ g.threads[k]? = some (.run t) := by
  unfold Grid.start at h
  simp only [bind, Except.bind, hfn] at h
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
  have hp1 := foldlM_inv (P := fun r : Mem × List (List (String × Ptr)) => R r.1)
    (fun r k r' hs hr => by
      simp only [pure, Except.pure] at hs
      split at hs
      · cases hs
      · rename_i v hv
        cases hs
        exact shared_inv hR hv hr) _ _ h1 hm
  split at h
  · cases h
  rename_i v2 h2
  cases h
  rw [List.range_eq_range'] at h2
  have I := foldlM_range'_inv (P := fun i (r : Mem × Array Status) => R r.1 ∧
      r.2.size = i ∧ ∀ k < i,
      ∃ m₁ m₂ ws t, R m₁ ∧
        launchArgs prog.layout m₁ k fn args (fun j => ch (Nat.pair 0 (Nat.pair k j))) =
        .ok (m₂, ws) ∧ Thread.start fn ws = .ok t ∧ r.2[k]? = some (.run t))
    (fun i r r' hs hr => by
      obtain ⟨m1, ts⟩ := r
      obtain ⟨hpos, hsz, hr⟩ := hr
      dsimp only at hpos hsz hr
      simp only [pure, Except.pure] at hs
      split at hs
      · cases hs
      · rename_i v hv
        split at hs
        · cases hs
        · rename_i t ht
          cases hs
          refine ⟨launchArgs_inv hR hv hpos, by simp [hsz], fun k hk => ?_⟩
          by_cases hki : k < i
          · obtain ⟨m₁, m₂, ws, t', h0, h1, h2, h3⟩ := hr k hki
            refine ⟨m₁, m₂, ws, t', h0, h1, h2, ?_⟩
            rw [Array.getElem?_push, ite_eq_right (by omega)]
            exact h3
          · obtain rfl : k = i := by omega
            refine ⟨m1, v.1, v.2, t, hpos, hv, ht, ?_⟩
            rw [Array.getElem?_push, ite_eq_left hsz.symm])
    _ 0 _ h2 ⟨hp1, rfl, fun k hk => absurd hk (Nat.not_lt_zero k)⟩
  rw [Nat.zero_add] at I
  intro k hk
  exact I.2.2 k (by rw [← I.2.1]; exact hk)

/-- **The start installs each scalar's argument in its register**: for every program `P`, kernel
`fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, arguments `args` and
memory `m` of its caller's side (`Kernel.Foot.Pre`), launch, address choice and oracle whose
start gives grid `g`, with `fn` the module's `ptx_kernel` definition of its name: every thread
of `g` runs with one frame `f`, and for every scalar `s` of `F` and register `r` that names its
parameter (`Kernel.paramOf`), the argument is a word `v` of `s`'s width below its bound (the
field `scalars`) and `r` holds `v` in `f`. The scalar's parameter has no `byval`
(`Kernel.footOf_scalar`), so the start installs its argument there (`Kernel.launchArgs_kept`,
at the memories that keep `m`'s blocks, `Kernel.start_args_at`, and `Thread.start_regs`). It is
the premise on the count's registers of `Kernel.guardCount_lt` at the start's frame. -/
theorem Kernel.Foot.Pre.scalar_regs {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c))
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∀ k < g.threads.size, ∃ t f, g.threads[k]? = some (.run t) ∧ t.frames = [f] ∧
      ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
        ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
          f.regs r = some (.bits s.width v) := by
  intro k hk
  obtain ⟨m₁, m₂, ws, t, hk₁, hl, ht, hg⟩ :=
    Kernel.start_args_at (R := m.KeepsBlocks) (fun h hk => Mem.KeepsBlocks.allocNext h hk)
      (Mem.KeepsBlocks.refl m) h hfn k hk
  obtain ⟨f, hf, hr⟩ := Thread.start_regs ht
  refine ⟨t, f, hg, hf, fun s hs r hq => ?_⟩
  obtain ⟨p, hp, hn⟩ := Kernel.footOf_scalar hF hs
  obtain ⟨v, hv, hvb⟩ := hP.scalars s hs
  obtain ⟨hlt, hname, hbefore⟩ := List.findIdx?_eq_some_iff_getElem.1 hq
  have hpe : fn.params[s.param] = p := by
    rw [List.getElem?_eq_some_iff] at hp
    exact hp.2
  have hpn : p.name = some r := by
    rw [← hpe]
    simpa using hname
  have htake : (fn.params.take s.param).all (·.name != some r) = true := by
    rw [List.all_eq_true]
    intro x hx
    obtain ⟨j, hj, rfl⟩ := List.getElem_of_mem hx
    rw [List.length_take] at hj
    have hjs : j < s.param := by omega
    have := hbefore j hjs
    simpa [List.getElem_take] using this
  have hmem : (p, Val.bits s.width v) ∈ fn.params.zip args :=
    List.mem_of_getElem? (List.getElem?_zip_eq_some.2 ⟨hp, hv⟩)
  have hw := Kernel.launchArgs_kept hl hp hv hn fun m' hm' =>
    hP.attrs p _ hmem (Kernel.byval_none hn) m' (hk₁.trans hm')
  exact ⟨v, hv, hvb, hr s.param p _ r hp hpn htake hw⟩

/-- **The start installs each scalar's word in its register**: `Kernel.Foot.Pre.scalar_regs`
without the argument: every thread of `g` runs with one frame `f`, and every register `r` that
names the parameter of a scalar of `F` holds a word in `f`. It is the premise on the registers
of `Kernel.defd_eval` and `Kernel.condDef_eval` at the start's frame, for the parameters of
`F`'s scalars. -/
theorem Kernel.Foot.Pre.regs {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c))
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∀ k < g.threads.size, ∃ t f, g.threads[k]? = some (.run t) ∧ t.frames = [f] ∧
      ∀ r q, Kernel.paramOf fn r = some q → (F.scalars.map (·.param)).contains q = true →
        ∃ w b, f.regs r = some (.bits w b) := by
  intro k hk
  obtain ⟨t, f, h1, h2, h3⟩ := Kernel.Foot.Pre.scalar_regs hF hP h hfn k hk
  refine ⟨t, f, h1, h2, fun r q hq hc => ?_⟩
  obtain ⟨s, hs, rfl⟩ : ∃ s ∈ F.scalars, s.param = q := by
    simpa using hc
  obtain ⟨v, -, -, hv⟩ := h3 s hs r hq
  exact ⟨s.width, v, hv⟩

end MojoProof.Sym
