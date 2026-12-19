import MojoProof.Kernels.FootEntry
import MojoProof.Kernels.FootWidth
import MojoProofTest.FootExit

/-!
# Tests of the guard of a counted loop's path in at every thread's entry

MojoProof/Kernels/FootEntry.lean at the contract-off naive matrix product's newer build (`off`,
MojoProofTest/FootLoopJoin.lean) and at the sm100 precision test's naive matrix product
(tests/sweep, e009eac9): instances, not a count over kernels.

* `off_entryIn`, `naiveSm100_entryIn`: `Kernel.entryIn` accepts each kernel's path in (the kernel
  decides it): its entry block's obligations are words of parameters and special registers and
  the operations on them, loads of `byval` copies and their first fields, a buffer's
  `getelementptr` and a float constant, and the later blocks' hold at every valuation.
* `off_splitRest`: `Kernel.SplitRest` at `off` from `Kernel.LoopIn` (`Kernel.splitRest_of_in`):
  the guard of the path in is proved at every launch of the footprint's test, 2-D ones included.
* off_safe_in and naiveSm100_safe_in, the theorems of `mojo_split_in` at the two kernels:
  `Kernel.Safe` at every launch of the footprint's test from `Kernel.LoopIn`, the rounds' guards
  after the header, the latch's obligations, the rounds' places and the path out.
* Mutants: at the footprint's buffers left out the path in's `getelementptr` is refused by
  `Kernel.entryTest`; a kernel mutant whose entry block's products are `nsw` (`nswFn`) passes
  `Kernel.splitCheck` but not `Kernel.entryIn`, and `mojo_split_in` refuses it under
  `#guard_msgs`.
* What `Kernel.LoopIn` leaves at e009eac9: `Kernel.entryTest` refuses the header's and the round's
  obligations, which read the counter's `phi` and the round's buffer loads.
* `wrapsOnly`: at `off` and e009eac9 no integer operation of the header or the round carries
  `nsw`, `nuw` or `exact`, so the counter's increment cannot overflow into `poison`; both trip
  counts are `Kernel.sTrip 5 32`, so `Kernel.ctr_succ_sTrip` reads the next counter at every
  round.
* MojoProof/Kernels/FootWidth.lean: `off_roundOk`, at `off`, for every thread's entry valuation
  of a valid launch that walks the path in and every round `n` below which the rounds ran, the
  `Cond.ok` of the round block's integer nodes (0-5, 8, 9: the counter's compare, add and select,
  its truncation and the two index sums and their extensions) at its entry
  (`Kernel.round_word`, with the table `offT` of `Kernel.loopW`, `Kernel.roundW` and
  `Kernel.cmpW` decided by the kernel). `off_roundGep`: the round's two buffer
  `getelementptr`s (nodes 6 and 10) at the same valuations, given the pointers in registers 11
  and 12 at the head after the path in and the start's shape at their blocks
  (`Kernel.round_gep`); `off_roundGepAt`: the same at every thread's entry valuation of a start,
  with those premises proved (`Kernel.Foot.head_base`, `Kernel.Foot.entry_shape`). The same
  decided pieces hold at e009eac9 (`#guard`).
  Mutants: a table with a wrong width is refused by `Kernel.roundW`, and without the counter's
  width no node reading it has a width.
