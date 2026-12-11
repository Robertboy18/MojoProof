import MojoProof.Sem.Precond
import MojoProof.Sym.KernelCmd
import MojoProof.Kernels.Apart

/-!
# A kernel's footprint and the caller's side of it

The data of a kernel's footprint, which the theorem over a launch family (docs/proofs/safe.md,
"The theorem over a launch family (plan)") reads off the kernel's paths
(MojoProof/Kernels/Foot.lean), its terms of the arguments, and the precondition it puts on a
launch's arguments and memory:

* `Kernel.argBlock fn args i`: the block that argument `i` names, a pointer at offset 0 for a
  pointer parameter (`Param.pointer`) or a struct whose first element is one for a buffer
  parameter (`Param.buffer`, as Mojo passes a `LayoutTensor`), with `Kernel.argBlock_some`, the
  value it reads; and `Kernel.wordArg args i`: the unsigned value of a word argument `i`.
* `Mem.DataBytes m c size`: block `c` of `m` exists and its first `size` bytes are bytes of
  data, neither `undef` nor `poison` nor a pointer's.
* `Kernel.intCast_sext_trunc`: a sign extension of a truncation is the identity on a word below
  the sign bit, one fact of the soundness of `footOf`'s bounds.
* `Kernel.Extent`: the terms of the arguments, a buffer's extent in bytes or an operand's bound
  (a constant, a word argument's value, `*`, `+`, truncated `-`, `/` rounded down and a choice
  on a term being 0), with their value at the arguments, `Kernel.Extent.eval`.
