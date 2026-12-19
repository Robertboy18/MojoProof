import MojoProof.Kernels.FootLoopOut
import MojoProofTest.FootLoopJoin

/-!
# Tests of the reader of a counted loop's footprint whose rounds only load

MojoProof/Kernels/FootLoopFoot.lean at the contract-off naive matrix product's newer build
(`MojoProofTest.Nightly.naiveOffNew`, the build `off` of MojoProofTest/FootLoopJoin.lean), one
kernel: the instances of the reader, not a count over kernels.

* `off_ctrWidth`, `off_bases`, `off_pins`: the counter is 64 bits wide; the base pins are
  registers 12, 11 and 10 (parameters 2, 1 and 0), `basesO`'s two of them and the output's; the
  bound pins include registers 26 and 37 at `pinsO`'s widths, the pins
  MojoProofTest/FootLoopJoin.lean wrote by hand, now read.
* `off_round`: `Kernel.roundBufs` reads the round's two loads as reads of parameters 1 and 2.
* `offX_first`: `Kernel.loopOf_exit_first` at thread 0 at `memR`, its `hX` decided.
* `storeL_refused`: the round's header with a store added is refused (`Kernel.roundAcc` reads no
  store).
* `off_covers`, `off_loads`: `Kernel.roundBufs_covers` at `off`'s round, and by
  `Kernel.roundAcc_some` each effect of its header a load.
* `off_step`: `Kernel.roundBufs_step` at thread 0's head: the rounds keep the memory's blocks.
* `bsO`, `off_bsO`, `footO`, `footO_pre`: the round's buffers at `off_cell_round`'s pins, and a
  footprint of them whose premises hold at `argsN` and `memR`.
