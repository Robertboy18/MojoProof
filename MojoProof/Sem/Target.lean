import MojoProof.LLVM.Import

/-!
# A launch's target

The check of a kernel launch's target (`Func.targetBad`, which `Func.check`,
MojoProof/Sem/Thread.lean, runs), with its tables: the targets of PTX's `.target` directive and
the PTX ISA versions that introduced them (`ptxTargets`), the pinned NVPTX backend's processors
and PTX ISA version features (`nvptxCpus`, `nvptxPtx`), the reading of a function's
`"target-cpu"` and `"target-features"` attributes (`Func.cpu`, `Func.feats`, `Func.ptxs`,
`Module.cpu`, `Module.ptxBound`), and the table of minimums, what each supported intrinsic's PTX
instruction requires of the module (`Intrinsic.minTarget`), with its domain in groups keyed by
two bytes of the members' names (`Intrinsic.gatedBy`, `Intrinsic.key`).

This module defines functions and tables. Its one theorem is that each member of a group of
`Intrinsic.gatedBy` has an LLVM name whose key is one of the group's (`Intrinsic.gatedBy_keys`,
decided by the kernel), the fact by which `Func.targetBad`'s search by keys finds what a search of
the whole table by name finds.
-/

namespace MojoProof.Sem

open LLVM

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

/-- The row of member `o` of the async proxy in the table of minimums (`Intrinsic.minTarget`):
sm_90 and PTX ISA 8.0 at the member's section, 8.6 for the bulk copy into `.shared::cta`. -/
def _root_.MojoProof.LLVM.Bulk.minTarget : Bulk → Req
  | .fence _ => { sm := 90, ptx := 80, sec := "9.7.15.4" }
  | .toShared => { sm := 90, ptx := 86, sec := "9.7.10.28.4.1" }
  | .toCluster _ | .toGlobal => { sm := 90, ptx := 80, sec := "9.7.10.28.4.1" }
  | .prefetch => { sm := 90, ptx := 80, sec := "9.7.10.28.4.3" }
  | .tileLoad .. | .tileStore _ => { sm := 90, ptx := 80, sec := "9.7.10.28.5.3" }
  | .commit => { sm := 90, ptx := 80, sec := "9.7.10.28.6.1" }
  | .wait _ => { sm := 90, ptx := 80, sec := "9.7.10.28.6.2" }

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
* the named barriers with a thread count (`Bar.sync`, `Bar.arrive`, with or without `.aligned`):
  section 9.7.15.1, the barrier's row and reasons ("Register operands, thread count, and
  bar{.cta}.{arrive,red} require sm_20 or higher", "barrier{.cta} instruction requires sm_30 or
  higher"; "Register operands, thread count, and bar.{arrive,red} introduced in PTX ISA version
  2.0", "barrier instruction introduced in PTX ISA version 6.0", ".cta qualifier introduced in
  PTX ISA version 7.8");
* the cluster barrier's halves (`Bar.clusterArrive`, `Bar.clusterWait`): section 9.7.15.3,
  "Requires sm_90 or higher", "Introduced in PTX ISA version 7.8", "Support for .acquire,
  .relaxed, .release qualifiers introduced in PTX ISA version 8.0": 8.0 for `.relaxed`, and 8.0
  for the others too, this library's choice (`Req.ptxWhy`), since whether the code generator
  prints the default `.release` or `.acquire` is not checked;
* `elect.sync`: section 9.7.15.15, "Requires sm_90 or higher", "Introduced in PTX ISA version
  8.0";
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
* the async proxy (`Bulk.minTarget`): fence.proxy.async, section 9.7.15.4, "fence.proxy.async
  requires sm_90 or higher", "fence.proxy.async is introduced in PTX ISA version 8.0"; the bulk
  copies, the prefetch, the tensor copies, the commit and the wait (sections 9.7.10.28.4.1,
  9.7.10.28.4.3, 9.7.10.28.5.3, 9.7.10.28.6.1-2), "Requires sm_90 or higher", "Introduced in PTX
  ISA version 8.0", and "Support for .shared::cta as destination state space is introduced in PTX
  ISA version 8.6" for the copy to `.shared::cta` (no row reads a copy's constant flags);
