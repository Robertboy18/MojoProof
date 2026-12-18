import MojoProof.Kernels.FootAt

/-!
# The operands a footprint reads have values, along every path

MojoProof/Kernels/FootEval.lean reads an operand's value when it has one (`Kernel.wordW_evalBelow`,
`Kernel.isGidx_eval`); here each one has a value, along every path whose blocks exit without
`phi`s and read only nodes before them (`Kernel.ordered`, which `Kernel.pathObls` checks of each
block of each path), so the `.ok` obligations of `Kernel.oblOk` at the nodes `Kernel.total`
reads without memory hold with no premise on the operands:

* `Kernel.nodeOf_val`: an operand has the value of the node `Kernel.nodeOf` finds for it;
* `Kernel.sregOf_val`, `Kernel.sreg_val`, `Kernel.isGidx_val`, `Kernel.isGidx32_val`: a special
  register's word (at any dimension; at `x`), and the global index's in 64 and in 32 bits (the
  thread's cell, `Kernel.cellOf`);
  `Kernel.indexKey_val`: an index with a key is a word, the thread's cell below its truncation's
  bound;
* `Kernel.wordW_val`: an operand `Kernel.wordWith` reads at width `w` has a word of width `w`
  (when it reads loads, the path's held integer loads words, `Kernel.IntLoads`);
* `Kernel.condAtom_val`, `Kernel.condDef_val`: a comparison `Kernel.condAtom` reads and a
  condition `Kernel.condDef` reads (such comparisons, or a `select` of three) have `i1` words
  (the obligation `.bool` of `Kernel.oblOk` holds);
* `Kernel.total_val`, `Kernel.total_node`: a node of a kind `Kernel.stepKind` takes that
  `Kernel.total` accepts has a value (`Kernel.total_vals` with its operands' values from
  `Kernel.wordW_val`);
* `Kernel.floatLit_bits`, `Kernel.floatR_val`: a float literal's value, and a float operand's
  that `Kernel.floatR` reads when the float loads it reads and the words its word reader reads
  have words, are words of the float type's width; `Kernel.floatV_val` (no word reader) and
  `Kernel.floatWith_val` (`Kernel.wordR`, whose words `Kernel.wordR_val` gives) are its cases;
* `Kernel.Foot.Pre.base_val`: a buffer's base `Kernel.bufParam` reads is the pointer to the
  buffer's block at offset 0, at a thread's walk from its entry valuation of a start, through an
  `addrspacecast` to the generic or the global space too, when the walk's blocks allocate nothing
  (`hS`, `hps`) and the buffer's block, not number 0 (`h0`), is of space 1 in the walk's memory
  (`hsp`).

On every valuation of the program and the kernel at a thread's environment of a launch of the
footprint's launch test whose scalar parameters' registers hold words, not only along a run.
Instances (MojoProofTest/VaddBlocks.lean): `vadd_vals`, at vector_addition's entry block and
block 21; `vadd_entry_holds`' branch (`Kernel.condDef_val`); `vadd_fadd21` (`Kernel.floatV_val`);
`vadd_ptr21` (`Kernel.Foot.Pre.base_val` and `Kernel.indexKey_val`, through `Kernel.Foot.acc_ptr`,
MojoProof/Kernels/FootPtr.lean).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- An `Except` whose `Option` is `some x` is `.ok x`, for every error and value types. -/
theorem _root_.Except.eq_ok_of_toOption {ε α : Type} {e : Except ε α} {x : α}
    (h : e.toOption = some x) : e = .ok x := by
  cases e with
  | error _ => cases h
  | ok _ => cases h; rfl

/-- **The last block of an ordered path is ordered**, for every flag, valuation, label,
conditions, summary and path whose blocks' summaries `Kernel.ordered` accepts: the last block's
summary (`Valuation.lastWith`) is one of them (`Valuation.lastWith_ctx`). -/
theorem Kernel.ordered_last (c : Bool) (V : Valuation) {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) :
    Kernel.ordered (V.lastWith c l S ps).2.2 = true := by
  obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx c V l ds S ps
  have hm : (V.lastWith c l S ps).2.2 ∈ (((l, ds, S) :: ps).map (·.2.2)).reverse := by
    rw [hpre]
    exact List.mem_cons_self
  obtain ⟨b, hb, hbe⟩ := List.mem_map.1 (List.mem_reverse.1 hm)
  exact hbe ▸ ho b hb

/-- **A node of a path's last block is the node `Kernel.nodeOf` reads for it**, for every flag,
valuation, label, conditions, summary, path and fuel: node `j` of the last block's summary
(`Valuation.lastWith`) is `nd` at the path's context. -/
theorem Kernel.nodeOf_self (c : Bool) (V : Valuation) {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)} (fuel : Nat) {j : Nat} {nd : SNode}
    (hj : (V.lastWith c l S ps).2.2.nodes[j]? = some nd) :
    Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) =
      some ((((l, ds, S) :: ps).map (·.2.2)).reverse, nd) := by
  obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx c V l ds S ps
  rw [hpre]
  cases fuel <;> simp [Kernel.nodeOf, Kernel.resolve, hj]