* `off_dests`, `off_latch`, `off_regs_into`: at thread 0 at every round below the trip count,
  `Kernel.roundDests_loop` (the round's exits from the rounds before it), the latch's add
  (`Kernel.ctr_succ_sTrip`) and the parameters at the round block (`Kernel.loop_regs_into`).
* `off_full`: `Kernel.roundBufs_full` at thread 0 at every round below the trip count, every
  premise proved: the memory half and each load's address a cell of its buffer's block, at every
  block of the round. A mutant: a footprint of `bsO`'s first buffer alone covers no read of
  parameter 2.
* `inO`, `off_smax`, `off_inObls`: the path into the loop; its trip count's `smax` is a node
  `Kernel.total` accepts, and `Kernel.pathObls` accepts every obligation of the path at the loop's
  three buffers. The mutant `inMix_refused`: a maximum of words of two widths is refused.
* `offX_store_index`: where the path out stops, the store's index `row * 50257 + col` has no key
  `Kernel.indexKey` reads.
* `off_guardParts`: the path in's guard, an `or` as `select c, true, d` taken false, splits
  into its two comparisons taken false (`Kernel.andParts`).
* `off_guardCnt`: the split reaches the count route: `Kernel.guardCnt` bounds row by `M` at the
  part `row ≥ M`, where the guard itself bounds nothing.
* `offX_store_value`: where the path out stops at the stored value: the store's value is the
  header's accumulator `phi`, which `Kernel.defV` does not read, so `Kernel.pathStores` refuses
  the path out.
* `off_loopAccs`, `offX_store_acc`: MojoProof/Kernels/FootLoopOut.lean's reader keeps that
  `phi` (register 52, a `float`) as a float the header carries, and with it as a float of the
  path's start `Kernel.pathStoresAt` accepts the path out after the header; the same register
  read as a `double`, or no float at all, is still refused.
-/

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProofTest.FootLoopEval MojoProofTest.FootTrip MojoProofTest.FootLoopJoin

namespace MojoProofTest.FootLoopFoot

/-- `off`'s program (a notation, not a second definition of `Nightly.naiveOffNew.prog`). -/
local notation "offP" => Nightly.naiveOffNew.prog
/-- `off`'s kernel (a notation for `Nightly.naiveOffNew.fn_0`). -/
local notation "offFn" => Nightly.naiveOffNew.fn_0

/-- The fuel the reader reads `off` at: the chain's path in and the round's blocks, and 40. -/
def fuelO : Nat := offCF.1.E.length + offL.B.length + 40

/-- The counter `%47` is a 64-bit word. -/
theorem off_ctrWidth : Kernel.ctrWidth offFn offCF.2 = some 64 := by decide +kernel

/-- The base pins read off the path into the loop: registers 12, 11 and 10, parameters 2, 1 and
0's buffers, `basesO`'s two and the output's. -/
theorem off_bases : Kernel.loopBases offP offFn fuelO offCF.1 offL = [(12, 2), (11, 1), (10, 0)] := by
  decide +kernel

/-- The bound pins read off the path into the loop include registers 26 and 37 at `pinsO`'s
widths (32 bits, not exact), among the 26 registers `Kernel.idxUb` bounds there. -/
theorem off_pins : ((Kernel.loopPins offP offFn fuelO offCF.1 offL).filter (·.1 ∈ [26, 37])).map
      (fun p => (p.1, p.2.width, p.2.exact)) = [(37, 32, false), (26, 32, false)] ∧
    (Kernel.loopPins offP offFn fuelO offCF.1 offL).length = 26 := by
  decide +kernel

/-- **The round's reads**: `Kernel.roundBufs` from no buffer reads the round's loads as reads of
parameters 1 and 2, none written. -/
theorem off_round :
    ((Kernel.roundBufs offP offFn fuelO offCF.2 64 (Kernel.loopBases offP offFn fuelO offCF.1 offL)
      (Kernel.loopPins offP offFn fuelO offCF.1 offL) offL []).map
        (·.map fun e => (e.param, e.reads, e.writes))) = some [(1, true, false), (2, true, false)] := by
  decide +kernel

/-- **The header's exit at the trip count goes to the path out's first block**, at thread 0 at
`memR`: `Kernel.loopOf_exit_first` with `FootLoopJoin.offX_dest`'s premises, its `hX` decided. -/
theorem offX_first : offL.H.exit.dest ((Valuation.roundWith false offL.h offL.H offL.B)^[2] V₀R)
      (vals ((Valuation.roundWith false offL.h offL.H offL.B)^[2] V₀R) offL.H.nodes) =
    some ((offL.X.head?.map (·.1)).getD offL.h) :=
  Kernel.loopOf_exit_first off_loopOf off_loops rfl offR_B off_E offR_A offR_in.1 offR_in.2
    offR_rounds (by rw [offR_trip]; rfl) (by decide +kernel)

/-- `offL` with a store of the literal 0 through the null pointer added to its header's
effects. -/
def storeL : LoopSeg := { offL with H := { offL.H with effs := offL.H.effs ++ [.store 0 0 (.int 32 0) .null] } }

/-- **A round that stores is refused**: `Kernel.roundBufs` reads `storeL` as `none`. -/
theorem storeL_refused : Kernel.roundBufs offP offFn fuelO offCF.2 64 [] [] storeL [] = none := by
  decide +kernel

/-- **`Kernel.roundBufs_covers` at `off`**: `Kernel.roundBufs` reads `off`'s round as some `bs'`,
and `bs'` covers the buffer `Kernel.roundAcc` reads of each effect of each block of the round. -/
theorem off_covers : ∃ bs', Kernel.roundBufs offP offFn fuelO offCF.2 64
      (Kernel.loopBases offP offFn fuelO offCF.1 offL) (Kernel.loopPins offP offFn fuelO offCF.1 offL)
      offL [] = some bs' ∧
    ∀ ps₁ b ps₂, (offL.h, offL.dh, offL.H) :: offL.B = ps₁ ++ b :: ps₂ → ∀ ef ∈ b.2.2.effs, ∃ a,
      Kernel.roundAcc offP offFn fuelO offCF.2 64 (Kernel.loopBases offP offFn fuelO offCF.1 offL)
        (Kernel.loopPins offP offFn fuelO offCF.1 offL) (Kernel.guardsTo [] [] b.1 ps₁)
        (b.2.2 :: (ps₁.map (·.2.2)).reverse) ef = some a ∧ ∃ e ∈ bs', a.Covers e := by
  obtain ⟨bs', h⟩ := Option.isSome_iff_exists.1 (by decide +kernel :
    (Kernel.roundBufs offP offFn fuelO offCF.2 64 (Kernel.loopBases offP offFn fuelO offCF.1 offL)
      (Kernel.loopPins offP offFn fuelO offCF.1 offL) offL []).isSome = true)
  exact ⟨bs', h, (Kernel.roundBufs_covers h).2⟩

