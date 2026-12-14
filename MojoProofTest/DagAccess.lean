import MojoProofTest.DagWitness
import MojoProof.Kernels.DagLoad

/-!
# The conditions of vadd_b1024.ll's 24 access blocks

vadd_b1024.ll's kernel (`MojoProofTest.Triton.vadd1024`) reads `x` and `y` and writes the output
in 24 blocks of one statement each, three per guard `j < 8` (`MojoProofTest.Dag`): the load of
`x` at block `108 + 3 j` through `%(29 + 2 j)`, the load of `y` at block `132 + 3 j` through
`%(60 + j)` and the store of `%(100 + j)` at block `156 + 2 j` through `%(84 + j)`, each a 32-bit
word with alignment 4 in address space 1 (`accLbl`, `accPtr`, `acc_at`).

* `access_holds_sum`: for every side `s < 3` and guard `j < 8`, the block checker accepts the
  block's summary `S` (`accSum? s j`) with its own obligations (`covers`), and at every valuation of
  the kernel whose pointer register holds element `o` of a buffer (`Mem.Buffer`, as
  `Kernel.Foot.Pre.buffer` gives it, with its space-1 fit) whose alignment 4 divides, the element
  inside it (`4 o + 4 ≤ size`), its bytes data at a load (`Mem.DataBytes`) and the buffer writable
  with a 32-bit word at `%(100 + j)` at a store, every obligation holds: the load node's value
  (`Cond.ok`) and the effect's run (`Cond.mem`, which at a store is `Mem.check` and the write).
* `access_ends_sum`: the block checker's soundness (`Block.sound_ptrs`) at these premises:
  every thread at such a block's entry runs it to its end.