* `off_roundBufsFoot`: `Kernel.RoundBufsOut` at `off` at every launch, thread and round below
  the trip count, at the round buffers of `Kernel.footLoopOf`'s footprint with the flag off
  (`Kernel.roundBufs_foot`, the pins' words by `Kernel.pins_words`); the walk of the path in and
  `Kernel.RoundsBefore` stay premises.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootLoopEval MojoProofTest.FootLoopOf MojoProofTest.FootLoopRun
open MojoProofTest.FootCell MojoProofTest.FootLoopBound MojoProofTest.FootExit

namespace MojoProofTest.FootEntry

/-- The contract-off naive matrix product's newer build (`off`). -/
local notation "offP" => Nightly.naiveOffNew.prog
/-- Its kernel. -/
local notation "offFn" => Nightly.naiveOffNew.fn_0

/-- **`off`'s path in is guarded at every thread's entry** (`Kernel.entryIn`, the kernel decides
it). -/
theorem off_entryIn : Kernel.entryIn offP offFn = true := by decide +kernel

/-- **e009eac9's path in is guarded at every thread's entry** (`Kernel.entryIn`, the kernel
decides it). -/
theorem naiveSm100_entryIn : Kernel.entryIn naiveSm100.prog naiveSm100.fn_0 = true := by
  decide +kernel

/-- **`Kernel.SplitRest` at `off` from `Kernel.LoopIn`**: for every footprint `Fo` of
`Kernel.footLoopOf` at `Kernel.loopFlag` and fuel 40, launch of its test, and arguments and
memory of `Fo.Pre` whose integer arguments are words, the guard of the path in holds at each
thread's entry valuation (`Kernel.splitRest_of_in` at `off_entryIn`). -/
theorem off_splitRest {Fo : Kernel.Foot} {La : Launch} {args : List Val} {m : Mem}
    (h : Kernel.footLoopOf offP offFn (Kernel.loopFlag offP offFn) 40 = some Fo)
    (hLa : Fo.launch La = true) (hP : Fo.Pre offFn (offP).layout args m)
    (hI : Kernel.intArgsOk offFn args = true) (hR : Kernel.LoopIn offP offFn Fo La args m) :
    Kernel.SplitRest offP offFn Fo La args m :=
  Kernel.splitRest_of_in off_entryIn h hLa hP (Kernel.intArgsOk_sound hI) hR

mojo_split_in off_safe_in := offP offFn

mojo_split_in naiveSm100_safe_in := naiveSm100.prog naiveSm100.fn_0

/-- The path in of e009eac9's chain (evaluated). -/
def naiveSm100In : List (Nat × List Cond × Summary) :=
  match Kernel.splitOf naiveSm100.prog naiveSm100.fn_0 with
  | some (C, _, _, _) => (C.l, C.ds, C.S) :: C.E
  | none => []

-- A mutant: with no buffer parameters the path in's `getelementptr` (the output's cell) is
-- refused.
#guard !Kernel.entryTest naiveSm100.prog naiveSm100.fn_0 40 [] naiveSm100In

-- And the path in at the footprint's buffers is accepted (evaluated).
#guard match Kernel.footLoopOf naiveSm100.prog naiveSm100.fn_0
    (Kernel.loopFlag naiveSm100.prog naiveSm100.fn_0) 40 with
  | some Fo => Kernel.entryTest naiveSm100.prog naiveSm100.fn_0 40 (Fo.bufs.map (·.param))
      naiveSm100In
  | none => false

