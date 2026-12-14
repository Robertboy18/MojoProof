import MojoProof.Kernels.FootCmd
import MojoProofTest.FootHalf

/-!
# A footprint whose extent reaches the bound of its space

`Kernel.footOf` (MojoProof/Kernels/Foot.lean) refuses a footprint with a buffer whose extent
names no argument (`Kernel.Extent.closed`) and is at or above the bound `Kernel.Foot.Pre`'s field
`nowrap` asks of it in its space, `2 ^ 63` bytes for 64-bit pointers (`Kernel.Extent.fits`, the
check of both routes of `Kernel.accOf`): such an extent has that value at every arguments, so no
arguments and memory meet the caller's side, and a family at it would hold at no launch. It does
not compare an extent that names an argument with the bound. Three kernels written by hand, not
compiled, each tests/foot/half_copy.nvptx.ll (MojoProofTest/FootHalf.lean) with its source read
at another cell than `i / 2`: two at a literal cell, a read at a bounded index (`Kernel.idxUb`,
exactly the literal), the source's extent the literal plus one times 4 bytes (`Kernel.idxCnt`),
and one at the cell `i` plus a literal.

* `over` (tests/foot/half_lit_over.nvptx.ll): the cell `2 ^ 61 - 1`, a source of `2 ^ 63` bytes,
  at the bound: `mojo_foot` refuses it, naming no reason (`#guard_msgs`), and `Kernel.footOf`
  gives `none` at its paths (`overFam.paths`, which `mojo_kernel` adds after it).
* `atMax` (tests/foot/half_lit_max.nvptx.ll): the cell `2 ^ 61 - 2`, a source of `2 ^ 63 - 4`
  bytes, the largest a source of floats can have below the bound: `Kernel.footOf` accepts it
  (`#guard`, with that extent), and `mojo_foot` refuses only its witness, whose source block
  would hold `2 ^ 63 - 4` bytes, past the witness's limit of `2 ^ 20` bytes (`#guard_msgs`; its
  limit of `2 ^ 16` is on the nodes of a `byval` argument's zero value).
* `addOver` (tests/foot/half_add_over.nvptx.ll): the cell `i + (2 ^ 61 - 1)`, a source whose
  extent names the count `%2` (`Kernel.idxCnt` of the bound `%2 - 1 + (2 ^ 61 - 1)`, with its
  obligations) and is at least `2 ^ 63` bytes at every arguments (an `example`), so that no
  caller meets the footprint: `Kernel.footOf` accepts it, as `Kernel.Extent.fits` passes every
  extent that names an argument (`#guard`), and `mojo_foot` refuses its witness (`#guard_msgs`).
* `footOfNoFits`, `Kernel.footOf` without the check (a mutant): it accepts `over`, with the
  source's extent `2 ^ 63` bytes, and gives `atMax` the same buffers as `Kernel.footOf`.
* The two examples: `Kernel.footOf_fits` and `Kernel.footOf_closed` at `atMax`'s paths.

The module imports MojoProofTest/FootHalf.lean (and so MojoProof.Kernels.Vadd) and sets
`mojo_kernel.share`, so that the blocks and summaries equal to half_copy's (its blocks 0 and 2,
and `half_safe`'s summary of block 0) are that module's definitions and those equal to
vector_addition's are that kernel's, not the same values defined again.
-/

namespace MojoProofTest.FootFits

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym

set_option mojo_import.root "tests/foot" in
mojo_import "half_lit_over.nvptx.ll" as over

set_option mojo_import.root "tests/foot" in
mojo_import "half_lit_max.nvptx.ll" as atMax

/-- error: mojo_foot: Kernel.footOf gives no footprint of the paths
MojoProofTest.FootFits.overFam.paths of over.fn_0, nor of them read on their edges
(Kernel.edges) -/
#guard_msgs (whitespace := lax) in
set_option mojo_kernel.share true in
mojo_foot overFam := over.prog over.fn_0
set_option mojo_kernel.share true in
mojo_kernel overFam := over.prog over.fn_0 reads p0 := a0, p1 := a1 scalars p2 := a2

