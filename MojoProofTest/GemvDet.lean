import MojoProofTest.GemvSound
import MojoProofTest.GemvObs
import MojoProof.Kernels.ApartKeys
import MojoProof.Tile.Reobs
import MojoProof.Sem.Slots

/-!
# gemv_kernel's output rows in the blocks, and on a separated memory

MojoProofTest/GemvSound.lean's `GemvDet.kernel_det` states gemv_kernel's output rows (`gemv`,
MojoProofTest/SymLane.lean, gemv_kernel float32 `b79a852b`): at every address choice and oracle
family `oracle`, output row `i` loads as `rowVal oracle A v i`, the kernel's rounded sum (each
lane's strided loop from `+0`, then the warp's five butterfly rounds). This file states it in the
blocks and runs it at a caller's memory whose blocks are apart.

* `kernel_cells`: `kernel_det` for the observation of the blocks (`Kernel.reobs`): at every
  address choice, cell `i` of the output block holds `rowVal oracle A v i` for each row `i < M`
  (`Tile.Cells`, an equation per output cell);
* `memAt`, `memAt_caller`, `sepMem`, `slotsSep`: a separated memory: the caller's memory of
  `GemvThread.mem` (`Mem.three`) with its three blocks at the generic addresses `2 ^ 44`,
  `2 ^ 44 + 64` and `2 ^ 44 + 128`, and the check that an address choice places each thread's
  three `alloca` slots at nonzero aligned addresses below `2 ^ 60`, apart from each other and
  from the caller's blocks (`slotsSep`);
* `sepSlots`, `sepCheck`, `sepCheck_one`, `apartSep`, `cellsSep`: the blocks at the end of every
  complete run on `sepMem` at `Kernel.SepChoice` and the oracle family 0 pass `Kernel.Apart`
  (`apartSep`): every block of such a run is the start's or one of the 64 threads' 3 `alloca`
  slots (`Grid.start_reach_keys`, MojoProof/Sem/Slots.lean), whose fields `Mem.runKeys` lists,
  and the list passes the check (`sepCheck`, `Kernel.keysApart` decided; it fails at the choice 1
  everywhere, `sepCheck_one`; `Kernel.apart_of_keys`, MojoProof/Kernels/ApartKeys.lean).
  `cellsSep` is the witness of `kernel_cells` with the address check: some complete run there
  observes blocks whose output cells hold the rows' values and that pass `Kernel.Apart`.
