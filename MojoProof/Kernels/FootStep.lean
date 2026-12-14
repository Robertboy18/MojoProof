import MojoProof.Kernels.FootEdge
import MojoProof.Kernels.FootReach

/-!
# A footprint's step from its summaries, and its kernels safe at every launch

`Kernel.Foot.Step` from `Kernel.footOf`'s acceptance, the entry check and `Kernel.Foot.Pre`, for
every footprint, at the guards of its paths, and `Kernel.Foot.safe_of_step` at it
(docs/proofs/safe.md, "The theorem over a launch family (plan)").

* `Sym.summarizeAt_mem_effs`, `Sym.coversAt_mem_effs`, `Sym.coversPathAt_mem_effs` and
  `Sym.coversEntryWith_mem_effs`: the summarizer records that a block's effects run
  (`Cond.mem`) among its obligations, so each block of a path the entry check accepts has it
  among its conditions.
* `Sym.WalkWith.run_last`: on a walk of such a path, the last block's effects run.
* `Sym.Kernel.Foot.step_of_foot`: the step, at every footprint `footOf` gives, from the guards
  of its paths (`PathGuard`: the recorded conditions hold in the blocks a run reaches), the one
  premise left to its caller.
* `Sym.Kernel.safe_of_foot`: `Kernel.Safe` at every launch of the footprint's launch test and
  every arguments and memory of `Kernel.Foot.Pre`, from the guards and the module's premises
  (the kernel's check, the globals' kinds, `hfn`, and `hsh`: each block of the shared memory
  individually placeable, `sharedFits`).
* `Sym.Kernel.Foot.step_of_edges` and `Sym.Kernel.safe_of_edges`: the same at the footprint of
  the paths read on their edges (`Kernel.edges`, MojoProof/Kernels/FootEdge.lean) when the edges
  pass their test (`Kernel.edgesOk`), with the guards and the other premises on the paths
  themselves; `Kernel.Foot.step_of_foot` and `Kernel.safe_of_foot` are their corollaries, since
  a footprint's paths are their own edges (`Sym.Kernel.edges_of_foot`,
  `Sym.Kernel.edgesOk_of_foot`).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The summarizer records that a block's effects run**: for every flag `alloca` and
`contract`, program, function, block, position, exit function and summary `S` that
`summarizeAt` gives, `Cond.mem S.effs` is one of `S`'s obligations. -/
theorem summarizeAt_mem_effs {alloca : Bool} {P : Program} {fn : Func} {lbl p0 : Nat}
    {ex : SState → Term → Option (Exit × List Cond)} {contract : Bool} {S : Summary}
    (h : summarizeAt alloca P fn lbl p0 ex contract = some S) : Cond.mem S.effs ∈ S.obls := by
  unfold summarizeAt at h
  split at h
  · split at h
    · split at h
      · cases h
        exact List.mem_append_right _ List.mem_cons_self
      · cases h
    · cases h
  · cases h

