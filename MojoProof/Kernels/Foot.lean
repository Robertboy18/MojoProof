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
  each `byval(T)` one a `T`, the attributes of each other one giving the argument itself on
  every memory that keeps the caller's blocks, every copy placed: `Func.byvalPlaced`), each
  buffer's argument names a live global buffer of the extent's value (`Mem.Buffer`, read-only
  unless a path writes it) whose bytes do not wrap (`Mem.Fits`), the buffers are distinct
  blocks, each scalar is a word of its width below its bound, the extent of each buffer a path
  reads is data (`Mem.DataBytes`), and each extent is below the sign bit of its space's
  pointers at addresses there that do not wrap (`nowrap`, `Mem.FitsIn`).
* `Sym.Kernel.countBound w tw`: a count's bound at its width `w` and its index's truncation
  width `tw`, below `2 ^ (w - 1)` and at most `2 ^ (t - 1)` (`Sym.Kernel.countBound_lt`).
* `Sym.Kernel.footOf P fn paths`: the footprint of a kernel's loop-free paths, computed from
  their summaries (the pattern it accepts is in its docstring); `none` for every path it does
  not read. It reads an access's index only as the one-dimensional global index
  `block_idx.x * block_dim.x + thread_idx.x` (`Sym.Kernel.isGidx`), each special register a
  call whose declaration's return attributes keep every word of a valid launch
  (`Sym.Kernel.isSreg`); at every valid launch such a call's node evaluates to the thread's
  register word (`Sym.Kernel.isSreg_eval`). Its launch test is
  `Sym.Kernel.launchOf P fn`, the one-dimensional shape, `Launch.valid` and the kernel's launch
  check (`Sym.Kernel.footOf_launch`); `Sym.Kernel.Foot.launch_valid` reads it back. No block
  of a path it reads but the last exits with `phi`s (`Sym.Kernel.pathAccs_phi`,
  `Sym.Kernel.footOf_phi`). Each access's width is `Layout.stored`, what `Mem.load` and
  `Mem.store` access; each load of a buffer is at a data type (`Sym.Kernel.dataTy`), at which
  data bytes decode to a defined value (`Sym.Kernel.dataTy_decode`, `Sym.Kernel.dataTy_load`);
  each load of a copy is whole, at the copy's type (`Sym.Kernel.copyLoad_whole`); no buffer a
  path loads with `!invariant.load` is written (`Sym.Kernel.footOf_inv`); and every branch of
  every path is on a condition `Sym.Kernel.condDef` reads as defined (`Sym.Kernel.pathConds`,
  `Sym.Kernel.footOf_conds`); each scalar is a parameter with no `byval`
  (`Sym.Kernel.footOf_scalar`). `Sym.Kernel.footOf_some` gives each part of what it computed.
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
* `Sym.Kernel.Foot.index_word` and `Sym.Kernel.Foot.index_in`: at every launch of a footprint's
  launch test, the IR's global index of each thread (the operations `isGidx` reads, on the words
  of its special registers) is the thread's number, below `2 ^ 42`; below a count under the sign
  bit of the index's truncation, the truncation and its sign extension give it back, and its
  element is inside the count's elements and aligned in them; two threads' elements are apart.
  `Sym.Kernel.Foot.index_nowrap`: below the count, at an extent of `nowrap`, the element's
  offset passes the checks of a `getelementptr inbounds`, `nusw` or `nuw` (`gepPtr`), at each
  buffer of a footprint's caller (`Sym.Kernel.Foot.Pre.gep_nowrap`); there the `getelementptr`
  of an index below the count from the buffer's block, and an access's `getelementptr` node on
  them, are the element's pointer at every memory of the caller's shape at the block
  (`Sym.Kernel.Foot.Pre.gep_eq`, `Sym.Kernel.Foot.Pre.gep_node`).
* `Sym.Kernel.nodeOf_lastWith`, `Sym.Kernel.isGidx_eval` and `Sym.Kernel.indexKey_eval`:
  along a path whose blocks exit without `phi`s, an operand with a value has the value of the
  node `Kernel.nodeOf` gives, on the values of the nodes before it in its block; an operand
  that `isGidx` reads as the global index, when it has a value at the entry valuation of the
  path's last block, has the thread's number as its i64 word, at every launch of a footprint's
  launch test and every valuation of the thread; and so has an index that `Kernel.indexKey`
  reads, the sign extension of a truncation to `t` bits of the global index, for a thread
  number below `2 ^ (t - 1)` (on every valuation, not only along a run).
* `Sym.Kernel.defd_eval` and `Sym.Kernel.condDef_eval`: along such a path, on a valuation whose
  registers of the footprint's scalar parameters hold words, an operand `Sym.Kernel.defd` reads
  as defined has a word as its value when it has one, and a condition that `Kernel.condDef`
  reads, an `i1` word: the branch on it is no undefined behavior.
* `Sym.Kernel.keyOf_lastWith`, `Sym.Kernel.slt_sext_lt` and `Sym.Kernel.guardCount_lt`: along
  such a path two operands of one key (`Kernel.keyOf`) have one value, and a guard that
  `Kernel.guardCount` reads, taken as true, bounds the thread's number by its count, when the
  count's registers hold a word below its sign bit.

The rest of the link from the summaries' operands to these values along a run (the run's
valuations along a path its `lastWith` ones, whose registers at the path's start are the start
frame's, and each access of a run along a path inside its buffer's extent), and the theorem from
`Kernel.Foot.Pre` to `Kernel.Safe`, are not here.
vector_addition's footprint computed by `footOf`, and a launch, arguments and memory of its
`Kernel.Foot.Pre` at each of two launches, are in MojoProofTest/Foot.lean.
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
(`arity`), the argument of every `byval(T)` parameter encodes as a `T` (`byval`), the attributes
of every other parameter give its argument itself on every memory that keeps `m`'s blocks
(`attrs`, `withAttrs`, `Mem.KeepsBlocks`: the memories at which the start reads them), and every
`byval` copy can be placed (`placed`, `Func.byvalPlaced`); each buffer's
argument names a block that is a live global buffer of its extent's value at its alignment,
read-only unless a path writes it (`Mem.Buffer`), whose first extent bytes have generic
addresses that do not wrap (`Mem.Fits`); the buffers' blocks are distinct; each scalar is a word
of its width below its bound; the extent of each buffer a path reads is data
(`Mem.DataBytes`); and each buffer's extent is below the sign bit of the pointers of its
accesses' space, at addresses in that space that do not wrap (`nowrap`, `Mem.FitsIn`: the
checks of a `getelementptr inbounds` or `nusw` on its offsets, `Kernel.Foot.index_nowrap`). It
says nothing of the data's values. -/
structure Kernel.Foot.Pre (F : Kernel.Foot) (fn : Func) (l : Layout) (args : List Val) (m : Mem) :
    Prop where
  /-- Builds the caller's side of a footprint from its ten fields. -/
  mk ::
  /-- `m` is closed for the arguments. -/
  closed : m.Closed args
  /-- As many arguments as parameters. -/
  arity : args.length = fn.params.length
  /-- The argument of every `byval(T)` parameter encodes as a `T`. -/
  byval : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t, Attr.ty "byval" t ∈ p.attrs →
    (l.encode t v).isSome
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

/-- **The parameter whose argument names a buffer**, for a base operand `v` of the block heading
`ctx`: the parameter `i` when `v` is the first element (`extractvalue … 0`) of a `load` through
the copy of the buffer parameter `i` (`Param.buffer`: `byval` of a struct whose first field is a
pointer, as Mojo passes a `LayoutTensor`), or `v` is the pointer parameter `i` itself
(`Param.pointer`); `none` otherwise. Both are what `Kernel.argBlock` reads. -/
def Kernel.bufParam (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) : Option Nat :=
  match Kernel.resolve fuel ctx v with
  | some (.inl r) => (Kernel.paramOf fn r).filter (fun i => fn.params[i]?.any Param.pointer)
  | some (.inr _) => match Kernel.nodeOf fuel ctx v with
    | some (ctx₁, .extract [0] a) => match Kernel.nodeOf fuel ctx₁ a with
      | some (ctx₂, .load _ _ p) => match Kernel.resolve fuel ctx₂ p with
        | some (.inl r) => (Kernel.paramOf fn r).filter (fun i => fn.params[i]?.any Param.buffer)
        | _ => none
      | _ => none
    | _ => none
  | none => none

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

