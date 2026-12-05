import MojoProof.Tile.MatVec
import MojoProof.Sem.Grid

/-!
# The stored words of a warp per output, one form for rows and columns

A kernel that reduces each output with one warp and stores it from lane 0 is stated, at its end
memory, by three definitions shared by every such kernel:

* `warpObs`: for every layout `l`, float type `ft`, launch, count `M` and output block `p0`, the
  words of type `ft` that thread `32 i` loads at offset `i · l.stored (.fp ft)` of `p0`, for each
  `i < M`; thread `32 i` is lane 0 of warp `i` when 32 divides the block's volume, as at
  gemv_kernel's and gevm_kernel's launches (both binary32, 4 bytes a word);
* `WarpWords`: for every float type, count, flag, oracle sequences `o` and pairs `P`, each output
  `j` loads as a word of the type NaN-equal to `MojoProof.Sem.warpDot c (o j) (P j)`;
* `Loads`: for every float type, index type and property `Q` of words, the outputs load as words
  `W` of the type that meet `Q`; at `Q` a spec's rule, the words meet the rule.

`WarpWords.loads` gives `Loads` at every property that NaN-equal words meet. At
`P = MojoProof.Sem.matVecPairs A v` (rows of gemv_kernel) the words meet
`MojoProof.Core.Spec.matVec`'s rule (`MojoProof.Tile.warpDot_matVec_holds`); at
`P = MojoProof.Sem.vecMatPairs A B` (columns of gevm_kernel) they meet `MojoProof.Core.Spec.vecMat`'s
(`MojoProof.Tile.warpDot_vecMat_holds`). Which run stores the words is a premise of every use; this
module proves nothing about a run. docs/proofs/tile.md says which kernel uses each.

`Cells` states output words in the blocks' form, an equation per output cell
(`MojoProof.Sym.Elem.word`), for every layout, float type, block, count and words; `warpObs_cells`
gives it from `warpObs`'s loads at every layout and float type, by `word_of_load` (a load that
returns a float reads it from its cell, for every layout, float type, memory and pointer).
-/

namespace MojoProof.Tile

open MojoProof.LLVM MojoProof.Sem FloatLib.Floats.Formats.BinaryInterchange

/-- **Outputs that load as words meeting a property**: for every float type `t`, index type `ι`,
property `Q` of words of `t`'s format and loads `f`, every output `i` loads as `Val.ofFloat t (W i)`
for words `W` that meet `Q`. At `Q` a spec's rule at its encoding and input words, the stored
words meet the rule. -/
def Loads {ι : Type} (t : FloatTy) (Q : (ι → Model t.fmt) → Prop) (f : ι → Except Fault Val) :
    Prop :=
  ∃ W : ι → Model t.fmt, (∀ i, f i = .ok (Val.ofFloat t (W i))) ∧ Q W

/-- **Outputs that load as a warp's dot products**: for every float type `t`, count `N`, flag `c`,
oracle sequences `o j` and pairs `P j` of each output and loads `f`, each output `j < N` loads as
`Val.ofFloat t x` for a word `x` that is `MojoProof.Sem.warpDot c (o j) (P j)` or both are NaNs
(`NaNEq`). -/
def WarpWords {N : Nat} (t : FloatTy) (c : Bool) (o : Fin N → Nat → Nat → Nat × Nat)
    (P : Fin N → List (Model t.fmt × Model t.fmt)) (f : Fin N → Except Fault Val) : Prop :=
  ∀ j : Fin N, ∃ x, f j = .ok (Val.ofFloat t x) ∧ NaNEq x (warpDot c (o j) (P j))

/-- **A warp's dot products load as words meeting every property they meet**: for every float type
`t`, count `N`, flag `c`, oracle sequences `o`, pairs `P`, loads `f` and property `Q` that every
words NaN-equal to the outputs' `warpDot c (o j) (P j)` meet, `WarpWords t c o P f` gives
`Loads t Q f`, at the words the outputs load as. -/
theorem WarpWords.loads {N : Nat} {t : FloatTy} {c : Bool} {o : Fin N → Nat → Nat → Nat × Nat}
    {P : Fin N → List (Model t.fmt × Model t.fmt)} {f : Fin N → Except Fault Val}
    {Q : (Fin N → Model t.fmt) → Prop} (h : WarpWords t c o P f)
    (hQ : ∀ W : Fin N → Model t.fmt, (∀ j, NaNEq (W j) (warpDot c (o j) (P j))) → Q W) :
    Loads t Q f :=
  ⟨fun j => (h j).choose, fun j => (h j).choose_spec.1, hQ _ fun j => (h j).choose_spec.2⟩

/-- **The words thread `32 i` loads at its output's cell**, for every layout `l`, float type `ft`,
launch `L`, count `M`, output block `p0` and memory `m`: output `i`'s load of `ft` at offset
`i · l.stored (.fp ft)` of `p0` (cell `i` of a contiguous row from offset 0), aligned to
`l.stored (.fp ft)` bytes, by thread `32 i` of `L` (`⟨32 i, 32 i / volume L.block⟩`, the `who` the
start gives it), for each `i < M`. It reads only the blocks and names no start's contexts. Thread
`32 i` has the lane `32 i % volume L.block % 32` (`MojoProof.Sem.Launch.env`). When 32 divides
`volume L.block`, as at gemv_kernel's launches (`32 ∣ L.block .x`, one-dimensional blocks) and
gevm_kernel's (blocks of 1024 threads), whose premises give it, that lane is 0 and threads `32 i`
to `32 i + 31` are one warp of one block, so the words are those lane 0 of warp `i` loads. At
other block sizes thread `32 i` need not be lane 0: at a block of 33 threads, thread 64 has lane
31. gemv_kernel's rows and gevm_kernel's columns are its cases at binary32 (`.float`, 4 bytes,
offset `4 i`) and their programs' layouts, which are the same layout. -/
def warpObs (l : Layout) (ft : FloatTy) (L : Launch) (M p0 : Nat) (m : Mem) :
    Option (Fin M → Except Fault Val) :=
  some fun i => m.load l ⟨32 * i.val, 32 * i.val / volume L.block⟩ 0 (.fp ft)
    ⟨p0, ((i.val * l.stored (.fp ft) : Nat) : Int)⟩ (some (l.stored (.fp ft)))