* NVVM's `fabs` (`llvm.nvvm.fabs`), which NVPTX selects to PTX's `abs` of the same type: at
  `half`, `<2 x half>`, `bfloat` and `<2 x bfloat>`, section 9.7.4.6, "Introduced in PTX ISA
  version 6.5", "abs.bf16 and abs.bf16x2 introduced in PTX ISA 7.0", "Requires sm_53 or higher",
  "abs.bf16 and abs.bf16x2 requires architecture sm_80 or higher"; at `double`, section 9.7.3.9,
  "Introduced in PTX ISA version 1.0", "abs.f64 requires sm_13 or higher" (at `float`, "abs.f32
  supported on all target architectures": no row, below);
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
* `prmt.b32` (`Pure.prmt`): section 9.7.10.7, "Introduced in PTX ISA version 2.0", "prmt requires
  sm_20 or higher";
* no row, since the construct is in every PTX ISA version (introduced in 1.0, on all targets):
  `%tid`, `%ntid`, `%ctaid` and `%nctaid` (sections 10.1, 10.2, 10.6 and 10.7, "Introduced in PTX
  ISA version 1.0 with type .v4.u16. Redefined as type .v4.u32 in PTX ISA version 2.0", "Supported
  on all target architectures": the intrinsic's `i32` is the register's value, which a 1.x module,
  whose register is `.v4.u16`, reads by a `cvt` to 32 bits), `trap` (section 9.7.21.4,
  "Introduced in PTX ISA version 1.0", "Supported on all target architectures") and NVVM's `fabs`
  at `float` (section 9.7.3.9, "Introduced in PTX ISA version 1.0", "abs.f32 supported on all
  target architectures");
* not NVVM: `smax`, `smin`, `umax`, `umin`, `maxnum`, `minnum`, `vector.reduce.fmax`,
  `vector.reduce.fmin`, `fma`, the lifetime markers,
  `vector.reduce.and`, `vector.extract`, `stepvector`, `ctlz`, `cttz`, `ctpop` and `fabs`, and the
  members of `Pure` but `prmt`, LLVM's own intrinsics, whose instructions the code generator chooses for the target.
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
sm_80. Only the binary32 rows of `redux.sync` and the two `tcgen05` fences require an `a` or `f`
target (`Req.only`). The fence `fence.release.sync_restrict::shared::cta.cluster` requires sm_90
and PTX ISA 8.6, those of its qualifier (section 9.7.15.4: ".sync_restrict qualifier introduced in
PTX ISA version 8.6", ".sync_restrict qualifier requires sm_90 or higher"). The `tcgen05` fences
(section 9.7.18.11.1: "Introduced in PTX ISA version 8.6"; "Supported on following architectures:
sm_100a sm_101a (Renamed to sm_110a from PTX ISA version 9.0) And is supported on following
family-specific architectures from PTX ISA version 8.8: sm_100f or higher in the same family
sm_101f or higher in the same family (Renamed to sm_110f from PTX ISA version 9.0) sm_110f or
higher in the same family") require `sm_100a` or `sm_101a` from 8.6, `sm_110a` and `sm_110f` from
9.0 (the versions that introduced them, `ptxTargets`), and from 8.8 the members of the sm_10x
family (`sm_100f`, `sm_103f`, `sm_107f`, `sm_103a`, `sm_107a`, as for `redux.sync`) and
`sm_101f`. -/
def _root_.MojoProof.LLVM.Intrinsic.minTarget : Intrinsic → Option Req
  | .barrier | .bar (.sync _) | .bar (.arrive _) =>
    some { sm := 30, ptx := 78, sec := "9.7.15.1", lib := 70, why := convergenceNote "9.7.15.1",
           ptxWhy := "the highest of the versions of the spellings the section lists (bar.sync \
             1.0, barrier 6.0, its .cta qualifier 7.8), since the spelling the code generator \
             prints for the intrinsic is not checked" }
  | .shfl _ =>
    some { sm := 30, ptx := 60, sec := "9.7.10.6", lib := 70, why := convergenceNote "9.7.10.6" }
  | .redux o => some o.minTarget
  | .bar (.clusterArrive true _) => some { sm := 90, ptx := 80, sec := "9.7.15.3" }
  | .bar _ => some { sm := 90, ptx := 80, sec := "9.7.15.3", ptxWhy := "the version of the \
      .acquire and .release qualifiers, since barrier.cluster without them (7.8) means them by \
      default and the spelling the code generator prints is not checked" }
  | .warp .elect => some { sm := 90, ptx := 80, sec := "9.7.15.15" }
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
  | .bulk o => some o.minTarget
  | .ptxFence .releaseCta => some { sm := 90, ptx := 86, sec := "9.7.15.4" }
  | .ptxFence _ =>
    some { sm := 100, ptx := 86, sec := "9.7.18.11.1",
           only := [("sm_100a", 86), ("sm_101a", 86), ("sm_110a", 90), ("sm_100f", 88),
             ("sm_103f", 88), ("sm_107f", 88), ("sm_103a", 88), ("sm_107a", 88),
             ("sm_101f", 88), ("sm_110f", 90)] }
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
  | .nvvmFabs (.fp .half) | .nvvmFabs (.vec _ (.fp .half)) =>
    some { sm := 53, ptx := 65, sec := "9.7.4.6" }
  | .nvvmFabs (.fp .bfloat) | .nvvmFabs (.vec _ (.fp .bfloat)) =>
    some { sm := 80, ptx := 70, sec := "9.7.4.6" }
  | .nvvmFabs (.fp .double) | .nvvmFabs (.vec _ (.fp .double)) =>
    some { sm := 13, ptx := 10, sec := "9.7.3.9" }
  | .nvvmFabs _ => none
  | .trap => none
  | .pure .prmt => some { sm := 20, ptx := 20, sec := "9.7.10.7" }
  | .minmax .. | .fminmax .. | .freduce .. | .fma _ | .lifetime _ | .reduceAnd _ | .extract ..
  | .stepvector _ | .countZeros .. | .ctpop _ | .fabs _ | .pure _ => none

/-- `Intrinsic.gated` in groups, each with the keys (`Intrinsic.key`) of its members' names
(`gatedBy_keys`), so that `Func.targetBad` compares a declaration's name only with the members of
the groups that hold its key: a declaration whose key no group with an unmet member holds is
compared with no name. -/
def _root_.MojoProof.LLVM.Intrinsic.gatedBy : List (List (UInt8 × UInt8) × List Intrinsic) :=
  [([(98, 116)], [.barrier]), ([(115, 46)], [.shfl .bfly, .shfl .idx, .shfl .up, .shfl .down]),
    ([(98, 115)], [.warp .sync]), ([(118, 115), (118, 111)], [.warp .all, .warp .any, .warp .uni,
      .warp .ballot]), ([(99, 99), (99, 119)], [.cpAsyncCommit, .cpAsyncWait false,
      .cpAsyncWait true]), ([(108, 115)], [.ldmatrix false, .ldmatrix true]),
    ([(103, 110)], [.griddepWait, .griddepLaunch]), ([(112, 116)], [.prefetchTensormap]),
    ([(114, 115)], [.laneid]), ([(114, 114), (114, 120)], [.rsqrtApprox, .rcpApprox]),
    ([(101, 99)], [.warp .elect]), ([(101, 120), (108, 120), (115, 111)], Approx.all.map .approx),
    ([(98, 116), (98, 108)], Bar.all.map .bar), ([(101, 46), (102, 51), (102, 50)],
      [F8.e4m3, .e5m2].flatMap fun f => [.f8x2ToF16x2 f, .ffToF8x2 f]),
    ([(109, 105), (109, 97), (99, 109), (102, 114)],
      [Mbar.init, .arrive, .arriveExpectTx, .cpArrive, .cpArriveNoinc, .fenceInit].map .mbarrier),
    ([(102, 120), (99, 98)], Bulk.all.map .bulk), ([(109, 107), (109, 52)], Mma.table.map .mma),
    ([(114, 99)], Redux.all.map .redux), ([(116, 101), (102, 101)], PtxFence.all.map .ptxFence),
    ([(112, 0)], [.pure .prmt]),
    ([(102, 0), (102, 54), (102, 49)], [Ty.fp .half, .vec 2 (.fp .half), .fp .bfloat,
      .vec 2 (.fp .bfloat), .fp .double].map .nvvmFabs), ([(114, 115)],
      ([SReg.clusterid, .nclusterid, .clusterCtaid, .clusterNctaid].flatMap fun r =>
        [Dim.x, .y, .z].map (.sreg r)) ++ [.sreg .ctarank .x, .sreg .nctarank .x])]

/-- The members of `Intrinsic.minTarget`'s domain, the intrinsics that have a minimum:
the barrier, the ten barriers of `Bar.all`, the four shuffles, the warp barrier, the four votes and
`elect.sync`, the three `cp.async` group
calls (commit, `wait.group` and `wait.all`), the two `ldmatrix`, the two grid dependency calls,
`prefetch.tensormap`, the six members of the mbarrier family, the members of the async proxy
(`Bulk.all`), the three PTX fences (`PtxFence.all`), `%laneid`, `rsqrt.approx.ftz.f32`,
`rcp.approx.ftz.f32`, the three approximate functions (`Approx.all`), the four 8-bit conversions, NVVM's `fabs` at `half`, `<2 x half>`,
`bfloat`, `<2 x bfloat>` and `double`, each `mma` of `Mma.table`, each `redux.sync` of `Redux.all`, `prmt`, and the cluster registers at the dimensions the importer reads (`candidates`: `x`,
`y` and `z`, and `x` alone for the scalar ones), in the groups of `Intrinsic.gatedBy`.
`Func.targetBad` finds a declaration's member here by its LLVM name (`Intrinsic.name`), a
comparison of strings that the kernel evaluates (the signature comparison of `Intrinsic.ofDecl` is
not one it can), so a kernel theorem's check of its target is decided with the rest of
`Func.check`. A declaration of one of these names with another signature is refused at its call,
as a declaration of no intrinsic. -/
def _root_.MojoProof.LLVM.Intrinsic.gated : List Intrinsic := Intrinsic.gatedBy.flatMap (·.2)

/-- The bytes at positions 10 and 19 of a name (0 past its end): the letter after `llvm.nvvm.`
and the one nine bytes on, by which `Intrinsic.gatedBy` sorts the names into its groups. -/
def _root_.MojoProof.LLVM.Intrinsic.key (n : String) : UInt8 × UInt8 :=
  (n.toUTF8.data.getD 10 0, n.toUTF8.data.getD 19 0)

/-- Each member of a group of `Intrinsic.gatedBy` has an LLVM name, and its key is one of the
group's (so a declaration of that name is compared with the group's members). -/
theorem _root_.MojoProof.LLVM.Intrinsic.gatedBy_keys : Intrinsic.gatedBy.all (fun g =>
    g.2.all fun i => i.name.any (g.1.contains <| Intrinsic.key ·)) = true := by
  decide +kernel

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
compares no names, and a declaration's name is compared only with the unmet members of the groups
of `Intrinsic.gatedBy` that hold its key (`Intrinsic.key`, `gatedBy_keys`); the names of
`Intrinsic.gated` are distinct, so this finds what a search of the whole table by name finds. No function's target depends on `fn`, so the check at the launch of the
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
    let unmet := Intrinsic.gatedBy.filterMap fun (ks, is) =>
      match is.filterMap fun i => i.minTarget.bind fun r => if met r then none else some (i, r) with
      | [] => none
      | u => some (ks, u)
    let asm := AsmCall.all.filter fun a => !met a.minTarget
    let bad := fs.filterMap fun d =>
      if d.blocks.isEmpty then
        (unmet.findSome? fun (ks, u) => if ks.contains (Intrinsic.key d.name) then
          u.find? (·.1.name == some d.name) else none).map fun (_, r) => (d.name, r)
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

end MojoProof.Sem