/-- **An operand has the value of the node it is along a path**, for every valuation `V`, label
`l`, conditions, summary `S`, fuel, path `ps` whose blocks exit without `phi`s and read only nodes
before them (`Kernel.ordered`), and operand `v` of the path's last block that `Kernel.nodeOf`
reads as node `nd` of the block heading `ctx`: `ctx` is the context of the last block of a prefix
`qs` of `ps`, `nd` is node `j` of that block's table for some `j`, and each value `nd` has on that
block's node values at its entry valuation (`Valuation.lastWith false`, `vals`) is `v`'s at the
path's last block (`Kernel.resolve_lastWith`, and `Kernel.vals_ordered`: the node's entry is its
value on the whole table), and `v` is `.node j` itself when `qs` is `ps` (a register is followed
back to a block before, `Kernel.resolve_short`). The converse of `Kernel.nodeOf_lastWith`. -/
theorem Kernel.nodeOf_valSelf {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {v : SVal}
    {ctx : List Summary} {nd : SNode}
    (h : Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (ctx, nd)) :
    ∃ (qs : List (Nat × List Cond × Summary)) (j : Nat), qs <+: ps ∧
      (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
      (V.lastWith false l S qs).2.2.nodes[j]? = some nd ∧ (qs = ps → v = .node j) ∧
      ∀ w, nd.eval (V.lastWith false l S qs).1 (vals (V.lastWith false l S qs).1
          (V.lastWith false l S qs).2.2.nodes) = .ok w →
        v.eval (V.lastWith false l S ps).1
          (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w := by
  unfold Kernel.nodeOf at h
  split at h
  next S' pre' j hres =>
    have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
    simp only [hres] at hr
    obtain ⟨qs, hq, hc, he⟩ := hr
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S qs
    simp only [Option.map_eq_some_iff] at h
    obtain ⟨a, ha, he2⟩ := h
    simp only [Prod.mk.injEq] at he2
    obtain ⟨rfl, rfl⟩ := he2
    rw [hpre] at hc
    obtain ⟨rfl, rfl⟩ := List.cons.inj hc
    refine ⟨qs, j, hq, hpre, ha, fun e => ?_, fun w hw => Except.eq_ok_of_toOption ?_⟩
    · subst e
      rcases Kernel.resolve_short fuel hres with ⟨-, h1⟩ | hl
      · exact h1.symm
      · rw [hpre] at hl
        exact absurd hl (Nat.lt_irrefl _)
    have hS := Kernel.ordered_last false V (ds := ds) fun b hb =>
      ho b (((List.prefix_cons_inj _).2 hq).subset hb)
    rw [he, SVal.eval_node ((Kernel.vals_ordered hS ha).trans (congrArg some hw))]
    rfl
  next => cases h

/-- **An operand has the value of the node it is along a path**, `Kernel.nodeOf_valSelf` without
what `v` is: under its premises, `ctx` is the context of the last block of a prefix `qs` of `ps`,
`nd` is node `j` of that block's table for some `j`, and each value `nd` has on that block's node
values at its entry valuation is `v`'s at the path's last block. -/
theorem Kernel.nodeOf_val {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {fuel : Nat} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {v : SVal}
    {ctx : List Summary} {nd : SNode}
    (h : Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (ctx, nd)) :
    ∃ (qs : List (Nat × List Cond × Summary)) (j : Nat), qs <+: ps ∧
      (((l, ds, S) :: qs).map (·.2.2)).reverse = ctx ∧
      (V.lastWith false l S qs).2.2.nodes[j]? = some nd ∧
      ∀ w, nd.eval (V.lastWith false l S qs).1 (vals (V.lastWith false l S qs).1
          (V.lastWith false l S qs).2.2.nodes) = .ok w →
        v.eval (V.lastWith false l S ps).1
          (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w  := by
  obtain ⟨qs, j, hq, hc, hj, -, e⟩ := Kernel.nodeOf_valSelf (V := V) hx ho h
  exact ⟨qs, j, hq, hc, hj, e⟩

/-- **A cast of an operand with a value**, for every valuation, node values, cast, width and
operand `a` with value `x`: the node `SNode.cast op w a` has the value of the cast on `x`, lane
by lane (`lanes`). The converse of `SNode.eval_cast_ok`. -/
theorem SNode.eval_cast_of {V : Valuation} {vs : List (Except Fault Val)} {op : CastOp}
    {w : Nat} {a : SVal} {x r : Val} (ha : a.eval V vs = .ok x)
    (h : lanes (fun _ => intCast op w) x = .ok r) : (SNode.cast op w a).eval V vs = .ok r := by
  simp only [SNode.eval, ha]
  exact h

/-- **An integer operation on operands with values**, for every valuation, node values,
operation, flags, width and operands `a`, `b` with values `x`, `y`: the node
`SNode.bin op fl w a b` has the value of the operation on them, lane by lane (`lanes2`). The
converse of `SNode.eval_bin_ok`. -/
theorem SNode.eval_bin_of {V : Valuation} {vs : List (Except Fault Val)} {op : BinOp}
    {fl : IntFlags} {w : Nat} {a b : SVal} {x y r : Val} (ha : a.eval V vs = .ok x)
    (hb : b.eval V vs = .ok y) (h : lanes2 (fun _ => intBin w op fl) x y = .ok r) :
    (SNode.bin op fl w a b).eval V vs = .ok r := by
  simp only [SNode.eval, ha, hb]
  exact h

/-- **A special register along a path is the launch's word**, for every program `P`, kernel
`fn`, valid launch `L`, thread number `n`, fuel, valuation `V` of `P`, `fn` and thread `n`'s
environment, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and are ordered, and
operand `v` of its last block that `Kernel.sregOf` reads as register `r` at dimension `d`: `v`'s
value at the path's last block is the `i32` word of `r` at `d` of thread `n`
(`Kernel.sregOf_eval`, the call's value, and `Kernel.nodeOf_val`). -/
theorem Kernel.sregOf_val {P : Program} {fn : Func} {L : Launch} (hv : L.Valid) {n : Nat}
    {fuel : Nat} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {v : SVal} {r : SReg} {d : Dim}
    (h : Kernel.sregOf P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (r, d))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) :
    v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
      .ok (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg r d))) := by
  obtain ⟨c', lbl, pc, hnd, hev⟩ := Kernel.sregOf_eval h
  obtain ⟨qs, j, -, -, -, he⟩ := Kernel.nodeOf_val hx ho hnd
  obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false V l S qs
  exact he _ (hev _ hv (by rw [k1]; exact hP) (by rw [k2]; exact hfn) (by rw [k1]; exact hE))

/-- **A special register of the `x` dimension along a path is the launch's word**:
`Kernel.sregOf_val` at `x`, for an operand `Kernel.isSreg` reads as register `r`, under its
premises (a valid launch, a path whose blocks exit without `phi`s and are ordered, a valuation
of `P`, `fn` and thread `n`'s environment). -/
theorem Kernel.sreg_val {P : Program} {fn : Func} {L : Launch} (hv : L.Valid) {n : Nat}
    {fuel : Nat} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {v : SVal} {r : SReg}
    (h : Kernel.isSreg P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v r = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) :
    v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
      .ok (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg r .x))) :=
  Kernel.sregOf_val hv hx ho (beq_iff_eq.1 h) hP hfn hE

/-- **The blocks of a prefix of a path keep its premises**: for every path `(l, ds, S) :: ps`
whose blocks exit without `phi`s and are ordered (`Kernel.ordered`) and prefix `qs` of `ps`, the
blocks of `(l, ds, S) :: qs` do. -/
theorem Kernel.prefix_blocks {l : Nat} {ds : List Cond} {S : Summary}
    {ps qs : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) (hq : qs <+: ps) :
    (∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e) ∧
      ∀ b ∈ (l, ds, S) :: qs, Kernel.ordered b.2.2 = true :=
  ⟨fun b hb => hx b (((List.prefix_cons_inj _).2 hq).subset hb),
    fun b hb => ho b (((List.prefix_cons_inj _).2 hq).subset hb)⟩

/-- **The global index along a path is the thread's cell**, for every program `P`, kernel `fn`,
list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of its launch
test, thread number `n` below the launch's thread count, fuel, valuation `V` of `P`, `fn` and
thread `n`'s environment, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and are
ordered, and operand `v` of its last block that `Kernel.isGidx` reads as the global index: `v`'s
value at the path's last block is the i64 word of thread `n`'s cell (`Kernel.cellOf`, `n` for a
kernel without a literal stride). Each node `isGidx` reads has the value of its operation on its
operands' (`Kernel.nodeOf_val`, `SNode.eval_cast_of`, `SNode.eval_bin_of`), the special
registers' the launch's words (`Kernel.sreg_val`), the stride `ntid.x`'s `sext`
(`Launch.index_ops`) or the literal one (`Kernel.strideLit_eval`), which the `mul` and `add` take
to the cell with any flags (`intBin_mul_ofNat`, `intBin_add_ofNat`, `Kernel.Foot.cell_word`).
With a value, unlike `Kernel.isGidx_eval`. -/
theorem Kernel.isGidx_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {v : SVal}
    (h : Kernel.isGidx P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) :
    v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
      .ok (.bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n))) := by
  obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
  have hq := fun {qs} (hq : qs <+: ps) => Kernel.prefix_blocks hx ho hq
  obtain ⟨htt, hcc, hkk, -, -⟩ := Launch.index_ops hv n .x {} {}
  obtain ⟨hcell, hS, h42, -⟩ := Kernel.Foot.cell_word hF hL hn
  obtain ⟨-, hc31, -⟩ := Launch.sreg_lt hv n .x
  unfold Kernel.isGidx at h
  split at h
  next c₁ fl₁ p t h1 =>
    rw [Bool.and_eq_true] at h
    obtain ⟨hp, ht⟩ := h
    obtain ⟨q₁, -, hq₁, rfl, -, e₁⟩ := Kernel.nodeOf_val hx ho h1
    split at hp
    next c₂ fl₂ b k h2 =>
      rw [Bool.and_eq_true] at hp
      obtain ⟨hb', hk'⟩ := hp
      obtain ⟨q₂, -, hq₂, rfl, -, e₂⟩ := Kernel.nodeOf_val (hq hq₁).1 (hq hq₁).2 h2
      have h₂ := hq₂.trans hq₁
      -- the stride: the literal one, or the `sext` of `ntid.x`
      have sk : k.eval (V.lastWith false l S q₂).1
          (vals (V.lastWith false l S q₂).1 (V.lastWith false l S q₂).2.2.nodes) =
          .ok (.bits 64 (BitVec.ofNat 64
            ((Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x)))) := by
        rcases Bool.or_eq_true_iff.1 hk' with hk' | hk'
        · obtain ⟨C, hC, hkv⟩ := Kernel.strideLit_eval hk'
          rw [hkv, hC]
          rfl
        · rw [Bool.and_eq_true, beq_iff_eq] at hk'
          obtain ⟨hs, hk'⟩ := hk'
          rw [hs, Option.getD_none]
          split at hk'
          next c₄ k'' h4 =>
            obtain ⟨q₄, -, hq₄, rfl, -, e₄⟩ := Kernel.nodeOf_val (hq h₂).1 (hq h₂).2 h4
            exact e₄ _ (SNode.eval_cast_of
              (Kernel.sreg_val hv (hq (hq₄.trans h₂)).1 (hq (hq₄.trans h₂)).2 hk' hP hfn hE) hkk)
          next => exact absurd hk' Bool.false_ne_true
      split at hb'
      next c₃ b'' h3 =>
        obtain ⟨q₃, -, hq₃, rfl, -, e₃⟩ := Kernel.nodeOf_val (hq h₂).1 (hq h₂).2 h3
        have s₃ := Kernel.sreg_val hv (hq (hq₃.trans h₂)).1 (hq (hq₃.trans h₂)).2 hb' hP hfn hE
        split at ht
        next c₅ t' h5 =>
          obtain ⟨q₅, -, hq₅, rfl, -, e₅⟩ := Kernel.nodeOf_val (hq hq₁).1 (hq hq₁).2 h5
          have s₅ := Kernel.sreg_val hv (hq (hq₅.trans hq₁)).1 (hq (hq₅.trans hq₁)).2 ht hP hfn hE
          have hm := intBin_mul_ofNat (w := 64) (a := (L.env n).sreg .ctaid .x)
            (b := (Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x)) fl₂ (by omega) (by omega)
            (by omega)
          have ha := intBin_add_ofNat (w := 64)
            (a := (L.env n).sreg .ctaid .x * (Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x))
            (b := (L.env n).sreg .tid .x) fl₁ (by omega)
          have := e₁ _ (SNode.eval_bin_of (e₂ _ (SNode.eval_bin_of
            (e₃ _ (SNode.eval_cast_of s₃ hcc)) sk hm)) (e₅ _ (SNode.eval_cast_of s₅ htt)) ha)
          rwa [hcell] at this
        next => exact absurd ht Bool.false_ne_true
      next => exact absurd hb' Bool.false_ne_true
    next => exact absurd hp Bool.false_ne_true
  next => exact absurd h Bool.false_ne_true

-- `Kernel.isGidx_val`'s 7059b5af form at a kernel without a literal stride
-- (`Kernel.fnStride fn = none`), where a thread's cell is its number (`Kernel.cellOf_none`). With a
-- literal stride the old form is false: MojoProofTest/FootFcrs.lean gives thread 128 the cell 256
-- at a stride of 256 and blocks of 128.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {v : SVal}
    (h : Kernel.isGidx P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    (hst : Kernel.fnStride fn = none) :
    v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
      .ok (.bits 64 (BitVec.ofNat 64 n)) := by
  have hc : Kernel.cellOf fn L n = n := congrFun (Kernel.cellOf_none L hst) n
  have h' := Kernel.isGidx_val hF hL hn hx ho h hP hfn hE
  rwa [hc] at h'

/-- **`ctaid.x` times the stride along a path, in 32 bits, with a value**, under the premises of
`Kernel.isGidx_val`, for a kernel that multiplies `ctaid.x` in 32 bits (`Kernel.fn32`) and an
operand `p` of the path's last block that `Kernel.isStride32` reads: `p`'s value at the path's
last block is the i32 word of `ctaid.x * S`, `S` the literal stride or else `ntid.x`: the `mul`
by `ntid.x` or the literal (`Kernel.strideLit_eval`), or the `shl` by the literal's logarithm
(`Kernel.strideShl_eval`), with any flags (`intBin_mul_ofNat`, `intBin_shl_ofNat`; the product is
below the cell, below `2 ^ 31`, `Kernel.Foot.cell_word`). With a value, unlike
`Kernel.isStride32_eval`. -/
theorem Kernel.isStride32_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) (h32 : Kernel.fn32 fn = true) {fuel : Nat}
    {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {p : SVal}
    (h : Kernel.isStride32 P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse p = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) :
    p.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
      .ok (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg .ctaid .x *
        (Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x)))) := by
  obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
  have hq := fun {qs} (hq : qs <+: ps) => Kernel.prefix_blocks hx ho hq
  obtain ⟨hcell, hS, -, h31⟩ := Kernel.Foot.cell_word hF hL hn
  have hn31 := h31 h32
  obtain ⟨-, hc31, -⟩ := Launch.sreg_lt hv n .x
  unfold Kernel.isStride32 at h
  split at h
  next c₂ fl₂ b k h2 =>
    rw [Bool.and_eq_true] at h
    obtain ⟨hs₁, hs₂⟩ := h
    obtain ⟨q₂, -, hq₂, rfl, -, e₂⟩ := Kernel.nodeOf_val hx ho h2
    have s₃ := Kernel.sreg_val hv (hq hq₂).1 (hq hq₂).2 hs₁ hP hfn hE
    have s₄ : k.eval (V.lastWith false l S q₂).1
        (vals (V.lastWith false l S q₂).1 (V.lastWith false l S q₂).2.2.nodes) =
        .ok (.bits 32 (BitVec.ofNat 32
          ((Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x)))) := by
      rcases Bool.or_eq_true_iff.1 hs₂ with hs₂ | hs₂
      · obtain ⟨C, hC, hkv⟩ := Kernel.strideLit_eval hs₂
        rw [hkv, hC]
        rfl
      · rw [Bool.and_eq_true, beq_iff_eq] at hs₂
        rw [hs₂.1, Option.getD_none]
        exact Kernel.sreg_val hv (hq hq₂).1 (hq hq₂).2 hs₂.2 hP hfn hE
    exact e₂ _ (SNode.eval_bin_of s₃ s₄
      (intBin_mul_ofNat (w := 32) (a := (L.env n).sreg .ctaid .x)
        (b := (Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x)) fl₂ (by omega) (by omega)
        (by omega)))
  next c₂ fl₂ b k h2 =>
    rw [Bool.and_eq_true] at h
    obtain ⟨hs₁, hs₂⟩ := h
    obtain ⟨q₂, -, hq₂, rfl, -, e₂⟩ := Kernel.nodeOf_val hx ho h2
    have s₃ := Kernel.sreg_val hv (hq hq₂).1 (hq hq₂).2 hs₁ hP hfn hE
    obtain ⟨j, hC, hj, hkv⟩ := Kernel.strideShl_eval hs₂
    simp only [hC, Option.getD_some] at hcell ⊢
    exact e₂ _ (SNode.eval_bin_of s₃ (hkv _ _)
      (intBin_shl_ofNat (a := (L.env n).sreg .ctaid .x) fl₂ hj (by omega)))
  next => exact absurd h Bool.false_ne_true

/-- **`tid.x` along a path, in 32 bits, with a value**, under the premises of `Kernel.isGidx_val`,
for an operand `t` of the path's last block that `Kernel.isTid32` reads: `t`'s value at the
path's last block is the i32 word of `tid.x`: the register itself (`Kernel.sreg_val`), or its
`and` with a mask `2 ^ j - 1` at least the literal stride `C` less one, or the bound on the
block its launch check asks less one if that is less (`Kernel.maskCap_eq` at `Kernel.blockCap`),
which keeps `tid.x`, below both (`Kernel.Foot.tid_cap`, `intBin_and_mask`). With a value, unlike
`Kernel.isTid32_eval`. -/
theorem Kernel.isTid32_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {t : SVal}
    (h : Kernel.isTid32 P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse t = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) :
    t.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
      .ok (.bits 32 (BitVec.ofNat 32 ((L.env n).sreg .tid .x))) := by
  obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
  unfold Kernel.isTid32 at h
  rcases Bool.or_eq_true_iff.1 h with h | h
  · exact Kernel.sreg_val hv hx ho h hP hfn hE
  · split at h
    next c t' m h2 =>
      rw [Bool.and_eq_true] at h
      obtain ⟨hs, hm⟩ := h
      obtain ⟨q₂, -, hq₂, rfl, -, e₂⟩ := Kernel.nodeOf_val hx ho h2
      obtain ⟨hx₂, ho₂⟩ := Kernel.prefix_blocks hx ho hq₂
      have s₂ := Kernel.sreg_val hv hx₂ ho₂ hs hP hfn hE
      obtain ⟨C, j, hC, hCj, hj, rfl⟩ := Kernel.maskCap_eq hm
      have htC := Kernel.Foot.tid_cap hF hL hn hC
      have hmv : (SVal.int 32 ((2 ^ j - 1 : Nat) : Int)).eval (V.lastWith false l S q₂).1
          (vals (V.lastWith false l S q₂).1 (V.lastWith false l S q₂).2.2.nodes) =
          .ok (.bits 32 (BitVec.ofNat 32 (2 ^ j - 1))) := by
        simp only [SVal.eval, BitVec.ofInt_natCast]
        rfl
      refine e₂ _ (SNode.eval_bin_of s₂ hmv ?_)
      simp only [lanes2]
      exact intBin_and_mask (t := (L.env n).sreg .tid .x) _ (by omega) hj
    next => exact absurd h Bool.false_ne_true

/-- **The 32-bit global index along a path is the thread's cell**, under the premises of
`Kernel.isGidx_val`, for an operand `v` of the path's last block that `Kernel.isGidx32` reads:
`v`'s value at the path's last block is the i32 word of thread `n`'s cell (`Kernel.cellOf`), and
the cell is below `2 ^ 31` (the kernel multiplies `ctaid.x` in 32 bits, so the launch test bounds
it, `Kernel.Foot.cell_word`). The node `isGidx32` reads has the value of its operation on its
operands' (`Kernel.nodeOf_val`, `SNode.eval_bin_of`): `ctaid.x` times the stride
(`Kernel.isStride32_val`) and `tid.x` (`Kernel.isTid32_val`), which the 32-bit `add` takes to the
cell with any flags (`intBin_add_ofNat`), and so does the `or` at a stride `2 ^ j`, where the
product has no bit below `2 ^ j` and `tid.x` is below it (`intBin_or_ofNat`,
`Kernel.Foot.tid_lt`). With a value, unlike `Kernel.isGidx32_eval`. -/
theorem Kernel.isGidx32_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {v : SVal}
    (h : Kernel.isGidx32 P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) :
    v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
      .ok (.bits 32 (BitVec.ofNat 32 (Kernel.cellOf fn L n))) ∧
      Kernel.cellOf fn L n < 2 ^ 31 := by
  obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
  have hq := fun {qs} (hq : qs <+: ps) => Kernel.prefix_blocks hx ho hq
  unfold Kernel.isGidx32 at h
  rw [Bool.and_eq_true] at h
  obtain ⟨h32, h⟩ := h
  obtain ⟨hcell, -, -, h31⟩ := Kernel.Foot.cell_word hF hL hn
  have hn31 := h31 h32
  refine ⟨?_, hn31⟩
  split at h
  next c₁ op fl₁ p t h1 =>
    simp only [Bool.and_eq_true] at h
    obtain ⟨⟨hop, hp⟩, ht⟩ := h
    obtain ⟨q₁, -, hq₁, rfl, -, e₁⟩ := Kernel.nodeOf_val hx ho h1
    obtain ⟨hx₁, ho₁⟩ := Kernel.prefix_blocks hx ho hq₁
    have s₂ := Kernel.isStride32_val hF hL hn h32 hx₁ ho₁ hp hP hfn hE
    have s₅ := Kernel.isTid32_val hF hL hn hx₁ ho₁ ht hP hfn hE
    rcases Bool.or_eq_true_iff.1 hop with hop | hop
    · rw [beq_iff_eq] at hop
      subst hop
      have := e₁ _ (SNode.eval_bin_of s₂ s₅ (intBin_add_ofNat (w := 32)
        (a := (L.env n).sreg .ctaid .x * (Kernel.fnStride fn).getD ((L.env n).sreg .ntid .x))
        (b := (L.env n).sreg .tid .x) fl₁ (by omega)))
      rwa [hcell] at this
    · rw [Bool.and_eq_true, beq_iff_eq] at hop
      obtain ⟨rfl, h2⟩ := hop
      obtain ⟨j, hC⟩ := Kernel.strideTwo_eq h2
      have htC := Kernel.Foot.tid_lt hF hL hn hC
      simp only [hC, Option.getD_some] at s₂ hcell
      have := e₁ _ (SNode.eval_bin_of s₂ s₅ (intBin_or_ofNat (w := 32)
        (a := (L.env n).sreg .ctaid .x * 2 ^ j) (b := (L.env n).sreg .tid .x) fl₁
        (Dvd.intro_left _ rfl) htC (by omega)))
      rwa [hcell] at this
  next => exact absurd h Bool.false_ne_true

/-- **An index with a key is a word along a path, the thread's cell below its truncation's
bound**, under the premises of `Kernel.isGidx_val` (a footprint `F` of the paths, a launch `L` of
its launch test, a thread number `n` below the thread count, a valuation `V` of the program, the
kernel and thread `n`'s environment, a path `(l, ds, S) :: ps` whose blocks exit without `phi`s
and are ordered), for every operand `v` of its last block that `Kernel.indexKey` reads with key
`k` and truncation width `tw`: `v`'s value at the path's last block is an i64 word `b`, which is
the word of thread `n`'s cell (`Kernel.cellOf`) when the cell is below `2 ^ (t - 1)` at
`tw = some t`. The global index's (`Kernel.isGidx_val`, the word of the cell), the `sext` to i64 of
its `trunc` to `t` bits (`Kernel.nodeOf_val`, `SNode.eval_cast_of`), which is the word back below
`2 ^ (t - 1)` (`Kernel.intCast_sext_trunc`), or the `zext` to i64 of the 32-bit global index, the
i32 word of the cell below `2 ^ 31` (`Kernel.isGidx32_val`), which the `zext` keeps
(`intCast_ofNat`), and so does its `sext` (`intCast_sext_ofNat`). No premise on the bound for
the value itself, unlike `Kernel.indexKey_eval`,
which asks for the value. -/
theorem Kernel.indexKey_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {v : SVal}
    {k : Nat ⊕ (Nat × SVal)} {tw : Option Nat}
    (h : Kernel.indexKey P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (k, tw))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) :
    ∃ b : BitVec 64, v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits 64 b) ∧
      ((∀ t, tw = some t → Kernel.cellOf fn L n < 2 ^ (t - 1)) →
        b = BitVec.ofNat 64 (Kernel.cellOf fn L n)) := by
  by_cases hg0 : Kernel.isGidx P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = true
  · exact ⟨_, Kernel.isGidx_val hF hL hn hx ho hg0 hP hfn hE, fun _ => rfl⟩
  unfold Kernel.indexKey at h
  simp only [hg0, Bool.false_eq_true, ↓reduceIte] at h
  split at h
  next ctx₁ a h1 =>
    split at h
    next ctx₂ t x h2 =>
      split at h
      next hg =>
        obtain ⟨k', -, hk⟩ := Option.map_eq_some_iff.1 h
        simp only [Prod.mk.injEq] at hk
        obtain ⟨-, rfl⟩ := hk
        obtain ⟨q₁, -, hq₁, rfl, -, e₁⟩ := Kernel.nodeOf_val (V := V) hx ho h1
        obtain ⟨hx₁, ho₁⟩ := Kernel.prefix_blocks hx ho hq₁
        obtain ⟨q₂, -, hq₂, rfl, -, e₂⟩ := Kernel.nodeOf_val (V := V) hx₁ ho₁ h2
        obtain ⟨hx₂, ho₂⟩ := Kernel.prefix_blocks hx ho (hq₂.trans hq₁)
        have hz := Kernel.isGidx_val hF hL hn hx₂ ho₂ hg hP hfn hE
        have h1' : intCast .trunc t (.bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n))) =
            .ok (.bits t ((BitVec.ofNat 64 (Kernel.cellOf fn L n)).setWidth t)) := rfl
        have h2' : intCast .sext 64
            (.bits t ((BitVec.ofNat 64 (Kernel.cellOf fn L n)).setWidth t)) =
            .ok (.bits 64
              (((BitVec.ofNat 64 (Kernel.cellOf fn L n)).setWidth t).signExtend 64)) := rfl
        refine ⟨_, e₁ _ (SNode.eval_cast_of (e₂ _ (SNode.eval_cast_of hz h1')) h2'), fun hb => ?_⟩
        have hs := Kernel.intCast_sext_trunc (v := 64) (w := t)
          (b := BitVec.ofNat 64 (Kernel.cellOf fn L n)) (by
          rw [BitVec.toNat_ofNat]
          exact lt_of_le_of_lt (Nat.mod_le _ _) (hb t rfl))
        rw [h1'] at hs
        have hs' : (Except.ok (.bits 64
            (((BitVec.ofNat 64 (Kernel.cellOf fn L n)).setWidth t).signExtend 64)) :
            Except Fault Val) = .ok (.bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L n))) :=
          h2'.symm.trans hs
        simpa using hs'
      next => cases h
    next =>
      split at h
      next hg =>
        obtain ⟨k', -, hk⟩ := Option.map_eq_some_iff.1 h
        simp only [Prod.mk.injEq] at hk
        obtain ⟨-, rfl⟩ := hk
        obtain ⟨q₁, -, hq₁, rfl, -, e₁⟩ := Kernel.nodeOf_val (V := V) hx ho h1
        obtain ⟨hx₁, ho₁⟩ := Kernel.prefix_blocks hx ho hq₁
        obtain ⟨hz, hn31⟩ := Kernel.isGidx32_val hF hL hn hx₁ ho₁ hg hP hfn hE
        exact ⟨_, e₁ _ (SNode.eval_cast_of hz
          (intCast_sext_ofNat (w := 32) (k := Kernel.cellOf fn L n) 64 (by omega))),
          fun _ => rfl⟩
      next => cases h
  next ctx₁ a h1 =>
    split at h
    next hg =>
      obtain ⟨k', -, hk⟩ := Option.map_eq_some_iff.1 h
      simp only [Prod.mk.injEq] at hk
      obtain ⟨-, rfl⟩ := hk
      obtain ⟨q₁, -, hq₁, rfl, -, e₁⟩ := Kernel.nodeOf_val (V := V) hx ho h1
      obtain ⟨hx₁, ho₁⟩ := Kernel.prefix_blocks hx ho hq₁
      obtain ⟨hz, hn31⟩ := Kernel.isGidx32_val hF hL hn hx₁ ho₁ hg hP hfn hE
      exact ⟨_, e₁ _ (SNode.eval_cast_of hz
        (intCast_ofNat (w := 32) (k := Kernel.cellOf fn L n) (.inr rfl) 64 (by omega))),
        fun _ => rfl⟩
    next => cases h
  next => cases h