* `obsSep_cells`: `sepMem`'s blocks pass `Kernel.Apart`, `Kernel.SepChoice` passes `slotsSep`
  (both decided), and at that choice and the oracle family 0 some complete run observes rows that
  are `rowVal`, and some observes blocks whose output cells hold them (`cellsSep`'s run);
  `obsSep`: the same without the blocks' run.

`slotsSep` is a property of the choice and the start memory, computed with the `alloca` step's
placement; `apartSep` is of every run at this launch, memory, choice and oracle, not of other
ones.
-/

namespace MojoProofTest.GemvDet

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.SymLane
open MojoProofTest.GemvLoop MojoProofTest.GemvShfl MojoProofTest.GemvLoopBfly
open MojoProofTest.GemvWarpRun MojoProofTest.GemvWarpWord MojoProofTest.GemvSound
open FloatLib.Floats.Formats.BinaryInterchange

/-! ## The output rows in the blocks -/

/-- **gemv_kernel's output rows are the kernel's rounded sums, in the blocks** (test of
gemv_kernel, at `kernel_det`'s premises, for every valid one-dimensional launch whose block's `x`
size 32 divides and whose warps cover the `M < 2 ^ 31` rows, sizes, buffers, binary32 matrix `A`
and vector `v` and oracle family `oracle`): at every address choice and the oracle family
`oracle`, gemv_kernel is sound (`Kernel.Sound`) for the observation of the blocks and the
relation `Tile.Cells gemv.prog.layout .float p0 M (rowVal oracle A v)`: for each row `i < M`, cell
`i` of the output block `p0` (`4 i` bytes in) holds `rowVal oracle A v i`. `kernel_det` observed
by the blocks (`Kernel.reobs`, `Tile.warpObs_cells`), then `Kernel.Sound.of_sig`. -/
theorem kernel_cells {L : Launch} {m : Mem} {M K p0 bA bV : Nat} {x4 : BitVec 32}
    (hC : m.Closed [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩, .bits 32 (BitVec.ofNat 32 M),
      .bits 32 x4, .bits 32 (BitVec.ofNat 32 K)])
    (hL : L.Valid) (hx : 32 ∣ L.block .x) (hby : L.block .y = 1) (hbz : L.block .z = 1)
    (hgy : L.grid .y = 1) (hgz : L.grid .z = 1)
    (hM : M < 2 ^ 31) (hK : K < 2 ^ 31) (hMK : M * K < 2 ^ 61)
    (hMx : M ≤ L.block .x / 32 * L.grid .x)
    {A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K]}
    {v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]}
    (hb0 : m.Buffer p0 (M * 4) 4 true) (hf0 : m.Fits gemv.prog.layout p0 (M * 4))
    (hbA : m.Buffer bA (M * K * 4) 4 false) (hbV : m.Buffer bV (K * 4) 4 false)
    (hfA : m.Fits gemv.prog.layout bA (M * K * 4)) (hfV : m.Fits gemv.prog.layout bV (K * 4))
    (hA : m.Holds gemv.prog.layout bA (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) A)
    (hV : m.Holds gemv.prog.layout bV (.fp .float) (Val.ofFloat .float)
      (rowMajor gemv.prog.layout (.fp .float) 0) v) (oracle : Nat → Nat → Nat) :
    Kernel.Sound gemv.prog gemv.fn_0 L [.ptr ⟨p0, 0⟩, .ptr ⟨bA, 0⟩, .ptr ⟨bV, 0⟩,
      .bits 32 (BitVec.ofNat 32 M), .bits 32 x4, .bits 32 (BitVec.ofNat 32 K)] m
      (fun _ ω => ω = oracle) (fun m => some m.blocks)
      (Tile.Cells gemv.prog.layout .float p0 M (rowVal oracle A v)) :=
  Kernel.Sound.of_sig (fun _ _ h => congrArg some h)
    (Kernel.reobs hC.bytesIn (fun _ _ => GemvObs.warpObs_blocks) (fun _ _ h => congrArg some h)
      (kernel_det hC hL hx hby hbz hgy hgz hM hK hMK hMx hb0 hf0 hbA hbV hfA hfV hA hV oracle)
      fun _ _ hy hR => ⟨_, rfl, Tile.warpObs_cells hy hR⟩)

/-! ## A separated memory -/

/-- gemv_kernel's caller memory at address choices `a`, for every sizes, matrix `A` and vector
`v` of binary32 words: `Mem.three` at alignment 16 with `GemvThread.mem`'s sizes, flags and bytes
(blocks 1 and 2 read-only holding `A`'s and `v`'s bytes, block 3 a writable output of `M`
words), block `i + 1` at the address `a i * 16` in space 1 and in the generic space. A test
definition. -/
def memAt {M K : Nat} (A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K])
    (v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]) (a : Fin 3 → Nat) : Mem :=
  Mem.three gemv.prog.layout 16
    ![TorchLean.Shape.size [M, K] * gemv.prog.layout.size (.fp .float),
      TorchLean.Shape.size [K] * gemv.prog.layout.size (.fp .float),
      M * gemv.prog.layout.size (.fp .float)] ![true, true, false]
    ![tensorBytes gemv.prog.layout (.fp .float) (Val.ofFloat .float) A,
      tensorBytes gemv.prog.layout (.fp .float) (Val.ofFloat .float) v, []] a a

-- `GemvThread.mem` is `memAt` at the address choices 1, 2 and 3.
example {M K : Nat} (A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K])
    (v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]) :
    GemvThread.mem A v = memAt A v ![1, 2, 3] := rfl