/-- **The header's effects are loads** (`Kernel.roundAcc_some` at `off_covers`): each effect of
`off`'s header is a `load`. -/
theorem off_loads : ∀ ef ∈ offL.H.effs, ∃ lbl pc p, ef = .load lbl pc p := by
  intro ef hef
  obtain ⟨_, _, hc⟩ := off_covers
  obtain ⟨_, ha, _⟩ := hc [] (offL.h, offL.dh, offL.H) offL.B rfl ef hef
  obtain ⟨lbl, pc, p, _, _, _, _, _, _, he, _⟩ := Kernel.roundAcc_some ha
  exact ⟨lbl, pc, p, he⟩

/-- **`Kernel.roundBufs_step` at `off`**: at thread 0's head at `memR` (`V₀R`), after every
number `n` of rounds the memory has `V₀R`'s blocks and next number, and the entry memory of the
last block of every prefix of the round's body from there has the shape of `V₀R`'s at every
block. -/
theorem off_step (n : Nat) :
    ((Valuation.roundWith false offL.h offL.H offL.B)^[n] V₀R).mem.blocks = V₀R.mem.blocks ∧
      ((Valuation.roundWith false offL.h offL.H offL.B)^[n] V₀R).mem.next = V₀R.mem.next ∧
      ∀ qs, qs <+: offL.B → ∀ S : Nat → Prop, V₀R.mem.SameShape S
        (((Valuation.roundWith false offL.h offL.H offL.B)^[n] V₀R).lastWith false offL.h
          offL.H qs).1.mem := by
  obtain ⟨_, h, _⟩ := off_covers
  obtain ⟨h1, h2, h3, -⟩ := Kernel.roundBufs_step h false V₀R n
  exact ⟨h1, h2, h3⟩

/-- The round's buffers at `off_cell_round`'s fuel 40, base pins `basesO` and bound pins `pinsO`,
from no buffer (`Kernel.roundBufs`; the kernel decides it is some). -/
def bsO : List Kernel.FootBuf :=
  (Kernel.roundBufs offP offFn 40 offCF.2 64 basesO pinsO offL []).get (by decide +kernel)

/-- `Kernel.roundBufs` reads `off`'s round at `pinsO` as `bsO`. -/
theorem off_bsO : Kernel.roundBufs offP offFn 40 offCF.2 64 basesO pinsO offL [] = some bsO :=
  (Option.some_get _).symm

-- `bsO` reads parameters 1 and 2, as `off_round` at the reader's pins.
#guard bsO.map (fun e => (e.param, e.reads, e.writes)) == [(1, true, false), (2, true, false)]

/-- A footprint of the round's buffers `bsO`: no scalar, every launch, no map. -/
def footO : Kernel.Foot := { bufs := bsO, scalars := [], launch := fun _ => true, maps := [] }

