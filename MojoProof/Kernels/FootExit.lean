import MojoProof.Kernels.FootLoopBound

/-!
# The early exits beside a counted loop's chain, and their runs keeping the invariant

`Kernel.safe_of_foot_paths` (MojoProof/Kernels/FootLoopSafe.lean) takes, beside the chain of a
counted loop, paths from the entry to `ret` that a thread may take instead, such as a thread out
of the range of a row that leaves at the guard before the loop. This file reads those paths off
the chain and proves that a run along one keeps the footprint's invariant.

* `Kernel.blockEnt`: the block of a label as a path entry, summarized as `Kernel.chainOf` does.
* `Kernel.retPath`: the path from a label along branches to `ret` (fuel bounded).
* `Kernel.exitsFrom`, `Kernel.exitsOf`: at each block of the path into the loop, each successor
  of its exit (`Exit.succs`) that is not the next block's label, with the path to `ret` from
  there after the blocks up to it. For every program, kernel and chain; code, not a theorem.
* `Kernel.exitTest`: whether a path has loads alone and ends at a block with no effects that
  returns (`Kernel.loadsOnly`, `Kernel.retEnd`), decided per kernel.
* `Kernel.retWith_exit`, `Kernel.retWith_exits`: for every flag, valuation, footprint and path
  that `Kernel.exitTest` accepts, the walk of the path with its effects at their places gives its
  run to `ret` (`RetWith`) with a memory of the invariant at `k + 1` from the invariant at `k`;
  over a list of paths, the first disjunct of `Kernel.safe_of_foot_paths`' premise `hR`.

* `Kernel.cutRet`, `WalkWith.of_cutRet`, `PathGuard.cutRet`: a path with its last block's exit
  set to `ret`, which a walk and a guard do not read.
* `Kernel.condsFree`, `PathGuard.of_free`, `PathGuard.append_free`, `Kernel.offFree`,
  `Kernel.offFree_guard`: a path that parts from a guarded one onto blocks with free conditions is
  guarded.
* `Kernel.splitTest`, `Kernel.walk_split`: for every flag, valuation and path `pin` with exits
  `X` that the decided test accepts (the tree check at `pin` cut with `X`), the guard of `pin`
  gives the walk of `pin` or of a path of `X`: which one is not a premise.
* `Kernel.exitsTest`, `Kernel.safe_of_foot_exits`: `Kernel.safe_of_foot_paths` at
  `Kernel.exitsOf`, its per-thread disjunction replaced by the guard of the path in, the places of
  an exit's effects and `Kernel.LoopRun` at a walk of the path in.

* `Kernel.Foot.copy_effAt`: for every footprint, program, kernel, launch, arguments and memory of
  the footprint's precondition, a load of a `byval` parameter's copy at a thread's entry
  valuation is in no written buffer's block.
* `Kernel.copyEff`, `Kernel.copyPath`, `Kernel.lastOf_mem`, `Kernel.Foot.copyPath_effAt`: a path
  whose effects are copies' loads in its first block alone (decided per kernel) has each effect at
  its place from a thread's entry valuation.
* `Kernel.safe_of_foot_split`: `Kernel.safe_of_foot_exits` with `Kernel.LoopRun` from
  `Kernel.loopRun_of` and the places of the path in's and the exits' effects from
  `Kernel.Foot.copyPath_effAt`; `Kernel.LoopRest`, what it leaves of a thread that walks the
  path in.
* `Kernel.loopFlag`, `Kernel.splitOf`, `Kernel.splitOf_some`, `Kernel.splitCheck`,
  `Kernel.SplitRest`, `Kernel.safe_of_split`: the decided premises of `Kernel.safe_of_foot_split`
  in one test of a program and kernel, and the theorem from it; for every program and kernel.
* `mojo_split n := P fn`: the theorem `n` at one kernel, `Kernel.splitCheck` by `decide +kernel`;
  a kernel it refuses (reduced in the kernel first) adds nothing.
* `Exit.condOf`, `Kernel.condsOfExit`, `Kernel.conds_of_dest`, `Kernel.pathGuard_head`: a block
  whose obligations are its exit's condition's (a counted loop's header) holds them when its exit
  goes to some block, so a path's guard is its tail's from there; for all exits and paths.
* `Kernel.loopRun_of_prior`, `Kernel.loopRun_of_tail`: `Kernel.loopRun_of` with the header's part
  of each round's guard proved (by induction on the rounds, `Kernel.loopOf_round`,
  `Kernel.loopOf_counter_args`), for every program and kernel whose header `Kernel.condsOfExit`
  accepts, each round's premises given the rounds before it (`Kernel.RoundsBefore`) in the first;
  `Kernel.LoopRest`, and so `Kernel.SplitRest`, ask only the round's guard after the header.

The guard of the path in at a thread's entry valuation, and the rounds' guards after the header,
places and path out, are not proved here.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The block of label `l` as a path entry**, for program `P`, kernel `fn` and flag `c`: its
summary from after its `phi`s (`summarizeAt false` at `phiCount`, the exit from `SState.exitAt`,
`fmul contract` read when `c`), as `Kernel.chainOf` summarizes each block, with its summary's
obligations; `none` outside the checker's fragment. -/
def Kernel.blockEnt (P : Program) (fn : Func) (c : Bool) (l : Nat) :
    Option (Nat × List Cond × Summary) :=
  (summarizeAt false P fn l (phiCount fn l) (fun σ tm => σ.exitAt fn l tm) c).map
    fun S => (l, S.obls, S)

/-- **The path from label `l` along branches to `ret`**, for program `P`, kernel `fn`, flag `c`
and fuel `n`: the blocks (`Kernel.blockEnt`) from `l` whose exits are branches with one target,
the last one's exit `ret`; `none` at a conditional branch with two targets, outside the checker's
fragment, or when the fuel runs out. -/
def Kernel.retPath (P : Program) (fn : Func) (c : Bool) :
    Nat → Nat → Option (List (Nat × List Cond × Summary))
  | 0, _ => none
  | n + 1, l => (Kernel.blockEnt P fn c l).bind fun b =>
    match b.2.2.exit with
    | .ret => some [b]
    | .br d => (Kernel.retPath P fn c n d).map (b :: ·)
    | .phi _ d e => if d = e then (Kernel.retPath P fn c n d).map (b :: ·) else none
    | .cond .. => none

/-- **The exits to `ret` off a path**, for program `P`, kernel `fn`, flag `c` and fuel: at each
block of the path, for each successor of its exit (`Exit.succs`) other than the next block's
label, the blocks of the path up to it followed by the path from that target to `ret`
(`Kernel.retPath`), where there is one. -/
def Kernel.exitsFrom (P : Program) (fn : Func) (c : Bool) (fuel : Nat) :
    List (Nat × List Cond × Summary) → List (List (Nat × List Cond × Summary))
  | [] => []
  | b :: bs =>
    ((b.2.2.exit.succs.filter fun t =>
        decide (bs.head?.map (·.1) ≠ some t)).filterMap
          fun t => (Kernel.retPath P fn c fuel t).map (b :: ·)) ++
      (Kernel.exitsFrom P fn c fuel bs).map (b :: ·)

/-- **The early exits beside a chain**, for every program `P`, kernel `fn`, flag `c` and chain
`C`: `Kernel.exitsFrom` on the path into the first loop `(C.l, C.ds, C.S) :: C.E`, at fuel the
number of `fn`'s blocks. Each starts at the chain's first block, leaves the path into the loop at
a target of a block's exit that is not the next block, and goes along branches to `ret`: a thread
out of the range of a row, at the guard before the loop. Code, not a theorem. -/
def Kernel.exitsOf (P : Program) (fn : Func) (c : Bool) (C : LoopChain) :
    List (List (Nat × List Cond × Summary)) :=
  Kernel.exitsFrom P fn c fn.blocks.size ((C.l, C.ds, C.S) :: C.E)

/-- **Whether a path to `ret` keeps the invariant by its decided pieces**: the path is not empty,
its blocks' effects are loads alone (`Kernel.loadsOnly`), and it ends at a block with no effects
that returns (`Kernel.retEnd`). -/
def Kernel.exitTest : List (Nat × List Cond × Summary) → Bool
  | [] => false
  | (l, ds, S) :: ps => Kernel.loadsOnly ((l, ds, S) :: ps) && Kernel.retEnd l S ps

