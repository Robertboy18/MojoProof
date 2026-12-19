import MojoProof.Kernels.FootDec

/-!
# Sound from a footprint's step and a value step

The footprint route (`mojo_foot`, MojoProof/Kernels/FootCmd.lean) proves `Kernel.Safe` at every
launch of a footprint's launch test: `Kernel.Sound` at `fun _ => True`, which says nothing of the
values stored. This module adds the values, for every program, as one more premise on each
thread's step, and keeps the footprint's decided safety as it is.

* `MojoProof.Sym.Kernel.sound_of_tree`: `Kernel.safe_of_tree` at any relation `R` of the final
  blocks, for every flag, program, kernel, launch, arguments, memory, admission and list of
  paths that the entry check and the tree check (`Kernel.treeOk`) accept: an invariant along
  which each thread meets its paths' guards and the effects of each path it walks to `ret` leave
  the next invariant, and on whose final memories the trace is race-free, keeps its promises and
  the blocks meet `R` (`Kernel.TreeInv`), gives `Kernel.Sound` for `R`.
* `MojoProof.Sym.Kernel.Foot.StepV`: the value part of a thread's step at a start, for an output
  block `o`, cells `cell` of `w` bytes and bytes `bs`: on each memory that keeps the start's
  blocks (`Kernel.Foot.Keeps`), has the footprint's accesses (`Kernel.Foot.Accs`) and meets `Elem`
  after `k` threads, each run of the last block's effects of a path the thread walks to `ret`
  whose trace has the footprint's accesses at `k + 1` ends in a memory of `Elem` after `k + 1`
  threads.
