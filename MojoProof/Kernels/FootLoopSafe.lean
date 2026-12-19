import MojoProof.Kernels.FootLoopOf
import MojoProof.Kernels.FootInv
import MojoProof.Kernels.Safe

/-!
# A counted loop's kernel safe at every launch of its footprint's test

`Kernel.safe_of_foot_loop`: `Kernel.Safe` for a kernel whose footprint `Kernel.footLoopOf` reads
(MojoProof/Kernels/FootLoopOf.lean), for every program, kernel and launch of the footprint's
launch test (`Kernel.loopLaunch`: valid, the kernel's launch check, the cell test), every
arguments and memory of `Kernel.Foot.Pre`, and every admission, from one premise on each
thread's run (`hR`).

* `Kernel.extCell`, `Kernel.loopIx`, `Kernel.loopWd`: the elements of a buffer of extent
  `q * S * size` (`Kernel.Extent.mul`), thread `t`'s one element its cell `Kernel.cellXY L S t`,
  each `size` bytes.
* `Kernel.footLoopOf_excl`: at a launch of the footprint's test each element of its one written
  buffer is one thread's at most (`Kernel.Foot.Excl`, by `Kernel.cellXY_inj_at`); the round's
  buffers are read only (`Kernel.footLoopOf_some`).
* `Kernel.footLoopOf_start`: at such a launch, with arguments and memory of `Kernel.Foot.Pre`,
  the launch starts (`Sym.Grid.start_ok_at`, as `Kernel.Foot.Pre.start`, its launch check from
  `Kernel.loopLaunch`).
* `Kernel.safe_of_foot_loop`: `Kernel.sound_of_chainsAt` at the one chain `Kernel.loopOf` reads,
  then `Kernel.Safe.of_sound`, at the invariant of `Kernel.Foot.H_of_step` (the start's blocks
  kept for the threads to run, `Kernel.Foot.Keeps`, and the trace's accesses those of the
  footprint, `Kernel.Foot.Accs`), the final trace race-free and keeping its promises by
  `Kernel.Foot.Accs.racy_kept` at `Kernel.footLoopOf_excl`; `Kernel.safe_of_foot_paths`, the
  same with paths from the first block beside the chain (`coversEntryAt`), each thread's run along
  one of them (`RetWith`) or through the loop: a thread whose guard leaves the path into the loop
  takes such a path.

What is not proved here: the premise `hR`, that each thread's run from a memory of the invariant
goes through the loop to `ret` (`RetLsWith`) with a memory of the next. `Kernel.loopOf_retLs`
gives such a run from the rounds' premises and an invariant on the rounds; the accesses' places
are `Kernel.roundBufs_full` (the rounds' loads) and `Kernel.footLoopOf_store` (the path out's
store at the thread's cell). Neither the rounds' premises at every thread nor the memory each
round keeps is derived for all programs, so no kernel discharges `hR` yet. The paths beside the
chain are read by `Kernel.exitsOf` (MojoProof/Kernels/FootExit.lean), whose runs keep the
invariant from their walks (`Kernel.retWith_exits`); `off_safe_paths` (MojoProofTest/FootExit.lean)
is `Kernel.safe_of_foot_paths` at one kernel with those paths, its walks and loop obligations left
as premises.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The cell and element size of an extent `q * S * size`**: `some (S, size)` at
`Kernel.Extent.mul (.mul (.word q) (.const S)) (.const size)`, the extent of
`Kernel.footLoopOf`'s written buffer; `none` at every other extent. -/
def Kernel.extCell : Kernel.Extent → Option (Nat × Nat)
  | .mul (.mul (.word _) (.const S)) (.const size) => some (S, size)
  | _ => none

/-- **A thread's element of a counted loop's buffer**, at launch `L`: thread `t`'s element `j` of
buffer `e` is its cell `Kernel.cellXY L S t` at the row stride `S` of `e`'s extent
(`Kernel.extCell`), for a thread below the thread count; a buffer of another extent has no
element of any thread. -/
def Kernel.loopIx (L : Launch) (e : Kernel.FootBuf) (t j : Nat) : Prop :=
  t < volume L.grid * volume L.block ∧
    ∃ S size, Kernel.extCell e.extent = some (S, size) ∧ j = Kernel.cellXY L S t

/-- **The element width of a counted loop's buffer**: the element size of its extent
(`Kernel.extCell`), 0 at another extent. -/
def Kernel.loopWd (e : Kernel.FootBuf) : Nat :=
  ((Kernel.extCell e.extent).map (·.2)).getD 0

/-- **Each element of a counted loop's written buffer is one thread's at most**, for every
program `P`, kernel `fn`, fuel, footprint `Fo` that `Kernel.footLoopOf` gives and launch `L` of
its launch test: `Kernel.Foot.Excl` at `Kernel.loopIx L`. The one written buffer is the store's
(the round's buffers are read only, `Kernel.footLoopOf_some`), its extent has the row stride `S`
of the cell test, and distinct threads below the thread count have distinct cells at a launch of
that test (`Kernel.cellXY_inj_at`). -/
theorem Kernel.footLoopOf_excl {P : Program} {fn : Func} {c : Bool} {fuel : Nat} {Fo : Kernel.Foot}
    (h : Kernel.footLoopOf P fn c fuel = some Fo) {L : Launch} (hL : Fo.launch L = true) :
    Kernel.Foot.Excl Fo (Kernel.loopIx L) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, bs, _, _, _, _, _, _, i, S, w', size, q, wq,
    _, _, _, _, _, _, _, _, _, _, hbs, rfl⟩ := Kernel.footLoopOf_some h
  intro e he hw t t' j h₁ h₂
  rcases List.mem_cons.1 he with rfl | he
  · simp only [Kernel.loopLaunch, Bool.and_eq_true] at hL
    obtain ⟨⟨hv, -⟩, hc⟩ := hL
    have h2 : Kernel.twoDAt S L = true := by
      simp only [Kernel.cellTest, Bool.and_eq_true] at hc
      exact hc.1
    obtain ⟨ht, S₁, s₁, hx₁, rfl⟩ := h₁
    obtain ⟨ht', S₂, s₂, hx₂, he₂⟩ := h₂
    simp only [Kernel.extCell, Option.some.injEq, Prod.mk.injEq] at hx₁ hx₂
    obtain ⟨rfl, -⟩ := hx₁
    obtain ⟨rfl, -⟩ := hx₂
    have := Kernel.cellXY_inj_at (Launch.Valid.of_valid hv) h2
      (a₁ := ⟨t, ht⟩) (a₂ := ⟨t', ht'⟩) he₂
    exact congrArg Subtype.val this
  · rw [(hbs e he).2] at hw
    cases hw

/-- **The launch starts at a counted loop's footprint**, for every program `P`, kernel `fn`,
fuel, footprint `Fo` that `Kernel.footLoopOf` gives, launch `L` of its launch test, arguments
`args`, memory `m` of its caller's side (`Kernel.Foot.Pre`), address choice `ch` and oracle:
`Grid.start` returns a grid and contexts if `fn` passes its check against the module (`hf`), the
module's globals are of the start's kinds (`hg`), `fn` is the module's entry of its name (`hfn`)
and each block of the shared memory is individually placeable (`hsh`). `Sym.Grid.start_ok_at`
as in `Kernel.Foot.Pre.start`, the launch check from `Kernel.loopLaunch`. -/
theorem Kernel.footLoopOf_start {P : Program} {fn : Func} {c : Bool} {fuel : Nat} {Fo : Kernel.Foot}
    (h : Kernel.footLoopOf P fn c fuel = some Fo) {L : Launch} (hL : Fo.launch L = true)
    {args : List Val} {m : Mem} (hP : Fo.Pre fn P.layout args m) (hf : fn.check P.module = .ok ())
    (hg : ∀ g ∈ P.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (ch : Nat → Nat) (oracle : Nat → Nat → Nat) (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits P.layout P.module.globals.toList L.dynShared = true := by rfl) :
    ∃ g c, Sem.Grid.start P fn L args m ch oracle = .ok (g, c) := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, S, w', _, _, _,
    _, _, _, _, _, _, _, _, _, _, _, rfl⟩ := Kernel.footLoopOf_some h
  have hk : fn.checkLaunch P.module L.block args.length = .ok () := by
    rw [hP.arity]
    have h' : (fn.checkLaunch P.module L.block fn.params.length).toBool = true := by
      simp only [Kernel.loopLaunch, Bool.and_eq_true] at hL
      exact hL.1.2
    revert h'
    cases fn.checkLaunch P.module L.block fn.params.length with
    | ok u => intro _; rfl
    | error _ => intro h; cases h
  exact Sym.Grid.start_ok_at (R := m.KeepsBlocks) ch oracle hf hk hP.closed hg
    (fun h hk => Mem.KeepsBlocks.allocNext h hk) (Mem.KeepsBlocks.refl m)
    (fun p v hq t ht => by obtain ⟨bs, he, -⟩ := hP.byval p v hq t ht; simp [he])
    (fun p v hq hn m' hm' => ⟨v, hP.attrs p v hq hn m' hm'⟩) hP.placed hfn hsh hP.typed

/-- **A counted loop's kernel safe at every launch of its footprint's test, with paths beside the
loop**: `Kernel.safe_of_foot_loop` with paths `paths` from the first block that the path checker
accepts (`hc`, `coversEntryAt`, `alloca` off) beside the chain `C`, each thread running to `ret`
along one of them (`RetWith contract`) or through `C`'s loop (`RetLsWith contract`), with a memory
that keeps `Kernel.Foot.Keeps` at `(k + 1 ≤ ·)` and has `Kernel.Foot.Accs` at `k + 1` (`hR`). For
every program, kernel, flag, fuel, footprint, chain, paths, launch, arguments, memory and
admission of `Kernel.safe_of_foot_loop`: a thread whose guard leaves the path into the loop (one
out of the range of a row) takes such a path. `Kernel.sound_of_chainsAt` at the paths and the
chain, as `Kernel.safe_of_foot_loop`. -/
theorem Kernel.safe_of_foot_paths {P : Program} {fn : Func} {contract : Bool} {fuel : Nat}
    {Fo : Kernel.Foot} {C : LoopChain} {paths : List (List (Nat × List Cond × Summary))}
    {L : Launch} {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (h : Kernel.footLoopOf P fn contract fuel = some Fo)
    (hc : coversEntryAt false contract P fn paths = true)
    (hcL : coversChainsAt false contract P fn [C] = true) (hL : Fo.launch L = true)
    (hP : Fo.Pre fn P.layout args m) (hf : fn.check P.module = .ok ())
    (hg : ∀ g ∈ P.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : ∀ ch ω g c, Grid.start P fn L args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps Fo fn args g.mem (k ≤ ·) M →
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx L) Kernel.loopWd k M.trace →
        (Grid.thread g k).frames = [f] →
        (∃ ps ∈ paths, RetWith contract (Valuation.entry (c k) 0 M f)
          (fun me => Kernel.Foot.Keeps Fo fn args g.mem (k + 1 ≤ ·) me ∧
            Kernel.Foot.Accs Fo fn args (Kernel.loopIx L) Kernel.loopWd (k + 1) me.trace) ps) ∨
        RetLsWith contract (fun me => Kernel.Foot.Keeps Fo fn args g.mem (k + 1 ≤ ·) me ∧
            Kernel.Foot.Accs Fo fn args (Kernel.loopIx L) Kernel.loopWd (k + 1) me.trace)
          C.loops (Valuation.entry (c k) 0 M f) C.l C.ds C.S C.E)
    (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits P.layout P.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe P fn L args m adm (fun m => some m.blocks) := by
  have hix := Kernel.footLoopOf_excl h hL
  refine Kernel.Safe.of_sound (R := fun _ => True) <|
    Kernel.sound_of_chainsAt (alloca := false) (contract := contract) (paths := paths)
      (chains := [C]) hc hcL hP.closed.bytesIn
      (fun ch ω _ => Kernel.footLoopOf_start h hL hP hf hg ch ω hfn hsh)
      (fun _ _ h => congrArg some h) (fun ch ω g c _ hst => ?_) hfn
  refine ⟨fun k M => Kernel.Foot.Keeps Fo fn args g.mem (k ≤ ·) M ∧
      Kernel.Foot.Accs Fo fn args (Kernel.loopIx L) Kernel.loopWd k M.trace,
    ⟨Kernel.Foot.Keeps.refl, by rw [Grid.start_trace hst]; exact Kernel.Foot.Accs.nil⟩,
    fun k hk M f hM hf => (hR ch ω g c hst k hk M f hM.1 hM.2 hf).imp id
      fun hC => ⟨C, List.mem_singleton_self _, hC⟩,
    fun M hM => ⟨(Kernel.Foot.Accs.racy_kept hM.2 hix hP.apart).1,
      (Kernel.Foot.Accs.racy_kept hM.2 hix hP.apart).2, _, rfl, trivial⟩⟩

/-- **A counted loop's kernel safe at every launch of its footprint's test**, for every program `P`,
kernel `fn` that is its entry of its name (`hfn`) and passes its check (`hf`), module globals of the
start's kinds (`hg`), fuel, footprint `Fo` that `Kernel.footLoopOf` gives (`h`), flag `contract`
(`fmul contract` read or not), chain `C` (`Kernel.loopOf P fn contract`'s, in use) whose paths the
chain checker accepts (`hcL`, `coversChainsAt`, `alloca` off), launch `L` of `Fo`'s launch test
(`Kernel.loopLaunch`: valid, the launch check, `Kernel.cellTest`) at which each block of the shared
memory is individually placeable (`hsh`), arguments and memory of `Fo.Pre` and admission `adm`: if
at every start each thread `k` with frame `f`, from each memory `M` that keeps the start's blocks
for `Fo` at the threads from `k` on (`Kernel.Foot.Keeps`) and whose trace has `Fo`'s accesses at `k`
(`Kernel.Foot.Accs` at the cells `Kernel.loopIx L` and widths `Kernel.loopWd`), runs from its entry
valuation through `C`'s loop to `ret` with a memory of the same at `k + 1` (`hR`, `RetLsWith
contract`), then at every admitted address choice and oracle the launch starts and its grid does not
fault, race, break an `!invariant.load` promise or deadlock, terminates, and observes one value of
the blocks for every schedule. `Kernel.safe_of_foot_paths` at no path: `Kernel.sound_of_chainsAt`
at the chain, the start by `Kernel.footLoopOf_start`, the final trace by
`Kernel.Foot.Accs.racy_kept` at `Kernel.footLoopOf_excl` and `Fo.Pre`'s field `apart`, then
`Kernel.Safe.of_sound`. The premise that carries the weight is `hR`, each thread's run: the
rounds, the memory they keep and the places of their accesses. -/
theorem Kernel.safe_of_foot_loop {P : Program} {fn : Func} {contract : Bool} {fuel : Nat}
    {Fo : Kernel.Foot} {C : LoopChain} {L : Launch} {args : List Val} {m : Mem}
    {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (h : Kernel.footLoopOf P fn contract fuel = some Fo)
    (hcL : coversChainsAt false contract P fn [C] = true) (hL : Fo.launch L = true)
    (hP : Fo.Pre fn P.layout args m) (hf : fn.check P.module = .ok ())
    (hg : ∀ g ∈ P.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : ∀ ch ω g c, Grid.start P fn L args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps Fo fn args g.mem (k ≤ ·) M →
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx L) Kernel.loopWd k M.trace →
        (Grid.thread g k).frames = [f] →
        RetLsWith contract (fun me => Kernel.Foot.Keeps Fo fn args g.mem (k + 1 ≤ ·) me ∧
            Kernel.Foot.Accs Fo fn args (Kernel.loopIx L) Kernel.loopWd (k + 1) me.trace)
          C.loops (Valuation.entry (c k) 0 M f) C.l C.ds C.S C.E)
    (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits P.layout P.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe P fn L args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_foot_paths (paths := []) h rfl hcL hL hP hf hg
    (fun ch ω g c hst k hk M f hM hT hf => .inr (hR ch ω g c hst k hk M f hM hT hf)) hfn hsh

end MojoProof.Sym