-- What `Kernel.LoopIn` leaves is not read by the entry test: the header's guard and the round's
-- obligations read the counter's `phi` and the round's two buffer loads (`Cond.mem` at the
-- counter's cells), which `Kernel.entryTest` refuses at the footprint's buffers (evaluated).
#guard match Kernel.splitOf naiveSm100.prog naiveSm100.fn_0, Kernel.footLoopOf naiveSm100.prog
    naiveSm100.fn_0 (Kernel.loopFlag naiveSm100.prog naiveSm100.fn_0) 40 with
  | some (_, _, L, _), some Fo =>
    let bs := Fo.bufs.map (·.param)
    !Kernel.entryTest naiveSm100.prog naiveSm100.fn_0 40 bs [(L.h, L.dh, L.H)] &&
      !Kernel.entryTest naiveSm100.prog naiveSm100.fn_0 40 bs L.B
  | _, _ => false

/-- Whether no integer operation of a loop's header or round carries `nsw`, `nuw` or `exact`
(evaluated): each then wraps, so its `Cond.ok` asks only that its operands are words, not a bound
on the counter. -/
def wrapsOnly (P : Program) (fn : Func) : Bool :=
  match Kernel.splitOf P fn with
  | some (_, _, L, _) => ((L.h, L.dh, L.H) :: L.B).all fun b => b.2.2.nodes.all fun nd =>
    match nd with
    | .bin _ fl _ _ _ => !fl.nsw && !fl.nuw && !fl.exact
    | _ => true
  | none => false

-- At `off` and e009eac9 the counter's increment and every index operation of the round wrap: the
-- latch's `Cond.ok` obligations need no overflow bound from the trip count.
#guard wrapsOnly offP offFn
#guard wrapsOnly naiveSm100.prog naiveSm100.fn_0

-- At `off` and e009eac9 the trip count is `Kernel.sTrip 5 32`, so `Kernel.ctr_succ_sTrip` gives
-- the latch's next counter, the word of `n + 1` with unsigned and signed value `n + 1`, at every
-- round `n` below it.
#guard (Kernel.splitOf offP offFn).map (·.2.1.trip) == some (Kernel.sTrip 5 32)
#guard (Kernel.splitOf naiveSm100.prog naiveSm100.fn_0).map (·.2.1.trip) ==
  some (Kernel.sTrip 5 32)

/-- e009eac9's kernel with each product of its entry block marked `nsw`: a product that wraps is
`poison`, so the guard's words are not read by `Kernel.entW` (a kernel mutant, written here). -/
def nswFn : Func :=
  { naiveSm100.fn_0 with blocks := naiveSm100.fn_0.blocks.modify 0 fun bl =>
    { bl with stmts := bl.stmts.map fun st => match st.inst with
      | .bin .mul fl t a b => { st with inst := .bin .mul { fl with nsw := true } t a b }
      | _ => st } }

/-- e009eac9's program with its kernel replaced by `nswFn`. -/
def nswP : Program :=
  { naiveSm100.prog with module := { naiveSm100.prog.module with
      funcs := naiveSm100.prog.module.funcs.map fun g =>
        if g.name == nswFn.name then nswFn else g } }

-- The mutant passes the split check, and `Kernel.entryIn` refuses it (evaluated).
#guard Kernel.splitCheck nswP nswFn
#guard !Kernel.entryIn nswP nswFn

/--
error: mojo_split_in: Kernel.splitInCheck is not decided true at the kernel of nsw_safe; the
command adds nothing
-/
#guard_msgs (whitespace := lax) in
mojo_split_in nsw_safe := nswP nswFn

-- The refused command declares nothing.
/-- error: Unknown identifier `nsw_safe` -/
#guard_msgs in
#check nsw_safe

/-- `off`'s table of register widths at its loop's head: the registers its header and round read
to which its path in gives a width (`Kernel.loopW` at `Kernel.roundRegs`, evaluated). -/
def offT : List (Nat × Nat) := Kernel.loopW offP offFn 40 offCF.1 (Kernel.roundRegs offL)

#guard offT.eraseDups == [(16, 64), (26, 32), (37, 32)]

/-- `off`'s path in gives `offT`'s widths (the kernel decides it). -/
theorem off_loopW : offT.all (fun e =>
    Kernel.pathW offP offFn 40 (Kernel.paramW offFn) offCF.1.S offCF.1.E e.1 == some e.2) = true :=
  by decide +kernel

/-- `off`'s round keeps `offT`'s widths (`Kernel.roundW`, the kernel decides it). -/
theorem off_roundW : Kernel.roundW offP offFn 40 offT offL.H offL.B = true := by decide +kernel

/-- `off`'s header compares 64-bit words (`Kernel.cmpW`). -/
theorem off_cmpW : Kernel.cmpW offL.H = some 64 := by decide +kernel

/-- The summary of `off`'s round block, the block its header exits to (block 49, evaluated). -/
def offS49 : Summary := (offL.B.head?.map (·.2.2)).getD offL.H

/-- **`off`'s round block's integer nodes are words of known widths** (the kernel decides it):
the block is ordered, and `Kernel.regW` reads nodes 0-5, 8 and 9 from the widths
`Kernel.stepW` carries across the header from `offT` with the counter at 64 bits. -/
theorem off_roundWords : ∀ j ∈ [0, 1, 2, 3, 4, 5, 8, 9], Kernel.ordered offS49 = true ∧
    (Kernel.regW offP offFn (Kernel.stepW offP offFn 40
      (fun r => if r = offCF.2.ctr then some 64 else offT.lookup r) offL.H) offS49 40
        (.node j)).isSome = true := by decide +kernel

/-- **The round block's integer obligations at `off`, at every thread and round**: for every
valid launch `La`, thread `k`, entry valuation `V` of `off` and `La.env k` whose integer
parameters' registers hold the words of `args` and that walks the path in, and every `n` below
which the rounds ran (`Kernel.RoundsBefore`), nodes 0-5, 8 and 9 of block 49 evaluate at its
entry after `n` rounds (`Kernel.round_word` at `off_loopW`, `off_roundW`, `off_cmpW` and
`off_roundWords`). The loads, their `getelementptr`s and the float nodes 12 and 13 are not
covered. For this kernel, at every launch and thread. -/
theorem off_roundOk {La : Launch} (hv : La.Valid) {k : Nat} {args : List Val} {V : Valuation}
    (hP : V.ctx.prog = offP) (hF : V.fn = offFn) (hE : V.ctx.env = La.env k)
    (hA : ∀ r q w, Kernel.paramOf offFn r = some q → ((offFn).params[q]?.map (·.ty)) =
      some (.int w) → ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith false V ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E)) {n : Nat}
    (hR : Kernel.RoundsBefore false offFn offCF.1 offL V n) :
    ∀ j ∈ [0, 1, 2, 3, 4, 5, 8, 9], (Cond.ok (.node j)).Holds
      (((Valuation.roundWith false offL.h offL.H offL.B)^[n]
        (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V)).intoWith false offL.h offL.H)
      (vals (((Valuation.roundWith false offL.h offL.H offL.B)^[n]
        (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V)).intoWith false offL.h offL.H)
        offS49.nodes) := fun j hj => by
  obtain ⟨w', hw'⟩ := Option.isSome_iff_exists.1 (off_roundWords j hj).2
  obtain ⟨b, hb⟩ := Kernel.round_word off_loopOf off_loops off_loopDec hv hP hF hE hA hw off_loopW
    off_roundW off_cmpW hR (off_roundWords j hj).1 hw'
  exact ⟨_, hb⟩