/-- **Whether an operand is the one-dimensional global index along a path**: operand `v` of the
block heading `ctx` is the 64-bit `add` of the 64-bit `mul` of the `zext` of `ctaid.x` by the
`sext` of `ntid.x`, and the `zext` of `tid.x` (`Kernel.isSreg`), each to 64 bits, with every
flag: the IR of `block_idx.x * block_dim.x + thread_idx.x`, in that order of operands
(`Launch.index_ops`). -/
def Kernel.isGidx (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) : Bool :=
  match Kernel.nodeOf fuel ctx v with
  | some (c₁, .bin .add _ 64 p t) =>
    (match Kernel.nodeOf fuel c₁ p with
      | some (c₂, .bin .mul _ 64 b n) =>
        (match Kernel.nodeOf fuel c₂ b, Kernel.nodeOf fuel c₂ n with
          | some (c₃, .cast .zext 64 b'), some (c₄, .cast .sext 64 n') =>
            Kernel.isSreg P fn fuel c₃ b' .ctaid && Kernel.isSreg P fn fuel c₄ n' .ntid
          | _, _ => false)
      | _ => false) &&
    (match Kernel.nodeOf fuel c₁ t with
      | some (c₅, .cast .zext 64 t') => Kernel.isSreg P fn fuel c₅ t' .tid
      | _ => false)
  | _ => false

/-- **An index's key with a sign extension of its truncation left out**, and the truncation's
width, for an index that is the one-dimensional global index (`Kernel.isGidx`): the key
(`Kernel.keyOf`) of `x` and `some t` when the index `v` is the `sext` to 64 bits of `trunc x`
with the truncation to `t` bits and `x` the global index, the key of `v` and `none` when `v` is
the global index itself, and `none` otherwise (an index the global index does not give, which
may be negative). -/
def Kernel.indexKey (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary) (v : SVal) :
    Option ((Nat ⊕ (Nat × SVal)) × Option Nat) :=
  let self := if Kernel.isGidx P fn fuel ctx v then (Kernel.keyOf fuel ctx v).map (·, none)
    else none
  match Kernel.nodeOf fuel ctx v with
  | some (ctx₁, .cast .sext 64 a) => match Kernel.nodeOf fuel ctx₁ a with
    | some (ctx₂, .cast .trunc t x) =>
      if Kernel.isGidx P fn fuel ctx₂ x then (Kernel.keyOf fuel ctx₂ x).map (·, some t) else none
    | _ => self
  | _ => self

/-- **The count a guard bounds an index by**: for a condition `c` of the block heading `ctx` that
the path takes as true, the parameter `q` and its width `w` when `c` is `icmp slt x b` with `x`'s
key `k` and `b` the sign extension of the word parameter `q` of width `w` (`x < n` for the count
`n`); `none` otherwise. -/
def Kernel.guardCount (fn : Func) (fuel : Nat) (k : Nat ⊕ (Nat × SVal))
    (g : List Summary × SVal) : Option (Nat × Nat) :=
  match Kernel.nodeOf fuel g.1 g.2 with
  | some (ctx₁, .icmp .slt _ x b) =>
    if Kernel.keyOf fuel ctx₁ x = some k then
      match Kernel.nodeOf fuel ctx₁ b with
      | some (ctx₂, .cast .sext _ n) => match Kernel.resolve fuel ctx₂ n with
        | some (.inl r) => (Kernel.paramOf fn r).bind fun q => match fn.params[q]? with
          | some ⟨.int w, _, _⟩ => some (q, w)
          | _ => none
        | _ => none
      | _ => none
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
takes as true before it, a load with `!invariant.load` when `inv`: when `sp` is 0 (generic) or 1
(global, the space of a buffer's block, `Mem.Buffer`; in another space `Mem.addr` gives the block no
address), `t`'s width (`Layout.stored`, the bytes `Mem.load` and `Mem.store` access: an aggregate's
allocation size, not its store size, which is 0) is positive, a load's type is a data type
(`Kernel.dataTy`: data bytes decode to a defined value of it, `Kernel.dataTy_decode`), the access
has an alignment `a` that divides that width (so every element's address is as aligned as the
buffer's) and `p` is the one-index `getelementptr` on a pointer of space `sp` of an element of that
size on the base of a buffer's parameter (`Kernel.bufParam`) at an index, the one-dimensional global
index or the sign extension of its truncation, whose key (`Kernel.indexKey`) a guard of `gs` bounds
by a word parameter `q` of width `w` (`Kernel.guardCount`), the buffer of that parameter with extent
`q`'s value times the size at alignment `a` in space `sp`, loaded with `!invariant.load` when `inv`,
and the scalar `q` of width `w` below `Kernel.countBound w tw`, for `tw` the width of the index's
truncation (`none` when it has none): the guard compares signed, and below that bound the truncation
and its sign extension give each index below the count back (`Kernel.intCast_sext_trunc`,
`Kernel.countBound_lt`); `none` otherwise. -/
def Kernel.accOf (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary)
    (gs : List (List Summary × SVal)) (st inv : Bool) (t : Ty) (sp : Nat) (al : Option Nat)
    (p : SVal) : Option (Kernel.FootBuf × Kernel.FootScalar) := do
  let a ← al
  guard (sp = 0 ∨ sp = 1)
  let (ctx₁, nd) ← Kernel.nodeOf fuel ctx p
  let .gep glbl gpc base idx := nd | none
  let some ⟨_, .gep _ src (.mk (.ptr gsp) _) _, _⟩ := fn.stmtAt glbl gpc | none
  guard (gsp = sp)
  let size := P.layout.stored t
  guard (0 < size)
  guard (st || Kernel.dataTy t)
  guard (P.layout.size src = size)
  guard (size % a = 0)
  let i ← Kernel.bufParam fn fuel ctx₁ base
  let (k, tw) ← Kernel.indexKey P fn fuel ctx₁ idx
  let (q, w) ← gs.findSome? (Kernel.guardCount fn fuel k)
  some (⟨i, .mul (.word q) (.const size), a, !st, st, sp, inv⟩, ⟨q, w, Kernel.countBound w tw⟩)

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
alignment). -/
def Kernel.copyLoad (l : Layout) (q : Param) (t : Ty) (sp : Nat) (al : Option Nat)
    (md : List (String × Nat)) : Bool :=
  sp == 0 && !md.any (·.1 == "noundef") && q.buffer && match q.byval?, al with
    | some T, some a => decide (t = T) && l.align T % a == 0
    | _, _ => false

/-- **A load a copy check accepts reads the whole copy at its type**, for every layout, parameter
`q`, type `t`, space, alignment and metadata that `Kernel.copyLoad` accepts: `q`'s `byval` type
is `t`, the space is 0, the load has no `!noundef`, and its alignment divides `t`'s. The bytes it
reads are the start's encoding of the argument at `t` (`launchArgs`, `Layout.encode`); that they
decode back is the round trip of `Layout.encode` and `Layout.decode`, at vector_addition's copies
by evaluation (MojoProofTest/Foot.lean, `vadd_copy_decode`). -/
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
      rintro ⟨⟨⟨h1, h2⟩, -⟩, rfl, h3⟩
      exact ⟨rfl, h1, h2, a, rfl, h3⟩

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

