import MojoProof.Kernels.FootExit
import MojoProofTest.FootLoopOf
import MojoProofTest.FootLoopRun
import MojoProofTest.FootLoopBound
import MojoProof.LLVM.Mutate

/-!
# Tests of the early exits beside a counted loop's chain

MojoProof/Kernels/FootExit.lean at the contract-off naive matrix product's newer build
(`MojoProofTest.Nightly.naiveOffNew`, the build `off` of MojoProofTest/FootLoopJoin.lean), one
kernel: instances of the reader, not a count over kernels.

* `offX`: `Kernel.exitsOf` at `off`'s chain gives one path, the entry block 6, whose guard's other
  edge goes to block 44, then block 46, which returns (a `#guard` on the labels).
* `off_exits`: the path checker accepts it from the entry (`coversEntryAt`, both flags off), the
  premise `hc` of `Kernel.safe_of_foot_paths`; `off_exitTest`: `Kernel.exitTest` accepts it (the
  kernel decides both).
* `off_safe_paths`: `Kernel.safe_of_foot_paths` at `off`, the launch `small`, the paths `offX`
  beside the chain `offCF.1`: `off` is safe when each thread either walks a path of `offX` with
  its effects at their places (`Kernel.retWith_exits`) or meets `Kernel.LoopRun`
  (`Kernel.retLs_of_start`). The walks, the places and `Kernel.LoopRun` stay premises, and so do
  the kernel's check and the module's globals.
* `off_exitsTest`, `off_safe_exits`: `Kernel.exitsTest` accepts `off`'s chain, and
  `Kernel.safe_of_foot_exits` at every launch of the footprint's test leaves each thread the guard
  of its path in, the places of the exit's effects and `Kernel.LoopRun` at a walk of the path in;
  mutants: with no exit the split is refused, and the loop's exit path does not part from the path
  in.
* `off_copyPath`, `off_safe_split`: the path in and the early exit load only the copies of
  `byval` parameters, in their first block (`Kernel.copyPath`), so `Kernel.safe_of_foot_split`
  at every launch of the footprint's test leaves each thread the guard of its path in and, on a
  walk of it, the rounds' guards and the latch's obligations, the rounds' places and the path
  out; a mutant: the round's path is refused by `Kernel.copyPath`.
* naiveSm100_safe, the theorem of a `mojo_split` at the sm100 precision test's naive matrix product
  (tests/sweep, e009eac9): `Kernel.Safe` at every launch of its footprint's test from
  `Kernel.SplitRest`, `Kernel.splitCheck` decided by the kernel; one kernel. A kernel mutant with
  its entry block's guard dropped (`noGuardFn`) is refused under `#guard_msgs`.
* `off_headConds`, `naiveSm100Head`: the header's obligations at `off` and at e009eac9 are its
  `icmp`'s alone (`Kernel.condsOfExit`); a mutant: the round's second block's are not.
* `off_walkX`: at thread 0's entry valuation `VX` of a start whose row count (parameter 3) is 0
  (`startX`), so the thread's row is out of range, the thread walks the path of `offX`
  (`WalkWith`, the kernel decides it): one valuation of one launch, the walk premise of
  `off_safe_paths` there; a mutant: at `VO` (row count 1) the walk fails.
* Mutants: the path into the loop ends at a branch to the header, and the loop's exit path has the
  store, so `Kernel.exitTest` refuses each; without its entry block the path is refused by
  `coversEntryAt`; from the header `Kernel.retPath` gives none (a conditional branch), and at fuel
  1 `Kernel.exitsFrom` finds no exit.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootLoopEval MojoProofTest.FootLoopOf MojoProofTest.FootLoopRun
open MojoProofTest.FootCell MojoProofTest.FootLoopBound

namespace MojoProofTest.FootExit

/-- `off`'s program (a notation, not a second definition of `Nightly.naiveOffNew.prog`). -/
local notation "offP" => Nightly.naiveOffNew.prog
/-- `off`'s kernel (a notation for `Nightly.naiveOffNew.fn_0`). -/
local notation "offFn" => Nightly.naiveOffNew.fn_0

/-- `off`'s early exits beside its chain (`Kernel.exitsOf`). -/
def offX : List (List (Nat × List Cond × Summary)) := Kernel.exitsOf offP offFn false offCF.1

#guard offX.map (·.map (·.1)) == [[6, 44, 46]]