/-- **A block the block checker accepts has its effects' run among its conditions**: for every
flag `alloca` and `contract`, program, function, block, position, exit function, conditions `ds`
and summary `S` that `coversAt` accepts, `Cond.mem S.effs` is in `ds` (`summarizeAt_mem_effs`,
the summary's obligations the first conditions of `ds`). -/
theorem coversAt_mem_effs {alloca : Bool} {P : Program} {fn : Func} {lbl p0 : Nat}
    {ex : SState → Term → Option (Exit × List Cond)} {ds : List Cond} {S : Summary}
    {contract : Bool} (hc : coversAt alloca P fn lbl p0 ex ds S contract = true) :
    Cond.mem S.effs ∈ ds := by
  have hS := coversAt_summary hc
  unfold coversAt at hc
  rw [hS] at hc
  simp only [decide_true, Bool.true_and] at hc
  exact (List.isPrefixOf_iff_prefix.1 hc).subset (summarizeAt_mem_effs hS)

/-- **Each block of a path the path checker accepts has its effects' run among its
conditions**: for every flag `alloca` and `contract`, program, function, position and path the
path checker accepts from it (`coversPathAt`), each block `(l, ds, S)` of the path has
`Cond.mem S.effs` in `ds`. -/
theorem coversPathAt_mem_effs {alloca contract : Bool} {P : Program} {fn : Func} :
    ∀ {p0 : Nat} {ps : List (Nat × List Cond × Summary)},
      coversPathAt alloca contract P fn p0 ps = true → ∀ b ∈ ps, Cond.mem b.2.2.effs ∈ b.2.1
  | _, [], _, b, hb => absurd hb List.not_mem_nil
  | _, [(l, ds, S)], h, b, hb => by
    rw [List.mem_singleton.1 hb]
    exact coversAt_mem_effs h
  | _, (l, ds, S) :: (l', ds', S') :: ps, h, b, hb => by
    rw [coversPathAt, Bool.and_eq_true, Bool.or_eq_true] at h
    rcases List.mem_cons.1 hb with rfl | hb
    · rcases h.1 with h1 | h1
      · exact coversAt_mem_effs h1
      · exact coversAt_mem_effs h1
    · exact coversPathAt_mem_effs h.2 b hb

/-- **Each block of each path the entry check accepts has its effects' run among its
conditions**: for every flag `contract`, program, function and list `paths` of paths that
`coversEntryWith contract` accepts, each block `(l, ds, S)` of each path has `Cond.mem S.effs` in
`ds` (`coversPathAt_mem_effs`). -/
theorem coversEntryWith_mem_effs {contract : Bool} {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))}
    (hc : coversEntryWith contract P fn paths = true) :
    ∀ p ∈ paths, ∀ b ∈ p, Cond.mem b.2.2.effs ∈ b.2.1 := by
  intro p hp
  unfold coversEntryWith coversEntryAt at hc
  have h := List.all_eq_true.1 hc p hp
  rw [Bool.and_eq_true] at h
  exact coversPathAt_mem_effs h.2