-- `Kernel.indexKey_val`'s 7059b5af form at a kernel without a literal stride
-- (`Kernel.fnStride fn = none`), where a thread's cell is its number (`Kernel.cellOf_none`). With a
-- literal stride the old form is false: MojoProofTest/FootFcrs.lean gives thread 128 the cell 256
-- at a stride of 256 and blocks of 128.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {v : SVal}
    {k : Nat ⊕ (Nat × SVal)} {tw : Option Nat}
    (h : Kernel.indexKey P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (k, tw))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    (hst : Kernel.fnStride fn = none) :
    ∃ b : BitVec 64, v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits 64 b) ∧
      ((∀ t, tw = some t → n < 2 ^ (t - 1)) → b = BitVec.ofNat 64 n) := by
  have hc : Kernel.cellOf fn L n = n := congrFun (Kernel.cellOf_none L hst) n
  have h' := Kernel.indexKey_val hF hL hn hx ho h hP hfn hE
  rwa [hc] at h'

-- `Kernel.indexKey_val`'s 22ea6873 form at a kernel without a literal stride
-- (`Kernel.fnStride fn = none`): under the bound, the value is the thread's number.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {v : SVal}
    {k : Nat ⊕ (Nat × SVal)} {tw : Option Nat}
    (h : Kernel.indexKey P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (k, tw))
    (hb : ∀ t, tw = some t → n < 2 ^ (t - 1))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    (hst : Kernel.fnStride fn = none) :
    v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
      .ok (.bits 64 (BitVec.ofNat 64 n)) := by
  obtain ⟨b, hv, hb'⟩ := Kernel.indexKey_val hF hL hn hx ho h hP hfn hE
  have hc : Kernel.cellOf fn L n = n := congrFun (Kernel.cellOf_none L hst) n
  rw [hc] at hb'
  rw [hv, hb' hb]

/-- **A held integer load below a node has a value, a word of its width**, for every kernel `fn`,
fuel, valuation `V`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and are ordered
(`Kernel.ordered`), node position `J` below which the path's held integer loads are words
(`Kernel.IntLoadsBelow`), and operand `v` of its last block that `Kernel.loadW` reads at width
`w` and that is, when a node of the last block's table, below `J`: `v` has a word of width `w` as
its value at the path's last block, the load's node being one of a prefix's last block
(`Kernel.nodeOf_valSelf`, `Kernel.vals_ordered`; `v` itself when that block is the last), its
load held by that block's effects (`Valuation.lastWith_ctx`). With a value, unlike
`Kernel.loadW_below`. -/
theorem Kernel.loadW_valBelow {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)} {J : Nat}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true)
    (hld : Kernel.IntLoadsBelow fn V l S ps J) {v : SVal} {w : Nat}
    (hJ : ∀ k, v = .node k → k < (V.lastWith false l S ps).2.2.nodes.length → k < J)
    (h : Kernel.loadW fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w) :
    ∃ b : BitVec w, v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (.bits w b) := by
  unfold Kernel.loadW at h
  split at h
  · rename_i c lbl pc p hnd
    split at h
    · rename_i hh
      split at h
      · rename_i hst
        cases h
        obtain ⟨qs, j, hq, rfl, hj, hs, e⟩ := Kernel.nodeOf_valSelf (V := V) hx ho hnd
        have hjJ : qs = ps → j < J := fun e' => by
          subst e'; exact hJ j (hs rfl) (List.getElem?_eq_some_iff.1 hj).1
        obtain ⟨-, ho'⟩ := Kernel.prefix_blocks hx ho hq
        have hS := Kernel.ordered_last false V ho'
        obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S qs
        rw [hpre] at hh
        simp only [List.head?_cons, Option.any_some] at hh
        have he : SEff.load lbl pc p ∈ (V.lastWith false l S qs).2.2.effs := by simpa using hh
        obtain ⟨b, hb⟩ := (hld qs hq).1 j lbl pc p hjJ hj he _ _ _ _ _ _ hst
        exact ⟨b, e _ (Option.some.inj ((Kernel.vals_ordered hS hj).symm.trans hb))⟩
      · cases h
    · cases h
  · rename_i c lbl pc p es hnd
    split at h
    · rename_i hh
      split at h
      · rename_i hst
        cases h
        obtain ⟨qs, j, hq, rfl, hj, hs, e⟩ := Kernel.nodeOf_valSelf (V := V) hx ho hnd
        have hjJ : qs = ps → j < J := fun e' => by
          subst e'; exact hJ j (hs rfl) (List.getElem?_eq_some_iff.1 hj).1
        obtain ⟨-, ho'⟩ := Kernel.prefix_blocks hx ho hq
        have hS := Kernel.ordered_last false V ho'
        obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false V l ds S qs
        rw [hpre] at hh
        simp only [List.head?_cons, Option.any_some, Bool.and_eq_true] at hh
        obtain ⟨⟨he, hes⟩, hsl⟩ := hh
        have he' : SEff.load lbl pc p ∈ (V.lastWith false l S qs).2.2.effs := by simpa using he
        have hes' : es <+: (V.lastWith false l S qs).2.2.effs := List.isPrefixOf_iff_prefix.1 hes
        obtain ⟨b, hb⟩ := (hld qs hq).2 j lbl pc p es hjJ hj he' hes' hsl _ _ _ _ _ _ hst
        exact ⟨b, e _ (Option.some.inj ((Kernel.vals_ordered hS hj).symm.trans hb))⟩
      · cases h
    · cases h
  · cases h