/-- **The path checker accepts the early exits from the entry**: `coversEntryAt` at `offX`, both
flags off (`Kernel.safe_of_foot_paths`' `hc`; the kernel decides it). -/
theorem off_exits : coversEntryAt false false offP offFn offX = true := by
  decide +kernel

/-- **The early exits have loads alone and end at a block with no effects that returns**:
`Kernel.exitTest` at each path of `offX` (`Kernel.retWith_exits`' `ht`; the kernel decides it). -/
theorem off_exitTest : offX.all Kernel.exitTest = true := by
  decide +kernel

/-- **`off` is safe at `small` from each thread's walk of an early exit or its loop's
obligations**: `Kernel.safe_of_foot_paths` at the footprint `Fo` of `Kernel.footLoopOf` (`h`), the
paths `offX` (`off_exits`) and the chain `offCF.1` (`off_chains`), for every argument list and
memory of `Fo.Pre` (`hP`) whose integer arguments are words (`hI`), when at every start of `small`
each thread `k` with frame `f` and memory `M` of the invariant either walks a path of `offX` from
its entry valuation with its effects at their places (`Kernel.retWith_exits`, `off_exitTest`) or
meets `Kernel.LoopRun` there (`Kernel.retLs_of_start`). The kernel's check (`hf`) and the module's
globals (`hg`) are premises too. -/
theorem off_safe_paths {Fo : Kernel.Foot} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (h : Kernel.footLoopOf offP offFn false 40 = some Fo) (hP : Fo.Pre offFn (offP).layout args m)
    (hI : Kernel.intArgsOk offFn args = true) (hf : (offFn).check (offP).module = .ok ())
    (hg : ∀ g ∈ (offP).module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : ∀ ch ω g c, Grid.start offP offFn small args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps Fo offFn args g.mem (k ≤ ·) M →
        Kernel.Foot.Accs Fo offFn args (Kernel.loopIx small) Kernel.loopWd k M.trace →
        (Grid.thread g k).frames = [f] →
        (∃ l ds S ps, (l, ds, S) :: ps ∈ offX ∧
          WalkWith false (Valuation.entry (c k) 0 M f) ((l, ds, S) :: ps) ∧
          ∀ b ∈ (Valuation.entry (c k) 0 M f).blocksWith false l S ps, ∀ e ∈ b.2.2.effs,
            Kernel.Foot.EffAt Fo offFn args (Kernel.loopIx small) Kernel.loopWd b.1
              (vals b.1 b.2.2.nodes) e) ∨
        Kernel.LoopRun false offFn offCF.1 offCF.2 offL Fo small args g.mem k
          (Valuation.entry (c k) 0 M f)) :
    Kernel.Safe offP offFn small args m adm (fun m => some m.blocks) := by
  have hl := off_footLoopOf.2.2.2
  rw [h] at hl
  exact Kernel.safe_of_foot_paths h off_exits off_chains (Prod.mk.inj (Option.some.inj hl)).1 hP
    hf hg fun ch ω g c hst k hk M f hM hT hf' => (hR ch ω g c hst k hk M f hM hT hf').imp
      (Kernel.retWith_exits off_exitTest
        (by show (c k).who.thread = k; rw [(Grid.start_ctx hst k).2.1]) hM hT)
      (Kernel.retLs_of_start off_loopOf off_loops off_loopRunTest hP (Kernel.intArgsOk_sound hI)
        hst hk hM hT hf')

/-- **`off`'s early exits split every run**: `Kernel.exitsTest` at `off`'s chain (the path in,
cut, and `offX` cover the tree of the entry block's guard; `offX` parts from the path in at block
6 onto blocks 44 and 46, whose conditions are free; `Kernel.exitTest` and `coversEntryAt` at
`offX`). The kernel decides it. -/
theorem off_exitsTest : Kernel.exitsTest offP offFn false offCF.1 = true := by
  decide +kernel

/-- **`off` is safe at every launch of its footprint's test from the guard of its path in**:
`Kernel.safe_of_foot_exits` at the footprint `Fo` of `Kernel.footLoopOf` (`h`), every launch `La`
of `Fo`'s test (`hLa`) whose shared memory fits (`hsh`), the chain `offCF.1` and its exits
(`off_exitsTest`), for every argument list and memory of `Fo.Pre` (`hP`) whose integer arguments
are words (`hI`): each thread `k` needs its path in guarded at its entry valuation, the places of
the effects of the early exit when it walks it, and `Kernel.LoopRun` when it walks the path in.
Which one a thread walks is not a premise, unlike `off_safe_paths`'s disjunction. The kernel's
check (`hf`) and the module's globals (`hg`) are premises too. -/
theorem off_safe_exits {Fo : Kernel.Foot} {La : Launch} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (h : Kernel.footLoopOf offP offFn false 40 = some Fo) (hLa : Fo.launch La = true)
    (hP : Fo.Pre offFn (offP).layout args m)
    (hI : Kernel.intArgsOk offFn args = true) (hf : (offFn).check (offP).module = .ok ())
    (hg : ∀ g ∈ (offP).module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : ∀ ch ω g c, Grid.start offP offFn La args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps Fo offFn args g.mem (k ≤ ·) M →
        Kernel.Foot.Accs Fo offFn args (Kernel.loopIx La) Kernel.loopWd k M.trace →
        (Grid.thread g k).frames = [f] →
        PathGuard false (Valuation.entry (c k) 0 M f)
          ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E) ∧
        (∀ l ds S ps, (l, ds, S) :: ps ∈ offX →
          WalkWith false (Valuation.entry (c k) 0 M f) ((l, ds, S) :: ps) →
          ∀ b ∈ (Valuation.entry (c k) 0 M f).blocksWith false l S ps, ∀ e ∈ b.2.2.effs,
            Kernel.Foot.EffAt Fo offFn args (Kernel.loopIx La) Kernel.loopWd b.1
              (vals b.1 b.2.2.nodes) e) ∧
        (WalkWith false (Valuation.entry (c k) 0 M f)
            ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E) →
          Kernel.LoopRun false offFn offCF.1 offCF.2 offL Fo La args g.mem k
            (Valuation.entry (c k) 0 M f)))
    (hsh : sharedFits (offP).layout (offP).module.globals.toList La.dynShared = true) :
    Kernel.Safe offP offFn La args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_foot_exits h off_loopOf off_loops off_loopRunTest off_exitsTest off_chains hLa hP
    (Kernel.intArgsOk_sound hI) hf hg hR (hsh := hsh)