/-- **A caller of `footO`**: `NaiveThread.argsN` and `memR` meet every field of
`Kernel.Foot.Pre`, by `Kernel.Foot.pre?_sound` at the test `pre?` evaluated and `memR`'s
`Mem.FreeAbove`, as `footR_pre`. -/
theorem footO_pre : footO.Pre offFn (offP).layout NaiveThread.argsN memR :=
  Kernel.Foot.pre?_sound (Mem.alloc_freeAbove (Mem.alloc_freeAbove (Mem.alloc_freeAbove
    Mem.empty_freeAbove _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _) _ _ _ _ _ _ _ _ _)
    (by decide +kernel)

/-- Thread 0's head after `n` rounds at `memR`. -/
def Vn (n : Nat) : Valuation := (Valuation.roundWith false offL.h offL.H offL.B)^[n] V₀R

/-- **`Kernel.roundBufs_full` at `off`, at every round**: at thread 0 of the launch on one thread
at `NaiveThread.argsN` and `memR`, the flag off, for every `n` below the trip count (`K = 2`),
with every premise proved (`off_cell_round`'s, round `n`'s from `offR_rounds`, `off_bsO` and
`footO_pre`, `footO` covering `bsO` by `Kernel.FootBuf.Covers.refl`, the flag off agreeing with
itself): the memory at the head `Vn n` has `V₀R`'s blocks and next number, the round's body keeps
every block's shape, and each effect of every block of the round (the header and block 49) is a
load whose buffer `bsO` covers, whose parameter names a block `k`, and whose pointer is a
one-index `getelementptr` with each index value a 64-bit word at an offset below the buffer's
extent at `argsN`, and the pointer into block `k` at that offset when its base is the block's
pointer and `memR` has block `k`'s shape there. For this program, launch, memory, address choice
and oracle only. -/
theorem off_full (n : Nat) (hn : n < offCF.2.trip.eval NaiveThread.argsN) :
    (Vn n).mem.blocks = V₀R.mem.blocks ∧ (Vn n).mem.next = V₀R.mem.next ∧
      (∀ qs, qs <+: offL.B → ∀ R : Nat → Prop,
        V₀R.mem.SameShape R ((Vn n).lastWith false offL.h offL.H qs).1.mem) ∧
      ∀ ps₁ bk ps₂, (offL.h, offL.dh, offL.H) :: offL.B = ps₁ ++ bk :: ps₂ →
      ∀ l ds S qs, (l, ds, S) :: qs = ps₁ ++ [(bk.1, bk.2.1, { bk.2.2 with exit := .ret })] →
      ∀ ef ∈ bk.2.2.effs, ∃ lbl pc p res t sp pv al md a,
        ef = .load lbl pc p ∧
        (offFn).stmtAt lbl pc = some ⟨res, .load false t (.mk (.ptr sp) pv) al, md⟩ ∧
        Kernel.accLoop offP offFn 40 offCF.2 64 basesO pinsO (Kernel.guardsTo [] [] bk.1 ps₁)
          (bk.2.2 :: (ps₁.map (·.2.2)).reverse) (md.any (·.1 == "invariant.load")) t sp al p =
            some a ∧ (∃ e ∈ bsO, a.Covers e) ∧
        ∃ k ctx₁ glbl gpc base idx res' fl src pv' ix md',
          Kernel.argBlock offFn NaiveThread.argsN a.param = some k ∧
          Kernel.nodeOf 40 (Kernel.retHead (bk.2.2 :: (ps₁.map (·.2.2)).reverse)) p =
            some (ctx₁, .gep glbl gpc base idx) ∧
          (offFn).stmtAt glbl gpc = some ⟨res', .gep fl src (.mk (.ptr a.space) pv') [ix], md'⟩ ∧
          ∀ qs₁, qs₁ <+: qs → (((l, ds, S) :: qs₁).map (·.2.2)).reverse = ctx₁ →
            ∀ x, idx.eval ((Vn n).lastWith false l S qs₁).1
              (vals ((Vn n).lastWith false l S qs₁).1
                ((Vn n).lastWith false l S qs₁).2.2.nodes) = .ok x →
              ∃ b : BitVec 64, x = .bits 64 b ∧
                b.toNat * (offP).layout.size src < a.extent.eval NaiveThread.argsN ∧
              (base.eval ((Vn n).lastWith false l S qs₁).1
                  (vals ((Vn n).lastWith false l S qs₁).1
                    ((Vn n).lastWith false l S qs₁).2.2.nodes) = .ok (.ptr ⟨k, 0⟩) →
                memR.SameShape (· = k) ((Vn n).lastWith false l S qs₁).1.mem →
                (SNode.gep glbl gpc base idx).eval ((Vn n).lastWith false l S qs₁).1
                  (vals ((Vn n).lastWith false l S qs₁).1
                    ((Vn n).lastWith false l S qs₁).2.2.nodes) =
                    .ok (.ptr ⟨k, ((b.toNat * (offP).layout.size src : Nat) : Int)⟩)) := by
  obtain ⟨h1, h2, h3, h4⟩ := Kernel.roundBufs_full off_loopOf off_loops rfl rfl offR_B off_E
    offR_A offR_in.1 offR_in.2 n (fun i hi => offR_rounds i (lt_trans hi hn)) off_C hgR hpeO hwR
    offR_flag hkO (by decide +kernel) (by decide +kernel) off_bsO footO_pre
    (fun x hx => ⟨x, hx, .refl x⟩) rfl (offR_rounds n hn).1 hn
  exact ⟨h1, h2, h3, fun ps₁ bk ps₂ hs l ds S qs hq =>
    h4 ps₁ bk ps₂ hs l ds S qs hq fun _ _ => ⟨fun _ => rfl, fun _ _ _ _ => rfl, rfl⟩⟩