/-- **A held integer load has a value, a word of its width**, for every kernel `fn`, fuel,
valuation `V`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s, are ordered
(`Kernel.ordered`) and whose held integer loads are words (`Kernel.IntLoads`), and operand `v` of
its last block that `Kernel.loadW` reads at width `w`: `v` has a word of width `w` as its value at
the path's last block, the load's node being one of a prefix's last block (`Kernel.nodeOf_val`,
`Kernel.vals_ordered`), its load held by that block's effects (`Valuation.lastWith_ctx`):
`Kernel.loadW_valBelow` at the last block's node count. With a value, unlike
`Kernel.loadW_eval`. -/
theorem Kernel.loadW_val {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat} {ds : List Cond}
    {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true)
    (hld : Kernel.IntLoads fn V l S ps) {v : SVal} {w : Nat}
    (h : Kernel.loadW fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w) :
    ∃ b : BitVec w, v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (.bits w b)  :=
  Kernel.loadW_valBelow hx ho hld (fun _ _ h => h) h

/-- **An operand with a value on a table keeps it on the nodes before a position past its node**,
for every valuation `V`, table `ns`, number `j` and operand `a` with value `w` on the values of
`ns`, which is, when a node of `ns`, before `j`: `a` has `w` on the values of the first `j` nodes
of `ns` too. The converse of `SVal.eval_take_ok`. -/
theorem SVal.eval_ok_take {V : Valuation} {ns : List SNode} {j : Nat} {a : SVal} {w : Val}
    (h : a.eval V (vals V ns) = .ok w) (hj : ∀ i, a = .node i → i < ns.length → i < j) :
    a.eval V (vals V (ns.take j)) = .ok w := by
  cases a with
  | node i =>
    simp only [SVal.eval] at h ⊢
    rw [vals_getElem?] at h ⊢
    have hi : i < ns.length := Nat.lt_of_not_le fun hi => by
      rw [List.getElem?_eq_none hi] at h; cases h
    have hij := hj i rfl hi
    rw [List.getElem?_take_of_lt hij, List.take_take, Nat.min_eq_left (Nat.le_of_lt hij)]
    exact h
  | _ => exact h

/-- **A defined word of width `w` below a node has a value, a word of width `w`**, under the
premises of `Kernel.wordW_evalBelow` (a footprint `F` of the paths, a launch `L` of its launch test,
a thread number `n` below the thread count, a valuation `V` of the program, the kernel and thread
`n`'s environment whose register of each integer parameter of width `w` in `sc` holds a word of
width `w`, and whose register of each entry `(r, w)` of the integers `ia` of the path's start that
is no parameter holds a word of width `w`), for every depth `d`, path `(l, ds, S) :: ps` whose
blocks exit without `phi`s and are ordered (`Kernel.ordered`), node position `J`, whether loads are
read (`ld`; when it holds, the path's held integer loads below `J` are words,
`Kernel.IntLoadsBelow`) and operand `v` of its last block that `Kernel.wordWithAt` reads at width
`w` and that is, when a node of the last block's table, below `J`: `v` has a word of width `w` as
its value at the path's last block. A constant's, the global index's (`Kernel.isGidx_val`; in 32
bits, `Kernel.isGidx32_val`), a special register's (`Kernel.sregOf_val`), a parameter's or a start
integer's register's (`Kernel.resolve_lastWith`), and an integer cast's, an operation's that
`Kernel.binOkAt` accepts or an `icmp`'s on such words at the depth below (`Kernel.nodeOf_valSelf`,
each node's operands below its position, `Kernel.ordered_lt`; `Kernel.binOkAt_intBin`,
`Kernel.total_eval`), or a `select`'s on an `i1` word and two such words at the depth below (the arm
bit 0 picks), or a held integer load's (`Kernel.loadW_valBelow`); the width by
`Kernel.wordWAt_evalBelow`. With a value, unlike `Kernel.wordW_evalBelow`. -/
theorem Kernel.wordWAt_valBelow {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    {ia : List (Nat × Nat)} (hia : ∀ r w, Kernel.paramOf fn r = none → ia.lookup r = some w →
      ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {ld : Bool} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
      {J : Nat},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) →
      (ld = true → Kernel.IntLoadsBelow fn V l S ps J) → ∀ {v : SVal} {w : Nat},
      (∀ k, v = .node k → k < (V.lastWith false l S ps).2.2.nodes.length → k < J) →
      Kernel.wordWithAt P fn fuel sc ia ld d (((l, ds, S) :: ps).map (·.2.2)).reverse v =
        some w →
      ∃ b : BitVec w, v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
          .ok (.bits w b) := by
  obtain ⟨hv, -, -⟩ := Kernel.Foot.launch_valid hF hL
  intro d
  induction d with
  | zero =>
    intro l ds S ps J hx ho hld v w hJ h
    cases v with
    | int k i =>
      simp only [Kernel.wordWithAt, Option.some.injEq] at h
      subst h
      exact ⟨_, rfl⟩
    | _ => simp [Kernel.wordWithAt] at h
  | succ d ih =>
    intro l ds S ps J hx ho hld v w hJ h
    suffices hv' : ∃ x, v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok x by
      obtain ⟨x, hx'⟩ := hv'
      obtain ⟨b, rfl⟩ := Kernel.wordWAt_evalBelow hF hL hn hsc hia hP hfn hE (d + 1) hx hld h
        (SVal.eval_ok_take hx' hJ)
      exact ⟨b, hx'⟩
    have hldq : ∀ {qs : List (Nat × List Cond × Summary)} {j : Nat} {nd : SNode}, qs <+: ps →
        (V.lastWith false l S qs).2.2.nodes[j]? = some nd → (qs = ps → v = .node j) →
        ld = true → Kernel.IntLoadsBelow fn V l S qs j :=
      fun hq hj hs hl => (hld hl).prefix hq fun e => by
        subst e; exact Nat.le_of_lt (hJ _ (hs rfl) (List.getElem?_eq_some_iff.1 hj).1)
    have hlt : ∀ {qs : List (Nat × List Cond × Summary)} {j : Nat} {nd : SNode}, qs <+: ps →
        (V.lastWith false l S qs).2.2.nodes[j]? = some nd → ∀ a : SVal, a ∈ nd.opnds →
        ∀ k, a = .node k → k < (V.lastWith false l S qs).2.2.nodes.length → k < j :=
      fun hq hj _ ha k hk _ => Kernel.ordered_lt
        (Kernel.ordered_last false V (Kernel.prefix_blocks hx ho hq).2) hj (hk ▸ ha)
    unfold Kernel.wordWithAt at h
    split at h
    · exact ⟨_, rfl⟩
    split at h
    · exact ⟨_, Kernel.isGidx_val hF hL hn hx ho ‹_› hP hfn hE⟩
    split at h
    · exact ⟨_, (Kernel.isGidx32_val hF hL hn hx ho ‹_› hP hfn hE).1⟩
    split at h
    · rename_i hs
      obtain ⟨⟨r, a⟩, hs⟩ := Option.isSome_iff_exists.1 hs
      exact ⟨_, Kernel.sregOf_val hv hx ho hs hP hfn hE⟩
    split at h
    · rename_i r hres
      split at h
      · rename_i q hq
        split at h
        · rename_i hc
          split at h
          · rename_i hpq
            cases h
            have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
            simp only [hres] at hr
            obtain ⟨b, hb⟩ := hsc r q w hq hc (by simp [hpq])
            rw [hb] at hr
            exact ⟨_, Except.eq_ok_of_toOption hr⟩
          · cases h
        · cases h
      · rename_i hq
        have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
        simp only [hres] at hr
        obtain ⟨b, hb⟩ := hia r w hq h
        rw [hb] at hr
        exact ⟨_, Except.eq_ok_of_toOption hr⟩
    split at h
    · rename_i ctx₁ op w' a hnd
      split at h
      · rename_i wa ha
        split at h
        · rename_i hop
          obtain ⟨qs, j, hqs, rfl, hj, hs, e⟩ := Kernel.nodeOf_valSelf hx ho hnd
          obtain ⟨b, hb⟩ :=
            ih (Kernel.prefix_blocks hx ho hqs).1 (Kernel.prefix_blocks hx ho hqs).2
              (hldq hqs hj hs) (hlt hqs hj a (by simp [SNode.opnds])) ha
          obtain ⟨c, hc⟩ := (Kernel.total_eval hb hb).2.2 op w'
            (hop.elim (fun h => Or.inl h.1) fun h => Or.inr h.1)
          exact ⟨_, e _ hc⟩
        · cases h
      · cases h
    · rename_i ctx₁ op fl w' a b hnd
      split at h
      · rename_i hc
        obtain ⟨-, -, -, -, ha, hb, hok⟩ := hc
        obtain ⟨qs, j, hqs, rfl, hj, hs, e⟩ := Kernel.nodeOf_valSelf hx ho hnd
        obtain ⟨ba, hba⟩ :=
          ih (Kernel.prefix_blocks hx ho hqs).1 (Kernel.prefix_blocks hx ho hqs).2
            (hldq hqs hj hs) (hlt hqs hj a (by simp [SNode.opnds])) ha
        obtain ⟨bb, hbb⟩ :=
          ih (Kernel.prefix_blocks hx ho hqs).1 (Kernel.prefix_blocks hx ho hqs).2
            (hldq hqs hj hs) (hlt hqs hj b (by simp [SNode.opnds])) hb
        obtain ⟨u, hu, -⟩ := Kernel.binOkAt_intBin (fl := fl) hF hL hn hP hfn hE
          (Kernel.prefix_blocks hx ho hqs).1 hok hba hbb
        exact ⟨_, e _ (by simp only [SNode.eval, hba, hbb, lanes2]; exact hu)⟩
      · cases h
    · rename_i ctx₁ p w' a b hnd
      split at h
      · rename_i hc
        obtain ⟨ha, hb⟩ := hc
        obtain ⟨qs, j, hqs, rfl, hj, hs, e⟩ := Kernel.nodeOf_valSelf hx ho hnd
        obtain ⟨hxq, hoq⟩ := Kernel.prefix_blocks hx ho hqs
        obtain ⟨ba, hba⟩ :=
          ih hxq hoq (hldq hqs hj hs) (hlt hqs hj a (by simp [SNode.opnds])) ha
        obtain ⟨bb, hbb⟩ :=
          ih hxq hoq (hldq hqs hj hs) (hlt hqs hj b (by simp [SNode.opnds])) hb
        obtain ⟨u, hu⟩ := (Kernel.total_eval hba hbb).2.1 p
        exact ⟨_, e _ hu⟩
      · cases h
    · rename_i ctx₁ t c a b hnd
      split at h
      · rename_i wa ha
        split at h
        · rename_i hcb
          obtain ⟨hc, hb⟩ := hcb
          obtain ⟨qs, j, hqs, rfl, hj, hs, e⟩ := Kernel.nodeOf_valSelf (V := V) hx ho hnd
          obtain ⟨hxq, hoq⟩ := Kernel.prefix_blocks hx ho hqs
          obtain ⟨bc, hbc⟩ :=
            ih hxq hoq (hldq hqs hj hs) (hlt hqs hj c (by simp [SNode.opnds])) hc
          obtain ⟨ba, hba⟩ :=
            ih hxq hoq (hldq hqs hj hs) (hlt hqs hj a (by simp [SNode.opnds])) ha
          obtain ⟨bb, hbb⟩ :=
            ih hxq hoq (hldq hqs hj hs) (hlt hqs hj b (by simp [SNode.opnds])) hb
          exact ⟨_, e (if bc.getLsbD 0 then .bits wa ba else .bits wa bb) (by
            simp only [SNode.eval, hbc, hba, hbb, bind, Except.bind]; rfl)⟩
        · cases h
      · cases h
    · split at h
      · rename_i hl
        obtain ⟨b, hb⟩ := Kernel.loadW_valBelow hx ho (hld hl) hJ h
        exact ⟨_, hb⟩
      · cases h

/-- **A defined word of width `w` below a node has a value, a word of width `w`**:
`Kernel.wordWAt_valBelow` with no integer of the path's start (`Kernel.wordWith`). -/
theorem Kernel.wordW_valBelow {P : Program} {fn : Func} {paths} {F : Kernel.Foot} {L : Launch} {n}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {ld : Bool} :
    ∀ d {l ds S} {ps : List (Nat × List Cond × Summary)} {J}, (∀ b ∈ (l, ds, S) :: ps, ∀ x d e,
      b.2.2.exit ≠ .phi x d e) → (∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) →
      (ld = true → Kernel.IntLoadsBelow fn V l S ps J) → ∀ {v : SVal} {w : Nat},
      (∀ k, v = .node k → k < (V.lastWith false l S ps).2.2.nodes.length → k < J) →
      Kernel.wordWith P fn fuel sc ld d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      ∃ b : BitVec w, v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits w b) :=
  Kernel.wordWAt_valBelow hF hL hn hsc (ia := []) (by simp [List.lookup]) hP hfn hE

/-- **A defined word of width `w` has a value, a word of width `w`**, under the premises of
`Kernel.wordW_evalBelow` (a footprint `F` of the paths, a launch `L` of its launch test, a thread
number `n` below the thread count, a valuation `V` of the program, the kernel and thread `n`'s
environment whose register of each integer parameter of width `w` in `sc` holds a word of width
`w`), for every depth `d`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and are
ordered (`Kernel.ordered`), whether loads are read (`ld`; when it holds, the path's held integer
loads are words, `Kernel.IntLoads`) and operand `v` of its last block that `Kernel.wordWith`
reads at width `w`: `v` has a word of width `w` as its value at the path's last block. A
constant's, the global index's (`Kernel.isGidx_val`; in 32 bits, `Kernel.isGidx32_val`), a
special register's (`Kernel.sregOf_val`), a parameter's register's
(`Kernel.resolve_lastWith`), and an integer cast's, an operation's that `Kernel.binOkAt` accepts
or an `icmp`'s on such words at the depth below (`Kernel.nodeOf_val`, `Kernel.binOkAt_intBin`,
`Kernel.total_eval`), or a
`select`'s on an `i1` word and two such words at the depth below (the arm bit 0 picks), or a held
integer load's (`Kernel.loadW_val`): `Kernel.wordW_valBelow` at the last block's node count.
With a value, unlike `Kernel.wordW_evalBelow`. -/
theorem Kernel.wordW_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {ld : Bool} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) →
      (hld : ld = true → Kernel.IntLoads fn V l S ps) → ∀ {v : SVal} {w : Nat},
      (h : Kernel.wordWith P fn fuel sc ld d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w) →
      ∃ b : BitVec w, v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
          .ok (.bits w b) :=
  fun d {_ _ _ _} hx ho hld {_ _} h =>
    Kernel.wordW_valBelow hF hL hn hsc hP hfn hE d hx ho hld (fun _ _ h => h) h