-- `warpObs`' definition at f6df072, binary32 at offset `4 i` and alignment 4: the case `.float` at
-- every layout that stores a binary32 in 4 bytes.
example (l : Layout) (L : Launch) (M p0 : Nat) (m : Mem) (hs : l.stored (.fp .float) = 4) :
    warpObs l .float L M p0 m = some fun i => m.load l ⟨32 * i.val, 32 * i.val / volume L.block⟩ 0
      (.fp .float) ⟨p0, ((i.val * 4 : Nat) : Int)⟩ (some 4) := by
  rw [warpObs, hs]

/-- **Output words in the blocks**, for every layout `l`, float type `ft`, output block `p`, count
`M`, words `r` and blocks `B`: for each `k < M`, cell `k` of block `p` of `B`, `l.stored (.fp ft) *
k` bytes into it (the contiguous row-major layout from offset `0`), holds the float `r k` of type
`ft` (`MojoProof.Sym.Elem.word`). A kernel's output words as an equation per output cell, the form
in which scripts/L3Programs.lean's determination rule reads a relation of the blocks. -/
def Cells (l : Layout) (ft : FloatTy) (p M : Nat) (r : Fin M → Model ft.fmt)
    (B : Nat → Option Sem.Block) : Prop :=
  ∀ k (h : k < M), Sym.Elem.word l ft p (fun k => l.stored (.fp ft) * k) B k = some (r ⟨k, h⟩)

/-- **A load that returns a float reads it from its cell**, for every layout `l`, float type `ft`,
memory `m`, thread `w`, space `a`, block `b`, cells `cell`, element `k`, alignment `al` and word
`x`: if the load of `ft` at offset `cell k` of block `b` returns `Val.ofFloat ft x`, cell `cell k`
of block `b` of `m`'s blocks holds `x` (`MojoProof.Sym.Elem.word`): the load's check gives the
block `m.blocks b` and the offset (`Mem.check_inv`), whose bytes decode to the load's value. -/
theorem word_of_load {l : Layout} {ft : FloatTy} {m : Mem} {w : Who} {a b : Nat}
    {cell : Nat → Nat} {k : Nat} {al : Option Nat} {x : Model ft.fmt}
    (h : m.load l w a (.fp ft) ⟨b, (cell k : Int)⟩ al = .ok (.ofFloat ft x)) :
    Sym.Elem.word l ft b cell m.blocks k = some x := by
  unfold Mem.load at h
  cases hc : m.check l w a ⟨b, (cell k : Int)⟩ (l.stored (.fp ft)) al with
  | error e => simp [hc, bind, Except.bind] at h
  | ok r =>
    obtain ⟨blk, o⟩ := r
    obtain ⟨hb, -, -, -, -, -, -, ho⟩ := Mem.check_inv hc
    simp only [Int.toNat_natCast] at hb ho
    subst ho
    simp only [hc, bind, Except.bind] at h
    cases hd : l.decode (.fp ft) (blk.read (cell k) (l.stored (.fp ft))) with
    | none => simp [hd, throw, throwThe, MonadExceptOf.throw] at h
    | some v =>
      simp only [hd, pure, Except.pure, Except.ok.injEq] at h
      subst h
      simp [Sym.Elem.word, hb, hd]

/-- **A warp's stored words in the blocks**, for every layout `l`, float type `ft`, launch `L`,
count `M`, output block `p0`, memory `m`, loads `f` and words `r`: if `warpObs l ft L M p0 m` is
`some f` and each output `i` loads as `Val.ofFloat ft (r i)`, then for each `i < M` cell `i` of
block `p0` of `m`'s blocks holds `r i` (`Cells`, by `word_of_load`). -/
theorem warpObs_cells {l : Layout} {ft : FloatTy} {L : Launch} {M p0 : Nat} {m : Mem}
    {f : Fin M → Except Fault Val} {r : Fin M → Model ft.fmt}
    (ho : warpObs l ft L M p0 m = some f) (hr : ∀ i, f i = .ok (Val.ofFloat ft (r i))) :
    Cells l ft p0 M r m.blocks := by
  simp only [warpObs, Option.some.injEq] at ho
  subst ho
  intro k hk
  have h := hr ⟨k, hk⟩
  dsimp only at h
  rw [Nat.mul_comm k (l.stored (.fp ft))] at h
  exact word_of_load (cell := fun k => l.stored (.fp ft) * k) h

-- `warpObs_cells`' statement at f6df072, at every layout that stores a binary32 in 4 bytes and
-- `warpObs` at binary32, from `warpObs_cells`.
example {l : Layout} {L : Launch} {M p0 : Nat} {m : Mem}
    {f : Fin M → Except Fault Val} {r : Fin M → Model FloatTy.float.fmt}
    (_hs : l.stored (.fp .float) = 4) (ho : warpObs l .float L M p0 m = some f)
    (hr : ∀ i, f i = .ok (Val.ofFloat .float (r i))) : Cells l .float p0 M r m.blocks :=
  warpObs_cells ho hr

end MojoProof.Tile