/-- **An effect's access**, for effect `e` of the block heading `ctx` with the conditions `gs`
taken before it: `some none` for a non-volatile `load` through a buffer parameter's copy inside
its type's layout, aligned there, through a generic pointer and with no `!noundef`
(`Kernel.copyLoad`; the start's copy, no buffer of the footprint), `some (some a)` for a `load`
or `store` that `Kernel.accOf` reads, at the space of its pointer, and `none` for every other
effect (an `alloca`, a lifetime marker, another access, a load of a copy at another type than
its own, misaligned in it, of another space or with `!noundef`). A buffer's load is marked with
`!invariant.load` when its metadata has the attachment. -/
def Kernel.effAcc (P : Program) (fn : Func) (fuel : Nat) (ctx : List Summary)
    (gs : List (List Summary × SVal)) : SEff → Option (Option (Kernel.FootBuf × Kernel.FootScalar))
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

/-- The condition a block's exit takes as true along a path, when the next block of the path is
`next`: `c` for a branch `.cond c d e` or `.phi c d e` with `next = d ≠ e`; none otherwise. -/
def Kernel.taken (x : Exit) (next : Option Nat) : Option SVal :=
  match x, next with
  | .cond c d e, some n | .phi c d e, some n => if n = d ∧ d ≠ e then some c else none
  | _, _ => none

/-- **The accesses of a path**, for the summaries `pre` of the blocks before (the latest first)
and the conditions `gs` they take as true: each block's effects' accesses (`Kernel.effAcc`), in
order; `none` if an effect is none that `Kernel.effAcc` reads, or a block before the last exits
with `phi`s (`Exit.phi`: the registers its successor's `phi`s set are not followed by
`Kernel.chaseReg`, whose reading of a path, `Kernel.chaseReg_lastWith`, asks for none;
`Kernel.pathAccs_phi`). -/
def Kernel.pathAccs (P : Program) (fn : Func) (fuel : Nat) :
    List Summary → List (List Summary × SVal) → List (Nat × List Cond × Summary) →
      Option (List (Kernel.FootBuf × Kernel.FootScalar))
  | _, _, [] => some []
  | pre, gs, (_, _, S) :: rest =>
    if rest ≠ [] ∧ (S.exit matches .phi ..) then none else do
    let here ← S.effs.mapM (Kernel.effAcc P fn fuel (S :: pre) gs)
    let gs' :=
      gs ++ ((Kernel.taken S.exit (rest.head?.map (·.1))).map fun c => (S :: pre, c)).toList
    let more ← Kernel.pathAccs P fn fuel (S :: pre) gs' rest
    some (here.filterMap id ++ more)

/-- **A path whose accesses are read exits without `phi`s before its last block**: for every
program, kernel, fuel, summaries before, conditions and path whose accesses `Kernel.pathAccs`
reads, no block of the path but the last exits with `phi`s (`Exit.phi`): the premise of
`Kernel.chaseReg_lastWith` and `Kernel.resolve_lastWith` on the blocks before the last. -/
theorem Kernel.pathAccs_phi {P : Program} {fn : Func} {fuel : Nat} :
    ∀ {pre : List Summary} {gs : List (List Summary × SVal)}
      {ps : List (Nat × List Cond × Summary)} {accs : List (Kernel.FootBuf × Kernel.FootScalar)},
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

/-- **Whether an operand is a defined word**, for the summaries `sc` of the footprint's scalars'
parameters, at depth `d`, of the block heading `ctx`: an integer constant, or (at a positive
depth) the one-dimensional global index (`Kernel.isGidx`), a register no block of the path sets
that is a parameter of `sc` (a footprint scalar, a word of its width by `Kernel.Foot.Pre`'s
field `scalars`), or an integer cast of a defined word at the depth below. On a valuation whose
such parameters' registers hold words, each has a word as its value when it has one
(`Kernel.defd_eval`): an operand that may be `poison` or `undef` (a parameter that is no scalar,
a loaded value, an operation with flags) is not one. -/
def Kernel.defd (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    Nat → List Summary → SVal → Bool
  | 0, _, v => (v matches .int _ _)
  | d + 1, ctx, v => (v matches .int _ _) || Kernel.isGidx P fn fuel ctx v ||
    (match Kernel.resolve fuel ctx v with
      | some (.inl r) => ((Kernel.paramOf fn r).map sc.contains).getD false
      | _ => false) ||
    (match Kernel.nodeOf fuel ctx v with
      | some (ctx₁, .cast _ _ a) => Kernel.defd P fn fuel sc d ctx₁ a
      | _ => false)

/-- **Whether a branch's condition is defined**, for the parameters `sc` of the footprint's
scalars, of the block heading `ctx`: the constant `i1` (an unconditional branch written as a
condition), or an integer `icmp` of two defined words (`Kernel.defd`, at depth 8), whose value
when it has one is an `i1` word (`Kernel.condDef_eval`): a branch on it is neither on `poison` nor
on `undef` (undefined behavior, LangRef's `br`) nor on a value that is not an `i1`. -/
def Kernel.condDef (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) (ctx : List Summary)
    (c : SVal) : Bool :=
  (match c with
    | .int w _ => w == 1
    | _ => false) ||
  match Kernel.nodeOf fuel ctx c with
  | some (ctx₁, .icmp _ _ a b) =>
    Kernel.defd P fn fuel sc 8 ctx₁ a && Kernel.defd P fn fuel sc 8 ctx₁ b
  | _ => false

/-- **Whether every branch of a path is on a defined condition**, for the parameters `sc` of the
footprint's scalars and the summaries `pre` of the blocks before (the latest first): the
condition of each block's two-way exit (`Exit.cond`, `Exit.phi`) is defined in the block
(`Kernel.condDef`). -/
def Kernel.pathConds (P : Program) (fn : Func) (fuel : Nat) (sc : List Nat) :
    List Summary → List (Nat × List Cond × Summary) → Bool
  | _, [] => true
  | pre, (_, _, S) :: rest =>
    (match S.exit with
      | .cond c _ _ | .phi c _ _ => Kernel.condDef P fn fuel sc (S :: pre) c
      | _ => true) && Kernel.pathConds P fn fuel sc (S :: pre) rest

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

/-- **A footprint's launch test**, for every program `P` and kernel `fn`: the launch is
one-dimensional (`Kernel.oneD`), valid (`Launch.valid`: every side of the grid and the block
positive and within its limit, at most 1024 threads a block; `Grid.start` does not check it) and
passes `fn`'s launch check against `P`'s module with as many arguments as parameters
(`Func.checkLaunch`: the block within the kernel's launch limits). -/
def Kernel.launchOf (P : Program) (fn : Func) (L : Launch) : Bool :=
  Kernel.oneD L && L.valid && (fn.checkLaunch P.module L.block fn.params.length).toBool

/-- **The footprint of a kernel's loop-free paths**, computed from their summaries, for every
program `P`, function `fn` and list of paths: no block of a path but the last exits with `phi`s,
and every `load` and `store` of every path's blocks is, through a pointer of address space 0 or
1, the one-index `getelementptr` on a buffer's pointer (a pointer parameter, `Param.pointer`, or
the first element of a buffer parameter's struct, `Param.buffer`) at an index, the
one-dimensional global index or the sign extension of its truncation (`Kernel.indexKey`), that a
branch the path took before bounds by a signed comparison with a word parameter at an alignment
that divides the element's size (`Kernel.accOf`), or is a non-volatile `load` with no
`!noundef`, through a generic pointer, of a buffer parameter's copy inside its type's layout and
aligned there (`Kernel.copyLoad`); the buffers are the parameters accessed, in order of first
access, each read if a path loads it and written if one stores it, with extent the count times
the element's size, in the space of its accesses; the scalars are the counts, each below
`Kernel.countBound w tw` at its width `w`, `tw` the width of its index's truncation; the launch
test is `Kernel.launchOf P fn` (the one-dimensional shape, `Kernel.oneD`, `Launch.valid` and
`fn`'s launch check). No buffer a path loads with `!invariant.load` is written
(`Kernel.footOf_inv`), and every branch of every path is on a defined condition
(`Kernel.pathConds`, `Kernel.footOf_conds`). `none` for any other effect, a `phi` exit before a
path's last block, an access at another index, in another space or none of whose guards reads,
an access of width 0, a load of a type that is no data type (`Kernel.dataTy`), a load of a copy
at another type than its own, misaligned in it or with `!noundef`, an access whose alignment
does not divide its element's size, two accesses of one buffer at different extents, alignments
or spaces, a buffer loaded with `!invariant.load` and written, a count whose parameter has
`byval` (the start would install a pointer to a copy in its register, not the word), or a branch
on a condition that may not be defined. -/
def Kernel.footOf (P : Program) (fn : Func) (paths : List (List (Nat × List Cond × Summary))) :
    Option Kernel.Foot :=
  match paths.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] p with
  | none => none
  | some accs =>
    match accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] with
    | none => none
    | some bufs =>
      let scalars := (accs.flatten.map (·.2)).eraseDups
      if (bufs.all fun e => !(e.inv && e.writes)) &&
          (scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) && paths.all fun p =>
          Kernel.pathConds P fn (p.length + 1) (scalars.map (·.param)) [] p then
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
      F.scalars = (accs.flatten.map (·.2)).eraseDups ∧ F.launch = Kernel.launchOf P fn ∧
      (F.bufs.all fun e => !(e.inv && e.writes)) = true ∧
      (paths.all fun p =>
        Kernel.pathConds P fn (p.length + 1) (F.scalars.map (·.param)) [] p) = true ∧
      (F.scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) = true := by
  unfold Kernel.footOf at hF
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
        exact ⟨accs, h1, h2, rfl, rfl, hg.1.1, hg.2, hg.1.2⟩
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

/-- **Every branch of a footprint's paths is on a defined condition**, for every program `P`,
kernel `fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives: each path
`p` of the list passes `Kernel.pathConds` at its fuel and the parameters of `F`'s scalars. -/
theorem Kernel.footOf_conds {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {p : List (Nat × List Cond × Summary)}
    (hp : p ∈ paths) :
    Kernel.pathConds P fn (p.length + 1) (F.scalars.map (·.param)) [] p = true := by
  obtain ⟨-, -, -, -, -, -, hc, -⟩ := Kernel.footOf_some hF
  exact List.all_eq_true.1 hc p hp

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
`ptx_kernel` definition of its name (`Program.entry`) and every block of the shared memory has
an address (`sharedFits`), the last two by `rfl` at a concrete module. It is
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
    (fun h hk => Mem.KeepsBlocks.allocNext h hk) (Mem.KeepsBlocks.refl m) hP.byval
    (fun p v hq hn m' hm' => ⟨v, hP.attrs p v hq hn m' hm'⟩) hP.placed hfn hsh

/-- **A parameter with no `byval` type has no `byval` attribute**: for every parameter `p` whose
`Param.byval?` is `none`, no attribute of `p` is `byval(T)`, for any `T`. -/
theorem Kernel.byval_none {p : Param} (h : p.byval? = none) :
    ∀ t, Attr.ty "byval" t ∉ p.attrs := by
  intro t ht
  have h' : p.attrs.findSome? (fun | .ty "byval" t => some t | _ => none) = none := h
  have := List.findSome?_eq_none_iff.1 h' _ ht
  simp at this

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

/-- **A launch of a footprint's launch test is valid and one-dimensional**: for every program
`P`, kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives and launch
`L` of its launch test (`F.launch L`), `L` is valid (`Launch.Valid`, by `Launch.Valid.of_valid`
from `Launch.valid` in `Kernel.launchOf`) and its grid and block have side 1 in `y` and `z`
(`Kernel.oneD`). -/
theorem Kernel.Foot.launch_valid {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true) :
    L.Valid ∧ (L.grid .y = 1 ∧ L.grid .z = 1) ∧ (L.block .y = 1 ∧ L.block .z = 1) := by
  rw [Kernel.footOf_launch hF] at hL
  simp only [Kernel.launchOf, Kernel.oneD, Bool.and_eq_true, beq_iff_eq] at hL
  obtain ⟨⟨⟨⟨⟨gy, gz⟩, by1⟩, bz⟩, hv⟩, -⟩ := hL
  exact ⟨Launch.Valid.of_valid hv, ⟨gy, gz⟩, ⟨by1, bz⟩⟩

/-- **The global index of each thread is its number**, for every program `P`, kernel `fn`, list
of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test
(`F.launch L`), thread number `n` below the launch's thread count and flags `fl`, `fl'`: on the
i32 words of thread `n`'s `ctaid.x`, `ntid.x` and `tid.x`, the `zext` of `ctaid.x` and the `sext`
of `ntid.x` to i64, their `mul`, and its `add` with the `zext` of `tid.x` to i64 (the operations
`Kernel.isGidx` reads) give the i64 word of `n`, and `n < 2 ^ 42`. It is `Launch.index_ops`,
`Launch.index_oneDim` and `Launch.index_lt` at the launch `Kernel.Foot.launch_valid` gives. -/
theorem Kernel.Foot.index_word {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) (fl fl' : IntFlags) :
    (do
      let c ← intCast .zext 64 (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg .ctaid .x)))
      let k ← intCast .sext 64 (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg .ntid .x)))
      let p ← intBin 64 .mul fl c k
      let t ← intCast .zext 64 (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg .tid .x)))
      intBin 64 .add fl' p t) = .ok (.bits 64 (BitVec.ofNat 64 n)) ∧ n < 2 ^ 42 := by
  obtain ⟨hv, hg, hb⟩ := Kernel.Foot.launch_valid hF hL
  obtain ⟨ht, hc, hk, hm, ha⟩ := Launch.index_ops hv n .x fl fl'
  have he := Launch.index_oneDim hg hb hn
  refine ⟨?_, he ▸ Launch.index_lt hv n .x⟩
  simp only [hc, hk, hm, ht, ha, he, bind, Except.bind]