/-- **A run along a path that `Kernel.exitTest` accepts keeps the invariant**, for every flag `c`,
footprint `Fo`, kernel `fn`, arguments `args`, start memory `m₀`, indices `ix`, widths `wd`,
thread `k`, valuation `V` of thread `k` (`hk`) and path `(l, ds, S) :: ps` that
`Kernel.exitTest` accepts (`ht`): its walk from `V` (`hw`), its effects at their places
(`Kernel.Foot.EffAt`, `hE`), `Kernel.Foot.Keeps` at `(k ≤ ·)` of `V`'s memory (`hM`) and
`Kernel.Foot.Accs` at `k` of its trace (`hT`) give its run to `ret` (`RetWith`) with a memory of
`Keeps` at `(k + 1 ≤ ·)` and `Accs` at `k + 1`. Loads keep the blocks (`Kernel.lastWith_keeps`,
`Kernel.Foot.Keeps.of_blocks`), the accesses are at their places (`Kernel.Foot.Accs.path`), and
the last block has no effects (`Kernel.retWith_of_walk`). -/
theorem Kernel.retWith_exit {c : Bool} {Fo : Kernel.Foot} {fn : Func} {args : List Val}
    {m₀ : Mem} {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {k : Nat}
    {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} (ht : Kernel.exitTest ((l, ds, S) :: ps) = true)
    (hk : V.ctx.who.thread = k) (hw : WalkWith c V ((l, ds, S) :: ps))
    (hE : ∀ b ∈ V.blocksWith c l S ps, ∀ e ∈ b.2.2.effs,
      Kernel.Foot.EffAt Fo fn args ix wd b.1 (vals b.1 b.2.2.nodes) e)
    (hM : Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) V.mem)
    (hT : Kernel.Foot.Accs Fo fn args ix wd k V.mem.trace) :
    RetWith c V (fun me => Kernel.Foot.Keeps Fo fn args m₀ (k + 1 ≤ ·) me ∧
      Kernel.Foot.Accs Fo fn args ix wd (k + 1) me.trace) ((l, ds, S) :: ps) := by
  simp only [Kernel.exitTest, Bool.and_eq_true] at ht
  have he : (V.lastWith c l S ps).2.2.effs = [] := by
    have h2 := ht.2
    unfold Kernel.retEnd at h2
    rw [Bool.and_eq_true, List.isEmpty_iff] at h2
    rw [Kernel.lastWith_eq]
    exact h2.1
  refine Kernel.retWith_of_walk ht.2 hw ⟨(Kernel.Foot.Keeps.of_blocks hM
    (Kernel.lastWith_keeps (Kernel.loadsOnly_sound ht.1)).1).mono
      fun _ hj => Nat.le_of_succ_le hj, ?_⟩
  exact Kernel.Foot.Accs.path (by rw [hk]; omega) hE (hT.mono (Nat.le_succ k))
    (by rw [he]; rfl)

/-- **A run along one of a list of paths that `Kernel.exitTest` accepts keeps the invariant**, for
every flag `c`, footprint `Fo`, kernel `fn`, arguments `args`, start memory `m₀`, indices `ix`,
widths `wd`, thread `k`, valuation `V` of thread `k` (`hk`) and list `paths` each of whose paths
`Kernel.exitTest` accepts (`ht`, decided per kernel): from `Kernel.Foot.Keeps` at `(k ≤ ·)` (`hM`)
and `Kernel.Foot.Accs` at `k` (`hT`), the walk from `V` of a path of the list with its effects at
their places (`h`) gives a path of the list run to `ret` with a memory of `Keeps` at
`(k + 1 ≤ ·)` and `Accs` at `k + 1` (`Kernel.retWith_exit`): the first disjunct of
`Kernel.safe_of_foot_paths`' premise `hR` at `paths`, such as `Kernel.exitsOf`'s. -/
theorem Kernel.retWith_exits {c : Bool} {Fo : Kernel.Foot} {fn : Func} {args : List Val}
    {m₀ : Mem} {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {k : Nat}
    {V : Valuation} {paths : List (List (Nat × List Cond × Summary))}
    (ht : paths.all Kernel.exitTest = true) (hk : V.ctx.who.thread = k)
    (hM : Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) V.mem)
    (hT : Kernel.Foot.Accs Fo fn args ix wd k V.mem.trace)
    (h : ∃ l ds S ps, (l, ds, S) :: ps ∈ paths ∧ WalkWith c V ((l, ds, S) :: ps) ∧
      ∀ b ∈ V.blocksWith c l S ps, ∀ e ∈ b.2.2.effs,
        Kernel.Foot.EffAt Fo fn args ix wd b.1 (vals b.1 b.2.2.nodes) e) :
    ∃ ps ∈ paths, RetWith c V (fun me => Kernel.Foot.Keeps Fo fn args m₀ (k + 1 ≤ ·) me ∧
      Kernel.Foot.Accs Fo fn args ix wd (k + 1) me.trace) ps := by
  obtain ⟨l, ds, S, ps, hp, hw, hE⟩ := h
  exact ⟨_, hp, Kernel.retWith_exit (List.all_eq_true.1 ht _ hp) hk hw hE hM hT⟩

/-- **A path with its last block's exit set to `ret`**: for every path, its blocks with the last
one's summary given exit `.ret` (the empty path is itself). The path into a loop, cut at its edge
into the header, as a leaf of the tree check (`pathTree`). A walk does not read the last block's
exit (`WalkWith.of_cutRet`). -/
def Kernel.cutRet : List (Nat × List Cond × Summary) → List (Nat × List Cond × Summary)
  | [] => []
  | [(l, ds, S)] => [(l, ds, { S with exit := .ret })]
  | b :: b' :: p => b :: Kernel.cutRet (b' :: p)

/-- For every block `(l, ds, S)` and path `p`, `Kernel.cutRet` of `(l, ds, S) :: p` is the block
`(l, ds, S')` before `Kernel.cutRet p`, where `S'` has `S`'s nodes and is `S` when `p` is not
empty. -/
theorem Kernel.cutRet_cons (l : Nat) (ds : List Cond) (S : Summary) :
    ∀ p : List (Nat × List Cond × Summary), ∃ S' : Summary, S'.nodes = S.nodes ∧
      Kernel.cutRet ((l, ds, S) :: p) = (l, ds, S') :: Kernel.cutRet p ∧ (p ≠ [] → S' = S)
  | [] => ⟨{ S with exit := .ret }, rfl, rfl, fun h => absurd rfl h⟩
  | _ :: _ => ⟨S, rfl, rfl, fun _ => rfl⟩

