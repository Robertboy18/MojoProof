import MojoProof.Kernels.FootLoopSafe
import MojoProof.Kernels.FootLoopFoot
import MojoProof.Kernels.FootRun

/-!
# A thread's run through a counted loop, from per-round obligations

`Kernel.safe_of_foot_loop` (MojoProof/Kernels/FootLoopSafe.lean) asks of each thread `k` a run
through its chain's loop to `ret` (`hR`, `RetLsWith`) keeping the invariant `Kernel.Foot.Keeps` at
the threads from `k` on and `Kernel.Foot.Accs` at `k`, raised to `k + 1`. This module derives that
run from `Kernel.loopOf_retLs` (MojoProof/Kernels/FootLoopJoin.lean) at the invariant `Keeps` at
`(k ≤ ·)` and `Accs` at `k + 1`, and leaves smaller obligations.

* `Kernel.loadsOnly`, `Kernel.loadsOnly_sound`: a path whose blocks' effects are all loads (a
  `Bool` test).
* `Kernel.Foot.Accs.afterLast`, `Kernel.Foot.Accs.round`: `Accs` at `j` kept along a path (to the
  memory after its last block) and by a round (`Valuation.roundWith`), for a thread below `j`
  whose blocks' effects are at their places (`Kernel.Foot.EffAt`).
* `Kernel.loopRunTest`, `Kernel.loopRunTest_sound`, `Kernel.loopRunOf`: the part of the
  obligations decided per kernel: one loop, a path into it without `phi` exits (`Kernel.flat`), and
  that path and the round with loads alone. Under it the memory's blocks are kept into the loop
  and by every round (`Kernel.roundWith_keeps`), so `Keeps` is kept there
  (`Kernel.Foot.Keeps.of_blocks`).
* `Kernel.loopOf_retLs`' premise `hF` holds at every thread's entry valuation: a start's thread
  runs the kernel (`Kernel.start_frame_fn`, MojoProof/Kernels/FootRun.lean).
* `Kernel.IntArgs`, `Kernel.intArgsOk`, `Kernel.intArgsOk_sound`, `Kernel.Foot.Pre.ints_regs`:
  each integer parameter's argument is a word (a `Bool` test of the arguments), under which the
  start installs it in each register that names the parameter (`Kernel.Foot.Pre.arg_regs`):
  `Kernel.loopOf_retLs`' premise `hA` at every thread's entry valuation.
* `Kernel.LoopRun`: the obligations at one thread that remain, all unproved here and discharged
  by no kernel in this tree: `Kernel.loopOf_retLs`' other control premises (the bound, the edge
  into the loop and its phis, each round's guards, edges and phis), the places of the effects
  of the path into the loop and of each round (`EffAt`; for the round, the loads that
  `Kernel.roundBufs_full` reads), and the exit path's run to `ret` keeping `Keeps` at `(k ≤ ·)`
  and `Accs` at `k + 1` (its store, the one of `Kernel.footLoopOf_store`).
* `Kernel.retLs_of_loopRun`: the run `hR` asks, from `Kernel.loopRunTest` and `Kernel.LoopRun`;
  `Kernel.retLs_of_start`, at a started thread.
* `Kernel.safe_of_foot_loop_run`: `Kernel.safe_of_foot_loop` with `hR` replaced by them. With
  paths beside the loop for the threads whose guard leaves the path into it,
  `Kernel.safe_of_foot_paths` takes `Kernel.retLs_of_start` at the threads through the loop.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **Whether every effect of every block of a path is a load**, for every path. -/
def Kernel.loadsOnly (ps : List (Nat × List Cond × Summary)) : Bool :=
  ps.all fun b => b.2.2.effs.all fun e => e matches .load _ _ _