/-- **A walk runs its last block's effects**: for every flag `contract`, valuation `V` and path
`(l, ds, S) :: q` each of whose blocks has its effects' run among its conditions
(`coversEntryWith_mem_effs`), if `V` walks the path (`WalkWith`), the last block's effects run
at its entry valuation (`Valuation.lastWith`): the walk holds the last block's conditions there.
-/
theorem WalkWith.run_last {contract : Bool} :
    ∀ {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
      {q : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: q, Cond.mem b.2.2.effs ∈ b.2.1) →
      WalkWith contract V ((l, ds, S) :: q) →
      ∃ me, SEff.run (V.lastWith contract l S q).1
        (vals (V.lastWith contract l S q).1 (V.lastWith contract l S q).2.2.nodes)
        (V.lastWith contract l S q).2.2.effs = .ok me
  | _, _, _, _, [], hm, hw => hw _ (hm _ List.mem_cons_self)
  | V, l, _, S, (_, _, _) :: _, hm, hw =>
    WalkWith.run_last (V := V.intoWith contract l S)
      (fun b hb => hm b (List.mem_cons_of_mem _ hb)) hw.2.2

/-- **A footprint's paths are their own edges**, for every program `P`, kernel `fn`, list of
paths and footprint that `Kernel.footOf P fn paths` gives: no block of a path but the last exits
with `phi`s (`Kernel.footOf_phi`), so `Kernel.edges fn` keeps each path
(`Kernel.edges_dropLast`). -/
theorem Kernel.edges_of_foot {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) : paths.map (Kernel.edges fn) = paths :=
  (List.map_congr_left fun _ hp => Kernel.edges_dropLast fn (Kernel.footOf_phi hF hp)).trans
    (List.map_id paths)

/-- **A footprint's paths pass the edges' test**, for every program `P`, kernel `fn`, list of
paths and footprint that `Kernel.footOf P fn paths` gives (`Kernel.footOf_phi`,
`Kernel.edgesOk_dropLast`). -/
theorem Kernel.edgesOk_of_foot {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) : paths.all (Kernel.edgesOk fn) = true :=
  List.all_eq_true.2 fun _ hp => Kernel.edgesOk_dropLast fn (Kernel.footOf_phi hF hp)

/-- **Paths read on their edges have no `alloca` iff the paths have none**, for every kernel and
list of paths: `Kernel.edges` keeps each block's effects (`Kernel.edges_all_effs`). -/
theorem Kernel.noAlloca_edges (fn : Func) (paths : List (List (Nat × List Cond × Summary))) :
    noAlloca (paths.map (Kernel.edges fn)) = noAlloca paths := by
  unfold noAlloca
  rw [List.all_map]
  exact congrArg paths.all
    (funext fun p => Kernel.edges_all_effs fn (fun e => !SEff.allocates e) p)

/-- **A footprint's step from its paths' edges and guards**, for every footprint: for every
program `P`, kernel `fn` that is its entry of its name, list of paths that the entry check
accepts (`coversEntryWith`, contract off) without `alloca`'s (`noAlloca`) and whose edges pass
their test (`he`, `Kernel.edgesOk`: each entry of a `phi` on an edge the operand of a `Cond.ok`
among the block's conditions), footprint `F` that `Kernel.footOf` gives of the paths read on
their edges (`Kernel.edges`), launch `L` of `F`'s launch test, arguments and memory of `F.Pre`,
start `(g, c)` and widths `wd` that agree with `Kernel.FootBuf.width` on `F`'s buffers, if every
thread `k` of `g` with frame `f` meets `PathGuard` along each path at its entry valuation on
each memory that keeps `g`'s blocks for `F` at `k` (`hG`), the paths step at `F`
(`Kernel.Foot.Step`) at the thread's elements `Kernel.pairIx` of its cell and each buffer's
partner's argument: a walk along a path is one along its edges with the same last block and
entry valuations (`Kernel.walk_edges`, `Kernel.lastWith_edges`), at which the footprint's
accesses hold (`Kernel.Foot.walk_keepsData`, `Kernel.Foot.Accs.of_foot`), and the last block's
effects run (`WalkWith.run_last`). The premise left to the caller is `hG`, the guards of the
paths themselves. -/
theorem Kernel.Foot.step_of_edges {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn (paths.map (Kernel.edges fn)) = some F)
    (hc : coversEntryWith false P fn paths = true) (hn : noAlloca paths = true)
    (he : paths.all (Kernel.edgesOk fn) = true)
    (hL : F.launch L = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c))
    (hG : ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (· = k) M →
      (Grid.thread g k).frames = [f] →
      ∀ p ∈ paths, PathGuard false (Valuation.entry (c k) 0 M f) p)
    {wd : Kernel.FootBuf → Nat} (hwd : ∀ e ∈ F.bufs, Kernel.FootBuf.width e = wd e)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    Kernel.Foot.Step F fn args
      (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args)) wd
      false paths g c := by
  intro k hk M f hM hT hf
  refine ⟨hG k hk M f hM hf, fun l ds S q hp hw hr => ?_⟩
  have hV : (Valuation.entry (c k) 0 M f).fn = fn := (Kernel.start_entry h hk hf M 0 hfn).2.2.1
  have hpe := List.all_eq_true.1 he _ hp
  have hp' : (l, ds, Kernel.edgeAt fn l S q) :: Kernel.edges fn q ∈
      paths.map (Kernel.edges fn) := List.mem_map_of_mem hp
  have hn' : noAlloca (paths.map (Kernel.edges fn)) = true :=
    (Kernel.noAlloca_edges fn paths).trans hn
  have hw' := Kernel.walk_edges hV hpe hw
  obtain ⟨hlast, hpre⟩ := Kernel.lastWith_edges hV hpe hw
  obtain ⟨me, hme⟩ := WalkWith.run_last (coversEntryWith_mem_effs hc _ hp) hw
  rw [← hlast] at hr hme
  refine ⟨fun qs hqs => ?_, me, ?_⟩
  · obtain ⟨qs', hqs', h1, h2, h3⟩ := hpre qs hqs
    have hkd := Kernel.Foot.walk_keepsData hF hL hn' hP h hk hf hM 0 hp' (List.prefix_refl _)
      (Kernel.footOf_phi_ret hF hp' hr) (WalkWith.dests hw') hfn qs' hqs'
    unfold Kernel.Foot.KeepsData at hkd ⊢
    rw [← h1, ← h2, ← h3]
    exact hkd
  · rw [← hlast]
    exact ⟨hme, Kernel.Foot.Accs.of_foot hF hL hn' hP h hk hf hM 0 hp' hw' hr hwd hT hme hfn⟩

