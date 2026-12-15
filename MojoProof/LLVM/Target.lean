import MojoProof.LLVM.Syntax
import MojoProof.Sem.Layout

/-!
# Targets

The code generators whose modules this library reads, as data (`Target.all`): for each, the
architectures its target triples name, the data layouts its LLVM backend writes and the calling
conventions of its definitions. NVPTX's 64-bit backend (`Target.nvptx`) is the first entry, the
AMDGPU backend at the architecture Triton writes for gfx942 (`Target.amdgpu`) the second. A module is read as the entry its triple's
architecture names, or as the first entry when it has no triple (`Module.target?`). A module with
no `target datalayout` line is read at LangRef's defaults ("If you don't specify the string, the
default specifications will be used": `Module.layoutText`), and a module whose layout differs from
each of the entry's layouts in some field LangRef defines is refused (`Module.layoutBad`, by
`Target.layoutBad` and `Target.diff`; for a module with no layout line the message says it has
none). LangRef, "Data Layout": the layout "is required to match what the ultimate code generator
expects". `Target.nvptxLayout` is the NVPTX entry's first layout as data, for programs built by
hand.

This module defines data and functions only; it proves nothing.
-/

namespace MojoProof.LLVM

/-- A code generator this library reads modules for: its name, the architectures of its triples,
the data layouts its backend writes and the calling conventions a definition may have. -/
structure Target where
  /-- Builds a target from its name, architectures and layouts. -/
  mk ::
  /-- The target's name, in messages. -/
  name : String
  /-- The architectures, the first identifier of a target triple (LangRef, "Target Triple":
  "ARCHITECTURE-VENDOR-OPERATING_SYSTEM"), that select this target. -/
  arches : List String
  /-- The `target datalayout` strings the target's backend writes, the one it writes at its
  default options first. -/
  layouts : List String
  /-- The calling conventions a definition of a module of this target may name (`none`, the C
  convention, is always allowed): its kernel and device conventions (`LLVM.Module.convsBad`). -/
  convs : List String
  /-- The prefix of the target-specific intrinsic names of this target (LangRef, "Intrinsic
  Functions": target-specific intrinsics are named `llvm.<target>.*`), refused in a module of
  another target (`LLVM.Module.foreignDecl`: at import, and at the start and the dispatch in a
  module whose triple is not NVPTX's). -/
  intrinsicPrefix : String
  /-- The number of threads of a warp (NVPTX) or wave (AMDGPU), the lanes that execute a
  collective of the target together: the width a lane index and a warp's or wave's lanes are
  counted at. -/
  wave : Nat
  deriving Repr, Inhabited

/-- The NVPTX backend with 64-bit addresses (architecture `nvptx64`; Mojo writes the triple
`nvptx64-nvidia-cuda`). Its layouts are the strings LLVM writes, not read from LLVM's sources:
the two 64-bit NVPTX layouts of LLVM 24.0.0git (Modular's build: the strings its
`libLLVMSupport.so` holds), at default options, where space 6 alone has 32-bit pointers, and with
short pointers, where spaces 3, 4, 5, 6, 7 and 101 have them (the layout of every corpus file
and every tests/triton file); and clang 15.0.7's at default options
(tests/foot/torchlean_staged.nvptx.ll:9), with no 32-bit space and no `i256` entry. In each,
`i64` and `i128` are aligned to their size, as are the 16- and 32-bit vectors, and `alloca` is in
space 0. Its warps are of 32 threads (PTX ISA 9.5, section 4.5.1: "The predefined integer
constant WARP_SZ specifies the number of threads per warp for the target platform; to date, all
target architectures have a WARP_SZ value of 32"). The
32-bit backend (`nvptx`) is not an entry. -/
def Target.nvptx : Target where
  name := "NVPTX"
  arches := ["nvptx64"]
  layouts := [
    "e-p6:32:32-i64:64-i128:128-i256:256-v16:16-v32:32-n16:32:64",
    "e-p3:32:32-p4:32:32-p5:32:32-p6:32:32-p7:32:32-p101:32:32-i64:64-i128:128-i256:256-v16:16-\
      v32:32-n16:32:64",
    "e-i64:64-i128:128-v16:16-v32:32-n16:32:64"]
  convs := ["ptx_kernel", "ptx_device"]
  intrinsicPrefix := "llvm.nvvm."
  wave := 32

/-- The AMDGPU backend at the architecture Triton 3.9.0 writes for gfx942 (its triple
`amdgpu9.42-amd-amdhsa`: tests/triton/vadd_b128_gfx942.ll:4), with the one layout of the gfx942
files (tests/triton/vadd_b128_gfx942.ll:3), the string Triton's bundled LLVM writes, not read from
LLVM's sources: 64-bit pointers in spaces 0, 1 and 4, 32-bit in 2, 3, 5 and 6; the buffer spaces
7, 8 and 9 non-integral (`ni:7:8:9`) with index widths below their sizes; `alloca` in space 5,
globals in space 1, the stack aligned to 32 bits, ELF mangling, the native widths 32 and 64. Its
definitions are `amdgpu_kernel` kernels. Its waves are of 64 threads: gfx942's default wavefront
size, which tests/triton/gen.py:111 gives Triton as the target's warp size
(`GPUTarget("hip", "gfx942", 64)`) and which neither gfx942 file changes (no `target-features`
attribute, so no `+wavefrontsize32`). -/
def Target.amdgpu : Target where
  name := "AMDGPU"
  arches := ["amdgpu9.42"]
  layouts := [
    "e-m:e-p:64:64-p1:64:64-p2:32:32-p3:32:32-p4:64:64-p5:32:32-p6:32:32-p7:160:256:256:32-\
      p8:128:128:128:48-p9:192:256:256:32-i64:64-v16:16-v24:32-v32:32-v48:64-v96:128-v192:256-\
      v256:256-v512:512-v1024:1024-v2048:2048-n32:64-S32-A5-G1-ni:7:8:9"]
  convs := ["amdgpu_kernel"]
  intrinsicPrefix := "llvm.amdgcn."
  wave := 64

/-- `Target.nvptx`'s first layout as `Sem.Layout.parse` reads it, written out as data (the parse
of that text gives it: MojoProofTest/Asm.lean checks it), so that a program built by hand has the
layout the importer gives a module with that `target datalayout` line: pointers of space 6 of 32
bits (indexed by 32), of every other space of 64; `i64`, `i128` and `i256` and the 16- and 32-bit vectors aligned
to their size; the native widths 16, 32 and 64; LangRef's defaults for the rest. -/
def Target.nvptxLayout : Sem.Layout where
  ptrs := [(6, 32, 32), (0, 64, 64)]
  ptrIdxs := [(6, 32), (0, 64)]
  ints := [(256, 256), (128, 128), (64, 64), (8, 8), (16, 16), (32, 32)]
  vecs := [(32, 32), (16, 16), (64, 64), (128, 128)]
  ptrPrefs := [(6, 32), (0, 64)]
  intPrefs := [(256, 256), (128, 128), (64, 64), (8, 8), (16, 16), (32, 32)]
  vecPrefs := [(32, 32), (16, 16), (64, 64), (128, 128)]
  natives := [16, 32, 64]

/-- The `target datalayout` line of target `t`'s first layout, ended by a space and no line
break: a module text written by hand that starts with it is read at that layout, its lines
numbered as without it (the parser's messages name a line). -/
def Target.layoutLine (t : Target) : String :=
  s!"target datalayout = \"{t.layouts.headD ""}\" "

/-- The table of targets this library reads: `Target.nvptx`, then `Target.amdgpu`. -/
def Target.all : List Target := [Target.nvptx, Target.amdgpu]

/-- The first field layout `l` gives otherwise than layout `t`, or `none` when they agree on every
field of `Sem.Layout`, the pointers, integers and vectors each at its effective value (what LLVM
reads, the defaults and the lookup rules of LangRef's "Data Layout" included), in this order: the
`alloca` address space; the pointers of every address space (`Sem.Layout.ptr`, size and ABI
alignment), compared at every space either lists and at one neither lists (past the largest), where
each gives its unlisted spaces' pointers; the ABI alignment of every integer width
(`Sem.Layout.intAlign`), compared at every width either lists and at one past the largest, as
`intAlign` is constant between two consecutive listed widths and past the largest; the ABI alignment
of every float size either lists, as the entry's or none, so an entry one layout lists and the other
does not (such as `f80`) is a difference: a policy stricter than LLVM's, whose lookup gives an
unlisted size an alignment (`x86_fp80` 16 bytes, with or without `f80:128`) where LangRef states
none; the ABI alignment of every vector size either lists, where both give an unlisted size its
natural alignment (its bytes rounded up to a power of two; LangRef on `ve`: "vectors are
element-aligned by default, rather than having natural alignment"); then the preferred alignments of
the same (`Sem.Layout.ptrPref`; an integer width's by `intAlign`'s rule over `intPrefs`, LLVM taking
both alignments from one entry), the aggregates' preferred alignment, the stack alignment (0
for an omitted `S`, LangRef's default `S0`, "natural stack alignment is unspecified": a written
`S0` is refused by `Sem.Layout.parse`), the native integer widths (as lists, in the order written:
this library's policy, LangRef calling them "a set of native integer widths", so the same widths
in another order are a difference), the mangling, the pointers' index widths of every space
(`Sem.Layout.ptrIdx`), the non-integral spaces (as lists, in the order written, the same policy)
and the globals' address space. `Sem.Layout.parse`
refuses every specification but at one value of the fields `Sem.Layout` does not hold (big-endian
`E`, `P` but `P0`, `F`, `ve`, an aggregate ABI alignment, flags and names), so two layouts it reads
agree on every field LangRef defines when this finds no difference.
Every size, alignment and offset the semantics computes (`Sem.Layout.size`, `align`, `fieldOffset`,
`storeSize`, `dense`) reads only the first five. -/
def Target.diff (l t : Sem.Layout) : Option String :=
  let past := fun (ks : List Nat) => ks ++ [ks.foldl max 0 + 1]
  let keys := fun (xs : List (Nat × Nat)) => xs.map (·.1)
  -- an entry's alignment, else the natural alignment of that many bits, in bits
  let eff := fun (xs : List (Nat × Nat)) (k : Nat) =>
    ((xs.find? (·.1 == k)).map (·.2)).getD (((k + 7) / 8).nextPowerOfTwo * 8)
  -- an entry's alignment, else that there is none
  let entry := fun (xs : List (Nat × Nat)) (k : Nat) =>
    ((xs.find? (·.1 == k)).map (s!"{·.2} bits")).getD "no entry"
  let spaces := past ((l.ptrs ++ t.ptrs).map (·.1) ++ keys (l.ptrPrefs ++ t.ptrPrefs))
  let ints := past (keys (l.ints ++ t.ints ++ l.intPrefs ++ t.intPrefs))
  let floats := keys (l.floats ++ t.floats ++ l.floatPrefs ++ t.floatPrefs)
  let vecs := keys (l.vecs ++ t.vecs ++ l.vecPrefs ++ t.vecPrefs)
  -- the first key of `ks` at which `f` reads the two layouts apart, with both readings
  let apart := fun (ks : List Nat) (what : Nat → String) (f : Sem.Layout → Nat → String) =>
    (ks.find? fun k => f l k != f t k).map fun k => s!"{what k} {f l k}, where it has {f t k}"
  [apart [0] (fun _ => "alloca in address space") fun x _ => s!"{x.allocaSpace}",
   apart spaces (s!"pointers of address space {·} of") fun x a =>
     s!"{(x.ptr a).1} bits aligned to {(x.ptr a).2}",
   apart ints (s!"i{·} aligned to") fun x w => s!"{x.intAlign w} bits",
   apart floats (s!"f{·} aligned to") fun x w => entry x.floats w,
   apart vecs (s!"vectors of {·} bits aligned to") fun x s => s!"{eff x.vecs s} bits",
   apart spaces (s!"pointers of address space {·} preferring") fun x a => s!"{x.ptrPref a} bits",
   apart ints (s!"i{·} preferring") fun x w =>
     s!"{({ x with ints := x.intPrefs }).intAlign w} bits",
   apart floats (s!"f{·} preferring") fun x w => entry x.floatPrefs w,
   apart vecs (s!"vectors of {·} bits preferring") fun x s => s!"{eff x.vecPrefs s} bits",
   apart [0] (fun _ => "aggregates preferring") fun x _ => s!"{x.aggPref} bits",
   apart [0] (fun _ => "the stack aligned to") fun x _ => s!"{x.stack} bits (0: unspecified)",
   if l.natives == t.natives then none else
     some s!"the native integer widths {l.natives}, where it has {t.natives}",
   apart [0] (fun _ => "the mangling") fun x _ => s!"\"{x.mangling}\"",
   apart spaces (s!"pointers of address space {·} indexed by") fun x a => s!"{x.ptrIdx a} bits",
   if l.unstable == t.unstable then none else
     some s!"the non-integral address spaces {l.unstable}, where it has {t.unstable}",
   apart [0] (fun _ => "globals in address space") fun x _ => s!"{x.globalSpace}"].findSome? id

/-- Why layout `l` (`Sem.Layout.parse`'s) is none of target `t`'s, or `none`: `none` when some
layout of `t.layouts` parses to one `Target.diff` finds no difference from; else, for each of
`t.layouts`, the first difference. -/
def Target.layoutBad (t : Target) (l : Sem.Layout) : Option String :=
  let whys := t.layouts.map fun s => match Sem.Layout.parse s with
    | .ok n => (Target.diff l n).map fun d => s!"{d} in \"{s}\""
    | .error e => some s!"\"{s}\" does not parse ({e})"
  if whys.any (·.isNone) then none else
    some s!"unsupported: the data layout is none of the {t.name} backend's, where LangRef (\"Data \
      Layout\") says the layout \"is required to match what the ultimate code generator \
      expects\": it gives {"; ".intercalate (whys.filterMap id)}"

/-- The target module `m` is read as: the first entry of `Target.all` whose architectures hold
its triple's (the text before the first `-`, all of it when there is none; compared as lists of
characters, which the kernel evaluates, as `Module.nvptxTriple` does), or the first entry when `m`
has no triple; `none` for a triple no entry names (`Module.tripleBad`). -/
def Module.target? (m : Module) : Option Target :=
  match m.triple with
  | none => Target.all.head?
  | some t => Target.all.find? (·.arches.any (·.toList == t.toList.takeWhile (· != '-')))

/-- The data layout text module `m` is read at: its `target datalayout`, else the empty text,
LangRef's defaults ("Data Layout": "If you don't specify the string, the default specifications
will be used"). -/
def Module.layoutText (m : Module) : String :=
  m.datalayout.getD ""

/-- Why module `m`, read at layout `l` (`Sem.Layout.parse` of `m.layoutText`), is refused by its
target (`Module.target?`), or `none`: `Target.layoutBad`'s reason, and when `m` has no `target
datalayout` line, that it has none and so is read at LangRef's defaults; `none` for a module of
no target (`Module.tripleBad` refuses it). -/
def Module.layoutBad (m : Module) (l : Sem.Layout) : Option String :=
  (m.target?.bind (·.layoutBad l)).map fun e => if m.datalayout.isSome then e else
    s!"{e}; the module has no target datalayout line, and LangRef (\"Data Layout\") says \"If \
      you don't specify the string, the default specifications will be used\""

end MojoProof.LLVM