* `MojoProof.Sym.Kernel.Foot.sound_of_step`: `Kernel.Foot.safe_of_step` with `StepV` added, for
  every footprint, flag, program, kernel, launch, arguments and memory of `F.Pre`, admission,
  indices with each written element one thread's (`Kernel.Foot.Excl`), widths and paths:
  `Kernel.Sound` for `Elem.Out` (block `o` is the caller's with the bytes `bs i` of every thread
  put at their cells, every other block of the caller's memory unchanged), at the invariant
  `Kernel.Foot.Keeps` ∧ `Kernel.Foot.Accs` ∧ `Elem`.
* `MojoProof.Sym.Kernel.sound_of_foot_ok`: `Kernel.safe_of_foot_ok` with `StepV` added, at the
  indices and widths the footprint's own step uses (`Kernel.Foot.step_of_edges`): the form a
  `mojo_foot` theorem's footprint, its equation and its `covers` theorem give at every launch of
  the launch test and every arguments and memory of `F.Pre`.

Each of these covers every program; the only premise about the values is `StepV`, which is the
caller's. For a copy's `StepV`, bytes to values and back, for every layout and list of bytes:

* `MojoProof.Sem.ofLeBytes_data`: data bytes read as a number below `2 ^ (8 * length)` whose
  little-endian bytes are them again;
* `MojoProof.Sem.Layout.encode_decode_data`: data bytes of an integer or floating-point type of
  exactly their width decode and encode back to themselves.

MojoProofTest/FootSound.lean has the instances. Nothing here is trusted.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **An invariant along a path tree's threads**, the per-start premise of
`Kernel.sound_of_tree`: for flag `contract`, launch `L`, paths, relation `R` of the blocks and
a start's grid `g` and contexts `c`, an invariant `P` after `k` threads that holds of `g`'s
memory at `0`, along which each path of the list meets `PathGuard` at thread `k`'s entry
valuation and the last block's effects of each path the thread walks to `ret` succeed with a
memory of `P (k + 1)`, and on whose memories at the number of threads the trace is race-free
under the premises of `racy_iff`, keeps its `!invariant.load` promises and the blocks meet
`R`. -/
abbrev Kernel.TreeInv (contract : Bool) (L : Launch)
    (paths : List (List (Nat × List Cond × Summary))) (R : (Nat → Option Sem.Block) → Prop)
    (g : Grid) (c : Nat → Ctx) : Prop :=
  ∃ P : Nat → Mem → Prop, P 0 g.mem ∧
    (∀ k < g.threads.size, ∀ m' f, P k m' → (Grid.thread g k).frames = [f] →
      (∀ p ∈ paths, PathGuard contract (Valuation.entry (c k) 0 m' f) p) ∧
      (∀ l ds S q, (l, ds, S) :: q ∈ paths →
        WalkWith contract (Valuation.entry (c k) 0 m' f) ((l, ds, S) :: q) →
        ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.exit = .ret →
        ∃ me, SEff.run ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).1
          (vals ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).1
            ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.nodes)
          ((Valuation.entry (c k) 0 m' f).lastWith contract l S q).2.2.effs = .ok me ∧
          P (k + 1) me)) ∧
    (∀ m', P g.threads.size m' →
      ((∀ a, Event.access a ∈ m'.trace → a.who.thread < volume L.grid * volume L.block ∧
          a.who.cta = a.who.thread / volume L.block) → Trace.Shaped m'.trace.reverse →
        MojoProof.Core.racy sig (m'.trace.map (Event.toCore L)).reverse = false) ∧
      MojoProof.Core.kept sig (m'.trace.map (Event.toCore L)).reverse = true ∧
      R m'.blocks)

/-- **A kernel is sound from its path tree's guards**, `Kernel.safe_of_tree` at a relation:
for every flag, program, kernel, launch `L`, arguments, memory `m` whose pointer bytes are known,
admission `adm`, relation `R` of the blocks and list of paths that the entry check (`hc`) and the
tree check (`ht`, `Kernel.treeOk`) accept, from the start at every admitted choice (`hs`) and an
invariant along the threads at every admitted start (`H`, `Kernel.TreeInv`: each path of the
list meets `PathGuard` at thread `k`'s entry valuation, the last block's effects of each path it
walks to `ret` leave the invariant at `k + 1`, and on its memories at the number of threads the
trace is race-free, keeps its promises and the blocks meet `R`): the kernel is `Kernel.Sound` for
the observation of the blocks and `R` (`Kernel.sound_of_paths` at each thread's path from
`RetWith.of_treeOk`). -/
theorem Kernel.sound_of_tree {contract : Bool} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {R : (Nat → Option Sem.Block) → Prop} {paths : List (List (Nat × List Cond × Summary))}
    (hc : coversEntryWith contract prog fn paths = true) (ht : Kernel.treeOk paths = true)
    (hm : m.BytesIn m.Known)
    (hs : ∀ ch ω, adm ch ω → ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    (H : ∀ ch ω g c, adm ch ω → Grid.start prog fn L args m ch ω = .ok (g, c) →
      Kernel.TreeInv contract L paths R g c)
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks) R :=
  Kernel.sound_of_paths hc hm hs (fun _ _ h => congrArg some h)
    (fun ch ω g c ha hst => by
      obtain ⟨P, h0, hk, hb⟩ := H ch ω g c ha hst
      exact ⟨P, h0, fun k hk' m' f hP hf => RetWith.of_treeOk ht (hk k hk' m' f hP hf).1
          (hk k hk' m' f hP hf).2,
        fun m' hP => ⟨(hb m' hP).1, (hb m' hP).2.1, _, rfl, (hb m' hP).2.2⟩⟩) hfn

/-- **A footprint's value step of one thread at a start**: for footprint `F`, kernel `fn`,
arguments `args`, indices `ix`, widths `wd`, flag `contract`, paths, grid `g` and contexts `c` (a
start's), output block `o`, cells `cell` of `w` bytes and bytes `bs`: for each thread `k` of `g`
with frame `f` and each memory `M` that keeps the start's blocks for `F` at the threads from `k`
on (`Kernel.Foot.Keeps`), whose trace has `F`'s accesses at `k` (`Kernel.Foot.Accs`) and that
meets `Elem` from `g`'s memory after `k` threads, every run (to `me`) of the last block's
effects of a path of `paths` that the thread walks to `ret` from its entry valuation, whose
trace has `F`'s accesses at `k + 1` (as `Kernel.Foot.Step` proves of it), ends in a memory of
`Elem` after `k + 1` threads: block `o` with thread `k`'s bytes `bs k` put at `cell k` (nothing
at `bs k = none`), every other block unchanged, every access owned. It takes the runs
`Kernel.Foot.Step` proves to exist and says only what they store. -/
def Kernel.Foot.StepV (F : Kernel.Foot) (fn : Func) (args : List Val)
    (ix : Kernel.FootBuf → Nat → Nat → Prop) (wd : Kernel.FootBuf → Nat) (contract : Bool)
    (paths : List (List (Nat × List Cond × Summary))) (g : Grid) (c : Nat → Ctx) (o w : Nat)
    (cell : Nat → Nat) (bs : Nat → Option (List MemByte)) : Prop :=
  ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (k ≤ ·) M →
    Kernel.Foot.Accs F fn args ix wd k M.trace → Elem g.mem o w cell bs k M →
    (Grid.thread g k).frames = [f] → ∀ l ds S q, (l, ds, S) :: q ∈ paths →
    WalkWith contract (Valuation.entry (c k) 0 M f) ((l, ds, S) :: q) →
    ((Valuation.entry (c k) 0 M f).lastWith contract l S q).2.2.exit = .ret →
    ∀ me, SEff.run ((Valuation.entry (c k) 0 M f).lastWith contract l S q).1
      (vals ((Valuation.entry (c k) 0 M f).lastWith contract l S q).1
        ((Valuation.entry (c k) 0 M f).lastWith contract l S q).2.2.nodes)
      ((Valuation.entry (c k) 0 M f).lastWith contract l S q).2.2.effs = .ok me →
    Kernel.Foot.Accs F fn args ix wd (k + 1) me.trace → Elem g.mem o w cell bs (k + 1) me

/-- **A loop-free kernel is sound from its footprint's step and value step**, for every
footprint `F`, flag, program, kernel `fn`, launch `L`, layout, arguments and memory `m` of
`F.Pre`, admission, indices `ix` with each element of a written buffer one thread's at most
(`Kernel.Foot.Excl`), widths, list of paths that the entry check, the tree check and `noAlloca`
accept, output block `o`, cells `cell` of `w` bytes and bytes `bs`: from the start at every
admitted choice (`hs`), `F`'s step (`hstep`, `Kernel.Foot.Step`) and value step (`hV`,
`Kernel.Foot.StepV`) at each such start, the kernel is `Kernel.Sound` for the observation of
the blocks and `Elem.Out`: block `o` (if `m` has it) is `m`'s with the bytes `bs i` of the
`volume L.grid * volume L.block` threads put in turn at their cells, every other block of `m`
unchanged. `Kernel.sound_of_tree` at the invariant `Kernel.Foot.Keeps` at the threads still to
run, `Kernel.Foot.Accs` at those run (as `Kernel.Foot.H_of_step`) and `Elem`. -/
theorem Kernel.Foot.sound_of_step {F : Kernel.Foot} {contract : Bool} {prog : Program}
    {fn : Func} {L : Launch} {lay : Layout} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} {ix : Kernel.FootBuf → Nat → Nat → Prop}
    {wd : Kernel.FootBuf → Nat} {paths : List (List (Nat × List Cond × Summary))}
    {o w : Nat} {cell : Nat → Nat} {bs : Nat → Option (List MemByte)}
    (hc : coversEntryWith contract prog fn paths = true) (ht : Kernel.treeOk paths = true)
    (hn : noAlloca paths = true) (hP : F.Pre fn lay args m)
    (hs : ∀ ch ω, adm ch ω → ∃ g c, Grid.start prog fn L args m ch ω = .ok (g, c))
    (hix : Kernel.Foot.Excl F ix)
    (hstep : ∀ ch ω g c, adm ch ω → Grid.start prog fn L args m ch ω = .ok (g, c) →
      Kernel.Foot.Step F fn args ix wd contract paths g c)
    (hV : ∀ ch ω g c, adm ch ω → Grid.start prog fn L args m ch ω = .ok (g, c) →
      Kernel.Foot.StepV F fn args ix wd contract paths g c o w cell bs)
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (Elem.Out m o cell bs (volume L.grid * volume L.block)) := by
  refine Kernel.sound_of_tree hc ht hP.closed.bytesIn hs (fun ch ω g c ha h => ?_) hfn
  have hB : ∀ e ∈ F.bufs, ∀ cb, Kernel.argBlock fn args e.param = some cb → ∀ x,
      g.mem.blocks cb = some x → x.readOnly = !e.writes :=
    fun e he cb hcb x hx => (Kernel.Foot.Pre.start_bufs hP h e he cb hcb x hx).2
  refine ⟨fun k M => Kernel.Foot.Keeps F fn args g.mem (k ≤ ·) M ∧
      Kernel.Foot.Accs F fn args ix wd k M.trace ∧ Elem g.mem o w cell bs k M,
    ⟨Kernel.Foot.Keeps.refl, by rw [Grid.start_trace h]; exact Kernel.Foot.Accs.nil,
      Elem.zero (Grid.start_trace h)⟩,
    fun k hk M f hM hf => ?_, fun M hM => ?_⟩
  · obtain ⟨hG, hE⟩ := hstep ch ω g c ha h k hk M f (hM.1.mono fun _ hj => Nat.le_of_eq hj.symm)
      hM.2.1 hf
    refine ⟨hG, fun l' ds S q hp hw hr => ?_⟩
    obtain ⟨hd, me, hr', hA⟩ := hE l' ds S q hp hw hr
    have hW : ¬ k + 1 ≤ (Valuation.entry (c k) 0 M f).ctx.who.thread := by
      show ¬ k + 1 ≤ (c k).who.thread
      rw [(Grid.start_ctx h k).2.1]
      exact Nat.not_succ_le_self k
    exact ⟨me, hr', Kernel.Foot.Keeps.path (T := (k + 1 ≤ ·)) hB hW (noAlloca_mem hn hp) hd
      (hM.1.mono fun _ hj => Nat.le_of_succ_le hj) hr', hA,
      hV ch ω g c ha h k hk M f hM.1 hM.2.1 hM.2.2 hf l' ds S q hp hw hr me hr' hA⟩
  · obtain ⟨hr, hk⟩ := Kernel.Foot.Accs.racy_kept hM.2.1 hix hP.apart
    refine ⟨hr, hk, fun x hx => ?_, fun b x hb hx => ?_⟩
    · rw [hM.2.2.cells, Grid.start_blocks h hx, (Grid.start_args h hfn).1]
      rfl
    · rw [hM.2.2.rest b hb, Grid.start_blocks h hx]

/-- **A kernel sound at every launch of its footprint's launch test, from its value step**, for
every footprint: `Kernel.safe_of_foot_ok`'s premises (the footprint `hF` of the paths, the entry
check `hc`, the program's test `hp`, `Kernel.progOk`, decided by evaluation, the launch test
`hL`, the caller's side `hP`, and the auto-params `hfn` and `hsh`) and the value step `hV`
(`Kernel.Foot.StepV`) at the indices and widths of the footprint's own step
(`Kernel.Foot.step_of_edges`: the thread's cell `Kernel.cellOf` and its partner, the buffers'
widths `Kernel.FootBuf.width`), for an output block `o`, cells `cell` of `w` bytes and bytes
`bs`: the kernel is `Kernel.Sound` at `L` for the observation of the blocks and `Elem.Out`.
`Kernel.Foot.sound_of_step` at `Kernel.safe_of_edges`'s start, indices and step, with the guards
of `Kernel.safe_of_edges_ro` and the tests of `Kernel.safe_of_edges_ok`. It covers every program;
the values are `hV`'s alone. -/
theorem Kernel.sound_of_foot_ok {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))} {o w : Nat} {cell : Nat → Nat}
    {bs : Nat → Option (List MemByte)}
    (hF : Kernel.footOf prog fn paths = some F)
    (hc : coversEntryWith false prog fn paths = true) (hp : Kernel.progOk prog fn paths F = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hV : ∀ ch ω g c, adm ch ω → Grid.start prog fn L args m ch ω = .ok (g, c) →
      Kernel.Foot.StepV F fn args
        (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args))
        Kernel.FootBuf.width false paths g c o w cell bs)
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (Elem.Out m o cell bs (volume L.grid * volume L.block)) := by
  have hF' : Kernel.footOf prog fn (paths.map (Kernel.edges fn)) = some F := by
    rw [Kernel.edges_of_foot hF]; exact hF
  have he := Kernel.edgesOk_of_foot hF
  unfold Kernel.progOk at hp
  simp only [Bool.and_eq_true] at hp
  obtain ⟨⟨⟨⟨ht, hn⟩, hr⟩, hf⟩, hg⟩ := hp
  have hg' : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef) := by
    intro g hg'
    have h' := List.all_eq_true.1 hg g hg'
    simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, Option.isNone_iff_eq_none,
      Bool.not_eq_true'] at h'
    refine ⟨h'.1, h'.2.imp id fun h2 => ?_⟩
    split at h2
    · assumption
    · cases h2
  have hr' : ((paths.map (Kernel.edges fn)).all fun p =>
      p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) = true := by
    rw [List.all_map]
    refine (congrArg paths.all (funext fun p => ?_)).trans hr
    simp only [Function.comp_apply, Kernel.edges_getLast?]; rfl
  have hG : ∀ ch ω g c, Grid.start prog fn L args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (· = k) M →
        (Grid.thread g k).frames = [f] →
        ∀ p ∈ paths, PathGuard false (Valuation.entry (c k) 0 M f) p :=
    fun ch ω g c h k hk M f hM hf p hp =>
      Kernel.guard_edges (Kernel.start_entry h hk hf M 0 hfn).2.2.1 (List.all_eq_true.1 he p hp)
        (Kernel.Foot.guard_of_foot hF' ((Kernel.noAlloca_edges fn paths).trans hn) hr' hL hP hfn
          ch ω g c h k hk M f hM hf 0 _ (List.mem_map_of_mem hp))
  exact Kernel.Foot.sound_of_step (contract := false) hc ht hn hP
    (fun ch ω _ => Kernel.Foot.Pre.start hF' hL hP (isOk_unit hf) hg' ch ω hfn hsh)
    (Kernel.Foot.Excl.of_pair (x := fun e => e.xor.map (Kernel.wordArg args)) fun _ _ _ =>
      Kernel.cellOf_injective fun _ hC => (Kernel.Foot.launch_stride hF' hL hC).1)
    (fun ch ω _ _ _ hst => Kernel.Foot.step_of_edges hF' hc hn he hL hP hst (hG ch ω _ _ hst)
      (fun _ _ => rfl) hfn) hV hfn

end MojoProof.Sym

namespace MojoProof.Sem

open MojoProof.LLVM

/-- **Data bytes read back and written again**: for every list `bs` of data bytes (each a
`.byte`), `ofLeBytes` reads a number `x` below `2 ^ (8 * bs.length)` whose `bs.length`
little-endian bytes are `bs` again (the converse of `ofLeBytes_leBytes`). -/
theorem ofLeBytes_data : ∀ {bs : List MemByte}, (∀ c ∈ bs, ∃ b, c = .byte b) →
    ∃ x, ofLeBytes bs = some x ∧ x < 2 ^ (8 * bs.length) ∧ leBytes bs.length x = bs
  | [], _ => ⟨0, rfl, by simp, rfl⟩
  | c :: bs, h => by
    obtain ⟨b, rfl⟩ := h c List.mem_cons_self
    obtain ⟨x, hx, hlt, hle⟩ := ofLeBytes_data fun c hc => h c (List.mem_cons_of_mem _ hc)
    have hb := b.isLt
    have h8 : (2 : Nat) ^ 8 = 256 := rfl
    refine ⟨b.toNat + 256 * x, by simp [ofLeBytes, hx], ?_, ?_⟩
    · rw [List.length_cons, show 8 * (bs.length + 1) = 8 + 8 * bs.length by omega, Nat.pow_add,
        h8]
      rw [h8] at hb
      omega
    · rw [List.length_cons, leBytes_succ, Nat.shiftRight_eq_div_pow, h8,
        show (b.toNat + 256 * x) / 256 = x by omega, hle]
      congr 1
      congr 1
      apply BitVec.eq_of_toNat_eq
      rw [BitVec.toNat_ofNat, h8]
      rw [h8] at hb
      omega

/-- **A data scalar's bytes decode and encode back to themselves**: for every layout, type `t` an
integer or floating-point type of exactly `8 * bs.length` bits, and list `bs` of data bytes,
decoding `bs` at `t` and encoding the value at `t` gives `bs` (`ofLeBytes_data`). A copy of a
buffer's data element through a register therefore stores the bytes it loaded. -/
theorem Layout.encode_decode_data {l : Layout} {t : Ty} {bs : List MemByte}
    (ht : (∃ w, t = .int w ∧ 8 * bs.length = w) ∨ ∃ f : FloatTy, t = .fp f ∧
      8 * bs.length = f.fmt.bitWidth)
    (hd : ∀ c ∈ bs, ∃ b, c = .byte b) :
    (l.decode t bs).bind (l.encode t) = some bs := by
  obtain ⟨x, hx, hlt, hle⟩ := ofLeBytes_data hd
  have hp : MemByte.poison ∉ bs := fun h => by obtain ⟨_, h⟩ := hd _ h; cases h
  have hu : MemByte.undef ∉ bs := fun h => by obtain ⟨_, h⟩ := hd _ h; cases h
  have hs : ∀ w, 8 * bs.length = w → scalarOf w bs = some (.bits w (BitVec.ofNat w x)) := by
    intro w hw
    subst hw
    simp [scalarOf, hp, hu, hx, hlt]
  rcases ht with ⟨w, rfl, hw⟩ | ⟨f, rfl, hw⟩
  · simp only [Layout.decode, hs w hw, Option.bind_some, Layout.encode, ite_true]
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (hw ▸ hlt), show (w + 7) / 8 = bs.length by omega,
      hle]
  · simp only [Layout.decode, hs _ hw, Option.bind_some, Layout.encode, ite_true]
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (hw ▸ hlt),
      show f.fmt.bitWidth / 8 = bs.length by omega, hle]

end MojoProof.Sem