/-- **A walk of a path cut at its last block is a walk of the path**, for every flag, valuation
and path: `WalkWith` reads the exit of each block but the last (`Kernel.cutRet`). -/
theorem WalkWith.of_cutRet {c : Bool} :
    ∀ {V : Valuation} {p : List (Nat × List Cond × Summary)},
      WalkWith c V (Kernel.cutRet p) → WalkWith c V p
  | _, [], _ => trivial
  | _, [(_, _, _)], h => h
  | V, (l, ds, S) :: (l', ds', S') :: q, h => by
    obtain ⟨S'', -, he, -⟩ := Kernel.cutRet_cons l' ds' S' q
    have h' : WalkWith c V ((l, ds, S) :: (l', ds', S'') :: Kernel.cutRet q) := by
      have e : Kernel.cutRet ((l, ds, S) :: (l', ds', S') :: q) =
          (l, ds, S) :: Kernel.cutRet ((l', ds', S') :: q) := rfl
      rw [e, he] at h
      exact h
    exact ⟨h'.1, h'.2.1, WalkWith.of_cutRet (by rw [he]; exact h'.2.2)⟩

/-- **The guard of a path is the guard of the path cut at its last block**, for every flag,
valuation and path: `PathGuard` reads the exit of each block but the last (`Kernel.cutRet`). -/
theorem PathGuard.cutRet {c : Bool} :
    ∀ {V : Valuation} {p : List (Nat × List Cond × Summary)},
      PathGuard c V p → PathGuard c V (Kernel.cutRet p)
  | _, [], _ => trivial
  | _, [(_, _, _)], h => h
  | V, (l, ds, S) :: (l', ds', S') :: q, h => by
    obtain ⟨S'', -, he, -⟩ := Kernel.cutRet_cons l' ds' S' q
    show PathGuard c V ((l, ds, S) :: Kernel.cutRet ((l', ds', S') :: q))
    rw [he]
    refine ⟨h.1, fun hd => ?_⟩
    have h2 := PathGuard.cutRet (h.2 hd)
    rw [he] at h2
    exact h2

/-- Whether each condition of `ds` is `.mem []`, the success of no effect, which holds at every
valuation (`Kernel.condsFree_holds`): a block that only branches on, such as an early exit's. -/
def Kernel.condsFree (ds : List Cond) : Bool :=
  ds.all (· == .mem [])

/-- For every conditions `ds` that `Kernel.condsFree` accepts, valuation and node values, each
condition of `ds` holds. -/
theorem Kernel.condsFree_holds {ds : List Cond} (h : Kernel.condsFree ds = true) {V : Valuation}
    {vs : List (Except Fault Val)} : ∀ d ∈ ds, d.Holds V vs := by
  intro d hd
  have hd' : d = .mem [] := by simpa using List.all_eq_true.1 h d hd
  subst hd'
  exact ⟨_, rfl⟩

/-- **The guard of a path with free conditions**: for every flag, valuation and path each of whose
blocks has conditions that `Kernel.condsFree` accepts, the path meets `PathGuard`. -/
theorem PathGuard.of_free {c : Bool} :
    ∀ {V : Valuation} {p : List (Nat × List Cond × Summary)},
      p.all (fun b => Kernel.condsFree b.2.1) = true → PathGuard c V p
  | _, [], _ => trivial
  | _, [(_, _, _)], h => Kernel.condsFree_holds (by simpa using h)
  | _, (_, _, _) :: (_, _, _) :: _, h => by
    rw [List.all_cons, Bool.and_eq_true] at h
    exact ⟨Kernel.condsFree_holds h.1, fun _ => PathGuard.of_free h.2⟩

/-- **The guard of a path that parts from a guarded one onto free conditions**: for every flag,
valuation `V` and paths `pre ++ q` and `pre ++ r` with `pre` not empty, if `pre ++ q` meets
`PathGuard` from `V` and each block of `r` has conditions that `Kernel.condsFree` accepts, then
`pre ++ r` meets `PathGuard` from `V`: the blocks of `pre` are reached along both alike. -/
theorem PathGuard.append_free {c : Bool} :
    ∀ {V : Valuation} {pre q r : List (Nat × List Cond × Summary)}, pre ≠ [] →
      PathGuard c V (pre ++ q) → r.all (fun b => Kernel.condsFree b.2.1) = true →
      PathGuard c V (pre ++ r)
  | _, [], _, _, h, _, _ => absurd rfl h
  | _, [(_, _, _)], _, [], _, hg, _ => PathGuard.head hg
  | _, [(_, _, _)], _, (_, _, _) :: _, _, hg, hr =>
    ⟨PathGuard.head hg, fun _ => PathGuard.of_free hr⟩
  | V, (l, ds, S) :: (l', ds', S') :: pre, q, r, _, hg, hr => by
    have hg' : PathGuard c V ((l, ds, S) :: (l', ds', S') :: (pre ++ q)) := hg
    exact ⟨hg'.1, fun hd => PathGuard.append_free (List.cons_ne_nil _ _) (hg'.2 hd) hr⟩

/-- **Whether a path parts from another onto free conditions**: for paths `pin` and `p`, whether
for some `i` with `0 < i ≤ pin.length` the first `i` blocks of `p` are those of `pin` and each
block of `p` after them has conditions that `Kernel.condsFree` accepts. An early exit of
`Kernel.exitsOf` off the path into a loop whose blocks after the guard only branch on. -/
def Kernel.offFree (pin p : List (Nat × List Cond × Summary)) : Bool :=
  (List.range (pin.length + 1)).any fun i => decide (0 < i) && decide (p.take i = pin.take i) &&
    (p.drop i).all fun b => Kernel.condsFree b.2.1

/-- For every flag, valuation `V` and paths `pin` and `p` that `Kernel.offFree` accepts, `p` meets
`PathGuard` from `V` when `pin` does (`PathGuard.append_free` at `pin`'s first `i` blocks). -/
theorem Kernel.offFree_guard {c : Bool} {pin p : List (Nat × List Cond × Summary)}
    (h : Kernel.offFree pin p = true) {V : Valuation} (hg : PathGuard c V pin) :
    PathGuard c V p := by
  simp only [Kernel.offFree, List.any_eq_true, List.mem_range, Bool.and_eq_true,
    decide_eq_true_eq] at h
  obtain ⟨i, hi, ⟨h0, ht⟩, hd⟩ := h
  have hne : pin.take i ≠ [] := by
    intro he
    rw [List.take_eq_nil_iff] at he
    rcases he with he | he
    · omega
    · subst he; simp at hi; omega
  rw [← List.take_append_drop i pin] at hg
  rw [← List.take_append_drop i p, ht]
  exact PathGuard.append_free hne hg hd

/-- **Whether a path and its exits split every run**: for the path `pin` into a loop and a list
`X` of paths, whether the tree check accepts `pin` cut at its last block (`Kernel.cutRet`) with
`X` (`pathTree`), and each path of `X` parts from `pin` onto free conditions
(`Kernel.offFree`). Decided per kernel. -/
def Kernel.splitTest (pin : List (Nat × List Cond × Summary))
    (X : List (List (Nat × List Cond × Summary))) : Bool :=
  pathTree (Kernel.cutRet pin :: X) && X.all (Kernel.offFree pin)

/-- **A run walks the path into the loop or one of its exits**, for every flag, valuation `V`,
path `pin` and list `X` of paths that `Kernel.splitTest` accepts (`ht`): if `pin` meets
`PathGuard` from `V` (`hg`), then `pin` is a `WalkWith` from `V`, or some path of `X` is. The
other paths' guards from `hg` (`Kernel.offFree_guard`, `PathGuard.cutRet`), then
`pathTree_sound`, and a walk of `pin` cut is a walk of `pin` (`WalkWith.of_cutRet`). The
guard's bit at each block is not read: the tree check covers both of its values. -/
theorem Kernel.walk_split {c : Bool} {pin : List (Nat × List Cond × Summary)}
    {X : List (List (Nat × List Cond × Summary))} (ht : Kernel.splitTest pin X = true)
    {V : Valuation} (hg : PathGuard c V pin) :
    WalkWith c V pin ∨ ∃ l ds S q, (l, ds, S) :: q ∈ X ∧ WalkWith c V ((l, ds, S) :: q) := by
  rw [Kernel.splitTest, Bool.and_eq_true] at ht
  obtain ⟨l, ds, S, q, hp, hw, -⟩ := pathTree_sound (contract := c) ht.1 (V := V) fun p hp => by
    rcases List.mem_cons.1 hp with rfl | hp
    · exact PathGuard.cutRet hg
    · exact Kernel.offFree_guard (List.all_eq_true.1 ht.2 p hp) hg
  rcases List.mem_cons.1 hp with he | hp
  · exact .inl (WalkWith.of_cutRet (by rw [← he]; exact hw))
  · exact .inr ⟨l, ds, S, q, hp, hw⟩

/-- **Whether a chain's early exits split every run and keep the invariant by their decided
pieces**, for program `P`, kernel `fn`, flag `c` and chain `C`: `Kernel.splitTest` at the path
into the loop and `Kernel.exitsOf P fn c C`, `Kernel.exitTest` at each exit, and the path checker
from the entry at the exits (`coversEntryAt`, `alloca` off). Decided per kernel. -/
def Kernel.exitsTest (P : Program) (fn : Func) (c : Bool) (C : LoopChain) : Bool :=
  Kernel.splitTest ((C.l, C.ds, C.S) :: C.E) (Kernel.exitsOf P fn c C) &&
    (Kernel.exitsOf P fn c C).all Kernel.exitTest &&
    coversEntryAt false c P fn (Kernel.exitsOf P fn c C)

/-- **A counted loop's kernel with early exits safe at every launch of its footprint's test, from
the guard of the path in**: `Kernel.safe_of_foot_paths` at the paths `Kernel.exitsOf P fn
contract C`, for every program `P`, kernel `fn` that is its entry of its name (`hfn`) and passes
its check (`hf`), module globals of the start's kinds (`hg`), flag, fuel, footprint `Fo` that
`Kernel.footLoopOf` gives (`h`), chain `C` and counted loop `F` that `Kernel.loopOf` gives (`hl`)
with one loop `L` (`hL`) that `Kernel.loopRunTest` accepts (`ht`) and that the chain checker
accepts (`hcL`), whose exits `Kernel.exitsTest` accepts (`hx`), launch `La` of `Fo`'s test
(`hLa`), arguments and memory of `Fo.Pre` (`hP`) whose integer arguments are words (`hI`), and
admission: at every start, each thread `k` with frame `f` and memory `M` of the invariant needs
the path in guarded at its entry valuation (`PathGuard`), the places of the effects of each exit
it walks (`Kernel.Foot.EffAt`), and `Kernel.LoopRun` when it walks the path in (`hR`). Which of
the two it walks is not a premise (`Kernel.walk_split`): an out-of-range thread's walk of its
exit follows from the guard. -/
theorem Kernel.safe_of_foot_exits {P : Program} {fn : Func} {contract : Bool} {fuel : Nat}
    {Fo : Kernel.Foot} {C : LoopChain} {F : Kernel.FootLoop} {L : LoopSeg} {La : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (h : Kernel.footLoopOf P fn contract fuel = some Fo)
    (hl : Kernel.loopOf P fn contract = .ok (C, F)) (hL : C.loops = [L])
    (ht : Kernel.loopRunTest C = true) (hx : Kernel.exitsTest P fn contract C = true)
    (hcL : coversChainsAt false contract P fn [C] = true) (hLa : Fo.launch La = true)
    (hP : Fo.Pre fn P.layout args m) (hI : Kernel.IntArgs fn args) (hf : fn.check P.module = .ok ())
    (hg : ∀ g ∈ P.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : ∀ ch ω g c, Grid.start P fn La args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps Fo fn args g.mem (k ≤ ·) M →
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd k M.trace →
        (Grid.thread g k).frames = [f] →
        PathGuard contract (Valuation.entry (c k) 0 M f) ((C.l, C.ds, C.S) :: C.E) ∧
        (∀ l ds S ps, (l, ds, S) :: ps ∈ Kernel.exitsOf P fn contract C →
          WalkWith contract (Valuation.entry (c k) 0 M f) ((l, ds, S) :: ps) →
          ∀ b ∈ (Valuation.entry (c k) 0 M f).blocksWith contract l S ps, ∀ e ∈ b.2.2.effs,
            Kernel.Foot.EffAt Fo fn args (Kernel.loopIx La) Kernel.loopWd b.1
              (vals b.1 b.2.2.nodes) e) ∧
        (WalkWith contract (Valuation.entry (c k) 0 M f) ((C.l, C.ds, C.S) :: C.E) →
          Kernel.LoopRun contract fn C F L Fo La args g.mem k (Valuation.entry (c k) 0 M f)))
    (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits P.layout P.module.globals.toList La.dynShared = true := by rfl) :
    Kernel.Safe P fn La args m adm (fun m => some m.blocks) := by
  rw [Kernel.exitsTest, Bool.and_eq_true, Bool.and_eq_true] at hx
  obtain ⟨⟨hs, hX⟩, hc⟩ := hx
  refine Kernel.safe_of_foot_paths h hc hcL hLa hP hf hg
    (fun ch ω g c hst k hk M f hM hT hf' => ?_) hfn hsh
  obtain ⟨hG, hE, hR'⟩ := hR ch ω g c hst k hk M f hM hT hf'
  rcases Kernel.walk_split hs hG with hw | ⟨l, ds, S, ps, hp, hw⟩
  · exact .inr (Kernel.retLs_of_start hl hL ht hP hI hst hk hM hT hf' (hR' hw) hfn)
  · exact .inl (Kernel.retWith_exits hX
      (by show (c k).who.thread = k; rw [(Grid.start_ctx hst k).2.1]) hM hT
      ⟨l, ds, S, ps, hp, hw, hE l ds S ps hp hw⟩)

/-- **A load of a `byval` copy at a thread's entry valuation is at its footprint's place**: for
every footprint `F`, program `P`, kernel `fn` that is its entry of its name (`hfn`), launch,
arguments `args` and memory `m` of `F.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`,
memory `M` that keeps the start's memory for `F` at the threads from `k` on
(`Kernel.Foot.Keeps`), step count `n`, indices, widths, node values, and register `r` naming a
parameter `i` that is `byval(T)` (`hr`, `hq`, `ht`): the load through `r` at thread `k`'s entry
valuation on `M` (`Kernel.Foot.EffAt`) is in no written buffer's block. Its pointer is the
copy's (`Grid.start_arg`), a block of space 0 that thread `k` owns (`byvalBlock`), which `M`
keeps; a buffer's block is of space 1 in `M` (`Kernel.Foot.Keeps.space`). -/
theorem Kernel.Foot.copy_effAt {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (k ≤ ·) M) (n : Nat)
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat}
    {vs : List (Except Fault Val)} {lbl pc r i : Nat} {q : Param} {t : Ty}
    (hr : Kernel.paramOf fn r = some i) (hq : fn.params[i]? = some q) (ht : q.byval? = some t)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    Kernel.Foot.EffAt F fn args ix wd (Valuation.entry (c k) n M f) vs (.load lbl pc (.reg r)) := by
  intro _ _ _ _ _ _ _ _ y p hy hp
  refine .inl fun e he _ hcb => ?_
  obtain ⟨hpn, hu⟩ := Kernel.paramOf_some hr hq
  obtain ⟨v, hv⟩ : ∃ v, args[i]? = some v :=
    ⟨_, List.getElem?_eq_getElem (hP.arity ▸ (List.getElem?_eq_some_iff.1 hq).1)⟩
  obtain ⟨w, hreg, hA⟩ := Grid.start_arg h hk hf hq hv hpn hu hfn
  obtain ⟨b, bs, rfl, -, -, -, hb⟩ := hA.1 t ht
  have hy' : y = .ptr ⟨b, 0⟩ := by
    simp only [SVal.eval, Valuation.entry, hreg, pure, Except.pure, Except.ok.injEq] at hy
    exact hy.symm
  subst hy'
  have hp' : p = ⟨b, 0⟩ := by
    simp only [Val.addr?, pure, Except.pure, Except.ok.injEq] at hp
    exact hp.symm
  subst hp'
  have hsp := Kernel.Foot.Keeps.space hP h hM he hcb
  rw [hM.1 k (Nat.le_refl k) b _ hb rfl] at hsp
  simp [byvalBlock] at hsp

/-- Whether effect `e` is a load through a register naming a `byval` parameter of `fn`
(`Kernel.paramOf`, `Param.byval?`): a load of a copy. -/
def Kernel.copyEff (fn : Func) : SEff → Bool
  | .load _ _ (.reg r) =>
    (Kernel.paramOf fn r).any fun i => fn.params[i]?.any fun q => q.byval?.isSome
  | _ => false

/-- **Whether a path's effects are copies' loads in its first block alone**: each effect of the
first block is a load of a copy (`Kernel.copyEff`), and the other blocks have no effects. -/
def Kernel.copyPath (fn : Func) : List (Nat × List Cond × Summary) → Bool
  | [] => true
  | (_, _, S) :: ps => S.effs.all (Kernel.copyEff fn) && ps.all fun b => b.2.2.effs.isEmpty

/-- For every label, summary and path whose first block is not its last, the last block's label
and summary (`Kernel.lastOf`) are a block's of the path after the first. -/
theorem Kernel.lastOf_mem (l : Nat) (S : Summary) :
    ∀ (x : Nat × List Cond × Summary) (qs : List (Nat × List Cond × Summary)),
      ∃ b ∈ x :: qs, Kernel.lastOf l S (x :: qs) = (b.1, b.2.2)
  | (_, _, _), [] => ⟨_, List.mem_cons_self, rfl⟩
  | (l', _, S'), y :: qs =>
    let ⟨b, hb, e⟩ := Kernel.lastOf_mem l' S' y qs
    ⟨b, List.mem_cons_of_mem _ hb, e⟩

/-- **A path of copies' loads has its effects at their places from a thread's entry valuation**:
for every footprint `F`, program, kernel `fn` that is its entry of its name, launch, arguments
and memory of `F.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory `M` of
`Kernel.Foot.Keeps` at the threads from `k` on, flag, indices, widths and path that
`Kernel.copyPath fn` accepts (`ht`): each effect of each block of the path walked from thread
`k`'s entry valuation on `M` is at `F`'s place (`Kernel.Foot.EffAt`): the first block's by
`Kernel.Foot.copy_effAt`, and the others have none. -/
theorem Kernel.Foot.copyPath_effAt {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (k ≤ ·) M) {contract : Bool}
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (ht : Kernel.copyPath fn ((l, ds, S) :: ps) = true)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∀ b ∈ (Valuation.entry (c k) 0 M f).blocksWith contract l S ps, ∀ e ∈ b.2.2.effs,
      Kernel.Foot.EffAt F fn args ix wd b.1 (vals b.1 b.2.2.nodes) e := by
  rw [Kernel.copyPath, Bool.and_eq_true] at ht
  intro b hb e he
  obtain ⟨qs, hq, rfl⟩ := Valuation.mem_blocksWith hb
  cases qs with
  | nil =>
    have hc := List.all_eq_true.1 ht.1 e he
    match e, hc with
    | .load lbl pc (.reg r), hc =>
      simp only [Kernel.copyEff, Option.any_eq_true] at hc
      obtain ⟨i, hi, q, hq', hb'⟩ := hc
      obtain ⟨t, htq⟩ := Option.isSome_iff_exists.1 hb'
      exact Kernel.Foot.copy_effAt hP h hk hf hM 0 hi hq' htq hfn
  | cons x qs =>
    obtain ⟨b', hb', e'⟩ := Kernel.lastOf_mem l S x qs
    have hS : (Valuation.lastWith contract (Valuation.entry (c k) 0 M f) l S (x :: qs)).2.2 =
        b'.2.2 := by rw [Kernel.lastWith_eq, e']
    rw [hS] at he
    have h0 := List.all_eq_true.1 ht.2 b' (hq.subset hb')
    rw [List.isEmpty_iff] at h0
    rw [h0] at he
    cases he

/-- The condition of a conditional exit (`Exit.cond`, `Exit.phi`); `none` for `br` and `ret`. -/
def Exit.condOf : Exit → Option SVal
  | .cond x _ _ | .phi x _ _ => some x
  | _ => none

/-- **Whether a block's obligations are its exit's condition's alone**, for exit `X` and
obligations `ds`: each is `Cond.bool x` or `Cond.ok x` with `x` the condition of `X`
(`Exit.condOf`), or `Cond.mem []`. Decided per block (a counted loop's header: its `icmp`). -/
def Kernel.condsOfExit (X : Exit) (ds : List Cond) : Bool :=
  ds.all fun d => match d, X.condOf with
    | .bool x, some c => x == c
    | .ok x, some c => x == c
    | .mem [], _ => true
    | _, _ => false

/-- **A block whose obligations are its exit's condition's holds them when its exit goes
somewhere**, for every exit `X` and obligations `ds` that `Kernel.condsOfExit` accepts (`ht`),
valuation `V`, node values `vs` and block `l`: if `X.dest V vs = some l` (`hd`), each obligation
of `ds` holds at `V` and `vs`. A `br` or `ret` has no condition, so `ds` is `Cond.mem []` alone
there; a `cond` or `phi` exit's condition is a word, as `Exit.dest` gives none otherwise; and
`Cond.mem []` runs no effect. For all exits; with `Kernel.loopOf_counter_args`, whose header's
exit goes to the round below the trip count, a counted loop's header obligations at the head of
each round below it. -/
theorem Kernel.conds_of_dest {X : Exit} {ds : List Cond} (ht : Kernel.condsOfExit X ds = true)
    {V : Valuation} {vs : List (Except Fault Val)} {l : Nat} (hd : X.dest V vs = some l) :
    ∀ d ∈ ds, d.Holds V vs := by
  have hc : ∀ x, X.condOf = some x → ∃ w b, x.eval V vs = .ok (.bits w b) := by
    intro x hx
    cases X with
    | br _ => cases hx
    | ret => cases hx
    | cond y d e =>
      simp only [Exit.condOf, Option.some.injEq] at hx
      subst hx
      simp only [Exit.dest, Exit.target] at hd
      split at hd
      · next w b h => exact ⟨_, _, h⟩
      · cases hd
    | phi y d e =>
      simp only [Exit.condOf, Option.some.injEq] at hx
      subst hx
      simp only [Exit.dest] at hd
      split at hd
      · next w b h => exact ⟨_, _, h⟩
      · cases hd
  intro d hm
  have hd' := List.all_eq_true.1 ht d hm
  match d, hX : X.condOf, hd' with
  | .bool x, some c, h =>
    simp only [beq_iff_eq] at h
    subst h
    exact hc x hX
  | .ok x, some c, h =>
    simp only [beq_iff_eq] at h
    subst h
    obtain ⟨w, b, hb⟩ := hc x hX
    exact ⟨_, hb⟩
  | .mem [], _, _ => exact ⟨V.mem, rfl⟩
  | .bool _, none, h => simp at h
  | .ok _, none, h => simp at h
  | .mem (_ :: _), _, h => simp at h

/-- **A path's guard from its first block's exit**, for every flag `c`, valuation `V` and path
`(l, ds, S) :: ps` whose first block's obligations are its exit's condition's
(`Kernel.condsOfExit`, `ht`): when that exit goes to some block from `V` (`hd`), `PathGuard`
holds if the rest of the path's guard holds from the block's successor valuation whenever the
exit goes to its next block (`hr`). For all paths; at a counted loop's round, the first block is
the header, whose exit goes to the round below the trip count (`Kernel.loopOf_counter_args`), so
what is left of the round's guard is that of the round's blocks after the header. -/
theorem Kernel.pathGuard_head {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (ht : Kernel.condsOfExit S.exit ds = true) {l₀ : Nat}
    (hd : S.exit.dest V (vals V S.nodes) = some l₀)
    (hr : ∀ l' ds' S' ps', ps = (l', ds', S') :: ps' →
      S.exit.dest V (vals V S.nodes) = some l' → PathGuard c (V.intoWith c l S) ps) :
    PathGuard c V ((l, ds, S) :: ps) := by
  cases ps with
  | nil => exact Kernel.conds_of_dest ht hd
  | cons p ps' =>
    obtain ⟨l', ds', S'⟩ := p
    exact ⟨Kernel.conds_of_dest ht hd, hr l' ds' S' ps' rfl⟩

/-- **The rounds before round `n` of a counted loop ran**, at flag `c`, kernel `fn`, chain `C`,
loop `L` and valuation `V` at the path in's entry: each head after `i < n` rounds
(`Valuation.roundWith c L.h L.H L.B`'s `i`-th iterate from the loop's entry) makes a round
(`RoundWith`) whose header's `phi`s evaluate on the back edge (`Kernel.PhisOn`). What
`Kernel.loopRun_of_prior` gives each round's premises, so that round `n`'s guard may read the
counter's value at round `n` (`Kernel.loopOf_counter_args`). -/
def Kernel.RoundsBefore (c : Bool) (fn : Func) (C : LoopChain) (L : LoopSeg) (V : Valuation)
    (n : Nat) : Prop :=
  ∀ i < n, RoundWith c L.h L.p L.dh L.H L.B
      ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
    Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
      (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B

/-- **`Kernel.loopRun_of` with the header's part of each round's guard proved, each round's
premises given the rounds before it**: for every
program, kernel, flag `c`, chain `C` and counted loop `F` of `Kernel.loopOf` (`hl`) with one loop
`L` (`hL`) whose header's obligations are its exit's condition's (`hh`, `Kernel.condsOfExit`), and
`Kernel.loopRun_of`'s other premises, each of `hr`, `he` and `hx` may assume the rounds before
its round (`Kernel.RoundsBefore`), and the rounds' premise `hr` asks, of the head after `n` rounds
below the trip count, only the guard of the round's blocks after the header (when the header's
exit goes to the first of them) and the obligations `ds` of the round's last block. The header's
part: by induction on the rounds, each round below `n` is a `RoundWith` with its `phi`s
(`Kernel.loopOf_round`, from its guard, `Kernel.roundEdges` and `Kernel.backPhis_on`), so the
header's exit at round `n` goes to the round (`Kernel.loopOf_counter_args`), and
`Kernel.pathGuard_head` gives the guard. -/
theorem Kernel.loopRun_of_prior {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {ds : List Cond} (ht : Kernel.loopDec fn C L ds = true)
    (hh : Kernel.condsOfExit L.H.exit L.dh = true) {Fo : Kernel.Foot}
    {La : Launch} {args : List Val} {m₀ : Mem} {k : Nat} {V : Valuation} (hF : V.fn = fn)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith c V ((C.l, C.ds, C.S) :: C.E))
    (hr : ∀ n < F.trip.eval args, Kernel.RoundsBefore c fn C L V n → ∀ V',
      V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V) →
      (∀ l' ds' S' ps', L.B = (l', ds', S') :: ps' →
        L.H.exit.dest V' (vals V' L.H.nodes) = some l' →
        PathGuard c (V'.intoWith c L.h L.H) L.B) ∧
      ∀ d ∈ ds, d.Holds (V'.lastWith c L.h L.H L.B).1
        (vals (V'.lastWith c L.h L.H L.B).1 (Kernel.lastOf L.h L.H L.B).2.nodes))
    (hi : ∀ b ∈ V.blocksWith c C.l C.S C.E, ∀ e ∈ b.2.2.effs,
      Kernel.Foot.EffAt Fo fn args (Kernel.loopIx La) Kernel.loopWd b.1 (vals b.1 b.2.2.nodes) e)
    (he : ∀ n < F.trip.eval args, Kernel.RoundsBefore c fn C L V n → ∀ V',
      V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V) →
      ∀ b ∈ V'.blocksWith c L.h L.H L.B, ∀ e ∈ b.2.2.effs,
        Kernel.Foot.EffAt Fo fn args (Kernel.loopIx La) Kernel.loopWd b.1 (vals b.1 b.2.2.nodes) e)
    (hx : Kernel.RoundsBefore c fn C L V (F.trip.eval args) →
      ∀ V', V' = (Valuation.roundWith c L.h L.H L.B)^[F.trip.eval args]
        (Valuation.roundWith c C.l C.S C.E V) →
      Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) V'.mem →
      Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1) V'.mem.trace →
      WalkWith c V' ((L.h, L.dh, L.H) :: L.X) ∧
        Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) (V'.lastWith c L.h L.H L.X).1.mem ∧
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1)
          (V'.lastWith c L.h L.H L.X).1.mem.trace) :
    Kernel.LoopRun c fn C F L Fo La args m₀ k V := by
  have ht' := ht
  simp only [Kernel.loopDec, Bool.and_eq_true] at ht'
  obtain ⟨⟨⟨⟨⟨⟨⟨hE, ho⟩, hp⟩, hxi⟩, hB⟩, hxb⟩, hb⟩, -⟩ := ht'
  obtain ⟨w, Bv, hBd⟩ :=
    Kernel.loopOf_bound (c := c) hl hL hF hE (fun b hm => List.all_eq_true.mp ho b hm) hA
  have hin := Kernel.edgeWith_of_walk hF hxi hw
  have hpin := Kernel.phisOn_lit (c := c) hp V
  have hfn : ∀ n, ((Valuation.roundWith c L.h L.H L.B)^[n]
      (Valuation.roundWith c C.l C.S C.E V)).fn = fn := fun n => by
    rw [(Valuation.roundWith_k c L.h L.H L.B n _).2.1]
    exact (Valuation.roundWith_k c C.l C.S C.E 1 V).2.1.trans hF
  have hG : ∀ n, (∀ i < n, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B) → n < F.trip.eval args →
      PathGuard c ((Valuation.roundWith c L.h L.H L.B)^[n]
        (Valuation.roundWith c C.l C.S C.E V)) ((L.h, L.dh, L.H) :: L.B) := by
    intro n hR hn
    have hch := (Kernel.loopOf_counter_args hl hL hF hBd hE hA hin hpin n hR).2.2.2
    exact Kernel.pathGuard_head hh (hch.2 hn) fun l' ds' S' ps' hLB hd =>
      (hr n hn hR _ rfl).1 l' ds' S' ps' hLB hd
  have hQ : ∀ n ≤ F.trip.eval args, ∀ i < n, RoundWith c L.h L.p L.dh L.H L.B
        ((Valuation.roundWith c L.h L.H L.B)^[i] (Valuation.roundWith c C.l C.S C.E V)) ∧
      Kernel.PhisOn c fn L.h ((Valuation.roundWith c L.h L.H L.B)^[i]
        (Valuation.roundWith c C.l C.S C.E V)) L.h L.H L.B := by
    intro n
    induction n with
    | zero => intro _ i hi; exact absurd hi (Nat.not_lt_zero _)
    | succ n ih =>
      intro hn i hi
      have hQn := ih (by omega)
      rcases Nat.lt_succ_iff_lt_or_eq.1 hi with hi | rfl
      · exact hQn i hi
      · have hn' : i < F.trip.eval args := by omega
        have hF' := hfn i
        exact ⟨Kernel.loopOf_round hl hL hF hBd hE hA hin hpin i hQn hn' rfl (hG i hQn hn')
            (Kernel.roundEdges (of_decide_eq_true hB) hxb hF').1
            (Kernel.roundEdges (of_decide_eq_true hB) hxb hF').2,
          Kernel.backPhis_on rfl hb (hr i hn' hQn _ rfl).2⟩
  refine Kernel.loopRun_of hl hL ht hF hA hw (fun n hn V' hV => ?_) hi
    (fun n hn => he n hn (hQ n (Nat.le_of_lt hn))) (hx (hQ _ (Nat.le_refl _)))
  subst hV
  exact ⟨hG n (hQ n (Nat.le_of_lt hn)) hn, (hr n hn (hQ n (Nat.le_of_lt hn)) _ rfl).2⟩

/-- **`Kernel.loopRun_of` with the header's part of each round's guard proved**: for every
program, kernel, flag `c`, chain `C` and counted loop `F` of `Kernel.loopOf` (`hl`) with one loop
`L` (`hL`) whose header's obligations are its exit's condition's (`hh`, `Kernel.condsOfExit`), and
`Kernel.loopRun_of`'s other premises, the rounds' premise `hr` asks, of the head after `n` rounds
below the trip count, only the guard of the round's blocks after the header (when the header's
exit goes to the first of them) and the obligations `ds` of the round's last block:
`Kernel.loopRun_of_prior` with the rounds before each round unused. -/
theorem Kernel.loopRun_of_tail {P : Program} {fn : Func} {c : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn c = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) {ds : List Cond} (ht : Kernel.loopDec fn C L ds = true)
    (hh : Kernel.condsOfExit L.H.exit L.dh = true) {Fo : Kernel.Foot}
    {La : Launch} {args : List Val} {m₀ : Mem} {k : Nat} {V : Valuation} (hF : V.fn = fn)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith c V ((C.l, C.ds, C.S) :: C.E))
    (hr : ∀ n < F.trip.eval args, ∀ V',
      V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V) →
      (∀ l' ds' S' ps', L.B = (l', ds', S') :: ps' →
        L.H.exit.dest V' (vals V' L.H.nodes) = some l' →
        PathGuard c (V'.intoWith c L.h L.H) L.B) ∧
      ∀ d ∈ ds, d.Holds (V'.lastWith c L.h L.H L.B).1
        (vals (V'.lastWith c L.h L.H L.B).1 (Kernel.lastOf L.h L.H L.B).2.nodes))
    (hi : ∀ b ∈ V.blocksWith c C.l C.S C.E, ∀ e ∈ b.2.2.effs,
      Kernel.Foot.EffAt Fo fn args (Kernel.loopIx La) Kernel.loopWd b.1 (vals b.1 b.2.2.nodes) e)
    (he : ∀ n < F.trip.eval args, ∀ V',
      V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V) →
      ∀ b ∈ V'.blocksWith c L.h L.H L.B, ∀ e ∈ b.2.2.effs,
        Kernel.Foot.EffAt Fo fn args (Kernel.loopIx La) Kernel.loopWd b.1 (vals b.1 b.2.2.nodes) e)
    (hx : ∀ V', V' = (Valuation.roundWith c L.h L.H L.B)^[F.trip.eval args]
        (Valuation.roundWith c C.l C.S C.E V) →
      Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) V'.mem →
      Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1) V'.mem.trace →
      WalkWith c V' ((L.h, L.dh, L.H) :: L.X) ∧
        Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) (V'.lastWith c L.h L.H L.X).1.mem ∧
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1)
          (V'.lastWith c L.h L.H L.X).1.mem.trace) :
    Kernel.LoopRun c fn C F L Fo La args m₀ k V :=
  Kernel.loopRun_of_prior hl hL ht hh hF hA hw (fun n hn _ => hr n hn) hi (fun n hn _ => he n hn)
    fun _ => hx

/-- **What `Kernel.loopRun_of_prior` leaves of a thread that walks the path in**, at flag `c`,
kernel `fn`, chain `C`, counted loop `F`, loop `L`, the round's last block's obligations `ds`,
footprint `Fo`, launch `La`, arguments `args`, memory `m₀`, thread `k` and valuation `V` (`hr`,
`he` and `hx` of `Kernel.loopRun_of_prior`), each given the rounds before its round
(`Kernel.RoundsBefore`): each round's guard after the header (when the header's exit goes to the
round's next block) and `ds` at the round's last block, the places of each round's
effects (`Kernel.Foot.EffAt`), and the walk of the path out with the invariant at its last
block's entry. -/
def Kernel.LoopRest (c : Bool) (fn : Func) (C : LoopChain) (F : Kernel.FootLoop) (L : LoopSeg)
    (ds : List Cond) (Fo : Kernel.Foot) (La : Launch) (args : List Val) (m₀ : Mem) (k : Nat)
    (V : Valuation) : Prop :=
  (∀ n < F.trip.eval args, Kernel.RoundsBefore c fn C L V n → ∀ V',
      V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V) →
      (∀ l' ds' S' ps', L.B = (l', ds', S') :: ps' →
        L.H.exit.dest V' (vals V' L.H.nodes) = some l' →
        PathGuard c (V'.intoWith c L.h L.H) L.B) ∧
      ∀ d ∈ ds, d.Holds (V'.lastWith c L.h L.H L.B).1
        (vals (V'.lastWith c L.h L.H L.B).1 (Kernel.lastOf L.h L.H L.B).2.nodes)) ∧
  (∀ n < F.trip.eval args, Kernel.RoundsBefore c fn C L V n → ∀ V',
      V' = (Valuation.roundWith c L.h L.H L.B)^[n] (Valuation.roundWith c C.l C.S C.E V) →
      ∀ b ∈ V'.blocksWith c L.h L.H L.B, ∀ e ∈ b.2.2.effs,
        Kernel.Foot.EffAt Fo fn args (Kernel.loopIx La) Kernel.loopWd b.1
          (vals b.1 b.2.2.nodes) e) ∧
  (Kernel.RoundsBefore c fn C L V (F.trip.eval args) →
    ∀ V', V' = (Valuation.roundWith c L.h L.H L.B)^[F.trip.eval args]
        (Valuation.roundWith c C.l C.S C.E V) →
      Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) V'.mem →
      Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1) V'.mem.trace →
      WalkWith c V' ((L.h, L.dh, L.H) :: L.X) ∧
        Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) (V'.lastWith c L.h L.H L.X).1.mem ∧
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1)
          (V'.lastWith c L.h L.H L.X).1.mem.trace)

/-- **A counted loop's kernel with early exits safe at every launch of its footprint's test, from
its guards and rounds**: `Kernel.safe_of_foot_exits` with `Kernel.LoopRun` from
`Kernel.loopRun_of_prior` at the obligations `ds` of the round's last block that `Kernel.loopDec`
accepts (`hd`) and a header whose obligations are its exit's condition's (`hh`), and the places
of the effects of the path in and of the exits from `Kernel.Foot.copyPath_effAt`, where each is
a path of copies' loads in its first block alone (`hcp`, `Kernel.copyPath`). For every program `P`,
kernel `fn` that is its entry of its name (`hfn`) and passes its check (`hf`), module globals of the
start's kinds (`hg`), flag, fuel, footprint `Fo` of `Kernel.footLoopOf` (`h`), chain `C` and counted
loop `F` of `Kernel.loopOf` (`hl`) with one loop `L` (`hL`) that `Kernel.loopRunTest` (`ht`) and the
chain checker (`hcL`) accept, whose exits `Kernel.exitsTest` accepts (`hx`), launch `La` of `Fo`'s
test (`hLa`), arguments and memory of `Fo.Pre` (`hP`) whose integer arguments are words (`hI`), and
admission: what remains of each thread `k` with frame `f` and memory `M` of the invariant, at its
entry valuation, is the guard of the path in (`PathGuard`) and, when it walks the path in,
`Kernel.LoopRest` (`hR`): the rounds' guards after the header, the latch's obligations, the
rounds' places and the path out. -/
theorem Kernel.safe_of_foot_split {P : Program} {fn : Func} {contract : Bool} {fuel : Nat}
    {Fo : Kernel.Foot} {C : LoopChain} {F : Kernel.FootLoop} {L : LoopSeg} {La : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} {ds : List Cond}
    (h : Kernel.footLoopOf P fn contract fuel = some Fo)
    (hl : Kernel.loopOf P fn contract = .ok (C, F)) (hL : C.loops = [L])
    (ht : Kernel.loopRunTest C = true) (hd : Kernel.loopDec fn C L ds = true)
    (hh : Kernel.condsOfExit L.H.exit L.dh = true) (hx : Kernel.exitsTest P fn contract C = true)
    (hcp : (((C.l, C.ds, C.S) :: C.E) :: Kernel.exitsOf P fn contract C).all
      (Kernel.copyPath fn) = true)
    (hcL : coversChainsAt false contract P fn [C] = true) (hLa : Fo.launch La = true)
    (hP : Fo.Pre fn P.layout args m) (hI : Kernel.IntArgs fn args) (hf : fn.check P.module = .ok ())
    (hg : ∀ g ∈ P.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : ∀ ch ω g c, Grid.start P fn La args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps Fo fn args g.mem (k ≤ ·) M →
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd k M.trace →
        (Grid.thread g k).frames = [f] →
        PathGuard contract (Valuation.entry (c k) 0 M f) ((C.l, C.ds, C.S) :: C.E) ∧
        (WalkWith contract (Valuation.entry (c k) 0 M f) ((C.l, C.ds, C.S) :: C.E) →
          Kernel.LoopRest contract fn C F L ds Fo La args g.mem k (Valuation.entry (c k) 0 M f)))
    (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits P.layout P.module.globals.toList La.dynShared = true := by rfl) :
    Kernel.Safe P fn La args m adm (fun m => some m.blocks) := by
  rw [List.all_cons, Bool.and_eq_true] at hcp
  refine Kernel.safe_of_foot_exits h hl hL ht hx hcL hLa hP hI hf hg
    (fun ch ω g c hst k hk M f hM hT hfr => ?_) hfn hsh
  obtain ⟨hG, hW⟩ := hR ch ω g c hst k hk M f hM hT hfr
  have hF : (Valuation.entry (c k) 0 M f).fn = fn := by
    obtain ⟨t, f', hg', hf', hfn', -⟩ := Kernel.start_frame_fn hst hfn k hk
    have ht' : Grid.thread g k = t := by unfold Grid.thread; rw [hg']
    rw [ht', hf'] at hfr
    cases hfr
    exact hfn'
  refine ⟨hG, fun l ds' S ps hp _ =>
    Kernel.Foot.copyPath_effAt hP hst hk hfr hM (List.all_eq_true.1 hcp.2 _ hp) hfn,
    fun hw => ?_⟩
  obtain ⟨hr, he, hx'⟩ := hW hw
  exact Kernel.loopRun_of_prior hl hL hd hh hF (Kernel.Foot.Pre.ints_regs hP hI hst hk hfr hfn)
    hw hr
    (Kernel.Foot.copyPath_effAt hP hst hk hfr hM hcp.1 hfn) he hx'

/-- The flag of `Kernel.loopOf` a kernel's split is read at: `true` (with `fmul contract`) when
`Kernel.loopOf P fn true` reads a chain, else `false`. -/
def Kernel.loopFlag (P : Program) (fn : Func) : Bool := (Kernel.loopOf P fn true).toBool

/-- **The chain, counted loop, loop and latch obligations of a kernel**, for program `P` and
kernel `fn`: `Kernel.loopOf` at `Kernel.loopFlag` with one loop `L`, and the obligations of the
round's last block (the header when the round has no other block); `none` otherwise. -/
def Kernel.splitOf (P : Program) (fn : Func) :
    Option (LoopChain × Kernel.FootLoop × LoopSeg × List Cond) :=
  match Kernel.loopOf P fn (Kernel.loopFlag P fn) with
  | .ok (C, F) =>
    match C.loops with
    | [L] => some (C, F, L, ((L.B.getLast?).getD (L.h, L.dh, L.H)).2.1)
    | _ => none
  | .error _ => none

/-- What `Kernel.splitOf` reads: `Kernel.loopOf` at `Kernel.loopFlag` gives the chain and counted
loop, and the chain's loops are the one loop. -/
theorem Kernel.splitOf_some {P : Program} {fn : Func} {C : LoopChain} {F : Kernel.FootLoop}
    {L : LoopSeg} {ds : List Cond} (h : Kernel.splitOf P fn = some (C, F, L, ds)) :
    Kernel.loopOf P fn (Kernel.loopFlag P fn) = .ok (C, F) ∧ C.loops = [L] := by
  unfold Kernel.splitOf at h
  split at h
  · next C' F' hl =>
    split at h
    · next L' hL =>
      cases h
      exact ⟨hl, hL⟩
    · cases h
  · cases h

/-- **The decided premises of `Kernel.safe_of_foot_split` at a kernel**, for program `P` and
kernel `fn`, at `Kernel.splitOf`'s chain, loop and obligations: `Kernel.loopRunTest`,
`Kernel.loopDec`, `Kernel.condsOfExit` at the header, `Kernel.exitsTest`, `Kernel.copyPath` at
the path in and each exit, and the chain checker; and that `Kernel.footLoopOf` gives a footprint
at fuel 40 (so `mojo_split`'s premise `h` can hold); `false` when `Kernel.splitOf` gives none. -/
def Kernel.splitCheck (P : Program) (fn : Func) : Bool :=
  match Kernel.splitOf P fn with
  | some (C, _, L, ds) =>
    Kernel.loopRunTest C && Kernel.loopDec fn C L ds &&
      Kernel.condsOfExit L.H.exit L.dh && Kernel.exitsTest P fn (Kernel.loopFlag P fn) C &&
      (((C.l, C.ds, C.S) :: C.E) :: Kernel.exitsOf P fn (Kernel.loopFlag P fn) C).all
        (Kernel.copyPath fn) &&
      coversChainsAt false (Kernel.loopFlag P fn) P fn [C] &&
      (Kernel.footLoopOf P fn (Kernel.loopFlag P fn) 40).isSome
  | none => false

/-- **What `Kernel.safe_of_split` leaves**, for program `P`, kernel `fn`, footprint `Fo`, launch
`La`, arguments `args` and memory `m`: at `Kernel.splitOf`'s chain, loop and obligations, at
every start, each thread `k` with frame `f` and memory `M` of the invariant has the path in
guarded at its entry valuation (`PathGuard`) and, when it walks it, `Kernel.LoopRest`. -/
def Kernel.SplitRest (P : Program) (fn : Func) (Fo : Kernel.Foot) (La : Launch) (args : List Val)
    (m : Mem) : Prop :=
  ∀ C F L ds, Kernel.splitOf P fn = some (C, F, L, ds) →
    ∀ ch ω g c, Grid.start P fn La args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps Fo fn args g.mem (k ≤ ·) M →
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd k M.trace →
        (Grid.thread g k).frames = [f] →
        PathGuard (Kernel.loopFlag P fn) (Valuation.entry (c k) 0 M f) ((C.l, C.ds, C.S) :: C.E) ∧
        (WalkWith (Kernel.loopFlag P fn) (Valuation.entry (c k) 0 M f) ((C.l, C.ds, C.S) :: C.E) →
          Kernel.LoopRest (Kernel.loopFlag P fn) fn C F L ds Fo La args g.mem k
            (Valuation.entry (c k) 0 M f))

/-- **A kernel `Kernel.splitCheck` accepts is safe at every launch of its footprint's test, from
`Kernel.SplitRest`**: `Kernel.safe_of_foot_split` at `Kernel.splitOf`'s chain, loop and
obligations, for every program `P`, kernel `fn` that is its entry of its name (`hfn`) and passes
its check (`hf`), module globals of the start's kinds (`hg`), fuel, footprint `Fo` of
`Kernel.footLoopOf` at `Kernel.loopFlag` (`h`), launch `La` of `Fo`'s test (`hLa`), arguments and
memory of `Fo.Pre` (`hP`) whose integer arguments are words (`hI`), and admission. -/
theorem Kernel.safe_of_split {P : Program} {fn : Func} {fuel : Nat} {Fo : Kernel.Foot}
    {La : Launch} {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (hs : Kernel.splitCheck P fn = true)
    (h : Kernel.footLoopOf P fn (Kernel.loopFlag P fn) fuel = some Fo) (hLa : Fo.launch La = true)
    (hP : Fo.Pre fn P.layout args m) (hI : Kernel.IntArgs fn args) (hf : fn.check P.module = .ok ())
    (hg : ∀ g ∈ P.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : Kernel.SplitRest P fn Fo La args m)
    (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits P.layout P.module.globals.toList La.dynShared = true := by rfl) :
    Kernel.Safe P fn La args m adm (fun m => some m.blocks) := by
  unfold Kernel.splitCheck at hs
  split at hs
  · next C F L ds hso =>
    obtain ⟨hl, hL⟩ := Kernel.splitOf_some hso
    simp only [Bool.and_eq_true] at hs
    obtain ⟨⟨⟨⟨⟨⟨ht, hd⟩, hh⟩, hx⟩, hcp⟩, hcL⟩, -⟩ := hs
    exact Kernel.safe_of_foot_split h hl hL ht hd hh hx hcp hcL hLa hP hI hf hg (hR C F L ds hso)
      hfn hsh
  · cases hs

open Lean Elab Command in
/-- The elaboration of `mojo_split` and `mojo_split_in`, command `cmd` declaring `n` from check
`chk` (named `chkName` in the error): reduce the `Bool` term `chk` in the kernel
(`Lean.Kernel.isDefEq` with `true`); when it is `true` elaborate the theorem `thm`, else fail with
the command's own error and add nothing. -/
def Kernel.splitCmd (cmd chkName : String) (n : Ident) (chk : Lean.Term) (thm : Lean.Command) :
    CommandElabM Unit := do
  let ok ← liftTermElabM do
    let e ← Term.elabTermEnsuringType chk (mkConst ``Bool)
    Term.synthesizeSyntheticMVarsNoPostponing
    let e ← instantiateMVars e
    pure (Lean.Kernel.isDefEq (← getEnv) {} e (mkConst ``Bool.true) matches .ok true)
  unless ok do
    throwError m!"{cmd}: {chkName} is not decided true at the kernel of {n.getId}; \
      the command adds nothing"
  elabCommand thm

/-- `mojo_split n := P fn`: the theorem `n`, `Kernel.Safe` of kernel `fn` of program `P` at every
launch of its footprint's test (`Kernel.footLoopOf` at `Kernel.loopFlag` and fuel 40), every
arguments and memory of its caller's side whose integer arguments are words
(`Kernel.intArgsOk`), from the kernel's check, the module's globals, the shared memory at the
launch and `Kernel.SplitRest`: `Kernel.safe_of_split` with `Kernel.splitCheck` decided by the
kernel. The command first reduces `Kernel.splitCheck P fn` in the kernel (`Lean.Kernel.isDefEq`
with `true`); when it is not `true` the command fails with its own error and adds nothing, so a
refused kernel leaves no theorem proved by `sorryAx` behind. -/
syntax (name := mojoSplit) "mojo_split " ident " := " term:max term:max : command

open Lean Elab Command in
elab_rules : command
  | `(mojo_split $n := $P $fn) => do
    let thm ← `(
    /-- **A kernel safe at every launch of its footprint's test, from `Kernel.SplitRest`**:
    `Kernel.safe_of_split` with `Kernel.splitCheck` decided by the kernel (`mojo_split`); one
    kernel, every launch, arguments and memory of its footprint. -/
    theorem $n {Fo : Kernel.Foot} {La : Launch} {args : List Val} {m : Mem}
        {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
        (h : Kernel.footLoopOf $P $fn (Kernel.loopFlag $P $fn) 40 = some Fo)
        (hLa : Fo.launch La = true) (hP : Fo.Pre $fn ($P).layout args m)
        (hI : Kernel.intArgsOk $fn args = true) (hf : ($fn).check ($P).module = .ok ())
        (hg : ∀ g ∈ ($P).module.globals.toList,
          g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
        (hR : Kernel.SplitRest $P $fn Fo La args m)
        (hsh : sharedFits ($P).layout ($P).module.globals.toList La.dynShared = true) :
        Kernel.Safe $P $fn La args m adm (fun m => some m.blocks) :=
      Kernel.safe_of_split (by decide +kernel) h hLa hP (Kernel.intArgsOk_sound hI) hf hg hR
        (hsh := hsh))
    Kernel.splitCmd "mojo_split" "Kernel.splitCheck" n (← `(Kernel.splitCheck $P $fn)) thm

end MojoProof.Sym