-- A mutant split: without its early exit the path in, cut, does not cover the entry block's
-- guard (its other edge, to block 44, has no path).
#guard !Kernel.splitTest ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E) []

-- A mutant exit: the loop's exit path does not part from the path in (it starts at the header).
#guard !Kernel.offFree ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E)
  ((offL.h, offL.dh, offL.H) :: offL.X)

/-- **`off`'s path in and early exit load only copies, in their first block**: `Kernel.copyPath`
at the path in and at each path of `offX` (`Kernel.safe_of_foot_split`'s `hcp`; the kernel
decides it). -/
theorem off_copyPath :
    (((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E) :: offX).all (Kernel.copyPath offFn) =
      true := by
  decide +kernel

/-- `off`'s header's obligations are its `icmp`'s alone (`Kernel.condsOfExit`), so
`Kernel.pathGuard_head` gives the header's part of each round's guard from its exit's
destination. -/
theorem off_headConds : Kernel.condsOfExit offL.H.exit offL.dh = true := by decide +kernel

/-- **`off` is safe at every launch of its footprint's test, from each thread's guard and
rounds**: for every footprint `Fo` of `Kernel.footLoopOf` at fuel 40, launch `La` of `Fo`'s test
whose dynamic shared size fits, arguments and memory of `Fo.Pre` whose integer arguments are
words, and admission, `off` is `Kernel.Safe` (`Kernel.safe_of_foot_split` at `off_loopDec`,
`off_headConds`, `off_exitsTest` and `off_copyPath`). The places of the path in's and the early
exit's effects are proved; what remains of each thread is the guard of its path in and, when it
walks it, each round's guard after the header and the latch's obligations, the rounds' places,
and the path out with the invariant (`Kernel.LoopRest`). The kernel's check (`hf`) and the
module's globals (`hg`) are premises too. -/
theorem off_safe_split {Fo : Kernel.Foot} {La : Launch} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (h : Kernel.footLoopOf offP offFn false 40 = some Fo) (hLa : Fo.launch La = true)
    (hP : Fo.Pre offFn (offP).layout args m)
    (hI : Kernel.intArgsOk offFn args = true) (hf : (offFn).check (offP).module = .ok ())
    (hg : ∀ g ∈ (offP).module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : ∀ ch ω g c, Grid.start offP offFn La args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps Fo offFn args g.mem (k ≤ ·) M →
        Kernel.Foot.Accs Fo offFn args (Kernel.loopIx La) Kernel.loopWd k M.trace →
        (Grid.thread g k).frames = [f] →
        PathGuard false (Valuation.entry (c k) 0 M f)
          ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E) ∧
        (WalkWith false (Valuation.entry (c k) 0 M f)
            ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E) →
          Kernel.LoopRest false offFn offCF.1 offCF.2 offL offLatch.2.1 Fo La args g.mem k
            (Valuation.entry (c k) 0 M f)))
    (hsh : sharedFits (offP).layout (offP).module.globals.toList La.dynShared = true) :
    Kernel.Safe offP offFn La args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_foot_split h off_loopOf off_loops off_loopRunTest off_loopDec off_headConds
    off_exitsTest off_copyPath off_chains hLa hP (Kernel.intArgsOk_sound hI) hf hg hR (hsh := hsh)

-- A mutant: the round's path loads from the buffers, not from copies, so `Kernel.copyPath`
-- refuses it.
#guard !Kernel.copyPath offFn ((offL.h, offL.dh, offL.H) :: offL.B)