/-- **The caller memory at address choices `a` meets gemv_kernel's memory premises** (test of
gemv_kernel's premises, for every sizes `M`, `K < 2 ^ 31` with `M K < 2 ^ 61`, matrix `A`, vector
`v` and address choices `0 < a i < 2 ^ 58`): `memAt A v a` meets `GemvThread.Caller` with the
output at block 3 and `A`, `v` at blocks 1 and 2. As `GemvThread.mem_caller` (`Mem.three_spec`
at alignment 16, which 4 divides, and `Mem.holds_alloc`). -/
theorem memAt_caller {M K : Nat} (hM : M < 2 ^ 31) (hK : K < 2 ^ 31) (hMK : M * K < 2 ^ 61)
    (A : TorchLean.Tensor (Model FloatTy.float.fmt) [M, K])
    (v : TorchLean.Tensor (Model FloatTy.float.fmt) [K]) {a : Fin 3 → Nat}
    (ha0 : ∀ i, 0 < a i) (ha : ∀ i, a i < 2 ^ 58) :
    GemvThread.Caller (memAt A v a) 3 1 2 M K A v := by
  have h4 : gemv.prog.layout.size (.fp .float) = 4 := rfl
  have hw0 : (gemv.prog.layout.ptr 0).1 = 64 := rfl
  have hw1 : (gemv.prog.layout.ptr 1).1 = 64 := rfl
  have hn : ∀ x : Model FloatTy.float.fmt, (Val.ofFloat .float x).NamesIn fun _ => False :=
    fun _ => by simp [Val.NamesIn, Val.ofFloat]
  have hn3 : ∀ i : Fin 3, (![M * K * 4, K * 4, M * 4] : Fin 3 → Nat) i < 2 ^ 63 := fun i => by
    fin_cases i <;> simp <;> omega
  have h := Mem.three_spec gemv.prog.layout 16
    ![TorchLean.Shape.size [M, K] * gemv.prog.layout.size (.fp .float),
      TorchLean.Shape.size [K] * gemv.prog.layout.size (.fp .float),
      M * gemv.prog.layout.size (.fp .float)] ![true, true, false]
    (I := ![tensorBytes gemv.prog.layout (.fp .float) (Val.ofFloat .float) A,
      tensorBytes gemv.prog.layout (.fp .float) (Val.ofFloat .float) v, []])
    (fun i p j hp => by
      fin_cases i <;> simp at hp
      exacts [tensorBytes_namesIn hn A p j hp, tensorBytes_namesIn hn v p j hp])
    (A := a) (G := a) (n := ![M * K * 4, K * 4, M * 4])
    (fun i => by fin_cases i <;> simp [TorchLean.Shape.size, h4])
    (fun i => by rw [hw1]; have := ha i; omega)
    (fun i => by rw [hw0]; have := ha i; have := hn3 i; omega)
    (fun i => by rw [hw0]; have := ha i; have := ha0 i; omega)
  have al : ∀ {q n : Nat} {w : Bool}, (memAt A v a).Buffer q n 16 w →
      (memAt A v a).Buffer q n 4 w :=
    fun ⟨b, hb, hs, hl, ho, hr, hn, ha, hg, h0, hz⟩ =>
      ⟨b, hb, hs, hl, ho, hr, hn, dvd_trans (by decide) ha, dvd_trans (by decide) hg, h0, hz⟩
  obtain ⟨bx, hbx, hx⟩ := Mem.holds_alloc (Layout.Codec.float _ .float) A ({} : Mem) 1 16 true
    true .all (a 0) (a 0)
  obtain ⟨by', hby, hy⟩ := Mem.holds_alloc (Layout.Codec.float _ .float) v
    (({} : Mem).alloc gemv.prog.layout 1
      (TorchLean.Shape.size [M, K] * gemv.prog.layout.size (.fp .float)) 16 true true .all (a 0)
      (a 0) (tensorBytes gemv.prog.layout (.fp .float) (Val.ofFloat .float) A)).1 1 16 true true
    .all (a 1) (a 1)
  exact ⟨fun _ => h.1 _ (by simp only [Val.bounds, Val.bound]; omega), al (h.2 2).1, (h.2 2).2,
    al (h.2 0).1, al (h.2 1).1, (h.2 0).2, (h.2 1).2, ⟨bx, hbx, hx⟩, ⟨by', hby, hy⟩⟩