/-- **The exits `Kernel.roundBufs_dests` reads, at `off`, at every round**: at thread 0 of the
launch on one thread at `NaiveThread.argsN` and `memR`, the flag off, for every `n` below the
trip count, `Kernel.roundDests_loop` at the round's one block from the rounds before `n`
(`offR_rounds`): along the round's path to each of its blocks, each block's exit goes to the
next. Round `n`'s own walk is not used. For this program, launch, memory, address choice and
oracle only. -/
theorem off_dests (n : Nat) (hn : n < offCF.2.trip.eval NaiveThread.argsN) :
    ∀ ps₁ bk ps₂, (offL.h, offL.dh, offL.H) :: offL.B = ps₁ ++ bk :: ps₂ →
      ∀ l ds S qs, (l, ds, S) :: qs = ps₁ ++ [(bk.1, bk.2.1, { bk.2.2 with exit := .ret })] →
      ∀ qs' y, qs' ++ [y] <+: qs →
        ((Vn n).lastWith false l S qs').2.2.exit.dest ((Vn n).lastWith false l S qs').1
          (vals ((Vn n).lastWith false l S qs').1 ((Vn n).lastWith false l S qs').2.2.nodes) =
            some y.1 := by
  obtain ⟨b, hb⟩ := List.length_eq_one_iff.1 (by decide +kernel : offL.B.length = 1)
  exact Kernel.roundDests_loop off_loopOf off_loops rfl offR_B off_E offR_A offR_in.1 offR_in.2 n
    (fun i hi => offR_rounds i (lt_trans hi hn)) hb hn

/-- **The latch's add at `off`, at every round**: for every `n` below the trip count at
`NaiveThread.argsN`, the counter's 64-bit word of `n` plus 1 with no flags (`off`'s increment,
`wrapsOnly`) is the word of `n + 1`, and its unsigned and signed values are `n + 1`: the trip is
`Kernel.sTrip 5 32` (`off_loop`), below `2 ^ 31` (`Kernel.ctr_succ_sTrip`,
`Kernel.intBin_add_wrap`). For this program and these arguments only. -/
theorem off_latch (n : Nat) (hn : n < offCF.2.trip.eval NaiveThread.argsN) :
    intBin 64 .add {} (.bits 64 (BitVec.ofNat 64 n)) (.bits 64 1) =
        .ok (.bits 64 (BitVec.ofNat 64 (n + 1))) ∧
      (BitVec.ofNat 64 (n + 1)).toNat = n + 1 ∧ (BitVec.ofNat 64 (n + 1)).toInt = n + 1 := by
  rw [off_loop.2.2] at hn
  obtain ⟨h1, h2, h3⟩ := Kernel.ctr_succ_sTrip (w := 64) (by decide) (by decide) hn
  exact ⟨(Kernel.intBin_add_wrap rfl rfl _ _).trans (by rw [h1]), h2, h3⟩

/-- **The parameters at `off`'s round block, at every round**: at thread 0 of the launch on one
thread at `NaiveThread.argsN` and `memR`, the flag off, for every count `n` and every register
naming an integer parameter of `off`, the register holds its argument at the entry of the block
the header exits to after `n` rounds (`Kernel.loop_regs_into` from `offR_A`). For this program,
launch, memory, address choice and oracle only. -/
theorem off_regs_into (n : Nat) : ∀ r q w, Kernel.paramOf offFn r = some q →
    ((offFn).params[q]?.map (·.ty)) = some (.int w) →
    ∃ x : BitVec w, NaiveThread.argsN[q]? = some (.bits w x) ∧
      ((Vn n).intoWith false offL.h offL.H).regs r = some (.bits w x) := by
  intro r q w hq ht
  obtain ⟨x, hx1, hx2⟩ := offR_A r q w hq ht
  exact ⟨x, hx1, Kernel.loop_regs_into rfl (by decide +kernel) (by decide +kernel) n hq hx2⟩