set_option mojo_import.root "tests/sweep" in
mojo_import "483e1348/test_matmul_sm100_fp32_precision_matmul_kernel_naive_float32_float32_float32_\
True_16_e009eac9.nvptx.ll" as naiveSm100

mojo_split naiveSm100_safe := naiveSm100.prog naiveSm100.fn_0

/-- `naiveSm100`'s kernel with its entry block's guard dropped: the block branches to the path
into the loop (block 43) whatever the row and column, so no early exit is left (a kernel mutant,
written here). -/
def noGuardFn : Func := naiveSm100.fn_0.setTerm 0 (.br 43)

/-- `naiveSm100`'s program with its kernel replaced by `noGuardFn`. -/
def noGuardP : Program :=
  { naiveSm100.prog with module := { naiveSm100.prog.module with
      funcs := naiveSm100.prog.module.funcs.map fun g =>
        if g.name == noGuardFn.name then noGuardFn else g } }

/--
error: mojo_split: Kernel.splitCheck is not decided true at the kernel of noGuard_safe; the
command adds nothing
-/
#guard_msgs (whitespace := lax) in
mojo_split noGuard_safe := noGuardP noGuardFn

-- The refused command declares nothing.
/-- error: Unknown identifier `noGuard_safe` -/
#guard_msgs in
#check noGuard_safe

-- The mutant's refusal is `Kernel.splitCheck`'s value `false`, evaluated.
#guard !Kernel.splitCheck noGuardP noGuardFn

/-- The same at `naiveSm100`'s loop, read by `Kernel.splitOf` (evaluated). -/
def naiveSm100Head : Bool :=
  match Kernel.splitOf naiveSm100.prog naiveSm100.fn_0 with
  | some (_, _, L, _) => Kernel.condsOfExit L.H.exit L.dh
  | none => false

#guard naiveSm100Head

-- A mutant: the round's second block (its loads' obligations) is no exit condition's alone.
#guard !Kernel.condsOfExit (offL.B.head?.map (·.2.2.exit)).get! (offL.B.head?.map (·.2.1)).get!

/-- `off`'s start on one thread (`Launch.one`) at `NaiveThread.argsN` with the row count, the
`i32` parameter 3, set to 0, so thread 0's row is out of range (the empty grid if it faults). -/
def runX : Grid × (Nat → Ctx) :=
  match Grid.start offP offFn Launch.one (NaiveThread.argsN.set 3 (.bits 32 0))
      NaiveThread.memN (fun _ => 0) (fun _ _ => 0) with
  | .ok r => r
  | .error _ => (⟨#[], {}⟩, fun _ => SymRun.ctx0)

/-- **The launch starts**, with grid `runX.1` and contexts `runX.2` (evaluated). -/
theorem startX : Grid.start offP offFn Launch.one (NaiveThread.argsN.set 3 (.bits 32 0))
    NaiveThread.memN (fun _ => 0) (fun _ _ => 0) = .ok runX :=
  (rfl)

#guard (Grid.thread runX.1 0).frames.length == 1

/-- Thread 0's entry valuation at `runX` (as `VO` at `runO`). -/
def VX : Valuation :=
  Valuation.entry (runX.2 0) 0 runX.1.mem (((Grid.thread runX.1 0).frames.head?).getD
    ⟨offFn, 0, 0, fun _ => none, fun _ => none, [], none, [], [], []⟩)

/-- **A thread out of the row range walks the early exit**: at `VX` (row count 0) thread 0 walks
the path of `offX` (`WalkWith`, the kernel decides it), one valuation of one launch. -/
theorem off_walkX : WalkWith false VX (offX.headD []) := by
  decide +kernel

-- A mutant valuation: at `VO` (row count 1) thread 0's row is in range, so its guard goes to the
-- loop and the early exit's walk fails.
#guard !decide (WalkWith false VO (offX.headD []))

-- A mutant path: the path into the loop ends at a branch to the header, not at `ret`.
#guard !Kernel.exitTest ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E)

-- A mutant path: the loop's exit path stores the product, so it has more than loads.
#guard !Kernel.exitTest ((offL.h, offL.dh, offL.H) :: offL.X)

-- A mutant path list: without the entry block the early exit does not start at the entry.
#guard !coversEntryAt false false offP offFn (offX.map List.tail)

-- The header's exit is a conditional branch with two targets: no path along branches to `ret`.
#guard (Kernel.retPath offP offFn false (offFn).blocks.size offL.h).isNone

-- At fuel 1 the path from block 44 to `ret` (two blocks) is not found.
#guard
  (Kernel.exitsFrom offP offFn false 1 ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E)).isEmpty

end MojoProofTest.FootExit