/-- `off`'s round block's `getelementptr`s (the kernel decides it): nodes 6 and 10 of block 49
are `getelementptr`s from registers 11 and 12 (`Kernel.gepAt`), which the round keeps
(`Kernel.pinsKept`), by nodes 5 and 9, whose words `off_roundWords` reads. -/
theorem off_gepAt : ∀ jr ∈ [(6, 11), (10, 12)],
    Kernel.gepAt offFn offS49 jr.1 = some (jr.2, .node (jr.1 - 1)) ∧
      Kernel.pinsKept offFn offL.H offL.B [(jr.2, ())] = true ∧
      jr.1 - 1 ∈ [0, 1, 2, 3, 4, 5, 8, 9] := by decide +kernel

/-- **The round block's buffer `getelementptr`s at `off`, at every thread and round**: under
`off_roundOk`'s premises, for every footprint `Fo` whose `Kernel.Foot.Pre` holds of `args` and a
memory `m`, nodes 6 and 10 of block 49 (from registers 11 and 12) evaluate at its entry after
`n` rounds when the register holds the pointer to the block `cb` that a buffer of `Fo`'s argument
names, at offset 0, at the head after the path in, and `V`'s memory has `m`'s shape at `cb`
(`Kernel.round_gep`; the path in and the round have no `alloca`, decided by the kernel). Those
two premises are not derived here: at a thread's entry valuation the start's shape is
`Kernel.Foot.Pre.start_shape`, and the path in's base nodes are `Kernel.Foot.Pre.base_val`, but
the step from those nodes to registers 11 and 12 at the head is not assembled. For this kernel,
at every launch and thread. -/
theorem off_roundGep {La : Launch} (hv : La.Valid) {k : Nat} {args : List Val} {V : Valuation}
    (hP : V.ctx.prog = offP) (hF : V.fn = offFn) (hE : V.ctx.env = La.env k)
    (hA : ∀ r q w, Kernel.paramOf offFn r = some q → ((offFn).params[q]?.map (·.ty)) =
      some (.int w) → ∃ x : BitVec w, args[q]? = some (.bits w x) ∧ V.regs r = some (.bits w x))
    (hw : WalkWith false V ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E)) {n : Nat}
    (hR : Kernel.RoundsBefore false offFn offCF.1 offL V n) {Fo : Kernel.Foot} {m : Mem}
    (hPre : Fo.Pre offFn Nightly.naiveOffNew.prog.layout args m) :
    ∀ jr ∈ [(6, 11), (10, 12)], ∀ e ∈ Fo.bufs, ∀ cb, Kernel.argBlock offFn args e.param = some cb →
      m.SameShape (· = cb) V.mem →
      (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V).regs jr.2 =
        some (.ptr ⟨cb, 0⟩) →
      (Cond.ok (.node jr.1)).Holds
        (((Valuation.roundWith false offL.h offL.H offL.B)^[n]
          (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V)).intoWith false offL.h offL.H)
        (vals (((Valuation.roundWith false offL.h offL.H offL.B)^[n]
          (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E V)).intoWith false offL.h
            offL.H) offS49.nodes) := by
  intro jr hjr e he cb hcb hsh hb
  obtain ⟨hj, hkr, hi⟩ := off_gepAt jr hjr
  exact Kernel.round_gep off_loopOf off_loops off_loopDec hv hP hF hE hA hw off_loopW off_roundW
    off_cmpW hR hPre he hcb hsh (by decide +kernel) (by decide +kernel) (by decide +kernel)
    (by decide +kernel) (off_roundWords _ hi).1 hj hb hkr (off_roundWords _ hi).2

