import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.VaddFoot
import MojoProofTest.Kernel
import MojoProofTest.FootXor

/-!
# A footprint with a map: a guard's bound read from a map's entry

map_guard (tests/foot/map_guard.nvptx.ll, written by hand, not compiled): every thread loads the
`i32` word `r` at cell 0 of the map `%0` (an explicit `i32` `getelementptr`), computes
`x = %2 & 1`, and reads the float at cell `x` of `%1` only when `x <u zext r`. The index `x` reads
no load (`Kernel.wordW`); only the guard's right operand does.

* `mg_nomap`: at no map `Kernel.footWith` gives no footprint, as the paths' accesses at no map
  fail (`Kernel.pathAccs` at `[]`): the guard's right operand, a loaded word, has no bound there.
* `mg_foot`: `Kernel.footOf` gives the footprint with the map `[(0, .word 2)]` (the map's words
  below the unsigned value of `%2`, `Kernel.footMaps`' second list), the two buffers read and not
  written, the map's one cell of 4 bytes and the data's `((%2 - 1) - 1) + 1` cells of 4 bytes
  (the guard bounds `x` by the map's entry, which `Kernel.mapBnd` bounds by `%2 - 1`), no scalar,
  the word `%2` of 64 bits (`Kernel.bitWords`, its `and`), and the launch test `Kernel.launchOf`.
* `mgFam` (`mojo_foot`): `Kernel.Safe` at every launch passing that launch test whose arguments
  and memory meet `Kernel.Foot.Pre`; its witness `mgFam.wit` has `%2 = 1`, the least word above 0
  (`footWitness`): its map's cell, a zero word, is below 1, and at `%2 = 0` it is not (`preWhy`
  names the map).
* `mg_load_maps`: `Kernel.Foot.load_maps` at the map, every premise discharged at the start of one
  thread on the arguments `%2 = 3` (`mgArgs`) and the memory of the map's cell 2 and two data
  cells (`mgMem`); `mg_load_two`: the map's load of the entry block meets the antecedent of
  `Kernel.MapLoads` there, at the word 2, and `mg_load_maps` gives `2 < 3`.
* `Kernel.footOf_some`, the paths' accesses at no map, asks `F.maps = []`: at map_guard its
  conclusion without that premise is false (an `example`); `vadd_nomap` is it at
  vector_addition's footprint, which has no map.
* `mgUnused`: map_guard's text with an `i64` parameter `%unused` before `%2`. At
  `range(i64 0, 1)` `Kernel.footOf` does not take its map (`Kernel.Foot.mapWit`, the witness's own
  test, `Kernel.Foot.witWord`), so the map is `%2`'s and `footWitness` gives a witness; at
  `%unused`'s map it would give none (`mgWit`).
* `mgTwoText`: `%unused` under both `range(i64 0, 2)` and `range(i64 -1, 1)`. The importer
  refuses it (`Parser.attrs`: a repeated `range`, of which LLVM's reader keeps the last); the
  witness's test `Kernel.Foot.witWord`, given a list of attributes, reads all of its ranges at
  once (on the two ranges, which have only 0 in common, no word above 0). `Kernel.footOf` takes
  no map whose parameter is a scalar of the footprint with a bound of 1 or less either, as the
  witness has no word above 0 below it.
-/

namespace MojoProofTest.FootMap

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProof.Kernels MojoProofTest.Kernel

set_option mojo_kernel.share true

set_option mojo_import.root "tests/foot" in
mojo_import "map_guard.nvptx.ll" as mg

mojo_foot mgFam := mg.prog mg.fn_0

example := mgFam.wit

/-- **At no map map_guard has no footprint**, by evaluation: `Kernel.footWith` at `[]` gives
none, as the paths' accesses at no map fail (`Kernel.pathAccs` at `[]`). -/
theorem mg_nomap : Kernel.footWith mg.prog mg.fn_0 [] mgFam.paths = none ∧
    (mgFam.paths.mapM fun p => Kernel.pathAccs mg.prog mg.fn_0 (p.length + 1) [] [] [] p) =
      none :=
  ⟨Option.isNone_iff_eq_none.1 (by decide +kernel), Option.isNone_iff_eq_none.1 (by decide +kernel)⟩

/-- **`Kernel.footOf` gives map_guard a footprint with a map**, by evaluation: its buffers
(the map `%0`, one cell of 4 bytes, and the data `%1`, `((%2 - 1) - 1) + 1` cells of 4 bytes,
both read and not written), no scalar, its word (`%2`, 64 bits), its maps (`%0`'s words below
the unsigned value of `%2`) and its launch test (`Kernel.launchOf`: no buffer is written, so the
test asks no one thread), so its maps are not empty. -/
theorem mg_foot :
    mgFam.foot.bufs =
      [{ param := 0, extent := .mul (.add (.const 0) (.const 1)) (.const 4), align := 4,
          reads := true, writes := false, space := 1, inv := false, xor := none },
        { param := 1,
          extent := .mul (.add (.sub (.sub (.word 2) (.const 1)) (.const 1)) (.const 1)) (.const 4),
          align := 4, reads := true, writes := false, space := 1, inv := false, xor := none }] ∧
    mgFam.foot.scalars = [] ∧ mgFam.foot.words = [(2, 64)] ∧
    mgFam.foot.maps = [(0, .word 2)] ∧
    (∀ L, mgFam.foot.launch L = Kernel.launchOf mg.prog mg.fn_0 L) ∧ mgFam.foot.maps ≠ [] := by
  have hm : mgFam.foot.maps = [(0, .word 2)] := by decide +kernel
  refine ⟨by decide +kernel, by decide +kernel, by decide +kernel, hm, fun L => ?_,
    by rw [hm]; exact List.cons_ne_nil _ _⟩
  have hw : (mgFam.foot.bufs.any fun e => e.writes && Kernel.unitExt e.extent &&
      mgFam.paths.any fun p => Kernel.pathBase mg.prog.layout mg.fn_0 (p.length + 1) e.param [] p) =
        false := by decide +kernel
  rw [(Kernel.footOf_parts mgFam.foot_eq).choose_spec.2.2.2.1]
  simp only [hw, Bool.not_false, Bool.true_or, Bool.true_and]

/-- The arguments of `mgFam.wit` but for `%2 = 0`: the map in block 1, the data in block 2. -/
def mgArgs0 : List Val := [Witness.ptr 1, Witness.ptr 2, Witness.int 64 0]

/-- The memory of `mgFam.wit` (`Witness.mem`): 4 zero bytes for the map, its one `i32` cell, and 4
for the data, its extent at `%2` 0 or 1, both read-only. -/
def mgMem1 : Mem := Witness.mem mg.prog.layout [(1, List.replicate 4 0), (1, List.replicate 4 0)]
  [true, true]

/-- `mgFam`'s witness: one thread (`launch2 1 1 1 1`, map_guard has no `"nvvm.reqntid"`), the
map's and the data's 4 zero bytes, both read-only, and `%2 = 1`, the least word above 0
(`footWitness` at the map's extent `.word 2`). -/
example : mgFam.foot.launch (launch2 1 1 1 1) = true ∧
    mgFam.foot.Pre mg.fn_0 mg.prog.layout [Witness.ptr 1, Witness.ptr 2, Witness.int 64 1]
      (Witness.mem mg.prog.layout [(1, List.replicate 4 0), (1, List.replicate 4 0)]
        [true, true]) :=
  mgFam.wit

-- At `%2 = 0` the map's zero cell is not below the map's extent, and `preWhy` names the map; at
-- `%2 = 1` every conjunct passes.
#guard (preWhy mgFam.foot mg.fn_0 mg.prog.layout mgArgs0 (dataView mgMem1)).any
  (·.startsWith "the map of parameter a0")
#guard (preWhy mgFam.foot mg.fn_0 mg.prog.layout (mgArgs0.set 2 (Witness.int 64 1))
  (dataView mgMem1)).isNone

/-- The arguments of the test's launch: the map in block 1, the data in block 2, `%2 = 3`. -/
def mgArgs : List Val := [Witness.ptr 1, Witness.ptr 2, Witness.int 64 3]

/-- The memory of the test's launch (`Witness.mem`): the map's one `i32` cell holding 2 (block 1)
and the data's two zero cells of 4 bytes (block 2), both read-only. -/
def mgMem : Mem := Witness.mem mg.prog.layout [(4, [2]), (4, [0, 0])] [true, true]

/-- **The caller's side of map_guard's footprint at `mgArgs` and `mgMem`**: the map's cell 2 is
below `%2 = 3`, the data's 8 bytes are its extent at 3 (`((3 - 1) - 1) + 1` cells of 4 bytes), by
`Kernel.Foot.pre?_sound` and evaluation at `Kernel.Foot.pre?_of_data`; and the launch `Launch.one`
(one block of one thread) passes the footprint's launch test. -/
theorem mg_pre :
    mgFam.foot.launch Launch.one = true ∧ mgFam.foot.Pre mg.fn_0 mg.prog.layout mgArgs mgMem :=
  ⟨by decide +kernel, Kernel.Foot.pre?_sound (Witness.mem_free _ _)
    ((Kernel.Foot.pre?_of_data _ _ _ _ (Witness.mem_data _ _) (Witness.mem_pos _ _)
      (Witness.mem_zero _ _)).trans (by decide +kernel))⟩

/-- The start of map_guard at `Launch.one`, `mgArgs` and `mgMem`, at address choice `ch₀` and oracle
`ω₀`: its grid and contexts, by evaluation (the empty grid if it faults). -/
def mgRun : Grid × (Nat → Ctx) :=
  match Grid.start mg.prog mg.fn_0 Launch.one mgArgs mgMem ch₀ ω₀ with
  | .ok r => r
  | .error _ => (⟨#[], {}⟩, fun _ => MojoProofTest.SymRun.ctx0)

/-- **The start at `Launch.one` is `mgRun`**, by evaluation. -/
theorem mg_start :
    Grid.start mg.prog mg.fn_0 Launch.one mgArgs mgMem ch₀ ω₀ = .ok (mgRun.1, mgRun.2) :=
  rfl

/-- Thread 0's frame at the start `mgRun` (`MojoProofTest.SymRun.frame4 0` if it has none). -/
def mgFr : Frame := ((Grid.thread mgRun.1 0).frames.head?).getD (MojoProofTest.SymRun.frame4 0)

/-- Thread 0's entry valuation at the start `mgRun`: its context, step 0, the start's memory and
its frame. -/
def mgV : Valuation := Valuation.entry (mgRun.2 0) 0 mgRun.1.mem mgFr

/-- **`Kernel.Foot.load_maps` at map_guard's map**, a test of it at one launch, not a kernel
theorem: at the start `mgRun` of one thread on `mgArgs` and `mgMem` (`mg_pre`), thread 0's entry
valuation `mgV` on the start's memory (which `Kernel.Foot.Keeps` keeps at itself,
`Kernel.Foot.Keeps.refl`), the first path's entry block and fuel 4, the maps' loads hold
(`Kernel.MapLoads` at `[(0, .word 2)]`): each `i32` load through a `getelementptr` on the map's
base gives a word below `%2 = 3`. Every premise by evaluation or by the start
(`Kernel.start_frame_fn`). -/
theorem mg_load_maps : Kernel.MapLoads mg.prog mg.fn_0 4 mgFam.foot.maps mgV 3 mgFam.b0.obls
    mgFam.b0 [] mgArgs := by
  have hsz : 0 < mgRun.1.threads.size := by decide +kernel
  obtain ⟨t, f, h1, h2, -, -⟩ := Kernel.start_frame_fn mg_start (by rfl) 0 hsz
  have hf : (Grid.thread mgRun.1 0).frames = [mgFr] := by
    simp only [mgFr, Grid.thread, h1, h2, List.head?_cons, Option.getD_some]
  have hp : ∃ q, (3, mgFam.b0.obls, mgFam.b0) :: q ∈ mgFam.paths := ⟨_, List.mem_cons_self⟩
  obtain ⟨q, hp⟩ := hp
  exact Kernel.Foot.load_maps mgFam.foot_eq (by decide +kernel) mg_pre.2 mg_start hsz hf
    Kernel.Foot.Keeps.refl 0 hp List.nil_prefix
    (MojoProofTest.FootXor.noPhi_of_all (by decide +kernel)) (Kernel.footOf_maps_ro mgFam.foot_eq)
    4

/-- **The map rule's antecedent has a member at map_guard**, a test at one launch, not a kernel
theorem: the entry block's node 1 is the `i32` load (`Kernel.intLoadW`) at statement 1 of block 3
through node 0, a `getelementptr` on the map's base (`Kernel.gepBuf` reads parameter 0), an effect
of the block, and at thread 0's entry valuation `mgV` it gives the word 2 (the map's cell in
`mgMem`), by evaluation; `mg_load_maps` there gives `2 < 3` (`%2`). -/
theorem mg_load_two : mgFam.b0.nodes[1]? = some (SNode.load 3 1 (.node 0)) ∧
    SEff.load 3 1 (.node 0) ∈ mgFam.b0.effs ∧
    Kernel.gepBuf mg.prog.layout mg.fn_0 4 [mgFam.b0] (.node 0) = some 0 ∧
    Kernel.intLoadW mg.fn_0 3 1 = some 32 ∧
    (SNode.load 3 1 (.node 0)).eval mgV (vals mgV (mgFam.b0.nodes.take 1)) = .ok (.bits 32 2) ∧
    (2 : BitVec 32).toNat < (Kernel.Extent.word 2).eval mgArgs := by
  have h1 : mgFam.b0.nodes[1]? = some (SNode.load 3 1 (.node 0)) := by decide +kernel
  have h2 : SEff.load 3 1 (.node 0) ∈ mgFam.b0.effs := by decide +kernel
  have h3 : Kernel.gepBuf mg.prog.layout mg.fn_0 4 [mgFam.b0] (.node 0) = some 0 := by
    decide +kernel
  have h4 : Kernel.intLoadW mg.fn_0 3 1 = some 32 := by decide +kernel
  have h5 : (SNode.load 3 1 (.node 0)).eval mgV (vals mgV (mgFam.b0.nodes.take 1)) =
      .ok (.bits 32 2) := by rfl
  have hm : ((0 : Nat), Kernel.Extent.word 2) ∈ mgFam.foot.maps := by
    rw [mg_foot.2.2.2.1]
    exact List.mem_cons_self
  exact ⟨h1, h2, h3, h4, h5, (mg_load_maps [] List.nil_prefix 0 (.word 2) hm 1 3 1 (.node 0) h1 h2
    h3 h4 32 2 h5).2⟩

-- `Kernel.footOf_some` before its premise `F.maps = []` (its form at 72abf8f7, the paths'
-- accesses at no map, with today's `Kernel.pathAccs` and `Kernel.bitScalars`) is false:
-- map_guard's footprint has a map and its paths' accesses at no map fail (`mg_nomap`).
-- `Kernel.footOf_parts` gives them at the footprint's maps.
example : ¬ ∀ {P : Program} {fn : Func} {paths : List (List (Nat × List Cond × Summary))}
    {F : Kernel.Foot}, Kernel.footOf P fn paths = some F →
      ∃ accs, (paths.mapM fun p => Kernel.pathAccs P fn (p.length + 1) [] [] [] p) = some accs ∧
        accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] = some F.bufs ∧
        F.scalars = (accs.flatten.filterMap (·.2)).eraseDups ++
            Kernel.bitScalars fn paths (accs.flatten.filterMap (·.2)).eraseDups F.bufs ++
          Kernel.prodScalars fn F.bufs ((accs.flatten.filterMap (·.2)).eraseDups ++
            Kernel.bitScalars fn paths (accs.flatten.filterMap (·.2)).eraseDups F.bufs) ∧
        F.launch = (fun L =>
          (!(F.bufs.any fun e => e.writes && Kernel.unitExt e.extent &&
              paths.any fun p => Kernel.pathBase P.layout fn (p.length + 1) e.param [] p) ||
            volume L.grid * volume L.block == 1) && Kernel.launchOf P fn L) ∧
        (F.bufs.all fun e => !(e.inv && e.writes)) = true ∧
        (paths.all fun p =>
          Kernel.pathConds P fn (p.length + 1) (F.scalars.map (·.param) ++ Kernel.defArgs fn) []
            p) = true ∧
        (F.scalars.all fun s => fn.params[s.param]?.any (·.byval?.isNone)) = true := by
  intro h
  obtain ⟨accs, ha, -⟩ := h mgFam.foot_eq
  rw [mg_nomap.2] at ha
  cases ha

/-- **`Kernel.footOf_some` at vector_addition**: its footprint `vaddF` has no map, so its paths'
accesses at no map are some list whose buffers joined (`Kernel.addBuf`) are `vaddF`'s. -/
theorem vadd_nomap : ∃ accs, (Kernels.vadd.paths.mapM fun p =>
      Kernel.pathAccs Kernels.vadd.prog Kernels.vadd.fn_0 (p.length + 1) [] [] [] p) = some accs ∧
    accs.flatten.foldlM (fun bs a => Kernel.addBuf a.1 bs) [] = some vaddF.bufs := by
  obtain ⟨accs, h1, h2, -⟩ := Kernel.footOf_some vaddF_of (by decide +kernel)
  exact ⟨accs, h1, h2⟩

/-- tests/foot/map_guard.nvptx.ll, the text `mg` is imported from. -/
def mgText : String := include_str "../tests/foot/map_guard.nvptx.ll"

/-- map_guard's text with the parameter `i64 noundef range(i64 lo, hi) %unused` before `%2`:
`%unused` is parameter 2 and `%2` parameter 3. -/
def mgUnused (lo hi : Int) : String :=
  mgText.replace "i64 noundef %2)" s!"i64 noundef range(i64 {lo}, {hi}) %unused, i64 noundef %2)"

/-- At the text `t`'s paths (`MojoProofTest.FootGuard.textPaths`), whether `footWitness` gives
the witness's arguments of `F`, for `F` the footprint `Kernel.footOf` gives (`maps` none) or the
one `Kernel.footWith` gives at `maps`, with `F`'s maps; `none` if there is no such footprint. -/
def mgWit (t : String) (maps : Option (List (Nat × Kernel.Extent)) := none) :
    Option (List (Nat × Kernel.Extent) × Bool) := do
  let (P, fn, ps) ← MojoProofTest.FootGuard.textPaths t
  let F ← match maps with
    | none => Kernel.footOf P fn ps
    | some ms => Kernel.footWith P fn ms ps
  some (F.maps, match footWitness F P.layout fn with | .ok _ => true | .error _ => false)

-- At `range(i64 0, 1)`, which admits only 0, `%unused` is not tried as the map's extent
-- (`Kernel.Foot.mapWit`): the map is `%0`'s words below `%2` (parameter 3), and its witness exists;
-- at `%unused`'s map `Kernel.footWith` gives a footprint whose witness does not, as no word
-- above 0 is in that range. At `range(i64 0, 2)`, which admits 1, the map is `%unused`'s.
#guard mgWit (mgUnused 0 1) == some ([(0, Kernel.Extent.word 3)], true)
#guard mgWit (mgUnused 0 1) (some [(0, .word 2)]) == some ([(0, Kernel.Extent.word 2)], false)
#guard mgWit (mgUnused 0 2) == some ([(0, Kernel.Extent.word 2)], true)
-- `range(lo, hi)` admits `(hi - lo) mod 2 ^ w` words from `lo` on: the witness has a word above 0
-- (`Kernel.Foot.witWord` at `mgFam`'s footprint, whose map has `%2`'s word as extent) at (1, 2) and
-- (-1, 1) in 8 bits (1 and 255), none at (0, 1) and at the empty range (0, 0).
#guard ([(64, 0, 1), (64, 1, 2), (64, 0, 0), (8, -1, 1)] : List (Nat × Int × Int)).map
  (fun (w, lo, hi) => mgFam.foot.witWord w 2 [.range (.int w) lo hi]) ==
    [none, some 1, none, some 255]
-- It reads all of a parameter's ranges at once: `range(i64 0, 2)` alone admits 1 and
-- `range(i64 -1, 1)` alone `2 ^ 64 - 1`, but the two together allow only 0, so no word above 0;
-- at a parameter no map has as extent (5) the word may be 0.
#guard mgFam.foot.witWord 64 2 [.range (.int 64) 0 2] == some 1
#guard mgFam.foot.witWord 64 2 [.range (.int 64) (-1) 1] == some (2 ^ 64 - 1)
#guard mgFam.foot.witWord 64 2 [.range (.int 64) 0 2, .range (.int 64) (-1) 1] == none
#guard mgFam.foot.witWord 64 5 [.range (.int 64) 0 2, .range (.int 64) (-1) 1] == some 0

/-- map_guard's text with the parameter `i64 noundef range(i64 0, 2) range(i64 -1, 1) %unused`
before `%2`: `%unused` is parameter 2 and `%2` parameter 3, and the two ranges have only 0 in
common. -/
def mgTwoText : String :=
  mgText.replace "i64 noundef %2)"
    ("i64 noundef range(i64 0, 2) range(i64 -1, 1) %unused, " ++ "i64 noundef %2)")

-- The importer refuses the text at its line 7, the header's, at the second `range`
-- (`Parser.attrs`), so no program, footprint or witness of it exists (`mgWit` gives `none`).
#guard (match importBytes mgTwoText.toUTF8 with
  | .ok _ => "ok"
  | .error e => e) == "line 7: unsupported repeated attribute 'range'"
#guard mgWit mgTwoText == none

-- `Kernel.Foot.mapWit` at map_guard's footprint with its map's parameter `%2` a scalar: at a bound
-- of 0 or 1 the witness has no word above 0 below it, so `Kernel.footOf` would not take the map;
-- at 2 it has 1.
#guard [0, 1, 2].map (fun b => ({ mgFam.foot with scalars := [⟨2, 64, b⟩] } : Kernel.Foot).mapWit
  mg.fn_0 (.word 2)) == [false, false, true]
#guard ({ mgFam.foot with scalars := [⟨2, 64, 2⟩] } : Kernel.Foot).witWord 64 2 [] == some 1

end MojoProofTest.FootMap
