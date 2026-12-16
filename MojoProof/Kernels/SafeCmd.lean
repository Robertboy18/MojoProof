import MojoProof.Kernels.Apart
import MojoProof.Kernels.FootCmd
import MojoProof.Kernels.Safe
import MojoProof.LLVM.Mutate
import MojoProof.Sym.KernelCmd
import MojoProof.Sym.Walk

/-!
# The spec-free mode: `mojo_safe`

`Kernel.Safe` of a kernel from the function alone, with no specification and no hand-written
proof line (docs/proofs/safe.md, "The spec-free mode").

* `MojoProof.Sem.Kernel.admits contract` and `Kernel.Admits contract`: the admission, with the
  flag `contract` (`fmul contract` in the checker's fragment, its operands in the valuations,
  `RetWith contract`), a test decided by
  evaluation at one choice and one oracle at a time; it is no closed form of the choices it
  admits, names no footprint of the addresses a run touches and no family of launches or
  memories. The start succeeds; each thread in turn, from the memory the threads before it
  left, has a path of `paths` that `MojoProof.Sym.Ret.check` accepts
  (`MojoProof.Sym.Kernel.check`: the obligations of every block of the path, the exits between
  them, `ret`, and the last block's effects); and the trace of the memory the threads leave in
  turn has no data race (the core's `MojoProof.Core.racy` at `MojoProof.Sem.sig`) and keeps the promise
  of `!invariant.load` (`MojoProof.Core.kept`). The first part is the conjunction of the block
  summaries' obligations over the threads; race freedom adds the condition on pairs of threads.
* `Kernel.safe_of_admits`: for every flag `contract`, program, kernel and list of paths that
  `coversEntryWith contract` accepts, and every launch, arguments and memory whose pointer bytes
  are known, the kernel is safe (`Kernel.Safe`) at that admission for the observation of the
  blocks.
* `Kernel.admitsWalk contract … sums fuel` and `Kernel.safe_of_walks`: the admission at the
  paths that walking a table of block summaries gives for each thread
  (`MojoProof.Sym.Kernel.walks`, MojoProof/Sym/Walk.lean), and for every flag, program, kernel and
  table that `MojoProof.Sym.coversTable contract` accepts, every fuel, launch, arguments and memory
  whose pointer bytes are known, the kernel safe at that admission for the observation of the
  blocks. With loops it asks no loop invariant: the walks unroll each thread's loops at the one
  choice and oracle that the admission is decided at.
* `Kernel.stores`: whether some thread stores at one launch, along the paths the admission
  runs (the non-emptiness test of the sweep's searched witnesses), a test by evaluation.
* `Kernel.Safe.narrow`: safety at an admission gives it at every smaller admission.
* `MojoProof.Sym.Kernel.firstFail`: the first obligation of the admission that does not hold, as
  text; `MojoProof.Sym.Kernel.walkFail`: the first thread whose walk gives no path.
* `mojo_safe n := P fn`: derives `fn`'s parameter clauses (`clausesFor`), runs `mojo_kernel` with
  them up to `n.sound_of` (the summaries, the paths, `n.covers`, no `n.args`, `n.starts` or
  `n.sound`; `coversFor`, MojoProof/Kernels/FootCmd.lean), unless
  an earlier `covers` theorem of the same program and kernel exists, which it then uses; and adds
  `n.safe`, `Kernel.safe_of_admits` at that theorem (or uses an earlier theorem of that
  statement). `mojo_safe n := P fn contract`
  does the same with `fmul contract` in the fragment: `mojo_kernel … contract`, an earlier
  `coversEntryWith true` theorem, the admission `Kernel.Admits true`; without the keyword a block
  with `fmul contract` is refused (`mojo_kernel`'s message). `mojo_safe n := P fn at L args m
  ch ω hm hf` off the footprint's route (the next item) also adds `n.apart`, the kernel sound
  at the one choice `ch` and oracle `ω` at that
  launch, arguments and memory for the relation `Kernel.Apart w` (`w` the program's pointer
  widths: the run's blocks pass the address check), by `MojoProof.Sem.Kernel.sound_apart` (`hm`
  the memory's `Mem.BytesIn`, `hf` its `Mem.FreeAbove`, the admission with the address test
  decided by `decide +kernel`: the command's one decision); `n.safe_at`, the kernel safe there
  (`Kernel.Safe`), by `Kernel.Safe.of_sound` at `n.apart`, with no decision; and the witness
  `n.obs` at that choice and oracle, `L.Valid ∧ ∃ y, Kernel.Obs … ∧ Kernel.Apart w y`, the
  launch's validity by `Launch.Valid.of_valid` (every closed launch) and the run by
  `Kernel.Sound.exists_obs` at `n.apart`. The heartbeat limit of one declaration (in thousands
  of heartbeats) is compared with two counts. The elaborator's is the small allocations since the
  declaration's start, the kernel's in a `decide +kernel` included, compared only at the
  elaborator's own checks, none of which runs inside the kernel: the kernel's allocations in the
  `decide +kernel` of `n.apart` are counted only at the elaborator's next check, and none follows
  the decision (`n.apart` proves `Kernel.sound_apart`'s `hfn` by `mojo_entry` in a `have` before
  the decision; an argument's tactic would run after it and fail once the decision's allocations
  pass the limit). The kernel's is the count of its own type checker's steps, compared as it goes
  (past the limit the decision fails with `(kernel) deterministic timeout`). So the limit bounds
  the elaborator's work and the kernel's steps, not the kernel's allocations in this decision.
  When the admission is false the command fails with `Kernel.firstFail`'s text, the
  first obligation left; when the addresses at the choice fail the address check, with
  `Kernel.apartWhy`'s (the first block or pair of blocks that fails and the check, say the
  overlapping pair at the constant choice 0); in either case it adds nothing after
  `mojo_kernel`'s declarations. The separating choice
  `MojoProof.Sem.Kernel.SepChoice` passes the test at the kernels here (each has one shared block
  per block of threads, of no bytes, whose address the choice puts in a window from `2 ^ 48`,
  above the other blocks).
* The footprint's route: `mojo_safe n := P fn at L args m ch ω hm hf` without `walk` and `contract`,
  when `MojoProof.Sym.Kernel.footRoute` passes at that launch, arguments and memory (evaluated:
  `Kernel.footOf` accepts the paths, the program's tests `Kernel.progOk`, the footprint's launch
  test, the test of its caller's side `Kernel.Foot.pre?`, and `sharedFits`; on the data route
  below, when the memory's `next` is positive and its block 0 absent, `Kernel.Foot.pre?` as the
  right side of `Kernel.Foot.pre?_of_data`, which reads no byte of the memory but the maps' cells
  and is equal to it at every memory of `Mem.DataBelow`). `hm` (whose type,
  `m.BytesIn m.Known`, the route's theorems do not use) and `hf` are checked as the next item
  says. After `n.safe` it adds, by `mojo_foot`'s code
  (`elabFam`, MojoProof/Kernels/FootCmd.lean), `n.foot` (the footprint), its equation n.foot_eq
  (`Kernel.footOf` at the paths is `some n.foot`, its `isSome` by `decide +kernel`), `n.fam`
  (`Kernel.Safe` at every launch that `n.foot`'s launch test accepts (`hL`), every arguments and
  memory of its `Kernel.Foot.Pre` (`hP`) and every admission, by `Kernel.safe_of_foot_ok`,
  `Kernel.progOk` by `decide +kernel`; with a premise `hsh`, the shared memory's placement at the
  launch, unless `sharedFits` holds by `rfl` at every launch), and
  `n.safe_at` (the statement above) as `n.fam`'s instance, the caller's side by
  `Kernel.Foot.pre?_sound` at `hf`, `Kernel.Foot.pre?` by one of two routes. The data route, when
  the caller gives `data hd` (`hd : m.DataBelow`, every block holding data bytes at exactly the
  positions below its size, checked as `hm` is) or `m` elaborates to an application of
  `Witness.mem` (`Witness.mem_data`, `Witness.mem_pos`, `Witness.mem_zero`): the launch test by
  `decide +kernel`, then `Kernel.Foot.pre?_of_data` (with `hd`, `next` positive and no block 0
  each by `decide +kernel`) and the remainder, which reads no byte of the memory but the maps'
  cells, by `decide +kernel`, so neither the evaluation nor the kernel's check reads a byte of the
  memory but the maps' cells (their cost grows with the blocks' sizes, far less than the scan's).
  Else the scan: the launch test and `Kernel.Foot.pre?` by one `decide +kernel`, which reads every
  byte below each block's size (`Mem.checkClosed`) and each read extent (`Mem.dataBytes?`). An
  earlier theorem `Kernel.footOf P fn paths = some c` (the least name) is reused: `n.foot` and its
  equation are then aliases of `c` and that theorem, and likewise `n.fam` of an earlier theorem of
  its statement; if the environment has `n.foot`, its equation n.foot_eq or `n.fam`, as a
  declaration or an alias, the command is refused (`freshNames`). No admission is decided and no
  thread is run, so the cost does not grow with the threads; `n.apart` and `n.obs` (at
  `Kernel.Apart`, which this route does not prove) are not added (`Kernel.Sound.exists_obs` at
  `n.safe_at` gives a run). When `Kernel.footRoute` fails, the admission as above, its errors and
  messages unchanged.
* What the theorems rest on (`Mutate.refuseForeign`): every term of the caller's in a theorem the
  command adds, and every earlier theorem it reuses by its type instead of proving, is refused
  when a constant it names depends, through `Lean.collectAxioms` (every constant its type and
  value name, transitively), on axioms beyond `propext`, `Classical.choice` and `Quot.sound`, the
  message naming the first other one (`sorryAx` for a constant proved with a placeholder). The
  terms: `P` and `fn`; with `at`, on either route, `hm`, `hf` and with `data` `hd`, each
  elaborated against its type (`m.BytesIn m.Known`, `m.FreeAbove` and `m.DataBelow`; an error
  there refuses the command, and so do a hole left in `hm` or `hd`, as `_`, and a placeholder for
  a missing proof in either, `Expr.hasSorry`), and
  the statement `n.safe_at` is to have, which holds the launch, the arguments, the memory, the
  choice and the oracle; all after the admission's and the addresses' tests. The earlier
  theorems: `n.table`'s and `n.safe`'s, and those `coversFor` and `elabFam` reuse (their
  docstrings in MojoProof/Kernels/FootCmd.lean). Those checks name the slot that fails; then each
  theorem the command adds (`n.table`, `n.safe`, `n.safe_at`, `n.apart`, `n.obs`, and on the
  footprint's route those of `elabFam`) is elaborated once, the caller's terms in it, and added
  only after its statement and its proof pass the same check (`addAudited`): the proof it adds is
  the one it checked, so a term of the caller's that elaborates otherwise where it is spliced (a
  tactic reading the local context, as `n.safe_at`'s `have` on the route, or the environment,
  where `n.safe` and `n.fam` then are) is refused when what it elaborates to there is.
* `mojo_safe n := P fn walk F` (and with `contract`, and with `at …`): no `mojo_kernel` and no
  `n.covers`. It summarizes every block from after its `phi`s (`n.b<i>`, the table `n.sums`; a
  block outside the fragment is refused with its name), adds `n.table`
  (`MojoProof.Sym.coversTable contract`, by `decide +kernel`) and `n.safe`
  (`Kernel.safe_of_walks` at `n.table` and the fuel `F`); with `at` it first evaluates the walks
  (`Kernel.walkFail`: a thread whose walk does not reach `ret` within `F` blocks refuses the
  launch), then adds `n.apart` (at the walks' paths, `Kernel.walks_covers`), `n.safe_at` and
  `n.obs` as above.

The theorems are for every program, kernel, launch, arguments and memory; the command's are
about the one kernel it is given, and `n.safe_at` and `n.obs` about one launch, one choice and
one oracle. Nothing here is trusted: `n.covers` and the admission are
decided by the kernel.
-/

namespace MojoProof.Sem

open MojoProof.LLVM

/-- The admission of the spec-free mode, as a test, with or without `fmul contract` (the flag
`contract`): `Grid.start` at choice `ch` and oracle `ω` succeeds with grid `g` and contexts `c`,
every thread has a path of `paths` that `Ret.check contract` accepts from the memory the threads
before it left (`MojoProof.Sym.Kernel.check contract`), and the memory the threads leave in turn
(`MojoProof.Sym.Kernel.mems contract`) has a trace with no data race (`MojoProof.Core.racy` at
`MojoProof.Sem.sig` is false) that keeps the promise of `!invariant.load` (`MojoProof.Core.kept`);
false when the start faults. -/
def Kernel.admits (contract : Bool) (prog : Program) (fn : Func) (L : Launch) (args : List Val)
    (m : Mem) (paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary)))
    (ch : Nat → Nat) (ω : Nat → Nat → Nat) : Bool :=
  match Grid.start prog fn L args m ch ω with
  | .ok (g, c) => MojoProof.Sym.Kernel.check contract g c paths &&
      !MojoProof.Core.racy sig ((MojoProof.Sym.Kernel.mems contract g c paths g.threads.size).trace.map
        (Event.toCore L)).reverse &&
      MojoProof.Core.kept sig ((MojoProof.Sym.Kernel.mems contract g c paths g.threads.size).trace.map
        (Event.toCore L)).reverse
  | .error _ => false

/-- **The admission of the spec-free mode**: the address choices `ch` and oracles `ω` at which
`Kernel.admits contract` holds, for every flag, program, kernel, launch, arguments, memory and
list of paths. The kernel decides it at one concrete launch, arguments, memory, choice and oracle
at a time (`decide +kernel`); it is no closed form of the choices and oracles it admits, with no
footprint of the addresses a run touches and no family of launches or memories. -/
abbrev Kernel.Admits (contract : Bool) (prog : Program) (fn : Func) (L : Launch)
    (args : List Val) (m : Mem)
    (paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary)))
    (ch : Nat → Nat) (ω : Nat → Nat → Nat) : Prop :=
  Kernel.admits contract prog fn L args m paths ch ω = true

/-- **The spec-free theorem from the paths, with or without `fmul contract`.** For every flag
`contract`, program `prog`, kernel `fn` that is the module's `ptx_kernel` definition of its name
(`Program.entry`; by default `mojo_entry`: `rfl`, else `rfl` at all transparency, which unfolds a
module whose functions are mapped by `Array.map`, else an error naming the entry check) and list of
paths `paths` that start at `fn`'s first block and are accepted from position 0 (`coversEntryWith
contract`; `coversEntry` at `contract := false`, the `example` after it), and every launch `L`,
arguments `args` and memory `m` whose pointer bytes are known (`Mem.BytesIn`), the kernel is safe
(`Kernel.Safe`) at the
admission `Kernel.Admits contract` for the observation of the blocks: at every choice and oracle
it admits, the launch starts, no reachable grid faults or races, every execution ends, and every
schedule ends with the same blocks (`MojoProof.Sym.Kernel.sound_eval` at each admitted choice
and oracle). -/
theorem Kernel.safe_of_admits {contract : Bool} {prog : Program} {fn : Func}
    {paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary))}
    (hc : MojoProof.Sym.coversEntryWith contract prog fn paths = true)
    (L : Launch) (args : List Val) (m : Mem) (hm : m.BytesIn m.Known)
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    Kernel.Safe prog fn L args m (Kernel.Admits contract prog fn L args m paths)
      (fun m => some m.blocks) := by
  intro ch ω ha
  unfold Kernel.Admits Kernel.admits at ha
  split at ha
  · rename_i g c hs
    simp only [Bool.and_eq_true, Bool.not_eq_true'] at ha
    exact MojoProof.Sym.Kernel.sound_eval hc hm hs (fun _ _ h => congrArg some h) ha.1.1
      ⟨ha.1.2, ha.2⟩ ⟨_, rfl, trivial⟩ hfn ch ω ⟨rfl, rfl⟩
  · cases ha

-- `Kernel.safe_of_admits` at f709d3c, without the flag (`coversEntry`): the theorem's statement
-- at `contract := false`.
example {prog : Program} {fn : Func}
    {paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary))}
    (hc : MojoProof.Sym.coversEntry prog fn paths = true)
    (L : Launch) (args : List Val) (m : Mem) (hm : m.BytesIn m.Known)
    (hfn : prog.entry fn.name = some fn) :
    Kernel.Safe prog fn L args m (Kernel.Admits false prog fn L args m paths)
      (fun m => some m.blocks) :=
  Kernel.safe_of_admits hc L args m hm hfn

/-- The admission of the spec-free mode by walks, with or without `fmul contract`: the
admission `Kernel.admits contract` at the paths `MojoProof.Sym.Kernel.walks contract`, the walks
of the threads of the start at `ch` and `ω` through the table `sums`, of at most `fuel` blocks
each. At too little fuel a thread's walk is `none`, the thread has no path among the walks and
the admission is false (a short fuel loses a theorem and never gives a false one). It is decided
by evaluation at one launch, arguments, memory, choice and oracle at a time; it is no closed form
of the launches or choices it admits. -/
def Kernel.admitsWalk (contract : Bool) (prog : Program) (fn : Func) (L : Launch)
    (args : List Val) (m : Mem) (sums : List (Nat × MojoProof.Sym.Summary)) (fuel : Nat)
    (ch : Nat → Nat) (ω : Nat → Nat → Nat) : Bool :=
  Kernel.admits contract prog fn L args m
    (MojoProof.Sym.Kernel.walks contract prog fn L args m sums fuel ch ω) ch ω

/-- Whether some thread stores at one launch, arguments, memory, choice and oracle, with or
without `fmul contract`: `Grid.start` at `ch` and `ω` succeeds with grid `g` and contexts `c`, and
the memory the threads leave in turn along `paths` (`MojoProof.Sym.Kernel.mems contract`, the
memory whose trace `Kernel.admits contract` checks) has more write accesses in its trace than the
start's memory `g.mem`; false when the start faults. A test decided by evaluation, for the
witnesses of the sweep (scripts/SafeSweep.lean's `--search`: a launch at which some thread does
work); it is about the paths' effects as `Kernel.mems` computes them, not a statement about every
run of the semantics. -/
def Kernel.stores (contract : Bool) (prog : Program) (fn : Func) (L : Launch)
    (args : List Val) (m : Mem)
    (paths : List (List (Nat × List MojoProof.Sym.Cond × MojoProof.Sym.Summary)))
    (ch : Nat → Nat) (ω : Nat → Nat → Nat) : Bool :=
  let writes (t : List Event) : Nat := t.countP fun
    | .access a => a.write
    | .barrier _ => false
  match Grid.start prog fn L args m ch ω with
  | .ok (g, c) => decide (writes g.mem.trace <
      writes (MojoProof.Sym.Kernel.mems contract g c paths g.threads.size).trace)
  | .error _ => false

/-- **The spec-free theorem from a table of block summaries, with or without
`fmul contract`.** For every flag `contract`, program `prog`, kernel `fn` that is the module's
kernel definition of its name (`Program.entry`, by default as at
`Kernel.safe_of_admits`), table
`sums` that `MojoProof.Sym.coversTable contract` accepts (each summary the block checker's from
after its block's `phi`s), fuel, and every launch `L`, arguments `args` and memory `m` whose
pointer bytes are known (`Mem.BytesIn`), the kernel is safe (`Kernel.Safe`) at the admission
`Kernel.admitsWalk contract … sums fuel` for the observation of the blocks: at every choice and
oracle at which the walks of the threads through the table pass `Kernel.admits contract`, the
launch starts, no reachable grid faults or races, every execution ends, and every schedule ends
with the same blocks (`Kernel.safe_of_admits` at the walks, which
`MojoProof.Sym.Kernel.walks_covers` gives to the entry check). With loops: no loop invariant is
asked; the walks unroll each thread's loops at the one choice and oracle, so the theorem covers
the admitted launches, choices and oracles, each decided by evaluation, not a family by formula;
at too little fuel the admission is false there. -/
theorem Kernel.safe_of_walks {contract : Bool} {prog : Program} {fn : Func}
    {sums : List (Nat × MojoProof.Sym.Summary)}
    (ht : MojoProof.Sym.coversTable contract prog fn sums = true) (fuel : Nat) (L : Launch)
    (args : List Val) (m : Mem) (hm : m.BytesIn m.Known)
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    Kernel.Safe prog fn L args m
      (fun ch ω => Kernel.admitsWalk contract prog fn L args m sums fuel ch ω = true)
      (fun m => some m.blocks) := fun ch ω ha =>
  Kernel.safe_of_admits (MojoProof.Sym.Kernel.walks_covers ht fuel L args m ch ω) L args m hm
    hfn ch ω ha

/-- **Safety at a smaller admission**: for every program, kernel, launch, arguments, memory,
observation and admissions `adm`, `adm'` with every choice and oracle of `adm'` one of `adm`,
`Kernel.Safe` at `adm` gives it at `adm'`. -/
theorem Kernel.Safe.narrow {β : Type} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm adm' : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {obs : Mem → Option β} (h : Kernel.Safe prog fn L args m adm obs)
    (hA : ∀ ch ω, adm' ch ω → adm ch ω) : Kernel.Safe prog fn L args m adm' obs :=
  fun ch ω ha => h ch ω (hA ch ω ha)

end MojoProof.Sem

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- What obligation `d` of a block summary says holds, as text. -/
def Cond.text : Cond → String
  | .ok _ => "a value evaluates without a fault"
  | .bool _ => "a branch condition evaluates to a word"
  | .mem _ => "the block's memory effects run without a fault"

/-- Why the path `ps` of kernel `fn` is or is not a `RetWith contract` from valuation `V`
(`Ret.check contract`), with or without `fmul contract`: `.ok true` when it is; `.ok false` when
the thread leaves the path (an exit to another block, or a last block that does not return);
`.error` with the block (named by `fn`'s local names) and the first of its obligations that does
not hold, or the fault of the last block's effects. -/
def Ret.why (contract : Bool) (fn : Func) (V : Valuation) :
    List (Nat × List Cond × Summary) → Except String Bool
  | [] => .ok false
  | (l, ds, S) :: ps =>
    let vs := vals V S.nodes
    let name := s!"%{fn.names.getD l s!"{l}"}"
    match ds.zipIdx.find? (fun (d, _) => !decide (d.Holds V vs)) with
    | some (d, i) =>
      let f := match d with
        | .ok x => match x.eval V vs with
          | .error e => s!": {faultText e}"
          | .ok _ => ""
        | .bool x => match x.eval V vs with
          | .error e => s!": {faultText e}"
          | .ok _ => ": the value is not a word"
        | .mem es => match SEff.run V vs es with
          | .error e => s!": {faultText e}"
          | .ok _ => ""
      .error s!"block {name}: obligation {i} of {ds.length} ({d.text}) does not hold{f}"
    | none => match ps with
      | [] =>
        if S.exit != .ret then .ok false else
        match SEff.run V vs S.effs with
        | .ok _ => .ok true
        | .error e => .error s!"block {name}: its effects fault: {faultText e}"
      | (l', _, _) :: _ =>
        if S.exit.dest V vs != some l' then .ok false else
          Ret.why contract fn (V.intoWith contract l S) ps

/-- The first obligation of `MojoProof.Sem.Kernel.admits contract` that does not hold, as text,
or `none` when it holds: the start's fault; else the first thread with one frame none of whose
paths of `paths` is a `RetWith contract` from its entry valuation on the memory the threads
before it left (`Ret.check contract`), with the block and obligation that `Ret.why contract`
names on the first path that names one; else the data race of the trace (by access and
range of keys, `MojoProof.Core.racyByKey`, which is `MojoProof.Core.racy` on every trace,
`MojoProof.Core.racyByKey_eq`), or its broken `!invariant.load` promise. One walk of the threads
in turn (`List.foldl`) carries the memory from each thread to the next, as `Kernel.mems` gives it
(the first path that `Ret.check contract` accepts, `Ret.out contract`), and stops at the first
thread none of whose paths it accepts: each thread takes its turn once, from the memory the walk
carries. -/
def Kernel.firstFail (contract : Bool) (prog : Program) (fn : Func) (L : Launch)
    (args : List Val) (m : Mem) (paths : List (List (Nat × List Cond × Summary)))
    (ch : Nat → Nat) (ω : Nat → Nat → Nat) : Option String :=
  match Grid.start prog fn L args m ch ω with
  | .error e => some s!"the start faults: {faultText e}"
  | .ok (g, c) =>
    let walk := (List.range g.threads.size).foldl (init := (g.mem, (none : Option String)))
      fun acc k => match acc with
      | (_, some _) => acc
      | (mem, none) => match (Grid.thread g k).frames with
        | [f] =>
          let V := Valuation.entry (c k) 0 mem f
          match paths.find? (Ret.check contract V) with
          | some p => (Ret.out contract V mem p, none)
          | none => (mem, some <| s!"thread {k}: " ++
            match (paths.map (Ret.why contract fn V)).findSome?
                (fun | .error e => some e | _ => none) with
            | some e => e
            | none => "none of the kernel's paths is the one the thread follows")
        | _ => (mem, none)
    match walk with
    | (_, some e) => some e
    | (mem, none) =>
      let tr := (mem.trace.map (Event.toCore L)).reverse
      if MojoProof.Core.racyByKey sig tr then
        some "race freedom: the trace of the threads, run in turn, has a data race \
          (MojoProof.Core.racy)"
      else if !MojoProof.Core.kept sig tr then
        some "the trace of the threads, run in turn, breaks the promise of an !invariant.load \
          (MojoProof.Core.kept)"
      else none

/-- The first thread with one frame of the start at `ch` and `ω` whose walk through the table
`sums` gives no path within `fuel` blocks (`walk contract` from its entry valuation, on the memory
the walks of the threads before it leave, `Kernel.walksTo`), as text; `none` when every such
thread's walk gives one, or when the start faults (`Kernel.firstFail` names the fault). -/
def Kernel.walkFail (contract : Bool) (prog : Program) (fn : Func) (L : Launch)
    (args : List Val) (m : Mem) (sums : List (Nat × Summary)) (fuel : Nat) (ch : Nat → Nat)
    (ω : Nat → Nat → Nat) : Option String :=
  match Grid.start prog fn L args m ch ω with
  | .error _ => none
  | .ok (g, c) => (List.range g.threads.size).findSome? fun k =>
    match (Grid.thread g k).frames with
    | [f] =>
      match walk contract fn sums
          (Valuation.entry (c k) 0 (Kernel.walksTo contract fn sums fuel g c k).1 f) fuel with
      | some _ => none
      | none => some s!"thread {k}: its walk from the entry block reaches no ret within {fuel} \
          blocks (the fuel), or stops at a branch whose condition is not a word or at an edge \
          that enters its block other than after its phis"
    | _ => none

open Lean Elab Command Meta

/-- `mojo_safe n := P fn`, `mojo_safe n := P fn contract` (`fmul contract` in the fragment),
either with `walk F` (the paths by walking the blocks' summaries, at most `F` blocks), and any of
these with `at L args m ch ω hm hf`, optionally followed by `data hd` (`hd : m.DataBelow`, for the
footprint's data route): the spec-free mode (the module docstring). -/
syntax (name := mojoSafe) "mojo_safe " ident " := " term:max term:max (&" contract")?
  (&" walk " num)?
  (&" at " term:max term:max term:max term:max term:max term:max term:max
    (&" data " term:max)?)? : command

/-- Elaborates `mojo_safe`; `unsafe` because it evaluates the function and the admission's
first failure. A refusal restores the environment from before the command (`rollback`): it adds
nothing. -/
@[command_elab mojoSafe] unsafe def elabMojoSafe : CommandElab := fun stx => rollback do
  let n := stx[1].getId
  let ns ← getCurrNamespace
  let base := ns ++ n
  let short (c : Name) : Name := c.replacePrefix ns .anonymous
  let Pstx : Lean.Term := ⟨stx[3]⟩
  let fnstx : Lean.Term := ⟨stx[4]⟩
  let fnText := toString fnstx.raw.prettyPrint
  let contract := !stx[5].isNone
  let cq : Lean.Term := quote contract
  let walkF : Option Nat := if stx[6].isNone then none else stx[6][1].isNatLit?
  let (P, fn, Pe, fne) ← liftTermElabM do
    let Pe ← Term.elabTermEnsuringType Pstx (mkConst ``Program)
    let fne ← Term.elabTermEnsuringType fnstx (mkConst ``Func)
    Term.synthesizeSyntheticMVarsNoPostponing
    let Pe ← instantiateMVars Pe
    let fne ← instantiateMVars fne
    pure (← evalExpr Program (mkConst ``Program) Pe, ← evalExpr Func (mkConst ``Func) fne, Pe,
      fne)
  -- the program and the function, terms of the caller's in each theorem: on no other axioms
  for (t, e) in [(Pstx, Pe), (fnstx, fne)] do
    liftCoreM <| Mutate.refuseForeign "mojo_safe" m!"{t.raw.prettyPrint}" e
  -- 1. the parameter clauses, from the function (not with `walk`, which runs no `mojo_kernel`)
  let cls ← if walkF.isSome then pure "" else match clausesFor fn.params with
    | .ok c => pure c
    | .error e => throwError "mojo_safe: {e} ({fnText})"
  -- 2. with `walk F`: the table of the blocks' summaries (`n.b<i>`, `n.sums`) and `n.table`, or
  -- an earlier `table` theorem of the same statement; else an earlier `covers` of the same
  -- program and kernel (`coversEntry`, with `contract` `coversEntryWith true`), or `mojo_kernel`
  -- with the clauses
  let fm := if contract then " with fmul contract" else ""
  let (coversN, sumsN?) ← match walkF with
    | some _ => do
      let name (l : Nat) : String := s!"%{fn.names.getD l s!"{l}"}"
      let mut sums : Array (Nat × Summary) := #[]
      for b in fn.blocks do
        let l := b.label
        match summarizeAt false P fn l (phiCount fn l) (fun σ tm => σ.exitAt fn l tm) contract with
        | none => throwError "mojo_safe: block {name l} (block {sums.size} of {fnText}) is \
            outside the checker's fragment{fm} ({fnText})"
        | some S => sums := sums.push (l, S)
      let mut bns : Array (Nat × Name) := #[]
      for ((l, S), i) in sums.toList.zipIdx do
        bns := bns.push (l, ← liftCoreM <| kernelDef (base ++ .mkSimple s!"b{i}")
          (mkConst ``Summary) (toExpr S) s!"The summary of block `{name l}` (block {i}) of \
            `{fnText}`, from after its `phi`s (`summarizeAt false` at `phiCount`{if contract then
            ", with `fmul contract` in the fragment" else ""}, computed by `mojo_safe`).")
      let sumsN ← liftTermElabM do
        let pairTy := mkApp2 (mkConst ``Prod [Level.zero, Level.zero]) (mkConst ``Nat)
          (mkConst ``Summary)
        let es ← bns.toList.mapM fun (l, b) => mkAppM ``Prod.mk #[toExpr l, mkConst b]
        kernelDef (base ++ `sums) (mkApp (mkConst ``List [Level.zero]) pairTy)
          (← mkListLit pairTy es) s!"The table of `{fnText}`'s blocks: each block's label and \
            its summary from after its `phi`s, computed by `mojo_safe`."
      let tableT ← liftTermElabM do
        let e ← Term.elabTerm (← `($(mkCIdent ``coversTable) $cq $Pstx $fnstx
          $(mkCIdent sumsN) = true)) (some (mkSort .zero))
        Term.synthesizeSyntheticMVarsNoPostponing
        instantiateMVars e
      let earlier := (← getEnv).constants.fold (init := none) fun acc c ci =>
        if acc.isSome then acc else match c, ci with
          | .str _ "table", .thmInfo t => if t.type == tableT then some c else none
          | _, _ => none
      match earlier with
      | some c => do
        liftCoreM <| Mutate.refuseForeign "mojo_safe" m!"the earlier theorem {c}" (mkConst c)
          m!", which it would reuse ({fnText})"
        pure (c, some sumsN)
      | none => do
        addAudited "mojo_safe" stx (base ++ `table)
          (← `($(mkCIdent ``coversTable) $cq $Pstx $fnstx $(mkCIdent sumsN) = true))
          (← `(by decide +kernel)) m!" ({fnText})"
        addDocStringCore (base ++ `table) s!"The block checker accepts each summary of \
          `{short sumsN}` at its block of `{fnText}` from after the block's `phi`s \
          (`coversTable {contract}`{if contract then ", with `fmul contract`" else ""}, \
          evaluated by the kernel)."
        pure (base ++ `table, some sumsN)
    | none => do
      pure (← coversFor "mojo_safe" stx n Pstx fnstx Pe fne cls contract fnText, none)
  let Fq : Lean.Term := ⟨(Syntax.mkNumLit (toString (walkF.getD 0))).raw⟩
  -- 3. with `at`: the walks' failure (with `walk`), the admission's first failure at the
  -- launch, then the addresses' test, evaluated (a refused launch adds nothing more)
  let a := stx[7]
  let (L, args, m) : Lean.Term × Lean.Term × Lean.Term := (⟨a[1]⟩, ⟨a[2]⟩, ⟨a[3]⟩)
  let (ch, ω, hm) : Lean.Term × Lean.Term × Lean.Term := (⟨a[4]⟩, ⟨a[5]⟩, ⟨a[6]⟩)
  let hf : Lean.Term := ⟨a[7]⟩
  let Ltext := toString L.raw.prettyPrint
  let paths : TermElabM Lean.Term := match sumsN? with
    | some sumsN => `($(mkCIdent ``Kernel.walks) $cq $Pstx $fnstx $L $args $m
        $(mkCIdent sumsN) $Fq $ch $ω)
    | none => do
      let t ← inferType (mkConst coversN)
      let some (_, lhs, _) := t.eq? | throwError "mojo_safe: {coversN} is not an equation"
      Term.exprToSyntax lhs.appArg!
  let evalStr (mk : TermElabM Lean.Term) : CommandElabM (Option String) := liftTermElabM do
    let e ← Term.elabTermEnsuringType (← mk) (mkApp (mkConst ``Option [0]) (mkConst ``String))
    Term.synthesizeSyntheticMVarsNoPostponing
    evalExpr (Option String) (mkApp (mkConst ``Option [0]) (mkConst ``String))
      (← instantiateMVars e)
  let evalWhy (f : Name) : CommandElabM (Option String) :=
    evalStr do `($(mkCIdent f) $cq $Pstx $fnstx $L $args $m $(← paths) $ch $ω)
  -- the data route's memory: the caller gives `data hd`, or `m` elaborates to an application of
  -- `Witness.mem`
  let wit ← if a.isNone || !a[8].isNone then pure false else liftTermElabM do
    let e ← Term.elabTermEnsuringType m (mkConst ``MojoProof.Sem.Mem)
    Term.synthesizeSyntheticMVarsNoPostponing
    pure ((← instantiateMVars e).consumeMData.isAppOf ``MojoProof.Sem.Witness.mem)
  let evalB (t : TermElabM Lean.Term) (edit : Expr → MetaM Expr := pure) : CommandElabM Bool :=
    liftTermElabM do
      let e ← Term.elabTermEnsuringType (← t) (mkConst ``Bool)
      Term.synthesizeSyntheticMVarsNoPostponing
      evalExpr Bool (mkConst ``Bool) (← edit (← instantiateMVars e))
  -- on the data route, when `next` is positive and block 0 absent, each `Kernel.Foot.pre?` of
  -- `Kernel.footRoute`'s body as the right side of `Kernel.Foot.pre?_of_data`, which reads no byte
  -- of the memory but the maps' cells and equals it at a memory of `Mem.DataBelow` (`hd`, or
  -- `Witness.mem_data`)
  let onData ← if a.isNone || (a[8].isNone && !wit) then pure false else
    evalB `(decide (0 < ($m).next) && (($m).blocks 0).isNone)
  -- the right side under the theorem's eight binders (`F`, `fn`, `l`, `args`, `m`, `h`, `hp`,
  -- `h0`; it names none of the last three)
  let rhs := (List.range 8).foldl (fun e _ => e.bindingBody!)
    (← liftCoreM do pure (← getConstInfo ``Kernel.Foot.pre?_of_data).type) |>.appArg!
  let toData (e : Expr) : MetaM Expr := do
    let e ← deltaExpand e (· == ``Kernel.footRoute)
    pure <| e.replace fun x => if x.isAppOfArity ``Kernel.Foot.pre? 5 then
      some (rhs.instantiateRev (x.getAppArgs ++ #[x, x, x])) else none
  -- 3a. with `at`, without `walk` and `contract`: the footprint's route when `Kernel.footRoute`
  -- passes at the launch, arguments and memory (evaluated, on the data route as above); the
  -- admission's tests are then not run
  let onRoute ← if a.isNone || sumsN?.isSome || contract then pure false else
    evalB (do `($(mkCIdent ``Kernel.footRoute) $Pstx $fnstx $(← paths) $L $args $m))
      (if onData then toData else pure)
  let walkWhy ← match a.isNone, sumsN? with
    | false, some sumsN =>
      evalStr `($(mkCIdent ``Kernel.walkFail) $cq $Pstx $fnstx $L $args $m $(mkCIdent sumsN)
        $Fq $ch $ω)
    | _, _ => pure none
  let fail ← match walkWhy with
    | some w => pure (some w)
    | none => if a.isNone || onRoute then pure none else evalWhy ``Kernel.firstFail
  if let some why := fail then
    throwError "mojo_safe: the admission does not hold at {Ltext}: {why} ({fnText})"
  let apart ← if a.isNone || onRoute then pure none else evalWhy ``Kernel.apartWhy
  if let some why := apart then
    throwError "mojo_safe: the addresses at the choice {ch.raw.prettyPrint} fail the address \
      check at {Ltext}: {why} ({fnText})"
  -- 3b. with `at`, on either route: `hm` and `hf` elaborated against their types (`hm`'s, the
  -- memory's pointer bytes known, `Mem.BytesIn`, which the route's theorems do not use), an error
  -- refusing the command (`Term.withoutErrToSorry`), and so do a hole, an elaborated placeholder
  -- (`Expr.hasSorry`) in `hm`, and in each of `hm`, `hf` and the statement `n.safe_at` is to
  -- have (the launch, the arguments, the memory, the choice and the oracle) a constant on other
  -- axioms than `propext`, `Classical.choice` and `Quot.sound` (`Mutate.refuseForeign`); these
  -- name the slot, and each theorem added below is checked again as it is added (`addAudited`),
  -- since a term elaborated here may elaborate otherwise where it is spliced
  unless a.isNone do liftTermElabM <| Term.withoutErrToSorry do
    let chk (t ty : Lean.Term) (what : String) : TermElabM Unit := do
      let e ← Term.elabTermEnsuringType t (← Term.elabType ty)
      Term.synthesizeSyntheticMVarsNoPostponing
      let e ← instantiateMVars e
      if e.hasExprMVar then
        throwError "mojo_safe: {t.raw.prettyPrint} leaves a hole of {what}, no proof ({fnText})"
      if e.hasSorry then
        throwError "mojo_safe: {t.raw.prettyPrint} holds a placeholder for a missing proof of \
          {what}, no proof ({fnText})"
      Mutate.refuseForeign "mojo_safe" m!"{t.raw.prettyPrint}" e
        m!": no proof of {what} ({fnText})"
    chk hm (← `(($m).BytesIn ($m).Known)) "the memory's pointer bytes (Mem.BytesIn)"
    unless a[8].isNone do
      chk ⟨a[8][1]⟩ (← `(($m).DataBelow))
        "the memory's data bytes below its blocks' sizes (Mem.DataBelow)"
    let tyf ← Term.elabType (← `(($m).FreeAbove))
    let ef ← instantiateMVars (← Term.elabTermEnsuringType hf tyf)
    Term.synthesizeSyntheticMVarsNoPostponing
    Mutate.refuseForeign "mojo_safe" m!"{hf.raw.prettyPrint}" (← instantiateMVars ef)
      m!": no proof that the memory is free above its blocks (Mem.FreeAbove) ({fnText})"
    let st ← Term.elabType (← `($(mkCIdent ``Kernel.Safe) $Pstx $fnstx $L $args $m
      (fun ch' ω' => ch' = $ch ∧ ω' = $ω) (fun m => some m.blocks)))
    Term.synthesizeSyntheticMVarsNoPostponing
    Mutate.refuseForeign "mojo_safe" m!"the launch, arguments, memory, choice or oracle"
      (← instantiateMVars st) m!" ({fnText})"
  -- 4. `n.safe`: an earlier theorem of the same statement, or one added
  let (safeE, safeT) ← liftTermElabM do
    let e ← Term.elabTerm (← if sumsN?.isSome then
        `($(mkCIdent ``Kernel.safe_of_walks) (hfn := by mojo_entry) $(mkCIdent coversN) $Fq)
      else `($(mkCIdent ``Kernel.safe_of_admits) (hfn := by mojo_entry) $(mkCIdent coversN))) none
    Term.synthesizeSyntheticMVarsNoPostponing
    let e ← instantiateMVars e
    pure (e, ← inferType e)
  let safeN := (← getEnv).constants.fold (init := none) fun acc c ci =>
    if acc.isSome then acc else match c, ci with
      | .str _ "safe", .thmInfo t => if t.type == safeT then some c else none
      | _, _ => none
  if let some c := safeN then
    liftCoreM <| Mutate.refuseForeign "mojo_safe" m!"the earlier theorem {c}" (mkConst c)
      m!", which it would reuse ({fnText})"
  let fmd := if contract then ", with `fmul contract` in the checker's fragment" else ""
  if safeN.isNone then
    let name := base ++ `safe
    liftCoreM <| Mutate.refuseForeign "mojo_safe" m!"the proof of {name}" safeE m!" ({fnText})"
    liftCoreM <| addDecl (.thmDecl { name, levelParams := [], type := safeT, value := safeE })
    addDocStringCore (base ++ `safe) <| match sumsN? with
      | some sumsN => s!"**`{fnText}` is safe** (`Kernel.Safe`) for every launch, arguments \
        and memory whose pointer bytes are known, at the admission `Kernel.admitsWalk \
        {contract}` of the walks of its threads through the table `{short sumsN}` of at most \
        {walkF.getD 0} blocks each, for the observation of the blocks{fmd}: \
        `Kernel.safe_of_walks` at `{coversN}` (`mojo_safe {n} … walk {walkF.getD 0}`). It \
        covers this one kernel."
      | none => s!"**`{fnText}` is safe** (`Kernel.Safe`) for every \
        launch, arguments and memory whose pointer bytes are known, at the admission \
        `Kernel.Admits {contract}` of its paths, for the observation of the blocks{fmd}: \
        `Kernel.safe_of_admits` at `{coversN}`, with the parameters' clauses{cls} derived \
        from the function (`mojo_safe {n}`). It covers this one kernel."
  -- 5. with `at`: the kernel safe at the launch, and the witness
  if a.isNone then return
  if onRoute then
    -- the footprint's route: `n.foot`, its `footOf` equation, the family `n.fam` and its instance
    let pathsT ← pathsOf "mojo_safe" coversN
    let (footN, _, famN, shFree) ←
      elabFam s!"mojo_safe {n} … at" n (n ++ `fam) Pstx fnstx fnText coversN pathsT
    -- the caller's side: by its data route when the memory holds data bytes below its blocks'
    -- sizes, by the caller's `hd` (`data hd`) or at a `Witness.mem` application by
    -- `Witness.mem_data`; else by the scan, `Kernel.Foot.pre?` whole
    let data? : Option (Lean.Term × Lean.Term × Lean.Term) ← if !a[8].isNone then
        pure (some (⟨a[8][1]⟩, ← `((by decide +kernel)),
          ← `($(mkCIdent ``Option.eq_none_of_isNone) (by decide +kernel))))
      else if wit then
        pure (some (← `($(mkCIdent ``MojoProof.Sem.Witness.mem_data) _ _),
          ← `($(mkCIdent ``MojoProof.Sem.Witness.mem_pos) _ _),
          ← `($(mkCIdent ``MojoProof.Sem.Witness.mem_zero) _ _)))
      else pure none
    let launchT ← `($(mkCIdent ``Kernel.Foot.launch) $(mkCIdent footN) $L)
    let preT ← `($(mkCIdent ``Kernel.Foot.pre?) $(mkCIdent footN) $fnstx ($Pstx).layout $args $m)
    let instOf (hl hp : Lean.Term) : CommandElabM Lean.Term := do
      let i ← `($(mkCIdent famN) $hl ($(mkCIdent ``Kernel.Foot.pre?_sound) $hf $hp))
      if shFree then pure i else `($i rfl)
    let value ← match data? with
      | none => do
        let inst ← instOf (← `((($(mkCIdent ``Bool.and_eq_true) _ _).mp h).1))
          (← `((($(mkCIdent ``Bool.and_eq_true) _ _).mp h).2))
        `(have h : ($launchT && $preT) = true := (by decide +kernel)
          $inst)
      | some (hdT, hpT, h0T) => do
        let inst ← instOf (← `(hl)) (← `(hp))
        `(have hl : $launchT = true := (by decide +kernel)
          have hp : $preT = true := ($(mkCIdent ``Kernel.Foot.pre?_of_data) $(mkCIdent footN)
            $fnstx ($Pstx).layout $args (m := $m) $hdT $hpT $h0T).trans (by decide +kernel)
          $inst)
    addAudited "mojo_safe" stx (base ++ `safe_at)
      (← `($(mkCIdent ``Kernel.Safe) $Pstx $fnstx $L $args $m
          (fun ch' ω' => ch' = $ch ∧ ω' = $ω) (fun m => some m.blocks)))
      value m!" ({fnText})"
    let shTxt := if shFree then "" else ", and `hsh` by `rfl`"
    let hdTxt := if a[8].isNone then "`Witness.mem_data`, `Witness.mem_pos` and \
        `Witness.mem_zero`: the memory is a `Witness.mem`"
      else s!"`{a[8][1].prettyPrint}`, with the memory's `next` positive and its block 0 absent \
        evaluated by the kernel"
    let preTxt := if data?.isNone then "its launch test and the caller's side's test \
        (`Kernel.Foot.pre?`) evaluated by the kernel, reading every byte below each block's size \
        and each read extent"
      else s!"its launch test evaluated by the kernel, and the caller's side's test \
        (`Kernel.Foot.pre?`) by `Kernel.Foot.pre?_of_data` at the memory's data bytes ({hdTxt}), \
        its remainder, which reads no byte of the memory but the maps' cells, evaluated by the \
        kernel"
    addDocStringCore (base ++ `safe_at) s!"**`{fnText}` is safe at one launch**: at the launch \
      `{Ltext}`, the arguments `{args.raw.prettyPrint}` and the memory `{m.raw.prettyPrint}`, at \
      the one address choice `{ch.raw.prettyPrint}` and oracle `{ω.raw.prettyPrint}`: \
      `{short famN}` (`{n}.fam`) at that launch, {preTxt}, the caller's side by \
      `Kernel.Foot.pre?_sound` and the memory's `Mem.FreeAbove` (`hf`){shTxt}. An instance of a \
      family: no thread is run."
    return
  let hc : Lean.Term ← if sumsN?.isSome then
      `($(mkCIdent ``Kernel.walks_covers) $(mkCIdent coversN) $Fq $L $args $m $ch $ω)
    else pure (mkCIdent coversN)
  addAudited "mojo_safe" stx (base ++ `apart)
    (← `($(mkCIdent ``MojoProof.Sem.Kernel.Sound) $Pstx $fnstx $L $args $m
        (fun ch' ω' => ch' = $ch ∧ ω' = $ω) (fun m => some m.blocks)
        ($(mkCIdent ``MojoProof.Sem.Kernel.Apart) (fun a => (($Pstx).layout.ptr a).1))))
    (← `(have hfn : ($Pstx).entry ($fnstx).name = some $fnstx := (by mojo_entry);
        $(mkCIdent ``MojoProof.Sem.Kernel.sound_apart) (hfn := hfn) $hc $hm $hf
        (by decide +kernel))) m!" ({fnText})"
  let atWhat := if sumsN?.isSome then
      s!"the walks of the threads (`Kernel.walks_covers` at `{coversN}`)" else s!"`{coversN}`"
  addDocStringCore (base ++ `apart) s!"**`{fnText}` is safe at one launch with addresses that \
    pass the address check**: at the launch `{Ltext}`, the arguments \
    `{args.raw.prettyPrint}` and the memory `{m.raw.prettyPrint}`, at the one address choice \
    `{ch.raw.prettyPrint}` and oracle `{ω.raw.prettyPrint}`, the kernel is sound for the \
    observation of the blocks and the relation `Kernel.Apart` at the program's pointer widths \
    (`Kernel.sound_apart` at {atWhat}, the admission with the test decided by \
    `decide +kernel`). A test of one launch, one choice and one oracle: it names no footprint \
    and no family."
  addAudited "mojo_safe" stx (base ++ `safe_at)
    (← `($(mkCIdent ``Kernel.Safe) $Pstx $fnstx $L $args $m
        (fun ch' ω' => ch' = $ch ∧ ω' = $ω) (fun m => some m.blocks)))
    (← `($(mkCIdent ``Kernel.Safe.of_sound) $(mkCIdent (base ++ `apart)))) m!" ({fnText})"
  addDocStringCore (base ++ `safe_at) s!"**`{fnText}` is safe at one launch**: at the launch \
    `{Ltext}`, the arguments `{args.raw.prettyPrint}` and the memory `{m.raw.prettyPrint}`, at \
    the one address choice `{ch.raw.prettyPrint}` and oracle `{ω.raw.prettyPrint}` \
    (`Kernel.Safe.of_sound` at `{n}.apart`, whose admission the kernel decides). A test of one \
    launch."
  addAudited "mojo_safe" stx (base ++ `obs)
    (← `(Launch.Valid $L ∧ ∃ y, $(mkCIdent ``Kernel.Obs) $Pstx $fnstx $L $args $m
        (fun m => some m.blocks) $ch $ω y ∧
        $(mkCIdent ``MojoProof.Sem.Kernel.Apart) (fun a => (($Pstx).layout.ptr a).1) y))
    (← `(⟨$(mkCIdent ``Launch.Valid.of_valid) (by decide),
        $(mkCIdent ``Kernel.Sound.exists_obs) $(mkCIdent (base ++ `apart)) ⟨rfl, rfl⟩⟩))
    m!" ({fnText})"
  addDocStringCore (base ++ `obs) s!"**The witness of `{n}.apart`**: the launch `{Ltext}` is \
    valid (`Launch.Valid.of_valid`), and some complete run of `{fnText}` on it at the choice \
    `{ch.raw.prettyPrint}` and oracle `{ω.raw.prettyPrint}` is observed with blocks whose \
    addresses pass the address check (`Kernel.Apart` at the program's pointer widths; \
    `Kernel.Sound.exists_obs` at `{n}.apart`). A test of one launch, one choice and one oracle."

end MojoProof.Sym