-- The source's extent at `2 ^ 61 - 1` is `2 ^ 63` bytes, at the bound: no footprint.
#guard (Kernel.footOf over.prog over.fn_0 overFam.paths).isNone

/-- error: mojo_foot: no witness of the footprint of atMax.fn_0: its blocks at the witness's
arguments hold 9223372036854775804 bytes ([9223372036854775804, 0]), more than the witness's limit
of 2 ^ 20 bytes, checked before any byte is built -/
#guard_msgs (whitespace := lax) in
set_option mojo_kernel.share true in
mojo_foot atMaxFam := atMax.prog atMax.fn_0
set_option mojo_kernel.share true in
mojo_kernel atMaxFam := atMax.prog atMax.fn_0 reads p0 := a0, p1 := a1 scalars p2 := a2

-- At `2 ^ 61 - 2` the source's extent is `2 ^ 63 - 4` bytes, below the bound: the footprint, the
-- source read at the literal (no obligations), the destination written at the guard's count.
#guard (Kernel.footOf atMax.prog atMax.fn_0 atMaxFam.paths).map (·.bufs) == some
  [{ param := 0, align := 4, reads := true, writes := false, space := 0, inv := true,
     extent := .mul (Kernel.idxCnt ⟨.const (2 ^ 61 - 2), 64, true, []⟩) (.const 4) },
   { param := 1, extent := .mul (.word 2) (.const 4), align := 4, reads := false, writes := true,
     space := 0, inv := false }]
#guard ((Kernel.footOf atMax.prog atMax.fn_0 atMaxFam.paths).map
  (·.bufs.map (·.extent.eval []))) == some [2 ^ 63 - 4, 0]

set_option mojo_import.root "tests/foot" in
mojo_import "half_add_over.nvptx.ll" as addOver

/-- error: mojo_foot: no witness of the footprint of addOver.fn_0: its blocks at the witness's
arguments hold 9223372036854775808 bytes ([9223372036854775808, 0]), more than the witness's limit
of 2 ^ 20 bytes, checked before any byte is built -/
#guard_msgs (whitespace := lax) in
set_option mojo_kernel.share true in
mojo_foot addOverFam := addOver.prog addOver.fn_0
set_option mojo_kernel.share true in
mojo_kernel addOverFam := addOver.prog addOver.fn_0 reads p0 := a0, p1 := a1 scalars p2 := a2

/-- The source's extent `Kernel.footOf` gives `addOver`: the count of the bound
`%2 - 1 + (2 ^ 61 - 1)` of the cell `i + (2 ^ 61 - 1)`, under the obligations that `%2` is below
`2 ^ 31` and `2 ^ 64` and the bound below `2 ^ 64`, times 4 bytes. -/
def addOverSrc : Kernel.Extent :=
  let hi := .add (.sub (.word 2) (.const 1)) (.const (2 ^ 61 - 1))
  .mul (Kernel.idxCnt ⟨hi, 64, true, [(.word 2, 31), (.word 2, 64), (hi, 64)]⟩) (.const 4)

-- `Kernel.footOf` accepts `addOver`, with that source extent, which names `%2` and so passes
-- `Kernel.Extent.fits` without a comparison with the bound.
#guard (Kernel.footOf addOver.prog addOver.fn_0 addOverFam.paths).map (·.bufs.map (·.extent)) ==
  some [addOverSrc, .mul (.word 2) (.const 4)]
#guard !addOverSrc.closed && addOverSrc.fits addOver.prog.layout 0