/-- **An index below its count is inside its buffer and aligned**, for every index `n`, count
`c`, truncation width `w`, element size `size` and alignment `a` with `n < c ≤ 2 ^ (w - 1)` and
`a` dividing `size`: the `trunc` to `w` bits of the i64 word of `n` and its `sext` back to i64
give that word (`Kernel.intCast_sext_trunc`), its element's bytes `n * size` to
`n * size + size` are inside the count's `c * size`, and `a` divides `n * size`. With
`Kernel.Foot.index_word`, the bound a footprint's scalar gives (`Kernel.FootScalar`) and its
guard, an access at a thread's index inside its extent at its alignment. -/
theorem Kernel.Foot.index_in {n c w size a : Nat} (hn : n < c) (hc : c ≤ 2 ^ (w - 1))
    (ha : size % a = 0) :
    (intCast .trunc w (.bits 64 (BitVec.ofNat 64 n)) >>= intCast .sext 64) =
        pure (.bits 64 (BitVec.ofNat 64 n)) ∧
      n * size + size ≤ c * size ∧ n * size % a = 0 := by
  refine ⟨Kernel.intCast_sext_trunc ?_, ?_, ?_⟩
  · rw [BitVec.toNat_ofNat]
    exact lt_of_le_of_lt (Nat.mod_le _ _) (lt_of_lt_of_le hn hc)
  · rw [← Nat.succ_mul]
    exact Nat.mul_le_mul_right size hn
  · exact Nat.mod_eq_zero_of_dvd (Dvd.dvd.mul_left (Nat.dvd_of_mod_eq_zero ha) n)