/-- **A footprint's step from its summaries and its paths' guards**, for every footprint: for
every program `P`, kernel `fn` that is its entry of its name, list of paths that the entry check
accepts (`coversEntryWith`, contract off) without `alloca`'s (`noAlloca`), footprint `F` that
`Kernel.footOf P fn paths` gives, launch `L` of `F`'s launch test, arguments and memory of
`F.Pre`, start `(g, c)` and widths `wd` that agree with `Kernel.FootBuf.width` on `F`'s buffers,
if every thread `k` of `g` with frame `f` meets `PathGuard` along each path at its entry
valuation on each memory that keeps `g`'s blocks for `F` at `k` (`hG`: each block's recorded
conditions hold at its entry valuation in the blocks a run reaches along the path, each
`Cond.ok` operand evaluating to some value, `undef` and `poison` among them, each `Cond.bool`
condition to a word, and each `Cond.mem` run of effects succeeding), the paths step at `F`
(`Kernel.Foot.Step`) at the thread's elements `Kernel.pairIx` of its cell (`Kernel.cellOf`) and
each buffer's partner's argument (`Kernel.wordArg`): the last block's effects of a walk run,
since the entry check puts their run among the block's conditions (`WalkWith.run_last`), and
they add `F`'s accesses (`Kernel.Foot.Accs.of_foot`): the writes and the reads of a written
buffer at those elements, the thread's cell of a buffer with no partner, and of a buffer with one
the cell and the partner cell above it (`Kernel.xorQ_cell`, `Kernel.xorCnt_cell`); a read of a
block no written buffer names at any offset. The premise left to the caller is `hG`, the guards;
the ones that carry the weight of the rest are `hF`, `hc`, `hP` and the walk. A corollary of
`Kernel.Foot.step_of_edges`: a footprint's paths are their own edges (`Kernel.edges_of_foot`,
`Kernel.edgesOk_of_foot`). -/
theorem Kernel.Foot.step_of_foot {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F)
    (hc : coversEntryWith false P fn paths = true) (hn : noAlloca paths = true)
    (hL : F.launch L = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c))
    (hG : ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (· = k) M →
      (Grid.thread g k).frames = [f] →
      ∀ p ∈ paths, PathGuard false (Valuation.entry (c k) 0 M f) p)
    {wd : Kernel.FootBuf → Nat} (hwd : ∀ e ∈ F.bufs, Kernel.FootBuf.width e = wd e)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    Kernel.Foot.Step F fn args
      (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args)) wd
      false paths g c :=
  Kernel.Foot.step_of_edges (by rw [Kernel.edges_of_foot hF]; exact hF) hc hn
    (Kernel.edgesOk_of_foot hF) hL hP h hG hwd hfn

-- `Kernel.Foot.step_of_foot`'s 81e79848 form, the thread's cell as its one element of each
-- written buffer, at a footprint whose written buffers have no partner (`hx0`;
-- `Kernel.Foot.Step.unpair`). Without `hx0` the old form is false since a store at a partner
-- cell: MojoProofTest/FootXor.lean's `swap` writes the cell and the partner cell above it.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F)
    (hc : coversEntryWith false P fn paths = true) (hn : noAlloca paths = true)
    (hL : F.launch L = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c))
    (hG : ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (· = k) M →
      (Grid.thread g k).frames = [f] →
      ∀ p ∈ paths, PathGuard false (Valuation.entry (c k) 0 M f) p)
    {wd : Kernel.FootBuf → Nat} (hwd : ∀ e ∈ F.bufs, Kernel.FootBuf.width e = wd e)
    (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hx0 : ∀ e ∈ F.bufs, e.writes = true → e.xor = none) :
    Kernel.Foot.Step F fn args (fun _ t j => j = Kernel.cellOf fn L t) wd false paths g c :=
  (Kernel.Foot.step_of_foot hF hc hn hL hP h hG hwd hfn).unpair fun e he hw => by
    simp [hx0 e he hw]