/-- `off`'s path in sets registers 11 and 12 to its two buffers' bases (the kernel decides it):
its first block's values of them are what `Kernel.bufParam` reads as parameters 1 and 2, no `phi`
sets them, its later blocks keep them, and the first block is ordered, ends in no `phi` exit and
allocates nothing (`Kernel.Foot.head_base`'s decided premises). -/
theorem off_headBase : ∀ rq ∈ [(11, 1), (12, 2)],
    (offCF.1.S.regs.lookup rq.1).bind
        (Kernel.bufParam Nightly.naiveOffNew.prog.layout offFn 40 [offCF.1.S]) = some rq.2 ∧
      Func.phiSets offFn rq.1 = false ∧
      (offCF.1.E.map (·.2.2)).all (fun S => (S.regs.lookup rq.1).isNone) = true ∧
      Kernel.ordered offCF.1.S = true ∧ (offCF.1.S.exit matches .phi ..) = false ∧
      SEff.allocates offCF.1.S.effs = false := by decide +kernel

/-- **The round block's buffer `getelementptr`s at `off`, at every thread's entry and round**:
for every footprint `Fo` and arguments `args` and memory `m` of `Fo.Pre` whose integer arguments
are words (`hI`), valid launch `La`, start `(g, c)` (`h`), thread `k` of `g` with frame `f`,
memory `M` of `Kernel.Foot.Keeps` at a set of threads with `k`, step count `n0`, walk of the path
in from the thread's entry valuation `V` on `M` and count `n` below which the rounds ran, and
every buffer `e` of `Fo` of parameter 1 or 2 whose argument names block `cb`: nodes 6 and 10 of
block 49 evaluate at its entry after `n` rounds (`off_roundGep`, with its two premises from
`Kernel.Foot.head_base` at `off_headBase` and `Kernel.Foot.entry_shape`, and the integer
registers from `Kernel.Foot.Pre.ints_regs`). The walk and `Kernel.RoundsBefore` stay premises.
For this kernel, at every launch and thread. -/
theorem off_roundGepAt {Fo : Kernel.Foot} {La : Launch} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (hPre : Fo.Pre offFn Nightly.naiveOffNew.prog.layout args m) (hI : Kernel.IntArgs offFn args)
    (hv : La.Valid) (h : Grid.start offP offFn La args m ch oracle = .ok (g, c)) {k : Nat}
    (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    {T : Nat → Prop} {M : Mem} (hM : Kernel.Foot.Keeps Fo offFn args g.mem T M) (hT : T k)
    (n0 : Nat)
    (hw : WalkWith false (Valuation.entry (c k) n0 M f)
      ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E)) {n : Nat}
    (hR : Kernel.RoundsBefore false offFn offCF.1 offL (Valuation.entry (c k) n0 M f) n) :
    ∀ jrq ∈ [(6, 11, 1), (10, 12, 2)], ∀ e ∈ Fo.bufs, e.param = jrq.2.2 → ∀ cb,
      Kernel.argBlock offFn args e.param = some cb →
      (Cond.ok (.node jrq.1)).Holds
        (((Valuation.roundWith false offL.h offL.H offL.B)^[n]
          (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E
            (Valuation.entry (c k) n0 M f))).intoWith false offL.h offL.H)
        (vals (((Valuation.roundWith false offL.h offL.H offL.B)^[n]
          (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E
            (Valuation.entry (c k) n0 M f))).intoWith false offL.h offL.H) offS49.nodes) := by
  intro jrq hjrq e he hq cb hcb
  obtain ⟨-, hPr, hfn', hE, -, hregs⟩ := Kernel.start_entry h hk hf M n0
  have hA : ∀ r q w, Kernel.paramOf offFn r = some q → ((offFn).params[q]?.map (·.ty)) =
      some (.int w) → ∃ x : BitVec w, args[q]? = some (.bits w x) ∧
        (Valuation.entry (c k) n0 M f).regs r = some (.bits w x) := by
    intro r q w hq' ht
    obtain ⟨x, hx1, hx2⟩ := Kernel.Foot.Pre.ints_regs hPre hI h hk hf rfl r q w hq' ht
    exact ⟨x, hx1, by rw [hregs]; exact hx2⟩
  have hrq : (jrq.2.1, jrq.2.2) ∈ [(11, 1), (12, 2)] := by
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hjrq ⊢
    rcases hjrq with rfl | rfl <;> simp
  obtain ⟨hb, hph, hEk, ho, hx, hal⟩ := off_headBase _ hrq
  rw [← hq] at hb
  have hjr : (jrq.1, jrq.2.1) ∈ [(6, 11), (10, 12)] := by
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hjrq ⊢
    rcases hjrq with rfl | rfl <;> simp
  exact off_roundGep hv hPr hfn' hE hA hw hR hPre _ hjr e he cb hcb
    (Kernel.Foot.entry_shape hPre h hM he hcb (c k) n0 f)
    (Kernel.Foot.head_base hPre h hk hf hM hT n0 false ho hx hal he hcb hb hph hEk)

/-- The last block of `off`'s path in (a notation for `Kernel.inLast offCF.1`). -/
local notation "lastO" => Kernel.inLast (Prod.fst offCF)

/-- **The round's buffers at `off`, at every thread's entry and round**: for every footprint `Fo`
of `Kernel.footLoopOf` at `off`, the flag off and fuel 40 (`h`), arguments and memory of
`Fo.Pre` whose integer arguments are words (`hI`), valid launch `La`, start `(g, c)` (`hs`),
thread `k` of `g` with frame `f`, memory `M`, step count `n0`, walk of the path in from the
thread's entry valuation `V` on `M` and count `n` below the trip count below which the rounds ran:
`Kernel.RoundBufsOut` at the head after `n` rounds, at `Fo`'s round buffers
(`Kernel.roundBufs_foot`, its tests decided by the kernel, the integer registers from
`Kernel.Foot.Pre.ints_regs`, the pins' words from `Kernel.pins_words` at a decided width test).
The walk and `Kernel.RoundsBefore` stay premises. For this kernel, at every launch and thread. -/
theorem off_roundBufsFoot {Fo : Kernel.Foot} (h : Kernel.footLoopOf offP offFn false 40 = some Fo)
    {La : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat}
    {g : Grid} {c : Nat → Ctx} (hPre : Fo.Pre offFn Nightly.naiveOffNew.prog.layout args m)
    (hI : Kernel.IntArgs offFn args) (hv : La.Valid)
    (hs : Grid.start offP offFn La args m ch oracle = .ok (g, c))
    {k : Nat} (hk : k < g.threads.size) {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (M : Mem) (n0 : Nat)
    (hw : WalkWith false (Valuation.entry (c k) n0 M f)
      ((offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E))
    {n : Nat} (hR : Kernel.RoundsBefore false offFn offCF.1 offL (Valuation.entry (c k) n0 M f) n)
    (hn : n < offCF.2.trip.eval args) :
    ∃ w, Kernel.ctrWidth offFn offCF.2 = some w ∧
      Kernel.RoundBufsOut offP offFn false offCF.1 offCF.2 offL (Valuation.entry (c k) n0 M f)
        ((Valuation.roundWith false offL.h offL.H offL.B)^[n]
          (Valuation.roundWith false offCF.1.l offCF.1.S offCF.1.E
            (Valuation.entry (c k) n0 M f))) w args
        (Kernel.loopPins offP offFn 40 offCF.1 offL) 40
        (Kernel.loopBases offP offFn 40 offCF.1 offL) Fo.bufs.tail m := by
  obtain ⟨-, hPr, hfn', hE, -, hregs⟩ := Kernel.start_entry hs hk hf M n0
  have hA : ∀ r q w, Kernel.paramOf offFn r = some q → ((offFn).params[q]?.map (·.ty)) =
      some (.int w) → ∃ x : BitVec w, args[q]? = some (.bits w x) ∧
        (Valuation.entry (c k) n0 M f).regs r = some (.bits w x) := by
    intro r q w hq' ht
    obtain ⟨x, hx1, hx2⟩ := Kernel.Foot.Pre.ints_regs hPre hI hs hk hf rfl r q w hq' ht
    exact ⟨x, hx1, by rw [hregs]; exact hx2⟩
  have hC : offCF.1.E = [] ++ [(lastO.1, lastO.2.1, lastO.2.2)] := by decide +kernel
  obtain ⟨b, hb⟩ := List.length_eq_one_iff.1 (by decide +kernel : offL.B.length = 1)
  exact Kernel.roundBufs_foot h off_loopOf off_loops off_loopDec hb (by decide +kernel)
    (by decide +kernel) (by decide +kernel) (by decide +kernel) (by decide +kernel) hPr hfn' hA hw
    hC (Kernel.pins_words (d := 40) hv hPr hfn' hE hA hC (by decide +kernel) (by decide +kernel)
      (by decide +kernel)) hPre hR hn

-- `off` has a footprint at the flag off and fuel 40, so `off_roundBufsFoot`'s `h` is met, and
-- the header compares words of the counter's width (`hc`). A mutant: with each pin one bit
-- wider, `Kernel.pins_words`' width test `hpw` fails.
#guard (Kernel.footLoopOf offP offFn false 40).isSome &&
  Kernel.cmpW offL.H == Kernel.ctrWidth offFn offCF.2 &&
  !(((Kernel.loopPins offP offFn 40 offCF.1 offL).map fun e =>
    (e.1, { e.2 with width := e.2.width + 1 })).all fun e =>
      Kernel.stepW offP offFn 40 (Kernel.pathW offP offFn 40 (Kernel.paramW offFn) offCF.1.S [])
        lastO.2.2 e.1 == some e.2.width)

-- Mutants: node 7 of block 49 is the load, not a `getelementptr`; node 6 is not read from
-- register 12; and the round does not keep the counter's register 50, which a `phi` sets.
#guard Kernel.gepAt offFn offS49 7 == none && Kernel.gepAt offFn offS49 6 != some (12, .node 5) &&
  !Kernel.pinsKept offFn offL.H offL.B [(50, ())]

-- A mutant table: register 16 (the bound, a 64-bit word) at 32 bits is not what the path in
-- gives, and the round's `Kernel.pathW` does not keep it.
#guard !(([(16, 32)] : List (Nat × Nat)).all fun e =>
  Kernel.pathW offP offFn 40 (Kernel.paramW offFn) offCF.1.S offCF.1.E e.1 == some e.2)

-- Without the counter's width, the round's nodes reading the counter have none.
#guard ([0, 1, 2, 3].all fun j => (Kernel.regW offP offFn (Kernel.stepW offP offFn 40
  (fun r => offT.lookup r) offL.H) offS49 40 (.node j)).isNone)