-- A mutant cover: a footprint without `bsO`'s read of parameter 2 covers no buffer of `bsO` at
-- parameter 2, so `hcvF` fails there (the kernel decides it).
#guard !(bsO.all fun x => (bsO.take 1).any fun e => decide (x.param = e.param))

/-- info: 'MojoProof.Sym.Kernel.roundBufs_full' depends on axioms: [propext, Classical.choice, Quot.sound] -/
#guard_msgs in
#print axioms Kernel.roundBufs_full

/-- The path into `off`'s loop: the chain's first block and the blocks to the header. -/
def inO : List (Nat × List Cond × Summary) := (offCF.1.l, offCF.1.ds, offCF.1.S) :: offCF.1.E

/-- **The trip count's `smax` evaluates**: node 9 of the path in's first block, `smax(sext K, 0)`,
is a maximum of two 64-bit defined words, which `Kernel.total` accepts at the kernel's `noundef`
integer parameters (`Kernel.defArgs`). -/
theorem off_smax : offCF.1.S.nodes[9]? = some (.minmax true true (.node 8) (.int 64 0)) ∧
    Kernel.total offP offFn (inO.length + 1) (Kernel.defArgs offFn) [offCF.1.S] (.node 9) = true := by
  decide +kernel

/-- **The path in's obligations hold**: `Kernel.pathObls` accepts every obligation of `inO`'s
blocks at the kernel's `noundef` integer parameters and the loop's three buffers (parameters 0, 1
and 2, `off_bases`), its trip count's `smax` among them (`off_smax`). -/
theorem off_inObls :
    Kernel.pathObls offP offFn (inO.length + 1) (Kernel.defArgs offFn) [0, 1, 2] [] inO = true := by
  decide +kernel

/-- `inO`'s first block with node 9 the maximum of a 64-bit and a 32-bit word. -/
def inMix : List (Nat × List Cond × Summary) :=
  (offCF.1.l, offCF.1.ds, { offCF.1.S with
    nodes := offCF.1.S.nodes.set 9 (.minmax true true (.node 8) (.int 32 0)) }) :: offCF.1.E

/-- **A maximum of words of two widths is refused**: at `inMix`, `Kernel.total` refuses node 9
and `Kernel.pathObls` the path. -/
theorem inMix_refused :
    Kernel.total offP offFn (inMix.length + 1) (Kernel.defArgs offFn)
        [(inMix.head?.map (·.2.2)).getD default] (.node 9) = false ∧
      Kernel.pathObls offP offFn (inMix.length + 1) (Kernel.defArgs offFn) [0, 1, 2] [] inMix =
        false := by
  decide +kernel

/-- **Where the path out stops**: the path out's store's pointer, register 40 at the header after
`ctxO`, is node 33 of the path in's first block, a `getelementptr` of the output's base (node 3)
at node 32, `sext (add i32 (row * 50257) (trunc col))`; that index has no key `Kernel.indexKey`
reads, so no guard bounds it (`Kernel.guardCnt`) and `Kernel.accOf` reads no access of the store
(a store has no bounded-index reading). -/
theorem offX_store_index :
    Kernel.nodeOf 40 (offL.H :: ctxO) (.reg 40) = some ([offCF.1.S], .gep 6 33 (.node 3) (.node 32)) ∧
      Kernel.indexKey offP offFn 40 [offCF.1.S] (.node 32) = none := by
  decide +kernel

/-- **The path in's guard splits into its two comparisons**: the first block's exit tests node 36,
`select (row ≥ M), true, (col ≥ N)`, and the path in takes it false; `Kernel.andParts` splits it
into `row ≥ M` (node 34) and `col ≥ N` (node 35), each taken false, in the block's context. -/
theorem off_guardParts : offCF.1.S.exit = .cond (.node 36) 44 45 ∧
    Kernel.andParts 40 ([offCF.1.S], .node 36, false) =
      [([offCF.1.S], .node 34, false), ([offCF.1.S], .node 35, false)] := by
  decide +kernel