/-- The separated caller memory: `memAt` at `GemvWarpRun.A24` (the `2 × 4` matrix of ones) and
`GemvThread.v3` (the vector of twos), the address choices `2 ^ 40`, `2 ^ 40 + 4` and
`2 ^ 40 + 8`: the matrix's 32 bytes at `2 ^ 44`, the vector's 16 at `2 ^ 44 + 64` and the
output's 8 at `2 ^ 44 + 128`, in space 1 and in the generic space. A test definition. -/
def sepMem : Mem := memAt A24 GemvThread.v3 ![2 ^ 40, 2 ^ 40 + 4, 2 ^ 40 + 8]

/-- Test: `memAt_caller` at `sepMem`, `M = 2`, `K = 4`. -/
theorem sepMem_caller : GemvThread.Caller sepMem 3 1 2 2 4 A24 GemvThread.v3 :=
  memAt_caller (by decide) (by decide) (by decide) A24 GemvThread.v3
    (fun i => by fin_cases i <;> decide) (fun i => by fin_cases i <;> decide)

/-- The size of `%6`'s `e`-th `alloca` slot (`GemvEntryRun.slots`): 16 bytes, then 4 and 4. A
test definition. -/
def slotSize (e : Nat) : Nat := if e = 0 then 16 else 4

/-- The alignment of `%6`'s `e`-th `alloca` slot (`GemvEntryRun.slots`): 8, then 4 and 4. A test
definition. -/
def slotAlign (e : Nat) : Nat := if e = 0 then 8 else 4