* `run_ends_sum`: for every valid launch of at most `2^21` blocks and every thread, a run
  from its start that enters an access block (`acc_br`'s branch) reaches it with its pointer
  register at an element below `n` of the buffer at argument `s` (`vadd1024_guard_grid`,
  `vadd1024_xptr`, `vadd1024_ptr`), that block still a buffer at the run's end (`Steps.buffer`),
  so the block ends.
* `vadd1024_run_data`: the same with a load's data bytes at the run's first memory, which the run
  keeps (`vadd1024_data_keeps`, by `vadd1024_load_keeps`: up to block 153 no block writes, and a
  run to a load passes no later block); `vadd1024_run_ends_ro` is it at a read-only input, which
  every run keeps (`vadd1024_ro_keeps`); `vadd1024_wit_ro` is that at thread 0's run to block 108
  from `memRO 4`.
* `vadd1024_load_x_int`, `vadd1024_load_x_fp`: at `memRO 4` a 32-bit load of `x`, an integer or
  a `float`, gives a word (`Mem.load_int_bits`, `Mem.load_fp_bits`): its bytes are data. A
  `#guard`: both loads succeed, and an `i1` of the data byte 2 is `poison`.
* `vadd1024_word`: a run past the store block `accLbl 2 j` passed the kernel's `bitcast`s,
  `fadd` and `bitcast` that define `%(100 + j)`, so it holds a word there when the joins' `phi`s
  `%(44 + 2 j)` and `%(68 + 2 j)` do; `vadd1024_run_phi` is `run_ends_sum` with those in
  place of the stored word.
* `vadd1024_load_at`: a run through a load block holds at the load's register the word the load
  reads from the input's element, its bytes data at the run's first memory
  (`FrameSteps.load_at`); `vadd1024_join_load` carries it to the join's `phi`,
  `vadd1024_join_pred` and `vadd1024_join_run` read the edge into the join off the run, and
  `vadd1024_phi_word` gives each join's `phi` a 32-bit word at the store from the inputs' data
  (`vadd1024_joins_of_data`), so `vadd1024_run_word`, `vadd1024_run_data` with those data in place
  of the stored word, is a corollary of `vadd1024_run_phi`.
* `vadd1024_fadd_word`: as an expression written here, the blocks' chain at `memRO 4`, the
  32-bit loads of `x` and `y`, the `bitcast i32 … to float` of each (`bitcast_int_fp`) and the
  `fadd` of the two (`floatBin_bits`), gives a 32-bit word; `vadd1024_bitcast_i32` the bitcast
  back. A
  `#guard`: `1.0 + 2.0` is the word of `3.0`, a NaN operand with `nnan` gives `poison`, and the
  bitcast keeps its word.

* `vadd1024_wit_at`: `run_ends_sum` at thread 0 of `MojoProofTest.DagWitness`'s launch at count
  `n` with buffers of `sz` bytes, every premise proved there once `witAt?` accepts thread 0's run
  (`frameTo?`, `decide +kernel`): it enters the block with its pointer at element `128 j` of the
  buffer, its bytes data at a load and the stored word a 32-bit word at the store, so the block ends
  at the summary `accSum? s j`. `vadd1024_wit_access` and `vadd1024_wit_ends` are it at `n = 1` and
  `j = 0` (blocks 108, 132 and 156), `vadd1024_wit_last` at `n = 897` and `j = 7` (blocks 129, 153
  and 170, element 896, which thread 0 enters only at `n > 896`). `vadd1024_wit_inputs` is
  `vadd1024_run_word`'s store premise at `startW`, `vadd1024_wit_word` that theorem at block 156
  with every premise proved.

`vadd1024_access_holds`, `vadd1024_access_ends` and `vadd1024_run_ends` are `access_holds_sum`,
`access_ends_sum` and `run_ends_sum` without the summary's value; `vadd1024_xload_ends` is
`run_ends_sum` at the load of `x` with its buffer at the run's end a premise, `x_br` `acc_br` at
`s = 0`.

A load's data bytes at a run's end or first memory are a premise here, and so is the stored
word, the joins' words or the inputs' data.
-/

namespace MojoProofTest.DagAccess

open MojoProof MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Triton

/-- The label of access block `j` of side `s`: the load of `x` (`s = 0`) at `108 + 3 j`, the load
of `y` (`s = 1`) at `132 + 3 j`, the store of the sum (`s = 2`) at `156 + 2 j`. -/
def accLbl (s j : Nat) : Nat :=
  if s = 0 then 108 + 3 * j else if s = 1 then 132 + 3 * j else 156 + 2 * j

/-- The pointer register of access block `j` of side `s`: `%(29 + 2 j)` into `x`, `%(60 + j)`
into `y`, `%(84 + j)` into the output. -/
def accPtr (s j : Nat) : Nat :=
  if s = 0 then 29 + 2 * j else if s = 1 then 60 + j else 84 + j

/-- The effect of access block `j` of side `s`: the load through its pointer register at
`s < 2`, else the store of `%(100 + j)` through it. -/
def accEff (s j : Nat) : SEff :=
  if s < 2 then .load (accLbl s j) 0 (.reg (accPtr s j))
  else .store (accLbl s j) 0 (.reg (100 + j)) (.reg (accPtr s j))

/-- The obligations of access block `j` of side `s`: at a load, its node's value, the effect's
run and the node's value again; at a store, the effect's run. -/
def accObls (s j : Nat) : List Cond :=
  if s < 2 then [.ok (.node 0), .mem [accEff s j], .ok (.node 0)] else [.mem [accEff s j]]

/-- The node table of access block `j` of side `s`: the load's node at a load, none at a store. -/
def accNodes (s j : Nat) : List SNode :=
  if s < 2 then [.load (accLbl s j) 0 (.reg (accPtr s j))] else []

/-- The summary of access block `j` of side `s` from position 0, with the exit `SState.exitAt`
(`summarizeAt`, as `covers` computes it). -/
def accSum? (s j : Nat) : Option Summary :=
  summarizeAt false vadd1024.prog vadd1024.fn_0 (accLbl s j) 0
    (fun σ tm => σ.exitAt vadd1024.fn_0 (accLbl s j) tm)

/-- Whether a statement is a load of a 32-bit word through a pointer of space 1 with alignment 4,
not volatile and with no metadata. -/
def ldShape : Option Stmt → Bool
  | some ⟨_, .load false (.int 32) ⟨.ptr 1, _⟩ (some 4), []⟩ => true
  | _ => false

/-- Whether a statement is a store of a 32-bit word through a pointer of space 1 with
alignment 4, not volatile. -/
def stShape : Option Stmt → Bool
  | some ⟨_, .store false ⟨.int 32, _⟩ ⟨.ptr 1, _⟩ (some 4), _⟩ => true
  | _ => false

/-- A statement `ldShape` accepts is a 32-bit load through a pointer of space 1 with alignment 4,
not volatile, with no metadata. -/
theorem ldShape_eq {o : Option Stmt} (h : ldShape o = true) :
    ∃ dst pv, o = some ⟨dst, .load false (.int 32) ⟨.ptr 1, pv⟩ (some 4), []⟩ := by
  unfold ldShape at h
  split at h
  · exact ⟨_, _, rfl⟩
  · cases h

/-- A statement `stShape` accepts is a 32-bit store through a pointer of space 1 with alignment
4, not volatile. -/
theorem stShape_eq {o : Option Stmt} (h : stShape o = true) :
    ∃ dst xv pv md, o = some ⟨dst, .store false ⟨.int 32, xv⟩ ⟨.ptr 1, pv⟩ (some 4), md⟩ := by
  unfold stShape at h
  split at h
  · exact ⟨_, _, _, _, rfl⟩
  · cases h

/-- The 24 access blocks, checked by the kernel: each one's statement 0 has its shape, it has no
`phi`, and its summary has the obligations and node table above. -/
theorem acc_table : ((List.range 3).all fun s => (List.range 8).all fun j =>
    (if s < 2 then ldShape else stShape) (vadd1024.fn_0.stmtAt (accLbl s j) 0) &&
    decide (phiCount vadd1024.fn_0 (accLbl s j) = 0) &&
    (accSum? s j).any fun S => decide (S.obls = accObls s j) && decide (S.nodes = accNodes s j)) =
      true := by
  decide +kernel

/-- **Access block `j` of side `s`, read**: for every side `s < 3` and guard `j < 8`, the block's
statement 0 has the shape `ldShape` (`s < 2`) or `stShape`, the block has no `phi`, and its
summary `S` has the obligations `accObls s j` and the node table `accNodes s j` (`acc_table`). -/
theorem acc_at {s j : Nat} (hs : s < 3) (hj : j < 8) :
    (if s < 2 then ldShape else stShape) (vadd1024.fn_0.stmtAt (accLbl s j) 0) = true ∧
      phiCount vadd1024.fn_0 (accLbl s j) = 0 ∧
      ∃ S, accSum? s j = some S ∧ S.obls = accObls s j ∧ S.nodes = accNodes s j := by
  have h := List.all_eq_true.1 (List.all_eq_true.1 acc_table s (List.mem_range.2 hs)) j
    (List.mem_range.2 hj)
  simp only [Bool.and_eq_true, decide_eq_true_eq] at h
  obtain ⟨⟨h1, h2⟩, h3⟩ := h
  refine ⟨h1, h2, ?_⟩
  cases hS : accSum? s j with
  | none => rw [hS] at h3; cases h3
  | some S =>
    rw [hS] at h3
    exact ⟨S, rfl, by simpa using h3⟩

/-- The kernel's layout: a 32-bit word is 4 bytes stored, of size 4, and alignment 4 is 4. -/
theorem lay : vadd1024.prog.layout.stored (.int 32) = 4 ∧ vadd1024.prog.layout.size (.int 32) = 4 ∧
    vadd1024.prog.layout.alignOf (some 4) (.int 32) = 4 := by
  decide +kernel

/-- **A load of a 32-bit word from a buffer of data**: for every memory `m`, thread `who`, buffer
`c` of `size` bytes (`Mem.Buffer`) whose address plus `size` fits space 1's pointers, alignment
`al` that 4 divides, and element `o` inside it (`4 o + 4 ≤ size`) whose buffer's bytes are data
(`Mem.DataBytes`): the load at offset `4 o` through a pointer of space 1 with alignment 4, in
the kernel's layout, gives a 32-bit word. `Mem.check`: the block is live and owned by every
thread (`Mem.Buffer`), the 4 bytes lie in it (`size ≤` its size), its address is that of space 1
(nonzero is asked of space 0 only) plus `4 o`, a multiple of 4 (`al` divides the address,
`addr_buffer`). -/
theorem load_word {m : Mem} {who : Who} {c o size al : Nat} {wr : Bool}
    (hB : m.Buffer c size al wr)
    (hF : ∃ blk, m.blocks c = some blk ∧ blk.addr + size ≤ 2 ^ (vadd1024.prog.layout.ptr 1).1)
    (hA : 4 ∣ al) (ho : o * 4 + 4 ≤ size) (hD : m.DataBytes c size) :
    ∃ x : BitVec 32, m.load vadd1024.prog.layout who 1 (.int 32) ⟨c, ((o * 4 : Nat) : Int)⟩
      (some (vadd1024.prog.layout.alignOf (some 4) (.int 32))) = .ok (.bits 32 x) := by
  obtain ⟨hst, -, hal⟩ := lay
  obtain ⟨g, hg, -, hga, -⟩ := addr_buffer (l := vadd1024.prog.layout) (a := 1) (o := o * 4)
    hB.bufferIn (.inr rfl) (hF.imp fun _ h => ⟨h.1, by rw [ite_eq_left rfl]; exact h.2⟩) (by omega)
  obtain ⟨blk, hb, hd⟩ := hD
  obtain ⟨blk', hb', -, hl, ho', -, hsz, -⟩ := hB
  obtain rfl : blk' = blk := Option.some.inj (hb'.symm.trans hb)
  have hc := Mem.check_ok (l := vadd1024.prog.layout) (w := who) (a := 1)
    (n := vadd1024.prog.layout.stored (.int 32))
    (al := some (vadd1024.prog.layout.alignOf (some 4) (.int 32)))
    (p := ⟨c, ((o * 4 : Nat) : Int)⟩) hb hl (by rw [ho']; rfl) (Int.natCast_nonneg _)
    (by simp only; omega) hg (.inl (by decide))
    (by
      intro k hk
      cases hk
      rw [hal]
      exact Nat.mod_eq_zero_of_dvd (Nat.dvd_add (Nat.dvd_trans hA hga) (Nat.dvd_mul_left 4 o)))
  obtain ⟨x, hx⟩ := Kernel.scalarOf_data (w := 32)
    (Kernel.read_data (o := o * 4) (n := vadd1024.prog.layout.stored (.int 32)) hd (by omega))
    (by simp [Sem.Block.read, hst])
  exact ⟨x, Mem.load_of_check hc hx⟩

/-- **A store of a 32-bit word into a writable buffer**: for every memory `m`, thread `who`,
writable buffer `c` of `size` bytes (`Mem.Buffer`) whose address plus `size` fits space 1's
pointers, alignment `al` that 4 divides, element `o` inside it and word `x`: the store of `x` at
offset `4 o` through a pointer of space 1 with alignment 4, in the kernel's layout, succeeds
(`store_buffer`: `Mem.check` as at `load_word`, and the block not read-only). -/
theorem store_word {m : Mem} {who : Who} {c o size al : Nat}
    (hB : m.Buffer c size al true)
    (hF : ∃ blk, m.blocks c = some blk ∧ blk.addr + size ≤ 2 ^ (vadd1024.prog.layout.ptr 1).1)
    (hA : 4 ∣ al) (ho : o * 4 + 4 ≤ size) (x : BitVec 32) :
    ∃ M, m.store vadd1024.prog.layout who 1 (.int 32) (.bits 32 x) ⟨c, ((o * 4 : Nat) : Int)⟩
      (some (vadd1024.prog.layout.alignOf (some 4) (.int 32))) = .ok M := by
  obtain ⟨-, hsz, hal⟩ := lay
  have := store_buffer (l := vadd1024.prog.layout) (M := m) (m := m) (a := 1) (K := o) (A := 4)
    (t := .int 32) (v := .bits 32 x) (who := who) rfl hB.bufferIn (.inr rfl)
    (hF.imp fun _ h => ⟨h.1, by rw [ite_eq_left rfl]; exact h.2⟩) rfl hA (by rw [hsz])
    (by simp [Layout.encode]) (by rw [hsz]; omega) (by rw [hsz]; omega)
  rw [hsz] at this
  rw [hal]
  exact this

/-- **The obligations of vadd_b1024.ll's access blocks hold at a buffer's element**: for every side
`s < 3` (the load of `x`, the load of `y`, the store) and guard `j < 8`, the block checker accepts
access block `j` of side `s` (`accLbl s j`, from position 0) with its summary `S`, the one its check
computes (`accSum? s j`), and `S`'s own obligations (`covers`), and for every valuation `V` of the
kernel's program and function whose pointer register (`accPtr s j`) holds element `o` of block `c`
(byte offset `4 o`), where `c` is a buffer of `size` bytes with alignment `al` and writability `wr`
in `V`'s memory (`Mem.Buffer`) whose address plus `size` fits space 1's pointers (the two facts
`Kernel.Foot.Pre.buffer` gives), 4 divides `al`, `4 o + 4 ≤ size`, at a load (`s < 2`) the buffer's
bytes are data (`Mem.DataBytes`), and at the store (`s = 2`) the buffer is writable and `%(100 + j)`
holds a 32-bit word: every obligation of `S` holds at `V` and the values of `S`'s nodes
(`load_word`, `store_word`). One kernel's 24 blocks, by one theorem over `s` and `j`. -/
theorem access_holds_sum {s j : Nat} (hs : s < 3) (hj : j < 8) :
    ∃ S, accSum? s j = some S ∧ covers vadd1024.prog vadd1024.fn_0 (accLbl s j) 0 S.obls S = true ∧
      ∀ {V : Valuation}, V.ctx.prog = vadd1024.prog → V.fn = vadd1024.fn_0 →
      ∀ {c o size al : Nat} {wr : Bool},
        V.regs (accPtr s j) = some (.ptr ⟨c, ((o * 4 : Nat) : Int)⟩) →
        V.mem.Buffer c size al wr →
        (∃ blk, V.mem.blocks c = some blk ∧
          blk.addr + size ≤ 2 ^ (vadd1024.prog.layout.ptr 1).1) →
        4 ∣ al → o * 4 + 4 ≤ size → (s < 2 → V.mem.DataBytes c size) →
        (s = 2 → wr = true ∧ ∃ x : BitVec 32, V.regs (100 + j) = some (.bits 32 x)) →
        ∀ d ∈ S.obls, d.Holds V (vals V S.nodes) := by
  obtain ⟨hst, -, S, hS, hO, hN⟩ := acc_at hs hj
  refine ⟨S, hS, ?_, ?_⟩
  · unfold accSum? at hS
    simp only [covers, coversWith, coversAt, hS, decide_true, Bool.true_and,
      List.isPrefixOf_iff_prefix, List.prefix_refl]
  intro V hP hF c o size al wr hr hB hfit hA ho hD hW
  rw [hO, hN]
  by_cases h2 : s < 2
  · rw [ite_eq_left h2] at hst
    obtain ⟨dst, pv, hst⟩ := ldShape_eq hst
    have hst' := Valuation.stmt_of_fn hF hst
    obtain ⟨x, hx⟩ := load_word (who := V.ctx.who) hB hfit hA ho (hD h2)
    rw [← hP] at hx
    have hn := SNode.eval_load (vs := []) hst' (SVal.eval_reg hr) hx rfl
    have hv : vals V [SNode.load (accLbl s j) 0 (.reg (accPtr s j))] = [.ok (.bits 32 x)] := by
      simp only [vals, List.foldl_cons, List.foldl_nil, List.nil_append, hn]
    simp only [accObls, accNodes, accEff, ite_eq_left h2, hv]
    have h0 : (Cond.ok (.node 0)).Holds V [.ok (.bits 32 x)] := ⟨_, rfl⟩
    have hm : (Cond.mem [SEff.load (accLbl s j) 0 (.reg (accPtr s j))]).Holds V
        [.ok (.bits 32 x)] :=
      ⟨_, SEff.foldlM_cons_ok (SEff.apply_load hst' (SVal.eval_reg hr)) rfl⟩
    intro d hd
    simp only [List.mem_cons, List.mem_nil_iff, or_false] at hd
    rcases hd with rfl | rfl | rfl <;> assumption
  · have h2' : s = 2 := by omega
    rw [ite_eq_right h2] at hst
    obtain ⟨dst, xv, pv, md, hst⟩ := stShape_eq hst
    have hst' := Valuation.stmt_of_fn hF hst
    obtain ⟨hw, x, hx⟩ := hW h2'
    subst hw
    obtain ⟨M, hM⟩ := store_word (who := V.ctx.who) hB hfit hA ho x
    rw [← hP] at hM
    simp only [accObls, accNodes, accEff, ite_eq_right h2]
    intro d hd
    simp only [List.mem_cons, List.mem_nil_iff, or_false] at hd
    subst hd
    refine ⟨M, ?_⟩
    show List.foldlM _ V.mem [_] = _
    simp only [List.foldlM_cons, List.foldlM_nil, SEff.apply, hst', SVal.eval_reg hx,
      SVal.eval_reg hr, bind, Except.bind, Val.addr?, pure, Except.pure]
    rw [hM]

/-- `access_holds_sum` without the summary's value. -/
theorem vadd1024_access_holds {s j : Nat} (hs : s < 3) (hj : j < 8) :
    ∃ S, covers vadd1024.prog vadd1024.fn_0 (accLbl s j) 0 S.obls S = true ∧
      ∀ {V : Valuation}, V.ctx.prog = vadd1024.prog → V.fn = vadd1024.fn_0 →
      ∀ {c o size al : Nat} {wr : Bool},
        V.regs (accPtr s j) = some (.ptr ⟨c, ((o * 4 : Nat) : Int)⟩) →
        V.mem.Buffer c size al wr →
        (∃ blk, V.mem.blocks c = some blk ∧
          blk.addr + size ≤ 2 ^ (vadd1024.prog.layout.ptr 1).1) →
        4 ∣ al → o * 4 + 4 ≤ size → (s < 2 → V.mem.DataBytes c size) →
        (s = 2 → wr = true ∧ ∃ x : BitVec 32, V.regs (100 + j) = some (.bits 32 x)) →
        ∀ d ∈ S.obls, d.Holds V (vals V S.nodes) := by
  obtain ⟨S, -, hc, hh⟩ := access_holds_sum hs hj
  exact ⟨S, hc, hh⟩

/-- **Every thread at the entry of one of vadd_b1024.ll's access blocks runs it to its end**: for
every side `s < 3` and guard `j < 8`, the summary `S` of access block `j` of side `s` that its check
computes (`accSum? s j`, `access_holds_sum`) is such that for every context `c` of the kernel's
program, thread `t` whose top frame `f` (above `rest`) is at the block's entry (the kernel's
function, label `accLbl s j`, position 0) and memory `m`, with `f`'s pointer register at element `o`
of a buffer of `m` as `access_holds_sum` asks (its fit, 4 dividing its alignment, the element
inside it, data bytes at a load, writable with a 32-bit word at `%(100 + j)` at the store): the
block ends (`Ends`) with its pointer facts (`Ptrs`), `Block.sound_ptrs` at `f`'s entry valuation. -/
theorem access_ends_sum {s j : Nat} (hs : s < 3) (hj : j < 8) :
    ∃ S, accSum? s j = some S ∧ ∀ {c : Ctx}, c.prog = vadd1024.prog →
      ∀ {t : Thread} {m : Mem} {f : Frame}
      {rest : List Frame}, t.frames = f :: rest → f.fn = vadd1024.fn_0 → f.label = accLbl s j →
      f.pc = 0 → ∀ {cb o size al : Nat} {wr : Bool},
        f.regs (accPtr s j) = some (.ptr ⟨cb, ((o * 4 : Nat) : Int)⟩) →
        m.Buffer cb size al wr →
        (∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ (vadd1024.prog.layout.ptr 1).1) →
        4 ∣ al → o * 4 + 4 ≤ size → (s < 2 → m.DataBytes cb size) →
        (s = 2 → wr = true ∧ ∃ x : BitVec 32, f.regs (100 + j) = some (.bits 32 x)) →
        Ends c t m f rest (Valuation.entry c t.k m f, accLbl s j, S) ∧
          Ptrs c t m rest (Valuation.entry c t.k m f, accLbl s j, S) := by
  obtain ⟨S, hS, hc, hh⟩ := access_holds_sum hs hj
  refine ⟨S, hS, ?_⟩
  intro c hP t m f rest ht hfn hl hp cb o size al wr hr hB hfit hA ho hD hW
  exact Block.sound_ptrs hc hP ht hfn hl hp
    (hh (V := Valuation.entry c t.k m f) hP hfn hr hB hfit hA ho hD hW)

/-- `access_ends_sum` without the summary's value. -/
theorem vadd1024_access_ends {s j : Nat} (hs : s < 3) (hj : j < 8) :
    ∃ S, ∀ {c : Ctx}, c.prog = vadd1024.prog → ∀ {t : Thread} {m : Mem} {f : Frame}
      {rest : List Frame}, t.frames = f :: rest → f.fn = vadd1024.fn_0 → f.label = accLbl s j →
      f.pc = 0 → ∀ {cb o size al : Nat} {wr : Bool},
        f.regs (accPtr s j) = some (.ptr ⟨cb, ((o * 4 : Nat) : Int)⟩) →
        m.Buffer cb size al wr →
        (∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ (vadd1024.prog.layout.ptr 1).1) →
        4 ∣ al → o * 4 + 4 ≤ size → (s < 2 → m.DataBytes cb size) →
        (s = 2 → wr = true ∧ ∃ x : BitVec 32, f.regs (100 + j) = some (.bits 32 x)) →
        Ends c t m f rest (Valuation.entry c t.k m f, accLbl s j, S) ∧
          Ptrs c t m rest (Valuation.entry c t.k m f, accLbl s j, S) := by
  obtain ⟨S, -, hE⟩ := access_ends_sum hs hj
  exact ⟨S, hE⟩

/-- The block that sets the pointers of side `s`: position 16, block 130 (`%60` to `%67`, into
`y`), at `s = 1`, and position 32, block 154 (`%84` to `%91`, into the output), at `s = 2`. -/
private abbrev ptrB (s : Nat) : LLVM.Block := vadd1024.fn_0.blocks[16 * s]!

open MojoProofTest.Dag in
/-- **vadd_b1024.ll's pointers to `y`'s and the output's elements at a run's end**: for every
side `s` (1, `y`, or 2, the output) and guard `j < 8`, valid launch `L`, thread number `k`,
context `c` at the environment `L.env k` running vadd_b1024.ll's program, with block index
`ctaid.x` below `2^21`, every run `FrameSteps c t m w t' m'` of one frame from frames
`f :: rest`, whose top frame is at the kernel's entry (block 6, position 0), to frames
`f' :: rest'` whose blocks `w` have `accLbl s j`, whose entry frame holds at `%s` the pointer to
byte 0 of block `cb`, a buffer of `m` (`Mem.Buffer`, of `size` bytes, any alignment and access)
whose address plus `size` is at most `2 ^ 64`, and with the offset
`o = ctaid.x * 2^10 + tid.x % 128 + 128 j` at `L.env k` having `4 o + 4 ≤ size`: `f'` holds at
`accPtr s j` the pointer to byte `4 o` of `cb`. Every edge from below block `106 + 24 s` (130 or
154) to it or past it goes to it (`Func.cutAt` at the blocks' positions, `FrameSteps.cut`), so the
run enters it with `%(28 + 2 j)` at the offset's 64-bit word (`vadd1024_idx`) and `%s` at
`f`'s value (`FrameSteps.regs_param`); its statement `2 + j`, `getelementptr [4 x i8]` of `%s`
by `%(28 + 2 j)`, sets it (`gep_buffer` at `m`, whose blocks' shapes the steps keep), and no
later block defines it (`FrameSteps.regs_def`). It asks no guard: the block sets its 8 pointers
before its branch. One kernel's proof: the positions and registers are vadd_b1024.ll's. -/
theorem vadd1024_ptr {c : Ctx} {L : Launch} {k : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat} {f f' : Frame} {rest rest' : List Frame} {s j cb size al : Nat} {wr : Bool}
    (hL : L.Valid) (hc : c.env = L.env k) (hP : c.prog = vadd1024.prog)
    (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) (hs1 : 1 ≤ s) (hs : s < 3) (hj : j < 8)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (ht' : t'.frames = f' :: rest')
    (hfn : f.fn = vadd1024.fn_0) (hl : f.label = 6) (hp0 : f.pc = 0) (hv : accLbl s j ∈ w)
    (h0 : f.regs s = some (.ptr ⟨cb, 0⟩)) (hB : m.Buffer cb size al wr)
    (hF : ∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64)
    (hin : 4 * ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j) + 4 ≤
      size) :
    f'.regs (accPtr s j) = some (.ptr ⟨cb, ((((L.env k).sreg .ctaid .x * 2 ^ 10 +
      (L.env k).sreg .tid .x % 128 + 128 * j) * 4 : Nat) : Int)⟩) := by
  have h12 : s = 1 ∨ s = 2 := by omega
  -- the block and its cut, checked by the kernel at `s = 1` and `s = 2`
  have hb : vadd1024.fn_0.blocks.find? (·.label == 106 + 24 * s) = some (ptrB s) := by
    rcases h12 with rfl | rfl <;> rfl
  have hsz : 10 ≤ (ptrB s).stmts.size := by rcases h12 with rfl | rfl <;> decide +kernel
  have hres : ∀ i (hi : i < (ptrB s).stmts.size), i < 10 →
      (ptrB s).stmts[i].res = some (34 + 24 * s + i) := by
    rcases h12 with rfl | rfl <;> decide +kernel
  have hphi : phiCount vadd1024.fn_0 (106 + 24 * s) = 1 := by
    rcases h12 with rfl | rfl <;> decide +kernel
  have hcut : vadd1024.fn_0.cutAt vadd1024.fn_0.pos (106 + 24 * s) = true := by
    rcases h12 with rfl | rfl <;> decide +kernel
  have hlt : vadd1024.fn_0.pos 6 < vadd1024.fn_0.pos (106 + 24 * s) := by
    rcases h12 with rfl | rfl <;> decide +kernel
  have hle : vadd1024.fn_0.pos (106 + 24 * s) ≤ vadd1024.fn_0.pos (accLbl s j) := by
    rcases h12 with rfl | rfl <;> interval_cases j <;> decide +kernel
  have hne : accLbl s j ≠ 106 + 24 * s := by
    unfold accLbl; rcases h12 with rfl | rfl <;> simp <;> omega
  have hst : ((ptrB s).stmts[2 + j]'(by omega)).inst =
        .gep {} (.arr 4 (.int 8)) (.mk (.ptr 1) (.loc s)) [.mk (.int 64) (.loc (28 + 2 * j))] ∧
      ((ptrB s).stmts[2 + j]'(by omega)).checkMd = .ok () := by
    rcases h12 with rfl | rfl <;> interval_cases j <;> exact ⟨rfl, rfl⟩
  have hap : accPtr s j = 34 + 24 * s + (2 + j) := by
    unfold accPtr; rcases h12 with rfl | rfl <;> simp <;> omega
  -- the run enters the block with the index word and `%s`
  obtain ⟨w₁, t₁, m₁, f₁, w', hS₁, hR₁, hw₁, h₁, hfn₁, hl₁, hp₁, hR, hv'⟩ :=
    h.cut hf (rk := vadd1024.fn_0.pos) (d := 106 + 24 * s) (by rw [hfn]; exact hcut)
      (by rw [hl]; exact hlt) hv hle
  have hv'' : accLbl s j ∈ w' := hv'.resolve_left hne
  generalize ho : (L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j = o
    at hin ⊢
  have r28 : f₁.regs (28 + 2 * j) = some (.bits 64 (BitVec.ofNat 64 o)) := by
    rw [← ho]; exact vadd1024_idx hL hc hP hcta hj hR₁ hf h₁ hfn hl hp0 hw₁
  obtain ⟨f₁', h₁', r1⟩ := hR₁.regs_param hf (r := s) (by rw [hfn]; exact vadd1024_ssa)
    (by rw [hfn]; rcases h12 with rfl | rfl <;> decide +kernel)
  obtain rfl := (List.cons.inj (h₁.symm.trans h₁')).1
  -- statement `2 + j`, `%(accPtr s j) = getelementptr [4 x i8], ptr addrspace(1) %s,
  -- i64 %(28 + 2 j)`
  have hb₁ : f₁.fn.blocks.find? (·.label == f₁.label) = some (ptrB s) := by
    rw [hfn₁, hfn, hl₁]; exact hb
  obtain ⟨t₂, m₂, g₂, t₃, m₃, g₃, hS₂, h₂, -, -, -, hs₂, h₃, hfn₃, hl₃, hp₃, ⟨_, he⟩, hR₃,
    hK⟩ := hR.exec_at h₁ hb₁ (by simpa using List.ne_nil_of_mem hv'') (i := 2 + j)
      (by rw [hp₁, hfn, hphi]; omega) (by omega)
  have hno : ∀ r, r < 58 → ∀ i (hi : i < (ptrB s).stmts.size), f₁.pc ≤ i → i < 2 + j →
      (ptrB s).stmts[i].res ≠ some r := fun r hr i hi _ h2 e =>
    absurd (Option.some.inj ((hres i hi (by omega)).symm.trans e)) (by omega)
  have r28₂ : g₂.regs (28 + 2 * j) = _ := (hK _ (hno _ (by omega))).trans r28
  have rs₂ : g₂.regs s = some (.ptr ⟨cb, 0⟩) := ((hK s (hno s (by omega))).trans r1).trans h0
  -- the steps keep block `cb`'s shape, so the `getelementptr` at `m₂` is the one at `m`
  have hkeep := (hS₁.trans hS₂).keeps
  obtain ⟨blk, hblk, -⟩ := id hB
  have hshape : m.SameShape (· = cb) m₂ := hkeep.sameShape fun b hb hn => by
    subst hb; rw [hblk] at hn; cases hn
  have hlay : vadd1024.prog.layout.size (.arr 4 (.int 8)) = 4 ∧
      (vadd1024.prog.layout.ptr 1).1 = 64 := by decide +kernel
  have hg := gep_buffer (l := vadd1024.prog.layout) (M := m) (fl := {}) (src := .arr 4 (.int 8))
    (a := 1) (w := 64) (K := o) rfl (Mem.Buffer.bufferIn hB) (Or.inr rfl)
    (by obtain ⟨b', hb', hb'f⟩ := hF; exact ⟨b', hb', by rw [ite_eq_left rfl, hlay.2]; exact hb'f⟩)
    (by rw [hlay.2]) (by omega) (by rw [hlay.1, hlay.2]; omega) (by rw [hlay.1]; omega)
  rw [gep_shape hshape (x := .ptr ⟨cb, 0⟩) rfl, hlay.1] at hg
  have he' := exec_gep (c := c) (s := c.scope m₂ g₂ t₂.k) (k := t₂.k) (f := g₂) hst.2 hst.1
    (is := [.bits 64 (BitVec.ofNat 64 o)])
    (by simp only [evalTVs, evalTV, evalV_loc (s := c.scope m₂ g₂ t₂.k) r28₂, bind,
      Except.bind, pure, Except.pure])
    (evalV_loc rs₂) (by rw [hP]; exact hg)
  have hres' : ((ptrB s).stmts[2 + j]'(by omega)).res = some (accPtr s j) := by
    rw [hap]; exact hres _ _ (by omega)
  have rp : g₃.regs (accPtr s j) = some (.ptr ⟨cb, ((o * 4 : Nat) : Int)⟩) := by
    obtain rfl := (Eff.next.inj (Except.ok.inj (he.symm.trans he'))).1
    simp [Frame.set, hres']
  -- no later block defines it
  refine (hR₃.regs_def (rk := vadd1024.fn_0.pos) (i := 2 + j) h₃ ht'
    (by rw [hfn₃, hfn₁, hfn]; exact vadd1024_forward)
    (by rw [hfn₃, hfn₁, hfn]; exact vadd1024_ssa)
    (by rw [hfn₃, hl₃]; exact hb₁) (by omega) (by rw [hp₃]; omega) hres').trans rp

/-- Whether a terminator is not a `ret`. -/
def notRet : Term → Bool
  | .ret _ => false
  | _ => true

/-- A terminator `notRet` accepts is no `ret`. -/
theorem notRet_ne {T : Term} (h : notRet T = true) : ∀ rv, T ≠ .ret rv := by
  intro rv he
  subst he
  cases h

/-- **A frame's steps until it is at block `v`**, evaluated: from thread `t` on memory `m` in
context `c`, at most `fuel` steps, as `frameSteps?` takes them (each continuing the thread with
its top frame, no call and no return), until the top frame is at block `v`: the labels of the
blocks the frame took, in order, and the thread and memory there; none if a step faults, waits,
calls or returns, the frame reaches a `ret` first or the fuel runs out. -/
def frameTo? (c : Ctx) (v : Nat) : Nat → Thread → Mem → Option (List Nat × Thread × Mem)
  | 0, _, _ => none
  | fuel + 1, t, m => match t.frames with
    | [] => none
    | f :: _ => if f.label = v then some ([f.label], t, m) else
      match f.fn.blocks.find? (·.label == f.label) with
      | none => none
      | some b => match step c t m with
        | .ok (.next t₁ m₁) =>
          if f.pc < b.stmts.size then
            if t₁.frames.length = t.frames.length then frameTo? c v fuel t₁ m₁ else none
          else if notRet b.term then (frameTo? c v fuel t₁ m₁).map fun r => (f.label :: r.1, r.2)
          else none
        | _ => none

/-- **What `frameTo?` gives is a run of one frame**: for every context, block `v`, fuel, threads
`t`, `t'`, memories and labels `w`, if `frameTo?` gives `w`, `t'` and `m'`, then
`FrameSteps c t m w t' m'`. -/
theorem frameTo?_sound {c : Ctx} {v : Nat} : ∀ {fuel : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat}, frameTo? c v fuel t m = some (w, t', m') → FrameSteps c t m w t' m'
  | 0, _, _, _, _, _, h => by cases h
  | fuel + 1, t, t', m, m', w, h => by
    unfold frameTo? at h
    cases hf : t.frames with
    | nil => simp only [hf] at h; cases h
    | cons f rest =>
      simp only [hf] at h
      by_cases hv : f.label = v
      · simp only [ite_eq_left hv, Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl, rfl⟩ := h
        exact .refl _ hf
      rw [ite_eq_right hv] at h
      cases hb : f.fn.blocks.find? (·.label == f.label) with
      | none => simp only [hb] at h; cases h
      | some b =>
        simp only [hb] at h
        cases hs : step c t m with
        | error e => simp only [hs] at h; cases h
        | ok r =>
          cases r with
          | wait i xs d => simp only [hs] at h; cases h
          | done m₁ => simp only [hs] at h; cases h
          | next t₁ m₁ =>
            simp only [hs] at h
            by_cases hpc : f.pc < b.stmts.size
            · rw [ite_eq_left hpc] at h
              split at h
              · exact .stmt hf hb hpc hs (by rwa [hf]) (frameTo?_sound h)
              · cases h
            · rw [ite_eq_right hpc] at h
              split at h
              · rename_i hr
                cases h₁ : frameTo? c v fuel t₁ m₁ with
                | none => simp only [h₁, Option.map_none] at h; cases h
                | some r =>
                  obtain ⟨w₁, t₂, m₂⟩ := r
                  simp only [h₁, Option.map_some, Option.some.injEq, Prod.mk.injEq] at h
                  obtain ⟨rfl, rfl, rfl⟩ := h
                  exact .term hf hb (Nat.not_lt.1 hpc) (notRet_ne hr) hs (frameTo?_sound h₁)
              · cases h

-- `Array.any` recurses by well-founded recursion, so the kernel cannot evaluate a step without
-- this.
unseal Array.anyM.loop

open MojoProofTest.DagWitness in
/-- Thread 0's run of one frame from the start at `launchW`, `argsOf n` and `memOf sz` until it is
at block `v` (`frameTo?`, at most 200 steps), if the start succeeds and has thread 0. -/
def toW (n sz v : Nat) : Option (List Nat × Thread × Mem) :=
  match startOf n sz with
  | .ok (g, cs) => if 0 < g.threads.size then frameTo? (cs 0) v 200 (Grid.thread g 0) g.mem
    else none
  | .error _ => none

/-- The block that branches to the load of `x` at guard `j` on `%(20 + j)`: the entry block 6 at
`j = 0`, else block `106 + 3 j`, the join after the load of `x` at guard `j - 1`. -/
def xBr (j : Nat) : Nat := if j = 0 then 6 else 106 + 3 * j

/-- The block that branches to access block `j` of side `s` on `%(20 + j)`: `xBr j` at `s = 0`,
block `130 + 3 j` at `s = 1` (block 130 sets the pointers into `y`), and at `s = 2` block 154
(which sets the pointers into the output) at `j = 0`, else block `155 + 2 j`. -/
def accBr (s j : Nat) : Nat :=
  if s = 0 then xBr j else if s = 1 then 130 + 3 * j else if j = 0 then 154 else 155 + 2 * j

/-- **The branch to each access block**: for every side `s < 3` and guard `j < 8`, block
`accBr s j` ends in `br i1 %(20 + j), label %(accLbl s j), label %(accLbl s j + 1)` and is the
one predecessor of `accLbl s j` (checked by evaluation at the 24 blocks). -/
theorem acc_br {s j : Nat} (hs : s < 3) (hj : j < 8) :
    ∃ b', vadd1024.fn_0.blocks.find? (·.label == accBr s j) = some b' ∧
    b'.term = .condBr (.loc (20 + j)) (accLbl s j) (accLbl s j + 1) ∧
    ∀ a, vadd1024.fn_0.Edge a (accLbl s j) → a = accBr s j := by
  have h : (List.range 3).all (fun s => (List.range 8).all fun j =>
      ((vadd1024.fn_0.blocks.find? (·.label == accBr s j)).any fun b => match b.term with
        | .condBr (.loc r) d e => r == 20 + j && d == accLbl s j && e == accLbl s j + 1
        | _ => false) &&
      vadd1024.fn_0.blocks.toList.all
        (fun b => !(b.term.dests.contains (accLbl s j)) || b.label == accBr s j)) = true := by
    decide +kernel
  obtain ⟨h1, h2⟩ := Bool.and_eq_true _ _ ▸
    List.all_eq_true.1 (List.all_eq_true.1 h s (List.mem_range.2 hs)) j (List.mem_range.2 hj)
  cases hb : vadd1024.fn_0.blocks.find? (·.label == accBr s j) with
  | none => rw [hb] at h1; cases h1
  | some b' =>
    rw [hb] at h1
    simp only [Option.any_some] at h1
    refine ⟨b', rfl, ?_, ?_⟩
    · split at h1
      · simp only [Bool.and_eq_true, beq_iff_eq] at h1
        obtain ⟨⟨rfl, rfl⟩, rfl⟩ := h1
        assumption
      · cases h1
    · intro a ha
      obtain ⟨b, hb, rfl, hd⟩ := Func.mem_succs ha
      have := List.all_eq_true.1 h2 b hb
      simpa [hd] using this

/-- `acc_br` at `s = 0`: block `xBr j` ends in `br i1 %(20 + j)` to the load of `x` at guard `j`,
whose one predecessor it is. -/
theorem x_br {j : Nat} (hj : j < 8) :
    ∃ b', vadd1024.fn_0.blocks.find? (·.label == xBr j) = some b' ∧
    b'.term = .condBr (.loc (20 + j)) (accLbl 0 j) (accLbl 0 j + 1) ∧
    ∀ a, vadd1024.fn_0.Edge a (accLbl 0 j) → a = xBr j :=
  acc_br (s := 0) (by decide) hj

open MojoProofTest.Dag in
/-- **At every valid launch of at most `2^21` blocks along `x`, each thread of vadd_b1024.ll that
enters one of its 24 access blocks runs it to its end**: for every side `s < 3` and guard `j < 8`
the summary `S` of the block `accLbl s j` that its check computes (`accSum? s j`,
`access_ends_sum`) is such that for every valid launch `L` with `L.grid .x ≤ 2^21` whose start
(`Grid.start`, from memory `m₀`) gives grid `g` and contexts `cs`, with the word of `n < 2^31` at
argument 3 and the pointer to byte 0 of block `cb` at argument `s`, every thread `k` of `g`, and
every run `FrameSteps (cs k) (Grid.thread g k) m w t' m'` of the thread's frame whose labels `w`
enter the block after the first and that ends at its entry (one frame `f'`, at the block, position
0): if `cb` is a buffer of `m` of `size ≥ 4 n` bytes with alignment `al` that 4 divides, writable
exactly if `wr`, whose address plus `size` is at most `2^64` (what `Kernel.Foot.Pre.buffer` gives at
the start's memory), its bytes data at `m'` at a load (`s < 2`) and, at the store (`s = 2`), `wr`
true and a 32-bit word at `%(100 + j)` of `f'`: the block ends (`Ends`) with its pointer facts
(`Ptrs`). The offset is below `n` (`vadd1024_guard_grid`, at `acc_br`'s branch), so the block's
pointer register points at an element of the buffer (`vadd1024_xptr` at `s = 0`, `vadd1024_ptr` at
`s = 1` and `2`), and `cb` is a buffer of `m'` with its address at `m` (`Steps.buffer`,
`Steps.keeps`): no frame of the start allocates it. One kernel's proof: the 24 blocks are
vadd_b1024.ll's. -/
theorem run_ends_sum {s j : Nat} (hs3 : s < 3) (hj : j < 8) :
    ∃ S, accSum? s j = some S ∧ ∀ {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat}
      {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx},
      Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs) → L.Valid →
      L.grid .x ≤ 2 ^ 21 → ∀ {n cb : Nat}, args[3]? = some (.bits 32 (BitVec.ofNat 32 n)) →
      n < 2 ^ 31 → args[s]? = some (.ptr ⟨cb, 0⟩) → ∀ {k : Nat}, k < g.threads.size →
      ∀ {m m' : Mem} {w : List Nat} {t' : Thread} {f' : Frame},
      FrameSteps (cs k) (Grid.thread g k) m w t' m' → t'.frames = [f'] →
      f'.label = accLbl s j → f'.pc = 0 → accLbl s j ∈ w.tail →
      ∀ {size al : Nat} {wr : Bool}, m.Buffer cb size al wr →
      (∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64) → 4 * n ≤ size → 4 ∣ al →
      (s < 2 → m'.DataBytes cb size) →
      (s = 2 → wr = true ∧ ∃ x : BitVec 32, f'.regs (100 + j) = some (.bits 32 x)) →
      Ends (cs k) t' m' f' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) ∧
        Ptrs (cs k) t' m' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) := by
  obtain ⟨S, hS, hE⟩ := access_ends_sum hs3 hj
  refine ⟨S, hS, ?_⟩
  intro L args m₀ ch ω g cs hs hL hg n cb hn hn31 hx k hk m m' w t' f' h ht' hl' hp' hv
    size al wr hB hF hsz hA hD hW
  obtain ⟨b', hu, hT, hp⟩ := acc_br hs3 hj
  have hlt := (guard_grid_stmt hs hL hg hn hn31 hk hj h hu hT (by omega) hp hv).1
  obtain ⟨f, hf, hfn, hl, hp0, -⟩ := vadd1024_start hs hk hn
  obtain ⟨hP, -, hc, -⟩ := Grid.start_ctx hs k
  have h0 : f.regs s = some (.ptr ⟨cb, 0⟩) := by
    interval_cases s <;> exact Grid.start_scalar hs hk hf rfl rfl rfl rfl hx fun _ _ => rfl
  have hcta : (L.env k).sreg .ctaid .x < 2 ^ 21 :=
    lt_of_lt_of_le (coord_lt _ (hL.grid_pos .x)) hg
  have hr : f'.regs (accPtr s j) = some (.ptr ⟨cb, ((((L.env k).sreg .ctaid .x * 2 ^ 10 +
      (L.env k).sreg .tid .x % 128 + 128 * j) * 4 : Nat) : Int)⟩) := by
    rcases Nat.eq_zero_or_pos s with rfl | hs1
    · unfold accPtr
      rw [ite_eq_left rfl]
      exact vadd1024_xptr hL hc hP hcta hj h hf ht' hfn hl hp0
        (fun e => by rw [e] at hv; cases hv) h0 hB hF (by omega)
    · exact vadd1024_ptr hL hc hP hcta hs1 hs3 hj h hf ht' hfn hl hp0 (List.mem_of_mem_tail hv)
        h0 hB hF (by omega)
  obtain ⟨f₀, hgt, -, -, -, hal⟩ := Grid.start_thread hs hk
  obtain ⟨hB', -⟩ := h.steps.buffer (fun f₁ hf₁ hm => by
    simp only [hgt, List.mem_singleton] at hf₁
    subst hf₁
    rw [hal] at hm
    cases hm) hB
  have hWd : (vadd1024.prog.layout.ptr 1).1 = 64 := by decide +kernel
  obtain ⟨blk, hblk, hfit⟩ := hF
  have hK := h.steps.keeps.blocks cb blk hblk
  have hF' : ∃ blk, m'.blocks cb = some blk ∧
      blk.addr + size ≤ 2 ^ (vadd1024.prog.layout.ptr 1).1 := by
    cases hm : m'.blocks cb with
    | none => rw [hm] at hK; cases hK
    | some y =>
      rw [hm] at hK
      have hsh : y.shape = blk.shape := Option.some.inj hK
      simp only [Block.shape, Prod.mk.injEq] at hsh
      exact ⟨y, rfl, by rw [hWd, hsh.2.2.1]; exact hfit⟩
  obtain ⟨f₂, hf₂, hfn₂, -⟩ := steps_trace h hf
  have hfn' : f'.fn = vadd1024.fn_0 := by
    rw [← (List.cons.inj (hf₂.symm.trans ht')).1]; exact hfn₂.trans hfn
  exact hE hP ht' hfn' hl' hp'
    (o := (L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j)
    hr hB' hF' hA (by omega) hD hW

/-- `run_ends_sum` without the summary's value. -/
theorem vadd1024_run_ends {s j : Nat} (hs3 : s < 3) (hj : j < 8) :
    ∃ S, ∀ {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat} {ω : Nat → Nat → Nat}
      {g : Grid} {cs : Nat → Ctx},
      Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs) → L.Valid →
      L.grid .x ≤ 2 ^ 21 → ∀ {n cb : Nat}, args[3]? = some (.bits 32 (BitVec.ofNat 32 n)) →
      n < 2 ^ 31 → args[s]? = some (.ptr ⟨cb, 0⟩) → ∀ {k : Nat}, k < g.threads.size →
      ∀ {m m' : Mem} {w : List Nat} {t' : Thread} {f' : Frame},
      FrameSteps (cs k) (Grid.thread g k) m w t' m' → t'.frames = [f'] →
      f'.label = accLbl s j → f'.pc = 0 → accLbl s j ∈ w.tail →
      ∀ {size al : Nat} {wr : Bool}, m.Buffer cb size al wr →
      (∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64) → 4 * n ≤ size → 4 ∣ al →
      (s < 2 → m'.DataBytes cb size) →
      (s = 2 → wr = true ∧ ∃ x : BitVec 32, f'.regs (100 + j) = some (.bits 32 x)) →
      Ends (cs k) t' m' f' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) ∧
        Ptrs (cs k) t' m' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) := by
  obtain ⟨S, -, hE⟩ := run_ends_sum hs3 hj
  exact ⟨S, hE⟩

/-- `run_ends_sum` at the load of `x` (`s = 0`), without the summary's value and with `x`'s buffer
at the run's end a premise: the start's buffer at the end's alignment (the steps keep the block's
addresses). -/
theorem vadd1024_xload_ends {j : Nat} (hj : j < 8) :
    ∃ S, ∀ {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat} {ω : Nat → Nat → Nat}
      {g : Grid} {cs : Nat → Ctx},
      Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs) → L.Valid →
      L.grid .x ≤ 2 ^ 21 → ∀ {n cb : Nat}, args[3]? = some (.bits 32 (BitVec.ofNat 32 n)) →
      n < 2 ^ 31 → args[0]? = some (.ptr ⟨cb, 0⟩) → ∀ {k : Nat}, k < g.threads.size →
      ∀ {m m' : Mem} {w : List Nat} {t' : Thread} {f' : Frame},
      FrameSteps (cs k) (Grid.thread g k) m w t' m' → t'.frames = [f'] →
      f'.label = accLbl 0 j → f'.pc = 0 → accLbl 0 j ∈ w.tail →
      ∀ {size al al' : Nat} {wr wr' : Bool}, m.Buffer cb size al wr →
      (∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64) → 4 * n ≤ size →
      m'.Buffer cb size al' wr' → (∃ blk, m'.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64) →
      4 ∣ al' → m'.DataBytes cb size →
      Ends (cs k) t' m' f' [] (Valuation.entry (cs k) t'.k m' f', accLbl 0 j, S) ∧
        Ptrs (cs k) t' m' [] (Valuation.entry (cs k) t'.k m' f', accLbl 0 j, S) := by
  obtain ⟨S, -, hE⟩ := run_ends_sum (s := 0) (by decide) hj
  refine ⟨S, ?_⟩
  intro L args m₀ ch ω g cs hs hL hg n cb hn hn31 hx k hk m m' w t' f' h ht' hl' hp' hv
    size al al' wr wr' hB hF hsz hB' hF' hA' hD'
  obtain ⟨x, hx0, h1, h2, h3, h4, h5, -, -, h8, h9⟩ := hB
  obtain ⟨y, hy, -, -, -, -, -, ha, hga, -, -⟩ := hB'
  have hK := h.steps.keeps.blocks cb x hx0
  rw [hy] at hK
  have hsh : y.shape = x.shape := Option.some.inj hK
  simp only [Block.shape, Prod.mk.injEq] at hsh
  exact hE (size := size) (al := al') (wr := wr) hs hL hg hn hn31 hx hk h ht' hl' hp' hv
    ⟨x, hx0, h1, h2, h3, h4, h5, by rw [← hsh.2.2.1]; exact ha, by rw [← hsh.2.2.2]; exact hga,
      h8, h9⟩ hF hsz hA' (fun _ => hD') (fun e => absurd e (by decide))

open MojoProofTest.Dag in
/-- **A run to a load block writes no block**: for every context `c` of `vadd1024.prog`, run
`FrameSteps c t m w t' m'` of a frame of `vadd1024.fn_0` above `rest` to a frame at access block
`j < 8` of a load (`s < 2`) and block `x` of `m` at number `cb`, `x` is block `cb` of `m'`, bytes
included. By the block graph's order: the labels of `w` follow edges (`FrameSteps.isChain`), so
their positions increase (`Func.pairwise_of_isChain` at `vadd1024_forward`) up to the last one's,
at most that of block 153, and every block up to it writes no block (`Func.noWriteAt`, by
`decide +kernel`), so `FrameSteps.noWrite` applies. -/
theorem vadd1024_load_keeps {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat}
    {f f' : Frame} {rest : List Frame} {s j : Nat} (hs : s < 2) (hj : j < 8)
    (hc : c.prog = vadd1024.prog) (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (hfn : f.fn = vadd1024.fn_0) (ht' : t'.frames = f' :: rest) (hl : f'.label = accLbl s j)
    {cb : Nat} {x : Sem.Block} (hx : m.blocks cb = some x) : m'.blocks cb = some x := by
  obtain ⟨f₂, hf₂, -, -, hlast, -⟩ := steps_trace h hf
  obtain ⟨rfl, -⟩ := List.cons.inj (hf₂.symm.trans ht')
  have hpw := Func.pairwise_of_isChain vadd1024_forward (hfn ▸ h.isChain hf)
  have hj' : ∀ s < 2, ∀ j < 8, vadd1024.fn_0.pos (accLbl s j) ≤ vadd1024.fn_0.pos 153 := by
    decide +kernel
  have hK : ∀ b ∈ vadd1024.fn_0.blocks.toList,
      vadd1024.fn_0.pos b.label ≤ vadd1024.fn_0.pos 153 →
        vadd1024.fn_0.noWriteAt vadd1024.prog.intrinsics b.label = true := by
    decide +kernel
  obtain ⟨ys, rfl⟩ := List.getLast?_eq_some_iff.1 hlast
  refine h.noWrite hf (fun u hu => ?_) hx
  have hle : vadd1024.fn_0.pos u ≤ vadd1024.fn_0.pos 153 := by
    refine le_trans ?_ (hl ▸ hj' s hs j hj)
    rcases List.mem_append.1 hu with hu | hu
    · exact Nat.le_of_lt ((List.pairwise_append.1 hpw).2.2 u hu _ (List.mem_singleton_self _))
    · rw [List.mem_singleton.1 hu]
  rw [hfn, hc]
  cases hb : vadd1024.fn_0.blocks.find? (·.label == u) with
  | none => simp [Func.noWriteAt, hb]
  | some b =>
    have hbm := Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hb)
    have hbl := beq_iff_eq.1 (Array.find?_some (p := fun x : LLVM.Block => x.label == u) hb)
    rw [← hbl]
    exact hK b hbm (hbl ▸ hle)

-- the blocks that write a block are the eight stores, 156 to 170
#guard (vadd1024.fn_0.blocks.toList.filter fun b =>
    !vadd1024.fn_0.noWriteAt vadd1024.prog.intrinsics b.label).map (·.label) ==
  [156, 158, 160, 162, 164, 166, 168, 170]

/-- **A run from the start to a load block keeps data bytes**: for every start of
vadd_b1024.ll's kernel, thread `k`, side `s < 2`, guard `j < 8` and run of one frame from the
thread's start on `m` to one frame at load block `accLbl s j` on `m'`, the first `size` bytes of
a block that are data at `m` are data at `m'` (`vadd1024_load_keeps`). -/
theorem vadd1024_data_keeps {s j : Nat} (hs2 : s < 2) (hj : j < 8) {L : Launch} {args : List Val}
    {m₀ : Mem} {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs)) {k : Nat}
    (hk : k < g.threads.size) {m m' : Mem} {w : List Nat} {t' : Thread} {f' : Frame}
    (h : FrameSteps (cs k) (Grid.thread g k) m w t' m') (ht' : t'.frames = [f'])
    (hl' : f'.label = accLbl s j) {cb size : Nat} (hD : m.DataBytes cb size) :
    m'.DataBytes cb size := by
  obtain ⟨blk, hblk, hd⟩ := hD
  obtain ⟨f, hgt, hfn, -⟩ := Grid.start_thread hs hk
  exact ⟨blk, vadd1024_load_keeps hs2 hj (Grid.start_ctx hs k).1 h (congrArg Thread.frames hgt)
    hfn ht' hl' hblk, hd⟩

open MojoProofTest.Dag in
/-- **`run_ends_sum` with a load's data bytes at the run's first memory**: for every side
`s < 3` and guard `j < 8`, the summary `S` of `run_ends_sum` is such that under
`run_ends_sum`'s premises, with the first `size` bytes of `cb` data at `m`, the memory the run
starts on, in place of at its end `m'` at a load (`s < 2`), for a writable or read-only buffer:
the block ends with its pointer facts. The run keeps `cb` (`vadd1024_data_keeps`: it passes no
block that writes). -/
theorem vadd1024_run_data {s j : Nat} (hs3 : s < 3) (hj : j < 8) :
    ∃ S, accSum? s j = some S ∧ ∀ {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat}
      {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx},
      Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs) → L.Valid →
      L.grid .x ≤ 2 ^ 21 → ∀ {n cb : Nat}, args[3]? = some (.bits 32 (BitVec.ofNat 32 n)) →
      n < 2 ^ 31 → args[s]? = some (.ptr ⟨cb, 0⟩) → ∀ {k : Nat}, k < g.threads.size →
      ∀ {m m' : Mem} {w : List Nat} {t' : Thread} {f' : Frame},
      FrameSteps (cs k) (Grid.thread g k) m w t' m' → t'.frames = [f'] →
      f'.label = accLbl s j → f'.pc = 0 → accLbl s j ∈ w.tail →
      ∀ {size al : Nat} {wr : Bool}, m.Buffer cb size al wr →
      (∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64) → 4 * n ≤ size → 4 ∣ al →
      (s < 2 → m.DataBytes cb size) →
      (s = 2 → wr = true ∧ ∃ x : BitVec 32, f'.regs (100 + j) = some (.bits 32 x)) →
      Ends (cs k) t' m' f' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) ∧
        Ptrs (cs k) t' m' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) := by
  obtain ⟨S, hS, hE⟩ := run_ends_sum hs3 hj
  refine ⟨S, hS, ?_⟩
  intro L args m₀ ch ω g cs hs hL hg n cb hn hn31 hx k hk m m' w t' f' h ht' hl' hp' hv
    size al wr hB hF hsz hA hD hW
  exact hE hs hL hg hn hn31 hx hk h ht' hl' hp' hv hB hF hsz hA
    (fun h2 => vadd1024_data_keeps h2 hj hs hk h ht' hl' (hD h2)) hW

open MojoProofTest.Dag in
/-- **`vadd1024_run_data` at a read-only input**: its statement with, at a load (`s < 2`), `cb` a
read-only buffer of `m` (`wr` false, as `Kernel.Foot.Pre.start_bufs` makes a buffer the footprint
does not write) whose first `size` bytes are data at `m`. -/
theorem vadd1024_run_ends_ro {s j : Nat} (hs3 : s < 3) (hj : j < 8) :
    ∃ S, accSum? s j = some S ∧ ∀ {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat}
      {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx},
      Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs) → L.Valid →
      L.grid .x ≤ 2 ^ 21 → ∀ {n cb : Nat}, args[3]? = some (.bits 32 (BitVec.ofNat 32 n)) →
      n < 2 ^ 31 → args[s]? = some (.ptr ⟨cb, 0⟩) → ∀ {k : Nat}, k < g.threads.size →
      ∀ {m m' : Mem} {w : List Nat} {t' : Thread} {f' : Frame},
      FrameSteps (cs k) (Grid.thread g k) m w t' m' → t'.frames = [f'] →
      f'.label = accLbl s j → f'.pc = 0 → accLbl s j ∈ w.tail →
      ∀ {size al : Nat} {wr : Bool}, m.Buffer cb size al wr →
      (∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64) → 4 * n ≤ size → 4 ∣ al →
      (s < 2 → wr = false ∧ m.DataBytes cb size) →
      (s = 2 → wr = true ∧ ∃ x : BitVec 32, f'.regs (100 + j) = some (.bits 32 x)) →
      Ends (cs k) t' m' f' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) ∧
        Ptrs (cs k) t' m' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) := by
  obtain ⟨S, hS, hE⟩ := vadd1024_run_data hs3 hj
  refine ⟨S, hS, ?_⟩
  intro L args m₀ ch ω g cs hs hL hg n cb hn hn31 hx k hk m m' w t' f' h ht' hl' hp' hv
    size al wr hB hF hsz hA hD hW
  exact hE hs hL hg hn hn31 hx hk h ht' hl' hp' hv hB hF hsz hA (fun h2 => (hD h2).2) hW

open MojoProofTest.DagWitness in
-- a store can change a block's bytes: a store of a 32-bit `poison` to block 1 of `memOf 4`, a
-- writable buffer of 4 zero bytes, makes them poison
#guard (memOf 4).buffer? 1 4 16 true && (memOf 4).dataBytes? 1 4 &&
  match (memOf 4).store vadd1024.prog.layout ⟨0, 0⟩ 1 (.int 32) .poison ⟨1, 0⟩ (some 4) with
  | .ok m' => !m'.dataBytes? 1 4
  | .error _ => false

/-- **Every run keeps a read-only input**: for every start of `vadd1024`, thread `k` and run
`FrameSteps (cs k) (Grid.thread g k) m w t' m'` from it, past the stores too, a read-only buffer
`cb` of `m` (`Mem.Buffer` with `wr` false) is block `cb` of `m'`, bytes included
(`Steps.readOnly`: a store to a read-only block fails, and no frame of the start allocates it).
`vadd1024_load_keeps` keeps every block, a writable one too, but only along a run to a load. -/
theorem vadd1024_ro_keeps {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs)) {k : Nat}
    (hk : k < g.threads.size) {m m' : Mem} {w : List Nat} {t' : Thread}
    (h : FrameSteps (cs k) (Grid.thread g k) m w t' m') {cb size al : Nat}
    (hB : m.Buffer cb size al false) : m'.blocks cb = m.blocks cb := by
  obtain ⟨x, hx0, -, -, how, hro, -⟩ := hB
  obtain ⟨f₀, hgt, -, -, -, hal⟩ := Grid.start_thread hs hk
  rw [hx0]
  refine (h.steps.readOnly hro (by rw [how]; exact nofun) hx0 fun f₁ hf₁ hm => ?_).1
  simp only [hgt, List.mem_singleton] at hf₁
  subst hf₁
  rw [hal] at hm
  cases hm

/-- `run_ends_sum`'s premises at a run's end at access block `j` of side `s` with buffers of
`sz` bytes, as a test: the run's labels have the block after the first, and it ends at one frame,
at the block, position 0, with the block's pointer register at byte `512 j` of block `s + 1`
(thread 0's element `128 j`), block `s + 1` a writable buffer of `sz` bytes with alignment 16,
its bytes data at a load (`s < 2`) and `%(100 + j)` a 32-bit word at the store (`s = 2`). -/
def atAcc? (s j sz : Nat) : Option (List Nat × Thread × Mem) → Bool
  | some (w, t, m) => w.tail.contains (accLbl s j) && match t.frames with
    | [f] => f.label == accLbl s j && f.pc == 0 &&
        decide (f.regs (accPtr s j) = some (.ptr ⟨s + 1, ((512 * j : Nat) : Int)⟩)) &&
        m.buffer? (s + 1) sz 16 true && (decide (2 ≤ s) || m.dataBytes? (s + 1) sz) &&
        (decide (s < 2) || match f.regs (100 + j) with
          | some (.bits b _) => b == 32
          | _ => false)
    | _ => false
  | none => false

open MojoProofTest.DagWitness in
/-- `run_ends_sum`'s premises at thread 0's run to access block `j` of side `s` at
`launchW`, `argsOf n` and `memOf sz`, as a test: at the start's memory block `s + 1` is a
writable buffer of `sz` bytes with alignment 16 whose address plus `sz` is at most `2 ^ 64`, and
`atAcc?` accepts the run `toW n sz (accLbl s j)`. -/
def witAt? (n sz s j : Nat) : Bool :=
  (match startOf n sz with
    | .ok (g, _) => g.mem.buffer? (s + 1) sz 16 true && (match g.mem.blocks (s + 1) with
      | some blk => decide (blk.addr + sz ≤ 2 ^ 64)
      | none => false)
    | .error _ => false) && atAcc? s j sz (toW n sz (accLbl s j))

open MojoProofTest.DagWitness MojoProofTest.Dag in
/-- **`run_ends_sum` at thread 0's run of a fixture**: for every count `n < 2^31`, size
`sz ≥ 4 n`, side `s < 3` and guard `j < 8` at which `witAt?` holds, at `launchW` (one block of
128 threads), `argsOf n` and `memOf sz` the start succeeds with grid `g` and contexts `cs`, block
`s + 1` (`x`, `y`, the output) is a writable buffer of `sz` bytes with alignment 16 at `g.mem`,
and thread 0's run of one frame from its start on `g.mem` reaches thread `t` on memory `m` with
one frame `f`, of the kernel, at the entry of access block `j` of side `s`, with the block's
pointer register at byte `512 j` of block `s + 1` (thread 0's offset `128 j`), block `s + 1` a
writable buffer of `sz` bytes at `m`, its bytes data at `m` at a load and `%(100 + j)` a 32-bit
word at the store; and the block ends there with its pointer facts at the summary its check
computes (`accSum? s j`): `run_ends_sum` at `s` and `j`, every premise proved at the
fixture (the run, `f`'s block, position and registers by `witAt?` with `frameTo?_sound`; the
buffer and its fit at `g.mem` and the buffer and data bytes at `m` by `witAt?`,
`Mem.buffer?_sound` and `Mem.dataBytes?_sound`; the launch's and the arguments' by `decide` and
`rfl`). A test of `run_ends_sum` at one launch, not a kernel theorem. -/
theorem vadd1024_wit_at {n sz s j : Nat} (hs3 : s < 3) (hj : j < 8) (hn : n < 2 ^ 31)
    (hsz : 4 * n ≤ sz) (h : witAt? n sz s j = true) : ∃ g cs w t m f,
    startOf n sz = .ok (g, cs) ∧ FrameSteps (cs 0) (Grid.thread g 0) g.mem w t m ∧
    t.frames = [f] ∧ f.fn = vadd1024.fn_0 ∧ f.label = accLbl s j ∧ f.pc = 0 ∧
    f.regs (accPtr s j) = some (.ptr ⟨s + 1, ((512 * j : Nat) : Int)⟩) ∧
    g.mem.Buffer (s + 1) sz 16 true ∧ m.Buffer (s + 1) sz 16 true ∧
    (s < 2 → m.DataBytes (s + 1) sz) ∧
    (s = 2 → ∃ x : BitVec 32, f.regs (100 + j) = some (.bits 32 x)) ∧
    ∃ S, accSum? s j = some S ∧
      Ends (cs 0) t m f [] (Valuation.entry (cs 0) t.k m f, accLbl s j, S) ∧
      Ptrs (cs 0) t m [] (Valuation.entry (cs 0) t.k m f, accLbl s j, S) := by
  simp only [witAt?, Bool.and_eq_true] at h
  obtain ⟨h0, h⟩ := h
  unfold toW at h
  cases hs : startOf n sz with
  | error e => simp only [hs] at h; cases h
  | ok r =>
    obtain ⟨g, cs⟩ := r
    simp only [hs] at h h0
    split at h
    · rename_i hk
      cases hr : frameTo? (cs 0) (accLbl s j) 200 (Grid.thread g 0) g.mem with
      | none => rw [hr] at h; cases h
      | some r =>
        obtain ⟨w, t, m⟩ := r
        rw [hr] at h
        have hS := frameTo?_sound hr
        simp only [atAcc?, Bool.and_eq_true] at h
        obtain ⟨hv, h⟩ := h
        have hv' : accLbl s j ∈ w.tail := by simpa using hv
        split at h
        · rename_i f hf
          simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, decide_eq_true_eq] at h
          obtain ⟨⟨⟨⟨⟨hl, hp⟩, hr'⟩, hB₁⟩, hD⟩, hW⟩ := h
          obtain ⟨hB₀, hF₀⟩ := Bool.and_eq_true _ _ ▸ h0
          have hF : ∃ blk, g.mem.blocks (s + 1) = some blk ∧ blk.addr + sz ≤ 2 ^ 64 := by
            split at hF₀
            · exact ⟨_, ‹_›, of_decide_eq_true hF₀⟩
            · cases hF₀
          have hD' : s < 2 → m.DataBytes (s + 1) sz := fun h2 =>
            Mem.dataBytes?_sound (hD.resolve_left (by omega))
          have hW' : s = 2 → ∃ x : BitVec 32, f.regs (100 + j) = some (.bits 32 x) := fun e => by
            have hW := hW.resolve_left (by omega)
            split at hW
            · rename_i b x hx
              obtain rfl : b = 32 := by simpa using hW
              exact ⟨x, hx⟩
            · cases hW
          obtain ⟨f₀, hf₀, hfn₀, -⟩ :=
            vadd1024_start hs hk (v := .bits 32 (BitVec.ofNat 32 n)) rfl
          obtain ⟨f', hf', hfn', -⟩ := steps_trace hS hf₀
          have hfn : f.fn = vadd1024.fn_0 := by
            rw [← (List.cons.inj (hf'.symm.trans hf)).1]
            exact hfn'.trans hfn₀
          have hB := Mem.buffer?_sound hB₀
          obtain ⟨S, hA, hX⟩ := run_ends_sum hs3 hj
          have hE := hX (L := launchW) (args := argsOf n) (m₀ := memOf sz) (ch := fun _ => 0)
            (ω := fun _ _ => 0) hs
            (launch2_valid ⟨by decide, by decide, by decide, by decide, by decide, by decide,
              by decide⟩) (by decide) (n := n) (cb := s + 1) rfl hn
            (by interval_cases s <;> rfl) hk hS hf hl hp hv' (size := sz) (al := 16)
            (wr := true) hB hF hsz (by decide) hD' (fun e => ⟨rfl, hW' e⟩)
          exact ⟨g, cs, w, t, m, f, rfl, hS, hf, hfn, hl, hp, hr', hB, Mem.buffer?_sound hB₁,
            hD', hW', S, hA, hE⟩
        · cases h
    · cases h

open MojoProofTest.DagWitness MojoProofTest.Dag in
/-- **`run_ends_sum` at a run of the fixture**: at `MojoProofTest.DagWitness`'s launch
`launchW` (one block of 128 threads), arguments `argsW` and memory `memW`, the start succeeds
with grid `g` and contexts `cs`, and thread 0's run of one frame from its start on `g.mem`
reaches thread `t` on memory `m` with one frame `f`, of the kernel, at block 108's entry (the
load of `x` that guard 0 predicates), `%29` holding the pointer to offset 0 of `x`'s block 1 and
block 1 a writable buffer of 4 data bytes with alignment 16 at `m`, and the block ends there with
its pointer facts: `vadd1024_wit_at` at `n = 1`, 4 bytes, `s = 0` and `j = 0`, `witAt?` by
`decide +kernel`. A test at one launch, not a kernel theorem. -/
theorem vadd1024_wit_access : ∃ g cs w t m f, startW = .ok (g, cs) ∧
    FrameSteps (cs 0) (Grid.thread g 0) g.mem w t m ∧ t.frames = [f] ∧ f.fn = vadd1024.fn_0 ∧
    f.label = 108 ∧ f.pc = 0 ∧ f.regs 29 = some (.ptr ⟨1, 0⟩) ∧ m.Buffer 1 4 16 true ∧
    m.DataBytes 1 4 ∧ ∃ S, Ends (cs 0) t m f [] (Valuation.entry (cs 0) t.k m f, 108, S) ∧
      Ptrs (cs 0) t m [] (Valuation.entry (cs 0) t.k m f, 108, S) := by
  obtain ⟨g, cs, w, t, m, f, hs, hS, hf, hfn, hl, hp, hr, -, hB, hD, -, S, -, hE⟩ :=
    vadd1024_wit_at (n := 1) (sz := 4) (s := 0) (j := 0) (by decide) (by decide) (by decide)
      (by decide) (by decide +kernel)
  exact ⟨g, cs, w, t, m, f, hs, hS, hf, hfn, hl, hp, hr, hB, hD (by decide), S, hE⟩

open MojoProofTest.DagWitness MojoProofTest.Dag in
/-- **`run_ends_sum` at the load of `y` and the store of a run of the fixture**: at
`launchW` (one block of 128 threads), `argsW` and `memW`, for side `s` 1 (the load of `y`, block
132) or 2 (the store, block 156) at guard 0, the start succeeds with grid `g` and contexts `cs`,
block `s + 1` (`y`, the output) is a writable buffer of 4 bytes with alignment 16 at `g.mem`, and
thread 0's run of one frame from its start on `g.mem` reaches thread `t` on memory `m` with one
frame `f`, of the kernel, at the block's entry, with block 2's bytes data at `m` at `s = 1` and
`%100`, the stored word, a 32-bit word at `s = 2`, and the block ends there with its pointer
facts: `vadd1024_wit_at` at `n = 1`, 4 bytes, `s` and `j = 0`, `witAt?` by `decide +kernel`.
A test at one launch, not a kernel theorem. -/
theorem vadd1024_wit_ends {s : Nat} (hs1 : 1 ≤ s) (hs3 : s < 3) : ∃ g cs w t m f,
    startW = .ok (g, cs) ∧ FrameSteps (cs 0) (Grid.thread g 0) g.mem w t m ∧ t.frames = [f] ∧
    f.fn = vadd1024.fn_0 ∧ f.label = accLbl s 0 ∧ f.pc = 0 ∧ g.mem.Buffer (s + 1) 4 16 true ∧
    (s = 1 → m.DataBytes 2 4) ∧ (s = 2 → ∃ x : BitVec 32, f.regs 100 = some (.bits 32 x)) ∧
    ∃ S, Ends (cs 0) t m f [] (Valuation.entry (cs 0) t.k m f, accLbl s 0, S) ∧
      Ptrs (cs 0) t m [] (Valuation.entry (cs 0) t.k m f, accLbl s 0, S) := by
  obtain ⟨g, cs, w, t, m, f, hs, hS, hf, hfn, hl, hp, -, hB, -, hD, hW, S, -, hE⟩ :=
    vadd1024_wit_at (n := 1) (sz := 4) (j := 0) hs3 (by decide) (by decide) (by decide)
      (by interval_cases s <;> decide +kernel)
  exact ⟨g, cs, w, t, m, f, hs, hS, hf, hfn, hl, hp, hB, fun e => by subst e; exact hD (by decide),
    hW, S, hE⟩

open MojoProofTest.DagWitness in
/-- **`run_ends_sum` at guard 7 of a run of a fixture**: at `launchW` (one block of 128
threads), `argsOf 897` and `memOf 3588` (`n = 897` and three blocks of `4 n` bytes), for each side
`s < 3`, the start succeeds with grid `g` and contexts `cs`, and thread 0's run of one frame from
its start on `g.mem` reaches thread `t` on memory `m` with one frame `f`, of the kernel, at the
entry of access block 7 of side `s` (block 129, the load of `x`; 153, the load of `y`; 170, the
store), with the block's pointer register at byte 3584 of block `s + 1`, element 896, the last
below `n`; block `s + 1` a writable buffer of 3588 bytes with alignment 16 at `g.mem` and at `m`,
its bytes data at `m` at a load and `%107` a 32-bit word at the store; and the block ends there
with its pointer facts at the summary `accSum? s 7`: `vadd1024_wit_at` at these, `witAt?` by
`decide +kernel`. Not met trivially: thread 0's runs to these blocks take 16, 32 and 48 labels,
through each earlier guard's blocks, and at `n = 896` its run takes none of them (the `#guard`s
after it). A test at one launch, not a kernel theorem. -/
theorem vadd1024_wit_last {s : Nat} (hs3 : s < 3) : ∃ g cs w t m f,
    startOf 897 3588 = .ok (g, cs) ∧ FrameSteps (cs 0) (Grid.thread g 0) g.mem w t m ∧
    t.frames = [f] ∧ f.fn = vadd1024.fn_0 ∧ f.label = accLbl s 7 ∧ f.pc = 0 ∧
    f.regs (accPtr s 7) = some (.ptr ⟨s + 1, 3584⟩) ∧
    g.mem.Buffer (s + 1) 3588 16 true ∧ m.Buffer (s + 1) 3588 16 true ∧
    (s < 2 → m.DataBytes (s + 1) 3588) ∧
    (s = 2 → ∃ x : BitVec 32, f.regs 107 = some (.bits 32 x)) ∧
    ∃ S, accSum? s 7 = some S ∧
      Ends (cs 0) t m f [] (Valuation.entry (cs 0) t.k m f, accLbl s 7, S) ∧
      Ptrs (cs 0) t m [] (Valuation.entry (cs 0) t.k m f, accLbl s 7, S) :=
  vadd1024_wit_at (n := 897) (sz := 3588) (j := 7) hs3 (by decide) (by decide) (by decide)
    (by interval_cases s <;> decide +kernel)

open MojoProofTest.DagWitness in
-- thread 0's runs to guard 7's blocks 129, 153 and 170 at `n = 897` take 16, 32 and 48 labels
#guard [129, 153, 170].map (fun v => (toW 897 3588 v).map (·.1.length)) ==
  [some 16, some 32, some 48]

open MojoProofTest.DagWitness in
-- at `n = 896` thread 0's offset 896 at guard 7 is not below `n`: its run to its `ret` takes
-- none of the three blocks
#guard match startOf 896 3588 with
  | .ok (g, cs) => (frameSteps? (cs 0) 200 (Grid.thread g 0) g.mem).any
    fun (w, _) => !w.contains 129 && !w.contains 153 && !w.contains 170
  | .error _ => false

open MojoProofTest.DagWitness in
-- `vadd1024_wit_last`'s summary at the load of `x` read off `accSum? 0 7`: its node 0 is the load
-- at block 129 through `%43`, so its pointer facts give the steps to that load with its pointer
-- at byte 3584 of `x`'s block 1
example : ∃ g cs w t m, startOf 897 3588 = .ok (g, cs) ∧
    FrameSteps (cs 0) (Grid.thread g 0) g.mem w t m ∧
    PtrAt (cs 0) t m [] vadd1024.fn_0 129 0 true (.ok (.ptr ⟨1, 3584⟩)) := by
  obtain ⟨g, cs, w, t, m, f, hs, hS, -, hfn, -, -, hr, -, -, -, -, S, hA, -, hP⟩ :=
    vadd1024_wit_last (s := 0) (by decide)
  have hN : (accSum? 0 7).map (·.nodes) = some [.load 129 0 (.reg 43)] := by decide +kernel
  simp only [hA, Option.map_some, Option.some.injEq] at hN
  have h := hP.1 0 129 0 (.reg 43) (by rw [hN]; rfl)
  rw [SVal.eval_reg (V := Valuation.entry (cs 0) t.k m f) (r := 43) hr] at h
  rw [← hfn]
  exact ⟨g, cs, w, t, m, hs, hS, h⟩

open MojoProofTest.DagWitness in
-- the same at the store: `accSum? 2 7`'s one effect is the store at block 170 of `%107` through
-- `%91`, so its pointer facts give the steps to that store with its pointer at byte 3584 of the
-- output's block 3
example : ∃ g cs w t m, startOf 897 3588 = .ok (g, cs) ∧
    FrameSteps (cs 0) (Grid.thread g 0) g.mem w t m ∧
    PtrAt (cs 0) t m [] vadd1024.fn_0 170 0 false (.ok (.ptr ⟨3, 3584⟩)) := by
  obtain ⟨g, cs, w, t, m, f, hs, hS, -, hfn, -, -, hr, -, -, -, -, S, hA, -, hP⟩ :=
    vadd1024_wit_last (s := 2) (by decide)
  have hE : (accSum? 2 7).map (·.effs) = some [.store 170 0 (.reg 107) (.reg 91)] := by
    decide +kernel
  simp only [hA, Option.map_some, Option.some.injEq] at hE
  have h := (hP.2 170 0 (.reg 107) (.reg 91) (by rw [hE]; simp)).1
  rw [SVal.eval_reg (V := Valuation.entry (cs 0) t.k m f) (r := 91) hr] at h
  rw [← hfn]
  exact ⟨g, cs, w, t, m, hs, hS, h⟩

open MojoProofTest.DagWitness in
-- thread 1, whose offset 1 is not below `n = 1`, reaches neither block: its run gets to its `ret`
-- first
example : (match startW with
    | .ok (g, cs) => (frameTo? (cs 1) 132 200 (Grid.thread g 1) g.mem).isNone &&
      (frameTo? (cs 1) 156 200 (Grid.thread g 1) g.mem).isNone
    | .error _ => false) = true := by decide +kernel

open MojoProofTest.Dag in
-- the cut check refuses block 108, the load of `x` at guard 0, which `vadd1024_ptr`'s blocks 130
-- and 154 pass: the entry block's branch to block 109, past it, does not go to it
example : vadd1024.fn_0.cutAt vadd1024.fn_0.pos 108 = false := by decide +kernel

open MojoProofTest.DagWitness in
/-- `memOf sz` with blocks 1 and 2 (`x` and `y`) read-only, as `Kernel.Foot.Pre.start_bufs` makes
the buffers that the kernel's footprint does not write. -/
def memRO (sz : Nat) : Mem :=
  let l := vadd1024.prog.layout
  let (m, _) := ({} : Mem).alloc l 1 sz 16 true true .all 0x100 0x100
    (List.replicate sz (.byte 0))
  let (m, _) := m.alloc l 1 sz 16 true true .all 0x200 0x200 (List.replicate sz (.byte 0))
  let (m, _) := m.alloc l 1 sz 16 true false .all 0x300 0x300
  m

open MojoProofTest.DagWitness in
/-- The start at `launchW`, `argsW` and `memRO 4`, address choice and oracle 0. -/
def startRO : Except Fault (Grid × (Nat → Ctx)) :=
  Grid.start vadd1024.prog vadd1024.fn_0 launchW argsW (memRO 4) (fun _ => 0) (fun _ _ => 0)

open MojoProofTest.DagWitness in
/-- `vadd1024_run_ends_ro`'s premises at thread 0's run to block 108 (the load of `x` at guard 0)
from `startRO`, as a test: at the start's memory block 1 is a read-only buffer of 4 data bytes
with alignment 16 whose address plus 4 is at most `2 ^ 64`, the grid has a thread, and the run
`frameTo?` finds ends at one frame, at block 108, position 0, with block 108 among its labels
after the first. -/
def roAt? : Bool :=
  match startRO with
  | .ok (g, cs) => g.mem.buffer? 1 4 16 false && g.mem.dataBytes? 1 4 &&
    (match g.mem.blocks 1 with
      | some blk => decide (blk.addr + 4 ≤ 2 ^ 64)
      | none => false) && decide (0 < g.threads.size) &&
    match frameTo? (cs 0) (accLbl 0 0) 200 (Grid.thread g 0) g.mem with
    | some (w, t, _) => w.tail.contains (accLbl 0 0) && match t.frames with
      | [f] => f.label == accLbl 0 0 && f.pc == 0
      | _ => false
    | none => false
  | .error _ => false

open MojoProofTest.DagWitness MojoProofTest.Dag in
/-- **`vadd1024_run_ends_ro` at a run of a fixture with read-only inputs**: at `launchW` (one
block of 128 threads), `argsW` and `memRO 4` (`x` and `y` read-only), the start succeeds with
grid `g` and contexts `cs`, block 1 (`x`) is a read-only buffer of 4 data bytes with alignment 16
at `g.mem`, and thread 0's run of one frame from its start on `g.mem` reaches thread `t` on
memory `m` with one frame `f` at block 108's entry (the load of `x` that guard 0 predicates), and
the block ends there with its pointer facts at the summary `accSum? 0 0`: every premise of
`vadd1024_run_ends_ro` at `s = 0`, `j = 0`, proved at the fixture (`roAt?` by `decide +kernel`,
with `frameTo?_sound`, `Mem.buffer?_sound` and `Mem.dataBytes?_sound`), the data bytes at the
start's memory. A test at one launch, not a kernel theorem. -/
theorem vadd1024_wit_ro : ∃ g cs w t m f, startRO = .ok (g, cs) ∧
    g.mem.Buffer 1 4 16 false ∧ g.mem.DataBytes 1 4 ∧
    FrameSteps (cs 0) (Grid.thread g 0) g.mem w t m ∧ t.frames = [f] ∧ f.label = 108 ∧
    f.pc = 0 ∧ ∃ S, accSum? 0 0 = some S ∧
      Ends (cs 0) t m f [] (Valuation.entry (cs 0) t.k m f, 108, S) ∧
      Ptrs (cs 0) t m [] (Valuation.entry (cs 0) t.k m f, 108, S) := by
  have h : roAt? = true := by decide +kernel
  unfold roAt? at h
  cases hs : startRO with
  | error e => simp only [hs] at h; cases h
  | ok r =>
    obtain ⟨g, cs⟩ := r
    simp only [hs, Bool.and_eq_true, decide_eq_true_eq] at h
    obtain ⟨⟨⟨⟨hB, hD⟩, hF₀⟩, hk⟩, h⟩ := h
    have hF : ∃ blk, g.mem.blocks 1 = some blk ∧ blk.addr + 4 ≤ 2 ^ 64 := by
      split at hF₀
      · exact ⟨_, ‹_›, of_decide_eq_true hF₀⟩
      · cases hF₀
    cases hr : frameTo? (cs 0) (accLbl 0 0) 200 (Grid.thread g 0) g.mem with
    | none => rw [hr] at h; cases h
    | some r =>
      obtain ⟨w, t, m⟩ := r
      rw [hr] at h
      simp only [Bool.and_eq_true] at h
      obtain ⟨hv, h⟩ := h
      have hv' : accLbl 0 0 ∈ w.tail := by simpa using hv
      split at h
      · rename_i f hf
        simp only [Bool.and_eq_true, beq_iff_eq] at h
        obtain ⟨hl, hp⟩ := h
        have hS := frameTo?_sound hr
        have hB' := Mem.buffer?_sound hB
        have hD' := Mem.dataBytes?_sound hD
        obtain ⟨S, hA, hX⟩ := vadd1024_run_ends_ro (s := 0) (j := 0) (by decide) (by decide)
        exact ⟨g, cs, w, t, m, f, rfl, hB', hD', hS, hf, hl, hp, S, hA,
          hX (L := launchW) (args := argsW) (m₀ := memRO 4) (ch := fun _ => 0)
            (ω := fun _ _ => 0) hs
            (launch2_valid ⟨by decide, by decide, by decide, by decide, by decide, by decide,
              by decide⟩) (by decide) (n := 1) (cb := 1) rfl (by decide) rfl hk hS hf hl hp hv'
            (size := 4) (al := 16) (wr := false) hB' hF (by decide) (by decide)
            (fun _ => ⟨rfl, hD'⟩) (fun e => absurd e (by decide))⟩
      · cases h

open MojoProofTest.DagWitness in
/-- `Mem.load_int_bits` at `memRO 4`: a 32-bit load from block 1 (`x`) at offset 0, whose 4 bytes
are data (`Mem.dataBytes?_sound`), gives a word. The load succeeds there (the `#guard` after). -/
theorem vadd1024_load_x_int {v : Val}
    (h : (memRO 4).load vadd1024.prog.layout ⟨0, 0⟩ 1 (.int 32) ⟨1, 0⟩ (some 4) = .ok v) :
    ∃ b : BitVec 32, v = .bits 32 b := by
  obtain ⟨blk, hb, hd⟩ :=
    Mem.dataBytes?_sound (show (memRO 4).dataBytes? 1 4 = true by decide +kernel)
  refine Mem.load_int_bits (by decide) h hb fun i hi => ?_
  have h' := hd i (by omega)
  split at h'
  · rename_i b e
    exact ⟨b, by simpa using e⟩
  · cases h'

open MojoProofTest.DagWitness in
/-- `Mem.load_fp_bits` at `memRO 4`: a `float` load from block 1 at offset 0 gives a 32-bit
word. -/
theorem vadd1024_load_x_fp {v : Val}
    (h : (memRO 4).load vadd1024.prog.layout ⟨0, 0⟩ 1 (.fp .float) ⟨1, 0⟩ (some 4) = .ok v) :
    ∃ b : BitVec 32, v = .bits 32 b := by
  obtain ⟨blk, hb, hd⟩ :=
    Mem.dataBytes?_sound (show (memRO 4).dataBytes? 1 4 = true by decide +kernel)
  refine Mem.load_fp_bits (by decide) h hb fun i hi => ?_
  have h' := hd i (Nat.lt_of_lt_of_le hi (by decide))
  split at h'
  · rename_i b e
    exact ⟨b, by simpa using e⟩
  · cases h'

-- the loads succeed at `memRO 4`, so the examples' premises are met; and the width premise is
-- needed: an `i1` from the data byte 2 is `poison` (a nonzero padding bit)
#guard (match (memRO 4).load vadd1024.prog.layout ⟨0, 0⟩ 1 (.int 32) ⟨1, 0⟩ (some 4),
    (memRO 4).load vadd1024.prog.layout ⟨0, 0⟩ 1 (.fp .float) ⟨1, 0⟩ (some 4) with
  | .ok (.bits 32 _), .ok (.bits 32 _) => true
  | _, _ => false) &&
  match vadd1024.prog.layout.decode (.int 1) [.byte 2] with
  | some .poison => true
  | _ => false

open MojoProofTest.Dag in
/-- **vadd_b1024.ll's stored word is a word along a run past its definitions**: for every context
`c` of `vadd1024.prog`, guard `j < 8` and run `FrameSteps c t m w t' m'` of a frame of
`vadd1024.fn_0` at its first block (6) to a frame `f'` whose labels `w` include the store block
`accLbl 2 j`: if `f'` holds 32-bit words at `%(44 + 2 j)` and `%(68 + 2 j)`, the `phi`s of the
joins after the loads of `x` (block `109 + 3 j`) and `y` (block `133 + 3 j`), it holds a 32-bit
word at `%(100 + j)`. The run passed the four statements that define it, found by
`Func.wordChain` (by `decide +kernel`, each block, position and operand computed): the joins'
`bitcast i32 … to float` to `%(45 + 2 j)` and `%(69 + 2 j)`, the `fadd` without flags of the two
to `%(92 + j)` and its `bitcast float … to i32` (`FrameSteps.word_chain`). One kernel's proof: the
registers are vadd_b1024.ll's. -/
theorem vadd1024_word {c : Ctx} {t t' : Thread} {m m' : Mem} {w : List Nat} {f f' : Frame}
    {rest rest' : List Frame} {j : Nat} {a b : BitVec 32} (hj : j < 8)
    (hP : c.prog = vadd1024.prog) (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (ht' : t'.frames = f' :: rest') (hfn : f.fn = vadd1024.fn_0) (hl : f.label = 6)
    (hv : accLbl 2 j ∈ w) (ha : f'.regs (44 + 2 * j) = some (.bits 32 a))
    (hb : f'.regs (68 + 2 * j) = some (.bits 32 b)) :
    ∃ x : BitVec 32, f'.regs (100 + j) = some (.bits 32 x) := by
  have hF : f.fn.forwardBy vadd1024.fn_0.pos = true := by rw [hfn]; exact vadd1024_forward
  have hS : f.fn.ssa = true := by rw [hfn]; exact vadd1024_ssa
  refine h.word_chain hf ht' hF hS hv (base := [(44 + 2 * j, 32), (68 + 2 * j, 32)]) ?_
    (fuel := 3) ?_
  · intro p hp
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
    rcases hp with rfl | rfl
    exacts [⟨a, ha⟩, ⟨b, hb⟩]
  · rw [hfn, hl, hP]
    interval_cases j <;> decide +kernel

open MojoProofTest.Dag in
/-- **`run_ends_sum` with the store's word from the joins**: its conclusion with, at the
store (`s = 2`), 32-bit words at the joins' `phi`s `%(44 + 2 j)` and `%(68 + 2 j)` of `f'` in
place of the stored word `%(100 + j)`, which the run's `bitcast`s and `fadd` then give
(`vadd1024_word`, from the thread's frame at the start, `vadd1024_start`). `vadd1024_run_word`'s
premises give these (`vadd1024_data_keeps`, `vadd1024_joins_of_data`), so it is a corollary. -/
theorem vadd1024_run_phi {s j : Nat} (hs3 : s < 3) (hj : j < 8) :
    ∃ S, accSum? s j = some S ∧ ∀ {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat}
      {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx},
      Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs) → L.Valid →
      L.grid .x ≤ 2 ^ 21 → ∀ {n cb : Nat}, args[3]? = some (.bits 32 (BitVec.ofNat 32 n)) →
      n < 2 ^ 31 → args[s]? = some (.ptr ⟨cb, 0⟩) → ∀ {k : Nat}, k < g.threads.size →
      ∀ {m m' : Mem} {w : List Nat} {t' : Thread} {f' : Frame},
      FrameSteps (cs k) (Grid.thread g k) m w t' m' → t'.frames = [f'] →
      f'.label = accLbl s j → f'.pc = 0 → accLbl s j ∈ w.tail →
      ∀ {size al : Nat} {wr : Bool}, m.Buffer cb size al wr →
      (∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64) → 4 * n ≤ size → 4 ∣ al →
      (s < 2 → m'.DataBytes cb size) →
      (s = 2 → wr = true ∧ (∃ a : BitVec 32, f'.regs (44 + 2 * j) = some (.bits 32 a)) ∧
        ∃ b : BitVec 32, f'.regs (68 + 2 * j) = some (.bits 32 b)) →
      Ends (cs k) t' m' f' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) ∧
        Ptrs (cs k) t' m' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) := by
  obtain ⟨S, hS, hE⟩ := run_ends_sum hs3 hj
  refine ⟨S, hS, ?_⟩
  intro L args m₀ ch ω g cs hs hL hg n cb hn hn31 hx k hk m m' w t' f' h ht' hl' hp' hv
    size al wr hB hF hsz hA hD hW
  refine hE hs hL hg hn hn31 hx hk h ht' hl' hp' hv hB hF hsz hA hD fun e => ?_
  subst e
  obtain ⟨hwr, ⟨a, ha⟩, b, hb⟩ := hW rfl
  obtain ⟨f, hf, hfn, hl, -, -⟩ := vadd1024_start hs hk hn
  obtain ⟨hP, -⟩ := Grid.start_ctx hs k
  exact ⟨hwr, vadd1024_word hj hP h hf ht' hfn hl (List.mem_of_mem_tail hv) ha hb⟩

open MojoProofTest.DagWitness in
-- `vadd1024_run_phi`'s premise at a run: thread 0's run to block 170 at `n = 897` holds 32-bit
-- words at each join's `phi`s `%(44 + 2 j)` and `%(68 + 2 j)` and at `%(100 + j)`, for `j < 8`
#guard match toW 897 3588 170 with
  | some (_, t, _) => match t.frames with
    | [f] => (List.range 8).all fun j => [44 + 2 * j, 68 + 2 * j, 100 + j].all fun r =>
      match f.regs r with
      | some (.bits b _) => b == 32
      | _ => false
    | _ => false
  | none => false

open MojoProofTest.Dag in
/-- **vadd_b1024.ll's joins after its loads take the load's register value or 0, at the edge's
step**: for every context `c`, side `s < 2`, guard `j < 8` and run `FrameSteps c t m w t' m'` of a
frame of `vadd1024.fn_0` whose labels take the edge from `u` into the join `accLbl s j + 1` after
access block `j` (block `109 + 3 j` after `x`'s, `133 + 3 j` after `y`'s), `u` the branch
`accBr s j` or the load block `accLbl s j`: the steps from `t` on `m` reach a thread `t₀` on `m₀`
whose frames are `g :: rest`, `g` at block `u`, whose step gives `t₁` on `m₁` with frames
`f₁ :: rest`, `f₁` at the join and position `phiCount f.fn (accLbl s j + 1)`; `f₁` holds at its
`phi` `%(44 + 24 s + 2 j)` `g`'s value at the load's register `%(accLbl s j + 2)` when `u` is the
load block, else the word 0 (the predicated load's default; `FrameSteps.phis_edge` at the join's
one `phi`, by evaluation). One kernel's proof: the blocks and registers are vadd_b1024.ll's. -/
theorem vadd1024_join_edge {c : Ctx} {t t' : Thread} {m m' : Mem} {w w₀ w' : List Nat}
    {f : Frame} {rest : List Frame} {s j u : Nat} (hs : s < 2) (hj : j < 8)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0)
    (hw : w = w₀ ++ u :: (accLbl s j + 1) :: w') (hu : u = accBr s j ∨ u = accLbl s j) :
    ∃ t₀ m₀ g t₁ m₁ f₁, Steps c t m t₀ m₀ ∧ t₀.frames = g :: rest ∧ g.fn = f.fn ∧ g.label = u ∧
      step c t₀ m₀ = .ok (.next t₁ m₁) ∧
      FrameSteps c t m (w₀ ++ [u, accLbl s j + 1]) t₁ m₁ ∧ t₁.frames = f₁ :: rest ∧
      f₁.fn = f.fn ∧ f₁.label = accLbl s j + 1 ∧ f₁.pc = phiCount f.fn (accLbl s j + 1) ∧
      FrameSteps c t₁ m₁ ((accLbl s j + 1) :: w') t' m' ∧
      f₁.regs (44 + 24 * s + 2 * j) =
        if u = accLbl s j then g.regs (accLbl s j + 2) else some (.bits 32 0) := by
  have hP : phiOps f.fn u (accLbl s j + 1) = some [(some (44 + 24 * s + 2 * j), .int 32,
      if u = accLbl s j then .loc (accLbl s j + 2) else .int 0)] := by
    rw [hfn]
    rcases hu with rfl | rfl
    · rw [ite_eq_right (by interval_cases s <;> interval_cases j <;> decide)]
      interval_cases s <;> interval_cases j <;> rfl
    · rw [ite_eq_left rfl]
      interval_cases s <;> interval_cases j <;> rfl
  obtain ⟨t₀, m₀, g, -, t₁, m₁, f₁, hS, h₀, hg, hgl, -, -, hst, hW, h₁, hfn₁, hl, hp, hR, xs, hx,
    hr⟩ := h.phis_edge hf hw hP
  refine ⟨t₀, m₀, g, t₁, m₁, f₁, hS, h₀, hg, hgl, hst, hW, h₁, hfn₁, hl, hp, hR, ?_⟩
  cases hv : evalV (c.scope m₀ g t₀.k) (.int 32)
      (if u = accLbl s j then .loc (accLbl s j + 2) else .int 0) with
  | error e => simp [evalOps, hv] at hx
  | ok x =>
    simp only [evalOps, hv, Except.ok.injEq] at hx
    subst hx
    rw [hr]
    simp only [List.map_cons, List.map_nil, setRegs, eq_self, ↓reduceIte]
    split
    · rename_i hq
      rw [ite_eq_left hq] at hv
      cases hg : g.regs (accLbl s j + 2) with
      | none =>
        simp [evalV, Ctx.scope, hg] at hv
      | some y =>
        have e := evalV_loc (s := c.scope m₀ g t₀.k) (t := .int 32)
          (show (c.scope m₀ g t₀.k).regs (accLbl s j + 2) = some y from hg)
        rw [e] at hv
        cases hv
        rfl
    · rename_i hq
      rw [ite_eq_right hq] at hv
      obtain rfl := Except.ok.inj (hv.symm.trans (evalV_int_ofNat (c.scope m₀ g t₀.k) 32 0))
      rfl

open MojoProofTest.Dag in
/-- **vadd_b1024.ll's joins after its loads take the load's register value or 0**: for every
context `c`, side `s < 2`, guard `j < 8` and run `FrameSteps c t m w t' m'` of a frame of
`vadd1024.fn_0` whose labels take the edge from `u` into the join `accLbl s j + 1` after access
block `j` (block `109 + 3 j` after `x`'s, `133 + 3 j` after `y`'s), `u` the branch `accBr s j` or
the load block `accLbl s j`: the frame at the join's entry holds at its `phi`
`%(44 + 24 s + 2 j)` the frame `g` before the edge's value at the load's register
`%(accLbl s j + 2)` when `u` is the load block, else the word 0 (`vadd1024_join_edge`, without the
edge's step). One kernel's proof: the blocks and registers are vadd_b1024.ll's. -/
theorem vadd1024_join {c : Ctx} {t t' : Thread} {m m' : Mem} {w w₀ w' : List Nat} {f : Frame}
    {rest : List Frame} {s j u : Nat} (hs : s < 2) (hj : j < 8) (h : FrameSteps c t m w t' m')
    (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0)
    (hw : w = w₀ ++ u :: (accLbl s j + 1) :: w') (hu : u = accBr s j ∨ u = accLbl s j) :
    ∃ t₀ m₀ g t₁ m₁ f₁, Steps c t m t₀ m₀ ∧ t₀.frames = g :: rest ∧ g.label = u ∧
      FrameSteps c t m (w₀ ++ [u, accLbl s j + 1]) t₁ m₁ ∧ t₁.frames = f₁ :: rest ∧
      f₁.label = accLbl s j + 1 ∧ FrameSteps c t₁ m₁ ((accLbl s j + 1) :: w') t' m' ∧
      f₁.regs (44 + 24 * s + 2 * j) =
        if u = accLbl s j then g.regs (accLbl s j + 2) else some (.bits 32 0) := by
  obtain ⟨t₀, m₀, g, t₁, m₁, f₁, hS, h₀, -, hgl, -, hW, h₁, -, hl, -, hR, hr⟩ :=
    vadd1024_join_edge hs hj h hf hfn hw hu
  exact ⟨t₀, m₀, g, t₁, m₁, f₁, hS, h₀, hgl, hW, h₁, hl, hR, hr⟩

open MojoProofTest.Dag in
/-- **At a taken load of vadd_b1024.ll, the load's register holds the word of the input's
element**: for side `s < 2` (`x`, `y`), guard `j < 8`, a start
`Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs)` of a valid launch of at
most `2 ^ 21` blocks along `x`, `n < 2 ^ 31` at `args[3]`, `args[s]` the pointer to offset 0 of
block `cb`, and thread `k`'s run `FrameSteps (cs k) (Grid.thread g k) m w t' m'` to one frame
`f'` whose labels `w = w₀ ++ accLbl s j :: v :: w'` enter the load block after the first label and
leave it: if `cb` is a buffer of `size ≥ 4 n` bytes at `m` under `2 ^ 64` whose bytes are data,
the run's prefix to the load block ends at a frame `f₂` at position 0 on a memory `m₂` with `cb`'s
block as at `m`, from which the `i32` load at element `ctaid.x * 2 ^ 10 + tid.x % 128 + 128 j` of
`cb` gives a word `x`, and `f'` holds `x` at `%(accLbl s j + 2)`. The guard holds there
(`vadd1024_guard_grid`), the pointer is `vadd1024_xptr`'s or `vadd1024_ptr`'s on the prefix, the
prefix keeps `cb` (`vadd1024_load_keeps`) and the data bytes give a word (`Mem.load_int_bits`), at
`FrameSteps.load_at`. One kernel's proof: the blocks and registers are vadd_b1024.ll's. -/
theorem vadd1024_load_at {s j : Nat} (hs2 : s < 2) (hj : j < 8) {L : Launch} {args : List Val}
    {m₀ : Mem} {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs)) (hL : L.Valid)
    (hg : L.grid .x ≤ 2 ^ 21) {n cb : Nat} (hn : args[3]? = some (.bits 32 (BitVec.ofNat 32 n)))
    (hn31 : n < 2 ^ 31) (hx : args[s]? = some (.ptr ⟨cb, 0⟩)) {k : Nat} (hk : k < g.threads.size)
    {m m' : Mem} {w w₀ w' : List Nat} {t' : Thread} {f' : Frame} {v : Nat}
    (h : FrameSteps (cs k) (Grid.thread g k) m w t' m') (ht' : t'.frames = [f'])
    (hw : w = w₀ ++ accLbl s j :: v :: w') (h0 : w₀ ≠ []) {size al : Nat} {wr : Bool}
    (hB : m.Buffer cb size al wr) (hF : ∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64)
    (hsz : 4 * n ≤ size) (hD : m.DataBytes cb size) :
    ∃ t₂ m₂ f₂ x, FrameSteps (cs k) (Grid.thread g k) m (w₀ ++ [accLbl s j]) t₂ m₂ ∧
      t₂.frames = [f₂] ∧ f₂.label = accLbl s j ∧ f₂.pc = 0 ∧ m₂.blocks cb = m.blocks cb ∧
      m₂.load vadd1024.prog.layout (cs k).who 1 (.int 32) ⟨cb, ((((L.env k).sreg .ctaid .x *
        2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j) * 4 : Nat) : Int)⟩
        (some (vadd1024.prog.layout.alignOf (some 4) (.int 32))) = .ok (.bits 32 x) ∧
      f'.regs (accLbl s j + 2) = some (.bits 32 x) := by
  obtain ⟨f, hf, hfn, hl, hp0, -⟩ := vadd1024_start hs hk hn
  obtain ⟨hP, -, hc, -⟩ := Grid.start_ctx hs k
  have hT0 : ∀ s < 2, ∀ j < 8, ((vadd1024.fn_0.blocks.find? (·.label == accLbl s j)).any
      fun (b : LLVM.Block) => match (b.stmts[0]? : Option Stmt) with
      | some ⟨some r, .load false (.int 32) ⟨.ptr 1, .loc a⟩ (some 4), _⟩ =>
        r == accLbl s j + 2 && a == accPtr s j
      | _ => false) = true := by
    decide +kernel
  have hT := hT0 s hs2 j hj
  have hφ := (acc_at (s := s) (by omega) hj).2.1
  cases hb : vadd1024.fn_0.blocks.find? (·.label == accLbl s j) with
  | none => rw [hb] at hT; cases hT
  | some b =>
  rw [hb, Option.any_some] at hT
  split at hT
  swap
  · cases hT
  simp only [Bool.and_eq_true, beq_iff_eq] at hT
  obtain ⟨rfl, rfl⟩ := hT
  obtain ⟨hi0, hst⟩ := Array.getElem?_eq_some_iff.1 ‹b.stmts[0]? = some _›
  have hv : accLbl s j ∈ w.tail := by
    obtain ⟨a, w₁, rfl⟩ := List.exists_cons_of_ne_nil h0
    subst hw
    simp
  obtain ⟨b', hu, hT', hp⟩ := acc_br (by omega : s < 3) hj
  have hlt := (guard_grid_stmt hs hL hg hn hn31 hk hj h hu hT' (by omega) hp hv).1
  obtain ⟨t₂, m₂, f₂, pv, q, val, hR, h₂, hfn₂, hl₂, hp₂, hpv, hq, hval, hreg⟩ :=
    h.load_at hf ht' (by rw [hfn]; exact vadd1024_forward) (by rw [hfn]; exact vadd1024_ssa) hw h0
      (by rw [hfn]; exact hb) hi0 (by rw [hfn, hφ]) (by rw [hst])
      (by rw [hst])
  have h0' : f.regs s = some (.ptr ⟨cb, 0⟩) := by
    interval_cases s <;> exact Grid.start_scalar hs hk hf rfl rfl rfl rfl hx fun _ _ => rfl
  have hcta : (L.env k).sreg .ctaid .x < 2 ^ 21 :=
    lt_of_lt_of_le (coord_lt _ (hL.grid_pos .x)) hg
  have hptr : f₂.regs (accPtr s j) = some (.ptr ⟨cb, ((((L.env k).sreg .ctaid .x * 2 ^ 10 +
      (L.env k).sreg .tid .x % 128 + 128 * j) * 4 : Nat) : Int)⟩) := by
    rcases Nat.eq_zero_or_pos s with rfl | hs1
    · unfold accPtr
      rw [ite_eq_left rfl]
      refine vadd1024_xptr hL hc hP hcta hj hR hf h₂ hfn hl hp0 ?_ h0' hB hF (by omega)
      obtain ⟨a, w₁, rfl⟩ := List.exists_cons_of_ne_nil h0
      simp
    · exact vadd1024_ptr hL hc hP hcta hs1 (by omega) hj hR hf h₂ hfn hl hp0 (by simp) h0' hB hF
        (by omega)
  rw [evalV_loc (s := (cs k).scope m₂ f₂ t₂.k) hptr] at hpv
  obtain rfl := (Except.ok.inj hpv).symm
  obtain rfl : q = _ := (Except.ok.inj hq).symm
  obtain ⟨blk, hblk, hd⟩ := hD
  have hK := vadd1024_load_keeps hs2 hj hP hR hf hfn h₂ hl₂ hblk
  rw [hP] at hval
  obtain ⟨x, rfl⟩ := Mem.load_int_bits (w := 32) (by decide) hval hK (fun i hi => by
    have := hd (((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j) * 4
      + i) (by omega)
    simp only [Int.toNat_natCast]
    split at this
    · exact ⟨_, by assumption⟩
    · cases this)
  exact ⟨t₂, m₂, f₂, x, hR, h₂, hl₂, hp₂, hK.trans hblk.symm, hval, hreg⟩

open MojoProofTest.Dag in
/-- **vadd_b1024.ll's joins after its loads have two predecessors**: for side `s < 2` and
guard `j < 8`, an edge of `vadd1024.fn_0` into the join `accLbl s j + 1` comes from the branch
`accBr s j` or the load block `accLbl s j` (`Func.mem_succs`, each block's targets by
`decide +kernel`). One kernel's proof: the blocks are vadd_b1024.ll's. -/
theorem vadd1024_join_pred {s j u : Nat} (hs : s < 2) (hj : j < 8)
    (h : vadd1024.fn_0.Edge u (accLbl s j + 1)) : u = accBr s j ∨ u = accLbl s j := by
  have hpre : ∀ s < 2, ∀ j < 8, ∀ b ∈ vadd1024.fn_0.blocks.toList,
      accLbl s j + 1 ∈ b.term.dests → b.label = accBr s j ∨ b.label = accLbl s j := by
    decide +kernel
  obtain ⟨b, hb, rfl, hd⟩ := Func.mem_succs h
  exact hpre s hs j hj b hb hd

open MojoProofTest.Dag in
/-- **`vadd1024_join` with the edge's source read off the run**: under `vadd1024_join`'s
premises but `u = accBr s j ∨ u = accLbl s j`, that disjunction holds (the run's labels are a
chain of `vadd1024.fn_0`'s edges, `FrameSteps.isChain`, and `vadd1024_join_pred`) and so does
`vadd1024_join`'s conclusion. One kernel's proof, as `vadd1024_join`'s. -/
theorem vadd1024_join_run {c : Ctx} {t t' : Thread} {m m' : Mem} {w w₀ w' : List Nat} {f : Frame}
    {rest : List Frame} {s j u : Nat} (hs : s < 2) (hj : j < 8) (h : FrameSteps c t m w t' m')
    (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0)
    (hw : w = w₀ ++ u :: (accLbl s j + 1) :: w') :
    (u = accBr s j ∨ u = accLbl s j) ∧ ∃ t₀ m₀ g t₁ m₁ f₁, Steps c t m t₀ m₀ ∧
      t₀.frames = g :: rest ∧ g.label = u ∧
      FrameSteps c t m (w₀ ++ [u, accLbl s j + 1]) t₁ m₁ ∧ t₁.frames = f₁ :: rest ∧
      f₁.label = accLbl s j + 1 ∧ FrameSteps c t₁ m₁ ((accLbl s j + 1) :: w') t' m' ∧
      f₁.regs (44 + 24 * s + 2 * j) =
        if u = accLbl s j then g.regs (accLbl s j + 2) else some (.bits 32 0) := by
  have hu : u = accBr s j ∨ u = accLbl s j := by
    have hc := h.isChain hf
    rw [hw, hfn] at hc
    exact vadd1024_join_pred hs hj (List.isChain_append_cons_cons.1 hc).2.1
  exact ⟨hu, vadd1024_join hs hj h hf hfn hw hu⟩

open MojoProofTest.Dag in
/-- **At a taken load of vadd_b1024.ll, the join's `phi` is the load's register**: for every
context `c`, side `s < 2`, guard `j < 8` and run `FrameSteps c t m w t' m'` of a frame `f` of
`vadd1024.fn_0` whose labels `w = w₀ ++ accLbl s j :: (accLbl s j + 1) :: w'` take the edge from
the load block into its join: the run's prefix to the join ends at a frame `f₁` of `f`'s function
at the join and position `phiCount f.fn (accLbl s j + 1)`, from which the rest of the run goes on,
and `f₁` holds at the `phi` `%(44 + 24 s + 2 j)` its own value at the load's register
`%(accLbl s j + 2)` (`FrameSteps.phis_edge`; the `phi` is not that register). One kernel's proof:
the blocks and registers are vadd_b1024.ll's. -/
theorem vadd1024_join_load {c : Ctx} {t t' : Thread} {m m' : Mem} {w w₀ w' : List Nat}
    {f : Frame} {rest : List Frame} {s j : Nat} (hs : s < 2) (hj : j < 8)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0)
    (hw : w = w₀ ++ accLbl s j :: (accLbl s j + 1) :: w') :
    ∃ t₁ m₁ f₁, FrameSteps c t m (w₀ ++ [accLbl s j, accLbl s j + 1]) t₁ m₁ ∧
      t₁.frames = f₁ :: rest ∧ f₁.fn = f.fn ∧ f₁.label = accLbl s j + 1 ∧
      f₁.pc = phiCount f.fn (accLbl s j + 1) ∧
      FrameSteps c t₁ m₁ ((accLbl s j + 1) :: w') t' m' ∧
      f₁.regs (44 + 24 * s + 2 * j) = f₁.regs (accLbl s j + 2) := by
  have hP : phiOps f.fn (accLbl s j) (accLbl s j + 1) =
      some [(some (44 + 24 * s + 2 * j), .int 32, .loc (accLbl s j + 2))] := by
    rw [hfn]
    interval_cases s <;> interval_cases j <;> rfl
  obtain ⟨t₀, m₀, g, -, t₁, m₁, f₁, -, -, -, -, -, -, -, hW, h₁, hfn₁, hl, hp, hR, xs, hx,
    hr⟩ := h.phis_edge hf hw hP
  refine ⟨t₁, m₁, f₁, hW, h₁, hfn₁, hl, hp, hR, ?_⟩
  have hne : accLbl s j + 2 ≠ 44 + 24 * s + 2 * j := by
    unfold accLbl
    split_ifs <;> omega
  cases hg : g.regs (accLbl s j + 2) with
  | none => simp [evalOps, evalV, Ctx.scope, hg] at hx
  | some y =>
    have e := evalV_loc (s := c.scope m₀ g t₀.k) (t := .int 32)
      (show (c.scope m₀ g t₀.k).regs (accLbl s j + 2) = some y from hg)
    simp only [evalOps, e, Except.ok.injEq] at hx
    subst hx
    rw [hr]
    simp [setRegs, hne, hg]

open MojoProofTest.Dag in
/-- **At the store, each join's `phi` of vadd_b1024.ll holds a 32-bit word**: for input
`i < 2` (`x`, `y`), guard `j < 8`, `vadd1024_load_at`'s start premises with `args[i]` the pointer
to offset 0 of block `cb`, and thread `k`'s run to one frame `f'` whose labels include the store
block `accLbl 2 j`: if `cb` is a buffer of `size ≥ 4 n` bytes at `m`, the run's first memory,
under `2 ^ 64` whose bytes are data, `f'` holds a 32-bit word at the join's `phi`
`%(44 + 24 i + 2 j)`. The run enters the join, a cut between block 6 and the store, once
(`FrameSteps.cut_split`), from the branch or the load block (`vadd1024_join_run`): from the branch
the `phi` is 0 (`vadd1024_join_edge`), from the load block the load's word (`vadd1024_join_load`,
`vadd1024_load_at`), and no later statement sets it (`FrameSteps.regs_def`). One kernel's proof:
the blocks and registers are vadd_b1024.ll's. -/
theorem vadd1024_phi_word {i j : Nat} (hi : i < 2) (hj : j < 8) {L : Launch} {args : List Val}
    {m₀ : Mem} {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs)) (hL : L.Valid)
    (hg : L.grid .x ≤ 2 ^ 21) {n cb : Nat} (hn : args[3]? = some (.bits 32 (BitVec.ofNat 32 n)))
    (hn31 : n < 2 ^ 31) (hx : args[i]? = some (.ptr ⟨cb, 0⟩)) {k : Nat} (hk : k < g.threads.size)
    {m m' : Mem} {w : List Nat} {t' : Thread} {f' : Frame}
    (h : FrameSteps (cs k) (Grid.thread g k) m w t' m') (ht' : t'.frames = [f'])
    (hv : accLbl 2 j ∈ w) {size al : Nat} {wr : Bool} (hB : m.Buffer cb size al wr)
    (hF : ∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64) (hsz : 4 * n ≤ size)
    (hD : m.DataBytes cb size) :
    ∃ x : BitVec 32, f'.regs (44 + 24 * i + 2 * j) = some (.bits 32 x) := by
  obtain ⟨f, hf, hfn, hl, -, -⟩ := vadd1024_start hs hk hn
  have hJ0 : ∀ i < 2, ∀ j < 8,
      vadd1024.fn_0.cutAt vadd1024.fn_0.pos (accLbl i j + 1) = true ∧
      vadd1024.fn_0.pos 6 < vadd1024.fn_0.pos (accLbl i j + 1) ∧
      vadd1024.fn_0.pos (accLbl i j + 1) ≤ vadd1024.fn_0.pos (accLbl 2 j) ∧
      phiCount vadd1024.fn_0 (accLbl i j + 1) = 1 ∧ accBr i j ≠ accLbl i j ∧
      ((vadd1024.fn_0.blocks.find? (·.label == accLbl i j + 1)).any fun b =>
        b.stmts[0]?.any fun st => st.res == some (44 + 24 * i + 2 * j)) = true := by
    decide +kernel
  obtain ⟨hcut, hlt, hle, hφ, hne, hJb⟩ := hJ0 i hi j hj
  obtain ⟨w₁, -, -, -, w'', -, -, htl, hw, hlast, -⟩ := h.cut_split hf
    (by rw [hfn]; exact hcut) (by rw [hl]; exact hlt) hv hle
  obtain ⟨l, rfl⟩ := List.getLast?_eq_some_iff.1 hlast
  have hl0 : l ≠ [] := by rintro rfl; exact htl rfl
  obtain ⟨w₀, u, rfl⟩ := (List.eq_nil_or_concat l).resolve_left hl0
  have hw' : w = w₀ ++ u :: (accLbl i j + 1) :: w'' := by rw [hw]; simp
  cases hb : vadd1024.fn_0.blocks.find? (·.label == accLbl i j + 1) with
  | none => rw [hb] at hJb; cases hJb
  | some bJ =>
  rw [hb, Option.any_some] at hJb
  cases h0 : bJ.stmts[0]? with
  | none => rw [h0] at hJb; cases hJb
  | some st =>
  rw [h0, Option.any_some, beq_iff_eq] at hJb
  obtain ⟨hi0, hst⟩ := Array.getElem?_eq_some_iff.1 h0
  have keep : ∀ {t₁ : Thread} {m₁ : Mem} {f₁ : Frame},
      FrameSteps (cs k) t₁ m₁ ((accLbl i j + 1) :: w'') t' m' → t₁.frames = [f₁] →
      f₁.fn = vadd1024.fn_0 → f₁.label = accLbl i j + 1 → f₁.pc = 1 →
      f'.regs (44 + 24 * i + 2 * j) = f₁.regs (44 + 24 * i + 2 * j) := by
    intro t₁ m₁ f₁ hR h₁ hfn₁ hl₁ hp₁
    exact hR.regs_def h₁ ht' (by rw [hfn₁]; exact vadd1024_forward)
      (by rw [hfn₁]; exact vadd1024_ssa) (by rw [hfn₁, hl₁]; exact hb) hi0 (by omega)
      (by rw [hst]; exact hJb)
  obtain ⟨hu, -⟩ := vadd1024_join_run hi hj h hf hfn hw'
  rcases hu with rfl | rfl
  · obtain ⟨_, _, _, t₁, m₁, f₁, -, -, -, -, -, -, h₁, hfn₁, hl₁, hp₁, hR, hr⟩ :=
      vadd1024_join_edge hi hj h hf hfn hw' (.inl rfl)
    rw [ite_eq_right hne] at hr
    exact ⟨0, (keep hR h₁ (hfn₁.trans hfn) hl₁ (by rw [hp₁, hfn, hφ])).trans hr⟩
  · obtain ⟨t₁, m₁, f₁, hW, h₁, hfn₁, hl₁, hp₁, hR, hr⟩ := vadd1024_join_load hi hj h hf hfn hw'
    have h0' : w₀ ≠ [] := by
      rintro rfl
      obtain ⟨-, -, -, hhd, -⟩ := steps_trace h hf
      rw [hw', hl] at hhd
      simp only [List.nil_append, List.head?_cons, Option.some.injEq] at hhd
      unfold accLbl at hhd
      split_ifs at hhd <;> omega
    obtain ⟨-, -, -, x, -, -, -, -, -, -, hx'⟩ :=
      vadd1024_load_at hi hj hs hL hg hn hn31 hx hk hW h₁ rfl h0' hB hF hsz hD
    exact ⟨x, (keep hR h₁ (hfn₁.trans hfn) hl₁ (by rw [hp₁, hfn, hφ])).trans (hr.trans hx')⟩

/-- **The inputs' data give the joins' words at the store**: for every guard `j < 8`,
`vadd1024_phi_word`'s start premises and thread `k`'s run to one frame `f'` whose labels include
the store block `accLbl 2 j`, if `args[0]` and `args[1]` (`x`, `y`) are pointers to offset 0 of
buffers of at least `4 n` bytes at `m`, the run's first memory, under `2 ^ 64` whose bytes are
data, `f'` holds 32-bit words at the joins' `phi`s `%(44 + 2 j)` and `%(68 + 2 j)`
(`vadd1024_phi_word` at each input): `vadd1024_run_word`'s `s = 2` premise gives
`vadd1024_run_phi`'s, `wr = true` kept. -/
theorem vadd1024_joins_of_data {j : Nat} (hj : j < 8) {L : Launch} {args : List Val}
    {m₀ : Mem} {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs)) (hL : L.Valid)
    (hg : L.grid .x ≤ 2 ^ 21) {n : Nat} (hn : args[3]? = some (.bits 32 (BitVec.ofNat 32 n)))
    (hn31 : n < 2 ^ 31) {k : Nat} (hk : k < g.threads.size) {m m' : Mem} {w : List Nat}
    {t' : Thread} {f' : Frame} (h : FrameSteps (cs k) (Grid.thread g k) m w t' m')
    (ht' : t'.frames = [f']) (hv : accLbl 2 j ∈ w) {wr : Bool}
    (hW : wr = true ∧ ∀ i < 2, ∃ ci si ai wi, args[i]? = some (.ptr ⟨ci, 0⟩) ∧
      m.Buffer ci si ai wi ∧ (∃ blk, m.blocks ci = some blk ∧ blk.addr + si ≤ 2 ^ 64) ∧
      4 * n ≤ si ∧ m.DataBytes ci si) :
    wr = true ∧ (∃ a : BitVec 32, f'.regs (44 + 2 * j) = some (.bits 32 a)) ∧
      ∃ b : BitVec 32, f'.regs (68 + 2 * j) = some (.bits 32 b) := by
  have word : ∀ i < 2, ∃ x : BitVec 32, f'.regs (44 + 24 * i + 2 * j) = some (.bits 32 x) := by
    intro i hi
    obtain ⟨ci, si, ai, wi, hxi, hBi, hFi, hszi, hDi⟩ := hW.2 i hi
    exact vadd1024_phi_word hi hj hs hL hg hn hn31 hxi hk h ht' hv hBi hFi hszi hDi
  exact ⟨hW.1, word 0 (by decide), word 1 (by decide)⟩

/-- **`vadd1024_run_data` with the store's word from the inputs' data**: its conclusion with,
at the store (`s = 2`), `args[0]` and `args[1]` (`x`, `y`) pointers to offset 0 of buffers of at
least `4 n` bytes at `m` under `2 ^ 64` whose bytes are data, in place of the stored word
`%(100 + j)`. A corollary of `vadd1024_run_phi`: at a load (`s < 2`) this one's data bytes at
`m` give that one's at `m'` (`vadd1024_data_keeps`), at the store this one's premise gives that
one's joins' words (`vadd1024_joins_of_data`). The converse is not proved: that one's `s = 2`
premise reads two registers of `f'`, this one every byte of both inputs at `m`. -/
theorem vadd1024_run_word {s j : Nat} (hs3 : s < 3) (hj : j < 8) :
    ∃ S, accSum? s j = some S ∧ ∀ {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat}
      {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx},
      Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs) → L.Valid →
      L.grid .x ≤ 2 ^ 21 → ∀ {n cb : Nat}, args[3]? = some (.bits 32 (BitVec.ofNat 32 n)) →
      n < 2 ^ 31 → args[s]? = some (.ptr ⟨cb, 0⟩) → ∀ {k : Nat}, k < g.threads.size →
      ∀ {m m' : Mem} {w : List Nat} {t' : Thread} {f' : Frame},
      FrameSteps (cs k) (Grid.thread g k) m w t' m' → t'.frames = [f'] →
      f'.label = accLbl s j → f'.pc = 0 → accLbl s j ∈ w.tail →
      ∀ {size al : Nat} {wr : Bool}, m.Buffer cb size al wr →
      (∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64) → 4 * n ≤ size → 4 ∣ al →
      (s < 2 → m.DataBytes cb size) →
      (s = 2 → wr = true ∧ ∀ i < 2, ∃ ci si ai wi, args[i]? = some (.ptr ⟨ci, 0⟩) ∧
        m.Buffer ci si ai wi ∧ (∃ blk, m.blocks ci = some blk ∧ blk.addr + si ≤ 2 ^ 64) ∧
        4 * n ≤ si ∧ m.DataBytes ci si) →
      Ends (cs k) t' m' f' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) ∧
        Ptrs (cs k) t' m' [] (Valuation.entry (cs k) t'.k m' f', accLbl s j, S) := by
  obtain ⟨S, hS, hE⟩ := vadd1024_run_phi hs3 hj
  refine ⟨S, hS, ?_⟩
  intro L args m₀ ch ω g cs hs hL hg n cb hn hn31 hx k hk m m' w t' f' h ht' hl' hp' hv
    size al wr hB hF hsz hA hD hW
  refine hE hs hL hg hn hn31 hx hk h ht' hl' hp' hv hB hF hsz hA
    (fun h2 => vadd1024_data_keeps h2 hj hs hk h ht' hl' (hD h2)) fun e => ?_
  subst e
  exact vadd1024_joins_of_data hj hs hL hg hn hn31 hk h ht' (List.mem_of_mem_tail hv) (hW rfl)

open MojoProofTest.DagWitness in
/-- **`vadd1024_run_word`'s store premise at `startW`**: its start has thread 0, the output's
block 3 is a writable buffer of 4 bytes with alignment 16 under `2 ^ 64`, and `x` and `y`
(`argsW[0]`, `argsW[1]`) point to offset 0 of buffers of `4 n = 4` bytes under `2 ^ 64` whose bytes
are data, at the grid's memory (thread 0's run's first). By one Boolean check of the start
(`decide +kernel`), `Mem.buffer?_sound` and `Mem.dataBytes?_sound`: one launch. -/
theorem vadd1024_wit_inputs {g : Grid} {cs : Nat → Ctx} (hs : startW = .ok (g, cs)) :
    0 < g.threads.size ∧ g.mem.Buffer 3 4 16 true ∧
    (∃ blk, g.mem.blocks 3 = some blk ∧ blk.addr + 4 ≤ 2 ^ 64) ∧
    ∀ i < 2, ∃ ci si ai wi, argsW[i]? = some (.ptr ⟨ci, 0⟩) ∧ g.mem.Buffer ci si ai wi ∧
      (∃ blk, g.mem.blocks ci = some blk ∧ blk.addr + si ≤ 2 ^ 64) ∧ 4 * 1 ≤ si ∧
      g.mem.DataBytes ci si := by
  have fit : ∀ {m : Mem} {c : Nat}, (match m.blocks c with
      | some blk => decide (blk.addr + 4 ≤ 2 ^ 64)
      | none => false) = true → ∃ blk, m.blocks c = some blk ∧ blk.addr + 4 ≤ 2 ^ 64 := by
    intro m c hc
    split at hc
    · exact ⟨_, ‹_›, of_decide_eq_true hc⟩
    · cases hc
  have h : (match startW with
    | .ok (g, _) => decide (0 < g.threads.size) && [1, 2, 3].all (fun c =>
        g.mem.buffer? c 4 16 true && match g.mem.blocks c with
          | some blk => decide (blk.addr + 4 ≤ 2 ^ 64)
          | none => false) && [1, 2].all (g.mem.dataBytes? · 4)
    | .error _ => false) = true := by decide +kernel
  simp only [hs, Bool.and_eq_true, decide_eq_true_eq, List.all_cons, List.all_nil,
    Bool.and_true] at h
  obtain ⟨⟨hk, ⟨hB1, hF1⟩, ⟨hB2, hF2⟩, hB3, hF3⟩, hD1, hD2⟩ := h
  refine ⟨hk, Mem.buffer?_sound hB3, fit hF3, fun i hi => ?_⟩
  interval_cases i
  · exact ⟨1, 4, 16, true, rfl, Mem.buffer?_sound hB1, fit hF1, le_refl _, Mem.dataBytes?_sound hD1⟩
  · exact ⟨2, 4, 16, true, rfl, Mem.buffer?_sound hB2, fit hF2, le_refl _, Mem.dataBytes?_sound hD2⟩

open MojoProofTest.DagWitness MojoProofTest.Dag in
/-- **`vadd1024_run_word` at the store block 156** (`s = 2`, `j = 0`), thread 0 of `startW`,
every premise proved: the run is `vadd1024_wit_at`'s, from the start to block 156 (which is in its
labels' tail, `steps_trace`: the run starts at block 6), the buffers are `vadd1024_wit_inputs`'s.
So the block ends at its summary (`Ends`, `Ptrs`) with the stored word from `x`'s and `y`'s data
bytes, not from the stored register's value. Not trivial: the start succeeds and the run exists
(the premises are met, by the kernel's evaluation), the run passes the loads at blocks 108 and 132
(offset 0 below `n = 1`), and `Ends` asks the store of `%100` into the output's 4 bytes and the
block's branch to run without a fault. One launch. -/
theorem vadd1024_wit_word : ∃ g cs w t m f, startW = .ok (g, cs) ∧
    FrameSteps (cs 0) (Grid.thread g 0) g.mem w t m ∧ t.frames = [f] ∧ f.label = 156 ∧
    f.pc = 0 ∧ ∃ S, accSum? 2 0 = some S ∧
      Ends (cs 0) t m f [] (Valuation.entry (cs 0) t.k m f, 156, S) ∧
      Ptrs (cs 0) t m [] (Valuation.entry (cs 0) t.k m f, 156, S) := by
  obtain ⟨g, cs, w, t, m, f, hs, hS, hf, -, hl, hp, -⟩ :=
    vadd1024_wit_at (n := 1) (sz := 4) (s := 2) (j := 0) (by decide) (by decide) (by decide)
      (by decide) (by decide +kernel)
  have hs : startW = .ok (g, cs) := hs
  obtain ⟨hk, hB, hF, hin⟩ := vadd1024_wit_inputs hs
  have hv : accLbl 2 0 ∈ w.tail := by
    obtain ⟨f₀, hf₀, -, hl₀, -, -⟩ := vadd1024_start hs hk (v := .bits 32 (BitVec.ofNat 32 1)) rfl
    obtain ⟨f', hf', -, hhd, hlast, -⟩ := steps_trace hS hf₀
    obtain rfl := (List.cons.inj (hf'.symm.trans hf)).1
    rw [hl₀] at hhd
    rw [hl] at hlast
    cases w with
    | nil => cases hhd
    | cons a w =>
      cases w with
      | nil =>
        simp only [List.head?_cons, List.getLast?_singleton, Option.some.injEq] at hhd hlast
        subst hhd
        simp [accLbl] at hlast
      | cons b w =>
        rw [List.getLast?_cons_cons] at hlast
        exact List.mem_of_getLast? hlast
  obtain ⟨S, hA, hX⟩ := vadd1024_run_word (s := 2) (j := 0) (by decide) (by decide)
  exact ⟨g, cs, w, t, m, f, hs, hS, hf, hl, hp, S, hA, hX hs (launch2_valid (by decide))
    (by decide) (n := 1) (cb := 3) rfl (by decide) rfl hk hS hf hl hp hv hB hF (by decide)
    (by decide) (fun h => absurd h (by decide)) fun _ => ⟨rfl, hin⟩⟩

/-- Byte `i` of `memXY`'s input `s`: `i % 255 + 1` in `x` (`s = 0`), `255 - i % 255` in `y`, each
in `[1, 255]`. -/
def byteXY (s i : Nat) : Nat := if s = 0 then i % 255 + 1 else 255 - i % 255

open MojoProofTest.DagWitness in
/-- `memOf sz` with nonzero data in `x` and `y`: byte `i` of block 1 (`x`) is `byteXY 0 i`, of
block 2 (`y`) `byteXY 1 i`; block 3 (the output) undefined. -/
def memXY (sz : Nat) : Mem :=
  let l := vadd1024.prog.layout
  let (m, _) := ({} : Mem).alloc l 1 sz 16 true false .all 0x100 0x100
    ((List.range sz).map fun i => .byte (BitVec.ofNat 8 (byteXY 0 i)))
  let (m, _) := m.alloc l 1 sz 16 true false .all 0x200 0x200
    ((List.range sz).map fun i => .byte (BitVec.ofNat 8 (byteXY 1 i)))
  let (m, _) := m.alloc l 1 sz 16 true false .all 0x300 0x300
  m

/-- The 32-bit word of element `e` of `memXY`'s input `s`: its four bytes, little-endian (the
layout's `e`), computed here from `byteXY`, not by a load. -/
def wordXY (s e : Nat) : Nat :=
  byteXY s (4 * e) + 2 ^ 8 * byteXY s (4 * e + 1) + 2 ^ 16 * byteXY s (4 * e + 2) +
    2 ^ 24 * byteXY s (4 * e + 3)

open MojoProofTest.DagWitness in
/-- **The joins at a run that takes some loads and bypasses others**, a test: at program `P`'s
kernel named as `vadd1024.fn_0` started at `launchW`, `argsOf n` and `memXY (4 n)`, thread `k`'s
run of one frame to its `ret` (`frameSteps?`, at most 200 steps) takes the load block
`accLbl s j` exactly when element `k + 128 j` is below `n`, and its frame there holds at the
join's `phi` `%(44 + 24 s + 2 j)` the 32-bit word `wordXY s (k + 128 j)` on that taken edge, the
word 0 on the bypassed one, for each side `s < 2` and guard `j < 8`. `P` a parameter, so that a
program with a join's `phi` changed can be run. -/
def joinsAt? (P : Program) (n k : Nat) : Bool :=
  match Grid.start P vadd1024.fn_0 launchW (argsOf n) (memXY (4 * n)) (fun _ => 0)
      (fun _ _ => 0) with
  | .ok (g, cs) => decide (k < g.threads.size) &&
    match frameSteps? (cs k) 200 (Grid.thread g k) g.mem with
    | some (w, t, _) => match t.frames with
      | [f] => (List.range 2).all fun s => (List.range 8).all fun j =>
        let e := k + 128 * j
        w.contains (accLbl s j) == decide (e < n) &&
        match f.regs (44 + 24 * s + 2 * j) with
        | some (.bits b z) => b == 32 && z.toNat == if e < n then wordXY s e else 0
        | _ => false
      | _ => false
    | none => false
  | .error _ => false

-- at `n = 300` thread 0 takes the loads of guards 0 to 2 and bypasses 3 to 7, threads 43 and 44
-- part at guard 2 (`43 + 256 < 300 ≤ 44 + 256`), thread 127 takes guards 0 and 1; the inputs'
-- words are nonzero and differ between `x` and `y` at each element
#guard [0, 43, 44, 127].map (fun k => (List.range 8).filter fun j => k + 128 * j < 300) ==
  [[0, 1, 2], [0, 1, 2], [0, 1], [0, 1]]
#guard (List.range 300).all fun e => wordXY 0 e != wordXY 1 e && wordXY 0 e != 0 && wordXY 1 e != 0
-- the joins hold the loaded word on each taken edge and 0 on each bypassed one, at the four
-- threads
#guard [0, 43, 44, 127].all (joinsAt? vadd1024.prog 300)
-- at the boundary `n = 128 j + 1` threads 0 and 1 part at guard `j` (element `128 j` is below `n`,
-- `1 + 128 j` is not): over the eight counts both edges of each guard run, on nonzero data
#guard (List.range 8).all fun j => [0, 1].map (fun k => decide (k + 128 * j < 128 * j + 1)) ==
  [true, false]
#guard (List.range 8).all fun j => [0, 1].all (joinsAt? vadd1024.prog (128 * j + 1))

/-- A mutant: vadd_b1024.ll's program with the join `phi` of `x` at guard 7 (`%58`,
`%(44 + 2 j)`) taking 0 on the edge from the load block `accLbl 0 7`, not the loaded word. -/
def phi7Prog : Program :=
  let fn := { vadd1024.fn_0 with blocks := vadd1024.fn_0.blocks.map fun b =>
    { b with stmts := b.stmts.map fun st => match st.res, st.inst with
      | some 58, .phi t inc => { st with inst := .phi t (inc.map fun (v, l) =>
          if l = accLbl 0 7 then (.int 0, l) else (v, l)) }
      | _, _ => st } }
  { vadd1024.prog with module := { vadd1024.prog.module with
      funcs := vadd1024.prog.module.funcs.map fun f =>
        if f.name == vadd1024.fn_0.name then fn else f } }

-- the kernel defines `%58` once, by a `phi` with one input from the load block `accLbl 0 7`
#guard (vadd1024.fn_0.blocks.toList.flatMap fun b => b.stmts.toList.filterMap fun st =>
  match st.res, st.inst with
  | some 58, .phi _ inc => some (inc.filter (·.2 == accLbl 0 7)).length
  | some 58, _ => some 0
  | _, _ => none) == [1]
-- the mutant passes the test at `n = 300`, where no thread takes guard 7, and fails the boundary
-- test: at `n = 897` thread 0 takes guard 7 and its join holds 0, not `x`'s word of element 896
#guard [0, 43, 44, 127].all (joinsAt? phi7Prog 300)
#guard !(List.range 8).all fun j => [0, 1].all (joinsAt? phi7Prog (128 * j + 1))
#guard !joinsAt? phi7Prog 897 0 && joinsAt? phi7Prog 897 1

open MojoProofTest.DagWitness in
/-- The chain of `vadd1024`'s blocks at `memRO 4`, as an expression written here (one memory,
not read from the kernel; `vadd1024_word` is the run's): the 32-bit loads of `x` and `y` (blocks 1
and 2) give words (`Mem.load_int_bits`), the `bitcast i32 … to float` keeps each
(`bitcast_int_fp`), and the `fadd` without flags of the two gives a 32-bit word
(`floatBin_bits`), for every product and oracle number. -/
theorem vadd1024_fadd_word {u v r : Val} {px py : Option (Val × Val)} {n : Nat}
    (hu : (memRO 4).load vadd1024.prog.layout ⟨0, 0⟩ 1 (.int 32) ⟨1, 0⟩ (some 4) = .ok u)
    (hv : (memRO 4).load vadd1024.prog.layout ⟨0, 0⟩ 1 (.int 32) ⟨2, 0⟩ (some 4) = .ok v)
    (hr : (do
      let a ← bitcast vadd1024.prog.layout (.int 32) (.fp .float) u
      let b ← bitcast vadd1024.prog.layout (.int 32) (.fp .float) v
      floatBin .float .fadd {} a b px py n) = .ok r) :
    ∃ c : BitVec 32, r = .bits 32 c := by
  have hw : ∀ {c : Nat} {w : Val}, (memRO 4).dataBytes? c 4 = true →
      (memRO 4).load vadd1024.prog.layout ⟨0, 0⟩ 1 (.int 32) ⟨c, 0⟩ (some 4) = .ok w →
      ∃ b : BitVec 32, w = .bits 32 b := by
    intro c w hc h
    obtain ⟨blk, hb, hd⟩ := Mem.dataBytes?_sound hc
    refine Mem.load_int_bits (by decide) h hb fun i hi => ?_
    have h' := hd i (by omega)
    split at h'
    · rename_i b e
      exact ⟨b, by simpa using e⟩
    · cases h'
  obtain ⟨a, rfl⟩ := hw (by decide +kernel) hu
  obtain ⟨b, rfl⟩ := hw (by decide +kernel) hv
  have ea : bitcast vadd1024.prog.layout (.int 32) (.fp .float) (.bits 32 a) = .ok (.bits 32 a) :=
    bitcast_int_fp (f := .float) a
  have eb : bitcast vadd1024.prog.layout (.int 32) (.fp .float) (.bits 32 b) = .ok (.bits 32 b) :=
    bitcast_int_fp (f := .float) b
  rw [ea, eb] at hr
  simp only [bind, Except.bind] at hr
  exact floatBin_bits rfl rfl hr

/-- `bitcast_fp_int` at `.float`: the bitcast of a `float`'s word to `i32` keeps it. -/
theorem vadd1024_bitcast_i32 (b : BitVec 32) :
    bitcast vadd1024.prog.layout (.fp .float) (.int 32) (.bits 32 b) = .ok (.bits 32 b) :=
  bitcast_fp_int (f := .float) b

-- `1.0 + 2.0` at `.float` is the word of `3.0`; with `nnan` a NaN operand gives `poison` (the
-- flag premises are needed); the bitcast of the word of `1.0` to `float` keeps it
#guard (match
    floatBin .float .fadd {} (.bits 32 0x3f800000#32) (.bits 32 0x40000000#32) none none 0,
    floatBin .float .fadd {nnan := true} (.bits 32 0x7fc00000#32) (.bits 32 0x3f800000#32) none
      none 0,
    bitcast vadd1024.prog.layout (.int 32) (.fp .float) (.bits 32 0x3f800000#32) with
  | .ok (.bits 32 c), .ok .poison, .ok (.bits 32 d) => c == 0x40400000#32 && d == 0x3f800000#32
  | _, _, _ => false)

end MojoProofTest.DagAccess