/-- **An index below its count makes a `getelementptr` that does not wrap**, for every index `n`,
count `c`, positive element size `size`, index width `iw` and address `ad` with `n < c`,
`c * size < 2 ^ (iw - 1)` (`Kernel.Foot.Pre`'s `nowrap`, at the extent `c * size`) and
`ad + c * size ≤ 2 ^ iw` (`Mem.FitsIn`, `ad` the block's address in the access's space): the
element's offset `n * size` is inside the signed range of `iw` bits (`outS`, the check of
`gepPtr` on the product of an index and its size and on the running sum, for `inbounds` and
`nusw`), and the address plus it is below `2 ^ iw` (the check of `gepPtr` on the address, for
`inbounds`, `nusw` and `nuw`). -/
theorem Kernel.Foot.index_nowrap {n c size iw ad : Nat} (hn : n < c) (hs : 0 < size)
    (hc : c * size < 2 ^ (iw - 1)) (had : ad + c * size ≤ 2 ^ iw) :
    outS iw ((n * size : Nat) : Int) = false ∧ (ad : Int) + ((n * size : Nat) : Int) < 2 ^ iw ∧
      0 ≤ (ad : Int) + ((n * size : Nat) : Int) := by
  have hlt : n * size < c * size := Nat.mul_lt_mul_of_pos_right hn hs
  have h1 : ((n * size : Nat) : Int) < 2 ^ (iw - 1) := by exact_mod_cast lt_trans hlt hc
  have h2 : ((ad + n * size : Nat) : Int) < 2 ^ iw := by
    exact_mod_cast (by omega : ad + n * size < 2 ^ iw)
  have h3 : (0 : Int) ≤ 2 ^ (iw - 1) := by positivity
  refine ⟨?_, by push_cast at h2; exact h2, by omega⟩
  unfold outS
  simp only [Bool.not_eq_false', decide_eq_true_eq]
  exact ⟨by omega, h1⟩

/-- **A footprint's caller makes its buffers' `getelementptr`s not wrap**, for every footprint
`F`, kernel `fn`, layout `l`, arguments and memory `m` of `F.Pre`, buffer `e` of `F` whose extent
is the word argument `q` times a positive `size` and index `n` below `q`'s value: `e`'s argument
names a block `c` of `m` whose address in `e`'s space (the base `Mem.addr` takes) and the offset
`n * size` pass the checks of `gepPtr` for pointers of that space (`Kernel.Foot.index_nowrap` at
the field `nowrap`): the offset inside the signed range of the pointer's width, and the address
plus it inside the unsigned range. -/
theorem Kernel.Foot.Pre.gep_nowrap {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {q size n : Nat}
    (hx : e.extent = .mul (.word q) (.const size)) (hs : 0 < size)
    (hn : n < Kernel.wordArg args q) :
    ∃ c blk, Kernel.argBlock fn args e.param = some c ∧ m.blocks c = some blk ∧
      outS (l.ptr e.space).1 ((n * size : Nat) : Int) = false ∧
      (((if e.space = blk.space then blk.addr else blk.gaddr : Nat) : Int) +
        ((n * size : Nat) : Int) < 2 ^ (l.ptr e.space).1) ∧
      0 ≤ ((if e.space = blk.space then blk.addr else blk.gaddr : Nat) : Int) +
        ((n * size : Nat) : Int) := by
  obtain ⟨c, hc, hlt, blk, hb, hfit⟩ := h.nowrap e he
  rw [hx] at hlt hfit
  simp only [Kernel.Extent.eval] at hlt hfit
  exact ⟨c, blk, hc, hb, Kernel.Foot.index_nowrap hn hs hlt hfit⟩

/-- **A buffer's `getelementptr` below its count is the element's pointer**, for every footprint
`F`, kernel `fn`, layout `l`, arguments and memory `m` of `F.Pre`, buffer `e` of `F` of space 0 or
1 whose extent is the word argument `q` times the positive size of a type `src`, at pointers of at
least 64 bits in `e`'s space, index `n` below `q`'s value and `2 ^ 63`, and flags: `e`'s argument
names a block `c`, and on every memory of `m`'s shape at `c` (`Mem.SameShape`: the block's space,
size and addresses) the `getelementptr` of `src` from `⟨c, 0⟩` by `n`'s i64 word is the pointer
`n * l.size src` bytes into `c`, not poison: no check of the flags fails (`gep_buffer`, from the
fields `bufs` and `nowrap`), and the shape is all of a memory that `gep` reads (`gep_shape`). -/
theorem Kernel.Foot.Pre.gep_eq {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {q : Nat}
    {src : Ty} (hx : e.extent = .mul (.word q) (.const (l.size src))) (hs : 0 < l.size src)
    (hsp : e.space = 0 ∨ e.space = 1) (hw : 64 ≤ (l.ptr e.space).1) {n : Nat}
    (hn : n < Kernel.wordArg args q) (h63 : n < 2 ^ 63) (fl : GepFlags) :
    ∃ c, Kernel.argBlock fn args e.param = some c ∧ ∀ M : Mem, m.SameShape (· = c) M →
      gep l M fl src e.space [.bits 64 (BitVec.ofNat 64 n)] (.ptr ⟨c, 0⟩) =
        .ok (.ptr ⟨c, ((n * l.size src : Nat) : Int)⟩) := by
  obtain ⟨c, hc, hB, -⟩ := h.bufs e he
  obtain ⟨c', hc', hlt, blk, hb, hfit⟩ := h.nowrap e he
  rw [hc] at hc'
  cases hc'
  refine ⟨c, hc, fun M hM => ?_⟩
  rw [hx] at hB hlt hfit
  simp only [Kernel.Extent.eval] at hB hlt hfit
  have hsp1 : blk.space = 1 := by
    obtain ⟨blk', hb', h1, -⟩ := hB
    rw [hb] at hb'
    cases hb'
    exact h1
  have hfit' : ∃ blk, m.blocks c = some blk ∧ (if e.space = 1 then blk.addr else blk.gaddr) +
      Kernel.wordArg args q * l.size src ≤ 2 ^ (l.ptr e.space).1 :=
    ⟨blk, hb, by rw [hsp1] at hfit; exact hfit⟩
  have hin : n * l.size src < Kernel.wordArg args q * l.size src :=
    Nat.mul_lt_mul_of_pos_right hn hs
  have hpow : 2 ^ (l.ptr e.space).1 = 2 * 2 ^ ((l.ptr e.space).1 - 1) := by
    rw [← Nat.pow_succ']
    congr 1
    omega
  have hg := gep_buffer (M := m) (fl := fl) (src := src) (K := n) (w := 64) rfl hB.bufferIn
    hsp hfit' hw (by omega) (by omega) hin
  rw [← hg]
  exact (gep_shape hM (x := .ptr ⟨c, 0⟩) rfl l fl src e.space _).symm

/-- **An access's `getelementptr` node is the element's pointer**: `Kernel.Foot.Pre.gep_eq` at a
summary's `getelementptr` node (`SNode.gep`, `SNode.eval_gep_at`), for every valuation `V` of `fn`
and a program `P` whose layout is `F.Pre`'s, whose memory has `m`'s shape at the buffer's block: if
the node's statement is a one-index `getelementptr` of `src` on a pointer of `e`'s space, its base
evaluates to `⟨c, 0⟩` for `e`'s block `c` and its index to `n`'s i64 word, the node evaluates to
the pointer `n * P.layout.size src` bytes into `c`. -/
theorem Kernel.Foot.Pre.gep_node {F : Kernel.Foot} {fn : Func} {P : Program} {args : List Val}
    {m : Mem} (h : F.Pre fn P.layout args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {q : Nat}
    {src : Ty} (hx : e.extent = .mul (.word q) (.const (P.layout.size src)))
    (hs : 0 < P.layout.size src) (hsp : e.space = 0 ∨ e.space = 1)
    (hw : 64 ≤ (P.layout.ptr e.space).1) {n : Nat} (hn : n < Kernel.wordArg args q)
    (h63 : n < 2 ^ 63) {V : Valuation} (hfn : V.fn = fn) (hP : V.ctx.prog = P)
    {vs : List (Except Fault Val)} {lbl pc : Nat} {base idx : SVal} {dst : Option Nat}
    {fl : GepFlags} {pv : Value} {ix : TValue} {md : List (String × Nat)}
    (hst : fn.stmtAt lbl pc = some ⟨dst, .gep fl src (.mk (.ptr e.space) pv) [ix], md⟩)
    (hi : idx.eval V vs = .ok (.bits 64 (BitVec.ofNat 64 n))) {c : Nat}
    (hc : Kernel.argBlock fn args e.param = some c) (hb : base.eval V vs = .ok (.ptr ⟨c, 0⟩))
    (hM : m.SameShape (· = c) V.mem) :
    (SNode.gep lbl pc base idx).eval V vs =
      .ok (.ptr ⟨c, ((n * P.layout.size src : Nat) : Int)⟩) := by
  obtain ⟨c', hc', hg⟩ := Kernel.Foot.Pre.gep_eq h he hx hs hsp hw hn h63 fl
  rw [hc] at hc'
  cases hc'
  exact SNode.eval_gep_at hfn hP hst hi hb (hg V.mem hM)

/-- **An operand with a value on the nodes before keeps it on the whole table**, for every
valuation `V`, table `ns`, number `j` and operand `a`: if `a` has value `w` on the values of the
first `j` nodes of `ns`, it has `w` on the values of all of them (a node operand `i` with a value
there is below `j`, and its entry is the same, `SVal.eval_node_take`'s converse). -/
theorem SVal.eval_take_ok {V : Valuation} {ns : List SNode} {j : Nat} {a : SVal} {w : Val}
    (h : a.eval V (vals V (ns.take j)) = .ok w) : a.eval V (vals V ns) = .ok w := by
  cases a with
  | node i =>
    simp only [SVal.eval] at h ⊢
    rw [vals_getElem?] at h ⊢
    by_cases hij : i < j
    · rw [List.getElem?_take_of_lt hij, List.take_take, Nat.min_eq_left (Nat.le_of_lt hij)] at h
      exact h
    · rw [List.getElem?_eq_none (by rw [List.length_take]; omega)] at h
      cases h
  | _ => exact h

/-- **A binary node with a value has operands with values**, for every valuation `V`, table `ns`,
number `j`, operation, flags, width `w` and operands `a`, `b`: if the node `SNode.bin op fl w a b`
has value `r` on the values of the first `j` nodes of `ns`, then `a` and `b` have values `x` and
`y` on the values of the whole table (`SVal.eval_take_ok`), and the operation on them,
lane by lane, gives `r`. -/
theorem SNode.eval_bin_ok {V : Valuation} {ns : List SNode} {j : Nat} {op : BinOp}
    {fl : IntFlags} {w : Nat} {a b : SVal} {r : Val}
    (h : (SNode.bin op fl w a b).eval V (vals V (ns.take j)) = .ok r) :
    ∃ x y, a.eval V (vals V ns) = .ok x ∧ b.eval V (vals V ns) = .ok y ∧
      lanes2 (fun _ => intBin w op fl) x y = .ok r := by
  simp only [SNode.eval] at h
  cases ha : a.eval V (vals V (ns.take j)) with
  | error e => rw [ha] at h; cases h
  | ok x =>
    cases hb : b.eval V (vals V (ns.take j)) with
    | error e => rw [ha, hb] at h; cases h
    | ok y =>
      rw [ha, hb] at h
      exact ⟨x, y, SVal.eval_take_ok ha, SVal.eval_take_ok hb, h⟩

/-- **A cast node with a value has an operand with a value**, for every valuation `V`, table `ns`,
number `j`, cast, width `w` and operand `a`: if the node `SNode.cast op w a` has value `r` on the
values of the first `j` nodes of `ns`, then `a` has a value `x` on the values of the whole table
(`SVal.eval_take_ok`), and the cast on it, lane by lane, gives `r`. -/
theorem SNode.eval_cast_ok {V : Valuation} {ns : List SNode} {j : Nat} {op : CastOp}
    {w : Nat} {a : SVal} {r : Val}
    (h : (SNode.cast op w a).eval V (vals V (ns.take j)) = .ok r) :
    ∃ x, a.eval V (vals V ns) = .ok x ∧ lanes (fun _ => intCast op w) x = .ok r := by
  simp only [SNode.eval] at h
  cases ha : a.eval V (vals V (ns.take j)) with
  | error e => rw [ha] at h; cases h
  | ok x =>
    rw [ha] at h
    exact ⟨x, SVal.eval_take_ok ha, h⟩

/-- **The node an operand is along a path gives its value**, for every valuation `V`, label `l`,
conditions, summary `S`, fuel, path `ps` whose blocks exit without `phi`s (no `Exit.phi`, the
premise of `Kernel.resolve_lastWith`) and operand `v` of the path's last block that
`Kernel.nodeOf` reads as node `nd` of the block heading `ctx`: if `v` has value `w` at the entry
valuation and node values of the path's last block (`Valuation.lastWith false`, `vals`), then
`ctx` is the context of the last block of a prefix `qs` of `ps`, and `nd` has value `w` at that
block's entry valuation on the values of the nodes before it in that block's table, for some
position `j` of it (`Kernel.resolve_lastWith`, `vals_getElem?`). -/
theorem Kernel.nodeOf_lastWith {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    {ctx : List Summary} {nd : SNode}
    (h : Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (ctx, nd))
    {w : Val} (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ qs j, qs <+: ps ∧ (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
      nd.eval (V.lastWith false l S qs).1 (vals (V.lastWith false l S qs).1
        ((V.lastWith false l S qs).2.2.nodes.take j)) = .ok w := by
  unfold Kernel.nodeOf at h
  split at h
  next S' pre' j hres =>
    have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
    simp only [hres] at hr
    obtain ⟨qs, hq, hc, he⟩ := hr
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S qs
    simp only [Option.map_eq_some_iff] at h
    obtain ⟨a, ha, he2⟩ := h
    simp only [Prod.mk.injEq] at he2
    obtain ⟨rfl, rfl⟩ := he2
    rw [hpre] at hc
    obtain ⟨rfl, rfl⟩ := List.cons.inj hc
    refine ⟨qs, j, hq, hpre, ?_⟩
    rw [hw] at he
    simp only [SVal.eval, vals_getElem?, ha, Option.map_some, Option.getD_some] at he
    revert he
    cases a.eval (V.lastWith false l S qs).1 (vals (V.lastWith false l S qs).1
      ((V.lastWith false l S qs).2.2.nodes.take j)) with
    | error e => intro he; cases he
    | ok u => intro he; cases he; rfl
  next => cases h

/-- **The global index along a path is the thread's number**, for every program `P`, kernel
`fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its
launch test (`F.launch L`), thread number `n` below the launch's thread count, fuel, path
`(l, ds, S) :: ps` whose blocks exit without `phi`s and operand `v` of its last block that
`Kernel.isGidx` reads as the global index: at every valuation `V` of `P`, `fn` and thread `n`'s
environment, if `v` has a value at the entry valuation and node values of the path's last block
(`Valuation.lastWith false`, `vals`), it is the i64 word of `n`. The nodes `isGidx` reads are
followed by `Kernel.nodeOf_lastWith`, each with a value since the one above has one
(`SNode.eval_bin_ok`, `SNode.eval_cast_ok`), the special registers' calls evaluate to their
words (`Kernel.isSreg_eval`), and their operations give `n` (`Launch.index_ops`,
`Launch.index_oneDim`, as `Kernel.Foot.index_word`). On every valuation, not only along a run. -/
theorem Kernel.isGidx_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    (h : Kernel.isGidx P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    w = .bits 64 (BitVec.ofNat 64 n) := by
  obtain ⟨hv, hg, hb⟩ := Kernel.Foot.launch_valid hF hL
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  have leaf : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ {u : SVal} {r : SReg} {x : Val},
      Kernel.isSreg P fn fuel (((l, ds, S) :: qs).map (·.2.2)).reverse u r = true →
      u.eval (V.lastWith false l S qs).1
        (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) = .ok x →
      x = .bits 32 (BitVec.ofNat 32 ((L.env n).sreg r .x)) := by
    intro qs hq u r x hs hu
    obtain ⟨c', lbl, pc, hnd, hev⟩ := Kernel.isSreg_eval hs
    obtain ⟨qs', j, -, -, hnd'⟩ := Kernel.nodeOf_lastWith (hxq hq) hnd hu
    obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S qs'
    rw [hev _ hv (by rw [k1]; exact hP) (by rw [k2]; exact hfn) (by rw [k1]; exact hE)] at hnd'
    cases hnd'
    rfl
  unfold Kernel.isGidx at h
  split at h
  next c₁ fl₁ p t h1 =>
    rw [Bool.and_eq_true] at h
    obtain ⟨hp, ht⟩ := h
    obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
    obtain ⟨x, y, hpx, hty, hxy⟩ := SNode.eval_bin_ok hv₁
    subst hc₁
    split at hp
    next c₂ fl₂ b k h2 =>
      obtain ⟨q₂, j₂, hq₂, hc₂, hv₂⟩ := Kernel.nodeOf_lastWith (hxq hq₁) h2 hpx
      obtain ⟨x₁, y₁, hbx, hky, hxy₁⟩ := SNode.eval_bin_ok hv₂
      subst hc₂
      split at hp
      next c₃ c₄ b' k' h3 h4 =>
        rw [Bool.and_eq_true] at hp
        obtain ⟨hs₁, hs₂⟩ := hp
        obtain ⟨q₃, j₃, hq₃, hc₃, hv₃⟩ := Kernel.nodeOf_lastWith (hxq (hq₂.trans hq₁)) h3 hbx
        obtain ⟨x₂, hb'x, hx₂⟩ := SNode.eval_cast_ok hv₃
        subst hc₃
        have e₂ := leaf (hq₃.trans (hq₂.trans hq₁)) hs₁ hb'x
        obtain ⟨q₄, j₄, hq₄, hc₄, hv₄⟩ := Kernel.nodeOf_lastWith (hxq (hq₂.trans hq₁)) h4 hky
        obtain ⟨y₂, hk'y, hy₂⟩ := SNode.eval_cast_ok hv₄
        subst hc₄
        have e₃ := leaf (hq₄.trans (hq₂.trans hq₁)) hs₂ hk'y
        split at ht
        next c₅ t' h5 =>
          obtain ⟨q₅, j₅, hq₅, hc₅, hv₅⟩ := Kernel.nodeOf_lastWith (hxq hq₁) h5 hty
          obtain ⟨z, ht'z, hz⟩ := SNode.eval_cast_ok hv₅
          subst hc₅
          have e₅ := leaf (hq₅.trans hq₁) ht ht'z
          subst e₂ e₃ e₅
          obtain ⟨htt, hcc, hkk, hmm, haa⟩ := Launch.index_ops hv n .x fl₂ fl₁
          simp only [lanes] at hx₂ hy₂ hz
          rw [hcc] at hx₂
          rw [hkk] at hy₂
          rw [htt] at hz
          cases hx₂
          cases hy₂
          cases hz
          simp only [lanes2] at hxy₁
          rw [hmm] at hxy₁
          cases hxy₁
          simp only [lanes2] at hxy
          rw [haa] at hxy
          cases hxy
          rw [Launch.index_oneDim hg hb hn]
        next => exact absurd ht Bool.false_ne_true
      next => exact absurd hp Bool.false_ne_true
    next => exact absurd hp Bool.false_ne_true
  next => exact absurd h Bool.false_ne_true

/-- **An index `footOf` reads along a path is the thread's number**, for every program `P`,
kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of
its launch test, thread number `n` below the launch's thread count, fuel, path
`(l, ds, S) :: ps` whose blocks exit without `phi`s and operand `v` of its last block that
`Kernel.indexKey` reads with key `k` and truncation width `tw`, with `n` below `2 ^ (t - 1)`
when `tw = some t`: at every valuation `V` of `P`, `fn` and thread `n`'s environment, if `v` has
a value at the entry valuation and node values of the path's last block, it is the i64 word of
`n`. The global index itself is `Kernel.isGidx_eval`; the sign extension to 64 bits of its
truncation to `t` bits is followed by `Kernel.nodeOf_lastWith` and `SNode.eval_cast_ok` to the
global index, whose word below the sign bit of `t` bits the two casts give back
(`Kernel.intCast_sext_trunc`; `Kernel.countBound_lt` gives the bound below a footprint's count).
On every valuation, not only along a run. -/
theorem Kernel.indexKey_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    {k : Nat ⊕ (Nat × SVal)} {tw : Option Nat}
    (h : Kernel.indexKey P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (k, tw))
    (hb : ∀ t, tw = some t → n < 2 ^ (t - 1))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {w : Val}
    (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    w = .bits 64 (BitVec.ofNat 64 n) := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  by_cases hg0 : Kernel.isGidx P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true
  · exact Kernel.isGidx_eval hF hL hn hx hg0 hP hfn hE hw
  unfold Kernel.indexKey at h
  simp only [hg0, Bool.false_eq_true, ↓reduceIte] at h
  split at h
  next ctx₁ a h1 =>
    split at h
    next ctx₂ t x h2 =>
      split at h
      next hg =>
        obtain ⟨k', -, hk⟩ := Option.map_eq_some_iff.1 h
        simp only [Prod.mk.injEq] at hk
        obtain ⟨-, rfl⟩ := hk
        obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
        obtain ⟨y, hay, hyw⟩ := SNode.eval_cast_ok hv₁
        subst hc₁
        obtain ⟨q₂, j₂, hq₂, hc₂, hv₂⟩ := Kernel.nodeOf_lastWith (hxq hq₁) h2 hay
        obtain ⟨z, hxz, hzy⟩ := SNode.eval_cast_ok hv₂
        subst hc₂
        have hz := Kernel.isGidx_eval hF hL hn (hxq (hq₂.trans hq₁)) hg hP hfn hE hxz
        subst hz
        have h1' : intCast .trunc t (.bits 64 (BitVec.ofNat 64 n)) =
            .ok (.bits t ((BitVec.ofNat 64 n).setWidth t)) := rfl
        have hs := Kernel.intCast_sext_trunc (v := 64) (w := t) (b := BitVec.ofNat 64 n) (by
          rw [BitVec.toNat_ofNat]
          exact lt_of_le_of_lt (Nat.mod_le _ _) (hb t rfl))
        rw [h1'] at hs
        have hs' : intCast .sext 64 (.bits t ((BitVec.ofNat 64 n).setWidth t)) =
            .ok (.bits 64 (BitVec.ofNat 64 n)) := hs
        simp only [lanes] at hzy
        rw [h1'] at hzy
        cases hzy
        simp only [lanes] at hyw
        rw [hs'] at hyw
        cases hyw
        rfl
      next => cases h
    next => cases h
  next => cases h

/-- **An `icmp` node with a value has operands with values**, for every valuation `V`, table
`ns`, number `j`, predicate, width `w` and operands `a`, `b`: if the node `SNode.icmp p w a b` has
value `r` on the values of the first `j` nodes of `ns`, then `a` and `b` have values `x` and `y`
on the values of the whole table (`SVal.eval_take_ok`), and `icmpV` on them gives `r`. -/
theorem SNode.eval_icmp_ok {V : Valuation} {ns : List SNode} {j : Nat} {p : ICmp} {w : Nat}
    {a b : SVal} {r : Val}
    (h : (SNode.icmp p w a b).eval V (vals V (ns.take j)) = .ok r) :
    ∃ x y, a.eval V (vals V ns) = .ok x ∧ b.eval V (vals V ns) = .ok y ∧
      icmpV V.ctx.prog.layout V.mem p (.int w) x y = .ok r := by
  simp only [SNode.eval] at h
  cases ha : a.eval V (vals V (ns.take j)) with
  | error e => rw [ha] at h; cases h
  | ok x =>
    cases hb : b.eval V (vals V (ns.take j)) with
    | error e => rw [ha, hb] at h; cases h
    | ok y =>
      rw [ha, hb] at h
      exact ⟨x, y, SVal.eval_take_ok ha, SVal.eval_take_ok hb, h⟩

/-- **A defined word has a word as its value**, for every program `P`, kernel `fn`, list of
paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, thread
number `n` below the launch's thread count, fuel, valuation `V` of `P`, `fn` and thread `n`'s
environment whose registers of the parameters `sc` hold words (the installed arguments, words by
`Kernel.Foot.Pre`'s field `scalars` for `F`'s scalars), depth `d`, path `(l, ds, S) :: ps` whose
blocks exit without `phi`s and operand `v` of its last block that `Kernel.defd` reads as
defined: if `v` has a value at the entry valuation and node values of the path's last block, it
is a word (`.bits`): a constant's, the global index's (`Kernel.isGidx_eval`), a parameter's
register's (`Kernel.resolve_lastWith`), or an integer cast's of a word (`Kernel.nodeOf_lastWith`,
`SNode.eval_cast_ok`, `intCast`). On every valuation, not only along a run. -/
theorem Kernel.defd_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q, Kernel.paramOf fn r = some q → sc.contains q = true →
      ∃ k b, V.regs r = some (.bits k b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) → ∀ {v : SVal} {w : Val},
      Kernel.defd P fn fuel sc d (((l, ds, S) :: ps).map (·.2.2)).reverse v = true →
      v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w →
      ∃ k b, w = .bits k b := by
  have hint : ∀ {V' : Valuation} {vs : List (Except Fault Val)} {v : SVal} {w : Val},
      (v matches .int _ _) = true → v.eval V' vs = .ok w → ∃ k b, w = .bits k b := by
    intro V' vs v w hv hw
    cases v with
    | int k i =>
      simp only [SVal.eval] at hw
      cases hw
      exact ⟨_, _, rfl⟩
    | _ => simp at hv
  intro d
  induction d with
  | zero =>
    intro l ds S ps hx v w h hw
    exact hint (by simpa [Kernel.defd] using h) hw
  | succ d ih =>
    intro l ds S ps hx v w h hw
    simp only [Kernel.defd, Bool.or_eq_true] at h
    rcases h with ((h | h) | h) | h
    · exact hint h hw
    · exact ⟨_, _, Kernel.isGidx_eval hF hL hn hx h hP hfn hE hw⟩
    · have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
      split at h
      · rename_i r hres
        simp only [hres] at hr
        rw [hw] at hr
        cases hq : Kernel.paramOf fn r with
        | none => simp [hq] at h
        | some q =>
          simp only [hq, Option.map_some, Option.getD_some] at h
          obtain ⟨k, b, hb⟩ := hsc r q hq h
          rw [hb] at hr
          obtain rfl := Option.some.inj hr
          exact ⟨k, b, rfl⟩
      · cases h
    · split at h
      · rename_i ctx₁ op k a hnd
        obtain ⟨qs, j, hq, hc, hv⟩ := Kernel.nodeOf_lastWith hx hnd hw
        obtain ⟨x, hax, hxw⟩ := SNode.eval_cast_ok hv
        subst hc
        have hxq : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
          hx b (by
            rcases List.mem_cons.1 hb with h | h
            · exact h ▸ List.mem_cons_self
            · exact List.mem_cons_of_mem _ (hq.subset h))
        obtain ⟨k', b', rfl⟩ := ih hxq h hax
        simp only [lanes] at hxw
        cases op <;> simp only [intCast] at hxw <;>
          first
          | (cases hxw; exact ⟨_, _, rfl⟩)
          | cases hxw
      · cases h

/-- **A defined condition is an `i1` word**, for every program `P`, kernel `fn`, list of paths,
footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, thread number
`n` below the launch's thread count, fuel, valuation `V` of `P`, `fn` and thread `n`'s
environment whose registers of the parameters `sc` hold words, path `(l, ds, S) :: ps` whose
blocks exit without `phi`s and condition `c` of its last block that `Kernel.condDef` reads as
defined: if `c` has a value at the entry valuation and node values of the path's last block, it
is an `i1` word, neither `poison` nor `undef`: the constant's, or the `icmp`'s of two words
(`Kernel.defd_eval`, `icmpV`), so the branch on it (`exec`'s `condBr`) is no undefined behavior
and no unsupported construct. -/
theorem Kernel.condDef_eval {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q, Kernel.paramOf fn r = some q → sc.contains q = true →
      ∃ k b, V.regs r = some (.bits k b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {c : SVal} {w : Val}
    (h : Kernel.condDef P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true)
    (hw : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ b, w = .bits 1 b := by
  simp only [Kernel.condDef, Bool.or_eq_true] at h
  rcases h with h | h
  · cases c with
    | int k i =>
      simp only at h
      have hk : k = 1 := by simpa using h
      subst hk
      simp only [SVal.eval] at hw
      cases hw
      exact ⟨_, rfl⟩
    | _ => simp at h
  · split at h
    · rename_i ctx₁ p k a b hnd
      simp only [Bool.and_eq_true] at h
      obtain ⟨qs, j, hq, hc, hv⟩ := Kernel.nodeOf_lastWith hx hnd hw
      obtain ⟨x, y, hax, hby, hxy⟩ := SNode.eval_icmp_ok hv
      subst hc
      have hxq : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
        hx b (by
          rcases List.mem_cons.1 hb with h | h
          · exact h ▸ List.mem_cons_self
          · exact List.mem_cons_of_mem _ (hq.subset h))
      obtain ⟨k₁, b₁, rfl⟩ := Kernel.defd_eval hF hL hn hsc hP hfn hE 8 hxq h.1 hax
      obtain ⟨k₂, b₂, rfl⟩ := Kernel.defd_eval hF hL hn hsc hP hfn hE 8 hxq h.2 hby
      simp only [icmpV, lanes2, strict2] at hxy
      split at hxy
      · cases hxy
        exact ⟨_, rfl⟩
      · cases hxy
    · cases h

/-- **Two operands of one key have one value**, along a path whose blocks exit without `phi`s:
for operands `x` and `y` of the last blocks of two prefixes `(l, ds, S) :: ps₁` and
`(l, ds, S) :: ps₂` of the path that `Kernel.keyOf` gives one key, `x`'s value at the entry
valuation and node values of its prefix's last block (`Valuation.lastWith false`) and `y`'s at its
prefix's are both errors or one value (`Except.toOption`): a key `.inl r` is the register `r` of
the path's start (`Kernel.resolve_lastWith`), and a key `.inr (k, v)` is the operand `v` of the
block with `k` blocks before it, one block of the path. On every valuation. -/
theorem Kernel.keyOf_lastWith {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps) {x y : SVal} {k : Nat ⊕ (Nat × SVal)}
    (hkx : Kernel.keyOf fuel (((l, ds, S) :: ps₁).map (·.2.2)).reverse x = some k)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k) :
    (x.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes)).toOption =
    (y.eval (V.lastWith false l S ps₂).1
      (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes)).toOption := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  have hr₁ := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel (hxq h₁) x
  have hr₂ := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel (hxq h₂) y
  unfold Kernel.keyOf at hkx hky
  split at hkx
  · rename_i r₁ hres₁
    simp only [hres₁] at hr₁
    split at hky
    · rename_i r₂ hres₂
      simp only [hres₂] at hr₂
      cases hkx
      cases hky
      rw [hr₁, hr₂]
    · cases hkx
      cases hky
    · cases hky
  · rename_i ctx₁ v₁ hres₁
    simp only [hres₁] at hr₁
    split at hky
    · cases hkx
      cases hky
    · rename_i ctx₂ v₂ hres₂
      simp only [hres₂] at hr₂
      obtain ⟨qs₁, hq₁, hc₁, he₁⟩ := hr₁
      obtain ⟨qs₂, hq₂, hc₂, he₂⟩ := hr₂
      cases hkx
      simp only [Option.some.injEq, Sum.inr.injEq, Prod.mk.injEq] at hky
      obtain ⟨hlen, rfl⟩ := hky
      have hl : qs₂.length = qs₁.length := by
        rw [← hc₁, ← hc₂] at hlen
        simpa using hlen
      have hqs : qs₁ = qs₂ :=
        (List.prefix_of_prefix_length_le (hq₁.trans h₁) (hq₂.trans h₂) hl.ge).eq_of_length hl.symm
      subst hqs
      rw [he₁, he₂]
    · cases hky
  · cases hkx

/-- **A signed comparison with a count below its sign bit**: for a number `n` below `2 ^ 63` and
a word `cv` of `w` bits below `2 ^ (w - 1)`, if `n`'s i64 word is below the sign extension of
`cv` to 64 bits compared signed (`icmp slt`), then `n` is below `cv`'s unsigned value. -/
theorem Kernel.slt_sext_lt {w n : Nat} (cv : BitVec w) (hn : n < 2 ^ 63)
    (hc : cv.toNat < 2 ^ (w - 1))
    (h : (BitVec.ofNat 64 n).slt (cv.signExtend 64) = true) : n < cv.toNat := by
  have hm : cv.msb = false := by
    rw [BitVec.msb_eq_false_iff_two_mul_lt]
    cases w with
    | zero => simp at hc; omega
    | succ w =>
      rw [Nat.add_sub_cancel] at hc
      rw [Nat.pow_succ]
      omega
  rw [BitVec.signExtend_eq_setWidth_of_msb_false hm, BitVec.slt_iff_toInt_lt] at h
  have ha : (BitVec.ofNat 64 n).toInt = n := by
    rw [BitVec.toInt_eq_toNat_cond, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
    simp only [show 2 * n < 2 ^ 64 by omega, ↓reduceIte]
  have hb : (cv.setWidth 64).toInt ≤ cv.toNat := by
    rw [BitVec.toInt_eq_toNat_cond, BitVec.toNat_setWidth]
    have := Nat.mod_le cv.toNat (2 ^ 64)
    split <;> omega
  omega

/-- **A guard taken as true bounds the thread's number by its count**, for every program `P`,
kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its
launch test, thread number `n` below the launch's thread count, fuel, valuation `V` of `P`, `fn`
and thread `n`'s environment, and path `(l, ds, S) :: ps` whose blocks exit without `phi`s: for an
operand `y` of the last block of a prefix `(l, ds, S) :: ps₂` that `Kernel.isGidx` reads as the
global index, of key `k` (`Kernel.keyOf`), and a condition `c` of the last block of a prefix
`(l, ds, S) :: ps₁` that `Kernel.guardCount` reads as `icmp slt` of an operand of key `k` and the
sign extension of the word parameter `q` of width `w`: if `c` is true (`.bits 1 1`) at the entry
valuation and node values of that block, and in `V` the registers naming `q` (`Kernel.paramOf`)
hold a word `cv` of `w` bits below `2 ^ (w - 1)` (the start frame's, `Kernel.Foot.Pre.scalar_regs`),
then `n` is below `cv`'s value. The operand compared has `y`'s value (`Kernel.keyOf_lastWith`),
the thread's number (`Kernel.isGidx_eval`), and the count's is the register's
(`Kernel.resolve_lastWith`), compared signed (`Kernel.slt_sext_lt`). -/
theorem Kernel.guardCount_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (.bits 1 1))
    {cv : BitVec w} (hr : ∀ r, Kernel.paramOf fn r = some q → V.regs r = some (.bits w cv))
    (hb : cv.toNat < 2 ^ (w - 1)) : n < cv.toNat := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  unfold Kernel.guardCount at hg
  dsimp only at hg
  split at hg
  · rename_i ctx₁ w₀ x b hnd
    split at hg
    · rename_i hkx
      split at hg
      · rename_i ctx₂ w₁ m hnb
        split at hg
        · rename_i r hres
          obtain ⟨qs₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith (hxq h₁) hnd hc
          obtain ⟨xv, bv, hxv, hbv, hcmp⟩ := SNode.eval_icmp_ok hv₁
          subst hc₁
          have hkey := Kernel.keyOf_lastWith (V := V) hx (hq₁.trans h₁) h₂ hkx hky
          rw [hxv] at hkey
          have hyv : y.eval (V.lastWith false l S ps₂).1
              (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) =
                .ok xv := by
            revert hkey
            cases y.eval (V.lastWith false l S ps₂).1
              (vals (V.lastWith false l S ps₂).1 (V.lastWith false l S ps₂).2.2.nodes) with
            | error e => intro h; cases h
            | ok u => intro h; cases h; rfl
          have hxn := Kernel.isGidx_eval hF hL hn (hxq h₂) hy hP hfn hE hyv
          subst hxn
          obtain ⟨qs₂, j₂, hq₂, hc₂, hv₂⟩ := Kernel.nodeOf_lastWith (hxq (hq₁.trans h₁)) hnb hbv
          obtain ⟨mv, hmv, hcast⟩ := SNode.eval_cast_ok hv₂
          subst hc₂
          have hm := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel
            (hxq ((hq₂.trans hq₁).trans h₁)) m
          simp only [hres] at hm
          rw [hmv] at hm
          cases hq : Kernel.paramOf fn r with
          | none => rw [hq] at hg; cases hg
          | some q' =>
            rw [hq] at hg
            simp only [Option.bind_some] at hg
            split at hg
            · rename_i a₀ a₁ w' hpq
              cases hg
              have hreg := hr r hq
              simp only [Except.toOption] at hm
              rw [hreg] at hm
              cases hm
              simp only [lanes, intCast] at hcast
              cases hcast
              simp only [icmpV, lanes2, strict2] at hcmp
              split at hcmp
              · rename_i h64
                subst h64
                simp only [pure, Except.pure, Except.ok.injEq, Val.ofBool] at hcmp
                have hs : (BitVec.ofNat 64 n).slt (cv.signExtend 64) = true := by
                  simp only [ICmp.holds] at hcmp
                  by_contra hne
                  simp [hne] at hcmp
                exact Kernel.slt_sext_lt cv (by
                  have := (Kernel.Foot.index_word hF hL hn {} {}).2; omega) hb hs
              · cases hcmp
            · cases hg
        · cases hg
      · cases hg
    · cases hg
  · cases hg

end MojoProof.Sym