/-- **The split guard reaches the count route**: under the path in's guard, node 36 taken false,
`Kernel.guardCnt` reads row (node 17, the 64-bit global index along `x`) as a 4-byte cell of the
global space below `M` (parameter 3, a 32-bit word below `2 ^ 31`), at the guard's part `row ≥ M`
(node 34, `Kernel.guardParts`); the guard itself, the `or`, bounds no key (`Kernel.guardBound`). -/
theorem off_guardCnt :
    Kernel.guardCnt offP offFn 40 [([offCF.1.S], .node 36, false)] 1 4 [offCF.1.S] (.node 17) =
      some (.word 3, some ⟨3, 32, 2 ^ 31⟩) ∧
    ((Kernel.indexKey offP offFn 40 [offCF.1.S] (.node 17)).bind fun kt =>
      [([offCF.1.S], .node 36, false)].findSome? (Kernel.guardBound offFn 40 kt.2 kt.1)) =
        none := by
  decide +kernel

/-- **Where the path out stops at the stored value**: the path out's first block (block 54) stores
register 52 through register 40, the next block stores nothing; register 52 is set by the
header's `phi float [0.0, %45], [%51, %49]`, the accumulator, which no node of the path's
context gives (`Kernel.nodeOf` reads none), so `Kernel.defV` refuses it as a `float` and
`Kernel.pathStores` the path out after the header. -/
theorem offX_store_value :
    offL.X.map (·.2.2.effs) = [[.store 54 0 (.reg 52) (.reg 40)], []] ∧
      ((Nightly.naiveOffNew.fn_0.blocks.find? (·.label == offL.h)).any fun b =>
        (b.stmts.toList.filter (·.res == some 52)).map (·.inst : Stmt → Inst) matches
          [Inst.phi (Ty.fp .float) [(Value.float (.dec false "0" "000000" 0), 45),
            (Value.loc 51, 49)]]) ∧
      (Kernel.nodeOf 40 ((offL.X.head?.map (·.2.2)).getD default :: offL.H :: ctxO)
        (.reg 52)).isNone ∧
      Kernel.defV offP offFn 40 (Kernel.defArgs offFn)
        ((offL.X.head?.map (·.2.2)).getD default :: offL.H :: ctxO) (.fp .float) (.reg 52) =
        false ∧
      Kernel.pathStores offP offFn 40 (Kernel.defArgs offFn) (offL.H :: ctxO) offL.X = false := by
  decide +kernel

/-- **The accumulator the header carries**: `Kernel.loopAccs` with the word reader of
`Kernel.defV` (`Kernel.wordR` at `Kernel.defArgs`) keeps the header's float `phi` register 52:
after the path into the loop its incoming value is the constant `0.0`, and after a round with
register 52 as a float of the round's start it is register 51, `fadd float %52, (fmul (load)
(load))`. -/
theorem off_loopAccs :
    Kernel.headFloats offFn offL.h = [(52, .float)] ∧
      Kernel.loopAccs offFn 40 (Kernel.wordR offP offFn 40 (Kernel.defArgs offFn)) offCF.1 offL =
        some [(52, .float)] := by
  decide +kernel

/-- **The stored accumulator accepted**: with register 52 a `float` of the path's start (the head
after the rounds, `Kernel.accs_loop`), `Kernel.pathStoresAt` accepts the path out after the
header; read as a `double`, or with no float of the start (`Kernel.pathStores`,
`offX_store_value`), it refuses it. -/
theorem offX_store_acc :
    Kernel.pathStoresAt offP offFn 40 (Kernel.defArgs offFn) true [(52, .float)] [offL.H] offL.X =
        true ∧
      Kernel.pathStoresAt offP offFn 40 (Kernel.defArgs offFn) true [(52, .double)] [offL.H] offL.X =
        false ∧
      Kernel.pathStores offP offFn 40 (Kernel.defArgs offFn) [offL.H] offL.X = false := by
  decide +kernel

end MojoProofTest.FootLoopFoot