/-- **A defined comparison has an `i1` word**, under the premises of `Kernel.wordW_val`, for
every path `(l, ds, S) :: ps` whose blocks exit without `phi`s, are ordered (`Kernel.ordered`)
and whose held integer loads are words (`Kernel.IntLoads`), and operand `c` of its last block
that `Kernel.condAtom` reads: `c`'s value at the path's last
block is an `i1` word, the `icmp`'s of two words of its width (`Kernel.nodeOf_val`,
`Kernel.wordW_val`, `Kernel.total_eval`), or a word of width 1 that `Kernel.wordWith` reads (the
constant's among them; `Kernel.wordW_val`). With a value, unlike `Kernel.condAtom_eval`. -/
theorem Kernel.condAtom_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true)
    (hld : Kernel.IntLoads fn V l S ps) {c : SVal}
    (h : Kernel.condAtom P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true) :
    ∃ b, c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits 1 b) := by
  simp only [Kernel.condAtom, Bool.or_eq_true, beq_iff_eq] at h
  rcases h with h | h
  · split at h
    · rename_i ctx₁ p k a b hnd
      simp only [Bool.and_eq_true, beq_iff_eq] at h
      obtain ⟨qs, j, hq, rfl, -, he⟩ := Kernel.nodeOf_val hx ho hnd
      obtain ⟨hxq, hoq⟩ := Kernel.prefix_blocks hx ho hq
      have hldq : Kernel.IntLoads fn V l S qs := hld.prefix hq
      obtain ⟨x, hax⟩ := Kernel.wordW_val hF hL hn hsc hP hfn hE 8 hxq hoq (fun _ => hldq) h.1
      obtain ⟨y, hby⟩ := Kernel.wordW_val hF hL hn hsc hP hfn hE 8 hxq hoq (fun _ => hldq) h.2
      obtain ⟨d, hd⟩ := (Kernel.total_eval hax hby).2.1 p
      exact ⟨d, he _ hd⟩
    · cases h
  · exact Kernel.wordW_val hF hL hn hsc hP hfn hE 8 hx ho (fun _ => hld) h

/-- **A defined condition has an `i1` word**, under the premises of `Kernel.condAtom_val`, for
every path `(l, ds, S) :: ps` whose blocks exit without `phi`s, are ordered (`Kernel.ordered`) and
whose held integer loads are words (`Kernel.IntLoads`), and condition `c` of its last block
that `Kernel.condDef` reads as defined: `c`'s value at the
path's last block is an `i1` word: one `Kernel.condAtom` reads (`Kernel.condAtom_val`), or a
`select` of three of them, the arm its condition's bit 0 picks (`Kernel.nodeOf_val`, `selectV`),
so the obligation `.bool c` holds (`Cond.Holds`). With a value, unlike `Kernel.condDef_eval`. -/
theorem Kernel.condDef_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true)
    (hld : Kernel.IntLoads fn V l S ps) {c : SVal}
    (h : Kernel.condDef P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true) :
    ∃ b, c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits 1 b) := by
  simp only [Kernel.condDef, Bool.or_eq_true] at h
  rcases h with h | h
  · exact Kernel.condAtom_val hF hL hn hsc hP hfn hE hx ho hld h
  · split at h
    · rename_i ctx₁ t x a b hnd
      simp only [Bool.and_eq_true] at h
      obtain ⟨qs, j, hq, rfl, -, he⟩ := Kernel.nodeOf_val (V := V) hx ho hnd
      obtain ⟨hxq, hoq⟩ := Kernel.prefix_blocks hx ho hq
      have hldq : Kernel.IntLoads fn V l S qs := hld.prefix hq
      obtain ⟨y, hy⟩ := Kernel.condAtom_val hF hL hn hsc hP hfn hE hxq hoq hldq h.1.1
      obtain ⟨ya, hya⟩ := Kernel.condAtom_val hF hL hn hsc hP hfn hE hxq hoq hldq h.1.2
      obtain ⟨yb, hyb⟩ := Kernel.condAtom_val hF hL hn hsc hP hfn hE hxq hoq hldq h.2
      have hs := he (if y.getLsbD 0 then .bits 1 ya else .bits 1 yb) (by
        simp only [SNode.eval, hy, hya, hyb, bind, Except.bind]; rfl)
      cases hl : y.getLsbD 0
      · simp only [hl, Bool.false_eq_true, ↓reduceIte] at hs
        exact ⟨yb, hs⟩
      · simp only [hl, ↓reduceIte] at hs
        exact ⟨ya, hs⟩
    · cases h

section

variable {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)

include hF hL hn hsc hP hfn hE

/-- **`Kernel.wordW_val` with no load read**, for every program, kernel and footprint of
`Kernel.wordW_val`'s premises, at `ld` false (`Kernel.wordW`, which reads no load), with no
premise on the loads: an operand `Kernel.wordW` reads at width `w` has a word of width `w` as its
value. The form for a caller that reads no load. -/
theorem Kernel.wordW_val_free :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) → ∀ {v : SVal} {w : Nat},
      Kernel.wordW P fn fuel sc d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w →
      ∃ b : BitVec w, v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
          .ok (.bits w b) := by
  intro d l ds S ps hx ho v w h
  exact Kernel.wordW_val hF hL hn hsc hP hfn hE d hx ho (fun h => absurd h Bool.false_ne_true)
    h

/-- **`Kernel.condAtom_val` at a path with no integer load**, for every program, kernel and
footprint of `Kernel.condAtom_val`'s premises but `Kernel.IntLoads`, at a path none of whose
blocks loads an integer (`hS`, `hps`: `Kernel.intLoadFree`; its held integer loads are then words
by `Kernel.IntLoads.of_free`): an operand `Kernel.condAtom` accepts has an `i1` word as its
value. The form for a caller without integer loads. -/
theorem Kernel.condAtom_val_free {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true)
    (hS : Kernel.intLoadFree fn S = true)
    (hps : ps.all (fun b => Kernel.intLoadFree fn b.2.2) = true) {c : SVal}
    (h : Kernel.condAtom P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true) :
    ∃ b, c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits 1 b) :=
  Kernel.condAtom_val hF hL hn hsc hP hfn hE hx ho (Kernel.IntLoads.of_free hS hps) h

/-- **`Kernel.condDef_val` at a path with no integer load**, for every program, kernel and
footprint of `Kernel.condDef_val`'s premises but `Kernel.IntLoads`, at a path none of whose
blocks loads an integer (`hS`, `hps`: `Kernel.intLoadFree`; its held integer loads are then words
by `Kernel.IntLoads.of_free`): an operand `Kernel.condDef` accepts has an `i1` word as its value.
The form for a caller without integer loads. -/
theorem Kernel.condDef_val_free {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true)
    (hS : Kernel.intLoadFree fn S = true)
    (hps : ps.all (fun b => Kernel.intLoadFree fn b.2.2) = true) {c : SVal}
    (h : Kernel.condDef P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse c = true) :
    ∃ b, c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok (.bits 1 b) :=
  Kernel.condDef_val hF hL hn hsc hP hfn hE hx ho (Kernel.IntLoads.of_free hS hps) h

end