-- The same decided pieces at e009eac9: its path in gives the table, its round keeps it, its
-- header compares 64-bit words, its round block's integer nodes 0-3 and 6-8 (of 13) have
-- widths, and nodes 4 and 9 are `getelementptr`s from registers 11 and 12, which the round
-- keeps, by nodes 3 and 8 (`Kernel.round_word`'s and `Kernel.round_gep`'s decided premises).
#guard match Kernel.splitOf naiveSm100.prog naiveSm100.fn_0 with
  | some (C, F, L, _) =>
    let fn := naiveSm100.fn_0
    let t := Kernel.loopW naiveSm100.prog fn 40 C (Kernel.roundRegs L)
    let S := (L.B.head?.map (·.2.2)).getD L.H
    let rw := Kernel.stepW naiveSm100.prog fn 40 (fun r => if r = F.ctr then some 64 else
      t.lookup r) L.H
    t.all (fun e => Kernel.pathW naiveSm100.prog fn 40 (Kernel.paramW fn) C.S C.E e.1 ==
        some e.2) &&
      Kernel.roundW naiveSm100.prog fn 40 t L.H L.B && Kernel.cmpW L.H == some 64 &&
      Kernel.ordered S && S.nodes.length == 13 &&
      (List.range 13).filter (fun j => (Kernel.regW naiveSm100.prog fn rw S 40 (.node j)).isSome)
        == [0, 1, 2, 3, 6, 7, 8] &&
      (List.range 13).filterMap (Kernel.gepAt fn S) == [(11, .node 3), (12, .node 8)] &&
      Kernel.gepAt fn S 4 == some (11, .node 3) && Kernel.gepAt fn S 9 == some (12, .node 8) &&
      Kernel.pinsKept fn L.H L.B [(11, ()), (12, ())]
  | none => false

end MojoProofTest.FootEntry