-- `Kernel.Foot.step_of_foot`'s 7059b5af form at a kernel without a literal stride
-- (`Kernel.fnStride fn = none`), where a thread's cell is its number (`Kernel.cellOf_none`), its
-- index `fun _ => id` read as the thread's one element (`j = t`), at a footprint whose written
-- buffers have no partner (`hx0`, as above). With a literal stride the old form is false:
-- MojoProofTest/FootFcrs.lean gives thread 128 the cell 256 at a stride of 256 and blocks of 128.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F)
    (hc : coversEntryWith false P fn paths = true) (hn : noAlloca paths = true)
    (hL : F.launch L = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c))
    (hG : ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (· = k) M →
      (Grid.thread g k).frames = [f] →
      ∀ p ∈ paths, PathGuard false (Valuation.entry (c k) 0 M f) p)
    {wd : Kernel.FootBuf → Nat} (hwd : ∀ e ∈ F.bufs, Kernel.FootBuf.width e = wd e)
    (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hst : Kernel.fnStride fn = none) (hx0 : ∀ e ∈ F.bufs, e.writes = true → e.xor = none) :
    Kernel.Foot.Step F fn args (fun _ t j => j = t) wd false paths g c := by
  have h' : Kernel.Foot.Step F fn args (fun _ t j => j = Kernel.cellOf fn L t) wd false paths g c :=
    (Kernel.Foot.step_of_foot hF hc hn hL hP h hG hwd hfn).unpair fun e he hw => by
      simp [hx0 e he hw]
  rwa [Kernel.cellOf_none L hst] at h'

/-- **A kernel safe at every launch of the footprint of its paths' edges, from its paths'
guards** (`Kernel.Safe`), for every footprint: `Kernel.safe_of_foot`'s statement with the
footprint `F` that `Kernel.footOf` gives of the paths read on their edges (`hF`,
`Kernel.edges`) and the edges' test (`he`, `Kernel.edgesOk`), every other premise the same and
on the paths themselves: for every program `prog`, kernel `fn` that is its entry of its name
(`hfn`) and passes its check (`hf`), module globals of the start's kinds (`hg`), list of paths
that the entry check (`coversEntryWith`, contract off) and the tree check (`Kernel.treeOk`) accept
without `alloca`'s (`noAlloca`), launch `L` of `F`'s launch test at which each block of the
shared memory is individually placeable (`hsh`), arguments and memory of `F.Pre` and admission
`adm`, for the observation of the blocks, if at every start each thread meets `PathGuard` along
each path at its entry valuation on each memory that keeps the start's blocks for `F` at it
(`hG`), at every admitted address choice and oracle the launch starts and its grid does not
fault, race, break an `!invariant.load` promise or deadlock, terminates, and observes one value
of the blocks for every schedule: `Kernel.Foot.safe_of_step` at the start
`Kernel.Foot.Pre.start`, the elements `Kernel.pairIx` (`Kernel.Foot.Excl.of_pair`) and the step
`Kernel.Foot.step_of_edges`. -/
theorem Kernel.safe_of_edges {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))}
    (hF : Kernel.footOf prog fn (paths.map (Kernel.edges fn)) = some F)
    (hc : coversEntryWith false prog fn paths = true) (ht : Kernel.treeOk paths = true)
    (hn : noAlloca paths = true) (he : paths.all (Kernel.edgesOk fn) = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hf : fn.check prog.module = .ok ())
    (hg : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hG : ∀ ch ω g c, Grid.start prog fn L args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (· = k) M →
        (Grid.thread g k).frames = [f] →
        ∀ p ∈ paths, PathGuard false (Valuation.entry (c k) 0 M f) p)
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) :=
  Kernel.Foot.safe_of_step (contract := false) hc ht hn hP
    (fun ch ω _ => Kernel.Foot.Pre.start hF hL hP hf hg ch ω hfn hsh)
    (Kernel.Foot.Excl.of_pair (x := fun e => e.xor.map (Kernel.wordArg args)) fun _ _ _ =>
      Kernel.cellOf_injective fun _ hC => (Kernel.Foot.launch_stride hF hL hC).1)
    (fun ch ω _ _ _ hst => Kernel.Foot.step_of_edges hF hc hn he hL hP hst (hG ch ω _ _ hst)
      (fun _ _ => rfl) hfn) hfn