/-- **`Kernel.total` reads only the node `Kernel.nodeOf` gives, at the kinds `Kernel.stepKind`
takes**, for every program, kernel, fuel, scalars' parameters, and two contexts and operands
whose node is one node `nd` of one block of a kind `Kernel.stepKind` takes: they have one
`Kernel.total` (an integer operation, an `icmp` and a cast read the node and its block,
`Kernel.sregOf` the operand's node). A `getelementptr`'s reads the operand's resolution
(`Kernel.resolve`). -/
theorem Kernel.total_congr {P : Program} {fn : Func} {fuel : Nat} {sc : List Nat}
    {ctx ctx' c : List Summary} {x x' : SVal} {nd : SNode}
    (h : Kernel.nodeOf fuel ctx x = some (c, nd)) (h' : Kernel.nodeOf fuel ctx' x' = some (c, nd))
    (hk : Kernel.stepKind nd = true) :
    Kernel.total P fn fuel sc ctx x = Kernel.total P fn fuel sc ctx' x' := by
  unfold Kernel.total Kernel.sregOf
  rw [h, h']
  cases nd <;> first | rfl | simp [Kernel.stepKind] at hk

/-- **The operands of a node `Kernel.total` accepts are defined words**, for every program,
kernel, fuel, scalars' parameters, context `ctx` and operand `x` that `Kernel.total` accepts,
whose node is `nd` of the block heading `c` (`Kernel.nodeOf`), of a kind `Kernel.stepKind`
takes: each operand of `nd` that `Kernel.total`'s induction reads (`Kernel.totalOps`) is one
`Kernel.wordW` reads at depth 8 in `c` (an integer operation's, an `icmp`'s, a cast's and a
minimum's or maximum's; a call, a float literal and a constant have none). -/
theorem Kernel.total_ops {P : Program} {fn : Func} {fuel : Nat} {sc : List Nat}
    {ctx c : List Summary} {x : SVal} {nd : SNode} (h : Kernel.total P fn fuel sc ctx x = true)
    (hnd : Kernel.nodeOf fuel ctx x = some (c, nd)) (hk : Kernel.stepKind nd = true) :
    ∀ y ∈ Kernel.totalOps nd, (Kernel.wordW P fn fuel sc 8 c y).isSome = true := by
  intro y hy
  unfold Kernel.total at h
  rw [hnd] at h
  cases nd with
  | bin op fl w a b =>
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    simp only [Kernel.totalOps, List.mem_cons, List.not_mem_nil, or_false] at hy
    rcases hy with rfl | rfl
    · rw [h.1.1]; rfl
    · rw [h.1.2]; rfl
  | icmp p w a b =>
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    simp only [Kernel.totalOps, List.mem_cons, List.not_mem_nil, or_false] at hy
    rcases hy with rfl | rfl
    · rw [h.1]; rfl
    · rw [h.2]; rfl
  | cast op w a =>
    simp only [Bool.and_eq_true] at h
    simp only [Kernel.totalOps, List.mem_singleton] at hy
    subst hy
    exact h.2
  | minmax sg mx a b =>
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    simp only [Kernel.totalOps, List.mem_cons, List.not_mem_nil, or_false] at hy
    rcases hy with rfl | rfl
    · exact h.1
    · rw [← h.2]; exact h.1
  | _ => first | (simp [Kernel.totalOps] at hy; done) | simp [Kernel.stepKind] at hk

/-- **A node `Kernel.total` accepts has a value**, under the premises of `Kernel.wordW_val`, for
every path `(l, ds, S) :: ps` whose blocks exit without `phi`s and are ordered
(`Kernel.ordered`), and operand `x` of its last block whose node (`Kernel.nodeOf`) is of a kind
`Kernel.stepKind` takes and that `Kernel.total` accepts: `x` has a value at the path's last
block. The node is node `j` of the last block of a prefix `qs` (`Kernel.nodeOf_val`), where
`Kernel.total` accepts it (`Kernel.total_congr`) and its operands are defined words with values
(`Kernel.total_ops`, `Kernel.wordW_val`), so `Kernel.total_vals` gives its entry; it is `x`'s
value. No premise on the operands, unlike `Kernel.total_step`. -/
theorem Kernel.total_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {x : SVal} {c : List Summary}
    {nd : SNode}
    (hnd : Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse x = some (c, nd))
    (hk : Kernel.stepKind nd = true)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse x = true) :
    ∃ v, x.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok v := by
  obtain ⟨qs, j, hq, rfl, hj, e⟩ := Kernel.nodeOf_val hx ho hnd
  obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hq
  have hS := Kernel.ordered_last false V ho'
  have hj' := Kernel.nodeOf_self false V (ds := ds) fuel hj
  obtain ⟨v, hv⟩ := Kernel.total_vals hF hL hn hsc hP hfn hE hx' hS (J := [j]) (fun k hk' => by
    rw [List.mem_singleton] at hk'
    subst hk'
    refine ⟨nd, hj, hk, (Kernel.total_congr hj' hnd hk).trans ht, fun y hy => .inr ?_⟩
    obtain ⟨w, hw⟩ := Option.isSome_iff_exists.1 (Kernel.total_ops ht hnd hk y hy)
    obtain ⟨b, hb⟩ := Kernel.wordW_val hF hL hn hsc hP hfn hE 8 hx' ho'
      (fun h => absurd h Bool.false_ne_true) hw
    exact ⟨_, hb⟩) j List.mem_cons_self
  exact ⟨v, e v (Option.some.inj ((Kernel.vals_ordered hS hj).symm.trans hv))⟩

/-- **A node of a path's last block that `Kernel.total` accepts has its value**, under the
premises of `Kernel.total_val`, for node `j` of the last block of a path whose blocks exit
without `phi`s and are ordered, of a kind `Kernel.stepKind` takes, that `Kernel.total` accepts:
entry `j` of the block's node values (`vals`) is a value (`Kernel.total_val` at `.node j`,
`Kernel.nodeOf_self`). -/
theorem Kernel.total_node {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {j : Nat} {nd : SNode}
    (hj : (V.lastWith false l S ps).2.2.nodes[j]? = some nd) (hk : Kernel.stepKind nd = true)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: ps).map (·.2.2)).reverse (.node j) = true) :
    ∃ v, (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)[j]? =
      some (.ok v) := by
  obtain ⟨v, hv⟩ := Kernel.total_val hF hL hn hsc hP hfn hE hx ho
    (Kernel.nodeOf_self false V fuel hj) hk ht
  refine ⟨v, ?_⟩
  simp only [SVal.eval] at hv
  revert hv
  cases (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes)[j]? with
  | none => intro hv; cases hv
  | some r => intro hv; simp only [Option.getD_some] at hv; rw [hv]

/-- **A float literal's value is a word of its type's width**, for every float type `t`, literal
`lit` and value `v` that `floatLit t lit` gives: a `half`'s or a `bfloat`'s bits, an `f0x`
literal's bits at `t`'s width, or a value of `t` encoded (`Val.ofFloat`). -/
theorem Kernel.floatLit_bits {t : FloatTy} {lit : FloatLit} {v : Val}
    (h : floatLit t lit = .ok v) : ∃ b : BitVec t.fmt.bitWidth, v = .bits _ b := by
  unfold floatLit at h
  split at h
  · split at h
    · subst t; cases h; exact ⟨_, rfl⟩
    · cases h
  · split at h
    · subst t; cases h; exact ⟨_, rfl⟩
    · cases h
  · simp only [floatLit.exactIn] at h
    split at h
    · cases h; exact ⟨_, rfl⟩
    · cases h
  · split at h
    · cases h; exact ⟨_, rfl⟩
    · cases h
  · split at h
    · simp only [floatLit.near] at h
      split at h
      · cases h
      · split at h
        · cases h
        · cases h; exact ⟨_, rfl⟩
    · cases h
  · cases h

/-- **An `fpext` or `fptrunc` of a word of its source's width is a word of its target's width**:
for every valuation `V`, node values `vs`, step offset `n` and operand `a` whose value is a word of
float type `s`'s width, if the statement at position `pc` of block `lbl` is an `fpext` or
`fptrunc` from `s` to `ft`, the node `.castAt lbl pc n a` evaluates to a word of `ft`'s width
(`castV`, `floatCast`: the float `a` encodes, cast and delivered). -/
theorem SNode.eval_fcast_bits {V : Valuation} {vs : List (Except Fault Val)} {lbl pc n : Nat}
    {a : SVal} {dst : Option Nat} {op : CastOp} {s ft : FloatTy} {y : Value}
    {md : List (String × Nat)} (hop : (op matches .fpext | .fptrunc) = true)
    (hs : V.stmt lbl pc = some ⟨dst, .cast op (.mk (.fp s) y) (.fp ft), md⟩)
    {u : BitVec s.fmt.bitWidth}
    (ha : a.eval V vs = .ok (.bits _ u)) :
    ∃ r : BitVec ft.fmt.bitWidth, (SNode.castAt lbl pc n a).eval V vs = .ok (.bits _ r) := by
  rw [SNode.eval_castAt hs, ha]
  cases op <;> simp at hop <;>
    exact ⟨_, by simp [castV, Ty.elt, lanes, floatCast, Val.float?, Val.ofFloat, bind,
      Except.bind, pure, Except.pure]; rfl⟩

/-- **A `sitofp` or `uitofp` of a word is a word of its target's width**: for every valuation
`V`, node values `vs`, step offset `n` and operand `a` whose value is a word of width `w`, if the
statement at position `pc` of block `lbl` is a `sitofp` or `uitofp` from `iw` to `ft`, the node
`.castAt lbl pc n a` evaluates to a word of `ft`'s width (`castV`, `intToFloat`: the integer
rounded once to `ft`). -/
theorem SNode.eval_itof_bits {V : Valuation} {vs : List (Except Fault Val)} {lbl pc n w : Nat}
    {a : SVal} {dst : Option Nat} {op : CastOp} {ft : FloatTy} {y : Value}
    {md : List (String × Nat)} (hop : (op matches .sitofp | .uitofp) = true)
    (hs : V.stmt lbl pc = some ⟨dst, .cast op (.mk (.int w) y) (.fp ft), md⟩)
    {u : BitVec w} (ha : a.eval V vs = .ok (.bits w u)) :
    ∃ r : BitVec ft.fmt.bitWidth, (SNode.castAt lbl pc n a).eval V vs = .ok (.bits _ r) := by
  rw [SNode.eval_castAt hs, ha]
  cases op <;> simp at hop <;>
    exact ⟨_, by simp [castV, Ty.elt, lanes, intToFloat, Val.ofFloat, bind,
      Except.bind, pure, Except.pure]; rfl⟩