-- `addOver`'s source extent is at least `2 ^ 63` at every arguments: at a count below `2 ^ 31` it
-- is `4 * (%2 - 1 + 2 ^ 61)`, and at any other `4 * 2 ^ 64`; so `Kernel.Foot.Pre`'s field `nowrap`,
-- which asks it below `2 ^ 63` in space 0 of 64-bit pointers, holds at no arguments, though
-- `Kernel.footOf` gives the footprint.
example (args : List Val) : 2 ^ 63 ≤ addOverSrc.eval args := by
  simp only [addOverSrc, Kernel.idxCnt, List.foldr_cons, List.foldr_nil, Kernel.Extent.eval,
    Nat.div_eq_zero_iff_lt (Nat.two_pow_pos _)]
  split_ifs <;> omega

/-- `Kernel.footOf` without its check of the buffers' extents (`Kernel.Extent.fits`), a mutant:
the body of `Kernel.footOf` without that check. -/
def footOfNoFits (P : Program) (fn : Func) (paths : List (List (Nat × List Cond × Summary))) :
    Option Kernel.Foot :=
  if !fn.params.all Kernel.byvalOne || !fn.byvalPlaced P.layout (fn.params.map fun _ => .undef) ||
      !(Kernel.fnStride fn).all (fun C => decide (C < 2 ^ 31))
  then none else
  match paths.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] [] p with
  | none => none
  | some accs =>
    match accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] with
    | none => none
    | some bufs =>
      if !(bufs.all fun e => !e.writes || Kernel.guardExt e.extent) then none else
      let s₀ := (accs.flatten.filterMap (·.2)).eraseDups
      let s₁ := s₀ ++ Kernel.bitScalars fn paths s₀ bufs
      let scalars := s₁ ++ Kernel.prodScalars fn bufs s₁
      let words := (Kernel.bitWords fn paths s₀).filter fun qw => !scalars.any (·.param == qw.1)
      let sc := scalars.map (·.param) ++ words.map (·.1) ++ Kernel.defArgs fn
      if (bufs.all fun e => e.xor.all fun q => scalars.any (·.param == q)) &&
          (bufs.all fun e => !(e.inv && e.writes)) &&
          (scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) &&
          (paths.all fun p => Kernel.pathConds P fn (p.length + 1) sc [] p) &&
          paths.all fun p => Kernel.pathObls P fn (p.length + 1) sc (bufs.map (·.param)) [] p &&
            Kernel.pathStores P fn (p.length + 1) sc [] p then
        some { bufs, scalars, launch := Kernel.launchOf P fn, maps := [], words }
      else none

-- The mutant accepts `over`, its source's extent `2 ^ 63` bytes, which no caller's side meets;
-- at `atMax` it gives `Kernel.footOf`'s buffers.
#guard ((footOfNoFits over.prog over.fn_0 overFam.paths).map
  (·.bufs.map (·.extent.eval []))) == some [2 ^ 63, 0]
#guard (footOfNoFits atMax.prog atMax.fn_0 atMaxFam.paths).map (·.bufs) ==
  (Kernel.footOf atMax.prog atMax.fn_0 atMaxFam.paths).map (·.bufs)

-- `Kernel.footOf_fits` at `atMax`'s paths: each buffer's extent passes `Kernel.Extent.fits`.
example {F : Kernel.Foot} (hF : Kernel.footOf atMax.prog atMax.fn_0 atMaxFam.paths = some F) :
    ∀ e ∈ F.bufs, e.extent.fits atMax.prog.layout e.space = true :=
  Kernel.footOf_fits hF

-- `Kernel.footOf_closed` there: the source's extent, closed, is below `2 ^ 63` at every
-- arguments, in space 0 of 64-bit pointers.
example {F : Kernel.Foot} (hF : Kernel.footOf atMax.prog atMax.fn_0 atMaxFam.paths = some F)
    {e : Kernel.FootBuf} (he : e ∈ F.bufs) (hc : e.extent.closed = true) (h0 : e.space = 0)
    (args : List Val) : e.extent.eval args < 2 ^ 63 := by
  have h := Kernel.footOf_closed hF he hc args
  have hp : (atMax.prog.layout.ptr 0).1 = 64 := by decide +kernel
  rw [h0, hp] at h
  exact h

end MojoProofTest.FootFits