* `Kernel.FootBuf`, `Kernel.FootScalar` and `Kernel.Foot`: a footprint, its buffers (the
  parameter, the extent term, the alignment, whether a path reads or writes it, the address
  space of its accesses, whether a path loads it with `!invariant.load`), its scalars (the
  parameter, the width and a bound), the launch shape its offsets assume (a test of the
  launch), its maps (a parameter and an extent: each `i32` cell of the block the parameter's
  argument names, within the block's size, that decodes to a word holds one below the extent),
  its words (a parameter and a width: the argument is a word of that width) and its bounds (an
  extent and a number: the extent is at most the number at the arguments).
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
  reads is data (`Mem.DataBytes`), each extent is below the sign bit of its space's
  pointers at addresses there that do not wrap (`nowrap`, `Mem.FitsIn`), each `i32` cell of
  a map's block that holds a word holds one below the map's extent (`maps`), each word's
  argument is a word of its width (`words`), and each bound's extent is at most its number
  (`below`).
* `Kernel.Extent.fits l sp t`: the extent `t` names an argument or is below the bound `nowrap`
  asks of it in space `sp`, the check `Sym.Kernel.footOf` asks of each buffer's extent: a test
  of closed extents only (an extent that names an argument passes it at any value).
* `Kernel.oneD L`: the one-dimensional launch shape, side 1 in `y` and `z` for the grid and
  the block.

The checker that computes a footprint from a kernel's paths (`Sym.Kernel.footOf`) and the start's
theorem at a footprint's caller are in MojoProof/Kernels/Foot.lean, the readers of its operands
and the index bound in MojoProof/Kernels/FootRead.lean.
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

/-- **A term of the arguments**, a buffer's extent in bytes or a bound on an operand
(`Kernel.idxUb`): a constant, the unsigned value of a word
argument (`Kernel.wordArg`), a product, a sum, a truncated difference, a quotient (rounded down,
0 for a divisor 0) and `ite0 c a b`, `a` when `c` is 0 and `b` otherwise. -/
inductive Kernel.Extent where
  /-- The constant `n`. -/
  | const (n : Nat)
  /-- The unsigned value of word argument `i`. -/
  | word (i : Nat)
  /-- The product. -/
  | mul (a b : Kernel.Extent)
  /-- The sum. -/
  | add (a b : Kernel.Extent)
  /-- The difference, truncated at 0. -/
  | sub (a b : Kernel.Extent)
  /-- The quotient, rounded down. -/
  | div (a b : Kernel.Extent)
  /-- `a` when `c` is 0, `b` otherwise. -/
  | ite0 (c a b : Kernel.Extent)
  deriving DecidableEq, Repr

/-- **The value of a term** at the arguments `args`, for every term: a constant's number,
`Kernel.wordArg args i` for `word i`, and `Nat`'s operations (`-` truncated, `/` rounded down)
on the values. -/
def Kernel.Extent.eval (args : List Val) : Kernel.Extent → Nat
  | .const n => n
  | .word i => Kernel.wordArg args i
  | .mul a b => a.eval args * b.eval args
  | .add a b => a.eval args + b.eval args
  | .sub a b => a.eval args - b.eval args
  | .div a b => a.eval args / b.eval args
  | .ite0 c a b => if c.eval args = 0 then a.eval args else b.eval args

/-- **A term with no argument**: no `word` in it. -/
def Kernel.Extent.closed : Kernel.Extent → Bool
  | .const _ => true
  | .word _ => false
  | .add a b | .sub a b | .mul a b | .div a b => a.closed && b.closed
  | .ite0 c a b => c.closed && a.closed && b.closed

/-- **A term evaluated to a constant when it has no argument**: `const (t.eval [])` for a closed
term `t`, `t` itself otherwise. -/
def Kernel.Extent.norm (t : Kernel.Extent) : Kernel.Extent :=
  if t.closed then .const (t.eval []) else t

/-- **A term whose value is at least 1 at every argument list**: a positive constant, a sum with
such a term, a product of two, and `ite0 c a b` with `a` such a term and `b` one or `c` itself
(`b`'s value is `c`'s, not 0, when `b` is taken). A word argument may be 0, and so may a
difference and a quotient. -/
def Kernel.Extent.pos : Kernel.Extent → Bool
  | .const n => decide (0 < n)
  | .add a b => a.pos || b.pos
  | .mul a b => a.pos && b.pos
  | .ite0 c a b => a.pos && (b.pos || b == c)
  | _ => false

/-- **A buffer of a footprint**: the parameter whose argument names its block
(`Kernel.argBlock`), its extent in bytes as a term of the arguments (`Kernel.Extent`: the bound
of the offsets of its accesses plus their width), the alignment of its accesses, whether a path
of the kernel reads it and whether one writes it, the address space of the pointers of its
accesses, whether a path loads it with `!invariant.load` (LangRef: the memory location such
a load reads is not modified while it is dereferenceable, so a buffer that is also written is
refused, `Sym.Kernel.footOf_inv`), and the parameter of its partner, if any: the word `s` whose
argument gives each thread's element `j` the second element `j ^^^ s` (`Sym.Kernel.pairIx`). -/
structure Kernel.FootBuf where
  /-- Builds a buffer of a footprint from its eight fields. -/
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
  /-- The parameter of the buffer's partner, `none` for a buffer with one element a thread. -/
  xor : Option Nat := none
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

/-- **A kernel's footprint**: the buffers its paths access, the scalars its offsets read, the
launch shape its offsets assume, a test of the launch (for an index of `x` registers only, side 1
in `y` and `z` for the grid and the block), its maps: pairs `(q, T)` of a parameter `q` and
an extent `T` such that each `i32` cell of the block `q`'s argument names, within the block's
size, that decodes to a word holds one below `T` (`Kernel.Foot.Pre`'s field `maps`), the bound
`Sym.Kernel.idxUbMaps` gives an index loaded from that buffer, and its words: pairs `(q, w)` of
an integer parameter `q` and its width `w` whose argument must be a word of width `w`, with no
bound (`Kernel.Foot.Pre`'s field `words`), and its bounds: pairs `(T, c)` of an extent `T` and a
number `c` that `T` is at most at the arguments (`Kernel.Foot.Pre`'s field `below`). -/
structure Kernel.Foot where
  /-- Builds a footprint from its six fields. -/
  mk ::
  /-- The buffers. -/
  bufs : List Kernel.FootBuf
  /-- The scalars. -/
  scalars : List Kernel.FootScalar
  /-- The launch shape the offsets assume. -/
  launch : Launch → Bool
  /-- The maps: a parameter and an extent each word in an `i32` cell of the parameter's block is
  below (`Kernel.Foot.Pre.maps`). -/
  maps : List (Nat × Kernel.Extent)
  /-- The words: an integer parameter and its width, whose argument is a word of that width, of
  any value (`Kernel.Foot.Pre.words`). `[]` when not given, as in a footprint written by hand. -/
  words : List (Nat × Nat) := []
  /-- The bounds: an extent and a number it is at most at the arguments
  (`Kernel.Foot.Pre.below`). `[]` when not given, as in a footprint written by hand and every
  footprint `Kernel.footOf` gives. -/
  below : List (Kernel.Extent × Nat) := []

/-- **The parameters a product extent multiplies**: for an extent `Kernel.prodExt qs` of a
nonempty list of parameters `qs` times a literal (`.mul (.mul (.word q) _) (.const _)`), the
parameters of its `.word` factors from the first on, while each is one times the rest
(`Kernel.prodParams` reads its operands so); none for every other extent (a word parameter's or a
literal's count, `Kernel.idxCnt`). -/
def Kernel.prodWords : Kernel.Extent → List Nat
  | .mul (.word q) r => q :: Kernel.prodWords r
  | _ => []

/-- **The product factors of a list of buffers**: the parameters of each buffer's extent that is
a count times a literal, of the count (`Kernel.prodWords`), in order: none at a word parameter's
or a literal's count, so only a count `Kernel.guardCnt` reads at a product guard names one. Read
by `Kernel.Foot.factors` and `Kernel.prodScalars`. -/
def Kernel.bufFactors (bufs : List Kernel.FootBuf) : List Nat :=
  bufs.flatMap fun e => match e.extent with
    | .mul c (.const _) => Kernel.prodWords c
    | _ => []

/-- **A footprint's product factors**: those of its buffers (`Kernel.bufFactors`).
`Kernel.Foot.Pre`'s field `ints` asks a word of each. -/
def Kernel.Foot.factors (F : Kernel.Foot) : List Nat := Kernel.bufFactors F.bufs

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
type, which the other fields do not give: an `i8` word for an `i32` parameter meets them); and
the argument of every product factor (`Kernel.Foot.factors`) that is an integer parameter with no
`byval` is a word of its width (`ints`: the field `typed` lets `poison` and `undef` pass at every
type); and the argument of each map's parameter (`Kernel.Foot.maps`) names a block each of whose
`i32` cells (four bytes from a multiple of 4, within the block's size) that holds a word holds one
below the map's extent (`maps`, which asks nothing at no map); and the argument of each word's
parameter (`Kernel.Foot.words`) is a word of its width, of any value (`words`, which asks nothing
at no word); and each bound's extent (`Kernel.Foot.below`) is at most its number at the arguments
(`below`, which asks nothing at no bound). Of the data's values it says only that. -/
structure Kernel.Foot.Pre (F : Kernel.Foot) (fn : Func) (l : Layout) (args : List Val) (m : Mem) :
    Prop where
  /-- Builds the caller's side of a footprint from its fifteen fields. -/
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
  /-- The argument of every product factor that is an integer parameter with no `byval` is a
  word of its width. -/
  ints : ∀ q ∈ F.factors, ∀ (p : Param) (w : Nat), fn.params[q]? = some p → p.ty = .int w →
    p.byval? = none → ∃ v : BitVec w, args[q]? = some (.bits w v)
  /-- The argument of each map's parameter names a block each of whose `i32` cells within its
  size that holds a word holds one below the map's extent. -/
  maps : ∀ q T, (q, T) ∈ F.maps → ∃ c b, Kernel.argBlock fn args q = some c ∧
    m.blocks c = some b ∧ ∀ i, 4 * i + 4 ≤ b.size → ∀ w (v : BitVec w),
      l.decode (.int 32) (b.read (4 * i) 4) = some (.bits w v) → v.toNat < T.eval args
  /-- The argument of each word's parameter is a word of its width. -/
  words : ∀ q w, (q, w) ∈ F.words → ∃ v : BitVec w, args[q]? = some (.bits w v)
  /-- Each bound's extent is at most its number at the arguments. -/
  below : ∀ T c, (T, c) ∈ F.below → T.eval args ≤ c

-- `Kernel.Foot.Pre`'s field `ints` at c0d39af3 asked a word of every integer parameter with no
-- `byval`, a product factor or not; it does not follow from the field now: at a footprint with no
-- product factor an `undef` count meets `Pre` (MojoProofTest/FootWit.lean, `fnBare`).

-- `Kernel.Foot.Pre`'s field `byval` at fea1c6ff, that each `byval(T)` argument encodes as a `T`:
-- it follows. The constructor `mk` at fea1c6ff, from that field, does not hold of the structure
-- now: an argument with a `poison` tail meets it and not `Pre` (MojoProofTest/FootRun.lean
-- `poison_not_pre`).
example {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val} {m : Mem}
    (h : F.Pre fn l args m) : ∀ p v, (p, v) ∈ fn.params.zip args → ∀ t,
      Attr.ty "byval" t ∈ p.attrs → (l.encode t v).isSome := fun p v hq t ht => by
  obtain ⟨bs, he, -⟩ := h.byval p v hq t ht
  simp [he]

/-- **A closed extent below the bound of its space**, at layout `l` in space `sp`: the extent
`t` names an argument (`Kernel.Extent.closed` is false) or its value is below
`2 ^ ((l.ptr sp).1 - 1)`, the bound `Kernel.Foot.Pre`'s field `nowrap` asks of a buffer's extent
in its space (`2 ^ 63` for 64-bit pointers). It tests closed extents only. A closed extent at or
above the bound has that value at every arguments, so it refuses an extent at which no arguments
and memory meet `nowrap`. An extent that names an argument passes whatever its values, even one
at or above the bound at every arguments (MojoProofTest/FootFits.lean, `addOver`): passing it
does not say that some caller meets `nowrap`. The one check of both routes of
`Sym.Kernel.accOf`: `Sym.Kernel.guardCnt` asks it of a guard's count times the element's size,
and `Sym.Kernel.footOf` of each buffer of the footprint (`Sym.Kernel.footOf_fits`). -/
def Kernel.Extent.fits (l : Layout) (sp : Nat) (t : Kernel.Extent) : Bool :=
  !t.closed || decide (t.eval [] < 2 ^ ((l.ptr sp).1 - 1))

end MojoProof.Sem