/-- **A kernel safe at every launch of its footprint's launch test, from its paths' guards**
(`Kernel.Safe`), for every footprint: for every program `prog`, kernel `fn` that is its entry of
its name (`hfn`) and passes its check (`hf`), module globals of the start's kinds (space 3, no
initializer or `undef`; `hg`), list of paths that the entry check (`coversEntryWith`, contract
off) and the tree check (`pathTree`) accept without `alloca`'s (`noAlloca`), footprint `F` that
`Kernel.footOf prog fn paths` gives, launch `L` of `F`'s launch test at which each block of the
shared memory is individually placeable (`hsh`, `sharedFits`: the dynamic block and each `undef`
global's block, each tested on its own, not together, and no device capacity; `Grid.start`
refuses a launch at which one is not, and the launch test does not read `L.dynShared`),
arguments and memory of `F.Pre` and admission `adm`, for the observation of the blocks, if at
every start each thread meets `PathGuard` along each path at its entry valuation on each memory
that keeps the start's blocks for `F` at it (`hG`: the recorded conditions hold in the blocks a
run reaches, as in `Kernel.Foot.step_of_foot`), at every admitted address choice and oracle the
launch starts and its grid does not fault, race, break an `!invariant.load` promise or deadlock,
terminates, and observes one value of the blocks for every schedule: `Kernel.Foot.safe_of_step`
at the start `Kernel.Foot.Pre.start`, the thread's elements of each written buffer its cell
and, at a buffer with a partner, the cell's partner (`Kernel.pairIx`,
`Kernel.Foot.Excl.of_pair`: the cell `Kernel.cellOf` injective by `Kernel.cellOf_injective`
since the launch test puts the block at most the literal stride, `Kernel.Foot.launch_stride`) and
the step `Kernel.Foot.step_of_foot` at width `Kernel.FootBuf.width`. `hfn` and `hsh` are
auto-params (`rfl` at a concrete module and launch). Of the premises on the runs, `hG`, the
guards, is left to the caller; `hf`, `hg`, `hfn` and `hsh` are tests of the module and the
launch; the ones that carry the weight are `hF`, `hc`, `ht` and `hP`. A corollary of
`Kernel.safe_of_edges`: a footprint's paths are their own edges (`Kernel.edges_of_foot`,
`Kernel.edgesOk_of_foot`). -/
theorem Kernel.safe_of_foot {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))}
    (hF : Kernel.footOf prog fn paths = some F)
    (hc : coversEntryWith false prog fn paths = true) (ht : pathTree paths = true)
    (hn : noAlloca paths = true) (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hf : fn.check prog.module = .ok ())
    (hg : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hG : ∀ ch ω g c, Grid.start prog fn L args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (· = k) M →
        (Grid.thread g k).frames = [f] →
        ∀ p ∈ paths, PathGuard false (Valuation.entry (c k) 0 M f) p)
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_edges (by rw [Kernel.edges_of_foot hF]; exact hF) hc
    (Kernel.treeOk_of_tree ht) hn (Kernel.edgesOk_of_foot hF) hL hP hf hg hG hfn hsh

end MojoProof.Sym