/-- **A float operand `Kernel.floatAt` reads has a word of its type's width**, for every kernel
`fn`, fuel, word reader `wr`, float casts flag `cv`, floats `acc` of the path's start, valuation
`V`, depth `d` and float type `ft`, along every path `(l, ds, S) :: ps` whose blocks exit without
`phi`s and are ordered (`Kernel.ordered`), when `V`'s register of each of `acc`'s entries at a
type `ft'` holds a word of `ft'`'s width (`hacc`), for each operand that `wr` reads as a word of
width `w` in the terms of the last block of a prefix of the path, `V` is a valuation of `fn` (the
`bitcast`'s statement is read in `fn`) and the operand has a word of width `w` as its value in
that block (`hw`), and each `load` node of the last block of each prefix of the path that
`Kernel.floatV` accepts at depth 0 at a type `ft'` has a word of `ft'`'s width in that block's
node values (`hld`), each of the two at every `ft'` when `cv` and at `ft` otherwise: each operand
`v` of the path's last block that `Kernel.floatAt` reads at depth `d` has a word of `ft`'s width
as its value there. A load's by `hld`, a float constant's by `Kernel.floatLit_bits`, a register of
the path's start's by `hacc` (`Kernel.resolve_lastWith`: no block before sets it), a bitcast's of
a word of that width by `hw` and `SNode.eval_bitcast`, an `fpext`'s or `fptrunc`'s of a float of
its source type at the depth below by `SNode.eval_fcast_bits`, a `sitofp`'s or `uitofp`'s of a
word by `hw` and `SNode.eval_itof_bits`, and a float operation's (`fbin`, or
`fbinP` with its `fmul contract` factors) on two such words at the depth below by
`Kernel.floatBin_bits`, the node being one of a prefix's last block (`Kernel.nodeOf_val`). The
premises on words are the caller's: `hw` holds of no word reader at all (`Kernel.floatV_val`) and
of `Kernel.wordR` by `Kernel.wordR_val` (`Kernel.floatWith_val`), `hld` is the loads' (memory). -/
theorem Kernel.floatAt_val {fn : Func} {fuel : Nat} {wr : Nat → List Summary → SVal → Option Nat}
    {cv : Bool} {acc : List (Nat × FloatTy)} {V : Valuation} :
    ∀ (d : Nat) {ft : FloatTy} {l : Nat} {ds : List Cond} {S : Summary}
      {ps : List (Nat × List Cond × Summary)},
      (∀ r ft', (r, ft') ∈ acc → (cv = true ∨ ft' = ft) →
        ∃ b : BitVec ft'.fmt.bitWidth, V.regs r = some (.bits _ b)) →
      (cv = true → V.fn = fn) →
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) →
      (∀ qs, qs <+: ps → ∀ e a w, wr e (((l, ds, S) :: qs).map (·.2.2)).reverse a = some w →
        V.fn = fn ∧ ∃ u : BitVec w, a.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
            .ok (.bits w u)) →
      (∀ ft', (cv = true ∨ ft' = ft) → ∀ qs, qs <+: ps → ∀ j lbl pc p,
        (V.lastWith false l S qs).2.2.nodes[j]? = some (.load lbl pc p) →
        Kernel.floatV fn fuel 0 (((l, ds, S) :: qs).map (·.2.2)).reverse ft' (.node j) = true →
        ∃ b : BitVec ft'.fmt.bitWidth, (vals (V.lastWith false l S qs).1
          (V.lastWith false l S qs).2.2.nodes)[j]? = some (.ok (.bits _ b))) →
      ∀ {v : SVal},
        Kernel.floatAt fn fuel wr cv acc d (((l, ds, S) :: ps).map (·.2.2)).reverse ft v = true →
      ∃ b : BitVec ft.fmt.bitWidth, v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
          .ok (.bits _ b) := by
  intro d
  induction d using Nat.strong_induction_on with
  | _ d ih =>
  intro ft l ds S ps hacc hcf hx ho hw hld v h
  unfold Kernel.floatAt at h
  split at h
  · rename_i c lbl pc p hnd
    obtain ⟨qs, j, hq, rfl, hj, e⟩ := Kernel.nodeOf_val (V := V) hx ho hnd
    obtain ⟨-, ho'⟩ := Kernel.prefix_blocks hx ho hq
    have hS := Kernel.ordered_last false V ho'
    have h0 : Kernel.floatV fn fuel 0 (((l, ds, S) :: qs).map (·.2.2)).reverse ft (.node j) =
        true := by
      unfold Kernel.floatV Kernel.floatR Kernel.floatAt
      rw [Kernel.nodeOf_self false V fuel hj]
      exact h
    obtain ⟨b, hb⟩ := hld ft (Or.inr rfl) qs hq j lbl pc p hj h0
    exact ⟨b, e _ (Option.some.inj ((Kernel.vals_ordered hS hj).symm.trans hb))⟩
  · rename_i c ft' lit hnd
    simp only [Bool.and_eq_true, decide_eq_true_eq] at h
    obtain ⟨hft, hl⟩ := h
    subst ft'
    obtain ⟨x, hfl⟩ : ∃ x, floatLit ft lit = .ok x := by
      revert hl; cases floatLit ft lit <;> simp
    obtain ⟨qs, j, hq, rfl, hj, e⟩ := Kernel.nodeOf_val (V := V) hx ho hnd
    obtain ⟨b, rfl⟩ := Kernel.floatLit_bits hfl
    exact ⟨b, e _ (SNode.eval_flit hfl)⟩
  · rename_i c lbl pc k a hnd
    split at h
    · rename_i dst w y ft' md hst
      simp only [Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq] at h
      obtain ⟨⟨hft, hw'⟩, ha⟩ := h
      subst ft' hw'
      obtain ⟨qs, j, hq, rfl, -, e⟩ := Kernel.nodeOf_val (V := V) hx ho hnd
      obtain ⟨hfn, u, hu⟩ := hw qs hq d a _ ha
      obtain ⟨-, hfn₁, -⟩ := Valuation.lastWith_k false V l S qs
      have hs : (V.lastWith false l S qs).1.stmt lbl pc =
          some ⟨dst, .cast .bitcast (.mk (.int ft.fmt.bitWidth) y) (.fp ft), md⟩ := by
        rw [Valuation.stmt, hfn₁, hfn]; exact hst
      exact ⟨u, e _ (SNode.eval_bitcast hs rfl rfl rfl hu)⟩
    · rename_i dst op s' y ft' md hst
      rcases d with _ | d
      · simp at h
      simp only [Bool.and_eq_true, decide_eq_true_eq] at h
      obtain ⟨⟨⟨hcv, hop⟩, hft⟩, ha⟩ := h
      subst ft'
      obtain ⟨qs, j, hq, rfl, -, e⟩ := Kernel.nodeOf_val (V := V) hx ho hnd
      obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hq
      obtain ⟨u, hu⟩ := ih d (Nat.lt_succ_self d) (fun r ft' hm _ => hacc r ft' hm (Or.inl hcv))
        hcf hx' ho' (fun qs' hq' => hw qs' (hq'.trans hq))
        (fun ft' _ qs' hq' => hld ft' (Or.inl hcv) qs' (hq'.trans hq)) ha
      obtain ⟨-, hfn₁, -⟩ := Valuation.lastWith_k false V l S qs
      have hs : (V.lastWith false l S qs).1.stmt lbl pc =
          some ⟨dst, .cast op (.mk (.fp s') y) (.fp ft), md⟩ := by
        rw [Valuation.stmt, hfn₁, hcf hcv]; exact hst
      obtain ⟨r, hr⟩ := SNode.eval_fcast_bits (n := k) hop hs hu
      exact ⟨r, e _ hr⟩
    · rename_i dst op w y ft' md _ hst
      simp only [Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq] at h
      obtain ⟨⟨⟨-, hop⟩, hft⟩, ha⟩ := h
      subst ft'
      obtain ⟨qs, j, hq, rfl, -, e⟩ := Kernel.nodeOf_val (V := V) hx ho hnd
      obtain ⟨hfn, u, hu⟩ := hw qs hq d a _ ha
      obtain ⟨-, hfn₁, -⟩ := Valuation.lastWith_k false V l S qs
      have hs : (V.lastWith false l S qs).1.stmt lbl pc =
          some ⟨dst, .cast op (.mk (.int w) y) (.fp ft), md⟩ := by
        rw [Valuation.stmt, hfn₁, hfn]; exact hst
      obtain ⟨r, hr⟩ := SNode.eval_itof_bits (n := k) hop hs hu
      exact ⟨r, e _ hr⟩
    · exact absurd h Bool.false_ne_true
  · rename_i c op fm ft' k a b hnd
    rcases d with _ | d
    · simp at h
    simp only [Bool.and_eq_true, decide_eq_true_eq, bne_iff_ne, ne_eq] at h
    obtain ⟨⟨⟨⟨hft, hop⟩, hfm⟩, ha⟩, hb⟩ := h
    subst ft'
    obtain ⟨qs, j, hq, rfl, hj, e⟩ := Kernel.nodeOf_val (V := V) hx ho hnd
    obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hq
    have hw' := fun qs' (hq' : qs' <+: qs) => hw qs' (hq'.trans hq)
    have hld' := fun ft' (h' : cv = true ∨ ft' = ft) qs' (hq' : qs' <+: qs) =>
      hld ft' h' qs' (hq'.trans hq)
    obtain ⟨x, hxa⟩ := ih d (Nat.lt_succ_self d) hacc hcf hx' ho' hw' hld' ha
    obtain ⟨y, hyb⟩ := ih d (Nat.lt_succ_self d) hacc hcf hx' ho' hw' hld' hb
    obtain ⟨r, hr⟩ := SNode.eval_fbin_bits hop (by simpa using hfm) hxa hyb
    exact ⟨r, e _ hr⟩
  · rename_i c op fm ft' k a b pa pb hnd
    rcases d with _ | d
    · simp at h
    simp only [Bool.and_eq_true, decide_eq_true_eq, bne_iff_ne, ne_eq] at h
    obtain ⟨⟨⟨⟨hft, hop⟩, hfm⟩, ha⟩, hb⟩ := h
    subst ft'
    obtain ⟨qs, j, hq, rfl, hj, e⟩ := Kernel.nodeOf_val (V := V) hx ho hnd
    obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hq
    have hw' := fun qs' (hq' : qs' <+: qs) => hw qs' (hq'.trans hq)
    have hld' := fun ft' (h' : cv = true ∨ ft' = ft) qs' (hq' : qs' <+: qs) =>
      hld ft' h' qs' (hq'.trans hq)
    obtain ⟨x, hxa⟩ := ih d (Nat.lt_succ_self d) hacc hcf hx' ho' hw' hld' ha
    obtain ⟨y, hyb⟩ := ih d (Nat.lt_succ_self d) hacc hcf hx' ho' hw' hld' hb
    obtain ⟨r, hr⟩ := Kernel.floatBin_bits hop (by simpa using hfm) x y
      (laneOf (a.prodsWith (V.lastWith false l S qs).1 (vals (V.lastWith false l S qs).1
        (V.lastWith false l S qs).2.2.nodes) pa) 0)
      (laneOf (b.prodsWith (V.lastWith false l S qs).1 (vals (V.lastWith false l S qs).1
        (V.lastWith false l S qs).2.2.nodes) pb) 0)
      ((V.lastWith false l S qs).1.ctx.oracle (Nat.pair ((V.lastWith false l S qs).1.k + k) 0))
    exact ⟨r, e _ (SNode.eval_fbinP hxa hyb (by simp only [lanes2]; exact hr))⟩
  · split at h
    · rename_i r hres
      have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
      rw [hres] at hr
      obtain ⟨b, hb⟩ := hacc r ft (List.contains_iff_mem.1 h) (Or.inr rfl)
      exact ⟨b, Except.eq_ok_of_toOption (hr.trans hb)⟩
    · cases h

/-- **A float operand `Kernel.floatR` reads has a word of its type's width**: `Kernel.floatAt_val`
with no register of the path's start read as a float, under its other premises (each path's
blocks exit without `phi`s and are ordered; the words `wr` reads are words, `hw`; the float loads
`Kernel.floatV` accepts at depth 0 are words, `hld`). -/
theorem Kernel.floatR_val {fn : Func} {fuel : Nat} {wr : Nat → List Summary → SVal → Option Nat}
    {V : Valuation} {ft : FloatTy} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) →
      (∀ qs, qs <+: ps → ∀ e a w, wr e (((l, ds, S) :: qs).map (·.2.2)).reverse a = some w →
        V.fn = fn ∧ ∃ u : BitVec w, a.eval (V.lastWith false l S qs).1
          (vals (V.lastWith false l S qs).1 (V.lastWith false l S qs).2.2.nodes) =
            .ok (.bits w u)) →
      (∀ qs, qs <+: ps → ∀ j lbl pc p,
        (V.lastWith false l S qs).2.2.nodes[j]? = some (.load lbl pc p) →
        Kernel.floatV fn fuel 0 (((l, ds, S) :: qs).map (·.2.2)).reverse ft (.node j) = true →
        ∃ b : BitVec ft.fmt.bitWidth, (vals (V.lastWith false l S qs).1
          (V.lastWith false l S qs).2.2.nodes)[j]? = some (.ok (.bits _ b))) →
      ∀ {v : SVal},
        Kernel.floatR fn fuel wr d (((l, ds, S) :: ps).map (·.2.2)).reverse ft v = true →
      ∃ b : BitVec ft.fmt.bitWidth, v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
          .ok (.bits _ b) :=
  fun d _ _ _ _ hx ho hw hld _ h =>
    Kernel.floatAt_val (cv := false) (acc := []) d (fun _ _ h => by simp at h) (fun h => by cases h)
      hx ho hw (fun _ h => h.elim (fun h => by cases h) fun h => by subst h; exact hld) h

/-- **A float operand `Kernel.floatV` reads has a word of its type's width**, for every kernel
`fn`, fuel, valuation `V`, float type `ft` and depth `d`, along every path `(l, ds, S) :: ps`
whose blocks exit without `phi`s and are ordered (`Kernel.ordered`), when each `load` node of
the last block of each prefix of the path that `Kernel.floatV` accepts at depth 0 (a `load` of
`ft` its block's effects hold) has a word of `ft`'s width in that block's node values: each
operand `v` of the path's last block that `Kernel.floatV` reads at depth `d` has a word of
`ft`'s width as its value there. `Kernel.floatR_val` with no word reader, whose premise on the
word reader holds of none. The premise is the loads' (memory), not proved here. -/
theorem Kernel.floatV_val {fn : Func} {fuel : Nat} {V : Valuation} {ft : FloatTy} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) →
      (∀ qs, qs <+: ps → ∀ j lbl pc p,
        (V.lastWith false l S qs).2.2.nodes[j]? = some (.load lbl pc p) →
        Kernel.floatV fn fuel 0 (((l, ds, S) :: qs).map (·.2.2)).reverse ft (.node j) = true →
        ∃ b : BitVec ft.fmt.bitWidth, (vals (V.lastWith false l S qs).1
          (V.lastWith false l S qs).2.2.nodes)[j]? = some (.ok (.bits _ b))) →
      ∀ {v : SVal}, Kernel.floatV fn fuel d (((l, ds, S) :: ps).map (·.2.2)).reverse ft v = true →
      ∃ b : BitVec ft.fmt.bitWidth, v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
          .ok (.bits _ b) :=
  fun d _ _ _ _ hx ho hld _ h =>
    Kernel.floatR_val (wr := fun _ _ _ => none) d hx ho (fun _ _ _ _ _ h => by simp at h) hld h

/-- **A word `Kernel.wordR` reads has a value, a word of its width**, under the premises of
`Kernel.wordW_val` with the path's held integer loads words (`Kernel.IntLoads`), for every depth
`d`, path `(l, ds, S) :: ps` whose blocks exit without `phi`s and are ordered, and operand `v` of
its last block that `Kernel.wordR` reads at width `w`: `v` has a word of width `w` as its value at
the path's last block. A constant's that `v` resolves to (`Kernel.resolve_lastWith`), or a word
`Kernel.wordWith` reads with loads (`Kernel.wordW_val`). -/
theorem Kernel.wordR_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) (d : Nat) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true)
    (hil : Kernel.IntLoads fn V l S ps) {v : SVal} {w : Nat}
    (h : Kernel.wordR P fn fuel sc d (((l, ds, S) :: ps).map (·.2.2)).reverse v = some w) :
    ∃ b : BitVec w, v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (.bits w b) := by
  unfold Kernel.wordR Kernel.wordRAt at h
  have hr := Kernel.resolve_lastWith (V := V) (l := l) (ds := ds) (S := S) fuel hx v
  split at h
  · rename_i c w' i hres
    simp only [hres] at hr
    obtain ⟨qs, -, -, he⟩ := hr
    cases h
    exact ⟨_, Except.eq_ok_of_toOption (by rw [he]; rfl)⟩
  · exact Kernel.wordW_val hF hL hn hsc hP hfn hE d hx ho (fun _ => hil) h