/-- **A path that `Kernel.loadsOnly` accepts has loads alone**: each effect of each of its blocks
is a load, for every path. The premise of `Kernel.roundWith_keeps`. -/
theorem Kernel.loadsOnly_sound {ps : List (Nat × List Cond × Summary)}
    (h : Kernel.loadsOnly ps = true) :
    ∀ b ∈ ps, ∀ e ∈ b.2.2.effs, ∃ lbl pc p, e = .load lbl pc p := by
  intro b hb e he
  have := List.all_eq_true.1 (List.all_eq_true.1 h b hb) e he
  cases e <;> first | exact ⟨_, _, _, rfl⟩ | simp at this

/-- **A thread below `j` keeps `Kernel.Foot.Accs` at `j` along a path**: for every footprint,
kernel, arguments, indices `ix`, widths `wd`, flag, valuation `V` whose thread is below `j` and
path `(l, ds, S) :: ps` each of whose blocks' effects is at its place at the block's entry
valuation (`Kernel.Foot.EffAt`), if `V`'s trace has the accesses `Accs` asks, so has the trace
after the path's last block (`Valuation.afterWith` at `Valuation.lastWith`), whether or not its
effects fault (`Kernel.Foot.Accs.after` at each block). -/
theorem Kernel.Foot.Accs.afterLast {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {j : Nat}
    {contract : Bool} :
    ∀ {V : Valuation} {l : Nat} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      V.ctx.who.thread < j →
      (∀ b ∈ V.blocksWith contract l S ps, ∀ e ∈ b.2.2.effs,
        Kernel.Foot.EffAt F fn args ix wd b.1 (vals b.1 b.2.2.nodes) e) →
      Kernel.Foot.Accs F fn args ix wd j V.mem.trace →
      Kernel.Foot.Accs F fn args ix wd j
        ((V.lastWith contract l S ps).1.afterWith contract
          (V.lastWith contract l S ps).2.2).mem.trace
  | _, _, _, [], hw, hE, hT => Kernel.Foot.Accs.after hw (hE _ List.mem_cons_self) hT
  | V, l, S, (l', _, S') :: ps, hw, hE, hT => by
    have h₁ : Kernel.Foot.Accs F fn args ix wd j (V.intoWith contract l S).mem.trace := by
      rw [Valuation.intoWith_mem]
      exact Kernel.Foot.Accs.after hw (hE _ List.mem_cons_self) hT
    exact Kernel.Foot.Accs.afterLast (V := V.intoWith contract l S) (l := l') (S := S') (ps := ps)
      (by rw [(Valuation.intoWith_k contract V l S).1]; exact hw)
      (fun b hb => hE b (List.mem_cons_of_mem _ hb)) h₁

/-- **A thread below `j` keeps `Kernel.Foot.Accs` at `j` through a round**: as
`Kernel.Foot.Accs.afterLast`, at the head after the round `(h, ds, S) :: B` from `V`
(`Valuation.roundWith`, the path's last edge back to `h`). -/
theorem Kernel.Foot.Accs.round {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd : Kernel.FootBuf → Nat} {j : Nat}
    {contract : Bool} {V : Valuation} {h : Nat} {S : Summary}
    {B : List (Nat × List Cond × Summary)} (hw : V.ctx.who.thread < j)
    (hE : ∀ b ∈ V.blocksWith contract h S B, ∀ e ∈ b.2.2.effs,
      Kernel.Foot.EffAt F fn args ix wd b.1 (vals b.1 b.2.2.nodes) e)
    (hT : Kernel.Foot.Accs F fn args ix wd j V.mem.trace) :
    Kernel.Foot.Accs F fn args ix wd j (Valuation.roundWith contract h S B V).mem.trace := by
  unfold Valuation.roundWith
  rw [Valuation.intoWith_mem]
  exact Kernel.Foot.Accs.afterLast hw hE hT

/-- **Each integer parameter's argument is a word of its width**, for kernel `fn` and arguments
`args` (`Kernel.Foot.Pre`'s field `typed` lets it be `poison` or `undef`). -/
def Kernel.IntArgs (fn : Func) (args : List Val) : Prop :=
  ∀ q w : Nat, (fn.params[q]?.map (·.ty)) = some (.int w) →
    ∃ x : BitVec w, args[q]? = some (.bits w x)

/-- **Whether each integer parameter's argument is a word of its width**, for kernel `fn` and
arguments `args` (`Kernel.IntArgs` as a test, `Kernel.intArgsOk_sound`). -/
def Kernel.intArgsOk (fn : Func) (args : List Val) : Bool :=
  (List.range fn.params.length).all fun q =>
    match (fn.params[q]?.map (·.ty) : Option Ty), (args[q]? : Option Val) with
    | some (Ty.int w), some (Val.bits w' _) => w' == w
    | some (Ty.int _), _ => false
    | _, _ => true

/-- **What `Kernel.intArgsOk` accepts is `Kernel.IntArgs`**, for every kernel and arguments. -/
theorem Kernel.intArgsOk_sound {fn : Func} {args : List Val} (h : Kernel.intArgsOk fn args = true) :
    Kernel.IntArgs fn args := by
  intro q w hty
  have hq : q < fn.params.length := by
    obtain ⟨p, hp, -⟩ := Option.map_eq_some_iff.1 hty
    exact (List.getElem?_eq_some_iff.1 hp).1
  have := List.all_eq_true.1 h q (List.mem_range.2 hq)
  rw [hty] at this
  cases ha : args[q]? with
  | none => simp [ha] at this
  | some v =>
    cases v with
    | bits w' x =>
      simp only [ha, beq_iff_eq] at this
      subst this
      exact ⟨x, rfl⟩
    | _ => simp [ha] at this

/-- **The start installs each integer parameter's word**: for every footprint `F`, program `P`,
kernel `fn` that is its entry of its name, arguments `args` of `Kernel.IntArgs` and memory `m` of
`F.Pre`, launch, address choice and oracle whose start gives grid `g`, and thread `k` of `g` with
frame `f`: every register `r` that names an integer parameter `q` of width `w`
(`Kernel.paramOf`) holds in `f` the argument at `q`, a word of width `w`. The parameter has no
`byval` (`Kernel.Foot.Pre.int_arg`), so the start installs its argument
(`Kernel.Foot.Pre.arg_regs`). It is `Kernel.loopOf_retLs`' premise `hA` at the entry valuation. -/
theorem Kernel.Foot.Pre.ints_regs {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m) (hI : Kernel.IntArgs fn args)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ f.regs r = some (.bits w x) := by
  intro r q w hq hty
  obtain ⟨x, hx⟩ := hI q w hty
  obtain ⟨p, hp, hpt⟩ := Option.map_eq_some_iff.1 hty
  exact ⟨x, hx, Kernel.Foot.Pre.arg_regs hP h hk hf hp (Kernel.Foot.Pre.int_arg hP hp hpt hx).1 hx
    hq hfn⟩

/-- **The part of a loop chain's run decided per kernel**: chain `C` has one loop `L`, its path
into the loop no `phi` exit before its last block (`Kernel.flat`), and both that path and `L`'s
round `(L.h, L.dh, L.H) :: L.B` have loads alone (`Kernel.loadsOnly`). -/
def Kernel.loopRunTest (C : LoopChain) : Bool :=
  match C.loops with
  | [L] => Kernel.flat C.S C.E && Kernel.loadsOnly ((C.l, C.ds, C.S) :: C.E) &&
      Kernel.loadsOnly ((L.h, L.dh, L.H) :: L.B)
  | _ => false

/-- **`Kernel.loopRunTest` of the chain `Kernel.loopOf` reads**, for program `P`, kernel `fn` and
flag `c`; `false` where `Kernel.loopOf` refuses. -/
def Kernel.loopRunOf (P : Program) (fn : Func) (c : Bool) : Bool :=
  match Kernel.loopOf P fn c with
  | .ok (C, _) => Kernel.loopRunTest C
  | .error _ => false

/-- **What `Kernel.loopRunTest` accepts**: for every chain `C` it accepts, `C` has one loop `L`, its
path in is `Kernel.flat`, and that path and `L`'s round have loads alone
(`Kernel.loadsOnly_sound`). -/
theorem Kernel.loopRunTest_sound {C : LoopChain} (h : Kernel.loopRunTest C = true) :
    ∃ L, C.loops = [L] ∧ Kernel.flat C.S C.E = true ∧
      (∀ b ∈ (C.l, C.ds, C.S) :: C.E, ∀ e ∈ b.2.2.effs, ∃ lbl pc p, e = .load lbl pc p) ∧
      ∀ b ∈ (L.h, L.dh, L.H) :: L.B, ∀ e ∈ b.2.2.effs, ∃ lbl pc p, e = .load lbl pc p := by
  unfold Kernel.loopRunTest at h
  split at h
  · rename_i L hL
    simp only [Bool.and_eq_true] at h
    exact ⟨L, hL, h.1.1, Kernel.loadsOnly_sound h.1.2, Kernel.loadsOnly_sound h.2⟩
  · cases h

/-- **What `Kernel.loopRunOf` accepts**: for every program `P`, kernel `fn` and flag `c` it
accepts, `Kernel.loopOf P fn c` gives a chain `C` and counted loop `F`, and `Kernel.loopRunTest C`
holds. -/
theorem Kernel.loopRunOf_sound {P : Program} {fn : Func} {c : Bool}
    (h : Kernel.loopRunOf P fn c = true) :
    ∃ C F, Kernel.loopOf P fn c = .ok (C, F) ∧ Kernel.loopRunTest C = true := by
  unfold Kernel.loopRunOf at h
  split at h
  · rename_i C F hl
    exact ⟨C, F, hl, h⟩
  · cases h

/-- **The obligations that remain of one thread's run through a counted loop**, for flag
`contract`, kernel `fn`, chain `C` with one loop `L` and counted loop `F` (`Kernel.loopOf`'s),
footprint `Fo`, launch, arguments `args`, start memory `m₀`, thread `k` and entry valuation `V`:
`Kernel.loopOf_retLs`' premises on the control but `hF` and `hA` (`bound`, `edge`, `phis`,
`rounds`), the places (`Kernel.Foot.EffAt` at the cells `Kernel.loopIx L` and widths
`Kernel.loopWd`) of the effects of each block of the path into the loop (`effsIn`) and of each
round below the trip count (`effsRound`), and the exit path's run to `ret` from the head after the
trip count's rounds, at each such head whose memory keeps `Kernel.Foot.Keeps` at `(k ≤ ·)` and
whose trace has `Kernel.Foot.Accs` at `k + 1`, with a memory of the same (`exit`). None is proved
here, and no kernel of this tree discharges them: `off_retLs` (MojoProofTest/FootLoopJoin.lean)
proves the control premises at one thread, memory and launch of one build. -/
structure Kernel.LoopRun (contract : Bool) (fn : Func) (C : LoopChain) (F : Kernel.FootLoop)
    (L : LoopSeg) (Fo : Kernel.Foot) (La : Launch) (args : List Val) (m₀ : Mem) (k : Nat)
    (V : Valuation) : Prop where
  /-- `Kernel.loopOf_retLs`' premise `hB`: the header's bound at the head after the path in. -/
  bound : ∃ w, ∃ B : BitVec w,
    Kernel.BoundAt L.H (Valuation.roundWith contract C.l C.S C.E V) w B
  /-- `Kernel.loopOf_retLs`' premise `hin`: the path in's last edge enters the header. -/
  edge : EdgeWith contract L.h L.p V C.l C.ds C.S C.E
  /-- `Kernel.loopOf_retLs`' premise `hpin`: the header's phis on the path in. -/
  phis : Kernel.PhisOn contract fn L.h V C.l C.S C.E
  /-- `Kernel.loopOf_retLs`' premise `hr`: each round's guard, body edges, back edge and phis. -/
  rounds : ∀ n < F.trip.eval args, ∀ V',
    V' = (Valuation.roundWith contract L.h L.H L.B)^[n]
      (Valuation.roundWith contract C.l C.S C.E V) →
    PathGuard contract V' ((L.h, L.dh, L.H) :: L.B) ∧
    (∀ qs y, qs ++ [y] <+: L.B → qs ≠ [] →
      (V'.lastWith contract L.h L.H qs).2.2.exit.dest (V'.lastWith contract L.h L.H qs).1
        (vals (V'.lastWith contract L.h L.H qs).1
          (V'.lastWith contract L.h L.H qs).2.2.nodes) = some y.1) ∧
    ((V'.lastWith contract L.h L.H L.B).2.2.exit.dest (V'.lastWith contract L.h L.H L.B).1
        (vals (V'.lastWith contract L.h L.H L.B).1
          (V'.lastWith contract L.h L.H L.B).2.2.nodes) = some L.h ∧
      (V'.lastWith contract L.h L.H L.B).2.2.exit.pc V'.fn L.h = L.p) ∧
    Kernel.PhisOn contract fn L.h V' L.h L.H L.B
  /-- The effects of the path into the loop at their places. -/
  effsIn : ∀ b ∈ V.blocksWith contract C.l C.S C.E, ∀ e ∈ b.2.2.effs,
    Kernel.Foot.EffAt Fo fn args (Kernel.loopIx La) Kernel.loopWd b.1 (vals b.1 b.2.2.nodes) e
  /-- The effects of each round below the trip count at their places. -/
  effsRound : ∀ n < F.trip.eval args, ∀ V',
    V' = (Valuation.roundWith contract L.h L.H L.B)^[n]
      (Valuation.roundWith contract C.l C.S C.E V) →
    ∀ b ∈ V'.blocksWith contract L.h L.H L.B, ∀ e ∈ b.2.2.effs,
      Kernel.Foot.EffAt Fo fn args (Kernel.loopIx La) Kernel.loopWd b.1 (vals b.1 b.2.2.nodes) e
  /-- The exit path's run to `ret`, keeping the invariant. -/
  exit : ∀ V', V' = (Valuation.roundWith contract L.h L.H L.B)^[F.trip.eval args]
      (Valuation.roundWith contract C.l C.S C.E V) →
    Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) V'.mem →
    Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1) V'.mem.trace →
    RetWith contract V' (fun me => Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) me ∧
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1) me.trace)
      ((L.h, L.dh, L.H) :: L.X)

/-- **A thread's run through a counted loop keeping the footprint's invariant**: for every
program `P`, kernel `fn`, flag `contract`, chain `C` and counted loop `F` that `Kernel.loopOf`
gives (`hl`) with one loop `L` (`hL`) that `Kernel.loopRunTest` accepts (`ht`), footprint `Fo`,
launch, arguments `args`, start memory `m₀`, thread `k` and valuation `V` of thread `k` (`hk`)
running `fn` (`hF`), whose integer parameters' registers hold their arguments (`hA`), whose memory
keeps `Kernel.Foot.Keeps` at `(k ≤ ·)` (`hM`) and whose trace has `Kernel.Foot.Accs` at `k` (`hT`),
under `Kernel.LoopRun`'s obligations (`hR`): the thread runs from `V` through the loop to `ret`
with a memory that keeps `Keeps` at `(k + 1 ≤ ·)` and has `Accs` at `k + 1`, the premise `hR` of
`Kernel.safe_of_foot_loop` at one thread. `Kernel.loopOf_retLs` at
the invariant `Keeps` at `(k ≤ ·)` and `Accs` at `k + 1`: into the loop and in each round the
blocks are kept (loads alone, `Kernel.roundWith_keeps`, `Kernel.Foot.Keeps.of_blocks`) and the
accesses are at their places (`Kernel.Foot.Accs.round`, `Kernel.Foot.Accs.mono` from `k`); the
exit's memory is weakened to `(k + 1 ≤ ·)` (`Kernel.Foot.Keeps.mono`, `RetWith.mono`). -/
theorem Kernel.retLs_of_loopRun {P : Program} {fn : Func} {contract : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn contract = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) (ht : Kernel.loopRunTest C = true) {Fo : Kernel.Foot} {La : Launch}
    {args : List Val} {m₀ : Mem} {k : Nat} {V : Valuation} (hk : V.ctx.who.thread = k)
    (hF : V.fn = fn)
    (hA : ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hR : Kernel.LoopRun contract fn C F L Fo La args m₀ k V)
    (hM : Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) V.mem)
    (hT : Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd k V.mem.trace) :
    RetLsWith contract (fun me => Kernel.Foot.Keeps Fo fn args m₀ (k + 1 ≤ ·) me ∧
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1) me.trace)
      C.loops V C.l C.ds C.S C.E := by
  obtain ⟨L', hL', hE, hin, hround⟩ := Kernel.loopRunTest_sound ht
  rw [hL] at hL'
  cases hL'
  obtain ⟨w, B, hB⟩ := hR.bound
  have hV0 : (Valuation.roundWith contract C.l C.S C.E V).ctx = V.ctx :=
    (Valuation.roundWith_k contract C.l C.S C.E 1 V).1
  have hctx : ∀ n, ((Valuation.roundWith contract L.h L.H L.B)^[n]
      (Valuation.roundWith contract C.l C.S C.E V)).ctx.who.thread = k := by
    intro n
    rw [(Valuation.roundWith_k contract L.h L.H L.B n _).1, hV0, hk]
  have hb0 : (Valuation.roundWith contract C.l C.S C.E V).mem.blocks = V.mem.blocks :=
    (Kernel.roundWith_keeps (c := contract) hin V 1).1
  exact Kernel.loopOf_retLs (I := fun _ V' => Kernel.Foot.Keeps Fo fn args m₀ (k ≤ ·) V'.mem ∧
      Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1) V'.mem.trace)
    hl hL hF hB hE hA hR.edge hR.phis hR.rounds
    ⟨Kernel.Foot.Keeps.of_blocks hM hb0,
      Kernel.Foot.Accs.round (by rw [hk]; omega) hR.effsIn (hT.mono (Nat.le_succ k))⟩
    (fun n hn V' hV hI => by
      have hb : (Valuation.roundWith contract L.h L.H L.B V').mem.blocks = V'.mem.blocks :=
        (Kernel.roundWith_keeps (c := contract) hround V' 1).1
      have hw : V'.ctx.who.thread < k + 1 := by subst hV; rw [hctx n]; omega
      exact ⟨Kernel.Foot.Keeps.of_blocks hI.1 hb,
        Kernel.Foot.Accs.round hw (hR.effsRound n hn V' hV) hI.2⟩)
    (fun V' hV hI => RetWith.mono
      (fun _ hme => ⟨hme.1.mono fun _ hj => Nat.le_of_succ_le hj, hme.2⟩)
      (hR.exit V' hV hI.1 hI.2))

/-- **A started thread's run through a counted loop from `Kernel.LoopRun`**, for every program
`P`, kernel `fn` that is its entry of its name (`hfn`), flag `contract`, chain `C` and counted loop
`F` that `Kernel.loopOf P fn contract` gives (`hl`) with one loop `L` (`hL`) that
`Kernel.loopRunTest` accepts (`ht`), footprint `Fo` with arguments and memory of `Fo.Pre` (`hP`)
whose integer arguments are words (`hI`), start of the launch (`hst`), thread `k` of it with frame
`f` and memory `M` of the invariant (`hM`, `hT`): `Kernel.LoopRun`'s obligations at the thread's
entry valuation give its run through the loop to `ret` (`RetLsWith`) with a memory of the
invariant at `k + 1`. `Kernel.retLs_of_loopRun`, the entry valuation's thread from
`Grid.start_ctx` and its function from `Kernel.start_frame_fn` (MojoProof/Kernels/FootRun.lean),
the integer parameters' registers from `Kernel.IntArgs` (`Kernel.Foot.Pre.ints_regs`). -/
theorem Kernel.retLs_of_start {P : Program} {fn : Func} {contract : Bool} {C : LoopChain}
    {F : Kernel.FootLoop} (hl : Kernel.loopOf P fn contract = .ok (C, F)) {L : LoopSeg}
    (hL : C.loops = [L]) (ht : Kernel.loopRunTest C = true) {Fo : Kernel.Foot} {La : Launch}
    {args : List Val} {m : Mem} (hP : Fo.Pre fn P.layout args m) (hI : Kernel.IntArgs fn args)
    {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hst : Grid.start P fn La args m ch ω = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {M : Mem} {f : Frame} (hM : Kernel.Foot.Keeps Fo fn args g.mem (k ≤ ·) M)
    (hT : Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd k M.trace)
    (hf : (Grid.thread g k).frames = [f])
    (hR : Kernel.LoopRun contract fn C F L Fo La args g.mem k (Valuation.entry (c k) 0 M f))
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    RetLsWith contract (fun me => Kernel.Foot.Keeps Fo fn args g.mem (k + 1 ≤ ·) me ∧
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd (k + 1) me.trace)
      C.loops (Valuation.entry (c k) 0 M f) C.l C.ds C.S C.E :=
  Kernel.retLs_of_loopRun hl hL ht
    (by show (c k).who.thread = k; rw [(Grid.start_ctx hst k).2.1])
    (by
      obtain ⟨t, f', hg, hf', hfn', -⟩ := Kernel.start_frame_fn hst hfn k hk
      have ht : Grid.thread g k = t := by unfold Grid.thread; rw [hg]
      rw [ht, hf'] at hf
      cases hf
      exact hfn')
    (Kernel.Foot.Pre.ints_regs hP hI hst hk hf hfn) hR hM hT

/-- **A counted loop's kernel safe at every launch of its footprint's test, from per-round
obligations**: `Kernel.safe_of_foot_loop` with its premise `hR` on each thread's run replaced by
the chain `C` and counted loop `F` that `Kernel.loopOf P fn contract` gives (`hl`), with one loop
`L` (`hL`) that `Kernel.loopRunTest` accepts (`ht`, decided per kernel), and at every start, every
thread `k` with frame `f` and every memory `M` of the invariant, `Kernel.LoopRun`'s obligations at
the thread's entry valuation (`hR`): the control premises of `Kernel.loopOf_retLs`, the places of
the effects into the loop and in each round, and the exit path's run. For every program, kernel,
flag, fuel, footprint, launch, arguments, memory and admission of `Kernel.safe_of_foot_loop`.
`Kernel.retLs_of_start` at each thread. The obligations of `hR` are unproved for every
kernel (`Kernel.loopRun_of`, MojoProof/Kernels/FootLoopBound.lean, leaves the walks, the guards and
the effects' places). -/
theorem Kernel.safe_of_foot_loop_run {P : Program} {fn : Func} {contract : Bool} {fuel : Nat}
    {Fo : Kernel.Foot} {C : LoopChain} {F : Kernel.FootLoop} {L : LoopSeg} {La : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (h : Kernel.footLoopOf P fn contract fuel = some Fo)
    (hl : Kernel.loopOf P fn contract = .ok (C, F)) (hL : C.loops = [L])
    (ht : Kernel.loopRunTest C = true)
    (hcL : coversChainsAt false contract P fn [C] = true) (hLa : Fo.launch La = true)
    (hP : Fo.Pre fn P.layout args m) (hI : Kernel.IntArgs fn args) (hf : fn.check P.module = .ok ())
    (hg : ∀ g ∈ P.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hR : ∀ ch ω g c, Grid.start P fn La args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps Fo fn args g.mem (k ≤ ·) M →
        Kernel.Foot.Accs Fo fn args (Kernel.loopIx La) Kernel.loopWd k M.trace →
        (Grid.thread g k).frames = [f] →
        Kernel.LoopRun contract fn C F L Fo La args g.mem k (Valuation.entry (c k) 0 M f))
    (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits P.layout P.module.globals.toList La.dynShared = true := by rfl) :
    Kernel.Safe P fn La args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_foot_loop h hcL hLa hP hf hg
    (fun ch ω g c hst k hk M f hM hT hf =>
      Kernel.retLs_of_start hl hL ht hP hI hst hk hM hT hf (hR ch ω g c hst k hk M f hM hT hf) hfn)
    hfn hsh

end MojoProof.Sym