/-- The address of thread `n`'s `e`-th `alloca` slot at the address choice `ch`, as the `alloca`
step makes it (`exec`'s `alloca`, `GemvEntryRun.slots`): the slot is allocated in space 0 at the
thread's step `e` (from the start's step count 0), so at `place` of the context's choice
`ch (Nat.pair 1 (Nat.pair n (Nat.pair e 0)))` (`Grid.start`'s `addr`), times the alignment,
wrapped to the generic pointer width. A test definition. -/
def slotAddr (ch : Nat → Nat) (n e : Nat) : Nat :=
  place (gemv.prog.layout.ptr 0).1 (slotAlign e) (slotSize e) true
      (ch (Nat.pair 1 (Nat.pair n (Nat.pair e 0)))) * slotAlign e %
    2 ^ (gemv.prog.layout.ptr 0).1

/-- The address choice `ch` places the `alloca` slots of threads `n < N` apart, on memory `m`:
each thread's three slots are at nonzero addresses their alignments divide, end below `2 ^ 60`,
share no byte with each other, and share no byte with the generic range (`Block.gen`) of a block
of `m` below `m.next`. Slots of two threads are not compared: they are the threads' own
(`Owner.meets`). A test definition. -/
def slotsSep (ch : Nat → Nat) (N : Nat) (m : Mem) : Bool :=
  (List.range N).all fun n => (List.range 3).all fun e =>
    decide (0 < slotAddr ch n e) && decide (slotAddr ch n e + slotSize e < 2 ^ 60) &&
      slotAddr ch n e % slotAlign e == 0 &&
      ((List.range 3).all fun e' =>
        e == e' || rangesApart (slotAddr ch n e) (slotSize e) (slotAddr ch n e') (slotSize e')) &&
      (List.range m.next).all fun q => match m.blocks q with
        | none => true
        | some b => rangesApart (slotAddr ch n e) (slotSize e) b.gen b.size

/-! ## The blocks at the end of a run on `sepMem` -/

/-- **The blocks of gemv_kernel's runs on `sepMem`, listed** (test of `Grid.start_reach_keys` at
one launch, `launch2 1 1 64 1`, with `obsSep`'s arguments, `sepMem`, the address choice
`Kernel.SepChoice` and the oracle family 0): gemv_kernel makes its blocks in the first 3
statements of its first block `e` (`Func.allocasFirst`, each of a known size, decided), and for
every grid `g'` that the start's grid reaches (`Grid.Step`), every block of `g'` has its number,
space, size, addresses and owner in `Mem.runKeys` of the start's memory: the start's blocks and
the 64 threads' 3 `alloca` slots each, at the choices `Kernel.SepChoice (Nat.pair 1 (Nat.pair n
j))`. The start's memory has no block from its `next` on (`Sym.Grid.start_free`). -/
theorem sepSlots {g g' : Grid} {c : Nat → Ctx}
    (h : Grid.start gemv.prog gemv.fn_0 (launch2 1 1 64 1) [.ptr ⟨3, 0⟩, .ptr ⟨1, 0⟩,
      .ptr ⟨2, 0⟩, .bits 32 (BitVec.ofNat 32 2), .bits 32 0, .bits 32 (BitVec.ofNat 32 4)]
      sepMem Kernel.SepChoice (fun _ _ => 0) = .ok (g, c))
    (hr : Relation.ReflTransGen (Grid.Step (launch2 1 1 64 1) c) g g') {b : Nat} {x : Sem.Block}
    (hx : g'.mem.blocks b = some x) :
    ∃ e, gemv.fn_0.blocks[0]? = some e ∧
      (b, x.shape, x.owner) ∈ g.mem.runKeys gemv.prog.layout Kernel.SepChoice 64 3 e := by
  have hz : (gemv.fn_0.blocks[0]?).any (·.stmts.all Stmt.sized) = true := by decide +kernel
  cases he : gemv.fn_0.blocks[0]? with
  | none =>
    rw [he] at hz
    cases hz
  | some e =>
    rw [he, Option.any_some] at hz
    exact ⟨e, rfl, Grid.start_reach_keys rfl (by decide +kernel) he hz h
      (Sym.Grid.start_free h gemv_globals (sepMem_caller.closed 0).above) hr hx⟩

/-- `Kernel.keysApart` of the fields `Mem.runKeys` lists for gemv_kernel's runs on `sepMem` at
`launch2 1 1 64 1`, the address choice `ch` and the oracle family 0, at the program's pointer
widths, and `false` when the start faults. A test definition. -/
def sepCheck (ch : Nat → Nat) : Bool :=
  match gemv.fn_0.blocks[0]?, Grid.start gemv.prog gemv.fn_0 (launch2 1 1 64 1)
      [.ptr ⟨3, 0⟩, .ptr ⟨1, 0⟩, .ptr ⟨2, 0⟩, .bits 32 (BitVec.ofNat 32 2), .bits 32 0,
        .bits 32 (BitVec.ofNat 32 4)] sepMem ch (fun _ _ => 0) with
  | some e, .ok (g, _) => Kernel.keysApart (fun s => (gemv.prog.layout.ptr s).1)
      (g.mem.runKeys gemv.prog.layout ch 64 3 e)
  | _, _ => false

/-- **The check is not vacuous** (test of `sepCheck` at the address choice 1 everywhere, by
`decide +kernel`): there every slot is placed from the same number, 1, and the list fails
`Kernel.keysApart`. -/
theorem sepCheck_one : sepCheck (fun _ => 1) = false := by decide +kernel

/-- **The blocks at the end of every run of gemv_kernel on `sepMem` are apart** (test of
gemv_kernel at one launch, `launch2 1 1 64 1`, with `obsSep`'s arguments, `sepMem`, the address
choice `Kernel.SepChoice` and the oracle family 0): the blocks `y` of every complete run there
(`Kernel.Obs`, the blocks) pass `Kernel.Apart` at the program's pointer widths. Every block of
the run is listed by `Mem.runKeys` (`sepSlots`), and the list passes `Kernel.keysApart`
(`sepCheck`, by `decide +kernel`; `Kernel.apart_of_keys`). -/
theorem apartSep {y : Nat → Option Sem.Block}
    (hy : Kernel.Obs gemv.prog gemv.fn_0 (launch2 1 1 64 1) [.ptr ⟨3, 0⟩, .ptr ⟨1, 0⟩,
      .ptr ⟨2, 0⟩, .bits 32 (BitVec.ofNat 32 2), .bits 32 0, .bits 32 (BitVec.ofNat 32 4)]
      sepMem (fun m => some m.blocks) Kernel.SepChoice (fun _ _ => 0) y) :
    Kernel.Apart (fun s => (gemv.prog.layout.ptr s).1) y := by
  obtain ⟨g, c, g', hs, hr, -, hy⟩ := hy
  simp only [Option.some.injEq] at hy
  subst hy
  have hc : sepCheck Kernel.SepChoice = true := by decide +kernel
  unfold sepCheck at hc
  rw [hs] at hc
  cases he : gemv.fn_0.blocks[0]? with
  | none =>
    rw [he] at hc
    cases hc
  | some e =>
    rw [he] at hc
    refine Kernel.apart_of_keys (fun i a hi => ?_) hc
    obtain ⟨e', he', hm⟩ := sepSlots hs hr hi
    rw [he] at he'
    cases he'
    exact hm

/-- **gemv_kernel's witness with the address check** (test of gemv_kernel at one block of 64
threads, `launch2 1 1 64 1`, valid, with `obsSep`'s arguments, `sepMem`, the address choice
`Kernel.SepChoice` and the oracle family 0): some complete run (`Kernel.Obs`, the blocks)
observes blocks `y` whose output block's cells hold the rows' values (`Tile.Cells`,
`kernel_cells`) and that pass `Kernel.Apart` at the program's pointer widths (`apartSep`). For
this launch, memory, choice and oracle only. -/
theorem cellsSep : (launch2 1 1 64 1).Valid ∧
    ∃ y, Kernel.Obs gemv.prog gemv.fn_0 (launch2 1 1 64 1) [.ptr ⟨3, 0⟩, .ptr ⟨1, 0⟩,
      .ptr ⟨2, 0⟩, .bits 32 (BitVec.ofNat 32 2), .bits 32 0, .bits 32 (BitVec.ofNat 32 4)]
      sepMem (fun m => some m.blocks) Kernel.SepChoice (fun _ _ => 0) y ∧
      Tile.Cells gemv.prog.layout .float 3 2 (rowVal (fun _ _ => 0) A24 GemvThread.v3) y ∧
      Kernel.Apart (fun s => (gemv.prog.layout.ptr s).1) y :=
  ⟨launch2_valid (by decide), ((kernel_cells (sepMem_caller.closed 0) (launch2_valid (by decide))
      (by decide) rfl rfl rfl rfl (by decide) (by decide) (by decide) (by decide)
      sepMem_caller.hb0 sepMem_caller.hf0 sepMem_caller.hbA sepMem_caller.hbV sepMem_caller.hfA
      sepMem_caller.hfV sepMem_caller.hA sepMem_caller.hV (fun _ _ => 0)).exists_obs
      (ch := Kernel.SepChoice) (ω := fun _ _ => 0) rfl).imp fun _ h =>
    ⟨h.1, h.2, apartSep h.1⟩⟩

/-! ## The runs on `sepMem` -/

/-- **gemv_kernel's rows are the rows' values on a separated memory** (test of gemv_kernel at one
block of 64 threads, `launch2 1 1 64 1`, valid): on `sepMem` (`M = 2`, `K = 4`, the output at
block 3, the matrix of ones at block 1 and the vector of twos at block 2, `%4 = 0`), whose blocks
`Kernel.Apart` accepts at the program's pointer widths, at the address choice
`Kernel.SepChoice`, which places the 64 threads' slots apart (`slotsSep`), and the oracle family
0: some complete run (`Kernel.Obs`) observes output rows (`rowsObs`) that are the rows' values
(`RowsEq`) and so meet `GemvSound.RowsRule` at the input words `words 32 A24 v3`, and some
complete run observes blocks whose output block's cells hold the rows' values (`Tile.Cells`,
`kernel_cells`). `Kernel.Apart.of_below` and `slotsSep` by `decide +kernel`; the rows' run by
`Kernel.Sound.exists_obs` at `Kernel.Sound.of_sig` of `kernel_det`; the blocks' run is
`cellsSep`'s, without its address check. -/
theorem obsSep_cells : (launch2 1 1 64 1).Valid ∧
    Kernel.Apart (fun s => (gemv.prog.layout.ptr s).1) sepMem.blocks ∧
    slotsSep Kernel.SepChoice 64 sepMem = true ∧
    (∃ y, Kernel.Obs gemv.prog gemv.fn_0 (launch2 1 1 64 1) [.ptr ⟨3, 0⟩, .ptr ⟨1, 0⟩,
      .ptr ⟨2, 0⟩, .bits 32 (BitVec.ofNat 32 2), .bits 32 0, .bits 32 (BitVec.ofNat 32 4)]
      sepMem (rowsObs (launch2 1 1 64 1) 2 3) Kernel.SepChoice (fun _ _ => 0) y ∧
      RowsEq .float (fun _ _ => 0) 4 A24 GemvThread.v3 y ∧
      RowsRule 4 32 (words 32 A24 GemvThread.v3) y) ∧
    ∃ y, Kernel.Obs gemv.prog gemv.fn_0 (launch2 1 1 64 1) [.ptr ⟨3, 0⟩, .ptr ⟨1, 0⟩,
      .ptr ⟨2, 0⟩, .bits 32 (BitVec.ofNat 32 2), .bits 32 0, .bits 32 (BitVec.ofNat 32 4)]
      sepMem (fun m => some m.blocks) Kernel.SepChoice (fun _ _ => 0) y ∧
      Tile.Cells gemv.prog.layout .float 3 2 (rowVal (fun _ _ => 0) A24 GemvThread.v3) y := by
  have hL : (launch2 1 1 64 1).Valid := launch2_valid (by decide)
  have hd := kernel_det (sepMem_caller.closed 0) hL (by decide) rfl rfl rfl rfl (by decide)
    (by decide) (by decide) (by decide) sepMem_caller.hb0 sepMem_caller.hf0 sepMem_caller.hbA
    sepMem_caller.hbV sepMem_caller.hfA sepMem_caller.hfV sepMem_caller.hA sepMem_caller.hV
    (fun _ _ => 0)
  obtain ⟨y, hy, hR⟩ := Kernel.Sound.exists_obs
    (Kernel.Sound.of_sig (obs := rowsObs (launch2 1 1 64 1) 2 3)
      (fun _ _ => GemvObs.warpObs_blocks) hd) (ch := Kernel.SepChoice) (ω := fun _ _ => 0) rfl
  exact ⟨hL, Kernel.Apart.of_below (n := sepMem.next) (by decide +kernel)
    (sepMem_caller.closed 0).above, by decide +kernel, ⟨y, hy, hR,
    rowsEq_rule 32 (fun _ _ => rfl) (fun _ => rfl) hR⟩, cellsSep.2.imp fun _ h => ⟨h.1, h.2.1⟩⟩

/-- **gemv_kernel's rows are the rows' values on a separated memory, without the blocks' run**:
`obsSep_cells`' first four conclusions. -/
theorem obsSep : (launch2 1 1 64 1).Valid ∧
    Kernel.Apart (fun s => (gemv.prog.layout.ptr s).1) sepMem.blocks ∧
    slotsSep Kernel.SepChoice 64 sepMem = true ∧
    ∃ y, Kernel.Obs gemv.prog gemv.fn_0 (launch2 1 1 64 1) [.ptr ⟨3, 0⟩, .ptr ⟨1, 0⟩,
      .ptr ⟨2, 0⟩, .bits 32 (BitVec.ofNat 32 2), .bits 32 0, .bits 32 (BitVec.ofNat 32 4)]
      sepMem (rowsObs (launch2 1 1 64 1) 2 3) Kernel.SepChoice (fun _ _ => 0) y ∧
      RowsEq .float (fun _ _ => 0) 4 A24 GemvThread.v3 y ∧
      RowsRule 4 32 (words 32 A24 GemvThread.v3) y :=
  ⟨obsSep_cells.1, obsSep_cells.2.1, obsSep_cells.2.2.1, obsSep_cells.2.2.2.1⟩

end MojoProofTest.GemvDet