/-- **A float `Kernel.floatWith` reads has a value, a word of its format's width**, under the
premises of `Kernel.wordR_val`, for every depth `d`, path `(l, ds, S) :: ps` whose blocks exit
without `phi`s and are ordered, whose held integer loads are words (`Kernel.IntLoads`) and each
of whose loads of a float of `ft` that `Kernel.floatV` reads at depth 0 has a word (the premise
`Kernel.floatV_val` asks), and operand `v` of its last block that `Kernel.floatWith` reads at
`ft`: `v` has a word of `ft`'s width as its value at the path's last block. `Kernel.floatR_val`
with the word reader `Kernel.wordR`, whose words are words by `Kernel.wordR_val` at each prefix
(`Kernel.prefix_blocks`, `Kernel.IntLoads.prefix`). -/
theorem Kernel.floatWith_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) {ft : FloatTy} :
    ∀ (d : Nat) {l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)},
      (∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) →
      (∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) →
      Kernel.IntLoads fn V l S ps →
      (∀ qs, qs <+: ps → ∀ j lbl pc p,
        (V.lastWith false l S qs).2.2.nodes[j]? = some (.load lbl pc p) →
        Kernel.floatV fn fuel 0 (((l, ds, S) :: qs).map (·.2.2)).reverse ft (.node j) = true →
        ∃ b : BitVec ft.fmt.bitWidth, (vals (V.lastWith false l S qs).1
          (V.lastWith false l S qs).2.2.nodes)[j]? = some (.ok (.bits _ b))) →
      ∀ {v : SVal},
        Kernel.floatWith P fn fuel sc d (((l, ds, S) :: ps).map (·.2.2)).reverse ft v = true →
      ∃ b : BitVec ft.fmt.bitWidth, v.eval (V.lastWith false l S ps).1
        (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
          .ok (.bits _ b) := by
  intro d l ds S ps hx ho hil hld v h
  refine Kernel.floatR_val d hx ho (fun qs hq e a w ha => ?_) hld h
  obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hq
  exact ⟨hfn, Kernel.wordR_val hF hL hn hsc hP hfn hE e hx' ho' (hil.prefix hq) ha⟩

/-- **A bitcast `Kernel.castFW` reads has a value, a word of width `w`**, under the premises of
`Kernel.floatWith_val` (its loads' premise at every float type), for every depth `d`, path
`(l, ds, S) :: ps` whose blocks exit without `phi`s and are ordered, and operand `x` of its last
block that `Kernel.castFW` reads at width `w`: `x` has a word of width `w` as its value at the
path's last block, the bits of the float it casts (`Kernel.floatWith_val`,
`SNode.eval_bitcast`). -/
theorem Kernel.castFW_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch} {n : Nat}
    (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {sc : List Nat}
    (hsc : ∀ r q w, Kernel.paramOf fn r = some q → sc.contains q = true →
      fn.params[q]?.map (·.ty) = some (.int w) → ∃ b : BitVec w, V.regs r = some (.bits w b))
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n) (d : Nat) {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true)
    (hil : Kernel.IntLoads fn V l S ps)
    (hld : ∀ ft : FloatTy, ∀ qs, qs <+: ps → ∀ j lbl pc p,
      (V.lastWith false l S qs).2.2.nodes[j]? = some (.load lbl pc p) →
      Kernel.floatV fn fuel 0 (((l, ds, S) :: qs).map (·.2.2)).reverse ft (.node j) = true →
      ∃ b : BitVec ft.fmt.bitWidth, (vals (V.lastWith false l S qs).1
        (V.lastWith false l S qs).2.2.nodes)[j]? = some (.ok (.bits _ b)))
    {x : SVal} {w : Nat}
    (h : Kernel.castFW P fn fuel sc d (((l, ds, S) :: ps).map (·.2.2)).reverse w x = true) :
    ∃ b : BitVec w, x.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (.bits w b) := by
  unfold Kernel.castFW at h
  split at h
  · rename_i c lbl pc k a hnd
    split at h
    · rename_i dst ft y w' md hst
      simp only [Bool.and_eq_true, decide_eq_true_eq] at h
      obtain ⟨⟨hw', hw⟩, ha⟩ := h
      subst w' hw
      obtain ⟨qs, j, hq, rfl, -, e⟩ := Kernel.nodeOf_val (V := V) hx ho hnd
      obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hq
      obtain ⟨u, hu⟩ := Kernel.floatWith_val hF hL hn hsc hP hfn hE d hx' ho' (hil.prefix hq)
        (fun qs' hq' => hld ft qs' (hq'.trans hq)) ha
      obtain ⟨-, hfn₁, -⟩ := Valuation.lastWith_k false V l S qs
      have hs : (V.lastWith false l S qs).1.stmt lbl pc =
          some ⟨dst, .cast .bitcast (.mk (.fp ft) y) (.int ft.fmt.bitWidth), md⟩ := by
        rw [Valuation.stmt, hfn₁, hfn]; exact hst
      exact ⟨u, e _ (SNode.eval_bitcast hs rfl rfl rfl hu)⟩
    · exact absurd h Bool.false_ne_true
  · exact absurd h Bool.false_ne_true


/-- **No buffer's block is number 0**, for every footprint `F`, kernel, layout, arguments and
memory of `F.Pre`: the argument of each buffer of `F` names a block of `m` (`F.Pre`'s field
`bufs`), and `m` has no block 0 (its field `closed`, `Mem.Closed.null`). -/
theorem Kernel.Foot.Pre.block_ne {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (hP : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {cb : Nat}
    (hc : Kernel.argBlock fn args e.param = some cb) : cb ≠ 0 := by
  obtain ⟨c', hc', ⟨x, hx, -⟩, -⟩ := hP.bufs e he
  rw [hc, Option.some.injEq] at hc'
  subst hc'
  rintro rfl
  rw [hP.closed.null] at hx
  cases hx

/-- **`Kernel.Foot.Pre.base_val` at an operand `Kernel.bufBase` reads**, with no premise on the
block's number: the pointer parameter's register or the copy's first field. -/
theorem Kernel.Foot.Pre.root_val {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) (n : Nat)
    {fuel l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {base : SVal} {i cb : Nat}
    (hb : Kernel.bufBase P.layout fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse base =
      some i)
    (hc : Kernel.argBlock fn args i = some cb) (hfn : P.entry fn.name = some fn := by mojo_entry) :
    base.eval ((Valuation.entry (c k) n M f).lastWith false l S ps).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S ps).1
        ((Valuation.entry (c k) n M f).lastWith false l S ps).2.2.nodes) =
      .ok (.ptr ⟨cb, 0⟩) := by
  rcases Kernel.bufBase_some hb with ⟨r, hres, hq, hpt⟩ |
    ⟨ctx₁, a, ctx₂, lbl, pc, p, r, h1, h2, hres, hq, hbf, hlen, q, d, vol, t, sp, o, al, md, hpq,
      hs, hl, hal⟩
  · have hr := Kernel.resolve_lastWith (V := Valuation.entry (c k) n M f) (l := l) (ds := ds)
      (S := S) fuel hx base
    simp only [hres] at hr
    have hv := Kernel.argBlock_ptr hc hpt
    obtain ⟨p, hp, hpp⟩ : ∃ p, fn.params[i]? = some p ∧ p.pointer = true := by
      cases hpi : fn.params[i]? with
      | none => rw [hpi] at hpt; cases hpt
      | some p => rw [hpi] at hpt; exact ⟨p, rfl, hpt⟩
    have hreg := Kernel.Foot.Pre.arg_regs hP h hk hf hp (Param.byval_of_pointer hpp) hv hq hfn
    have e : (base.eval ((Valuation.entry (c k) n M f).lastWith false l S ps).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S ps).1
          ((Valuation.entry (c k) n M f).lastWith false l S ps).2.2.nodes)).toOption =
        f.regs r := hr
    rw [hreg] at e
    exact Except.eq_ok_of_toOption e
  · obtain ⟨qs, j, hqs, rfl, -, e₁⟩ :=
      Kernel.nodeOf_val (V := Valuation.entry (c k) n M f) hx ho h1
    obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hqs
    obtain ⟨qs', j', -, rfl, -, e₂⟩ :=
      Kernel.nodeOf_val (V := Valuation.entry (c k) n M f) hx' ho' h2
    obtain rfl : qs' = [] := by
      cases qs' with
      | nil => rfl
      | cons _ _ => simp at hlen
    have hres' : Kernel.resolve fuel [S] p = some (.inl r) := hres
    obtain rfl := Kernel.resolve_single hres'
    obtain ⟨hpn, hu⟩ := Kernel.paramOf_some hq hpq
    obtain ⟨xs, hv⟩ := Kernel.argBlock_buf hc hbf
    have hld := Kernel.copyLoad_start h hk hf hpq hpn hu hs hl hv
      (Kernel.Foot.Pre.copy_round hP hpq (Kernel.copyLoad_whole hl).1 hv)
      (Nat.dvd_of_mod_eq_zero hal) hM n
      (vals ((Valuation.entry (c k) n M f).lastWith false l S []).1
        ((Valuation.entry (c k) n M f).lastWith false l S []).2.2.nodes) hfn
    exact e₁ _ (SNode.eval_extract (e₂ _ hld) rfl)

/-- **A buffer's base has its value at a block of a path**, for every footprint `F`: under the
premises of `Kernel.Foot.Pre.base_at` but the value `hw`, at a path whose blocks also read only
nodes before them (`Kernel.ordered`), the operand `base` that `Kernel.bufParam` reads as
parameter `i`, whose argument names block `cb` (`Kernel.argBlock`), not number 0
(`Kernel.Foot.Pre.block_ne` at a buffer of `F`), is the pointer to `cb` at offset 0 at the path's
last block (walked from thread `k`'s entry valuation on `M`). A pointer parameter's register
holds its argument (`Kernel.Foot.Pre.arg_regs`, `Kernel.argBlock_ptr`); the copy's load in the
path's first block is the copy (`Kernel.copyLoad_start`), whose first field the `extractvalue`
reads is the pointer (`Kernel.argBlock_buf`), each node of a prefix's last block
(`Kernel.nodeOf_val`); at a path without `alloca`'s (`hS`, `hps`) from a memory `M` whose block
`cb` is of space 1 (`hsp`, `Kernel.Foot.Keeps.space`), which the path's memories keep
(`Kernel.lastWith_space`), an `addrspacecast` of the pointer at offset 0, written at the generic
or the global space, to the generic or the global space keeps it (`castV_cast_base`). -/
theorem Kernel.Foot.Pre.base_val {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) (n : Nat)
    {fuel l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {base : SVal} {i cb : Nat}
    (hb : Kernel.bufParam P.layout fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse base =
      some i)
    (hc : Kernel.argBlock fn args i = some cb) (h0 : cb ≠ 0)
    (hS : SEff.allocates S.effs = false) (hps : ∀ x ∈ ps, SEff.allocates x.2.2.effs = false)
    (hsp : (M.blocks cb).map Block.space = some 1)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    base.eval ((Valuation.entry (c k) n M f).lastWith false l S ps).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S ps).1
        ((Valuation.entry (c k) n M f).lastWith false l S ps).2.2.nodes) =
      .ok (.ptr ⟨cb, 0⟩) := by
  rcases Kernel.bufParam_cast hb with
    hb | ⟨ctx₁, lbl, pc, n', a, d, s, x, t, md, hn, hs, hsrc, ht, hb⟩
  · exact Kernel.Foot.Pre.root_val hP h hk hf hM n hx ho hb hc hfn
  · obtain ⟨qs, j, hqs, rfl, -, e⟩ := Kernel.nodeOf_val (V := Valuation.entry (c k) n M f) hx ho hn
    obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hqs
    obtain ⟨-, hfn₁, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qs
    obtain ⟨-, -, hfn', -⟩ := Kernel.start_entry h hk hf M n hfn
    refine e _ ?_
    rw [SNode.eval_castAt (Valuation.stmt_of_fn (hfn₁.trans hfn') hs),
      Kernel.Foot.Pre.root_val hP h hk hf hM n hx' ho' hb hc hfn]
    simp only [bind, Except.bind]
    have hsp' := Kernel.lastWith_space (V := Valuation.entry (c k) n M f) hsp l S qs hS
      fun x hx => hps x (hqs.subset hx)
    rcases hsrc with rfl | rfl <;> rcases ht with rfl | rfl
    · exact castV_cast_base (p := ⟨cb, 0⟩) (s := .ptr _) h0 rfl hsp' (.inl rfl) rfl (.inl rfl)
    · exact castV_cast_base (p := ⟨cb, 0⟩) (s := .ptr _) h0 rfl hsp' (.inr rfl) rfl (.inl rfl)
    · exact castV_cast_base (p := ⟨cb, 0⟩) (s := .ptr _) h0 rfl hsp' (.inl rfl) rfl (.inr rfl)
    · exact castV_cast_base (p := ⟨cb, 0⟩) (s := .ptr _) h0 rfl hsp' (.inr rfl) rfl (.inr rfl)

end MojoProof.Sym
